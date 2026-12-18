# ARCIIMAGE

**A game where you fight a learned copy of yourself.**

ARCIIMAGE is a browser-based, third-person sword-action game. First you face a scripted boss (**the Warden**). Then you face your **Echo**—an AI opponent trained locally in Rust/WASM on how you actually played, built to mirror your style and exploit your habits.

After each round, a **Reflection** screen explains what the Echo learned and assigns a rank: **Predictable**, **Adaptive**, or **Unreadable**.

---

## Demo

> *[Demo GIF placeholder — add a short clip showing Warden fight, Echo mirror/counter, and the Reflection screen.]*

## Play It

> **[Link TBD]** — Free, no login, no server. Hosted statically on GitHub Pages.

---

## Why It Matters

- **On-device player modeling:** Full recording, training, and inference run locally in the browser via Rust compiled to WebAssembly.
- **Automated playtesting potential:** The same `mirror` loop can profile dominant strategies, timing windows, and exploitable patterns in action games.
- **Adaptive AI without black boxes:** Pairing learned imitation with explicit habit statistics and counters makes AI adaptation legible to players.
- **Privacy by design:** No accounts, no backend, no telemetry—fight data never leaves the player's machine.

---

## How `mirror` Works

`mirror` is the core Rust library driving every Echo through a five-stage pipeline:

1. **Record** — Captures combat state-action frames from each fight. Recorded features: distance and angle to the opponent, both fighters' states (`idle`, `move`, `attack`, `dodge`, `parry`, `stunned`), current attack kind and phase, HP of both fighters, last action of both, distance to the arena edge, and dodge cooldown. Actions span 11 choices: `idle`, `approach`, `retreat`, `strafe left`, `strafe right`, `light`, `heavy`, `dodge left`, `dodge right`, `dodge back`, and `parry`.
2. **Imitate** — Trains a small MLP via behavior cloning on-device so the Echo picks up your baseline style and rhythm.
3. **Model habits** — Tracks recency-weighted statistics over your recurring tendencies (combo finishers, heavy-attack usage, dodge timing, parry fishing).
4. **Counter** — Uses a discounted UCB bandit to select targeted counter-tactics (e.g., parrying your 3rd combo hit, punishing heavy attacks, delaying strikes past your dodge, baiting your parry).
5. **Explain** — Summarizes the strongest detected habits and chosen counters into plain-language feedback for the post-fight Reflection screen and rank.

*Tech stack:* Rust (`mirror` crate + WASM), Three.js for rendering, static hosting on GitHub Pages.

---

## Benchmarks

> *Note: Numbers below are from 12 **synthetic** bot players (scripted styles, 8 fights each vs. the Warden; last 2 fights held out), run via `cargo run -p arcii-bench --release` on a native release build. Human recordings will replace these numbers as the dataset grows.*

### Next-Action Prediction (held-out fights of the same player)

Chance across 11 actions is **9.1%**.

| Model | Top-1 | Top-3 |
| --- | --- | --- |
| Generic prior (no personalization) | 45.4% | — |
| Count baseline (context n-gram) | 37.8% | 69.6% |
| **Echo MLP (prior + fine-tune)** | **51.0%** | **83.7%** |
| Echo MLP trained on *other* players only | 45.9% | — |

### Style Similarity (Jensen–Shannon divergence, lower = closer)

| Echo | JS Divergence vs. Player |
| --- | --- |
| Generic prior | 0.063 |
| **Personalized Echo** | **0.057** |

### Cost & Footprint

| Metric | Value |
| --- | --- |
| Model parameters | 3,467 (13.6 KB as `f32`) |
| Prior generation + training (once per session) | 27 ms |
| Echo training after 1 fight | 18 ms |
| Echo training on 6 fights (mean) | 22 ms |
| Inference per decision | 0.9 µs |
| Headless simulation | 24,304,178 ticks/s (405,070× real time) |

### Counters vs. Scripted Styles (bot HP 100)

| Style | Damage, Gen 1–2 | Damage, Gen 5–6 | Counters Fired | Counters Landed |
| --- | --- | --- | --- | --- |
| rusher | 100 | 100 | 10 | 7 |
| turtle | 58 | 100 | 12 | 9 |
| combo-spammer | 100 | 100 | 14 | 13 |
| dodger | 100 | 100 | 16 | 11 |
| heavy-hitter | 100 | 76 | 14 | 2 |

## Dataset

> *[Dataset TBD — opt-in anonymized fight recordings contributed by players with explicit consent.]*

## Controls

> *[Controls TBD — keyboard/mouse and/or gamepad bindings for move, light attack, heavy attack, parry, dodge, lock-on.]*

## Build From Source

> *[Build instructions TBD — Rust + `wasm-pack` + web frontend steps.]*

---

## License

Dual-licensed under **MIT** OR **Apache-2.0**.
