use std::collections::HashMap;

/// Recency-weighted conditional habits: "after situation `key`, the player did action `a`".
/// Older observations of the same key decay, so a player who changes style is followed — with
/// a lag, which is the window the player gets to outsmart the model.
#[derive(Clone, Debug)]
pub struct Habits {
    pub n_actions: usize,
    pub decay: f32,
    table: HashMap<u32, Vec<f32>>,
}

impl Habits {
    pub fn new(n_actions: usize, decay: f32) -> Self {
        Habits { n_actions, decay, table: HashMap::new() }
    }
    pub fn observe(&mut self, key: u32, action: usize) {
        let row = self.table.entry(key).or_insert_with(|| vec![0.0; self.n_actions]);
        row.iter_mut().for_each(|c| *c *= self.decay);
        row[action] += 1.0;
    }
    /// (normalized distribution, effective sample count)
    pub fn dist(&self, key: u32) -> Option<(Vec<f32>, f32)> {
        let row = self.table.get(&key)?;
        let n: f32 = row.iter().sum();
        (n > 0.0).then(|| (row.iter().map(|c| c / n).collect(), n))
    }
    /// Probability of `action` after `key`, with its evidence count.
    pub fn p(&self, key: u32, action: usize) -> (f32, f32) {
        self.dist(key).map(|(d, n)| (d[action], n)).unwrap_or((0.0, 0.0))
    }
    pub fn top(&self, key: u32) -> Option<(usize, f32, f32)> {
        let (d, n) = self.dist(key)?;
        let (a, p) = d.iter().cloned().enumerate().fold((0, -1.0), |b, (i, p)| if p > b.1 { (i, p) } else { b });
        Some((a, p, n))
    }
}

impl Habits {
    pub fn write(&self, out: &mut Vec<u8>) {
        use crate::bytes::*;
        put_u32(out, self.n_actions as u32);
        put_u32(out, self.decay.to_bits());
        let mut keys: Vec<_> = self.table.keys().cloned().collect();
        keys.sort();
        put_u32(out, keys.len() as u32);
        for k in keys {
            put_u32(out, k);
            put_f32s(out, &self.table[&k]);
        }
    }
    pub fn read(r: &mut crate::bytes::Reader) -> Option<Habits> {
        let n_actions = r.u32()? as usize;
        let decay = f32::from_bits(r.u32()?);
        let n = r.u32()?;
        let mut h = Habits::new(n_actions, decay);
        for _ in 0..n {
            let k = r.u32()?;
            let row = r.f32s()?;
            if row.len() != n_actions { return None; }
            h.table.insert(k, row);
        }
        Some(h)
    }
}
