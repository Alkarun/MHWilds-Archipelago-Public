-- Monster Hunter Wilds Archipelago - optional streamlined transitions
--
-- Uses stable/public REFramework boundaries also used by current Wilds QoL
-- scripts:
--   * app.DemoMediator.requestSkip() for a conservative allowlist of known
--     skippable/repetitive timeline events;
--   * fast-travel action departure immediately after setupArrivalInfo();
--   * QuestDirector.canPlayHuntCompleteCamera() for the local hunt-complete cam.
--
-- We intentionally do NOT force arbitrary/unskippable Demo event IDs. Skipping
-- an event the game does not consider safely skippable can bypass state changes.

local StreamlinedTransitions = {
    AP = nil,
    installed = false,
    hooks = {},
    safe_event_ids = {},
    safe_event_names = {},
    last_event_id = nil,
    last_event_name = nil,
    skipped_demos = 0,
    skipped_fast_travel = 0,
    skipped_killcams = 0,
    story_ride_window = nil,
    story_ride_speed_calls = 0,
    story_ride_speed_last = nil,
    story_ride_speed_compatible = false,
    last_error = nil,
}

local PREFIX = "[MHWildsAP Transitions] "

-- Current public Wilds QoL references use these enum members successfully.
-- Resolve by enum field name rather than numeric value so updates can remap IDs.
local SAFE_DEMO_ENUM_NAMES = {
    "evc0105", -- Omega Planetes end/event scene
    "evc0106", -- Gogmazios end/event scene
    "evc1002", -- Zoh Shia end/event scene
    "evc2001", -- Tent/Grill cooking 1
    "evc2002", -- Tent/Grill cooking 2
    "evc2003", -- Tent/Grill cooking 3
    "evc2030", -- Gemma Smithy
    "evc2033", -- Gathering Hub Smithy
}

-- Fresh-story Step16 traces identified three long, non-skippable on-rails
-- Seikret windows. Do not teleport or force action completion: only boost
-- normal Seikret locomotion while the exact observed story window is active.
-- This preserves route triggers, dialogue, gathers and mission state.
local STORY_RIDE_WINDOWS = {
    [2] = 4,   -- Ch.1 desert ride -> before Chatacabra sequence
    [5] = 100, -- post-Chatacabra ride / honey -> Kunafa arrival
    [9] = 10,  -- Kunafa/base-camp -> Scarlet Forest transition
}
-- Post-Lala Barina story movement: the live trace starts Demo 12 and then
-- enters cPorterRideNPCGeneral / cPorterRideStart / cAutoMoveReaction for the
-- long scripted ride. Its exact terminal Demo is not known yet, so treat it as
-- an open-ended, timeout-bounded window and stop on the next different Demo.
local STORY_RIDE_OPEN_WINDOWS = {
    [12] = true,
}
local STORY_RIDE_SPEED_MULTIPLIER = 6.0
local STORY_RIDE_TIMEOUT_SECONDS = 300.0

local function info(message) log.info(PREFIX .. tostring(message)) end
local function err(message)
    StreamlinedTransitions.last_error = tostring(message)
    log.error(PREFIX .. tostring(message))
end

local function quiet(fn)
    local ok, value = pcall(fn)
    if not ok then return nil end
    return value
end

local function active()
    return StreamlinedTransitions.AP ~= nil
        and StreamlinedTransitions.AP.slot_connected == true
        and type(StreamlinedTransitions.AP.slot_data) == "table"
        and StreamlinedTransitions.AP.slot_data.streamlined_transitions == true
end
local function clear_story_ride_window(reason)
    local window = StreamlinedTransitions.story_ride_window
    if window == nil then return end
    info(string.format(
        "STORY_RIDE_FAST_FORWARD_END start_event=%s end_event=%s reason=%s speed_calls=%d",
        tostring(window.start_event), tostring(window.end_event), tostring(reason),
        StreamlinedTransitions.story_ride_speed_calls
    ))
    StreamlinedTransitions.story_ride_window = nil
    StreamlinedTransitions.story_ride_speed_calls = 0
    StreamlinedTransitions.story_ride_speed_last = nil
end

local function is_story_ride_start(start_event)
    start_event = tonumber(start_event)
    return start_event ~= nil
        and (STORY_RIDE_WINDOWS[start_event] ~= nil
            or STORY_RIDE_OPEN_WINDOWS[start_event] == true)
end

local function arm_story_ride_window(start_event)
    start_event = tonumber(start_event)
    -- Wilds currently declares get_DefinedActionSpeed(): app.PorterDef.SPEED_LV,
    -- an enum, NOT a System.Single. Never arm an invalid float multiplier.
    if not StreamlinedTransitions.story_ride_speed_compatible
        or not is_story_ride_start(start_event) or not active() then return false end
    local current = StreamlinedTransitions.story_ride_window
    if current ~= nil and current.start_event == start_event then return true end

    local finish = STORY_RIDE_WINDOWS[start_event]
    StreamlinedTransitions.story_ride_window = {
        start_event = start_event,
        end_event = finish ~= nil and tonumber(finish) or nil,
        armed_at = os.clock(),
    }
    StreamlinedTransitions.story_ride_speed_calls = 0
    StreamlinedTransitions.story_ride_speed_last = nil
    info(string.format(
        "STORY_RIDE_FAST_FORWARD_ARMED start_event=%d end_event=%s multiplier=%.1f safe_mode=speed_only no_teleport=true no_action_skip=true",
        start_event, tostring(finish), STORY_RIDE_SPEED_MULTIPLIER
    ))
    return true
end

local function story_ride_active()
    if not active() then
        clear_story_ride_window("option_inactive")
        return false
    end
    local window = StreamlinedTransitions.story_ride_window
    if window == nil then return false end
    if os.clock() - (window.armed_at or os.clock()) > STORY_RIDE_TIMEOUT_SECONDS then
        clear_story_ride_window("timeout")
        return false
    end
    return true
end

local function resolve_safe_demo_ids(demo_td)
    local current_method = demo_td and demo_td:get_method("get_CurrentTimelineEventID") or nil
    local enum_td = current_method and current_method:get_return_type() or nil
    if enum_td == nil then return 0 end

    local count = 0
    for _, name in ipairs(SAFE_DEMO_ENUM_NAMES) do
        local enum_field = quiet(function() return enum_td:get_field(name) end)
        local value = enum_field and quiet(function() return enum_field:get_data(nil) end) or nil
        if type(value) == "number" then
            StreamlinedTransitions.safe_event_ids[value] = true
            StreamlinedTransitions.safe_event_names[value] = name
            count = count + 1
        end
    end
    return count
end

local function install_demo_hooks()
    local td = sdk.find_type_definition("app.DemoMediator")
    local param_td = sdk.find_type_definition("ace.DemoMediatorBase.cParamBase")
    if td == nil or param_td == nil then
        return false, "DemoMediator types unavailable"
    end

    local on_start = td:get_method("onPlayStart(ace.DemoMediatorBase.cParamBase)")
        or td:get_method("onPlayStart")
    local notify_skip_end = td:get_method("notifyCutSkipEnd")
    local request_skip = td:get_method("requestSkip")
    local current_id = td:get_method("get_CurrentTimelineEventID")
    local get_id = param_td:get_method("get_ID")
    if on_start == nil or request_skip == nil or current_id == nil or get_id == nil then
        return false, "DemoMediator skip methods incomplete"
    end

    local resolved = resolve_safe_demo_ids(td)
    local pending_start = nil
    sdk.hook(
        on_start,
        function(args)
            if not active() then return sdk.PreHookResult.CALL_ORIGINAL end
            local id = quiet(function() return get_id:call(args[3]) end)
            StreamlinedTransitions.last_event_id = tonumber(id)
            StreamlinedTransitions.last_event_name =
                StreamlinedTransitions.safe_event_names[tonumber(id)]

            local numeric_id = tonumber(id)
            local story_window = StreamlinedTransitions.story_ride_window
            if story_window ~= nil then
                if story_window.end_event ~= nil and numeric_id == story_window.end_event then
                    clear_story_ride_window("end_demo_started")
                elseif story_window.end_event == nil
                    and numeric_id ~= nil
                    and numeric_id ~= story_window.start_event then
                    clear_story_ride_window("next_demo_started")
                end
            end

            -- Non-skippable story transitions do not reliably call
            -- notifyCutSkipEnd(). Arm from the actual Demo start boundary.
            if is_story_ride_start(numeric_id) then
                arm_story_ride_window(numeric_id)
            end

            if StreamlinedTransitions.safe_event_ids[numeric_id] == true then
                pending_start = args[2]
            end
            return sdk.PreHookResult.CALL_ORIGINAL
        end,
        function(retval)
            local ptr = pending_start
            pending_start = nil
            if ptr ~= nil and active() then
                local self_obj = quiet(function() return sdk.to_managed_object(ptr) end)
                if self_obj ~= nil then
                    local ok = pcall(function() request_skip:call(self_obj) end)
                    if ok then
                        StreamlinedTransitions.skipped_demos =
                            StreamlinedTransitions.skipped_demos + 1
                    end
                end
            end
            return retval
        end
    )
    StreamlinedTransitions.hooks[#StreamlinedTransitions.hooks + 1] = "DemoMediator.onPlayStart"

    if notify_skip_end ~= nil then
        local pending_chain = nil
        local pending_story_start = nil
        sdk.hook(
            notify_skip_end,
            function(args)
                if not active() then return sdk.PreHookResult.CALL_ORIGINAL end
                local self_obj = quiet(function() return sdk.to_managed_object(args[2]) end)
                local id = self_obj and quiet(function() return current_id:call(self_obj) end) or nil
                local numeric_id = tonumber(id)
                if StreamlinedTransitions.safe_event_ids[numeric_id] == true then
                    pending_chain = args[2]
                end
                if is_story_ride_start(numeric_id) then
                    pending_story_start = numeric_id
                end
                return sdk.PreHookResult.CALL_ORIGINAL
            end,
            function(retval)
                local ptr = pending_chain
                pending_chain = nil
                if ptr ~= nil and active() then
                    local self_obj = quiet(function() return sdk.to_managed_object(ptr) end)
                    if self_obj ~= nil then
                        quiet(function() request_skip:call(self_obj) end)
                    end
                end

                local story_start = pending_story_start
                pending_story_start = nil
                if story_start ~= nil and active() then
                    arm_story_ride_window(story_start)
                end
                return retval
            end
        )
        StreamlinedTransitions.hooks[#StreamlinedTransitions.hooks + 1] =
            "DemoMediator.notifyCutSkipEnd"
    end

    info("TRANSITION_DEMO_HOOKS ready=true safe_event_enum_members=" .. tostring(resolved))
    return true
end

local function install_fast_travel_hook(type_name, arrival_name, finish_name, finish_arg)
    local td = sdk.find_type_definition(type_name)
    if td == nil then return false end
    local arrival = td:get_method(arrival_name)
    local finish = td:get_method(finish_name)
    if arrival == nil or finish == nil then return false end

    local pending = nil
    sdk.hook(
        arrival,
        function(args)
            if active() then pending = args[2] end
            return sdk.PreHookResult.CALL_ORIGINAL
        end,
        function(retval)
            local ptr = pending
            pending = nil
            if ptr ~= nil and active() then
                local self_obj = quiet(function() return sdk.to_managed_object(ptr) end)
                if self_obj ~= nil then
                    local ok
                    if finish_arg == nil then
                        ok = pcall(function() finish:call(self_obj) end)
                    else
                        ok = pcall(function() finish:call(self_obj, finish_arg) end)
                    end
                    if ok then
                        StreamlinedTransitions.skipped_fast_travel =
                            StreamlinedTransitions.skipped_fast_travel + 1
                    end
                end
            end
            return retval
        end
    )
    StreamlinedTransitions.hooks[#StreamlinedTransitions.hooks + 1] =
        type_name .. "." .. arrival_name
    return true
end

local function install_fast_travel_hooks()
    local count = 0
    if install_fast_travel_hook(
        "app.PlayerCommonAction.cFastTravelGo", "setupArrivalInfo", "departure"
    ) then count = count + 1 end
    if install_fast_travel_hook(
        "app.PlayerCommonAction.cPorterRideFastTravelGo", "setupArrivalInfo", "departure"
    ) then count = count + 1 end
    if install_fast_travel_hook(
        "app.PlayerCommonAction.cPorterRideYokuryuuFastTravel",
        "setupArrivalInfo", "departure"
    ) then count = count + 1 end
    if install_fast_travel_hook(
        "app.PlayerCommonAction.cPorterNoRideFastTravelGo",
        "setupArrivalInfo", "startFTFade(System.Boolean)", true
    ) then count = count + 1 end
    info("TRANSITION_FAST_TRAVEL_HOOKS installed=" .. tostring(count))
    return count > 0
end

local function install_story_ride_speed_hook(type_name)
    local td = sdk.find_type_definition(type_name)
    local method = td and td:get_method("get_DefinedActionSpeed") or nil
    if method == nil then return false end
    local return_type = quiet(function() return method:get_return_type() end)
    local return_name = return_type and quiet(function()
        return return_type:get_full_name()
    end) or "UNKNOWN"
    if return_name ~= "System.Single" then
        info(string.format("STORY_RIDE_SPEED_UNSUPPORTED type=%s return=%s expected=System.Single no_unsafe_float_override=true",
            tostring(type_name), tostring(return_name)))
        return false
    end

    sdk.hook(
        method,
        function()
            return sdk.PreHookResult.CALL_ORIGINAL
        end,
        function(retval)
            if not story_ride_active() then return retval end
            local base = quiet(function() return sdk.to_float(retval) end)
            if type(base) ~= "number" or base <= 0 then return retval end

            local boosted = base * STORY_RIDE_SPEED_MULTIPLIER
            StreamlinedTransitions.story_ride_speed_calls =
                StreamlinedTransitions.story_ride_speed_calls + 1

            local sig = tostring(type_name) .. ":" .. string.format("%.3f", base)
            if sig ~= StreamlinedTransitions.story_ride_speed_last then
                StreamlinedTransitions.story_ride_speed_last = sig
                info(string.format(
                    "STORY_RIDE_SPEED type=%s base=%.3f boosted=%.3f multiplier=%.1f",
                    tostring(type_name), base, boosted, STORY_RIDE_SPEED_MULTIPLIER
                ))
            end
            return sdk.float_to_ptr(boosted)
        end
    )
    StreamlinedTransitions.hooks[#StreamlinedTransitions.hooks + 1] =
        type_name .. ".get_DefinedActionSpeed"
    return true
end

local function install_story_ride_speed_hooks()
    local count = 0
    for _, type_name in ipairs({
        "app.PlayerCommonAction.cPorterRideWalk",
        "app.PlayerCommonAction.cPorterRideRun",
        "app.PlayerCommonAction.cPorterRideDash",
    }) do
        if install_story_ride_speed_hook(type_name) then count = count + 1 end
    end
    StreamlinedTransitions.story_ride_speed_compatible = count > 0
    info("STORY_RIDE_SPEED_HOOKS installed=" .. tostring(count)
        .. " multiplier=" .. tostring(STORY_RIDE_SPEED_MULTIPLIER)
        .. " enum_return_requires_explicit_speed_level_experiment=true")
    return count > 0
end

local function install_killcam_hook()
    local td = sdk.find_type_definition("app.cQuestDirector")
    local method = td and td:get_method("canPlayHuntCompleteCamera") or nil
    if method == nil then return false end

    sdk.hook(
        method,
        function()
            if active() then return sdk.PreHookResult.SKIP_ORIGINAL end
            return sdk.PreHookResult.CALL_ORIGINAL
        end,
        function(retval)
            if active() then
                StreamlinedTransitions.skipped_killcams =
                    StreamlinedTransitions.skipped_killcams + 1
                return sdk.to_ptr(false)
            end
            return retval
        end
    )
    StreamlinedTransitions.hooks[#StreamlinedTransitions.hooks + 1] =
        "QuestDirector.canPlayHuntCompleteCamera"
    return true
end

function StreamlinedTransitions.initialize(ap_core)
    StreamlinedTransitions.AP = ap_core
    if StreamlinedTransitions.installed then return end

    local demo_ok, demo_error = install_demo_hooks()
    local travel_ok = install_fast_travel_hooks()
    local story_ride_ok = install_story_ride_speed_hooks()
    local killcam_ok = install_killcam_hook()
    StreamlinedTransitions.installed = demo_ok or travel_ok or story_ride_ok or killcam_ok

    if not demo_ok then
        err("TRANSITION_DEMO_UNAVAILABLE reason=" .. tostring(demo_error))
    end
    info(string.format(
        "TRANSITION_POLICY installed=%s demo=%s fast_travel=%s story_ride_speed=%s killcam=%s arbitrary_event_ids=false story_ride_teleport=false",
        tostring(StreamlinedTransitions.installed),
        tostring(demo_ok), tostring(travel_ok), tostring(story_ride_ok), tostring(killcam_ok)
    ))
end

function StreamlinedTransitions.update()
    -- Hook-driven. Kept for the common client lifecycle.
end

function StreamlinedTransitions.draw_ui()
    local configured = StreamlinedTransitions.AP
        and type(StreamlinedTransitions.AP.slot_data) == "table"
        and StreamlinedTransitions.AP.slot_data.streamlined_transitions == true
    imgui.text("Streamlined transitions: " .. tostring(configured and "enabled" or "disabled"))
    imgui.text(string.format(
        "Skipped: demos=%d fast-travel=%d killcams=%d",
        StreamlinedTransitions.skipped_demos,
        StreamlinedTransitions.skipped_fast_travel,
        StreamlinedTransitions.skipped_killcams
    ))
    if StreamlinedTransitions.last_event_id ~= nil then
        imgui.text("Last Demo event: " .. tostring(StreamlinedTransitions.last_event_id)
            .. " (" .. tostring(StreamlinedTransitions.last_event_name or "not allowlisted") .. ")")
    end
    local story_window = StreamlinedTransitions.story_ride_window
    imgui.text("Story Seikret fast-forward: " .. tostring(story_window ~= nil
        and ("ACTIVE " .. tostring(story_window.start_event) .. "->" .. tostring(story_window.end_event)
            .. " x" .. tostring(STORY_RIDE_SPEED_MULTIPLIER))
        or "idle"))
    imgui.text("Story ride acceleration: " .. tostring(
        StreamlinedTransitions.story_ride_speed_compatible and "float hook available"
        or "not available (enum SPEED_LV; use experimental Story Rails Lab)"))
    imgui.text("No teleport/action skip; first-play story unaffected when option disabled")
    imgui.text("Unknown/unskippable event IDs are never forced")
    if StreamlinedTransitions.last_error ~= nil then
        imgui.text("Transition hook note: " .. tostring(StreamlinedTransitions.last_error))
    end
end

return StreamlinedTransitions
