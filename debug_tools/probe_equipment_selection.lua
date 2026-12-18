-- Monster Hunter Wilds Archipelago - early equipment selection pipeline probe
-- Step 9j diagnostics: locate the earliest safe interception point before
-- cHunterCreateInfo is mutated by an equipment-menu selection.
--
-- Install as:
--   reframework/autorun/MHWildsAP_probe_equipment_selection.lua
--
-- Output:
--   reframework/data/MHWildsAP_equipment_selection_probe.json
--
-- READ-ONLY. Every hook returns CALL_ORIGINAL. This script never writes gear,
-- menu state, save data or Archipelago state. It deliberately avoids arbitrary
-- ValueType.ToString() calls because those proved unsafe in earlier probes.

local PREFIX = "[MHWildsAP EquipSelectionProbe] "
local OUTPUT_FILE = "MHWildsAP_equipment_selection_probe.json"
local MAX_EVENTS = 400
local MAX_FIELDS = 120
local MAX_ARRAY_ITEMS = 20

local TARGET_METHODS = {
    callbackSubMenuDecide = true,
    setEquipData = true,
    setEquipWork = true,
    updateCurrentEquipData = true,
    setWeaponData = true,
    setArmorData = true,
    setAmuletData = true,
    sendEquipIndexToPl = true,
    sendEquipCancelToPl = true,
    resetCurrentEquipSet = true,
}

local state = {
    frame = 0,
    events = {},
    hooks = {},
    enum_equip_index = {},
    type_schemas = {},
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

local function object_type_name(obj)
    if obj == nil then return nil end
    return quiet(function()
        return obj:get_type_definition():get_full_name()
    end)
end

local function field_type_name(field)
    if field == nil then return nil end
    return quiet(function()
        local ty = field:get_type()
        return ty and ty:get_full_name() or nil
    end)
end

local function raw_arg_int(arg)
    if arg == nil then return nil end
    return quiet(function() return sdk.to_int64(arg) end)
end

local function get_array_element(array, index)
    if array == nil then return nil end

    local value = quiet(function() return array:get_element(index) end)
    if value ~= nil then return value end

    value = quiet(function() return array[index] end)
    if value ~= nil then return value end

    return quiet(function() return array:get_Item(index) end)
end

local function array_snapshot(value)
    if value == nil then return nil end
    local size = quiet(function() return value:get_size() end)
    if type(size) ~= "number" then return nil end

    local output = {
        size = size,
        values = {},
    }

    local count = math.min(size, MAX_ARRAY_ITEMS)
    for i = 0, count - 1 do
        local element = get_array_element(value, i)
        local scalar = scalarize(element, 0)
        if scalar ~= nil then
            output.values[#output.values + 1] = {
                index = i,
                value = scalar,
            }
        else
            output.values[#output.values + 1] = {
                index = i,
                type_name = object_type_name(element),
            }
        end
    end

    return output
end

local function value_snapshot(value, declared_type)
    if value == nil then return nil end

    local scalar = scalarize(value, 0)
    if scalar ~= nil then return scalar end

    local array = array_snapshot(value)
    if array ~= nil then
        array.type_name = declared_type or object_type_name(value)
        return array
    end

    return {
        type_name = object_type_name(value) or declared_type or type(value),
    }
end

local function object_snapshot(obj)
    if obj == nil then return nil end

    local td = quiet(function() return obj:get_type_definition() end)
    if td == nil then
        return {
            type_name = object_type_name(obj),
            unreadable = true,
        }
    end

    local output = {
        type_name = quiet(function() return td:get_full_name() end),
        fields = {},
    }

    local fields = quiet(function() return td:get_fields() end)
    if fields == nil then
        output.fields_unavailable = true
        return output
    end

    local seen = 0
    for _, field in pairs(fields) do
        if seen >= MAX_FIELDS then
            output.fields_truncated = true
            break
        end

        local is_static = quiet(function() return field:is_static() end)
        if is_static ~= true then
            local name = quiet(function() return field:get_name() end)
            if name ~= nil then
                seen = seen + 1
                local declared_type = field_type_name(field)
                local value = quiet(function() return obj:get_field(name) end)
                output.fields[name] = {
                    declared_type = declared_type,
                    value = value_snapshot(value, declared_type),
                }
            end
        end
    end

    return output
end

local function type_schema(type_name)
    local td = sdk.find_type_definition(type_name)
    if td == nil then return { found = false } end

    local output = {
        found = true,
        fields = {},
        methods = {},
    }

    local fields = quiet(function() return td:get_fields() end)
    if fields ~= nil then
        for _, field in pairs(fields) do
            output.fields[#output.fields + 1] = {
                name = quiet(function() return field:get_name() end),
                type_name = field_type_name(field),
                is_static = quiet(function() return field:is_static() end),
            }
        end
    end

    local methods = quiet(function() return td:get_methods() end)
    if methods ~= nil then
        for _, method in pairs(methods) do
            local name = quiet(function() return method:get_name() end)
            if TARGET_METHODS[name] then
                output.methods[#output.methods + 1] = name
            end
        end
    end

    return output
end

local function enum_map(type_name)
    local result = {}
    local td = sdk.find_type_definition(type_name)
    if td == nil then return result end

    local fields = quiet(function() return td:get_fields() end)
    if fields == nil then return result end

    for _, field in pairs(fields) do
        local is_static = quiet(function() return field:is_static() end)
        if is_static == true then
            local name = quiet(function() return field:get_name() end)
            local raw = quiet(function() return field:get_data(nil) end)
            local value = scalarize(raw, 0)
            if name ~= nil and value ~= nil then
                result[tostring(value)] = name
            end
        end
    end

    return result
end

local function get_create_info()
    local pm = sdk.get_managed_singleton("app.PlayerManager")
    if pm == nil then return nil end

    local master = quiet(function() return pm:getMasterPlayer() end)
    if master == nil then return nil end

    local holder = quiet(function() return master:get_ContextHolder() end)
    if holder == nil then return nil end

    local hunter = quiet(function() return holder:get_Hunter() end)
    if hunter == nil then return nil end

    return quiet(function() return hunter:get_CreateInfo() end)
end

local function field_scalar(obj, field_name)
    if obj == nil then return nil end
    return scalarize(quiet(function() return obj:get_field(field_name) end), 0)
end

local function create_info_snapshot()
    local ci = get_create_info()
    if ci == nil then return { available = false } end

    local armor = quiet(function() return ci:get_field("_ArmorSeriesID") end)
    local armor_values = {}
    for i = 0, 4 do
        armor_values[#armor_values + 1] = scalarize(get_array_element(armor, i), 0)
    end

    return {
        available = true,
        wp_type = field_scalar(ci, "_WpType"),
        wp_id = field_scalar(ci, "_WpID"),
        reserve_wp_type = field_scalar(ci, "_ReserveWpType"),
        reserve_wp_id = field_scalar(ci, "_ReserveWpID"),
        armor_series = armor_values,
        amulet_type = field_scalar(ci, "_AmuletType"),
        amulet_level = field_scalar(ci, "_AmuletLevel"),
    }
end

local function method_signature(method)
    local name = quiet(function() return method:get_name() end) or "?"
    local params = {}
    local param_types = quiet(function() return method:get_param_types() end)
    if param_types ~= nil then
        pcall(function()
            for _, pt in ipairs(param_types) do
                params[#params + 1] = quiet(function() return pt:get_full_name() end) or "?"
            end
        end)
    end
    return name .. "(" .. table.concat(params, ", ") .. ")"
end

local function describe_arg(arg, index)
    if arg == nil then return { kind = "nil" } end

    local managed = quiet(function() return sdk.to_managed_object(arg) end)
    if managed ~= nil then
        local type_name = object_type_name(managed)
        local output = {
            kind = "managed",
            type_name = type_name,
        }

        if type_name == "app.EquipDef.EquipSet"
            or type_name == "app.savedata.cEquipWork" then
            output.object = object_snapshot(managed)
        end

        return output
    end

    local raw = raw_arg_int(arg)
    local output = {
        kind = "opaque",
        raw_int64 = raw,
    }

    -- Common position for app.EquipDef.EQUIP_INDEX in the probed overloads.
    if raw ~= nil then
        local low32 = raw & 0xFFFFFFFF
        output.low32 = low32
        local enum_name = state.enum_equip_index[tostring(low32)]
        if enum_name ~= nil then output.equip_index_enum = enum_name end
    end

    return output
end

local function save_output()
    local output = {
        schema_version = 1,
        read_only = true,
        source = "Monster Hunter Wilds runtime / REFramework",
        purpose = "Find earliest equipment selection mutation before cHunterCreateInfo changes",
        hooks = state.hooks,
        equip_index_enum = state.enum_equip_index,
        type_schemas = state.type_schemas,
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

local function add_pre_event(signature, args)
    local event = {
        frame = state.frame,
        phase = "PRE",
        method = signature,
        current = create_info_snapshot(),
        args = {},
    }

    for i = 2, 7 do
        if args[i] ~= nil then
            event.args[tostring(i)] = describe_arg(args[i], i)
        end
    end

    append_event(event)
    info(string.format(
        "PRE %s main=%s/%s reserve=%s/%s",
        signature,
        tostring(event.current.wp_type),
        tostring(event.current.wp_id),
        tostring(event.current.reserve_wp_type),
        tostring(event.current.reserve_wp_id)
    ))
end

local function add_post_event(signature)
    local current = create_info_snapshot()
    append_event({
        frame = state.frame,
        phase = "POST",
        method = signature,
        current = current,
    })

    info(string.format(
        "POST %s main=%s/%s reserve=%s/%s",
        signature,
        tostring(current.wp_type),
        tostring(current.wp_id),
        tostring(current.reserve_wp_type),
        tostring(current.reserve_wp_id)
    ))
end

local function install_hooks()
    local td = sdk.find_type_definition("app.GUI080001")
    if td == nil then
        err("app.GUI080001 missing")
        return
    end

    local methods = quiet(function() return td:get_methods() end)
    if methods == nil then
        err("app.GUI080001 methods unavailable")
        return
    end

    for _, method in pairs(methods) do
        local name = quiet(function() return method:get_name() end)
        if TARGET_METHODS[name] then
            local signature = "app.GUI080001." .. method_signature(method)
            local ok, hook_error = pcall(function()
                sdk.hook(method, function(args)
                    local pre_ok, pre_error = pcall(add_pre_event, signature, args)
                    if not pre_ok then err(signature .. " PRE: " .. tostring(pre_error)) end
                    return sdk.PreHookResult.CALL_ORIGINAL
                end, function(retval)
                    local post_ok, post_error = pcall(add_post_event, signature)
                    if not post_ok then err(signature .. " POST: " .. tostring(post_error)) end
                    return retval
                end)
            end)

            if ok then
                state.hooks[signature] = "installed"
                info("HOOK_INSTALLED " .. signature)
            else
                state.hooks[signature] = "error: " .. tostring(hook_error)
                err("HOOK_ERROR " .. signature .. ": " .. tostring(hook_error))
            end
        end
    end
end

state.enum_equip_index = enum_map("app.EquipDef.EQUIP_INDEX")
state.type_schemas["app.EquipDef.EquipSet"] = type_schema("app.EquipDef.EquipSet")
state.type_schemas["app.savedata.cEquipWork"] = type_schema("app.savedata.cEquipWork")
state.type_schemas["app.GUI080001"] = type_schema("app.GUI080001")

install_hooks()
save_output()

re.on_frame(function()
    state.frame = state.frame + 1
end)

re.on_draw_ui(function()
    if imgui.tree_node("MHWilds AP - Equipment Selection Probe") then
        imgui.text("Read-only Step 9j early-selection probe")
        imgui.text("Output: reframework/data/" .. OUTPUT_FILE)
        imgui.text("Events captured: " .. tostring(#state.events))
        if state.last_error ~= nil then
            imgui.text("Last error: " .. tostring(state.last_error))
        end
        if imgui.button("Clear selection probe events") then
            state.events = {}
            save_output()
            info("EVENTS_CLEARED")
        end
        if imgui.button("Dump selection probe now") then save_output() end
        imgui.tree_pop()
    end
end)

info("Loaded; read-only early equipment selection probe active")
