//! Opening at sign-in is up to HyprAzur, which runs the island as a service of
//! the session: `hyprazur island on` and `off`, or System Settings > Bar.

pub fn enabled() -> bool {
    true
}

pub fn set(_: bool) {}
