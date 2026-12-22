-- Version 1 of PartyAd Finder. A complete offer fits in one ASCII chat line.
-- The server, never the payload, supplies the sender and channel identity.
PartyAd.finder = {}
local F = PartyAd.finder
local P = {}
F.protocol = P

-- Keep wire codes independent of the UI order, localization and client IDs.
local activities = {
    { "DBP", "dng_dragonback_pass" },
    { "SEW", "dng_altdorf_sewers" },
    { "SAC", "dng_sacellum" },
    { "SFP", "dng_silver_falls_pass" },
    { "BRC", "dng_blood_river_canyon" },
    { "BL", "q_beastlord" },
    { "GB", "dng_gunbad" },
    { "SIG", "dng_sigmar_crypts" },
    { "BB", "dng_bilerot_burrows" },
    { "HV", "dng_hunters_vale" },
    { "BS", "dng_bastion_stair" },
    { "LV", "dng_lost_vale" },
    { "MH", "pq_mayhem" },
    { "RU", "pq_ruin" },
}
F.activity_slots = 11
local careers = {
    IB = { "IRON_BREAKER", "Ironbreaker" },
    KOT = { "KNIGHT", "Knight of the Blazing Sun" },
    SM = { "SWORDMASTER", "Swordmaster" },
    RP = { "RUNE_PRIEST", "Rune Priest" },
    WP = { "WARRIOR_PRIEST", "Warrior Priest" },
    AM = { "ARCHMAGE", "Archmage" },
    ENG = { "ENGINEER", "Engineer" },
    BW = { "BRIGHT_WIZARD", "Bright Wizard" },
    SW = { "SHADOW_WARRIOR", "Shadow Warrior" },
    WL = { "WHITE_LION", "White Lion" },
    SL = { "SLAYER", "Slayer" },
    WH = { "WITCH_HUNTER", "Witch Hunter" },
    CH = { "CHOSEN", "Chosen" },
    BO = { "BLACK_ORC", "Black Orc" },
    BG = { "BLACKGUARD", "Black Guard" },
    ZEL = { "ZEALOT", "Zealot" },
    SHM = { "SHAMAN", "Shaman" },
    DOK = { "DISCIPLE", "Disciple of Khaine" },
    SOR = { "SORCERER", "Sorcerer" },
    SH = { "SQUIG_HERDER", "Squig Herder" },
    MAG = { "MAGUS", "Magus" },
    WE = { "WITCH_ELF", "Witch Elf" },
    CHO = { "CHOPPA", "Choppa" },
    MAR = { "MARAUDER", "Marauder" },
}
local order = " IB KOT SM RP WP AM ENG BW SW WL SL WH "
local code_by_line, by_code, by_key, catalog = {}, {}, {}, {}
local realm, initialized
P.role = { T = "tank", H = "healer", D = "dps", C = "carry" }
P.letter = { tank = "T", healer = "H", dps = "D", carry = "C" }
P.career_by_icon = {}
P.max_bytes = 64

-- Build once the realm and career table exist. Login can precede player data.
function P.prepare()
    local side = PartyAd.get_player_realm_key()
    local lines = GameData and GameData.CareerLine
    if not side or not lines then
        return false
    end
    if initialized and realm == side then
        return true
    end
    realm, initialized = side, true
    code_by_line, by_code, by_key, catalog = {}, {}, {}, {}
    for code, career in pairs(careers) do
        local line = lines[career[1]]
        local icon = line and PartyAd.career_icon_id(line)
        if icon then
            P.career_by_icon[icon] = career[2]
        end
        if line and (side == PartyAd.REALM_ORDER) == (order:find(" " .. code .. " ", 1, true) ~= nil) then
            code_by_line[line] = code
            career.line = line
            career.icon = icon
        end
    end
    for _, pair in ipairs(activities) do
        local preset = PartyAd.find_purpose_preset(pair[2])
        if preset and (preset.realm == side or preset.realm == PartyAd.REALM_BOTH) then
            catalog[#catalog + 1] = preset
            by_code[pair[1]], by_key[pair[2]] = pair[2], pair[1]
        end
    end
    return true
end
function F.activities()
    if not initialized then
        P.prepare()
    end
    return catalog
end
function P.supported(key)
    return by_key[key] ~= nil
end
function P.roles(value)
    return type(value) == "string"
        and #value >= 1
        and #value <= 3
        and not value:find("[^THD]")
        and not value:find("(.).*%1")
end
function P.selection(selected)
    if type(selected) ~= "table" then
        return ""
    end
    local list = {}
    for _, item in ipairs(catalog) do
        if selected[item.key] == true then
            list[#list + 1] = by_key[item.key]
        end
    end
    local codes = table.concat(list, ",")
    -- Reserve 34 bytes for the longest career, roles, ID, revision and TTL.
    -- Use the shorter exclusion list only when the ordinary form won't fit.
    if #codes <= P.max_bytes - 34 then return codes end
    local omitted = {}
    for _, item in ipairs(catalog) do
        if not selected[item.key] then omitted[#omitted + 1] = by_key[item.key] end
    end
    return #omitted == 0 and "ALL" or "ALL/" .. table.concat(omitted, ",")
end
function P.identity()
    local player = GameData and GameData.Player
    if not player then
        return
    end
    local line = type(player.career) == "table" and player.career.line or player.career
    local code = code_by_line[tonumber(line) or tonumber(player.careerLine)]
    local level = tonumber(player.level)
    if not code or not level or level < 1 or level > 40 then
        return
    end
    return code .. math.floor(level), careers[code]
end

-- Optional metadata goes before the listing ID so renewals still share a
-- validated prefix. Keep the 11 activity positions stable across UI reorders.
local positions = {
    DBP = 1, SEW = 2, SAC = 2, SFP = 3, BRC = 3, BL = 4, GB = 5,
    SIG = 6, BB = 6, HV = 7, BS = 8, LV = 9, MH = 10, RU = 11,
}
local function pa_keys()
    local keys = {}
    for code, key in pairs(by_code) do keys[positions[code]] = key end
    return keys
end
local function pa_extra(levels)
    return " V1." .. PartyAd.VERSION .. ",X" .. levels
end
local function pa_solo_fields(saved, codes)
    local experience = saved.finder_experience
    if not experience or not next(experience) then return codes end
    local levels, mask, used = {}, 0, false
    for i, key in ipairs(pa_keys()) do
        if saved.finder_activities[key] then
            mask = mask + 2 ^ (i - 1)
            levels[#levels + 1] = experience[key] or 0
            if experience[key] then used = true end
        end
    end
    if not used then return codes end
    local extra = pa_extra(table.concat(levels))
    if #codes + #extra > P.max_bytes - 34 then codes = string.format("S%03X", mask) end
    return codes .. extra, 3
end
local function pa_fields(token, row)
    local revision, version, tail = token:match("^V([1-9]%d?)%.(%d%d?%d?%.%d%d?%d?%.%d%d?%d?)(.*)$")
    if not revision then return false end
    row.schema, row.addon_version = tonumber(revision), version
    local seen = {}
    while tail ~= "" do
        local tag, value, rest = tail:match("^,([A-Z])([A-Z0-9]+)(.*)$")
        if not tag or seen[tag] then return false end
        seen[tag] = true
        -- Unknown optional tags never affect eligibility or execute as text.
        if tag == "X" then
            if value:find("[^0-3]") or not value:find("[1-3]") then return false end
            row.levels = value
        end
        tail = rest
    end
    return true
end
local function pa_read_levels(row)
    local values, i = {}, 0
    for _, key in ipairs(pa_keys()) do
        if row.selected[key] then
            i = i + 1
            local level = tonumber(row.levels:sub(i, i))
            if level and level > 0 then values[key] = level end
        end
    end
    if i ~= #row.levels then return false end
    row.experience, row.levels = values, nil
    return true
end

-- PA1 is the major version. Only a marked extension may add fields.
local widths = { LFG = 7, LFM = 8, END = 3 }
local function pa_decimal(s, max)
    if not s or not s:match("^[1-9][0-9]*$") then
        return
    end
    local v = tonumber(s)
    if v and v <= max then
        return v
    end
end
function P.decode(body)
    if
        not initialized
        or type(body) ~= "string"
        or #body > P.max_bytes
        or body:sub(1, 4) ~= "PA1 "
        or body:find("[^A-Z0-9 ,./]")
        or body:find("  ", 1, true)
        or body:sub(-1) == " "
    then
        return
    end
    local fields = {}
    for token in body:gmatch("[^ ]+") do
        fields[#fields + 1] = token
    end
    local kind = fields[2]
    local width = widths[kind]
    if not width then return end
    local extended = kind ~= "END" and #fields == width + 1
    if not extended and #fields ~= width then return end
    local id, num = fields[kind == "END" and 3 or #fields - 1]:match("^([A-Z0-9]+)%.([0-9]+)$")
    local rev = pa_decimal(num, 9999)
    if not rev or #id ~= 6 then
        return
    end
    local row = { kind = kind, id = id, rev = rev }
    if kind == "END" then
        return row
    end
    if extended and not pa_fields(fields[#fields - 2], row) then return end
    row.ttl = pa_decimal(fields[#fields], 300)
    local code, level = fields[3]:match("^([A-Z]+)([0-9]+)$")
    local career = careers[code]
    row.level = pa_decimal(level, 40)
    if not career or code_by_line[career.line] ~= code or not row.level or not row.ttl then
        return
    end
    row.career, row.career_line, row.icon = career[2], career.line, career.icon
    row.prefix = body:match("^(.*%.)%d+ %d+$")
    if kind == "LFG" then
        if not P.roles(fields[4]) then
            return
        end
        row.roles, row.selected = fields[4], {}
        local choices = fields[5]
        if extended and choices:match("^S[0-7]%x%x$") then
            local mask = tonumber(choices:sub(2), 16)
            if mask == 0 then return end
            for i, key in ipairs(pa_keys()) do
                if math.floor(mask / 2 ^ (i - 1)) % 2 == 1 then row.selected[key] = true end
            end
            if row.levels and not pa_read_levels(row) then return end
            return row
        end
        local exclude = choices == "ALL" or choices:sub(1, 4) == "ALL/"
        if exclude then
            for _, item in ipairs(catalog) do row.selected[item.key] = true end
            choices = choices:sub(5)
        end
        for token in choices:gmatch("[A-Z]+") do
            local key = by_code[token]
            if not key then
                return
            end
            row.selected[key] = not exclude or nil
        end
        if P.selection(row.selected) ~= fields[5] then
            return
        end
        if row.levels and not pa_read_levels(row) then return end
    else
        local count = fields[5]:match("^([1-6])/6$")
        local t, h, d, c = fields[6]:match("^([0-5])T([0-5])H([0-5])D(.*)$")
        row.size, row.activity = tonumber(count), by_code[fields[4]]
        if not row.size or not row.activity or not t then
            return
        end
        local free = 6 - row.size
        t, h, d = tonumber(t), tonumber(h), tonumber(d)
        local cr, ward
        if c:find("/", 1, true) then
            local tail, rank, ward_code = c:match("^([^/]*)/(%d+)/(%d)$")
            if not tail then return end
            cr, ward = pa_decimal(rank, 40), tonumber(ward_code)
            if (not cr and rank ~= "0") or (ward > 0 and not PartyAd.minimums.wards[ward]) then return end
            if ward == 0 then ward = nil end
            if not cr and not ward then return end
            c = tail
        end
        -- Both kinds of unrestricted spot use the same allocation rules.
        -- A zero count preserves the leader's choice while the spot is filled.
        local anything
        if c ~= "" then
            local amount, mode = c:match("^([0-5])([CA])$")
            c = tonumber(amount)
            if not c or c > free then return end
            anything = mode == "A"
        else
            c = nil
        end
        if math.max(t, h, d) > free then
            return
        end
        row.needs = { tank = t, healer = h, dps = d, carry = c, anything = anything, min_cr = cr, ward = ward }
        if row.levels then
            if #row.levels ~= 1 then return end
            row.needs.experience, row.levels = tonumber(row.levels), nil
        end
        row.openings = math.min(free, t + h + d + (c or 0))
    end
    return row
end

-- Order fresh listings independently of revisions. Z marks a rolling
-- per-character serial and keeps the original six-byte PA1 field.
local ID_SPACE = 1048576
function P.next_id()
    local s = PartyAd.saved
    local n = tonumber(s.finder_serial)
    if not n or n < 0 or n >= ID_SPACE or n ~= math.floor(n) then
        n = F.now()
        local name = F.directory.self
        for i = 1, #name do
            n = (n * 31 + name:byte(i)) % ID_SPACE
        end
    end
    s.finder_serial = (n + 1) % ID_SPACE
    return string.format("Z%05X", s.finder_serial)
end

function P.serial(id)
    local suffix = id:match("^Z(%x%x%x%x%x)$")
    return suffix and tonumber(suffix, 16)
end

function P.older(a, b)
    return a and b and (a - b) % ID_SPACE >= ID_SPACE / 2
end

-- Known prefix includes the sender's previous validated offer and listing ID.
-- Avoid allocating another field list, activity map or row for a plain renewal.
function P.renew(row, body, now)
    if body:sub(1, #row.prefix) ~= row.prefix then
        return false
    end
    local a, b = body:match("^([1-9][0-9]*) ([1-9][0-9]*)$", #row.prefix + 1)
    if not a then
        return true
    end
    local rev, ttl = tonumber(a), tonumber(b)
    if rev > row.rev and rev <= 9999 and ttl <= 300 then
        row.heard, row.rev, row.expires = now, rev, now + ttl
    end
    return true
end
-- The second return value orders the formats older clients can read.
local function pa_farm(key)
    return key == "pq_mayhem" or key == "pq_ruin"
end
function P.offer(kind, activity, size, needs)
    local identity = P.identity()
    if not identity then
        return
    end
    if kind == "seeking" then
        local saved = PartyAd.saved
        local codes = P.selection(saved.finder_activities)
        if not P.roles(saved.finder_roles) or codes == "" then
            return
        end
        local farms = saved.finder_activities.pq_mayhem or saved.finder_activities.pq_ruin
        local fields, format = pa_solo_fields(saved, codes)
        return "PA1 LFG " .. identity .. " " .. saved.finder_roles .. " " .. fields, format or (farms and 2 or 0)
    end
    if not by_key[activity] or not size or not needs then
        return
    end
    local free = 6 - size
    local minimum = needs.min_cr or needs.ward
    local format = (minimum or needs.anything or pa_farm(activity)) and 2 or needs.carry and 1 or 0
    return "PA1 LFM "
        .. identity
        .. " "
        .. by_key[activity]
        .. " "
        .. size
        .. "/6 "
        .. math.min(free, needs.tank)
        .. "T"
        .. math.min(free, needs.healer)
        .. "H"
        .. math.min(free, needs.dps)
        .. "D"
        .. (needs.carry and math.min(free, needs.carry) .. (needs.anything and "A" or "C") or "")
        .. (minimum and "/" .. (needs.min_cr or 0) .. "/" .. (needs.ward or 0) or "")
        .. (needs.experience and pa_extra(needs.experience) or ""), needs.experience and 3 or format
end
