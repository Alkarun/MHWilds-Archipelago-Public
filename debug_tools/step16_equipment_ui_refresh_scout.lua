-- MHWilds Archipelago - Step 16 equipment UI refresh investigation.
-- DEBUG ONLY / READ ONLY. No hooks, no menu method calls, no save writes.
-- Captures AP progression transitions and the preview candidate held by the
-- already-installed production guards; inspects only REFramework type metadata.
local PREFIX = "[MHWildsAP Step16 EquipmentUIRefreshScout] "
local OUTPUT_FILE = "MHWildsAP_step16_equipment_ui_refresh_scout.json"
local Items = require("AP_CLIENT/Items")
local Weapon = require("AP_CLIENT/WeaponEquipGuard")
local Armor = require("AP_CLIENT/ArmorEquipGuardNative")

local TYPE_NAMES = {
    "app.GUI080001",
    "app.GUI080001EquipBoxController",
    "app.GUI080001EquipTypeSelect",
    "app.GUI080100",
    "app.GUI080100ArmorList",
    "app.GUI080101",
    "app.GUI090001",
    "app.cGUIEquipRecipeWindow",
}
local KEYWORDS = {
    "update", "refresh", "setup", "open", "close", "init", "create",
    "select", "focus", "list", "equip", "armor", "weapon", "rare",
    "state", "cache", "invalid", "redraw", "change",
}
local state = {
    read_only = true, frame = 0, events = {}, schemas = {},
    last_weapon_cap = nil, last_armor_cap = nil, last_error = nil,
    scan_completed = false, capturing = true,
}
local function info(value) log.info(PREFIX .. tostring(value)) end
local function quiet(fn)
    local ok, result = pcall(fn)
    if ok then return result end
    return nil
end
local function interesting(name)
    name = tostring(name or ""):lower()
    for _, word in ipairs(KEYWORDS) do
        if name:find(word, 1, true) then return true end
    end
    return false
end
local function each_reflection(collection, callback)
    if collection == nil then return end
    local ok = pcall(function()
        for _, item in pairs(collection) do callback(item) end
    end)
    if ok then return end
    local count = quiet(function() return #collection end)
    if type(count) ~= "number" then return end
    for i = 1, count do
        local item = quiet(function() return collection[i] end)
        if item ~= nil then callback(item) end
    end
end
local function candidate_summary(candidate, guard_frame)
    if type(candidate) ~= "table" then return nil end
    return {
        equip_index = candidate.equip_index,
        slot = candidate.slot,
        display_rarity = candidate.display_rarity,
        data_index = candidate.data_index,
        frame_age = guard_frame - (tonumber(candidate.frame) or guard_frame),
    }
end
local function write()
    local ok, written = pcall(function()
        return json.dump_file(OUTPUT_FILE, {
            read_only = true,
            purpose = "Observe in-place progressive unlock and native GUI method candidates",
            events = state.events,
            schemas = state.schemas,
            frame = state.frame,
            scan_completed = state.scan_completed,
            last_error = state.last_error,
        }, 2)
    end)
    if not ok or written == false then
        state.last_error = tostring(written)
        log.error(PREFIX .. "WRITE_FAILED " .. tostring(written))
        return false
    end
    return true
end
local function snapshot(reason)
    local weapon_cap = tonumber(Items.get_weapon_rarity())
    local armor_cap = tonumber(Items.get_armor_rarity())
    local record = {
        reason = reason,
        frame = state.frame,
        slot_connected = Items.AP ~= nil and Items.AP.slot_connected == true or false,
        weapon_cap = weapon_cap,
        armor_cap = armor_cap,
        weapon_preview = candidate_summary(Weapon.hovered, tonumber(Weapon.frame) or 0),
        armor_preview = candidate_summary(Armor.armor_hovered, tonumber(Armor.frame) or 0),
        weapon_guard_installed = Weapon.installed == true,
        armor_guard_installed = Armor.installed == true,
    }
    state.events[#state.events + 1] = record
    while #state.events > 80 do table.remove(state.events, 1) end
    state.last_weapon_cap = weapon_cap
    state.last_armor_cap = armor_cap
    info(string.format(
        "EQUIPMENT_UI_SNAPSHOT reason=%s connected=%s weapon_cap=R%s armor_cap=R%s weapon_preview=R%s age=%s armor_preview=R%s age=%s",
        reason, tostring(record.slot_connected),
        tostring(weapon_cap), tostring(armor_cap),
        tostring(record.weapon_preview and record.weapon_preview.display_rarity or "-"),
        tostring(record.weapon_preview and record.weapon_preview.frame_age or "-"),
        tostring(record.armor_preview and record.armor_preview.display_rarity or "-"),
        tostring(record.armor_preview and record.armor_preview.frame_age or "-")
    ))
    write()
end
local function scan_schema()
    state.schemas = {}
    for _, name in ipairs(TYPE_NAMES) do
        local td = quiet(function() return sdk.find_type_definition(name) end)
        local schema = { found = td ~= nil, methods = {}, fields = {} }
        if td ~= nil then
            each_reflection(quiet(function() return td:get_methods() end), function(method)
                local method_name = quiet(function() return method:get_name() end)
                if interesting(method_name) then
                    local params = {}
                    each_reflection(quiet(function() return method:get_param_types() end), function(p)
                        params[#params + 1] = quiet(function() return p:get_full_name() end) or "?"
                    end)
                    schema.methods[#schema.methods + 1] = tostring(method_name) .. "(" .. table.concat(params, ", ") .. ")"
                end
            end)
            each_reflection(quiet(function() return td:get_fields() end), function(field)
                local field_name = quiet(function() return field:get_name() end)
                if interesting(field_name) then
                    local ft = quiet(function()
                        local t = field:get_type()
                        return t and t:get_full_name() or nil
                    end)
                    schema.fields[#schema.fields + 1] = { name = field_name, type = ft }
                end
            end)
        end
        table.sort(schema.methods)
        state.schemas[name] = schema
    end
    state.scan_completed = true
    info("EQUIPMENT_UI_TYPE_SCAN_COMPLETE types=" .. tostring(#TYPE_NAMES))
    snapshot("manual_type_scan")
end
re.on_draw_ui(function()
    if imgui.tree_node("MHWilds AP - Step 16 Equipment UI Refresh Scout [READ ONLY]") then
        imgui.text("Observe native menu candidates without modifying equipment or game UI")
        imgui.text("Capturing progression: " .. tostring(state.capturing))
        imgui.text("Weapon cap: R" .. tostring(state.last_weapon_cap or "?"))
        imgui.text("Armor cap: R" .. tostring(state.last_armor_cap or "?"))
        imgui.text("Events captured: " .. tostring(#state.events))
        if imgui.button("Snapshot current selection") then snapshot("manual_selection") end
        if imgui.button("Scan possible native refresh methods") then scan_schema() end
        if imgui.button(state.capturing and "Pause capture" or "Resume capture") then
            state.capturing = not state.capturing
        end
        imgui.text("Output: reframework/data/" .. OUTPUT_FILE)
        if state.last_error then imgui.text("Last error: " .. tostring(state.last_error)) end
        imgui.tree_pop()
    end
end)
re.on_frame(function()
    state.frame = state.frame + 1
    if not state.capturing or state.frame % 30 ~= 0 then return end
    local w = tonumber(Items.get_weapon_rarity())
    local a = tonumber(Items.get_armor_rarity())
    if w ~= state.last_weapon_cap or a ~= state.last_armor_cap then
        snapshot("ap_progression_changed")
    end
end)
info("Loaded lightweight read-only equipment UI scout; no native hooks installed")
