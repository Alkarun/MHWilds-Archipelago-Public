from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def read(relative: str) -> str:
    return (ROOT / relative).read_text(encoding="utf-8")


def test_runtime_bridge_is_seed_gated_by_explicit_option():
    world = read("ap_world/world.py")
    quests = read("client/AP_CLIENT/Quests.lua")

    assert "randomizer_enabled = bool(self.options.quest_randomizer.value)" in world
    assert '"enabled": randomizer_enabled' in world
    assert '"runtime_apply": randomizer_enabled' in world
    assert "cached_randomizer.runtime_apply ~= true" in quests
    assert 'status = "probe_only"' in quests


def test_runtime_bridge_uses_validated_active_quest_construction_pattern():
    quests = read("client/AP_CLIENT/Quests.lua")

    assert 'sdk.create_instance("app.cActiveQuestData", true)' in quests
    assert '".ctor(app.user_data.QuestData, System.Boolean)"' in quests
    assert "active:add_ref_permanent()" in quests


def test_runtime_bridge_preserves_logical_location_identity():
    quests = read("client/AP_CLIENT/Quests.lua")

    assert "state.accepted_id = logical_id" in quests
    assert "state.runtime_accepted_id = runtime_id" in quests
    assert "state.started_id = state.accepted_id" in quests
    assert "state.runtime_started_id = state.runtime_accepted_id" in quests
    assert "queue_success(state.started_id, false)" in quests
    assert "queue_success(state.runtime_started_id)" not in quests


def test_runtime_bridge_fail_and_abort_never_send_location_checks():
    quests = read("client/AP_CLIENT/Quests.lua")

    assert '["app.cQuestFailedShowingBefore"] = true' in quests
    assert '["app.cQuestFailedShowing"] = true' in quests
    assert '["app.cQuestLeaveShowingBefore"] = true' in quests
    assert '["app.cQuestLeaveShowing"] = true' in quests
    assert 'set_outcome("FAIL", name)' in quests
    assert 'set_outcome("ABORT", name)' in quests

    # set_outcome records every terminal result, then exits before queue_success
    # unless the result is exactly SUCCESS.
    guard = 'if result ~= "SUCCESS" then return end'
    queue = "queue_success(state.started_id, false)"
    assert guard in quests
    assert quests.index(guard) < quests.index(queue)


def test_runtime_bridge_revalidates_seed_safety_before_substitution():
    quests = read("client/AP_CLIENT/Quests.lua")

    assert 'fallback_original_type_not_enabled' in quests
    assert 'fallback_donor_type_not_enabled' in quests
    assert 'fallback_category_family_mismatch' in quests
    assert 'cached_randomizer.same_phase_required' in quests
    assert 'fallback_phase_mismatch' in quests
    assert 'fallback_stage_mismatch' in quests
    assert 'cached_randomizer.difficulty_unbounded' in quests
    assert 'fallback_difficulty_mismatch' in quests
    assert 'fallback_slot_entry_id_mismatch' in quests
    assert 'fallback_slot_entry_stage_mismatch' in quests
    assert "eligible_mission_types" in quests


def test_runtime_bridge_has_single_verified_accept_boundary():
    quests = read("client/AP_CLIENT/Quests.lua")

    assert 'acceptQuest(app.cActiveQuestData, app.cQuestAcceptArg, System.Boolean, System.Boolean)' in quests
    assert "args[3] = sdk.to_ptr(accepted_quest)" in quests
    assert "QUEST_RANDOMIZER_APPLIED" in quests
    assert "QUEST_RANDOMIZER_FALLBACK" in quests
