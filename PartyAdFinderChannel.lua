-- PartyAd Finder's private transport state. Only the player's own custom
-- channel membership carries listings. The public LFG scanner stays separate.
PartyAd = PartyAd or {}
local C = {}
PartyAd.finder_channel = C

-- Channel identity and lifecycle. Report priority even with the UI closed.
local NAME = "PartyAdFinder"
local KEY = string.lower(NAME)
local JOIN = "/channeljoin " .. NAME
local LEAVE = "/channelleave " .. NAME
local TIMEOUT = 10
local LOGIN_NOTICE_DELAY, ENABLE_NOTICE_DELAY = 20, 2
-- WAR-64 sends untagged membership notices for all custom channels on
-- Chat filter 6. This is separate from the numbered channels (57 to 65).
local CHANNEL_NOTICE_FILTER = 6
local current = {
    name = NAME,
    state = "off",
    enabled = false,
    ready = false,
    connected = false,
    needs_slot = false,
    owned = false,
}
local ready, loading, enabled = false, false, false
local character, request, bound, recovering, timeout, delay, final_end
local full_channels, full_lines, warned_full, notice_delay
local errors = {
    channels = "Waiting for chat channels.",
    display = "Chat filtering unavailable. Check your chat tabs.",
    full = "Your custom channel list is full. See /channellist.",
    refused = "The server declined the Finder channel request.",
    timeout = "Couldn't confirm Finder membership. Retry to reconnect.",
    release = "Finder stopped. Check /channellist before leaving PartyAdFinder.",
    lost = "You're no longer in PartyAdFinder. Finder is off.",
    unavailable = "Finder chat is unavailable.",
}

function PartyAd.get_finder_channel_state()
    return current
end

-- A legacy wide string may have the same low bytes as an ASCII channel name
-- or packet. Accept that conversion only if the original round-trips exactly.
local function pa_text(value)
    if type(value) == "string" then
        return value
    end
    if type(value) == "wstring" and WStringToString and towstring then
        local text = WStringToString(value)
        if text and towstring(text) == value then
            return text
        end
    end
end

local function pa_sender(value)
    local name = pa_text(value)
    if name and name ~= "" then
        return name:match("^[^^]+")
    end
end

local function pa_player()
    return pa_sender(GameData and GameData.Player and GameData.Player.name)
end

-- Read on membership transitions and immediately before sending, never on a
-- received line. Missing or ambiguous data is not evidence of a free slot.
local function pa_scan()
    if type(GetChatChannelNames) ~= "function" then
        return
    end
    local ok, list = pcall(GetChatChannelNames)
    local filters = SystemData and SystemData.ChatLogFilters
    if not ok or type(list) ~= "table" or not next(list) or not filters then
        return
    end
    local number, filter, free
    local has_lfg = false
    for id, info in pairs(list) do
        local n = type(info) == "table" and info.number
        if type(n) ~= "number" or n < 1 or n > 9 or filters["CHANNEL_" .. n] ~= id then
            return
        end
        local name = pa_text(info.name)
        -- A non-ASCII channel on a legacy client still occupies its slot.
        if name == "" or (not name and type(info.name) ~= "wstring") then
            return
        end
        local key = name and string.lower(name)
        if key == "lfg" then
            has_lfg = true
        elseif key == KEY then
            if number or n < 3 then
                return
            end
            number, filter = n, id
        end
    end
    -- Region and Region-RvR are reserved even when they are not in the map.
    for n = 3, 9 do
        local id = filters["CHANNEL_" .. n]
        if not id then
            return
        end
        if not list[id] and not free then
            free = n
        end
    end
    -- Reuse the membership check for the button. Public posts resolve the
    -- actual LFG slot by name at click time, independently of Finder.
    if current.has_lfg ~= has_lfg then
        current.has_lfg = has_lfg
        if current.connected and PartyAd.finder and PartyAd.finder.changed then PartyAd.finder.changed() end
    end
    return number, filter, free or false, list
end

-- Only show optional channels. Use the same verified snapshot for the
-- warning and the icon. The highest eligible slot supplies the example.
local protected = { region = true, ["region-rvr"] = true, general = true, trade = true, lfg = true }
local function pa_channel_label(name, key, filter)
    if key == "command" then return name .. " (Pigeon)" end
    -- Intercom uses generated names. Match its attached channel, never a
    -- suffix, a remembered channel or the slot used by Guard packets.
    local link = type(Enemy) == "table" and Enemy.intercom
    if type(link) == "table" and link.isReady and not link.group and link.channelId == filter then
        local active = pa_text(link.name)
        if active and active:lower() == key then return name .. " (Enemy)" end
    end
    return name
end

local function pa_command_text(command)
    return '<LINK data="0" color="140,190,255" text="' .. command .. '">'
end

function C.full_help()
    if not full_channels then return full_lines end
    local lines = { "Finder can't connect. Your custom channel list is full." }
    local example
    for n = 3, 9 do
        local filter = SystemData.ChatLogFilters["CHANNEL_" .. n]
        local info = full_channels[filter]
        local name = info and pa_text(info.name)
        local key = name and name:lower()
        if key and not protected[key] and not name:find('[%c<>"]') then
            lines[#lines + 1] = '<LINK data="0" color="249,200,112" text="[' .. n .. ']"> ' .. pa_channel_label(name, key, filter)
            example = "/channelleave " .. name
        end
    end
    lines[#lines + 1] = "Type " .. pa_command_text("/channellist") .. " to see all your channels."
    if example then
        lines[#lines + 1] = "Leave a channel you don't use, e.g. " .. pa_command_text(example)
    end
    lines[#lines + 1] = "Finder will retry automatically."
    full_lines, full_channels = lines, nil
    return lines
end

-- The stock chat window may save a display's current filters during a reload.
-- Record only filters we actually changed, with a matching tab and character.
local function pa_tabs(strict)
    if
        type(EA_ChatWindowGroups) ~= "table"
        or type(EA_ChatTabManager) ~= "table"
        or type(EA_ChatTabManager.GetTabName) ~= "function"
        or type(LogDisplayGetFilterState) ~= "function"
        or type(LogDisplaySetFilterState) ~= "function"
    then
        return
    end
    local tabs = {}
    for _, group in pairs(EA_ChatWindowGroups) do
        if strict and (type(group) ~= "table" or type(group.used) ~= "boolean") then
            return
        end
        if type(group) == "table" and group.used then
            if type(group.Tabs) ~= "table" or (strict and not next(group.Tabs)) then
                return
            end
            for _, tab in pairs(group.Tabs) do
                if type(tab) ~= "table" or type(tab.tabManagerId) ~= "number" then
                    return
                end
                local ok, name = pcall(EA_ChatTabManager.GetTabName, tab.tabManagerId)
                if not ok or type(name) ~= "string" or name == "" then
                    return
                end
                local display = name .. "TextLog"
                if DoesWindowExist and not DoesWindowExist(display) then
                    return
                end
                if strict and tabs[display] ~= nil then
                    return
                end
                tabs[display] = tab.tabText or ""
            end
        end
    end
    if next(tabs) then
        return tabs
    end
end

-- Never toggle System General. Enabling it again can replay the names.
local function pa_silent_filter()
    local general = SystemData.SystemLogFilters and SystemData.SystemLogFilters.GENERAL
    if
        type(DoesWindowExist) ~= "function"
        or type(general) ~= "number"
        or type(TextLogGetEnabled) ~= "function"
        or type(TextLogGetFilterEnabled) ~= "function"
        or TextLogGetEnabled("System") ~= true
        or TextLogGetFilterEnabled("System", general) ~= true
    then
        return
    end
    local tabs = pa_tabs(true)
    if not tabs then
        return
    end
    for display in pairs(tabs) do
        if LogDisplayGetFilterState(display, "System", general) ~= false then
            return
        end
    end
    return general
end

-- Only an explicit request may use the game's visible reply. Both paths
-- verify the slot afresh in case another channel has taken its place.
function C.member_slot(manual)
    if not current.connected or loading or character ~= pa_player() then
        return
    end
    local general = pa_silent_filter()
    if not general and not manual then
        return
    end
    if C.check_membership() then
        return current.number, general, character
    end
end

local function pa_restore_filter(field, keep, tabs)
    local saved = PartyAd.saved
    local record = saved[field]
    if
        type(record) ~= "table"
        or record.owner ~= character
        or type(record.tabs) ~= "table"
        or type(record.filter) ~= "number"
        or (field == "finder_notice_filters" and record.filter ~= CHANNEL_NOTICE_FILTER)
        or character ~= pa_player()
    then
        return
    end
    tabs = tabs or pa_tabs()
    if not tabs then
        return
    end
    local changed = false
    for display, caption in pairs(record.tabs) do
        if tabs[display] == caption and LogDisplayGetFilterState(display, "Chat", record.filter) == false then
            LogDisplaySetFilterState(display, "Chat", record.filter, true)
            changed = true
        end
    end
    if not keep then
        saved[field] = nil
    end
    if changed and EA_ChatWindow and type(EA_ChatWindow.OnSettingsChanged) == "function" then
        EA_ChatWindow.OnSettingsChanged()
    end
end

local function pa_restore(keep)
    pa_restore_filter("finder_chat_filters", keep)
    pa_restore_filter("finder_notice_filters", keep)
end

local function pa_hide_filter(field, filter, tabs)
    local record = PartyAd.saved[field]
    if
        type(record) ~= "table"
        or record.owner ~= character
        or record.filter ~= filter
        or type(record.tabs) ~= "table"
    then
        record = { owner = character, filter = filter, tabs = {} }
    end
    for display, caption in pairs(tabs) do
        if LogDisplayGetFilterState(display, "Chat", filter) == true then
            record.tabs[display] = caption
            PartyAd.saved[field] = record
            LogDisplaySetFilterState(display, "Chat", filter, false)
        end
    end
end

-- Changing the shared notice preference never exposes the packet channel.
-- Slot 9 already hides native packets, but its notices are ordinary chat.
local function pa_hide(filter)
    local native = filter == SystemData.ChatLogFilters.CHANNEL_9
    local saved = PartyAd.saved
    local tabs = pa_tabs()
    if not tabs then
        return native
    end
    local record = saved.finder_chat_filters
    if type(record) == "table" and record.filter ~= filter then
        pa_restore_filter("finder_chat_filters", false, tabs)
    end
    if not native then
        pa_hide_filter("finder_chat_filters", filter, tabs)
    end
    if saved.finder_hide_channel_notices ~= false then
        pa_hide_filter("finder_notice_filters", CHANNEL_NOTICE_FILTER, tabs)
    else
        pa_restore_filter("finder_notice_filters", false, tabs)
    end
    return true
end

-- Event gates retain the IDs they registered, including during shutdown.
local handlers = {
    CHANNEL_NAMES_UPDATED = "PartyAd.OnFinderChannelsUpdated",
    CHAT_TEXT_ARRIVED = "PartyAd.OnFinderChatArrived",
    SETTINGS_CHAT_UPDATED = "PartyAd.OnFinderChatTabsUpdated",
    LOADING_BEGIN = "PartyAd.OnFinderChannelLoading",
    LOADING_END = "PartyAd.OnFinderChannelLoaded",
    UPDATE_PROCESSED = "PartyAd.OnFinderChannelUpdate",
}
local registered = {}
local function pa_event(key)
    local defs = SystemData and SystemData.Events
    local id = defs and defs[key]
    if (type(id) == "number" and id > 0) or (type(id) == "string" and id ~= "") then
        return id
    end
end

local function pa_supported()
    return pa_event("CHANNEL_NAMES_UPDATED")
        and pa_event("UPDATE_PROCESSED")
        and pa_event("CHAT_TEXT_ARRIVED")
        and type(RegisterEventHandler) == "function"
        and type(UnregisterEventHandler) == "function"
        and type(SendChatText) == "function"
        and type(GetChatChannelNames) == "function"
end

local function pa_listen(key, active)
    local id = active and pa_event(key) or nil
    if id == registered[key] then
        return
    end
    if registered[key] and UnregisterEventHandler then
        UnregisterEventHandler(registered[key], handlers[key])
    end
    if id then
        RegisterEventHandler(id, handlers[key])
    end
    registered[key] = id
end

local function pa_set(state, reason, number, filter)
    local connected = state == "listening"
    if connected or not enabled then warned_full = nil end
    if state ~= "waiting" then full_channels, full_lines = nil, nil end
    local notify = state == "waiting" and not warned_full and PartyAd.saved.finder_chat ~= "off"
    local pending = notify or state == "connecting" or state == "checking" or state == "joining" or state == "leaving"
    local needs_slot = enabled and (state == "connecting" or state == "joining" or state == "waiting")
    local owned = character ~= nil and PartyAd.saved.finder_channel_owner == character
    local track_loading = (connected or pending) and pa_event("LOADING_END") ~= nil
    -- Shutdown keeps the restoration record in case chat saved its tabs first.
    if ready and not connected and not pending then
        pa_restore_filter("finder_notice_filters", false)
    end
    if not track_loading then
        loading = false
    end
    if notify then
        -- Wait out login chatter without spending the next join's timeout.
        -- Repeated channel updates refresh the list but keep the deadline.
        timeout = nil
        delay = current.state == state and delay or notice_delay
    elseif pending then
        timeout = timeout or TIMEOUT
        -- A names event can be a synchronous reply to Enemy's leave. Waiting
        -- lets the previous owner finish restoring tabs and frees the chat frame.
        delay = state == "connecting" and 0.25 or 1
    else
        timeout, delay = nil, nil
    end
    pa_listen("CHANNEL_NAMES_UPDATED", (enabled or pending) and state ~= "unavailable")
    pa_listen("UPDATE_PROCESSED", pending and not loading)
    pa_listen("LOADING_BEGIN", track_loading)
    pa_listen("LOADING_END", track_loading)
    pa_listen("CHAT_TEXT_ARRIVED", connected or state == "joining")
    pa_listen("SETTINGS_CHAT_UPDATED", connected or state == "leaving")
    if
        current.state == state
        and current.reason == reason
        and current.ready == ready
        and current.enabled == enabled
        and current.filter == filter
        and current.owned == owned
    then
        return
    end
    current.ready, current.enabled, current.state, current.reason = ready, enabled, state, reason
    current.connected, current.needs_slot, current.owned = connected, needs_slot, owned
    current.number, current.filter = number, filter
    if C.reset_members then
        C.reset_members()
    end
    if type(Enemy) == "table" and type(Enemy.OnPartyAdFinderChanged) == "function" then
        pcall(Enemy.OnPartyAdFinderChanged)
    end
    if PartyAd.finder and PartyAd.finder.connection_changed then
        PartyAd.finder.connection_changed()
    end
end

local function pa_manual_leave()
    pa_restore(false)
    local was_enabled = PartyAd.saved.use_finder
    PartyAd.saved.finder_channel_owner = nil
    PartyAd.saved.use_finder = false
    enabled, bound, request, recovering = false, nil, nil, nil
    if was_enabled then
        pa_set("lost", errors.lost)
    else
        pa_set("off")
    end
end

-- Disable leaves even a pre-existing Finder membership. Confirm the
-- character and exact name again before sending any cleanup command.
local function pa_reconcile(dispatch, expired, number, filter, free, channels)
    local saved = PartyAd.saved
    local player = pa_player()
    if character and player and character ~= player then
        C.shutdown()
        return
    end
    character = character or player
    -- During travel a partial map proves nothing about an empty slot.
    -- A different name occupying the old slot is conclusive.
    local record = saved.finder_chat_filters
    if not number and channels and type(record) == "table" and channels[record.filter] then
        pa_restore_filter("finder_chat_filters", false)
    end
    -- On a zone transfer even a non-empty map can initially list Region alone.
    -- Never treat that initial snapshot as a deliberate player leave.
    if not player or free == nil or (recovering and not number) then
        if expired then
            request, recovering, bound = nil, nil, nil
            if not enabled then
                pa_restore(false)
            end
            pa_set(enabled and "failed" or "off", enabled and errors.unavailable or errors.release)
        elseif current.state ~= "failed" then
            pa_set("checking", errors.channels)
        end
        return
    end
    recovering = nil
    if number and request == "join" then
        saved.finder_channel_owner = character
        request = nil
    end
    if not enabled or request == "leave" then
        if not number and request ~= "join" then
            saved.finder_channel_owner, request = nil, nil
            pa_restore(false)
            if not enabled then
                pa_set("off")
                return
            end
        elseif expired then
            request = nil
            pa_restore(false)
            pa_set(enabled and "failed" or "off", errors.release)
            return
        else
            -- The final END echo can arrive after Stop. Keep the actual slot
            -- hidden through leave confirmation, including moves and new tabs.
            if number then
                pa_hide(filter)
            end
            -- A same-frame disable may have collided with a renewal.
            -- Keep the tab hidden and retry only on a freshly verified slot.
            if dispatch and number and final_end then
                if PartyAd.send_chat_command("/" .. number .. " " .. final_end, true) then
                    final_end = nil
                end
                pa_set("leaving")
                return
            end
            pa_set("leaving")
            if not request and dispatch and number then
                request = "leave"
                if not PartyAd.send_chat_command(LEAVE, true) then
                    request = nil
                end
            end
            return
        end
    end
    if number then
        if not pa_hide(filter) then
            pa_set(expired and "failed" or "checking", errors.display)
            return
        end
        bound = true
        pa_set("listening", nil, number, filter)
    elseif bound then
        pa_manual_leave()
    elseif request == "join" then
        if expired then
            request = nil
            pa_set("failed", errors.timeout)
        else
            pa_set("joining")
        end
    elseif current.state ~= "failed" then
        saved.finder_channel_owner = nil
        pa_restore(false)
        if not free then
            full_channels, full_lines = channels, nil
            if dispatch and current.state == "waiting" and not warned_full then
                warned_full = true
                if saved.finder_chat ~= "off" then
                    for _, line in ipairs(C.full_help()) do PartyAd.print(line) end
                end
            end
            pa_set("waiting", errors.full)
        elseif free ~= 9 and not pa_tabs() then
            pa_set(expired and "failed" or "checking", errors.display)
        elseif expired then
            pa_set("failed", errors.timeout)
        elseif dispatch then
            -- Register error handling first: local rejections can be synchronous.
            request = "join"
            pa_set("joining")
            if not PartyAd.send_chat_command(JOIN, true) then
                request = nil
                pa_set("connecting")
            end
        else
            pa_set("connecting")
        end
    end
end

-- Catch a missed names event at an explicit UI or roster request. Only
-- an unchanged route is safe for the request that prompted the check.
function C.check_membership()
    if loading or not (current.connected or current.state == "waiting") then return false end
    local number, filter, free, channels = pa_scan()
    if number and filter == current.filter and number == current.number and character == pa_player() then
        return true
    end
    pa_reconcile(false, false, number, filter, free, channels)
    return false
end

-- Public lifecycle. Reading names is a local client call, never a server query.
function C.start()
    final_end = nil
    notice_delay = ready and ENABLE_NOTICE_DELAY or LOGIN_NOTICE_DELAY
    ready = true
    enabled = PartyAd.saved.use_finder == true
    character = pa_player()
    if not enabled then
        C.stop()
        return
    end
    if not pa_supported() then
        pa_set("unavailable", errors.unavailable)
        return
    end
    -- Initialization can follow LOADING_BEGIN. Wait for LOADING_END before
    -- treating a partial channel list as a settled login.
    if loading or (SystemData.LoadingData and SystemData.LoadingData.isLoading and pa_event("LOADING_END")) then
        loading = true
        pa_set("checking", errors.channels)
    else
        pa_reconcile(false, false, pa_scan())
    end
end

function C.retry()
    if not enabled or current.connected or request or not pa_supported() then
        return false
    end
    timeout = nil
    pa_set("checking", errors.channels)
    C.start()
    return true
end

function C.stop(deferred_end)
    final_end = deferred_end
    local joined = bound or (enabled and not request and pa_scan() ~= nil)
    enabled, bound, recovering = false, nil, nil
    if
        request
        or final_end
        or (character and PartyAd.saved.finder_channel_owner == character)
        or joined
    then
        if not pa_supported() then
            request = nil
            pa_restore(false)
            pa_set("off", errors.release)
            return
        end
        timeout = TIMEOUT
        pa_set("leaving")
    else
        pa_restore(false)
        pa_set("off")
    end
end

function C.shutdown()
    final_end = nil
    ready, enabled, loading, bound, request, recovering = false, false, false, nil, nil, nil
    pa_restore(true)
    pa_set("off")
    character = nil
end

-- The runtime owns listing retries. Never send without fresh routing evidence.
local function pa_body_valid(body)
    return type(body) == "string" and #body <= 64 and body:sub(1, 4) == "PA1 " and not body:find("[^A-Z0-9 ,./]")
end

function C.send(body)
    if not current.connected or loading or not pa_body_valid(body) or character ~= pa_player() then
        return false, errors.unavailable
    end
    local number, filter, free, channels = pa_scan()
    -- New chat tabs need not raise a settings event. Refresh their display
    -- filters at this low-frequency boundary instead of running an idle poll.
    if
        filter ~= current.filter
        or filter ~= SystemData.ChatLogFilters.CHANNEL_9
        or PartyAd.saved.finder_hide_channel_notices ~= false
    then
        pa_reconcile(false, false, number, filter, free, channels)
    end
    if not current.connected or filter ~= current.filter then
        return false, current.reason
    end
    if not PartyAd.send_chat_command("/" .. current.number .. " " .. body, true) then
        return false, "Chat busy."
    end
    return true
end

-- Membership events and bounded updates.
function C.tick(elapsed)
    if not delay or loading then
        return
    end
    local dt = tonumber(elapsed) or (SystemData.UpdateProcessed and SystemData.UpdateProcessed.Time) or 0
    delay = delay - dt
    if timeout then timeout = timeout - dt end
    if delay > 0 and (not timeout or timeout > 0) then
        return
    end
    pa_reconcile(true, timeout and timeout <= 0, pa_scan())
end

function PartyAd.OnFinderChannelUpdate(elapsed)
    C.tick(elapsed)
end

function PartyAd.OnFinderChannelLoading()
    loading = true
    if C.reset_members then
        C.reset_members()
    end
end

function PartyAd.OnFinderChannelLoaded()
    loading, recovering = false, bound
    pa_reconcile(false, false, pa_scan())
end

function PartyAd.OnFinderChannelsUpdated()
    if not loading then
        pa_reconcile(false, false, pa_scan())
    end
end

function PartyAd.OnFinderChatTabsUpdated()
    if C.reset_members then
        C.reset_members()
    end
    if not loading and (current.connected or current.state == "leaving") then
        pa_reconcile(false, false, pa_scan())
    end
end

-- Drop other channels before any string conversion or lookup.
function PartyAd.OnFinderChatArrived()
    local data = GameData.ChatData
    if not data or loading then
        return
    end
    if data.type == SystemData.ChatLogFilters.USER_ERROR then
        local text = pa_text(data.text)
        if not text then
            return
        end
        if request == "join" then
            if text:find("full channel list", 1, true) or text:find("maximum custom channels", 1, true) then
                request = nil
                local number, filter, free, channels = pa_scan()
                if number or free == false then
                    pa_reconcile(false, false, number, filter, free, channels)
                else
                    pa_set("failed", errors.refused)
                end
            elseif string.lower(text) == "failed to create/join channel " .. KEY then
                request = nil
                pa_set("failed", errors.refused)
            end
        elseif text:find("Slow down!", 1, true) and PartyAd.finder and PartyAd.finder.throttled then
            PartyAd.finder.throttled()
        end
    elseif data.type == current.filter and current.connected then
        local body = pa_text(data.text)
        if not pa_body_valid(body) then
            return
        end
        local sender = pa_sender(data.name)
        if sender and PartyAd.finder and PartyAd.finder.receive then
            PartyAd.finder.receive(sender, body)
        end
    end
end
