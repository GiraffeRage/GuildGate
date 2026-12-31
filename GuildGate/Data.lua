-- GuildGate - the note store
--
-- A player is keyed "Name-Realm", lower-cased, so the same person is one
-- record whichever character of yours met them.
--
-- A record:
--   { name, realm, note, tags = { [tagName] = { subtags = {...}, ts, by } },
--     class, level, faction, guild, lastSeen, zone, source }
--
-- "source" marks where a record came from: nil for your own, "guild" for one a
-- guildmate sent, "grudgekeeper" for one imported. Your own edits always win
-- over anything received.

local ADDON_NAME, PN = ...

PN.Data = PN.Data or {}
local Data = PN.Data

local SCHEMA_VERSION = 1

--- The saved variables, always as a usable table.
---
--- "or {}" only catches nil. A SavedVariables file truncated by a client
--- crash -- which is why the game keeps a .bak beside it -- can leave a
--- field holding a string or a number instead, and every reader here
--- then throws on the first index. Checking the TYPE turns that from a
--- broken addon into one that starts empty and rebuilds.
local function Store()
    if type(GuildGateDB) ~= "table" then GuildGateDB = {} end
    if type(GuildGateDB.schema) ~= "number" then
        GuildGateDB.schema = SCHEMA_VERSION
    end
    if type(GuildGateDB.players) ~= "table" then GuildGateDB.players = {} end
    if GuildGateDB.events ~= nil and type(GuildGateDB.events) ~= "table" then
        GuildGateDB.events = {}
    end
    return GuildGateDB
end

Data.Store = Store

-- Prefer the client's original name when a display alias is in use.
-- Return a separate success flag so callers can skip restricted identities.
function Data.UnitNameParts(unit)
    local get=UnitNameUnmodified or UnitName
    if not unit or not get then return false end
    local ok,first,last=pcall(get,unit)
    if not ok or (issecretvalue and (issecretvalue(first) or issecretvalue(last))) then return false end
    if first==UNKNOWNOBJECT or first==UNKNOWN or first=="" then first=nil end
    if not first and get~=UnitName and UnitName then
        ok,first,last=pcall(UnitName,unit)
        if not ok or (issecretvalue and (issecretvalue(first) or issecretvalue(last))) then return false end
    end
    if type(first)~="string" or first==UNKNOWNOBJECT or first==UNKNOWN or first=="" then return true end
    if first:find("[|%c]") then return false end
    if get~=UnitName and UnitName and (not last or last=="") and not first:find("[%s%-]") then
        -- Only take the missing second word from a matching first name.
        local ok2,display,second=pcall(UnitName,unit)
        if ok2 and not (issecretvalue and (issecretvalue(display) or issecretvalue(second)))
            and display==first then last=second end
    end
    if first:find("[%s%-]") or type(last)~="string" or last=="" or last:find("[%s%-%d|%c]") then
        last=nil
    elseif GetRealmName then
        local okRealm,realm=pcall(GetRealmName)
        if okRealm and type(realm)=="string" and not (issecretvalue and issecretvalue(realm))
            and last==realm:gsub("[%s%-]","") then last=nil end
    end
    return true,first,last
end

-- A contact warning must not guess a surname from the guild roster.
function Data.ContactName(unit)
    local ok,first,last=Data.UnitNameParts(unit)
    if not ok or not first then return end
    local key,name=Data.Key(last and (first.." "..last) or first)
    if key and name:match("^[%a\128-\255']+ [%a\128-\255']+$") then return name end
end

--- The name of a unit, BOTH WORDS.
---
--- On this server UnitName returns the surname as its SECOND value, not
--- a realm: UnitName("target") gives "Unc", "Shark" for "Unc Shark".
--- Every call site here named that second value `realm` and dropped it,
--- so every player was filed under a first name alone.
---
--- Grudgekeeper hit this too and documents it (Sightings.lua): "a player
--- on another of the server's realms comes back ... as 'Unc-Shark', the
--- surname read as a realm - and then every 'Unc' looked like the same
--- player". It joins the two values, which is what this does.
---
--- Enemy players were the worst affected: never on the guild roster, so
--- the roster lookup in ResolveFullName has nothing to match them
--- against. Reading the second value fixes them at the source, for
--- friendly and hostile players alike.
---
--- Returns name, realm -- realm nil, since this client does not give one
--- here. A caller that wants a realm must take it from somewhere else.
function Data.UnitFullName(unit)
    local ok, first, second = Data.UnitNameParts(unit)
    if not ok or type(first) ~= "string" or first == "" then return nil end

    -- A surname, not a realm. Guard against a build that really does
    -- hand back a realm: a realm is joined with a hyphen by every other
    -- API here, so one containing a hyphen or a space is not a surname.
    if type(second) == "string" and second ~= ""
       and not second:find("[%-%s]") then
        return first .. " " .. second
    end

    -- No second value: fall back to recovering it from what we know.
    return Data.ResolveFullName(first)
end

--- The key for a player. Realm defaults to our own, which is what the game
--- gives for anyone on it.
--- The key for a player.
---
--- This realm's names are "First Last", and the client hands the same name
--- back in two shapes: "Needle Work" from UnitName, "Needle-Work" from the
--- chat and folder forms, where the hyphen stands in for the space. So a
--- hyphen in a name is punctuation, not a realm separator: splitting on it
--- invented a realm called "Work" and gave one player two records.
---
--- Both shapes, and any case, collapse to one key. The realm is kept in the
--- record for display but is no longer part of the key, since there is only
--- one realm to tell apart.
--- Turn a possibly-FIRST-NAME-ONLY name into the full one.
---
--- UnitName(unit) answers the first name only on this client, for every
--- player, not just ourselves. So a mouseover or target gives "Jason"
--- where the character is "Jason Lastname", and that is what got filed
--- and displayed.
---
--- Two sources, in order of trust:
---   1. the guild roster, which always spells names in full;
---   2. the records we already hold, where exactly one full name starts
---      with this word.
---
--- Cautious by design: two candidates means the first name is ambiguous
--- ("Needle Work" and "Needle Point"), and guessing would merge two real
--- people. Ambiguous or unknown names are returned unchanged.
function Data.ResolveFullName(name)
    if type(name) ~= "string" or name == "" then return name end
    -- Already a full name: nothing to do.
    if name:find(" ") then return name end

    local lowerFirst = name:lower()

    -- 1. The guild roster.
    if IsInGuild and IsInGuild() and GetNumGuildMembers and GetGuildRosterInfo then
        local okCount, count = pcall(GetNumGuildMembers)
        if okCount and type(count) == "number" then
            local hit, hits = nil, 0
            for i = 1, count do
                local ok, rosterName = pcall(GetGuildRosterInfo, i)
                if ok and type(rosterName) == "string" then
                    local bare = rosterName:gsub("%-.*$", "")
                    local first = bare:match("^(%S+)%s")
                    if first and first:lower() == lowerFirst then
                        hits = hits + 1
                        hit = bare
                    elseif bare:lower() == lowerFirst then
                        -- A roster name that really is one word: the
                        -- name was never truncated.
                        return name
                    end
                end
            end
            if hits == 1 then return hit end
            if hits > 1 then return name end   -- ambiguous: leave it
        end
    end

    -- 2. Records we already hold.
    local db = Data.All and Data.All()
    if type(db) == "table" then
        local hit, hits = nil, 0
        for _, rec in pairs(db) do
            local full = type(rec) == "table" and rec.name
            if type(full) == "string" then
                local first = full:match("^(%S+)%s")
                if first and first:lower() == lowerFirst then
                    hits = hits + 1
                    hit = full
                end
            end
        end
        if hits == 1 then return hit end
    end

    return name
end

function Data.Key(name, realm)
    if type(name) ~= "string" or name == "" then return nil end
    name = name:gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" then return nil end

    -- One name, whatever shape it arrived in: hyphens are spaces here, and
    -- runs of whitespace collapse so "Needle  Work" matches too.
    local canon = name:gsub("%-", " "):gsub("%s+", " ")
    canon = canon:gsub("^%s+", ""):gsub("%s+$", "")

    -- Names here are "First Last", always two words. Anything after them is
    -- a realm or other qualification that came with the name, so drop it
    -- rather than let it split one player across several records.
    local first, second = canon:match("^(%S+)%s+(%S+)")
    if first and second then canon = first .. " " .. second end

    -- Keep the nicest spelling for display: the spaced form.
    local display = canon

    if not realm or realm == "" then
        local here
        if GetRealmName then
            local okRealm, value = pcall(GetRealmName)
            if okRealm and type(value) == "string" and value ~= "" then here = value end
        end
        realm = here or ""
    end

    return canon:lower(), display, realm
end

--- The record for a player, or nil.
function Data.Get(name, realm)
    local key = Data.Key(name, realm)
    if not key then return nil end
    return Store().players[key], key
end

--- The record for a player, created if missing.
function Data.GetOrCreate(name, realm)
    local key, cleanName, cleanRealm = Data.Key(name, realm)
    if not key then return nil end
    local players = Store().players
    if not players[key] then
        players[key] = {
            name = cleanName,
            realm = cleanRealm,
            note = "",
            tags = {},
            created = time(),
        }
        -- Anything we learned about them before this record existed, such
        -- as the face shown while the note was being typed.
        if Data.ApplyPending then Data.ApplyPending(key, players[key]) end

        -- A full name arriving for the first time. An older build may
        -- have filed this player under the FIRST name alone (UnitName's
        -- second value, the surname here, used to be dropped), which
        -- would leave two rows for one person. Fold the old row in now.
        -- MergeFirstNames is the same cautious routine used at startup:
        -- it folds only when exactly one full name matches, so two real
        -- players sharing a first name are never merged.
        if cleanName and cleanName:find(" ") and Data.MergeFirstNames then
            local first = cleanName:match("^(%S+)%s")
            if first and Data.Get and Data.Get(first) then
                pcall(Data.MergeFirstNames)
            end
        end
    end
    return players[key], key
end

--- Move every record onto the key Data.Key now gives.
---
--- Older builds split a name at its hyphen, so "Needle Work" was stored as
--- the name "Needle" on a realm "Work" under the key "needle-work", while
--- the same player arriving with the space intact landed under
--- "grim medik-" style keys. Both now collapse to the plain name.
---
--- Nothing is guessed: on this realm a name is "First Last" and a hyphen is
--- just how the client writes the space, so each old key has exactly one
--- correct destination. Returns moved, merged.
--- Clear everything the addon has learned: people, notes, tags, services and
--- anything picked up from guildmates. Settings are deliberately kept, since
--- they are the player's preferences rather than collected data.
--- Returns the counts removed, so the caller can report honestly.
function Data.WipeAll()
    GuildGateDB = GuildGateDB or {}

    local players = 0
    for _ in pairs(GuildGateDB.players or {}) do players = players + 1 end

    local mine = #(GuildGateDB.services or {})

    local guildAuthors = 0
    for _ in pairs(GuildGateDB.guildServices or {}) do
        guildAuthors = guildAuthors + 1
    end

    local needs = #(GuildGateDB.needs or {})
    local needAuthors = 0
    for _ in pairs(GuildGateDB.guildNeeds or {}) do
        needAuthors = needAuthors + 1
    end

    GuildGateDB.players, GuildGateDB.guild = {}, {}
    GuildGateDB.noteModeration, GuildGateDB.noteClock = nil, nil
    GuildGateDB.services = {}
    GuildGateDB.guildServices = {}
    GuildGateDB.needs = {}
    GuildGateDB.guildNeeds = {}
    GuildGateDB.recipes = {}

    return players, mine, guildAuthors, needs, needAuthors
end

--- Fold a bare FIRST-NAME record into the full-name one.
---
--- UnitName("player") answers the first name only on this client, and
--- three places in the note window used it. Opening your own page
--- therefore created a second record under "Needle" while the real one,
--- with your tags and note, stayed under "Needle Work" -- two pages for
--- one character that never synced.
---
--- The name sites are fixed, but a save already carrying the split needs
--- the two put back together, which is what this does.
---
--- Deliberately cautious. A record is only folded in when:
---   * its name is a single word, and
---   * exactly ONE record has a name starting with that word followed by
---     a space.
--- Two candidates means the first name is ambiguous ("Needle Work" and
--- "Needle Point"), and guessing there would merge two real people into
--- one. Those are left alone.
---
--- Returns the number merged.
function Data.MergeFirstNames()
    local players = Store().players
    if type(players) ~= "table" then return 0 end

    -- Index the multi-word names by their first word.
    local byFirst = {}
    for key, rec in pairs(players) do
        if type(rec) == "table" and type(rec.name) == "string" then
            local first, rest = rec.name:match("^(%S+)%s+(%S.*)$")
            if first and rest then
                local k = first:lower()
                byFirst[k] = byFirst[k] or {}
                byFirst[k][#byFirst[k] + 1] = { key = key, rec = rec }
            end
        end
    end

    local work = {}
    for key, rec in pairs(players) do
        if type(rec) == "table" and type(rec.name) == "string"
            and not rec.name:find("%s") then
            work[#work + 1] = { key = key, rec = rec }
        end
    end

    local merged = 0
    for _, item in ipairs(work) do
        local cands = byFirst[item.rec.name:lower()]
        -- Exactly one full name starts with this word, or we do nothing.
        if cands and #cands == 1 then
            local into = cands[1].rec
            if into ~= item.rec then
                -- Newer note wins; an empty one never overwrites.
                if (item.rec.note or "") ~= "" then
                    if (into.note or "") == ""
                        or (item.rec.noteTs or 0) > (into.noteTs or 0) then
                        into.note, into.noteTs = item.rec.note, item.rec.noteTs
                    end
                end
                -- Tags union, with subtags.
                if type(item.rec.tags) == "table" then
                    into.tags = into.tags or {}
                    for tagName, entry in pairs(item.rec.tags) do
                        local had = into.tags[tagName]
                        if not had then
                            into.tags[tagName] = entry
                        elseif type(entry) == "table"
                            and type(entry.subtags) == "table" then
                            had.subtags = had.subtags or {}
                            for _, sub in ipairs(entry.subtags) do
                                local seen = false
                                for _, s2 in ipairs(had.subtags) do
                                    if tostring(s2):lower() == tostring(sub):lower() then
                                        seen = true
                                        break
                                    end
                                end
                                if not seen then
                                    had.subtags[#had.subtags + 1] = sub
                                end
                            end
                        end
                    end
                end
                PN.Profiles.Merge(into,item.rec)
                players[item.key] = nil
                merged = merged + 1
            end
        end
    end
    return merged
end

function Data.RepairKeys()
    local players = Store().players
    if type(players) ~= "table" then return 0, 0 end

    -- Collect first: rekeying while walking the table is not safe.
    local work = {}
    for key, rec in pairs(players) do
        if type(rec) == "table" then work[#work + 1] = { key = key, rec = rec } end
    end

    local moved, merged = 0, 0
    for _, item in ipairs(work) do
        local key, rec = item.key, item.rec

        -- Rebuild the player's real name. A record the old split damaged has
        -- the tail of the name sitting in its realm field; one that escaped
        -- it has the name whole. The key itself is the fallback.
        local name = rec.name
        if type(name) ~= "string" or name == "" then name = key end
        if type(rec.realm) == "string" and rec.realm ~= ""
            and rec.realm ~= "Unknown" then
            -- "Needle" + "Work" is the name this record was cut from, and
            -- the key it was filed under says so: "needle-work".
            local rejoined = (name .. " " .. rec.realm)
            if select(1, Data.Key(rejoined)) == key:gsub("%-", " "):lower() then
                name = rejoined
            end
        end

        local want, display = Data.Key(name)
        if want and want ~= key then
            local into = players[want]
            if not into then
                rec.name = display
                rec.realm = nil
                players[want] = rec
                players[key] = nil
                moved = moved + 1
            else
                -- Both exist: keep the newer note, union the tags.
                if (rec.note or "") ~= "" then
                    if (into.note or "") == "" or (rec.noteTs or 0) > (into.noteTs or 0) then
                        into.note, into.noteTs = rec.note, rec.noteTs
                    end
                end
                if type(rec.tags) == "table" then
                    into.tags = into.tags or {}
                    for tagName, entry in pairs(rec.tags) do
                        local existing = into.tags[tagName]
                        if not existing then
                            into.tags[tagName] = entry
                        elseif type(entry) == "table" and type(entry.subtags) == "table" then
                            existing.subtags = existing.subtags or {}
                            for _, sub in ipairs(entry.subtags) do
                                local seen = false
                                for _, had in ipairs(existing.subtags) do
                                    if had:lower() == sub:lower() then seen = true break end
                                end
                                if not seen then
                                    existing.subtags[#existing.subtags + 1] = sub
                                end
                            end
                        end
                    end
                end
                PN.Profiles.Merge(into,rec)
                players[key] = nil
                merged = merged + 1
            end
        elseif want == key and rec.realm ~= nil then
            rec.realm = nil     -- no longer part of the key
        end

        -- Stale scratch fields from an older build.
        rec._key, rec._match = nil, nil
    end

    return moved, merged
end

--- Every record, as a list, newest contact first.
function Data.All()
    local out = {}
    for key, rec in pairs(Store().players) do
        -- Skip anything that is not a record. A damaged save can leave a
        -- number or string here, and indexing it threw.
        if type(rec) == "table" then
            rec._key = key
            out[#out + 1] = rec
        end
    end
    table.sort(out, function(a, b)
        return (a.lastSeen or a.created or 0) > (b.lastSeen or b.created or 0)
    end)
    return out
end

--- Does this record hold anything worth keeping?
function Data.IsEmpty(rec)
    if type(rec) ~= "table" then return true end
    if type(rec.note)=="string" and rec.note:find("%S") then return false end
    if type(rec.tags)=="table" and next(rec.tags) then return false end
    return true
end

-- ---------------------------------------------------------------------------
-- Notes
-- ---------------------------------------------------------------------------

function Data.SetNote(name, realm, text)
    local rec = Data.GetOrCreate(name, realm)
    if not rec then return false end
    rec.note = text or ""
    PN.NoteRemoval.Touch(rec)
    rec.noteTs = time()
    rec.source = nil          -- it is mine now
    return true
end

function Data.GetNote(name, realm)
    local rec = Data.Get(name, realm)
    return rec and rec.note or ""
end

-- ---------------------------------------------------------------------------
-- Tags and subtags
-- ---------------------------------------------------------------------------

--- Put a tag on a player. Refused when the tag needs officer rank and we do
--- not have it, or when the tag does not belong on this faction.
--- Returns ok, reason.
--- The Track tag IS the tracking state: Tracking.Is just asks whether
--- this tag is set. So any path that adds or removes it -- the right-click
--- menu, the tag list in the note pane, a guildmate's sync -- changes
--- tracking, and the open window has to be told. Tracking.Toggle did this
--- itself, which is why the eye stayed right when you used the eye and
--- went stale when you used the tag.
local function TrackChanged(tagName)
    if tagName ~= "Track" then return end
    if PN.Window and PN.Window.RefreshTracking then
        pcall(PN.Window.RefreshTracking)
    end
    if PN.Tracking and PN.Tracking.OnTagChanged then
        pcall(PN.Tracking.OnTagChanged)
    end
end

function Data.AddTag(name, realm, tagName, hostile)
    if type(tagName) ~= "string" or tagName:match("^%s*$") then
        return false, "that tag has no name"
    end
    tagName = tagName:gsub("^%s+", ""):gsub("%s+$", "")

    if not PN.Tags.CanApply(tagName, hostile) then
        if PN.Tags.NeedsOfficer(tagName) then
            return false, "only a guild officer may set " .. tagName
        end
        return false, tagName .. " does not apply to this player"
    end

    local rec = Data.GetOrCreate(name, realm)
    if not rec then return false, "no such player" end
    rec.tags = rec.tags or {}
    if not rec.tags[tagName] then
        rec.tags[tagName] = { subtags = {}, ts = time() }
        PN.NoteRemoval.Touch(rec)
    end
    rec.source = nil
    TrackChanged(tagName)
    return true
end

function Data.RemoveTag(name, realm, tagName)
    local rec = Data.Get(name, realm)
    if not rec or not rec.tags or not rec.tags[tagName] then return false end
    if not (rec.note or ""):find("%S") and next(rec.tags)==tagName and not next(rec.tags,tagName) then
        return PN.NoteRemoval.Remove(name,false,true)
    end
    rec.tags[tagName] = nil
    rec.source = nil
    local shared = rec.sharedGuild
    PN.NoteRemoval.Touch(rec)
    if shared then PN.Sync.BroadcastNote(name,realm) end
    PN.NoteRemoval.Refresh(Data.Key(name),false)
    TrackChanged(tagName)
    return true
end

function Data.HasTag(name, realm, tagName)
    local rec = Data.Get(name, realm)
    return rec ~= nil and rec.tags ~= nil and rec.tags[tagName] ~= nil
end

--- A player's tags as a sorted list of names.
function Data.TagList(name, realm)
    local rec = Data.Get(name, realm)
    if not rec or not rec.tags then return {} end
    local out = {}
    for tagName in pairs(rec.tags) do out[#out + 1] = tagName end
    table.sort(out)
    return out
end

--- A subtag lives inside one of the player's tags, so "Alchemy" can carry
--- "Flasks" without the two being confused in search.
function Data.AddSubtag(name, realm, tagName, subtag)
    if type(subtag) ~= "string" or subtag:match("^%s*$") then
        return false, "that subtag has no name"
    end
    subtag = subtag:gsub("^%s+", ""):gsub("%s+$", "")
    local rec = Data.Get(name, realm)
    if not rec or not rec.tags or not rec.tags[tagName] then
        return false, "put the " .. tostring(tagName) .. " tag on first"
    end
    local entry = rec.tags[tagName]
    entry.subtags = entry.subtags or {}
    for _, existing in ipairs(entry.subtags) do
        if existing:lower() == subtag:lower() then return true end
    end
    entry.subtags[#entry.subtags + 1] = subtag
    PN.NoteRemoval.Touch(rec)
    rec.source = nil
    return true
end

function Data.RemoveSubtag(name, realm, tagName, subtag)
    local rec = Data.Get(name, realm)
    local entry = rec and rec.tags and rec.tags[tagName]
    if not entry or not entry.subtags then return false end
    for i = #entry.subtags, 1, -1 do
        if entry.subtags[i]:lower() == subtag:lower() then
            table.remove(entry.subtags, i)
            PN.NoteRemoval.Touch(rec)
        end
    end
    rec.source = nil
    return true
end

function Data.SubtagList(name, realm, tagName)
    local rec = Data.Get(name, realm)
    local entry = rec and rec.tags and rec.tags[tagName]
    return (entry and entry.subtags) or {}
end

-- ---------------------------------------------------------------------------
-- Seen info: what we know about them beyond our own words
-- ---------------------------------------------------------------------------

function Data.RecordSighting(name, realm, info)
    local rec = Data.Get(name, realm)
    -- Only remember people we have actually written something about.
    if not rec then return end
    info = info or {}
    info.lastSeen=info.lastSeen or PN.Profiles.Now()
    PN.Profiles.Merge(rec,info,true)
    PN.Profiles.Update(name)
end

--- Appearance learned about somebody we have NOT written anything about yet.
---
--- RecordSighting deliberately refuses to create a record: seeing a player
--- is not a reason to remember them. But the note window reads their race
--- and class the moment it opens, and that reading used to be lost if you
--- then saved a note, because the record was created afterwards and empty.
--- So park it here, and fold it in the moment a record does appear.
local pending = {}
function Data.PendingAppearance(key) return pending[key] end

function Data.RememberAppearance(name, realm, info)
    local key = Data.Key(name, realm)
    if not key or type(info) ~= "table" then return end

    info.lastSeen=info.lastSeen or PN.Profiles.Now()
    local rec = Store().players[key]
    if rec then
        -- A record exists after all: write straight to it.
        Data.RecordSighting(name, realm, info)
        pending[key] = nil
        return
    end

    -- A guild-only player has no personal record. Keep our sighting with
    -- the contribution, so it disappears with the final shared entry.
    local by = PN.Sync.GuildStore()[key]
    if by then
        for _,entry in pairs(by) do
            if not Data.IsEmpty(entry) then
                entry.localProfile=entry.localProfile or {}
                PN.Profiles.Merge(entry.localProfile,info,true)
            end
        end
    end
    local slot = pending[key] or {}
    PN.Profiles.Merge(slot,info,true)
    pending[key] = slot
    if by then PN.Profiles.Update(key) end
end

--- Fold anything parked for this player into their new record. Called by
--- GetOrCreate, so a note saved right after opening the window keeps the
--- face that was on screen while it was being written.
function Data.ApplyPending(key, rec)
    local slot = key and pending[key]
    if not slot or type(rec) ~= "table" then return end
    for field, value in pairs(slot) do
        if rec[field] == nil then rec[field] = value end
    end
    pending[key] = nil
end


--- Every distinct tag in the store, for the search dropdown.
--- kind: "tag", "subtag" or "both".
function Data.KnownTags(kind)
    kind = kind or "both"
    local seen = {}
    if kind ~= "subtag" then
        for _, tag in ipairs(PN.Tags.PRESETS) do seen[tag.name] = true end
    end
    for _, rec in pairs(Store().players) do
        for tagName, entry in pairs(rec.tags or {}) do
            if kind ~= "subtag" then seen[tagName] = true end
            if kind ~= "tag" then
                for _, sub in ipairs(entry.subtags or {}) do seen[sub] = true end
            end
        end
    end
    local out = {}
    for tagName in pairs(seen) do out[#out + 1] = tagName end
    table.sort(out)
    return out
end

-- ---------------------------------------------------------------------------
-- Search
-- ---------------------------------------------------------------------------

--- Players carrying a tag, a subtag, or either.
--- kind: "tag" | "subtag" | "both". query is matched case-insensitively and
--- may be a partial word.
function Data.Search(query, kind)
    kind = kind or "both"
    local needle = (query or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    local out = {}

    for key, rec in pairs(Store().players) do
        local matched, why = false, nil
        for tagName, entry in pairs(rec.tags or {}) do
            if kind ~= "subtag" and tagName:lower():find(needle, 1, true) then
                matched, why = true, tagName
                break
            end
            if kind ~= "tag" then
                for _, sub in ipairs(entry.subtags or {}) do
                    if sub:lower():find(needle, 1, true) then
                        matched, why = true, tagName .. " / " .. sub
                        break
                    end
                end
            end
            if matched then break end
        end
        -- Name searches should also reach players who only have a note.
        if kind == "both" and not Data.IsEmpty(rec) and
            (rec.name or ""):lower():find(needle, 1, true) then
            matched, why = true, nil
        end
        if matched then
            rec._key, rec._match = key, why
            out[#out + 1] = rec
        end
    end

    -- A remaining guild contribution is still searchable after I remove mine.
    if kind ~= "subtag" and PN.Sync then
        local found = {}
        for _,row in ipairs(out) do found[row._key]=true end
        for key,by in pairs(PN.Sync.GuildStore()) do
            if not found[key] then
                for _,e in pairs(by) do
                    if not Data.IsEmpty(e) and e.name then
                        local match = kind == "both" and e.name:lower():find(needle,1,true)
                        local why
                        if not match and PN.Ranks.TagsVisibleFrom(e) then
                            for _,tag in ipairs(e.tags or {}) do
                                if tag:lower():find(needle,1,true) then match,why=true,tag break end
                            end
                        end
                        if match then
                            out[#out+1]={name=e.name,realm=e.realm,_key=key,created=e.ts,_match=why or "Guild note",sharedOnly=Data.IsEmpty(Store().players[key])}
                            break
                        end
                    end
                end
            end
        end
    end
    table.sort(out, function(a, b)
        return (a.lastSeen or a.created or 0) > (b.lastSeen or b.created or 0)
    end)
    return out
end

--- Remove a player entirely.
function Data.Delete(name, realm)
    local key = Data.Key(name, realm)
    if not key then return false end
    Store().players[key] = nil
    pending[key] = nil
    return true
end

return Data
