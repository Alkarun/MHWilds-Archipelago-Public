-- Monster Hunter Wilds Archipelago - Step 16 DEV check console
-- DEBUG ONLY. Never package this file in a production release.
-- Sends real Archipelago LocationChecks to accelerate development/testing.
-- Batch actions deliberately exclude the goal quest.

local AP = _G.AP_REF or require("AP_REF/core")

local PREFIX = "[MHWildsAP Step16 DevChecks] "
local quest_id_text = ""
local last_status = "Connect to a compatible Archipelago slot first."

local function info(message)
    log.info(PREFIX .. tostring(message))
end

local function fail(message)
    last_status = tostring(message)
    log.error(PREFIX .. last_status)
end

local function ap_ready()
    if AP == nil or AP.APClient == nil then
        return false, "AP client unavailable"
    end
    if not AP.slot_connected or not AP.compatible then
        return false, "compatible AP slot not connected"
    end
    if type(AP.slot_data) ~= "table" then
        return false, "slot_data unavailable"
    end

    local ok, valid = pcall(function()
        return AP.APClient:is_data_package_valid()
    end)
    if not ok or valid ~= true then
        return false, "Archipelago DataPackage not ready"
    end
    return true, nil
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

local function slot_mapping(table_name)
    if type(AP.slot_data) ~= "table" then return {} end
    local value = AP.slot_data[table_name]
    return type(value) == "table" and value or {}
end

local function location_id_for_name(name)
    if type(name) ~= "string" or name == "" then return nil end
    local ok, location_id = pcall(function()
        return AP.APClient:get_location_id(name)
    end)
    if not ok then return nil end
    location_id = tonumber(location_id)
    if location_id == nil or location_id <= 0 then return nil end
    return location_id
end

local function eligible_rows(category, exclude_goal)
    local ready, reason = ap_ready()
    if not ready then
        return nil, reason
    end

    local quest_locations = slot_mapping("quest_locations")
    local quest_categories = slot_mapping("quest_categories")
    local checked = checked_set()
    local goal_id = tonumber(AP.slot_data.goal_quest_id)
    local rows = {}

    for raw_qid, location_name in pairs(quest_locations) do
        local qid = tonumber(raw_qid)
        if qid ~= nil and type(location_name) == "string" then
            local quest_category =
                quest_categories[raw_qid]
                or quest_categories[tostring(raw_qid)]
                or quest_categories[qid]

            local category_ok = category == nil or quest_category == category
            local goal_ok = not exclude_goal or goal_id == nil or qid ~= goal_id

            if category_ok and goal_ok then
                local location_id = location_id_for_name(location_name)
                if location_id ~= nil and not checked[location_id] then
                    rows[#rows + 1] = {
                        qid = qid,
                        category = quest_category,
                        location_name = location_name,
                        location_id = location_id,
                    }
                end
            end
        end
    end

    table.sort(rows, function(a, b)
        return a.qid < b.qid
    end)
    return rows, nil
end

local function send_location_ids(rows, limit, label)
    if type(rows) ~= "table" then
        fail("No rows available")
        return false
    end

    local ids = {}
    local qids = {}
    local maximum = math.min(#rows, tonumber(limit) or #rows)

    for index = 1, maximum do
        ids[#ids + 1] = rows[index].location_id
        qids[#qids + 1] = rows[index].qid
    end

    if #ids == 0 then
        last_status = "Nothing unchecked matched " .. tostring(label)
        info(last_status)
        return false
    end

    local ok, queued = pcall(function()
        return AP.APClient:LocationChecks(ids)
    end)
    if not ok then
        fail("LocationChecks threw: " .. tostring(queued))
        return false
    end
    if queued ~= true then
        fail("LocationChecks was not queued")
        return false
    end

    last_status = string.format(
        "Queued %d DEV check(s): %s",
        #ids,
        table.concat(qids, ", ")
    )
    info("DEV_CHECK_SENT label=" .. tostring(label) .. " " .. last_status)
    return true
end

local function send_batch(category, count)
    local rows, reason = eligible_rows(category, true)
    if rows == nil then
        fail(reason)
        return
    end
    send_location_ids(rows, count, category or "any")
end

local function send_specific_qid(qid)
    qid = tonumber(qid)
    if qid == nil then
        fail("Quest ID must be numeric")
        return
    end

    local ready, reason = ap_ready()
    if not ready then
        fail(reason)
        return
    end

    local quest_locations = slot_mapping("quest_locations")
    local location_name = quest_locations[qid] or quest_locations[tostring(qid)]
    if type(location_name) ~= "string" then
        fail("Q" .. tostring(qid) .. " is not an enabled location in this seed")
        return
    end

    local location_id = location_id_for_name(location_name)
    if location_id == nil then
        fail("Could not resolve AP location for Q" .. tostring(qid))
        return
    end

    if checked_set()[location_id] then
        last_status = "Q" .. tostring(qid) .. " is already checked"
        info(last_status)
        return
    end

    send_location_ids({
        {
            qid = qid,
            location_name = location_name,
            location_id = location_id,
        },
    }, 1, "specific")
end

re.on_draw_ui(function()
    if imgui.tree_node("MHWilds AP - Step 16 DEV Checks [DANGEROUS]") then
        imgui.text("DEBUG ONLY - sends REAL Archipelago checks to this room.")
        imgui.text("Batch buttons exclude the goal quest. Server checks cannot be undone.")

        local ready, reason = ap_ready()
        imgui.text("AP ready: " .. tostring(ready))
        if not ready then
            imgui.text("Reason: " .. tostring(reason))
        end

        imgui.separator()
        if imgui.button("DEV: Check next Main") then
            send_batch("main", 1)
        end
        if imgui.button("DEV: Check next 5 Main") then
            send_batch("main", 5)
        end
        if imgui.button("DEV: Check next 10 Main") then
            send_batch("main", 10)
        end
        if imgui.button("DEV: Check next 5 Any") then
            send_batch(nil, 5)
        end

        imgui.separator()
        local changed, value = imgui.input_text("Quest ID (QID)", quest_id_text)
        if changed then quest_id_text = value end
        if imgui.button("DEV: Check exact QID") then
            send_specific_qid(quest_id_text)
        end

        imgui.separator()
        imgui.text("Last: " .. tostring(last_status))
        imgui.tree_pop()
    end
end)

info("Loaded DEV check console; production release must not include this file")
