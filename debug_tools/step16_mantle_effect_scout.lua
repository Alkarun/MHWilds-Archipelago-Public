-- Monster Hunter Wilds Archipelago - Step 16 Evasion Mantle effect scout
-- DEBUG ONLY / READ ONLY.
--
-- Verifies the gameplay effect independently from AP ownership/equip logic.
-- Wilds exposes an exact mcActiveSkillController.startAskill004PowerBuff()
-- boundary for Evasion Mantle just-dodges, plus getCalcAttackRate().

local OUTPUT = "MHWildsAP_step16_mantle_effect_scout.json"
local PREFIX = "[MHWildsAP Step16 MantleEffectScout] "

local state = {
    events = {},
    hooks = {},
    buff_count = 0,
    buff_active_until = 0.0,
    last_attack_rate = nil,
    last_error = nil,
}

local function info(msg) log.info(PREFIX .. tostring(msg)) end
local function quiet(fn)
    local ok, value = pcall(fn)
    if not ok then return nil end
    return value
end

local function managed(ptr)
    if ptr == nil then return nil end
    return quiet(function() return sdk.to_managed_object(ptr) end)
end

local function local_controller(controller)
    if controller == nil then return false end
    local hunter = quiet(function() return controller:get_field("_Hunter") end)
    if hunter == nil then return false end
    local is_master = quiet(function() return hunter:get_IsMaster() end)
    return is_master ~= false
end

local function skill_entry(controller, index)
    local skills = controller and quiet(function() return controller:get_field("_ActiveSkills") end) or nil
    if skills == nil then return nil end
    return quiet(function() return skills[index] end)
        or quiet(function() return skills:get_element(index) end)
        or quiet(function() return skills:get_Item(index) end)
end

local function snapshot(controller)
    if controller == nil then return nil end
    local evasion = skill_entry(controller, 3)
    return {
        current_skill = quiet(function() return controller:get_field("_CurrentSkillType") end),
        reserve_skill = quiet(function() return controller:get_field("_ReserveSkillType") end),
        phase = quiet(function() return controller:get_field("_Phase") end),
        general_timer = quiet(function() return controller:get_field("_GeneralTimer") end),
        general_timer2 = quiet(function() return controller:get_field("_GeneralTimer2") end),
        general_timer3 = quiet(function() return controller:get_field("_GeneralTimer3") end),
        evasion = evasion and {
            is_use = quiet(function() return evasion:get_IsUse() end),
            timer = quiet(function() return evasion:get_Timer() end),
            cool_timer = quiet(function() return evasion:get_CoolTimer() end),
            max_effective_time = quiet(function() return evasion:get_MaxEffectiveTime() end),
        } or nil,
    }
end

local function write_output()
    local ok, result = pcall(function()
        return json.dump_file(OUTPUT, {
            debug_only = true,
            read_only = true,
            purpose = "Verify Evasion Mantle A_SKILL_004 just-dodge power buff and attack multiplier",
            hooks = state.hooks,
            buff_count = state.buff_count,
            events = state.events,
            last_error = state.last_error,
        }, 2)
    end)
    if not ok or result == false then
        state.last_error = tostring(result)
        return false
    end
    return true
end

local function append(kind, controller, extra)
    local event = extra or {}
    event.kind = kind
    event.time = os.clock()
    event.controller = snapshot(controller)
    state.events[#state.events + 1] = event
    while #state.events > 120 do table.remove(state.events, 1) end
    info(kind .. " " .. json.dump_string(event))
    write_output()
end

local function install_simple_controller_hook(method_name, kind)
    local td = sdk.find_type_definition("app.mcActiveSkillController")
    local method = td and td:get_method(method_name) or nil
    if method == nil then
        info("HOOK_UNAVAILABLE method=" .. tostring(method_name))
        return false
    end
    sdk.hook(method, function(args)
        local controller = managed(args[2])
        if local_controller(controller) then
            append(kind, controller, nil)
        end
        return sdk.PreHookResult.CALL_ORIGINAL
    end, nil)
    state.hooks[#state.hooks + 1] = method_name
    return true
end

local function install_power_buff_hook()
    local td = sdk.find_type_definition("app.mcActiveSkillController")
    local method = td and td:get_method("startAskill004PowerBuff()") or nil
    if method == nil then method = td and td:get_method("startAskill004PowerBuff") or nil end
    if method == nil then
        info("EVASION_POWER_BUFF_HOOK_UNAVAILABLE")
        return false
    end

    local pending = nil
    sdk.hook(method, function(args)
        local controller = managed(args[2])
        if local_controller(controller) then
            pending = controller
            append("EVASION_POWER_BUFF_PRE", controller, nil)
        else
            pending = nil
        end
        return sdk.PreHookResult.CALL_ORIGINAL
    end, function(retval)
        local controller = pending
        pending = nil
        if controller ~= nil then
            state.buff_count = state.buff_count + 1
            state.buff_active_until = os.clock() + 12.0
            state.last_attack_rate = nil
            append("EVASION_POWER_BUFF_TRIGGERED", controller, {
                buff_count = state.buff_count,
                expected_vanilla_duration = 10.0,
                expected_vanilla_attack_rate = 1.2,
            })
        end
        return retval
    end)
    state.hooks[#state.hooks + 1] = "startAskill004PowerBuff()"
    return true
end

local function install_attack_rate_hook()
    local td = sdk.find_type_definition("app.mcActiveSkillController")
    local method = td and td:get_method("getCalcAttackRate(System.Boolean)") or nil
    if method == nil then
        info("EVASION_ATTACK_RATE_HOOK_UNAVAILABLE")
        return false
    end

    local pending = nil
    sdk.hook(method, function(args)
        local controller = managed(args[2])
        if os.clock() <= state.buff_active_until and local_controller(controller) then
            pending = controller
        else
            pending = nil
        end
        return sdk.PreHookResult.CALL_ORIGINAL
    end, function(retval)
        local controller = pending
        pending = nil
        if controller ~= nil then
            local rate = quiet(function() return sdk.to_float(retval) end)
            if type(rate) == "number" and rate ~= state.last_attack_rate then
                state.last_attack_rate = rate
                append("EVASION_ATTACK_RATE", controller, { rate = rate })
            end
        end
        return retval
    end)
    state.hooks[#state.hooks + 1] = "getCalcAttackRate(System.Boolean)"
    return true
end

install_power_buff_hook()
install_attack_rate_hook()
install_simple_controller_hook("createSkill004Shell()", "EVASION_SKILL004_SHELL")
write_output()
info("Loaded read-only Evasion Mantle effect scout hooks=" .. tostring(#state.hooks))

re.on_draw_ui(function()
    if imgui.tree_node("MHWilds AP - Evasion Mantle Effect Scout [DEBUG]") then
        imgui.text("Read only. Perform a just/perfect dodge while Evasion Mantle is active.")
        imgui.text("Power buff triggers: " .. tostring(state.buff_count))
        imgui.text("Last attack rate: " .. tostring(state.last_attack_rate))
        imgui.text("Output: reframework/data/" .. OUTPUT)
        if state.last_error ~= nil then imgui.text("Error: " .. tostring(state.last_error)) end
        imgui.tree_pop()
    end
end)
