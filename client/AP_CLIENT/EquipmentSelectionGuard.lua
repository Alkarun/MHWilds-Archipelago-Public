-- Monster Hunter Wilds Archipelago - early equipment selection guard
-- Step 9k: reject over-rarity equipment while GUI080001 is still staging an
-- EquipSet, before the later asynchronous mutation of cHunterCreateInfo.
--
-- Step 9j runtime probing established that setWeaponData/setArmorData receive an
-- app.EquipDef.EquipSet while the player's CreateInfo still contains the old
-- loadout.  This is therefore the first candidate boundary we can safely test.
--
-- This module does NOT write equipment IDs, inventory, save data or CreateInfo.
-- It only returns SKIP_ORIGINAL for a positively identified over-rarity candidate.
-- Unknown candidate data always fails open during development.

local SelectionGuard = {
    Equipment = nil,
    Items = nil,
    Notifications = nil,

    installed = false,
    install_error = nil,
    weapon_hook = nil,
    armor_hook = nil,
    amulet_hook = nil,

    blocked = 0,
    blocked_weapon = 0,
    blocked_armor = 0,
    blocked_amulet = 0,
    unknown_candidates = 0,
    last_reason = nil,
    last_candidate = nil,
    last_unknown_signature = nil,
}

local EQUIP_INDEX = {
    WEAPON = 0,
    HELM = 1,
    BODY = 2,
    ARM = 3,
    WAIST = 4,
    LEG = 5,
    AMULET = 6,
    RESERVE_WEAPON = 7,
}

local ARMOR_SLOT_NAME = {
    [1] = "helm",
    [2] = "body",
    [3] = "arms",
    [4] = "waist",
    [5] = "legs",
}

local function info(message)
    log.info("[MHWildsAP EquipSelectionGuard] " .. tostring(message))
end

local function err(message)
    log.error("[MHWildsAP EquipSelectionGuard] " .. tostring(message))
end

local function quiet(fn)
    local ok, value = pcall(fn)
    if not ok then return nil end
    return value
end

local function managed(arg)
    if arg == nil then return nil end
    return quiet(function() return sdk.to_managed_object(arg) end)
end

local function scalarize(value, depth)
    if value == nil or depth > 4 then return nil end

    local kind = type(value)
    if kind == "number" then return value end
    if kind == "string" then
        local number = tonumber(value)
        if number ~= nil then return number end
        local rank = value:match("RARE(%d+)")
        if rank ~= nil then return tonumber(rank) end
        return nil
    end

    for _, field_name in ipairs({"_Value", "Value", "value__"}) do
        local nested = quiet(function() return value:get_field(field_name) end)
        if nested ~= nil then
            local scalar = scalarize(nested, depth + 1)
            if scalar ~= nil then return scalar end
        end
    end

    -- Rarity enums already use this path successfully in Equipment.lua. Keep it
    -- as a final guarded fallback; arbitrary data-object ToString() is never used.
    local text = quiet(function() return value:call("ToString()") end)
    if text ~= nil then
        local number = tonumber(tostring(text))
        if number ~= nil then return number end
        local rank = tostring(text):match("RARE(%d+)")
        if rank ~= nil then return tonumber(rank) end
    end

    return nil
end

local function field_value(obj, field_name)
    if obj == nil then return nil end
    return quiet(function() return obj:get_field(field_name) end)
end

local function field_number(obj, field_name)
    return scalarize(field_value(obj, field_name), 0)
end

local function method_number(obj, method_names)
    if obj == nil then return nil end
    for _, method_name in ipairs(method_names) do
        local raw = quiet(function() return obj:call(method_name) end)
        local value = scalarize(raw, 0)
        if value ~= nil then return value end
    end
    return nil
end

local function find_method(type_name, signature)
    local td = sdk.find_type_definition(type_name)
    if td == nil then return nil end
    return quiet(function() return td:get_method(signature) end)
end

local function display_rarity_from_raw(raw)
    raw = tonumber(raw)
    if raw == nil then return nil end
    if raw < 0 then return 0 end
    -- WeaponDef.Rare / ArmorDef.Rare expose the zero-based RARE enum. Wilds'
    -- displayed rarity is one higher (RARE0 => R1, RARE7 => R8).
    return raw + 1
end

local function call_display_rarity(method, ...)
    if method == nil then return nil, nil end
    local args = {...}
    local raw = quiet(function() return method:call(nil, table.unpack(args)) end)
    raw = scalarize(raw, 0)
    return display_rarity_from_raw(raw), raw
end

local function get_array_element(array, index)
    if array == nil then return nil end
    local value = quiet(function() return array:get_element(index) end)
    if value ~= nil then return value end
    value = quiet(function() return array[index] end)
    if value ~= nil then return value end
    return quiet(function() return array:get_Item(index) end)
end

local function get_create_info()
    local pm = sdk.get_managed_singleton("app.PlayerManager")
    if pm == nil then return nil end
    local master = quiet(function() return pm:getMasterPlayer() end)
    if master == nil then return nil end
    local holder = quiet(function() return master:get_ContextHolder() end)
    if holder == nil then return nil end
    local hunter = quiet(function() return holder:get_Hunter() end)
    if hunter == nil then return nil end
    return quiet(function() return hunter:get_CreateInfo() end)
end

local function equip_set_index(equip_set)
    return field_number(equip_set, "<EquipIndex>k__BackingField")
        or method_number(equip_set, {"get_EquipIndex()", "get_EquipIndex"})
end

local function cap_weapon()
    if SelectionGuard.Items == nil or type(SelectionGuard.Items.get_weapon_rarity) ~= "function" then
        return nil
    end
    return tonumber(SelectionGuard.Items.get_weapon_rarity())
end

local function cap_armor()
    if SelectionGuard.Items == nil or type(SelectionGuard.Items.get_armor_rarity) ~= "function" then
        return nil
    end
    return tonumber(SelectionGuard.Items.get_armor_rarity())
end

local function cap_talisman()
    if SelectionGuard.Items ~= nil and type(SelectionGuard.Items.get_talisman_rarity) == "function" then
        return tonumber(SelectionGuard.Items.get_talisman_rarity())
    end
    return cap_armor()
end

local function notify_block(reason, key)
    if SelectionGuard.Notifications == nil
        or type(SelectionGuard.Notifications.push) ~= "function" then
        return
    end

    SelectionGuard.Notifications.push(
        "error",
        "EQUIPMENT LOCKED",
        tostring(reason),
        {
            duration = 4.2,
            dedupe_key = "equip_selection:" .. tostring(key or reason),
            dedupe_window = 0.65,
        }
    )
end

local function record_unknown(kind, equip_index, detail)
    local signature = table.concat({
        tostring(kind), tostring(equip_index), tostring(detail or "-")
    }, "|")
    if signature == SelectionGuard.last_unknown_signature then return end

    SelectionGuard.last_unknown_signature = signature
    SelectionGuard.unknown_candidates = SelectionGuard.unknown_candidates + 1
    info(string.format(
        "EQUIPMENT_SELECTION_UNKNOWN count=%d kind=%s equip_index=%s detail=%s fail_open=true",
        SelectionGuard.unknown_candidates,
        tostring(kind),
        tostring(equip_index),
        tostring(detail or "-")
    ))
end

local function record_block(kind, equip_index, reason, candidate)
    SelectionGuard.blocked = SelectionGuard.blocked + 1
    if kind == "weapon" then SelectionGuard.blocked_weapon = SelectionGuard.blocked_weapon + 1 end
    if kind == "armor" then SelectionGuard.blocked_armor = SelectionGuard.blocked_armor + 1 end
    if kind == "amulet" then SelectionGuard.blocked_amulet = SelectionGuard.blocked_amulet + 1 end

    SelectionGuard.last_reason = reason
    SelectionGuard.last_candidate = candidate

    info(string.format(
        "EQUIPMENT_SELECTION_BLOCKED count=%d kind=%s equip_index=%s reason=%s",
        SelectionGuard.blocked,
        tostring(kind),
        tostring(equip_index),
        tostring(reason)
    ))
    notify_block(reason, kind .. ":" .. tostring(equip_index) .. ":" .. tostring(reason))
end

local function is_armed()
    return SelectionGuard.Equipment ~= nil
        and type(SelectionGuard.Equipment.is_armed) == "function"
        and SelectionGuard.Equipment.is_armed()
end

local function current_weapon_identity(equip_index)
    local ci = get_create_info()
    if ci == nil then return nil, nil end
    if equip_index == EQUIP_INDEX.RESERVE_WEAPON then
        return field_number(ci, "_ReserveWpType"), field_number(ci, "_ReserveWpID")
    end
    return field_number(ci, "_WpType"), field_number(ci, "_WpID")
end

local function current_armor_series(equip_index)
    if equip_index < EQUIP_INDEX.HELM or equip_index > EQUIP_INDEX.LEG then return nil end
    local ci = get_create_info()
    if ci == nil then return nil end
    local array = field_value(ci, "_ArmorSeriesID")
    return scalarize(get_array_element(array, equip_index - 1), 0)
end

local function weapon_candidate(equip_set)
    local data = field_value(equip_set, "<WeaponData>k__BackingField")
    if data == nil then return nil, "WeaponData missing" end

    local weapon_type = field_number(data, "_Type")
        or method_number(data, {"get_Type()", "get_Type"})
    local weapon_id = field_number(data, "_Index")
        or method_number(data, {"get_Index()", "get_Index"})

    if weapon_type == nil or weapon_id == nil then
        return {
            type = weapon_type,
            id = weapon_id,
            rarity = nil,
        }, "WeaponData _Type/_Index unresolved"
    end

    local rare_method = find_method(
        "app.WeaponDef",
        "Rare(app.WeaponDef.TYPE, System.Int32)"
    )
    local rarity, raw_rarity = call_display_rarity(rare_method, weapon_type, weapon_id)
    return {
        type = weapon_type,
        id = weapon_id,
        rarity = rarity,
        raw_rarity = raw_rarity,
    }, rarity == nil and "WeaponDef.Rare unresolved" or nil
end

local function armor_candidate(equip_set)
    local data = field_value(equip_set, "<ArmorData>k__BackingField")
    if data == nil then return nil, "ArmorData missing" end

    local series = field_number(data, "_Series")
        or method_number(data, {"get_Series()", "get_Series"})
    if series == nil then
        return { series = nil, rarity = nil }, "ArmorData _Series unresolved"
    end

    local rare_method = find_method("app.ArmorDef", "Rare(app.ArmorDef.SERIES)")
    local rarity, raw_rarity = call_display_rarity(rare_method, series)
    return {
        series = series,
        rarity = rarity,
        raw_rarity = raw_rarity,
    }, rarity == nil and "ArmorDef.Rare unresolved" or nil
end

local function amulet_candidate(equip_set)
    local data = field_value(equip_set, "<AmuletData>k__BackingField")
    if data == nil then return nil, "AmuletData missing" end

    local index = field_number(data, "_Index")
        or method_number(data, {"get_Index()", "get_Index"})
    local raw_rarity = field_number(data, "_Rare")
        or field_number(data, "_Rarity")
        or method_number(data, {"get_Rare()", "get_Rare", "get_Rarity()", "get_Rarity"})

    return {
        index = index,
        rarity = display_rarity_from_raw(raw_rarity),
        raw_rarity = raw_rarity,
    }, raw_rarity == nil and "AmuletData rarity unresolved" or nil
end

local function should_block_weapon(equip_set)
    local equip_index = equip_set_index(equip_set)
    if equip_index ~= EQUIP_INDEX.WEAPON and equip_index ~= EQUIP_INDEX.RESERVE_WEAPON then
        return false, nil
    end

    local allowed = cap_weapon()
    if allowed == nil then
        record_unknown("weapon", equip_index, "weapon AP cap unavailable")
        return false, nil
    end

    local candidate, problem = weapon_candidate(equip_set)
    if candidate == nil or candidate.rarity == nil then
        record_unknown("weapon", equip_index, problem)
        return false, nil
    end

    local label = equip_index == EQUIP_INDEX.RESERVE_WEAPON and "reserve weapon" or "weapon"
    info(string.format(
        "EQUIPMENT_SELECTION_CANDIDATE kind=weapon equip_index=%d type=%s id=%s raw=R%s display=R%s unlocked=R%s",
        equip_index,
        tostring(candidate.type),
        tostring(candidate.id),
        tostring(candidate.raw_rarity),
        tostring(candidate.rarity),
        tostring(allowed)
    ))

    if candidate.rarity <= allowed then return false, nil end

    -- If an old/non-fresh save already entered the menu with forbidden gear,
    -- never prevent that existing item from being rendered; the user must still
    -- be able to select a legal downgrade. Only reject a different candidate.
    local current_type, current_id = current_weapon_identity(equip_index)
    if current_type == candidate.type and current_id == candidate.id then
        info("EQUIPMENT_SELECTION_EXISTING_OVER_CAP allowed_for_recovery=true kind=" .. label)
        return false, nil
    end

    local reason = string.format(
        "%s R%d > unlocked R%d",
        label, candidate.rarity, allowed
    )
    record_block("weapon", equip_index, reason, candidate)
    return true, reason
end

local function should_block_armor(equip_set)
    local equip_index = equip_set_index(equip_set)
    if equip_index == nil or equip_index < EQUIP_INDEX.HELM or equip_index > EQUIP_INDEX.LEG then
        return false, nil
    end

    local allowed = cap_armor()
    if allowed == nil then
        record_unknown("armor", equip_index, "armor AP cap unavailable")
        return false, nil
    end

    local candidate, problem = armor_candidate(equip_set)
    if candidate == nil or candidate.rarity == nil then
        record_unknown("armor", equip_index, problem)
        return false, nil
    end

    local label = ARMOR_SLOT_NAME[equip_index] or "armor"
    info(string.format(
        "EQUIPMENT_SELECTION_CANDIDATE kind=armor equip_index=%d series=%s raw=R%s display=R%s unlocked=R%s",
        equip_index,
        tostring(candidate.series),
        tostring(candidate.raw_rarity),
        tostring(candidate.rarity),
        tostring(allowed)
    ))

    if candidate.rarity <= allowed then return false, nil end

    local current_series = current_armor_series(equip_index)
    if current_series == candidate.series then
        info("EQUIPMENT_SELECTION_EXISTING_OVER_CAP allowed_for_recovery=true kind=" .. label)
        return false, nil
    end

    local reason = string.format(
        "%s R%d > unlocked R%d",
        label, candidate.rarity, allowed
    )
    record_block("armor", equip_index, reason, candidate)
    return true, reason
end

local function should_block_amulet(equip_set)
    local equip_index = equip_set_index(equip_set)
    if equip_index ~= EQUIP_INDEX.AMULET then return false, nil end

    local allowed = cap_talisman()
    if allowed == nil then
        record_unknown("amulet", equip_index, "talisman AP cap unavailable")
        return false, nil
    end

    local candidate, problem = amulet_candidate(equip_set)
    if candidate == nil or candidate.rarity == nil then
        record_unknown("amulet", equip_index, problem)
        return false, nil
    end

    info(string.format(
        "EQUIPMENT_SELECTION_CANDIDATE kind=amulet equip_index=%d id=%s raw=R%s display=R%s unlocked=R%s",
        equip_index,
        tostring(candidate.index),
        tostring(candidate.raw_rarity),
        tostring(candidate.rarity),
        tostring(allowed)
    ))

    if candidate.rarity <= allowed then return false, nil end

    local reason = string.format(
        "talisman R%d > unlocked R%d",
        candidate.rarity, allowed
    )
    record_block("amulet", equip_index, reason, candidate)
    return true, reason
end

local function install_candidate_hook(signature, label, evaluator)
    local method = find_method("app.GUI080001", signature)
    if method == nil then
        err("EQUIPMENT_SELECTION_HOOK_MISSING method=app.GUI080001." .. signature)
        return nil
    end

    sdk.hook(method, function(args)
        local result = sdk.PreHookResult.CALL_ORIGINAL
        local ok, hook_error = pcall(function()
            if not is_armed() then return end

            local gui = managed(args[2])
            local change_type = field_number(gui, "_EquipChangeType")
            if change_type ~= nil and change_type ~= 0 then return end

            local equip_set = managed(args[3])
            if equip_set == nil then
                record_unknown(label, nil, "EquipSet unavailable")
                return
            end

            local block = evaluator(equip_set)
            if block == true then
                result = sdk.PreHookResult.SKIP_ORIGINAL
            end
        end)

        if not ok then
            err("equipment selection " .. tostring(label) .. " hook: " .. tostring(hook_error))
        end
        return result
    end, nil)

    info("EQUIPMENT_SELECTION_HOOK_INSTALLED method=app.GUI080001." .. signature)
    return method
end

function SelectionGuard.install(equipment_module, items_module, notifications_module)
    if SelectionGuard.installed then return true end

    if type(equipment_module) ~= "table" or type(equipment_module.is_armed) ~= "function" then
        SelectionGuard.install_error = "Equipment.is_armed unavailable"
        err("EQUIPMENT_SELECTION_GUARD_NOT_INSTALLED: " .. SelectionGuard.install_error)
        return false
    end
    if type(items_module) ~= "table" then
        SelectionGuard.install_error = "Items module unavailable"
        err("EQUIPMENT_SELECTION_GUARD_NOT_INSTALLED: " .. SelectionGuard.install_error)
        return false
    end

    SelectionGuard.Equipment = equipment_module
    SelectionGuard.Items = items_module
    SelectionGuard.Notifications = notifications_module

    SelectionGuard.weapon_hook = install_candidate_hook(
        "setWeaponData(app.EquipDef.EquipSet, System.Boolean)",
        "weapon",
        should_block_weapon
    )
    SelectionGuard.armor_hook = install_candidate_hook(
        "setArmorData(app.EquipDef.EquipSet, System.Boolean)",
        "armor",
        should_block_armor
    )
    SelectionGuard.amulet_hook = install_candidate_hook(
        "setAmuletData(app.EquipDef.EquipSet, System.Boolean)",
        "amulet",
        should_block_amulet
    )

    if SelectionGuard.weapon_hook == nil or SelectionGuard.armor_hook == nil then
        SelectionGuard.install_error = "required candidate hook missing"
        err("EQUIPMENT_SELECTION_GUARD_PARTIAL: " .. SelectionGuard.install_error)
        return false
    end

    SelectionGuard.installed = true
    SelectionGuard.install_error = nil
    info(string.format(
        "EQUIPMENT_SELECTION_GUARD_INSTALLED weapon=true armor=true amulet=%s hard_gate=experimental",
        tostring(SelectionGuard.amulet_hook ~= nil)
    ))
    return true
end

function SelectionGuard.draw_ui()
    imgui.text(
        "Equipment selection guard: "
        .. (SelectionGuard.installed and "installed (experimental hard gate)" or "not installed")
    )
    imgui.text("Blocked equipment selections: " .. tostring(SelectionGuard.blocked))
    imgui.text(string.format(
        "Blocked: weapon=%d armor=%d talisman=%d",
        SelectionGuard.blocked_weapon,
        SelectionGuard.blocked_armor,
        SelectionGuard.blocked_amulet
    ))
    imgui.text("Unknown candidate reads (fail-open): " .. tostring(SelectionGuard.unknown_candidates))
    if SelectionGuard.last_reason ~= nil then
        imgui.text("Last blocked selection: " .. tostring(SelectionGuard.last_reason))
    end
    if SelectionGuard.install_error ~= nil then
        imgui.text("Selection guard error: " .. tostring(SelectionGuard.install_error))
    end
end

return SelectionGuard
