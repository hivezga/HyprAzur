//! What a pressed key means, for text and for shortcuts.

use smithay_client_toolkit::seat::keyboard::{KeyEvent, Keysym, Modifiers};

#[derive(Clone, Debug)]
pub struct Press {
    sym: Keysym,
    /// What it writes with the layout in use.
    text: Option<String>,
    /// The key itself, whatever the layout, as the kernel numbers it.
    code: u32,
    mods: Modifiers,
}

/// Rows of a keyboard from their first key on, in the numbers of the kernel.
const ROWS: [(u32, &str); 4] = [(2, "1234567890"), (16, "QWERTYUIOP"), (30, "ASDFGHJKL"), (44, "ZXCVBNM")];

impl Press {
    pub fn new(event: &KeyEvent, mods: Modifiers) -> Self {
        Self { sym: event.keysym, text: event.utf8.clone(), code: event.raw_code, mods }
    }

    /// Whether holding it down writes again.
    pub fn repeats(&self) -> bool {
        !self.sym.is_modifier_key() && self.sym != Keysym::Escape
    }

    /// The key as text in the way Windows sends it, control keys included.
    pub fn text(&self) -> Vec<u16> {
        match self.sym {
            Keysym::BackSpace => return vec![if self.mods.ctrl { 127 } else { 8 }],
            Keysym::Return | Keysym::KP_Enter => return vec![13],
            Keysym::Escape => return vec![27],
            _ => {}
        }
        if self.mods.ctrl {
            return match self.plain() {
                Some('V') => vec![22],
                Some('F') => vec![6],
                _ => vec![],
            };
        }
        let text = self.text.as_deref().filter(|_| !self.mods.alt && !self.mods.logo).unwrap_or_default();
        text.chars().filter(|c| !c.is_control()).collect::<String>().encode_utf16().collect()
    }

    /// The Latin letter or digit on a key: what it writes, or where it writes
    /// something else, what is there on a common keyboard.
    fn plain(&self) -> Option<char> {
        let own = self.sym.key_char().map(|c| c.to_ascii_uppercase()).filter(char::is_ascii_alphanumeric);
        own.or_else(|| {
            let (first, row) = ROWS.iter().rev().find(|r| self.code >= r.0)?;
            row.chars().nth((self.code - first) as usize)
        })
    }

    /// The number Windows has for a key, if it can be part of a shortcut.
    pub fn number(&self) -> Option<u32> {
        match self.sym.raw() {
            0xff1b => Some(0x1b),
            0xff0d | 0xff8d => Some(0x0d),
            0xff08 => Some(0x08),
            0xffff => Some(0x2e),
            0x20 => Some(0x20),
            f @ 0xffbe..=0xffd5 => Some(f - 0xffbe + 0x70),
            _ => self.plain().map(u32::from),
        }
    }

    /// Whether Ctrl, Alt, Shift and Win are held.
    pub fn held(&self) -> [bool; 4] {
        [self.mods.ctrl, self.mods.alt, self.mods.shift, self.mods.logo]
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn press(sym: u32, code: u32, text: &str, ctrl: bool) -> Press {
        let mods = Modifiers { ctrl, ..Default::default() };
        Press { sym: Keysym::new(sym), text: (!text.is_empty()).then(|| text.into()), code, mods }
    }

    #[test]
    fn keys_become_text() {
        let text = |p: Press| String::from_utf16(&p.text()).unwrap();
        assert_eq!(text(press(0x61, 30, "a", false)), "a");
        assert_eq!(text(press(0x20ac, 18, "\u{20ac}", false)), "\u{20ac}");
        assert_eq!((press(0xff08, 14, "\u{8}", false).text(), press(0xff08, 14, "", true).text()), (vec![8], vec![127]));
        assert_eq!((press(0xff0d, 28, "\r", false).text(), press(0xff1b, 1, "", false).text()), (vec![13], vec![27]));
        // Paste, also where V writes a Russian letter. Other letters do nothing.
        assert_eq!((press(0x76, 47, "", true).text(), press(0x6cd, 47, "", true).text()), (vec![22], vec![22]));
        assert_eq!(press(0x61, 30, "", true).text(), Vec::<u16>::new());
        let win = Press { mods: Modifiers { logo: true, ..Default::default() }, ..press(0x61, 30, "a", false) };
        assert_eq!(win.text(), Vec::<u16>::new());
    }

    #[test]
    fn keys_have_numbers() {
        let number = |sym, code| press(sym, code, "", false).number();
        assert_eq!((number(0x61, 30), number(0xffc2, 63), number(0xff08, 14)), (Some(0x41), Some(0x74), Some(8)));
        assert_eq!((number(0x6ca, 16), number(0xff8d, 96)), (Some(0x51), Some(0x0d)));
        assert_eq!(number(0xffe1, 42), None);
    }
}
