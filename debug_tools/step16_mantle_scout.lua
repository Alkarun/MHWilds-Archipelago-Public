-- Monster Hunter Wilds Archipelago - Step 16 Mantle Scout
-- DEBUG ONLY
--
-- Purpose:
--   1) inventory the ACTIVE_SKILL enum and mantle controller schema;
--   2) observe the local hunter's active-skill controller;
--   3) inspect likely save-data types for a persistent unlock/equip boundary;
--   4) manually reproduce the tiny residual save-state delta observed across
--      Gemma's first combat-mantle reward, one group at a time.
--
-- Observation paths remain read-only. The explicitly labelled Gemma experiment
-- buttons DO mutate the current save object and are intended only for a
-- disposable test character. A snapshot/restore button is provided.

local PREFIX = "[MHWildsAP Step16 MantleScout] "
local OUTPUT = "MHWildsAP_step16_mantle_scout.json"
local PROFILE_OUTPUT = "MHWildsAP_step16_mantle_profiles.json"
local RADIAL_OUTPUT = "MHWildsAP_step16_radial_trace.json"

local last_signature = nil
local hook_installed = false
local latest_live = {}
local scan_history = {}
local profile_events = {}

local TYPE_CANDIDATES = {
    "app.mcActiveSkillController",
    "app.mcActiveSkillController.cActiveSkill",
    "app.HunterDef.ACTIVE_SKILL",
    "app.HunterDef.ACTIVE_SKILL_Serializable",
    "app.user_data.HunterActiveSkillData",
    "app.user_data.HunterActiveSkillData.cData",
    "app.StoryPackageFlag.TYPE",
    "app.StoryPackageFlag.TYPE_Fixed",
    "ace.Bitset",
    "app.SaveDataManager",
    "app.savedata.cHunterParam",
    "app.savedata.cStoryParam",
    "app.savedata.cEquipParam",
    "app.savedata.cEquipWork",
    "app.EquipDef.EquipSet",
    "app.EquipDef.EQUIP_INDEX",
    "app.EquipBoxController.EquipInfo",
    "app.savedata.cItemParam",
    "app.savedata.cShortcutPalletParam",
    "app.savedata.cCustomShortcutParam",
    "app.savedata.cShortcutItemParam",
    "app.GUI030208",
    "app.cCustomShortcutElement",
    "app.savedata.cPlayerParam",
    "app.savedata.cHunterProfile",
    "app.savedata.cHunterSaveParam",
    "app.savedata.cUserSaveData",
    -- Equipment-menu path. Live 0.0.55 testing proved pullOnMantleRequest is
    -- not the player selection boundary, so inspect the actual Change Equipment
    -- menu and the player create/context objects around its commit callbacks.
    "app.GUI080001",
    "app.GUI080001.SUBMENU_TYPE",
    "app.GUI080001.SUBMENU_INDEX",
    "app.GUI080001.MODE",
    "app.GUI080001EquipBoxController",
    "app.GUI080001EquipTypeSelect",
    "app.EquipTypeSelectPartsBase",
    "app.EquipChangePartsBase",
    "app.StoryPackageFlag",
    "app.StoryFlag",
    "app.GUI080001EquipSkillInfo",
    "app.GUI080001SmallEquipBox",
    "app.EquipGUIPartsBase",
    "app.EquipBoxInfo",
    "app.EquipChangeGUIContext",
    "app.EquipDef.ViewEquipHunterInfo",
    "app.savedata.cUserSaveParam",
    "app.savedata.cEquipIndex",
    "app.cHunterCreateInfo",
    "app.cHunterContext",
    "app.cPlayerManageInfo",
}

local KEYWORDS = {
    "active", "skill", "mantle", "equip", "unlock", "open", "flag",
    "story", "package", "reward", "current", "use", "timer", "cool", "effective",
}

local function info(message)
    log.info(PREFIX .. tostring(message))
end

local function quiet(fn)
    local ok, value = pcall(fn)
    if not ok then return nil end
    return value
end

local function for_each_reflection(collection, callback)
    if collection == nil then return false end

    local pair_count = 0
    local ok = pcall(function()
        for _, value in pairs(collection) do
            pair_count = pair_count + 1
            callback(value)
        end
    end)
    if ok and pair_count > 0 then return true end

    local length = quiet(function() return #collection end)
    if type(length) == "number" and length > 0 then
        for i = 1, length do
            local value = quiet(function() return collection[i] end)
            if value ~= nil then callback(value) end
        end
        return true
    end

    local count = quiet(function() return collection:get_Count() end)
    if type(count) == "number" then
        for i = 0, count - 1 do
            local value = quiet(function() return collection:get_Item(i) end)
            if value ~= nil then callback(value) end
        end
        return true
    end

    return false
end

local function interesting(name)
    local lower = tostring(name or ""):lower()
    for _, keyword in ipairs(KEYWORDS) do
        if lower:find(keyword, 1, true) then return true end
    end
    return false
end

local function method_signature(method)
    local name = quiet(function() return method:get_name() end) or "?"
    local params = {}
    local param_types = quiet(function() return method:get_param_types() end)
    for_each_reflection(param_types, function(pt)
        params[#params + 1] = quiet(function() return pt:get_full_name() end) or "?"
    end)
    return name .. "(" .. table.concat(params, ", ") .. ")"
end

local function schema_for(type_name)
    local td = sdk.find_type_definition(type_name)
    if td == nil then return { found = false } end

    local parent = quiet(function() return td:get_parent_type() end)
    local result = {
        found = true,
        parent = parent and quiet(function() return parent:get_full_name() end) or nil,
        methods = {},
        fields = {},
    }

    local methods = quiet(function() return td:get_methods() end)
    for_each_reflection(methods, function(method)
        local name = quiet(function() return method:get_name() end)
        local signature = method_signature(method)
        local return_type = quiet(function()
            local rt = method:get_return_type()
            return rt and rt:get_full_name() or nil
        end)
        result.methods[#result.methods + 1] = {
            name = tostring(name or "?"),
            signature = tostring(signature or name or "?"),
            return_type = tostring(return_type or "?"),
            address = tostring(quiet(function() return method:get_function() end)),
            declaring_type = quiet(function()
                local owner = method:get_declaring_type()
                return owner and owner:get_full_name() or nil
            end),
            interesting = interesting(name),
        }
    end)

    local fields = quiet(function() return td:get_fields() end)
    for_each_reflection(fields, function(field)
        local name = quiet(function() return field:get_name() end)
        local data = quiet(function() return field:get_data() end)
        local field_type = quiet(function()
            local ft = field:get_type()
            return ft and ft:get_full_name() or nil
        end)
        result.fields[#result.fields + 1] = {
            name = tostring(name or "?"),
            type = tostring(field_type or "?"),
            offset = quiet(function() return field:get_offset_from_base() end),
            value = data,
            interesting = interesting(tostring(name) .. " " .. tostring(field_type)),
        }
    end)

    return result
end

local function enum_snapshot(type_name)
    local out = {}
    local td = sdk.find_type_definition(type_name)
    if td == nil then return out end
    local fields = quiet(function() return td:get_fields() end)
    for_each_reflection(fields, function(field)
        local name = quiet(function() return field:get_name() end)
        if name ~= nil and tostring(name) ~= "value__" then
            local value = quiet(function() return field:get_data(nil) end)
            if value == nil then value = quiet(function() return field:get_data() end) end
            if type(value) == "number" then out[tostring(name)] = value end
        end
    end)
    return out
end

local function enum_text(values)
    local rows = {}
    for name, value in pairs(values or {}) do
        rows[#rows + 1] = tostring(name) .. "=" .. tostring(value)
    end
    table.sort(rows)
    return table.concat(rows, ",")
end

local function inheritors_snapshot(type_name)
    local out = {}
    local td = sdk.find_type_definition(type_name)
    local inherited = td and quiet(function() return td:get_types_inheriting_from_this() end) or nil
    for_each_reflection(inherited, function(candidate)
        local name = quiet(function() return candidate:get_full_name() end)
        local lower = tostring(name or ""):lower()
        if name ~= nil and (
            lower:find("gui080001", 1, true)
            or lower:find("active", 1, true)
            or lower:find("skill", 1, true)
            or lower:find("equip", 1, true)
        ) then
            out[#out + 1] = tostring(name)
        end
    end)
    table.sort(out)
    return out
end

local function type_field_text(type_name)
    local td = sdk.find_type_definition(type_name)
    if td == nil then return "missing" end
    local rows = {}
    local fields = quiet(function() return td:get_fields() end)
    for_each_reflection(fields, function(field)
        local name = quiet(function() return field:get_name() end)
        local ft = quiet(function()
            local t = field:get_type()
            return t and t:get_full_name() or nil
        end)
        rows[#rows + 1] = tostring(name) .. ":" .. tostring(ft)
    end)
    table.sort(rows)
    return table.concat(rows, ",")
end

local MANTLE_ITEMS = {
    { id = 161, name = "Ghillie Mantle", active_skill = 0 },
    { id = 626, name = "Rocksteady Mantle", active_skill = 1, data_skill = "A_SKILL_002", story_flag = 617 },
    { id = 627, name = "Mending Mantle", active_skill = 2, data_skill = "A_SKILL_003", story_flag = 618 },
    { id = 628, name = "Evasion Mantle", active_skill = 3, data_skill = "A_SKILL_004", story_flag = 619 },
    { id = 629, name = "Corrupted Mantle", active_skill = 4, data_skill = "A_SKILL_005", story_flag = 620 },
}

local function read_item_work_num(work)
    if work == nil then return nil end
    return tonumber(quiet(function() return work:get_field("Num") end))
end

local function call_one_arg(obj, names, arg)
    if obj == nil then return nil, nil end
    for _, method_name in ipairs(names) do
        local value = quiet(function() return obj:call(method_name, arg) end)
        if value ~= nil then return value, method_name end
    end
    return nil, nil
end

local function read_flag(item_param, base_name, item_id)
    local value, route = call_one_arg(item_param, {
        base_name .. "(app.ItemDef.ID)",
        base_name .. "(System.Int32)",
        base_name,
    }, item_id)
    if value == nil then return nil, route end
    if type(value) == "boolean" then return value, route end
    if type(value) == "number" then return value ~= 0, route end
    return tostring(value), route
end

local function active_skill_data_live()
    local manager = quiet(function() return sdk.get_managed_singleton("app.VariousDataManager") end)
    local setting = manager and (
        quiet(function() return manager:call("get_Setting()") end)
        or quiet(function() return manager:get_field("_Setting") end)
    ) or nil
    local equip_data = setting and quiet(function() return setting:get_field("_EquipDatas") end) or nil
    return equip_data and quiet(function() return equip_data:get_field("_HunterActiveSkillData") end) or nil
end

local function combat_mantle_runtime_id(active_skill)
    local skill = tonumber(active_skill)
    if skill == nil or skill < 1 or skill > 4 then return nil end
    local data = active_skill_data_live()
    local row = data and (
        quiet(function() return data:call("getDataByIndex(System.Int32)", skill - 1) end)
        or quiet(function() return data:call("getDataByIndex", skill - 1) end)
    ) or nil
    local value = row and (
        quiet(function() return row:call("get_ItemId()") end)
        or quiet(function() return row:get_field("<ItemId>k__BackingField") end)
    ) or nil
    return tonumber(value)
end

local function mantle_item_snapshot()
    local result = {}
    local manager = sdk.get_managed_singleton("app.SaveDataManager")
    if manager == nil then return { error = "SaveDataManager unavailable" } end

    local user_save = quiet(function() return manager:getCurrentUserSaveData() end)
    if user_save == nil then return { error = "current user save unavailable" } end

    local item_param = quiet(function() return user_save:get_Item() end)
    if item_param == nil then return { error = "item save unavailable" } end

    for _, mantle in ipairs(MANTLE_ITEMS) do
        -- HunterActiveSkillData exposes the real runtime ItemDef.ID for combat
        -- mantles. Previous probes passed serialized/fixed IDs into cItemParam,
        -- which can be off by one and is not a reliable vanilla comparison.
        local runtime_id = combat_mantle_runtime_id(mantle.active_skill) or mantle.id
        local box = quiet(function()
            return item_param:call("getBoxItem(app.ItemDef.ID)", runtime_id)
        end)
        local pouch = quiet(function()
            return item_param:call("getPouchItem(app.ItemDef.ID)", runtime_id)
        end)
        local visible, visible_route = read_flag(item_param, "isFixItemVisible", runtime_id)
        local found, found_route = read_flag(item_param, "getItemFoundFlag", runtime_id)
        local checked, checked_route = read_flag(item_param, "getItemCheckedFlag", runtime_id)
        local has_box, has_box_route = read_flag(item_param, "hasBoxItem", runtime_id)
        local has_pouch, has_pouch_route = read_flag(item_param, "hasPouchItem", runtime_id)

        result[tostring(mantle.id)] = {
            id = mantle.id,
            runtime_id = runtime_id,
            name = mantle.name,
            active_skill = mantle.active_skill,
            data_skill = mantle.data_skill,
            story_flag = mantle.story_flag,
            box_num = read_item_work_num(box),
            pouch_num = read_item_work_num(pouch),
            fix_item_visible = visible,
            item_found = found,
            item_checked = checked,
            has_box_item = has_box,
            has_pouch_item = has_pouch,
            routes = {
                fix_item_visible = visible_route,
                item_found = found_route,
                item_checked = checked_route,
                has_box_item = has_box_route,
                has_pouch_item = has_pouch_route,
            },
        }
    end

    return result
end

local function enum_values()
    local td = sdk.find_type_definition("app.HunterDef.ACTIVE_SKILL")
    local values = {}
    if td == nil then return values end

    for _, name in ipairs({
        "NONE", "A_SKILL_001", "A_SKILL_002", "A_SKILL_003",
        "A_SKILL_004", "A_SKILL_005", "MAX",
    }) do
        local field = quiet(function() return td:get_field(name) end)
        local value = field and quiet(function() return field:get_data() end) or nil
        if value ~= nil then values[name] = value end
    end

    if next(values) == nil then
        local fields = quiet(function() return td:get_fields() end)
        for_each_reflection(fields, function(field)
            local name = quiet(function() return field:get_name() end)
            local value = quiet(function() return field:get_data() end)
            if name ~= nil and value ~= nil then values[tostring(name)] = value end
        end)
    end

    return values
end

local function story_enum_values()
    local td = sdk.find_type_definition("app.StoryPackageFlag.TYPE")
    local result = {}
    if td == nil then return result end
    for flag = 617, 620 do
        local name = string.format("STORY_%06d", flag)
        local field = quiet(function() return td:get_field(name) end)
        local value = field and quiet(function() return field:get_data(nil) end) or nil
        result[name] = value
    end
    return result
end

local function story_save_snapshot()
    local result = {
        current_user_save = false,
        user_save_story_fields = {},
        cStoryParam_schema = schema_for("app.savedata.cStoryParam"),
    }
    local manager = sdk.get_managed_singleton("app.SaveDataManager")
    if manager == nil then return result end
    local user_save = quiet(function() return manager:getCurrentUserSaveData() end)
    if user_save == nil then return result end
    result.current_user_save = true

    local td = quiet(function() return user_save:get_type_definition() end)
    local fields = td and quiet(function() return td:get_fields() end) or nil
    for_each_reflection(fields, function(field)
        local name = tostring(quiet(function() return field:get_name() end) or "?")
        local ft = tostring(quiet(function()
            local t = field:get_type()
            return t and t:get_full_name() or nil
        end) or "?")
        local lower = (name .. " " .. ft):lower()
        if lower:find("story", 1, true) or lower:find("package", 1, true) then
            local value = quiet(function() return user_save:get_field(name) end)
            result.user_save_story_fields[#result.user_save_story_fields + 1] = {
                name = name,
                type = ft,
                value = tostring(value),
            }
        end
    end)
    return result
end

local function active_skill_snapshot(controller)
    if controller == nil then return nil end

    local hunter = quiet(function() return controller:get_field("_Hunter") end)
    if hunter ~= nil then
        local master = quiet(function() return hunter:get_IsMaster() end)
        if master == false then return nil end
    end

    local snapshot = {
        current_skill_type = quiet(function() return controller:get_field("_CurrentSkillType") end),
        skills = {},
    }

    local skills = quiet(function() return controller:get_field("_ActiveSkills") end)
    if skills == nil then return snapshot end

    for index = 0, 4 do
        local mantle = quiet(function() return skills[index] end)
        if mantle == nil then
            mantle = quiet(function() return skills:get_Item(index) end)
        end

        if mantle ~= nil then
            snapshot.skills[tostring(index)] = {
                is_use = quiet(function() return mantle:get_IsUse() end),
                timer = quiet(function() return mantle:get_Timer() end),
                max_effective_time = quiet(function() return mantle:get_MaxEffectiveTime() end),
                max_time = quiet(function() return mantle:call("maxTime") end),
                cool_time = quiet(function() return mantle:get_CoolTime() end),
            }
        else
            snapshot.skills[tostring(index)] = { present = false }
        end
    end

    return snapshot
end

local function scalar(value)
    if type(value) == "number" or type(value) == "boolean" or type(value) == "string" then
        return tostring(value)
    end
    return "-"
end

local function signature(snapshot)
    if type(snapshot) ~= "table" then return nil end
    local parts = { "current=" .. scalar(snapshot.current_skill_type) }
    for index = 0, 4 do
        local skill = snapshot.skills and snapshot.skills[tostring(index)] or nil
        if type(skill) == "table" then
            -- Timer/cooldown values change every frame. Keep the log signature
            -- event-driven and retain detailed timers only in JSON snapshots.
            parts[#parts + 1] = string.format(
                "%d:%s",
                index,
                scalar(skill.is_use)
            )
        else
            parts[#parts + 1] = tostring(index) .. ":missing"
        end
    end
    return table.concat(parts, "|")
end

local extra_hooks_installed = {}
local ui_probe = {
    pending_skill = nil,
    last_signature = nil,
}

local function install_direct_mantle_hook(method_name, label)
    local td = sdk.find_type_definition("app.mcActiveSkillController")
    local method = td and quiet(function() return td:get_method(method_name) end) or nil
    if method == nil then
        info(label .. "_HOOK_UNAVAILABLE method=" .. tostring(method_name))
        return false
    end

    sdk.hook(method, function(args)
        local controller = quiet(function() return sdk.to_managed_object(args[2]) end)
        local current = controller and quiet(function() return controller:get_field("_CurrentSkillType") end) or nil
        info(string.format("%s current_skill_type=%s", label, tostring(current)))
        return sdk.PreHookResult.CALL_ORIGINAL
    end, nil)

    extra_hooks_installed[label] = true
    info(label .. "_HOOK_INSTALLED method=" .. tostring(method_name))
    return true
end


local function install_ui_use_probe()
    local td = sdk.find_type_definition("app.mcActiveSkillController")
    local method = td and quiet(function()
        return td:get_method("isUseFromUI(app.HunterDef.ACTIVE_SKILL)")
    end) or nil
    if method == nil then
        info("MANTLE_UI_USE_HOOK_UNAVAILABLE")
        return false
    end

    sdk.hook(method, function(args)
        ui_probe.pending_skill = quiet(function() return tonumber(sdk.to_int64(args[3])) end)
        return sdk.PreHookResult.CALL_ORIGINAL
    end, function(retval)
        local allowed = quiet(function() return tonumber(sdk.to_int64(retval)) ~= 0 end)
        local sig = tostring(ui_probe.pending_skill) .. ":" .. tostring(allowed)
        if sig ~= ui_probe.last_signature then
            ui_probe.last_signature = sig
            info(string.format(
                "MANTLE_UI_USE skill=%s allowed=%s",
                tostring(ui_probe.pending_skill), tostring(allowed)
            ))
        end
        return retval
    end)

    extra_hooks_installed.MANTLE_UI_USE = true
    info("MANTLE_UI_USE_HOOK_INSTALLED method=isUseFromUI(ACTIVE_SKILL) read_only=true")
    return true
end

local equip_menu_probe = {
    installed = {},
    controller_installed = {},
    events = {},
    active_skill_events = {},
    controller_events = {},
    active_candidate = nil,
    equip_type_events = {},
    last_signature = nil,
    last_selector = nil,
    askill_ui_test_status = "not run",
}

-- 0.0.79: trace the exact vanilla dependencies consulted while Change
-- Equipment builds its slot selector. This stays read-only: it records getter
-- calls/results only and never overrides a return value or save bit.
local selector_dependency_probe = {
    active = false,
    cycle = 0,
    events = {},
    story_bits_address = nil,
    package_bits_address = nil,
    display_list_address = nil,
    suppress = 0,
    installed = {},
}

-- 0.0.93: Change Equipment is now solved independently from field HUD access.
-- Trace the item/visibility predicates consulted while the player opens the
-- radial/item slider. This is opt-in and read-only to avoid hot-path log spam.
local radial_dependency_probe = {
    active = false,
    cycle = 0,
    events = {},
    item_param_address = nil,
    character_slot = nil,
    query_map = {},
    query_order = {},
    history = {},
    snapshots = {},
    shortcut_element_map = {},
    shortcut_element_order = {},
    gui030208_map = {},
    gui030208_order = {},
    parts_state_map = {},
    parts_state_order = {},
    parts_method_events = {},
    parts_hook_methods = {},
    itembox_events = {},
    itembox_grid_event_index = 0,
    menu_data_events = {},
    fixitem_events = {},
    itemutil_events = {},
    live_selection_events = {},
    active_skill_helper_events = {},
    itembar_events = {},
    itembar_hook_methods = {},
}

-- Runtime-only A/B control. This never mutates the save. It changes only the
-- return value observed by callers while a radial trace is active so we can
-- distinguish "408 is present but not checked" from a downstream list-builder
-- problem in GUI030208PartsItemBox.
local radial_runtime_experiment = {
    force_checked_408 = false,
    force_selectable_408 = false,
    force_enablefix_408 = false,
}

local function scalar_probe_value(value)
    if value == nil then return nil end
    local kind = type(value)
    if kind == "number" or kind == "boolean" or kind == "string" then return value end
    local as_number = tonumber(value)
    if as_number ~= nil then return as_number end
    return tostring(value)
end

local function probe_number(value)
    if value == nil then return nil end
    if type(value) == "number" then return tonumber(value) end
    local direct = tonumber(value)
    if direct ~= nil then return direct end
    return quiet(function() return tonumber(sdk.to_int64(value)) end)
end

local function hook_bool_value(retval)
    if type(retval) == "boolean" then return retval, retval and 1 or 0 end
    local raw = quiet(function() return tonumber(sdk.to_int64(retval)) end)
    if raw == nil then return nil, nil end
    -- REFramework's hook ABI leaves unrelated upper register bits intact on
    -- this Wilds build. The managed Boolean is carried in the low bit.
    return (raw % 2) ~= 0, raw
end

local function bool_array_snapshot(values)
    local out = { count = nil, values = {} }
    if values == nil then return out end
    out.count = tonumber(quiet(function() return values:call("get_Length()") end))
        or tonumber(quiet(function() return values:get_size() end))
        or tonumber(quiet(function() return #values end))
    -- REFramework's System.Boolean[] wrapper can expose Get/Set while neither
    -- get_size() nor Lua # works. EQUIP_INDEX.MAX is 10 on this build, so use
    -- that known selector width instead of silently producing an empty dump.
    if out.count == nil then out.count = 10 end
    local count = out.count
    if count > 16 then count = 16 end
    for index = 0, count - 1 do
        local value = nil
        for _, route in ipairs({
            function() return values:call("Get(System.Int32)", index) end,
            function() return values:call("Get", index) end,
            function() return values:get_element(index) end,
            function() return values[index] end,
        }) do
            local candidate = quiet(route)
            -- Preserve false: using Lua's "or" chain here loses Boolean false
            -- and was why the old scout printed index 9 as nil.
            if candidate ~= nil then
                value = candidate
                break
            end
        end
        if type(value) == "boolean" then
            out.values[tostring(index)] = value
        elseif type(value) == "number" then
            out.values[tostring(index)] = value ~= 0
        elseif value ~= nil then
            local raw = quiet(function() return value:get_field("m_value") end)
                or quiet(function() return value:get_field("_Value") end)
                or quiet(function() return value:get_field("value__") end)
            if type(raw) == "boolean" then
                out.values[tostring(index)] = raw
            elseif type(raw) == "number" then
                out.values[tostring(index)] = raw ~= 0
            end
        end
    end
    return out
end

local function set_bool_array_value(values, index, enabled)
    if values == nil then return false, "array=nil" end
    local routes = {
        { "set_element", function() values:set_element(index, enabled) end },
        { "Set(Int32,Bool)", function() values:call("Set(System.Int32, System.Boolean)", index, enabled) end },
        { "Set", function() values:call("Set", index, enabled) end },
    }
    for _, route in ipairs(routes) do
        local ok = pcall(route[2])
        if ok then return true, route[1] end
    end
    return false, "no writable route"
end

local function bool_array_text(snapshot)
    local parts = {}
    for index = 0, tonumber(snapshot and snapshot.count or 0) - 1 do
        parts[#parts + 1] = tostring(index) .. "=" .. tostring(snapshot.values[tostring(index)])
    end
    return table.concat(parts, ",")
end

local function collection_count_any(collection)
    if collection == nil then return nil end
    return tonumber(quiet(function() return collection:get_Count() end))
        or tonumber(quiet(function() return collection:get_size() end))
        or tonumber(quiet(function() return #collection end))
end

local function collection_item_any(collection, index)
    if collection == nil then return nil end
    return quiet(function() return collection:get_Item(index) end)
        or quiet(function() return collection:get_element(index) end)
        or quiet(function() return collection[index] end)
end

local function scalar_collection_snapshot(collection, max_count)
    local out = { count = collection_count_any(collection), values = {} }
    local count = tonumber(out.count) or 0
    if max_count ~= nil and count > max_count then count = max_count end
    for index = 0, count - 1 do
        local value = collection_item_any(collection, index)
        out.values[tostring(index)] = probe_number(value) or scalar_probe_value(value)
    end
    return out
end

local function nested_collection_snapshot(collection, outer_max, inner_max)
    local out = { count = collection_count_any(collection), rows = {} }
    local count = tonumber(out.count) or 0
    if outer_max ~= nil and count > outer_max then count = outer_max end
    for index = 0, count - 1 do
        local child = collection_item_any(collection, index)
        out.rows[tostring(index)] = scalar_collection_snapshot(child, inner_max)
    end
    return out
end

local function root_menu_snapshot(gui)
    if gui == nil then return nil end
    local submenu_index = quiet(function() return gui:get_field("_SubMenuIndexList") end)
    local submenu_items = quiet(function() return gui:get_field("_SubMenuItemList") end)
    local none_flags = quiet(function() return gui:get_field("<_IsNoneFlag>k__BackingField") end)
        or quiet(function() return gui:get_field("_IsNoneFlag") end)
    local controller = quiet(function() return gui:get_field("<_EquipBoxController>k__BackingField") end)
    local active_list = controller and quiet(function() return controller:call("get__ActiveSkillDataList()") end) or nil
    return {
        mode = probe_number(quiet(function() return gui:call("get_Mode()") end)),
        submenu_index = scalar_collection_snapshot(submenu_index, 32),
        submenu_items = nested_collection_snapshot(submenu_items, 32, 32),
        none_flags = bool_array_snapshot(none_flags),
        controller_equip_index = probe_number(controller and quiet(function()
            return controller:get_field("_CurrentSelectEquipIndex")
        end) or nil),
        controller_list_index = probe_number(controller and quiet(function()
            return controller:get_field("_CurrentSelectIndex")
        end) or nil),
        active_list_count = collection_count_any(active_list),
    }
end

local function compact_collection(snapshot)
    if type(snapshot) ~= "table" then return "-" end
    local rows = {}
    local count = tonumber(snapshot.count) or 0
    for index = 0, count - 1 do
        local value = snapshot.values and snapshot.values[tostring(index)] or nil
        rows[#rows + 1] = tostring(index) .. "=" .. tostring(value)
    end
    return "[" .. table.concat(rows, ",") .. "]"
end

local function compact_nested(snapshot)
    if type(snapshot) ~= "table" then return "-" end
    local rows = {}
    local count = tonumber(snapshot.count) or 0
    for index = 0, count - 1 do
        rows[#rows + 1] = tostring(index) .. ":" .. compact_collection(snapshot.rows and snapshot.rows[tostring(index)])
    end
    return "[" .. table.concat(rows, ";") .. "]"
end

local function active_skill_data_snapshot(data)
    if data == nil then return nil end

    local index = quiet(function() return data:call("get_Index()") end)
        or quiet(function() return data:get_field("_Index") end)
    local raw_skill = quiet(function() return data:call("get_ActiveSkillID()") end)
        or quiet(function() return data:get_field("_ActiveSkillID") end)
    local skill = probe_number(raw_skill)
    local serialized_value = nil

    if skill == nil and raw_skill ~= nil then
        serialized_value = quiet(function() return raw_skill:get_field("_Value") end)
            or quiet(function() return raw_skill:call("get_Value()") end)
        skill = probe_number(serialized_value)
    end

    local story_flag = quiet(function() return data:call("get_StoryFlag()") end)
        or quiet(function() return data:get_field("_StoryFlag") end)
    local item_id = quiet(function() return data:get_field("<ItemId>k__BackingField") end)
        or quiet(function() return data:call("get_ItemId()") end)

    return {
        data_type = quiet(function()
            local td = data:get_type_definition()
            return td and td:get_full_name() or nil
        end),
        index = probe_number(index),
        skill = skill,
        raw_skill = scalar_probe_value(raw_skill),
        serialized_value = probe_number(serialized_value),
        story_flag = probe_number(story_flag),
        item_id = probe_number(item_id),
    }
end

local PROFILE_KEYWORDS = {
    "equip", "active", "skill", "mantle", "open", "enable", "disable",
    "exist", "none", "select", "index", "flag", "story",
}

local function profile_interesting(name, type_name)
    local text = (tostring(name or "") .. " " .. tostring(type_name or "")):lower()
    for _, keyword in ipairs(PROFILE_KEYWORDS) do
        if text:find(keyword, 1, true) then return true end
    end
    return false
end

local function profile_scalar_fields(obj)
    local out = {}
    if obj == nil then return out end
    local td = quiet(function() return obj:get_type_definition() end)
    local fields = td and quiet(function() return td:get_fields() end) or nil
    for_each_reflection(fields, function(field)
        local name = quiet(function() return field:get_name() end)
        local type_name = quiet(function()
            local ft = field:get_type()
            return ft and ft:get_full_name() or nil
        end)
        if name ~= nil and profile_interesting(name, type_name) then
            local value = quiet(function() return obj:get_field(name) end)
            local kind = type(value)
            if kind == "number" or kind == "boolean" or kind == "string" then
                out[tostring(name)] = value
            else
                local numeric = tonumber(value)
                if numeric ~= nil then out[tostring(name)] = numeric end
            end
        end
    end)
    return out
end

local function bitset_value(bitset, index)
    if bitset == nil then return nil end
    local value = quiet(function() return bitset:call("isOn(System.Int32)", index) end)
    if value == nil then value = quiet(function() return bitset:call("get_Item(System.Int32)", index) end) end
    if type(value) == "boolean" then return value end
    if type(value) == "number" then return value ~= 0 end
    return nil
end

local function story_profile_snapshot()
    local out = {
        available = false,
        progress = {},
        story_617_620 = {},
        package_617_620 = {},
        enabled_story_580_630 = {},
        enabled_package_580_630 = {},
    }
    local manager = quiet(function() return sdk.get_managed_singleton("app.SaveDataManager") end)
    local user_save = manager and quiet(function() return manager:getCurrentUserSaveData() end) or nil
    if user_save == nil then return out end
    local story = quiet(function() return user_save:get_field("_Story") end)
        or quiet(function() return user_save:call("get_Story()") end)
    if story == nil then return out end
    out.available = true
    out.save_address = quiet(function() return tostring(user_save:get_address()) end)
    out.story_address = quiet(function() return tostring(story:get_address()) end)

    for _, name in ipairs({
        "StoryStartStageID", "GuideMissionId", "ActivityID", "ProgressId",
        "PartySyncProgressId", "MemberListProgressId",
    }) do
        out.progress[name] = scalar_probe_value(quiet(function() return story:get_field(name) end))
    end

    local story_bits = quiet(function() return story:call("get_StoryFlag()") end)
        or quiet(function() return story:get_field("_StoryFlag") end)
    local package_bits = quiet(function() return story:call("get_StoryPackageFlag()") end)
        or quiet(function() return story:get_field("_StoryPackageFlag") end)

    for flag = 580, 630 do
        local s = bitset_value(story_bits, flag)
        local p = bitset_value(package_bits, flag)
        if s == true then out.enabled_story_580_630[#out.enabled_story_580_630 + 1] = flag end
        if p == true then out.enabled_package_580_630[#out.enabled_package_580_630 + 1] = flag end
    end
    for flag = 617, 620 do
        out.story_617_620[tostring(flag)] = bitset_value(story_bits, flag)
        out.package_617_620[tostring(flag)] = bitset_value(package_bits, flag)
    end
    return out
end

local function join_numbers(values)
    local out = {}
    for _, value in ipairs(values or {}) do out[#out + 1] = tostring(value) end
    return table.concat(out, ",")
end

local function profile_collection_count(collection)
    if collection == nil then return nil end
    local count = quiet(function() return collection:get_Count() end)
    if type(count) == "number" then return count end
    local length = quiet(function() return #collection end)
    if type(length) == "number" then return length end
    return nil
end

local function found_summary(items)
    local out = {}
    for _, fixed_id in ipairs({626, 627, 628, 629}) do
        local row = items and items[tostring(fixed_id)] or nil
        out[#out + 1] = string.format(
            "%d:r%s=%s", fixed_id,
            tostring(row and row.runtime_id), tostring(row and row.item_found)
        )
    end
    return table.concat(out, ",")
end


local function probe_object_address(obj)
    if obj == nil then return nil end
    local address = quiet(function() return obj:get_address() end)
    return address ~= nil and tostring(address) or nil
end

local function character_slot_snapshot()
    local out = {
        resolved = false,
        raw_index = nil,
        display_guess = nil,
        source = nil,
        save_address = nil,
        hunter_id = nil,
        hunter_short_id = nil,
        candidates = {},
        collection_matches = {},
    }

    local manager = quiet(function() return sdk.get_managed_singleton("app.SaveDataManager") end)
    local save = manager and quiet(function() return manager:getCurrentUserSaveData() end) or nil
    if manager == nil or save == nil then return out end
    out.save_address = probe_object_address(save)
    out.hunter_id = scalar_probe_value(quiet(function() return save:get_field("HunterId") end))
    out.hunter_short_id = scalar_probe_value(quiet(function() return save:get_field("HunterShortId") end))

    local function accept_candidate(source, value)
        local number = probe_number(value)
        if number == nil then return end
        out.candidates[source] = number
        -- _CurrentUserIndex is the platform/account user index. The 0.0.94
        -- comparison proved it remains 0 while the loaded Wilds character/save
        -- object changes, so never present it as character slot 1.
        local eligible = source ~= "field:_CurrentUserIndex"
            and source ~= "method:get_CurrentUserIndex()"
            and source ~= "method:getCurrentUserIndex()"
        if eligible and out.resolved ~= true and number >= 0 and number <= 16 then
            out.resolved = true
            out.raw_index = number
            out.display_guess = number + 1
            out.source = source
        end
    end

    -- Known/likely names first. They are read-only getter/field probes and fail
    -- silently when a build uses different names.
    for _, name in ipairs({
        "_CurrentUserIndex", "_CurrentUserSaveDataIndex", "_CurrentUserSaveIndex",
        "_CurrentSaveDataIndex", "_CurrentSaveIndex", "_CurrentSaveSlot",
        "_CurrentSlot", "<CurrentUserIndex>k__BackingField",
        "<CurrentUserSaveDataIndex>k__BackingField",
        "<CurrentSaveDataIndex>k__BackingField", "<CurrentSaveSlot>k__BackingField",
    }) do
        accept_candidate("field:" .. name, quiet(function() return manager:get_field(name) end))
    end

    for _, name in ipairs({
        "get_CurrentUserIndex()", "get_CurrentUserSaveDataIndex()",
        "get_CurrentUserSaveIndex()", "get_CurrentSaveDataIndex()",
        "get_CurrentSaveIndex()", "get_CurrentSaveSlot()", "get_CurrentSlot()",
        "getCurrentUserIndex()", "getCurrentUserSaveDataIndex()",
        "getCurrentUserSaveIndex()", "getCurrentSaveDataIndex()",
        "getCurrentSaveIndex()", "getCurrentSaveSlot()", "getCurrentSlot()",
    }) do
        accept_candidate("method:" .. name, quiet(function() return manager:call(name) end))
    end

    -- Fallback: inspect SaveDataManager fields whose names/types look like save
    -- slot collections. If one contains the exact current cUserSaveParam object,
    -- its zero-based collection index is a much stronger slot candidate than an
    -- arbitrary pointer identity.
    local td = quiet(function() return manager:get_type_definition() end)
    local fields = td and quiet(function() return td:get_fields() end) or nil
    for_each_reflection(fields, function(field)
        local name = quiet(function() return field:get_name() end)
        local field_type = quiet(function()
            local ft = field:get_type()
            return ft and ft:get_full_name() or nil
        end)
        local lower = (tostring(name or "") .. " " .. tostring(field_type or "")):lower()

        if lower:find("slot", 1, true)
            or lower:find("saveindex", 1, true)
            or lower:find("userindex", 1, true) then
            accept_candidate("reflect:" .. tostring(name),
                quiet(function() return manager:get_field(name) end))
        end

        if lower:find("save", 1, true)
            and (lower:find("user", 1, true)
                or lower:find("param", 1, true)
                or lower:find("data", 1, true)) then
            local collection = quiet(function() return manager:get_field(name) end)
            local count = collection_count_any(collection)
            if count ~= nil and count > 0 and count <= 32 then
                for index = 0, count - 1 do
                    local entry = collection_item_any(collection, index)
                    if probe_object_address(entry) == out.save_address then
                        out.collection_matches[tostring(name)] = index
                        -- Prefer an exact collection identity match over a
                        -- speculative numeric field/method candidate.
                        out.resolved = true
                        out.raw_index = index
                        out.display_guess = index + 1
                        out.source = "collection:" .. tostring(name)
                        break
                    end
                end
            end
        end
    end)

    return out
end

local function character_slot_text(slot)
    if slot == nil then return "slot=unknown" end
    return string.format(
        "slot_resolved=%s slot_raw=%s slot_guess=%s slot_source=%s save=%s hunter_id=%s hunter_short_id=%s",
        tostring(slot.resolved), tostring(slot.raw_index), tostring(slot.display_guess),
        tostring(slot.source), tostring(slot.save_address),
        tostring(slot.hunter_id), tostring(slot.hunter_short_id)
    )
end

local function capture_profile(reason, gui)
    selector_dependency_probe.suppress = (selector_dependency_probe.suppress or 0) + 1
    local story = story_profile_snapshot()
    local items = mantle_item_snapshot()
    selector_dependency_probe.suppress = math.max(0, (selector_dependency_probe.suppress or 1) - 1)
    local equip_type_select = gui and (
        quiet(function() return gui:call("get__EquipTypeSelect()") end)
        or quiet(function() return gui:get_field("<_EquipTypeSelect>k__BackingField") end)
    ) or nil
    local box_controller = gui and (
        quiet(function() return gui:call("get__EquipBoxController()") end)
        or quiet(function() return gui:get_field("<_EquipBoxController>k__BackingField") end)
    ) or nil
    local active_list = box_controller and quiet(function() return box_controller:call("get__ActiveSkillDataList()") end) or nil
    local active_entries = {}
    local active_count = profile_collection_count(active_list) or 0
    if active_count > 8 then active_count = 8 end
    for index = 0, active_count - 1 do
        local entry = quiet(function() return active_list:get_Item(index) end)
        local data = entry and (
            quiet(function() return entry:call("get_ActiveSkill()") end)
            or quiet(function() return entry:get_field("_ActiveSkill") end)
        ) or nil
        active_entries[tostring(index)] = active_skill_data_snapshot(data)
    end

    local character_slot = character_slot_snapshot()
    local event = {
        reason = reason,
        story = story,
        character_slot = character_slot,
        item_ownership = items,
        gui = profile_scalar_fields(gui),
        equip_type_select = profile_scalar_fields(equip_type_select),
        equip_box_controller = profile_scalar_fields(box_controller),
        active_list_count = profile_collection_count(active_list),
        active_list_entries = active_entries,
        is_story_main = gui and quiet(function() return gui:call("isStoryMain()") end) or nil,
    }
    profile_events[#profile_events + 1] = event
    while #profile_events > 24 do table.remove(profile_events, 1) end

    info(string.format(
        "MANTLE_PROFILE reason=%s save=%s slot_raw=%s slot_guess=%s slot_source=%s progress=%s stage=%s story617=%s package617=%s story618=%s package618=%s story619=%s package619=%s story620=%s package620=%s found=[%s] active_list=%s",
        tostring(reason), tostring(story.save_address),
        tostring(character_slot.raw_index), tostring(character_slot.display_guess),
        tostring(character_slot.source), tostring(story.progress.ProgressId),
        tostring(story.progress.StoryStartStageID), tostring(story.story_617_620["617"]),
        tostring(story.package_617_620["617"]), tostring(story.story_617_620["618"]),
        tostring(story.package_617_620["618"]), tostring(story.story_617_620["619"]),
        tostring(story.package_617_620["619"]), tostring(story.story_617_620["620"]),
        tostring(story.package_617_620["620"]), found_summary(items),
        tostring(event.active_list_count)
    ))
    info("MANTLE_PROFILE_BITS reason=" .. tostring(reason)
        .. " story580_630=[" .. join_numbers(story.enabled_story_580_630) .. "]"
        .. " package580_630=[" .. join_numbers(story.enabled_package_580_630) .. "]")

    local ok, dump_error = pcall(function()
        return json.dump_file(PROFILE_OUTPUT, { read_only = true, profiles = profile_events }, 4)
    end)
    if not ok then info("MANTLE_PROFILE_SAVE_FAILED error=" .. tostring(dump_error)) end
    return event
end

local function mantle_keyword(name, type_name)
    local text = (tostring(name or "") .. " " .. tostring(type_name or "")):lower()
    return text:find("active", 1, true) ~= nil
        or text:find("mantle", 1, true) ~= nil
        or text:find("skill", 1, true) ~= nil
end

local function mantle_fields(obj)
    local out = {}
    if obj == nil then return out end
    local td = quiet(function() return obj:get_type_definition() end)
    local fields = td and quiet(function() return td:get_fields() end) or nil
    for_each_reflection(fields, function(field)
        local name = quiet(function() return field:get_name() end)
        local type_name = quiet(function()
            local ft = field:get_type()
            return ft and ft:get_full_name() or nil
        end)
        if name ~= nil and mantle_keyword(name, type_name) then
            local value = quiet(function() return obj:get_field(name) end)
            out[tostring(name)] = scalar_probe_value(value)
        end
    end)
    return out
end

local function player_equip_chain()
    local pm = quiet(function() return sdk.get_managed_singleton("app.PlayerManager") end)
    local master = pm and quiet(function() return pm:getMasterPlayer() end) or nil
    local holder = master and quiet(function() return master:get_ContextHolder() end) or nil
    local hunter_context = holder and quiet(function() return holder:get_Hunter() end) or nil
    local create_info = hunter_context and quiet(function() return hunter_context:get_CreateInfo() end) or nil
    local character = master and quiet(function() return master:get_Character() end) or nil
    return {
        master = master,
        holder = holder,
        hunter_context = hunter_context,
        create_info = create_info,
        character = character,
    }
end

local function sorted_snapshot_text(snapshot)
    local rows = {}
    for scope, values in pairs(snapshot or {}) do
        if type(values) == "table" then
            local fields = {}
            for key, value in pairs(values) do
                fields[#fields + 1] = tostring(key) .. "=" .. tostring(value)
            end
            table.sort(fields)
            if #fields > 0 then
                rows[#rows + 1] = tostring(scope) .. "{" .. table.concat(fields, ",") .. "}"
            end
        end
    end
    table.sort(rows)
    return #rows > 0 and table.concat(rows, " ") or "no_active_skill_fields"
end

local function array_or_list_count(collection)
    if collection == nil then return nil end
    local count = quiet(function() return collection:get_Count() end)
    if type(count) == "number" then return count end
    local length = quiet(function() return #collection end)
    if type(length) == "number" then return length end
    return nil
end

local function equip_work_snapshot(work)
    if work == nil then return nil end
    local out = mantle_fields(work)
    out.__type = quiet(function()
        local td = work:get_type_definition()
        return td and td:get_full_name() or nil
    end)
    return out
end

local function equip_works_snapshot(gui)
    if gui == nil then return nil end
    local works = quiet(function() return gui:get_field("<_EquipWorks>k__BackingField") end)
        or quiet(function() return gui:get_field("_EquipWorks") end)
    if works == nil then return nil end

    local out = { count = array_or_list_count(works), rows = {} }
    local max_rows = tonumber(out.count) or 8
    if max_rows > 12 then max_rows = 12 end
    for index = 0, max_rows - 1 do
        local work = quiet(function() return works:get_element(index) end)
            or quiet(function() return works:get_Item(index) end)
            or quiet(function() return works[index] end)
        if work ~= nil then
            out.rows[tostring(index)] = equip_work_snapshot(work)
        end
    end
    return out
end

local function equipment_menu_snapshot(gui)
    local chain = player_equip_chain()
    local snapshot = {
        gui = profile_scalar_fields(gui),
        master = mantle_fields(chain.master),
        holder = mantle_fields(chain.holder),
        hunter_context = mantle_fields(chain.hunter_context),
        create_info = mantle_fields(chain.create_info),
        character = mantle_fields(chain.character),
    }

    if gui ~= nil then
        snapshot.root_menu = root_menu_snapshot(gui)
        local equip_context = quiet(function() return gui:get_field("EquipChangeContext") end)
        snapshot.equip_context = mantle_fields(equip_context)
        local current_set = quiet(function() return gui:get_field("_CurrentEquipSet") end)
        snapshot.current_equip_set = mantle_fields(current_set)
        snapshot.equip_works = equip_works_snapshot(gui)

        local equip_type_select = quiet(function() return gui:get_field("<_EquipTypeSelect>k__BackingField") end)
        snapshot.equip_type_select = profile_scalar_fields(equip_type_select)

        local box_controller = quiet(function() return gui:get_field("<_EquipBoxController>k__BackingField") end)
        if box_controller ~= nil then
            local active_list = quiet(function() return box_controller:call("get__ActiveSkillDataList()") end)
            snapshot.active_skill_list = {
                count = array_or_list_count(active_list),
                type = quiet(function()
                    local td = active_list and active_list:get_type_definition()
                    return td and td:get_full_name() or nil
                end),
            }
        end
    end
    return snapshot
end

local function push_equip_menu_event(method_name, phase, gui, args)
    local event = {
        method = method_name,
        phase = phase,
        snapshot = equipment_menu_snapshot(gui),
        args = {},
    }
    for index = 3, 6 do
        local raw = args and args[index] or nil
        if raw ~= nil then
            event.args[tostring(index)] = quiet(function() return sdk.to_int64(raw) end)
                or scalar_probe_value(raw)
        end
    end

    if method_name == "setEquipWork(app.savedata.cEquipWork[], System.Boolean[])" and args ~= nil then
        local none_values = quiet(function() return sdk.to_managed_object(args[4]) end)
        event.set_equip_none_flags = bool_array_snapshot(none_values)
        info("MANTLE_EQUIP_WORK_FLAGS phase=" .. tostring(phase)
            .. " values=[" .. bool_array_text(event.set_equip_none_flags) .. "]")
    end

    local root = event.snapshot and event.snapshot.root_menu or nil
    if root ~= nil and (
        method_name == "onOpen()"
        or method_name == "requestSubMenu(app.GUI080001.SUBMENU_TYPE, app.EquipDef.EquipSet)"
        or method_name == "callbackSubMenuDecide(via.gui.Control, via.gui.SelectItem, System.UInt32)"
        or method_name == "setEquipType(app.EquipDef.EQUIP_INDEX)"
        or method_name == "activateEquipBox()"
        or method_name == "activateAllEquipBox()"
        or method_name == "changeEquipBoxFlag()"
        or method_name == "setActiveSkillData"
    ) then
        info(string.format(
            "MANTLE_ROOT_ROUTE phase=%s method=%s mode=%s equip_index=%s list_index=%s active_list=%s submenu_index=%s submenu_items=%s none=[%s] args=%s,%s,%s,%s",
            tostring(phase), tostring(method_name), tostring(root.mode),
            tostring(root.controller_equip_index), tostring(root.controller_list_index),
            tostring(root.active_list_count), compact_collection(root.submenu_index),
            compact_nested(root.submenu_items), bool_array_text(root.none_flags),
            tostring(event.args["3"]), tostring(event.args["4"]),
            tostring(event.args["5"]), tostring(event.args["6"])
        ))
    end

    equip_menu_probe.events[#equip_menu_probe.events + 1] = event
    while #equip_menu_probe.events > 80 do table.remove(equip_menu_probe.events, 1) end

    local sig = tostring(method_name) .. ":" .. tostring(phase) .. ":"
        .. sorted_snapshot_text(event.snapshot)
        .. ":args=" .. tostring(event.args["3"]) .. "," .. tostring(event.args["4"])
    if sig ~= equip_menu_probe.last_signature then
        equip_menu_probe.last_signature = sig
        info(string.format(
            "MANTLE_EQUIP_MENU phase=%s method=%s %s arg3=%s arg4=%s arg5=%s arg6=%s",
            tostring(phase), tostring(method_name),
            sorted_snapshot_text(event.snapshot),
            tostring(event.args["3"]), tostring(event.args["4"]),
            tostring(event.args["5"]), tostring(event.args["6"])
        ))
    end
end


local function dependency_object_address(obj)
    if obj == nil then return nil end
    local address = quiet(function() return obj:get_address() end)
    return address ~= nil and tostring(address) or nil
end

local function append_selector_dependency(kind, fields)
    if not selector_dependency_probe.active or (selector_dependency_probe.suppress or 0) > 0 then return end
    local event = fields or {}
    event.kind = kind
    event.cycle = selector_dependency_probe.cycle
    selector_dependency_probe.events[#selector_dependency_probe.events + 1] = event
    while #selector_dependency_probe.events > 240 do
        table.remove(selector_dependency_probe.events, 1)
    end

    local parts = {}
    for key, value in pairs(event) do
        if key ~= "kind" and key ~= "cycle" then
            parts[#parts + 1] = tostring(key) .. "=" .. tostring(value)
        end
    end
    table.sort(parts)
    info("MANTLE_SELECTOR_DEP cycle=" .. tostring(event.cycle)
        .. " kind=" .. tostring(kind)
        .. (#parts > 0 and " " .. table.concat(parts, " ") or ""))
end


local function append_radial_dependency(kind, fields)
    if not radial_dependency_probe.active then return end
    local event = fields or {}
    event.kind = kind
    event.cycle = radial_dependency_probe.cycle
    radial_dependency_probe.events[#radial_dependency_probe.events + 1] = event
    while #radial_dependency_probe.events > 300 do
        table.remove(radial_dependency_probe.events, 1)
    end

    local parts = {}
    for key, value in pairs(event) do
        if key ~= "kind" and key ~= "cycle" then
            parts[#parts + 1] = tostring(key) .. "=" .. tostring(value)
        end
    end
    table.sort(parts)
    info("MANTLE_RADIAL_DEP cycle=" .. tostring(event.cycle)
        .. " kind=" .. tostring(kind)
        .. (#parts > 0 and " " .. table.concat(parts, " ") or ""))
end


local function radial_record_query(kind, id, result, raw_int, object_address)
    if not radial_dependency_probe.active or id == nil then return end
    local numeric_id = tonumber(id)
    if numeric_id == nil or numeric_id < 0 or numeric_id > 1000000 then return end

    local key = tostring(kind) .. ":" .. tostring(numeric_id) .. ":" .. tostring(object_address)
    local row = radial_dependency_probe.query_map[key]
    if row == nil then
        row = {
            kind = kind,
            id = numeric_id,
            result = result,
            raw_int = raw_int,
            object = object_address,
            current_item_param = object_address == radial_dependency_probe.item_param_address,
            count = 0,
        }
        radial_dependency_probe.query_map[key] = row
        radial_dependency_probe.query_order[#radial_dependency_probe.query_order + 1] = key
    end
    row.count = (tonumber(row.count) or 0) + 1
    row.result = result
    row.raw_int = raw_int
end

local function current_askill_equip_index(save)
    if save == nil then return nil end
    local equip = quiet(function() return save:get_field("_Equip") end)
        or quiet(function() return save:call("get_Equip()") end)
    local equip_index = equip and (
        quiet(function() return equip:get_field("_EquipIndex") end)
        or quiet(function() return equip:call("get_EquipIndex()") end)
    ) or nil
    local values = equip_index and (
        quiet(function() return equip_index:get_field("Index") end)
        or quiet(function() return equip_index:get_field("_Index") end)
        or quiet(function() return equip_index:call("get_Index()") end)
    ) or nil
    return probe_number(collection_item_any(values, 8))
end

local function radial_query_rows()
    local rows = {}
    for _, key in ipairs(radial_dependency_probe.query_order or {}) do
        local row = radial_dependency_probe.query_map[key]
        if row ~= nil then rows[#rows + 1] = row end
    end
    return rows
end

local function radial_true_item_ids(rows)
    local ids, seen = {}, {}
    for _, row in ipairs(rows or {}) do
        if row.kind == "item_found" and row.result == true and row.current_item_param == true
            and not seen[row.id] then
            seen[row.id] = true
            ids[#ids + 1] = row.id
        end
    end
    table.sort(ids)
    return ids
end

local function radial_fixed_visibility_snapshot(item_param)
    local out = {}
    if item_param == nil then return out end

    -- Direct read-only diagnostic samples. Suspend trace collection so these
    -- probe calls never masquerade as queries made by the game's radial UI.
    local trace_was_active = radial_dependency_probe.active
    radial_dependency_probe.active = false
    for id = 1, 12 do
        local value = quiet(function()
            return item_param:call("isFixItemVisible(System.Int32)", id)
        end)
        if type(value) == "boolean" then
            out[tostring(id)] = value
        else
            out[tostring(id)] = probe_number(value)
        end
    end
    radial_dependency_probe.active = trace_was_active
    return out
end

local function radial_fixed_visibility_text(snapshot)
    local parts = {}
    for id = 1, 12 do
        parts[#parts + 1] = tostring(id) .. "=" .. tostring(snapshot and snapshot[tostring(id)])
    end
    return "[" .. table.concat(parts, ",") .. "]"
end

local function radial_shortcut_palette_snapshot(item_param)
    local out = {
        available = false,
        address = nil,
        current_index = nil,
        palette_count = 0,
        palettes = {},
    }
    if item_param == nil then return out end

    local pallet = quiet(function() return item_param:get_field("_ShortcutPallet") end)
    if pallet == nil then return out end

    out.available = true
    out.address = probe_object_address(pallet)
    out.current_index = probe_number(quiet(function() return pallet:get_field("CurrentIndex") end))

    local shortcut_data = quiet(function() return pallet:get_field("_ShortcutData") end)
    local palette_count = collection_count_any(shortcut_data) or 0
    out.palette_count = palette_count

    local max_palettes = math.min(palette_count, 8)
    for palette_index = 0, max_palettes - 1 do
        local palette = collection_item_any(shortcut_data, palette_index)
        local row = {
            index = palette_index,
            items = {},
        }
        local items = palette and quiet(function() return palette:get_field("_Items") end) or nil
        local item_count = collection_count_any(items) or 0
        local max_items = math.min(item_count, 12)
        for item_index = 0, max_items - 1 do
            local item = collection_item_any(items, item_index)
            row.items[#row.items + 1] = {
                slot = item_index,
                type = probe_number(item and quiet(function() return item:get_field("Type") end) or nil),
                value = probe_number(item and quiet(function() return item:get_field("Value") end) or nil),
            }
        end
        out.palettes[#out.palettes + 1] = row
    end
    return out
end

local function radial_shortcut_palette_text(snapshot)
    if snapshot == nil or snapshot.available ~= true then return "unavailable" end
    local pallets = {}
    for _, palette in ipairs(snapshot.palettes or {}) do
        local entries = {}
        for _, item in ipairs(palette.items or {}) do
            if item.type ~= nil and item.type ~= -1 then
                entries[#entries + 1] = tostring(item.slot)
                    .. ":" .. tostring(item.type) .. "/" .. tostring(item.value)
            end
        end
        if #entries > 0 then
            pallets[#pallets + 1] = "p" .. tostring(palette.index)
                .. "={" .. table.concat(entries, ",") .. "}"
        end
    end
    return "index=" .. tostring(snapshot.current_index)
        .. " count=" .. tostring(snapshot.palette_count)
        .. " " .. table.concat(pallets, " ")
end

local function radial_shortcut_element_snapshot(element, source, enabled)
    if element == nil then return nil end
    local param = quiet(function()
        return element:get_field("<_ShortcutItemParam>k__BackingField")
    end)
    local selected = quiet(function()
        return element:get_field("<_Selected>k__BackingField")
    end)
    local row = {
        address = probe_object_address(element),
        source = source,
        selected = selected,
        enabled = enabled,
        item_id = probe_number(
            quiet(function() return element:call("get_ItemId()") end)
            or quiet(function() return element:get_field("<ItemId>k__BackingField") end)
        ),
        item_id_backing = probe_number(
            quiet(function() return element:get_field("<ItemId>k__BackingField") end)
        ),
        recipe_id = probe_number(
            quiet(function() return element:get_field("<RecipeId>k__BackingField") end)
        ),
        communication_id = probe_number(
            quiet(function() return element:get_field("<CommunicationId>k__BackingField") end)
        ),
        element_type = probe_number(
            quiet(function() return element:get_field("<Type>k__BackingField") end)
        ),
        shortcut_param = probe_object_address(param),
        shortcut_type = probe_number(param and quiet(function() return param:get_field("Type") end) or nil),
        shortcut_value = probe_number(param and quiet(function() return param:get_field("Value") end) or nil),
    }
    return row
end

local function radial_record_shortcut_element(element, source, enabled)
    if not radial_dependency_probe.active then return end
    local row = radial_shortcut_element_snapshot(element, source, enabled)
    if row == nil then return end

    local key = table.concat({
        tostring(row.address), tostring(row.source), tostring(row.selected),
        tostring(row.enabled), tostring(row.item_id), tostring(row.item_id_backing),
        tostring(row.recipe_id), tostring(row.communication_id),
        tostring(row.element_type), tostring(row.shortcut_type), tostring(row.shortcut_value),
    }, "|")
    if radial_dependency_probe.shortcut_element_map[key] ~= nil then
        radial_dependency_probe.shortcut_element_map[key].count =
            radial_dependency_probe.shortcut_element_map[key].count + 1
        return
    end

    row.count = 1
    radial_dependency_probe.shortcut_element_map[key] = row
    radial_dependency_probe.shortcut_element_order[#radial_dependency_probe.shortcut_element_order + 1] = key
    info(string.format(
        "MANTLE_RADIAL_SHORTCUT source=%s addr=%s selected=%s enabled=%s item=%s backing=%s recipe=%s communication=%s element_type=%s shortcut=%s/%s",
        tostring(row.source), tostring(row.address), tostring(row.selected), tostring(row.enabled),
        tostring(row.item_id), tostring(row.item_id_backing), tostring(row.recipe_id),
        tostring(row.communication_id), tostring(row.element_type),
        tostring(row.shortcut_type), tostring(row.shortcut_value)
    ))
end

local function radial_shortcut_element_rows()
    local out = {}
    for _, key in ipairs(radial_dependency_probe.shortcut_element_order or {}) do
        out[#out + 1] = radial_dependency_probe.shortcut_element_map[key]
    end
    return out
end

local function radial_record_gui030208(gui)
    if not radial_dependency_probe.active or gui == nil then return end
    local address = probe_object_address(gui)
    if address == nil or radial_dependency_probe.gui030208_map[address] ~= nil then return end
    local row = {
        address = address,
        type = quiet(function()
            local td = gui:get_type_definition()
            return td and td:get_full_name() or nil
        end),
    }
    radial_dependency_probe.gui030208_map[address] = row
    radial_dependency_probe.gui030208_order[#radial_dependency_probe.gui030208_order + 1] = address
    info("MANTLE_RADIAL_GUI030208 addr=" .. tostring(address) .. " type=" .. tostring(row.type))
end

local function radial_gui030208_rows()
    local out = {}
    for _, address in ipairs(radial_dependency_probe.gui030208_order or {}) do
        out[#out + 1] = radial_dependency_probe.gui030208_map[address]
    end
    return out
end


local function radial_runtime_type_name(obj)
    if obj == nil then return nil end
    return quiet(function()
        local td = obj:get_type_definition()
        return td and td:get_full_name() or nil
    end)
end

local function radial_value_snapshot(value)
    if value == nil then return nil end
    local kind = type(value)
    if kind == "number" or kind == "boolean" or kind == "string" then
        return value
    end

    local obj = quiet(function() return sdk.to_managed_object(value) end) or value
    local count = collection_count_any(obj)
    local row = {
        address = probe_object_address(obj),
        type = radial_runtime_type_name(obj),
        count = count,
    }
    if count ~= nil and count >= 0 and count <= 64 then
        row.values = scalar_collection_snapshot(obj, 64)
    end
    return row
end

local function radial_object_snapshot(obj, max_fields)
    if obj == nil then return { available = false } end
    local out = {
        available = true,
        address = probe_object_address(obj),
        type = radial_runtime_type_name(obj),
        fields = {},
    }
    local td = quiet(function() return obj:get_type_definition() end)
    local fields = td and quiet(function() return td:get_fields() end) or nil
    local captured = 0
    for_each_reflection(fields, function(field)
        if captured >= (max_fields or 96) then return end
        local name = quiet(function() return field:get_name() end)
        if name ~= nil then
            local value = quiet(function() return obj:get_field(name) end)
            out.fields[tostring(name)] = radial_value_snapshot(value)
            captured = captured + 1
        end
    end)
    out.field_count = captured
    return out
end

local function radial_deep_value_snapshot(value, max_items)
    if value == nil then return { available = false } end
    local kind = type(value)
    if kind == "number" or kind == "boolean" or kind == "string" then
        return { available = true, scalar = value, lua_type = kind }
    end

    local obj = quiet(function() return sdk.to_managed_object(value) end) or value
    local count = collection_count_any(obj)
    local out = {
        available = true,
        type = radial_runtime_type_name(obj),
        address = probe_object_address(obj),
        count = count,
    }
    if count ~= nil and count >= 0 then
        out.items = {}
        local limit = math.min(count, max_items or 64)
        for index = 0, limit - 1 do
            local item = collection_item_any(obj, index)
            local scalar = probe_number(item)
            if scalar ~= nil then
                out.items[tostring(index)] = { scalar = scalar }
            else
                local child = quiet(function() return sdk.to_managed_object(item) end) or item
                out.items[tostring(index)] = radial_object_snapshot(child, 40)
            end
        end
    else
        out.object = radial_object_snapshot(obj, 160)
    end
    return out
end

local RADIAL_PART_FIELDS = {
    item_box = "<_PartsItemBox>k__BackingField",
    tab = "<_PartsTab>k__BackingField",
    shortcut = "<_PartsShortcut>k__BackingField",
    recipe = "<_PartsRecipeList>k__BackingField",
    communication = "<_PartsCommunication>k__BackingField",
    text_list = "<_PartsTextList>k__BackingField",
}

local function radial_parts_state(gui, source)
    if gui == nil then return nil end
    local row = {
        source = source,
        gui = probe_object_address(gui),
        tab_type = probe_number(
            quiet(function() return gui:call("get__TabType()") end)
            or quiet(function() return gui:get_field("<_TabType>k__BackingField") end)
        ),
        pallet_index = probe_number(
            quiet(function() return gui:call("get_PalletIndex()") end)
            or quiet(function() return gui:get_field("<PalletIndex>k__BackingField") end)
        ),
        parts = {},
    }
    for label, field_name in pairs(RADIAL_PART_FIELDS) do
        local part = quiet(function() return gui:get_field(field_name) end)
        row.parts[label] = radial_object_snapshot(part, 120)
    end
    return row
end

local function radial_parts_state_signature(row)
    if row == nil then return "nil" end
    local parts = {
        tostring(row.source),
        tostring(row.gui),
        tostring(row.tab_type),
        tostring(row.pallet_index),
    }
    for _, label in ipairs({"item_box", "tab", "shortcut", "recipe", "communication", "text_list"}) do
        local part = row.parts and row.parts[label] or nil
        parts[#parts + 1] = label .. "=" .. tostring(part and part.address)
        if part and part.fields then
            local field_rows = {}
            for name, value in pairs(part.fields) do
                if type(value) == "table" then
                    field_rows[#field_rows + 1] = tostring(name) .. ":"
                        .. tostring(value.address) .. ":" .. tostring(value.count)
                else
                    field_rows[#field_rows + 1] = tostring(name) .. ":" .. tostring(value)
                end
            end
            table.sort(field_rows)
            parts[#parts + 1] = table.concat(field_rows, ",")
        end
    end
    return table.concat(parts, "|")
end

local function radial_record_parts_state(gui, source)
    if not radial_dependency_probe.active or gui == nil then return end
    local row = radial_parts_state(gui, source)
    local key = radial_parts_state_signature(row)
    if radial_dependency_probe.parts_state_map[key] ~= nil then
        radial_dependency_probe.parts_state_map[key].count =
            (radial_dependency_probe.parts_state_map[key].count or 1) + 1
        return
    end
    row.count = 1
    radial_dependency_probe.parts_state_map[key] = row
    radial_dependency_probe.parts_state_order[#radial_dependency_probe.parts_state_order + 1] = key
    while #radial_dependency_probe.parts_state_order > 80 do
        local old = table.remove(radial_dependency_probe.parts_state_order, 1)
        radial_dependency_probe.parts_state_map[old] = nil
    end

    local item_box = row.parts and row.parts.item_box or nil
    info(string.format(
        "MANTLE_RADIAL_PARTS source=%s gui=%s tab=%s pallet=%s item_box=%s item_box_fields=%s",
        tostring(source), tostring(row.gui), tostring(row.tab_type),
        tostring(row.pallet_index), tostring(item_box and item_box.address),
        tostring(item_box and item_box.field_count)
    ))
end

local function radial_parts_state_rows()
    local out = {}
    for _, key in ipairs(radial_dependency_probe.parts_state_order or {}) do
        local row = radial_dependency_probe.parts_state_map[key]
        if row ~= nil then out[#out + 1] = row end
    end
    return out
end

local function radial_record_parts_method(obj, method_name)
    if not radial_dependency_probe.active or obj == nil then return end
    local event = {
        method = method_name,
        address = probe_object_address(obj),
        type = radial_runtime_type_name(obj),
        snapshot = radial_object_snapshot(obj, 120),
    }
    radial_dependency_probe.parts_method_events[#radial_dependency_probe.parts_method_events + 1] = event
    while #radial_dependency_probe.parts_method_events > 120 do
        table.remove(radial_dependency_probe.parts_method_events, 1)
    end
    info("MANTLE_RADIAL_ITEMBOX_CALL method=" .. tostring(method_name)
        .. " addr=" .. tostring(event.address)
        .. " type=" .. tostring(event.type))
end

local function radial_record_itembox_event(kind, obj, fields)
    if not radial_dependency_probe.active then return end
    local row = fields or {}
    row.kind = kind
    row.address = probe_object_address(obj)
    row.type = radial_runtime_type_name(obj)
    if kind == "isSelectableItem" then
        radial_dependency_probe.itembox_grid_event_index =
            (radial_dependency_probe.itembox_grid_event_index or 0) + 1
        local grid_index = radial_dependency_probe.itembox_grid_event_index
        row.grid_call = grid_index
        row.grid_batch = math.floor((grid_index - 1) / 45) + 1
        row.grid_slot = (grid_index - 1) % 45
    end
    radial_dependency_probe.itembox_events[#radial_dependency_probe.itembox_events + 1] = row
    while #radial_dependency_probe.itembox_events > 400 do
        table.remove(radial_dependency_probe.itembox_events, 1)
    end
    if tonumber(row.item_id) == 408 or kind ~= "isSelectableItem" then
        info(string.format(
            "MANTLE_RADIAL_ITEMBOX_EVENT kind=%s type=%s item=%s arg4=%s arg5=%s original=%s effective=%s forced=%s",
            tostring(kind), tostring(row.type), tostring(row.item_id),
            tostring(row.arg4), tostring(row.arg5), tostring(row.original),
            tostring(row.effective), tostring(row.forced)
        ))
    end
end

local function install_exact_itembox_hooks(td, type_name)
    if td == nil then return 0, {} end
    local installed, names = 0, {}

    local selectable = quiet(function()
        return td:get_method("isSelectableItem(app.ItemDef.ID, System.Int32, app.ItemUtil.STOCK_DISABLE_TYPE)")
    end)
    if selectable ~= nil then
        local pending = nil
        local ok = pcall(function()
            sdk.hook(selectable, function(args)
                pending = {
                    obj = quiet(function() return sdk.to_managed_object(args[2]) end),
                    item_id = probe_number(args[3]),
                    arg4 = probe_number(args[4]),
                    arg5 = probe_number(args[5]),
                }
                return sdk.PreHookResult.CALL_ORIGINAL
            end, function(retval)
                if pending == nil then return retval end
                local original, raw = hook_bool_value(retval)
                local effective = original
                local forced = false
                if radial_dependency_probe.active
                    and radial_runtime_experiment.force_selectable_408
                    and tonumber(pending.item_id) == 408 then
                    effective = true
                    forced = original ~= true
                    retval = sdk.to_ptr(1)
                end
                radial_record_itembox_event("isSelectableItem", pending.obj, {
                    item_id = pending.item_id,
                    arg4 = pending.arg4,
                    arg5 = pending.arg5,
                    raw = raw,
                    original = original,
                    effective = effective,
                    forced = forced,
                })
                pending = nil
                return retval
            end)
        end)
        if ok then
            installed = installed + 1
            names[#names + 1] = "isSelectableItem"
        end
    end

    local active = quiet(function()
        return td:get_method("setActiveItem(app.ItemDef.ID)")
    end)
    if active ~= nil then
        local ok = pcall(function()
            sdk.hook(active, function(args)
                local obj = quiet(function() return sdk.to_managed_object(args[2]) end)
                radial_record_itembox_event("setActiveItem", obj, {
                    item_id = probe_number(args[3]),
                })
                return sdk.PreHookResult.CALL_ORIGINAL
            end, nil)
        end)
        if ok then
            installed = installed + 1
            names[#names + 1] = "setActiveItem"
        end
    end

    local decide = quiet(function()
        return td:get_method("callbackDecide(app.ItemDef.ID, System.Int32, via.gui.SelectItem)")
    end)
    if decide ~= nil then
        local ok = pcall(function()
            sdk.hook(decide, function(args)
                local obj = quiet(function() return sdk.to_managed_object(args[2]) end)
                radial_record_itembox_event("callbackDecide", obj, {
                    item_id = probe_number(args[3]),
                    arg4 = probe_number(args[4]),
                })
                return sdk.PreHookResult.CALL_ORIGINAL
            end, nil)
        end)
        if ok then
            installed = installed + 1
            names[#names + 1] = "callbackDecide"
        end
    end

    info("MANTLE_RADIAL_ITEMBOX_EXACT_HOOKS type=" .. tostring(type_name)
        .. " count=" .. tostring(installed)
        .. " names=[" .. table.concat(names, ",") .. "]")
    return installed, names
end

local function radial_record_menu_data_event(obj, retval)
    if not radial_dependency_probe.active then return end
    local event = {
        owner = probe_object_address(obj),
        owner_type = radial_runtime_type_name(obj),
        result_number = probe_number(retval),
        result = radial_deep_value_snapshot(retval, 64),
        owner_snapshot = radial_object_snapshot(obj, 160),
    }
    radial_dependency_probe.menu_data_events[#radial_dependency_probe.menu_data_events + 1] = event
    while #radial_dependency_probe.menu_data_events > 40 do
        table.remove(radial_dependency_probe.menu_data_events, 1)
    end
    info("MANTLE_RADIAL_GETMENUDATA owner=" .. tostring(event.owner_type)
        .. " result_type=" .. tostring(event.result and event.result.type)
        .. " result_count=" .. tostring(event.result and event.result.count)
        .. " result_number=" .. tostring(event.result_number))
end

local function install_live_itembox_menu_data_probe()
    local type_name = "app.GUI030213PartsItemBox"
    local td = sdk.find_type_definition(type_name)
    local method = td and quiet(function() return td:get_method("getMenuData()") end) or nil
    if method == nil then
        info("MANTLE_RADIAL_GETMENUDATA_HOOK_UNAVAILABLE type=" .. type_name)
        return false
    end
    local pending = nil
    local ok = pcall(function()
        sdk.hook(method, function(args)
            pending = quiet(function() return sdk.to_managed_object(args[2]) end)
            return sdk.PreHookResult.CALL_ORIGINAL
        end, function(retval)
            radial_record_menu_data_event(pending, retval)
            pending = nil
            return retval
        end)
    end)
    info("MANTLE_RADIAL_GETMENUDATA_HOOK type=" .. type_name
        .. " installed=" .. tostring(ok))
    return ok
end

local function radial_record_fixitem_event(kind, row, fields)
    if not radial_dependency_probe.active then return end
    local index = row and probe_number(quiet(function() return row:get_field("_Index") end)) or nil
    if tonumber(index) ~= 10 then return end
    local event = fields or {}
    event.kind = kind
    event.index = index
    event.row = probe_object_address(row)
    event.row_type = radial_runtime_type_name(row)
    event.item_runtime = row and probe_number(
        quiet(function() return row:call("get_ItemId()") end)
        or quiet(function() return row:get_field("<ItemId>k__BackingField") end)
    ) or nil
    event.item_fixed = row and probe_number(quiet(function() return row:get_field("_ItemId") end)) or nil
    event.story_runtime = row and probe_number(
        quiet(function() return row:call("get_StoryPackage()") end)
        or quiet(function() return row:get_field("<StoryPackage>k__BackingField") end)
    ) or nil
    event.story_fixed = row and probe_number(quiet(function() return row:get_field("_StoryPackage") end)) or nil
    radial_dependency_probe.fixitem_events[#radial_dependency_probe.fixitem_events + 1] = event
    while #radial_dependency_probe.fixitem_events > 80 do
        table.remove(radial_dependency_probe.fixitem_events, 1)
    end
    info(string.format(
        "MANTLE_RADIAL_FIXITEM10 kind=%s runtime=%s fixed=%s story_runtime=%s story_fixed=%s returned=%s",
        tostring(kind), tostring(event.item_runtime), tostring(event.item_fixed),
        tostring(event.story_runtime), tostring(event.story_fixed), tostring(event.returned)
    ))
end

local function install_fixitem10_probe()
    local data_td = sdk.find_type_definition("app.user_data.FixItems")
    local by_index = data_td and quiet(function()
        return data_td:get_method("getDataByIndex(System.Int32)")
    end) or nil
    if by_index ~= nil then
        local pending_index = nil
        sdk.hook(by_index, function(args)
            pending_index = probe_number(args[3])
            return sdk.PreHookResult.CALL_ORIGINAL
        end, function(retval)
            if radial_dependency_probe.active and tonumber(pending_index) == 10 then
                local row = quiet(function() return sdk.to_managed_object(retval) end)
                radial_record_fixitem_event("getDataByIndex", row, {})
            end
            pending_index = nil
            return retval
        end)
    end

    local row_td = sdk.find_type_definition("app.user_data.FixItems.cData")
    local story_method = row_td and quiet(function() return row_td:get_method("get_StoryPackage()") end) or nil
    if story_method ~= nil then
        local pending = nil
        sdk.hook(story_method, function(args)
            pending = quiet(function() return sdk.to_managed_object(args[2]) end)
            return sdk.PreHookResult.CALL_ORIGINAL
        end, function(retval)
            radial_record_fixitem_event("get_StoryPackage", pending, {
                returned = probe_number(retval),
            })
            pending = nil
            return retval
        end)
    end

    info("MANTLE_RADIAL_FIXITEM10_PROBE installed=true target_index=10")
    return true
end


local function radial_fixitem_row_snapshot(row)
    if row == nil then return nil end
    return {
        address = probe_object_address(row),
        type = radial_runtime_type_name(row),
        index = probe_number(quiet(function() return row:get_field("_Index") end)),
        item_runtime = probe_number(
            quiet(function() return row:call("get_ItemId()") end)
            or quiet(function() return row:get_field("<ItemId>k__BackingField") end)
        ),
        item_fixed = probe_number(quiet(function() return row:get_field("_ItemId") end)),
        -- Do not call get_StoryPackage() from inside its own hook: that
        -- creates recursive-hook noise. The serialized field is the same enum
        -- value we need for this diagnostic (140 for Equipped Mantles).
        story_runtime = probe_number(
            quiet(function() return row:get_field("<StoryPackage>k__BackingField") end)
            or quiet(function() return row:get_field("_StoryPackage") end)
        ),
        story_fixed = probe_number(quiet(function() return row:get_field("_StoryPackage") end)),
    }
end

local function radial_fixitem_row_from_arg(arg)
    if arg == nil then return nil end
    local row = quiet(function() return sdk.to_managed_object(arg) end)
    if row == nil or radial_runtime_type_name(row) ~= "app.user_data.FixItems.cData" then
        return nil
    end
    return radial_fixitem_row_snapshot(row)
end

local function radial_record_itemutil_event(kind, fields)
    if not radial_dependency_probe.active then return end
    local row = fields or {}
    row.kind = kind
    radial_dependency_probe.itemutil_events[#radial_dependency_probe.itemutil_events + 1] = row
    while #radial_dependency_probe.itemutil_events > 1000 do
        table.remove(radial_dependency_probe.itemutil_events, 1)
    end

    local relevant = tonumber(row.arg2) == 408 or tonumber(row.arg3) == 408
        or tonumber(row.result) == 408
        or (row.arg2_row and tonumber(row.arg2_row.index) == 10)
        or (row.arg3_row and tonumber(row.arg3_row.index) == 10)
        or (row.result_row and tonumber(row.result_row.index) == 10)
    if relevant then
        info(string.format(
            "MANTLE_RADIAL_ITEMUTIL kind=%s arg2=%s arg3=%s arg4=%s result=%s original=%s forced=%s arg2_row=%s/%s arg3_row=%s/%s result_row=%s/%s",
            tostring(kind), tostring(row.arg2), tostring(row.arg3), tostring(row.arg4),
            tostring(row.result), tostring(row.original_result), tostring(row.forced),
            tostring(row.arg2_row and row.arg2_row.index), tostring(row.arg2_row and row.arg2_row.item_runtime),
            tostring(row.arg3_row and row.arg3_row.index), tostring(row.arg3_row and row.arg3_row.item_runtime),
            tostring(row.result_row and row.result_row.index), tostring(row.result_row and row.result_row.item_runtime)
        ))
    end
end

local function radial_record_active_skill_helper(closure, result)
    if not radial_dependency_probe.active then return end
    local event = {
        closure = radial_object_snapshot(closure, 96),
        result = result,
    }
    radial_dependency_probe.active_skill_helper_events[#radial_dependency_probe.active_skill_helper_events + 1] = event
    while #radial_dependency_probe.active_skill_helper_events > 120 do
        table.remove(radial_dependency_probe.active_skill_helper_events, 1)
    end

    local fields = event.closure and event.closure.fields or {}
    local parts = {}
    for name, value in pairs(fields or {}) do
        local scalar = type(value) == "table" and value.scalar or value
        parts[#parts + 1] = tostring(name) .. "=" .. tostring(scalar)
    end
    table.sort(parts)
    info("MANTLE_RADIAL_ACTIVE_SKILL_HELPER result=" .. tostring(result)
        .. " closure_type=" .. tostring(event.closure and event.closure.type)
        .. " fields=[" .. table.concat(parts, ",") .. "]")
end

local function install_active_skill_helper_probe(itemutil_td)
    if itemutil_td == nil then return false end
    local target = nil
    local methods = quiet(function() return itemutil_td:get_methods() end)
    for_each_reflection(methods, function(method)
        if target ~= nil then return end
        local name = tostring(quiet(function() return method:get_name() end) or "")
        if name == "<isEnableFixItem>g__isEnableActiveSkillItem|77_0" then
            target = method
        end
    end)
    if target == nil then
        info("MANTLE_RADIAL_ACTIVE_SKILL_HELPER_HOOK_UNAVAILABLE")
        return false
    end

    local pending = nil
    local ok = pcall(function()
        sdk.hook(target, function(args)
            if radial_dependency_probe.active then
                pending = quiet(function() return sdk.to_managed_object(args[2]) end)
            else
                pending = nil
            end
            return sdk.PreHookResult.CALL_ORIGINAL
        end, function(retval)
            if pending ~= nil then
                radial_record_active_skill_helper(pending, select(1, hook_bool_value(retval)))
            end
            pending = nil
            return retval
        end)
    end)
    info("MANTLE_RADIAL_ACTIVE_SKILL_HELPER_HOOK installed=" .. tostring(ok))
    return ok
end

local function install_itemutil_radial_probe()
    local td = sdk.find_type_definition("app.ItemUtil")
    if td == nil then
        info("MANTLE_RADIAL_ITEMUTIL_PROBE_UNAVAILABLE type=app.ItemUtil")
        return false
    end

    local installed = 0
    install_active_skill_helper_probe(td)
    local function hook_method(signature, kind, result_mode)
        local method = quiet(function() return td:get_method(signature) end)
        if method == nil then
            info("MANTLE_RADIAL_ITEMUTIL_HOOK_UNAVAILABLE method=" .. tostring(signature))
            return
        end
        local pending = nil
        local ok = pcall(function()
            sdk.hook(method, function(args)
                if radial_dependency_probe.active then
                    pending = {
                        arg2 = probe_number(args[2]),
                        arg3 = probe_number(args[3]),
                        arg4 = probe_number(args[4]),
                        arg5 = probe_number(args[5]),
                        arg2_row = radial_fixitem_row_from_arg(args[2]),
                        arg3_row = radial_fixitem_row_from_arg(args[3]),
                    }
                else
                    pending = nil
                end
                return sdk.PreHookResult.CALL_ORIGINAL
            end, function(retval)
                if pending ~= nil then
                    if result_mode == "bool" then
                        local original = select(1, hook_bool_value(retval))
                        pending.original_result = original
                        pending.result = original
                        pending.forced = false
                        local target_408 = tonumber(pending.arg2) == 408
                            or (pending.arg2_row and tonumber(pending.arg2_row.index) == 10)
                        if radial_dependency_probe.active
                            and radial_runtime_experiment.force_enablefix_408
                            and target_408
                            and (kind == "isEnableFixItem/id" or kind == "isEnableFixItem/data") then
                            pending.result = true
                            pending.forced = original ~= true
                            retval = sdk.to_ptr(1)
                        end
                    elseif result_mode == "row" then
                        local result_row = quiet(function() return sdk.to_managed_object(retval) end)
                        pending.result_row = radial_fixitem_row_snapshot(result_row)
                    else
                        pending.result = probe_number(retval)
                    end
                    radial_record_itemutil_event(kind, pending)
                end
                pending = nil
                return retval
            end)
        end)
        if ok then
            installed = installed + 1
        else
            info("MANTLE_RADIAL_ITEMUTIL_HOOK_FAILED method=" .. tostring(signature))
        end
    end

    hook_method("isOpenMenuItem(app.ItemDef.ID)", "isOpenMenuItem", "bool")
    hook_method("convertItemIdForActiveSkill(app.ItemDef.ID)", "convertItemIdForActiveSkill", "id")
    hook_method("isFixItemVisible(app.ItemDef.ID)", "isFixItemVisible", "bool")
    hook_method("getFixItemFlagIndex(app.ItemDef.ID)", "getFixItemFlagIndex", "id")
    hook_method("isEnableFixItem(app.ItemDef.ID, System.Boolean, System.Int32)", "isEnableFixItem/id", "bool")
    hook_method("isEnableFixItem(app.user_data.FixItems.cData, System.Boolean, System.Int32)", "isEnableFixItem/data", "bool")
    hook_method("getFixItemDataFromItemId(app.ItemDef.ID)", "getFixItemDataFromItemId", "row")

    info("MANTLE_RADIAL_ITEMUTIL_PROBE installed=" .. tostring(installed)
        .. " read_only=true target_item=408 target_fix_index=10")
    return installed > 0
end

local function radial_record_live_selection(kind, obj, item_id, index)
    if not radial_dependency_probe.active then return end
    local event = {
        kind = kind,
        address = probe_object_address(obj),
        type = radial_runtime_type_name(obj),
        item_id = item_id,
        index = index,
    }
    radial_dependency_probe.live_selection_events[#radial_dependency_probe.live_selection_events + 1] = event
    while #radial_dependency_probe.live_selection_events > 200 do
        table.remove(radial_dependency_probe.live_selection_events, 1)
    end
    if tonumber(item_id) == 408 then
        info("MANTLE_RADIAL_LIVE_SELECTION kind=" .. tostring(kind)
            .. " item=408 index=" .. tostring(index)
            .. " type=" .. tostring(event.type))
    end
end

local function install_live_itembox_selection_probe()
    local type_name = "app.GUI030213PartsItemBox"
    local td = sdk.find_type_definition(type_name)
    if td == nil then return false end
    local installed = 0

    local active = quiet(function() return td:get_method("setActiveItem(app.ItemDef.ID)") end)
    if active ~= nil then
        local ok = pcall(function()
            sdk.hook(active, function(args)
                local obj = quiet(function() return sdk.to_managed_object(args[2]) end)
                radial_record_live_selection("setActiveItem", obj, probe_number(args[3]), nil)
                return sdk.PreHookResult.CALL_ORIGINAL
            end, nil)
        end)
        if ok then installed = installed + 1 end
    end

    local decide = quiet(function()
        return td:get_method("callbackDecide(app.ItemDef.ID, System.Int32, via.gui.SelectItem)")
    end)
    if decide ~= nil then
        local ok = pcall(function()
            sdk.hook(decide, function(args)
                local obj = quiet(function() return sdk.to_managed_object(args[2]) end)
                radial_record_live_selection(
                    "callbackDecide", obj, probe_number(args[3]), probe_number(args[4])
                )
                return sdk.PreHookResult.CALL_ORIGINAL
            end, nil)
        end)
        if ok then installed = installed + 1 end
    end

    info("MANTLE_RADIAL_LIVE_SELECTION_PROBE type=" .. type_name
        .. " installed=" .. tostring(installed))
    return installed > 0
end

local function install_radial_parts_itembox_probe()
    local type_name = "app.GUI030208PartsItemBox"
    local td = sdk.find_type_definition(type_name)
    if td == nil then
        info("MANTLE_RADIAL_ITEMBOX_TYPE_UNAVAILABLE type=" .. type_name)
        return false
    end

    local exact_count, exact_names = install_exact_itembox_hooks(td, type_name)
    for _, name in ipairs(exact_names or {}) do
        radial_dependency_probe.parts_hook_methods[#radial_dependency_probe.parts_hook_methods + 1] =
            "exact:" .. tostring(name)
    end

    local seen_functions = {}
    local methods = quiet(function() return td:get_methods() end)
    local installed = 0
    for_each_reflection(methods, function(method)
        if installed >= 32 then return end
        local name = tostring(quiet(function() return method:get_name() end) or "")
        local lower = name:lower()
        local owner = quiet(function()
            local declaring = method:get_declaring_type()
            return declaring and declaring:get_full_name() or nil
        end)
        local function_key = tostring(quiet(function() return method:get_function() end))
        local exact_method = name == "isSelectableItem"
            or name == "setActiveItem"
            or name == "callbackDecide"
        local interesting_method = owner == type_name
            and not exact_method
            and name ~= ".ctor" and name ~= ".cctor"
            and not lower:find("^get_") and not lower:find("^set_")
            and (
                lower:find("setup", 1, true)
                or lower:find("open", 1, true)
                or lower:find("active", 1, true)
                or lower:find("list", 1, true)
                or lower:find("item", 1, true)
                or lower:find("data", 1, true)
                or lower:find("refresh", 1, true)
                or lower:find("select", 1, true)
                or lower:find("create", 1, true)
                or lower:find("init", 1, true)
                or lower:find("visible", 1, true)
                or lower:find("change", 1, true)
                or lower:find("tab", 1, true)
            )

        if interesting_method and not seen_functions[function_key] then
            seen_functions[function_key] = true
            local signature = method_signature(method) or name
            local ok = pcall(function()
                sdk.hook(method, function(args)
                    local obj = quiet(function() return sdk.to_managed_object(args[2]) end)
                    radial_record_parts_method(obj, signature)
                    return sdk.PreHookResult.CALL_ORIGINAL
                end, nil)
            end)
            if ok then
                installed = installed + 1
                radial_dependency_probe.parts_hook_methods[#radial_dependency_probe.parts_hook_methods + 1] =
                    tostring(signature)
            end
        end
    end)

    info("MANTLE_RADIAL_ITEMBOX_PROBE_INSTALLED type=" .. type_name
        .. " exact=" .. tostring(exact_count)
        .. " generic=" .. tostring(installed)
        .. " names=[" .. table.concat(radial_dependency_probe.parts_hook_methods, ",") .. "]")
    return (exact_count + installed) > 0
end

local function radial_proxy_state()
    local manager = quiet(function() return sdk.get_managed_singleton("app.SaveDataManager") end)
    local save = manager and quiet(function() return manager:getCurrentUserSaveData() end) or nil
    local item_param = save and quiet(function() return save:get_Item() end) or nil
    local story = save and (
        quiet(function() return save:get_field("_Story") end)
        or quiet(function() return save:call("get_Story()") end)
    ) or nil
    local package_bits = story and (
        quiet(function() return story:get_field("_StoryPackageFlag") end)
        or quiet(function() return story:call("get_StoryPackageFlag()") end)
    ) or nil
    local story_bits = story and (
        quiet(function() return story:get_field("_StoryFlag") end)
        or quiet(function() return story:call("get_StoryFlag()") end)
    ) or nil

    local trace_was_active = radial_dependency_probe.active
    radial_dependency_probe.active = false
    local found_408 = item_param and select(1, read_flag(item_param, "getItemFoundFlag", 408)) or nil
    local checked_408 = item_param and select(1, read_flag(item_param, "getItemCheckedFlag", 408)) or nil
    local fix_10 = item_param and select(1, read_flag(item_param, "isFixItemVisible", 10)) or nil
    local fix_408 = item_param and select(1, read_flag(item_param, "isFixItemVisible", 408)) or nil
    local package_140 = package_bits and quiet(function()
        return package_bits:call("isOn(System.Int32)", 140)
    end) or nil
    local story_140 = story_bits and quiet(function()
        return story_bits:call("isOn(System.Int32)", 140)
    end) or nil
    radial_dependency_probe.active = trace_was_active

    return {
        item_param = probe_object_address(item_param),
        found_408 = found_408,
        checked_408 = checked_408,
        fix_visible_10 = fix_10,
        fix_visible_408 = fix_408,
        package_140 = package_140,
        story_140 = story_140,
        experiment_force_checked_408 = radial_runtime_experiment.force_checked_408,
        experiment_force_selectable_408 = radial_runtime_experiment.force_selectable_408,
        experiment_force_enablefix_408 = radial_runtime_experiment.force_enablefix_408,
    }
end

local function radial_record_itembar_event(kind, gui, fields)
    if not radial_dependency_probe.active then return end
    local event = fields or {}
    event.kind = kind
    if gui ~= nil then
        event.address = probe_object_address(gui)
        event.type = radial_runtime_type_name(gui)
        event.selected_item = probe_number(quiet(function() return gui:call("get_SelectedItemId()") end))
        event.item_slider_mode = scalar_probe_value(
            quiet(function() return gui:call("get_getIsItemSliderMode()") end)
        )
        event.all_slider_mode = scalar_probe_value(
            quiet(function() return gui:call("get_IsAllSliderMode()") end)
        )
    end
    radial_dependency_probe.itembar_events[#radial_dependency_probe.itembar_events + 1] = event
    while #radial_dependency_probe.itembar_events > 600 do
        table.remove(radial_dependency_probe.itembar_events, 1)
    end

    local id = tonumber(event.item_id) or tonumber(event.selected_item)
    if id == 408 or (id ~= nil and id >= 625 and id <= 628)
        or kind ~= "GUIManager.addActiveItem" then
        info(string.format(
            "MANTLE_ITEMBAR kind=%s type=%s selected=%s item=%s index=%s button=%s item_slider=%s all_slider=%s",
            tostring(kind), tostring(event.type), tostring(event.selected_item),
            tostring(event.item_id), tostring(event.index), tostring(event.button),
            tostring(event.item_slider_mode), tostring(event.all_slider_mode)
        ))
    end
end

local function install_itembar_probe()
    local installed = 0
    local root_td = sdk.find_type_definition("app.GUI020006")
    if root_td ~= nil then
        local function hook_root(signature, kind, arg_reader)
            local method = quiet(function() return root_td:get_method(signature) end)
            if method == nil then
                info("MANTLE_ITEMBAR_HOOK_UNAVAILABLE method=app.GUI020006." .. tostring(signature))
                return
            end
            local pending = nil
            local ok = pcall(function()
                sdk.hook(method, function(args)
                    local gui = quiet(function() return sdk.to_managed_object(args[2]) end)
                    pending = {
                        gui = gui,
                        fields = arg_reader and arg_reader(args) or {},
                    }
                    radial_record_itembar_event(kind .. "/PRE", gui, pending.fields)
                    return sdk.PreHookResult.CALL_ORIGINAL
                end, function(retval)
                    if pending ~= nil then
                        radial_record_itembar_event(kind .. "/POST", pending.gui, pending.fields)
                    end
                    pending = nil
                    return retval
                end)
            end)
            if ok then
                installed = installed + 1
                radial_dependency_probe.itembar_hook_methods[#radial_dependency_probe.itembar_hook_methods + 1] =
                    "app.GUI020006." .. signature
            end
        end

        hook_root("controlSliderOpen()", "GUI020006.controlSliderOpen")
        hook_root("initAllList()", "GUI020006.initAllList")
        hook_root("callbackPouchChange(app.ItemDef.ID)", "GUI020006.callbackPouchChange", function(args)
            return { item_id = probe_number(args[3]) }
        end)

        -- requestOpenItemSlider is the vanilla entry point named by public
        -- Wilds HUD tooling, but its signature has changed across builds.
        local methods = quiet(function() return root_td:get_methods() end)
        local seen = {}
        for_each_reflection(methods, function(method)
            local name = tostring(quiet(function() return method:get_name() end) or "")
            if name ~= "requestOpenItemSlider" then return end
            local key = tostring(quiet(function() return method:get_function() end))
            if seen[key] then return end
            seen[key] = true
            local signature = tostring(quiet(function() return method:get_signature() end) or name)
            local pending = nil
            local ok = pcall(function()
                sdk.hook(method, function(args)
                    pending = quiet(function() return sdk.to_managed_object(args[2]) end)
                    radial_record_itembar_event(
                        "GUI020006.requestOpenItemSlider/PRE", pending,
                        { arg3 = probe_number(args[3]), arg4 = probe_number(args[4]) }
                    )
                    return sdk.PreHookResult.CALL_ORIGINAL
                end, function(retval)
                    radial_record_itembar_event("GUI020006.requestOpenItemSlider/POST", pending)
                    pending = nil
                    return retval
                end)
            end)
            if ok then
                installed = installed + 1
                radial_dependency_probe.itembar_hook_methods[#radial_dependency_probe.itembar_hook_methods + 1] =
                    "app.GUI020006." .. signature
            end
        end)
    else
        info("MANTLE_ITEMBAR_TYPE_UNAVAILABLE type=app.GUI020006")
    end

    local manager_td = sdk.find_type_definition("app.GUIManager")
    local add_active = manager_td and quiet(function()
        return manager_td:get_method("addActiveItem(app.ItemDef.ID, System.Boolean)")
    end) or nil
    if add_active ~= nil then
        local ok = pcall(function()
            sdk.hook(add_active, function(args)
                radial_record_itembar_event("GUIManager.addActiveItem", nil, {
                    item_id = probe_number(args[3]),
                    requested = scalar_probe_value(args[4]),
                })
                return sdk.PreHookResult.CALL_ORIGINAL
            end, nil)
        end)
        if ok then
            installed = installed + 1
            radial_dependency_probe.itembar_hook_methods[#radial_dependency_probe.itembar_hook_methods + 1] =
                "app.GUIManager.addActiveItem(app.ItemDef.ID, System.Boolean)"
        end
    else
        info("MANTLE_ITEMBAR_HOOK_UNAVAILABLE method=GUIManager.addActiveItem")
    end

    local slider_td = sdk.find_type_definition("app.GUI020006PartsSlider")
    if slider_td ~= nil then
        local methods = quiet(function() return slider_td:get_methods() end)
        local seen = {}
        for_each_reflection(methods, function(method)
            local name = tostring(quiet(function() return method:get_name() end) or "")
            if name ~= "callbackOther" then return end
            local key = tostring(quiet(function() return method:get_function() end))
            if seen[key] then return end
            seen[key] = true
            local ok = pcall(function()
                sdk.hook(method, function(args)
                    radial_record_itembar_event("GUI020006PartsSlider.callbackOther", nil, {
                        button = probe_number(args[3]),
                        index = probe_number(args[6]),
                        select_item = radial_object_snapshot(
                            quiet(function() return sdk.to_managed_object(args[5]) end), 32
                        ),
                    })
                    return sdk.PreHookResult.CALL_ORIGINAL
                end, nil)
            end)
            if ok then
                installed = installed + 1
                radial_dependency_probe.itembar_hook_methods[#radial_dependency_probe.itembar_hook_methods + 1] =
                    "app.GUI020006PartsSlider.callbackOther"
            end
        end)
    end

    local all_td = sdk.find_type_definition("app.GUI020006PartsAllSlider")
    local update_disp = all_td and quiet(function()
        return all_td:get_method(
            "updateDispItems(System.Int32, via.gui.SelectItem, System.Int32)"
        )
    end) or nil
    if update_disp ~= nil then
        local ok = pcall(function()
            sdk.hook(update_disp, function(args)
                radial_record_itembar_event("GUI020006PartsAllSlider.updateDispItems", nil, {
                    arg3 = probe_number(args[3]),
                    arg5 = probe_number(args[5]),
                })
                return sdk.PreHookResult.CALL_ORIGINAL
            end, nil)
        end)
        if ok then
            installed = installed + 1
            radial_dependency_probe.itembar_hook_methods[#radial_dependency_probe.itembar_hook_methods + 1] =
                "app.GUI020006PartsAllSlider.updateDispItems"
        end
    end

    info("MANTLE_ITEMBAR_PROBE installed=" .. tostring(installed)
        .. " hud=SLIDER_ITEM gui=GUI020006 shared_trace=true")
    return installed > 0
end

local function install_radial_customizer_probe()
    local element_td = sdk.find_type_definition("app.cCustomShortcutElement")
    if element_td ~= nil then
        local update_method = quiet(function() return element_td:get_method("update()") end)
            or quiet(function() return element_td:get_method("update") end)
        if update_method ~= nil then
            sdk.hook(update_method, function(args)
                local element = quiet(function() return sdk.to_managed_object(args[2]) end)
                radial_record_shortcut_element(element, "update", nil)
                return sdk.PreHookResult.CALL_ORIGINAL
            end, nil)
            info("MANTLE_RADIAL_CUSTOMIZER_HOOK type=app.cCustomShortcutElement method=update")
        else
            info("MANTLE_RADIAL_CUSTOMIZER_HOOK_UNAVAILABLE type=app.cCustomShortcutElement method=update")
        end

        local enable_method = quiet(function() return element_td:get_method("isEnable()") end)
            or quiet(function() return element_td:get_method("isEnable") end)
        if enable_method ~= nil then
            local pending = nil
            sdk.hook(enable_method, function(args)
                pending = quiet(function() return sdk.to_managed_object(args[2]) end)
                return sdk.PreHookResult.CALL_ORIGINAL
            end, function(retval)
                local enabled = select(1, hook_bool_value(retval))
                radial_record_shortcut_element(pending, "isEnable", enabled)
                pending = nil
                return retval
            end)
            info("MANTLE_RADIAL_CUSTOMIZER_HOOK type=app.cCustomShortcutElement method=isEnable")
        else
            info("MANTLE_RADIAL_CUSTOMIZER_HOOK_UNAVAILABLE type=app.cCustomShortcutElement method=isEnable")
        end
    else
        info("MANTLE_RADIAL_CUSTOMIZER_TYPE_UNAVAILABLE type=app.cCustomShortcutElement")
    end

    local root_methods = {
        "onOpen()",
        "activeMenuWindow()",
        "activeShortcutWindow()",
        "guiVisibleUpdate()",
    }
    local root_seen = {}
    for _, root_type in ipairs({"app.GUI030208", "app.GUI030213"}) do
        local gui_td = sdk.find_type_definition(root_type)
        for _, signature in ipairs(root_methods) do
            local method = gui_td and (
                quiet(function() return gui_td:get_method(signature) end)
                or quiet(function() return gui_td:get_method(signature:gsub("%(%)$", "")) end)
            ) or nil
            local function_key = method and tostring(quiet(function() return method:get_function() end)) or nil
            if method ~= nil and function_key ~= nil and not root_seen[function_key] then
                root_seen[function_key] = true
                local pending = nil
                sdk.hook(method, function(args)
                    pending = quiet(function() return sdk.to_managed_object(args[2]) end)
                    radial_record_gui030208(pending)
                    radial_record_parts_state(pending, root_type .. "." .. signature .. "/PRE")
                    return sdk.PreHookResult.CALL_ORIGINAL
                end, function(retval)
                    radial_record_parts_state(pending, root_type .. "." .. signature .. "/POST")
                    pending = nil
                    return retval
                end)
                info("MANTLE_RADIAL_CUSTOMIZER_HOOK type=" .. root_type .. " method=" .. signature)
            elseif method == nil then
                info("MANTLE_RADIAL_CUSTOMIZER_HOOK_UNAVAILABLE type=" .. root_type .. " method=" .. signature)
            end
        end
    end

    install_radial_parts_itembox_probe()
    install_live_itembox_menu_data_probe()
    install_fixitem10_probe()
    install_live_itembox_selection_probe()
    install_itemutil_radial_probe()
    install_itembar_probe()
end

local function radial_state_snapshot(reason)
    local manager = quiet(function() return sdk.get_managed_singleton("app.SaveDataManager") end)
    local save = manager and quiet(function() return manager:getCurrentUserSaveData() end) or nil
    local item_param = save and quiet(function() return save:get_Item() end) or nil
    local story = story_profile_snapshot()

    local found = {}
    for _, id in ipairs((function()
        local ids = {161, 408}
        for value = 580, 640 do ids[#ids + 1] = value end
        return ids
    end)()) do
        local value = item_param and select(1, read_flag(item_param, "getItemFoundFlag", id)) or nil
        if value == true then found[#found + 1] = id end
    end

    local snapshot = {
        reason = reason,
        save = probe_object_address(save),
        item_param = probe_object_address(item_param),
        character_slot = character_slot_snapshot(),
        progress = story and story.progress or {},
        story_bits = story and story.enabled_story_580_630 or {},
        package_bits = story and story.enabled_package_580_630 or {},
        item_found = found,
        fixed_visibility_1_12 = radial_fixed_visibility_snapshot(item_param),
        shortcut_palette = radial_shortcut_palette_snapshot(item_param),
        proxy_408 = radial_proxy_state(),
        equip_askill = current_askill_equip_index(save),
        live_controller = latest_live,
    }
    radial_dependency_probe.snapshots = radial_dependency_probe.snapshots or {}
    radial_dependency_probe.snapshots[#radial_dependency_probe.snapshots + 1] = snapshot
    while #radial_dependency_probe.snapshots > 12 do
        table.remove(radial_dependency_probe.snapshots, 1)
    end

    info("MANTLE_RADIAL_STATE reason=" .. tostring(reason)
        .. " save=" .. tostring(snapshot.save)
        .. " item_param=" .. tostring(snapshot.item_param)
        .. " progress=" .. tostring(snapshot.progress and snapshot.progress.ProgressId)
        .. " stage=" .. tostring(snapshot.progress and snapshot.progress.StoryStartStageID)
        .. " story580_630=[" .. join_numbers(snapshot.story_bits) .. "]"
        .. " package580_630=[" .. join_numbers(snapshot.package_bits) .. "]"
        .. " item_found=[" .. join_numbers(snapshot.item_found) .. "]"
        .. " fixed_visibility=" .. radial_fixed_visibility_text(snapshot.fixed_visibility_1_12)
        .. " proxy408={found=" .. tostring(snapshot.proxy_408 and snapshot.proxy_408.found_408)
        .. ",checked=" .. tostring(snapshot.proxy_408 and snapshot.proxy_408.checked_408)
        .. ",fix10=" .. tostring(snapshot.proxy_408 and snapshot.proxy_408.fix_visible_10)
        .. ",package140=" .. tostring(snapshot.proxy_408 and snapshot.proxy_408.package_140)
        .. ",story140=" .. tostring(snapshot.proxy_408 and snapshot.proxy_408.story_140)
        .. ",force_checked=" .. tostring(snapshot.proxy_408 and snapshot.proxy_408.experiment_force_checked_408)
        .. ",force_selectable=" .. tostring(snapshot.proxy_408 and snapshot.proxy_408.experiment_force_selectable_408)
        .. ",force_enablefix=" .. tostring(snapshot.proxy_408 and snapshot.proxy_408.experiment_force_enablefix_408) .. "}"
        .. " shortcut_palette=" .. radial_shortcut_palette_text(snapshot.shortcut_palette)
        .. " equip_askill=" .. tostring(snapshot.equip_askill)
        .. " live=" .. tostring(signature(snapshot.live_controller))
        .. " " .. character_slot_text(snapshot.character_slot))
    return snapshot
end

local function begin_radial_dependency_trace()
    radial_dependency_probe.cycle = radial_dependency_probe.cycle + 1
    radial_dependency_probe.events = {}
    radial_dependency_probe.query_map = {}
    radial_dependency_probe.query_order = {}
    radial_dependency_probe.shortcut_element_map = {}
    radial_dependency_probe.shortcut_element_order = {}
    radial_dependency_probe.gui030208_map = {}
    radial_dependency_probe.gui030208_order = {}
    radial_dependency_probe.parts_state_map = {}
    radial_dependency_probe.parts_state_order = {}
    radial_dependency_probe.parts_method_events = {}
    radial_dependency_probe.itembox_events = {}
    radial_dependency_probe.itembox_grid_event_index = 0
    radial_dependency_probe.menu_data_events = {}
    radial_dependency_probe.fixitem_events = {}
    radial_dependency_probe.itemutil_events = {}
    radial_dependency_probe.live_selection_events = {}
    radial_dependency_probe.active_skill_helper_events = {}
    radial_dependency_probe.itembar_events = {}
    local manager = quiet(function() return sdk.get_managed_singleton("app.SaveDataManager") end)
    local save = manager and quiet(function() return manager:getCurrentUserSaveData() end) or nil
    local item_param = save and quiet(function() return save:get_Item() end) or nil
    radial_dependency_probe.item_param_address = probe_object_address(item_param)
    radial_dependency_probe.character_slot = character_slot_snapshot()
    radial_dependency_probe.active = true
    radial_state_snapshot("trace_begin_" .. tostring(radial_dependency_probe.cycle))
    info("MANTLE_RADIAL_TRACE_BEGIN cycle=" .. tostring(radial_dependency_probe.cycle)
        .. " read_only=true ids=161+408+580..640 fixed_visibility=1..12 shortcut_palette=true item_param="
        .. tostring(radial_dependency_probe.item_param_address)
        .. " " .. character_slot_text(radial_dependency_probe.character_slot))
end

local function end_radial_dependency_trace(reason)
    if not radial_dependency_probe.active then return end
    local end_state = radial_state_snapshot("trace_end_" .. tostring(radial_dependency_probe.cycle))
    local rows = radial_query_rows()
    local true_ids = radial_true_item_ids(rows)
    local capture = {
        cycle = radial_dependency_probe.cycle,
        reason = reason,
        item_param = radial_dependency_probe.item_param_address,
        character_slot = radial_dependency_probe.character_slot,
        queries = rows,
        true_item_found_ids = true_ids,
        shortcut_elements = radial_shortcut_element_rows(),
        gui030208 = radial_gui030208_rows(),
        parts_states = radial_parts_state_rows(),
        parts_method_events = radial_dependency_probe.parts_method_events,
        parts_hook_methods = radial_dependency_probe.parts_hook_methods,
        itembox_events = radial_dependency_probe.itembox_events,
        menu_data_events = radial_dependency_probe.menu_data_events,
        fixitem_events = radial_dependency_probe.fixitem_events,
        itemutil_events = radial_dependency_probe.itemutil_events,
        live_selection_events = radial_dependency_probe.live_selection_events,
        active_skill_helper_events = radial_dependency_probe.active_skill_helper_events,
        itembar_events = radial_dependency_probe.itembar_events,
        itembar_hook_methods = radial_dependency_probe.itembar_hook_methods,
        runtime_experiment = {
            force_checked_408 = radial_runtime_experiment.force_checked_408,
            force_selectable_408 = radial_runtime_experiment.force_selectable_408,
            force_enablefix_408 = radial_runtime_experiment.force_enablefix_408,
        },
        enums = {
            GUI030208_TabType = enum_snapshot("app.GUI030208.TabType"),
            ShortcutDef_ITEM_TYPE = enum_snapshot("app.ShortcutDef.ITEM_TYPE"),
            GUIHudDef_TYPE = enum_snapshot("app.GUIHudDef.TYPE"),
        },
        schemas = {
            GUI020006 = schema_for("app.GUI020006"),
            GUI020006PartsSlider = schema_for("app.GUI020006PartsSlider"),
            GUI020006PartsAllSlider = schema_for("app.GUI020006PartsAllSlider"),
            GUIManager = schema_for("app.GUIManager"),
            cGUIItemPouch = schema_for("app.cGUIItemPouch"),
            GUI030208 = schema_for("app.GUI030208"),
            GUI030213 = schema_for("app.GUI030213"),
            GUI030208PartsItemBox = schema_for("app.GUI030208PartsItemBox"),
            GUI030213PartsItemBox = schema_for("app.GUI030213PartsItemBox"),
            GUI030208PartsTab = schema_for("app.GUI030208PartsTab"),
            GUI030213PartsTab = schema_for("app.GUI030213PartsTab"),
            GUI030208PartsShortcut = schema_for("app.GUI030208PartsShortcut"),
            GUI030213PartsShortcut = schema_for("app.GUI030213PartsShortcut"),
            cShortcutItemParam = schema_for("app.savedata.cShortcutItemParam"),
            cItemParam = schema_for("app.savedata.cItemParam"),
            FixItems = schema_for("app.user_data.FixItems"),
            FixItems_cData = schema_for("app.user_data.FixItems.cData"),
            ItemUtil = schema_for("app.ItemUtil"),
            ItemUtil_EnableFixClosure = schema_for("app.ItemUtil.<>c__DisplayClass77_0"),
            StoryPackageFlag = schema_for("app.StoryPackageFlag"),
            StoryFlag = schema_for("app.StoryFlag"),
            cCustomShortcutElement = schema_for("app.cCustomShortcutElement"),
        },
        end_state = end_state,
    }
    radial_dependency_probe.history[#radial_dependency_probe.history + 1] = capture
    while #radial_dependency_probe.history > 8 do table.remove(radial_dependency_probe.history, 1) end

    local ok, dump_error = pcall(function()
        return json.dump_file(RADIAL_OUTPUT, {
            read_only = true,
            captures = radial_dependency_probe.history,
            snapshots = radial_dependency_probe.snapshots,
        }, 4)
    end)
    if not ok then
        info("MANTLE_RADIAL_TRACE_SAVE_FAILED error=" .. tostring(dump_error))
    end

    info("MANTLE_RADIAL_ITEM_FOUND_SUMMARY cycle=" .. tostring(radial_dependency_probe.cycle)
        .. " unique_queries=" .. tostring(#rows)
        .. " true_ids=[" .. join_numbers(true_ids) .. "]")
    info("MANTLE_RADIAL_TRACE_END cycle=" .. tostring(radial_dependency_probe.cycle)
        .. " reason=" .. tostring(reason)
        .. " events=" .. tostring(#radial_dependency_probe.events)
        .. " shortcut_states=" .. tostring(#(capture.shortcut_elements or {}))
        .. " gui030208=" .. tostring(#(capture.gui030208 or {}))
        .. " file=" .. RADIAL_OUTPUT)
    radial_dependency_probe.active = false
end

local function refresh_selector_story_bitsets()
    selector_dependency_probe.story_bits_address = nil
    selector_dependency_probe.package_bits_address = nil

    local manager = quiet(function() return sdk.get_managed_singleton("app.SaveDataManager") end)
    local user_save = manager and quiet(function() return manager:getCurrentUserSaveData() end) or nil
    local story = user_save and (
        quiet(function() return user_save:get_field("_Story") end)
        or quiet(function() return user_save:call("get_Story()") end)
    ) or nil
    if story == nil then return end

    local story_bits = quiet(function() return story:call("get_StoryFlag()") end)
        or quiet(function() return story:get_field("_StoryFlag") end)
    local package_bits = quiet(function() return story:call("get_StoryPackageFlag()") end)
        or quiet(function() return story:get_field("_StoryPackageFlag") end)

    selector_dependency_probe.story_bits_address = dependency_object_address(story_bits)
    selector_dependency_probe.package_bits_address = dependency_object_address(package_bits)
end

local function begin_selector_dependency_trace()
    selector_dependency_probe.cycle = selector_dependency_probe.cycle + 1
    selector_dependency_probe.active = true
    refresh_selector_story_bitsets()
    info(string.format(
        "MANTLE_SELECTOR_TRACE_BEGIN cycle=%d story_bits=%s package_bits=%s",
        selector_dependency_probe.cycle,
        tostring(selector_dependency_probe.story_bits_address),
        tostring(selector_dependency_probe.package_bits_address)
    ))
end

local function end_selector_dependency_trace(reason)
    if not selector_dependency_probe.active then return end
    info("MANTLE_SELECTOR_TRACE_END cycle=" .. tostring(selector_dependency_probe.cycle)
        .. " reason=" .. tostring(reason))
    selector_dependency_probe.active = false
end

local function hook_selector_bool_getter(type_name, signature, kind)
    local td = sdk.find_type_definition(type_name)
    local method = td and quiet(function() return td:get_method(signature) end) or nil
    if method == nil then
        info("MANTLE_SELECTOR_DEP_HOOK_UNAVAILABLE type=" .. tostring(type_name)
            .. " method=" .. tostring(signature))
        return false
    end

    local pending = nil
    sdk.hook(method, function(args)
        local obj = quiet(function() return sdk.to_managed_object(args[2]) end)
        pending = {
            id = probe_number(args[3]),
            object_address = probe_object_address(obj),
        }
        return sdk.PreHookResult.CALL_ORIGINAL
    end, function(retval)
        if pending ~= nil and pending.id ~= nil then
            local result, raw_int = hook_bool_value(retval)
            local original_result = result
            local forced = false
            if radial_dependency_probe.active
                and radial_runtime_experiment.force_checked_408
                and kind == "item_checked"
                and tonumber(pending.id) == 408
                and pending.object_address == radial_dependency_probe.item_param_address then
                result = true
                raw_int = 1
                forced = original_result ~= true
                retval = sdk.to_ptr(1)
            end

            if radial_dependency_probe.active then
                radial_record_query(kind, pending.id, result, raw_int, pending.object_address)
                if tonumber(pending.id) == 408 or tonumber(pending.id) == 10 then
                    append_radial_dependency("proxy_predicate", {
                        predicate = kind,
                        id = pending.id,
                        original = original_result,
                        effective = result,
                        forced = forced,
                        object = pending.object_address,
                    })
                end
            end

            local mantle_range = pending.id == 161 or pending.id == 408
                or pending.id == 10 or (pending.id >= 580 and pending.id <= 640)
            if mantle_range then
                local fields = {
                    id = pending.id,
                    result = result,
                    raw_int = raw_int,
                    object = pending.object_address,
                }
                if radial_dependency_probe.active then
                    fields.current_item_param =
                        pending.object_address == radial_dependency_probe.item_param_address
                end
                if selector_dependency_probe.active then
                    append_selector_dependency(kind, fields)
                end
                if radial_dependency_probe.active then
                    append_radial_dependency(kind, fields)
                end
            end
        end
        pending = nil
        return retval
    end)

    selector_dependency_probe.installed[kind] = true
    return true
end

local function install_selector_dependency_probe()
    hook_selector_bool_getter(
        "app.savedata.cItemParam",
        "getItemFoundFlag(app.ItemDef.ID)",
        "item_found"
    )
    hook_selector_bool_getter(
        "app.savedata.cItemParam",
        "getItemCheckedFlag(app.ItemDef.ID)",
        "item_checked"
    )
    hook_selector_bool_getter(
        "app.savedata.cItemParam",
        "hasPouchItem(app.ItemDef.ID)",
        "has_pouch_item"
    )
    hook_selector_bool_getter(
        "app.savedata.cItemParam",
        "hasBoxItem(app.ItemDef.ID)",
        "has_box_item"
    )
    hook_selector_bool_getter(
        "app.savedata.cItemParam",
        "isFixItemVisible(System.Int32)",
        "fix_item_visible"
    )

    local bitset_td = sdk.find_type_definition("ace.Bitset")
    local bitset_method = bitset_td and quiet(function()
        return bitset_td:get_method("isOn(System.Int32)")
    end) or nil
    -- Production MantleGuard owns ace.Bitset.isOn from 0.0.87 onward so the
    -- dev scout must not install a second hook on the same native method.
    -- Profile snapshots still observe the effective package view through that
    -- production hook.
    if false and bitset_method ~= nil then
        local pending = nil
        sdk.hook(bitset_method, function(args)
            pending = nil
            if selector_dependency_probe.active then
                local obj = quiet(function() return sdk.to_managed_object(args[2]) end)
                local index = probe_number(args[3])
                local address = dependency_object_address(obj)
                local source = nil
                if address ~= nil and address == selector_dependency_probe.story_bits_address then
                    source = "story"
                elseif address ~= nil and address == selector_dependency_probe.package_bits_address then
                    source = "package"
                end
                if source ~= nil and index ~= nil and index >= 560 and index <= 660 then
                    pending = { source = source, index = index }
                end
            end
            return sdk.PreHookResult.CALL_ORIGINAL
        end, function(retval)
            if pending ~= nil and selector_dependency_probe.active then
                local result = quiet(function() return tonumber(sdk.to_int64(retval)) ~= 0 end)
                append_selector_dependency("bitset_isOn", {
                    source = pending.source,
                    index = pending.index,
                    result = result,
                })
            end
            pending = nil
            return retval
        end)
        selector_dependency_probe.installed.bitset_isOn = true
    else
        selector_dependency_probe.installed.bitset_isOn = false
        info("MANTLE_SELECTOR_DEP_BITSET_SKIPPED owner=production_MantleGuard")
    end

    local box_td = sdk.find_type_definition("app.EquipBoxInfo")
    local count_method = box_td and quiet(function()
        return box_td:get_method("getCurrentEquipCount(app.EquipDef.EQUIP_INDEX, app.WeaponDef.TYPE)")
    end) or nil
    if count_method ~= nil then
        local pending = nil
        sdk.hook(count_method, function(args)
            pending = selector_dependency_probe.active and {
                equip_index = probe_number(args[3]),
                weapon_type = probe_number(args[4]),
            } or nil
            return sdk.PreHookResult.CALL_ORIGINAL
        end, function(retval)
            if pending ~= nil and selector_dependency_probe.active then
                append_selector_dependency("equip_count", {
                    equip_index = pending.equip_index,
                    weapon_type = pending.weapon_type,
                    result = probe_number(retval),
                })
            end
            pending = nil
            return retval
        end)
        selector_dependency_probe.installed.equip_count = true
    else
        info("MANTLE_SELECTOR_DEP_HOOK_UNAVAILABLE type=app.EquipBoxInfo method=getCurrentEquipCount")
    end

    local gui_td = sdk.find_type_definition("app.GUI080001")
    local story_main = gui_td and quiet(function() return gui_td:get_method("isStoryMain()") end) or nil
    if story_main ~= nil then
        sdk.hook(story_main, function(_args)
            return sdk.PreHookResult.CALL_ORIGINAL
        end, function(retval)
            if selector_dependency_probe.active then
                local result = quiet(function() return tonumber(sdk.to_int64(retval)) ~= 0 end)
                append_selector_dependency("is_story_main", { result = result })
            end
            return retval
        end)
        selector_dependency_probe.installed.is_story_main = true
    end

    info("MANTLE_SELECTOR_DEP_PROBE_INSTALLED read_only=true item_flags=true story_bits=production_hook equip_count=true")
end

local function selector_ui_state(selector)
    if selector == nil then return { available = false } end
    local open_values = quiet(function() return selector:get_field("_IsOpenEquip") end)
    local target_list = quiet(function() return selector:get_field("EquipTypeSelectTargetList") end)
    local display_list = quiet(function() return selector:get_field("_CurrentDispEquipIndex") end)
        or quiet(function() return selector:call("getCurrentDispEquipList()") end)
    local contains = {}
    for index = 0, 9 do
        contains[tostring(index)] = quiet(function()
            return selector:call("isContainsEquipIndex(app.EquipDef.EQUIP_INDEX)", index)
        end)
    end
    return {
        available = true,
        address = dependency_object_address(selector),
        current = probe_number(quiet(function() return selector:call("getCurrentEquipIndex()") end)),
        force_open = quiet(function() return selector:call("getIsForceOpenEquip()") end),
        is_open = bool_array_snapshot(open_values),
        target_list = scalar_collection_snapshot(target_list, 16),
        display_list = scalar_collection_snapshot(display_list, 16),
        contains = contains,
    }
end

local function selector_ui_state_text(state)
    if state == nil or state.available ~= true then return "selector unavailable" end
    local contains = {}
    for index = 0, 9 do
        if state.contains and state.contains[tostring(index)] == true then
            contains[#contains + 1] = tostring(index)
        end
    end
    return string.format(
        "current=%s open=[%s] target=%s display=%s contains=[%s]",
        tostring(state.current),
        bool_array_text(state.is_open),
        compact_collection(state.target_list),
        compact_collection(state.display_list),
        table.concat(contains, ",")
    )
end

local function selector_progress_snapshot()
    local manager = quiet(function() return sdk.get_managed_singleton("app.SaveDataManager") end)
    local save = manager and quiet(function() return manager:getCurrentUserSaveData() end) or nil
    local story = save and quiet(function() return save:get_field("_Story") end) or nil
    if story == nil then return {} end
    local out = {}
    for _, name in ipairs({
        "ProgressId", "GuideMissionId", "StoryStartStageID",
        "MemberListProgressId", "PartySyncProgressId", "ActivityID",
    }) do
        out[name] = scalar_probe_value(quiet(function() return story:get_field(name) end))
    end
    return out
end

local function selector_widget_counts(selector)
    local out = {}
    if selector == nil then return out end
    for _, name in ipairs({
        "_EquipSelectItemList", "_EquipNameTextList", "_EquipIconPanelList",
        "_EquipIconAddPanelList", "_EquipColorAIconList", "_EquipColorBIconList",
        "_ScrollGrid", "_GridIndex", "_GridPath",
    }) do
        local value = quiet(function() return selector:get_field(name) end)
        out[name] = collection_count_any(value)
    end
    return out
end

local function selector_widget_counts_text(counts)
    local parts = {}
    for _, name in ipairs({
        "_EquipSelectItemList", "_EquipNameTextList", "_EquipIconPanelList",
        "_EquipIconAddPanelList", "_EquipColorAIconList", "_EquipColorBIconList",
        "_ScrollGrid", "_GridIndex", "_GridPath",
    }) do
        parts[#parts + 1] = name .. "=" .. tostring(counts and counts[name])
    end
    return table.concat(parts, ",")
end

local function equip_index_save_instances()
    local out = {}
    local manager = quiet(function() return sdk.get_managed_singleton("app.SaveDataManager") end)
    local root = manager and quiet(function() return manager:getCurrentUserSaveData() end) or nil
    if root == nil then return out end

    local visited = {}
    local function walk(obj, path, depth)
        if obj == nil or depth > 5 or #out >= 16 then return end
        local address = dependency_object_address(obj)
        if address ~= nil and visited[address] then return end
        if address ~= nil then visited[address] = true end

        local td = quiet(function() return obj:get_type_definition() end)
        local type_name = td and quiet(function() return td:get_full_name() end) or nil
        if type_name == "app.savedata.cEquipIndex" then
            local index = quiet(function() return obj:get_field("Index") end)
            out[#out + 1] = {
                path = path,
                address = address,
                init_version = probe_number(quiet(function() return obj:get_field("InitVersion") end)),
                index = scalar_collection_snapshot(index, 32),
            }
            return
        end
        if type_name == nil or type_name:find("app.savedata.", 1, true) ~= 1 then return end

        local fields = quiet(function() return td:get_fields() end)
        for_each_reflection(fields, function(field)
            local name = quiet(function() return field:get_name() end)
            local field_type = quiet(function()
                local ft = field:get_type()
                return ft and ft:get_full_name() or nil
            end)
            if name ~= nil and field_type ~= nil then
                local direct = field_type == "app.savedata.cEquipIndex"
                local nested = depth < 5
                    and field_type:find("app.savedata.", 1, true) == 1
                    and field_type:find("[]", 1, true) == nil
                    and field_type:find("System.Collections", 1, true) == nil
                if direct or nested then
                    local child = quiet(function() return obj:get_field(name) end)
                    if child ~= nil and type(child) ~= "number" and type(child) ~= "boolean" and type(child) ~= "string" then
                        walk(child, path .. "." .. tostring(name), depth + 1)
                    end
                end
            end
        end)
    end

    walk(root, "UserSave", 0)
    return out
end

local function log_equip_index_save_instances(reason)
    local instances = equip_index_save_instances()
    if #instances == 0 then
        info("MANTLE_EQUIP_INDEX_SAVE reason=" .. tostring(reason) .. " found=0")
        return
    end
    for _, row in ipairs(instances) do
        info(string.format(
            "MANTLE_EQUIP_INDEX_SAVE reason=%s path=%s address=%s init_version=%s index=%s",
            tostring(reason), tostring(row.path), tostring(row.address),
            tostring(row.init_version), compact_collection(row.index)
        ))
    end
end
local function selector_raw_lists(selector)
    if selector == nil then return { available = false } end
    local target = quiet(function() return selector:get_field("EquipTypeSelectTargetList") end)
    local display = quiet(function() return selector:get_field("_CurrentDispEquipIndex") end)
        or quiet(function() return selector:call("getCurrentDispEquipList()") end)
    selector_dependency_probe.display_list_address = dependency_object_address(display)
    return {
        available = true,
        selector_address = dependency_object_address(selector),
        display_address = dependency_object_address(display),
        target = scalar_collection_snapshot(target, 16),
        display = scalar_collection_snapshot(display, 16),
        widget_counts = selector_widget_counts(selector),
    }
end

local function selector_raw_lists_text(state)
    if state == nil or state.available ~= true then return "unavailable" end
    return "selector=" .. tostring(state.selector_address)
        .. " display_obj=" .. tostring(state.display_address)
        .. " target=" .. compact_collection(state.target)
        .. " display=" .. compact_collection(state.display)
        .. " widgets={" .. selector_widget_counts_text(state.widget_counts) .. "}"
end

local function install_selector_base_route_probe()
    local td = sdk.find_type_definition("app.EquipTypeSelectPartsBase")
    if td == nil then info("MANTLE_SELECTOR_BASE_UNAVAILABLE") return false end
    local installed = false
    for _, signature in ipairs({
        "onOpen()",
        "updateEquipInfo(app.cHunterCreateInfo)",
        "updateEquipInfo(app.EquipDef.EQUIP_INDEX, app.savedata.cEquipWork)",
        "setSelectedEquipType(app.EquipDef.EQUIP_INDEX)",
        "setSelectEquipValue(app.EquipDef.EQUIP_INDEX)",
        "getCurrentDispEquipList()",
        "getEquipIndex(System.Int32)",
        "isContainsEquipIndex(app.EquipDef.EQUIP_INDEX)",
    }) do
        local method = quiet(function() return td:get_method(signature) end)
        if method ~= nil then
            local pending = nil
            sdk.hook(method, function(args)
                local selector = quiet(function() return sdk.to_managed_object(args[2]) end)
                pending = selector
                if selector ~= nil then equip_menu_probe.last_selector = selector end
                local type_name = selector and quiet(function()
                    local std = selector:get_type_definition()
                    return std and std:get_full_name() or nil
                end) or nil
                if type_name == "app.GUI080001EquipTypeSelect" then
                    local state = selector_raw_lists(selector)
                    local progress = selector_progress_snapshot()
                    if signature == "onOpen()" then
                        log_equip_index_save_instances("base_onOpen_PRE")
                    end
                    info(string.format(
                        "MANTLE_SELECTOR_BASE phase=PRE method=%s %s progress=%s guide=%s stage=%s member=%s party=%s",
                        tostring(signature), selector_raw_lists_text(state),
                        tostring(progress.ProgressId), tostring(progress.GuideMissionId),
                        tostring(progress.StoryStartStageID), tostring(progress.MemberListProgressId),
                        tostring(progress.PartySyncProgressId)
                    ))
                end
                return sdk.PreHookResult.CALL_ORIGINAL
            end, function(retval)
                local selector = pending
                local type_name = selector and quiet(function()
                    local std = selector:get_type_definition()
                    return std and std:get_full_name() or nil
                end) or nil
                if type_name == "app.GUI080001EquipTypeSelect" then
                    info("MANTLE_SELECTOR_BASE phase=POST method=" .. tostring(signature)
                        .. " " .. selector_raw_lists_text(selector_raw_lists(selector)))
                end
                pending = nil
                return retval
            end)
            installed = true
        else
            info("MANTLE_SELECTOR_BASE_METHOD_UNAVAILABLE method=" .. tostring(signature))
        end
    end
    selector_dependency_probe.installed.base_routes = installed
    info("MANTLE_SELECTOR_BASE_PROBE_INSTALLED=" .. tostring(installed) .. " read_only=true")
    return installed
end

local function install_display_list_mutation_probe()
    local candidates = {
        "System.Collections.Generic.List`1<app.EquipDef.EQUIP_INDEX>",
        "System.Collections.Generic.List`1[[app.EquipDef.EQUIP_INDEX, System.Private.CoreLib, Version=1.0.0.0, Culture=neutral, PublicKeyToken=null]]",
    }
    local td = nil
    local chosen = nil
    for _, type_name in ipairs(candidates) do
        td = sdk.find_type_definition(type_name)
        if td ~= nil then chosen = type_name break end
    end
    if td == nil then info("MANTLE_DISPLAY_LIST_TYPE_UNAVAILABLE") return false end
    local installed = false
    local function is_target_list(args)
        if not selector_dependency_probe.active then return false, nil end
        local obj = quiet(function() return sdk.to_managed_object(args[2]) end)
        local address = dependency_object_address(obj)
        return address ~= nil and selector_dependency_probe.display_list_address ~= nil
            and address == selector_dependency_probe.display_list_address, obj
    end
    for _, signature in ipairs({
        "Add(app.EquipDef.EQUIP_INDEX)",
        "Insert(System.Int32, app.EquipDef.EQUIP_INDEX)",
        "Clear()",
        "Remove(app.EquipDef.EQUIP_INDEX)",
        "RemoveAt(System.Int32)",
    }) do
        local method = quiet(function() return td:get_method(signature) end)
        if method ~= nil then
            local pending = nil
            sdk.hook(method, function(args)
                local target, obj = is_target_list(args)
                pending = target and {
                    obj = obj,
                    arg3 = probe_number(args[3]),
                    arg4 = probe_number(args[4]),
                    before = scalar_collection_snapshot(obj, 16),
                } or nil
                if pending ~= nil then
                    info(string.format(
                        "MANTLE_DISPLAY_LIST phase=PRE method=%s arg3=%s arg4=%s list=%s",
                        tostring(signature), tostring(pending.arg3), tostring(pending.arg4),
                        compact_collection(pending.before)
                    ))
                end
                return sdk.PreHookResult.CALL_ORIGINAL
            end, function(retval)
                if pending ~= nil then
                    info("MANTLE_DISPLAY_LIST phase=POST method=" .. tostring(signature)
                        .. " list=" .. compact_collection(scalar_collection_snapshot(pending.obj, 16)))
                end
                pending = nil
                return retval
            end)
            installed = true
        end
    end
    selector_dependency_probe.installed.display_list = installed
    info("MANTLE_DISPLAY_LIST_PROBE_INSTALLED=" .. tostring(installed)
        .. " type=" .. tostring(chosen) .. " read_only=true")
    return installed
end

local function run_askill_ui_test()
    local selector = equip_menu_probe.last_selector
    if selector == nil then
        equip_menu_probe.askill_ui_test_status = "No selector captured: open Change Equipment first."
        info("MANTLE_ASKILL_UI_TEST result=no_selector")
        return
    end

    local before = selector_ui_state(selector)
    info("MANTLE_ASKILL_UI_TEST phase=BEFORE " .. selector_ui_state_text(before))

    local values = quiet(function() return selector:get_field("_IsOpenEquip") end)
    local set_ok, set_route = set_bool_array_value(values, 8, true)

    local update_ok, update_error = pcall(function()
        selector:call("updateEquipInfo(app.EquipDef.EQUIP_INDEX)", 8)
    end)
    local refresh_ok, refresh_error = pcall(function()
        selector:call("updateEquipData()")
    end)

    local after = selector_ui_state(selector)
    equip_menu_probe.askill_ui_test_status = string.format(
        "flag=%s(%s) update=%s refresh=%s contains8=%s display=%s",
        tostring(set_ok), tostring(set_route), tostring(update_ok), tostring(refresh_ok),
        tostring(after.contains and after.contains["8"]),
        compact_collection(after.display_list)
    )

    info(string.format(
        "MANTLE_ASKILL_UI_TEST phase=AFTER flag_set=%s route=%s update_ok=%s update_error=%s refresh_ok=%s refresh_error=%s %s",
        tostring(set_ok), tostring(set_route), tostring(update_ok), tostring(update_error),
        tostring(refresh_ok), tostring(refresh_error), selector_ui_state_text(after)
    ))
end

local function install_equip_type_method_probe(td, method_name)
    local method = td and quiet(function() return td:get_method(method_name) end) or nil
    if method == nil then
        info("MANTLE_EQUIP_TYPE_METHOD_UNAVAILABLE method=" .. tostring(method_name))
        return false
    end

    local pending = nil
    sdk.hook(method, function(args)
        local selector = quiet(function() return sdk.to_managed_object(args[2]) end)
        if selector ~= nil then equip_menu_probe.last_selector = selector end
        local values = selector and quiet(function() return selector:get_field("_IsOpenEquip") end) or nil
        pending = selector
        local arg_values = {}
        for index = 3, 6 do
            local raw = args[index]
            if raw ~= nil then
                arg_values[tostring(index)] = quiet(function() return sdk.to_int64(raw) end)
                    or scalar_probe_value(raw)
            end
        end
        local current = selector and quiet(function() return selector:call("getCurrentEquipIndex()") end) or nil
        local force_open = selector and quiet(function() return selector:call("getIsForceOpenEquip()") end) or nil
        info(string.format(
            "MANTLE_EQUIP_TYPE_ROUTE phase=PRE method=%s current=%s force_open=%s values=[%s] %s args=%s,%s,%s,%s",
            tostring(method_name), tostring(probe_number(current)), tostring(force_open),
            bool_array_text(bool_array_snapshot(values)),
            selector_raw_lists_text(selector_raw_lists(selector)),
            tostring(arg_values["3"]), tostring(arg_values["4"]),
            tostring(arg_values["5"]), tostring(arg_values["6"])
        ))
        return sdk.PreHookResult.CALL_ORIGINAL
    end, function(retval)
        local values = pending and quiet(function() return pending:get_field("_IsOpenEquip") end) or nil
        local current = pending and quiet(function() return pending:call("getCurrentEquipIndex()") end) or nil
        local force_open = pending and quiet(function() return pending:call("getIsForceOpenEquip()") end) or nil
        info(string.format(
            "MANTLE_EQUIP_TYPE_ROUTE phase=POST method=%s current=%s force_open=%s values=[%s] %s",
            tostring(method_name), tostring(probe_number(current)), tostring(force_open),
            bool_array_text(bool_array_snapshot(values)),
            selector_raw_lists_text(selector_raw_lists(pending))
        ))
        pending = nil
        return retval
    end)
    return true
end

local function install_equip_type_probe()
    local td = sdk.find_type_definition("app.GUI080001EquipTypeSelect")
    if td == nil then
        info("MANTLE_EQUIP_TYPE_PROBE_UNAVAILABLE type=GUI080001EquipTypeSelect")
        return false
    end

    local installed = false
    local setter = quiet(function() return td:get_method("setIsOpenEquip(System.Boolean[])") end)
    if setter ~= nil then
        local pending = nil
        sdk.hook(setter, function(args)
            local self = quiet(function() return sdk.to_managed_object(args[2]) end)
            local values = quiet(function() return sdk.to_managed_object(args[3]) end)
            pending = self
            local snap = bool_array_snapshot(values)
            equip_menu_probe.equip_type_events[#equip_menu_probe.equip_type_events + 1] = {
                method = "setIsOpenEquip", phase = "PRE", values = snap,
            }
            info("MANTLE_EQUIP_TYPE phase=PRE method=setIsOpenEquip values=[" .. bool_array_text(snap) .. "]")
            return sdk.PreHookResult.CALL_ORIGINAL
        end, function(retval)
            local values = pending and quiet(function() return pending:get_field("_IsOpenEquip") end) or nil
            local snap = bool_array_snapshot(values)
            equip_menu_probe.equip_type_events[#equip_menu_probe.equip_type_events + 1] = {
                method = "setIsOpenEquip", phase = "POST", values = snap,
            }
            info("MANTLE_EQUIP_TYPE phase=POST method=setIsOpenEquip values=[" .. bool_array_text(snap) .. "]")
            pending = nil
            return retval
        end)
        installed = true
    end

    local open_after = quiet(function() return td:get_method("onOpenAfter()") end)
    if open_after ~= nil then
        local pending = nil
        sdk.hook(open_after, function(args)
            pending = quiet(function() return sdk.to_managed_object(args[2]) end)
            if pending ~= nil then equip_menu_probe.last_selector = pending end
            return sdk.PreHookResult.CALL_ORIGINAL
        end, function(retval)
            local values = pending and quiet(function() return pending:get_field("_IsOpenEquip") end) or nil
            local snap = bool_array_snapshot(values)
            equip_menu_probe.equip_type_events[#equip_menu_probe.equip_type_events + 1] = {
                method = "onOpenAfter", phase = "POST", values = snap,
            }
            info("MANTLE_EQUIP_TYPE phase=POST method=onOpenAfter values=[" .. bool_array_text(snap) .. "]")
            end_selector_dependency_trace("EquipTypeSelect.onOpenAfter")
            pending = nil
            return retval
        end)
        installed = true
    end

    local can_decide = quiet(function() return td:get_method("isCanDecide(app.EquipDef.EQUIP_INDEX)") end)
    if can_decide ~= nil then
        local pending_index = nil
        sdk.hook(can_decide, function(args)
            pending_index = probe_number(args[3])
            return sdk.PreHookResult.CALL_ORIGINAL
        end, function(retval)
            local allowed = quiet(function() return tonumber(sdk.to_int64(retval)) ~= 0 end)
            info(string.format(
                "MANTLE_EQUIP_TYPE_DECIDE equip_index=%s allowed=%s",
                tostring(pending_index), tostring(allowed)
            ))
            pending_index = nil
            return retval
        end)
        installed = true
    end

    for _, method_name in ipairs({
        "onOpenBefore()",
        "updateEquipInfo(app.EquipDef.EQUIP_INDEX)",
        "callbackDecide(via.gui.Control, via.gui.SelectItem, System.UInt32)",
        "callbackSelectCore(via.gui.Control, via.gui.SelectItem, System.UInt32, System.Int32)",
        "equipSelect(System.Int32)",
        "updateEquipData()",
        "requestCurrentEquipStatus()",
        "setSelectedEquipTypeCore(app.EquipDef.EQUIP_INDEX)",
        "sendEquipCursorToPl()",
    }) do
        installed = install_equip_type_method_probe(td, method_name) or installed
    end

    equip_menu_probe.installed.equip_type = installed
    info("MANTLE_EQUIP_TYPE_PROBE_INSTALLED=" .. tostring(installed) .. " askill_index=8 read_only=true full_route=true")
    return installed
end

local function install_active_skill_data_probe()
    local td = sdk.find_type_definition("app.GUI080001")
    local method = td and quiet(function()
        return td:get_method("setActiveSkillData(app.user_data.HunterActiveSkillData.cData, System.Boolean)")
    end) or nil
    if method == nil then
        info("MANTLE_ACTIVE_SKILL_DATA_HOOK_UNAVAILABLE")
        return false
    end

    sdk.hook(method, function(args)
        local gui = quiet(function() return sdk.to_managed_object(args[2]) end)
        local data = quiet(function() return sdk.to_managed_object(args[3]) end)
        local candidate = active_skill_data_snapshot(data)
        local selected = args[4] and quiet(function() return tonumber(sdk.to_int64(args[4])) ~= 0 end) or nil
        if candidate ~= nil then
            candidate.selected = selected
            equip_menu_probe.active_candidate = candidate
            equip_menu_probe.active_skill_events[#equip_menu_probe.active_skill_events + 1] = candidate
            while #equip_menu_probe.active_skill_events > 80 do
                table.remove(equip_menu_probe.active_skill_events, 1)
            end
            info(string.format(
                "MANTLE_ACTIVE_SKILL_DATA index=%s skill=%s item_id=%s story_flag=%s selected=%s",
                tostring(candidate.index), tostring(candidate.skill), tostring(candidate.item_id),
                tostring(candidate.story_flag), tostring(selected)
            ))
        end
        if gui ~= nil then push_equip_menu_event("setActiveSkillData", "PRE", gui, args) end
        return sdk.PreHookResult.CALL_ORIGINAL
    end, nil)

    equip_menu_probe.installed.setActiveSkillData = true
    info("MANTLE_ACTIVE_SKILL_DATA_HOOK_INSTALLED method=GUI080001.setActiveSkillData read_only=true")
    return true
end

local function collection_item(collection, index)
    if collection == nil or index == nil then return nil, nil end
    local numeric = tonumber(index)
    if numeric == nil or numeric < 0 then return nil, nil end
    local count = array_or_list_count(collection)
    for _, candidate in ipairs({ numeric, numeric + 1 }) do
        if candidate ~= nil and candidate >= 0 and (count == nil or candidate < count) then
            local value = quiet(function() return collection:get_Item(candidate) end)
            if value ~= nil then return value, "get_Item:" .. tostring(candidate) end
            value = quiet(function() return collection[candidate] end)
            if value ~= nil then return value, "lua_index:" .. tostring(candidate) end
        end
    end
    return nil, nil
end

local function controller_snapshot(controller, method_name, args)
    if controller == nil then return nil end
    local select_equip = quiet(function() return controller:get_field("_CurrentSelectEquipIndex") end)
    local select_index = quiet(function() return controller:get_field("_CurrentSelectIndex") end)
    local decided = quiet(function() return controller:get_field("_DecidedIndex") end)
    local list = quiet(function() return controller:call("get__ActiveSkillDataList()") end)
    local list_count = array_or_list_count(list)
    local selected_data, selected_route = collection_item(list, probe_number(select_index))
    local selected = active_skill_data_snapshot(selected_data)
    local list_preview = {}
    local preview_count = tonumber(list_count) or 0
    if preview_count > 6 then preview_count = 6 end
    for index = 0, preview_count - 1 do
        local entry = quiet(function() return list:get_Item(index) end)
        if entry ~= nil then
            list_preview[tostring(index)] = {
                type = quiet(function()
                    local td = entry:get_type_definition()
                    return td and td:get_full_name() or nil
                end),
                fields = mantle_fields(entry),
            }
        end
    end

    local event = {
        method = method_name,
        current_select_equip_index = probe_number(select_equip),
        current_select_index = probe_number(select_index),
        decided_index = probe_number(decided),
        arg3 = args and probe_number(args[3]) or nil,
        arg4 = args and probe_number(args[4]) or nil,
        active_list_type = quiet(function()
            local td = list and list:get_type_definition()
            return td and td:get_full_name() or nil
        end),
        active_list_count = list_count,
        active_list_preview = list_preview,
        selected_route = selected_route,
        selected_active_skill = selected,
        latest_active_candidate = equip_menu_probe.active_candidate,
    }
    return event
end

local function install_equip_controller_method(method_name)
    local td = sdk.find_type_definition("app.GUI080001EquipBoxController")
    local method = td and quiet(function() return td:get_method(method_name) end) or nil
    if method == nil then
        info("MANTLE_EQUIP_CONTROLLER_HOOK_UNAVAILABLE method=" .. tostring(method_name))
        return false
    end

    sdk.hook(method, function(args)
        local controller = quiet(function() return sdk.to_managed_object(args[2]) end)
        local event = controller_snapshot(controller, method_name, args)
        if event ~= nil then
            equip_menu_probe.controller_events[#equip_menu_probe.controller_events + 1] = event
            while #equip_menu_probe.controller_events > 100 do
                table.remove(equip_menu_probe.controller_events, 1)
            end
            local selected = event.selected_active_skill or event.latest_active_candidate
            info(string.format(
                "MANTLE_EQUIP_CONTROLLER method=%s equip_index=%s list_index=%s decided=%s active_list_count=%s arg3=%s selected_skill=%s selected_data_index=%s route=%s",
                tostring(method_name), tostring(event.current_select_equip_index),
                tostring(event.current_select_index), tostring(event.decided_index),
                tostring(event.active_list_count), tostring(event.arg3), tostring(selected and selected.skill),
                tostring(selected and selected.index), tostring(event.selected_route)
            ))
        end
        return sdk.PreHookResult.CALL_ORIGINAL
    end, nil)

    equip_menu_probe.controller_installed[method_name] = true
    info("MANTLE_EQUIP_CONTROLLER_HOOK_INSTALLED method=" .. tostring(method_name) .. " read_only=true")
    return true
end

local function install_equip_menu_method(method_name)
    local td = sdk.find_type_definition("app.GUI080001")
    local method = td and quiet(function() return td:get_method(method_name) end) or nil
    if method == nil then
        info("MANTLE_EQUIP_MENU_HOOK_UNAVAILABLE method=" .. tostring(method_name))
        return false
    end

    local pending_gui = nil
    sdk.hook(method, function(args)
        pending_gui = quiet(function() return sdk.to_managed_object(args[2]) end)
        if method_name == "onOpen()" then
            equip_menu_probe.live_gui = pending_gui
            begin_selector_dependency_trace()
        elseif method_name == "onClose()" then
            end_selector_dependency_trace("GUI080001.onClose")
        end
        push_equip_menu_event(method_name, "PRE", pending_gui, args)
        return sdk.PreHookResult.CALL_ORIGINAL
    end, function(retval)
        -- Re-read managed fields after the callback; do not retain the raw hook
        -- argument frame past the pre-hook.
        push_equip_menu_event(method_name, "POST", pending_gui, nil)
        if method_name == "onOpen()"
            or method_name == "activateAllEquipBox()"
            or method_name == "activateEquipBox()"
            or method_name == "changeEquipBoxFlag()" then
            capture_profile(method_name .. "/POST", pending_gui)
        end
        if method_name == "onClose()" then
            equip_menu_probe.live_gui = nil
        end
        pending_gui = nil
        return retval
    end)

    equip_menu_probe.installed[method_name] = true
    info("MANTLE_EQUIP_MENU_HOOK_INSTALLED method=" .. tostring(method_name) .. " read_only=true")
    return true
end

local function install_equip_menu_probe()
    local any = install_equip_type_probe()
    any = install_active_skill_data_probe() or any
    for _, method_name in ipairs({
        "onOpen()",
        "setEquipWork(app.savedata.cEquipWork[], System.Boolean[])",
        "requestSubMenu(app.GUI080001.SUBMENU_TYPE, app.EquipDef.EquipSet)",
        "setMode(app.GUI080001.MODE)",
        "setModeEquipTypeParts(app.EquipGUIPartsBase)",
        "activateAllEquipBox()",
        "activateEquipBox()",
        "changeEquipBoxFlag()",
        "callbackSubMenuDecide(via.gui.Control, via.gui.SelectItem, System.UInt32)",
        "sendEquipIndexToPl()",
        "updateCurrentEquipData(System.Boolean)",
        "setEquipType(app.EquipDef.EQUIP_INDEX)",
        "updateEquipParts(app.EquipDef.EQUIP_INDEX)",
        "setEquipData(app.savedata.cEquipWork, System.Int32, app.EquipDef.EQUIP_INDEX)",
        "setEquipData(app.EquipDef.EquipSet, app.EquipDef.EQUIP_INDEX)",
        "setEmptyData()",
        "setNoneData()",
        "onClose()",
    }) do
        any = install_equip_menu_method(method_name) or any
    end
    for _, method_name in ipairs({
        "activateCallback()",
        "select(via.gui.Control, via.gui.SelectItem, System.UInt32, System.Int32)",
        "plBoxDecide(System.UInt32)",
        "updatePlEquip(app.EquipDef.EquipSet, System.Int32)",
        "updatePlEquip(System.Int32, System.UInt32)",
        "setCurrentEquipInfo()",
        "sendEquipDecideToPl()",
    }) do
        any = install_equip_controller_method(method_name) or any
    end
    return any
end

local function install_live_hook()
    if hook_installed then return true end

    local td = sdk.find_type_definition("app.mcActiveSkillController")
    local method = td and td:get_method("updateMain") or nil
    if method == nil then
        info("MANTLE_LIVE_HOOK_UNAVAILABLE")
        return false
    end

    sdk.hook(method, function(args)
        local controller = quiet(function() return sdk.to_managed_object(args[2]) end)
        local snapshot = active_skill_snapshot(controller)
        local sig = signature(snapshot)
        if sig ~= nil and sig ~= last_signature then
            last_signature = sig
            latest_live = snapshot
            info("MANTLE_STATE " .. sig)
        end
        return sdk.PreHookResult.CALL_ORIGINAL
    end, nil)

    hook_installed = true
    info("MANTLE_LIVE_HOOK_INSTALLED method=app.mcActiveSkillController.updateMain read_only=true")
    return true
end

local function scan()
    local output = {
        debug_only = true,
        read_only = true,
        purpose = "Find persistent mantle unlock/equip state for Archipelago reward integration",
        known_active_skill_ids = {
            ["0"] = "Ghillie Mantle / A_SKILL_001 / Item 161",
            ["1"] = "Rocksteady Mantle / A_SKILL_002 / Item 626",
            ["2"] = "Mending Mantle / A_SKILL_003 / Item 627",
            ["3"] = "Evasion Mantle / A_SKILL_004 / Item 628",
            ["4"] = "Corrupted Mantle / A_SKILL_005 / Item 629",
        },
        enum_values = enum_values(),
        submenu_type_values = enum_snapshot("app.GUI080001.SUBMENU_TYPE"),
        submenu_index_values = enum_snapshot("app.GUI080001.SUBMENU_INDEX"),
        gui_mode_values = enum_snapshot("app.GUI080001.MODE"),
        radial_tab_values = enum_snapshot("app.GUI030208.TabType"),
        radial_item_type_values = enum_snapshot("app.ShortcutDef.ITEM_TYPE"),
        radial_gui_schema = schema_for("app.GUI030208"),
        radial_gui_live_schema = schema_for("app.GUI030213"),
        radial_item_box_schema = schema_for("app.GUI030208PartsItemBox"),
        radial_item_box_live_schema = schema_for("app.GUI030213PartsItemBox"),
        radial_tab_schema = schema_for("app.GUI030208PartsTab"),
        radial_tab_live_schema = schema_for("app.GUI030213PartsTab"),
        radial_shortcut_schema = schema_for("app.GUI030208PartsShortcut"),
        radial_shortcut_live_schema = schema_for("app.GUI030213PartsShortcut"),
        radial_shortcut_param_schema = schema_for("app.savedata.cShortcutItemParam"),
        item_param_schema = schema_for("app.savedata.cItemParam"),
        fix_items_schema = schema_for("app.user_data.FixItems"),
        fix_items_row_schema = schema_for("app.user_data.FixItems.cData"),
        item_util_schema = schema_for("app.ItemUtil"),
        story_package_flag_schema = schema_for("app.StoryPackageFlag"),
        story_flag_schema = schema_for("app.StoryFlag"),
        equip_gui_parts_inheritors = inheritors_snapshot("app.EquipGUIPartsBase"),
        story_reward_flags = {
            Rocksteady = { flag = 617, active_skill = "A_SKILL_002", item_id = 626 },
            Mending = { flag = 618, active_skill = "A_SKILL_003", item_id = 627 },
            Evasion = { flag = 619, active_skill = "A_SKILL_004", item_id = 628 },
            Corrupted = { flag = 620, active_skill = "A_SKILL_005", item_id = 629 },
        },
        story_enum_values = story_enum_values(),
        story_save = story_save_snapshot(),
        item_ownership = mantle_item_snapshot(),
        live = latest_live,
        equip_menu_events = equip_menu_probe.events,
        active_skill_events = equip_menu_probe.active_skill_events,
        equip_controller_events = equip_menu_probe.controller_events,
        equip_type_events = equip_menu_probe.equip_type_events,
        selector_dependency_events = selector_dependency_probe.events,
        selector_dependency_hooks = selector_dependency_probe.installed,
        profile_events = profile_events,
        current_profile = capture_profile("manual_scan", nil),
        scan_history = scan_history,
        schemas = {},
    }

    for _, type_name in ipairs(TYPE_CANDIDATES) do
        output.schemas[type_name] = schema_for(type_name)
    end

    scan_history[#scan_history + 1] = {
        item_ownership = output.item_ownership,
        live = output.live,
    }
    while #scan_history > 12 do table.remove(scan_history, 1) end
    output.scan_history = scan_history

    local ok, result = pcall(function()
        return json.dump_file(OUTPUT, output, 4)
    end)
    if ok and result ~= false then
        info("MANTLE_SCAN_SAVED file=" .. OUTPUT)
    else
        info("MANTLE_SCAN_SAVE_FAILED error=" .. tostring(result))
    end
end


-- 0.0.80: large differential save/menu scanner for the vanilla Gemma mantle
-- unlock. Capture BEFORE the reward, then AFTER it. The resulting diff keeps the
-- full snapshots but also flattens every changed scalar/flag path so we can see
-- which vanilla subsystem actually exposes EQUIP_INDEX.ASKILL.
local MEGA_BEFORE_OUTPUT = "MHWildsAP_step16_mantle_mega_before.json"
local MEGA_AFTER_OUTPUT = "MHWildsAP_step16_mantle_mega_after.json"
local MEGA_DIFF_OUTPUT = "MHWildsAP_step16_mantle_mega_diff.json"
local MEGA_BITSET_LIMIT = 8192
local mega_status = "No baseline captured yet."

local function mega_type_name(obj)
    if obj == nil then return nil end
    return quiet(function()
        local td = obj:get_type_definition()
        return td and td:get_full_name() or nil
    end)
end

local function mega_address(obj)
    if obj == nil then return nil end
    local address = quiet(function() return obj:get_address() end)
    return address ~= nil and tostring(address) or nil
end

local function mega_type_is_enum(type_name)
    if type_name == nil then return false end
    local td = sdk.find_type_definition(type_name)
    if td == nil then return false end
    return quiet(function() return td:get_field("value__") end) ~= nil
end

local function mega_scalar(value, type_name)
    if value == nil then return nil end
    local kind = type(value)
    if kind == "boolean" or kind == "string" then return value end
    if kind == "number" then return value end

    local tn = tostring(type_name or "")
    if tn:find("^System%.") and not tn:find("%[%]$") then
        local numeric = tonumber(value)
        if numeric ~= nil then return numeric end
    end
    if mega_type_is_enum(tn) then
        return probe_number(value)
    end
    return nil
end

local function mega_reflection_fields(obj)
    local out = {}
    local seen = {}
    local td = obj and quiet(function() return obj:get_type_definition() end) or nil
    local depth = 0
    while td ~= nil and depth < 8 do
        local fields = quiet(function() return td:get_fields() end)
        for_each_reflection(fields, function(field)
            local name = quiet(function() return field:get_name() end)
            if name ~= nil and not seen[tostring(name)] then
                seen[tostring(name)] = true
                out[#out + 1] = field
            end
        end)
        td = quiet(function() return td:get_parent_type() end)
        depth = depth + 1
    end
    table.sort(out, function(a, b)
        return tostring(quiet(function() return a:get_name() end))
            < tostring(quiet(function() return b:get_name() end))
    end)
    return out
end

local function mega_bitset_snapshot(bitset, limit)
    local result = { kind = "bitset", address = mega_address(bitset), set = {} }
    if bitset == nil then return result end
    limit = math.max(0, tonumber(limit) or MEGA_BITSET_LIMIT)
    for index = 0, limit - 1 do
        local on = quiet(function() return bitset:call("isOn(System.Int32)", index) end)
        if on == true or on == 1 then
            result.set[tostring(index)] = true
        end
    end
    return result
end

local function mega_collection_snapshot(collection, element_type, depth, budget, visited)
    local count = collection_count_any(collection)
    local out = { kind = "collection", count = count, values = {} }
    if count == nil then return out end

    local max_count = math.min(count, 256)
    for index = 0, max_count - 1 do
        if budget.remaining <= 0 then break end
        local value = collection_item_any(collection, index)
        local scalar = mega_scalar(value, element_type)
        if scalar ~= nil then
            out.values[tostring(index)] = scalar
            budget.remaining = budget.remaining - 1
        elseif depth > 0 and value ~= nil and max_count <= 64 then
            local address = mega_address(value)
            if address == nil or not visited[address] then
                if address ~= nil then visited[address] = true end
                out.values[tostring(index)] = {
                    kind = "object",
                    type = mega_type_name(value),
                    address = address,
                    fields = {},
                }
                local child = out.values[tostring(index)]
                for _, field in ipairs(mega_reflection_fields(value)) do
                    if budget.remaining <= 0 then break end
                    local name = quiet(function() return field:get_name() end)
                    local field_type = quiet(function()
                        local ft = field:get_type()
                        return ft and ft:get_full_name() or nil
                    end)
                    local fv = quiet(function() return value:get_field(name) end)
                    local sv = mega_scalar(fv, field_type)
                    if sv ~= nil then
                        child.fields[tostring(name)] = sv
                        budget.remaining = budget.remaining - 1
                    end
                end
            end
        end
    end
    if count > max_count then out.truncated = count - max_count end
    return out
end

local function mega_object_snapshot(obj, depth, budget_limit)
    if obj == nil then return nil end
    local budget = { remaining = tonumber(budget_limit) or 1500 }
    local visited = {}
    local root_address = mega_address(obj)
    if root_address ~= nil then visited[root_address] = true end

    local function walk(current, remaining_depth)
        if current == nil or budget.remaining <= 0 then return nil end
        local node = {
            kind = "object",
            type = mega_type_name(current),
            address = mega_address(current),
            fields = {},
        }

        for _, field in ipairs(mega_reflection_fields(current)) do
            if budget.remaining <= 0 then break end
            local name = quiet(function() return field:get_name() end)
            local field_type = quiet(function()
                local ft = field:get_type()
                return ft and ft:get_full_name() or nil
            end)
            if name ~= nil and field_type ~= nil then
                local value = quiet(function() return current:get_field(name) end)
                local scalar = mega_scalar(value, field_type)
                if scalar ~= nil then
                    node.fields[tostring(name)] = scalar
                    budget.remaining = budget.remaining - 1
                elseif tostring(field_type):find("ace%.Bitset") ~= nil then
                    node.fields[tostring(name)] = mega_bitset_snapshot(value, MEGA_BITSET_LIMIT)
                    budget.remaining = budget.remaining - 1
                elseif tostring(field_type):find("%[%]$") ~= nil
                    or tostring(field_type):find("^System%.Collections%.Generic%.") ~= nil then
                    if remaining_depth > 0 then
                        node.fields[tostring(name)] = mega_collection_snapshot(
                            value, field_type, remaining_depth - 1, budget, visited
                        )
                    end
                elseif remaining_depth > 0 and value ~= nil then
                    local address = mega_address(value)
                    if address == nil or not visited[address] then
                        if address ~= nil then visited[address] = true end
                        node.fields[tostring(name)] = walk(value, remaining_depth - 1)
                    end
                end
            end
        end

        node.budget_remaining = budget.remaining
        return node
    end

    return walk(obj, depth or 1)
end

local function mega_user_save()
    local manager = quiet(function() return sdk.get_managed_singleton("app.SaveDataManager") end)
    if manager == nil then return nil end
    return quiet(function() return manager:getCurrentUserSaveData() end)
end

local MEGA_SAVE_ROOTS = {
    { key = "basic", field = "_BasicData" },
    { key = "story", field = "_Story" },
    { key = "item", field = "_Item" },
    { key = "mission", field = "_Mission" },
    { key = "dialogue", field = "_Dialogue" },
    { key = "start_menu", field = "_StartMenu" },
    { key = "equip", field = "_Equip" },
    { key = "event", field = "_Event" },
    { key = "tutorial", field = "_Tutorial" },
    { key = "free_flags", field = "_FreeFlag" },
    { key = "context", field = "_Context" },
    { key = "map", field = "_Map" },
    { key = "collection", field = "_Collection" },
    { key = "discovery", field = "_Discovery" },
    { key = "player", field = "_Player" },
    { key = "field_intro", field = "_FieldIntro" },
    { key = "quest_record", field = "_QuestRecord" },
    { key = "benefit_receive", field = "_BenefitReceive" },
}

local function mega_save_snapshot()
    local save = mega_user_save()
    if save == nil then return { available = false } end

    local out = {
        available = true,
        type = mega_type_name(save),
        address = mega_address(save),
        top = mega_object_snapshot(save, 0, 2500),
        roots = {},
    }

    for _, spec in ipairs(MEGA_SAVE_ROOTS) do
        local obj = quiet(function() return save:get_field(spec.field) end)
        if spec.key == "free_flags" then
            out.roots[spec.key] = mega_bitset_snapshot(obj, MEGA_BITSET_LIMIT)
        else
            out.roots[spec.key] = mega_object_snapshot(obj, 2, 2200)
        end
    end
    return out
end

local function mega_active_skill_table()
    local out = { rows = {} }
    local manager = quiet(function() return sdk.get_managed_singleton("app.VariousDataManager") end)
    local setting = manager and (
        quiet(function() return manager:call("get_Setting()") end)
        or quiet(function() return manager:get_field("_Setting") end)
    ) or nil
    local equip_data = setting and quiet(function() return setting:get_field("_EquipDatas") end) or nil
    local data = equip_data and quiet(function() return equip_data:get_field("_HunterActiveSkillData") end) or nil
    out.address = mega_address(data)
    out.count = tonumber(data and quiet(function() return data:call("getDataNum()") end) or nil)
    local count = math.min(tonumber(out.count) or 0, 32)
    for index = 0, count - 1 do
        local row = quiet(function() return data:call("getDataByIndex(System.Int32)", index) end)
            or quiet(function() return data:call("getDataByIndex", index) end)
        out.rows[tostring(index)] = {
            summary = active_skill_data_snapshot(row),
            raw = mega_object_snapshot(row, 1, 300),
        }
    end
    return out
end

local function mega_selector_snapshot()
    local gui = equip_menu_probe.live_gui
    if gui == nil then
        return { menu_open = false }
    end

    local selector = quiet(function() return gui:get_field("<_EquipTypeSelect>k__BackingField") end)
        or quiet(function() return gui:call("get__EquipTypeSelect()") end)
    local controller = quiet(function() return gui:get_field("<_EquipBoxController>k__BackingField") end)
        or quiet(function() return gui:call("get__EquipBoxController()") end)
    local chain = player_equip_chain()
    local weapon_type = chain.create_info and probe_number(
        quiet(function() return chain.create_info:get_field("_WpType") end)
    ) or 0

    local out = {
        menu_open = true,
        root = root_menu_snapshot(gui),
        gui = mega_object_snapshot(gui, 1, 900),
        selector = mega_object_snapshot(selector, 2, 1200),
        controller = mega_object_snapshot(controller, 1, 1200),
        current_equip_index = selector and probe_number(
            quiet(function() return selector:call("getCurrentEquipIndex()") end)
        ) or nil,
        force_open = selector and quiet(function() return selector:call("getIsForceOpenEquip()") end) or nil,
        contains_askill = selector and quiet(function()
            return selector:call("isContainsEquipIndex(app.EquipDef.EQUIP_INDEX)", 8)
        end) or nil,
        equip_counts = {},
    }

    local is_open = selector and quiet(function() return selector:get_field("_IsOpenEquip") end) or nil
    out.is_open_equip = bool_array_snapshot(is_open)
    out.target_list = selector and scalar_collection_snapshot(
        quiet(function() return selector:get_field("EquipTypeSelectTargetList") end), 32
    ) or nil
    out.current_display = selector and scalar_collection_snapshot(
        quiet(function() return selector:get_field("_CurrentDispEquipIndex") end)
            or quiet(function() return selector:call("getCurrentDispEquipList()") end),
        32
    ) or nil

    if controller ~= nil then
        for equip_index = 0, 9 do
            out.equip_counts[tostring(equip_index)] = probe_number(quiet(function()
                return controller:call(
                    "getCurrentEquipCount(app.EquipDef.EQUIP_INDEX, app.WeaponDef.TYPE)",
                    equip_index, weapon_type or 0
                )
            end))
        end
    end
    return out
end

local function mega_capture(label)
    local chain = player_equip_chain()
    local snapshot = {
        format = 1,
        label = label,
        read_only = true,
        bitset_limit = MEGA_BITSET_LIMIT,
        captured_clock = os.date("%Y-%m-%d %H:%M:%S"),
        compact_story = story_profile_snapshot(),
        mantle_items = mantle_item_snapshot(),
        active_skill_table = mega_active_skill_table(),
        selector = mega_selector_snapshot(),
        player = {
            master = mega_object_snapshot(chain.master, 1, 900),
            holder = mega_object_snapshot(chain.holder, 1, 900),
            hunter_context = mega_object_snapshot(chain.hunter_context, 2, 1200),
            create_info = mega_object_snapshot(chain.create_info, 2, 1200),
            character = mega_object_snapshot(chain.character, 1, 900),
        },
        save = mega_save_snapshot(),
        enum_maps = {
            equip_index = enum_snapshot("app.EquipDef.EQUIP_INDEX"),
            active_skill = enum_snapshot("app.HunterDef.ACTIVE_SKILL"),
            submenu_type = enum_snapshot("app.GUI080001.SUBMENU_TYPE"),
            submenu_index = enum_snapshot("app.GUI080001.SUBMENU_INDEX"),
        },
    }
    return snapshot
end

local function mega_flatten(value, prefix, out)
    out = out or {}
    prefix = prefix or ""
    local kind = type(value)
    if kind ~= "table" then
        out[prefix] = value
        return out
    end
    local keys = {}
    for key in pairs(value) do keys[#keys + 1] = key end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    for _, key in ipairs(keys) do
        local path = prefix == "" and tostring(key) or (prefix .. "." .. tostring(key))
        mega_flatten(value[key], path, out)
    end
    return out
end

local function mega_diff(before, after)
    local left = mega_flatten(before)
    local right = mega_flatten(after)
    local keys = {}
    local seen = {}
    for key in pairs(left) do
        seen[key] = true
        keys[#keys + 1] = key
    end
    for key in pairs(right) do
        if not seen[key] then keys[#keys + 1] = key end
    end
    table.sort(keys)

    local changes = {}
    local priority = {}
    local keywords = {
        "story", "package", "free", "flag", "item", "equip", "mantle", "skill",
        "mission", "dialogue", "tutorial", "progress", "guide", "start_menu",
        "event", "discovery", "field_intro", "collection",
    }
    for _, key in ipairs(keys) do
        local a = left[key]
        local b = right[key]
        if a ~= b then
            local row = { path = key, before = a, after = b }
            changes[#changes + 1] = row
            local lower = key:lower()
            for _, keyword in ipairs(keywords) do
                if lower:find(keyword, 1, true) then
                    priority[#priority + 1] = row
                    break
                end
            end
        end
    end
    return {
        format = 1,
        total_changes = #changes,
        priority_changes = priority,
        changes = changes,
    }
end

local function mega_write(path, data)
    local ok, result = pcall(function() return json.dump_file(path, data, 4) end)
    return ok and result ~= false, result
end

local function mega_capture_before()
    local snapshot = mega_capture("BEFORE_GEMMA_MANTLE_REWARD")
    local ok, detail = mega_write(MEGA_BEFORE_OUTPUT, snapshot)
    if ok then
        mega_status = "BEFORE saved. Now progress normally to Gemma's mantle reward."
        info("MANTLE_MEGA_BEFORE_SAVED file=" .. MEGA_BEFORE_OUTPUT)
    else
        mega_status = "BEFORE save failed: " .. tostring(detail)
        info("MANTLE_MEGA_BEFORE_FAILED error=" .. tostring(detail))
    end
end

local function mega_capture_after_and_diff()
    local before = quiet(function() return json.load_file(MEGA_BEFORE_OUTPUT) end)
    if type(before) ~= "table" then
        mega_status = "No BEFORE file. Capture BEFORE first."
        info("MANTLE_MEGA_DIFF_NO_BASELINE")
        return
    end

    local after = mega_capture("AFTER_GEMMA_MANTLE_REWARD")
    local after_ok, after_detail = mega_write(MEGA_AFTER_OUTPUT, after)
    if not after_ok then
        mega_status = "AFTER save failed: " .. tostring(after_detail)
        return
    end

    local diff = mega_diff(before, after)
    diff.before_file = MEGA_BEFORE_OUTPUT
    diff.after_file = MEGA_AFTER_OUTPUT
    diff.before_compact_story = before.compact_story
    diff.after_compact_story = after.compact_story
    diff.before_selector = before.selector
    diff.after_selector = after.selector

    local ok, detail = mega_write(MEGA_DIFF_OUTPUT, diff)
    if ok then
        mega_status = string.format(
            "AFTER + DIFF saved: %d changes (%d priority).",
            tonumber(diff.total_changes) or 0,
            #(diff.priority_changes or {})
        )
        info(string.format(
            "MANTLE_MEGA_DIFF_SAVED file=%s changes=%d priority=%d",
            MEGA_DIFF_OUTPUT, tonumber(diff.total_changes) or 0,
            #(diff.priority_changes or {})
        ))
    else
        mega_status = "DIFF save failed: " .. tostring(detail)
    end
end



-- ---------------------------------------------------------------------------
-- Gemma residual-state experiment (MANUAL SAVE MUTATION EXPERIMENT)
-- ---------------------------------------------------------------------------
-- The MEGA before/after capture reduced the first combat-mantle reward to a
-- very small persistent delta:
--   Dialogue _ReadFlag: 3316, 6190, 6194 -> true
--   Map _FieldArtRelease: 7 -> true
--   Tutorial _PanelTutorial.HudDispNum: 101, 120 -> 1
--   StoryPackageFlag: 617 -> false
--   EquipIndex[ASKILL=8]: -1 -> A_SKILL_005 (=5 in the captured Corrupted run)
--
-- Package 617 and EquipIndex[8] have already failed as isolated production
-- hypotheses. These controls let us test the remaining groups and the exact
-- combined Gemma state without guessing another global hook.
local gemma_experiment = {
    snapshot = nil,
    status = "not captured",
}

local function experiment_save()
    local manager = quiet(function() return sdk.get_managed_singleton("app.SaveDataManager") end)
    return manager and quiet(function() return manager:getCurrentUserSaveData() end) or nil
end

local function experiment_roots()
    local save = experiment_save()
    if save == nil then return nil, "current user save unavailable" end

    local dialogue = quiet(function() return save:get_field("_Dialogue") end)
    local map = quiet(function() return save:get_field("_Map") end)
    local tutorial = quiet(function() return save:get_field("_Tutorial") end)
    local story = quiet(function() return save:get_field("_Story") end)
    local equip = quiet(function() return save:get_field("_Equip") end)

    local read_flags = dialogue and quiet(function() return dialogue:get_field("_ReadFlag") end) or nil
    local field_art = map and quiet(function() return map:get_field("_FieldArtRelease") end) or nil
    local panel = tutorial and quiet(function() return tutorial:get_field("_PanelTutorial") end) or nil
    local hud = panel and quiet(function() return panel:get_field("HudDispNum") end) or nil
    local package = story and (
        quiet(function() return story:get_field("_StoryPackageFlag") end)
        or quiet(function() return story:call("get_StoryPackageFlag()") end)
    ) or nil
    local equip_index = equip and quiet(function() return equip:get_field("_EquipIndex") end) or nil
    local equip_values = equip_index and quiet(function() return equip_index:get_field("Index") end) or nil

    return {
        save = save,
        read_flags = read_flags,
        field_art = field_art,
        hud = hud,
        package = package,
        equip_values = equip_values,
    }, nil
end

local function experiment_int_value(values, index)
    local value = collection_item_any(values, index)
    return probe_number(value)
end

local function experiment_set_int(values, index, wanted)
    if values == nil then return false, "array unavailable" end
    local routes = {
        { "set_element", function() values:set_element(index, wanted) end },
        { "SetTyped", function() values:call("Set(System.Int32, System.Int32)", index, wanted) end },
        { "Set", function() values:call("Set", index, wanted) end },
    }
    for _, route in ipairs(routes) do
        local ok = pcall(route[2])
        local after = experiment_int_value(values, index)
        if ok and after == tonumber(wanted) then return true, route[1] end
    end
    return false, "Int32[] write/readback failed"
end

local function experiment_set_bit(bitset, index, wanted)
    if bitset == nil then return false, "bitset unavailable" end
    local routes = {
        { "set", function() bitset:call("set(System.Int32, System.Boolean)", index, wanted) end },
        { wanted and "on" or "off", function()
            if wanted then
                bitset:call("on(System.Int32)", index)
            else
                bitset:call("off(System.Int32)", index)
            end
        end },
    }
    for _, route in ipairs(routes) do
        local ok = pcall(route[2])
        local after = bitset_value(bitset, index)
        if ok and after == wanted then return true, route[1] end
    end
    return false, "Bitset write/readback failed"
end

local function experiment_state()
    local roots, root_error = experiment_roots()
    if roots == nil then return { error = root_error } end
    return {
        dialogue_3316 = bitset_value(roots.read_flags, 3316),
        dialogue_6190 = bitset_value(roots.read_flags, 6190),
        dialogue_6194 = bitset_value(roots.read_flags, 6194),
        field_art_7 = bitset_value(roots.field_art, 7),
        tutorial_101 = experiment_int_value(roots.hud, 101),
        tutorial_120 = experiment_int_value(roots.hud, 120),
        package_617 = bitset_value(roots.package, 617),
        equip_askill_8 = experiment_int_value(roots.equip_values, 8),
    }
end

local function experiment_state_text(state)
    state = state or experiment_state()
    if state.error ~= nil then return "error=" .. tostring(state.error) end
    return string.format(
        "dialogue=[3316=%s,6190=%s,6194=%s] field_art7=%s tutorial=[101=%s,120=%s] package617=%s ASKILL8=%s",
        tostring(state.dialogue_3316), tostring(state.dialogue_6190), tostring(state.dialogue_6194),
        tostring(state.field_art_7), tostring(state.tutorial_101), tostring(state.tutorial_120),
        tostring(state.package_617), tostring(state.equip_askill_8)
    )
end

local function experiment_capture_snapshot()
    gemma_experiment.snapshot = experiment_state()
    gemma_experiment.status = "snapshot: " .. experiment_state_text(gemma_experiment.snapshot)
    info("MANTLE_GEMMA_EXPERIMENT_SNAPSHOT " .. experiment_state_text(gemma_experiment.snapshot))
end

local function experiment_ensure_snapshot()
    if gemma_experiment.snapshot == nil then experiment_capture_snapshot() end
    return gemma_experiment.snapshot ~= nil and gemma_experiment.snapshot.error == nil
end

local function experiment_apply_group(group)
    if not experiment_ensure_snapshot() then
        gemma_experiment.status = "snapshot failed"
        return
    end
    local roots, root_error = experiment_roots()
    if roots == nil then
        gemma_experiment.status = tostring(root_error)
        return
    end

    local results = {}
    local function set_bit(label, bitset, index, value)
        local ok, route = experiment_set_bit(bitset, index, value)
        results[#results + 1] = label .. "=" .. tostring(ok) .. "(" .. tostring(route) .. ")"
    end
    local function set_int(label, values, index, value)
        local ok, route = experiment_set_int(values, index, value)
        results[#results + 1] = label .. "=" .. tostring(ok) .. "(" .. tostring(route) .. ")"
    end

    if group == "dialogue" or group == "all" then
        set_bit("dialogue3316", roots.read_flags, 3316, true)
        set_bit("dialogue6190", roots.read_flags, 6190, true)
        set_bit("dialogue6194", roots.read_flags, 6194, true)
    end
    if group == "map" or group == "all" then
        set_bit("fieldArt7", roots.field_art, 7, true)
    end
    if group == "tutorial" or group == "all" then
        set_int("tutorial101", roots.hud, 101, 1)
        set_int("tutorial120", roots.hud, 120, 1)
    end
    if group == "exact" then
        set_bit("dialogue3316", roots.read_flags, 3316, true)
        set_bit("dialogue6190", roots.read_flags, 6190, true)
        set_bit("dialogue6194", roots.read_flags, 6194, true)
        set_bit("fieldArt7", roots.field_art, 7, true)
        set_int("tutorial101", roots.hud, 101, 1)
        set_int("tutorial120", roots.hud, 120, 1)
        set_bit("package617", roots.package, 617, false)
        -- Exact observed Gemma/Corrupted capture. Production 0.0.89 also owns
        -- this value while connected, but write it here so the experiment is
        -- self-describing and readback-verifiable.
        set_int("ASKILL8", roots.equip_values, 8, 5)
    end

    local state = experiment_state()
    gemma_experiment.status = group .. ": " .. table.concat(results, " ") .. " -> " .. experiment_state_text(state)
    info("MANTLE_GEMMA_EXPERIMENT_APPLY group=" .. tostring(group)
        .. " results=[" .. table.concat(results, ",") .. "] state=[" .. experiment_state_text(state) .. "]")
end

local function experiment_restore_snapshot()
    local snap = gemma_experiment.snapshot
    if snap == nil or snap.error ~= nil then
        gemma_experiment.status = "no valid snapshot to restore"
        return
    end
    local roots, root_error = experiment_roots()
    if roots == nil then
        gemma_experiment.status = tostring(root_error)
        return
    end

    local results = {}
    local function restore_bit(label, bitset, index, value)
        if value == nil then return end
        local ok, route = experiment_set_bit(bitset, index, value)
        results[#results + 1] = label .. "=" .. tostring(ok) .. "(" .. tostring(route) .. ")"
    end
    local function restore_int(label, values, index, value)
        if value == nil then return end
        local ok, route = experiment_set_int(values, index, value)
        results[#results + 1] = label .. "=" .. tostring(ok) .. "(" .. tostring(route) .. ")"
    end

    restore_bit("dialogue3316", roots.read_flags, 3316, snap.dialogue_3316)
    restore_bit("dialogue6190", roots.read_flags, 6190, snap.dialogue_6190)
    restore_bit("dialogue6194", roots.read_flags, 6194, snap.dialogue_6194)
    restore_bit("fieldArt7", roots.field_art, 7, snap.field_art_7)
    restore_int("tutorial101", roots.hud, 101, snap.tutorial_101)
    restore_int("tutorial120", roots.hud, 120, snap.tutorial_120)
    restore_bit("package617", roots.package, 617, snap.package_617)
    restore_int("ASKILL8", roots.equip_values, 8, snap.equip_askill_8)

    local state = experiment_state()
    gemma_experiment.status = "restored: " .. experiment_state_text(state)
    info("MANTLE_GEMMA_EXPERIMENT_RESTORE results=[" .. table.concat(results, ",")
        .. "] state=[" .. experiment_state_text(state) .. "]")
end

info("MANTLE_DISCOVERY_ENUM type=app.GUI080001.SUBMENU_TYPE values=[" .. enum_text(enum_snapshot("app.GUI080001.SUBMENU_TYPE")) .. "]")
info("MANTLE_DISCOVERY_ENUM type=app.GUI080001.SUBMENU_INDEX values=[" .. enum_text(enum_snapshot("app.GUI080001.SUBMENU_INDEX")) .. "]")
info("MANTLE_DISCOVERY_ENUM type=app.GUI080001.MODE values=[" .. enum_text(enum_snapshot("app.GUI080001.MODE")) .. "]")
info("MANTLE_RADIAL_DISCOVERY_ENUM type=app.GUI030208.TabType values=[" .. enum_text(enum_snapshot("app.GUI030208.TabType")) .. "]")
info("MANTLE_RADIAL_DISCOVERY_ENUM type=app.ShortcutDef.ITEM_TYPE values=[" .. enum_text(enum_snapshot("app.ShortcutDef.ITEM_TYPE")) .. "]")
info("MANTLE_DISCOVERY_FIELDS type=app.savedata.cEquipIndex fields=[" .. type_field_text("app.savedata.cEquipIndex") .. "]")
info("MANTLE_DISCOVERY_INHERITORS base=app.EquipGUIPartsBase values=[" .. table.concat(inheritors_snapshot("app.EquipGUIPartsBase"), ",") .. "]")

-- Production MantleGuard already owns mcActiveSkillController.updateMain and
-- now emits MANTLE_CONTROLLER_STATE. Do not hook its trampoline a second time.
info("MANTLE_LIVE_HOOK_SKIPPED owner=production_MantleGuard")
install_direct_mantle_hook("startASkillEffectiveTimer", "MANTLE_START")
install_direct_mantle_hook("askillEndFrameProcess(app.HunterDef.ACTIVE_SKILL)", "MANTLE_END")
install_ui_use_probe()
install_selector_dependency_probe()
install_radial_customizer_probe()
install_selector_base_route_probe()
install_display_list_mutation_probe()
install_equip_menu_probe()

re.on_draw_ui(function()
    if imgui.tree_node("MHWilds AP - Step 16 Mantle Scout [DEBUG]") then
        imgui.text("Passive probes are read-only.")
        imgui.text("Live controller hook: production MantleGuard (scout duplicate disabled)")
        imgui.text("Direct start/end hooks: " .. tostring(extra_hooks_installed.MANTLE_START == true) .. " / " .. tostring(extra_hooks_installed.MANTLE_END == true))
        imgui.text("UI use probe: " .. tostring(extra_hooks_installed.MANTLE_UI_USE == true))
        local equip_hooks = 0
        for _ in pairs(equip_menu_probe.installed) do equip_hooks = equip_hooks + 1 end
        local controller_hooks = 0
        for _ in pairs(equip_menu_probe.controller_installed) do controller_hooks = controller_hooks + 1 end
        imgui.text("Change Equipment mantle probe hooks: " .. tostring(equip_hooks) .. " + controller=" .. tostring(controller_hooks))
        imgui.text("Mantle active-skill candidates: " .. tostring(#equip_menu_probe.active_skill_events))
        imgui.text("Mantle controller events: " .. tostring(#equip_menu_probe.controller_events))
        imgui.text("Equip-type open/decide events: " .. tostring(#equip_menu_probe.equip_type_events))
        imgui.text("Selector dependency events: " .. tostring(#selector_dependency_probe.events))
        imgui.text("Root-flow scout captures submenu lists, _IsNoneFlag, setEquipWork, requestSubMenu and EquipBox transitions.")
        imgui.text("Profile comparator auto-captures Change Equipment open/activation, story/package bits and runtime mantle-found flags.")
        imgui.text("Use one mantle in a hunt/training area too if possible; live hooks are read-only.")
        imgui.text("Radial trace: " .. tostring(radial_dependency_probe.active and "ACTIVE" or "stopped")
            .. " / events=" .. tostring(#radial_dependency_probe.events))
        local current_slot = character_slot_snapshot()
        imgui.text("Character slot probe: " .. character_slot_text(current_slot))
        if imgui.button("Log character slot probe") then
            info("MANTLE_CHARACTER_SLOT " .. character_slot_text(current_slot))
        end
        if imgui.button("RADIAL STATE - Snapshot now") then
            radial_state_snapshot("manual")
        end
        if not radial_dependency_probe.active then
            if imgui.button("RADIAL TRACE - Start") then
                begin_radial_dependency_trace()
            end
        else
            if imgui.button("RADIAL TRACE - Stop") then
                end_radial_dependency_trace("manual_stop")
            end
        end
        imgui.text("The selector is a fixed 45-cell grid: empty black/grey cells still occupy slots.")
        imgui.text("While active: open Customize Radial Menu, open Essential Items, move across several")
        imgui.text("filled AND empty cells, switch away/back once, close the menu, then stop.")
        imgui.text("Trace records each radial cell as grid_batch/grid_slot; slot count never changes (45 fixed cells).")
        imgui.text("The same trace now covers the field Item Bar: GUI020006 / HUD SLIDER_ITEM.")
        imgui.text("For Item Bar testing, leave the trace active, return to gameplay, hold Display Items,")
        imgui.text("scroll left/right across the bottom bar, optionally open Expanded Item Bar, then stop.")
        imgui.text("Current key gate: ItemUtil.isEnableFixItem(408, ...) is traced before the grey tile is populated.")
        imgui.text("EnableFix408 A/B is the priority test; it is runtime-only and writes nothing to the save.")
        imgui.text("Move across filled + grey cells after opening Essential Items.")
        if imgui.button("RADIAL EXP - Checked408 FORCE ON") then
            radial_runtime_experiment.force_checked_408 = true
            info("MANTLE_RADIAL_EXPERIMENT force_checked_408=true save_write=false")
        end
        if imgui.button("RADIAL EXP - Checked408 NORMAL") then
            radial_runtime_experiment.force_checked_408 = false
            info("MANTLE_RADIAL_EXPERIMENT force_checked_408=false save_write=false")
        end
        imgui.text("Checked408 force: " .. tostring(radial_runtime_experiment.force_checked_408))
        if imgui.button("RADIAL EXP - Selectable408 FORCE ON") then
            radial_runtime_experiment.force_selectable_408 = true
            info("MANTLE_RADIAL_EXPERIMENT force_selectable_408=true save_write=false")
        end
        if imgui.button("RADIAL EXP - Selectable408 NORMAL") then
            radial_runtime_experiment.force_selectable_408 = false
            info("MANTLE_RADIAL_EXPERIMENT force_selectable_408=false save_write=false")
        end
        imgui.text("Selectable408 force: " .. tostring(radial_runtime_experiment.force_selectable_408))
        if imgui.button("RADIAL EXP - EnableFix408 FORCE ON") then
            radial_runtime_experiment.force_enablefix_408 = true
            info("MANTLE_RADIAL_EXPERIMENT force_enablefix_408=true save_write=false")
        end
        if imgui.button("RADIAL EXP - EnableFix408 NORMAL") then
            radial_runtime_experiment.force_enablefix_408 = false
            info("MANTLE_RADIAL_EXPERIMENT force_enablefix_408=false save_write=false")
        end
        imgui.text("EnableFix408 force: " .. tostring(radial_runtime_experiment.force_enablefix_408))
        imgui.text("Full query diff: reframework/data/" .. RADIAL_OUTPUT)
        if imgui.button("Scan mantle/save schemas") then
            scan()
        end
        imgui.separator()
        imgui.text("MEGA vanilla unlock differential scanner (READ ONLY)")
        imgui.text("Best result: open Change Equipment before each capture.")
        if imgui.button("MEGA 1/2 - Capture BEFORE Gemma reward") then
            mega_capture_before()
        end
        if imgui.button("MEGA 2/2 - Capture AFTER + build diff") then
            mega_capture_after_and_diff()
        end
        imgui.text("Status: " .. tostring(mega_status))
        imgui.text("Diff: reframework/data/" .. MEGA_DIFF_OUTPUT)
        imgui.separator()
        imgui.text("MANUAL SAVE MUTATION EXPERIMENT - disposable test character only")
        imgui.text("Gemma residual-state candidates from the captured vanilla before/after diff.")
        if imgui.button("Gemma EXP - Snapshot current state") then
            experiment_capture_snapshot()
        end
        if imgui.button("Gemma EXP - Apply dialogue flags only") then
            experiment_apply_group("dialogue")
        end
        if imgui.button("Gemma EXP - Apply FieldArtRelease[7] only") then
            experiment_apply_group("map")
        end
        if imgui.button("Gemma EXP - Apply tutorial 101/120 only") then
            experiment_apply_group("tutorial")
        end
        if imgui.button("Gemma EXP - Apply ALL remaining (no 617/equip)") then
            experiment_apply_group("all")
        end
        if imgui.button("Gemma EXP - Apply EXACT captured Gemma state") then
            experiment_apply_group("exact")
        end
        if imgui.button("Gemma EXP - RESTORE snapshot") then
            experiment_restore_snapshot()
        end
        if imgui.button("Gemma EXP - Log current state") then
            local state = experiment_state()
            gemma_experiment.status = experiment_state_text(state)
            info("MANTLE_GEMMA_EXPERIMENT_STATE " .. gemma_experiment.status)
        end
        imgui.text("Gemma EXP status: " .. tostring(gemma_experiment.status))
        imgui.separator()
        imgui.text("ASKILL mutation test disabled after 0.0.81 crash.")
        imgui.text("0.0.82 traces selector construction passively; just open Change Equipment.")
        imgui.tree_pop()
    end
end)

info("Loaded mantle/save scout; radial + GUI020006 Item Bar trace, ItemUtil.isEnableFixItem(408) A/B probe, Gemma experiment is manual save mutation")
