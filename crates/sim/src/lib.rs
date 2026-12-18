//! ARCIIMAGE combat simulation: deterministic, fixed 60 Hz, no rendering.
//! Shared by the browser game, the headless playtest and the benchmarks.

pub mod bots;
pub mod dragon;
pub mod echo;
pub mod features;
pub mod session;
pub mod world;

pub use bots::{Bot, Style};
pub use echo::EchoBrain;
pub use session::{Mode, Session};
pub use world::*;
