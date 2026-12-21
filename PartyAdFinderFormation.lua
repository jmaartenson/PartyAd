-- Fit actual volunteers to one six-person party. All proposals stay local.
-- Limit equivalent offers to the five oldest per role preference before matching.
local F = PartyAd.finder
local D, P = F.directory, F.protocol
local cache = {}
local weights = { T = 49, H = 7, D = 1, C = 343 }
local order = { T = 1, H = 2, D = 3, C = 4 }

-- A state records the number of seats filled for each role. Iterate occupied
-- counts backwards so a flexible character cannot occupy two slots in one pass.
local function pa_offer(states, layers, person, index, target)
    -- Carry is a fallback seat for any volunteer. Keep the actual offer unchanged.
    local roles = target.C > 0 and person.roles .. "C" or person.roles
    for filled = 5, 1, -1 do
        local layer = layers[filled]
        for i = 1, #layer do
            local prev = states[layer[i]]
            for rank = 1, #roles do
                local role = roles:sub(rank, rank)
                if prev[role] < target[role] then
                    local key = layer[i] + weights[role]
                    local old = states[key]
                    local cost = prev.cost + (role == "C" and 16 or rank - 1)
                    if not old or old.cost >= cost then
                        local tie = prev.tie .. string.char(index, order[role])
                        if not old or cost < old.cost or tie < old.tie then
                            if not old then
                                local next_layer = layers[filled + 1]
                                next_layer[#next_layer + 1] = key
                            end
                            local v = {
                                T = prev.T,
                                H = prev.H,
                                D = prev.D,
                                C = prev.C,
                                cost = cost,
                                tie = tie,
                                person = person,
                                role = role,
                                prev = prev,
                            }
                            v[role] = v[role] + 1
                            states[key] = v
                        end
                    end
                end
            end
        end
    end
end
local function pa_better(a, b)
    if not b then
        return true
    end
    local an, bn = a.T + a.H + a.D + a.C, b.T + b.H + b.D + b.C
    if an ~= bn then
        return an > bn
    end
    if a.cost ~= b.cost then
        return a.cost < b.cost
    end
    return a.tie < b.tie
end
local function pa_member(row, role)
    return {
        name = row.name,
        key = row.key,
        career = row.career,
        career_line = row.career_line,
        level = row.level,
        icon = row.icon,
        roles = row.roles,
        role = role,
        heard = row.heard,
        offer = row,
    }
end
local function pa_waiting(a, b)
    if a.first ~= b.first then
        return a.first < b.first
    end
    return a.key < b.key
end

-- Calculation is driven by actual changes or explicit review, never a frame loop.
function F.review(activity, force)
    local now = F.now()
    D.check(now)
    local s = PartyAd.saved
    local target = { T = s.desired_tanks, H = s.desired_healers, D = s.desired_dps, C = s.desired_carries or 0 }
    local manual = not s.use_detected_roles_for_needs
    local stamp = target.T .. target.H .. target.D .. target.C .. (s.use_anything and "A" or "C")
        .. (manual and "m" or "d") .. s.finder_roles
    local prior = cache[activity]
    if not force and prior and prior.version == D.version and prior.stamp == stamp then
        return prior
    end
    local result = {
        ready = false,
        activity = activity,
        roles = {},
        members = {},
        missing = { tank = 0, healer = 0, dps = 0 },
        version = D.version,
        stamp = stamp,
    }
    if not P.supported(activity) then
        result.reason = "Choose a Finder activity."
        return result
    end
    local active = F.status()
    if active.mode ~= "seeking" or not active.confirmed or not s.finder_activities[activity] or not F.solo() then
        result.reason = "List yourself for this activity first."
        return result
    end
    cache[activity] = result
    if target.T + target.H + target.D + target.C ~= (manual and 5 or 6) then
        result.reason = manual and "Set five openings in Recruit." or "Set six party targets in Recruit."
        return result
    end
    local pool = {}
    for _, row in pairs(D.rows) do
        if D.available(row, now) then
            if row.kind == "LFG" and row.selected[activity] then
                pool[#pool + 1] = row
            elseif row.activity == activity and D.match(row) then
                result.reason = "A group needs your role. Check Groups first."
                return result
            end
        end
    end
    F.work.plans = F.work.plans + 1
    table.sort(pool, pa_waiting)
    local me = GameData.Player
    local _, career = P.identity()
    if not career then
        result.reason = "Waiting for player details."
        return result
    end
    local player = {
        key = D.self,
        name = D.name(me.name),
        level = me.level,
        career = career[2],
        career_line = career.line,
        icon = career.icon,
        roles = s.finder_roles,
        id = "self",
    }
    local best, chosen
    for rank = 1, #s.finder_roles do
        local own = s.finder_roles:sub(rank, rank)
        local limit = { T = target.T, H = target.H, D = target.D, C = target.C }
        if manual then
            limit[own] = limit[own] + 1
        end
        if limit[own] >= 1 then
            local root = { T = 0, H = 0, D = 0, C = 0, cost = rank - 1, tie = string.char(rank), person = player, role = own }
            root[own] = 1
            local states = { [weights[own]] = root }
            local layers = { { weights[own] }, {}, {}, {}, {}, {} }
            local used, index = {}, 0
            for _, person in ipairs(pool) do
                local count = used[person.roles] or 0
                if count < 5 then
                    used[person.roles] = count + 1
                    index = index + 1
                    pa_offer(states, layers, person, index, limit)
                end
            end
            for _, v in pairs(states) do
                if pa_better(v, best) then
                    best, chosen = v, limit
                end
            end
        end
    end
    if not best then
        result.reason = "Your role isn't in the targets."
        return result
    end
    result.missing = { tank = chosen.T - best.T, healer = chosen.H - best.H, dps = chosen.D - best.D }
    result.missing.carry = chosen.C - best.C
    result.missing.anything = s.use_anything
    result.ready = best.T + best.H + best.D + best.C == 6
    if not result.ready then
        result.reason = "Need " .. PartyAd.format_need_text(result.missing) .. "."
    end
    local sig = { activity, stamp }
    while best do
        local row = best.person
        result.roles[row.name] = best.role
        result.members[#result.members + 1] = pa_member(row, best.role)
        if row == player then
            result.own_role = best.role
        end
        sig[#sig + 1] = row.key .. "/" .. row.id .. "/" .. row.roles .. "/" .. best.role
        best = best.prev
    end
    table.sort(result.members, function(a, b)
        if a.role ~= b.role then
            return order[a.role] < order[b.role]
        end
        return a.key < b.key
    end)
    result.signature = table.concat(sig, ",")
    return result
end
