# ResearchUpdate — upgrade research queue, sister of ProductionUpdate.
#
# Attached to a Research Centre (or any building registered to research
# upgrades). Validates queue_upgrade() against player credits, tech tier,
# and "not already researched". On completion, sets the player's
# researched_upgrades flag and multiplicatively composes the upgrade's
# multipliers into the player's bonus_fx state.

class_name ResearchUpdate
extends UpdateModule

const MAX_QUEUE: int = 3

# Each entry: { "upgrade_id": StringName, "remaining_ticks": int }
var queue: Array = []


func _init(_params: Dictionary, _entity: Entity) -> void:
    pass


# Queue an upgrade for research. Returns true on success (credits deducted,
# queue appended); false if already researched, already queued, tech too
# low, can't afford, or queue full.
func queue_upgrade(sim, owner_id: int, upgrade_id: StringName) -> bool:
    if queue.size() >= MAX_QUEUE:
        return false
    var def: UpgradeDef = Upgrades.get_upgrade(upgrade_id)
    if def == null:
        return false
    var player = sim.get_player(owner_id)
    if player == null:
        return false
    if player.researched_upgrades.get(upgrade_id, false):
        return false
    # Skip if already in this queue.
    for q in queue:
        if q.get("upgrade_id", &"") == upgrade_id:
            return false
    if def.tech_level_required > player.tech_level:
        return false
    if player.credits < def.cost:
        return false
    player.credits -= def.cost
    queue.append({"upgrade_id": upgrade_id, "remaining_ticks": def.research_time_ticks})
    return true


func tick(entity: Entity, sim) -> void:
    if queue.is_empty():
        return
    var head: Dictionary = queue[0]
    head["remaining_ticks"] = int(head["remaining_ticks"]) - 1
    if head["remaining_ticks"] <= 0:
        var upgrade_id: StringName = head["upgrade_id"]
        var def: UpgradeDef = Upgrades.get_upgrade(upgrade_id)
        var player = sim.get_player(entity.owner_player)
        if def != null and player != null:
            player.researched_upgrades[upgrade_id] = true
            # Compose multipliers (Fx.mul is fixed-point integer math).
            player.speed_bonus_fx  = Fx.mul(player.speed_bonus_fx,  def.speed_mult)
            player.damage_bonus_fx = Fx.mul(player.damage_bonus_fx, def.damage_mult)
            player.armor_bonus_fx  = Fx.mul(player.armor_bonus_fx,  def.armor_mult)
        queue.pop_front()