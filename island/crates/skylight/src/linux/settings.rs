//! The settings window: glass without a title bar, which floats like any other
//! window of a fixed size.

use crate::i18n::tr;
use crate::ui::Ui;
use crate::window::RECT;
use crate::wire::{connection, Sheet, Wire};
use std::cell::{Cell, RefCell};
use std::rc::Rc;
use windows::core::Result;
use windows::Foundation::Numerics::Vector2;
use windows::UI::Composition::ContainerVisual;

/// The event loop knows the window by itself.
pub type Proc = ();

pub struct Frame {
    wire: Rc<Wire>,
    sheet: RefCell<Sheet>,
    pub size: (u16, u16),
    pub root: ContainerVisual,
    /// Ctrl, Alt, Shift and Win during the last key.
    pub mods: Cell<[bool; 4]>,
}

impl Frame {
    pub fn open(ui: &Ui, _: Proc, size: (f32, f32), _: f32, content: &ContainerVisual) -> Result<Self> {
        let wire = connection()?;
        let logical = (size.0.round(), size.1.round());
        let (w, h) = ((logical.0 * ui.scale).round(), (logical.1 * ui.scale).round());
        let sheet = wire.window(tr("Skylight settings"), (logical.0 as u32, logical.1 as u32), (w as u16, h as u16))?;
        let root = ui.c.CreateContainerVisual()?;
        root.SetSize(Vector2 { x: w, y: h })?;
        root.Children()?.InsertAtTop(content)?;
        Ok(Self { wire, sheet: RefCell::new(sheet), size: (w as u16, h as u16), root, mods: Cell::default() })
    }

    /// Hyprland blurs what is behind it by itself.
    pub fn area(&self) -> Option<RECT> {
        None
    }

    /// Opened already, it may lie under others or on another workspace.
    pub fn front(&self) {
        crate::desk::raise(&[std::process::id()]);
    }

    /// Changes the title after a language switch.
    pub fn set_title(&self, title: &str) {
        if let Some(window) = self.sheet.borrow().window() {
            window.set_title(title);
        }
        self.wire.flush();
    }

    /// Whether Ctrl, Alt, Shift and Win are held.
    pub fn held(&self) -> [bool; 4] {
        self.mods.get()
    }

    /// Follows the pointer until the button is let go.
    pub fn drag(&self) {
        if let Some(window) = self.sheet.borrow().window() {
            self.wire.drag(window);
        }
    }

    /// Shows rows `from..to` of a picture of the window, as BGRA.
    pub fn present(&self, pixels: &[u8], width: u16, from: u16, to: u16) -> Result<()> {
        self.wire.present(&mut self.sheet.borrow_mut(), pixels, width, from, to)
    }
}

impl Drop for Frame {
    fn drop(&mut self) {
        // The sheet goes right after this, and takes the window with it.
        self.wire.flush();
    }
}
