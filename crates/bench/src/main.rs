//! Benchmarks for the `mirror` library on ARCIIMAGE. Usage: cargo run -p arcii-bench --release [out.md]
//! Synthetic players are scripted bots with randomized styles, a stand-in until the human dataset grows.
use arcii_sim::echo::{EchoBrain, N_COUNTERS};
use arcii_sim::features::DIM;
use arcii_sim::session::*;
use arcii_sim::world::{N_ACTIONS, World};
use arcii_sim::{Bot, Mode, Session, Style};
use mirror::metrics::{histogram, js_divergence, top_k_accuracy};
use mirror::{Bandit, Dataset, Habits, NGram, Policy, Rng};
use std::fmt::Write;
use std::time::Instant;

const PLAYERS: usize = 12;
const FIGHTS: usize = 8;
const TEST: usize = 2;

fn mean(v: &[f32]) -> f32 {
    v.iter().sum::<f32>() / v.len().max(1) as f32
}

fn echo_actions(policy: &mirror::Mlp, seed: u64) -> Vec<u8> {
    let mut out = vec![];
    let h = Habits::new(N_ACTIONS, 0.9);
    for k in 0..3 {
        let mut e = EchoBrain::new(policy.clone(), Bandit::new(N_COUNTERS), 1, seed + k);
        e.counter_rate = 0.0;
        let mut g = Bot::new(Style::warden(), seed + 100 + k);
        let mut w: World = guardian_world();
        let mut rec = Recorder::new(0);
        while w.winner.is_none() && w.tick < MAX_TICKS {
            rec.before(&w);
            let (a, _) = e.input(&w, 0, &h);
            let b = g.input(&w, 1);
            w.step([a, b]);
            rec.after(&w);
        }
        out.extend(rec.data.y);
    }
    out
}

fn main() {
    let out_path = std::env::args().nth(1);
    let mut md = String::new();
    let t0 = Instant::now();
    let prior_data = prior_dataset(0xA5);
    let prior = train_prior(&prior_data, 11);
    let prior_ms = t0.elapsed().as_secs_f32() * 1000.0;

    let mut rng = Rng::new(2026);
    let players: Vec<(Style, Vec<Dataset>)> = (0..PLAYERS).map(|p| {
        let style = Style::random(&mut rng);
        let fights = (0..FIGHTS).map(|f| {
            let mut a = Bot::new(style.clone(), (p * 100 + f) as u64 + 5000);
            let mut b = Bot::new(Style::warden(), (p * 100 + f) as u64 + 9000);
            simulate_fight(&mut a, &mut b, guardian_world()).0
        }).collect();
        (style, fights)
    }).collect();

    // Per-player: train on earlier fights, test on later ones.
    let (mut acc_prior, mut acc_base, mut acc_mlp, mut top3_mlp, mut top3_base) = (vec![], vec![], vec![], vec![], vec![]);
    let (mut js_echo, mut js_prior) = (vec![], vec![]);
    let mut train_ms = vec![];
    for (i, (_, fights)) in players.iter().enumerate() {
        let (train, test) = fights.split_at(FIGHTS - TEST);
        let mut td = Dataset::new(DIM);
        for f in test { td.extend(f, 1.0); }
        let t = Instant::now();
        let m = train_echo_policy(&prior, &prior_data, train, i as u64);
        train_ms.push(t.elapsed().as_secs_f32() * 1000.0);
        let mut base = NGram::new(N_ACTIONS);
        base.fit(&prior_data);
        for f in train { base.fit(f); }
        acc_prior.push(top_k_accuracy(&prior, &td, 1));
        acc_base.push(top_k_accuracy(&base, &td, 1));
        acc_mlp.push(top_k_accuracy(&m, &td, 1));
        top3_mlp.push(top_k_accuracy(&m, &td, 3));
        top3_base.push(top_k_accuracy(&base, &td, 3));
        let ph = histogram(&td.y, N_ACTIONS);
        js_echo.push(js_divergence(&ph, &histogram(&echo_actions(&m, 77 + i as u64), N_ACTIONS)));
        js_prior.push(js_divergence(&ph, &histogram(&echo_actions(&prior, 77 + i as u64), N_ACTIONS)));
    }

    // Cross-player: train on other players only, test on a held-out player.
    let mut acc_cross = vec![];
    for held in 0..4 {
        let others: Vec<Dataset> = players.iter().enumerate().filter(|(j, _)| *j != held).flat_map(|(_, p)| p.1.iter().take(FIGHTS - TEST).cloned()).collect();
        let m = train_echo_policy(&prior, &prior_data, &others, 99);
        let mut td = Dataset::new(DIM);
        for f in &players[held].1[FIGHTS - TEST..] { td.extend(f, 1.0); }
        acc_cross.push(top_k_accuracy(&m, &td, 1));
    }

    // Single-fight training time (the in-game case) and inference latency.
    let one = &players[0].1[..1];
    let t = Instant::now();
    let m1 = train_echo_policy(&prior, &prior_data, one, 1);
    let one_ms = t.elapsed().as_secs_f32() * 1000.0;
    let x = prior_data.row(0).to_vec();
    let t = Instant::now();
    let mut sink = 0.0;
    for _ in 0..20000 { sink += m1.probs(&x, 0)[0]; }
    let infer_us = t.elapsed().as_secs_f32() * 1e6 / 20000.0;
    let t = Instant::now();
    let mut ticks = 0u64;
    for k in 0..20 {
        let mut a = Bot::new(Style::presets()[k % 5].clone(), k as u64);
        let mut b = Bot::new(Style::warden(), k as u64 + 1);
        let mut w = guardian_world();
        while w.winner.is_none() && w.tick < MAX_TICKS { let (ia, ib) = (a.input(&w, 0), b.input(&w, 1)); w.step([ia, ib]); ticks += 1; }
    }
    let tps = ticks as f32 / t.elapsed().as_secs_f32();

    // Counters vs. habit-heavy styles: does the Echo get better at fighting them across generations?
    let mut counter_rows = String::new();
    for style in Style::presets() {
        let mut s = Session::new(7);
        let mut bot = Bot::new(style.clone(), 31);
        s.start_fight(Mode::Guardian);
        while !s.step(bot.input(&s.world, 0)) {}
        s.train_echo();
        let mut dmg = vec![];
        let mut fired = 0;
        let mut landed = 0;
        for _ in 0..6 {
            s.start_fight(Mode::Echo);
            while !s.step(bot.input(&s.world, 0)) {}
            dmg.push(100.0 - s.world.f[0].hp);
            let e = s.echo.as_ref().unwrap();
            fired += e.fired.iter().sum::<u32>();
            landed += e.landed.iter().sum::<u32>();
            s.train_echo();
        }
        let _ = writeln!(counter_rows, "| {} | {:.0} | {:.0} | {} | {} |", style.name, mean(&dmg[..2]), mean(&dmg[4..]), fired, landed);
    }

    let pc = |v: f32| v * 100.0;
    let _ = writeln!(md, "# ARCIIMAGE / `mirror` benchmarks\n");
    let _ = writeln!(md, "Generated by `cargo run -p arcii-bench --release`. Deterministic (fixed seeds). Native release build on the dev machine.\n");
    let _ = writeln!(md, "> Data: {PLAYERS} **synthetic** players (scripted bots with randomized styles), {FIGHTS} fights each vs. the Warden. The last {TEST} fights per player are held out. Human recordings (owner + friends) will replace these numbers as the dataset in `data/` grows.\n");
    let _ = writeln!(md, "## Next-action prediction (held-out fights of the same player)\n");
    let _ = writeln!(md, "| Model | Top-1 | Top-3 |\n|---|---|---|");
    let _ = writeln!(md, "| Generic prior (no personalization) | {:.1}% | — |", pc(mean(&acc_prior)));
    let _ = writeln!(md, "| Count baseline (context n-gram) | {:.1}% | {:.1}% |", pc(mean(&acc_base)), pc(mean(&top3_base)));
    let _ = writeln!(md, "| **Echo MLP (prior + fine-tune)** | **{:.1}%** | **{:.1}%** |", pc(mean(&acc_mlp)), pc(mean(&top3_mlp)));
    let _ = writeln!(md, "| Echo MLP trained on *other* players only | {:.1}% | — |\n", pc(mean(&acc_cross)));
    let _ = writeln!(md, "Chance with {N_ACTIONS} actions is {:.1}%.\n", 100.0 / N_ACTIONS as f32);
    let _ = writeln!(md, "## Style similarity (Jensen–Shannon divergence of action distributions, lower = closer)\n");
    let _ = writeln!(md, "| Echo | JS divergence vs. the player |\n|---|---|\n| Generic prior | {:.3} |\n| **Personalized Echo** | **{:.3}** |\n", mean(&js_prior), mean(&js_echo));
    let _ = writeln!(md, "## Cost\n");
    let _ = writeln!(md, "| Metric | Value |\n|---|---|");
    let _ = writeln!(md, "| Model parameters | {} ({:.1} KB as f32) |", prior.param_count(), prior.to_bytes().len() as f32 / 1024.0);
    let _ = writeln!(md, "| Prior generation + training (once per session) | {prior_ms:.0} ms |");
    let _ = writeln!(md, "| Echo training after 1 fight | {one_ms:.0} ms |");
    let _ = writeln!(md, "| Echo training on {} fights (mean) | {:.0} ms |", FIGHTS - TEST, mean(&train_ms));
    let _ = writeln!(md, "| Inference per decision | {infer_us:.1} µs |");
    let _ = writeln!(md, "| Headless simulation | {:.0} ticks/s ({:.0}× real time) |\n", tps, tps / 60.0);
    let _ = writeln!(md, "## Counters vs. scripted styles\n");
    let _ = writeln!(md, "The Echo retrains after every fight. Damage it deals to the bot (bot HP 100):\n");
    let _ = writeln!(md, "| Style | Damage dealt, Echo gen 1–2 | Damage dealt, gen 5–6 | Counters fired | Counters landed |\n|---|---|---|---|---|");
    md.push_str(&counter_rows);
    let _ = writeln!(md, "\n<sub>checksum {sink:.3}</sub>");
    print!("{md}");
    if let Some(p) = out_path { std::fs::write(p, &md).expect("write benchmarks"); }
}
