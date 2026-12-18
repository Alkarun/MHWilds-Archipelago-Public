-- MHWilds Archipelago - Step 16 DeathLink scout
-- DEBUG ONLY / READ ONLY. This does not enable DeathLink yet.
-- Purpose: identify the narrow Wilds cart/respawn and quest-failure methods
-- before any incoming DeathLink is allowed to mutate hunter state.
-- Intended outgoing trigger: local hunter cart OR quest failure.
-- Production implementation must deduplicate final-cart quest failure so one
-- gameplay event does not emit two DeathLinks.

local OUTPUT_FILE = "MHWildsAP_step16_deathlink_scout.json"
local PREFIX = "[MHWildsAP Step16 DeathLinkScout] "

local TYPE_NAMES = {
    "app.PlayerManager",
    "app.cPlayerManageControl",
    "app.MissionManager",
    "app.cMissionManager",
    -- Extra read-only candidates from RE Engine death/game-over research.
    -- They are candidates only until confirmed to exist in Wilds.
    "app.PlayerUpdaterBase",
    "app.PlayerContext",
    "app.PlayerDeadBodyDriver",
    "app.CharacterManager",
    "app.GameOverManager",
    "app.cQuestPlaying",
    "app.cQuestFailedShowing",
    "app.cQuestFailedShowingBefore",
    "app.PlayerCommonAction.cDead",
    "app.PlayerCommonAction.cDeath",
    "app.PlayerCommonAction.cDown",
    "app.PlayerCommonAction.cReturnCamp",
    "app.PlayerCommonAction.cQuestReturn",
}

local KEYWORDS = {
    "dead", "death", "faint", "down", "revive", "respawn",
    "return", "camp", "life", "health", "damage", "quest",
    "fail", "failed", "failure", "result", "end",
    "faint", "cart", "deathcount", "deadcount", "retry", "life", "remain",
}

local function info(msg) log.info(PREFIX .. tostring(msg)) end
local function quiet(fn)
    local ok, value = pcall(fn)
    if not ok then return nil end
    return value
end
local function interesting(name)
    local lower = tostring(name or ""):lower()
    for _, keyword in ipairs(KEYWORDS) do
        if lower:find(keyword, 1, true) then return true end
    end
    return false
end
local function method_signature(method)
    local name = quiet(function() return method:get_name() end) or "?"
    local params = {}
    local param_types = quiet(function() return method:get_param_types() end)
    if type(param_types) == "table" then
        for _, pt in ipairs(param_types) do
            params[#params + 1] = quiet(function() return pt:get_full_name() end) or "?"
        end
    end
    return name .. "(" .. table.concat(params, ", ") .. ")"
end
local function scan_type(type_name)
    local td = sdk.find_type_definition(type_name)
    if td == nil then return { found = false } end
    local out = { found = true, methods = {}, fields = {} }
    local methods = quiet(function() return td:get_methods() end)
    if type(methods) == "table" then
        for _, method in pairs(methods) do
            local signature = method_signature(method)
            local name = quiet(function() return method:get_name() end)
            out.methods[#out.methods + 1] = {
                signature = signature,
                interesting = interesting(name),
            }
        end
        table.sort(out.methods, function(a, b)
            return tostring(a.signature) < tostring(b.signature)
        end)
    end
    local fields = quiet(function() return td:get_fields() end)
    if type(fields) == "table" then
        for _, field in pairs(fields) do
            local name = quiet(function() return field:get_name() end)
            local ty = quiet(function()
                local ft = field:get_type()
                return ft and ft:get_full_name() or nil
            end)
            out.fields[#out.fields + 1] = {
                name = name,
                type = ty,
                interesting = interesting(tostring(name or "") .. " " .. tostring(ty or "")),
            }
        end
    end
    return out
end

local situation_hook_installed = false
local previous_situations = {}
local health_frame = 0
local health_zero_latched = false
local last_health = nil

local mission_watch_frame = 0
local mission_watch_initialized = false
local mission_field_names = {}
local mission_getter_names = {}
local mission_last_values = {}

local function scalar_number(value)
    if value == nil then return nil end
    if type(value) == "number" then return value end
    if type(value) == "boolean" then return value and 1 or 0 end
    return tonumber(value)
end

local function mission_counter_interesting(name)
    local lower = tostring(name or ""):lower()
    for _, keyword in ipairs({
        "faint", "dead", "death", "fail", "retry", "life", "down", "cart",
        "returncamp", "return_camp",
    }) do
        if lower:find(keyword, 1, true) then return true end
    end
    return false
end

local function initialize_mission_counter_watch()
    if mission_watch_initialized then return end
    mission_watch_initialized = true

    local td = sdk.find_type_definition("app.MissionManager")
    if td == nil then
        info("MISSION_COUNTER_WATCH_UNAVAILABLE type=app.MissionManager")
        return
    end

    local fields = quiet(function() return td:get_fields() end)
    if type(fields) == "table" then
        for _, field in pairs(fields) do
            local name = quiet(function() return field:get_name() end)
            if mission_counter_interesting(name) then
                mission_field_names[#mission_field_names + 1] = name
            end
        end
    end

    local methods = quiet(function() return td:get_methods() end)
    if type(methods) == "table" then
        for _, method in pairs(methods) do
            local name = quiet(function() return method:get_name() end)
            local params = quiet(function() return method:get_param_types() end)
            local no_params = type(params) ~= "table" or #params == 0
            local lower = tostring(name or ""):lower()
            local getter_like = lower:sub(1, 4) == "get_" or lower:sub(1, 3) == "get"
                or lower:sub(1, 3) == "is_" or lower:sub(1, 2) == "is"
            if no_params and getter_like and mission_counter_interesting(name) then
                mission_getter_names[#mission_getter_names + 1] = name
            end
        end
    end

    info(string.format(
        "MISSION_COUNTER_WATCH_INSTALLED fields=%d getters=%d",
        #mission_field_names, #mission_getter_names
    ))
end

local function report_mission_value(source, name, value)
    local numeric = scalar_number(value)
    if numeric == nil then return end
    local key = source .. ":" .. tostring(name)
    local previous = mission_last_values[key]
    if previous == nil then
        mission_last_values[key] = numeric
        info(string.format("MISSION_COUNTER_BASELINE source=%s name=%s value=%s",
            source, tostring(name), tostring(numeric)))
    elseif previous ~= numeric then
        mission_last_values[key] = numeric
        info(string.format("MISSION_COUNTER_CHANGE source=%s name=%s previous=%s value=%s",
            source, tostring(name), tostring(previous), tostring(numeric)))
    end
end

local function update_mission_counter_watch()
    mission_watch_frame = mission_watch_frame + 1
    if mission_watch_frame < 10 then return end
    mission_watch_frame = 0

    initialize_mission_counter_watch()

    local manager = sdk.get_managed_singleton("app.MissionManager")
    if manager == nil then return end

    for _, name in ipairs(mission_field_names) do
        local value = quiet(function() return manager:get_field(name) end)
        report_mission_value("field", name, value)
    end

    for _, name in ipairs(mission_getter_names) do
        local value = quiet(function() return manager:call(name) end)
        report_mission_value("getter", name, value)
    end
end


local function get_local_hunter_health()
    local pm = sdk.get_managed_singleton("app.PlayerManager")
    if pm == nil then return nil end
    local player = quiet(function() return pm:getMasterPlayer() end)
    if player == nil then return nil end
    local holder = quiet(function() return player:get_ContextHolder() end)
    if holder == nil then return nil end
    local chara = quiet(function() return holder:get_Chara() end)
    if chara == nil then return nil end
    local health_manager = quiet(function() return chara:get_HealthManager() end)
    if health_manager == nil then return nil end
    return quiet(function() return health_manager:get_Health() end)
end

local function force_local_hunter_hp_zero()
    local pm = sdk.get_managed_singleton("app.PlayerManager")
    if pm == nil then return false, "PlayerManager unavailable" end
    local player = quiet(function() return pm:getMasterPlayer() end)
    if player == nil then return false, "master player unavailable" end
    local holder = quiet(function() return player:get_ContextHolder() end)
    if holder == nil then return false, "ContextHolder unavailable" end
    local chara = quiet(function() return holder:get_Chara() end)
    if chara == nil then return false, "Chara unavailable" end
    local health_manager = quiet(function() return chara:get_HealthManager() end)
    if health_manager == nil then return false, "HealthManager unavailable" end

    local ok = pcall(function()
        local hp = health_manager:get_field("_Health")
        if hp ~= nil then
            hp:call("write", 0.0)
        else
            health_manager:call("set_Health", 0.0)
        end
    end)
    if not ok then return false, "HP write failed" end

    info("DEV_FORCE_HP_ZERO requested=true")
    return true, nil
end

local function update_local_hunter_health()
    health_frame = health_frame + 1
    if health_frame < 3 then return end
    health_frame = 0

    local hp = tonumber(get_local_hunter_health())
    if hp == nil then return end

    if hp <= 0.0 and not health_zero_latched and last_health ~= nil and last_health > 0.0 then
        health_zero_latched = true
        info(string.format("LOCAL_HUNTER_HP_ZERO hp=%.3f previous=%s", hp, tostring(last_health)))
    elseif hp > 0.0 and health_zero_latched then
        health_zero_latched = false
        info(string.format("LOCAL_HUNTER_HP_RECOVERED hp=%.3f previous=%s", hp, tostring(last_health)))
    end

    last_health = hp
end


local function sorted_ids_from_list(list)
    local ids = {}
    if list == nil then return ids end
    local count = quiet(function() return list:call("get_Count") end)
    if type(count) ~= "number" then return ids end
    for i = 0, count - 1 do
        local value = quiet(function() return list:call("get_Item", i) end)
        if type(value) == "number" then ids[#ids + 1] = value end
    end
    table.sort(ids)
    return ids
end

local function ids_text(ids)
    local out = {}
    for _, id in ipairs(ids or {}) do out[#out + 1] = tostring(id) end
    return table.concat(out, ",")
end

local function same_ids(a, b)
    if #a ~= #b then return false end
    for i = 1, #a do
        if a[i] ~= b[i] then return false end
    end
    return true
end

local function install_situation_watcher()
    if situation_hook_installed then return true end

    local td = sdk.find_type_definition(
        "System.Collections.Generic.List`1<app.cGUIMaskContentsManager.SITUATION>"
    )
    if td == nil then
        info("SITUATION_WATCHER_UNAVAILABLE type missing")
        return false
    end

    local method = td:get_method("ToArray")
    if method == nil then
        info("SITUATION_WATCHER_UNAVAILABLE ToArray missing")
        return false
    end

    sdk.hook(method, function(args)
        local list = quiet(function() return sdk.to_managed_object(args[2]) end)
        if list == nil then return sdk.PreHookResult.CALL_ORIGINAL end

        local current = sorted_ids_from_list(list)
        if not same_ids(current, previous_situations) then
            local prev_set, cur_set = {}, {}
            for _, id in ipairs(previous_situations) do prev_set[id] = true end
            for _, id in ipairs(current) do cur_set[id] = true end

            local added, removed = {}, {}
            for _, id in ipairs(current) do
                if id ~= 44 and not prev_set[id] then added[#added + 1] = id end
            end
            for _, id in ipairs(previous_situations) do
                if id ~= 44 and not cur_set[id] then removed[#removed + 1] = id end
            end

            info(string.format(
                "SITUATION_CHANGE added=[%s] removed=[%s] active=[%s]",
                ids_text(added), ids_text(removed), ids_text(current)
            ))
            previous_situations = current
        end

        return sdk.PreHookResult.CALL_ORIGINAL
    end, nil)

    situation_hook_installed = true
    info("SITUATION_WATCHER_INSTALLED read_only=true")
    return true
end

local function scan()
    local schemas = {}
    for _, type_name in ipairs(TYPE_NAMES) do
        local schema = scan_type(type_name)
        schemas[type_name] = schema
        if schema.found then
            info(string.format("TYPE %s methods=%d fields=%d", type_name, #schema.methods, #schema.fields))
        end
    end
    local ok, result = pcall(function()
        return json.dump_file(OUTPUT_FILE, {
            schema_version = 3,
            debug_only = true,
            read_only = true,
            deathlink_network_plan = {
                tag = "DeathLink",
                connect_update = "ConnectUpdate(nil, {Lua-APClientPP, DeathLink})",
                receive = "set_bounced_handler",
                send = "Bounce(data, nil, nil, {DeathLink})",
            },
            purpose = "Find exact local hunter cart, quest failure and incoming-cart boundaries before enabling DeathLink",
            outgoing_policy = "local hunter cart OR quest failure",
            dedupe_policy = "deduplicate final-cart quest failure",
            schemas = schemas,
        }, 2)
    end)
    if not ok or result == false then
        log.error(PREFIX .. "WRITE_FAILED " .. tostring(result))
    else
        info("WROTE reframework/data/" .. OUTPUT_FILE)
    end
end

re.on_draw_ui(function()
    if imgui.tree_node("MHWilds AP - Step 16 DeathLink Scout [DEBUG]") then
        imgui.text("READ ONLY - DeathLink is NOT enabled")
        imgui.text("Quest failure is known; this scan searches the remaining hunter-cart boundary.")
        imgui.text("Situation watcher: " .. tostring(situation_hook_installed and "installed" or "not installed"))
        if imgui.button("DEV: Force local hunter HP to 0") then
            local ok, reason = force_local_hunter_hp_zero()
            if not ok then info("DEV_FORCE_HP_ZERO_FAILED reason=" .. tostring(reason)) end
        end
        if imgui.button("Scan cart/failure type schemas") then scan() end
        imgui.text("Output: reframework/data/" .. OUTPUT_FILE)
        imgui.tree_pop()
    end
end)

install_situation_watcher()
re.on_frame(function()
    update_local_hunter_health()
    update_mission_counter_watch()
end)
info("LOCAL_HUNTER_HEALTH_WATCHER_INSTALLED read_only=true path=PlayerManager.masterPlayer.ContextHolder.Chara.HealthManager")
info("Loaded read-only DeathLink schema scout")
