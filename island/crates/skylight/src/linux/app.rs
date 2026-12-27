//! The loop that waits for the mouse, timers and news, and puts frames on
//! screen.

use super::{with, App, Timer, IDLE};
use crate::boot;
use crate::config::Hide;
use crate::island::state::View;
use crate::settings::{Settings, ESCAPE};
use crate::sources::Desktop;
use crate::window::{Closed, Manners, Shows, Windows, CANVAS};
use crate::wire::{Input, Keys, On, Wire};
use std::cell::{Cell, RefCell};
use std::collections::HashMap;
use std::io::{Read, Write};
use std::os::fd::{AsRawFd, RawFd};
use std::os::unix::net::UnixStream;
use std::sync::atomic::{AtomicBool, AtomicI32, Ordering::Relaxed};
use std::rc::Rc;
use std::sync::Arc;
use std::time::{Duration, Instant};
use tiny_skia::Pixmap;
use windows::core::{Error, Result};
use windows::Foundation::Numerics::Vector3;
use windows::UI::Composition::{Compositor, ContainerVisual};

/// Fonts most systems have. Inter is built in, so it has no name here.
pub(super) const FONTS: [(&str, Option<&str>); 5] = [
    ("Inter", None),
    ("Ubuntu", Some("Ubuntu")),
    ("Noto Sans", Some("Noto Sans")),
    ("Serif", Some("DejaVu Serif")),
    ("Mono", Some("DejaVu Sans Mono")),
];
pub(super) const LIKE_SYSTEM: &str = "Like the system";
pub(super) const UNANIMATED: &str = "Animations are switched off in the system settings";
/// Frames without a change before looking less often.
const STILL: u32 = 60;
/// How long the island takes to look as before once the user turns away from it.
const SETTLE: Duration = Duration::from_millis(600);

static QUIT: AtomicBool = AtomicBool::new(false);
/// To be started again once everything of this run is gone.
static AFRESH: AtomicBool = AtomicBool::new(false);
/// What a signal wakes the loop with.
static WAKE: AtomicI32 = AtomicI32::new(-1);

/// What is asked for once the island has the keyboard. `Keep` lets a click
/// elsewhere take it, and `Take` holds it until the user is done writing.
const WRITING: Keys = Keys::Keep;

thread_local! {
    /// Where the pointer is on the monitor, in pixels, while it is over the island.
    /// Elsewhere the desktop tells nobody.
    static POINTER: Cell<Option<(i32, i32)>> = const { Cell::new(None) };
    /// Held now, and pressed since that was last asked.
    static BUTTON: Cell<(bool, bool)> = const { Cell::new((false, false)) };
}

/// Nothing is needed to give the keyboard back: once the layer wants none,
/// Hyprland returns it to the window before.
pub(super) struct Before;

/// The minute, and the song with whether it plays.
type Mark = (i64, Option<(String, bool)>);

/// What has to live as long as the island does.
pub(super) struct Host {
    c: Compositor,
    root: RefCell<Option<ContainerVisual>>,
    /// Pixels between the top of the window and the canvas.
    top: Cell<f32>,
    /// Out of the way when last looked at.
    gone: Cell<bool>,
    /// What the other monitors show meanwhile, and what tells whether that is
    /// still true.
    closed: RefCell<Option<(Closed, Mark)>>,
    /// When it looks as before again, or nothing while the user is at it.
    calm: Cell<Option<Instant>>,
    /// The monitors that show it, as the shell was told.
    places: RefCell<Vec<String>>,
    timers: RefCell<HashMap<usize, (Duration, Instant)>>,
    /// Read end of the line other threads wake the loop with.
    news: UnixStream,
    wake: Arc<UnixStream>,
}

impl Host {
    pub(super) fn show(&self, root: &ContainerVisual) -> Result<()> {
        *self.root.borrow_mut() = Some(root.clone());
        Ok(())
    }

    /// A floating island hangs a little lower than the top of the window.
    fn settle(&self, top: f32) {
        if self.top.replace(top) != top {
            if let Some(root) = self.root.borrow().as_ref() {
                let _ = root.SetOffset(Vector3 { x: 0.0, y: top, z: 0.0 });
            }
        }
    }

    /// Writes a byte when events are waiting.
    pub(super) fn waker(&self, _: &Windows) -> Box<dyn Fn() + Send + Sync> {
        let wake = self.wake.clone();
        Box::new(move || {
            // A full line means the loop has been told already.
            let _ = (&*wake).write(&[1]);
        })
    }
}

pub(super) fn open() -> Result<(Windows, Compositor, Host)> {
    let windows = Windows::create()?;
    let compositor = Compositor::new()?;
    let (news, wake) = UnixStream::pair()?;
    news.set_nonblocking(true)?;
    wake.set_nonblocking(true)?;
    heed_signals(wake.as_raw_fd());
    let host = Host {
        c: compositor.clone(),
        root: RefCell::new(None),
        top: Cell::new(0.0),
        gone: Cell::new(false),
        closed: RefCell::new(None),
        calm: Cell::new(Some(Instant::now())),
        places: RefCell::default(),
        timers: RefCell::default(),
        news,
        wake: Arc::new(wake),
    };
    Ok((windows, compositor, host))
}

/// Whoever runs the island ends it with a signal. It quits as if the user had
/// asked, so the microphone does not stay muted and no plugin goes on alone.
/// `wake` stays open for as long as the program runs, as the sources have it too.
fn heed_signals(wake: RawFd) {
    extern "C" fn end(_: libc::c_int) {
        boot::end();
        // Little else is allowed here. The program must not see it as its own error.
        unsafe {
            let error = *libc::__errno_location();
            libc::write(WAKE.load(Relaxed), [1u8].as_ptr().cast(), 1);
            *libc::__errno_location() = error;
        }
    }
    WAKE.store(wake, Relaxed);
    unsafe {
        let mut how: libc::sigaction = std::mem::zeroed();
        how.sa_sigaction = end as *const () as usize;
        // A second one ends it at once, should quitting take too long.
        how.sa_flags = libc::SA_RESTART | libc::SA_RESETHAND;
        for signal in [libc::SIGTERM, libc::SIGINT, libc::SIGHUP] {
            libc::sigaction(signal, &how, std::ptr::null_mut());
        }
    }
}

pub(super) fn quit() {
    QUIT.store(true, Relaxed);
}

pub(super) fn settings_proc() {}

pub(super) fn pointer() -> Option<(i32, i32)> {
    POINTER.get()
}

/// The button is down, or was since the last call. Only over the island.
pub(super) fn clicked() -> bool {
    let (down, was) = BUTTON.get();
    BUTTON.set((down, false));
    down || was
}

pub(super) fn watch_leave(_: &Windows) -> Result<()> {
    // Wayland always says when the pointer leaves.
    Ok(())
}

/// True when two fingers up scrolls down.
pub(super) fn touchpad_flipped() -> bool {
    const FRESH: Duration = Duration::from_secs(30);
    thread_local!(static KNOWN: Cell<Option<(Instant, bool)>> = const { Cell::new(None) });
    if let Some((_, flipped)) = KNOWN.get().filter(|k| k.0.elapsed() < FRESH) {
        return flipped;
    }
    let flipped = crate::desk::option("input:touchpad:natural_scroll").unwrap_or(false);
    KNOWN.set(Some((Instant::now(), flipped)));
    flipped
}

pub(super) fn animations_on() -> bool {
    let out = std::process::Command::new("gsettings").args(["get", "org.gnome.desktop.interface", "enable-animations"]).output();
    !out.is_ok_and(|o| String::from_utf8_lossy(&o.stdout).trim() == "false")
}

/// Performance mode is on, in which nothing of the shell moves.
pub(super) fn stilled() -> bool {
    let Some(run) = std::env::var_os("XDG_RUNTIME_DIR") else { return false };
    let text = std::fs::read(std::path::Path::new(&run).join("hyprazur-perf.json")).unwrap_or_default();
    serde_json::from_slice::<serde_json::Value>(&text).is_ok_and(|v| v["active"] == true)
}

/// Quits, and begins afresh once all of this run is put away.
pub(super) fn again() {
    AFRESH.store(true, Relaxed);
    quit();
}

pub fn afresh() -> bool {
    AFRESH.load(Relaxed)
}

impl App {
    pub(super) fn start(&self, timer: Timer, after: Duration) {
        self.host.timers.borrow_mut().insert(timer as usize, (after, Instant::now() + after));
    }

    pub(super) fn stop(&self, timer: Timer) {
        self.host.timers.borrow_mut().remove(&(timer as usize));
    }

    /// Takes the keyboard while the user writes, and gives it back after.
    pub(super) fn follow_keys(&mut self) {
        let typing = self.typing();
        if typing && self.keys.is_none() {
            self.keys = Some(Before);
            // Held open, it has the keyboard already.
            if !self.pinned {
                self.windows.keyboard(Keys::Take);
            }
        } else if !typing && self.keys.take().is_some() && !self.pinned {
            self.windows.keyboard(Keys::None);
        }
    }

    /// It got the keyboard, or lost it.
    fn keys_moved(&mut self, here: bool) -> Result<()> {
        if !here {
            if self.pinned {
                return self.unfocused();
            }
            self.windows.keyboard(Keys::None);
            return self.unfocused();
        }
        if self.typing() {
            self.windows.keyboard(WRITING);
        }
        Ok(())
    }

    /// The mouse went without leaving, last seen at `x`.
    fn mouse_lost(&mut self, x: f32) -> Result<()> {
        if self.pressed {
            // Nobody let go on purpose, so this is neither a click nor a gesture.
            // Sliders stay where they are, and there are no buttons up there.
            (self.spent, self.press, self.pull) = (true, None, Default::default());
            self.up(x, -1000.0)?;
        }
        self.left_island()
    }

    /// What Windows would send to the island's window.
    pub(super) fn desktop(&mut self, news: Desktop) -> Result<()> {
        match news {
            Desktop::Key(id) => {
                // Not on another monitor than the one the user is looking at.
                if !self.in_use() && self.windows.to_user()? {
                    self.moved_over()?;
                    self.look_around()?;
                }
                self.key(id)
            }
            Desktop::Again => self.open_settings(crate::views::menu::Page::Look),
            Desktop::Ask(what) => self.asked_for(&what),
            Desktop::Power => self.powered(),
            Desktop::Windows => {
                // Hyprland's settings change with performance mode.
                if self.config.motion == crate::config::Motion::On {
                    self.ui.motion = !stilled();
                }
                self.follow_user()?;
                self.look_in_front()
            }
        }
    }

    /// Goes where the user is, but never from under their hands.
    pub(super) fn follow_user(&mut self) -> Result<()> {
        let c = &self.config;
        self.windows.behave(Manners { over: c.fullscreen, hide: c.hide, edge: c.edge, wide: self.usual.max(IDLE.0) });
        self.windows.muster();
        // What fills the screen covers it there, and it is needed elsewhere.
        if self.windows.several() && self.unseen() && self.windows.strays() && (self.hover || self.open()) {
            POINTER.set(None);
            self.hover = false;
            self.dismissed()?;
        }
        // An alert is on all of them already.
        let busy = if self.windows.several() { self.in_use() || POINTER.get().is_some() } else { self.hover || self.typing() || self.open() };
        crate::desk::trail(self.hiding() == Hide::Apps && !self.unseen() && self.windows.loose());
        if self.windows.missing() {
            self.windows.lost();
        }
        if self.windows.join() {
            // The bar came or went, and with it the island's own body.
            self.windows.place()?;
            self.shown = None;
            self.refresh()?;
        }
        if self.windows.outgrown() {
            return self.display_changed();
        }
        if busy || !self.windows.strays() {
            return Ok(());
        }
        POINTER.set(None);
        self.windows.follow()?;
        self.moved_over()
    }

    /// It is used on another monitor now.
    fn moved_over(&mut self) -> Result<()> {
        self.shown = None;
        self.look_in_front()?;
        self.refresh()
    }

    fn open(&self) -> bool {
        matches!(self.state.view(), View::Expanded(_))
    }

    /// The user is at it, so it stays where it is.
    fn in_use(&self) -> bool {
        self.hover || self.pressed || self.pinned || self.typing() || self.open() && self.state.wanted()
    }

    /// The mouse is at `at` on a monitor that only showed the island. True if it
    /// is used there from now on.
    fn take_over(&mut self, id: u32, at: (f32, f32)) -> Result<bool> {
        if self.in_use() {
            return Ok(false);
        }
        let called = self.windows.take(id)?;
        self.moved_over()?;
        if called {
            // This is the edge of the screen, and the island is yet to come.
            let part = |v: f32| (v * self.windows.scale) as i32;
            POINTER.set(Some((self.windows.origin() + part(at.0), part(at.1))));
            self.look_around()?;
        }
        Ok(!called)
    }

    /// Brings the other monitors up to date, on which the island only shows.
    /// While the user is at it here, they keep it as it was before, for as long
    /// as that is true. After that their bars take over.
    fn spread(&mut self, island: &Screen, fresh: Option<(u16, u16)>) -> Result<()> {
        let (host, now) = (&self.host, Instant::now());
        if self.windows.several() {
            let (open, view) = (self.open(), self.state.view());
            let card = open && !self.state.wanted();
            if !card && (self.in_use() || self.pull.busy()) {
                host.calm.set(None);
            } else if host.calm.get().is_none() {
                host.calm.set(Some(now + SETTLE.mul_f32(self.ui.pace.max(0.1))));
            }
            let calm = host.calm.get().is_some_and(|t| t <= now);
            let mark = self.mark();
            let mut closed = host.closed.borrow_mut();
            // Not while a card is still closing.
            let low = island.lit <= self.windows.px(self.windows.top() + crate::views::PILL * 1.5) as usize;
            if calm && !open && view != View::Hidden && low {
                match closed.as_mut().filter(|_| fresh.is_none()) {
                    Some(old) => old.1 = mark.clone(),
                    None => {
                        let pixels = island.sent[..island.lit * usize::from(island.size.0) * 4].to_vec();
                        *closed = Some((Closed { pixels, area: self.windows.area() }, mark.clone()));
                    }
                }
            }
            let want = match &*closed {
                _ if card => Shows::Live,
                // Called up over windows, it is still in its place elsewhere.
                _ if calm && !self.gone() => Shows::Live,
                Some(old) if old.1 == mark => Shows::Closed,
                _ => Shows::Nothing,
            };
            self.windows.spread(&island.sent, fresh, want, card, closed.as_ref().map(|c| &c.0))?;
        } else {
            *host.closed.borrow_mut() = None;
        }
        let places = self.windows.places();
        if *host.places.borrow() != places {
            host.places.replace(places);
            self.publish_place();
        }
        Ok(())
    }

    fn mark(&self) -> Mark {
        let timed = self.config.bar_clock || self.config.bar_date;
        let music = self.views.music.as_ref().filter(|_| self.config.music).map(|m| m.track());
        (if timed { crate::sources::ai::now() / 60 } else { 0 }, music.map(|t| (t.title.clone(), t.playing)))
    }

    /// Makes way for a window that fills the screen the island is on now.
    pub(super) fn look_in_front(&mut self) -> Result<()> {
        self.filled(self.front_fills())
    }

    /// Whether the window in front, where the island is, fills the screen.
    fn front_fills(&self) -> bool {
        crate::desk::full(&self.windows.whole(self.windows.on_screen(0.0, CANVAS.0, crate::views::PILL)))
    }

    /// A window that fills the screen came to the front, or left.
    fn filled(&mut self, full: bool) -> Result<()> {
        if full == self.fullscreen {
            return Ok(());
        }
        self.fullscreen = full;
        self.windows.show(!self.unseen());
        self.follow_music();
        self.look()?;
        self.refresh()
    }

    /// Pointer inside the input area in DIPs, if it is over it.
    pub(super) fn cursor(&self) -> Option<(f32, f32)> {
        let (x, y) = self.inside(POINTER.get()?)?;
        Some((x as f32 / self.ui.scale, y as f32 / self.ui.scale))
    }

    /// A place on the monitor, from the corner of the part of the island
    /// that takes the mouse.
    fn inside(&self, (x, y): (i32, i32)) -> Option<(i32, i32)> {
        let left = self.windows.origin();
        let area = self.windows.area();
        let (x, y) = (x - left - area.0, y - area.1);
        (x >= 0 && x < area.2 && y >= 0 && y < area.3).then_some((x, y))
    }

    /// Window pixels to the coordinates the app works in.
    fn at(&self, (x, y): (f32, f32)) -> (f32, f32) {
        (x / self.ui.scale - self.start_x, y / self.ui.scale - self.windows.top())
    }

    /// Draws the windows in which something changed.
    fn draw(&mut self, screens: &mut Screens) -> Result<()> {
        let c = &self.host.c;
        self.host.settle(self.windows.px(self.windows.top()) as f32);
        screens.island.again |= self.windows.anew();
        let fresh = Cell::new(None);
        screens.moving = c.advance();
        let island = &mut screens.island;
        let size = self.windows.size();
        match self.host.root.borrow().as_ref() {
            Some(root) if self.windows.shown() => {
                if island.stale(size, c.version(root)) {
                    island.draw(c, root, size, |p, from, to| {
                        fresh.set(Some((from, to)));
                        self.windows.present(p, size.0, from, to)
                    })?;
                }
            }
            _ => island.same = island.same.saturating_add(1),
        }
        match &self.settings {
            Some(s) => {
                let f = &s.frame;
                if screens.settings.stale(f.size, c.version(&f.root)) {
                    screens.settings.draw(c, &f.root, f.size, |p, from, to| f.present(p, f.size.0, from, to))?;
                }
            }
            // It is large, and rarely open.
            None if screens.settings.size != (0, 0) => {
                screens.settings = Screen::new()?;
                crate::thrift::rest();
            }
            None => {}
        }
        screens.drawn = c.clock();
        self.spread(&screens.island, fresh.get())
    }

    /// How often to draw what moves now, in frames of the display.
    fn pace(&self, screens: &Screens, frame: Duration) -> u32 {
        // About thirty a second is plenty for a slow turn, and for snow.
        let calm = (Duration::from_millis(33).as_secs_f32() / frame.as_secs_f32()).round().max(1.0) as u32;
        match (screens.island.same.min(screens.settings.same) > STILL, self.host.c.lively()) {
            // Moving where nobody sees it, until something else happens.
            (true, _) if screens.drawn == self.host.c.clock() => 6,
            (_, false) => calm,
            _ => 1,
        }
    }
}

struct Screens {
    island: Screen,
    settings: Screen,
    moving: bool,
    /// The last change there was when they were drawn.
    drawn: u64,
}

/// The last frame of a window.
struct Screen {
    picture: Pixmap,
    sent: Vec<u8>,
    size: (u16, u16),
    /// Send everything, whatever was sent before.
    again: bool,
    /// Frames in a row in which nothing changed.
    same: u32,
    /// The last change that is on it.
    version: u64,
    /// Rows from the top that had something on them.
    lit: usize,
}

impl Screen {
    fn new() -> Result<Self> {
        let picture = Pixmap::new(1, 1).ok_or_else(|| Error::new("no memory"))?;
        Ok(Self { picture, sent: vec![], size: (0, 0), again: true, same: STILL + 1, version: 0, lit: 0 })
    }

    /// True if it must be drawn to show `version`.
    fn stale(&mut self, size: (u16, u16), version: u64) -> bool {
        let new = std::mem::replace(&mut self.version, version) != version;
        self.same = if new { 0 } else { self.same.saturating_add(1) };
        new || self.again || self.size != size
    }

    fn draw(
        &mut self, c: &Compositor, root: &ContainerVisual, size: (u16, u16), send: impl FnOnce(&[u8], u16, u16) -> Result<()>,
    ) -> Result<()> {
        let (width, height) = size;
        if self.size != size {
            self.sent = vec![0; width as usize * height as usize * 4];
            self.size = size;
            self.again = true;
        }
        let row = width as usize * 4;
        // A closed island takes few of the rows, and all below stay empty. When
        // it reaches the last one it may go on, so then all are drawn.
        const AIR: usize = 24;
        let full = height as usize;
        let mut rows = if self.again { full } else { (self.lit + AIR).next_multiple_of(64).min(full) };
        loop {
            if (self.picture.width(), self.picture.height()) != (width.into(), rows as u32) {
                let new = Pixmap::new(width.into(), rows as u32);
                self.picture = new.ok_or_else(|| Error::new("window too large"))?;
            } else {
                self.picture.fill(tiny_skia::Color::TRANSPARENT);
            }
            c.render(root, &mut self.picture);
            let last = self.picture.data().chunks_exact(row).rposition(|r| r.iter().any(|v| *v != 0));
            self.lit = last.map_or(0, |l| l + 1);
            if rows == full || self.lit < rows {
                break;
            }
            rows = full;
        }
        // Wayland wants blue first.
        for p in self.picture.data_mut().chunks_exact_mut(4) {
            p.swap(0, 2);
        }
        let new = self.picture.data();
        let differs = |y: &usize| new[y * row..][..row] != self.sent[y * row..][..row];
        let span = if self.again {
            Some((0, rows - 1))
        } else {
            let first = (0..rows).find(differs);
            first.map(|a| (a, (0..rows).rfind(differs).unwrap_or(a)))
        };
        self.again = false;
        if let Some((from, to)) = span {
            send(new, from as u16, to as u16 + 1)?;
            self.sent[from * row..(to + 1) * row].copy_from_slice(&new[from * row..(to + 1) * row]);
        }
        Ok(())
    }
}

/// Buttons of the mouse, as the kernel numbers them.
const LEFT: u32 = 0x110;
const RIGHT: u32 = 0x111;

struct Loop {
    wire: Rc<Wire>,
    /// Last move over the settings window, passed on once nothing newer waits.
    over: Option<(f32, f32)>,
}

/// For what the mouse does. Out of the way, the edge only waits for a call.
fn live(f: impl FnOnce(&mut App) -> Result<()>) -> Option<Result<()>> {
    with(|a| if a.gone() { Ok(()) } else { f(a) })
}

/// Pixels of the window for a place in the layer.
fn pixels(a: &App, (x, y): (f32, f32)) -> (f32, f32) {
    (x * a.windows.scale, y * a.windows.scale)
}

/// Remembers where the pointer is now.
fn seen(at: (f32, f32)) {
    let on = with(|a| {
        let (x, y) = pixels(a, at);
        (a.windows.origin() + x as i32, y as i32)
    });
    POINTER.set(on);
}

impl Loop {
    fn event(&mut self, event: Input, screens: &mut Screens) -> Option<Result<()>> {
        if !matches!(event, Input::Move(On::Settings, _)) {
            report(self.catch_up());
        }
        let event = self.twin(event)?;
        match event {
            Input::Move(On::Island(_), at) | Input::Enter(On::Island(_), at) => {
                seen(at);
                live(|a| { let (x, y) = a.at(pixels(a, at)); a.moved(x, y) })
            }
            Input::Wheel { on: On::Island(_), sideways, by } => live(|a| a.wheel(by, sideways)),
            Input::Down(On::Island(_), LEFT, at) => {
                seen(at);
                BUTTON.set((true, true));
                live(|a| { let (x, y) = a.at(pixels(a, at)); a.down(x, y) })
            }
            Input::Up(On::Island(_), LEFT, at) => {
                BUTTON.set((false, BUTTON.get().1));
                live(|a| { let (x, y) = a.at(pixels(a, at)); a.up(x, y) })
            }
            Input::Up(On::Island(_), RIGHT, _) => live(App::settings),
            Input::Leave(On::Island(_)) => {
                POINTER.set(None);
                live(App::left_island)
            }
            Input::Lost(On::Island(_), at) => {
                POINTER.set(None);
                BUTTON.set((false, false));
                with(|a| { let (x, _) = a.at(pixels(a, at)); a.mouse_lost(x) })
            }
            Input::Ready(On::Island(_)) => {
                screens.island.again = true;
                None
            }
            Input::Ready(On::Settings) => {
                screens.settings.again = true;
                None
            }
            Input::Closed(On::Island(_)) => {
                POINTER.set(None);
                with(|a| a.windows.lost());
                None
            }
            Input::Dismissed => with(App::dismissed),
            Input::Screens => {
                crate::desk::refresh();
                screens.island.again = true;
                with(App::follow_user)
            }
            Input::Focus(On::Island(_), here) => with(|a| a.keys_moved(here)),
            Input::Key(On::Island(_), press) => {
                for unit in press.text() {
                    if let Some(Err(e)) = with(|a| a.typed(unit)) {
                        return Some(Err(e));
                    }
                }
                None
            }
            Input::Down(On::Island(_), ..) | Input::Up(On::Island(_), ..) => None,
            event => self.adjust(event),
        }
    }

    /// Something happened where the island only shows. The mouse makes that the
    /// place where it is used. Gives back what is still to be dealt with.
    fn twin(&mut self, event: Input) -> Option<Input> {
        let (Input::Enter(On::Island(id), _) | Input::Leave(On::Island(id)) | Input::Lost(On::Island(id), _) | Input::Move(On::Island(id), _)
        | Input::Down(On::Island(id), ..) | Input::Up(On::Island(id), ..) | Input::Wheel { on: On::Island(id), .. } | Input::Key(On::Island(id), _)
        | Input::Focus(On::Island(id), _) | Input::Ready(On::Island(id)) | Input::Closed(On::Island(id))) = event
        else {
            return Some(event);
        };
        if with(|a| a.windows.twin(id)) != Some(true) {
            return Some(event);
        }
        match event {
            Input::Enter(_, at) | Input::Move(_, at) | Input::Down(_, _, at) => match with(|a| a.take_over(id, at)) {
                Some(Ok(true)) => return Some(event),
                Some(Err(e)) => report(Some(Err(e))),
                _ => {}
            },
            Input::Ready(_) => { with(|a| a.windows.ready(id)); }
            Input::Closed(_) => { with(|a| a.windows.dropped(id)); }
            _ => {}
        }
        None
    }

    /// Passes the last move on to the settings window.
    fn catch_up(&mut self) -> Option<Result<()>> {
        let (x, y) = self.over.take()?;
        with(|a| a.adjust(|settings, ui| settings.moved(ui, x, y)))
    }

    /// What happens to the settings window.
    fn adjust(&mut self, event: Input) -> Option<Result<()>> {
        match event {
            Input::Move(_, at) | Input::Enter(_, at) => {
                self.over = Some(at);
                None
            }
            Input::Down(_, LEFT, (x, y)) => with(|a| {
                // Free places at the top move the window.
                if let Some(w) = a.settings.as_ref().filter(|w| w.grips(x, y)) {
                    w.frame.drag();
                    return Ok(());
                }
                a.adjust(|settings, ui| settings.down(ui, x, y))
            }),
            Input::Wheel { sideways: false, by, .. } => with(|a| a.adjust(|s, ui| s.wheel(ui, by).map(|_| None))),
            Input::Up(_, LEFT, (x, _)) => with(|a| a.adjust(|s, ui| s.up(ui, x))),
            Input::Leave(_) => with(|a| a.adjust(|s, ui| s.left(ui).map(|_| None))),
            Input::Lost(_, (x, _)) => with(|a| {
                a.adjust(|s, ui| s.up(ui, x))?;
                a.adjust(|s, ui| s.left(ui).map(|_| None))
            }),
            Input::Key(_, press) => {
                if let Some(number) = press.number() {
                    let done = with(|a| a.adjust(|s, _| {
                        s.frame.mods.set(press.held());
                        Ok(if s.hears(number) { s.key(number) } else { None })
                    }));
                    if matches!(done, Some(Err(_))) {
                        return done;
                    }
                }
                for unit in press.text() {
                    let done = with(|a| a.adjust(|s, _| Ok(s.typed(unit))));
                    if matches!(done, Some(Err(_))) {
                        return done;
                    }
                }
                None
            }
            Input::Focus(_, true) => with(App::returned),
            // Another window takes the keys now, so stop waiting for them.
            Input::Focus(_, false) => {
                with(|a| a.adjust(|s: &mut Settings, _| Ok(if s.listens() { s.key(ESCAPE) } else { None })))
            }
            Input::Closed(_) => with(App::close_settings),
            _ => None,
        }
    }
}

/// Keeps the edge of the screen in step with the island. Called back, it may
/// appear right under a pointer that does not move.
fn follow_edge() -> Option<Result<()>> {
    with(|a| {
        let gone = a.gone();
        a.windows.call(gone && a.config.edge);
        let back = a.host.gone.replace(gone) && !gone;
        match POINTER.get().filter(|p| back && a.inside(*p).is_some()) {
            Some((x, y)) => {
                let left = a.windows.origin();
                let (x, y) = a.at(((x - left) as f32, y as f32));
                a.moved(x, y)
            }
            None => Ok(()),
        }
    })
}

fn report(done: Option<Result<()>>) {
    if let Some(Err(_e)) = done {
        #[cfg(debug_assertions)]
        eprintln!("{_e:?}");
    }
}

/// Sleeps until the compositor or another thread has something, or for `time`.
/// True if it is the compositor.
fn sleep(wire: RawFd, news: RawFd, time: Option<Duration>) -> bool {
    let mut all = [wire, news].map(|fd| libc::pollfd { fd, events: libc::POLLIN, revents: 0 });
    let time = time.map(|t| libc::timespec {
        tv_sec: t.as_secs() as libc::time_t,
        tv_nsec: t.subsec_nanos().into(),
    });
    let time = time.as_ref().map_or(std::ptr::null(), |t| t as *const _);
    unsafe { libc::ppoll(all.as_mut_ptr(), 2, time, std::ptr::null()) > 0 && all[0].revents != 0 }
}

/// The compositor is gone. With the session that is how it ends, but while
/// Hyprland still answers something went wrong, and a new start may help.
fn cut_off(why: Error) -> Result<()> {
    if crate::desk::ask("j/version").is_some() { Err(why) } else { Ok(()) }
}

pub(super) fn listen() -> Result<()> {
    crate::desk::start();
    let Some(wire) = with(|a| a.windows.wire.clone()) else { return Ok(()) };
    let mut screens = Screens { island: Screen::new()?, settings: Screen::new()?, moving: false, drawn: 0 };
    let mut frame = with(|a| a.windows.frame()).unwrap_or(Duration::from_millis(16));
    // When the next picture of a running animation is due.
    let mut due_at = Instant::now();
    // When the last one was drawn.
    let mut last = due_at;
    let mut state = Loop { wire: wire.clone(), over: None };
    while !QUIT.load(Relaxed) && !boot::asked_to_quit() {
        // It may be on another monitor by now, or that one be set to another rate.
        frame = with(|a| a.windows.frame()).unwrap_or(frame);
        let news = match state.wire.news() {
            Ok(news) => news,
            Err(why) => return cut_off(why),
        };
        for event in news {
            report(state.event(event, &mut screens));
        }
        report(state.catch_up());
        // News from the sources.
        let woken = with(|a| {
            let mut bytes = [0u8; 64];
            let mut any = false;
            while (&a.host.news).read(&mut bytes).is_ok_and(|n| n > 0) {
                any = true;
            }
            any
        });
        if woken == Some(true) {
            report(with(App::drain));
        }
        // Timers that are due go again after the same time until stopped.
        let now = Instant::now();
        let due = with(|a| {
            let mut timers = a.host.timers.borrow_mut();
            let due: Vec<usize> = timers.iter().filter(|(_, t)| t.1 <= now).map(|(id, _)| *id).collect();
            for id in &due {
                if let Some(t) = timers.get_mut(id) {
                    t.1 = now + t.0;
                }
            }
            due
        });
        for id in due.into_iter().flatten() {
            report(with(|a| a.timer(id)));
        }
        report(follow_edge());
        // An animation is drawn once for each picture of the display, however
        // often the mouse reports. Anything else is drawn right away.
        // Something quicker may have begun since the beat was set.
        let hurry = due_at > last + frame && with(|a| a.pace(&screens, frame)) == Some(1);
        if hurry {
            due_at = last + frame;
        }
        if !screens.moving || Instant::now() >= due_at {
            report(with(|a| a.draw(&mut screens)));
            last = Instant::now();
            let pace = frame * with(|a| a.pace(&screens, frame)).unwrap_or(1);
            // Keeps an even beat, without rushing to catch up after a gap.
            due_at = (due_at + pace).max(last + pace / 2);
        }
        let wait = with(|a| {
            let next = a.host.timers.borrow().values().map(|t| t.1).min();
            let next = next.map(|t| t.saturating_duration_since(Instant::now()));
            let beat = screens.moving.then(|| due_at.saturating_duration_since(Instant::now()));
            let news = a.host.news.as_raw_fd();
            let held = wire.next().map(|t| t.saturating_duration_since(Instant::now()));
            let calm = a.host.calm.get().map(|t| t.saturating_duration_since(Instant::now())).filter(|t| !t.is_zero());
            (next.into_iter().chain(beat).chain(held).chain(calm).min(), news)
        });
        if let Some((time, news)) = wait {
            if let Err(why) = wire.sleep(|fd| sleep(fd, news, time)) {
                return cut_off(why);
            }
        }
    }
    Ok(())
}
