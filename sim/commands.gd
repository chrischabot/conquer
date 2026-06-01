# Commands — typed dispatch constants for the command stream.

class_name Commands
extends RefCounted

const CMD_MOVE: int             = 1   # { entity_ids, target_x, target_y, spread, queued }
const CMD_SPAWN: int            = 2
const CMD_QUEUE_UNIT: int       = 3   # { building_id, unit_type }
const CMD_RESEARCH: int         = 4   # { player_id } — advance tech_level
const CMD_GIVE_CREDITS: int     = 5   # { player_id, amount }
const CMD_QUEUE_UPGRADE: int    = 6   # { building_id, upgrade_id }
const CMD_ATTACK_MOVE: int      = 7   # { entity_ids, target_x, target_y, spread, queued }
const CMD_STOP: int             = 8   # { entity_ids }
const CMD_SET_RALLY: int        = 9   # { building_id, target_x, target_y }
const CMD_QUEUE_BUILDING: int   = 10  # { building_id, building_type }
const CMD_PLACE_BUILDING: int   = 11  # { building_id, building_type, cx, cy }
const CMD_CANCEL_BUILDING: int  = 12  # { building_id }
const CMD_SELL_BUILDING: int    = 13  # { building_id } — 50% refund, structure removed
const CMD_REPAIR_BUILDING: int  = 14  # { building_id } — toggle paid repair
const CMD_SET_STANCE: int       = 15  # { entity_ids, stance } — see Entity.STANCE_*
const CMD_PATROL: int           = 16  # { entity_ids, target_x, target_y, spread, queued }
const CMD_DEPLOY_MCV: int       = 17  # { entity_id } — MCV unpacks into a Construction Yard
const CMD_USE_POWER: int        = 18  # { player_id, power_id, target_x, target_y }
const CMD_CANCEL_UNIT: int      = 19  # { building_id } — cancel the last queued unit (full refund)
const CMD_PLACE_WALL: int       = 20  # { player_id, cx, cy } — instant wall segment (cost deducted)
const CMD_LOAD_TRANSPORT: int   = 21  # { transport_id, entity_ids } — order infantry aboard
const CMD_UNLOAD_TRANSPORT: int = 22  # { transport_id } — unload all passengers here
const CMD_GARRISON: int         = 23  # { structure_id, entity_ids } — order infantry into a garrisonable structure
const CMD_UNGARRISON: int       = 24  # { structure_id } — release all occupants
const CMD_ASSIGN_HARVEST: int   = 25  # { entity_ids, field_id } — send harvesters to a specific resource field

# Future:
# const CMD_ABILITY: int = 26