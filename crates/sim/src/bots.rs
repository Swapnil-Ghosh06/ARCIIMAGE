use crate::world::*;
use mirror::Rng;

/// A scripted playstyle. Used for the Guardian, the generic-player prior and the benchmarks.
#[derive(Clone, Debug)]
pub struct Style {
    pub name: &'static str,
    pub aggression: f32,
    pub spacing: f32,
    pub chain2: f32,
    pub chain3: f32,
    pub finisher_heavy: f32,
    pub heavy_rate: f32,
    pub dodge_rate: f32,
    /// Of dodges: P(left), P(right); remainder is back.
    pub dodge_lr: [f32; 2],
    pub parry_rate: f32,
    pub noise: f32,
}

impl Style {
    pub fn presets() -> Vec<Style> {
        let s = |name, aggression, spacing, chain2, chain3, finisher_heavy, heavy_rate, dodge_rate, dodge_lr, parry_rate| Style {
            name, aggression, spacing, chain2, chain3, finisher_heavy, heavy_rate, dodge_rate, dodge_lr, parry_rate, noise: 0.06,
        };
        vec![
            s("rusher", 0.85, 2.0, 0.85, 0.8, 0.2, 0.15, 0.2, [0.4, 0.4], 0.05),
            s("turtle", 0.3, 3.5, 0.5, 0.3, 0.3, 0.2, 0.3, [0.2, 0.2], 0.45),
            s("combo-spammer", 0.7, 2.2, 0.95, 0.92, 0.05, 0.05, 0.25, [0.5, 0.3], 0.05),
            s("dodger", 0.5, 3.0, 0.6, 0.5, 0.3, 0.2, 0.7, [0.75, 0.15], 0.05),
            s("heavy-hitter", 0.6, 2.6, 0.4, 0.2, 0.7, 0.55, 0.3, [0.3, 0.3], 0.1),
        ]
    }
    pub fn warden() -> Style {
        Style {
            name: "warden", aggression: 0.6, spacing: 2.6, chain2: 0.75, chain3: 0.6, finisher_heavy: 0.4,
            heavy_rate: 0.35, dodge_rate: 0.15, dodge_lr: [0.2, 0.2], parry_rate: 0.18, noise: 0.05,
        }
    }
    pub fn random(rng: &mut Rng) -> Style {
        let l = rng.f32() * 0.8;
        Style {
            name: "random", aggression: 0.3 + rng.f32() * 0.6, spacing: 2.0 + rng.f32() * 1.8,
            chain2: rng.f32(), chain3: rng.f32(), finisher_heavy: rng.f32() * 0.7, heavy_rate: rng.f32() * 0.6,
            dodge_rate: rng.f32() * 0.7, dodge_lr: [l, (1.0 - l) * rng.f32()], parry_rate: rng.f32() * 0.4,
            noise: 0.03 + rng.f32() * 0.1,
        }
    }
}

#[derive(Clone, Debug)]
pub struct Bot {
    pub style: Style,
    rng: Rng,
    hold: u8,
    react_wait: u8,
}

impl Bot {
    pub fn new(style: Style, seed: u64) -> Self {
        Bot { style, rng: Rng::new(seed), hold: act::IDLE, react_wait: 0 }
    }

    /// Choose a relative action for fighter `me` this tick (None = keep holding movement).
    pub fn decide(&mut self, w: &World, me: usize) -> u8 {
        let s = self.style.clone();
        let (f, o) = (&w.f[me], &w.f[1 - me]);
        let d = w.dist();
        // React to an incoming attack (with a human-ish delay).
        if let Some((_, 0, _)) = o.atk_phase() {
            if d < 3.4 && f.free() {
                if self.react_wait == 0 { self.react_wait = 3 + self.rng.range(5) as u8; }
                self.react_wait -= 1;
                if self.react_wait == 0 {
                    let r = self.rng.f32();
                    if r < s.dodge_rate && f.dodge_cd == 0 {
                        let q = self.rng.f32();
                        return if q < s.dodge_lr[0] { act::DODGE_L } else if q < s.dodge_lr[0] + s.dodge_lr[1] { act::DODGE_R } else { act::DODGE_BACK };
                    }
                    if r < s.dodge_rate + s.parry_rate { return act::PARRY; }
                }
            }
        } else {
            self.react_wait = 0;
        }
        if let Some(k) = f.chain_window() {
            let p = if k == Atk::L1 { s.chain2 } else { s.chain3 };
            if self.rng.chance(p) {
                return if self.rng.chance(s.finisher_heavy * if k == Atk::L2 { 1.0 } else { 0.4 }) { act::HEAVY } else { act::LIGHT };
            }
        }
        if w.tick % DECIDE_EVERY != 0 || !f.free() {
            return self.hold;
        }
        if self.rng.chance(s.noise) {
            self.hold = self.rng.range(5) as u8;
            return self.hold;
        }
        // Punish a staggered or recovering opponent.
        let opening = matches!(o.st, St::Stagger { .. }) || matches!(o.atk_phase(), Some((_, 2, _)));
        if d < 2.5 && (opening || self.rng.chance(s.aggression * 0.35)) {
            return if self.rng.chance(s.heavy_rate) { act::HEAVY } else { act::LIGHT };
        }
        if d < 2.0 && self.rng.chance(0.1) && matches!(o.st, St::Idle | St::Move) {
            return act::PARRY;
        }
        self.hold = if d > s.spacing + 0.6 {
            if self.rng.chance(0.35 + s.aggression * 0.6) { act::APPROACH } else if self.rng.chance(0.5) { act::STRAFE_L } else { act::STRAFE_R }
        } else if d < s.spacing - 0.8 && !self.rng.chance(s.aggression) {
            act::RETREAT
        } else {
            let r = self.rng.f32();
            if r < s.aggression * 0.6 { act::APPROACH } else if r < 0.6 { act::STRAFE_L } else if r < 0.9 { act::STRAFE_R } else { act::IDLE }
        };
        self.hold
    }

    pub fn input(&mut self, w: &World, me: usize) -> Input {
        let a = self.decide(w, me);
        let mut inp = w.input_for(me, a);
        // Attack/dodge/parry presses are one-shot: drop held movement into them, then resume walking.
        if a >= act::LIGHT { self.hold = act::IDLE; inp.mv = if matches!(a, act::DODGE_L | act::DODGE_R | act::DODGE_BACK) { inp.mv } else { [0.0, 0.0] }; }
        inp
    }
}
