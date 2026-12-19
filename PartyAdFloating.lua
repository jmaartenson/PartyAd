-- Finder view switching, shared full-window placement, launcher and Compact view.
-- The compact strip and launcher never subscribe to chat or roster events.
local W = PartyAdWindow
local ui = W.ui
local b, f, m, l = W.name, ui.finder, ui.mini, ui.launcher
local ready, mini_built, changing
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

function W.OnFloatingLock()
    local name = SystemData.ActiveWindow.name
    local field = locks[name]
    if not field then
        return
    end
    PartyAd.saved[field] = not PartyAd.saved[field]
    WindowSetMovable(name, not PartyAd.saved[field])
    W.OnFloatingOver()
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
    local mode = status.mode == "seeking" and "LFG" or status.full and "Full" or "LFM"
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
    local lines = { "PartyAd " .. PartyAd.VERSION }
    if s.mode ~= "idle" then
        local state = s.mode == "seeking" and "Looking for a group" or "Recruiting"
        if not s.confirmed then
            state = s.pending and "Listing..." or "Listing unconfirmed"
        end
        lines[#lines + 1] = state .. "  /  " .. W.TimeLabel(s) .. " left"
    end
    if s.mode == "leading" then
        local role = PartyAd.finder_local_role
        local letter = role and PartyAd.finder.protocol.letter[role] or PartyAd.finder.local_role()
        if ui.roles[letter] then
            lines[#lines + 1] = "Your role  /  " .. ui.roles[letter]
        end
        lines[#lines + 1] = ui.activity(s.activity) .. "  /  " .. (s.size or 1) .. "/6"
        if s.full then
            lines[#lines + 1] = "Full. Finder reopens vacancies."
        end
        if not W.IsShowing() then
            lines[#lines + 1] = "Note updates, chat scanning and Auto Inviter are paused."
        end
    elseif s.mode == "seeking" then
        lines[#lines + 1] = ui.role_text(PartyAd.saved.finder_roles)
        for _, label in ipairs(paw_choices()) do
            lines[#lines + 1] = label
        end
    else
        lines[#lines + 1] = ui.connection() or "Click to open or close PartyAd."
    end
    lines[#lines + 1] = PartyAd.saved[locks[name]] and "Right-click to unlock." or "Drag to move. Right-click to lock."
    W.ShowWidgetTip(name, table.concat(lines, "\n"))
end

-- Compact actions. A stopped listing is a draft until Go LFG is clicked.
local function paw_quick()
    local F = PartyAd.finder
    if F.status().mode ~= "idle" then
        F.stop()
    elseif not PartyAd.saved.use_finder then
        W.ShowFinderSettings()
    elseif ui.connection() or #paw_choices() == 0 or PartyAd.saved.finder_roles == "" then
        W.ShowFinder()
    else
        ui.report(F.seek())
    end
    W.RefreshFinder("status")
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
    ui.link(m, "Less", 270, 30, 46, "-5m", function()
        W.AdjustTime(-5)
    end, "Remove five minutes.")
    ui.link(m, "More", 316, 30, 49, "+5m", function()
        W.AdjustTime(5)
    end, "Add five minutes.")
    ui.link(m, "Stop", 365, 30, 78, "Stop", paw_quick, function()
        if not PartyAd.saved.use_finder then
            return "Open Settings to enable Finder."
        end
        if ui.connection() then
            return "Open Finder to check the connection."
        end
        return PartyAd.finder.status().mode == "idle" and "List your selected roles and activities."
            or "Withdraw your listing. Stay in your party."
    end)
    -- Closing the strip is independent of the listing and the full windows.
    ui.bind(ui.make(m, "Close", "Button_DefaultWindowClose", 443, 24, 37, 37, true), function()
        WindowSetShowing(m, false)
    end, "Hide Compact view without stopping Finder. Use /partyad compact to reopen it.")
    mini_built = true
end

local function paw_mini_refresh(time_only)
    local s = PartyAd.finder.status()
    local idle = s.mode == "idle"
    local reason = idle and (not PartyAd.saved.use_finder and ui.finder_off_hint or ui.connection())
    local title = idle and "Off" or s.full and "Full" or s.mode == "leading" and "Recruiting" or "LFG"
    if not idle and not s.confirmed then
        title = s.pending and "Listing..." or "No echo"
    end
    ui.text(m .. "Title", title .. "  /  " .. W.TimeLabel(s), idle and ui.muted or ui.green)
    local seconds = idle and PartyAd.saved.finder_minutes * 60 or s.remaining or 0
    ui.action(m .. "Less", "-5m", reason or seconds <= 300)
    ui.action(m .. "More", "+5m", reason or seconds >= 14400)
    if time_only then
        return
    end
    local detail, action
    if s.mode == "leading" then
        detail = ui.activity(s.activity) .. "  /  " .. tostring(s.size or 1) .. "/6"
    else
        local list = paw_choices()
        local roles = PartyAd.saved.finder_roles
        if not PartyAd.saved.use_finder then
            detail, action = "Finder disabled", "Settings"
        elseif reason then
            detail = "Finder offline"
            action = "Open"
        elseif #list == 0 or roles == "" then
            detail = roles == "" and (#list == 0 and "Set up Finder" or "Choose roles") or "Choose activities"
            action = "Open"
        else
            local label = #list == 1 and list[1] or #list .. " activities"
            detail = ui.role_text(roles) .. "  /  " .. label
            if #detail > 26 then
                detail = roles .. "  /  " .. label
            end
        end
    end
    ui.text(m .. "Detail", detail, ui.ink)
    ui.action(m .. "Stop", idle and (action or "Go LFG") or "Stop", false, s.mode)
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
    if not ready then
        return
    end
    paw_hide_full()
    paw_mini()
    paw_mini_refresh(false)
    WindowSetShowing(m, true)
end

function W.CloseFullViews()
    if PartyAd.finder.status().mode ~= "idle" and ready then
        W.ShowMini()
    else
        paw_hide_full()
        if ready then
            WindowSetShowing(m, false)
        end
    end
end

function W.ShowFinder()
    if not ready then
        return
    end
    changing = true
    if W.IsShowing() then
        W.HideRecruit()
    end
    changing = false
    WindowSetShowing(m, false)
    if not W.FinderShowing() then
        paw_move(f, b)
        W.OpenFinder()
        WindowSetShowing(f, true)
    end
    paw_visible(true)
    W.RefreshFinder("show")
end

function W.RefreshFinder(reason)
    if not ready then
        return
    end
    local tick = reason == "time"
    paw_launcher(PartyAd.finder.status())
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
    if W.IsShowing() then
        W.EnterRecruit()
    end
end

function W.ShutdownFinder()
    if not ready then
        return
    end
    if W.FinderShowing() then
        paw_move(b, f)
    end
    W.ClearWidgetTip()
    ready = false
end
