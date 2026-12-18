-- Monster Hunter Wilds Archipelago - saved equipment-set guard
--
-- Runtime validation established app.GUI080004MysetMenu.applyHunterEquip() as
-- the commit boundary for loading a saved equipment set. Saved sets bypass the
-- normal per-item confirmation guards, and introspecting cEquipMyset reliably
-- enough to classify every stored piece is not currently justified.
--
-- Policy while connected to Archipelago:
--   * saved sets remain visible in the UI;
--   * applying any saved set is blocked;
--   * legal equipment can still be changed piece-by-piece through the normal
--     weapon/armor/talisman guards;
--   * when disconnected, vanilla saved-set behavior is untouched.
--
-- This deliberately favors a small, proven hard gate over a fragile rollback
-- or partial saved-set parser.

local EquipmentSetGuard = {
    installed = false,
    blocked_count = 0,
    last_error = nil,
}

local AP = nil
local Notifications = nil

local PREFIX = "[MHWildsAP EquipmentSetGuard] "
local TYPE_NAME = "app.GUI080004MysetMenu"
local METHOD_NAME = "applyHunterEquip"

local function info(message)
    log.info(PREFIX .. tostring(message))
end

local function err(message)
    EquipmentSetGuard.last_error = tostring(message)
    log.error(PREFIX .. tostring(message))
end

local function notify_block()
    if Notifications == nil or type(Notifications.push) ~= "function" then return end

    pcall(function()
        Notifications.push(
            "error",
            "EQUIPMENT SET LOCKED",
            "Saved equipment sets are disabled while connected to Archipelago. Equip allowed gear piece-by-piece.",
            {
                duration = 4.2,
                dedupe_key = "equipment_set_locked",
                dedupe_window = 0.75,
            }
        )
    end)
end

function EquipmentSetGuard.install(ap_core, notifications_module)
    if EquipmentSetGuard.installed then return true end

    AP = ap_core
    Notifications = notifications_module

    local td = sdk.find_type_definition(TYPE_NAME)
    if td == nil then
        err("TYPE_MISSING " .. TYPE_NAME)
        return false
    end

    local method = nil
    local ok_find, result = pcall(function()
        return td:get_method(METHOD_NAME)
    end)
    if ok_find then method = result end

    if method == nil then
        err("METHOD_MISSING " .. TYPE_NAME .. "." .. METHOD_NAME .. "()")
        return false
    end

    local ok_hook, hook_error = pcall(function()
        sdk.hook(method, function(_args)
            if AP == nil or AP.slot_connected ~= true then
                return sdk.PreHookResult.CALL_ORIGINAL
            end

            EquipmentSetGuard.blocked_count = EquipmentSetGuard.blocked_count + 1
            info("LOADOUT_APPLY_BLOCKED count=" .. tostring(EquipmentSetGuard.blocked_count))
            notify_block()
            return sdk.PreHookResult.SKIP_ORIGINAL
        end, nil)
    end)

    if not ok_hook then
        err("HOOK_FAILED " .. tostring(hook_error))
        return false
    end

    EquipmentSetGuard.installed = true
    info("READY policy=block_saved_sets_while_connected method=" .. TYPE_NAME .. "." .. METHOD_NAME .. "()")
    return true
end

function EquipmentSetGuard.draw_ui()
    imgui.text("Saved equipment sets: " .. (EquipmentSetGuard.installed and "guarded" or "guard unavailable"))
    if AP ~= nil and AP.slot_connected == true then
        imgui.text("Set loading while connected: blocked")
    else
        imgui.text("Set loading while disconnected: vanilla")
    end
    imgui.text("Saved-set applies blocked: " .. tostring(EquipmentSetGuard.blocked_count))
    if EquipmentSetGuard.last_error ~= nil then
        imgui.text("Saved-set guard error: " .. tostring(EquipmentSetGuard.last_error))
    end
end

return EquipmentSetGuard
