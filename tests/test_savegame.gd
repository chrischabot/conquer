# TestSavegame — save / resume via command-stream persistence (Phase 3).
#
# A save IS a replay (seed + map params + commands + the tick it was taken at);
# loading rebuilds the identical world, applies the recorded commands and
# fast-forwards to the saved tick. Because the sim is deterministic, the
# resumed match is bit-identical to having never stopped — verified here by
# comparing CRCs after issuing the same post-save commands to both timelines.

class_name TestSavegame
extends RefCounted

const SAVE_TICK: int = 200
const END_TICK: int = 400


static func run() -> bool:
    var ok: bool = true

    # ---- Original timeline -----------------------------------------------------
    var original := _build_scenario()
    original.queue_command({
        "type": Commands.CMD_MOVE, "execution_tick": 10, "sort_id": 1,
        "entity_ids": [3, 4],
        "target_x": Fx.from_int(25), "target_y": Fx.from_int(25), "spread": true,
    })
    for _i in SAVE_TICK:
        original.step()

    # Quick-save at tick 200.
    var save: Replay = Replay.capture(original)
    var json_text: String = save.to_json()

    # The original keeps playing: another order at tick 210, then on to tick 400.
    var post_save_cmd: Dictionary = {
        "type": Commands.CMD_ATTACK_MOVE, "execution_tick": 210, "sort_id": 1,
        "entity_ids": [3], "target_x": Fx.from_int(40), "target_y": Fx.from_int(12),
    }
    original.queue_command(post_save_cmd.duplicate(true))
    while original.tick_count < END_TICK:
        original.step()
    var crc_uninterrupted: int = original.state_crc32()

    # ---- Resumed timeline --------------------------------------------------------
    var loaded: Replay = Replay.from_json(json_text)
    if loaded == null:
        push_error("[savegame] the save failed to parse"); print("[savegame]     FAIL"); return false
    if loaded.final_tick != SAVE_TICK:
        push_error("[savegame] the save should record the tick it was taken at"); ok = false

    var resumed := _build_scenario()
    loaded.apply_to(resumed)
    for _i in loaded.final_tick:
        resumed.step()
    if resumed.tick_count != SAVE_TICK:
        push_error("[savegame] fast-forward should land exactly on the saved tick"); ok = false
    if resumed.state_crc32() != int(loaded.final_crc):
        push_error("[savegame] the resumed state should match the CRC recorded in the save"); ok = false

    # The player issues the same post-save order in the resumed match.
    resumed.queue_command(post_save_cmd.duplicate(true))
    while resumed.tick_count < END_TICK:
        resumed.step()

    if resumed.state_crc32() != crc_uninterrupted:
        push_error("[savegame] resumed timeline diverged: 0x%08X vs 0x%08X"
            % [resumed.state_crc32(), crc_uninterrupted])
        ok = false

    if ok:
        print("[savegame]     PASS  CRC=0x%08X identical with and without the save/resume" % crc_uninterrupted)
    else:
        print("[savegame]     FAIL")
    return ok


static func _build_scenario() -> SimulationServer:
    var sim := SimulationServer.new(0x5A4E6A3E)
    sim.register_player(1, 4000, "Saver")
    sim.register_player(2, 4000, "Opponent")
    sim.spawn(Templates.get_template(&"building_hq"), Fx.from_int(10), Fx.from_int(10), 1)
    sim.spawn(Templates.get_template(&"building_hq"), Fx.from_int(42), Fx.from_int(10), 2)
    sim.spawn(Templates.get_template(&"light_tank"), Fx.from_int(14), Fx.from_int(14), 1)
    sim.spawn(Templates.get_template(&"scout_buggy"), Fx.from_int(12), Fx.from_int(16), 1)
    sim.spawn(Templates.get_template(&"building_turret_av"), Fx.from_int(38), Fx.from_int(12), 2)
    sim.spawn(Templates.get_template(&"rifleman"), Fx.from_int(36), Fx.from_int(14), 2)
    return sim