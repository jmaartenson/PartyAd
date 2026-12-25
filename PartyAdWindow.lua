PartyAdWindow = PartyAdWindow or {}

-- Window identity and local UI state.
PartyAdWindow.name = "PartyAdWindow"
PartyAdWindow.purpose_combo_name = PartyAdWindow.name .. "PurposePresetComboBox"
PartyAdWindow.purpose_combo_items = {}
PartyAdWindow.self_role_combo_name = PartyAdWindow.name .. "SelfRoleComboBox"
PartyAdWindow.self_role_combo_items = {}
-- The original shell is also loaded alone by the Auto Inviter integration.
-- The Finder widget module supplies dimensions for the combined window.
PartyAdWindow.default_width = 496
PartyAdWindow.default_height = 752
PartyAdWindow.is_refreshing = false
PartyAdWindow.partynote_poll_interval_seconds = 2
PartyAdWindow.partynote_poll_elapsed_seconds = 0
PartyAdWindow.partynote_hint_grace_seconds = 3
PartyAdWindow.partynote_hint_grace_remaining_seconds = 0
PartyAdWindow.partynote_refresh_after_grace_pending = false
PartyAdWindow.preview_note_hint_text = ""

local PAW_TARGETS_DETECTED_LABEL = "Party Targets (max 6)"
local PAW_TARGETS_DIRECT_LABEL = "Needed roles"
local PAW_LFG_SCAN_TOOLTIP = "Scans LFG and General chat for players who seem to be looking for a group."
local PAW_LFG_CLEAR_TOOLTIP = "Clear chat history and players found in chat. Finder listings stay."
local PAW_LFG_CLEAR_COLOR = { r = 170, g = 170, b = 170 }
local PAW_LFG_CLEAR_HOVER_COLOR = { r = 255, g = 215, b = 0 }
local PAW_AUTO_INVITE_TOOLTIP = "Requires Auto Inviter. Invites players who whisper the key."
local PAW_AUTO_NOTE_TOOLTIP = "Auto-updates your /partynote when running an open party."
local PAW_AUTO_INVITE_MISSING_TOOLTIP = "Install and enable Auto Inviter to use auto-invites.\nhttps://tools.idrinth.de/addons/ror-autoinviter/"
local PAW_UI_TOOLTIPS = {
    AutoNoteButton = PAW_AUTO_NOTE_TOOLTIP,
    AutoNoteLabel = PAW_AUTO_NOTE_TOOLTIP,
    AutoInviteButton = PAW_AUTO_INVITE_TOOLTIP,
    AutoInviteLabel = PAW_AUTO_INVITE_TOOLTIP,
    AutoInviteStatusLabel = "Stays on across tabs and Compact view.\nPausing or closing both views restores Auto Inviter's settings.",
    AutoInviteModeComboBox = "Known players are friends, guildmates and alliance members.",
    AutoInviteKeyEditBox = "Enter the word players whisper for an invite.",
    PurposePresetLabel = "Choose a purpose for the group.\nUse Custom... for your own text.",
    PurposePresetComboBox = "Choose a purpose for the group.\nUse Custom... for your own text.",
    PurposeLabel = "Type what you're recruiting for.\nThis goes in your party note and LFG ad.",
    PurposeEditBox = "Type what you're recruiting for.\nThis goes in your party note and LFG ad.",
    UseSpecCheckButton = "Healers specced for damage count as DPS.",
    UseSpecCheckLabel = "Healers specced for damage count as DPS.",
    UseDetectedNeedsButton = "PartyAd detects which roles you still need.\nTurn this off to update the numbers yourself.",
    UseDetectedNeedsLabel = "PartyAd detects which roles you still need.\nTurn this off to update the numbers yourself.",
    SelfRoleLabel = "Override your own role.\nAuto detects it for you.",
    SelfRoleComboBox = "Override your own role.\nAuto detects it for you.",
    AdvertiseButton = "Send one copy of this ad to public LFG.",
}

-- Local conversion/format helpers for labels and edit boxes.
local function paw_to_wstring(value)
    local text = tostring(value or "")
    if type(towstring) == "function" then
        local ok, wide = pcall(towstring, text)
        if ok then
            return wide
        end
    end
    return text
end

local function paw_trim(text)
    local s = tostring(text or "")
    s = string.gsub(s, "%s+", " ")
    s = string.gsub(s, "^%s*(.-)%s*$", "%1")
    return s
end

local function paw_strip_non_icon_label_markup(text)
    local out = tostring(text or "")
    out = string.gsub(out, "<LINK[^>]-text=\"([^\"]*)\"[^>]*>", "%1")
    out = string.gsub(out, "<[^>]+>", function(tag)
        if string.match(tag, "^<icon%d+>$") then
            return tag
        end
        return ""
    end)
    return out
end

function PartyAdWindow.PlainChat(text)
    local plain = paw_strip_non_icon_label_markup(text):gsub("<[^>]*>", "")
    return paw_trim(plain)
end

local function paw_format_detected_count(count, singular, plural)
    local n = tonumber(count) or 0
    local role = singular
    if n ~= 1 then
        role = plural or singular
    end
    return tostring(n) .. " " .. tostring(role or "")
end

local function paw_get_title_text()
    local version = PartyAd and tostring(PartyAd.VERSION or "") or ""
    if version ~= "" then
        return "PartyAd " .. version
    end
    return "PartyAd"
end

local function paw_set_preview_note_hint(text, r, g, b)
    local hint = tostring(text or "")
    if PartyAdWindow.ui and PartyAdWindow.preview_note_hint_text == hint then return end
    PartyAdWindow.preview_note_hint_text = hint
    local label_name = PartyAdWindow.name .. "PreviewNoteStatusLabel"
    if type(LabelSetText) == "function" then
        LabelSetText(label_name, paw_to_wstring(text or ""))
    end
    if type(LabelSetTextColor) == "function" then
        LabelSetTextColor(label_name, r or 255, g or 255, b or 255)
    end
end

-- Keep the actual mouse owner for RoR's hover tracking. Paired controls
-- share a visual anchor, so crossing from a box to its label can't move it.
local PAW_TOOLTIP_ROWS = {
    PartyAdWindowSelfRoleComboBox = "PartyAdWindowSelfRoleLabel",
    PartyAd_SelfRoleComboBoxSelectedButton = "PartyAdWindowSelfRoleLabel",
    PartyAdWindowPurposePresetComboBox = "PartyAdWindowPurposePresetLabel",
    PartyAd_PurposePresetComboBoxSelectedButton = "PartyAdWindowPurposePresetLabel",
    PartyAd_AutoInviteSelectedButton = "PartyAdWindowAutoInviteModeComboBox",
}
for _, key in ipairs({ "UseDetectedNeeds", "UseSpecCheck", "ScanLfg", "AutoNote", "AutoInvite" }) do
    PAW_TOOLTIP_ROWS["PartyAdWindow" .. key .. "Label"] = "PartyAdWindow" .. key .. "Button"
end

-- Measure once per hover. Dimensions use each window's scale. DefaultTooltip
-- is a child of Root, so its offsets use Root's scale even on a scaled row.
local tip_anchor = {}
local function paw_tooltip_anchor(row)
    local tip = Tooltips.curTooltipWindow
    if not tip or tip == "" or not WindowGetScreenPosition or not WindowGetDimensions or not WindowGetScale
        or (DoesWindowExist and (not DoesWindowExist(row) or not DoesWindowExist(tip))) then
        return Tooltips.ANCHOR_WINDOW_TOP or Tooltips.ANCHOR_CURSOR or Tooltips.ANCHOR_WINDOW_RIGHT
    end
    local x, y = WindowGetScreenPosition(row)
    local _, row_h = WindowGetDimensions(row)
    local w, h = WindowGetDimensions(tip)
    local sw, sh = WindowGetDimensions("Root")
    local scale, tip_scale, root_scale = WindowGetScale(row), WindowGetScale(tip), WindowGetScale("Root")
    if not x or not y or not row_h or not w or not h or not sw or not sh or not scale or scale <= 0
        or not tip_scale or not root_scale or root_scale <= 0 then return Tooltips.ANCHOR_WINDOW_TOP end
    sw, sh = sw * root_scale, sh * root_scale
    w, h, row_h = w * tip_scale, h * tip_scale, row_h * scale
    local gap = 8 * root_scale
    local bottom = y + row_h
    local above = y >= h + 2 * gap or (bottom + h + 2 * gap > sh and y > sh - bottom)
    local left = math.max(gap, math.min(x, sw - w - gap))
    local top = math.max(gap, math.min(above and y - h - gap or bottom + gap, sh - h - gap))
    tip_anchor.Point = above and "topleft" or "bottomleft"
    tip_anchor.RelativePoint = above and "bottomleft" or "topleft"
    tip_anchor.RelativeTo = row
    tip_anchor.XOffset = (left - x) / root_scale
    tip_anchor.YOffset = (above and top + h - y or top - bottom) / root_scale
    return tip_anchor
end

-- Tooltip labels render chat tags literally. Color native rows only on hover.
local function paw_tip_value(text)
    if text:find("<", 1, true) then
        text = paw_strip_non_icon_label_markup(text):gsub("<icon%d+>", "")
    end
    return paw_to_wstring(text)
end

local function paw_tip_line(index, text, color)
    Tooltips.SetTooltipText(index, 1, paw_tip_value(text))
    Tooltips.SetTooltipColor(index, 1, color[1], color[2], color[3])
end

local function paw_show_text_tooltip(anchor_window, text, row, single_color, detail_color)
    if not (Tooltips and type(Tooltips.CreateTextOnlyTooltip) == "function" and type(Tooltips.SetTooltipText) == "function") then
        return
    end

    Tooltips.CreateTextOnlyTooltip(anchor_window)
    local ui = PartyAdWindow.ui
    local rows = type(text) == "table"
    local limit = Tooltips.NUM_ROWS or 17
    if not ui or type(Tooltips.SetTooltipColor) ~= "function" or (rows and #text or 2) > limit then
        Tooltips.SetTooltipText(1, 1, paw_tip_value(rows and table.concat(text, "\n") or text))
        if type(Tooltips.SetTooltipColorDef) == "function" and Tooltips.COLOR_BODY then
            Tooltips.SetTooltipColorDef(1, 1, Tooltips.COLOR_BODY)
        end
    elseif rows then
        for i, line in ipairs(text) do
            paw_tip_line(i, line, text.colors[i] or ui.ink)
        end
    else
        local split = text:find("\n", 1, true)
        if split and split > 1 then
            paw_tip_line(1, text:sub(1, split - 1), ui.gold)
            paw_tip_line(2, text:sub(split + 1), detail_color or ui.ink)
        else
            paw_tip_line(1, text, single_color or ui.gold)
        end
    end
    if type(Tooltips.Finalize) == "function" then
        Tooltips.Finalize()
    end
    if type(Tooltips.AnchorTooltip) == "function" then
        Tooltips.AnchorTooltip(paw_tooltip_anchor(row or PAW_TOOLTIP_ROWS[anchor_window] or anchor_window))
    end
end

local function paw_clear_tooltip()
    if Tooltips and type(Tooltips.ClearTooltip) == "function" then
        Tooltips.ClearTooltip()
    end
end

local function paw_get_ui_tooltip_text(window_name)
    local name = tostring(window_name or "")
    local suffix = nil

    local window_prefix_len = string.len(PartyAdWindow.name)
    if string.sub(name, 1, window_prefix_len) == PartyAdWindow.name then
        suffix = string.sub(name, window_prefix_len + 1)
    end

    local template_prefix = "PartyAd_"
    local template_prefix_len = string.len(template_prefix)
    if suffix == nil and string.sub(name, 1, template_prefix_len) == template_prefix then
        suffix = string.sub(name, template_prefix_len + 1)
    end

    if suffix == nil then
        return ""
    end
    if string.sub(suffix, 1, 10) == "AutoInvite" and not PartyAd.get_auto_inviter() then
        return PAW_AUTO_INVITE_MISSING_TOOLTIP
    end
    if suffix == "AdvertiseButton" and not PartyAd.is_in_lfg_channel() then
        return PAW_UI_TOOLTIPS.AdvertiseButton .. "\n" .. PartyAd.LFG_CHANNEL_REQUIRED_NOTE
    end
    if suffix == "AdvertiseButton" and PartyAdWindow.advertise_reason then
        return PartyAdWindow.advertise_reason
    end
    if PAW_UI_TOOLTIPS[suffix] then
        return PAW_UI_TOOLTIPS[suffix]
    end

    for known_suffix, tooltip_text in pairs(PAW_UI_TOOLTIPS) do
        if string.sub(suffix, 1, string.len(known_suffix)) == known_suffix then
            return tooltip_text
        end
    end
    return ""
end

local function paw_get_lfg_entry_for_window(window_name)
    if not (PartyAd and type(PartyAd.get_lfg_candidates) == "function") then
        return nil
    end

    local row = tonumber(string.match(tostring(window_name or ""), "Candidate(%d+)Label")) or
        tonumber(string.match(tostring(window_name or ""), "Discovered(%d+)Label"))
    if row == nil then
        return nil
    end

    local entries = PartyAd.get_lfg_candidates()
    return entries[row + (PartyAdWindow.chat_offset or 0)]
end

local function paw_add_lfg_tooltip_line(lines, line)
    if type(lines) ~= "table" then
        return
    end

    local max_lines = 5
    if PartyAd and tonumber(PartyAd.LFG_CANDIDATE_HISTORY_MAX_LINES) ~= nil then
        max_lines = tonumber(PartyAd.LFG_CANDIDATE_HISTORY_MAX_LINES)
    end
    if #lines >= max_lines then
        return
    end

    local text = paw_trim(paw_strip_non_icon_label_markup(line))
    if text == "" then
        return
    end

    lines[#lines + 1] = text
end

local function paw_get_lfg_entry_tooltip_text(entry, limit)
    if type(entry) ~= "table" then
        return ""
    end

    local lines = {}
    if type(entry.line_history) == "table" then
        for i = 1, #entry.line_history do
            paw_add_lfg_tooltip_line(lines, entry.line_history[i])
            if limit and #lines >= limit then
                break
            end
        end
    end

    if #lines == 0 then
        local line = tostring(entry.full_line or entry.line or "")
        if line == "" and PartyAd and type(PartyAd.build_lfg_candidate_chat_line) == "function" then
            line = PartyAd.build_lfg_candidate_chat_line(entry)
        end
        paw_add_lfg_tooltip_line(lines, line)
    end

    local tooltip_text = table.concat(lines, "\n")

    if entry.in_party == true then
        if tooltip_text ~= "" then
            return "Already in your party.\n" .. tooltip_text
        end
        return "Already in your party."
    end

    return tooltip_text
end

local function paw_reset_partynote_poll_state()
    PartyAdWindow.partynote_poll_elapsed_seconds = 0
    PartyAdWindow.partynote_hint_grace_remaining_seconds = 0
    PartyAdWindow.partynote_refresh_after_grace_pending = false
end

local function paw_sync_visible_runtime_state()
    if not PartyAdWindow.IsShowing() then
        return
    end
    PartyAdWindow.pending_restore = false
    PartyAd.sync_auto_inviter()
    if PartyAd and type(PartyAd.register_runtime_events) == "function" then
        PartyAd.register_runtime_events()
    end
    if PartyAd and type(PartyAd.sync_lfg_scan_subscription) == "function" then
        PartyAd.sync_lfg_scan_subscription()
    end
    if PartyAd and type(PartyAd.seed_lfg_candidates_from_chat_log) == "function" then
        PartyAd.seed_lfg_candidates_from_chat_log()
    end
end

-- Window visibility and sizing helpers.
local function paw_window_exists(window_name)
    if type(DoesWindowExist) ~= "function" then
        return true
    end

    local ok, exists = pcall(DoesWindowExist, window_name)
    if not ok then
        return false
    end
    return exists == true
end

function PartyAdWindow.IsShowing()
    if type(WindowGetShowing) ~= "function" then
        return false
    end

    local window_name = PartyAdWindow.name
    if not paw_window_exists(window_name) then
        return false
    end

    local ok, is_showing = pcall(WindowGetShowing, window_name)
    if not ok then
        return false
    end
    return is_showing == true
end

-- Backward-compatibility alias; prefer IsShowing for new code.
function PartyAdWindow.showing()
    return PartyAdWindow.IsShowing()
end

-- A view switch must release window-only subscriptions without stopping Finder.
local function paw_release_recruit()
    if not PartyAd.recruit_state then PartyAd.stop_auto_inviter() end
    if PartyAd and type(PartyAd.unregister_runtime_events) == "function" then
        PartyAd.unregister_runtime_events(true)
    end
    if PartyAd and type(PartyAd.unregister_lfg_scan_event) == "function" then
        PartyAd.unregister_lfg_scan_event()
    end
    if PartyAd and type(PartyAd.cancel_lfg_social_lookup_queue) == "function" then
        PartyAd.cancel_lfg_social_lookup_queue()
    end
    if PartyAd and type(PartyAd.cancel_lfg_social_debug_search) == "function" then
        PartyAd.cancel_lfg_social_debug_search()
    end
    paw_reset_partynote_poll_state()
end

function PartyAdWindow.HideRecruit()
    if not PartyAdWindow.LeaveRecruit then paw_release_recruit() end
    WindowSetShowing(PartyAdWindow.name, false)
    PartyAdWindow.RefreshLfgScanWindowState()
end

function PartyAdWindow.Hide()
    if PartyAdWindow.CloseFullViews then
        PartyAdWindow.CloseFullViews()
    else
        PartyAdWindow.HideRecruit()
    end
end

function PartyAdWindow.OnShown()
    if PartyAdWindow.EnterRecruit then PartyAdWindow.EnterRecruit() end
    PartyAdWindow.ApplyWindowSize()
    if not PartyAd._runtime_events_registered then PartyAd.reset_auto_partynote() end
    PartyAd.sync_auto_inviter()
    PartyAdWindow.RefreshAutoInviter()
    if PartyAdWindow.RefreshRecruitTools then PartyAdWindow.RefreshRecruitTools() end
end

function PartyAdWindow.OnHidden()
    -- Hiding through the game UI can bypass HideRecruit.
    if PartyAd._runtime_events_registered or PartyAd._lfg_scan_event_registered then
        paw_release_recruit()
        PartyAdWindow.RefreshLfgScanWindowState()
    elseif not PartyAd.recruit_state then
        PartyAd.cancel_auto_partynote()
        PartyAd.stop_auto_inviter()
    end
    if PartyAdWindow.LeaveRecruit then PartyAdWindow.LeaveRecruit() end
end

function PartyAdWindow.Show()
    WindowSetShowing(PartyAdWindow.name, true)
    paw_sync_visible_runtime_state()
    paw_reset_partynote_poll_state()
    PartyAdWindow.ApplyWindowSize()
    PartyAdWindow.RefreshAll()
end

function PartyAdWindow.Toggle()
    if PartyAdWindow.IsShowing() or (PartyAdWindow.FinderShowing and PartyAdWindow.FinderShowing()) then
        PartyAdWindow.Hide()
    else
        PartyAdWindow.Show()
    end
end

function PartyAdWindow.ApplyWindowSize()
    if type(WindowSetDimensions) == "function" then
        WindowSetDimensions(PartyAdWindow.name, PartyAdWindow.default_width, PartyAdWindow.default_height)
    end
end

-- OnUpdate polling keeps the partynote mismatch hint fresh while visible.
function PartyAdWindow.OnUpdate(elapsed_seconds)
    if not PartyAdWindow.IsShowing() then
        paw_reset_partynote_poll_state()
        return
    end

    -- WAR-64 may restore visibility after XML initialization without calling Show.
    if PartyAdWindow.pending_restore then
        if PartyAdWindow.EnterRecruit then PartyAdWindow.EnterRecruit() end
        paw_sync_visible_runtime_state()
        PartyAdWindow.RefreshAll()
    end

    local elapsed = tonumber(elapsed_seconds) or 0
    if elapsed < 0 then
        elapsed = 0
    end

    local lfg_scan_enabled = PartyAd and PartyAd.saved and PartyAd.saved.use_lfg_scan == true
    if lfg_scan_enabled and type(PartyAd.process_lfg_social_lookup_queue) == "function" then
        PartyAd.process_lfg_social_lookup_queue(elapsed)
    end

    if PartyAdWindow.partynote_hint_grace_remaining_seconds > 0 then
        PartyAdWindow.partynote_hint_grace_remaining_seconds = PartyAdWindow.partynote_hint_grace_remaining_seconds - elapsed
        if PartyAdWindow.partynote_hint_grace_remaining_seconds <= 0 then
            PartyAdWindow.partynote_hint_grace_remaining_seconds = 0
            if PartyAdWindow.partynote_refresh_after_grace_pending and PartyAd and type(PartyAd.request_openparty_refresh) == "function" then
                PartyAd.request_openparty_refresh()
            end
            PartyAdWindow.partynote_refresh_after_grace_pending = false
        end
    end

    if PartyAd.pending_auto_partynote then
        PartyAd.process_auto_partynote(elapsed)
    end

    PartyAdWindow.partynote_poll_elapsed_seconds = PartyAdWindow.partynote_poll_elapsed_seconds + elapsed
    if PartyAdWindow.partynote_poll_elapsed_seconds < PartyAdWindow.partynote_poll_interval_seconds then
        return
    end

    PartyAdWindow.partynote_poll_elapsed_seconds = 0
    if lfg_scan_enabled and type(PartyAd.sync_lfg_scan_subscription) == "function" then
        PartyAd.sync_lfg_scan_subscription()
    end
    PartyAdWindow.RefreshPartynoteSyncHint()
end

-- Window bootstrap and static label setup.
function PartyAdWindow.Initialize()
    PartyAdWindow.pending_restore = true
    PartyAdWindow.auto_invite_view = nil
    PartyAdWindow.auto_invite_modes_initialized = false
    PartyAdWindow.self_role_combo_items = {}
    PartyAdWindow.preview_note_hint_text = ""
    PartyAdWindow.ApplyWindowSize()

    local label_texts = {
        { "TitleBarText", paw_to_wstring(paw_get_title_text()) },
        { "TargetsLabel", paw_to_wstring(PAW_TARGETS_DETECTED_LABEL) },
        { "CurrentColumnLabel", L"In party" },
        { "TankLabel", L"Tank" },
        { "HealerLabel", L"Healer" },
        { "DpsLabel", L"DPS" },
        { "PurposePresetLabel", L"Purpose" },
        { "OptionsLabel", L"Recruiting" },
        { "UseSpecCheckLabel", L"Alt-spec check" },
        { "ScanLfgLabel", L"Scan LFG chat (Recruit players only)" },
        { "UseDetectedNeedsLabel", L"Detect roles" },
        { "SelfRoleLabel", L"Your role" },
        { "AutoInviteLabel", L"Auto-invite (requires Auto Inviter)" },
        { "AutoInviteKeyLabel", L"Key" },
        { "PreviewLabel", L"Party note" },
        { "AutoNoteLabel", L"Auto-update note" },
        { "PreviewNoteStatusLabel", L"" },
        { "AdvertisePreviewLabel", L"LFG preview" },
    }
    for i = 1, #label_texts do
        local entry = label_texts[i]
        LabelSetText(PartyAdWindow.name .. entry[1], entry[2])
    end

    local white_labels = {
        "TargetsLabel",
        "CurrentColumnLabel",
        "PurposePresetLabel",
        "OptionsLabel",
        "UseSpecCheckLabel",
        "ScanLfgLabel",
        "UseDetectedNeedsLabel",
        "SelfRoleLabel",
        "PreviewLabel",
        "AutoNoteLabel",
        "PreviewNoteStatusLabel",
        "AdvertisePreviewLabel",
    }
    for i = 1, #white_labels do
        LabelSetTextColor(PartyAdWindow.name .. white_labels[i], 255, 255, 255)
    end

    PartyAdWindow.InitPurposeCombo()
    ComboBoxClearMenuItems(PartyAdWindow.self_role_combo_name)

    ButtonSetStayDownFlag(PartyAdWindow.name .. "AutoInviteButton", true)
    ButtonSetStayDownFlag(PartyAdWindow.name .. "AutoNoteButton", true)
    ButtonSetStayDownFlag(PartyAdWindow.name .. "UseSpecCheckButton", true)
    ButtonSetStayDownFlag(PartyAdWindow.name .. "ScanLfgButton", true)
    ButtonSetStayDownFlag(PartyAdWindow.name .. "UseDetectedNeedsButton", true)

    ButtonSetText(PartyAdWindow.name .. "AdvertiseButton", L"Advertise in LFG")
    if PartyAdWindow.InitializeFinderUi then PartyAdWindow.InitializeFinderUi() end

    paw_sync_visible_runtime_state()
    PartyAdWindow.RefreshAll()
end

-- Purpose preset combobox population/selection helpers.
function PartyAdWindow.InitPurposeCombo()
    PartyAdWindow.purpose_combo_items = PartyAd.get_purpose_menu()
    PartyAdWindow.purpose_realm = PartyAd.get_player_realm_key()
    ComboBoxClearMenuItems(PartyAdWindow.purpose_combo_name)

    for i = 1, #PartyAdWindow.purpose_combo_items do
        local item = PartyAdWindow.purpose_combo_items[i]
        ComboBoxAddMenuItem(PartyAdWindow.purpose_combo_name, paw_to_wstring(item.label))
    end
end

function PartyAdWindow.RefreshPurposeCombo()
    if PartyAdWindow.purpose_realm == nil and PartyAd.get_player_realm_key() then
        local previous = PartyAdWindow.is_refreshing
        PartyAdWindow.is_refreshing = true
        PartyAdWindow.InitPurposeCombo()
        PartyAdWindow.is_refreshing = previous
    end
    local mode = PartyAd.get_purpose_mode()
    local selected = 1
    for i = 1, #PartyAdWindow.purpose_combo_items do
        local item = PartyAdWindow.purpose_combo_items[i]
        if item.key == mode then
            selected = i
            break
        end
    end
    ComboBoxSetSelectedMenuItem(PartyAdWindow.purpose_combo_name, selected)
end

-- Live refresh helpers used after state changes.
function PartyAdWindow.RefreshTargets()
    if not PartyAd or not PartyAd.saved then
        return
    end

    local targets_label = PAW_TARGETS_DETECTED_LABEL
    if PartyAd.saved.use_detected_roles_for_needs ~= true then
        targets_label = PAW_TARGETS_DIRECT_LABEL
    end

    if PartyAdWindow.ui and PartyAd.saved.use_detected_roles_for_needs then targets_label = "Party setup" end
    LabelSetText(PartyAdWindow.name .. "TargetsLabel", paw_to_wstring(targets_label))
    if PartyAdWindow.ui then
        PartyAdWindow.ui.text(PartyAdWindow.name .. "CarryLabel", PartyAdWindow.ui.roles.C, PartyAdWindow.ui.gold)
        return
    end
    LabelSetText(PartyAdWindow.name .. "TankValue", paw_to_wstring(PartyAd.saved.desired_tanks or 0))
    LabelSetText(PartyAdWindow.name .. "HealerValue", paw_to_wstring(PartyAd.saved.desired_healers or 0))
    LabelSetText(PartyAdWindow.name .. "DpsValue", paw_to_wstring(PartyAd.saved.desired_dps or 0))
end

function PartyAdWindow.RefreshPurpose()
    if not PartyAd or not PartyAd.saved then
        return
    end
    PartyAdWindow.RefreshPurposeCombo()

    local current_text = tostring(TextEditBoxGetText(PartyAdWindow.name .. "PurposeEditBox") or "")
    local mode = PartyAd.get_purpose_mode()
    local expected
    if PartyAdWindow.ui then PartyAdWindow.ui.show(PartyAdWindow.name .. "PurposeEditBox", mode == PartyAd.PURPOSE_CUSTOM_KEY) end
    if mode == PartyAd.PURPOSE_CUSTOM_KEY then
        expected = PartyAd.saved.purpose_custom or ""
    else
        expected = PartyAd.get_purpose()
    end
    if current_text ~= expected then
        TextEditBoxSetText(PartyAdWindow.name .. "PurposeEditBox", paw_to_wstring(expected))
    end
end

function PartyAdWindow.RefreshCounts(missing, counts)
    if not PartyAd then
        return
    end

    if not missing then missing, counts = PartyAd.get_missing_counts(PartyAdWindow.roster_rows) end
    counts = counts or {}
    if PartyAdWindow.RefreshRecruitCounts then
        PartyAdWindow.RefreshRecruitCounts(missing,counts)
        return
    end

    LabelSetText(PartyAdWindow.name .. "TankCurrentValue", paw_to_wstring(paw_format_detected_count(counts.tank, "Tank", "Tanks")))
    LabelSetText(PartyAdWindow.name .. "HealerCurrentValue", paw_to_wstring(paw_format_detected_count(counts.healer, "Healer", "Healers")))
    LabelSetText(PartyAdWindow.name .. "DpsCurrentValue", paw_to_wstring(paw_format_detected_count(counts.dps, "DPS", "DPS")))
end

-- Self-role combobox and option toggle refresh.
function PartyAdWindow.InitSelfRoleCombo()
    local items = PartyAd.get_self_role_menu()
    local previous = PartyAdWindow.self_role_combo_items[1]
    -- Avoid destroying and recreating the open menu on unchanged roster events.
    if previous and previous.label == items[1].label then return end
    PartyAdWindow.self_role_combo_items = items
    PartyAdWindow.self_role_selection = nil
    ComboBoxClearMenuItems(PartyAdWindow.self_role_combo_name)

    for i = 1, #PartyAdWindow.self_role_combo_items do
        local item = PartyAdWindow.self_role_combo_items[i]
        ComboBoxAddMenuItem(PartyAdWindow.self_role_combo_name, paw_to_wstring(item.label))
    end
end

-- Channel-dependent controls are disabled while their channel is missing;
-- tooltips give the reason. Kept saved choices stay pressed while greyed.
function PartyAdWindow.RefreshChannelState()
    local name = PartyAdWindow.name
    local can_advertise = PartyAd.is_in_lfg_channel()
    local can_scan = PartyAd.has_lfg_scan_channel()
    if type(ButtonSetDisabledFlag) == "function" then
        ButtonSetDisabledFlag(name .. "AdvertiseButton", not can_advertise or PartyAdWindow.advertise_reason ~= nil)
        ButtonSetDisabledFlag(name .. "ScanLfgButton", not can_scan)
    end
    if type(LabelSetTextColor) == "function" then
        local color = can_scan and 255 or 150
        LabelSetTextColor(name .. "ScanLfgLabel", color, color, color)
    end
end

function PartyAdWindow.RefreshOptions(force)
    if not PartyAd or not PartyAd.saved then
        return
    end
    PartyAdWindow.RefreshAutoInviter(force)

    local options = PartyAdWindow.settings_draft or PartyAd.saved
    ButtonSetPressedFlag(PartyAdWindow.name .. "UseSpecCheckButton", options.use_scoreboard_spec_check == true)
    ButtonSetPressedFlag(PartyAdWindow.name .. "AutoNoteButton", options.use_auto_partynote == true)
    ButtonSetPressedFlag(PartyAdWindow.name .. "ScanLfgButton", options.use_lfg_scan == true)
    ButtonSetPressedFlag(PartyAdWindow.name .. "UseDetectedNeedsButton", options.use_detected_roles_for_needs == true)
    PartyAdWindow.RefreshChannelState()

    PartyAdWindow.InitSelfRoleCombo()

    local selected_key = PartyAd.get_party_self_role()
    local selected = 1
    for i = 1, #PartyAdWindow.self_role_combo_items do
        local item = PartyAdWindow.self_role_combo_items[i]
        if item and item.key == selected_key then
            selected = i
            break
        end
    end
    if PartyAdWindow.self_role_selection ~= selected then
        PartyAdWindow.self_role_selection = selected
        ComboBoxSetSelectedMenuItem(PartyAdWindow.self_role_combo_name, selected)
    end
end

-- Optional invitation controls share the window lifetime, not standalone settings.
function PartyAdWindow.RefreshAutoInviter(force)
    local available = PartyAd.get_auto_inviter() ~= nil
    local draft = PartyAdWindow.settings_draft
    local s = draft or PartyAd.saved
    local active = draft and s.use_auto_inviter or PartyAd.auto_inviter_is_active()
    local mode_key, key = s.auto_invite_mode, s.auto_invite_key
    local view = PartyAdWindow.auto_invite_view
    if not force and view and view.available == available and view.active == active
        and view.mode == mode_key and view.key == key then return end
    PartyAdWindow.auto_invite_view = { available = available, active = active, mode = mode_key, key = key }
    local name = PartyAdWindow.name
    local refreshing = PartyAdWindow.is_refreshing
    PartyAdWindow.is_refreshing = true
    if type(ButtonSetDisabledFlag) == "function" then
        ButtonSetDisabledFlag(name .. "AutoInviteButton", not available)
    end
    if type(ButtonSetPressedFlag) == "function" then
        ButtonSetPressedFlag(name .. "AutoInviteButton", active)
    end
    if type(ComboBoxSetDisabledFlag) == "function" then
        ComboBoxSetDisabledFlag(name .. "AutoInviteModeComboBox", not available)
    end
    if type(WindowSetHandleInput) == "function" then
        WindowSetHandleInput(name .. "AutoInviteKeyEditBox", available)
    end
    if type(WindowSetAlpha) == "function" then
        WindowSetAlpha(name .. "AutoInviteKeyEditBox", available and 1 or 0.5)
    end
    if type(LabelSetText) == "function" then
        local status = "Requires Auto Inviter"
        if available then
            status = active and (draft and "Uses your saved whisper key" or "Active while recruiting") or "Auto-invite off"
        end
        LabelSetText(name .. "AutoInviteStatusLabel", paw_to_wstring(status))
    end
    if type(LabelSetTextColor) == "function" then
        local color = available and 255 or 150
        LabelSetTextColor(name .. "AutoInviteLabel", color, color, color)
    end
    if type(ComboBoxClearMenuItems) == "function" then
        local combo = name .. "AutoInviteModeComboBox"
        if not PartyAdWindow.auto_invite_modes_initialized then
            ComboBoxClearMenuItems(combo)
            for _, mode in ipairs(PartyAd.AUTO_INVITE_MODES) do
                ComboBoxAddMenuItem(combo, paw_to_wstring(mode.label))
            end
            PartyAdWindow.auto_invite_modes_initialized = true
        end
        local selected = 1
        for i, mode in ipairs(PartyAd.AUTO_INVITE_MODES) do
            if mode.key == mode_key then selected = i end
        end
        ComboBoxSetSelectedMenuItem(combo, selected)
    end
    if type(TextEditBoxSetText) == "function" then
        local key_name = name .. "AutoInviteKeyEditBox"
        if tostring(TextEditBoxGetText(key_name) or "") ~= key then
            TextEditBoxSetText(key_name, paw_to_wstring(key))
        end
    end
    PartyAdWindow.is_refreshing = refreshing
end

function PartyAdWindow.OnToggleAutoInvite()
    if PartyAdWindow.is_refreshing or not PartyAd.get_auto_inviter() then return end
    local draft = PartyAdWindow.settings_draft
    if draft then
        draft.use_auto_inviter = not draft.use_auto_inviter
        PartyAdWindow.RefreshAutoInviter()
        PartyAdWindow.DrawSettings()
        return
    end
    PartyAd.saved.use_auto_inviter = not PartyAd.saved.use_auto_inviter
    local ok, reason = PartyAd.sync_auto_inviter()
    if not ok then
        PartyAd.saved.use_auto_inviter = false
        PartyAd.print("[Error] " .. reason)
    end
    PartyAdWindow.RefreshAutoInviter()
    PartyAdWindow.RefreshPreview()
end

function PartyAdWindow.OnAutoInviteModeChanged()
    if PartyAdWindow.is_refreshing or not PartyAd.get_auto_inviter() then return end
    local index = ComboBoxGetSelectedMenuItem(PartyAdWindow.name .. "AutoInviteModeComboBox")
    local mode = PartyAd.AUTO_INVITE_MODES[index]
    if not mode then return end
    if PartyAdWindow.settings_draft then
        PartyAdWindow.settings_draft.auto_invite_mode = mode.key
        PartyAdWindow.DrawSettings()
        return
    end
    PartyAd.saved.auto_invite_mode = mode.key
    local ok, reason = PartyAd.sync_auto_inviter(true)
    if not ok then PartyAd.print("[Error] " .. reason) end
    PartyAdWindow.RefreshPreview()
end

function PartyAdWindow.OnAutoInviteKeyChanged()
    if PartyAdWindow.is_refreshing or not PartyAd.get_auto_inviter() then return end
    local key = tostring(TextEditBoxGetText(PartyAdWindow.name .. "AutoInviteKeyEditBox") or "")
    if not key:find("%S") or key:find("[\r\n]") then return end
    if PartyAdWindow.settings_draft then
        if PartyAdWindow.settings_draft.auto_invite_key ~= key then
            PartyAdWindow.settings_draft.auto_invite_key = key
            PartyAdWindow.DrawSettings()
        end
        return
    end
    local previous = PartyAd.saved.auto_invite_key
    if key == previous then return end
    PartyAd.saved.auto_invite_key = key
    local ok, reason = PartyAd.sync_auto_inviter(true)
    if not ok then
        PartyAd.saved.auto_invite_key = previous
        PartyAd.print("[Error] " .. reason)
    end
    PartyAdWindow.RefreshPreview()
end

function PartyAdWindow.OnAutoInviteKeyFocusLost()
    if PartyAdWindow.is_refreshing or not PartyAd.get_auto_inviter() then return end
    if PartyAdWindow.BuildSettings and not PartyAdWindow.settings_draft then return end
    PartyAdWindow.OnAutoInviteKeyChanged()
    PartyAdWindow.RefreshAutoInviter(true)
end

-- Chat and Finder candidates share the main panel.
function PartyAdWindow.RefreshLfgScanWindowState()
    if PartyAdWindow.RefreshRecruit and not PartyAdWindow.is_refreshing then PartyAdWindow.RefreshRecruit() end
end

function PartyAdWindow.RefreshLfgScan()
    if PartyAdWindow.RefreshDiscovered and not PartyAdWindow.is_refreshing then PartyAdWindow.RefreshDiscovered() end
end

-- Preview renderers for /partynote and LFG advertise text.
function PartyAdWindow.RefreshPartynoteSyncHint(partynote_preview_text)
    if not PartyAd then
        paw_set_preview_note_hint("")
        return
    end

    if PartyAdWindow.partynote_hint_grace_remaining_seconds > 0 then
        paw_set_preview_note_hint("")
        return
    end

    local baseline_note = nil
    if type(PartyAd.get_partynote_hint_candidate) == "function" then
        baseline_note = PartyAd.get_partynote_hint_candidate()
    elseif type(PartyAd.get_live_partynote) == "function" then
        baseline_note = PartyAd.get_live_partynote()
    end
    if baseline_note == nil then
        paw_set_preview_note_hint("")
        return
    end

    local baseline_text = paw_trim(baseline_note)
    if not PartyAd.is_partyad_note(baseline_text) then
        paw_set_preview_note_hint("")
        return
    end
    local preview_text = partynote_preview_text
    if type(preview_text) ~= "string" then
        preview_text = PartyAd.build_partynote_text(PartyAd.get_missing_counts())
    end
    if baseline_text == paw_trim(preview_text) then
        paw_set_preview_note_hint("")
        return
    end

    paw_set_preview_note_hint("mismatch", 255, 64, 64)
end

-- Tooltip handlers for static UI hints and row detail.
function PartyAdWindow.OnMouseOverUiTooltip()
    local anchor_window = PartyAdWindow.name
    if SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name then
        anchor_window = SystemData.ActiveWindow.name
    end

    local tooltip_text = paw_get_ui_tooltip_text(anchor_window)
    if tooltip_text ~= "" then
        local ui = PartyAdWindow.ui
        local action = anchor_window == PartyAdWindow.name .. "AdvertiseButton"
        paw_show_text_tooltip(anchor_window, tooltip_text, nil, ui and action and ui.blue, ui and ui.blue)
    end
end

function PartyAdWindow.OnMouseOverEndUiTooltip()
    paw_clear_tooltip()
end

function PartyAdWindow.OnMouseOverPreviewNoteStatus()
    local hint_text = paw_trim(PartyAdWindow.preview_note_hint_text or "")
    if hint_text == "" then
        return
    end

    local anchor_window = PartyAdWindow.name .. "PreviewNoteStatusLabel"
    if SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name then
        anchor_window = SystemData.ActiveWindow.name
    end

    local ui = PartyAdWindow.ui
    paw_show_text_tooltip(anchor_window, "Your party note does not match this preview.\nClick Update to replace it.", nil, nil, ui and ui.blue)
end

function PartyAdWindow.OnMouseOverEndPreviewNoteStatus()
    paw_clear_tooltip()
end

function PartyAdWindow.OnMouseOverLfgScanOption()
    local anchor_window = PartyAdWindow.name .. "ScanLfgLabel"
    if SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name then
        anchor_window = SystemData.ActiveWindow.name
    end

    local note = PartyAd.get_lfg_scan_channel_note()
    if note then
        paw_show_text_tooltip(anchor_window, PAW_LFG_SCAN_TOOLTIP .. "\n" .. note, nil, nil, PartyAdWindow.ui and PartyAdWindow.ui.blue)
        return
    end
    paw_show_text_tooltip(anchor_window, PAW_LFG_SCAN_TOOLTIP)
end

function PartyAdWindow.OnMouseOverEndLfgScanOption()
    paw_clear_tooltip()
end

function PartyAdWindow.OnMouseOverLfgCandidateRow()
    local anchor_window = PartyAdWindow.name
    if SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name then
        anchor_window = SystemData.ActiveWindow.name
    end

    local tooltip_text = paw_get_lfg_entry_tooltip_text(paw_get_lfg_entry_for_window(anchor_window))
    if tooltip_text ~= "" then
        paw_show_text_tooltip(anchor_window, tooltip_text)
    end
end

function PartyAdWindow.OnMouseOverEndLfgCandidateRow()
    paw_clear_tooltip()
end

function PartyAdWindow.OnMouseOverLfgClearLabel()
    local anchor_window = PartyAdWindow.name .. "ClearLabel"
    if SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name then
        anchor_window = SystemData.ActiveWindow.name
    end

    if type(LabelSetTextColor) == "function" then
        LabelSetTextColor(
            PartyAdWindow.name .. "ClearLabel",
            PAW_LFG_CLEAR_HOVER_COLOR.r,
            PAW_LFG_CLEAR_HOVER_COLOR.g,
            PAW_LFG_CLEAR_HOVER_COLOR.b
        )
    end
    paw_show_text_tooltip(anchor_window, PAW_LFG_CLEAR_TOOLTIP, nil, PartyAdWindow.ui and PartyAdWindow.ui.blue)
end

function PartyAdWindow.OnMouseOverEndLfgClearLabel()
    if type(LabelSetTextColor) == "function" then
        LabelSetTextColor(
            PartyAdWindow.name .. "ClearLabel",
            PAW_LFG_CLEAR_COLOR.r,
            PAW_LFG_CLEAR_COLOR.g,
            PAW_LFG_CLEAR_COLOR.b
        )
    end
    paw_clear_tooltip()
end

-- The popup repaints only this line when the player types.
function PartyAdWindow.DrawAdPreview(ad, problem)
    local text = problem or paw_strip_non_icon_label_markup(ad)
    local name = PartyAdWindow.name .. "AdvertisePreviewTextLabel"
    local ui = PartyAdWindow.ui
    if ui then
        ui.text(name, text, problem and ui.red or ui.ink)
    else
        LabelSetText(name, paw_to_wstring(text))
    end
end

function PartyAdWindow.RefreshPreview(missing)
    if not PartyAd then
        return
    end

    missing = missing or PartyAd.get_missing_counts()
    local partynote_preview_text = PartyAd.build_partynote_text(missing)
    local ad, problem, room = PartyAd.build_advertise_text(missing, PartyAdWindow.ad_message_draft)

    if PartyAdWindow.ui then
        local ui = PartyAdWindow.ui
        ui.text(PartyAdWindow.name .. "PreviewNoteTextLabel", partynote_preview_text, ui.ink)
        PartyAdWindow.RefreshAdMessage(problem, room)
    else
        LabelSetText(PartyAdWindow.name .. "PreviewNoteTextLabel", paw_to_wstring(partynote_preview_text))
    end
    if not PartyAdWindow.ad_message_draft then PartyAdWindow.DrawAdPreview(ad, problem) end
    PartyAdWindow.RefreshPartynoteSyncHint(partynote_preview_text)
end

function PartyAdWindow.RefreshAll()
    if PartyAdWindow.is_refreshing then
        return
    end
    PartyAdWindow.is_refreshing = true
    PartyAdWindow.RefreshTargets()
    PartyAdWindow.RefreshPurpose()
    PartyAdWindow.RefreshOptions()
    local missing, counts = PartyAd.get_missing_counts(PartyAdWindow.roster_rows)
    PartyAdWindow.RefreshCounts(missing, counts)
    PartyAdWindow.RefreshPreview(missing)
    if PartyAdWindow.RefreshRecruit then PartyAdWindow.RefreshRecruit() end
    PartyAdWindow.is_refreshing = false
end

-- Purpose text persistence from the UI input control.
function PartyAdWindow.SavePurposeFromUi()
    if not PartyAd then
        return
    end
    local text = tostring(TextEditBoxGetText(PartyAdWindow.name .. "PurposeEditBox") or "")
    local mode = PartyAd.get_purpose_mode()
    if mode == PartyAd.PURPOSE_CUSTOM_KEY then
        PartyAd.set_purpose(text)
        return
    end

    if paw_trim(text) ~= paw_trim(PartyAd.get_purpose()) then
        PartyAd.set_purpose(text)
    end
end

-- Purpose and option event handlers.
local function paw_settings_changed(edited)
    if PartyAd.finder and PartyAd.finder.settings_changed then PartyAd.finder.settings_changed(edited) end
end

local function paw_toggle_option(saved_key, button_name_suffix)
    if PartyAdWindow.is_refreshing or not PartyAd or not PartyAd.saved then
        return
    end

    local button_name = PartyAdWindow.name .. button_name_suffix
    local draft = PartyAdWindow.settings_draft
    local next_state = (draft or PartyAd.saved)[saved_key] ~= true
    ButtonSetPressedFlag(button_name, next_state)
    if draft then
        draft[saved_key] = next_state
        PartyAdWindow.DrawSettings()
        return
    end
    if saved_key == "use_detected_roles_for_needs" then
        local set_detection = PartyAd.set_recruit_detection or PartyAd.set_use_detected_roles_for_needs
        set_detection(next_state)
    elseif saved_key == "use_auto_partynote" then
        PartyAd.set_use_auto_partynote(next_state)
    elseif saved_key == "use_lfg_scan" and type(PartyAd.set_use_lfg_scan) == "function" then
        PartyAd.set_use_lfg_scan(next_state)
    else
        PartyAd.saved[saved_key] = next_state
    end
    if saved_key=="use_detected_roles_for_needs" or saved_key=="use_scoreboard_spec_check" then
        paw_settings_changed()
    end
    PartyAdWindow.RefreshAll()
end

local function paw_get_selected_combo_item(combo_name, items)
    local selected_index = ComboBoxGetSelectedMenuItem(combo_name)
    if type(selected_index) ~= "number" or selected_index < 1 or selected_index > #items then
        return nil
    end
    return items[selected_index]
end

local function paw_adjust_target(role_key, delta)
    PartyAdWindow.SavePurposeFromUi()
    if PartyAd.adjust_target(role_key, delta) then paw_settings_changed(role_key) end
    PartyAdWindow.RefreshAll()
end

function PartyAdWindow.OnPurposeFocusLost()
    PartyAdWindow.SavePurposeFromUi()
    if PartyAd.finder and PartyAd.finder.manual_changed then PartyAd.finder.manual_changed() end
    PartyAdWindow.RefreshAll()
end

function PartyAdWindow.OnPurposeTextChanged()
    if PartyAdWindow.is_refreshing then
        return
    end
    PartyAdWindow.SavePurposeFromUi()
    PartyAdWindow.RefreshPurposeCombo()
    if PartyAdWindow.RefreshRecruitAction then PartyAdWindow.RefreshRecruitAction() end
    PartyAdWindow.RefreshPreview()
end

function PartyAdWindow.OnSelChangedPurposePreset()
    if PartyAdWindow.is_refreshing then
        return
    end

    local item = paw_get_selected_combo_item(PartyAdWindow.purpose_combo_name, PartyAdWindow.purpose_combo_items)
    if not item or not item.key then
        return
    end
    PartyAdWindow.SelectPurpose(item.key)
end

-- The lobby and preset menu share the same live purpose confirmation.
function PartyAdWindow.SelectPurpose(key)
    if PartyAd.finder and PartyAd.finder.propose_purpose and PartyAd.finder.propose_purpose(key) then return end
    PartyAd.set_purpose_mode(key)
    paw_settings_changed()
    PartyAdWindow.RefreshAll()
end

function PartyAdWindow.OnToggleSpecCheck()
    paw_toggle_option("use_scoreboard_spec_check", "UseSpecCheckButton")
end

function PartyAdWindow.OnToggleAutoNote()
    paw_toggle_option("use_auto_partynote", "AutoNoteButton")
end

function PartyAdWindow.OnToggleLfgScan()
    if not PartyAd.has_lfg_scan_channel() then
        return
    end
    paw_toggle_option("use_lfg_scan", "ScanLfgButton")
end

function PartyAdWindow.OnToggleDetectedNeeds()
    paw_toggle_option("use_detected_roles_for_needs", "UseDetectedNeedsButton")
end

function PartyAdWindow.OnToggleSpecCheckLabel()
    PartyAdWindow.OnToggleSpecCheck()
end

function PartyAdWindow.OnToggleLfgScanLabel()
    PartyAdWindow.OnToggleLfgScan()
end

function PartyAdWindow.OnToggleDetectedNeedsLabel()
    PartyAdWindow.OnToggleDetectedNeeds()
end

function PartyAdWindow.OnHyperLinkLButtonUp(link_data, flags, x, y)
    if PartyAd and type(PartyAd.handle_hyperlink_lbutton_up) == "function" then
        if PartyAd.handle_hyperlink_lbutton_up(link_data, flags, x, y) then
            return
        end
    end

    if EA_ChatWindow and type(EA_ChatWindow.OnHyperLinkLButtonUp) == "function" then
        EA_ChatWindow.OnHyperLinkLButtonUp(link_data, flags, x, y)
    end
end

function PartyAdWindow.OnHyperLinkRButtonUp(link_data, flags, x, y)
    if EA_ChatWindow and type(EA_ChatWindow.OnHyperLinkRButtonUp) == "function" then
        EA_ChatWindow.OnHyperLinkRButtonUp(link_data, flags, x, y)
    end
end

function PartyAdWindow.OnSelChangedSelfRole()
    if PartyAdWindow.is_refreshing or not PartyAd or not PartyAd.saved then
        return
    end

    local item = paw_get_selected_combo_item(PartyAdWindow.self_role_combo_name, PartyAdWindow.self_role_combo_items)
    if not item or not item.key then
        return
    end

    PartyAd.set_self_role(item.key)
    paw_settings_changed()
    PartyAdWindow.RefreshAll()
end

-- Target adjustment button handlers.
function PartyAdWindow.OnMinusTank()
    paw_adjust_target(PartyAd.ROLE_TANK, -1)
end

function PartyAdWindow.OnPlusTank()
    paw_adjust_target(PartyAd.ROLE_TANK, 1)
end

function PartyAdWindow.OnMinusHealer()
    paw_adjust_target(PartyAd.ROLE_HEALER, -1)
end

function PartyAdWindow.OnPlusHealer()
    paw_adjust_target(PartyAd.ROLE_HEALER, 1)
end

function PartyAdWindow.OnMinusDps()
    paw_adjust_target(PartyAd.ROLE_DPS, -1)
end

function PartyAdWindow.OnPlusDps()
    paw_adjust_target(PartyAd.ROLE_DPS, 1)
end

function PartyAdWindow.OnMinusCarry()
    paw_adjust_target("carry", -1)
end

function PartyAdWindow.OnPlusCarry()
    paw_adjust_target("carry", 1)
end

-- Action button handlers.
function PartyAdWindow.StartPartynoteGrace()
    PartyAdWindow.partynote_hint_grace_remaining_seconds = PartyAdWindow.partynote_hint_grace_seconds
    PartyAdWindow.partynote_refresh_after_grace_pending = true
    paw_set_preview_note_hint("")
end

function PartyAdWindow.OnUpdateNote()
    if PartyAd.note_action_reason() then return end
    PartyAdWindow.SavePurposeFromUi()
    PartyAd.apply_partynote()
    PartyAdWindow.StartPartynoteGrace()
    PartyAdWindow.RefreshAll()
end

function PartyAdWindow.OnAdvertise()
    -- Disabled without LFG: the tooltip explains, so do nothing and print nothing.
    if PartyAdWindow.advertise_reason or not PartyAd.is_in_lfg_channel() then
        return
    end
    PartyAdWindow.SavePurposeFromUi()
    PartyAd.advertise_lfg()
    PartyAdWindow.RefreshAll()
end

function PartyAdWindow.OnClearNote()
    if PartyAd.note_action_reason() then return end
    PartyAdWindow.SavePurposeFromUi()
    PartyAd.clear_partynote(true)
    PartyAdWindow.RefreshAll()
end

function PartyAdWindow.OnClearLfgCandidates()
    if PartyAd and type(PartyAd.clear_lfg_candidates) == "function" then
        PartyAd.clear_lfg_candidates()
    end
    PartyAdWindow.RefreshLfgScan()
end

-- Use the same conversion and tooltip paths in both full views.
PartyAdWindow.ShowWidgetTip = paw_show_text_tooltip
PartyAdWindow.HideWidgetTip = paw_clear_tooltip
PartyAdWindow.CandidateHistory = paw_get_lfg_entry_tooltip_text
