-- MHWilds Archipelago - Step 16 transition/cutscene scout
-- DEBUG ONLY / READ ONLY. Never packaged in a release.
-- Captures DemoMediator event IDs plus fast-travel/action schema so unknown
-- story walk/ride transitions can be classified without forcing unsafe skips.

local OUTPUT_FILE = "MHWildsAP_step16_transition_scout.json"
local PREFIX = "[MHWildsAP Step16 TransitionScout] "

local TYPE_NAMES = {
    "app.DemoMediator",
    "ace.DemoMediatorBase.cParamBase",
    "app.QuestDirector",
    "app.cQuestDirector",
    "app.PlayerManager",

    -- Main-story on-rails Seikret / navigation candidates. Static MHWS action
    -- data contains these exact classes; they are intentionally scout-only
    -- until one live story transition proves the safe boundary.
    "app.PlayerCommonAction.cNaviMove",
    "app.PlayerCommonAction.cPorterRideNPCGeneral",
    "app.PlayerCommonSubAction.cPorterRideNPCGeneral",
    "app.PorterCommonSubAction.cAutoMoveReaction",
    "app.PlayerCommonAction.cPorterRideStart",
    "app.PlayerCommonAction.cPorterRideWalk",
    "app.PlayerCommonAction.cPorterRideRun",
    "app.PlayerCommonAction.cPorterRideDash",
    "app.NpcGoaTreeEvaluators.cCheckStoryMoveSpeed_Param",

    "app.PlayerCommonAction.cFastTravelGo",
    "app.PlayerCommonAction.cPorterRideFastTravelGo",
    "app.PlayerCommonAction.cPorterRideYokuryuuFastTravel",
    "app.PlayerCommonAction.cPorterNoRideFastTravelGo",
    "ace.cFadeController",
    "app.CameraManager",
}

local state = {
    events = {},
    schemas = {},
    hooks = {},
    last_error = nil,
    dirty = false,
    frame = 0,
    last_riding = nil,
    story_call_last = {},
}

local function info(message) log.info(PREFIX .. tostring(message)) end
local function quiet(fn)
    local ok, value = pcall(fn)
    if not ok then return nil end
    return value
end

local function method_signature(method)
    local name = quiet(function() return method:get_name() end) or "?"
    local params = {}
    local values = quiet(function() return method:get_param_types() end)
    if values ~= nil then
        pcall(function()
            for _, pt in pairs(values) do
                params[#params + 1] = quiet(function() return pt:get_full_name() end) or "?"
            end
        end)
    end
    return tostring(name) .. "(" .. table.concat(params, ", ") .. ")"
end

local function scan_type(type_name)
    local td = sdk.find_type_definition(type_name)
    if td == nil then return {found=false} end
    local out = {found=true, methods={}, fields={}}
    local methods = quiet(function() return td:get_methods() end)
    if methods ~= nil then
        pcall(function()
            for _, method in pairs(methods) do
                out.methods[#out.methods + 1] = method_signature(method)
            end
        end)
    end
    table.sort(out.methods)
    local fields = quiet(function() return td:get_fields() end)
    if fields ~= nil then
        pcall(function()
            for _, field in pairs(fields) do
                local name = quiet(function() return field:get_name() end) or "?"
                local ft = quiet(function() return field:get_type() end)
                local type_full = ft and quiet(function() return ft:get_full_name() end) or "?"
                out.fields[#out.fields + 1] = tostring(name) .. ":" .. tostring(type_full)
            end
        end)
    end
    table.sort(out.fields)
    return out
end

local function append(kind, data)
    data = data or {}
    data.kind = kind
    data.time = os.clock()
    state.events[#state.events + 1] = data
    while #state.events > 400 do table.remove(state.events, 1) end
    state.dirty = true
    info(kind .. " " .. json.dump_string(data))
end

local function current_story_snapshot()
    local out = {}

    local player_manager = quiet(function()
        return sdk.get_managed_singleton("app.PlayerManager")
    end)
    if player_manager ~= nil then
        local player = quiet(function() return player_manager:call("getMasterPlayer()") end)
            or quiet(function() return player_manager:call("getMasterPlayer") end)
        if player ~= nil then
            out.porter_riding = quiet(function() return player:call("get_IsPorterRiding()") end)
                or quiet(function() return player:call("get_IsPorterRiding") end)
        end
        out.network_position = quiet(function()
            return player_manager:call("get_CurrentNetworkPosition()")
        end)
    end

    local director = quiet(function()
        return sdk.get_managed_singleton("app.cQuestDirector")
    end)
    if director ~= nil then
        out.active_quest = quiet(function() return director:call("get_IsActiveQuest()") end)
        out.auto_accept = quiet(function() return director:call("get_IsAutoAccept()") end)
        out.go_mission_id = tonumber(quiet(function()
            return director:call("get_GoQuestMissionID()")
        end))
        out.active_mission_id = tonumber(quiet(function()
            return director:call("getActiveMissionID()")
        end))
        out.active_mission_type = tonumber(quiet(function()
            return director:call("getActiveMissionType()")
        end))
        out.playing = quiet(function() return director:call("isPlayingQuest()") end)
        out.go_seamless = quiet(function() return director:call("IsGoSeamless()") end)
        local flow = quiet(function() return director:call("get_CurFlow()") end)
        local flow_td = flow and quiet(function() return flow:get_type_definition() end) or nil
        out.quest_flow = flow_td and quiet(function() return flow_td:get_full_name() end) or nil
    end

    return out
end

local function install_demo()
    local td = sdk.find_type_definition("app.DemoMediator")
    local param_td = sdk.find_type_definition("ace.DemoMediatorBase.cParamBase")
    if td == nil or param_td == nil then return end
    local current = td:get_method("get_CurrentTimelineEventID")
    local get_id = param_td:get_method("get_ID")
    local start = td:get_method("onPlayStart(ace.DemoMediatorBase.cParamBase)") or td:get_method("onPlayStart")
    local unload = td:get_method("unload")
    local skip_end = td:get_method("notifyCutSkipEnd")

    if start ~= nil then
        sdk.hook(start, function(args)
            local obj = quiet(function() return sdk.to_managed_object(args[2]) end)
            local param_id = get_id and quiet(function() return get_id:call(args[3]) end) or nil
            local current_id = current and obj and quiet(function() return current:call(obj) end) or nil
            append("DEMO_START", {param_id=tonumber(param_id), current_id=tonumber(current_id)})
            return sdk.PreHookResult.CALL_ORIGINAL
        end, nil)
        state.hooks[#state.hooks+1] = "DemoMediator.onPlayStart"
    end
    if skip_end ~= nil then
        sdk.hook(skip_end, function(args)
            local obj = quiet(function() return sdk.to_managed_object(args[2]) end)
            local current_id = current and obj and quiet(function() return current:call(obj) end) or nil
            append("DEMO_SKIP_END", {current_id=tonumber(current_id)})
            return sdk.PreHookResult.CALL_ORIGINAL
        end, nil)
        state.hooks[#state.hooks+1] = "DemoMediator.notifyCutSkipEnd"
    end
    if unload ~= nil then
        sdk.hook(unload, function(args)
            local obj = quiet(function() return sdk.to_managed_object(args[2]) end)
            local current_id = current and obj and quiet(function() return current:call(obj) end) or nil
            append("DEMO_UNLOAD", {current_id=tonumber(current_id)})
            return sdk.PreHookResult.CALL_ORIGINAL
        end, nil)
        state.hooks[#state.hooks+1] = "DemoMediator.unload"
    end
end


local STORY_RIDE_TYPES = {
    "app.PlayerCommonAction.cNaviMove",
    "app.PlayerCommonAction.cPorterRideNPCGeneral",
    "app.PlayerCommonSubAction.cPorterRideNPCGeneral",
    "app.PorterCommonSubAction.cAutoMoveReaction",
    "app.PlayerCommonAction.cPorterRideStart",
    "app.PlayerCommonAction.cPorterRideWalk",
    "app.PlayerCommonAction.cPorterRideRun",
    "app.PlayerCommonAction.cPorterRideDash",
}

local STORY_METHOD_WORDS = {
    "story", "navi", "auto", "route", "path", "target", "destination",
    "start", "enter", "end", "exit", "finish", "setup",
}

local function declaring_type_name(method)
    local td = quiet(function() return method:get_declaring_type() end)
    return td and quiet(function() return td:get_full_name() end) or nil
end

local function story_method_candidate(method, type_name)
    if declaring_type_name(method) ~= type_name then return false end
    local name = tostring(quiet(function() return method:get_name() end) or ""):lower()
    if name == "" or name == "update" or name == "lateupdate" then return false end
    for _, word in ipairs(STORY_METHOD_WORDS) do
        if name:find(word, 1, true) ~= nil then return true end
    end
    return false
end

local function install_story_ride_observers(type_name)
    local td = sdk.find_type_definition(type_name)
    if td == nil then return 0 end
    local methods = quiet(function() return td:get_methods() end)
    if methods == nil then return 0 end

    local installed = 0
    pcall(function()
        for _, method in pairs(methods) do
            if installed < 24 and story_method_candidate(method, type_name) then
                local signature = method_signature(method)
                local key = type_name .. "." .. signature
                sdk.hook(method, function()
                    local now = os.clock()
                    local last = state.story_call_last[key] or -100
                    if now - last >= 0.20 then
                        state.story_call_last[key] = now
                        local snapshot = current_story_snapshot()
                        snapshot.type = type_name
                        snapshot.method = signature
                        append("STORY_RIDE_CALL", snapshot)
                    end
                    return sdk.PreHookResult.CALL_ORIGINAL
                end, nil)
                state.hooks[#state.hooks + 1] = key
                installed = installed + 1
            end
        end
    end)
    return installed
end

local function install_seamless_story_hook()
    local td = sdk.find_type_definition("app.PlayerManager")
    local method = td and td:get_method("evSeamlessQuestStart(app.MissionIDList.ID)") or nil
    if method == nil then return false end
    sdk.hook(method, function(args)
        local snapshot = current_story_snapshot()
        snapshot.mission_id = tonumber(args[3])
        append("SEAMLESS_QUEST_START", snapshot)
        return sdk.PreHookResult.CALL_ORIGINAL
    end, nil)
    state.hooks[#state.hooks + 1] = "PlayerManager.evSeamlessQuestStart"
    return true
end

local function install_fast_travel(type_name)
    local td = sdk.find_type_definition(type_name)
    if td == nil then return end
    for _, method_name in ipairs({"setupArrivalInfo", "departure", "startFTFade"}) do
        local method = td:get_method(method_name)
        if method ~= nil then
            sdk.hook(method, function()
                append("FAST_TRAVEL_CALL", {type=type_name, method=method_name})
                return sdk.PreHookResult.CALL_ORIGINAL
            end, nil)
            state.hooks[#state.hooks+1] = type_name .. "." .. method_name
        end
    end
end

local function save_output()
    local ok, result = pcall(function()
        return json.dump_file(OUTPUT_FILE, {
            hooks=state.hooks,
            events=state.events,
            schemas=state.schemas,
        })
    end)
    if not ok then
        state.last_error = tostring(result)
        return false
    end
    state.dirty = false
    return true
end

local function scan()
    state.schemas = {}
    for _, type_name in ipairs(TYPE_NAMES) do
        state.schemas[type_name] = scan_type(type_name)
    end
    if not save_output() then return false end
    info("TRANSITION_SCAN_SAVED file=" .. OUTPUT_FILE
        .. " events=" .. tostring(#state.events))
    return true
end

install_demo()
install_seamless_story_hook()
local story_hook_count = 0
for _, type_name in ipairs(STORY_RIDE_TYPES) do
    story_hook_count = story_hook_count + install_story_ride_observers(type_name)
end
install_fast_travel("app.PlayerCommonAction.cFastTravelGo")
install_fast_travel("app.PlayerCommonAction.cPorterRideFastTravelGo")
install_fast_travel("app.PlayerCommonAction.cPorterRideYokuryuuFastTravel")
install_fast_travel("app.PlayerCommonAction.cPorterNoRideFastTravelGo")
scan()
info("Loaded read-only transition scout hooks=" .. tostring(#state.hooks)
    .. " story_hooks=" .. tostring(story_hook_count))

re.on_frame(function()
    state.frame = state.frame + 1

    -- Record mount-state edges. This is intentionally observation-only: a
    -- normal manual Seikret ride will also appear, while the surrounding
    -- SEAMLESS_QUEST_START/STORY_RIDE_CALL events identify story automation.
    if state.frame % 10 == 0 then
        local snapshot = current_story_snapshot()
        if snapshot.porter_riding ~= nil and snapshot.porter_riding ~= state.last_riding then
            state.last_riding = snapshot.porter_riding
            append("PORTER_RIDING_CHANGED", snapshot)
        end
    end

    if state.dirty and state.frame % 120 == 0 then
        save_output()
    end
end)

re.on_draw_ui(function()
    if imgui.tree_node("MHWilds AP - Step 16 Transition Scout [DEBUG]") then
        imgui.text("Events captured: " .. tostring(#state.events))
        imgui.text("Reproduce an unwanted MAIN-STORY on-rails Seikret segment.")
        imgui.text("The scout auto-saves; Scan also refreshes the full type schema.")
        if imgui.button("Scan / save transition JSON") then scan() end
        if state.last_error ~= nil then imgui.text("Error: " .. state.last_error) end
        imgui.tree_pop()
    end
end)
