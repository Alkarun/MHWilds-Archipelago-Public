-- Monster Hunter Wilds Archipelago - Quest Flow Probe v2
-- Detects ACCEPTED / STARTED / SUCCESS / FAIL / ABORT using Wilds quest-flow classes.

local MOD = "MHWildsAP Probe"
local VERSION = "0.3.0-outcome"

local state = {
    run = 0,
    accepted_id = nil,
    started_id = nil,
    reward_seen = false,
    outcome = nil,
    outcome_flow = nil,
    was_active = false,
    last_event = "BOOT",
}

local function now()
    return string.format("%.3f", os.clock())
end

local function emit(event, details)
    state.last_event = event
    local suffix = ""
    if details ~= nil and tostring(details) ~= "" then
        suffix = " | " .. tostring(details)
    end
    log.info(string.format("[%s] t=%s | %s%s", MOD, now(), event, suffix))
end

local function emit_error(where, err)
    log.error(string.format("[%s] %s | %s", MOD, tostring(where), tostring(err)))
end

local function safe(label, fn)
    local ok, value = pcall(fn)
    if not ok then
        emit_error(label, value)
        return nil
    end
    return value
end

local function type_def(name)
    return safe("find_type " .. name, function()
        return sdk.find_type_definition(name)
    end)
end

local function method(td, type_name, signature)
    if not td then
        emit("TYPE_MISSING", type_name)
        return nil
    end

    local m = safe(type_name .. "." .. signature, function()
        return td:get_method(signature)
    end)

    if m then
        emit("METHOD_OK", type_name .. "." .. signature)
    else
        emit("METHOD_MISSING", type_name .. "." .. signature)
    end

    return m
end

local function hook(label, m, pre, post)
    if not m then
        return false
    end

    local ok, err = pcall(function()
        sdk.hook(m, pre, post)
    end)

    if not ok then
        emit_error("HOOK_FAILED " .. label, err)
        return false
    end

    emit("HOOK_OK", label)
    return true
end

local function managed(arg)
    if arg == nil then
        return nil
    end

    return safe("sdk.to_managed_object", function()
        return sdk.to_managed_object(arg)
    end)
end

local function quest_id(quest)
    if not quest then
        return nil
    end

    return safe("cActiveQuestData.get_MissionId", function()
        return quest:get_MissionId()
    end)
end

local function mission_manager()
    return safe("MissionManager singleton", function()
        return sdk.get_managed_singleton("app.MissionManager")
    end)
end

local function is_active()
    local mm = mission_manager()
    if not mm then
        return nil
    end

    return safe("MissionManager.get_IsActiveQuest", function()
        return mm:get_IsActiveQuest()
    end)
end

local function current_id()
    return state.started_id or state.accepted_id
end

local function flow_name(flow)
    if not flow then
        return nil
    end

    return safe("flow type", function()
        return flow:get_type_definition():get_full_name()
    end)
end

local SUCCESS_FLOWS = {
    ["app.cQuestSuccessShowingBefore"] = true,
    ["app.cQuestSuccessShowing"] = true,
    ["app.cQuestSuccessFreePlayTime"] = true,
}

local FAIL_FLOWS = {
    ["app.cQuestFailedShowingBefore"] = true,
    ["app.cQuestFailedShowing"] = true,
}

local ABORT_FLOWS = {
    ["app.cQuestLeaveShowingBefore"] = true,
    ["app.cQuestLeaveShowing"] = true,
}

local function set_outcome(result, flow)
    if state.outcome ~= nil then
        return
    end

    state.outcome = result
    state.outcome_flow = flow

    emit(
        "QUEST_OUTCOME",
        string.format(
            "run=%d id=%s result=%s flow=%s",
            state.run,
            tostring(current_id()),
            result,
            tostring(flow)
        )
    )
end

local function inspect_flow(flow)
    local name = flow_name(flow)
    if not name then
        return
    end

    if string.find(name, "Quest", 1, true) then
        emit(
            "FLOW",
            string.format(
                "run=%d id=%s type=%s",
                state.run,
                tostring(current_id()),
                name
            )
        )
    end

    if SUCCESS_FLOWS[name] then
        set_outcome("SUCCESS", name)
    elseif FAIL_FLOWS[name] then
        set_outcome("FAIL", name)
    elseif ABORT_FLOWS[name] then
        set_outcome("ABORT", name)
    end
end

local td_director = type_def("app.cQuestDirector")
local td_playing = type_def("app.cQuestPlaying")
local td_reward = type_def("app.cQuestReward")
local td_player_manager = type_def("app.PlayerManager")

local m_accept = method(
    td_director,
    "app.cQuestDirector",
    "acceptQuest(app.cActiveQuestData, app.cQuestAcceptArg, System.Boolean, System.Boolean)"
)

local m_playing_enter = method(td_playing, "app.cQuestPlaying", "enter()")
local m_reward_enter = method(td_reward, "app.cQuestReward", "enter()")
local m_flow_changed = method(
    td_player_manager,
    "app.PlayerManager",
    "evQuestFlowChanged(app.cQuestFlowPartsBase)"
)

hook(
    "cQuestDirector.acceptQuest",
    m_accept,
    function(args)
        local quest = managed(args[3])
        local id = quest_id(quest)

        state.run = state.run + 1
        state.accepted_id = id
        state.started_id = nil
        state.reward_seen = false
        state.outcome = nil
        state.outcome_flow = nil

        local mission_type = safe("get_MissionType", function()
            return quest and quest:get_MissionType()
        end)
        local stage = safe("getStage", function()
            return quest and quest:getStage()
        end)
        local level = safe("getQuestLv", function()
            return quest and quest:getQuestLv()
        end)

        emit(
            "QUEST_ACCEPTED",
            string.format(
                "run=%d id=%s type=%s stage=%s level=%s",
                state.run,
                tostring(id),
                tostring(mission_type),
                tostring(stage),
                tostring(level)
            )
        )

        return sdk.PreHookResult.CALL_ORIGINAL
    end,
    nil
)

hook(
    "cQuestPlaying.enter",
    m_playing_enter,
    function(_args)
        state.started_id = state.accepted_id
        emit(
            "QUEST_STARTED",
            string.format(
                "run=%d id=%s active=%s",
                state.run,
                tostring(current_id()),
                tostring(is_active())
            )
        )
        return sdk.PreHookResult.CALL_ORIGINAL
    end,
    nil
)

hook(
    "cQuestReward.enter",
    m_reward_enter,
    function(_args)
        state.reward_seen = true
        emit(
            "REWARD_ENTER",
            string.format(
                "run=%d id=%s active=%s outcome=%s",
                state.run,
                tostring(current_id()),
                tostring(is_active()),
                tostring(state.outcome)
            )
        )
        return sdk.PreHookResult.CALL_ORIGINAL
    end,
    nil
)

-- Key v2 hook: Wilds exposes distinct flow classes for success/fail/leave.
hook(
    "PlayerManager.evQuestFlowChanged",
    m_flow_changed,
    function(args)
        local flow = managed(args[3])
        inspect_flow(flow)
        return sdk.PreHookResult.CALL_ORIGINAL
    end,
    nil
)

re.on_frame(function()
    local active = is_active()
    if active == nil then
        return
    end

    if active and not state.was_active then
        emit(
            "ACTIVE_TRUE",
            string.format("run=%d id=%s", state.run, tostring(current_id()))
        )
    elseif (not active) and state.was_active then
        emit(
            "QUEST_ENDED",
            string.format(
                "run=%d id=%s result=%s flow=%s reward_seen=%s",
                state.run,
                tostring(current_id()),
                tostring(state.outcome or "UNKNOWN"),
                tostring(state.outcome_flow),
                tostring(state.reward_seen)
            )
        )
    end

    state.was_active = active
end)

re.on_draw_ui(function()
    if imgui.tree_node("MHWildsAP - Quest Flow Probe v2") then
        imgui.text("Version: " .. VERSION)
        imgui.separator()
        imgui.text("Run: " .. tostring(state.run))
        imgui.text("Quest ID: " .. tostring(current_id()))
        imgui.text("Result: " .. tostring(state.outcome or "UNKNOWN"))
        imgui.text("Flow: " .. tostring(state.outcome_flow))
        imgui.text("Reward seen: " .. tostring(state.reward_seen))
        imgui.text("Mission active: " .. tostring(is_active()))
        imgui.text("Last event: " .. tostring(state.last_event))
        imgui.separator()
        imgui.text("Test SUCCESS / FAIL / ABORT.")
        imgui.tree_pop()
    end
end)

emit("BOOT", "version=" .. VERSION)
emit("READY", "Outcome detection enabled: SUCCESS / FAIL / ABORT")
