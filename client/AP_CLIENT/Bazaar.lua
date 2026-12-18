-- Monster Hunter Wilds Archipelago - optional Bazaar expansion
--
-- Runtime implementation mirrors the data semantics of the public Wilds
-- Shop Tweaks v1.11 at the same native boundary:
--   ItemShopData.Values + ItemData metadata.
--
-- Critical lifecycle detail: the expanded serialized _Values array is installed
-- BEFORE ItemShopData.onLoad(). Wilds then builds its own shop caches from the
-- AP-filtered table exactly as it would for a loose-file ItemShopData mod.
--
-- The selected AP mode is persisted locally because slot_data normally arrives
-- after static UserData initialization. Changing seeds/options can therefore
-- require one game restart; the module reports this explicitly and otherwise
-- fails open to the vanilla Bazaar.

local SHOP_TWEAKS_VERSION = "1.11"
local SHOP_TWEAKS_SOURCE = "Synthlight/RE-Editor RE-Editor/Mods/MHWS/ShopTweaks.cs"

local Bazaar = {
    AP = nil,
    requested_mode = 0,
    mode = 0,
    mode_name = "off",
    item_shop = nil,
    item_data = nil,
    replacement_values = nil,
    array_write_route = nil,
    apply_failures = 0,
    applied = false,
    mutating = false,
    pending_shop = nil,
    pending_shop_source = nil,
    patched_instances = {},
    seen_instances = {},
    instance_hooks = {},
    applied_count = 0,
    frame = 0,
    last_error = nil,
    hooks = {},
    live_shop_key = nil,
    live_item_key = nil,
    menu_guard_installed = false,
    bootstrap_mode = 0,
    bootstrap_loaded = false,
    bootstrap_mismatch = false,
    preload_hook_installed = false,
    preload_applied = false,
    preload_mode = 0,
    preload_failures = 0,
    preloaded_instances = {},
    restart_required = false,
    preload_missed = false,
    live_ungate_applied = false,
    live_ungate_rows = 0,
    live_ungate_instances = {},
    item_id_domains = nil,
    buy_mode_hook_installed = false,
    buy_mode_instances = {},
    buy_mode_attempts = 0,
    buy_mode_failures = 0,
    shop_build_hook_installed = false,
    store_list_hook_installed = false,
    item_valid_hook_installed = false,
    store_list_setup_count = 0,
    store_list_last_count = nil,
    store_list_last_sample = {},
    added_runtime_ids = {},
    item_valid_seen = 0,
    item_valid_forced = 0,
    item_valid_original_false = 0,
    store_mode_context = nil,
    final_list_injections = 0,
    final_list_failures = 0,
    final_list_added = 0,
    final_list_last_count = nil,
    static_shop_detected = false,
    static_shop_rows = nil,
    static_shop_key = nil,
    static_shop_source = nil,
    static_shop_logged = {},
    static_shop_expected_rows = nil,
    static_shop_mismatch = false,
    dev_override_mode = nil,
    startup_mode = 0,
    seed_mode = 0,
}

local PREFIX = "[MHWildsAP Bazaar] "
local RETRY_FRAMES = 300
local BOOTSTRAP_FILE = "MHWildsAP_bazaar_bootstrap.json"
local DEV_OVERRIDE_FILE = "MHWildsAP_bazaar_dev_override.json"
-- Current v1.041 / Shop Tweaks v1.11 vanilla ItemShopData baseline, confirmed
-- by the live TDB81 traces. Counts above this before any AP mutation indicate
-- a boot-loaded loose ItemShopData replacement (e.g. official Shop Tweaks).
local VANILLA_SHOP_ROWS = 26

local MODE_NAME = {
    [0] = "off",
    [1] = "on",
}

local MODE_EXPECTED_ROWS = {
    [0] = 26,
    [1] = 292,
}

-- All historical enabled modes, including old bootstrap files, migrate to ON.
local function normalize_mode(value)
    if value == true then return 1 end
    if value == false or value == nil then return 0 end
    local n = tonumber(value)
    if n == 0 then return 0 end
    if n == 1 or n == 2 or n == 3 or n == 4 then return 1 end
    return nil
end

-- Exact RC1 fixed-ID allowlist; kept in sync with the Python generator by CI.
-- Runtime diagnostic fallback must never reintroduce excluded hunt materials.
local ON_FIXED = {
    [2]=true, [3]=true, [4]=true, [5]=true, [6]=true, [7]=true, [8]=true, [9]=true,
    [10]=true, [11]=true, [12]=true, [13]=true, [14]=true, [15]=true, [16]=true, [19]=true,
    [20]=true, [26]=true, [27]=true, [28]=true, [29]=true, [30]=true, [31]=true, [32]=true,
    [41]=true, [42]=true, [43]=true, [44]=true, [45]=true, [46]=true, [47]=true, [48]=true,
    [49]=true, [50]=true, [51]=true, [53]=true, [54]=true, [55]=true, [56]=true, [57]=true,
    [58]=true, [59]=true, [62]=true, [66]=true, [67]=true, [70]=true, [72]=true, [73]=true,
    [74]=true, [75]=true, [76]=true, [77]=true, [99]=true, [101]=true, [113]=true, [114]=true,
    [115]=true, [116]=true, [117]=true, [118]=true, [119]=true, [125]=true, [126]=true, [127]=true,
    [128]=true, [129]=true, [130]=true, [131]=true, [145]=true, [146]=true, [147]=true, [148]=true,
    [151]=true, [152]=true, [153]=true, [154]=true, [163]=true, [164]=true, [165]=true, [166]=true,
    [167]=true, [168]=true, [169]=true, [170]=true, [171]=true, [172]=true, [173]=true, [174]=true,
    [175]=true, [176]=true, [177]=true, [178]=true, [179]=true, [180]=true, [181]=true, [186]=true,
    [196]=true, [197]=true, [208]=true, [211]=true, [212]=true, [213]=true, [214]=true, [215]=true,
    [216]=true, [217]=true, [218]=true, [219]=true, [220]=true, [221]=true, [222]=true, [223]=true,
    [224]=true, [225]=true, [226]=true, [227]=true, [228]=true, [229]=true, [230]=true, [231]=true,
    [232]=true, [233]=true, [234]=true, [235]=true, [236]=true, [237]=true, [238]=true, [239]=true,
    [240]=true, [241]=true, [242]=true, [243]=true, [244]=true, [245]=true, [246]=true, [247]=true,
    [248]=true, [249]=true, [250]=true, [251]=true, [252]=true, [253]=true, [254]=true, [255]=true,
    [256]=true, [257]=true, [258]=true, [259]=true, [260]=true, [261]=true, [262]=true, [263]=true,
    [264]=true, [265]=true, [266]=true, [267]=true, [268]=true, [269]=true, [270]=true, [271]=true,
    [272]=true, [281]=true, [282]=true, [290]=true, [291]=true, [413]=true, [414]=true, [415]=true,
    [416]=true, [417]=true, [439]=true, [457]=true, [472]=true, [473]=true, [474]=true, [477]=true,
    [478]=true, [535]=true, [578]=true, [579]=true, [580]=true, [581]=true, [582]=true, [583]=true,
    [586]=true, [587]=true, [588]=true, [589]=true, [609]=true, [610]=true, [611]=true, [612]=true,
    [613]=true, [614]=true, [615]=true, [616]=true, [618]=true, [622]=true, [623]=true, [624]=true,
    [625]=true, [631]=true, [632]=true, [633]=true, [634]=true, [635]=true, [636]=true, [637]=true,
    [638]=true, [639]=true, [640]=true, [641]=true, [642]=true, [643]=true, [644]=true, [645]=true,
    [646]=true, [647]=true, [648]=true, [649]=true, [650]=true, [651]=true, [652]=true, [653]=true,
    [654]=true, [662]=true, [663]=true, [666]=true, [667]=true, [668]=true, [669]=true, [683]=true,
    [684]=true, [685]=true, [698]=true, [708]=true, [763]=true, [764]=true, [765]=true, [766]=true,
    [767]=true, [768]=true, [769]=true, [770]=true, [771]=true, [772]=true, [774]=true, [775]=true,
    [776]=true, [778]=true, [779]=true, [780]=true, [781]=true, [785]=true, [786]=true, [787]=true,
    [788]=true, [789]=true, [790]=true, [791]=true, [792]=true, [794]=true, [795]=true, [796]=true,
    [797]=true, [798]=true, [799]=true, [800]=true, [801]=true, [802]=true, [803]=true, [804]=true,
    [805]=true, [806]=true, [807]=true, [808]=true, [809]=true, [810]=true, [811]=true, [820]=true,
    [821]=true, [824]=true, [825]=true, [827]=true, [828]=true, [829]=true, [830]=true, [832]=true,
    [833]=true, [834]=true, [836]=true, [837]=true,
}

-- Matches known-bad/non-standard inventory entries excluded by the established
-- Wilds Shop Tweaks implementation. Normal ammo/coatings/pods in this list can
-- corrupt or duplicate special inventory state when sold through the item shop.
local BLACKLIST = {
    -- Shop Tweaks v1.11 blacklist, translated to ItemDef.ID_Fixed values.
    [17]=true,  -- Stone
    [38]=true,[39]=true,[40]=true, -- Normal/Pierce/Spread ammo
    [52]=true,[69]=true,[278]=true,[71]=true,[155]=true,[183]=true,
    [188]=true,[189]=true,[190]=true,[191]=true,[192]=true,
    [285]=true,[286]=true,[287]=true,[288]=true,[289]=true,
    [467]=true,[468]=true,[469]=true,[475]=true,
    [813]=true,[814]=true,[815]=true,
    [676]=true,[677]=true,[678]=true,[679]=true,[680]=true,[681]=true,[682]=true,
    [630]=true,[838]=true,
    [184]=true, -- Para Pod: excluded separately by Shop Tweaks GetMode().
}

-- Shop Tweaks treats named meal vouchers as INGREDIENTS even though their
-- AddIcon does not identify them as normal cooking ingredients.
local MEAL_VOUCHER_FIXED = {
    [646]=true, -- Pick-a-meal Voucher
    [808]=true, -- Kunafa Meal Voucher
    [809]=true, -- Azuz Meal Voucher
    [810]=true, -- Sild Meal Voucher
    [811]=true, -- Suja Meal Voucher
}


-- Shop Tweaks v1.11 also requires a valid English item name and rejects
-- DataHelper.ITEM_NAME_LOOKUP entries equal to "#Rejected#". The public
-- MHWS asset currently contains exactly these six fixed IDs.
local REJECTED_NAME_FIXED = {
    [100]=true,
    [280]=true,
    [283]=true,
    [284]=true,
    [476]=true,
    [690]=true,
}

-- AP-specific safety/cleanliness deviation from Shop Tweaks v1.11.
-- These are quest-supply items returned by Wilds after quest completion, so
-- making them permanently purchasable adds no useful progression value.
local QUEST_SUPPLY_FIXED = {
    [120]=true, [121]=true, [122]=true, [123]=true, [124]=true,
    [198]=true, [199]=true, [200]=true, [201]=true, [202]=true,
    [203]=true, [204]=true, [205]=true, [206]=true, [207]=true,
    [209]=true, [210]=true, [458]=true,
}

local function catalog_item_allowed(fixed_item_id)
    fixed_item_id = tonumber(fixed_item_id)
    return fixed_item_id ~= nil
        and fixed_item_id > 0
        and BLACKLIST[fixed_item_id] ~= true
        and REJECTED_NAME_FIXED[fixed_item_id] ~= true
        and QUEST_SUPPLY_FIXED[fixed_item_id] ~= true
        and ON_FIXED[fixed_item_id] == true
end

local function info(message) log.info(PREFIX .. tostring(message)) end
local function err(message)
    Bazaar.last_error = tostring(message)
    log.error(PREFIX .. tostring(message))
end

local function load_bootstrap_mode()
    local ok, data = pcall(function() return json.load_file(BOOTSTRAP_FILE) end)
    if not ok then data = nil end
    local mode = normalize_mode(type(data) == "table" and data.mode or 0) or 0
    Bazaar.bootstrap_mode = mode
    Bazaar.bootstrap_loaded = type(data) == "table"
    info("BAZAAR_BOOTSTRAP_LOAD file=" .. BOOTSTRAP_FILE
        .. " found=" .. tostring(Bazaar.bootstrap_loaded)
        .. " mode=" .. tostring(MODE_NAME[mode] or "off"))
    return mode
end

local function load_dev_override_mode()
    local ok, data = pcall(function() return json.load_file(DEV_OVERRIDE_FILE) end)
    if not ok or type(data) ~= "table" then
        Bazaar.dev_override_mode = nil
        return nil
    end

    local mode = normalize_mode(data.mode)
    if mode == nil then
        Bazaar.dev_override_mode = nil
        info("BAZAAR_DEV_OVERRIDE_IGNORED file=" .. DEV_OVERRIDE_FILE .. " reason=invalid_mode")
        return nil
    end

    Bazaar.dev_override_mode = mode
    info("BAZAAR_DEV_OVERRIDE_LOAD file=" .. DEV_OVERRIDE_FILE
        .. " mode=" .. tostring(MODE_NAME[mode])
        .. " expected_rows=" .. tostring(MODE_EXPECTED_ROWS[mode]))
    return mode
end

local function save_bootstrap_mode(mode)
    mode = tonumber(mode) or 0
    local ok, write_error = pcall(function()
        json.dump_file(BOOTSTRAP_FILE, { mode = mode, mode_name = MODE_NAME[mode] or "off" }, 2)
    end)
    if ok then
        Bazaar.bootstrap_mode = mode
        Bazaar.bootstrap_loaded = true
        info("BAZAAR_BOOTSTRAP_SAVE file=" .. BOOTSTRAP_FILE
            .. " mode=" .. tostring(MODE_NAME[mode] or "off"))
        return true
    end
    err("BAZAAR_BOOTSTRAP_SAVE_FAILED error=" .. tostring(write_error))
    return false
end

local function quiet(fn)
    local ok, value = pcall(fn)
    if not ok then return nil end
    return value
end

local function scalar(value, depth)
    if value == nil or depth > 3 then return nil end
    if type(value) == "number" then return value end
    if type(value) == "boolean" then return value and 1 or 0 end
    for _, field_name in ipairs({"_Value", "Value", "value__"}) do
        local nested = quiet(function() return value:get_field(field_name) end)
        if nested ~= nil then
            local result = scalar(nested, depth + 1)
            if result ~= nil then return result end
        end
    end
    return tonumber(value)
end

local function enum_value(type_name, name)
    local td = sdk.find_type_definition(type_name)
    if td == nil then return nil end
    local field = quiet(function() return td:get_field(name) end)
    if field == nil then return nil end
    return scalar(quiet(function() return field:get_data(nil) end), 0)
end

local function each_reflection(collection, callback)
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
        for index = 0, count - 1 do
            local value = quiet(function() return collection:get_Item(index) end)
            if value ~= nil then callback(value) end
        end
        return true
    end
    return false
end

local function enum_name_values(type_name)
    local result = {}
    local td = sdk.find_type_definition(type_name)
    if td == nil then return result end

    each_reflection(quiet(function() return td:get_fields() end), function(enum_field)
        local name = quiet(function() return enum_field:get_name() end)
        local raw = quiet(function() return enum_field:get_data(nil) end)
        local value = scalar(raw, 0)
        if name ~= nil and value ~= nil then result[tostring(name)] = tonumber(value) end
    end)
    return result
end

local function item_id_domains()
    if Bazaar.item_id_domains ~= nil then return Bazaar.item_id_domains end

    -- RE-Editor's own DumpItemsForCE maps ItemDef.ID and ItemDef.ID_Fixed by
    -- identical enum member names. Do the same at runtime instead of reading
    -- post-onLoad _ItemId fields, which Wilds zeroes/consumes in live cData.
    local runtime = enum_name_values("app.ItemDef.ID")
    local fixed = enum_name_values("app.ItemDef.ID_Fixed")
    local domains = { by_runtime = {}, by_fixed = {}, by_name = {}, matched = 0 }

    for name, runtime_id in pairs(runtime) do
        local fixed_id = fixed[name]
        if fixed_id ~= nil then
            local pair = {
                name = name,
                runtime_id = tonumber(runtime_id),
                fixed_id = tonumber(fixed_id),
            }
            domains.by_name[name] = pair
            domains.by_runtime[pair.runtime_id] = pair
            domains.by_fixed[pair.fixed_id] = pair
            domains.matched = domains.matched + 1
        end
    end

    Bazaar.item_id_domains = domains
    local sample = domains.by_name["ITEM_0000"]
    info(string.format(
        "BAZAAR_ID_DOMAIN_MAP matched=%d sample_name=%s sample_runtime=%s sample_fixed=%s source=enum_name_pairing",
        domains.matched,
        tostring(sample and sample.name),
        tostring(sample and sample.runtime_id),
        tostring(sample and sample.fixed_id)
    ))
    return domains
end

local function call0(obj, names)
    if obj == nil then return nil end
    for _, name in ipairs(names) do
        local value = quiet(function() return obj:call(name) end)
        if value ~= nil then return value end
    end
    return nil
end

local function call1(obj, names, arg)
    if obj == nil then return nil end
    for _, name in ipairs(names) do
        local value = quiet(function() return obj:call(name, arg) end)
        if value ~= nil then return value end
    end
    return nil
end

local function field_or_method(obj, methods, fields)
    local value = call0(obj, methods)
    if value ~= nil then return scalar(value, 0) end
    for _, field in ipairs(fields) do
        value = quiet(function() return obj:get_field(field) end)
        if value ~= nil then return scalar(value, 0) end
    end
    return nil
end

local function data_num(obj)
    return tonumber(call0(obj, {"getDataNum()", "getDataNum"}))
end

local function follow(obj, fields)
    local current = obj
    for _, field in ipairs(fields) do
        if current == nil then return nil end
        current = quiet(function() return current:get_field(field) end)
    end
    return current
end

local function field(obj, name)
    if obj == nil then return nil end
    return quiet(function() return obj:get_field(name) end)
end

local function retain(obj)
    if obj ~= nil then quiet(function() obj:add_ref_permanent() end) end
    return obj
end

local function object_key(obj)
    if obj == nil then return nil end
    local address = quiet(function() return obj:get_address() end)
    return address ~= nil and tostring(address) or tostring(obj)
end

local function object_type_name(obj)
    if obj == nil then return nil end
    return quiet(function()
        local td = obj:get_type_definition()
        return td and td:get_full_name() or nil
    end)
end

local function observe_shop_instance(obj, source)
    if obj == nil or Bazaar.mode == 0 or Bazaar.mutating then return end

    -- These UserData accessors are inherited/shared by several table types.
    -- A hook installed from ItemShopData can therefore observe ItemData too.
    -- The live 0.0.55 trace caught exactly that: 782-row ItemData was mistaken
    -- for a second shop instance. Never switch the Bazaar target unless the
    -- runtime object itself is the exact ItemShopData type.
    local runtime_type = object_type_name(obj)
    if runtime_type ~= "app.user_data.ItemShopData" then
        local ignored_key = tostring(runtime_type) .. ":" .. tostring(source)
        if not Bazaar.seen_instances["ignored:" .. ignored_key] then
            Bazaar.seen_instances["ignored:" .. ignored_key] = true
            info(string.format(
                "BAZAAR_INSTANCE_IGNORED type=%s source=%s reason=not_ItemShopData",
                tostring(runtime_type), tostring(source)
            ))
        end
        return
    end

    local key = object_key(obj)
    if key == nil then return end

    if not Bazaar.seen_instances[key] then
        Bazaar.seen_instances[key] = true
        info(string.format(
            "BAZAAR_INSTANCE_SEEN address=%s type=%s source=%s tracked=%s patched=%s",
            tostring(key), tostring(runtime_type), tostring(source),
            tostring(obj == Bazaar.item_shop),
            tostring(Bazaar.patched_instances[key] == true)
        ))
    end

    if Bazaar.live_shop_key ~= nil and key ~= Bazaar.live_shop_key then
        if not Bazaar.seen_instances["nonlive:" .. key] then
            Bazaar.seen_instances["nonlive:" .. key] = true
            info(string.format(
                "BAZAAR_INSTANCE_IGNORED address=%s source=%s reason=not_live_manager_target live=%s",
                tostring(key), tostring(source), tostring(Bazaar.live_shop_key)
            ))
        end
        return
    end

    if Bazaar.patched_instances[key] == true then return end
    Bazaar.pending_shop = retain(obj)
    Bazaar.pending_shop_source = tostring(source)
end

local function try_load_parent(typename, path, fields)
    local parent = quiet(function() return sdk.create_userdata(typename, path) end)
    if parent == nil then return nil end

    -- Keep both the parent UserData and the nested data alive. The child is
    -- embedded in the parent asset and can otherwise become unsafe if REFramework
    -- releases the temporary create_userdata wrapper before the Bazaar opens.
    quiet(function() parent:add_ref_permanent() end)
    local child = follow(parent, fields)
    if child ~= nil then quiet(function() child:add_ref_permanent() end) end
    return child
end

local function resolve_live_manager()
    -- Wilds' Item Shop UI consumes the ItemShopData owned by VariousDataManager.
    -- Never keep an earlier create_userdata/onLoad copy once this singleton is
    -- available: live testing proved the UI reads the manager instance directly.
    local manager = quiet(function() return sdk.get_managed_singleton("app.VariousDataManager") end)
    if manager == nil then return false end

    local setting = call0(manager, {"get_Setting()", "get_Setting"})
        or field(manager, "_Setting")
    if setting == nil then return false end

    local item_setting = call0(setting, {"get_Item()", "get_Item"})
        or field(setting, "_ItemSetting")
    local live_item_data = call0(item_setting, {"get_ItemData()", "get_ItemData"})
        or field(item_setting, "_ItemData")

    local facility = field(setting, "_FacilitySetting")
    local live_item_shop = call0(facility, {"get_ItemShopData()", "get_ItemShopData"})
        or field(facility, "_ItemShopData")

    local item_rows = data_num(live_item_data)
    local shop_rows = data_num(live_item_shop)
    if item_rows == nil or shop_rows == nil then return false end

    local old_item_key = object_key(Bazaar.item_data)
    local new_item_key = object_key(live_item_data)
    if old_item_key ~= new_item_key then
        info(string.format(
            "BAZAAR_LIVE_TARGET_SWITCH kind=item_data old=%s new=%s rows=%s",
            tostring(old_item_key), tostring(new_item_key), tostring(item_rows)
        ))
    end
    Bazaar.item_data = retain(live_item_data)
    Bazaar.live_item_key = new_item_key

    local old_shop_key = object_key(Bazaar.item_shop)
    local new_shop_key = object_key(live_item_shop)
    if old_shop_key ~= new_shop_key then
        info(string.format(
            "BAZAAR_LIVE_TARGET_SWITCH kind=item_shop old=%s new=%s rows=%s",
            tostring(old_shop_key), tostring(new_shop_key), tostring(shop_rows)
        ))
    end
    Bazaar.item_shop = retain(live_item_shop)
    Bazaar.live_shop_key = new_shop_key
    Bazaar.applied = new_shop_key ~= nil and (
        Bazaar.patched_instances[new_shop_key] == true
        or (Bazaar.static_shop_detected and Bazaar.static_shop_key == new_shop_key)
    )

    info(string.format(
        "BAZAAR_RESOLVED source=VariousDataManager shop_address=%s shop_rows=%s item_address=%s item_rows=%s patched=%s",
        tostring(new_shop_key), tostring(shop_rows), tostring(new_item_key),
        tostring(item_rows), tostring(Bazaar.applied)
    ))
    return true
end

local function resolve_userdata()
    if resolve_live_manager() then return true end

    -- Fallback for unusual startup timing/builds where the singleton is not
    -- ready yet. Retried periodically by Bazaar.update().
    if Bazaar.item_shop == nil then
        Bazaar.item_shop = try_load_parent(
            "app.user_data.FacilitySetting",
            "GameDesign/Facility/FacilitySetting.user",
            {"_ItemShopData"}
        ) or try_load_parent(
            "via.UserData",
            "GameDesign/Facility/FacilitySetting.user",
            {"_ItemShopData"}
        )
    end

    if Bazaar.item_data == nil then
        Bazaar.item_data = try_load_parent(
            "app.user_data.VariousDataManagerSetting",
            "System/SystemSetting/VariousDataManagerSetting.user",
            {"_ItemSetting", "_ItemData"}
        ) or try_load_parent(
            "via.UserData",
            "System/SystemSetting/VariousDataManagerSetting.user",
            {"_ItemSetting", "_ItemData"}
        )
    end

    return data_num(Bazaar.item_shop) ~= nil and data_num(Bazaar.item_data) ~= nil
end

local function capture_from_parent(key, obj, fields, source)
    local child = follow(obj, fields)
    if data_num(child) == nil then return end
    quiet(function() child:add_ref_permanent() end)

    local child_key = object_key(child)
    if key == "shop" and Bazaar.live_shop_key ~= nil and child_key ~= Bazaar.live_shop_key then
        info(string.format(
            "BAZAAR_CAPTURE_IGNORED key=shop source=%s address=%s live_address=%s reason=non_live_parent_copy",
            tostring(source), tostring(child_key), tostring(Bazaar.live_shop_key)
        ))
        return
    end
    if key == "item" and Bazaar.live_item_key ~= nil and child_key ~= Bazaar.live_item_key then
        info(string.format(
            "BAZAAR_CAPTURE_IGNORED key=item source=%s address=%s live_address=%s reason=non_live_parent_copy",
            tostring(source), tostring(child_key), tostring(Bazaar.live_item_key)
        ))
        return
    end

    if key == "shop" then Bazaar.item_shop = child else Bazaar.item_data = child end
    info(string.format(
        "BAZAAR_CAPTURE key=%s source=%s address=%s rows=%s",
        key, source, tostring(child_key), tostring(data_num(child))
    ))
end

local function install_parent_hook(type_name, key, fields)
    local td = sdk.find_type_definition(type_name)
    local method = td and quiet(function() return td:get_method("onLoad()") end) or nil
    if method == nil then return false end
    local loading_obj = nil
    sdk.hook(method, function(args)
        loading_obj = quiet(function() return sdk.to_managed_object(args[2]) end)
        return sdk.PreHookResult.CALL_ORIGINAL
    end, function(retval)
        -- Capture after vanilla onLoad has populated the nested structures.
        -- Capturing in the pre-hook can see a valid parent with zero/uninitialized
        -- rows and makes the production retry path unnecessarily fragile.
        local obj = loading_obj
        loading_obj = nil
        if obj ~= nil then
            quiet(function() obj:add_ref_permanent() end)
            capture_from_parent(key, obj, fields, type_name .. ".onLoad/post")
        end
        return retval
    end)
    Bazaar.hooks[key] = true
    return true
end

local function install_item_shop_instance_hooks()
    local td = sdk.find_type_definition("app.user_data.ItemShopData")
    if td == nil then
        info("BAZAAR_INSTANCE_HOOKS_UNAVAILABLE type=app.user_data.ItemShopData")
        return false
    end

    local installed = 0
    for _, method_name in ipairs({
        "getDataByIndex(System.Int32)",
        "getDataByFixedId(System.Int32)",
        "getDataNum()",
        "get_Values()",
    }) do
        local method = quiet(function() return td:get_method(method_name) end)
        if method ~= nil then
            sdk.hook(method, function(args)
                local obj = quiet(function() return sdk.to_managed_object(args[2]) end)
                observe_shop_instance(obj, method_name)
                return sdk.PreHookResult.CALL_ORIGINAL
            end, nil)
            Bazaar.instance_hooks[method_name] = true
            installed = installed + 1
        end
    end

    local on_load = quiet(function() return td:get_method("onLoad()") end)
    if on_load ~= nil then
        local loading_obj = nil
        sdk.hook(on_load, function(args)
            loading_obj = quiet(function() return sdk.to_managed_object(args[2]) end)
            return sdk.PreHookResult.CALL_ORIGINAL
        end, function(retval)
            local obj = loading_obj
            loading_obj = nil
            observe_shop_instance(obj, "ItemShopData.onLoad/post")
            return retval
        end)
        Bazaar.instance_hooks["onLoad()"] = true
        installed = installed + 1
    end

    info("BAZAAR_INSTANCE_HOOKS_INSTALLED count=" .. tostring(installed))
    return installed > 0
end

local function type_constants()
    return {
        expendable = enum_value("app.ItemDef.TYPE", "EXPENDABLE"),
        point = enum_value("app.ItemDef.TYPE", "POINT"),
        material = enum_value("app.ItemDef.TYPE", "MATERIAL"),
        shell = enum_value("app.ItemDef.TYPE", "SHELL"),
        bottle = enum_value("app.ItemDef.TYPE", "BOTTLE"),
        ingredients = enum_value("app.IconDef.AddIcon", "INGREDIENTS"),
        story_invalid_fixed = enum_value("app.StoryPackageFlag.TYPE_Fixed", "INVALID") or -1,
    }
end

local function ungate_live_vanilla_rows(reason)
    if Bazaar.mode == 0 then return false end
    if not resolve_live_manager() then
        info("BAZAAR_LIVE_UNGATE_DEFERRED reason=" .. tostring(reason)
            .. " detail=live_manager_unavailable")
        return false
    end

    local shop = Bazaar.item_shop
    if object_type_name(shop) ~= "app.user_data.ItemShopData" then return false end
    local key = object_key(shop)
    if key == nil then return false end
    if Bazaar.live_ungate_instances[key] then
        Bazaar.live_ungate_applied = true
        return true
    end

    local invalid_fixed = enum_value("app.StoryPackageFlag.TYPE_Fixed", "INVALID") or -1
    local count = data_num(shop) or 0
    local changed = 0
    local gated_before = 0
    local errors = 0

    for index = 0, count - 1 do
        local row = call1(
            shop,
            {"getDataByIndex(System.Int32)", "getDataByIndex"},
            index
        )
        if row ~= nil and object_type_name(row) == "app.user_data.ItemShopData.cData" then
            local story_before = tonumber(scalar(field(row, "_StoryPackage"), 0))
            if story_before ~= nil and story_before ~= invalid_fixed then
                gated_before = gated_before + 1
                local ok, write_error = pcall(function()
                    -- Mirror Shop Tweaks' static-file behavior without touching
                    -- inventory/save state: remove only the per-row story gate.
                    row:set_field("_StoryPackage", invalid_fixed)
                    row:call("onLoad()")
                end)
                if ok then
                    local story_after = tonumber(scalar(field(row, "_StoryPackage"), 0))
                    local runtime_after = tonumber(field_or_method(
                        row,
                        {"get_StoryPackage()", "get_StoryPackage"},
                        {"<StoryPackage>k__BackingField"}
                    ))
                    if story_after == invalid_fixed
                        and (runtime_after == nil or runtime_after == invalid_fixed) then
                        changed = changed + 1
                    else
                        errors = errors + 1
                    end
                else
                    errors = errors + 1
                    if errors <= 3 then
                        err("BAZAAR_LIVE_UNGATE_ROW_FAILED index=" .. tostring(index)
                            .. " error=" .. tostring(write_error))
                    end
                end
            end
        end
    end

    Bazaar.live_ungate_instances[key] = errors == 0
    Bazaar.live_ungate_applied = errors == 0
    Bazaar.live_ungate_rows = changed

    info(string.format(
        "BAZAAR_LIVE_UNGATE reason=%s address=%s rows=%d gated_before=%d changed=%d errors=%d save_write=false resize=false",
        tostring(reason), tostring(key), count, gated_before, changed, errors
    ))
    return errors == 0
end

local function candidate_mode(item, constants, fixed_item_id)
    return Bazaar.mode == 1 and ON_FIXED[tonumber(fixed_item_id)] == true
end

local function shop_values()
    return call0(Bazaar.item_shop, {"get_Values()", "get_Values", "getValues()", "getValues"})
end

local function detect_external_static_shop(reason)
    local shop = Bazaar.item_shop
    if shop == nil or object_type_name(shop) ~= "app.user_data.ItemShopData" then
        return false
    end

    local key = object_key(shop)
    local rows = data_num(shop)
    local expected = MODE_EXPECTED_ROWS[Bazaar.mode]
    if key == nil or rows == nil or expected == nil then return false end

    Bazaar.static_shop_rows = rows
    Bazaar.static_shop_expected_rows = expected

    -- AP's own late replacement is explicitly marked, so never mistake it for
    -- a boot-loaded loose asset.
    if Bazaar.patched_instances[key] == true then return false end

    if rows ~= expected then
        if rows > VANILLA_SHOP_ROWS or Bazaar.mode ~= 0 then
            Bazaar.static_shop_detected = false
            Bazaar.static_shop_mismatch = true
            Bazaar.static_shop_key = key
            Bazaar.static_shop_source = "mismatched_loose_ItemShopData"
            Bazaar.restart_required = true
            local mismatch_key = "mismatch:" .. key .. ":" .. tostring(rows) .. ":" .. tostring(expected)
            if not Bazaar.static_shop_logged[mismatch_key] then
                Bazaar.static_shop_logged[mismatch_key] = true
                info(string.format(
                    "BAZAAR_STATIC_SHOP_MISMATCH address=%s rows=%d expected_rows=%d requested_mode=%s reason=%s runtime_mutation_blocked=true restart_required=true",
                    tostring(key), rows, expected, tostring(Bazaar.mode_name), tostring(reason)
                ))
            end
        end
        return false
    end

    Bazaar.static_shop_mismatch = false
    if Bazaar.mode == 0 then
        -- Vanilla 26-row table is exactly what off expects, but it is not an
        -- expanded static AP shop.
        return false
    end

    Bazaar.static_shop_detected = true
    Bazaar.static_shop_key = key
    Bazaar.static_shop_source = "external_loose_ItemShopData"
    Bazaar.applied = true
    Bazaar.applied_count = math.max(0, rows - VANILLA_SHOP_ROWS)
    Bazaar.preload_missed = false
    Bazaar.restart_required = false

    local log_key = key .. ":" .. tostring(rows)
    if not Bazaar.static_shop_logged[log_key] then
        Bazaar.static_shop_logged[log_key] = true
        info(string.format(
            "BAZAAR_STATIC_SHOP_DETECTED source=external_loose_ItemShopData address=%s rows=%d expected_rows=%d vanilla_baseline=%d additions=%d requested_mode=%s reason=%s runtime_resize=false",
            tostring(key), rows, expected, VANILLA_SHOP_ROWS, math.max(0, rows - VANILLA_SHOP_ROWS),
            tostring(Bazaar.mode_name), tostring(reason)
        ))
    end
    return true
end

local function row_runtime_item_id(row)
    return tonumber(field_or_method(
        row,
        {"get_ItemId()", "get_ItemId"},
        {"<ItemId>k__BackingField"}
    ))
end

local function existing_shop_ids(domains)
    local result = {}
    local count = data_num(Bazaar.item_shop) or 0
    for index = 0, count - 1 do
        local row = call1(Bazaar.item_shop, {"getDataByIndex(System.Int32)", "getDataByIndex"}, index)
        local runtime_id = row and row_runtime_item_id(row) or nil
        local pair = runtime_id and domains.by_runtime[runtime_id] or nil
        if pair ~= nil then result[pair.fixed_id] = true end
    end
    return result
end

local function item_catalog_metadata(domains)
    domains = domains or item_id_domains()
    local result = { by_fixed = {}, by_runtime = {} }
    local count = data_num(Bazaar.item_data) or 0

    for index = 0, count - 1 do
        local item = call1(Bazaar.item_data, {"getDataByIndex(System.Int32)", "getDataByIndex"}, index)
        if item ~= nil then
            local runtime_id = tonumber(field_or_method(
                item, {"get_ItemId()", "get_ItemId"}, {"<ItemId>k__BackingField"}
            ))
            local pair = runtime_id and domains.by_runtime[runtime_id] or nil
            if pair ~= nil then
                local sort_id = field_or_method(
                    item, {"get_SortId()", "get_SortId"}, {"_SortId", "<SortId>k__BackingField"}
                )
                local meta = {
                    enum_name = pair.name,
                    fixed_id = pair.fixed_id,
                    runtime_id = pair.runtime_id,
                    sort_id = tonumber(sort_id) or 2147483647,
                    item = item,
                }
                result.by_fixed[pair.fixed_id] = meta
                result.by_runtime[pair.runtime_id] = meta
            end
        end
    end
    return result
end

local function set_row_runtime_item_id(row, runtime_item_id)
    if row == nil or runtime_item_id == nil then return false, "row/runtime nil" end

    local routes = {
        {
            name = "setter",
            fn = function() row:call("set_ItemId(app.ItemDef.ID)", runtime_item_id) end,
        },
        {
            name = "backing_field",
            fn = function() row:set_field("<ItemId>k__BackingField", runtime_item_id) end,
        },
    }
    local errors = {}
    for _, route in ipairs(routes) do
        local ok, route_error = pcall(route.fn)
        local after = ok and tonumber(field_or_method(
            row, {"get_ItemId()", "get_ItemId"}, {"<ItemId>k__BackingField"}
        )) or nil
        if ok and after == tonumber(runtime_item_id) then
            return true, route.name
        end
        errors[#errors + 1] = route.name .. "=" .. tostring(route_error or after)
    end
    return false, table.concat(errors, " | ")
end

local function create_shop_row(index, fixed_item_id, runtime_item_id, story_invalid_fixed)
    local entry = quiet(function()
        return sdk.create_instance("app.user_data.ItemShopData.cData", true)
    end)
    if entry == nil then return nil, "create_instance returned nil" end
    if fixed_item_id == nil then return nil, "ItemDef.ID_Fixed unavailable" end

    quiet(function() entry:call(".ctor(System.Int32)", index) end)
    local ok, write_error = pcall(function()
        entry:set_field("_Index", index)

        -- Match the public Shop Tweaks implementation exactly: write the
        -- serialized fixed fields and let cData.onLoad() derive its runtime
        -- backing enums. Never overwrite that derived ItemId with a value from
        -- a different enum domain.
        entry:set_field("_ItemId", fixed_item_id)
        entry:set_field("_StoryPackage", story_invalid_fixed)
        entry:set_field("_IsSaleTarget", true)
        entry:call("onLoad()")

        -- ItemShopData.cData.onLoad() does not reliably reconstruct ItemId for
        -- runtime-created rows on the current Wilds build. ItemData is the
        -- authoritative fixed->runtime mapping, so explicitly install the
        -- matching runtime enum after loading the serialized fields.
        if runtime_item_id ~= nil then
            local set_ok, set_route = set_row_runtime_item_id(entry, runtime_item_id)
            if not set_ok then
                error("runtime ItemId write failed: " .. tostring(set_route))
            end
        end

        -- Wilds consumes/normalizes *_Fixed fields during onLoad on live cData.
        -- Re-serialize them afterwards so the row is ready for the parent
        -- ItemShopData cache rebuild as if it came from ItemShopData.user.3.
        entry:set_field("_Index", index)
        entry:set_field("_ItemId", fixed_item_id)
        entry:set_field("_StoryPackage", story_invalid_fixed)
        entry:set_field("_IsSaleTarget", true)
    end)
    if not ok then return nil, tostring(write_error) end

    local fixed_check = tonumber(scalar(field(entry, "_ItemId"), 0))
    local runtime_check = field_or_method(
        entry, {"get_ItemId()", "get_ItemId"}, {"<ItemId>k__BackingField"}
    )
    if fixed_check ~= tonumber(fixed_item_id) or runtime_check == nil
        or (runtime_item_id ~= nil and tonumber(runtime_check) ~= tonumber(runtime_item_id)) then
        return nil, string.format(
            "row verify failed fixed expected=%s got=%s runtime expected=%s got=%s",
            tostring(fixed_item_id), tostring(fixed_check),
            tostring(runtime_item_id), tostring(runtime_check)
        )
    end

    return entry, nil
end

local function array_size(values)
    return tonumber(quiet(function() return values:get_size() end))
end

local function array_element(values, index)
    return quiet(function() return values:get_element(index) end)
        or quiet(function() return values[index] end)
end

local function array_set(values, index, row)
    -- cData is a managed value-type payload. REFramework's Lua array assignment
    -- route goes through System.Array.SetValue first, which throws on this Wilds
    -- array. Other REFramework mods successfully use the array's native Set()
    -- method, so try that first and retain explicit fallbacks for build variance.
    local routes = {
        {
            name = "Set",
            fn = function() values:call("Set", index, row) end,
        },
        {
            name = "SetTyped",
            fn = function()
                values:call(
                    "Set(System.Int32, app.user_data.ItemShopData.cData)",
                    index,
                    row
                )
            end,
        },
        {
            name = "SetValue",
            fn = function()
                values:call("SetValue(System.Object, System.Int32)", row, index)
            end,
        },
        {
            name = "LuaIndex",
            fn = function() values[index] = row end,
        },
    }

    local errors = {}
    for _, route in ipairs(routes) do
        local ok, result = pcall(route.fn)
        if ok then
            if Bazaar.array_write_route ~= route.name then
                Bazaar.array_write_route = route.name
                info("BAZAAR_ARRAY_WRITE_ROUTE route=" .. tostring(route.name))
            end
            return true, route.name
        end
        errors[#errors + 1] = route.name .. "=" .. tostring(result)
    end
    return false, table.concat(errors, " | ")
end

local function report_apply_failure(message)
    Bazaar.apply_failures = Bazaar.apply_failures + 1
    Bazaar.last_error = tostring(message)
    if Bazaar.apply_failures <= 3 or Bazaar.apply_failures % 10 == 0 then
        log.error(PREFIX .. tostring(message)
            .. " retry=" .. tostring(Bazaar.apply_failures))
    end
end

local function verify_item_present(expected_row)
    if expected_row == nil then return true end
    local expected_runtime = field_or_method(
        expected_row,
        {"get_ItemId()", "get_ItemId"},
        {"<ItemId>k__BackingField"}
    )
    local expected_fixed = scalar(field(expected_row, "_ItemId"), 0)
    expected_runtime = tonumber(expected_runtime)
    expected_fixed = tonumber(expected_fixed)
    if expected_fixed == nil then return false end

    local count = data_num(Bazaar.item_shop) or 0
    for index = 0, count - 1 do
        local row = call1(
            Bazaar.item_shop,
            {"getDataByIndex(System.Int32)", "getDataByIndex"},
            index
        )
        local fixed_id = row and tonumber(scalar(field(row, "_ItemId"), 0)) or nil
        if fixed_id == expected_fixed then
            local runtime_id = row and field_or_method(
                row, {"get_ItemId()", "get_ItemId"}, {"<ItemId>k__BackingField"}
            ) or nil

            -- getDataNum/getDataByIndex can see a replaced _Values array even
            -- if the base UserData fixed-id lookup/cache was not rebuilt. The
            -- visible Bazaar behaving vanilla while Menu 81 reports 703 rows
            -- makes this distinction important: verify the secondary lookup too.
            local by_fixed = call1(
                Bazaar.item_shop,
                {"getDataByFixedId(System.Int32)", "getDataByFixedId"},
                expected_fixed
            )
            local lookup_fixed = by_fixed and tonumber(scalar(field(by_fixed, "_ItemId"), 0)) or nil
            local lookup_runtime = by_fixed and field_or_method(
                by_fixed, {"get_ItemId()", "get_ItemId"}, {"<ItemId>k__BackingField"}
            ) or nil
            local lookup_ok = lookup_fixed == expected_fixed

            info(string.format(
                "BAZAAR_VERIFY expected_runtime=%s expected_fixed=%s found_index=%d runtime_item=%s fixed_item=%s present=true fixed_lookup=%s lookup_runtime=%s lookup_fixed=%s",
                tostring(expected_runtime), tostring(expected_fixed), index,
                tostring(runtime_id), tostring(fixed_id), tostring(lookup_ok),
                tostring(lookup_runtime), tostring(lookup_fixed)
            ))
            return true
        end
    end

    info(string.format(
        "BAZAAR_VERIFY expected_runtime=%s expected_fixed=%s present=false rows=%d",
        tostring(expected_runtime), tostring(expected_fixed), count
    ))
    return false
end

local function replace_shop_values(values, additions, catalog_meta, story_invalid)
    local original_count = array_size(values)
    if original_count == nil then
        return false, "ItemShopData._Values is not an exposed SystemArray"
    end

    local rows = {}
    for index = 0, original_count - 1 do
        local row = array_element(values, index)
        if row == nil then
            return false, "could not copy original shop row " .. tostring(index)
        end
        rows[#rows + 1] = row
    end
    for _, row in ipairs(additions) do
        rows[#rows + 1] = row
    end

    -- This mirrors the established Shop Tweaks mod: sort the complete shop by
    -- ItemData.SortId and then re-index every cData row. Appending to a fixed
    -- runtime array without this step leaves the GUI's own indexed view stale.
    table.sort(rows, function(a, b)
        local a_fixed = tonumber(scalar(field(a, "_ItemId"), 0))
        local b_fixed = tonumber(scalar(field(b, "_ItemId"), 0))
        local a_meta = a_fixed and catalog_meta.by_fixed[a_fixed] or nil
        local b_meta = b_fixed and catalog_meta.by_fixed[b_fixed] or nil
        local a_sort = a_meta and a_meta.sort_id or 2147483647
        local b_sort = b_meta and b_meta.sort_id or 2147483647
        if a_sort == b_sort then
            return (a_fixed or 2147483647) < (b_fixed or 2147483647)
        end
        return a_sort < b_sort
    end)

    for index, row in ipairs(rows) do
        local zero_index = index - 1
        local ok_index, index_error = pcall(function()
            row:set_field("_Index", zero_index)
            if story_invalid ~= nil then
                -- Shop Tweaks removes story gating from every shop row.
                row:set_field("_StoryPackage", story_invalid)
                -- cData.onLoad rebuilds serialized enums, but runtime-created
                -- rows have proven sensitive to losing their derived ItemId.
                row:call("onLoad()")
            end

            local fixed_id = tonumber(scalar(field(row, "_ItemId"), 0))
            local meta = fixed_id and catalog_meta.by_fixed[fixed_id] or nil
            if meta ~= nil and meta.runtime_id ~= nil then
                local runtime_ok, runtime_route = set_row_runtime_item_id(row, meta.runtime_id)
                if not runtime_ok then
                    error("runtime ItemId reapply failed fixed=" .. tostring(fixed_id)
                        .. " error=" .. tostring(runtime_route))
                end
            end
        end)
        if not ok_index then
            return false, "reindex row " .. tostring(zero_index) .. " failed: " .. tostring(index_error)
        end
    end

    local total_count = #rows
    local new_values = quiet(function()
        return sdk.create_managed_array("app.user_data.ItemShopData.cData", total_count)
    end)
    if new_values == nil then
        return false, "sdk.create_managed_array returned nil"
    end

    for index, row in ipairs(rows) do
        local target = index - 1
        local ok_set, set_error = array_set(new_values, target, row)
        if not ok_set then
            return false, "write row " .. tostring(target) .. " failed: " .. tostring(set_error)
        end
    end

    local ok_replace, replace_error = pcall(function()
        Bazaar.item_shop:set_field("_Values", new_values)
    end)
    if not ok_replace then
        return false, "replace _Values failed: " .. tostring(replace_error)
    end

    Bazaar.replacement_values = retain(new_values)
    info(string.format(
        "BAZAAR_ARRAY_REPLACED original=%d added=%d total=%d sorted=true reindexed=true serialized_fixed=true runtime_ids_reapplied=true",
        original_count, #additions, total_count
    ))

    -- Our previous implementation stopped here. Live tracing proved Menu 81
    -- could see getDataNum()==701 while the visible shop remained vanilla.
    -- The public Shop Tweaks mod changes the asset before Wilds calls onLoad();
    -- reproduce that lifecycle after the live mutation so ItemShopData can
    -- rebuild its internal GUI/cache state from the expanded serialized rows.
    local ok_refresh, refresh_error = pcall(function()
        Bazaar.item_shop:call("onLoad()")
    end)
    if not ok_refresh then
        return false, "ItemShopData.onLoad cache rebuild failed: " .. tostring(refresh_error)
    end

    local refreshed_values = shop_values()
    local runtime_reapplied = 0
    if refreshed_values ~= nil then
        Bazaar.replacement_values = retain(refreshed_values)
        local refreshed_count = array_size(refreshed_values) or total_count
        for index = 0, refreshed_count - 1 do
            local row = array_element(refreshed_values, index)
            local fixed_id = row and tonumber(scalar(field(row, "_ItemId"), 0)) or nil
            local meta = fixed_id and catalog_meta.by_fixed[fixed_id] or nil
            if row ~= nil and meta ~= nil and meta.runtime_id ~= nil then
                local current_runtime = tonumber(field_or_method(
                    row, {"get_ItemId()", "get_ItemId"}, {"<ItemId>k__BackingField"}
                ))
                if current_runtime ~= tonumber(meta.runtime_id) then
                    local runtime_ok, runtime_route = set_row_runtime_item_id(row, meta.runtime_id)
                    if not runtime_ok then
                        return false, "post-parent runtime ItemId reapply failed fixed="
                            .. tostring(fixed_id) .. " error=" .. tostring(runtime_route)
                    end
                    runtime_reapplied = runtime_reapplied + 1
                end
            end
        end
    end

    info("BAZAAR_RUNTIME_IDS_REAPPLIED count=" .. tostring(runtime_reapplied)
        .. " phase=post_parent_onLoad")

    local runtime_count = data_num(Bazaar.item_shop)
    if runtime_count ~= total_count then
        return false, string.format(
            "post-onLoad count mismatch expected=%d runtime=%s",
            total_count, tostring(runtime_count)
        )
    end

    info(string.format(
        "BAZAAR_CACHE_REBUILT route=ItemShopData.onLoad rows=%d",
        total_count
    ))

    if #additions > 0 then
        local verify_row = nil
        for _, candidate in ipairs(additions) do
            local fixed_id = tonumber(scalar(field(candidate, "_ItemId"), 0))
            local meta = fixed_id and catalog_meta.by_fixed[fixed_id] or nil
            if meta ~= nil and meta.runtime_id ~= nil and tonumber(meta.runtime_id) > 0 then
                verify_row = candidate
                break
            end
        end
        verify_row = verify_row or additions[1]
        if not verify_item_present(verify_row) then
            return false, "replacement item not reachable after ItemShopData.onLoad"
        end
        local verify_fixed = tonumber(scalar(field(verify_row, "_ItemId"), 0))
        local verify_meta = verify_fixed and catalog_meta.by_fixed[verify_fixed] or nil
        info("BAZAAR_VERIFY_ADDED fixed=" .. tostring(verify_fixed)
            .. " expected_runtime=" .. tostring(verify_meta and verify_meta.runtime_id)
            .. " nonzero_sample=" .. tostring(verify_meta ~= nil and tonumber(verify_meta.runtime_id or 0) > 0))
    end
    return true, nil
end

local function ensure_preload_item_data()
    if data_num(Bazaar.item_data) ~= nil then return true end

    -- Resolve ItemData without requiring ItemShopData.getDataNum(); during the
    -- ItemShopData pre-onLoad hook the shop's runtime cache does not exist yet.
    local manager = quiet(function() return sdk.get_managed_singleton("app.VariousDataManager") end)
    local setting = manager and (
        call0(manager, {"get_Setting()", "get_Setting"})
        or field(manager, "_Setting")
    ) or nil
    local item_setting = setting and (
        call0(setting, {"get_Item()", "get_Item"})
        or field(setting, "_ItemSetting")
    ) or nil
    local live_item_data = item_setting and (
        call0(item_setting, {"get_ItemData()", "get_ItemData"})
        or field(item_setting, "_ItemData")
    ) or nil
    if data_num(live_item_data) ~= nil then
        Bazaar.item_data = retain(live_item_data)
        Bazaar.live_item_key = object_key(live_item_data)
        return true
    end

    Bazaar.item_data = try_load_parent(
        "app.user_data.VariousDataManagerSetting",
        "System/SystemSetting/VariousDataManagerSetting.user",
        {"_ItemSetting", "_ItemData"}
    ) or try_load_parent(
        "via.UserData",
        "System/SystemSetting/VariousDataManagerSetting.user",
        {"_ItemSetting", "_ItemData"}
    )
    return data_num(Bazaar.item_data) ~= nil
end

local function existing_fixed_ids_from_values(values, domains)
    domains = domains or item_id_domains()
    local existing = {}
    local count = array_size(values) or 0
    for index = 0, count - 1 do
        local row = array_element(values, index)
        local runtime_id = row and row_runtime_item_id(row) or nil
        local pair = runtime_id and domains.by_runtime[runtime_id] or nil

        -- Before ItemShopData.onLoad the serialized fixed field can still be
        -- populated, so keep it only as a fallback for that lifecycle.
        local fixed_id = pair and pair.fixed_id
            or (row and tonumber(scalar(field(row, "_ItemId"), 0)) or nil)
        if fixed_id ~= nil and fixed_id ~= 0 then existing[fixed_id] = true end
    end
    return existing
end

local function replace_shop_values_preload(shop, values, additions, catalog_meta, story_invalid)
    local original_count = array_size(values)
    if original_count == nil then
        return false, "ItemShopData._Values is not an exposed SystemArray"
    end

    local rows = {}
    for index = 0, original_count - 1 do
        local row = array_element(values, index)
        if row == nil then return false, "could not copy vanilla shop row " .. tostring(index) end
        rows[#rows + 1] = row
    end
    for _, row in ipairs(additions) do rows[#rows + 1] = row end

    table.sort(rows, function(a, b)
        local a_fixed = tonumber(scalar(field(a, "_ItemId"), 0))
        local b_fixed = tonumber(scalar(field(b, "_ItemId"), 0))
        local a_meta = a_fixed and catalog_meta.by_fixed[a_fixed] or nil
        local b_meta = b_fixed and catalog_meta.by_fixed[b_fixed] or nil
        local a_sort = a_meta and a_meta.sort_id or 2147483647
        local b_sort = b_meta and b_meta.sort_id or 2147483647
        if a_sort == b_sort then return (a_fixed or 2147483647) < (b_fixed or 2147483647) end
        return a_sort < b_sort
    end)

    for index, row in ipairs(rows) do
        local zero_index = index - 1
        local ok, row_error = pcall(function()
            row:set_field("_Index", zero_index)
            row:set_field("_StoryPackage", story_invalid)
        end)
        if not ok then
            return false, "preload row " .. tostring(zero_index) .. " failed: " .. tostring(row_error)
        end
    end

    local replacement = quiet(function()
        return sdk.create_managed_array("app.user_data.ItemShopData.cData", #rows)
    end)
    if replacement == nil then return false, "sdk.create_managed_array returned nil" end

    for index, row in ipairs(rows) do
        local ok, route = array_set(replacement, index - 1, row)
        if not ok then
            return false, "preload array write " .. tostring(index - 1) .. " failed: " .. tostring(route)
        end
    end

    local ok, replace_error = pcall(function() shop:set_field("_Values", replacement) end)
    if not ok then return false, "preload _Values replace failed: " .. tostring(replace_error) end

    Bazaar.replacement_values = retain(replacement)
    info(string.format(
        "BAZAAR_PRELOAD_ARRAY original=%d added=%d total=%d sorted=true reindexed=true story_gate=INVALID",
        original_count, #additions, #rows
    ))
    return true, #rows
end

local function preload_patch_item_shop(shop, source)
    if Bazaar.mode == 0 or shop == nil then return false end
    if object_type_name(shop) ~= "app.user_data.ItemShopData" then return false end

    local key = object_key(shop)
    if key == nil then return false end
    if Bazaar.preloaded_instances[key] == Bazaar.mode then
        Bazaar.preload_applied = true
        Bazaar.preload_mode = Bazaar.mode
        return true
    end

    if not ensure_preload_item_data() then
        Bazaar.preload_failures = Bazaar.preload_failures + 1
        err("BAZAAR_PRELOAD_FAILED source=" .. tostring(source) .. " reason=ItemData_unavailable")
        return false
    end

    local values = field(shop, "_Values")
        or call0(shop, {"get_Values()", "get_Values"})
    local original_count = array_size(values)
    if original_count == nil then
        Bazaar.preload_failures = Bazaar.preload_failures + 1
        err("BAZAAR_PRELOAD_FAILED source=" .. tostring(source) .. " reason=Values_unavailable")
        return false
    end

    Bazaar.item_shop = retain(shop)
    Bazaar.live_shop_key = key

    local constants = type_constants()
    if constants.expendable == nil or constants.material == nil or constants.point == nil then
        Bazaar.preload_failures = Bazaar.preload_failures + 1
        err("BAZAAR_PRELOAD_FAILED source=" .. tostring(source) .. " reason=ItemDef_TYPE_unavailable")
        return false
    end

    local domains = item_id_domains()
    local catalog_meta = item_catalog_metadata(domains)
    local existing = existing_fixed_ids_from_values(values, domains)
    local item_count = data_num(Bazaar.item_data) or 0
    local additions = {}
    local stats = { consumable = 0, material = 0, point = 0, ingredient = 0 }

    for index = 0, item_count - 1 do
        local item = call1(Bazaar.item_data, {"getDataByIndex(System.Int32)", "getDataByIndex"}, index)
        if item ~= nil then
            local runtime_id = tonumber(field_or_method(
                item, {"get_ItemId()", "get_ItemId"}, {"<ItemId>k__BackingField"}
            ))
            local pair = runtime_id and domains.by_runtime[runtime_id] or nil
            local fixed_id = pair and pair.fixed_id or nil
            local meta = fixed_id and catalog_meta.by_fixed[fixed_id] or nil
            -- Shop Tweaks v1.11 does not filter candidates on ItemData.MaxCount.
            -- MaxCount describes inventory/stack semantics and was excluding valid
            -- shop candidates from our runtime mirror.
            if catalog_item_allowed(fixed_id)
                and meta ~= nil
                and not existing[fixed_id]
                and candidate_mode(item, constants, fixed_id) then
                local entry, reason = create_shop_row(
                    original_count + #additions,
                    fixed_id,
                    meta.runtime_id,
                    constants.story_invalid_fixed
                )
                if entry ~= nil then
                    existing[fixed_id] = true
                    additions[#additions + 1] = entry

                    local item_type = field_or_method(
                        item, {"get_Type()", "get_Type"}, {"_Type", "<Type>k__BackingField"}
                    )
                    local add_icon = field_or_method(
                        item, {"get_AddIconType()", "get_AddIconType"},
                        {"_AddIconType", "<AddIconType>k__BackingField"}
                    )
                    if item_type == constants.expendable
                        or item_type == constants.shell or item_type == constants.bottle then
                        stats.consumable = stats.consumable + 1
                    elseif item_type == constants.point then
                        stats.point = stats.point + 1
                    elseif item_type == constants.material then
                        stats.material = stats.material + 1
                        if (constants.ingredients ~= nil and add_icon == constants.ingredients)
                            or MEAL_VOUCHER_FIXED[fixed_id] then
                            stats.ingredient = stats.ingredient + 1
                        end
                    end
                else
                    err("BAZAAR_PRELOAD_ROW_FAILED fixed_id=" .. tostring(fixed_id)
                        .. " error=" .. tostring(reason))
                end
            end
        end
    end

    local ok, result = replace_shop_values_preload(
        shop, values, additions, catalog_meta, constants.story_invalid_fixed
    )
    if not ok then
        Bazaar.preload_failures = Bazaar.preload_failures + 1
        err("BAZAAR_PRELOAD_FAILED source=" .. tostring(source) .. " error=" .. tostring(result))
        return false
    end

    Bazaar.preloaded_instances[key] = Bazaar.mode
    Bazaar.patched_instances[key] = true
    Bazaar.preload_applied = true
    Bazaar.preload_mode = Bazaar.mode
    Bazaar.restart_required = false
    Bazaar.applied = true
    Bazaar.applied_count = #additions

    info(string.format(
        "BAZAAR_PRELOAD_APPLIED mode=%s source=%s address=%s original=%d added=%d total=%d consumable=%d material=%d point=%d ingredient=%d lifecycle=before_ItemShopData.onLoad",
        tostring(Bazaar.mode_name), tostring(source), tostring(key), original_count,
        #additions, tonumber(result) or -1, stats.consumable, stats.material,
        stats.point, stats.ingredient
    ))
    return true
end

local function install_item_shop_preload_hook()
    local td = sdk.find_type_definition("app.user_data.ItemShopData")
    local method = td and quiet(function() return td:get_method("onLoad()") end) or nil
    if method == nil then
        info("BAZAAR_PRELOAD_HOOK_UNAVAILABLE method=ItemShopData.onLoad")
        return false
    end

    local pending = nil
    sdk.hook(method, function(args)
        local shop = quiet(function() return sdk.to_managed_object(args[2]) end)
        pending = shop
        if Bazaar.mode ~= 0 and not Bazaar.mutating then
            Bazaar.mutating = true
            preload_patch_item_shop(shop, "ItemShopData.onLoad/pre")
            Bazaar.mutating = false
        end
        return sdk.PreHookResult.CALL_ORIGINAL
    end, function(retval)
        if pending ~= nil and Bazaar.mode ~= 0 then
            local key = object_key(pending)
            if key ~= nil and Bazaar.preloaded_instances[key] == Bazaar.mode then
                info("BAZAAR_PRELOAD_VERIFIED address=" .. tostring(key)
                    .. " rows=" .. tostring(data_num(pending))
                    .. " mode=" .. tostring(Bazaar.mode_name))
            end
        end
        pending = nil
        return retval
    end)

    Bazaar.preload_hook_installed = true
    info("BAZAAR_PRELOAD_HOOK_INSTALLED method=ItemShopData.onLoad phase=pre")
    return true
end

local function apply_live_shop_before_buy(reason)
    if Bazaar.mode == 0 then return true end
    Bazaar.buy_mode_attempts = Bazaar.buy_mode_attempts + 1

    if not resolve_live_manager() then
        return false, "VariousDataManager shop/item data unavailable"
    end

    local shop = Bazaar.item_shop
    local shop_key = object_key(shop)
    if shop_key == nil or object_type_name(shop) ~= "app.user_data.ItemShopData" then
        return false, "live ItemShopData unavailable"
    end

    -- Preferred production path: an external loose ItemShopData (the same
    -- layer used by Shop Tweaks) was loaded before Wilds built its shop/UI
    -- caches. Do not rebuild or mutate it at runtime.
    if detect_external_static_shop(reason) then
        Bazaar.buy_mode_instances[shop_key] = Bazaar.mode
        return true
    end
    if Bazaar.static_shop_mismatch then
        return false, "boot-loaded ItemShopData row count does not match requested Bazaar mode"
    end

    if Bazaar.buy_mode_instances[shop_key] == Bazaar.mode then
        return true
    end

    local domains = item_id_domains()
    if (domains.matched or 0) < 100 then
        return false, "ItemDef ID/ID_Fixed enum pairing incomplete: " .. tostring(domains.matched)
    end

    local values = shop_values()
    local original_count = array_size(values)
    if original_count == nil then return false, "live ItemShopData._Values unavailable" end

    local constants = type_constants()
    local catalog = item_catalog_metadata(domains)
    if next(catalog.by_runtime) == nil then return false, "live ItemData catalog unavailable" end

    local rows = {}
    local existing = {}
    for index = 0, original_count - 1 do
        local row = array_element(values, index)
        if row == nil then return false, "could not read vanilla row " .. tostring(index) end
        local runtime_id = row_runtime_item_id(row)
        local pair = runtime_id and domains.by_runtime[runtime_id] or nil
        if pair == nil then
            return false, "vanilla row has unmapped runtime item " .. tostring(runtime_id)
        end
        existing[pair.fixed_id] = true
        rows[#rows + 1] = {
            row = row,
            fixed_id = pair.fixed_id,
            runtime_id = pair.runtime_id,
            sort_id = (catalog.by_runtime[pair.runtime_id] or {}).sort_id or 2147483647,
            vanilla = true,
        }
    end

    local stats = { consumable = 0, material = 0, point = 0, ingredient = 0 }
    local additions = 0
    local added_runtime_ids = {}
    local item_count = data_num(Bazaar.item_data) or 0

    for index = 0, item_count - 1 do
        local item = call1(Bazaar.item_data, {"getDataByIndex(System.Int32)", "getDataByIndex"}, index)
        if item ~= nil then
            local runtime_id = tonumber(field_or_method(
                item, {"get_ItemId()", "get_ItemId"}, {"<ItemId>k__BackingField"}
            ))
            local pair = runtime_id and domains.by_runtime[runtime_id] or nil
            local fixed_id = pair and pair.fixed_id or nil
            local meta = runtime_id and catalog.by_runtime[runtime_id] or nil

            if meta ~= nil
                and catalog_item_allowed(fixed_id)
                and not existing[fixed_id]
                and candidate_mode(item, constants, fixed_id) then
                local entry, create_error = create_shop_row(
                    original_count + additions,
                    fixed_id,
                    runtime_id,
                    constants.story_invalid_fixed
                )
                if entry == nil then
                    return false, "create row fixed=" .. tostring(fixed_id)
                        .. " failed: " .. tostring(create_error)
                end

                additions = additions + 1
                existing[fixed_id] = true
                added_runtime_ids[runtime_id] = true
                rows[#rows + 1] = {
                    row = entry,
                    fixed_id = fixed_id,
                    runtime_id = runtime_id,
                    sort_id = meta.sort_id,
                    vanilla = false,
                }

                local item_type = field_or_method(
                    item, {"get_Type()", "get_Type"}, {"_Type", "<Type>k__BackingField"}
                )
                local add_icon = field_or_method(
                    item, {"get_AddIconType()", "get_AddIconType"},
                    {"_AddIconType", "<AddIconType>k__BackingField"}
                )
                if item_type == constants.expendable
                    or item_type == constants.shell or item_type == constants.bottle then
                    stats.consumable = stats.consumable + 1
                elseif item_type == constants.point then
                    stats.point = stats.point + 1
                elseif item_type == constants.material then
                    stats.material = stats.material + 1
                    if (constants.ingredients ~= nil and add_icon == constants.ingredients)
                        or MEAL_VOUCHER_FIXED[fixed_id] then
                        stats.ingredient = stats.ingredient + 1
                    end
                end
            end
        end
    end

    table.sort(rows, function(a, b)
        if a.sort_id == b.sort_id then return a.fixed_id < b.fixed_id end
        return a.sort_id < b.sort_id
    end)

    -- Rehydrate the serialized fields on every live row. The latest TDB81 trace
    -- proved get_ItemId() remained valid while _ItemId/_Index/_StoryPackage had
    -- all become zero after load. Reconstruct them from the exact enum-name map
    -- before asking ItemShopData.onLoad() to rebuild its caches.
    for index, record in ipairs(rows) do
        local zero_index = index - 1
        local ok_row, row_error = pcall(function()
            record.row:set_field("_Index", zero_index)
            record.row:set_field("_ItemId", record.fixed_id)
            record.row:set_field("_StoryPackage", constants.story_invalid_fixed)
            if not record.vanilla then record.row:set_field("_IsSaleTarget", true) end
            record.row:call("onLoad()")
        end)
        if not ok_row then
            return false, "rehydrate row " .. tostring(zero_index) .. ": " .. tostring(row_error)
        end

        local runtime_ok, runtime_error = set_row_runtime_item_id(record.row, record.runtime_id)
        if not runtime_ok then
            return false, "restore runtime row " .. tostring(zero_index) .. ": " .. tostring(runtime_error)
        end
    end

    local replacement = quiet(function()
        return sdk.create_managed_array("app.user_data.ItemShopData.cData", #rows)
    end)
    if replacement == nil then return false, "sdk.create_managed_array returned nil" end

    for index, record in ipairs(rows) do
        local ok_set, route_or_error = array_set(replacement, index - 1, record.row)
        if not ok_set then
            return false, "array row " .. tostring(index - 1) .. ": " .. tostring(route_or_error)
        end
    end

    local ok_replace, replace_error = pcall(function()
        shop:set_field("_Values", replacement)
    end)
    if not ok_replace then return false, "_Values replace failed: " .. tostring(replace_error) end
    Bazaar.replacement_values = retain(replacement)

    -- Rebuild the exact caches consumed by GUI090100 immediately before its
    -- purchase-list constructor runs. The preload hook sees mutating=true and
    -- therefore cannot recursively apply the patch.
    local ok_load, load_error = pcall(function() shop:call("onLoad()") end)
    if not ok_load then return false, "ItemShopData.onLoad rebuild failed: " .. tostring(load_error) end

    local runtime_count = data_num(shop)
    if runtime_count ~= #rows then
        return false, "post-onLoad row mismatch expected=" .. tostring(#rows)
            .. " got=" .. tostring(runtime_count)
    end

    -- Verify a newly added runtime ID is reachable through the same accessor
    -- GUI090100 uses. Do not trust the serialized *_Fixed fields post-onLoad.
    if additions > 0 then
        local wanted = nil
        for _, record in ipairs(rows) do
            if not record.vanilla then wanted = record.runtime_id break end
        end
        local found = false
        for index = 0, runtime_count - 1 do
            local row = call1(shop, {"getDataByIndex(System.Int32)", "getDataByIndex"}, index)
            if row ~= nil and row_runtime_item_id(row) == wanted then
                found = true
                break
            end
        end
        if not found then return false, "added runtime item not reachable: " .. tostring(wanted) end
    end

    Bazaar.buy_mode_instances[shop_key] = Bazaar.mode
    Bazaar.patched_instances[shop_key] = true
    Bazaar.added_runtime_ids = added_runtime_ids
    Bazaar.applied = true
    Bazaar.applied_count = additions
    Bazaar.restart_required = false
    Bazaar.preload_missed = false

    info(string.format(
        "BAZAAR_BUYMODE_APPLIED reason=%s mode=%s address=%s original=%d added=%d total=%d consumable=%d material=%d point=%d ingredient=%d id_map=%d timing=%s save_write=false",
        tostring(reason), tostring(Bazaar.mode_name), tostring(shop_key),
        original_count, additions, #rows, stats.consumable, stats.material,
        stats.point, stats.ingredient, domains.matched, tostring(reason)
    ))
    return true
end

local function attempt_live_expand(reason)
    if Bazaar.mode == 0 or Bazaar.mutating then return true end

    Bazaar.mutating = true
    local ok, result, detail = pcall(apply_live_shop_before_buy, reason)
    Bazaar.mutating = false

    local success = ok and result == true
    if not success then
        Bazaar.buy_mode_failures = Bazaar.buy_mode_failures + 1
        local message = ok and detail or result
        err("BAZAAR_BUILD_FAILED reason=" .. tostring(reason)
            .. " error=" .. tostring(message)
            .. " fail_open=true attempt=" .. tostring(Bazaar.buy_mode_attempts))
        ungate_live_vanilla_rows("shop_build_expand_failed")
    end
    return success
end

local function managed_list_count(list)
    return list and tonumber(call0(list, {"get_Count()", "get_Count"})) or nil
end

local function managed_list_item(list, index)
    if list == nil then return nil end
    return call1(list, {"get_Item(System.Int32)", "get_Item"}, index)
end

local function managed_list_clear(list)
    if list == nil then return false, "list=nil" end
    local ok, result = pcall(function() return list:call("Clear()") end)
    if ok then return true, "Clear()" end
    ok, result = pcall(function() return list:call("Clear") end)
    if ok then return true, "Clear" end
    return false, tostring(result)
end

local function managed_item_list_add(list, runtime_id)
    runtime_id = tonumber(runtime_id)
    if list == nil or runtime_id == nil then return false, "invalid args" end

    local ok, result = pcall(function()
        return list:call("Add(app.ItemDef.ID)", runtime_id)
    end)
    if ok then return true, "typed" end

    ok, result = pcall(function()
        return list:call("Add", runtime_id)
    end)
    if ok then return true, "generic" end

    return false, tostring(result)
end

local function snapshot_item_list(list)
    local result = {}
    local count = managed_list_count(list)
    if count == nil then return result end
    for index = 0, count - 1 do
        local value = managed_list_item(list, index)
        local runtime_id = tonumber(scalar(value, 0))
            or quiet(function() return tonumber(sdk.to_int64(value)) end)
        if runtime_id ~= nil then result[#result + 1] = runtime_id end
    end
    return result
end

local function restore_item_list(list, snapshot)
    local ok_clear, clear_error = managed_list_clear(list)
    if not ok_clear then return false, "restore clear failed: " .. tostring(clear_error) end
    for _, runtime_id in ipairs(snapshot or {}) do
        local ok_add, add_error = managed_item_list_add(list, runtime_id)
        if not ok_add then
            return false, "restore add " .. tostring(runtime_id) .. " failed: " .. tostring(add_error)
        end
    end
    return true
end

local function inject_final_buy_item_list(store)
    if Bazaar.mode == 0 or Bazaar.store_mode_context ~= "buy" then return false, "not_buy" end
    if Bazaar.static_shop_detected then return true, "static_shop_owns_final_list" end
    if store == nil then return false, "store=nil" end
    if not resolve_live_manager() then return false, "manager unavailable" end

    local list = field(store, "_ItemList")
    local before = managed_list_count(list)
    if list == nil or before == nil then return false, "_ItemList unavailable" end

    local vanilla = snapshot_item_list(list)
    local seen = {}
    for _, runtime_id in ipairs(vanilla) do seen[runtime_id] = true end

    local candidates = {}
    local shop_count = data_num(Bazaar.item_shop) or 0
    for index = 0, shop_count - 1 do
        local row = call1(Bazaar.item_shop, {"getDataByIndex(System.Int32)", "getDataByIndex"}, index)
        local runtime_id = row and row_runtime_item_id(row) or nil
        if runtime_id ~= nil
            and Bazaar.added_runtime_ids[runtime_id] == true
            and not seen[runtime_id] then
            seen[runtime_id] = true
            candidates[#candidates + 1] = runtime_id
        end
    end

    local added = 0
    for _, runtime_id in ipairs(candidates) do
        local ok_add, add_route = managed_item_list_add(list, runtime_id)
        if not ok_add then
            Bazaar.final_list_failures = Bazaar.final_list_failures + 1
            local restored, restore_error = restore_item_list(list, vanilla)
            err("BAZAAR_FINAL_LIST_FAILED item=" .. tostring(runtime_id)
                .. " added_before_failure=" .. tostring(added)
                .. " error=" .. tostring(add_route)
                .. " restored=" .. tostring(restored)
                .. " restore_error=" .. tostring(restore_error)
                .. " fail_open=true")
            return false, add_route
        end
        added = added + 1
    end

    local after = managed_list_count(list)
    local expected = before + #candidates
    if after ~= expected then
        Bazaar.final_list_failures = Bazaar.final_list_failures + 1
        local restored, restore_error = restore_item_list(list, vanilla)
        err("BAZAAR_FINAL_LIST_FAILED reason=count_mismatch before=" .. tostring(before)
            .. " candidates=" .. tostring(#candidates)
            .. " expected=" .. tostring(expected)
            .. " actual=" .. tostring(after)
            .. " restored=" .. tostring(restored)
            .. " restore_error=" .. tostring(restore_error)
            .. " fail_open=true")
        return false, "count mismatch"
    end

    Bazaar.final_list_injections = Bazaar.final_list_injections + 1
    Bazaar.final_list_added = added
    Bazaar.final_list_last_count = after
    info(string.format(
        "BAZAAR_FINAL_LIST_APPLIED before=%d added=%d total=%d shop_rows=%d context=buy save_write=false",
        before, added, after, shop_count
    ))
    return true
end

local function store_list_snapshot(store, phase)
    if store == nil then return end
    local list = field(store, "_ItemList")
    local count = managed_list_count(list)
    local sample = {}
    if count ~= nil then
        for index = 0, math.min(count - 1, 11) do
            local value = managed_list_item(list, index)
            sample[#sample + 1] = tostring(tonumber(scalar(value, 0)))
        end
    end

    Bazaar.store_list_last_count = count
    Bazaar.store_list_last_sample = sample
    info(string.format(
        "BAZAAR_STORE_LIST phase=%s count=%s sample=%s setup_count=%d injected=%d valid_seen=%d valid_forced=%d",
        tostring(phase), tostring(count), table.concat(sample, ","),
        Bazaar.store_list_setup_count, Bazaar.applied_count,
        Bazaar.item_valid_seen, Bazaar.item_valid_forced
    ))
end

local function install_shop_build_hooks()
    local installed = 0

    -- setupParts runs before the concrete store-list widgets are populated.
    local gui_td = sdk.find_type_definition("app.GUI090100")
    local setup_parts = gui_td and quiet(function() return gui_td:get_method("setupParts()") end) or nil
    if setup_parts ~= nil then
        sdk.hook(setup_parts, function(args)
            attempt_live_expand("GUI090100.setupParts/pre")
            return sdk.PreHookResult.CALL_ORIGINAL
        end, nil)
        installed = installed + 1
        info("BAZAAR_BUILD_HOOK_INSTALLED type=app.GUI090100 method=setupParts() phase=pre")
    else
        info("BAZAAR_BUILD_HOOK_UNAVAILABLE type=app.GUI090100 method=setupParts()")
    end

    -- Keep setupBuyMode as a late fallback for build/version variance.
    local setup_buy = gui_td and quiet(function() return gui_td:get_method("setupBuyMode()") end) or nil
    if setup_buy ~= nil then
        sdk.hook(setup_buy, function(args)
            -- Keep the last selected shop mode persistent. setupList() can run
            -- after setupBuyMode() has returned on this build.
            Bazaar.store_mode_context = "buy"
            attempt_live_expand("GUI090100.setupBuyMode/pre")
            return sdk.PreHookResult.CALL_ORIGINAL
        end, function(retval)
            return retval
        end)
        Bazaar.buy_mode_hook_installed = true
        installed = installed + 1
        info("BAZAAR_BUYMODE_HOOK_INSTALLED type=app.GUI090100 method=setupBuyMode() phases=pre+post context=buy per_frame=false")
    else
        info("BAZAAR_BUYMODE_HOOK_UNAVAILABLE type=app.GUI090100 method=setupBuyMode()")
    end

    local setup_sell = gui_td and quiet(function() return gui_td:get_method("setupSellMode()") end) or nil
    if setup_sell ~= nil then
        sdk.hook(setup_sell, function(args)
            Bazaar.store_mode_context = "sell"
            return sdk.PreHookResult.CALL_ORIGINAL
        end, function(retval)
            return retval
        end)
        installed = installed + 1
        info("BAZAAR_SELLMODE_CONTEXT_HOOK_INSTALLED type=app.GUI090100 method=setupSellMode() phases=pre+post no_mutation=true")
    else
        info("BAZAAR_SELLMODE_CONTEXT_HOOK_UNAVAILABLE type=app.GUI090100 method=setupSellMode()")
    end

    local store_td = sdk.find_type_definition("app.GUI090100PartsStoreList")
    local setup_list = store_td and quiet(function() return store_td:get_method("setupList()") end) or nil
    if setup_list ~= nil then
        local pending_store = nil
        sdk.hook(setup_list, function(args)
            pending_store = quiet(function() return sdk.to_managed_object(args[2]) end)
            Bazaar.store_list_setup_count = Bazaar.store_list_setup_count + 1
            store_list_snapshot(pending_store, "setupList/pre")
            attempt_live_expand("GUI090100PartsStoreList.setupList/pre")
            return sdk.PreHookResult.CALL_ORIGINAL
        end, function(retval)
            if Bazaar.store_mode_context == "buy" then
                inject_final_buy_item_list(pending_store)
            end
            store_list_snapshot(pending_store, "setupList/post")
            pending_store = nil
            return retval
        end)
        Bazaar.store_list_hook_installed = true
        installed = installed + 1
        info("BAZAAR_STORE_LIST_HOOK_INSTALLED type=app.GUI090100PartsStoreList method=setupList() phases=pre+post")
    else
        info("BAZAAR_STORE_LIST_HOOK_UNAVAILABLE type=app.GUI090100PartsStoreList method=setupList()")
    end

    -- Runtime mutation differs from a boot-loaded ItemShopData asset: the final
    -- GUI validity predicate can still reject rows that are otherwise present
    -- and valid. Only override it for IDs that AP itself inserted using the
    -- exact Shop Tweaks candidate filter; vanilla and excluded IDs stay untouched.
    local is_valid = store_td and quiet(function()
        return store_td:get_method("isItemValid(app.ItemDef.ID)")
    end) or nil
    if is_valid ~= nil then
        local pending_id = nil
        sdk.hook(is_valid, function(args)
            pending_id = nil
            local runtime_id = tonumber(scalar(args[3], 0))
                or quiet(function() return tonumber(sdk.to_int64(args[3])) end)
            if Bazaar.mode ~= 0
                and runtime_id ~= nil
                and Bazaar.added_runtime_ids[runtime_id] == true then
                pending_id = runtime_id
                Bazaar.item_valid_seen = Bazaar.item_valid_seen + 1
            end
            return sdk.PreHookResult.CALL_ORIGINAL
        end, function(retval)
            local runtime_id = pending_id
            pending_id = nil
            if runtime_id == nil then return retval end

            local raw = quiet(function() return tonumber(sdk.to_int64(retval)) end)
            local original = raw ~= nil and (raw % 2) ~= 0 or nil
            if original ~= true then
                Bazaar.item_valid_original_false = Bazaar.item_valid_original_false + 1
                Bazaar.item_valid_forced = Bazaar.item_valid_forced + 1
                if Bazaar.item_valid_forced <= 12 then
                    info("BAZAAR_ITEM_VALID_FORCE item=" .. tostring(runtime_id)
                        .. " original=" .. tostring(original)
                        .. " effective=true source=AP_added_shop_row")
                end
            end
            return sdk.to_ptr(1)
        end)
        Bazaar.item_valid_hook_installed = true
        installed = installed + 1
        info("BAZAAR_ITEM_VALID_HOOK_INSTALLED type=app.GUI090100PartsStoreList method=isItemValid(app.ItemDef.ID) ap_added_only=true")
    else
        info("BAZAAR_ITEM_VALID_HOOK_UNAVAILABLE type=app.GUI090100PartsStoreList method=isItemValid(app.ItemDef.ID)")
    end

    Bazaar.shop_build_hook_installed = installed > 0
    info("BAZAAR_BUILD_HOOKS_READY installed=" .. tostring(installed)
        .. " targeted=true per_frame=false")
    return Bazaar.shop_build_hook_installed
end

local function menu_id_from_data(data)
    if data == nil then return nil end
    local value = quiet(function() return data:call("get_MenuId()") end)
        or field(data, "_MenuId")
        or field(data, "<MenuId>k__BackingField")
    return tonumber(value)
end

local function install_menu_guard()
    local td = sdk.find_type_definition("app.GUI090001")
    local method = td and quiet(function()
        return td:get_method("preExecuteMenu(app.user_data.FacilityMenuData.cBaseData)")
    end) or nil
    if method == nil then
        info("BAZAAR_MENU_GUARD_UNAVAILABLE")
        return false
    end

    sdk.hook(method, function(args)
        if Bazaar.mode ~= 0 and not Bazaar.mutating then
            local data = quiet(function() return sdk.to_managed_object(args[3]) end)
            if menu_id_from_data(data) == 81 then
                -- This is only an early status checkpoint. The actual resize is
                -- handled by GUI090100.setupParts()/PRE and, as a fallback,
                -- GUI090100PartsStoreList.setupList()/PRE before _ItemList is built.
                resolve_live_manager()
                local key = object_key(Bazaar.item_shop)
                local static = detect_external_static_shop("menu81_guard")
                local patched = key ~= nil and (
                    Bazaar.patched_instances[key] == true
                    or (static and Bazaar.static_shop_key == key)
                )
                if not patched and Bazaar.mode ~= 0 then
                    -- A restart is useful only when the requested mode differs
                    -- from the mode armed at process startup. If both modes already
                    -- match, another restart would loop forever: the pre-onLoad
                    -- hook itself was missed.
                    if Bazaar.bootstrap_mismatch then
                        Bazaar.restart_required = true
                    else
                        Bazaar.preload_missed = true
                    end
                end
                info(string.format(
                    "BAZAAR_MENU81_STATE address=%s rows=%s patched=%s static=%s restart_required=%s preload_missed=%s action=%s",
                    tostring(key), tostring(data_num(Bazaar.item_shop)), tostring(patched),
                    tostring(static), tostring(Bazaar.restart_required), tostring(Bazaar.preload_missed),
                    static and "external_static_shop" or (patched and "already_expanded" or "runtime_fallback")
                ))
            end
        end
        return sdk.PreHookResult.CALL_ORIGINAL
    end, nil)

    Bazaar.menu_guard_installed = true
    info("BAZAAR_MENU_GUARD_INSTALLED menu_id=81")
    return true
end

function Bazaar.initialize(ap_core)
    Bazaar.AP = ap_core

    -- Load the previous seed's mode before ItemShopData initialization. This is
    -- the only timing that matches a loose-file Shop Tweaks asset.
    local bootstrap = load_bootstrap_mode()
    local dev_override = load_dev_override_mode()
    local startup_mode = dev_override ~= nil and dev_override or bootstrap
    Bazaar.startup_mode = startup_mode
    Bazaar.mode = startup_mode
    Bazaar.requested_mode = startup_mode
    Bazaar.mode_name = MODE_NAME[startup_mode] or "off"

    install_item_shop_preload_hook()
    install_parent_hook(
        "app.user_data.FacilitySetting",
        "shop",
        {"_ItemShopData"}
    )
    install_parent_hook(
        "app.user_data.VariousDataManagerSetting",
        "item",
        {"_ItemSetting", "_ItemData"}
    )
    install_item_shop_instance_hooks()
    install_shop_build_hooks()
    install_menu_guard()

    if startup_mode ~= 0 then
        info("BAZAAR_BOOTSTRAP_ARMED mode=" .. tostring(Bazaar.mode_name)
            .. " waiting_for=ItemShopData.onLoad/pre")
    end

    ap_core.add_slot_connected_handler(function(slot_data)
        local seed_requested = normalize_mode(type(slot_data) == "table" and slot_data.bazaar_items or 0) or 0
        Bazaar.seed_mode = seed_requested

        local requested = Bazaar.dev_override_mode ~= nil and Bazaar.dev_override_mode or seed_requested
        local startup_mode = Bazaar.startup_mode or Bazaar.bootstrap_mode or 0
        Bazaar.requested_mode = requested
        Bazaar.mode = requested
        Bazaar.mode_name = MODE_NAME[requested] or "off"
        Bazaar.bootstrap_mismatch = startup_mode ~= requested
        if Bazaar.dev_override_mode == nil then
            save_bootstrap_mode(requested)
        else
            info("BAZAAR_DEV_OVERRIDE_ACTIVE seed_mode=" .. tostring(MODE_NAME[seed_requested])
                .. " effective_mode=" .. tostring(Bazaar.mode_name)
                .. " bootstrap_save_skipped=true")
        end

        -- Prefer a boot-loaded static shop (official Shop Tweaks / equivalent
        -- loose ItemShopData). Lua autorun starts after ItemShopData initialization
        -- on the current build, so this is the only path proven to precede the
        -- GUI's internal list/control construction.
        resolve_live_manager()
        local static_shop = detect_external_static_shop("slot_connected")

        -- The bootstrap only needs one restart when the slot changes the
        -- requested mode. If startup already had the requested nonzero mode and
        -- no matching pre-onLoad patch happened, the hook was simply too late.
        local exact_preload = Bazaar.preload_applied and Bazaar.preload_mode == requested
        Bazaar.bootstrap_mismatch = startup_mode ~= requested
        if Bazaar.static_shop_mismatch then
            Bazaar.restart_required = true
            Bazaar.preload_missed = false
        elseif static_shop then
            Bazaar.restart_required = false
            Bazaar.preload_missed = false
        elseif requested == 0 then
            Bazaar.restart_required = false
            Bazaar.preload_missed = false
        else
            Bazaar.restart_required = Bazaar.bootstrap_mismatch and Bazaar.preload_applied
            Bazaar.preload_missed = requested ~= 0 and not exact_preload
        end

        info(string.format(
            "BAZAAR_CONFIG mode=%s seed_mode=%s startup=%s dev_override=%s preload=%s preload_mode=%s static=%s static_rows=%s expected_rows=%s static_mismatch=%s restart_required=%s preload_missed=%s",
            tostring(Bazaar.mode_name), tostring(MODE_NAME[Bazaar.seed_mode] or Bazaar.seed_mode),
            tostring(MODE_NAME[startup_mode] or startup_mode), tostring(Bazaar.dev_override_mode ~= nil),
            tostring(Bazaar.preload_applied), tostring(MODE_NAME[Bazaar.preload_mode] or Bazaar.preload_mode),
            tostring(Bazaar.static_shop_detected), tostring(Bazaar.static_shop_rows),
            tostring(Bazaar.static_shop_expected_rows), tostring(Bazaar.static_shop_mismatch),
            tostring(Bazaar.restart_required), tostring(Bazaar.preload_missed)
        ))
        if Bazaar.restart_required then
            info("BAZAAR_RESTART_REQUIRED reason=slot_mode_changed"
                .. " startup_mode=" .. tostring(MODE_NAME[startup_mode] or startup_mode)
                .. " saved_mode=" .. tostring(Bazaar.mode_name))
        elseif Bazaar.preload_missed then
            info("BAZAAR_PRELOAD_MISSED reason=requested_mode_was_armed_at_startup_but_ItemShopData_onLoad_was_not_intercepted"
                .. " mode=" .. tostring(Bazaar.mode_name))
            -- Safe partial fallback matching Shop Tweaks semantics. This does
            -- not resize the shop or grant items; it only removes the story
            -- visibility gate from the existing vanilla rows.
            ungate_live_vanilla_rows("slot_connected_preload_missed")
        end
    end)

    info("BAZAAR_RUNTIME_READY strategy=external_static_ItemShopData_preferred+runtime_fallback"
        .. " static_shop_detection=true exact_static_row_validation=true vanilla_shop_rows=" .. tostring(VANILLA_SHOP_ROWS)
        .. " buy_mode_context=true sell_fail_open=true item_valid_ap_added_only=true"
        .. " preload_fallback=true exact_enum_domain_map=true"
        .. " source_semantics=ShopTweaks_v" .. SHOP_TWEAKS_VERSION .. "+AP_supply_filter"
        .. " source=" .. SHOP_TWEAKS_SOURCE
        .. " rejected_name_filter=true quest_supply_filter=true max_count_filter=false"
        .. " targeted_live_resize=true per_frame=false live_story_ungate_fallback=true"
        .. " preload_miss_diagnostic=true fail_open=true")
end

function Bazaar.update()
    Bazaar.frame = Bazaar.frame + 1
    -- No per-frame mutation/retry loop. Expansion is attempted only from the
    -- GUI090100/PartsStoreList construction hooks when the shop UI is built.
end

function Bazaar.draw_warning_ui()
    if Bazaar.restart_required then
        imgui.text("Bazaar: close Wilds; install the RC1 ON asset (292 rows), or remove the AP asset for OFF, then restart.")
    elseif Bazaar.preload_missed then
        imgui.text("Bazaar: static preload missed. Install/enable the matching loose ItemShopData and fully restart Wilds.")
    end
    if Bazaar.last_error ~= nil then imgui.text("Bazaar error: " .. tostring(Bazaar.last_error)) end
end

function Bazaar.draw_ui()
    imgui.text("Bazaar AP mode: " .. tostring(Bazaar.mode_name))
    imgui.text("Bazaar preload hook: " .. tostring(Bazaar.preload_hook_installed)
        .. " / applied=" .. tostring(Bazaar.preload_applied)
        .. " / mode=" .. tostring(MODE_NAME[Bazaar.preload_mode] or "off"))
    imgui.text("Bazaar additions: " .. tostring(Bazaar.applied_count)
        .. " / preload failures=" .. tostring(Bazaar.preload_failures)
        .. " / buy-mode failures=" .. tostring(Bazaar.buy_mode_failures))
    imgui.text("Bazaar build hooks: " .. tostring(Bazaar.shop_build_hook_installed)
        .. " / buy=" .. tostring(Bazaar.buy_mode_hook_installed)
        .. " / store=" .. tostring(Bazaar.store_list_hook_installed)
        .. " / valid=" .. tostring(Bazaar.item_valid_hook_installed))
    imgui.text("Bazaar build attempts: " .. tostring(Bazaar.buy_mode_attempts)
        .. " / store list=" .. tostring(Bazaar.store_list_last_count)
        .. " / validity forced=" .. tostring(Bazaar.item_valid_forced))
    imgui.text("Bazaar final list: injections=" .. tostring(Bazaar.final_list_injections)
        .. " / added=" .. tostring(Bazaar.final_list_added)
        .. " / count=" .. tostring(Bazaar.final_list_last_count)
        .. " / failures=" .. tostring(Bazaar.final_list_failures))
    imgui.text("Bazaar source semantics: Shop Tweaks v" .. SHOP_TWEAKS_VERSION)
    imgui.text("Bazaar static shop: " .. tostring(Bazaar.static_shop_detected)
        .. " / rows=" .. tostring(Bazaar.static_shop_rows)
        .. " / source=" .. tostring(Bazaar.static_shop_source))
    imgui.text("Bazaar restart required: " .. tostring(Bazaar.restart_required))
    imgui.text("Bazaar preload missed: " .. tostring(Bazaar.preload_missed))
    imgui.text("Bazaar vanilla story ungate: " .. tostring(Bazaar.live_ungate_applied)
        .. " / rows=" .. tostring(Bazaar.live_ungate_rows))
    if Bazaar.restart_required then
        imgui.text("Close Wilds; install the RC1 ON asset (292 rows), or remove the AP asset for OFF, then restart.")
    elseif Bazaar.preload_missed then
        imgui.text("Static preload missed. Install/enable the matching RC1 loose ItemShopData, then fully restart Wilds.")
    end
    if Bazaar.last_error ~= nil then imgui.text("Bazaar error: " .. tostring(Bazaar.last_error)) end
end

return Bazaar
