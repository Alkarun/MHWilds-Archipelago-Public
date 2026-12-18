-- Monster Hunter Wilds Archipelago - equipment runtime probe
-- Step 9d v3: authoritative current equipment + rarity enum decoding.
--
-- Install as:
--   reframework/autorun/MHWildsAP_probe_equipment.lua
--
-- Output:
--   reframework/data/MHWildsAP_equipment_probe.json
--
-- READ-ONLY: this script never changes equipment, inventory or save data.

local PREFIX = "[MHWildsAP EquipProbe] "
local OUTPUT_FILE = "MHWildsAP_equipment_probe.json"
local AUTO_DELAY_FRAMES = 360

local state = {
    frame = 0,
    probed = false,
    probing = false,
    last_error = nil,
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
        return nil, false
    end
    return value, true
end

local function quiet(fn)
    local ok, value = pcall(fn)
    if not ok then return nil end
    return value
end

local function readable(value)
    local kind = type(value)
    if value == nil then return nil end
    if kind == "number" or kind == "string" or kind == "boolean" then
        return value
    end
    return tostring(value)
end

local function object_type_name(obj)
    if obj == nil then return nil end
    return quiet(function()
        return obj:get_type_definition():get_full_name()
    end)
end

local function find_method(type_name, candidates)
    local td = sdk.find_type_definition(type_name)
    if td == nil then return nil, nil end

    for _, signature in ipairs(candidates) do
        local method = quiet(function() return td:get_method(signature) end)
        if method ~= nil then return method, signature end
    end
    return nil, nil
end

local function enum_map(type_name)
    local td = sdk.find_type_definition(type_name)
    local result = {}
    if td == nil then return result end

    local fields = quiet(function() return td:get_fields() end)
    if fields == nil then return result end

    for _, field in pairs(fields) do
        local name = quiet(function() return field:get_name() end)
        if type(name) == "string" and name ~= "value__" then
            local value = quiet(function() return field:get_data() end)
            if type(value) == "number" then
                result[tostring(value)] = name
            end
        end
    end
    return result
end

local function scalarize(value, depth)
    if value == nil or depth > 3 then return nil end
    local kind = type(value)
    if kind == "number" or kind == "string" or kind == "boolean" then
        return value
    end

    for _, field_name in ipairs({ "_Value", "Value", "value__" }) do
        local nested = quiet(function() return value:get_field(field_name) end)
        if nested ~= nil then
            local scalar = scalarize(nested, depth + 1)
            if scalar ~= nil then return scalar end
        end
    end

    local text = quiet(function() return value:call("ToString()") end)
    if text ~= nil then
        local as_text = tostring(text)
        local as_number = tonumber(as_text)
        if as_number ~= nil then return as_number end
        if as_text ~= "" then return as_text end
    end

    return nil
end

local function field_scalar(obj, field_name)
    if obj == nil then return nil end
    local value = quiet(function() return obj:get_field(field_name) end)
    return scalarize(value, 0)
end

local function rarity_info(raw_value, rarity_enum)
    if raw_value == nil then return nil end

    local number = tonumber(raw_value)
    local label = number ~= nil and rarity_enum[tostring(number)] or nil
    local rank = nil
    if type(label) == "string" then
        rank = tonumber(label:match("^RARE(%d+)$"))
    end

    return {
        raw = readable(raw_value),
        enum = label,
        rank = rank,
    }
end

local function object_rarity(obj, rarity_enum)
    if obj == nil then return nil end

    local rare = quiet(function() return obj:get_field("_Rare") end)
    if rare == nil then
        rare = quiet(function() return obj:call("get_Rare") end)
    end
    if rare == nil then return nil end

    return rarity_info(scalarize(rare, 0), rarity_enum)
end

local function system_array_size(array)
    if array == nil then return nil end

    local size = quiet(function() return array:get_size() end)
    if type(size) == "number" then return size end

    size = quiet(function() return array:get_Count() end)
    if type(size) == "number" then return size end

    size = quiet(function() return array:get_Length() end)
    if type(size) == "number" then return size end
    return nil
end

local function system_array_element(array, index)
    if array == nil then return nil end

    local value = quiet(function() return array:get_element(index) end)
    if value ~= nil then return value end

    value = quiet(function() return array[index] end)
    if value ~= nil then return value end

    value = quiet(function() return array:get_Item(index) end)
    return value
end

local function system_array_scalars(array, max_count)
    local result = {}
    local count = tonumber(system_array_size(array)) or 0
    if max_count ~= nil and count > max_count then count = max_count end

    for i = 0, count - 1 do
        local value = system_array_element(array, i)
        result[#result + 1] = {
            index = i,
            value = readable(scalarize(value, 0)),
        }
    end
    return result
end

local function get_player_chain()
    local output = {}

    local pm = sdk.get_managed_singleton("app.PlayerManager")
    output.player_manager = object_type_name(pm)
    if pm == nil then
        output.error = "PlayerManager not available"
        return output
    end

    local master = quiet(function() return pm:getMasterPlayer() end)
    output.master_type = object_type_name(master)
    if master == nil then
        output.error = "master player unavailable"
        return output
    end

    local holder = quiet(function() return master:get_ContextHolder() end)
    output.context_holder_type = object_type_name(holder)
    if holder == nil then
        output.error = "ContextHolder unavailable"
        return output
    end

    local hunter_context = quiet(function() return holder:get_Hunter() end)
    output.hunter_context_type = object_type_name(hunter_context)
    if hunter_context == nil then
        output.error = "Hunter context unavailable"
        return output
    end

    local create_info = quiet(function() return hunter_context:get_CreateInfo() end)
    output.create_info_type = object_type_name(create_info)
    if create_info == nil then
        output.error = "CreateInfo unavailable"
        return output
    end

    output._master = master
    output._holder = holder
    output._hunter_context = hunter_context
    output._create_info = create_info
    return output
end

local function weapondef_call(method_name, wp_type, wp_id)
    local method, signature = find_method("app.WeaponDef", {
        method_name .. "(app.WeaponDef.TYPE, System.Int32)",
        method_name .. "(app.WeaponDef.TYPE, int)",
        method_name,
    })
    if method == nil then return nil, signature end

    local value = quiet(function()
        return method:call(nil, wp_type, wp_id)
    end)
    return value, signature
end

local function probe_current_weapon(create_info, rarity_enum, weapon_type_enum)
    local output = {}
    if create_info == nil then
        output.error = "CreateInfo unavailable"
        return output
    end

    local wp_type = field_scalar(create_info, "_WpType")
    local wp_id = field_scalar(create_info, "_WpID")
    output.type = readable(wp_type)
    output.type_enum = wp_type ~= nil and weapon_type_enum[tostring(wp_type)] or nil
    output.id = readable(wp_id)

    if type(wp_type) ~= "number" or type(wp_id) ~= "number" then
        output.error = "CreateInfo _WpType/_WpID were not numeric"
        return output
    end

    local rare_value, rare_signature = weapondef_call("Rare", wp_type, wp_id)
    output.weapondef_rare_signature = rare_signature
    output.weapondef_rarity = rarity_info(scalarize(rare_value, 0), rarity_enum)

    local data, data_signature = weapondef_call("Data", wp_type, wp_id)
    output.weapondef_data_signature = data_signature
    output.data_type = object_type_name(data)
    if data ~= nil then
        output.data_index = readable(field_scalar(data, "_Index"))
        output.data_type_field = readable(field_scalar(data, "_Type"))
        output.data_model_id = readable(field_scalar(data, "_ModelId"))
        output.data_rarity = object_rarity(data, rarity_enum)
    end

    return output
end

local function probe_armor(rarity_enum)
    local method, signature = find_method("app.EquipUtil", {
        "getEquipCurrentArmorDatas()",
        "getEquipCurrentArmorDatas",
    })

    local output = {
        method_signature = signature,
        entries = {},
    }
    if method == nil then
        output.error = "getEquipCurrentArmorDatas method not found"
        return output
    end

    local array = quiet(function() return method:call(nil) end)
    if array == nil then
        output.error = "getEquipCurrentArmorDatas returned nil"
        return output
    end

    output.container_type = object_type_name(array)
    output.count = system_array_size(array)

    local count = tonumber(output.count) or 0
    if count > 10 then count = 10 end
    for i = 0, count - 1 do
        local obj = system_array_element(array, i)
        output.entries[#output.entries + 1] = {
            slot_index = i,
            type_name = object_type_name(obj),
            index = readable(field_scalar(obj, "_Index")),
            sort_id = readable(field_scalar(obj, "_SortId")),
            series = readable(field_scalar(obj, "_Series")),
            rarity = object_rarity(obj, rarity_enum),
        }
    end

    return output
end

local function strip_runtime_refs(player)
    local output = {}
    for key, value in pairs(player) do
        if type(key) ~= "string" or key:sub(1, 1) ~= "_" then
            output[key] = value
        end
    end
    return output
end

local function probe_equipment()
    if state.probing then return false end
    state.probing = true
    state.last_error = nil
    info("Starting read-only equipment probe v3...")

    local rarity_enum = enum_map("app.ItemDef.RARE")
    local weapon_type_enum = enum_map("app.WeaponDef.TYPE")
    local player = get_player_chain()
    local create_info = player._create_info

    local output = {
        schema_version = 3,
        source = "Monster Hunter Wilds runtime / REFramework",
        read_only = true,
        rarity_enum = rarity_enum,
        weapon_type_enum = weapon_type_enum,
        player_chain = strip_runtime_refs(player),
        current_weapon = probe_current_weapon(create_info, rarity_enum, weapon_type_enum),
        armor = probe_armor(rarity_enum),
    }

    if create_info ~= nil then
        output.create_info = {
            wp_type = readable(field_scalar(create_info, "_WpType")),
            wp_id = readable(field_scalar(create_info, "_WpID")),
            armor_series_ids = system_array_scalars(
                quiet(function() return create_info:get_field("_ArmorSeriesID") end), 8
            ),
            armor_upgrade_levels = system_array_scalars(
                quiet(function() return create_info:get_field("_ArmorUpgradeLevel") end), 8
            ),
        }
    end

    local ok, result = pcall(function()
        return json.dump_file(OUTPUT_FILE, output, 2)
    end)
    state.probing = false

    if not ok or result == false then
        err("Could not write " .. OUTPUT_FILE .. ": " .. tostring(result))
        return false
    end

    state.probed = true
    info("DONE output=reframework/data/" .. OUTPUT_FILE)
    info(string.format(
        "CURRENT_WEAPON type=%s(%s) id=%s rarity=%s",
        tostring(output.current_weapon.type),
        tostring(output.current_weapon.type_enum),
        tostring(output.current_weapon.id),
        tostring(output.current_weapon.weapondef_rarity and output.current_weapon.weapondef_rarity.enum)
    ))
    info("ARMOR_ENTRIES=" .. tostring(output.armor.count))
    for _, entry in ipairs(output.armor.entries or {}) do
        info(string.format(
            "ARMOR_SLOT_%s index=%s rarity=%s",
            tostring(entry.slot_index),
            tostring(entry.index),
            tostring(entry.rarity and entry.rarity.enum)
        ))
    end
    return true
end

re.on_frame(function()
    if state.probed or state.probing then return end
    state.frame = state.frame + 1
    if state.frame == AUTO_DELAY_FRAMES then
        probe_equipment()
    end
end)

re.on_draw_ui(function()
    if imgui.tree_node("MHWilds AP - Equipment Probe") then
        imgui.text("Read-only Step 9d equipment probe v3")
        imgui.text("Output: reframework/data/" .. OUTPUT_FILE)
        imgui.text("Status: " .. (state.probed and "done" or (state.probing and "probing" or "waiting")))
        if state.last_error ~= nil then
            imgui.text("Last error: " .. tostring(state.last_error))
        end
        if imgui.button("Probe equipment now") then
            probe_equipment()
        end
        imgui.tree_pop()
    end
end)

info("Loaded v3; automatic probe after " .. tostring(AUTO_DELAY_FRAMES) .. " frames")
