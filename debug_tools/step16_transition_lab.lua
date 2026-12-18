-- MHWilds Archipelago - Transition Lab (EXPERIMENTAL / DEBUG ONLY)
-- NOT part of the production manifest; runs independently of AP slot/seed.
-- Tests short-lived locomotion speed getters. DOES NOT skip story actions,
-- teleport, change quest flags, write game saves, or install permanent changes.
-- All speed mutations are DISABLED on launch and auto-expire after 30 seconds.

local PREFIX = "[MHWildsAP TransitionLab] "
local OUTPUT = "MHWildsAP_step16_transition_lab.json"
local MAX_EVENTS = 350
local MAX_SAMPLES = 180
local TEST_SECONDS = 30
local MAX_SPEED = 100.0  -- absolute bound for float-return overrides

local GROUPS = {
    -- Historical ×6 experiment: may affect animation/action rate, not pathing.
    action = {
        { "app.PlayerCommonAction.cPorterRideWalk", "get_DefinedActionSpeed" },
        { "app.PlayerCommonAction.cPorterRideRun", "get_DefinedActionSpeed" },
        { "app.PlayerCommonAction.cPorterRideDash", "get_DefinedActionSpeed" },
    },
    -- Candidate actual navigation/autopilot speed getters (TDB discovery).
    navigation = {
        { "app.PlayerCommonAction.cNaviMove", "scan_speed_getters" },
        { "app.PlayerCommonAction.cPorterRideNPCGeneral", "scan_speed_getters" },
        { "app.PlayerCommonSubAction.cPorterRideNPCGeneral", "scan_speed_getters" },
        { "app.PorterCommonSubAction.cAutoMoveReaction", "scan_speed_getters" },
        { "app.PlayerCommonAction.cPorterRideStart", "scan_speed_getters" },
    },
    -- Candidate NPC story pacing; no direct NPC position/AI memory writes.
    npc = {
        { "app.NpcGoaTreeEvaluators.cCheckStoryMoveSpeed_Param", "scan_speed_getters" },
    },
}

local state = {
    mode = "observe",
    multiplier = 1.0,
    expires_at = 0,
    started_at = nil,
    run_index = 0,
    runs = {},
    events = {},
    samples = {},
    hooks = {},
    hook_stats = {},
    getter_diagnostics = {},
    run_samples = {},
    eligible = { action = 0, navigation = 0, npc = 0, safe_demo = 0, fast_travel = 0 },
    unavailable = {},
    last_error = nil,
    dirty = true,
    frame = 0,
    last_sample_at = 0,
    last_save_at = 0,
    last_coords = nil,
    last_rate = nil,
    last_riding = nil,
}

local function info(msg) log.info(PREFIX .. tostring(msg)) end
local function quiet(fn)
    local ok, value = pcall(fn)
    if ok then return value end
    return nil
end
local function now() return os.time() end

local function emit(kind, entry)
    entry = entry or {}
    entry.kind = kind
    entry.timestamp = now()
    entry.run = state.run_index
    state.events[#state.events + 1] = entry
    while #state.events > MAX_EVENTS do table.remove(state.events, 1) end
    state.dirty = true
    if kind ~= "SAMPLE" then
        local parts = { kind }
        for _, name in ipairs({ "mode", "reason", "method", "multiplier", "calls", "modified" }) do
            if entry[name] ~= nil then
                parts[#parts + 1] = name .. "=" .. tostring(entry[name])
            end
        end
        info(table.concat(parts, " "))
    end
end

local function stop(reason)
    if state.mode == "observe" then return end
    local previous = state.mode
    local count = 0
    for _, stat in pairs(state.hook_stats) do
        if stat.last_run == state.run_index then count = count + stat.modified_in_run end
    end
    state.mode = "observe"
    state.multiplier = 1.0
    state.expires_at = 0
    emit("LAB_STOP", { mode = previous, reason = reason, modified = count })
end

local function test_active(group)
    if state.mode ~= "observe" and now() >= state.expires_at then stop("automatic_30s_timeout") end
    if state.mode == "observe" then return false end
    if state.mode == "combined" then return group == "action" or group == "navigation" end
    return state.mode == group
end

local function start(mode)
    stop("new_run")
    state.run_index = state.run_index + 1
    state.mode = mode
    state.multiplier = (mode == "action" or mode == "navigation"
        or mode == "npc" or mode == "combined") and 2.0 or 1.0
    state.started_at = now()
    state.expires_at = state.started_at + TEST_SECONDS
    state.last_coords = nil
    state.last_rate = nil
    state.runs[#state.runs + 1] = {
        id = state.run_index, mode = mode, started_at = state.started_at,
        planned_seconds = TEST_SECONDS, multiplier = state.multiplier,
    }
    emit("LAB_START", { mode = mode, multiplier = state.multiplier })
end

local function single_return(method)
    local td = quiet(function() return method:get_return_type() end)
    local name = td and quiet(function() return td:get_full_name() end)
    return name == "System.Single"
end

local function method_name(method)
    return quiet(function() return method:get_name() end)
end

local function stat_for(key, group)
    local stat = state.hook_stats[key]
    if stat == nil then
        stat = {
            group = group, calls = 0, modified = 0,
            last_run = 0, modified_in_run = 0, calls_in_run = 0,
            last_base = nil, last_result = nil,
        }
        state.hook_stats[key] = stat
    end
    return stat
end

local function install_getter(type_name, method, group)
    if method == nil then
        state.unavailable[#state.unavailable+1] = type_name .. ": method not found"
        return false
    end
    local name = method_name(method)
    if type(name) ~= "string" then return false end
    local key = type_name .. "." .. name
    local rt = quiet(function() return method:get_return_type() end)
    local return_name = rt and quiet(function() return rt:get_full_name() end) or "UNKNOWN"
    state.getter_diagnostics[key] = { return_type = return_name, strict_float_compatible = single_return(method) }
    if not single_return(method) then
        state.unavailable[#state.unavailable+1] = key .. ": return=" .. return_name
            .. " (strictly requires System.Single)"
        return false
    end
    if state.hooks[key] ~= nil then return false end
    local stat = stat_for(key, group)
    local ok, e = pcall(function()
        sdk.hook(method, function()
            return sdk.PreHookResult.CALL_ORIGINAL
        end, function(retval)
            local base = quiet(function() return sdk.to_float(retval) end)
            if type(base) ~= "number" or base ~= base then return retval end
            stat.calls = stat.calls + 1
            if stat.last_run ~= state.run_index then
                stat.last_run = state.run_index
                stat.calls_in_run = 0
                stat.modified_in_run = 0
            end
            stat.calls_in_run = stat.calls_in_run + 1
            stat.last_base = base
            local modified = false
            if test_active(group) and base > 0.001 and base < MAX_SPEED / 2.0 then
                local boosted = math.min(MAX_SPEED, base * state.multiplier)
                stat.last_result = boosted
                stat.modified = stat.modified + 1
                stat.modified_in_run = stat.modified_in_run + 1
                modified = true
                state.dirty = true
                if stat.modified_in_run == 1 then
                    emit("FIRST_OVERRIDE", {
                        mode = state.mode, method = key,
                        multiplier = state.multiplier,
                        base = base, result = boosted,
                    })
                end
                return sdk.float_to_ptr(boosted)
            end
            stat.last_result = base
            if not modified and stat.calls % 200 == 0 then state.dirty = true end
            return retval
        end)
    end)
    if not ok then
        state.unavailable[#state.unavailable + 1] = key .. ": " .. tostring(e)
        return false
    end
    state.hooks[key] = group
    state.eligible[group] = state.eligible[group] + 1
    emit("HOOK_READY", { method = key, group = group })
    return true
end

local function discover_group(group)
    for _, descriptor in ipairs(GROUPS[group]) do
        local type_name, want = descriptor[1], descriptor[2]
        local td = sdk.find_type_definition(type_name)
        if td == nil then
            state.unavailable[#state.unavailable + 1] = type_name .. ": type absent"
        elseif want == "scan_speed_getters" then
            local methods = quiet(function() return td:get_methods() end)
            local count = 0
            if methods ~= nil then
                pcall(function()
                    for _, method in pairs(methods) do
                        local n = method_name(method)
                        local declared = quiet(function() return method:get_declaring_type() end)
                        local declaring_name = declared and quiet(function()
                            return declared:get_full_name()
                        end) or nil
                        -- Avoid inherited/common setters and methods with
                        -- non-scalar return values or arbitrary parameters.
                        if type(n) == "string" and n:match("^get_")
                            and n:lower():find("speed", 1, true) ~= nil
                            and declaring_name == type_name
                            and count < 10
                            and install_getter(type_name, method, group) then
                            count = count + 1
                        end
                    end
                end)
            end
            if count == 0 then
                state.unavailable[#state.unavailable + 1] = type_name
                    .. ": no compatible declared float speed getter"
            end
        else
            local method = quiet(function() return td:get_method(want) end)
            if not install_getter(type_name, method, group) then
                state.unavailable[#state.unavailable + 1] = type_name
                    .. "." .. want .. ": unavailable/incompatible"
            end
        end
    end
end


-- Separate native skip tests; NEVER apply to arbitrary story event IDs.
local SAFE_DEMO_NAMES = {
    "evc0105", "evc0106", "evc1002", "evc2001", "evc2002",
    "evc2003", "evc2030", "evc2033",
}

local function install_safe_demo_skip()
    local td = sdk.find_type_definition("app.DemoMediator")
    local param_td = sdk.find_type_definition("ace.DemoMediatorBase.cParamBase")
    if td == nil or param_td == nil then return end
    local start = quiet(function()
        return td:get_method("onPlayStart(ace.DemoMediatorBase.cParamBase)")
    end) or quiet(function() return td:get_method("onPlayStart") end)
    local current = quiet(function() return td:get_method("get_CurrentTimelineEventID") end)
    local request = quiet(function() return td:get_method("requestSkip") end)
    local get_id = quiet(function() return param_td:get_method("get_ID") end)
    local enum_td = current and quiet(function() return current:get_return_type() end)
    if start == nil or request == nil or get_id == nil or enum_td == nil then return end

    local safe_ids = {}
    for _, name in ipairs(SAFE_DEMO_NAMES) do
        local field = quiet(function() return enum_td:get_field(name) end)
        local id = field and quiet(function() return field:get_data(nil) end)
        if type(id) == "number" then safe_ids[id] = name end
    end
    local count = 0
    for _ in pairs(safe_ids) do count = count + 1 end
    if count == 0 then
        state.unavailable[#state.unavailable + 1] = "safe_demo: no allowlisted enum names resolved"
        return
    end

    local pending = nil
    local ok, failure = pcall(function()
        sdk.hook(start, function(args)
            pending = nil
            if not test_active("safe_demo") then
                return sdk.PreHookResult.CALL_ORIGINAL
            end
            local id = quiet(function() return get_id:call(args[3]) end)
            if safe_ids[tonumber(id)] ~= nil then
                pending = { ptr = args[2], id = tonumber(id), name = safe_ids[tonumber(id)] }
            end
            return sdk.PreHookResult.CALL_ORIGINAL
        end, function(retval)
            local target = pending
            pending = nil
            if target == nil or not test_active("safe_demo") then return retval end
            local obj = quiet(function() return sdk.to_managed_object(target.ptr) end)
            if obj == nil then return retval end
            local applied = pcall(function() request:call(obj) end)
            emit("SAFE_DEMO_SKIP_REQUEST", {
                mode = "safe_demo", method = target.name,
                event_id = target.id, accepted_by_method = applied,
            })
            -- A successful method call is not proof the game skipped the scene.
            return retval
        end)
    end)
    if not ok then
        state.unavailable[#state.unavailable + 1] = "safe_demo: " .. tostring(failure)
        return
    end
    state.eligible.safe_demo = count
    state.hooks["DemoMediator.onPlayStart/safe_allowlist"] = "safe_demo"
end

local function install_fast_travel_skip()
    local variants = {
        { "app.PlayerCommonAction.cFastTravelGo", "departure", nil },
        { "app.PlayerCommonAction.cPorterRideFastTravelGo", "departure", nil },
        { "app.PlayerCommonAction.cPorterRideYokuryuuFastTravel", "departure", nil },
        { "app.PlayerCommonAction.cPorterNoRideFastTravelGo",
            "startFTFade(System.Boolean)", true },
    }
    for _, variant in ipairs(variants) do
        local type_name, exit_name, exit_arg = variant[1], variant[2], variant[3]
        local td = sdk.find_type_definition(type_name)
        local begin = td and quiet(function() return td:get_method("setupArrivalInfo") end)
        local finish = td and quiet(function() return td:get_method(exit_name) end)
        if begin ~= nil and finish ~= nil then
            local pending = nil
            local ok, failure = pcall(function()
                sdk.hook(begin, function(args)
                    pending = test_active("fast_travel") and args[2] or nil
                    return sdk.PreHookResult.CALL_ORIGINAL
                end, function(retval)
                    local ptr = pending
                    pending = nil
                    if ptr == nil or not test_active("fast_travel") then return retval end
                    local self_obj = quiet(function() return sdk.to_managed_object(ptr) end)
                    if self_obj == nil then return retval end
                    local applied = pcall(function()
                        if exit_arg == nil then finish:call(self_obj)
                        else finish:call(self_obj, exit_arg) end
                    end)
                    emit("FAST_TRAVEL_SKIP_REQUEST", {
                        mode = "fast_travel", method = type_name .. "." .. exit_name,
                        accepted_by_method = applied,
                    })
                    return retval
                end)
            end)
            if ok then
                state.eligible.fast_travel = state.eligible.fast_travel + 1
                state.hooks[type_name .. ".setupArrivalInfo/fast_travel"] = "fast_travel"
            else
                state.unavailable[#state.unavailable + 1] =
                    type_name .. ": " .. tostring(failure)
            end
        end
    end
end

local function number_property(obj, name)
    if obj == nil then return nil end
    local value = quiet(function() return obj[name] end)
        or quiet(function() return obj:get_field(name) end)
        or quiet(function() return obj:call("get_" .. name .. "()") end)
    return tonumber(value)
end

local function position_of(obj)
    if obj == nil then return nil end
    local transform = quiet(function() return obj:call("get_Transform()") end)
        or quiet(function() return obj:call("get_Transform") end)
    if transform == nil then
        local game_object = quiet(function() return obj:call("get_GameObject()") end)
        transform = game_object and (
            quiet(function() return game_object:call("get_Transform()") end)
            or quiet(function() return game_object:call("get_Transform") end)
        ) or nil
    end
    if transform == nil then return nil end
    local p = quiet(function() return transform:call("get_Position()") end)
        or quiet(function() return transform:call("get_Position") end)
    if p == nil then return nil end
    local x = number_property(p, "x")
    local y = number_property(p, "y")
    local z = number_property(p, "z")
    if x == nil or y == nil or z == nil then return nil end
    return { x = x, y = y, z = z }
end

local function player_snapshot()
    local pm = quiet(function() return sdk.get_managed_singleton("app.PlayerManager") end)
    local player = pm and (
        quiet(function() return pm:call("getMasterPlayer()") end)
        or quiet(function() return pm:call("getMasterPlayer") end)
    ) or nil
    local rider = player and quiet(function()
        return player:call("get_IsPorterRiding()")
    end)
    local dir = quiet(function() return sdk.get_managed_singleton("app.cQuestDirector") end)
    return {
        porter_riding = rider,
        position = position_of(player),
        mission_id = dir and tonumber(quiet(function()
            return dir:call("getActiveMissionID()")
        end)) or nil,
        active_quest = dir and quiet(function() return dir:call("get_IsActiveQuest()") end) or nil,
    }
end

local function take_sample()
    local t = now()
    if t == state.last_sample_at then return end
    state.last_sample_at = t
    local snap = player_snapshot()
    snap.timestamp = t
    snap.run = state.run_index
    snap.mode = state.mode
    snap.multiplier = state.multiplier
    if snap.position ~= nil and state.last_coords ~= nil then
        local prev = state.last_coords
        if prev.run == state.run_index and t > prev.time then
            local dx = snap.position.x - prev.x
            local dy = snap.position.y - prev.y
            local dz = snap.position.z - prev.z
            local delta = math.sqrt(dx * dx + dy * dy + dz * dz)
            if delta < 150 then
                snap.speed_mps = delta / (t - prev.time)
                state.last_rate = snap.speed_mps
            end
        end
    end
    if snap.position ~= nil then
        state.last_coords = {
            x = snap.position.x, y = snap.position.y, z = snap.position.z,
            time = t, run = state.run_index,
        }
    end
    if snap.porter_riding ~= state.last_riding then
        state.last_riding = snap.porter_riding
        emit("RIDE_STATE", { riding = snap.porter_riding })
    end
    state.samples[#state.samples + 1] = snap
    while #state.samples > MAX_SAMPLES do table.remove(state.samples, 1) end
    -- Preserve each actual speed run, not only the last 180 idle snapshots.
    if state.mode ~= "observe" then
        local key = tostring(state.run_index)
        local samples = state.run_samples[key] or {}
        state.run_samples[key] = samples
        if #samples < 45 then samples[#samples + 1] = snap end
    end
    state.dirty = true
end

local function save()
    local snapshot = {
        schema = 1, note = "DEBUG ONLY: no native save mutation, no AP checks",
        updated_at = now(), mode = state.mode, run_index = state.run_index,
        expires_at = state.expires_at, runs = state.runs, hooks = state.hooks,
        eligible = state.eligible, unavailable = state.unavailable,
        hook_stats = state.hook_stats, getter_diagnostics = state.getter_diagnostics,
        run_samples = state.run_samples, samples = state.samples, events = state.events,
    }
    local ok, e = pcall(function() json.dump_file(OUTPUT, snapshot) end)
    if not ok then state.last_error = tostring(e) end
    if ok then state.dirty = false end
    return ok
end

-- Don't install input/game-state write hooks. Only inspect scalar getter returns.
discover_group("action")
discover_group("navigation")
discover_group("npc")
install_safe_demo_skip()
install_fast_travel_skip()
emit("LAB_READY", { mode = "observe" })
info(string.format("READY action=%d navigation=%d npc=%d safe_demos=%d travel=%d opt_in_only=true timeout=%ds",
    state.eligible.action, state.eligible.navigation, state.eligible.npc,
    state.eligible.safe_demo, state.eligible.fast_travel, TEST_SECONDS))
save()

re.on_frame(function()
    state.frame = state.frame + 1
    if state.mode ~= "observe" and now() >= state.expires_at then
        stop("automatic_30s_timeout")
    end
    if state.frame % 30 == 0 then take_sample() end
    if state.dirty and state.frame % 120 == 0 then save() end
end)

re.on_draw_ui(function()
    if not imgui.tree_node("MHWildsAP - Transition Lab [DEBUG / OPT-IN]") then return end
    imgui.text("Experimental, offline/single-player story testing only.")
    imgui.text("NO story skips, teleport, quest/save flags, or persistent writes.")
    imgui.text("Back up your Wilds save; do not combine with other Seikret speed mods.")
    imgui.text("Default: observation only. Every speed experiment stops after 30s.")
    imgui.text(string.format("Hooks: action=%d nav=%d NPC=%d demos=%d travel=%d",
        state.eligible.action, state.eligible.navigation, state.eligible.npc,
        state.eligible.safe_demo, state.eligible.fast_travel))
    imgui.text("Current mode: " .. tostring(state.mode))
    if state.mode ~= "observe" then
        imgui.text("Seconds left: " .. tostring(math.max(0, state.expires_at - now())))
    end
    imgui.text("Recent player movement: " .. (
        state.last_rate and string.format("%.2f m/s (if position API resolved)", state.last_rate)
        or "unavailable (use in-game observation)"
    ))
    if imgui.button("0. Baseline / observe 30s") then start("observe") end
    if state.eligible.action > 0 then
        if imgui.button("1. Ride action speed x2 / 30s") then start("action") end
    else imgui.text("1. Ride action x2: unavailable (see Inspector/JSON)") end
    if state.eligible.navigation > 0 then
        if imgui.button("2. Auto-navigation speed x2 / 30s") then start("navigation") end
    else imgui.text("2. Navigation x2: no compatible speed getter in current TDB") end
    if state.eligible.npc > 0 then
        if imgui.button("3. NPC/story pace speed x2 / 30s") then start("npc") end
    else imgui.text("3. NPC pace x2: no compatible speed getter in current TDB") end
    if state.eligible.action > 0 and state.eligible.navigation > 0 then
        if imgui.button("4. Ride + navigation x2 / 30s") then start("combined") end
    else imgui.text("4. Combined x2: unavailable until both hooks are resolved") end
    if imgui.button("5. Allowlisted safe Demo skip / 30s") then start("safe_demo") end
    if imgui.button("6. Fast-travel animation skip / 30s") then start("fast_travel") end
    if imgui.button("STOP all overrides now") then stop("manual_stop") end
    if imgui.button("Save diagnostics JSON now") then
        save()
        info("MANUAL_SAVE path=" .. OUTPUT)
    end
    imgui.text("Modes 5/6 test existing native safe skips, NOT story escort skipping.")
    imgui.text("Compare elapsed travel distance/time for baseline vs tests.")
    imgui.text("If nav/NPC hooks=0 or modified=0, that approach did not run.")
    imgui.text("JSON: reframework/data/" .. OUTPUT)
    if state.last_error ~= nil then imgui.text("Lab error: " .. state.last_error) end
    imgui.tree_pop()
end)
