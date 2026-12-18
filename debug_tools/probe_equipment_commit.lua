-- Monster Hunter Wilds Archipelago - equipment commit-path probe
-- Step 9g diagnostics: identify the real equip/apply method that must be gated.
--
-- Install as:
--   reframework/autorun/MHWildsAP_probe_equipment_commit.lua
--
-- Output:
--   reframework/data/MHWildsAP_equipment_commit_probe.json
--
-- READ-ONLY. Every hook returns CALL_ORIGINAL and this script never edits gear,
-- save data, menu state or Archipelago state. It intentionally does not hook
-- GUI080001.onClose(); Step 9f proved that onClose is too late to cancel exit.

local PREFIX = "[MHWildsAP EquipCommitProbe] "
local OUTPUT_FILE = "MHWildsAP_equipment_commit_probe.json"

local TARGET_METHODS = {
    callbackSubMenuDecide = true,
    sendEquipIndexToPl = true,
    setWeaponData = true,
    setArmorData = true,
    setAmuletData = true,
    setEquipData = true,
    updateCurrentEquipData = true,
    resetCurrentEquipSet = true,
}

local state = {
    frame = 0,
    events = {},
    hooks = {},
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

local function field_value(obj, name)
    if obj == nil then return nil end
    local raw = quiet(function() return obj:get_field(name) end)
    return scalarize(raw, 0)
end

local function array_values(array, count)
    local result = {}
    if array == nil then return result end
    for i = 0, count - 1 do
        local raw = quiet(function() return array:get_element(i) end)
        if raw == nil then raw = quiet(function() return array[i] end) end
        result[#result + 1] = scalarize(raw, 0)
    end
    return result
end

local function equipment_snapshot()
    local ci = get_create_info()
    if ci == nil then return { available = false } end

    local armor = quiet(function() return ci:get_field("_ArmorSeriesID") end)
    return {
        available = true,
        wp_type = field_value(ci, "_WpType"),
        wp_id = field_value(ci, "_WpID"),
        reserve_wp_type = field_value(ci, "_ReserveWpType"),
        reserve_wp_id = field_value(ci, "_ReserveWpID"),
        amulet_type = field_value(ci, "_AmuletType"),
        amulet_level = field_value(ci, "_AmuletLevel"),
        armor_series = array_values(armor, 5),
    }
end

local function describe_arg(arg)
    if arg == nil then return { kind = "nil" } end

    local obj = quiet(function() return sdk.to_managed_object(arg) end)
    if obj ~= nil then
        return {
            kind = "managed",
            type_name = object_type_name(obj),
        }
    end

    return { kind = "opaque" }
end

local function save_output()
    local output = {
        schema_version = 1,
        read_only = true,
        source = "Monster Hunter Wilds runtime / REFramework",
        hooks = state.hooks,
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

local function add_event(phase, signature, args)
    local event = {
        frame = state.frame,
        phase = phase,
        method = signature,
        equipment = equipment_snapshot(),
    }

    if args ~= nil then
        event.args = {}
        -- args[1]/args[2] are hook/runtime/self slots depending on method type.
        -- Recording only managed type names is enough to identify candidate
        -- objects without invoking unsafe ToString() on RE Engine ValueTypes.
        for i = 2, 7 do
            if args[i] ~= nil then
                event.args[tostring(i)] = describe_arg(args[i])
            end
        end
    end

    state.events[#state.events + 1] = event
    if #state.events > 200 then table.remove(state.events, 1) end
    save_output()

    info(string.format(
        "EVENT phase=%s method=%s main=%s/%s reserve=%s/%s amulet=%s/%s",
        tostring(phase),
        tostring(signature),
        tostring(event.equipment.wp_type),
        tostring(event.equipment.wp_id),
        tostring(event.equipment.reserve_wp_type),
        tostring(event.equipment.reserve_wp_id),
        tostring(event.equipment.amulet_type),
        tostring(event.equipment.amulet_level)
    ))
end

local function install_candidate_hooks()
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
            local signature = method_signature(method)
            local key = "app.GUI080001." .. signature

            local ok, hook_error = pcall(function()
                sdk.hook(method, function(args)
                    local pre_ok, pre_error = pcall(add_event, "PRE", key, args)
                    if not pre_ok then err(key .. " pre: " .. tostring(pre_error)) end
                    return sdk.PreHookResult.CALL_ORIGINAL
                end, function(retval)
                    local post_ok, post_error = pcall(add_event, "POST", key, nil)
                    if not post_ok then err(key .. " post: " .. tostring(post_error)) end
                    return retval
                end)
            end)

            if ok then
                state.hooks[key] = "installed"
                info("HOOK_INSTALLED " .. key)
            else
                state.hooks[key] = "error: " .. tostring(hook_error)
                err("HOOK_ERROR " .. key .. ": " .. tostring(hook_error))
            end
        end
    end

    save_output()
end

install_candidate_hooks()

re.on_frame(function()
    state.frame = state.frame + 1
end)

re.on_draw_ui(function()
    if imgui.tree_node("MHWilds AP - Equipment Commit Probe") then
        imgui.text("Read-only Step 9g commit-path probe")
        imgui.text("Output: reframework/data/" .. OUTPUT_FILE)
        imgui.text("Events captured: " .. tostring(#state.events))
        if state.last_error ~= nil then
            imgui.text("Last error: " .. tostring(state.last_error))
        end
        if imgui.button("Dump commit probe now") then save_output() end
        imgui.tree_pop()
    end
end)

info("Loaded; equipment commit-path probe active")
