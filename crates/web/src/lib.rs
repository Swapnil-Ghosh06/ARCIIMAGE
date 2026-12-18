//! WASM bindings: the browser game asks the dragon's brain what to do and reports what happened.
use arcii_sim::dragon::{AllyView, DragonBrain, N_ALLIES};
use wasm_bindgen::prelude::*;

#[wasm_bindgen]
pub struct Brain {
    d: DragonBrain,
    seed: u64,
}

fn esc(s: &str) -> String {
    s.replace('\\', "\\\\").replace('"', "\\\"")
}

#[wasm_bindgen]
impl Brain {
    #[wasm_bindgen(constructor)]
    pub fn new(seed: u32) -> Brain {
        Brain { d: DragonBrain::new(seed as u64), seed: seed as u64 }
    }
    /// views: 4 allies × [alive, dist, sector, hp]. Returns attack | target << 4 | aim << 8, or -1.
    pub fn decide(&mut self, views: &[f32]) -> i32 {
        if views.len() < N_ALLIES * 4 { return -1; }
        let mut v = [AllyView::default(); N_ALLIES];
        for i in 0..N_ALLIES {
            let s = &views[i * 4..i * 4 + 4];
            v[i] = AllyView { alive: s[0] > 0.5, dist: s[1], sector: s[2] as u8, hp: s[3] };
        }
        match self.d.decide(&v) {
            Some((a, t, aim)) => (a as i32) | ((t as i32) << 4) | ((aim as i32) << 8),
            None => -1,
        }
    }
    pub fn reward(&mut self, r: f32) { self.d.reward(r); }
    pub fn observe_damage(&mut self, ally: u32, amount: f32) { self.d.observe_damage(ally as usize, amount); }
    pub fn observe_heal(&mut self, ally: u32, amount: f32) { self.d.observe_heal(ally as usize, amount); }
    pub fn observe_dodge(&mut self, dir: u8) { self.d.observe_dodge(dir); }
    pub fn observe_sector(&mut self, sector: u8) { self.d.observe_sector(sector); }
    pub fn note_hit(&mut self, attack: u32) { self.d.note_hit(attack as usize); }
    pub fn end_attempt(&mut self, dragon_won: bool) { self.d.end_attempt(dragon_won); }
    pub fn attempts(&self) -> u32 { self.d.attempts }
    pub fn journal(&self) -> String {
        let lines: Vec<String> = self.d.journal().iter().map(|l| format!("\"{}\"", esc(l))).collect();
        format!("{{\"attempts\":{},\"wins\":{},\"lines\":[{}]}}", self.d.attempts, self.d.wins, lines.join(","))
    }
    pub fn save(&self) -> Vec<u8> { self.d.save() }
    pub fn load(&mut self, b: &[u8]) -> bool {
        match DragonBrain::load(b, self.seed) { Some(d) => { self.d = d; true } None => false }
    }
}
