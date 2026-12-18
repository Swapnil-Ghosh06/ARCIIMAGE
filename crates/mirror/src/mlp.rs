use crate::bytes::{put_f32s, put_u32, Reader};
use crate::{Dataset, Policy, Rng};

/// One-hidden-layer MLP policy (ReLU, softmax), trained with Adam on weighted cross-entropy.
/// Small on purpose: a few thousand parameters train in well under a second in WASM.
#[derive(Clone, Debug)]
pub struct Mlp {
    pub inp: usize,
    pub hid: usize,
    pub out: usize,
    /// Flattened: w1 (hid*inp), b1 (hid), w2 (out*hid), b2 (out).
    pub p: Vec<f32>,
}

#[derive(Clone, Debug)]
pub struct TrainCfg {
    pub epochs: usize,
    pub lr: f32,
    pub batch: usize,
    pub l2: f32,
    pub seed: u64,
}

impl Default for TrainCfg {
    fn default() -> Self {
        TrainCfg { epochs: 8, lr: 3e-3, batch: 64, l2: 1e-5, seed: 7 }
    }
}

impl Mlp {
    pub fn new(inp: usize, hid: usize, out: usize, seed: u64) -> Self {
        let mut rng = Rng::new(seed);
        let n = hid * inp + hid + out * hid + out;
        let mut p = vec![0.0; n];
        let s1 = (2.0 / inp as f32).sqrt();
        let s2 = (2.0 / hid as f32).sqrt();
        for v in &mut p[..hid * inp] {
            *v = rng.normal() * s1;
        }
        let o2 = hid * inp + hid;
        for v in &mut p[o2..o2 + out * hid] {
            *v = rng.normal() * s2 * 0.5;
        }
        Mlp { inp, hid, out, p }
    }
    fn offs(&self) -> (usize, usize, usize) {
        let b1 = self.hid * self.inp;
        let w2 = b1 + self.hid;
        (b1, w2, w2 + self.out * self.hid)
    }
    pub fn param_count(&self) -> usize {
        self.p.len()
    }

    fn forward(&self, x: &[f32], h: &mut [f32], z: &mut [f32]) {
        let (ob1, ow2, ob2) = self.offs();
        for j in 0..self.hid {
            let w = &self.p[j * self.inp..(j + 1) * self.inp];
            let mut s = self.p[ob1 + j];
            for k in 0..self.inp {
                s += w[k] * x[k];
            }
            h[j] = s.max(0.0);
        }
        for o in 0..self.out {
            let w = &self.p[ow2 + o * self.hid..ow2 + (o + 1) * self.hid];
            let mut s = self.p[ob2 + o];
            for j in 0..self.hid {
                s += w[j] * h[j];
            }
            z[o] = s;
        }
    }

    /// Train in place; returns the mean weighted loss of the last epoch.
    pub fn train(&mut self, d: &Dataset, cfg: &TrainCfg) -> f32 {
        assert_eq!(d.dim, self.inp, "feature dim mismatch");
        if d.is_empty() {
            return 0.0;
        }
        let (ob1, ow2, ob2) = self.offs();
        let np = self.p.len();
        let (mut m, mut v, mut g) = (vec![0.0f32; np], vec![0.0f32; np], vec![0.0f32; np]);
        let (b1, b2, eps) = (0.9f32, 0.999f32, 1e-8f32);
        let mut t = 0i32;
        let mut rng = Rng::new(cfg.seed);
        let mut idx: Vec<usize> = (0..d.len()).collect();
        let (mut h, mut z, mut dz, mut dh) =
            (vec![0.0; self.hid], vec![0.0; self.out], vec![0.0; self.out], vec![0.0; self.hid]);
        let mut last = 0.0;
        for _ in 0..cfg.epochs {
            rng.shuffle(&mut idx);
            let (mut loss_sum, mut w_sum) = (0.0f32, 0.0f32);
            for chunk in idx.chunks(cfg.batch.max(1)) {
                g.iter_mut().for_each(|x| *x = 0.0);
                let mut bw = 0.0f32;
                for &i in chunk {
                    let x = d.row(i);
                    let w = d.w[i];
                    let y = d.y[i] as usize;
                    self.forward(x, &mut h, &mut z);
                    let mx = z.iter().cloned().fold(f32::MIN, f32::max);
                    let mut se = 0.0;
                    for o in 0..self.out {
                        dz[o] = (z[o] - mx).exp();
                        se += dz[o];
                    }
                    for o in 0..self.out {
                        dz[o] /= se;
                    }
                    loss_sum += -w * dz[y].max(1e-9).ln();
                    w_sum += w;
                    bw += w;
                    dz[y] -= 1.0;
                    for o in 0..self.out {
                        dz[o] *= w;
                    }
                    dh.iter_mut().for_each(|x| *x = 0.0);
                    for o in 0..self.out {
                        let base = ow2 + o * self.hid;
                        for j in 0..self.hid {
                            g[base + j] += dz[o] * h[j];
                            dh[j] += dz[o] * self.p[base + j];
                        }
                        g[ob2 + o] += dz[o];
                    }
                    for j in 0..self.hid {
                        if h[j] <= 0.0 {
                            continue;
                        }
                        let base = j * self.inp;
                        for k in 0..self.inp {
                            g[base + k] += dh[j] * x[k];
                        }
                        g[ob1 + j] += dh[j];
                    }
                }
                if bw <= 0.0 {
                    continue;
                }
                t += 1;
                let (c1, c2) = (1.0 - b1.powi(t), 1.0 - b2.powi(t));
                for k in 0..np {
                    let gk = g[k] / bw + cfg.l2 * self.p[k];
                    m[k] = b1 * m[k] + (1.0 - b1) * gk;
                    v[k] = b2 * v[k] + (1.0 - b2) * gk * gk;
                    self.p[k] -= cfg.lr * (m[k] / c1) / ((v[k] / c2).sqrt() + eps);
                }
            }
            last = if w_sum > 0.0 { loss_sum / w_sum } else { 0.0 };
        }
        last
    }

    pub fn to_bytes(&self) -> Vec<u8> {
        let mut out = b"MLP1".to_vec();
        put_u32(&mut out, self.inp as u32);
        put_u32(&mut out, self.hid as u32);
        put_u32(&mut out, self.out as u32);
        put_f32s(&mut out, &self.p);
        out
    }
    pub fn from_bytes(b: &[u8]) -> Option<Mlp> {
        let mut r = Reader::new(b);
        if r.take(4)? != b"MLP1" {
            return None;
        }
        let (inp, hid, out) = (r.u32()? as usize, r.u32()? as usize, r.u32()? as usize);
        let p = r.f32s()?;
        (p.len() == hid * inp + hid + out * hid + out).then_some(Mlp { inp, hid, out, p })
    }
}

impl Policy for Mlp {
    fn probs(&self, x: &[f32], _ctx: u32) -> Vec<f32> {
        let mut h = vec![0.0; self.hid];
        let mut z = vec![0.0; self.out];
        self.forward(x, &mut h, &mut z);
        let mx = z.iter().cloned().fold(f32::MIN, f32::max);
        let mut s = 0.0;
        for v in z.iter_mut() {
            *v = (*v - mx).exp();
            s += *v;
        }
        z.iter_mut().for_each(|v| *v /= s);
        z
    }
}
