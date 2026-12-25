-- Reusable native controls for PartyAd. Allocate once on first use and
-- cache presentation state so unchanged rows do not write to the client.
local W = PartyAdWindow
W.default_width, W.default_height = 878, 748
W.footer_y = W.default_height - 56 - 55 - 10 -- body origin, footer, bottom margin
local ui = {
    gold = { 249, 200, 112 },
    ink = { 238, 239, 243 },
    muted = { 185, 192, 201 },
    dim = { 145, 151, 162 },
    green = { 155, 221, 149 },
    blue = { 140, 190, 255 },
    hover = { 190, 220, 255 },
    red = { 241, 148, 118 },
    small = "font_default_text_small",
    font = "font_default_text",
    heading = "font_default_war_heading",
    finder = "PartyAdFinderWindow",
    launcher = "PartyAdLauncher",
    mini = "PartyAdMini",
    finder_off_hint = "Open Settings, tick Enable Finder and save.",
    roles = PartyAd.finder.role_names,
    role_text = PartyAd.finder.role_text,
    activities = PartyAd.finder.activity_text,
}
W.ui = ui
local controls = {}

-- Names and labels.
function ui.wide(value)
    if type(value) == "wstring" then
        return value
    end
    return towstring(tostring(value or ""))
end

function ui.role_color(letter)
    if letter == "C" then
        return ui.gold
    end
    if letter == "H" then
        return ui.green
    end
    if letter == "T" then
        return ui.blue
    end
    if letter == "D" then
        return ui.red
    end
    return ui.muted
end

-- A suggested role can differ from the player's first choice.
local role_actions = { T = "tank", H = "heal", D = "DPS" }
function ui.role_hint(roles, mine)
    if #roles < 2 then
        return "Offered: " .. ui.role_text(roles)
    end
    local first = ui.roles[roles:sub(1, 1)]
    local other = role_actions[roles:sub(2, 2)]
    if #roles == 3 then
        other = other .. " or " .. role_actions[roles:sub(3, 3)]
    end
    if mine then
        return "You prefer " .. first .. " and can also " .. other .. "."
    end
    return "Prefers " .. first .. ", can also " .. other .. "."
end

function ui.activity(key)
    local preset = PartyAd.find_purpose_preset(key)
    return preset and preset.text or ""
end

function ui.age(row)
    local sec = PartyAd.finder.age(row)
    if type(sec) ~= "number" then
        return ""
    end
    if sec < 60 then
        return math.floor(sec) .. "s"
    end
    return math.floor(sec / 60) .. "m"
end

function ui.needs(needs, openings)
    if not needs then
        return ""
    end
    local items, total = {}, 0
    for _, k in ipairs({ "tank", "healer", "dps" }) do
        local n = needs[k] or 0
        if n > 0 then
            local role = ui.roles[k:sub(1, 1):upper()]
            if openings == 1 then
                items[#items + 1] = role
            elseif openings then
                items[#items + 1] = n .. role:sub(1, 1)
            else
                items[#items + 1] = n .. " " .. role .. (n > 1 and role ~= "DPS" and "s" or "")
            end
            total = total + n
        end
    end
    local carry = needs.carry or 0
    if carry > 0 then
        local label = needs.anything and "Anything" or "Carry"
        if openings then
            if carry > 1 then label = carry .. " " .. label end
        else
            label = PartyAd.format_spots(carry, needs.anything) .. (needs.anything and "" or " (any role)")
        end
        items[#items + 1] = label
        total = total + carry
    end
    if openings and total > openings then
        if carry > 0 then return openings == 1 and items[#items] or openings .. " spots" end
        if openings == 1 then
            return #items == 3 and "Any role" or table.concat(items, " / ")
        end
        return openings .. " spots"
    end
    if openings and carry > 0 and #items == 4 then return table.concat(items, " ") end
    return table.concat(items, openings and "  " or ", ")
end

-- Party visibility comes from the current roster, independently of Finder.
function ui.privacy(spots)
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

function ui.personal(group)
    local s = PartyAd.finder.status()
    if not s.confirmed or not s.own then
        return
    end
    if group then
        if s.mode == "leading" and s.own.kind == "LFM" then
            return s.own
        end
    elseif s.mode == "seeking" and s.own.kind == "LFG" and PartyAd.finder.solo() then
        return s.own
    end
end

-- Each native row carries its own color, independent of player-supplied text.
function ui.tip_line(lines, text, color)
    if not text or text == "" then return end
    lines[#lines + 1] = text
    lines.colors[#lines] = color
end

function ui.row_info(row, discovered, group)
    if not row then
        return ""
    end
    local details = { row.name }
    if row.career and row.career ~= "" then
        details[#details + 1] = row.career
    end
    if row.level then
        details[#details + 1] = "CR " .. row.level
    end
    local rr = row.rr or (row.source ~= "LFG" and PartyAd.get_autoband_rr(row.name))
    if rr then
        details[#details + 1] = "RR " .. rr
    end
    local lines = { colors = {} }
    local inferred = row.source == "LFG" and ui.roles[row.role]
    -- A chat-only name is already present in the captured message.
    if #details > 1 or row.source ~= "LFG" or not row.candidate then
        ui.tip_line(lines, table.concat(details, "  /  "), ui.gold)
    end
    -- Keep inferred roles distinct from the player's Finder choices.
    if inferred then
        ui.tip_line(lines, inferred .. " (from chat)", ui.role_color(row.role))
    elseif row.roles then
        ui.tip_line(lines, ui.role_hint(row.roles, row.mine), ui.role_color(row.roles:sub(1, 1)))
    end
    if group then
        local need = row.size == 6 and "Full. Check back if a spot opens."
            or row.openings == 0 and "The leader isn't asking for any roles."
            or "Needs " .. ui.needs(row.needs)
        ui.tip_line(lines, ui.activity(row.activity) .. "  /  " .. need, row.size == 6 and ui.muted or ui.ink)
        ui.tip_line(lines, PartyAd.minimums.text(row.needs), ui.blue)
        if row.needs.experience then ui.tip_line(lines, PartyAd.experience.wanted[row.needs.experience], ui.gold) end
    elseif row.selected then
        local label = discovered and not row.mine and "Finder: " or "Looking for "
        local runs = row.experience and PartyAd.experience.activities(row.selected, row.experience) or ui.activities(row)
        ui.tip_line(lines, label .. runs, ui.ink)
    end
    if row.mine then
        ui.tip_line(lines, "Your listing  /  " .. W.TimeLabel(PartyAd.finder.status()) .. " left", ui.muted)
        return lines
    end
    if not discovered then
        local source = row.source
        local age = ui.age(row)
        if age ~= "" then
            source = (source and source .. "  /  " or "") .. "Updated " .. age .. " ago"
        end
        ui.tip_line(lines, source, ui.muted)
        if row.stale then
            ui.tip_line(lines, "This listing may have expired. Wait for the next update.", ui.red)
        end
    end
    if row.candidate then
        ui.tip_line(lines, W.CandidateHistory(row.candidate, discovered and 1 or nil), #lines == 0 and ui.ink or ui.muted)
    end
    if #lines == 0 then return row.name end
    return lines
end

-- Cache each label's most recent fit. Elide only display text. A UTF-8 client
-- uses byte lengths for narrow strings, so never slice the original name.
function ui.fit(key, name, width)
    local entry = controls[key]
    if entry.input == name then
        return entry.fitted
    end
    local text = ui.wide(name)
    local probe = "RootPartyAdNameMeasure"
    LabelSetText(probe, text)
    if LabelGetTextDimensions(probe) > width then
        local length = wstring.len(text)
        repeat
            length = length - 1
            local shorter = wstring.sub(text, 1, length) .. ui.wide("...")
            LabelSetText(probe, shorter)
            if LabelGetTextDimensions(probe) <= width then
                text = shorter
                break
            end
        until length <= 0
    end
    entry.input, entry.fitted = name, text
    return text
end

-- A click that spans a row replacement must never act on the new player.
local pressed, identity, pressed_text
local function paw_current()
    local name = SystemData.ActiveWindow and SystemData.ActiveWindow.name
    return name, controls[name]
end

function W.OnWidgetDown()
    local name, entry = paw_current()
    if entry and not entry.disabled then
        pressed, identity, pressed_text = name, entry.identity, entry.text
    end
end

function W.OnWidgetClick()
    local name, entry = paw_current()
    local valid = entry
        and not entry.disabled
        and pressed == name
        and identity == entry.identity
        and pressed_text == entry.text
    pressed, identity, pressed_text = nil, nil, nil
    if valid and entry.visible ~= false then
        entry.checked = nil
        W.ClearWidgetTip()
        entry.click()
    end
end

local function paw_color(name, c)
    if controls[name].icon then
        WindowSetTintColor(name, c[1], c[2], c[3])
    else
        LabelSetTextColor(name, c[1], c[2], c[3])
    end
end

local hot
function W.OnWidgetOver()
    local name, entry = paw_current()
    if not entry then
        return
    end
    hot = name
    if entry.link and not entry.disabled then
        paw_color(name, ui.hover)
    end
    local hint = entry.disabled_hint or entry.hint
    if type(hint) == "function" then
        hint = hint()
    end
    if hint and hint ~= "" then
        local color = entry.disabled_hint and ui.red or entry.click and ui.blue or ui.gold
        W.ShowWidgetTip(name, hint, entry.row, color, entry.click and ui.blue or ui.ink)
    end
end

function W.ClearWidgetTip()
    if hot then
        local entry = controls[hot]
        if entry and entry.link then
            paw_color(hot, entry.color or ui.blue)
        end
        W.HideWidgetTip()
        hot = nil
    end
end

-- Native widgets.
local function paw_control(name)
    local item = controls[name]
    if not item then
        item = {}
        controls[name] = item
    end
    return item
end

function ui.bind(name, click, hint, link, row)
    WindowSetHandleInput(name, true)
    local entry = paw_control(name)
    entry.click, entry.hint, entry.link, entry.row = click, hint, link, row
    if click then
        WindowRegisterCoreEventHandler(name, "OnLButtonDown", "PartyAdWindow.OnWidgetDown")
        WindowRegisterCoreEventHandler(name, "OnLButtonUp", "PartyAdWindow.OnWidgetClick")
    end
    if link or hint then
        WindowRegisterCoreEventHandler(name, "OnMouseOver", "PartyAdWindow.OnWidgetOver")
        WindowRegisterCoreEventHandler(name, "OnMouseOverEnd", "PartyAdWindow.ClearWidgetTip")
    end
end

function ui.show(name, on)
    local entry = paw_control(name)
    if entry.visible == on then
        return
    end
    if not on and hot == name then
        W.ClearWidgetTip()
    end
    entry.visible = on
    WindowSetShowing(name, on)
end

function ui.text(name, text, color)
    local entry = paw_control(name)
    if entry.text ~= text then
        entry.text = text
        if entry.button then
            ButtonSetText(name, ui.wide(text))
        else
            LabelSetText(name, ui.wide(text))
        end
    end
    if color and entry.color ~= color then
        entry.color = color
        if hot ~= name or not entry.link or entry.disabled then
            paw_color(name, color)
        end
    end
end

-- A reason disables the control and replaces its usual tooltip. Reset a
-- held click if the connection changes between mouse down and mouse up.
local function paw_disabled(name, entry, disabled)
    local reason = type(disabled) == "string" and disabled or nil
    local off = disabled == true or reason ~= nil
    if entry.disabled ~= off or entry.disabled_hint ~= reason then
        if hot == name then
            W.ClearWidgetTip()
        end
        if pressed == name then
            pressed, identity, pressed_text = nil, nil, nil
        end
        if entry.disabled ~= off and (entry.button or entry.checkbox) then
            ButtonSetDisabledFlag(name, off)
        end
        entry.disabled, entry.disabled_hint = off, reason
    end
    return off
end

function ui.action(name, text, disabled, id, color)
    local entry = controls[name]
    local off = paw_disabled(name, entry, disabled)
    if entry.identity ~= id and hot == name then
        W.ClearWidgetTip()
    end
    entry.identity = id
    if entry.button then
        ui.text(name, text)
    else
        ui.text(name, text, off and ui.dim or color or ui.blue)
    end
end

function ui.checkbox(name, on, disabled)
    local entry = paw_control(name)
    entry.checkbox = true
    paw_disabled(name, entry, disabled)
    if entry.caption then
        ui.action(entry.caption, controls[entry.caption].text, disabled, nil, entry.caption_color)
    end
    if entry.checked ~= on then
        entry.checked = on
        ButtonSetPressedFlag(name, on)
    end
end

function ui.make(parent, key, template, x, y, w, h, active)
    local name = parent .. key
    CreateWindowFromTemplate(name, template == "Panel" and "PartyAdPanel" or "EA_" .. template, parent)
    WindowClearAnchors(name)
    WindowSetDimensions(name, w, h)
    -- Top-level content shares the XML body's origin. Children of panels
    -- and title controls keep their own coordinates.
    local anchor = parent
    if (parent == W.name or parent == ui.finder) and y >= 37 and template ~= "Button_Tab" then
        anchor = parent .. "Body"
    end
    WindowAddAnchor(name, "topleft", anchor, "topleft", x, y)
    WindowSetHandleInput(name, active == true)
    WindowSetShowing(name, true)
    return name
end

function ui.fill(parent, key, x, y, w, h, r, g, b)
    local name = ui.make(parent, key, "FullResizeImage_TintableSolidBackground", x, y, w, h)
    WindowSetTintColor(name, r, g, b)
    return name
end

-- Section lines meet the inside of the frame or the common column divider.
local FRAME_INSET, COLUMN_X, BAND_BOTTOM = 7, 418, 91
function ui.section_line(parent, key, y, side)
    local left = side == "right" and COLUMN_X + 1 or FRAME_INSET
    local right = side == "left" and COLUMN_X or W.default_width - FRAME_INSET
    ui.make(parent, key, "HorizontalResizeImage_DefaultSeparatorMiddle", left, y, right - left, 8)
end

function ui.column_line(parent, key, bottom)
    ui.fill(parent, key, COLUMN_X, BAND_BOTTOM, 1, bottom - BAND_BOTTOM, 69, 76, 86)
end

function ui.full_frame(parent)
    -- Match the side insets so the background meets the bottom trim.
    ui.fill(parent, "Base", FRAME_INSET, 24, W.default_width - 2 * FRAME_INSET, W.default_height - 24 - FRAME_INSET, 14, 15, 19)
    ui.make(parent, "Edge", "FullResizeImage_DefaultFrame", 0, 25, W.default_width, W.default_height - 25)
end

-- Keep the public preview separate from the Finder actions in the footer.
function ui.ad_panel(parent)
    local height = parent == W.name and 66 or 88
    local y = W.footer_y - height - (parent == W.name and 8 or 12)
    ui.fill(parent, "AdPanel", 11, y, W.default_width - 22, height, 24, 28, 35)
    ui.fill(parent, "AdAccent", 11, y, 3, height, 78, 126, 174)
    return y
end

function ui.label(parent, key, x, y, w, text, color, font, align, h)
    local name = ui.make(parent, key, "Label_DefaultText", x, y, w, h or 26)
    LabelSetWordWrap(name, h ~= nil and h > 32)
    LabelSetFont(name, font or ui.font, 0)
    LabelSetTextAlign(name, align or "left")
    ui.text(name, text or "", color or ui.ink)
    return name
end

function ui.link(parent, key, x, y, w, text, fn, hint, font, align)
    local name = ui.label(parent, key, x, y, w, text, ui.blue, font or ui.font, align or "center")
    ui.bind(name, fn, hint, true)
    return name
end

function ui.button(parent, key, x, y, w, text, fn, hint)
    local name = ui.make(parent, key, "Button_DefaultResizeable", x, y, w, 40, true)
    paw_control(name).button = true
    ui.bind(name, fn, hint)
    ui.text(name, text)
    return name
end

function ui.check(parent, key, x, y, w, text, fn, hint, color)
    local name = ui.make(parent, key, "Button_DefaultCheckBox", x, y, 22, 22, true)
    ButtonSetStayDownFlag(name, true)
    ui.bind(name, fn, hint)
    local label = ui.label(parent, key .. "Label", x + 27, y + 1, w - 27, text, color)
    ui.bind(label, fn, hint, false, name)
    controls[name].caption, controls[name].caption_color = label, color or ui.ink
end

function ui.set_icon(name, id, dim, color)
    local entry = paw_control(name)
    if entry.icon ~= id then
        local texture, x, y = id, 0, 0
        if type(id) == "number" then
            texture, x, y = GetIconData(id)
        end
        DynamicImageSetTexture(name, texture, x, y)
        DynamicImageSetTextureDimensions(name, dim or 64, dim or 64)
        entry.icon = id
    end
    if color and entry.color ~= color then
        entry.color = color
        if hot ~= name then paw_color(name, color) end
    end
end

function ui.portrait(name, row)
    local id = tonumber(row.icon)
    if not id and row.career_line and Icons and Icons.GetCareerIconIDFromCareerLine then
        id = Icons.GetCareerIconIDFromCareerLine(row.career_line)
    end
    ui.set_icon(name, id or 370, id and id >= 20180 and id <= 20203 and 32 or 64)
end

function ui.image(parent, key, x, y, size, texture)
    local n = ui.make(parent, key, "ActionButtonGroup_Default_IconTemplate", x, y, size, size)
    if texture then
        ui.set_icon(n, texture)
    end
    return n
end

-- Use the same filled and empty stars as the scenario window.
function ui.preference_star(name, selected)
    local entry = controls[name]
    if entry.selected ~= selected then
        if hot == name then
            W.ClearWidgetTip()
        end
        entry.selected = selected
        DynamicImageSetTextureSlice(name, selected and "City-Rating-BIG-Star" or "City-Rating-BIG-Star-Slot")
    end
end

-- The Finder and Settings tabs share a shell. Only inactive tabs take clicks.
local FIRST_TAB_X, TAB_WIDTH, CORNER_INSET = 14, 203, 4
local function paw_tab(parent, key, title, index, selected, switch, help)
    local x = FIRST_TAB_X + (index - 1) * TAB_WIDTH
    local n = ui.make(parent, key, "Button_Tab", x, 46, TAB_WIDTH, 46, not selected)
    ButtonSetText(n, ui.wide(title))
    ButtonSetStayDownFlag(n, selected)
    ButtonSetPressedFlag(n, selected)
    if switch then
        ui.bind(n, switch, help)
        WindowSetHandleInput(n, not selected)
    end
end

function ui.settings_tab(active)
    local f = ui.finder
    ButtonSetPressedFlag(f .. "Finder", not active)
    ButtonSetPressedFlag(f .. "SettingsTab", active)
    WindowSetHandleInput(f .. "Finder", active)
    WindowSetHandleInput(f .. "SettingsTab", not active)
end

-- A quiet channel count belongs to the tab strip, outside listing totals.
function ui.member_count(parent)
    local name = parent .. "BodyMembers"
    if not controls[name] then
        return
    end
    local count = PartyAd.get_finder_channel_state().members
    ui.show(name, count ~= nil)
    if count then
        ui.text(name, count .. " connected")
    end
end
function W.RefreshMemberCount()
    if W.FinderShowing() then
        ui.member_count(ui.finder)
    elseif W.IsShowing() then
        ui.member_count(W.name)
    end
end

-- Both full windows use the same title controls and status band.
function ui.close_hint()
    local active = PartyAd.finder.status().mode ~= "idle"
    if PartyAd.recruit_state and not active then
        return "Close and stop recruiting."
    end
    if W.settings_draft then
        return active and "Discard unsaved settings and switch to Compact view."
            or "Close PartyAd and discard unsaved settings."
    end
    if active then
        return "Switch to Compact view."
    end
    return "Close PartyAd."
end

function ui.stop_hint()
    local mode = PartyAd.finder.status().mode
    if mode == "seeking" then
        return "Stop looking for a group."
    end
    if mode == "leading" then
        return "Stop recruiting and delist."
    end
    return "Stop recruiting."
end

function ui.less_hint()
    return PartyAd.finder.status().mode == "idle" and "Shorten the default listing by 5 minutes."
        or "Take 5 minutes off your current listing."
end

function ui.more_hint()
    return PartyAd.finder.status().mode == "idle" and "Extend the default listing by 5 minutes."
        or "Add 5 minutes to your current listing."
end

function ui.timer_actions(parent, seconds, reason)
    local mini = parent == ui.mini
    ui.action(parent .. "Less", mini and "-5m" or "-5 min", reason or (seconds <= 300 and "The minimum is 5 minutes."))
    ui.action(parent .. "More", mini and "+5m" or "+5 min", reason or (seconds >= 14400 and "The maximum is 4 hours."))
end

-- The same control pauses recruiting tools in every view. It never
-- changes saved choices, the public chat scan or a Finder listing.
local function paw_tool_names()
    local note = PartyAd.saved.use_auto_partynote
    local invite = PartyAd.saved.use_auto_inviter
        and (PartyAd.recruit_state == "paused" or PartyAd._auto_inviter ~= nil)
    if note and invite then
        return "Note + invites", "note updates and auto-invites"
    end
    if note then
        return "Auto-update note", "note updates"
    end
    if invite then
        return "Auto-invite", "auto-invites"
    end
end
local function paw_tools_tip()
    local _, tools = paw_tool_names()
    if tools then
        return (PartyAd.recruit_state == "paused" and "Resume " or "Pause ") .. tools .. "."
    end
end
local function paw_pause()
    if PartyAd.recruit_state then
        PartyAd.set_recruit_state(PartyAd.recruit_state == "paused" and "active" or "paused")
    end
end
function ui.build_tools(parent)
    local mini = parent == ui.mini
    local x, y = mini and 24 or 641, mini and 72 or 0
    local status = ui.label(parent, "RecruitStatus", x, y, mini and 163 or 148, "", ui.muted, ui.small, "leftcenter")
    local action =
        ui.link(parent, "Pause", mini and 191 or 790, y, mini and 86 or 74, "Pause", paw_pause, paw_tools_tip, ui.small)
    ui.bind(status, nil, function()
        if PartyAd.recruit_state == "paused" then
            return paw_tools_tip()
        end
        if not PartyAd.saved.use_auto_partynote then
            return "Invites players who whisper the key."
        end
        if PartyAd._auto_inviter then
            return "Auto-update note and Auto-invite are on."
        end
        return "Updates /partynote when you lead an open party."
    end)
    if not mini then
        for _, name in ipairs({ status, action }) do
            WindowClearAnchors(name)
            WindowAddAnchor(name, "topleft", parent, "topleft", name == status and x or 790, 56)
        end
    end
end

function ui.refresh_tools(parent)
    local name = parent .. "RecruitStatus"
    if not controls[name] then
        return false
    end
    if parent ~= ui.mini then
        local reason = not W.CanCompact() and "Start recruiting or list yourself in Finder first."
        ui.action(parent .. "Mini", "Compact view", reason)
    end
    local paused = PartyAd.recruit_state == "paused"
    local label = PartyAd.recruit_state and paw_tool_names()
    local show = label ~= nil
    ui.show(name, show)
    ui.show(parent .. "Pause", show)
    if show then
        ui.text(name, paused and "Paused" or label, paused and ui.gold or ui.muted)
        ui.action(parent .. "Pause", paused and "Resume" or "Pause", false, PartyAd.recruit_state)
    end
    return show
end

function ui.header(parent, width)
    if parent == ui.finder then
        ui.make(parent, "Body", "Panel", 0, 0, width, W.default_height - 56)
        WindowClearAnchors(parent .. "Body")
        WindowAddAnchor(parent .. "Body", "topleft", parent, "topleft", 0, 56)
    end
    paw_tab(
        parent,
        "Recruit",
        "Recruit players",
        1,
        parent == W.name,
        W.Show,
        "Recruit for your group, update your party note or post in LFG."
    )
    paw_tab(
        parent,
        "Finder",
        "Find a group",
        2,
        parent == ui.finder,
        W.ShowFinder,
        "Browse groups or list yourself for one or more activities."
    )
    local hint = "Open Settings."
    paw_tab(parent, "SettingsTab", "Settings", 3, false, W.ShowSettings, hint)
    local left = ui.make(parent, "TabTrimLeft", "Window_TabSeparatorLeftSide", 0, 0, FIRST_TAB_X - CORNER_INSET, 20)
    WindowClearAnchors(left)
    WindowAddAnchor(left, "bottomleft", parent .. "Recruit", "topright", 0, -6)
    local last_edge = FIRST_TAB_X + 3 * TAB_WIDTH
    local edge = ui.make(parent, "TabTrim", "Window_TabSeparatorRightSide", 0, 0, width - last_edge - CORNER_INSET, 20)
    WindowClearAnchors(edge)
    WindowAddAnchor(edge, "bottomright", parent .. "SettingsTab", "topleft", 0, -6)
    local members = ui.label(parent, "BodyMembers", 113, 6, 166, "", ui.muted, ui.small, "leftcenter")
    WindowSetLayer(members, Window.Layers.SECONDARY)
    ui.bind(members, nil, { "Finder users on your side, including you.", "Type /partyad who to see names.", colors = { ui.gold, ui.blue } })
    ui.member_count(parent)
    ui.build_tools(parent)
    ui.fill(parent, "Band", 11, 37, width - 22, 53, 31, 35, 43)
    ui.fill(parent, "BandLine", FRAME_INSET, BAND_BOTTOM - 1, width - 2 * FRAME_INSET, 1, 84, 89, 101)
    ui.fill(parent, "Footer", 11, W.footer_y, width - 22, 55, 26, 29, 35)
    local horn = ui.image(parent, "Horn", 68, 2, 34, "PartyAd_Horn")
    WindowSetLayer(horn, Window.Layers.SECONDARY)
    -- Showing a restored title bar raises its entire hierarchy. Keep actions
    -- and their hit areas together above it, including on repeated tab changes.
    ui.link(parent, "Mini", width - 244, 6, 156, "Compact view", W.ShowMini, "Open Compact view.")
    ui.image(parent, "Wrench", width - 74, 4, 27, 50)
    ui.bind(ui.make(parent, "Settings", "Button_Default", width - 81, 0, 40, 36, true), W.ShowSettings, hint)
    for _, key in ipairs({ "Mini", "Wrench", "Settings" }) do
        WindowSetLayer(parent .. key, Window.Layers.SECONDARY)
    end
end

-- Shared failure status, surfaced only in response to a player action.
function ui.report(ok, reason)
    if not ok and reason and reason ~= "" then
        PartyAd.print(reason)
    end
    return ok
end

function ui.connection()
    local c = PartyAd.get_finder_channel_state()
    if c.connected then
        return nil
    end
    if c.reason and c.reason ~= "" then
        return c.reason
    end
    if not c.enabled then
        return ui.finder_off_hint
    end
    if c.state == "waiting" then
        return "No free chat slot. Check /channellist."
    end
    return "Connecting to Finder..."
end
