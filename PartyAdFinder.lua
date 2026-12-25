-- One Finder session per character. Only explicit actions create offers.
-- Window visibility controls painting, never the lifetime of a listing.
local F = PartyAd.finder
local D, P, R = F.directory, F.protocol, F.party
local RENEW_MIN, RENEW_MAX = 25, 35
local view = { mode = "idle", size = 1, remaining = 0, pending = false, confirmed = false, full = false }
local session, withdraw, manual
local visible, dirty, loading, started = false, false, false, false
local lobby_visible = false
local last_tick, next_match, plan_due, roster_due
local registrations = {}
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

-- Native UI sounds respect the client's effects settings. A preview never
-- consumes a match or changes the saved choice.
F.match_sounds = {
    quest = { label = "Quest", id = "QUEST_OBJECTIVES_COMPLETED", next = "tip" },
    tip = { label = "New tip", id = "HELP_TIPS_NEW", next = "tome" },
    tome = { label = "Tome", id = "PUBLIC_TOME_UNLOCKED", next = "scenario" },
    scenario = { label = "Scenario", id = "SCENARIO_INVITE", next = "off" },
    off = { label = "Off", next = "quest" },
}
function F.play_match_sound(key)
    local sound = F.match_sounds[key]
    local id = sound and sound.id and GameData.Sound and GameData.Sound[sound.id]
    if type(id) == "number" and type(PlaySound) == "function" then
        return pcall(PlaySound, id)
    end
    return false
end

-- The directory already rejects ignored, grouped, stale and duplicate offers.
-- The same leader or player can be a new match for a different activity.
local function pa_match_sound(key, activity, batch_played)
    local sound = PartyAd.saved.finder_match_sound
    local seen = session.sounded and session.sounded[activity]
    if sound == "off" or (seen and seen[key]) or (session.sound_count or 0) >= 512 then
        return
    end
    if loading or session.joined or session.departed then
        return
    end
    if not batch_played then
        if view.mode == "seeking" then
            if not F.solo() then
                return
            end
        elseif not F.can_lead() or GetNumGroupmates() >= 5 then
            return
        end
    end
    if batch_played or F.play_match_sound(sound) then
        session.sounded = session.sounded or {}
        seen = seen or {}
        session.sounded[activity] = seen
        seen[key] = true
        session.sound_count = (session.sound_count or 0) + 1
        return true
    end
end

-- Use the confirmed picks, including while a later edit is settling.
local function pa_group_matches(row)
    local own = view.own
    return own and own.selected and own.selected[row.activity] and row.openings > 0 and D.fit(own.roles, row.needs)
end

-- A new search or Apply can reveal several existing groups. Sound once,
-- then remember each match. Normal renewals never take this path.
local function pa_existing_matches(now)
    if PartyAd.saved.finder_match_sound == "off" then
        return
    end
    local played
    for key, row in pairs(D.rows) do
        if row.kind == "LFM" and D.available(row, now) and pa_group_matches(row) then
            played = pa_match_sound(key, row.activity, played) or played
        end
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

-- Chat and tooltips share the same role preference and activity order.
F.role_names = { T = "Tank", H = "Healer", D = "DPS", C = "Carry" }
function F.role_text(roles)
    local names = {}
    for letter in (roles or ""):gmatch("[THD]") do
        names[#names + 1] = F.role_names[letter]
    end
    return table.concat(names, "/")
end
function F.activity_text(row)
    if not row.activity_text then
        local names = {}
        for _, item in ipairs(F.activities()) do
            if row.selected[item.key] then
                names[#names + 1] = item.text
            end
        end
        row.activity_text = table.concat(names, ", ")
    end
    return row.activity_text
end

-- A public solo ad uses the picker, never the browsed activity, group
-- targets or the private Finder packet. Keep each role readable in plain text.
local preferred = { T = "tanking", H = "healing", D = "DPS" }
local alternate = { T = "tank", H = "heal", D = "DPS" }
local function pa_ad_role(letter, words)
    return PartyAd.lfg_role_icon(P.role[letter]) .. " " .. words[letter]
end
function F.solo_ad(roles, choices, experience)
    if not P.roles(roles) then return end
    local _, career = P.identity()
    if not career then return end
    local prefix = "CR" .. math.floor(GameData.Player.level) .. " " .. career[2]
    if career.icon then prefix = "<icon" .. career.icon .. "> " .. prefix end
    local first = roles:sub(1, 1)
    local suffix = "."
    if #roles == 1 then
        prefix = prefix .. " (" .. pa_ad_role(first, F.role_names) .. ")"
    else
        suffix = ". Prefer " .. pa_ad_role(first, preferred) .. ", can also " .. pa_ad_role(roles:sub(2, 2), alternate)
        if #roles == 3 then suffix = suffix .. " or " .. pa_ad_role(roles:sub(3), alternate) end
        suffix = suffix .. "."
    end
    prefix = prefix .. " LFG for "
    local X = PartyAd.experience
    local runs = X.activities(choices, experience)
    if runs == "" then return end
    -- Leave room for three wrapped lines, even for careers with long names.
    -- Use preset abbreviations before we reach the public chat limit.
    if #prefix + #runs + #suffix > 185 then
        runs = X.activities(choices, experience, true)
    end
    local text = prefix .. runs .. suffix
    if #text <= 220 then return text end
    -- Mixed levels can push an eleven-run ad over budget. Keep every pick.
    local compact = {}
    for letter in roles:gmatch(".") do
        compact[#compact + 1] = pa_ad_role(letter, F.role_names)
    end
    local who = career.icon and "<icon" .. career.icon .. ">" or career[2]
    return who .. " CR" .. math.floor(GameData.Player.level) .. " " .. table.concat(compact, "/")
        .. " LFG for " .. X.activities(choices, experience, "compact") .. "."
end

-- Summaries stay in local chat. Manual recruiting has no Finder deadline.
local function pa_recruit_summary(activity, size, needs, listed)
    local group = activity .. " (" .. size .. "/6)"
    if size >= 6 then
        return group .. " - Full"
    end
    if needs.tank + needs.healer + needs.dps + (needs.carry or 0) == 0 then
        return group .. " - No open roles"
    end
    local roles = PartyAd.format_need_text(needs):gsub(" / ", ", "):gsub("dps", "DPS")
    local joiner = (needs.carry or 0) > 0 and " - " or " - Need "
    return (listed and "LFM for " or "Recruiting for ") .. group .. joiner .. roles
end

local function pa_manual_notice(first)
    local purpose = PartyAdWindow.PlainChat(PartyAd.get_purpose())
    if purpose == "" then
        return
    end
    manual.purpose = purpose
    if PartyAd.saved.finder_chat == "off" then
        return
    end
    local needs = F.current_needs()
    local summary = pa_recruit_summary(purpose, 6 - needs.spots, needs, false)
    if manual.summary ~= summary then
        manual.summary = summary
        pa_notice(summary .. ".", first)
    end
end

-- Use the confirmed offer, never a draft. An older echo can arrive during
-- the three-second edit delay, before the next revision has been sent.
local function pa_listing_notice(now, reminder)
    local row = view.own
    if not row or session.finish <= now then
        return
    end
    if row.kind == "LFM" and (session.due or roster_due) then
        session.notice_due = now + 1
        return
    end
    if row.kind == "LFG" and session.due and P.offer("seeking") ~= session.last_offer then
        return
    end
    session.notice_due = nil
    local summary
    if row.kind == "LFM" then
        summary = pa_recruit_summary(PartyAd.find_purpose_preset(row.activity).text, row.size, row.needs, true)
    else
        summary = "LFG as " .. F.role_text(row.roles) .. " for " .. F.activity_text(row)
    end
    local first = not session.announced or session.summary == nil
    local changed = summary ~= session.summary or session.finish ~= session.notice_finish
    if not changed and (not reminder or session.notice_at == now) then
        return
    end
    session.summary, session.notice_finish, session.notice_at = summary, session.finish, now
    local seconds = session.finish - now
    local time = seconds < 60 and seconds .. " sec" or math.ceil(seconds / 60) .. " min"
    local prefix = (first or row.kind == "LFM") and "" or changed and "Now " or "Still "
    pa_notice(prefix .. summary .. " (" .. time .. " left).", first)
end

-- Preferences are durable. Listings, timers, candidate data and group roles are not.
function F.local_role()
    local role = PartyAd.get_self_role_override()
    if role == "auto" then
        role = PartyAd.get_detected_self_role()
    end
    return P.letter[role]
end
-- This label is for local assignments only. Other leaders choose their own wording.
function F.set_anything(enabled)
    PartyAd.saved.use_anything = enabled == true
    F.role_names.C = PartyAd.saved.use_anything and "Anything" or "Carry"
end
function F.defaults()
    local s = PartyAd.saved
    PartyAd.experience.defaults()
    F.set_anything(s.use_anything)
    if not F.match_sounds[s.finder_match_sound] then
        s.finder_match_sound = "tip"
    end
    s.use_finder = s.use_finder ~= false
    s.finder_launcher = s.finder_launcher ~= false
    s.finder_lead_alerts = s.finder_lead_alerts ~= false
    s.finder_hide_channel_notices = s.finder_hide_channel_notices ~= false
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
function F.sync_clock()
    pa_listen(
        "UPDATE_PROCESSED",
        "PartyAd.OnFinderUpdate",
        started
            and (
                visible and PartyAd.saved.use_finder
                or lobby_visible and pa_state().connected
                or session ~= nil
                or withdraw ~= nil
                or (manual and manual.due ~= nil)
                or roster_due ~= nil
                or PartyAd.finder_channel.manual_pending == true
            )
    )
end

-- Coalesce role changes and roster events. A timer only runs while a
-- manual update is pending, even with Finder disabled.
function F.manual_changed()
    if not manual or PartyAd.saved.finder_chat ~= "all" then
        return
    end
    if not manual.due then
        manual.due = F.now() + 2
        F.sync_clock()
    end
end

function F.recruit_state_changed(previous, state)
    if not started then
        return
    end
    if not state then
        if manual then
            pa_notice("Stopped recruiting for " .. (manual.purpose or PartyAd.get_purpose()) .. ".", true)
            manual = nil
            F.sync_clock()
        end
    elseif not previous and not session then
        manual = {}
        pa_manual_notice(true)
    elseif state == "paused" or previous == "paused" then
        local purpose = session and PartyAd.find_purpose_preset(view.activity).text or manual and manual.purpose
        local change = state == "paused" and "paused" or "resumed"
        pa_notice("Recruiting tools " .. change .. (purpose and " for " .. purpose or "") .. ".")
    end
end
local function pa_sync()
    local live = started and session ~= nil
    local connected = started and pa_state().connected
    local watch_roster = started and (live or connected and (visible or lobby_visible or PartyAd.saved.finder_chat == "all"))
    if not watch_roster then
        roster_due, R.previous = nil, nil
    end
    F.sync_clock()
    pa_listen("SOCIAL_IGNORE_UPDATED", "PartyAd.OnFinderIgnore", connected)
    pa_listen("LOADING_BEGIN", "PartyAd.OnFinderLoading", live)
    pa_listen("LOADING_END", "PartyAd.OnFinderLoaded", live)
    pa_listen("GROUP_UPDATED", "PartyAd.OnFinderRoster", watch_roster)
    pa_listen("GROUP_PLAYER_ADDED", "PartyAd.OnFinderRoster", watch_roster)
    pa_listen("GROUP_SET_LEADER", "PartyAd.OnFinderRoster", watch_roster)
    pa_listen("GROUP_SETTINGS_PRIVACY_UPDATED", "PartyAd.OnFinderRoster", live)
    pa_listen("GROUP_LEAVE", "PartyAd.OnFinderRoster", watch_roster)
    pa_listen("BATTLEGROUP_UPDATED", "PartyAd.OnFinderRoster", watch_roster)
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
        PartyAd.finder_channel.check_membership()
    else
        PartyAd.finder_channel.reset_members(true)
    end
    if on and not roster_due then
        D.roster()
    end
    pa_sync()
end

-- A lobby reader needs directory expiry and group changes, but never a
-- /channelwho request or the full PartyAd window's other work.
function F.set_lobby_visible(on)
    if lobby_visible == on then return end
    lobby_visible = on
    if on and not visible and not roster_due and pa_state().connected then D.roster() end
    pa_sync()
end
local function pa_schedule(delay)
    if session then
        session.due = F.now() + delay
    end
end
function F.settings_changed(edited)
    D.changed()
    F.manual_changed()
    if session and view.mode == "leading" then
        R.requests(edited)
        pa_schedule(3)
        if session.edit_due then
            session.edit_due = session.due
        end
    end
end

-- A proposal is tied to this listing. Neither slash commands nor the
-- dropdown may replace the active purpose before the leader confirms.
function F.propose_purpose(key, custom)
    if view.mode ~= "leading" then
        return false
    end
    view.proposal = nil
    if key ~= view.activity then
        view.proposal = { key = key, custom = custom, supported = P.supported(key) }
        if PartyAdWindow and PartyAdWindow.Show and not PartyAdWindow.IsShowing() then
            PartyAdWindow.Show()
        end
    end
    PartyAd.refresh_window()
    return true
end

function F.confirm_purpose(proposal)
    if not proposal or view.proposal ~= proposal or not session then
        return
    end
    view.proposal = nil
    if session.joined or session.departed or loading or not F.can_lead() or F.now() >= session.finish then
        PartyAd.refresh_window()
        return
    end
    if proposal.custom then
        PartyAd.set_purpose(proposal.custom)
    elseif not PartyAd.set_purpose_mode(proposal.key) then
        PartyAd.refresh_window()
        return
    end
    if not proposal.supported or session.failed then
        F.stop()
    else
        -- Invalidate the previous echo immediately. A delayed response must
        -- not confirm a new activity or authorize an invitation for it.
        view.activity, view.own, view.reason = proposal.key, nil, nil
        view.confirmed, view.pending, view.updating = false, true, true
        session.last_offer, session.awaiting, session.echo_due = nil, nil, nil
        session.retry, session.tries = nil, 0
        D.planned = {}
        F.settings_changed()
        session.edit_due = session.due
    end
    PartyAd.refresh_window()
end

-- Membership changes are event-driven. A passive client only needs the
-- shared frame callback until a pending roster has settled.
function PartyAd.OnFinderRoster()
    -- The first event starts a bounded settling window. Repeated events
    -- cannot push the deadline past an echo timeout or scheduled renewal.
    if loading then
        return
    end
    -- Capture affirmative membership before rapid promotion. A momentary
    -- missing leader flag alone is insufficient to withdraw a stable group.
    local count = GetNumGroupmates() or 0
    local member = count > 0 and not PartyAd.is_party_leader()
    if member and not roster_due and not D.leader then
        D.roster()
    end
    if session then
        if (view.mode == "seeking" and count > 0) or (member and D.leader) then
            session.joined = true
        end
        if view.size > 1 and count == 0 and not PartyAd.is_party_leader() then
            session.departed = true
        end
    end
    if not roster_due then
        if not session and not visible and not lobby_visible and not D.leader and count == 0 then
            return
        end
        local now = F.now()
        R.before_change(now)
        roster_due = now + 2
        if not session and not visible then
            F.sync_clock()
        end
    end
end
function PartyAd.OnFinderLoading()
    loading, roster_due = true, nil
end
function PartyAd.OnFinderLoaded()
    loading = false
    PartyAd.OnFinderRoster()
end

local function pa_withdraw()
    withdraw = { body = "PA1 END " .. session.id .. "." .. (session.rev + 1), until_time = F.now() + 6 }
end

-- Terminal state is local even if the channel vanished or END cannot be sent.
local function pa_finish(reason, send)
    local was_active = session ~= nil
    local was_leading = view.mode == "leading"
    local activity = was_leading and PartyAd.find_purpose_preset(view.activity).text
    local restore = PartyAd.finder_local_role or PartyAd.finder_manual_targets
    if send and session and session.rev > 0 and pa_state().connected then
        pa_withdraw()
    end
    session, plan_due, roster_due, loading = nil, nil, nil, false
    R.previous = nil
    view.mode, view.confirmed, view.pending, view.full = "idle", false, false, false
    view.remaining, view.activity, view.reason = 0, nil, reason
    view.own, view.paused, view.proposal, view.updating = nil, false, nil, nil
    PartyAd.finder_local_role = nil
    PartyAd.finder_manual_targets = nil
    D.planned = {}
    D.changed()
    pa_sync()
    if was_leading and PartyAd.recruit_state then
        PartyAd.set_recruit_state(nil)
    end
    if was_active and started then
        if restore then
            PartyAd.refresh_window()
        end
        pa_notice(
            reason or (activity and "Stopped recruiting for " .. activity .. ".") or "Finder listing stopped.",
            true
        )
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
        elseif channel.state == "lost" then
            pa_notice(channel.reason, true)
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
    manual, lobby_visible = nil, false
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
        pa_notice("Finder enabled.", true)
    else
        local listed = session ~= nil
        pa_finish(listed and "Finder disabled. Your listing has ended." or nil, true)
        local deferred_end
        if withdraw then
            local body = withdraw.body
            local _, reason = PartyAd.finder_channel.send(body)
            if reason == "Chat busy." then
                deferred_end = body
            end
            withdraw = nil
        end
        PartyAd.finder_channel.stop(deferred_end)
        if not listed then pa_notice("Finder disabled.", true) end
    end
    return true
end
function F.retry()
    return PartyAd.finder_channel.retry()
end

-- Validated choices and local timer controls.
function F.set_choices(roles, selected, experience)
    if session and session.joined then
        return false
    end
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
    if experience then s.finder_experience = experience end
    D.changed()
    if view.mode == "seeking" then
        if roles == "" or not next(copy) then
            return F.stop()
        end
        pa_schedule(3)
        session.edit_due = session.due
    end
    return true
end
local function pa_duration(seconds)
    local now = F.now()
    local previous = session.finish
    session.finish = now + math.min(14400, seconds)
    session.warned = session.finish - now <= 300
    if session.finish ~= previous then
        session.notice_due = now + 2
    end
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
    pa_sync()
    pa_refresh("status")
    return true
end

-- A fresh listing starts a new clock. Switching an offer keeps its deadline.
local function pa_blocked()
    local c = pa_state()
    if not c.connected then
        return c.reason or "Finder is offline."
    end
    if loading or not P.prepare() or not P.identity() then
        return "Waiting for player details."
    end
    if session and session.joined then
        return "Waiting for the party roster."
    end
end
local function pa_begin(mode, key)
    manual = nil
    local now = F.now()
    local finish = session and session.finish or now + 60 * PartyAd.saved.finder_minutes
    session = {
        id = session and session.id or P.next_id(),
        rev = session and session.rev or 0,
        sent_format = session and session.sent_format or 0,
        due = now,
        finish = finish,
        reminder = session and session.reminder or now + 60 * PartyAd.saved.finder_reminder,
        warned = finish - now <= 300,
        blocked = session and session.blocked,
    }
    plan_due, next_match, view.own = nil, nil, nil
    view.mode, view.activity, view.reason = mode, key, nil
    view.confirmed, view.pending, view.remaining = false, true, finish - now
    view.size = 1 + GetNumGroupmates()
    view.full = view.size >= 6
    if not D.roster() then
        D.changed()
    end
    if mode == "leading" then
        R.requests()
    elseif PartyAd.recruit_state then
        PartyAd.set_recruit_state(nil)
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
        return false, "Choose a Finder activity."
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
        return false, "Check Who's LFG first."
    end
    local current = F.review(plan.activity, true)
    if not current.ready or current.signature ~= plan.signature then
        return false, "The suggested group changed. Check Who's LFG again."
    end
    session.plan = current
    session.due = F.now()
    view.pending = true
    return true
end

-- Skip background party searches once a notice cannot be shown.
local function pa_can_suggest()
    return view.mode == "seeking"
        and not session.suggested
        and PartyAd.saved.finder_lead_alerts
        and PartyAd.saved.finder_chat == "all"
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
    -- Spread renewals across clients without touching the game's random generator.
    local offset = (tonumber(session.id:sub(-3), 16) + session.rev * 13) % (RENEW_MAX - RENEW_MIN + 1)
    session.renew = now + RENEW_MIN + offset
    local new_offer = not view.confirmed
    -- All views show the same accepted offer. Never put the local player
    -- in the contact directory or rebuild the row on a routine renewal.
    if new_offer then
        view.own = P.decode(body)
        if view.own then
            view.own.mine, view.own.name = true, D.name(GameData.Player.name)
            if view.own.roles then
                view.own.role = view.own.roles:sub(1, 1)
            end
        end
    end
    if view.own then
        view.own.heard = now
    end
    view.confirmed, view.pending, view.reason, view.updating = true, false, nil, nil
    if new_offer then
        pa_listing_notice(now)
    end
    if new_offer and view.mode == "seeking" then
        pa_existing_matches(now)
        if pa_can_suggest() then
            plan_due, session.runs = now + 1, nil
        end
    end
    if not session.announced then
        session.announced = true
        if view.mode == "leading" then
            if PartyAdWindow and PartyAdWindow.StartListedRecruiting then
                PartyAdWindow.StartListedRecruiting()
            end
        end
        D.changed()
    end
    if new_offer then
        pa_refresh("status")
    end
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
            -- Unrelated volunteers can light up a browse link without
            -- triggering a party search for every checked run.
            if pa_can_suggest() and (not plan_due or session.runs) then
                for activity in pairs(row.selected) do
                    if PartyAd.saved.finder_activities[activity] then
                        plan_due = plan_due or now + 1
                        session.runs = session.runs or {}
                        session.runs[activity] = true
                    end
                end
            end
            return
        end
        if pa_group_matches(row) then
            pa_match_sound(row.key, row.activity)
        end
        if
            row.match
            and (not old or not old.match or old.activity ~= row.activity)
            and (not next_match or now >= next_match)
        then
            next_match = now + 60
            local match = " needs your role."
            if row.match == "C" then
                match = row.needs.anything and " has a spot for any role." or " has a carry spot."
            end
            pa_notice(PartyAd.find_purpose_preset(row.activity).text .. match .. " Open Finder.")
        end
    elseif
        not view.full
        and not view.paused
        and row.kind == "LFG"
        and row.selected[view.activity]
        and session.needs
        and D.fit(row.roles, session.needs)
    then
        pa_match_sound(row.key, view.activity)
        if not next_match or now >= next_match then
            next_match = now + 60
            pa_notice(
                row.name
                    .. " can fill an open role for "
                    .. PartyAd.find_purpose_preset(view.activity).text
                    .. ". Check Discovered."
            )
        end
    end
end

-- Commit a proposed lineup only after checking it immediately before dispatch.
local function pa_commit()
    local plan = session.plan
    session.plan = nil
    local current = F.review(plan.activity, true)
    if not current.ready or current.signature ~= plan.signature then
        view.pending = false
        view.reason = "The suggested group changed. Check Who's LFG again."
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
    session.sounded, session.sound_count = nil, nil
    R.requests()
    session.announced, session.notice_due = nil, nil
    D.changed()
    PartyAd.refresh_window()
    return true
end
local function pa_dispatch(now, renew)
    -- A renewal or roster event can fall inside the last approved edit's
    -- settling time. Send the latest selection once when that time is up.
    if session.edit_due and now < session.edit_due and not session.plan then
        return
    end
    session.due, session.edit_due = nil, nil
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
        view.paused = not view.full and needs.total == 0
        session.needs = needs
    elseif not F.solo() then
        pa_finish("You joined a group.", true)
        return
    end
    local prefix, format = P.offer(view.mode, view.activity, view.size, session.needs)
    if not prefix or session.rev >= 9998 then
        pa_finish("Check your listing.", true)
        return
    end
    -- Retire the last readable listing before moving to a newer format.
    if session.rev > 0 and format > session.sent_format then
        pa_withdraw()
        session.id, session.rev, session.due = P.next_id(), 0, now + 1
        session.awaiting, session.echo_due, session.last_offer, session.renew = nil, nil, nil, nil
        view.own, view.pending, view.confirmed = nil, true, false
        F.changed()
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
    session.sent_format = format
    session.last_offer, session.renew, session.blocked = prefix, nil, nil
    session.retry = nil
    if changed then
        session.tries = 0
        view.confirmed = false
        view.own = nil
        F.changed()
    end
    -- An identical heartbeat needs an echo but has no new status to paint.
    view.pending = not view.confirmed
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
    if roster_due then
        return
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
            view.updating = nil
            view.pending, view.confirmed, view.reason =
                false, false, "Listing unconfirmed. Others may still see it. Stop and try again."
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
    if session.notice_due and now >= session.notice_due and not session.due and not session.awaiting then
        pa_listing_notice(now)
    end
    local seconds = session.finish - now
    if seconds <= 300 then
        if not session.warned then
            session.warned = true
            pa_notice("5 minutes left. Use +5 min to extend.")
        end
    elseif PartyAd.saved.finder_reminder > 0 and now >= session.reminder then
        session.reminder = now + 60 * PartyAd.saved.finder_reminder
        pa_listing_notice(now, true)
    end
    if plan_due and now >= plan_due and not (GameData.Player and GameData.Player.inCombat) then
        plan_due = nil
        if pa_can_suggest() then
            for _, item in ipairs(F.activities()) do
                if
                    (not session.runs or session.runs[item.key])
                    and PartyAd.saved.finder_activities[item.key]
                    and F.review(item.key).ready
                then
                    session.suggested = true
                    pa_notice("You can form a full group for " .. item.text .. ". Check Who's LFG in Finder.")
                    break
                end
            end
        end
        session.runs = nil
    end
end

-- A promotion only produces a private hint. The former leader's offer
-- must never transfer to a different party, even during a retry.
local function pa_settle_roster(now)
    roster_due = nil
    local _, previous = D.roster()
    local hint = R.promotion(previous)
    if session then
        if session.joined or (view.mode == "seeking" and not F.solo()) then
            pa_finish("You joined a group.", true)
        elseif view.mode == "leading" and not F.can_lead() then
            pa_finish("Finder stopped. You are no longer leading.", true)
        elseif view.mode == "leading" and session.departed then
            pa_finish("Party ended. List again to recruit.", true)
        else
            session.due = now
        end
    elseif not visible then
        F.sync_clock()
    end
    if hint then
        pa_notice(hint)
    end
end
function PartyAd.OnFinderUpdate()
    local now = F.now()
    if last_tick == now then
        return
    end
    last_tick = now
    if manual and manual.due and now >= manual.due then
        manual.due = nil
        pa_manual_notice(false)
        F.sync_clock()
    end
    if withdraw then
        if now >= withdraw.until_time or not pa_state().connected or PartyAd.finder_channel.send(withdraw.body) then
            withdraw = nil
            pa_sync()
        end
        return
    end
    if visible or session or lobby_visible then
        D.check(now)
    end
    if roster_due and now >= roster_due then
        pa_settle_roster(now)
    end
    if session then
        pa_timers(now)
    end
    if lobby_visible then PartyAdWindow.RefreshLobby() end
    if (visible or PartyAd.finder_channel.manual_pending) and not loading and pa_state().connected then
        PartyAd.finder_channel.tick_members(now, session and (session.awaiting or session.due))
    end
    if visible or session then
        local reason = dirty and "data" or "time"
        dirty = false
        pa_refresh(reason)
    end
end
