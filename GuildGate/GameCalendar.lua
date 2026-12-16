-- GuildGate - the bridge to the game's own calendar.
--
-- Two directions, deliberately asymmetric:
--
--   IN   Events the player already has in the game calendar are READ and
--        shown in Upcoming Events alongside ours. They are never modified
--        and never broadcast: the game already shares guild events with
--        the guild, so re-sending them would duplicate what everyone has.
--
--   OUT  An approved GuildGate event can be PUSHED to the game calendar,
--        which is what makes it visible to guildmates who do not run this
--        addon, and what gives it an in-game reminder.
--
-- WHY EVERYTHING HERE IS GUARDED
--
-- The whole C_Calendar namespace is present in this client's binary (it was
-- checked symbol by symbol before this was written: GetNumDayEvents,
-- GetDayEvent, GetMonthInfo, SetAbsMonth, CreateGuildSignUpEvent and the
-- EventSet* family all exist). But no other addon installed here touches
-- any of it, so none of it is exercised in practice on this server, and a
-- private-server core is free to stub a function out or return a different
-- shape. So every single call goes through pcall and every result is type
-- checked before use. A calendar that is missing, disabled or behaving
-- unexpectedly must leave the rest of the addon working.
--
-- WRITING IS OPT-IN. Creating an event in the game calendar is visible to
-- the whole guild and cannot be undone silently, so it never happens on
-- its own: an officer presses the button. Reading is free and automatic.

local ADDON_NAME, PN = ...
PN.GameCalendar = PN.GameCalendar or {}
local GameCalendar = PN.GameCalendar

--- Is there a calendar here at all?
--- Make sure the calendar is actually usable before we touch it.
---
--- The calendar is a load-on-demand addon. Until Blizzard_Calendar has
--- loaded AND OpenCalendar has run, C_Calendar exists with every function
--- on it, but it holds no data: GetMonthInfo answers nothing, so no date
--- can be resolved and every write fails with "could not read the
--- calendar's date".
---
--- That is exactly what happened in the live client. Available() and
--- CanCreate() both answered true, so the button appeared and looked
--- ready, and then the push quietly failed. Nothing in the addon had ever
--- loaded the calendar.
---
--- Safe to call repeatedly: LoadAddOn is a no-op once loaded, and
--- OpenCalendar only refreshes the month data.
local triedLoad = false
function GameCalendar.Ensure()
    if type(C_Calendar) ~= "table" then
        -- Not even the namespace: try the load once, in case it arrives
        -- with the addon.
        if triedLoad then return false end
    end

    if not triedLoad then
        triedLoad = true
        local load = (C_AddOns and C_AddOns.LoadAddOn) or LoadAddOn
        if type(load) == "function" then
            pcall(load, "Blizzard_Calendar")
        end
    end

    if type(C_Calendar) ~= "table" then return false end

    -- Ask the server for the month. Without this GetMonthInfo returns
    -- nothing on a calendar the player has never opened.
    if type(C_Calendar.OpenCalendar) == "function" then
        pcall(C_Calendar.OpenCalendar)
    end
    return true
end

function GameCalendar.Available()
    if type(C_Calendar) ~= "table" then
        -- One load attempt, then re-check: the namespace appears with the
        -- calendar addon.
        GameCalendar.Ensure()
        if type(C_Calendar) ~= "table" then return false end
    end
    if type(C_Calendar.GetNumDayEvents) ~= "function"
        or type(C_Calendar.GetDayEvent) ~= "function" then
        return false
    end

    -- Functions alone are not enough: without month data no date resolves.
    -- Load the calendar and check we can actually read a month, so this
    -- never again reports "yes" for a calendar that cannot be written to.
    GameCalendar.Ensure()
    if type(C_Calendar.GetMonthInfo) == "function" then
        local ok, a, b = pcall(C_Calendar.GetMonthInfo)
        if not ok then return false end
        local good = (type(a) == "table" and type(a.month) == "number")
            or (type(a) == "number" and type(b) == "number")
        if not good then return false end
    end
    return true
end

--- May we create events in it? Separate from Available: a client can let
--- us read the calendar while the server refuses writes.
function GameCalendar.CanCreate()
    if not GameCalendar.Available() then return false end
    if type(C_Calendar.CreateGuildAnnouncementEvent) ~= "function"
        and type(C_Calendar.CreateGuildSignUpEvent) ~= "function"
        and type(C_Calendar.CreatePlayerEvent) ~= "function" then
        return false
    end
    if type(C_Calendar.CanAddEvent) == "function" then
        local ok, can = pcall(C_Calendar.CanAddEvent)
        if ok and can == false then return false end
    end
    return true
end

-- ---------------------------------------------------------------------------
-- Dates
-- ---------------------------------------------------------------------------

--- The calendar addresses days as (monthOffset, monthDay), not as a date,
--- so a "YYYY-MM-DD" key has to be turned into an offset from the month the
--- calendar is currently showing. That current month is asked for rather
--- than assumed, because the calendar remembers where the player left it.
local function CurrentMonth()
    if type(C_Calendar) ~= "table" then return nil end
    GameCalendar.Ensure()
    if type(C_Calendar.GetMonthInfo) ~= "function" then return nil end

    -- Two shapes in the wild. Retail answers a table {month=, year=};
    -- the older API this client descends from answers plain values
    -- (month, year, numDays, firstWeekday). Only the table was handled,
    -- so on a client of the second kind every date failed to resolve and
    -- nothing could be written to the calendar at all.
    local ok, a, b = pcall(C_Calendar.GetMonthInfo)
    if not ok then return nil end

    if type(a) == "table" then
        local m, y = a.month, a.year
        if type(m) == "number" and type(y) == "number" then return m, y end
        return nil
    end
    if type(a) == "number" and type(b) == "number" then
        return a, b
    end
    return nil
end

--- Months between (fromY,fromM) and (toY,toM). Signed.
local function MonthDelta(fromY, fromM, toY, toM)
    return (toY - fromY) * 12 + (toM - fromM)
end

--- Turn a day key into the (offset, day) pair the calendar wants, or nil
--- if we cannot work out where "now" is.
function GameCalendar.OffsetFor(dayKey)
    if type(dayKey) ~= "string" then return nil end
    local y, m, d = PN.Calendar.SplitKey(dayKey)
    if not y then return nil end
    local curM, curY = CurrentMonth()
    if not curM then return nil end
    return MonthDelta(curY, curM, y, m), d
end

-- ---------------------------------------------------------------------------
-- Reading
-- ---------------------------------------------------------------------------

--- Read one day out of the game calendar.
---
--- Returns a list of plain tables in the same shape the rest of the addon
--- uses, so the Events tab can show them next to our own without caring
--- where they came from.
function GameCalendar.EventsOn(dayKey)
    local out = {}
    if not GameCalendar.Available() then return out end

    local offset, monthDay = GameCalendar.OffsetFor(dayKey)
    if not offset then return out end

    local okN, n = pcall(C_Calendar.GetNumDayEvents, offset, monthDay)
    if not okN or type(n) ~= "number" or n <= 0 then return out end

    for i = 1, n do
        local okE, ev = pcall(C_Calendar.GetDayEvent, offset, monthDay, i)
        if okE and type(ev) == "table" then
            local title = ev.title
            if type(title) == "string" and title ~= "" then
                -- A stable id so the same game event does not appear twice
                -- and a sign-up cannot be attached to the wrong one.
                local id = "game:" .. dayKey .. ":" .. tostring(i) .. ":" .. title
                local hour = (type(ev.startTime) == "table") and ev.startTime.hour or nil
                local minute = (type(ev.startTime) == "table") and ev.startTime.minute or nil
                out[#out + 1] = {
                    id = id,
                    day = dayKey,
                    title = title,
                    body = type(ev.description) == "string" and ev.description or nil,
                    organizer = type(ev.invitedBy) == "string" and ev.invitedBy or
                                (type(ev.creator) == "string" and ev.creator or nil),
                    icon = PN.Calendar.ICONS[1].path,
                    -- Shown as approved because it IS on the calendar: it is
                    -- not a proposal waiting on anybody.
                    response = "approved",
                    signup = false,
                    source = "game",
                    gameHour = hour,
                    gameMinute = minute,
                    mine = false,
                    author = type(ev.invitedBy) == "string" and ev.invitedBy or "",
                    ts = 0,
                }
            end
        end
    end
    return out
end

--- Every game-calendar event from today through `days` ahead.
---
--- The range is walked a day at a time because that is the only shape the
--- API offers; two weeks of lookahead is 14 cheap calls and covers what an
--- "upcoming" list should show.
function GameCalendar.Upcoming(days)
    days = tonumber(days) or 21
    local out = {}
    if not GameCalendar.Available() then return out end

    local today = PN.Calendar.Today()
    local y, m, d = PN.Calendar.SplitKey(today)
    if not y then return out end

    for step = 0, days do
        local okT, stamp = pcall(time, { year = y, month = m, day = d + step, hour = 12 })
        if okT and stamp then
            local t = date("*t", stamp)
            local key = PN.Calendar.DayKey(t.year, t.month, t.day)
            for _, ev in ipairs(GameCalendar.EventsOn(key)) do
                out[#out + 1] = ev
            end
        end
    end
    return out
end

-- ---------------------------------------------------------------------------
-- Writing
-- ---------------------------------------------------------------------------

--- Push one of our approved events into the game calendar.
---
--- Guild sign-up events are used where the event asked for sign-ups, so
--- the game's own roster does the work; otherwise an announcement, which
--- is the lighter of the two and does not pester anyone for an answer.
---
--- Returns true, or false plus a reason fit to show the player.
function GameCalendar.Push(entry)
    if type(entry) ~= "table" then return false, "no event" end
    if (entry.response or "") ~= "approved" then
        return false, "only approved events go on the game calendar"
    end
    if entry.source == "game" then
        return false, "that one is already on the game calendar"
    end
    if not GameCalendar.CanCreate() then
        return false, "this client cannot add calendar events"
    end
    if not (PN.Ranks and PN.Ranks.IsOfficer()) then
        return false, "officers only"
    end

    local offset, monthDay = GameCalendar.OffsetFor(entry.day)
    if not offset then return false, "could not read the calendar's date" end

    -- The calendar edits whichever day it is pointed at, so point it first.
    if type(C_Calendar.SetAbsMonth) == "function" then
        local y, m = PN.Calendar.SplitKey(entry.day)
        if y then pcall(C_Calendar.SetAbsMonth, m, y) end
    end

    local created = false
    if entry.signup and type(C_Calendar.CreateGuildSignUpEvent) == "function" then
        created = pcall(C_Calendar.CreateGuildSignUpEvent)
    end
    if not created and type(C_Calendar.CreateGuildAnnouncementEvent) == "function" then
        created = pcall(C_Calendar.CreateGuildAnnouncementEvent)
    end
    if not created and type(C_Calendar.CreatePlayerEvent) == "function" then
        created = pcall(C_Calendar.CreatePlayerEvent)
    end
    if not created then return false, "the client refused to start an event" end

    -- Fill it in. Each setter is optional on principle: a missing one costs
    -- a field, not the event.
    local function Try(fn, ...)
        if type(fn) ~= "function" then return end
        pcall(fn, ...)
    end
    Try(C_Calendar.EventSetTitle, entry.title)
    if entry.body and entry.body ~= "" then
        Try(C_Calendar.EventSetDescription, entry.body)
    end
    local y, m, d = PN.Calendar.SplitKey(entry.day)
    if y then Try(C_Calendar.EventSetDate, m, d, y) end
    Try(C_Calendar.EventSetTime, tonumber(entry.gameHour) or 19,
        tonumber(entry.gameMinute) or 0)

    local okAdd = false
    if type(C_Calendar.AddEvent) == "function" then
        okAdd = pcall(C_Calendar.AddEvent)
    end
    if not okAdd then
        if type(C_Calendar.CloseEvent) == "function" then
            pcall(C_Calendar.CloseEvent)
        end
        return false, "the client refused to save the event"
    end

    -- Remember that this one is out there, so it is not pushed twice.
    local stored = PN.Calendar.FindStored(entry.id)
    if stored then
        stored.pushedToGame = time()
    end
    return true
end

--- Reconcile one day against the game calendar.
---
--- An event we pushed can be deleted in the game's own calendar UI, which
--- tells us nothing. Without this the addon kept claiming "On the game
--- calendar" forever and refused to push it again, so a deletion there was
--- unrecoverable from here.
---
--- Only events WE pushed are considered, and only on a day the client can
--- actually read: if the day cannot be read we do nothing rather than
--- assume the event is gone. Being wrong in that direction would delete
--- the guild's record of a real event.
---
--- Returns the number of records reconciled.
function GameCalendar.ReconcileDay(dayKey)
    if type(dayKey) ~= "string" or dayKey == "" then return 0 end
    if not GameCalendar.Available() then return 0 end

    local offset, monthDay = GameCalendar.OffsetFor(dayKey)
    if not offset then return 0 end

    -- A day the client cannot read is not a day with no events.
    local okN, n = pcall(C_Calendar.GetNumDayEvents, offset, monthDay)
    if not okN or type(n) ~= "number" then return 0 end

    local titles = {}
    for _, ev in ipairs(GameCalendar.EventsOn(dayKey)) do
        if type(ev.title) == "string" then titles[ev.title] = true end
    end

    local cleared = 0
    for _, entry in ipairs(PN.Calendar.All()) do
        if entry.day == dayKey and entry.source ~= "game" then
            local stored = PN.Calendar.FindStored(entry.id)
            if stored and stored.pushedToGame
                and not titles[tostring(stored.title)] then
                stored.pushedToGame = nil
                cleared = cleared + 1
            end
        end
    end
    return cleared
end

--- Drop OUR OWN proposals whose game-calendar event has been deleted.
---
--- Deleting the event in the game UI is how an officer cancels it, so the
--- addon's copy should go too. Guarded hard, because a false positive
--- deletes guild data:
---   * only events this character authored, so we never delete another
---     officer's record on the strength of our own calendar view;
---   * only events we actually pushed, so an unpushed proposal is never
---     touched;
---   * only on a day the client can read.
--- Returns the number removed.
function GameCalendar.RemoveDeleted(dayKey)
    if type(dayKey) ~= "string" or dayKey == "" then return 0 end
    if not GameCalendar.Available() then return 0 end

    local offset, monthDay = GameCalendar.OffsetFor(dayKey)
    if not offset then return 0 end
    local okN, n = pcall(C_Calendar.GetNumDayEvents, offset, monthDay)
    if not okN or type(n) ~= "number" then return 0 end

    local titles = {}
    for _, ev in ipairs(GameCalendar.EventsOn(dayKey)) do
        if type(ev.title) == "string" then titles[ev.title] = true end
    end

    local doomed = {}
    for _, entry in ipairs(PN.Calendar.All()) do
        if entry.day == dayKey and entry.source ~= "game" and entry.mine then
            local stored = PN.Calendar.FindStored(entry.id)
            if stored and stored.pushedToGame
                and not titles[tostring(stored.title)] then
                doomed[#doomed + 1] = { id = entry.id, title = stored.title }
            end
        end
    end

    local removed = 0
    for _, d in ipairs(doomed) do
        if PN.Calendar.Remove(d.id) then
            removed = removed + 1
            PN.Print("\"" .. tostring(d.title)
                .. "\" was deleted from the game calendar, so it has been "
                .. "removed here too")
        end
    end
    return removed
end

--- Push on approval, quietly.
---
--- Approving IS the officer's deliberate act, so the event going public at
--- that moment is the point rather than a surprise; the manual button
--- stays for events approved before this existed, or where the push failed.
---
--- Every reason this can decline is ordinary (not an officer, client has
--- no calendar API, already pushed), so it reports rather than warns, and
--- never blocks the approval that triggered it.
function GameCalendar.PushOnApproval(entry)
    if type(entry) ~= "table" then return false end
    if (entry.response or "") ~= "approved" then return false end
    if entry.source == "game" then return false end
    if GameCalendar.AlreadyPushed(entry) then return false end
    if not GameCalendar.CanCreate() then return false end
    if not (PN.Ranks and PN.Ranks.IsOfficer()) then return false end

    local ok, result, why = pcall(GameCalendar.Push, entry)
    if ok and result then
        PN.Print("added \"" .. tostring(entry.title)
            .. "\" to the game calendar")
        return true
    end

    -- Say so. This used to fail completely silently, which is how a push
    -- that never worked at all went unnoticed: the approval looked fine
    -- and the event simply was not there. The conditions that mean "not
    -- applicable" were all filtered out above, so reaching here is a real
    -- failure and worth a line.
    PN.Print("could not add \"" .. tostring(entry.title)
        .. "\" to the game calendar"
        .. ((type(why) == "string" and why ~= "") and (": " .. why) or "")
        .. " - the \"Add to game calendar\" button will retry")
    return false
end

--- Has this event already been put on the game calendar by us?
function GameCalendar.AlreadyPushed(entry)
    if type(entry) ~= "table" then return false end
    local stored = PN.Calendar.FindStored(entry.id)
    return (stored and stored.pushedToGame) and true or false
end

return GameCalendar
