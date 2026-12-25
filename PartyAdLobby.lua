-- Browse Finder inside the stock Scenario Lobby while its Dungeons tab is
-- disabled. All controls belong to PartyAd. Never edit the game's handlers.
local W, F = PartyAdWindow, PartyAd.finder
local ui = W.ui
local ROOT = "EA_Window_ScenarioLobby"
local TAB = ROOT .. "DungeonTab"
local BUTTON = TAB .. "Button"
local PAGE, GATE = "PartyAdLobby", "PartyAdLobbyShortcut"
local GROUPS, PLAYERS = 3, 5
local active, installed, built, waiting = false, false, false, false
local retired = false
local selected, last_version, last_own, last_reason, painted_selection
local group_page, player_page = 1, 1
local counts, groups, players = {}, {}, {}
local displayed_groups, displayed_players = {}, {}
local normal, alternate, highlight = {26, 30, 37}, {21, 24, 30}, {55, 46, 29}

-- Only recognize the stock placeholder. A working or redesigned native
-- page takes precedence even if it appeared after PartyAd initialized.
local function paw_placeholder()
    if not DoesWindowExist(ROOT) or not DoesWindowExist(TAB) or not DoesWindowExist(BUTTON) then return false end
    if not ButtonGetDisabledFlag(BUTTON) or not WindowGetShowing(TAB) or not WindowGetShowing(BUTTON)
        or WindowGetParent(BUTTON) ~= TAB or WindowGetParent(TAB) ~= ROOT
        or tostring(ButtonGetText(BUTTON)) ~= "Dungeons" then return false end
    local width, height = WindowGetDimensions(ROOT)
    return math.abs(width - 800) < 1 and math.abs(height - 715) < 1
end
local function paw_supported()
    if retired then return false end
    local ok, disabled = pcall(paw_placeholder)
    -- Once native Dungeons works, a temporary queue restriction must not bring us back.
    retired = not ok or disabled ~= true
    return not retired
end
local function paw_clear(list)
    for k in pairs(list) do list[k] = nil end
end
function W.CloseLobby()
    if not active then return end
    active = false
    F.set_lobby_visible(false)
    if built and DoesWindowExist(PAGE) then WindowSetShowing(PAGE, false) end
    W.ClearWidgetTip()
    paw_clear(groups)
    paw_clear(players)
    paw_clear(displayed_groups)
    paw_clear(displayed_players)
    last_version, last_own, last_reason = nil, nil, nil
end

local function paw_guard()
    if not installed or not PartyAd.saved.use_finder or not paw_supported() then
        W.CloseLobby()
        if installed and DoesWindowExist(GATE) and WindowGetShowing(GATE) then WindowSetShowing(GATE, false) end
        return false
    end
    if not WindowGetShowing(ROOT) then
        W.CloseLobby()
        return false
    end
    return true
end
function W.CheckLobbyTab()
    paw_guard()
end
function W.OnLobbyHover()
    if paw_guard() then W.ShowWidgetTip(GATE, "Browse groups and players in PartyAd.", nil, ui.blue) end
end

-- Use the same public role names as Finder. Shorten mixed requests rather
-- than clipping the last role. Requirements remain informational.
local function paw_activity_icon(name, item)
    local id = tonumber(item.icon:match("%d+"))
    -- The small scenario star tiles when sampled at the usual 64 pixels.
    ui.set_icon(name, id, id == 43 and 24 or 64)
end
local function paw_roles(row)
    if row.openings == 0 then return row.size == 6 and "Full" or "Not recruiting" end
    local n, items, total = row.needs, {}, 0
    for _, key in ipairs({ "tank", "healer", "dps", "carry" }) do
        local count = n[key] or 0
        if count > 0 then
            local label = key == "carry" and (n.anything and "Anything" or "Carry") or ui.roles[F.protocol.letter[key]]
            local icon = key == "carry" and "<icon49>" or PartyAd.lfg_role_icon(key)
            if count > 1 and (key == "healer" or key == "tank") then label = label .. "s" end
            items[#items + 1] = icon .. " " .. (count > 1 and count .. " " or "") .. label
            total = total + count
        end
    end
    if #items > 2 or total > row.openings or (total > 2 and n.carry) then return ui.needs(n, row.openings) end
    return table.concat(items, "   ")
end
local function paw_group(slot, row)
    local closed = row.openings == 0
    local req = PartyAd.experience.requirements(row.needs)
    ui.portrait(slot .. "Icon", row)
    ui.text(slot .. "Name", ui.fit(slot .. "Name", row.mine and "You" or row.name, 110), closed and ui.dim or ui.ink)
    ui.text(slot .. "Size", row.size .. "/6", closed and ui.dim or ui.gold)
    ui.text(slot .. "Roles", paw_roles(row), closed and ui.dim or ui.green)
    ui.text(slot .. "Req", req, closed and ui.dim or ui.muted)
end
local function paw_player(slot, row)
    local offered = #row.roles == 3 and "Any role" or ui.role_text(row.roles)
    local level = row.experience and row.experience[selected]
    ui.portrait(slot .. "Icon", row)
    ui.text(slot .. "Name", ui.fit(slot .. "Name", row.mine and "You" or row.name, 103), row.mine and ui.gold or ui.ink)
    ui.text(slot .. "Roles", offered, #row.roles == 1 and ui.role_color(row.roles) or ui.ink)
    ui.text(slot .. "Xp", level and PartyAd.experience.level[level] or "")
end

-- Page each list independently. Group and player tooltips use the full
-- listing from the directory, including details omitted on narrow rows.
local function paw_rows(kind, list, displayed, size, page)
    local pages = math.max(1, math.ceil(#list / size))
    page = math.max(1, math.min(page, pages))
    local prefix = PAGE .. kind
    ui.show(prefix .. "Prev", pages > 1)
    ui.show(prefix .. "Next", pages > 1)
    ui.show(prefix .. "Page", pages > 1)
    if pages > 1 then
        ui.action(prefix .. "Prev", "Prev", page == 1)
        ui.action(prefix .. "Next", "Next", page == pages)
        ui.text(prefix .. "Page", page .. " / " .. pages)
    end
    for i = 1, size do
        local row, slot = list[(page - 1) * size + i], prefix .. i
        displayed[i] = row
        ui.show(slot, row ~= nil)
        if row then
            if kind == "Group" then paw_group(slot, row) else paw_player(slot, row) end
        end
    end
    return page
end
local function paw_results()
    group_page = paw_rows("Group", groups, displayed_groups, GROUPS, group_page)
    player_page = paw_rows("Player", players, displayed_players, PLAYERS, player_page)
end
local function paw_turn(kind, step)
    if not active or not paw_guard() then return end
    if kind == "Group" then group_page = group_page + step else player_page = player_page + step end
    paw_results()
end
local function paw_select(key)
    if not active or not paw_guard() or selected == key then return end
    selected, group_page, player_page, last_version = key, 1, 1, nil
    W.RefreshLobby()
end

-- Do not change any selection on browse. The two handoffs use the same
-- confirmation paths as clicking an activity or picking a purpose manually.
local function paw_blocked()
    if W.HasFinderDraft() or F.status().proposal then return "Finish your changes in PartyAd first." end
end
local function paw_handoff(find)
    if not active or not paw_guard() or paw_blocked() then return end
    local index
    for i, item in ipairs(F.activities()) do
        if item.key == selected then index = i break end
    end
    if not index or (find and (ui.connection() or F.status().mode == "leading")) then return end
    W.CloseLobby()
    -- Showing a PartyAd tab that's already open won't raise it above the lobby.
    WindowSetShowing(ROOT, false)
    if find then
        W.ShowFinderActivity(index)
    else
        W.Show()
        if selected ~= PartyAd.get_purpose_mode() then W.SelectPurpose(selected) end
    end
end

-- Reuse Finder's ordering and cached volunteer counts. A renewal does not
-- change the directory version, so it never rewrites the lobby rows.
local last_blocked, last_mode
function W.RefreshLobby()
    if not active or not paw_guard() then return end
    local s, reason = F.status(), ui.connection()
    local own = not reason and s.confirmed and s.own or nil
    local blocked = paw_blocked()
    if last_version == F.directory.version and last_own == own and last_reason == reason
        and last_blocked == blocked and last_mode == s.mode then return end
    local activities = F.activities()
    if #activities == 0 then return end
    local all = not reason and F.groups() or {}
    local volunteers = not reason and F.activity_counts() or {}
    local solo = own and own.kind == "LFG" and F.solo() and own
    local leading = own and own.kind == "LFM" and own
    local full, idle, total = 0, 0, 0
    paw_clear(counts)
    paw_clear(groups)
    paw_clear(players)
    if not selected then
        local purpose = PartyAd.get_purpose_mode()
        selected = leading and leading.activity or (all[1] and all[1].activity)
            or (F.protocol.supported(purpose) and purpose) or activities[1].key
        if not leading and not all[1] then
            for _, item in ipairs(activities) do
                if volunteers[item.key] or (solo and solo.selected[item.key]) then selected = item.key break end
            end
        end
    end
    for i = leading and 0 or 1, #all do
        local row = i == 0 and leading or all[i]
        if row.openings > 0 then
            counts[row.activity] = (counts[row.activity] or 0) + 1
            total = total + 1
            if row.activity == selected then groups[#groups + 1] = row end
        end
    end
    local open = #groups
    for i = leading and 0 or 1, #all do
        local row = i == 0 and leading or all[i]
        if row.activity == selected and row.openings == 0 then
            if row.size == 6 then full = full + 1 else idle = idle + 1 end
            groups[#groups + 1] = row
        end
    end
    if solo and solo.selected[selected] then players[1] = solo end
    if not reason then
        for _, row in ipairs(F.players(selected)) do players[#players + 1] = row end
    end
    for i, item in ipairs(activities) do
        local slot = PAGE .. "Activity" .. i
        local a = counts[item.key] or 0
        local b = (volunteers[item.key] or 0) + (solo and solo.selected[item.key] and 1 or 0)
        local focus = selected == item.key
        ui.show(slot .. "Stripe", focus)
        if painted_selection ~= selected and (focus or item.key == painted_selection) then
            WindowSetTintColor(slot .. "Bg", unpack(focus and highlight or i % 2 == 1 and normal or alternate))
        end
        ui.text(slot .. "Name", item.text, focus and ui.gold or a+b > 0 and ui.ink or ui.dim)
        ui.text(slot .. "Groups", a > 0 and tostring(a) or "-", a > 0 and ui.green or ui.dim)
        ui.text(slot .. "Solo", b > 0 and tostring(b) or "-", b > 0 and ui.blue or ui.dim)
        if focus then
            ui.text(PAGE .. "Title", item.text)
            paw_activity_icon(PAGE .. "Dungeon", item)
        end
    end
    painted_selection = selected
    local summary = open .. " recruiting"
    if full > 0 and idle == 0 then summary = summary .. " / " .. full .. " full" end
    ui.text(PAGE .. "Summary", #groups > GROUPS and "" or summary)
    ui.text(PAGE .. "HowMany", #players > PLAYERS and "" or #players .. (#players == 1 and " player" or " players"))
    ui.show(PAGE .. "EmptyGroups", #groups == 0)
    ui.text(PAGE .. "EmptyGroups", reason or "No groups listed for this activity.", reason and ui.gold or ui.muted)
    ui.show(PAGE .. "EmptyPlayers", not reason and #players == 0)
    local n = not reason and #F.players() + (solo and 1 or 0) or 0
    ui.text(PAGE .. "Status", reason and "Finder offline" or total .. " recruiting  /  " .. n .. " LFG")
    ui.action(PAGE .. "Find", "Find a group", blocked or reason or (s.mode == "leading" and "You're recruiting a group."), selected)
    ui.action(PAGE .. "Recruit", "Recruit players", blocked, selected)
    paw_results()
    last_version, last_own, last_reason, last_blocked = F.directory.version, own, reason, blocked
    last_mode = s.mode
end

-- The entire body, including a return tab, is one child of the lobby.
-- Keeping it above the game controls prevents clicks reaching Join or Leave.
local function paw_build_list()
    ui.label(PAGE, "Activity", 21, 50, 157, "Activity", ui.gold, ui.heading, "leftcenter", 30)
    ui.bind(ui.label(PAGE, "Counts", 207, 51, 67, "Groups", ui.muted, ui.small, "center"), nil,
        "Groups recruiting for this activity.")
    ui.bind(ui.label(PAGE, "LFG", 274, 51, 38, "LFG", ui.muted, ui.small, "center"), nil,
        "Players looking for this activity in Finder.")
    ui.make(PAGE, "Separator", "HorizontalResizeImage_DefaultSeparatorMiddle", 0, 468, 312, 8)
    ui.label(PAGE, "Farm", 21, 478, 282, "Public quests", ui.gold, ui.heading, "leftcenter", 32)
    for i, item in ipairs(F.activities()) do
        local key, activity = "Activity" .. i, item.key
        local y = 88 + (i - 1) * 42 + (i >= 10 and 48 or 0)
        ui.fill(PAGE, key .. "Bg", 14, y, 298, 39, unpack(i % 2 == 1 and normal or alternate))
        ui.fill(PAGE, key .. "Stripe", 14, y, 3, 39, unpack(ui.gold))
        paw_activity_icon(ui.image(PAGE, key .. "Icon", 21, y + 8, 23), item)
        ui.label(PAGE, key .. "Name", 49, y + 6, 170, item.text, ui.ink, ui.small, "leftcenter")
        ui.label(PAGE, key .. "Groups", 220, y + 6, 42, "", ui.green, ui.font, "center")
        ui.label(PAGE, key .. "Solo", 274, y + 6, 38, "", ui.blue, ui.font, "center")
        local hit = ui.make(PAGE, key .. "Hit", "Button_Default", 14, y, 298, 39, true)
        ui.bind(hit, function() paw_select(activity) end, function() return ui.activity_hint(activity) end)
    end
end
local function paw_pager(kind, y)
    ui.link(PAGE, kind .. "Prev", 604, y, 46, "Prev", function() paw_turn(kind, -1) end, nil, ui.small)
    ui.label(PAGE, kind .. "Page", 650, y, 70, "", ui.muted, ui.small, "center")
    ui.link(PAGE, kind .. "Next", 720, y, 46, "Next", function() paw_turn(kind, 1) end, nil, ui.small)
end
local function paw_build_results()
    ui.image(PAGE, "Dungeon", 343, 49, 32)
    ui.label(PAGE, "Title", 382, 48, 220, "", ui.gold, ui.heading, "leftcenter", 34)
    ui.label(PAGE, "Summary", 604, 51, 160, "", ui.muted, ui.small, "rightcenter")
    paw_pager("Group", 51)
    for i = 1, GROUPS do
        local index = i
        local slot = ui.make(PAGE, "Group" .. i, "Panel", 339, 93 + (i - 1) * 70, 429, 65, true)
        ui.fill(slot, "Bg", 0, 0, 429, 65, unpack(normal))
        ui.image(slot, "Icon", 11, 16, 33)
        ui.label(slot, "Name", 55, 7, 111, "", ui.ink, ui.font, "leftcenter")
        ui.label(slot, "Size", 166, 7, 45, "", ui.gold, ui.font, "center")
        ui.label(slot, "Roles", 216, 7, 202, "", ui.green, ui.small, "rightcenter")
        ui.label(slot, "Req", 55, 34, 363, "", ui.muted, ui.small, "leftcenter")
        ui.bind(slot, nil, function() return ui.row_info(displayed_groups[index], false, true) end)
    end
    ui.label(PAGE, "EmptyGroups", 349, 144, 412, "", ui.muted, ui.font, "center", 88)
    ui.make(PAGE, "Separator2", "HorizontalResizeImage_DefaultSeparatorMiddle", 339, 307, 443, 8)
    ui.label(PAGE, "Looking", 345, 318, 205, "Who's LFG", ui.gold, ui.heading, "leftcenter", 32)
    ui.label(PAGE, "HowMany", 559, 320, 201, "", ui.muted, ui.small, "rightcenter")
    paw_pager("Player", 320)
    for i = 1, PLAYERS do
        local index = i
        local slot = ui.make(PAGE, "Player" .. i, "Panel", 339, 359 + (i - 1) * 49, 429, 45, true)
        ui.fill(slot, "Bg", 0, 0, 429, 45, unpack(i % 2 == 1 and normal or alternate))
        ui.image(slot, "Icon", 11, 8, 29)
        ui.label(slot, "Name", 51, 10, 104, "", ui.ink, ui.font, "leftcenter")
        ui.label(slot, "Roles", 159, 10, 129, "", ui.ink, ui.small, "leftcenter")
        ui.label(slot, "Xp", 288, 10, 129, "", ui.muted, ui.small, "rightcenter")
        ui.bind(slot, nil, function() return ui.row_info(displayed_players[index]) end)
    end
    ui.label(PAGE, "EmptyPlayers", 350, 419, 409, "Nobody is looking for this activity.", ui.muted, ui.font, "center", 55)
end
local function paw_build()
    if built then return true end
    if DoesWindowExist(PAGE) or #F.activities() == 0 then return false end
    if not CreateWindowFromTemplate(PAGE, "PartyAdPanel", ROOT) then return false end
    WindowSetShowing(PAGE, false)
    WindowSetLayer(PAGE, Window.Layers.OVERLAY)
    WindowSetHandleInput(PAGE, true)
    WindowClearAnchors(PAGE)
    WindowSetDimensions(PAGE, 782, 672)
    WindowAddAnchor(PAGE, "topleft", ROOT, "topleft", 9, 34)
    WindowRegisterCoreEventHandler(PAGE, "OnHidden", "PartyAdWindow.CloseLobby")
    ui.fill(PAGE, "Bg", 0, 0, 782, 672, 14, 16, 20)
    local back = ui.make(PAGE, "Scenarios", "Button_Tab", 8, 1, 144, 35, true)
    ButtonSetText(back, L"Scenarios")
    ui.bind(back, W.CloseLobby, "Back to the Scenario Lobby.")
    local tab = ui.make(PAGE, "Dungeons", "Button_Tab", 152, 1, 144, 35)
    ButtonSetText(tab, L"Dungeons")
    ButtonSetStayDownFlag(tab, true)
    ButtonSetPressedFlag(tab, true)
    -- The stock frame already draws both corners outside our inset panel.
    ui.make(PAGE, "TrimLeft", "HorizontalResizeImage_TabSeparatorMiddle", 0, 31, 8, 5)
    ui.make(PAGE, "Trim", "HorizontalResizeImage_TabSeparatorMiddle", 296, 31, 486, 5)
    ui.label(PAGE, "Source", 317, 6, 223, "PartyAd Finder (for now)", ui.gold, ui.small, "leftcenter")
    ui.label(PAGE, "Status", 546, 6, 218, "", ui.muted, ui.small, "rightcenter")
    paw_build_list()
    paw_build_results()
    ui.fill(PAGE, "Bar", 0, 611, 782, 61, 30, 34, 41)
    ui.fill(PAGE, "BarEdge", 0, 610, 782, 1, 88, 87, 81)
    ui.image(PAGE, "Horn", 22, 620, 40, "PartyAd_Horn")
    ui.label(PAGE, "Open", 70, 627, 236, "Open PartyAd", ui.gold, ui.font, "leftcenter", 30)
    ui.button(PAGE, "Find", 337, 621, 209, "Find a group", function() paw_handoff(true) end,
        "Add this activity to your picks in PartyAd.")
    ui.button(PAGE, "Recruit", 554, 621, 213, "Recruit players", function() paw_handoff(false) end,
        "Choose this activity as your group purpose in PartyAd.")
    built = true
    return true
end

function W.OpenLobby()
    if not paw_guard() or not paw_build() then return end
    W.ClearWidgetTip()
    active = true
    F.set_lobby_visible(true)
    W.RefreshLobby()
    if active then WindowSetShowing(PAGE, true) end
end

-- Attach once, including clients which initialize the lobby after PartyAd.
-- The stock placeholder keeps its disabled flag and all native handlers.
function W.SyncLobby()
    if waiting and not PartyAd.saved.use_finder then
        UnregisterEventHandler(SystemData.Events.LOADING_END, "PartyAdWindow.InitLobby")
        waiting = false
    end
    if not installed then
        if not waiting and not retired and PartyAd.saved.use_finder then W.InitLobby() end
        return
    end
    if not DoesWindowExist(GATE) or not paw_supported() or not PartyAd.saved.use_finder then
        W.CloseLobby()
        if DoesWindowExist(GATE) then WindowSetShowing(GATE, false) end
    elseif not WindowGetShowing(GATE) then
        WindowSetShowing(GATE, true)
    elseif active then
        W.RefreshLobby()
    end
end
function W.InitLobby()
    if installed or retired then return end
    local retry = waiting
    if waiting then
        UnregisterEventHandler(SystemData.Events.LOADING_END, "PartyAdWindow.InitLobby")
        waiting = false
    end
    if not PartyAd.saved.use_finder then return end
    if not DoesWindowExist(BUTTON) then
        if not retry and SystemData.Events.LOADING_END and RegisterEventHandler and UnregisterEventHandler then
            RegisterEventHandler(SystemData.Events.LOADING_END, "PartyAdWindow.InitLobby")
            waiting = true
        end
        return
    end
    if not paw_supported() or DoesWindowExist(GATE) then retired = true return end
    if not CreateWindowFromTemplate(GATE, "EA_Button_Tab", TAB) then return end
    WindowSetLayer(GATE, Window.Layers.OVERLAY)
    WindowSetHandleInput(GATE, true)
    WindowClearAnchors(GATE)
    WindowSetDimensions(GATE, 144, 35)
    WindowAddAnchor(GATE, "topleft", TAB, "topleft", 0, 0)
    ButtonSetText(GATE, L"Dungeons")
    WindowRegisterCoreEventHandler(GATE, "OnShown", "PartyAdWindow.CheckLobbyTab")
    WindowRegisterCoreEventHandler(GATE, "OnHidden", "PartyAdWindow.CloseLobby")
    WindowRegisterCoreEventHandler(GATE, "OnLButtonUp", "PartyAdWindow.OpenLobby")
    WindowRegisterCoreEventHandler(GATE, "OnMouseOver", "PartyAdWindow.OnLobbyHover")
    WindowRegisterCoreEventHandler(GATE, "OnMouseOverEnd", "PartyAdWindow.HideWidgetTip")
    installed = true
    W.SyncLobby()
end
function W.ShutdownLobby()
    W.CloseLobby()
    if waiting then UnregisterEventHandler(SystemData.Events.LOADING_END, "PartyAdWindow.InitLobby") end
    if installed and DoesWindowExist(GATE) then DestroyWindow(GATE) end
    if built and DoesWindowExist(PAGE) then DestroyWindow(PAGE) end
    installed, built, waiting, retired = false, false, false, false
end
