//! The island as a Wayland layer over the bar, on the monitor Hyprland says is
//! in use. It covers the canvas, and only the island itself takes the mouse.
//!
//! It can be on several monitors at once. It is used on one of them, the front,
//! and the others are its twins: they show the same picture, and the mouse on
//! one of them makes that the front.

use crate::config::Hide;
use crate::desk::{self, Monitor};
use crate::views::PILL;
use crate::wire::{Sheet, Wire};
use std::cell::{Cell, RefCell};
use std::io::{Read, Write};
use std::process::{Child, Command, Stdio};
use std::rc::Rc;
use std::sync::atomic::{AtomicU32, Ordering::Relaxed};
use std::time::Duration;
use windows::core::Result;

/// Canvas in DIPs. Large enough for the biggest view plus spring overshoot.
pub const CANVAS: (f32, f32) = (820.0, 400.0);
/// Air above the island when it floats, until the settings say otherwise.
pub const TOP: f32 = 8.0;

/// Height in DIPs from the top of the window to the bottom of the screen.
static SPACE: AtomicU32 = AtomicU32::new(640);

/// Tallest an island may get: down to the bottom of the screen, with some air.
pub fn tallest(_: f32) -> f32 {
    (SPACE.load(Relaxed) as f32 - TOP - 24.0).max(CANVAS.1 - 40.0)
}

/// Part of the top edge that calls the island, in DIPs.
const CALL: f32 = 200.0;

/// As in Windows, from which the shared code knows it.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct RECT {
    pub left: i32,
    pub top: i32,
    pub right: i32,
    pub bottom: i32,
}

pub fn meets(a: &RECT, b: &RECT) -> bool {
    a.left < b.right && b.left < a.right && a.top < b.bottom && b.top < a.bottom
}

/// What a monitor shows on which the island is not used.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Shows {
    /// The same as the front.
    Live,
    /// The island closed, as it was before the user turned to it.
    Closed,
    Nothing,
}

/// The closed island: a picture as wide as the window, and what takes the mouse.
pub struct Closed {
    pub pixels: Vec<u8>,
    pub area: Area,
}

/// x, y, width and height in pixels of the window.
pub type Area = (i32, i32, i32, i32);

/// How the island gets on with windows.
#[derive(Clone, Copy)]
pub struct Manners {
    /// It stays above one that fills the screen.
    pub over: bool,
    /// When it makes way for others, and whether the edge of the screen calls it then.
    pub hide: Hide,
    pub edge: bool,
    /// How wide it is while closed.
    pub wide: f32,
}

struct Twin {
    monitor: Monitor,
    sheet: Option<Sheet>,
    /// Nothing at all has been sent yet without one.
    shows: Option<Shows>,
    /// What the compositor was told last.
    told: Option<Area>,
    /// How much lower its bar is than that of the front.
    margin: i32,
}

/// The monitors of a list of names, or `*` for all, that are there.
fn chosen(names: &str, all: Vec<Monitor>) -> Vec<Monitor> {
    if names.trim() == "*" {
        return all;
    }
    all.into_iter().filter(|m| names.split(',').any(|n| n.trim() == m.name)).collect()
}

/// The best of several monitors to use the island on. A game or a film may have
/// one to itself (`full`), and windows may lie where it would be (`taken`).
fn best<'a>(all: &'a [Monitor], full: impl Fn(&Monitor) -> bool, taken: impl Fn(&Monitor) -> bool, used: &str, now: &str) -> Option<&'a Monitor> {
    all.iter().max_by_key(|m| (!full(m), !taken(m), m.name == used, m.name == now))
}

pub struct Windows {
    pub wire: Rc<Wire>,
    /// The shared code passes it on to parts that need none here.
    pub input: u32,
    /// Pixels drawn for each DIP: the largest scale of any monitor, so moving
    /// between them never means drawing everything anew.
    pub scale: f32,
    /// Height of the canvas now, in DIPs. Grows only for a tall view.
    pub room: f32,
    /// Hangs from the edge of the screen.
    notch: bool,
    /// Air above it while it does not.
    air: f32,
    /// HyprAzur has a bar at the top.
    bar: bool,
    /// Air above that bar and its height, while it is on this monitor.
    joined: Cell<Option<(f32, f32)>>,
    /// The monitors the user chose, or empty to go where the user is.
    fixed: String,
    monitor: RefCell<Monitor>,
    sheet: RefCell<Option<Sheet>>,
    twins: RefCell<Vec<Twin>>,
    /// The twins show nothing, so the bars there have to.
    alone: Cell<bool>,
    /// The front needs its whole picture again.
    anew: Cell<bool>,
    manners: Cell<Manners>,
    shown: Cell<bool>,
    /// Takes the mouse. If not, only the edge that calls the island does.
    listening: Cell<bool>,
    /// Whether that edge is wanted at all.
    call: Cell<bool>,
    /// Part that takes the mouse while it does, in pixels of the window.
    area: Cell<Area>,
    /// What the compositor was told last.
    told: Cell<Option<Area>>,
}

impl Windows {
    pub fn create() -> Result<Self> {
        let wire = Wire::connect()?;
        desk::refresh();
        let me = Self {
            wire,
            input: 0,
            scale: desk::scale().unwrap_or(1.0),
            room: CANVAS.1,
            notch: false,
            air: TOP,
            bar: false,
            joined: Cell::new(None),
            fixed: String::new(),
            monitor: RefCell::new(desk::monitor("")),
            sheet: RefCell::new(None),
            twins: RefCell::default(),
            alone: Cell::new(false),
            anew: Cell::new(false),
            manners: Cell::new(Manners { over: false, hide: Hide::Apps, edge: false, wide: CALL }),
            shown: Cell::new(false),
            listening: Cell::new(true),
            call: Cell::new(true),
            area: Cell::default(),
            told: Cell::new(None),
        };
        me.place()?;
        me.show(true);
        Ok(me)
    }

    /// Time between two pictures on the display.
    pub fn frame(&self) -> Duration {
        Duration::from_secs_f32(1.0 / self.monitor.borrow().rate.clamp(30.0, 240.0))
    }

    /// What is drawn is too coarse for a monitor there is now. The other way
    /// round it only gets smaller, and with no monitor at all nothing is known.
    pub fn outgrown(&self) -> bool {
        desk::scale().is_some_and(|s| s > self.scale + 0.01)
    }

    /// Another window could be dragged over it without anyone telling.
    pub fn loose(&self) -> bool {
        self.all().iter().any(|m| {
            let (left, top) = m.at;
            desk::loose(&RECT { left, top, right: left + m.size.0 as i32, bottom: top + m.size.1 as i32 })
        })
    }

    /// The monitor it is used on, and those that show it too.
    fn all(&self) -> Vec<Monitor> {
        let twins = self.twins.borrow();
        std::iter::once(self.monitor.borrow().clone()).chain(twins.iter().map(|t| t.monitor.clone())).collect()
    }

    /// It is on more than one monitor.
    pub fn several(&self) -> bool {
        !self.twins.borrow().is_empty()
    }

    /// Names of the monitors that show it now.
    pub fn places(&self) -> Vec<String> {
        self.all().into_iter().take(if self.alone.get() { 1 } else { usize::MAX }).map(|m| m.name).collect()
    }

    pub fn behave(&self, manners: Manners) {
        self.manners.set(manners);
    }

    /// Where the closed island is on `m`, as Hyprland counts.
    fn spot(&self, m: &Monitor, wide: f32) -> RECT {
        let left = m.at.0 + ((m.size.0 - wide) / 2.0) as i32;
        let top = m.at.1 + self.top() as i32;
        RECT { left, top, right: left + wide as i32, bottom: top + PILL as i32 }
    }

    /// A window has that monitor to itself.
    fn filled(&self, m: &Monitor) -> bool {
        !self.manners.get().over && desk::full(&self.spot(m, CANVAS.0))
    }

    /// Windows lie where it would be, or it only comes when it is called.
    fn taken(&self, m: &Monitor) -> bool {
        let Manners { hide, wide, .. } = self.manners.get();
        match hide {
            _ if self.joined.get().is_some() => false,
            Hide::Off => false,
            Hide::Apps => desk::covered(&self.spot(m, wide)),
            Hide::Always => true,
        }
    }

    /// The monitor it should be used on.
    fn goal(&self) -> Monitor {
        let mut all = chosen(&self.fixed, desk::monitors());
        match all.len() {
            0 => desk::monitor(""),
            1 => all.remove(0),
            _ => best(&all, |m| self.filled(m), |m| self.taken(m), &desk::focused(), &self.monitor()).cloned().unwrap_or_default(),
        }
    }

    /// Brings the twins in line with the monitors there are.
    pub fn muster(&self) {
        let (mut all, here) = (chosen(&self.fixed, desk::monitors()), self.monitor());
        if all.len() < 2 {
            all.clear();
        }
        all.retain(|m| m.name != here);
        let mut twins = self.twins.borrow_mut();
        twins.retain(|t| all.iter().any(|m| m.name == t.monitor.name));
        for monitor in all {
            match twins.iter_mut().find(|t| t.monitor.name == monitor.name) {
                Some(twin) => twin.monitor = monitor,
                None => twins.push(Twin { monitor, sheet: None, shows: None, told: None, margin: 0 }),
            }
        }
        if twins.is_empty() {
            self.alone.set(false);
        }
    }

    /// Whether this surface is one of a twin.
    pub fn twin(&self, id: u32) -> bool {
        self.twins.borrow().iter().any(|t| t.sheet.as_ref().is_some_and(|s| s.id == id))
    }

    /// The compositor is ready for the picture of a twin.
    pub fn ready(&self, id: u32) {
        for twin in self.twins.borrow_mut().iter_mut().filter(|t| t.sheet.as_ref().is_some_and(|s| s.id == id)) {
            twin.shows = None;
        }
    }

    /// The compositor took the layer of a twin away.
    pub fn dropped(&self, id: u32) {
        for twin in self.twins.borrow_mut().iter_mut().filter(|t| t.sheet.as_ref().is_some_and(|s| s.id == id)) {
            (twin.sheet, twin.shows) = (None, None);
        }
    }

    /// The twin with this surface is where the island is used from now on.
    /// True if it showed nothing there.
    pub fn take(&self, id: u32) -> Result<bool> {
        let to = self.twins.borrow().iter().find(|t| t.sheet.as_ref().is_some_and(|s| s.id == id)).map(|t| (t.monitor.clone(), t.shows));
        let Some((to, shows)) = to else { return Ok(false) };
        self.go(to)?;
        Ok(shows == Some(Shows::Nothing))
    }

    /// Goes to the monitor in use, if it is on that one too and nothing fills it.
    /// True if it moved.
    pub fn to_user(&self) -> Result<bool> {
        let used = desk::focused();
        let to = self.twins.borrow().iter().map(|t| &t.monitor).find(|m| m.name == used && !self.filled(m)).cloned();
        to.map_or(Ok(false), |to| self.go(to).map(|_| true))
    }

    /// True once if the front has to be sent as a whole.
    pub fn anew(&self) -> bool {
        self.anew.take()
    }

    /// Brings the twins up to date. `sent` is the whole picture of the front, of
    /// which the rows `fresh` are new. An open card (`card`) goes above windows.
    pub fn spread(&self, sent: &[u8], fresh: Option<(u16, u16)>, want: Shows, card: bool, closed: Option<&Closed>) -> Result<()> {
        self.alone.set(self.several() && want == Shows::Nothing);
        let (size, logical) = (self.size(), self.logical());
        // Not drawn yet since it was made larger.
        if sent.len() != usize::from(size.0) * usize::from(size.1) * 4 {
            return Ok(());
        }
        for twin in self.twins.borrow_mut().iter_mut() {
            if self.filled(&twin.monitor) {
                (twin.sheet, twin.shows) = (None, None);
                continue;
            }
            if twin.sheet.is_none() {
                // One not ready yet is tried again with the next picture.
                twin.sheet = self.wire.layer(&twin.monitor.name, logical, size).ok();
                (twin.shows, twin.told, twin.margin) = (None, None, 0);
            }
            let Some(sheet) = twin.sheet.as_mut() else { continue };
            let taken = !card && self.taken(&twin.monitor);
            let want = match want {
                _ if taken => Shows::Nothing,
                Shows::Closed if closed.is_none() => Shows::Nothing,
                want => want,
            };
            let below = self.joined.get().zip(desk::bar(&twin.monitor.name)).map_or(0, |(own, its)| (its.0 - own.0) as i32);
            if twin.margin != below {
                twin.margin = below;
                sheet.margin(below);
                twin.shows = None;
            }
            if want == Shows::Live && !sheet.fits(size) {
                sheet.resize(logical, size);
                twin.shows = None;
            }
            let new = twin.shows != Some(want);
            match want {
                Shows::Live => {
                    if let Some((from, to)) = if new { Some((0, size.1)) } else { fresh } {
                        self.wire.present(sheet, sent, size.0, from, to)?;
                    }
                }
                Shows::Closed | Shows::Nothing if new => {
                    let (width, height) = sheet.size();
                    let mut page = vec![0; usize::from(width) * usize::from(height) * 4];
                    if let Some(c) = closed.filter(|c| want == Shows::Closed && c.pixels.len() <= page.len()) {
                        page[..c.pixels.len()].copy_from_slice(&c.pixels);
                    }
                    self.wire.present(sheet, &page, width, 0, height)?;
                }
                _ => {}
            }
            twin.shows = Some(want);
            let area = match (want, closed) {
                (Shows::Live, _) => self.told.get().unwrap_or_default(),
                (Shows::Closed, Some(c)) => c.area,
                _ if taken && self.manners.get().edge => self.strip(),
                _ => Area::default(),
            };
            if twin.told.replace(area) != Some(area) {
                self.reach(sheet, area)?;
            }
        }
        Ok(())
    }

    pub fn monitor(&self) -> String {
        self.monitor.borrow().name.clone()
    }

    /// The monitor it is on: its corner among all of them, and its size in pixels.
    pub fn screen(&self) -> (i32, i32, i32, i32) {
        let m = self.monitor.borrow();
        (m.at.0, m.at.1, self.px(m.size.0), self.px(m.size.1))
    }

    /// Only a Mac has a camera to wrap around.
    pub fn camera(&self) -> Option<crate::views::Camera> {
        None
    }

    pub fn top(&self) -> f32 {
        match self.joined.get() {
            Some((top, _)) => top,
            None if self.notch => 0.0,
            None => self.air,
        }
    }

    /// Height of the bar it is part of, if there is one where it is.
    pub fn bar(&self) -> Option<f32> {
        self.joined.get().map(|bar| bar.1)
    }

    /// Looks where the bar is. True when that changed.
    pub fn join(&self) -> bool {
        // Where one of several has none, it looks the same on all of them.
        let mut bars: Vec<_> = self.all().iter().map(|m| desk::bar(&m.name)).collect();
        let bar = if self.bar && !self.notch && bars.iter().all(Option::is_some) { bars.swap_remove(0) } else { None };
        self.joined.replace(bar) != bar
    }

    /// Changes between floating and hanging from the edge.
    pub fn hang(&mut self, notch: bool) -> Result<()> {
        self.notch = notch;
        self.place()
    }

    /// Which monitor it lives on, how far below the edge, and whether there is a
    /// bar for it at the top.
    pub fn settle(&mut self, fixed: &str, air: f32, bar: bool) -> Result<()> {
        self.air = air;
        self.bar = bar;
        self.join();
        desk::soon();
        self.fixed = fixed.into();
        self.place()?;
        self.follow()
    }

    /// Goes to the monitor it should be on. The caller waits until nothing is open.
    pub fn follow(&self) -> Result<()> {
        let to = self.goal();
        if *self.monitor.borrow() == to {
            self.muster();
            self.join();
            return Ok(());
        }
        self.go(to)
    }

    fn go(&self, to: Monitor) -> Result<()> {
        let mut twins = self.twins.borrow_mut();
        if let Some(twin) = twins.iter_mut().find(|t| t.monitor.name == to.name) {
            // They trade places, and nothing of that is seen.
            std::mem::swap(&mut *self.monitor.borrow_mut(), &mut twin.monitor);
            std::mem::swap(&mut *self.sheet.borrow_mut(), &mut twin.sheet);
            self.anew.set(twin.shows != Some(Shows::Live) || self.anew.get());
            twin.shows = twin.sheet.as_ref().map(|_| Shows::Live);
            (twin.told, twin.margin) = (None, 0);
            self.told.set(None);
            if let Some(sheet) = self.sheet.borrow().as_ref() {
                self.wire.front(sheet);
                sheet.margin(0);
            }
        } else if self.monitor.borrow().name != to.name {
            // A layer cannot change its output, so this is a new one.
            self.close();
        }
        drop(twins);
        *self.monitor.borrow_mut() = to;
        if self.missing() && !desk::none() {
            self.open();
        }
        self.muster();
        self.join();
        self.place()?;
        self.tell()
    }

    /// Whether `follow` would move it.
    pub fn strays(&self) -> bool {
        *self.monitor.borrow() != self.goal()
    }

    /// Part of the canvas in pixels on this monitor, `height` in DIPs.
    pub fn on_screen(&self, left: f32, width: f32, height: f32) -> RECT {
        let (x, y) = (self.origin() + self.px(left), self.px(self.top()));
        RECT { left: x, top: y, right: x + self.px(width), bottom: y + self.px(height) }
    }

    /// True while an app window covers part of `area`.
    pub fn covered(&self, area: RECT) -> bool {
        desk::covered(&self.whole(area))
    }

    /// The same area as Hyprland counts: across all monitors, without scale.
    pub fn whole(&self, area: RECT) -> RECT {
        let (x, y) = self.monitor.borrow().at;
        let part = |v: i32| (v as f32 / self.scale).round() as i32;
        RECT { left: part(area.left) + x, top: part(area.top) + y, right: part(area.right) + x, bottom: part(area.bottom) + y }
    }

    /// Pixels left of the canvas.
    pub fn origin(&self) -> i32 {
        (self.screen().2 - self.px(CANVAS.0)) / 2
    }

    pub fn px(&self, v: f32) -> i32 {
        (v * self.scale).round() as i32
    }

    /// Size of the layer without scale: the canvas and the air above it.
    fn logical(&self) -> (u32, u32) {
        (CANVAS.0 as u32, (self.room + self.top()).ceil() as u32)
    }

    /// The same in pixels.
    pub fn size(&self) -> (u16, u16) {
        let (w, h) = self.logical();
        (self.px(w as f32) as u16, self.px(h as f32) as u16)
    }

    /// Fits the layer to the canvas.
    pub fn place(&self) -> Result<()> {
        SPACE.store(self.monitor.borrow().size.1 as u32, Relaxed);
        if let Some(sheet) = self.sheet.borrow_mut().as_mut() {
            if !sheet.fits(self.size()) {
                self.anew.set(true);
                sheet.resize(self.logical(), self.size());
            }
        }
        Ok(())
    }

    /// Puts it on its monitor. One that is not ready yet is no reason to stop:
    /// it is `missing` until then, which is looked at again shortly.
    fn open(&self) {
        if let Ok(sheet) = self.wire.layer(&self.monitor.borrow().name, self.logical(), self.size()) {
            self.wire.front(&sheet);
            *self.sheet.borrow_mut() = Some(sheet);
            self.told.set(None);
            let _ = self.tell();
        }
    }

    fn close(&self) {
        *self.sheet.borrow_mut() = None;
        self.wire.flush();
    }

    /// The compositor took the layer away, as it does when a monitor goes.
    pub fn lost(&self) {
        self.close();
        desk::refresh();
        let _ = self.go(self.goal());
    }

    /// True while it should be on screen and has no layer to be on.
    pub fn missing(&self) -> bool {
        self.shown.get() && self.sheet.borrow().is_none()
    }

    /// Takes the mouse over `width` x `height` DIPs starting at canvas x
    /// `left`. With `edge` also over the air above it.
    pub fn fit_input(&self, left: f32, width: f32, height: f32, edge: bool) -> Result<()> {
        // A hidden island leaves a thin strip on the screen edge to find it by.
        let (top, height) = match (height > 0.0, edge) {
            (false, _) => (0, 2),
            (true, true) => (0, self.px(self.top() + height)),
            (true, false) => (self.px(self.top()), self.px(height)),
        };
        self.area.set((self.px(left), top, self.px(width.max(0.0)), height));
        self.tell()
    }

    /// Lets every click through to what is below, or takes them again.
    pub fn listen(&self, on: bool) {
        self.listening.set(on);
        let _ = self.tell();
    }

    /// Whether the edge of the screen should call the island. The pointer is
    /// only known while it is over this window, so that takes a thin strip.
    pub fn call(&self, on: bool) {
        if self.call.replace(on) != on {
            let _ = self.tell();
        }
    }

    fn tell(&self) -> Result<()> {
        let area = match (self.listening.get(), self.call.get()) {
            (true, _) => self.area.get(),
            (false, true) => self.strip(),
            (false, false) => (0, 0, 0, 0),
        };
        let sheet = self.sheet.borrow();
        let Some(sheet) = sheet.as_ref() else { return Ok(()) };
        if self.told.replace(Some(area)) == Some(area) {
            return Ok(());
        }
        self.reach(sheet, area)
    }

    /// The part of the edge that calls it.
    fn strip(&self) -> Area {
        (self.px((CANVAS.0 - CALL) / 2.0), 0, self.px(CALL), self.px(1.0).max(1))
    }

    /// Takes the mouse over `area` of a layer.
    fn reach(&self, sheet: &Sheet, area: Area) -> Result<()> {
        // The compositor counts without scale.
        let (from, to) = (|v: i32| (v as f32 / self.scale).floor() as i32, |v: i32| (v as f32 / self.scale).ceil() as i32);
        let (left, top) = (from(area.0), from(area.1));
        self.wire.take_mouse(sheet, (left, top, to(area.0 + area.2) - left, to(area.1 + area.3) - top))
    }

    /// The part that takes the mouse: x, y, width and height.
    pub fn area(&self) -> Area {
        self.area.get()
    }

    pub fn shown(&self) -> bool {
        self.shown.get()
    }

    /// Hyprland has a rule for this, `no_screen_share`, which is for the user to set.
    pub fn private(&self, _: bool) {}

    /// Hidden it has no layer at all, so a fullscreen game has the screen to itself.
    pub fn show(&self, show: bool) {
        if self.shown.replace(show) != show {
            if show {
                self.open();
            } else {
                self.close();
            }
        }
    }

    /// True while the user works in a window of this app.
    pub fn in_front(&self) -> bool {
        crate::launch::in_front(&[std::process::id()])
    }

    /// Keeps the mouse and the keyboard to the island until the user clicks
    /// elsewhere, or lets go of them. Gives whether it has them.
    pub fn hold(&self, on: bool) -> bool {
        self.sheet.borrow().as_ref().is_some_and(|sheet| self.wire.hold(sheet, on))
    }

    /// Asks for the keyboard, or gives it back.
    pub fn keyboard(&self, want: crate::wire::Keys) {
        if let Some(sheet) = self.sheet.borrow().as_ref() {
            self.wire.keyboard(sheet, want);
        }
    }

    /// Shows rows `from..to` of a picture of the whole window, as BGRA.
    pub fn present(&self, pixels: &[u8], width: u16, from: u16, to: u16) -> Result<()> {
        match self.sheet.borrow_mut().as_mut() {
            Some(sheet) => self.wire.present(sheet, pixels, width, from, to),
            None => Ok(()),
        }
    }
}

/// Text on the clipboard.
pub fn clipboard(_: u32) -> Option<String> {
    let mut paste = Command::new("wl-paste");
    paste.args(["--no-newline", "--type", "text"]).stdin(Stdio::null()).stdout(Stdio::piped()).stderr(Stdio::null());
    // The program that offers the text may hang, and the island must not.
    let text = said(paste.spawn().ok()?, Duration::from_millis(400))?;
    String::from_utf8(text).ok().filter(|t| !t.is_empty())
}

/// What a program prints, if it is done well within `time`. Else it is ended.
fn said(mut child: Child, time: Duration) -> Option<Vec<u8>> {
    let mut from = child.stdout.take()?;
    let (send, get) = std::sync::mpsc::channel();
    std::thread::spawn(move || {
        let mut text = vec![];
        let read = from.read_to_end(&mut text);
        let _ = send.send(read.is_ok().then_some(text));
    });
    let text = get.recv_timeout(time).ok().flatten();
    if text.is_none() {
        let _ = child.kill();
    }
    child.wait().is_ok_and(|s| s.success()).then_some(text)?
}

/// Puts text on the clipboard. `wl-copy` stays to hand it out.
pub fn copy(_: u32, text: &str) {
    let text = text.to_string();
    std::thread::spawn(move || {
        let mut child = Command::new("wl-copy").stdin(Stdio::piped()).stdout(Stdio::null()).stderr(Stdio::null()).spawn().ok()?;
        child.stdin.take()?.write_all(text.as_bytes()).ok()?;
        child.wait().ok()
    });
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn windows_that_only_touch_are_not_in_the_way() {
        let r = |left, top, right, bottom| RECT { left, top, right, bottom };
        let island = r(700, 8, 1200, 45);
        assert!(meets(&r(0, 32, 1920, 1080), &island));
        assert!(!meets(&r(0, 45, 1920, 1080), &island));
        assert!(!meets(&r(1200, 0, 1920, 1080), &island));
    }

    #[test]
    fn it_can_be_on_several_monitors() {
        let named = |name: &str| Monitor { name: name.into(), ..Default::default() };
        let all = || vec![named("DP-1"), named("DP-3"), named("eDP-1")];
        let names = |list: &str| chosen(list, all()).into_iter().map(|m| m.name).collect::<Vec<_>>().join(" ");
        assert_eq!((names("*"), names("DP-3, DP-1"), names("DP-1")), ("DP-1 DP-3 eDP-1".into(), "DP-1 DP-3".into(), "DP-1".into()));
        assert_eq!((names(""), names("DP-2,DP")), (String::new(), String::new()));

        let all = all();
        let at = |full: &str, taken: &str, used: &str, now: &str| best(&all, |m| m.name == full, |m| m.name == taken, used, now).unwrap().name.clone();
        // Where the user is, and else where it was.
        assert_eq!((at("", "", "DP-3", "DP-1"), at("", "", "gone", "DP-1")), ("DP-3".into(), "DP-1".into()));
        // Not below a game, nor where a window lies.
        assert_eq!((at("DP-3", "", "DP-3", "DP-1"), at("", "DP-3", "DP-3", "DP-1")), ("DP-1".into(), "DP-1".into()));
        assert_eq!(at("DP-3", "DP-1", "DP-3", "DP-3"), "eDP-1");
    }

    #[test]
    fn a_program_that_hangs_is_not_waited_for() {
        let run = |line: &str| Command::new("sh").args(["-c", line]).stdout(Stdio::piped()).spawn().unwrap();
        let long = Duration::from_secs(20);
        assert_eq!(said(run("printf hello"), long).as_deref(), Some(&b"hello"[..]));
        assert_eq!(said(run("printf hello; exit 1"), long), None);
        let start = std::time::Instant::now();
        assert_eq!(said(run("printf hello; exec sleep 30"), Duration::from_millis(50)), None);
        assert!(start.elapsed() < long);
    }
}
