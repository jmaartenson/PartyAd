-- A temporary replacement for the activity list. Reuse Finder's Apply and
-- Cancel actions so there is a single confirmation for live changes.
local W = PartyAdWindow
local ui, X = W.ui, PartyAd.experience
local pane = ui.finder .. "ExperienceEditor"
local PAGE = 6
local built = false

-- Use the same native menu for the volunteer and the leader.
function W.ExperienceMenu(anchor, labels, selected, commit)
    local menu = EA_Window_ContextMenu
    if not menu or not menu.CreateContextMenu or not menu.AddMenuItem or not menu.Finalize then return end
    menu.CreateContextMenu(anchor)
    for i = 0, 3 do
        local level = i
        menu.AddMenuItem(ui.wide(labels[i]), function()
            commit(level ~= 0 and level or nil)
        end, (selected or 0) == i, true)
    end
    menu.Finalize()
end
function W.ExperienceArrow(parent, key, x, y)
    local arrow = ui.make(parent, key, "ActionButtonGroup_Default_IconTemplate", x, y, 14, 10)
    DynamicImageSetTexture(arrow, "EA_HUD_01", 0, 0)
    DynamicImageSetTextureSlice(arrow, "Down-Arrow-Buttonface-HIGHLIGHTED")
    DynamicImageSetTextureDimensions(arrow, 18, 13)
end

-- Drafts hold copies of all choices, including remembered unchecked runs.
local function paw_value(draft, index)
    if index > 0 then return draft.levels[draft.runs[draft.offset + index].key] end
    local first = draft.levels[draft.runs[1].key]
    for i = 2, #draft.runs do
        if draft.levels[draft.runs[i].key] ~= first then return -1 end
    end
    return first
end
local function paw_choose(index, anchor)
    local draft = W.experience_draft
    if not draft then return end
    local run = index > 0 and draft.runs[draft.offset + index]
    W.ExperienceMenu(anchor, X.level, paw_value(draft, index), function(level)
        if W.experience_draft ~= draft or not W.FinderShowing() then return end
        if run then
            draft.levels[run.key] = level
        else
            for _, item in ipairs(draft.runs) do draft.levels[item.key] = level end
        end
        draft.revision = draft.revision + 1
        W.DrawFinder()
    end)
end

-- Allocate the six reusable rows only when the editor first opens.
local function paw_build()
    ui.make(ui.finder, "ExperienceEditor", "Panel", 25, 99, 378, 422, true)
    ui.label(pane, "Heading", 4, 5, 181, "Your experience", ui.gold, ui.heading, "left", 31)
    ui.link(pane, "Back", 190, 5, 182, "Back to activities", function()
        W.experience_draft = nil
        W.DrawFinder()
    end, "Return without saving experience changes.", ui.small)
    for i = 0, PAGE do
        local index, key = i, i == 0 and "All" or tostring(i)
        local row = ui.make(pane, key, "Panel", 0, i == 0 and 41 or 99 + (i - 1) * 47, 372, 42, true)
        ui.fill(row, "Bg", 0, 0, 372, 42, i == 0 and 34 or 24, i == 0 and 41 or 28, i == 0 and 52 or 35)
        ui.label(row, "Name", 10, 8, 193, "", i == 0 and ui.gold or ui.ink, ui.font, "leftcenter")
        ui.fill(row, "Field", 207, 5, 159, 32, 14, 15, 19)
        local value = ui.label(row, "Value", 207, 5, 159, "", ui.blue, ui.font, "center", 32)
        W.ExperienceArrow(row, "Arrow", 345, 16)
        ui.bind(value, function() paw_choose(index, value) end,
            i == 0 and "Set your experience for all selected activities." or "How well do you know this activity?", true)
    end
    ui.link(pane, "Prev", 2, 393, 86, "Prev", function()
        W.experience_draft.offset = 0
        W.DrawFinder()
    end)
    ui.label(pane, "Page", 135, 393, 101, "", ui.muted, ui.small, "center")
    ui.link(pane, "Next", 284, 393, 86, "Next", function()
        W.experience_draft.offset = PAGE
        W.DrawFinder()
    end)
    built = true
end
function W.OpenExperience(picks)
    local draft = { runs = {}, offset = 0, levels = {}, revision = 0, mode = PartyAd.finder.status().mode }
    for _, item in ipairs(PartyAd.finder.activities()) do
        if picks.finder_activities[item.key] then draft.runs[#draft.runs + 1] = item end
    end
    if #draft.runs == 0 then return end
    for key, value in pairs(PartyAd.saved.finder_experience) do draft.levels[key] = value end
    if not built then paw_build() end
    W.experience_draft = draft
    W.DrawFinder()
end
function W.DrawExperience()
    if not built then return end
    local draft = W.experience_draft
    ui.show(pane, draft ~= nil)
    if not draft or (draft.painted == draft.revision and draft.page == draft.offset) then return end
    draft.painted, draft.page = draft.revision, draft.offset
    local count = #draft.runs
    local first = pane .. "1"
    WindowClearAnchors(first)
    WindowAddAnchor(first, "topleft", pane, "topleft", 0, count == 1 and 41 or 99)
    for i = 0, PAGE do
        local row = pane .. (i == 0 and "All" or tostring(i))
        local item = draft.runs[draft.offset + i]
        local shown = i == 0 and count > 1 or i > 0 and item ~= nil
        ui.show(row, shown)
        if shown then
            local level = paw_value(draft, i)
            ui.text(row .. "Name", i == 0 and "Set all " .. count or item.text)
            ui.action(row .. "Value", X.level[level or 0] or "Mixed", false, item or draft)
        end
    end
    local pages = count > PAGE
    ui.show(pane .. "Page", pages)
    ui.show(pane .. "Prev", pages)
    ui.show(pane .. "Next", pages)
    if pages then
        ui.text(pane .. "Page", draft.offset == 0 and "1 / 2" or "2 / 2")
        ui.action(pane .. "Prev", "Prev", draft.offset == 0)
        ui.action(pane .. "Next", "Next", draft.offset > 0)
    end
end
