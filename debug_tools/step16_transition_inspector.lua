-- MHWilds AP - Transition Inspector v2 (READ ONLY, never in production)
-- Evidence-driven introspection for story autopilot / NPC escort bottlenecks.
-- NO REFramework native writes, skip calls, speed overrides, AP messages or teleports.
local PREFIX = "[MHWildsAP TransitionInspector] "
local OUTPUT = "MHWildsAP_step16_transition_inspector.json"
local TRACKED_TYPES = {
    "app.PlayerCommonActionComponent.acNavigate",
    "app.PlayerCommonAction.cNaviMove",
    "app.PlayerCommonAction.cPorterRideStart",
    "app.PlayerCommonAction.cPorterRideNPCGeneral",
    "app.PlayerCommonSubAction.cPorterRideNPCGeneral",
    "app.PorterCommonSubAction.cAutoMoveReaction",
    "app.NpcGoaTreeEvaluators.cCheckStoryMoveSpeed_Param",
    "app.NpcDef.SPEED_LV_Fixed",
    "app.PlayerCommonAction.cPorterRideWalk",
    "app.PlayerCommonAction.cPorterRideRun",
    "app.PlayerCommonAction.cPorterRideDash",
    "app.cPlayerManageControl",
    "app.PlayerManager",
    "app.cQuestDirector",
    "app.DemoMediator",
}
local WATCH_METHODS = {
    {"app.PlayerCommonAction.cNaviMove", "doUpdate"},
    {"app.PlayerCommonAction.cPorterRideStart", "doUpdate"},
    {"app.PlayerCommonAction.cPorterRideNPCGeneral", "doUpdate"},
    {"app.PlayerCommonSubAction.cPorterRideNPCGeneral", "doUpdate"},
    {"app.NpcGoaTreeEvaluators.cCheckStoryMoveSpeed_Param", "applyParam(goatree.cEvaluator)"},
}
local WATCH_FIELDS = { "_TurnSpeed", "_SafetyTimer", "_GoalPos", "_AcNav",
    "_Phase", "_SpeedLv", "_NavigateMotionType", "_SaddleConstTime" }
local state = {
    schema = 2,
    note = "READ ONLY; no skip, speed modification, AP checks or story/save writes",
    scanned_at = os.time(), frames = 0, types = {}, hooks = {},
    events = {}, snapshots = {}, last_by_hook = {}, calls_by_hook = {},
    last_error = nil, dirty = true,
}
local function quiet(fn)
    local ok, val = pcall(fn)
    if ok then return val end
    return nil
end
local function info(msg) log.info(PREFIX .. tostring(msg)) end
local function type_name(obj)
    local td = obj and quiet(function() return obj:get_type_definition() end)
    return td and quiet(function() return td:get_full_name() end) or nil
end
local function method_return(method)
    local td = quiet(function() return method:get_return_type() end)
    return td and quiet(function() return td:get_full_name() end) or "UNKNOWN"
end
local function method_signature(method)
    local name = quiet(function() return method:get_name() end) or "?"
    local pt = quiet(function() return method:get_param_types() end)
    local params = {}
    if pt ~= nil then
        pcall(function() for _, p in pairs(pt) do
            params[#params+1] = quiet(function() return p:get_full_name() end) or "?"
        end end)
    end
    return tostring(name) .. "(" .. table.concat(params, ",") .. "):" .. method_return(method)
end
local function inspect_type(type_path)
    local td = sdk.find_type_definition(type_path)
    if td == nil then return {found=false} end
    local record = {found=true, fields={}, methods={}, speed_candidates={}}
    local fields = quiet(function() return td:get_fields() end)
    if fields ~= nil then pcall(function()
        for _, field in pairs(fields) do
            local name = quiet(function() return field:get_name() end)
            local ft = quiet(function() return field:get_type() end)
            local ftype = ft and quiet(function() return ft:get_full_name() end) or "?"
            if name ~= nil then
                record.fields[#record.fields+1] = tostring(name) .. ":" .. ftype
                if tostring(name):lower():find("speed",1,true)
                    or tostring(name):lower():find("nav",1,true)
                    or tostring(name):lower():find("pace",1,true) then
                    record.speed_candidates[#record.speed_candidates+1] =
                        "FIELD " .. tostring(name) .. ":" .. ftype
                end
            end
        end
    end) end
    local methods = quiet(function() return td:get_methods() end)
    if methods ~= nil then pcall(function()
        for _, method in pairs(methods) do
            local sig = method_signature(method)
            record.methods[#record.methods+1] = sig
            if sig:lower():find("speed",1,true)
                or sig:lower():find("nav",1,true)
                or sig:lower():find("pace",1,true)
                or sig:lower():find("move",1,true) then
                record.speed_candidates[#record.speed_candidates+1] = "METHOD " .. sig
            end
        end
    end) end
    table.sort(record.fields)
    table.sort(record.methods)
    table.sort(record.speed_candidates)
    return record
end
local function numeric_field(obj, name)
    local val = quiet(function() return obj:get_field(name) end)
    local n = tonumber(val)
    if n ~= nil and n == n then return n end
    return nil
end
local function vec3_info(vec)
    if vec == nil then return nil end
    local function number(component)
        return tonumber(quiet(function() return vec[component] end))
            or tonumber(quiet(function() return vec:get_field(component) end))
    end
    local x,y,z = number("x"),number("y"),number("z")
    if x ~= nil and y ~= nil and z ~= nil then return {x=x,y=y,z=z} end
    return nil
end
local function note(kind, data)
    data = data or {}
    data.kind = kind
    data.at = os.time()
    state.events[#state.events+1] = data
    while #state.events > 200 do table.remove(state.events,1) end
    state.dirty = true
    if kind ~= "METHOD_SAMPLE" then info(kind) end
end
local function observe_action(key, ptr)
    state.calls_by_hook[key] = (state.calls_by_hook[key] or 0) + 1
    local t = os.time()
    if state.last_by_hook[key] ~= nil and t - state.last_by_hook[key] < 2 then return end
    state.last_by_hook[key] = t
    local obj = quiet(function() return sdk.to_managed_object(ptr) end)
    local values = {}
    for _, name in ipairs(WATCH_FIELDS) do
        local v = obj and quiet(function() return obj:get_field(name) end)
        if v ~= nil then
            local n = tonumber(v)
            values[name] = n or ((name == "_GoalPos") and vec3_info(v)) or type_name(v) or tostring(v)
            if name == "_AcNav" then
                values.ac_navigate_type = type_name(v)
            end
        end
    end
    note("METHOD_SAMPLE", {
        method=key, calls=state.calls_by_hook[key],
        object_type=type_name(obj), fields=values,
    })
end
local function install_hook(type_path, method_name)
    local td = sdk.find_type_definition(type_path)
    local method = td and quiet(function() return td:get_method(method_name) end)
    local key = type_path .. "." .. method_name
    if method == nil then
        state.hooks[key] = "not_found"
        return
    end
    local ok, message = pcall(function()
        sdk.hook(method, function(args)
            observe_action(key, args[2])
            return sdk.PreHookResult.CALL_ORIGINAL
        end, nil)
    end)
    state.hooks[key] = ok and "observation_only" or ("hook_failed:" .. tostring(message))
end
local function call(obj, name)
    return obj and quiet(function() return obj:call(name) end) or nil
end
local function try_position(obj)
    if obj == nil then return nil,nil,nil end
    local game_object = call(obj, "get_GameObject()") or call(obj, "get_GameObject")
    local transform = call(obj, "get_Transform()") or call(obj, "get_Transform")
    if transform == nil then
        transform = call(game_object, "get_Transform()") or call(game_object,"get_Transform")
    end
    local p = call(transform,"get_Position()") or call(transform,"get_Position")
    return vec3_info(p), game_object ~= nil, transform ~= nil
end
local function sample_world()
    local pm = quiet(function() return sdk.get_managed_singleton("app.PlayerManager") end)
    local player = call(pm,"getMasterPlayer()") or call(pm,"getMasterPlayer")
    local master_info = call(pm,"getMasterPlayerInfo()") or call(pm,"getMasterPlayerInfo")
    local position, game_object, transform = try_position(player)
    if position == nil then
        local p2, go2, tf2 = try_position(master_info)
        position = p2 or position
        game_object = game_object or go2
        transform = transform or tf2
    end
    local quest = quiet(function() return sdk.get_managed_singleton("app.cQuestDirector") end)
    local record = {
        timestamp = os.time(),
        player_manager_exists = pm ~= nil,
        player_exists = player ~= nil, player_type = type_name(player),
        player_info_exists = master_info ~= nil, player_info_type = type_name(master_info),
        game_object_exists = game_object == true,
        transform_exists = transform == true,
        position = position,
        network_position = tonumber(call(pm,"get_CurrentNetworkPosition()")),
        active_mission_id = tonumber(call(quest,"getActiveMissionID()")),
        active_mission_type = tonumber(call(quest,"getActiveMissionType()")),
    }
    local prev = state.snapshots[#state.snapshots]
    if record.position ~= nil and prev and prev.position ~= nil
        and record.timestamp > prev.timestamp then
        local a,c = record.position, prev.position
        local d = math.sqrt((a.x-c.x)^2 + (a.y-c.y)^2 + (a.z-c.z)^2)
        if d < 150 then record.speed_mps = d/(record.timestamp-prev.timestamp) end
    end
    state.snapshots[#state.snapshots+1] = record
    while #state.snapshots > 300 do table.remove(state.snapshots,1) end
    state.dirty = true
end
local function save()
    local success, message = pcall(function() json.dump_file(OUTPUT,state) end)
    if not success then
        state.last_error = tostring(message)
        info("SAVE_FAILED " .. tostring(message))
    else state.dirty = false end
    return success
end
for _, name in ipairs(TRACKED_TYPES) do state.types[name] = inspect_type(name) end
for _, pair in ipairs(WATCH_METHODS) do install_hook(pair[1], pair[2]) end
note("INSPECTOR_READY", {types=#TRACKED_TYPES,hooks=#WATCH_METHODS})
save()
re.on_frame(function()
    state.frames = state.frames + 1
    if state.frames % 120 == 0 then sample_world() end
    if state.frames % 300 == 0 and state.dirty then save() end
end)
re.on_draw_ui(function()
    if not imgui.tree_node("MHWildsAP - Transition Inspector [READ ONLY]") then return end
    imgui.text("Read-only native schema + story controller observations")
    imgui.text("No speed overrides, teleports, story skips or AP commands")
    imgui.text("Events: " .. #state.events .. " | samples: " .. #state.snapshots)
    local last = state.snapshots[#state.snapshots]
    if last ~= nil then
        imgui.text("Player instance: " .. tostring(last.player_exists)
            .. "  transform: " .. tostring(last.transform_exists))
        imgui.text("Position available: " .. tostring(last.position ~= nil))
        imgui.text("Network position: " .. tostring(last.network_position or "unknown"))
    end
    if imgui.button("Save Transition Inspector JSON now") then save() end
    imgui.text("Output: reframework/data/" .. OUTPUT)
    if state.last_error ~= nil then imgui.text("Error: " .. state.last_error) end
    imgui.tree_pop()
end)
