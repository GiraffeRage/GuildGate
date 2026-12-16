-- GuildGate - the Upcoming Events pane on the guild page.
--
-- Shows every APPROVED event that has not yet passed, ours and the game
-- calendar's together (Calendar.Upcoming merges them). Clicking one opens
-- it to show the details, the organizers, and -- where the event asked for
-- sign-ups -- the live list of who is attending, with a button to join or
-- withdraw.
--
-- This is a separate card from the Services/Needs list rather than a third
-- mode of it. Those two share a row shape (icon, title, price, details); an
-- event row has to carry a date, an attendee count and its own buttons, and
-- bending the shared row to cover both would have made every row in the
-- addon harder to read.

local ADDON_NAME, PN = ...
PN.EventsPane = PN.EventsPane or {}
local Pane = PN.EventsPane

local ROWS = 9

-- A shut row's height, and a generous guess at an open one.
--
-- These only decide WHERE THE LIST STARTS when a row is open; the refresh
-- loop below measures every row properly as it places it. Over-estimating
-- here costs a little context above the open row, which is harmless;
-- under-estimating would put the open row back off the bottom, which is
-- the bug this exists to prevent. So it guesses high.
-- 44, not 34: the row became a card with a 5px inset top and bottom, so
-- 34 left exactly 24px of usable height for a 26px icon and a detail line
-- under it. The icon was clipped by the card's own bottom edge.
local SHUT_H = 44
local function OpenHeight(entry)
    local h = SHUT_H
    if not entry then return h end
    -- Description, co-organizer and "Approved by" lines.
    if entry.body and entry.body ~= "" then h = h + 44 end
    if entry.coOrganizer and entry.coOrganizer ~= "" then h = h + 14 end
    if entry.respondedBy then h = h + 14 end
    -- Attending list and its button.
    if entry.signup then h = h + 30 + 26 end
    -- The officer's game-calendar button.
    h = h + 26
    -- The edit / withdraw line, when the event is ours to change.
    if entry.source ~= "game" and PN.Calendar and PN.Calendar.CanRemove
        and PN.Calendar.CanRemove(entry) then
        h = h + 26
    end
    return h + 12
end
local view            -- the card, built once
local openId          -- which event is expanded

local function Settings()
    return PN.Settings.Get()
end

--- "2026-12-19" -> "Sat 19 Dec". Shown instead of the raw key because a
--- weekday is what people actually plan around.
local function PrettyDay(key)
    local y, m, d = PN.Calendar.SplitKey(key)
    if not y then return key or "" end
    local ok, stamp = pcall(time, { year = y, month = m, day = d, hour = 12 })
    if not ok or not stamp then return key end
    local okFmt, s = pcall(date, "%a %d %b", stamp)
    if not okFmt or type(s) ~= "string" then return key end
    return s
end

--- How far off it is, in plain words. "Today" and "Tomorrow" are what the
--- reader is scanning for.
local function Nearness(key)
    local todayKey = PN.Calendar.Today()
    if key == todayKey then return "|cff40dd40Today|r" end
    local y, m, d = PN.Calendar.SplitKey(key)
    local ty, tm, td = PN.Calendar.SplitKey(todayKey)
    if not y or not ty then return nil end
    local okA, a = pcall(time, { year = y, month = m, day = d, hour = 12 })
    local okB, b = pcall(time, { year = ty, month = tm, day = td, hour = 12 })
    if not (okA and okB and a and b) then return nil end
    local days = math.floor((a - b) / 86400 + 0.5)
    if days == 1 then return "|cffffd100Tomorrow|r" end
    if days > 1 and days <= 14 then
        return "|cff9d9d9din " .. days .. " days|r"
    end
    return nil
end

-- ---------------------------------------------------------------------------
-- Rows
-- ---------------------------------------------------------------------------

local function BuildRow(parent, index)
    local row = CreateFrame("Button", nil, parent)
    row:SetHeight(SHUT_H)

    -- A dark panel with a thin warm edge, the look this column had
    -- before 3.0. The parchment is the section's ground now, behind
    -- these, so the cards stay dark and read against it.
    --
    -- A backdrop, not a flat texture with four 1px edge strips: the
    -- strips gave hard square corners, and this edge art rounds them
    -- gently.
    local panel = PN.Skin.RowPanel(row, 3)
    if panel then
        row.bg = panel
    else
        -- No backdrop on this client: fall back to the flat card, with
        -- square corners but every other property intact. row.bg must
        -- exist either way -- the tag icons anchor to its lower edge.
        local tex = row:CreateTexture(nil, "BACKGROUND")
        tex:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -1)
        tex:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 3)
        row.bg = tex
    end

    --- Light the card up on hover, and brighter while it is open.
    row.Tint = function(self, hot)
        local p = self.panel
        local open = self.entry and openId == self.entry.id
        if not p or not p.SetBackdropColor then
            if self.bg and self.bg.SetColorTexture then
                if open then
                    self.bg:SetColorTexture(0.16, 0.12, 0.05,
                        hot and 0.88 or 0.84)
                else
                    self.bg:SetColorTexture(0, 0, 0, hot and 0.82 or 0.74)
                end
            end
            return
        end
        if open then
            -- Dark like the others, lifted warm rather than washed
            -- pale: at a 0.16 gold wash the open row read as a GAP
            -- in the list once the closed rows went to 0.74.
            p:SetBackdropColor(0.16, 0.12, 0.05, hot and 0.88 or 0.84)
        else
            p:SetBackdropColor(0, 0, 0, hot and 0.82 or 0.74)
        end
        p:SetBackdropBorderColor(0.75, 0.62, 0.35,
            open and 0.60 or (hot and 0.46 or 0.30))
    end
    row:Tint(false)

    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(26, 26)
    row.icon:SetPoint("TOPLEFT", row, "TOPLEFT", 11, -9)

    row.arrow = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.arrow:SetPoint("TOPRIGHT", row, "TOPRIGHT", -13, -12)
    row.arrow:SetTextColor(unpack(PN.Skin.MUTED))

    row.title = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.title:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 8, -1)
    row.title:SetJustifyH("LEFT")

    row.when = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.when:SetPoint("TOPRIGHT", row, "TOPRIGHT", -29, -10)
    row.when:SetJustifyH("RIGHT")

    row.detail = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.detail:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 8, -15)
    row.detail:SetPoint("RIGHT", row, "RIGHT", -24, 0)
    row.detail:SetJustifyH("LEFT")
    row.detail:SetTextColor(0.75, 0.75, 0.8)

    -- Everything below shows only while the row is open.
    row.more = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.more:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 8, -26)
    row.more:SetPoint("RIGHT", row, "RIGHT", -24, 0)
    row.more:SetJustifyH("LEFT")
    row.more:SetWordWrap(true)
    row.more:SetTextColor(unpack(PN.Skin.BODY))
    row.more:Hide()

    row.roster = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.roster:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 8, -46)
    row.roster:SetPoint("RIGHT", row, "RIGHT", -24, 0)
    row.roster:SetJustifyH("LEFT")
    row.roster:SetWordWrap(true)
    row.roster:SetTextColor(0.72, 0.78, 0.72)
    row.roster:Hide()

    row.signup = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    row.signup:SetSize(140, 22)
    row.signup:Hide()
    row.signup:SetScript("OnClick", function(self)
        local entry = self:GetParent().entry
        if not entry then return end
        local want = not PN.Calendar.AmSignedUp(entry.id)
        local state, why = PN.Calendar.SetSignUp(entry.id, want)
        if state == nil then PN.Print(why or "could not do that") return end
        Pane.Refresh()
    end)

    -- Edit and delete, for the person whose event it is.
    --
    -- Calendar.Edit and Calendar.Remove both exist and both check
    -- permission themselves, but until now the only way to reach them was
    -- the calendar window, navigated to the event's exact day. An event
    -- three weeks out meant paging into next month to fix a typo. The
    -- controls belong where the event is listed.
    row.edit = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    row.edit:SetSize(60, 22)
    row.edit:SetText("Edit")
    row.edit:Hide()
    row.edit:SetScript("OnClick", function(self)
        local entry = self:GetParent().entry
        if not entry then return end
        if PN.EventForm and PN.EventForm.Edit then
            PN.EventForm.Edit(entry.id)
        end
    end)

    -- "Withdraw", the word the calendar window already uses for this.
    row.remove = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    row.remove:SetSize(76, 22)
    row.remove:SetText("Withdraw")
    row.remove:Hide()
    row.remove:SetScript("OnClick", function(self)
        local entry = self:GetParent().entry
        if not entry then return end
        -- Withdrawing cannot be undone and the event is guild-wide, so
        -- unlike the calendar window this asks first. The game's own
        -- dialog, so it looks and behaves like every other confirm.
        if StaticPopup_Show and StaticPopupDialogs then
            StaticPopupDialogs["GUILDGATE_WITHDRAW_EVENT"] = {
                text = "Withdraw \"%s\"?\n\nThis cannot be undone.",
                button1 = YES or "Yes",
                button2 = NO or "No",
                OnAccept = function()
                    if PN.Calendar.Remove(entry.id) then
                        if openId == entry.id then openId = nil end
                        PN.Print("withdrew \"" .. tostring(entry.title) .. "\".")
                        Pane.Refresh()
                        if PN.GuildTab and PN.GuildTab.RefreshBadge then
                            pcall(PN.GuildTab.RefreshBadge)
                        end
                    end
                end,
                timeout = 0,
                whileDead = true,
                hideOnEscape = true,
                preferredIndex = 3,
            }
            StaticPopup_Show("GUILDGATE_WITHDRAW_EVENT", entry.title or "this event")
            return
        end
        -- No dialog available: do it, rather than silently refusing.
        if PN.Calendar.Remove(entry.id) then
            if openId == entry.id then openId = nil end
            Pane.Refresh()
        end
    end)

    -- Pushing an approved event to the game calendar, so guildmates who do
    -- not run this addon still see it. Officer-gated, and deliberately a
    -- button rather than something automatic: it is visible guild-wide and
    -- cannot be taken back quietly.
    row.push = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    row.push:SetSize(150, 22)
    row.push:Hide()
    row.push:SetScript("OnClick", function(self)
        local entry = self:GetParent().entry
        if not entry then return end

        -- The same button does the opposite job on a game event: bring it
        -- IN, rather than send ours out. The game calendar is no longer
        -- folded in wholesale, so this is how one of its events gets onto
        -- the guild page.
        if entry.source == "game" then
            local added, why = PN.Calendar.ImportFromGame(entry)
            if not added then PN.Print(why or "could not add that") return end
            PN.Print("added \"" .. tostring(entry.title)
                .. "\" to the guild's events")
            Pane.Refresh()
            return
        end

        local ok, why = PN.GameCalendar.Push(entry)
        if not ok then PN.Print(why or "could not add that") return end
        PN.Print("added \"" .. tostring(entry.title) .. "\" to the game calendar")
        Pane.Refresh()
    end)

    row:SetScript("OnClick", function(self)
        if not self.entry then return end
        -- A real if, NOT "(openId == id) and nil or id".
        --
        -- That idiom cannot return nil: when the test is true it yields
        -- "true and nil" = nil, which is falsy, so "or id" takes over and
        -- hands back the id again. The card opened and then would not
        -- shut, because every click set openId to the same event.
        if openId == self.entry.id then
            openId = nil
        else
            openId = self.entry.id
        end
        Pane.Refresh()
    end)
    row:SetScript("OnEnter", function(self) self:Tint(true) end)
    row:SetScript("OnLeave", function(self) self:Tint(false) end)

    row:Hide()
    return row
end

-- ---------------------------------------------------------------------------
-- Filling
-- ---------------------------------------------------------------------------

function Pane.Refresh()
    if not view or not view:IsShown() then return end

    local events = PN.Calendar.Upcoming()
    local needle = (view.box and (view.box:GetText() or "") or ""):lower()
    needle = needle:gsub("^%s+", ""):gsub("%s+$", "")
    if needle ~= "" then
        local keep = {}
        for _, e in ipairs(events) do
            local hay = ((e.title or "") .. " " .. (e.organizer or "") .. " "
                .. (e.body or "") .. " " .. (e.author or "")):lower()
            if hay:find(needle, 1, true) then keep[#keep + 1] = e end
        end
        events = keep
    end

    view.summary:SetText(#events == 0 and ""
        or (#events .. (#events == 1 and " event" or " events")))

    view.empty:SetShown(#events == 0)
    if #events == 0 then
        view.empty:SetText(needle ~= ""
            and "Nothing matches that."
            or "No upcoming events.\n\nProposals appear here once an officer approves them.")
    end

    local listH = view.list:GetHeight() or 0

    -- Where to start the list.
    --
    -- Rows that do not fit are dropped off the bottom, and an OPEN row is
    -- much taller than a shut one. Clicking the last visible event there-
    -- fore used to make it vanish outright: it grew, stopped fitting, and
    -- was hidden. There is no scrollbar on this pane, so instead the list
    -- starts far enough down that the open row is always on screen.
    local first = 1
    if openId then
        local openIndex
        for i, e in ipairs(events) do
            if e.id == openId then openIndex = i break end
        end
        if openIndex then
            -- Walk back from the open row, adding the shut rows above it
            -- for as long as they fit, so it keeps as much context as the
            -- space allows rather than jumping to the top of the screen.
            local used = OpenHeight(events[openIndex])
            first = openIndex
            for i = openIndex - 1, 1, -1 do
                local nextUp = SHUT_H + 3
                if used + nextUp > listH then break end
                used = used + nextUp
                first = i
            end
        end
    end

    local y, stop = 0, false
    for slot, row in ipairs(view.rows) do
        local i = first + slot - 1
        local entry = events[i]
        if entry and not stop then
            row.entry = entry
            row.icon:SetTexture(entry.icon or PN.Calendar.ICONS[1].path)
            row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            row.title:SetText(entry.title or "")

            local near = Nearness(entry.day)
            row.when:SetText(PrettyDay(entry.day) .. (near and ("  " .. near) or ""))

            local bits = {}
            if entry.organizer and entry.organizer ~= "" then
                bits[#bits + 1] = "|cff66ccff" .. entry.organizer .. "|r"
            end
            if entry.source == "game" then
                bits[#bits + 1] = "|cff9d9d9dgame calendar|r"
            end
            if entry.signup then
                local n = PN.Calendar.AttendeeCount(entry.id)
                bits[#bits + 1] = "|cffffd100" .. n
                    .. (n == 1 and " signed up" or " signed up") .. "|r"
            end
            row.detail:SetText(table.concat(bits, "   -   "))

            local open = (openId == entry.id)
            -- Paint the card for its state now, so an open one reads as
            -- open without having to hover it.
            if row.Tint then row:Tint(false) end
            local h = SHUT_H
            if open then
                local extra = {}
                if entry.body and entry.body ~= "" then extra[#extra + 1] = entry.body end
                if entry.coOrganizer and entry.coOrganizer ~= "" then
                    extra[#extra + 1] = "|cff9d9d9dWith|r " .. entry.coOrganizer
                end
                if entry.respondedBy then
                    extra[#extra + 1] = "|cff9d9d9dApproved by|r " .. entry.respondedBy
                end
                row.more:SetText(table.concat(extra, "\n"))
                row.more:SetShown(#extra > 0)
                -- row.more hangs at a fixed -32 from the icon and grows
                -- DOWNWARD, so the running height has to start from where
                -- it actually ends, not from a guess.
                local moreH = (#extra > 0 and (row.more:GetStringHeight() or 12) or 0)
                h = h + (#extra > 0 and (moreH + 8) or 4)

                -- The attending list, which is the point of sign-ups.
                if entry.signup then
                    local who = PN.Calendar.Attendees(entry.id)
                    if #who > 0 then
                        local names = {}
                        for _, a in ipairs(who) do names[#names + 1] = a.name end
                        row.roster:SetText("|cff9d9d9dAttending:|r " ..
                            table.concat(names, ", "))
                    else
                        row.roster:SetText("|cff9d9d9dNobody has signed up yet.|r")
                    end
                    row.roster:ClearAllPoints()
                    -- Anchored BELOW the description rather than at a
                    -- computed offset from the icon. The old "-h + 26"
                    -- only cleared row.more while row.more was a single
                    -- line; with a description, a co-organizer and an
                    -- "Approved by" line it landed on top of them.
                    if #extra > 0 then
                        row.roster:SetPoint("TOPLEFT", row.more, "BOTTOMLEFT", 0, -6)
                    else
                        row.roster:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 8, -32)
                    end
                    row.roster:SetPoint("RIGHT", row, "RIGHT", -24, 0)
                    row.roster:Show()
                    h = h + (row.roster:GetStringHeight() or 12) + 8

                    if PN.Calendar.CanSignUp(entry) then
                        local mine = PN.Calendar.AmSignedUp(entry.id)
                        row.signup:SetText(mine and "Withdraw" or "Sign up for event")
                        row.signup:ClearAllPoints()
                        row.signup:SetPoint("TOPLEFT", row, "TOPLEFT", 34, -h)
                        row.signup:Show()
                        h = h + 26
                    else
                        row.signup:Hide()
                    end
                else
                    row.roster:Hide(); row.signup:Hide()
                end

                -- One button, two directions. A game event can be pulled
                -- in by anyone (it is only a copy on their own page); only
                -- an officer can push one of ours out to the whole guild.
                if entry.source == "game" then
                    row.push:SetText("Add to our events")
                    row.push:SetEnabled(true)
                    row.push:ClearAllPoints()
                    row.push:SetPoint("TOPLEFT", row, "TOPLEFT", 34, -h)
                    row.push:Show()
                    h = h + 26
                elseif PN.Ranks and PN.Ranks.IsOfficer()
                    and PN.GameCalendar and PN.GameCalendar.CanCreate() then
                    local done = PN.GameCalendar.AlreadyPushed(entry)
                    row.push:SetText(done and "On the game calendar"
                        or "Add to game calendar")
                    row.push:SetEnabled(not done)
                    row.push:ClearAllPoints()
                    row.push:SetPoint("TOPLEFT", row, "TOPLEFT", 34, -h)
                    row.push:Show()
                    h = h + 26
                else
                    row.push:Hide()
                end

                -- Edit and withdraw, side by side on their own line, for
                -- the organizer, the author, or an officer. CanRemove is
                -- the same check Calendar.Edit and Calendar.Remove make,
                -- so a button is never shown that would be refused.
                -- Never for a game event: that one is not ours to change.
                local mine = entry.source ~= "game"
                    and PN.Calendar.CanRemove(entry)
                if mine then
                    row.edit:ClearAllPoints()
                    row.edit:SetPoint("TOPLEFT", row, "TOPLEFT", 34, -h)
                    row.edit:Show()
                    row.remove:ClearAllPoints()
                    row.remove:SetPoint("LEFT", row.edit, "RIGHT", 6, 0)
                    row.remove:Show()
                    h = h + 26
                else
                    row.edit:Hide()
                    row.remove:Hide()
                end
                row.arrow:SetText("-")
            else
                row.more:Hide(); row.roster:Hide()
                row.signup:Hide(); row.push:Hide()
                row.edit:Hide(); row.remove:Hide()
                row.arrow:SetText("+")
            end

            if listH > 0 and y + h > listH then
                stop = true
                row:Hide()
                row.entry = nil
            else
                row:SetHeight(h)
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", view.list, "TOPLEFT", 0, -y)
                row:SetPoint("TOPRIGHT", view.list, "TOPRIGHT", 0, -y)
                y = y + h + 3
                row:Show()
            end
        else
            row.entry = nil
            row:Hide()
        end
    end
end

-- ---------------------------------------------------------------------------
-- Building
-- ---------------------------------------------------------------------------

--- Build the pane inside `parent`, filling the rectangle it is given.
function Pane.Build(parent, width)
    if view then return view end

    view = PN.Skin.Card(parent, nil)
    -- The section's own ground: real parchment inside the box, with the
    -- event cards as dark panels on top of it.
    PN.Skin.PaperInset(view, 4)
    view:SetWidth(width or 460)

    -- A bar for the title, the filter box and the game-calendar tick to
    -- sit on, so the header reads as a header and not as loose text
    -- scattered over the page.
    view.headerBar = PN.Skin.HeaderBar(view, 54)
    view.titleText = PN.Skin.CardTitle(view, "Upcoming events")

    view.box = PN.Skin.SearchBox(view, "filter by title, organizer or details")
    view.box:SetWidth(240)
    view.box:SetPoint("TOPLEFT", view, "TOPLEFT", 12, -30)
    view.box:SetScript("OnTextChanged", function() Pane.Refresh() end)

    -- Blizzard's own events are off by default: the game calendar carries
    -- dozens of holidays and Call to Arms entries that buried the guild's
    -- handful of real ones. Tick this to see them, then use the button on
    -- one to copy it onto the guild page for good.
    view.gameToggle = CreateFrame("CheckButton", nil, view, "UICheckButtonTemplate")
    view.gameToggle:SetSize(20, 20)
    view.gameToggle:SetPoint("TOPRIGHT", view, "TOPRIGHT", -12, -28)
    view.gameToggle.text = view.gameToggle:CreateFontString(
        nil, "OVERLAY", "GameFontNormalSmall")
    view.gameToggle.text:SetPoint("RIGHT", view.gameToggle, "LEFT", -2, 0)
    view.gameToggle.text:SetText("show game calendar")
    -- On the header bar, which is dark whatever it sits on.
    PN.Skin.BarInk(view.gameToggle.text, PN.Skin.BAR_TEXT)
    view.gameToggle:SetChecked(PN.Settings.Get().showGameCalendar and true or false)
    view.gameToggle:SetScript("OnClick", function(self)
        PN.Settings.Get().showGameCalendar = self:GetChecked() and true or false
        Pane.Refresh()
    end)
    view.gameToggle:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("Show the game calendar")
        GameTooltip:AddLine(
            "Blizzard's own events (holidays, Call to Arms, Darkmoon "
            .. "Faire) alongside the guild's. Open one and press "
            .. "\"Add to our events\" to keep it on the guild page.",
            0.8, 0.8, 0.85, true)
        GameTooltip:Show()
    end)
    view.gameToggle:SetScript("OnLeave", function() GameTooltip:Hide() end)

    view.summary = view:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    view.summary:SetPoint("LEFT", view.box, "RIGHT", 12, 0)
    -- On the header bar, which is dark whatever it sits on.
    PN.Skin.BarInk(view.summary, PN.Skin.BAR_TEXT)

    view.list = CreateFrame("Frame", nil, view)
    view.list:SetPoint("TOPLEFT", view, "TOPLEFT", 10, -58)
    view.list:SetPoint("BOTTOMRIGHT", view, "BOTTOMRIGHT", -10, 10)

    view.empty = view:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    -- Centred in the list, not just centred text near its top. It was
    -- anchored TOP with a width taken from the PANE, so the lines sat high
    -- in an otherwise empty box and their centre was the pane's centre
    -- rather than the list's. Anchoring both edges to the list makes the
    -- width follow the list at any pane size, and CENTER/MIDDLE put the
    -- block in the middle of the space it is explaining.
    view.empty:SetPoint("LEFT", view.list, "LEFT", 12, 0)
    view.empty:SetPoint("RIGHT", view.list, "RIGHT", -12, 0)
    view.empty:SetPoint("CENTER", view.list, "CENTER", 0, 0)
    view.empty:SetJustifyH("CENTER")
    view.empty:SetJustifyV("MIDDLE")
    view.empty:SetTextColor(unpack(
        PN.Skin.OnPaper(view) and PN.Skin.INK_MUTED or PN.Skin.MUTED))
    view.empty:Hide()

    view.rows = {}
    for i = 1, ROWS do view.rows[i] = BuildRow(view.list, i) end

    return view
end

function Pane.Frame() return view end

function Pane.SetShown(shown)
    if not view then return end
    view:SetShown(shown and true or false)
    if shown then Pane.Refresh() end
end

--- The card and its rows, plus which event is open. Tests only,
--- mirroring Search.__Window.
function Pane.__Rows() return (view and view.rows) or {} end
function Pane.__OpenId() return openId end

return Pane
