-- Monster Hunter Wilds Archipelago - equipment loadout callback probe
-- DEBUG ONLY. Do not ship/copy this file in the normal release install.
--
-- Purpose:
--   Identify the stable GUI080004MysetMenu path used when the player LOADS
--   an equipment set. Saved equipment sets bypass the normal per-item
--   GUI080001EquipBoxController.plBoxDecide() guards.
--
-- IMPORTANT:
--   v1 hooked every method whose name looked relevant, including compiler-
--   generated callbacks such as <callbackDecideCore>b__17_0. Runtime testing
--   showed an access violation immediately after entering that callback.
--   This v2 probe therefore hooks only a tiny whitelist of normal, explicitly
--   named methods and never writes JSON from inside a hook callback.
--
-- Read-only: this script never blocks, equips, unequips, or edits save data.

local PREFIX = "[MHWildsAP LoadoutProbe] "
local OUTPUT_FILE = "MHWildsAP_equipment_loadout_probe.json"
local TYPE_NAME = "app.GUI080004MysetMenu"

local WATCH = {
    "callbackDecideCore(via.gui.Control, via.gui.SelectItem, System.UInt32)",
    "selectMyset(System.Int32)",
    "getEquipMyset(System.Int32)",
    "applyHunterEquip()",
}

local state = {
    installed = false,
    hooked = {},
    missing = {},
    events = {},
    last_error = nil,
    dirty = false,
    frame = 0,
    last_event_frame = -1,
}

local function info(message)
    log.info(PREFIX .. tostring(message))
end

local function err(message)
    state.last_error = tostring(message)
    log.error(PREFIX .. tostring(message))
end

local function save_output(reason)
    local payload = {
        schema_version = 2,
        read_only = true,
        crash_safe_whitelist = true,
        type_name = TYPE_NAME,
        reason = reason,
        watched = WATCH,
        hooked = state.hooked,
        missing = state.missing,
        events = state.events,
        last_error = state.last_error,
    }

    local ok, result = pcall(function()
        return json.dump_file(OUTPUT_FILE, payload, 2)
    end)
    if not ok or result == false then
        err("Could not write " .. OUTPUT_FILE .. ": " .. tostring(result))
        return false
    end
    return true
end

local function add_event(signature)
    state.events[#state.events + 1] = {
        signature = signature,
        frame = state.frame,
        clock = os.clock(),
    }
    if #state.events > 50 then table.remove(state.events, 1) end

    -- Keep the hook itself deliberately trivial. In particular, do not call
    -- json.dump_file or inspect managed arguments here.
    state.dirty = true
    state.last_event_frame = state.frame
    info("CALL " .. tostring(signature))
end

local function install_one(td, signature)
    local method = nil
    local ok_find, found = pcall(function()
        return td:get_method(signature)
    end)
    if ok_find then method = found end

    if method == nil then
        state.missing[#state.missing + 1] = signature
        info("HOOK_MISSING " .. signature)
        return false
    end

    local ok_hook, hook_error = pcall(function()
        sdk.hook(method, function(_args)
            add_event(signature)
            return sdk.PreHookResult.CALL_ORIGINAL
        end, nil)
    end)

    if not ok_hook then
        state.missing[#state.missing + 1] = signature
        info("HOOK_SKIPPED " .. signature .. " reason=" .. tostring(hook_error))
        return false
    end

    state.hooked[#state.hooked + 1] = signature
    info("HOOK_INSTALLED " .. signature)
    return true
end

local function install()
    local td = sdk.find_type_definition(TYPE_NAME)
    if td == nil then
        err("TYPE_MISSING " .. TYPE_NAME)
        save_output("TYPE_MISSING")
        return false
    end

    for _, signature in ipairs(WATCH) do
        install_one(td, signature)
    end

    state.installed = #state.hooked > 0
    save_output("INSTALLED")
    info(string.format(
        "READY_SAFE_V2 type=%s hooks=%d missing=%d output=reframework/data/%s",
        TYPE_NAME, #state.hooked, #state.missing, OUTPUT_FILE
    ))
    return state.installed
end

re.on_frame(function()
    state.frame = state.frame + 1

    -- Flush diagnostics outside the hooked game call. Waiting one frame keeps
    -- filesystem/JSON work away from the equipment-set transaction itself.
    if state.dirty and state.frame > state.last_event_frame then
        state.dirty = false
        save_output("EVENTS")
    end
end)

re.on_draw_ui(function()
    if imgui.tree_node("MHWilds AP - Equipment Loadout Probe [DEBUG]") then
        imgui.text("Read-only Step 9R equipment-set probe - SAFE V2")
        imgui.text("Type: " .. TYPE_NAME)
        imgui.text("Installed: " .. tostring(state.installed))
        imgui.text("Whitelisted hooks: " .. tostring(#state.hooked))
        imgui.text("Calls captured: " .. tostring(#state.events))
        imgui.text("Output: reframework/data/" .. OUTPUT_FILE)
        if state.last_error ~= nil then
            imgui.text("Last error: " .. tostring(state.last_error))
        end
        if imgui.button("Write probe snapshot") then
            save_output("MANUAL")
            info("MANUAL_DUMP output=reframework/data/" .. OUTPUT_FILE)
        end
        imgui.tree_pop()
    end
end)

install()
