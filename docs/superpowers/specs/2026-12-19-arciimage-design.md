# ARCIIMAGE — Design

> **Update (2026-12-19, remake):** after playtesting, the user rejected the 1v1 Echo duel's procedural look as toy-like with no sense of threat. The shipped game is now **Varekhal, The Ash That Learns**: a dark-fantasy squad adventure (Knight plus AI Barbarian/Mage/Rogue, a skeleton road, shrines) ending in a huge dragon boss. The learning layer is `crates/sim/src/dragon.rs` (habit models + a discounted UCB1 bandit over targeting strategies, journal, save "DRG1"), exposed to JS as `Brain` in `crates/web`. Art uses CC0 KayKit + Quaternius assets. The Echo duel sim below is kept as `mirror`'s benchmark harness. Sections about the Echo game describe that prototype.


Date: 2026-12-19 · Status: portfolio cut built on 2026-12-19 (see §0)

## 0. One-day build (2026-12-19)

The owner had one day, so the portfolio cut (milestone 2) was built immediately. Changes from the plan below:
- **Renderer:** Three.js instead of Bevy. Rust still runs the whole simulation and all the ML, compiled to WASM; Three.js only draws. Reason: Bevy couldn't realistically compile, look good and deploy in a day. Three.js gives better visuals per hour and a ~210 KB gzipped download.
- **Art:** procedural characters and synthesized audio, with no asset packs. Nothing to license, nothing to download.
- **Built locally today.** The repo includes a Codespaces dev container, so all future work can happen in the cloud.
- **Cut for later:** hub, second Mirror, weapon swap, special meter, Daily Echo, share links, headless playtest CLI with balance reports (the benchmark CLI covers part of it).

## 1. Intent and why

ARCIIMAGE is a third-person sword-action game where the enemies that matter are **learned copies of you**. The game records how you fight, trains a small model that fights like you (your favorite combos, your dodge habits, your timing), then adds a counter layer that targets your habits. To win, you have to stop being predictable.

The defining moment, in the owner's words: *"the boss countered my favorite combo and I had to adapt."*

The owner wants this project to:
- be fun to build and fun to play, with good visuals and tight, controllable combat;
- serve as a portfolio piece for **ML/AI internships**, so the learning engine has to be real, measured and benchmarked, not scripted behavior pretending to learn;
- be open source and written in Rust;
- cost $0 and keep **nothing on the owner's laptop** (development happens in the cloud).

So the project has two layers:
1. **`mirror` (working name), the library and industry product.** An engine-agnostic Rust crate for on-device player modeling. It records player behavior, trains an imitation model in seconds, models the player's habits and chooses counters. It runs natively and in WASM. Its uses beyond this game are automated playtesting (bots that play like real human styles), adaptive game AI, and privacy-preserving on-device learning.
2. **ARCIIMAGE, the flagship demo.** A game that proves the library works and is fun.

## 2. Goals, non-goals, anti-goals

**Goals (v1)**
- Responsive melee combat: light, heavy, dodge (i-frames), parry, mid-combo weapon swap, and a meter special. Dozens of possible strings, so players develop favorites.
- **Echo:** a learned copy of the player, born from their recorded fights and trained on-device between fights.
- **Counter layer:** detects the player's habits (openers, dodge direction, heal timing, finisher recovery) and picks counters. Each counter has a readable tell.
- A **Reflection screen** after each fight that shows, in plain words, what the Echo learned ("You opened with light-light-heavy 71% of the time. It now parries hit 3.").
- A **Rank** that tracks predictability: Predictable → Adaptive → Unreadable.
- **ML metrics and benchmarks** published in the repo (see §6).
- **Headless playtest mode:** thousands of simulated fights (style bots vs. guardians) with balance reports.
- Browser build deployed automatically and playable from a link.

**Non-goals**
- Open world, RPG stats, loot, or an inventory economy.
- Online multiplayer, servers, accounts, or login.
- Monetization.
- AAA visual fidelity. The target is a stylized, art-directed look.
- In-browser reinforcement learning mid-fight.

**Anti-goals (failure even if it technically works)**
- The Echo feels like it's cheating or is unbeatable.
- It's a tech demo that isn't fun to play.
- "Learning" that is actually scripted. Every claim on the Reflection screen must come from real model or statistics output.
- `mirror` is entangled with the game and unusable on its own.
- Anything that costs money or needs files on the owner's laptop.

## 3. Constraints

- **Cost:** $0. Codespaces spending limit is set to $0, so it stops at the quota instead of charging.
- **Development environment:** GitHub Codespaces (free tier: 120 core-hours, which is about 60 h a month on 2 cores, and 15 GB storage). Code, builds and tooling live there and in GitHub. The laptop only runs a browser.
- **Build and deploy:** GitHub Actions builds the game on push and deploys the WASM build to GitHub Pages. Play-testing happens through that link.
- **Language:** Rust throughout: game, library and training.
- **Performance:** 60 FPS at 720p on integrated graphics in the browser. On-device Echo training takes ≤ 5 s on a mid laptop in the browser. Counter-layer inference takes well under 1 ms per decision.
- **Download size:** initial browser load ≤ 40 MB compressed. Assets stream behind a loading screen.
- **Codespaces storage:** the Rust `target/` folder must stay within the 15 GB budget. Use one codespace and clean builds periodically.
- **Assets:** the public repo may contain only assets whose license allows redistribution (CC0 preferred: Quaternius, Kenney, Poly Haven). No assets that forbid redistribution in source form.
- **Input:** keyboard and mouse plus gamepad (Xbox and PlayStation through the browser Gamepad API). All actions can be remapped.

## 4. Approaches considered

| Decision | Options considered | Chosen | Why |
|---|---|---|---|
| Game shape | Single boss duel · hub + boss arenas · open world | **Hub + arenas, built around Echo** | Open world dilutes the "it read me" moment and can't be finished solo. A single duel is too thin. The hub gives a sense of world while the art budget goes to fights. |
| Core enemy concept | One mastermind boss that studies you (Archivist) · a learned copy of you (Echo) | **Echo** | Chosen by the owner. "You vs. you" makes adaptation the whole game, and it maps directly onto imitation learning, a strong ML story. |
| Engine | Godot + Rust brain (gdext) · Bevy (pure Rust) · native-only | **Bevy, browser-first, native builds later** | Code-only (no GUI editor) fits cloud development in Codespaces. The browser build makes play-testing need zero local installs. Pure Rust matches the goal. Trade-off: browser 3D is less pretty than native, which stylized art and good lighting offset. |
| Learning approach | Live RL training in the browser · pre-trained only · imitation (behavior cloning) + opponent modeling on-device | **Imitation + opponent modeling on-device** | Live RL is infeasible client-side. Pre-trained-only doesn't adapt to *you*. Behavior cloning trains in seconds on small data and is measurable. |
| Dev environment | Codespaces · Oracle Always Free VM · external SSD | **Codespaces** | Chosen by the owner. Zero setup, browser-based, and free within quota. Oracle is the fallback if the hour cap is hit. |
| Losing | Campaign retry · roguelike runs · both | **Campaign with instant retry (v1)**; "Endless Mirror" roguelike later | Keeps the Echo the star and is easier to balance. |
| Audience emphasis | Game studios · ML/AI companies · Rust OSS | **ML/AI companies** | Chosen by the owner. Lead with the learning engine and its metrics; the game is the memorable demo. |

## 5. The game

**Story.** A realm that copies whoever enters. Every challenger before you became an Echo trapped in its mirrors. You enter the Hall of Mirrors (the hub) and break each mirror by defeating its guardian and then the Echo it makes of you. The final mirror holds your strongest Echo, built from everything you've done. Breaking it ends the story.

**Loop.**
```
Hub (Hall of Mirrors) → pick a Mirror → fight its guardian (handcrafted boss)
      ↓ every tick recorded
Echo trained (≤5 s, loading-screen moment) → fight your Echo
      ↓
Reflection screen (what it learned, your Rank) → adapt → retry or win
      ↓
Win: unlock weapon / arena / story fragment → next Mirror
```

**Echo generations.** v1 imitates you. v2 imitates you and counters your habits. v3 and later train on your most recent fights, so they learn how you adapted. The Echo in each Mirror also absorbs that Mirror guardian's moveset ("you + the Warden").

**Fairness rules (part of the design, not tuning).**
- Every learned counter is preceded by a visible tell, which the player can bait.
- The opponent model learns with a lag, weighting recent fights but needing several repetitions before it commits to a counter. A style change opens a window.
- An Echo strength cap scales with the player's measured skill. The Echo should feel smart, not cheating.

**Controls (default).**
| Action | Gamepad | Keyboard/Mouse |
|---|---|---|
| Move | L-stick | WASD |
| Camera | R-stick | Mouse |
| Light / Heavy | X / Y (□ / △) | LMB / RMB |
| Dodge | A (✕) | Space |
| Parry | LB (L1) | Q |
| Weapon swap | RB (R1) | E |
| Special (meter) | RT (R2) | Shift |
| Lock-on | R3 | Middle mouse / Tab |

**Feel requirements.** Hit-stop on impact, camera shake, layered hit sounds, dodge-cancel windows, input buffering (~100–150 ms), and instant retry (< 2 s from death to fighting again).

**v1 content scope.** One small hub. Two Mirrors, each with a guardian and an Echo. Two weapons (fast blade, heavy weapon). One player character. Reflection screen, Rank, Daily Echo, Echo share links.

**Daily Echo.** A date-seeded mutator set (e.g. faster Echo, no parry, mirrored weapons), computed client-side. Everyone gets the same one each day. No server.

**Echo share links.** An Echo's model plus metadata serializes to a few KB. The player shares it as a URL (encoded in the fragment) or as a file, and a friend fights that playstyle. No server.

**Persistence.** Player recordings, Echo models and progress are stored in browser storage (IndexedDB), with export and import to a file.

**Visual direction.** Stylized dark fantasy with a mirror and glass motif. Quality comes from lighting, fog, materials, camera and animation, not effects spam. Low/Medium/High presets and a resolution scale.

## 6. The `mirror` library (the ML part)

**Responsibilities.**
1. **Record:** per-tick (state features, action) pairs from any game, through a small trait the game implements.
2. **Imitate:** train a behavior-cloning policy (small MLP over a fixed feature vector, outputting a distribution over a discrete action set) on the player's recordings, on-device.
3. **Model habits:** track sequence statistics of the player's actions (e.g. n-grams of attack strings, dodge direction after being attacked, actions after a heal) with recency weighting.
4. **Counter:** given predicted player behavior, choose from a set of counter strategies the game registers. Selection learns online which counters work against this player (a bandit over counters).
5. **Explain:** expose human-readable facts behind decisions, which feed the Reflection screen.
6. **Serialize:** compact, versioned model format for saves and share links.

**Hard requirements.**
- Engine-agnostic core crate. A Bevy plugin is a separate crate.
- Compiles to `wasm32` and runs training in the browser.
- Deterministic given the same seed and data, for reproducible benchmarks.
- A non-neural baseline (e.g. frequency/n-gram policy) alongside the MLP. It's used for comparison and as a fallback if neural training misses the time budget.

**Metrics (published in the repo with a reproducible benchmark command).**
- Next-action prediction accuracy (top-1 and top-3) on held-out player fights, MLP vs. baseline.
- Style similarity between player and Echo action distributions (e.g. Jensen–Shannon divergence).
- Training time per fight (native and WASM), model size (KB), inference latency (µs).
- Headless simulation throughput (fights per second).
- Counter effectiveness: player hit rate with the habit a counter targets, before and after the counter appears.

**Headless playtest mode.** A CLI runs scripted style bots (rusher, turtle, combo-spammer, parry-heavy) and recorded human Echoes against guardians at max speed, and reports win rates and damage curves per style. This is the industry demo for automated balance testing.

## 7. System shape

Cargo workspace (names are working names):
- `sim`: pure-Rust combat simulation. Fixed 60 Hz timestep, deterministic, no Bevy dependency. Shared by game, headless mode and benchmarks.
- `mirror`: the library (§6). Depends on nothing game-specific.
- `mirror_bevy`: Bevy plugin wiring `mirror` to the game.
- `game`: the Bevy app (rendering, input, UI, audio, hub, arenas).
- `bench`: headless playtest CLI and ML benchmarks.

Rendering is decoupled from the simulation: the game interpolates between sim ticks.

**Pipeline.** Push to GitHub → Actions: test, build WASM, optimize and compress, deploy to Pages. Desktop builds (Windows, macOS, Linux) are added to Actions later for itch.io and GitHub Releases.

## 7a. Calls made after builder review (owner can override)

- **Echo generations are campaign-wide.** Every Echo fight produces a new generation, trained on all of the player's recordings with recency weighting (newest fights count most). Failed attempts and deaths count as training data.
- **Cold start.** `mirror` ships a pre-trained "generic player" prior built from the scripted style bots, so no human data is needed. The first Echo fine-tunes that prior on the player's guardian fight. It's allowed to be a rough sketch of you, and the Reflection screen says how much of the Echo is "you" (e.g. an imitation-confidence score). Later generations converge as data grows. Guardian fights and Echo fights produce different kinds of data. This is accepted, and the gap is measured in the benchmarks.
- **Guardian moves in the Echo ("you + the Warden").** These are a scripted overlay. The game registers a shared action set, where the player's moves are learned and the guardian's signature moves sit in a scripted slot. A small rule layer decides when the scripted moves fire. The `mirror` API supports combining a learned policy with scripted overrides.
- **v1 has no separate final Mirror.** Mirror 2's Echo is v1's finale. The true final Mirror comes in a later version.
- **Animations** come from CC0 animated packs (e.g. Quaternius' animation libraries), retargeted in code, plus procedural layering (hit reactions, lean, blending). Frame data follows the available animations, so the combo count is whatever the clips support well. Clips with non-redistributable licenses (e.g. Mixamo) stay out of the repo.
- **Browser targets.** WebGPU is the primary path and must hit 60 FPS on integrated graphics. WebGL2 is a fallback with a reduced-quality preset: it must be playable but isn't held to 60 FPS. Check current Bevy WebGPU/WebGL2 support at setup.

## 7b. Data and pace (owner's answers)

**Benchmark data comes from the owner's fights plus friends' fights.** (Owner's decision.)
- The game has an "Export recordings" button that writes a file. Friends send it to the owner by hand. No server.
- Each export carries an opt-in consent line at export time: "These recordings may be published in the ARCIIMAGE dataset."
- Recordings contain only game state and actions: no names, no device info. Contributors are listed by handle in the dataset README.
- The dataset lives in the repo under `data/`, versioned, with its own license (CC BY 4.0, my call). Benchmarks always state how many players and how many fights they used.
- Accuracy is reported per player (held-out fights of the same player) and across players (train on N−1 players, test on the held-out one). Both are honest numbers for an ML audience.

**Pace: about 10 hours a week.** (Owner's answer.) That's about 43 h a month, which fits inside the Codespaces quota of about 60 h.

**Milestones (my call, since there's no deadline):**
1. **Toolchain + feel:** Codespaces → Actions → playable browser link. Combat feel proven with placeholder art.
2. **Portfolio cut:** one Mirror (guardian + Echo), the `mirror` library with baseline + MLP, the Reflection screen, the published benchmark and dataset v0, and a README with a demo GIF. This is the version for internship applications.
3. **v1 complete:** hub, second Mirror, second weapon, Rank, Daily Echo, Echo share links, headless playtest mode.
4. **Later:** desktop builds on itch.io, true final Mirror, Endless Mirror.

## 8. Left to the builder

- Exact versions of Bevy and any ML crate (e.g. Burn vs. a hand-rolled MLP). Pick whatever meets the WASM ≤ 5 s training budget, and verify against current docs.
- Feature vector contents, action set granularity, network size and training hyperparameters.
- Specific combo lists, frame data and guardian movesets.
- Exact Rank thresholds and the skill measure behind the Echo strength cap.
- Asset selection within the license rule, and the loading and streaming strategy within the size budget.
- Final crate names (check crates.io availability).
- Order of work, with these two requirements: (1) the browser build is deployed from Codespaces through Actions in the first milestone, to de-risk the toolchain early; (2) combat feel is proven with placeholder art before any art investment.

## 9. Side track (not part of this build)

For GSoC: upstream contributions to the projects this one builds on (Bevy, and the chosen Rust ML crate), turning bugs and gaps found here into issues and PRs. Check which organizations are accepted for 2027.
