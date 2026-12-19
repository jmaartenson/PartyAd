-- One Finder session per character. Only explicit actions create offers.
-- Window visibility controls painting, never the lifetime of a listing.
local F = PartyAd.finder
local D, P = F.directory, F.protocol
local view = { mode = "idle", size = 1, remaining = 0, pending = false, confirmed = false, full = false }
local session, withdraw
local visible, dirty, loading, started = false, false, false, false
local last_tick, next_match, plan_due, roster_due
local registrations = {}
local serial = 0
local function pa_state()
    return PartyAd.get_finder_channel_state()
end
local function pa_refresh(reason)
    if PartyAdWindow and PartyAdWindow.RefreshFinder then
        PartyAdWindow.RefreshFinder(reason)
    end
end
local function pa_notice(text, basic)
    local mode = PartyAd.saved.finder_chat
    if mode == "all" or (mode == "basic" and basic) then
        PartyAd.print(text)
    end
end
local function pa_minutes(n)
    return math.max(5, math.min(240, math.floor(tonumber(n) or 60)))
end
local function pa_reminder(n)
    if n == 0 or n == 30 or n == 60 then
        return n
    end
    return 15
end

-- Preferences are durable. Listings, timers, candidate data and group roles are not.
function F.local_role()
    local role = PartyAd.get_self_role_override()
    if role == "auto" then
        role = PartyAd.get_detected_self_role()
    end
    return P.letter[role]
end
function F.defaults()
    local s = PartyAd.saved
    s.use_finder = s.use_finder ~= false
    s.finder_launcher = s.finder_launcher ~= false
    s.finder_lead_alerts = s.finder_lead_alerts ~= false
    s.finder_minutes = pa_minutes(s.finder_minutes)
    s.finder_reminder = pa_reminder(s.finder_reminder)
    if s.finder_chat ~= "off" and s.finder_chat ~= "basic" then
        s.finder_chat = "all"
    end
    if type(s.finder_activities) ~= "table" then
        s.finder_activities = {}
    end
    if s.finder_roles ~= "" and not P.roles(s.finder_roles) then
        s.finder_roles = F.local_role() or ""
    end
end
function F.status()
    if session then
        view.remaining = math.max(0, session.finish - F.now())
    end
    return view
end
function F.solo()
    return type(GetNumGroupmates) == "function"
        and GetNumGroupmates() == 0
        and type(IsWarBandActive) == "function"
        and IsWarBandActive() ~= true
end
function F.can_lead()
    if type(GetNumGroupmates) ~= "function" or type(IsWarBandActive) ~= "function" or IsWarBandActive() then
        return false
    end
    local others = GetNumGroupmates()
    return type(others) == "number" and (others == 0 or PartyAd.is_party_leader())
end
function F.current_needs()
    local needs, counts = PartyAd.get_missing_counts()
    -- Some clients do not include the local player until the first invitation.
    if needs.spots == 5 and counts.total == 0 and PartyAd.saved.use_detected_roles_for_needs then
        local role = PartyAd.finder_local_role or P.role[F.local_role()]
        if role and needs[role] > 0 then
            needs[role] = needs[role] - 1
            needs.total = needs.total - 1
        end
    end
    return needs
end

-- A manual request is a delta at the time the leader sets it. Track a
-- session-local total so filling and reopening a seat are inverse operations.
local function pa_manual_targets()
    local s = PartyAd.saved
    if s.use_detected_roles_for_needs then
        PartyAd.finder_manual_targets = nil
        return
    end
    local current = PartyAd.finder_manual_targets
    if current and current.t == s.desired_tanks and current.h == s.desired_healers and current.d == s.desired_dps then
        return
    end
    local target = { t = s.desired_tanks, h = s.desired_healers, d = s.desired_dps }
    PartyAd.finder_manual_targets = target
    local counts = PartyAd.get_party_counts()
    target.tank, target.healer, target.dps = counts.tank + target.t, counts.healer + target.h, counts.dps + target.d
end

-- Subscribe only while there is work. The transport owns its own channel events.
local function pa_listen(key, callback, on)
    local id = on and SystemData and SystemData.Events and SystemData.Events[key] or nil
    if registrations[key] == id then
        return
    end
    if registrations[key] then
        UnregisterEventHandler(registrations[key], callback)
    end
    if id then
        RegisterEventHandler(id, callback)
    end
    registrations[key] = id
end
local function pa_sync()
    local live = started and session ~= nil
    local watch_roster = started and (visible or live)
    local connected = started and pa_state().connected
    pa_listen("UPDATE_PROCESSED", "PartyAd.OnFinderUpdate", started and (visible or live or withdraw ~= nil))
    pa_listen("SOCIAL_IGNORE_UPDATED", "PartyAd.OnFinderIgnore", connected)
    pa_listen("LOADING_BEGIN", "PartyAd.OnFinderLoading", live)
    pa_listen("LOADING_END", "PartyAd.OnFinderLoaded", live)
    pa_listen("GROUP_UPDATED", "PartyAd.OnFinderRoster", watch_roster)
    pa_listen("GROUP_PLAYER_ADDED", "PartyAd.OnFinderRoster", watch_roster)
    pa_listen("GROUP_SET_LEADER", "PartyAd.OnFinderRoster", watch_roster)
    pa_listen("GROUP_SETTINGS_PRIVACY_UPDATED", "PartyAd.OnFinderRoster", watch_roster)
    pa_listen("GROUP_LEAVE", "PartyAd.OnFinderRoster", watch_roster)
    pa_listen("BATTLEGROUP_UPDATED", "PartyAd.OnFinderRoster", watch_roster)
    if not watch_roster then
        roster_due = nil
    end
end
function F.changed()
    dirty = true
end
function F.set_visible(on)
    if visible == on then
        return
    end
    visible = on
    if on then
        D.roster()
    end
    pa_sync()
end
local function pa_schedule(delay)
    if session then
        session.due = F.now() + delay
    end
end
function F.settings_changed()
    D.changed()
    if session and view.mode == "leading" then
        if view.activity ~= PartyAd.get_purpose_mode() then
            F.stop()
        else
            pa_manual_targets()
            pa_schedule(3)
        end
    end
end
function PartyAd.OnFinderRoster()
    -- The first event starts a bounded settling window. Repeated events
    -- cannot push the deadline past an echo timeout or scheduled renewal.
    if not loading and not roster_due and (session or visible) then
        roster_due = F.now() + 2
    end
end
function PartyAd.OnFinderLoading()
    loading, roster_due = true, nil
end
function PartyAd.OnFinderLoaded()
    loading = false
    PartyAd.OnFinderRoster()
end

-- Terminal state is local even if the channel vanished or END cannot be sent.
local function pa_finish(reason, send)
    local was_active = session ~= nil
    local restore = PartyAd.finder_local_role or PartyAd.finder_manual_targets
    if send and session and session.rev > 0 and pa_state().connected then
        withdraw = { body = "PA1 END " .. session.id .. "." .. (session.rev + 1), until_time = F.now() + 6 }
    end
    session, plan_due, roster_due, loading = nil, nil, nil, false
    view.mode, view.confirmed, view.pending, view.full = "idle", false, false, false
    view.remaining, view.activity, view.reason = 0, nil, reason
    view.own = nil
    PartyAd.finder_local_role = nil
    PartyAd.finder_manual_targets = nil
    D.planned = {}
    D.changed()
    pa_sync()
    if was_active and started then
        if restore then
            PartyAd.refresh_window()
        end
        pa_notice(reason or "Finder listing stopped.", true)
        pa_refresh("status")
    end
end
function F.stop()
    pa_finish(nil, true)
    return true
end
function F.connection_changed()
    if not started then
        return
    end
    local channel = pa_state()
    if channel.connected then
        D.self = D.key(GameData.Player.name)
        P.prepare()
        PartyAd.OnFinderIgnore()
        D.roster()
        view.reason = nil
    elseif channel.state ~= "checking" then
        withdraw = nil
        if session then
            pa_finish(channel.reason or "Finder disconnected.", false)
        end
        D.clear()
    end
    pa_sync()
    pa_refresh("status")
end
function F.initialize()
    if started then
        return
    end
    started = true
    F.defaults()
    P.prepare()
    D.self = D.key(GameData and GameData.Player and GameData.Player.name)
    PartyAd.finder_channel.start()
    pa_sync()
end
function F.shutdown()
    started, visible, withdraw = false, false, nil
    pa_finish(nil, false)
    PartyAd.finder_channel.shutdown()
    D.clear()
end
function F.set_enabled(enabled)
    local s = PartyAd.saved
    if s.use_finder == enabled then
        return true
    end
    s.use_finder = enabled == true
    if s.use_finder then
        PartyAd.finder_channel.start()
    else
        F.stop()
        local sent_end = false
        if withdraw then
            sent_end = PartyAd.finder_channel.send(withdraw.body)
            withdraw = nil
        end
        PartyAd.finder_channel.stop(sent_end)
    end
    return true
end
function F.retry()
    return PartyAd.finder_channel.retry()
end

-- Validated choices and local timer controls.
function F.set_choices(roles, selected)
    if (roles ~= "" and not P.roles(roles)) or type(selected) ~= "table" then
        return false, "Check your roles."
    end
    local s = PartyAd.saved
    local copy = {}
    for _, preset in ipairs(F.activities()) do
        if selected[preset.key] then
            copy[preset.key] = true
        end
    end
    s.finder_roles, s.finder_activities = roles, copy
    D.changed()
    if view.mode == "seeking" then
        if roles == "" or not next(copy) then
            return F.stop()
        end
        pa_schedule(3)
        plan_due = F.now() + 1
    end
    return true
end
local function pa_duration(seconds)
    local now = F.now()
    local previous = session.finish
    session.finish = now + math.min(14400, seconds)
    session.warned = session.finish - now <= 300
    if math.min(previous, session.finish) - now <= 300 then
        session.last_offer = nil
        pa_schedule(2)
    end
    F.status()
end
function F.adjust(minutes)
    if minutes ~= 5 and minutes ~= -5 then
        return false, "Use five-minute steps."
    end
    if session then
        local seconds = session.finish - F.now()
        if seconds <= 300 and minutes < 0 then
            return false, "Use Stop to finish now."
        end
        pa_duration(seconds + 60 * minutes)
    else
        PartyAd.saved.finder_minutes = pa_minutes(PartyAd.saved.finder_minutes + minutes)
    end
    pa_refresh("status")
    return true
end
function F.configure(minutes, reset, chat, reminder, alerts)
    local s = PartyAd.saved
    s.finder_minutes = pa_minutes(minutes)
    s.finder_chat = (chat == "off" or chat == "basic") and chat or "all"
    s.finder_reminder = pa_reminder(reminder)
    s.finder_lead_alerts = alerts ~= false
    if session then
        if reset then
            pa_duration(s.finder_minutes * 60)
        end
        session.reminder = F.now() + 60 * s.finder_reminder
    end
    pa_refresh("status")
    return true
end

-- A small independent ID, without reseeding the shared game random generator.
local function pa_id(now)
    serial = serial + 1
    local seed = D.self .. tostring(now) .. tostring({}) .. serial
    local a, b = 1, serial
    for i = 1, #seed do
        a = (a * 31 + seed:byte(i)) % 4096
        b = (b * 37 + a) % 4096
    end
    return string.format("%03X%03X", a, b)
end
local function pa_blocked()
    local c = pa_state()
    if not c.connected then
        return c.reason or "Finder is offline."
    end
    if loading or not P.prepare() or not P.identity() then
        return "Waiting for player details."
    end
    if type(GetAFKFlag) == "function" and GetAFKFlag() then
        return "Finder stopped while AFK."
    end
end
local function pa_begin(mode, key)
    local now = F.now()
    local minutes = PartyAd.saved.finder_minutes
    session = {
        id = session and session.id or pa_id(now),
        rev = session and session.rev or 0,
        due = now,
        finish = now + 60 * minutes,
        reminder = now + 60 * PartyAd.saved.finder_reminder,
        warned = minutes <= 5,
        started = now,
    }
    view.mode, view.activity, view.reason = mode, key, nil
    view.confirmed, view.pending, view.remaining = false, true, minutes * 60
    view.size = 1 + GetNumGroupmates()
    view.full = view.size >= 6
    if mode == "leading" then
        pa_manual_targets()
    end
    if not D.roster() then
        D.changed()
    end
    D.planned = {}
    pa_sync()
    pa_refresh("status")
    return true
end
function F.seek()
    local reason = pa_blocked()
    if reason then
        return false, reason
    end
    if session then
        return false, "Stop your current listing first."
    end
    if not F.solo() then
        return false, "Leave your party before looking for a group."
    end
    if not P.offer("seeking") then
        return false, "Choose at least one role and activity."
    end
    return pa_begin("seeking")
end
function F.list_group(replace)
    local reason = pa_blocked()
    if reason then
        return false, reason
    end
    local key = PartyAd.get_purpose_mode()
    if not P.supported(key) then
        return false, "Choose a dungeon or Beastlord."
    end
    if not F.can_lead() then
        return false, "Only a solo player or party leader can list a group."
    end
    if session and not replace then
        return false, "Confirm the change to your listing."
    end
    local needs = F.current_needs()
    if needs.spots == 0 or needs.total == 0 then
        return false, "No open roles."
    end
    PartyAd.finder_local_role = nil
    return pa_begin("leading", key)
end
function F.start(plan)
    if
        not plan
        or not plan.ready
        or not session
        or view.mode ~= "seeking"
        or session.plan
        or not view.confirmed
        or pa_blocked()
    then
        return false, "Review the lineup first."
    end
    local current = F.review(plan.activity, true)
    if not current.ready or current.signature ~= plan.signature then
        return false, "Lineup changed. Review it again."
    end
    session.plan = current
    session.due = F.now()
    view.pending = true
    return true
end

-- Self-echo confirms only a particular outgoing revision, never remote receipt.
function F.echo(body)
    -- Some local chat handlers can re-enter while the sender is still busy.
    -- Accept an early echo only after the send itself reports success.
    if session and session.sending then
        if body == session.sending then
            session.early_echo = true
        end
        return
    end
    if not session or not session.awaiting or body ~= session.awaiting then
        return
    end
    local now = F.now()
    session.awaiting, session.echo_due, session.tries = nil, nil, 0
    session.blocked, session.retry = nil, nil
    session.renew = now + 105 + (tonumber(session.id:sub(-3), 16) + session.rev * 13) % 31
    -- Both lists show the same accepted offer. Never put the local player
    -- in the contact directory or rebuild the row on a routine renewal.
    if not view.confirmed and view.mode == "seeking" then
        view.own = P.decode(body)
        if view.own then
            view.own.mine, view.own.name = true, D.name(GameData.Player.name)
            view.own.role = view.own.roles:sub(1, 1)
        end
    end
    if view.own then
        view.own.heard = now
    end
    view.confirmed, view.pending, view.reason = true, false, nil
    if not session.announced then
        session.announced = true
        pa_notice(
            (view.mode == "seeking" and "Looking for a group" or "Recruiting in Finder")
                .. " for "
                .. math.ceil((session.finish - now) / 60)
                .. " min.",
            true
        )
        if view.mode == "seeking" then
            plan_due = now + 1
        end
        D.changed()
    end
    pa_refresh("status")
end
function F.throttled()
    if not session or not session.awaiting then
        return
    end
    session.echo_due = F.now() + 12
    session.blocked = session.echo_due
end
function F.on_offer(row, old)
    if not session or not view.confirmed then
        return
    end
    local now = F.now()
    if view.mode == "seeking" then
        if row.kind == "LFG" then
            if PartyAd.saved.finder_lead_alerts then
                plan_due = plan_due or now + 1
            end
            return
        end
        if
            row.match
            and (not old or not old.match or old.activity ~= row.activity)
            and (not next_match or now >= next_match)
        then
            next_match = now + 60
            pa_notice(PartyAd.find_purpose_preset(row.activity).text .. " needs your role. Open Finder.")
        end
    elseif
        not view.full
        and row.kind == "LFG"
        and row.selected[view.activity]
        and session.needs
        and D.fit(row.roles, session.needs)
        and (not next_match or now >= next_match)
    then
        next_match = now + 60
        pa_notice(row.name .. " matches an opening. Check Discovered.")
    end
end

-- Commit a proposed lineup only after checking it immediately before dispatch.
local function pa_commit()
    local plan = session.plan
    session.plan = nil
    local current = F.review(plan.activity, true)
    if not current.ready or current.signature ~= plan.signature then
        view.pending = false
        view.reason = "Lineup changed. Review it again."
        pa_refresh("status")
        return false
    end
    PartyAd.select_purpose_preset(plan.activity)
    PartyAd.finder_local_role = P.role[plan.own_role]
    for _, member in ipairs(plan.members) do
        if member.key ~= D.self then
            D.planned[member.key] = member.role
        end
    end
    view.mode, view.activity, view.confirmed = "leading", plan.activity, false
    pa_manual_targets()
    session.announced = nil
    D.changed()
    PartyAd.refresh_window()
    return true
end
local function pa_dispatch(now, renew)
    session.due = nil
    if session.plan and not pa_commit() then
        return
    end
    if view.mode == "leading" then
        if not F.can_lead() or PartyAd.get_purpose_mode() ~= view.activity then
            pa_finish("Finder stopped. Party or purpose changed.", true)
            return
        end
        local needs = F.current_needs()
        view.size, view.full = 6 - needs.spots, needs.spots == 0
        if not view.full and needs.total == 0 then
            pa_finish("No open roles.", true)
            return
        end
        session.needs = needs
    elseif not F.solo() then
        pa_finish("You joined a group.", true)
        return
    end
    local prefix = P.offer(view.mode, view.activity, view.size, session.needs)
    if not prefix or session.rev >= 9998 then
        pa_finish("Check your listing.", true)
        return
    end
    local changed = prefix ~= session.last_offer
    if not changed and not renew and not session.retry then
        return
    end
    local tag = session.id .. "." .. (session.rev + 1)
    local body = prefix .. " " .. tag .. " " .. math.min(300, session.finish - now)
    if #body > P.max_bytes then
        pa_finish("Too many activities.", true)
        return
    end
    local owner = session
    owner.sending, owner.early_echo = body, nil
    local sent, reason = PartyAd.finder_channel.send(body)
    owner.sending = nil
    if session ~= owner then
        return
    end
    if not sent then
        if reason == "Chat busy." or pa_state().state == "checking" then
            session.due = now + 1
            return
        end
        pa_finish(reason or "Finder unavailable.", false)
        return
    end
    session.rev, session.awaiting, session.echo_due = session.rev + 1, body, now + 8
    session.last_offer, session.renew, session.blocked = prefix, nil, nil
    session.retry = nil
    if changed then
        session.tries = 0
        view.confirmed = false
        view.own = nil
    end
    view.pending = true
    if session.early_echo then
        session.early_echo = nil
        F.echo(body)
    end
end

-- Roster bursts, delayed replies and chat notices share a single active timer.
local function pa_timers(now)
    if now >= session.finish then
        pa_finish("Finder listing expired.", true)
        return
    end
    if loading or not pa_state().connected then
        return
    end
    if type(GetAFKFlag) == "function" and GetAFKFlag() then
        pa_finish("Finder stopped while AFK.", true)
        return
    end
    if roster_due then
        if now < roster_due then
            return
        end
        roster_due = nil
        D.roster()
        -- A missed self-echo does not prove that peers missed the listing.
        -- Retire it on a real join even after the last retry or during backoff.
        if view.mode == "seeking" and not F.solo() then
            pa_finish("You joined a group.", true)
            return
        end
        if view.mode == "leading" and not F.can_lead() then
            pa_finish("Finder stopped. Party or purpose changed.", true)
            return
        end
        session.due = now
    end
    if session.failed then
        return
    end
    if session.blocked and now < session.blocked then
        return
    end
    if session.echo_due and now >= session.echo_due then
        session.echo_due = nil
        session.tries = (session.tries or 0) + 1
        if session.tries == 1 then
            session.retry = true
            session.due = now
        else
            view.pending, view.confirmed, view.reason = false, false, "Listing unconfirmed. Stop and try again."
            session.renew, session.due, session.awaiting, session.failed = nil, nil, nil, true
            pa_notice(view.reason, true)
            pa_refresh("status")
        end
    end
    local renew = session.renew and now >= session.renew
    if renew or (session.due and now >= session.due) then
        pa_dispatch(now, renew)
    end
    if not session or not view.confirmed then
        return
    end
    local seconds = session.finish - now
    if seconds <= 300 then
        if not session.warned then
            session.warned = true
            pa_notice("5 minutes left. Use +5 min to extend.")
        end
    elseif PartyAd.saved.finder_reminder > 0 and now >= session.reminder then
        session.reminder = now + 60 * PartyAd.saved.finder_reminder
        pa_notice("Finder: " .. math.ceil(seconds / 60) .. " minutes left.")
    end
    if plan_due and now >= plan_due and not (GameData.Player and GameData.Player.inCombat) then
        plan_due = nil
        if view.mode == "seeking" and PartyAd.saved.finder_lead_alerts then
            for _, item in ipairs(F.activities()) do
                if PartyAd.saved.finder_activities[item.key] and F.review(item.key).ready then
                    if not session.suggested then
                        session.suggested = true
                        pa_notice(item.text .. ": six players fit. Review the lineup in Finder.")
                    end
                    break
                end
            end
        end
    end
end
function PartyAd.OnFinderUpdate()
    local now = F.now()
    if last_tick == now then
        return
    end
    last_tick = now
    if withdraw then
        if now >= withdraw.until_time or not pa_state().connected or PartyAd.finder_channel.send(withdraw.body) then
            withdraw = nil
            pa_sync()
        end
        return
    end
    if visible or session then
        D.check(now)
    end
    if visible and not session and roster_due and now >= roster_due then
        roster_due = nil
        D.roster()
    end
    if session then
        pa_timers(now)
    end
    if visible or session then
        local reason = dirty and "data" or "time"
        dirty = false
        pa_refresh(reason)
    end
end
