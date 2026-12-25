-- Finder: one shortlist and one active listing shared by Finder, Recruit and Compact view.
-- Build the directory, settings and suggested lineup once, on first use.
local W = PartyAdWindow
local ui = W.ui
local f = ui.finder
local g, p = f .. "Group", f .. "Lineup"
local PAGE_SIZE = 5
local WHO_LABEL = "Who's LFG"
local SUGGESTED = "Suggested group"
local view = { page = 1, pages = 1, rows = {}, count = 0 }
local role_order = { "T", "H", "D" }
local lead_roles = { T = "a tank", H = "a healer", D = "DPS" }

-- Use activity keys because the two factions have different dungeon lists.
local activity_hints = {
    dng_dragonback_pass = "Tier 1 dungeon. Pick up the three boss quests in Ekrund for the Protector's set.",
    dng_altdorf_sewers = "Order dungeon in Altdorf. The five boss quests reward Keeper's gear.",
    dng_sacellum = "Destruction dungeon in the Inevitable City. The five boss quests reward Keeper's gear.",
    dng_silver_falls_pass = "Tier 3 Order dungeon. Bosses and their quests reward Oathkeeper gear.",
    dng_blood_river_canyon = "Tier 3 Destruction dungeon. Bosses and their quests reward Oathkeeper gear.",
    q_beastlord = "Pick up Beastlord hunts at Tier 4 warcamps. Kill enemy players, then hunt down the boss.",
    dng_gunbad = "Complete the boss quests for Redeye gear. You can also spend Redeye Relics at the entrance.",
    dng_sigmar_crypts = "Order's city dungeon for Sentinel gear. Pick up the boss quests before you start.",
    dng_bilerot_burrows = "Destruction's city dungeon for Sentinel gear. Pick up the boss quests before you start.",
    dng_hunters_vale = "The Vale-Walker quests require both dungeon bosses and enemy player kills.",
    dng_bastion_stair = "Bosses drop Bloodlord gear. The cloak and ring come from quests.",
    dng_lost_vale = "Boss quests offer three versions of Darkpromise gear. Broken pieces can be repaired into any version.",
    pq_mayhem = "Farm Tier 3 public quests for Mayhem gear.",
    pq_ruin = "Farm Tier 4 public quests for Ruin gear.",
}

-- Time and presentation.
function ui.activity_hint(key)
    local description = activity_hints[key]
    if description then return { ui.activity(key), description, colors = { ui.gold, ui.ink } } end
end

function W.DurationLabel(minutes)
    if minutes < 60 then
        return minutes .. " min"
    end
    return math.floor(minutes / 60) .. "h" .. (minutes % 60 > 0 and " " .. (minutes % 60) .. "m" or "")
end

-- The icon and the visible view share one formatted clock value.
local last_stamp, last_label
function W.TimeLabel(status)
    local sec = math.max(0, math.floor(status.remaining or 0))
    local stamp = status.mode == "idle" and -PartyAd.saved.finder_minutes or sec >= 3600 and -math.ceil(sec / 60) or sec
    if stamp ~= last_stamp then
        last_stamp = stamp
        last_label = stamp < 0 and W.DurationLabel(-stamp) or string.format("%d:%02d", math.floor(sec / 60), sec % 60)
    end
    return last_label
end

local function paw_tick(s)
    local idle = s.mode == "idle"
    local seconds = idle and PartyAd.saved.finder_minutes * 60 or s.remaining or 0
    local reason = view.unavailable
    ui.text(f .. "Time", W.TimeLabel(s), reason and ui.dim or seconds <= 300 and ui.gold or ui.ink)
    ui.timer_actions(f, seconds, reason)
    if not W.settings_draft and not view.lineup then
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

-- Keep unapproved edits out of saved preferences, party suggestions and renewals.
local function paw_picks()
    return view.edit or PartyAd.saved
end

local function paw_same_picks(roles, choices, other_roles, other)
    if roles ~= other_roles then
        return false
    end
    for _, item in ipairs(PartyAd.finder.activities()) do
        if (choices[item.key] == true) ~= (other[item.key] == true) then
            return false
        end
    end
    return true
end

local function paw_selection()
    local count, first = 0, nil
    local choices = paw_picks().finder_activities
    for _, item in ipairs(PartyAd.finder.activities()) do
        if choices[item.key] then
            count = count + 1
            first = first or item.key
        end
    end
    return count, first
end

local function paw_edit_choices(roles, choices)
    local F, saved = PartyAd.finder, PartyAd.saved
    view.confirm = nil
    if F.status().mode == "seeking" then
        view.lineup, view.plan = false, nil
        if paw_same_picks(roles, choices, saved.finder_roles, saved.finder_activities) then
            view.edit = nil
        else
            view.edit = { finder_roles = roles, finder_activities = choices }
        end
    else
        if not next(choices) then
            view.focus, view.lineup, view.scope = nil, false, nil
        end
        ui.report(F.set_choices(roles, choices))
    end
    W.DrawFinder()
end

-- Move only the chosen role. Preserve the order of the other offers.
local function paw_prefer(role)
    if not role or W.settings_draft or W.experience_draft or view.unavailable or PartyAd.finder.status().mode == "leading" then
        return
    end
    local picks = paw_picks()
    local roles = picks.finder_roles
    local pos = roles:find(role, 1, true)
    if pos and pos > 1 then
        paw_edit_choices(role .. roles:gsub(role, ""), picks.finder_activities)
    end
end

function W.OnPreferRole()
    W.ClearWidgetTip()
    paw_prefer(SystemData.ActiveWindow.name:match("Role([THD])"))
end

local function paw_toggle_all()
    -- One settings update and one scheduled offer for the entire catalogue.
    local choices = {}
    if not view.all_selected then
        for _, item in ipairs(PartyAd.finder.activities()) do
            choices[item.key] = true
        end
    end
    paw_edit_choices(paw_picks().finder_roles, choices)
end

local function paw_change(role, index)
    local F = PartyAd.finder
    if W.settings_draft or W.experience_draft or F.status().mode == "leading" then
        return
    end
    local picks = paw_picks()
    local roles = picks.finder_roles or ""
    local choices = {}
    for key, selected in pairs(picks.finder_activities) do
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
    paw_edit_choices(roles, choices)
end

-- A lobby choice adds to the shortlist. Reopening an existing choice
-- must never uncheck it or replace an unapplied draft.
function W.HasFinderDraft()
    return W.ad_message_draft ~= nil
        or W.FinderShowing() and (view.edit ~= nil or W.experience_draft ~= nil or W.settings_draft ~= nil)
end

function W.ShowFinderActivity(index)
    local item = PartyAd.finder.activities()[index]
    if not item or W.HasFinderDraft() then return end
    W.ShowFinder()
    if view.unavailable or PartyAd.finder.status().mode == "leading" then return end
    view.players, view.lineup, view.scope, view.page = false, false, nil, 1
    view.focus, view.confirm, view.plan = item.key, nil, nil
    if PartyAd.saved.finder_activities[item.key] then
        W.DrawFinder()
    else
        paw_change(nil, index)
    end
end

local function paw_view(index)
    local F = PartyAd.finder
    local item = F.activities()[index]
    if not item or W.settings_draft or view.unavailable then
        return
    end
    local selected = PartyAd.saved.finder_activities[item.key]
    local volunteers = F.activity_counts()[item.key]
    if not selected and not volunteers then
        return
    end
    -- An unchecked run is a read-only list of volunteers, never a proposal
    -- that assumes the local player intends to join.
    if view.edit or not selected or (volunteers and F.status().mode ~= "seeking") then
        view.scope, view.players, view.lineup = item.key, true, false
    else
        view.focus, view.scope, view.players, view.lineup = item.key, nil, false, true
    end
    view.page = 1
    view.confirm = nil
    W.DrawFinder()
end

local function paw_suggestion_hint()
    if not view.focus then
        return "Choose an activity to see a suggested group."
    end
    local activity = ui.activity(view.focus)
    if PartyAd.finder.status().mode == "idle" then
        return "List yourself for " .. activity .. " to see a suggested group."
    end
    return "See who could form a group with you for " .. activity .. "."
end

local function paw_toggle_groups()
    view.confirm = nil
    view.players = false
    view.lineup = not view.scope and not view.lineup
    view.scope, view.page = nil, 1
    if view.lineup and not PartyAd.saved.finder_activities[view.focus] then
        local _, key = paw_selection()
        view.focus = key
    end
    W.DrawFinder()
end

local function paw_toggle_players()
    view.confirm = nil
    view.lineup, view.players, view.page = false, view.scope ~= nil or not view.players, 1
    view.scope = nil
    W.DrawFinder()
end

-- Picks are replaced as a unit. Incoming listings and clocks don't rebuild the ad.
local ad = {}
local function paw_draw_ad()
    local F, picks = PartyAd.finder, paw_picks()
    local roles, choices = picks.finder_roles, picks.finder_activities
    local draft = W.experience_draft
    local levels = draft and draft.levels or PartyAd.saved.finder_experience
    local revision = draft and draft.revision
    local player = GameData.Player
    local career = type(player.career) == "table" and player.career.line or player.career or player.careerLine
    if ad.roles ~= roles or ad.choices ~= choices or ad.level ~= player.level or ad.career ~= career
        or ad.levels ~= levels or ad.revision ~= revision then
        ad.roles, ad.choices, ad.level, ad.career = roles, choices, player.level, career
        ad.levels, ad.revision = levels, revision
        ad.text = F.solo_ad(roles, choices, levels)
    end
    local reason = view.unavailable
        or (F.status().mode == "leading" and "Advertise your group in Recruit players.")
        or (not F.solo() and "You're already in a group.")
        or (not ad.text and "Choose a role and an activity.")
    local blocked = reason or ((view.edit or draft) and "Apply or cancel your changes first.")
        or (not PartyAd.get_finder_channel_state().has_lfg and PartyAd.LFG_CHANNEL_REQUIRED_NOTE)
    ui.text(f .. "AdPreview", reason or ad.text, reason and ui.muted or ui.ink)
    ui.action(f .. "Advertise", "Advertise in LFG", blocked, ad.text)
    if not blocked then return ad.text end
end

local function paw_advertise()
    if W.settings_draft or not W.FinderShowing() then return end
    local shown = ad.text
    if shown and paw_draw_ad() == shown and not PartyAd.advertise_lfg(shown) then
        PartyAd.finder_channel.check_membership()
        paw_draw_ad()
    end
end

-- Explicit actions. A different role assignment invalidates the first click.
local function paw_primary()
    if W.settings_draft then
        W.SaveSettings()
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
    if W.experience_draft then
        local experience, picks = W.experience_draft, paw_picks()
        W.experience_draft = nil
        if status.mode == experience.mode and (view.edit or experience.revision > 0) then
            ui.report(F.set_choices(picks.finder_roles, picks.finder_activities, experience.levels))
            view.edit = nil
        end
    elseif view.edit then
        local draft = view.edit
        view.edit = nil
        if status.mode == "seeking" then
            ui.report(F.set_choices(draft.finder_roles, draft.finder_activities))
        end
    elseif status.mode == "idle" then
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
    if W.settings_draft then
        W.CancelSettings()
        return
    end
    view.confirm = nil
    if W.experience_draft then
        W.experience_draft = nil
    elseif view.edit then
        view.edit, view.focus = nil, nil
    else
        PartyAd.finder.stop()
    end
    W.DrawFinder()
end

-- Centre two-line rows and make room for a third line only when needed.
local extra_line = {}
local function paw_align_group(slot, minimum)
    if extra_line[slot] == minimum then return end
    extra_line[slot] = minimum
    local top, bottom = minimum and 0 or 9, minimum and 21 or 35
    local function move(key, x, y)
        WindowClearAnchors(slot .. key)
        WindowAddAnchor(slot .. key, "topleft", slot, "topleft", x, y)
    end
    move("Title", 52, top)
    move("Size", 269, top)
    move("Action", 321, top)
    move("Name", 52, bottom)
    move("Need", 167, bottom)
    move("Age", 346, bottom)
end

-- Use the same five slots for both lists. A confirmed listing gets a
-- non-interactive first row so the player can check what others see.
local function paw_player(slot, row)
    local roles = #row.roles == 3 and "Any role" or ui.role_text(row.roles)
    ui.text(slot .. "Player", ui.fit(slot .. "Player", row.name, 140), row.mine and ui.gold or ui.ink)
    ui.text(slot .. "Roles", roles, #row.roles == 1 and ui.role_color(row.roles) or ui.ink)
    local activity = view.scope and ui.activity(view.scope) or ui.activities(row)
    local level = view.scope and row.experience and row.experience[view.scope]
    if level then activity = activity .. " / " .. PartyAd.experience.level[level] end
    ui.text(slot .. "Activities", ui.fit(slot .. "Activities", activity, 286), ui.muted)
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
    local rows = players and PartyAd.finder.players(view.scope) or PartyAd.finder.groups()
    local mine = not view.scope and ui.personal(not players)
    local total = #rows + (mine and 1 or 0)
    ui.text(g .. "Heading", view.scope and WHO_LABEL or players and "All players" or "Groups", ui.gold)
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
        local full = mine and mine.size == 6 and 1 or 0
        local paused = mine and mine.size < 6 and mine.openings == 0 and 1 or 0
        for i = 1, #rows do
            if rows[i].size == 6 then
                full = full + 1
            elseif rows[i].openings == 0 then
                paused = paused + 1
            end
        end
        local open = total - full - paused
        ui.text(
            g .. "Totals",
            paused > 0 and open .. " open / " .. paused .. " idle / " .. full .. " full"
                or open .. " open  /  " .. full .. " full"
        )
    end
    local start = (view.page - 1) * PAGE_SIZE
    local visible = math.min(PAGE_SIZE, total - start)
    view.count = visible
    ui.show(g .. "Empty", visible == 0)
    if visible == 0 then
        ui.text(
            g .. "Empty",
            view.scope and "Nobody is looking for this activity right now."
                or players and "No players looking yet."
                or "Listening for group listings..."
        )
    end
    for i = 1, PAGE_SIZE do
        local idx = start + i
        local row = mine and idx == 1 and mine or rows[idx - (mine and 1 or 0)]
        local slot = g .. i
        view.rows[i] = row
        ui.show(slot, row ~= nil)
        if row then
            local inactive = not players and row.openings == 0
            ui.portrait(slot .. "Icon", row)
            ui.show(slot .. "Title", not players)
            ui.show(slot .. "Name", not players)
            ui.show(slot .. "Size", not players)
            ui.show(slot .. "Need", not players)
            local minimum = not players and PartyAd.experience.requirements(row.needs) or ""
            paw_align_group(slot, minimum ~= "")
            ui.show(slot .. "Minimum", minimum ~= "")
            if minimum ~= "" then ui.text(slot .. "Minimum", minimum, inactive and ui.dim or ui.gold) end
            ui.show(slot .. "Player", players)
            ui.show(slot .. "Roles", players)
            ui.show(slot .. "Activities", players)
            if players then
                paw_player(slot, row)
            else
                local label = ui.activity(row.activity)
                if row.needs.carry then
                    local prefix = row.needs.anything and "Anything - " or "Carry - "
                    label = ui.fit(slot .. "Title", prefix .. label, 211)
                end
                ui.text(slot .. "Title", label, inactive and ui.dim or row.needs.carry and ui.gold or ui.ink)
                ui.text(
                    slot .. "Name",
                    ui.fit(slot .. "Name", row.name, 111),
                    row.mine and ui.gold or inactive and ui.dim or ui.muted
                )
                ui.text(slot .. "Size", row.size .. "/6", inactive and ui.dim or ui.gold)
                ui.text(
                    slot .. "Need",
                    inactive and (row.size == 6 and "Full" or "Not recruiting") or ui.needs(row.needs, row.openings),
                    inactive and ui.dim or row.match and ui.green or ui.ink
                )
            end
            ui.show(slot .. "Action", not inactive or row.mine == true)
            ui.action(slot .. "Action", row.mine and "You" or "Whisper", inactive or row.stale or row.mine, row)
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
        note = "List yourself to see who could join you."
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
            elseif role == "C" then
                offered = "Any role"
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

-- Separate the clock-only path from structural and player-triggered updates.
function W.DrawFinder(time_only)
    local F = PartyAd.finder
    local s = F.status()
    if time_only then
        if not W.settings_draft then
            paw_tick(s)
        end
        return
    end
    local setting = W.settings_draft ~= nil
    ui.member_count(f)
    local leading = s.mode == "leading"
    local idle = s.mode == "idle"
    local channel = PartyAd.get_finder_channel_state()
    local reason = ui.connection()
    view.off = channel.enabled == false
    view.unavailable = view.off and ui.finder_off_hint or reason
    if setting or view.unavailable or (W.experience_draft and W.experience_draft.mode ~= s.mode) then
        W.experience_draft = nil
    end
    local experience = W.experience_draft
    if s.mode ~= "seeking" or view.unavailable then
        view.edit = nil
    end
    if view.unavailable then
        view.lineup, view.players, view.plan, view.confirm, view.scope = false, false, nil, nil, nil
    elseif not view.edit and view.scope and s.mode == "seeking" and PartyAd.saved.finder_activities[view.scope] then
        view.focus, view.scope, view.players, view.lineup = view.scope, nil, false, true
    end
    local live = s.mode == "seeking" and s.confirmed and s.own
    local picks = paw_picks()
    local choices, roles = picks.finder_activities, picks.finder_roles or ""
    local editing = view.edit and not setting
    local updating = live and not view.edit and not paw_same_picks(roles, choices, live.roles, live.selected)
    local status = idle and "Browsing"
        or leading and (s.full and "Full" or s.paused and "Not recruiting" or "Recruiting")
        or "Looking"
    if reason then
        status = view.off and "Finder off" or "Offline"
    elseif s.updating then
        status = "Updating..."
    elseif s.pending then
        status = "Listing..."
    elseif not idle and not s.confirmed then
        status = "Unconfirmed"
    elseif updating then
        status = "Updating..."
    elseif editing then
        status = "Editing listing"
    end
    ui.text(f .. "Status", status, (reason or editing or updating) and ui.gold or ui.green)
    ui.show(f .. "More", not setting)
    ui.show(f .. "Less", not setting)
    ui.show(f .. "Stop", not idle or setting or experience ~= nil)
    ui.show(f .. "Browse", not setting and (view.lineup or idle))
    ui.show(f .. "Players", not setting and channel.state ~= "failed")
    ui.show(f .. "OpenSettings", not setting and view.off)
    ui.show(f .. "Hint", not setting)
    ui.show(f .. "SetupNotice", setting)
    ui.show(f .. "Retry", not setting and channel.state == "failed")
    ui.show(g, not setting and not view.lineup)
    ui.show(p, not setting and view.lineup)
    W.SetSettingsVisible(setting)
    W.DrawExperience()
    if setting then
        view.confirm = nil
        W.DrawSettings()
        ui.action(f .. "Stop", "Cancel", false, "setup")
        return
    end
    local count, first = paw_selection()
    if leading and not choices[s.activity] then
        count = count + 1
    end
    local activities = F.activities()
    if not view.focus then
        view.focus = first
    end
    ui.text(f .. "RoleTitle", "Roles", reason and ui.dim or ui.gold)
    ui.text(f .. "ActTitle", "Activities", reason and ui.dim or ui.gold)
    ui.text(f .. "FarmTitle", "Public quests", reason and ui.dim or ui.gold)
    ui.text(f .. "Count", "(" .. count .. ")", reason and ui.dim or ui.muted)
    local locked = view.unavailable
        or (leading and "You are recruiting. Change your group's activity in Recruit players.")
        or (experience and "Apply or cancel your experience changes first.")
    for _, key in ipairs({ "ActTitle", "Count", "Experience", "SelectAll", "FarmLine", "FarmTitle" }) do
        ui.show(f .. key, not experience)
    end
    ui.action(f .. "Experience", "Experience...", locked or (count == 0 and "Select an activity first.")
        or (roles == "" and view.edit and "Select a role first."))
    local multiple = #roles > 1 and not locked
    local counts = not view.unavailable and F.activity_counts()
    view.all_selected = count > 0 and count == #activities
    local bulk = view.all_selected and "Clear all" or "Select all"
    ui.action(f .. "SelectAll", bulk, locked or #activities == 0, bulk)
    for _, role in ipairs(role_order) do
        local key = f .. "Role" .. role
        local pos = roles:find(role, 1, true)
        ui.show(key .. "Tile", multiple)
        ui.show(key .. "Live", live and live.roles:find(role, 1, true) ~= nil or false)
        ui.checkbox(key, pos ~= nil, locked)
        ui.show(key .. "Star", multiple and pos ~= nil)
        if multiple and pos then
            ui.preference_star(key .. "Star", pos == 1)
        end
    end
    for i = 1, F.activity_slots do
        local item = not experience and activities[i] or nil
        local key = f .. "Activity" .. i
        ui.show(key .. "Check", item ~= nil)
        ui.show(key .. "Name", item ~= nil)
        local group_run = item and leading and s.activity == item.key
        local on = item ~= nil and (choices[item.key] == true or group_run == true)
        ui.show(key .. "Live", (group_run and s.confirmed) or (item and live and live.selected[item.key]) or false)
        local show_who = item ~= nil and ((on and not locked and not editing) or (counts and counts[item.key] ~= nil))
        ui.show(key .. "Lineup", show_who)
        if item then
            ui.checkbox(key .. "Check", on, view.unavailable or leading)
            local focused = item.key == view.scope or (view.lineup and item.key == view.focus)
            ui.action(
                key .. "Name",
                item.text,
                view.unavailable or leading,
                item.key,
                focused and ui.gold or on and ui.ink or ui.muted
            )
            if show_who then
                ui.action(key .. "Lineup", WHO_LABEL, false, item.key, focused and ui.gold or ui.blue)
            end
        end
    end
    if view.lineup then
        paw_review()
    else
        paw_groups()
    end
    paw_tick(s)
    paw_draw_ad()
    local valid = count > 0 and roles ~= ""
    ui.action(
        f .. "Players",
        view.players and not view.scope and "Browse groups" or "All players",
        view.unavailable,
        view.scope or view.players
    )
    if experience then
        ui.show(f .. "Browse", false)
        ui.text(f .. "Hint", view.edit and "Apply updates your activities, roles and experience."
            or "Experience is optional and saved per activity.", ui.muted)
        ui.action(f .. "Start", "Apply", false, experience)
        ui.action(f .. "Stop", "Cancel", false, experience)
        return
    end
    if editing then
        local prompt = live and "Green shows your live listing. Apply to update it." or "Apply to update your listing."
        if not valid then
            prompt = count == 0 and "No activities selected. Stop looking?" or "No roles selected. Stop looking?"
        elseif live and multiple and roles:sub(1, 1) ~= live.roles:sub(1, 1) then
            prompt = "Change preference from "
                .. ui.roles[live.roles:sub(1, 1)]
                .. " to "
                .. ui.roles[roles:sub(1, 1)]
                .. "?"
        end
        ui.text(f .. "Hint", prompt, ui.gold)
        ui.action(f .. "Start", valid and "Apply" or "Confirm stop", false, view.edit)
        ui.action(f .. "Stop", "Cancel", false, view.edit)
        return
    end
    local hint = reason or s.reason
    if not hint or hint == "" then
        if view.scope then
            local activity = ui.activity(view.scope)
            hint = (leading or PartyAd.saved.finder_activities[view.scope])
                    and "Players looking for " .. activity .. "."
                or "Check " .. activity .. " to include it in your listing."
        elseif leading then
            hint = s.full and "Full. Finder reopens vacancies." or "Manage your listing in Recruit."
        elseif view.confirm then
            hint = "Replace your solo listing and lead this group?"
        elseif view.players then
            hint = "All activities. Hover a player for the full list."
        elseif idle then
            hint = valid and "Click 'List me in Finder' to show up as LFG." or "Choose a role and an activity."
        else
            hint = "You stay listed when you close this window."
        end
    end
    ui.text(f .. "Hint", hint, reason and ui.gold or ui.muted)
    local plan = view.plan
    local blocked = not leading
        and (
            reason
            or (s.pending and "Waiting for Finder to confirm your listing.")
            or (not valid and "Choose at least one role and one activity.")
        )
    local label = "List me in Finder"
    if leading then
        label = "View my party"
    elseif view.scope and idle and not PartyAd.saved.finder_activities[view.scope] then
        blocked = "Check this activity before listing for it."
    elseif not idle then
        if not view.lineup then
            label = view.scope and "Browse groups" or SUGGESTED
        else
            label = view.confirm and "Confirm and lead" or "Start this group"
            blocked = blocked
                or (not plan and "Choose an activity to see who is looking.")
                or (not plan.ready and (plan.reason or "You still need players for this group."))
                or (not s.confirmed and "Wait for Finder to confirm your listing.")
                or (not PartyAd.saved.finder_activities[view.focus] and "List yourself for this activity first.")
        end
    end
    ui.action(
        f .. "Start",
        label,
        not leading and view.unavailable or blocked,
        s.mode .. "/" .. label .. "/" .. (view.focus or "")
    )
    ui.action(f .. "Stop", leading and "Stop recruiting" or "Stop Looking", false, s.mode)
    ui.action(f .. "Browse", (view.lineup or view.scope) and "Browse groups" or SUGGESTED, view.unavailable)
end

-- Build page controls only on first use.
local function paw_build_groups()
    ui.make(f, "Group", "Panel", 427, 99, 434, 384, true)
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
        local slot = ui.make(g, tostring(i), "Panel", 9, 39 + (i - 1) * 70, 416, 65, true)
        ui.fill(slot, "Bg", 0, 0, 416, 65, 27, 30, 36)
        ui.image(slot, "Icon", 10, 16, 32)
        extra_line[slot] = false
        ui.label(slot, "Title", 52, 9, 212, "", ui.ink, ui.font, "leftcenter")
        ui.label(slot, "Player", 52, 9, 142, "", ui.ink, ui.font, "leftcenter")
        ui.label(slot, "Roles", 197, 9, 120, "", ui.ink, ui.small, "leftcenter")
        ui.label(slot, "Activities", 52, 35, 290, "", ui.muted, ui.small, "leftcenter")
        ui.label(slot, "Name", 52, 35, 111, "", ui.muted, ui.small, "leftcenter")
        ui.label(slot, "Need", 167, 35, 175, "", ui.ink, ui.small, "leftcenter")
        ui.label(slot, "Minimum", 52, 42, 355, "", ui.gold, ui.small, "leftcenter", 23)
        ui.label(slot, "Size", 269, 9, 53, "", ui.gold, ui.font, "center")
        ui.label(slot, "Age", 346, 35, 65, "", ui.muted, ui.small, "center")
        local hit = ui.make(slot, "Detail", "Button_Default", 0, 0, 321, 65, true)
        ui.bind(hit, nil, function()
            local row = view.rows[index]
            if not row then
                return
            end
            return ui.row_info(row, false, not view.players)
        end)
        ui.bind(slot .. "Age", nil, "Time since the last Finder update. Listings refresh automatically.")
        ui.link(slot, "Action", 321, 9, 95, "Whisper", function()
            local row = view.rows[index]
            if row and not row.mine and (view.players or row.openings > 0) and not row.stale then
                ui.report(PartyAd.finder.whisper(row))
            end
        end, function()
            local row = view.rows[index]
            if row and row.mine then
                return row.activity and "Your group listing." or "Your Finder listing."
            end
            return view.players and "Whisper this player." or "Whisper the group leader."
        end)
    end
end

local function paw_build_lineup()
    ui.make(f, "Lineup", "Panel", 427, 99, 434, 384, true)
    ui.label(p, "Heading", 13, 5, 291, "", ui.gold, ui.heading, "left", 32)
    ui.label(p, "Count", 299, 8, 119, "", ui.green, ui.font, "right")
    ui.label(p, "Note", 13, 45, 405, "", ui.muted, ui.small, "left", 48)
    ui.bind(p .. "Count", nil, "Players who could form a group with you. Nobody has been invited.")
    for i = 1, 6 do
        local index = i
        local slot = ui.make(p, tostring(i), "Panel", 10, 93 + (i - 1) * 49, 416, 45, true)
        ui.fill(slot, "Bg", 0, 0, 416, 45, 28, 32, 38)
        ui.image(slot, "Icon", 8, 7, 31)
        ui.label(slot, "Name", 44, 9, 169, "", ui.ink, ui.font, "leftcenter")
        ui.label(slot, "Role", 216, 9, 86, "", ui.ink, ui.font, "leftcenter")
        ui.label(slot, "Offered", 304, 9, 104, "", ui.muted, ui.small, "rightcenter")
        ui.bind(slot, nil, function()
            local row = view.plan and view.plan.members and view.plan.members[index]
            return ui.row_info(row)
        end)
    end
end

function W.OpenFinder()
    W.experience_draft = nil
    view.scope, view.edit = nil, nil
    W.settings_draft, view.focus, view.confirm, view.plan = nil, nil, nil, nil
    view.lineup, view.players, view.page = false, false, 1
    if view.built then
        return
    end
    ui.full_frame(f)
    ui.make(f, "Title", "TitleBar_Default", 0, 0, W.default_width, 36)
    ui.text(f .. "TitleText", "PartyAd " .. PartyAd.VERSION, ui.gold)
    ui.bind(
        ui.make(f, "Close", "Button_DefaultWindowClose", W.default_width - 37, 0, 37, 37, true),
        W.Hide,
        ui.close_hint
    )
    ui.header(f, W.default_width)
    local player = GameData.Player
    local career = player.careerLine or (type(player.career) == "table" and player.career.line) or player.career
    ui.image(f, "PlayerIcon", 24, 47, 30)
    ui.portrait(f .. "PlayerIcon", { career_line = tonumber(career) })
    ui.bind(f .. "PlayerIcon", nil, string.match(tostring(player.name or ""), "^[^^]*"))
    ui.label(f, "Status", 484, 53, 138, "", ui.green, ui.small, "center")
    ui.label(f, "Time", 699, 53, 84, "", ui.ink, ui.small, "center")
    ui.bind(f .. "Time", nil, "How long Finder lists you. Set the default in Settings.")
    ui.link(f, "Less", 623, 53, 76, "-5 min", function()
        W.AdjustTime(-5)
    end, ui.less_hint)
    ui.link(f, "More", 783, 53, 77, "+5 min", function()
        W.AdjustTime(5)
    end, ui.more_hint)
    ui.fill(f, "Divider", 418, 103, 1, 410, 69, 76, 86)
    ui.label(f, "RoleTitle", 61, 51, 55, "Roles", ui.gold, ui.font, "leftcenter")
    ui.bind(f .. "RoleTitle", nil, "Tick the roles you can play. Right-click a checked role to star it.")
    for i, role in ipairs(role_order) do
        local key, letter, x = "Role" .. role, role, 116 + (i - 1) * 122
        ui.fill(f, key .. "Tile", x, 48, 119, 30, 27, 30, 36)
        ui.fill(f, key .. "Live", x, 48, 119, 30, 26, 55, 45)
        ui.check(f, key, x + 4, 52, 88, ui.roles[role], function()
            paw_change(letter)
        end, "Right-click a checked role to make it your first choice.", ui.role_color(role))
        local star = ui.make(f, key .. "Star", "ActionButtonGroup_Default_IconTemplate", x + 92, 50, 24, 26, true)
        DynamicImageSetTexture(star, "EA_HUD_01", 0, 0)
        -- The icon template defaults to 64x64, larger than the star's atlas slice.
        DynamicImageSetTextureDimensions(star, 28, 30)
        WindowRegisterCoreEventHandler(f .. key, "OnRButtonUp", "PartyAdWindow.OnPreferRole")
        WindowRegisterCoreEventHandler(f .. key .. "Label", "OnRButtonUp", "PartyAdWindow.OnPreferRole")
        WindowRegisterCoreEventHandler(star, "OnRButtonUp", "PartyAdWindow.OnPreferRole")
        ui.bind(star, function()
            paw_prefer(letter)
        end, function()
            if paw_picks().finder_roles:sub(1, 1) == letter then
                return ui.roles[letter] .. " is your preferred role."
            end
            return "Prefer " .. ui.roles[letter] .. " as your first choice."
        end, false, f .. key)
    end
    ui.label(f, "ActTitle", 30, 104, 103, "Activities", ui.gold, ui.heading, "left", 32)
    ui.label(f, "Count", 136, 103, 37, "", ui.muted, ui.small, "leftcenter")
    ui.link(f, "Experience", 174, 102, 126, "Experience...", function()
        view.confirm = nil
        W.OpenExperience(paw_picks())
    end, "Set your experience for the selected activities.")
    ui.link(f, "SelectAll", 301, 102, 97, "Select all", paw_toggle_all, function()
        return view.all_selected and "Clear all activities." or "Select all activities."
    end)
    ui.make(f, "FarmLine", "HorizontalResizeImage_DefaultSeparatorMiddle", 26, 411, 372, 8)
    ui.label(f, "FarmTitle", 30, 424, 346, "Public quests", ui.gold, ui.heading, "left", 31)
    for i = 1, PartyAd.finder.activity_slots do
        local index, key, y = i, "Activity" .. i, 139 + (i - 1) * 30 + (i >= 10 and 46 or 0)
        ui.fill(f, key .. "Live", 24, y - 3, 372, 28, 26, 55, 45)
        local box = ui.make(f, key .. "Check", "Button_DefaultCheckBox", 30, y, 22, 22, true)
        ButtonSetStayDownFlag(box, true)
        local function toggle()
            paw_change(nil, index)
        end
        local function hint()
            local item = PartyAd.finder.activities()[index]
            if item then return ui.activity_hint(item.key) end
        end
        ui.bind(box, toggle, hint)
        ui.bind(ui.label(f, key .. "Name", 60, y + 1, 208), toggle, hint, true, box)
        ui.link(f, key .. "Lineup", 270, y - 3, 128, WHO_LABEL, function()
            paw_view(index)
        end, "Shows characters listed for this activity.", ui.small)
    end
    paw_build_groups()
    paw_build_lineup()
    W.BuildSettings()
    ui.link(f, "OpenSettings", 534, 262, 220, "Open Settings", W.ShowSettings, ui.finder_off_hint)
    ui.label(f, "Hint", 439, 488, 412, "", ui.muted, ui.small, "left", 38)
    local ad_y = ui.ad_panel(f)
    local title = ui.label(f, "AdTitle", 29, ad_y + 8, 385, "Public LFG advertisement preview", ui.gold)
    local hint_x = 39 + math.min(LabelGetTextDimensions(title), 385)
    ui.label(f, "AdHint", hint_x, ad_y + 9, 165, "(chat only)", ui.muted, ui.small)
    ui.label(f, "AdPreview", 29, ad_y + 34, 570, "", ui.ink, ui.small, "left", 54)
    ui.button(f, "Advertise", 617, ad_y + 24, 233, "Advertise in LFG", paw_advertise, function()
        if PartyAd.finder.status().mode == "idle" then
            return "Post once in LFG. To sign up, click 'List me in Finder'."
        end
        return "Post once in LFG."
    end)
    ui.link(f, "Players", 20, W.footer_y + 18, 178, "All players", paw_toggle_players, function()
        return view.players and not view.scope and "Show groups listed in Finder."
            or "List everyone currently looking for a group in Finder."
    end)
    ui.link(f, "Browse", 208, W.footer_y + 18, 185, SUGGESTED, paw_toggle_groups, function()
        return (view.lineup or view.scope) and "Show listed groups again." or paw_suggestion_hint()
    end)
    ui.link(f, "Retry", 30, W.footer_y + 18, 120, "Retry", function()
        ui.report(PartyAd.finder.retry())
    end, "Rejoin the Finder channel.")
    ui.link(f, "Stop", 415, W.footer_y + 18, 195, "Stop Looking", paw_stop, function()
        if W.settings_draft then
            return "Discard unsaved settings."
        end
        if W.experience_draft then return "Discard experience changes." end
        if view.edit then
            return "Discard your edits."
        end
        return ui.stop_hint()
    end)
    ui.button(f, "Start", 617, W.footer_y + 8, 233, "List me in Finder", paw_primary, function()
        if W.settings_draft then
            return "Save pending changes."
        end
        if W.experience_draft then return "Save your experience for the selected activities." end
        if view.edit then
            if view.edit.finder_roles == "" or not next(view.edit.finder_activities) then
                return "Remove your solo listing for every activity."
            end
            return "Update your Finder listing."
        end
        local mode = PartyAd.finder.status().mode
        if mode == "idle" then
            return "Lists you as LFG for your selected activities."
        end
        if mode == "leading" then
            return "Open Recruit players."
        end
        if view.scope then
            return "Show recruiting groups."
        end
        if not view.lineup then
            return paw_suggestion_hint()
        end
        if not view.confirm then
            return "Review the suggested group."
        end
        return "Replace your solo listing with a group listing."
    end)
    view.built = true
end
