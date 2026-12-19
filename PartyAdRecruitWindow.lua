-- Recruit panel extensions. Finder offers and public chat leads share one
-- visible list. Ordinary PartyAd notes and ads stay independently available.
local W = PartyAdWindow
local ui = W.ui
local b = W.name
local PAGE_SIZE, CHAT_SIZE = 5, 3
local state = { page = 1, pages = 1, rows = {}, count = 0 }
local counters = { "Tank", "Healer", "Dps" }

-- The options occupy the same space as the role controls.
local normal = {
    "TargetsLabel",
    "SelfRoleLabel",
    "SelfRoleComboBox",
    "CurrentColumnLabel",
    "RoleHead",
    "GoalHead",
    "NeedHead",
    "Explain",
}
local advanced = {
    "OptionsLabel",
    "RecruitOnly",
    "AutoInviteKeyLabel",
    "AutoInviteKeyEditBox",
    "AutoInviteModeComboBox",
    "AutoInviteStatusLabel",
}
for _, k in ipairs(counters) do
    for _, suffix in ipairs({ "Value", "Label", "MinusButton", "PlusButton", "CurrentValue", "Need", "Shade" }) do
        normal[#normal + 1] = k .. suffix
    end
end
for _, k in ipairs({ "UseDetectedNeeds", "UseSpecCheck", "ScanLfg", "AutoNote", "AutoInvite" }) do
    advanced[#advanced + 1] = k .. "Button"
    advanced[#advanced + 1] = k .. "Label"
end
local function paw_options(on)
    state.options = on
    for _, key in ipairs(normal) do
        ui.show(b .. key, not on)
    end
    for _, key in ipairs(advanced) do
        ui.show(b .. key, on)
    end
end

-- Actions are bound to a visible candidate and revalidated by Finder.
local function paw_contact(index)
    local row = state.rows[index]
    if not row or row.mine or row.stale or row.pending then
        return
    end
    local F = PartyAd.finder
    if row.source == "LFG" then
        ui.report(F.whisper(row))
    else
        ui.report(F.invite(row, row.role))
    end
    W.RefreshDiscovered()
end

local function paw_candidate_tip(index)
    local row = state.rows[index]
    if not row then
        return ""
    end
    local details = ui.row_info(row)
    if row.mine then
        return details
    end
    if row.source == "LFG" then
        return details .. "\nInferred from chat. Whisper to check."
    end
    return details .. "\nRight-click Invite to whisper first."
end

function W.OnInviteWhisper()
    local index = tonumber(SystemData.ActiveWindow.name:match("Person(%d+)Action$"))
    local row = index and state.rows[index]
    if row and not row.mine and not row.stale then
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
local function paw_discovered_rows()
    ui.label(b, "Discovered", 441, 109, 170, "Discovered", ui.gold, ui.heading, "leftcenter", 30)
    ui.bind(b .. "Discovered", nil, "Finder players and LFG leads. Each name appears once.")
    ui.link(b, "History", 695, 111, 155, "Show chat", function()
        state.chat_only = not state.chat_only
        state.page = 1
        W.RefreshDiscovered()
    end, "Read captured chat lines, player links and rank details.")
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
    ui.bind(b .. "Sources", nil, "Players choose their Finder roles. LFG roles are estimates.")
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
        ui.label(b, prefix .. "Name", 484, baseline, 151, "", ui.ink, ui.font, "leftcenter")
        ui.label(b, prefix .. "Role", 640, baseline, 66, "", ui.ink, ui.font, "leftcenter")
        ui.label(b, prefix .. "Age", 707, baseline, 50, "", ui.muted, ui.small, "center")
        local hit = ui.make(b, prefix .. "Detail", "Button_Default", 437, y, 270, 43, true)
        ui.bind(hit, nil, function()
            return paw_candidate_tip(index)
        end)
        ui.bind(b .. prefix .. "Age", nil, "Time since the latest update. Renewals keep the original wait time.")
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
            if row.source == "LFG" then
                return "Open a whisper."
            end
            if row.pending then
                return "Waiting for the player to join."
            end
            return "Invite this player. Right-click to whisper first."
        end)
        WindowRegisterCoreEventHandler(link, "OnRButtonUp", "PartyAdWindow.OnInviteWhisper")
    end
end

-- Only age labels can change on an ordinary clock tick.
function W.RefreshCandidateTimes()
    for i = 1, state.count do
        ui.text(b .. "Person" .. i .. "Age", ui.age(state.rows[i]))
    end
end

local parts = { "Shade", "Name", "Role", "Icon", "Age", "Action", "Detail" }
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
    local history = state.chat_only and PartyAd.get_lfg_candidates() or nil
    local all = not history and PartyAd.finder.discovered() or nil
    local mine = not history and ui.personal()
    local offset = mine and 1 or 0
    local matched, chat, displayed = offset, 0, history and #history or #all + offset
    local listing = PartyAd.finder.status()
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
            matched = matched + 1
        end
    end
    state.pages = math.max(1, math.ceil(displayed / (history and CHAT_SIZE or PAGE_SIZE)))
    state.page = math.min(state.page, state.pages)
    local start = (state.page - 1) * PAGE_SIZE + 1
    ui.text(b .. "Discovered", history and "LFG chat" or "Discovered")
    ui.text(
        b .. "Sources",
        history and displayed .. (displayed == 1 and " player" or " players")
            or matched .. " Finder  /  " .. chat .. " chat"
    )
    ui.show(b .. "History", use_chat == true)
    ui.action(b .. "History", history and "Show players" or "Show chat")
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
        ui.text(b .. "Empty", history and "No captured lines yet." or msg or "No matching players yet.")
    end
    local count = 0
    for i = start, all and math.min(displayed, start + PAGE_SIZE - 1) or 0 do
        local row = i == 1 and mine or all[i - offset]
        count = count + 1
        state.rows[count] = row
        local slot = b .. "Person" .. count
        local whisper = row.source == "LFG"
        local verb = row.mine and "You" or whisper and "Whisper" or row.pending and "Pending" or "Invite"
        ui.portrait(slot .. "Icon", row)
        ui.text(
            slot .. "Name",
            ui.fit(slot .. "Name", row.name, 150),
            row.mine and ui.gold or row.stale and ui.dim or ui.ink
        )
        local role = row.mine and #row.roles > 1 and row.roles or ui.roles[row.role] or "?"
        ui.text(slot .. "Role", role, ui.role_color(row.role))
        ui.action(
            slot .. "Action",
            verb,
            row.mine or row.stale or row.pending or (not whisper and blocked),
            row.name .. "/" .. verb .. "/" .. (row.role or "") .. "/" .. (row.id or "")
        )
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
local function paw_list()
    local F = PartyAd.finder
    local s = F.status()
    if s.mode == "leading" and s.activity == PartyAd.get_purpose_mode() then
        F.stop()
    elseif s.mode ~= "idle" and state.confirm ~= PartyAd.get_purpose_mode() then
        state.confirm = PartyAd.get_purpose_mode()
    else
        local replace = state.confirm ~= nil
        state.confirm = nil
        ui.report(F.list_group(replace))
    end
    W.RefreshRecruit()
end

-- Party visibility comes from the current roster, independently of Finder.
local function paw_privacy(spots)
    local player = GameData and GameData.Player
    local settings = player and player.Group and player.Group.Settings
    local public = settings and settings.isPublic
    if IsWarBandActive and IsWarBandActive() then
        if type(public) ~= "boolean" then
            return 370, "Warband visibility unknown."
        end
        return public and 76 or 72, public and "Warband is open." or "Warband is closed."
    end
    if public == true then
        return 75, "Open party. Players can see it in Open Parties."
    end
    if player and spots == 5 and player.isGroupLeader == false then
        return 71, "Solo. No open party."
    end
    if public == false then
        return 71, "Closed party. Players need an invitation."
    end
    return 370, "Party visibility unknown."
end

function W.RefreshRecruitCounts(missing, counts)
    for _, role in ipairs(counters) do
        local key = role:lower()
        ui.text(b .. role .. "CurrentValue", tostring(counts[key] or 0))
        if state.built then
            local n = math.min(missing.spots, missing[key] or 0)
            ui.text(b .. role .. "Need", tostring(n), n > 0 and ui.green or ui.dim)
            if PartyAd.finder_manual_targets then
                ui.text(b .. role .. "Value", tostring(n))
            end
        end
    end
    if not state.built then
        return
    end
    local icon, hint = paw_privacy(missing.spots)
    state.privacy = hint
    ui.set_icon(b .. "Privacy", icon, icon == 370 and 64 or 32)
    ui.text(b .. "Progress", tostring(6 - missing.spots) .. "/6 in party")
    ui.text(b .. "GoalHead", PartyAd.saved.use_detected_roles_for_needs and "Target" or "Request")
end

function W.RefreshRecruit()
    if not state.built or not W.IsShowing() then
        return
    end
    local purpose = PartyAd.get_purpose_mode()
    local supported = false
    for _, activity in ipairs(PartyAd.finder.activities()) do
        if activity.key == purpose then
            supported = true
            break
        end
    end
    state.supported = supported
    local status = PartyAd.finder.status()
    local leading = status.mode == "leading"
    local stop = leading and status.activity == purpose
    local offline = ui.connection()
    if state.confirm ~= purpose or status.mode == "idle" or stop then
        state.confirm = nil
    end
    local hint = offline or status.reason
    if not hint or hint == "" then
        if status.pending then
            hint = "Waiting for confirmation."
        elseif leading then
            hint = (status.full and "Full. Auto-refill on." or "Recruiting: " .. ui.activity(status.activity))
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
    local show_list = supported or leading
    ui.show(b .. "List", show_list)
    local label = not supported or stop
    ui.action(
        b .. "List",
        label and "Delist group" or state.confirm and "Confirm switch" or "List in Finder",
        not label
            and (
                not PartyAd.saved.use_finder and "Enable Finder in Find a group > Settings."
                or offline
                or status.pending
            ),
        purpose .. "/" .. status.mode
    )
    ui.text(
        b .. "Feedback",
        state.confirm and "Replace your current Finder listing?"
            or (
                leading and not stop and "Your listed activity differs from this purpose."
                or (purpose == PartyAd.PURPOSE_CUSTOM_KEY and hint or "")
            ),
        ui.muted
    )
    ui.text(
        b .. "Explain",
        PartyAd.saved.use_detected_roles_for_needs and "Targets include you." or "Enter the roles you still need.",
        ui.muted
    )
    W.RefreshDiscovered()
end

-- Instantiate the native template once. The existing note and invitation
-- controls retain their original event handlers in PartyAdWindow.xml.
function W.BuildRecruit()
    if state.built then
        return
    end
    ui.fill(b, "Base", 7, 24, 864, W.default_height - 39, 14, 15, 19)
    ui.make(b, "Edge", "FullResizeImage_DefaultFrame", 0, 25, 878, W.default_height - 25)
    ui.header(b, 878, "Finder", W.ShowFinder, function()
        paw_options(not state.options)
    end, "Role detection, notes, chat and invitations.")
    ui.fill(b, "Vertical", 418, 108, 1, 286, 68, 73, 82)
    ui.label(b, "RecruitOnly", 32, 201, 369, "Only while Recruit players is open", ui.gold, ui.small)
    ui.bind(
        b .. "RecruitOnly",
        nil,
        "Switching tabs or minimizing pauses these three options. Finder listings stay active."
    )
    ui.make(b, "Divider", "HorizontalResizeImage_DefaultSeparatorMiddle", 21, 401, 836, 8)
    ui.label(b, "Progress", 207, 111, 156, "", ui.ink, ui.font, "rightcenter")
    ui.image(b, "Privacy", 370, 111, 25)
    local function privacy_hint()
        return (state.privacy or "Party visibility unknown.") .. "\nFinder listings are separate."
    end
    ui.bind(b .. "Progress", nil, privacy_hint)
    ui.bind(b .. "Privacy", nil, privacy_hint)
    ui.label(b, "RoleHead", 34, 146, 100, "Role", ui.muted, ui.small, "leftcenter")
    ui.label(b, "GoalHead", 138, 146, 99, "Target", ui.muted, ui.small, "center")
    ui.label(b, "NeedHead", 326, 146, 66, "Need", ui.muted, ui.small, "center")
    ui.bind(b .. "GoalHead", nil, "The number you want in your party. Manual requests count open spots.")
    ui.bind(b .. "NeedHead", nil, "The roles your party still needs.")
    for i, role in ipairs(counters) do
        local y = 171 + (i - 1) * 41
        ui.fill(b, role .. "Shade", 26, y, 372, 38, 23, 26, 32)
        ui.label(b, role .. "Need", 328, y + 6, 63, "", ui.ink, ui.font, "center")
    end
    ui.label(b, "Explain", 32, 362, 363, "", ui.muted, ui.small)
    ui.label(b, "Visibility", 441, 53, 406, "", ui.ink, ui.font)
    ui.bind(b .. "Visibility", nil, function()
        return (state.hint or "") .. "\nUse List in Finder for supported activities. Public LFG ads are separate."
    end)
    ui.label(b, "Feedback", 28, 547, 371, "", ui.muted, ui.small, "left", 46)
    ui.link(b, "Update", 636, 414, 110, "Update", W.OnUpdateNote, "Update the party note. You must lead the party.")
    ui.link(b, "Clear", 750, 414, 100, "Clear", W.OnClearNote, "Clear the party note. Keep your Finder listing.")
    ui.link(b, "List", 415, 557, 195, "List in Finder", function()
        if not state.supported and PartyAd.finder.status().mode == "leading" then
            PartyAd.finder.stop()
            W.RefreshRecruit()
        else
            paw_list()
        end
    end, "Closing the window keeps you listed. Delist to stop. Public LFG ads are separate.")
    paw_discovered_rows()
    ui.text(b .. "TitleBarText", "PartyAd " .. PartyAd.VERSION, ui.gold)
    for _, key in ipairs({ "PreviewLabel", "AdvertisePreviewLabel", "TargetsLabel", "OptionsLabel" }) do
        LabelSetTextColor(b .. key, ui.gold[1], ui.gold[2], ui.gold[3])
    end
    LabelSetTextColor(b .. "CurrentColumnLabel", ui.muted[1], ui.muted[2], ui.muted[3])
    for _, role in ipairs(counters) do
        LabelSetTextColor(b .. role .. "Label", 223, 227, 234)
        LabelSetTextColor(b .. role .. "Value", 223, 227, 234)
        LabelSetTextColor(b .. role .. "CurrentValue", 223, 227, 234)
    end
    paw_options(false)
    state.built = true
end

function W.ResetRecruit()
    state.confirm = nil
    state.chat_only, state.page = false, 1
    if state.built then
        paw_options(false)
    end
end
