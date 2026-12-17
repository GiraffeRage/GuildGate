-- GuildGate - "alert me on sight of this player".
--
-- One place that owns turning tracking on and off, so the right-click
-- menu, the eye on the note window, the tag row, the search filter and
-- the guild page can never disagree about who is tracked.
--
-- Tracking IS a tag ("Track"). It is not a second list kept alongside the
-- tags, because:
--   * the alert pipeline in Plate.lua already works off tags, so a tagged
--     player alerts with no new code at all;
--   * removing the tag by hand in the tag row has to stop the alert, and
--     a parallel list would quietly keep alerting;
--   * it shows up in search, on the guild page and in the tag row for
--     free, which is where the user would look for it anyway.

local ADDON_NAME, PN = ...

PN.Tracking = PN.Tracking or {}
local Tracking = PN.Tracking

local function TagName()
    return (PN.Tags and PN.Tags.TRACK) or "Track"
end

--- Is this player tracked?
function Tracking.Is(name, realm)
    if type(name) ~= "string" or name == "" then return false end
    if not (PN.Data and PN.Data.HasTag) then return false end
    local ok, has = pcall(PN.Data.HasTag, name, realm, TagName())
    return (ok and has) and true or false
end

--- Never track ourselves: an alert every time we look at our own portrait
--- would be noise, and the right-click menu offers Services there instead.
function Tracking.IsSelf(name, realm)
    if type(name) ~= "string" or name == "" then return false end
    local me = PN.MyFullName and PN.MyFullName()
    if not me then return false end
    local mine = PN.Data and PN.Data.Key and PN.Data.Key(me)
    local theirs = PN.Data and PN.Data.Key and PN.Data.Key(name, realm)
    return (mine ~= nil and mine == theirs)
end

--- Turn tracking on. Returns true when it changed.
function Tracking.Start(name, realm, hostile)
    if type(name) ~= "string" or name == "" then return false end
    if Tracking.IsSelf(name, realm) then return false end
    if Tracking.Is(name, realm) then return false end
    if not (PN.Data and PN.Data.AddTag) then return false end

    local ok = pcall(PN.Data.AddTag, name, realm, TagName(), hostile and true or false)
    if not ok then return false end
    Tracking.Refresh()
    return true
end

--- Turn it off. Returns true when it changed.
function Tracking.Stop(name, realm)
    if type(name) ~= "string" or name == "" then return false end
    if not Tracking.Is(name, realm) then return false end
    if not (PN.Data and PN.Data.RemoveTag) then return false end

    local ok, removed = pcall(PN.Data.RemoveTag, name, realm, TagName())
    if not ok or not removed then return false end
    Tracking.Refresh()
    return true
end

--- Flip it, and say what it became.
function Tracking.Toggle(name, realm, hostile)
    if Tracking.Is(name, realm) then
        Tracking.Stop(name, realm)
        return false
    end
    Tracking.Start(name, realm, hostile)
    return Tracking.Is(name, realm)
end

--- Everyone tracked, as a set keyed the way Data keys players.
function Tracking.Keys()
    local out = {}
    if not (PN.Data and PN.Data.All) then return out end
    for _, rec in ipairs(PN.Data.All() or {}) do
        if Tracking.Is(rec.name, rec.realm) then
            local key = PN.Data.Key and PN.Data.Key(rec.name, rec.realm)
            if key then out[key] = true end
        end
    end
    return out
end

--- Redraw everywhere tracking is visible.
---
--- Every call is guarded and optional: this runs from a click handler, and
--- a surface that is not built yet (or throws) must not take the click
--- down with it.
function Tracking.Refresh()
    if PN.Window and PN.Window.RefreshTracking then
        pcall(PN.Window.RefreshTracking)
    end
    if PN.Search and PN.Search.Refresh then pcall(PN.Search.Refresh) end
    if PN.GuildTab and PN.GuildTab.Fill then pcall(PN.GuildTab.Fill) end
    if PN.Plate and PN.Plate.Refresh then pcall(PN.Plate.Refresh) end
end

return Tracking
