-- GuildGate - the calendar window.
--
-- A month grid on the left, the chosen day's proposals on the right. The
-- officer controls (a verdict dropdown, Save, and "next pending") only exist
-- when the viewer is an officer; everyone else sees the verdict as text.

local ADDON_NAME, PN = ...
PN.CalendarPane = PN.CalendarPane or {}
local Pane = PN.CalendarPane

local win
local DAY_W, DAY_H = 40, 34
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

    -- An event we published can be deleted in the game's own calendar.
    -- Catch up with that before listing the day, so a deletion there is
    -- reflected here instead of leaving a record nothing backs any more.
    -- Guarded: a calendar API that misbehaves must not stop the list.
    if chosenDay and PN.GameCalendar then
        if PN.GameCalendar.RemoveDeleted then
            pcall(PN.GameCalendar.RemoveDeleted, chosenDay)
        end
        if PN.GameCalendar.ReconcileDay then
            pcall(PN.GameCalendar.ReconcileDay, chosenDay)
        end
    end

    local events = chosenDay and PN.Calendar.ForDay(chosenDay) or {}
    win.dayLabel:SetText(chosenDay and ("Proposals for " .. chosenDay) or "Pick a day")

    local officer = PN.Calendar.CanRespond()
    local y = 0
    for i, row in ipairs(win.rows) do
        local entry = events[i]
        if entry then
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
            row.detail:SetText(table.concat(bits, "   -   "))

            local open = (win.openId == entry.id)
            local h = 34
            if open then
                local extra = {}
                if entry.body and entry.body ~= "" then
                    extra[#extra + 1] = entry.body
                end
                if entry.respondedBy and label then
                    extra[#extra + 1] = "|cff9d9d9dAnswered by|r " .. entry.respondedBy
                end
                row.more:SetText(table.concat(extra, "\n"))
                row.more:SetShown(#extra > 0)
                h = h + (#extra > 0 and (row.more:GetStringHeight() or 12) + 6 or 0)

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
                    row.approve:Show(); row.deny:Show()
                    row.approve:ClearAllPoints()
                    row.approve:SetPoint("TOPLEFT", row, "TOPLEFT", 34, -h)
                    row.deny:ClearAllPoints()
                    row.deny:SetPoint("LEFT", row.approve, "RIGHT", 4, 0)
                    h = h + HeightOf(row.approve, 20) + GAP

                    row.verdict:Show()
                    row.save:Show()
                    row.verdict:ClearAllPoints()
                    row.verdict:SetPoint("TOPLEFT", row, "TOPLEFT", 34, -h)
                    -- Centred on the dropdown rather than sharing its top
                    -- edge: the two are different heights, so aligning tops
                    -- left the shorter one riding high beside the taller.
                    row.save:ClearAllPoints()
                    row.save:SetPoint("LEFT", row.verdict, "RIGHT", 6, 0)
                    row.pick = entry.response or ""
                    if row.verdict.SetText then
                        row.verdict:SetText(PN.Calendar.ResponseLabel(row.pick) or "Choose a response")
                    end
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
                    row.edit:SetPoint("TOPLEFT", row, "TOPLEFT", 34, -h)
                    -- Withdraw was anchored to the ROW's bottom-right while
                    -- Edit hangs off the running height, so the two only
                    -- lined up when the arithmetic above happened to agree.
                    -- Anchor it to Edit instead and they always share a line.
                    row.remove:ClearAllPoints()
                    row.remove:SetPoint("RIGHT", row, "RIGHT", -6, 0)
                    row.remove:SetPoint("TOP", row.edit, "TOP", 0, 0)
                    h = h + HeightOf(row.edit, 20) + GAP
                else
                    row.remove:Hide()
                    row.edit:Hide()
                end

                -- The last GAP added above is the row's bottom padding.
                row.arrow:SetText("-")
            else
                row.more:Hide(); row.verdict:Hide()
                row.save:Hide(); row.remove:Hide()
                row.approve:Hide(); row.deny:Hide(); row.edit:Hide()
                row.arrow:SetText("+")
            end

            row:SetHeight(h)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", win.dayList, "TOPLEFT", 0, -y)
            row:SetPoint("TOPRIGHT", win.dayList, "TOPRIGHT", 0, -y)
            y = y + h + 3
            row:Show()
        else
            row.entry = nil
            row:Hide()
        end
    end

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

function Pane.Refresh()
    if not win then return end
    RefreshGrid()
    RefreshDay()
end

-- ---------------------------------------------------------------------------
-- Building the window
-- ---------------------------------------------------------------------------

local function BuildRow(index)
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
    row.approve:SetSize(74, 20)
    row.approve:SetText("Approve")
    row.approve:Hide()
    row.approve:SetScript("OnClick", function(self)
        local parent = self:GetParent()
        local entry = parent.entry
        if not entry then return end

        -- A response picked in the dropdown but not yet saved is still the
        -- officer's answer, so Approve honours it rather than throwing it
        -- away. "Approved" is only the default for an untouched dropdown.
        --
        -- Picking "Denied" and then pressing Approve is contradictory, so
        -- that one case is not silently obeyed: Approve means approve.
        local pick = parent.pick
        local verdict = "approved"
        if type(pick) == "string" and pick ~= "" and pick ~= "denied" then
            verdict = pick
        end

        local ok, why = PN.Calendar.Respond(entry.id, verdict)
        if not ok then PN.Print(why or "could not approve that") return end
        if verdict ~= "approved" then
            PN.Print("saved: " .. (PN.Calendar.ResponseLabel(verdict) or verdict))
        end

        -- An approved event goes on the game calendar too, so guildmates
        -- without the addon see it. Never allowed to break the approval.
        if verdict == "approved" and PN.GameCalendar
            and PN.GameCalendar.PushOnApproval then
            local fresh = PN.Calendar.FindStored(entry.id)
            pcall(PN.GameCalendar.PushOnApproval, fresh or entry)
        end
        PN.Calendar.BroadcastOne(entry.id)
        Pane.Refresh()
        if PN.GuildTab and PN.GuildTab.RefreshBadge then pcall(PN.GuildTab.RefreshBadge) end
        if PN.GuildTab and PN.GuildTab.RefreshEvents then pcall(PN.GuildTab.RefreshEvents) end
    end)

    row.deny = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    row.deny:SetSize(62, 20)
    row.deny:SetText("Deny")
    row.deny:Hide()
    row.deny:SetScript("OnClick", function(self)
        local entry = self:GetParent().entry
        if not entry then return end
        local ok, why = PN.Calendar.Deny(entry.id)
        if not ok then PN.Print(why or "could not deny that") return end
        PN.Calendar.BroadcastOne(entry.id)
        Pane.Refresh()
        if PN.GuildTab and PN.GuildTab.RefreshBadge then pcall(PN.GuildTab.RefreshBadge) end
        if PN.GuildTab and PN.GuildTab.RefreshEvents then pcall(PN.GuildTab.RefreshEvents) end
    end)

    row.edit = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    row.edit:SetSize(56, 20)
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
    row.verdict = PN.Skin.Dropdown(row, 170, items, function(value)
        row.pick = value or ""
    end, "Choose a response")
    row.verdict:Hide()

    row.save = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    row.save:SetSize(104, 22)
    row.save:SetText("Save response")
    row.save:Hide()
    row.save:SetScript("OnClick", function()
        if not row.entry then return end
        local ok, why = PN.Calendar.Respond(row.entry.id, row.pick or "")
        if not ok then PN.Print(why or "could not save that") return end
        PN.Calendar.BroadcastOne(row.entry.id)
        PN.Print("response saved.")

        -- Same rule as the Approve button: approving here publishes too.
        if (row.pick or "") == "approved" and PN.GameCalendar
            and PN.GameCalendar.PushOnApproval then
            local fresh = PN.Calendar.FindStored(row.entry.id)
            pcall(PN.GameCalendar.PushOnApproval, fresh)
        end
        Pane.Refresh()
        if PN.GuildTab and PN.GuildTab.RefreshBadge then pcall(PN.GuildTab.RefreshBadge) end
    end)

    row.remove = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    row.remove:SetSize(70, 20)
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
    Pane.Refresh()
    win:Show()
end

function Pane.Build()
    if win then return win end

    win = PN.Skin.Window("GuildGateCalendar", UIParent, "Guild calendar",
        "Interface\\Icons\\INV_Misc_Note_01")
    win:SetSize(620, 460)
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

    prev:SetScript("OnClick", function()
        shownMonth = shownMonth - 1
        if shownMonth < 1 then shownMonth, shownYear = 12, shownYear - 1 end
        RefreshGrid()
    end)
    nextB:SetScript("OnClick", function()
        shownMonth = shownMonth + 1
        if shownMonth > 12 then shownMonth, shownYear = 1, shownYear + 1 end
        RefreshGrid()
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
            chosenDay = self.day
            win.openId = nil
            Pane.Refresh()
        end)
        win.cells[i] = cell
    end

    -- Right: the chosen day.
    local dayCard = PN.Skin.Card(body, nil)
    dayCard:SetPoint("TOPLEFT", gridCard, "TOPRIGHT", 8, 0)
    dayCard:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, 0)

    win.dayLabel = PN.Skin.CardTitle(dayCard, "Pick a day")

    win.nextButton = CreateFrame("Button", nil, dayCard, "UIPanelButtonTemplate")
    win.nextButton:SetSize(132, 22)
    win.nextButton:SetPoint("TOPRIGHT", dayCard, "TOPRIGHT", -8, -6)
    win.nextButton:SetText("Next pending")
    win.nextButton:SetScript("OnClick", function()
        local entry = PN.Calendar.NextPending(win.openId)
        if not entry then return end
        local y, m = PN.Calendar.SplitKey(entry.day)
        shownYear, shownMonth = y, m
        chosenDay, win.openId = entry.day, entry.id
        Pane.Refresh()
    end)

    win.dayList = CreateFrame("Frame", nil, dayCard)
    win.dayList:SetPoint("TOPLEFT", dayCard, "TOPLEFT", 8, -34)
    -- Clears the Add New Event button and its margin, and nothing else:
    -- the form that used to sit here has its own window now.
    win.dayList:SetPoint("BOTTOMRIGHT", dayCard, "BOTTOMRIGHT", -8, 44)

    win.rows = {}
    -- More rows than before: the form moving out freed the room.
    for i = 1, 14 do win.rows[i] = BuildRow(i) end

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
    win.addHint:SetPoint("RIGHT", dayCard, "RIGHT", -12, 0)
    win.addHint:SetJustifyH("LEFT")
    win.addHint:SetWordWrap(true)
    win.addHint:SetTextColor(unpack(PN.Skin.MUTED))

    local today = date("*t")
    shownYear, shownMonth = today.year, today.month
    chosenDay = PN.Calendar.Today()

    return win
end


return Pane
