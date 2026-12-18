use crate::Rng;

/// Discounted UCB1 over counter strategies. Rewards in [-1, 1]. Discounting lets it drop a
/// counter that used to work once the player adapts.
#[derive(Clone, Debug)]
pub struct Bandit {
    n: Vec<f32>,
    s: Vec<f32>,
    pub gamma: f32,
    pub c: f32,
}

impl Bandit {
    pub fn new(arms: usize) -> Self {
        Bandit { n: vec![0.0; arms], s: vec![0.0; arms], gamma: 0.97, c: 0.8 }
    }
    pub fn select(&self, allowed: &[usize], rng: &mut Rng) -> Option<usize> {
        if allowed.is_empty() {
            return None;
        }
        let untried: Vec<usize> = allowed.iter().cloned().filter(|&a| self.n[a] < 0.5).collect();
        if !untried.is_empty() {
            return Some(untried[rng.range(untried.len())]);
        }
        let total: f32 = allowed.iter().map(|&a| self.n[a]).sum::<f32>().max(1.0);
        allowed.iter().cloned().map(|a| (a, self.s[a] / self.n[a] + self.c * (total.ln() / self.n[a]).sqrt()))
            .fold(None, |b: Option<(usize, f32)>, x| match b { Some(b) if b.1 >= x.1 => Some(b), _ => Some(x) })
            .map(|x| x.0)
    }
    pub fn update(&mut self, arm: usize, reward: f32) {
        for i in 0..self.n.len() {
            self.n[i] *= self.gamma;
            self.s[i] *= self.gamma;
        }
        self.n[arm] += 1.0;
        self.s[arm] += reward.clamp(-1.0, 1.0);
    }
    pub fn mean(&self, arm: usize) -> f32 {
        if self.n[arm] > 0.0 { self.s[arm] / self.n[arm] } else { 0.0 }
    }
    pub fn arms(&self) -> usize {
        self.n.len()
    }
    pub fn pulls(&self, arm: usize) -> f32 {
        self.n[arm]
    }
}

impl Bandit {
    pub fn write(&self, out: &mut Vec<u8>) {
        crate::bytes::put_f32s(out, &self.n);
        crate::bytes::put_f32s(out, &self.s);
    }
    pub fn read(r: &mut crate::bytes::Reader) -> Option<Bandit> {
        let n = r.f32s()?;
        let s = r.f32s()?;
        if n.len() != s.len() { return None; }
        Some(Bandit { n, s, gamma: 0.97, c: 0.8 })
    }
}
