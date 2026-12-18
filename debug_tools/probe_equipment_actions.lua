-- Monster Hunter Wilds Archipelago - equipment action probe
-- Step 9f diagnostics: discover reserve weapon / talisman data and exact
-- equipment-menu / weapon-swap method signatures for complete rarity enforcement.
--
-- Install as:
--   reframework/autorun/MHWildsAP_probe_equipment_actions.lua
--
-- Output:
--   reframework/data/MHWildsAP_equipment_actions_probe.json
--
-- READ-ONLY. This script never blocks, equips, unequips or edits save data.
-- IMPORTANT: it intentionally does NOT hook app.GUI080001.onClose(). The real
-- AP client owns that hook; a diagnostic CALL_ORIGINAL hook on the same method
-- can interfere with the menu guard being tested.

local PREFIX = "[MHWildsAP EquipActionProbe] "
local OUTPUT_FILE = "MHWildsAP_equipment_actions_probe.json"
local AUTO_DELAY_FRAMES = 480

local state = {
    frame = 0,
    dumped = false,
    events = {},
    hooks = {
        equipment_menu_close = "not hooked (reserved for AP equipment guard)",
    },
    last_error = nil,
}

local KEYWORDS = {
    "wp", "weapon", "reserve", "armor", "equip", "charm", "talis",
    "amulet", "accessory", "jewel", "slot", "series", "id", "type",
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

-- Deliberately conservative. Calling System.ValueType.ToString() on arbitrary
-- RE Engine values caused access violations in the old probe. For diagnostics we
-- only need primitive values / enum backing values; everything else is described
-- by managed type instead of invoking methods on it.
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

local function describe(value)
    if value == nil then return nil end
    local scalar = scalarize(value, 0)
    if scalar ~= nil then return scalar end
    return object_type_name(value) or "<complex>"
end

local function interesting(name)
    if type(name) ~= "string" then return false end
    local lower = string.lower(name)
    for _, keyword in ipairs(KEYWORDS) do
        if string.find(lower, keyword, 1, true) ~= nil then return true end
    end
    return false
end

local function method_signature(method)
    local name = quiet(function() return method:get_name() end) or "?"
    local return_type = "?"
    local params = {}

    local rt = quiet(function() return method:get_return_type() end)
    if rt ~= nil then
        return_type = quiet(function() return rt:get_full_name() end) or "?"
    end

    local param_types = quiet(function() return method:get_param_types() end)
    if param_types ~= nil then
        pcall(function()
            for _, pt in ipairs(param_types) do
                params[#params + 1] = quiet(function() return pt:get_full_name() end) or "?"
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
                if interesting(name) then result.fields[#result.fields + 1] = name end
            end
        end)
    end

    local methods = quiet(function() return td:get_methods() end)
    if methods ~= nil then
        pcall(function()
            for _, method in pairs(methods) do
                local row = method_signature(method)
                if interesting(row.name) then result.methods[#result.methods + 1] = row end
            end
        end)
    end

    table.sort(result.fields)
    table.sort(result.methods, function(a, b) return a.signature < b.signature end)
    return result
end

local function read_interesting_fields(obj)
    local result = {
        type_name = object_type_name(obj),
        values = {},
    }
    if obj == nil then return result end

    local td = quiet(function() return obj:get_type_definition() end)
    if td == nil then return result end
    local fields = quiet(function() return td:get_fields() end)
    if fields == nil then return result end

    pcall(function()
        for _, field in pairs(fields) do
            local name = quiet(function() return field:get_name() end)
            if interesting(name) then
                local raw = quiet(function() return obj:get_field(name) end)
                result.values[name] = describe(raw)
            end
        end
    end)
    return result
end

local function get_player_objects()
    local output = {}
    local pm = sdk.get_managed_singleton("app.PlayerManager")
    output.player_manager_type = object_type_name(pm)
    if pm == nil then return output end

    local master = quiet(function() return pm:getMasterPlayer() end)
    output.master_type = object_type_name(master)
    if master == nil then return output end

    local holder = quiet(function() return master:get_ContextHolder() end)
    output.context_holder_type = object_type_name(holder)

    local hunter_context = holder and quiet(function() return holder:get_Hunter() end) or nil
    output.hunter_context_type = object_type_name(hunter_context)

    local create_info = hunter_context and quiet(function() return hunter_context:get_CreateInfo() end) or nil
    output.create_info_type = object_type_name(create_info)

    local character = quiet(function() return master:get_Character() end)
    output.character_type = object_type_name(character)

    output._master = master
    output._create_info = create_info
    output._character = character
    return output
end

local function snapshot_weapon_object(label, obj)
    local output = {
        label = label,
        type_name = object_type_name(obj),
        fields = {},
        getters = {},
    }
    if obj == nil then return output end

    for _, field_name in ipairs({
        "_WpType", "_WeaponType", "_Type", "_WpID", "_WeaponID",
        "_WeaponId", "_ID", "_Id", "_Index", "_Rare", "_Rarity",
        "_Data", "_WeaponData"
    }) do
        local raw = quiet(function() return obj:get_field(field_name) end)
        if raw ~= nil then output.fields[field_name] = describe(raw) end
    end

    for _, getter in ipairs({
        "get_WpType", "get_WeaponType", "get_Type", "get_WpID",
        "get_WeaponID", "get_WeaponId", "get_ID", "get_Id", "get_Index",
        "get_Rare", "get_Rarity", "get_Data", "get_WeaponData"
    }) do
        local raw = quiet(function() return obj:call(getter) end)
        if raw ~= nil then output.getters[getter] = describe(raw) end
    end

    return output
end

local function player_snapshot()
    local player = get_player_objects()
    local output = {
        player_manager_type = player.player_manager_type,
        master_type = player.master_type,
        context_holder_type = player.context_holder_type,
        hunter_context_type = player.hunter_context_type,
        create_info_type = player.create_info_type,
        character_type = player.character_type,
    }

    if player._create_info ~= nil then
        output.create_info = read_interesting_fields(player._create_info)
    end

    if player._character ~= nil then
        output.character = read_interesting_fields(player._character)
        local main_weapon = quiet(function() return player._character:get_Weapon() end)
        local reserve_weapon = quiet(function() return player._character:get_ReserveWeapon() end)
        local sub_weapon = quiet(function() return player._character:get_SubWeapon() end)
        local reserve_sub_weapon = quiet(function() return player._character:get_ReserveSubWeapon() end)
        local weapon_charm = quiet(function() return player._character:get_WeaponCharm() end)
        local reserve_weapon_charm = quiet(function() return player._character:get_ReserveWeaponCharm() end)

        output.weapon_objects = {
            snapshot_weapon_object("main", main_weapon),
            snapshot_weapon_object("reserve", reserve_weapon),
            snapshot_weapon_object("sub", sub_weapon),
            snapshot_weapon_object("reserve_sub", reserve_sub_weapon),
            snapshot_weapon_object("weapon_charm", weapon_charm),
            snapshot_weapon_object("reserve_weapon_charm", reserve_weapon_charm),
        }
    end

    return output
end

local function save_output(reason)
    local output = {
        schema_version = 2,
        read_only = true,
        reason = reason,
        player = player_snapshot(),
        types = {
            collect_type("app.cHunterCreateInfo"),
            collect_type("app.HunterCharacter"),
            collect_type("app.Weapon"),
            collect_type("app.WeaponCharm"),
            collect_type("app.GUI080001"),
            collect_type("app.cPlayerManageControl"),
            collect_type("app.EquipUtil"),
        },
        events = state.events,
        hooks = state.hooks,
        last_error = state.last_error,
    }

    local ok, result = pcall(function()
        return json.dump_file(OUTPUT_FILE, output, 2)
    end)
    if not ok or result == false then
        err("Could not write " .. OUTPUT_FILE .. ": " .. tostring(result))
        return false
    end

    state.dumped = true
    info("DUMP reason=" .. tostring(reason) .. " output=reframework/data/" .. OUTPUT_FILE)
    return true
end

local function add_event(kind, extra)
    local event = {
        kind = kind,
        frame = state.frame,
        snapshot = player_snapshot(),
    }
    if type(extra) == "table" then
        for key, value in pairs(extra) do event[key] = value end
    end
    state.events[#state.events + 1] = event
    if #state.events > 20 then table.remove(state.events, 1) end
    save_output(kind)
end

local function hook_method(type_name, signature, label, pre_callback, post_callback)
    local td = sdk.find_type_definition(type_name)
    local method = td and quiet(function() return td:get_method(signature) end) or nil
    if method == nil then
        state.hooks[label] = "missing"
        info("HOOK_MISSING " .. label)
        return false
    end

    sdk.hook(method, function(args)
        if pre_callback ~= nil then
            local ok, hook_error = pcall(pre_callback, args)
            if not ok then err(label .. " pre: " .. tostring(hook_error)) end
        end
        return sdk.PreHookResult.CALL_ORIGINAL
    end, post_callback and function(retval)
        local ok, hook_error = pcall(post_callback, retval)
        if not ok then err(label .. " post: " .. tostring(hook_error)) end
        return retval
    end or nil)

    state.hooks[label] = "installed"
    info("HOOK_INSTALLED " .. label)
    return true
end

hook_method(
    "app.cPlayerManageControl",
    "onChangeWeaponFromReserve()",
    "reserve_weapon_swap",
    function(_args)
        add_event("RESERVE_SWAP_PRE")
    end,
    function(_retval)
        add_event("RESERVE_SWAP_POST")
    end
)

hook_method(
    "app.GUI080001",
    "onOpen()",
    "equipment_menu_open",
    function(args)
        local gui = quiet(function() return sdk.to_managed_object(args[2]) end)
        add_event("EQUIPMENT_MENU_OPEN", {
            equip_change_type = gui and scalarize(quiet(function() return gui:get_field("_EquipChangeType") end), 0) or nil,
        })
    end,
    nil
)

re.on_frame(function()
    state.frame = state.frame + 1
    if not state.dumped and state.frame >= AUTO_DELAY_FRAMES then
        save_output("AUTO")
    end
end)

re.on_draw_ui(function()
    if imgui.tree_node("MHWilds AP - Equipment Action Probe") then
        imgui.text("Read-only Step 9f probe (non-invasive)")
        imgui.text("Output: reframework/data/" .. OUTPUT_FILE)
        imgui.text("Events captured: " .. tostring(#state.events))
        imgui.text("Equipment menu close hook: reserved for AP client")
        if state.last_error ~= nil then
            imgui.text("Last error: " .. tostring(state.last_error))
        end
        if imgui.button("Dump equipment action state now") then
            save_output("MANUAL")
        end
        imgui.tree_pop()
    end
end)

info("Loaded; non-invasive reserve/talisman/menu signature probe active")