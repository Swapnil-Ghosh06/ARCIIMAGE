pub const ARENA_R: f32 = 11.0;
pub const N_ACTIONS: usize = 11;
pub const DECIDE_EVERY: u32 = 6;

/// Relative, engine-level actions: what the player *chose*, independent of camera/world axes.
pub mod act {
    pub const IDLE: u8 = 0;
    pub const APPROACH: u8 = 1;
    pub const RETREAT: u8 = 2;
    pub const STRAFE_L: u8 = 3;
    pub const STRAFE_R: u8 = 4;
    pub const LIGHT: u8 = 5;
    pub const HEAVY: u8 = 6;
    pub const DODGE_L: u8 = 7;
    pub const DODGE_R: u8 = 8;
    pub const DODGE_BACK: u8 = 9;
    pub const PARRY: u8 = 10;
    pub const NAMES: [&str; 11] =
        ["idle", "approach", "retreat", "strafe left", "strafe right", "light", "heavy", "dodge left", "dodge right", "dodge back", "parry"];
}

#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Input {
    /// World-space movement (x, z), length <= 1.
    pub mv: [f32; 2],
    pub light: bool,
    pub heavy: bool,
    pub dodge: bool,
    pub parry: bool,
    /// With `heavy`: the delayed, wide heavy (used by the Echo's dodge-read counter).
    pub delayed: bool,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Atk {
    L1,
    L2,
    L3,
    H,
    /// Heavy finisher out of a light string.
    HF,
    /// Delayed heavy: long wind-up, wide arc. Beats reflex dodges.
    HD,
}

pub struct AtkData {
    pub startup: u16,
    pub active: u16,
    pub recovery: u16,
    pub dmg: f32,
    pub range: f32,
    /// cos of half-arc: target must be within this cone.
    pub arc_cos: f32,
    pub stun: u16,
    pub lunge: f32,
    pub hitstop: u8,
    pub stamina: f32,
}

impl Atk {
    pub fn data(self) -> AtkData {
        let d = |startup, active, recovery, dmg, range, arc_cos, stun, lunge, hitstop, stamina| AtkData {
            startup, active, recovery, dmg, range, arc_cos, stun, lunge, hitstop, stamina,
        };
        match self {
            Atk::L1 => d(7, 4, 12, 6.0, 2.3, 0.55, 20, 0.07, 4, 12.0),
            Atk::L2 => d(7, 4, 14, 7.0, 2.3, 0.55, 14, 0.07, 4, 12.0),
            Atk::L3 => d(10, 5, 20, 11.0, 2.6, 0.4, 26, 0.11, 6, 16.0),
            Atk::H => d(18, 6, 24, 16.0, 2.8, 0.3, 28, 0.09, 8, 24.0),
            Atk::HF => d(13, 6, 22, 14.0, 2.8, 0.3, 28, 0.09, 8, 22.0),
            Atk::HD => d(28, 6, 22, 15.0, 3.0, -0.1, 28, 0.12, 8, 24.0),
        }
    }
    pub fn code(self) -> u8 {
        match self { Atk::L1 => 1, Atk::L2 => 2, Atk::L3 => 3, Atk::H => 4, Atk::HF => 5, Atk::HD => 6 }
    }
    pub fn is_light(self) -> bool {
        matches!(self, Atk::L1 | Atk::L2 | Atk::L3)
    }
}

pub const DODGE_LEN: u16 = 18;
pub const DODGE_IFRAMES: (u16, u16) = (2, 12);
pub const PARRY_LEN: u16 = 22;
pub const PARRY_WINDOW: u16 = 9;
pub const STAGGER_LEN: u16 = 42;
pub const MAX_STAMINA: f32 = 100.0;
/// Stamina refills only after this many ticks without spending it.
pub const STAMINA_DELAY: u16 = 36;
pub const STAMINA_REGEN: f32 = 1.0;
pub const COST_DODGE: f32 = 22.0;
pub const COST_PARRY: f32 = 10.0;
/// Frames after an attack's active phase from which a chain input is accepted.
pub const CHAIN_AFTER_ACTIVE: u16 = 4;

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum St {
    Idle,
    Move,
    Atk { k: Atk, t: u16, hit: bool },
    Dodge { t: u16, dir: [f32; 2] },
    Parry { t: u16 },
    Stun { t: u16, dur: u16 },
    Stagger { t: u16 },
    Dead,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Btn {
    Light,
    Heavy,
    Dodge,
    Parry,
}

#[derive(Clone, Debug)]
pub struct Fighter {
    pub pos: [f32; 2],
    pub facing: f32,
    pub hp: f32,
    pub max_hp: f32,
    pub st: St,
    pub size: f32,
    pub speed: f32,
    pub dmg_mul: f32,
    pub dodge_cd: u16,
    pub last_act: u8,
    /// > 0 while showing a counter tell.
    pub tell: u16,
    pub knock: [f32; 2],
    pub stamina: f32,
    stamina_wait: u16,
    /// Hyper-armor: while attacking, hits only stagger once this is used up. 0 = always flinch.
    pub max_poise: f32,
    pub poise: f32,
    buf: Option<(Btn, u8)>,
}

impl Fighter {
    pub fn new(pos: [f32; 2], hp: f32) -> Self {
        Fighter {
            pos, facing: 0.0, hp, max_hp: hp, st: St::Idle, size: 1.0, speed: 0.115, dmg_mul: 1.0,
            dodge_cd: 0, last_act: act::IDLE, tell: 0, knock: [0.0; 2], stamina: MAX_STAMINA, stamina_wait: 0,
            max_poise: 0.0, poise: 0.0, buf: None,
        }
    }
    pub fn fwd(&self) -> [f32; 2] {
        [self.facing.sin(), self.facing.cos()]
    }
    pub fn invulnerable(&self) -> bool {
        matches!(self.st, St::Dodge { t, .. } if t >= DODGE_IFRAMES.0 && t < DODGE_IFRAMES.1)
    }
    /// Free to start a new action (not mid-animation).
    pub fn free(&self) -> bool {
        matches!(self.st, St::Idle | St::Move)
    }
    /// Can act this tick: free, or in a chainable attack window.
    pub fn actionable(&self) -> bool {
        self.free() || self.chain_window().is_some()
    }
    pub fn chain_window(&self) -> Option<Atk> {
        if let St::Atk { k, t, .. } = self.st {
            let d = k.data();
            if matches!(k, Atk::L1 | Atk::L2) && t >= d.startup + d.active + CHAIN_AFTER_ACTIVE.min(d.recovery) {
                return Some(k);
            }
        }
        None
    }
    /// Souls rule: any action is allowed while stamina is above zero; the bar may go empty.
    fn spend(&mut self, cost: f32) -> bool {
        if self.stamina <= 0.0 {
            return false;
        }
        self.stamina = (self.stamina - cost).max(0.0);
        self.stamina_wait = STAMINA_DELAY;
        true
    }
    pub fn alive(&self) -> bool {
        self.st != St::Dead
    }
    /// (phase 0 startup / 1 active / 2 recovery, progress 0..1)
    pub fn atk_phase(&self) -> Option<(Atk, u8, f32)> {
        if let St::Atk { k, t, .. } = self.st {
            let d = k.data();
            let t = t as f32;
            let (s, a, r) = (d.startup as f32, d.active as f32, d.recovery as f32);
            return Some(if t < s { (k, 0, t / s) } else if t < s + a { (k, 1, (t - s) / a) } else { (k, 2, ((t - s - a) / r).min(1.0)) });
        }
        None
    }
}

#[derive(Clone, Debug, PartialEq)]
pub enum Event {
    Hit { target: usize, dmg: f32, heavy: bool, pos: [f32; 2] },
    Parry { by: usize, pos: [f32; 2] },
    Dodged { by: usize, pos: [f32; 2] },
    Whiff { by: usize },
    Swing { by: usize, heavy: bool },
    Tell { by: usize },
    Ko { target: usize },
}

pub fn sub(a: [f32; 2], b: [f32; 2]) -> [f32; 2] {
    [a[0] - b[0], a[1] - b[1]]
}
pub fn len(a: [f32; 2]) -> f32 {
    (a[0] * a[0] + a[1] * a[1]).sqrt()
}
pub fn norm(a: [f32; 2]) -> [f32; 2] {
    let l = len(a);
    if l < 1e-6 { [0.0, 1.0] } else { [a[0] / l, a[1] / l] }
}
pub fn dot(a: [f32; 2], b: [f32; 2]) -> f32 {
    a[0] * b[0] + a[1] * b[1]
}
/// Right-hand lateral of a direction (consistent everywhere: labels and bot/echo output).
pub fn right_of(d: [f32; 2]) -> [f32; 2] {
    [-d[1], d[0]]
}
fn turn_toward(cur: f32, target: f32, rate: f32) -> f32 {
    let mut d = target - cur;
    while d > std::f32::consts::PI { d -= std::f32::consts::TAU; }
    while d < -std::f32::consts::PI { d += std::f32::consts::TAU; }
    cur + d.clamp(-rate, rate)
}

#[derive(Clone, Debug)]
pub struct World {
    pub f: [Fighter; 2],
    pub tick: u32,
    pub hitstop: u8,
    pub events: Vec<Event>,
    pub winner: Option<usize>,
    /// Per fighter: action label produced this tick (started action, or movement on decision ticks).
    pub labels: [Option<u8>; 2],
}

impl World {
    pub fn new(hp: [f32; 2]) -> Self {
        let mut a = Fighter::new([0.0, -4.5], hp[0]);
        let mut b = Fighter::new([0.0, 4.5], hp[1]);
        a.facing = 0.0;
        b.facing = std::f32::consts::PI;
        World { f: [a, b], tick: 0, hitstop: 0, events: vec![], winner: None, labels: [None; 2] }
    }

    pub fn toward(&self, i: usize) -> [f32; 2] {
        norm(sub(self.f[1 - i].pos, self.f[i].pos))
    }
    pub fn dist(&self) -> f32 {
        len(sub(self.f[0].pos, self.f[1].pos))
    }

    /// Relative action label for fighter `i` given its world-space input direction.
    pub fn move_label(&self, i: usize, mv: [f32; 2]) -> u8 {
        if len(mv) < 0.2 {
            return act::IDLE;
        }
        let t = self.toward(i);
        let (f, l) = (dot(mv, t), dot(mv, right_of(t)));
        if f.abs() >= l.abs() {
            if f > 0.0 { act::APPROACH } else { act::RETREAT }
        } else if l > 0.0 { act::STRAFE_R } else { act::STRAFE_L }
    }
    fn dodge_label(&self, i: usize, dir: [f32; 2]) -> u8 {
        let t = self.toward(i);
        let (f, l) = (dot(dir, t), dot(dir, right_of(t)));
        if f < -0.5 && f.abs() > l.abs() { act::DODGE_BACK } else if l > 0.0 { act::DODGE_R } else { act::DODGE_L }
    }
    /// Inverse of the labels: turn a relative action into a world-space input.
    pub fn input_for(&self, i: usize, a: u8) -> Input {
        let t = self.toward(i);
        let r = right_of(t);
        let neg = |v: [f32; 2]| [-v[0], -v[1]];
        let mut inp = Input::default();
        match a {
            act::APPROACH => inp.mv = t,
            act::RETREAT => inp.mv = neg(t),
            act::STRAFE_L => inp.mv = neg(r),
            act::STRAFE_R => inp.mv = r,
            act::LIGHT => inp.light = true,
            act::HEAVY => inp.heavy = true,
            act::DODGE_L => { inp.dodge = true; inp.mv = neg(r) }
            act::DODGE_R => { inp.dodge = true; inp.mv = r }
            act::DODGE_BACK => { inp.dodge = true; inp.mv = neg(t) }
            act::PARRY => inp.parry = true,
            _ => {}
        }
        inp
    }

    pub fn step(&mut self, inp: [Input; 2]) {
        self.events.clear();
        self.labels = [None; 2];
        for i in 0..2 {
            let f = &mut self.f[i];
            let pressed = if inp[i].light { Some(Btn::Light) } else if inp[i].heavy { Some(Btn::Heavy) }
                else if inp[i].dodge { Some(Btn::Dodge) } else if inp[i].parry { Some(Btn::Parry) } else { None };
            match pressed {
                Some(b) => f.buf = Some((b, 0)),
                None => if let Some((b, age)) = f.buf { f.buf = if age >= 9 { None } else { Some((b, age + 1)) } },
            }
            if f.tell > 0 { f.tell -= 1; }
        }
        if self.winner.is_some() {
            return;
        }
        if self.hitstop > 0 {
            self.hitstop -= 1;
            return;
        }
        self.tick += 1;
        for i in 0..2 {
            self.act(i, inp[i]);
        }
        for i in 0..2 {
            self.advance(i);
        }
        self.resolve_hits();
        self.separate();
        for i in 0..2 {
            if let Some(l) = self.labels[i] { self.f[i].last_act = l; }
        }
    }

    fn act(&mut self, i: usize, inp: Input) {
        let toward = self.toward(i);
        let decision_tick = self.tick % DECIDE_EVERY == 0;
        let started = {
            let f = &mut self.f[i];
            if !f.alive() || !f.actionable() {
                None
            } else if let Some((b, _)) = f.buf {
                let chain = f.chain_window();
                let res = match b {
                    Btn::Light if (f.free() || chain.is_some()) && f.spend({
                        let k = match chain { Some(Atk::L1) => Atk::L2, Some(Atk::L2) => Atk::L3, _ => Atk::L1 };
                        k.data().stamina
                    }) => {
                        let k = match chain { Some(Atk::L1) => Atk::L2, Some(Atk::L2) => Atk::L3, _ => Atk::L1 };
                        f.st = St::Atk { k, t: 0, hit: false };
                        Some(act::LIGHT)
                    }
                    Btn::Heavy if (f.free() || chain.is_some()) && f.spend(Atk::H.data().stamina) => {
                        let k = if chain.is_some() { Atk::HF } else if inp.delayed { Atk::HD } else { Atk::H };
                        f.st = St::Atk { k, t: 0, hit: false };
                        Some(act::HEAVY)
                    }
                    Btn::Dodge if f.free() && f.dodge_cd == 0 && f.spend(COST_DODGE) => {
                        let dir = if len(inp.mv) > 0.2 { norm(inp.mv) } else { [-toward[0], -toward[1]] };
                        f.st = St::Dodge { t: 0, dir };
                        Some(255) // labelled below (needs &self)
                    }
                    Btn::Parry if f.free() && f.spend(COST_PARRY) => {
                        f.st = St::Parry { t: 0 };
                        Some(act::PARRY)
                    }
                    _ => None,
                };
                if res.is_some() { f.buf = None; }
                res
            } else {
                None
            }
        };
        let label = match started {
            Some(255) => {
                let dir = if let St::Dodge { dir, .. } = self.f[i].st { dir } else { [0.0, 0.0] };
                Some(self.dodge_label(i, dir))
            }
            Some(l) => Some(l),
            None if self.f[i].free() && decision_tick && self.f[i].alive() => Some(self.move_label(i, inp.mv)),
            None => None,
        };
        if let Some(l) = label {
            if matches!(l, act::LIGHT | act::HEAVY) {
                self.events.push(Event::Swing { by: i, heavy: l == act::HEAVY });
            }
        }
        self.labels[i] = label;
        let f = &mut self.f[i];
        let target_facing = toward[0].atan2(toward[1]);
        if f.free() {
            let mv = if len(inp.mv) > 1.0 { norm(inp.mv) } else { inp.mv };
            f.pos[0] += mv[0] * f.speed;
            f.pos[1] += mv[1] * f.speed;
            f.st = if len(mv) > 0.1 { St::Move } else { St::Idle };
            f.facing = turn_toward(f.facing, target_facing, 0.35);
        } else if let St::Atk { k, t, .. } = f.st {
            if t < k.data().startup {
                f.facing = turn_toward(f.facing, target_facing, if k == Atk::HD { 0.12 } else { 0.18 });
            }
        }
    }

    fn advance(&mut self, i: usize) {
        let f = &mut self.f[i];
        f.pos[0] += f.knock[0];
        f.pos[1] += f.knock[1];
        f.knock = [f.knock[0] * 0.8, f.knock[1] * 0.8];
        if f.dodge_cd > 0 { f.dodge_cd -= 1; }
        if f.stamina_wait > 0 {
            f.stamina_wait -= 1;
        } else if !matches!(f.st, St::Atk { .. } | St::Dodge { .. }) {
            f.stamina = (f.stamina + STAMINA_REGEN).min(MAX_STAMINA);
        }
        if f.max_poise > 0.0 { f.poise = (f.poise + 0.12).min(f.max_poise); }
        f.st = match f.st {
            St::Atk { k, t, hit } => {
                let d = k.data();
                if t >= d.startup && t < d.startup + d.active {
                    let fw = f.fwd();
                    f.pos[0] += fw[0] * d.lunge * 2.0;
                    f.pos[1] += fw[1] * d.lunge * 2.0;
                }
                if t + 1 >= d.startup + d.active + d.recovery { St::Idle } else { St::Atk { k, t: t + 1, hit } }
            }
            St::Dodge { t, dir } => {
                let sp = 0.3 * (1.0 - t as f32 / DODGE_LEN as f32).max(0.2);
                f.pos[0] += dir[0] * sp;
                f.pos[1] += dir[1] * sp;
                if t + 1 >= DODGE_LEN { f.dodge_cd = 8; St::Idle } else { St::Dodge { t: t + 1, dir } }
            }
            St::Parry { t } => if t + 1 >= PARRY_LEN { St::Idle } else { St::Parry { t: t + 1 } },
            St::Stun { t, dur } => if t + 1 >= dur { St::Idle } else { St::Stun { t: t + 1, dur } },
            St::Stagger { t } => if t + 1 >= STAGGER_LEN { St::Idle } else { St::Stagger { t: t + 1 } },
            s => s,
        };
    }

    fn resolve_hits(&mut self) {
        for a in 0..2 {
            let d = 1 - a;
            let St::Atk { k, t, hit } = self.f[a].st else { continue };
            let ad = k.data();
            if hit || t < ad.startup || t >= ad.startup + ad.active || !self.f[d].alive() {
                continue;
            }
            let to = sub(self.f[d].pos, self.f[a].pos);
            let reach = ad.range * self.f[a].size + 0.35 * self.f[d].size;
            if len(to) > reach || dot(norm(to), self.f[a].fwd()) < ad.arc_cos {
                if t + 1 == ad.startup + ad.active { self.events.push(Event::Whiff { by: a }); }
                continue;
            }
            let pos = [(self.f[a].pos[0] + self.f[d].pos[0]) * 0.5, (self.f[a].pos[1] + self.f[d].pos[1]) * 0.5];
            if self.f[d].invulnerable() {
                if t == ad.startup { self.events.push(Event::Dodged { by: d, pos }); }
                continue;
            }
            if let St::Parry { t: pt } = self.f[d].st {
                let facing_attacker = dot(self.f[d].fwd(), norm(sub(self.f[a].pos, self.f[d].pos))) > 0.2;
                if pt < PARRY_WINDOW && facing_attacker {
                    self.f[a].st = St::Stagger { t: 0 };
                    self.f[d].st = St::Idle;
                    self.hitstop = 9;
                    self.events.push(Event::Parry { by: d, pos });
                    continue;
                }
            }
            if let St::Atk { k, t, .. } = self.f[a].st { self.f[a].st = St::Atk { k, t, hit: true }; }
            let dmg = ad.dmg * self.f[a].dmg_mul;
            let kb = norm(to);
            let heavy = !k.is_light() || k == Atk::L3;
            let fd = &mut self.f[d];
            fd.hp -= dmg;
            let armored = fd.max_poise > 0.0 && matches!(fd.st, St::Atk { .. }) && fd.poise > dmg;
            if armored {
                // Hyper-armor: takes the damage, keeps swinging.
                fd.poise -= dmg;
                self.hitstop = ad.hitstop / 2;
            } else {
                let push = if heavy { 0.22 } else { 0.1 };
                fd.knock = [kb[0] * push, kb[1] * push];
                fd.st = St::Stun { t: 0, dur: ad.stun };
                fd.buf = None;
                fd.poise = fd.max_poise;
                self.hitstop = ad.hitstop;
            }
            self.events.push(Event::Hit { target: d, dmg, heavy, pos });
            if fd.hp <= 0.0 {
                fd.hp = 0.0;
                fd.st = St::Dead;
                self.winner = Some(a);
                self.hitstop = 22;
                self.events.push(Event::Ko { target: d });
            }
        }
    }

    fn separate(&mut self) {
        let min = 0.55 * (self.f[0].size + self.f[1].size);
        let dv = sub(self.f[1].pos, self.f[0].pos);
        let dl = len(dv);
        if dl < min {
            let n = norm(dv);
            let push = (min - dl) * 0.5;
            self.f[0].pos = [self.f[0].pos[0] - n[0] * push, self.f[0].pos[1] - n[1] * push];
            self.f[1].pos = [self.f[1].pos[0] + n[0] * push, self.f[1].pos[1] + n[1] * push];
        }
        for f in &mut self.f {
            let r = len(f.pos);
            let lim = ARENA_R - 0.5 * f.size;
            if r > lim {
                f.pos = [f.pos[0] / r * lim, f.pos[1] / r * lim];
            }
        }
    }
}
