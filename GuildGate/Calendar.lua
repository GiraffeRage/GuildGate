-- GuildGate - proposed guild events.
--
-- A member proposes an event on a day; officers answer it. The answer is
-- what clears it from the officers' pending count.
--
-- Events live in the same saved table as everything else and travel over the
-- same addon channel. An event is owned by whoever proposed it: they may
-- withdraw it, and so may an officer, but nobody else.

local ADDON_NAME, PN = ...
PN.Calendar = PN.Calendar or {}
local Calendar = PN.Calendar

--- Type-checked, not just nil-checked: see Data.lua's Store for why a
--- truncated SavedVariables file can leave a string where a table
--- belongs, and what that used to do on the first index.
local function Store()
    if type(GuildGateDB) ~= "table" then GuildGateDB = {} end
    if type(GuildGateDB.events) ~= "table" then
        GuildGateDB.events = {}          -- mine
    end
    if type(GuildGateDB.guildEvents) ~= "table" then
        GuildGateDB.guildEvents = {}     -- theirs, by author
    end
    return GuildGateDB
end
Calendar.Store = Store

-- 3.15.0 sometimes filed the answer under the reviewing officer. Only
-- merge when both copies match, one is pending and the other is filed
-- under its responder. Leave unrelated entries and ambiguous IDs alone.
function Calendar.RepairReviews()
    local db, pending = Store(), {}
    local function remember(e)
        if e.id and (e.response or "") == "" and not e.revision then
            if pending[e.id] then pending[e.id] = true else pending[e.id] = e end
        end
    end
    for _, e in ipairs(db.events) do remember(e) end
    for _, list in pairs(db.guildEvents) do
        for _, e in ipairs(list) do remember(e) end
    end
    for owner, list in pairs(db.guildEvents) do
        for i = #list, 1, -1 do
            local answer = list[i]
            local original = pending[answer.id]
            if type(original) == "table" and answer.respondedBy
                and PN.Sync.Canon(owner) == PN.Sync.Canon(answer.respondedBy)
                and (answer.response or "") ~= "" and original.day == answer.day
                and original.title == answer.title and original.body == answer.body
                and original.organizer == answer.organizer then
                original.response, original.respondedBy = answer.response, answer.respondedBy
                original.respondedAt, original.revision = answer.respondedAt, answer.revision or 1
                original.pushedToGame = original.pushedToGame or answer.pushedToGame
                table.remove(list, i)
                pending[answer.id] = nil
            end
        end
    end
end

--- An event stays on the calendar for a week after its day, then goes. A
--- proposal nobody acted on is not worth keeping, and the saved file would
--- otherwise grow forever.
local KEEP_AFTER = 7 * 24 * 60 * 60

-- The answers an officer can give. "" means nobody has answered yet, which
-- is what the pending count counts.
Calendar.RESPONSES = {
    { value = "details",   label = "More details required", colour = "ffffd100" },
    { value = "discuss",   label = "Discussion needed",     colour = "ff66ccff" },
    { value = "approved",  label = "Approved",              colour = "ff40dd40" },
    { value = "denied",    label = "Denied",                colour = "ffff5555" },
    { value = "delayed",   label = "Delayed",               colour = "ffcc8844" },
}

function Calendar.ResponseLabel(value)
    if not value or value == "" then return nil end
    for _, r in ipairs(Calendar.RESPONSES) do
        if r.value == value then return r.label, r.colour end
    end
    return value, "ffaaaaaa"
end

-- Icons a proposal can wear. Every path is one another installed addon
-- already uses, so none is a guess at art this client may not have.
Calendar.ICONS = {
    { path = "Interface\\Icons\\INV_Misc_GroupLooking",   label = "Group" },
    { path = "Interface\\Icons\\Spell_Holy_PrayerOfHealing", label = "Raid" },
    { path = "Interface\\Icons\\INV_Misc_Map_01",          label = "Dungeon" },
    { path = "Interface\\Icons\\INV_Sword_04",             label = "PvP" },
    { path = "Interface\\Icons\\Trade_BlackSmithing",      label = "Crafting" },
    { path = "Interface\\Icons\\INV_Misc_Coin_01",         label = "Gold run" },
    { path = "Interface\\Icons\\INV_Misc_Note_01",         label = "Meeting" },
    { path = "Interface\\Icons\\INV_Drink_05",             label = "Social" },
}

--- A day key: "YYYY-MM-DD", which sorts correctly as a string and survives
--- the trip over the addon channel without any date parsing on the far end.
function Calendar.DayKey(y, m, d)
    return string.format("%04d-%02d-%02d", y, m, d)
end

function Calendar.Today()
    if C_DateAndTime and C_DateAndTime.GetCurrentCalendarTime then
        local ok, t = pcall(C_DateAndTime.GetCurrentCalendarTime)
        if ok and t and t.year and t.month and t.monthDay then
            return Calendar.DayKey(t.year, t.month, t.monthDay)
        end
    end
    local t = date and date("*t") or nil
    if not t then return Calendar.DayKey(2026, 1, 1) end
    return Calendar.DayKey(t.year, t.month, t.day)
end

--- Split a day key back into numbers, for the month grid.
function Calendar.SplitKey(key)
    local y, m, d = tostring(key or ""):match("^(%d+)-(%d+)-(%d+)$")
    if not y then return nil end
    return tonumber(y), tonumber(m), tonumber(d)
end

local function Expired(entry, nowKey)
    if type(entry) ~= "table" or not entry.day then return true end
    -- String comparison works because the key is zero-padded.
    return entry.day < nowKey
end

--- Drop events whose day has been gone a week. Lazy, on read.
function Calendar.Sweep()
    local db = Store()
    local cutoff = nil
    do
        local t = date and date("*t", (time and time() or 0) - KEEP_AFTER) or nil
        cutoff = t and Calendar.DayKey(t.year, t.month, t.day) or "0000-00-00"
    end
    local gone = 0
    for i = #db.events, 1, -1 do
        if Expired(db.events[i], cutoff) then
            table.remove(db.events, i); gone = gone + 1
        end
    end
    for author, list in pairs(db.guildEvents) do
        for i = #(list or {}), 1, -1 do
            if Expired(list[i], cutoff) then
                table.remove(list, i); gone = gone + 1
            end
        end
        if #(list or {}) == 0 then db.guildEvents[author] = nil end
    end
    return gone
end

--- May I put an event on the calendar? The threshold is a setting; the
--- default asks for better than the most junior rank. The threshold is a
--- rank INDEX, so it keeps working whatever the guild calls that rank.
function Calendar.CanPropose()
    local cfg = PN.Settings and PN.Settings.Get() or {}
    local threshold = cfg.rankPropose
    if type(threshold) ~= "number" then return false end
    return PN.Ranks and PN.Ranks.AtLeast(threshold) or false
end

--- May I take this one off the calendar? Mine, or I am an officer.
function Calendar.CanRemove(entry)
    if type(entry) ~= "table" then return false end
    if entry.mine then return true end
    local me = PN.MyFullName and PN.MyFullName()
    if me and entry.author == me then return true end
    return PN.Ranks and PN.Ranks.IsOfficer() or false
end

--- May I answer proposals? Officers and the guild master only.
function Calendar.CanRespond()
    return PN.Ranks and PN.Ranks.IsOfficer() or false
end

--- Trim, or nil if there is nothing left. Used for every free-text field
--- so an empty box and a box of spaces are stored the same way: as nothing.
-- Clean and the field limits live in Sync, which already owns Esc, Unesc
-- and SplitEsc -- the whole "text that arrived from somewhere else"
-- concern. Aliased here because this file uses them constantly and
-- PN.Sync.Clean reads worse than Clean at every call site.
--
-- The TOC loads Sync before Calendar, so these resolve. The fallbacks are
-- not superstition: every other cross-module reference in this addon is
-- guarded the same way, and a bare PN.Sync.Clean would turn a future TOC
-- reorder into a load-time error in a file that has nothing to do with
-- the change. The fallback limits are empty rather than permissive, so a
-- missing Sync clamps to the `or` defaults at each call site instead of
-- silently accepting anything.
local Clean = (PN.Sync and PN.Sync.Clean)
    or function(s) return (type(s) == "string" and s ~= "" and s) or nil end
Calendar.LIMITS = (PN.Sync and PN.Sync.LIMITS) or {}
Calendar.Clean = Clean

local function Trimmed(s)
    if type(s) ~= "string" or not s:match("%S") then return nil end
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end
Calendar.Trimmed = Trimmed

--- Add an event.
---
--- `opts` is optional and carries the fields the Add New Event form
--- collects beyond the original four: organizer, coOrganizer and signup.
--- It is a table rather than four more positional arguments so that older
--- callers (and the saved data they produced) keep working untouched.
function Calendar.Add(day, title, icon, body, opts)
    if not Calendar.CanPropose() then
        local cfg = PN.Settings and PN.Settings.Get() or {}
        local threshold = cfg.rankPropose
        if type(threshold) ~= "number" or threshold >= (PN.Ranks and PN.Ranks.OFF or 99) then
            return nil, "calendar proposals are turned off for this guild"
        end
        return nil, "you need to be "
            .. (PN.Ranks and PN.Ranks.NameFor(threshold) or "a higher rank")
            .. " or above to propose an event"
    end
    if type(day) ~= "string" or not Calendar.SplitKey(day) then
        return nil, "pick a day first"
    end
    if day < Calendar.Today() then return nil, "choose today or a future date" end
    if type(title) ~= "string" or title:match("^%s*$") then
        return nil, "give it a title first"
    end
    title = Clean(title, Calendar.LIMITS.title or 80)
    if not title then
        return nil, "give it a title first"
    end

    opts = type(opts) == "table" and opts or {}

    -- The organizer defaults to whoever is proposing it. That is true far
    -- more often than not, and an empty organizer on a guild event is worse
    -- than a slightly wrong one the proposer can correct.
    local me = PN.MyFullName and PN.MyFullName() or nil

    local db = Store()
    local entry = {
        id = tostring(time()) .. "-" .. tostring(math.random(1000, 9999)),
        day = day,
        title = title,
        icon = (type(icon) == "string" and icon ~= "") and icon or Calendar.ICONS[1].path,
        body = Clean(body, Calendar.LIMITS.body),
        organizer = Clean(opts.organizer, Calendar.LIMITS.organizer) or me,
        coOrganizer = Clean(opts.coOrganizer, Calendar.LIMITS.coOrganizer),
        signup = opts.signup and true or false,
        response = "",
        ts = time(),
    }
    db.events[#db.events + 1] = entry
    return entry
end

--- Edit an event already on the calendar. Only the proposer or an officer
--- may, and only the fields given are touched.
---
--- Editing re-opens the verdict: a member who changes what an event IS
--- after it was approved would otherwise be running something the officers
--- never actually agreed to. An officer editing their own approved event
--- keeps the approval, since they could simply re-approve it anyway.
function Calendar.Edit(id, fields)
    if type(fields) ~= "table" then return false, "nothing to change" end
    local entry = Calendar.Find(id)
    if not entry then return false, "that event is gone" end
    if not Calendar.CanRemove(entry) then return false, "not yours to edit" end

    local target = Calendar.FindStored(id)
    if not target then return false, "that event is not stored here" end

    local substantive = false
    local oldBody, oldOrg, oldCo = target.body, target.organizer, target.coOrganizer
    if fields.title ~= nil then
        local t = Clean(fields.title, Calendar.LIMITS.title)
        if not t then return false, "give it a title first" end
        if t ~= target.title then substantive = true end
        target.title = t
    end
    if fields.day ~= nil then
        if not Calendar.SplitKey(fields.day) then return false, "pick a day first" end
        if fields.day ~= target.day then substantive = true end
        target.day = fields.day
    end
    if fields.body ~= nil then
        target.body = Clean(fields.body, Calendar.LIMITS.body)
    end
    if fields.icon ~= nil and fields.icon ~= "" then target.icon = fields.icon end
    if fields.organizer ~= nil then
        target.organizer = Clean(fields.organizer, Calendar.LIMITS.organizer)
    end
    if fields.coOrganizer ~= nil then
        target.coOrganizer = Clean(fields.coOrganizer, Calendar.LIMITS.coOrganizer)
    end
    if fields.signup ~= nil then
        local want = fields.signup and true or false
        if want ~= (target.signup and true or false) then substantive = true end
        target.signup = want
    end

    -- Supplying requested details is a resubmission even if the title,
    -- date and sign-up setting did not change.
    local answered = target.response == "details" and
        (oldBody ~= target.body or oldOrg ~= target.organizer or oldCo ~= target.coOrganizer)
    if (substantive or answered) and (target.response or "") ~= "" then
        if not (PN.Ranks and PN.Ranks.IsOfficer()) then
            target.response, target.respondedBy, target.respondedAt = "", nil, nil
        end
    end
    if substantive then
        target.pushedToGame, target.pushPending, target.guildEventConfirmed, target.pushError = nil, nil, nil, nil
    end
    target.revision = (target.revision or 0) + 1
    target.ts = time()
    return true
end

--- The event as it is presented (merged view), by id.
function Calendar.Find(id)
    if not id then return nil end
    for _, entry in ipairs(Calendar.All()) do
        if entry.id == id then return entry end
    end
    return nil
end

--- The event as it is STORED, which is what to write to. Mine live in one
--- list and the guild's in another, so this hides which.
function Calendar.FindStored(id)
    if not id then return nil end
    local db = Store()
    for _, entry in ipairs(db.events) do
        if entry.id == id then return entry end
    end
    for _, list in pairs(db.guildEvents) do
        for _, entry in ipairs(list or {}) do
            if entry.id == id then return entry end
        end
    end
    return nil
end

function Calendar.Remove(id)
    local db = Store()
    for i = #db.events, 1, -1 do
        if db.events[i].id == id then
            table.remove(db.events, i)
            return true
        end
    end
    -- An officer removing somebody else's.
    if Calendar.CanRespond() then
        for author, list in pairs(db.guildEvents) do
            for i = #(list or {}), 1, -1 do
                if list[i].id == id then
                    table.remove(list, i)
                    return true
                end
            end
        end
    end
    return false
end

--- Record an officer's answer. Kept on the event itself so everyone who
--- receives it sees the same verdict.
function Calendar.Respond(id, response)
    if not Calendar.CanRespond() then return false, "officers only" end
    local valid = (response == "")
    for _, r in ipairs(Calendar.RESPONSES) do
        if r.value == response then valid = true break end
    end
    if not valid then return false, "unknown response" end

    local entry = Calendar.FindStored(id)
    if not entry then return false, "that event is gone" end
    entry.response = response
    entry.respondedBy = PN.MyFullName and PN.MyFullName() or "?"
    entry.respondedAt = time()
    entry.revision = (entry.revision or 0) + 1
    return true
end

--- Everything on the calendar, mine and the guild's, newest day first.
function Calendar.All()
    Calendar.Sweep()
    local db = Store()
    local out = {}
    local me = PN.MyFullName and PN.MyFullName() or "?"

    for _, entry in ipairs(db.events) do
        out[#out + 1] = {
            id = entry.id, day = entry.day, title = entry.title,
            icon = entry.icon, body = entry.body, response = entry.response or "",
            respondedBy = entry.respondedBy,
            organizer = entry.organizer, coOrganizer = entry.coOrganizer,
            signup = entry.signup and true or false,
            source = entry.source,
            author = me, mine = true, ts = entry.ts,
        }
    end
    for author, list in pairs(db.guildEvents) do
        local isSelf = PN.Services and PN.Services.IsSelfAuthor
            and PN.Services.IsSelfAuthor(author)
        if not isSelf then
            for _, entry in ipairs(list or {}) do
                out[#out + 1] = {
                    id = entry.id, day = entry.day, title = entry.title,
                    icon = entry.icon, body = entry.body,
                    response = entry.response or "",
                    respondedBy = entry.respondedBy,
                    organizer = entry.organizer, coOrganizer = entry.coOrganizer,
                    signup = entry.signup and true or false,
                    source = entry.source,
                    author = entry.author or author, mine = false, ts = entry.ts,
                }
            end
        end
    end

    table.sort(out, function(a, b)
        if a.day ~= b.day then return a.day < b.day end
        if a.ts == b.ts then return tostring(a.id) < tostring(b.id) end
        return (a.ts or 0) < (b.ts or 0)
    end)
    return out
end

--- Just the ones falling on this day.
function Calendar.ForDay(day)
    local out = {}
    for _, entry in ipairs(Calendar.All()) do
        if entry.day == day then out[#out + 1] = entry end
    end
    return out
end

--- How many proposals are still waiting on an answer. This is the number in
--- the badge, and it is only ever shown to officers.
function Calendar.PendingCount()
    if not Calendar.CanRespond() then return 0 end
    local n = 0
    for _, entry in ipairs(Calendar.All()) do
        if (entry.response or "") == "" then n = n + 1 end
    end
    return n
end

--- The next proposal with no answer, for "go to next pending".
--- after: an event id to start looking from, so repeated presses advance
--- rather than returning the same one.
function Calendar.NextPending(after)
    local all = Calendar.All()
    local pending = {}
    for _, entry in ipairs(all) do
        if (entry.response or "") == "" then pending[#pending + 1] = entry end
    end
    if #pending == 0 then return nil end
    if not after then return pending[1] end

    for i, entry in ipairs(pending) do
        if entry.id == after then
            return pending[i + 1] or pending[1]      -- wrap around
        end
    end
    return pending[1]
end

-- ---------------------------------------------------------------------------
-- Sync
-- ---------------------------------------------------------------------------

--- Send one event. Officers' answers ride on the same message, so receiving
--- an event you already hold updates its verdict rather than duplicating it.
-- The wire format is positional, tilde-separated. New fields are APPENDED,
-- never inserted: the body used to be last and a client still running the
-- old build matches only the first seven fields, so it keeps reading those
-- correctly and ignores the rest. Body stays in its old seventh slot for
-- the same reason, which is why the new fields follow it even though body
-- is the longest and would otherwise belong at the end.
local function Encode(entry, Esc)
    return table.concat({
        Esc(entry.id or ""),
        Esc(entry.day or ""),
        Esc(entry.title or ""),
        Esc(entry.icon or ""),
        Esc(entry.response or ""),
        Esc(entry.respondedBy or ""),
        Esc(entry.body or ""),
        Esc(entry.organizer or ""),
        Esc(entry.coOrganizer or ""),
        entry.signup and "1" or "0",
        Esc(entry.source or ""),
        -- The author travels with the event now. Without it a relayed
        -- event would be attributed to whoever relayed it: the receiver
        -- only knows who SENT the message, and for a relay that is not
        -- the person who proposed the thing.
        Esc(entry.author or ""),
        tostring(entry.revision or 0),
        entry.gameHour and tostring(entry.gameHour*60 + (entry.gameMinute or 0)) or "",
    }, "~")
end

--- Everything I know, mine and everyone else's.
---
--- RELAYING. This used to send only my own events, plus -- if I happened
--- to be an officer -- other people's events that already had a verdict.
--- That made the guild a star around each author rather than a network:
--- if Alice proposed something and logged off, Bob logging in next heard
--- nothing, even if Carol had been online for both and knew all about it.
--- A guild small enough, or spread across enough time zones, that two
--- members are rarely online together never converged at all.
---
--- Now every client offers what it holds, so anyone who was online when a
--- thing was said can carry it to anyone who was not. The guild becomes a
--- gossip network: one shared member online at any point in the chain is
--- enough for the whole guild to converge.
---
--- WHAT STOPS IT LOOPING. Three things, and all three are needed:
---  * a relayed message is marked as a relay, and a relay is never
---    relayed again, so a message lives exactly two hops;
---  * what we send is what we STORED, and storing is idempotent -- the
---    same event received twice overwrites rather than accumulating;
---  * sending is queued and rate limited (see Sync), so even a guild
---    where everyone answers at once trickles out instead of flooding.
function Calendar.Broadcast(relaying)
    if not (PN.Sync and PN.Sync.SendEvent and PN.Sync.Esc) then return end
    local Esc = PN.Sync.Esc
    local db = Store()

    for _, entry in ipairs(db.events) do
        PN.Sync.SendEvent(Encode(entry, Esc), false)
    end

    -- Other people's events. Relayed on their behalf, marked as a relay,
    -- and skipped entirely if somebody else has just relayed them.
    for owner, list in pairs(db.guildEvents) do
        for _, entry in ipairs(list or {}) do
            entry.author = entry.author or owner
            if Calendar.ShouldRelay(entry.id) and PN.Sync.SendEvent(Encode(entry, Esc), true) then
                Calendar.NoteSeen(entry.id)
            end
        end
    end
end

-- Which events we have heard go past recently, and when. An event in
-- here needs no relay from us: somebody else has already said it, and
-- everyone online heard them say it.
local recentlySeen = {}

--- Note that an event has just been seen on the channel.
function Calendar.NoteSeen(id)
    if type(id) == "string" and id ~= "" then
        recentlySeen[id] = (GetTime and GetTime()) or (time and time()) or 0
    end
end

--- Should we relay this one, or has it just gone past?
---
--- WHY THIS EXISTS. Without it, a guild of twenty answering one login
--- sends twenty copies of every event -- 200 messages to deliver 10.
--- It converges, and the send queue keeps it from flooding, but it is
--- twenty times the traffic needed and it grows with the guild.
---
--- With it, the first client to answer silences the rest: everyone hears
--- that relay too, marks the event as covered, and skips it. Combined
--- with the random delay before answering (see Sync.AnswerLater) that
--- turns N copies into roughly one.
local RELAY_COOLDOWN = 20
function Calendar.ShouldRelay(id)
    local at = recentlySeen[id]
    if not at then return true end
    local now = (GetTime and GetTime()) or (time and time()) or 0
    return (now - at) > RELAY_COOLDOWN
end

--- For tests, and for a fresh session.
function Calendar.ClearSeen() recentlySeen = {} end

--- My own entries only. Used when answering a direct request where the
--- asker is already hearing from everyone else too, so relaying as well
--- would multiply the same data by the number of people online.
function Calendar.BroadcastMine()
    if not (PN.Sync and PN.Sync.SendEvent and PN.Sync.Esc) then return end
    local Esc = PN.Sync.Esc
    for _, entry in ipairs(Store().events) do
        PN.Sync.SendEvent(Encode(entry, Esc), false)
    end
end

--- Tell the guild about MY attendance on one event. Only ever my own:
--- every client is the authority on its own player and nobody else's.
function Calendar.BroadcastSignUp(eventID)
    if not (PN.Sync and PN.Sync.SendSignUp and PN.Sync.Esc) then return end
    local me = PN.MyFullName and PN.MyFullName()
    if not me then return end
    local Esc = PN.Sync.Esc
    local attending = Calendar.AmSignedUp(eventID)
    -- Calendar.Roster, not the file-local Roster: these two broadcasters
    -- are defined ABOVE it, and a Lua local declared later is not in scope
    -- in a function written earlier. Going through the table resolves at
    -- call time instead, by which point it is set.
    local rec = (Calendar.Roster()[eventID] or {})[me]
    local at = (type(rec) == "table" and rec.at) or time()
    PN.Sync.SendSignUp(table.concat({
        Esc(eventID), Esc(me), attending and "1" or "0", tostring(at),
    }, "~"))
end

--- Re-send every sign-up of mine, for the "what have you got?" answer.
function Calendar.BroadcastMySignUps()
    local me = PN.MyFullName and PN.MyFullName()
    if not me then return end
    for eventID, list in pairs(Calendar.Roster()) do
        if list[me] then Calendar.BroadcastSignUp(eventID) end
    end
end

--- Relay everyone ELSE's attendance.
---
--- A roster is the part most in need of relaying: an event is one message
--- from one author, but a roster is one message per attendee, so without
--- relaying a latecomer sees only the people who happen to be online at
--- the moment they ask. With it, anyone who was around as the list filled
--- up can reconstruct the whole thing.
function Calendar.BroadcastSignUpRelay()
    if not (PN.Sync and PN.Sync.SendSignUpRelay and PN.Sync.Esc) then return end
    local me = PN.MyFullName and PN.MyFullName()
    local Esc = PN.Sync.Esc
    for eventID, list in pairs(Calendar.Roster()) do
        for who, rec in pairs(list) do
            if who ~= me then
                local at = (type(rec) == "table" and rec.at) or 0
                PN.Sync.SendSignUpRelay(table.concat({
                    Esc(eventID), Esc(who), "1", tostring(at),
                }, "~"))
            end
        end
    end
end

--- Send a single event, for one edit rather than the whole list.
function Calendar.BroadcastOne(id)
    local db = Store()
    local sent = false
    for _, entry in ipairs(db.events) do
        if entry.id == id then
            sent = PN.Sync.SendEvent(Encode(entry, PN.Sync.Esc), false)
            break
        end
    end
    if not sent then
        for owner, list in pairs(db.guildEvents) do
            for _, entry in ipairs(list) do
                if entry.id == id then
                    entry.author = owner
                    sent = PN.Sync.SendEvent(Encode(entry, PN.Sync.Esc), true)
                    break
                end
            end
            if sent then break end
        end
    end
    if not sent then
        PN.Print("Saved locally only. Check guild sync and guild membership, then retry.")
    end
    return sent
end

--- Take an event off the wire.
---
--- `isRelay` says the sender is passing on somebody else's event rather
--- than announcing their own. It changes who the event is filed under: a
--- relay carries the original author in the body, and that is who it
--- belongs to. Filing it under the relayer would give the same event two
--- owners and let it come back as a duplicate from every direction.
function Calendar.OnReceive(sender, body, Unesc, isRelay)
    -- Split on real separators only. A pattern cannot do this: see
    -- Sync.SplitEsc for why `[^~]*` silently corrupts any field that
    -- contains a typed tilde.
    local Split = PN.Sync and PN.Sync.SplitEsc
    if not Split then return end
    local f = Split(body)

    local id, day, title, icon = f[1], f[2], f[3], f[4] or ""
    local response, respondedBy = f[5] or "", f[6] or ""
    if not id or id == "" then return end
    local year, month, dayNum = Calendar.SplitKey(Unesc(day or ""))
    if not year or year < 1970 or year > 9999 or month < 1 or month > 12
        or dayNum < 1 or dayNum > 31 then return end

    -- Fields 7 onward grew over time, so decide by how many arrived
    -- rather than by trying patterns until one sticks:
    --   7  fields: the original format, body last.
    --   11 fields: body, organizer, co-organizer, signup, source.
    --   12 fields: the above plus the author, needed for relaying.
    -- Anything longer is a newer build than this one; take what we know
    -- and ignore the rest, which is what lets a future field be added
    -- without breaking this client.
    local text, organizer, coOrganizer, signupBit, source, author
    local count = #f
    if count >= 12 then
        text, organizer, coOrganizer, signupBit, source, author =
            f[7], f[8], f[9], f[10], f[11], f[12]
    elseif count >= 11 then
        text, organizer, coOrganizer, signupBit, source, author =
            f[7], f[8], f[9], f[10], f[11], ""
    else
        -- Old format: everything from field 7 on was the body, which may
        -- itself have held tildes before Esc was fixed. Re-join so a body
        -- from such a build survives rather than being truncated.
        text = table.concat(f, "~", 7)
        organizer, coOrganizer, signupBit, source, author = "", "", nil, "", ""
    end
    text = text or ""
    organizer, coOrganizer = organizer or "", coOrganizer or ""
    source, author = source or "", author or ""

    -- Only a RELAY suppresses our own relay, and this is why: hearing an
    -- event straight from its author tells us nothing about whether
    -- anyone else has it. If receiving the original counted, then the one
    -- person who was online when it was proposed would mark it covered
    -- and then refuse to pass it on -- which is precisely the hole the
    -- relay was built to close. Hearing somebody RELAY it is different:
    -- that is evidence the guild is being told, so we can stay quiet.
    if isRelay then Calendar.NoteSeen(Unesc(id)) end

    -- An over-long or decorated field from the guild is not a protocol
    -- error worth dropping the whole event for -- the sender may simply
    -- be running a build with different limits. Clamp it and keep the
    -- event, but never store something the UI cannot draw.
    local cleanTitle = Clean(Unesc(title or ""), Calendar.LIMITS.title or 80)
    if not cleanTitle then return end
    local cleanID = Unesc(id)
    if #cleanID > (Calendar.LIMITS.id or 64) then return end

    local clean = {
        id = cleanID,
        revision = tonumber(f[13]) or 0,
        day = Calendar.DayKey(year, month, dayNum),
        title = cleanTitle,
        icon = (icon ~= "") and Unesc(icon) or Calendar.ICONS[1].path,
        response = Unesc(response),
        respondedBy = (respondedBy ~= "") and Unesc(respondedBy) or nil,
        body = Clean(Unesc(text), Calendar.LIMITS.body),
        organizer = Clean(Unesc(organizer), Calendar.LIMITS.organizer),
        coOrganizer = Clean(Unesc(coOrganizer), Calendar.LIMITS.coOrganizer),
        signup = (signupBit == "1"),
        source = (source ~= "" and source ~= nil) and Unesc(source) or nil,
        -- Stored, not just read: this copy may itself be relayed onward,
        -- and the author has to survive that hop or the event arrives
        -- somewhere down the line owned by whoever passed it along.
        -- Filled in below once the owner is known.
        ts = time(),
    }
    -- Field 14 is optional on older versions. Never trust a peer to
    -- certify that an event was published. Verify it in WoW locally.
    local minutes = tonumber(f[14])
    if minutes and minutes>=0 and minutes<1440 and minutes%1==0 then
        clean.gameHour,clean.gameMinute = math.floor(minutes/60), minutes%60
    end
    if clean.revision < 0 or clean.revision > 1000000000 or clean.revision % 1 ~= 0 then return end

    local db = Store()

    -- Older officers sent an answer as an original E with the proposer
    -- in field 12. Keep it under the proposer, including on a late join.
    local stated = author ~= "" and Unesc(author) or nil
    if isRelay and not stated then return end
    local owner = (isRelay or clean.respondedBy) and stated or sender
    if not owner or owner == "" then return end
    clean.author = owner

    -- A cached proposal must not reopen a decision. A deliberate edit
    -- or reset increments the revision, including when it clears a verdict.
    local function newer(old)
        local rev = old.revision or 0
        if clean.revision ~= rev then return clean.revision > rev end
        if clean.response == "" and (old.response or "") ~= "" then return false end
        if clean.response ~= "" and (old.response or "") == "" then return true end
        if not isRelay and not f[13] then return true end
        return (clean.respondedBy or "") > (old.respondedBy or "")
    end

    local function sameSlot(old)
        return clean.day==old.day and clean.title==old.title and (not clean.gameHour
            or (clean.gameHour==(old.gameHour or 19) and clean.gameMinute==(old.gameMinute or 0)))
    end
    for _, mine in ipairs(db.events) do
        if mine.id == clean.id then
            if newer(mine) and (clean.respondedBy or isRelay) then
                if not sameSlot(mine) then
                    mine.guildEventConfirmed, mine.pushError, mine.pushedToGame, mine.pushPending = nil,nil,nil,nil
                end
                if clean.gameHour then mine.gameHour, mine.gameMinute = clean.gameHour, clean.gameMinute end
                if clean.revision > (mine.revision or 0) and isRelay
                    and PN.Sync.Canon(owner) == PN.Sync.Canon(PN.MyFullName()) then
                    mine.day, mine.title, mine.body, mine.icon = clean.day, clean.title, clean.body, clean.icon
                    mine.organizer, mine.coOrganizer, mine.signup = clean.organizer, clean.coOrganizer, clean.signup
                end
                mine.response, mine.respondedBy = clean.response, clean.respondedBy
                mine.revision = clean.revision
            end
            return
        end
    end

    if PN.Services and PN.Services.IsSelfAuthor(owner) then return end
    if owner == PN.MyFullName() then return end
    -- Preserve one owner even if the realm suffix changes between a
    -- sender's own message and a guildmate's relay.
    if not db.guildEvents[owner] then
        for known in pairs(db.guildEvents) do
            if PN.Sync.Canon(known) == PN.Sync.Canon(owner) then
                owner, clean.author = known, known
                break
            end
        end
    end

    db.guildEvents[owner] = db.guildEvents[owner] or {}
    local list = db.guildEvents[owner]

    -- Refuse a NEW event from an author already at the cap. Updates to
    -- events we already hold still get through, because the loop below
    -- replaces by id -- so an officer's verdict on an existing event is
    -- never blocked by the cap.
    if #list >= (Calendar.LIMITS.eventsPerAuthor or 40) then
        local known = false
        for _, e in ipairs(list) do
            if e.id == clean.id then known = true break end
        end
        if not known then return end
    end
    for i, existing in ipairs(list) do
        if existing.id == clean.id then
            if newer(existing) then
                clean.ts = existing.ts or clean.ts
                if sameSlot(existing) then
                    clean.pushedToGame, clean.pushPending = existing.pushedToGame, existing.pushPending
                    clean.guildEventConfirmed, clean.pushError = existing.guildEventConfirmed, existing.pushError
                    if not clean.gameHour then clean.gameHour, clean.gameMinute = existing.gameHour, existing.gameMinute end
                end
                list[i] = clean
            end
            return
        end
    end
    list[#list + 1] = clean
end

-- ---------------------------------------------------------------------------
-- Signing up
-- ---------------------------------------------------------------------------
--
-- Attendance is kept OUTSIDE the event, keyed by event id, for two reasons.
-- An addon message is capped at 255 bytes, so a roster packed into the event
-- would stop syncing as soon as a few people joined. And everyone's own
-- sign-up is their own news to tell: each client broadcasts only its own
-- attendance, which means no one client has to be authoritative and two
-- people signing up at once cannot clobber each other.

--- Withdrawals are recorded with a timestamp so a late-arriving older
--- sign-up message cannot resurrect a player who has dropped out.
local function MarkWithdrawn(eventID, who)
    local db = Store()
    db.eventWithdrawn = db.eventWithdrawn or {}
    db.eventWithdrawn[eventID] = db.eventWithdrawn[eventID] or {}
    db.eventWithdrawn[eventID][who] = time()
end

local function Roster()
    local db = Store()
    db.eventSignups = db.eventSignups or {}
    return db.eventSignups
end
Calendar.Roster = Roster

--- May this event be signed up for? Only an approved event that asked for
--- sign-ups, and only while it has not already passed.
function Calendar.CanSignUp(entry)
    if type(entry) ~= "table" then return false end
    if not entry.signup then return false end
    if (entry.response or "") ~= "approved" then return false end
    return not Expired(entry, Calendar.Today())
end

--- Sign up, or withdraw. Returns the new state (true = attending).
function Calendar.SetSignUp(eventID, attending)
    local entry = Calendar.Find(eventID)
    if not entry then return nil, "that event is gone" end
    if not Calendar.CanSignUp(entry) then
        return nil, "this event is not taking sign-ups"
    end
    local me = PN.MyFullName and PN.MyFullName()
    if not me then return nil, "who are you?" end

    local roster = Roster()
    roster[eventID] = roster[eventID] or {}
    if attending then
        roster[eventID][me] = { at = time(), mine = true }
    else
        roster[eventID][me] = nil
        -- Remember the withdrawal, so a stale "yes" from another client
        -- does not quietly put us back on the list.
        MarkWithdrawn(eventID, me)
    end
    Calendar.BroadcastSignUp(eventID)
    return attending and true or false
end

--- Am I down for this one?
function Calendar.AmSignedUp(eventID)
    local me = PN.MyFullName and PN.MyFullName()
    if not me then return false end
    local r = Roster()[eventID]
    return (r and r[me]) and true or false
end

--- Everyone attending, sorted by when they signed up: the order people
--- joined is the fairest reading of a list with limited places.
function Calendar.Attendees(eventID)
    local out = {}
    for who, rec in pairs(Roster()[eventID] or {}) do
        out[#out + 1] = { name = who, at = (type(rec) == "table" and rec.at) or 0 }
    end
    table.sort(out, function(a, b)
        if a.at ~= b.at then return a.at < b.at end
        return a.name < b.name
    end)
    return out
end

function Calendar.AttendeeCount(eventID)
    local n = 0
    for _ in pairs(Roster()[eventID] or {}) do n = n + 1 end
    return n
end

--- Record someone else's sign-up, from the guild channel.
function Calendar.ReceiveSignUp(eventID, who, attending, at)
    if type(eventID) ~= "string" or eventID == "" then return end
    if type(who) ~= "string" or who == "" then return end
    at = tonumber(at) or time()

    local db = Store()
    db.eventWithdrawn = db.eventWithdrawn or {}
    -- Create the per-event table here, not just the outer one. The read
    -- below tolerated it missing (`or {}`), but the withdrawal branch
    -- indexes it directly, so a withdrawal for an event nobody had ever
    -- withdrawn from crashed on a nil index. Reachable from the wire by
    -- any guild member, so it has to be safe before it is clever.
    db.eventWithdrawn[eventID] = db.eventWithdrawn[eventID] or {}
    local withdrawnAt = db.eventWithdrawn[eventID][who]

    local roster = Roster()
    roster[eventID] = roster[eventID] or {}
    if attending then
        -- Ignore a sign-up older than that player's own withdrawal.
        if withdrawnAt and at <= withdrawnAt then return end
        local existing = roster[eventID][who]
        if type(existing) == "table" and (existing.at or 0) > at then return end
        -- Cap the roster, but never reject someone already on it (that
        -- would turn a re-send of an existing sign-up into a silent drop).
        if not existing then
            local n = 0
            for _ in pairs(roster[eventID]) do n = n + 1 end
            if n >= (Calendar.LIMITS.attendeesPerEvent or 200) then return end
        end
        roster[eventID][who] = { at = at }
    else
        roster[eventID][who] = nil
        db.eventWithdrawn[eventID][who] = math.max(withdrawnAt or 0, at)
    end
end

-- ---------------------------------------------------------------------------
-- Approved events
-- ---------------------------------------------------------------------------

--- Approved and not yet past: what the Events tab shows.
---
--- The game's own calendar is folded in here rather than in the UI, so
--- every caller sees one list. A game event is matched against ours by day
--- and title so an event we pushed does not come back as a second copy.
function Calendar.Upcoming()
    local todayKey = Calendar.Today()
    local out = {}
    local seen = {}
    for _, entry in ipairs(Calendar.All()) do
        if (entry.response or "") == "approved" and entry.day >= todayKey then
            out[#out + 1] = entry
            seen[(entry.day or "") .. "\0" .. (entry.title or ""):lower()] = true
        end
    end
    -- The game's own calendar is NOT folded in by default. Blizzard fills
    -- it with Darkmoon Faire, Call to Arms and every holiday, which buried
    -- the guild's handful of real events under dozens of them. A game
    -- event reaches this list only when somebody imports it deliberately
    -- (Calendar.ImportFromGame), after which it is an ordinary entry here.
    if PN.Settings.Get().showGameCalendar
        and PN.GameCalendar and PN.GameCalendar.Upcoming then
        local okGame, theirs = pcall(PN.GameCalendar.Upcoming, 28)
        if okGame and type(theirs) == "table" then
            for _, ev in ipairs(theirs) do
                local key = (ev.day or "") .. "\0" .. (ev.title or ""):lower()
                if not seen[key] then
                    seen[key] = true
                    out[#out + 1] = ev
                end
            end
        end
    end
    table.sort(out, function(a, b)
        if a.day ~= b.day then return a.day < b.day end
        return (a.ts or 0) < (b.ts or 0)
    end)
    return out
end

--- Copy a game-calendar event into our own list, for good.
---
--- The game calendar is not folded in wholesale (see Upcoming), so this is
--- how a raid night somebody filed in the game UI gets onto the guild
--- page. The copy is an ordinary entry from then on: it survives the game
--- event being deleted, it broadcasts to the guild, and it is answerable
--- like any other.
---
--- Imported already-approved, because it is on the real calendar: it is
--- not a proposal waiting on anybody.
function Calendar.ImportFromGame(ev)
    if type(ev) ~= "table" then return nil, "no event" end
    if type(ev.title) ~= "string" or ev.title == "" then
        return nil, "that event has no title"
    end
    if type(ev.day) ~= "string" or not Calendar.SplitKey(ev.day) then
        return nil, "that event has no readable date"
    end

    -- Already here? Match on day and title, the same pair Upcoming used
    -- to de-duplicate on, so importing twice is a no-op rather than a
    -- second copy.
    local wanted = ev.title:lower()
    for _, entry in ipairs(Calendar.All()) do
        if entry.source ~= "game" and entry.day == ev.day
            and (entry.title or ""):lower() == wanted then
            return nil, "that one is already on the guild page"
        end
    end

    local db = Store()
    local me = PN.MyFullName and PN.MyFullName() or "?"
    local Clean = (PN.Sync and PN.Sync.Clean) or function(x, n)
        if type(x) ~= "string" then return nil end
        return n and x:sub(1, n) or x
    end
    local LIM = (PN.Sync and PN.Sync.LIMITS) or {}

    local entry = {
        id = tostring(time()) .. "-" .. tostring(math.random(1000, 9999)),
        day = ev.day,
        title = Clean(ev.title, LIM.title or 80),
        body = Clean(ev.body, LIM.body or 400),
        icon = ev.icon or Calendar.ICONS[1].path,
        organizer = Clean(ev.organizer, LIM.organizer or 48),
        gameHour = tonumber(ev.gameHour),
        gameMinute = tonumber(ev.gameMinute),
        signup = false,
        -- Ours now, not "game": a game-sourced entry is read-only and
        -- disappears with the game event, which is the opposite of what
        -- importing is for.
        source = nil,
        response = "approved",
        respondedBy = me,
        respondedAt = time(),
        -- It is already on the game calendar, so never push it back.
        pushedToGame = time(),
        ts = time(),
    }
    if not entry.title then return nil, "that event has no title" end

    db.events[#db.events + 1] = entry
    if Calendar.BroadcastOne then pcall(Calendar.BroadcastOne, entry.id) end
    return entry
end

--- Approve or reject in one call, so callers do not have to know the
--- response vocabulary. Officer-gated by Respond itself.
function Calendar.Approve(id) return Calendar.Respond(id, "approved") end
function Calendar.Deny(id)    return Calendar.Respond(id, "denied") end

--- Answer the guild's "what have you got?" query.
---
--- Everything we hold, ours and relayed, so that whoever asked converges
--- even if the people who originally said it are long gone. The send
--- queue keeps this from arriving as a flood.
function Calendar.AnswerQuery()
    Calendar.Broadcast()
    Calendar.BroadcastMySignUps()
    Calendar.BroadcastSignUpRelay()
end


return Calendar
