# Project Conquer

**Version 1.4** — a complete, deterministic Godot 4 RTS built on the design lessons of the four open-sourced Command & Conquer engines (see `../CnC_Godot_Proposal/`, Parts 1–21). What began as the Phase 0 determinism spike is now a playable game: random maps, a full base-building/economy/combat loop, a real skirmish AI (free-for-all or team play, with navies and garrisons of its own), naval warfare with submarines and transports, garrisonable neutral structures, a superweapon tier with a defensive counter, a six-mission campaign that opens with a tutorial, lockstep LAN multiplayer for up to four human players with replays and saves, factions, support powers, data mods with a mod manager, localization, and a released-RTS shell — persistent options and audio mixing, EVA-style alerts, command icons and portraits, tooltips, rebindable hotkeys, a career profile, post-game flow and match options — all running on a balance model mined directly from the original C&C source data (see `../CnC_Godot_Proposal/05_Balance_Model.md`).

![Project Conquer balance model + combat](../CnC_Godot_Proposal/diagrams/balance_combat_screenshot.png)

*Rendered headlessly via Xvfb + Mesa llvmpipe; on real hardware the same scene runs at 60–144 fps. The HUD shows the systems live: **K:3 L:0** (player 1 has destroyed three enemy units in the battle and lost none yet), **BUILD: 18** (production queues are full now that build time equals credit cost, exactly like Tiberian Dawn), and **PWR 255/240** — the base draws slightly more power than it generates, so its factories run at 3/4 speed, demonstrating the power-scaled production penalty inherited from the original engine. Economy ($3800), tech tier 3 and two completed upgrades are all running off the same deterministic sim.*

## What's in the box

### Verified foundations
- **Deterministic, fixed-point simulation core** (no floats anywhere in the sim).
- **Entity + module** architecture (SAGE-style composition over inheritance).
- **Typed Resource** data layer (`UnitTemplate` / `WeaponDef` / `ArmorDef` / `ModuleConfig`).
- **Per-tick CRC32** of game state for desync detection.
- Headless test suite (46 suites): fixed-point math, RNG, CRC, the Phase 0 determinism gate, the balance model, combat determinism, integer noise, map generation, pathfinding, fog of war, orders, victory, construction, flow fields, the skirmish AI, economy actions, projectiles and splash, replays, veterancy, advanced orders, advanced fog, MCV & movement follow-ups, advanced AI, lockstep multiplayer, three-peer lockstep, advanced networking, save/resume, mission scripting, the campaign, match statistics, factions, special powers & crates, the data-mod loader, full state-snapshot serialization, unit roles (medic/engineer/rearm), AI expansion & counter-composition, logistics (silos/walls/transports), naval warfare, advanced naval (submarines/naval transports), combat polish (gates/facing/line-of-fire/paradrop), garrisons, the superweapon, the 1.4 backlog features, team matches, multi-AI free-for-all determinism, and a 6 000-tick AI-vs-AI determinism soak.

### The balance model (new)

All gameplay numbers are derived from the original source data (Tiberian Dawn `CONST/UDATA/IDATA/BDATA/AADATA/COMBAT/FACTORY/TECHNO`, Red Alert `RULES.CPP`) and documented in `../CnC_Godot_Proposal/05_Balance_Model.md`:

| System | Model |
|---|---|
| **Damage** | Warhead × armor matrix (5 armor classes × 6 damage types, TD's exact fractions) + RA's MinDamage/MaxDamage clamps + per-player firepower/armor multipliers from upgrades. Implemented in `sim/balance.gd::modify_damage`. |
| **Unit stats** | TD-scale HP / cost / speed / sight / weapon stat lines for all 18 units and 14 buildings (`sim/templates.gd`), including air/ground targeting masks (the AA turret only shoots aircraft, tank cannons only ground). |
| **Production** | Build time = credit cost (TD `Time_To_Build`), at 30 Hz — a $600 Light Tank takes 20 s. Production progress scales with the player's power balance (full speed at 100% power, down to 4× slower when starved). |
| **Economy** | Harvesters gather 25-credit bails to a 28-bail / 700-credit full load (RA `BailCount`), then unload at the refinery over 2 s. Resource fields hold 3000 credits. |
| **Power** | TD's power table: Power Plant +100, Advanced Power +200, Refinery −30 net, defensive turrets −20, Artillery Turret −150. Drain > generation slows every factory you own. |
| **Tech & upgrades** | 3 tiers gating the roster + 6 researchable upgrades (Engines/Weapons/Armor × basic/advanced) composing ±25% multipliers into the damage/armor/speed pipeline. |

### Random map generation (new)

Every launch generates a fresh map through the deterministic pipeline designed in `../CnC_Godot_Proposal/06_Map_Generation.md` and implemented under `sim/mapgen/` + `core/det_noise.gd`:

![Generated mountainous map](../CnC_Godot_Proposal/diagrams/mapgen_mountainous_screenshot.png)
![Generated desert map](../CnC_Godot_Proposal/diagrams/mapgen_desert_screenshot.png)

*Two generated Small maps (fixed seeds, headless capture): mountainous with terraced plateaus, cliff faces and ramps carved along the lane graph; desert with mesas and open sand. Both show the per-biome splat texturing, scattered props/wrecks, the generated resource fields, the HUD minimap rendered from the map grid, and a battle running on top (kill counters live).*

- **Pipeline** (`sim/mapgen/map_generator.gd`): symmetric spawn ring + naturals + contested sites + lane graph → domain-warped fBm elevation (ridged blend per biome) terraced into discrete levels → water/marsh masks → ramps and fords carved along every lane → cliff classification → per-spawn main/natural resource fields plus contested fields (biome richness) → forest clumps, scattered props and rule-placed wreck/debris sites → validation (reachability with corridor repair, buildable area, resource-distance fairness) with seed rerolls.
- **Determinism**: all gameplay-affecting stages use integer-only `DetNoise` (hashed-lattice value noise / fBm) and `DetRng`; the resulting `MapData` has a CRC that is folded into the sim state CRC, so peers can verify they generated the identical map.
- **Data-driven biomes**: `sim/mapgen/biomes.gd` holds the four `MapBiomeDef` presets (elevation levels, ridged blend, water/rough coverage, foliage densities, resource richness, prop palettes); a new terrain type is a new preset, no generator changes.
- **Presentation** (`presentation/map_view.gd`): terraced heightmap mesh with smooth normals, `HeightMapShape3D` picking collider, splat-map shader over four Poly Haven CC0 PBR sets per biome, water plane, MultiMesh prop scattering (charred override for wrecks/debris), and a minimap texture for the HUD.
- **Demo controls** (environment variables): `PC_MAP_SEED` (reproduce a specific map), `PC_MAP_BIOME` (`plains` / `mountainous` / `swamp` / `desert`), `PC_MAP_SIZE` (`small` / `medium` / `large` / `xlarge` or a cell count), `PC_MAP_PLAYERS` (2–8 spawn layout), `PC_AI_DIFFICULTY` (`easy` / `normal` / `hard` / `brutal`), `PC_AI_PERSONALITY` (`balanced` / `rusher` / `turtle`), `PC_OPPONENTS` (1–3 AI opponents), `PC_TEAM` (`1` for the 2v2 team match), `PC_START_CREDITS` (starting credits), `PC_CRATES` / `PC_SHROUD_REGROWTH` (`1` to enable), `PC_FACTION` / `PC_AI_FACTION` (`vanguard` / `crimson`), `PC_CAMPAIGN` (`m1_foothold` / `m2_counterstrike` / `m3_hammerfall`), `PC_NET_HOST` / `PC_NET_JOIN` (lockstep 2-player match), `PC_REPLAY` (watch a saved replay), `PC_LOAD` (resume a quick-save), `PC_LOAD_SNAPSHOT` (instant-load a snapshot autosave). Unset, every launch picks a fresh seed and biome with a Normal balanced AI.

### The skirmish AI opponent (new)

Faction 2 in the demo is a real opponent (Part 12, `sim/ai/`): an `AIPlayer` brain runs inside the deterministic sim at a difficulty-set cadence, with construction (build list + spiral placement through its Construction Yard), economy (harvesters per refinery), production (per-factory composition rotations under an army cap), tech/upgrade, **scouting** (under fog it only attacks structures it has explored, and sends a cheap unit along a deterministic route until it finds the enemy), defense (sector threat map + interception) and attack managers (runtime squads that push waves at the weakest reachable enemy structures and **retreat when mauled**). Its strategic content is **data**: `AIPersonality` presets — balanced, rusher, turtle (`PC_AI_PERSONALITY`) — define the build list, unit mixes, upgrade order and pacing. Difficulty presets — Easy / Normal / Hard / **Brutal** (2× income cheat) via `PC_AI_DIFFICULTY` — change cadence, economy targets, wave size/frequency, army cap and tech/upgrade usage. Harvesters flee from armed raiders. Large group orders (the AI's waves and your own control groups of 8+) share a single **flow field** instead of issuing per-unit path requests.

![Skirmish AI demo](../CnC_Godot_Proposal/diagrams/skirmish_ai_screenshot.png)

*The AI-driven demo under fog of war: the construction sidebar on the right, the fogged minimap bottom-right, and the HUD scoreboard showing the Hard AI has already destroyed nine of the player's units (K:0 L:9) while its own base develops out of sight.*

### Lockstep multiplayer, replays and save/resume (new)

Phase 3 (Part 13, `sim/net/` + `presentation/main_menu.gd`): a **deterministic lockstep layer** — player commands are stamped with a run-ahead delay, the host folds them into per-tick bundles and broadcasts them, and every peer only advances a tick once it holds that tick's bundle, so all peers execute the identical command stream on the identical tick. The run-ahead **adapts to measured latency** (the host pings clients and renegotiates the delay), client command packets are **rate-limited**, peers exchange state CRCs every second (any mismatch flags **OUT OF SYNC**), and the HUD shows **WAITING FOR NETWORK** / **PLAYER DISCONNECTED** when the session stalls or a peer drops. The session runs over an abstract transport: an in-process loopback for the headless tests and **ENet** (UDP) for real matches.

Launching with no environment variables opens the **lobby**: pick Skirmish vs AI, Host, Join or **Spectate**, plus terrain, map size, seed, AI difficulty and personality, port and address. The host waits in the lobby until players connect and then starts the match; the first non-spectating joiner becomes the red faction and everyone else observes with full visibility. A peer that connects after the start — or reconnects after a drop — receives a **snapshot of the live simulation state** plus the most recent command bundles, restores it bit-identically and plays on in lockstep (no re-simulation of the match history). **Enter** opens the in-game chat in any network match. **Replays** (auto-saved each match, `PC_REPLAY=<path>` to watch) and **save/resume** (F5 quick-save, `PC_LOAD=<path>` to resume) are the same command-stream artifact, both reproduced bit-identically by re-simulation.

![Lobby / skirmish setup](../CnC_Godot_Proposal/diagrams/lobby_screenshot.png)

![Phase 3 demo](../CnC_Godot_Proposal/diagrams/phase3_demo_screenshot.png)

*Top: the lobby (skirmish setup) screen. Bottom: the demo at match start on a generated plains map — fog of war hides everything but the base, the radar minimap and construction sidebar are live, and the help bar lists the full order set (attack-move, patrol, queued waypoints, stances, quick-save).*

### Campaign missions and mission scripting (new)

Phase 4 (Part 14, `sim/scripting/` + `sim/campaign/`): a deterministic, CRC-covered **mission script engine** — rules of "when these conditions hold, run these actions" (11 conditions / 16 actions over counters, flags, tagged entity groups and objectives) evaluated inside the fixed tick — drives a **three-mission campaign vertical slice** on fixed-seed generated maps: *Foothold* (plains, scripted raider waves, destroy the outpost), *Counterstrike* (desert, Easy turtle AI, destroy the sensor array), *Hammerfall* (mountainous, Hard AI, level the enemy HQ). The HUD shows the objectives panel and mission messages; victory/defeat come from the script instead of the default skirmish rule; replays and quick-saves record the mission. Per-player **match statistics** (kills, losses, units/structures built, credits harvested) feed the end-of-match **score screen**. Pick "Campaign mission" in the lobby or set `PC_CAMPAIGN=m1_foothold` / `m2_counterstrike` / `m3_hammerfall`.

![Campaign mission 1](../CnC_Godot_Proposal/diagrams/campaign_screenshot.png)

*Mission 1 — Foothold: the objectives panel and briefing message bottom-left, the campaign title in the top bar, and the mission's fixed plains map under fog.*

### Factions, special powers, crates and data mods (new)

Phase 5 (Part 15, `sim/factions.gd` / `sim/special_powers.gd` / `sim/mod_loader.gd`):

- **Factions as data**: *Vanguard Combine* (0.92× speed, takes 0.85× damage, no Stealth/Commando, signature Artillery Barrage) vs *Crimson Pact* (1.15× speed, 1.05× damage, takes 1.10× damage, no Heavy Tank/Bomber/Artillery Turret, signature Radar Scan). Doctrine multipliers compose through the same pipeline as upgrades and veterancy; roster exclusions gate production and construction for humans and the AI alike. Pick factions in the lobby or via `PC_FACTION` / `PC_AI_FACTION`; no faction = the full roster, unchanged balance.
- **Special powers**: charge inside the sim while the required structure stands (Artillery Barrage at the Research Center, ≈2 min; Radar Scan at the HQ, ≈1 min), then fire at a target point as a normal lockstep command — the HUD button above the minimap shows the charge and enters targeting mode when ready.
- **Crates**: neutral pickups with deterministic rewards (+500 credits, full heal, or a veterancy rank-up), spawnable by mission scripts.
- **Data mods**: drop a `mod.json` under `mods/` or `user://mods/` to override unit/building stats (health, cost, speed, sight, tech tier, weapon damage/range/ROF) with no recompilation — see `mods/README.md`. Mod mismatches between LAN peers show up as lockstep desyncs.

![Faction skirmish with the Radar Scan power ready](../CnC_Godot_Proposal/diagrams/faction_powers_screenshot.png)

*A Crimson Pact player vs a Vanguard Combine Hard AI: the Radar Scan signature power is charged and READY above the minimap.*

### The 1.0 release pass (new)

Part 17 closes the gap between engine demo and game (full details in `../CnC_Godot_Proposal/17_Release_Polish_and_Backlog.md`):

- **Looks & feel** — the full Kenney CC0 model set (characters, work vehicles, gun chassis), positional weapon/explosion/impact audio, unit acknowledgement voices, victory/defeat stings and objective callouts, muzzle flashes, tracers, splash explosions, death blasts, scorch decals, construction dust, damage smoke, smooth unit facing, construction rise-in, in-world health bars and veterancy stars, an Esc pause/system menu with game-speed control, and minimap click-to-pan.
- **Mechanics backlog** — medics heal, engineers capture, elite units self-heal, aircraft carry ammo and rearm at the airfield, queued units can be cancelled for a refund, extra factories accelerate production, silos cap harvested credits, walls drag-place instantly, multiple Construction Yards work in parallel, and the Transport Helo loads/unloads infantry.
- **AI & fog backlog** — counter-composition production, expansion via MCV, TeamType-style attack team templates, optional shroud regrowth, and ghost silhouettes for buildings destroyed under fog.
- **Campaign & meta** — campaign progression with mission unlocks and briefing screens, the Air Strike support power, five crate reward types, periodic snapshot autosaves with instant `PC_LOAD_SNAPSHOT` loading, observer production read-outs and a long-run determinism soak suite.

![The 1.0 release build](../CnC_Godot_Proposal/diagrams/release_polish_screenshot.png)

### The 1.1 released-RTS shell (new)

Part 18 compares the 1.0 build against the shell conventions of released RTS titles and closes the gap (full details in `../CnC_Godot_Proposal/18_Released_RTS_Comparison_and_1.1.md`):

- **Options & audio** — a lobby OPTIONS panel with master/effects/voice/music volume sliders, fullscreen and camera pan speed, persisted to `user://settings.json`; SFX/Voice/Music audio buses created at runtime; a content-optional music player (drop CC0 OGG files into `art/music/` or `user://music/` for a soundtrack).
- **Alerts (the EVA layer)** — "unit ready" and "construction complete" voice cues, a **BASE UNDER ATTACK** alert with a timed banner, a flashing minimap ping and **Space** to jump to the attack, a one-shot low-power warning with a tinted PWR readout, and a "silos needed" tint on the credits readout.
- **Information & control** — stat tooltips (cost, build time, HP, damage, range, tech, power) on every construction, production and research button; **F** selects the army; **Home/Backspace** centres on the base; mixed selections show a per-type composition summary.
- **Shell flow** — PLAY AGAIN / MAIN MENU buttons on the score screen, and a "Load saved game" mode in the lobby with a newest-first save picker.
- **Skirmish breadth** — one to three AI opponents (free-for-all with gold and violet factions), starting credits ($2500/$5000/$10000), crates on/off and shroud regrowth on/off — all set in the lobby (or `PC_OPPONENTS` / `PC_START_CREDITS` / `PC_CRATES` / `PC_SHROUD_REGROWTH`) and recorded in replays and saves so they rebuild identical worlds.

![Three-faction free-for-all](../CnC_Godot_Proposal/diagrams/ffa_skirmish_screenshot.png)

*A 1.1 free-for-all on a generated Medium plains map: the human (blue) against two Normal AI factions (red and gold) with crates enabled.*

### The 1.2 gameplay depth pass (new)

Part 19 runs the released-RTS comparison again — this time against gameplay breadth — and closes it (full details in `../CnC_Godot_Proposal/19_Gameplay_Depth_and_1.2.md`):

- **Naval warfare** — the Shipyard is placed on water beside your base and builds Gunboats, Destroyers (the naval anti-air) and Missile Cruisers (long-range shore bombardment); vessels move through their own water-only path domain, fight through the normal combat/veterancy/fog systems, and are covered by lockstep, replays and state snapshots.
- **Combat & movement polish** — gates auto-open for your own and allied units and stay closed to enemies; tanks, artillery, vessels and defensive turrets must rotate onto their target before firing; ridges and cliffs block direct fire between ground units.
- **Paratroopers & the power bar** — a fourth support power drops a rifle squad anywhere on the map, and the HUD now shows a stacked support-power bar with the charge state of every available power.
- **Team matches** — "2v2 — you + AI ally vs 2 AIs" in the lobby (or `PC_TEAM=1`): shared vision, ally-aware AI and a team victory rule, recorded in replays and saves.
- **Shell completions** — command icons (the CC0 model preview renders) on every build/production button, rebindable hotkeys in the OPTIONS panel, a persistent career profile shown in the lobby, and a SAVE GAME button in the pause menu.

![2v2 team match](../CnC_Godot_Proposal/diagrams/team_match_screenshot.png)

*A 1.2 team match: the human (blue) and an AI ally (red) share vision against two AI enemies; the support-power bar charges above the minimap.*

### The 1.3 depth pass (new)

Part 20 runs the released-RTS comparison a third time — against late-game arsenal and single-player content — and closes it (full details in `../CnC_Godot_Proposal/20_Superweapons_Garrisons_and_1.3.md`):

- **The superweapon tier** — the tech-3 Uplink Center charges the Orbital Strike over four minutes; every player hears and sees the launch (alert banner, voice cue, minimap ping) before the strike levels the target area.
- **Garrisonable structures** — neutral Civilian Outposts dot every skirmish map: garrison them with infantry to claim them (the squad fires from inside), release the squad from the command panel, and lose everyone inside if the building falls.
- **Naval depth** — the Submarine stays invisible until an enemy Destroyer's sonar finds it, and the Naval Transport ferries infantry across water and lands them on the beach.
- **The six-mission campaign** — Boot Camp (tutorial), Foothold, Counterstrike, Hammerfall, Tidal Lock (the naval assault) and Endgame (the Brutal-AI finale with the Uplink Center online), with sequential unlocks and briefings.
- **Portraits & info** — selected units and structures show their preview-render portrait plus HP, damage, range and veterancy in the command panel.

![Mission 4 — Tidal Lock](../CnC_Godot_Proposal/diagrams/tidal_lock_screenshot.png)

*Mission 4 — Tidal Lock: the naval assault mission of the 1.3 campaign on its fixed swamp map.*

### The 1.4 backlog completion (new)

Part 21 works through the remaining post-release backlog and implements everything that does not require external content or infrastructure (full details and the explicit exclusions in `../CnC_Godot_Proposal/21_Backlog_Completion_and_1.4.md`):

- **The AI fights everywhere** — on water maps it raises a Shipyard and a small fleet from its personality's naval mix, and it claims nearby neutral Civilian Outposts with rifle squads.
- **Aegis Shield & countdowns** — a defensive support power halves damage for friendly units in an area for 15 seconds, and the HUD warns you (with a percentage) once an enemy Orbital Strike passes half charge.
- **Battlefield detail** — destroyed vehicles leave decaying husks, firing from high ground deals +25% damage, harvesters can be assigned to a specific resource field by right-clicking it, and the crates option keeps the map topped up over time.
- **Modding & localization** — `.tres` data packs can replace or add whole units, the lobby MODS panel enables/disables any discovered mod per user, and a localization layer ships with a German locale and a Language option.
- **Multi-human LAN** — up to four human players per LAN match with an optional 1+2 vs 3+4 team pairing; the host syncs all match options so every peer builds the identical world.

![A 1.4 skirmish](../CnC_Godot_Proposal/diagrams/v14_skirmish_screenshot.png)

### The presentation polish pass (new)

A final spit-and-polish sweep over everything on screen (Part 21 §5): matches open centred on your base, the camera supports screen-edge scrolling and shakes under heavy fire, units animate procedurally (infantry stride and sway, vehicles lean, helicopters and ships hover, weapons recoil, destroyed units tip over and sink while aircraft fall and buildings collapse), the terrain gets per-biome colour grading with macro variation, water animates, the shroud edge fades softly and covers the map rim, the support-power bar sits in a clean row at the bottom centre, selection rings pulse, and the standard starting bases are power-positive so the radar is live from the first second. All of it is presentation-only — the deterministic sim and its CRC gate are untouched.

### State snapshots, observers and direct control (new)

Phase 6 (Part 16, `sim/state_snapshot.gd`): **full sim-state serialization** — `StateSnapshot.capture()` turns the entire deterministic state (entities with module state, players, AI brains, projectiles, fog layers, pathfinder queue, mission state) into a JSON-safe dictionary, and `restore_into()` rebuilds it bit-identically: the restored sim matches the original CRC and keeps matching it tick after tick, proven with a Hard AI playing on both copies. Lockstep **late join / reconnect now uses snapshots**: the host sends its current state plus the recent bundles, so joining a long match no longer re-simulates the command history, and the bundle history is pruned to a bounded tail. **Observers** (spectators and replay viewers) get a live per-player stats panel (credits, power, army, structures, kills/losses, faction) and can press **V** to cycle between the all-seeing view and each player's exact fog-of-war perspective. **Direct control v1**: press **T** with a unit selected and steer it with **IJKL** — the steering is ordinary lockstep move commands, so it is automatically multiplayer-, replay- and save-safe.

### The playable demo

| Aspect | What's there |
|---|---|
| **Map** | **Randomly generated every launch** by the deterministic map generator (see "Random map generation" below): Small/Medium/Large/Extra-Large presets, four terrain types (plains / mountainous / swamp / desert), terraced elevation with cliffs and ramps, water, scattered foliage, rocks, wrecks and debris, fair per-spawn resource fields, and a HUD minimap. |
| **Factions** | Two to four — the player (blue) plus one to three AI opponents (red, gold, violet) in a free-for-all. Each `Player` registered on the sim with credits, tech level, power totals and a kill/loss scoreboard. |
| **Buildings (per faction)** | HQ · Power Plant ×2 · Refinery · Barracks · War Factory · Airfield · Research Centre · 2× Anti-Air Turret · 2× Anti-Vehicle Turret · 2× Silo. **14 building templates total** in the registry (also Advanced Power, Artillery Turret, Wall, Gate). |
| **Producible units** | **18 unit templates total**, 6 per producing building: **Barracks** → Rifleman, Engineer, Rocket Soldier, Sniper, Medic, Commando · **War Factory** → Harvester, Scout Buggy, Light Tank, Artillery, Heavy Tank, MCV · **Airfield** → Recon Helo, Attack Helo, Fighter, Bomber, Transport Helo, Stealth |
| **Combat** | Real direct-fire combat: every armed unit and turret runs a `CombatUpdate` module — deterministic target acquisition, rate-of-fire cooldowns, the warhead × armor damage matrix, air/ground masks, deaths, and per-player kill/loss counters on the HUD. Cannons, rockets and SAMs fly as **projectiles with travel time**; artillery shells and napalm deal **splash damage** with distance falloff; units earn **veterancy** (+25% firepower per rank, elite self-heal, rank stars); **medics heal** nearby infantry, **engineers capture** enemy structures, and **aircraft rearm** at the airfield when their magazines empty. Every shot, impact and death has matching VFX and positional audio. |
| **Pathfinding** | Terrain-aware movement (Parts 8/12): ground units request paths from a deterministic, budgeted grid A* over the generated map's passability grid (cliffs and water are routed around, ramps are used, rough ground is costed higher), with zone-based reachability, LOS-smoothed waypoints and goal clamping; group orders of 8+ ground units share a single flow field; newly placed buildings invalidate paths that crossed them (replan-on-block); stacked idle units separate; aircraft fly direct; **naval vessels path through their own water-only grid (Part 19)**. |
| **Fog of war** | Per-player three-state visibility (Part 9 + follow-ups): unexplored shroud, explored fog and live vision recomputed deterministically from unit sight ranges with an elevation rule (low ground cannot see plateaus; aircraft can). Allies share vision; enemy buildings seen once stay drawn as ghosts under fog; stealth units are invisible and untargetable until a detector reveals them; combat acquisition is fog-aware; the minimap requires a powered HQ (radar) and shows fogged terrain plus blips for own units, visible enemies and explored resource fields. |
| **Orders & control** | Attack-move, patrol (attack-move loop between two points), stop, stances (aggressive / hold position / hold fire), shift-queued waypoints, idle pursuit within a guard leash and return, factory rally points, and control groups (Part 10 + follow-ups) — all running through the same deterministic command stream as everything else. |
| **Victory** | Classic skirmish rule: a player is defeated when their last structure falls; the survivor wins and the HUD shows VICTORY / DEFEAT (or STALEMATE). |
| **Construction** | C&C sidebar model (Part 11 + follow-ups): Construction Yards queue structures (cost up front, build time = cost, power-scaled) and place them with a cell-snapped footprint ghost; **multiple yards work in parallel** (the sidebar queues at an idle yard and places from whichever yard is ready); **walls bypass the build slot** — paid per segment and drag-painted in lines; placement requires clear, unoccupied ground within 7 cells of your base (**the Shipyard is placed on water instead**); placed buildings block movement and free their cells when sold or destroyed; **gates auto-open for your own and allied units**; the **MCV deploys into a new Construction Yard** anywhere legal. |
| **Naval warfare** | The Shipyard (water placement, tech 2) builds the Gunboat, Destroyer, Missile Cruiser, Naval Transport and Submarine (Parts 19–20): vessels move only on water through the naval path domain, the Destroyer covers the fleet against aircraft and provides sonar against submarines, the Cruiser bombards shore targets, the Transport ferries infantry across water, and the Submarine hunts unseen until detected. |
| **Garrisons** | Neutral Civilian Outposts scattered on every skirmish map (Part 20): right-click with infantry to garrison (the structure becomes yours and fires rifle volleys), release the squad from the command panel, and the occupants are lost if the building is destroyed. The skirmish AI claims outposts near its base too (Part 21). |
| **Transports** | The Transport Helo loads up to five infantry (right-click it with infantry selected), preserves their health and veterancy aboard, and unloads them from the command panel — passengers are covered by the lockstep CRC and state snapshots. |
| **Command panels** | The left panel is context-sensitive for the selected structure: per-factory unit production buttons with live queue counts, Research Centre upgrade buttons and tech-up, plus **REPAIR** (paid, RA model) and **SELL (50%)** for any own building. There is no scripted player support any more — the whole match is played through these panels against the AI. |
| **Skirmish AI** | Faction 2 (and optionally factions 3–4 in a free-for-all) is a real AI opponent (Part 12): it constructs its base, keeps harvesters working, produces mixed armies, researches tech and upgrades, scouts under fog, defends its base, launches attack waves and retreats them when mauled — Easy / Normal / Hard / **Brutal** (2× income cheat) via `PC_AI_DIFFICULTY`, with balanced / rusher / turtle personalities via `PC_AI_PERSONALITY`, all inside the deterministic sim. |
| **Campaign** | Six scripted missions (Parts 14 + 20) on fixed-seed generated maps — Boot Camp (tutorial), Foothold, Counterstrike, Hammerfall, Tidal Lock (naval) and Endgame — driven by the deterministic mission script engine: objectives, timed waves, reinforcements, scripted victory/defeat, briefing messages and an objectives panel in the HUD, with sequential unlock persistence. Selected from the lobby or `PC_CAMPAIGN`. |
| **Factions** (optional) | Vanguard Combine (tough, slow, heavy exclusives, Artillery Barrage) vs Crimson Pact (fast, hard-hitting, fragile, Radar Scan), as pure data (Part 15): doctrine multipliers plus roster exclusions enforced in production/construction. No faction = the classic full roster. |
| **Special powers** | Charge at the required structure inside the sim, fire at a target point as a lockstep command: Artillery Barrage (7-shell off-map strike), Radar Scan (permanent area reveal), Air Strike (napalm run), Paratroopers (rifle-squad drop), the Aegis Shield (area damage-reduction field) and the Orbital Strike superweapon (Uplink Center, 4-minute charge, all-player launch warning and a charging warning for its victims). The HUD support-power bar shows every available power's charge and enters targeting mode when one is ready. |
| **Crates** | Neutral pickups with deterministic rewards (credits / full heal / rank-up / area reveal / free rifleman), spawnable by mission scripts or scattered across the map with the lobby's crates option. |
| **Score screen** | At match end: per-player kills, losses, units built, structures built, credits harvested and faction — plus PLAY AGAIN (same settings) and MAIN MENU. |
| **Data mods** | `mod.json` manifests under `mods/` or `user://mods/` override unit/building stats at startup, and `.tres` data packs replace or add whole templates (see `mods/README.md`); the lobby MODS panel toggles any discovered mod per user. LAN mod mismatches surface as lockstep desyncs. |
| **Lobby** | Launching with no environment variables opens the skirmish-setup screen: mode (vs AI / host / join / spectate / campaign mission / load saved game), campaign mission picker with progression locks, your faction and the enemy faction, terrain, map size, seed, AI difficulty and personality, opponents (1–3, 2v2 with an AI ally, or LAN teams for hosted matches), starting credits, crates and shroud regrowth toggles, a saved-game picker, an OPTIONS panel (volumes, fullscreen, camera speed, language, hotkey rebinding), a MODS panel, and port/address; the host waits in the lobby for players before starting. |
| **Multiplayer** | Lockstep LAN matches over ENet (Parts 13 + 21): host/join/spectate from the lobby (or `PC_NET_HOST` / `PC_NET_JOIN`). Up to four human players are seated in connect order (everyone else spectates), with an optional 1+2 vs 3+4 team pairing; the host broadcasts the match options so every peer builds the identical world. Commands are delayed by an adaptive run-ahead, bundled per tick by the host and executed identically on every peer; CRCs are compared every second (OUT OF SYNC on mismatch); late joiners and reconnecting players receive a **state snapshot** of the live sim and continue in lockstep without re-simulating the match history; Enter opens the in-game chat. |
| **Observers** | Spectators and replay viewers get a live per-player stats panel (credits, power, army, structures, kills/losses, faction); spectators cycle perspectives with V (all-seeing ↔ each player's fog of war, including their radar gate and stealth rules). |
| **Direct control** | T takes keyboard control of a selected unit, IJKL steer it through ordinary deterministic move commands while it keeps fighting; T (or its death) releases. |
| **Replays** | Every match records its command stream; on game over (or window close) it is saved to `user://replays/` as JSON. Launch with `PC_REPLAY=<file>` to watch a saved match reproduce itself bit-identically (command input is disabled while spectating). |
| **Save / resume** | F5 quick-saves the match (the command stream + current tick) to `user://saves/`; `PC_LOAD=<file>` rebuilds the world, re-simulates to the saved tick and hands control back — bit-identical to never having stopped. |
| **Economy** | Real credit pool per player. Harvesters cycle field → 700-credit load → refinery using the model's bail economics; **silo storage caps** harvested credits (HQ/Refinery/Silo storage, "silos needed" warning); factories deduct unit cost on queue, the **last queued unit can be cancelled for a full refund**, and **additional factories of the same kind accelerate production**. |
| **Tech tree** | 3 tiers. Production gated by `tech_level_required` × the producing building's `produces` list. Research Centre advances the tier. |
| **Upgrades** | 6 researchable upgrades whose multipliers feed the live damage/armor/speed pipeline (an Engines upgrade visibly speeds up every owned unit; Weapons/Armor upgrades change real combat results). |
| **Power** | Buildings declare `power_generated` / `power_drain` (TD values). The sim totals them per player every tick; a deficit slows all production. HUD shows `PWR drain/generated`. |
| **Production queues** | FIFO queue of up to 6 per factory; build time = cost; HUD `BUILD:` counter shows in-flight units. |
| **Camera / selection / orders** | RTS camera (WASD pan, Q/E rotate, scroll zoom, bounds), click + box-select, Shift additive, RMB group move with deterministic spread and a move marker, Kenney CC0 click sounds, Orbitron HUD. |

### Exit criteria (still green)

```
[fixed]        PASS
[rng]          PASS
[crc]          PASS
[determinism]  PASS  CRC=0xAF506D26  (50 units, 300 ticks, two identical runs)
[balance]      PASS
[combat]       PASS  (1200-tick two-army battle, two identical runs, casualties recorded)
[noise]        PASS  (integer value-noise/fBm determinism and range)
[mapgen]       PASS  (per-biome generation: identical CRCs across runs, reachability, buildable area, fair resources, prop sanity)
[pathfinding]  PASS  (wall-gap routing, unreachable/clamped goals, generated-map movement determinism)
[fog]          PASS  (sight stamping, elevation rule, aircraft exemption, explored persistence)
[orders]       PASS  (attack-move engagement and completion, stop, rally delivery, run-vs-run CRC equality)
[victory]      PASS  (last-structure-standing win rule; unit-only scenarios never resolve)
[construction] PASS  (queue gating, power-scaled completion, placement legality, footprint stamping, cancel refund, run-vs-run CRC equality)
[flowfield]    PASS  (field correctness on walled maps, 12-unit group arrival, run-vs-run CRC equality)
[skirmish_ai]  PASS  (the AI builds structures, produces an army, harvests and pushes an attack into the defender's base; identical CRCs across runs)
[economy]      PASS  (sell refunds 50% and frees the footprint, destroyed structures unblock cells, paid repair, unit-occupancy placement checks)
[projectiles]  PASS  (shell travel time before impact, splash hits multiple clustered targets, kills credited, run-vs-run CRC equality)
[replay]       PASS  (a recorded match serialized to JSON and played back reproduces the original final CRC exactly)
[veterancy]    PASS  (kill experience promotes units to veteran rank; the brutal income multiplier doubles harvester deposits)
[adv_orders]   PASS  (hold-fire, patrol bounce, queued waypoints in order, pursuit-and-return with CRC equality)
[fog_adv]      PASS  (team vision, ghost building memory, stealth/detector rules, fog-gated artillery acquisition)
[mcv_move]     PASS  (MCV deploys into a working Construction Yard, replan around new walls, idle-unit separation)
[ai_adv]       PASS  (personalities differ and reach the brain, fog-aware targeting + scouting, squad retreat, harvester flee)
[lockstep]     PASS  (two peers stay CRC-identical over loopback, corruption is flagged as a desync, ENet host/join round-trip and lockstep run)
[lockstep3]    PASS  (three human peers stay CRC-identical with team alliances)
[net_adv]      PASS  (run-ahead adaptation, per-peer command rate limit, chat relay, late joiner restores a host state snapshot and ends CRC-identical)
[savegame]     PASS  (a match saved at tick 200 and resumed reaches the same CRC at tick 400 as the uninterrupted run)
[mission]      PASS  (objectives, timed tagged waves, counters/flags, area triggers, scripted victory and defeat, run-vs-run CRC equality)
[campaign]     PASS  (all three missions build on their fixed maps; mission 1 plays its scripted beats deterministically; the defeat rule fires)
[stats]        PASS  (units built, structures built and credits harvested counted through production, placement and harvesting)
[factions]     PASS  (doctrine multipliers, roster gates in production/construction, factionless fallback, faction battle CRC equality)
[powers]       PASS  (charging gated on the required structure, artillery barrage kills through projectiles, radar scan reveals fog, crate rewards)
[mods]         PASS  (manifest discovery, stat overrides with build-time re-derivation and tech clamping, disabled mods are no-ops)
[snapshot]     PASS  (a mid-battle capture restores bit-identically, stays identical for 600 more ticks with the AI playing, and survives the JSON wire round trip)
[unit_roles]   PASS  (medic healing, engineer capture, elite self-heal, aircraft rearm cycle, cancel refunds, multi-factory acceleration, CRC equality)
[ai_expand]    PASS  (counter-composition, MCV expansion and deployment, team-template waves, shroud regrowth)
[logistics]    PASS  (silo storage caps, instant wall placement, transport load/unload with preserved passengers, CRC equality)
[naval]        PASS  (water placement, naval production, water-only movement, shore combat, CRC equality)
[naval_adv]    PASS  (submarine hidden until sonar contact, naval transport ferries infantry across)
[polish]       PASS  (gate auto-open, turret facing delay, ridge blocks fire, paradrop)
[garrison]     PASS  (capture by garrison, garrison fire, release to neutral, CRC equality)
[superweapon]  PASS  (charge gating, launch event, area annihilation, faction availability)
[backlog]      PASS  (aegis shield, high ground, husks, harvester orders, AI navy/garrison, crate respawn, mod registry)
[teams]        PASS  (2v2 team victory, allied AI does not attack its teammate)
[multi_ai]     PASS  (3-faction free-for-all deterministic across runs, both AI opponents develop bases and armies)
[soak]         PASS  (two 6000-tick AI-vs-AI matches on a generated map end bit-identical)
ALL TESTS PASSED
```

- The Phase 0 gate (`tests/test_determinism.gd`) still produces **CRC=0xAF506D26** — the legacy scenario registers no players and uses no combat modules, so it is byte-identical to the original spike.
- `tests/test_balance.gd` pins the damage matrix, the formula clamps/bonuses, the build-time and power formulas, and the bail economics to the documented model.
- `tests/test_combat_determinism.gd` proves the combat path is bit-for-bit deterministic *and* lethal (run-vs-run CRC equality plus casualties > 0).
- `tests/test_det_noise.gd` and `tests/test_mapgen.gd` prove the map generator is bit-for-bit reproducible from a seed across all four biomes and that every generated map passes the reachability, buildable-area, resource-fairness and prop-placement gates.

## Determinism discipline (the rule that governs everything)

The sim (everything under `sim/` and `core/`) obeys these laws:

1. **No `float`.** Positions, velocities, ranges, credits, build timers, damage — all integer / 16.16 fixed-point.
2. **No Godot physics / `Vector2/3`** in logic.
3. **No wall-clock time.** Frame number is the only clock.
4. **Deterministic iteration.** Entities iterate in spawn order; modules in template order; commands sort by `(type, sort_id)`; combat targeting breaks ties by spawn order.
5. **Deterministic RNG.** `DetRng` (xorshift64). The presentation may use Godot's RNG for cosmetic placement; the sim never does.
6. **No mid-iteration spawning.** Production writes to `sim.pending_spawns`, processed after the entity loop.
7. **Presentation never feeds back into sim** — only via commands scheduled at `tick_count + 1`.

## Running

### The headless test suite

```
bash ProjectConquer/ci/run_headless.sh
```

A fresh checkout triggers a two-phase import (assets, then class cache) that takes a few minutes the first time; subsequent runs are fast.

### The playable demo

```
bash ProjectConquer/scripts/fetch_starter_assets.sh   # one-time, ~180 MB CC0
godot --path ProjectConquer/
```

Launching with no `PC_*` environment variables opens the lobby (skirmish setup) screen; the environment variables documented above remain available for scripted and headless runs.

Controls:

| Input | Effect |
|---|---|
| **Left click** on a unit | Select |
| **Left drag** | Box-select all mobile units inside the rectangle |
| **Shift + LMB / drag** | Add to selection |
| **Left click** on empty ground | Deselect all |
| **Right click** on ground | Move all selected mobile units (with spread + ping marker) |
| **A + Right click** | Attack-move: engage anything encountered on the way, then continue |
| **P + Right click** | Patrol between here and the clicked point (attack-move semantics, loops forever) |
| **Shift + Right click** | Queue the order as a waypoint after the current one |
| **H** | Stop the selected units |
| **G** | Cycle stance for the selected units: aggressive → hold position → hold fire |
| **F** | Select every own combat unit (the army) |
| **Home / Backspace** | Centre the camera on your base |
| **Space** | Jump the camera to the last BASE UNDER ATTACK alert |
| **T** | Take / release direct control of the first selected own unit (steer with **IJKL**; it keeps firing on its own) |
| **V** | (Spectators) cycle the observer perspective: all-seeing → player 1 → player 2 → … |
| **F5** | Quick-save the match to `user://saves/` (resume later with `PC_LOAD`) |
| **Esc** | Pause / system menu (resume, single-player game speed 0.5×–4×, save replay & quit) |
| **Minimap click** | Pan the camera to the clicked map location |
| **Enter** | Open the in-game chat line (network matches) |
| **Right click** with own factories selected | Set their rally point (new units move out to it) |
| **Right click** on a Civilian Outpost with infantry selected | Garrison the structure (release the squad from the left panel) |
| **Right click** on a resource field with harvesters selected | Assign those harvesters to that field |
| **Right click** on an own Transport Helo / Naval Transport with infantry selected | Load the passengers aboard |
| **Build sidebar** (right edge) | Queue a structure at the HQ; PLACE enters placement mode, CANCEL refunds |
| **In placement mode: LMB / RMB / Esc** | Confirm the ghost position / cancel placement |
| **Left panel** (selected own structure) | Factory unit production, Research Centre upgrades and tech-up, REPAIR (paid), SELL (50% refund) |
| **Left panel** (selected own MCV) | DEPLOY — unpack into a new Construction Yard and found an expansion base |
| **Power button** (above the minimap) | When the special power is charged: click it, then left-click the ground to fire (right-click / Esc cancels targeting) |
| **Ctrl + 1–9 / 1–9** | Assign / recall control groups (double-tap to centre the camera) |
| **WASD** / Arrow keys | Pan camera (clamped to map bounds) |
| **Q / E** | Rotate camera |
| **Mouse wheel** | Zoom |

The Stop / Stance / Select army / Centre on base / Direct control keys are rebindable from the lobby's OPTIONS panel (click the binding, press a new key).

## What this version deliberately does NOT include

The 1.0–1.4 releases close the documented Phase 1–6 backlogs, the released-RTS comparison passes and the post-release backlog (see `../CnC_Godot_Proposal/17_Release_Polish_and_Backlog.md` §6 through `21_Backlog_Completion_and_1.4.md` §4). What remains is content- or infrastructure-bound:

- **Content**: a bundled soundtrack and full EVA announcer voice set (the playlist player and voice hooks are ready for drops), skeletal walk/attack animations and a portrait/naval art pass (procedural animation and preview-render portraits stand in), and broader translation coverage beyond the shipped German set.
- **Infrastructure / tooling**: cross-platform desync soak farms, the optional rollback netcode mode (the snapshot layer is its groundwork), and the in-editor map/world and visual script editors (the WorldBuilder analogs).
- **Renegade-style direct-control mode**: the optional stretch goal — the v1 keyboard direct control (T + IJKL) ships instead.
