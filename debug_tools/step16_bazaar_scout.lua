-- Monster Hunter Wilds Archipelago - Step 16 Bazaar Scout
-- DEBUG ONLY / READ ONLY
--
-- Stage 3 research:
--   * capture the real ItemShopData / ItemData instances if the game touches them;
--   * if they were loaded before this script, load the same UserData assets directly;
--   * dump current shop rows + item metadata + collection shape.
--
-- This probe NEVER changes shop rows, StoryPackage flags, prices, item data,
-- inventory or save data.

local PREFIX = "[MHWildsAP Step16 BazaarScout] "
local OUTPUT = "MHWildsAP_step16_bazaar_scout.json"

local captured = {
    item_shop = nil,
    item_data = nil,
}
-- Keep direct asset loads separate from the manager-owned runtime objects.
-- The previous scout returned early once a live object had been captured, so
-- sdk.create_userdata(ItemShopData.user) was never actually tested.
local direct_objects = {
    item_shop = nil,
    item_data = nil,
}
local capture_source = {
    item_shop = nil,
    item_data = nil,
}
local direct_load_attempts = {}
local parent_load_attempts = {}
local gui_probe = {
    installed = false,
    execute_installed = {},
    events = {},
    menu_transitions = {},
    consumer_calls = {},
    shop_row_calls = {},
    item_lookup_calls = {},
    consumer_log_count = 0,
    consumer_log_suppressed = false,
    shop_row_log_count = 0,
    shop_row_log_suppressed = false,
    last_shop_row_sig = nil,
    last_item_lookup = nil,
    bazaar_execute_depth = 0,
    frame = 0,
    bazaar_trace_until = -1,
    live_manager = {},
    nested_schemas = {},
    object_graphs = {},
    shop_gui = {
        installed = {},
        events = {},
        instances = {},
    },
    story_gate_snapshots = {},
    last_signature = nil,
}

local TYPE_CANDIDATES = {
    "app.user_data.ItemShopData",
    "app.user_data.ItemShopData.cData",
    "app.user_data.ItemData",
    "app.user_data.ItemData.cData",
    "app.GUI090001",
    -- MENU_0080/0081 are the Item Shop purchase/sell submenus. Public Wilds
    -- resources tie their shop strings to the GUI0901xx family; probe the real
    -- list controller instead of stopping at the GUI090001 facility parent.
    "app.GUI090100",
    "app.GUI090100PartsStoreList",
    "app.ItemDef.ID",
    "app.ItemDef.ID_Fixed",
    "app.GUI090101",
    "app.GUI090102",
    "app.GUI090200",
    "app.GUI090201",
    "app.GUI090202",
    "app.GUI090300",
    "app.GUI090302",
    "app.GUI090303",
    "app.GUI090400",
    "app.GUI090401",
    "app.GUI090402",
    "app.GUI090403",
    "app.GUI090404",
    "app.GUI090500",
    "app.GUI090501",
    "app.GUI090600",
    "app.GUI090601",
    "app.GUI090700",
    "app.GUI090701",
    "app.GUI090800",
    "app.user_data.FacilityMenuData",
    "app.user_data.FacilityMenuData.cData",
    "app.user_data.FacilityMenuData.cBaseData",
    "app.Menu.ID",
    "app.MenuDef.EXECUTE_TYPE",
    "app.VariousDataManager",
    "app.user_data.FacilitySetting",
    "app.user_data.VariousDataManagerSetting",
    -- Candidate names seen/referenced in Wilds facility reverse-engineering.
    -- Missing types are harmless and are recorded as found=false.
    "app.FacilityActingParam_ProcessingShop",
    "app.cFacilityActingParam_ProcessingShop",
    "app.user_data.FacilityActingParam_ProcessingShop",
    "app.FacilityActingParam",
}

local USERDATA_CANDIDATES = {
    item_shop = {
        { typename = "app.user_data.ItemShopData", path = "GameDesign/Facility/ItemShopData.user" },
        { typename = "via.UserData", path = "GameDesign/Facility/ItemShopData.user" },
        { typename = "app.user_data.ItemShopData", path = "natives/STM/GameDesign/Facility/ItemShopData.user.3" },
        { typename = "via.UserData", path = "natives/STM/GameDesign/Facility/ItemShopData.user.3" },
    },
    item_data = {
        { typename = "app.user_data.ItemData", path = "GameDesign/Common/Item/itemData.user" },
        { typename = "via.UserData", path = "GameDesign/Common/Item/itemData.user" },
        { typename = "app.user_data.ItemData", path = "natives/STM/GameDesign/Common/Item/itemData.user.3" },
        { typename = "via.UserData", path = "natives/STM/GameDesign/Common/Item/itemData.user.3" },
    },
}

local PARENT_USERDATA_CANDIDATES = {
    item_shop = {
        {
            typename = "app.user_data.FacilitySetting",
            path = "GameDesign/Facility/FacilitySetting.user",
            fields = { "_ItemShopData" },
        },
        {
            typename = "via.UserData",
            path = "GameDesign/Facility/FacilitySetting.user",
            fields = { "_ItemShopData" },
        },
    },
    item_data = {
        {
            typename = "app.user_data.VariousDataManagerSetting",
            path = "System/SystemSetting/VariousDataManagerSetting.user",
            fields = { "_ItemSetting", "_ItemData" },
        },
        {
            typename = "via.UserData",
            path = "System/SystemSetting/VariousDataManagerSetting.user",
            fields = { "_ItemSetting", "_ItemData" },
        },
    },
}

local KEYWORDS = {
    "shop", "item", "lineup", "product", "price", "buy", "sell",
    "unlock", "open", "story", "flag", "facility", "data", "list",
    "sort", "type", "icon", "ingredient", "material", "value", "add",
}

local function info(message) log.info(PREFIX .. tostring(message)) end

local function quiet(fn)
    local ok, value = pcall(fn)
    if not ok then return nil end
    return value
end

local function managed(ptr)
    if ptr == nil then return nil end
    return quiet(function() return sdk.to_managed_object(ptr) end)
end

local function object_address(obj)
    if obj == nil then return nil end
    return quiet(function() return tonumber(obj:get_address()) end)
        or tostring(obj)
end

local function arg_number(arg)
    if arg == nil then return nil end
    local value = quiet(function() return sdk.to_int64(arg) end)
    return value ~= nil and tonumber(value) or tonumber(arg)
end

local function record_consumer_call(kind, obj, index, returned_count)
    if gui_probe.bazaar_execute_depth <= 0
        and gui_probe.frame > gui_probe.bazaar_trace_until then
        return
    end

    local runtime_type = nil
    if obj ~= nil then
        runtime_type = quiet(function()
            local td = obj:get_type_definition()
            return td and td:get_full_name() or nil
        end)
    end
    if runtime_type ~= nil and runtime_type ~= "app.user_data.ItemShopData" then
        return
    end

    local event = {
        runtime_type = runtime_type,
        kind = kind,
        address = object_address(obj),
        index = index,
        returned_count = returned_count,
    }
    gui_probe.consumer_calls[#gui_probe.consumer_calls + 1] = event
    while #gui_probe.consumer_calls > 160 do table.remove(gui_probe.consumer_calls, 1) end

    gui_probe.consumer_log_count = gui_probe.consumer_log_count + 1
    if gui_probe.consumer_log_count <= 32 then
        info(string.format(
            "BAZAAR_MENU81_CONSUMER kind=%s address=%s index=%s returned_count=%s",
            tostring(kind), tostring(event.address), tostring(index), tostring(returned_count)
        ))
    elseif not gui_probe.consumer_log_suppressed then
        gui_probe.consumer_log_suppressed = true
        info("BAZAAR_MENU81_CONSUMER_LOG_SUPPRESSED limit=32 retained_events=160")
    end
end

local function record_shop_row_call(row, runtime_item)
    if gui_probe.bazaar_execute_depth <= 0
        and gui_probe.frame > gui_probe.bazaar_trace_until then
        return
    end
    if row == nil then return end

    local index = arg_number(quiet(function() return row:get_field("_Index") end))
    local fixed_item = arg_number(quiet(function() return row:get_field("_ItemId") end))
    local story = arg_number(quiet(function() return row:get_field("_StoryPackage") end))
    local sale = quiet(function() return row:get_field("_IsSaleTarget") end)
    runtime_item = arg_number(runtime_item)

    local sig = table.concat({
        tostring(index), tostring(fixed_item), tostring(runtime_item), tostring(story), tostring(sale)
    }, ":")
    if sig == gui_probe.last_shop_row_sig then return end
    gui_probe.last_shop_row_sig = sig

    local event = {
        index = index,
        fixed_item = fixed_item,
        runtime_item = runtime_item,
        story_package = story,
        is_sale_target = sale,
    }
    gui_probe.shop_row_calls[#gui_probe.shop_row_calls + 1] = event
    while #gui_probe.shop_row_calls > 240 do table.remove(gui_probe.shop_row_calls, 1) end

    gui_probe.shop_row_log_count = gui_probe.shop_row_log_count + 1
    if gui_probe.shop_row_log_count <= 48 then
        info(string.format(
            "BAZAAR_MENU81_SHOP_ROW index=%s fixed_item=%s runtime_item=%s story=%s sale=%s",
            tostring(index), tostring(fixed_item), tostring(runtime_item),
            tostring(story), tostring(sale)
        ))
    elseif not gui_probe.shop_row_log_suppressed then
        gui_probe.shop_row_log_suppressed = true
        info("BAZAAR_MENU81_SHOP_ROW_LOG_SUPPRESSED limit=48 retained_events=240")
    end
end

local function install_shop_row_probe()
    local td = sdk.find_type_definition("app.user_data.ItemShopData.cData")
    local method = td and quiet(function() return td:get_method("get_ItemId()") end) or nil
    if method == nil then
        info("BAZAAR_SHOP_ROW_HOOK_UNAVAILABLE method=ItemShopData.cData.get_ItemId")
        return false
    end

    local pending = nil
    sdk.hook(method, function(args)
        pending = managed(args[2])
        return sdk.PreHookResult.CALL_ORIGINAL
    end, function(retval)
        record_shop_row_call(pending, retval)
        pending = nil
        return retval
    end)
    info("BAZAAR_SHOP_ROW_HOOK_INSTALLED method=ItemShopData.cData.get_ItemId read_only=true")
    return true
end

local function record_item_lookup(fixed_id)
    if gui_probe.bazaar_execute_depth <= 0
        and gui_probe.frame > gui_probe.bazaar_trace_until then
        return
    end
    fixed_id = tonumber(fixed_id)
    if fixed_id == nil or fixed_id == gui_probe.last_item_lookup then return end
    gui_probe.last_item_lookup = fixed_id
    gui_probe.item_lookup_calls[#gui_probe.item_lookup_calls + 1] = fixed_id
    while #gui_probe.item_lookup_calls > 240 do table.remove(gui_probe.item_lookup_calls, 1) end
    info("BAZAAR_MENU81_ITEM_LOOKUP fixed_id=" .. tostring(fixed_id))
end

local function each(collection, callback)
    if collection == nil then return false end
    local used = false
    local ok = pcall(function()
        for _, value in pairs(collection) do
            used = true
            callback(value)
        end
    end)
    if ok and used then return true end

    local count = quiet(function() return collection:get_Count() end)
    if type(count) == "number" then
        for i = 0, count - 1 do
            local value = quiet(function() return collection:get_Item(i) end)
            if value ~= nil then callback(value) end
        end
        return true
    end
    return false
end

local function interesting(value)
    local lower = tostring(value or ""):lower()
    for _, keyword in ipairs(KEYWORDS) do
        if lower:find(keyword, 1, true) then return true end
    end
    return false
end

local function method_signature(method)
    local name = quiet(function() return method:get_name() end) or "?"
    local params = {}
    each(quiet(function() return method:get_param_types() end), function(pt)
        params[#params + 1] = quiet(function() return pt:get_full_name() end) or "?"
    end)
    return name .. "(" .. table.concat(params, ", ") .. ")"
end

local function schema_for_definition(td)
    if td == nil then return { found = false } end
    local out = {
        found = true,
        full_name = quiet(function() return td:get_full_name() end),
        fields = {},
        methods = {},
    }
    each(quiet(function() return td:get_fields() end), function(field)
        local name = quiet(function() return field:get_name() end) or "?"
        local field_type = quiet(function()
            local t = field:get_type()
            return t and t:get_full_name() or nil
        end) or "?"
        local raw_static = quiet(function() return field:get_data(nil) end)
        local static_value = type(raw_static) == "number" and raw_static or tonumber(raw_static)
        out.fields[#out.fields + 1] = {
            name = tostring(name),
            type = tostring(field_type),
            interesting = interesting(tostring(name) .. " " .. tostring(field_type)),
            value = static_value,
        }
    end)
    each(quiet(function() return td:get_methods() end), function(method)
        local sig = method_signature(method)
        out.methods[#out.methods + 1] = {
            signature = sig,
            interesting = interesting(sig),
        }
    end)
    return out
end

local function schema_for(type_name)
    return schema_for_definition(sdk.find_type_definition(type_name))
end

local function object_type_name(obj)
    if obj == nil then return nil end
    return quiet(function()
        local td = obj:get_type_definition()
        return td and td:get_full_name() or nil
    end)
end

local function call0(obj, names)
    if obj == nil then return nil, nil end
    for _, name in ipairs(names) do
        local value = quiet(function() return obj:call(name) end)
        if value ~= nil then return value, name end
    end
    return nil, nil
end

local function call1(obj, names, arg)
    if obj == nil then return nil, nil end
    for _, name in ipairs(names) do
        local value = quiet(function() return obj:call(name, arg) end)
        if value ~= nil then return value, name end
    end
    return nil, nil
end

local function value_from(row, methods, fields)
    local value, route = call0(row, methods)
    if value ~= nil then return value, "method:" .. tostring(route) end
    for _, field_name in ipairs(fields) do
        value = quiet(function() return row:get_field(field_name) end)
        if value ~= nil then return value, "field:" .. tostring(field_name) end
    end
    return nil, nil
end

local function data_num(obj)
    local value = call0(obj, { "getDataNum()", "getDataNum" })
    return tonumber(value)
end

local capture

local function try_live_manager_capture()
    local result = {
        manager = false,
        setting = false,
        facility = false,
        item_setting = false,
        item_shop_type = nil,
        item_shop_rows = nil,
        item_data_type = nil,
        item_data_rows = nil,
    }

    local manager = quiet(function()
        return sdk.get_managed_singleton("app.VariousDataManager")
    end)
    if manager == nil then
        gui_probe.live_manager = result
        info("BAZAAR_LIVE_MANAGER manager=false")
        return false
    end
    result.manager = true

    local setting = call0(manager, { "get_Setting()", "get_Setting" })
        or quiet(function() return manager:get_field("_Setting") end)
    if setting == nil then
        gui_probe.live_manager = result
        info("BAZAAR_LIVE_MANAGER manager=true setting=false")
        return false
    end
    result.setting = true

    local facility = quiet(function() return setting:get_field("_FacilitySetting") end)
    result.facility = facility ~= nil
    local item_shop = facility and (
        call0(facility, { "get_ItemShopData()", "get_ItemShopData" })
        or quiet(function() return facility:get_field("_ItemShopData") end)
    ) or nil

    local item_setting = call0(setting, { "get_Item()", "get_Item" })
        or quiet(function() return setting:get_field("_ItemSetting") end)
    result.item_setting = item_setting ~= nil
    local item_data = item_setting and (
        call0(item_setting, { "get_ItemData()", "get_ItemData" })
        or quiet(function() return item_setting:get_field("_ItemData") end)
    ) or nil

    result.item_shop_type = object_type_name(item_shop)
    result.item_shop_rows = data_num(item_shop)
    result.item_data_type = object_type_name(item_data)
    result.item_data_rows = data_num(item_data)
    gui_probe.live_manager = result

    if captured.item_shop == nil and result.item_shop_rows ~= nil and result.item_shop_rows > 0 then
        capture("item_shop", item_shop, "VariousDataManager.live")
    end
    if captured.item_data == nil and result.item_data_rows ~= nil and result.item_data_rows > 0 then
        capture("item_data", item_data, "VariousDataManager.live")
    end

    info(string.format(
        "BAZAAR_LIVE_MANAGER manager=%s setting=%s facility=%s item_setting=%s shop_type=%s shop_rows=%s item_type=%s item_rows=%s",
        tostring(result.manager), tostring(result.setting), tostring(result.facility),
        tostring(result.item_setting), tostring(result.item_shop_type),
        tostring(result.item_shop_rows), tostring(result.item_data_type),
        tostring(result.item_data_rows)
    ))
    return captured.item_shop ~= nil or captured.item_data ~= nil
end

capture = function(which, obj, source)
    if obj == nil then return false end

    local runtime_type = object_type_name(obj)
    local expected = which == "item_shop"
        and "app.user_data.ItemShopData"
        or "app.user_data.ItemData"
    if runtime_type ~= expected then
        info(string.format(
            "BAZAAR_CAPTURE_IGNORED kind=%s source=%s type=%s expected=%s",
            tostring(which), tostring(source), tostring(runtime_type), tostring(expected)
        ))
        return false
    end

    local count = data_num(obj)
    if count == nil or count <= 0 then return false end

    captured[which] = obj
    capture_source[which] = source
    info(string.format(
        "BAZAAR_RUNTIME_CAPTURE kind=%s source=%s type=%s rows=%s",
        tostring(which), tostring(source), tostring(object_type_name(obj)), tostring(count)
    ))
    return true
end

local function try_direct_userdata(which)
    for _, candidate in ipairs(USERDATA_CANDIDATES[which] or {}) do
        local attempt = {
            kind = which,
            typename = candidate.typename,
            path = candidate.path,
            success = false,
            runtime_type = nil,
            data_num = nil,
        }

        local obj = quiet(function()
            return sdk.create_userdata(candidate.typename, candidate.path)
        end)
        if obj ~= nil then
            attempt.runtime_type = object_type_name(obj)
            attempt.data_num = data_num(obj)
            attempt.success = attempt.data_num ~= nil and attempt.data_num > 0
        end
        direct_load_attempts[#direct_load_attempts + 1] = attempt

        info(string.format(
            "BAZAAR_USERDATA_TRY kind=%s type=%s path=%s success=%s runtime_type=%s rows=%s",
            tostring(which), tostring(candidate.typename), tostring(candidate.path),
            tostring(attempt.success), tostring(attempt.runtime_type), tostring(attempt.data_num)
        ))

        if attempt.success then
            quiet(function() obj:add_ref_permanent() end)
            if direct_objects[which] == nil then direct_objects[which] = obj end
            info(string.format(
                "BAZAAR_DIRECT_USERDATA kind=%s path=%s address=%s rows=%s status=SUCCESS",
                tostring(which), tostring(candidate.path), tostring(object_address(obj)),
                tostring(attempt.data_num)
            ))
            if captured[which] == nil then
                capture(which, obj, "sdk.create_userdata:" .. candidate.path)
            end
            return true
        end
    end

    return false
end


local function follow_fields(obj, fields)
    local current = obj
    local traversed = {}
    for _, field_name in ipairs(fields or {}) do
        if current == nil then return nil, traversed end
        current = quiet(function() return current:get_field(field_name) end)
        traversed[#traversed + 1] = field_name
    end
    return current, traversed
end

local function try_parent_userdata(which)
    if captured[which] ~= nil then return true end

    for _, candidate in ipairs(PARENT_USERDATA_CANDIDATES[which] or {}) do
        local attempt = {
            kind = which,
            typename = candidate.typename,
            path = candidate.path,
            fields = candidate.fields,
            parent_type = nil,
            child_type = nil,
            data_num = nil,
            success = false,
        }

        local parent = quiet(function()
            return sdk.create_userdata(candidate.typename, candidate.path)
        end)
        if parent ~= nil then
            attempt.parent_type = object_type_name(parent)
            local child = follow_fields(parent, candidate.fields)
            attempt.child_type = object_type_name(child)
            attempt.data_num = data_num(child)
            attempt.success = attempt.data_num ~= nil and attempt.data_num > 0

            if attempt.success and capture(
                which,
                child,
                "parent_userdata:" .. candidate.path .. ":" .. table.concat(candidate.fields, ".")
            ) then
                parent_load_attempts[#parent_load_attempts + 1] = attempt
                info(string.format(
                    "BAZAAR_PARENT_CAPTURE kind=%s path=%s fields=%s parent_type=%s child_type=%s rows=%s",
                    tostring(which), tostring(candidate.path), table.concat(candidate.fields, "."),
                    tostring(attempt.parent_type), tostring(attempt.child_type), tostring(attempt.data_num)
                ))
                return true
            end
        end

        parent_load_attempts[#parent_load_attempts + 1] = attempt
        info(string.format(
            "BAZAAR_PARENT_TRY kind=%s type=%s path=%s fields=%s success=%s parent_type=%s child_type=%s rows=%s",
            tostring(which), tostring(candidate.typename), tostring(candidate.path),
            table.concat(candidate.fields, "."), tostring(attempt.success),
            tostring(attempt.parent_type), tostring(attempt.child_type), tostring(attempt.data_num)
        ))
    end

    return false
end

local function collection_snapshot(values)
    if values == nil then return { present = false } end
    local td = quiet(function() return values:get_type_definition() end)
    local count = quiet(function() return values:get_Count() end)
    if count == nil then count = quiet(function() return #values end) end
    return {
        present = true,
        type = td and quiet(function() return td:get_full_name() end) or nil,
        count = tonumber(count),
        schema = schema_for_definition(td),
    }
end

local function shop_row(row, index)
    local item_id, item_route = value_from(
        row, { "get_ItemId()", "get_ItemId" }, { "<ItemId>k__BackingField", "_ItemId" }
    )
    local story, story_route = value_from(
        row, { "get_StoryPackage()", "get_StoryPackage" }, { "<StoryPackage>k__BackingField", "_StoryPackage" }
    )
    local sale, sale_route = value_from(
        row, { "get_IsSaleTarget()", "get_IsSaleTarget" }, { "_IsSaleTarget" }
    )
    local row_index, index_route = value_from(
        row, { "get_Index()", "get_Index" }, { "_Index" }
    )
    return {
        source_index = index,
        index = tonumber(row_index),
        item_id = tonumber(item_id),
        story_package = tonumber(story),
        is_sale_target = sale,
        routes = {
            index = index_route,
            item_id = item_route,
            story_package = story_route,
            is_sale_target = sale_route,
        },
    }
end

local function item_row(row, index)
    local item_id, item_route = value_from(
        row, { "get_ItemId()", "get_ItemId" }, { "<ItemId>k__BackingField", "_ItemId" }
    )
    local item_type, type_route = value_from(
        row, { "get_Type()", "get_Type" }, { "<Type>k__BackingField", "_Type" }
    )
    local add_icon, icon_route = value_from(
        row, { "get_AddIconType()", "get_AddIconType" }, { "<AddIconType>k__BackingField", "_AddIconType" }
    )
    local sort_id, sort_route = value_from(
        row, { "get_SortId()", "get_SortId" }, { "<SortId>k__BackingField", "_SortId" }
    )
    local buy_price, buy_route = value_from(
        row, { "get_BuyPrice()", "get_BuyPrice" }, { "_BuyPrice" }
    )
    local rare, rare_route = value_from(
        row, { "get_Rare()", "get_Rare" }, { "<Rare>k__BackingField", "_Rare" }
    )
    return {
        source_index = index,
        item_id = tonumber(item_id),
        type = tonumber(item_type),
        add_icon_type = tonumber(add_icon),
        sort_id = tonumber(sort_id),
        buy_price = tonumber(buy_price),
        rare = tonumber(rare),
        routes = {
            item_id = item_route,
            type = type_route,
            add_icon_type = icon_route,
            sort_id = sort_route,
            buy_price = buy_route,
            rare = rare_route,
        },
    }
end

local function excel_snapshot(obj, kind)
    if obj == nil then return { captured = false } end

    local count, data_num_route = call0(obj, { "getDataNum()", "getDataNum" })
    local values, values_route = call0(obj, { "get_Values()", "get_Values", "getValues()", "getValues" })
    count = tonumber(count) or 0
    local max_rows = kind == "shop" and 800 or 2048
    local rows = {}

    for i = 0, math.min(count, max_rows) - 1 do
        local row, route = call1(obj, { "getDataByIndex(System.Int32)", "getDataByIndex" }, i)
        if row ~= nil then
            local snapshot = kind == "shop" and shop_row(row, i) or item_row(row, i)
            snapshot.data_route = route
            rows[#rows + 1] = snapshot
        end
    end

    return {
        captured = true,
        capture_source = capture_source[kind == "shop" and "item_shop" or "item_data"],
        runtime_type = object_type_name(obj),
        data_num = count,
        data_num_route = data_num_route,
        values_route = values_route,
        values = collection_snapshot(values),
        rows_truncated = count > max_rows,
        rows = rows,
    }
end

local function live_story_gate_snapshot(reason)
    try_live_manager_capture()
    local shop = captured.item_shop
    if object_type_name(shop) ~= "app.user_data.ItemShopData" then
        return { reason = reason, captured = false }
    end

    local count = data_num(shop) or 0
    local out = {
        reason = reason,
        captured = true,
        rows = count,
        invalid_story = 0,
        gated_story = 0,
        story_counts = {},
        entries = {},
    }
    for i = 0, count - 1 do
        local row = call1(shop, { "getDataByIndex(System.Int32)", "getDataByIndex" }, i)
        if row ~= nil then
            local fixed = tonumber(quiet(function() return row:get_field("_ItemId") end))
            local runtime = tonumber(call0(row, { "get_ItemId()", "get_ItemId" }))
            local story = tonumber(quiet(function() return row:get_field("_StoryPackage") end))
            local sale = quiet(function() return row:get_field("_IsSaleTarget") end)
            if story == nil or story == -1 then
                out.invalid_story = out.invalid_story + 1
            else
                out.gated_story = out.gated_story + 1
                local key = tostring(story)
                out.story_counts[key] = (out.story_counts[key] or 0) + 1
            end
            out.entries[#out.entries + 1] = {
                source_index = i,
                fixed_item = fixed,
                runtime_item = runtime,
                story_package = story,
                is_sale_target = sale,
            }
        end
    end
    gui_probe.story_gate_snapshots[#gui_probe.story_gate_snapshots + 1] = out
    while #gui_probe.story_gate_snapshots > 16 do
        table.remove(gui_probe.story_gate_snapshots, 1)
    end
    info(string.format(
        "BAZAAR_STORY_GATE_SNAPSHOT reason=%s rows=%d invalid=%d gated=%d",
        tostring(reason), out.rows, out.invalid_story, out.gated_story
    ))
    return out
end

local function install_capture(type_name, key)
    local td = sdk.find_type_definition(type_name)
    if td == nil then
        info("BAZAAR_CAPTURE_TYPE_MISSING type=" .. tostring(type_name))
        return false
    end

    local installed = false

    -- getDataNum is safe to observe as long as this hook does NOT call capture()
    -- (capture itself calls getDataNum). Record only while Bazaar Menu.ID 81 is
    -- executing so we can identify the instance/count consumed by the visible UI.
    local data_num = quiet(function() return td:get_method("getDataNum()") end)
    if data_num ~= nil and key == "item_shop" then
        local pending_num_obj = nil
        sdk.hook(data_num, function(args)
            pending_num_obj = managed(args[2])
            return sdk.PreHookResult.CALL_ORIGINAL
        end, function(retval)
            local count = arg_number(retval)
            record_consumer_call("getDataNum", pending_num_obj, nil, count)
            pending_num_obj = nil
            return retval
        end)
        installed = true
        info("BAZAAR_MENU81_CONSUMER_HOOK kind=item_shop method=getDataNum() read_only=true")
    end

    if key == "item_data" then
        local fixed_lookup = quiet(function() return td:get_method("getDataByFixedId(System.Int32)") end)
        if fixed_lookup ~= nil then
            local pending_fixed = nil
            sdk.hook(fixed_lookup, function(args)
                pending_fixed = arg_number(args[3])
                return sdk.PreHookResult.CALL_ORIGINAL
            end, function(retval)
                record_item_lookup(pending_fixed)
                pending_fixed = nil
                return retval
            end)
            installed = true
            info("BAZAAR_MENU81_ITEM_LOOKUP_HOOK method=ItemData.getDataByFixedId read_only=true")
        end
    end

    if key == "item_shop" then
        for _, method_name in ipairs({
            "get_Values()",
            "getValues()",
            "getDataByFixedId(System.Int32)",
        }) do
            local method = quiet(function() return td:get_method(method_name) end)
            if method ~= nil then
                sdk.hook(method, function(args)
                    local obj = managed(args[2])
                    local index = method_name:find("FixedId", 1, true)
                        and arg_number(args[3]) or nil
                    record_consumer_call(method_name, obj, index, nil)
                    return sdk.PreHookResult.CALL_ORIGINAL
                end, nil)
                installed = true
                info("BAZAAR_MENU81_CONSUMER_HOOK kind=item_shop method="
                    .. tostring(method_name) .. " read_only=true")
            end
        end
    end

    local on_load = quiet(function() return td:get_method("onLoad()") end)
    if on_load ~= nil then
        local loading_obj = nil
        sdk.hook(on_load, function(args)
            loading_obj = managed(args[2])
            return sdk.PreHookResult.CALL_ORIGINAL
        end, function(retval)
            local obj = loading_obj
            loading_obj = nil
            if captured[key] == nil then capture(key, obj, "hook:onLoad/post") end
            return retval
        end)
        installed = true
        info(string.format(
            "BAZAAR_CAPTURE_HOOK kind=%s method=%s.onLoad() phase=post read_only=true",
            tostring(key), tostring(type_name)
        ))
    end

    local by_index = quiet(function() return td:get_method("getDataByIndex(System.Int32)") end)
    if by_index ~= nil then
        sdk.hook(by_index, function(args)
            local obj = managed(args[2])
            if key == "item_shop" then
                record_consumer_call("getDataByIndex", obj, arg_number(args[3]), nil)
            end
            if captured[key] == nil then capture(key, obj, "hook:getDataByIndex") end
            return sdk.PreHookResult.CALL_ORIGINAL
        end, nil)
        installed = true
        info(string.format(
            "BAZAAR_CAPTURE_HOOK kind=%s method=%s.getDataByIndex(System.Int32) read_only=true",
            tostring(key), tostring(type_name)
        ))
    end

    return installed
end

local function scalar_gui_value(value)
    if value == nil then return nil end
    local kind = type(value)
    if kind == "number" or kind == "boolean" or kind == "string" then return value end
    local as_number = tonumber(value)
    if as_number ~= nil then return as_number end
    return nil
end

local function gui_root_snapshot(root)
    local out = {
        root_type = object_type_name(root),
        current_menu = root and quiet(function() return root:get_field("_CurrentMenu") end) or nil,
        decide_category = root and quiet(function() return root:get_field("_DecideCategory") end) or nil,
        fields = {},
    }
    if root == nil then return out end

    local td = quiet(function() return root:get_type_definition() end)
    each(td and quiet(function() return td:get_fields() end) or nil, function(field_def)
        local name = quiet(function() return field_def:get_name() end) or "?"
        local type_name = quiet(function()
            local ft = field_def:get_type()
            return ft and ft:get_full_name() or nil
        end) or "?"
        local value = quiet(function() return root:get_field(name) end)
        local runtime_type = object_type_name(value)
        local scalar = scalar_gui_value(value)

        -- Keep all managed child types so a field with an opaque name can still
        -- reveal the Bazaar controller. Scalars are kept when their names/types
        -- look shop/facility related.
        if runtime_type ~= nil or interesting(name .. " " .. type_name) then
            out.fields[#out.fields + 1] = {
                name = tostring(name),
                declared_type = tostring(type_name),
                runtime_type = runtime_type,
                scalar = scalar,
            }
            if runtime_type ~= nil and gui_probe.nested_schemas[runtime_type] == nil then
                local child_td = quiet(function() return value:get_type_definition() end)
                gui_probe.nested_schemas[runtime_type] = schema_for_definition(child_td)
            end
        end
    end)
    return out
end

local function managed_object_graph(root, label, max_depth, max_nodes)
    local out = {
        label = label,
        root_type = object_type_name(root),
        nodes = {},
        truncated = false,
    }
    if root == nil then return out end

    max_depth = max_depth or 2
    max_nodes = max_nodes or 48
    local queue = { { obj = root, path = label or "root", depth = 0 } }
    local seen = {}

    while #queue > 0 and #out.nodes < max_nodes do
        local current = table.remove(queue, 1)
        local obj = current.obj
        local address = object_address(obj)
        local runtime_type = object_type_name(obj)
        local key = tostring(address) .. ":" .. tostring(runtime_type)
        if not seen[key] then
            seen[key] = true
            local node = {
                path = current.path,
                depth = current.depth,
                address = address,
                runtime_type = runtime_type,
                fields = {},
            }
            out.nodes[#out.nodes + 1] = node

            local td = quiet(function() return obj:get_type_definition() end)
            each(td and quiet(function() return td:get_fields() end) or nil, function(field_def)
                local name = quiet(function() return field_def:get_name() end) or "?"
                local declared_type = quiet(function()
                    local ft = field_def:get_type()
                    return ft and ft:get_full_name() or nil
                end) or "?"
                local value = quiet(function() return obj:get_field(name) end)
                local child_type = object_type_name(value)
                local scalar = scalar_gui_value(value)

                if child_type ~= nil or interesting(tostring(name) .. " " .. tostring(declared_type)) then
                    node.fields[#node.fields + 1] = {
                        name = tostring(name),
                        declared_type = tostring(declared_type),
                        runtime_type = child_type,
                        scalar = scalar,
                    }
                end

                if child_type ~= nil and current.depth < max_depth then
                    local child_address = object_address(value)
                    local child_key = tostring(child_address) .. ":" .. tostring(child_type)
                    if not seen[child_key] and (#queue + #out.nodes) < max_nodes then
                        queue[#queue + 1] = {
                            obj = value,
                            path = tostring(current.path) .. "." .. tostring(name),
                            depth = current.depth + 1,
                        }
                    end
                end
            end)
        end
    end

    if #queue > 0 then out.truncated = true end
    return out
end

local function shop_gui_event(type_name, method_name, phase, obj)
    if obj == nil then return end
    if #gui_probe.shop_gui.events >= 32 then return end
    local address = object_address(obj)
    local key = tostring(type_name) .. ":" .. tostring(address)
    if gui_probe.shop_gui.instances[key] == nil then
        gui_probe.shop_gui.instances[key] = managed_object_graph(
            obj, "shop_gui." .. tostring(type_name), 3, 96
        )
        info(string.format(
            "BAZAAR_SHOP_GUI_INSTANCE type=%s address=%s method=%s phase=%s",
            tostring(type_name), tostring(address), tostring(method_name), tostring(phase)
        ))
    end
    gui_probe.shop_gui.events[#gui_probe.shop_gui.events + 1] = {
        type = type_name,
        address = address,
        method = method_name,
        phase = phase,
    }
    while #gui_probe.shop_gui.events > 160 do
        table.remove(gui_probe.shop_gui.events, 1)
    end
end

local function install_shop_gui_type_probe(type_name)
    local td = sdk.find_type_definition(type_name)
    if td == nil then
        gui_probe.shop_gui.installed[type_name] = { found = false }
        return false
    end

    local installed_methods = {}
    local preferred = {
        "guiUpdate()",
        "onOpen()",
        "open()",
        "setup()",
        "setupData()",
        "initialize()",
        "init()",
        "awake()",
        "start()",
    }
    for _, method_name in ipairs(preferred) do
        local method = quiet(function() return td:get_method(method_name) end)
        if method ~= nil then
            local pending = nil
            sdk.hook(method, function(args)
                pending = managed(args[2])
                shop_gui_event(type_name, method_name, "PRE", pending)
                return sdk.PreHookResult.CALL_ORIGINAL
            end, function(retval)
                shop_gui_event(type_name, method_name, "POST", pending)
                pending = nil
                return retval
            end)
            installed_methods[#installed_methods + 1] = method_name
        end
    end

    gui_probe.shop_gui.installed[type_name] = {
        found = true,
        methods = installed_methods,
    }
    info("BAZAAR_SHOP_GUI_PROBE type=" .. tostring(type_name)
        .. " methods=" .. table.concat(installed_methods, ",")
        .. " read_only=true")
    return #installed_methods > 0
end

local scan

local function push_gui_event(root, reason)
    local snapshot = gui_root_snapshot(root)
    local signature = tostring(snapshot.current_menu) .. ":" .. tostring(snapshot.decide_category)
    if signature == gui_probe.last_signature and reason == "update" then return end
    gui_probe.last_signature = signature

    local event = {
        reason = reason,
        current_menu = tonumber(snapshot.current_menu),
        decide_category = tonumber(snapshot.decide_category),
        snapshot = snapshot,
    }
    gui_probe.events[#gui_probe.events + 1] = event
    while #gui_probe.events > 30 do table.remove(gui_probe.events, 1) end

    info(string.format(
        "BAZAAR_GUI_ROOT reason=%s current_menu=%s decide_category=%s child_types=%s",
        tostring(reason), tostring(snapshot.current_menu), tostring(snapshot.decide_category),
        tostring(#snapshot.fields)
    ))

    -- Live 0.0.57 trace corrected the earlier assumption: menu 11 is the Smithy
    -- path, while the tested Bazaar opens through FacilityMenu.TYPE 3 and reaches
    -- decide_category 0. Emit child types on the actual Bazaar root boundary.
    if tonumber(snapshot.current_menu) == 3 then
        for _, row in ipairs(snapshot.fields) do
            if row.runtime_type ~= nil then
                local key = "child:" .. tostring(row.name) .. ":" .. tostring(row.runtime_type)
                if gui_probe.nested_schemas[key] == nil then
                    gui_probe.nested_schemas[key] = {
                        field = row.name,
                        declared_type = row.declared_type,
                        runtime_type = row.runtime_type,
                    }
                    info(string.format(
                        "BAZAAR_GUI_CHILD field=%s declared=%s runtime=%s",
                        tostring(row.name), tostring(row.declared_type), tostring(row.runtime_type)
                    ))
                end
            end
        end
    end
end

local function facility_menu_data_snapshot(data)
    if data == nil then return { present = false } end
    local menu_id = quiet(function() return data:call("get_MenuId()") end)
        or quiet(function() return data:get_field("_MenuId") end)
        or quiet(function() return data:get_field("<MenuId>k__BackingField") end)
    local execute_type = quiet(function() return data:call("get_ExecuteType()") end)
        or quiet(function() return data:get_field("_ExecuteType") end)
        or quiet(function() return data:get_field("<ExecuteType>k__BackingField") end)
    return {
        present = true,
        runtime_type = object_type_name(data),
        menu_id = tonumber(menu_id),
        execute_type = tonumber(execute_type),
    }
end

local function push_menu_transition(root, data, method_name, phase)
    local root_snapshot = gui_root_snapshot(root)
    local menu = facility_menu_data_snapshot(data)
    local event = {
        method = method_name,
        phase = phase,
        current_menu = tonumber(root_snapshot.current_menu),
        decide_category = tonumber(root_snapshot.decide_category),
        menu = menu,
    }
    gui_probe.menu_transitions[#gui_probe.menu_transitions + 1] = event
    while #gui_probe.menu_transitions > 40 do table.remove(gui_probe.menu_transitions, 1) end

    -- ItemShopMenuSetting defines MENU_0080 and MENU_0081 as the two child
    -- submenus. Their runtime enum values are 81 and 82. Trace both: 81 is the
    -- purchase route observed in the live test; 82 follows as the sibling route.
    local menu_id = tonumber(menu.menu_id)
    if menu_id == 81 or menu_id == 82 then
        local graph_key = "menu" .. tostring(menu_id) .. "_" .. tostring(method_name) .. "_" .. tostring(phase)
        gui_probe.object_graphs[graph_key .. "_root"] = managed_object_graph(
            root, graph_key .. ".root", 2, 48
        )
        gui_probe.object_graphs[graph_key .. "_data"] = managed_object_graph(
            data, graph_key .. ".data", 2, 48
        )
        -- executeMenu only schedules the real shop GUI. Keep tracing for several
        -- seconds after it returns so asynchronously-built/cache-backed shop
        -- consumers are not missed.
        gui_probe.bazaar_trace_until = math.max(
            gui_probe.bazaar_trace_until,
            gui_probe.frame + 600
        )
        if phase == "PRE" then
            gui_probe.bazaar_execute_depth = gui_probe.bazaar_execute_depth + 1
            live_story_gate_snapshot(
                "menu" .. tostring(menu_id) .. ":" .. tostring(method_name) .. ":PRE"
            )
        elseif phase == "POST" then
            gui_probe.bazaar_execute_depth = math.max(0, gui_probe.bazaar_execute_depth - 1)
            -- Save automatically. The old scout depended on a manual button,
            -- which made the most useful direct-asset diagnostics easy to miss.
            if scan ~= nil then
                local ok_auto, auto_error = pcall(scan)
                info("BAZAAR_AUTO_SCAN menu_id=" .. tostring(menu_id)
                    .. " success=" .. tostring(ok_auto)
                    .. " error=" .. tostring(ok_auto and "" or auto_error))
            end
        end
    end
    info(string.format(
        "BAZAAR_MENU_EXEC phase=%s method=%s current_menu=%s decide_category=%s menu_id=%s execute_type=%s data_type=%s",
        tostring(phase), tostring(method_name), tostring(root_snapshot.current_menu),
        tostring(root_snapshot.decide_category), tostring(menu.menu_id),
        tostring(menu.execute_type), tostring(menu.runtime_type)
    ))
end

local function install_menu_transition_probe(method_name)
    local td = sdk.find_type_definition("app.GUI090001")
    local method = td and quiet(function() return td:get_method(method_name) end) or nil
    if method == nil then
        info("BAZAAR_MENU_EXEC_HOOK_UNAVAILABLE method=" .. tostring(method_name))
        return false
    end

    local pending_root = nil
    local pending_data = nil
    sdk.hook(method, function(args)
        pending_root = managed(args[2])
        pending_data = managed(args[3])
        push_menu_transition(pending_root, pending_data, method_name, "PRE")
        return sdk.PreHookResult.CALL_ORIGINAL
    end, function(retval)
        push_menu_transition(pending_root, pending_data, method_name, "POST")
        pending_root = nil
        pending_data = nil
        return retval
    end)

    gui_probe.execute_installed[method_name] = true
    info("BAZAAR_MENU_EXEC_HOOK_INSTALLED method=" .. tostring(method_name) .. " read_only=true")
    return true
end

local function install_gui_probe()
    -- IMPORTANT: never hook GUI090001.guiUpdate() here. The previous scout did
    -- reflective root scans every frame and could tank Wilds to ~1 FPS.
    -- Menu transitions are rare and already give us the submenu boundary we need.
    local td = sdk.find_type_definition("app.GUI090001")
    if td == nil then
        info("BAZAAR_GUI_PROBE_UNAVAILABLE type=app.GUI090001")
        return false
    end

    gui_probe.installed = true
    info("BAZAAR_GUI_PROBE_INSTALLED mode=menu_transitions_only per_frame=false")

    install_menu_transition_probe("preExecuteMenu(app.user_data.FacilityMenuData.cBaseData)")
    install_menu_transition_probe("executeMenu(app.user_data.FacilityMenuData.cBaseData)")
    return true
end

local function scan_impl()
    -- Prefer the exact live objects already owned by Wilds. This works even
    -- when the Archipelago server is unavailable and the production Bazaar
    -- module therefore never receives its slot_data/config callback.
    try_live_manager_capture()

    try_direct_userdata("item_shop")
    try_direct_userdata("item_data")
    try_parent_userdata("item_shop")
    try_parent_userdata("item_data")

    local out = {
        debug_only = true,
        read_only = true,
        purpose = "Capture runtime ItemShopData/ItemData for a safe optional Archipelago Bazaar feature",
        known_resources = {
            item_shop = "natives/STM/GameDesign/Facility/ItemShopData.user.3",
            item_data = "natives/STM/GameDesign/Common/Item/ItemData.user.3",
        },
        direct_load_attempts = direct_load_attempts,
        parent_load_attempts = parent_load_attempts,
        runtime = {
            item_shop = excel_snapshot(captured.item_shop, "shop"),
            item_data = excel_snapshot(captured.item_data, "item"),
        },
        direct_runtime = {
            item_shop = excel_snapshot(direct_objects.item_shop, "shop"),
            item_data = excel_snapshot(direct_objects.item_data, "item"),
        },
        gui_probe = {
            installed = gui_probe.installed,
            execute_installed = gui_probe.execute_installed,
            events = gui_probe.events,
            menu_transitions = gui_probe.menu_transitions,
            consumer_calls = gui_probe.consumer_calls,
            shop_row_calls = gui_probe.shop_row_calls,
            item_lookup_calls = gui_probe.item_lookup_calls,
            bazaar_menu_id = 81,
            live_manager = gui_probe.live_manager,
            trace_frame = gui_probe.frame,
            trace_until = gui_probe.bazaar_trace_until,
            nested_schemas = gui_probe.nested_schemas,
            object_graphs = gui_probe.object_graphs,
            shop_gui = gui_probe.shop_gui,
            story_gate_snapshots = gui_probe.story_gate_snapshots,
            submenu_contract = {
                parent = "MENU_0079",
                purchase_runtime_id = 81,
                purchase_name = "MENU_0080",
                sibling_runtime_id = 82,
                sibling_name = "MENU_0081",
            },
        },
        schemas = {},
    }

    for _, type_name in ipairs(TYPE_CANDIDATES) do
        out.schemas[type_name] = schema_for(type_name)
    end

    local ok, result = pcall(function() return json.dump_file(OUTPUT, out, 4) end)
    if ok and result ~= false then
        info(string.format(
            "BAZAAR_SCAN_SAVED file=%s shop_captured=%s item_data_captured=%s shop_rows=%s item_rows=%s",
            OUTPUT,
            tostring(out.runtime.item_shop.captured),
            tostring(out.runtime.item_data.captured),
            tostring(out.runtime.item_shop.data_num),
            tostring(out.runtime.item_data.data_num)
        ))
    else
        info("BAZAAR_SCAN_SAVE_FAILED error=" .. tostring(result))
    end
end

scan = function()
    local ok, result = pcall(scan_impl)
    if not ok then
        info("BAZAAR_SCAN_FAILED error=" .. tostring(result))
        return false
    end
    return true
end

install_capture("app.user_data.ItemShopData", "item_shop")
install_capture("app.user_data.ItemData", "item_data")
install_shop_row_probe()
install_gui_probe()

-- Do NOT hook the GUI090xxx family broadly. Live testing showed GUI090202.onOpen()
-- can fire tens of thousands of times and guiUpdate() runs continuously.
-- Keep the schema/type list for offline inspection, but runtime hooks are disabled.
info("BAZAAR_SHOP_GUI_PROBE disabled=true reason=performance_safety")

-- Probe the real loose-asset paths once at startup. On MHWILDS/TDB 81 this also
-- tells us whether the installed REFramework has a working sdk.create_userdata.
pcall(function()
    try_direct_userdata("item_shop")
    try_direct_userdata("item_data")
end)

re.on_draw_ui(function()
    if imgui.tree_node("MHWilds AP - Step 16 Bazaar Scout [DEBUG]") then
        imgui.text("READ ONLY - no shop/save/resource writes.")
        imgui.text("ItemShopData captured: " .. tostring(captured.item_shop ~= nil))
        imgui.text("ItemData captured: " .. tostring(captured.item_data ~= nil))
        imgui.text("Bazaar GUI consumer probe: " .. tostring(gui_probe.installed)
            .. " events=" .. tostring(#gui_probe.events)
            .. " transitions=" .. tostring(#gui_probe.menu_transitions)
            .. " consumers=" .. tostring(#gui_probe.consumer_calls)
            .. " shop_rows=" .. tostring(#gui_probe.shop_row_calls)
            .. " item_lookups=" .. tostring(#gui_probe.item_lookup_calls))
        imgui.text("Bazaar target: ITEM_SHOP -> MENU_0079 -> MENU_0080/0081 (runtime 81/82).")
        imgui.text("Performance-safe scout: menu transitions + live story-gate rows only.")
        if imgui.button("Scan Bazaar runtime data") then scan() end
        imgui.tree_pop()
    end
end)

info("Loaded read-only Bazaar runtime scout (hook + direct + parent UserData fallback)")
