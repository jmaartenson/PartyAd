-- Finder: one shortlist and one active listing shared by Finder, Recruit and Compact view.
-- Build the directory, settings and suggested lineup once, on first use.
local W = PartyAdWindow
local ui = W.ui
local f = ui.finder
local g, a, p = f .. "Group", f .. "Setup", f .. "Lineup"
local PAGE_SIZE = 5
local view = { page = 1, pages = 1, rows = {}, count = 0 }
local durations = { 5, 10, 15, 30, 45, 60, 90, 120, 150, 180, 210, 240 }
local chat_labels = { all = "All", basic = "Start / stop", off = "Off" }
local role_order = { "T", "H", "D" }
local lead_roles = { T = "a tank", H = "a healer", D = "DPS" }
local ENABLE_HINT = "Check Enable Finder to use these settings."

-- Time and presentation.
local function paw_duration(minutes)
    if minutes < 60 then
        return minutes .. " min"
    end
    return math.floor(minutes / 60) .. "h" .. (minutes % 60 > 0 and " " .. (minutes % 60) .. "m" or "")
end

function W.TimeLabel(status)
    if status.mode == "idle" then
        return paw_duration(PartyAd.saved.finder_minutes)
    end
    local sec = math.max(0, math.floor(status.remaining or 0))
    if sec >= 3600 then
        return paw_duration(math.ceil(sec / 60))
    end
    return string.format("%d:%02d", math.floor(sec / 60), sec % 60)
end

local function paw_tick(s)
    local idle = s.mode == "idle"
    local seconds = idle and PartyAd.saved.finder_minutes * 60 or s.remaining or 0
    local reason = view.unavailable
    ui.text(f .. "Time", W.TimeLabel(s), reason and ui.dim or seconds <= 300 and ui.gold or ui.ink)
    ui.action(f .. "Less", "-5 min", reason or seconds <= 300)
    ui.action(f .. "More", "+5 min", reason or seconds >= 14400)
    if not view.setup and not view.lineup then
        for i = 1, view.count do
            ui.text(g .. i .. "Age", ui.age(view.rows[i]))
        end
    end
end

function W.AdjustTime(delta)
    local F = PartyAd.finder
    if F.status().mode == "idle" then
        local s = PartyAd.saved
        ui.report(
            F.configure(
                math.max(5, math.min(240, s.finder_minutes + delta)),
                false,
                s.finder_chat,
                s.finder_reminder,
                s.finder_lead_alerts
            )
        )
    else
        ui.report(F.adjust(delta))
    end
    W.RefreshFinder("status")
end

local function paw_toggle_setup()
    local s = PartyAd.saved
    if view.setup then
        view.setup = nil
    else
        view.setup = {
            minutes = s.finder_minutes,
            chat = s.finder_chat,
            reminder = s.finder_reminder,
            enabled = s.use_finder,
            saved_enabled = s.use_finder,
            launcher = s.finder_launcher,
            alerts = s.finder_lead_alerts,
            reset = false,
        }
    end
    view.confirm = nil
    W.DrawFinder()
end

function W.ShowFinderSettings()
    if not W.FinderShowing() then
        W.ShowFinder()
    end
    if not view.setup then
        paw_toggle_setup()
    end
end

local function paw_save()
    local draft = view.setup
    local F = PartyAd.finder
    if
        draft.enabled
        and not ui.report(F.configure(draft.minutes, draft.reset, draft.chat, draft.reminder, draft.alerts))
    then
        return
    end
    PartyAd.saved.finder_launcher = draft.launcher
    WindowSetShowing(ui.launcher, draft.launcher)
    if draft.enabled ~= PartyAd.saved.use_finder then
        ui.report(F.set_enabled(draft.enabled))
    end
    view.setup = nil
    W.RefreshFinder("status")
end

-- Activity names inspect the lineup. Only checkboxes change the shortlist.
local function paw_selection()
    local count, first = 0, nil
    for _, item in ipairs(PartyAd.finder.activities()) do
        if PartyAd.saved.finder_activities[item.key] then
            count = count + 1
            first = first or item.key
        end
    end
    return count, first
end

local function paw_change(role, index)
    local F = PartyAd.finder
    if view.setup or F.status().mode == "leading" then
        return
    end
    local roles = PartyAd.saved.finder_roles or ""
    local choices = {}
    for key, selected in pairs(PartyAd.saved.finder_activities) do
        choices[key] = selected
    end
    if role then
        if roles:find(role, 1, true) then
            roles = roles:gsub(role, "")
        else
            roles = roles .. role
        end
    else
        local item = F.activities()[index]
        if not item then
            return
        end
        choices[item.key] = not choices[item.key] or nil
        if choices[item.key] then
            view.focus = item.key
        elseif view.focus == item.key then
            view.focus = nil
        end
    end
    view.confirm = nil
    ui.report(F.set_choices(roles, choices))
    W.DrawFinder()
end

local function paw_view(index)
    local item = PartyAd.finder.activities()[index]
    if not item or view.setup then
        return
    end
    view.focus = item.key
    view.players = false
    view.lineup = true
    view.confirm = nil
    W.DrawFinder()
end

local function paw_toggle_groups()
    view.confirm = nil
    view.players = false
    view.lineup = not view.lineup
    if view.lineup and not PartyAd.saved.finder_activities[view.focus] then
        local _, key = paw_selection()
        view.focus = key
    end
    W.DrawFinder()
end

local function paw_toggle_players()
    view.confirm = nil
    view.lineup, view.players, view.page = false, not view.players, 1
    W.DrawFinder()
end

-- Explicit actions. A different role assignment invalidates the first click.
local function paw_primary()
    if view.setup then
        paw_save()
        return
    end
    local F = PartyAd.finder
    local status = F.status()
    if status.mode == "leading" then
        W.Show()
        return
    end
    if ui.connection() then
        return
    end
    if status.mode == "idle" then
        ui.report(F.seek())
    elseif not view.lineup then
        paw_toggle_groups()
        return
    elseif view.plan and view.plan.ready then
        if not view.confirm then
            view.confirm = view.plan
        else
            local plan = view.confirm
            view.confirm = nil
            if ui.report(F.start(plan)) then
                W.Show()
                return
            end
        end
    end
    W.DrawFinder()
end

local function paw_stop()
    if view.setup then
        paw_toggle_setup()
        return
    end
    view.confirm = nil
    PartyAd.finder.stop()
    W.DrawFinder()
end

-- Use the same five slots for both lists. A confirmed solo listing gets a
-- non-interactive first row so the player can check what others see.
local function paw_player(slot, row)
    local roles = #row.roles == 3 and "Any role" or ui.role_text(row.roles)
    ui.text(slot .. "Player", ui.fit(slot .. "Player", row.name, 140), row.mine and ui.gold or ui.ink)
    ui.text(slot .. "Roles", roles, #row.roles == 1 and ui.role_color(row.roles) or ui.ink)
    ui.text(slot .. "Activities", ui.fit(slot .. "Activities", ui.activities(row), 286), ui.muted)
end

local function paw_groups()
    if view.unavailable then
        view.page, view.count = 1, 0
        ui.text(g .. "Heading", "Groups", ui.dim)
        ui.show(g .. "Prev", false)
        ui.show(g .. "Next", false)
        ui.show(g .. "Page", false)
        ui.show(g .. "Totals", false)
        ui.show(g .. "Empty", true)
        ui.text(g .. "Empty", view.off and "Enable Finder to see groups and players." or "Finder is offline.")
        for i = 1, PAGE_SIZE do
            view.rows[i] = nil
            ui.show(g .. i, false)
        end
        return
    end
    local players = view.players
    local rows = players and PartyAd.finder.players() or PartyAd.finder.groups()
    local mine = players and ui.personal()
    local total = #rows + (mine and 1 or 0)
    ui.text(g .. "Heading", players and "All players" or "Groups", ui.gold)
    view.pages = math.max(1, math.ceil(total / PAGE_SIZE))
    view.page = math.min(view.page, view.pages)
    local multiple = view.pages > 1
    ui.show(g .. "Prev", multiple)
    ui.show(g .. "Next", multiple)
    ui.show(g .. "Page", multiple)
    ui.show(g .. "Totals", not multiple)
    if multiple then
        ui.action(g .. "Prev", "Prev", view.page == 1)
        ui.action(g .. "Next", "Next", view.page == view.pages)
        ui.text(g .. "Page", view.page .. " / " .. view.pages)
    elseif players then
        ui.text(g .. "Totals", total .. " looking")
    else
        local full = 0
        for i = 1, #rows do
            if rows[i].openings == 0 then
                full = full + 1
            end
        end
        ui.text(g .. "Totals", (#rows - full) .. " open  /  " .. full .. " full")
    end
    local start = (view.page - 1) * PAGE_SIZE
    local visible = math.min(PAGE_SIZE, total - start)
    view.count = visible
    ui.show(g .. "Empty", visible == 0)
    if visible == 0 then
        ui.text(g .. "Empty", players and "No players looking yet." or "Listening for group listings...")
    end
    for i = 1, PAGE_SIZE do
        local idx = start + i
        local row = mine and idx == 1 and mine or rows[idx - (mine and 1 or 0)]
        local slot = g .. i
        view.rows[i] = row
        ui.show(slot, row ~= nil)
        if row then
            local full = not players and row.openings == 0
            ui.portrait(slot .. "Icon", row)
            ui.show(slot .. "Title", not players)
            ui.show(slot .. "Name", not players)
            ui.show(slot .. "Size", not players)
            ui.show(slot .. "Need", not players)
            ui.show(slot .. "Player", players)
            ui.show(slot .. "Roles", players)
            ui.show(slot .. "Activities", players)
            if players then
                paw_player(slot, row)
            else
                ui.text(slot .. "Title", ui.activity(row.activity), full and ui.dim or ui.ink)
                ui.text(slot .. "Name", ui.fit(slot .. "Name", row.name, 125), full and ui.dim or ui.muted)
                ui.text(slot .. "Size", row.size .. "/6", full and ui.dim or ui.gold)
                ui.text(
                    slot .. "Need",
                    full and "Full" or ui.needs(row.needs, row.openings),
                    full and ui.dim or row.match and ui.green or ui.ink
                )
            end
            ui.show(slot .. "Action", not full)
            ui.action(
                slot .. "Action",
                row.mine and "You" or "Whisper",
                full or row.stale or row.mine,
                row.name .. "/" .. (row.activity or "player") .. "/" .. (row.id or "")
            )
        end
    end
end

local function paw_review()
    local F = PartyAd.finder
    local selected = PartyAd.saved.finder_activities
    local activity = view.focus
    local plan = activity and F.review(activity) or nil
    view.plan = plan
    if view.confirm and (not plan or not plan.ready or view.confirm.signature ~= plan.signature) then
        view.confirm = nil
    end
    local members = plan and plan.members or {}
    ui.text(p .. "Heading", activity and ui.activity(activity) or "Choose an activity", ui.gold)
    ui.text(p .. "Count", #members > 0 and #members .. " possible" or "", ui.green)
    local note
    if not activity or not selected[activity] then
        note = "Check this activity to include it."
    elseif not plan then
        note = "List yourself to see a suggested lineup."
    elseif plan.ready then
        note = "Confirm to lead as "
            .. lead_roles[plan.own_role]
            .. ". You start at 1/6.\nYou invite the other five from Discovered."
    elseif plan.reason then
        note = plan.reason
    else
        note = "Still needed: " .. ui.needs(plan.missing)
    end
    ui.text(p .. "Note", note, ui.ink)
    for i = 1, 6 do
        local row = members[i]
        local slot = p .. i
        ui.show(slot, row ~= nil)
        if row then
            local role = plan.roles[row.name] or row.role
            ui.portrait(slot .. "Icon", row)
            local mine = row.name == string.match(tostring(GameData.Player.name or ""), "^[^^]*")
            ui.text(slot .. "Name", ui.fit(slot .. "Name", row.name, 167), mine and ui.gold or ui.ink)
            ui.text(slot .. "Role", ui.roles[role] or "?", ui.role_color(role))
            local offered = ""
            if mine then
                offered = "You"
            elseif row.roles and #row.roles == 3 then
                offered = "Any role"
            elseif row.roles and #row.roles == 2 then
                local other = row.roles:gsub(role, "")
                offered = "Also " .. ui.roles[other]
            end
            ui.text(slot .. "Offered", offered, ui.muted)
        end
    end
end

local function paw_setup()
    local s = view.setup
    local live = PartyAd.finder.status().mode ~= "idle"
    -- A manual channel leave or slash command can change Finder while
    -- Settings is open. Saving unrelated preferences must not undo it.
    if s.saved_enabled ~= PartyAd.saved.use_finder then
        s.saved_enabled, s.enabled = PartyAd.saved.use_finder, PartyAd.saved.use_finder
    end
    local off = not s.enabled and ENABLE_HINT
    local quiet = off or (s.chat ~= "all" and "Set Chat to All to receive these notices.")
    ui.text(a .. "Heading", "Availability", off and ui.dim or ui.gold)
    ui.text(a .. "Info", "How long should a new listing last?", off and ui.dim or ui.ink)
    for i, value in ipairs(durations) do
        ui.show(a .. "Selected" .. i, s.enabled and s.minutes == value)
        ui.action(a .. "Duration" .. i, paw_duration(value), off, nil, s.minutes == value and ui.gold or ui.blue)
    end
    ui.text(a .. "Minutes", s.minutes .. " minutes", off and ui.dim or ui.gold)
    ui.action(a .. "Less", "-5 min", off or s.minutes <= 5)
    ui.action(a .. "More", "+5 min", off or s.minutes >= 240)
    ui.action(a .. "Chat", "Chat: " .. chat_labels[s.chat], off)
    ui.action(a .. "Reminder", "Reminder: " .. (s.reminder == 0 and "Off" or s.reminder .. " min"), quiet)
    ui.show(a .. "Reset", live)
    ui.show(a .. "ResetLabel", live)
    ui.show(a .. "Future", not live)
    ui.text(a .. "Future", "Applies to your next listing.", off and ui.dim or ui.muted)
    ui.checkbox(a .. "Reset", s.reset, off)
    ui.checkbox(a .. "LauncherToggle", s.launcher)
    ui.checkbox(a .. "FinderToggle", s.enabled)
    ui.checkbox(a .. "Notify", s.alerts, quiet)
    ui.text(
        f .. "SetupNotice",
        off and (live and "Saving will stop your listing." or "Party notes and LFG ads still work.")
            or "Only you see reminders.",
        not s.enabled and live and ui.gold or ui.muted
    )
end

-- Separate the clock-only path from structural and player-triggered updates.
function W.DrawFinder(time_only)
    local F = PartyAd.finder
    local s = F.status()
    if time_only then
        paw_tick(s)
        return
    end
    local setting = view.setup ~= nil
    local leading = s.mode == "leading"
    local idle = s.mode == "idle"
    local channel = PartyAd.get_finder_channel_state()
    local reason = ui.connection()
    view.off = channel.enabled == false
    view.unavailable = view.off and ui.finder_off_hint or reason
    if view.unavailable then
        view.lineup, view.players, view.plan, view.confirm = false, false, nil, nil
    end
    local status = idle and "Browsing" or leading and (s.full and "Full" or "Recruiting") or "Looking"
    if reason then
        status = view.off and "Finder off" or "Offline"
    elseif s.pending then
        status = "Listing..."
    elseif not idle and not s.confirmed then
        status = "Unconfirmed"
    end
    ui.text(f .. "Status", status, reason and ui.gold or ui.green)
    ui.show(f .. "More", not setting)
    ui.show(f .. "Less", not setting)
    ui.show(f .. "Stop", not idle or setting)
    ui.show(f .. "Browse", not setting and (view.lineup or idle))
    ui.show(f .. "Players", not setting and channel.state ~= "failed")
    ui.show(f .. "OpenSettings", not setting and view.off)
    ui.show(f .. "Hint", not setting)
    ui.show(f .. "SetupNotice", setting)
    ui.show(f .. "Retry", not setting and channel.state == "failed")
    ui.show(g, not setting and not view.lineup)
    ui.show(p, not setting and view.lineup)
    ui.show(a, setting)
    local count, first = paw_selection()
    local roles = PartyAd.saved.finder_roles or ""
    local activities = F.activities()
    if not view.focus then
        view.focus = first
    end
    ui.text(f .. "RoleTitle", "Roles", reason and ui.dim or ui.gold)
    ui.text(f .. "ActTitle", "Activities", reason and ui.dim or ui.gold)
    ui.text(f .. "Count", count .. " selected", reason and ui.dim or ui.muted)
    local locked = view.unavailable or setting or leading
    for _, role in ipairs(role_order) do
        local key = f .. "Role" .. role
        ui.checkbox(key, roles:find(role, 1, true) ~= nil, locked)
    end
    for i = 1, 9 do
        local item = activities[i]
        local key = f .. "Activity" .. i
        ui.show(key .. "Check", item ~= nil)
        ui.show(key .. "Name", item ~= nil)
        if item then
            local on = PartyAd.saved.finder_activities[item.key] == true
            ui.checkbox(key .. "Check", on, locked)
            local focused = not setting and view.lineup and item.key == view.focus
            ui.action(
                key .. "Name",
                item.text,
                view.unavailable or setting,
                nil,
                focused and ui.gold or on and ui.ink or ui.muted
            )
            ui.show(key .. "Marker", focused)
        else
            ui.show(key .. "Marker", false)
        end
    end
    if setting then
        paw_setup()
        ui.action(f .. "Start", "Save settings", false, "setup")
        ui.action(f .. "Stop", "Cancel", false, "setup")
        return
    end
    if view.lineup then
        paw_review()
    else
        paw_groups()
    end
    paw_tick(s)
    local hint = reason or s.reason
    if not hint or hint == "" then
        if leading then
            hint = s.full and "Full. Finder reopens vacancies." or "Manage your listing in Recruit."
        elseif view.confirm then
            hint = "Replace your solo listing and lead this group?"
        elseif view.players then
            hint = "All activities. Hover a player for the full list."
        elseif idle then
            hint = "Find Group lists you for the checked runs."
        else
            hint = "You stay listed when you close this window."
        end
    end
    ui.text(f .. "Hint", hint, reason and ui.gold or ui.muted)
    local plan = view.plan
    local valid = count > 0 and roles ~= ""
    local blocked = not leading and (reason ~= nil or s.pending or not valid)
    local label = "Find Group"
    if leading then
        label = "View my party"
    elseif not idle then
        if not view.lineup then
            label = "View lineup"
        else
            label = view.confirm and "Confirm and lead" or "Start this group"
            blocked = blocked
                or not plan
                or not plan.ready
                or not s.confirmed
                or not PartyAd.saved.finder_activities[view.focus]
        end
    end
    ui.action(
        f .. "Start",
        label,
        not leading and view.unavailable or blocked,
        s.mode .. "/" .. label .. "/" .. (view.focus or "")
    )
    ui.action(f .. "Stop", leading and "Delist group" or "Stop Looking", false, s.mode)
    ui.action(f .. "Browse", view.lineup and "Browse groups" or "View lineup", view.unavailable)
    ui.action(f .. "Players", view.players and "Browse groups" or "All players", view.unavailable, view.players)
end

-- Build page controls only on first use.
local function paw_build_setup()
    ui.make(f, "Setup", "Panel", 427, 99, 434, 433, true)
    ui.label(f, "SetupNotice", 29, 557, 378, "", ui.muted, ui.small, "leftcenter")
    ui.label(a, "Heading", 12, 5, 406, "Availability", ui.gold, ui.heading, "left", 31)
    ui.label(a, "Info", 12, 40, 413, "How long should a new listing last?", ui.ink)
    for i, value in ipairs(durations) do
        local x, y = 12 + ((i - 1) % 4) * 103, 70 + math.floor((i - 1) / 4) * 35
        local minutes = value
        ui.fill(a, "Selected" .. i, x, y, 100, 32, 46, 57, 72)
        ui.link(a, "Duration" .. i, x, y + 5, 100, paw_duration(value), function()
            view.setup.minutes = minutes
            paw_setup()
        end)
    end
    local function step(delta)
        view.setup.minutes = math.min(240, math.max(5, view.setup.minutes + delta))
        paw_setup()
    end
    ui.link(a, "Less", 10, 188, 100, "-5 min", function()
        step(-5)
    end)
    ui.label(a, "Minutes", 112, 185, 211, "", ui.gold, ui.heading, "center", 31)
    ui.link(a, "More", 318, 188, 100, "+5 min", function()
        step(5)
    end)
    ui.make(a, "Separator", "HorizontalResizeImage_DefaultSeparatorMiddle", 10, 219, 415, 8)
    local function toggle(field)
        return function()
            view.setup[field] = not view.setup[field]
            paw_setup()
        end
    end
    ui.label(a, "Future", 15, 236, 390, "Applies to your next listing.", ui.muted, ui.small)
    ui.check(
        a,
        "Reset",
        15,
        235,
        389,
        "Also reset the current timer",
        toggle("reset"),
        "Apply this duration to your current listing."
    )
    ui.link(a, "Chat", 6, 273, 188, "", function()
        view.setup.chat = ({ all = "basic", basic = "off", off = "all" })[view.setup.chat]
        paw_setup()
    end, "Choose private notices. No public chat posts.")
    ui.link(a, "Reminder", 200, 273, 223, "", function()
        view.setup.reminder = ({ [0] = 15, [15] = 30, [30] = 60, [60] = 0 })[view.setup.reminder]
        paw_setup()
    end, "Choose the interval between private reminders.")
    ui.check(
        a,
        "Notify",
        15,
        313,
        394,
        "Tell me when I could lead",
        toggle("alerts"),
        "Show a private notice when six players fit."
    )
    ui.check(
        a,
        "LauncherToggle",
        15,
        353,
        394,
        "Show movable PartyAd icon",
        toggle("launcher"),
        "Click the icon to open PartyAd. Drag it to move it.\nIf you hide it, use /partyad finder to open Settings."
    )
    ui.check(
        a,
        "FinderToggle",
        15,
        393,
        397,
        "Enable Finder",
        toggle("enabled"),
        "Finder uses one chat slot for PartyAdFinder. Members can see who joined.\nTurning it off stops your listing. Party notes and public LFG ads still work."
    )
end

local function paw_build_groups()
    ui.make(f, "Group", "Panel", 427, 99, 434, 388, true)
    ui.label(g, "Heading", 14, 5, 155, "Groups", ui.gold, ui.heading, "left", 31)
    ui.label(g, "Totals", 187, 8, 232, "", ui.muted, ui.font, "right")
    ui.label(g, "Empty", 13, 99, 405, "", ui.muted, ui.font, "center", 98)
    local function turn(delta)
        view.page = view.page + delta
        W.DrawFinder()
    end
    ui.link(g, "Prev", 172, 3, 68, "Prev", function()
        turn(-1)
    end)
    ui.label(g, "Page", 241, 3, 108, "", ui.ink, ui.small, "center")
    ui.link(g, "Next", 350, 3, 70, "Next", function()
        turn(1)
    end)
    for i = 1, PAGE_SIZE do
        local index = i
        local slot = ui.make(g, tostring(i), "Panel", 9, 44 + (i - 1) * 69, 416, 65, true)
        ui.fill(slot, "Bg", 0, 0, 416, 65, 27, 30, 36)
        ui.image(slot, "Icon", 10, 15, 32)
        ui.label(slot, "Title", 52, 8, 212, "", ui.ink, ui.font, "leftcenter")
        ui.label(slot, "Player", 52, 8, 142, "", ui.ink, ui.font, "leftcenter")
        ui.label(slot, "Roles", 197, 8, 120, "", ui.ink, ui.small, "leftcenter")
        ui.label(slot, "Activities", 52, 35, 290, "", ui.muted, ui.small, "leftcenter")
        ui.label(slot, "Name", 52, 35, 125, "", ui.muted, ui.small, "leftcenter")
        ui.label(slot, "Need", 182, 35, 160, "", ui.ink, ui.small, "leftcenter")
        ui.label(slot, "Size", 269, 8, 53, "", ui.gold, ui.font, "center")
        ui.label(slot, "Age", 346, 35, 65, "", ui.muted, ui.small, "center")
        local hit = ui.make(slot, "Detail", "Button_Default", 0, 0, 321, 65, true)
        ui.bind(hit, nil, function()
            local row = view.rows[index]
            if not row then
                return
            end
            if view.players then
                return ui.row_info(row)
            end
            return ui.row_info(row)
                .. "\n"
                .. ui.activity(row.activity)
                .. "  /  "
                .. (row.openings == 0 and "Full. Vacancies reopen automatically." or "Needs " .. ui.needs(row.needs))
        end)
        ui.bind(slot .. "Age", nil, "Time since the latest update, including renewals.")
        ui.link(slot, "Action", 321, 8, 95, "Whisper", function()
            local row = view.rows[index]
            if row and not row.mine and (view.players or row.openings > 0) and not row.stale then
                ui.report(PartyAd.finder.whisper(row))
            end
        end, function()
            local row = view.rows[index]
            if row and row.mine then
                return "Your Finder listing."
            end
            return "Open a whisper."
        end)
    end
end

local function paw_build_lineup()
    ui.make(f, "Lineup", "Panel", 427, 99, 434, 388, true)
    ui.label(p, "Heading", 13, 5, 291, "", ui.gold, ui.heading, "left", 32)
    ui.label(p, "Count", 299, 8, 119, "", ui.green, ui.font, "right")
    ui.label(p, "Note", 13, 45, 405, "", ui.muted, ui.small, "left", 48)
    ui.bind(p .. "Count", nil, "Players who could fill these roles. Invitations are manual.")
    for i = 1, 6 do
        local index = i
        local slot = ui.make(p, tostring(i), "Panel", 10, 94 + (i - 1) * 49, 416, 45, true)
        ui.fill(slot, "Bg", 0, 0, 416, 45, 28, 32, 38)
        ui.image(slot, "Icon", 8, 7, 31)
        ui.label(slot, "Name", 44, 10, 169, "", ui.ink, ui.font, "leftcenter")
        ui.label(slot, "Role", 216, 10, 68, "", ui.ink, ui.font, "leftcenter")
        ui.label(slot, "Offered", 286, 10, 122, "", ui.muted, ui.small, "rightcenter")
        ui.bind(slot, nil, function()
            local row = view.plan and view.plan.members and view.plan.members[index]
            return ui.row_info(row)
        end)
    end
end

function W.OpenFinder()
    view.setup, view.focus, view.confirm, view.plan = nil, nil, nil, nil
    view.lineup, view.players, view.page = false, false, 1
    if view.built then
        return
    end
    ui.fill(f, "Base", 7, 24, W.default_width - 14, W.default_height - 39, 14, 15, 19)
    ui.make(f, "Edge", "FullResizeImage_DefaultFrame", 0, 25, W.default_width, W.default_height - 25)
    ui.make(f, "Title", "TitleBar_Default", 0, 0, W.default_width, 36)
    ui.text(f .. "TitleText", "PartyAd " .. PartyAd.VERSION, ui.gold)
    ui.bind(ui.make(f, "Close", "Button_DefaultWindowClose", W.default_width - 37, 0, 37, 37, true), W.Hide)
    ui.header(
        f,
        W.default_width,
        "Recruit",
        W.Show,
        paw_toggle_setup,
        "Finder settings, duration, reminders and launcher."
    )
    local player = GameData.Player
    local career = player.careerLine or (type(player.career) == "table" and player.career.line) or player.career
    ui.image(f, "PlayerIcon", 24, 47, 30)
    ui.portrait(f .. "PlayerIcon", { career_line = tonumber(career) })
    local name = string.match(tostring(player.name or ""), "^[^^]*")
    local label = f .. "Player"
    ui.label(f, "Player", 61, 53, 221, "", ui.ink, ui.font, "leftcenter")
    ui.text(label, ui.fit(label, name, 218))
    ui.label(f, "Status", 288, 53, 218, "", ui.green, ui.font, "center")
    ui.label(f, "Time", 647, 53, 128, "", ui.ink, ui.font, "center")
    ui.bind(f .. "Time", nil, "Set the default listing duration in Settings. Use +5 min or -5 min to adjust it.")
    ui.link(f, "Less", 558, 53, 86, "-5 min", function()
        W.AdjustTime(-5)
    end)
    ui.link(f, "More", 775, 53, 84, "+5 min", function()
        W.AdjustTime(5)
    end)
    ui.fill(f, "Divider", 418, 103, 1, 419, 69, 76, 86)
    ui.label(f, "RoleTitle", 30, 104, 278, "Roles", ui.gold, ui.heading, "left", 31)
    for i, role in ipairs(role_order) do
        local key = role
        ui.check(f, "Role" .. role, 28 + (i - 1) * 130, 137, 120, ui.roles[role], function()
            paw_change(key)
        end, "Offer this role. The first role you check is your preference.", ui.role_color(role))
    end
    ui.make(f, "Divider2", "HorizontalResizeImage_DefaultSeparatorMiddle", 26, 171, 372, 8)
    ui.label(f, "ActTitle", 30, 188, 188, "Activities", ui.gold, ui.heading, "left", 32)
    ui.label(f, "Count", 293, 191, 105, "", ui.muted, ui.small, "right")
    ui.bind(f .. "Count", nil, "Checked activities are included in your listing.")
    for i = 1, 9 do
        local index, key, y = i, "Activity" .. i, 223 + (i - 1) * 34
        local box = ui.make(f, key .. "Check", "Button_DefaultCheckBox", 30, y, 22, 22, true)
        ButtonSetStayDownFlag(box, true)
        ui.bind(box, function()
            paw_change(nil, index)
        end, "Include this activity in your listing.")
        local name_label = ui.label(f, key .. "Name", 67, y + 1, 304)
        ui.bind(name_label, function()
            paw_view(index)
        end, "View the lineup without changing your selection.")
        ui.label(f, key .. "Marker", 371, y - 3, 23, ">", ui.gold, ui.font, "center")
    end
    paw_build_groups()
    paw_build_lineup()
    paw_build_setup()
    ui.link(f, "OpenSettings", 534, 262, 220, "Open Settings", W.ShowFinderSettings, ui.finder_off_hint)
    ui.label(f, "Hint", 439, 494, 412, "", ui.muted, ui.small, "left", 43)
    ui.link(
        f,
        "Players",
        20,
        557,
        178,
        "All players",
        paw_toggle_players,
        "Switch between all Finder volunteers and groups."
    )
    ui.link(
        f,
        "Browse",
        208,
        557,
        185,
        "View lineup",
        paw_toggle_groups,
        "Switch between groups and a suggested lineup."
    )
    ui.link(f, "Retry", 30, 557, 120, "Retry", function()
        ui.report(PartyAd.finder.retry())
    end, "Try to connect again.")
    ui.link(f, "Stop", 415, 557, 195, "Stop Looking", paw_stop, function()
        return view.setup and "Discard these changes." or "Withdraw your listing. Stay in your party."
    end)
    ui.button(f, "Start", 617, 547, 233, "Find Group", paw_primary, function()
        if view.setup then
            return "Save these Finder settings."
        end
        local mode = PartyAd.finder.status().mode
        if mode == "idle" then
            return "List your checked activities and roles."
        end
        if mode == "leading" then
            return "Manage your group in Recruit players."
        end
        if not view.lineup then
            return "See who could join you for one activity."
        end
        return "Confirm and lead replaces your solo listing with a group listing.\nUse Invite in Recruit players to invite each player."
    end)
    view.built = true
end
