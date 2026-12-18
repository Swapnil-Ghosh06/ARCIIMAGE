# GSoC & Open-Source Contribution Plan

> **Important:** Check [summerofcode.withgoogle.com](https://summerofcode.withgoogle.com) for the official **2027 accepted organizations list and timeline/dates**. Do not assume past years' dates or org participation apply.

## Relevant Open-Source Projects

| Project | Language | Why It Fits ARCIIMAGE | How to Find `good first issue` Items |
| --- | --- | --- | --- |
| **Bevy** | Rust | Modern ECS game engine; relevant to simulation loops, input handling, and game AI architecture. | Search `github.com/bevyengine/bevy/issues` with labels `D-Good-First-Issue` and `C-Docs` or `A-ECS` / `A-Animation`. |
| **Burn** | Rust | Pure-Rust deep learning framework with WebGPU/WASM targets; directly adjacent to on-device MLP training and inference. | Search `github.com/tracel-ai/burn/issues` with label `good first issue` or `help wanted` (docs, small tensor ops, backend tests). |
| **wasm-bindgen** | Rust | Core Rust-to-WASM/JS interop layer used for browser deployments like ARCIIMAGE. | Search `github.com/rustwasm/wasm-bindgen/issues` with label `good first issue` or `help wanted` (small binding fixes, docs, test cases). |
| **Three.js** | JavaScript / TypeScript | Renderer used by ARCIIMAGE's frontend; good for sharpening WebGL/rendering and example contributions. | Search `github.com/mrdoob/three.js/issues` with label `Good First Issue` or `Enhancement` / `Documentation`. |

### Quick Habit for Picking Issues
1. Start with **documentation, tests, or small reproducible bugs** to learn the review style.
2. Check that the issue has **no open PR already linked** and recent maintainer activity.
3. Keep PRs small, focused, and easy to review.

---

## Weekly Schedule (10 Hours / Week)

- **ARCIIMAGE (~6 hours/week)**
  - **2 h** — Core `mirror` / gameplay polish, bug fixes, or evaluation updates.
  - **2 h** — Benchmarks, human dataset collection, and analysis (`BENCHMARKS.md` updates once real data arrives).
  - **2 h** — Demo polish, docs, or small frontend/UX improvements.
- **Upstream Open-Source PRs (~4 hours/week)**
  - **1 h** — Triage issues across Bevy, Burn, `wasm-bindgen`, and Three.js; read codebase context for 1 target issue.
  - **2.5 h** — Implement a small fix/test/doc improvement and verify locally.
  - **0.5 h** — Respond to code review feedback and keep PRs moving.

---

## Before Applications Open

1. Confirm which orgs are officially accepted for **GSoC 2027** on `summerofcode.withgoogle.com`.
2. Double down on the 1–2 orgs where you already have merged PRs and active maintainer rapport.
3. Use ARCIIMAGE + `mirror` as a concrete portfolio example of Rust/WASM ML engineering.
