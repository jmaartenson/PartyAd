-- Count or list members of the local faction's Finder channel. The server replies
-- through System General with one header and a short burst of character names.
local C = PartyAd.finder_channel
local F = PartyAd.finder
local channel = PartyAd.get_finder_channel_state()
local INTERVAL, TIMEOUT, QUIET = 300, 10, 2
local next_check, next_query = 0, 0
local pending, cached

-- Keep only a number between queries. The temporary listener is never
-- installed for browsing on a client that would display the server reply.
local function pa_publish(count)
    if channel.members ~= count then
        channel.members = count
        if PartyAdWindow and PartyAdWindow.RefreshMemberCount then
            PartyAdWindow.RefreshMemberCount()
        end
    end
end
local function pa_detach()
    if pending then
        UnregisterEventHandler(pending.event, "PartyAd.OnFinderMembers")
        pending = nil
        if C.manual_pending then
            C.manual_pending = nil
            F.sync_clock()
        end
    end
end
function C.reset_members(keep_cache)
    if not (keep_cache and C.manual_pending) then
        pa_detach()
    end
    if not keep_cache then
        cached = nil
    end
    next_check = 0
    pa_publish(nil)
end

-- Accept only the verified slot and channel. Use the latest entry for each
-- event so a full rolling System log works without rescanning its history.
function PartyAd.OnFinderMembers(update, filter)
    local q = pending
    if not q then
        return
    end
    if update == SystemData.TextLogUpdate.CLEAR then
        pa_detach()
        return
    end
    if update ~= SystemData.TextLogUpdate.ADDED or filter ~= q.filter then
        return
    end
    local n = TextLogGetNumEntries("System")
    if not n or n < 1 then
        return
    end
    local _, actual, value = TextLogGetEntry("System", n - 1)
    if actual ~= filter or not value then
        return
    end
    local text = tostring(value)
    if not q.names then
        if text:lower() == q.header then
            q.names, q.total = {}, 0
        end
        return
    end
    local name = text:lower()
    if #name == 0 or #name > 56 or name:find("[%c%s%p%d]") or q.total >= 1024 then
        pa_detach()
        return
    end
    if not q.names[name] then
        q.names[name] = text
        q.total = q.total + 1
    end
    q.ready = F.now() + QUIET
end

-- When System General is hidden, show the requested names locally in
-- short lines. Nothing from the reply is ever sent to a chat channel.
local function pa_print_members(q)
    local names = {}
    for _, name in pairs(q.names) do
        names[#names + 1] = name
    end
    table.sort(names)
    local line = channel.name .. " (" .. q.total .. ")"
    for i, name in ipairs(names) do
        if #line + #name > 200 then
            PartyAd.print(line)
            line = name
        else
            line = line .. (i == 1 and "  " or ", ") .. name
        end
    end
    PartyAd.print(line)
end

local function pa_query(now, slot, filter, player, manual)
    if
        type(TextLogGetUpdateEventId) ~= "function"
        or type(TextLogGetEntry) ~= "function"
        or type(TextLogGetNumEntries) ~= "function"
        or not SystemData.TextLogUpdate
    then
        return false
    end
    local valid, event = pcall(TextLogGetUpdateEventId, "System")
    if not valid or not event or event == 0 then
        return false
    end
    pending = {
        event = event,
        slot = slot,
        filter = filter,
        self = F.directory.key(player),
        header = "channel #" .. slot .. " (" .. channel.name:lower() .. ")",
        deadline = now + TIMEOUT,
    }
    RegisterEventHandler(event, "PartyAd.OnFinderMembers")
    next_query = now + INTERVAL
    if not PartyAd.send_chat_command("/channelwho " .. slot, not manual) then
        pa_detach()
        return false
    end
    return pending ~= nil
end

-- Only an explicit player action may request a visible server reply.
function C.list_members()
    if not channel.connected then
        PartyAd.print(channel.reason or "Finder is not connected.")
        return
    end
    local ok, slot, filter, player = pcall(C.member_slot, true)
    if not ok or not slot then
        if channel.state ~= "lost" then PartyAd.print("Can't verify the Finder channel. Try again.") end
        return
    end
    if not filter then
        PartyAd.send_chat_command("/channelwho " .. slot)
        return
    end
    -- If a silent check is in flight, show its result without a second request.
    if not pending and not pa_query(F.now(), slot, filter, player, true) then
        PartyAd.print("Couldn't request Finder members. Try again.")
        return
    end
    C.manual_pending = true
    F.sync_clock()
end

-- Reuse Finder's clock while a full panel is open or a manual reply is
-- pending. Automatic checks yield to listing sends and renewals.
function C.tick_members(now, busy)
    if pending then
        local q = pending
        if q.ready and now >= q.ready then
            local manual = C.manual_pending
            pa_detach()
            local ok, slot = pcall(C.member_slot)
            if ok and slot == q.slot and q.names[q.self] then
                cached = q.total
                pa_publish(cached)
                if manual then
                    pa_print_members(q)
                end
            elseif manual and channel.state ~= "lost" then
                PartyAd.print("Couldn't read the Finder roster. Try again.")
            end
        elseif now >= q.deadline then
            if C.manual_pending then
                PartyAd.print("No Finder roster received. Try again.")
            end
            pa_detach()
        end
        return
    end
    if now < next_check then
        return
    end
    if now >= next_query then
        cached = nil
        pa_publish(nil)
    end
    if now < next_query and not cached then
        next_check = next_query
        return
    end
    if GameData.Player.inCombat ~= false or busy or PartyAd.last_chat_second == now then
        next_check = now + 5
        return
    end
    next_check = now + INTERVAL
    local ok, slot, filter, player = pcall(C.member_slot)
    if not ok or not slot then
        return
    end
    if cached then
        next_check = next_query
        pa_publish(cached)
        return
    end
    pa_query(now, slot, filter, player)
end
