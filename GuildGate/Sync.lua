-- GuildGate - guild sync
--
-- Shares your notes and tags with guildmates running the addon, and keeps
-- what they share in a separate store so their words never overwrite yours.
--
-- SIZE LIMIT: an addon message over 255 bytes is truncated silently, with no
-- error (DoesItDie documents the same limit on this client). Notes routinely
-- run longer, so anything that might exceed it is split into numbered chunks
-- and rebuilt on the far side.
--
-- Two separate switches, as specced:
--   guildSync        - I broadcast my tags and notes
--   guildSyncReceive - what guildmates send may update my view
-- Turning off receiving does not stop others from reading what I send.

local ADDON_NAME, PN = ...

PN.Sync = PN.Sync or {}
local Sync = PN.Sync

local PREFIX = "GuildGate"
local MAX_BYTES = 255
-- Leave headroom for the header; the body is what we chunk.
local CHUNK_BODY = 180

local PROTOCOL = 1

local registered = false
local incoming = {}      -- [sender .. msgID] = { parts = {}, total = n }

local function Settings()
    return PN.Settings.Get()
end

--- Type-checked for the same reason as Data.lua's Store: a damaged save
--- can hold a non-table here, and every reader indexes it.
local function GuildStore()
    if type(GuildGateDB) ~= "table" then GuildGateDB = {} end
    if type(GuildGateDB.guild) ~= "table" then GuildGateDB.guild = {} end
    return GuildGateDB.guild
end

Sync.GuildStore = GuildStore

--- A name in the one shape everything compares against.
---
--- Every character on this realm is "First Last": two words, always. The
--- client writes that space as a hyphen in some places (the folder form
--- "Needle-Work" is the character "Needle Work"), and the addon channel can
--- append a realm. Folding hyphens to spaces and keeping the first two
--- words reduces every one of those shapes to the same name.
local function Canon(name)
    local text = tostring(name or "")
    text = text:gsub("%-", " "):gsub("%s+", " ")
    text = text:gsub("^%s+", ""):gsub("%s+$", ""):lower()
    -- Keep the first two words: anything after them is a realm or other
    -- qualification the channel added, never part of the name.
    local first, second = text:match("^(%S+)%s+(%S+)")
    if first and second then return first .. " " .. second end
    return text
end

Sync.Canon = Canon

local function MyName()
    local name = PN.MyFullName()
    return name
end

--- Escape the field separators so a note containing them survives the trip.
-- The tilde is escaped too, and must be: it separates the fields of an
-- event, and nothing stopped a player from typing one into a title or a
-- description. A single "~" in the details box used to shift every field
-- after it by one, so the event arrived with its organizer in the body and
-- its sign-up flag lost. Escaped here, it travels as "\\~" and comes back a
-- tilde. The backslash rule runs first, or it would escape its own output.
--- NOTE the parentheses around the chain: gsub returns (string, count),
--- and without them Esc returns that count as a second value. As the last
--- element of a table constructor that extra value becomes an extra slot,
--- so every broadcast event carried a stray "~0" glued to its body.
local function Esc(text)
    return (tostring(text or "")
        :gsub("\\", "\\\\")
        :gsub("|", "\\p")
        :gsub("~", "\\~")
        :gsub("\t", "\\t")
        :gsub("\n", "\\n"))
end

local function Unesc(text)
    return (tostring(text or ""):gsub("\\(.)", function(c)
        if c == "p" then return "|" end
        if c == "t" then return "\t" end
        if c == "n" then return "\n" end
        if c == "~" then return "~" end
        if c == "\\" then return "\\" end
        return c
    end))
end

--- Split an escaped record on its real separators.
---
--- WHY A FUNCTION AND NOT A PATTERN. The obvious
--- `([^~]*)~([^~]*)~...` is wrong, and was wrong here long before
--- anything noticed. Esc turns a typed tilde into `\~`, but a Lua pattern
--- cannot say "a tilde not preceded by a backslash" -- character classes
--- have no lookbehind -- so `[^~]*` stops dead at the tilde inside `\~`
--- and every field after it shifts by one. A title of `T~P` arrived as a
--- title of `T\` and shunted the body into the organizer slot.
---
--- It went unseen because the only free-text field used to be the body,
--- which is last: a stray split there merely truncated it. Adding
--- organizer and co-organizer put typed text in the MIDDLE of the record,
--- where a shift corrupts everything after it.
---
--- Esc escapes backslashes first, so a real separator is a tilde preceded
--- by an even number of backslashes. Walking the string is the honest way
--- to say that, and it is linear.
---
--- `limit` keeps the last field whole, separators and all, the way a
--- split limit does elsewhere -- used for the body, which is the final
--- field of the original format.
local function SplitEsc(text, limit)
    text = tostring(text or "")
    local out, field, i, n = {}, {}, 1, #text
    while i <= n do
        local c = text:sub(i, i)
        if c == "\\" then
            -- An escape pair travels as a unit; never look inside it.
            field[#field + 1] = text:sub(i, i + 1)
            i = i + 2
        elseif c == "~" and (not limit or #out < limit - 1) then
            out[#out + 1] = table.concat(field)
            field = {}
            i = i + 1
        else
            field[#field + 1] = c
            i = i + 1
        end
    end
    out[#out + 1] = table.concat(field)
    return out
end
Sync.SplitEsc = SplitEsc

-- ---------------------------------------------------------------------------
-- Text that came from somewhere else
-- ---------------------------------------------------------------------------

-- What a field may hold, for every kind of record that travels between
-- clients: calendar events, service listings and needs alike.
--
-- LENGTH caps exist because these strings go straight into single-line UI
-- rows, and because a body has to fit a 255-byte addon message without
-- forcing a chunked send for every record. They are enforced on BOTH
-- paths -- what the player types and what arrives from the guild --
-- since a guildmate running a modified copy of this addon is just as able
-- to send a 400-character title as to type one, and the receiving UI is
-- what breaks either way.
--
-- COUNT caps are a separate defence. Date-based pruning already drops
-- events a week past their day and expires old listings, but that does
-- nothing about a thousand records all dated next Tuesday. SavedVariables
-- is read and rewritten on every login, so unbounded growth is a
-- permanent, worsening login cost, and one guildmate is enough to cause
-- it. Every count cap is enforced on NEW records only: an update to
-- something already stored always lands, or an officer's verdict would be
-- refused once an author hit the cap.
--
-- The numbers sit far above honest use. Nobody proposes 40 events, and a
-- guild event with 200 sign-ups is not a guild event.
Sync.LIMITS = {
    -- lengths, in bytes
    id          = 64,
    title       = 80,
    body        = 400,
    -- Player notes. Every other field here is capped and the note was
    -- not, so a pasted wall of text was stored whole and then chunked
    -- onto the guild channel: 8000 characters is 45 addon messages,
    -- about eleven seconds of traffic at SEND_INTERVAL, for one note.
    -- 1000 is generous for a note about a player and costs 6.
    note        = 1000,
    organizer   = 48,
    coOrganizer = 48,
    price       = 32,
    acquire     = 48,
    keyword     = 32,
    kind        = 24,

    -- counts
    eventsPerAuthor   = 40,
    attendeesPerEvent = 200,
    servicesPerSender = 40,
    needsPerSender    = 40,
    keywordsPerEntry  = 12,
}

--- Make a single-line, display-safe string of at most `limit` characters.
---
--- Three things are stripped, each for its own reason:
---  * colour escapes (`|cffRRGGBB`...`|r`) and texture/link escapes,
---    because anything arriving from another player could otherwise
---    recolour or inject art into our UI -- the classic addon-chat
---    nuisance. `|` is already escaped on the wire, so this is about what
---    a player typed locally and what a modified client might send.
---  * tabs and newlines, because every one of these fields is drawn on a
---    single line and a newline silently truncates the visible text.
---  * leading and trailing whitespace, which is almost always an accident.
---
--- Truncation is by bytes, not characters, so a multi-byte name cannot be
--- cut mid-sequence into an invalid string.
local function Clean(s, limit)
    if type(s) ~= "string" then return nil end
    s = s:gsub("|c%x%x%x%x%x%x%x%x", "")   -- colour open
         :gsub("|r", "")                    -- colour close
         :gsub("|T.-|t", "")                -- inline texture
         :gsub("|H.-|h", ""):gsub("|h", "") -- hyperlink wrapper
         :gsub("|n", " ")                   -- escaped newline
         :gsub("[\t\n\r]", " ")          -- real control chars
         :gsub("%s+", " ")                  -- collapse runs
         :gsub("^%s+", ""):gsub("%s+$", "")
    if s == "" then return nil end
    if limit and #s > limit then
        -- Back off to a whole character: UTF-8 continuation bytes are
        -- 0x80-0xBF, so walk back off any we land on.
        local cut = limit
        while cut > 1 do
            local b = s:byte(cut + 1)
            if not b or b < 128 or b >= 192 then break end
            cut = cut - 1
        end
        s = s:sub(1, cut)
        s = s:gsub("%s+$", "")
    end
    if s == "" then return nil end
    return s
end
Sync.Clean = Clean


-- ---------------------------------------------------------------------------
-- Sending
-- ---------------------------------------------------------------------------

local msgCounter = 0

-- ---------------------------------------------------------------------------
-- The send queue
-- ---------------------------------------------------------------------------
--
-- Everything that goes out is queued and drained at a fixed rate rather
-- than sent on the spot.
--
-- This became necessary with relaying. Before, a client only ever sent its
-- own handful of entries, so a burst was small. Now every client answers a
-- login by offering what it knows, and in a 40-person guild one person
-- logging in could have forty clients each dumping their whole list in the
-- same instant. The server rate-limits addon messages (roughly ten a
-- second) and silently drops the rest, or disconnects the sender -- so an
-- unthrottled relay would not merely be rude, it would lose exactly the
-- data it was trying to deliver.
--
-- SEND_INTERVAL is deliberately slower than the server's own limit. There
-- is no hurry: this is calendar data, and arriving over the next half
-- minute is indistinguishable from arriving at once.

local SEND_INTERVAL = 0.25     -- seconds between messages, so 4/sec
local MAX_QUEUE     = 400      -- beyond this we are malfunctioning, not busy

-- Removing the first element makes #queue undefined in Lua 5.1.
-- Keep a tail so a message queued between pump ticks cannot be lost.
local sendQueue, queueHead, queueTail, sendPump = {}, 1, 0, nil

local function RawSendNow(text)
    if not (C_ChatInfo and type(C_ChatInfo.SendAddonMessage) == "function") then return false end
    if not IsInGuild or not IsInGuild() then return false end
    local ok, result = pcall(C_ChatInfo.SendAddonMessage, PREFIX, text, "GUILD")
    local codes = Enum and Enum.SendAddonMessageResult
    return ok and result ~= false and (not codes or type(result) ~= "number"
        or result == codes.Success)
end

--- How many messages are waiting. Tests and /gg debug read this.
function Sync.QueueLength()
    return queueTail - queueHead + 1
end

local function StartPump()
    if sendPump then return end
    if type(CreateFrame) ~= "function" then return end
    sendPump = CreateFrame("Frame")
    sendPump.t = 0
    sendPump:SetScript("OnUpdate", function(self, elapsed)
        self.t = self.t + (elapsed or 0)
        if self.t < SEND_INTERVAL then return end
        self.t = 0
        local text = sendQueue[queueHead]
        if text == nil then
            -- Empty: reset rather than letting the indices grow forever.
            sendQueue, queueHead, queueTail = {}, 1, 0
            return
        end
        sendQueue[queueHead] = nil
        queueHead = queueHead + 1
        if not RawSendNow(text) and text:match("^%d+|[ER]|") then
            local now = time()
            if not self.warned or now - self.warned > 30 then
                self.warned = now
                PN.Print("Calendar sync failed. Your saved events will be shared again on the next guild sync.")
            end
        end
    end)
end

--- Drain the queue by hand. Only for tests, which have no OnUpdate.
function Sync.__Drain(limit)
    local n = 0
    while sendQueue[queueHead] ~= nil and (not limit or n < limit) do
        local text = sendQueue[queueHead]
        sendQueue[queueHead] = nil
        queueHead = queueHead + 1
        RawSendNow(text)
        n = n + 1
    end
    if sendQueue[queueHead] == nil then sendQueue, queueHead, queueTail = {}, 1, 0 end
    return n
end

local function RawSend(text)
    if not IsInGuild or not IsInGuild() then return false end
    -- A queue this long means something is wrong -- a relay loop, or a
    -- guild list that has grown past what this transport should carry.
    -- Dropping is better than spending the next five minutes sending.
    if (queueTail - queueHead + 1) >= MAX_QUEUE then return false end
    queueTail = queueTail + 1
    sendQueue[queueTail] = text
    StartPump()
    return true
end

--- Send a payload, splitting it when it would be truncated.
local function Send(kind, body, version)
    if not Settings().guildSync then return false end
    if not IsInGuild or not IsInGuild() then return false end

    local header = PROTOCOL .. "|" .. kind .. "|"
    -- Version the numeric note message ID without changing the note fields
    -- older clients display. The last four digits distinguish chunk sequences.
    msgCounter = msgCounter + 1
    local id = version and ("%.0f%04d"):format(version,msgCounter%10000) or tostring(msgCounter)
    local single = header .. (version and id or "0") .. "|1|" .. body
    if #single <= MAX_BYTES then return RawSend(single) end
    local parts = {}
    local i = 1
    while i <= #body do
        parts[#parts + 1] = body:sub(i, i + CHUNK_BODY - 1)
        i = i + CHUNK_BODY
    end
    if Sync.QueueLength() + #parts > MAX_QUEUE then return false end
    for index, part in ipairs(parts) do
        if not RawSend(string.format("%d|%s|%s:%d|%d|%s", PROTOCOL, kind, id, index, #parts, part)) then
            return false
        end
    end
    return true
end

Sync.Send = Send

--- Share one player's note and tags.
function Sync.BroadcastNote(name, realm)
    local cfg = Settings()
    if not cfg.guildSync then return end
    local rec = PN.Data.Get(name, realm)
    if not rec or not PN.NoteRemoval.CanSend(rec) then return end

    local tagBits = {}
    for tagName, entry in pairs(rec.tags or {}) do
        local subs = table.concat(entry.subtags or {}, ",")
        tagBits[#tagBits + 1] = Esc(tagName) .. (subs ~= "" and (">" .. Esc(subs)) or "")
    end

    local body = table.concat({
        Esc(rec.name or name),
        Esc(rec.realm or realm or ""),
        -- Clamped here too, not only in the box: a note saved by an
        -- older build, or pasted before the cap existed, would otherwise
        -- still go out as dozens of chunks.
        Esc(Clean(rec.note or "", Sync.LIMITS.note) or ""),
        table.concat(tagBits, "\t"),
    }, "|")

    if Send("N", body, rec.noteVersion or 0) then PN.NoteRemoval.Shared(rec) end
end

--- Share a single tag change, which is small and frequent.
function Sync.BroadcastTag(name, realm, tagName)
    if not Settings().guildSync then return end
    Sync.BroadcastNote(name, realm)
end

--- Send one Services listing. Services builds the body; chunking is ours.
function Sync.SendServices(body)
    if not Settings().servicesSync then return false end
    return Send("S", body)
end



--- Needs builds its own bodies, so it needs the same escaping we use.
--- Unesc goes with it: a caller that encodes has to be able to decode, and
--- Calendar.OnReceive is handed it as an argument.
Sync.Esc = Esc
Sync.Unesc = Unesc

--- Send one Needs entry. Same contract as SendServices.
function Sync.SendNeeds(body)
    if not Settings().needsSync then return false end
    return Send("D", body)
end

--- A calendar event, or an officer's answer to one.
---
--- Kind "E" is mine; kind "R" is the same thing relayed on someone else's
--- behalf. They are separate kinds rather than a flag inside the body so
--- that a client running an older build simply does not recognise "R" and
--- ignores it -- which is the correct behaviour for it, since it has no
--- relay logic and would otherwise treat a relayed event as the sender's
--- own and re-attribute it.
function Sync.SendEvent(body, isRelay)
    if not Settings().guildSync then return false end
    return Send(isRelay and "R" or "E", body)
end

--- One player's attendance, relayed. Same reasoning as "R".
function Sync.SendSignUpRelay(body)
    if not Settings().guildSync then return false end
    return Send("B", body)
end


--- One player's attendance on one event. Kind "A".
function Sync.SendSignUp(body)
    if not Settings().guildSync then return false end
    return Send("A", body)
end

--- Ask the guild for what they have. Answered by everyone running the addon.
function Sync.RequestAll()
    Send("Q", Esc(MyName()))
end

local lastCalendarQuery
function Sync.RequestCalendar()
    local now = time()
    if not Settings().guildSyncReceive or (lastCalendarQuery and now - lastCalendarQuery < 30) then return end
    if Send("C", "") then lastCalendarQuery = now end
end

--- Answer a request after a short random pause.
---
--- Everybody hears the request at the same instant, so without a stagger
--- everybody starts answering at the same instant and nobody has a chance
--- to notice that somebody else already has. A random wait of a few
--- seconds lets one client go first; the rest hear its relays, mark those
--- events as covered, and fall silent.
---
--- The wait is random rather than derived from name or rank so that the
--- same person is not always the one who pays the bandwidth.
function Sync.AnswerLater(fn)
    local delay = 1 + math.random() * 6
    if C_Timer and type(C_Timer.After) == "function" then
        C_Timer.After(delay, function() pcall(fn) end)
    else
        pcall(fn)
    end
end

-- ---------------------------------------------------------------------------
-- Receiving
-- ---------------------------------------------------------------------------

local function StoreGuildNote(sender, name, realm, note, tagBits, version)
    local key = PN.Data.Key(name, realm)
    if not key then return end

    if not PN.NoteRemoval.Accept(key,sender,version) then return end
    local store = GuildStore()
    local by = store[key] or {}
    for who,entry in pairs(by) do
        if Canon(who)==Canon(sender) and ((entry.version or 0)>version
            or (version>0 and entry.version==version)) then return end
    end
    for who in pairs(by) do
        if Canon(who)==Canon(sender) then by[who]=nil end
    end
    local tags = {}
    for _, bit in ipairs(tagBits) do
        local tagName, subs = bit:match("^([^>]+)>?(.*)$")
        if tagName then
            tags[#tags + 1] = Unesc(tagName)
        end
    end

    if note=="" and #tags==0 then
        if not next(by) then store[key]=nil end
        PN.NoteRemoval.Refresh(key,false)
        return
    end
    store[key] = by
    by[sender] = {
        version = version,
        author = sender,
        name = name,
        realm = realm,
        note = note,
        tags = tags,
        ts = time(),
    }
    PN.NoteRemoval.Refresh(key,false)
end

local function HandlePayload(sender, kind, body, id)
    if kind == "X" then
        PN.NoteRemoval.Receive(sender,body)
    elseif kind == "N" then
        if not id:match("^%d+$") then return end
        local version = #id==17 and tonumber(id:sub(1,13)) or 0
        local name, realm, note, tagsRaw = body:match("^([^|]*)|([^|]*)|([^|]*)|?(.*)$")
        if not name or name == "" then return end
        local tagBits = {}
        for bit in tostring(tagsRaw or ""):gmatch("[^\t]+") do
            tagBits[#tagBits + 1] = bit
        end
        -- Clamp what arrives as well. A guildmate on an older build, or
        -- a hand-crafted message, must not be able to park an unbounded
        -- string in our saved variables.
        local safeNote = Clean(Unesc(note), Sync.LIMITS.note) or ""
        StoreGuildNote(sender, Unesc(name), Unesc(realm), safeNote, tagBits, version)

    elseif kind == "C" then
        -- Refresh just the calendar when an officer opens the review window.
        if PN.Calendar and Settings().guildSync then
            Sync.AnswerLater(PN.Calendar.Broadcast)
        end
    elseif kind == "Q" then
        -- Someone asked what we have. Answer with notes, services and needs,
        -- each gated by its own setting: a player who shares services but not
        -- notes should answer about services only.
        --
        -- Services and needs answer here as well as on edit. Without this a
        -- guildmate who logs in after us sees an empty board until we happen
        -- to change something, which looked like the feature was broken.
        if Settings().guildSync then
            PN.NoteRemoval.Answer()
            for _, rec in ipairs(PN.Data.All()) do
                if not PN.Data.IsEmpty(rec) then
                    Sync.BroadcastNote(rec.name, rec.realm)
                end
            end
        end
        if PN.Services and PN.Services.Broadcast then
            pcall(PN.Services.Broadcast)
        end
        if PN.Needs and PN.Needs.Broadcast then
            pcall(PN.Needs.Broadcast)
        end
        -- Staggered, and relaying. Everyone heard this request at the
        -- same moment, so answering immediately means everyone answers
        -- at once with the same data. Waiting a random moment lets the
        -- first answer suppress the rest (Calendar.ShouldRelay).
        if PN.Calendar and PN.Calendar.AnswerQuery then
            Sync.AnswerLater(PN.Calendar.AnswerQuery)
        end

    elseif kind == "G" then
        -- The guild title setting, sent by an officer. Only an officer may
        -- set it, but we cannot verify rank for a REMOTE player: ranks are
        -- only knowable for the roster we can see, and a crafted message
        -- could claim anything. The blast radius is one cosmetic word in a
        -- heading, so we accept it and record who said it; nothing here
        -- touches notes, tags or events.
        if PN.GuildTitle and PN.GuildTitle.OnReceive then
            PN.GuildTitle.OnReceive(sender, body, Unesc)
        end

    elseif kind == "S" then
        -- A Services listing.
        if PN.Services and PN.Services.OnReceive then
            PN.Services.OnReceive(sender, body, Unesc)
            if PN.GuildTab and PN.GuildTab.View() and PN.GuildTab.View():IsShown() then PN.GuildTab.Fill() end
            if PN.Search then PN.Search.Refresh() end
        end

    elseif kind == "D" then
        -- A Needs entry. Same shape as S, different list.
        if PN.Needs and PN.Needs.OnReceive then
            PN.Needs.OnReceive(sender, body, Unesc)
            if PN.GuildTab and PN.GuildTab.View() and PN.GuildTab.View():IsShown() then PN.GuildTab.Fill() end
            if PN.Search then PN.Search.Refresh() end
        end

    elseif kind == "E" or kind == "R" then
        -- "E" is the sender's own event; "R" is one they are relaying for
        -- somebody else. The difference matters for ATTRIBUTION: a relayed
        -- event must keep its original author, or Bob relaying Alice's
        -- proposal would make the guild think Bob proposed it.
        --
        -- A relay is never relayed onward. That is what bounds the
        -- traffic: a message lives two hops, author -> relay -> everyone,
        -- and cannot circulate.
        if PN.Calendar and PN.Calendar.OnReceive then
            PN.Calendar.OnReceive(sender, body, Unesc, kind == "R")
        end
        if PN.CalendarPane and PN.CalendarPane.Refresh then
            pcall(PN.CalendarPane.Refresh)
        end
        if PN.GuildTab and PN.GuildTab.RefreshBadge then
            pcall(PN.GuildTab.RefreshBadge)
        end
        if PN.GuildTab and PN.GuildTab.RefreshEvents then
            pcall(PN.GuildTab.RefreshEvents)
        end

    elseif kind == "A" or kind == "B" then
        -- One player's attendance on one event. The sender is the only
        -- authority on their own name, so the name in the body is checked
        -- against who actually sent it: nobody signs anyone else up.
        -- Escape-aware, for the same reason the calendar record is: a
        -- character name can hold an apostrophe and a realm suffix, and
        -- an event id is generated, but neither is worth trusting to a
        -- pattern that mis-splits the moment one holds a tilde.
        local sf = SplitEsc(body)
        local eventID, who, bit, at = sf[1], sf[2], sf[3], sf[4]
        if eventID and eventID ~= "" and PN.Calendar and PN.Calendar.ReceiveSignUp then
            local claimed = Unesc(who or "")
            local actual = tostring(sender or "")
            -- Compare on the bare name: the sender may arrive with or
            -- without its realm suffix depending on the client.
            local function bare(s) return (tostring(s):gsub("%-.*$", "")):lower() end

            -- "A" is a first-hand claim and must be about the sender: you
            -- sign yourself up, nobody signs you up. "B" is a relay, where
            -- by definition the name is somebody else's, so that check
            -- cannot apply.
            --
            -- This is a real, if small, loosening: a relay can assert any
            -- name. It is bounded by the timestamp rules in ReceiveSignUp
            -- (an older claim never overrides a newer one, and never
            -- overrides a withdrawal), so the worst a bad actor achieves
            -- is adding a name to a guild event list -- which they could
            -- already do by typing it in chat. Worth the trade for a
            -- roster that actually converges.
            local firstHand = (kind == "A")
            local ok = claimed ~= ""
                and (not firstHand or bare(claimed) == bare(actual))
            if ok then
                PN.Calendar.ReceiveSignUp(Unesc(eventID), claimed, bit == "1", tonumber(at))
                if PN.GuildTab and PN.GuildTab.RefreshEvents then
                    pcall(PN.GuildTab.RefreshEvents)
                end
            end
        end
    end
end

local function OnAddonMessage(prefix, text, channel, sender)
    if channel ~= "GUILD" or prefix ~= PREFIX then return end
    if type(text) ~= "string" then return end

    -- Our own broadcasts come back to us; ignore them.
    -- A name can contain a hyphen ("Needle-Work") and the realm suffix is a
    -- hyphen as well, so splitting on the first one truncates such a name.
    -- Match the whole thing first, then the name minus a trailing realm.
    local me = MyName()
    local full = tostring(sender or "")
    local bareSender = full
    if Canon(full) == Canon(me) then return end

    if not Settings().guildSyncReceive then return end

    local proto, kind, idPart, total, body =
        text:match("^(%d+)|([^|]+)|([^|]*)|([^|]*)|(.*)$")
    if not proto or tonumber(proto) ~= PROTOCOL then return end

    total = tonumber(total) or 1
    if total <= 1 then
        HandlePayload(bareSender, kind, body, idPart)
        return
    end

    -- Reassemble a chunked message.
    local id, index = idPart:match("^(%d+):(%d+)$")
    if not id then return end
    index = tonumber(index)

    local slot = tostring(sender) .. "#" .. kind .. "#" .. id
    incoming[slot] = incoming[slot] or { parts = {}, total = total, at = time() }
    incoming[slot].parts[index] = body

    local have = 0
    for _ in pairs(incoming[slot].parts) do have = have + 1 end
    if have < total then return end

    local ordered = {}
    for i = 1, total do ordered[i] = incoming[slot].parts[i] or "" end
    incoming[slot] = nil
    HandlePayload(bareSender, kind, table.concat(ordered), id)
end

-- ---------------------------------------------------------------------------
-- Reading what the guild sent
-- ---------------------------------------------------------------------------

--- Every guildmate's note on a player, newest first.
function Sync.GuildNotesFor(name, realm)
    if not name then return {} end
    local key = PN.Data.Key(name, realm)
    if not key then return {} end

    local byAuthor = GuildStore()[key]
    if not byAuthor then return {} end

    local out = {}
    for _, entry in pairs(byAuthor) do
        if not PN.Data.IsEmpty(entry) then out[#out + 1] = entry end
    end
    table.sort(out, function(a, b) return (a.ts or 0) > (b.ts or 0) end)
    return out
end

-- ---------------------------------------------------------------------------
-- Grudgekeeper import
-- ---------------------------------------------------------------------------

--- Pull notes and tags out of Grudgekeeper, when the player asked for it.
--- Read-only: Grudgekeeper's own store is never written to.
function Sync.ImportGrudgekeeper()
    if not Settings().importGrudgekeeper then return 0, "turned off in settings" end

    local db = _G.GrudgekeeperDB
    local charDB = _G.GrudgekeeperCharDB
    if type(db) ~= "table" and type(charDB) ~= "table" then
        return 0, "Grudgekeeper is not installed, or has saved nothing yet"
    end

    local imported = 0

    -- Grudgekeeper's own "tracked" list, which is where the notes you
    -- write about a player actually live. This is per character, so only
    -- the character you are logged in on is readable; the account-wide
    -- GrudgekeeperDB below holds settings, not notes. Reading only
    -- db.players meant a real list of written notes imported as nothing
    -- and reported "no player records yet".
    if type(charDB) == "table" and type(charDB.tracked) == "table" then
        local who = (UnitName and UnitName("player")) or "Grudgekeeper"
        for key, rec in pairs(charDB.tracked) do
            if type(rec) == "table" then
                local text = rec.note
                if type(text) == "string" and text ~= "" then
                    local name = tostring(rec.n or key)
                    local ourKey = PN.Data.Key(name, nil)
                    if ourKey then
                        local store = GuildStore()
                        store[ourKey] = store[ourKey] or {}
                        store[ourKey]["Grudgekeeper"] = {
                            author = who .. " (Grudgekeeper)",
                            name = name,
                            realm = nil,
                            note = Clean(text, Sync.LIMITS.note) or "",
                            tags = {},
                            ts = tonumber(rec.t) or time(),
                            source = "grudgekeeper",
                        }
                        imported = imported + 1
                    end
                end
            end
        end
    end

    local players = type(db) == "table" and db.players or nil
    if type(players) ~= "table" then
        if imported > 0 then return imported end
        return 0, "Grudgekeeper has no player notes yet"
    end
    for key, p in pairs(players) do
        if type(p) == "table" and type(p.notes) == "table" then
            local name, realm = tostring(key), nil
            if PN.Data and PN.Data.Key then
                local _, cleanName, cleanRealm = PN.Data.Key(tostring(key))
                if cleanName then name, realm = cleanName, cleanRealm end
            end
            if name and name ~= "" then
                for author, byId in pairs(p.notes) do
                    if type(byId) == "table" then
                        for _, note in pairs(byId) do
                            if type(note) == "table" and not note.del then
                                local store = GuildStore()
                                local ourKey = PN.Data.Key(name, realm ~= "" and realm or nil)
                                if ourKey then
                                    store[ourKey] = store[ourKey] or {}
                                    store[ourKey]["Grudgekeeper:" .. tostring(author)] = {
                                        author = tostring(author) .. " (Grudgekeeper)",
                                        name = name,
                                        realm = realm,
                                        note = tostring(note.text or ""),
                                        tags = note.tag and { tostring(note.tag) } or {},
                                        ts = note.ts or time(),
                                        source = "grudgekeeper",
                                    }
                                    imported = imported + 1
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    return imported
end

-- ---------------------------------------------------------------------------
-- Note lines
-- ---------------------------------------------------------------------------

--- Is this line already somewhere in that note?
---
--- Compared on trimmed, case-folded text: a sync that ran twice must not
--- write the same line twice, and the Death Note re-cleans whatever it is
--- given, so the text can come back subtly different.
function Sync.NoteHasLine(note, line)
    if type(note) ~= "string" or note == "" then return false end
    if type(line) ~= "string" or line == "" then return true end
    local want = line:gsub("^%s+", ""):gsub("%s+$", ""):lower()
    if want == "" then return true end
    for existing in (note .. "\n"):gmatch("([^\n]*)\n") do
        if existing:gsub("^%s+", ""):gsub("%s+$", ""):lower() == want then
            return true
        end
    end
    return false
end

--- Put a line on the FIRST blank line of a note.
---
--- "First blank line" means the note's own next free line: appended after
--- what is there, not inserted into the middle of someone's paragraph.
--- An empty note simply becomes that line.
function Sync.AppendLine(note, line)
    if type(line) ~= "string" or line == "" then return note or "" end
    if type(note) ~= "string" or note:gsub("%s", "") == "" then return line end
    -- Trailing blank lines are where the next entry goes, so do not stack
    -- more of them: trim them off and add exactly one separator.
    local trimmed = note:gsub("%s+$", "")
    return trimmed .. "\n" .. line
end
-- ---------------------------------------------------------------------------
-- Grudgekeeper, both ways
-- ---------------------------------------------------------------------------
--
-- Grudgekeeper's Death Note and our tracking list are the same idea kept
-- twice, so they are kept in step: everyone on the Death Note is tracked
-- here and tagged Kill on Sight, and everyone we track is put on the
-- Death Note with their note.
--
-- Nothing is deleted in either direction. Removing someone is a decision,
-- and a sync that could undo it on the next login would be worse than no
-- sync at all -- so this only ever ADDS.

--- Is Grudgekeeper loaded, with a list we can read?
function Sync.HasGrudgekeeper()
    local GK = _G.Grudgekeeper or _G.GK
    if type(GK) == "table" and type(GK.TrackedList) == "function" then
        return true
    end
    -- Its saved variables alone are enough to read from, even if the addon
    -- itself has not finished loading.
    return type(_G.GrudgekeeperCharDB) == "table"
        or type(_G.GrudgekeeperDB) == "table"
end

--- Grudgekeeper's table, however it is reachable on this client.
local function GKTable()
    local GK = _G.Grudgekeeper or _G.GK
    if type(GK) == "table" then return GK end
    return nil
end

--- The live Death Note.
---
--- GK.TrackedList() is the only correct reader: with sharing turned on the
--- real list is db.deathNotes[faction], NOT char.tracked, and reading the
--- latter would quietly sync the wrong list.
local function DeathNote()
    local GK = GKTable()
    if GK and type(GK.TrackedList) == "function" then
        local ok, list = pcall(GK.TrackedList)
        if ok and type(list) == "table" then return list, GK end
    end
    local charDB = _G.GrudgekeeperCharDB
    if type(charDB) == "table" and type(charDB.tracked) == "table" then
        return charDB.tracked, GK
    end
    return nil, GK
end

--- "First Last" from a Death Note key, which is "First Last-Realm".
---
--- GK.Show does this itself and also handles its screenshot mode, so it is
--- preferred; the pattern is the fallback for a client where only the
--- saved variables are readable.
local function NameFromKey(key, GK)
    if type(key) ~= "string" or key == "" then return nil end
    if GK and type(GK.Show) == "function" then
        local ok, shown = pcall(GK.Show, key)
        if ok and type(shown) == "string" and shown ~= "" then return shown end
    end
    return (key:match("^(.-)%-[^%-]*$")) or key
end

--- Bring the Death Note in: track them here, tag them Kill on Sight, and
--- keep their note. Returns how many we changed.
function Sync.PullGrudgekeeper()
    local list, GK = DeathNote()
    if type(list) ~= "table" then return 0 end

    local changed = 0
    for key, entry in pairs(list) do
        if type(entry) == "table" then
            local name = NameFromKey(key, GK)
            if name and name ~= "" and not (PN.Tracking and PN.Tracking.IsSelf(name, nil)) then
                local touched = false

                -- Tracking is itself a tag here, so this covers "Tracked".
                if PN.Tracking and not PN.Tracking.Is(name, nil) then
                    if PN.Tracking.Start(name, nil, true) then touched = true end
                end

                -- Kill on Sight, unless it is already on them.
                if PN.Data and PN.Data.HasTag and PN.Data.AddTag then
                    local okHas, has = pcall(PN.Data.HasTag, name, nil, "Kill on Sight")
                    if okHas and not has then
                        if pcall(PN.Data.AddTag, name, nil, "Kill on Sight", true) then
                            touched = true
                        end
                    end
                end

                -- Their note, and the facts worth keeping.
                if PN.Data and PN.Data.GetOrCreate then
                    local okRec, rec = pcall(PN.Data.GetOrCreate, name, nil)
                    if okRec and type(rec) == "table" then
                        if type(entry.note) == "string" and entry.note ~= ""
                           and not Sync.NoteHasLine(rec.note, entry.note) then
                            rec.note = Sync.AppendLine(rec.note, entry.note)
                            touched = true
                        end
                        if type(entry.l) == "number" and entry.l > 0
                           and (rec.level or 0) < entry.l then
                            rec.level = entry.l
                        end
                        if type(entry.c) == "string" and entry.c ~= "" then
                            rec.class = rec.class or entry.c
                        end
                    end
                end

                if touched then changed = changed + 1 end
            end
        end
    end
    return changed
end

--- Send everyone we track over to the Death Note, with their note.
---
--- GK.Track refuses a guildmate ("the Death Note is for enemies") and a
--- full list; both are its decision to make, so a refusal is counted as
--- "not sent" and never reported as an error.
function Sync.PushGrudgekeeper()
    local list, GK = DeathNote()
    if type(list) ~= "table" or not GK then return 0 end
    if type(GK.Track) ~= "function" then return 0 end

    -- What is already there, by display name, so we neither duplicate an
    -- entry nor overwrite the note GK already holds.
    local present = {}
    for key in pairs(list) do
        local n = NameFromKey(key, GK)
        if n then present[n:lower()] = key end
    end

    local sent = 0
    for _, rec in pairs((PN.Data and PN.Data.All()) or {}) do
        if type(rec) == "table" and type(rec.name) == "string" and rec.name ~= "" then
            local tracked = PN.Tracking and PN.Tracking.Is(rec.name, rec.realm)
            if tracked and not present[rec.name:lower()] then
                -- GK builds its own key from a name; KeyOf is the only
                -- place that knows the realm spelling it wants.
                local key
                if type(GK.KeyOf) == "function" then
                    local okKey, k = pcall(GK.KeyOf, rec.name, rec.realm)
                    if okKey then key = k end
                end
                if type(key) == "string" and key ~= "" then
                    local okTrack, added = pcall(GK.Track, {
                        key = key, l = rec.level, c = rec.class,
                    })
                    if okTrack and added then
                        if type(rec.note) == "string" and rec.note ~= ""
                           and type(GK.SetDeathNote) == "function" then
                            -- Only the first line: GK's note is one short
                            -- line in a list, not our whole history.
                            local first = rec.note:match("^([^\n]*)") or rec.note
                            pcall(GK.SetDeathNote, key, first)
                        end
                        sent = sent + 1
                    end
                end
            end
        end
    end
    if sent > 0 and type(GK.Changed) == "function" then pcall(GK.Changed) end
    return sent
end

--- Both directions. Returns brought in, sent over, and a reason when it
--- could not run at all.
function Sync.SyncGrudgekeeper()
    if not Settings().importGrudgekeeper then
        return 0, 0, "Grudgekeeper syncing is turned off in guild settings."
    end
    if not Sync.HasGrudgekeeper() then
        return 0, 0, "Grudgekeeper is not installed, or has saved nothing yet."
    end
    local pulled = Sync.PullGrudgekeeper() or 0
    local pushed = Sync.PushGrudgekeeper() or 0
    if PN.Tracking and PN.Tracking.Refresh then pcall(PN.Tracking.Refresh) end
    return pulled, pushed, nil
end
-- ---------------------------------------------------------------------------
-- Startup
-- ---------------------------------------------------------------------------

function Sync.Register()
    if registered then return true end
    if not (C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix) then return false end
    local ok, result = pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX)
    local codes = Enum and Enum.RegisterAddonMessagePrefixResult
    if not ok or result == false or (codes and type(result) == "number"
        and result ~= codes.Success and result ~= codes.DuplicatePrefix) then
        return false
    end
    registered = true

    local frame = CreateFrame("Frame")
    frame:RegisterEvent("CHAT_MSG_ADDON")
    frame:SetScript("OnEvent", function(_, event, ...)
        if event == "CHAT_MSG_ADDON" then
            pcall(OnAddonMessage, ...)
        end
    end)

    -- Injecting a message, for tests that simulate several clients on one
    -- channel. The addon itself always goes through the event handler.
    Sync.__OnMessage = OnAddonMessage

    -- Drop half-assembled messages that never completed.
    local sweeper = CreateFrame("Frame")
    sweeper.t = 0
    sweeper:SetScript("OnUpdate", function(self, elapsed)
        self.t = self.t + elapsed
        if self.t < 30 then return end
        self.t = 0
        local now = time()
        for slot, pending in pairs(incoming) do
            if now - (pending.at or now) > 60 then incoming[slot] = nil end
        end
    end)

    return true
end

return Sync
