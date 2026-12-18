-- Monster Hunter Wilds Archipelago - hybrid in-game notifications
-- Step 11: use native Wilds HUD for normal AP feedback while keeping the
-- proven REFramework overlay for refusals/errors so they remain visible even
-- when Wilds hides GUI020100 behind full-screen menus.
--
-- Routes:
--   * physical item pickup: ChatManager.createItemLog(...)
--   * progression/unlocks: addSystemTextWithTitleLog(..., LOG_0132, ...)
--   * lightweight/network info: addSystemLog(System.String)
--   * errors/refusals: custom REFramework overlay (menu-safe)

local Notifications = {
    AP = nil,
    Items = nil,
    initialized = false,
    equipment_bound = false,
    enabled = true,

    -- Native Wilds HUD queue.
    pending = {},
    frame = 0,
    emitted = 0,
    failed = 0,
    last_error = nil,
    last_by_key = {},

    -- Refusal/error overlay. This is intentionally separate from the native
    -- queue because GUI020100 notifications are hidden by some Wilds menus.
    error_pending = {},
    error_active = {},
    error_max_active = 3,
    error_duration = 4.6,
    error_fade_in = 0.18,
    error_fade_out = 0.45,
    next_error_id = 1,
    uptime_method = nil,
}

local PROGRESSIVE_WEAPON_RARITY = "Progressive Weapon Rarity"
local PROGRESSIVE_ARMOR_RARITY = "Progressive Armor Rarity"
local PREFIX = "[MHWildsAP Notifications] "
local AP_TEXT_PREFIX = "[AP] "
local AP_ACCENT_OPEN = '<COLOR preset="TXT_Accent">'
local AP_ACCENT_CLOSE = "</COLOR>"

local function ap_native_title(title)
    -- Wilds message assets use TXT_Accent through ace.cGUIMessageInfo rich text.
    -- Keep user/player-provided text out of the markup and style only our
    -- controlled AP label/title.
    return AP_ACCENT_OPEN .. AP_TEXT_PREFIX .. tostring(title or "ARCHIPELAGO")
        .. AP_ACCENT_CLOSE
end

local function info(message)
    log.info(PREFIX .. tostring(message))
end

local function err(message)
    Notifications.last_error = tostring(message)
    Notifications.failed = Notifications.failed + 1
    log.error(PREFIX .. tostring(message))
end

local function quiet(fn)
    local ok, value = pcall(fn)
    if not ok then return nil end
    return value
end

local function clamp(value, minimum, maximum)
    value = tonumber(value) or minimum
    if value < minimum then return minimum end
    if value > maximum then return maximum end
    return value
end

local function get_chat_manager()
    return quiet(function() return sdk.get_managed_singleton("app.ChatManager") end)
end

local function enum_static_value(type_name, field_name)
    local td = sdk.find_type_definition(type_name)
    if td == nil then return nil end
    local field = quiet(function() return td:get_field(field_name) end)
    if field == nil then return nil end
    local value = quiet(function() return field:get_data(nil) end)
    if type(value) == "number" then return value end
    if value ~= nil then
        for _, name in ipairs({ "_Value", "Value", "value__" }) do
            local nested = quiet(function() return value:get_field(name) end)
            if type(nested) == "number" then return nested end
        end
    end
    return nil
end

local function create_gui_message(text)
    local ok, result = pcall(function()
        local obj = sdk.create_instance("ace.cGUIMessageInfo")
        if obj == nil then error("sdk.create_instance(ace.cGUIMessageInfo) returned nil") end
        obj = obj:add_ref()
        if obj == nil then error("ace.cGUIMessageInfo:add_ref() returned nil") end
        obj:call("setMessageInfo(System.String)", tostring(text or ""))
        return obj
    end)
    if not ok then return nil, tostring(result) end
    return result, nil
end

local function fallback_system(text)
    local chat = get_chat_manager()
    if chat == nil then return false, "ChatManager unavailable" end
    local ok, result = pcall(function()
        return chat:call("addSystemLog(System.String)", tostring(text or "Archipelago"))
    end)
    return ok, result
end

local function emit_item(event)
    local chat = get_chat_manager()
    if chat == nil then return false, "ChatManager unavailable" end
    local ok, result = pcall(function()
        return chat:call(
            "createItemLog(app.ItemDef.ID, System.Int16, app.ItemDef.ID)",
            tonumber(event.item_id), tonumber(event.amount) or 1, -1
        )
    end)
    return ok, result
end

local function emit_system(event)
    return fallback_system(event.text)
end

local function emit_titled(event)
    local chat = get_chat_manager()
    if chat == nil then return false, "ChatManager unavailable" end

    local log_id = enum_static_value("app.ChatDef.LOG_ID", "LOG_0132")
    if log_id == nil then return false, "LOG_0132 unavailable" end

    local title_msg, title_error = create_gui_message(event.title)
    if title_msg == nil then return false, "title message: " .. tostring(title_error) end
    local body_msg, body_error = create_gui_message(event.body)
    if body_msg == nil then return false, "body message: " .. tostring(body_error) end

    local ok, result = pcall(function()
        return chat:call(
            "addSystemTextWithTitleLog(app.ChatDef.LOG_ID, ace.cGUIMessageInfo, ace.cGUIMessageInfo, System.Int32, System.Int32, System.Boolean)",
            log_id, title_msg, body_msg, 0, 0, false
        )
    end)
    return ok, result
end

local function enqueue(event)
    if not Notifications.enabled then return false end
    Notifications.pending[#Notifications.pending + 1] = event
    return true
end

local function dedupe(key, window_frames)
    if type(key) ~= "string" or key == "" then return false end
    local last = Notifications.last_by_key[key]
    local window = math.max(1, tonumber(window_frames) or 45)
    if type(last) == "number" and (Notifications.frame - last) < window then
        return true
    end
    Notifications.last_by_key[key] = Notifications.frame
    return false
end

-- Error overlay -------------------------------------------------------------

local function resolve_uptime_method()
    if Notifications.uptime_method ~= nil then return end
    local td = sdk.find_type_definition("via.Application")
    if td == nil then return end
    Notifications.uptime_method = quiet(function()
        return td:get_method("get_UpTimeSecond")
    end)
end

local function now_seconds()
    resolve_uptime_method()
    if Notifications.uptime_method ~= nil then
        local value = quiet(function()
            return Notifications.uptime_method:call(nil)
        end)
        if type(value) == "number" then return value end
    end
    return os.clock()
end

local function color_with_alpha(rgb, alpha)
    local a = math.floor(clamp(alpha, 0.0, 1.0) * 255.0 + 0.5)
    return ((a & 0xFF) << 24) | (rgb & 0x00FFFFFF)
end

local function wrap_single_line(text, max_chars)
    local result = {}
    local remaining = tostring(text or "")
    if remaining == "" then
        result[1] = ""
        return result
    end

    while #remaining > max_chars do
        local cut = max_chars
        local prefix = remaining:sub(1, max_chars + 1)
        local last_space = prefix:match("^.*() ")
        if last_space ~= nil and last_space > math.floor(max_chars * 0.55) then
            cut = last_space - 1
        end
        result[#result + 1] = remaining:sub(1, cut):gsub("%s+$", "")
        remaining = remaining:sub(cut + 1):gsub("^%s+", "")
    end

    if remaining ~= "" then result[#result + 1] = remaining end
    return result
end

local function body_lines(body)
    local result = {}
    local text = tostring(body or "")
    if text == "" then return result end

    text = text:gsub("; ", "\n")
    for line in (text .. "\n"):gmatch("(.-)\n") do
        for _, value in ipairs(wrap_single_line(line, 66)) do
            result[#result + 1] = value
            if #result >= 7 then return result end
        end
    end
    return result
end

local function display_size()
    local size = quiet(function() return imgui.get_display_size() end)
    if size ~= nil and type(size.x) == "number" and type(size.y) == "number" then
        return size.x, size.y
    end
    return 1920, 1080
end

local function error_alpha(notification, t)
    local age = t - notification.started_at
    local remaining = notification.duration - age
    if age < 0 or remaining <= 0 then return 0.0 end

    local alpha = 1.0
    if age < Notifications.error_fade_in then
        alpha = age / Notifications.error_fade_in
    elseif remaining < Notifications.error_fade_out then
        alpha = remaining / Notifications.error_fade_out
    end
    return clamp(alpha, 0.0, 1.0)
end

local function render_error(notification, x, y, width, t)
    local alpha = error_alpha(notification, t)
    if alpha <= 0 then return 0 end

    local lines = body_lines(notification.body)
    local body_height = #lines * 20
    local height = math.max(52, 48 + body_height)
    local ap_accent = 0x00D9A441
    local danger = 0x00E85D5D

    draw.filled_rect(x, y, width, height, color_with_alpha(0x0012161C, alpha * 0.90))
    draw.filled_rect(x, y, 5, height, color_with_alpha(danger, alpha))
    draw.filled_rect(x, y, width, 3, color_with_alpha(ap_accent, alpha))
    draw.outline_rect(x, y, width, height, color_with_alpha(0x00565D66, alpha * 0.72))

    local text_x = x + 18
    draw.text(notification.title, text_x, y + 12, color_with_alpha(ap_accent, alpha))

    local line_y = y + 36
    for _, line in ipairs(lines) do
        draw.text(line, text_x, line_y, color_with_alpha(0x00F0F2F5, alpha))
        line_y = line_y + 20
    end

    return height
end

local function activate_error_pending(t)
    while #Notifications.error_active < Notifications.error_max_active
        and #Notifications.error_pending > 0 do
        local notification = table.remove(Notifications.error_pending, 1)
        notification.started_at = t
        Notifications.error_active[#Notifications.error_active + 1] = notification
    end
end

local function update_error_overlay()
    local t = now_seconds()
    for i = #Notifications.error_active, 1, -1 do
        local notification = Notifications.error_active[i]
        if notification.started_at ~= nil
            and (t - notification.started_at) >= notification.duration then
            table.remove(Notifications.error_active, i)
        end
    end

    activate_error_pending(t)
    if #Notifications.error_active == 0 then return end

    local screen_w, screen_h = display_size()
    local width = math.min(560, math.max(360, screen_w - 80))
    local x = math.floor((screen_w - width) * 0.5)
    local y = math.max(48, math.floor(screen_h * 0.075))

    for _, notification in ipairs(Notifications.error_active) do
        local height = render_error(notification, x, y, width, t)
        y = y + height + 10
    end
end

local function enqueue_error(title, body, options)
    if not Notifications.enabled then return false end
    options = type(options) == "table" and options or {}
    if dedupe(options.dedupe_key, options.dedupe_frames) then return false end

    local notification = {
        id = Notifications.next_error_id,
        title = AP_TEXT_PREFIX .. tostring(title or "ACTION REFUSED"),
        body = tostring(body or ""),
        duration = tonumber(options.duration) or Notifications.error_duration,
        started_at = nil,
    }
    Notifications.next_error_id = Notifications.next_error_id + 1
    Notifications.error_pending[#Notifications.error_pending + 1] = notification

    info(string.format(
        "ERROR_OVERLAY_QUEUED id=%d title=%s",
        notification.id, notification.title
    ))
    return true
end

-- AP item notifications -----------------------------------------------------

local function sender_alias(slot)
    if Notifications.AP == nil or Notifications.AP.APClient == nil then return nil end
    if type(slot) ~= "number" then return nil end
    local alias = quiet(function() return Notifications.AP.APClient:get_player_alias(slot) end)
    if type(alias) ~= "string" or alias == "" or alias == "Unknown" then return nil end
    return alias
end

local function resolve_item_name(item_id)
    if Notifications.AP == nil or Notifications.AP.APClient == nil then return nil end
    local name = quiet(function()
        return Notifications.AP.APClient:get_item_name(item_id, nil)
    end)
    if type(name) ~= "string" or name == "" then return nil end
    return name
end

local function sorted_network_items(items)
    local result = {}
    if type(items) ~= "table" then return result end
    for _, item in ipairs(items) do
        if type(item) == "table" then result[#result + 1] = item end
    end
    table.sort(result, function(a, b)
        return (tonumber(a.index) or math.huge) < (tonumber(b.index) or math.huge)
    end)
    return result
end

local function is_physical_reward(name)
    local Items = Notifications.Items
    local Rewards = Items and Items.Rewards or nil
    return type(Rewards) == "table"
        and type(Rewards.is_reward) == "function"
        and Rewards.is_reward(name) == true
end

local function notify_received_items(items)
    local Items = Notifications.Items
    if Items == nil then return end

    local last_index = tonumber(Items.last_received_index) or -1
    local weapon_rarity = type(Items.get_weapon_rarity) == "function"
        and Items.get_weapon_rarity() or 1
    local armor_rarity = type(Items.get_armor_rarity) == "function"
        and Items.get_armor_rarity() or 1

    for _, item in ipairs(sorted_network_items(items)) do
        local index = tonumber(item.index)
        if index ~= nil and index > last_index and type(item.item) == "number" then
            local name = resolve_item_name(item.item)
            if name ~= nil then
                if is_physical_reward(name) then
                    info("RECEIVED_PHYSICAL_NOTICE_DEFERRED index=" .. tostring(index) .. " name=" .. tostring(name))
                elseif name == PROGRESSIVE_WEAPON_RARITY then
                    local maximum = tonumber(Items.progression and Items.progression.max_weapon_rarity) or 8
                    local before = weapon_rarity
                    local after = clamp(before + 1, 1, maximum)
                    weapon_rarity = after
                    local body = string.format("R%d -> R%d", before, after)
                    local alias = sender_alias(item.player)
                    if alias ~= nil then body = body .. "\nFrom: " .. alias end
                    Notifications.show_progression("Progressive Weapon", body, {
                        dedupe_key = "received_item:" .. tostring(index),
                    })
                elseif name == PROGRESSIVE_ARMOR_RARITY then
                    local maximum = tonumber(Items.progression and Items.progression.max_armor_rarity) or 8
                    local before = armor_rarity
                    local after = clamp(before + 1, 1, maximum)
                    armor_rarity = after
                    local body = string.format("R%d -> R%d", before, after)
                    local alias = sender_alias(item.player)
                    if alias ~= nil then body = body .. "\nFrom: " .. alias end
                    Notifications.show_progression("Progressive Armor", body, {
                        dedupe_key = "received_item:" .. tostring(index),
                    })
                elseif name == "Victory" then
                    local body = "Victory"
                    local alias = sender_alias(item.player)
                    if alias ~= nil then body = body .. "\nFrom: " .. alias end
                    Notifications.show_progression("ARCHIPELAGO", body, {
                        dedupe_key = "received_item:" .. tostring(index),
                    })
                else
                    local alias = sender_alias(item.player)
                    local text = "Archipelago: " .. tostring(name)
                    if alias ~= nil then text = text .. " from " .. alias end
                    Notifications.show_info(text, {
                        dedupe_key = "received_item:" .. tostring(index),
                    })
                end
            end
        end
    end
end

function Notifications.show_item(item_id, amount, options)
    options = type(options) == "table" and options or {}
    if dedupe(options.dedupe_key, options.dedupe_frames) then return false end
    return enqueue({
        route = "item",
        item_id = tonumber(item_id),
        amount = tonumber(amount) or 1,
    })
end

function Notifications.show_info(text, options)
    options = type(options) == "table" and options or {}
    if dedupe(options.dedupe_key, options.dedupe_frames) then return false end

    local body = tostring(text or "Archipelago")
    -- Route AP-authored informational notices through the already-proven titled
    -- native log so every AP text notification has the same colored identity.
    -- If this route ever fails after a game update, process_native_one() falls
    -- back to a plain [AP] system log rather than exposing markup literally.
    return enqueue({
        route = "titled",
        title = ap_native_title("ARCHIPELAGO"),
        body = body,
        fallback_text = AP_TEXT_PREFIX .. body,
    })
end

function Notifications.show_progression(title, body, options)
    options = type(options) == "table" and options or {}
    if dedupe(options.dedupe_key, options.dedupe_frames) then return false end
    local plain_title = tostring(title or "ARCHIPELAGO")
    local plain_body = tostring(body or "")
    return enqueue({
        route = "titled",
        title = ap_native_title(plain_title),
        body = plain_body,
        fallback_text = AP_TEXT_PREFIX .. plain_title .. ": " .. plain_body:gsub("\n", " | "),
    })
end

function Notifications.show_error(text, options)
    options = type(options) == "table" and options or {}
    return enqueue_error(
        options.title or "ACTION REFUSED",
        text or "Action refused",
        options
    )
end

-- Compatibility entry point used by the validated equipment/quest guards.
function Notifications.push(kind, title, body, options)
    options = type(options) == "table" and options or {}
    local key = options.dedupe_key
    local frames = options.dedupe_frames
        or math.max(1, math.floor((tonumber(options.dedupe_window) or 0.75) * 60))

    if kind == "error" then
        return Notifications.show_error(body, {
            title = title,
            duration = options.duration,
            dedupe_key = key,
            dedupe_frames = frames,
        })
    end

    if kind == "check" then
        return Notifications.show_progression(title, body, {
            dedupe_key = key,
            dedupe_frames = frames,
        })
    end

    local text = tostring(title or "ARCHIPELAGO")
    local detail = tostring(body or "")
    if detail ~= "" then text = text .. ": " .. detail:gsub("\n", " | ") end
    return Notifications.show_info(text, {
        dedupe_key = key,
        dedupe_frames = frames,
    })
end

function Notifications.initialize(ap_core, items_module)
    if Notifications.initialized then return end
    Notifications.AP = ap_core
    Notifications.Items = items_module

    ap_core.add_items_received_handler(function(items)
        notify_received_items(items)
    end)

    Notifications.initialized = true
    info("Hybrid HUD initialized: native items + AP-prefixed info + TXT_Accent titled notices + menu-safe AP error overlay")
end

local function push_guard_error(title, key_prefix, reason)
    local detail = tostring(reason or "equipment rarity locked")
    Notifications.push("error", title, detail, {
        duration = 4.6,
        dedupe_key = key_prefix .. ":" .. detail,
        dedupe_window = 0.70,
    })
end

function Notifications.bind_equipment(equipment_module)
    if Notifications.equipment_bound then return true end
    if type(equipment_module) ~= "table"
        or type(equipment_module.can_accept_quest) ~= "function" then
        return false
    end

    local original_can_accept = equipment_module.can_accept_quest
    local last_quest_block_reason = nil
    equipment_module.can_accept_quest = function(...)
        local allowed, reason = original_can_accept(...)
        if allowed == false then
            local detail = tostring(reason or "equipment rarity locked")
            if detail ~= last_quest_block_reason then
                last_quest_block_reason = detail
                push_guard_error("QUEST BLOCKED", "quest_blocked", detail)
            end
        else
            last_quest_block_reason = nil
        end
        return allowed, reason
    end

    if type(equipment_module.can_close_equipment_menu) == "function" then
        local original_can_close = equipment_module.can_close_equipment_menu
        equipment_module.can_close_equipment_menu = function(...)
            local allowed, reason = original_can_close(...)
            if allowed == false then
                push_guard_error("EQUIPMENT LOCKED", "equipment_menu_invalid", reason)
            end
            return allowed, reason
        end
    end

    if type(equipment_module.can_swap_to_reserve) == "function" then
        local original_can_swap = equipment_module.can_swap_to_reserve
        equipment_module.can_swap_to_reserve = function(...)
            local allowed, reason = original_can_swap(...)
            if allowed == false then
                push_guard_error("WEAPON SWAP BLOCKED", "reserve_swap_blocked", reason)
            end
            return allowed, reason
        end
    end

    Notifications.equipment_bound = true
    info("Equipment guard hybrid-notification bridge installed")
    return true
end

local function emit_event(event)
    if event.route == "item" then return emit_item(event) end
    if event.route == "system" then return emit_system(event) end
    if event.route == "titled" then return emit_titled(event) end
    return false, "unknown native notification route " .. tostring(event.route)
end

local function process_native_one()
    if #Notifications.pending == 0 then return end

    local event = table.remove(Notifications.pending, 1)
    local ok, detail = emit_event(event)
    if ok then
        Notifications.emitted = Notifications.emitted + 1
        info("NATIVE_NOTICE route=" .. tostring(event.route)
            .. " emitted=" .. tostring(Notifications.emitted))
        return
    end

    err("NATIVE_NOTICE_FAILED route=" .. tostring(event.route) .. " detail=" .. tostring(detail))

    if event.route ~= "system" then
        local fallback_text
        if event.route == "item" then
            fallback_text = string.format("Archipelago item received (id=%s x%s)",
                tostring(event.item_id), tostring(event.amount))
        else
            fallback_text = event.fallback_text
                or (AP_TEXT_PREFIX .. tostring(event.body or event.title or "Archipelago"):gsub("\n", " | "))
        end
        local fallback_ok, fallback_detail = fallback_system(fallback_text)
        if not fallback_ok then
            err("NATIVE_NOTICE_FALLBACK_FAILED detail=" .. tostring(fallback_detail))
        end
    end
end

function Notifications.update()
    if not Notifications.enabled then return end
    Notifications.frame = Notifications.frame + 1
    process_native_one()
    update_error_overlay()
end

function Notifications.clear()
    Notifications.pending = {}
    Notifications.error_pending = {}
    Notifications.error_active = {}
end

function Notifications.draw_ui()
    imgui.text("Hybrid HUD notifications: " .. (Notifications.enabled and "enabled" or "disabled"))
    imgui.text("Queued native notices: " .. tostring(#Notifications.pending))
    imgui.text("Visible error overlays: " .. tostring(#Notifications.error_active))
    imgui.text("Queued error overlays: " .. tostring(#Notifications.error_pending))
    imgui.text("Native notices emitted: " .. tostring(Notifications.emitted))
    imgui.text("Native notice failures: " .. tostring(Notifications.failed))
    imgui.text("Errors/refusals: REFramework overlay (visible over menus)")
    imgui.text("AP text notices: native titled LOG_0132 + TXT_Accent [AP] title")
    imgui.text("Fallback: plain [AP] system log if the titled route is unavailable")

    if imgui.button("Test AP-accent native progression") then
        Notifications.show_progression("Progressive Weapon", "R3 -> R4", {
            dedupe_key = "ui_test_progression",
            dedupe_frames = 1,
        })
    end
    if imgui.button("Test menu-safe refusal overlay") then
        Notifications.push("error", "WEAPON LOCKED", "weapon R8 > unlocked R1", {
            dedupe_key = "ui_test_refusal_overlay",
            dedupe_frames = 1,
            duration = 4.6,
        })
    end
    if Notifications.last_error ~= nil then
        imgui.text("Last native notice error: " .. tostring(Notifications.last_error))
    end
end

return Notifications
