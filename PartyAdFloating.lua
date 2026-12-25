-- Finder view switching, shared full-window placement, launcher and Compact view.
-- The compact strip and launcher never subscribe to chat or roster events.
local W = PartyAdWindow
local ui = W.ui
local b, f, m, l = W.name, ui.finder, ui.mini, ui.launcher
local ready, mini_built, changing, mini_tools
local locks = { [l] = "finder_launcher_locked", [m] = "finder_mini_locked" }
local positions = { [l] = "finder_launcher_position", [m] = "finder_mini_position" }

-- Use screen pixels to detect a drag. Store positions in scaled UI units.
local function paw_place(name, x, y, width, height)
    local sw, sh = WindowGetDimensions("Root")
    WindowClearAnchors(name)
    WindowAddAnchor(
        name,
        "topleft",
        "Root",
        "topleft",
        math.max(0, math.min(sw - width, x)),
        math.max(0, math.min(sh - height, y))
    )
end

local function paw_move(target, source)
    local x, y = WindowGetScreenPosition(source)
    local scale = WindowGetScale("Root")
    if scale and scale > 0 and x and y then
        paw_place(target, x / scale, y / scale, W.default_width, W.default_height)
    end
end

local function paw_restore(name, w, h)
    local pos = PartyAd.saved[positions[name]]
    if type(pos) == "table" and type(pos.x) == "number" and type(pos.y) == "number" then
        paw_place(name, pos.x, pos.y, w, h)
    end
    WindowSetMovable(name, not PartyAd.saved[locks[name]])
end

local pressed
function W.OnFloatingDown()
    local name = SystemData.ActiveWindow.name
    if not locks[name] then
        return
    end
    local cursor = SystemData.MousePosition or {}
    local x, y = WindowGetScreenPosition(name)
    pressed = { name = name, x = x, y = y, mx = cursor.x, my = cursor.y, anchor = { WindowGetAnchor(name, 1) } }
end

local function paw_dragged(a, c)
    return a and c and math.abs(a - c) > 4
end

function W.OnFloatingUp()
    local prev = pressed
    pressed = nil
    if not prev then
        return
    end
    local name = prev.name
    WindowSetMoving(name, false)
    local cursor = SystemData.MousePosition or {}
    local x, y = WindowGetScreenPosition(name)
    if
        paw_dragged(prev.x, x)
        or paw_dragged(prev.y, y)
        or paw_dragged(prev.mx, cursor.x)
        or paw_dragged(prev.my, cursor.y)
    then
        local scale = WindowGetScale("Root")
        if scale and scale > 0 and not PartyAd.saved[locks[name]] then
            local width, height = WindowGetDimensions(name)
            local pos = { x = x / scale, y = y / scale }
            PartyAd.saved[positions[name]] = pos
            paw_place(name, pos.x, pos.y, width, height)
        end
        return
    end
    local a = prev.anchor
    if a[1] then
        WindowClearAnchors(name)
        WindowAddAnchor(name, a[1], a[3], a[2], a[4], a[5])
    end
    W.HideWidgetTip()
    if W.IsShowing() or W.FinderShowing() then
        W.Hide()
    elseif PartyAd.finder.status().mode == "seeking" then
        W.ShowFinder()
    else
        W.Show()
    end
end

local function paw_toggle_lock(name)
    local field = locks[name]
    if not field then
        return
    end
    PartyAd.saved[field] = not PartyAd.saved[field]
    WindowSetMovable(name, not PartyAd.saved[field])
end

function W.OnFloatingLock()
    paw_toggle_lock(SystemData.ActiveWindow.name)
    W.OnFloatingOver()
end

-- A native menu callback runs with the menu item as the active window.
-- Use the launcher explicitly so Compact view keeps its independent lock.
local function paw_lock_launcher()
    paw_toggle_lock(l)
end

local function paw_enable_finder()
    PartyAd.finder.set_enabled(true)
end

local function paw_disable_finder()
    PartyAd.finder.set_enabled(false)
end

function W.OnLauncherMenu()
    local menu = EA_Window_ContextMenu
    if
        type(menu) ~= "table"
        or type(menu.CreateContextMenu) ~= "function"
        or type(menu.AddMenuItem) ~= "function"
        or type(menu.Finalize) ~= "function"
    then
        W.OnFloatingLock()
        return
    end
    W.HideWidgetTip()
    PartyAd.finder_channel.check_membership()
    local on = PartyAd.saved.use_finder
    local disable = PartyAd.finder.status().mode == "idle" and "Disable Finder" or "Disable Finder and delist"
    menu.CreateContextMenu(l)
    menu.AddMenuItem(ui.wide(on and disable or "Enable Finder"), on and paw_disable_finder or paw_enable_finder, false, true)
    menu.AddMenuItem(
        ui.wide("List Finder members"),
        PartyAd.finder_channel.list_members,
        not PartyAd.get_finder_channel_state().connected,
        true
    )
    menu.AddMenuItem(ui.wide(PartyAd.saved[locks[l]] and "Unlock icon" or "Lock icon"), paw_lock_launcher, false, true)
    menu.Finalize()
end

local function paw_choices()
    local list = {}
    for _, p in ipairs(PartyAd.finder.activities()) do
        if PartyAd.saved.finder_activities[p.key] then
            list[#list + 1] = p.text
        end
    end
    return list
end

-- Draw on the existing icon. Both labels pass all input through to
-- the launcher. Finder's one-second update is the only clock.
local overlay, last_time
local function paw_launcher(status)
    if not PartyAd.saved.finder_launcher then
        return
    end
    local active = status.mode ~= "idle"
    if overlay ~= active then
        overlay, last_time = active, nil
        WindowSetAlpha(l .. "Horn", active and 0.41 or 1)
        ui.show(l .. "Mode", active)
        ui.show(l .. "Countdown", active)
    end
    if not active then
        return
    end
    local mode = status.mode == "seeking" and "LFG" or status.full and "Full" or status.paused and "Idle" or "LFM"
    local tint = status.mode == "seeking" and ui.green or status.full and ui.gold or ui.blue
    if not status.confirmed then
        mode, tint = status.pending and "..." or "!", ui.gold
    end
    ui.text(l .. "Mode", mode, tint)
    local sec = math.max(0, math.floor(status.remaining or 0))
    local stamp = sec >= 3600 and -math.ceil(sec / 60) or sec
    if stamp ~= last_time then
        last_time = stamp
        local label = stamp < 0 and -stamp .. "m" or W.TimeLabel(status)
        ui.text(l .. "Countdown", label, sec <= 300 and ui.gold or ui.ink)
    end
end

function W.OnFloatingOver()
    local name = SystemData.ActiveWindow.name
    local s = PartyAd.finder.status()
    if name == m then
        W.ShowWidgetTip(m, s.mode == "seeking" and "Open Find a group." or "Open Recruit players.", nil, ui.blue)
        return
    end
    local lines = { colors = {} }
    local channel = PartyAd.get_finder_channel_state()
    if s.mode ~= "idle" then
        local state = s.mode == "seeking" and "Looking for a group" or s.paused and "Not recruiting" or "Recruiting"
        if not s.confirmed then
            state = s.pending and "Listing..." or "Listing unconfirmed"
        end
        ui.tip_line(lines, state .. "  /  " .. W.TimeLabel(s) .. " left", ui.gold)
    end
    if s.mode == "leading" then
        local role = PartyAd.get_party_self_role()
        local letter = PartyAd.finder.protocol.letter[role == "auto" and PartyAd.get_detected_self_role() or role]
        if ui.roles[letter] then
            ui.tip_line(lines, "Your role  /  " .. ui.roles[letter], ui.role_color(letter))
        end
        lines[#lines + 1] = ui.activity(s.activity) .. "  /  " .. (s.size or 1) .. "/6"
        if s.full then
            lines[#lines + 1] = "Full. Finder will list any open spots."
        end
    elseif s.mode == "seeking" then
        local roles = PartyAd.saved.finder_roles
        ui.tip_line(lines, #roles > 1 and ui.role_hint(roles, true) or ui.role_text(roles), ui.role_color(roles:sub(1, 1)))
        for _, label in ipairs(paw_choices()) do
            lines[#lines + 1] = label
        end
    else
        if PartyAd.recruit_state then
            ui.tip_line(lines, PartyAd.get_purpose(true), ui.gold)
        end
        if channel.state == "waiting" then
            local help = PartyAd.finder_channel.full_help()
            if help then
                for i, line in ipairs(help) do
                    local color = i == 1 and ui.gold or line:find("/channel", 1, true) and ui.blue or ui.ink
                    ui.tip_line(lines, W.PlainChat(line), color)
                end
            else
                ui.tip_line(lines, ui.connection(), ui.gold)
            end
        elseif channel.state == "failed" then
            ui.tip_line(lines, ui.connection(), ui.red)
            ui.tip_line(lines, "Type /partyad finder retry to reconnect.", ui.blue)
        elseif not PartyAd.recruit_state then
            ui.tip_line(lines, ui.connection() or "Click to open or close the window.", ui.gold)
        end
    end
    if PartyAd.recruit_state == "paused" then
        ui.tip_line(lines, "Note updates and auto-invites are paused.", ui.gold)
    end
    ui.tip_line(lines, PartyAd.saved[locks[l]] and "Right-click for Finder options or to unlock."
        or "Drag to move. Right-click for Finder options.", ui.muted)
    W.ShowWidgetTip(name, lines)
end

-- Compact view represents a live listing or an explicit recruiting session.
local function paw_purpose()
    local key = PartyAd.get_purpose_mode()
    return key == PartyAd.PURPOSE_CUSTOM_KEY and PartyAd.get_purpose() or ui.activity(key)
end

function W.CanCompact()
    return PartyAd.finder.status().mode ~= "idle" or (PartyAd.recruit_state ~= nil and PartyAd.get_purpose() ~= "")
end

function W.StartListedRecruiting()
    if ready and not PartyAd.recruit_state and (W.IsShowing() or W.FinderShowing() or WindowGetShowing(m)) then
        PartyAd.set_recruit_state("active")
    end
end

local function paw_stop()
    if PartyAd.finder.status().mode ~= "idle" then
        PartyAd.finder.stop()
    elseif PartyAd.recruit_state then
        PartyAd.set_recruit_state(nil)
    end
    W.Show()
end

local mini_group, privacy_hint, missing_hint, mini_event
-- Compact only needs membership changes while the LFG action is visible.
function W.OnCompactChannels()
    local available = PartyAd.is_in_lfg_channel()
    ui.action(m .. "Advertise", "Advertise in LFG", not available and PartyAd.LFG_CHANNEL_REQUIRED_NOTE)
    return available
end
local function paw_compact_channels(on)
    local event = on and SystemData.Events.CHANNEL_NAMES_UPDATED or nil
    if mini_event == event then return end
    if mini_event then UnregisterEventHandler(mini_event, "PartyAdWindow.OnCompactChannels") end
    mini_event = event
    if event then
        RegisterEventHandler(event, "PartyAdWindow.OnCompactChannels")
        W.OnCompactChannels()
    end
end
function W.OnCompactHidden()
    paw_compact_channels(false)
    W.CheckRecruitClose()
end
local function paw_mini()
    if mini_built then
        return
    end
    ui.fill(m, "Base", 4, 4, 472, 72, 18, 21, 26)
    ui.make(m, "Edge", "FullResizeImage_DefaultFrame", 0, 0, 480, 88)
    ui.image(m, "Horn", 16, 18, 42, "PartyAd_Horn")
    ui.label(m, "Title", 65, 13, 204, "", ui.green)
    ui.label(m, "Detail", 65, 40, 204, "", ui.ink, ui.small)
    ui.label(m, "Mode", 65, 13, 55, "", ui.blue)
    ui.label(m, "Timer", 308, 13, 78, "", ui.green, ui.small, "center")
    ui.image(m, "Privacy", 65, 38, 24)
    ui.label(m, "PartySize", 90, 38, 34, "", ui.gold, ui.small, "center")
    ui.label(m, "Missing", 128, 38, 175, "", ui.ink, ui.small, "leftcenter")
    ui.bind(m .. "Privacy", nil, function()
        return privacy_hint
    end)
    ui.bind(m .. "Missing", nil, function()
        return missing_hint
    end)
    ui.build_tools(m)
    ui.fill(m, "ToolsLine", 18, 68, 442, 1, 68, 73, 82)
    ui.link(m, "Advertise", 298, 72, 160, "Advertise in LFG", function()
        if W.CompactShowing() and W.CanCompact() and PartyAd.finder.status().mode ~= "seeking" then
            if not PartyAd.advertise_lfg(nil, true) then W.OnCompactChannels() end
        end
    end, function()
        local text, problem = PartyAd.build_advertise_text()
        return problem or { "Post once in LFG", W.PlainChat(text), colors = { ui.gold, ui.ink } }
    end, ui.small)
    ui.link(m, "Less", 270, 30, 43, "-5m", function()
        W.AdjustTime(-5)
    end, "Remove 5 minutes.")
    ui.link(m, "More", 316, 30, 46, "+5m", function()
        W.AdjustTime(5)
    end, "Add 5 minutes.")
    ui.link(m, "Stop", 392, 30, 51, "Stop", paw_stop, ui.stop_hint)
    ui.bind(ui.make(m, "Close", "Button_DefaultWindowClose", 443, 24, 37, 37, true), function()
        if PartyAd.finder.status().mode == "idle" then
            W.CloseFullViews()
        else
            WindowSetShowing(m, false)
        end
    end, function()
        if PartyAd.finder.status().mode == "idle" then
            return "Close and stop recruiting."
        end
        if PartyAd.recruit_state == "active" then
            return "Hide and pause recruiting tools. Stay listed."
        end
        return "Hide and stay listed."
    end)
    mini_built = true
end

local function paw_refresh_mini_tools(group)
    local show = ui.refresh_tools(m) or group
    ui.show(m .. "Advertise", group)
    paw_compact_channels(group)
    if show == mini_tools then
        return
    end
    mini_tools = show
    ui.show(m .. "ToolsLine", show)
    local height = show and 120 or 88
    WindowSetDimensions(m, 480, height)
    WindowSetDimensions(m .. "Base", 472, height - 16)
    WindowSetDimensions(m .. "Edge", 480, height)
    if show then
        local x, y = WindowGetScreenPosition(m)
        local scale = WindowGetScale("Root")
        if x and y and scale and scale > 0 then
            paw_place(m, x / scale, y / scale, 480, height)
        end
    end
end

-- The party row uses the same visibility and role data as Recruit. No
-- roster reads, resizing or role formatting belong on the countdown path.
local function paw_compact_group(s)
    local manual = s.mode == "idle"
    local needs = not manual and s.own and s.own.needs or PartyAd.finder.current_needs()
    local size = manual and 6 - needs.spots or s.size
    local icon, hint = ui.privacy(6 - size)
    privacy_hint = hint:match("^[^.]+%.") or hint
    ui.set_icon(m .. "Privacy", icon, icon == 370 and 64 or 32)
    ui.text(m .. "PartySize", size .. "/6", ui.gold)
    local full = size == 6
    local open = not full and (needs.tank + needs.healer + needs.dps + (needs.carry or 0)) > 0
    local purpose = manual and paw_purpose() or ui.activity(s.activity)
    ui.text(m .. "Mode", open and "LFM" or "Group", open and ui.blue or ui.muted)
    ui.text(m .. "Title", ui.fit(m .. "Title", purpose, 163), ui.gold)
    local missing = full and "Full" or not open and "No open roles" or ui.needs(needs, 6)
    ui.text(m .. "Missing", missing, open and ui.ink or ui.muted)
    missing_hint = open and "Need " .. ui.needs(needs) or missing
end

local function paw_mini_refresh(time_only)
    local s = PartyAd.finder.status()
    local manual, group = s.mode == "idle", s.mode ~= "seeking"
    if not time_only then
        if not W.CanCompact() then
            WindowSetShowing(m, false)
            return
        end
        paw_refresh_mini_tools(group)
        ui.show(m .. "Less", not manual)
        ui.show(m .. "More", not manual)
        ui.show(m .. "Timer", group and not manual)
        ui.action(m .. "Stop", "Stop", false, s.mode)
        if mini_group ~= group then
            mini_group = group
            ui.show(m .. "Mode", group)
            WindowClearAnchors(m .. "Title")
            WindowSetDimensions(m .. "Title", group and 166 or 204, 26)
            WindowAddAnchor(m .. "Title", "topleft", m, "topleft", group and 120 or 65, 13)
            ui.show(m .. "Detail", not group)
            ui.show(m .. "PartySize", group)
            ui.show(m .. "Missing", group)
            ui.show(m .. "Privacy", group)
            for _, key in ipairs({ "Less", "More" }) do
                WindowClearAnchors(m .. key)
                local x = group and (key == "Less" and 303 or 346) or (key == "Less" and 270 or 316)
                WindowAddAnchor(m .. key, "topleft", m, "topleft", x, group and 39 or 30)
            end
            WindowClearAnchors(m .. "Stop")
            WindowAddAnchor(m .. "Stop", "topleft", m, "topleft", group and 392 or 378, 30)
        end
        if group then
            paw_compact_group(s)
        else
            local list, roles = paw_choices(), PartyAd.saved.finder_roles
            local label = #list == 1 and list[1] or #list .. " activities"
            local detail = ui.role_text(roles) .. "  /  " .. label
            if #detail > 26 then
                detail = roles .. "  /  " .. label
            end
            ui.text(m .. "Detail", detail, ui.ink)
        end
    end
    if manual then
        return
    end
    local time = s.confirmed and W.TimeLabel(s) or s.pending and "Listing..." or "Unconfirmed"
    local color = s.confirmed and ui.green or ui.gold
    if group then
        ui.text(m .. "Timer", time, color)
    else
        ui.text(m .. "Title", "LFG  /  " .. time, color)
    end
    ui.timer_actions(m, s.remaining or 0)
end

-- Only a full view or an active listing needs ongoing finder updates.
local function paw_visible(value)
    if PartyAd.finder.set_visible then
        PartyAd.finder.set_visible(value)
    end
end

function W.FinderShowing()
    return ready and WindowGetShowing(f) or false
end

function W.CompactShowing()
    return ready and mini_built and WindowGetShowing(m)
end

function W.RefreshRecruitTools()
    if not ready then
        return
    end
    if W.IsShowing() then
        ui.refresh_tools(b)
    elseif W.FinderShowing() then
        ui.refresh_tools(f)
    elseif mini_built and WindowGetShowing(m) then
        paw_mini_refresh(false)
    end
end

function W.CheckRecruitClose()
    if not ready or changing or W.IsShowing() or W.FinderShowing() or WindowGetShowing(m) then
        return
    end
    if PartyAd.recruit_state then
        PartyAd.set_recruit_state(PartyAd.finder.status().mode == "leading" and "paused" or nil)
    end
end

function W.EnterRecruit()
    if not ready then
        return
    end
    if W.FinderShowing() then
        paw_move(b, f)
        WindowSetShowing(f, false)
    end
    WindowSetShowing(m, false)
    W.BuildRecruit()
    ui.refresh_tools(b)
    paw_visible(true)
end

function W.LeaveRecruit()
    if not ready then
        return
    end
    W.ClearWidgetTip()
    W.ResetRecruit()
    if not changing and not W.FinderShowing() then
        paw_visible(false)
    end
    W.CheckRecruitClose()
end

local function paw_hide_full()
    W.ClearWidgetTip()
    if W.FinderShowing() then
        paw_move(b, f)
        WindowSetShowing(f, false)
    end
    if W.IsShowing() then
        W.HideRecruit()
    end
    paw_visible(false)
end

function W.ShowMini()
    if not ready or not W.CanCompact() then
        return
    end
    changing = true
    paw_hide_full()
    paw_mini()
    paw_mini_refresh(false)
    WindowSetShowing(m, true)
    if PartyAd.recruit_state then
        PartyAd.register_runtime_events()
    end
    changing = false
end

local function paw_close_views()
    paw_hide_full()
    if ready then
        WindowSetShowing(m, false)
    end
end

-- Only closing the last manual recruiting view needs a confirmation.
-- Listing changes and tab switches never go through this dialog.
local close_pending
local function paw_confirm_close()
    if close_pending then
        return
    end
    local owner = W.IsShowing() and b or W.FinderShowing() and f or m
    local function cancel()
        close_pending = nil
    end
    local function stop()
        close_pending = nil
        if ready and WindowGetShowing(owner) and PartyAd.recruit_state and PartyAd.finder.status().mode == "idle" then
            paw_close_views()
        end
    end
    if DialogManager and type(DialogManager.MakeTwoButtonDialog) == "function" then
        close_pending = true
        local ok, shown = pcall(
            DialogManager.MakeTwoButtonDialog,
            ui.wide("Close this window and stop recruiting?"),
            ui.wide("Stop"),
            stop,
            ui.wide("Cancel"),
            cancel,
            nil,
            nil,
            nil,
            nil,
            DialogManager.TYPE_MODAL
        )
        if ok and shown ~= false then
            return
        end
        close_pending = nil
    end
    PartyAd.print("Stop recruiting before closing this window.")
end

function W.CloseFullViews()
    if ready and PartyAd.finder.status().mode ~= "idle" then
        W.ShowMini()
    elseif ready and PartyAd.recruit_state then
        paw_confirm_close()
    else
        paw_close_views()
    end
end

function W.ShowFinder()
    if not ready then
        return
    end
    W.settings_draft = nil
    changing = true
    if W.IsShowing() then
        W.HideRecruit()
    end
    WindowSetShowing(m, false)
    if not W.FinderShowing() then
        paw_move(f, b)
        W.OpenFinder()
        WindowSetShowing(f, true)
    end
    changing = false
    paw_visible(true)
    W.RefreshFinder("show")
end

function W.RefreshFinder(reason)
    if not ready then
        return
    end
    local tick = reason == "time"
    if reason == "status" and W.SyncLobby then W.SyncLobby() end
    paw_launcher(PartyAd.finder.status())
    if not tick and W.FinderShowing() then
        ui.refresh_tools(f)
    end
    if W.FinderShowing() then
        W.DrawFinder(tick)
    elseif W.IsShowing() then
        if tick then
            W.RefreshCandidateTimes()
        else
            W.RefreshRecruit()
        end
    elseif mini_built and WindowGetShowing(m) then
        paw_mini_refresh(tick)
    end
end

function W.InitializeFinderUi()
    if ready then
        return
    end
    paw_restore(l, 58, 58)
    paw_restore(m, 480, 88)
    ui.image(l, "Badge", 0, 0, 58, "PartyAd_HornBadge")
    ui.image(l, "Horn", 9, 9, 40, "PartyAd_Horn")
    ui.image(l, "Ring", 0, 0, 58, "EA_RoundFrame")
    ui.label(l, "Mode", 0, 6, 58, "", ui.green, ui.small, "center", 19)
    ui.label(l, "Countdown", 0, 30, 58, "", ui.ink, ui.small, "center", 20)
    paw_launcher(PartyAd.finder.status())
    WindowSetShowing(l, PartyAd.saved.finder_launcher ~= false)
    ui.label("Root", "PartyAdNameMeasure", 0, 0, 840, "", ui.ink, ui.font)
    WindowSetShowing("RootPartyAdNameMeasure", false)
    ready = true
    if W.InitLobby then W.InitLobby() end
    if W.IsShowing() then
        W.EnterRecruit()
    end
end

function W.ShutdownFinder()
    if W.ShutdownLobby then W.ShutdownLobby() end
    paw_compact_channels(false)
    if not ready then
        return
    end
    if W.FinderShowing() then
        paw_move(b, f)
    end
    W.ClearWidgetTip()
    ready = false
end
