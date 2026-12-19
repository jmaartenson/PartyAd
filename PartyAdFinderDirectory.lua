-- Local, time-limited Finder offers. Player actions always recheck identity,
-- membership and lease validity, even if a visible page has not repainted yet.
local F = PartyAd.finder
local P = F.protocol
local D = { rows = {}, ignored = {}, pending = {}, group = {}, planned = {}, version = 0 }
F.directory = D
F.work = { decodes = 0, rebuilds = 0, plans = 0 }
local MAX_ROWS, MAX_RETIRED, STALE = 512, 1024, 150
local retired, retired_order = {}, {}
local count, tail, next_deadline = 0, 0, nil
local people, groups, chat_rows = {}, {}, {}
local players, cached_players = {}, -1
local cached_people, cached_groups, cached_revision = -1, -1, nil
local cached_key, cached_chat, cached_count, cached_time
local function pa_earlier(t)
    if not next_deadline or t < next_deadline then
        next_deadline = t
    end
end
local function pa_wipe(t)
    for k in pairs(t) do
        t[k] = nil
    end
end
function F.now()
    return type(GetGameTime) == "function" and GetGameTime() or 0
end
function D.name(value)
    if not value then
        return ""
    end
    local s = tostring(value)
    return s:match("^[^^]*") or ""
end
function D.key(name)
    return string.lower(D.name(name))
end
local function pa_valid_name(name)
    return #name > 0 and #name <= 56 and not name:find("[%c%s%p%d]")
end
function D.changed()
    D.version = D.version + 1
    F.changed()
end
function D.clear()
    for _, t in ipairs({
        D.rows,
        D.pending,
        D.planned,
        D.group,
        D.ignored,
        retired,
        retired_order,
        chat_rows,
        groups,
        people,
        players,
    }) do
        pa_wipe(t)
    end
    count, tail, next_deadline = 0, 0, nil
    D.changed()
end

-- A small bounded ring prevents a delayed offer from undoing an END.
local function pa_retire(key, id, now)
    tail = tail % MAX_RETIRED + 1
    local old = retired_order[tail]
    if old then
        retired[old] = nil
    end
    local k = key .. "/" .. id
    retired[k] = now + 300
    retired_order[tail] = k
end
local function pa_drop(key, now)
    local row = D.rows[key]
    if row then
        pa_retire(key, row.id, now)
        D.rows[key], D.pending[key] = nil, nil
        count = count - 1
    end
end
function D.check(now)
    if not next_deadline or now < next_deadline then
        return
    end
    next_deadline = nil
    local changed = false
    for key, row in pairs(D.rows) do
        if row.expires <= now then
            pa_drop(key, now)
            changed = true
        elseif now >= row.heard + STALE then
            if not row.stale then
                row.stale = true
                changed = true
            end
            pa_earlier(row.expires)
        else
            pa_earlier(math.min(row.heard + STALE, row.expires))
        end
    end
    for key, expires in pairs(D.pending) do
        if expires <= now or D.group[key] then
            D.pending[key] = nil
            changed = true
        else
            pa_earlier(expires)
        end
    end
    if changed then
        D.changed()
    end
end
-- Swap two small maps. An unchanged roster event does not invalidate sorted
-- rows, but a role change for the same character can change matching.
local roster = {}
function D.roster()
    local changed = false
    pa_wipe(roster)
    for _, member in ipairs(PartyAd.get_party_members()) do
        local key = D.key(member.name)
        if key ~= "" then
            local role = PartyAd.get_member_role(member) or true
            if D.group[key] ~= role or D.pending[key] then
                changed = true
            end
            roster[key] = role
            D.pending[key] = nil
        end
    end
    if not changed then
        for key in pairs(D.group) do
            if not roster[key] then
                changed = true
                break
            end
        end
    end
    roster, D.group = D.group, roster
    if changed then
        D.changed()
    end
    return changed
end
function PartyAd.OnFinderIgnore()
    pa_wipe(D.ignored)
    if type(GetIgnoreList) == "function" then
        local ok, list = pcall(GetIgnoreList)
        if ok and type(list) == "table" then
            for _, item in ipairs(list) do
                local key = D.key(item.name)
                D.ignored[key] = true
                pa_drop(key, F.now())
            end
        end
    end
    D.changed()
end
function F.age(row)
    return row and row.heard and math.max(0, F.now() - row.heard) or nil
end
function D.available(row, now)
    return row and row.expires > now and row.heard + STALE > now and not D.ignored[row.key] and not D.group[row.key]
end
function D.fit(roles, needs, preferred)
    if not roles or not needs then
        return nil
    end
    if preferred and roles:find(preferred, 1, true) and (needs[P.role[preferred]] or 0) > 0 then
        return preferred
    end
    for i = 1, #roles do
        local role = roles:sub(i, i)
        if (needs[P.role[role]] or 0) > 0 then
            return role
        end
    end
end
function D.match(row)
    local s = PartyAd.saved
    if row.kind == "LFM" and row.openings > 0 and s.finder_activities[row.activity] then
        return D.fit(s.finder_roles, row.needs)
    end
end

-- Only a material update replaces the row. The validated prefix includes the
-- offer ID and all gameplay fields. An identical renewal touches no UI or roster.
function F.receive(sender, body)
    if
        type(body) ~= "string"
        or #body > 64
        or body:sub(1, 4) ~= "PA1 "
        or not PartyAd.get_finder_channel_state().connected
    then
        return
    end
    local name = D.name(sender)
    if not pa_valid_name(name) then
        return
    end
    local key = string.lower(name)
    if key == D.self then
        F.echo(body)
        return
    end
    if D.ignored[key] then
        return
    end
    local now = F.now()
    local old = D.rows[key]
    if old and old.expires > now and old.heard + STALE > now and P.renew(old, body, now) then
        pa_earlier(old.expires)
        return
    end
    F.work.decodes = F.work.decodes + 1
    local row = P.decode(body)
    if not row or (retired[key .. "/" .. row.id] or 0) > now then
        return
    end
    if old and old.id == row.id and row.rev <= old.rev then
        return
    end
    if row.kind == "END" then
        if old and old.id == row.id then
            pa_drop(key, now)
            D.changed()
        else
            pa_retire(key, row.id, now)
        end
        return
    end
    if not old and count >= MAX_ROWS then
        D.check(now)
        if count >= MAX_ROWS then
            return
        end
    end
    if old and old.id ~= row.id then
        pa_retire(key, old.id, now)
        D.pending[key] = nil
    end
    if not old then
        count = count + 1
    end
    local unchanged = old and old.prefix == row.prefix
    row.name, row.key, row.source = name, key, "Finder"
    row.heard, row.expires = now, now + row.ttl
    row.first = unchanged and old.first or now
    row.changed = unchanged and old.changed or now
    row.sequence = unchanged and old.sequence or D.version + 1
    row.match = D.match(row)
    D.rows[key] = row
    pa_earlier(math.min(row.heard + STALE, row.expires))
    D.changed()
    if not unchanged and not D.group[key] then
        F.on_offer(row, old)
    end
end

-- Sort on structural changes only. The age column is calculated on display.
local function pa_latest(a, b)
    if a.changed ~= b.changed then
        return a.changed > b.changed
    end
    if a.sequence ~= b.sequence then
        return (a.sequence or 0) > (b.sequence or 0)
    end
    return a.key < b.key
end
local function pa_before(a, b)
    if a.priority ~= b.priority then
        return a.priority < b.priority
    end
    return pa_latest(a, b)
end

-- An unfiltered view of volunteers, independent of Recruit and the shortlist.
-- Reuse the validated rows. A heartbeat changes only their displayed age.
function F.players()
    local now = F.now()
    D.check(now)
    if cached_players == D.version then
        return players
    end
    F.work.rebuilds = F.work.rebuilds + 1
    local n = 0
    for _, row in pairs(D.rows) do
        if row.kind == "LFG" and D.available(row, now) then
            n = n + 1
            players[n] = row
        end
    end
    for i = #players, n + 1, -1 do
        players[i] = nil
    end
    table.sort(players, pa_latest)
    cached_players = D.version
    return players
end
function F.groups()
    local now = F.now()
    D.check(now)
    if cached_groups == D.version then
        return groups
    end
    F.work.rebuilds = F.work.rebuilds + 1
    groups = {}
    for _, row in pairs(D.rows) do
        if row.kind == "LFM" and D.available(row, now) then
            row.match = D.match(row)
            row.priority = row.openings == 0 and 3 or row.match and 1 or 2
            groups[#groups + 1] = row
        end
    end
    table.sort(groups, pa_before)
    cached_groups = D.version
    return groups
end
local function pa_chat()
    if PartyAd.saved.use_lfg_scan and PartyAdWindow and PartyAdWindow.IsShowing and PartyAdWindow.IsShowing() then
        return PartyAd.get_lfg_candidates()
    end
end
local function pa_details(row, candidate)
    row.candidate = candidate
    if candidate then
        local detail = candidate.detail or ""
        row.rr = tonumber(detail:match("RR(%d+)"))
        row.icon = row.icon or tonumber(detail:match("<icon(%d+)>"))
        row.level = row.level or tonumber(detail:match("CR(%d+)"))
    end
end
function F.discovered()
    local now = F.now()
    D.check(now)
    local purpose = PartyAd.get_purpose_mode()
    local chat = pa_chat()
    local top = chat and chat[1]
    if
        cached_people == D.version
        and purpose == cached_key
        and cached_chat == top
        and cached_count == (chat and #chat)
        and cached_time == (top and top.detail)
        and cached_revision == PartyAd.candidate_revision
    then
        return people
    end
    cached_revision = PartyAd.candidate_revision
    F.work.rebuilds = F.work.rebuilds + 1
    cached_people, cached_key, cached_chat, cached_count, cached_time =
        D.version, purpose, top, chat and #chat, top and top.detail
    people = {}
    pa_wipe(chat_rows)
    local missing = F.current_needs()
    if not missing or missing.spots <= 0 then
        return people
    end
    for _, row in pairs(D.rows) do
        if row.kind == "LFG" and row.selected[purpose] and D.available(row, now) then
            row.role = D.fit(row.roles, missing, D.planned[row.key])
            if row.role then
                row.source, row.candidate, row.rr = "Finder", nil, nil
                row.pending = D.pending[row.key] ~= nil
                row.priority = D.planned[row.key] and 0 or 1
                people[#people + 1] = row
            end
        end
    end
    if chat then
        for i, c in ipairs(chat) do
            local key = D.key(c.name)
            if not c.in_party and key ~= D.self and not D.ignored[key] and not D.group[key] then
                local row = D.rows[key]
                if D.available(row, now) then
                    if row.kind == "LFG" then
                        row.source = "Finder + LFG"
                        pa_details(row, c)
                    end
                else
                    local role = P.letter[c.inferred_role or PartyAd.infer_lfg_candidate_role(c.message)]
                    row = {
                        key = key,
                        name = c.name,
                        source = "LFG",
                        role = role,
                        roles = role,
                        heard = c.heard,
                        changed = c.heard or -i,
                        priority = 2,
                    }
                    pa_details(row, c)
                    chat_rows[key] = row
                    people[#people + 1] = row
                end
            end
        end
    end
    table.sort(people, pa_before)
    return people
end

-- Never use a display label or an unverified payload as a command target.
local function pa_contactable(row)
    if not row or not row.key or not pa_valid_name(row.name) or D.ignored[row.key] or row.key == D.self then
        return false
    end
    if row.source == "LFG" then
        local chat = pa_chat()
        if not chat or chat_rows[row.key] ~= row then
            return false
        end
        for _, c in ipairs(chat) do
            if c == row.candidate and not c.in_party then
                return true
            end
        end
        return false
    end
    return PartyAd.get_finder_channel_state().connected and D.rows[row.key] == row and D.available(row, F.now())
end
function F.whisper(row)
    if not pa_contactable(row) or row.openings == 0 then
        return false, "This listing is no longer available."
    end
    if not EA_ChatWindow or type(EA_ChatWindow.SwitchChannelWithExistingText) ~= "function" then
        return false, "Chat unavailable."
    end
    EA_ChatWindow.SwitchChannelWithExistingText(towstring("/tell " .. row.name .. " "))
    return true
end
function F.invite(row, role)
    local status = F.status()
    if
        not pa_contactable(row)
        or row.kind ~= "LFG"
        or not row.selected[PartyAd.get_purpose_mode()]
        or (status.mode ~= "idle" and (status.mode ~= "leading" or not status.confirmed))
    then
        return false, "Check your listing and the player's availability."
    end
    local missing = F.current_needs()
    if not F.can_lead() or not missing or missing.spots == 0 or not D.fit(row.roles, missing, role) then
        return false, "No matching opening."
    end
    local now = F.now()
    if (D.pending[row.key] or 0) > now then
        return false, "Invite pending."
    end
    for _, m in ipairs(PartyAd.get_party_members()) do
        if D.key(m.name) == row.key then
            return false, "Already in your party."
        end
    end
    if not PartyAd.send_chat_command("/invite " .. row.name) then
        return false, "Invite unavailable."
    end
    D.pending[row.key] = now + 30
    pa_earlier(now + 30)
    row.pending = true
    D.changed()
    return true
end
