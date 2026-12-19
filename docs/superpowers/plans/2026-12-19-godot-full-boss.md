# Godot Full Boss (Milestone 2) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Varekhal in the Godot build fights with all five attacks, takes its decisions from the Rust brain, and learns from the squad: you plus three AI companions. The journal screen shows what it learned, and it keeps the same save as the Three.js game.

**Architecture:**
- **Brain:** a `Mind` autoload is the only door to the brain. On the web it calls `window.arcii`, a small JavaScript wrapper in the HTML shell around the wasm-bindgen `Brain` from `crates/web`. Everywhere else (editor, headless tests) it uses a local fallback that picks attacks at random.
- **Heroes:** the player and three `Companion` scenes share one hero interface that the dragon already uses: group `hero`, `vitals`, `state`, `receive_hit()`.
- **Saving:** the shell keeps saves in localStorage under the same key and encoding as the Three.js game, so `/` and `/next/` share one brain.

**Tech Stack:** Godot 4.8 GDScript, `JavaScriptBridge`, Rust `crates/web` (wasm-bindgen, built with wasm-pack), puppeteer-core for browser checks.

**Spec:** `docs/superpowers/specs/2026-12-19-godot-rebuild-design.md` (milestone 2). The milestone 1 plan, `docs/superpowers/plans/2026-12-19-godot-arena-slice.md`, holds the combat values and code this plan builds on.

## Global Constraints

- The Rust dragon brain (`crates/sim` DragonBrain via `crates/web`) stays the source of the dragon's decisions, and its save format stays compatible.
- Save key `arciimage.varekhal.v1`. The value is base64 (`btoa`) of the `Brain.save()` bytes, exactly as `saveBrain()` writes it in `web/src/main.js`.
- Brain ally order: 0 You (Knight), 1 Barbarian, 2 Mage, 3 Rogue.
- `decide` views: for each of the 4 allies, `[alive 0/1, horizontal distance to the dragon, sector, hp/max_hp]`. Sector is measured from the dragon's facing: `|rel| < 1.0` → 0, `< 2.2` → 1, otherwise 2.
- The `decide` result packs `kind | target << 4 | aim << 8`, or −1 for no decision. Kinds: 0 Bite, 1 Fire breath, 2 Dive, 3 Tail sweep, 4 Wing gust. Aim: 0 straight, 1 +0.32 rad, 2 −0.32 rad.
- Attack reward when an attack ends: `clamp(dealt / 40 + kills * 0.6 - taken / 80, -1, 1)`.
- Attack values (scale every windup by the phase factor 1 / 0.88 / 0.75):
  - Dive: rise 1.0 s to height 17, with no telegraph and no way to hit the dragon. Then a circle telegraph r 6 tracks the target for 1.8 s and locks at 1.3 s. Slam 0.3 s later: 38 damage, knock 8, unblockable. The attack ends 1.6 s after the slam starts. The dive stays within radius 21 of the arena centre.
  - Tail sweep: ring telegraph r 8.5, inner 1.5, centred on the dragon. Windup 0.85 s, then a 0.6 s spin with one hit at 0.25 s: 26 damage, knock 7. The attack ends 0.9 s after the spin.
  - Wing gust: circle telegraph r 9, centred on the dragon. Windup 0.8 s while rising to hover + 2.5. At the end of the windup, 12 damage and knock 12. The attack ends 1.0 s later.
- Companions:
  - **Barbarian (brute):** 190 hp. Melee 17–23 damage when within 1.9 m of the target's edge (+0.6 m against the dragon), every 1.5–1.9 s. Reaction time 0.35 s.
  - **Mage (healer):** 110 hp. Heals the most hurt ally below 70% hp for `min(45, missing)` when within 11 m, on a 7.5 s cooldown. Otherwise fires a bolt: 15 damage, speed 20, every 2.4–3.0 s, holding about 9 m away. Reaction time 0.25 s.
  - **Rogue (ranger):** 120 hp. Arrows: 12 damage, speed 34, every 1.5–1.9 s, holding about 11.5 m away. Reaction time 0.2 s.
  - Projectiles live 2.5 s. They hit a big target (radius > 2) within 2.2 m, a small one within 0.6 m.
- A downed companion is revived by the player holding E within 2.4 m for 2.2 s, and comes back at 45% hp.
- `end_attempt(true)` (the dragon won) when the player falls, or on "Restart the fight" from the pause screen. `end_attempt(false)` when the dragon dies. Exactly once per attempt, and save right after.
- `observe_sector` every 0.8 s during the fight. `observe_dodge` on every player roll: 0 left, 1 right, 2 away from the dragon, 3 toward it.
- Export budget: under 15 MB gzipped. Single-threaded web export.

## Review Focus

1. **The brain's wasm fails to load** (blocked, 404, old browser). Expected: the game still starts with the local fallback, and nothing is logged as an error. Test: `bridge.mjs` "missing wasm" case (Task 1).
2. **A corrupt or foreign save in localStorage.** Expected: the brain starts fresh with no crash. Test: `bridge.mjs` "corrupt save" case (Task 1).
3. **Storage is blocked** (private mode, quota). Expected: saving fails silently and play continues. Test: `bridge.mjs` "blocked storage" case (Task 1).
4. **The brain picks a target who is down.** Expected: the dragon attacks the nearest standing hero instead. Test: `test_choose_attack_dead_target_falls_back` (Task 2).
5. **Dying, then pressing Retry before the end screen's timer fires.** Expected: exactly one `end_attempt` for that attempt. Test: `test_one_end_attempt_per_attempt` (Task 4).

---

### Task 1: Brain bridge (`Mind`) and web export script

**Files:**
- Create: `godot/brain/mind.gd` (autoload `Mind`), `godot/brain/local_backend.gd`, `godot/brain/js_backend.gd`, `godot/brain/brain_views.gd`
- Create: `godot/tools/export_web.sh`
- Modify: `godot/project.godot` (autoload `Mind="*res://brain/mind.gd"`), `godot/web_shell.html`
- Test: `godot/tests/test_brain.gd`, `godot/tests/fake_mind.gd`, scratchpad `pt/bridge.mjs`

**Interfaces:**
- Produces, in `Mind`:
  - `decide(views: PackedFloat32Array) -> int`
  - `reward(r: float)`
  - `observe_damage(ally: int, amount: float)`
  - `observe_heal(ally: int, amount: float)`
  - `observe_dodge(dir: int)`
  - `observe_sector(sector: int)`
  - `note_hit(kind: int)`
  - `end_attempt(dragon_won: bool)` (the backend saves)
  - `journal() -> Dictionary` with `{attempts: int, wins: int, lines: Array[String]}`
  - `forget()`
  - `learning() -> bool` (true when the real brain is connected)
  - `var backend: Object`: anything with the same method names; tests swap it.
- Produces, in `BrainViews` (static):
  - `views(dragon: Node3D, heroes: Array) -> PackedFloat32Array`. Heroes are sorted by `ally_index` and the result is 16 floats.
  - `sector(from: Vector3, yaw: float, p: Vector3) -> int`
  - `dodge_dir(dragon_pos: Vector3, player_pos: Vector3, roll_dir: Vector3) -> int`
- Produces, in JavaScript: `window.arcii` with `decide(csv: string) -> number` (views joined by commas), `reward`, `observe_damage`, `observe_heal`, `observe_dodge`, `observe_sector`, `note_hit`, `end_attempt(won)` (saves), `journal() -> string` (JSON), `forget()`.
- Produces, in `tests/fake_mind.gd`: class `FakeMind`. It records every call as `[method, args]` in `calls: Array` and returns `next_decision: int` from `decide`.

- [ ] **Step 1: Write the failing tests** in `test_brain.gd`:
  - `test_local_decide_is_valid`: views with allies 0 and 2 alive. `kind < 5`, `(r >> 4) & 15` is 0 or 2, and `(r >> 8) & 15 < 3`.
  - `test_local_decide_none_alive`: returns −1.
  - `test_local_journal_counts`: after `end_attempt(true)` then `end_attempt(false)`, the journal has `attempts == 2` and `wins == 1`.
  - `test_sector`: dragon at the origin with yaw 0. Point (0, 0, 5) → 0, (5, 0, 0) → 1, (0, 0, −5) → 2.
  - `test_dodge_dir`: dragon at the origin, player at (0, 0, 5). Roll (0, 0, 1) → 2 (away), (0, 0, −1) → 3 (toward), (1, 0, 0) → 0, (−1, 0, 0) → 1. Mirror the JS: `rel = angle_difference(toward_player_yaw, roll_yaw)`, then `|rel| < 0.8` → 2, `> 2.3` → 3, `rel > 0` → 0, otherwise 1.
  - `test_views_layout`: two stub heroes. The result has length 16, with the alive, distance, sector and hp fields in ally order.
- [ ] **Step 2: Run** `godot --headless --path godot --import && godot --headless --path godot --script tests/run_tests.gd -- test_brain`. Expected: FAIL (Mind / BrainViews missing).
- [ ] **Step 3: Implement `Mind`, `LocalBackend`, `JsBackend` and `BrainViews`.**
  - `Mind._ready` picks `JsBackend` when `OS.has_feature("web")` and `JavaScriptBridge.get_interface("arcii")` is not null. Otherwise it picks `LocalBackend`.
  - `JsBackend.journal()` runs `JSON.parse_string` on the returned string.
  - `LocalBackend` keeps attempts and wins in memory, and its journal lines are empty.
- [ ] **Step 4: Run** the filtered tests. Expected: PASS.
- [ ] **Step 5: Shell and export script.**
  - `web_shell.html`: a `<script type="module">` imports `./arcii_web.js`, awaits `init()`, and creates `new Brain(seed)`. It loads the save key with the same `atob` decoding as `main.js` (the wrapper's `load` returns false on a bad save and keeps the fresh brain) and defines `window.arcii`. Then it starts the engine.
  - If the import or `init` throws, the shell calls `console.warn` (not `error`), skips `window.arcii`, and starts the engine anyway.
  - Every `localStorage` call is wrapped in try/catch.
  - `export_web.sh`:
    1. Fails with a clear message if `crates/web/pkg/arcii_web_bg.wasm` is missing (`cd web && npm run wasm` builds it).
    2. Runs `touch godot/export/.gdignore`, so Godot stops importing exported PNGs.
    3. Runs `godot --headless --path godot --export-release "Web" export/web/index.html`.
    4. Copies `arcii_web.js` and `arcii_web_bg.wasm` into `godot/export/web/`.
    5. Deletes `*.import` from that folder.
- [ ] **Step 6: Browser test `pt/bridge.mjs`.** Serve `godot/export/web` and run four cases. Each one asserts no page errors or console errors.
  - **Load and save compatibility:** in the page, import `./arcii_web.js`, make `new Brain(1)`, call `end_attempt(true)` twice, and write the save under the key. Reload. `JSON.parse(arcii.journal()).attempts === 2`.
  - **Corrupt save:** set the key to `"garbage"` and reload. `attempts === 0`, and the canvas starts.
  - **Blocked storage:** override `Storage.prototype.setItem` to throw, then call `arcii.end_attempt(true)`. Nothing is thrown.
  - **Missing wasm:** serve a copy of the export without `arcii_web_bg.wasm`. The engine starts and `window.arcii` is undefined.
- [ ] **Step 7: Run** `godot/tools/export_web.sh`, then `node bridge.mjs`. Expected: 4/4 PASS. Run the full suite. Expected: all pass.
- [ ] **Step 8: Commit:** `git add godot && git commit -m "godot: brain bridge (Mind) with local fallback and web shell loader"`

### Task 2: The dragon on the brain, with all five attacks

**Files:**
- Modify: `godot/actors/dragon.gd`, `godot/actors/dragon.tscn` (if the hurtbox needs a name), `godot/ui/hud.gd` (attack names)
- Test: `godot/tests/test_dragon.gd`

**Interfaces:**
- Consumes: `Mind`, `BrainViews.views`, `FakeMind` (Task 1). Heroes expose `ally_index: int`; the player gets `ally_index = 0` in this task.
- Produces:
  - `enum Kind { BITE, FIRE, DIVE, TAIL, GUST }` and `NAMES := ["Bite", "Fire breath", "Dive", "Tail sweep", "Wing gust"]`
  - `static func attack_reward(dealt: float, kills: int, taken: float) -> float`
  - `is_airborne() -> bool`: true while the rig is above 4.5 m.
  - `_strike(dmg, knock, multi := false, unblockable := false)`
  - The `atk` dictionary gains `kills: int`.
  - `on_hit(dmg, from)` calls `Mind.observe_damage(from.ally_index if from has it else 0, d)`.
  - `choose_attack()` calls `Mind.decide(BrainViews.views(self, heroes))` and decodes the result.
  - Every hero hit that connects calls `Mind.note_hit(kind)`. `_end_attack` calls `Mind.reward(attack_reward(...))` when an attack was active.

- [ ] **Step 1: Write the failing tests:**
  - `test_choose_attack_decodes_mind`: `FakeMind.next_decision = 2 | (0 << 4) | (1 << 8)` gives `atk.kind == Kind.DIVE`, the target is the player, and `aim == 1`.
  - `test_choose_attack_dead_target_falls_back`: decide names ally 3, who is down, so the target is the nearest standing hero.
  - `test_attack_reward`: `(40, 0, 0)` → 1.0, `(0, 0, 80)` → −1.0, `(20, 1, 40)` → 1.0 after the clamp, `(0, 0, 0)` → 0.
  - `test_reward_and_note_hit_reported`: a forced bite hits the player. FakeMind's calls contain `note_hit(0)` and then one `reward`.
  - `test_damage_observed_with_ally`: `on_hit(20, hero)` where the hero has `ally_index` 2 records `observe_damage(2, 20)`.
  - `test_dive_hits_inside_unblockable`: a guarding player inside r 6 takes the full 38.
  - `test_dive_cannot_be_hit_while_airborne`: during the rise, `is_airborne()` is true, and a player light attack against the body does no damage.
  - `test_tail_ring_misses_center`: a hero at distance 1.0 is not hit, one at 5.0 is hit for 26.
  - `test_gust_knocks_back`: a hero at distance 6 is hit for 12, and their distance from the dragon grows by more than 2 m within 0.5 s.
- [ ] **Step 2: Run** `... -- test_dragon`. Expected: the new tests FAIL.
- [ ] **Step 3: Implement** the Global Constraints values for the three attacks.
  - While airborne, the body `Hurtbox` shape and the bone hurtboxes are disabled.
  - Remove `_next_kind` and its alternation; keep `force_attack`.
  - The HUD shows the attack name from `NAMES`.
- [ ] **Step 4: Run** `test_dragon` and then the full suite. Expected: all PASS.
- [ ] **Step 5: Commit:** `git commit -am "godot: dragon decides through the brain; dive, tail sweep, wing gust"`

### Task 3: Companions

**Files:**
- Create: `godot/actors/companion.gd` (class `Companion`, CharacterBody3D), `godot/actors/companion.tscn`, `godot/fx/projectile.gd` (class `Projectile`)
- Copy: `Barbarian.glb`, `Mage.glb` and `Rogue.glb` from the KayKit adventurers pack into `godot/assets/`, and add them to `CREDITS.txt`
- Modify: `godot/combat/controls.gd` (`interact`: E, pad A is taken, so use `JOY_BUTTON_RIGHT_SHOULDER`), `godot/actors/player.gd` (revive state, `ally_index`), `godot/fx/telegraph.gd` (joins group `telegraph`), `godot/main.gd` (spawn the three), `godot/ui/hud.gd` (squad frames: name and hp bar for each companion, plus "hold E" when one is down nearby)
- Test: `godot/tests/test_companion.gd`

**Interfaces:**
- Consumes: the `Dragon.is_airborne()` hero interface (Task 2), `Mind.observe_heal` (Task 1).
- Produces:
  - `Companion` with `@export var role: StringName` (`&"brute"`, `&"healer"` or `&"ranger"`), `ally_index: int`, `vitals: Vitals`, `state: StringName` (`&"dead"` when down), and `receive_hit(dmg, from, knock, unblockable) -> bool`.
  - `revive()`: back to 45% hp.
  - `Projectile.shoot(parent: Node, from: Vector3, target: Node3D, dmg: float, speed: float, shooter: Node3D)`. On a hit it calls `target.on_hit(round(dmg * randf_range(0.9, 1.1)), shooter)`.
  - Player: `signal rolled(dir: Vector3)` and the state `&"revive"`.
- Behaviour per role and every number: see Global Constraints.
  - Inside any `telegraph`-group node that `contains()` the companion, for longer than its reaction time, it runs out at 6.4 m/s: sideways out of a cone, outward from a circle or ring.
  - With no valid target (the dragon is airborne or dead) it follows its slot behind the player: Barbarian (−1.8, −1.4), Mage (1.8, −2.4), Rogue (0.2, −3.6).
  - Moving is straight-line steering with `move_and_slide`. The arena is open; navmesh is milestone 3.

- [ ] **Step 1: Write the failing tests:**
  - `test_brute_closes_and_hits`: Barbarian 10 m from the dragon. Within 6 s the dragon's hp has dropped.
  - `test_ranger_projectile_hits`: Rogue 12 m away. Within 4 s the dragon's hp has dropped, and `observe_damage(3, …)` was recorded.
  - `test_healer_heals_most_hurt`: player at 50 hp and Barbarian at 150. Within 3 s the player gains exactly `min(45, missing)` and `observe_heal(2, 45)` is recorded.
  - `test_leaves_telegraph`: a companion inside a circle telegraph r 4 is outside it within reaction time + 1.0 s.
  - `test_downed_and_revived`: `receive_hit(999, …)` gives state `&"dead"`. The player holds interact within 2 m for 2.3 s, and the companion is back at `0.45 * max_hp`.
  - `test_companion_receives_dragon_hit`: a forced bite on a companion lowers its hp by 30.
- [ ] **Step 2: Run** `... -- test_companion`. Expected: FAIL.
- [ ] **Step 3: Implement**, reusing the player's AnimationTree approach where it fits. One-shot clips are enough for companions: `Dualwield_Melee_Attack_Slice` and `Dualwield_Melee_Attack_Chop`, `Spellcast_Raise`, `Spellcast_Shoot`, `1H_Ranged_Shoot`, `Hit_A`, `Death_A`, `Lie_StandUp`. Locomotion uses `Running_A` and `Idle`.
- [ ] **Step 4: Run** `test_companion` and then the full suite, including `test_smoke_main` with the companions present. Expected: all PASS.
- [ ] **Step 5: Commit:** `git add godot && git commit -m "godot: Barbarian, Mage and Rogue companions; revive with E"`

### Task 4: Attempts, observers, journal screen

**Files:**
- Modify: `godot/main.gd`, `godot/ui/screens.gd`
- Test: `godot/tests/test_flow.gd`

**Interfaces:**
- Consumes: `Mind` (Task 1), `Player.rolled`, the companions (Task 3).
- Produces:
  - `main.gd` calls `Mind.end_attempt` exactly once per attempt, guarded by a `_attempt_open: bool` that is set when the fight begins.
  - Every 0.8 s during the fight it calls `observe_sector(BrainViews.sector(...))`.
  - On `player.rolled` it calls `observe_dodge(BrainViews.dodge_dir(...))`.
  - `Screens.show_journal(j: Dictionary, kind: StringName)`.
  - The title shows `"Varekhal has fought your squad N time(s) and won W. It remembers."`, or `"Varekhal has never seen you fight. Yet."` when N = 0.
  - The fallen screen shows `"Attempt N. Varekhal remembers everything you just did."` plus the journal lines. With no lines it shows `"It is still watching. Fight it to teach it."`
  - The victory screen shows `"Time Xm Ys · Falls F · Varekhal's record vs you: W–L"` plus the lines.
  - "Make it forget" on the title takes two clicks (the label changes to "Click again to erase everything it learned") and calls `Mind.forget()`.

- [ ] **Step 1: Write the failing tests**, all with `FakeMind`:
  - `test_player_fall_ends_attempt_won`: `end_attempt(true)` once.
  - `test_dragon_death_ends_attempt_lost`: `end_attempt(false)` once.
  - `test_restart_from_pause_counts_as_loss`: `end_attempt(true)`.
  - `test_one_end_attempt_per_attempt`: the player falls, then `_retry()` is called at once, before the 2.2 s timer. Exactly one `end_attempt` is recorded.
  - `test_sector_observed_periodically`: 2.5 s of fight gives at least 3 `observe_sector` calls.
  - `test_roll_observed_as_dodge`: a player roll records one `observe_dodge`.
  - `test_fallen_screen_lists_journal`: FakeMind's journal returns the lines `["a", "b"]`, and the fallen page contains two labels with that text.
- [ ] **Step 2: Run** `... -- test_flow`. Expected: FAIL.
- [ ] **Step 3: Implement.** The retry flow keeps `quick_restart`. The end-of-attempt call happens at the moment of the fall or death, not when the screen opens.
- [ ] **Step 4: Run** the full suite. Expected: all PASS.
- [ ] **Step 5: Commit:** `git commit -am "godot: attempts, brain observers and the journal screen"`

### Task 5: Export, browser check, deploy to /next/

**Files:**
- Modify: scratchpad `pt/bridge.mjs` (gameplay case), `pt/godot.mjs` (raise the lit threshold to 0.4)

- [ ] **Step 1:** Add a "learns while playing" case to `bridge.mjs`. Wrap `window.arcii.decide` and `observe_sector` with counters, press Enter, then hold W and press J for 20 s. Assert `decide >= 2`, `observe_sector >= 5`, and no errors.
- [ ] **Step 2:** Run `godot/tools/export_web.sh`, then `bridge.mjs` (5 cases) and `godot.mjs`. Expected: all PASS, and `gzip -c *.wasm *.pck | wc -c` plus the brain wasm is under 15 MB.
- [ ] **Step 3:** Take screenshots of the fight with the companions and of the fallen screen with journal lines, and look at them.
- [ ] **Step 4: Deploy needs the owner's OK.** Rebuild gh-pages as `web/dist` plus `next/` from `godot/export/web`, then force-push. Verify that `/next/` serves the new build (`arcii_web_bg.wasm` returns 200) and that `/` still serves the Three.js game.

### Task 6: Audio and visual polish (added at the owner's request: "make sure the visuals are wonderful and stunning")

**Files:**
- Create: `godot/tools/make_sfx.py` (generates CC0 procedural WAVs into `godot/assets/sfx/`), `godot/fx/sfx.gd` (autoload `Sfx`: `play(name: StringName, at: Vector3 = Vector3.INF, vol_db := 0.0)`)
- Modify: player, dragon, companion and projectile hooks (swing, hit, heavy hit, roll, block, heal, roar, growl, slam, fire loop, whoosh, arrow, bolt); `world/arena` ambient (wind and ember crackle loop); the visual pass (hit sparks, impact dust and ring, dragon hit flash, screen vignette when hurt)

- [ ] **Step 1: Write the failing test** `test_sfx_every_event_has_a_stream`: every name in `Sfx.EVENTS` loads a stream, and a light hit on the dragon calls `Sfx.play(&"hit")` (counted through `Sfx.played`).
- [ ] **Step 2:** Run it. Expected: FAIL.
- [ ] **Step 3:** Generate the sounds and wire them in. Then do the visual pass and judge it from browser screenshots.
- [ ] **Step 4:** Full suite, export, both browser checks, and screenshots. Expected: all pass, under 15 MB gzipped.
- [ ] **Step 5: Commit:** `git commit -am "godot: sound and visual polish"`
