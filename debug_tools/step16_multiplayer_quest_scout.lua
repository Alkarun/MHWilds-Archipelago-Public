-- Monster Hunter Wilds Archipelago - Step 16 multiplayer quest scout
-- DEBUG ONLY / READ ONLY
--
-- Captures the exact accept/start path for:
--   * quest poster / host
--   * guest joining a posted quest
--   * join-in-progress
--
-- It never changes quest data, network state, AP state, or game flow.

local PREFIX = "[MHWildsAP Step16 MultiplayerScout] "
local OUTPUT = "MHWildsAP_step16_multiplayer_quest_scout.json"
local events = {}
local schemas = {}
local installed = {}

local TYPE_CANDIDATES = {
    "app.cQuestAcceptArg",
    "app.cActiveQuestData",
    "app.cQuestDirector",
    "app.cQuestPlaying",
    "app.PlayerManager",
    "app.NetworkManager",
    "app.cNetworkManager",
    "app.SessionManager",
    "app.cSessionManager",
    "app.QuestSessionManager",
    "app.MatchmakingManager",
    "app.LobbyManager",
    "app.OnlineManager",
}

local KEYWORDS = {
    "host", "owner", "join", "session", "member", "leader", "lobby",
    "network", "online", "quest", "accept", "target", "master", "replica",
}

local function info(message) log.info(PREFIX .. tostring(message)) end

local function quiet(fn)
    local ok, value = pcall(fn)
    if not ok then return nil end
    return value
end

local function interesting(name)
    local lower = tostring(name or ""):lower()
    for _, word in ipairs(KEYWORDS) do
        if lower:find(word, 1, true) then return true end
    end
    return false
end

local function for_each(collection, callback)
    if collection == nil then return end
    local count = 0
    local ok = pcall(function()
        for _, value in pairs(collection) do
            count = count + 1
            callback(value)
        end
    end)
    if ok and count > 0 then return end

    local length = quiet(function() return #collection end)
    if type(length) == "number" and length > 0 then
        for i = 1, length do
            local value = quiet(function() return collection[i] end)
            if value ~= nil then callback(value) end
        end
    end
end

local function method_signature(method)
    local name = quiet(function() return method:get_name() end) or "?"
    local params = {}
    for_each(quiet(function() return method:get_param_types() end), function(pt)
        params[#params + 1] = quiet(function() return pt:get_full_name() end) or "?"
    end)
    return name .. "(" .. table.concat(params, ", ") .. ")"
end

local function schema(type_name)
    local td = sdk.find_type_definition(type_name)
    if td == nil then return { found = false } end

    local result = { found = true, methods = {}, fields = {} }

    for_each(quiet(function() return td:get_methods() end), function(method)
        local name = quiet(function() return method:get_name() end)
        if interesting(name) then
            result.methods[#result.methods + 1] = method_signature(method)
        end
    end)

    for_each(quiet(function() return td:get_fields() end), function(field)
        local name = quiet(function() return field:get_name() end)
        local field_type = quiet(function()
            local ft = field:get_type()
            return ft and ft:get_full_name() or nil
        end)
        if interesting(tostring(name) .. " " .. tostring(field_type)) then
            result.fields[#result.fields + 1] = {
                name = tostring(name or "?"),
                type = tostring(field_type or "?"),
            }
        end
    end)

    return result
end

local function scalar(value, depth)
    if value == nil or depth > 2 then return nil end
    local kind = type(value)
    if kind == "number" or kind == "boolean" or kind == "string" then return value end

    for _, name in ipairs({"_Value", "Value", "value__"}) do
        local nested = quiet(function() return value:get_field(name) end)
        if nested ~= nil then
            local result = scalar(nested, depth + 1)
            if result ~= nil then return result end
        end
    end
    return nil
end

local function arg_number(arg)
    if arg == nil then return nil end
    local value = quiet(function() return sdk.to_int64(arg) end)
    return value ~= nil and tonumber(value) or nil
end

local function managed(arg)
    if arg == nil then return nil end
    return quiet(function() return sdk.to_managed_object(arg) end)
end

local function interesting_object_fields(obj)
    local result = {}
    if obj == nil then return result end
    local td = quiet(function() return obj:get_type_definition() end)
    if td == nil then return result end

    for_each(quiet(function() return td:get_fields() end), function(field)
        local name = quiet(function() return field:get_name() end)
        if interesting(name) then
            local value = quiet(function() return obj:get_field(name) end)
            local simple = scalar(value, 0)
            result[tostring(name or "?")] = simple ~= nil and simple or tostring(value)
        end
    end)

    return result
end

local function quest_summary(quest)
    if quest == nil then return nil end
    local function call(name)
        return quiet(function() return quest:call(name) end)
    end
    return {
        id = tonumber(call("get_MissionId()") or call("get_MissionId")),
        mission_type = tonumber(call("get_MissionType()") or call("get_MissionType")),
        stage = tonumber(call("getStage()") or call("getStage")),
        level = tonumber(call("getQuestLv()") or call("getQuestLv")),
        interesting_fields = interesting_object_fields(quest),
    }
end

local function singleton_snapshot()
    local result = {}
    for _, type_name in ipairs(TYPE_CANDIDATES) do
        local singleton = quiet(function() return sdk.get_managed_singleton(type_name) end)
        if singleton ~= nil then
            result[type_name] = interesting_object_fields(singleton)
        end
    end
    return result
end

local function save()
    json.dump_file(OUTPUT, {
        debug_only = true,
        read_only = true,
        purpose = "Distinguish MHWilds quest poster/guest/join-in-progress paths for host-authoritative AP randomizer",
        events = events,
        schemas = schemas,
        installed = installed,
    }, 4)
end

local function append(kind, payload)
    payload = payload or {}
    payload.kind = kind
    events[#events + 1] = payload
    while #events > 120 do table.remove(events, 1) end
    pcall(save)
end

local function install()
    for _, type_name in ipairs(TYPE_CANDIDATES) do
        schemas[type_name] = schema(type_name)
    end

    local director = sdk.find_type_definition("app.cQuestDirector")
    local accept = director and director:get_method(
        "acceptQuest(app.cActiveQuestData, app.cQuestAcceptArg, System.Boolean, System.Boolean)"
    ) or nil

    if accept ~= nil then
        sdk.hook(accept, function(args)
            local quest = managed(args[3])
            local accept_arg = managed(args[4])
            local b1 = arg_number(args[5])
            local b2 = arg_number(args[6])
            local payload = {
                quest = quest_summary(quest),
                accept_bool_1 = b1,
                accept_bool_2 = b2,
                accept_arg = interesting_object_fields(accept_arg),
                singletons = singleton_snapshot(),
            }
            append("acceptQuest", payload)
            local q = payload.quest or {}
            info(string.format(
                "MP_ACCEPT id=%s type=%s stage=%s b1=%s b2=%s accept_arg=%s",
                tostring(q.id), tostring(q.mission_type), tostring(q.stage),
                tostring(b1), tostring(b2), tostring(accept_arg)
            ))
            return sdk.PreHookResult.CALL_ORIGINAL
        end, nil)
        installed.accept = true
    end

    local function observe_director_call(signature, key)
        local method = director and director:get_method(signature) or nil
        if method == nil then
            installed[key] = false
            return
        end
        sdk.hook(method, function(_args)
            append("questDirector." .. key, { singletons = singleton_snapshot() })
            info("MP_QUEST_DIRECTOR_CALL method=" .. tostring(signature))
            return sdk.PreHookResult.CALL_ORIGINAL
        end, nil)
        installed[key] = true
    end

    observe_director_call("notifyInviteJoinFailed()", "notifyInviteJoinFailed")
    observe_director_call("notifyLeaveQuestSession()", "notifyLeaveQuestSession")

    local playing = sdk.find_type_definition("app.cQuestPlaying")
    local enter = playing and playing:get_method("enter()") or nil
    if enter ~= nil then
        sdk.hook(enter, function(_args)
            append("questPlaying.enter", { singletons = singleton_snapshot() })
            info("MP_QUEST_PLAYING_ENTER")
            return sdk.PreHookResult.CALL_ORIGINAL
        end, nil)
        installed.playing = true
    end

    local pmtd = sdk.find_type_definition("app.PlayerManager")

    local function hook_net_event(signature, kind, arg_count)
        local method = pmtd and pmtd:get_method(signature) or nil
        if method == nil then
            installed[kind] = false
            return
        end
        sdk.hook(method, function(args)
            local raw = {}
            for index = 1, arg_count do
                raw[index] = arg_number(args[index + 2])
            end
            append(kind, {
                args = raw,
                singletons = singleton_snapshot(),
            })
            info("MP_NET_EVENT kind=" .. tostring(kind)
                .. " args=" .. table.concat((function()
                    local out = {}
                    for i = 1, #raw do out[i] = tostring(raw[i]) end
                    return out
                end)(), ","))
            return sdk.PreHookResult.CALL_ORIGINAL
        end, nil)
        installed[kind] = true
    end

    hook_net_event(
        "evNetJoinMember(app.net_session_manager.SESSION_TYPE, System.Int32, System.Boolean, System.Guid)",
        "net.join_member", 4
    )
    hook_net_event(
        "evNetLeaveMember(app.net_session_manager.SESSION_TYPE, System.Int32, System.Guid)",
        "net.leave_member", 3
    )
    hook_net_event(
        "evNetLeaveSession(app.net_session_manager.SESSION_TYPE)",
        "net.leave_session", 1
    )

    local flow = pmtd and pmtd:get_method("evQuestFlowChanged(app.cQuestFlowPartsBase)") or nil
    if flow ~= nil then
        sdk.hook(flow, function(args)
            local flow_obj = managed(args[3])
            local type_name = flow_obj and quiet(function()
                return flow_obj:get_type_definition():get_full_name()
            end) or nil
            if type_name ~= nil and (
                tostring(type_name):find("QuestJoin", 1, true)
                or tostring(type_name):find("QuestStart", 1, true)
                or tostring(type_name):find("QuestLeave", 1, true)
                or tostring(type_name):find("QuestSuccess", 1, true)
                or tostring(type_name):find("QuestFailed", 1, true)
            ) then
                append("questFlow", {
                    flow = type_name,
                    fields = interesting_object_fields(flow_obj),
                    singletons = singleton_snapshot(),
                })
                info("MP_FLOW " .. tostring(type_name))
            end
            return sdk.PreHookResult.CALL_ORIGINAL
        end, nil)
        installed.flow = true
    end

    pcall(save)
    info(string.format(
        "Loaded read-only multiplayer quest scout accept=%s playing=%s flow=%s join_failed=%s leave_quest_session=%s net_join=%s net_leave=%s net_leave_session=%s",
        tostring(installed.accept == true),
        tostring(installed.playing == true),
        tostring(installed.flow == true),
        tostring(installed.notifyInviteJoinFailed == true),
        tostring(installed.notifyLeaveQuestSession == true),
        tostring(installed["net.join_member"] == true),
        tostring(installed["net.leave_member"] == true),
        tostring(installed["net.leave_session"] == true)
    ))
end

install()

re.on_draw_ui(function()
    if imgui.tree_node("MHWilds AP - Step 16 Multiplayer Quest Scout [DEBUG]") then
        imgui.text("READ ONLY - use this on both host and guest.")
        imgui.text("Captured events: " .. tostring(#events))
        imgui.text("Run: host posts -> guest joins -> clear, then join-in-progress.")
        imgui.text("AP reconnect test: no net.leave_* event should occur in Wilds.")
        if imgui.button("Save multiplayer snapshot") then save() end
        imgui.tree_pop()
    end
end)
