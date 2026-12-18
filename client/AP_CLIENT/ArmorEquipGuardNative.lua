-- Monster Hunter Wilds Archipelago - native armor confirmation guard (talismans vanilla)
-- Step 9q: classify armor candidates with EquipUtil.getRare(ArmorData.cData).
--
-- ArmorData._Series is app.ArmorDef.SERIES_Serializable. Its integer token is
-- not an app.ArmorDef.SERIES enum value and must never be passed directly to
-- ArmorDef.Rare. Wilds already exposes the correct conversion path through
-- EquipUtil.getRare(app.user_data.ArmorData.cData), so this guard uses it first.
-- Smithy sort order is irrelevant; event/special armor is classified from its
-- own ArmorData record.
--
-- The hard transaction boundary remains GUI080001EquipBoxController.plBoxDecide().
-- This module never mutates equipment/save data. Unknown rarity fails open.

local Guard = {
    Equipment = nil,
    Items = nil,
    Notifications = nil,
    installed = false,
    armor_hover_installed = false,
    amulet_hover_installed = false,
    confirm_installed = false,
    frame = 0,
    armor_hovered = nil,
    talisman_hovered = nil,
    armor_blocked = 0,
    talisman_blocked = 0,
    last_error = nil,
    armor_data_rare_method = nil,
}

local PREFIX = "[MHWildsAP ArmorEquipGuardNative] "
-- A five-second hover timeout produced continuous false rejects while a
-- menu remained open. Keep a bounded 30-second guard against changed data,
-- but do not treat normal menu dwell as an invalid selection.
local MAX_HOVER_AGE_FRAMES = 1800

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

local ARMOR_SLOT_LABEL = {
    [1] = "helm",
    [2] = "body",
    [3] = "arms",
    [4] = "waist",
    [5] = "legs",
}

local function info(message)
    log.info(PREFIX .. tostring(message))
end

local function err(message)
    Guard.last_error = tostring(message)
    log.error(PREFIX .. tostring(message))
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
    if value == nil or depth > 3 then return nil end
    if type(value) == "number" then return value end
    if type(value) == "string" then return tonumber(value) end

    for _, field_name in ipairs({"_Value", "Value", "value__"}) do
        local nested = quiet(function() return value:get_field(field_name) end)
        if nested ~= nil then
            local result = scalarize(nested, depth + 1)
            if result ~= nil then return result end
        end
    end
    return nil
end

local function field_number(obj, name)
    if obj == nil then return nil end
    return scalarize(quiet(function() return obj:get_field(name) end), 0)
end

local function method_number(obj, names)
    if obj == nil then return nil end
    for _, name in ipairs(names) do
        local value = scalarize(quiet(function() return obj:call(name) end), 0)
        if value ~= nil then return value end
    end
    return nil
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

local function equip_index(equip_set)
    return field_number(equip_set, "<EquipIndex>k__BackingField")
        or method_number(equip_set, {"get_EquipIndex()", "get_EquipIndex"})
end

local function selection_equip_index(controller)
    return method_number(controller, {"get__SelectEquipIndex()", "get__SelectEquipIndex"})
end

local function native_armor_rarity(data)
    if data == nil or Guard.armor_data_rare_method == nil then return nil, nil, nil end
    local raw = scalarize(quiet(function()
        return Guard.armor_data_rare_method:call(nil, data)
    end), 0)
    local display = display_from_internal(raw)
    if display == nil then return nil, raw, "EquipUtil.getRare:invalid" end
    return display, raw, "EquipUtil.getRare(ArmorData)+1"
end

local function fallback_direct_armor_rarity(data)
    if data == nil then return nil, nil, nil end
    local raw = field_number(data, "_Rare")
        or method_number(data, {"get_Rare()", "get_Rare", "get_Rarity()", "get_Rarity"})
    if raw == nil then return nil, nil, nil end

    local display = display_from_serialized(raw)
    if display ~= nil then return display, raw, "ArmorData._Rare:serialized" end
    display = display_from_internal(raw)
    if display ~= nil then return display, raw, "ArmorData._Rare:enum+1" end
    return nil, raw, "ArmorData._Rare:unknown"
end

local function armor_candidate_text(candidate)
    candidate = candidate or Guard.armor_hovered
    if candidate == nil then return "candidate=none" end
    return string.format(
        "equip_index=%s slot=%s data_index=%s series_token=%s raw=%s display=R%s source=%s",
        tostring(candidate.equip_index), tostring(candidate.slot or "?"),
        tostring(candidate.data_index), tostring(candidate.series_token),
        tostring(candidate.raw_rarity), tostring(candidate.display_rarity or "?"),
        tostring(candidate.rarity_source or "?")
    )
end

local function talisman_candidate_text(candidate)
    candidate = candidate or Guard.talisman_hovered
    if candidate == nil then return "candidate=none" end
    return string.format(
        "equip_index=%s data_index=%s data_id=%s level=%s serialized=%s display=R%s",
        tostring(candidate.equip_index), tostring(candidate.data_index),
        tostring(candidate.data_id), tostring(candidate.level),
        tostring(candidate.serialized_rarity), tostring(candidate.display_rarity or "?")
    )
end

local function read_armor_candidate(equip_set)
    if equip_set == nil then return nil end
    local index = equip_index(equip_set)
    if ARMOR_SLOT_LABEL[index] == nil then return nil end

    local data = quiet(function() return equip_set:get_field("<ArmorData>k__BackingField") end)
    if data == nil then return nil end

    local display, raw, source = native_armor_rarity(data)
    if display == nil then
        display, raw, source = fallback_direct_armor_rarity(data)
    end

    return {
        frame = Guard.frame,
        equip_index = index,
        slot = ARMOR_SLOT_LABEL[index],
        data_index = field_number(data, "_Index")
            or method_number(data, {"get_Index()", "get_Index"}),
        series_token = field_number(data, "_Series")
            or method_number(data, {"get_Series()", "get_Series"}),
        raw_rarity = raw,
        rarity_source = source or "unresolved",
        display_rarity = display,
    }
end

local function read_talisman_candidate(equip_set)
    if equip_set == nil then return nil end
    local index = equip_index(equip_set)
    if index ~= 6 then return nil end

    local data = quiet(function() return equip_set:get_field("<AmuletData>k__BackingField") end)
    if data == nil then return nil end

    local serialized = field_number(data, "_Rare")
        or method_number(data, {"get_Rare()", "get_Rare"})
    return {
        frame = Guard.frame,
        equip_index = index,
        data_index = field_number(data, "_Index")
            or method_number(data, {"get_Index()", "get_Index"}),
        data_id = field_number(data, "_DataId"),
        level = field_number(data, "_Lv"),
        serialized_rarity = serialized,
        display_rarity = display_from_serialized(serialized)
            or display_from_internal(serialized),
    }
end

local function install_armor_hover_observer()
    local method = find_method("app.GUI080001", "setArmorData(app.EquipDef.EquipSet, System.Boolean)")
    if method == nil then
        err("ARMOR_HOVER_GUARD_NOT_INSTALLED: app.GUI080001.setArmorData unavailable")
        return false
    end

    sdk.hook(method, function(args)
        local ok, hook_error = pcall(function()
            local candidate = read_armor_candidate(managed(args[3]))
            if candidate == nil then return end
            local changed = Guard.armor_hovered == nil
                or Guard.armor_hovered.equip_index ~= candidate.equip_index
                or Guard.armor_hovered.data_index ~= candidate.data_index
                or Guard.armor_hovered.display_rarity ~= candidate.display_rarity
                or Guard.armor_hovered.rarity_source ~= candidate.rarity_source
            Guard.armor_hovered = candidate
            if changed then info("ARMOR_CANDIDATE " .. armor_candidate_text(candidate)) end
        end)
        if not ok then err("armor hover observer: " .. tostring(hook_error)) end
        return sdk.PreHookResult.CALL_ORIGINAL
    end, nil)

    Guard.armor_hover_installed = true
    info("ARMOR_HOVER_OBSERVER_INSTALLED method=app.GUI080001.setArmorData")
    return true
end

local function install_amulet_hover_observer()
    local method = find_method("app.GUI080001", "setAmuletData(app.EquipDef.EquipSet, System.Boolean)")
    if method == nil then
        err("TALISMAN_HOVER_GUARD_NOT_INSTALLED: app.GUI080001.setAmuletData unavailable")
        return false
    end

    sdk.hook(method, function(args)
        local ok, hook_error = pcall(function()
            local candidate = read_talisman_candidate(managed(args[3]))
            if candidate == nil then return end
            local changed = Guard.talisman_hovered == nil
                or Guard.talisman_hovered.data_index ~= candidate.data_index
                or Guard.talisman_hovered.serialized_rarity ~= candidate.serialized_rarity
            Guard.talisman_hovered = candidate
            if changed then info("TALISMAN_CANDIDATE " .. talisman_candidate_text(candidate)) end
        end)
        if not ok then err("talisman hover observer: " .. tostring(hook_error)) end
        return sdk.PreHookResult.CALL_ORIGINAL
    end, nil)

    Guard.amulet_hover_installed = true
    info("TALISMAN_HOVER_OBSERVER_INSTALLED method=app.GUI080001.setAmuletData")
    return true
end

local function equipment_lock_armed()
    return Guard.Equipment ~= nil
        and type(Guard.Equipment.is_armed) == "function"
        and Guard.Equipment.is_armed()
end

local function current_armor_cap()
    if Guard.Items == nil or type(Guard.Items.get_armor_rarity) ~= "function" then return nil end
    return tonumber(Guard.Items.get_armor_rarity())
end

local function current_talisman_cap()
    if Guard.Items == nil then return nil end
    if type(Guard.Items.get_talisman_rarity) == "function" then
        return tonumber(Guard.Items.get_talisman_rarity())
    end
    return current_armor_cap()
end

local function candidate_is_fresh(candidate)
    if candidate == nil then return false end
    local age = Guard.frame - (candidate.frame or Guard.frame)
    return age >= 0 and age <= MAX_HOVER_AGE_FRAMES
end

local function evaluate_confirm(controller)
    if not equipment_lock_armed() then return true, nil, nil, nil end
    local selected = selection_equip_index(controller)
    if selected == nil then return true, "selection index unavailable", nil, nil end

    if ARMOR_SLOT_LABEL[selected] ~= nil then
        local candidate = Guard.armor_hovered
        -- Once AP equipment locking is armed, confirmation must fail CLOSED
        -- when the UI candidate is missing/stale/mismatched. The previous
        -- fail-open behavior left a small race where rapid selection/confirm
        -- spam could commit a different armor before setArmorData refreshed
        -- Guard.armor_hovered.
        if candidate == nil then
            return false, "armor selection not resolved; select it again", nil, "armor"
        end
        if not candidate_is_fresh(candidate) then
            return false, "armor selection stale; select it again", candidate, "armor"
        end
        if candidate.equip_index ~= selected then
            return false, "armor selection changed; select it again", candidate, "armor"
        end
        local allowed = current_armor_cap()
        if allowed == nil or candidate.display_rarity == nil then
            info("ARMOR_CONFIRM_FAIL_CLOSED reason=rarity_unavailable " .. armor_candidate_text(candidate))
            return false, "armor rarity unresolved; select it again", candidate, "armor"
        end
        if candidate.display_rarity > allowed then
            return false, string.format(
                "%s R%d > unlocked R%d",
                candidate.slot or "armor", candidate.display_rarity, allowed
            ), candidate, "armor"
        end
        return true, nil, candidate, "armor"
    end

    -- Talismans are deliberately unrestricted (no rarity lock and no stale
    -- preview rejection). Do not block this shared plBoxDecide boundary.
    if selected == 6 then return true, nil, nil, "talisman" end

    return true, nil, nil, nil
end

local function notify_block(kind, reason, candidate)
    if Guard.Notifications == nil or type(Guard.Notifications.push) ~= "function" then return end
    local key = string.format("armor_equip:%s:%s:%s",
        tostring(candidate and candidate.equip_index),
        tostring(candidate and candidate.data_index),
        tostring(candidate and candidate.display_rarity))
    Guard.Notifications.push("error", "ARMOR LOCKED", tostring(reason), {
        duration = 4.6,
        dedupe_key = key,
        dedupe_window = 0.70,
    })
end

local function install_confirm_guard()
    local td = sdk.find_type_definition("app.GUI080001EquipBoxController")
    local method = td and quiet(function() return td:get_method("plBoxDecide") end) or nil
    if method == nil then
        err("ARMOR_CONFIRM_GUARD_NOT_INSTALLED: app.GUI080001EquipBoxController.plBoxDecide unavailable")
        return false
    end

    sdk.hook(method, function(args)
        local result = sdk.PreHookResult.CALL_ORIGINAL
        local ok, hook_error = pcall(function()
            local allowed, reason, candidate, kind = evaluate_confirm(managed(args[2]))
            if allowed then return end

            Guard.armor_blocked = Guard.armor_blocked + 1
            info(string.format(
                "ARMOR_EQUIP_BLOCKED count=%d %s reason=%s",
                Guard.armor_blocked, armor_candidate_text(candidate), tostring(reason)
            ))
            notify_block(kind, reason, candidate)
            result = sdk.PreHookResult.SKIP_ORIGINAL
        end)
        if not ok then err("confirm guard: " .. tostring(hook_error)) end
        return result
    end, nil)

    Guard.confirm_installed = true
    info("ARMOR_CONFIRM_GUARD_INSTALLED method=app.GUI080001EquipBoxController.plBoxDecide()")
    return true
end

function Guard.install(equipment_module, items_module, notifications_module)
    if Guard.installed then return true end
    Guard.Equipment = equipment_module
    Guard.Items = items_module
    Guard.Notifications = notifications_module

    Guard.armor_data_rare_method = find_method(
        "app.EquipUtil",
        "getRare(app.user_data.ArmorData.cData)"
    )

    local armor_ok = Guard.armor_data_rare_method ~= nil and install_armor_hover_observer() or false
    if Guard.armor_data_rare_method == nil then
        err("ARMOR_NATIVE_RARITY_HELPER_MISSING: EquipUtil.getRare(ArmorData.cData)")
    end
    -- No talisman hover hook is installed: progressive armor affects only the
    -- five armor slots. This also avoids stale talisman candidates entirely.
    local confirm_ok = install_confirm_guard()
    Guard.installed = armor_ok and confirm_ok

    info(string.format(
        "ARMOR_EQUIP_GUARD_INSTALLED armor_hover=%s talisman_unrestricted=true confirm=%s native_getRare=%s hard_gate=%s",
        tostring(armor_ok), tostring(confirm_ok),
        tostring(Guard.armor_data_rare_method ~= nil), tostring(Guard.installed)
    ))
    return Guard.installed
end

function Guard.update()
    Guard.frame = Guard.frame + 1
end

function Guard.draw_ui()
    imgui.text("Armor equip guard: " .. (Guard.installed and "installed" or "not installed"))
    imgui.text("Talismans: unrestricted (vanilla)")
    imgui.text("Armor rarity source: EquipUtil.getRare(ArmorData.cData)")
    imgui.text("Blocked armor equips: " .. tostring(Guard.armor_blocked))
    imgui.text("Armor candidate: " .. armor_candidate_text(Guard.armor_hovered))
    if Guard.last_error ~= nil then
        imgui.text("Armor equip guard error: " .. tostring(Guard.last_error))
    end
end

return Guard
