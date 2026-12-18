-- Monster Hunter Wilds Archipelago - native equipment rarity enforcement
-- Step 9q: use Wilds' own rarity helpers and convert zero-based rarity enums to
-- the player-facing R1..R8 scale used by Archipelago.
--
-- Important distinction:
--   * WeaponDef.Rare / EquipUtil.getRare return zero-based rarity enums
--     (RARE0 == displayed R1, RARE7 == displayed R8).
--   * ArmorData._Series is SERIES_Serializable and MUST NOT be passed directly
--     to ArmorDef.Rare(app.ArmorDef.SERIES).
--   * Current armor rarity is therefore read through
--     EquipUtil.getRare(app.user_data.ArmorData.cData), which also covers
--     special/event armor independently of smithy sort order.
--
-- This module never mutates, deletes or downgrades equipment/save data.

local Equipment = {
    AP = nil,
    Items = nil,
    armed = false,
    frame = 0,
    refresh_interval = 30,

    weapon_rare_method = nil,
    current_armor_datas_method = nil,
    armor_data_rare_method = nil,
    amulet_data_method = nil,
    amulet_data_method_uses_index = nil,

    reserve_swap_guard_installed = false,
    reserve_swap_guard_error = nil,
    reserve_swap_blocks = 0,

    state = {
        status = "NOT_ARMED",
        known = false,
        weapon = nil,
        reserve_weapon = nil,
        armor = {},
        talisman = nil,
        violations = {},
        last_reason = nil,
    },
    last_log_signature = nil,
}

local PREFIX = "[MHWildsAP EquipmentNative] "

local SERIALIZED_RARITY_TO_DISPLAY = {
    [18] = 1,
    [17] = 2,
    [16] = 3,
    [15] = 4,
    [14] = 5,
    [13] = 6,
    [12] = 7,
    [11] = 8,
}

local ARMOR_SLOTS = {"helm", "body", "arms", "waist", "legs"}

local function info(message)
    log.info(PREFIX .. tostring(message))
end

local function err(message)
    log.error(PREFIX .. tostring(message))
end

local function quiet(fn)
    local ok, value = pcall(fn)
    if not ok then return nil end
    return value
end

local function scalarize(value, depth)
    if value == nil or depth > 3 then return nil end
    local kind = type(value)
    if kind == "number" then return value end
    if kind == "string" then return tonumber(value) end

    for _, field_name in ipairs({"_Value", "Value", "value__"}) do
        local nested = quiet(function() return value:get_field(field_name) end)
        if nested ~= nil then
            local scalar = scalarize(nested, depth + 1)
            if scalar ~= nil then return scalar end
        end
    end
    return nil
end

local function field_number(obj, field_name)
    if obj == nil then return nil end
    return scalarize(quiet(function() return obj:get_field(field_name) end), 0)
end

local function method_number(obj, method_name)
    if obj == nil then return nil end
    return scalarize(quiet(function() return obj:call(method_name) end), 0)
end

local function get_array_element(array, index)
    if array == nil then return nil end
    local value = quiet(function() return array:get_element(index) end)
    if value ~= nil then return value end
    value = quiet(function() return array[index] end)
    if value ~= nil then return value end
    return quiet(function() return array:get_Item(index) end)
end

local function find_method(type_name, signature)
    local td = sdk.find_type_definition(type_name)
    if td == nil then return nil end
    return quiet(function() return td:get_method(signature) end)
end

local function display_from_internal(raw)
    raw = tonumber(raw)
    if raw == nil or raw < 0 or raw > 11 then return nil end
    return raw + 1
end

local function display_from_serialized(raw)
    if raw == nil then return nil end
    return SERIALIZED_RARITY_TO_DISPLAY[tonumber(raw)]
end

local function resolve_methods()
    if Equipment.weapon_rare_method == nil then
        Equipment.weapon_rare_method = find_method(
            "app.WeaponDef",
            "Rare(app.WeaponDef.TYPE, System.Int32)"
        )
    end

    if Equipment.current_armor_datas_method == nil then
        Equipment.current_armor_datas_method = find_method(
            "app.EquipUtil",
            "getEquipCurrentArmorDatas()"
        )
    end

    if Equipment.armor_data_rare_method == nil then
        Equipment.armor_data_rare_method = find_method(
            "app.EquipUtil",
            "getRare(app.user_data.ArmorData.cData)"
        )
    end

    if Equipment.amulet_data_method == nil then
        local indexed = find_method(
            "app.EquipUtil",
            "getEquipCurrentAmuletData(System.Int32)"
        )
        if indexed ~= nil then
            Equipment.amulet_data_method = indexed
            Equipment.amulet_data_method_uses_index = true
        else
            Equipment.amulet_data_method = find_method(
                "app.EquipUtil",
                "getEquipCurrentAmuletData()"
            )
            Equipment.amulet_data_method_uses_index = false
        end
    end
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

local function call_static(method, ...)
    if method == nil then return nil end
    local args = {...}
    return quiet(function() return method:call(nil, table.unpack(args)) end)
end

local function call_static_number(method, ...)
    return scalarize(call_static(method, ...), 0)
end

local function violation_text(state)
    if type(state.violations) ~= "table" or #state.violations == 0 then return nil end
    return table.concat(state.violations, "; ")
end

local function read_weapon(create_info, type_field, id_field, label, allowed)
    local weapon_type = field_number(create_info, type_field)
    local weapon_id = field_number(create_info, id_field)
    local raw = nil
    local rarity = nil
    local known = false

    if weapon_type ~= nil and weapon_type < 0 then
        rarity = 0
        known = true
    elseif weapon_type ~= nil and weapon_id ~= nil then
        raw = call_static_number(Equipment.weapon_rare_method, weapon_type, weapon_id)
        rarity = display_from_internal(raw)
        known = rarity ~= nil
    end

    return {
        label = label,
        type = weapon_type,
        id = weapon_id,
        raw_rarity = raw,
        rarity = rarity,
        allowed = allowed,
        known = known,
        source = "WeaponDef.Rare+1",
    }
end

local function current_armor_series(create_info, slot_index)
    if create_info == nil then return nil end
    local array = quiet(function() return create_info:get_field("_ArmorSeriesID") end)
    return scalarize(get_array_element(array, slot_index), 0)
end

local function read_current_armor(create_info, allowed)
    local entries = {}
    local all_known = true
    local datas = call_static(Equipment.current_armor_datas_method)

    for i = 0, 4 do
        local data = get_array_element(datas, i)
        local create_series = current_armor_series(create_info, i)
        local serialized_series = field_number(data, "_Series")
        local data_index = field_number(data, "_Index")
        local raw = nil
        local rarity = nil
        local known = false

        if data ~= nil then
            raw = call_static_number(Equipment.armor_data_rare_method, data)
            rarity = display_from_internal(raw)
            known = rarity ~= nil
        elseif create_series == 0 then
            rarity = 0
            known = true
        end

        if not known then all_known = false end
        entries[#entries + 1] = {
            slot = ARMOR_SLOTS[i + 1],
            data_index = data_index,
            series = serialized_series,
            create_series = create_series,
            raw_rarity = raw,
            rarity = rarity,
            allowed = allowed,
            known = known,
            source = data ~= nil and "EquipUtil.getRare(ArmorData)+1" or "none",
        }
    end

    return entries, all_known
end

local function explicit_talisman_rarity(data)
    if data == nil then return nil, nil, nil end
    for _, field_name in ipairs({"_Rare", "_Rarity", "Rare", "Rarity"}) do
        local raw = field_number(data, field_name)
        if raw ~= nil then
            return display_from_serialized(raw) or display_from_internal(raw), raw, "field:" .. field_name
        end
    end
    for _, method_name in ipairs({"get_Rare", "get_Rarity"}) do
        local raw = method_number(data, method_name)
        if raw ~= nil then
            return display_from_serialized(raw) or display_from_internal(raw), raw, "method:" .. method_name
        end
    end
    return nil, nil, nil
end

local function read_talisman(create_info, allowed)
    local talisman_type = field_number(create_info, "_AmuletType")
    local talisman_level = field_number(create_info, "_AmuletLevel")

    if talisman_type ~= nil and talisman_type < 0 then
        return {
            type = talisman_type,
            level = talisman_level,
            rarity = 0,
            raw_rarity = nil,
            allowed = allowed,
            known = true,
            source = "none",
        }
    end

    local data = nil
    if Equipment.amulet_data_method ~= nil then
        if Equipment.amulet_data_method_uses_index then
            data = call_static(Equipment.amulet_data_method, 0)
        else
            data = call_static(Equipment.amulet_data_method)
        end
    end

    local rarity, raw, source = explicit_talisman_rarity(data)
    return {
        type = talisman_type,
        level = talisman_level,
        rarity = rarity,
        raw_rarity = raw,
        allowed = allowed,
        known = talisman_type ~= nil and rarity ~= nil,
        source = source or "unresolved",
    }
end

local function log_if_changed()
    local weapon = Equipment.state.weapon or {}
    local reserve = Equipment.state.reserve_weapon or {}
    local talisman = Equipment.state.talisman or {}
    local armor_parts = {}
    for _, entry in ipairs(Equipment.state.armor or {}) do
        armor_parts[#armor_parts + 1] = string.format(
            "%s:R%s(raw=%s)",
            tostring(entry.slot), tostring(entry.rarity or "?"), tostring(entry.raw_rarity or "?")
        )
    end

    local signature = table.concat({
        tostring(Equipment.armed),
        tostring(Equipment.state.status),
        tostring(weapon.type), tostring(weapon.id), tostring(weapon.rarity),
        tostring(reserve.type), tostring(reserve.id), tostring(reserve.rarity),
        table.concat(armor_parts, ","),
        tostring(talisman.type), tostring(talisman.level), tostring(talisman.rarity),
        tostring(Equipment.state.last_reason),
    }, "|")
    if signature == Equipment.last_log_signature then return end
    Equipment.last_log_signature = signature

    info(string.format(
        "EQUIPMENT_STATE status=%s main=R%s(raw=%s)/R%s reserve=R%s(raw=%s)/R%s armor=[%s] armor_cap=R%s talisman=R%s/unrestricted source=%s reason=%s",
        tostring(Equipment.state.status),
        tostring(weapon.rarity or "?"), tostring(weapon.raw_rarity or "?"), tostring(weapon.allowed or "?"),
        tostring(reserve.rarity or "?"), tostring(reserve.raw_rarity or "?"), tostring(reserve.allowed or "?"),
        table.concat(armor_parts, " "), tostring(Equipment.state.armor_allowed or "?"),
        tostring(talisman.rarity or "?"),
        tostring(talisman.source or "-"), tostring(Equipment.state.last_reason or "-")
    ))
end

function Equipment.refresh()
    if not Equipment.armed then
        Equipment.state = {
            status = "NOT_ARMED", known = false, weapon = nil, reserve_weapon = nil,
            armor = {}, talisman = nil, violations = {}, last_reason = nil,
        }
        log_if_changed()
        return Equipment.state
    end

    resolve_methods()

    local weapon_allowed = Equipment.Items and Equipment.Items.get_weapon_rarity
        and tonumber(Equipment.Items.get_weapon_rarity()) or nil
    local armor_allowed = Equipment.Items and Equipment.Items.get_armor_rarity
        and tonumber(Equipment.Items.get_armor_rarity()) or nil
    -- Design decision: all talismans remain vanilla/unrestricted. Progressive
    -- Armor Rarity controls actual armor pieces only, never talisman equipment,
    -- quest joining or equipment-menu closure. The old slot_data talisman
    -- field remains accepted for older 0.0.24 seeds but is not enforced.
    local state = {
        status = "UNKNOWN", known = false, weapon = nil, reserve_weapon = nil,
        armor = {}, talisman = nil, violations = {},
        weapon_allowed = weapon_allowed, armor_allowed = armor_allowed,
        talisman_allowed = nil, last_reason = nil,
    }

    if weapon_allowed == nil or armor_allowed == nil then
        state.last_reason = "AP rarity state unavailable"
        Equipment.state = state
        log_if_changed()
        return state
    end

    if Equipment.weapon_rare_method == nil
        or Equipment.current_armor_datas_method == nil
        or Equipment.armor_data_rare_method == nil then
        state.last_reason = "Wilds native rarity helpers unavailable"
        Equipment.state = state
        log_if_changed()
        return state
    end

    local create_info = get_create_info()
    if create_info == nil then
        state.last_reason = "player equipment unavailable"
        Equipment.state = state
        log_if_changed()
        return state
    end

    state.weapon = read_weapon(create_info, "_WpType", "_WpID", "main weapon", weapon_allowed)
    state.reserve_weapon = read_weapon(create_info, "_ReserveWpType", "_ReserveWpID", "reserve weapon", weapon_allowed)

    if not state.weapon.known then
        state.last_reason = "main weapon rarity unavailable"
    elseif state.weapon.rarity > weapon_allowed then
        state.violations[#state.violations + 1] = string.format(
            "weapon R%d > unlocked R%d", state.weapon.rarity, weapon_allowed)
    end

    if not state.reserve_weapon.known then
        state.last_reason = state.last_reason or "reserve weapon rarity unavailable"
    elseif state.reserve_weapon.rarity > weapon_allowed then
        state.violations[#state.violations + 1] = string.format(
            "reserve weapon R%d > unlocked R%d", state.reserve_weapon.rarity, weapon_allowed)
    end

    local armor_known = nil
    state.armor, armor_known = read_current_armor(create_info, armor_allowed)
    for _, entry in ipairs(state.armor) do
        if entry.known and entry.rarity > armor_allowed then
            state.violations[#state.violations + 1] = string.format(
                "%s R%d > unlocked R%d", entry.slot, entry.rarity, armor_allowed
            )
        end
    end
    if not armor_known then
        state.last_reason = state.last_reason or "one or more armor rarities unavailable"
    end

    -- Preserve the diagnostic read, but do not add a talisman violation.
    state.talisman = read_talisman(create_info, nil)

    state.known = state.weapon.known
        and state.reserve_weapon.known
        and armor_known

    if #state.violations > 0 then
        state.status = "BLOCKED"
        state.last_reason = violation_text(state)
    elseif state.known then
        state.status = "OK"
        state.last_reason = nil
    else
        state.status = "UNKNOWN"
        state.last_reason = state.last_reason or "one or more weapon/armor rarities unavailable"
    end

    Equipment.state = state
    log_if_changed()
    return state
end

function Equipment.initialize(ap_core, items_module)
    Equipment.AP = ap_core
    Equipment.Items = items_module
    resolve_methods()
    ap_core.add_slot_connected_handler(function(_slot_data)
        Equipment.armed = true
        Equipment.refresh()
        info("EQUIPMENT_LOCK_ARMED native_display_rarity=true talismans_unrestricted=true")
    end)
end

function Equipment.update()
    Equipment.frame = Equipment.frame + 1
    if Equipment.frame < Equipment.refresh_interval then return end
    Equipment.frame = 0
    Equipment.refresh()
end

function Equipment.can_accept_quest()
    if not Equipment.armed then return true, "not armed" end
    local state = Equipment.refresh()
    if state.status == "BLOCKED" then
        return false, state.last_reason or "equipment rarity locked"
    end
    if state.status == "UNKNOWN" then return true, "equipment state unknown" end
    return true, nil
end

function Equipment.can_close_equipment_menu()
    if not Equipment.armed then return true, "not armed" end
    local state = Equipment.refresh()
    if state.status == "BLOCKED" then
        return false, state.last_reason or "equipment rarity locked"
    end
    return true, state.status == "UNKNOWN" and "equipment state unknown" or nil
end

function Equipment.can_swap_to_reserve()
    if not Equipment.armed then return true, "not armed" end
    local state = Equipment.refresh()
    local reserve = state.reserve_weapon
    if reserve == nil or not reserve.known then return true, "reserve weapon rarity unknown" end
    if reserve.rarity > (state.weapon_allowed or reserve.allowed or 99) then
        return false, string.format(
            "reserve weapon R%d > unlocked R%d",
            reserve.rarity, state.weapon_allowed or reserve.allowed
        )
    end
    return true, nil
end

function Equipment.install_reserve_swap_guard()
    if Equipment.reserve_swap_guard_installed then return true end
    local method = find_method("app.cPlayerManageControl", "onChangeWeaponFromReserve()")
    if method == nil then
        Equipment.reserve_swap_guard_error = "app.cPlayerManageControl.onChangeWeaponFromReserve() unavailable"
        err("RESERVE_WEAPON_SWAP_GUARD_NOT_INSTALLED: " .. Equipment.reserve_swap_guard_error)
        return false
    end

    sdk.hook(method, function(_args)
        local result = sdk.PreHookResult.CALL_ORIGINAL
        local ok, hook_error = pcall(function()
            if not Equipment.armed then return end
            local allowed, reason = Equipment.can_swap_to_reserve()
            if not allowed then
                Equipment.reserve_swap_blocks = Equipment.reserve_swap_blocks + 1
                info(string.format(
                    "RESERVE_WEAPON_SWAP_BLOCKED count=%d reason=%s",
                    Equipment.reserve_swap_blocks, tostring(reason or "reserve weapon rarity locked")
                ))
                result = sdk.PreHookResult.SKIP_ORIGINAL
            end
        end)
        if not ok then err("reserve weapon swap hook: " .. tostring(hook_error)) end
        return result
    end, nil)

    Equipment.reserve_swap_guard_installed = true
    Equipment.reserve_swap_guard_error = nil
    info("RESERVE_WEAPON_SWAP_GUARD_INSTALLED method=app.cPlayerManageControl.onChangeWeaponFromReserve()")
    return true
end

function Equipment.is_armed()
    return Equipment.armed
end

function Equipment.draw_ui()
    local state = Equipment.state or {}
    imgui.text("Equipment rarity lock: " .. tostring(state.status or "UNKNOWN"))
    imgui.text("Native display-rarity conversion: enabled")
    imgui.text("Equipment lock armed: " .. tostring(Equipment.armed))
    imgui.text("Reserve weapon swap guard: " .. (Equipment.reserve_swap_guard_installed and "installed" or "not installed"))
    imgui.text("Blocked reserve swaps: " .. tostring(Equipment.reserve_swap_blocks))
    if Equipment.reserve_swap_guard_error ~= nil then
        imgui.text("Reserve swap guard error: " .. tostring(Equipment.reserve_swap_guard_error))
    end
    if not Equipment.armed then return end

    local weapon = state.weapon or {}
    local reserve = state.reserve_weapon or {}
    imgui.text(string.format(
        "Main weapon: R%s (raw=%s) / unlocked R%s",
        tostring(weapon.rarity or "?"), tostring(weapon.raw_rarity or "?"),
        tostring(weapon.allowed or state.weapon_allowed or "?")
    ))
    imgui.text(string.format(
        "Reserve weapon: R%s (raw=%s) / unlocked R%s",
        tostring(reserve.rarity or "?"), tostring(reserve.raw_rarity or "?"),
        tostring(reserve.allowed or state.weapon_allowed or "?")
    ))

    local parts = {}
    for _, entry in ipairs(state.armor or {}) do
        parts[#parts + 1] = string.format(
            "%s=R%s(raw=%s,series=%s)",
            tostring(entry.slot), tostring(entry.rarity or "?"),
            tostring(entry.raw_rarity or "?"), tostring(entry.series or "?")
        )
    end
    if #parts > 0 then imgui.text("Current armor: " .. table.concat(parts, " ")) end
    imgui.text("Armor rarity unlocked: R" .. tostring(state.armor_allowed or "?"))

    local talisman = state.talisman or {}
    imgui.text(string.format(
        "Talisman: type=%s level=%s rarity=R%s raw=%s / unlocked R%s (%s)",
        tostring(talisman.type or "?"), tostring(talisman.level or "?"),
        tostring(talisman.rarity or "?"), tostring(talisman.raw_rarity or "?"),
        tostring(talisman.allowed or state.talisman_allowed or "?"),
        tostring(talisman.source or "unresolved")
    ))

    if state.last_reason ~= nil then
        imgui.text("Equipment lock reason: " .. tostring(state.last_reason))
    end
end

return Equipment
