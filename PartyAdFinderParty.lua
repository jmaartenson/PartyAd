-- Session-local party decisions. The roster supplies membership and the
-- leader assigns manual vacancies. Neither action edits the solo shortlist.
local F = PartyAd.finder
local D = F.directory
local R = {}
F.party = R

-- Detected-role corrections belong to the current leader and character,
-- never a party slot. They also work with the Finder channel turned off.
function R.role_lock()
    if IsWarBandActive() then
        return "Roles are for single parties only."
    end
    if (GetNumGroupmates() or 0) == 0 then
        return "Join a party to assign roles."
    end
    if not PartyAd.is_party_leader() then
        return "Only the party leader can assign roles."
    end
    if not PartyAd.saved.use_detected_roles_for_needs then
        return "Enable Detect roles in Settings to assign roles."
    end
end

local function pa_has_member(members, key)
    if D.key(GameData.Player.name) == key then
        return true
    end
    for _, member in ipairs(members) do
        if D.key(member.name) == key then
            return true
        end
    end
    return false
end

function R.prune_roles()
    local roles = PartyAd.party_roles
    if not PartyAd.is_party_leader() or IsWarBandActive() or (GetNumGroupmates() or 0) == 0 then
        PartyAd.party_roles = nil
        return
    end
    local members = PartyAd.get_party_members()
    for key in pairs(roles) do
        if not pa_has_member(members, key) then
            roles[key] = nil
        end
    end
    if not next(roles) then
        PartyAd.party_roles = nil
    end
end

function R.can_assign_carry(key)
    if key == D.key(GameData.Player.name) then return false end
    local remaining = PartyAd.saved.desired_carries or 0
    if PartyAd.party_roles then
        for _, assigned in pairs(PartyAd.party_roles) do
            if assigned == "carry" then remaining = remaining - 1 end
        end
    end
    return remaining > 0
end

function R.set_role(key, role)
    if R.role_lock() or not pa_has_member(PartyAd.get_party_members(), key) then
        return
    end
    local roles = PartyAd.party_roles or {}
    if role == "carry" and not R.can_assign_carry(key) then return end
    if role == "auto" then
        -- Auto can temporarily replace an explicit Your role selection.
        if
            key ~= D.key(GameData.Player.name)
            or (not PartyAd.finder_local_role and PartyAd.get_self_role_override() == "auto")
        then
            role = nil
        end
    elseif not F.protocol.letter[role] then
        return
    end
    if roles[key] == role then
        return
    end
    roles[key] = role
    PartyAd.party_roles = next(roles) and roles or nil
    F.settings_changed()
    PartyAd.refresh_window()
end

-- Keep only the former leader's live offer across a roster transition.
-- An END can arrive between the first group event and the settled roster.
function R.before_change(now)
    local row = D.rows[D.leader]
    if D.fresh(row, now) and row.kind == "LFM" then
        R.previous = row
    end
end

function R.promotion(previous)
    local row = R.previous
    R.previous = nil
    if not row or not PartyAd.is_party_leader() or not F.can_lead() or D.ignored[row.key] then
        return
    end
    local same_party = false
    for key in pairs(previous) do
        if D.group[key] then
            same_party = true
            break
        end
    end
    if not same_party then
        return
    end
    local count = GetNumGroupmates()
    if not count or count == 0 then
        return
    end
    local run = PartyAd.find_purpose_preset(row.activity).text
    local hint = count >= 5 and "You can list again when a spot opens." or "Open Recruit players to list it again."
    return "You're leading now. Last seen listed for " .. run .. ". " .. hint
end

-- Maintain remaining requests separately from the leader's saved targets.
-- An explicit edit supersedes any automatic reopening for the edited role.
local function pa_has_requests(m)
    return m.tank + m.healer + m.dps + m.carry > 0
end

local function pa_clear_questions(m)
    if not pa_has_requests(m) then
        for i = #m.members, 1, -1 do
            if not m.members[i].role then
                table.remove(m.members, i)
            end
        end
    end
end

function R.requests(edited)
    local s = PartyAd.saved
    if s.use_detected_roles_for_needs then
        PartyAd.finder_manual_targets = nil
        return
    end
    local m = PartyAd.finder_manual_targets
    if not m then
        m = {
            members = {},
            recent = {},
            revision = 0,
            tank = s.desired_tanks,
            healer = s.desired_healers,
            dps = s.desired_dps,
            carry = s.desired_carries or 0,
            carry_total = s.desired_carries or 0,
        }
        PartyAd.finder_manual_targets = m
    elseif edited then
        m.revision = m.revision + 1
        for role, field in pairs(PartyAd.target_fields) do
            if edited == role or edited == "targets" then
                local value = s[field]
                if value ~= m[role] then
                    m[role] = value
                    if role == "carry" then m.carry_total = value end
                    for i = #m.members, 1, -1 do
                        if m.members[i].role == role then
                            table.remove(m.members, i)
                        end
                    end
                end
            end
        end
        pa_clear_questions(m)
    end
end

-- While recruiting, briefly retain role hints from withdrawn volunteers.
-- Never use a withdrawn row as an invitation target or a roster member.
function R.remember_offer(row, now)
    local m = PartyAd.finder_manual_targets
    if m and row.kind == "LFG" and D.fresh(row, now) then
        local recent = m.recent
        if #recent >= 12 then
            table.remove(recent, 1)
        end
        recent[#recent + 1] = { key = row.key, roles = row.roles, until_time = now + 10 }
    end
end

local function pa_offered(m, key, now)
    if D.ignored[key] then
        return
    end
    local row = D.rows[key]
    if row then
        if row.kind == "LFG" and D.fresh(row, now) then
            return row.roles
        end
        return
    end
    for i = #m.recent, 1, -1 do
        local hint = m.recent[i]
        if hint.until_time <= now then
            break
        end
        if hint.key == key then
            return hint.roles
        end
    end
end

-- Reopen confirmed seats before considering new arrivals in the same burst.
function R.reconcile(members, previous)
    local m = PartyAd.finder_manual_targets
    local reopened = false
    m.revision = m.revision + 1
    for i = #m.members, 1, -1 do
        local entry = m.members[i]
        if not D.group[entry.key] then
            if entry.role then
                m[entry.role] = m[entry.role] + 1
                reopened = true
            end
            table.remove(m.members, i)
        end
    end
    if not pa_has_requests(m) then
        return
    end
    local now = F.now()
    for _, member in ipairs(members) do
        local key = D.key(member.name)
        if key ~= "" and key ~= D.self and not previous[key] then
            m.members[#m.members + 1] = {
                name = D.name(member.name),
                key = key,
                roles = pa_offered(m, key, now),
                career_line = PartyAd.get_member_career_line(member),
            }
        end
    end
    return reopened
end

-- The click belongs to one member of this listing. A stale action or a
-- repeated confirmation cannot fill the same seat twice.
function R.assign(entry, role)
    local m = PartyAd.finder_manual_targets
    if not m or not entry or not D.group[entry.key] or not F.can_lead() then
        return
    end
    if role and (not m[role] or m[role] <= 0 or role == entry.role) then
        return
    end
    for i, current in ipairs(m.members) do
        if entry == current then
            if entry.role then
                m[entry.role] = m[entry.role] + 1
            end
            if role then
                entry.role = role
                m[role] = m[role] - 1
                pa_clear_questions(m)
            else
                table.remove(m.members, i)
            end
            m.revision = m.revision + 1
            F.settings_changed()
            PartyAd.refresh_window()
            return
        end
    end
end
