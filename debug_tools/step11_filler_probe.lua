-- Monster Hunter Wilds Archipelago - Step 11A physical filler probe
-- DEBUG ONLY / READ ONLY.
--
-- Discovers the native save/item APIs needed to replace the logical
-- "Supply Cache" filler with real Wilds rewards. This script performs no
-- inventory, money, point, save, or progression writes.

local PREFIX = "[MHWildsAP Step11FillerProbe] "
local OUTPUT_FILE = "MHWildsAP_step11_filler_probe.json"
local AUTO_MIN_FRAMES = 300

local state = {
    frame = 0,
    dumped = false,
    last_error = nil,
    last_reason = nil,
}

local TYPE_NAMES = {
    "app.SaveDataManager",
    "app.savedata.cUserSaveParam",
    "app.savedata.cBasicParam",
    "app.savedata.cItemParam",
    "app.savedata.cItemWork",
    "app.ItemDef",
    "app.VariousDataManager",
    "app.user_data.ItemData.cData",
}

local METHOD_KEYWORDS = {
    "add", "give", "request", "item", "box", "pouch", "money", "point",
    "num", "count", "stock", "inventory", "save", "getcurrent",
}

-- Localized item names are only used to make the diagnostic output compact.
-- Stable IDs, not localized strings, will be used by production code after
-- runtime validation.
local ITEM_NAME_KEYWORDS = {
    "potion", "mega", "méga", "sphere", "sphère", "armor", "armure",
    "meal", "repas", "voucher", "ticket", "trap", "piège", "piege",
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
    if value == nil or depth > 4 then return nil end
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

local function full_type_name(td)
    if td == nil then return nil end
    return quiet(function() return td:get_full_name() end)
end

local function contains_keyword(text, keywords)
    if type(text) ~= "string" then return false end
    local lowered = string.lower(text)
    for _, keyword in ipairs(keywords) do
        if string.find(lowered, keyword, 1, true) ~= nil then
            return true
        end
    end
    return false
end

local function method_signature(method)
    local name = quiet(function() return method:get_name() end) or "?"
    local return_type = full_type_name(quiet(function() return method:get_return_type() end)) or "?"
    local params = {}
    local param_types = quiet(function() return method:get_param_types() end)
    if param_types ~= nil then
        pcall(function()
            for _, pt in pairs(param_types) do
                params[#params + 1] = full_type_name(pt) or "?"
            end
        end)
    end
    return {
        name = name,
        return_type = return_type,
        param_types = params,
        signature = name .. "(" .. table.concat(params, ", ") .. ")",
    }
end

local function collect_type(type_name)
    local td = sdk.find_type_definition(type_name)
    local result = {
        type_name = type_name,
        found = td ~= nil,
        fields = {},
        methods = {},
    }
    if td == nil then return result end

    local fields = quiet(function() return td:get_fields() end)
    if fields ~= nil then
        pcall(function()
            for _, field in pairs(fields) do
                local name = quiet(function() return field:get_name() end)
                local ft = full_type_name(quiet(function() return field:get_type() end))
                if contains_keyword(name, METHOD_KEYWORDS) then
                    result.fields[#result.fields + 1] = {
                        name = tostring(name),
                        type = ft,
                        static = quiet(function() return field:is_static() end),
                    }
                end
            end
        end)
    end

    local methods = quiet(function() return td:get_methods() end)
    if methods ~= nil then
        pcall(function()
            for _, method in pairs(methods) do
                local row = method_signature(method)
                if contains_keyword(row.name, METHOD_KEYWORDS) then
                    result.methods[#result.methods + 1] = row
                end
            end
        end)
    end

    table.sort(result.fields, function(a, b) return a.name < b.name end)
    table.sort(result.methods, function(a, b) return a.signature < b.signature end)
    return result
end

local function count_container(container)
    if container == nil then return nil end

    local direct = quiet(function() return container.Length end)
    if type(direct) == "number" then return direct end

    direct = quiet(function() return container:get_Count() end)
    if type(direct) == "number" then return direct end

    direct = quiet(function() return container:call("get_Count") end)
    if type(direct) == "number" then return direct end

    return nil
end

local function read_save_state()
    local out = {
        save_manager_type = nil,
        user_save_type = nil,
        basic_type = nil,
        item_param_type = nil,
        money = nil,
        point = nil,
        total_point = nil,
        pouch_type = nil,
        pouch_count = nil,
        box_type = nil,
        box_count = nil,
    }

    local save_manager = sdk.get_managed_singleton("app.SaveDataManager")
    out.save_manager_type = object_type_name(save_manager)
    if save_manager == nil then
        out.error = "app.SaveDataManager singleton unavailable"
        return out
    end

    local user_save = quiet(function() return save_manager:getCurrentUserSaveData() end)
    out.user_save_type = object_type_name(user_save)
    if user_save == nil then
        out.error = "current user save unavailable; load a character and run probe again"
        return out
    end

    local basic = quiet(function() return user_save:get_BasicData() end)
    out.basic_type = object_type_name(basic)
    if basic ~= nil then
        out.money = scalarize(quiet(function() return basic:getMoney() end), 0)
        out.point = scalarize(quiet(function() return basic:getPoint() end), 0)
        out.total_point = scalarize(quiet(function() return basic:getTotalPoint() end), 0)
    end

    local item_param = quiet(function() return user_save:get_Item() end)
    out.item_param_type = object_type_name(item_param)
    if item_param ~= nil then
        local pouch = quiet(function() return item_param:get_PouchItem() end)
        local box = quiet(function() return item_param:get_BoxItem() end)
        out.pouch_type = object_type_name(pouch) or type(pouch)
        out.box_type = object_type_name(box) or type(box)
        out.pouch_count = count_container(pouch)
        out.box_count = count_container(box)
    end

    return out
end

local function localized_message(message_get, guid)
    if message_get == nil or guid == nil then return nil end
    local value = quiet(function() return message_get:call(nil, guid) end)
    if value == nil then return nil end
    local text = tostring(value)
    if text == "" then return nil end
    return text
end

local function inspect_item_catalog()
    local out = {
        available = false,
        total_count = nil,
        candidates = {},
        sample = {},
    }

    local manager = sdk.get_managed_singleton("app.VariousDataManager")
    if manager == nil then
        out.error = "app.VariousDataManager singleton unavailable"
        return out
    end

    local setting = quiet(function() return manager:get_Setting() end)
    local item_setting = setting and quiet(function() return setting:get_Item() end) or nil
    local item_data = item_setting and quiet(function() return item_setting:get_ItemData() end) or nil
    local values = item_data and quiet(function() return item_data:getValues() end) or nil
    local count = item_data and quiet(function() return item_data:getDataNum() end) or nil

    if values == nil or type(count) ~= "number" then
        out.error = "item data table unavailable"
        return out
    end

    out.available = true
    out.total_count = count

    local message_td = sdk.find_type_definition("via.gui.message")
    local message_get = message_td and quiet(function() return message_td:get_method("get(System.Guid)") end) or nil

    local max_count = math.min(count, 10000)
    for i = 0, max_count - 1 do
        local data = quiet(function() return values[i] end)
        if data ~= nil then
            local fixed_id = scalarize(quiet(function() return data:get_ItemId() end), 0)
            local raw_name = quiet(function() return data:get_RawName() end)
            local name = localized_message(message_get, raw_name)
            local row = {
                index = i,
                fixed_id = fixed_id,
                name = name,
            }

            if #out.sample < 20 then
                out.sample[#out.sample + 1] = row
            end
            if contains_keyword(name, ITEM_NAME_KEYWORDS) then
                out.candidates[#out.candidates + 1] = row
            end
        end
    end

    table.sort(out.candidates, function(a, b)
        local ai = tonumber(a.fixed_id) or math.huge
        local bi = tonumber(b.fixed_id) or math.huge
        if ai ~= bi then return ai < bi end
        return tostring(a.name) < tostring(b.name)
    end)
    return out
end

local function save_output(reason)
    local output = {
        schema_version = 1,
        debug_only = true,
        read_only = true,
        purpose = "Discover safe native APIs and stable IDs for physical Archipelago filler rewards",
        reason = reason,
        save_state = read_save_state(),
        item_catalog = inspect_item_catalog(),
        types = {},
        external_reference_to_validate = {
            money_chain = "SaveDataManager -> getCurrentUserSaveData -> get_BasicData -> addMoney(delta, true)",
            item_chain = "SaveDataManager -> getCurrentUserSaveData -> get_Item -> get_PouchItem/get_BoxItem",
        },
        last_error = state.last_error,
    }

    for _, type_name in ipairs(TYPE_NAMES) do
        output.types[#output.types + 1] = collect_type(type_name)
    end

    local ok, result = pcall(function()
        return json.dump_file(OUTPUT_FILE, output, 2)
    end)
    if not ok or result == false then
        err("Could not write " .. OUTPUT_FILE .. ": " .. tostring(result))
        return false
    end

    state.dumped = true
    state.last_reason = reason
    info(string.format(
        "PROBE_WRITTEN reason=%s money=%s pouch_count=%s box_count=%s item_candidates=%d output=reframework/data/%s",
        tostring(reason),
        tostring(output.save_state.money),
        tostring(output.save_state.pouch_count),
        tostring(output.save_state.box_count),
        #(output.item_catalog.candidates or {}),
        OUTPUT_FILE
    ))
    return true
end

re.on_frame(function()
    state.frame = state.frame + 1
    if not state.dumped and state.frame >= AUTO_MIN_FRAMES then
        local save_manager = sdk.get_managed_singleton("app.SaveDataManager")
        local user_save = save_manager and quiet(function() return save_manager:getCurrentUserSaveData() end) or nil
        if user_save ~= nil then
            save_output("AUTO_SAVE_READY")
        end
    end
end)

re.on_draw_ui(function()
    if imgui.tree_node("MHWilds AP - Step 11 Filler Probe [DEBUG]") then
        imgui.text("Read-only: no money/item/save writes")
        imgui.text("Dumped: " .. tostring(state.dumped))
        imgui.text("Last reason: " .. tostring(state.last_reason))
        imgui.text("Output: reframework/data/" .. OUTPUT_FILE)
        if state.last_error ~= nil then
            imgui.text("Last error: " .. tostring(state.last_error))
        end
        if imgui.button("Dump filler API state now") then
            save_output("MANUAL")
        end
        imgui.tree_pop()
    end
end)

info("Loaded; waiting for a loaded character save before automatic read-only dump")
