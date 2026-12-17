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
-- Only an officer's approval or explicit publish click can submit a draft.
-- The GuildGate roster flag is independent of WoW's Guild Event type.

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
local function Disabled()
    local rule = Enum and Enum.GameRule and Enum.GameRule.IngameCalendarDisabled
    if rule and C_GameRules and C_GameRules.IsGameRuleActive then
        local ok, disabled = pcall(C_GameRules.IsGameRuleActive, rule)
        if ok and disabled then return true end
    end
    return false
end

local triedLoad, lastOpen = false, nil
function GameCalendar.Ensure()
    if Disabled() then return false end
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
    local now = time()
    if type(C_Calendar.OpenCalendar) == "function" and (not lastOpen or now - lastOpen >= 10) then
        lastOpen = now
        -- Initialize the base month only if WoW has none. Don't navigate
        -- away from the month the user is looking at.
        if C_Calendar.SetAbsMonth and C_Calendar.GetMonthInfo then
            local ok, current = pcall(C_Calendar.GetMonthInfo,0)
            if not ok or not current or (type(current)=="table" and not current.month) then
                local y,m = PN.Calendar.SplitKey(PN.Calendar.Today())
                if y and m then pcall(C_Calendar.SetAbsMonth,m,y) end
            end
        end
        pcall(C_Calendar.OpenCalendar)
    end
    return true
end

function GameCalendar.Available()
    if Disabled() then return false end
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
        local ok, a, b = pcall(C_Calendar.GetMonthInfo, 0)
        if not ok then return false end
        local good = (type(a) == "table" and type(a.month) == "number")
            or (type(a) == "number" and type(b) == "number")
        if not good then return false end
    end
    return true
end

-- CanAddEvent validates the active draft. It can be false before
-- CreateGuildSignUpEvent, even for the guild leader.
function GameCalendar.CanCreate()
    if Disabled() then return false, "WoW has disabled its calendar." end
    if not GameCalendar.Available() then return false, "Open WoW's calendar, then try again." end
    if type(C_Calendar.CreateGuildSignUpEvent) ~= "function" then
        return false, "This client cannot create a Guild Event."
    end
    if IsInGuild and not IsInGuild() then return false, "You must be in a guild." end
    -- The Communities calendar button has its own visibility flag.
    -- Blizzard_Calendar offers Create Guild Event to guild members and
    -- checks CanAddEvent on the populated Guild Event draft below.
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
    local ok, a, b = pcall(C_Calendar.GetMonthInfo, 0)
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
    if not okN or type(n) ~= "number" or n < 0 then return out, false end
    local complete = true

    for i = 1, n do
        local okE, ev = pcall(C_Calendar.GetDayEvent, offset, monthDay, i)
        if not okE or type(ev) ~= "table" then complete = false end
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
                    calendarType = ev.calendarType,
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
    return out, complete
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

local function Stored(entry)
    return entry and PN.Calendar.FindStored(entry.id)
end

local function StartTime(e)
    return tonumber(e.gameHour) or 19, tonumber(e.gameMinute) or 0
end

function GameCalendar.TimeText(entry)
    return ("%02d:%02d"):format(StartTime(Stored(entry) or entry))
end

function GameCalendar.SetTime(entry, text)
    local h, m = (text or ""):match("^(%d%d?):(%d%d)$")
    h, m = tonumber(h), tonumber(m)
    local e = Stored(entry)
    if not e or not h or not m or h > 23 or m > 59 then return false end
    local changed = false
    if not GameCalendar.AlreadyPushed(e) then
        local oldH,oldM = StartTime(e)
        changed = oldH ~= h or oldM ~= m
        e.gameHour, e.gameMinute = h, m
    end
    return true,changed
end

local function TooLate(e)
    local today = PN.Calendar.Today()
    if e.day ~= today then return e.day < today end
    if C_DateAndTime and C_DateAndTime.GetCurrentCalendarTime then
        local ok, t = pcall(C_DateAndTime.GetCurrentCalendarTime)
        if ok and t and t.hour and t.minute then
            local h, m = StartTime(e)
            return h*60 + m <= t.hour*60 + t.minute
        end
    end
    return false
end

function GameCalendar.Pending(entry)
    local e = Stored(entry)
    return e and e.pushPending and time() - e.pushPending < 15 or false
end

function GameCalendar.AlreadyPushed(entry)
    local e = Stored(entry)
    return (e and e.guildEventConfirmed == true) or GameCalendar.Pending(entry)
end

local pastStart = "Start time has passed. Edit the date or set a later server time."

function GameCalendar.Status(entry)
    local e = Stored(entry)
    if not e then return "" end
    if e.guildEventConfirmed then return "WoW Guild Event confirmed." end
    if GameCalendar.Pending(e) then return "Waiting for WoW to confirm the Guild Event." end
    if TooLate(e) then return pastStart end
    -- Discard the obsolete local preflight error saved by the first 3.15.5 build.
    if e.pushError == "WoW has disabled guild events." or e.pushError == pastStart then
        return "Approved in GuildGate. Check WoW's calendar before publishing."
    end
    if e.pushError then return "WoW Guild Event unconfirmed. " .. e.pushError end
    if e.response == "approved" then return "Approved in GuildGate. WoW Guild Event unconfirmed." end
    return "Approval also requests a WoW Guild Event."
end

-- A player event, an announcement or an unknown type never confirms a guild event.
local function Matches(e, ev)
    if ev.calendarType ~= "GUILD_EVENT" or ev.title ~= e.title then return false end
    local h,m = StartTime(e)
    return (ev.gameHour == nil or ev.gameHour == h) and (ev.gameMinute == nil or ev.gameMinute == m)
end

function GameCalendar.Confirmed(entry)
    local e = Stored(entry) or entry
    local events, complete = GameCalendar.EventsOn(e.day)
    for _, ev in ipairs(events) do
        if Matches(e, ev) then return true, true end
    end
    return false, complete
end

-- WoW has one active draft. Keep errors and delayed confirmations tied to
-- the specific submission, even if the list is rebuilt or an officer edits it.
local active
local function Clear(e)
    e.pushPending = nil
    if active and active.id == e.id then active = nil end
end
local function Confirm(e)
    Clear(e)
    e.guildEventConfirmed, e.pushedToGame, e.pushError = true, time(), nil
end

function GameCalendar.ReconcileDay(day)
    local events, complete
    for _, entry in ipairs(PN.Calendar.ForDay(day)) do
        local e = Stored(entry)
        if e and e.source ~= "game" and e.response == "approved"
            and (e.pushPending or e.pushedToGame or e.pushError or PN.Calendar.CanRespond()) then
            if not events then events,complete = GameCalendar.EventsOn(day) end
            local found = false
            for _, ev in ipairs(events) do
                if Matches(e, ev) then found = true break end
            end
            if found then
                if e.pushPending then PN.Print("WoW Guild Event confirmed: " .. e.title) end
                if not e.guildEventConfirmed then Confirm(e) end
            elseif e.pushPending and time() - e.pushPending >= 15 then
                Clear(e)
                e.pushError = "Check WoW's calendar before trying again."
                PN.Print("WoW did not confirm the Guild Event. " .. e.pushError)
            elseif complete and e.pushedToGame and time() - e.pushedToGame > 60 then
                e.pushedToGame, e.guildEventConfirmed = nil, nil
            end
        end
    end
end

local function Refresh()
    if PN.CalendarPane then pcall(PN.CalendarPane.Refresh) end
    if PN.GuildTab then pcall(PN.GuildTab.RefreshEvents) end
end

local function Check(request)
    if active ~= request then return end
    local e = Stored(request)
    if not e or e.pushPending ~= request.stamp or e.response ~= "approved" then
        active = nil
        return
    end
    GameCalendar.ReconcileDay(e.day)
    Refresh()
end

local listener = CreateFrame("Frame")
for _, event in ipairs({"CALENDAR_NEW_EVENT","CALENDAR_UPDATE_EVENT_LIST","CALENDAR_UPDATE_GUILD_EVENTS",
    "CALENDAR_UPDATE_ERROR","CALENDAR_UPDATE_ERROR_WITH_COUNT","CALENDAR_UPDATE_ERROR_WITH_PLAYER_NAME"}) do
    pcall(listener.RegisterEvent, listener, event)
end
listener:SetScript("OnEvent",function(_,event,reason,arg)
    local request = active
    if not request then return end
    if event:find("CALENDAR_UPDATE_ERROR",1,true) then
        local message = type(reason)=="string" and (_G[reason] or reason) or "Request rejected."
        if arg and type(message)=="string" then
            local ok, formatted = pcall(string.format,message,arg)
            if ok then message = formatted end
        end
        request.error = tostring(message)
        local e = Stored(request)
        if e and e.pushPending == request.stamp then
            Clear(e)
            e.pushError = request.error
            PN.Print("WoW Guild Event error: " .. e.pushError)
            if C_Timer and C_Timer.After then C_Timer.After(0,Refresh) end
        end
    elseif C_Timer and C_Timer.After then
        C_Timer.After(0.2,function() Check(request) end)
    end
end)

local function Submit(e)
    if TooLate(e) then
        if GameCalendar.Confirmed(e) then Confirm(e) return true end
        return false, pastStart
    end
    local ok, why = GameCalendar.CanCreate()
    if not ok then return false, why end
    if active and GameCalendar.Pending(active) then return false, "Wait for the previous Guild Event." end
    local found, complete = GameCalendar.Confirmed(e)
    if found then Confirm(e) return true end
    if not complete then return false, "Open WoW's calendar and check the date before retrying." end
    for _, fn in ipairs({"IsActionPending","IsEventOpen"}) do
        if C_Calendar[fn] and C_Calendar[fn]() then
            return false, "Close any open WoW event and wait for the calendar to finish."
        end
    end
    local y,m,d = PN.Calendar.SplitKey(e.day)
    local hour,minute = StartTime(e)
    local request = {id=e.id, stamp=time()}
    local function call(fn,...)
        local api = C_Calendar[fn]
        if type(api)~="function" then return false, "WoW does not provide " .. fn .. "." end
        local success, result = pcall(api,...)
        if request.error then return false,request.error end
        if not success then return false,fn .. " failed. " .. tostring(result) end
        if result == false then return false, "WoW refused " .. fn .. "." end
        return true
    end
    local function abort(message)
        active = nil
        e.pushPending = nil
        if C_Calendar.CloseEvent then pcall(C_Calendar.CloseEvent) end
        return false,message
    end
    active = request
    local created, err = call("CreateGuildSignUpEvent")
    if not created then active = nil return false, err end
    if C_Calendar.EventGetCalendarType then
        local valid, kind = pcall(C_Calendar.EventGetCalendarType)
        if not valid or kind ~= "GUILD_EVENT" then
            return abort("WoW did not open a Guild Event draft. Nothing was sent.")
        end
    end
    local fields = {{"EventSetDate",m,d,y},{"EventSetTitle",e.title},
        {"EventSetDescription",e.body or ""},{"EventSetTime",hour,minute}}
    if Enum and Enum.CalendarEventType and Enum.CalendarEventType.Other then
        fields[#fields+1] = {"EventSetType", Enum.CalendarEventType.Other}
    end
    for _, field in ipairs(fields) do
        local set, problem = call(unpack(field))
        if not set then return abort(problem) end
    end
    if C_Calendar.CanAddEvent then
        local valid, allowed = pcall(C_Calendar.CanAddEvent)
        if not valid or not allowed then
            return abort("WoW refused the draft. Check server time and guild calendar permissions.")
        end
    end
    e.pushPending, e.pushError = request.stamp,nil
    local sent, problem = call("AddEvent")
    if not sent then return abort(problem) end
    if C_Timer and C_Timer.After then
        C_Timer.After(2,function() Check(request) end)
        C_Timer.After(16,function() Check(request) end)
    end
    return true
end

function GameCalendar.Push(entry)
    local e = Stored(entry)
    if not e or e.source == "game" or e.response ~= "approved" then
        return false,"Select an approved GuildGate event."
    end
    if not PN.Calendar.CanRespond() then return false,"Officers only." end
    if GameCalendar.AlreadyPushed(e) then return false,GameCalendar.Status(e) end
    local ok, sent, why = pcall(Submit,e)
    if not ok then why, sent = tostring(sent), false end
    if not sent then e.pushError = why end
    return sent, why
end

function GameCalendar.PushOnApproval(entry)
    if not entry or GameCalendar.AlreadyPushed(entry) then return false end
    local sent, why = GameCalendar.Push(entry)
    PN.Print(sent and GameCalendar.Status(entry) or "Approved in GuildGate. " .. tostring(why))
    return sent
end

return GameCalendar
