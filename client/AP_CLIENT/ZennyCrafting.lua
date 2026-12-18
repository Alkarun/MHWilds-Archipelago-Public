-- Monster Hunter Wilds Archipelago - optional zenny-only Smithy recipes
--
-- Runtime implementation follows the validated RE-Editor "No Crafting
-- Requirements" boundary: mutate only recipe _ItemNum arrays owned by
-- VariousDataManager, then rerun each recipe row's onLoad().
--
-- AP policy:
--   * option is seed-owned and disabled by default;
--   * zenny prices and vanilla story/key-item unlock gates are untouched;
--   * player weapon/armor/talisman rarity guards remain authoritative;
--   * all mutations are runtime-only and restored on disconnect/script reset.

local ZennyCrafting = {
    AP = nil,
    requested = false,
    applied = false,
    manager_key = nil,
    originals = {},
    patched_rows = 0,
    patched_slots = 0,
    restored_rows = 0,
    apply_attempts = 0,
    last_error = nil,
    last_status = "disabled",
}

local PREFIX = "[MHWildsAP ZennyCrafting] "

local WEAPON_RECIPE_FIELDS = {
    "_WeaponBowRecipe",
    "_WeaponChargeAxeRecipe",
    "_WeaponGunLanceRecipe",
    "_WeaponHammerRecipe",
    "_WeaponHeavyBowgunRecipe",
    "_WeaponLanceRecipe",
    "_WeaponLightBowgunRecipe",
    "_WeaponLongSwordRecipe",
    "_WeaponRodRecipe",
    "_WeaponShortSwordRecipe",
    "_WeaponSlashAxeRecipe",
    "_WeaponTachiRecipe",
    "_WeaponTwinSwordRecipe",
    "_WeaponWhistleRecipe",
}

local OTHER_RECIPE_FIELDS = {
    "_ArmorRecipe",
    "_ArmorSpUpgradeRecipe",
    "_RodInsectRecipeData",
    "_OtomoEquipRecipe",
    "_AmuletRecipe",
}

local function info(message) log.info(PREFIX .. tostring(message)) end
local function err(message)
    ZennyCrafting.last_error = tostring(message)
    log.error(PREFIX .. tostring(message))
end

local function quiet(fn)
    local ok, value = pcall(fn)
    if not ok then return nil end
    return value
end

local function field(obj, name)
    if obj == nil then return nil end
    return quiet(function() return obj:get_field(name) end)
end

local function object_key(obj)
    if obj == nil then return nil end
    local address = quiet(function() return obj:get_address() end)
    return address ~= nil and tostring(address) or tostring(obj)
end

local function scalar(value, depth)
    if value == nil or depth > 3 then return nil end
    if type(value) == "number" then return value end
    if type(value) == "string" then return tonumber(value) end
    -- System.Int32 values returned from SystemArray:get_element() are boxed
    -- REManagedObjects. REFramework itself creates Int32 boxes by writing
    -- System.Int32.mValue, with m_value as a compatibility fallback.
    for _, name in ipairs({"_Value", "Value", "value__", "mValue", "m_value"}) do
        local nested = quiet(function() return value:get_field(name) end)
        if nested ~= nil then
            local result = scalar(nested, depth + 1)
            if result ~= nil then return result end
        end
    end
    return nil
end

local function array_size(values)
    return tonumber(quiet(function() return values:get_size() end))
end

local function array_element(values, index)
    -- RE-Editor's generated MHWS REF scripts access managed arrays directly
    -- (entry._ItemNum[i]). Prefer that exact REFramework path: get_element()
    -- can return a boxed ValueType for primitive arrays, which our old scalar
    -- reader interpreted as nil and produced the false "rows=0" success.
    local value = quiet(function() return values[index] end)
    if value ~= nil then return value end
    return quiet(function() return values:get_element(index) end)
end

local function array_set_int(values, index, value)
    local routes = {
        -- Match Synthlight/RE-Editor No Crafting Requirements first.
        function() values[index] = value end,
        function() values:call("Set", index, value) end,
        function() values:call("SetValue(System.Object, System.Int32)", value, index) end,
    }
    local errors = {}
    for _, route in ipairs(routes) do
        local ok, detail = pcall(route)
        if ok then return true end
        errors[#errors + 1] = tostring(detail)
    end
    return false, table.concat(errors, " | ")
end

local function values_from_holder(holder)
    return field(holder, "_Values")
        or quiet(function() return holder:call("get_Values()") end)
        or quiet(function() return holder:call("get_Values") end)
end

local function recipe_entries(equip_datas)
    local result = {}
    local function add_holder(label, holder)
        local values = values_from_holder(holder)
        local count = array_size(values)
        if values == nil or count == nil then return end
        result[#result + 1] = {label = label, values = values, count = count}
    end

    for _, field_name in ipairs(OTHER_RECIPE_FIELDS) do
        add_holder(field_name, field(equip_datas, field_name))
    end
    for _, field_name in ipairs(WEAPON_RECIPE_FIELDS) do
        add_holder(field_name, field(equip_datas, field_name))
    end
    return result
end

local function resolve_runtime()
    local manager = quiet(function()
        return sdk.get_managed_singleton("app.VariousDataManager")
    end)
    if manager == nil then return nil, nil, "VariousDataManager unavailable" end

    local setting = quiet(function() return manager:call("get_Setting()") end)
        or quiet(function() return manager:call("get_Setting") end)
        or field(manager, "_Setting")
    local equip_datas = setting and field(setting, "_EquipDatas") or nil
    if equip_datas == nil then
        return manager, nil, "_EquipDatas unavailable"
    end
    return manager, equip_datas, nil
end

local function recipe_key(label, entry, index)
    return tostring(label) .. ":" .. tostring(object_key(entry) or index)
end

local function snapshot_and_zero(label, entry, index)
    local quantities = field(entry, "_ItemNum")
    local count = array_size(quantities)
    if quantities == nil or count == nil then
        return 0, false, tostring(label) .. " row=" .. tostring(index) .. " _ItemNum unavailable", 0
    end

    local key = recipe_key(label, entry, index)
    local original = ZennyCrafting.originals[key]
    if original == nil then
        original = {entry = entry, values = {}}
        for i = 0, count - 1 do
            local before = scalar(array_element(quantities, i), 0)
            if before == nil then
                return 0, false, string.format(
                    "%s row=%s slot=%d primitive read failed",
                    tostring(label), tostring(index), i
                ), count
            end
            original.values[i + 1] = before
        end
        ZennyCrafting.originals[key] = original
    end

    local changed = 0
    for i = 0, count - 1 do
        local before = original.values[i + 1]
        if before ~= 0 then
            local ok, detail = array_set_int(quantities, i, 0)
            if not ok then
                return changed, false, string.format(
                    "%s row=%s slot=%d write failed: %s",
                    tostring(label), tostring(index), i, tostring(detail)
                ), count
            end
            local after = scalar(array_element(quantities, i), 0)
            if after ~= 0 then
                return changed, false, string.format(
                    "%s row=%s slot=%d post-write verify failed value=%s",
                    tostring(label), tostring(index), i, tostring(after)
                ), count
            end
            changed = changed + 1
        end
    end

    if changed > 0 then
        quiet(function() entry:call("onLoad()") end)
        quiet(function() entry:call("onLoad") end)
    end
    return changed, true, nil, count
end

local function restore_all()
    if next(ZennyCrafting.originals) == nil then
        ZennyCrafting.applied = false
        ZennyCrafting.manager_key = nil
        return true
    end

    local rows = 0
    local failures = {}
    for key, original in pairs(ZennyCrafting.originals) do
        local entry = original.entry
        local quantities = field(entry, "_ItemNum")
        local count = array_size(quantities)
        if entry ~= nil and quantities ~= nil and count ~= nil then
            local row_ok = true
            for i, value in ipairs(original.values) do
                if i <= count then
                    local ok, detail = array_set_int(quantities, i - 1, value)
                    if not ok then
                        row_ok = false
                        failures[#failures + 1] = tostring(key) .. "=" .. tostring(detail)
                        break
                    end
                end
            end
            if row_ok then
                quiet(function() entry:call("onLoad()") end)
                quiet(function() entry:call("onLoad") end)
                rows = rows + 1
            end
        end
    end

    ZennyCrafting.originals = {}
    ZennyCrafting.applied = false
    ZennyCrafting.manager_key = nil
    ZennyCrafting.restored_rows = ZennyCrafting.restored_rows + rows
    if #failures > 0 then
        err("ZENNY_ONLY_RESTORE_PARTIAL failures=" .. table.concat(failures, " | "))
        return false
    end
    info("ZENNY_ONLY_RESTORED rows=" .. tostring(rows))
    return true
end

local function apply_runtime()
    ZennyCrafting.apply_attempts = ZennyCrafting.apply_attempts + 1
    local manager, equip_datas, resolve_error = resolve_runtime()
    if equip_datas == nil then
        ZennyCrafting.last_status = "waiting_runtime"
        return false, resolve_error
    end

    local key = object_key(manager)
    if ZennyCrafting.applied and ZennyCrafting.manager_key == key then
        return true
    end
    if ZennyCrafting.applied and ZennyCrafting.manager_key ~= key then
        restore_all()
    end

    local rows = 0
    local slots = 0
    local recipe_rows_seen = 0
    local quantity_slots_seen = 0
    local tables = recipe_entries(equip_datas)
    if #tables == 0 then
        ZennyCrafting.last_status = "waiting_recipe_tables"
        return false, "no Smithy recipe tables resolved"
    end

    local function patch_entry(table_info, index, entry)
        if entry == nil then return true end
        recipe_rows_seen = recipe_rows_seen + 1
        local changed, ok, detail, quantity_count =
            snapshot_and_zero(table_info.label, entry, index)
        quantity_slots_seen = quantity_slots_seen + (tonumber(quantity_count) or 0)
        if ok == false then return false, detail end
        if changed > 0 then
            rows = rows + 1
            slots = slots + changed
        end
        return true
    end

    for _, table_info in ipairs(tables) do
        -- This intentionally mirrors RE-Editor's generated REF script:
        --   for baseIndex, entry in pairs(..._Values) do
        --       entry._ItemNum[i] = 0
        --   end
        -- Keep an indexed fallback only for unusual REFramework array proxies.
        local visited = 0
        local pair_error = nil
        local pair_ok, pair_runtime_error = pcall(function()
            for index, entry in pairs(table_info.values) do
                visited = visited + 1
                local ok, detail = patch_entry(table_info, index, entry)
                if not ok then
                    pair_error = detail
                    break
                end
            end
        end)
        if not pair_ok then
            pair_error = tostring(pair_runtime_error)
        end
        if pair_error ~= nil then
            restore_all()
            return false, pair_error
        end

        if visited == 0 then
            for index = 0, table_info.count - 1 do
                local entry = array_element(table_info.values, index)
                local ok, detail = patch_entry(table_info, index, entry)
                if not ok then
                    restore_all()
                    return false, detail
                end
            end
        end
    end

    if recipe_rows_seen == 0 or quantity_slots_seen == 0 or slots == 0 then
        restore_all()
        ZennyCrafting.last_status = "patch_failed"
        return false, string.format(
            "recipe arrays resolved but no vanilla material quantities were patched (tables=%d recipe_rows=%d quantity_slots=%d changed_slots=%d)",
            #tables, recipe_rows_seen, quantity_slots_seen, slots
        )
    end

    ZennyCrafting.applied = true
    ZennyCrafting.manager_key = key
    ZennyCrafting.patched_rows = rows
    ZennyCrafting.patched_slots = slots
    ZennyCrafting.last_status = "active"
    ZennyCrafting.last_error = nil
    info(string.format(
        "ZENNY_ONLY_APPLIED tables=%d recipe_rows=%d quantity_slots=%d changed_rows=%d material_slots=%d zenny_unchanged=true unlock_flags_unchanged=true",
        #tables, recipe_rows_seen, quantity_slots_seen, rows, slots
    ))
    return true
end

local function desired_enabled()
    return ZennyCrafting.requested
        and ZennyCrafting.AP ~= nil
        and ZennyCrafting.AP.slot_connected == true
        and type(ZennyCrafting.AP.slot_data) == "table"
end

function ZennyCrafting.initialize(ap_core)
    ZennyCrafting.AP = ap_core
    ap_core.add_slot_connected_handler(function(slot_data)
        ZennyCrafting.requested = type(slot_data) == "table"
            and slot_data.zenny_only_crafting == true
        ZennyCrafting.last_status = ZennyCrafting.requested and "armed" or "disabled"
        info("ZENNY_ONLY_CONFIG enabled=" .. tostring(ZennyCrafting.requested)
            .. " runtime_only=true zenny_unchanged=true unlock_flags_unchanged=true")
    end)
end

function ZennyCrafting.update()
    if desired_enabled() then
        if not ZennyCrafting.applied then
            local ok, detail = apply_runtime()
            if not ok and detail ~= nil and ZennyCrafting.apply_attempts % 300 == 1 then
                info("ZENNY_ONLY_WAIT reason=" .. tostring(detail))
            end
        else
            local manager = quiet(function()
                return sdk.get_managed_singleton("app.VariousDataManager")
            end)
            if manager ~= nil and object_key(manager) ~= ZennyCrafting.manager_key then
                ZennyCrafting.applied = false
            end
        end
    elseif ZennyCrafting.applied or next(ZennyCrafting.originals) ~= nil then
        restore_all()
        ZennyCrafting.last_status = "disabled"
    end
end

function ZennyCrafting.shutdown()
    restore_all()
end

function ZennyCrafting.draw_ui()
    imgui.text("Zenny-only crafting: " .. tostring(ZennyCrafting.last_status))
    imgui.text(string.format(
        "Recipe patch: rows=%d material slots=%d restored=%d",
        ZennyCrafting.patched_rows, ZennyCrafting.patched_slots, ZennyCrafting.restored_rows
    ))
    imgui.text("Zenny costs + vanilla unlock flags remain unchanged")
    if ZennyCrafting.last_error ~= nil then
        imgui.text("Zenny-only error: " .. tostring(ZennyCrafting.last_error))
    end
end

return ZennyCrafting
