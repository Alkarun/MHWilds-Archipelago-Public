-- Monster Hunter Wilds Archipelago - received item handling
-- Step 11: durable ReceivedItems + logical progression + physical filler journal.

local Items = {
    AP = nil,
    Rewards = nil,
    Notifications = nil,
    room_reset_suspected = false,
    held = {},
    pending_effects = {},
    effect_in_flight = false,
    frame = 0,
    last_received_index = -1,
    history_regression_warned = false,
    state_key = nil,
    initialized = false,
    goal_sent = false,
    goal_retry_pending = false,
    state_file = "MHWildsAP_items.json",
    progression = {
        starting_weapon_rarity = 1,
        starting_armor_rarity = 1,
        max_weapon_rarity = 8,
        max_armor_rarity = 8,
        talismans_follow_armor_rarity = true,
    },
}

local PROGRESSIVE_WEAPON_RARITY = "Progressive Weapon Rarity"
local PROGRESSIVE_ARMOR_RARITY = "Progressive Armor Rarity"
local RETRY_FRAMES = 300

local function info(message)
    log.info("[MHWildsAP Items] " .. tostring(message))
end

local function err(message)
    log.error("[MHWildsAP Items] " .. tostring(message))
end

local function safe(label, fn)
    local ok, value = pcall(fn)
    if not ok then
        err(label .. ": " .. tostring(value))
        return nil, false
    end
    return value, true
end

local function clamp(value, minimum, maximum)
    value = tonumber(value) or minimum
    if value < minimum then return minimum end
    if value > maximum then return maximum end
    return value
end

local function configure_progression(slot_data)
    local source = type(slot_data) == "table" and slot_data.progression or nil
    if type(source) ~= "table" then
        info("No progression slot_data; using conservative rarity defaults")
        return
    end

    local start_weapon = tonumber(source.starting_weapon_rarity) or 1
    local start_armor = tonumber(source.starting_armor_rarity) or 1
    local max_weapon = tonumber(source.max_weapon_rarity) or 8
    local max_armor = tonumber(source.max_armor_rarity) or 8

    if max_weapon < start_weapon then max_weapon = start_weapon end
    if max_armor < start_armor then max_armor = start_armor end

    Items.progression = {
        starting_weapon_rarity = start_weapon,
        starting_armor_rarity = start_armor,
        max_weapon_rarity = max_weapon,
        max_armor_rarity = max_armor,
        talismans_follow_armor_rarity = source.talismans_follow_armor_rarity ~= false,
    }

    info(string.format(
        "PROGRESSION_CONFIG weapon=R%d->R%d armor=R%d->R%d legacy_talismans_follow_armor=%s talisman_restriction=false",
        Items.progression.starting_weapon_rarity,
        Items.progression.max_weapon_rarity,
        Items.progression.starting_armor_rarity,
        Items.progression.max_armor_rarity,
        tostring(Items.progression.talismans_follow_armor_rarity)
    ))
end

local function load_state_file()
    local file = io.open(Items.state_file, "rb")
    if file == nil then return {} end

    local size = file:seek("end") or 0
    file:close()
    if size == 0 then return {} end

    local ok, data = pcall(function()
        return json.load_file(Items.state_file)
    end)
    if not ok or type(data) ~= "table" then
        err("Could not read item state; starting with empty state")
        return {}
    end
    return data
end

local function save_state_file(data)
    local ok, result = pcall(function()
        return json.dump_file(Items.state_file, data, 4)
    end)
    if not ok or result == false then
        err("Could not save " .. Items.state_file)
        return false
    end
    return true
end

local function make_state_key()
    if Items.AP == nil or Items.AP.APClient == nil then return nil end

    local seed = safe("get_seed", function()
        return Items.AP.APClient:get_seed()
    end)
    local slot = safe("get_slot", function()
        return Items.AP.APClient:get_slot()
    end)

    if type(seed) ~= "string" or seed == "" then return nil end
    if type(slot) ~= "string" or slot == "" then return nil end
    return seed .. "::" .. slot
end

local function has_legacy_unresolved_items(held)
    if type(held) ~= "table" then return false end
    for name, count in pairs(held) do
        if type(name) == "string"
            and name:match("^item_id=%d+$") ~= nil
            and (tonumber(count) or 0) > 0 then
            return true
        end
    end
    return false
end

local function pending_count()
    local count = 0
    for _, entry in pairs(Items.pending_effects) do
        if type(entry) == "table" then count = count + 1 end
    end
    return count
end

local function normalize_pending_effects(raw)
    local normalized = {}
    if type(raw) ~= "table" then return normalized end

    for key, value in pairs(raw) do
        if type(value) == "table" and type(value.name) == "string" then
            local index = tonumber(value.index) or tonumber(key)
            if index ~= nil then
                normalized[tostring(index)] = {
                    index = index,
                    name = value.name,
                    component_index = math.max(1, tonumber(value.component_index) or 1),
                    from_player = value.from_player,
                    location = value.location,
                    retry_after_frame = 0,
                }
            end
        end
    end
    return normalized
end

local function load_seed_state()
    Items.state_key = make_state_key()
    Items.last_received_index = -1
    Items.history_regression_warned = false
    Items.room_reset_suspected = false
    Items.held = {}
    Items.pending_effects = {}
    Items.effect_in_flight = false
    Items.goal_sent = false
    Items.goal_retry_pending = false

    if Items.state_key == nil then
        info("No seed/slot key yet; item state not loaded")
        return
    end

    local data = load_state_file()
    local seed_state = data[Items.state_key]
    if type(seed_state) ~= "table" then
        info("New item state: " .. Items.state_key)
        return
    end

    if type(seed_state.last_received_index) == "number" then
        Items.last_received_index = seed_state.last_received_index
    end
    if type(seed_state.held) == "table" then
        Items.held = seed_state.held
    end
    Items.pending_effects = normalize_pending_effects(seed_state.pending_effects)

    -- Step 5 pre-fix stored unresolved names like "item_id=9500000" and
    -- advanced the ReceivedItems index. No Wilds effect was applied for those
    -- placeholders, so it is safe to discard that local cache and replay once.
    if has_legacy_unresolved_items(Items.held) then
        info("STATE_MIGRATION: unresolved item_id placeholders found; replaying ReceivedItems")
        Items.last_received_index = -1
        Items.held = {}
        Items.pending_effects = {}
        data[Items.state_key] = {
            last_received_index = -1,
            held = {},
            pending_effects = {},
        }
        save_state_file(data)
    end

    if (tonumber(Items.held["Victory"]) or 0) > 0 then
        Items.goal_retry_pending = true
    end

    info(string.format(
        "Loaded state key=%s last_index=%d weapon_rarity=R%d armor_rarity=R%d pending_effects=%d",
        Items.state_key,
        Items.last_received_index,
        Items.get_weapon_rarity(),
        Items.get_armor_rarity(),
        pending_count()
    ))
end

local function persist_seed_state()
    if Items.state_key == nil then return false end

    local data = load_state_file()
    data[Items.state_key] = {
        last_received_index = Items.last_received_index,
        held = Items.held,
        pending_effects = Items.pending_effects,
    }
    return save_state_file(data)
end

local function resolve_item_name(item_id)
    if Items.AP == nil or Items.AP.APClient == nil then return nil end

    local name = safe("get_item_name", function()
        return Items.AP.APClient:get_item_name(item_id, nil)
    end)
    if type(name) ~= "string" or name == "" then return nil end
    return name
end

local function send_goal()
    if Items.AP == nil or Items.AP.APClient == nil or not Items.AP.slot_connected then
        return false
    end

    local goal_status = 30
    if Items.AP.AP ~= nil
        and type(Items.AP.AP.ClientStatus) == "table"
        and Items.AP.AP.ClientStatus.GOAL ~= nil then
        goal_status = Items.AP.AP.ClientStatus.GOAL
    end

    local ok, queued = pcall(function()
        return Items.AP.APClient:StatusUpdate(goal_status)
    end)
    if not ok then
        err("StatusUpdate(GOAL): " .. tostring(queued))
        return false
    end
    if queued ~= true then
        err("StatusUpdate(GOAL) was not queued")
        return false
    end

    Items.goal_sent = true
    Items.goal_retry_pending = false
    info("GOAL_SENT")
    return true
end

local function log_progression_update(name)
    if name == PROGRESSIVE_WEAPON_RARITY then
        info(string.format(
            "PROGRESSION_UPDATE weapon_rarity=R%d/R%d copies=%d",
            Items.get_weapon_rarity(),
            Items.progression.max_weapon_rarity,
            Items.count(PROGRESSIVE_WEAPON_RARITY)
        ))
        return true
    end

    if name == PROGRESSIVE_ARMOR_RARITY then
        info(string.format(
            "PROGRESSION_UPDATE armor_rarity=R%d/R%d copies=%d talisman_restriction=false",
            Items.get_armor_rarity(),
            Items.progression.max_armor_rarity,
            Items.count(PROGRESSIVE_ARMOR_RARITY)
        ))
        return true
    end

    return false
end

local function apply_logical_item(item, name)
    Items.held[name] = (tonumber(Items.held[name]) or 0) + 1

    info(string.format(
        "ITEM_APPLY index=%s item=%s id=%s from_player=%s location=%s",
        tostring(item.index), tostring(name), tostring(item.item),
        tostring(item.player), tostring(item.location)
    ))

    if name == "Victory" then
        if not Items.goal_sent then
            Items.goal_retry_pending = true
            if not send_goal() then
                info("GOAL_DEFERRED: will retry while slot remains connected")
            end
        else
            info("Victory already marked as goal for this connection")
        end
    elseif not log_progression_update(name) then
        info("ITEM_EFFECT_NONE name=" .. tostring(name))
    end
end

local function queue_physical_item(item, name, index)
    local key = tostring(index)
    if Items.pending_effects[key] == nil then
        Items.pending_effects[key] = {
            index = index,
            name = name,
            component_index = 1,
            from_player = item.player,
            location = item.location,
            retry_after_frame = 0,
        }
    end

    local previous_index = Items.last_received_index
    Items.last_received_index = index
    if not persist_seed_state() then
        Items.last_received_index = previous_index
        Items.pending_effects[key] = nil
        return false
    end

    info(string.format(
        "ITEM_EFFECT_JOURNALED index=%d name=%s components=%d",
        index, name, Items.Rewards.component_count(name)
    ))
    return true
end

local function sorted_pending_entries()
    local rows = {}
    for key, entry in pairs(Items.pending_effects) do
        if type(entry) == "table" then
            rows[#rows + 1] = { key = key, entry = entry }
        end
    end
    table.sort(rows, function(a, b)
        return (tonumber(a.entry.index) or math.huge) < (tonumber(b.entry.index) or math.huge)
    end)
    return rows
end

local function process_pending_effects()
    if Items.effect_in_flight or Items.Rewards == nil then return end

    for _, row in ipairs(sorted_pending_entries()) do
        local entry = row.entry
        if Items.frame >= (tonumber(entry.retry_after_frame) or 0) then
            local allowed, reason = Items.Rewards.can_apply(entry.name, Items, false)
            if allowed then
                local component_index = math.max(1, tonumber(entry.component_index) or 1)
                local component_count = Items.Rewards.component_count(entry.name)
                if component_count <= 0 then
                    err("PENDING_EFFECT_INVALID name=" .. tostring(entry.name))
                    entry.retry_after_frame = Items.frame + RETRY_FRAMES
                    persist_seed_state()
                    return
                end

                Items.effect_in_flight = true
                local queued = Items.Rewards.enqueue_component(entry.name, component_index, function(success, detail)
                    Items.effect_in_flight = false
                    local current = Items.pending_effects[row.key]
                    if current == nil then return end

                    if success then
                        current.component_index = component_index + 1
                        current.retry_after_frame = 0
                        if current.component_index > component_count then
                            Items.held[current.name] = (tonumber(Items.held[current.name]) or 0) + 1
                            Items.pending_effects[row.key] = nil
                            info(string.format(
                                "ITEM_EFFECT_COMPLETE index=%d name=%s",
                                tonumber(current.index) or -1, tostring(current.name)
                            ))
                        else
                            info(string.format(
                                "ITEM_EFFECT_PROGRESS index=%d name=%s next_component=%d/%d",
                                tonumber(current.index) or -1,
                                tostring(current.name),
                                current.component_index,
                                component_count
                            ))
                        end
                        persist_seed_state()
                    else
                        current.retry_after_frame = Items.frame + RETRY_FRAMES
                        err(string.format(
                            "ITEM_EFFECT_RETRY index=%d name=%s component=%d detail=%s",
                            tonumber(current.index) or -1,
                            tostring(current.name),
                            component_index,
                            tostring(detail)
                        ))
                        persist_seed_state()
                    end
                end)

                if not queued then
                    Items.effect_in_flight = false
                    entry.retry_after_frame = Items.frame + RETRY_FRAMES
                    err("ITEM_EFFECT_QUEUE_FAILED name=" .. tostring(entry.name))
                    persist_seed_state()
                end
                return
            elseif reason ~= nil and entry.last_defer_reason ~= reason then
                entry.last_defer_reason = reason
                info(string.format(
                    "ITEM_EFFECT_DEFERRED index=%d name=%s reason=%s",
                    tonumber(entry.index) or -1, tostring(entry.name), tostring(reason)
                ))
            end
        end
    end
end

local function normalize_items(items)
    local ordered = {}
    if type(items) ~= "table" then return ordered end

    for _, item in ipairs(items) do
        if type(item) == "table" then ordered[#ordered + 1] = item end
    end

    table.sort(ordered, function(a, b)
        local ai = tonumber(a.index) or math.huge
        local bi = tonumber(b.index) or math.huge
        return ai < bi
    end)
    return ordered
end

-- Archipelago may send the complete ReceivedItems history again on reconnect.
-- A legacy/stale PC can have last_received_index=5 with NO logical items held:
-- blindly skipping indices 0..5 would leave R1/R1 forever on that PC.
-- Reconcile logical ownership only when the server supplied every index
-- [0, last_received_index]. Preserve physical rewards and their pending journal
-- so reconnecting can NEVER grant a consumable pack twice.
local function reconcile_logical_from_complete_history(ordered)
    local last_index = Items.last_received_index
    if Items.state_key == nil or last_index < 0
        or Items.Rewards == nil or type(Items.Rewards.is_reward) ~= "function"
        or #ordered < last_index + 1 then
        return
    end

    local expected = {}
    local next_index = 0
    for _, item in ipairs(ordered) do
        local index = tonumber(item.index)
        if index ~= nil and index <= last_index then
            if index ~= next_index or type(item.item) ~= "number" then
                return -- not a complete contiguous authoritative history
            end
            local name = resolve_item_name(item.item)
            if name == nil then
                return -- never repair from unresolved item IDs
            end
            if not Items.Rewards.is_reward(name) then
                expected[name] = (expected[name] or 0) + 1
            end
            next_index = next_index + 1
        end
    end
    if next_index ~= last_index + 1 then return end

    local repaired = {}
    for name, count in pairs(Items.held) do
        if Items.Rewards.is_reward(name) then
            repaired[name] = count -- physical items: keep durable grant history
        end
    end
    for name, count in pairs(expected) do
        repaired[name] = count
    end

    local different = false
    for name, count in pairs(repaired) do
        if (tonumber(Items.held[name]) or 0) ~= (tonumber(count) or 0) then
            different = true
            break
        end
    end
    if not different then
        for name, count in pairs(Items.held) do
            if (tonumber(repaired[name]) or 0) ~= (tonumber(count) or 0) then
                different = true
                break
            end
        end
    end
    if not different then return end

    local old_weapon = Items.get_weapon_rarity()
    local old_armor = Items.get_armor_rarity()
    local previous = Items.held
    Items.held = repaired
    if not persist_seed_state() then
        Items.held = previous
        err("ITEM_STATE_RECONCILE_FAILED: could not persist server history")
        return
    end

    if (tonumber(Items.held["Victory"]) or 0) > 0 and not Items.goal_sent then
        Items.goal_retry_pending = true
    end
    info(string.format(
        "ITEM_STATE_RECONCILED source=complete_received_history last_index=%d weapon=R%d->R%d armor=R%d->R%d physical_preserved=true",
        last_index, old_weapon, Items.get_weapon_rarity(),
        old_armor, Items.get_armor_rarity()
    ))
end

function Items.initialize(ap_core, rewards_native, notifications)
    Items.AP = ap_core
    Items.Rewards = rewards_native
    Items.Notifications = notifications

    ap_core.add_slot_connected_handler(function(slot_data)
        configure_progression(slot_data)
        load_seed_state()
        Items.initialized = true
    end)

    ap_core.add_items_received_handler(function(items)
        Items.on_received(items)
    end)
end

function Items.on_received(items)
    if not Items.initialized then
        load_seed_state()
        Items.initialized = true
    end

    local ordered = normalize_items(items)
    if #ordered == 0 then return end

    reconcile_logical_from_complete_history(ordered)

    -- A reset AP room using the SAME seed/slot can have a shorter authoritative
    -- item history than the previous room's local journal. This is not the
    -- normal duplicate replay. Do not automatically erase logical state or
    -- replay physical rewards: that requires an explicit new-room reset.
    -- Log once so the player can distinguish a real Progressive from a
    -- re-sent older item whose index has already been journaled.
    if not Items.history_regression_warned
        and Items.last_received_index >= 1
        and tonumber(ordered[1].index) == 0
        and #ordered <= Items.last_received_index
        and tonumber(ordered[#ordered].index) == #ordered - 1 then
        Items.history_regression_warned = true
        Items.room_reset_suspected = true
        err(string.format(
            "ITEM_HISTORY_SHORTER_THAN_LOCAL local_last_index=%d server_count=%d possible_new_room_same_seed=true manual_reset_required=true physical_rewards_untouched=true action=close_game_preview_then_apply_RESET_AP_NEW_ROOM",
            Items.last_received_index, #ordered
        ))
        -- This is a heuristic: AP can replay a partial ReceivedItems batch after
        -- a normal reconnect. Never silently reset journals or grant items twice.
        -- Keep the warning visible in the REFramework UI until the next connect.
        if Items.Notifications ~= nil
            and type(Items.Notifications.show_error) == "function" then
            Items.Notifications.show_error(
                "Server item history is shorter than local history. If you created a NEW room with the SAME seed, close Wilds, preview RESET_AP_NEW_ROOM.cmd, then run -Apply. Do NOT reset on ordinary reconnect.",
                {
                    title = "POSSIBLE NEW AP ROOM",
                    duration = 12,
                    dedupe_key = "possible_new_room_same_seed:" .. tostring(Items.state_key or ""),
                    dedupe_frames = 3600,
                }
            )
        end
    end

    for _, item in ipairs(ordered) do
        local index = tonumber(item.index)
        if index == nil then
            err("ITEM_SKIPPED: missing ReceivedItems index")
        elseif index <= Items.last_received_index then
            info(string.format("ITEM_DUPLICATE index=%d last_index=%d", index, Items.last_received_index))
        elseif type(item.item) ~= "number" then
            err("ITEM_SKIPPED: ReceivedItems item id is not numeric")
        else
            local name = resolve_item_name(item.item)
            if name == nil then
                err("ITEM_DEFERRED: unresolved item id=" .. tostring(item.item))
                return
            end

            if Items.Rewards ~= nil and Items.Rewards.is_reward(name) then
                if not queue_physical_item(item, name, index) then
                    err("ITEM_DEFERRED: could not persist physical reward journal")
                    return
                end
            else
                apply_logical_item(item, name)
                Items.last_received_index = index
                if not persist_seed_state() then
                    err("ITEM_STATE_PERSIST_FAILED index=" .. tostring(index))
                    return
                end
            end
        end
    end
end

function Items.update()
    Items.frame = Items.frame + 1
    if Items.goal_retry_pending and not Items.goal_sent then send_goal() end
    process_pending_effects()
end

function Items.has(name)
    return (tonumber(Items.held[name]) or 0) > 0
end

function Items.count(name)
    return tonumber(Items.held[name]) or 0
end

function Items.get_weapon_rarity()
    local start = Items.progression.starting_weapon_rarity
    local maximum = Items.progression.max_weapon_rarity
    return clamp(start + Items.count(PROGRESSIVE_WEAPON_RARITY), start, maximum)
end

function Items.get_armor_rarity()
    local start = Items.progression.starting_armor_rarity
    local maximum = Items.progression.max_armor_rarity
    return clamp(start + Items.count(PROGRESSIVE_ARMOR_RARITY), start, maximum)
end

-- Legacy read-only helper for 0.0.24 slot data. No AP equip/quest gate is
-- allowed to consume this number: talismans remain vanilla/unrestricted.
function Items.get_talisman_rarity()
    if Items.progression.talismans_follow_armor_rarity then
        return Items.get_armor_rarity()
    end
    return Items.progression.starting_armor_rarity
end

function Items.draw_warning_ui()
    if Items.room_reset_suspected then
        imgui.text("POSSIBLE NEW AP ROOM (same seed): local item history is longer than server replay.")
        imgui.text("If room changed intentionally: see INSTALL_GUIDE.md (new-room reset).")
        imgui.text("If only reconnecting: do NOT reset AP journals.")
    end
    local pending = pending_count()
    if pending > 0 then
        imgui.text("Physical rewards waiting: " .. tostring(pending))
    end
end

function Items.draw_ui()
    imgui.text("Last received item index: " .. tostring(Items.last_received_index))
    imgui.text("Victory/goal sent this connection: " .. tostring(Items.goal_sent))
    imgui.text("Pending physical rewards: " .. tostring(pending_count()))

    local distinct = 0
    for _, count in pairs(Items.held) do
        if tonumber(count) and tonumber(count) > 0 then distinct = distinct + 1 end
    end
    imgui.text("Distinct AP items held: " .. tostring(distinct))
    imgui.text(string.format(
        "Weapon rarity unlocked: R%d / R%d",
        Items.get_weapon_rarity(), Items.progression.max_weapon_rarity
    ))
    imgui.text(string.format(
        "Armor rarity unlocked: R%d / R%d",
        Items.get_armor_rarity(), Items.progression.max_armor_rarity
    ))
    imgui.text("Talismans: unrestricted (vanilla)")
end

return Items
