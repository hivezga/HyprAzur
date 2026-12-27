//! Local time as the desktop is set to show it.

use std::ffi::CString;
use std::sync::atomic::{AtomicBool, Ordering::Relaxed};

static TWELVE: AtomicBool = AtomicBool::new(false);

/// How the bar shows the time, which the settings say.
pub fn set_twelve(on: bool) {
    TWELVE.store(on, Relaxed);
}

fn twelve_hours() -> bool {
    TWELVE.load(Relaxed)
}

fn format(at: i64, shape: &str) -> String {
    let Ok(shape) = CString::new(shape) else { return String::new() };
    let (time, mut local) = (at as libc::time_t, unsafe { std::mem::zeroed::<libc::tm>() });
    let mut text = [0u8; 40];
    unsafe {
        if libc::localtime_r(&time, &mut local).is_null() {
            return String::new();
        }
        let len = libc::strftime(text.as_mut_ptr().cast(), text.len(), shape.as_ptr(), &local);
        String::from_utf8_lossy(&text[..len]).trim().into()
    }
}

fn local_parts(at: i64) -> (i32, i32, i32) {
    let (time, mut local) = (at as libc::time_t, unsafe { std::mem::zeroed::<libc::tm>() });
    unsafe {
        if libc::localtime_r(&time, &mut local).is_null() {
            return (0, 0, 0);
        }
    }
    (local.tm_mon + 1, local.tm_mday, local.tm_wday)
}

/// The time and date as `shape` says, in the letters Qt has for it, so that it
/// reads as the bar's own clock does.
pub(super) fn shaped(at: i64, shape: &str) -> String {
    // `A` or `a` makes `h` count to twelve.
    let bare: String = shape.split('\'').step_by(2).collect();
    let twelve = bare.contains(['a', 'A']);
    let all: Vec<char> = shape.chars().collect();
    let (mut out, mut i) = (String::new(), 0);
    while i < all.len() {
        let c = all[i];
        if c == '\'' {
            // Two of them are one, and between two others is just text.
            if all.get(i + 1) == Some(&'\'') {
                out.push(c);
                i += 2;
                continue;
            }
            let end = all[i + 1..].iter().position(|c| *c == '\'').map_or(all.len(), |n| i + 1 + n);
            out.extend(&all[i + 1..end]);
            i = end + 1;
            continue;
        }
        let run = all[i..].iter().take_while(|n| **n == c).count();
        let (used, part) = match (c, run) {
            ('d', 4..) => (4, "%A"),
            ('d', 3) => (3, "%a"),
            ('d', 2) => (2, "%d"),
            ('d', _) => (1, "%-d"),
            ('M', 4..) => (4, "%B"),
            ('M', 3) => (3, "%b"),
            ('M', 2) => (2, "%m"),
            ('M', _) => (1, "%-m"),
            ('y', 4..) => (4, "%Y"),
            ('y', 2..) => (2, "%y"),
            ('H', 2..) => (2, "%H"),
            ('H', _) => (1, "%-H"),
            ('h', 2..) => (2, if twelve { "%I" } else { "%H" }),
            ('h', _) => (1, if twelve { "%-I" } else { "%-H" }),
            ('m', 2..) => (2, "%M"),
            ('m', _) => (1, "%-M"),
            ('s', 2..) => (2, "%S"),
            ('s', _) => (1, "%-S"),
            ('A' | 'a', _) => {
                let half = format(at, "%p");
                out += &if c == 'A' { half.to_uppercase() } else { half.to_lowercase() };
                i += if matches!(all.get(i + 1), Some('P' | 'p')) { 2 } else { 1 };
                continue;
            }
            _ => {
                out.push(c);
                i += 1;
                continue;
            }
        };
        out += &format(at, part);
        i += used;
    }
    out.trim().into()
}

/// The local date, to tell one day from the next.
pub(super) fn day(at: i64) -> String {
    format(at, "%Y-%m-%d")
}

/// The weekday and the day of the month.
pub(super) fn date(at: i64) -> String {
    let lang = crate::i18n::current();
    if lang.has_custom_date() {
        let (month, day, wday) = local_parts(at);
        if let Some(custom) = crate::i18n::format_date(lang, wday as usize, day as u32, month as u32) {
            return custom;
        }
    }
    format(at, "%a %-d")
}

/// Local clock time, with the weekday when it is not soon.
pub(super) fn moment(at: i64, now: i64) -> String {
    let lang = crate::i18n::current();
    let time = format(at, if twelve_hours() { "%l:%M %p" } else { "%H:%M" });
    // strftime runs in the C locale here, so let the language file localize AM/PM and weekdays.
    let time = crate::i18n::apply_meridiem(lang, &time);
    if at - now < 20 * 3600 {
        return time;
    }
    if let Some(custom) = crate::i18n::format_moment(lang, local_parts(at).2 as usize, &time) {
        return custom;
    }
    format!("{} {time}", format(at, "%a"))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_bars_formats_are_understood() {
        // 26 December 2026, 14:05:09 where the user is.
        let at = {
            let mut t = unsafe { std::mem::zeroed::<libc::tm>() };
            (t.tm_year, t.tm_mon, t.tm_mday, t.tm_hour, t.tm_min, t.tm_sec, t.tm_isdst) = (126, 11, 26, 14, 5, 9, -1);
            unsafe { libc::mktime(&mut t) }
        };
        for (shape, text) in [
            ("ddd d MMM   HH:mm", "Sat 26 Dec   14:05"),
            ("ddd d MMM   h:mm AP", "Sat 26 Dec   2:05 PM"),
            ("dddd d MMMM   HH:mm", "Saturday 26 December   14:05"),
            ("yyyy-MM-dd   HH:mm:ss", "2026-12-26   14:05:09"),
            ("h:mm ap", "2:05 pm"),
            ("h:mm", "14:05"),
            ("hh 'o''clock' yy", "14 oclock 26"),
            ("", ""),
        ] {
            assert_eq!(shaped(at, shape), text, "{shape}");
        }
    }
}
