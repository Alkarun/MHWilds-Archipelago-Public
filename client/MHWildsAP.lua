-- Monster Hunter Wilds Archipelago
-- Step 15 release hardening: compatibility quarantine + validated production runtime.

local MOD = "MHWildsAP"
local CLIENT_VERSION = "0.0.106"
local APWORLD_VERSION = "0.0.24"
local SLOT_PROTOCOL_VERSION = 14

local function info(message)
    log.info(string.format("[%s] %s", MOD, tostring(message)))
end

info("Loading client v" .. CLIENT_VERSION)
info("REFramework game name: " .. tostring(reframework:get_game_name()))
info("Lua runtime: " .. tostring(_VERSION))

local AP = require("AP_REF/core")
local Quests = require("AP_CLIENT/Quests")
local DeathLink = require("AP_CLIENT/DeathLink")
local Items = require("AP_CLIENT/Items")
local RewardsNative = require("AP_CLIENT/RewardsNative")
local Equipment = require("AP_CLIENT/EquipmentNative")
local WeaponEquipGuard = require("AP_CLIENT/WeaponEquipGuard")
local ArmorEquipGuard = require("AP_CLIENT/ArmorEquipGuardNative")
local EquipmentSetGuard = require("AP_CLIENT/EquipmentSetGuard")
local ForgeGuard = require("AP_CLIENT/ForgeGuard")
local MantleGuard = require("AP_CLIENT/MantleGuard")
local Bazaar = require("AP_CLIENT/Bazaar")
local ZennyCrafting = require("AP_CLIENT/ZennyCrafting")
local StreamlinedTransitions = require("AP_CLIENT/StreamlinedTransitions")
local Notifications = require("AP_CLIENT/Notifications")
local NetworkFeed = require("AP_CLIENT/NetworkFeed")
local Tracker = require("AP_CLIENT/Tracker")

AP.configure({
    game = "Monster Hunter Wilds",
    expected_world_version = APWORLD_VERSION,
    expected_protocol_version = SLOT_PROTOCOL_VERSION,
})

-- Physical save mutations are executed from a validated GUI update main-thread
-- boundary. ReceivedItems are journaled before a physical pack starts.
RewardsNative.initialize()

-- Hybrid HUD policy:
--   * native Wilds HUD for item pickups, progression/unlocks, hints and ItemSend;
--   * REFramework overlay only for refusals/errors because GUI020100 is hidden
--     by some full-screen equipment/inventory menus.
-- Register the ReceivedItems observer before Items so progression previews use
-- the pre-apply rarity state and reconnect replays stay suppressed.
Notifications.initialize(AP, Items)
NetworkFeed.initialize(AP, Notifications)
RewardsNative.set_notifications(Notifications)
Items.initialize(AP, RewardsNative, Notifications)
Equipment.initialize(AP, Items)
Notifications.bind_equipment(Equipment)
Tracker.initialize(AP, Items, Notifications)

-- Runtime-validated player-box hard gates. Keep rarity classification native:
-- weapon uses its serialized rare field; armor uses
-- EquipUtil.getRare(ArmorData.cData). Do not reintroduce the old late rollback
-- guards or ArmorDef.Rare(serialized-series) path.
WeaponEquipGuard.install(Equipment, Items, Notifications)
ArmorEquipGuard.install(Equipment, Items, Notifications)

-- Saved equipment sets bypass all per-item player-box confirmation hooks.
-- Runtime validation proved GUI080004MysetMenu.applyHunterEquip() is the true
-- commit boundary. We therefore disable applying saved equipment sets while an
-- AP slot is connected. The sets remain visible/editable; disconnected vanilla
-- play is untouched. Quest acceptance remains the final loadout validation.
EquipmentSetGuard.install(AP, Notifications)

-- Smithy defense-in-depth. Wilds can auto-keep an upgraded equipped weapon,
-- bypassing normal player-box confirmation. Block the forge/upgrade transaction
-- itself when its target rarity is above the current AP cap.
ForgeGuard.install(Equipment, Items, Notifications)
info("EQUIPMENT_POLICY quest_gate=true saved_sets_blocked_when_connected=true reserve_swap_hard_gate=false weapon_confirm_gate=true armor_confirm_gate=true talismans_unrestricted=true smithy_rarity_gate=true arena_accept_exempt=true")
info("FILLER_POLICY physical=true buff_any_rank=true heavy_sphere_any_rank=true supply_cache=false")
info("HUD_POLICY native_items=true native_progression=true native_info=true native_hints=true item_send_feed=true native_errors=false custom_error_overlay=true")
info("QUEST_CATALOG_POLICY canonical_english_titles=true runtime_titles_diagnostic_only=true events=60 challenge_runtime=10 challenge_checks=false rotating_events_seedable=false")
info("TRACKER_POLICY enabled=true production=true checked_source=server location_source=slot_data in_game_hints=LocationScouts_mode2 external_hints=PrintJSON_Hint hint_economy=lua_apclientpp")
info("QUEST_RANDOMIZER_POLICY apworld_mapping=true runtime_apply=seed_option experimental=true multiplayer_host_authoritative=true guest_check_suppressed_without_logical_sync=true eligible_categories=free+events same_stage=false cross_map=true same_phase=false difficulty=unbounded logical_check_identity=true main=false challenge=false arena=false")
info("DEATHLINK_POLICY option=true local_cart=hp_zero quest_fail=true multiplayer_fail_host_authoritative=true remote_cart=force_hp_zero echo_suppression=true shared_fail_dedupe=true coalesce_remote=true")
info("MANTLE_POLICY option=true combat_items=4 reward_mirror=HunterActiveSkillData+ItemFound proxy=408 proxy_gate=ItemUtil.isEnableFixItem change_equipment=display+prune+hover+confirm use_gate=ui+start+action+pull_on+effective+update character_load_reconcile=3pass story_save_writes=false ghillie_vanilla=true fixed_loadout_exempt=true")
info("BAZAAR_POLICY option=off|on legacy_enabled_modes=on source=generated_static_ItemShopData+ItemData lifecycle=before_game_start static_shop_detection=true exact_static_row_validation=26|292 dev_override_supported=true runtime_fallback=diagnostic final_list_fallback=AP_added_only buy_context_only=true sell_fail_open=true item_valid=AP_added_only exact_id_fixed_map=true per_frame=false sort=ItemData.SortId story_gate=INVALID shop_tweaks_semantics=v1.11+ap_supply_filter rejected_names=true quest_supply_items=false monster_hunt_materials=false fail_open=true")
info("ZENNY_CRAFTING_POLICY option=true runtime_only=true item_quantities=0 zenny_unchanged=true vanilla_unlock_flags=true rarity_guards=true restore_on_disconnect=true")
info("TRANSITION_POLICY disabled=true feature_retired=true legacy_yaml_ignored=true hooks=0")
info("MULTIPLAYER_RANDOMIZER_POLICY host_authoritative=true bounce_logical_sync=true request_response_sync=true guest_shared_check=true join_in_progress_resend=true")
info("COMPATIBILITY_POLICY world_version=" .. APWORLD_VERSION .. " protocol=" .. tostring(SLOT_PROTOCOL_VERSION) .. " incompatible_seed=quarantine_no_gameplay_handlers")

Quests.initialize(AP, Items, Equipment, Notifications)
MantleGuard.initialize(AP, Items, Quests, Notifications)
Bazaar.initialize(AP)
ZennyCrafting.initialize(AP)
StreamlinedTransitions.initialize(AP)
DeathLink.initialize(AP, Quests, Notifications)

AP.initialize()
Quests.install_hooks()

re.on_frame(function()
    AP.update()
    Items.update()
    Equipment.update()
    WeaponEquipGuard.update()
    ArmorEquipGuard.update()
    ForgeGuard.update()
    Quests.update()
    MantleGuard.update()
    Bazaar.update()
    ZennyCrafting.update()
    StreamlinedTransitions.update()
    DeathLink.update()
    Tracker.update()
    Notifications.update()
end)

-- UI only: diagnostics keep their original readouts and controls. Opening or
-- closing a tree node never changes the independently running gameplay hooks.
local function diagnostic_section(label, draw)
    if imgui.tree_node(label) then
        draw()
        imgui.tree_pop()
    end
end

local function draw_diagnostics()
    imgui.text("For support: re2_framework_log.txt in the Wilds game folder.")
    diagnostic_section("Connection and room", function()
        AP.draw_diagnostics_ui()
        NetworkFeed.draw_ui()
    end)
    diagnostic_section("Quests and DeathLink", function()
        Quests.draw_ui()
        DeathLink.draw_ui()
    end)
    diagnostic_section("Mantles, Bazaar and crafting", function()
        MantleGuard.draw_ui()
        Bazaar.draw_ui()
        ZennyCrafting.draw_ui()
        StreamlinedTransitions.draw_ui()
    end)
    diagnostic_section("Items and rewards", function()
        Items.draw_ui()
        RewardsNative.draw_ui()
    end)
    diagnostic_section("Equipment and smithy", function()
        Equipment.draw_ui()
        WeaponEquipGuard.draw_ui()
        ArmorEquipGuard.draw_ui()
        EquipmentSetGuard.draw_ui()
        ForgeGuard.draw_ui()
    end)
    diagnostic_section("Notifications and display tests", function()
        Notifications.draw_ui()
    end)
end

local function on_off(enabled)
    return enabled and "ON" or "OFF"
end

local function draw_player_options()
    local slot = AP.slot_data or {}
    local randomizer = type(slot.quest_randomizer) == "table" and slot.quest_randomizer.enabled == true
    imgui.text("Quest randomizer: " .. on_off(randomizer)
        .. " | DeathLink: " .. on_off(slot.death_link == true))
    local bazaar = Bazaar.mode == 0 and "OFF"
        or (Bazaar.static_shop_detected and "ON" or "ON (waiting for shop data)")
    if Bazaar.restart_required then bazaar = "restart required" end
    local crafting = not ZennyCrafting.requested and "OFF"
        or (ZennyCrafting.last_status == "active" and "ON" or "ON (waiting)")
    imgui.text("Bazaar: " .. bazaar .. " | Zenny-only crafting: " .. crafting)
    if MantleGuard.enabled then
        MantleGuard.draw_player_ui()
    else
        imgui.text("Combat mantles: OFF")
    end
end

local function draw_player_warnings()
    Quests.draw_warning_ui()
    Bazaar.draw_warning_ui()
    if Equipment.armed and Equipment.state and Equipment.state.status == "BLOCKED" then
        imgui.text("Equipment locked: " .. tostring(Equipment.state.last_reason or "Check your rarity caps."))
    end
    if MantleGuard.enabled and MantleGuard.last_unlock_error ~= nil then
        imgui.text("Mantle unlock error: " .. tostring(MantleGuard.last_unlock_error))
    end
    if ZennyCrafting.requested and ZennyCrafting.last_error ~= nil then
        imgui.text("Zenny-only error: " .. tostring(ZennyCrafting.last_error))
    end
    if NetworkFeed.last_error ~= nil then
        imgui.text("Room feed error: " .. tostring(NetworkFeed.last_error))
    end
end

re.on_draw_ui(function()
    if imgui.tree_node("Monster Hunter Wilds Archipelago") then
        imgui.text("Client: " .. CLIENT_VERSION)
        AP.draw_ui()
        Items.draw_warning_ui()

        local summary, checked
        if AP.slot_connected and AP.compatible then
            imgui.separator()
            summary, checked = Tracker.draw_summary_ui()
            draw_player_options()
            draw_player_warnings()
        end

        imgui.separator()
        Tracker.draw_ui(summary, checked)
        diagnostic_section("Diagnostics (support)", draw_diagnostics)
        imgui.tree_pop()
    end
end)

re.on_config_save(function()
    AP.save_config()
end)

re.on_script_reset(function()
    Notifications.clear()
    ZennyCrafting.shutdown()
    AP.shutdown()
end)

info("Loaded")