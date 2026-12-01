#![cfg(all(test, windows))]

extern crate self as hbb_common;

pub use ::anyhow::{self, bail};
pub type ResultType<T> = anyhow::Result<T>;

mod platform {
    pub mod windows {
        pub fn is_root() -> bool {
            // The fixture invokes the real lock and record helpers in a temporary
            // directory and never impersonates the production LocalSystem caller.
            false
        }
    }
}

#[allow(dead_code)]
#[path = "../../../../../src/privacy_mode/windows_display_owner.rs"]
mod windows_display_owner;
