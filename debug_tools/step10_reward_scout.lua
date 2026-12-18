-- Monster Hunter Wilds Archipelago - Step 10 debug reward scout
-- DEBUG ONLY. Do not ship/copy this file in the normal release install.
--
-- Purpose:
--   Ask the Archipelago server which item is placed behind each enabled quest
--   location, without checking/completing the location. This lets us inspect
--   several generated seeds quickly without replaying story quests/cutscenes.
--
-- Uses LocationScouts(..., 0): read-only scouting, no hint creation and no
-- LocationChecks are sent by this tool.

local AP = require("AP_REF/core")

local PREFIX = "[MHWildsAP Step10 Scout] "
local installed_client = nil
local handler_installed = false
local scout_mode = "main"
local last_status = "Waiting for Archipelago slot connection"
local rewards_by_location_id = {}
local quest_by_location_id = {}
local sorted_quests = {}
local last_seed_key = nil
local was_ready = false

local function info(message)
    log.info(PREFIX .. tostring(message))
end

local function err(message)
    log.error(PREFIX .. tostring(message))
end

local function safe(label, fn)
    local ok, value = pcall(fn)
    if not ok then
        err(label .. ": " .. tostring(value))
        return nil
    end
    return value
end

local function ap_ready()
    if AP == nil or AP.APClient == nil or not AP.slot_connected then
        return false
    end
    local valid = safe("is_data_package_valid", function()
        return AP.APClient:is_data_package_valid()
    end)
    return valid == true
end

local function current_seed_key()
    if AP == nil or AP.APClient == nil then return nil end
    local seed = safe("get_seed", function() return AP.APClient:get_seed() end)
    local slot = safe("get_slot", function() return AP.APClient:get_slot() end)
    if type(seed) ~= "string" or seed == "" then return nil end
    if type(slot) ~= "string" or slot == "" then return nil end
    return seed .. "::" .. slot
end

local function clear_seed_state(reason)
    local had_state = last_seed_key ~= nil or #sorted_quests > 0 or next(rewards_by_location_id) ~= nil
    last_seed_key = nil
    rewards_by_location_id = {}
    quest_by_location_id = {}
    sorted_quests = {}
    if reason ~= nil then last_status = tostring(reason) end
    if had_state then
        info("Cleared cached scout state: " .. tostring(reason or "not connected"))
    end
end

local function is_checked(location_id)
    if AP == nil or AP.APClient == nil then return false end
    local checked = AP.APClient.checked_locations
    if type(checked) ~= "table" then return false end
    for _, id in pairs(checked) do
        if id == location_id then return true end
    end
    return false
end

local function classification(flags)
    flags = tonumber(flags) or 0
    local labels = {}
    if (flags & 1) ~= 0 then labels[#labels + 1] = "progression" end
    if (flags & 2) ~= 0 then labels[#labels + 1] = "useful" end
    if (flags & 4) ~= 0 then labels[#labels + 1] = "trap" end
    if #labels == 0 then return "filler" end
    return table.concat(labels, "+")
end

local function resolve_reward(network_item)
    if AP == nil or AP.APClient == nil or type(network_item) ~= "table" then
        return "?", "?", "?"
    end

    local player = tonumber(network_item.player)
    local game = nil
    local player_name = nil
    if player ~= nil then
        game = safe("get_player_game", function()
            return AP.APClient:get_player_game(player)
        end)
        player_name = safe("get_player_alias", function()
            return AP.APClient:get_player_alias(player)
        end)
    end

    local item_name = safe("get_item_name", function()
        return AP.APClient:get_item_name(network_item.item, game)
    end)

    return tostring(item_name or network_item.item or "?"),
        tostring(player_name or player or "?"),
        classification(network_item.flags)
end

local function rebuild_quest_index()
    quest_by_location_id = {}
    sorted_quests = {}

    if not ap_ready() or type(AP.slot_data) ~= "table" then
        return false
    end

    local locations = AP.slot_data.quest_locations
    local categories = AP.slot_data.quest_categories
    if type(locations) ~= "table" then
        last_status = "Seed has no quest_locations slot data"
        return false
    end
    if type(categories) ~= "table" then categories = {} end

    for quest_key, location_name in pairs(locations) do
        local quest_id = tonumber(quest_key)
        if quest_id ~= nil and type(location_name) == "string" then
            local location_id = safe("get_location_id", function()
                return AP.APClient:get_location_id(location_name)
            end)
            if type(location_id) == "number" and location_id > 0 then
                local category = categories[quest_key] or categories[tostring(quest_id)] or "unknown"
                local row = {
                    quest_id = quest_id,
                    location_id = location_id,
                    location_name = location_name,
                    category = tostring(category),
                }
                quest_by_location_id[location_id] = row
                sorted_quests[#sorted_quests + 1] = row
            end
        end
    end

    table.sort(sorted_quests, function(a, b)
        return a.quest_id < b.quest_id
    end)

    last_status = string.format("Indexed %d enabled quest checks", #sorted_quests)
    return #sorted_quests > 0
end

local function visible_quests()
    local result = {}
    for _, quest in ipairs(sorted_quests) do
        if scout_mode == "all" or quest.category == "main" then
            result[#result + 1] = quest
        end
    end
    return result
end

local function scout_visible()
    if not ap_ready() then
        last_status = "Archipelago is not ready / slot not connected"
        return
    end

    if #sorted_quests == 0 and not rebuild_quest_index() then
        return
    end

    local quests = visible_quests()
    local ids = {}
    for _, quest in ipairs(quests) do
        ids[#ids + 1] = quest.location_id
    end

    if #ids == 0 then
        last_status = "No quest locations match the current filter"
        return
    end

    local queued = safe("LocationScouts", function()
        -- create_as_hint = 0: inspect only, do not create/broadcast hints.
        return AP.APClient:LocationScouts(ids, 0)
    end)

    if queued == true then
        last_status = string.format("Scout request queued for %d %s quest checks", #ids, scout_mode)
        info(last_status)
    else
        last_status = "LocationScouts was not queued"
    end
end

local function on_location_info(items)
    if type(items) ~= "table" or not ap_ready() then return end

    local count = 0
    for _, network_item in pairs(items) do
        if type(network_item) == "table" then
            local location_id = tonumber(network_item.location)
            if location_id ~= nil and quest_by_location_id[location_id] ~= nil then
                rewards_by_location_id[location_id] = network_item
                count = count + 1
            end
        end
    end

    last_status = string.format("Received %d quest reward mappings", count)
    info(last_status)
end

local function ensure_location_info_handler()
    if AP == nil or AP.APClient == nil then
        installed_client = nil
        handler_installed = false
        return
    end

    if installed_client == AP.APClient and handler_installed then
        return
    end

    installed_client = AP.APClient
    handler_installed = false

    local ok = safe("set_location_info_handler", function()
        AP.APClient:set_location_info_handler(on_location_info)
        return true
    end)

    if ok == true then
        handler_installed = true
        info("LocationInfo debug handler installed")
    end
end

local function reset_for_seed_if_needed()
    local key = current_seed_key()
    if key == nil or key == last_seed_key then return end

    last_seed_key = key
    rewards_by_location_id = {}
    quest_by_location_id = {}
    sorted_quests = {}
    rebuild_quest_index()
    info("Seed changed: " .. key)
end

local function log_visible_mapping()
    if not ap_ready() or last_seed_key == nil then
        last_status = "Cannot write mapping: no connected AP slot"
        info(last_status)
        return
    end

    local quests = visible_quests()
    info(string.format("REWARD_MAP_BEGIN seed=%s filter=%s count=%d", tostring(last_seed_key), scout_mode, #quests))
    for _, quest in ipairs(quests) do
        local reward = rewards_by_location_id[quest.location_id]
        if reward == nil then
            info(string.format(
                "REWARD_MAP quest=%d category=%s checked=%s location=%s -> <not scouted>",
                quest.quest_id, quest.category, tostring(is_checked(quest.location_id)), quest.location_name
            ))
        else
            local item_name, player_name, class = resolve_reward(reward)
            info(string.format(
                "REWARD_MAP quest=%d category=%s checked=%s location=%s -> item=%s receiver=%s class=%s",
                quest.quest_id, quest.category, tostring(is_checked(quest.location_id)),
                quest.location_name, item_name, player_name, class
            ))
        end
    end
    info("REWARD_MAP_END")
end

re.on_frame(function()
    ensure_location_info_handler()

    local ready = ap_ready()
    if ready then
        reset_for_seed_if_needed()
    elseif was_ready or (AP ~= nil and not AP.slot_connected and last_seed_key ~= nil) then
        clear_seed_state("Waiting for a valid Archipelago slot connection")
    end
    was_ready = ready
end)

re.on_draw_ui(function()
    if not imgui.tree_node("MHWilds AP - Step 10 Reward Scout [DEBUG]") then
        return
    end

    imgui.text("DEBUG ONLY - reveals item placement for the connected seed")
    imgui.text("Read-only: this tool does NOT complete quest checks")
    imgui.text("Status: " .. tostring(last_status))
    imgui.text("Seed/slot: " .. tostring(last_seed_key or "-"))

    imgui.separator()

    if imgui.button("Main quests only") then
        scout_mode = "main"
    end
    imgui.same_line()
    if imgui.button("All enabled quests") then
        scout_mode = "all"
    end
    imgui.text("Filter: " .. scout_mode)

    if imgui.button("Scout rewards") then
        scout_visible()
    end
    imgui.same_line()
    if imgui.button("Write mapping to REFramework log") then
        log_visible_mapping()
    end

    imgui.separator()

    local shown = 0
    local mapped = 0
    for _, quest in ipairs(visible_quests()) do
        shown = shown + 1
        local reward = rewards_by_location_id[quest.location_id]
        local checked = is_checked(quest.location_id) and "CHECKED" or "open"

        if reward == nil then
            imgui.text(string.format(
                "Q%d [%s] [%s] %s -> <click Scout rewards>",
                quest.quest_id, quest.category, checked, quest.location_name
            ))
        else
            mapped = mapped + 1
            local item_name, player_name, class = resolve_reward(reward)
            imgui.text(string.format(
                "Q%d [%s] [%s] %s -> %s -> %s (%s)",
                quest.quest_id, quest.category, checked, quest.location_name,
                item_name, player_name, class
            ))
        end
    end

    imgui.separator()
    imgui.text(string.format("Displayed: %d | Scouted: %d", shown, mapped))
    imgui.tree_pop()
end)

info("Loaded debug reward scout; no LocationChecks will be sent by this tool")
