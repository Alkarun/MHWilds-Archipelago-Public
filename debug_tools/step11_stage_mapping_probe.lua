-- Monster Hunter Wilds Archipelago - Step 11A stage/locale mapping probe
-- DEBUG ONLY. Read-only TypeDB inspection; no quest hooks and no game-state writes.
--
-- Purpose:
--   The verified quest catalog already contains numeric quest `stage` values,
--   but Step 11 must not turn those numbers into Archipelago zone locks until
--   their engine meaning is known. This probe inspects getStage()'s return type,
--   dumps any enum/static values it exposes, and lists quest-data methods whose
--   names mention stage/field/map/area/locale.

local PREFIX = "[MHWildsAP Step11StageProbe] "
local OUTPUT_FILE = "MHWildsAP_step11_stage_probe.json"

local TARGET_TYPES = {
    "app.cActiveQuestData",
    "app.cQuestData",
}

local KEYWORDS = {
    "stage",
    "field",
    "map",
    "area",
    "locale",
}

local CANDIDATE_LOCALES = {
    [0] = "Windward Plains",
    [1] = "Scarlet Forest",
    [2] = "Oilwell Basin",
    [3] = "Iceshard Cliffs",
    [4] = "Ruins of Wyveria",
}

local state = {
    ran = false,
    last_error = nil,
    payload = nil,
}

local function info(message)
    log.info(PREFIX .. tostring(message))
end

local function err(message)
    state.last_error = tostring(message)
    log.error(PREFIX .. tostring(message))
end

local function safe(label, fn)
    local ok, value = pcall(fn)
    if not ok then
        err(label .. ": " .. tostring(value))
        return nil
    end
    return value
end

local function type_name(td)
    if td == nil then return nil end
    return safe("get_full_name", function()
        return td:get_full_name()
    end)
end

local function scalar(value)
    local t = type(value)
    if t == "nil" or t == "number" or t == "string" or t == "boolean" then
        return value
    end
    return tostring(value)
end

local function contains_keyword(name)
    local lowered = string.lower(tostring(name or ""))
    for _, keyword in ipairs(KEYWORDS) do
        if string.find(lowered, keyword, 1, true) ~= nil then
            return true
        end
    end
    return false
end

local function inspect_enum(td)
    local result = {
        type = type_name(td),
        static_fields = {},
    }
    if td == nil then return result end

    local fields = safe("get_fields", function()
        return td:get_fields()
    end)
    if type(fields) ~= "table" then return result end

    for _, field in ipairs(fields) do
        local is_static = safe("field:is_static", function()
            return field:is_static()
        end)
        if is_static == true then
            local name = safe("field:get_name", function()
                return field:get_name()
            end)
            local value = safe("field:get_data", function()
                return field:get_data(nil)
            end)
            if name ~= nil then
                result.static_fields[#result.static_fields + 1] = {
                    name = tostring(name),
                    value = scalar(value),
                }
                info("STAGE_ENUM " .. tostring(name) .. "=" .. tostring(value))
            end
        end
    end

    table.sort(result.static_fields, function(a, b)
        if type(a.value) == "number" and type(b.value) == "number" and a.value ~= b.value then
            return a.value < b.value
        end
        return a.name < b.name
    end)
    return result
end

local function inspect_type(type_name_value)
    local result = {
        type = type_name_value,
        found = false,
        interesting_methods = {},
        get_stage = nil,
    }

    local td = safe("find_type_definition " .. type_name_value, function()
        return sdk.find_type_definition(type_name_value)
    end)
    if td == nil then
        info("TYPE_MISSING " .. type_name_value)
        return result
    end
    result.found = true

    local methods = safe("get_methods " .. type_name_value, function()
        return td:get_methods()
    end)
    if type(methods) == "table" then
        for _, method in ipairs(methods) do
            local name = safe("method:get_name", function()
                return method:get_name()
            end)
            if name ~= nil and contains_keyword(name) then
                local return_type = safe("method:get_return_type", function()
                    return method:get_return_type()
                end)
                local return_name = type_name(return_type)
                result.interesting_methods[#result.interesting_methods + 1] = {
                    name = tostring(name),
                    return_type = return_name,
                }
                info("QUEST_METHOD type=" .. type_name_value
                    .. " name=" .. tostring(name)
                    .. " return=" .. tostring(return_name))
            end
        end
    end

    local stage_method = safe("getStage method " .. type_name_value, function()
        return td:get_method("getStage()") or td:get_method("getStage")
    end)
    if stage_method ~= nil then
        local return_type = safe("getStage return type", function()
            return stage_method:get_return_type()
        end)
        local return_name = type_name(return_type)
        result.get_stage = {
            return_type = return_name,
            enum = inspect_enum(return_type),
        }
        info("STAGE_RETURN_TYPE owner=" .. type_name_value .. " type=" .. tostring(return_name))
    else
        info("GET_STAGE_MISSING owner=" .. type_name_value)
    end

    table.sort(result.interesting_methods, function(a, b)
        return a.name < b.name
    end)
    return result
end

local function run_probe(reason)
    local payload = {
        schema_version = 1,
        debug_only = true,
        read_only = true,
        reason = reason,
        candidate_locales_unvalidated = CANDIDATE_LOCALES,
        special_stage_ids_pending = {9, 10, 11},
        inspected_types = {},
        last_error = nil,
    }

    for _, target in ipairs(TARGET_TYPES) do
        payload.inspected_types[#payload.inspected_types + 1] = inspect_type(target)
    end

    payload.last_error = state.last_error
    local ok, result = pcall(function()
        return json.dump_file(OUTPUT_FILE, payload, 2)
    end)
    if not ok or result == false then
        err("Could not write " .. OUTPUT_FILE .. ": " .. tostring(result))
        return false
    end

    state.ran = true
    state.payload = payload
    info("PROBE_WRITTEN output=reframework/data/" .. OUTPUT_FILE)
    return true
end

re.on_draw_ui(function()
    if imgui.tree_node("MHWilds AP - Step 11 Stage Mapping [DEBUG]") then
        imgui.text("Read-only Stage/Locale TypeDB probe")
        imgui.text("Ran: " .. tostring(state.ran))
        imgui.text("Output: reframework/data/" .. OUTPUT_FILE)
        imgui.text("Candidate map 0..4 is NOT accepted as production data yet.")
        if state.last_error ~= nil then
            imgui.text("Last error: " .. tostring(state.last_error))
        end
        if imgui.button("Run Step 11 stage probe again") then
            run_probe("MANUAL")
        end
        imgui.tree_pop()
    end
end)

run_probe("STARTUP")
