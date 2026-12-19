# Godot Arena Slice Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A playable Godot 4.8 web build of the boss arena: the knight against Varekhal with bite and fire breath, deployed to `/ARCIIMAGE/next/` for the owner to judge the feel.

**Architecture:** A new Godot project in `godot/`. Combat rules live in small `RefCounted` scripts with no scene dependencies (`combat/`), so headless tests can cover them. The scenes (player, dragon, arena, HUD) use those rules. Hit detection uses Area3D hitboxes that are switched on only during a swing's active window.

**Tech Stack:** Godot 4.8 (GDScript, Compatibility renderer, single-threaded web export). CC0 KayKit and Quaternius glTF models copied from `web/public/assets`. Headless tests run with `godot --headless --script`. Puppeteer runs the browser smoke test (from the scratchpad, as before).

**Spec:** `docs/superpowers/specs/2026-12-19-godot-rebuild-design.md` (milestone 1)

## Global Constraints

- Godot `4.8.stable`; `rendering/renderer/rendering_method="gl_compatibility"` (web requirement).
- Web export preset: single-threaded (`variant/thread_support=false`), so it runs on GitHub Pages without cross-origin isolation headers.
- Download budget: export under 15 MB gzipped.
- Every action has a keyboard key: WASD move, Shift sprint, J light, K heavy, Space roll, Q guard (hold), F flask, Tab lock-on, Esc pause. Mouse: left click light, right click heavy. Camera: mouse when captured, trackpad two-finger pan, and arrow keys.
- Combat values copied from the Three.js version (`web/src/units.js`, `web/src/dragon.js`):
  - Light combo: 22 / 24 / 36 damage, active at 0.36 / 0.36 / 0.44 of the clip, stamina 9 / 9 / 12, clip speed 1.35 / 1.35 / 1.2.
  - Heavy: 46 damage, active at 0.42, stamina 30, speed 1.05, hits all around.
  - Damage roll: ×0.9–1.1.
  - Roll: stamina 22, i-frames 0.42 s. Flask: heals 60, 3 per fight.
  - Stamina: starting an action is allowed while stamina is above 1. Regen 45/s, after a 0.45 s delay. Sprint drains 14/s.
  - Input buffer: a press counts only if used within 0.3 s.
- Dragon: hp 3200, hurtbox radius 3.6, stalks to body edge + 2 m.
  - Recover window: 1.5 / 1.1 / 0.8 s in phases 1 / 2 / 3, taking ×1.2 damage. Stagger takes ×1.5.
  - Phases change at 66% and 33% hp.
  - Bite: circle radius 3.4, windup 0.95 s, 30 damage, knockback 5.
  - Fire: cone 17 m × 0.95 rad, windup 1.15 s, breath 1.8 s, 7 damage per tick at 6 ticks/s.
- Clip names: `Idle`, `Walking_A`, `Running_A`, `Running_B`, `Running_Strafe_Left`, `Running_Strafe_Right`, `Walking_Backwards`, `1H_Melee_Attack_Slice_Diagonal`, `1H_Melee_Attack_Slice_Horizontal`, `Dualwield_Melee_Attack_Chop`, `2H_Melee_Attack_Spin`, `Dodge_Forward`, `Dodge_Backward`, `Dodge_Left`, `Dodge_Right`, `Blocking`, `Block_Hit`, `Use_Item`, `Hit_A`, `Hit_B`, `Death_A`. Dragon: `Dragon_Flying`, `Dragon_Attack`, `Dragon_Attack2`, `Dragon_Hit`, `Dragon_Death`.
- No new dependencies: no GUT, no addons.

## Review Focus

1. **Mashing attack while out of stamina.** Expected: the press is refused visibly (the stamina bar flashes), never stored for later. Test: `test_buffer_refused_press_not_replayed` (Task 2).
2. **Roll pressed during a swing.** Expected: the roll comes out as soon as the swing allows (once its hit has landed), or not at all if more than 0.3 s has passed. Test: `test_roll_after_swing_within_buffer` (Task 3).
3. **One swing overlapping both the dragon's body and its head hurtbox.** Expected: damage applies once per swing per target. Test: `test_hit_once_per_swing_multiple_shapes` (Task 2).
4. **Player standing inside the fire cone while rolling.** Expected: i-frames block every tick that falls in the window, and only those. Test: `test_iframes_block_ticks` (Task 2).
5. **Low frame rate (10 fps) on a weak GPU.** Expected: the game runs at full speed with no slow motion, because physics stays at a fixed 60 Hz in Godot. Test: `smoke_low_fps` in Task 5 (run with `--fixed-fps 10`) asserts that game time advances by about 1 s per second.

---

### Task 1: Project scaffold, test runner, assets, input map

**Files:**
- Create: `godot/project.godot`, `godot/tests/run_tests.gd`, `godot/tests/test_smoke.gd`, `godot/assets/` (copies of `web/public/assets/heroes/Knight.glb`, `dragon/dragon.glb`, `env/pillar.glb`, `env/rubble_large.glb`, `env/wall_cracked.glb`, `env/candle_triple.glb`, `env/barrier_column.glb`, `env/banner_thin_red.glb`, `env/skull.gltf` + `.bin`, `env/bone_A.gltf` + `.bin`, `env/ribcage.gltf` + `.bin`, `env/halloweenbits_texture.png`, `CREDITS.txt`, `LICENSE-KayKit.txt`), `godot/.gitignore` (`.godot/`, `export/`)

**Interfaces:**
- Produces: the test convention. Each `tests/test_*.gd` extends `RefCounted`, defines `func test_*() -> void`, and uses `T.eq(a, b, msg)`, `T.near(a, b, eps, msg)` and `T.ok(cond, msg)` from `tests/t.gd`. `run_tests.gd` (extends `SceneTree`) runs every test, prints `PASS name` or `FAIL name: msg`, and quits with code 0 or 1.
- Produces: the Input Map actions `move_left`, `move_right`, `move_forward`, `move_back`, `sprint`, `attack_light`, `attack_heavy`, `roll`, `guard`, `flask`, `lock_on`, `pause`, `cam_left`, `cam_right`, `cam_up`, `cam_down`, bound as in Global Constraints.

- [ ] **Step 1:** Write `tests/test_smoke.gd` with `test_math()` asserting `T.eq(1 + 1, 2)`, plus a test that loads `res://assets/Knight.glb` as a PackedScene, instantiates it, and asserts it has an AnimationPlayer containing `1H_Melee_Attack_Slice_Diagonal`.
- [ ] **Step 2:** Run `godot --headless --path godot --script tests/run_tests.gd`. Expected: it fails (no project, nothing imported).
- [ ] **Step 3:** Create the project (Compatibility renderer, physics ticks 60, window 1280×720 stretch `canvas_items`), the input map, `t.gd` and `run_tests.gd`, and copy the assets. Then run `godot --headless --path godot --import`.
- [ ] **Step 4:** Run the tests again. Expected: `PASS test_math`, `PASS test_knight_has_clips`, exit 0.
- [ ] **Step 5:** Commit: `git add godot && git commit -m "godot: scaffold project, test runner, assets, input map"`

### Task 2: Combat rules (no scenes)

**Files:**
- Create: `godot/combat/input_buffer.gd`, `godot/combat/attacks.gd`, `godot/combat/vitals.gd`, `godot/combat/swing.gd`
- Test: `godot/tests/test_combat.gd`

**Interfaces:**
- Produces:
  - `InputBuffer`: `press(action: StringName, now: float) -> void` and `consume(action: StringName, now: float) -> bool`. True only when pressed within 0.3 s. A consume removes the press whether or not it was still fresh.
  - `Attacks`: `LIGHT: Array[Dictionary]` and `HEAVY: Dictionary`, with keys `clip, dmg, hit_at, speed, stam, heavy, arc` (values from Global Constraints; arc 2.2 / 2.6 / 1.8 / TAU).
  - `Vitals` (RefCounted):
    - fields `hp, max_hp, stamina, iframes: float`
    - `try_spend(n: float) -> bool`
    - `tick(dt: float, blocking_regen: bool) -> void`
    - `take(dmg: float) -> int`: returns the damage applied, or 0 while `iframes > 0`
    - `start_roll() -> bool`: spends 22, sets iframes 0.42
  - `Swing` (RefCounted): `begin(attack: Dictionary)`, `is_active(progress: float) -> bool` (active from `hit_at` to `hit_at + 0.12`), and `register_hit(target_id: int) -> bool`, which is true only the first time per swing.

- [ ] **Step 1:** Write the tests:
  - `test_buffer_expires`: press at 0.0; consume at 0.31 is false.
  - `test_buffer_fresh`: press at 0.0; consume at 0.2 is true; a second consume is false.
  - `test_buffer_refused_press_not_replayed`: press at 0; consume at 0.1 true; nothing more is pressed, so a consume at 0.15 is false.
  - `test_stamina_allows_while_above_one`: stamina 5, so `try_spend(9)` is true and stamina becomes 0; then `try_spend(9)` is false.
  - `test_regen_after_delay`: after spending, `tick(0.4)` leaves stamina unchanged; then `tick(0.1)` raises it by about 45 × 0.05.
  - `test_iframes_block_ticks`: after `start_roll()`, `take(7)` returns 0 for ticks at t = 0.1, 0.2, 0.3 and 0.4, then returns 7 at t = 0.45 (advance with `tick`).
  - `test_hit_once_per_swing_multiple_shapes`: `register_hit(42)` is true, a second `register_hit(42)` is false, and after a new `begin`, `register_hit(42)` is true again.
  - `test_light_values`: `Attacks.LIGHT[2].dmg == 36` and `hit_at == 0.44`.
- [ ] **Step 2:** Run the tests. Expected: they fail with the classes missing.
- [ ] **Step 3:** Implement the four scripts as `class_name` RefCounted types with the signatures above.
- [ ] **Step 4:** Run the tests. Expected: all PASS.
- [ ] **Step 5:** Commit: `godot: combat rules (input buffer, vitals, swings) with tests`

### Task 3: Player and camera

**Files:**
- Create: `godot/actors/player.tscn`, `godot/actors/player.gd`, `godot/actors/cam_rig.gd`, `godot/actors/target_dummy.tscn` (test-only target with an `on_hit(dmg: int, from: Node3D)` method)
- Test: `godot/tests/test_player.gd`

**Interfaces:**
- Consumes: `InputBuffer`, `Vitals`, `Swing`, `Attacks` (Task 2).
- Produces:
  - `Player` (CharacterBody3D, group `hero`):
    - signals `damaged(amount: int)`, `died`, `stamina_refused`
    - fields `vitals: Vitals`, `state: StringName` (one of `free, attack, roll, flask, hit, guard, dead`), `lock_target: Node3D`
    - `receive_hit(dmg: int, from: Vector3, knock: float, unblockable: bool) -> bool`
    - `press(action: StringName)` (also used by tests to inject input)
    - the sword hitbox is an Area3D child named `Hitbox`, monitoring only while `Swing.is_active`
  - Hurtable targets join group `hurtable` and implement `on_hit(dmg: int, from: Node3D) -> void`.
  - `CamRig` (Node3D, SpringArm3D length 9.5, pulled back to 12.5 when the lock target's body edge is within 8 m): `yaw: float`, `pitch: float`. Movement input is read relative to `yaw`.

- [ ] **Step 1:** Write the tests (instantiate the player and a dummy in a test scene, then step physics with `await get_tree().physics_frame`):
  - `test_light_hits_dummy_once`: dummy 1.5 m ahead; `press(&"attack_light")`; after 40 frames the dummy took exactly one hit between 19 and 27.
  - `test_combo_chains_on_queued_clicks`: three presses 6 frames apart give three hits on the dummy (22, 24, 36 ±10%).
  - `test_roll_after_swing_within_buffer`: press light, then press roll 5 frames later. The state becomes `roll` before frame 30. Pressing roll 25 frames before the swing allows it never becomes `roll`.
  - `test_refused_when_empty`: with stamina 0, `press(&"attack_light")` emits `stamina_refused` and the state stays `free`.
  - `test_guard_front_only`: guarding, a hit from the front takes 20% of the damage; a hit from behind takes full damage.
- [ ] **Step 2:** Run the tests. Expected: FAIL.
- [ ] **Step 3:** Implement the player:
  - An AnimationTree state machine (locomotion BlendSpace2D across idle, walk, run and the strafes when locked on; one-shot nodes for the attack, roll, flask and hit clips).
  - A lunge of 3.2 m/s during windup, stopping within 1.4 m of the lock target.
  - The camera reads `InputEventMouseMotion` when the mouse is captured, `InputEventPanGesture` (Mac trackpad), `InputEventMouseButton` wheel (trackpad in the browser) and the `cam_*` actions.
  - Lock-on auto-turns the yaw toward the target.
- [ ] **Step 4:** Run the tests. Expected: all PASS.
- [ ] **Step 5:** Commit: `godot: player controller, combo, roll, guard, camera`

### Task 4: Dragon (bite and fire) and telegraphs

**Files:**
- Create: `godot/actors/dragon.tscn`, `godot/actors/dragon.gd`, `godot/fx/telegraph.tscn`, `godot/fx/telegraph.gd`, `godot/fx/telegraph.gdshader` (a ground decal with fill progress, visible from the start at 0.2 alpha)
- Test: `godot/tests/test_dragon.gd`

**Interfaces:**
- Consumes: `Player.receive_hit` (Task 3).
- Produces:
  - `Telegraph` (Node3D):
    - `setup(shape: StringName, radius: float, angle: float = 0.0)`, where shape is `circle`, `cone` or `ring`
    - `progress: float`
    - `contains(p: Vector3) -> bool`
  - `Dragon` (CharacterBody3D, group `hurtable`):
    - signals `hp_changed(hp: int, max_hp: int)`, `attack_named(name: String)`, `died`
    - fields `hp`, `phase`, and `state: StringName` (one of `idle, telegraph, attack, recover, stagger, roar, dead`)
    - `on_hit(dmg, from)` applies the ×1.2 multiplier in recover and ×1.5 in stagger
    - `choose_attack() -> Dictionary` returns `{kind: 0|1, target: Node3D, aim: 0|1|2}`. In milestone 1 it alternates bite and fire with random aim. The brain bridge replaces it in milestone 2.
    - A `force_attack(kind: int)` hook for tests.

- [ ] **Step 1:** Write the tests:
  - `test_cone_contains`: a cone of radius 17 and angle 0.95 facing +Z contains (0, 0, 10), but not (0, 0, -2) or (9, 0, 5).
  - `test_circle_contains`: a circle of radius 3.4 contains a point 3.3 m away and not one 3.5 m away.
  - `test_attack_then_recover_then_idle`: `force_attack(0)` passes through `telegraph`, `attack`, `recover` and `idle`; recover lasts 1.5 s (±1 frame) in phase 1.
  - `test_recover_multiplier`: 100 damage in recover lowers hp by 120.
  - `test_phase_change_at_66`: damage down to 2100 hp sets phase 2 and the state `roar`.
  - `test_bite_hits_player_in_circle`: a player 2 m from the bite spot is hit once, for 30, when the windup ends.
  - `test_stalks_into_range`: with the player 15 m away, the dragon's body edge is within 2.5 m after 5 s.
- [ ] **Step 2:** Run the tests. Expected: FAIL.
- [ ] **Step 3:** Implement the dragon:
  - Model fit to 9.5 m tall; dark and ember recolor; glowing eyes as emissive material plus one OmniLight3D.
  - Hurtboxes: body capsule radius 3.6, head sphere, tail capsule. Each forwards to `on_hit`.
  - The stalk, telegraph, attack and recover loop as specified, with the fire cone sweeping ±0.35 rad/s during the breath.
  - The fire visual: a GPUParticles3D cone from the `Nose_end` bone, or `Head` if `Nose_end` is missing.
- [ ] **Step 4:** Run the tests. Expected: all PASS.
- [ ] **Step 5:** Commit: `godot: dragon with bite and fire, telegraphs, recover window`

### Task 5: Arena, HUD, game feel, flow

**Files:**
- Create: `godot/world/arena.tscn` (lava floor shader, pillar ring, wall ring, braziers, bones, giant ribcages and skull, a WorldEnvironment with fog, glow and an ember sky, one DirectionalLight3D with shadows), `godot/ui/hud.tscn` + `hud.gd`, `godot/ui/screens.tscn` + `screens.gd` (title, pause, fallen, victory), `godot/main.tscn` + `main.gd`, `godot/fx/feel.gd` (autoload: `hitstop(t: float)`, `shake(k: float)`, `number(pos: Vector3, text: String, kind: StringName)`)
- Test: `godot/tests/test_smoke_main.gd`

**Interfaces:**
- Consumes: `Player` and `CamRig` (Task 3), `Dragon` and `Telegraph` (Task 4).
- Produces: a `main.tscn` flow of `title → fight → (fallen | victory) → retry`, and a test hook `Main.script_input(frame: int, action: StringName)`.

- [ ] **Step 1:** Write the tests:
  - `smoke_main`: run `main.tscn` for 900 physics frames, pressing `attack_light` every 9 frames and `roll` every 120. Assert no script errors, that the dragon's hp dropped by at least 200, and that the state is not stuck (the player's state changed at least 20 times).
  - `smoke_low_fps`: the same run with `Engine.physics_ticks_per_second = 60` and `--fixed-fps 10`. Game time per real second is about 1.0 (±0.1).
- [ ] **Step 2:** Run the tests. Expected: FAIL.
- [ ] **Step 3:** Build the arena, the HUD (player hp, stamina with a flash on `stamina_refused`, flask count, a boss bar with phase notches showing the attack name or `OPENING — STRIKE` during recover, and an ability bar with the key labels), the screens, and feel:
  - hitstop: 0.06 s light, 0.11 s heavy
  - shake on hits and slams
  - floating damage numbers
- [ ] **Step 4:** Run the tests. Expected: all PASS.
- [ ] **Step 5:** Commit: `godot: arena, HUD, screens, game feel`

### Task 6: Web export and deploy to /next/

**Files:**
- Create: `godot/export_presets.cfg` (preset "Web", single-threaded, VRAM compression for desktop, export path `godot/export/web/index.html`, custom HTML shell `godot/web_shell.html` with dark loading screen and the title "Cinis Discens — The Ash That Learns")
- Modify: `README.md` (one line under Play: "Godot rebuild preview: https://swapnil-ghosh06.github.io/ARCIIMAGE/next/")

**Interfaces:**
- Consumes: `main.tscn` (Task 5).

- [ ] **Step 1:** Write the browser smoke test `pt/godot.mjs` in the scratchpad. It loads the export from a local static server, waits for the Godot canvas, presses Enter, holds W and presses J for 10 s. It asserts no page errors, and that the canvas is non-black (sampled pixels).
- [ ] **Step 2:** Run it against the not-yet-built export. Expected: FAIL (404).
- [ ] **Step 3:** Export with `godot --headless --path godot --export-release "Web" export/web/index.html`, then serve `godot/export/web` locally.
- [ ] **Step 4:** Run the smoke test. Expected: PASS. Also check `gzip -c *.wasm *.pck | wc -c` is under 15 MB.
- [ ] **Step 5:** Commit the preset, the shell and the README line. **Deploy needs the owner's OK:** rebuild gh-pages as the current `web/dist` plus `next/` containing the Godot export, then force-push. Verify that https://swapnil-ghosh06.github.io/ARCIIMAGE/next/ serves the new build and that the root still serves the Three.js game.
