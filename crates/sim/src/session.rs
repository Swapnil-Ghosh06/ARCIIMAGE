use crate::bots::{Bot, Style};
use crate::echo::{self, habit_evidence, hk, EchoBrain, COUNTER_NAMES, N_COUNTERS};
use crate::features::{ctx, features, DIM};
use crate::world::*;
use mirror::bytes::{put_u32, Reader};
use mirror::metrics::top_k_accuracy;
use mirror::{Bandit, Dataset, Habits, Mlp, NGram, Rng, TrainCfg};

pub const HIDDEN: usize = 48;
pub const MAX_FIGHTS: usize = 40;
pub const MAX_TICKS: u32 = 60 * 150;

/// Records one fighter's decisions as (features before the tick, chosen action).
/// Chain windows are resolved to a real choice: chained (light/heavy) or stopped (idle).
#[derive(Clone, Debug)]
pub struct Recorder {
    pub me: usize,
    pub data: Dataset,
    pre: Option<([f32; DIM], u32)>,
    was_free: bool,
    chain: Option<([f32; DIM], u32)>,
    in_chain: bool,
}

impl Recorder {
    pub fn new(me: usize) -> Self {
        Recorder { me, data: Dataset::new(DIM), pre: None, was_free: false, chain: None, in_chain: false }
    }
    pub fn before(&mut self, w: &World) {
        let p = (features(w, self.me), ctx(w, self.me));
        self.was_free = w.f[self.me].free();
        self.in_chain = w.f[self.me].chain_window().is_some();
        if self.in_chain && self.chain.is_none() { self.chain = Some(p); }
        self.pre = Some(p);
    }
    pub fn after(&mut self, w: &World) {
        let label = w.labels[self.me];
        if self.in_chain {
            if let (Some(l @ (act::LIGHT | act::HEAVY)), Some((x, c))) = (label, self.chain.take()) {
                self.data.push(&x, l, c, 1.0);
                return;
            }
        } else if self.was_free {
            if let (Some(l), Some((x, c))) = (label, self.pre) { self.data.push(&x, l, c, 1.0); }
        }
        if w.f[self.me].chain_window().is_none() {
            if let Some((x, c)) = self.chain.take() { self.data.push(&x, act::IDLE, c, 1.0); }
        }
    }
}

/// Watches fighter `me` and feeds the habit table the Echo's counters read.
#[derive(Clone, Debug, Default)]
pub struct Observer {
    prev_kind: Option<Atk>,
    prev_opp_kind: Option<Atk>,
    attacked_watch: u16,
    opener_watch: u16,
    prev_dist: f32,
}

impl Observer {
    pub fn observe(&mut self, w: &World, me: usize, h: &mut Habits) {
        let (f, o) = (&w.f[me], &w.f[1 - me]);
        let kind = if let St::Atk { k, .. } = f.st { Some(k) } else { None };
        let opp_kind = if let St::Atk { k, .. } = o.st { Some(k) } else { None };
        let label = w.labels[me];
        let d = w.dist();
        if let Some(pk @ (Atk::L1 | Atk::L2)) = self.prev_kind {
            if kind != Some(pk) {
                let key = if pk == Atk::L1 { hk::AFTER_L1 } else { hk::AFTER_L2 };
                match kind {
                    Some(k) => h.observe(key, if k.is_light() { act::LIGHT } else { act::HEAVY } as usize),
                    None if !matches!(f.st, St::Stun { .. } | St::Dead) => h.observe(key, act::IDLE as usize),
                    _ => {}
                }
            }
        }
        if let Some(l) = label {
            if l >= act::LIGHT && self.prev_kind.is_none() && d < 3.0 { h.observe(hk::NEUTRAL_CLOSE, l as usize); }
        }
        if opp_kind.is_some() && self.prev_opp_kind.is_none() && d < 3.6 && f.alive() { self.attacked_watch = 20; }
        if self.attacked_watch > 0 {
            if let Some(l) = label.filter(|&l| l >= act::LIGHT) {
                h.observe(hk::WHEN_ATTACKED, l as usize);
                self.attacked_watch = 0;
            } else {
                self.attacked_watch -= 1;
                if self.attacked_watch == 0 { h.observe(hk::WHEN_ATTACKED, act::IDLE as usize); }
            }
        }
        if self.prev_dist > 3.2 && d <= 2.9 { self.opener_watch = 40; }
        if self.opener_watch > 0 {
            if let Some(l) = label.filter(|&l| l >= act::LIGHT) {
                h.observe(hk::OPENER, l as usize);
                self.opener_watch = 0;
            } else {
                self.opener_watch -= 1;
                if self.opener_watch == 0 { h.observe(hk::OPENER, act::IDLE as usize); }
            }
        }
        self.prev_kind = kind;
        self.prev_opp_kind = opp_kind;
        self.prev_dist = d;
    }
}

pub fn guardian_world() -> World {
    let mut w = World::new([100.0, 150.0]);
    w.f[1].size = 1.3;
    w.f[1].speed = 0.1;
    w.f[1].dmg_mul = 1.1;
    w.f[1].max_poise = 26.0;
    w.f[1].poise = 26.0;
    w
}

/// Headless bot-vs-bot fight. Records fighter 0. Returns (recording, winner).
pub fn simulate_fight(a: &mut Bot, b: &mut Bot, mut w: World) -> (Dataset, Option<usize>) {
    let mut rec = Recorder::new(0);
    while w.winner.is_none() && w.tick < MAX_TICKS {
        rec.before(&w);
        let ia = a.input(&w, 0);
        let ib = b.input(&w, 1);
        w.step([ia, ib]);
        rec.after(&w);
    }
    (rec.data, w.winner)
}

/// The "generic player" prior: an MLP trained on scripted style bots fighting the Guardian.
pub fn prior_dataset(seed: u64) -> Dataset {
    let mut rng = Rng::new(seed);
    let mut d = Dataset::new(DIM);
    let mut styles = Style::presets();
    for _ in 0..4 { styles.push(Style::random(&mut rng)); }
    for (i, s) in styles.into_iter().enumerate() {
        for j in 0..2 {
            let mut a = Bot::new(s.clone(), seed + (i * 10 + j) as u64);
            let mut b = Bot::new(Style::warden(), seed + 999 + (i * 10 + j) as u64);
            let (rec, _) = simulate_fight(&mut a, &mut b, guardian_world());
            d.extend(&rec, 1.0);
        }
    }
    d
}

pub fn train_prior(d: &Dataset, seed: u64) -> Mlp {
    let mut m = Mlp::new(DIM, HIDDEN, N_ACTIONS, seed);
    m.train(d, &TrainCfg { epochs: 6, seed, ..Default::default() });
    m
}

/// Train an Echo policy: start from the prior, fine-tune on the player's fights (newest weighted
/// most), with a little prior data mixed in so a short first fight doesn't collapse the model.
pub fn train_echo_policy(prior: &Mlp, prior_data: &Dataset, fights: &[Dataset], seed: u64) -> Mlp {
    let mut d = Dataset::new(DIM);
    for (age, f) in fights.iter().rev().enumerate() {
        d.extend(f, 0.85f32.powi(age as i32));
    }
    let n_player = d.len().max(1);
    d.extend(prior_data, (0.25 * n_player as f32 / prior_data.len().max(1) as f32).min(0.3));
    let mut m = prior.clone();
    let epochs = if n_player < 1500 { 10 } else { 6 };
    m.train(&d, &TrainCfg { epochs, seed, lr: 2e-3, ..Default::default() });
    m
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Mode {
    Guardian,
    Echo,
}

pub struct Session {
    pub world: World,
    pub mode: Mode,
    pub fights: Vec<Dataset>,
    pub habits: Habits,
    pub echo: Option<EchoBrain>,
    pub generation: u32,
    pub predictability: Option<f32>,
    pub baseline_predictability: Option<f32>,
    pub echo_wins: u32,
    pub echo_losses_streak: u32,
    pub last_won: Option<bool>,
    pub fights_played: u32,
    /// Counter stats from the last Echo fight (kept when the next generation replaces the brain).
    pub last_fired: [u32; N_COUNTERS],
    pub last_landed: [u32; N_COUNTERS],
    /// A fight was recorded since the last training (so predictability is measured on unseen data).
    new_fight: bool,
    prior: Option<(Mlp, Dataset)>,
    rec: Recorder,
    obs: Observer,
    guardian: Bot,
    rng: Rng,
    seed: u64,
}

impl Session {
    pub fn new(seed: u64) -> Self {
        Session {
            world: guardian_world(), mode: Mode::Guardian, fights: vec![], habits: Habits::new(N_ACTIONS, 0.93),
            echo: None, generation: 0, predictability: None, baseline_predictability: None, echo_wins: 0,
            echo_losses_streak: 0, last_won: None, fights_played: 0, last_fired: [0; N_COUNTERS], last_landed: [0; N_COUNTERS], new_fight: false, prior: None, rec: Recorder::new(0),
            obs: Observer::default(), guardian: Bot::new(Style::warden(), seed ^ 77), rng: Rng::new(seed), seed,
        }
    }

    pub fn start_fight(&mut self, mode: Mode) {
        self.mode = if mode == Mode::Echo && self.echo.is_none() { Mode::Guardian } else { mode };
        self.world = match self.mode {
            Mode::Guardian => guardian_world(),
            Mode::Echo => World::new([100.0, 100.0]),
        };
        self.rec = Recorder::new(0);
        self.obs = Observer::default();
        self.guardian = Bot::new(Style::warden(), self.rng.next_u64());
        if let Some(e) = &mut self.echo {
            // Strength cap: ease off after repeated player losses.
            let ease = self.echo_losses_streak >= 2;
            e.counter_rate = (0.22 + 0.05 * e.generation.min(5) as f32) * if ease { 0.5 } else { 1.0 };
            e.temperature = if ease { 1.15 } else { 0.8 };
        }
    }

    /// Advance one 60 Hz tick with the player's input. Returns true when the fight just ended.
    pub fn step(&mut self, inp: Input) -> bool {
        if self.world.winner.is_some() { return false; }
        self.rec.before(&self.world);
        let (opp, tell) = match (self.mode, &mut self.echo) {
            (Mode::Echo, Some(e)) => e.input(&self.world, 1, &self.habits),
            _ => (self.guardian.input(&self.world, 1), false),
        };
        self.world.step([inp, opp]);
        if tell {
            self.world.f[1].tell = 24;
            self.world.events.push(Event::Tell { by: 1 });
        }
        self.rec.after(&self.world);
        self.obs.observe(&self.world, 0, &mut self.habits);
        if self.world.winner.is_some() || self.world.tick >= MAX_TICKS {
            if self.world.winner.is_none() { self.world.winner = Some(if self.world.f[0].hp >= self.world.f[1].hp * 100.0 / self.world.f[1].max_hp { 0 } else { 1 }); }
            self.finish();
            return true;
        }
        false
    }

    fn finish(&mut self) {
        let won = self.world.winner == Some(0);
        self.last_won = Some(won);
        self.fights_played += 1;
        if self.mode == Mode::Echo {
            if won { self.echo_wins += 1; self.echo_losses_streak = 0; } else { self.echo_losses_streak += 1; }
        }
        let rec = std::mem::replace(&mut self.rec, Recorder::new(0)).data;
        if rec.len() >= 10 {
            self.new_fight = true;
            self.fights.push(rec);
            if self.fights.len() > MAX_FIGHTS { self.fights.remove(0); }
        }
    }

    fn prior(&mut self) -> &(Mlp, Dataset) {
        if self.prior.is_none() {
            let d = prior_dataset(self.seed ^ 0xA5);
            self.prior = Some((train_prior(&d, 11), d));
        }
        self.prior.as_ref().unwrap()
    }

    /// Train the next Echo generation. Measures predictability first: how well the *current*
    /// model predicted the fight that just happened (before it learns from it).
    pub fn train_echo(&mut self) {
        let seed = self.rng.next_u64();
        let (prior, prior_data) = { let p = self.prior(); (p.0.clone(), p.1.clone()) };
        self.predictability = None;
        self.baseline_predictability = None;
        if let Some(latest) = self.fights.last().filter(|_| self.new_fight) {
            let model = self.echo.as_ref().map(|e| &e.policy).unwrap_or(&prior);
            self.predictability = Some(top_k_accuracy(model, latest, 1));
            let mut base = NGram::new(N_ACTIONS);
            base.fit(&prior_data);
            for f in &self.fights[..self.fights.len() - 1] { base.fit(f); }
            self.baseline_predictability = Some(top_k_accuracy(&base, latest, 1));
        }
        match (&self.echo, self.mode) {
            (Some(e), Mode::Echo) => { self.last_fired = e.fired; self.last_landed = e.landed; }
            _ => { self.last_fired = [0; N_COUNTERS]; self.last_landed = [0; N_COUNTERS]; }
        }
        self.new_fight = false;
        let policy = train_echo_policy(&prior, &prior_data, &self.fights, seed);
        let bandit = self.echo.as_ref().map(|e| e.bandit.clone()).unwrap_or_else(|| Bandit::new(N_COUNTERS));
        self.generation += 1;
        self.echo = Some(EchoBrain::new(policy, bandit, self.generation, seed ^ 3));
    }

    pub fn rank(&self) -> &'static str {
        match self.predictability {
            None => "Unknown",
            Some(p) if p >= 0.55 => "Predictable",
            Some(p) if p >= 0.4 => "Adaptive",
            Some(_) => "Unreadable",
        }
    }

    /// Plain-language facts behind the Echo's behaviour. Every number comes from real stats.
    pub fn reflection_facts(&self) -> Vec<String> {
        let ev = habit_evidence(&self.habits);
        let avail = echo::available(&self.habits);
        let pct = |p: f32| (p * 100.0).round() as i32;
        let mut out = vec![];
        let says = |i: usize| if avail.contains(&i) { "It now punishes this." } else { "Not enough of a pattern to counter yet." };
        if ev[0].1 >= 2.0 { out.push(format!("After light-light, you threw a third light {}% of the time. {}", pct(ev[0].0), if avail.contains(&0) { "It now parries hit three." } else { says(0) })); }
        if ev[1].1 >= 2.0 { out.push(format!("Up close, {}% of your attacks were heavies. {}", pct(ev[1].0), if avail.contains(&1) { "It now sidesteps your heavy and punishes the recovery." } else { says(1) })); }
        if ev[2].1 >= 2.0 {
            let side = self.habits.dist(hk::WHEN_ATTACKED).map(|(d, _)| {
                let (l, r, b) = (d[act::DODGE_L as usize], d[act::DODGE_R as usize], d[act::DODGE_BACK as usize]);
                if l >= r && l >= b { "left" } else if r >= b { "right" } else { "backwards" }
            }).unwrap_or("away");
            let side = if ev[2].0 > 0.0 { format!(", mostly {side}") } else { String::new() };
            out.push(format!("When attacked, you dodged {}% of the time{}. {}", pct(ev[2].0), side, if avail.contains(&2) { "It now delays its strikes past your dodge." } else { says(2) }));
        }
        if ev[3].1 >= 2.0 { out.push(format!("You struck first {}% of the times you closed in. {}", pct(ev[3].0), if avail.contains(&3) { "It now parries as you approach." } else { says(3) })); }
        if ev[4].1 >= 2.0 { out.push(format!("Under pressure you parried {}% of the time. {}", pct(ev[4].0), if avail.contains(&4) { "It now waits out your parry, then strikes." } else { says(4) })); }
        if let Some((i, _)) = (0..N_COUNTERS).filter(|&i| self.last_fired[i] > 0).map(|i| (i, self.last_landed[i])).max_by_key(|x| x.1) {
            out.push(format!("Last fight its best counter was \"{}\": it worked {} of {} times.", COUNTER_NAMES[i], self.last_landed[i], self.last_fired[i]));
        }
        out
    }

    pub fn total_samples(&self) -> usize {
        self.fights.iter().map(|f| f.len()).sum()
    }

    pub fn save(&self) -> Vec<u8> {
        let mut out = b"ARC2".to_vec();
        put_u32(&mut out, self.generation);
        put_u32(&mut out, self.echo_wins);
        put_u32(&mut out, self.fights_played);
        self.habits.write(&mut out);
        match &self.echo {
            Some(e) => { out.push(1); e.bandit.write(&mut out); let b = e.policy.to_bytes(); put_u32(&mut out, b.len() as u32); out.extend(b); }
            None => out.push(0),
        }
        put_u32(&mut out, self.fights.len() as u32);
        for f in &self.fights { f.write(&mut out); }
        out
    }

    /// Restore a save. On any corruption, returns false and leaves the session untouched.
    pub fn load(&mut self, b: &[u8]) -> bool {
        let parsed = (|| {
            let mut r = Reader::new(b);
            if r.take(4)? != b"ARC2" { return None; }
            let (generation, wins, played) = (r.u32()?, r.u32()?, r.u32()?);
            let habits = Habits::read(&mut r)?;
            let echo = if r.u8()? == 1 {
                let bandit = Bandit::read(&mut r)?;
                let n = r.u32()? as usize;
                let policy = Mlp::from_bytes(r.take(n)?)?;
                if policy.inp != DIM || policy.out != N_ACTIONS || bandit.arms() != N_COUNTERS { return None; }
                Some(EchoBrain::new(policy, bandit, generation, self.seed ^ 3))
            } else { None };
            let n = r.u32()? as usize;
            let fights = (0..n.min(MAX_FIGHTS)).map(|_| Dataset::read(&mut r).filter(|d| d.dim == DIM)).collect::<Option<Vec<_>>>()?;
            Some((generation, wins, played, habits, echo, fights))
        })();
        match parsed {
            Some((g, w, p, h, e, f)) => {
                self.generation = g; self.echo_wins = w; self.fights_played = p; self.habits = h; self.echo = e; self.fights = f;
                true
            }
            None => false,
        }
    }

    /// Recordings to share for the community dataset. Only game state and actions: no identity.
    pub fn export_recordings(&self) -> Vec<u8> {
        let mut out = b"ARCX".to_vec();
        put_u32(&mut out, 1); // format version; export implies the contributor ticked consent
        put_u32(&mut out, self.fights.len() as u32);
        for f in &self.fights { f.write(&mut out); }
        out
    }
}

pub fn read_export(b: &[u8]) -> Option<Vec<Dataset>> {
    let mut r = Reader::new(b);
    if r.take(4)? != b"ARCX" || r.u32()? != 1 { return None; }
    let n = r.u32()? as usize;
    (0..n).map(|_| Dataset::read(&mut r).filter(|d| d.dim == DIM)).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn bot_fights_finish_and_record() {
        let mut a = Bot::new(Style::presets()[0].clone(), 1);
        let mut b = Bot::new(Style::warden(), 2);
        let (rec, winner) = simulate_fight(&mut a, &mut b, guardian_world());
        assert!(winner.is_some(), "fight should end");
        assert!(rec.len() > 30, "recorded {}", rec.len());
        assert!(rec.y.iter().any(|&y| y == act::LIGHT));
    }

    #[test]
    fn combat_rules() {
        let atk = |w: &mut World| { let mut i = Input::default(); i.light = true; w.step([i, Input::default()]); };
        let close = || { let mut w = World::new([100.0, 100.0]); w.f[0].pos = [0.0, -0.9]; w.f[1].pos = [0.0, 0.9]; w };
        // Parry inside the window staggers the attacker and costs the defender nothing.
        let mut w = close();
        w.f[1].st = St::Parry { t: 0 };
        atk(&mut w);
        for _ in 0..12 { w.step([Input::default(); 2]); }
        assert!(matches!(w.f[0].st, St::Stagger { .. }), "{:?}", w.f[0].st);
        assert_eq!(w.f[1].hp, 100.0);
        // Dodging through the active frames avoids damage.
        let mut w = close();
        atk(&mut w);
        for _ in 0..5 { w.step([Input::default(); 2]); }
        w.f[1].st = St::Dodge { t: 3, dir: [1.0, 0.0] };
        for _ in 0..3 { w.step([Input::default(); 2]); }
        assert_eq!(w.f[1].hp, 100.0);
        // No stamina, no attack.
        let mut w = close();
        w.f[0].stamina = 0.0;
        atk(&mut w);
        assert!(w.f[0].free());
        // Hyper-armor: the Warden keeps swinging through a light hit.
        let mut w = guardian_world();
        w.f[0].pos = [0.0, -1.2]; w.f[1].pos = [0.0, 1.2];
        w.f[1].st = St::Atk { k: Atk::H, t: 0, hit: false };
        atk(&mut w);
        for _ in 0..12 { w.step([Input::default(); 2]); }
        assert!(w.f[1].hp < 150.0);
        assert!(matches!(w.f[1].st, St::Atk { .. }), "{:?}", w.f[1].st);
    }

    #[test]
    fn deterministic() {
        let run = || {
            let mut a = Bot::new(Style::presets()[2].clone(), 5);
            let mut b = Bot::new(Style::warden(), 6);
            simulate_fight(&mut a, &mut b, guardian_world()).0.y
        };
        assert_eq!(run(), run());
    }

    #[test]
    fn session_trains_echo_and_saves() {
        let mut s = Session::new(42);
        let mut bot = Bot::new(Style::presets()[2].clone(), 9);
        for _ in 0..2 {
            s.start_fight(if s.echo.is_some() { Mode::Echo } else { Mode::Guardian });
            while !s.step(bot.input(&s.world, 0)) {}
            s.train_echo();
        }
        assert_eq!(s.generation, 2);
        assert!(s.predictability.is_some());
        assert!(!s.reflection_facts().is_empty(), "combo spammer should leave habits");
        let save = s.save();
        let mut t = Session::new(1);
        assert!(t.load(&save));
        assert_eq!(t.generation, 2);
        assert!(!t.load(&save[..save.len() - 3]));
        assert_eq!(read_export(&s.export_recordings()).unwrap().len(), s.fights.len());
    }
}
