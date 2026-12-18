-- Monster Hunter Wilds Archipelago - Smithy rarity hard gate
-- Step 16: prevent Smithy forge/upgrade transactions above the AP rarity cap.
--
-- Runtime evidence:
--   * Weapon Smithy: app.GUI080101.buyEquip(...) is the craft/upgrade commit
--     boundary. New crafts may then call requestEquipChangeCheckWindow().
--   * Armor Smithy: app.GUI080100.buyEquip(...) commits the craft and
--     onEquipmentAction() is the post-craft equip action.
--   * Upgrading an already-equipped weapon can silently keep the upgraded item
--     equipped, bypassing normal player-box confirmation guards.
--
-- Policy:
--   * While AP equipment locks are armed, Smithy creation/upgrade above the
--     unlocked rarity is blocked before Wilds commits it.
--   * Legal recipes are untouched.
--   * Unknown candidate rarity fails open.
--   * Existing gear/save data is never deleted, downgraded or rewritten.

local Guard = {
    Equipment = nil,
    Items = nil,
    Notifications = nil,
    installed = false,
    frame = 0,
    weapon_candidate = nil,
    armor_candidate = nil,
    blocked_weapon = 0,
    blocked_armor = 0,
    blocked_upgrade_box = 0,
    last_error = nil,
    armor_data_rare_method = nil,
    hooks = {},
}

local PREFIX = "[MHWildsAP ForgeGuard] "
local MAX_CANDIDATE_AGE = 600

local SERIALIZED_RARITY_TO_DISPLAY = {
    [18] = 1, [17] = 2, [16] = 3, [15] = 4,
    [14] = 5, [13] = 6, [12] = 7, [11] = 8,
}

local function info(message) log.info(PREFIX .. tostring(message)) end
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
    for _, name in ipairs({"_Value", "Value", "value__"}) do
        local nested = quiet(function() return value:get_field(name) end)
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

local function find_method(type_name, signature)
    local td = sdk.find_type_definition(type_name)
    if td == nil then return nil end
    return quiet(function() return td:get_method(signature) end)
end

local function display_from_serialized(raw)
    return SERIALIZED_RARITY_TO_DISPLAY[tonumber(raw)]
end

local function display_from_internal(raw)
    raw = tonumber(raw)
    if raw == nil or raw < 0 or raw > 11 then return nil end
    return raw + 1
end

local function armed()
    return Guard.Equipment ~= nil
        and type(Guard.Equipment.is_armed) == "function"
        and Guard.Equipment.is_armed()
end

local function weapon_cap()
    return Guard.Items and Guard.Items.get_weapon_rarity
        and tonumber(Guard.Items.get_weapon_rarity()) or nil
end

local function armor_cap()
    return Guard.Items and Guard.Items.get_armor_rarity
        and tonumber(Guard.Items.get_armor_rarity()) or nil
end

local function notify(kind, rarity, cap)
    local label = kind == "armor" and "ARMOR FORGE LOCKED" or "WEAPON FORGE LOCKED"
    local text = cap ~= nil
        and string.format("R%d is locked (current AP cap R%d)", rarity, cap)
        or string.format("R%d is locked", rarity)
    if Guard.Notifications ~= nil and type(Guard.Notifications.push) == "function" then
        Guard.Notifications.push("error", label, text, {
            duration = 4.8,
            dedupe_key = string.format("forge:%s:%s:%s", kind, tostring(rarity), tostring(cap)),
            dedupe_window = 0.6,
        })
    end
end

local function weapon_from_gui(gui)
    if gui == nil then return nil end
    local data = quiet(function() return gui:get_field("_CurrentWeaponData") end)
    if data == nil then return nil end
    local serialized = field_number(data, "_Rare")
    local rarity = display_from_serialized(serialized)
    if rarity == nil then return nil end
    return {
        frame = Guard.frame,
        kind = "weapon",
        rarity = rarity,
        serialized_rarity = serialized,
        weapon_type = field_number(data, "_Type"),
        data_index = field_number(data, "_Index"),
        model_id = field_number(data, "_ModelId"),
        sort_id = field_number(data, "_SortId"),
    }
end

local function armor_from_equip_set(equip_set)
    if equip_set == nil then return nil end
    local data = quiet(function() return equip_set:get_field("<ArmorData>k__BackingField") end)
    if data == nil or Guard.armor_data_rare_method == nil then return nil end

    local raw = scalarize(quiet(function()
        return Guard.armor_data_rare_method:call(nil, data)
    end), 0)
    local rarity = display_from_internal(raw)
    if rarity == nil then return nil end

    return {
        frame = Guard.frame,
        kind = "armor",
        rarity = rarity,
        raw_rarity = raw,
        equip_index = field_number(equip_set, "<EquipIndex>k__BackingField"),
        data_index = field_number(data, "_Index"),
        series = field_number(data, "_Series"),
    }
end

local function generic_from_equip_set(equip_set)
    if equip_set == nil then return nil end

    local weapon_data = quiet(function() return equip_set:get_field("<WeaponData>k__BackingField") end)
    if weapon_data ~= nil then
        local serialized = field_number(weapon_data, "_Rare")
        local rarity = display_from_serialized(serialized)
        if rarity ~= nil then
            return {
                frame = Guard.frame,
                kind = "weapon",
                rarity = rarity,
                serialized_rarity = serialized,
                weapon_type = field_number(weapon_data, "_Type"),
                data_index = field_number(weapon_data, "_Index"),
            }
        end
    end

    return armor_from_equip_set(equip_set)
end

local function candidate_fresh(candidate)
    if candidate == nil then return false end
    local age = Guard.frame - (candidate.frame or Guard.frame)
    return age >= 0 and age <= MAX_CANDIDATE_AGE
end

local function candidate_locked(candidate)
    if not armed() or not candidate_fresh(candidate) then return false, nil end
    local cap = candidate.kind == "armor" and armor_cap() or weapon_cap()
    if cap == nil or candidate.rarity == nil then return false, cap end
    return candidate.rarity > cap, cap
end

local function candidate_text(candidate)
    if candidate == nil then return "candidate=none" end
    return string.format(
        "kind=%s rarity=R%s data=%s equip_index=%s type=%s",
        tostring(candidate.kind), tostring(candidate.rarity),
        tostring(candidate.data_index), tostring(candidate.equip_index),
        tostring(candidate.weapon_type)
    )
end

local function block(candidate, route)
    local locked, cap = candidate_locked(candidate)
    if not locked then return false end

    if candidate.kind == "armor" then
        Guard.blocked_armor = Guard.blocked_armor + 1
    else
        Guard.blocked_weapon = Guard.blocked_weapon + 1
    end

    info(string.format(
        "FORGE_BLOCKED route=%s %s cap=R%s",
        tostring(route), candidate_text(candidate), tostring(cap)
    ))
    notify(candidate.kind, candidate.rarity, cap)
    return true
end

local function install_weapon_hooks()
    local buy = find_method(
        "app.GUI080101",
        "buyEquip(app.EquipDef.EquipWorkInfo, System.Action)"
    )
    local prompt = find_method("app.GUI080101", "requestEquipChangeCheckWindow()")
    if buy == nil or prompt == nil then
        err("WEAPON_FORGE_GUARD_NOT_INSTALLED: GUI080101 methods unavailable")
        return false
    end

    sdk.hook(buy, function(args)
        local result = sdk.PreHookResult.CALL_ORIGINAL
        local ok, hook_error = pcall(function()
            local candidate = weapon_from_gui(managed(args[2]))
            if candidate ~= nil then
                Guard.weapon_candidate = candidate
                info("FORGE_WEAPON_CANDIDATE route=buyEquip " .. candidate_text(candidate))
            end
            if block(candidate, "GUI080101.buyEquip") then
                result = sdk.PreHookResult.SKIP_ORIGINAL
            end
        end)
        if not ok then err("weapon buy hook: " .. tostring(hook_error)) end
        return result
    end, nil)

    sdk.hook(prompt, function(args)
        local result = sdk.PreHookResult.CALL_ORIGINAL
        local ok, hook_error = pcall(function()
            local candidate = weapon_from_gui(managed(args[2])) or Guard.weapon_candidate
            if block(candidate, "GUI080101.requestEquipChangeCheckWindow") then
                result = sdk.PreHookResult.SKIP_ORIGINAL
            end
        end)
        if not ok then err("weapon prompt hook: " .. tostring(hook_error)) end
        return result
    end, nil)

    Guard.hooks.weapon = true
    info("WEAPON_FORGE_GUARD_INSTALLED buy=true equip_prompt=true")
    return true
end

local function install_armor_hooks()
    Guard.armor_data_rare_method = find_method(
        "app.EquipUtil",
        "getRare(app.user_data.ArmorData.cData)"
    )

    local set_recipe = find_method(
        "app.GUI080100",
        "setArmorRecipe(app.EquipDef.ArmorRecipeInfo, app.CharacterDef.GENDER, app.EquipDef.EquipSet)"
    )
    local set_upgrade = find_method(
        "app.GUI080100",
        "setArmorUpgradeInfo(app.EquipDef.EquipSet)"
    )
    local buy = find_method("app.GUI080100", "buyEquip(app.CharacterDef.GENDER)")
    local equip_action = find_method("app.GUI080100", "onEquipmentAction()")
    local armor_confirm = find_method("app.GUI080100ArmorList", "callBuyItemWindow()")

    if Guard.armor_data_rare_method == nil or buy == nil or equip_action == nil then
        err("ARMOR_FORGE_GUARD_NOT_INSTALLED: native rarity/buy/action method unavailable")
        return false
    end

    if set_recipe ~= nil then
        sdk.hook(set_recipe, function(args)
            pcall(function()
                local candidate = armor_from_equip_set(managed(args[5]))
                if candidate ~= nil then
                    Guard.armor_candidate = candidate
                    info("FORGE_ARMOR_CANDIDATE route=setArmorRecipe " .. candidate_text(candidate))
                end
            end)
            return sdk.PreHookResult.CALL_ORIGINAL
        end, nil)
    end

    if set_upgrade ~= nil then
        sdk.hook(set_upgrade, function(args)
            pcall(function()
                local candidate = armor_from_equip_set(managed(args[3]))
                if candidate ~= nil then
                    Guard.armor_candidate = candidate
                    info("FORGE_ARMOR_CANDIDATE route=setArmorUpgradeInfo " .. candidate_text(candidate))
                end
            end)
            return sdk.PreHookResult.CALL_ORIGINAL
        end, nil)
    end

    -- Live Player2 testing found one first-craft hole: the locked R2 helmet was
    -- already present before GUI080100.onEquipmentAction, while later buyEquip
    -- attempts were correctly blocked. ArmorList.callBuyItemWindow is the
    -- earlier recipe-confirm boundary. Block it with the same captured recipe
    -- candidate so the item is never created in the first place.
    if armor_confirm ~= nil then
        sdk.hook(armor_confirm, function(_args)
            local result = sdk.PreHookResult.CALL_ORIGINAL
            local ok, hook_error = pcall(function()
                if block(Guard.armor_candidate, "GUI080100ArmorList.callBuyItemWindow") then
                    result = sdk.PreHookResult.SKIP_ORIGINAL
                end
            end)
            if not ok then err("armor confirm hook: " .. tostring(hook_error)) end
            return result
        end, nil)
    end

    sdk.hook(buy, function(_args)
        local result = sdk.PreHookResult.CALL_ORIGINAL
        local ok, hook_error = pcall(function()
            if block(Guard.armor_candidate, "GUI080100.buyEquip") then
                result = sdk.PreHookResult.SKIP_ORIGINAL
            end
        end)
        if not ok then err("armor buy hook: " .. tostring(hook_error)) end
        return result
    end, nil)

    sdk.hook(equip_action, function(_args)
        local result = sdk.PreHookResult.CALL_ORIGINAL
        local ok, hook_error = pcall(function()
            if block(Guard.armor_candidate, "GUI080100.onEquipmentAction") then
                result = sdk.PreHookResult.SKIP_ORIGINAL
            end
        end)
        if not ok then err("armor equip-action hook: " .. tostring(hook_error)) end
        return result
    end, nil)

    Guard.hooks.armor = true
    info(string.format(
        "ARMOR_FORGE_GUARD_INSTALLED recipe_observer=%s upgrade_observer=%s preconfirm=%s buy=true equip_action=true",
        tostring(set_recipe ~= nil), tostring(set_upgrade ~= nil), tostring(armor_confirm ~= nil)
    ))
    return true
end

local function install_upgrade_box_guard()
    local buy = find_method("app.GUI080102", "buyEquip(System.Int32, System.Action)")
    local prompt = find_method("app.GUI080102", "requestEquipChangeCheckWindow()")
    if buy == nil then
        info("UPGRADE_BOX_GUARD_UNAVAILABLE")
        return false
    end

    local function current_candidate(gui)
        if gui == nil then return nil end
        local equip_set = quiet(function() return gui:get_field("_CurrentUpgradeEquipSet") end)
        return generic_from_equip_set(equip_set)
    end

    sdk.hook(buy, function(args)
        local result = sdk.PreHookResult.CALL_ORIGINAL
        local ok, hook_error = pcall(function()
            local candidate = current_candidate(managed(args[2]))
            if candidate ~= nil and block(candidate, "GUI080102.buyEquip") then
                Guard.blocked_upgrade_box = Guard.blocked_upgrade_box + 1
                result = sdk.PreHookResult.SKIP_ORIGINAL
            end
        end)
        if not ok then err("upgrade-box buy hook: " .. tostring(hook_error)) end
        return result
    end, nil)

    if prompt ~= nil then
        sdk.hook(prompt, function(args)
            local result = sdk.PreHookResult.CALL_ORIGINAL
            pcall(function()
                local candidate = current_candidate(managed(args[2]))
                if candidate ~= nil and block(candidate, "GUI080102.requestEquipChangeCheckWindow") then
                    result = sdk.PreHookResult.SKIP_ORIGINAL
                end
            end)
            return result
        end, nil)
    end

    Guard.hooks.upgrade_box = true
    info("UPGRADE_BOX_FORGE_GUARD_INSTALLED")
    return true
end

function Guard.install(equipment_module, items_module, notifications_module)
    if Guard.installed then return true end
    Guard.Equipment = equipment_module
    Guard.Items = items_module
    Guard.Notifications = notifications_module

    local weapon_ok = install_weapon_hooks()
    local armor_ok = install_armor_hooks()
    local upgrade_box_ok = install_upgrade_box_guard()

    Guard.installed = weapon_ok and armor_ok
    info(string.format(
        "FORGE_GUARD_INSTALLED weapon=%s armor=%s upgrade_box=%s policy=block_locked_forge_or_upgrade",
        tostring(weapon_ok), tostring(armor_ok), tostring(upgrade_box_ok)
    ))
    return Guard.installed
end

function Guard.update()
    Guard.frame = Guard.frame + 1
end

function Guard.draw_ui()
    imgui.text("Smithy rarity guard: " .. (Guard.installed and "installed" or "partial"))
    imgui.text(string.format(
        "Forge blocks: weapon=%d armor=%d upgrade-box=%d",
        Guard.blocked_weapon, Guard.blocked_armor, Guard.blocked_upgrade_box
    ))
    if Guard.weapon_candidate ~= nil then
        imgui.text("Smithy weapon: " .. candidate_text(Guard.weapon_candidate))
    end
    if Guard.armor_candidate ~= nil then
        imgui.text("Smithy armor: " .. candidate_text(Guard.armor_candidate))
    end
    if Guard.last_error ~= nil then
        imgui.text("Smithy guard error: " .. tostring(Guard.last_error))
    end
end

return Guard
