PartyAd = PartyAd or {}

-- UI refresh hooks triggered by runtime events/actions.
local function pa_window_is_showing()
    if not PartyAdWindow then
        return false
    end

    if type(PartyAdWindow.IsShowing) == "function" then
        return PartyAdWindow.IsShowing()
    end

    if type(PartyAdWindow.showing) == "function" then
        return PartyAdWindow.showing()
    end

    return false
end

-- A recruiting session belongs to the open PartyAd views, independently of
-- Finder listings. The standalone Recruit shell has no other views.
function PartyAd.recruit_tools_active()
    if PartyAdWindow and PartyAdWindow.EnterRecruit then
        return PartyAd.recruit_state == "active"
    end
    return pa_window_is_showing()
end

function PartyAd.refresh_window()
    if PartyAdWindow and PartyAdWindow.RefreshRecruitTools then
        PartyAdWindow.RefreshRecruitTools()
    end
    if not pa_window_is_showing() then
        return
    end

    if type(PartyAdWindow.RefreshAll) == "function" then
        PartyAdWindow.RefreshAll()
    elseif type(PartyAdWindow.RefreshCounts) == "function" then
        PartyAdWindow.RefreshCounts()
    end
end

function PartyAd.refresh_window_runtime_state()
    if not pa_window_is_showing() then
        return
    end

    local refreshed = false
    if type(PartyAdWindow.RefreshCounts) == "function" then
        PartyAdWindow.RefreshCounts()
        refreshed = true
    end
    if type(PartyAdWindow.RefreshOptions) == "function" then
        PartyAdWindow.RefreshOptions()
        refreshed = true
    end
    if type(PartyAdWindow.RefreshPreview) == "function" then
        PartyAdWindow.RefreshPreview()
        refreshed = true
    end

    if not refreshed and type(PartyAdWindow.RefreshAll) == "function" then
        PartyAdWindow.RefreshAll()
    end
end

-- Automatic notes follow roster changes and explicit changes to the type of spot.
local pa_note_roster
local PA_NOTE_SETTLE_SECONDS = 0.5
local PA_NOTE_REPLY_TIMEOUT_SECONDS = 5

local function pa_auto_note_enabled()
    return PartyAd.saved.use_auto_partynote and PartyAd.recruit_tools_active()
end

local function pa_can_update_note()
    if not PartyAd.is_party_leader() or type(IsWarBandActive) ~= "function" or IsWarBandActive() ~= false then
        return false
    end
    local group = GameData.Player.Group
    if group and group.Settings and group.Settings.isPublic == false then return false end
    local others = type(GetNumGroupmates) == "function" and GetNumGroupmates()
    return type(others) == "number" and others > 0 and others < PartyAd.PARTY_SIZE
end

-- The Recruit frame already runs its own clock. Elsewhere only a pending
-- roster check needs an update handler, including when Finder is disabled.
local pa_note_clock
local function pa_sync_note_clock(background)
    local event = background and PartyAd.pending_auto_partynote and SystemData.Events.UPDATE_PROCESSED
    if event and not pa_note_clock then
        RegisterEventHandler(event, "PartyAd.OnBackgroundNote")
        pa_note_clock = event
    elseif not event and pa_note_clock then
        UnregisterEventHandler(pa_note_clock, "PartyAd.OnBackgroundNote")
        pa_note_clock = nil
    end
end

function PartyAd.OnBackgroundNote()
    if not PartyAd.pending_auto_partynote or pa_window_is_showing() then
        pa_sync_note_clock(false)
        return
    end
    PartyAd.process_auto_partynote(SystemData.UpdateProcessed.Time)
end

function PartyAd.cancel_auto_partynote()
    local pending = PartyAd.pending_auto_partynote
    PartyAd.pending_auto_partynote = nil
    pa_sync_note_clock(false)
    if pending and pending.event then
        UnregisterEventHandler(pending.event, "PartyAd.OnOpenPartyUpdated")
    end
end

-- Showing or restoring the window only records the current roster.
function PartyAd.reset_auto_partynote()
    PartyAd.cancel_auto_partynote()
    pa_note_roster = pa_auto_note_enabled() and PartyAd.get_party_roster_key() or nil
end

-- Let quick toggles settle, then verify the same roster and note ownership as on a join.
function PartyAd.queue_recruit_note()
    if not pa_auto_note_enabled() or not pa_can_update_note() then return end
    PartyAd.cancel_auto_partynote()
    PartyAd.pending_auto_partynote = { remaining = 3 }
    pa_sync_note_clock(not pa_window_is_showing())
end

local function pa_check_note_roster()
    if not pa_auto_note_enabled() then return end
    local roster = PartyAd.get_party_roster_key()
    local changed = pa_note_roster ~= nil and roster ~= pa_note_roster
    pa_note_roster = roster
    if roster == "" or not pa_can_update_note() then
        PartyAd.cancel_auto_partynote()
    elseif changed then
        PartyAd.cancel_auto_partynote()
        -- Allow the two-second Finder roster check to reopen assigned
        -- vacancies before comparing the leader's live note.
        PartyAd.pending_auto_partynote = { remaining = PartyAd.finder_manual_targets and 3 or PA_NOTE_SETTLE_SECONDS }
        pa_sync_note_clock(not pa_window_is_showing())
    end
end

-- End the lookup before sending. The command can cause another group or listing event.
local function pa_finish_auto_note(note)
    PartyAd.cancel_auto_partynote()
    if not PartyAd.is_partyad_note(note) or not pa_auto_note_enabled() or not pa_can_update_note()
        or pa_note_roster ~= PartyAd.get_party_roster_key() then return end
    local text = PartyAd.build_partynote_text(PartyAd.get_missing_counts())
    if note ~= text and PartyAd.send_partynote(text) then
        PartyAdWindow.StartPartynoteGrace()
    end
end

function PartyAd.OnOpenPartyUpdated()
    local pending = PartyAd.pending_auto_partynote
    if not pending or not pending.event then return end
    -- Other searches can finish first. Wait for our own roster or the timeout.
    local note = PartyAd.get_auto_partynote(pa_note_roster)
    if note ~= nil then pa_finish_auto_note(note) end
end

-- Explicit opt-in and roster changes require the same live note verification.
local function pa_sync_auto_note()
    if not pa_note_roster or pa_note_roster == "" or not pa_auto_note_enabled() or not pa_can_update_note() then return end

    local note = PartyAd.get_auto_partynote()
    if note ~= nil then
        pa_finish_auto_note(note)
        return
    end

    local event = SystemData.Events.SOCIAL_OPENPARTY_UPDATED
    local request = GameData.OpenPartyRequestType and GameData.OpenPartyRequestType.ALL
    if not event or event == 0 or request == nil or type(SendOpenPartySearchRequest) ~= "function"
        or type(GetOpenPartyFullList) ~= "function" or type(RegisterEventHandler) ~= "function"
        or type(UnregisterEventHandler) ~= "function" then
        return
    end
    PartyAd.pending_auto_partynote = { event = event, remaining = PA_NOTE_REPLY_TIMEOUT_SECONDS }
    pa_sync_note_clock(not pa_window_is_showing())
    RegisterEventHandler(event, "PartyAd.OnOpenPartyUpdated")
    if not pcall(SendOpenPartySearchRequest, request) then
        PartyAd.cancel_auto_partynote()
    end
end

function PartyAd.set_use_auto_partynote(enabled)
    if PartyAd.saved.use_auto_partynote == enabled then return end
    PartyAd.saved.use_auto_partynote = enabled == true
    PartyAd.reset_auto_partynote()
    if enabled then pa_sync_auto_note() end
end

-- Use the window's existing clock to coalesce quick joins and expire unanswered requests.
function PartyAd.process_auto_partynote(elapsed)
    local pending = PartyAd.pending_auto_partynote
    pending.remaining = pending.remaining - elapsed
    if pending.remaining > 0 then return end
    PartyAd.cancel_auto_partynote()
    if not pending.event then pa_sync_auto_note() end
end

-- Party event dispatch.
function PartyAd.OnPartyUpdated()
    if PartyAd.party_roles then
        PartyAd.finder.party.prune_roles()
        if not pa_window_is_showing() then
            if not PartyAd.party_roles then PartyAd.unregister_runtime_events(true) end
            if not PartyAd.recruit_state then return end
        end
    end
    pa_check_note_roster()
    PartyAd.sync_auto_inviter()
    if PartyAd.finder and PartyAd.finder.manual_changed then PartyAd.finder.manual_changed() end
    if PartyAdWindow and PartyAdWindow.RefreshRecruitTools then PartyAdWindow.RefreshRecruitTools() end
    if not pa_window_is_showing() then return end
    local changed = 0
    if type(PartyAd.update_lfg_candidate_party_status) == "function" then
        changed = PartyAd.update_lfg_candidate_party_status()
    end
    PartyAd.refresh_window_runtime_state()
    if changed > 0 and PartyAdWindow and type(PartyAdWindow.RefreshLfgScan) == "function" then
        PartyAdWindow.RefreshLfgScan()
    end
end

-- Runtime event subscription helpers.
local function pa_get_runtime_events()
    if not (SystemData and type(SystemData.Events) == "table") then
        return nil
    end

    local events = {}
    local defs = SystemData.Events
    if defs.LOADING_END ~= nil then
        events[#events + 1] = defs.LOADING_END
    end
    if defs.GROUP_UPDATED ~= nil then
        events[#events + 1] = defs.GROUP_UPDATED
    end
    if defs.GROUP_SET_LEADER ~= nil then
        events[#events + 1] = defs.GROUP_SET_LEADER
    end
    if defs.GROUP_PLAYER_ADDED ~= nil then
        events[#events + 1] = defs.GROUP_PLAYER_ADDED
    end
    if defs.BATTLEGROUP_UPDATED ~= nil then
        events[#events + 1] = defs.BATTLEGROUP_UPDATED
    end
    if defs.GROUP_LEAVE ~= nil then
        events[#events + 1] = defs.GROUP_LEAVE
    end
    if defs.GROUP_SETTINGS_PRIVACY_UPDATED ~= nil then
        events[#events + 1] = defs.GROUP_SETTINGS_PRIVACY_UPDATED
    end

    if #events == 0 then
        return nil
    end
    return events
end

local function pa_for_each_runtime_event(callback)
    if type(callback) ~= "function" then
        return false
    end

    local events = pa_get_runtime_events()
    if not events then
        return false
    end

    for i = 1, #events do
        callback(events[i])
    end
    return true
end

-- LFG scan subscription helpers.
local function pa_get_lfg_scan_event()
    if type(TextLogGetUpdateEventId) ~= "function" then
        return nil
    end

    local ok, event_id = pcall(TextLogGetUpdateEventId, "Chat")
    if not ok then
        return nil
    end
    return event_id
end

-- No chat listener without a channel to scan; the names subscription below
-- re-syncs this when LFG or General is joined.
local function pa_lfg_scan_should_be_registered()
    if not (PartyAd.saved and PartyAd.saved.use_lfg_scan == true) then
        return false
    end
    return pa_window_is_showing() and PartyAd.has_lfg_scan_channel()
end

local function pa_get_chat_channels_event()
    if not (SystemData and type(SystemData.Events) == "table") then
        return nil
    end
    return SystemData.Events.CHANNEL_NAMES_UPDATED
end

-- The channel-name cache lives exactly as long as this subscription, which
-- follows the visible window so per-line matching and button states never
-- reread the channel list.
local function pa_register_chat_channels_event()
    local event_id = pa_get_chat_channels_event()
    if event_id == nil or PartyAd._chat_channels_event_registered == true then
        return
    end
    RegisterEventHandler(event_id, "PartyAd.OnChatChannelsUpdated")
    PartyAd._chat_channels_event_registered = true
    PartyAd.invalidate_chat_channels()
end

local function pa_unregister_chat_channels_event()
    if PartyAd._chat_channels_event_registered ~= true then
        return
    end
    local event_id = pa_get_chat_channels_event()
    if event_id ~= nil and type(UnregisterEventHandler) == "function" then
        UnregisterEventHandler(event_id, "PartyAd.OnChatChannelsUpdated")
    end
    PartyAd._chat_channels_event_registered = false
    PartyAd.invalidate_chat_channels()
end

function PartyAd.register_lfg_scan_event()
    if PartyAd._lfg_scan_event_registered == true then
        return
    end
    if type(RegisterEventHandler) ~= "function" then
        return
    end

    local event_id = pa_get_lfg_scan_event()
    if event_id == nil then
        return
    end

    RegisterEventHandler(event_id, "PartyAd.OnChatLogUpdated")
    PartyAd._lfg_scan_event_registered = true
end

function PartyAd.unregister_lfg_scan_event()
    if PartyAd._lfg_scan_event_registered ~= true then
        return
    end
    if type(UnregisterEventHandler) ~= "function" then
        PartyAd._lfg_scan_event_registered = false
        return
    end

    local event_id = pa_get_lfg_scan_event()
    if event_id ~= nil then
        UnregisterEventHandler(event_id, "PartyAd.OnChatLogUpdated")
    end
    PartyAd._lfg_scan_event_registered = false
end

-- Joins/leaves change which features are available: re-gate, then redraw.
function PartyAd.OnChatChannelsUpdated()
    PartyAd.invalidate_chat_channels()
    PartyAd.sync_lfg_scan_subscription()
    PartyAd.refresh_window()
end

local function pa_get_lfg_social_search_event()
    if not (SystemData and type(SystemData.Events) == "table") then
        return nil
    end
    return SystemData.Events.SOCIAL_SEARCH_UPDATED
end

function PartyAd.register_lfg_social_search_event()
    if PartyAd._lfg_social_search_event_registered == true then
        return
    end
    if type(RegisterEventHandler) ~= "function" then
        return
    end

    local event_id = pa_get_lfg_social_search_event()
    if event_id == nil then
        return
    end

    RegisterEventHandler(event_id, "PartyAd.OnSocialSearchUpdated")
    PartyAd._lfg_social_search_event_registered = true
end

function PartyAd.unregister_lfg_social_search_event()
    if PartyAd._lfg_social_search_event_registered ~= true then
        return
    end
    if type(UnregisterEventHandler) ~= "function" then
        PartyAd._lfg_social_search_event_registered = false
        return
    end

    local event_id = pa_get_lfg_social_search_event()
    if event_id ~= nil then
        UnregisterEventHandler(event_id, "PartyAd.OnSocialSearchUpdated")
    end
    PartyAd._lfg_social_search_event_registered = false
end

function PartyAd.sync_lfg_social_search_subscription()
    local has_work = false
    if type(PartyAd.has_lfg_social_lookup_work) == "function" then
        has_work = PartyAd.has_lfg_social_lookup_work()
    end

    if pa_lfg_scan_should_be_registered() and has_work then
        PartyAd.register_lfg_social_search_event()
    else
        PartyAd.unregister_lfg_social_search_event()
    end
end

function PartyAd.sync_lfg_scan_subscription()
    if pa_lfg_scan_should_be_registered() then
        PartyAd.register_lfg_scan_event()
    else
        PartyAd.unregister_lfg_scan_event()
        if type(PartyAd.cancel_lfg_social_lookup_queue) == "function" then
            PartyAd.cancel_lfg_social_lookup_queue(true)
        else
            PartyAd.unregister_lfg_social_search_event()
        end
        if type(PartyAd.cancel_lfg_social_debug_search) == "function" then
            PartyAd.cancel_lfg_social_debug_search(true)
        end
    end
    PartyAd.sync_lfg_social_search_subscription()
end

function PartyAd.OnChatLogUpdated(update_type, filter_type)
    if not (PartyAd.saved and PartyAd.saved.use_lfg_scan == true) then
        PartyAd.sync_lfg_scan_subscription()
        return
    end
    if not pa_window_is_showing() then
        PartyAd.sync_lfg_scan_subscription()
        return
    end

    local added = SystemData and SystemData.TextLogUpdate and SystemData.TextLogUpdate.ADDED
    if added ~= nil and update_type ~= added then
        return
    end
    if not (type(TextLogGetNumEntries) == "function" and type(TextLogGetEntry) == "function") then
        return
    end

    local ok_count, count = pcall(TextLogGetNumEntries, "Chat")
    if not ok_count or type(count) ~= "number" or count <= 0 then
        return
    end
    local ok_entry, _, entry_filter, text = pcall(TextLogGetEntry, "Chat", count - 1)
    if not ok_entry then
        return
    end

    PartyAd.handle_lfg_chat_message(entry_filter or filter_type, text, filter_type)
end

function PartyAd.OnSocialSearchUpdated()
    if not (PartyAd.saved and PartyAd.saved.use_lfg_scan == true) then
        PartyAd.unregister_lfg_social_search_event()
        return
    end
    if not pa_window_is_showing() then
        if type(PartyAd.cancel_lfg_social_lookup_queue) == "function" then
            PartyAd.cancel_lfg_social_lookup_queue(true)
        else
            PartyAd.unregister_lfg_social_search_event()
        end
        if type(PartyAd.cancel_lfg_social_debug_search) == "function" then
            PartyAd.cancel_lfg_social_debug_search(true)
        end
        PartyAd.sync_lfg_social_search_subscription()
        return
    end

    if type(PartyAd.handle_lfg_social_search_updated) == "function" then
        PartyAd.handle_lfg_social_search_updated()
    end
end

function PartyAd.register_runtime_events()
    if type(RegisterEventHandler) ~= "function" then
        return
    end

    if pa_window_is_showing() then
        pa_sync_note_clock(false)
        pa_register_chat_channels_event()
    end
    if PartyAd._runtime_events_registered == true then return end
    local registered = pa_for_each_runtime_event(function(event_id)
        RegisterEventHandler(event_id, "PartyAd.OnPartyUpdated")
    end)
    if not registered then
        return
    end
    PartyAd._runtime_events_registered = true
    -- Saving an explicit opt-in can already have started a verified lookup.
    if not PartyAd.pending_auto_partynote then PartyAd.reset_auto_partynote() end
end

local function pa_watch_party()
    if PartyAd.party_roles then return true end
    if not PartyAd.recruit_state then return false end
    if PartyAdWindow and PartyAdWindow.CompactShowing and PartyAdWindow.CompactShowing() then return true end
    return PartyAd.recruit_state == "active" and (PartyAd.saved.use_auto_partynote or PartyAd.saved.use_auto_inviter)
end

function PartyAd.unregister_runtime_events(leaving_tab)
    pa_unregister_chat_channels_event()
    if leaving_tab and pa_watch_party() then
        pa_sync_note_clock(true)
        return
    end
    PartyAd.cancel_auto_partynote()
    pa_note_roster = nil
    if PartyAd._runtime_events_registered ~= true then
        return
    end
    if type(UnregisterEventHandler) ~= "function" then
        return
    end

    local unregistered = pa_for_each_runtime_event(function(event_id)
        UnregisterEventHandler(event_id, "PartyAd.OnPartyUpdated")
    end)
    if not unregistered then
        PartyAd._runtime_events_registered = false
        return
    end
    PartyAd._runtime_events_registered = false
end

-- Pause releases only PartyAd's invitation session and pending note work.
-- Resume starts from the current roster without replaying missed joins.
function PartyAd.set_recruit_state(state, invite_changed)
    local previous = PartyAd.recruit_state
    local changed = previous ~= state
    PartyAd.recruit_state = state
    if pa_window_is_showing() or pa_watch_party() then
        if changed then PartyAd.reset_auto_partynote() end
        PartyAd.register_runtime_events()
    else
        PartyAd.unregister_runtime_events()
    end
    PartyAd.sync_auto_inviter(invite_changed)
    if changed and PartyAd.finder and PartyAd.finder.recruit_state_changed then
        PartyAd.finder.recruit_state_changed(previous, state)
    end
    PartyAd.refresh_window()
end

-- Addon lifecycle entrypoints.
function PartyAd.Initialize()
    PartyAd.ensure_saved_defaults()
    PartyAd.recruit_state = nil
    PartyAd._runtime_events_registered = false
    PartyAd._lfg_scan_event_registered = false
    PartyAd._lfg_social_search_event_registered = false
    PartyAd.copy_link_window_initialized = false
    if PartyAd.finder then PartyAd.finder.initialize() end

    if LibSlash and type(LibSlash.RegisterSlashCmd) == "function" then
        if not (LibSlash.IsSlashCmdRegistered and LibSlash.IsSlashCmdRegistered("partyad")) then
            LibSlash.RegisterSlashCmd("partyad", function(msg) PartyAd.on_slash(msg) end)
        end
    end

    if pa_window_is_showing() then
        PartyAd.register_runtime_events()
    end
    PartyAd.sync_lfg_scan_subscription()
    if type(PartyAd.seed_lfg_candidates_from_chat_log) == "function" then
        PartyAd.seed_lfg_candidates_from_chat_log()
    end

    PartyAd.print("Loaded. Use /partyad to open the window.")
end

function PartyAd.Shutdown()
    PartyAd.party_roles = nil
    PartyAd.recruit_state = nil
    if PartyAdWindow and PartyAdWindow.ShutdownFinder then PartyAdWindow.ShutdownFinder() end
    if PartyAd.finder then PartyAd.finder.shutdown() end
    PartyAd.stop_auto_inviter()
    PartyAd.unregister_lfg_scan_event()
    PartyAd.unregister_lfg_social_search_event()
    PartyAd.unregister_runtime_events()
    if type(PartyAd.HideCopyLink) == "function" then
        PartyAd.HideCopyLink()
    end
    PartyAd.copy_link_window_initialized = false
end
