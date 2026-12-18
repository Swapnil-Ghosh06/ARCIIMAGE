//! The dragon's brain: learns how a squad fights it across attempts.
//! Two bandits (which attack, whom to hunt) plus recency-weighted habits of the player.
use mirror::bytes::{put_f32s, put_u32, Reader};
use mirror::{Bandit, Habits, Rng};

pub const N_ALLIES: usize = 4;
pub const N_ATTACKS: usize = 5;
pub const N_TARGETING: usize = 5;
pub const ATTACKS: [&str; N_ATTACKS] = ["Bite", "Fire breath", "Dive", "Tail sweep", "Wing gust"];
pub const TARGETING: [&str; N_TARGETING] = ["the nearest", "you", "the healer", "the hardest hitter", "the weakest"];
pub const ALLY_NAMES: [&str; N_ALLIES] = ["You", "Barbarian", "Mage", "Rogue"];

pub mod attack { pub const BITE: usize = 0; pub const FIRE: usize = 1; pub const DIVE: usize = 2; pub const TAIL: usize = 3; pub const GUST: usize = 4; }
pub mod aim { pub const CENTER: u32 = 0; pub const LEFT: u32 = 1; pub const RIGHT: u32 = 2; }
/// Player habit keys.
mod hk { pub const DODGE: u32 = 1; pub const SECTOR: u32 = 2; }
/// Dodge directions relative to the dragon: 0 left, 1 right, 2 back, 3 forward.
pub const DODGE_NAMES: [&str; 4] = ["left", "right", "backwards", "forwards"];

/// One ally as seen by the dragon at decision time.
#[derive(Clone, Copy, Debug, Default)]
pub struct AllyView {
    pub alive: bool,
    pub dist: f32,
    /// 0 front, 1 side, 2 behind (relative to the dragon's facing)
    pub sector: u8,
    pub hp: f32,
}

#[derive(Clone, Debug)]
pub struct DragonBrain {
    pub attack_bandit: Bandit,
    pub target_bandit: Bandit,
    pub habits: Habits,
    /// Per ally, this attempt: damage dealt to the dragon, healing done.
    pub dmg: [f32; N_ALLIES],
    pub heal: [f32; N_ALLIES],
    /// Last attempt totals (for the journal).
    pub last_dmg: [f32; N_ALLIES],
    pub last_heal: [f32; N_ALLIES],
    pub attack_hits: [u32; N_ATTACKS],
    pub attempts: u32,
    pub wins: u32,
    last: Option<(usize, usize)>,
    rng: Rng,
}

impl DragonBrain {
    pub fn new(seed: u64) -> Self {
        DragonBrain {
            attack_bandit: Bandit::new(N_ATTACKS), target_bandit: Bandit::new(N_TARGETING), habits: Habits::new(4, 0.92),
            dmg: [0.0; N_ALLIES], heal: [0.0; N_ALLIES], last_dmg: [0.0; N_ALLIES], last_heal: [0.0; N_ALLIES],
            attack_hits: [0; N_ATTACKS], attempts: 0, wins: 0, last: None, rng: Rng::new(seed),
        }
    }

    pub fn observe_damage(&mut self, ally: usize, amount: f32) { if ally < N_ALLIES { self.dmg[ally] += amount; } }
    pub fn observe_heal(&mut self, ally: usize, amount: f32) { if ally < N_ALLIES { self.heal[ally] += amount; } }
    pub fn observe_dodge(&mut self, dir: u8) { if dir < 4 { self.habits.observe(hk::DODGE, dir as usize); } }
    pub fn observe_sector(&mut self, sector: u8) { if sector < 3 { self.habits.observe(hk::SECTOR, sector as usize); } }
    pub fn note_hit(&mut self, attack: usize) { if attack < N_ATTACKS { self.attack_hits[attack] += 1; } }

    fn pick_target(&self, strategy: usize, v: &[AllyView; N_ALLIES]) -> Option<usize> {
        let alive: Vec<usize> = (0..N_ALLIES).filter(|&i| v[i].alive).collect();
        if alive.is_empty() { return None; }
        let by = |f: &dyn Fn(usize) -> f32| alive.iter().cloned().max_by(|&a, &b| f(a).partial_cmp(&f(b)).unwrap()).unwrap();
        let healer = || by(&|i| self.heal[i] + self.last_heal[i] * 0.5);
        Some(match strategy {
            1 if v[0].alive => 0,
            2 => healer(),
            3 => by(&|i| self.dmg[i] + self.last_dmg[i] * 0.5),
            4 => by(&|i| -v[i].hp),
            _ => by(&|i| -v[i].dist),
        })
    }

    /// Decide the next attack. Returns (attack, target ally, aim).
    pub fn decide(&mut self, v: &[AllyView; N_ALLIES]) -> Option<(usize, usize, u32)> {
        let alive = v.iter().filter(|a| a.alive).count();
        if alive == 0 { return None; }
        let near_front = v.iter().any(|a| a.alive && a.sector == 0 && a.dist < 9.0);
        let behind = v.iter().any(|a| a.alive && a.sector == 2 && a.dist < 10.0);
        let close = v.iter().filter(|a| a.alive && a.dist < 7.0).count();
        let mut avail = vec![attack::FIRE, attack::DIVE];
        if near_front { avail.push(attack::BITE); }
        if behind { avail.push(attack::TAIL); }
        if close >= 2 { avail.push(attack::GUST); }
        // A strong habit of fighting from behind makes the tail the obvious answer.
        let (p_behind, n) = self.habits.p(hk::SECTOR, 2);
        let atk = if behind && p_behind > 0.45 && n > 6.0 && self.rng.chance(0.6) {
            attack::TAIL
        } else {
            self.attack_bandit.select(&avail, &mut self.rng)?
        };
        let strat_avail: Vec<usize> = (0..N_TARGETING).collect();
        let strat = self.target_bandit.select(&strat_avail, &mut self.rng)?;
        let target = self.pick_target(strat, v)?;
        // Aim where the player habitually dodges.
        let aim = match self.habits.top(hk::DODGE) {
            Some((0, p, n)) if p > 0.5 && n > 4.0 && target == 0 => aim::LEFT,
            Some((1, p, n)) if p > 0.5 && n > 4.0 && target == 0 => aim::RIGHT,
            _ => aim::CENTER,
        };
        self.last = Some((atk, strat));
        Some((atk, target, aim))
    }

    /// Outcome of the last decision: positive when it hurt the squad, negative when it cost the dragon.
    pub fn reward(&mut self, r: f32) {
        if let Some((a, s)) = self.last.take() {
            self.attack_bandit.update(a, r);
            self.target_bandit.update(s, r);
        }
    }

    pub fn end_attempt(&mut self, dragon_won: bool) {
        self.attempts += 1;
        if dragon_won { self.wins += 1; }
        self.last_dmg = self.dmg;
        self.last_heal = self.heal;
        self.dmg = [0.0; N_ALLIES];
        self.heal = [0.0; N_ALLIES];
        self.last = None;
    }

    fn best(b: &Bandit, n: usize) -> Option<usize> {
        (0..n).filter(|&i| b.pulls(i) > 1.0).max_by(|&x, &y| b.mean(x).partial_cmp(&b.mean(y)).unwrap())
    }

    /// Plain-language journal. Every claim comes from the stats above.
    pub fn journal(&self) -> Vec<String> {
        let mut out = vec![];
        let total_heal: f32 = self.last_heal.iter().sum();
        if total_heal > 0.0 {
            let h = (0..N_ALLIES).max_by(|&a, &b| self.last_heal[a].partial_cmp(&self.last_heal[b]).unwrap()).unwrap();
            let hunting = Self::best(&self.target_bandit, N_TARGETING) == Some(2);
            out.push(format!("Your {} restored {} health last attempt.{}", ALLY_NAMES[h].to_lowercase(), self.last_heal[h].round(),
                if hunting { " It now hunts the healer first." } else { "" }));
        }
        let total_dmg: f32 = self.last_dmg.iter().sum();
        if total_dmg > 0.0 {
            let d = (0..N_ALLIES).max_by(|&a, &b| self.last_dmg[a].partial_cmp(&self.last_dmg[b]).unwrap()).unwrap();
            let who = if d == 0 { "You dealt".to_string() } else { format!("Your {} dealt", ALLY_NAMES[d].to_lowercase()) };
            out.push(format!("{} {}% of the damage.", who, (self.last_dmg[d] / total_dmg * 100.0).round()));
        }
        if let Some((d, n)) = self.habits.dist(hk::SECTOR) {
            if n > 6.0 && d[2] > 0.35 { out.push(format!("You fought from behind it {}% of the time. It now sweeps its tail.", (d[2] * 100.0).round())); }
            else if n > 6.0 && d[0] > 0.6 { out.push(format!("You faced its jaws {}% of the time.", (d[0] * 100.0).round())); }
        }
        if let Some((dir, p, n)) = self.habits.top(hk::DODGE) {
            if n > 4.0 {
                let reads = p > 0.5 && dir < 2;
                out.push(format!("You dodged {} {}% of the time.{}", DODGE_NAMES[dir], (p * 100.0).round(), if reads { " It now aims where you will be." } else { "" }));
            }
        }
        if let Some(s) = Self::best(&self.target_bandit, N_TARGETING) {
            out.push(format!("It has learned to strike {} first.", TARGETING[s]));
        }
        if let Some(a) = Self::best(&self.attack_bandit, N_ATTACKS) {
            out.push(format!("Its deadliest weapon against you: {} ({} hits so far).", ATTACKS[a].to_lowercase(), self.attack_hits[a]));
        }
        out
    }

    pub fn save(&self) -> Vec<u8> {
        let mut out = b"DRG1".to_vec();
        put_u32(&mut out, self.attempts);
        put_u32(&mut out, self.wins);
        self.attack_bandit.write(&mut out);
        self.target_bandit.write(&mut out);
        self.habits.write(&mut out);
        put_f32s(&mut out, &self.last_dmg);
        put_f32s(&mut out, &self.last_heal);
        put_f32s(&mut out, &self.attack_hits.map(|x| x as f32));
        out
    }

    /// Returns None on any corruption; the caller keeps its current brain.
    pub fn load(b: &[u8], seed: u64) -> Option<DragonBrain> {
        let mut r = Reader::new(b);
        if r.take(4)? != b"DRG1" { return None; }
        let mut d = DragonBrain::new(seed);
        d.attempts = r.u32()?;
        d.wins = r.u32()?;
        d.attack_bandit = Bandit::read(&mut r)?;
        d.target_bandit = Bandit::read(&mut r)?;
        d.habits = Habits::read(&mut r)?;
        if d.habits.n_actions != 4 || d.attack_bandit.arms() != N_ATTACKS || d.target_bandit.arms() != N_TARGETING { return None; }
        d.last_dmg = r.f32s()?.try_into().ok()?;
        d.last_heal = r.f32s()?.try_into().ok()?;
        d.attack_hits = r.f32s()?.iter().map(|&x| x as u32).collect::<Vec<_>>().try_into().ok()?;
        Some(d)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn squad() -> [AllyView; N_ALLIES] {
        [
            AllyView { alive: true, dist: 4.0, sector: 0, hp: 0.9 },
            AllyView { alive: true, dist: 5.0, sector: 1, hp: 0.8 },
            AllyView { alive: true, dist: 14.0, sector: 0, hp: 1.0 },
            AllyView { alive: true, dist: 11.0, sector: 1, hp: 0.7 },
        ]
    }

    #[test]
    fn learns_to_hunt_the_healer() {
        let mut d = DragonBrain::new(1);
        d.observe_heal(2, 300.0);
        let v = squad();
        let mut healer_picks = 0;
        for i in 0..400 {
            let (_, t, _) = d.decide(&v).unwrap();
            // Killing the healer is what actually wins fights.
            d.reward(if t == 2 { 0.9 } else { -0.2 });
            if i >= 300 && t == 2 { healer_picks += 1; }
        }
        assert!(healer_picks > 60, "healer picked {healer_picks}/100");
        d.end_attempt(true);
        assert!(d.journal().iter().any(|l| l.contains("hunts the healer")), "{:?}", d.journal());
    }

    #[test]
    fn reads_dodges_and_positions_and_roundtrips() {
        let mut d = DragonBrain::new(2);
        for _ in 0..12 { d.observe_dodge(0); d.observe_sector(2); }
        let mut v = squad();
        v[0].sector = 2;
        v[0].dist = 6.0;
        let mut tails = 0;
        let mut aimed = false;
        for _ in 0..50 {
            let (a, t, aimv) = d.decide(&v).unwrap();
            if a == attack::TAIL { tails += 1; }
            if t == 0 && aimv == aim::LEFT { aimed = true; }
            d.reward(0.0);
        }
        assert!(tails > 20, "tail {tails}");
        assert!(aimed);
        let b = d.save();
        let e = DragonBrain::load(&b, 3).unwrap();
        assert_eq!(e.habits.top(1).unwrap().0, 0);
        assert!(DragonBrain::load(&b[..b.len() - 2], 3).is_none());
    }
}
