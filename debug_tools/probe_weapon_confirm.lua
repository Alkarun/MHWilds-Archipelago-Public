-- Monster Hunter Wilds Archipelago - weapon confirmation probe v2
-- Step 9m diagnostics: correlate the WeaponData seen by the equipment UI with
-- the authoritative cHunterCreateInfo weapon that is actually equipped, and
-- snapshot the EquipBoxController at the PRE decide boundary.
--
-- READ-ONLY. Every hook calls the original method. No equipment/save/AP state
-- is modified. Output: reframework/data/MHWildsAP_weapon_confirm_probe.json

local PREFIX = "[MHWildsAP WeaponConfirmProbe] "
local OUTPUT_FILE = "MHWildsAP_weapon_confirm_probe.json"
local MAX_EVENTS = 80
local MAX_FIELDS = 120

local frame = 0
local hovered = nil
local state = {
    schema_version = 2,
    read_only = true,
    purpose = "Resolve exact weapon candidate at GUI080001EquipBoxController.decide",
    events = {},
    hooks = {},
    controller_schema = {},
    weapon_data_schema = {},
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

local function managed(arg)
    if arg == nil then return nil end
    return quiet(function() return sdk.to_managed_object(arg) end)
end

local function scalarize(value, depth)
    if value == nil or depth > 3 then return nil end
    local kind = type(value)
    if kind == "number" or kind == "boolean" then return value end
    if kind == "string" then return tonumber(value) or value end

    for _, field_name in ipairs({"_Value", "Value", "value__"}) do
        local nested = quiet(function() return value:get_field(field_name) end)
        if nested ~= nil then
            local result = scalarize(nested, depth + 1)
            if result ~= nil then return result end
        end
    end
    return nil
end

local function object_type_name(obj)
    if obj == nil then return nil end
    return quiet(function() return obj:get_type_definition():get_full_name() end)
end

local function field_type_name(field)
    if field == nil then return nil end
    return quiet(function()
        local ty = field:get_type()
        return ty and ty:get_full_name() or nil
    end)
end

local function field_value(obj, name)
    if obj == nil then return nil end
    return quiet(function() return obj:get_field(name) end)
end

local function field_number(obj, name)
    local value = scalarize(field_value(obj, name), 0)
    if type(value) == "number" then return value end
    return nil
end

local function method_number(obj, names)
    if obj == nil then return nil end
    for _, name in ipairs(names) do
        local value = quiet(function() return obj:call(name) end)
        value = scalarize(value, 0)
        if type(value) == "number" then return value end
    end
    return nil
end

local function find_method(type_name, signature)
    local td = sdk.find_type_definition(type_name)
    if td == nil then return nil end
    return quiet(function() return td:get_method(signature) end)
end

local weapon_rare = find_method("app.WeaponDef", "Rare(app.WeaponDef.TYPE, System.Int32)")

local function display_rarity(weapon_type, weapon_id)
    if weapon_rare == nil or weapon_type == nil or weapon_id == nil then return nil, nil end
    local raw = quiet(function() return weapon_rare:call(nil, weapon_type, weapon_id) end)
    raw = scalarize(raw, 0)
    if type(raw) ~= "number" then return nil, nil end
    return raw + 1, raw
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

local function create_info_snapshot()
    local ci = get_create_info()
    if ci == nil then return { available = false } end

    local wp_type = field_number(ci, "_WpType")
    local wp_id = field_number(ci, "_WpID")
    local reserve_type = field_number(ci, "_ReserveWpType")
    local reserve_id = field_number(ci, "_ReserveWpID")
    local rarity, raw = display_rarity(wp_type, wp_id)
    local reserve_rarity, reserve_raw = display_rarity(reserve_type, reserve_id)

    return {
        available = true,
        wp_type = wp_type,
        wp_id = wp_id,
        wp_raw_rarity = raw,
        wp_display_rarity = rarity,
        reserve_wp_type = reserve_type,
        reserve_wp_id = reserve_id,
        reserve_raw_rarity = reserve_raw,
        reserve_display_rarity = reserve_rarity,
    }
end

local function schema_for(type_name)
    local output = { found = false, fields = {}, methods = {} }
    local td = sdk.find_type_definition(type_name)
    if td == nil then return output end
    output.found = true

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
            if name ~= nil then
                local lower = string.lower(name)
                if lower:find("select", 1, true)
                    or lower:find("cursor", 1, true)
                    or lower:find("equip", 1, true)
                    or lower:find("decide", 1, true)
                    or lower:find("index", 1, true) then
                    output.methods[#output.methods + 1] = name
                end
            end
        end
    end
    return output
end

local function shallow_snapshot(obj, only_relevant)
    if obj == nil then return nil end
    local td = quiet(function() return obj:get_type_definition() end)
    if td == nil then return { type_name = object_type_name(obj), unreadable = true } end

    local output = { type_name = object_type_name(obj), fields = {} }
    local fields = quiet(function() return td:get_fields() end)
    if fields == nil then return output end

    local seen = 0
    for _, field in pairs(fields) do
        if seen >= MAX_FIELDS then
            output.truncated = true
            break
        end
        if quiet(function() return field:is_static() end) ~= true then
            local name = quiet(function() return field:get_name() end)
            if name ~= nil then
                local lower = string.lower(name)
                local relevant = not only_relevant
                    or lower:find("select", 1, true)
                    or lower:find("cursor", 1, true)
                    or lower:find("index", 1, true)
                    or lower:find("equip", 1, true)
                    or lower:find("box", 1, true)
                    or lower:find("list", 1, true)
                    or lower:find("work", 1, true)
                    or lower:find("data", 1, true)
                if relevant then
                    seen = seen + 1
                    local value = field_value(obj, name)
                    local scalar = scalarize(value, 0)
                    if scalar ~= nil then
                        output.fields[name] = scalar
                    elseif value ~= nil then
                        local nested = {
                            type_name = object_type_name(value) or field_type_name(field),
                        }
                        local size = quiet(function() return value:get_size() end)
                        if type(size) == "number" then nested.size = size end
                        output.fields[name] = nested
                    else
                        output.fields[name] = { type_name = field_type_name(field), value = nil }
                    end
                end
            end
        end
    end
    return output
end

local function weapon_data_snapshot(data, weapon_type)
    if data == nil then return nil end
    local snap = shallow_snapshot(data, false)
    snap.rarity_trials = {}

    -- _Index is an inventory/data index, not proven to be WeaponDef's weapon ID.
    -- Try every plausible scalar ID-like field against WeaponDef.Rare so the
    -- actual CreateInfo transition can tell us which mapping is authoritative.
    for name, value in pairs(snap.fields or {}) do
        if type(value) == "number" then
            local lower = string.lower(name)
            if lower:find("id", 1, true)
                or lower:find("index", 1, true)
                or lower:find("model", 1, true)
                or lower:find("sort", 1, true) then
                local display, raw = display_rarity(weapon_type, value)
                snap.rarity_trials[name] = {
                    candidate_id = value,
                    raw = raw,
                    display = display,
                }
            end
        end
    end
    return snap
end

local function describe_raw_arg(arg)
    if arg == nil then return nil end
    local obj = managed(arg)
    if obj ~= nil then
        return {
            kind = "managed",
            type_name = object_type_name(obj),
            object = shallow_snapshot(obj, true),
        }
    end
    local raw = quiet(function() return sdk.to_int64(arg) end)
    return { kind = "opaque", raw_int64 = raw }
end

local function save_output()
    local ok, result = pcall(function()
        return json.dump_file(OUTPUT_FILE, state, 2)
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

local function hover_text(candidate)
    candidate = candidate or hovered
    if candidate == nil then return "hover=none" end
    return string.format(
        "hover=index:%s data_type:%s data_index:%s data_model:%s data_sort:%s",
        tostring(candidate.equip_index),
        tostring(candidate.weapon_type),
        tostring(candidate.data_index),
        tostring(candidate.data_model_id),
        tostring(candidate.data_sort_id)
    )
end

local function read_hover_candidate(equip_set)
    if equip_set == nil then return nil end
    local equip_index = field_number(equip_set, "<EquipIndex>k__BackingField")
        or method_number(equip_set, {"get_EquipIndex()", "get_EquipIndex"})
    if equip_index ~= 0 and equip_index ~= 7 then return nil end

    local data = field_value(equip_set, "<WeaponData>k__BackingField")
    if data == nil then return nil end
    local weapon_type = field_number(data, "_Type")
        or method_number(data, {"get_Type()", "get_Type"})

    return {
        frame = frame,
        equip_index = equip_index,
        weapon_type = weapon_type,
        data_index = field_number(data, "_Index"),
        data_model_id = field_number(data, "_ModelId"),
        data_sort_id = field_number(data, "_SortId"),
        weapon_data = weapon_data_snapshot(data, weapon_type),
    }
end

local function install_hover_observer()
    local signature = "setWeaponData(app.EquipDef.EquipSet, System.Boolean)"
    local method = find_method("app.GUI080001", signature)
    if method == nil then
        state.hooks["app.GUI080001." .. signature] = "missing"
        return
    end

    sdk.hook(method, function(args)
        local equip_set = managed(args[3])
        local candidate = read_hover_candidate(equip_set)
        if candidate ~= nil then
            local changed = hovered == nil
                or hovered.equip_index ~= candidate.equip_index
                or hovered.weapon_type ~= candidate.weapon_type
                or hovered.data_index ~= candidate.data_index
                or hovered.data_model_id ~= candidate.data_model_id
            hovered = candidate
            if changed then
                append_event({
                    frame = frame,
                    phase = "HOVER",
                    candidate = candidate,
                    current = create_info_snapshot(),
                })
                info("HOVER " .. hover_text(candidate))
            end
        end
        return sdk.PreHookResult.CALL_ORIGINAL
    end, nil)

    state.hooks["app.GUI080001." .. signature] = "installed"
    info("HOVER_HOOK_INSTALLED method=app.GUI080001.setWeaponData")
end

local function install_controller_hook(method_name)
    local td = sdk.find_type_definition("app.GUI080001EquipBoxController")
    if td == nil then return end
    local method = quiet(function() return td:get_method(method_name) end)
    if method == nil then
        state.hooks["app.GUI080001EquipBoxController." .. method_name] = "missing"
        return
    end

    sdk.hook(method, function(args)
        local controller = managed(args[2])
        local event = {
            frame = frame,
            phase = "PRE",
            method = method_name,
            current = create_info_snapshot(),
            hover = hovered,
            controller = shallow_snapshot(controller, true),
            getters = {},
            args = {},
        }

        for _, getter in ipairs({
            "get__SelectEquipIndex()",
            "get__SelectOtomoEquipIndex()",
        }) do
            local value = quiet(function() return controller and controller:call(getter) end)
            event.getters[getter] = scalarize(value, 0)
        end

        for i = 3, 7 do
            if args[i] ~= nil then event.args[tostring(i)] = describe_raw_arg(args[i]) end
        end

        append_event(event)
        info(string.format(
            "CONFIRM_PRE method=%s select_equip=%s %s current=%s/%s R%s",
            method_name,
            tostring(event.getters["get__SelectEquipIndex()"]),
            hover_text(),
            tostring(event.current.wp_type),
            tostring(event.current.wp_id),
            tostring(event.current.wp_display_rarity or "?")
        ))
        return sdk.PreHookResult.CALL_ORIGINAL
    end, function(retval)
        local current = create_info_snapshot()
        append_event({
            frame = frame,
            phase = "POST",
            method = method_name,
            current = current,
        })
        info(string.format(
            "CONFIRM_POST method=%s current=%s/%s R%s",
            method_name,
            tostring(current.wp_type),
            tostring(current.wp_id),
            tostring(current.wp_display_rarity or "?")
        ))
        return retval
    end)

    state.hooks["app.GUI080001EquipBoxController." .. method_name] = "installed"
    info("CONFIRM_HOOK_INSTALLED method=app.GUI080001EquipBoxController." .. method_name)
end

local last_identity = nil
local function track_actual_change()
    local current = create_info_snapshot()
    if current.available ~= true then return end
    local identity = table.concat({
        tostring(current.wp_type), tostring(current.wp_id),
        tostring(current.reserve_wp_type), tostring(current.reserve_wp_id)
    }, ":")
    if last_identity == nil then
        last_identity = identity
        return
    end
    if identity ~= last_identity then
        last_identity = identity
        append_event({
            frame = frame,
            phase = "CREATE_INFO_CHANGED",
            current = current,
            last_hover = hovered,
        })
        info(string.format(
            "CREATE_INFO_CHANGED main=%s/%s R%s reserve=%s/%s R%s last_%s",
            tostring(current.wp_type), tostring(current.wp_id),
            tostring(current.wp_display_rarity or "?"),
            tostring(current.reserve_wp_type), tostring(current.reserve_wp_id),
            tostring(current.reserve_display_rarity or "?"),
            hover_text()
        ))
    end
end

state.controller_schema = schema_for("app.GUI080001EquipBoxController")
state.weapon_data_schema = schema_for("app.user_data.WeaponData.cData")
install_hover_observer()
install_controller_hook("decide")
install_controller_hook("plBoxDecide")
install_controller_hook("sendEquipDecideToPl")
save_output()

re.on_frame(function()
    frame = frame + 1
    track_actual_change()
end)

info("Loaded READ_ONLY=true schema_version=2 output=" .. OUTPUT_FILE)
