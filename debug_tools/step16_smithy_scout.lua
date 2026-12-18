-- MHWilds Archipelago - Step 16 Smithy schema scout
-- DEBUG ONLY / READ ONLY. Never packaged in a release.
-- Purpose: identify the exact forge/craft/equip-after-craft controller boundary
-- without broadly hooking GUI methods.

local OUTPUT_FILE = "MHWildsAP_step16_smithy_scout.json"
local PREFIX = "[MHWildsAP Step16 SmithyScout] "

local TYPE_NAMES = {
    -- Equipment menus already known from Step 9.
    "app.GUI080006",
    "app.GUI080100", "app.GUI080101", "app.GUI080102", "app.GUI080103",
    "app.GUI080104", "app.GUI080105", "app.GUI080106", "app.GUI080107",
    "app.GUI080108", "app.GUI080109", "app.GUI080110", "app.GUI080111",
    "app.GUI080112",

    -- Wilds Smithy/camp family. External REFramework runtime evidence shows
    -- GUI090001 owns the Smithy root menu (_CurrentMenu/_DecideCategory).
    "app.GUI090001", "app.GUI090002", "app.GUI090003", "app.GUI090004",
    "app.cGUIEquipRecipeWindow", "app.cGUIEquipUpgradeWindow",
    "app.GUI080100ArmorList", "app.GUI080101EquipList",
    "app.GUI080102EquipBoxController", "app.GUI080105AmuletList",
    "app.GUI080109EquipList",
    "via.gui.SelectItem", "via.gui.Control", "ace.cGUIInputCtrl",
    "app.GUI090005", "app.GUI090006", "app.GUI090007", "app.GUI090008",
    "app.GUI090009", "app.GUI090010", "app.GUI090011", "app.GUI090012",
    "app.GUI090013", "app.GUI090014", "app.GUI090015", "app.GUI090016",
    "app.GUI090017", "app.GUI090018", "app.GUI090019", "app.GUI090020",
}

local KEYWORDS = {
    "create", "craft", "forge", "make", "product", "produce",
    "weapon", "armor", "equip", "decide", "confirm", "callback",
    "buy", "cost", "update", "select",
    "enable", "disable", "valid", "invalid", "available", "unavailable",
    "lock", "unlock", "state", "can", "gray", "grey", "color", "alpha",
}

local state = {
    schemas = {},
    last_error = nil,
    smithy_root_hooked = false,
    current_menu = nil,
    decide_category = nil,
    runtime_hooks = {},
    runtime_events = {},
    dirty = false,
    frame = 0,
}

local function info(msg) log.info(PREFIX .. tostring(msg)) end
local function quiet(fn)
    local ok, value = pcall(fn)
    if not ok then return nil end
    return value
end

local function for_each_reflection(collection, callback)
    if collection == nil then return false end

    local pair_count = 0
    local ok = pcall(function()
        for _, value in pairs(collection) do
            pair_count = pair_count + 1 callback(value) end
    end)
    if ok and pair_count > 0 then return true end

    local length = quiet(function() return #collection end)
    if type(length) == "number" and length > 0 then
        for i = 1, length do
            local value = quiet(function() return collection[i] end)
            if value ~= nil then callback(value) end
        end
        return true
    end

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
    for_each_reflection(param_types, function(pt)
        params[#params + 1] = quiet(function() return pt:get_full_name() end) or "?"
    end)
    return name .. "(" .. table.concat(params, ", ") .. ")"
end

local function scalarize(value, depth)
    if value == nil or depth > 3 then return nil end
    if type(value) == "number" or type(value) == "boolean" or type(value) == "string" then return value end
    for _, field_name in ipairs({"_Value", "Value", "value__"}) do
        local nested = quiet(function() return value:get_field(field_name) end)
        if nested ~= nil then
            local result = scalarize(nested, depth + 1)
            if result ~= nil then return result end
        end
    end
    return nil
end

local function field_scalar(obj, name)
    if obj == nil then return nil end
    return scalarize(quiet(function() return obj:get_field(name) end), 0)
end

local function managed(arg)
    if arg == nil then return nil end
    return quiet(function() return sdk.to_managed_object(arg) end)
end


local function summarize_select_item(arg)
    local item = managed(arg)
    if item == nil then return nil end
    local out = {
        enabled = quiet(function() return item:call("get_Enabled") end),
        list_index = quiet(function() return item:call("get_ListIndex") end),
    }
    local visible = quiet(function() return item:call("get_ActualVisible") end)
    if visible ~= nil then out.actual_visible = visible end
    return out
end

local function get_array_element(array, index)
    if array == nil then return nil end
    local value = quiet(function() return array:get_element(index) end)
    if value ~= nil then return value end
    value = quiet(function() return array[index] end)
    if value ~= nil then return value end
    return quiet(function() return array:get_Item(index) end)
end

local function summarize_data(data)
    if data == nil then return nil end
    local out = {}
    for _, name in ipairs({
        "_Rare", "_Type", "_Index", "_ModelId", "_SortId", "_Series",
        "_DataId", "_Lv", "_Level", "_RecipeNo", "_Id", "_ID",
    }) do
        local value = field_scalar(data, name)
        if value ~= nil then out[name] = value end
    end
    return next(out) ~= nil and out or { present = true }
end

local function summarize_equip_set(equip_set)
    if equip_set == nil then return nil end
    local out = {
        equip_index = field_scalar(equip_set, "<EquipIndex>k__BackingField")
            or field_scalar(equip_set, "_EquipIndex"),
    }
    for _, row in ipairs({
        {"weapon", "<WeaponData>k__BackingField"},
        {"armor", "<ArmorData>k__BackingField"},
        {"amulet", "<AmuletData>k__BackingField"},
    }) do
        local data = quiet(function() return equip_set:get_field(row[2]) end)
        if data ~= nil then out[row[1]] = summarize_data(data) end
    end
    return out
end

local function summarize_gui(gui)
    if gui == nil then return {} end
    local out = {}
    for _, field_name in ipairs({
        "_CurrentWeaponData", "_CurrentRecipe", "_CurrentWeaponRecipe",
        "_CurrentArmorRecipe", "_CurrentAmuletRecipe", "CurrentRecipe",
        "_CurrentEquipIndex", "_CurrentMode", "CurrentMode",
    }) do
        local value = quiet(function() return gui:get_field(field_name) end)
        if value ~= nil then
            local scalar = scalarize(value, 0)
            out[field_name] = scalar ~= nil and scalar or summarize_data(value)
        end
    end

    for _, field_name in ipairs({"_CurrentEquipSet", "_CurrentUpgradeEquipSet", "_ForceFocusTargetEquipSet"}) do
        local value = quiet(function() return gui:get_field(field_name) end)
        if value ~= nil then
            local first = summarize_equip_set(value)
            if first ~= nil and (first.equip_index ~= nil or first.weapon ~= nil or first.armor ~= nil or first.amulet ~= nil) then
                out[field_name] = first
            else
                local rows = {}
                for i = 0, 7 do
                    local entry = get_array_element(value, i)
                    local summary = summarize_equip_set(entry)
                    if summary ~= nil and (summary.equip_index ~= nil or summary.weapon ~= nil or summary.armor ~= nil or summary.amulet ~= nil) then
                        rows[tostring(i)] = summary
                    end
                end
                if next(rows) ~= nil then out[field_name] = rows end
            end
        end
    end
    return out
end

local function compact_snapshot(snapshot)
    if type(snapshot) ~= "table" then return "-" end
    local parts = {}
    for key, value in pairs(snapshot) do
        if type(value) == "table" then
            local inner = {}
            for k2, v2 in pairs(value) do
                if type(v2) ~= "table" then inner[#inner + 1] = tostring(k2) .. "=" .. tostring(v2) end
            end
            table.sort(inner)
            parts[#parts + 1] = tostring(key) .. "{" .. table.concat(inner, ",") .. "}"
        else
            parts[#parts + 1] = tostring(key) .. "=" .. tostring(value)
        end
    end
    table.sort(parts)
    return table.concat(parts, " ")
end

local RUNTIME_TARGETS = {
    { type_name = "app.GUI080100", methods = {
        "setArmorRecipe(app.EquipDef.ArmorRecipeInfo, app.CharacterDef.GENDER, app.EquipDef.EquipSet)",
        "setupArmorStateFlag()", "resetCurrentEquipSet()", "setArmorSeries(app.ArmorDef.SERIES)",
        "buyEquip(app.CharacterDef.GENDER)", "onEquipmentAction()", "openArmorUpgradeWindow()"
    } },
    { type_name = "app.GUI080100ArmorList", methods = {
        "callBuyItemWindow()", "callbackDecide(via.gui.Control, via.gui.SelectItem, System.UInt32)",
        "callbackArmorPartsSelect(System.Int32)", "setRecipe(System.Int32, app.EquipDef.ArmorRecipeInfo, app.cGUIArmorSeriesListParts.ListDispInfo)"
    } },
    { type_name = "app.cGUIEquipRecipeWindow", methods = {
        "activateCallback()", "deactivateCallback()",
        "setRecipeData(app.EquipDef.ArmorRecipeInfo)"
    } },
    { type_name = "app.GUI080101", methods = {"buyEquip", "onEquipmentAction", "requestEquipChangeCheckWindow"} },
    { type_name = "app.GUI080102", methods = {"buyEquip", "onEquipmentAction", "requestEquipChangeCheckWindow", "openArmorUpgradeWindow"} },
    { type_name = "app.GUI080105", methods = {"buyEquip", "onEquipmentAction"} },
    { type_name = "app.GUI080109", methods = {"buyEquip", "onEquipmentAction", "requestEquipChangeCheckWindow"} },
}

local function append_runtime_event(type_name, method_name, snapshot)
    state.runtime_events[#state.runtime_events + 1] = {
        type_name = type_name,
        method = method_name,
        snapshot = snapshot,
    }
    while #state.runtime_events > 160 do table.remove(state.runtime_events, 1) end
    state.dirty = true
end

local function install_runtime_observers()
    for _, target in ipairs(RUNTIME_TARGETS) do
        local td = sdk.find_type_definition(target.type_name)
        if td ~= nil then
            for _, method_name in ipairs(target.methods) do
                local observed_type = target.type_name
                local observed_method = method_name
                local key = observed_type .. "." .. observed_method
                if state.runtime_hooks[key] == nil then
                    local method = quiet(function() return td:get_method(method_name) end)
                    if method ~= nil then
                        sdk.hook(method, function(args)
                            local gui = managed(args[2])
                            local snapshot = summarize_gui(gui)
                            if observed_method:find("via.gui.SelectItem", 1, true) ~= nil then
                                -- REFramework hook args are [2]=this, then method
                                -- parameters. callbackDecide's SelectItem is the
                                -- second explicit parameter => args[4].
                                local selected = summarize_select_item(args[4])
                                if selected ~= nil then snapshot._SelectItem = selected end
                            end
                            append_runtime_event(observed_type, observed_method, snapshot)
                            info(string.format(
                                "SMITHY_CALL type=%s method=%s snapshot=%s",
                                observed_type, observed_method, compact_snapshot(snapshot)
                            ))
                            return sdk.PreHookResult.CALL_ORIGINAL
                        end, nil)
                        state.runtime_hooks[key] = true
                        info("SMITHY_RUNTIME_OBSERVER_INSTALLED method=" .. key)
                    else
                        state.runtime_hooks[key] = false
                    end
                end
            end
        end
    end
end

local function scan_type(type_name)
    local td = sdk.find_type_definition(type_name)
    if td == nil then return { found = false } end
    local out = { found = true, methods = {}, fields = {} }

    local methods = quiet(function() return td:get_methods() end)
    for_each_reflection(methods, function(method)
        local signature = method_signature(method)
        local name = quiet(function() return method:get_name() end)
        out.methods[#out.methods + 1] = {
            signature = signature,
            interesting = interesting(name),
        }
    end)
    table.sort(out.methods, function(a, b)
        return tostring(a.signature) < tostring(b.signature)
    end)

    local fields = quiet(function() return td:get_fields() end)
    for_each_reflection(fields, function(field)
        local name = quiet(function() return field:get_name() end)
        local ty = quiet(function()
            local ft = field:get_type()
            return ft and ft:get_full_name() or nil
        end)
        local combined = tostring(name or "") .. " " .. tostring(ty or "")
        out.fields[#out.fields + 1] = {
            name = name,
            type = ty,
            interesting = interesting(combined),
        }
    end)
    return out
end

local function install_smithy_root_observer()
    if state.smithy_root_hooked then return true end

    local td = sdk.find_type_definition("app.GUI090001")
    local update = td and quiet(function() return td:get_method("guiUpdate()") end) or nil
    if update == nil then
        state.last_error = "app.GUI090001.guiUpdate() unavailable"
        info("SMITHY_ROOT_OBSERVER_UNAVAILABLE")
        return false
    end

    sdk.hook(update, function(args)
        local gui = quiet(function() return sdk.to_managed_object(args[2]) end)
        if gui ~= nil then
            local menu = quiet(function() return gui:get_field("_CurrentMenu") end)
            local decide = quiet(function() return gui:get_field("_DecideCategory") end)

            if menu ~= state.current_menu or decide ~= state.decide_category then
                state.current_menu = menu
                state.decide_category = decide
                info(string.format(
                    "SMITHY_ROOT_STATE current_menu=%s decide_category=%s",
                    tostring(menu), tostring(decide)
                ))
            end
        end
        return sdk.PreHookResult.CALL_ORIGINAL
    end, nil)

    state.smithy_root_hooked = true
    info("SMITHY_ROOT_OBSERVER_INSTALLED method=app.GUI090001.guiUpdate()")
    return true
end

local function write_output()
    local ok, result = pcall(function()
        return json.dump_file(OUTPUT_FILE, {
            schema_version = 4,
            debug_only = true,
            read_only = true,
            purpose = "Find Smithy craft boundaries and native enabled/disabled row state",
            schemas = state.schemas,
            runtime_hooks = state.runtime_hooks,
            runtime_events = state.runtime_events,
            last_error = state.last_error,
        }, 2)
    end)
    if not ok or result == false then
        state.last_error = tostring(result)
        log.error(PREFIX .. "WRITE_FAILED " .. tostring(result))
        return false
    end
    state.dirty = false
    info("WROTE reframework/data/" .. OUTPUT_FILE)
    return true
end

local function scan()
    state.schemas = {}
    for _, type_name in ipairs(TYPE_NAMES) do
        local schema = scan_type(type_name)
        state.schemas[type_name] = schema
        if schema.found then
            info(string.format("TYPE %s methods=%d fields=%d", type_name, #schema.methods, #schema.fields))
        end
    end
    write_output()
end

re.on_draw_ui(function()
    if imgui.tree_node("MHWilds AP - Step 16 Smithy Scout [DEBUG]") then
        imgui.text("READ ONLY - observer hooks only, no craft/equipment writes")
        imgui.text("Smithy root observer: " .. tostring(state.smithy_root_hooked and "installed" or "not installed"))
        local hook_count = 0
        for _, installed in pairs(state.runtime_hooks) do if installed then hook_count = hook_count + 1 end end
        imgui.text("Forge runtime observers: " .. tostring(hook_count))
        imgui.text("Captured forge calls: " .. tostring(#state.runtime_events))
        imgui.text("Current menu/category: " .. tostring(state.current_menu) .. " / " .. tostring(state.decide_category))
        if imgui.button("Scan smithy type schemas") then scan() end
        imgui.text("Output: reframework/data/" .. OUTPUT_FILE)
        if state.last_error ~= nil then imgui.text("Last error: " .. tostring(state.last_error)) end
        imgui.tree_pop()
    end
end)

install_smithy_root_observer()
install_runtime_observers()
scan()

re.on_frame(function()
    state.frame = state.frame + 1
    if state.dirty and state.frame % 120 == 0 then
        write_output()
    end
end)

info("Loaded read-only smithy schema/runtime scout")
