//! # mirror
//! On-device player modeling for games: **record** what a player does, **imitate** them with a
//! tiny model trained in seconds, **model habits** with recency-weighted statistics, **counter**
//! with an online bandit, and **explain** what was learned. No server, no GPU, runs in WASM.
//!
//! Engine-agnostic: the game supplies a feature vector, a discrete action id and a small
//! integer context per decision. Nothing in this crate knows about any particular game.

pub mod bandit;
pub mod bytes;
pub mod data;
pub mod habits;
pub mod metrics;
pub mod mlp;
pub mod ngram;
pub mod rng;

pub use bandit::Bandit;
pub use data::Dataset;
pub use habits::Habits;
pub use mlp::{Mlp, TrainCfg};
pub use ngram::NGram;
pub use rng::Rng;

/// Anything that turns a decision point into a distribution over actions.
pub trait Policy {
    fn probs(&self, x: &[f32], ctx: u32) -> Vec<f32>;
}
