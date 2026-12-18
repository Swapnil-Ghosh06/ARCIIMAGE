# ARCIIMAGE — Launch Kit

## 30-Second Demo Video / GIF Shot List

| Time | Shot | On-Screen Note |
| --- | --- | --- |
| 0:00–0:06 | **Guardian fight** — Player fights the Warden, showing a clear 3-hit combo and a dodge. | *"First you fight the Warden."* |
| 0:06–0:11 | **Echo born** — Fight ends; quick flash/shatter transition as the Echo spawns in your stance. | *"Then it trains an Echo on you—in Rust/WASM."* |
| 0:11–0:18 | **Echo parries your 3rd hit** — Player swings their usual combo; Echo reads and parries the 3rd strike and punishes. | *"It learns your habits and counters them."* |
| 0:18–0:23 | **Reflection screen** — Show detected habits, counters fired, and the Rank (`Predictable`). | *"It tells you what it learned."* |
| 0:23–0:30 | **You adapt and win** — Player mixes up timing/feints, lands the final hit, cracks the mirror, and ranks up (`Adaptive` / `Unreadable`). | *"Break your own habits to win."* |

---

## Resume Bullet Points (ML/AI Focus)

- Built **ARCIIMAGE**, a browser-based sword-action game with on-device imitation learning in **Rust/WASM**, training a 3,467-parameter (13.6 KB `f32`) MLP via behavior cloning in **18–22 ms** with **0.9 µs** inference per decision and zero server-side data collection.
- Benchmarked the hybrid **`mirror`** AI pipeline (MLP behavior cloning + recency-weighted habit modeling + discounted UCB counter-bandit) against baselines across 12 synthetic players, achieving **51.0% top-1 / 83.7% top-3** next-action accuracy vs. **37.8% / 69.6%** for a context n-gram baseline and **9.1%** chance, plus lower JS style divergence (**0.057** vs. **0.063** prior).
- Designed and open-sourced **`mirror`**, a standalone Rust player-modeling library that records 11-action combat trajectories, learns personalized policies, selects targeted counters, and produces plain-language post-fight explanations (MIT OR Apache-2.0).

---

## LinkedIn Post

I built a browser sword-action game where you fight a learned copy of yourself—and it runs 100% on your own machine.

After you fight the scripted boss (the Warden), **ARCIIMAGE** trains a small neural network in **Rust/WASM** on your actual moves and spawns an **Echo** that imitates your style and counters your habits (parrying your 3rd combo hit, punishing heavies, delaying strikes past your dodge).

After every round, a **Reflection** screen explains what it caught and ranks you: *Predictable*, *Adaptive*, or *Unreadable*.

Under the hood is `mirror`, a tiny Rust player-modeling pipeline:
- **Record** → state/action frames across 11 combat actions
- **Imitate** → 3,467-parameter MLP (13.6 KB), fine-tuned in ~18–22 ms
- **Model habits** → recency-weighted statistics
- **Counter** → discounted UCB bandit
- **Explain** → readable post-fight breakdown

Early synthetic benchmarks (12 scripted players, held-out fights): 51.0% top-1 / 83.7% top-3 next-action prediction (vs. 37.8% / 69.6% n-gram baseline, 9.1% chance), 0.9 µs inference per decision.

No login, no server, no data leaves your device.

Play it: [LINK]
Code: [LINK]

#Rust #WebAssembly #MachineLearning #GameAI #OpenSource

---

## Reddit Post (r/rust / r/gamedev)

**Title:** I built a browser sword-action game in Rust/WASM where you fight an Echo trained on your own moves (no server)

I wanted to see if on-device imitation learning could feel genuinely legible in a real-time action game without any backend or heavy ML runtime.

In **ARCIIMAGE**, you fight a scripted boss (the Warden), then you fight your **Echo**. Everything runs locally in the browser using a small Rust library (`mirror`) compiled to WASM + Three.js for rendering:

- **Imitate:** A 3,467-param MLP (13.6 KB `f32`) fine-tuned via behavior cloning in ~18–22 ms per round.
- **Habits + Counter:** Recency-weighted habit stats paired with a discounted UCB bandit to pick counters (parrying your 3rd combo hit, punishing heavy swings, delaying attacks past your dodge, baiting parry).
- **Explain:** A post-fight Reflection screen tells you what habits it detected and ranks you (*Predictable* / *Adaptive* / *Unreadable*).

Early synthetic benchmarks (12 scripted bots, held-out fights):
- Next-action prediction: **51.0% top-1 / 83.7% top-3** (vs. 37.8% / 69.6% n-gram baseline, 9.1% chance)
- Style similarity (JS divergence): **0.057** vs. 0.063 generic prior
- Inference: **0.9 µs/decision**; headless sim runs ~24M ticks/s

Play it (free, no login, GitHub Pages): [LINK]
Source (MIT OR Apache-2.0): [LINK]

Would love feedback on the feel of the counters and any ideas for better human benchmarks—there's an opt-in export button if you want to contribute anonymized fight recordings.
