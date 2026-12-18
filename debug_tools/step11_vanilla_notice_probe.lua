-- Monster Hunter Wilds Archipelago - native notice probe
-- DEBUG ONLY / HUD-ONLY WRITES.
--
-- Safety policy:
--   * only runtime-validated or exact vanilla-observed HUD routes are callable:
--       - createItemLog(...)
--       - addSystemLog(System.String)
--       - addSystemTextWithTitleLog(..., LOG_0132, ...)
--       - addSystemTextLog(LOG 228, ..., nil, 0), observed vanilla -> PanelTextFix
--   * all other ChatManager routes are OBSERVED PASSIVELY only.
--   * no inventory/save writes, no original calls skipped.
--
-- Why: mixing a LOG_ID with the wrong MessageElement family can enqueue a log
-- successfully and still crash later when GUI020100 builds the panel. In
-- particular, LOG_0132 + addSystemTextLog() was proven unsafe at runtime.

local PREFIX = "[MHWildsAP Step11VanillaNoticeProbe] "
local OUTPUT_FILE = "MHWildsAP_step11_vanilla_notice_probe.json"

local state = {
    schema_version = 7,
    hook_installed = false,
    route_hooks = {},
    route_calls = {},
    events = {},
    hud_tests = {},
    last_error = nil,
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

local function object_type_name(obj)
    if obj == nil then return nil end
    return quiet(function() return obj:get_type_definition():get_full_name() end)
end

local function scalarize(value, depth)
    depth = depth or 0
    if value == nil or depth > 3 then return nil end
    local kind = type(value)
    if kind == "number" or kind == "string" or kind == "boolean" then return value end
    for _, field_name in ipairs({ "_Value", "Value", "value__" }) do
        local nested = quiet(function() return value:get_field(field_name) end)
        if nested ~= nil then
            local scalar = scalarize(nested, depth + 1)
            if scalar ~= nil then return scalar end
        end
    end
    return nil
end

local function hook_arg_int(value)
    if value == nil then return nil end
    local v = quiet(function() return sdk.to_int64(value) end)
    if v ~= nil then return v end
    local scalar = scalarize(value, 0)
    if scalar ~= nil then return scalar end
    return tostring(value)
end

-- REFramework hook argument slots are pointer-sized. For actual System.Int32
-- parameters the upper 32 bits can contain unrelated/undefined bits; only the
-- low 32 bits belong to the managed argument. This fixes captures such as
-- 0x0000000100000000, whose real Int32 value is 0.
local function hook_arg_i32(value)
    local raw = hook_arg_int(value)
    if type(raw) ~= "number" then return raw end
    local low = raw % 4294967296
    if low >= 2147483648 then low = low - 4294967296 end
    return low
end

local function hook_arg_bool(value)
    local raw = hook_arg_int(value)
    if type(raw) ~= "number" then return raw end
    return (raw % 256) ~= 0
end

local function hook_arg_present(value)
    if value == nil then return false end
    local v = quiet(function() return sdk.to_int64(value) end)
    if type(v) == "number" then return v ~= 0 end
    return true
end

local function write_report(reason)
    local report = {
        schema_version = state.schema_version,
        debug_only = true,
        save_writes = false,
        inventory_writes = false,
        hud_test_writes = true,
        unsafe_gallery_removed = true,
        purpose = "Safely map native Monster Hunter Wilds notice routes for Archipelago",
        reason = reason,
        hook_installed = state.hook_installed,
        route_hooks = state.route_hooks,
        route_calls = state.route_calls,
        events = state.events,
        hud_tests = state.hud_tests,
        last_error = state.last_error,
    }
    local ok, result = pcall(function() return json.dump_file(OUTPUT_FILE, report, 2) end)
    if not ok or result == false then
        err("Could not write " .. OUTPUT_FILE .. ": " .. tostring(result))
        return false
    end
    info("REPORT_WRITTEN reason=" .. tostring(reason)
        .. " events=" .. tostring(#state.events)
        .. " route_calls=" .. tostring(#state.route_calls)
        .. " output=reframework/data/" .. OUTPUT_FILE)
    return true
end

local function record_hud_test(kind, ok, detail)
    state.hud_tests[#state.hud_tests + 1] = {
        index = #state.hud_tests + 1,
        kind = kind,
        success = ok == true,
        detail = tostring(detail),
    }
    if ok then
        info("HUD_TEST_QUEUED kind=" .. tostring(kind) .. " detail=" .. tostring(detail))
    else
        err("HUD_TEST_FAILED kind=" .. tostring(kind) .. " detail=" .. tostring(detail))
    end
    write_report("hud_test_" .. tostring(kind))
end

local function get_chat_manager()
    return quiet(function() return sdk.get_managed_singleton("app.ChatManager") end)
end

local function enum_static_value(type_name, field_name)
    local td = sdk.find_type_definition(type_name)
    if td == nil then return nil end
    local field = quiet(function() return td:get_field(field_name) end)
    if field == nil then return nil end
    return scalarize(quiet(function() return field:get_data(nil) end), 0)
end

local function create_gui_message(message_text)
    local ok, obj_or_error = pcall(function()
        local obj = sdk.create_instance("ace.cGUIMessageInfo")
        if obj == nil then error("sdk.create_instance(ace.cGUIMessageInfo) returned nil") end
        obj = obj:add_ref()
        if obj == nil then error("ace.cGUIMessageInfo:add_ref() returned nil") end
        obj:call("setMessageInfo(System.String)", tostring(message_text))
        return obj
    end)
    if not ok then return nil, tostring(obj_or_error) end
    return obj_or_error, nil
end

-- -------------------------------------------------------------------------
-- Known-safe / exact-observed HUD tests only
-- -------------------------------------------------------------------------

local function test_item_notice()
    local chat = get_chat_manager()
    if chat == nil then
        record_hud_test("item", false, "ChatManager unavailable")
        return
    end
    local ok, result = pcall(function()
        return chat:call(
            "createItemLog(app.ItemDef.ID, System.Int16, app.ItemDef.ID)",
            2, 5, -1
        )
    end)
    record_hud_test("item", ok, ok and "Mega Potion x5 (display only)" or result)
end

local function test_system_log()
    local chat = get_chat_manager()
    if chat == nil then
        record_hud_test("system", false, "ChatManager unavailable")
        return
    end
    local text = "[Archipelago] Native info test"
    local ok, result = pcall(function()
        return chat:call("addSystemLog(System.String)", text)
    end)
    record_hud_test("system", ok, ok and text or result)
end

local function test_titled(title, body, kind)
    local chat = get_chat_manager()
    if chat == nil then
        record_hud_test(kind, false, "ChatManager unavailable")
        return
    end

    local log_id = enum_static_value("app.ChatDef.LOG_ID", "LOG_0132")
    if log_id == nil then
        record_hud_test(kind, false, "LOG_0132 unavailable")
        return
    end

    local title_msg, title_error = create_gui_message(title)
    if title_msg == nil then
        record_hud_test(kind, false, "title cGUIMessageInfo failed: " .. tostring(title_error))
        return
    end
    local body_msg, body_error = create_gui_message(body)
    if body_msg == nil then
        record_hud_test(kind, false, "body cGUIMessageInfo failed: " .. tostring(body_error))
        return
    end

    local ok, result = pcall(function()
        return chat:call(
            "addSystemTextWithTitleLog(app.ChatDef.LOG_ID, ace.cGUIMessageInfo, ace.cGUIMessageInfo, System.Int32, System.Int32, System.Boolean)",
            log_id, title_msg, body_msg, 0, 0, false
        )
    end)
    record_hud_test(kind, ok, ok and (title .. " | " .. body) or result)
end

-- Exact route observed from vanilla at runtime:
-- addSystemTextLog(LOG_ID=228, message, context=nil, param=0)
-- -> SystemTextMessage -> app.cGUI020100PanelTextFix.
-- Unlike the old crashing test, this does NOT reuse LOG_0132.
local function test_observed_textfix()
    local chat = get_chat_manager()
    if chat == nil then
        record_hud_test("observed_textfix_228", false, "ChatManager unavailable")
        return
    end

    local msg, msg_error = create_gui_message("Equipement refuse\nRarete trop elevee : R8 > R1")
    if msg == nil then
        record_hud_test("observed_textfix_228", false, "cGUIMessageInfo failed: " .. tostring(msg_error))
        return
    end

    local ok, result = pcall(function()
        return chat:call(
            "addSystemTextLog(app.ChatDef.LOG_ID, ace.cGUIMessageInfo, app.cGameContext, System.Int32)",
            228, msg, nil, 0
        )
    end)
    record_hud_test(
        "observed_textfix_228",
        ok,
        ok and "Vanilla-observed route LOG 228 -> expected PanelTextFix" or result
    )
end

-- -------------------------------------------------------------------------
-- Passive tracing of native ChatManager routes.
-- Do NOT call unvalidated methods from the probe. We only observe vanilla calls.
-- -------------------------------------------------------------------------

local function record_route(method_name, details)
    local row = {
        index = #state.route_calls + 1,
        method = method_name,
        details = details or {},
    }
    state.route_calls[#state.route_calls + 1] = row

    local log_id = row.details.log_id
    info("CHAT_ROUTE method=" .. tostring(method_name)
        .. (log_id ~= nil and (" log_id=" .. tostring(log_id)) or "")
        .. " call=" .. tostring(row.index))
end

local function install_route_hook(signature, recorder)
    local td = sdk.find_type_definition("app.ChatManager")
    local method = td and td:get_method(signature) or nil
    if method == nil then
        state.route_hooks[signature] = "missing"
        info("ROUTE_HOOK_MISSING " .. signature)
        return false
    end

    local ok, hook_error = pcall(function()
        sdk.hook(method, function(args)
            local success, rec_error = pcall(function()
                recorder(args)
            end)
            if not success then
                err("Passive route recorder failed for " .. signature .. ": " .. tostring(rec_error))
            end
        end, function(retval)
            return retval
        end)
    end)

    if not ok then
        state.route_hooks[signature] = "hook_failed: " .. tostring(hook_error)
        err("ROUTE_HOOK_FAILED " .. signature .. " error=" .. tostring(hook_error))
        return false
    end

    state.route_hooks[signature] = "installed_passive"
    return true
end

local function install_passive_route_hooks()
    install_route_hook(
        "addSystemTextLog(app.ChatDef.LOG_ID, ace.cGUIMessageInfo, app.cGameContext, System.Int32)",
        function(args)
            record_route("addSystemTextLog", {
                log_id = hook_arg_i32(args[3]),
                message_present = hook_arg_present(args[4]),
                context_present = hook_arg_present(args[5]),
                param_int = hook_arg_i32(args[6]),
            })
        end
    )

    install_route_hook(
        "addSystemTextWithTitleLog(app.ChatDef.LOG_ID, ace.cGUIMessageInfo, ace.cGUIMessageInfo, System.Int32, System.Int32, System.Boolean)",
        function(args)
            record_route("addSystemTextWithTitleLog", {
                log_id = hook_arg_i32(args[3]),
                title_present = hook_arg_present(args[4]),
                body_present = hook_arg_present(args[5]),
                param_a = hook_arg_i32(args[6]),
                param_b = hook_arg_i32(args[7]),
                flag = hook_arg_bool(args[8]),
            })
        end
    )

    install_route_hook(
        "addRecommendLog(app.ChatDef.LOG_ID, System.Int32, ace.cGUIMessageInfo, System.Boolean)",
        function(args)
            record_route("addRecommendLog", {
                log_id = hook_arg_i32(args[3]),
                param_int = hook_arg_i32(args[4]),
                message_present = hook_arg_present(args[5]),
                flag = hook_arg_bool(args[6]),
            })
        end
    )

    install_route_hook(
        "addRecommendLogSpOffer(app.ChatDef.LOG_ID, System.Int32, ace.cGUIMessageInfo, System.Boolean)",
        function(args)
            record_route("addRecommendLogSpOffer", {
                log_id = hook_arg_i32(args[3]),
                param_int = hook_arg_i32(args[4]),
                message_present = hook_arg_present(args[5]),
                flag = hook_arg_bool(args[6]),
            })
        end
    )

    install_route_hook(
        "addRecommendLogBase(app.ChatDef.ImportantMessage, System.Int32, System.Boolean)",
        function(args)
            record_route("addRecommendLogBase", {
                message_present = hook_arg_present(args[3]),
                param_int = hook_arg_i32(args[4]),
                flag = hook_arg_bool(args[5]),
            })
        end
    )

    install_route_hook(
        "newImportantLog(app.ChatDef.LOG_ID, ace.cGUIMessageInfo, app.cGameContext, System.Nullable`1<System.Guid>, app.net_session_manager.SESSION_TYPE, System.Int32)",
        function(args)
            record_route("newImportantLog", {
                log_id = hook_arg_i32(args[3]),
                message_present = hook_arg_present(args[4]),
                context_present = hook_arg_present(args[5]),
                nullable_guid_present = hook_arg_present(args[6]),
                session_type = hook_arg_i32(args[7]),
                param_int = hook_arg_i32(args[8]),
            })
        end
    )
end

-- -------------------------------------------------------------------------
-- Passive panel observer
-- -------------------------------------------------------------------------

local function inspect_message_element(log_obj)
    if log_obj == nil then return nil end
    return {
        type = object_type_name(log_obj),
        chat_log_id = quiet(function() return log_obj:call("get_ChatLogId") end),
        log_id = quiet(function() return log_obj:call("get_LogId") end),
        msg_type = quiet(function() return log_obj:call("get_MsgType") end),
        message_info_type = object_type_name(quiet(function() return log_obj:call("get_MessageInfo") end)),
    }
end

local function install_disp_panel_hook()
    local td = sdk.find_type_definition("app.GUI020100")
    local method = td and td:get_method("dispPanel(app.cGUI020100PanelBase)") or nil
    if method == nil then
        err("app.GUI020100.dispPanel(app.cGUI020100PanelBase) not found")
        write_report("panel_hook_missing")
        return false
    end

    local ok, hook_error = pcall(function()
        sdk.hook(method, function(args)
            local panel = quiet(function() return sdk.to_managed_object(args[3]) end)
            local panel_type = object_type_name(panel)
            local log_obj = quiet(function() return panel and panel:call("get_Log") or nil end)
            local log_info = inspect_message_element(log_obj)

            local event = {
                index = #state.events + 1,
                panel_type = panel_type,
                log = log_info,
                last_route_call_index = #state.route_calls,
                last_route_method = #state.route_calls > 0 and state.route_calls[#state.route_calls].method or nil,
            }
            state.events[#state.events + 1] = event

            info("DISP_PANEL type=" .. tostring(panel_type)
                .. " log_type=" .. tostring(log_info and log_info.type)
                .. " chat_log_id=" .. tostring(log_info and log_info.chat_log_id)
                .. " msg_type=" .. tostring(log_info and log_info.msg_type)
                .. " event=" .. tostring(event.index)
                .. " last_route=" .. tostring(event.last_route_method))

            if #state.events <= 100 then write_report("panel_observed") end
        end, function(retval)
            return retval
        end)
    end)

    if not ok then
        err("Panel hook install failed: " .. tostring(hook_error))
        write_report("panel_hook_failed")
        return false
    end

    state.hook_installed = true
    info("HOOK_INSTALLED app.GUI020100.dispPanel(app.cGUI020100PanelBase)")
    return true
end

install_passive_route_hooks()
install_disp_panel_hook()
write_report("hooks_installed")

re.on_draw_ui(function()
    if imgui.tree_node("MHWilds AP - Step 11 Native Notice Probe [DEBUG]") then
        imgui.text("SAFE MODE: no inventory/save writes; unsafe panel gallery removed.")
        imgui.text("Only validated or exact vanilla-observed HUD calls are callable.")
        imgui.text("Panel hook installed: " .. tostring(state.hook_installed))
        imgui.text("Observed panels: " .. tostring(#state.events))
        imgui.text("Observed native ChatManager routes: " .. tostring(#state.route_calls))
        imgui.text("Output: reframework/data/" .. OUTPUT_FILE)
        if state.last_error ~= nil then imgui.text("Last error: " .. tostring(state.last_error)) end

        if imgui.button("SAFE - native item - Mega Potion x5") then
            test_item_notice()
        end
        if imgui.button("SAFE - simple native system message") then
            test_system_log()
        end
        if imgui.button("SAFE - titled progression / achievement HUD") then
            test_titled("ARCHIPELAGO", "Progressive Weapon\nR3 -> R4", "titled")
        end

        imgui.separator()
        imgui.text("Exact vanilla-observed candidate (not guessed LOG_0132 reuse):")
        if imgui.button("CANDIDATE - refusal via observed PanelTextFix / LOG 228") then
            test_observed_textfix()
        end

        imgui.separator()
        imgui.text("Recommend / Important discovery remains passive.")
        imgui.text("Trigger normal Wilds notices/events, then export the snapshot.")
        if imgui.button("Write current notice probe snapshot") then
            write_report("manual_snapshot")
        end
        imgui.tree_pop()
    end
end)

info("Loaded SAFE native notice probe. Unvalidated ChatManager routes are passive-only.")