use crate::{Dataset, Policy};

/// Fraction of decisions where the true action is in the policy's top-k.
pub fn top_k_accuracy<P: Policy + ?Sized>(p: &P, d: &Dataset, k: usize) -> f32 {
    if d.is_empty() {
        return 0.0;
    }
    let mut hit = 0usize;
    for i in 0..d.len() {
        let pr = p.probs(d.row(i), d.ctx[i]);
        let y = d.y[i] as usize;
        let better = pr.iter().filter(|&&q| q > pr[y]).count();
        if better < k {
            hit += 1;
        }
    }
    hit as f32 / d.len() as f32
}

/// Mean negative log-likelihood of the true actions.
pub fn log_loss<P: Policy + ?Sized>(p: &P, d: &Dataset) -> f32 {
    if d.is_empty() {
        return 0.0;
    }
    (0..d.len()).map(|i| -p.probs(d.row(i), d.ctx[i])[d.y[i] as usize].max(1e-9).ln()).sum::<f32>() / d.len() as f32
}

pub fn histogram(actions: &[u8], n: usize) -> Vec<f32> {
    let mut h = vec![0.0; n];
    for &a in actions {
        h[a as usize] += 1.0;
    }
    let s: f32 = h.iter().sum::<f32>().max(1.0);
    h.iter_mut().for_each(|v| *v /= s);
    h
}

/// Jensen–Shannon divergence in bits (0 = identical, 1 = disjoint).
pub fn js_divergence(p: &[f32], q: &[f32]) -> f32 {
    let kl = |a: &[f32], b: &[f32]| -> f32 {
        a.iter().zip(b).filter(|(x, _)| **x > 0.0).map(|(x, y)| x * (x / y.max(1e-12)).log2()).sum()
    };
    let m: Vec<f32> = p.iter().zip(q).map(|(a, b)| 0.5 * (a + b)).collect();
    0.5 * kl(p, &m) + 0.5 * kl(q, &m)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::*;

    #[test]
    fn mlp_beats_baseline_on_feature_driven_labels() {
        // label = argmax of the first 4 features: needs features, not just ctx.
        let mut rng = Rng::new(1);
        let mut d = Dataset::new(6);
        for _ in 0..3000 {
            let x: Vec<f32> = (0..6).map(|_| rng.f32()).collect();
            let y = (0..4).max_by(|&a, &b| x[a].partial_cmp(&x[b]).unwrap()).unwrap();
            d.push(&x, y as u8, 0, 1.0);
        }
        let mut m = Mlp::new(6, 32, 4, 3);
        m.train(&d, &TrainCfg { epochs: 30, ..Default::default() });
        let mut b = NGram::new(4);
        b.fit(&d);
        let (am, ab) = (top_k_accuracy(&m, &d, 1), top_k_accuracy(&b, &d, 1));
        assert!(am > 0.8 && am > ab + 0.3, "mlp {am} baseline {ab}");
        let m2 = Mlp::from_bytes(&m.to_bytes()).unwrap();
        assert_eq!(m2.probs(d.row(0), 0), m.probs(d.row(0), 0));
    }

    #[test]
    fn habits_follow_style_change_and_bandit_finds_best_arm() {
        let mut h = Habits::new(3, 0.9);
        for _ in 0..30 { h.observe(1, 0); }
        assert_eq!(h.top(1).unwrap().0, 0);
        for _ in 0..30 { h.observe(1, 2); }
        assert_eq!(h.top(1).unwrap().0, 2);

        let mut b = Bandit::new(3);
        let mut rng = Rng::new(5);
        for _ in 0..300 {
            let a = b.select(&[0, 1, 2], &mut rng).unwrap();
            let r = if a == 1 { 0.8 } else { -0.2 };
            b.update(a, r);
        }
        assert!(b.pulls(1) > b.pulls(0) && b.pulls(1) > b.pulls(2));
        assert!((js_divergence(&[0.5, 0.5], &[0.5, 0.5])).abs() < 1e-6);
    }

    #[test]
    fn dataset_roundtrip_and_bad_input() {
        let mut d = Dataset::new(2);
        d.push(&[1.0, 2.0], 1, 9, 0.5);
        let mut out = vec![];
        d.write(&mut out);
        let r = Dataset::read(&mut crate::bytes::Reader::new(&out)).unwrap();
        assert_eq!((r.y.clone(), r.ctx.clone(), r.x.clone()), (vec![1], vec![9], vec![1.0, 2.0]));
        assert!(Dataset::read(&mut crate::bytes::Reader::new(&out[..5])).is_none());
    }
}
