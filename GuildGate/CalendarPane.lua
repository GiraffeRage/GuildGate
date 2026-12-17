-- GuildGate - the calendar window.
--
-- A month grid on the left, the chosen day's proposals on the right. The
-- officer controls (a verdict dropdown, Save, and "next pending") only exist
-- when the viewer is an officer; everyone else sees the verdict as text.

local ADDON_NAME, PN = ...
PN.CalendarPane = PN.CalendarPane or {}
local Pane = PN.CalendarPane

local win, BuildRow
local DAY_W, DAY_H = 40, 45
local WEEKDAYS = { "Su", "Mo", "Tu", "We", "Th", "Fr", "Sa" }

local shownYear, shownMonth, chosenDay

--- Days in a month, with February's leap year handled by the calendar
--- itself rather than a rule of our own.
local function DaysIn(y, m)
    local nextM, nextY = m + 1, y
    if nextM > 12 then nextM, nextY = 1, y + 1 end
    local okA, thisStart = pcall(time, { year = y, month = m, day = 1, hour = 12 })
    local okB, nextStart = pcall(time, { year = nextY, month = nextM, day = 1, hour = 12 })
    if okA and okB and thisStart and nextStart then
        return math.floor((nextStart - thisStart) / 86400 + 0.5)
    end
    -- time() refused the date (a year outside what this build can represent).
    -- Fall back to the rule, which is exact for every year the Gregorian
    -- calendar covers.
    local lengths = { 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }
    if m == 2 and ((y % 4 == 0 and y % 100 ~= 0) or y % 400 == 0) then
        return 29
    end
    return lengths[m] or 30
end

Pane.DaysIn = DaysIn

--- Which weekday the 1st falls on, 1 = Sunday, to offset the grid.
local function FirstWeekday(y, m)
    local ok, stamp = pcall(time, { year = y, month = m, day = 1, hour = 12 })
    if ok and stamp then
        local okD, t = pcall(date, "*t", stamp)
        if okD and type(t) == "table" and t.wday then return t.wday end
    end
    -- Zeller's congruence, so the grid still lines up if time() refused.
    local mm, yy = m, y
    if mm < 3 then mm, yy = mm + 12, yy - 1 end
    local K, J = yy % 100, math.floor(yy / 100)
    local h = (1 + math.floor(13 * (mm + 1) / 5) + K
        + math.floor(K / 4) + math.floor(J / 4) + 5 * J) % 7
    return ((h + 6) % 7) + 1          -- Zeller 0=Saturday -> 1=Sunday
end

local function MonthName(m)
    local t = date("*t", time({ year = 2000, month = m, day = 1, hour = 12 }))
    return date("%B", time({ year = 2000, month = m, day = 1, hour = 12 })) or ("Month " .. m)
end

-- ---------------------------------------------------------------------------
-- The day grid
-- ---------------------------------------------------------------------------

local function RefreshGrid()
    if not win then return end

    win.monthLabel:SetText(string.format("%s %d", MonthName(shownMonth), shownYear))

    local counts, answered = {}, {}
    for _, entry in ipairs(PN.Calendar.All()) do
        local y, m, d = PN.Calendar.SplitKey(entry.day)
        if y == shownYear and m == shownMonth then
            counts[d] = (counts[d] or 0) + 1
            if (entry.response or "") ~= "" then
                answered[d] = (answered[d] or 0) + 1
            end
        end
    end

    local today = PN.Calendar.Today()
    local days = DaysIn(shownYear, shownMonth)
    local offset = FirstWeekday(shownYear, shownMonth) - 1

    for i, cell in ipairs(win.cells) do
        local dayNum = i - offset
        if dayNum >= 1 and dayNum <= days then
            local key = PN.Calendar.DayKey(shownYear, shownMonth, dayNum)
            cell.day = key
            cell.label:SetText(tostring(dayNum))
            cell:Show()

            local n = counts[dayNum] or 0
            if n > 0 then
                -- A dot per proposal, up to three, so a busy day reads at a
                -- glance without counting.
                local pending = n - (answered[dayNum] or 0)
                cell.dot:SetText(string.rep("*", math.min(n, 3)))
                cell.dot:SetTextColor(pending > 0 and 1 or 0.45,
                                      pending > 0 and 0.82 or 0.78,
                                      pending > 0 and 0.27 or 0.45)
                cell.dot:Show()
            else
                cell.dot:Hide()
            end

            if key == chosenDay then
                cell.bg:SetColorTexture(0.75, 0.62, 0.35, 0.40)
            elseif key == today then
                cell.bg:SetColorTexture(0.30, 0.45, 0.65, 0.35)
            else
                cell.bg:SetColorTexture(0, 0, 0, (dayNum % 2 == 0) and 0.22 or 0.12)
            end
            cell.label:SetTextColor(unpack(key == chosenDay and PN.Skin.GOLD or PN.Skin.BODY))
        else
            cell.day = nil
            cell:Hide()
        end
    end
end

-- ---------------------------------------------------------------------------
-- The chosen day's proposals
-- ---------------------------------------------------------------------------

local function RefreshDay()
    if not win then return end

    if chosenDay and PN.GameCalendar then
        pcall(PN.GameCalendar.ReconcileDay, chosenDay)
    end
    local events = chosenDay and PN.Calendar.ForDay(chosenDay) or {}
    win.dayLabel:SetText(chosenDay and ("Proposals for " .. chosenDay) or "Pick a day")

    for i = #win.rows + 1, #events do win.rows[i] = BuildRow(i) end
    win.empty:SetShown(#events == 0)
    local officer = PN.Calendar.CanRespond()
    local y = 0
    for i, row in ipairs(win.rows) do
        local entry = events[i]
        if entry then
            PN.Skin.PlaceRow(row, y)
            row.entry = entry
            row.icon:SetTexture(entry.icon or PN.Calendar.ICONS[1].path)
            row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            row.title:SetText(entry.title or "")

            local bits = { "|cff66ccff" .. (entry.author or "?") .. "|r" }
            local label, colour = PN.Calendar.ResponseLabel(entry.response)
            if label then
                bits[#bits + 1] = "|c" .. colour .. label .. "|r"
            else
                bits[#bits + 1] = "|cff9d9d9dawaiting an answer|r"
            end
            if officer and entry.source ~= "game" and entry.response == "approved" then
                local stored = PN.Calendar.FindStored(entry.id)
                bits[#bits+1] = stored and stored.guildEventConfirmed and "|cff40dd40WoW confirmed|r"
                    or PN.GameCalendar.Pending(entry) and "WoW pending" or "|cffffcc55WoW unconfirmed|r"
            end
            row.detail:SetText(table.concat(bits, "   -   "))

            row.clock:Hide()
            row.clockLabel:Hide()
            row.publish:Hide()
            local open = (win.openId == entry.id)
            local titleH = PN.Skin.RowText(row.title, row, 36, 6, 22, open)
            local detailTop = 9 + math.max(14, titleH)
            local h = detailTop + math.max(12, PN.Skin.RowText(row.detail, row, 36, detailTop, 12, open)) + 6
            if open and win.reveal then win.dayList.focusRow = row end
            if open then
                local extra = {}
                if entry.body and entry.body ~= "" then
                    extra[#extra + 1] = entry.body
                end
                if entry.respondedBy and label then
                    extra[#extra + 1] = "|cff9d9d9dAnswered by|r " .. entry.respondedBy
                end
                if officer and entry.source ~= "game" then
                    extra[#extra+1] = "|cffffd100" .. PN.GameCalendar.Status(entry) .. "|r"
                end
                row.more:SetText(table.concat(extra, "\n"))
                row.more:SetShown(#extra > 0)
                if #extra > 0 then h = h + PN.Skin.RowText(row.more, row, 8, h, 10, true) end

                -- A game-calendar event is somebody else's record: it can
                -- be read here but not answered, edited or withdrawn.
                local ours = (entry.source ~= "game")

                -- Officer controls live on the open row only.
                -- Each control row advances h by what it ACTUALLY occupies,
                -- read from the widget, plus one gap. The three heights in
                -- this stack differ (buttons 20, dropdown 24, save 22), and
                -- the old code reserved a flat 52 for a block needing 48
                -- and 24 for a 20px row, so the leftovers showed up as an
                -- uneven gap above Edit and no breathing room under the
                -- body text.
                local GAP = 8
                local function HeightOf(widget, fallback)
                    if widget and widget.GetHeight then
                        local ok, got = pcall(widget.GetHeight, widget)
                        if ok and type(got) == "number" and got > 0 then
                            return got
                        end
                    end
                    return fallback
                end

                -- Space between the body text and the first control row.
                h = h + GAP

                if officer and ours then
                    local approved = entry.response == "approved"
                    local locked = PN.GameCalendar.AlreadyPushed(entry)
                    row.clockLabel:ClearAllPoints()
                    row.clockLabel:SetPoint("TOPLEFT",row,"TOPLEFT",8,-h-4)
                    row.clockLabel:Show()
                    if row.clockID ~= entry.id or locked or row.lastTime ~= PN.GameCalendar.TimeText(entry) then
                        row.clockID = entry.id
                        row.lastTime = PN.GameCalendar.TimeText(entry)
                        row.clock:SetText(row.lastTime)
                    end
                    row.clock:SetEnabled(not locked)
                    row.clock:Show()
                    if approved then
                        row.publish:SetText(PN.GameCalendar.Pending(entry) and "Waiting for WoW"
                            or locked and "WoW confirmed" or "Publish Guild Event")
                        row.publish:SetEnabled(not locked)
                        row.publish:Show()
                    end
                    h = h + 24 + GAP
                    row.approve:SetEnabled(not approved)
                    row.approve:Show(); row.deny:Show()
                    row.approve:ClearAllPoints()
                    row.approve:SetPoint("TOPLEFT", row, "TOPLEFT", 8, -h)
                    row.deny:ClearAllPoints()
                    row.deny:SetPoint("LEFT", row.approve, "RIGHT", 4, 0)
                    h = h + HeightOf(row.approve, 20) + GAP

                    row.verdict:Show()
                    row.save:Show()
                    row.verdict:ClearAllPoints()
                    row.verdict:SetPoint("TOPLEFT", row, "TOPLEFT", 8, -h)
                    -- Centred on the dropdown rather than sharing its top
                    -- edge: the two are different heights, so aligning tops
                    -- left the shorter one riding high beside the taller.
                    row.save:ClearAllPoints()
                    row.save:SetPoint("LEFT", row.verdict, "RIGHT", 6, 0)
                    if row.pickID ~= entry.id or row.savedPick ~= entry.response then
                        row.pick = entry.response or ""
                        row.pickID, row.savedPick = entry.id, entry.response
                    end
                    PN.Skin.DropText(row.verdict, PN.Calendar.ResponseLabel(row.pick) or "Choose a response")
                    h = h + math.max(HeightOf(row.verdict, 24),
                                     HeightOf(row.save, 22)) + GAP
                else
                    row.verdict:Hide(); row.save:Hide()
                    row.approve:Hide(); row.deny:Hide()
                end

                if ours and PN.Calendar.CanRemove(entry) then
                    row.remove:Show()
                    row.edit:Show()
                    row.edit:ClearAllPoints()
                    row.edit:SetPoint("TOPLEFT", row, "TOPLEFT", 8, -h)
                    -- Withdraw was anchored to the ROW's bottom-right while
                    -- Edit hangs off the running height, so the two only
                    -- lined up when the arithmetic above happened to agree.
                    -- Anchor it to Edit instead and they always share a line.
                    row.remove:ClearAllPoints()
                    row.remove:SetPoint("TOPRIGHT", row, "TOPRIGHT", -8, -h)
                    h = h + HeightOf(row.edit, 20) + GAP
                else
                    row.remove:Hide()
                    row.edit:Hide()
                end

                -- The last GAP added above is the row's bottom padding.
                row.arrow:SetText("-")
            else
                row.pickID = nil
                row.more:Hide(); row.verdict:Hide()
                row.save:Hide(); row.remove:Hide()
                row.approve:Hide(); row.deny:Hide(); row.edit:Hide()
                row.arrow:SetText("+")
            end

            row:SetHeight(h)
            y = y + h + 3
            row:Show()
        else
            row.entry = nil
            row:Hide()
        end
    end

    win.dayList:Finish(y)
    win.reveal = nil

    -- Add-an-event controls, only for ranks allowed to propose.
    local canAdd = PN.Calendar.CanPropose() and chosenDay ~= nil
    -- Only the button lives here now; the fields moved to EventForm.
    win.addButton:SetShown(canAdd)
    win.addHint:SetShown(not canAdd)
    -- A form left open on a day that is no longer addable would let the
    -- player fill in something that cannot be filed.
    if not canAdd and PN.EventForm and PN.EventForm.IsShown
        and PN.EventForm.IsShown() then
        PN.EventForm.Hide()
    end
    if not canAdd then
        local cfg = PN.Settings.Get()
        if not chosenDay then
            win.addHint:SetText("Pick a day to add a proposal.")
        elseif (cfg.rankPropose or 99) >= (PN.Ranks and PN.Ranks.OFF or 99) then
            win.addHint:SetText("Proposals are turned off for this guild.")
        else
            win.addHint:SetText("You need to be "
                .. (PN.Ranks and PN.Ranks.NameFor(cfg.rankPropose) or "a higher rank")
                .. " or above to propose an event.")
        end
    end

    -- The officer's queue jumper.
    local pending = PN.Calendar.PendingCount()
    win.nextButton:SetShown(officer and pending > 0)
    if officer then
        win.nextButton:SetText("Next pending (" .. pending .. ")")
    end
end

function Pane.SelectDate(key,id)
    chosenDay = key
    shownYear, shownMonth = PN.Calendar.SplitKey(key)
    if not win then return end
    win.openId, win.reveal = id, id ~= nil
    win.dayScroll:SetVerticalScroll(0)
    Pane.Refresh()
end

function Pane.Refresh()
    if not win then return end
    RefreshGrid()
    RefreshDay()
end

-- ---------------------------------------------------------------------------
-- Building the window
-- ---------------------------------------------------------------------------

local function Review(row, verdict)
    if not row.entry then return end
    if not verdict or verdict == "" then
        PN.Print("Choose a response before saving.")
        return
    end
    local id = row.entry.id
    if verdict == "approved" then
        if row.entry.response == "approved" then
            PN.Print("Already approved. Use Publish Guild Event to retry.")
            return
        end
        if not PN.GameCalendar.SetTime(row.entry,row.clock:GetText()) then
            PN.Print("Enter server time as HH:MM, for example 19:30.")
            return
        end
        row.clock:ClearFocus()
    end
    local ok, why = PN.Calendar.Respond(id, verdict)
    if not ok then PN.Print(why or "Could not save that response.") return end
    PN.Calendar.BroadcastOne(id)
    row.pickID = nil
    if verdict == "approved" and PN.GameCalendar then
        local published, err = pcall(PN.GameCalendar.PushOnApproval, PN.Calendar.FindStored(id))
        if not published then PN.Print("Approved in GuildGate. Game calendar error: " .. tostring(err)) end
    end
    Pane.Refresh()
    PN.GuildTab.RefreshBadge()
    PN.GuildTab.RefreshEvents()
end

function BuildRow(index)
    local row = CreateFrame("Button", nil, win.dayList)
    row:SetHeight(34)

    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    row.bg:SetColorTexture(0, 0, 0, index % 2 == 0 and 0.18 or 0.08)

    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(24, 24)
    row.icon:SetPoint("TOPLEFT", row, "TOPLEFT", 5, -4)

    row.title = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.title:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 8, -1)
    row.title:SetJustifyH("LEFT")

    -- Approve and Deny, as buttons rather than only as entries in the
    -- verdict dropdown. Approving is far and away the most common answer
    -- an officer gives, and burying the one-click case two clicks deep in
    -- a menu is the wrong shape for it. The dropdown keeps the rarer
    -- verdicts (more details, discuss, delayed).
    row.approve = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    row.approve:SetSize(90, 24)
    row.approve:SetText("Approve")
    row.approve:Hide()
    row.approve:SetScript("OnClick", function() Review(row, "approved")
    end)

    row.clockLabel = row:CreateFontString(nil,"OVERLAY","GameFontNormalSmall")
    row.clockLabel:SetText("Server time")
    row.clockLabel:SetTextColor(unpack(PN.Skin.GOLD))
    row.clock = PN.Skin.SearchBox(row,"HH:MM")
    row.clock:SetWidth(54)
    row.clock:SetMaxLetters(5)
    row.clock:SetPoint("LEFT",row.clockLabel,"RIGHT",12,0)
    row.clock:SetScript("OnEnterPressed",function(self) self:ClearFocus() end)
    row.publish = CreateFrame("Button",nil,row,"UIPanelButtonTemplate")
    row.publish:SetSize(165,24)
    row.publish:SetPoint("LEFT",row.clock,"RIGHT",12,0)
    row.publish:SetScript("OnClick",function()
        local entry = row.entry
        if not entry or entry.response ~= "approved" or not PN.Calendar.CanRespond() then return end
        local valid,changed = PN.GameCalendar.SetTime(entry,row.clock:GetText())
        if not valid then
            PN.Print("Enter server time as HH:MM, for example 19:30.")
            return
        end
        row.clock:ClearFocus()
        local stored = PN.Calendar.FindStored(entry.id)
        if changed then stored.guildTimeChanged = true end
        if PN.GameCalendar.PushOnApproval(stored) and stored.guildTimeChanged then
            stored.guildTimeChanged = nil
            stored.revision = (stored.revision or 0) + 1
            PN.Calendar.BroadcastOne(entry.id)
        end
        Pane.Refresh()
        PN.GuildTab.RefreshEvents()
    end)

    row.deny = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    row.deny:SetSize(76, 24)
    row.deny:SetText("Deny")
    row.deny:Hide()
    row.deny:SetScript("OnClick", function() Review(row, "denied")
    end)

    row.edit = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    row.edit:SetSize(72, 24)
    row.edit:SetText("Edit")
    row.edit:Hide()
    row.edit:SetScript("OnClick", function(self)
        local entry = self:GetParent().entry
        if entry and PN.EventForm and PN.EventForm.Edit then
            PN.EventForm.Edit(entry.id)
        end
    end)

    row.detail = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.detail:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 8, -15)
    row.detail:SetPoint("RIGHT", row, "RIGHT", -24, 0)
    row.detail:SetJustifyH("LEFT")
    row.detail:SetTextColor(0.75, 0.75, 0.8)

    row.more = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.more:SetPoint("TOPLEFT", row.icon, "BOTTOMLEFT", 0, -4)
    row.more:SetPoint("RIGHT", row, "RIGHT", -10, 0)
    row.more:SetJustifyH("LEFT")
    row.more:SetJustifyV("TOP")
    row.more:SetWordWrap(true)
    row.more:SetTextColor(0.82, 0.78, 0.70)
    row.more:Hide()

    row.arrow = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.arrow:SetPoint("TOPRIGHT", row, "TOPRIGHT", -6, -4)
    row.arrow:SetTextColor(unpack(PN.Skin.MUTED))
    row.arrow:SetText("+")

    -- Officer controls. Built once, shown only on an open row to an officer.
    local items = { { text = "Choose a response", value = "" } }
    for _, r in ipairs(PN.Calendar.RESPONSES) do
        items[#items + 1] = { text = r.label, value = r.value }
    end
    row.verdict = PN.Skin.Dropdown(row, 196, items, function(value)
        row.pick = value or ""
    end, "Choose a response")
    row.verdict:Hide()

    row.save = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    row.save:SetSize(122, 24)
    row.save:SetText("Save response")
    row.save:Hide()
    row.save:SetScript("OnClick", function() Review(row, row.pick or "")
    end)

    row.remove = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    row.remove:SetSize(92, 24)
    row.remove:SetText("Withdraw")
    row.remove:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -6, 4)
    row.remove:Hide()
    row.remove:SetScript("OnClick", function()
        if not row.entry then return end
        if PN.Calendar.Remove(row.entry.id) then
            win.openId = nil
            Pane.Refresh()
            if PN.GuildTab and PN.GuildTab.RefreshBadge then pcall(PN.GuildTab.RefreshBadge) end
        end
    end)

    row:SetHighlightTexture("Interface\\Buttons\\UI-Listbox-Highlight", "ADD")
    row:SetScript("OnClick", function(self)
        if not self.entry then return end
        win.openId = (win.openId ~= self.entry.id) and self.entry.id or nil
        win.reveal = true
        RefreshDay()
    end)
    return row
end

--- The window, for tests that need to inspect the built frames. Not used
--- by the addon itself; `win` stays file-local for everything else.
function Pane.__Window() return win end

function Pane.Toggle()
    if win and win:IsShown() then win:Hide() return end
    if not win then Pane.Build() end
    PN.Calendar.Sweep()
    if PN.Calendar.CanRespond() then pcall(PN.GameCalendar.Ensure) end
    local pending = PN.Calendar.CanRespond() and PN.Calendar.NextPending()
    if pending then
        shownYear, shownMonth = PN.Calendar.SplitKey(pending.day)
        chosenDay, win.openId, win.reveal = pending.day, pending.id, true
    end
    win:Show()
    Pane.Refresh()
    if PN.Sync.RequestCalendar then PN.Sync.RequestCalendar() end
    if not PN.Settings.Get().guildSyncReceive then
        PN.Print("Receiving guild updates is off. New guild proposals will not appear.")
    end
end

function Pane.Build()
    if win then return win end

    win = PN.Skin.Window("GuildGateCalendar", UIParent, "Guild calendar",
        "Interface\\Icons\\INV_Misc_Note_01")
    win:SetSize(752, 482)
    win:SetFrameStrata("DIALOG")
    win:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    tinsert(UISpecialFrames, "GuildGateCalendar")

    local body = CreateFrame("Frame", nil, win)
    if win.Inset then
        body:SetPoint("TOPLEFT", win.Inset, "TOPLEFT", 6, -6)
        body:SetPoint("BOTTOMRIGHT", win.Inset, "BOTTOMRIGHT", -6, 6)
    else
        body:SetPoint("TOPLEFT", win, "TOPLEFT", 14, -60)
        body:SetPoint("BOTTOMRIGHT", win, "BOTTOMRIGHT", -14, 14)
    end

    -- Left: the month.
    local gridCard = PN.Skin.Card(body, nil)
    gridCard:SetPoint("TOPLEFT", body, "TOPLEFT", 0, 0)
    gridCard:SetPoint("BOTTOM", body, "BOTTOM", 0, 0)
    gridCard:SetWidth(DAY_W * 7 + 24)

    local prev = CreateFrame("Button", nil, gridCard, "UIPanelButtonTemplate")
    prev:SetSize(24, 20); prev:SetText("<")
    prev:SetPoint("TOPLEFT", gridCard, "TOPLEFT", 10, -10)

    win.monthLabel = gridCard:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    win.monthLabel:SetPoint("TOP", gridCard, "TOP", 0, -12)
    win.monthLabel:SetTextColor(unpack(PN.Skin.GOLD))

    local nextB = CreateFrame("Button", nil, gridCard, "UIPanelButtonTemplate")
    nextB:SetSize(24, 20); nextB:SetText(">")
    nextB:SetPoint("TOPRIGHT", gridCard, "TOPRIGHT", -10, -10)

    local SelectDate = Pane.SelectDate
    local function ChangeMonth()
        local _, _, d = PN.Calendar.SplitKey(chosenDay)
        SelectDate(PN.Calendar.DayKey(shownYear, shownMonth, math.min(d or 1, DaysIn(shownYear, shownMonth))))
    end
    win.prevMonth, win.nextMonth = prev, nextB
    prev:SetScript("OnClick", function()
        shownMonth = shownMonth - 1
        if shownMonth < 1 then shownMonth, shownYear = 12, shownYear - 1 end
        ChangeMonth()
    end)
    nextB:SetScript("OnClick", function()
        shownMonth = shownMonth + 1
        if shownMonth > 12 then shownMonth, shownYear = 1, shownYear + 1 end
        ChangeMonth()
    end)

    for i, label in ipairs(WEEKDAYS) do
        local head = gridCard:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        head:SetPoint("TOPLEFT", gridCard, "TOPLEFT",
            12 + (i - 1) * DAY_W, -36)
        head:SetWidth(DAY_W)
        head:SetJustifyH("CENTER")
        head:SetText(label)
        head:SetTextColor(unpack(PN.Skin.MUTED))
    end

    -- Six weeks covers any month whatever weekday it starts on.
    win.cells = {}
    for i = 1, 42 do
        local col, rowN = (i - 1) % 7, math.floor((i - 1) / 7)
        local cell = CreateFrame("Button", nil, gridCard)
        cell:SetSize(DAY_W - 2, DAY_H - 2)
        cell:SetPoint("TOPLEFT", gridCard, "TOPLEFT",
            12 + col * DAY_W, -(52 + rowN * DAY_H))

        cell.bg = cell:CreateTexture(nil, "BACKGROUND")
        cell.bg:SetAllPoints()

        cell.label = cell:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        cell.label:SetPoint("TOPLEFT", cell, "TOPLEFT", 4, -3)

        cell.dot = cell:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        cell.dot:SetPoint("BOTTOM", cell, "BOTTOM", 0, 2)

        cell:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
        cell:SetScript("OnClick", function(self)
            if not self.day then return end
            SelectDate(self.day)
        end)
        win.cells[i] = cell
    end

    -- Right: the chosen day.
    local dayCard = PN.Skin.Card(body, nil)
    dayCard:SetPoint("TOPLEFT", gridCard, "TOPRIGHT", 8, 0)
    dayCard:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, 0)

    local today = CreateFrame("Button", nil, gridCard, "UIPanelButtonTemplate")
    today:SetSize(88, 24)
    today:SetPoint("BOTTOM", gridCard, "BOTTOM", 0, 12)
    today:SetText("Today")
    today:SetScript("OnClick", function() SelectDate(PN.Calendar.Today()) end)
    win.today = today
    win.dayLabel = PN.Skin.CardTitle(dayCard, "Pick a day")
    win.dayLabel:SetWidth(218)
    win.dayLabel:SetJustifyH("LEFT")
    win.dayLabel:SetWordWrap(false)

    win.nextButton = CreateFrame("Button", nil, dayCard, "UIPanelButtonTemplate")
    win.nextButton:SetSize(144, 24)
    win.nextButton:SetPoint("TOPRIGHT", dayCard, "TOPRIGHT", -8, -6)
    win.nextButton:SetText("Next pending")
    win.nextButton:SetScript("OnClick", function()
        local entry = PN.Calendar.NextPending(win.openId)
        if not entry then return end
        local y, m = PN.Calendar.SplitKey(entry.day)
        shownYear, shownMonth = y, m
        chosenDay, win.openId, win.reveal = entry.day, entry.id, true
        Pane.Refresh()
    end)

    win.dayList, win.dayScroll = PN.Skin.ScrollList(dayCard, 40, 52, 8, 24)
    win.empty = dayCard:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    win.empty:SetPoint("CENTER", win.dayScroll, "CENTER", 0, 0)
    win.empty:SetWidth(280)
    win.empty:SetTextColor(unpack(PN.Skin.MUTED))
    win.empty:SetText("No events or proposals for this day.")
    win.rows = {}

    -- Adding a proposal.
    --
    -- One button, not a form. The title row, details box and Propose button
    -- used to live here and ate most of the card: a day could show about
    -- three proposals before running out of room. The form moved into its
    -- own window (EventForm.lua), which is up only while it is being used,
    -- and the space it freed goes to the list above.
    win.addButton = CreateFrame("Button", nil, dayCard, "UIPanelButtonTemplate")
    win.addButton:SetSize(140, 24)
    win.addButton:SetPoint("BOTTOMLEFT", dayCard, "BOTTOMLEFT", 12, 12)
    win.addButton:SetText("Add New Event")
    win.addButton:SetScript("OnClick", function()
        if PN.EventForm and PN.EventForm.Open then PN.EventForm.Open(chosenDay) end
    end)
    win.addButton:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Add New Event")
        GameTooltip:AddLine(chosenDay and ("Propose something for " .. chosenDay)
            or "Pick a day first.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    win.addButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

    win.addHint = dayCard:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    win.addHint:SetPoint("BOTTOMLEFT", dayCard, "BOTTOMLEFT", 12, 16)
    win.addHint:SetPoint("BOTTOMRIGHT", dayCard, "BOTTOMRIGHT", -12, 16)
    win.addHint:SetJustifyH("LEFT")
    win.addHint:SetWordWrap(true)
    win.addHint:SetTextColor(unpack(PN.Skin.MUTED))

    chosenDay = PN.Calendar.Today()
    shownYear, shownMonth = PN.Calendar.SplitKey(chosenDay)

    return win
end


return Pane
