-- Monster Hunter Wilds Archipelago - DeathLink
-- Runtime-validated local cart detection + remote forced cart.
--
-- Local carts are detected from the local hunter HealthManager transition
-- HP > 0 -> HP <= 0. Remote DeathLinks are applied by writing the same local
-- hunter HP to zero once the quest/hunter state has been stable long enough.
-- Remote-induced carts are suppressed from outgoing DeathLink to prevent loops.

local DeathLink = {}

local AP = nil
local Quests = nil
local Notifications = nil

local enabled = false
local pending_remote = nil
local remote_death_active = false
local stable_quest_frames = 0
local last_health = nil
local health_zero_latched = false
local last_local_cart_clock = nil
local last_multiplayer_guest_fail_clock = nil
local last_received_key = nil
local stats = {
    sent_cart = 0,
    sent_quest_fail = 0,
    received = 0,
    applied = 0,
    suppressed_remote_echo = 0,
    suppressed_final_fail = 0,
    suppressed_shared_guest_fail = 0,
    suppressed_shared_fail_bounce = 0,
}
local last_event = "none"

local REMOTE_READY_FRAMES = 60
local FINAL_CART_DEDUPE_SECONDS = 15.0
local SHARED_FAIL_DEDUPE_SECONDS = 15.0

local function info(message)
    log.info("[MHWildsAP DeathLink] " .. tostring(message))
end

local function err(message)
    log.error("[MHWildsAP DeathLink] " .. tostring(message))
end

local function quiet(fn)
    local ok, value = pcall(fn)
    if not ok then return nil end
    return value
end

local function ap_ready()
    return AP ~= nil
        and AP.APClient ~= nil
        and AP.slot_connected == true
        and AP.compatible == true
end

local function quest_active()
    return Quests ~= nil
        and type(Quests.is_active) == "function"
        and Quests.is_active()
end

local function get_local_health_manager()
    local pm = sdk.get_managed_singleton("app.PlayerManager")
    if pm == nil then return nil end
    local player = quiet(function() return pm:getMasterPlayer() end)
    if player == nil then return nil end
    local holder = quiet(function() return player:get_ContextHolder() end)
    if holder == nil then return nil end
    local chara = quiet(function() return holder:get_Chara() end)
    if chara == nil then return nil end
    return quiet(function() return chara:get_HealthManager() end)
end

local function get_local_health()
    local manager = get_local_health_manager()
    if manager == nil then return nil end
    return tonumber(quiet(function() return manager:get_Health() end))
end

local function force_local_health_zero()
    local manager = get_local_health_manager()
    if manager == nil then return false, "HealthManager unavailable" end

    local ok, write_error = pcall(function()
        local hp = manager:get_field("_Health")
        if hp ~= nil then
            hp:call("write", 0.0)
        else
            manager:call("set_Health", 0.0)
        end
    end)
    if not ok then
        return false, tostring(write_error)
    end
    return true, nil
end

local function send_deathlink(kind)
    if not enabled or not ap_ready() then return false end

    local cause
    if kind == "quest_fail" then
        cause = tostring(AP.slot) .. " failed a quest in Monster Hunter Wilds"
    else
        cause = tostring(AP.slot) .. " fainted in Monster Hunter Wilds"
    end

    local time = quiet(function() return AP.APClient:get_server_time() end)
    if type(time) ~= "number" then time = os.time() end

    local ok, queued = pcall(function()
        return AP.APClient:Bounce({
            time = time,
            source = tostring(AP.slot),
            cause = cause,
        }, nil, nil, {"DeathLink"})
    end)

    if not ok or queued ~= true then
        err("DEATHLINK_SEND_FAILED kind=" .. tostring(kind) .. " error=" .. tostring(queued))
        return false
    end

    if kind == "quest_fail" then
        stats.sent_quest_fail = stats.sent_quest_fail + 1
    else
        stats.sent_cart = stats.sent_cart + 1
    end
    last_event = "sent:" .. tostring(kind)
    info(string.format(
        "DEATHLINK_SENT kind=%s time=%s cause=%s sent_cart=%d sent_fail=%d",
        tostring(kind), tostring(time), tostring(cause),
        stats.sent_cart, stats.sent_quest_fail
    ))
    return true
end

local function on_quest_outcome(result, context)
    if not enabled then return end

    if result == "FAIL" then
        if remote_death_active then
            stats.suppressed_remote_echo = stats.suppressed_remote_echo + 1
            last_event = "suppressed:remote_fail"
            info("DEATHLINK_FAIL_SUPPRESSED reason=remote_death")
            remote_death_active = false
            pending_remote = nil
            stable_quest_frames = 0
            return
        end

        local now = os.clock()

        -- In a shared Wilds quest the host and every guest observe the same FAIL.
        -- Sending one DeathLink per MHWilds slot duplicates the same game event.
        -- Make the host authoritative; guests still process the local failure
        -- normally but do not emit an additional DeathLink.
        if type(context) == "table" and context.multiplayer_guest == true then
            last_multiplayer_guest_fail_clock = now
            stats.suppressed_shared_guest_fail = stats.suppressed_shared_guest_fail + 1
            last_event = "suppressed:shared_guest_fail"
            pending_remote = nil
            stable_quest_frames = 0
            info(string.format(
                "DEATHLINK_FAIL_SUPPRESSED reason=multiplayer_guest_shared_fail logical_id=%s runtime_id=%s host_source=%s",
                tostring(context.logical_id), tostring(context.runtime_id),
                tostring(context.quest_sync_source)
            ))
            return
        end

        if last_local_cart_clock ~= nil
            and now - last_local_cart_clock <= FINAL_CART_DEDUPE_SECONDS then
            stats.suppressed_final_fail = stats.suppressed_final_fail + 1
            last_event = "suppressed:final_cart_fail"
            info("DEATHLINK_FAIL_SUPPRESSED reason=final_cart_already_sent")
            return
        end

        send_deathlink("quest_fail")
    end

    if result == "SUCCESS" or result == "FAIL" or result == "ABORT" then
        pending_remote = nil
        stable_quest_frames = 0
    end
end

local function bounced_has_deathlink_tag(command)
    if type(command) ~= "table" then return false end
    if type(command.tags) ~= "table" then
        -- We only subscribe to DeathLink when the option is enabled. Some
        -- wrappers may omit the targeting tags from the Bounced callback.
        return true
    end
    for _, tag in pairs(command.tags) do
        if tag == "DeathLink" then return true end
    end
    return false
end

local function on_bounced(command)
    if not enabled or not ap_ready() or not bounced_has_deathlink_tag(command) then
        return
    end

    local data = type(command.data) == "table" and command.data or command
    if type(data) ~= "table" then return end

    local source = tostring(data.source or "")
    local timestamp = tostring(data.time or "")
    local key = source .. "|" .. timestamp

    if source ~= "" and source == tostring(AP.slot) then
        info("DEATHLINK_RECEIVE_IGNORED reason=self")
        return
    end
    if key == last_received_key then
        info("DEATHLINK_RECEIVE_IGNORED reason=duplicate")
        return
    end
    last_received_key = key

    local cause = tostring(data.cause or "")
    local now = os.clock()
    if last_multiplayer_guest_fail_clock ~= nil
        and now - last_multiplayer_guest_fail_clock <= SHARED_FAIL_DEDUPE_SECONDS
        and not quest_active()
        and cause:find("failed a quest in Monster Hunter Wilds", 1, true) ~= nil then
        stats.suppressed_shared_fail_bounce = stats.suppressed_shared_fail_bounce + 1
        last_event = "suppressed:shared_fail_bounce"
        info(string.format(
            "DEATHLINK_RECEIVE_IGNORED reason=shared_fail_after_guest_outcome source=%s cause=%s",
            source ~= "" and source or "unknown", cause
        ))
        return
    end

    if pending_remote ~= nil or remote_death_active then
        info("DEATHLINK_RECEIVE_COALESCED source=" .. source)
        return
    end

    pending_remote = {
        source = source,
        cause = cause,
        time = data.time,
    }
    stats.received = stats.received + 1
    last_event = "received:" .. (source ~= "" and source or "unknown")
    stable_quest_frames = 0
    info(string.format(
        "DEATHLINK_RECEIVED source=%s cause=%s state=pending",
        source ~= "" and source or "unknown",
        tostring(pending_remote.cause)
    ))
end

local function update_health_detection()
    local hp = get_local_health()
    if hp == nil then
        last_health = nil
        return
    end

    if hp <= 0.0 and not health_zero_latched
        and last_health ~= nil and last_health > 0.0 then
        health_zero_latched = true

        if enabled and quest_active() then
            if remote_death_active then
                stats.suppressed_remote_echo = stats.suppressed_remote_echo + 1
                last_event = "suppressed:remote_cart"
                info("LOCAL_CART_SUPPRESSED reason=remote_death")
            else
                if send_deathlink("cart") then
                    last_local_cart_clock = os.clock()
                end
            end
        end
    elseif hp > 0.0 and health_zero_latched then
        health_zero_latched = false
        if remote_death_active then
            remote_death_active = false
            info("REMOTE_DEATH_COMPLETE hp=" .. tostring(hp))
        end
    end

    last_health = hp
end

local function update_remote_pending()
    if not enabled or not ap_ready() then
        pending_remote = nil
        remote_death_active = false
        stable_quest_frames = 0
        return
    end

    if not quest_active() then
        stable_quest_frames = 0
        return
    end

    local hp = get_local_health()
    if hp == nil or hp <= 0.0 then
        stable_quest_frames = 0
        return
    end

    stable_quest_frames = stable_quest_frames + 1

    if pending_remote == nil or remote_death_active
        or stable_quest_frames < REMOTE_READY_FRAMES then
        return
    end

    local remote = pending_remote
    local ok, reason = force_local_health_zero()
    if not ok then
        err("REMOTE_DEATH_APPLY_FAILED reason=" .. tostring(reason))
        return
    end

    pending_remote = nil
    remote_death_active = true
    stable_quest_frames = 0
    stats.applied = stats.applied + 1
    last_event = "applied:" .. tostring(remote.source)
    info(string.format(
        "REMOTE_DEATH_APPLIED source=%s cause=%s",
        tostring(remote.source), tostring(remote.cause)
    ))
end

function DeathLink.initialize(ap_core, quests_module, notifications_module)
    AP = ap_core
    Quests = quests_module
    Notifications = notifications_module

    AP.add_slot_connected_handler(function(slot_data)
        enabled = type(slot_data) == "table" and slot_data.death_link == true
        pending_remote = nil
        remote_death_active = false
        stable_quest_frames = 0
        last_health = nil
        health_zero_latched = false
        last_local_cart_clock = nil
        last_multiplayer_guest_fail_clock = nil
        last_received_key = nil
        stats = {
            sent_cart = 0,
            sent_quest_fail = 0,
            received = 0,
            applied = 0,
            suppressed_remote_echo = 0,
            suppressed_final_fail = 0,
            suppressed_shared_guest_fail = 0,
            suppressed_shared_fail_bounce = 0,
        }
        last_event = "configured"
        info("DEATHLINK_CONFIG enabled=" .. tostring(enabled)
            .. " test_contract=cart+quest_fail+remote+echo_suppression")
    end)

    AP.add_bounced_handler(on_bounced)

    if Quests ~= nil and type(Quests.add_outcome_handler) == "function" then
        Quests.add_outcome_handler(on_quest_outcome)
    end
end

function DeathLink.update()
    update_health_detection()
    update_remote_pending()
end

function DeathLink.draw_ui()
    imgui.text("DeathLink: " .. (enabled and "enabled" or "disabled"))
    if enabled then
        imgui.text("Remote pending: " .. tostring(pending_remote ~= nil))
        imgui.text("Remote cart active: " .. tostring(remote_death_active))
        imgui.text(string.format(
            "DL stats: cart sent=%d / fail sent=%d / received=%d / applied=%d",
            stats.sent_cart, stats.sent_quest_fail, stats.received, stats.applied
        ))
        imgui.text(string.format(
            "DL suppressions: remote echo=%d / final-cart fail=%d / shared guest fail=%d / shared fail bounce=%d",
            stats.suppressed_remote_echo, stats.suppressed_final_fail,
            stats.suppressed_shared_guest_fail, stats.suppressed_shared_fail_bounce
        ))
        imgui.text("DL last event: " .. tostring(last_event))
    end
end

return DeathLink
