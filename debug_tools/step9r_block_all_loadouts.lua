-- Monster Hunter Wilds Archipelago - Step 9R saved-loadout hard-gate proof
-- DEBUG ONLY. Do not ship/copy this file in the normal release install.
--
-- Purpose:
--   Runtime validation showed app.GUI080004MysetMenu.applyHunterEquip() is
--   called immediately before a saved equipment set becomes the player's
--   active loadout. This debug guard blocks that method while connected to an
--   Archipelago slot. It intentionally blocks BOTH legal and illegal presets:
--   this is only to prove that applyHunterEquip() is a real commit boundary.
--
-- Once this proof passes, replace this broad guard with a selective production
-- guard which inspects the selected set and only blocks over-cap equipment.

local AP = require("AP_REF/core")
local Notifications = require("AP_CLIENT/Notifications")

local PREFIX = "[MHWildsAP Step9R LoadoutBlocker] "
local TYPE_NAME = "app.GUI080004MysetMenu"
local METHOD_NAME = "applyHunterEquip"

local state = {
    installed = false,
    blocked = 0,
    last_error = nil,
}

local function info(message)
    log.info(PREFIX .. tostring(message))
end

local function err(message)
    state.last_error = tostring(message)
    log.error(PREFIX .. tostring(message))
end

local function notify_block()
    if Notifications ~= nil and type(Notifications.push) == "function" then
        pcall(function()
            Notifications.push(
                "error",
                "EQUIPMENT SET BLOCKED",
                "Step 9R debug: saved loadouts are temporarily disabled while connected to Archipelago.",
                {
                    duration = 4.5,
                    dedupe_key = "step9r_loadout_blocker",
                    dedupe_window = 0.75,
                }
            )
        end)
    end
end

local function install()
    local td = sdk.find_type_definition(TYPE_NAME)
    if td == nil then
        err("TYPE_MISSING " .. TYPE_NAME)
        return false
    end

    local method = nil
    local ok, result = pcall(function()
        return td:get_method(METHOD_NAME)
    end)
    if ok then method = result end

    if method == nil then
        err("METHOD_MISSING " .. TYPE_NAME .. "." .. METHOD_NAME .. "()")
        return false
    end

    sdk.hook(method, function(_args)
        if AP == nil or AP.slot_connected ~= true then
            return sdk.PreHookResult.CALL_ORIGINAL
        end

        state.blocked = state.blocked + 1
        info("LOADOUT_APPLY_BLOCKED count=" .. tostring(state.blocked) .. " method=" .. TYPE_NAME .. "." .. METHOD_NAME .. "()")
        notify_block()
        return sdk.PreHookResult.SKIP_ORIGINAL
    end, nil)

    state.installed = true
    info("READY hard_gate=true scope=debug_all_saved_loadouts method=" .. TYPE_NAME .. "." .. METHOD_NAME .. "()")
    return true
end

re.on_draw_ui(function()
    if imgui.tree_node("MHWilds AP - Step 9R Loadout Blocker [DEBUG]") then
        imgui.text("DEBUG ONLY - proves the saved-loadout commit boundary")
        imgui.text("Connected AP slot: " .. tostring(AP ~= nil and AP.slot_connected == true))
        imgui.text("Installed: " .. tostring(state.installed))
        imgui.text("Blocked saved-loadout applies: " .. tostring(state.blocked))
        if state.last_error ~= nil then
            imgui.text("Last error: " .. tostring(state.last_error))
        end
        imgui.tree_pop()
    end
end)

install()
