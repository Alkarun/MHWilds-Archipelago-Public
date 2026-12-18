from pathlib import Path
import json
import re

ROOT = Path(__file__).resolve().parents[1]


def read(relative: str) -> str:
    return (ROOT / relative).read_text(encoding="utf-8")


def test_manifest_and_client_world_versions_match():
    manifest = json.loads(read("ap_world/archipelago.json"))
    client = read("client/MHWildsAP.lua")

    assert manifest["game"] == "Monster Hunter Wilds"
    assert manifest["world_version"] == "0.0.24"
    assert 'APWORLD_VERSION = "0.0.24"' in client
    version = re.search(r'CLIENT_VERSION\s*=\s*"([^"]+)"', client)
    assert version is not None, "Runtime client must declare its version"
    assert re.fullmatch(r"\d+\.\d+\.\d+", version.group(1))
    readme = read("README.md")
    assert f"Client `{version.group(1)}`" in readme
    assert f"APWorld `{manifest['world_version']}`" in readme


def test_active_runtime_files_exist():
    required = [
        "ap_world/world.py",
        "ap_world/options.py",
        "ap_world/items.py",
        "ap_world/locations.py",
        "ap_world/progression_rules.py",
        "ap_world/quest_randomizer.py",
        "ap_world/rules.py",
        "ap_world/data/quest_catalog.json",
        "ap_world/data/canonical_quest_titles.json",
        "ap_world/data/quests.py",
        "client/MHWildsAP.lua",
        "client/AP_REF/core.lua",
        "client/AP_CLIENT/Items.lua",
        "client/AP_CLIENT/RewardsNative.lua",
        "client/AP_CLIENT/Quests.lua",
        "client/AP_CLIENT/DeathLink.lua",
        "client/AP_CLIENT/Notifications.lua",
        "client/AP_CLIENT/NetworkFeed.lua",
        "client/AP_CLIENT/Tracker.lua",
        "client/AP_CLIENT/EquipmentNative.lua",
        "client/AP_CLIENT/WeaponEquipGuard.lua",
        "client/AP_CLIENT/ArmorEquipGuardNative.lua",
        "client/AP_CLIENT/EquipmentSetGuard.lua",
        "client/AP_CLIENT/ForgeGuard.lua",
        "client/AP_CLIENT/MantleGuard.lua",
        "client/AP_CLIENT/Bazaar.lua",
        "client/AP_CLIENT/ZennyCrafting.lua",
        "client/AP_CLIENT/StreamlinedTransitions.lua",
    ]
    for relative in required:
        assert (ROOT / relative).is_file(), relative


def test_legacy_equipment_guards_are_not_loaded_by_client():
    client = read("client/MHWildsAP.lua")

    assert 'require("AP_CLIENT/EquipmentNative")' in client
    assert 'require("AP_CLIENT/WeaponEquipGuard")' in client
    assert 'require("AP_CLIENT/ArmorEquipGuardNative")' in client
    assert 'require("AP_CLIENT/EquipmentSetGuard")' in client
    assert 'require("AP_CLIENT/ForgeGuard")' in client
    assert 'require("AP_CLIENT/MantleGuard")' in client
    assert 'require("AP_CLIENT/Bazaar")' in client
    assert 'require("AP_CLIENT/ZennyCrafting")' in client
    assert 'require("AP_CLIENT/StreamlinedTransitions")' in client

    assert 'require("AP_CLIENT/Equipment")' not in client
    assert 'require("AP_CLIENT/EquipmentCommitGuard")' not in client
    assert 'require("AP_CLIENT/EquipmentSelectionGuard")' not in client
    assert 'require("AP_CLIENT/ArmorEquipGuard")' not in client


def test_runtime_keeps_validated_native_equipment_boundaries():
    client = read("client/MHWildsAP.lua")
    armor = read("client/AP_CLIENT/ArmorEquipGuardNative.lua")
    weapon = read("client/AP_CLIENT/WeaponEquipGuard.lua")
    equipment = read("client/AP_CLIENT/EquipmentNative.lua")
    equipment_sets = read("client/AP_CLIENT/EquipmentSetGuard.lua")
    quests = read("client/AP_CLIENT/Quests.lua")

    assert "EquipUtil" in armor
    assert "getRare" in armor
    assert "plBoxDecide" in armor
    assert "plBoxDecide" in weapon
    assert "applyHunterEquip" in equipment_sets
    assert "SKIP_ORIGINAL" in equipment_sets
    assert "install_reserve_swap_guard" not in client
    assert "can_accept_quest" in equipment
    assert "original_mission_type == 7" in quests
    assert "QUEST_ACCEPT_CHALLENGE_EXEMPT" in quests
    assert "original_mission_type == 8" in quests
    assert "QUEST_ACCEPT_ARENA_EXEMPT" in quests


def test_quest_catalog_runtime_counts():
    catalog = json.loads(read("ap_world/data/quest_catalog.json"))
    quests = catalog["quests"]

    assert catalog["mission_enum_count"] == 762
    assert catalog["valid_quest_count"] == 206
    assert len(quests) == 206

    counts: dict[int, int] = {}
    for quest in quests:
        mission_type = quest["mission_type"]
        counts[mission_type] = counts.get(mission_type, 0) + 1

    assert counts == {0: 37, 2: 95, 6: 60, 7: 10, 8: 4}


def test_locations_are_stable_and_catalog_driven():
    locations = read("ap_world/locations.py")
    world = read("ap_world/world.py")

    assert "LOCATION_ID_BASE + int(quest_id)" in locations
    assert "for quest in QUESTS" in locations
    assert "enabled_quests(self.options)" in world
    assert '"quest_locations": quest_locations' in world


def test_dev_yaml_uses_current_step16_options_only():
    yaml = read("MHWilds-Test.yaml")

    assert "Step 16 final regression" in yaml
    assert "low_rank_equipment_difficulty" not in yaml
    assert "challenge_quest_checks" not in yaml
    assert "event_quest_checks: true" in yaml
    assert "quest_randomizer: true" in yaml
    assert "mantle_items: true" in yaml
    assert "bazaar_items: on" in yaml
    assert "zenny_only_crafting: true" in yaml
    assert "streamlined_transitions: false" in yaml


def test_current_options_match_implemented_features():
    options = read("ap_world/options.py")
    world = read("ap_world/world.py")

    assert "low_rank_equipment_difficulty" not in options
    assert "free_quest_checks" in options
    assert "event_quest_checks" in options
    assert "challenge_quest_checks" not in options
    assert "arena_quest_checks" in options
    assert "quest_randomizer" in options
    assert "quest_randomizer_events" not in options
    assert "quest_randomizer_cross_map" not in options
    assert "quest_unlock_items" in options
    assert "mantle_items" in options
    assert "bazaar_items" in options
    assert "zenny_only_crafting" in options
    assert "streamlined_transitions" in options

    assert "enable_monster_checks" not in options
    assert "enable_weapon_licenses" not in options
    assert '"monster_locations"' not in world
    assert '"monster_licenses"' not in world
    assert '"weapon_licenses"' not in world


def test_progression_has_one_rarity_mapping_source():
    progression = read("ap_world/progression_rules.py")
    rules = read("ap_world/rules.py")

    assert "QUEST_LEVEL_TO_REQUIRED_RARITY" in progression
    assert "QUEST_LEVEL_TO_REQUIRED_RARITY" not in rules
    assert "progression_rules.required_rarity_for_randomized_quest" in rules
    assert "required_rarity_for_quest" in progression


def test_durable_quest_check_contract():
    quests = read("client/AP_CLIENT/Quests.lua")

    assert "MHWildsAP_quest_checks.json" in quests
    assert "CHECK_PENDING_SAVED" in quests
    assert "CHECK_CONFIRMED" in quests
    assert "CHECK_PENDING_CLEARED" in quests
    assert "server_has_checked" in quests


def test_seed_specific_tables_are_loaded_from_slot_data():
    quests = read("client/AP_CLIENT/Quests.lua")

    assert "cached_quest_locations = copy_mapping(slot_data.quest_locations)" in quests
    assert "cached_quest_permits = copy_mapping(slot_data.quest_permits)" in quests
    assert "AP.slot_data.quest_locations" in quests
    assert "AP.slot_data.quest_permits" in quests


def test_step11_physical_reward_contract_is_wired():
    client = read("client/MHWildsAP.lua")
    item_runtime = read("client/AP_CLIENT/Items.lua")
    rewards = read("client/AP_CLIENT/RewardsNative.lua")
    ap_items = read("ap_world/items.py")
    world = read("ap_world/world.py")

    assert 'require("AP_CLIENT/RewardsNative")' in client
    assert "ITEM_EFFECT_JOURNALED" in item_runtime
    assert "pending_effects" in item_runtime
    assert "changeItemBoxNum(app.ItemDef.ID, System.Int16)" in rewards
    assert "addMoney(System.Int32, System.Boolean)" in rewards
    assert "addPoint(System.Int32, System.Boolean)" in rewards
    assert '"Supply Cache"' not in ap_items
    assert "physical_filler_rewards" in world


def test_hybrid_wilds_hud_contract_is_wired():
    client = read("client/MHWildsAP.lua")
    notifications = read("client/AP_CLIENT/Notifications.lua")
    rewards = read("client/AP_CLIENT/RewardsNative.lua")

    assert "RewardsNative.set_notifications(Notifications)" in client
    assert "native_errors=false" in client
    assert "custom_error_overlay=true" in client
    assert "addSystemTextWithTitleLog(app.ChatDef.LOG_ID, ace.cGUIMessageInfo, ace.cGUIMessageInfo, System.Int32, System.Int32, System.Boolean)" in notifications
    assert "createItemLog(app.ItemDef.ID, System.Int16, app.ItemDef.ID)" in notifications
    assert "addSystemLog(System.String)" in notifications
    assert '"Progressive Weapon"' in notifications
    assert '"Progressive Armor"' in notifications
    assert "draw.filled_rect" in notifications
    assert "ERROR_OVERLAY_QUEUED" in notifications
    assert "addSystemTextLog(app.ChatDef.LOG_ID" not in notifications
    assert "set_notifications" in rewards
    assert "Notifications.show_item" in rewards


def test_global_room_feed_contract_is_wired():
    client = read("client/MHWildsAP.lua")
    feed = read("client/AP_CLIENT/NetworkFeed.lua")
    updater = read("scripts/update_local_test.ps1")

    assert 'require("AP_CLIENT/NetworkFeed")' in client
    assert "NetworkFeed.initialize(AP, Notifications)" in client
    assert 'extra.type == "ItemSend"' in feed
    assert 'extra.type == "Hint"' in feed
    assert "extra.receiving" in feed
    assert "network_item.player" in feed
    assert "network_item.item" in feed
    assert "network_item.location" in feed
    assert "get_player_game" in feed
    assert "get_item_name" in feed
    assert "get_location_name" in feed
    assert "Notifications.show_info" in feed
    assert "Notifications.show_progression" in feed
    assert "LocationScouts({location_id}, 0)" in feed
    assert "LocationChecks(" not in feed
    assert "a envoyé" in feed
    assert "NetworkFeed.lua" in updater


def test_step13_tracker_contract_is_production_wired():
    client = read("client/MHWildsAP.lua")
    tracker = read("client/AP_CLIENT/Tracker.lua")
    updater = read("scripts/update_local_test.ps1")

    assert 'require("AP_CLIENT/Tracker")' in client
    assert "Tracker.initialize(AP, Items, Notifications)" in client
    assert "Tracker.update()" in client
    assert "Tracker.draw_summary_ui()" in client
    assert "Tracker.draw_ui(summary, checked)" in client
    assert "AP.slot_data.quest_locations" not in tracker
    assert "slot_data.quest_locations" in tracker
    assert "slot_data.quest_categories" in tracker
    assert "checked_locations" in tracker
    assert "LocationScouts({row.location_id}, 2)" in tracker
    assert "LocationChecks" not in tracker
    assert "set_location_info_handler" in tracker
    assert "get_hint_points" in tracker
    assert "get_hint_cost_points" in tracker
    assert "state_filter" in tracker
    assert "search_query" in tracker
    assert "sort_mode" in tracker
    assert "Notifications.show_progression" in tracker
    assert "Items.get_weapon_rarity" in tracker
    assert 'client\\AP_CLIENT\\Tracker.lua' in updater
    assert 'Destination = "AP_CLIENT\\Tracker.lua"' in updater
    assert "production=true" in client
    assert "external_hints=PrintJSON_Hint" in client


def test_step14_randomizer_runtime_bridge_is_explicit_and_guarded():
    client = read("client/MHWildsAP.lua")
    updater = read("scripts/update_local_test.ps1")
    probe = read("debug_tools/step14_randomizer_probe.lua")
    world = read("ap_world/world.py")
    quests = read("client/AP_CLIENT/Quests.lua")
    randomizer = read("ap_world/quest_randomizer.py")

    assert "QUEST_RANDOMIZER_POLICY" in client
    assert "runtime_apply=seed_option" in client
    assert "experimental=true" in client
    assert "same_stage=false" in client
    assert "cross_map=true" in client
    assert "same_phase=false" in client
    assert "difficulty=unbounded" in client
    assert "DIFFICULTY_DELTA: Final[int | None] = None" in randomizer
    assert '"runtime_apply": randomizer_enabled' in world
    assert '"same_stage_required": randomizer_same_stage' in world
    assert '"events_enabled"' not in world
    assert '"cross_map"' not in world
    assert "cached_randomizer.runtime_apply" in quests
    assert "prepare_randomized_accept" in quests
    assert "QUEST_RANDOMIZER_APPLIED" in quests
    assert "fallback_stage_mismatch" in quests
    assert "fallback_difficulty_mismatch" in quests
    assert "difficulty_unbounded" in quests
    assert "queue_success(state.started_id, false)" in quests
    assert "InstallStep14RandomizerProbe" in updater
    assert "READ ONLY" in probe
    assert 'sdk.create_instance("app.cActiveQuestData", true)' in probe
    assert "LocationChecks(" not in probe
    assert "acceptQuest(" not in probe

def test_connection_compatibility_quarantines_mismatched_seeds():
    client = read("client/MHWildsAP.lua")
    core = read("client/AP_REF/core.lua")
    world = read("ap_world/world.py")

    assert 'SLOT_PROTOCOL_VERSION = 14' in client
    assert 'expected_protocol_version = SLOT_PROTOCOL_VERSION' in client
    assert '"protocol_version": 14' in world
    assert 'INCOMPATIBLE_SEED' in core
    assert 'COMPATIBILITY_QUARANTINE' in core
    assert 'ITEMS_IGNORED_INCOMPATIBLE_SEED' in core
    assert 'Core.compatible = false' in core
    assert 'Core.slot_data = nil' in core
    assert 'if not Core.compatible then' in core
    assert 'run_slot_connected_handlers(slot_data)' in core
