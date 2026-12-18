-- Monster Hunter Wilds Archipelago - AP transport
-- Guarded REFramework-compatible lua-apclientpp loader + connection/event bridge.

local Core = {
    AP = nil,
    APClient = nil,

    game = "Monster Hunter Wilds",
    expected_world_version = nil,
    expected_protocol_version = nil,

    host = "localhost:38281",
    slot = "WildsTest",
    password = "",
    items_handling = 7,

    library_loaded = false,
    connected = false,
    slot_connected = false,
    status = "INITIALIZING",
    last_error = nil,
    slot_data = nil,
    seed_world_version = nil,
    seed_protocol_version = nil,
    compatible = false,

    config_file = "MHWildsAP.json",
    dll_candidates = {
        "lua-apclientpp.dll",
    },
}

local PREFIX = "[MHWildsAP] "
local slot_connected_handlers = {}
local items_received_handlers = {}
local bounced_handlers = {}

local function info(message)
    log.info(PREFIX .. tostring(message))
end

local function err(message)
    log.error(PREFIX .. tostring(message))
end

local function set_status(status, message)
    Core.status = status
    if message ~= nil then
        info(status .. ": " .. tostring(message))
    else
        info(status)
    end
end

local function set_error(status, message)
    Core.status = status
    Core.last_error = tostring(message)
    err(status .. ": " .. Core.last_error)
end

local function run_slot_connected_handlers(slot_data)
    for i, handler in ipairs(slot_connected_handlers) do
        local ok, handler_error = pcall(handler, slot_data)
        if not ok then
            err("slot_connected handler #" .. tostring(i) .. ": " .. tostring(handler_error))
        end
    end
end

local function run_items_received_handlers(items)
    for i, handler in ipairs(items_received_handlers) do
        local ok, handler_error = pcall(handler, items)
        if not ok then
            err("items_received handler #" .. tostring(i) .. ": " .. tostring(handler_error))
        end
    end
end

function Core.add_slot_connected_handler(handler)
    if type(handler) ~= "function" then
        return false
    end
    slot_connected_handlers[#slot_connected_handlers + 1] = handler
    return true
end

function Core.add_bounced_handler(handler)
    if type(handler) ~= "function" then return false end
    bounced_handlers[#bounced_handlers + 1] = handler
    return true
end

function Core.add_items_received_handler(handler)
    if type(handler) ~= "function" then
        return false
    end
    items_received_handlers[#items_received_handlers + 1] = handler
    return true
end

function Core.configure(options)
    options = options or {}
    if options.game ~= nil then Core.game = options.game end
    if options.expected_world_version ~= nil then
        Core.expected_world_version = tostring(options.expected_world_version)
    end
    if options.expected_protocol_version ~= nil then
        Core.expected_protocol_version = tonumber(options.expected_protocol_version)
    end
end

function Core.load_config()
    -- Avoid json.load_file on an empty file: REFramework logs the parser error
    -- before Lua's pcall can suppress it.
    local file = io.open(Core.config_file, "rb")
    if file == nil then
        return
    end

    local size = file:seek("end") or 0
    file:close()

    if size == 0 then
        info("CONFIG_EMPTY: ignoring zero-byte " .. Core.config_file)
        return
    end

    local ok, config = pcall(function()
        return json.load_file(Core.config_file)
    end)

    if not ok or type(config) ~= "table" then
        info("CONFIG_INVALID: using defaults")
        return
    end

    if type(config.host) == "string" then Core.host = config.host end
    if type(config.slot) == "string" then Core.slot = config.slot end
    if type(config.password) == "string" then Core.password = config.password end
end

function Core.save_config()
    local config = {
        host = Core.host,
        slot = Core.slot,
        password = Core.password,
    }

    local ok, result = pcall(function()
        return json.dump_file(Core.config_file, config, 4)
    end)
    if not ok or result == false then
        err("Could not save " .. Core.config_file)
    end
end

function Core.try_load_library()
    if Core.library_loaded and Core.AP ~= nil then
        return true
    end

    Core.last_error = nil
    set_status(
        "LOADING_DLL",
        "Lua runtime=" .. tostring(_VERSION) .. " dll=v0.6.5-ref-lua543-msvc-x64"
    )

    local errors = {}

    for _, dll_path in ipairs(Core.dll_candidates) do
        info("DLL_TRY: " .. tostring(dll_path))

        -- This DLL is the custom x64/MSVC build compiled against the exact
        -- Lua 5.4.3 sources embedded by the pinned REFramework build.
        local ok, loader, load_error, load_where = pcall(
            package.loadlib,
            dll_path,
            "luaopen_apclientpp"
        )

        if not ok then
            table.insert(
                errors,
                string.format("%s pcall=%s", tostring(dll_path), tostring(loader))
            )
        elseif loader == nil then
            table.insert(
                errors,
                string.format(
                    "%s error=%s where=%s",
                    tostring(dll_path),
                    tostring(load_error),
                    tostring(load_where)
                )
            )
        else
            local init_ok, ap_module = pcall(loader)
            if init_ok and ap_module ~= nil then
                Core.AP = ap_module
                Core.library_loaded = true
                set_status("DLL_READY", dll_path)
                return true
            end

            table.insert(
                errors,
                string.format(
                    "%s initializer=%s",
                    tostring(dll_path),
                    tostring(ap_module)
                )
            )
        end
    end

    Core.library_loaded = false
    Core.AP = nil
    set_error("DLL_ERROR", table.concat(errors, " | "))
    return false
end

local function register_handlers()
    local client = Core.APClient
    if client == nil then return false end

    client:set_socket_connected_handler(function()
        Core.connected = true
        set_status("SOCKET_CONNECTED", Core.host)
    end)

    client:set_socket_error_handler(function(message)
        -- Automatic SSL/plain detection can emit a TLS error before the
        -- subsequent plain-websocket attempt succeeds. Treat it as diagnostic.
        if Core.status ~= "INCOMPATIBLE_SEED" then
            Core.last_error = tostring(message)
            if not Core.slot_connected then
                Core.status = "SOCKET_ERROR_RETRYING"
            end
        end
        info("Socket error/retry: " .. tostring(message))
    end)

    client:set_socket_disconnected_handler(function()
        Core.connected = false
        Core.slot_connected = false
        Core.compatible = false
        set_status("DISCONNECTED")
    end)

    client:set_room_info_handler(function()
        set_status("ROOM_INFO", "Requesting slot " .. tostring(Core.slot))
        local ok, result = pcall(function()
            return client:ConnectSlot(
                Core.slot,
                Core.password,
                Core.items_handling,
                {"Lua-APClientPP"}
            )
        end)

        if not ok then
            set_error("CONNECT_SLOT_ERROR", result)
        elseif result == false then
            set_error("CONNECT_SLOT_ERROR", "ConnectSlot was not queued")
        end
    end)

    client:set_slot_connected_handler(function(slot_data)
        Core.connected = true
        Core.slot_connected = false
        Core.compatible = false
        Core.slot_data = nil
        Core.last_error = nil

        if type(slot_data) == "table" and slot_data.world_version ~= nil then
            Core.seed_world_version = tostring(slot_data.world_version)
        else
            Core.seed_world_version = nil
        end

        if type(slot_data) == "table" and slot_data.protocol_version ~= nil then
            Core.seed_protocol_version = tonumber(slot_data.protocol_version)
        else
            Core.seed_protocol_version = nil
        end

        local compatibility_errors = {}
        if Core.expected_world_version ~= nil
            and Core.seed_world_version ~= Core.expected_world_version then
            compatibility_errors[#compatibility_errors + 1] = string.format(
                "APWorld mismatch: client expects %s, seed is %s",
                tostring(Core.expected_world_version),
                tostring(Core.seed_world_version)
            )
        end
        if Core.expected_protocol_version ~= nil
            and Core.seed_protocol_version ~= Core.expected_protocol_version then
            compatibility_errors[#compatibility_errors + 1] = string.format(
                "protocol mismatch: client expects %s, seed is %s",
                tostring(Core.expected_protocol_version),
                tostring(Core.seed_protocol_version)
            )
        end

        if #compatibility_errors > 0 then
            set_error(
                "INCOMPATIBLE_SEED",
                table.concat(compatibility_errors, " | ")
                    .. ". Install the matching mhwilds.apworld/client and generate a NEW seed if the APWorld changed."
            )
            info("COMPATIBILITY_QUARANTINE: gameplay handlers disabled; received items will not be applied")
            return
        end

        Core.slot_data = slot_data
        Core.slot_connected = true
        Core.compatible = true

        local tags = {"Lua-APClientPP", "MHWildsQuestSync"}
        if slot_data.death_link == true then
            tags[#tags + 1] = "DeathLink"
        end
        local tag_ok, tag_result = pcall(function()
            return client:ConnectUpdate(nil, tags)
        end)
        if tag_ok and tag_result == true then
            info(string.format(
                "CLIENT_TAGS_UPDATE quest_sync=true death_link=%s",
                tostring(slot_data.death_link == true)
            ))
        else
            err("CLIENT_TAG_UPDATE_FAILED: " .. tostring(tag_result))
        end

        set_status(
            "SLOT_CONNECTED",
            string.format(
                "slot=%s game=%s seed_world=%s protocol=%s",
                tostring(Core.slot),
                tostring(Core.game),
                tostring(Core.seed_world_version),
                tostring(Core.seed_protocol_version)
            )
        )

        run_slot_connected_handlers(slot_data)
    end)

    client:set_slot_refused_handler(function(reasons)
        Core.slot_connected = false
        Core.compatible = false
        Core.slot_data = nil
        local message = "unknown reason"
        if type(reasons) == "table" then
            message = table.concat(reasons, ", ")
        elseif reasons ~= nil then
            message = tostring(reasons)
        end
        set_error("SLOT_REFUSED", message)
    end)

    client:set_items_received_handler(function(items)
        local count = type(items) == "table" and #items or 0
        if not Core.compatible then
            if count > 0 then
                info("ITEMS_IGNORED_INCOMPATIBLE_SEED count=" .. tostring(count))
            end
            return
        end
        info("Items received: " .. tostring(count))
        if count > 0 then
            run_items_received_handlers(items)
        end
    end)

    client:set_bounced_handler(function(command)
        for i, handler in ipairs(bounced_handlers) do
            local ok, handler_error = pcall(handler, command)
            if not ok then
                err("bounced handler #" .. tostring(i) .. ": " .. tostring(handler_error))
            end
        end
    end)

    client:set_location_checked_handler(function(locations)
        local count = type(locations) == "table" and #locations or 0
        info("Locations checked update: " .. tostring(count))
    end)

    client:set_data_package_changed_handler(function(_data_package)
        info("Data package synchronized")
    end)

    client:set_print_handler(function(message)
        info("[server] " .. tostring(message))
    end)

    client:set_print_json_handler(function(_message, _extra)
        -- Rendering will be added with the tracker/chat UI.
    end)

    return true
end

function Core.connect()
    if Core.APClient ~= nil then
        Core.disconnect()
    end

    if not Core.try_load_library() then
        return false
    end

    Core.save_config()
    Core.connected = false
    Core.slot_connected = false
    Core.slot_data = nil
    Core.seed_world_version = nil
    Core.seed_protocol_version = nil
    Core.compatible = false
    Core.last_error = nil

    set_status("CONNECTING", Core.host)

    local ok, client_or_error = pcall(function()
        local uuid = ""
        return Core.AP(uuid, Core.game, Core.host)
    end)

    if not ok or client_or_error == nil then
        set_error("CLIENT_CREATE_ERROR", client_or_error or "AP constructor returned nil")
        Core.APClient = nil
        return false
    end

    Core.APClient = client_or_error

    local handlers_ok, handler_error = pcall(register_handlers)
    if not handlers_ok or handler_error == false then
        set_error("HANDLER_ERROR", handler_error or "handler registration failed")
        Core.disconnect()
        return false
    end

    return true
end

local function close_client(preserve_status)
    if Core.APClient ~= nil then
        Core.APClient = nil
        collectgarbage("collect")
    end

    Core.connected = false
    Core.slot_connected = false
    Core.slot_data = nil
    Core.seed_world_version = nil
    Core.seed_protocol_version = nil
    Core.compatible = false

    if not preserve_status then
        set_status("DISCONNECTED")
    end
end

function Core.disconnect()
    close_client(false)
end

function Core.update()
    if Core.APClient == nil then
        return
    end

    local ok, poll_error = pcall(function()
        Core.APClient:poll()
    end)

    if not ok then
        set_error("POLL_ERROR", poll_error)
        close_client(true)
    end
end

function Core.draw_diagnostics_ui()
    imgui.text("Lua: " .. tostring(_VERSION))
    imgui.text("DLL: " .. (Core.library_loaded and "loaded" or "not loaded"))
    imgui.text("Status: " .. tostring(Core.status))
    if Core.connected then
        imgui.text("Compatibility: " .. (Core.compatible and "OK" or "not active"))
    end

    if Core.seed_world_version ~= nil then
        imgui.text("Seed APWorld: " .. tostring(Core.seed_world_version))
    end
    if Core.seed_protocol_version ~= nil then
        imgui.text("Seed protocol: " .. tostring(Core.seed_protocol_version))
    end
    if Core.expected_world_version ~= nil then
        imgui.text("Expected APWorld: " .. tostring(Core.expected_world_version))
    end
    if Core.expected_protocol_version ~= nil then
        imgui.text("Expected protocol: " .. tostring(Core.expected_protocol_version))
    end

    if Core.last_error ~= nil then
        imgui.text("Last error: " .. tostring(Core.last_error))
    end

end

function Core.draw_ui()
    if Core.slot_connected and Core.compatible then
        imgui.text("Connected | Slot: " .. tostring(Core.slot) .. " | Compatible")
    else
        imgui.text("Connection: " .. tostring(Core.status))
    end
    if not Core.library_loaded then
        imgui.text("Missing or incompatible lua-apclientpp.dll; see INSTALL_GUIDE.md.")
    end
    if Core.last_error ~= nil then
        imgui.text("Connection error: " .. tostring(Core.last_error))
    end

    local changed, value = imgui.input_text("Host", Core.host)
    if changed then Core.host = value end

    changed, value = imgui.input_text("Slot", Core.slot)
    if changed then Core.slot = value end

    changed, value = imgui.input_text("Password", Core.password)
    if changed then Core.password = value end

    if Core.APClient == nil then
        if imgui.button("Connect") then
            Core.connect()
        end

        if not Core.library_loaded then
            imgui.same_line()
            if imgui.button("Retry DLL load") then
                Core.try_load_library()
            end
        end
    else
        if imgui.button("Disconnect") then
            Core.disconnect()
        end
    end
end

function Core.initialize()
    Core.load_config()
    Core.try_load_library()
end

function Core.shutdown()
    Core.disconnect()
end

_G.AP_REF = Core
return Core
