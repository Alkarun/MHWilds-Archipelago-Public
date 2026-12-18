-- MHWilds AP - Story Rails Lab v4 (EXPERIMENTAL, OPT-IN, never production)
-- Diagnosed from the user's 2026-12-16 logs: cPorterRideNPCGeneral.doUpdate
-- never fired; cPlayerCommonSubAction.cPorterRideNPCGeneral.doUpdate did.
-- Default observation. "ARM" waits for a real controller call before a 30s test.
-- No teleports, story flags, quest completion, or persistent native writes.
local PREFIX = "[MHWildsAP StoryRails] "
local OUT = "MHWildsAP_step16_story_rails.json"
local ARM_SECONDS, RUN_SECONDS = 240, 30
local state = {
    schema = 4, mode = "observe", armed_mode = nil, arm_deadline = 0,
    expire = 0, events = {}, runs = {}, run = 0, dirty = true,
    available = {ride_subaction=false, ride_start=false, porter=false, npc=false},
    enum_values = {}, counters = {
        subaction_frames=0, ride_start_frames=0, porter_calls_active=0,
        porter_changed=0, npc_calls=0, npc_changed=0,
    },
    last_subaction_at=-100000, last_ride_start_at=-100000,
    last_save=0, last_error=nil,
}
local function quiet(fn)
    local ok, x = pcall(fn)
    if ok then return x end
    return nil
end
local function now() return os.time() end
local function info(msg) log.info(PREFIX .. tostring(msg)) end
local function emit(kind, details)
    details = details or {}
    details.kind, details.time, details.run = kind, now(), state.run
    if #state.events >= 220 then table.remove(state.events, 1) end
    state.events[#state.events+1] = details
    state.dirty = true
    if kind ~= "HEARTBEAT" then
        local pieces = { kind }
        for _, name in ipairs({"mode", "sensor", "reason", "from", "to", "changed"}) do
            if details[name] ~= nil then
                pieces[#pieces+1] = name .. "=" .. tostring(details[name])
            end
        end
        info(table.concat(pieces, " "))
    end
end
local function save()
    local ok, err = pcall(function() json.dump_file(OUT, state) end)
    if ok then state.dirty=false
    else state.last_error=tostring(err); info("SAVE_FAILED " .. tostring(err)) end
end
local function stop(reason)
    if state.mode == "observe" and state.armed_mode == nil then return end
    local prev, armed = state.mode, state.armed_mode
    state.mode, state.armed_mode = "observe", nil
    state.arm_deadline, state.expire = 0, 0
    emit("STOP", {mode=prev, armed=armed, reason=reason,
        changed=state.counters.porter_changed + state.counters.npc_changed})
    save()
end
local function start_real(mode, sensor)
    state.run = state.run + 1
    state.mode, state.armed_mode = mode, nil
    state.arm_deadline, state.expire = 0, now() + RUN_SECONDS
    state.counters.porter_calls_active = 0
    state.counters.porter_changed = 0
    state.counters.npc_changed = 0
    state.runs[#state.runs+1] = {run=state.run, mode=mode,
        sensor=sensor, started_at=now(), seconds=RUN_SECONDS}
    emit("TRIGGER", {mode=mode, sensor=sensor})
    save()
end
local function arm(mode)
    stop("rearmed")
    state.armed_mode, state.arm_deadline = mode, now() + ARM_SECONDS
    emit("ARMED", {mode=mode, seconds=ARM_SECONDS})
    save()
end
local function tick()
    local t=now()
    if state.armed_mode ~= nil and t >= state.arm_deadline then
        stop("no_matching_controller_in_240s")
    elseif state.mode ~= "observe" and t >= state.expire then
        stop("automatic_30s_timeout")
    end
end
local function get_enum(type_name)
    local td = sdk.find_type_definition(type_name)
    local values={}
    if td == nil or quiet(function() return td:is_enum() end) ~= true then
        emit("ENUM_MISSING", {name=type_name})
        return values
    end
    local fs=quiet(function() return td:get_fields() end)
    if fs~=nil then pcall(function()
        for _,f in pairs(fs) do
            local name=quiet(function() return f:get_name() end)
            local raw=quiet(function() return f:get_data(nil) end)
            local v=type(raw)=="number" and math.tointeger(raw) or nil
            if name~=nil and v~=nil then values[name]=v end
        end
    end) end
    state.enum_values[type_name]=values
    return values
end
local porter_levels=get_enum("app.PorterDef.SPEED_LV")
local npc_levels=get_enum("app.NpcDef.SPEED_LV_Fixed")
local porter_target=porter_levels.DASH
local npc_target=npc_levels.TOP or npc_levels.DASH
local function get_method(type_name,name)
    local td=sdk.find_type_definition(type_name)
    return td and quiet(function() return td:get_method(name) end)
end
local function return_type(method)
    local t=method and quiet(function() return method:get_return_type() end)
    return t and quiet(function() return t:get_full_name() end)
end
local function install_sensor(type_name,field,key,arm_label)
    local method=get_method(type_name,"doUpdate")
    if method == nil then
        emit("SENSOR_MISSING", {name=type_name})
        return
    end
    local ok,err=pcall(function()
        sdk.hook(method,function()
            state.counters[field]=state.counters[field]+1
            if key=="subaction" then
                state.last_subaction_at=now()
                if state.armed_mode=="porter" then start_real("porter",key) end
            else
                state.last_ride_start_at=now()
            end
            return sdk.PreHookResult.CALL_ORIGINAL
        end,nil)
    end)
    state.available[key]=ok
    emit(ok and "SENSOR_READY" or "SENSOR_FAILED",
        {sensor=key, reason=ok and "ready" or tostring(err)})
end
-- Current observed controller is a SubAction, not the unused Action.doUpdate.
install_sensor("app.PlayerCommonSubAction.cPorterRideNPCGeneral",
    "subaction_frames","ride_subaction","porter")
install_sensor("app.PlayerCommonAction.cPorterRideStart",
    "ride_start_frames","ride_start",nil)

if porter_target~=nil and state.available.ride_subaction then
    for _,clazz in ipairs({
        "app.PlayerCommonAction.cPorterRideWalk",
        "app.PlayerCommonAction.cPorterRideRun",
        "app.PlayerCommonAction.cPorterRideDash",
    }) do
        local m=get_method(clazz,"get_DefinedActionSpeed")
        if return_type(m)=="app.PorterDef.SPEED_LV" then
            local ok,err=pcall(function()
                sdk.hook(m,nil,function(retval)
                    -- This getter can execute millions of times in a normal session.
                    -- Do NOTHING unless an A run was triggered by real SubAction frames.
                    if state.mode~="porter"
                        or now()-state.last_subaction_at>2 then return retval end
                    state.counters.porter_calls_active=state.counters.porter_calls_active+1
                    local v=quiet(function() return sdk.to_int64(retval) end)
                    if type(v)~="number" then return retval end
                    local before=v & 0xFFFFFFFF
                    -- Never downgrade a faster enum (TOP/MAX) to DASH.
                    if before >= porter_target or before<0
                        or before>(porter_levels.MAX or 6) then return retval end
                    state.counters.porter_changed=state.counters.porter_changed+1
                    if state.counters.porter_changed<=5 then
                        emit("PORTER_ENUM_OVERRIDE",
                            {sensor="ride_subaction",source=clazz,
                            from=before,to=porter_target})
                    end
                    state.dirty=true
                    return sdk.to_ptr(porter_target)
                end)
            end)
            if ok then state.available.porter=true
            else emit("PORTER_HOOK_FAILED",
                {source=clazz,reason=tostring(err)}) end
        else
            emit("PORTER_TYPE_UNSUPPORTED",
                {source=clazz,return_type=return_type(m) or "missing"})
        end
    end
end
if not state.available.porter then
    emit("PORTER_UNAVAILABLE",{reason="no compatible SPEED_LV hook"})
end

-- B only starts its 30s timer on an ACTUAL NPC evaluator call.
-- Restore _SpeedLv in post hook immediately after the evaluation.
local npc_method=get_method("app.NpcGoaTreeEvaluators.cCheckStoryMoveSpeed_Param",
    "applyParam(goatree.cEvaluator)")
if npc_method and npc_target~=nil then
    local pending=nil
    local ok,err=pcall(function()
        sdk.hook(npc_method,function(args)
            state.counters.npc_calls=state.counters.npc_calls+1
            pending=nil
            if state.armed_mode=="npc" then start_real("npc","npc_evaluator") end
            if state.mode~="npc" then return sdk.PreHookResult.CALL_ORIGINAL end
            local obj=quiet(function() return sdk.to_managed_object(args[2]) end)
            local val=obj and quiet(function() return obj:get_field("_SpeedLv") end)
            local before=tonumber(val)
            if before==nil or before>=npc_target then
                return sdk.PreHookResult.CALL_ORIGINAL
            end
            local changed=pcall(function() obj:set_field("_SpeedLv",npc_target) end)
            if changed then
                pending={obj=obj,original=before}
                state.counters.npc_changed=state.counters.npc_changed+1
                if state.counters.npc_changed<=6 then
                    emit("NPC_ENUM_OVERRIDE",{from=before,to=npc_target})
                end
            else emit("NPC_WRITE_FAILED", {from=before}) end
            return sdk.PreHookResult.CALL_ORIGINAL
        end,function(retval)
            local p=pending
            pending=nil
            if p~=nil then
                local restore_ok,restore_err=pcall(function()
                    p.obj:set_field("_SpeedLv",p.original)
                end)
                if not restore_ok then
                    emit("NPC_RESTORE_FAILED",{reason=tostring(restore_err)})
                end
            end
            return retval
        end)
    end)
    state.available.npc=ok
    if not ok then emit("NPC_HOOK_FAILED",{reason=tostring(err)}) end
end
emit("READY",{porter=state.available.porter,
    npc=state.available.npc,
    subaction=state.available.ride_subaction,
    ride_start=state.available.ride_start,
    porter_dash=porter_target,npc_top=npc_target})
save()
re.on_frame(function()
    tick()
    if state.dirty and now()-state.last_save>=4 then
        state.last_save=now()
        save()
    end
end)
re.on_draw_ui(function()
    if not imgui.tree_node("MHWildsAP - Story Rails v4 [EXPERIMENTAL]") then return end
    imgui.text("SOLO / BACKED-UP SAVE. Opt-in only. Vanilla by default.")
    imgui.text("ARM waits up to 240s, then tests 30s after a real controller call.")
    imgui.text("No story-flow skip, teleport, quest/save flag changes.")
    imgui.text("Mode: "..state.mode.." | armed: "..tostring(state.armed_mode))
    if state.armed_mode then
        imgui.text("Arm time left: "..math.max(0,state.arm_deadline-now()).."s")
    end
    if state.mode~="observe" then
        imgui.text("Test left: "..math.max(0,state.expire-now()).."s")
    end
    imgui.text(string.format("Observed: NPC ride SubAction=%d, RideStart=%d",
        state.counters.subaction_frames,state.counters.ride_start_frames))
    imgui.text(string.format("Overrides: Seikret=%d/%d active calls; NPC=%d/%d evaluator calls",
        state.counters.porter_changed,state.counters.porter_calls_active,
        state.counters.npc_changed,state.counters.npc_calls))
    if state.available.porter and imgui.button("ARM A: next forced Seikret / enum DASH") then
        arm("porter")
    end
    if state.available.npc and imgui.button("ARM B: next NPC speed evaluation / TOP") then
        arm("npc")
    end
    if imgui.button("STOP / return vanilla") then stop("manual") end
    if imgui.button("Save Story Rails JSON") then save() end
    imgui.text("TRIGGER confirms actual start; ENUM_OVERRIDE confirms modified value.")
    imgui.text("Visible travel improvement still requires direct gameplay observation.")
    imgui.text("JSON: reframework/data/"..OUT)
    if state.last_error~=nil then imgui.text("Error: "..state.last_error) end
    imgui.tree_pop()
end)
