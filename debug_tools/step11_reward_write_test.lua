-- Monster Hunter Wilds Archipelago - Step 11 physical reward write test
-- DEBUG ONLY / WRITES THE CURRENT CHARACTER SAVE.
--
-- Nothing runs automatically. The user must press the explicit test button.
-- It applies one of every Step 11 pack through the same RewardsNative path used
-- by production and writes before/after snapshots for review.

local Rewards = require("AP_CLIENT/RewardsNative")
Rewards.initialize()

local OUTPUT_FILE = "MHWildsAP_step11_reward_test.json"
local RESTART_SNAPSHOT_FILE = "MHWildsAP_step11_reward_restart_snapshot.json"
local PREFIX = "[MHWildsAP Step11RewardTest] "

-- Preserve the full write-test report across the required restart, but never
-- leave an old restart snapshot around where it could be mistaken for a new
-- persistence check.
pcall(function() os.remove(RESTART_SNAPSHOT_FILE) end)

local state = {
    running = false,
    done = false,
    current_pack = nil,
    current_pack_index = 0,
    current_component = 0,
    pack_names = Rewards.get_pack_names(),
    report = nil,
    last_error = nil,
}

local function info(message)
    log.info(PREFIX .. tostring(message))
end

local function err(message)
    state.last_error = tostring(message)
    log.error(PREFIX .. tostring(message))
end

local function write_json(path, data)
    local ok, result = pcall(function()
        return json.dump_file(path, data, 2)
    end)
    if not ok or result == false then
        err("Could not write " .. path .. ": " .. tostring(result))
        return false
    end
    info("REPORT_WRITTEN reframework/data/" .. path)
    return true
end

local function write_report()
    if state.report == nil then return end
    state.report.after = Rewards.read_debug_snapshot()
    state.report.done = state.done
    state.report.last_error = state.last_error
    write_json(OUTPUT_FILE, state.report)
end

local function write_restart_snapshot()
    write_json(RESTART_SNAPSHOT_FILE, {
        schema_version = 1,
        debug_only = true,
        writes_save = false,
        purpose = "Verify Step 11 physical rewards after a Wilds restart",
        snapshot = Rewards.read_debug_snapshot(),
    })
end

local run_next_component

local function finish_test()
    state.running = false
    state.done = true
    state.current_pack = nil
    state.current_component = 0
    if state.report ~= nil then
        state.report.success = state.last_error == nil
    end
    write_report()
    info("FULL_TEST_COMPLETE success=" .. tostring(state.last_error == nil))
end

local function run_next_pack()
    state.current_pack_index = state.current_pack_index + 1
    if state.current_pack_index > #state.pack_names then
        finish_test()
        return
    end

    state.current_pack = state.pack_names[state.current_pack_index]
    state.current_component = 1
    info(string.format(
        "PACK_BEGIN %d/%d %s :: %s",
        state.current_pack_index,
        #state.pack_names,
        state.current_pack,
        tostring(Rewards.describe_pack(state.current_pack))
    ))
    run_next_component()
end

run_next_component = function()
    local pack_name = state.current_pack
    local component_index = state.current_component
    local count = Rewards.component_count(pack_name)
    if component_index > count then
        info("PACK_COMPLETE " .. tostring(pack_name))
        run_next_pack()
        return
    end

    local queued = Rewards.enqueue_component(pack_name, component_index, function(success, detail)
        if state.report ~= nil then
            state.report.steps[#state.report.steps + 1] = {
                pack = pack_name,
                component = component_index,
                success = success,
                detail = detail,
            }
        end

        if not success then
            err(string.format(
                "TEST_FAILED pack=%s component=%d detail=%s",
                tostring(pack_name), component_index, tostring(detail)
            ))
            state.running = false
            state.done = true
            write_report()
            return
        end

        state.current_component = component_index + 1
        run_next_component()
    end)

    if not queued then
        err("Could not queue reward component for " .. tostring(pack_name))
        state.running = false
        state.done = true
        write_report()
    end
end

local function start_full_test()
    if state.running then return end
    state.running = true
    state.done = false
    state.last_error = nil
    state.current_pack_index = 0
    state.current_pack = nil
    state.current_component = 0
    state.report = {
        schema_version = 1,
        debug_only = true,
        writes_save = true,
        purpose = "Validate all Step 11 physical filler packs through production RewardsNative APIs",
        before = Rewards.read_debug_snapshot(),
        after = nil,
        steps = {},
        success = false,
        done = false,
    }
    info("FULL_TEST_BEGIN; this intentionally grants one of every filler pack")
    run_next_pack()
end

re.on_draw_ui(function()
    if imgui.tree_node("MHWilds AP - Step 11 Reward Write Test [DEBUG]") then
        imgui.text("WARNING: this test WRITES items/money/points to the loaded character.")
        imgui.text("Nothing is granted until you press the explicit full-test button.")
        imgui.separator()
        imgui.text("Running: " .. tostring(state.running))
        imgui.text("Done: " .. tostring(state.done))
        imgui.text("Current pack: " .. tostring(state.current_pack))
        imgui.text("Write report: reframework/data/" .. OUTPUT_FILE)
        imgui.text("Restart snapshot: reframework/data/" .. RESTART_SNAPSHOT_FILE)
        if state.last_error ~= nil then
            imgui.text("Last error: " .. tostring(state.last_error))
        end
        imgui.separator()
        for _, name in ipairs(state.pack_names) do
            imgui.text(name .. " = " .. tostring(Rewards.describe_pack(name)))
        end
        imgui.separator()
        if not state.running and imgui.button("RUN FULL STEP 11 WRITE TEST - grant every pack once") then
            start_full_test()
        end
        if not state.running and imgui.button("Write restart/current snapshot (no rewards)") then
            write_restart_snapshot()
        end
        imgui.tree_pop()
    end
end)

info("Loaded. Write test is MANUAL ONLY; open REFramework UI to run it.")
