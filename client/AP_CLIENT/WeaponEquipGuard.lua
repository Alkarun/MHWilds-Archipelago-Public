-- Monster Hunter Wilds Archipelago - weapon equip confirmation guard
-- Step 9n: block over-rarity weapon selection before Wilds commits it.
--
-- Runtime probes established two important facts:
--   1) GUI080001.setWeaponData(...) is a preview/hover callback. It sees the
--      candidate before cHunterCreateInfo changes, but skipping it does not own
--      the actual equip transaction.
--   2) GUI080001EquipBoxController.plBoxDecide(...) is reached when the player
--      confirms the highlighted player equipment entry. Blocking this method is
--      therefore the narrow boundary we want for weapon equips.
--
-- WeaponData.cData._Rare is ItemDef.RARE_Serializable. Wilds serializes the
-- displayed rarity enum in reverse numeric order: 18=RARE0 (display R1), ...,
-- 11=RARE7 (display R8). We read that candidate field directly instead of
-- trying to reinterpret WeaponData._Index as a WeaponDef ID.
--
-- This module never edits equipment IDs or save data. Once AP is armed, an
-- unresolved selected WEAPON fails closed and asks the user to reselect it.

local Guard = {
    Equipment = nil,
    Items = nil,
    Notifications = nil,
    installed = false,
    hover_installed = false,
    confirm_installed = false,
    frame = 0,
    hovered = nil,
    blocked = 0,
    last_error = nil,
}

local PREFIX = "[MHWildsAP WeaponEquipGuard] "
-- Allow normal menu dwell, but never turn an expired candidate into permission.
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
    local value = quiet(function() return obj:get_field(name) end)
    return scalarize(value, 0)
end

local function method_number(obj, names)
    if obj == nil then return nil end
    for _, name in ipairs(names) do
        local value = quiet(function() return obj:call(name) end)
        value = scalarize(value, 0)
        if value ~= nil then return value end
    end
    return nil
end

local function find_method(type_name, signature)
    local td = sdk.find_type_definition(type_name)
    if td == nil then return nil end
    return quiet(function() return td:get_method(signature) end)
end

local function candidate_text(candidate)
    candidate = candidate or Guard.hovered
    if candidate == nil then return "candidate=none" end
    return string.format(
        "equip_index=%s type=%s data_index=%s model=%s sort=%s serialized=%s display=R%s",
        tostring(candidate.equip_index),
        tostring(candidate.weapon_type),
        tostring(candidate.data_index),
        tostring(candidate.model_id),
        tostring(candidate.sort_id),
        tostring(candidate.serialized_rarity),
        tostring(candidate.display_rarity or "?")
    )
end

local function read_weapon_candidate(equip_set)
    if equip_set == nil then return nil end

    local equip_index = field_number(equip_set, "<EquipIndex>k__BackingField")
        or method_number(equip_set, {"get_EquipIndex()", "get_EquipIndex"})
    if equip_index ~= 0 and equip_index ~= 7 then return nil end

    local data = quiet(function()
        return equip_set:get_field("<WeaponData>k__BackingField")
    end)
    if data == nil then return nil end

    local serialized_rarity = field_number(data, "_Rare")
    return {
        frame = Guard.frame,
        equip_index = equip_index,
        weapon_type = field_number(data, "_Type"),
        data_index = field_number(data, "_Index"),
        model_id = field_number(data, "_ModelId"),
        sort_id = field_number(data, "_SortId"),
        serialized_rarity = serialized_rarity,
        display_rarity = SERIALIZED_RARITY_TO_DISPLAY[serialized_rarity],
    }
end

local function install_hover_observer()
    local method = find_method(
        "app.GUI080001",
        "setWeaponData(app.EquipDef.EquipSet, System.Boolean)"
    )
    if method == nil then
        err("WEAPON_HOVER_GUARD_NOT_INSTALLED: app.GUI080001.setWeaponData unavailable")
        return false
    end

    sdk.hook(method, function(args)
        local ok, hook_error = pcall(function()
            local candidate = read_weapon_candidate(managed(args[3]))
            if candidate == nil then return end

            local changed = Guard.hovered == nil
                or Guard.hovered.equip_index ~= candidate.equip_index
                or Guard.hovered.weapon_type ~= candidate.weapon_type
                or Guard.hovered.data_index ~= candidate.data_index
                or Guard.hovered.serialized_rarity ~= candidate.serialized_rarity

            Guard.hovered = candidate
            if changed then
                info("WEAPON_CANDIDATE " .. candidate_text(candidate))
            end
        end)
        if not ok then err("hover observer: " .. tostring(hook_error)) end
        return sdk.PreHookResult.CALL_ORIGINAL
    end, nil)

    Guard.hover_installed = true
    info("WEAPON_HOVER_OBSERVER_INSTALLED method=app.GUI080001.setWeaponData")
    return true
end

local function selection_equip_index(controller)
    return method_number(controller, {
        "get__SelectEquipIndex()",
        "get__SelectEquipIndex",
    })
end

local function current_weapon_cap()
    if Guard.Items == nil or type(Guard.Items.get_weapon_rarity) ~= "function" then
        return nil
    end
    return tonumber(Guard.Items.get_weapon_rarity())
end

local function evaluate_confirm(controller)
    if Guard.Equipment == nil
        or type(Guard.Equipment.is_armed) ~= "function"
        or not Guard.Equipment.is_armed() then
        return true, nil, nil
    end

    local selected_equip_index = selection_equip_index(controller)
    -- This method also confirms armor, talismans and other equipment. Never
    -- reject another category because of a leftover weapon hover candidate.
    if selected_equip_index ~= 0 and selected_equip_index ~= 7 then
        return true, selected_equip_index == nil and "selection index unavailable" or nil, nil
    end

    local candidate = Guard.hovered
    -- A hover snapshot is not proof that this is still the selected weapon.
    -- Fail CLOSED on an unknown or stale WEAPON selection: the prior fail-open
    -- 5s timeout allowed R4 into an R3-capped slot after simply waiting
    -- inside the menu (confirmed by 2026-11-09 PC1 logs).
    if candidate == nil then
        return false, "weapon selection not resolved; select it again", nil
    end

    local age = Guard.frame - (candidate.frame or Guard.frame)
    if age < 0 or age > MAX_HOVER_AGE_FRAMES then
        return false, "weapon selection stale; select it again", candidate
    end

    if selected_equip_index ~= candidate.equip_index then
        return false, "weapon selection changed; select it again", candidate
    end

    local allowed = current_weapon_cap()
    if allowed == nil or candidate.display_rarity == nil then
        return false, "weapon rarity unresolved; select it again", candidate
    end

    if candidate.display_rarity > allowed then
        local label = candidate.equip_index == 7 and "reserve weapon" or "weapon"
        return false, string.format(
            "%s R%d > unlocked R%d",
            label, candidate.display_rarity, allowed
        ), candidate
    end

    return true, nil, candidate
end

local function notify_block(reason, candidate)
    if Guard.Notifications ~= nil and type(Guard.Notifications.push) == "function" then
        Guard.Notifications.push("error", "WEAPON LOCKED", tostring(reason), {
            duration = 4.6,
            dedupe_key = string.format(
                "weapon_equip:%s:%s:%s:%s",
                tostring(candidate and candidate.equip_index),
                tostring(candidate and candidate.weapon_type),
                tostring(candidate and candidate.data_index),
                tostring(candidate and candidate.serialized_rarity)
            ),
            dedupe_window = 0.70,
        })
    end
end

local function install_confirm_guard()
    local td = sdk.find_type_definition("app.GUI080001EquipBoxController")
    local method = td and quiet(function() return td:get_method("plBoxDecide") end) or nil
    if method == nil then
        err("WEAPON_CONFIRM_GUARD_NOT_INSTALLED: app.GUI080001EquipBoxController.plBoxDecide unavailable")
        return false
    end

    sdk.hook(method, function(args)
        local result = sdk.PreHookResult.CALL_ORIGINAL
        local ok, hook_error = pcall(function()
            local controller = managed(args[2])
            local allowed, reason, candidate = evaluate_confirm(controller)
            if allowed then return end

            Guard.blocked = Guard.blocked + 1
            info(string.format(
                "WEAPON_EQUIP_BLOCKED count=%d %s reason=%s",
                Guard.blocked,
                candidate_text(candidate),
                tostring(reason)
            ))
            notify_block(reason, candidate)
            result = sdk.PreHookResult.SKIP_ORIGINAL
        end)

        if not ok then
            err("confirm guard: " .. tostring(hook_error))
        end
        return result
    end, nil)

    Guard.confirm_installed = true
    info("WEAPON_CONFIRM_GUARD_INSTALLED method=app.GUI080001EquipBoxController.plBoxDecide()")
    return true
end

function Guard.install(equipment_module, items_module, notifications_module)
    if Guard.installed then return true end

    Guard.Equipment = equipment_module
    Guard.Items = items_module
    Guard.Notifications = notifications_module

    local hover_ok = install_hover_observer()
    local confirm_ok = install_confirm_guard()
    Guard.installed = hover_ok and confirm_ok

    info(string.format(
        "WEAPON_EQUIP_GUARD_INSTALLED hover=%s confirm=%s serialized_rarity=true hard_gate=%s",
        tostring(hover_ok), tostring(confirm_ok), tostring(Guard.installed)
    ))
    return Guard.installed
end

function Guard.update()
    Guard.frame = Guard.frame + 1
end

function Guard.draw_ui()
    imgui.text("Weapon equip guard: " .. (Guard.installed and "installed" or "not installed"))
    imgui.text("Blocked weapon equips: " .. tostring(Guard.blocked))
    if Guard.hovered ~= nil then
        imgui.text("Weapon candidate: " .. candidate_text(Guard.hovered))
    else
        imgui.text("Weapon candidate: none")
    end
    if Guard.last_error ~= nil then
        imgui.text("Weapon equip guard error: " .. tostring(Guard.last_error))
    end
end

return Guard
