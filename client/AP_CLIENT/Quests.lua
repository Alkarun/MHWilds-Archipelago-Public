local Quests = {}

local AP = nil
local Items = nil
local Equipment = nil
local Notifications = nil
local hook_installed = false
local outcome_handlers = {}

-- Pending SUCCESS checks are durable. This matters especially for story
-- quests: Wilds advances them permanently after SUCCESS, so a crash/network
-- loss between the game clear and Archipelago acknowledgement must not lose a
-- location forever.
local pending_quest_ids = {}
local sent_location_ids = {}
local quest_state_key = nil
local quest_state_loaded = false
local quest_state_file = "MHWildsAP_quest_checks.json"

local QUEST_SYNC_TAG = "MHWildsQuestSync"
local QUEST_SYNC_RESEND_FRAMES = 180
local QUEST_SYNC_REQUEST_FRAMES = 60
local QUEST_SYNC_TTL_FRAMES = 1200
local quest_frame = 0
local quest_sync_cache = {}
local last_quest_sync_frame = -999999
local last_quest_sync_request_frame = -999999

-- Keep seed-owned mappings cached after SlotConnected. Core may temporarily
-- clear slot_data after a poll/client error while the player is still inside a
-- quest; we still need to know which SUCCESS belongs to this seed.
local cached_quest_locations = {}
local cached_quest_permits = {}
local cached_randomizer = {
    enabled = false,
    runtime_apply = false,
    same_stage_required = false,
    same_phase_required = true,
    difficulty_unbounded = false,
    difficulty_delta = 3,
    eligible_mission_types = { [2] = true, [6] = true },
    mapping = {},
    entries = {},
}

local state = {
    run = 0,
    accepted_id = nil,          -- logical Archipelago Mission ID
    runtime_accepted_id = nil,  -- Wilds donor Mission ID, if/when Step 14E is enabled
    started_id = nil,           -- logical Archipelago Mission ID
    runtime_started_id = nil,
    randomized = false,
    randomizer_status = "disabled",
    multiplayer_guest = false,
    guest_logical_synced = false,
    quest_sync_source = nil,
    runtime_mission_type = nil,
    outcome = nil,
    accept_blocked_reason = nil,
}

-- acceptQuest is entered after Wilds has already begun parts of the guest
-- network join. A guest equipment rejection therefore cannot simply skip the
-- original method: doing so leaves the quest-session handshake half-open.
-- Keep one pending rejection so the post-hook can let Wilds finish its local
-- accept transaction and then exit through Wilds' own failure/leave methods.
local pending_guest_equipment_reject = nil

local function clear_guest_reject_state(reason)
    state.accepted_id = nil
    state.runtime_accepted_id = nil
    state.started_id = nil
    state.runtime_started_id = nil
    state.randomized = false
    state.randomizer_status = "guest_equipment_rejected"
    state.multiplayer_guest = false
    state.guest_logical_synced = false
    state.quest_sync_source = nil
    state.runtime_mission_type = nil
    state.outcome = nil
    state.accept_blocked_reason = reason
end

local SUCCESS_FLOWS = {
    ["app.cQuestSuccessShowingBefore"] = true,
    ["app.cQuestSuccessShowing"] = true,
    ["app.cQuestSuccessFreePlayTime"] = true,
}

local FAIL_FLOWS = {
    ["app.cQuestFailedShowingBefore"] = true,
    ["app.cQuestFailedShowing"] = true,
}

local ABORT_FLOWS = {
    ["app.cQuestLeaveShowingBefore"] = true,
    ["app.cQuestLeaveShowing"] = true,
}

local function info(message)
    log.info("[MHWildsAP Quests] " .. tostring(message))
end

local function err(message)
    log.error("[MHWildsAP Quests] " .. tostring(message))
end

local function safe(label, fn)
    local ok, value = pcall(fn)
    if not ok then
        err(label .. ": " .. tostring(value))
        return nil
    end
    return value
end

local function managed(arg)
    if arg == nil then return nil end
    return safe("sdk.to_managed_object", function()
        return sdk.to_managed_object(arg)
    end)
end

local function quest_id(quest)
    if quest == nil then return nil end
    return safe("get_MissionId", function()
        return quest:get_MissionId()
    end)
end

local function current_id()
    return state.started_id or state.accepted_id
end

local function flow_name(flow)
    if flow == nil then return nil end
    return safe("flow type", function()
        return flow:get_type_definition():get_full_name()
    end)
end

local function phase(level)
    level = tonumber(level)
    if level == nil then return nil end
    return level <= 3 and "low" or "high"
end

local function ap_ready()
    if AP == nil or AP.APClient == nil or not AP.slot_connected then
        return false
    end

    local ok, valid = pcall(function()
        return AP.APClient:is_data_package_valid()
    end)
    return ok and valid == true
end

local function copy_mapping(value)
    local result = {}
    if type(value) ~= "table" then return result end
    for key, mapped in pairs(value) do
        result[key] = mapped
    end
    return result
end

local function cache_randomizer(slot_data)
    cached_randomizer = {
        enabled = false,
        runtime_apply = false,
        same_stage_required = false,
        same_phase_required = true,
        difficulty_unbounded = false,
        difficulty_delta = 3,
        eligible_mission_types = { [2] = true, [6] = true },
        mapping = {},
        entries = {},
    }

    if type(slot_data) ~= "table" or type(slot_data.quest_randomizer) ~= "table" then
        return
    end

    local config = slot_data.quest_randomizer
    cached_randomizer.enabled = config.enabled == true
    cached_randomizer.runtime_apply = config.runtime_apply == true
    cached_randomizer.same_stage_required = config.same_stage_required == true
    cached_randomizer.same_phase_required = config.same_phase_required ~= false
    cached_randomizer.difficulty_unbounded = config.difficulty_unbounded == true
    cached_randomizer.difficulty_delta = tonumber(config.difficulty_delta)
    cached_randomizer.eligible_mission_types = {}
    if type(config.eligible_mission_types) == "table" then
        for _, mission_type in pairs(config.eligible_mission_types) do
            local value = tonumber(mission_type)
            if value ~= nil then cached_randomizer.eligible_mission_types[value] = true end
        end
    end
    if next(cached_randomizer.eligible_mission_types) == nil then
        cached_randomizer.eligible_mission_types[2] = true
        cached_randomizer.eligible_mission_types[6] = true
    end
    cached_randomizer.mapping = copy_mapping(config.mapping)
    cached_randomizer.entries = copy_mapping(config.entries)

    info(string.format(
        "QUEST_RANDOMIZER_CONFIG enabled=%s runtime_apply=%s same_stage=%s same_phase=%s unbounded=%s mode=free+events+cross_map mappings=%s delta=%s",
        tostring(cached_randomizer.enabled),
        tostring(cached_randomizer.runtime_apply),
        tostring(cached_randomizer.same_stage_required),
        tostring(cached_randomizer.same_phase_required),
        tostring(cached_randomizer.difficulty_unbounded),
        tostring(type(config.mapping) == "table" and "loaded" or "missing"),
        tostring(cached_randomizer.difficulty_delta)
    ))
end

local function cache_slot_mappings(slot_data)
    if type(slot_data) ~= "table" then
        cached_quest_locations = {}
        cached_quest_permits = {}
        cache_randomizer(nil)
        return
    end
    cached_quest_locations = copy_mapping(slot_data.quest_locations)
    cached_quest_permits = copy_mapping(slot_data.quest_permits)
    cache_randomizer(slot_data)
end

local function get_location_name_for_quest(id)
    if id == nil then return nil end

    local mapping = nil
    if AP ~= nil and type(AP.slot_data) == "table"
        and type(AP.slot_data.quest_locations) == "table" then
        mapping = AP.slot_data.quest_locations
    else
        mapping = cached_quest_locations
    end

    if type(mapping) ~= "table" then return nil end
    return mapping[id] or mapping[tostring(id)]
end

local function get_required_permit(id)
    if id == nil then return nil end

    local mapping = nil
    if AP ~= nil and type(AP.slot_data) == "table"
        and type(AP.slot_data.quest_permits) == "table" then
        mapping = AP.slot_data.quest_permits
    else
        mapping = cached_quest_permits
    end

    if type(mapping) ~= "table" then return nil end
    return mapping[id] or mapping[tostring(id)]
end

local function quest_is_permitted(id)
    local requirement = get_required_permit(id)
    if requirement == nil then
        return true, nil
    end

    local name = requirement
    local count = 1
    if type(requirement) == "table" then
        name = requirement.name or requirement.item
        count = math.max(1, tonumber(requirement.count) or 1)
    end

    if type(name) ~= "string" or name == "" then
        return false, "invalid quest permit"
    end

    local display = count > 1 and string.format("%s x%d", name, count) or name
    if Items == nil then
        return false, display
    end
    return Items.count(name) >= count, display
end

local function get_location_id(location_name)
    if not ap_ready() or type(location_name) ~= "string" then return nil end

    local ok, id = pcall(function()
        return AP.APClient:get_location_id(location_name)
    end)
    if not ok or type(id) ~= "number" or id <= 0 then
        return nil
    end
    return id
end

local function server_has_checked(location_id)
    if AP == nil or AP.APClient == nil then return false end
    local checked = AP.APClient.checked_locations
    if type(checked) ~= "table" then return false end

    for _, id in pairs(checked) do
        if id == location_id then return true end
    end
    return false
end

local function load_state_file()
    local file = io.open(quest_state_file, "rb")
    if file == nil then return {} end

    local size = file:seek("end") or 0
    file:close()
    if size == 0 then return {} end

    local ok, data = pcall(function()
        return json.load_file(quest_state_file)
    end)
    if not ok or type(data) ~= "table" then
        err("Could not read quest-check state; starting with empty state")
        return {}
    end
    return data
end

local function save_state_file(data)
    local ok, result = pcall(function()
        return json.dump_file(quest_state_file, data, 4)
    end)
    if not ok or result == false then
        err("Could not save " .. quest_state_file)
        return false
    end
    return true
end

local function make_state_key()
    if AP == nil or AP.APClient == nil then return nil end

    local seed = safe("get_seed", function()
        return AP.APClient:get_seed()
    end)
    local slot = safe("get_slot", function()
        return AP.APClient:get_slot()
    end)

    if type(seed) ~= "string" or seed == "" then return nil end
    if type(slot) ~= "string" or slot == "" then return nil end
    return seed .. "::" .. slot
end

local function pending_count()
    local count = 0
    for _ in pairs(pending_quest_ids) do count = count + 1 end
    return count
end

local function pending_as_sorted_list()
    local rows = {}
    for id, pending in pairs(pending_quest_ids) do
        local numeric = tonumber(id)
        if pending and numeric ~= nil then
            rows[#rows + 1] = {
                id = numeric,
                ignore_permit = type(pending) == "table" and pending.ignore_permit == true or false,
            }
        end
    end
    table.sort(rows, function(a, b) return a.id < b.id end)
    return rows
end

local function persist_pending_state()
    if quest_state_key == nil then
        err("CHECK_STATE_NOT_READY: no seed/slot key; pending checks are not durable yet")
        return false
    end

    local data = load_state_file()
    data[quest_state_key] = {
        pending_quest_ids = pending_as_sorted_list(),
    }
    return save_state_file(data)
end

local function load_seed_state(slot_data)
    cache_slot_mappings(slot_data)
    sent_location_ids = {}
    pending_quest_ids = {}
    quest_state_key = make_state_key()
    quest_state_loaded = true

    if quest_state_key == nil then
        info("No seed/slot key yet; quest-check state not loaded")
        return
    end

    local data = load_state_file()
    local seed_state = data[quest_state_key]
    if type(seed_state) == "table" and type(seed_state.pending_quest_ids) == "table" then
        for key, value in pairs(seed_state.pending_quest_ids) do
            -- Accept every historical schema plus the current metadata rows.
            local id = nil
            local ignore_permit = false
            if type(value) == "table" then
                id = tonumber(value.id or value.quest_id)
                ignore_permit = value.ignore_permit == true
            elseif type(value) == "number" then
                id = value
            elseif value == true then
                id = tonumber(key)
            elseif type(value) == "string" then
                id = tonumber(value)
            end

            if id ~= nil and id >= 0 then
                pending_quest_ids[id] = { ignore_permit = ignore_permit }
            end
        end
    end

    info(string.format(
        "Loaded quest-check state key=%s pending=%d",
        quest_state_key,
        pending_count()
    ))
end

-- Step 14E dormant runtime bridge -------------------------------------------------
-- APWorld 0.0.12 deliberately sends runtime_apply=false, so none of the mutation
-- path below is active yet. It is prepared now so the next runtime validation can
-- turn on one explicit seed flag rather than introducing a second hook later.

local function randomizer_lookup(id)
    if id == nil or type(cached_randomizer.mapping) ~= "table" then return nil end
    return tonumber(cached_randomizer.mapping[id] or cached_randomizer.mapping[tostring(id)])
end

local function construct_active_quest(runtime_id)
    local mission_manager = sdk.get_managed_singleton("app.MissionManager")
    if mission_manager == nil then
        return nil, "MissionManager unavailable"
    end

    local quest_data = safe("randomizer getQuestData", function()
        return mission_manager:getQuestData(runtime_id)
    end)
    if quest_data == nil then
        return nil, "MissionManager.getQuestData returned nil"
    end

    local ok_create, active_or_error = pcall(function()
        return sdk.create_instance("app.cActiveQuestData", true)
    end)
    if not ok_create then
        return nil, "create_instance failed: " .. tostring(active_or_error)
    end

    local active = active_or_error
    if active == nil then
        return nil, "create_instance returned nil"
    end

    local ok_ctor, ctor_error = pcall(function()
        active:call(
            ".ctor(app.user_data.QuestData, System.Boolean)",
            quest_data,
            false
        )
    end)
    if not ok_ctor then
        return nil, "cActiveQuestData ctor failed: " .. tostring(ctor_error)
    end

    -- kmy0/QuestRandomizer retains posted ActiveQuestData permanently. We use
    -- the same conservative lifetime strategy for the first AP runtime path;
    -- if runtime validation proves Wilds owns a strong reference after accept,
    -- this can later be reduced to a normal add_ref lifecycle.
    local ok_ref, ref_error = pcall(function()
        active:add_ref_permanent()
    end)
    if not ok_ref then
        return nil, "add_ref_permanent failed: " .. tostring(ref_error)
    end

    return active, nil
end

local function randomizer_mission_type_family(mission_type)
    mission_type = tonumber(mission_type)
    if mission_type == 2 then return "free" end
    if mission_type == 6 then return "event" end
    return nil
end

local function randomizer_mission_type_allowed(mission_type)
    mission_type = tonumber(mission_type)
    return mission_type ~= nil
        and cached_randomizer.eligible_mission_types[mission_type] == true
end

local function prepare_randomized_accept(original_quest, logical_id)
    local result = {
        quest = original_quest,
        logical_id = logical_id,
        runtime_id = logical_id,
        randomized = false,
        status = "disabled",
    }

    if cached_randomizer.enabled ~= true then
        return result
    end

    result.status = "probe_only"
    if cached_randomizer.runtime_apply ~= true then
        return result
    end

    local runtime_id = randomizer_lookup(logical_id)
    if runtime_id == nil then
        result.status = "no_mapping"
        return result
    end
    result.runtime_id = runtime_id

    if runtime_id == logical_id then
        result.status = "identity"
        return result
    end

    local original_type = safe("randomizer original mission type", function()
        return original_quest and original_quest:get_MissionType()
    end)
    if not randomizer_mission_type_allowed(original_type) then
        result.status = "fallback_original_type_not_enabled"
        return result
    end

    local donor, construct_error = construct_active_quest(runtime_id)
    if donor == nil then
        result.status = "fallback_construct_failed:" .. tostring(construct_error)
        return result
    end

    local donor_id = quest_id(donor)
    local donor_type = safe("randomizer donor mission type", function()
        return donor:get_MissionType()
    end)
    local original_stage = safe("randomizer original stage", function()
        return original_quest:getStage()
    end)
    local donor_stage = safe("randomizer donor stage", function()
        return donor:getStage()
    end)
    local original_level = safe("randomizer original level", function()
        return original_quest:getQuestLv()
    end)
    local donor_level = safe("randomizer donor level", function()
        return donor:getQuestLv()
    end)

    if tonumber(donor_id) ~= tonumber(runtime_id) then
        result.status = "fallback_donor_id_mismatch"
        return result
    end
    if not randomizer_mission_type_allowed(donor_type) then
        result.status = "fallback_donor_type_not_enabled"
        return result
    end
    if randomizer_mission_type_family(original_type)
        ~= randomizer_mission_type_family(donor_type) then
        result.status = "fallback_category_family_mismatch"
        return result
    end
    if cached_randomizer.same_phase_required
        and phase(original_level) ~= phase(donor_level) then
        result.status = "fallback_phase_mismatch"
        return result
    end
    if cached_randomizer.same_stage_required
        and tonumber(original_stage) ~= tonumber(donor_stage) then
        result.status = "fallback_stage_mismatch"
        return result
    end
    if not cached_randomizer.difficulty_unbounded then
        local delta = tonumber(cached_randomizer.difficulty_delta)
        if delta == nil
            or math.abs((tonumber(original_level) or 999) - (tonumber(donor_level) or -999)) > delta then
            result.status = "fallback_difficulty_mismatch"
            return result
        end
    end

    local entry = cached_randomizer.entries[tostring(logical_id)] or cached_randomizer.entries[logical_id]
    if type(entry) == "table" then
        if tonumber(entry.runtime_quest_id) ~= runtime_id then
            result.status = "fallback_slot_entry_id_mismatch"
            return result
        end
        if cached_randomizer.same_stage_required
            and tonumber(entry.logical_stage) ~= tonumber(entry.runtime_stage) then
            result.status = "fallback_slot_entry_stage_mismatch"
            return result
        end
    end

    result.quest = donor
    result.randomized = true
    result.status = "applied"
    return result
end

local function bounced_has_quest_sync_tag(command)
    if type(command) ~= "table" or type(command.tags) ~= "table" then return false end
    for _, tag in pairs(command.tags) do
        if tag == QUEST_SYNC_TAG then return true end
    end
    return false
end

local function recent_quest_sync(runtime_id)
    runtime_id = tonumber(runtime_id)
    if runtime_id == nil then return nil end
    local row = quest_sync_cache[runtime_id]
    if type(row) ~= "table" then return nil end
    if quest_frame - (tonumber(row.received_frame) or -999999) > QUEST_SYNC_TTL_FRAMES then
        quest_sync_cache[runtime_id] = nil
        return nil
    end
    return row
end

local send_quest_sync
local send_quest_sync_request
local send_quest_sync_ack

local function bind_guest_sync(row, reason)
    if type(row) ~= "table" or not state.multiplayer_guest then return false end
    local runtime_id = tonumber(row.runtime_id)
    local logical_id = tonumber(row.logical_id)
    local source = tostring(row.source or "")
    if runtime_id == nil or logical_id == nil then return false end
    if tonumber(state.runtime_accepted_id) ~= runtime_id then return false end

    -- Pin the first valid AP host mapping for this Wilds quest. In larger AP
    -- rooms another party can coincidentally play the same runtime donor; that
    -- must never silently replace the guest's already-bound logical quest.
    if state.guest_logical_synced then
        local bound_source = tostring(state.quest_sync_source or "")
        local bound_logical = tonumber(state.accepted_id)
        if (bound_source ~= "" and source ~= "" and bound_source ~= source)
            or (bound_logical ~= nil and bound_logical ~= logical_id) then
            info(string.format(
                "QUEST_SYNC_CONFLICT_IGNORED bound_logical=%s incoming_logical=%s runtime_id=%s bound_source=%s incoming_source=%s",
                tostring(bound_logical), tostring(logical_id), tostring(runtime_id),
                bound_source, source
            ))
            return false
        end

        -- The host periodically re-announces while the quest is active so late
        -- joiners can discover the mapping. Once this guest has already bound
        -- the exact same source/logical/runtime tuple, do not re-bind or ACK on
        -- every announce. Live 0.0.58 multiplayer smoke produced hundreds of
        -- redundant GUEST_BOUND/ACK pairs during a single long quest.
        if (bound_source == "" or source == "" or bound_source == source)
            and bound_logical == logical_id then
            return true
        end
    end

    state.accepted_id = logical_id
    if state.runtime_started_id ~= nil then
        state.started_id = logical_id
    end
    state.guest_logical_synced = true
    state.quest_sync_source = source
    state.randomized = logical_id ~= runtime_id
    state.randomizer_status = "multiplayer_guest_synced"

    info(string.format(
        "QUEST_SYNC_GUEST_BOUND logical_id=%s runtime_id=%s source=%s reason=%s",
        tostring(logical_id), tostring(runtime_id),
        tostring(state.quest_sync_source), tostring(reason)
    ))
    send_quest_sync_ack(runtime_id, logical_id, source, reason)
    return true
end

local function on_quest_sync_bounced(command)
    if not bounced_has_quest_sync_tag(command) then return end
    local data = type(command.data) == "table" and command.data or command
    if type(data) ~= "table" or data.type ~= QUEST_SYNC_TAG then return end

    local source = tostring(data.source or "")
    local self_slot = AP ~= nil and tostring(AP.slot or "") or ""
    if source ~= "" and source == self_slot then return end

    local target = tostring(data.target or "")
    if target ~= "" and target ~= self_slot then return end

    local kind = tostring(data.kind or "announce")
    local runtime_id = tonumber(data.runtime_id)

    if kind == "request" then
        if runtime_id == nil or state.multiplayer_guest then return end
        local host_runtime = tonumber(state.runtime_started_id or state.runtime_accepted_id)
        if host_runtime ~= runtime_id then return end
        info(string.format(
            "QUEST_SYNC_REQUEST_RECEIVED runtime_id=%s source=%s action=respond_targeted",
            tostring(runtime_id), source
        ))
        send_quest_sync(true, source ~= "" and source or nil)
        return
    end

    local logical_id = tonumber(data.logical_id)
    if kind == "ack" then
        if state.multiplayer_guest or runtime_id == nil or logical_id == nil then return end
        local host_runtime = tonumber(state.runtime_started_id or state.runtime_accepted_id)
        local host_logical = tonumber(state.started_id or state.accepted_id)
        if host_runtime == runtime_id and host_logical == logical_id then
            info(string.format(
                "QUEST_SYNC_ACK_RECEIVED logical_id=%s runtime_id=%s source=%s",
                tostring(logical_id), tostring(runtime_id), source
            ))
        end
        return
    end
    if runtime_id == nil or logical_id == nil then return end

    -- Bounce announces are periodically rebroadcast. Keep refreshing the
    -- cache for late joiners, but log a tuple only when it changes (including
    -- a new host run). A host/spectator must not log every other slot's repeat.
    local previous = recent_quest_sync(runtime_id)
    local incoming_run = tonumber(data.run)
    local same_announcement = type(previous) == "table"
        and tonumber(previous.logical_id) == logical_id
        and tostring(previous.source or "") == source
        and tonumber(previous.run) == incoming_run
    local row = {
        logical_id = logical_id,
        runtime_id = runtime_id,
        source = source,
        run = incoming_run,
        received_frame = quest_frame,
    }
    quest_sync_cache[runtime_id] = row

    local already_bound = state.multiplayer_guest
        and state.guest_logical_synced
        and tonumber(state.runtime_accepted_id) == runtime_id
        and tonumber(state.accepted_id) == logical_id
        and (tostring(state.quest_sync_source or "") == ""
            or source == ""
            or tostring(state.quest_sync_source or "") == source)

    if not already_bound then
        if not same_announcement then
            info(string.format(
                "QUEST_SYNC_RECEIVED logical_id=%s runtime_id=%s source=%s kind=%s",
                tostring(logical_id), tostring(runtime_id), source, kind
            ))
        end
    end
    -- Deliberately retain the original binding path for every announce.
    bind_guest_sync(row, "bounce")
end

send_quest_sync = function(force, target)
    if not ap_ready() or state.multiplayer_guest then return false end
    local logical_id = tonumber(state.started_id or state.accepted_id)
    local runtime_id = tonumber(state.runtime_started_id or state.runtime_accepted_id)
    if logical_id == nil or runtime_id == nil then return false end
    if not force and quest_frame - last_quest_sync_frame < QUEST_SYNC_RESEND_FRAMES then
        return false
    end

    local now = safe("quest sync server time", function()
        return AP.APClient:get_server_time()
    end)

    local ok, queued = pcall(function()
        return AP.APClient:Bounce({
            type = QUEST_SYNC_TAG,
            version = 2,
            kind = "announce",
            logical_id = logical_id,
            runtime_id = runtime_id,
            run = state.run,
            source = tostring(AP.slot or ""),
            target = target,
            time = now,
        }, nil, nil, {QUEST_SYNC_TAG})
    end)
    if not ok or queued ~= true then
        info("QUEST_SYNC_SEND_DEFERRED error=" .. tostring(queued))
        return false
    end

    last_quest_sync_frame = quest_frame
    info(string.format(
        "QUEST_SYNC_SENT logical_id=%s runtime_id=%s run=%s target=%s",
        tostring(logical_id), tostring(runtime_id), tostring(state.run), tostring(target or "")
    ))
    return true
end

send_quest_sync_ack = function(runtime_id, logical_id, target, reason)
    if not ap_ready() or not state.multiplayer_guest then return false end
    runtime_id = tonumber(runtime_id)
    logical_id = tonumber(logical_id)
    target = tostring(target or "")
    if runtime_id == nil or logical_id == nil or target == "" then return false end

    local now = safe("quest sync ack server time", function()
        return AP.APClient:get_server_time()
    end)
    local ok, queued = pcall(function()
        return AP.APClient:Bounce({
            type = QUEST_SYNC_TAG,
            version = 2,
            kind = "ack",
            logical_id = logical_id,
            runtime_id = runtime_id,
            source = tostring(AP.slot or ""),
            target = target,
            reason = tostring(reason or ""),
            time = now,
        }, nil, nil, {QUEST_SYNC_TAG})
    end)
    if not ok or queued ~= true then
        info("QUEST_SYNC_ACK_DEFERRED runtime_id=" .. tostring(runtime_id)
            .. " target=" .. target .. " error=" .. tostring(queued))
        return false
    end
    info(string.format(
        "QUEST_SYNC_ACK_SENT logical_id=%s runtime_id=%s target=%s reason=%s",
        tostring(logical_id), tostring(runtime_id), target, tostring(reason or "")
    ))
    return true
end

send_quest_sync_request = function(runtime_id, force)
    if not ap_ready() or not state.multiplayer_guest then return false end
    runtime_id = tonumber(runtime_id)
    if runtime_id == nil then return false end
    if not force and quest_frame - last_quest_sync_request_frame < QUEST_SYNC_REQUEST_FRAMES then
        return false
    end
    local now = safe("quest sync request server time", function()
        return AP.APClient:get_server_time()
    end)
    local ok, queued = pcall(function()
        return AP.APClient:Bounce({
            type = QUEST_SYNC_TAG,
            version = 2,
            kind = "request",
            runtime_id = runtime_id,
            source = tostring(AP.slot or ""),
            time = now,
        }, nil, nil, {QUEST_SYNC_TAG})
    end)
    if not ok or queued ~= true then
        info("QUEST_SYNC_REQUEST_DEFERRED runtime_id=" .. tostring(runtime_id)
            .. " error=" .. tostring(queued))
        return false
    end
    last_quest_sync_request_frame = quest_frame
    info(string.format(
        "QUEST_SYNC_REQUEST_SENT runtime_id=%s source=%s",
        tostring(runtime_id), tostring(AP.slot or "")
    ))
    return true
end

local function send_location_check(location_id)
    if not ap_ready() then return false, "not ready" end

    local ok, queued = pcall(function()
        return AP.APClient:LocationChecks({location_id})
    end)
    if not ok then return false, tostring(queued) end
    if queued ~= true then return false, "LocationChecks was not queued" end
    return true, "queued"
end

-- Returns one of:
--   confirmed: server already acknowledges the location
--   sent:      LocationChecks queued; keep durable pending until confirmation
--   awaiting:  already sent on this connection; wait for server acknowledgement
--   deferred:  connection/DataPackage not ready; retry later
--   ignored:   quest is not a location in this seed
--   blocked:   legacy soft gate rejected this clear; never make it retroactive
local function try_send_quest_check(id, ignore_permit)
    if AP == nil or id == nil then return "deferred" end

    local location_name = get_location_name_for_quest(id)
    if type(location_name) ~= "string" then
        info("No AP location mapped for quest id=" .. tostring(id))
        return "ignored"
    end

    local permitted, permit = quest_is_permitted(id)
    if not ignore_permit and not permitted then
        info(string.format(
            "CHECK_BLOCKED quest=%s location=%s missing_permit=%s",
            tostring(id), location_name, tostring(permit)
        ))
        return "blocked"
    end

    if not ap_ready() then
        info("Queued until AP is ready: id=" .. tostring(id) .. " location=" .. location_name)
        return "deferred"
    end

    local location_id = get_location_id(location_name)
    if location_id == nil then
        info("Location id not available yet for " .. location_name)
        return "deferred"
    end

    if server_has_checked(location_id) then
        sent_location_ids[location_id] = true
        info(string.format(
            "CHECK_CONFIRMED quest=%s location=%s location_id=%s",
            tostring(id), location_name, tostring(location_id)
        ))
        return "confirmed"
    end

    if sent_location_ids[location_id] then
        return "awaiting"
    end

    local ok, reason = send_location_check(location_id)
    if ok then
        sent_location_ids[location_id] = true
        info(string.format(
            "CHECK_SENT quest=%s location=%s location_id=%s reason=%s",
            tostring(id), location_name, tostring(location_id), tostring(reason)
        ))
        return "sent"
    end

    info(string.format(
        "CHECK_DEFERRED quest=%s location=%s reason=%s",
        tostring(id), location_name, tostring(reason)
    ))
    return "deferred"
end

local function remove_pending(id, reason)
    if pending_quest_ids[id] == nil then return false end
    pending_quest_ids[id] = nil
    info("CHECK_PENDING_CLEARED quest=" .. tostring(id) .. " reason=" .. tostring(reason))
    return true
end

local function queue_success(id, ignore_permit)
    if id == nil then return end
    ignore_permit = ignore_permit == true

    -- Preserve the old non-retroactive permit semantics. A clear that was not
    -- eligible at the time it happened must not become a check later.
    local location_name = get_location_name_for_quest(id)
    if type(location_name) ~= "string" then
        info("No AP location mapped for quest id=" .. tostring(id))
        return
    end

    local permitted, permit = quest_is_permitted(id)
    if not ignore_permit and not permitted then
        info(string.format(
            "CHECK_BLOCKED quest=%s location=%s missing_permit=%s",
            tostring(id), location_name, tostring(permit)
        ))
        return
    end

    pending_quest_ids[id] = { ignore_permit = ignore_permit }
    local persisted = persist_pending_state()
    if persisted then
        info("CHECK_PENDING_SAVED quest=" .. tostring(id))
    else
        err("CHECK_PENDING_SAVE_FAILED quest=" .. tostring(id))
    end

    local result = try_send_quest_check(id, ignore_permit)
    if result == "confirmed" or result == "ignored" or result == "blocked" then
        if remove_pending(id, result) then
            persist_pending_state()
        end
    end
    -- IMPORTANT: result == "sent" stays pending on disk until the server's
    -- checked_locations actually contains the location. LocationChecks(true)
    -- only means the packet was queued locally, not durably acknowledged.
end

local function notify_outcome_handlers(result, flow)
    local context = {
        run = state.run,
        logical_id = current_id(),
        runtime_id = state.runtime_started_id or state.runtime_accepted_id,
        flow = flow,
        multiplayer_guest = state.multiplayer_guest == true,
        quest_sync_source = state.quest_sync_source,
        randomized = state.randomized == true,
    }
    for i, handler in ipairs(outcome_handlers) do
        local ok, handler_error = pcall(handler, result, context)
        if not ok then err("outcome handler #" .. tostring(i) .. ": " .. tostring(handler_error)) end
    end
end

local function set_outcome(result, flow)
    if state.outcome ~= nil then return end
    state.outcome = result

    local id = current_id()
    info(string.format(
        "QUEST_OUTCOME run=%d id=%s runtime_id=%s randomized=%s result=%s flow=%s",
        state.run,
        tostring(id),
        tostring(state.runtime_started_id or state.runtime_accepted_id),
        tostring(state.randomized),
        tostring(result),
        tostring(flow)
    ))

    notify_outcome_handlers(result, flow)

    if result ~= "SUCCESS" then return end

    if state.started_id == nil or state.accepted_id == nil
        or state.started_id ~= state.accepted_id then
        info("SUCCESS ignored: quest was not confirmed as started")
        return
    end

    if state.multiplayer_guest then
        if state.guest_logical_synced then
            info(string.format(
                "CHECK_MULTIPLAYER_GUEST logical_id=%s runtime_id=%s source=%s permit_bypass=true",
                tostring(state.started_id), tostring(state.runtime_started_id),
                tostring(state.quest_sync_source)
            ))
            -- Joining another hunter is itself the access gate: the guest does
            -- not need its own Free/Event permit to receive the shared clear.
            queue_success(state.started_id, true)
        else
            info(string.format(
                "CHECK_SUPPRESSED_MULTIPLAYER_GUEST runtime_id=%s reason=quest_sync_missing",
                tostring(state.runtime_started_id or state.started_id)
            ))
        end
        return
    end

    -- The AP check always uses the logical Mission ID, never the runtime donor.
    if state.randomized and Notifications ~= nil
        and type(Notifications.show_progression) == "function" then
        Notifications.show_progression(
            "ARCHIPELAGO QUEST",
            string.format(
                "Q%s cleared (played randomized Q%s)",
                tostring(state.started_id),
                tostring(state.runtime_started_id)
            ),
            { dedupe_key = "quest_randomized_clear:" .. tostring(state.started_id), dedupe_frames = 60 }
        )
    end
    queue_success(state.started_id, false)
end

local function inspect_flow(flow)
    local name = flow_name(flow)
    if name == nil then return end

    if SUCCESS_FLOWS[name] then
        set_outcome("SUCCESS", name)
    elseif FAIL_FLOWS[name] then
        set_outcome("FAIL", name)
    elseif ABORT_FLOWS[name] then
        set_outcome("ABORT", name)
    elseif state.last_other_flow ~= name then
        state.last_other_flow = name
        info("QUEST_FLOW_OTHER flow=" .. tostring(name))
    end
end

local function find_method(type_name, signature)
    local td = sdk.find_type_definition(type_name)
    if td == nil then
        err("Type missing: " .. type_name)
        return nil
    end
    local method = td:get_method(signature)
    if method == nil then
        err("Method missing: " .. type_name .. "." .. signature)
    end
    return method
end

function Quests.add_outcome_handler(handler)
    if type(handler) ~= "function" then return false end
    outcome_handlers[#outcome_handlers + 1] = handler
    return true
end

function Quests.is_active()
    return state.started_id ~= nil and state.outcome == nil
end

function Quests.is_equipment_exempt()
    local mission_type = tonumber(state.runtime_mission_type)
    return mission_type == 0 or mission_type == 7 or mission_type == 8
end

function Quests.initialize(ap_core, items_module, equipment_module, notifications_module)
    AP = ap_core
    Items = items_module
    Equipment = equipment_module
    Notifications = notifications_module

    ap_core.add_slot_connected_handler(function(slot_data)
        pending_guest_equipment_reject = nil
        local active_before_reconnect = Quests.is_active()
        load_seed_state(slot_data)
        quest_sync_cache = {}
        last_quest_sync_frame = -999999
        last_quest_sync_request_frame = -999999

        -- Rejoining Archipelago must not change the Wilds quest identity.
        -- Force one fresh host announce / guest request so a disconnect during
        -- a live multiplayer quest cannot leave either side depending on stale
        -- pre-disconnect Bounce state.
        if active_before_reconnect then
            local runtime_id = state.runtime_started_id or state.runtime_accepted_id
            if state.multiplayer_guest then
                info(string.format(
                    "QUEST_SYNC_RECONNECT_RESYNC role=guest logical_id=%s runtime_id=%s source=%s",
                    tostring(state.started_id or state.accepted_id),
                    tostring(runtime_id), tostring(state.quest_sync_source or "")
                ))
                send_quest_sync_request(runtime_id, true)
            else
                info(string.format(
                    "QUEST_SYNC_RECONNECT_RESYNC role=host logical_id=%s runtime_id=%s",
                    tostring(state.started_id or state.accepted_id), tostring(runtime_id)
                ))
                send_quest_sync(true)
            end
        end
    end)
    ap_core.add_bounced_handler(on_quest_sync_bounced)
end

function Quests.install_hooks()
    if hook_installed then return true end

    local accept = find_method(
        "app.cQuestDirector",
        "acceptQuest(app.cActiveQuestData, app.cQuestAcceptArg, System.Boolean, System.Boolean)"
    )
    local playing = find_method("app.cQuestPlaying", "enter()")
    local flow_changed = find_method(
        "app.PlayerManager",
        "evQuestFlowChanged(app.cQuestFlowPartsBase)"
    )

    if accept == nil or playing == nil or flow_changed == nil then
        err("Quest hooks not installed: one or more verified Wilds methods are missing")
        return false
    end

    sdk.hook(accept, function(args)
        local pre_result = sdk.PreHookResult.CALL_ORIGINAL
        local ok, hook_error = pcall(function()
            local original_quest = managed(args[3])
            local logical_id = quest_id(original_quest)
            local original_mission_type = safe("get_MissionType", function()
                return original_quest and original_quest:get_MissionType()
            end)
            local main_exempt = original_mission_type == 0
            local challenge_exempt = original_mission_type == 7
            local arena_exempt = original_mission_type == 8
            local equipment_exempt = main_exempt or challenge_exempt or arena_exempt

            local accept_arg = managed(args[4])
            local is_host_start = safe("accept IsHostStart", function()
                return accept_arg and accept_arg:get_field("IsHostStart")
            end)
            local multiplayer_guest = is_host_start == false
            local received_runtime_id = logical_id
            local guest_sync = multiplayer_guest and recent_quest_sync(received_runtime_id) or nil
            local accepted_logical_id = guest_sync and tonumber(guest_sync.logical_id) or logical_id

            -- Wilds sends the host's already-randomized donor to guests. The
            -- guest does not know the host's original AP logical Mission ID.
            local permitted, permit = true, nil
            if not multiplayer_guest then
                permitted, permit = quest_is_permitted(logical_id)
            end
            if not permitted then
                local reason = "missing " .. tostring(permit)
                local should_log = state.accept_blocked_reason ~= reason
                    or state.accepted_id ~= logical_id
                state.accepted_id = logical_id
                state.runtime_accepted_id = nil
                state.started_id = nil
                state.runtime_started_id = nil
                state.randomized = false
                state.randomizer_status = "blocked_permit"
                state.outcome = nil
                state.accept_blocked_reason = reason
                if should_log then
                    info(string.format(
                        "QUEST_ACCEPT_BLOCKED_PERMIT id=%s missing_permit=%s",
                        tostring(logical_id), tostring(permit)
                    ))
                    if Notifications ~= nil and type(Notifications.show_error) == "function" then
                        Notifications.show_error("Requires " .. tostring(permit), {
                            title = "QUEST LOCKED",
                            dedupe_key = "quest_permit:" .. tostring(logical_id),
                            dedupe_frames = 300,
                        })
                    end
                end
                pre_result = sdk.PreHookResult.SKIP_ORIGINAL
                return
            end

            -- Main/story quests are always allowed regardless of AP equipment
            -- rarity. Wilds may launch/retry them automatically, so blocking
            -- acceptQuest here can create a retry/spam loop. Arena quests are
            -- also exempt because Wilds supplies their predefined equipment.
            if not equipment_exempt and Equipment ~= nil and type(Equipment.can_accept_quest) == "function" then
                local allowed, reason = Equipment.can_accept_quest()
                if not allowed then
                    local block_reason = reason or "equipment rarity locked"

                    if multiplayer_guest then
                        -- Live multiplayer traces show net.join_member fires
                        -- before acceptQuest on a guest. Let the original accept
                        -- finish, then the post-hook immediately routes the
                        -- rejection through Wilds' own join-failed/session-leave
                        -- methods. This avoids the half-joined softlock caused by
                        -- SKIP_ORIGINAL.
                        pending_guest_equipment_reject = {
                            director = managed(args[2]),
                            logical_id = accepted_logical_id,
                            runtime_id = received_runtime_id,
                            reason = block_reason,
                        }
                        clear_guest_reject_state(block_reason)
                        state.randomizer_status = "guest_equipment_reject_pending"

                        info(string.format(
                            "QUEST_GUEST_EQUIPMENT_REJECT_PENDING logical_id=%s runtime_id=%s reason=%s action=allow_original_then_cleanup",
                            tostring(accepted_logical_id), tostring(received_runtime_id),
                            tostring(block_reason)
                        ))
                        if Notifications ~= nil and type(Notifications.show_error) == "function" then
                            Notifications.show_error(block_reason, {
                                title = "QUEST BLOCKED",
                                dedupe_key = "guest_equipment:" .. tostring(received_runtime_id),
                                dedupe_frames = 180,
                            })
                        end
                        return
                    end

                    local should_log = state.accept_blocked_reason ~= block_reason
                        or state.accepted_id ~= logical_id
                    state.accepted_id = logical_id
                    state.runtime_accepted_id = nil
                    state.started_id = nil
                    state.runtime_started_id = nil
                    state.randomized = false
                    state.randomizer_status = "blocked_equipment"
                    state.outcome = nil
                    state.accept_blocked_reason = block_reason
                    if should_log then
                        info(string.format(
                            "QUEST_ACCEPT_BLOCKED_EQUIPMENT id=%s reason=%s",
                            tostring(logical_id), tostring(state.accept_blocked_reason)
                        ))
                    end
                    pre_result = sdk.PreHookResult.SKIP_ORIGINAL
                    return
                end
            elseif main_exempt then
                info("QUEST_ACCEPT_MAIN_EQUIPMENT_EXEMPT id=" .. tostring(logical_id) .. " mission_type=0")
            elseif challenge_exempt then
                info("QUEST_ACCEPT_CHALLENGE_EXEMPT id=" .. tostring(logical_id) .. " mission_type=7")
            elseif arena_exempt then
                info("QUEST_ACCEPT_ARENA_EXEMPT id=" .. tostring(logical_id) .. " mission_type=8")
            end

            local randomizer_result
            if multiplayer_guest then
                randomizer_result = {
                    quest = original_quest,
                    runtime_id = received_runtime_id,
                    randomized = guest_sync ~= nil and accepted_logical_id ~= received_runtime_id,
                    status = guest_sync ~= nil and "multiplayer_guest_synced" or "multiplayer_guest_host_runtime",
                }
                info(string.format(
                    "QUEST_RANDOMIZER_GUEST_HOST_RUNTIME logical_id=%s runtime_id=%s synced=%s host_start=false action=keep_host_donor",
                    tostring(accepted_logical_id), tostring(received_runtime_id), tostring(guest_sync ~= nil)
                ))
            else
                randomizer_result = prepare_randomized_accept(original_quest, logical_id)
            end
            local accepted_quest = randomizer_result.quest or original_quest
            local runtime_id = randomizer_result.runtime_id or logical_id

            if randomizer_result.randomized and not multiplayer_guest then
                -- Guests already receive the host donor. Do not rewrite the
                -- original accept argument or display a misleading donor->donor
                -- notification when the true AP logical ID is different.
                -- Dormant in APWorld 0.0.12 because runtime_apply=false. When
                -- 14E is enabled, replacing only the verified ActiveQuestData
                -- argument keeps the existing Wilds accept pipeline intact.
                args[3] = sdk.to_ptr(accepted_quest)
                info(string.format(
                    "QUEST_RANDOMIZER_APPLIED logical_id=%s runtime_id=%s",
                    tostring(logical_id), tostring(runtime_id)
                ))
                if Notifications ~= nil and type(Notifications.show_progression) == "function" then
                    Notifications.show_progression(
                        "QUEST RANDOMIZED",
                        string.format("Selected Q%s -> playing Q%s", tostring(logical_id), tostring(runtime_id)),
                        { dedupe_key = "quest_randomized:" .. tostring(logical_id), dedupe_frames = 60 }
                    )
                end
            elseif cached_randomizer.enabled then
                info(string.format(
                    "QUEST_RANDOMIZER_FALLBACK logical_id=%s runtime_id=%s status=%s",
                    tostring(logical_id), tostring(runtime_id), tostring(randomizer_result.status)
                ))
            end

            state.run = state.run + 1
            state.accepted_id = accepted_logical_id
            state.runtime_accepted_id = runtime_id
            state.started_id = nil
            state.runtime_started_id = nil
            state.randomized = randomizer_result.randomized == true
            state.randomizer_status = randomizer_result.status or "unknown"
            state.multiplayer_guest = multiplayer_guest
            state.guest_logical_synced = guest_sync ~= nil
            state.quest_sync_source = guest_sync and tostring(guest_sync.source or "") or nil
            state.outcome = nil
            state.accept_blocked_reason = nil

            local runtime_mission_type = safe("get_MissionType runtime", function()
                return accepted_quest and accepted_quest:get_MissionType()
            end)
            state.runtime_mission_type = runtime_mission_type
            local stage = safe("getStage", function()
                return accepted_quest and accepted_quest:getStage()
            end)
            local level = safe("getQuestLv", function()
                return accepted_quest and accepted_quest:getQuestLv()
            end)

            local permitted, permit = true, nil
            if not multiplayer_guest then
                permitted, permit = quest_is_permitted(logical_id)
            end
            info(string.format(
                "QUEST_ACCEPTED run=%d id=%s runtime_id=%s randomized=%s randomizer_status=%s type=%s stage=%s level=%s permitted=%s permit=%s main_exempt=%s challenge_exempt=%s arena_exempt=%s multiplayer_guest=%s host_start=%s",
                state.run,
                tostring(accepted_logical_id),
                tostring(runtime_id),
                tostring(state.randomized),
                tostring(state.randomizer_status),
                tostring(runtime_mission_type),
                tostring(stage),
                tostring(level),
                tostring(permitted),
                tostring(permit),
                tostring(main_exempt),
                tostring(challenge_exempt),
                tostring(arena_exempt),
                tostring(multiplayer_guest),
                tostring(is_host_start)
            ))

            if multiplayer_guest then
                if guest_sync ~= nil then
                    bind_guest_sync(guest_sync, "accept")
                else
                    send_quest_sync_request(runtime_id, true)
                end
            else
                send_quest_sync(true)
            end
        end)
        if not ok then err("accept hook: " .. tostring(hook_error)) end
        return pre_result
    end, function(retval)
        local pending = pending_guest_equipment_reject
        if pending == nil then return retval end
        pending_guest_equipment_reject = nil

        local director = pending.director
        local invite_failed_ok = false
        local leave_session_ok = false

        if director ~= nil then
            invite_failed_ok = pcall(function()
                director:call("notifyInviteJoinFailed()")
            end)
            leave_session_ok = pcall(function()
                director:call("notifyLeaveQuestSession()")
            end)
        end

        clear_guest_reject_state(pending.reason)
        info(string.format(
            "QUEST_GUEST_EQUIPMENT_REJECTED logical_id=%s runtime_id=%s invite_failed=%s leave_session=%s reason=%s",
            tostring(pending.logical_id), tostring(pending.runtime_id),
            tostring(invite_failed_ok), tostring(leave_session_ok),
            tostring(pending.reason)
        ))

        if not invite_failed_ok or not leave_session_ok then
            err(string.format(
                "QUEST_GUEST_EQUIPMENT_CLEANUP_INCOMPLETE invite_failed=%s leave_session=%s runtime_id=%s",
                tostring(invite_failed_ok), tostring(leave_session_ok),
                tostring(pending.runtime_id)
            ))
        end
        return retval
    end)

    sdk.hook(playing, function(_args)
        local ok, hook_error = pcall(function()
            state.started_id = state.accepted_id
            state.runtime_started_id = state.runtime_accepted_id
            if state.multiplayer_guest and not state.guest_logical_synced then
                local sync = recent_quest_sync(state.runtime_started_id)
                if sync ~= nil then
                    bind_guest_sync(sync, "quest_start")
                else
                    send_quest_sync_request(state.runtime_started_id, true)
                end
            elseif not state.multiplayer_guest then
                send_quest_sync(true)
            end
            local permitted, permit = quest_is_permitted(state.started_id)
            info(string.format(
                "QUEST_STARTED run=%d id=%s runtime_id=%s randomized=%s permitted=%s permit=%s",
                state.run,
                tostring(state.started_id),
                tostring(state.runtime_started_id),
                tostring(state.randomized),
                tostring(permitted),
                tostring(permit)
            ))
        end)
        if not ok then err("playing hook: " .. tostring(hook_error)) end
        return sdk.PreHookResult.CALL_ORIGINAL
    end, nil)

    sdk.hook(flow_changed, function(args)
        local ok, hook_error = pcall(function()
            inspect_flow(managed(args[3]))
        end)
        if not ok then err("flow hook: " .. tostring(hook_error)) end
        return sdk.PreHookResult.CALL_ORIGINAL
    end, nil)

    hook_installed = true
    info("Verified Wilds quest hooks installed")
    return true
end

function Quests.update()
    quest_frame = quest_frame + 1
    if not quest_state_loaded or not ap_ready() then return end

    if Quests.is_active() and not state.multiplayer_guest then
        send_quest_sync(false)
    elseif Quests.is_active() and state.multiplayer_guest and not state.guest_logical_synced then
        local runtime_id = state.runtime_started_id or state.runtime_accepted_id
        local sync = recent_quest_sync(runtime_id)
        if sync ~= nil then
            bind_guest_sync(sync, "update")
        else
            send_quest_sync_request(runtime_id, false)
        end
    end

    local changed = false
    for id, pending in pairs(pending_quest_ids) do
        local ignore_permit = type(pending) == "table" and pending.ignore_permit == true
        local result = try_send_quest_check(id, ignore_permit)
        if result == "confirmed" or result == "ignored" or result == "blocked" then
            if remove_pending(id, result) then
                changed = true
            end
        end
    end

    if changed then
        persist_pending_state()
    end
end

function Quests.draw_warning_ui()
    local pending = pending_count()
    if pending > 0 then
        imgui.text("Quest checks awaiting server confirmation: " .. tostring(pending))
    end
    if state.accept_blocked_reason ~= nil then
        imgui.text("Quest blocked: " .. tostring(state.accept_blocked_reason))
    end
end

function Quests.draw_ui()
    imgui.text("Quest accepted (logical): " .. tostring(state.accepted_id))
    imgui.text("Quest accepted (runtime): " .. tostring(state.runtime_accepted_id))
    imgui.text("Quest started (logical): " .. tostring(state.started_id))
    imgui.text("Quest started (runtime): " .. tostring(state.runtime_started_id))
    imgui.text("Quest outcome: " .. tostring(state.outcome or "-"))
    imgui.text("Multiplayer quest role: " .. (state.multiplayer_guest and "guest / host runtime" or "host/local"))
    if state.multiplayer_guest then
        imgui.text("Guest logical sync: " .. tostring(state.guest_logical_synced)
            .. " / source=" .. tostring(state.quest_sync_source or "-"))
    end

    if cached_randomizer.enabled then
        imgui.text(string.format(
            "QuestRandomizer: runtime_apply=%s / status=%s / randomized=%s",
            tostring(cached_randomizer.runtime_apply),
            tostring(state.randomizer_status),
            tostring(state.randomized)
        ))
    end

    if state.accept_blocked_reason ~= nil then
        imgui.text("Quest accept blocked: " .. tostring(state.accept_blocked_reason))
    end

    if state.accepted_id ~= nil then
        local permitted, permit = quest_is_permitted(state.accepted_id)
        if permit ~= nil then
            imgui.text("Quest permit: " .. tostring(permit) .. " / held=" .. tostring(permitted))
        end
    end

    imgui.text("Pending AP quest checks: " .. tostring(pending_count()))
    imgui.text("Quest check persistence: " .. (quest_state_key ~= nil and "ready" or "not ready"))
end

return Quests