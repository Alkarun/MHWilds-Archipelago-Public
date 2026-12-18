from __future__ import annotations

from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def read(relative: str) -> str:
    return (ROOT / relative).read_text(encoding="utf-8")


def test_buff_and_heavy_sphere_packs_are_available_immediately_at_any_rank():
    items = read("ap_world/items.py")
    rewards = read("client/AP_CLIENT/RewardsNative.lua")
    client = read("client/MHWildsAP.lua")

    low = items.split("LOW_FILLER_WEIGHTS", 1)[1].split("HIGH_FILLER_WEIGHTS", 1)[0]
    assert "(BUFF_PACK, 5)" in low
    assert "(HEAVY_SPHERE_PACK, 5)" in low
    assert "HIGH_RANK_ONLY" not in rewards
    assert "buff_any_rank=true" in client
    assert "heavy_sphere_any_rank=true" in client


def test_low_rank_equipment_progression_has_one_fixed_r4_profile():
    options = read("ap_world/options.py")
    progression = read("ap_world/progression_rules.py")
    world = read("ap_world/world.py")

    assert "LowRankEquipmentDifficulty" not in options
    assert "low_rank_equipment_difficulty" not in options
    assert "LOW_RANK_MAX_RARITY: Final[int] = 4" in progression
    assert "equipment_cap_for_goal" in progression
    assert "equipment_cap_for_goal(self.options.goal.value)" in world
    assert "low_rank_equipment_difficulty" not in world


def test_deathlink_research_contract_covers_cart_and_quest_failure():
    scout = read("debug_tools/step16_deathlink_scout.lua")

    assert "local hunter cart OR quest failure" in scout
    assert "quest failure" in scout.lower()
    assert "deduplicate final-cart quest failure" in scout
    assert "System.Collections.Generic.List`1<app.cGUIMaskContentsManager.SITUATION>" in scout
    assert "SITUATION_CHANGE" in scout
    assert "SITUATION_WATCHER_INSTALLED" in scout
    assert "LOCAL_HUNTER_HP_ZERO" in scout
    assert "LOCAL_HUNTER_HP_RECOVERED" in scout
    assert "get_Health()" in scout
    assert '"app.MissionManager"' in scout
    assert "MISSION_COUNTER_CHANGE" in scout
    assert "MISSION_COUNTER_WATCH_INSTALLED" in scout
    assert "DEV: Force local hunter HP to 0" in scout
    assert "DEV_FORCE_HP_ZERO" in scout


def test_production_deathlink_is_optioned_tagged_and_loop_safe():
    options = read("ap_world/options.py")
    world = read("ap_world/world.py")
    core = read("client/AP_REF/core.lua")
    quests = read("client/AP_CLIENT/Quests.lua")
    deathlink = read("client/AP_CLIENT/DeathLink.lua")
    client = read("client/MHWildsAP.lua")
    manifest = read("release_manifest.json")

    assert "class DeathLink(Toggle)" in options
    assert "death_link: DeathLink" in options
    assert '"death_link": bool(self.options.death_link.value)' in world
    assert '"MHWildsQuestSync"' in core
    assert 'tags[#tags + 1] = "DeathLink"' in core
    assert "set_bounced_handler" in core
    assert "add_bounced_handler" in core
    assert "Quests.add_outcome_handler" in quests
    assert "function Quests.is_active()" in quests
    assert "LOCAL_CART_SUPPRESSED reason=remote_death" in deathlink
    assert "DEATHLINK_FAIL_SUPPRESSED reason=final_cart_already_sent" in deathlink
    assert "DEATHLINK_RECEIVE_COALESCED" in deathlink
    assert "REMOTE_DEATH_APPLIED" in deathlink
    assert "sent_cart" in deathlink
    assert "sent_quest_fail" in deathlink
    assert "suppressed_remote_echo" in deathlink
    assert "suppressed_final_fail" in deathlink
    assert "suppressed_shared_guest_fail" in deathlink
    assert "suppressed_shared_fail_bounce" in deathlink
    assert "multiplayer_guest_shared_fail" in deathlink
    assert "shared_fail_after_guest_outcome" in deathlink
    assert "context.multiplayer_guest == true" in deathlink
    assert "multiplayer_guest = state.multiplayer_guest == true" in quests
    assert "DL stats:" in deathlink
    assert 'require("AP_CLIENT/DeathLink")' in client
    assert "client/AP_CLIENT/DeathLink.lua" in manifest


def test_smithy_research_traces_narrow_runtime_boundaries_read_only():
    scout = read("debug_tools/step16_smithy_scout.lua")
    manifest = read("release_manifest.json")
    pack = read("scripts/build_multiplayer_test_pack.py")

    assert "SMITHY_RUNTIME_OBSERVER_INSTALLED" in scout
    assert "SMITHY_CALL" in scout
    assert "requestEquipChangeCheckWindow" in scout
    assert "buyEquip" in scout
    assert "onEquipmentAction" in scout
    assert "runtime_events" in scout
    assert "app.cGUIEquipRecipeWindow" in scout
    assert "app.GUI080100ArmorList" in scout
    assert "callBuyItemWindow()" in scout
    assert "setupArmorStateFlag()" in scout
    assert "setRecipeData(app.EquipDef.ArmorRecipeInfo)" in scout
    assert "READ ONLY" in scout
    assert "step16_smithy_scout.lua" not in manifest.split('"runtime_files"', 1)[1].split('"legacy_runtime_files"', 1)[0]
    # Smithy is validated already: do not burden Player2 with verbose
    # research scouts whose hooks generate unnecessary log volume.
    assert '"debug_tools/step16_smithy_scout.lua"' not in pack
    assert '"reframework/autorun/MHWildsAP_Step16SmithyScout.lua"' not in pack
    assert "MHWildsAP_step16_smithy_scout.json" in read("scripts/collect_multi_results.ps1")  # optional collector

def test_optional_quest_permits_support_category_rank_and_per_quest_modes():
    items = read("ap_world/items.py")
    options = read("ap_world/options.py")
    world = read("ap_world/world.py")
    rules = read("ap_world/rules.py")
    quests = read("client/AP_CLIENT/Quests.lua")

    assert 'FREE_QUEST_PERMIT = "Free Quest Permit"' in items
    assert 'EVENT_QUEST_PERMIT = "Event Quest Permit"' in items
    assert 'PROGRESSIVE_FREE_QUEST_PERMIT = "Progressive Free Quest Permit"' in items
    assert 'PROGRESSIVE_EVENT_QUEST_PERMIT = "Progressive Event Quest Permit"' in items
    assert "progressive_rank_permit_requirement" in items
    assert 'return f"{family} Q{int(quest[\'id\'])} Permit"' in items
    assert "ItemClassification.progression" in items
    assert "class QuestUnlockItems(Choice)" in options
    assert "option_category = 1" in options
    assert "option_rank = 2" in options
    assert "option_per_quest = 3" in options
    assert "quest_unlock_items: QuestUnlockItems" in options
    assert 'PERMIT_QUEST_CATEGORIES = frozenset({"free", "event"})' in items
    assert '"challenge"' not in items.split("def permit_family_for_category", 1)[1].split("def progressive_rank_permit_requirement", 1)[0]
    assert '"quest_permits": quest_permits' in world
    assert '"quest_unlock_mode": self._quest_unlock_mode()' in world
    assert "items.progressive_rank_permit_requirement(quest)" in world
    assert "items.quest_permit_name(quest)" in world
    assert "self._quest_permit_items(enabled)" in world
    assert "world._quest_permit_requirement(quest)" in rules
    assert "state.has(permit, player, permit_count)" in rules
    assert "Items.count(name) >= count" in quests
    assert "QUEST_ACCEPT_BLOCKED_PERMIT" in quests
    assert "sdk.PreHookResult.SKIP_ORIGINAL" in quests


def test_main_quests_are_equipment_exempt_in_logic_and_runtime():
    rules = read("ap_world/rules.py")
    quests = read("client/AP_CLIENT/Quests.lua")

    assert 'quest.get("category") == "main"' in rules
    assert "required_rarity = items.STARTING_WEAPON_RARITY" in rules
    assert "main_exempt = original_mission_type == 0" in quests
    assert "if not equipment_exempt" in quests
    assert "QUEST_ACCEPT_MAIN_EQUIPMENT_EXEMPT" in quests


def test_challenge_quests_are_runtime_only_and_never_ap_checks():
    options = read("ap_world/options.py")
    locations = read("ap_world/locations.py")
    progression = read("ap_world/progression_rules.py")
    quests = read("client/AP_CLIENT/Quests.lua")
    tracker = read("client/AP_CLIENT/Tracker.lua")
    world = read("ap_world/world.py")

    assert "class ChallengeQuestChecks(Toggle)" not in options
    assert "challenge_quest_checks" not in options
    assert "challenge_quest_checks" not in world
    assert "CHECKABLE_QUESTS" in locations
    assert 'quest.get("category") != "challenge"' in locations
    assert "CHALLENGE_QUESTS" not in locations
    assert 'in {"challenge", "arena"}' in progression
    assert "challenge_exempt = original_mission_type == 7" in quests
    assert "QUEST_ACCEPT_CHALLENGE_EXEMPT" in quests
    assert 'challenge = "Challenge"' not in tracker
    assert '"challenge"' not in tracker.split("CATEGORY_ORDER", 1)[1].split("}", 1)[0]


def test_randomizer_single_option_enables_normal_events_and_cross_map():
    options = read("ap_world/options.py")
    world = read("ap_world/world.py")
    randomizer = read("ap_world/quest_randomizer.py")
    quests = read("client/AP_CLIENT/Quests.lua")

    assert "class QuestRandomizer(Toggle)" in options
    assert "QuestRandomizerEvents" not in options
    assert "QuestRandomizerCrossMap" not in options
    assert "randomizable_categories" in randomizer
    assert 'EVENT_RANDOMIZABLE_CATEGORIES: Final[frozenset[str]] = frozenset({"event"})' in randomizer
    assert '"event_challenge"' not in randomizer
    assert "same_stage_required: bool = True" in randomizer
    assert '"events_enabled"' not in world
    assert '"cross_map"' not in world
    assert "same_stage_required = False" in world
    assert '"eligible_mission_types"' in world
    assert "fallback_category_family_mismatch" in quests


def test_randomizer_tracker_keeps_logical_completion_visible():
    tracker = read("client/AP_CLIENT/Tracker.lua")
    quests = read("client/AP_CLIENT/Quests.lua")

    assert "randomizer_entries" in tracker
    assert "runtime_quest_id" in tracker
    assert "runtime_stage" in tracker
    assert "CROSS-MAP" in tracker
    assert "Randomized: selected Q%d -> plays Q%d" in tracker
    assert "Logical Q%d is CHECKED in Archipelago" in tracker
    assert '"QUEST RANDOMIZED"' in quests
    assert '"ARCHIPELAGO QUEST"' in quests
    assert "queue_success(state.started_id, false)" in quests


def test_repeated_invalid_loadout_does_not_spam_new_overlay_or_log():
    notifications = read("client/AP_CLIENT/Notifications.lua")
    quests = read("client/AP_CLIENT/Quests.lua")

    assert "last_quest_block_reason" in notifications
    assert "detail ~= last_quest_block_reason" in notifications
    assert "state.accept_blocked_reason ~= block_reason" in quests
    assert "if should_log then" in quests


def test_dev_check_console_is_debug_only_and_can_batch_real_checks():
    dev = read("debug_tools/step16_dev_checks.lua")
    updater = read("scripts/update_local_test.ps1")
    manifest = read("release_manifest.json")

    assert "LocationChecks(ids)" in dev
    assert "Batch actions deliberately exclude the goal quest" in dev
    assert "goal_id" in dev
    assert "DEV: Check next 5 Main" in dev
    assert "DEV: Check next 10 Main" in dev
    assert "DEV: Check exact QID" in dev
    assert "InstallStep16DevChecks" in updater
    assert "step16_dev_checks.lua" in updater
    assert '"debug_tools/"' in manifest
    assert "step16_dev_checks.lua" not in manifest.split('"runtime_files"', 1)[1].split('"legacy_runtime_files"', 1)[0]


def test_step16_versions_require_fresh_seed_contract():
    manifest = read("ap_world/archipelago.json")
    client = read("client/MHWildsAP.lua")
    world = read("ap_world/world.py")

    assert '"world_version":"0.0.24"' in manifest
    assert '"compatible_version":7' in manifest
    assert 'CLIENT_VERSION = "0.0.106"' in client
    assert 'APWORLD_VERSION = "0.0.24"' in client
    assert "SLOT_PROTOCOL_VERSION = 14" in client
    assert '"protocol_version": 14' in world


def test_equipment_talisman_probe_calls_only_the_resolved_signature():
    equipment = read("client/AP_CLIENT/EquipmentNative.lua")

    assert "amulet_data_method_uses_index" in equipment
    assert "if Equipment.amulet_data_method_uses_index then" in equipment
    read_block = equipment.split("local function read_talisman", 1)[1].split("local function log_if_changed", 1)[0]
    assert "call_static(Equipment.amulet_data_method, 0)" in read_block
    assert "call_static(Equipment.amulet_data_method)" in read_block
    assert "if data == nil then data = call_static" not in read_block


def test_production_forge_guard_blocks_locked_smithy_transactions():
    guard = read("client/AP_CLIENT/ForgeGuard.lua")
    client = read("client/MHWildsAP.lua")
    manifest = read("release_manifest.json")

    assert "GUI080101" in guard
    assert "buyEquip(app.EquipDef.EquipWorkInfo, System.Action)" in guard
    assert "requestEquipChangeCheckWindow()" in guard
    assert "GUI080100" in guard
    assert "setArmorRecipe(app.EquipDef.ArmorRecipeInfo, app.CharacterDef.GENDER, app.EquipDef.EquipSet)" in guard
    assert "onEquipmentAction()" in guard
    assert "app.GUI080100ArmorList" in guard
    assert "callBuyItemWindow()" in guard
    assert "GUI080100ArmorList.callBuyItemWindow" in guard
    assert "GUI080102" in guard
    assert "FORGE_BLOCKED" in guard
    assert "SKIP_ORIGINAL" in guard
    assert 'require("AP_CLIENT/ForgeGuard")' in client
    assert "ForgeGuard.install" in client
    assert '"client/AP_CLIENT/ForgeGuard.lua"' in manifest


def test_multiplayer_randomizer_scout_is_read_only_and_dev_only():
    scout = read("debug_tools/step16_multiplayer_quest_scout.lua")
    updater = read("scripts/update_local_test.ps1")
    dev = read("scripts/update_local_dev.cmd")
    manifest = read("release_manifest.json")

    assert "acceptQuest(app.cActiveQuestData, app.cQuestAcceptArg, System.Boolean, System.Boolean)" in scout
    assert "questPlaying.enter" in scout
    assert "MP_ACCEPT" in scout
    assert "MP_NET_EVENT" in scout
    assert "MP_QUEST_DIRECTOR_CALL" in scout
    assert 'observe_director_call("notifyInviteJoinFailed()", "notifyInviteJoinFailed")' in scout
    assert 'observe_director_call("notifyLeaveQuestSession()", "notifyLeaveQuestSession")' in scout
    assert "evNetJoinMember(app.net_session_manager.SESSION_TYPE, System.Int32, System.Boolean, System.Guid)" in scout
    assert "evNetLeaveMember(app.net_session_manager.SESSION_TYPE, System.Int32, System.Guid)" in scout
    assert "evNetLeaveSession(app.net_session_manager.SESSION_TYPE)" in scout
    assert "READ ONLY" in scout
    assert "InstallStep16MultiplayerScout" in updater
    assert "InstallStep16MultiplayerScout" in dev
    assert "step16_multiplayer_quest_scout.lua" not in manifest.split('"runtime_files"', 1)[1].split('"legacy_runtime_files"', 1)[0]


def test_multiplayer_randomizer_is_host_authoritative_and_guest_safe():
    quests = read("client/AP_CLIENT/Quests.lua")
    core = read("client/AP_REF/core.lua")

    assert 'get_field("IsHostStart")' in quests
    assert "multiplayer_guest = is_host_start == false" in quests
    assert "QUEST_RANDOMIZER_GUEST_HOST_RUNTIME" in quests
    assert "MHWildsQuestSync" in quests
    assert "AP.APClient:Bounce" in quests
    assert "QUEST_SYNC_SENT" in quests
    assert "QUEST_SYNC_RECEIVED" in quests
    assert "QUEST_SYNC_GUEST_BOUND" in quests
    assert "QUEST_SYNC_REQUEST_SENT" in quests
    assert "QUEST_SYNC_REQUEST_RECEIVED" in quests
    assert "QUEST_SYNC_ACK_SENT" in quests
    assert "QUEST_SYNC_ACK_RECEIVED" in quests
    assert "QUEST_SYNC_CONFLICT_IGNORED" in quests
    assert "QUEST_SYNC_RECONNECT_RESYNC role=guest" in quests
    assert "QUEST_SYNC_RECONNECT_RESYNC role=host" in quests
    assert "send_quest_sync_request(runtime_id, true)" in quests
    assert "send_quest_sync(true)" in quests
    assert 'kind = "request"' in quests
    assert 'kind = "announce"' in quests
    assert 'kind = "ack"' in quests
    assert "target = target" in quests
    assert "CHECK_MULTIPLAYER_GUEST" in quests
    assert "permit_bypass=true" in quests
    assert "quest_sync_missing" in quests
    assert "MHWildsQuestSync" in core


def test_talisman_policy_is_unrestricted_for_equip_menu_quest_and_tracker():
    equipment = read("client/AP_CLIENT/EquipmentNative.lua")
    armor = read("client/AP_CLIENT/ArmorEquipGuardNative.lua")
    quests = read("client/AP_CLIENT/Quests.lua")
    items = read("client/AP_CLIENT/Items.lua")
    tracker = read("client/AP_CLIENT/Tracker.lua")
    client = read("client/MHWildsAP.lua")
    readme = read("README.md")

    assert "state.talisman = read_talisman(create_info, nil)" in equipment
    assert "state.talisman.known and state.talisman.rarity >" not in equipment
    assert "talisman R%d > unlocked R%d" not in equipment
    assert 'if weapon_allowed == nil or armor_allowed == nil then' in equipment
    assert "talismans_unrestricted=true" in equipment
    assert 'if selected == 6 then return true, nil, nil, "talisman" end' in armor
    assert "TALISMAN_EQUIP_BLOCKED" not in armor
    assert "TALISMAN LOCKED" not in armor
    install = armor.split("function Guard.install", 1)[1].split("function Guard.update", 1)[0]
    assert "local amulet_ok = install_amulet_hover_observer()" not in install
    assert "Guard.installed = armor_ok and confirm_ok" in install
    assert "talismans_unrestricted=true" in client
    assert "talisman_restriction=false" in items
    assert "Talismans unrestricted" in tracker
    assert "Talismans remain unrestricted" in readme
    assert "Talismans are unrestricted" in read("DEVELOPMENT.md")
    assert "Equipment.can_accept_quest()" in quests


def test_multiplayer_guest_accept_keeps_host_donor_and_true_logical_identity():
    quests = read("client/AP_CLIENT/Quests.lua")
    assert "if randomizer_result.randomized and not multiplayer_guest then" in quests
    assert "tostring(accepted_logical_id)," in quests
    assert "if not multiplayer_guest then" in quests


def test_multiplayer_guest_invalid_equipment_uses_wilds_cleanup_not_half_join_skip():
    quests = read("client/AP_CLIENT/Quests.lua")

    assert "pending_guest_equipment_reject" in quests
    assert "QUEST_GUEST_EQUIPMENT_REJECT_PENDING" in quests
    assert "action=allow_original_then_cleanup" in quests
    assert 'director:call("notifyInviteJoinFailed()")' in quests
    assert 'director:call("notifyLeaveQuestSession()")' in quests
    assert "QUEST_GUEST_EQUIPMENT_REJECTED" in quests
    assert "QUEST_GUEST_EQUIPMENT_CLEANUP_INCOMPLETE" in quests
    assert 'state.randomizer_status = "guest_equipment_reject_pending"' in quests
    assert 'state.randomizer_status = "guest_equipment_rejected"' in quests

    equipment_block = quests.split(
        'if not equipment_exempt and Equipment ~= nil and type(Equipment.can_accept_quest) == "function" then',
        1,
    )[1].split("elseif main_exempt then", 1)[0]
    guest_branch = equipment_block.split("if multiplayer_guest then", 1)[1].split(
        "local should_log =", 1
    )[0]
    assert "pre_result = sdk.PreHookResult.SKIP_ORIGINAL" not in guest_branch
    assert "pending_guest_equipment_reject = {" in guest_branch
    assert "return" in guest_branch

    host_branch = equipment_block.split("local should_log =", 1)[1]
    assert "QUEST_ACCEPT_BLOCKED_EQUIPMENT" in host_branch
    assert "pre_result = sdk.PreHookResult.SKIP_ORIGINAL" in host_branch


def test_multiplayer_repeat_announces_refresh_cache_without_console_spam():
    quests = read("client/AP_CLIENT/Quests.lua")

    bounced = quests.split("local function on_quest_sync_bounced", 1)[1].split(
        "send_quest_sync = function", 1
    )[0]
    assert "local already_bound = state.multiplayer_guest" in bounced
    assert "if not already_bound then" in bounced
    assert "local previous = recent_quest_sync(runtime_id)" in bounced
    assert "local same_announcement = type(previous) == \"table\"" in bounced
    assert "tonumber(previous.logical_id) == logical_id" in bounced
    assert "tostring(previous.source or \"\") == source" in bounced
    assert "tonumber(previous.run) == incoming_run" in bounced
    assert "if not same_announcement then" in bounced
    assert bounced.index("quest_sync_cache[runtime_id] = row") < bounced.index(
        "if not same_announcement then"
    )
    assert "QUEST_SYNC_RECEIVED" in bounced
    assert "bind_guest_sync(row, \"bounce\")" in bounced


def test_player2_pack_covers_reconnect_join_in_progress_and_event_randomizer():
    pack = read("scripts/build_multiplayer_test_pack.py")

    assert "APWORLD_VERSION = WORLD_MATCH.group(1)" in pack
    assert "PROTOCOL_VERSION = PROTOCOL_MATCH.group(1)" in pack
    assert "TEST A - RANDOMIZED FREE QUEST / NORMAL JOIN" in pack
    assert "TEST B - JOIN IN PROGRESS" in pack
    assert "TEST C - AP DISCONNECT / RECONNECT DURING THE QUEST" in pack
    assert "TEST D - RANDOMIZED EVENT QUEST" in pack
    assert "TEST E - LIVE PROGRESSIVE EQUIPMENT REFRESH" in pack
    assert "TEST F - INVALID GUEST EQUIPMENT REJECTION" in pack
    assert "Talismans are unrestricted" in pack
    assert "BAZAAR_MODE = args.bazaar_mode" in pack
    assert '"natives/STM/GameDesign/Facility/ItemShopData.user.3"' in pack
    assert "module.parse_item_shop(bazaar_asset)" in pack
    assert "QUEST_GUEST_EQUIPMENT_REJECT_PENDING" in pack
    assert "QUEST_GUEST_EQUIPMENT_REJECTED" in pack
    assert "QUEST_SYNC_RECONNECT_RESYNC role=guest" in pack
    assert "QUEST_SYNC_RECONNECT_RESYNC role=host" in pack
    assert "MHWildsAP_quest_checks.json" in pack
    assert "Do NOT leave the Wilds multiplayer quest" in pack
    assert 'slot "Nova"' in pack
    assert "Never connect Player 1 and Player 2 to the same AP slot" in pack


def test_buff_pack_uses_mega_attack_and_defense_drinks():
    rewards = read("client/AP_CLIENT/RewardsNative.lua")

    assert "MEGA_DEMONDRUG = 169" in rewards
    assert "MEGA_ARMORSKIN = 172" in rewards
    assert "2 Mega Demondrugs" in rewards
    assert "2 Mega Armorskins" in rewards


def test_armor_confirm_guard_fails_closed_on_unresolved_ap_selection():
    guard = read("client/AP_CLIENT/ArmorEquipGuardNative.lua")

    assert 'return false, "armor selection not resolved; select it again"' in guard
    assert 'return false, "armor selection stale; select it again"' in guard
    assert 'return false, "armor selection changed; select it again"' in guard
    assert "ARMOR_CONFIRM_FAIL_CLOSED" in guard
    assert "MAX_HOVER_AGE_FRAMES = 1800" in guard
    assert 'if selected == 6 then return true, nil, nil, "talisman" end' in guard
    assert "TALISMAN_EQUIP_BLOCKED" not in guard
    assert "TALISMAN LOCKED" not in guard


def test_multiplayer_guest_sync_deduplicates_repeat_announces():
    quests = read("client/AP_CLIENT/Quests.lua")

    assert "hundreds of" in quests
    assert "bound_logical == logical_id" in quests
    bind = quests.split("local function bind_guest_sync", 1)[1].split("local function on_quest_sync_bounced", 1)[0]
    assert "return true" in bind
    assert "send_quest_sync_ack" in bind


def test_arena_option_is_the_only_fixed_loadout_optional_check_family():
    locations = read("ap_world/locations.py")
    options = read("ap_world/options.py")

    assert "challenge_quest_checks" not in locations
    assert "ChallengeQuestChecks" not in options
    arena_block = locations.split("if bool(options.arena_quest_checks.value):", 1)[1].split(
        "selected.sort", 1
    )[0]
    assert "ARENA_QUESTS" in arena_block
    assert "CHALLENGE_QUESTS" not in arena_block


def test_multiplayer_pending_checks_persist_permit_bypass_metadata():
    quests = read("client/AP_CLIENT/Quests.lua")

    assert "ignore_permit" in quests
    assert "pending_quest_ids[id] = { ignore_permit = ignore_permit }" in quests
    assert "queue_success(state.started_id, true)" in quests
    assert "queue_success(state.started_id, false)" in quests




def test_mantle_production_contract_is_minimal_and_reward_mirrored():
    guard = read("client/AP_CLIENT/MantleGuard.lua")
    client = read("client/MHWildsAP.lua")

    for item, fixed_id, runtime_id, story in [
        ("Rocksteady Mantle", 626, 625, 617),
        ("Mending Mantle", 627, 626, 618),
        ("Evasion Mantle", 628, 627, 619),
        ("Corrupted Mantle", 629, 628, 620),
    ]:
        assert item in guard
        assert f"fixed_item_id = {fixed_id}" in guard
        assert f"runtime_item_id = {runtime_id}" in guard
        assert f"story_flag = {story}" in guard

    assert "EQUIPPED_MANTLES_RUNTIME_ITEM_ID = 408" in guard
    assert "EQUIPPED_MANTLES_FIXED_ITEM_ID = 409" in guard
    assert "EQUIPPED_MANTLES_FIX_INDEX = 10" in guard
    assert "setItemFoundFlag(app.ItemDef.ID)" in guard
    assert "story_save_writes=false" in client
    assert "ghillie_vanilla=true" in client


def test_mantle_proxy_408_gate_is_exact_and_ap_owned_only():
    guard = read("client/AP_CLIENT/MantleGuard.lua")
    hook = guard.split("local function install_equipped_mantles_enable_hook", 1)[1].split(
        "local function display_list_contains", 1
    )[0]

    assert 'isEnableFixItem(app.ItemDef.ID, System.Boolean, System.Int32)' in hook
    assert 'isEnableFixItem(app.user_data.FixItems.cData, System.Boolean, System.Int32)' in hook
    assert "EQUIPPED_MANTLES_RUNTIME_ITEM_ID" in hook
    assert "EQUIPPED_MANTLES_FIX_INDEX" in hook
    assert "any_received_mantle()" in hook
    assert "sdk.to_ptr(1)" in hook
    assert "save_write=false" in hook
    assert "setFixItemVisible" not in guard
    assert "STORY_000140" not in guard


def test_mantle_production_change_equipment_and_use_gates_are_kept():
    guard = read("client/AP_CLIENT/MantleGuard.lua")

    for symbol in [
        "install_display_list_hook",
        "install_equip_list_prune_hook",
        "install_equip_hover_hook",
        "install_equip_confirm_hook",
        "install_ui_hook",
        "install_start_hook",
        "install_action_hook",
        "install_pull_on_hook",
        "install_effective_timer_hook",
        "install_update_hook",
    ]:
        assert symbol in guard

    assert "exempt_context" in guard
    assert "Main/story, Challenge" not in guard  # old research prose is gone
    assert "package_view_hook" not in guard
    assert "package_bitset_hook" not in guard
    assert "force_open_hook" not in guard
    assert "category_prebuild_hook" not in guard
    assert "main_equip_view_hook" not in guard
    assert "normalize_active_skill_list" not in guard
    assert "sync_mantle_equip_index" not in guard


def test_mantle_equip_guard_clears_stale_candidate_before_shared_plboxdecide():
    guard = read("client/AP_CLIENT/MantleGuard.lua")

    assert 'controller:call("get__SelectEquipIndex()")' in guard
    assert "MANTLE_EQUIP_STALE_CANDIDATE_CLEARED" in guard
    assert "Guard.equip_candidate = nil" in guard

    confirm = guard.split("local function install_equip_confirm_hook", 1)[1].split(
        "local function install_ui_hook", 1
    )[0]
    assert "equip_selection_index(controller)" in confirm
    assert '_CurrentSelectEquipIndex' not in confirm
    assert "current_equip_index ~= candidate.equip_index" in confirm
    assert "Guard.equip_candidate = nil" in confirm
    assert "SKIP_ORIGINAL" in confirm


def test_mantle_character_load_reconcile_keeps_reward_state_without_equip_save_writes():
    guard = read("client/AP_CLIENT/MantleGuard.lua")

    assert "LOAD_RECONCILE_DELAYS = { 30, 120, 300 }" in guard
    assert "update_character_load_reconcile()" in guard
    assert "sync_received_mantle_data(reason, force_reload == true)" in guard
    assert "int_array_set" not in guard
    assert "MANTLE_EQUIP_INDEX_" not in guard


def test_mantle_scout_is_not_installed_by_default_dev_update():
    dev = read("scripts/update_local_dev.cmd")
    updater = read("scripts/update_local_test.ps1")
    manifest = read("release_manifest.json")

    assert "-InstallStep16MantleScout" not in dev
    assert "InstallStep16MantleScout" in updater
    assert "step16_mantle_scout.lua" not in manifest.split('"runtime_files"', 1)[1].split(
        '"legacy_runtime_files"', 1
    )[0]


def test_bazaar_prefers_static_shop_data_with_runtime_diagnostic_fallback():
    bazaar = read("client/AP_CLIENT/Bazaar.lua")
    client = read("client/MHWildsAP.lua")

    assert "RUNTIME_MUTATION_ENABLED" not in bazaar
    assert "install_item_shop_preload_hook()" in bazaar
    assert "install_shop_build_hooks()" in bazaar
    assert 'gui_td:get_method("setupParts()")' in bazaar
    assert 'gui_td:get_method("setupBuyMode()")' in bazaar
    assert 'store_td:get_method("setupList()")' in bazaar
    assert 'attempt_live_expand("GUI090100.setupParts/pre")' in bazaar
    assert 'attempt_live_expand("GUI090100PartsStoreList.setupList/pre")' in bazaar
    assert "BAZAAR_STORE_LIST" in bazaar
    assert "per_frame=false" in bazaar
    assert "lifecycle=before_game_start" in client
    assert "static_shop_detection=true" in client
    assert "runtime_fallback=diagnostic" in client
    assert "visible_consumer_not_ItemShopData" not in client


def test_bazaar_matches_shop_tweaks_v11_category_semantics():
    bazaar = read("client/AP_CLIENT/Bazaar.lua")

    # The exact generated allowlist, not broad category membership, controls fallback.
    assert "return Bazaar.mode == 1 and ON_FIXED[tonumber(fixed_item_id)] == true" in bazaar
    assert "and ON_FIXED[fixed_item_id] == true" in bazaar
    assert "table.sort(rows" in bazaar
    assert 'row:set_field("_Index", zero_index)' in bazaar
    assert 'row:set_field("_StoryPackage", story_invalid)' in bazaar


def test_bazaar_shop_tweaks_blacklist_uses_fixed_id_domain():
    bazaar = read("client/AP_CLIENT/Bazaar.lua")

    # Representative source blacklist entries translated through ItemId EnumMaker
    # to ItemDef.ID_Fixed. These deliberately differ from runtime IDs.
    for fixed_id in (17, 38, 39, 40, 52, 69, 278, 813, 815, 676, 682, 630, 838):
        assert f"[{fixed_id}]=true" in bazaar
    assert "[184]=true" in bazaar  # PARA_POD GetMode exclusion.


def test_bazaar_mode_is_persisted_before_static_shop_initialization():
    bazaar = read("client/AP_CLIENT/Bazaar.lua")

    initialize = bazaar.split("function Bazaar.initialize", 1)[1].split(
        "function Bazaar.update", 1
    )[0]
    assert initialize.index("load_bootstrap_mode()") < initialize.index(
        "install_item_shop_preload_hook()"
    )
    assert "save_bootstrap_mode(requested)" in initialize
    assert "restart_required" in initialize
    assert "BAZAAR_RESTART_REQUIRED" in initialize

    update = bazaar.split("function Bazaar.update", 1)[1].split(
        "function Bazaar.draw_ui", 1
    )[0]
    assert "apply()" not in update
    assert "No per-frame mutation/retry loop" in update


def test_bazaar_remains_fail_open_and_never_touches_save_inventory():
    bazaar = read("client/AP_CLIENT/Bazaar.lua")

    preload = bazaar.split("local function preload_patch_item_shop", 1)[1].split(
        "local function install_item_shop_preload_hook", 1
    )[0]
    assert 'object_type_name(shop) ~= "app.user_data.ItemShopData"' in preload
    assert "BAZAAR_PRELOAD_FAILED" in preload
    assert "setItemFoundFlag" not in bazaar
    assert "SaveDataManager" not in bazaar


def test_mantle_production_contract_has_single_constant_block_and_itembar_proxy_gate():
    guard = read("client/AP_CLIENT/MantleGuard.lua")

    assert guard.count("local UNLOCK_RETRY_FRAMES = 300") == 1
    assert guard.count("local LOAD_RECONCILE_DELAYS = { 30, 120, 300 }") == 1
    assert "This single vanilla gate feeds both Radial customization and the field Item Bar." in guard
    assert "install_equipped_mantles_enable_hook()" in guard
    assert "EQUIPPED_MANTLES_RUNTIME_ITEM_ID = 408" in guard


def test_zenny_only_crafting_is_seed_option_and_runtime_only():
    options = read("ap_world/options.py")
    world = read("ap_world/world.py")
    client = read("client/MHWildsAP.lua")
    runtime = read("client/AP_CLIENT/ZennyCrafting.lua")
    manifest = read("release_manifest.json")

    assert "class ZennyOnlyCrafting(Toggle)" in options
    assert "zenny_only_crafting: ZennyOnlyCrafting" in options
    assert '"zenny_only_crafting": bool(self.options.zenny_only_crafting.value)' in world
    assert 'require("AP_CLIENT/ZennyCrafting")' in client
    assert "ZENNY_CRAFTING_POLICY" in client
    assert '"client/AP_CLIENT/ZennyCrafting.lua"' in manifest
    assert "_ItemNum" in runtime
    assert '"_ArmorRecipe"' in runtime
    assert '"_ArmorSpUpgradeRecipe"' in runtime
    assert '"_AmuletRecipe"' in runtime
    assert '"_RodInsectRecipeData"' in runtime
    assert '"_OtomoEquipRecipe"' in runtime
    for weapon in (
        "Bow", "ChargeAxe", "GunLance", "Hammer", "HeavyBowgun", "Lance",
        "LightBowgun", "LongSword", "Rod", "ShortSword", "SlashAxe",
        "Tachi", "TwinSword", "Whistle",
    ):
        assert f'"_Weapon{weapon}Recipe"' in runtime
    assert "zenny_unchanged=true" in runtime
    assert "restore_all()" in runtime
    assert "ZennyCrafting.shutdown()" in client

    # Primitive System.Int32[] values must use REFramework direct indexing.
    # get_element() can box them as ValueType and caused the live false-positive
    # ZENNY_ONLY_APPLIED tables=19 rows=0 material_slots=0.
    direct_read = 'local value = quiet(function() return values[index] end)'
    boxed_read = 'return quiet(function() return values:get_element(index) end)'
    assert direct_read in runtime
    assert runtime.index(direct_read) < runtime.index(boxed_read)
    assert 'function() values[index] = value end' in runtime
    assert "for index, entry in pairs(table_info.values) do" in runtime
    assert "recipe arrays resolved but no vanilla material quantities were patched" in runtime
    assert "post-write verify failed" in runtime
    assert '"mValue"' in runtime
    assert '"m_value"' in runtime


def test_retired_streamlined_transitions_are_inert_but_seed_compatible():
    options = read("ap_world/options.py")
    world = read("ap_world/world.py")
    client = read("client/MHWildsAP.lua")
    runtime = read("client/AP_CLIENT/StreamlinedTransitions.lua")
    manifest = read("release_manifest.json")
    archive = read(
        "research/transition_skip_2026_12_16/StreamlinedTransitions_legacy.lua"
    )
    notes = read("docs/TRANSITION_ARCHIVE.md")

    # Old 0.0.24 seeds and user YAMLs retain the option with no protocol bump.
    assert "class StreamlinedTransitions(Toggle)" in options
    assert "default = 0" in options
    assert "Deprecated compatibility option" in options
    assert "streamlined_transitions: StreamlinedTransitions" in options
    assert '"streamlined_transitions": bool(self.options.streamlined_transitions.value)' in world

    # Overwriting the production module prevents legacy script hooks from
    # surviving client upgrades, including an old true flag in slot_data.
    assert 'require("AP_CLIENT/StreamlinedTransitions")' in client
    assert '"client/AP_CLIENT/StreamlinedTransitions.lua"' in manifest
    assert "TRANSITION_POLICY disabled=true" in client
    assert "retired = true" in runtime
    assert "legacy_yaml_ignored=true hooks=0" in runtime
    assert "sdk.hook(" not in runtime
    assert "sdk.find_type_definition" not in runtime
    assert "requestSkip" not in runtime
    assert "sdk.float_to_ptr" not in runtime
    assert "function StreamlinedTransitions.initialize(_ap_core)" in runtime

    # Research is preserved but never loaded by production or the APWorld.
    assert "STORY_RIDE_WINDOWS" in archive
    assert "STORY_RIDE_SPEED_MULTIPLIER = 6.0" in archive
    assert "sdk.float_to_ptr(boosted)" in archive
    assert "2026-12-16" in notes
    assert "Balahara" in notes
    assert "Quematrice" in notes
    assert "not part of the production" in notes


def test_archipelago_notifications_have_distinct_native_and_overlay_identity():
    notifications = read("client/AP_CLIENT/Notifications.lua")

    assert 'AP_TEXT_PREFIX = "[AP] "' in notifications
    assert 'AP_ACCENT_OPEN = \'<COLOR preset="TXT_Accent">\'' in notifications
    assert "ap_native_title(title)" in notifications
    assert "plain_title = tostring(title or \"ARCHIPELAGO\")" in notifications
    assert "title = ap_native_title(plain_title)" in notifications
    assert 'title = ap_native_title("ARCHIPELAGO")' in notifications
    assert "fallback_text = AP_TEXT_PREFIX .. body" in notifications
    assert "AP text notices: native titled LOG_0132 + TXT_Accent [AP] title" in notifications
    assert "local ap_accent =" in notifications
    assert "local danger =" in notifications


def test_evasion_mantle_effect_scout_uses_exact_native_buff_boundary():
    scout = read("debug_tools/step16_mantle_effect_scout.lua")
    updater = read("scripts/update_local_test.ps1")
    dev = read("scripts/update_local_dev.cmd")

    assert 'get_method("startAskill004PowerBuff()")' in scout
    assert 'get_method("getCalcAttackRate(System.Boolean)")' in scout
    assert '"EVASION_POWER_BUFF_TRIGGERED"' in scout
    assert '"EVASION_ATTACK_RATE"' in scout
    assert "expected_vanilla_attack_rate = 1.2" in scout
    assert "expected_vanilla_duration = 10.0" in scout
    assert "InstallStep16MantleEffectScout" in updater
    assert "step16_mantle_effect_scout.lua" in updater
    assert "-InstallStep16MantleEffectScout" in dev


def test_smithy_scout_searches_disabled_row_visual_state():
    scout = read("debug_tools/step16_smithy_scout.lua")
    for keyword in (
        "enable", "disable", "valid", "invalid", "available", "unavailable",
        "lock", "state", "gray", "grey", "color", "alpha",
    ):
        assert f'"{keyword}"' in scout

    assert '"via.gui.SelectItem"' in scout
    assert 'item:call("get_Enabled")' in scout
    assert 'item:call("get_ListIndex")' in scout
    assert "snapshot._SelectItem = selected" in scout
    assert "schema_version = 4" in scout
    assert "state.dirty and state.frame % 120 == 0" in scout


def test_bazaar_shop_tweaks_v11_rejected_names_and_targeted_mutation():
    bazaar = read("client/AP_CLIENT/Bazaar.lua")
    client = read("client/MHWildsAP.lua")

    assert 'SHOP_TWEAKS_VERSION = "1.11"' in bazaar
    assert "Synthlight/RE-Editor" in bazaar
    assert "QUEST_SUPPLY_FIXED" in bazaar
    assert "quest_supply_filter=true" in bazaar
    for fixed_id in (120, 121, 122, 123, 124, 198, 199, 200, 201, 202, 203, 204, 205, 206, 207, 209, 210, 458):
        assert f"[{fixed_id}]=true" in bazaar
    for fixed_id in (100, 280, 283, 284, 476, 690):
        assert f"[{fixed_id}]=true" in bazaar
    assert "catalog_item_allowed(fixed_id)" in bazaar
    assert "catalog_item_allowed(fixed_item_id)" in bazaar
    assert "local function apply()" not in bazaar
    assert "BAZAAR_MENU81_STATE" in bazaar
    assert "external_static_shop" in bazaar
    assert "source=generated_static_ItemShopData+ItemData" in client
    assert "per_frame=false" in client
    assert "monster_hunt_materials=false" in client


def test_bazaar_does_not_loop_restarts_after_a_preload_miss():
    bazaar = read("client/AP_CLIENT/Bazaar.lua")

    assert "preload_missed = false" in bazaar
    assert "Bazaar.restart_required = Bazaar.bootstrap_mismatch" in bazaar
    assert "BAZAAR_PRELOAD_MISSED" in bazaar
    assert "requested_mode_was_armed_at_startup_but_ItemShopData_onLoad_was_not_intercepted" in bazaar
    assert "Install/enable the matching RC1 loose ItemShopData" in bazaar


def test_bazaar_matches_shop_tweaks_without_extra_maxcount_filter():
    bazaar = read("client/AP_CLIENT/Bazaar.lua")
    preload = bazaar.split("local function preload_patch_item_shop", 1)[1].split(
        "local function install_item_shop_preload_hook", 1
    )[0]

    assert "get_MaxCount" not in preload
    assert "Shop Tweaks v1.11 does not filter candidates on ItemData.MaxCount" in preload


def test_bazaar_scout_always_tests_direct_userdata_and_auto_saves_menu81():
    scout = read("debug_tools/step16_bazaar_scout.lua")

    direct = scout.split("local function try_direct_userdata", 1)[1].split(
        "local function follow_fields", 1
    )[0]
    assert "if captured[which] ~= nil then return true end" not in direct
    assert "direct_objects" in scout
    assert "BAZAAR_DIRECT_USERDATA" in scout
    assert "direct_runtime" in scout
    assert "object_graphs" in scout
    assert "managed_object_graph" in scout
    assert "BAZAAR_AUTO_SCAN menu_id=" in scout
    assert 'try_direct_userdata("item_shop")' in scout
    assert 'try_direct_userdata("item_data")' in scout


def test_bazaar_scout_traces_real_item_shop_submenus_and_gui_controllers():
    scout = read("debug_tools/step16_bazaar_scout.lua")

    assert '"app.GUI090100"' in scout
    assert '"app.GUI090500"' in scout
    assert "install_shop_gui_type_probe" in scout
    assert "BAZAAR_SHOP_GUI_INSTANCE" in scout
    assert "menu_id == 81 or menu_id == 82" in scout
    assert "MENU_0080" in scout
    assert "MENU_0081" in scout
    assert "story_gate_snapshots" in scout
    assert "BAZAAR_STORY_GATE_SNAPSHOT" in scout


def test_bazaar_scout_rejects_shared_excel_false_captures():
    scout = read("debug_tools/step16_bazaar_scout.lua")
    capture = scout.split("capture = function", 1)[1].split(
        "local function try_direct_userdata", 1
    )[0]

    assert 'expected = which == "item_shop"' in capture
    assert '"app.user_data.ItemShopData"' in capture
    assert '"app.user_data.ItemData"' in capture
    assert "BAZAAR_CAPTURE_IGNORED" in capture


def test_bazaar_preload_miss_ungates_only_existing_vanilla_rows():
    bazaar = read("client/AP_CLIENT/Bazaar.lua")

    assert "local function ungate_live_vanilla_rows" in bazaar
    assert "BAZAAR_LIVE_UNGATE" in bazaar
    assert 'row:set_field("_StoryPackage", invalid_fixed)' in bazaar
    assert 'row:call("onLoad()")' in bazaar
    assert 'ungate_live_vanilla_rows("slot_connected_preload_missed")' in bazaar
    assert "save_write=false resize=false" in bazaar
    assert "live_story_ungate_fallback=true" in bazaar


def test_bazaar_scout_has_no_per_frame_or_broad_gui090_runtime_hooks():
    scout = read("debug_tools/step16_bazaar_scout.lua")

    install = scout.split("local function install_gui_probe", 1)[1].split(
        "local function scan_impl", 1
    )[0]
    assert 'td:get_method("guiUpdate()")' not in install
    assert "menu_transitions_only" in install
    assert "BAZAAR_SHOP_GUI_PROBE disabled=true reason=performance_safety" in scout


def test_bazaar_scout_caps_per_item_console_spam():
    scout = read("debug_tools/step16_bazaar_scout.lua")

    assert "gui_probe.consumer_log_count <= 32" in scout
    assert "BAZAAR_MENU81_CONSUMER_LOG_SUPPRESSED limit=32 retained_events=160" in scout
    assert "gui_probe.shop_row_log_count <= 48" in scout
    assert "BAZAAR_MENU81_SHOP_ROW_LOG_SUPPRESSED limit=48 retained_events=240" in scout


def test_bazaar_pairs_runtime_and_fixed_item_ids_by_enum_name():
    bazaar = read("client/AP_CLIENT/Bazaar.lua")

    assert 'enum_name_values("app.ItemDef.ID")' in bazaar
    assert 'enum_name_values("app.ItemDef.ID_Fixed")' in bazaar
    assert 'domains.by_name["ITEM_0000"]' in bazaar
    assert "BAZAAR_ID_DOMAIN_MAP" in bazaar
    catalog = bazaar.split("local function item_catalog_metadata", 1)[1].split(
        "local function set_row_runtime_item_id", 1
    )[0]
    assert 'item, {"get_ItemId()", "get_ItemId"}' in catalog
    assert 'field(item, "_ItemId")' not in catalog


def test_bazaar_live_buy_rehydrates_serialized_rows_before_final_store_list():
    bazaar = read("client/AP_CLIENT/Bazaar.lua")
    live = bazaar.split("local function apply_live_shop_before_buy", 1)[1].split(
        "local function install_buy_mode_hook", 1
    )[0]

    assert 'record.row:set_field("_Index", zero_index)' in live
    assert 'record.row:set_field("_ItemId", record.fixed_id)' in live
    assert 'record.row:set_field("_StoryPackage", constants.story_invalid_fixed)' in live
    assert 'record.row:call("onLoad()")' in live
    assert "set_row_runtime_item_id(record.row, record.runtime_id)" in live
    assert 'shop:set_field("_Values", replacement)' in live
    assert 'shop:call("onLoad()")' in live
    assert "save_write=false" in live
    assert "getDataByIndex(System.Int32)" in live


def test_bazaar_scout_exposes_id_domains_without_reintroducing_frame_hooks():
    scout = read("debug_tools/step16_bazaar_scout.lua")

    assert '"app.ItemDef.ID"' in scout
    assert '"app.ItemDef.ID_Fixed"' in scout
    assert '"app.GUI090100PartsStoreList"' in scout
    install = scout.split("local function install_gui_probe", 1)[1].split(
        "local function scan_impl", 1
    )[0]
    assert 'td:get_method("guiUpdate()")' not in install


def test_bazaar_item_valid_override_is_ap_added_only():
    bazaar = read("client/AP_CLIENT/Bazaar.lua")

    assert 'store_td:get_method("isItemValid(app.ItemDef.ID)")' in bazaar
    assert "Bazaar.added_runtime_ids[runtime_id] == true" in bazaar
    assert "BAZAAR_ITEM_VALID_FORCE" in bazaar
    assert "return sdk.to_ptr(1)" in bazaar
    assert "ap_added_only=true" in bazaar
    assert "Bazaar.item_valid_forced" in bazaar


def test_bazaar_store_list_hook_observes_final_item_list_without_frame_polling():
    bazaar = read("client/AP_CLIENT/Bazaar.lua")
    build = bazaar.split("local function install_shop_build_hooks", 1)[1].split(
        "local function menu_id_from_data", 1
    )[0]

    assert 'field(store, "_ItemList")' in bazaar
    assert "managed_list_count" in bazaar
    assert "BAZAAR_STORE_LIST" in bazaar
    assert "setupList/pre" in build
    assert "setupList/post" in build
    assert "guiUpdate()" not in build


def test_bazaar_final_list_is_injected_only_in_buy_context():
    bazaar = read("client/AP_CLIENT/Bazaar.lua")
    client = read("client/MHWildsAP.lua")

    assert "local function inject_final_buy_item_list" in bazaar
    assert 'Bazaar.store_mode_context ~= "buy"' in bazaar
    assert 'Bazaar.store_mode_context = "buy"' in bazaar
    assert 'Bazaar.store_mode_context = "sell"' in bazaar
    assert 'gui_td:get_method("setupSellMode()")' in bazaar
    assert "BAZAAR_FINAL_LIST_APPLIED" in bazaar
    assert "BAZAAR_FINAL_LIST_FAILED" in bazaar
    assert "restore_item_list" in bazaar
    assert "buy_context_only=true" in client
    assert "sell_fail_open=true" in client


def test_bazaar_final_list_uses_ap_added_runtime_ids_and_managed_list_api():
    bazaar = read("client/AP_CLIENT/Bazaar.lua")

    inject = bazaar.split("local function inject_final_buy_item_list", 1)[1].split(
        "local function store_list_snapshot", 1
    )[0]
    assert "Bazaar.added_runtime_ids[runtime_id] == true" in inject
    assert 'list:call("Add(app.ItemDef.ID)", runtime_id)' in bazaar
    assert 'list:call("Clear()")' in bazaar
    assert "snapshot_item_list" in bazaar
    assert "expected = before + #candidates" in inject
    assert "save_write=false" in inject


def test_bazaar_detects_and_validates_boot_loaded_static_asset():
    bazaar = read("client/AP_CLIENT/Bazaar.lua")
    client = read("client/MHWildsAP.lua")

    assert "local VANILLA_SHOP_ROWS = 26" in bazaar
    assert "local MODE_EXPECTED_ROWS" in bazaar
    for mode, rows in ((0, 26), (1, 292)):
        assert f"[{mode}] = {rows}" in bazaar
    assert "local function detect_external_static_shop" in bazaar
    assert "rows ~= expected" in bazaar
    assert "BAZAAR_STATIC_SHOP_MISMATCH" in bazaar
    assert "runtime_mutation_blocked=true" in bazaar
    assert "Bazaar.patched_instances[key] == true" in bazaar
    assert 'Bazaar.static_shop_source = "external_loose_ItemShopData"' in bazaar
    assert "BAZAAR_STATIC_SHOP_DETECTED" in bazaar
    assert 'if detect_external_static_shop(reason) then' in bazaar
    assert 'if Bazaar.static_shop_mismatch then' in bazaar
    assert 'if Bazaar.static_shop_detected then return true, "static_shop_owns_final_list" end' in bazaar
    assert "source=generated_static_ItemShopData+ItemData" in client


def test_dev_updater_reports_static_asset_and_supports_mode_override():
    updater = read("scripts/update_local_test.ps1")
    dev = read("scripts/update_local_dev.cmd")

    assert r"natives\STM\GameDesign\Facility\ItemShopData.user.3" in updater
    assert "MHWildsAP_bazaar_bootstrap.json" in updater
    assert "MHWildsAP_bazaar_dev_override.json" in updater
    assert "BazaarModeOverride" in updater
    for mode in ("off", "consumables", "consumables_ingredients", "materials", "everything"):
        assert f'"{mode}"' in updater
    assert "LooseFileLoader_Enabled" in updater
    assert "ItemShopData.user.3: FOUND" in updater
    assert "ItemShopData.user.3: MISSING" in updater
    assert "%*" in dev


def test_readme_documents_static_bazaar_boundary_and_no_third_party_bundle():
    player_guide = read("README.md")
    readme = read("DEVELOPMENT.md")

    assert "292 entries" in player_guide
    assert "LooseFileLoader_Enabled=true" in player_guide
    assert "Remove only the AP-generated" in player_guide
    assert "it is not the original Shop Tweaks download" in player_guide
    assert "DEVELOPMENT.md" in player_guide
    assert "boot-loaded `ItemShopData.user.3` layer" in readme
    assert "LooseFileLoader_Enabled=true" in readme
    assert "without bundling any third-party `.user.3` asset" in readme
    assert "scripts/generate_bazaar_shop.py" in readme
    assert "`on` -> 292 rows" in readme
    assert "quest-supply" in readme


def test_bazaar_static_generator_contract_and_supply_filter():
    import importlib.util

    generator_path = ROOT / "scripts" / "generate_bazaar_shop.py"
    spec = importlib.util.spec_from_file_location("mhwilds_bazaar_generator", generator_path)
    generator = importlib.util.module_from_spec(spec)
    assert spec.loader is not None
    spec.loader.exec_module(generator)

    source = generator.load_source_catalog()
    catalog = generator.load_catalog()
    expected_rows = {
        "consumables": 127,
        "consumables_ingredients": 148,
        "materials": 575,
        "everything": 676,
    }
    source_rows = {
        "consumables": 145,
        "consumables_ingredients": 166,
        "materials": 575,
        "everything": 694,
    }
    supply = set(generator.QUEST_SUPPLY_FIXED_IDS)
    assert supply == {
        120, 121, 122, 123, 124, 198, 199, 200, 201,
        202, 203, 204, 205, 206, 207, 209, 210, 458,
    }

    for mode, rows in expected_rows.items():
        source_variant = source["variants"][mode]
        variant = catalog["variants"][mode]
        expected_ids = [fixed_id for fixed_id in source_variant["ids"] if fixed_id not in supply]
        payload = generator.build_item_shop(variant["ids"])

        assert len(source_variant["ids"]) == source_rows[mode]
        assert variant["ids"] == expected_ids
        assert len(variant["ids"]) == rows
        assert variant["expected_rows"] == rows
        assert variant["source_expected_rows"] == source_rows[mode]
        assert variant["source_expected_sha256"] == source_variant["expected_sha256"]
        assert not supply.intersection(variant["ids"])
        assert generator.parse_item_shop(payload) == variant["ids"]


def test_bazaar_static_catalog_mode_relationships():
    import importlib.util

    generator_path = ROOT / "scripts" / "generate_bazaar_shop.py"
    spec = importlib.util.spec_from_file_location("mhwilds_bazaar_generator_relationships", generator_path)
    generator = importlib.util.module_from_spec(spec)
    assert spec.loader is not None
    spec.loader.exec_module(generator)
    catalog = generator.load_catalog()
    variants = catalog["variants"]
    consumables = variants["consumables"]["ids"]
    combo = variants["consumables_ingredients"]["ids"]
    materials = variants["materials"]["ids"]
    everything = variants["everything"]["ids"]
    ingredients = set(catalog["ingredient_only_additions"])

    assert len(consumables) == 127
    assert len(combo) == 148
    assert len(materials) == 575
    assert len(everything) == 676
    assert set(combo) - set(consumables) == ingredients
    assert set(everything) == set(combo) | set(materials)
    assert len(set(everything)) == len(everything)
    assert len(set(catalog["vanilla_fixed_ids"])) == 26


def test_bazaar_generator_is_source_only_and_dev_updater_uses_it():
    updater = read("scripts/update_local_test.ps1")
    dev = read("scripts/update_local_dev.cmd")
    generator = read("scripts/generate_bazaar_shop.py")

    assert "GenerateBazaarStatic" in updater
    assert "scripts\\generate_bazaar_shop.py" in updater
    assert "--mode $BazaarModeName --output $BazaarAssetPath" in updater
    assert "-GenerateBazaarStatic" in dev
    assert "does not redistribute any third-party binary asset" in generator

    # We intentionally ship source/catalog only, never Shop Tweaks' binary asset.
    assert not list(ROOT.rglob("ItemShopData.user.3"))


def test_bazaar_dev_override_does_not_overwrite_seed_bootstrap():
    bazaar = read("client/AP_CLIENT/Bazaar.lua")

    assert 'DEV_OVERRIDE_FILE = "MHWildsAP_bazaar_dev_override.json"' in bazaar
    assert "local function load_dev_override_mode()" in bazaar
    assert "BAZAAR_DEV_OVERRIDE_LOAD" in bazaar
    assert "BAZAAR_DEV_OVERRIDE_ACTIVE" in bazaar
    assert "Bazaar.dev_override_mode ~= nil and Bazaar.dev_override_mode or seed_requested" in bazaar
    assert "if Bazaar.dev_override_mode == nil then" in bazaar
    assert "bootstrap_save_skipped=true" in bazaar


def test_bazaar_off_mode_removes_recognized_generated_asset(tmp_path):
    import importlib.util

    generator_path = ROOT / "scripts" / "generate_bazaar_shop.py"
    spec = importlib.util.spec_from_file_location("mhwilds_bazaar_generator_off", generator_path)
    generator = importlib.util.module_from_spec(spec)
    assert spec.loader is not None
    spec.loader.exec_module(generator)

    catalog = generator.load_catalog()
    path = tmp_path / "ItemShopData.user.3"
    path.write_bytes(generator.build_item_shop(catalog["variants"]["everything"]["ids"]))
    assert generator.classify_existing(path.read_bytes(), catalog) == "everything"
    path.unlink()
    assert not path.exists()


def test_bazaar_updater_generates_off_as_absent_asset():
    updater = read("scripts/update_local_test.ps1")
    generator = read("scripts/generate_bazaar_shop.py")

    assert "if ($GenerateBazaarStatic)" in updater
    assert "if ($BazaarMode -eq 0)" in updater
    assert "mode off: generated Bazaar asset removed/absent." in updater
    assert 'if mode == "off":' in generator
    assert 'args.output.unlink()' in generator
    assert '"action": "remove"' in generator


def test_equipment_ui_refresh_scout_is_read_only_and_packaged_for_both_pcs():
    scout = read("debug_tools/step16_equipment_ui_refresh_scout.lua")
    updater = read("scripts/update_local_test.ps1")
    collector = read("scripts/collect_multi_results.ps1")
    pack = read("scripts/build_multiplayer_test_pack.py")
    manifest = read("release_manifest.json")

    assert "EQUIPMENT_UI_SNAPSHOT" in scout
    assert "Scan possible native refresh methods" in scout
    assert "ap_progression_changed" in scout
    assert "sdk.hook(" not in scout
    assert "SKIP_ORIGINAL" not in scout
    assert "set_field(" not in scout
    assert "Items.held[" not in scout
    assert "json.dump_file(OUTPUT_FILE" in scout
    assert "step16_equipment_ui_refresh_scout.lua" not in manifest
    assert "-InstallStep16EquipmentUIRefreshScout" not in pack  # ZIP needs no CLI option
    assert '"debug_tools/step16_equipment_ui_refresh_scout.lua"' in pack
    assert '"reframework/autorun/MHWildsAP_Step16EquipmentUIRefreshScout.lua"' in pack
    assert "InstallStep16EquipmentUIRefreshScout" in updater
    assert "MHWildsAP_step16_equipment_ui_refresh_scout.json" in collector
    assert "TEST G - IN-PLACE EQUIPMENT UI PROGRESSION REFRESH" in pack



def test_rc1_bazaar_on_exact_allowlist_and_legacy_migration():
    import importlib.util
    import re
    spec = importlib.util.spec_from_file_location("bazaar_rc1", ROOT / "scripts" / "generate_bazaar_shop.py")
    generator = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(generator)
    catalog = generator.load_catalog()
    on = catalog["variants"]["on"]["ids"]
    reference = catalog["variants"]["everything"]["ids"]
    assert len(on) == len(set(on)) == 292
    assert len(generator.ON_EXCLUDED_FIXED_IDS) == 384
    assert set(reference) - set(on) == generator.ON_EXCLUDED_FIXED_IDS
    assert set(catalog["vanilla_fixed_ids"]) <= set(on)
    assert not set(on) & generator.QUEST_SUPPLY_FIXED_IDS
    assert 838 not in on
    assert generator.parse_item_shop(generator.build_item_shop(on)) == on
    for mode in ("on", "true", "1", "2", "3", "4", "consumables",
                 "consumables_ingredients", "materials", "everything"):
        assert generator.normalize_mode(mode) == "on"
    for mode in ("0", "off", "false"):
        assert generator.normalize_mode(mode) == "off"
    for name in ("consumables", "consumables_ingredients", "materials", "everything", "on"):
        old_asset = generator.build_item_shop(catalog["variants"][name]["ids"])
        assert generator.classify_existing(old_asset, catalog) == name
    lua = read("client/AP_CLIENT/Bazaar.lua")
    allowlist = lua.split("local ON_FIXED = {", 1)[1].split("}", 1)[0]
    assert set(map(int, re.findall(r"\[(\d+)\]=true", allowlist))) == set(on)
    assert "n == 1 or n == 2 or n == 3 or n == 4" in lua
