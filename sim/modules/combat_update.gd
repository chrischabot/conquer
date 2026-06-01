# CombatUpdate — direct-fire combat for any entity whose template carries a
# weapon (units and defensive turrets alike).
#
# Per tick:
#   1. Cool down the reload timer.
#   2. Validate the current target (alive, hostile, targetable, still in range).
#   3. If no valid target, acquire the nearest valid enemy within weapon range
#      (deterministic: smallest squared distance, ties broken by spawn order —
#      the entity list is iterated in spawn order so the first-best wins).
#   4. If a target is in range and the weapon is loaded, fire: damage is
#      computed by Balance.modify_damage (warhead x armor matrix, attacker
#      damage bonus, defender armor bonus, RA min/max clamps) and applied
#      directly. Deaths flip `active` and are culled by the sim at end of tick;
#      kills/losses are tallied on the players involved.
#
# Phase 1 keeps combat stationary (guard-mode): units fire at what comes into
# range but do not auto-chase — pursuit belongs to the pathfinding phase.
#
# Determinism: integer math only, stable iteration order, no RNG.

class_name CombatUpdate
extends UpdateModule

const REARM_TICKS: int = 90                 # 3 s docked at the airfield
const REARM_RANGE_CELLS: int = 2

var weapon: WeaponDef = null
var reload_timer: int = 0
var target_id: int = -1

var ammo: int = 0
var rearming: bool = false
var rearm_timer: int = 0


func _init(_params: Dictionary, entity: Entity) -> void:
    if entity != null and entity.template != null:
        weapon = entity.template.primary_weapon
        if weapon != null:
            ammo = weapon.ammo_capacity


func tick(entity: Entity, sim) -> void:
    if weapon == null or weapon.primary_damage <= 0:
        return
    if entity.stance == Entity.STANCE_HOLD_FIRE:
        target_id = -1
        if reload_timer > 0:
            reload_timer -= 1
        return
    if reload_timer > 0:
        reload_timer -= 1

    # Out of ammo: head home and reload at an own airfield before fighting again.
    if weapon.ammo_capacity > 0 and (rearming or ammo <= 0):
        _tick_rearm(entity, sim)
        return

    var range_fx: int = weapon.attack_range_fx()
    var range_sq: int = range_fx * range_fx

    # 1. Validate the current target.
    var target: Entity = null
    if target_id >= 0:
        var t: Entity = sim.find_entity(target_id)
        if t != null and t.active and _is_valid_target(entity, t, sim) \
                and _dist_sq(entity, t) <= range_sq:
            target = t
        else:
            target_id = -1

    # 2. Acquire a new target if needed.
    if target == null:
        target = _acquire_target(entity, sim, range_sq)
        target_id = target.id if target != null else -1

    if target == null:
        return
    if reload_timer > 0:
        return

    # Facing constraint (TD turret model): entities with a turn rate must
    # rotate toward the target before firing; rotation proceeds by
    # turn_rate_per_tick facing steps (of 8) per tick.
    if entity.template != null and entity.template.turn_rate_per_tick > 0:
        var desired: int = _facing8_of(target.pos_x - entity.pos_x, target.pos_y - entity.pos_y)
        if entity.facing16 != desired:
            entity.facing16 = _rotate_toward(entity.facing16, desired, entity.template.turn_rate_per_tick)
            if entity.facing16 != desired:
                return

    # 3. Fire. Projectile/splash weapons launch a delayed impact resolved by the
    #    sim's projectile pass; everything else hits instantly as before.
    reload_timer = weapon.reload_ticks if weapon.reload_ticks > 0 else 1
    if weapon.ammo_capacity > 0:
        ammo -= 1
        if ammo <= 0:
            ammo = 0
            rearming = true
            rearm_timer = 0

    # Veterancy: +25% firepower per rank (Part 5 §2.8 / Generals veterancy model).
    var rank_bonus: int = Fx.ONE + entity.rank * 16384

    # High ground (Part 21): firing from a higher elevation level than the
    # target adds +25% damage (ground units on terrain maps only).
    if sim.map_data != null and entity.template != null and not entity.template.is_aircraft \
            and target.template != null and not target.template.is_aircraft:
        var att_elev: int = sim.map_data.get_elevation(entity.pos_x >> 16, entity.pos_y >> 16)
        var tgt_elev: int = sim.map_data.get_elevation(target.pos_x >> 16, target.pos_y >> 16)
        if att_elev > tgt_elev:
            rank_bonus = (rank_bonus * 81920) >> Fx.SHIFT

    # Presentation event: muzzle flash / weapon sound (never read by sim logic).
    sim.frame_events.append({
        "type": SimulationServer.EVENT_FIRE,
        "x": entity.pos_x,
        "y": entity.pos_y,
        "tx": target.pos_x,
        "ty": target.pos_y,
        "weapon": weapon.id,
        "damage_type": weapon.damage_type,
        "attacker_id": entity.id,
        "air": target.template != null and target.template.is_aircraft,
    })

    if weapon.projectile_speed_fx > 0 or weapon.splash_radius_cells > 0:
        var pdx: int = target.pos_x - entity.pos_x
        var pdy: int = target.pos_y - entity.pos_y
        var dist_fx: int = Fx2.length(pdx, pdy)
        var travel_ticks: int = 1
        if weapon.projectile_speed_fx > 0:
            travel_ticks = dist_fx / weapon.projectile_speed_fx
            if travel_ticks < 1:
                travel_ticks = 1
        sim.spawn_projectile({
            "impact_tick": sim.tick_count + travel_ticks,
            "x": target.pos_x,
            "y": target.pos_y,
            "target_id": target.id,
            "source_id": entity.id,
            "source_x": entity.pos_x,
            "source_y": entity.pos_y,
            "launch_tick": sim.tick_count,
            "damage": weapon.primary_damage,
            "damage_type": weapon.damage_type,
            "splash_radius_cells": weapon.splash_radius_cells,
            "spread_factor": weapon.spread_factor,
            "targets_air": weapon.targets_air,
            "targets_ground": weapon.targets_ground,
            "attacker_player": entity.owner_player,
            "rank_bonus": rank_bonus,
        })
        return

    var attacker_bonus: int = Fx.ONE
    var defender_bonus: int = Fx.ONE
    var attacker_player = sim.get_player(entity.owner_player)
    var defender_player = sim.get_player(target.owner_player)
    if attacker_player != null:
        attacker_bonus = attacker_player.damage_bonus_fx
    if defender_player != null:
        defender_bonus = defender_player.armor_bonus_fx
    attacker_bonus = (attacker_bonus * rank_bonus) >> Fx.SHIFT

    var armor_class: int = 0
    if target.template != null:
        armor_class = target.template.armor_class

    var dmg: int = Balance.modify_damage(
        weapon.primary_damage, weapon.damage_type, armor_class,
        attacker_bonus, defender_bonus
    )
    if target.shield_until_tick > sim.tick_count:
        dmg = dmg >> 1
        if dmg < 1:
            dmg = 1
    target.health -= dmg
    sim.frame_events.append({
        "type": SimulationServer.EVENT_IMPACT,
        "x": target.pos_x,
        "y": target.pos_y,
        "splash": 0,
        "damage_type": weapon.damage_type,
    })
    if target.health <= 0:
        target.health = 0
        target.active = false
        sim.award_combat_experience(entity, target)
        if attacker_player != null:
            attacker_player.kills += 1
        if defender_player != null:
            defender_player.losses += 1


# ---- Targeting helpers ------------------------------------------------------

func _tick_rearm(entity: Entity, sim) -> void:
    rearming = true
    target_id = -1
    var airfield: Entity = _nearest_own_airfield(entity, sim)
    if airfield == null:
        return
    var range_fx: int = Fx.from_int(REARM_RANGE_CELLS)
    var dx: int = airfield.pos_x - entity.pos_x
    var dy: int = airfield.pos_y - entity.pos_y
    if dx < 0: dx = -dx
    if dy < 0: dy = -dy
    if dx <= range_fx and dy <= range_fx:
        rearm_timer += 1
        if rearm_timer >= REARM_TICKS:
            ammo = weapon.ammo_capacity
            rearming = false
            rearm_timer = 0
        return
    rearm_timer = 0
    if not entity.has_target:
        entity.target_x = airfield.pos_x
        entity.target_y = airfield.pos_y
        entity.has_target = true
        entity.order_type = Entity.ORDER_MOVE
        entity.order_x = airfield.pos_x
        entity.order_y = airfield.pos_y


func _nearest_own_airfield(entity: Entity, sim) -> Entity:
    var best: Entity = null
    var best_dsq: int = 0
    for e in sim.entities:
        if not e.active or e.owner_player != entity.owner_player or e.template == null:
            continue
        if e.template.id != &"building_airfield":
            continue
        var dx: int = e.pos_x - entity.pos_x
        var dy: int = e.pos_y - entity.pos_y
        var dsq: int = dx * dx + dy * dy
        if best == null or dsq < best_dsq or (dsq == best_dsq and e.id < best.id):
            best = e
            best_dsq = dsq
    return best


func _is_valid_target(entity: Entity, t: Entity, sim) -> bool:
    # Hostile, owned by a real player, and matching the weapon's air/ground mask.
    if t.owner_player <= 0:
        return false
    if t.owner_player == entity.owner_player:
        return false
    if sim != null and sim.is_ally(entity.owner_player, t.owner_player):
        return false
    var t_is_air: bool = t.template != null and t.template.is_aircraft
    if t_is_air:
        if not weapon.targets_air:
            return false
    elif not weapon.targets_ground:
        return false
    if sim != null:
        # Stealth: undetected stealthy targets cannot be engaged.
        if not sim.is_detected(t, entity.owner_player):
            return false
        # Fog-aware acquisition: the target's cell must be visible to the team.
        if sim.vision != null and not sim.vision.is_visible(entity.owner_player, t.pos_x >> 16, t.pos_y >> 16):
            return false
        # Terrain line of fire: ridges and cliffs block direct fire.
        if not sim.has_line_of_fire(entity, t):
            return false
    return true


func _acquire_target(entity: Entity, sim, range_sq: int) -> Entity:
    var best: Entity = null
    var best_dsq: int = 0
    for t in sim.entities:
        if not t.active or t == entity:
            continue
        if not _is_valid_target(entity, t, sim):
            continue
        var dsq: int = _dist_sq(entity, t)
        if dsq > range_sq:
            continue
        if best == null or dsq < best_dsq:
            best = t
            best_dsq = dsq
    return best


static func _dist_sq(a: Entity, b: Entity) -> int:
    var dx: int = a.pos_x - b.pos_x
    var dy: int = a.pos_y - b.pos_y
    return dx * dx + dy * dy


# 8-direction facing toward (dx, dy) — same convention as the locomotor.
static func _facing8_of(dx: int, dy: int) -> int:
    var ax: int = absi(dx)
    var ay: int = absi(dy)
    var on_axis_y: bool = ay > ax * 2
    var on_axis_x: bool = ax > ay * 2
    if dy < 0 and on_axis_y: return 0
    if dy > 0 and on_axis_y: return 4
    if dx > 0 and on_axis_x: return 2
    if dx < 0 and on_axis_x: return 6
    if dx > 0 and dy < 0:    return 1
    if dx > 0 and dy > 0:    return 3
    if dx < 0 and dy > 0:    return 5
    return 7


# Rotate `current` toward `desired` (both 0..7) by at most `steps` facing
# steps along the shorter direction.
static func _rotate_toward(current: int, desired: int, steps: int) -> int:
    var diff: int = (desired - current + 8) % 8
    if diff == 0:
        return current
    if diff <= 4:
        var advance: int = diff if diff < steps else steps
        return (current + advance) % 8
    var back: int = 8 - diff
    var retreat: int = back if back < steps else steps
    return (current - retreat + 8) % 8