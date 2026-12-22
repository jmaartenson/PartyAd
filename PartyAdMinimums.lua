-- Leaders can advertise a rank and ward for each purpose. These are
-- recruiting preferences, never a check on a character's eligibility.
local M = {}
PartyAd.minimums = M

-- Ward numbers are stable PA1 codes, independent of client Tome IDs.
M.wards = { "Recruit", "Scout", "Soldier", "Officer", "Conqueror", "Vanquisher", "Invader" }
local suggestions = {
    custom = { cr = 1 },
    rvr_roam = { cr = 16 },
    sc_group = { cr = 16 },
    pq_farm = { cr = 1 },
    dng_dragonback_pass = { cr = 9 },
    dng_sacellum = { cr = 16, ward = 1 },
    dng_altdorf_sewers = { cr = 16, ward = 1 },
    pq_mayhem = { cr = 20, ward = 2 },
    dng_silver_falls_pass = { cr = 25, ward = 2 },
    dng_blood_river_canyon = { cr = 25, ward = 2 },
    pq_ruin = { cr = 30, ward = 3 },
    q_beastlord = { cr = 40 },
    dng_gunbad = { cr = 32, ward = 4 },
    dng_sigmar_crypts = { cr = 40, ward = 5 },
    dng_bilerot_burrows = { cr = 40, ward = 5 },
    dng_hunters_vale = { cr = 40 },
    dng_bastion_stair = { cr = 40, ward = 6 },
    dng_lost_vale = { cr = 40, ward = 7 },
}

-- Suggestions stay read-only. Save only purposes the leader edits.
function M.defaults()
    local saved = PartyAd.saved.minimums
    if type(saved) ~= "table" then
        PartyAd.saved.minimums = {}
        return
    end
    for key, entry in pairs(saved) do
        if not suggestions[key] or type(entry) ~= "table" then
            saved[key] = nil
        else
            local cr = entry.cr
            if type(cr) ~= "number" or cr < 1 or cr > 40 or cr ~= math.floor(cr) then
                entry.cr, entry.show_cr = nil, false
            end
            if not M.wards[entry.ward] then entry.ward, entry.show_ward = suggestions[key].ward, false end
            entry.show_cr = entry.show_cr == true
            entry.show_ward = entry.show_ward == true
        end
    end
end

function M.get(key, edit)
    local saved = PartyAd.saved.minimums
    local preset = suggestions[key] or suggestions.custom
    -- A ward-only edit must not pin the rank suggestion as the player levels.
    if edit and not saved[key] then
        saved[key] = { ward = preset.ward }
    end
    local entry = saved[key]
    local cr = preset.cr
    if key == "sc_group" or key == "rvr_roam" then
        local player = GameData and GameData.Player
        if (tonumber(player and player.level) or 0) < 16 then cr = 1 end
    end
    return entry or preset, entry and entry.cr or cr
end

function M.apply(needs)
    if PartyAd.saved.leader_experience then
        needs.experience = PartyAd.saved.leader_experience[PartyAd.get_purpose_mode()]
    end
    local saved = PartyAd.saved.minimums
    local entry = next(saved) and saved[PartyAd.get_purpose_mode()]
    if entry then
        if entry.show_cr then needs.min_cr = entry.cr end
        if entry.show_ward then needs.ward = entry.ward end
    end
end

-- Finder and full notes use labels. LFG ads spell out the ward name.
function M.text(needs, style)
    local cr, ward = needs.min_cr, M.wards[needs.ward]
    local short = style == "short"
    local rank = cr and (short and "CR" or "Min CR: ") .. cr .. "+"
    local gear
    if ward then
        if style == "advert" then gear = ward .. " Ward"
        elseif short then gear = ward .. " ward"
        else gear = "Ward: " .. ward end
    end
    if rank and gear then return rank .. (short and " " or " - ") .. gear end
    return rank or gear or ""
end
