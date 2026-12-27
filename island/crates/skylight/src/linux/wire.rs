//! The connection to the compositor: surfaces, their pictures, and what the
//! mouse and keyboard do over them. What happens is put in a list, which the
//! event loop reads when nothing here is borrowed.

use self::grab::hyprland_focus_grab_manager_v1::HyprlandFocusGrabManagerV1;
use self::grab::hyprland_focus_grab_v1::{self, HyprlandFocusGrabV1};
use crate::typing::Press;
use smithay_client_toolkit::compositor::{CompositorHandler, CompositorState, Region};
use smithay_client_toolkit::output::{OutputHandler, OutputState};
use smithay_client_toolkit::registry::{ProvidesRegistryState, RegistryState, SimpleGlobal};
use smithay_client_toolkit::seat::keyboard::{KeyEvent, KeyboardHandler, Keysym, Modifiers, RawModifiers, RepeatInfo};
use smithay_client_toolkit::seat::pointer::{
    CursorIcon, PointerEvent, PointerEventKind, PointerHandler, ThemeSpec, ThemedPointer,
};
use smithay_client_toolkit::seat::{Capability, SeatHandler, SeatState};
use smithay_client_toolkit::shell::wlr_layer::{
    Anchor, KeyboardInteractivity, Layer, LayerShell, LayerShellHandler, LayerSurface, LayerSurfaceConfigure,
};
use smithay_client_toolkit::shell::xdg::window::{Window, WindowConfigure, WindowDecorations, WindowHandler};
use smithay_client_toolkit::shell::xdg::XdgShell;
use smithay_client_toolkit::shell::WaylandSurface;
use smithay_client_toolkit::shm::slot::{Buffer, SlotPool};
use smithay_client_toolkit::shm::{Shm, ShmHandler};
use smithay_client_toolkit::{delegate_registry, registry_handlers};
use std::cell::RefCell;
use std::collections::VecDeque;
use std::os::fd::{AsRawFd, RawFd};
use std::rc::Rc;
use std::time::{Duration, Instant};
use wayland_client::globals::registry_queue_init;
use wayland_client::protocol::{wl_keyboard, wl_output, wl_pointer, wl_seat, wl_shm, wl_surface::WlSurface};
use wayland_client::{Connection, Dispatch, EventQueue, QueueHandle};
use wayland_protocols::wp::viewporter::client::wp_viewport::WpViewport;
use wayland_protocols::wp::viewporter::client::wp_viewporter::WpViewporter;
use windows::core::{Error, Result};

/// The bar and the island are layers of the same kind, and this one is above it.
pub const NAMESPACE: &str = "hyprazur-island";
/// What the settings window is known by.
pub const APP: &str = "hyprazur-island-settings";

pub fn failed(e: impl std::fmt::Display) -> Error {
    Error::new(format!("Wayland: {e}"))
}

/// Which surface something happened to.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum On {
    /// One of the island's, by its number: it can be on several monitors.
    Island(u32),
    Settings,
}

/// What happened. Places are in the surface, without scale.
#[derive(Clone, Debug)]
pub enum Input {
    Enter(On, (f32, f32)),
    Leave(On),
    /// The mouse went without leaving, last seen here: the surface closed below
    /// it, or it was unplugged. A button that was held is not let go either.
    Lost(On, (f32, f32)),
    Move(On, (f32, f32)),
    Down(On, u32, (f32, f32)),
    Up(On, u32, (f32, f32)),
    /// In wheel units of 120 a notch, up and to the right being positive.
    Wheel { on: On, sideways: bool, by: f32 },
    Key(On, Press),
    /// Got the keyboard, or lost it.
    Focus(On, bool),
    /// Ready for a picture.
    Ready(On),
    /// The compositor or the user closed it.
    Closed(On),
    /// A monitor came, went or changed.
    Screens,
    /// The user clicked elsewhere while the island had hold of the mouse.
    Dismissed,
}

/// How much of the keyboard the island wants.
#[derive(Clone, Copy, PartialEq, Eq)]
pub enum Keys {
    None,
    /// Right away, wherever it is.
    Take,
    /// For as long as the user does not click elsewhere.
    Keep,
}

enum Role {
    Layer(LayerSurface),
    Window(Window),
}

/// A surface and the pictures it is shown with.
pub struct Sheet {
    /// Tells the island's surfaces apart. The settings window has none.
    pub id: u32,
    role: Role,
    viewport: WpViewport,
    pool: SlotPool,
    /// Each with the rows that changed since it was last shown.
    buffers: Vec<(Buffer, (u16, u16))>,
    /// The newest picture, whole.
    whole: Vec<u8>,
    size: (u16, u16),
    logical: (u32, u32),
}

impl Sheet {
    pub fn surface(&self) -> &WlSurface {
        match &self.role {
            Role::Layer(l) => l.wl_surface(),
            Role::Window(w) => w.wl_surface(),
        }
    }

    /// Whether it is this large already.
    pub fn fits(&self, size: (u16, u16)) -> bool {
        self.size == size
    }

    pub fn size(&self) -> (u16, u16) {
        self.size
    }

    /// Moves a layer down, or up with less than zero. It shows with the next picture.
    pub fn margin(&self, top: i32) {
        if let Role::Layer(l) = &self.role {
            l.set_margin(top, 0, 0, 0);
        }
    }

    /// A new size, in which nothing has been drawn. It shows with the next picture.
    pub fn resize(&mut self, logical: (u32, u32), size: (u16, u16)) {
        if (self.logical, self.size) == (logical, size) {
            return;
        }
        (self.logical, self.size) = (logical, size);
        self.whole = vec![0; usize::from(size.0) * usize::from(size.1) * 4];
        self.buffers.clear();
        self.viewport.set_destination(logical.0 as i32, logical.1 as i32);
        if let Role::Layer(l) = &self.role {
            l.set_size(logical.0, logical.1);
        }
    }

    pub fn window(&self) -> Option<&Window> {
        match &self.role {
            Role::Window(w) => Some(w),
            Role::Layer(_) => None,
        }
    }
}

impl Drop for Sheet {
    fn drop(&mut self) {
        if let Ok(wire) = connection() {
            wire.forget(self);
        }
        self.viewport.destroy();
    }
}

/// Everything the compositor talks to.
struct State {
    registry: RegistryState,
    seats: SeatState,
    outputs: OutputState,
    compositor: CompositorState,
    shm: Shm,
    viewporter: SimpleGlobal<WpViewporter, 1>,
    pointer: Option<ThemedPointer>,
    keyboard: Option<wl_keyboard::WlKeyboard>,
    seat: Option<wl_seat::WlSeat>,
    /// Of the last press, which moving a window needs.
    serial: u32,
    mods: Modifiers,
    islands: Vec<(u32, WlSurface)>,
    /// The one of them that is used, and the number of the newest.
    front: u32,
    newest: u32,
    settings: Option<WlSurface>,
    /// Which of them has the mouse, and where on it that is.
    mouse_on: Option<(On, (f32, f32))>,
    /// Which of them has the keyboard.
    keys_on: Option<On>,
    /// Surfaces that may be given a picture.
    ready: Vec<WlSurface>,
    repeat: Option<(Duration, Duration)>,
    /// A key that is held, and when it counts as pressed again.
    held: Option<(On, u32, Press, Instant)>,
    news: VecDeque<Input>,
    /// What the user is kept to until they click elsewhere. Other compositors
    /// have no such thing.
    grabs: Option<HyprlandFocusGrabManagerV1>,
    grab: Option<HyprlandFocusGrabV1>,
}

impl State {
    fn which(&self, surface: &WlSurface) -> Option<On> {
        if let Some((id, _)) = self.islands.iter().find(|i| i.1 == *surface) {
            Some(On::Island(*id))
        } else if self.settings.as_ref() == Some(surface) {
            Some(On::Settings)
        } else {
            None
        }
    }

    fn configured(&mut self, surface: &WlSurface) {
        if !self.ready.contains(surface) {
            self.ready.push(surface.clone());
        }
        if let Some(on) = self.which(surface) {
            self.news.push_back(Input::Ready(on));
        }
    }

    /// Nothing more will come from the mouse for where it was.
    fn lose_mouse(&mut self) {
        if let Some((on, at)) = self.mouse_on.take() {
            self.news.push_back(Input::Lost(on, at));
        }
    }

    /// The same for the keyboard.
    fn lose_keys(&mut self) {
        self.held = None;
        // Another window has them now, and does not tell when they are let go.
        self.mods = Modifiers::default();
        if let Some(on) = self.keys_on.take() {
            self.news.push_back(Input::Focus(on, false));
        }
    }
}

pub struct Wire {
    conn: Connection,
    queue: RefCell<EventQueue<State>>,
    qh: QueueHandle<State>,
    layers: LayerShell,
    xdg: XdgShell,
    state: RefCell<State>,
}

thread_local!(static MINE: RefCell<Option<Rc<Wire>>> = const { RefCell::new(None) });

/// The connection of the island, for its other window.
pub fn connection() -> Result<Rc<Wire>> {
    MINE.with_borrow(Clone::clone).ok_or_else(|| Error::new("no window yet"))
}

impl Wire {
    pub fn connect() -> Result<Rc<Self>> {
        let conn = Connection::connect_to_env().map_err(failed)?;
        let (globals, queue) = registry_queue_init::<State>(&conn).map_err(failed)?;
        let qh = queue.handle();
        let state = State {
            registry: RegistryState::new(&globals),
            seats: SeatState::new(&globals, &qh),
            outputs: OutputState::new(&globals, &qh),
            compositor: CompositorState::bind(&globals, &qh).map_err(failed)?,
            shm: Shm::bind(&globals, &qh).map_err(failed)?,
            viewporter: SimpleGlobal::bind(&globals, &qh).map_err(failed)?,
            pointer: None, keyboard: None, seat: None, serial: 0, mods: Modifiers::default(),
            islands: vec![], front: 0, newest: 0, settings: None, mouse_on: None, keys_on: None, ready: vec![], repeat: None, held: None, news: VecDeque::new(),
            grabs: globals.bind(&qh, 1..=1, ()).ok(), grab: None,
        };
        let me = Rc::new(Self {
            layers: LayerShell::bind(&globals, &qh).map_err(failed)?,
            xdg: XdgShell::bind(&globals, &qh).map_err(failed)?,
            conn, queue: RefCell::new(queue), qh, state: RefCell::new(state),
        });
        // Names of the monitors, and the mouse and keyboard.
        for _ in 0..2 {
            me.queue.borrow_mut().roundtrip(&mut me.state.borrow_mut()).map_err(failed)?;
        }
        me.state.borrow_mut().news.clear();
        MINE.set(Some(me.clone()));
        Ok(me)
    }

    pub fn flush(&self) {
        let _ = self.conn.flush();
    }

    fn sheet(&self, id: u32, role: Role, state: &State, logical: (u32, u32), size: (u16, u16)) -> Result<Sheet> {
        let surface = match &role {
            Role::Layer(l) => l.wl_surface(),
            Role::Window(w) => w.wl_surface(),
        };
        let viewport = state.viewporter.get().map_err(failed)?.get_viewport(surface, &self.qh, ());
        let pool = SlotPool::new(usize::from(size.0) * usize::from(size.1) * 8, &state.shm).map_err(failed)?;
        let mut sheet = Sheet { id, role, viewport, pool, buffers: vec![], whole: vec![], size: (0, 0), logical: (0, 0) };
        sheet.resize(logical, size);
        Ok(sheet)
    }

    /// A layer at the top centre of the monitor called `output`, over the bar.
    pub fn layer(&self, output: &str, logical: (u32, u32), size: (u16, u16)) -> Result<Sheet> {
        let mut state = self.state.borrow_mut();
        let on = state.outputs.outputs().find(|o| state.outputs.info(o).is_some_and(|i| i.name.as_deref() == Some(output)));
        // One just plugged in may not have told its name yet. Without it the
        // compositor would choose, and the island be elsewhere than it thinks.
        if on.is_none() && !output.is_empty() {
            return Err(Error::new(format!("no monitor {output} yet")));
        }
        let surface = state.compositor.create_surface(&self.qh);
        state.newest += 1;
        let id = state.newest;
        state.islands.push((id, surface.clone()));
        let layer = self.layers.create_layer_surface(&self.qh, surface, Layer::Overlay, Some(NAMESPACE), on.as_ref());
        layer.set_anchor(Anchor::TOP);
        // Where the bar is, not below it.
        layer.set_exclusive_zone(-1);
        layer.set_keyboard_interactivity(KeyboardInteractivity::None);
        let sheet = self.sheet(id, Role::Layer(layer), &state, logical, size)?;
        sheet.surface().commit();
        self.flush();
        Ok(sheet)
    }

    /// Which of the island's surfaces is used from now on. The others only show it.
    pub fn front(&self, sheet: &Sheet) {
        self.state.borrow_mut().front = sheet.id;
    }

    /// A window of a fixed size, which Hyprland lets float for that.
    pub fn window(&self, title: &str, logical: (u32, u32), size: (u16, u16)) -> Result<Sheet> {
        let mut state = self.state.borrow_mut();
        let surface = state.compositor.create_surface(&self.qh);
        state.settings = Some(surface.clone());
        let window = self.xdg.create_window(surface, WindowDecorations::None, &self.qh);
        window.set_title(title);
        window.set_app_id(APP);
        window.set_min_size(Some(logical));
        window.set_max_size(Some(logical));
        let sheet = self.sheet(0, Role::Window(window), &state, logical, size)?;
        sheet.surface().commit();
        self.flush();
        Ok(sheet)
    }

    /// Lets the compositor move the window until the button is let go.
    pub fn drag(&self, window: &Window) {
        let state = self.state.borrow();
        if let Some(seat) = &state.seat {
            window.move_(seat, state.serial);
        }
        self.flush();
    }

    /// The part of a surface that takes the mouse: x, y, width and height.
    pub fn take_mouse(&self, sheet: &Sheet, (x, y, w, h): (i32, i32, i32, i32)) -> Result<()> {
        let region = Region::new(&self.state.borrow().compositor).map_err(failed)?;
        if w > 0 && h > 0 {
            region.add(x, y, w, h);
        }
        sheet.surface().set_input_region(Some(region.wl_region()));
        self.commit(sheet);
        Ok(())
    }

    /// Before the first answer of the compositor there is nothing to commit to.
    fn commit(&self, sheet: &Sheet) {
        if self.state.borrow().ready.contains(sheet.surface()) {
            sheet.surface().commit();
        }
        self.flush();
    }

    /// Keeps the mouse and the keyboard to this surface until the user clicks
    /// elsewhere, which `Input::Dismissed` tells, or lets go of them.
    pub fn hold(&self, sheet: &Sheet, on: bool) -> bool {
        let made = {
            let mut state = self.state.borrow_mut();
            if let Some(old) = state.grab.take() {
                old.destroy();
            }
            state.grab = state.grabs.as_ref().filter(|_| on).map(|all| all.create_grab(&self.qh, ()));
            state.grab.clone()
        };
        self.keyboard(sheet, if made.is_some() { Keys::Keep } else { Keys::None });
        if let Some(grab) = &made {
            grab.add_surface(sheet.surface());
            grab.commit();
        }
        self.flush();
        made.is_some()
    }

    pub fn keyboard(&self, sheet: &Sheet, want: Keys) {
        if let Role::Layer(l) = &sheet.role {
            l.set_keyboard_interactivity(match want {
                Keys::None => KeyboardInteractivity::None,
                Keys::Take => KeyboardInteractivity::Exclusive,
                Keys::Keep => KeyboardInteractivity::OnDemand,
            });
            self.commit(sheet);
        }
    }

    /// Shows rows `from..to` of `pixels`, which start at the top. The rest stays.
    pub fn present(&self, sheet: &mut Sheet, pixels: &[u8], width: u16, from: u16, to: u16) -> Result<()> {
        // Drawn for a size it no longer has, or too early. It is drawn again.
        if width != sheet.size.0 || to > sheet.size.1 || !self.state.borrow().ready.contains(sheet.surface()) {
            return Ok(());
        }
        let row = usize::from(width) * 4;
        let part = |a: u16, b: u16| usize::from(a) * row..usize::from(b) * row;
        sheet.whole[part(from, to)].copy_from_slice(&pixels[part(from, to)]);
        for (_, old) in &mut sheet.buffers {
            *old = if old.0 == old.1 { (from, to) } else { (old.0.min(from), old.1.max(to)) };
        }
        // One the compositor is done with, or else one more.
        let free = (0..sheet.buffers.len()).find(|i| sheet.pool.canvas(&sheet.buffers[*i].0).is_some());
        let at = match free {
            Some(at) => at,
            None => {
                let (w, h) = (i32::from(sheet.size.0), i32::from(sheet.size.1));
                let (new, _) = sheet.pool.create_buffer(w, h, w * 4, wl_shm::Format::Argb8888).map_err(failed)?;
                sheet.buffers.push((new, (0, sheet.size.1)));
                sheet.buffers.len() - 1
            }
        };
        let (buffer, old) = &mut sheet.buffers[at];
        let rows = part(old.0, old.1);
        if let Some(canvas) = sheet.pool.canvas(buffer) {
            canvas[rows.clone()].copy_from_slice(&sheet.whole[rows]);
        }
        *old = (0, 0);
        buffer.attach_to(match &sheet.role {
            Role::Layer(l) => l.wl_surface(),
            Role::Window(w) => w.wl_surface(),
        }).map_err(failed)?;
        // After a new size all of it is new to the compositor.
        sheet.surface().damage_buffer(0, from.into(), width.into(), (to - from).into());
        sheet.surface().commit();
        self.flush();
        Ok(())
    }

    /// Forgets a surface that is about to go. No leaving is told for one that is
    /// gone, so what was going on there ends here.
    fn forget(&self, sheet: &Sheet) {
        let mut state = self.state.borrow_mut();
        let which = state.which(sheet.surface());
        state.ready.retain(|s| s != sheet.surface());
        let Some(on) = which else { return };
        match on {
            On::Island(id) => {
                state.islands.retain(|i| i.0 != id);
                // Nothing goes on at one that only shows it.
                if id != state.front {
                    state.mouse_on = state.mouse_on.filter(|m| m.0 != on);
                    return;
                }
            }
            On::Settings => state.settings = None,
        }
        if state.mouse_on.is_some_and(|m| m.0 == on) {
            state.lose_mouse();
        }
        if state.keys_on == which {
            state.lose_keys();
        } else if on != On::Settings {
            // They may have been asked for and not come yet.
            state.news.push_back(Input::Focus(on, false));
        }
    }

    /// Hands over what happened since the last call.
    pub fn news(&self) -> Result<VecDeque<Input>> {
        let mut state = self.state.borrow_mut();
        self.queue.borrow_mut().dispatch_pending(&mut state).map_err(failed)?;
        let now = Instant::now();
        if let Some((_, every)) = state.repeat {
            if let Some((on, _, press, at)) = &mut state.held {
                if *at <= now {
                    *at = now + every;
                    let again = Input::Key(*on, press.clone());
                    state.news.push_back(again);
                }
            }
        }
        Ok(std::mem::take(&mut state.news))
    }

    /// When a held key counts again.
    pub fn next(&self) -> Option<Instant> {
        self.state.borrow().held.as_ref().map(|h| h.3)
    }

    /// Sleeps in `wait`, which says whether the compositor has something.
    pub fn sleep(&self, wait: impl FnOnce(RawFd) -> bool) -> Result<()> {
        self.flush();
        // Closing a surface leaves some without the compositor.
        if !self.state.borrow().news.is_empty() {
            return Ok(());
        }
        let Some(guard) = self.queue.borrow().prepare_read() else { return Ok(()) };
        if wait(guard.connection_fd().as_raw_fd()) {
            match guard.read() {
                Ok(_) => {}
                Err(wayland_client::backend::WaylandError::Io(e)) if e.kind() == std::io::ErrorKind::WouldBlock => {}
                Err(e) => return Err(failed(e)),
            }
        }
        Ok(())
    }
}

fn place(event: &PointerEvent) -> (f32, f32) {
    (event.position.0 as f32, event.position.1 as f32)
}

/// Steps of a wheel as they are, and pixels of a touchpad as parts of a step.
fn turned(steps: i32, pixels: f64) -> f32 {
    /// What one notch of a wheel is in pixels, for libinput.
    const NOTCH: f64 = 15.0;
    if steps != 0 { steps as f32 } else { (pixels / NOTCH * 120.0) as f32 }
}

impl PointerHandler for State {
    fn pointer_frame(&mut self, conn: &Connection, _: &QueueHandle<Self>, _: &wl_pointer::WlPointer, events: &[PointerEvent]) {
        for e in events {
            let Some(on) = self.which(&e.surface) else { continue };
            let at = place(e);
            self.mouse_on = (!matches!(e.kind, PointerEventKind::Leave { .. })).then_some((on, at));
            let news = match &e.kind {
                PointerEventKind::Enter { .. } => {
                    if let Some(pointer) = &self.pointer {
                        let _ = pointer.set_cursor(conn, CursorIcon::Default);
                    }
                    Input::Enter(on, at)
                }
                PointerEventKind::Leave { .. } => Input::Leave(on),
                PointerEventKind::Motion { .. } => Input::Move(on, at),
                PointerEventKind::Press { button, serial, .. } => {
                    self.serial = *serial;
                    Input::Down(on, *button, at)
                }
                PointerEventKind::Release { button, .. } => Input::Up(on, *button, at),
                PointerEventKind::Axis { horizontal, vertical, .. } => {
                    let (x, y) = (turned(horizontal.value120, horizontal.absolute), turned(vertical.value120, vertical.absolute));
                    // With Shift, a wheel moves sideways, as everywhere else.
                    let shift = self.mods.shift;
                    if x != 0.0 {
                        self.news.push_back(Input::Wheel { on, sideways: true, by: x });
                    }
                    if y == 0.0 {
                        continue;
                    }
                    Input::Wheel { on, sideways: shift, by: if shift { y } else { -y } }
                }
            };
            self.news.push_back(news);
        }
    }
}

impl KeyboardHandler for State {
    fn enter(
        &mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_keyboard::WlKeyboard, surface: &WlSurface, _: u32, _: &[u32], _: &[Keysym],
    ) {
        self.keys_on = self.which(surface);
        if let Some(on) = self.keys_on {
            self.news.push_back(Input::Focus(on, true));
        }
    }

    fn leave(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_keyboard::WlKeyboard, _: &WlSurface, _: u32) {
        self.lose_keys();
    }

    fn press_key(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_keyboard::WlKeyboard, _: u32, event: KeyEvent) {
        let Some(on) = self.keys_on else { return };
        let press = Press::new(&event, self.mods);
        if let Some((delay, _)) = self.repeat.filter(|_| press.repeats()) {
            self.held = Some((on, event.raw_code, press.clone(), Instant::now() + delay));
        }
        self.news.push_back(Input::Key(on, press));
    }

    /// Newer compositors count for us.
    fn repeat_key(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_keyboard::WlKeyboard, _: u32, event: KeyEvent) {
        self.held = None;
        if let Some(on) = self.keys_on {
            self.news.push_back(Input::Key(on, Press::new(&event, self.mods)));
        }
    }

    fn release_key(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_keyboard::WlKeyboard, _: u32, event: KeyEvent) {
        if self.held.as_ref().is_some_and(|h| h.1 == event.raw_code) {
            self.held = None;
        }
    }

    fn update_modifiers(
        &mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_keyboard::WlKeyboard, _: u32, mods: Modifiers, _: RawModifiers, _: u32,
    ) {
        self.mods = mods;
        // What is held would now be another key.
        self.held = None;
    }

    fn update_repeat_info(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_keyboard::WlKeyboard, info: RepeatInfo) {
        self.repeat = match info {
            RepeatInfo::Repeat { rate, delay } => {
                Some((Duration::from_millis(delay.into()), Duration::from_secs(1) / rate.get()))
            }
            RepeatInfo::Disable => None,
        };
        if self.repeat.is_none() {
            // It would be due forever.
            self.held = None;
        }
    }
}

impl SeatHandler for State {
    fn seat_state(&mut self) -> &mut SeatState {
        &mut self.seats
    }

    fn new_seat(&mut self, _: &Connection, _: &QueueHandle<Self>, _: wl_seat::WlSeat) {}

    fn new_capability(&mut self, _: &Connection, qh: &QueueHandle<Self>, seat: wl_seat::WlSeat, what: Capability) {
        if what == Capability::Keyboard && self.keyboard.is_none() {
            self.keyboard = self.seats.get_keyboard(qh, &seat, None).ok();
        }
        if what == Capability::Pointer && self.pointer.is_none() {
            let cursor: WlSurface = self.compositor.create_surface(qh);
            self.pointer = self.seats.get_pointer_with_theme::<_, ()>(qh, &seat, self.shm.wl_shm(), cursor, ThemeSpec::default()).ok();
        }
        self.seat = Some(seat);
    }

    fn remove_capability(&mut self, _: &Connection, _: &QueueHandle<Self>, _: wl_seat::WlSeat, what: Capability) {
        if what == Capability::Keyboard {
            if let Some(keyboard) = self.keyboard.take() {
                keyboard.release();
            }
            self.lose_keys();
        }
        if what == Capability::Pointer {
            self.pointer = None;
            self.lose_mouse();
        }
    }

    fn remove_seat(&mut self, _: &Connection, _: &QueueHandle<Self>, _: wl_seat::WlSeat) {}
}

impl LayerShellHandler for State {
    fn closed(&mut self, _: &Connection, _: &QueueHandle<Self>, layer: &LayerSurface) {
        if let Some(on) = self.which(layer.wl_surface()) {
            self.news.push_back(Input::Closed(on));
        }
    }

    fn configure(&mut self, _: &Connection, _: &QueueHandle<Self>, layer: &LayerSurface, _: LayerSurfaceConfigure, _: u32) {
        self.configured(layer.wl_surface());
    }
}

impl WindowHandler for State {
    fn request_close(&mut self, _: &Connection, _: &QueueHandle<Self>, window: &Window) {
        if let Some(on) = self.which(window.wl_surface()) {
            self.news.push_back(Input::Closed(on));
        }
    }

    fn configure(&mut self, _: &Connection, _: &QueueHandle<Self>, window: &Window, _: WindowConfigure, _: u32) {
        self.configured(window.wl_surface());
    }
}

impl OutputHandler for State {
    fn output_state(&mut self) -> &mut OutputState {
        &mut self.outputs
    }

    fn new_output(&mut self, _: &Connection, _: &QueueHandle<Self>, _: wl_output::WlOutput) {
        self.news.push_back(Input::Screens);
    }

    fn update_output(&mut self, _: &Connection, _: &QueueHandle<Self>, _: wl_output::WlOutput) {
        self.news.push_back(Input::Screens);
    }

    fn output_destroyed(&mut self, _: &Connection, _: &QueueHandle<Self>, _: wl_output::WlOutput) {
        self.news.push_back(Input::Screens);
    }
}

/// Hyprland itself says what the scale is, and the loop keeps its own beat.
impl CompositorHandler for State {
    fn scale_factor_changed(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &WlSurface, _: i32) {}
    fn transform_changed(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &WlSurface, _: wl_output::Transform) {}
    fn frame(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &WlSurface, _: u32) {}
    fn surface_enter(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &WlSurface, _: &wl_output::WlOutput) {}
    fn surface_leave(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &WlSurface, _: &wl_output::WlOutput) {}
}

impl ShmHandler for State {
    fn shm_state(&mut self) -> &mut Shm {
        &mut self.shm
    }
}

impl ProvidesRegistryState for State {
    fn registry(&mut self) -> &mut RegistryState {
        &mut self.registry
    }
    registry_handlers![OutputState, SeatState];
}

impl AsMut<SimpleGlobal<WpViewporter, 1>> for State {
    fn as_mut(&mut self) -> &mut SimpleGlobal<WpViewporter, 1> {
        &mut self.viewporter
    }
}

delegate_registry!(State);
/// Hyprland's own protocol, with which the panels of the shell close when the
/// user clicks elsewhere (protocols/hyprland-focus-grab-v1.xml).
#[allow(non_camel_case_types, non_upper_case_globals, clippy::all)]
mod grab {
    use wayland_client;
    use wayland_client::protocol::*;

    pub mod __interfaces {
        use wayland_client::protocol::__interfaces::*;
        wayland_scanner::generate_interfaces!("protocols/hyprland-focus-grab-v1.xml");
    }
    use self::__interfaces::*;
    wayland_scanner::generate_client_code!("protocols/hyprland-focus-grab-v1.xml");
}

impl Dispatch<HyprlandFocusGrabV1, ()> for State {
    fn event(
        me: &mut Self, of: &HyprlandFocusGrabV1, event: hyprland_focus_grab_v1::Event, _: &(), _: &Connection, _: &QueueHandle<Self>,
    ) {
        // One that was let go of already has nothing more to say.
        if matches!(event, hyprland_focus_grab_v1::Event::Cleared) && me.grab.as_ref() == Some(of) {
            me.news.push_back(Input::Dismissed);
        }
    }
}

wayland_client::delegate_noop!(State: HyprlandFocusGrabManagerV1);
wayland_client::delegate_noop!(State: WpViewporter);
wayland_client::delegate_noop!(State: WpViewport);
smithay_client_toolkit::delegate_dispatch2!(State);
