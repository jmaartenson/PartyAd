-- Reusable native controls for PartyAd. Allocate once on first use and
-- cache presentation state so unchanged rows do not write to the client.
local W = PartyAdWindow
W.default_width, W.default_height = 878, 668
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
    finder_off_hint = "Finder is off. Turn it on in Settings.",
    roles = { T = "Tank", H = "Healer", D = "DPS" },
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

function ui.role_text(roles)
    return (
        tostring(roles or "")
            :gsub("[THD]", function(letter)
                return ui.roles[letter] .. "/"
            end)
            :gsub("/$", "")
    )
end

function ui.role_color(letter)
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
    if openings and total > openings then
        if openings == 1 then
            return #items == 3 and "Any role" or table.concat(items, " / ")
        end
        return openings .. " spots"
    end
    return table.concat(items, openings and "  " or ", ")
end

function ui.personal()
    local s = PartyAd.finder.status()
    if s.mode == "seeking" and s.confirmed and s.own and PartyAd.finder.solo() then
        return s.own
    end
end

function ui.activities(row)
    if not row.activity_text then
        local names = {}
        for _, item in ipairs(PartyAd.finder.activities()) do
            if row.selected[item.key] then
                names[#names + 1] = item.text
            end
        end
        row.activity_text = table.concat(names, ", ")
    end
    return row.activity_text
end

function ui.row_info(row)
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
    if row.rr then
        details[#details + 1] = "RR " .. row.rr
    end
    local text = table.concat(details, "  /  ")
    if row.roles then
        text = text .. "\nOffered: " .. ui.role_text(row.roles)
    end
    if row.selected then
        text = text .. "\n" .. ui.activities(row)
    end
    if row.mine then
        return text .. "\nYour listing  /  " .. W.TimeLabel(PartyAd.finder.status()) .. " left"
    end
    if row.source then
        text = text .. "\n" .. row.source
    end
    local age = ui.age(row)
    if age ~= "" then
        text = text .. "  /  Updated " .. age .. " ago"
    end
    if row.stale then
        text = text .. "\nWaiting for an update."
    end
    if row.candidate then
        local lines = W.CandidateHistory(row.candidate)
        if lines ~= "" then
            text = text .. "\n" .. lines
        end
    end
    return text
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
local pressed, identity
local function paw_current()
    local name = SystemData.ActiveWindow and SystemData.ActiveWindow.name
    return name, controls[name]
end

function W.OnWidgetDown()
    local name, entry = paw_current()
    if entry and not entry.disabled then
        pressed, identity = name, entry.identity
    end
end

function W.OnWidgetClick()
    local name, entry = paw_current()
    local valid = entry and not entry.disabled and pressed == name and identity == entry.identity
    pressed, identity = nil, nil
    if valid and entry.visible ~= false then
        entry.checked = nil
        W.ClearWidgetTip()
        entry.click()
    end
end

local function paw_color(name, c)
    LabelSetTextColor(name, c[1], c[2], c[3])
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
        W.ShowWidgetTip(name, hint)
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

function ui.bind(name, click, hint, link)
    WindowSetHandleInput(name, true)
    local entry = paw_control(name)
    entry.click, entry.hint, entry.link = click, hint, link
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
            pressed, identity = nil, nil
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

function ui.label(parent, key, x, y, w, text, color, font, align, h)
    local name = ui.make(parent, key, "Label_DefaultText", x, y, w, h or 26)
    LabelSetWordWrap(name, h ~= nil and h > 32)
    LabelSetFont(name, font or ui.font, 0)
    LabelSetTextAlign(name, align or "left")
    ui.text(name, text or "", color or ui.ink)
    return name
end

function ui.link(parent, key, x, y, w, text, fn, hint)
    local name = ui.label(parent, key, x, y, w, text, ui.blue, ui.font, "center")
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
    ui.bind(label, fn, hint)
    controls[name].caption, controls[name].caption_color = label, color or ui.ink
end

function ui.set_icon(name, id, dim)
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

-- Native tabs keep both activities visible. Bind the entire inactive tab.
local function paw_tab(parent, key, title, x, selected, switch, help)
    local n = ui.make(parent, key, "Button_Tab", x, 46, 201, 46, not selected)
    ButtonSetText(n, ui.wide(title))
    ButtonSetStayDownFlag(n, selected)
    ButtonSetPressedFlag(n, selected)
    if not selected then
        ui.bind(n, switch, help)
    end
end

-- Both full windows use the same title controls and status band.
function ui.header(parent, width, other, switch, settings, hint)
    if parent == ui.finder then
        ui.make(parent, "Body", "Panel", 0, 0, width, 612)
        WindowClearAnchors(parent .. "Body")
        WindowAddAnchor(parent .. "Body", "topleft", parent, "topleft", 0, 56)
    end
    paw_tab(
        parent,
        "Recruit",
        "Recruit players",
        14,
        other == "Finder",
        switch,
        "Set a purpose and find players for your party."
    )
    paw_tab(
        parent,
        "Finder",
        "Find a group",
        217,
        other == "Recruit",
        switch,
        "Choose roles and activities or browse groups."
    )
    local edge = ui.make(parent, "TabTrim", "Window_TabSeparatorRightSide", 418, 0, width - 422, 20)
    WindowClearAnchors(edge)
    WindowAddAnchor(edge, "bottomright", parent .. "Finder", "topleft", 0, -6)
    ui.fill(parent, "Band", 11, 37, width - 22, 53, 31, 35, 43)
    ui.fill(parent, "BandLine", 11, 90, width - 22, 1, 84, 89, 101)
    ui.fill(parent, "Footer", 11, 539, width - 22, 55, 26, 29, 35)
    local horn = ui.image(parent, "Horn", 68, 2, 34, "PartyAd_Horn")
    WindowSetLayer(horn, Window.Layers.SECONDARY)
    -- Showing a restored title bar raises its entire hierarchy. Keep actions
    -- and their hit areas together above it, including on repeated tab changes.
    ui.link(parent, "Mini", width - 244, 6, 156, "Compact view", W.ShowMini, "Show your listing and timer in a smaller window.")
    ui.image(parent, "Wrench", width - 74, 4, 27, 50)
    ui.bind(ui.make(parent, "Settings", "Button_Default", width - 81, 0, 40, 36, true), settings, "Settings\n" .. hint)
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
