-- Monster Hunter Wilds Archipelago - armor series conversion probe
--
-- Purpose:
--   Diagnose the difference between ArmorData.cData._Series (a serialized
--   SERIES token) and the runtime app.ArmorDef.SERIES value expected by
--   ArmorDef.Rare(). The production Step 9p guard must not pass the serialized
--   token directly to ArmorDef.Rare().
--
-- Install as:
--   reframework/autorun/MHWildsAP_probe_armor_series.lua
--
-- Output:
--   reframework/data/MHWildsAP_armor_series_probe.json
--
-- READ-ONLY. The only hook is GUI080001.setArmorData(...), every invocation
-- returns CALL_ORIGINAL, and this script never calls ArmorDef.Rare(), changes
-- equipment, writes save data or touches Archipelago state.
--
-- Safety note: do not add arbitrary ValueType/System.Object.ToString() calls.
-- Earlier probes proved that unsafe for RE Engine value types.

local PREFIX = "[MHWildsAP ArmorSeriesProbe] "
local OUTPUT_FILE = "MHWildsAP_armor_series_probe.json"
local MAX_EVENTS = 300

local state = {
    schema_version = 1,
    frame = 0,
    hook = "not installed",
    events = {},
    schemas = {},
    last_error = nil,
}

local function info(message)
    log.info(PREFIX .. tostring(message))
end

local function err(message)
    state.last_error = tostring(message)
    log.error(PREFIX .. tostring(message))
end

local function quiet(fn)
    local ok, value = pcall(fn)
    if not ok then return nil end
    return value
end

local function object_type_name(obj)
    if obj == nil then return nil end
    return quiet(function()
        return obj:get_type_definition():get_full_name()
    end)
end

local function scalarize(value, depth)
    if value == nil or depth > 3 then return nil end
    local kind = type(value)
    if kind == "number" or kind == "string" or kind == "boolean" then
        return value
    end

    for _, field_name in ipairs({"_Value", "Value", "value__"}) do
        local nested = quiet(function() return value:get_field(field_name) end)
        if nested ~= nil then
            local scalar = scalarize(nested, depth + 1)
            if scalar ~= nil then return scalar end
        end
    end
    return nil
end

local function managed(arg)
    if arg == nil then return nil end
    return quiet(function() return sdk.to_managed_object(arg) end)
end

local function field_value(obj, name)
    if obj == nil then return nil end
    return quiet(function() return obj:get_field(name) end)
end

local function field_scalar(obj, name)
    return scalarize(field_value(obj, name), 0)
end

local function call_scalar(obj, method_name)
    if obj == nil then return nil end
    local value = quiet(function() return obj:call(method_name) end)
    return scalarize(value, 0)
end

local function type_name(td)
    if td == nil then return nil end
    return quiet(function() return td:get_full_name() end)
end

local function method_signature(method)
    local name = quiet(function() return method:get_name() end) or "?"
    local params = {}
    local param_types = quiet(function() return method:get_param_types() end)
    if param_types ~= nil then
        pcall(function()
            for _, param_type in ipairs(param_types) do
                params[#params + 1] = type_name(param_type) or "?"
            end
        end)
    end
    local return_type = type_name(quiet(function() return method:get_return_type() end)) or "?"
    return {
        name = name,
        params = params,
        return_type = return_type,
        signature = name .. "(" .. table.concat(params, ", ") .. ")",
    }
end

local function type_schema(type_full_name)
    local td = sdk.find_type_definition(type_full_name)
    local result = {
        type_name = type_full_name,
        found = td ~= nil,
        fields = {},
        methods = {},
    }
    if td == nil then return result end

    local fields = quiet(function() return td:get_fields() end)
    if fields ~= nil then
        pcall(function()
            for _, field in pairs(fields) do
                local field_name = quiet(function() return field:get_name() end) or "?"
                local field_type = type_name(quiet(function() return field:get_type() end)) or "?"
                result.fields[#result.fields + 1] = {
                    name = field_name,
                    type_name = field_type,
                }
            end
        end)
    end

    local methods = quiet(function() return td:get_methods() end)
    if methods ~= nil then
        pcall(function()
            for _, method in pairs(methods) do
                local row = method_signature(method)
                -- Keep the complete schema for these small value/data types.
                result.methods[#result.methods + 1] = row
            end
        end)
    end

    table.sort(result.fields, function(a, b) return a.name < b.name end)
    table.sort(result.methods, function(a, b) return a.signature < b.signature end)
    return result
end

local function save_output()
    local output = {
        schema_version = state.schema_version,
        source = "Monster Hunter Wilds runtime / REFramework",
        purpose = "Resolve serialized ArmorData series to runtime ArmorDef.SERIES without mutation",
        read_only = true,
        hook = state.hook,
        schemas = state.schemas,
        events = state.events,
        last_error = state.last_error,
    }

    local ok, result = pcall(function()
        return json.dump_file(OUTPUT_FILE, output, 2)
    end)
    if not ok or result == false then
        err("Could not write " .. OUTPUT_FILE .. ": " .. tostring(result))
        return false
    end
    return true
end

local function append_event(event)
    state.events[#state.events + 1] = event
    if #state.events > MAX_EVENTS then table.remove(state.events, 1) end
    save_output()
end

local function read_series_details(data)
    local series_obj = field_value(data, "_Series")
    local result = {
        armor_data_type = object_type_name(data),
        data_index = field_scalar(data, "_Index"),
        direct_rare = field_scalar(data, "_Rare"),
        series_object_type = object_type_name(series_obj),
        series_serialized_token = scalarize(series_obj, 0),
        armor_data_get_series = nil,
        series_get_value = nil,
        series_get_raw_value = nil,
    }

    -- These are deliberately limited to semantically named zero-argument
    -- getters. They are the conversion candidates we need to verify.
    result.armor_data_get_series = call_scalar(data, "get_Series()")
        or call_scalar(data, "get_Series")

    if series_obj ~= nil then
        result.series_get_value = call_scalar(series_obj, "get_Value()")
            or call_scalar(series_obj, "get_Value")
        result.series_get_raw_value = call_scalar(series_obj, "get_RawValue()")
            or call_scalar(series_obj, "get_RawValue")
    end

    return result
end

local function equip_index(equip_set)
    if equip_set == nil then return nil end
    return field_scalar(equip_set, "<EquipIndex>k__BackingField")
        or call_scalar(equip_set, "get_EquipIndex()")
        or call_scalar(equip_set, "get_EquipIndex")
end

local function on_set_armor_data(args)
    local equip_set = managed(args[3])
    if equip_set == nil then return end

    local index = equip_index(equip_set)
    if index == nil or index < 1 or index > 5 then return end

    local data = field_value(equip_set, "<ArmorData>k__BackingField")
    if data == nil then return end

    local details = read_series_details(data)
    details.frame = state.frame
    details.equip_index = index
    append_event(details)

    info(string.format(
        "CANDIDATE equip_index=%s data_index=%s token=%s data_get_series=%s series_get_value=%s series_get_raw=%s direct_rare=%s",
        tostring(details.equip_index),
        tostring(details.data_index),
        tostring(details.series_serialized_token),
        tostring(details.armor_data_get_series),
        tostring(details.series_get_value),
        tostring(details.series_get_raw_value),
        tostring(details.direct_rare)
    ))
end

local function install_hook()
    local td = sdk.find_type_definition("app.GUI080001")
    local method = td and quiet(function()
        return td:get_method("setArmorData(app.EquipDef.EquipSet, System.Boolean)")
    end) or nil

    if method == nil then
        state.hook = "missing"
        err("app.GUI080001.setArmorData(app.EquipDef.EquipSet, System.Boolean) unavailable")
        return false
    end

    local ok, hook_error = pcall(function()
        sdk.hook(method, function(args)
            local probe_ok, probe_error = pcall(on_set_armor_data, args)
            if not probe_ok then err("setArmorData PRE: " .. tostring(probe_error)) end
            return sdk.PreHookResult.CALL_ORIGINAL
        end, nil)
    end)

    if not ok then
        state.hook = "error: " .. tostring(hook_error)
        err(state.hook)
        return false
    end

    state.hook = "installed"
    info("HOOK_INSTALLED app.GUI080001.setArmorData(app.EquipDef.EquipSet, System.Boolean)")
    return true
end

state.schemas["app.user_data.ArmorData.cData"] = type_schema("app.user_data.ArmorData.cData")
state.schemas["app.ArmorDef.SERIES_Serializable"] = type_schema("app.ArmorDef.SERIES_Serializable")
state.schemas["app.ArmorDef.SERIES"] = type_schema("app.ArmorDef.SERIES")
state.schemas["app.savedata.cEquipWork"] = type_schema("app.savedata.cEquipWork")
state.schemas["app.CharacterDef.GENDER"] = type_schema("app.CharacterDef.GENDER")
state.schemas["app.EquipUtil"] = type_schema("app.EquipUtil")

install_hook()
save_output()

re.on_frame(function()
    state.frame = state.frame + 1
end)

re.on_draw_ui(function()
    if imgui.tree_node("MHWilds AP - Armor Series Probe") then
        imgui.text("Read-only armor SERIES conversion probe")
        imgui.text("Output: reframework/data/" .. OUTPUT_FILE)
        imgui.text("Events: " .. tostring(#state.events))
        imgui.text("Hook: " .. tostring(state.hook))
        if state.last_error ~= nil then imgui.text("Last error: " .. tostring(state.last_error)) end
        if imgui.button("Clear armor series probe") then
            state.events = {}
            save_output()
            info("EVENTS_CLEARED")
        end
        if imgui.button("Dump armor series probe now") then save_output() end
        imgui.tree_pop()
    end
end)

info("Loaded; read-only armor series probe active")