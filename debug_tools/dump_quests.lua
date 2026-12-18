-- Monster Hunter Wilds Archipelago - quest catalog dumper
-- Step 7: enumerate MissionID values and resolve usable quests directly from
-- the running game. This is a debug/data-extraction tool, not runtime AP code.
--
-- Install as:
--   reframework/autorun/MHWildsAP_dump_quests.lua
--
-- Output:
--   reframework/data/MHWildsAP_quest_dump.json

local PREFIX = "[MHWildsAP QuestDump] "
local OUTPUT_FILE = "MHWildsAP_quest_dump.json"
local AUTO_DELAY_FRAMES = 300

local state = {
    frame = 0,
    dumped = false,
    dumping = false,
    last_error = nil,
    count_enum = 0,
    count_valid = 0,
}

local function info(message)
    log.info(PREFIX .. tostring(message))
end

local function err(message)
    state.last_error = tostring(message)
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

local function enum_values(type_name)
    local td = sdk.find_type_definition(type_name)
    if td == nil then
        err("Type missing: " .. tostring(type_name))
        return {}
    end

    local by_id = {}
    for _, field in pairs(td:get_fields()) do
        local name = field:get_name()
        local lower = string.lower(name)
        if lower ~= "max" and lower ~= "value__" and lower ~= "invalid" then
            local value = safe("enum " .. tostring(name), function()
                return field:get_data()
            end)
            if type(value) == "number" and value >= 0 then
                if by_id[value] == nil then
                    by_id[value] = { id = value, enum_names = {} }
                end
                table.insert(by_id[value].enum_names, name)
            end
        end
    end

    local result = {}
    for _, entry in pairs(by_id) do
        table.sort(entry.enum_names)
        table.insert(result, entry)
    end
    table.sort(result, function(a, b) return a.id < b.id end)
    return result
end

local function create_active_quest(manager, quest_id)
    local quest_data = safe("getQuestData(" .. tostring(quest_id) .. ")", function()
        return manager:getQuestData(quest_id)
    end)
    if quest_data == nil then return nil end

    local active = safe("create cActiveQuestData", function()
        return sdk.create_instance("app.cActiveQuestData", true)
    end)
    if active == nil then return nil end

    local ctor_ok = safe("cActiveQuestData ctor", function()
        active:call(".ctor(app.user_data.QuestData, System.Boolean)", quest_data, false)
        return true
    end)
    if not ctor_ok then return nil end
    return active
end

local function get_title(active)
    local title_info = safe("get_TitleText", function()
        return active:get_TitleText()
    end)
    if title_info == nil then return nil end

    local td = sdk.find_type_definition("app.MessageUtil")
    if td == nil then return nil end
    local method = td:get_method("createMessage(ace.cGUIMessageInfo)")
    if method == nil then return nil end

    local title = safe("MessageUtil.createMessage", function()
        return method:call(nil, title_info)
    end)
    if title == nil then return nil end

    title = tostring(title)
    if title == "" then return nil end
    return title
end

local function read_system_array(array)
    local values = {}
    if array == nil then return values end

    local count = safe("array Count", function()
        return array:get_Count()
    end)
    if type(count) ~= "number" then return values end

    for i = 0, count - 1 do
        local value = safe("array item " .. tostring(i), function()
            return array:get_Item(i)
        end)
        if value ~= nil then table.insert(values, value) end
    end
    return values
end

local function inspect_quest(manager, enum_entry)
    local id = enum_entry.id

    local stream_enabled = nil
    local stream_data = safe("getStreamQuestDataFromID(" .. tostring(id) .. ")", function()
        return manager:getStreamQuestDataFromID(id)
    end)
    if stream_data ~= nil then
        stream_enabled = safe("stream isEnable", function()
            return stream_data:isEnable()
        end)
        if stream_enabled == false then return nil end
    end

    local active = create_active_quest(manager, id)
    if active == nil then return nil end

    return {
        id = id,
        enum_names = enum_entry.enum_names,
        title = get_title(active),
        mission_type = safe("get_MissionType", function() return active:get_MissionType() end),
        stage = safe("getStage", function() return active:getStage() end),
        level = safe("getQuestLv", function() return active:getQuestLv() end),
        target_em_ids = read_system_array(safe("getTargetEmId", function()
            return active:getTargetEmId()
        end)),
        stream_enabled = stream_enabled,
    }
end

local function dump_quests()
    if state.dumping then return false end
    state.dumping = true
    state.last_error = nil
    info("Starting quest enumeration...")

    local manager = sdk.get_managed_singleton("app.MissionManager")
    if manager == nil then
        state.dumping = false
        err("MissionManager not ready")
        return false
    end

    local enum_entries = enum_values("app.MissionIDList.ID")
    state.count_enum = #enum_entries
    if #enum_entries == 0 then
        state.dumping = false
        err("MissionID enum returned no values")
        return false
    end

    local quests = {}
    local observed = { [80] = false, [607] = false, [608] = false }

    for _, enum_entry in ipairs(enum_entries) do
        local entry = inspect_quest(manager, enum_entry)
        if entry ~= nil then
            table.insert(quests, entry)
            if observed[entry.id] ~= nil then observed[entry.id] = true end
        end
    end

    table.sort(quests, function(a, b) return a.id < b.id end)
    state.count_valid = #quests

    local output = {
        schema_version = 2,
        source = "Monster Hunter Wilds runtime / REFramework",
        mission_enum_count = #enum_entries,
        valid_quest_count = #quests,
        quests = quests,
    }

    local ok, result = pcall(function()
        return json.dump_file(OUTPUT_FILE, output, 2)
    end)
    state.dumping = false

    if not ok or result == false then
        err("Could not write " .. OUTPUT_FILE .. ": " .. tostring(result))
        return false
    end

    state.dumped = true
    info(string.format(
        "DONE enum_ids=%d valid_quests=%d output=reframework/data/%s",
        #enum_entries, #quests, OUTPUT_FILE
    ))

    for id, found in pairs(observed) do
        info("VERIFY id=" .. tostring(id) .. " found=" .. tostring(found))
    end

    for _, entry in ipairs(quests) do
        if observed[entry.id] ~= nil then
            info(string.format(
                "QUEST id=%s title=%s type=%s stage=%s level=%s targets=%s",
                tostring(entry.id), tostring(entry.title), tostring(entry.mission_type),
                tostring(entry.stage), tostring(entry.level),
                table.concat(entry.target_em_ids or {}, ",")
            ))
        end
    end

    return true
end

re.on_frame(function()
    state.frame = state.frame + 1
    if not state.dumped and not state.dumping and state.frame >= AUTO_DELAY_FRAMES then
        dump_quests()
        if not state.dumped then state.frame = AUTO_DELAY_FRAMES - 300 end
    end
end)

re.on_draw_ui(function()
    if imgui.tree_node("MHWildsAP Quest Dumper") then
        imgui.text("Mission enum IDs: " .. tostring(state.count_enum))
        imgui.text("Valid quests: " .. tostring(state.count_valid))
        imgui.text("Output: reframework/data/" .. OUTPUT_FILE)
        if state.last_error ~= nil then
            imgui.text("Last error: " .. tostring(state.last_error))
        end
        if imgui.button("Dump quest catalog now") then dump_quests() end
        imgui.tree_pop()
    end
end)

info("Loaded; automatic dump scheduled after " .. tostring(AUTO_DELAY_FRAMES) .. " frames")
