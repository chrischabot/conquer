# Project Conquer

Project Conquer is a real-time strategy game for Godot 4, written in GDScript. You build a base, harvest credits and fight on generated maps against a skirmish AI, through a six-mission campaign, or with up to three other people over a LAN. It is for anyone who wants to play or mod a game in the Command & Conquer tradition, and for Godot developers who want a working example of a simulation deterministic enough for lockstep multiplayer.

That determinism is the reason the project exists. Sending frequent state updates for a large RTS army can be expensive, so lockstep games send the players' commands and have every machine compute the match from them. This works only if every machine arrives at exactly the same answer, and a single rounding difference can split one match into two. Floats, wall clocks and loosely ordered loops therefore have to stay out of the game logic, along with the `Vector3` maths and physics nodes that Godot games normally lean on. Project Conquer began as a spike to prove this could be done in Godot, then grew into a playable game, taking its design lessons and much of its balance model from the source code Electronic Arts released for Command & Conquer.

![A skirmish on a generated swamp map under fog of war, with the construction sidebar, support-power bar and radar minimap](docs/screenshots/polish_check_swamp.png)

*A skirmish on a generated swamp map. This is a headless capture on a software renderer, which is why the HUD's FPS counter reads so low.*

## How it works

Gameplay lives in a simulation kept separate from rendering. `SimulationServer` advances in fixed ticks at 30 Hz, and the code under `sim/` and `core/` works in integers and 16.16 fixed-point, takes random numbers from a seeded xorshift generator and visits entities and commands in a defined order. The Godot scene in `presentation/` steps that simulation and draws the results, but once a match is running it can only change the game by queueing commands, so frame rate and animation have no way to alter the outcome. The state also reduces to a CRC32 fingerprint, which lets two copies of a match be compared directly.

The simulation is designed to reproduce a match from the same game build, seed, setup and tick-stamped command stream. Multiplayer, replays and saves use that contract, with CRC tests checking repeat runs:

- **Multiplayer** is host-relayed lockstep over ENet. A player's command is stamped to run a few ticks in the future, the host gathers commands into one bundle per tick and broadcasts it, and a peer may step a tick only once it holds that tick's bundle. The delay adapts to the measured round-trip time, between 2 and 12 ticks. Peers report their state CRC once a second, so a divergence stops the match with an OUT OF SYNC message instead of letting it continue as two different games.
- **Replays and saves** are the same artifact: the seeds, match options and command stream. The skirmish AI runs inside the simulation, so its decisions aren't recorded at all and playback simply recomputes them. Loading a quick-save rebuilds the world and re-simulates up to the saved tick.
- **Late joins and reconnects** use a full state snapshot, so a long match doesn't have to be re-simulated from the start. `StateSnapshot` captures entities and their module state, AI brains, projectiles, fog layers and mission state as JSON-safe data, splitting the 64-bit RNG state into two 32-bit halves because a JSON round trip only preserves 53 bits of an integer. The host sends a joining peer that snapshot and the command bundles from that tick onward, and a dropped player can rejoin in a vacant seat.

## What's in the game

- **Skirmish** against one to three AI opponents in a free-for-all, or 2v2 with an AI ally, at four difficulty levels and with balanced, rusher or turtle personalities.
- **Generated maps** in four biomes and four sizes, reproducible from a seed, with terraced elevation, ramps and water.
- **Base building and economy** in the Command & Conquer mould: a construction sidebar, harvesters and refineries, a power grid that throttles production when it runs short, three tech tiers and researchable upgrades.
- **Infantry, vehicles, aircraft and ships**, including submarines and transports, along with neutral outposts that infantry can garrison and six support powers, from a radar scan up to an orbital-strike superweapon.
- **A six-mission campaign** running from the Boot Camp tutorial to a Brutal-AI finale, driven by a deterministic mission script engine.
- **Two optional factions**, Vanguard Combine and Crimson Pact, defined as data through stat multipliers, restricted rosters and signature powers.
- **LAN play** for up to four people, with an optional 1+2 vs 3+4 team pairing, spectators and in-game chat.
- **Data mods** that change stats or add whole units without recompiling, and a German translation alongside the English.

## Getting started

You need [Godot 4.3](https://godotengine.org/download/archive/4.3-stable/) available as `godot` on your `PATH`, along with `bash`, `curl` and `unzip`. The project uses Godot's Forward+ renderer, which expects a GPU with Vulkan support. There are no prebuilt downloads, so the game runs from source.

```bash
git clone https://github.com/chrischabot/conquer.git
cd conquer
bash scripts/fetch_starter_assets.sh   # downloads the starter models, textures and audio
bash ci/run_headless.sh                # builds Godot's caches, then runs the test suite
godot --path .
```

The test run is there for more than the tests. A fresh checkout has no `.godot/` cache, so Godot cannot resolve the project's `class_name` globals and has imported none of the assets. `ci/run_headless.sh` builds both before it starts the suite, which is why the first run takes a few minutes, and opening the project once in the Godot editor would build them too. Fetch the assets first, because the script skips its import phase once `.godot/imported/` exists; if you fetched them afterwards, delete `.godot/` and run the script again. The fetcher ends by listing optional manual downloads, which the game doesn't use, so you can ignore them.

The last command opens the lobby, where you choose a skirmish, a campaign mission, a LAN game or a saved game and set the map, opponents and options.

### Controls

| Input | Effect |
|---|---|
| Left click or drag, Shift to add | Select units |
| Right click | Move, or act on the target: garrison an outpost, board a transport, send harvesters to a field, set a factory's rally point |
| A or P + right click | Attack-move, or patrol to that point |
| Shift + right click | Queue a waypoint |
| H / G | Stop / cycle stance: aggressive, hold position, hold fire |
| Ctrl + 1–9, then 1–9 | Assign and recall control groups |
| F / Home | Select the whole army / centre on your base |
| Space | Jump to the last base-under-attack alert |
| T, then I J K L | Steer a selected unit directly |
| WASD or arrows, Q / E, mouse wheel | Pan, rotate, zoom |
| F5 / Esc | Quick-save / pause menu |
| Enter | Chat in network matches |
| V | Cycle the observer's perspective as a spectator |

The sidebar on the right queues and places structures, and selecting a structure or MCV opens the left panel for production, research, repair, selling and deployment. The support-power bar fires a charged power: click it, then click the ground. Stop, stance, select army, centre on base and direct control can be rebound from the lobby's OPTIONS panel.

### Launching without the lobby

Setting any of these variables skips the lobby and starts the game directly, which is how you reproduce a map, jump to a mission or watch a replay:

```bash
PC_MAP_SEED=1234 PC_MAP_BIOME=desert PC_AI_DIFFICULTY=hard godot --path .
PC_CAMPAIGN=m0_bootcamp godot --path .
PC_REPLAY='user://replays/match_<timestamp>.json' godot --path .
```

| Variable | Values |
|---|---|
| `PC_MAP_SEED` | Integer seed |
| `PC_MAP_BIOME` | `plains`, `mountainous`, `swamp`, `desert` |
| `PC_MAP_SIZE` | `small`, `medium`, `large`, `xlarge`, or 64–512 cells |
| `PC_MAP_PLAYERS` | Spawn layout, 2–8 |
| `PC_OPPONENTS`, `PC_TEAM` | 1–3 AI opponents; `PC_TEAM=1` for 2v2 with an AI ally |
| `PC_AI_DIFFICULTY` | `easy`, `normal`, `hard`, `brutal` |
| `PC_AI_PERSONALITY` | `balanced`, `rusher`, `turtle` |
| `PC_FACTION`, `PC_AI_FACTION` | `vanguard`, `crimson` |
| `PC_START_CREDITS` | 500–50000 |
| `PC_CRATES`, `PC_SHROUD_REGROWTH` | `1` to enable |
| `PC_CAMPAIGN` | `m0_bootcamp`, `m1_foothold`, `m2_counterstrike`, `m3_hammerfall`, `m4_tidal`, `m5_endgame` |
| `PC_NET_HOST`, `PC_NET_JOIN` | Host on a port, or join `ip[:port]`, for a two-player match; the default port is 38473. Use the lobby for more players |
| `PC_REPLAY`, `PC_LOAD`, `PC_LOAD_SNAPSHOT` | Path to a replay, quick-save or snapshot autosave |

Replays go to `user://replays/` and quick-saves to `user://saves/`, and single-player skirmishes also write `user://saves/autosave_snapshot.json`. On Linux, `user://` is `~/.local/share/godot/app_userdata/Project Conquer/`.

## Modding

A mod is a folder under `mods/` or `user://mods/` with a `mod.json` that overrides stats such as cost, health, speed and weapon values. It can also carry a `templates/` folder of `.tres` resources that replace a unit or add a new one. The lobby's MODS panel turns discovered mods on and off, and every peer in a LAN match must run the same set or the CRC check will report the match out of sync. [mods/README.md](mods/README.md) documents the format, and `mods/sample_balance_mod` is a small example, disabled by default.

## Technical details

- **Maps.** The generator lays out a symmetric ring of spawns joined by a lane graph, raises terraced elevation from domain-warped noise and carves ramps and fords along every lane, then validates reachability, buildable area and resource fairness, rerolling the seed if a map fails. Because every stage that affects gameplay uses integer-only noise, the host of a network match sends only the seed and options and each peer builds the terrain itself, with the map's CRC folded into the state CRC so that a mismatch is caught like any other divergence.
- **Skirmish AI.** Each AI player runs inside the simulation with rule-based managers for construction, economy, production, research, scouting, defence and attack. It uses no random numbers and issues orders through the same paths as a human player's commands, and under fog of war it attacks only structures it has explored. Personalities are data presets, and difficulty changes its pacing, wave sizes and army cap, with Brutal also doubling its income.
- **Pathfinding.** Ground units request paths from a budgeted grid A* over the map's passability grid, group orders of eight or more share a single flow field, and ships use their own water-only grid.
- **Balance.** The damage matrix and formula follow Tiberian Dawn's `Modify_Damage`, build time equals cost as in its `Time_To_Build`, and harvester economics, refunds and repair values draw on Red Alert's `RULES.CPP`. The power penalty is a deliberate departure: a shortage slows production by at most 4×, softened from a 16× worst case. These numbers live in `sim/balance.gd` and `sim/templates.gd`, so rebalancing the game means editing those two files.

## Development

| Path | Contents |
|---|---|
| `core/` | Fixed-point maths, deterministic RNG and noise, CRC32 |
| `sim/` | Entities and modules, balance, AI, map generation, pathfinding, lockstep, replays, snapshots and mission scripting |
| `data/` | Typed resource definitions such as `UnitTemplate` and `WeaponDef` |
| `presentation/` | The game scene, HUD, lobby, terrain rendering, effects and audio |
| `tests/` | The headless test suite |

Code under `sim/` and `core/` has to keep the rules described above: no `float`, no Godot physics or `Vector2`/`Vector3`, no wall-clock time, and all randomness from `DetRng`. Iteration order is part of the contract, so entities run in spawn order, modules in template order and commands sorted by `(type, sort_id)`, and production writes to `sim.pending_spawns` rather than spawning mid-loop.

`bash ci/run_headless.sh` runs the 46 suites and exits with their result, and it honours a `GODOT` variable if your binary isn't on the `PATH`. About half of the suites compare state CRCs directly, running a scenario twice or across a save, a snapshot or a network link and requiring the same fingerprint at the end. The longest is a pair of 6,000-tick AI-vs-AI matches that must finish bit-identical.

Source comments cite numbered parts of a design proposal (`Part 13`, `CnC_Godot_Proposal/`), which isn't published in this repository.

## Current limits

Network play is a direct connection over ENet with no matchmaking, and because the host relays every command, a match can't outlive it. The determinism tests compare runs on one machine, so matches between different platforms are the least-tested path. The art is assembled from CC0 kits with procedural rather than skeletal animation, and there's no bundled soundtrack or full announcer voice set, although the music player picks up any `.ogg` files you drop into `art/music/` or `user://music/`.

## Project background

- [Conquer project overview](https://chabot.dev/projects/#conquer) on Chris Chabot’s site.

## Credits and licence

Project Conquer's code is released under the [MIT License](LICENSE).

The design draws on the source code Electronic Arts released for [Tiberian Dawn](https://github.com/electronicarts/CnC_Tiberian_Dawn) and [Red Alert](https://github.com/electronicarts/CnC_Red_Alert), which supply much of the balance data, and for [Generals and Zero Hour](https://github.com/electronicarts/CnC_Generals_Zero_Hour), whose SAGE engine informed the entity-and-module structure, command-delay lockstep and mission scripting. EA distributes those reference repositories under GPLv3 with additional terms, separately from this repository's MIT declaration. None of the game's art or audio comes from those games.

Models and sounds come from [Kenney](https://kenney.nl) and textures from [Poly Haven](https://polyhaven.com), all under CC0, and the fetcher downloads them rather than the repository committing them. The Orbitron font in `art/fonts/` was designed by Matt McInerney and carries Copyright 2018 The Orbitron Project Authors. It is distributed under the [SIL Open Font License 1.1](https://github.com/google/fonts/blob/main/ofl/orbitron/OFL.txt). The game runs on the MIT-licensed [Godot Engine](https://godotengine.org). [ATTRIBUTIONS.md](ATTRIBUTIONS.md) has the full list.
