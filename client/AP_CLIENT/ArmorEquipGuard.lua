-- Monster Hunter Wilds Archipelago - armor/talisman equip confirmation guard
-- Step 9p: block over-rarity armor and talisman selection before Wilds commits it.
--
-- Runtime note:
--   * talisman candidates expose their complete AmuletData.cData directly;
--   * armor candidates seen by GUI080001.setArmorData can be lightweight
--     ArmorData.cData objects where only _Index is populated. In that case
--     _Rare/_Series/_ModelId are nil, so reading _Rare directly must NOT be the
--     only rarity path.
--
-- Armor resolution therefore tries, in order:
--   1) candidate ArmorData fields/getters;
--   2) read-only EquipUtil armor-data/work resolvers discovered from the TDB;
--   3) ArmorDef.Rare(SERIES) when a usable series can be resolved.
--
-- The transaction boundary remains GUI080001EquipBoxController.plBoxDecide(),
-- already validated for weapons and talismans. This module never mutates gear or
-- save data. Unknown data still fails open to avoid menu/save softlocks.

local Guard = {
    Equipment = nil,
    Items = nil,
    Notifications = nil,
    installed = false,
    armor_hover_installed = false,
    amulet_hover_installed = false,
    confirm_installed = false,
    frame = 0,
    armor_hovered = nil,
    talisman_hovered = nil,
    armor_blocked = 0,
    talisman_blocked = 0,
    last_error = nil,
    armor_rare_method = nil,
    armor_data_resolvers = {},
    armor_work_resolvers = {},
}

local PREFIX = "[MHWildsAP ArmorEquipGuard] "
local MAX_HOVER_AGE_FRAMES = 300

-- ItemDef.RARE_Serializable uses the reverse serialized values observed in
-- Wilds' equipment user data: 18=display R1 ... 11=display R8.
local SERIALIZED_RARITY_TO_DISPLAY = {
    [18] = 1,
    [17] = 2,
    [16] = 3,
    [15] = 4,
    [14] = 5,
    [13] = 6,
    [12] = 7,
    [11] = 8,
}

local ARMOR_SLOT_LABEL = {
    [1] = "helm",
    [2] = "body",
    [3] = "arms",
    [4] = "waist",
    [5] = "legs",
}

local INTEGER_TYPES = {
    ["System.Byte"] = true,
    ["System.SByte"] = true,
    ["System.Int16"] = true,
    ["System.UInt16"] = true,
    ["System.Int32"] = true,
    ["System.UInt32"] = true,
    ["System.Int64"] = true,
    ["System.UInt64"] = true,
}

local function info(message)
    log.info(PREFIX .. tostring(message))
end

local function err(message)
    Guard.last_error = tostring(message)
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

local function object_type_name(obj)
    if obj == nil then return nil end
    return quiet(function()
        return obj:get_type_definition():get_full_name()
    end)
end

local function scalarize(value, depth)
    if value == nil or depth > 3 then return nil end
    if type(value) == "number" then return value end
    if type(value) == "string" then return tonumber(value) end

    for _, field_name in ipairs({"_Value", "Value", "value__"}) do
        local nested = quiet(function() return value:get_field(field_name) end)
        if nested ~= nil then
            local result = scalarize(nested, depth + 1)
            if result ~= nil then return result end
        end
    end
    return nil
end

local function field_number(obj, name)
    if obj == nil then return nil end
    local value = quiet(function() return obj:get_field(name) end)
    return scalarize(value, 0)
end

local function method_number(obj, names)
    if obj == nil then return nil end
    for _, name in ipairs(names) do
        local value = quiet(function() return obj:call(name) end)
        value = scalarize(value, 0)
        if value ~= nil then return value end
    end
    return nil
end

local function find_method(type_name, signature)
    local td = sdk.find_type_definition(type_name)
    if td == nil then return nil end
    return quiet(function() return td:get_method(signature) end)
end

local function method_descriptor(method)
    local name = quiet(function() return method:get_name() end) or "?"
    local params = {}
    local raw_params = quiet(function() return method:get_param_types() end)
    if raw_params ~= nil then
        pcall(function()
            for _, param_type in ipairs(raw_params) do
                params[#params + 1] = quiet(function()
                    return param_type:get_full_name()
                end) or "?"
            end
        end)
    end
    return {
        method = method,
        name = name,
        params = params,
        signature = name .. "(" .. table.concat(params, ", ") .. ")",
    }
end

local function discover_armor_resolvers()
    Guard.armor_data_resolvers = {}
    Guard.armor_work_resolvers = {}

    local td = sdk.find_type_definition("app.EquipUtil")
    if td == nil then
        info("ARMOR_RESOLVER_DISCOVERY EquipUtil unavailable")
        return
    end

    local methods = quiet(function() return td:get_methods() end)
    if methods == nil then return end

    pcall(function()
        for _, method in pairs(methods) do
            local name = quiet(function() return method:get_name() end)
            if name == "getEquipArmorData" or name == "getEquipWorkArmorFromData" then
                local descriptor = method_descriptor(method)
                if name == "getEquipArmorData" then
                    Guard.armor_data_resolvers[#Guard.armor_data_resolvers + 1] = descriptor
                else
                    Guard.armor_work_resolvers[#Guard.armor_work_resolvers + 1] = descriptor
                end
                info("ARMOR_RESOLVER_FOUND signature=" .. descriptor.signature)
            end
        end
    end)
end

local function equip_index(equip_set)
    return field_number(equip_set, "<EquipIndex>k__BackingField")
        or method_number(equip_set, {"get_EquipIndex()", "get_EquipIndex"})
end

local function selection_equip_index(controller)
    return method_number(controller, {
        "get__SelectEquipIndex()",
        "get__SelectEquipIndex",
    })
end

local function display_from_serialized(raw)
    if raw == nil then return nil end
    return SERIALIZED_RARITY_TO_DISPLAY[tonumber(raw)]
end

local function display_from_internal_rare(raw)
    raw = tonumber(raw)
    if raw == nil or raw < 0 or raw > 11 then return nil end
    -- ArmorDef.Rare uses the zero-based RARE enum (RARE0 == displayed rarity 1).
    return raw + 1
end

local function read_direct_rarity(data)
    if data == nil then return nil, nil, nil end

    local raw = field_number(data, "_Rare")
    local source = "data._Rare"
    if raw == nil then
        raw = method_number(data, {"get_Rare()", "get_Rare", "get_Rarity()", "get_Rarity"})
        source = "data.get_Rare"
    end
    if raw == nil then return nil, nil, nil end

    local display = display_from_serialized(raw)
    if display ~= nil then return display, raw, source .. ":serialized" end

    display = display_from_internal_rare(raw)
    if display ~= nil then return display, raw, source .. ":enum" end
    return nil, raw, source .. ":unknown"
end

local function read_series(data)
    if data == nil then return nil end
    return field_number(data, "_Series")
        or method_number(data, {"get_Series()", "get_Series"})
end

local function build_resolver_args(descriptor, data, data_index, equip_idx, work)
    local args = {}
    local integer_count = 0
    for _, param_name in ipairs(descriptor.params or {}) do
        if param_name == "app.user_data.ArmorData.cData" then
            args[#args + 1] = data
        elseif work ~= nil and param_name == object_type_name(work) then
            args[#args + 1] = work
        elseif param_name == "app.EquipDef.EQUIP_INDEX" then
            args[#args + 1] = equip_idx
        elseif param_name == "app.ArmorDef.ARMOR_PARTS" then
            args[#args + 1] = equip_idx - 1
        elseif INTEGER_TYPES[param_name] then
            integer_count = integer_count + 1
            -- A single integer is very likely ArmorData._Index. Multiple bare
            -- integer parameters are ambiguous, so we refuse to guess.
            if integer_count > 1 then return nil end
            args[#args + 1] = data_index
        else
            return nil
        end
    end
    return args
end

local function invoke_resolver(descriptor, args)
    if descriptor == nil or descriptor.method == nil or args == nil then return nil end
    return quiet(function()
        return descriptor.method:call(nil, table.unpack(args))
    end)
end

local function object_has_armor_identity(obj)
    if obj == nil then return false end
    if object_type_name(obj) == "app.user_data.ArmorData.cData" then return true end
    return field_number(obj, "_Index") ~= nil
        or method_number(obj, {"get_Index()", "get_Index"}) ~= nil
end

local function resolve_full_armor_data(data, data_index, equip_idx)
    -- First try direct read-only ArmorData resolver overloads.
    for _, descriptor in ipairs(Guard.armor_data_resolvers) do
        local args = build_resolver_args(descriptor, data, data_index, equip_idx, nil)
        local resolved = invoke_resolver(descriptor, args)
        if object_has_armor_identity(resolved) then
            local display = select(1, read_direct_rarity(resolved))
            if display ~= nil or read_series(resolved) ~= nil then
                return resolved, "EquipUtil." .. descriptor.signature
            end
        end
    end

    -- Some Wilds builds expose ArmorData through an EquipWork conversion.
    local work = nil
    local work_source = nil
    for _, descriptor in ipairs(Guard.armor_work_resolvers) do
        local args = build_resolver_args(descriptor, data, data_index, equip_idx, nil)
        local resolved = invoke_resolver(descriptor, args)
        if resolved ~= nil then
            work = resolved
            work_source = "EquipUtil." .. descriptor.signature
            break
        end
    end

    if work ~= nil then
        for _, descriptor in ipairs(Guard.armor_data_resolvers) do
            local args = build_resolver_args(descriptor, data, data_index, equip_idx, work)
            local resolved = invoke_resolver(descriptor, args)
            if object_has_armor_identity(resolved) then
                local display = select(1, read_direct_rarity(resolved))
                if display ~= nil or read_series(resolved) ~= nil then
                    return resolved, work_source .. " -> EquipUtil." .. descriptor.signature
                end
            end
        end
    end

    return nil, nil
end

local function resolve_armor_rarity(data, data_index, equip_idx)
    local display, raw, source = read_direct_rarity(data)
    local series = read_series(data)
    if display ~= nil then return display, raw, series, source end

    local resolved, resolver_source = resolve_full_armor_data(data, data_index, equip_idx)
    if resolved ~= nil then
        display, raw, source = read_direct_rarity(resolved)
        series = read_series(resolved) or series
        if display ~= nil then
            return display, raw, series, resolver_source .. " -> " .. tostring(source)
        end
    end

    -- Last read-only fallback: if the data/work path yielded a usable SERIES,
    -- ask Wilds' authoritative ArmorDef rarity function.
    if series ~= nil and Guard.armor_rare_method ~= nil then
        local def_raw = quiet(function()
            return Guard.armor_rare_method:call(nil, series)
        end)
        def_raw = scalarize(def_raw, 0)
        local def_display = display_from_internal_rare(def_raw)
        if def_display ~= nil then
            return def_display, def_raw, series,
                (resolver_source or "candidate") .. " -> ArmorDef.Rare"
        end
    end

    return nil, raw, series, resolver_source or source or "unresolved"
end

local function armor_candidate_text(candidate)
    candidate = candidate or Guard.armor_hovered
    if candidate == nil then return "candidate=none" end
    return string.format(
        "equip_index=%s slot=%s data_index=%s series=%s raw=%s display=R%s source=%s",
        tostring(candidate.equip_index),
        tostring(candidate.slot or "?"),
        tostring(candidate.data_index),
        tostring(candidate.series),
        tostring(candidate.raw_rarity),
        tostring(candidate.display_rarity or "?"),
        tostring(candidate.rarity_source or "?")
    )
end

local function talisman_candidate_text(candidate)
    candidate = candidate or Guard.talisman_hovered
    if candidate == nil then return "candidate=none" end
    return string.format(
        "equip_index=%s data_index=%s data_id=%s level=%s serialized=%s display=R%s",
        tostring(candidate.equip_index),
        tostring(candidate.data_index),
        tostring(candidate.data_id),
        tostring(candidate.level),
        tostring(candidate.serialized_rarity),
        tostring(candidate.display_rarity or "?")
    )
end

local function read_armor_candidate(equip_set)
    if equip_set == nil then return nil end
    local index = equip_index(equip_set)
    if ARMOR_SLOT_LABEL[index] == nil then return nil end

    local data = quiet(function()
        return equip_set:get_field("<ArmorData>k__BackingField")
    end)
    if data == nil then return nil end

    local data_index = field_number(data, "_Index")
        or method_number(data, {"get_Index()", "get_Index"})
    local display, raw, series, source = resolve_armor_rarity(data, data_index, index)

    return {
        frame = Guard.frame,
        equip_index = index,
        slot = ARMOR_SLOT_LABEL[index],
        data_index = data_index,
        series = series,
        raw_rarity = raw,
        rarity_source = source,
        display_rarity = display,
    }
end

local function read_talisman_candidate(equip_set)
    if equip_set == nil then return nil end
    local index = equip_index(equip_set)
    if index ~= 6 then return nil end

    local data = quiet(function()
        return equip_set:get_field("<AmuletData>k__BackingField")
    end)
    if data == nil then return nil end

    local serialized_rarity = field_number(data, "_Rare")
        or method_number(data, {"get_Rare()", "get_Rare"})
    return {
        frame = Guard.frame,
        equip_index = index,
        data_index = field_number(data, "_Index")
            or method_number(data, {"get_Index()", "get_Index"}),
        data_id = field_number(data, "_DataId"),
        level = field_number(data, "_Lv"),
        serialized_rarity = serialized_rarity,
        display_rarity = display_from_serialized(serialized_rarity),
    }
end

local function install_armor_hover_observer()
    local method = find_method("app.GUI080001", "setArmorData(app.EquipDef.EquipSet, System.Boolean)")
    if method == nil then
        err("ARMOR_HOVER_GUARD_NOT_INSTALLED: app.GUI080001.setArmorData unavailable")
        return false
    end

    sdk.hook(method, function(args)
        local ok, hook_error = pcall(function()
            local candidate = read_armor_candidate(managed(args[3]))
            if candidate == nil then return end
            local changed = Guard.armor_hovered == nil
                or Guard.armor_hovered.equip_index ~= candidate.equip_index
                or Guard.armor_hovered.data_index ~= candidate.data_index
                or Guard.armor_hovered.display_rarity ~= candidate.display_rarity
                or Guard.armor_hovered.rarity_source ~= candidate.rarity_source
            Guard.armor_hovered = candidate
            if changed then info("ARMOR_CANDIDATE " .. armor_candidate_text(candidate)) end
        end)
        if not ok then err("armor hover observer: " .. tostring(hook_error)) end
        return sdk.PreHookResult.CALL_ORIGINAL
    end, nil)

    Guard.armor_hover_installed = true
    info("ARMOR_HOVER_OBSERVER_INSTALLED method=app.GUI080001.setArmorData")
    return true
end

local function install_amulet_hover_observer()
    local method = find_method("app.GUI080001", "setAmuletData(app.EquipDef.EquipSet, System.Boolean)")
    if method == nil then
        err("TALISMAN_HOVER_GUARD_NOT_INSTALLED: app.GUI080001.setAmuletData unavailable")
        return false
    end

    sdk.hook(method, function(args)
        local ok, hook_error = pcall(function()
            local candidate = read_talisman_candidate(managed(args[3]))
            if candidate == nil then return end
            local changed = Guard.talisman_hovered == nil
                or Guard.talisman_hovered.data_index ~= candidate.data_index
                or Guard.talisman_hovered.serialized_rarity ~= candidate.serialized_rarity
            Guard.talisman_hovered = candidate
            if changed then info("TALISMAN_CANDIDATE " .. talisman_candidate_text(candidate)) end
        end)
        if not ok then err("talisman hover observer: " .. tostring(hook_error)) end
        return sdk.PreHookResult.CALL_ORIGINAL
    end, nil)

    Guard.amulet_hover_installed = true
    info("TALISMAN_HOVER_OBSERVER_INSTALLED method=app.GUI080001.setAmuletData")
    return true
end

local function equipment_lock_armed()
    return Guard.Equipment ~= nil
        and type(Guard.Equipment.is_armed) == "function"
        and Guard.Equipment.is_armed()
end

local function current_armor_cap()
    if Guard.Items == nil or type(Guard.Items.get_armor_rarity) ~= "function" then return nil end
    return tonumber(Guard.Items.get_armor_rarity())
end

local function current_talisman_cap()
    if Guard.Items == nil then return nil end
    if type(Guard.Items.get_talisman_rarity) == "function" then
        return tonumber(Guard.Items.get_talisman_rarity())
    end
    return current_armor_cap()
end

local function candidate_is_fresh(candidate)
    if candidate == nil then return false end
    local age = Guard.frame - (candidate.frame or Guard.frame)
    return age >= 0 and age <= MAX_HOVER_AGE_FRAMES
end

local function evaluate_confirm(controller)
    if not equipment_lock_armed() then return true, nil, nil, nil end
    local selected = selection_equip_index(controller)
    if selected == nil then return true, "selection index unavailable", nil, nil end

    if ARMOR_SLOT_LABEL[selected] ~= nil then
        local candidate = Guard.armor_hovered
        if candidate == nil then return true, "no armor candidate", nil, "armor" end
        if not candidate_is_fresh(candidate) then return true, "stale armor candidate", candidate, "armor" end
        if candidate.equip_index ~= selected then
            return true, "selection does not match armor candidate", candidate, "armor"
        end
        local allowed = current_armor_cap()
        if allowed == nil or candidate.display_rarity == nil then
            info("ARMOR_CONFIRM_FAIL_OPEN reason=rarity_unavailable " .. armor_candidate_text(candidate))
            return true, "armor candidate rarity unavailable", candidate, "armor"
        end
        if candidate.display_rarity > allowed then
            return false, string.format("%s R%d > unlocked R%d",
                candidate.slot or "armor", candidate.display_rarity, allowed), candidate, "armor"
        end
        return true, nil, candidate, "armor"
    end

    if selected == 6 then
        local candidate = Guard.talisman_hovered
        if candidate == nil then return true, "no talisman candidate", nil, "talisman" end
        if not candidate_is_fresh(candidate) then return true, "stale talisman candidate", candidate, "talisman" end
        local allowed = current_talisman_cap()
        if allowed == nil or candidate.display_rarity == nil then
            return true, "talisman candidate rarity unavailable", candidate, "talisman"
        end
        if candidate.display_rarity > allowed then
            return false, string.format("talisman R%d > unlocked R%d",
                candidate.display_rarity, allowed), candidate, "talisman"
        end
        return true, nil, candidate, "talisman"
    end

    return true, nil, nil, nil
end

local function notify_block(kind, reason, candidate)
    if Guard.Notifications == nil or type(Guard.Notifications.push) ~= "function" then return end
    local title = kind == "talisman" and "TALISMAN LOCKED" or "ARMOR LOCKED"
    local key = kind == "talisman"
        and string.format("talisman_equip:%s:%s", tostring(candidate and candidate.data_index), tostring(candidate and candidate.display_rarity))
        or string.format("armor_equip:%s:%s:%s", tostring(candidate and candidate.equip_index), tostring(candidate and candidate.data_index), tostring(candidate and candidate.display_rarity))
    Guard.Notifications.push("error", title, tostring(reason), {
        duration = 4.6,
        dedupe_key = key,
        dedupe_window = 0.70,
    })
end

local function install_confirm_guard()
    local td = sdk.find_type_definition("app.GUI080001EquipBoxController")
    local method = td and quiet(function() return td:get_method("plBoxDecide") end) or nil
    if method == nil then
        err("ARMOR_CONFIRM_GUARD_NOT_INSTALLED: app.GUI080001EquipBoxController.plBoxDecide unavailable")
        return false
    end

    sdk.hook(method, function(args)
        local result = sdk.PreHookResult.CALL_ORIGINAL
        local ok, hook_error = pcall(function()
            local allowed, reason, candidate, kind = evaluate_confirm(managed(args[2]))
            if allowed then return end

            if kind == "talisman" then
                Guard.talisman_blocked = Guard.talisman_blocked + 1
                info(string.format("TALISMAN_EQUIP_BLOCKED count=%d %s reason=%s",
                    Guard.talisman_blocked, talisman_candidate_text(candidate), tostring(reason)))
            else
                Guard.armor_blocked = Guard.armor_blocked + 1
                info(string.format("ARMOR_EQUIP_BLOCKED count=%d %s reason=%s",
                    Guard.armor_blocked, armor_candidate_text(candidate), tostring(reason)))
            end
            notify_block(kind, reason, candidate)
            result = sdk.PreHookResult.SKIP_ORIGINAL
        end)
        if not ok then err("confirm guard: " .. tostring(hook_error)) end
        return result
    end, nil)

    Guard.confirm_installed = true
    info("ARMOR_CONFIRM_GUARD_INSTALLED method=app.GUI080001EquipBoxController.plBoxDecide()")
    return true
end

function Guard.install(equipment_module, items_module, notifications_module)
    if Guard.installed then return true end
    Guard.Equipment = equipment_module
    Guard.Items = items_module
    Guard.Notifications = notifications_module

    Guard.armor_rare_method = find_method("app.ArmorDef", "Rare(app.ArmorDef.SERIES)")
    discover_armor_resolvers()

    local armor_ok = install_armor_hover_observer()
    local amulet_ok = install_amulet_hover_observer()
    local confirm_ok = install_confirm_guard()
    Guard.installed = armor_ok and amulet_ok and confirm_ok

    info(string.format(
        "ARMOR_EQUIP_GUARD_INSTALLED armor_hover=%s talisman_hover=%s confirm=%s data_resolvers=%d work_resolvers=%d armor_def_rare=%s hard_gate=%s",
        tostring(armor_ok), tostring(amulet_ok), tostring(confirm_ok),
        #Guard.armor_data_resolvers, #Guard.armor_work_resolvers,
        tostring(Guard.armor_rare_method ~= nil), tostring(Guard.installed)
    ))
    return Guard.installed
end

function Guard.update()
    Guard.frame = Guard.frame + 1
end

function Guard.draw_ui()
    imgui.text("Armor/talisman equip guard: " .. (Guard.installed and "installed" or "not installed"))
    imgui.text("Blocked armor equips: " .. tostring(Guard.armor_blocked))
    imgui.text("Blocked talisman equips: " .. tostring(Guard.talisman_blocked))
    imgui.text(string.format("Armor resolvers: data=%d work=%d", #Guard.armor_data_resolvers, #Guard.armor_work_resolvers))
    imgui.text("Armor candidate: " .. armor_candidate_text(Guard.armor_hovered))
    imgui.text("Talisman candidate: " .. talisman_candidate_text(Guard.talisman_hovered))
    if Guard.last_error ~= nil then
        imgui.text("Armor/talisman equip guard error: " .. tostring(Guard.last_error))
    end
end

return Guard
