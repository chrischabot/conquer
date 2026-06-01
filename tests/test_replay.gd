# TestReplay — record / serialize / play back a match and reproduce its CRC
# (Phase 3: replays as a dividend of the deterministic sim).

class_name TestReplay
extends RefCounted

const SEED: int = 0x4EB1A7
const TICKS: int = 900


static func run() -> bool:
    var ok: bool = true

    # ---- Original run: a small scripted battle, recorded automatically.
    var original := _build_scenario()
    _issue_player_commands(original)
    for _i in TICKS:
        original.step()
    var original_crc: int = original.state_crc32()

    # ---- Capture and JSON round-trip.
    var rec: Replay = Replay.capture(original)
    var json_text: String = rec.to_json()
    var loaded: Replay = Replay.from_json(json_text)
    if loaded == null:
        push_error("[replay] JSON round-trip failed to parse"); ok = false
        print("[replay]       FAIL")
        return false
    if loaded.commands.size() != rec.commands.size():
        push_error("[replay] command stream changed size in the JSON round-trip"); ok = false
    if loaded.final_crc != original_crc:
        push_error("[replay] recorded final CRC does not match the original run"); ok = false

    # ---- Playback: rebuild the same scenario, apply the recorded commands.
    var playback := _build_scenario()
    loaded.apply_to(playback)
    for _i in TICKS:
        playback.step()
    var playback_crc: int = playback.state_crc32()

    if playback_crc != original_crc:
        push_error("[replay] playback diverged: original 0x%08X vs replay 0x%08X"
            % [original_crc, playback_crc])
        ok = false

    if ok:
        print("[replay]       PASS  CRC=0x%08X reproduced from the recorded command stream" % original_crc)
    else:
        print("[replay]       FAIL")
    return ok


# The scenario: two players, two small bases with turrets, a few units. The
# "human" commands (an attack-move and a production order) are issued through
# the command queue exactly as the UI would.
static func _build_scenario() -> SimulationServer:
    var sim := SimulationServer.new(SEED)
    sim.register_player(1, 3000, "Recorder")
    sim.register_player(2, 3000, "Opponent")

    sim.spawn(Templates.get_template(&"building_hq"), Fx.from_int(10), Fx.from_int(10), 1)
    sim.spawn(Templates.get_template(&"building_barracks"), Fx.from_int(14), Fx.from_int(10), 1)
    sim.spawn(Templates.get_template(&"building_power_plant"), Fx.from_int(6), Fx.from_int(10), 1)
    sim.spawn(Templates.get_template(&"light_tank"), Fx.from_int(12), Fx.from_int(14), 1)
    sim.spawn(Templates.get_template(&"light_tank"), Fx.from_int(14), Fx.from_int(14), 1)

    sim.spawn(Templates.get_template(&"building_hq"), Fx.from_int(40), Fx.from_int(40), 2)
    sim.spawn(Templates.get_template(&"building_turret_av"), Fx.from_int(36), Fx.from_int(36), 2)
    sim.spawn(Templates.get_template(&"rifleman"), Fx.from_int(38), Fx.from_int(38), 2)
    return sim


static func _issue_player_commands(sim: SimulationServer) -> void:
    sim.queue_command({
        "type": Commands.CMD_QUEUE_UNIT, "execution_tick": 5, "sort_id": 1,
        "building_id": 2, "unit_type": &"rifleman",
    })
    sim.queue_command({
        "type": Commands.CMD_ATTACK_MOVE, "execution_tick": 30, "sort_id": 1,
        "entity_ids": [4, 5],
        "target_x": Fx.from_int(38), "target_y": Fx.from_int(38),
        "spread": true,
    })
    sim.queue_command({
        "type": Commands.CMD_REPAIR_BUILDING, "execution_tick": 200, "sort_id": 1,
        "building_id": 1,
    })