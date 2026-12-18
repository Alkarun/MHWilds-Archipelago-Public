-- Monster Hunter Wilds Archipelago - Step 9R selected-loadout inspector
-- DEBUG ONLY. Do not ship/copy this file in the normal release install.
--
-- Purpose:
--   applyHunterEquip() is now runtime-validated as the saved equipment-set
--   commit boundary. Before writing the production selective guard, we need to
--   identify the exact object returned by getEquipMyset(index) and the fields
--   that contain weapon/reserve/armor/talisman data.
--
-- Safety:
--   * Hooks only selectMyset(Int32) and applyHunterEquip().
--   * Does not inspect managed objects from inside the hooked game call.
--   * While connected to AP, applyHunterEquip() is still blocked so an illegal
--     preset cannot be committed during this diagnostic.
--   * Reflection + JSON work is deferred to the next frame.

local AP = require("AP_REF/core")
local Notifications = require("AP_CLIENT/Notifications")

local PREFIX = "[MHWildsAP Step9R LoadoutInspect] "
local OUTPUT_FILE = "MHWildsAP_selected_loadout_inspect.json"
local TYPE_NAME = "app.GUI080004MysetMenu"

local state = {
    installed = false,
    selected_index = nil,
    pending = nil,
    frame = 0,
    captures = {},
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
    if not ok then return nil, tostring(value) end
    return value, nil
end

local function managed(value)
    if value == nil then return nil end
    return quiet(function() return sdk.to_managed_object(value) end)
end

local function arg_int32(value)
    local raw = quiet(function() return sdk.to_int64(value) end)
    if raw == nil then return nil end
    return raw & 0xFFFFFFFF
end

local function type_name(td)
    if td == nil then return nil end
    return quiet(function() return td:get_full_name() end)
        or quiet(function() return td:get_name() end)
end

local function primitive_value(value, field_type)
    if value == nil then return nil end
    local t = tostring(field_type or "")

    if type(value) == "number" or type(value) == "boolean" or type(value) == "string" then
        return value
    end

    if t == "System.Boolean" then
        local n = quiet(function() return sdk.to_int64(value) end)
        if n ~= nil then return (n & 1) == 1 end
    end

    if t:find("System.Int", 1, true) ~= nil
        or t:find("System.UInt", 1, true) ~= nil
        or t:find("System.Byte", 1, true) ~= nil
        or t:find("System.SByte", 1, true) ~= nil then
        return quiet(function() return sdk.to_int64(value) end)
    end

    if t == "System.Single" then
        return quiet(function() return sdk.to_float(value) end)
    end
    if t == "System.Double" then
        return quiet(function() return sdk.to_double(value) end)
    end

    return nil
end

local function describe_type(td)
    local out = {
        type = type_name(td),
        fields = {},
    }
    if td == nil then return out end

    local fields = quiet(function() return td:get_fields() end)
    if type(fields) ~= "table" then return out end

    for _, field in ipairs(fields) do
        local name = quiet(function() return field:get_name() end)
        local ftd = quiet(function() return field:get_type() end)
        out.fields[#out.fields + 1] = {
            name = tostring(name or "?"),
            type = tostring(type_name(ftd) or "?"),
        }
    end
    return out
end

local function describe_object(obj)
    if obj == nil then return { object = "nil" } end

    local td = quiet(function() return obj:get_type_definition() end)
    local result = describe_type(td)
    result.values = {}

    local fields = td and quiet(function() return td:get_fields() end) or nil
    if type(fields) ~= "table" then return result end

    for _, field in ipairs(fields) do
        local name = quiet(function() return field:get_name() end)
        local ftd = quiet(function() return field:get_type() end)
        local fname = tostring(name or "?")
        local ftype = tostring(type_name(ftd) or "?")
        local value = quiet(function() return obj:get_field(fname) end)
        local scalar = primitive_value(value, ftype)

        local entry = {
            name = fname,
            type = ftype,
        }
        if scalar ~= nil then
            entry.value = scalar
        elseif value ~= nil then
            local child = managed(value)
            if child ~= nil then
                local ctd = quiet(function() return child:get_type_definition() end)
                entry.object_type = type_name(ctd)
                -- One metadata level only: enough to reveal where the actual
                -- equipment payload lives without recursively walking game data.
                entry.object_fields = describe_type(ctd).fields
            else
                entry.value_text = tostring(value)
            end
        end
        result.values[#result.values + 1] = entry
    end

    return result
end

local function save_output(reason)
    local payload = {
        schema_version = 1,
        debug_only = true,
        blocks_apply = true,
        reason = reason,
        selected_index = state.selected_index,
        captures = state.captures,
        last_error = state.last_error,
    }
    local ok, result = pcall(function()
        return json.dump_file(OUTPUT_FILE, payload, 2)
    end)
    if not ok or result == false then
        err("Could not write " .. OUTPUT_FILE .. ": " .. tostring(result))
        return false
    end
    return true
end

local function notify_block(index)
    if Notifications ~= nil and type(Notifications.push) == "function" then
        pcall(function()
            Notifications.push(
                "error",
                "EQUIPMENT SET INSPECTED",
                "Step 9R debug captured set " .. tostring(index) .. "; apply remains blocked.",
                {
                    duration = 3.8,
                    dedupe_key = "step9r_loadout_inspect:" .. tostring(index),
                    dedupe_window = 0.7,
                }
            )
        end)
    end
end

local function inspect_pending()
    local pending = state.pending
    if pending == nil or state.frame <= pending.frame then return end
    state.pending = nil

    local menu = pending.menu
    local index = pending.index
    local capture = {
        frame = state.frame,
        index = index,
    }

    if menu == nil or index == nil then
        capture.error = "menu or selected index unavailable"
    else
        local myset, call_error = quiet(function()
            return menu:call("getEquipMyset(System.Int32)", index)
        end)
        if myset == nil then
            capture.error = "getEquipMyset returned nil: " .. tostring(call_error or "no error")
        else
            capture.myset = describe_object(myset)
        end
    end

    state.captures[#state.captures + 1] = capture
    if #state.captures > 12 then table.remove(state.captures, 1) end
    save_output("CAPTURE")

    if capture.error ~= nil then
        err("CAPTURE_FAILED index=" .. tostring(index) .. " reason=" .. tostring(capture.error))
    else
        info("CAPTURE_OK index=" .. tostring(index) .. " type=" .. tostring(capture.myset and capture.myset.type))
    end
end

local function install()
    local td = sdk.find_type_definition(TYPE_NAME)
    if td == nil then
        err("TYPE_MISSING " .. TYPE_NAME)
        return false
    end

    local select_method = quiet(function()
        return td:get_method("selectMyset(System.Int32)")
    end)
    local apply_method = quiet(function()
        return td:get_method("applyHunterEquip")
    end)

    if select_method == nil or apply_method == nil then
        err("METHOD_MISSING selectMyset=" .. tostring(select_method ~= nil) .. " applyHunterEquip=" .. tostring(apply_method ~= nil))
        return false
    end

    sdk.hook(select_method, function(args)
        local index = arg_int32(args[3])
        if index ~= nil then
            state.selected_index = index
            info("SELECT index=" .. tostring(index))
        end
        return sdk.PreHookResult.CALL_ORIGINAL
    end, nil)

    sdk.hook(apply_method, function(args)
        if AP == nil or AP.slot_connected ~= true then
            return sdk.PreHookResult.CALL_ORIGINAL
        end

        state.pending = {
            menu = managed(args[2]),
            index = state.selected_index,
            frame = state.frame,
        }
        info("APPLY_CAPTURE_QUEUED index=" .. tostring(state.selected_index) .. " apply=BLOCKED")
        notify_block(state.selected_index)
        return sdk.PreHookResult.SKIP_ORIGINAL
    end, nil)

    state.installed = true
    save_output("INSTALLED")
    info("READY safe_deferred_inspection=true apply_blocked=true output=reframework/data/" .. OUTPUT_FILE)
    return true
end

re.on_frame(function()
    state.frame = state.frame + 1
    inspect_pending()
end)

re.on_draw_ui(function()
    if imgui.tree_node("MHWilds AP - Step 9R Selected Loadout Inspect [DEBUG]") then
        imgui.text("DEBUG ONLY - selected saved-set structure inspector")
        imgui.text("Connected AP slot: " .. tostring(AP ~= nil and AP.slot_connected == true))
        imgui.text("Installed: " .. tostring(state.installed))
        imgui.text("Last selected set index: " .. tostring(state.selected_index))
        imgui.text("Captures: " .. tostring(#state.captures))
        imgui.text("Apply is blocked while AP is connected")
        imgui.text("Output: reframework/data/" .. OUTPUT_FILE)
        if state.last_error ~= nil then imgui.text("Last error: " .. tostring(state.last_error)) end
        imgui.tree_pop()
    end
end)

install()
