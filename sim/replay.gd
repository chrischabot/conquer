# Replay — record / serialize / play back a match (Phase 3 dividend of the
# deterministic sim).
#
# A replay is just: the sim seed, the map generation parameters, the AI
# difficulty, and every externally issued command with its execution tick.
# Because the simulation (including the skirmish AI) is bit-for-bit
# deterministic, re-running the same setup and feeding the same command stream
# reproduces the entire match — verified by comparing state CRCs.
#
# JSON round-trip notes: JSON turns ints into floats and StringNames into
# Strings, so from_json() sanitizes every command back into the exact shapes
# the SimulationServer handlers expect.

class_name Replay
extends RefCounted

const FORMAT_VERSION: int = 1

var sim_seed: int = 0
var map_seed: int = 0
var map_cells: int = 0
var map_players: int = 2
var map_biome: StringName = &""
var ai_difficulty: int = 1
var ai_personality: StringName = &"balanced"
var campaign_mission: StringName = &""
var player_faction: StringName = &""
var ai_faction: StringName = &""
var opponents: int = 1
var starting_credits: int = 5000
var crates: bool = false
var shroud_regrowth: bool = false
var team_match: bool = false
var commands: Array = []          # [{ "execution_tick": int, ...cmd fields }]
var final_crc: int = 0            # optional: CRC recorded at save time
var final_tick: int = 0


# ---- Capture -------------------------------------------------------------------

static func capture(sim, map_params = null, ai_difficulty_in: int = 1,
        ai_personality_in: StringName = &"balanced", extra: Dictionary = {}) -> Replay:
    var r := Replay.new()
    r.sim_seed = sim.replay_sim_seed
    r.ai_difficulty = ai_difficulty_in
    r.ai_personality = ai_personality_in
    r.campaign_mission = extra.get("campaign", &"")
    r.player_faction = extra.get("player_faction", &"")
    r.ai_faction = extra.get("ai_faction", &"")
    r.opponents = int(extra.get("opponents", 1))
    r.starting_credits = int(extra.get("starting_credits", 5000))
    r.crates = bool(extra.get("crates", false))
    r.shroud_regrowth = bool(extra.get("shroud_regrowth", false))
    r.team_match = bool(extra.get("team_match", false))
    if map_params != null:
        r.map_seed = map_params.seed_value
        r.map_cells = map_params.cells
        r.map_players = map_params.players
        r.map_biome = map_params.biome_id
    r.commands = sim.replay_commands.duplicate(true)
    r.final_crc = sim.state_crc32()
    r.final_tick = sim.tick_count
    return r


# ---- Serialization ----------------------------------------------------------------

func to_json() -> String:
    var data: Dictionary = {
        "version": FORMAT_VERSION,
        "sim_seed": sim_seed,
        "map_seed": map_seed,
        "map_cells": map_cells,
        "map_players": map_players,
        "map_biome": String(map_biome),
        "ai_difficulty": ai_difficulty,
        "ai_personality": String(ai_personality),
        "campaign_mission": String(campaign_mission),
        "player_faction": String(player_faction),
        "ai_faction": String(ai_faction),
        "opponents": opponents,
        "starting_credits": starting_credits,
        "crates": crates,
        "shroud_regrowth": shroud_regrowth,
        "team_match": team_match,
        "final_crc": final_crc,
        "final_tick": final_tick,
        "commands": commands,
    }
    return JSON.stringify(data)


static func from_json(text: String) -> Replay:
    var parsed = JSON.parse_string(text)
    if parsed == null or not (parsed is Dictionary):
        return null
    var r := Replay.new()
    r.sim_seed = int(parsed.get("sim_seed", 0))
    r.map_seed = int(parsed.get("map_seed", 0))
    r.map_cells = int(parsed.get("map_cells", 0))
    r.map_players = int(parsed.get("map_players", 2))
    r.map_biome = StringName(String(parsed.get("map_biome", "")))
    r.ai_difficulty = int(parsed.get("ai_difficulty", 1))
    r.ai_personality = StringName(String(parsed.get("ai_personality", "balanced")))
    r.campaign_mission = StringName(String(parsed.get("campaign_mission", "")))
    r.player_faction = StringName(String(parsed.get("player_faction", "")))
    r.ai_faction = StringName(String(parsed.get("ai_faction", "")))
    r.opponents = int(parsed.get("opponents", 1))
    r.starting_credits = int(parsed.get("starting_credits", 5000))
    r.crates = bool(parsed.get("crates", false))
    r.shroud_regrowth = bool(parsed.get("shroud_regrowth", false))
    r.team_match = bool(parsed.get("team_match", false))
    r.final_crc = int(parsed.get("final_crc", 0))
    r.final_tick = int(parsed.get("final_tick", 0))
    var raw_commands = parsed.get("commands", [])
    if raw_commands is Array:
        for c in raw_commands:
            if c is Dictionary:
                r.commands.append(sanitize_command(c))
    return r


# Feed every recorded command into a freshly set-up sim.
func apply_to(sim) -> void:
    for cmd in commands:
        sim.queue_command(cmd.duplicate(true))


# ---- Internals -----------------------------------------------------------------

# JSON gives floats and Strings back; restore the integer / StringName shapes
# the command handlers expect. Public because the lockstep network layer reuses
# it for commands received over the wire.
static func sanitize_command(c: Dictionary) -> Dictionary:
    var out: Dictionary = {}
    for key in c.keys():
        var value = c[key]
        match String(key):
            "unit_type", "building_type", "upgrade_id":
                out[key] = StringName(String(value))
            "entity_ids":
                var ids: Array = []
                if value is Array:
                    for v in value:
                        ids.append(int(v))
                out[key] = ids
            "spread", "queued":
                out[key] = bool(value)
            _:
                if value is float:
                    out[key] = int(value)
                else:
                    out[key] = value
    return out