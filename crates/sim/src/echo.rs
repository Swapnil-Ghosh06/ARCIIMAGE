use crate::features::{ctx, features};
use crate::world::*;
use mirror::{Bandit, Habits, Mlp, Policy, Rng};

/// Habit keys observed from the player.
pub mod hk {
    pub const AFTER_L1: u32 = 1;
    pub const AFTER_L2: u32 = 2;
    pub const WHEN_ATTACKED: u32 = 3;
    pub const OPENER: u32 = 4;
    pub const NEUTRAL_CLOSE: u32 = 5;
}

pub const N_COUNTERS: usize = 5;
pub const COUNTER_NAMES: [&str; N_COUNTERS] = ["Parry the third hit", "Punish the heavy", "Delay past your dodge", "Parry your opener", "Bait your parry"];

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Counter {
    ParryThird = 0,
    PunishHeavy = 1,
    ReadDodge = 2,
    ParryOpener = 3,
    BaitParry = 4,
}
const ALL: [Counter; N_COUNTERS] = [Counter::ParryThird, Counter::PunishHeavy, Counter::ReadDodge, Counter::ParryOpener, Counter::BaitParry];

/// Evidence for each counter from the player's habits: (probability, sample count).
pub fn habit_evidence(h: &Habits) -> [(f32, f32); N_COUNTERS] {
    let sum = |k: u32, acts: &[u8]| -> (f32, f32) {
        h.dist(k).map(|(d, n)| (acts.iter().map(|&a| d[a as usize]).sum(), n)).unwrap_or((0.0, 0.0))
    };
    [
        sum(hk::AFTER_L2, &[act::LIGHT]),
        sum(hk::NEUTRAL_CLOSE, &[act::HEAVY]),
        sum(hk::WHEN_ATTACKED, &[act::DODGE_L, act::DODGE_R, act::DODGE_BACK]),
        sum(hk::OPENER, &[act::LIGHT, act::HEAVY]),
        sum(hk::WHEN_ATTACKED, &[act::PARRY]),
    ]
}
const THRESH: [(f32, f32); N_COUNTERS] = [(0.5, 3.0), (0.3, 4.0), (0.35, 4.0), (0.5, 3.0), (0.25, 4.0)];

pub fn available(h: &Habits) -> Vec<usize> {
    let ev = habit_evidence(h);
    (0..N_COUNTERS).filter(|&i| ev[i].0 >= THRESH[i].0 && ev[i].1 >= THRESH[i].1).collect()
}

#[derive(Clone, Debug)]
struct Armed {
    c: Counter,
    ttl: u16,
    step: u8,
    wait: u16,
}

#[derive(Clone, Debug)]
struct Watch {
    c: usize,
    ticks: u16,
    my_hp: f32,
    opp_hp: f32,
    parried: bool,
}

/// The Echo: a learned imitation policy plus a habit-driven counter layer.
#[derive(Clone, Debug)]
pub struct EchoBrain {
    pub policy: Mlp,
    pub bandit: Bandit,
    pub generation: u32,
    pub temperature: f32,
    pub counter_rate: f32,
    pub fired: [u32; N_COUNTERS],
    pub landed: [u32; N_COUNTERS],
    rng: Rng,
    hold: u8,
    chain_decided: bool,
    armed: Option<Armed>,
    watch: Option<Watch>,
    prev_dist: f32,
}

impl EchoBrain {
    pub fn new(policy: Mlp, bandit: Bandit, generation: u32, seed: u64) -> Self {
        EchoBrain {
            policy, bandit, generation, temperature: 0.8, counter_rate: 0.3, fired: [0; N_COUNTERS], landed: [0; N_COUNTERS],
            rng: Rng::new(seed), hold: act::IDLE, chain_decided: false, armed: None, watch: None, prev_dist: 99.0,
        }
    }

    /// Returns the input for fighter `me` and whether to show a tell this tick.
    pub fn input(&mut self, w: &World, me: usize, habits: &Habits) -> (Input, bool) {
        let (f, o) = (&w.f[me], &w.f[1 - me]);
        let d = w.dist();
        let approaching = d < self.prev_dist - 0.02;
        self.prev_dist = d;

        if let Some(wt) = &mut self.watch {
            if let Some(Event::Parry { by, .. }) = w.events.iter().find(|e| matches!(e, Event::Parry { .. })) {
                if *by == me { wt.parried = true; }
            }
            wt.ticks = wt.ticks.saturating_sub(1);
            if wt.ticks == 0 || w.winner.is_some() {
                let dealt = wt.opp_hp - o.hp;
                let taken = wt.my_hp - f.hp;
                let r = ((dealt - taken) / 12.0 + if wt.parried { 0.6 } else { 0.0 }).clamp(-1.0, 1.0);
                self.bandit.update(wt.c, r);
                if r > 0.0 { self.landed[wt.c] += 1; }
                self.watch = None;
            }
        }

        if let Some(inp) = self.run_counter(w, me, d, approaching) {
            return (inp, false);
        }

        // Arm a counter, chosen by the bandit among those the player's habits justify.
        if self.armed.is_none() && self.watch.is_none() && f.free() && w.tick % DECIDE_EVERY == 0 && self.rng.chance(self.counter_rate) {
            let avail = available(habits);
            if let Some(c) = self.bandit.select(&avail, &mut self.rng) {
                self.armed = Some(Armed { c: ALL[c], ttl: 120, step: 0, wait: 0 });
                return (w.input_for(me, self.hold), true);
            }
        }

        // Imitation policy.
        let chain = f.chain_window().is_some();
        if !chain { self.chain_decided = false; }
        let decide = (f.free() && w.tick % DECIDE_EVERY == 0) || (chain && !self.chain_decided);
        if !decide {
            return (w.input_for(me, if f.free() { self.hold } else { act::IDLE }), false);
        }
        if chain { self.chain_decided = true; }
        let mut p = self.policy.probs(&features(w, me), ctx(w, me));
        if f.dodge_cd > 0 || chain {
            for a in [act::DODGE_L, act::DODGE_R, act::DODGE_BACK] { p[a as usize] = 0.0; }
        }
        if chain { p[act::PARRY as usize] = 0.0; }
        let inv_t = 1.0 / self.temperature.max(0.05);
        let pw: Vec<f32> = p.iter().map(|q| q.max(0.0).powf(inv_t)).collect();
        let a = self.rng.sample(&pw) as u8;
        if chain && a != act::LIGHT && a != act::HEAVY {
            return (Input::default(), false);
        }
        if a < act::LIGHT { self.hold = a; }
        (w.input_for(me, a), false)
    }

    fn fire(&mut self, w: &World, me: usize, c: Counter) {
        self.fired[c as usize] += 1;
        self.watch = Some(Watch { c: c as usize, ticks: 50, my_hp: w.f[me].hp, opp_hp: w.f[1 - me].hp, parried: false });
    }

    fn run_counter(&mut self, w: &World, me: usize, d: f32, approaching: bool) -> Option<Input> {
        let mut a = self.armed.take()?;
        let (f, o) = (&w.f[me], &w.f[1 - me]);
        a.ttl = a.ttl.saturating_sub(1);
        if a.ttl == 0 || !f.alive() {
            return None;
        }
        let mut out = None;
        let mut done = false;
        match a.c {
            Counter::ParryThird => {
                let threat = matches!(o.st, St::Atk { k: Atk::L2, .. }) || matches!(o.atk_phase(), Some((Atk::L3, 0, _)));
                if threat && f.free() {
                    out = Some(w.input_for(me, act::PARRY));
                    self.fire(w, me, a.c);
                    done = true;
                }
            }
            Counter::PunishHeavy => {
                if a.step == 0 {
                    if matches!(o.atk_phase(), Some((Atk::H | Atk::HF, 0, _))) && d < 3.6 && f.free() && f.dodge_cd == 0 {
                        out = Some(w.input_for(me, if self.rng.chance(0.5) { act::DODGE_L } else { act::DODGE_R }));
                        self.fire(w, me, a.c);
                        a.step = 1;
                    }
                } else if f.free() {
                    let open = matches!(o.atk_phase(), Some((_, 2, _))) || matches!(o.st, St::Stagger { .. });
                    if open {
                        out = Some(w.input_for(me, if d > 2.2 { act::APPROACH } else { act::LIGHT }));
                        if d <= 2.2 { done = true; }
                    } else if a.wait > 40 { done = true; } else { a.wait += 1; }
                }
            }
            Counter::ReadDodge => {
                if f.free() {
                    if d < 3.0 {
                        let mut inp = w.input_for(me, act::HEAVY);
                        inp.delayed = true;
                        out = Some(inp);
                        self.fire(w, me, a.c);
                        done = true;
                    } else {
                        out = Some(w.input_for(me, act::APPROACH));
                    }
                }
            }
            Counter::ParryOpener => {
                if f.free() && approaching && d > 2.3 && d < 3.1 {
                    out = Some(w.input_for(me, act::PARRY));
                    self.fire(w, me, a.c);
                    done = true;
                }
            }
            Counter::BaitParry => {
                if f.free() {
                    match a.step {
                        0 => {
                            if d > 2.2 { out = Some(w.input_for(me, act::APPROACH)); } else { a.step = 1; self.fire(w, me, a.c); }
                        }
                        1 => {
                            a.wait += 1;
                            out = Some(Input::default());
                            if a.wait > 16 || matches!(o.st, St::Parry { t, .. } if t >= PARRY_WINDOW) { a.step = 2; }
                        }
                        _ => {
                            out = Some(w.input_for(me, act::HEAVY));
                            done = true;
                        }
                    }
                }
            }
        }
        if !done { self.armed = Some(a); }
        out
    }
}
