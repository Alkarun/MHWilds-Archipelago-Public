-- Monster Hunter Wilds Archipelago - equipment rarity enforcement
-- Step 9g: validate the complete carried loadout.
--
-- Hard gameplay gates currently enforced:
--   * quest acceptance is blocked when current gear exceeds AP rarity unlocks;
--   * swapping to an over-rarity reserve weapon is blocked at the swap action.
--
-- GUI080001.onClose is retained as a diagnostic/notification intercept, but
-- runtime testing proved that skipping this late lifecycle callback does NOT
-- reliably keep Wilds' equipment menu open. We therefore do not describe that
-- callback as a hard menu gate. The exact equip/commit action is probed next.
--
-- This module never deletes, downgrades or rewrites player equipment/save data.

local Equipment = {
    AP = nil,
    Items = nil,
    armed = false,
    frame = 0,
    refresh_interval = 30,

    weapon_rare_method = nil,
    armor_rare_method = nil,
    amulet_data_method = nil,

    menu_guard_installed = false,
    menu_guard_error = nil,
    menu_guard_intercepts = 0,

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

local function info(message)
    log.info("[MHWildsAP Equipment] " .. tostring(message))
end

local function err(message)
    log.error("[MHWildsAP Equipment] " .. tostring(message))
end

local function quiet(fn)
    local ok, value = pcall(fn)
    if not ok then return nil end
    return value
end

local function managed(arg)
    if arg == nil then return nil end
    return quiet(function()
        return sdk.to_managed_object(arg)
    end)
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

    -- Kept only as a last resort for the already-validated rarity enum path.
    -- New talisman probing never depends on arbitrary ValueType.ToString().
    local text = quiet(function() return value:call("ToString()") end)
    if text ~= nil then
        local number = tonumber(tostring(text))
        if number ~= nil then return number end
        local rank = tostring(text):match("RARE(%d+)")
        if rank ~= nil then return tonumber(rank) end
    end

    return nil
end

local function field_number(obj, field_name)
    if obj == nil then return nil end
    local value = quiet(function() return obj:get_field(field_name) end)
    return scalarize(value, 0)
end

local function method_number(obj, method_name)
    if obj == nil then return nil end
    local value = quiet(function() return obj:call(method_name) end)
    return scalarize(value, 0)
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

local function resolve_methods()
    if Equipment.weapon_rare_method == nil then
        Equipment.weapon_rare_method = find_method(
            "app.WeaponDef",
            "Rare(app.WeaponDef.TYPE, System.Int32)"
        )
    end

    if Equipment.armor_rare_method == nil then
        Equipment.armor_rare_method = find_method(
            "app.ArmorDef",
            "Rare(app.ArmorDef.SERIES)"
        )
    end

    if Equipment.amulet_data_method == nil then
        Equipment.amulet_data_method = find_method(
            "app.EquipUtil",
            "getEquipCurrentAmuletData()"
        )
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

local function call_rarity(method, ...)
    if method == nil then return nil end
    local args = {...}
    local raw = quiet(function()
        return method:call(nil, table.unpack(args))
    end)
    return scalarize(raw, 0)
end

local function violation_text(state)
    if type(state.violations) ~= "table" or #state.violations == 0 then
        return nil
    end
    return table.concat(state.violations, "; ")
end

local function read_weapon(create_info, type_field, id_field, label, allowed)
    local weapon_type = field_number(create_info, type_field)
    local weapon_id = field_number(create_info, id_field)
    local rarity = nil
    local known = false

    if weapon_type ~= nil and weapon_type < 0 then
        rarity = 0
        known = true
    elseif weapon_type ~= nil and weapon_id ~= nil then
        rarity = call_rarity(Equipment.weapon_rare_method, weapon_type, weapon_id)
        known = rarity ~= nil
    end

    return {
        label = label,
        type = weapon_type,
        id = weapon_id,
        rarity = rarity,
        allowed = allowed,
        known = known,
    }
end

local function explicit_talisman_rarity(data)
    if data == nil then return nil end

    -- Only accept fields/getters whose name explicitly means rarity. Do not map
    -- _AmuletLevel or an unknown grade to rarity without runtime proof.
    for _, field_name in ipairs({"_Rare", "_Rarity", "Rare", "Rarity"}) do
        local value = field_number(data, field_name)
        if value ~= nil then return value end
    end

    for _, method_name in ipairs({"get_Rare", "get_Rarity"}) do
        local value = method_number(data, method_name)
        if value ~= nil then return value end
    end

    return nil
end

local function read_talisman(create_info, allowed)
    local talisman_type = field_number(create_info, "_AmuletType")
    local talisman_level = field_number(create_info, "_AmuletLevel")

    if talisman_type ~= nil and talisman_type < 0 then
        return {
            type = talisman_type,
            level = talisman_level,
            rarity = 0,
            allowed = allowed,
            known = true,
            source = "none",
        }
    end

    local data = nil
    if Equipment.amulet_data_method ~= nil then
        data = quiet(function()
            return Equipment.amulet_data_method:call(nil)
        end)
    end

    local rarity = explicit_talisman_rarity(data)
    return {
        type = talisman_type,
        level = talisman_level,
        rarity = rarity,
        allowed = allowed,
        known = talisman_type ~= nil and rarity ~= nil,
        source = rarity ~= nil and "EquipUtil.getEquipCurrentAmuletData" or "unresolved",
    }
end

local function log_if_changed()
    local weapon = Equipment.state.weapon or {}
    local reserve = Equipment.state.reserve_weapon or {}
    local talisman = Equipment.state.talisman or {}
    local armor_parts = {}
    for _, entry in ipairs(Equipment.state.armor or {}) do
        armor_parts[#armor_parts + 1] = string.format(
            "%s:%s",
            tostring(entry.slot), tostring(entry.rarity)
        )
    end

    local signature = table.concat({
        tostring(Equipment.armed),
        tostring(Equipment.state.status),
        tostring(weapon.type),
        tostring(weapon.id),
        tostring(weapon.rarity),
        tostring(reserve.type),
        tostring(reserve.id),
        tostring(reserve.rarity),
        tostring(weapon.allowed),
        table.concat(armor_parts, ","),
        tostring(talisman.type),
        tostring(talisman.level),
        tostring(talisman.rarity),
        tostring(Equipment.state.last_reason),
    }, "|")

    if signature == Equipment.last_log_signature then return end
    Equipment.last_log_signature = signature

    info(string.format(
        "EQUIPMENT_STATE status=%s main=R%s/R%s reserve=R%s/R%s armor_max=R%s talisman=R%s/R%s talisman_source=%s reason=%s",
        tostring(Equipment.state.status),
        tostring(weapon.rarity or "?"),
        tostring(weapon.allowed or "?"),
        tostring(reserve.rarity or "?"),
        tostring(reserve.allowed or "?"),
        tostring(Equipment.state.armor_allowed or "?"),
        tostring(talisman.rarity or "?"),
        tostring(talisman.allowed or "?"),
        tostring(talisman.source or "-"),
        tostring(Equipment.state.last_reason or "-")
    ))
end

function Equipment.refresh()
    if not Equipment.armed then
        Equipment.state = {
            status = "NOT_ARMED",
            known = false,
            weapon = nil,
            reserve_weapon = nil,
            armor = {},
            talisman = nil,
            violations = {},
            last_reason = nil,
        }
        log_if_changed()
        return Equipment.state
    end

    resolve_methods()

    local weapon_allowed = Equipment.Items and Equipment.Items.get_weapon_rarity
        and tonumber(Equipment.Items.get_weapon_rarity()) or nil
    local armor_allowed = Equipment.Items and Equipment.Items.get_armor_rarity
        and tonumber(Equipment.Items.get_armor_rarity()) or nil
    local talisman_allowed = Equipment.Items and Equipment.Items.get_talisman_rarity
        and tonumber(Equipment.Items.get_talisman_rarity()) or armor_allowed

    local state = {
        status = "UNKNOWN",
        known = false,
        weapon = nil,
        reserve_weapon = nil,
        armor = {},
        talisman = nil,
        violations = {},
        weapon_allowed = weapon_allowed,
        armor_allowed = armor_allowed,
        talisman_allowed = talisman_allowed,
        last_reason = nil,
    }

    if weapon_allowed == nil or armor_allowed == nil or talisman_allowed == nil then
        state.last_reason = "AP rarity state unavailable"
        Equipment.state = state
        log_if_changed()
        return state
    end

    if Equipment.weapon_rare_method == nil or Equipment.armor_rare_method == nil then
        state.last_reason = "Wilds rarity methods unavailable"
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

    state.weapon = read_weapon(
        create_info, "_WpType", "_WpID", "main weapon", weapon_allowed
    )
    state.reserve_weapon = read_weapon(
        create_info, "_ReserveWpType", "_ReserveWpID", "reserve weapon", weapon_allowed
    )

    if not state.weapon.known then
        state.last_reason = "main weapon rarity unavailable"
    elseif state.weapon.rarity > weapon_allowed then
        state.violations[#state.violations + 1] = string.format(
            "weapon R%d > unlocked R%d", state.weapon.rarity, weapon_allowed
        )
    end

    if not state.reserve_weapon.known then
        state.last_reason = state.last_reason or "reserve weapon rarity unavailable"
    elseif state.reserve_weapon.rarity > weapon_allowed then
        state.violations[#state.violations + 1] = string.format(
            "reserve weapon R%d > unlocked R%d",
            state.reserve_weapon.rarity, weapon_allowed
        )
    end

    local armor_series = quiet(function() return create_info:get_field("_ArmorSeriesID") end)
    local armor_known = true
    local armor_slots = {"helm", "body", "arms", "waist", "legs"}

    if armor_series == nil then
        armor_known = false
    else
        for i = 0, 4 do
            local series = scalarize(get_array_element(armor_series, i), 0)
            local rarity = nil

            if series ~= nil and series > 0 then
                rarity = call_rarity(Equipment.armor_rare_method, series)
            elseif series == 0 then
                rarity = 0
            else
                armor_known = false
            end

            local entry = {
                slot = armor_slots[i + 1],
                series = series,
                rarity = rarity,
                allowed = armor_allowed,
            }
            state.armor[#state.armor + 1] = entry

            if series ~= nil and series > 0 and rarity == nil then
                armor_known = false
            elseif rarity ~= nil and rarity > armor_allowed then
                state.violations[#state.violations + 1] = string.format(
                    "%s R%d > unlocked R%d", armor_slots[i + 1], rarity, armor_allowed
                )
            end
        end
    end

    state.talisman = read_talisman(create_info, talisman_allowed)
    if state.talisman.known and state.talisman.rarity > talisman_allowed then
        state.violations[#state.violations + 1] = string.format(
            "talisman R%d > unlocked R%d", state.talisman.rarity, talisman_allowed
        )
    end

    -- Talisman resolution is intentionally part of known/unknown. If Wilds does
    -- not expose an explicit rarity through the current data object, we fail open
    -- rather than inventing a mapping from _AmuletLevel.
    state.known = state.weapon.known
        and state.reserve_weapon.known
        and armor_known
        and state.talisman.known

    if #state.violations > 0 then
        state.status = "BLOCKED"
        state.last_reason = violation_text(state)
    elseif state.known then
        state.status = "OK"
        state.last_reason = nil
    else
        state.status = "UNKNOWN"
        if not state.talisman.known and state.talisman.type ~= nil and state.talisman.type >= 0 then
            state.last_reason = state.last_reason or "talisman rarity unresolved (fail-open)"
        else
            state.last_reason = state.last_reason or "one or more equipment rarities unavailable"
        end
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
        -- Once connected, keep enforcing the seed's cached logical rarity state
        -- even if the socket temporarily disconnects later in the run.
        Equipment.armed = true
        Equipment.refresh()
        info("EQUIPMENT_LOCK_ARMED")
    end)
end

function Equipment.update()
    Equipment.frame = Equipment.frame + 1
    if Equipment.frame < Equipment.refresh_interval then return end
    Equipment.frame = 0
    Equipment.refresh()
end

function Equipment.can_accept_quest()
    if not Equipment.armed then
        return true, "not armed"
    end

    local state = Equipment.refresh()
    if state.status == "BLOCKED" then
        return false, state.last_reason or "equipment rarity locked"
    end

    -- During development, unreadable equipment fails open instead of risking a
    -- false softlock. The overlay/log makes UNKNOWN visible so it can be fixed.
    if state.status == "UNKNOWN" then
        return true, "equipment state unknown"
    end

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

    resolve_methods()
    local allowed = Equipment.Items and Equipment.Items.get_weapon_rarity
        and tonumber(Equipment.Items.get_weapon_rarity()) or nil
    local create_info = get_create_info()
    if allowed == nil or create_info == nil or Equipment.weapon_rare_method == nil then
        return true, "reserve weapon state unknown"
    end

    local reserve = read_weapon(
        create_info, "_ReserveWpType", "_ReserveWpID", "reserve weapon", allowed
    )
    if not reserve.known then
        return true, "reserve weapon rarity unknown"
    end
    if reserve.rarity > allowed then
        return false, string.format(
            "reserve weapon R%d > unlocked R%d", reserve.rarity, allowed
        )
    end
    return true, nil
end

function Equipment.install_menu_guard()
    if Equipment.menu_guard_installed then return true end

    local close_method = find_method("app.GUI080001", "onClose()")
    if close_method == nil then
        Equipment.menu_guard_error = "app.GUI080001.onClose() unavailable"
        err("EQUIPMENT_MENU_INTERCEPT_NOT_INSTALLED: " .. Equipment.menu_guard_error)
        return false
    end

    sdk.hook(close_method, function(args)
        local pre_result = sdk.PreHookResult.CALL_ORIGINAL
        local ok, hook_error = pcall(function()
            if not Equipment.armed then return end

            local gui = managed(args[2])
            local change_type = field_number(gui, "_EquipChangeType")
            if change_type ~= 0 then return end

            local allowed, reason = Equipment.can_close_equipment_menu()
            if not allowed then
                Equipment.menu_guard_intercepts = Equipment.menu_guard_intercepts + 1
                info(string.format(
                    "EQUIPMENT_MENU_CLOSE_INTERCEPTED count=%d hard_cancel_unproven=true reason=%s",
                    Equipment.menu_guard_intercepts,
                    tostring(reason or "equipment rarity locked")
                ))

                -- Runtime 9f proved this callback is too late to reliably cancel
                -- the UI transition. Keep SKIP_ORIGINAL as a best-effort no-op,
                -- but never treat it as the gameplay security boundary.
                pre_result = sdk.PreHookResult.SKIP_ORIGINAL
            end
        end)

        if not ok then
            err("equipment menu close hook: " .. tostring(hook_error))
        end
        return pre_result
    end, nil)

    Equipment.menu_guard_installed = true
    Equipment.menu_guard_error = nil
    info("EQUIPMENT_MENU_INTERCEPT_INSTALLED method=app.GUI080001.onClose() hard_gate=false")
    return true
end

function Equipment.install_reserve_swap_guard()
    if Equipment.reserve_swap_guard_installed then return true end

    local swap_method = find_method(
        "app.cPlayerManageControl",
        "onChangeWeaponFromReserve()"
    )
    if swap_method == nil then
        Equipment.reserve_swap_guard_error = "app.cPlayerManageControl.onChangeWeaponFromReserve() unavailable"
        err("RESERVE_WEAPON_SWAP_GUARD_NOT_INSTALLED: " .. Equipment.reserve_swap_guard_error)
        return false
    end

    sdk.hook(swap_method, function(_args)
        local pre_result = sdk.PreHookResult.CALL_ORIGINAL
        local ok, hook_error = pcall(function()
            if not Equipment.armed then return end

            local allowed, reason = Equipment.can_swap_to_reserve()
            if not allowed then
                Equipment.reserve_swap_blocks = Equipment.reserve_swap_blocks + 1
                info(string.format(
                    "RESERVE_WEAPON_SWAP_BLOCKED count=%d reason=%s",
                    Equipment.reserve_swap_blocks,
                    tostring(reason or "reserve weapon rarity locked")
                ))
                pre_result = sdk.PreHookResult.SKIP_ORIGINAL
            end
        end)

        if not ok then
            err("reserve weapon swap hook: " .. tostring(hook_error))
        end
        return pre_result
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

    if not Equipment.armed then
        imgui.text("Equipment lock armed: false (connect an AP slot first)")
    else
        imgui.text("Equipment lock armed: true")
    end

    imgui.text(
        "Equipment menu close intercept: "
        .. (Equipment.menu_guard_installed and "installed (not a proven hard gate)" or "not installed")
    )
    imgui.text("Invalid menu-close intercepts: " .. tostring(Equipment.menu_guard_intercepts))
    if Equipment.menu_guard_error ~= nil then
        imgui.text("Equipment menu intercept error: " .. tostring(Equipment.menu_guard_error))
    end

    imgui.text(
        "Reserve weapon swap guard: "
        .. (Equipment.reserve_swap_guard_installed and "installed" or "not installed")
    )
    imgui.text("Blocked reserve swaps: " .. tostring(Equipment.reserve_swap_blocks))
    if Equipment.reserve_swap_guard_error ~= nil then
        imgui.text("Reserve swap guard error: " .. tostring(Equipment.reserve_swap_guard_error))
    end

    if not Equipment.armed then return end

    local weapon = state.weapon or {}
    local reserve = state.reserve_weapon or {}
    imgui.text(string.format(
        "Main weapon rarity: R%s / unlocked R%s",
        tostring(weapon.rarity or "?"),
        tostring(weapon.allowed or state.weapon_allowed or "?")
    ))
    imgui.text(string.format(
        "Reserve weapon rarity: R%s / unlocked R%s",
        tostring(reserve.rarity or "?"),
        tostring(reserve.allowed or state.weapon_allowed or "?")
    ))

    local armor_parts = {}
    for _, entry in ipairs(state.armor or {}) do
        armor_parts[#armor_parts + 1] = string.format(
            "%s=R%s",
            tostring(entry.slot), tostring(entry.rarity or "?")
        )
    end
    if #armor_parts > 0 then
        imgui.text("Current armor: " .. table.concat(armor_parts, " "))
    end
    imgui.text("Armor rarity unlocked: R" .. tostring(state.armor_allowed or "?"))

    local talisman = state.talisman or {}
    imgui.text(string.format(
        "Talisman: type=%s level=%s rarity=R%s / unlocked R%s (%s)",
        tostring(talisman.type or "?"),
        tostring(talisman.level or "?"),
        tostring(talisman.rarity or "?"),
        tostring(talisman.allowed or state.talisman_allowed or "?"),
        tostring(talisman.source or "unresolved")
    ))

    if state.last_reason ~= nil then
        imgui.text("Equipment lock reason: " .. tostring(state.last_reason))
    end
end

return Equipment
