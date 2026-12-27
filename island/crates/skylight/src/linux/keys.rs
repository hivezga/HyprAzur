//! Keyboard shortcuts are Hyprland's own: HyprAzur binds them to
//! `hyprazur island`, and System Settings > Shortcuts changes them. Nothing
//! has to be registered from here.

/// Returns those that could not be set, which is none.
pub fn set(_: u32, _: &[String]) -> Vec<String> {
    vec![]
}

pub fn clear(_: u32, _: usize) {}
