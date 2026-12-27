//! What is behind the island, for glass. Hyprland blurs that by itself, under a
//! rule for the layer, so the glass drawn here is clear and nothing on the
//! screen is ever read.

use super::{post, Event, Pane};
use crate::window::RECT;
use std::sync::{Arc, Condvar, Mutex};

/// Small opaque BGRA image.
#[derive(Clone, PartialEq)]
pub struct Shot {
    pub pixels: Vec<u8>,
    pub size: (u32, u32),
    /// Pixels on screen it stands for.
    pub real: (u32, u32),
}

/// The desktop leaves the island out of what it shows it.
pub fn hides() -> bool {
    false
}

#[derive(Clone)]
pub struct Behind(Arc<(Mutex<Option<RECT>>, Condvar)>);

impl Behind {
    pub fn start(pane: Pane) -> Self {
        let me = Self(Arc::new((Mutex::new(None), Condvar::new())));
        let mine = me.clone();
        std::thread::spawn(move || mine.run(pane));
        me
    }

    /// Area to look at in screen pixels, or None to stop.
    pub fn watch(&self, area: Option<RECT>) {
        let mut now = self.0 .0.lock().unwrap();
        if *now != area {
            *now = area;
            self.0 .1.notify_one();
        }
    }

    fn run(&self, pane: Pane) {
        let (lock, wake) = &*self.0;
        let mut last = None;
        let mut want = lock.lock().unwrap();
        loop {
            if *want != last {
                last = *want;
                if let Some(area) = last {
                    post(Event::Behind(pane, Box::new(clear(&area))));
                }
            }
            want = wake.wait(want).unwrap();
        }
    }
}

fn clear(area: &RECT) -> Shot {
    let real = ((area.right - area.left).max(1) as u32, (area.bottom - area.top).max(1) as u32);
    Shot { pixels: vec![0; 4], size: (1, 1), real }
}
