# Attributions

This file credits every third-party asset bundled with Project Conquer. It is the canonical record demanded by CC-BY / CC-BY-SA / OFL licenses, and a courtesy record for CC0 assets that don't strictly require credit.

The file follows the recipe in `../CnC_Godot_Proposal/04_Asset_Catalog.md` §11d.

> **Current state:** the project ships **no assets in the repository itself**. All third-party content is downloaded by `scripts/fetch_starter_assets.sh` into the gitignored `art/` tree. Re-running the fetcher reproduces the exact set listed below.

---

## A. Attribution-required assets (CC-BY, CC-BY-SA, OFL, etc.)

### Fonts (SIL OFL 1.1)

- **Orbitron** (variable font) by *Matt McInerney, Pablo Impallari, Rodrigo Fuenzalida, Brenda Gallo* — <https://fonts.google.com/specimen/Orbitron> — License: SIL OFL 1.1
  Source file: `https://raw.githubusercontent.com/google/fonts/main/ofl/orbitron/Orbitron%5Bwght%5D.ttf`
  Used as: `ProjectConquer/art/fonts/Orbitron-VariableFont_wght.ttf`
  Used in: `presentation/hud.gd` (TICK / FPS / SELECTED labels and bottom controls reminder)

---

## B. CC0 / public-domain assets (no attribution required, listed for courtesy and traceability)

### Kenney (kenney.nl) — all CC0

| Pack | Used as | In live demo? |
|---|---|---|
| **Tower Defense Kit (v2.1)** | `art/kenney/tower-defense-kit/` | ✅ Structures, defensive turrets, gun-carrying vehicle chassis and aircraft models |
| **Particle Pack (v1.0)** | `art/kenney/particle-pack/` | ✅ Muzzle flashes, explosions, smoke, sparks, scorch decals, rank stars (billboard textures) |
| **Car Kit (v3.1)** | `art/kenney/car-kit/` | ✅ Harvester (tractor-shovel), MCV (delivery truck), scout (race-future), wreck props |
| **Mini Characters (v1.0)** | `art/kenney/mini-characters/` | ✅ All infantry unit models |
| **Modular Space Kit (v1.0)** | `art/kenney/modular-space-kit/` | Available for future base variety |
| **Nature Kit (v1.0)** | `art/kenney/nature-kit/` | ✅ Trees, rocks, bushes and other map props |
| **Game Icons (v1.0)** | `art/kenney/game-icons/` | Available for future HUD button icons |
| **Impact Sounds (v1.0)** | `art/kenney/impact-sounds/` | ✅ Impact hits and building placement thuds |
| **Voiceover Pack (v1.0)** | `art/kenney/voiceover-pack/` | ✅ Unit acknowledgements, victory/defeat stings, objective callouts |
| **UI Audio (v1.0)** | `art/kenney/ui-audio/` | ✅ HUD clicks and objective pings |
| **Sci-fi Sounds (v1.0)** | `art/kenney/sci-fi-sounds/` | ✅ Weapon reports and explosions |

All Kenney packs ship a per-pack `License.txt`. Kenney's licensing statement is *"Support by crediting 'Kenney' or 'www.kenney.nl' (this is not a requirement)"*. We have chosen to credit by default.

### Poly Haven (polyhaven.com) — all CC0, by Rob Tuytel

Each entry is a PBR set at 2K JPG: diffuse + nor_gl (OpenGL convention) + roughness + ao.

| Texture | Used as | In live demo? |
|---|---|---|
| **Aerial Grass Rock** | `art/polyhaven/aerial_grass_rock/` | ✅ Plains/mountain/swamp biome splat layers |
| **Aerial Sand** | `art/polyhaven/aerial_sand/` | ✅ Desert biome base layer and accents |
| **Aerial Mud 1** | `art/polyhaven/aerial_mud_1/` | ✅ Marsh/rough ground splat layer |
| **Aerial Rocks 02** | `art/polyhaven/aerial_rocks_02/` | ✅ Cliff and scree splat layer |
| **Aerial Asphalt 01** | `art/polyhaven/aerial_asphalt_01/` | Reserved for road overlays |

Poly Haven asks every API/CDN client to send a unique `User-Agent`; our fetcher (`scripts/fetch_starter_assets.sh`) does so per their ToS.

---

## C. Code dependencies (separate from art)

- **Godot Engine 4.x** — <https://godotengine.org> — License: MIT
- *(further runtime dependencies added here as the project grows)*

---

## D. How to update this file

Add a line under §A or §B as soon as an asset is committed to the fetcher (or imported manually). The CI runner in Phase 5 will eventually scan `art/` and fail the build if any non-CC0 file lacks an attribution entry.