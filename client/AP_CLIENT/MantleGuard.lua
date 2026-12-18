-- Monster Hunter Wilds Archipelago - combat mantle ownership and use gates
--
-- Production contract:
--   * Ghillie Mantle remains fully vanilla.
--   * Rocksteady/Mending/Evasion/Corrupted are owned only through AP when the option is enabled.
--   * AP ownership mirrors the vanilla reward boundary: HunterActiveSkillData row gate + ItemFound.
--   * Equipped Mantles is the vanilla FixItem proxy (runtime 408 / fixed 409 / index 10).
--   * ItemUtil.isEnableFixItem is bridged only for proxy 408 when AP owns a combat mantle.
--     This single vanilla gate feeds both Radial customization and the field Item Bar.
--   * Change Equipment hides/prunes locked AP mantles.
--   * UI/start/action/pull-on/effective/update hooks are defense-in-depth against bypasses.
--   * No Wilds StoryFlag/StoryPackageFlag save bits are completed by AP.

local Guard = {
    AP = nil,
    Items = nil,
    Quests = nil,
    Notifications = nil,
    enabled = false,
    installed = false,

    ui_hook = false,
    start_hook = false,
    action_hook = false,
    pull_on_hook = false,
    effective_timer_hook = false,
    update_hook = false,
    equip_hover_hook = false,
    equip_confirm_hook = false,
    equip_list_hook = false,
    display_list_hook = false,
    equipped_mantles_enable_hook = false,

    equip_list_prune_count = 0,
    display_list_force_count = 0,
    equipped_mantles_enable_force_count = 0,
    equipped_mantles_enable_log = {},
    blocked_count = 0,
    last_block_key = nil,
    equip_candidate = nil,
    pending_skill = nil,

    controller_role_log = {},
    gate_trace_log = {},
    boundary_trace_log = {},
    controller_probe_tick = 0,
    controller_probe_signature = nil,

    unlock_status = {},
    unlock_frame = 0,
    active_skill_data = nil,
    active_skill_data_key = nil,
    original_story_flags = {},
    gate_sync_count = 0,
    item_found_sync_count = 0,
    last_unlock_error = nil,

    load_identity = nil,
    load_reconcile_due = {},
    load_reconcile_count = 0,
    load_reconcile_last = nil,
}

local PREFIX = "[MHWildsAP MantleGuard] "

local MANTLE_META = {
    [1] = { item = "Rocksteady Mantle", fixed_item_id = 626, runtime_item_id = 625, story_flag = 617, active_skill = "A_SKILL_002" },
    [2] = { item = "Mending Mantle",    fixed_item_id = 627, runtime_item_id = 626, story_flag = 618, active_skill = "A_SKILL_003" },
    [3] = { item = "Evasion Mantle",    fixed_item_id = 628, runtime_item_id = 627, story_flag = 619, active_skill = "A_SKILL_004" },
    [4] = { item = "Corrupted Mantle",  fixed_item_id = 629, runtime_item_id = 628, story_flag = 620, active_skill = "A_SKILL_005" },
}

local EQUIPPED_MANTLES_RUNTIME_ITEM_ID = 408
local EQUIPPED_MANTLES_FIXED_ITEM_ID = 409
local EQUIPPED_MANTLES_FIX_INDEX = 10


local function info(message) log.info(PREFIX .. tostring(message)) end

local function err(message) log.error(PREFIX .. tostring(message)) end

local UNLOCK_RETRY_FRAMES = 300
-- Character/save construction is staggered over several frames. Reconcile after
-- the local save + HunterCharacter identity becomes stable, then repeat twice to
-- survive late vanilla cache rebuilds or third-party item-loadout mods.
local LOAD_RECONCILE_DELAYS = { 30, 120, 300 }

local function quiet(fn)
    local ok, value = pcall(fn)
    if not ok then return nil end
    return value
end

local function managed(arg)
    if arg == nil then return nil end
    return quiet(function() return sdk.to_managed_object(arg) end)
end

local function skill_number(arg)
    if arg == nil then return nil end
    if type(arg) == "number" then return tonumber(arg) end
    local direct = tonumber(arg)
    if direct ~= nil then return direct end

    for _, name in ipairs({"_Value", "Value", "value__"}) do
        local nested = quiet(function() return arg:get_field(name) end)
        if nested ~= nil then
            local parsed = skill_number(nested)
            if parsed ~= nil then return parsed end
        end
    end

    local value = quiet(function() return sdk.to_int64(arg) end)
    return tonumber(value)
end

local function active_skill_from_data(data)
    if data == nil then return nil, nil end

    local raw = quiet(function() return data:call("get_ActiveSkillID()") end)
        or quiet(function() return data:get_field("_ActiveSkillID") end)
    local skill = skill_number(raw)
    if skill == nil and raw ~= nil then
        local serialized = quiet(function() return raw:get_field("_Value") end)
            or quiet(function() return raw:call("get_Value()") end)
        skill = skill_number(serialized)
    end

    -- HunterActiveSkillData stores the ACTIVE_SKILL enum value:
    -- A_SKILL_001=1 (Ghillie), A_SKILL_002=2 (Rocksteady) ... A_SKILL_005=5.
    -- mcActiveSkillController/AP use the zero-based runtime indices 0..4.
    -- Earlier equip-hover logging treated enum 5 as runtime skill 5, which made
    -- Corrupted look unmapped even though the row itself was correct.
    if skill ~= nil and skill >= 1 and skill <= 5 then
        skill = skill - 1
    end

    local index = quiet(function() return data:call("get_Index()") end)
        or quiet(function() return data:get_field("_Index") end)
    return skill, skill_number(index)
end

local function object_key(obj)
    if obj == nil then return nil end
    local address = quiet(function() return obj:get_address() end)
    return address ~= nil and tostring(address) or tostring(obj)
end

local function story_invalid_fixed()
    local td = sdk.find_type_definition("app.StoryPackageFlag.TYPE_Fixed")
    local field = td and quiet(function() return td:get_field("INVALID") end) or nil
    local value = field and quiet(function() return field:get_data(nil) end) or nil
    return skill_number(value) or -1
end

local function resolve_active_skill_data()
    local manager = quiet(function() return sdk.get_managed_singleton("app.VariousDataManager") end)
    if manager == nil then return nil, "VariousDataManager unavailable" end

    local setting = quiet(function() return manager:call("get_Setting()") end)
        or quiet(function() return manager:get_field("_Setting") end)
    if setting == nil then return nil, "VariousDataManager.Setting unavailable" end

    -- VariousDataManagerSetting._EquipDatas -> EquipDataSetting
    -- -> _HunterActiveSkillData is the exact live object consumed by GUI080001.
    local equip_data = quiet(function() return setting:get_field("_EquipDatas") end)
    if equip_data == nil then return nil, "EquipDataSetting unavailable" end

    local active_data = quiet(function() return equip_data:get_field("_HunterActiveSkillData") end)
    if active_data == nil then return nil, "HunterActiveSkillData unavailable" end

    local rows = quiet(function() return active_data:call("getDataNum()") end)
    rows = tonumber(rows)
    if rows == nil or rows < 4 then
        return nil, "HunterActiveSkillData rows unavailable: " .. tostring(rows)
    end

    quiet(function() active_data:add_ref_permanent() end)
    local key = object_key(active_data)
    if key ~= Guard.active_skill_data_key then
        Guard.original_story_flags = {}
        info(string.format(
            "MANTLE_DATA_RESOLVED address=%s rows=%d previous=%s",
            tostring(key), rows, tostring(Guard.active_skill_data_key)
        ))
    end
    Guard.active_skill_data = active_data
    Guard.active_skill_data_key = key
    return active_data, nil
end

local function active_row(data, index)
    if data == nil then return nil end
    return quiet(function()
        return data:call("getDataByIndex(System.Int32)", index)
    end) or quiet(function()
        return data:call("getDataByIndex", index)
    end)
end

local function row_story_fixed(row)
    return row and skill_number(quiet(function() return row:get_field("_StoryFlag") end)) or nil
end

local function row_story_runtime(row)
    return row and skill_number(quiet(function() return row:call("get_StoryFlag()") end)) or nil
end

local function write_row_story_gate(row, fixed_value)
    if row == nil then return false, "row nil" end
    local ok, write_error = pcall(function()
        row:set_field("_StoryFlag", fixed_value)
        row:call("onLoad()")
    end)
    if not ok then return false, tostring(write_error) end
    return true, nil
end

local function current_item_param()
    local manager = quiet(function() return sdk.get_managed_singleton("app.SaveDataManager") end)
    if manager == nil then return nil, "SaveDataManager unavailable" end
    local user_save = quiet(function() return manager:getCurrentUserSaveData() end)
    if user_save == nil then return nil, "current user save unavailable" end
    local item_param = quiet(function() return user_save:get_Item() end)
    if item_param == nil then return nil, "cItemParam unavailable" end
    return item_param, nil
end

local function row_runtime_item_id(row, fallback)
    local runtime_id = row and skill_number(
        quiet(function() return row:call("get_ItemId()") end)
        or quiet(function() return row:get_field("<ItemId>k__BackingField") end)
    ) or nil
    return runtime_id or tonumber(fallback)
end

local function item_found_flag(item_param, runtime_id)
    if item_param == nil or runtime_id == nil then return nil end
    local value = quiet(function()
        return item_param:call("getItemFoundFlag(app.ItemDef.ID)", runtime_id)
    end)
    if type(value) == "boolean" then return value end
    if type(value) == "number" then return value ~= 0 end
    return value
end

local function ensure_item_found(row, meta, reason)
    local item_param, item_error = current_item_param()
    if item_param == nil then return false, false, item_error end

    local runtime_id = row_runtime_item_id(row, meta.runtime_item_id)
    if runtime_id == nil then return false, false, "runtime ItemDef.ID unavailable" end

    local before = item_found_flag(item_param, runtime_id)
    local changed = false
    if before ~= true then
        local ok, write_error = pcall(function()
            item_param:call("setItemFoundFlag(app.ItemDef.ID)", runtime_id)
        end)
        if not ok then return false, false, tostring(write_error) end
        changed = true
    end

    local after = item_found_flag(item_param, runtime_id)
    local verified = after == true
    if changed and verified then Guard.item_found_sync_count = Guard.item_found_sync_count + 1 end
    if changed or not verified or reason ~= "periodic_sync" then
        info(string.format(
            "MANTLE_ITEM_FOUND item=%s runtime_id=%s before=%s after=%s changed=%s verified=%s reason=%s writes=%d",
            tostring(meta.item), tostring(runtime_id), tostring(before), tostring(after),
            tostring(changed), tostring(verified), tostring(reason), Guard.item_found_sync_count
        ))
    end
    return verified, changed, verified and nil or "ItemFound verify failed"
end

local function received_combat_mantle()
    if Guard.Items == nil or type(Guard.Items.has) ~= "function" then return false, nil end
    for skill = 1, 4 do
        local meta = MANTLE_META[skill]
        if Guard.Items.has(meta.item) then
            return true, meta.item
        end
    end
    return false, nil
end

local function ensure_equipped_mantles_proxy(reason)
    local held, source_item = received_combat_mantle()
    if not held then return true, false, nil end

    local item_param, item_error = current_item_param()
    if item_param == nil then return false, false, item_error end

    local before = item_found_flag(item_param, EQUIPPED_MANTLES_RUNTIME_ITEM_ID)
    local changed = false
    if before ~= true then
        local ok, write_error = pcall(function()
            item_param:call(
                "setItemFoundFlag(app.ItemDef.ID)",
                EQUIPPED_MANTLES_RUNTIME_ITEM_ID
            )
        end)
        if not ok then return false, false, tostring(write_error) end
        changed = true
    end

    local after = item_found_flag(item_param, EQUIPPED_MANTLES_RUNTIME_ITEM_ID)
    local verified = after == true
    if changed and verified then Guard.item_found_sync_count = Guard.item_found_sync_count + 1 end
    if changed or not verified or reason ~= "periodic_sync" then
        info(string.format(
            "MANTLE_RADIAL_PROXY item=Equipped Mantles runtime_id=%d fixed_id=%d fix_index=%d source_item=%s before=%s after=%s changed=%s verified=%s reason=%s writes=%d",
            EQUIPPED_MANTLES_RUNTIME_ITEM_ID, EQUIPPED_MANTLES_FIXED_ITEM_ID,
            EQUIPPED_MANTLES_FIX_INDEX, tostring(source_item), tostring(before),
            tostring(after), tostring(changed), tostring(verified), tostring(reason),
            Guard.item_found_sync_count
        ))
    end
    return verified, changed, verified and nil or "Equipped Mantles ItemFound verify failed"
end

local function sync_received_mantle_data(reason, force_parent_reload)
    if not Guard.enabled or Guard.Items == nil or type(Guard.Items.has) ~= "function" then
        return false
    end

    local data, resolve_error = resolve_active_skill_data()
    if data == nil then
        Guard.last_unlock_error = tostring(resolve_error)
        info("MANTLE_DATA_SYNC_DEFERRED reason=" .. tostring(resolve_error))
        return false
    end

    local invalid = story_invalid_fixed()
    local changed_any = false
    local found_changed_any = false
    local errors = {}

    for skill = 1, 4 do
        local meta = MANTLE_META[skill]
        local index = skill - 1
        local row = active_row(data, index)
        if row == nil then
            Guard.unlock_status[meta.item] = "row_missing"
            errors[#errors + 1] = meta.item .. ": row missing"
        else
            local before_fixed = row_story_fixed(row)
            if Guard.original_story_flags[index] == nil and before_fixed ~= nil
                and before_fixed ~= invalid then
                Guard.original_story_flags[index] = before_fixed
            end

            local held = Guard.Items.has(meta.item)
            local desired = held and invalid or Guard.original_story_flags[index]
            local changed = false

            -- Restore the vanilla static gate when switching to a slot that does
            -- not own this mantle; otherwise remove only the AP-owned row gate.
            if desired ~= nil and before_fixed ~= desired then
                local ok, write_error = write_row_story_gate(row, desired)
                if not ok then
                    errors[#errors + 1] = meta.item .. ": " .. tostring(write_error)
                else
                    changed = true
                    changed_any = true
                end
            end

            local after_fixed = row_story_fixed(row)
            local after_runtime = row_story_runtime(row)
            local verified = desired == nil
                or (tonumber(after_fixed) == tonumber(desired)
                    and tonumber(after_runtime) == tonumber(desired))

            local found_verified = true
            if held then
                local found_changed, found_error
                found_verified, found_changed, found_error = ensure_item_found(row, meta, reason)
                if found_changed then found_changed_any = true end
                if not found_verified then
                    errors[#errors + 1] = meta.item .. " ItemFound: " .. tostring(found_error)
                end
            end

            if held then
                Guard.unlock_status[meta.item] = (verified and found_verified)
                    and "AP reward mirrored" or "verify_failed"
            else
                Guard.unlock_status[meta.item] = verified and "vanilla gate" or "verify_failed"
            end

            if changed or not verified or not found_verified or reason ~= "periodic_sync" then
                info(string.format(
                    "MANTLE_DATA_GATE item=%s index=%d AP=%s original=%s before=%s desired=%s after_fixed=%s after_runtime=%s changed=%s verified=%s item_found=%s reason=%s",
                    tostring(meta.item), index, tostring(held),
                    tostring(Guard.original_story_flags[index]), tostring(before_fixed),
                    tostring(desired), tostring(after_fixed), tostring(after_runtime),
                    tostring(changed), tostring(verified), tostring(found_verified), tostring(reason)
                ))
            end
        end
    end

    local proxy_verified, proxy_changed, proxy_error =
        ensure_equipped_mantles_proxy(reason)
    if proxy_changed then found_changed_any = true end
    if not proxy_verified then
        errors[#errors + 1] = "Equipped Mantles proxy: " .. tostring(proxy_error)
    end

    if changed_any or force_parent_reload == true then
        -- HunterActiveSkillData owns the four cData rows. Re-run its normal
        -- load pass so any internal lookup used by Change Equipment is rebuilt.
        -- Character-load self-heal may request this even when the AP rows already
        -- verify correctly, because Wilds/other REFramework mods can rebuild
        -- downstream equipment caches after our first sync.
        local ok, load_error = pcall(function() data:call("onLoad()") end)
        if ok then
            info("MANTLE_DATA_CACHE_REBUILT route=HunterActiveSkillData.onLoad forced="
                .. tostring(force_parent_reload == true) .. " reason=" .. tostring(reason))
        else
            errors[#errors + 1] = "parent onLoad: " .. tostring(load_error)
        end
    end

    Guard.gate_sync_count = Guard.gate_sync_count + 1
    Guard.last_unlock_error = #errors > 0 and table.concat(errors, " | ") or nil
    if #errors > 0 then
        err("MANTLE_DATA_SYNC_FAILED " .. Guard.last_unlock_error)
        return false
    end

    if changed_any or found_changed_any or force_parent_reload == true or reason ~= "periodic_sync" then
        info(string.format(
            "MANTLE_DATA_SYNC_OK address=%s sync=%d row_changed=%s item_found_changed=%s reason=%s",
            tostring(Guard.active_skill_data_key), Guard.gate_sync_count,
            tostring(changed_any), tostring(found_changed_any), tostring(reason)
        ))
    end
    return true
end

local function ap_armed()
    return Guard.enabled
        and Guard.AP ~= nil
        and Guard.AP.slot_connected == true
        and Guard.AP.compatible == true
end

local function exempt_context()
    return Guard.Quests ~= nil
        and type(Guard.Quests.is_active) == "function"
        and Guard.Quests.is_active()
        and type(Guard.Quests.is_equipment_exempt) == "function"
        and Guard.Quests.is_equipment_exempt()
end

local function item_for_skill(skill)
    local row = MANTLE_META[tonumber(skill)]
    return row and row.item or nil
end

local function list_count(list)
    if list == nil then return nil end
    return tonumber(quiet(function() return list:call("get_Count()") end))
        or tonumber(quiet(function() return list:get_Count() end))
end

local function list_item(list, index)
    if list == nil then return nil end
    return quiet(function() return list:call("get_Item(System.Int32)", index) end)
        or quiet(function() return list:call("get_Item", index) end)
        or quiet(function() return list:get_Item(index) end)
end

local function equip_info_active_skill(entry)
    if entry == nil then return nil, nil end
    local data = quiet(function() return entry:call("get_ActiveSkill()") end)
        or quiet(function() return entry:get_field("_ActiveSkill") end)
    if data == nil then return nil, nil end
    return active_skill_from_data(data)
end

local function prune_locked_active_skill_list(list, reason)
    if list == nil or not ap_armed() or Guard.Items == nil
        or type(Guard.Items.has) ~= "function" then
        return false
    end

    local before = list_count(list)
    if before == nil then return false end

    local removed = {}
    for index = before - 1, 0, -1 do
        local entry = list_item(list, index)
        local skill = equip_info_active_skill(entry)
        local item = item_for_skill(skill)
        if item ~= nil and not Guard.Items.has(item) then
            local ok = pcall(function()
                list:call("RemoveAt(System.Int32)", index)
            end)
            if not ok then
                ok = pcall(function() list:call("RemoveAt", index) end)
            end
            if ok then
                removed[#removed + 1] = tostring(item) .. ":" .. tostring(skill)
            end
        end
    end

    if #removed > 0 then
        Guard.equip_list_prune_count = Guard.equip_list_prune_count + 1
        info(string.format(
            "MANTLE_EQUIP_LIST_PRUNE reason=%s before=%s after=%s removed=[%s] count=%d save_write=false",
            tostring(reason), tostring(before), tostring(list_count(list)),
            table.concat(removed, ","), Guard.equip_list_prune_count
        ))
        return true
    end
    return false
end

local function install_equip_list_prune_hook()
    local td = sdk.find_type_definition("app.GUI080001EquipBoxController")
    local method = td and quiet(function()
        return td:get_method("get__ActiveSkillDataList()")
    end) or nil
    if method == nil then
        info("MANTLE_EQUIP_LIST_PRUNE_HOOK_UNAVAILABLE method=GUI080001EquipBoxController.get__ActiveSkillDataList")
        return false
    end

    sdk.hook(method, function(args)
        local controller = managed(args[2])
        local list = controller and (
            quiet(function() return controller:get_field("<_ActiveSkillDataList>k__BackingField") end)
            or quiet(function() return controller:get_field("_ActiveSkillDataList") end)
        ) or nil
        if list ~= nil then prune_locked_active_skill_list(list, "getter/pre") end
        return sdk.PreHookResult.CALL_ORIGINAL
    end, function(retval)
        local list = managed(retval)
        if list ~= nil then prune_locked_active_skill_list(list, "getter/post") end
        return retval
    end)

    Guard.equip_list_hook = true
    info("MANTLE_EQUIP_LIST_PRUNE_HOOK_INSTALLED method=GUI080001EquipBoxController.get__ActiveSkillDataList runtime_only=true add_entries=false save_writes=false")
    return true
end

local function enum_value(type_name, field_name)
    local td = sdk.find_type_definition(type_name)
    local field = td and quiet(function() return td:get_field(field_name) end) or nil
    return field and skill_number(quiet(function() return field:get_data(nil) end)) or nil
end

local function any_received_mantle()
    if not ap_armed() or Guard.Items == nil or type(Guard.Items.has) ~= "function" then
        return false
    end
    for skill = 1, 4 do
        if Guard.Items.has(MANTLE_META[skill].item) then return true end
    end
    return false
end

local function fixitem_row_is_equipped_mantles(row)
    if row == nil then return false end
    local index = skill_number(
        quiet(function() return row:get_field("_Index") end)
        or quiet(function() return row:call("get_Index()") end)
    )
    if tonumber(index) == EQUIPPED_MANTLES_FIX_INDEX then return true end

    local item_id = skill_number(
        quiet(function() return row:get_field("<ItemId>k__BackingField") end)
        or quiet(function() return row:get_field("_ItemId") end)
        or quiet(function() return row:call("get_ItemId()") end)
    )
    return tonumber(item_id) == EQUIPPED_MANTLES_RUNTIME_ITEM_ID
end

local function install_equipped_mantles_enable_hook()
    local td = sdk.find_type_definition("app.ItemUtil")
    if td == nil then
        info("MANTLE_ENABLE_FIXITEM_HOOK_UNAVAILABLE type=app.ItemUtil")
        return false
    end

    local installed = 0
    local function install(signature, kind, target_from_args)
        local method = quiet(function() return td:get_method(signature) end)
        if method == nil then
            info("MANTLE_ENABLE_FIXITEM_HOOK_UNAVAILABLE method=" .. tostring(signature))
            return
        end

        local pending = false
        sdk.hook(method, function(args)
            pending = false
            if Guard.enabled and ap_armed() and any_received_mantle() then
                pending = target_from_args(args) == true
            end
            return sdk.PreHookResult.CALL_ORIGINAL
        end, function(retval)
            if not pending then return retval end
            pending = false

            local raw = quiet(function() return tonumber(sdk.to_int64(retval)) end)
            local original = raw ~= nil and (raw % 2) ~= 0 or nil
            if original ~= true then
                Guard.equipped_mantles_enable_force_count =
                    Guard.equipped_mantles_enable_force_count + 1
            end

            local key = tostring(kind) .. ":" .. tostring(original)
            if not Guard.equipped_mantles_enable_log[key] then
                Guard.equipped_mantles_enable_log[key] = true
                info(string.format(
                    "MANTLE_ENABLE_FIXITEM kind=%s item=%d fix_index=%d original=%s effective=true save_write=false forces=%d",
                    tostring(kind), EQUIPPED_MANTLES_RUNTIME_ITEM_ID,
                    EQUIPPED_MANTLES_FIX_INDEX, tostring(original),
                    Guard.equipped_mantles_enable_force_count
                ))
            end
            return sdk.to_ptr(1)
        end)
        installed = installed + 1
    end

    install(
        "isEnableFixItem(app.ItemDef.ID, System.Boolean, System.Int32)",
        "id",
        function(args)
            return tonumber(skill_number(args[2])) == EQUIPPED_MANTLES_RUNTIME_ITEM_ID
        end
    )
    install(
        "isEnableFixItem(app.user_data.FixItems.cData, System.Boolean, System.Int32)",
        "data",
        function(args)
            return fixitem_row_is_equipped_mantles(managed(args[2]))
        end
    )

    Guard.equipped_mantles_enable_hook = installed > 0
    info("MANTLE_ENABLE_FIXITEM_HOOK_INSTALLED overloads=" .. tostring(installed)
        .. " target_item=" .. tostring(EQUIPPED_MANTLES_RUNTIME_ITEM_ID)
        .. " target_fix_index=" .. tostring(EQUIPPED_MANTLES_FIX_INDEX)
        .. " ap_owned_only=true save_write=false")
    return Guard.equipped_mantles_enable_hook
end

local function display_list_contains(list, wanted)
    local count = list_count(list)
    if count == nil then return false end
    for i = 0, count - 1 do
        if tonumber(skill_number(list_item(list, i))) == tonumber(wanted) then
            return true
        end
    end
    return false
end

local function ensure_askill_display_list(selector, reason)
    if selector == nil or not any_received_mantle() then return false end
    local list = quiet(function() return selector:get_field("_CurrentDispEquipIndex") end)
    if list == nil then
        info("MANTLE_DISPLAY_LIST_FORCE_SKIPPED reason=" .. tostring(reason) .. " list=nil")
        return false
    end

    local askill = enum_value("app.EquipDef.EQUIP_INDEX", "ASKILL") or 8
    local before = list_count(list)
    if display_list_contains(list, askill) then
        info("MANTLE_DISPLAY_LIST_FORCE reason=" .. tostring(reason)
            .. " askill=" .. tostring(askill) .. " before=" .. tostring(before)
            .. " after=" .. tostring(before) .. " added=false already_present=true")
        return false
    end

    local ok, add_error = pcall(function()
        list:call("Add(app.EquipDef.EQUIP_INDEX)", askill)
    end)
    if not ok then
        ok, add_error = pcall(function() list:call("Add", askill) end)
    end

    local after = list_count(list)
    local present = display_list_contains(list, askill)
    if ok and present then Guard.display_list_force_count = Guard.display_list_force_count + 1 end
    info(string.format(
        "MANTLE_DISPLAY_LIST_FORCE reason=%s askill=%s before=%s after=%s added=%s present=%s count=%d error=%s",
        tostring(reason), tostring(askill), tostring(before), tostring(after),
        tostring(ok), tostring(present), Guard.display_list_force_count, tostring(ok and nil or add_error)
    ))
    return ok and present
end

local function install_display_list_hook()
    local td = sdk.find_type_definition("app.GUI080001EquipTypeSelect")
    local method = td and quiet(function() return td:get_method("onOpenBefore()") end) or nil
    if method == nil then
        info("MANTLE_DISPLAY_LIST_HOOK_UNAVAILABLE method=GUI080001EquipTypeSelect.onOpenBefore")
        return false
    end

    sdk.hook(method, function(args)
        local selector = managed(args[2])
        ensure_askill_display_list(selector, "onOpenBefore/pre")
        return sdk.PreHookResult.CALL_ORIGINAL
    end, nil)

    Guard.display_list_hook = true
    info("MANTLE_DISPLAY_LIST_HOOK_INSTALLED method=GUI080001EquipTypeSelect.onOpenBefore runtime_only=true save_writes=false")
    return true
end

local function trace_boundary(route, raw_skill, skill)
    local key = table.concat({
        tostring(route), tostring(raw_skill), tostring(skill), tostring(item_for_skill(skill))
    }, ":")
    if Guard.boundary_trace_log[key] then return end
    Guard.boundary_trace_log[key] = true
    info(string.format(
        "MANTLE_BOUNDARY_TRACE route=%s raw=%s raw_type=%s skill=%s mapped_item=%s",
        tostring(route), tostring(raw_skill), type(raw_skill), tostring(skill),
        tostring(item_for_skill(skill))
    ))
end

local function object_address(obj)
    if obj == nil then return nil end
    local address = quiet(function() return obj:get_address() end)
    return address ~= nil and tostring(address) or nil
end

local function master_hunter()
    local pm = quiet(function() return sdk.get_managed_singleton("app.PlayerManager") end)
    local master = pm and quiet(function() return pm:getMasterPlayer() end) or nil
    -- Public Wilds REFramework mods resolve the local HunterCharacter directly
    -- from PlayerManager.getMasterPlayer().get_Character().
    return master and quiet(function() return master:get_Character() end) or nil
end

local function log_controller_role(role, hunter_address, master_address, marker)
    local key = table.concat({
        tostring(role), tostring(hunter_address), tostring(master_address), tostring(marker)
    }, ":")
    if Guard.controller_role_log[key] then return end
    Guard.controller_role_log[key] = true
    info(string.format(
        "MANTLE_CONTROLLER role=%s hunter=%s master=%s marker=%s",
        tostring(role), tostring(hunter_address), tostring(master_address), tostring(marker)
    ))
end

local function local_controller(controller)
    if controller == nil then
        log_controller_role("unknown", nil, nil, "controller_nil")
        return false, "controller_nil", nil
    end

    local hunter = quiet(function() return controller:get_field("_Hunter") end)
    local local_hunter = master_hunter()
    local hunter_address = object_address(hunter)
    local master_address = object_address(local_hunter)
    if hunter == nil then
        log_controller_role("unknown", hunter_address, master_address, "hunter_nil")
        return false, "hunter_nil", nil
    end

    -- This is the path used by multiple working Wilds REFramework mods on this
    -- exact mcActiveSkillController. Prefer it over inferred object chains.
    local is_master = quiet(function() return hunter:get_IsMaster() end)
    if is_master ~= nil then
        local is_local = not (is_master == false or tonumber(is_master) == 0)
        log_controller_role(
            is_local and "local" or "remote",
            hunter_address,
            master_address,
            "get_IsMaster=" .. tostring(is_master)
        )
        return is_local, "get_IsMaster", hunter
    end

    -- Secondary identity route for build variance / diagnostics.
    if hunter_address ~= nil and master_address ~= nil then
        local is_local = hunter_address == master_address
        log_controller_role(
            is_local and "local" or "remote",
            hunter_address,
            master_address,
            "address"
        )
        return is_local, "address", hunter
    end

    -- We cannot prove this is a remote replica. Prefer enforcing the AP gate
    -- rather than silently disabling it in solo; the trace makes this visible.
    log_controller_role("local_fallback", hunter_address, master_address, "unresolved")
    return true, "fallback", hunter
end

local function trace_gate(route, controller, skill, is_local, identity_route)
    local item = item_for_skill(skill)
    if item == nil then return end
    local held = Guard.Items ~= nil
        and type(Guard.Items.has) == "function"
        and Guard.Items.has(item)
        or false
    local key = table.concat({
        tostring(route), tostring(skill), tostring(is_local), tostring(identity_route),
        tostring(ap_armed()), tostring(exempt_context()), tostring(held)
    }, ":")
    if Guard.gate_trace_log[key] then return end
    Guard.gate_trace_log[key] = true

    local hunter = controller and quiet(function() return controller:get_field("_Hunter") end) or nil
    info(string.format(
        "MANTLE_GATE_TRACE route=%s skill=%s item=%s local=%s identity=%s armed=%s exempt=%s held=%s controller=%s hunter=%s master=%s",
        tostring(route), tostring(skill), tostring(item), tostring(is_local),
        tostring(identity_route), tostring(ap_armed()), tostring(exempt_context()),
        tostring(held), tostring(object_address(controller)), tostring(object_address(hunter)),
        tostring(object_address(master_hunter()))
    ))
end

local function reject_effective_mantle(controller, skill)
    -- Live 0.0.57 testing proved that calling doUnmantle/askillEndFrameProcess
    -- here is too late: Wilds has already entered the mantle transition and
    -- those teardown APIs visibly play the "remove mantle" animation.
    --
    -- startASkillEffectiveTimer is still early enough to prevent the gameplay
    -- effect itself. Reject it without invoking any vanilla unmantle action,
    -- reset the transient controller selection to NONE, and clear the candidate
    -- timer/cooldown so a rejected AP use costs nothing.
    local reset = false

    quiet(function()
        local skills = controller:get_field("_ActiveSkills")
        local active = skills and skills[tonumber(skill)] or nil
        if active ~= nil then
            active:call("setCoolTime", 0.0)
            active:call("setTime", 0.0)
        end
    end)

    local current_reset = quiet(function()
        controller:set_field("_CurrentSkillType", -1)
        return true
    end)
    local reserve_reset = quiet(function()
        controller:set_field("_ReserveSkillType", -1)
        return true
    end)
    reset = current_reset == true or reserve_reset == true

    return reset
end

local function locked(skill)
    if not ap_armed() or exempt_context() then return false, nil end
    local item = item_for_skill(skill)
    if item == nil then return false, nil end -- Ghillie / non-mantle active skills
    if Guard.Items ~= nil and type(Guard.Items.has) == "function" and Guard.Items.has(item) then
        return false, item
    end
    return true, item
end

local function notify_block(skill, item, route)
    local key = tostring(skill) .. ":" .. tostring(route)
    if Guard.last_block_key == key then return end
    Guard.last_block_key = key
    Guard.blocked_count = Guard.blocked_count + 1

    info(string.format(
        "MANTLE_BLOCKED skill=%s item=%s route=%s",
        tostring(skill), tostring(item), tostring(route)
    ))

    if Guard.Notifications ~= nil and type(Guard.Notifications.show_error) == "function" then
        Guard.Notifications.show_error("Requires " .. tostring(item) .. " from Archipelago", {
            title = "MANTLE LOCKED",
            dedupe_key = "mantle_locked:" .. tostring(skill),
            dedupe_frames = 180,
        })
    end
end

local function equip_selection_index(controller)
    if controller == nil then return nil end
    local value = quiet(function() return controller:call("get__SelectEquipIndex()") end)
    if value == nil then
        value = quiet(function() return controller:call("get__SelectEquipIndex") end)
    end
    return skill_number(value)
end

local function install_equip_hover_hook()
    local td = sdk.find_type_definition("app.GUI080001")
    local method = td and quiet(function()
        return td:get_method("setActiveSkillData(app.user_data.HunterActiveSkillData.cData, System.Boolean)")
    end) or nil
    if method == nil then
        info("MANTLE_EQUIP_HOVER_GATE_UNAVAILABLE method=GUI080001.setActiveSkillData")
        return false
    end

    sdk.hook(method, function(args)
        local ok, hook_error = pcall(function()
            local gui = managed(args[2])
            local data = managed(args[3])
            local skill, data_index = active_skill_from_data(data)
            if skill == nil then return end

            local box = gui and (
                quiet(function() return gui:call("get__EquipBoxController()") end)
                or quiet(function() return gui:get_field("<_EquipBoxController>k__BackingField") end)
            ) or nil
            -- GUI080001EquipBoxController exposes the live selection through
            -- get__SelectEquipIndex(). The backing field observed by the scout
            -- can remain at the Mantle category (10) while the player is already
            -- browsing weapons/armor, which made a stale Mantle candidate block
            -- unrelated plBoxDecide confirmations.
            local equip_index = equip_selection_index(box)

            Guard.equip_candidate = {
                skill = skill,
                data_index = data_index,
                equip_index = equip_index,
                item = item_for_skill(skill),
            }
            info(string.format(
                "MANTLE_EQUIP_CANDIDATE skill=%s item=%s data_index=%s equip_index=%s",
                tostring(skill), tostring(Guard.equip_candidate.item),
                tostring(data_index), tostring(equip_index)
            ))
        end)
        if not ok then
            err("mantle equip hover observer: " .. tostring(hook_error))
        end
        return sdk.PreHookResult.CALL_ORIGINAL
    end, nil)

    Guard.equip_hover_hook = true
    info("MANTLE_EQUIP_HOVER_GATE_INSTALLED method=GUI080001.setActiveSkillData")
    return true
end

local function install_equip_confirm_hook()
    local td = sdk.find_type_definition("app.GUI080001EquipBoxController")
    local method = td and quiet(function()
        return td:get_method("plBoxDecide(System.UInt32)")
    end) or nil
    if method == nil then
        method = td and quiet(function() return td:get_method("plBoxDecide") end) or nil
    end
    if method == nil then
        info("MANTLE_EQUIP_CONFIRM_GATE_UNAVAILABLE method=GUI080001EquipBoxController.plBoxDecide")
        return false
    end

    sdk.hook(method, function(args)
        local result = sdk.PreHookResult.CALL_ORIGINAL
        local ok, hook_error = pcall(function()
            local candidate = Guard.equip_candidate
            if candidate == nil or item_for_skill(candidate.skill) == nil then return end

            local controller = managed(args[2])
            local current_equip_index = equip_selection_index(controller)

            -- plBoxDecide is shared by weapons, armor, talismans and mantles.
            -- Never trust the stale backing field here: only the live selection
            -- getter may authorize a Mantle block. A category change invalidates
            -- the old preview immediately and deliberately fails open.
            if candidate.equip_index == nil or current_equip_index == nil
                or current_equip_index ~= candidate.equip_index then
                info(string.format(
                    "MANTLE_EQUIP_STALE_CANDIDATE_CLEARED skill=%s candidate_index=%s current_index=%s",
                    tostring(candidate.skill), tostring(candidate.equip_index),
                    tostring(current_equip_index)
                ))
                Guard.equip_candidate = nil
                return
            end

            local is_locked, item = locked(candidate.skill)
            if not is_locked then
                Guard.last_block_key = nil
                return
            end

            notify_block(candidate.skill, item, "equip/plBoxDecide")
            info(string.format(
                "MANTLE_EQUIP_BLOCKED skill=%s item=%s data_index=%s equip_index=%s route=plBoxDecide",
                tostring(candidate.skill), tostring(item), tostring(candidate.data_index),
                tostring(current_equip_index)
            ))
            result = sdk.PreHookResult.SKIP_ORIGINAL
        end)
        if not ok then
            err("mantle equip confirm guard: " .. tostring(hook_error))
        end
        return result
    end, nil)

    Guard.equip_confirm_hook = true
    info("MANTLE_EQUIP_CONFIRM_GATE_INSTALLED method=GUI080001EquipBoxController.plBoxDecide")
    return true
end

local function install_ui_hook()
    local td = sdk.find_type_definition("app.mcActiveSkillController")
    local method = td and quiet(function()
        return td:get_method("isUseFromUI(app.HunterDef.ACTIVE_SKILL)")
    end) or nil
    if method == nil then
        err("MANTLE_UI_GATE_UNAVAILABLE")
        return false
    end

    sdk.hook(method, function(args)
        Guard.pending_skill = skill_number(args[3])
        return sdk.PreHookResult.CALL_ORIGINAL
    end, function(retval)
        local skill = Guard.pending_skill
        Guard.pending_skill = nil
        local is_locked, item = locked(skill)
        if is_locked then
            notify_block(skill, item, "isUseFromUI")
            return sdk.to_ptr(0)
        end
        return retval
    end)

    Guard.ui_hook = true
    info("MANTLE_UI_GATE_INSTALLED method=isUseFromUI(ACTIVE_SKILL)")
    return true
end

local function install_effective_timer_hook()
    local td = sdk.find_type_definition("app.mcActiveSkillController")
    local method = td and quiet(function()
        return td:get_method("startASkillEffectiveTimer")
    end) or nil
    if method == nil then
        err("MANTLE_EFFECTIVE_TIMER_GATE_UNAVAILABLE")
        return false
    end

    sdk.hook(method, function(args)
        local controller = quiet(function() return sdk.to_managed_object(args[2]) end)

        local raw_skill = controller and quiet(function()
            return controller:get_field("_CurrentSkillType")
        end) or nil
        local skill = skill_number(raw_skill)
        trace_boundary("startASkillEffectiveTimer", raw_skill, skill)

        -- Skill 0 is Ghillie and always stays vanilla. Avoid even consulting the
        -- multiplayer/local-player gate for non-AP active skills.
        if item_for_skill(skill) == nil then
            return sdk.PreHookResult.CALL_ORIGINAL
        end
        local is_local, identity_route = local_controller(controller)
        trace_gate("startASkillEffectiveTimer", controller, skill, is_local, identity_route)
        info(string.format(
            "MANTLE_ACTIVATION_SOURCE skill=%s item=%s current=%s reserve=%s",
            tostring(skill), tostring(item_for_skill(skill)),
            tostring(controller and skill_number(quiet(function() return controller:get_field("_CurrentSkillType") end)) or nil),
            tostring(controller and skill_number(quiet(function() return controller:get_field("_ReserveSkillType") end)) or nil)
        ))
        if not is_local then
            return sdk.PreHookResult.CALL_ORIGINAL
        end

        local is_locked, item = locked(skill)
        if is_locked then
            notify_block(skill, item, "startASkillEffectiveTimer")
            local reset = reject_effective_mantle(controller, skill)
            info(string.format(
                "MANTLE_RUNTIME_REJECT skill=%s item=%s state_reset=%s animation_teardown=false",
                tostring(skill), tostring(item), tostring(reset)
            ))
            return sdk.PreHookResult.SKIP_ORIGINAL
        end

        Guard.last_block_key = nil
        return sdk.PreHookResult.CALL_ORIGINAL
    end, nil)

    Guard.effective_timer_hook = true
    info("MANTLE_EFFECTIVE_TIMER_GATE_INSTALLED method=startASkillEffectiveTimer local_master_identity=true")
    return true
end

local function install_start_hook()
    local td = sdk.find_type_definition("app.mcActiveSkillController")
    if td == nil then return false end
    local method = quiet(function()
        return td:get_method("startASkill(app.HunterDef.ACTIVE_SKILL)")
    end)
    if method == nil then
        method = quiet(function() return td:get_method("startASkill") end)
    end
    if method == nil then
        info("MANTLE_START_GATE_UNAVAILABLE; UI gate remains active")
        return false
    end

    sdk.hook(method, function(args)
        local controller = quiet(function() return sdk.to_managed_object(args[2]) end)
        local raw_skill = args[3]
        local skill = skill_number(raw_skill)
        trace_boundary("startASkill", raw_skill, skill)
        if item_for_skill(skill) ~= nil then
            local is_local, identity_route = local_controller(controller)
            trace_gate("startASkill", controller, skill, is_local, identity_route)
            if not is_local then
                return sdk.PreHookResult.CALL_ORIGINAL
            end
        end
        local is_locked, item = locked(skill)
        if is_locked then
            notify_block(skill, item, "startASkill")
            return sdk.PreHookResult.SKIP_ORIGINAL
        end
        Guard.last_block_key = nil
        return sdk.PreHookResult.CALL_ORIGINAL
    end, nil)

    Guard.start_hook = true
    info("MANTLE_START_GATE_INSTALLED method=startASkill")
    return true
end

local function selected_controller_skill(controller)
    if controller == nil then return nil, "controller_nil" end

    local current_raw = quiet(function() return controller:get_field("_CurrentSkillType") end)
    local current = skill_number(current_raw)
    if item_for_skill(current) ~= nil then
        return current, "current"
    end

    local reserve_raw = quiet(function() return controller:get_field("_ReserveSkillType") end)
    local reserve = skill_number(reserve_raw)
    if item_for_skill(reserve) ~= nil then
        return reserve, "reserve"
    end

    return current, "current_unmapped"
end

local function install_pull_on_hook()
    local td = sdk.find_type_definition("app.mcActiveSkillController")
    local method = td and quiet(function()
        return td:get_method("pullOnMantleRequest()")
    end) or nil
    if method == nil then
        info("MANTLE_PULL_ON_GATE_UNAVAILABLE")
        return false
    end

    sdk.hook(method, function(args)
        local controller = quiet(function() return sdk.to_managed_object(args[2]) end)
        local skill, selected_from = selected_controller_skill(controller)
        trace_boundary("pullOnMantleRequest/" .. tostring(selected_from), skill, skill)

        if item_for_skill(skill) == nil then
            return sdk.PreHookResult.CALL_ORIGINAL
        end

        local is_local, identity_route = local_controller(controller)
        trace_gate("pullOnMantleRequest", controller, skill, is_local, identity_route)
        if not is_local then
            return sdk.PreHookResult.CALL_ORIGINAL
        end

        local is_locked, item = locked(skill)
        if is_locked then
            notify_block(skill, item, "pullOnMantleRequest")
            info(string.format(
                "MANTLE_EQUIP_BLOCKED skill=%s item=%s selected_from=%s",
                tostring(skill), tostring(item), tostring(selected_from)
            ))
            return sdk.PreHookResult.SKIP_ORIGINAL
        end

        Guard.last_block_key = nil
        return sdk.PreHookResult.CALL_ORIGINAL
    end, nil)

    Guard.pull_on_hook = true
    info("MANTLE_PULL_ON_GATE_INSTALLED method=pullOnMantleRequest equip_request=true")
    return true
end

local function install_action_hook()
    local td = sdk.find_type_definition("app.mcActiveSkillController")
    local method = td and quiet(function()
        return td:get_method("startASkillAction(app.HunterDef.ACTIVE_SKILL)")
    end) or nil
    if method == nil then
        info("MANTLE_ACTION_GATE_UNAVAILABLE")
        return false
    end

    sdk.hook(method, function(args)
        local controller = quiet(function() return sdk.to_managed_object(args[2]) end)
        local raw_skill = args[3]
        local skill = skill_number(raw_skill)
        trace_boundary("startASkillAction", raw_skill, skill)
        if item_for_skill(skill) == nil then
            return sdk.PreHookResult.CALL_ORIGINAL
        end
        local is_local, identity_route = local_controller(controller)
        trace_gate("startASkillAction", controller, skill, is_local, identity_route)
        if not is_local then
            return sdk.PreHookResult.CALL_ORIGINAL
        end

        local is_locked, item = locked(skill)
        if is_locked then
            notify_block(skill, item, "startASkillAction")
            return sdk.PreHookResult.SKIP_ORIGINAL
        end
        return sdk.PreHookResult.CALL_ORIGINAL
    end, nil)

    Guard.action_hook = true
    info("MANTLE_ACTION_GATE_INSTALLED method=startASkillAction")
    return true
end

local function controller_skill_entry(skills, index)
    if skills == nil then return nil end
    local direct = quiet(function() return skills[index] end)
    if direct ~= nil then return direct end
    return quiet(function() return skills:get_Item(index) end)
        or quiet(function() return skills:call("Get(System.Int32)", index) end)
        or quiet(function() return skills:get_element(index) end)
end

local function controller_state_signature(controller)
    if controller == nil then return nil end
    local hunter = quiet(function() return controller:get_field("_Hunter") end)
    local is_master = hunter and quiet(function() return hunter:get_IsMaster() end) or nil
    if is_master == false then return nil end

    local current = skill_number(quiet(function() return controller:get_field("_CurrentSkillType") end))
    local reserve = skill_number(quiet(function() return controller:get_field("_ReserveSkillType") end))
    local skills = quiet(function() return controller:get_field("_ActiveSkills") end)
        or quiet(function() return controller:call("get_ActiveSkills()") end)

    local count = tonumber(skills and quiet(function() return skills:get_Count() end) or nil)
        or tonumber(skills and quiet(function() return skills:call("get_Length()") end) or nil)
        or tonumber(skills and quiet(function() return skills:get_size() end) or nil)

    local entries = {}
    for index = 0, 4 do
        local entry = controller_skill_entry(skills, index)
        local in_use = entry and quiet(function() return entry:get_IsUse() end) or nil
        entries[#entries + 1] = string.format(
            "%d:%s/%s", index, entry ~= nil and "present" or "missing", tostring(in_use)
        )
    end

    return string.format(
        "current=%s reserve=%s active_count=%s active=[%s]",
        tostring(current), tostring(reserve), tostring(count), table.concat(entries, ",")
    )
end

local function install_update_hook()
    local td = sdk.find_type_definition("app.mcActiveSkillController")
    local method = td and quiet(function() return td:get_method("updateMain") end) or nil
    if method == nil then
        info("MANTLE_UPDATE_GATE_UNAVAILABLE")
        return false
    end

    sdk.hook(method, function(args)
        local controller = quiet(function() return sdk.to_managed_object(args[2]) end)

        -- Sample the live active-skill controller on the existing update hook.
        -- This is intentionally throttled and logs only state transitions.
        Guard.controller_probe_tick = (Guard.controller_probe_tick or 0) + 1
        if Guard.enabled and ap_armed() and Guard.controller_probe_tick % 180 == 1 then
            local state_sig = controller_state_signature(controller)
            if state_sig ~= nil and state_sig ~= Guard.controller_probe_signature then
                Guard.controller_probe_signature = state_sig
                info("MANTLE_CONTROLLER_STATE " .. state_sig)
            end
        end
        local raw_skill = controller and quiet(function()
            return controller:get_field("_CurrentSkillType")
        end) or nil
        local skill = skill_number(raw_skill)
        trace_boundary("updateMain", raw_skill, skill)
        if item_for_skill(skill) == nil then
            return sdk.PreHookResult.CALL_ORIGINAL
        end

        local is_local, identity_route = local_controller(controller)
        trace_gate("updateMain", controller, skill, is_local, identity_route)
        if not is_local then
            return sdk.PreHookResult.CALL_ORIGINAL
        end

        local is_locked, item = locked(skill)
        if not is_locked then
            Guard.last_block_key = nil
            return sdk.PreHookResult.CALL_ORIGINAL
        end

        local in_use = quiet(function()
            local skills = controller:get_field("_ActiveSkills")
            local active = skills and skills[tonumber(skill)] or nil
            return active and active:get_IsUse() or false
        end)
        if in_use == true then
            -- Safety net only. Never call vanilla unmantle teardown for a locked
            -- mantle: that path is what produced the visible removal animation
            -- in 0.0.57. Neutralize the transient state instead.
            notify_block(skill, item, "updateMain")
            local reset = reject_effective_mantle(controller, skill)
            info(string.format(
                "MANTLE_RUNTIME_REJECT skill=%s item=%s route=updateMain state_reset=%s animation_teardown=false",
                tostring(skill), tostring(item), tostring(reset)
            ))
        end
        return sdk.PreHookResult.CALL_ORIGINAL
    end, nil)

    Guard.update_hook = true
    info("MANTLE_UPDATE_GATE_INSTALLED method=updateMain safety_net=true")
    return true
end

local function current_character_load_identity()
    local manager = quiet(function() return sdk.get_managed_singleton("app.SaveDataManager") end)
    local save = manager and quiet(function() return manager:getCurrentUserSaveData() end) or nil
    local hunter = master_hunter()
    local save_key = object_key(save)
    local hunter_key = object_key(hunter)
    if save_key == nil or hunter_key == nil then return nil, save_key, hunter_key end
    return tostring(save_key) .. "|" .. tostring(hunter_key), save_key, hunter_key
end

local function schedule_character_load_reconcile(identity, save_key, hunter_key, reason)
    Guard.load_identity = identity
    Guard.load_reconcile_due = {}
    for index, delay in ipairs(LOAD_RECONCILE_DELAYS) do
        Guard.load_reconcile_due[#Guard.load_reconcile_due + 1] = {
            frame = Guard.unlock_frame + delay,
            pass = index,
            done = false,
        }
    end
    info(string.format(
        "MANTLE_CHARACTER_LOAD_DETECTED reason=%s identity=%s save=%s hunter=%s passes=%d",
        tostring(reason), tostring(identity), tostring(save_key), tostring(hunter_key),
        #Guard.load_reconcile_due
    ))
end

local function reconcile_character_load(reason, force_reload)
    local data_ok = sync_received_mantle_data(reason, force_reload == true)
    Guard.load_reconcile_count = Guard.load_reconcile_count + 1
    Guard.load_reconcile_last = tostring(reason)
    info(string.format(
        "MANTLE_CHARACTER_LOAD_RECONCILE reason=%s data_ok=%s forced_parent_reload=%s count=%d",
        tostring(reason), tostring(data_ok), tostring(force_reload == true),
        Guard.load_reconcile_count
    ))
    return data_ok
end

local function update_character_load_reconcile()
    if not ap_armed() then return end

    local identity, save_key, hunter_key = current_character_load_identity()
    if identity == nil then
        -- Leaving a character/save clears the identity so the next loaded
        -- character always schedules a fresh reconciliation sequence.
        if Guard.load_identity ~= nil and save_key == nil and hunter_key == nil then
            info("MANTLE_CHARACTER_LOAD_RELEASED previous=" .. tostring(Guard.load_identity))
            Guard.load_identity = nil
            Guard.load_reconcile_due = {}
        end
        return
    end

    if identity ~= Guard.load_identity then
        schedule_character_load_reconcile(identity, save_key, hunter_key, "identity_changed")
    end

    for _, pending in ipairs(Guard.load_reconcile_due) do
        if not pending.done and Guard.unlock_frame >= pending.frame then
            pending.done = true
            reconcile_character_load(
                "character_load_pass_" .. tostring(pending.pass),
                true
            )
        end
    end
end

function Guard.reconcile_now(reason)
    if not Guard.enabled or not ap_armed() then
        info("MANTLE_MANUAL_RECONCILE_SKIPPED reason=ap_not_armed")
        return false
    end
    return reconcile_character_load(reason or "manual_reconcile", true)
end

function Guard.initialize(ap_core, items_module, quests_module, notifications_module)
    Guard.AP = ap_core
    Guard.Items = items_module
    Guard.Quests = quests_module
    Guard.Notifications = notifications_module

    ap_core.add_slot_connected_handler(function(slot_data)
        Guard.enabled = type(slot_data) == "table" and slot_data.mantle_items == true
        Guard.last_block_key = nil
        Guard.equip_candidate = nil
        Guard.pending_skill = nil
        Guard.equip_list_prune_count = 0
        Guard.display_list_force_count = 0
        Guard.equipped_mantles_enable_force_count = 0
        Guard.equipped_mantles_enable_log = {}
        Guard.controller_role_log = {}
        Guard.gate_trace_log = {}
        Guard.boundary_trace_log = {}
        Guard.unlock_status = {}
        Guard.unlock_frame = 0
        Guard.active_skill_data = nil
        Guard.active_skill_data_key = nil
        Guard.gate_sync_count = 0
        Guard.item_found_sync_count = 0
        Guard.last_unlock_error = nil
        Guard.controller_probe_tick = 0
        Guard.controller_probe_signature = nil
        Guard.load_identity = nil
        Guard.load_reconcile_due = {}
        Guard.load_reconcile_count = 0
        Guard.load_reconcile_last = nil

        info("MANTLE_CONFIG enabled=" .. tostring(Guard.enabled)
            .. " ownership=ap_reward_mirror"
            .. " item_found_save_writes=true"
            .. " story_save_writes=false"
            .. " proxy=408")
    end)

    local equip_list_ok = install_equip_list_prune_hook()
    local display_list_ok = install_display_list_hook()
    local enable_proxy_ok = install_equipped_mantles_enable_hook()
    local equip_hover_ok = install_equip_hover_hook()
    local equip_confirm_ok = install_equip_confirm_hook()
    local ui_ok = install_ui_hook()
    local effective_ok = install_effective_timer_hook()
    install_start_hook()
    install_action_hook()
    install_pull_on_hook()
    install_update_hook()

    Guard.installed = equip_list_ok or display_list_ok or enable_proxy_ok
        or equip_hover_ok or equip_confirm_ok or ui_ok or effective_ok
        or Guard.start_hook or Guard.action_hook or Guard.pull_on_hook or Guard.update_hook

    info(string.format(
        "MANTLE_GUARD_INSTALLED display_list=%s proxy408=%s equip_list=%s equip_hover=%s equip_confirm=%s ui=%s start=%s action=%s pull_on=%s effective=%s update=%s policy=production_only ghillie_vanilla=true",
        tostring(Guard.display_list_hook), tostring(Guard.equipped_mantles_enable_hook),
        tostring(Guard.equip_list_hook), tostring(Guard.equip_hover_hook),
        tostring(Guard.equip_confirm_hook), tostring(Guard.ui_hook),
        tostring(Guard.start_hook), tostring(Guard.action_hook),
        tostring(Guard.pull_on_hook), tostring(Guard.effective_timer_hook),
        tostring(Guard.update_hook)
    ))
    return Guard.installed
end

function Guard.update()
    Guard.unlock_frame = Guard.unlock_frame + 1
    if not Guard.enabled or not ap_armed() then return end

    update_character_load_reconcile()

    if Guard.unlock_frame == 1 or Guard.unlock_frame % UNLOCK_RETRY_FRAMES == 0 then
        local reason = Guard.unlock_frame == 1 and "connect_sync" or "periodic_sync"
        sync_received_mantle_data(reason)
    end
end

function Guard.draw_player_ui()
    if not Guard.enabled or Guard.Items == nil then return end
    local slot = Guard.AP and Guard.AP.slot_data or {}
    local maximum = slot.goal == "low_rank" and 2 or 4
    local received = 0
    for skill = 1, maximum do
        if Guard.Items.has(MANTLE_META[skill].item) then received = received + 1 end
    end
    imgui.text(string.format("Combat mantles: %d/%d received", received, maximum))
    if imgui.tree_node("Mantle collection") then
        for skill = 1, maximum do
            local item = MANTLE_META[skill].item
            imgui.text(item .. ": " .. (Guard.Items.has(item) and "received" or "locked"))
        end
        imgui.tree_pop()
    end
end

function Guard.draw_ui()
    imgui.text("Mantle AP items: " .. tostring(Guard.enabled))
    imgui.text("Mantle hooks: display=" .. tostring(Guard.display_list_hook)
        .. " proxy408=" .. tostring(Guard.equipped_mantles_enable_hook)
        .. " equip=" .. tostring(Guard.equip_list_hook)
        .. "/" .. tostring(Guard.equip_hover_hook)
        .. "/" .. tostring(Guard.equip_confirm_hook)
        .. " use=" .. tostring(Guard.ui_hook)
        .. "/" .. tostring(Guard.start_hook)
        .. "/" .. tostring(Guard.action_hook)
        .. "/" .. tostring(Guard.pull_on_hook)
        .. "/" .. tostring(Guard.effective_timer_hook)
        .. "/" .. tostring(Guard.update_hook))
    imgui.text("Mantle blocks: " .. tostring(Guard.blocked_count)
        .. " / proxy forces=" .. tostring(Guard.equipped_mantles_enable_force_count)
        .. " / list prunes=" .. tostring(Guard.equip_list_prune_count))
    imgui.text("Mantle reward syncs: " .. tostring(Guard.gate_sync_count)
        .. " / load reconciles=" .. tostring(Guard.load_reconcile_count))

    if imgui.button("Reconcile mantle state now") then
        Guard.reconcile_now("manual_ui")
    end
    if Guard.last_unlock_error ~= nil then
        imgui.text("Mantle unlock error: " .. tostring(Guard.last_unlock_error))
    end
    if Guard.enabled and Guard.Items ~= nil then
        for skill = 1, 4 do
            local meta = MANTLE_META[skill]
            imgui.text(string.format(
                "%s: AP=%s / %s",
                meta.item,
                Guard.Items.has(meta.item) and "received" or "locked",
                tostring(Guard.unlock_status[meta.item] or "not_synced")
            ))
        end
    end
end

return Guard
