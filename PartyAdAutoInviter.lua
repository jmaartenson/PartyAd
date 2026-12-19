-- Optional Auto Inviter controls. Temporary settings belong to the visible window.
PartyAd = PartyAd or {}

-- Shared UI choices; these are social filters, never career or role requirements.
PartyAd.AUTO_INVITE_MODES = {
    { key = "all", label = "Anyone", audience = "" },
    { key = "guild", label = "Guild", audience = "guildmates: " },
    { key = "alliance", label = "Guild + alliance", audience = "guild/alliance: " },
    { key = "known", label = "Known players", audience = "friends/guild/alliance: " },
}

-- Check capabilities, not version labels, so later compatible releases work.
function PartyAd.get_auto_inviter()
    local api = rorAutoInviter
    if type(api) ~= "table" or type(api.IsReady) ~= "function"
        or type(api.StartSession) ~= "function" or type(api.EndSession) ~= "function"
        or type(api.GetSessionOwner) ~= "function" or not api.IsReady() then
        return nil
    end
    return api
end

function PartyAd.auto_inviter_is_active()
    local api = PartyAd.get_auto_inviter()
    return api ~= nil and api == PartyAd._auto_inviter and api.GetSessionOwner() == "PartyAd"
        and PartyAdWindow ~= nil and PartyAdWindow.IsShowing()
end

local function pa_auto_inviter_ended(reason)
    PartyAd._auto_inviter = nil
    if reason == "settings" then PartyAd.saved.use_auto_inviter = false end
    PartyAd.refresh_window()
end

-- End only our own session; standalone options were never overwritten.
function PartyAd.stop_auto_inviter()
    local api = PartyAd._auto_inviter
    PartyAd._auto_inviter = nil
    if api then api.EndSession("PartyAd") end
end

function PartyAd.sync_auto_inviter(changed)
    if not PartyAd.saved.use_auto_inviter or not PartyAdWindow or not PartyAdWindow.IsShowing() then
        PartyAd.stop_auto_inviter()
        return true
    end
    local api = PartyAd.get_auto_inviter()
    if not api then
        PartyAd.stop_auto_inviter()
        return false, "Requires Auto Inviter."
    end
    if not changed and PartyAd.auto_inviter_is_active() then return true end
    local ok, reason = api.StartSession("PartyAd", {
        acceptMode = PartyAd.saved.auto_invite_mode,
        inviteString = PartyAd.saved.auto_invite_key,
        partyOnly = true,
    }, pa_auto_inviter_ended)
    if ok then PartyAd._auto_inviter = api end
    return ok, reason
end

-- The ad follows the active key and native capacity, independently of role counts.
function PartyAd.get_auto_invite_suffix(recipient)
    if not PartyAd.auto_inviter_is_active() then return nil end
    if type(IsWarBandActive) ~= "function" or IsWarBandActive()
        or type(GetNumGroupmates) ~= "function" then return nil end
    local count = GetNumGroupmates()
    if count >= 5 or (count > 0 and not GameData.Player.isGroupLeader) then return nil end
    for _, mode in ipairs(PartyAd.AUTO_INVITE_MODES) do
        if mode.key == PartyAd.saved.auto_invite_mode then
            return "; " .. mode.audience .. 'whisper "' .. PartyAd.saved.auto_invite_key
                .. '" to ' .. recipient .. " for an invite."
        end
    end
    return nil
end
