-- Keep the LFG preview visible while editing a preset's recruiting message.
-- Only Save changes the character's preferences.
local W, ui = PartyAdWindow, PartyAdWindow.ui
local b, popup = W.name, "PartyAdMessageWindow"
local link, box = b .. "AdMessage", popup .. "Box"
local built, popup_built

-- Roster and settings changes rebuild the generated parts of the ad.
-- Each keystroke only needs those strings and the contents of the field.
function W.OnAdMessageChanged()
    local draft = W.ad_message_draft
    if not draft then return end
    local ad, reason, room, text = PartyAd.format_lfg_message(draft.head, draft.suffix, tostring(TextEditBoxGetText(box)))
    W.DrawAdPreview(ad, reason)
    if not room then reason = "No open roles." end
    local current = PartyAd.saved.lfg_messages[draft.key] or ""
    local clear = text == "" and current ~= ""
    local hint = reason or (clear and "Remove the saved message." or (room - #text) .. " left")
    ui.text(popup .. "Status", hint, reason and ui.red or ui.muted)
    ui.action(popup .. "Save", clear and "Clear" or "Save", reason or text == current, draft.key)
    return text
end

-- Keep a draft across party events but never apply it to a new purpose.
function W.ResetAdMessage()
    if W.ad_message_draft then
        W.ad_message_draft = nil
        WindowAssignFocus(box, false)
        WindowSetShowing(popup, false)
    end
end

function W.CancelAdMessage()
    if not W.ad_message_draft then return end
    W.ResetAdMessage()
    W.RefreshPreview()
end

function W.SaveAdMessage()
    local draft = W.ad_message_draft
    if not draft or not W.IsShowing() or draft.key ~= PartyAd.get_purpose_mode() then return end
    PartyAd.build_advertise_text(nil, draft)
    local text = W.OnAdMessageChanged()
    if not text then return end
    PartyAd.saved.lfg_messages[draft.key] = text ~= "" and text or nil
    W.CancelAdMessage()
end

-- Place the editor above the preview and create its actions on first use.
local function paw_edit_message()
    local key = PartyAd.get_purpose_mode()
    local preset = PartyAd.find_purpose_preset(key)
    if not preset or not W.IsShowing() or W.ad_message_draft then return end
    if not popup_built then
        ui.fill(popup, "Base", 6, 33, 548, 103, 16, 19, 24)
        ui.label(popup, "Status", 23, 94, 296, "", ui.muted, ui.small, "leftcenter")
        ui.link(popup, "Cancel", 321, 94, 84, "Cancel", W.CancelAdMessage)
        ui.button(popup, "Save", 416, 87, 124, "Save", W.SaveAdMessage)
        popup_built = true
    end
    ui.text(popup .. "TitleBarText", "LFG message for " .. preset.text, ui.gold)
    TextEditBoxSetText(box, ui.wide(PartyAd.saved.lfg_messages[key] or ""))
    W.ad_message_draft = { key = key }
    W.RefreshPreview()
    WindowSetShowing(popup, true)
    WindowAssignFocus(box, true)
end

-- Start both captions directly under Update.
function W.BuildAdMessage()
    ui.link(b, "AdMessage", 741, 553, 108, "Add message", paw_edit_message,
        "Save a message for this activity's public LFG ad.", ui.small, "leftcenter")
    built = true
end

function W.RefreshAdMessage(problem, available)
    if not built then return end
    local key = PartyAd.get_purpose_mode()
    if W.ad_message_draft and W.ad_message_draft.key ~= key then W.ResetAdMessage() end
    local editing = W.ad_message_draft ~= nil
    local saved = PartyAd.saved.lfg_messages[key]
    ui.show(link, not editing and key ~= PartyAd.PURPOSE_CUSTOM_KEY and available ~= nil)
    ui.action(link, saved and "Edit message" or "Add message", false, key)
    if editing then W.OnAdMessageChanged() end
    local reason = editing and "Save or cancel your LFG message first." or problem
    if W.advertise_reason ~= reason then
        W.advertise_reason = reason
        ButtonSetDisabledFlag(b .. "AdvertiseButton", reason ~= nil or not PartyAd.is_in_lfg_channel())
    end
end
