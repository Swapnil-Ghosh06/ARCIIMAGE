use crate::bytes::{put_f32s, put_u32, Reader};

/// Decision points: feature rows `x`, chosen action `y`, a coarse context id `ctx`
/// (for the count-based baseline) and a per-sample weight `w` (recency weighting).
#[derive(Clone, Debug, Default)]
pub struct Dataset {
    pub dim: usize,
    pub x: Vec<f32>,
    pub y: Vec<u8>,
    pub ctx: Vec<u32>,
    pub w: Vec<f32>,
}

impl Dataset {
    pub fn new(dim: usize) -> Self {
        Dataset { dim, ..Default::default() }
    }
    pub fn len(&self) -> usize {
        self.y.len()
    }
    pub fn is_empty(&self) -> bool {
        self.y.is_empty()
    }
    pub fn push(&mut self, x: &[f32], y: u8, ctx: u32, w: f32) {
        assert_eq!(x.len(), self.dim, "feature dim mismatch");
        self.x.extend_from_slice(x);
        self.y.push(y);
        self.ctx.push(ctx);
        self.w.push(w);
    }
    pub fn row(&self, i: usize) -> &[f32] {
        &self.x[i * self.dim..(i + 1) * self.dim]
    }
    /// Append another dataset, scaling its weights.
    pub fn extend(&mut self, o: &Dataset, scale: f32) {
        assert_eq!(o.dim, self.dim, "feature dim mismatch");
        self.x.extend_from_slice(&o.x);
        self.y.extend_from_slice(&o.y);
        self.ctx.extend_from_slice(&o.ctx);
        self.w.extend(o.w.iter().map(|w| w * scale));
    }

    pub fn write(&self, out: &mut Vec<u8>) {
        put_u32(out, self.dim as u32);
        put_u32(out, self.len() as u32);
        put_f32s(out, &self.x);
        out.extend_from_slice(&self.y);
        for c in &self.ctx {
            put_u32(out, *c);
        }
        put_f32s(out, &self.w);
    }
    pub fn read(r: &mut Reader) -> Option<Dataset> {
        let dim = r.u32()? as usize;
        let n = r.u32()? as usize;
        let x = r.f32s()?;
        if x.len() != n.checked_mul(dim)? {
            return None;
        }
        let y = r.take(n)?.to_vec();
        let ctx = (0..n).map(|_| r.u32()).collect::<Option<Vec<_>>>()?;
        let w = r.f32s()?;
        if w.len() != n {
            return None;
        }
        Some(Dataset { dim, x, y, ctx, w })
    }
}
