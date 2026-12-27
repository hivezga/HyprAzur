#![windows_subsystem = "windows"]

// Stand in for the parts of Windows that the shared code draws with: in
// software on Linux, with Core Animation on a Mac.
#[cfg(target_os = "linux")]
extern crate skylight_compose as windows;
#[cfg(target_os = "macos")]
extern crate skylight_mac as windows;

mod app;
#[path = "linux/autostart.rs"]
mod autostart;
#[path = "linux/boot.rs"]
mod boot;
mod angel;
mod angel_word;
mod config;
mod connect;
mod custom;
mod guide;
mod i18n;
mod island;
#[path = "linux/keys.rs"]
mod keys;
#[path = "linux/launch.rs"]
mod launch;
#[cfg(windows)]
mod lens;
mod render;
mod settings;
mod shape;
mod snow;
mod ribbon;
mod pets;
mod tree;
mod sources;
mod theme;
#[path = "linux/thrift.rs"]
mod thrift;
#[cfg(target_os = "linux")]
#[path = "linux/desk.rs"]
mod desk;
#[cfg(target_os = "linux")]
#[path = "linux/wire.rs"]
mod wire;
#[cfg(target_os = "linux")]
#[path = "linux/typing.rs"]
mod typing;
mod ui;
mod views;
#[path = "linux/window.rs"]
mod window;

fn main() -> windows::core::Result<()> {
    boot::main()
}
