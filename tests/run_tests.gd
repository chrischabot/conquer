# Headless test entry point.
#
# Run with:
#   godot --headless --path ProjectConquer/ -s tests/run_tests.gd
#
# Extends SceneTree so it can be used as a "main script" without a scene.

extends SceneTree


func _initialize() -> void:
    print("== Project Conquer Phase 0 — determinism & math tests ==")

    var all_ok: bool = true
    all_ok = TestFixed.run() and all_ok
    all_ok = TestRng.run() and all_ok
    all_ok = TestCrc.run() and all_ok
    all_ok = TestDeterminism.run() and all_ok
    all_ok = TestBalance.run() and all_ok
    all_ok = TestCombatDeterminism.run() and all_ok
    all_ok = TestDetNoise.run() and all_ok
    all_ok = TestMapGen.run() and all_ok
    all_ok = TestPathfinding.run() and all_ok
    all_ok = TestFogOfWar.run() and all_ok
    all_ok = TestOrders.run() and all_ok
    all_ok = TestVictory.run() and all_ok
    all_ok = TestConstruction.run() and all_ok
    all_ok = TestFlowField.run() and all_ok
    all_ok = TestSkirmishAI.run() and all_ok
    all_ok = TestEconomyActions.run() and all_ok
    all_ok = TestProjectiles.run() and all_ok
    all_ok = TestReplay.run() and all_ok
    all_ok = TestVeterancy.run() and all_ok
    all_ok = TestAdvancedOrders.run() and all_ok
    all_ok = TestFogAdvanced.run() and all_ok
    all_ok = TestMcvAndMovement.run() and all_ok
    all_ok = TestAIAdvanced.run() and all_ok
    all_ok = TestLockstep.run() and all_ok
    all_ok = TestLockstepMulti.run() and all_ok
    all_ok = TestNetAdvanced.run() and all_ok
    all_ok = TestSavegame.run() and all_ok
    all_ok = TestMissionScript.run() and all_ok
    all_ok = TestCampaign.run() and all_ok
    all_ok = TestMatchStats.run() and all_ok
    all_ok = TestFactions.run() and all_ok
    all_ok = TestSpecialPowers.run() and all_ok
    all_ok = TestModLoader.run() and all_ok
    all_ok = TestStateSnapshot.run() and all_ok
    all_ok = TestUnitRoles.run() and all_ok
    all_ok = TestAIExpansion.run() and all_ok
    all_ok = TestLogistics.run() and all_ok
    all_ok = TestNaval.run() and all_ok
    all_ok = TestNavalAdvanced.run() and all_ok
    all_ok = TestCombatPolish.run() and all_ok
    all_ok = TestGarrison.run() and all_ok
    all_ok = TestSuperweapon.run() and all_ok
    all_ok = TestBacklog.run() and all_ok
    all_ok = TestTeams.run() and all_ok
    all_ok = TestMultiAI.run() and all_ok
    all_ok = TestSoak.run() and all_ok

    print("")
    if all_ok:
        print("ALL TESTS PASSED")
        quit(0)
    else:
        print("TESTS FAILED")
        quit(1)