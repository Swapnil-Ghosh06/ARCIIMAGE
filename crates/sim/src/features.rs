use crate::world::*;

pub const DIM: usize = 62;

fn st_idx(f: &Fighter) -> usize {
    match f.st {
        St::Idle => 0,
        St::Move => 1,
        St::Atk { .. } => 2,
        St::Dodge { .. } => 3,
        St::Parry { .. } => 4,
        _ => 5,
    }
}

pub fn dist_bin(d: f32) -> usize {
    if d < 2.6 { 0 } else if d < 5.0 { 1 } else { 2 }
}

/// Feature vector from fighter `me`'s point of view.
pub fn features(w: &World, me: usize) -> [f32; DIM] {
    let (s, o) = (&w.f[me], &w.f[1 - me]);
    let mut x = [0.0f32; DIM];
    let d = w.dist();
    let t = w.toward(me);
    x[0] = (d / (2.0 * ARENA_R)).min(1.0);
    x[1 + dist_bin(d)] = 1.0;
    let fw = s.fwd();
    x[4] = dot(fw, t);
    x[5] = dot(right_of(fw), t);
    x[6] = dot(o.fwd(), [-t[0], -t[1]]);
    x[7 + st_idx(s)] = 1.0; // 7..13
    x[13 + st_idx(o)] = 1.0; // 13..19
    if let St::Atk { k, .. } = s.st { x[19 + k.code() as usize - 1] = 1.0; } // 19..25
    if let St::Atk { k, .. } = o.st { x[25 + k.code() as usize - 1] = 1.0; } // 25..31
    if let Some((_, ph, _)) = o.atk_phase() { x[31 + ph as usize] = 1.0; } // 31..34
    x[34] = s.hp / s.max_hp;
    x[35] = o.hp / o.max_hp;
    x[36 + s.last_act as usize] = 1.0; // 36..47
    x[47 + o.last_act as usize] = 1.0; // 47..58
    x[58] = (len(s.pos) / ARENA_R).min(1.0);
    x[59] = if s.dodge_cd > 0 { 1.0 } else { 0.0 };
    x[60] = s.stamina / MAX_STAMINA;
    x[61] = o.stamina / MAX_STAMINA;
    x
}

/// Coarse context for the count-based baseline (< 132 distinct values).
pub fn ctx(w: &World, me: usize) -> u32 {
    let o = &w.f[1 - me];
    let oc = match o.st {
        St::Idle | St::Move => 0,
        St::Atk { .. } if o.atk_phase().map(|p| p.1 < 2).unwrap_or(false) => 1,
        St::Atk { .. } | St::Stun { .. } | St::Stagger { .. } | St::Dead => 2,
        _ => 3,
    };
    (w.f[me].last_act as u32 * 3 + dist_bin(w.dist()) as u32) * 4 + oc
}
