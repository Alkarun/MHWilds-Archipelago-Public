-- Monster Hunter Wilds Archipelago - Step 14 QuestRandomizer probe
-- DEBUG ONLY / READ ONLY.
--
-- Validates the seed-owned logical Mission ID -> runtime donor Mission ID map
-- against Wilds' live MissionManager data. It never accepts/posts a quest,
-- never writes save data, never sends LocationChecks, and never rerolls.

local PREFIX = "[MHWildsAP Step14RandomizerProbe] "
local OUTPUT_FILE = "MHWildsAP_step14_randomizer_probe.json"

local state = {
    scanned = false,
    last_error = nil,
    payload = nil,
}

local function info(message)
    log.info(PREFIX .. tostring(message))
end

local function err(message)
    state.last_error = tostring(message)
    log.error(PREFIX .. tostring(message))
end

local function quiet(fn)
    local ok, value = pcall(fn)
    if not ok then return nil end
    return value
end

local function phase(level)
    level = tonumber(level)
    if level == nil then return nil end
    return level <= 3 and "low" or "high"
end

local function full_type_name(td)
    if td == nil then return nil end
    return quiet(function() return td:get_full_name() end)
end

local function object_type_name(obj)
    if obj == nil then return nil end
    return full_type_name(quiet(function() return obj:get_type_definition() end))
end

local function array_values(array)
    local out = {}
    if array == nil then return out end
    local count = quiet(function() return array:get_Count() end)
    if type(count) ~= "number" then return out end
    for index = 0, count - 1 do
        local value = quiet(function() return array:get_Item(index) end)
        if value ~= nil then out[#out + 1] = value end
    end
    return out
end

local function construct_active_quest(quest_data)
    if quest_data == nil then
        return nil, "quest_data is nil"
    end

    -- Match the working construction pattern used by kmy0/QuestRandomizer:
    -- create_instance(..., true), invoke the QuestData ctor, then add_ref().
    -- The previous Step 14 probe used the default simplify_obj mode and added
    -- a reference before the ctor; Wilds returned 0/95 valid constructions.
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

    local ok_ref, ref_error = pcall(function()
        active:add_ref()
    end)
    if not ok_ref then
        return nil, "cActiveQuestData add_ref failed: " .. tostring(ref_error)
    end

    return active, nil
end

local function resolve_quest(mission_manager, id)
    local out = {
        requested_id = tonumber(id),
        found = false,
        stream_found = false,
        stream_enabled = nil,
        quest_data_type = nil,
        active_type = nil,
        mission_id = nil,
        mission_type = nil,
        level = nil,
        stage = nil,
        target_enemy_ids = {},
    }

    if mission_manager == nil or out.requested_id == nil then
        out.error = "invalid MissionManager or Mission ID"
        return out
    end

    local stream = quiet(function()
        return mission_manager:getStreamQuestDataFromID(out.requested_id)
    end)
    if stream ~= nil then
        out.stream_found = true
        out.stream_enabled = quiet(function() return stream:isEnable() end)
    end

    local quest_data = quiet(function()
        return mission_manager:getQuestData(out.requested_id)
    end)
    out.quest_data_type = object_type_name(quest_data)
    if quest_data == nil then
        out.error = "MissionManager.getQuestData returned nil"
        return out
    end

    local active, construct_error = construct_active_quest(quest_data)
    if active == nil then
        out.error = construct_error or "could not construct app.cActiveQuestData"
        return out
    end
    out.active_type = object_type_name(active)

    out.mission_id = quiet(function() return active:get_MissionId() end)
    out.mission_type = quiet(function() return active:get_MissionType() end)
    out.level = quiet(function() return active:getQuestLv() end)
    out.stage = quiet(function() return active:getStage() end)
    out.target_enemy_ids = array_values(quiet(function() return active:getTargetEmId() end))
    out.found = tonumber(out.mission_id) == out.requested_id
    if not out.found and out.error == nil then
        out.error = "constructed Mission ID does not match requested ID"
    end
    return out
end

local function type_contract(type_name)
    local td = sdk.find_type_definition(type_name)
    local out = {
        type_name = type_name,
        found = td ~= nil,
        fields = {},
        methods = {},
    }
    if td == nil then return out end

    local fields = quiet(function() return td:get_fields() end)
    if fields ~= nil then
        pcall(function()
            for _, field in pairs(fields) do
                out.fields[#out.fields + 1] = {
                    name = quiet(function() return field:get_name() end),
                    type = full_type_name(quiet(function() return field:get_type() end)),
                }
            end
        end)
    end

    local methods = quiet(function() return td:get_methods() end)
    if methods ~= nil then
        pcall(function()
            for _, method in pairs(methods) do
                local name = quiet(function() return method:get_name() end)
                if name == ".ctor" or (type(name) == "string" and string.find(string.lower(name), "quest", 1, true)) then
                    local params = {}
                    local param_types = quiet(function() return method:get_param_types() end)
                    if param_types ~= nil then
                        pcall(function()
                            for _, pt in pairs(param_types) do
                                params[#params + 1] = full_type_name(pt) or "?"
                            end
                        end)
                    end
                    out.methods[#out.methods + 1] = {
                        name = name,
                        params = params,
                        return_type = full_type_name(quiet(function() return method:get_return_type() end)),
                    }
                end
            end
        end)
    end

    return out
end

local function mapping_from_slot_data()
    local ap = rawget(_G, "AP_REF")
    if type(ap) ~= "table" or not ap.slot_connected then
        return nil, "Archipelago slot is not connected"
    end
    local slot_data = ap.slot_data
    if type(slot_data) ~= "table" then
        return nil, "slot_data unavailable"
    end
    local config = slot_data.quest_randomizer
    if type(config) ~= "table" then
        return nil, "quest_randomizer slot_data unavailable (requires current Step 14 APWorld seed)"
    end
    if config.enabled ~= true then
        return nil, "quest_randomizer is disabled for this seed"
    end
    if type(config.mapping) ~= "table" then
        return nil, "quest_randomizer mapping missing"
    end
    return config, nil
end

local function scan()
    state.last_error = nil

    local config, reason = mapping_from_slot_data()
    if config == nil then
        err(reason)
        return false
    end

    local mission_manager = sdk.get_managed_singleton("app.MissionManager")
    if mission_manager == nil then
        err("app.MissionManager singleton unavailable; load a character and retry")
        return false
    end

    local logical_ids = {}
    for key, _ in pairs(config.mapping) do
        local id = tonumber(key)
        if id ~= nil then logical_ids[#logical_ids + 1] = id end
    end
    table.sort(logical_ids)

    local rows = {}
    local valid_count = 0
    local invalid_count = 0
    local fallback_identity_count = 0
    local delta = tonumber(config.difficulty_delta) or 3

    for _, logical_id in ipairs(logical_ids) do
        local runtime_id = tonumber(config.mapping[tostring(logical_id)] or config.mapping[logical_id])
        local logical = resolve_quest(mission_manager, logical_id)
        local runtime = resolve_quest(mission_manager, runtime_id)

        local reasons = {}
        if not logical.found then reasons[#reasons + 1] = "logical_missing" end
        if not runtime.found then reasons[#reasons + 1] = "runtime_missing" end
        if logical.found and tonumber(logical.mission_type) ~= 2 then
            reasons[#reasons + 1] = "logical_not_free"
        end
        if runtime.found and tonumber(runtime.mission_type) ~= 2 then
            reasons[#reasons + 1] = "runtime_not_free"
        end
        if logical.found and runtime.found then
            if phase(logical.level) ~= phase(runtime.level) then
                reasons[#reasons + 1] = "rank_phase_mismatch"
            end
            if tonumber(logical.stage) ~= tonumber(runtime.stage) then
                reasons[#reasons + 1] = "stage_mismatch"
            end
            if math.abs((tonumber(logical.level) or 999) - (tonumber(runtime.level) or -999)) > delta then
                reasons[#reasons + 1] = "difficulty_delta_exceeded"
            end
        end

        local valid = #reasons == 0
        if valid then valid_count = valid_count + 1 else invalid_count = invalid_count + 1 end
        if logical_id == runtime_id then fallback_identity_count = fallback_identity_count + 1 end

        rows[#rows + 1] = {
            logical_id = logical_id,
            runtime_id = runtime_id,
            valid = valid,
            reasons = reasons,
            logical = logical,
            runtime = runtime,
        }
    end

    local ap = rawget(_G, "AP_REF")
    state.payload = {
        schema = 2,
        read_only = true,
        seed = ap and ap.APClient and quiet(function() return ap.APClient:get_seed() end) or nil,
        slot = ap and ap.APClient and quiet(function() return ap.APClient:get_slot() end) or nil,
        world_version = ap and ap.seed_world_version or nil,
        randomizer = {
            enabled = config.enabled == true,
            runtime_apply = config.runtime_apply == true,
            same_stage_required = config.same_stage_required == true,
            difficulty_delta = delta,
            eligible_categories = config.eligible_categories,
            mapping_count = #logical_ids,
        },
        type_contracts = {
            active_quest = type_contract("app.cActiveQuestData"),
            quest_accept_arg = type_contract("app.cQuestAcceptArg"),
        },
        summary = {
            valid = valid_count,
            invalid = invalid_count,
            identity_fallbacks = fallback_identity_count,
        },
        rows = rows,
    }

    local ok, dump_result = pcall(function()
        return json.dump_file(OUTPUT_FILE, state.payload, 4)
    end)
    if not ok or dump_result == false then
        err("failed to write " .. OUTPUT_FILE .. ": " .. tostring(dump_result))
        return false
    end

    state.scanned = true
    info(string.format(
        "SCAN_COMPLETE schema=2 mappings=%d valid=%d invalid=%d identity_fallbacks=%d output=%s",
        #logical_ids, valid_count, invalid_count, fallback_identity_count, OUTPUT_FILE
    ))
    return true
end

re.on_draw_ui(function()
    if imgui.tree_node("MHWilds AP - Step 14 QuestRandomizer Probe [DEBUG / READ ONLY]") then
        imgui.text("Validates seed mapping against live Wilds quest data.")
        imgui.text("No quest launch, save write, AP check, or reroll is performed.")

        if imgui.button("Scan Step 14 mapping") then
            scan()
        end

        if state.payload ~= nil and state.payload.summary ~= nil then
            local summary = state.payload.summary
            imgui.text(string.format(
                "Last scan: valid=%s invalid=%s identity_fallbacks=%s",
                tostring(summary.valid),
                tostring(summary.invalid),
                tostring(summary.identity_fallbacks)
            ))
        elseif not state.scanned then
            imgui.text("Last scan: not run")
        end

        if state.last_error ~= nil then
            imgui.text("Last error: " .. tostring(state.last_error))
        end

        imgui.text("Output: reframework/data/" .. OUTPUT_FILE)
        imgui.tree_pop()
    end
end)

info("Loaded read-only Step 14 QuestRandomizer probe schema=2")