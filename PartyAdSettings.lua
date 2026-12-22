-- A single Settings tab for recruiting and Finder. It shares the Finder
-- shell and keeps unsaved settings separate from live listing edits.
local W = PartyAdWindow
local ui = W.ui
local b, f = W.name, ui.finder
local a = f .. "Setup"
local durations = { 5, 10, 15, 30, 45, 60, 90, 120, 150, 180, 210, 240 }
local chat_labels = { all = "All", basic = "Start / stop", off = "Off" }
local ENABLE_HINT = "Tick Enable Finder to change this setting."

-- Navigation switches the full left column. No page work on countdown ticks.
local options =
    { "OptionsLabel", "AutoInviteKeyLabel", "AutoInviteKeyEditBox", "AutoInviteModeComboBox", "AutoInviteStatusLabel" }
for _, key in ipairs({ "UseDetectedNeeds", "UseSpecCheck", "ScanLfg", "AutoNote", "AutoInvite" }) do
    options[#options + 1] = key .. "Button"
    options[#options + 1] = key .. "Label"
end
local settings = {
    "Setup",
    "ToolsLine",
    "SoundLine",
    "SetupDivider",
    "SoundBand",
    "SoundSplit",
    "SetupSoundTitle",
    "SetupSound",
    "SetupBell",
    "SetupSoundTest",
    "SoundHint",
    "SetupLauncherToggle",
    "SetupLauncherToggleLabel",
    "SetupFinderToggle",
    "SetupFinderToggleLabel",
}
local picker =
    { "PlayerIcon", "Status", "Time", "RoleTitle", "ActTitle", "Count", "SelectAll", "FarmLine", "FarmTitle", "Divider" }
for _, key in ipairs({ "AdPanel", "AdAccent", "AdTitle", "AdHint", "AdPreview", "Advertise", "Experience" }) do
    picker[#picker + 1] = key
end
for _, key in ipairs({ "RoleH", "RoleT", "RoleD" }) do
    for _, suffix in ipairs({ "", "Label", "Live", "Star", "Tile" }) do
        picker[#picker + 1] = key .. suffix
    end
end
for i = 1, PartyAd.finder.activity_slots do
    for _, suffix in ipairs({ "Name", "Check", "Lineup", "Live" }) do
        picker[#picker + 1] = "Activity" .. i .. suffix
    end
end
local shown
function W.SetSettingsVisible(on)
    if shown == on then
        return
    end
    shown = on
    ui.settings_tab(on)
    for _, key in ipairs(options) do
        ui.show(b .. key, on)
    end
    for _, key in ipairs(settings) do
        ui.show(f .. key, on)
    end
    for _, key in ipairs(picker) do
        ui.show(f .. key, not on)
    end
end

function W.OnFinderHidden()
    W.settings_draft = nil
    W.ClearWidgetTip()
    W.CheckRecruitClose()
end

-- One field map drives loading and change detection for both columns.
local fields = {
    minutes = "finder_minutes",
    chat = "finder_chat",
    reminder = "finder_reminder",
    enabled = "use_finder",
    launcher = "finder_launcher",
    alerts = "finder_lead_alerts",
    hide_notices = "finder_hide_channel_notices",
    sound = "finder_match_sound",
    use_scoreboard_spec_check = "use_scoreboard_spec_check",
    use_detected_roles_for_needs = "use_detected_roles_for_needs",
    use_auto_partynote = "use_auto_partynote",
    use_lfg_scan = "use_lfg_scan",
    use_auto_inviter = "use_auto_inviter",
    auto_invite_key = "auto_invite_key",
    auto_invite_mode = "auto_invite_mode",
}

local function paw_draft()
    local s = PartyAd.saved
    local draft = { saved_enabled = s.use_finder, reset = false }
    for field, key in pairs(fields) do
        draft[field] = s[key]
    end
    return draft
end

local function paw_pending(draft)
    if draft.enabled and draft.reset then
        return true
    end
    for field, key in pairs(fields) do
        if draft[field] ~= PartyAd.saved[key] then
            return true
        end
    end
    return false
end

function W.ShowSettings()
    if W.settings_draft then
        return
    end
    if not W.FinderShowing() then
        W.ShowFinder()
    end
    W.settings_draft = paw_draft()
    W.RefreshOptions(true)
    W.DrawFinder()
end

function W.CancelSettings()
    W.settings_draft = paw_draft()
    W.RefreshOptions(true)
    W.DrawFinder()
end

function W.SaveSettings()
    local draft, s, F = W.settings_draft, PartyAd.saved, PartyAd.finder
    if not draft or not paw_pending(draft) then
        return
    end
    if
        draft.enabled
        and (
            draft.reset
            or draft.minutes ~= s.finder_minutes
            or draft.chat ~= s.finder_chat
            or draft.reminder ~= s.finder_reminder
            or draft.alerts ~= s.finder_lead_alerts
        )
    then
        if not ui.report(F.configure(draft.minutes, draft.reset, draft.chat, draft.reminder, draft.alerts)) then
            return
        end
    end
    -- Manual recruiting shares the same local chat preference.
    if not draft.enabled then
        s.finder_chat = draft.chat
    end
    s.finder_launcher = draft.launcher
    WindowSetShowing(ui.launcher, draft.launcher)
    s.finder_match_sound = draft.sound
    local notices_changed = draft.hide_notices ~= s.finder_hide_channel_notices
    s.finder_hide_channel_notices = draft.hide_notices
    if draft.enabled ~= s.use_finder then
        ui.report(F.set_enabled(draft.enabled))
    elseif draft.enabled and notices_changed then
        PartyAd.OnFinderChatTabsUpdated()
    end
    local invite_changed = draft.auto_invite_mode ~= s.auto_invite_mode or draft.auto_invite_key ~= s.auto_invite_key
    s.use_auto_inviter, s.auto_invite_mode, s.auto_invite_key =
        draft.use_auto_inviter, draft.auto_invite_mode, draft.auto_invite_key
    if draft.use_lfg_scan ~= s.use_lfg_scan then
        PartyAd.set_use_lfg_scan(draft.use_lfg_scan)
    end
    if
        draft.use_detected_roles_for_needs ~= s.use_detected_roles_for_needs
        or draft.use_scoreboard_spec_check ~= s.use_scoreboard_spec_check
    then
        s.use_scoreboard_spec_check = draft.use_scoreboard_spec_check
        PartyAd.set_recruit_detection(draft.use_detected_roles_for_needs)
        F.settings_changed()
    end
    PartyAd.set_use_auto_partynote(draft.use_auto_partynote)
    if PartyAd.recruit_state then
        PartyAd.set_recruit_state(PartyAd.recruit_state, invite_changed)
    end
    W.settings_draft = paw_draft()
    W.RefreshOptions()
    W.DrawFinder()
    ui.text(f .. "SetupNotice", "Settings saved.", ui.green)
end

-- Refresh the saved choices without running the recruiting features.
function W.DrawSettings()
    local s = W.settings_draft
    local live = PartyAd.finder.status().mode ~= "idle"
    -- A manual channel leave or slash command can change Finder while
    -- Settings is open. Saving unrelated preferences must not undo it.
    if s.saved_enabled ~= PartyAd.saved.use_finder then
        s.saved_enabled, s.enabled = PartyAd.saved.use_finder, PartyAd.saved.use_finder
    end
    if not live then
        s.reset = false
    end
    ui.action(f .. "Start", "Save settings", not paw_pending(s), "setup")
    local off = not s.enabled and ENABLE_HINT
    local quiet = off or (s.chat ~= "all" and "Set Chat to All to see these notifications.")
    ui.text(a .. "Heading", "Listing duration", off and ui.dim or ui.gold)
    ui.text(a .. "Info", "Your listing ends when the timer runs out.", off and ui.dim or ui.ink)
    for i, value in ipairs(durations) do
        ui.show(a .. "Selected" .. i, s.enabled and s.minutes == value)
        ui.action(a .. "Duration" .. i, W.DurationLabel(value), off, nil, s.minutes == value and ui.gold or ui.blue)
    end
    ui.text(a .. "Minutes", s.minutes .. " minutes", off and ui.dim or ui.gold)
    ui.action(a .. "Less", "-5 min", off or (s.minutes <= 5 and "The minimum is 5 minutes."))
    ui.action(a .. "More", "+5 min", off or (s.minutes >= 240 and "The maximum is 4 hours."))
    ui.action(a .. "Chat", "Chat: " .. chat_labels[s.chat])
    ui.action(a .. "Reminder", "Reminder: " .. (s.reminder == 0 and "Off" or s.reminder .. " min"), quiet)
    ui.show(a .. "Reset", live)
    ui.show(a .. "ResetLabel", live)
    ui.show(a .. "Future", not live)
    ui.text(a .. "Future", "Applies to new solo and group listings.", off and ui.dim or ui.muted)
    ui.checkbox(a .. "Reset", s.reset, off)
    ui.checkbox(a .. "LauncherToggle", s.launcher)
    ui.checkbox(a .. "FinderToggle", s.enabled)
    ui.checkbox(a .. "Notify", s.alerts, quiet)
    ui.checkbox(a .. "HideNotices", s.hide_notices, off)
    local sound = PartyAd.finder.match_sounds[s.sound]
    local mute = off or (not sound.id and "Choose a sound to test it.")
    ui.action(a .. "Sound", sound.label, off, s.sound)
    ui.show(a .. "Bell", not mute)
    ui.action(a .. "SoundTest", "Test", mute, s.sound)
    ui.text(a .. "SoundTitle", "Match sound", off and ui.dim or ui.gold)
    local notice = "Switching tabs discards unsaved changes."
    if off then
        if s.saved_enabled and PartyAd.get_finder_channel_state().connected then
            notice = live and "Save to stop listing and leave PartyAdFinder." or "Save to leave PartyAdFinder."
        else
            notice = live and "Saving will stop your listing." or "Party notes and LFG ads still work."
        end
    end
    ui.text(f .. "SetupNotice", notice, off and s.saved_enabled and ui.gold or ui.muted)
end

-- Create the shared settings controls once.
function W.BuildSettings()
    LabelSetTextColor(b .. "OptionsLabel", ui.gold[1], ui.gold[2], ui.gold[3])
    ui.make(f, "Setup", "Panel", 427, 99, 434, 510, true)
    ui.fill(f, "SetupDivider", 418, 103, 1, 319, 69, 76, 86)
    ui.make(f, "ToolsLine", "HorizontalResizeImage_DefaultSeparatorMiddle", 24, 253, 377, 8)
    ui.make(f, "SoundLine", "HorizontalResizeImage_DefaultSeparatorMiddle", 21, 432, 836, 8)
    ui.fill(f, "SoundBand", 26, 488, 372, 39, 27, 30, 36)
    ui.fill(f, "SoundSplit", 212, 496, 1, 23, 69, 76, 86)
    ui.label(a, "AlertsTitle", 12, 355, 310, "Notifications", ui.gold, ui.heading, "left", 31)
    ui.fill(a, "ChatBand", 10, 389, 412, 39, 27, 30, 36)
    ui.fill(a, "ChatSplit", 197, 397, 1, 23, 69, 76, 86)
    ui.label(f, "SetupSoundTitle", 30, 454, 265, "Match sound", ui.gold, ui.heading, "left", 31)
    ui.link(f, "SetupSound", 36, 495, 165, "", function()
        local draft = W.settings_draft
        draft.sound = PartyAd.finder.match_sounds[draft.sound].next
        W.DrawSettings()
    end, "While looking for a group or recruiting, hear a sound for a matching role and activity.")
    local function test()
        local draft = W.settings_draft
        if draft and draft.enabled and draft.sound ~= "off" and not PartyAd.finder.play_match_sound(draft.sound) then
            PartyAd.print("Sound unavailable.")
        end
    end
    local help = "Play the selected sound."
    local bell = ui.image(f, "SetupBell", 236, 494, 28, 14796)
    ui.bind(bell, test, help)
    ui.link(f, "SetupSoundTest", 267, 495, 93, "Test", test, help)
    ui.label(
        f,
        "SoundHint",
        32,
        546,
        370,
        "Plays once per player or group leader\nfor each matching activity.",
        ui.muted,
        ui.small,
        "left",
        48
    )
    ui.label(f, "SetupNotice", 29, W.footer_y + 18, 378, "", ui.muted, ui.small, "leftcenter")
    ui.label(a, "Heading", 12, 5, 406, "Listing duration", ui.gold, ui.heading, "left", 31)
    ui.bind(a .. "Heading", nil, "How long you stay listed when looking for a group or recruiting players.")
    ui.label(a, "Info", 12, 46, 413, "Your listing ends when the timer runs out.", ui.ink)
    for i, value in ipairs(durations) do
        local x, y = 12 + ((i - 1) % 4) * 103, 87 + math.floor((i - 1) / 4) * 41
        local minutes = value
        ui.fill(a, "Selected" .. i, x, y, 100, 32, 46, 57, 72)
        ui.link(a, "Duration" .. i, x, y + 5, 100, W.DurationLabel(value), function()
            W.settings_draft.minutes = minutes
            W.DrawSettings()
        end, "Set how long new listings last.")
    end
    local function step(delta)
        W.settings_draft.minutes = math.min(240, math.max(5, W.settings_draft.minutes + delta))
        W.DrawSettings()
    end
    ui.link(a, "Less", 10, 226, 100, "-5 min", function()
        step(-5)
    end, "Shorten the selected duration by 5 minutes.")
    ui.label(a, "Minutes", 112, 223, 211, "", ui.gold, ui.heading, "center", 31)
    ui.link(a, "More", 318, 226, 100, "+5 min", function()
        step(5)
    end, "Extend the selected duration by 5 minutes.")
    ui.make(a, "Separator", "HorizontalResizeImage_DefaultSeparatorMiddle", 10, 265, 415, 8)
    local function toggle(field)
        return function()
            W.settings_draft[field] = not W.settings_draft[field]
            W.DrawSettings()
        end
    end
    ui.label(a, "Future", 15, 282, 390, "Applies to new solo and group listings.", ui.muted, ui.small)
    ui.check(
        a,
        "Reset",
        15,
        281,
        389,
        "Restart my current timer with this duration",
        toggle("reset"),
        "Restart your current timer with the duration above when you save."
    )
    ui.link(a, "Chat", 6, 396, 188, "", function()
        W.settings_draft.chat = ({ all = "basic", basic = "off", off = "all" })[W.settings_draft.chat]
        W.DrawSettings()
    end, "Choose which recruiting and Finder notifications you see in chat.")
    ui.link(a, "Reminder", 200, 396, 223, "", function()
        W.settings_draft.reminder = ({ [0] = 15, [15] = 30, [30] = 60, [60] = 0 })[W.settings_draft.reminder]
        W.DrawSettings()
    end, "Choose how often to see your time left in chat, or turn reminders off.")
    ui.check(
        a,
        "Notify",
        15,
        441,
        394,
        "Notify me when I can form a full group",
        toggle("alerts"),
        "Show a chat notification when you and five other players cover all roles for the same activity."
    )
    ui.check(
        a,
        "HideNotices",
        15,
        480,
        394,
        "Hide custom channel notices",
        toggle("hide_notices"),
        "Hides join, leave and closure notices for all custom channels while Finder is connected to its custom channel."
    )
    ui.check(f, "SetupLauncherToggle", 32, 53, 367, "Show movable PartyAd icon", toggle("launcher"))
    ui.check(
        f,
        "SetupFinderToggle",
        442,
        53,
        397,
        "Enable Finder",
        toggle("enabled"),
        "Finder uses the PartyAdFinder custom chat channel.\nTurn it off and save to leave the channel."
    )
end
