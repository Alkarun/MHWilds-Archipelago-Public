-- Monster Hunter Wilds Archipelago - global Archipelago room feed
--
-- Archipelago broadcasts PrintJSON messages for item transfers and hints.
-- This module turns those server events into the already-validated Wilds HUD.
--
-- ItemSend: simple native system message for all room transfers.
-- Hint: titled native Archipelago notification, regardless of where the hint
-- was requested (website, TextClient, another compatible client, or in-game).
-- If the hinted location belongs to this Wilds slot, a read-only scout is also
-- requested so Tracker.lua can mark that quest HINTED without checking it.
--
-- Display/scout only: no save/inventory state and no LocationChecks are used.

local Feed = {
    AP = nil,
    Notifications = nil,
    initialized = false,
    installed = false,
    item_sends = 0,
    hints = 0,
    hint_scout_syncs = 0,
    skipped = 0,
    last_error = nil,
}

local PREFIX = "[MHWildsAP NetworkFeed] "

local function info(message)
    log.info(PREFIX .. tostring(message))
end

local function err(message)
    Feed.last_error = tostring(message)
    log.error(PREFIX .. tostring(message))
end

local function quiet(fn)
    local ok, value = pcall(fn)
    if not ok then return nil end
    return value
end

local function display_item_name(name)
    if name == "Progressive Weapon Rarity" then return "Progressive Weapon" end
    if name == "Progressive Armor Rarity" then return "Progressive Armor" end
    return name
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

local function player_alias(slot)
    local client = Feed.AP and Feed.AP.APClient or nil
    if client == nil or type(slot) ~= "number" then return nil end

    local alias = quiet(function() return client:get_player_alias(slot) end)
    if type(alias) == "string" and alias ~= "" and alias ~= "Unknown" then
        return alias
    end
    return "Player " .. tostring(slot)
end

local function player_game(slot)
    local client = Feed.AP and Feed.AP.APClient or nil
    if client == nil or type(slot) ~= "number" then return nil end
    local game = quiet(function() return client:get_player_game(slot) end)
    if type(game) ~= "string" or game == "" or game == "Unknown" then return nil end
    return game
end

local function item_name(item_id, receiving_slot)
    local client = Feed.AP and Feed.AP.APClient or nil
    if client == nil or type(item_id) ~= "number" then return nil end

    -- Item IDs are interpreted in the receiver's game namespace.
    local game = player_game(receiving_slot)
    local name = quiet(function() return client:get_item_name(item_id, game) end)
    if type(name) ~= "string" or name == "" or name == "Unknown" then
        name = quiet(function() return client:get_item_name(item_id, nil) end)
    end
    if type(name) ~= "string" or name == "" or name == "Unknown" then
        return "Item " .. tostring(item_id)
    end
    return display_item_name(name)
end

local function location_name(location_id, finding_slot)
    local client = Feed.AP and Feed.AP.APClient or nil
    if client == nil or type(location_id) ~= "number" then return nil end

    -- Location IDs are interpreted in the finding/location-owner game.
    local game = player_game(finding_slot)
    local name = quiet(function() return client:get_location_name(location_id, game) end)
    if type(name) ~= "string" or name == "" or name == "Unknown" then
        name = quiet(function() return client:get_location_name(location_id, nil) end)
    end
    if type(name) ~= "string" or name == "" or name == "Unknown" then
        return "Location " .. tostring(location_id)
    end
    return name
end

local function short_location_name(name)
    name = tostring(name or "?")
    local stripped = name:match("^Clear Quest %d+: (.+)$")
    return stripped or name
end

local function handle_item_send(extra)
    local network_item = extra.item
    local receiving = tonumber(extra.receiving)
    local sending = type(network_item) == "table" and tonumber(network_item.player) or nil
    local item_id = type(network_item) == "table" and tonumber(network_item.item) or nil

    if receiving == nil or sending == nil or item_id == nil then
        Feed.skipped = Feed.skipped + 1
        info("ITEM_SEND_SKIPPED malformed PrintJSON ItemSend")
        return
    end

    local source_name = player_alias(sending) or ("Player " .. tostring(sending))
    local target_name = player_alias(receiving) or ("Player " .. tostring(receiving))
    local reward_name = item_name(item_id, receiving) or ("Item " .. tostring(item_id))
    local text = string.format("%s a envoyé %s à %s", source_name, reward_name, target_name)

    local options = {}
    local location = type(network_item) == "table" and tonumber(network_item.location) or nil
    if location ~= nil then
        options.dedupe_key = string.format(
            "item_send:%d:%d:%d:%d",
            sending, receiving, item_id, location
        )
        options.dedupe_frames = 5
    end

    local shown = false
    if type(Feed.Notifications) == "table"
        and type(Feed.Notifications.show_info) == "function" then
        shown = Feed.Notifications.show_info(text, options) == true
    end

    Feed.item_sends = Feed.item_sends + 1
    info(string.format(
        "ITEM_SEND_NOTICE count=%d source=%s item=%s target=%s shown=%s",
        Feed.item_sends,
        tostring(source_name),
        tostring(reward_name),
        tostring(target_name),
        tostring(shown)
    ))
end

local function sync_own_hint_to_tracker(location_id, finding_slot)
    local client = Feed.AP and Feed.AP.APClient or nil
    if client == nil or location_id == nil or finding_slot == nil then return false end

    local own_slot = quiet(function() return client:get_player_number() end)
    if tonumber(own_slot) ~= tonumber(finding_slot) then return false end

    local queued = quiet(function()
        -- Mode 0 is a pure scout/read. It never creates a hint and never checks
        -- the location. Tracker's LocationInfo handler consumes the reply.
        return client:LocationScouts({location_id}, 0)
    end)
    if queued == true then
        Feed.hint_scout_syncs = Feed.hint_scout_syncs + 1
        info("HINT_TRACKER_SYNC location=" .. tostring(location_id))
        return true
    end
    return false
end

local function handle_hint(extra)
    local network_item = extra.item
    local receiving = tonumber(extra.receiving)
    local finding = type(network_item) == "table" and tonumber(network_item.player) or nil
    local item_id = type(network_item) == "table" and tonumber(network_item.item) or nil
    local location_id = type(network_item) == "table" and tonumber(network_item.location) or nil
    local flags = type(network_item) == "table" and tonumber(network_item.flags) or 0

    if receiving == nil or finding == nil or item_id == nil or location_id == nil then
        Feed.skipped = Feed.skipped + 1
        info("HINT_SKIPPED malformed PrintJSON Hint")
        return
    end

    local reward_name = item_name(item_id, receiving) or ("Item " .. tostring(item_id))
    local target_name = player_alias(receiving) or ("Player " .. tostring(receiving))
    local finder_name = player_alias(finding) or ("Player " .. tostring(finding))
    local where = short_location_name(location_name(location_id, finding))
    local class = classification(flags)
    local found = extra.found == true

    local body = string.format(
        "%s\n%s -> %s [%s]",
        where,
        reward_name,
        target_name,
        class
    )
    if found then body = body .. "\nAlready found" end
    if finding ~= receiving then body = body .. "\nAt: " .. finder_name end

    local shown = false
    if type(Feed.Notifications) == "table"
        and type(Feed.Notifications.show_progression) == "function" then
        -- Tracker uses this exact dedupe key for hints requested in-game, so a
        -- server PrintJSON + LocationInfo pair results in one visible toast.
        shown = Feed.Notifications.show_progression("ARCHIPELAGO HINT", body, {
            dedupe_key = "hint_result:" .. tostring(location_id),
            dedupe_frames = 120,
        }) == true
    end

    sync_own_hint_to_tracker(location_id, finding)

    Feed.hints = Feed.hints + 1
    info(string.format(
        "HINT_NOTICE count=%d location=%d finding=%s item=%s receiving=%s found=%s shown=%s",
        Feed.hints,
        location_id,
        tostring(finder_name),
        tostring(reward_name),
        tostring(target_name),
        tostring(found),
        tostring(shown)
    ))
end

local function on_print_json(_message, extra)
    if type(extra) ~= "table" then return end
    if extra.type == "ItemSend" then
        handle_item_send(extra)
    elseif extra.type == "Hint" then
        handle_hint(extra)
    end
end

local function install_handler()
    local client = Feed.AP and Feed.AP.APClient or nil
    if client == nil then
        Feed.installed = false
        return false
    end

    local ok, install_error = pcall(function()
        client:set_print_json_handler(on_print_json)
    end)
    if not ok then
        Feed.installed = false
        err("set_print_json_handler failed: " .. tostring(install_error))
        return false
    end

    Feed.installed = true
    info("PRINT_JSON_HANDLER installed; ItemSend + Hint room feed enabled")
    return true
end

function Feed.initialize(ap_core, notifications_module)
    if Feed.initialized then return end
    Feed.AP = ap_core
    Feed.Notifications = notifications_module

    -- Core installs a no-op PrintJSON handler when the AP client is created.
    -- Replace it only after slot connection, and repeat this for each reconnect
    -- because reconnecting creates a fresh APClient instance.
    ap_core.add_slot_connected_handler(function(_slot_data)
        install_handler()
    end)

    Feed.initialized = true
    info("Global ItemSend + Hint feed initialized")
end

function Feed.draw_ui()
    imgui.text("AP room feed: " .. (Feed.installed and "active" or "waiting for slot"))
    imgui.text("ItemSend messages observed: " .. tostring(Feed.item_sends))
    imgui.text("Hint messages observed: " .. tostring(Feed.hints))
    if Feed.hint_scout_syncs > 0 then
        imgui.text("Own hints synchronized to tracker: " .. tostring(Feed.hint_scout_syncs))
    end
    if Feed.skipped > 0 then
        imgui.text("Malformed room messages skipped: " .. tostring(Feed.skipped))
    end
    if Feed.last_error ~= nil then
        imgui.text("Room feed error: " .. tostring(Feed.last_error))
    end
end

return Feed
