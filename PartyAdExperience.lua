-- Experience is self-reported, per activity and independent of role matching.
-- Keep the leader's request separate from what that character offers as LFG.
local X = {}
PartyAd.experience = X
X.level = { [0] = "Unspecified", "Learning", "Familiar", "Experienced" }
X.wanted = { [0] = "No preference", "First-timers welcome", "Know the basics", "Experienced players wanted" }
local short_wanted = { "Beginners welcome", "Know basics", "Experienced" }
local short_levels = { "Learning", "Familiar", "Exp" }
local note_levels = { "First-timers welcome", "Know the basics", "Experienced" }
local tight_levels = { "New OK", "Basics", "Exp" }
local F = PartyAd.finder

-- Save only explicit choices. Never infer experience for a newly checked run.
function X.defaults()
    local saved = PartyAd.saved
    for _, field in ipairs({ "finder_experience", "leader_experience" }) do
        local levels = saved[field]
        if type(levels) ~= "table" then
            saved[field] = {}
        else
            for key, value in pairs(levels) do
                if type(key) ~= "string" or not PartyAd.find_purpose_preset(key)
                    or (value ~= 1 and value ~= 2 and value ~= 3) then
                    levels[key] = nil
                end
            end
        end
    end
end

-- One line for group requirements. The hover keeps all three full labels.
function X.requirements(needs)
    local minimum = PartyAd.minimums.text(needs)
    if not needs.experience then return minimum end
    if minimum == "" then return X.wanted[needs.experience] end
    local rank = needs.min_cr and "CR" .. needs.min_cr .. "+ " or ""
    local ward = needs.ward and PartyAd.minimums.wards[needs.ward] .. " " or ""
    return rank .. ward .. "/ " .. short_wanted[needs.experience]
end

-- Keep the activity, seats and all requested preferences in the plain note.
-- Only shorten the wording when it would displace the name of the run.
function X.note_suffix(base, needs)
    local level = note_levels[needs.experience]
    if needs.spots == 0 or needs.total == 0 then return " - Full! - " .. level end
    local room = PartyAd.PARTYNOTE_MAX_LEN - #PartyAd.PARTYNOTE_PREFIX - #base
    local minimum = PartyAd.minimums.text(needs, "short")
    local req = minimum ~= "" and " - " .. minimum or ""
    local joiner = (needs.carry or 0) > 0 and " - " or " - Need: "
    local suffix = joiner .. PartyAd.format_need_text(needs) .. req .. " - " .. level
    if #suffix <= room then return suffix end
    local roles = PartyAd.format_need_text(needs, true)
    local gear = req:gsub(" ward$", "")
    suffix = " - " .. roles .. gear .. " - " .. level
    if #suffix <= room then return suffix end
    roles = roles:gsub(" spots?, any role", " any"):gsub(" carry spots?", " carry")
    local prefix = " - " .. roles .. gear:gsub("^ %- ", ", ") .. ", "
    if #prefix + #level <= room then return prefix .. level end
    return prefix .. tight_levels[needs.experience]
end

-- Group names once per level. Unspecified activities have no suffix.
function X.activities(selected, levels, short)
    local groups = {}
    for _, item in ipairs(F.activities()) do
        if selected[item.key] then
            local level = levels and levels[item.key] or 0
            local list = groups[level] or {}
            groups[level] = list
            local name = short and item.label:match("%((%u+)%)$") or item.text
            list[#list + 1] = name
        end
    end
    local text = {}
    for i = 3, 0, -1 do
        if groups[i] then
            local label = short == "compact" and short_levels[i] or X.level[i]
            local suffix = i > 0 and " (" .. label .. ")" or ""
            text[#text + 1] = table.concat(groups[i], ", ") .. suffix
        end
    end
    return table.concat(text, " / ")
end
