# Cinis Discens in Godot: design

Date: 2026-12-19. Status: draft, waiting for approval.

## Why

The Three.js version is built entirely by hand: movement, collision, animation blending, enemy steering and level layout are all custom code. Every new mechanic means writing engine code first. The owner played it and found it choppy, flat and empty. Plan A (live as commit 74be035) fixed the worst bugs. The rebuild moves the game onto a real engine, Godot 4.8, so mechanics and world-building get engine tools instead of custom code:

- physics bodies and collision shapes
- animation state machines with blending
- navigation meshes for enemy pathfinding
- a visual scene editor for building the world

**What success looks like:** combat feels responsive, attacks visibly connect, the world feels full, and it runs smoothly on a MacBook trackpad in Chrome. It is still free, has no server, is hosted statically, and the dragon still learns through the Rust model.

## Goals

- The same game (squad, haunted road, skeletons, Varekhal), rebuilt with engine physics, animation trees and navigation.
- The Rust dragon brain (`crates/sim` DragonBrain via `crates/web`) stays the source of the dragon's decisions, and its save format stays compatible.
- A web export on GitHub Pages, playable on a Mac trackpad with keyboard alternatives for every action.
- A world the owner can keep building in the Godot editor without writing code.

## Non-goals

- Desktop or mobile builds.
- Multiplayer.
- New ML work. The learning-curve benchmark is a separate task, after this.
- New art. The CC0 KayKit and Quaternius models are reused as they are.

## Anti-goals (failure even if it works)

- Looking more childish than now.
- A long load on a normal connection (budget: under 15 MB gzipped).
- Losing the "the dragon learns you" core.
- Replacing the live Three.js version before the Godot version is better.

## Constraints

- **Web exports in Godot 4 use the Compatibility renderer (WebGL 2).** Forward+ effects such as SDFGI and volumetric fog are not available on the web. Glow, fog, shadows and particles are. **The visual jump comes from better animation, lighting setup and level design, not from the renderer.**
- GitHub Pages cannot send the cross-origin isolation headers that threaded web exports need, so the export is **single-threaded**.
- The token lacks the `workflow` scope, so builds are exported locally and pushed to `gh-pages`, as now.
- Budget: about 10 hours a week of the owner's time. Claude does the building.

## Approaches considered

1. **Godot 4.8 on the owner's Mac, web export (picked).** It has the visual editor, physics, AnimationTree and NavigationRegion3D. The brain is reached through `JavaScriptBridge`. Cost: about 150 MB installed locally, and a larger download for players.
2. **Bevy (Rust).** All Rust and editable in Codespaces, but no visual editor, so the empty-world problem stays. Rejected by the owner.
3. **Keep Three.js and add libraries** (a physics engine and a navmesh library). This is the cheapest option, but it still leaves no editor and keeps hand-built tooling. Already done as plan A.

## Architecture (the decided parts)

- **Location:** `godot/` in this repo, as a new Godot project. `web/` (Three.js) stays live until the Godot version replaces it. The Godot build deploys to `/next/` on gh-pages first.
- **Scenes:** `main.tscn` (game flow and HUD), `world/road.tscn`, `world/lair.tscn`, `actors/player.tscn`, `actors/companion.tscn`, `actors/skeleton.tscn`, `actors/dragon.tscn`, and `fx/telegraph.tscn`.
- **Player:** a CharacterBody3D, a SpringArm3D camera with lock-on, and an AnimationTree state machine (locomotion blend space, a 3-hit combo, whirlwind, roll with i-frames, guard, flask). Hitboxes are Area3D shapes enabled only during the active frames of a swing, so a hit lands exactly when the blade is out.
- **Dragon:** a CharacterBody3D with a big capsule hurtbox plus head and tail hurtboxes. A state machine runs stalk → telegraph → attack → recover. The five attacks are ported with the same timings as now, and the recover window stays.
- **Enemies and companions:** NavigationAgent3D on a baked navmesh. Same roles as now: brute, healer, ranger.
- **Brain bridge:** the custom HTML shell loads `arcii_web.js` and exposes `window.arcii` with the same calls as today: `decide`, `reward`, `observe_*`, `end_attempt`, `journal`, `save` and `load`. GDScript reaches it through `JavaScriptBridge.get_interface("arcii")`. When running in the editor (no browser), a small GDScript fallback picks attacks at random, so the game can be tested in the editor. Saves use the same localStorage key, so the dragon keeps what it learned.
- **Input:** an Input Map with keyboard (WASD, J/K, Space, Q, F, Tab, E), mouse, trackpad two-finger swipe for the camera, and gamepad.
- **Look:** dark fantasy, ember palette, fog, glow, real-time shadows from one directional light, and a few point lights. Lantern and candle light is faked with emissive materials and light-cookie decals.

## Milestones

1. **Arena slice.** Player controller, camera and lock-on, combat feel (hitstop, shake, numbers), and the dragon with bite and fire. Exported and deployed to `/next/`. The owner plays it and judges the feel before anything else is built.
2. **The full boss.** All five attacks, phases, the brain bridge, companions, the journal screen and save compatibility.
3. **The road.** Road and graveyard built in the editor, skeletons with navmesh, shrines, story subtitles and the boss intro. If it beats the Three.js version, the main URL switches to it.

## Left to the builder

The exact animation-blending parameters, the HUD layout details (same information as now), the particle look, and the level layout within the constraints above.
