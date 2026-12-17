-- GuildGate - who may do what, by guild rank.
--
-- The game numbers ranks from 0 (guild master) downward, so a SMALLER index
-- is more senior. Every permission here is "rank index <= threshold", and a
-- threshold of OFF turns the feature off for everyone.
--
-- Rank names are read from the roster rather than assumed: a guild can call
-- its ranks anything it likes, so every name shown to the user is read
-- from the roster and never assumed.

local ADDON_NAME, PN = ...
PN.Ranks = PN.Ranks or {}
local Ranks = PN.Ranks

-- No rank index is ever this large, so it reads as "nobody".
Ranks.OFF = 99

local myRank, myRankName, rankNames, lastScan = nil, nil, {}, 0

--- Re-read the roster. Cheap enough to call on demand, but the result is
--- cached for a few seconds because the guild frame asks very often.
local function Scan(force)
    if not (IsInGuild and IsInGuild()) then
        myRank, myRankName, rankNames = nil, nil, {}
        return
    end
    local now = (GetTime and GetTime()) or 0
    if not force and lastScan > 0 and (now - lastScan) < 5 then return end
    lastScan = now

    -- Ask the server to refresh; the answer lands in a later event, so this
    -- call is about keeping the data warm, not about reading it now.
    if C_GuildInfo and C_GuildInfo.GuildRoster then
        pcall(C_GuildInfo.GuildRoster)
    elseif GuildRoster then
        pcall(GuildRoster)
    end

    local me = PN.MyFullName and PN.MyFullName() or (UnitName and UnitName("player"))
    local total = (GetNumGuildMembers and select(1, GetNumGuildMembers())) or 0
    local found = {}

    for i = 1, total do
        local ok, name, rank, rankIndex = pcall(GetGuildRosterInfo, i)
        if ok and type(name) == "string" and type(rankIndex) == "number" then
            if type(rank) == "string" and rank ~= "" then
                found[rankIndex] = rank
            end
            -- The roster spells a name "First Last" or "First Last-Realm";
            -- compare on the name alone, the way the rest of the addon does.
            local bare = name:gsub("%-.*$", "")
            if me and (bare == me or name == me) then
                myRank, myRankName = rankIndex, rank
            end
        end
    end
    if next(found) then rankNames = found end
end
Ranks.Scan = Scan

--- My rank index, or nil when it is not known yet (not in a guild, or the
--- roster has not arrived). Callers must treat nil as "cannot do it".
function Ranks.MyRank()
    Scan(false)
    return myRank
end

function Ranks.MyRankName()
    Scan(false)
    return myRankName
end

--- Every rank the guild has, as { index = n, name = "..." }, most senior
--- first, for the settings dropdowns.
function Ranks.List()
    Scan(false)
    local out = {}
    for index, name in pairs(rankNames) do
        out[#out + 1] = { index = index, name = name }
    end
    table.sort(out, function(a, b) return a.index < b.index end)
    return out
end

--- The name a rank index goes by, for showing a threshold back to the user.
function Ranks.NameFor(index)
    if index == nil or index >= Ranks.OFF then return "Nobody" end
    Scan(false)
    return rankNames[index] or ("Rank " .. tostring(index))
end

--- Am I this senior or better? The one test every permission goes through.
--- A nil threshold means the setting was never chosen: fall back to the
--- caller's default rather than silently allowing everyone.
function Ranks.AtLeast(threshold)
    if type(threshold) ~= "number" then return false end
    if threshold >= Ranks.OFF then return false end      -- feature is off
    local mine = Ranks.MyRank()
    if type(mine) ~= "number" then return false end      -- rank unknown: no
    return mine <= threshold
end

--- An officer or the guild master, by the game's own reckoning. Used for
--- the review queue and the settings cog, which are not rank-threshold
--- features but privileges the game already defines.
function Ranks.IsOfficer()
    if PN.Tags and PN.Tags.IsOfficer then
        local ok, officer = pcall(PN.Tags.IsOfficer)
        if ok then return officer == true end
    end
    return false
end

--- Should this player record's TAGS be shown on the guild page?
---
--- My own records always show: the setting is about guildmates flooding the
--- column, not about hiding my own work from me. For a record that came from
--- a guildmate, the author must be senior enough.
---
--- An author we cannot place (they have left the guild, or the roster has
--- not arrived) is treated as not senior enough, so the column errs toward
--- fewer tags rather than more.
function Ranks.TagsVisibleFrom(entry)
    if type(entry) ~= "table" then return false end
    if entry.mine then return true end

    local cfg = PN.Settings and PN.Settings.Get() or {}
    local threshold = cfg.rankTagsShown
    if type(threshold) ~= "number" then return true end
    if threshold >= Ranks.OFF then return false end        -- nobody's tags

    local author = entry.author
    if type(author) ~= "string" or author == "" then return false end

    local rank = Ranks.RankOf(author)
    if type(rank) ~= "number" then return false end
    return rank <= threshold
end

--- Everyone on the guild roster, as a set keyed by the BARE lowercase name
--- (no realm suffix), which is how the rest of the addon compares names.
---
--- Cached for a few seconds like Scan, because the guild page asks once per
--- listed player on every keystroke in its filter box. Walking the roster
--- per player per keystroke -- which is what RankOf below does -- is fine
--- for the occasional permission check but far too much work for a list.
---
--- Returns nil, NOT an empty table, when membership cannot be established:
--- not in a guild, or the roster has not arrived from the server yet. The
--- difference matters. An empty table would read as "nobody is a guildmate"
--- and a filter built on it would hide every row; nil lets the caller say
--- "I do not know yet" and show everyone instead of an empty list.
local memberSet, memberScan = nil, 0
function Ranks.MemberSet()
    if not (IsInGuild and IsInGuild()) then
        memberSet, memberScan = nil, 0
        return nil
    end
    local now = (GetTime and GetTime()) or 0
    if memberSet and memberScan > 0 and (now - memberScan) < 5 then
        return memberSet
    end

    local total = (GetNumGuildMembers and select(1, GetNumGuildMembers())) or 0
    if total <= 0 then
        -- The roster has not landed. Nudge it and report "unknown" rather
        -- than caching an empty answer that would hide the whole list.
        Scan(false)
        return nil
    end

    local out, count = {}, 0
    for i = 1, total do
        local ok, name = pcall(GetGuildRosterInfo, i)
        if ok and type(name) == "string" and name ~= "" then
            out[name:gsub("%-.*$", ""):lower()] = true
            count = count + 1
        end
    end
    if count == 0 then return nil end

    memberSet, memberScan = out, now
    return memberSet
end

--- Is this name on the guild roster? Returns nil (not false) when the
--- roster is not known yet, so callers can tell "no" from "cannot say".
function Ranks.IsGuildMember(who)
    if type(who) ~= "string" or who == "" then return nil end
    local set = Ranks.MemberSet()
    if not set then return nil end
    return set[who:gsub("%-.*$", ""):lower()] == true
end

--- A named guildmate's rank index, or nil if they are not on the roster.
function Ranks.RankOf(who)
    if type(who) ~= "string" or who == "" then return nil end
    Scan(false)
    local want = PN.Data.Key(who)
    if not want then return nil end
    local total = (GetNumGuildMembers and select(1, GetNumGuildMembers())) or 0
    for i = 1, total do
        local ok, name, _, rankIndex = pcall(GetGuildRosterInfo, i)
        if ok and type(name) == "string" and type(rankIndex) == "number" then
            if PN.Data.Key(name) == want then return rankIndex end
        end
    end
    return nil
end


return Ranks
