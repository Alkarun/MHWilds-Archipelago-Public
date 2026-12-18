-- Monster Hunter Wilds Archipelago - hard equipment commit guard
-- Step 9i: reject an invalid equipment selection and ask Wilds to restore the
-- pre-selection loadout through its own equipment-menu cancel/reset paths.
--
-- Runtime 9h proved that skipping GUI080001.sendEquipIndexToPl() alone is too
-- late: CreateInfo already contains the candidate gear before that method runs.
-- The guard therefore still skips the outgoing commit, but now also invokes
-- GUI080001.sendEquipCancelToPl() and GUI080001.resetCurrentEquipSet() on the
-- same GUI instance.  These are game-owned rollback paths; this module never
-- writes cHunterCreateInfo, equipment IDs, inventory or save data directly.

local CommitGuard = {
    Equipment = nil,
    installed = false,
    install_error = nil,

    commit_method = nil,
    cancel_method = nil,
    reset_method = nil,

    blocked_commits = 0,
    rollback_requests = 0,
    rollback_confirmed = 0,
    rollback_failed = 0,
    rollback_method_errors = 0,

    verify_delay_frames = 0,
    last_block_reason = nil,
    last_rollback_result = nil,
}

local function info(message)
    log.info("[MHWildsAP EquipCommitGuard] " .. tostring(message))
end

local function err(message)
    log.error("[MHWildsAP EquipCommitGuard] " .. tostring(message))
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
    if type(value) == "number" then return value end
    if type(value) == "string" then return tonumber(value) end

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

local function find_method(type_name, signature)
    local td = sdk.find_type_definition(type_name)
    if td == nil then return nil end
    return quiet(function() return td:get_method(signature) end)
end

local function call_instance_method(method, instance, label)
    if method == nil then
        return false, label .. " unavailable"
    end
    if instance == nil then
        return false, label .. " GUI instance unavailable"
    end

    local ok, value = pcall(function()
        return method:call(instance)
    end)
    if not ok then
        CommitGuard.rollback_method_errors = CommitGuard.rollback_method_errors + 1
        err(string.format(
            "EQUIPMENT_ROLLBACK_METHOD_ERROR method=%s count=%d error=%s",
            tostring(label),
            CommitGuard.rollback_method_errors,
            tostring(value)
        ))
        return false, tostring(value)
    end
    return true, nil
end

local function request_rollback(gui, reason)
    CommitGuard.rollback_requests = CommitGuard.rollback_requests + 1

    -- sendEquipCancelToPl is the player-facing cancellation path.  The reset
    -- then refreshes GUI080001's working equipment set from the restored state.
    local cancel_ok, cancel_error = call_instance_method(
        CommitGuard.cancel_method, gui, "sendEquipCancelToPl()"
    )
    local reset_ok, reset_error = call_instance_method(
        CommitGuard.reset_method, gui, "resetCurrentEquipSet()"
    )

    CommitGuard.last_rollback_result = string.format(
        "cancel=%s reset=%s",
        tostring(cancel_ok),
        tostring(reset_ok)
    )

    info(string.format(
        "EQUIPMENT_ROLLBACK_REQUESTED count=%d cancel=%s reset=%s reason=%s",
        CommitGuard.rollback_requests,
        tostring(cancel_ok),
        tostring(reset_ok),
        tostring(reason or "equipment rarity locked")
    ))

    if cancel_error ~= nil then
        info("EQUIPMENT_ROLLBACK_CANCEL_DETAIL " .. tostring(cancel_error))
    end
    if reset_error ~= nil then
        info("EQUIPMENT_ROLLBACK_RESET_DETAIL " .. tostring(reset_error))
    end

    -- Give Wilds several frames to propagate CreateInfo/model state before the
    -- verification read.  This is diagnostic only; the rollback itself already
    -- happened through the two game methods above.
    CommitGuard.verify_delay_frames = 8
end

function CommitGuard.install(equipment_module)
    if CommitGuard.installed then return true end
    if type(equipment_module) ~= "table"
        or type(equipment_module.can_close_equipment_menu) ~= "function" then
        CommitGuard.install_error = "Equipment.can_close_equipment_menu unavailable"
        err("EQUIPMENT_COMMIT_GUARD_NOT_INSTALLED: " .. CommitGuard.install_error)
        return false
    end

    CommitGuard.Equipment = equipment_module
    CommitGuard.commit_method = find_method("app.GUI080001", "sendEquipIndexToPl()")
    CommitGuard.cancel_method = find_method("app.GUI080001", "sendEquipCancelToPl()")
    CommitGuard.reset_method = find_method("app.GUI080001", "resetCurrentEquipSet()")

    if CommitGuard.commit_method == nil then
        CommitGuard.install_error = "app.GUI080001.sendEquipIndexToPl() unavailable"
        err("EQUIPMENT_COMMIT_GUARD_NOT_INSTALLED: " .. CommitGuard.install_error)
        return false
    end

    if CommitGuard.cancel_method == nil then
        err("EQUIPMENT_ROLLBACK_METHOD_MISSING method=app.GUI080001.sendEquipCancelToPl()")
    end
    if CommitGuard.reset_method == nil then
        err("EQUIPMENT_ROLLBACK_METHOD_MISSING method=app.GUI080001.resetCurrentEquipSet()")
    end

    sdk.hook(CommitGuard.commit_method, function(args)
        local pre_result = sdk.PreHookResult.CALL_ORIGINAL
        local ok, hook_error = pcall(function()
            local gui = managed(args[2])

            -- 0 is the hunter equipment-change path observed by runtime probes.
            -- Never interfere with Palico/unknown GUI variants.
            local change_type = field_number(gui, "_EquipChangeType")
            if change_type ~= nil and change_type ~= 0 then return end

            if type(CommitGuard.Equipment.is_armed) == "function"
                and not CommitGuard.Equipment.is_armed() then
                return
            end

            -- Notifications.bind_equipment wraps this function, so a rejected
            -- selection automatically receives the normal EQUIPMENT LOCKED toast.
            local allowed, reason = CommitGuard.Equipment.can_close_equipment_menu()
            if allowed == false then
                CommitGuard.blocked_commits = CommitGuard.blocked_commits + 1
                CommitGuard.last_block_reason = reason or "equipment rarity locked"

                info(string.format(
                    "EQUIPMENT_COMMIT_BLOCKED count=%d change_type=%s reason=%s",
                    CommitGuard.blocked_commits,
                    tostring(change_type),
                    tostring(CommitGuard.last_block_reason)
                ))

                -- 9h proved SKIP_ORIGINAL by itself does not restore CreateInfo.
                -- Ask Wilds to cancel/reset its temporary equipment state before
                -- returning from the commit hook.
                request_rollback(gui, CommitGuard.last_block_reason)
                pre_result = sdk.PreHookResult.SKIP_ORIGINAL
            end
        end)

        if not ok then
            err("equipment commit hook: " .. tostring(hook_error))
        end
        return pre_result
    end, nil)

    CommitGuard.installed = true
    CommitGuard.install_error = nil
    info(string.format(
        "EQUIPMENT_COMMIT_GUARD_INSTALLED method=app.GUI080001.sendEquipIndexToPl() cancel=%s reset=%s",
        tostring(CommitGuard.cancel_method ~= nil),
        tostring(CommitGuard.reset_method ~= nil)
    ))
    return true
end

function CommitGuard.update()
    if CommitGuard.verify_delay_frames <= 0 then return end
    CommitGuard.verify_delay_frames = CommitGuard.verify_delay_frames - 1
    if CommitGuard.verify_delay_frames > 0 then return end

    if CommitGuard.Equipment == nil or type(CommitGuard.Equipment.refresh) ~= "function" then
        return
    end

    local state = CommitGuard.Equipment.refresh()
    local status = state and state.status or "UNKNOWN"
    local reason = state and state.last_reason or nil

    if status == "OK" then
        CommitGuard.rollback_confirmed = CommitGuard.rollback_confirmed + 1
        CommitGuard.last_rollback_result = "confirmed OK"
        info(string.format(
            "EQUIPMENT_ROLLBACK_CONFIRMED count=%d status=%s",
            CommitGuard.rollback_confirmed,
            tostring(status)
        ))
    else
        CommitGuard.rollback_failed = CommitGuard.rollback_failed + 1
        CommitGuard.last_rollback_result = "verification " .. tostring(status)
        info(string.format(
            "EQUIPMENT_ROLLBACK_UNCONFIRMED count=%d status=%s reason=%s",
            CommitGuard.rollback_failed,
            tostring(status),
            tostring(reason or "-")
        ))
    end
end

function CommitGuard.draw_ui()
    imgui.text(
        "Equipment commit guard: "
        .. (CommitGuard.installed and "installed" or "not installed")
    )
    imgui.text("Blocked equipment commits: " .. tostring(CommitGuard.blocked_commits))
    imgui.text("Rollback requests: " .. tostring(CommitGuard.rollback_requests))
    imgui.text("Rollback confirmed OK: " .. tostring(CommitGuard.rollback_confirmed))
    imgui.text("Rollback unconfirmed: " .. tostring(CommitGuard.rollback_failed))
    imgui.text("Rollback method errors: " .. tostring(CommitGuard.rollback_method_errors))
    if CommitGuard.last_rollback_result ~= nil then
        imgui.text("Last rollback result: " .. tostring(CommitGuard.last_rollback_result))
    end
    if CommitGuard.install_error ~= nil then
        imgui.text("Equipment commit guard error: " .. tostring(CommitGuard.install_error))
    end
end

return CommitGuard
