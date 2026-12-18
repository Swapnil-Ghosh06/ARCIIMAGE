use crate::{Dataset, Policy};
use std::collections::HashMap;

/// Count-based baseline: P(action | ctx) with Laplace smoothing, falling back to the global
/// action distribution for unseen contexts. Every learned model must beat this to count.
#[derive(Clone, Debug)]
pub struct NGram {
    pub n_actions: usize,
    pub alpha: f32,
    table: HashMap<u32, Vec<f32>>,
    global: Vec<f32>,
}

impl NGram {
    pub fn new(n_actions: usize) -> Self {
        NGram { n_actions, alpha: 0.5, table: HashMap::new(), global: vec![0.0; n_actions] }
    }
    pub fn fit(&mut self, d: &Dataset) {
        for i in 0..d.len() {
            let a = d.y[i] as usize;
            let w = d.w[i];
            self.global[a] += w;
            self.table.entry(d.ctx[i]).or_insert_with(|| vec![0.0; self.n_actions])[a] += w;
        }
    }
}

impl Policy for NGram {
    fn probs(&self, _x: &[f32], ctx: u32) -> Vec<f32> {
        let gs: f32 = self.global.iter().sum::<f32>() + self.alpha * self.n_actions as f32;
        let prior: Vec<f32> = self.global.iter().map(|c| (c + self.alpha) / gs).collect();
        match self.table.get(&ctx) {
            Some(c) => {
                let k = 2.0; // strength of the global prior
                let s: f32 = c.iter().sum::<f32>() + k;
                c.iter().zip(&prior).map(|(c, p)| (c + k * p) / s).collect()
            }
            None => prior,
        }
    }
}
