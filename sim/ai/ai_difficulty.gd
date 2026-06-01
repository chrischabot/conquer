# AIDifficulty — the data table behind Easy / Normal / Hard / Brutal skirmish AI
# (Part 12).
#
# Easy/Normal/Hard change pacing and scale knobs only — no resource cheats.
# Brutal is the classic "cheating" tier: Hard's pacing plus bigger waves and a
# 2x income multiplier on harvester deposits.

class_name AIDifficulty
extends RefCounted

const EASY: int = 0
const NORMAL: int = 1
const HARD: int = 2
const BRUTAL: int = 3


static func params(level: int) -> Dictionary:
    match level:
        EASY:
            return {
                "decision_interval": 60,        # 2 s between decision passes
                "harvesters_per_refinery": 1,
                "factory_queue_depth": 1,
                "attack_wave_size": 6,
                "attack_cooldown_ticks": 2700,  # 90 s between waves
                "max_army": 10,
                "defend_radius_cells": 18,
                "max_tech": 2,
                "use_upgrades": false,
                "credit_reserve": 600,
                "income_multiplier_fx": 65536,
            }
        HARD:
            return {
                "decision_interval": 30,        # 1 s
                "harvesters_per_refinery": 2,
                "factory_queue_depth": 3,
                "attack_wave_size": 14,
                "attack_cooldown_ticks": 1350,  # 45 s
                "max_army": 24,
                "defend_radius_cells": 26,
                "max_tech": 3,
                "use_upgrades": true,
                "credit_reserve": 300,
                "income_multiplier_fx": 65536,
            }
        BRUTAL:
            return {
                "decision_interval": 30,
                "harvesters_per_refinery": 2,
                "factory_queue_depth": 4,
                "attack_wave_size": 18,
                "attack_cooldown_ticks": 1200,  # 40 s
                "max_army": 30,
                "defend_radius_cells": 28,
                "max_tech": 3,
                "use_upgrades": true,
                "credit_reserve": 300,
                "income_multiplier_fx": 131072,   # 2.0 — the income cheat
            }
        _:
            return {
                "decision_interval": 45,        # 1.5 s
                "harvesters_per_refinery": 2,
                "factory_queue_depth": 2,
                "attack_wave_size": 9,
                "attack_cooldown_ticks": 1800,  # 60 s
                "max_army": 16,
                "defend_radius_cells": 22,
                "max_tech": 3,
                "use_upgrades": true,
                "credit_reserve": 400,
                "income_multiplier_fx": 65536,
            }


static func name_of(level: int) -> String:
    match level:
        EASY: return "Easy"
        HARD: return "Hard"
        BRUTAL: return "Brutal"
    return "Normal"


static func from_string(s: String) -> int:
    match s.to_lower():
        "easy": return EASY
        "hard": return HARD
        "brutal": return BRUTAL
    return NORMAL