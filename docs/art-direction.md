# ARCIIMAGE — Art Direction ("Hall of Mirrors")

A **stylized dark-fantasy** look designed for fast visual readability in third-person sword combat and lightweight real-time rendering in Three.js. High contrast keeps fighters and attack telegraphs crisp against a moody, reflective arena.

---

## Color Palette

| Role | Swatch | Hex | Usage |
| --- | --- | --- | --- |
| Hall Void / Background | Abyssal Slate | `#0A0E17` | Scene background, far fog color, deep alcove shadows |
| Arena Stone Floor | Smoked Obsidian | `#181F2E` | Wet/polished stone slabs and circular combat ring |
| Architecture & Pillars | Weathered Basalt | `#263042` | Fluted columns, broken arches, perimeter mirror frames |
| Mirror Glass Surface | Quicksilver Mist | `#9BB8D3` | Tall hall mirrors, subtle floor inlays, reflection tint |
| Player Base Armor | Ash Iron | `#6C7686` | Player cuirass, greaves, and gauntlets |
| Player Accent / Cape | Aged Parchment | `#D6C7B2` | High-contrast cloth strip so player silhouette reads clearly |
| Player Steel | Honed Silver | `#C8D1DC` | Player blade edge and metallic glints |
| Warden Armor | Forged Charcoal | `#1E1B24` | Heavy boss plates that feel massive and grounded |
| Warden Trim | Tarnished Brass | `#A9844F` | Pauldrons, crown/helm crest, ornate hilt |
| Warden Telegraph / Ember | Cinder Amber | `#E88B3D` | Boss heavy-attack glow, eyes, and parry-window glint |
| Echo Core / Tint | Glacial Silver | `#6ED3F5` | Echo glass sheen, Fresnel rim, and faint trailing arcs |
| Parry / Mirror Crack | Pure Ice White | `#EBF7FF` | Hit-stop flash, parry sparks, breaking-the-mirror shards |

---

## Lighting Setup (Three.js)

Keep the rig light (3–4 active lights + environment map) so it holds 60 FPS in WebGL across laptops and integrated GPUs.

- **Key Light (`DirectionalLight`)**
  - Color: `#C7D8F2` (cool moonlit silver-blue), intensity: `2.2`
  - Position: angled high 3/4 behind-left of the arena (`[-8, 14, 10]`)
  - Casts soft PCF shadows (`PCFSoftShadowMap`, `2048×2048` tight frustum fitted to the arena ring).
- **Rim Light (`DirectionalLight`)**
  - Color: `#7EB6E8` (crisp icy rim) or `#4DA6C8` when facing the Echo, intensity: `1.4`
  - Position: low behind the opponent relative to the default camera (`[6, 6, -12]`)
  - Separates dark silhouettes (especially the Warden) cleanly from the background.
- **Fill / Ambient (`HemisphereLight`)**
  - Sky color: `#334466`, ground bounce color: `#111522`, intensity: `0.65`
  - Prevents shadows from crushing to pure black while keeping the mood somber.
- **Accent / Telegraph Lights (`PointLight`, small radius)**
  - One subtle cool light near the central mirror arch (`#5EBCE6`, intensity `1.2`, distance `14`) and optional pooled flash light for parry clangs (`#EBF7FF`) and Warden heavy telegraphs (`#E88B3D`).
- **Fog (`FogExp2`)**
  - Color: `#0A0E17`, density: `0.028–0.036`
  - Softly dissolves distant pillars and the upper ceiling into darkness so the combat ring stays the focal point.
- **Color Management & Post**
  - `ACESFilmicToneMapping` at exposure `1.0–1.15`.
  - Optional lightweight selective bloom (`threshold: 0.85`, `strength: 0.35`, `radius: 0.4`) solely for blade glints, parry sparks, Warden embers, and the Echo's rim.

---

## Character Materials

### Player
Grounded, matte-vs-metal contrast so the player always reads clearly against both dark stone and bright glass.
- **Armor plates (`MeshStandardMaterial`):** `color: #6C7686`, `metalness: 0.65`, `roughness: 0.42`.
- **Cloth / tunic / cape (`MeshStandardMaterial`):** `color: #D6C7B2`, `metalness: 0.0`, `roughness: 0.85` (bright matte value anchors camera tracking).
- **Blade (`MeshStandardMaterial`):** `color: #C8D1DC`, `metalness: 0.92`, `roughness: 0.18`.

### The Warden (Scripted Boss)
Heavy, imposing, slightly warmer than the hall so it commands focus immediately.
- **Main plate (`MeshStandardMaterial`):** `color: #1E1B24`, `metalness: 0.78`, `roughness: 0.34`.
- **Trim & hilt (`MeshStandardMaterial`):** `color: #A9844F`, `metalness: 0.88`, `roughness: 0.28`.
- **Visor eyes / telegraph veins (`MeshStandardMaterial`):** `color: #E88B3D`, `emissive: #E88B3D`, `emissiveIntensity: 1.8` (pulse higher during heavy-attack windup).
- **Blade (`MeshStandardMaterial`):** dark iron core (`#2C2E36`, `metalness: 0.85`, `roughness: 0.25`) with subtle brass fuller.

### The Echo (Glassy Mirror-Copy)
Shares the **exact player mesh and silhouette**, swapped to a glassy, spectral mirror treatment that stays readable during fast exchanges.
- **Body & armor (`MeshPhysicalMaterial`):**
  - `color: #9BB8D3`, `metalness: 0.25`, `roughness: 0.08`
  - `transmission: 0.65` (fallback if perf is tight: `transparent: true`, `opacity: 0.78`), `ior: 1.45`, `thickness: 0.6`
  - `envMapIntensity: 1.8`, `clearcoat: 1.0`, `clearcoatRoughness: 0.05`
  - `emissive: #1D4E66`, `emissiveIntensity: 0.45` (subtle inner sheen so it never vanishes into the dark hall).
- **Blade:** bright frosted silver (`#D6EEFF`, `metalness: 0.8`, `roughness: 0.12`, faint cyan emissive `#6ED3F5` at `0.35`) so incoming strikes are unmistakably readable.
- **Generation progression:** increase subtle emissive intensity or add thin procedural crack lines on the glass material from Generation 1 → 5, shattering into `#EBF7FF` triangular shards on defeat.
- **Performance fallback:** if `transmission` hurts frame rate on low-end GPUs (extra render pass), swap to `transparent: true`, `opacity: 0.8`, high `clearcoat`, and a Fresnel rim tint in a tiny `onBeforeCompile` shader patch.

---

## Arena Floor & Mirrors
- **Floor:** dark polished slab (`#181F2E`, `roughness: 0.22–0.32`, `metalness: 0.15`) using a subtle roughness map so specular streaks catch key light and attack flashes without needing full planar reflection passes everywhere.
- **Perimeter mirrors:** tall arched frames (`#263042`) inlaid with low-roughness silvered planes (`#9BB8D3`, `metalness: 0.95`, `roughness: 0.06`) driven by a single shared hall `PMREMGenerator` environment map.

---

## CC0 3D Asset Shortlist

**Links only; nothing has been downloaded.** All listed sources provide **CC0 1.0 (Public Domain)** assets.

| Source | Pack / Category | License | URL | Intended Use |
| --- | --- | --- | --- | --- |
| **Quaternius** | Animated Knight Pack | CC0 | https://quaternius.com/ | Rigged stylized knight base mesh + sword for Player and Echo silhouette |
| **Quaternius** | Modular Weapons Pack | CC0 | https://quaternius.com/ | Greatsword/longsword variants for Player and Warden boss |
| **Quaternius** | Ultimate Modular Ruins Pack | CC0 | https://quaternius.com/ | Broken pillars, arches, and stone props framing the Hall of Mirrors |
| **Quaternius** | Modular Dungeons Pack | CC0 | https://quaternius.com/ | Walls, stone slabs, and torch/brazier silhouettes |
| **Quaternius** | Universal Animation Library | CC0 | https://quaternius.com/ | Humanoid locomotion and melee combat clips |
| **Kenney** | Castle Kit | CC0 1.0 | https://kenney.nl/assets/castle-kit | Low-poly battlements, columns, and modular stone trim |
| **Kenney** | Mini Arena | CC0 1.0 | https://kenney.nl/assets/mini-arena | Compact circular arena layout, pillars, and props |
| **Kenney** | Mini Dungeon | CC0 1.0 | https://kenney.nl/assets/mini-dungeon | Low-poly dungeon props and architectural accents |
| **Poly Haven** | Stone Textures | CC0 | https://polyhaven.com/textures/stone | Roughness/normal maps for dark stone arena floor and pillars |
| **Poly Haven** | Interior Halls & Venues HDRIs | CC0 | https://polyhaven.com/hdris/interiors/halls_and_venues | Baked `PMREM` environment lighting for mirror and metal reflections |
| **Poly Haven** | 3D Models | CC0 | https://polyhaven.com/models | Optional hero props (check triangle count before bundling for web) |

### Selection Checklist
- Prefer **glTF / GLB** exports with low polygon counts and shared textures to keep GitHub Pages load times fast.
- Re-check the individual asset page's **CC0** badge before bundling any file into `web/`.
- Record exact asset filenames, download URLs, and optional credits in `docs/assets.md` once added.
