-- Monster Hunter Wilds Archipelago - native physical filler rewards
-- Step 11: applies AP filler packs through validated Wilds save APIs.
--
-- All mutations are queued and executed from app.GUIManager.update(), matching
-- the main-thread pattern used by established Wilds REFramework item editors.
-- Item IDs below are app.ItemDef.ID values (not ID_Fixed values).

local RewardsNative = {
    initialized = false,
    hook_installed = false,
    queue = {},
    last_error = nil,
    applied_components = 0,
    Notifications = nil,
}

local PREFIX = "[MHWildsAP RewardsNative] "

local function info(message)
    log.info(PREFIX .. tostring(message))
end

local function err(message)
    RewardsNative.last_error = tostring(message)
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

-- Runtime/public-data validated app.ItemDef.ID values.
local ITEM = {
    MEGA_POTION = 2,
    MAX_POTION = 4,
    PITFALL_TRAP = 18,
    SHOCK_TRAP = 19,
    MIGHT_SEED = 125,
    ADAMANT_SEED = 126,
    DEMONDRUG = 167,
    MEGA_DEMONDRUG = 169,
    ARMORSKIN = 170,
    MEGA_ARMORSKIN = 172,
    TRANQ_BOMB = 180,
    MEGA_BARREL_BOMB = 196,
    ARMOR_SPHERE_PLUS = 622,
    PICK_A_MEAL_VOUCHER = 645,
    HEAVY_ARMOR_SPHERE = 653,
}

local PACKS = {
    ["Zenny Pack"] = {
        { kind = "money", amount = 5000, label = "5000 Zenny" },
    },
    ["Potions Pack"] = {
        { kind = "item", item_id = ITEM.MEGA_POTION, amount = 5, label = "5 Mega Potions" },
        { kind = "item", item_id = ITEM.MAX_POTION, amount = 1, label = "1 Max Potion" },
    },
    ["Trap Pack"] = {
        { kind = "item", item_id = ITEM.PITFALL_TRAP, amount = 1, label = "1 Pitfall Trap" },
        { kind = "item", item_id = ITEM.SHOCK_TRAP, amount = 1, label = "1 Shock Trap" },
        { kind = "item", item_id = ITEM.TRANQ_BOMB, amount = 4, label = "4 Tranq Bombs" },
        { kind = "item", item_id = ITEM.MEGA_BARREL_BOMB, amount = 2, label = "2 Mega Barrel Bombs" },
    },
    ["Sphere+ Pack"] = {
        { kind = "item", item_id = ITEM.ARMOR_SPHERE_PLUS, amount = 3, label = "3 Armor Sphere+" },
    },
    ["Buff Pack"] = {
        { kind = "item", item_id = ITEM.MEGA_DEMONDRUG, amount = 2, label = "2 Mega Demondrugs" },
        { kind = "item", item_id = ITEM.MEGA_ARMORSKIN, amount = 2, label = "2 Mega Armorskins" },
        { kind = "item", item_id = ITEM.MIGHT_SEED, amount = 5, label = "5 Might Seeds" },
        { kind = "item", item_id = ITEM.ADAMANT_SEED, amount = 5, label = "5 Adamant Seeds" },
    },
    ["Heavy Sphere Pack"] = {
        { kind = "item", item_id = ITEM.HEAVY_ARMOR_SPHERE, amount = 1, label = "1 Heavy Armor Sphere" },
    },
    ["Meal Voucher Pack"] = {
        { kind = "item", item_id = ITEM.PICK_A_MEAL_VOUCHER, amount = 1, label = "1 Pick-a-meal Voucher" },
    },
    ["Hunter Points Pack"] = {
        { kind = "points", amount = 1000, label = "1000 Hunter Points" },
    },
}

local PACK_ORDER = {
    "Zenny Pack",
    "Potions Pack",
    "Trap Pack",
    "Sphere+ Pack",
    "Buff Pack",
    "Heavy Sphere Pack",
    "Meal Voucher Pack",
    "Hunter Points Pack",
}

local function get_save_parts()
    local manager = sdk.get_managed_singleton("app.SaveDataManager")
    if manager == nil then return nil, nil, nil, "SaveDataManager unavailable" end

    local user_save = safe("getCurrentUserSaveData", function()
        return manager:getCurrentUserSaveData()
    end)
    if user_save == nil then return nil, nil, nil, "current user save unavailable" end

    local basic = safe("get_BasicData", function() return user_save:get_BasicData() end)
    local item_param = safe("get_Item", function() return user_save:get_Item() end)
    if basic == nil then return nil, nil, nil, "basic save data unavailable" end
    if item_param == nil then return nil, nil, nil, "item save data unavailable" end
    return manager, basic, item_param, nil
end

local function get_box_num(item_param, item_id)
    local work = safe("getBoxItem(" .. tostring(item_id) .. ")", function()
        return item_param:call("getBoxItem(app.ItemDef.ID)", item_id)
    end)
    if work == nil then return 0 end
    local value = safe("read box Num", function() return work:get_field("Num") end)
    return tonumber(value) or 0
end

local function apply_item_component(item_param, component)
    local before = get_box_num(item_param, component.item_id)
    local _, ok = safe("changeItemBoxNum(" .. tostring(component.item_id) .. ")", function()
        return item_param:call(
            "changeItemBoxNum(app.ItemDef.ID, System.Int16)",
            component.item_id,
            component.amount
        )
    end)
    if not ok then return false, "native item add threw" end

    local after = get_box_num(item_param, component.item_id)
    local delta = after - before
    if delta < component.amount then
        return false, string.format(
            "item add incomplete id=%d requested=%d before=%d after=%d delta=%d",
            component.item_id, component.amount, before, after, delta
        )
    end
    return true, string.format("item id=%d %d->%d", component.item_id, before, after)
end

local function apply_money_component(basic, component)
    local before_value = safe("getMoney", function() return basic:getMoney() end)
    local before = tonumber(before_value) or 0
    local _, ok = safe("addMoney", function()
        return basic:call("addMoney(System.Int32, System.Boolean)", component.amount, true)
    end)
    if not ok then return false, "addMoney threw" end
    local after_value = safe("getMoney after", function() return basic:getMoney() end)
    local after = tonumber(after_value) or before
    if after - before < component.amount then
        return false, string.format("money add incomplete requested=%d before=%d after=%d", component.amount, before, after)
    end
    return true, string.format("money %d->%d", before, after)
end

local function apply_points_component(basic, component)
    local before_value = safe("getPoint", function() return basic:getPoint() end)
    local before = tonumber(before_value) or 0
    local _, ok = safe("addPoint", function()
        return basic:call("addPoint(System.Int32, System.Boolean)", component.amount, true)
    end)
    if not ok then return false, "addPoint threw" end
    local after_value = safe("getPoint after", function() return basic:getPoint() end)
    local after = tonumber(after_value) or before
    if after - before < component.amount then
        return false, string.format("point add incomplete requested=%d before=%d after=%d", component.amount, before, after)
    end
    return true, string.format("points %d->%d", before, after)
end

local function notify_component(component)
    local Notifications = RewardsNative.Notifications
    if type(Notifications) ~= "table" then return end

    local ok, notify_error = pcall(function()
        if component.kind == "item" and type(Notifications.show_item) == "function" then
            Notifications.show_item(component.item_id, component.amount)
        elseif component.kind == "money" and type(Notifications.show_info) == "function" then
            Notifications.show_info("Archipelago: +" .. tostring(component.amount) .. " Zenny")
        elseif component.kind == "points" and type(Notifications.show_info) == "function" then
            Notifications.show_info("Archipelago: +" .. tostring(component.amount) .. " Hunter Points")
        end
    end)
    if not ok then
        err("reward notification failed: " .. tostring(notify_error))
    end
end

local function apply_component(pack_name, component_index)
    local pack = PACKS[pack_name]
    if pack == nil then return false, "unknown pack " .. tostring(pack_name) end
    local component = pack[component_index]
    if component == nil then return false, "invalid component index " .. tostring(component_index) end

    local _, basic, item_param, save_error = get_save_parts()
    if save_error ~= nil then return false, save_error end

    local success, detail
    if component.kind == "item" then
        success, detail = apply_item_component(item_param, component)
    elseif component.kind == "money" then
        success, detail = apply_money_component(basic, component)
    elseif component.kind == "points" then
        success, detail = apply_points_component(basic, component)
    else
        return false, "unsupported component kind " .. tostring(component.kind)
    end

    if success then
        RewardsNative.applied_components = RewardsNative.applied_components + 1
        notify_component(component)
        info(string.format(
            "REWARD_COMPONENT_APPLIED pack=%s component=%d/%d label=%s detail=%s",
            pack_name, component_index, #pack, tostring(component.label), tostring(detail)
        ))
    else
        err(string.format(
            "REWARD_COMPONENT_FAILED pack=%s component=%d/%d label=%s detail=%s",
            pack_name, component_index, #pack, tostring(component.label), tostring(detail)
        ))
    end
    return success, detail
end

local function install_hook()
    if RewardsNative.hook_installed then return true end
    local td = sdk.find_type_definition("app.GUIManager")
    local method = td and td:get_method("update()") or nil
    if method == nil then
        err("app.GUIManager.update() not found; physical rewards unavailable")
        return false
    end

    sdk.hook(method, function()
        if #RewardsNative.queue == 0 then return end
        local job = table.remove(RewardsNative.queue, 1)
        local success, detail = apply_component(job.pack_name, job.component_index)
        if type(job.callback) == "function" then
            local ok, callback_error = pcall(job.callback, success, detail)
            if not ok then err("reward callback: " .. tostring(callback_error)) end
        end
    end, function(retval)
        return retval
    end)

    RewardsNative.hook_installed = true
    info("MAIN_THREAD_HOOK installed on app.GUIManager.update()")
    return true
end

function RewardsNative.initialize()
    if RewardsNative.initialized then return RewardsNative.hook_installed end
    RewardsNative.initialized = true
    return install_hook()
end

function RewardsNative.set_notifications(notifications_module)
    RewardsNative.Notifications = notifications_module
    info("Native reward HUD bridge=" .. tostring(type(notifications_module) == "table"))
end

function RewardsNative.is_reward(name)
    return PACKS[name] ~= nil
end

function RewardsNative.component_count(name)
    local pack = PACKS[name]
    return pack and #pack or 0
end

function RewardsNative.get_pack_names()
    local names = {}
    for _, name in ipairs(PACK_ORDER) do names[#names + 1] = name end
    return names
end

function RewardsNative.describe_pack(name)
    local pack = PACKS[name]
    if pack == nil then return nil end
    local parts = {}
    for _, component in ipairs(pack) do parts[#parts + 1] = component.label end
    return table.concat(parts, " + ")
end

function RewardsNative.can_apply(name, items_module, ignore_rank_gate)
    if not RewardsNative.is_reward(name) then return false, "unknown reward" end
    -- All physical filler packs are rank-agnostic. Equipment progression gates
    -- what may be equipped; received consumables/materials are delivered now.
    return true, nil
end

function RewardsNative.enqueue_component(pack_name, component_index, callback)
    if not RewardsNative.initialized then RewardsNative.initialize() end
    if not RewardsNative.hook_installed then return false end
    if not RewardsNative.is_reward(pack_name) then return false end
    if component_index < 1 or component_index > RewardsNative.component_count(pack_name) then return false end

    RewardsNative.queue[#RewardsNative.queue + 1] = {
        pack_name = pack_name,
        component_index = component_index,
        callback = callback,
    }
    return true
end

function RewardsNative.read_debug_snapshot()
    local _, basic, item_param, save_error = get_save_parts()
    local out = {
        error = save_error,
        money = nil,
        points = nil,
        items = {},
    }
    if save_error ~= nil then return out end

    local money_value = safe("snapshot getMoney", function() return basic:getMoney() end)
    local point_value = safe("snapshot getPoint", function() return basic:getPoint() end)
    out.money = tonumber(money_value)
    out.points = tonumber(point_value)

    local seen = {}
    for _, pack_name in ipairs(PACK_ORDER) do
        for _, component in ipairs(PACKS[pack_name]) do
            if component.kind == "item" and not seen[component.item_id] then
                seen[component.item_id] = true
                out.items[tostring(component.item_id)] = {
                    id = component.item_id,
                    label = component.label,
                    count = get_box_num(item_param, component.item_id),
                }
            end
        end
    end
    return out
end

function RewardsNative.draw_ui()
    imgui.text("Physical reward hook: " .. tostring(RewardsNative.hook_installed))
    imgui.text("Native reward HUD bridge: " .. tostring(type(RewardsNative.Notifications) == "table"))
    imgui.text("Queued reward components: " .. tostring(#RewardsNative.queue))
    imgui.text("Applied reward components: " .. tostring(RewardsNative.applied_components))
    if RewardsNative.last_error ~= nil then
        imgui.text("Last reward error: " .. tostring(RewardsNative.last_error))
    end
end

return RewardsNative
