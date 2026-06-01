# Project Conquer — data mods

A mod is a folder containing a `mod.json` manifest. Mods are discovered in two
places at game startup:

- `ProjectConquer/mods/` (shipped with the game — like the sample in this folder)
- `user://mods/` (player-installed; on Linux this is `~/.local/share/godot/app_userdata/Project Conquer (Phase 0)/mods/`)

Only mods with `"enabled": true` are applied. Applying a mod rewrites the unit
template registry before the match starts — no recompilation, no scene edits.

The lobby's **MODS** panel can enable or disable any discovered mod per user;
those choices are stored in `user://mods_enabled.json` and take precedence
over the manifest's `"enabled"` flag.

## Manifest format

```json
{
  "name": "My Balance Mod",
  "version": "1.0",
  "enabled": true,
  "unit_overrides": {
    "rifleman":    { "cost": 75, "max_health": 60 },
    "scout_buggy": { "locomotor_speed_fx": 5000, "weapon_damage": 20 }
  }
}
```

### Supported override fields (per unit/building template id)

| Field | Meaning |
|---|---|
| `max_health` | Hit points |
| `cost` | Credit cost (build time follows automatically: build time = cost) |
| `locomotor_speed_fx` | Movement speed in 16.16 fixed-point per tick |
| `sight_range_cells` | Sight radius in cells |
| `tech_level_required` | Tech tier 1–3 |
| `weapon_damage` | Primary weapon damage per shot |
| `weapon_range_cells` | Primary weapon range in cells |
| `weapon_reload_ticks` | Primary weapon rate of fire (30 Hz ticks between shots) |

Template ids are the ones used by the game's registry, e.g. `rifleman`,
`light_tank`, `building_turret_av` — see `sim/templates.gd` for the full list.

## .tres data packs

A mod folder may also carry a `templates/` subfolder of Godot `UnitTemplate`
resources (`.tres`). Every resource in it is registered into the live template
registry at startup:

- a resource whose `id` matches an existing template **replaces** it;
- a resource with a new `id` **adds** a brand-new unit or structure (give it a
  factory by adding its id to that factory's `produces` list via a JSON
  override in the same mod).

```
my_total_conversion/
  mod.json
  templates/
    super_tank.tres
    rifleman.tres        (replaces the stock rifleman)
```

## Multiplayer note

In LAN matches every peer must run the same set of enabled mods. A mismatch
changes the simulation and is detected by the lockstep CRC comparison as an
"OUT OF SYNC" condition.