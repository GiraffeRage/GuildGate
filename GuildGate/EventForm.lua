-- GuildGate - the Add New Event form.
--
-- A modal, rather than controls living on the calendar pane. The pane's
-- right-hand card is where the day's proposals are read, and the add
-- controls were eating most of it: a title row, a details box and a button
-- left room for about three events. Moving the form into a window that is
-- only up while it is being used gives that space back.
--
-- The same window serves both adding and editing. An edit is the common
-- follow-up to a proposal coming back as "more details required", and a
-- second near-identical form would be two things to keep in step.

local ADDON_NAME, PN = ...
PN.EventForm = PN.EventForm or {}
local Form = PN.EventForm

local W, H = 476, 506
local win

-- The day the form is filling in, and the event being edited (nil when
-- adding). Kept here rather than on the frame so a stale frame cannot
-- carry a previous event's id into a new proposal.
local formDay, editingID

local function Label(parent, text)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    fs:SetText(text)
    fs:SetTextColor(unpack(PN.Skin.MUTED))
    return fs
end

-- ---------------------------------------------------------------------------
-- Building
-- ---------------------------------------------------------------------------

local function Build()
    local f = PN.Skin.Window("GuildGateEventForm", UIParent, "Add new event",
        "Interface\\AddOns\\GuildGate\\Media\\CalendarIcon64")
    f:SetSize(W, H)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    f:SetFrameStrata("DIALOG")
    f:SetToplevel(true)
    f:Hide()

    -- Draggable, like every other window this addon puts up.
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) self:StartMoving() end)
    f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)

    -- Escape closes it, the way the game's own dialogs behave.
    if type(UISpecialFrames) == "table" then
        tinsert(UISpecialFrames, "GuildGateEventForm")
    end

    local PAD = 16
    local FIELD_W = W - PAD * 2

    -- Which day this is for, stated plainly: the form is reached from a
    -- day on the calendar, and an event filed against the wrong day is the
    -- easiest mistake this window could allow.
    f.dayText = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.dayText:SetPoint("TOPLEFT", f, "TOPLEFT", 64, -32)
    f.dayText:SetTextColor(unpack(PN.Skin.GOLD))
    f.dayBox = PN.Skin.SearchBox(f, "YYYY-MM-DD")
    f.dayBox:SetPoint("LEFT", f.dayText, "RIGHT", 14, 0)
    f.dayBox:SetWidth(112)
    f.dayBox:SetMaxLetters(10)
    f.dayBox:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    f.dayBox:Hide()

    -- Title -----------------------------------------------------------------
    local titleLabel = Label(f, "Title")
    titleLabel:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -56)

    f.titleBox = PN.Skin.SearchBox(f, "what you want to propose")
    f.titleBox:SetPoint("TOPLEFT", titleLabel, "BOTTOMLEFT", 4, -4)
    f.titleBox:SetWidth(FIELD_W - 40)
    -- Stop over-long input at the keyboard rather than silently cropping
    -- it on save. Sync.Clean enforces the same ceiling for anything
    -- arriving from the guild; this is so the player can see the limit.
    if f.titleBox.SetMaxLetters and PN.Sync and PN.Sync.LIMITS then
        f.titleBox:SetMaxLetters(PN.Sync.LIMITS.title)
    end

    -- The icon sits beside the title, where it reads as that event's face.
    f.iconValue = PN.Calendar.ICONS[1].path
    f.iconButton = CreateFrame("Button", nil, f)
    f.iconButton:SetSize(26, 26)
    f.iconButton:SetPoint("LEFT", f.titleBox, "RIGHT", 10, 0)
    f.iconButton.texture = f.iconButton:CreateTexture(nil, "ARTWORK")
    f.iconButton.texture:SetAllPoints()
    f.iconButton.texture:SetTexture(f.iconValue)
    f.iconButton.texture:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    f.iconButton:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")

    -- A grid, not a cycle: cycling hid every other choice behind repeated
    -- clicks and gave no way back.
    local COLS, CELL = 4, 28
    local picker = CreateFrame("Frame", nil, f, "BackdropTemplate")
    picker:SetSize(COLS * CELL + 8,
        math.ceil(#PN.Calendar.ICONS / COLS) * CELL + 8)
    picker:SetPoint("TOPRIGHT", f.iconButton, "BOTTOMRIGHT", 0, -4)
    picker:SetFrameStrata("FULLSCREEN_DIALOG")
    if picker.SetBackdrop then
        picker:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
        })
        picker:SetBackdropColor(0.07, 0.06, 0.05, 0.98)
        picker:SetBackdropBorderColor(unpack(PN.Skin.CARD_EDGE))
    end
    picker:Hide()

    for i, entry in ipairs(PN.Calendar.ICONS) do
        local cell = CreateFrame("Button", nil, picker)
        cell:SetSize(CELL - 4, CELL - 4)
        local col, row = (i - 1) % COLS, math.floor((i - 1) / COLS)
        cell:SetPoint("TOPLEFT", picker, "TOPLEFT", 4 + col * CELL, -(4 + row * CELL))
        local tex = cell:CreateTexture(nil, "ARTWORK")
        tex:SetAllPoints()
        tex:SetTexture(entry.path)
        tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        cell:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
        cell:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(entry.label)
            GameTooltip:Show()
        end)
        cell:SetScript("OnLeave", function() GameTooltip:Hide() end)
        cell:SetScript("OnClick", function()
            f.iconValue = entry.path
            f.iconButton.texture:SetTexture(entry.path)
            picker:Hide()
        end)
    end
    f.iconPicker = picker
    f.iconButton:SetScript("OnClick", function()
        picker:SetShown(not picker:IsShown())
    end)
    f.iconButton:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Choose an icon for this event")
        GameTooltip:Show()
    end)
    f.iconButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- Details ---------------------------------------------------------------
    local detailLabel = Label(f, "Details")
    detailLabel:SetPoint("TOPLEFT", titleLabel, "BOTTOMLEFT", 0, -46)

    f.detailBox, f.detailWell = PN.Skin.DetailBox(f,
        "what it is, when, who it is for", 120)
    f.detailWell:SetPoint("TOPLEFT", detailLabel, "BOTTOMLEFT", 4, -4)
    f.detailWell:SetWidth(FIELD_W - 8 - PN.Skin.SCROLL_GUTTER)
    f.detailBox:SetWidth(math.max(1, f.detailWell:GetWidth() - 12))
    if f.detailBox.SetMaxLetters and PN.Sync and PN.Sync.LIMITS then
        f.detailBox:SetMaxLetters(PN.Sync.LIMITS.body)
    end

    -- Organizer -------------------------------------------------------------
    local orgLabel = Label(f, "Organizer")
    orgLabel:SetPoint("TOPLEFT", f.detailWell, "BOTTOMLEFT", -4, -12)

    f.organizerBox = PN.Skin.SearchBox(f, "who is running it")
    f.organizerBox:SetPoint("TOPLEFT", orgLabel, "BOTTOMLEFT", 4, -4)
    f.organizerBox:SetWidth(FIELD_W - 8)
    if f.organizerBox.SetMaxLetters and PN.Sync and PN.Sync.LIMITS then
        f.organizerBox:SetMaxLetters(PN.Sync.LIMITS.organizer)
    end

    -- Co-organizer ----------------------------------------------------------
    local coLabel = Label(f, "Co-organizer (optional)")
    coLabel:SetPoint("TOPLEFT", orgLabel, "BOTTOMLEFT", 0, -46)

    f.coBox = PN.Skin.SearchBox(f, "anyone helping to run it")
    f.coBox:SetPoint("TOPLEFT", coLabel, "BOTTOMLEFT", 4, -4)
    f.coBox:SetWidth(FIELD_W - 8)
    if f.coBox.SetMaxLetters and PN.Sync and PN.Sync.LIMITS then
        f.coBox:SetMaxLetters(PN.Sync.LIMITS.coOrganizer)
    end

    -- Sign-ups --------------------------------------------------------------
    f.signupCheck = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
    f.signupCheck:SetSize(24, 24)
    f.signupCheck:SetPoint("TOPLEFT", coLabel, "BOTTOMLEFT", 0, -44)
    f.signupCheck.text = f.signupCheck:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.signupCheck.text:SetPoint("LEFT", f.signupCheck, "RIGHT", 4, 0)
    f.signupCheck.text:SetText("Allow sign-ups in GuildGate")
    f.signupCheck:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Allow sign-ups in GuildGate")
        GameTooltip:AddLine(
            "This controls the GuildGate roster. Approval also requests a WoW "
            .. "Guild Event with its own roster, even when this box is off.",
            0.8, 0.8, 0.85, true)
        GameTooltip:Show()
    end)
    f.signupCheck:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- Buttons ---------------------------------------------------------------
    f.submit = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.submit:SetSize(120, 24)
    f.submit:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD, 16)
    f.submit:SetText("Propose")
    f.submit:SetScript("OnClick", function() Form.Submit() end)

    f.cancel = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.cancel:SetSize(90, 24)
    f.cancel:SetPoint("RIGHT", f.submit, "LEFT", -8, 0)
    f.cancel:SetText("Cancel")
    f.cancel:SetScript("OnClick", function() Form.Hide() end)

    -- Why a proposal might be refused, shown in place rather than only in
    -- chat: the player is looking at this window, not at the chat frame.
    f.problem = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.problem:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", PAD, 51)
    f.problem:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD, 51)
    f.problem:SetJustifyH("LEFT")
    f.problem:SetWordWrap(true)
    f.problem:SetTextColor(1, 0.4, 0.4)
    f.problem:SetText("")

    -- Enter in the title row submits; the details box needs Enter for its
    -- own newlines, so it deliberately does not.
    f.titleBox:SetScript("OnEnterPressed", function() Form.Submit() end)
    f.organizerBox:SetScript("OnEnterPressed", function() Form.Submit() end)
    f.coBox:SetScript("OnEnterPressed", function() Form.Submit() end)

    return f
end

-- ---------------------------------------------------------------------------
-- Opening, closing, submitting
-- ---------------------------------------------------------------------------

local function Clear()
    if not win then return end
    win.titleBox:SetText("")
    win.detailBox:SetText("")
    win.organizerBox:SetText("")
    win.coBox:SetText("")
    win.signupCheck:SetChecked(false)
    win.iconValue = PN.Calendar.ICONS[1].path
    win.iconButton.texture:SetTexture(win.iconValue)
    win.iconPicker:Hide()
    win.problem:SetText("")
end

--- Open the form for a new proposal on `day`.
function Form.Open(day)
    if not day or not PN.Calendar.SplitKey(day) then
        PN.Print("pick a day first")
        return
    end
    if not win then win = Build() end
    formDay, editingID = day, nil
    Clear()

    -- The organizer is almost always whoever is proposing it, so it starts
    -- filled in rather than empty.
    local me = PN.MyFullName and PN.MyFullName()
    if me then win.organizerBox:SetText(me) end

    win.dayBox:Hide()
    win.dayText:SetText("For " .. day)
    win.submit:SetText("Propose")
    if win.SetTitle then pcall(win.SetTitle, win, "Add new event")
    elseif win.windowTitle then win.windowTitle:SetText("Add new event") end
    win:Show()
    if win.Raise then win:Raise() end
    win.titleBox:SetFocus()
end

--- Open the form on an event that already exists.
function Form.Edit(id)
    local entry = PN.Calendar.Find(id)
    if not entry then PN.Print("that event is gone") return end
    if not PN.Calendar.CanRemove(entry) then
        PN.Print("that is not yours to edit")
        return
    end
    if not win then win = Build() end
    formDay, editingID = entry.day, id
    Clear()

    win.titleBox:SetText(entry.title or "")
    win.detailBox:SetText(entry.body or "")
    win.organizerBox:SetText(entry.organizer or "")
    win.coBox:SetText(entry.coOrganizer or "")
    win.signupCheck:SetChecked(entry.signup and true or false)
    if entry.icon and entry.icon ~= "" then
        win.iconValue = entry.icon
        win.iconButton.texture:SetTexture(entry.icon)
    end

    local movable = PN.Calendar.CanRespond() and not PN.GameCalendar.AlreadyPushed(entry)
    win.dayText:SetText(movable and "Date (YYYY-MM-DD)" or "For " .. entry.day)
    win.dayBox:SetText(entry.day)
    win.dayBox:SetShown(movable)
    win.submit:SetText("Save")
    if win.SetTitle then pcall(win.SetTitle, win, "Edit event")
    elseif win.windowTitle then win.windowTitle:SetText("Edit event") end
    win:Show()
    if win.Raise then win:Raise() end
    win.titleBox:SetFocus()
end

--- The window, for tests that need to inspect or drive the fields.
--- Not used by the addon itself.
function Form.__Window() return win end

function Form.Hide()
    if win then win:Hide() end
end

function Form.IsShown()
    return win and win:IsShown() or false
end

--- Read the form and file it. Validation failures stay in the window.
function Form.Submit()
    if not win then return end
    win.problem:SetText("")

    local title = win.titleBox:GetText()
    if type(title) ~= "string" or not title:match("%S") then
        win.problem:SetText("Give it a title first.")
        return
    end

    local fields = {
        title = title,
        body = win.detailBox:GetText(),
        icon = win.iconValue,
        organizer = win.organizerBox:GetText(),
        coOrganizer = win.coBox:GetText(),
        signup = win.signupCheck:GetChecked() and true or false,
    }

    local ok, why
    if editingID then
        if win.dayBox:IsShown() and win.dayBox:GetText() ~= formDay then
            local day = win.dayBox:GetText()
            local y,m,d = PN.Calendar.SplitKey(day)
            local current = PN.Calendar.FindStored(editingID)
            if not current or current.day ~= formDay or not PN.Calendar.CanRespond()
                or PN.GameCalendar.AlreadyPushed(current) then
                win.problem:SetText("Reopen this proposal to check its date and status.")
                return
            end
            if not y or not day:match("^%d%d%d%d%-%d%d%-%d%d$") or m<1 or m>12
                or d<1 or d>PN.CalendarPane.DaysIn(y,m) or day<PN.Calendar.Today() then
                win.problem:SetText("Enter today or a later date as YYYY-MM-DD.")
                return
            end
            fields.day = day
        end
        ok, why = PN.Calendar.Edit(editingID, fields)
        if ok then PN.Calendar.BroadcastOne(editingID) end
    else
        local entry
        entry, why = PN.Calendar.Add(formDay, fields.title, fields.icon,
            fields.body, fields)
        ok = entry ~= nil
        if entry and PN.Calendar.BroadcastOne(entry.id) then
            PN.Print("Queued for officer review on " .. entry.day .. ".")
        elseif entry then
            PN.Print("Saved locally. The proposal was not queued for the guild. Check sharing settings.")
        end
    end

    if not ok then
        win.problem:SetText(tostring(why or "could not save that"))
        return
    end

    Form.Hide()
    if fields.day then
        PN.CalendarPane.SelectDate(fields.day, editingID)
    elseif PN.CalendarPane and PN.CalendarPane.Refresh then
        pcall(PN.CalendarPane.Refresh)
    end
    if PN.GuildTab and PN.GuildTab.RefreshBadge then
        pcall(PN.GuildTab.RefreshBadge)
    end
    if PN.GuildTab and PN.GuildTab.RefreshEvents then
        pcall(PN.GuildTab.RefreshEvents)
    end
end

return Form
