local Tracker = {}

local AP = nil
local Items = nil
local Notifications = nil

local rows = {}
local rows_by_location_id = {}
local scouted = {}
local pending_hint_requests = {}
local installed_client = nil
local handler_installed = false
local last_status = "Waiting for Archipelago slot connection"

local category_filter = "all"
local state_filter = "remaining"
local sort_mode = "id"
local search_query = ""
local page = 1
local PAGE_SIZE = 20

local CATEGORY_ORDER = {"main", "free", "event", "arena"}
local CATEGORY_LABELS = {
    main = "Main",
    free = "Free",
    event = "Event",
    arena = "Arena",
}

local function info(message)
    log.info("[MHWildsAP Tracker] " .. tostring(message))
end

local function err(message)
    log.error("[MHWildsAP Tracker] " .. tostring(message))
end

local function safe(label, fn)
    local ok, value = pcall(fn)
    if not ok then
        err(label .. ": " .. tostring(value))
        return nil
    end
    return value
end

local function quiet(fn)
    local ok, value = pcall(fn)
    if not ok then return nil end
    return value
end

local function ap_ready()
    if AP == nil or AP.APClient == nil or not AP.slot_connected then
        return false
    end
    local valid = quiet(function()
        return AP.APClient:is_data_package_valid()
    end)
    return valid == true
end

local function checked_set()
    local result = {}
    if AP == nil or AP.APClient == nil then return result end
    local checked = AP.APClient.checked_locations
    if type(checked) ~= "table" then return result end
    for _, location_id in pairs(checked) do
        local numeric = tonumber(location_id)
        if numeric ~= nil then result[numeric] = true end
    end
    return result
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

local function resolve_network_item(network_item)
    if AP == nil or AP.APClient == nil or type(network_item) ~= "table" then
        return nil
    end

    local player = tonumber(network_item.player)
    local game = nil
    local player_name = nil
    if player ~= nil then
        game = quiet(function() return AP.APClient:get_player_game(player) end)
        player_name = quiet(function() return AP.APClient:get_player_alias(player) end)
    end

    local item_name = quiet(function()
        return AP.APClient:get_item_name(network_item.item, game)
    end)

    return {
        item_name = tostring(item_name or network_item.item or "?"),
        player_name = tostring(player_name or player or "?"),
        class = classification(network_item.flags),
    }
end

local function short_location_name(row)
    if row == nil then return "?" end
    local name = tostring(row.location_name or "?")
    local prefix = "Clear Quest " .. tostring(row.quest_id) .. ": "
    if name:sub(1, #prefix) == prefix then
        return name:sub(#prefix + 1)
    end
    return name
end

local function rebuild(slot_data)
    rows = {}
    rows_by_location_id = {}
    scouted = {}
    pending_hint_requests = {}
    page = 1

    if type(slot_data) ~= "table" or type(slot_data.quest_locations) ~= "table" then
        last_status = "Seed has no quest location table"
        return
    end

    local categories = type(slot_data.quest_categories) == "table" and slot_data.quest_categories or {}
    local randomizer = type(slot_data.quest_randomizer) == "table" and slot_data.quest_randomizer or {}
    local randomizer_entries = type(randomizer.entries) == "table" and randomizer.entries or {}

    for quest_key, location_name in pairs(slot_data.quest_locations) do
        local quest_id = tonumber(quest_key)
        if quest_id ~= nil and type(location_name) == "string" and ap_ready() then
            local location_id = quiet(function()
                return AP.APClient:get_location_id(location_name)
            end)
            if type(location_id) == "number" and location_id > 0 then
                local category = categories[quest_key] or categories[tostring(quest_id)] or "unknown"
                local randomizer_entry = randomizer_entries[quest_key]
                    or randomizer_entries[tostring(quest_id)]
                local runtime_quest_id = type(randomizer_entry) == "table"
                    and tonumber(randomizer_entry.runtime_quest_id) or nil
                local row = {
                    quest_id = quest_id,
                    location_id = location_id,
                    location_name = location_name,
                    category = tostring(category),
                    runtime_quest_id = runtime_quest_id,
                    randomized = runtime_quest_id ~= nil and runtime_quest_id ~= quest_id,
                    runtime_level = type(randomizer_entry) == "table"
                        and tonumber(randomizer_entry.runtime_level) or nil,
                    logical_stage = type(randomizer_entry) == "table"
                        and tonumber(randomizer_entry.logical_stage) or nil,
                    runtime_stage = type(randomizer_entry) == "table"
                        and tonumber(randomizer_entry.runtime_stage) or nil,
                    runtime_category = type(randomizer_entry) == "table"
                        and tostring(randomizer_entry.runtime_category or "") or nil,
                    required_rarity = type(randomizer_entry) == "table"
                        and tonumber(randomizer_entry.required_rarity) or nil,
                }
                rows[#rows + 1] = row
                rows_by_location_id[location_id] = row
            end
        end
    end

    table.sort(rows, function(a, b) return a.quest_id < b.quest_id end)
    last_status = string.format("Indexed %d quest checks", #rows)
    info(last_status)
end

local function notify_hint_result(location_id, row, resolved)
    if pending_hint_requests[location_id] ~= true then return end
    pending_hint_requests[location_id] = nil

    if Notifications ~= nil and type(Notifications.show_progression) == "function" then
        Notifications.show_progression(
            "ARCHIPELAGO HINT",
            string.format(
                "%s\n%s -> %s [%s]",
                short_location_name(row),
                resolved.item_name,
                resolved.player_name,
                resolved.class
            ),
            { dedupe_key = "hint_result:" .. tostring(location_id) }
        )
    end
end

local function on_location_info(items)
    if type(items) ~= "table" then return end
    local received = 0
    for _, network_item in pairs(items) do
        if type(network_item) == "table" then
            local location_id = tonumber(network_item.location)
            local row = location_id ~= nil and rows_by_location_id[location_id] or nil
            if row ~= nil then
                local resolved = resolve_network_item(network_item)
                if resolved ~= nil then
                    scouted[location_id] = resolved
                    notify_hint_result(location_id, row, resolved)
                    received = received + 1
                end
            end
        end
    end
    if received > 0 then
        last_status = string.format("Received %d hint/scout result%s", received, received == 1 and "" or "s")
        info(last_status)
    end
end

local function ensure_location_info_handler()
    if AP == nil or AP.APClient == nil then
        installed_client = nil
        handler_installed = false
        return
    end
    if installed_client == AP.APClient and handler_installed then return end

    installed_client = AP.APClient
    handler_installed = false
    local ok = safe("set_location_info_handler", function()
        AP.APClient:set_location_info_handler(on_location_info)
        return true
    end)
    if ok == true then
        handler_installed = true
        info("LocationInfo handler installed")
    end
end

local function request_hint(row)
    if row == nil or not ap_ready() then
        last_status = "Archipelago is not ready"
        return
    end

    pending_hint_requests[row.location_id] = true
    local queued = safe("LocationScouts hint", function()
        -- create_as_hint = 2 creates/broadcasts only a new hint. It does not
        -- complete the location.
        return AP.APClient:LocationScouts({row.location_id}, 2)
    end)

    if queued == true then
        last_status = "Hint request queued: " .. row.location_name
        info(last_status)
    else
        pending_hint_requests[row.location_id] = nil
        last_status = "Hint request was not queued"
    end
end

local function counts()
    local checked = checked_set()
    local result = {
        total = #rows,
        checked = 0,
        remaining = 0,
        hinted = 0,
        categories = {},
    }
    for _, category in ipairs(CATEGORY_ORDER) do
        result.categories[category] = {total = 0, checked = 0, remaining = 0}
    end

    for _, row in ipairs(rows) do
        local is_checked = checked[row.location_id] == true
        if is_checked then result.checked = result.checked + 1 else result.remaining = result.remaining + 1 end
        if scouted[row.location_id] ~= nil then result.hinted = result.hinted + 1 end
        if result.categories[row.category] == nil then
            result.categories[row.category] = {total = 0, checked = 0, remaining = 0}
        end
        local bucket = result.categories[row.category]
        bucket.total = bucket.total + 1
        if is_checked then bucket.checked = bucket.checked + 1 else bucket.remaining = bucket.remaining + 1 end
    end
    return result, checked
end

local function row_matches_state(row, checked)
    local is_checked = checked[row.location_id] == true
    local is_hinted = scouted[row.location_id] ~= nil
    if state_filter == "all" then return true end
    if state_filter == "checked" then return is_checked end
    if state_filter == "hinted" then return is_hinted end
    return not is_checked
end

local function row_matches_search(row)
    local query = tostring(search_query or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    if query == "" then return true end
    local haystack = string.format("q%d %s %s", row.quest_id, row.category, row.location_name):lower()
    return haystack:find(query, 1, true) ~= nil
end

local function filtered_rows(checked)
    local result = {}
    for _, row in ipairs(rows) do
        if (category_filter == "all" or row.category == category_filter)
            and row_matches_state(row, checked)
            and row_matches_search(row) then
            result[#result + 1] = row
        end
    end

    table.sort(result, function(a, b)
        if sort_mode == "name" then
            local an = tostring(a.location_name):lower()
            local bn = tostring(b.location_name):lower()
            if an == bn then return a.quest_id < b.quest_id end
            return an < bn
        elseif sort_mode == "category" then
            if a.category == b.category then return a.quest_id < b.quest_id end
            return tostring(a.category) < tostring(b.category)
        end
        return a.quest_id < b.quest_id
    end)

    return result
end

local function draw_category_filter_button(label, value)
    local prefix = category_filter == value and "[" or ""
    local suffix = category_filter == value and "]" or ""
    if imgui.button(prefix .. label .. suffix .. "##tracker_category_" .. value) then
        category_filter = value
        page = 1
    end
end

local function draw_state_filter_button(label, value)
    local prefix = state_filter == value and "[" or ""
    local suffix = state_filter == value and "]" or ""
    if imgui.button(prefix .. label .. suffix .. "##tracker_state_" .. value) then
        state_filter = value
        page = 1
    end
end

local function draw_sort_button(label, value)
    local prefix = sort_mode == value and "[" or ""
    local suffix = sort_mode == value and "]" or ""
    if imgui.button(prefix .. label .. suffix .. "##tracker_sort_" .. value) then
        sort_mode = value
        page = 1
    end
end

local function hint_economy()
    if not ap_ready() then return nil end
    local points = quiet(function() return AP.APClient:get_hint_points() end)
    local cost_points = quiet(function() return AP.APClient:get_hint_cost_points() end)
    local cost_percent = quiet(function() return AP.APClient:get_hint_cost_percent() end)
    local check_points = quiet(function() return AP.APClient:get_location_check_points() end)

    points = tonumber(points)
    cost_points = tonumber(cost_points)
    cost_percent = tonumber(cost_percent)
    check_points = tonumber(check_points)
    if points == nil or cost_points == nil then return nil end

    local available = nil
    local points_needed = 0
    if cost_points <= 0 then
        available = "free"
    else
        available = math.floor(points / cost_points)
        if available < 1 then points_needed = math.max(0, cost_points - points) end
    end

    local checks_needed = nil
    if points_needed > 0 and check_points ~= nil and check_points > 0 then
        checks_needed = math.ceil(points_needed / check_points)
    elseif points_needed == 0 then
        checks_needed = 0
    end

    return {
        points = points,
        cost_points = cost_points,
        cost_percent = cost_percent,
        check_points = check_points,
        available = available,
        points_needed = points_needed,
        checks_needed = checks_needed,
    }
end

local function draw_progression_summary()
    local slot_data = AP and AP.slot_data or nil
    local goal = type(slot_data) == "table" and tostring(slot_data.goal or "?") or "?"
    local goal_quest_id = type(slot_data) == "table" and tonumber(slot_data.goal_quest_id) or nil
    local goal_row = goal_quest_id ~= nil and rows_by_location_id[9500000 + goal_quest_id] or nil

    if Items ~= nil and type(Items.get_weapon_rarity) == "function"
        and type(Items.get_armor_rarity) == "function" then
        local max_weapon = tonumber(Items.progression and Items.progression.max_weapon_rarity) or 8
        local max_armor = tonumber(Items.progression and Items.progression.max_armor_rarity) or 8
        imgui.text(string.format(
            "Progression: Weapon R%d/R%d | Armor R%d/R%d | Talismans unrestricted",
            Items.get_weapon_rarity(), max_weapon,
            Items.get_armor_rarity(), max_armor
        ))
    end

    local goal_name = nil
    if goal_quest_id ~= nil then
        for _, row in ipairs(rows) do
            if row.quest_id == goal_quest_id then goal_name = short_location_name(row); break end
        end
    end
    if goal_name ~= nil then
        imgui.text(string.format("Goal: %s | Q%d %s", goal, goal_quest_id, goal_name))
    else
        imgui.text("Goal: " .. goal)
    end

end

local function draw_hint_economy()
    local economy = hint_economy()
    if economy == nil then
        imgui.text("Hints: server economy data unavailable")
        return
    end

    if economy.cost_points <= 0 then
        imgui.text(string.format(
            "Hints: free | Points: %d%s",
            economy.points,
            economy.cost_percent ~= nil and string.format(" | Server cost: %d%%", economy.cost_percent) or ""
        ))
        return
    end

    imgui.text(string.format(
        "Hint points: %d | Cost: %d | Hints ready: %d%s",
        economy.points,
        economy.cost_points,
        tonumber(economy.available) or 0,
        economy.cost_percent ~= nil and string.format(" | %d%%", economy.cost_percent) or ""
    ))

    if economy.points_needed > 0 then
        if economy.checks_needed ~= nil then
            imgui.text(string.format(
                "Next hint: %d point%s / about %d check%s",
                economy.points_needed,
                economy.points_needed == 1 and "" or "s",
                economy.checks_needed,
                economy.checks_needed == 1 and "" or "s"
            ))
        else
            imgui.text(string.format(
                "Next hint: %d more point%s (checks unavailable: server check-point rate not exposed)",
                economy.points_needed,
                economy.points_needed == 1 and "" or "s"
            ))
        end
    else
        imgui.text("Next hint: ready now")
    end
end

function Tracker.initialize(ap_core, items_module, notifications_module)
    AP = ap_core
    Items = items_module
    Notifications = notifications_module
    AP.add_slot_connected_handler(function(slot_data)
        rebuild(slot_data)
    end)
end

function Tracker.update()
    ensure_location_info_handler()
    if #rows == 0 and ap_ready() and type(AP.slot_data) == "table" then
        rebuild(AP.slot_data)
    end
end

function Tracker.draw_summary_ui()
    if not ap_ready() then return nil end
    local summary, checked = counts()
    imgui.text(string.format(
        "Checks: %d / %d complete (%d remaining) | Hinted: %d",
        summary.checked, summary.total, summary.remaining, summary.hinted
    ))
    draw_progression_summary()
    return summary, checked
end

function Tracker.draw_ui(summary, checked)
    if not imgui.tree_node("Tracker & Hints") then return end

    imgui.text("Status: " .. tostring(last_status))
    if not ap_ready() then
        imgui.text("Connect an Archipelago slot to use the tracker.")
        imgui.tree_pop()
        return
    end

    if summary == nil then
        summary, checked = Tracker.draw_summary_ui()
    end
    if summary == nil then
        imgui.tree_pop()
        return
    end
    draw_hint_economy()

    for _, category in ipairs(CATEGORY_ORDER) do
        local bucket = summary.categories[category]
        imgui.text(string.format(
            "%s: %d/%d (%d remaining)",
            CATEGORY_LABELS[category], bucket.checked, bucket.total, bucket.remaining
        ))
    end

    imgui.separator()
    imgui.text("State")
    draw_state_filter_button("Remaining", "remaining")
    imgui.same_line(); draw_state_filter_button("Checked", "checked")
    imgui.same_line(); draw_state_filter_button("Hinted", "hinted")
    imgui.same_line(); draw_state_filter_button("All", "all")

    imgui.text("Category")
    draw_category_filter_button("All", "all")
    imgui.same_line(); draw_category_filter_button("Main", "main")
    imgui.same_line(); draw_category_filter_button("Free", "free")
    imgui.same_line(); draw_category_filter_button("Event", "event")
    imgui.same_line(); draw_category_filter_button("Arena", "arena")

    imgui.text("Sort")
    draw_sort_button("Mission ID", "id")
    imgui.same_line(); draw_sort_button("Name", "name")
    imgui.same_line(); draw_sort_button("Category", "category")

    local changed, value = imgui.input_text("Search##tracker_search", search_query)
    if changed then
        search_query = value
        page = 1
    end

    local visible = filtered_rows(checked)
    local page_count = math.max(1, math.ceil(#visible / PAGE_SIZE))
    if page > page_count then page = page_count end

    imgui.text(string.format("Visible: %d | Page %d/%d", #visible, page, page_count))
    if page > 1 and imgui.button("Previous##tracker_page") then page = page - 1 end
    if page > 1 then imgui.same_line() end
    if page < page_count and imgui.button("Next##tracker_page") then page = page + 1 end

    local first = (page - 1) * PAGE_SIZE + 1
    local last = math.min(#visible, first + PAGE_SIZE - 1)
    for index = first, last do
        local row = visible[index]
        local is_checked = checked[row.location_id] == true
        local reward = scouted[row.location_id]
        local status = is_checked and "CHECKED" or (reward ~= nil and "HINTED" or "OPEN")

        imgui.separator()
        imgui.text(string.format("Q%d [%s] [%s] %s", row.quest_id, row.category, status, short_location_name(row)))
        if row.randomized then
            local detail = string.format("Randomized: selected Q%d -> plays Q%d", row.quest_id, row.runtime_quest_id)
            if row.runtime_level ~= nil then detail = detail .. string.format(" (Lv%d)", row.runtime_level) end
            if row.runtime_category ~= nil and row.runtime_category ~= "" then
                detail = detail .. string.format(" [%s]", row.runtime_category)
            end
            if row.logical_stage ~= nil and row.runtime_stage ~= nil then
                detail = detail .. string.format(
                    " | stage %d -> %d%s",
                    row.logical_stage,
                    row.runtime_stage,
                    row.logical_stage ~= row.runtime_stage and " CROSS-MAP" or ""
                )
            end
            if row.required_rarity ~= nil then detail = detail .. string.format(" | AP logic R%d", row.required_rarity) end
            imgui.text(detail)
            if is_checked then
                imgui.text(string.format("Logical Q%d is CHECKED in Archipelago", row.quest_id))
            end
        end

        if reward ~= nil then
            imgui.text(string.format(
                "Hint: %s -> %s (%s)",
                reward.item_name, reward.player_name, reward.class
            ))
        elseif pending_hint_requests[row.location_id] == true then
            imgui.text("Hint: waiting for server result...")
        end

        if not is_checked and reward == nil and pending_hint_requests[row.location_id] ~= true then
            if imgui.button("Request hint##tracker_hint_" .. tostring(row.quest_id)) then
                request_hint(row)
            end
        end
    end

    imgui.tree_pop()
end

return Tracker
