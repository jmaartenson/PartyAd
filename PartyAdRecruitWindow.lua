-- Recruit panel extensions. Finder offers and public chat leads share one
-- visible list. Ordinary PartyAd notes and ads stay independently available.
local W = PartyAdWindow
local ui = W.ui
local b = W.name
local PAGE_SIZE, CHAT_SIZE = 5, 3
local state = { page = 1, pages = 1, rows = {}, count = 0 }
local counters = { "Tank", "Healer", "Dps", "Carry" }
-- The same colours mark roles in the party, Discovered and Finder.
local role_style = {
    Tank   = { icon = 22724, tint = { 22, 30, 42 }, edge = { 78, 126, 174 } },
    Healer = { icon = 22706, tint = { 20, 33, 30 }, edge = { 79, 150, 112 } },
    Dps    = { icon = 22657, tint = { 36, 26, 27 }, edge = { 181, 95, 74 } },
    Carry  = { icon = 49,    tint = { 37, 33, 26 }, edge = { 194, 149, 74 } },
}
local paw_refresh_assignments

-- Actions are bound to a visible candidate and revalidated by Finder.
local function paw_whisper_only(row)
    return not row.match or not state.can_invite
end

local function paw_contact(index)
    local row = state.rows[index]
    if not row or row.mine or row.stale or row.pending then
        return
    end
    local F = PartyAd.finder
    if paw_whisper_only(row) then
        ui.report(F.whisper(row))
    else
        ui.report(F.invite(row, row.role))
    end
    W.RefreshDiscovered()
end

local function paw_invite_row()
    local index = tonumber(SystemData.ActiveWindow.name:match("Person(%d+)Action$"))
    return index and state.rows[index]
end
function W.OnInviteWhisperDown()
    state.right_click = paw_invite_row()
end
function W.OnInviteWhisper()
    local row = state.right_click
    state.right_click = nil
    if row and row == paw_invite_row() and not row.mine and not row.stale then
        ui.report(PartyAd.finder.whisper(row))
    end
end

local function paw_turn_page(dir)
    state.page = math.max(1, math.min(state.pages, state.page + dir))
    W.RefreshDiscovered()
end

-- WAR-64 ordinary labels can render chat link markup literally. Keep the
-- player and rank as separate controls, with only trusted data in the action.
local function paw_entry(index)
    if state.chat_only then
        return PartyAd.get_lfg_candidates()[W.chat_offset + index]
    end
end
function W.OnChatPlayerMenu(flags, x, y)
    local index = tonumber(SystemData.ActiveWindow.name:match("Discovered(%d+)Label$"))
    local row = index and paw_entry(index)
    if row then
        W.OnHyperLinkRButtonUp(ui.wide("PLAYER:" .. row.name), flags, x, y)
    end
end
local function paw_chat_row(index, y)
    local function history()
        return W.CandidateHistory(paw_entry(index))
    end
    local name = ui.label(b, "Discovered" .. index .. "Label", 476, y + 3, 204, "", ui.blue, ui.font, "leftcenter")
    ui.bind(name, function()
        local row = paw_entry(index)
        if row then
            W.OnHyperLinkLButtonUp(ui.wide("PLAYER:" .. row.name), 0, 0, 0)
        end
    end, history, true)
    WindowRegisterCoreEventHandler(name, "OnRButtonUp", "PartyAdWindow.OnChatPlayerMenu")
    local rank = ui.label(b, "Rank" .. index .. "Label", 684, y + 3, 156, "", ui.blue, ui.small, "rightcenter")
    ui.bind(rank, function()
        local row = paw_entry(index)
        if row and row.enrich_source == "autoband" and row.detail_link_data then
            W.OnHyperLinkLButtonUp(ui.wide(row.detail_link_data), 0, 0, 0)
        end
    end, history, true)
    ui.image(b, "MessageIcon" .. index, 445, y + 4, 22)
    ui.bind(
        ui.label(b, "Candidate" .. index .. "Label", 445, y + 30, 397, "", ui.ink, ui.small, "left", 40),
        nil,
        history
    )
end
-- Show party shares the candidate pane. Create its six rows only on first use.
local roster = b .. "Roster"
local role_choices = { "auto", "tank", "healer", "dps", "carry" }
local function paw_role_menu(index)
    local row = W.roster_rows and W.roster_rows[index]
    local menu = EA_Window_ContextMenu
    if not row or not menu or not menu.CreateContextMenu or not menu.AddMenuItem or not menu.Finalize then
        return
    end
    local key = row.key
    menu.CreateContextMenu(roster .. index .. "Assigned")
    for _, choice in ipairs(role_choices) do
        local role = choice
        if role ~= "carry" or PartyAd.finder.party.can_assign_carry(key) then
            local text = ui.roles[PartyAd.finder.protocol.letter[role]] or "Auto"
            menu.AddMenuItem(ui.wide(text), function()
                if W.roster_rows then
                    PartyAd.finder.party.set_role(key, role)
                end
            end, role == (row.assigned or "auto"), true)
        end
    end
    menu.Finalize()
end

local function paw_build_roster()
    state.roster = {}
    ui.make(b, "Roster", "Panel", 437, 141, 412, 257, true)
    ui.label(roster, "PlayerHead", 6, 5, 183, "Player", ui.muted, ui.small, "leftcenter")
    ui.label(roster, "DetectedHead", 190, 5, 110, "Detected", ui.muted, ui.small, "center")
    ui.label(roster, "AssignedHead", 300, 5, 112, "Assigned", ui.muted, ui.small, "center")
    ui.bind(roster .. "DetectedHead", nil, "The role PartyAd detects for each player.")
    ui.bind(roster .. "AssignedHead", nil, "Choose a role for this party. Auto uses the detected role.")
    for i = 1, PartyAd.PARTY_SIZE do
        local index = i
        local slot = ui.make(roster, tostring(i), "Panel", 0, 30 + (i - 1) * 38, 412, 36, true)
        local shade = i % 2 == 1 and 25 or 18
        ui.fill(slot, "Shade", 0, 0, 412, 36, shade, shade + 3, shade + 8)
        local icon_x, icon_y = 6, 4
        ui.image(slot, "Icon", icon_x, icon_y, 28)
        -- Both scoreboard glyphs occupy only the top left of a 32px texture.
        local badge = ui.image(slot, "AltSpec", icon_x, icon_y, 32)
        WindowSetLayer(badge, Window.Layers.SECONDARY)
        local name = ui.label(slot, "Name", 45, 5, 145, "", ui.ink, ui.font, "leftcenter")
        ui.bind(name, nil, function()
            local row = state.roster[index]
            return row and row.name
        end)
        ui.label(slot, "Detected", 190, 5, 110, "", ui.ink, ui.font, "center")
        ui.link(slot, "Assigned", 300, 5, 112, "Auto", function()
            paw_role_menu(index)
        end, "Change this player's role for this party.")
    end
end

-- Use the scoreboard's melee/ranged badge over the real career icon.
local function paw_dps_badge(row, role)
    if role ~= "dps" or not row.career_line then
        return
    end
    local base = PartyAd.get_role_from_career_line(row.career_line)
    if not base or base == "dps" then
        return
    end
    local cl, kind = GameData.CareerLine, row.archtype
    if kind ~= 2 and kind ~= 3 then
        local melee = base == "tank" or row.career_line == cl.WARRIOR_PRIEST or row.career_line == cl.DISCIPLE
        kind = melee and 2 or 3
    end
    local icons = RoRGroupScoreboard and RoRGroupScoreboard.ArchTypeIcons
    return icons and icons[kind] or (kind == 2 and 106 or 157)
end

local function paw_refresh_roster()
    local lock = PartyAd.finder.party.role_lock()
    local letter = PartyAd.finder.protocol.letter
    local manual = PartyAd.finder_manual_targets
    for i = 1, PartyAd.PARTY_SIZE do
        local slot, row = roster .. i, W.roster_rows[i]
        ui.show(slot, row ~= nil)
        if row then
            local assigned = row.assigned
            if manual then
                for _, member in ipairs(manual.members) do
                    if member.key == row.key then
                        assigned = member.role
                    end
                end
            end
            local detected = letter[row.detected]
            local badge = paw_dps_badge(row, assigned or row.detected)
            ui.portrait(slot .. "Icon", row)
            ui.show(slot .. "AltSpec", badge ~= nil)
            if badge then
                ui.set_icon(slot .. "AltSpec", badge, 32)
            end
            ui.text(slot .. "Name", ui.fit(slot .. "Name", row.name, 144), row.mine and ui.gold or ui.ink)
            ui.text(slot .. "Detected", ui.roles[detected] or "Unknown", ui.role_color(detected))
            local label = assigned and ui.roles[letter[assigned]]
                or (PartyAd.saved.use_detected_roles_for_needs and "Auto" or "-")
            ui.action(slot .. "Assigned", label, lock, row.key, assigned and ui.gold or ui.blue)
        end
    end
end

local function paw_toggle_party()
    if W.roster_rows then
        W.roster_rows = nil
    else
        if not state.roster then
            paw_build_roster()
        end
        W.roster_rows = state.roster
        local missing, counts = PartyAd.get_missing_counts(W.roster_rows)
        W.RefreshCounts(missing, counts)
        W.RefreshPreview(missing)
    end
    W.RefreshDiscovered()
end

-- Candidate list and chat history.
local function paw_discovered_rows()
    ui.label(b, "Discovered", 441, 109, 147, "Discovered", ui.gold, ui.heading, "leftcenter", 30)
    ui.bind(b .. "Discovered", nil, function()
        if W.roster_rows then
            return "Current party members and their roles."
        end
        if state.chat_only then
            return "Messages found in LFG and General chat."
        end
        return "Players looking for a group, with your selected activity first."
    end)
    ui.link(b, "ShowParty", 589, 111, 132, "Show party", paw_toggle_party, function()
        return W.roster_rows and "Show players looking for a group." or "View party members and their roles."
    end)
    ui.link(b, "History", 722, 111, 128, "Show chat", function()
        W.roster_rows = nil
        state.chat_only = not state.chat_only
        state.page = 1
        W.RefreshDiscovered()
    end, function()
        return state.chat_only and "Return to the list of players." or "Read messages found in LFG and General chat."
    end)
    local clear = ui.label(b, "ClearLabel", 615, 112, 74, "clear", { 170, 170, 170 }, ui.small, "center")
    ui.bind(clear, W.OnClearLfgCandidates)
    WindowRegisterCoreEventHandler(clear, "OnMouseOver", "PartyAdWindow.OnMouseOverLfgClearLabel")
    WindowRegisterCoreEventHandler(clear, "OnMouseOverEnd", "PartyAdWindow.OnMouseOverEndLfgClearLabel")
    for i = 1, CHAT_SIZE do
        local y = 171 + (i - 1) * 75
        ui.fill(b, "MessageBg" .. i, 437, y, 412, 72, 25, 28, 34)
        paw_chat_row(i, y)
    end
    ui.label(b, "Sources", 442, 146, 204, "", ui.muted, ui.small)
    ui.bind(b .. "Sources", nil, "Finder players pick their roles. PartyAd estimates roles from chat.")
    ui.link(b, "Prev", 647, 143, 69, "Prev", function()
        paw_turn_page(-1)
    end)
    ui.label(b, "Page", 717, 146, 61, "", ui.ink, ui.small, "center")
    ui.link(b, "Next", 779, 143, 70, "Next", function()
        paw_turn_page(1)
    end)
    ui.label(b, "Empty", 444, 206, 394, "", ui.muted, ui.font, "center", 84)
    for i = 1, PAGE_SIZE do
        local index, y = i, 171 + (i - 1) * 45
        local prefix = "Person" .. i
        local shade = i % 2 == 1 and 25 or 18
        ui.fill(b, prefix .. "Shade", 437, y, 412, 43, shade, shade + 3, shade + 8)
        ui.image(b, prefix .. "Icon", 444, y + 6, 30)
        local baseline = y + 8
        ui.label(b, prefix .. "Name", 484, baseline, 134, "", ui.ink, ui.font, "leftcenter")
        ui.label(b, prefix .. "Experience", 484, y + 22, 134, "", ui.gold, ui.small, "leftcenter", 20)
        ui.label(b, prefix .. "Role", 623, baseline, 83, "", ui.ink, ui.font, "leftcenter")
        ui.label(b, prefix .. "Age", 707, baseline, 50, "", ui.muted, ui.small, "center")
        local hit = ui.make(b, prefix .. "Detail", "Button_Default", 437, y, 270, 43, true)
        ui.bind(hit, nil, function()
            return ui.row_info(state.rows[index], true)
        end)
        ui.bind(b .. prefix .. "Age", nil, "Time since the last Finder update or chat message.")
        local link = ui.link(b, prefix .. "Action", 757, baseline, 91, "", function()
            paw_contact(index)
        end, function()
            local row = state.rows[index]
            if row and row.mine then
                return ui.row_info(row)
            end
            if not row or row.stale then
                return "Waiting for a fresh listing."
            end
            if row.pending then
                return "Waiting for the player to join."
            end
            if paw_whisper_only(row) then
                return "Whisper this player."
            end
            return "Send a party invite.\nRight-click to whisper."
        end)
        WindowRegisterCoreEventHandler(link, "OnRButtonDown", "PartyAdWindow.OnInviteWhisperDown")
        WindowRegisterCoreEventHandler(link, "OnRButtonUp", "PartyAdWindow.OnInviteWhisper")
    end
end

-- Only age labels can change on an ordinary clock tick.
function W.RefreshCandidateTimes()
    for i = 1, state.count do
        ui.text(b .. "Person" .. i .. "Age", ui.age(state.rows[i]))
    end
end

local parts = { "Shade", "Name", "Experience", "Role", "Icon", "Age", "Action", "Detail" }
local two_lines = {}
local function paw_experience(slot, row, purpose)
    local level = row.experience and row.experience[purpose]
    local stacked = level ~= nil
    if (two_lines[slot] or false) ~= stacked then
        two_lines[slot] = stacked
        WindowClearAnchors(slot .. "Name")
        WindowAddAnchor(slot .. "Name", "topleft", slot .. "Shade", "topleft", 47, stacked and 0 or 8)
    end
    ui.text(slot .. "Experience", level and PartyAd.experience.level[level] or "")
end
local function paw_messages(chat)
    local has_rows = chat and #chat > 0
    ui.show(b .. "ClearLabel", has_rows == true)
    W.chat_offset = chat and (state.page - 1) * CHAT_SIZE or 0
    for i = 1, CHAT_SIZE do
        local entry = chat and chat[W.chat_offset + i]
        local line, player = b .. "Candidate" .. i .. "Label", b .. "Discovered" .. i .. "Label"
        local color = entry and entry.in_party and ui.dim or ui.ink
        ui.show(line, entry ~= nil)
        ui.show(player, entry ~= nil)
        local rank, icon = b .. "Rank" .. i .. "Label", b .. "MessageIcon" .. i
        ui.show(rank, entry ~= nil)
        ui.show(icon, entry ~= nil)
        ui.show(b .. "MessageBg" .. i, entry ~= nil)
        if entry then
            local clean = W.PlainChat(PartyAd.build_lfg_candidate_chat_line(entry))
            local channel, msg = clean:match("^([^:]+:)%s*@?[^:]+:%s*(.*)$")
            local detail = entry.detail or ""
            local texture = tonumber(detail:match("^<icon(%d+)>")) or 370
            ui.set_icon(icon, texture, texture >= 20180 and texture <= 20203 and 32 or 64)
            ui.text(line, channel and (channel .. " " .. msg) or clean, color)
            ui.action(player, ui.fit(player, "@" .. entry.name, 201), false, entry.name)
            local linked = entry.enrich_source == "autoband" and entry.detail_link_data
            ui.action(rank, W.PlainChat(detail), not linked, linked or entry.name)
            if entry.in_party then
                ui.text(player, ui.fit(player, "@" .. entry.name, 201), ui.dim)
            end
        else
            ui.text(line, "")
            ui.text(player, "")
            ui.text(rank, "")
        end
    end
end

function W.RefreshDiscovered()
    if not state.built or not W.IsShowing() then
        return
    end
    local use_chat = PartyAd.saved.use_lfg_scan
    if not use_chat then
        state.chat_only = false
    end
    -- Pause only stops the tools. A group can also be listed with both views closed.
    local listing = PartyAd.finder.status()
    local locked
    if not PartyAd.recruit_state and not (listing.mode == "leading" and listing.confirmed) then
        W.roster_rows = nil
        locked = listing.mode == "leading" and "Waiting for Finder to confirm your group."
            or listing.mode == "seeking" and "Stop looking or list your group in Finder first."
            or "Start recruiting to assign party roles."
    end
    local party = W.roster_rows ~= nil
    ui.show(b .. "ShowParty", not state.chat_only)
    ui.action(b .. "ShowParty", party and "Show players" or "Show party", locked)
    ui.show(b .. "History", use_chat == true)
    ui.action(b .. "History", state.chat_only and "Show players" or "Show chat")
    if party and state.showing_party then
        return
    end
    state.showing_party = party
    if state.roster then
        ui.show(roster, party)
    end
    ui.show(b .. "Sources", not party)
    if party then
        ui.text(b .. "Discovered", "Party")
        for _, name in ipairs({ "Empty", "Prev", "Page", "Next" }) do
            ui.show(b .. name, false)
        end
        for i = 1, state.count do
            for _, part in ipairs(parts) do
                ui.show(b .. "Person" .. i .. part, false)
            end
            state.rows[i] = nil
        end
        state.count = 0
        return
    end
    local history = state.chat_only and PartyAd.get_lfg_candidates() or nil
    local all = not history and PartyAd.finder.discovered() or nil
    local mine = not history and ui.personal()
    local offset = mine and 1 or 0
    local listed, chat, displayed = offset, 0, history and #history or #all + offset
    local blocked = ui.connection()
        or listing.mode == "seeking"
        or (listing.mode == "leading" and not listing.confirmed)
    local mode = PartyAd.get_purpose_mode()
    if state.mode ~= mode then
        state.page, state.mode = 1, mode
    end
    for i = 1, all and #all or 0 do
        local row = all[i]
        if row.source == "LFG" then
            chat = chat + 1
        else
            listed = listed + 1
        end
    end
    state.can_invite = listed > offset and not blocked and PartyAd.finder.can_lead()
    state.pages = math.max(1, math.ceil(displayed / (history and CHAT_SIZE or PAGE_SIZE)))
    state.page = math.min(state.page, state.pages)
    local start = (state.page - 1) * PAGE_SIZE + 1
    ui.text(b .. "Discovered", history and "LFG chat" or "Discovered")
    ui.text(
        b .. "Sources",
        history and displayed .. (displayed == 1 and " player" or " players")
            or listed .. " Finder  /  " .. chat .. " chat"
    )
    paw_messages(history)
    local paging = state.pages > 1
    ui.show(b .. "Prev", paging)
    ui.show(b .. "Page", paging)
    ui.show(b .. "Next", paging)
    if paging then
        ui.text(b .. "Page", state.page .. " / " .. state.pages)
        ui.action(b .. "Prev", "Prev", state.page == 1)
        ui.action(b .. "Next", "Next", state.page == state.pages)
    end
    ui.show(b .. "Empty", displayed == 0)
    if displayed == 0 then
        local msg = ui.connection()
        if listing.mode == "leading" and listing.full then
            msg = "Party full. Watching for openings."
        end
        if not msg and not state.supported and not use_chat then
            msg = "Enable Scan LFG chat to find players for this purpose."
        end
        ui.text(b .. "Empty", history and "No captured lines yet." or msg or "No players looking yet.")
    end
    local count = 0
    for i = start, all and math.min(displayed, start + PAGE_SIZE - 1) or 0 do
        local row = i == 1 and mine or all[i - offset]
        count = count + 1
        state.rows[count] = row
        local slot = b .. "Person" .. count
        local verb = row.mine and "You" or row.pending and "Pending" or paw_whisper_only(row) and "Whisper" or "Invite"
        paw_experience(slot, row, mode)
        ui.portrait(slot .. "Icon", row)
        ui.text(
            slot .. "Name",
            ui.fit(slot .. "Name", row.name, 133),
            row.mine and ui.gold or row.stale and ui.dim or ui.ink
        )
        local role = row.mine and #row.roles > 1 and row.roles or ui.roles[row.role] or "?"
        ui.text(slot .. "Role", role, ui.role_color(row.role))
        ui.action(slot .. "Action", verb, row.mine or row.stale or row.pending, row)
    end
    for i = 1, PAGE_SIZE do
        if i > count then
            state.rows[i] = nil
        end
        for _, k in ipairs(parts) do
            ui.show(b .. "Person" .. i .. k, i <= count)
        end
    end
    state.count = count
    W.RefreshCandidateTimes()
end

-- Public actions and Finder publishing are deliberately separate.
local function paw_recruit()
    if PartyAd.finder.status().mode == "leading" then
        PartyAd.finder.stop()
    elseif PartyAd.recruit_state then
        PartyAd.set_recruit_state(nil)
    elseif PartyAd.finder.status().mode == "idle" and PartyAd.get_purpose() ~= "" and PartyAd.finder.can_lead() then
        PartyAd.set_recruit_state("active")
    end
    W.RefreshRecruit()
end

local function paw_list()
    local F = PartyAd.finder
    local s = F.status()
    if s.proposal then
        F.confirm_purpose(s.proposal)
    elseif s.mode == "leading" then
        return
    elseif s.mode ~= "idle" and state.confirm ~= PartyAd.get_purpose_mode() then
        state.confirm = PartyAd.get_purpose_mode()
    else
        local replace = state.confirm ~= nil
        state.confirm = nil
        ui.report(F.list_group(replace))
    end
    W.RefreshRecruit()
end

-- Use the two lines below the role counts for one question at a time.
-- Confirmed members become name links so the leader can correct a choice.
local role_keys = { "T", "H", "D", "C" }
local function paw_assign(letter)
    local entry = state.question
    state.correcting = nil
    if entry then
        PartyAd.finder.party.assign(entry, letter and PartyAd.finder.protocol.role[letter])
    end
end
local function paw_build_assignments()
    ui.image(b, "JoinIcon", 30, 338, 26)
    local name = ui.label(b, "JoinName", 63, 339, 140, "", ui.gold, ui.font, "leftcenter")
    ui.bind(name, nil, function()
        return state.question and state.question.name
    end)
    local offer = ui.label(b, "JoinOffer", 205, 339, 193, "", ui.muted, ui.small, "rightcenter")
    ui.bind(offer, nil, function()
        local roles = state.question and state.question.roles
        return roles and ui.role_hint(roles)
    end)
    for i, letter in ipairs(role_keys) do
        local key = letter
        ui.link(b, "Join" .. key, 24 + (i - 1) * 70, 368, key == "C" and 90 or 70, ui.roles[key], function()
            paw_assign(key)
        end, key == "C" and "Use a spot open to any role." or "Count this player in this role.")
    end
    ui.link(b, "JoinSkip", 324, 368, 74, "Skip", function()
        if state.correcting then
            state.correcting = nil
            paw_refresh_assignments(true)
        else
            paw_assign()
        end
    end, function()
        return state.correcting and "Keep this player's current role." or "Leave your open roles unchanged."
    end)
    for i = 1, 5 do
        local index = i
        ui.link(b, "Counted" .. i, 26 + (i - 1) * 74, 368, 74, "", function()
            state.correcting = state.assigned[index]
            paw_refresh_assignments(true)
        end, function()
            local entry = state.assigned[index]
            if entry and entry.role then
                return entry.name
                    .. "  /  "
                    .. ui.roles[PartyAd.finder.protocol.letter[entry.role]]
                    .. "\nClick to change this role."
            end
        end, ui.small)
    end
    state.assigned = {}
end

paw_refresh_assignments = function(force)
    local m = PartyAd.finder_manual_targets
    if not force and state.manual == m and (not m or state.revision == m.revision) then
        return
    end
    state.manual, state.revision = m, m and m.revision
    if not state.assigned then
        paw_build_assignments()
    end
    local question, count, editing = nil, 0, nil
    if m then
        for _, entry in ipairs(m.members) do
            if entry.role then
                count = count + 1
                state.assigned[count] = entry
                if state.correcting == entry then
                    editing = entry
                end
            elseif not question then
                question = entry
            end
        end
    end
    state.correcting = editing
    question = editing or question
    state.question = question
    local prompt = question ~= nil
    ui.show(b .. "SelfRoleComboBox", not prompt)
    ui.show(b .. "SelfRoleLabel", not prompt)
    -- Leave room below Your role only when the leader can revise manual assignments.
    local counted = count > 0
    if state.counted ~= counted and (state.counted or counted) then
        WindowClearAnchors(b .. "SelfRoleLabel")
        WindowClearAnchors(b .. "SelfRoleComboBox")
        WindowAddAnchor(b .. "SelfRoleLabel", "topleft", b .. "Body", "topleft", 31, counted and 342 or 355)
        WindowAddAnchor(b .. "SelfRoleComboBox", "topleft", b .. "Body", "topleft", 140, counted and 337 or 350)
    end
    state.counted = counted
    ui.show(b .. "JoinIcon", prompt)
    ui.show(b .. "JoinName", prompt)
    ui.show(b .. "JoinOffer", prompt)
    ui.show(b .. "JoinSkip", prompt)
    if prompt then
        ui.portrait(b .. "JoinIcon", question)
        ui.text(b .. "JoinName", ui.fit(b .. "JoinName", question.name, 138))
        local info = "Which spot?"
        if editing then
            info = "Counted as " .. ui.roles[PartyAd.finder.protocol.letter[question.role]]
        elseif question.roles then
            info = (#question.roles > 1 and "Prefers " or "Listed: ") .. ui.roles[question.roles:sub(1, 1)]
        end
        ui.text(b .. "JoinOffer", info)
        ui.action(b .. "JoinSkip", editing and "Back" or "Skip", false, question)
    end
    for _, letter in ipairs(role_keys) do
        local name = b .. "Join" .. letter
        local show = prompt and (m[PartyAd.finder.protocol.role[letter]] or 0) > 0
        ui.show(name, show)
        if show then
            local match = question.roles and question.roles:find(letter, 1, true)
            ui.action(name, ui.roles[letter], false, question, match and ui.gold or ui.blue)
        end
    end
    for i = 1, 5 do
        local name = b .. "Counted" .. i
        ui.show(name, not prompt and i <= count)
        if i > count then
            state.assigned[i] = nil
        elseif not prompt then
            local entry = state.assigned[i]
            ui.action(name, ui.fit(name, entry.name, 71), false, entry)
        end
    end
end

function W.RefreshRecruitCounts(missing, counts)
    if W.roster_rows then
        paw_refresh_roster()
    end
    local protected
    for _, role in ipairs(counters) do
        local key = role:lower()
        local target = PartyAd.saved[PartyAd.target_fields[key]]
        if counts.own_role == key and target == 1 then protected = role end
        ui.text(b .. role .. "CurrentValue", tostring(counts[key] or 0))
        if state.built then
            local n = math.min(missing.spots, missing[key] or 0)
            ui.text(b .. role .. "Need", tostring(n), n > 0 and ui.green or ui.dim)
            ui.text(b .. role .. "Value", tostring(PartyAd.finder_manual_targets and n or target))
        end
    end
    if state.protected ~= protected then
        if state.protected then ButtonSetDisabledFlag(b .. state.protected .. "MinusButton", false) end
        if protected then ButtonSetDisabledFlag(b .. protected .. "MinusButton", true) end
        state.protected = protected
    end
    if not state.built then
        return
    end
    local icon, hint = ui.privacy(missing.spots)
    state.privacy = hint
    local reason = PartyAd.note_action_reason()
    ui.action(b .. "Update", "Update", reason)
    ui.action(b .. "Clear", "Clear", reason)
    ui.set_icon(b .. "Privacy", icon, icon == 370 and 64 or 32)
    ui.text(b .. "Progress", tostring(6 - missing.spots) .. "/6 in party")
    ui.text(b .. "GoalHead", PartyAd.saved.use_detected_roles_for_needs and "Target" or "Request")
end

-- Minimums are saved per purpose. Only enabled choices are advertised.
local M = PartyAd.minimums
local function paw_minimum_changed()
    PartyAd.finder.settings_changed()
    PartyAd.queue_recruit_note()
    W.RefreshAll()
end

local rank_choices = { 1, 9, 16, 20, 25, 30, 32, 35, 40 }
local function paw_minimum_menu(rank)
    local menu = EA_Window_ContextMenu
    if not menu or not menu.CreateContextMenu or not menu.AddMenuItem or not menu.Finalize then return end
    local purpose = PartyAd.get_purpose_mode()
    local current = M.get(purpose)
    local field = rank and "cr" or "ward"
    local enabled = rank and "show_cr" or "show_ward"
    menu.CreateContextMenu(b .. (rank and "MinimumCRValue" or "MinimumWardValue"))
    for i, choice in ipairs(rank and rank_choices or M.wards) do
        local value = rank and choice or i
        menu.AddMenuItem(ui.wide(rank and "CR" .. choice or choice), function()
            if PartyAd.get_purpose_mode() ~= purpose then return end
            local entry = M.get(purpose, true)
            entry[field], entry[enabled] = value, true
            paw_minimum_changed()
        end, current[enabled] and current[field] == value or false, true)
    end
    menu.Finalize()
end

-- The Tome draws a complete ward by layering its fragments in display order.
-- Skip empty fragments. This shows the requested ward, never the player's progress.
local ward_icons = {
    { 23830, 23831 },
    { 23835, 23836, 23837 },
    { 23843, 23842, 23841, 23840, 23844 },
    { 23848, 23847, 23846, 23845, 23849 },
    { 23853, 23852, 23851, 23850, 23854 },
    { 23858, 23857, 23856, 23855, 23859 },
    { 23863, 23862, 23861, 23860, 23864 },
}
local function paw_refresh_minimums(purpose)
    local entry, rank = M.get(purpose)
    local cr, ward = entry.show_cr == true, entry.show_ward == true
    local icons = ward_icons[entry.ward]
    if state.ward_icons ~= icons then
        state.ward_icons = icons
        for i = 1, 5 do
            local slot, id = b .. "MinimumSigil" .. i, icons and icons[i]
            ui.show(slot, id ~= nil)
            if id then ui.set_icon(slot, id) end
        end
    end
    ui.checkbox(b .. "MinimumCR", cr)
    ui.checkbox(b .. "MinimumWard", ward)
    ui.show(b .. "MinimumRankAccent", cr)
    ui.show(b .. "MinimumWardAccent", ward)
    ui.action(b .. "MinimumCRValue", tostring(rank), false, purpose, cr and ui.gold or ui.muted)
    ui.action(b .. "MinimumWardValue", M.wards[entry.ward] or "Choose ward", false, purpose, ward and ui.gold or ui.muted)
    local changed = PartyAd.saved.minimums[purpose] or PartyAd.saved.leader_experience[purpose]
    ui.action(b .. "MinimumReset", "Reset", not changed and "Using the suggested values.", purpose)
    ui.show(b .. "MinimumMinus", rank > 1)
    ui.show(b .. "MinimumPlus", rank < 40)
end

local function paw_build_minimums()
    -- These are HUD slices, not numbered chat icons. Keep input on the controls.
    local function art(key, x, y, w, h, slice, tw, th)
        local image = ui.make(b, "Minimum" .. key, "ActionButtonGroup_Default_IconTemplate", x, y, w, h)
        DynamicImageSetTexture(image, "EA_HUD_01", 0, 0)
        DynamicImageSetTextureSlice(image, slice)
        DynamicImageSetTextureDimensions(image, tw, th)
    end
    local function step(delta)
        local entry, rank = M.get(PartyAd.get_purpose_mode(), true)
        entry.cr = math.max(1, math.min(40, rank + delta))
        entry.show_cr = true
        paw_minimum_changed()
    end
    ui.label(b, "MinimumTitle", 29, 409, 166, "Minimums", ui.gold, ui.font, "leftcenter", 28)
    ui.fill(b, "MinimumRankBg", 26, 440, 254, 48, 24, 28, 35)
    ui.fill(b, "MinimumRankAccent", 26, 440, 3, 48, 194, 149, 74)
    ui.check(b, "MinimumCR", 39, 453, 138, "Career rank", function()
        local entry, rank = M.get(PartyAd.get_purpose_mode(), true)
        entry.cr, entry.show_cr = rank, not entry.show_cr
        paw_minimum_changed()
    end, "Show the minimum career rank in Finder, your party note and LFG ad.")
    ui.bind(ui.make(b, "MinimumMinus", "Button_DefaultMinus", 182, 455, 18, 18, true), function()
        step(-1)
    end, "Lower the minimum career rank.")
    -- Centre digits on the 28x28 face of the 31x32 artwork, excluding the shadow.
    art("RankCircle", 207, 445, 42, 42, "Rank-Circle", 31, 32)
    local badge = ui.label(b, "MinimumCRValue", 207, 445, 38, "", ui.muted, ui.font, "center", 37)
    WindowSetLayer(badge, Window.Layers.SECONDARY)
    ui.bind(badge, function()
        paw_minimum_menu(true)
    end, "Choose a rank. Use + or - to adjust by one.", true)
    ui.bind(ui.make(b, "MinimumPlus", "Button_DefaultPlus", 252, 455, 18, 18, true), function()
        step(1)
    end, "Raise the minimum career rank.")
    ui.fill(b, "MinimumWardBg", 292, 440, 280, 48, 24, 28, 35)
    ui.fill(b, "MinimumWardAccent", 292, 440, 3, 48, 78, 126, 174)
    ui.check(b, "MinimumWard", 304, 453, 82, "Ward", function()
        local key = PartyAd.get_purpose_mode()
        if not M.get(key).ward then return paw_minimum_menu(false) end
        local entry = M.get(key, true)
        entry.show_ward = not entry.show_ward
        paw_minimum_changed()
    end, "Show the ward you want. Finder doesn't check a player's gear.")
    ui.fill(b, "MinimumPicker", 388, 446, 176, 36, 14, 15, 19)
    for i = 1, 5 do
        ui.show(ui.image(b, "MinimumSigil" .. i, 389, 445, 38), false)
    end
    art("Arrow", 542, 459, 14, 10, "Down-Arrow-Buttonface-HIGHLIGHTED", 18, 13)
    local picker = ui.label(b, "MinimumWardValue", 388, 446, 176, "", ui.muted, ui.font, "center", 36)
    ui.bind(picker, function()
        paw_minimum_menu(false)
    end, "Choose a ward for this activity.", true)
    ui.link(b, "MinimumReset", 771, 410, 78, "Reset", function()
        local key = PartyAd.get_purpose_mode()
        PartyAd.saved.minimums[key], PartyAd.saved.leader_experience[key] = nil, nil
        paw_minimum_changed()
    end, "Clear rank, ward and experience for this activity.", ui.small)
    ui.label(b, "ExperienceTitle", 586, 409, 155, "Experience", ui.gold, ui.font, "leftcenter", 28)
    ui.fill(b, "ExperienceField", 584, 440, 265, 48, 24, 28, 35)
    W.ExperienceArrow(b, "ExperienceArrow", 817, 459)
    local field = ui.label(b, "Experience", 592, 446, 249, "", ui.blue, ui.font, "center", 36)
    ui.bind(field, function()
        local key = PartyAd.get_purpose_mode()
        local prefs = PartyAd.saved.leader_experience
        W.ExperienceMenu(field, PartyAd.experience.wanted, prefs[key], function(level)
            if not W.IsShowing() or key ~= PartyAd.get_purpose_mode() then return end
            prefs[key] = level
            paw_minimum_changed()
        end)
    end, "Show your preference in Finder, your party note and LFG.", true)
end

-- A remembered purpose is only a draft. Typing one never starts recruiting.
function W.RefreshRecruitAction()
    if not state.built or not W.IsShowing() then
        return
    end
    local status = PartyAd.finder.status()
    local leading = status.mode == "leading"
    local active = leading or PartyAd.recruit_state ~= nil
    local disabled
    if not active then
        disabled = status.mode == "seeking" and "Stop looking first, or click 'List group in Finder' to switch."
            or PartyAd.get_purpose() == "" and "Choose a purpose or type your own first."
            or not PartyAd.finder.can_lead() and "You need to be solo or lead a party."
    end
    ui.show(b .. "Session", not status.proposal and not state.confirm)
    ui.show(b .. "Feedback", status.proposal ~= nil or state.confirm ~= nil)
    local start = state.supported and PartyAd.saved.use_finder and "Recruit without Finder" or "Start recruiting"
    ui.action(b .. "Session", active and "Stop recruiting" or start, disabled, active)
    ui.refresh_tools(b)
end

function W.RefreshRecruit()
    if not state.built or not W.IsShowing() then
        return
    end
    ui.member_count(b)
    local purpose = PartyAd.get_purpose_mode()
    paw_refresh_minimums(purpose)
    local supported = false
    for _, activity in ipairs(PartyAd.finder.activities()) do
        if activity.key == purpose then
            supported = true
            break
        end
    end
    state.supported = supported
    for _, key in ipairs({ "Experience", "ExperienceTitle", "ExperienceField", "ExperienceArrow" }) do
        ui.show(b .. key, supported)
    end
    if supported then
        local level = PartyAd.saved.leader_experience[purpose] or 0
        local label = level == 3 and "Experienced" or PartyAd.experience.wanted[level]
        ui.action(b .. "Experience", label, false, purpose, level > 0 and ui.gold or ui.blue)
    end
    paw_refresh_assignments()
    local status = PartyAd.finder.status()
    local leading = status.mode == "leading"
    local offline = ui.connection()
    if state.confirm ~= purpose or status.mode ~= "seeking" then
        state.confirm = nil
    end
    local hint = offline or status.reason
    if not hint or hint == "" then
        if status.updating then
            hint = "Updating: " .. ui.activity(status.activity)
        elseif status.pending then
            hint = "Waiting for confirmation."
        elseif leading then
            hint = status.full and "Full. Watching for openings."
                or status.paused and "Not recruiting"
                or "Recruiting: " .. ui.activity(status.activity)
        elseif status.mode == "seeking" then
            hint = "Looking for a group."
        elseif supported then
            hint = "Group not listed in Finder."
        else
            hint = "Party note and public LFG only."
        end
    end
    ui.show(b .. "Visibility", purpose ~= PartyAd.PURPOSE_CUSTOM_KEY)
    state.hint = hint
    ui.text(
        b .. "Visibility",
        #hint > 39 and "Check Finder status." or hint,
        offline and ui.muted or leading and ui.green or ui.ink
    )
    local proposal = status.proposal
    ui.show(b .. "CancelPurpose", proposal ~= nil)
    ui.show(b .. "AdvertiseButton", proposal == nil)
    ui.show(b .. "List", proposal ~= nil or (supported and not leading))
    local label = state.confirm and "Confirm switch" or "List group in Finder"
    local question = state.confirm and "Replace your current Finder listing?"
        or (purpose == PartyAd.PURPOSE_CUSTOM_KEY and hint or "")
    local disabled
    if proposal then
        label = proposal.supported and "Change purpose" or "Delist and change"
        local next_run = proposal.key == PartyAd.PURPOSE_CUSTOM_KEY and "Custom" or ui.activity(proposal.key)
        question = ui.activity(purpose)
            .. " to "
            .. next_run
            .. "?"
            .. (proposal.supported and "" or "\nThis will delist your group.")
        ui.action(b .. "CancelPurpose", "Cancel", false, proposal)
    else
        disabled = not PartyAd.saved.use_finder and "Enable Finder in Settings." or offline or status.pending
    end
    ui.action(b .. "List", label, disabled, proposal or purpose .. "/" .. label)
    W.RefreshRecruitAction()
    ui.text(b .. "Feedback", question, ui.muted)
    W.RefreshDiscovered()
end

-- Instantiate the native template once. The existing note and invitation
-- controls retain their original event handlers in PartyAdWindow.xml.
function W.BuildRecruit()
    if state.built then
        return
    end
    ui.full_frame(b)
    ui.header(b, W.default_width)
    ui.bind(b .. "Close", nil, ui.close_hint)
    ui.fill(b, "Vertical", 418, 108, 1, 286, 68, 73, 82)
    ui.make(b, "Divider", "HorizontalResizeImage_DefaultSeparatorMiddle", 21, 401, 836, 8)
    paw_build_minimums()
    ui.fill(b, "NotePanel", 11, 496, W.default_width - 22, 52, 27, 29, 34)
    ui.fill(b, "NoteAccent", 11, 496, 3, 52, 189, 145, 73)
    local hint_x = 39 + math.min(LabelGetTextDimensions(b .. "PreviewLabel"), 143)
    ui.label(b, "NoteHint", hint_x, 497, 228, "(open parties only)", ui.muted, ui.small, "leftcenter", 24)
    ui.ad_panel(b)
    W.BuildAdMessage()
    ui.label(b, "Progress", 207, 111, 156, "", ui.ink, ui.font, "rightcenter")
    ui.image(b, "Privacy", 370, 111, 25)
    local function privacy_hint()
        return (state.privacy or "Party visibility unknown.") .. "\nListing in Finder does not change party privacy."
    end
    ui.bind(b .. "Progress", nil, privacy_hint)
    ui.bind(b .. "Privacy", nil, privacy_hint)
    ui.label(b, "RoleHead", 35, 146, 152, "Role", ui.muted, ui.small, "leftcenter")
    ui.label(b, "GoalHead", 193, 146, 72, "Target", ui.muted, ui.small, "center")
    ui.label(b, "NeedHead", 338, 146, 60, "Need", ui.muted, ui.small, "center")
    ui.bind(b .. "GoalHead", nil, function()
        return PartyAd.saved.use_detected_roles_for_needs
                and "How many tanks, healers and DPS do you want? Count yourself too."
            or "How many more tanks, healers and DPS do you need?"
    end)
    ui.bind(b .. "NeedHead", nil, "The roles shown in your party note, LFG ad and Finder listing.")
    for i, role in ipairs(counters) do
        local y = 171 + (i - 1) * 41
        local style = role_style[role]
        ui.fill(b, role .. "Shade", 26, y, 372, 36, unpack(style.tint))
        ui.fill(b, role .. "Accent", 26, y, 3, 36, unpack(style.edge))
        ui.image(b, role .. "RoleIcon", 35, y + 6, 24, style.icon)
        ui.label(b, role .. "Need", 338, y + 6, 60, "", ui.ink, ui.font, "center")
    end
    -- Drawing the arrow glyph for the first time stalls the client on a font lookup.
    local label = b .. "CarryLabel"
    local arrow = ui.make(b, "CarryArrow", "ActionButtonGroup_Default_IconTemplate", 125, 302, 25, 26)
    ui.set_icon(arrow, "PartyAd_Swap", 64, ui.gold)
    WindowClearAnchors(arrow)
    WindowAddAnchor(arrow, "topright", label, "topleft", 0, 2)
    local function fit_label()
        WindowSetDimensions(label, PartyAd.saved.use_anything and 89 or 59, 26)
    end
    fit_label()
    local function set_spots(anything)
        if PartyAd.saved.use_anything == anything then return end
        local F = PartyAd.finder
        F.set_anything(anything)
        fit_label()
        local manual = PartyAd.finder_manual_targets
        if (manual and manual.carry_total or PartyAd.saved.desired_carries) > 0 then
            F.settings_changed()
            PartyAd.queue_recruit_note()
        end
        paw_refresh_assignments(true)
        W.RefreshAll()
    end
    local function toggle_spots()
        set_spots(not PartyAd.saved.use_anything)
    end
    function W.OnSpotMenu()
        local menu = EA_Window_ContextMenu
        if not menu or not menu.CreateContextMenu or not menu.AddMenuItem or not menu.Finalize then return end
        W.ClearWidgetTip()
        menu.CreateContextMenu(arrow)
        menu.AddMenuItem(ui.wide("Carry"), function() set_spots(false) end, not PartyAd.saved.use_anything, true)
        menu.AddMenuItem(ui.wide("Anything"), function() set_spots(true) end, PartyAd.saved.use_anything, true)
        menu.Finalize()
    end
    local function spot_hint()
        return PartyAd.saved.use_anything and "Any role can join. Click to offer a Carry instead."
            or "Offer to carry someone. Click for Anything (any role)."
    end
    ui.bind(arrow, toggle_spots, function()
        return spot_hint() .. "\nRight-click for both options."
    end, true, label)
    WindowRegisterCoreEventHandler(arrow, "OnRButtonUp", "PartyAdWindow.OnSpotMenu")
    ui.bind(label, toggle_spots, spot_hint, true)
    ui.bind(b .. "CarryRoleIcon", toggle_spots, spot_hint, false, label)
    ui.bind(b .. "CarryPlusButton", nil, function()
        local manual = PartyAd.finder_manual_targets
        local total = manual and (manual.tank + manual.healer + manual.dps + manual.carry) or PartyAd.target_count()
        local cap = PartyAd.saved.use_detected_roles_for_needs and 6 or math.max(0, 5 - GetNumGroupmates())
        if total >= cap then return "Lower a role target to free up a spot." end
        return PartyAd.saved.use_anything and "Add a spot for any role." or "Add a Carry spot."
    end)
    ui.label(b, "Visibility", 441, 53, 406, "", ui.ink, ui.font)
    ui.bind(b .. "Visibility", nil, function()
        local status = PartyAd.finder.status()
        if status.full and status.mode == "leading" then
            return "If someone leaves, Finder lists the open role. You send the invite."
        end
        return (state.hint or "") .. "\nUse Advertise in LFG to post a public ad."
    end)
    ui.label(b, "Feedback", 28, W.footer_y + 8, 284, "", ui.muted, ui.small, "left", 46)
    ui.button(b, "Session", 28, W.footer_y + 8, 233, "Start recruiting", paw_recruit, function()
        if PartyAd.recruit_state or PartyAd.finder.status().mode == "leading" then
            return ui.stop_hint()
        end
        return "Start your recruiting tools without listing the group in Finder."
    end)
    ui.link(
        b,
        "Update",
        741,
        496,
        60,
        "Update",
        W.OnUpdateNote,
        "Update your open party's /partynote with the roles you need.",
        ui.small,
        "leftcenter"
    )
    ui.link(b, "Clear", 804, 496, 45, "Clear", W.OnClearNote,
        "Clear /partynote for your party.", ui.small, "rightcenter")
    ui.button(b, "List", 322, W.footer_y + 8, 233, "List group in Finder", paw_list, function()
        local status = PartyAd.finder.status()
        if status.proposal then
            return status.proposal.supported and "Switch your Finder listing to the new activity."
                or "This activity is unavailable in Finder. Changing it ends your listing."
        elseif status.mode == "seeking" then
            return state.confirm and "Replace your solo listing with a group listing."
                or "Review the switch to recruiting."
        end
        return "Start recruiting and show your open roles in Finder."
    end)
    ui.button(b, "CancelPurpose", 617, W.footer_y + 8, 233, "Cancel", function()
        PartyAd.finder.status().proposal = nil
        W.RefreshAll()
    end, "Cancel the activity change.")
    paw_discovered_rows()
    ui.text(b .. "TitleBarText", "PartyAd " .. PartyAd.VERSION, ui.gold)
    for _, key in ipairs({ "PreviewLabel", "AdvertisePreviewLabel", "TargetsLabel" }) do
        LabelSetTextColor(b .. key, ui.gold[1], ui.gold[2], ui.gold[3])
    end
    LabelSetTextColor(b .. "CurrentColumnLabel", ui.muted[1], ui.muted[2], ui.muted[3])
    for _, role in ipairs(counters) do
        LabelSetTextColor(b .. role .. "Label", unpack(ui.role_color(role:sub(1, 1))))
        LabelSetTextColor(b .. role .. "Value", 223, 227, 234)
        LabelSetTextColor(b .. role .. "CurrentValue", 223, 227, 234)
    end
    state.built = true
end

function W.ResetRecruit()
    W.ResetAdMessage()
    W.roster_rows = nil
    PartyAd.finder.status().proposal = nil
    state.confirm, state.correcting, state.right_click = nil, nil, nil
    state.chat_only, state.page = false, 1
    if state.assigned then
        paw_refresh_assignments(true)
    end
end
