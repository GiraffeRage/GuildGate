-- GuildGate - the notes window
--
-- Draggable, resizable, and it remembers both between sessions. Tabs along
-- the top use PanelTopTabButtonTemplate, which is what this client's own
-- profession and bag UIs use, so the window sits beside them without looking
-- foreign.
--
-- Tabs: Note (this player), Guild (what guildmates recorded), Services (only
-- on your own portrait).

local ADDON_NAME, PN = ...

PN.Window = PN.Window or {}
local Window = PN.Window

-- Everything in the tags card except the chip rows themselves: the title,
-- the dropdown, the subtag row and its hint, plus padding. The chip rows are
-- added on top at 23px each. Kept as one constant because the fixed starting
-- height and the height recomputed after a refresh must agree.
-- Height of one stacked tag row: a 20px chip plus the air between them.
local CHIP_GAP = 5
local TAG_ROW_H = 20 + CHIP_GAP

-- Space between one category's column and the next.
local COL_GAP = 10

-- Everything in the tags card except the chip rows: the title, the dropdown,
-- the subtag row and its hint, plus padding. Trimmed from 115 once the chips
-- stopped wrapping, since the strip no longer needs slack for a second row.
local TAG_CARD_BASE = 100

-- InputBoxTemplate's border is drawn outside the frame, so an edit box needs
-- this much offset to sit flush with a dropdown anchored at the same x.
local EDIT_INSET = 6
-- One width for the tag dropdown and the subtag box, so the column reads
-- as a column.
local CONTROL_W = 180

local MIN_W, MIN_H = 540, 500
local MAX_W, MAX_H = 1000, 800

local frame, tabs, panes
local current = { name = nil, realm = nil, hostile = false }

local function Settings()
    return PN.Settings.Get()
end

-- ---------------------------------------------------------------------------
-- Shared look
-- ---------------------------------------------------------------------------

local Skin = PN.Skin

-- Watermarks: a faint illustration inside each card, which is what gives the
-- Professions panel its depth. Icons the client is certain to have.
local MARK_NOTE   = "Interface\\Icons\\INV_Misc_Note_01"
local MARK_TAGS   = "Interface\\Icons\\INV_Misc_Book_09"
local MARK_GUILD  = "Interface\\Icons\\INV_Shirt_GuildTabard_01"
local ADDON_ICON  = "Interface\\AddOns\\GuildGate\\Media\\Icon64"

local function Label(parent, text, size, template)
    local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontNormal")
    fs:SetText(text or "")
    if size then
        local f, _, flags = fs:GetFont()
        fs:SetFont(f, size, flags)
    end
    return fs
end

-- A multi-line edit box inside a scroll frame. ScrollingEditBoxTemplate is
-- only declared in XML on this client, so this is built the classic way.
local function MakeTextArea(parent)
    local scroll = CreateFrame("ScrollFrame", nil, parent)

    local edit = CreateFrame("EditBox", nil, scroll)
    edit:SetMultiLine(true)
    edit:SetAutoFocus(false)
    edit:SetFontObject("ChatFontNormal")
    -- Ink on parchment: no drop shadow. ChatFontNormal's shadow is built for
    -- pale text on the dark world and smears dark text on a pale sheet.
    local okFont = pcall(edit.SetFont, edit, "Fonts\\FRIZQT__.TTF", 13, "")
    if not okFont then
        local file, size = edit:GetFont()
        if file and size then pcall(edit.SetFont, edit, file, size, "") end
    end
    edit:SetShadowOffset(0, 0)
    edit:SetShadowColor(0, 0, 0, 0)
    edit:SetWidth(100)    -- replaced on layout
    -- A multiline EditBox grows to its text. The well accepts clicks below the text.
    edit:EnableMouse(true)
    edit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    -- Keep the caret in view while typing past the bottom.
    edit:SetScript("OnCursorChanged", function(self, _, cursorY, _, cursorHeight)
        local sf = self:GetParent()
        local offset = sf:GetVerticalScroll()
        local height = sf:GetHeight()
        cursorY = -cursorY
        if cursorY < offset then
            sf:SetVerticalScroll(cursorY)
        elseif cursorY + cursorHeight > offset + height then
            sf:SetVerticalScroll(math.max(0, cursorY + cursorHeight - height))
        end
    end)

    -- Cap it like every other field. Without this the box accepted any
    -- length, and a long note became dozens of guild addon messages.
    if edit.SetMaxLetters and PN.Sync and PN.Sync.LIMITS then
        edit:SetMaxLetters(PN.Sync.LIMITS.note or 1000)
    end

    scroll:SetScrollChild(edit)
    Skin.GoldBar(scroll, edit)
    scroll.edit = edit

    -- Clicking the sheet anywhere starts writing. Without this only the
    -- EditBox's own rectangle responds, so a click on the empty part of the
    -- parchment lands on a plain frame and nothing happens.
    scroll:EnableMouse(true)
    scroll:SetScript("OnMouseDown", function(self)
        local e = self.edit
        if not e then return end
        -- Only clicks that missed the box itself reach here; a click on the
        -- text is handled by the EditBox and places the caret there.
        e:SetFocus()
        e:SetCursorPosition(#e:GetText())
    end)
    if parent and parent.EnableMouse then
        parent:EnableMouse(true)
        parent:SetScript("OnMouseDown", function()
            edit:SetFocus()
            edit:SetCursorPosition(#edit:GetText())
        end)
    end

    return scroll
end

-- ---------------------------------------------------------------------------
-- Note tab
-- ---------------------------------------------------------------------------

local function BuildNotePane(parent)
    local pane = CreateFrame("Frame", nil, parent)
    pane:SetAllPoints()

    -- Card 1: who they are. Portrait, name, and what we know about them.
    local who = Skin.Card(pane, MARK_GUILD)
    who:SetPoint("TOPLEFT", pane, "TOPLEFT", 0, 0)
    who:SetPoint("TOPRIGHT", pane, "TOPRIGHT", 0, 0)
    -- 76, not 62: the details line gained a second row for "last seen
    -- in ...", and at 62 that row was drawn outside the card.
    who:SetHeight(76)
    pane.whoCard = who

    -- Their face: race icon, else class crest. See Portrait.lua for why a
    -- real portrait cannot be stored.
    -- 52, not 40: the section is 76px tall and the ring overhangs the
    -- face by 17% a side, so 52 fills the height (52 + 2*8.8 = 70) and
    -- 56 would push the ring past the card's own inset.
    pane.portrait = PN.Portrait.Create(who, 52)
    -- Anchored by the TOP, not the vertical centre: the name beside it is
    -- lined up with the top of the face, so both need the same fixed
    -- line to hang from.
    pane.portrait:SetPoint("TOPLEFT", who, "TOPLEFT", 13, -12)

    -- The tracking eye, above the name: open and "Tracking", or shut and
    -- "Not Tracking". Clicking it is the same switch as the right-click
    -- menu item and the Track tag -- all three go through PN.Tracking, so
    -- they can never disagree.
    pane.eye = CreateFrame("Button", nil, who)
    pane.eye:SetSize(14, 14)
    -- Placed after the name is built, below it: see the SetPoint further
    -- down. Anchoring here would be against a frame that does not exist
    -- yet.
    pane.eye.art = pane.eye:CreateTexture(nil, "ARTWORK")
    pane.eye.art:SetAllPoints()
    pane.eye:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")

    pane.eyeText = Label(who, "", 10)
    pane.eyeText:SetPoint("LEFT", pane.eye, "RIGHT", 4, 0)

    pane.eye:SetScript("OnClick", function()
        if not (current.name and PN.Tracking) then return end
        PN.Tracking.Toggle(current.name, current.realm, current.hostile)
        Window.RefreshTracking()
        Window.RefreshRemove()
    end)
    pane.eye:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        local on = current.name and PN.Tracking
            and PN.Tracking.Is(current.name, current.realm)
        GameTooltip:AddLine(on and "Tracking" or "Not tracking")
        GameTooltip:AddLine(on
            and "You are alerted when this player is seen. Click to stop."
            or  "Click to be alerted when this player is seen.",
            1, 1, 1, true)
        GameTooltip:Show()
    end)
    pane.eye:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- The name sits level with the top of the portrait. It used to hang
    -- below the eye, which pushed the whole block down the card and left
    -- the name floating halfway down the face beside it.
    pane.header = Label(who, "", 15, "GameFontNormalLarge")
    pane.header:SetPoint("TOPLEFT", pane.portrait, "TOPRIGHT", 10, 2)
    pane.header:SetPoint("TOPRIGHT", who, "TOPRIGHT", -120, -10)
    pane.header:SetJustifyH("LEFT")
    pane.header:SetWordWrap(false)
    pane.header:SetTextColor(unpack(Skin.HEADING))

    -- The tracking toggle sits in the section's own top-right corner,
    -- clear of the name and the detail line. It was under the name, where
    -- it pushed the details down and read as part of them rather than as
    -- a control. Anchored to the header row, so it keeps its place
    -- whatever length the name is.
    pane.eye:SetPoint("TOPRIGHT", who, "TOPRIGHT", -12, -10)

    -- The label now hangs to the LEFT of the eye, since the eye is at the
    -- right edge; right-justified so the two stay together as one unit.
    pane.eyeText:ClearAllPoints()
    pane.eyeText:SetPoint("RIGHT", pane.eye, "LEFT", -4, 0)
    pane.eyeText:SetJustifyH("RIGHT")

    pane.sub = Label(who, "", 11)
    pane.sub:SetTextColor(unpack(Skin.MUTED))
    -- Under the NAME, not the eye: the eye has moved to the right edge.
    pane.sub:SetPoint("TOPLEFT", pane.header, "BOTTOMLEFT", 0, -3)
    pane.sub:SetPoint("TOPRIGHT", pane.header, "BOTTOMRIGHT", 108, -3)
    pane.sub:SetJustifyH("LEFT")
    -- Two lines now: the details run, then "last seen in ..." under it.
    pane.sub:SetJustifyV("TOP")
    pane.sub:SetWordWrap(true)

    -- Card 2: tags, and the boxes for adding them.
    local tagCard = Skin.Card(pane, MARK_TAGS)
    tagCard:SetPoint("TOPLEFT", who, "BOTTOMLEFT", 0, -8)
    tagCard:SetPoint("TOPRIGHT", who, "BOTTOMRIGHT", 0, -8)
    tagCard:SetHeight(TAG_CARD_BASE + TAG_ROW_H)
    pane.tagCard = tagCard
    Skin.CardTitle(tagCard, "Tags")

    pane.tagScroll = CreateFrame("ScrollFrame", nil, tagCard)
    pane.tagScroll:SetPoint("TOPLEFT", tagCard, "TOPLEFT", 12, -28)
    pane.tagScroll:SetPoint("TOPRIGHT", tagCard, "TOPRIGHT", -30, -28)
    pane.tagScroll:SetHeight(22)
    pane.tagHolder = CreateFrame("Frame", nil, pane.tagScroll)
    pane.tagHolder:SetSize(math.max(1, pane.tagScroll:GetWidth()), 22)
    pane.tagScroll:SetScrollChild(pane.tagHolder)
    Skin.GoldBar(pane.tagScroll, pane.tagHolder)
    pane.tagButtons = {}

    -- Picking a tag: a dropdown of everything that applies to this player,
    -- with "Custom Tag" as the second entry. Choosing it reveals the text
    -- box; any other choice hides it again, so the row stays uncluttered.
    pane.tagPick = PN.Skin.Dropdown(tagCard, CONTROL_W, { { text = "Choose a tag...", value = nil } },
        function(value)
            local custom = (value == PN.CUSTOM_TAG)
            pane.tagBox:SetShown(custom)
            pane.addTag:SetShown(custom)
            if custom then
                pane.tagBox:SetText("")
                pane.tagBox:SetFocus()
            elseif value then
                Window.ApplyTag(value)
            end
        end, "Choose a tag...")
    pane.tagPick:SetPoint("TOPLEFT", pane.tagScroll, "BOTTOMLEFT", 0, -8)

    -- Only shown once Custom Tag is picked.
    pane.tagBox = PN.Skin.SearchBox(tagCard, "your own words")
    -- Tags travel to the guild, so cap them where the wire caps them.
    if pane.tagBox.SetMaxLetters and PN.Sync and PN.Sync.LIMITS then
        pane.tagBox:SetMaxLetters(PN.Sync.LIMITS.keyword or 32)
    end
    pane.tagBox:SetWidth(150)
    pane.tagBox:SetPoint("LEFT", pane.tagPick, "RIGHT", 10 + EDIT_INSET, 0)
    pane.tagBox:Hide()

    pane.addTag = CreateFrame("Button", nil, tagCard, "UIPanelButtonTemplate")
    pane.addTag:SetSize(56, 22)
    pane.addTag:SetPoint("LEFT", pane.tagBox, "RIGHT", 6, 0)
    pane.addTag:SetText("Add")
    pane.addTag:Hide()

    pane.subBox = PN.Skin.SearchBox(tagCard, "new subtag")
    if pane.subBox.SetMaxLetters and PN.Sync and PN.Sync.LIMITS then
        pane.subBox:SetMaxLetters(PN.Sync.LIMITS.keyword or 32)
    end
    -- Narrower by the border inset on each side, so the box's visible edges
    -- line up with the dropdown's rather than its frame's.
    pane.subBox:SetWidth(CONTROL_W - EDIT_INSET * 2)
    pane.subBox:SetPoint("TOPLEFT", pane.tagPick, "BOTTOMLEFT", EDIT_INSET, -10)

    pane.addSub = CreateFrame("Button", nil, tagCard, "UIPanelButtonTemplate")
    pane.addSub:SetSize(86, 22)
    pane.addSub:SetPoint("LEFT", pane.subBox, "RIGHT", 8, 0)
    pane.addSub:SetText("Add subtag")

    pane.subHint = Label(tagCard, "select a tag above first", 10)
    pane.subHint:SetTextColor(unpack(Skin.MUTED))
    pane.subHint:SetPoint("LEFT", pane.addSub, "RIGHT", 10, 0)
    pane.subHint:SetPoint("RIGHT", tagCard, "RIGHT", -10, 0)
    pane.subHint:SetJustifyH("LEFT")
    pane.subHint:SetWordWrap(false)

    -- Card 3: the note. Fills whatever height is left.
    local noteCard = Skin.Card(pane, MARK_NOTE)
    noteCard:SetPoint("TOPLEFT", tagCard, "BOTTOMLEFT", 0, -8)
    noteCard:SetPoint("TOPRIGHT", tagCard, "BOTTOMRIGHT", 0, -8)
    noteCard:SetPoint("BOTTOM", pane, "BOTTOM", 0, 0)
    pane.noteCard = noteCard
    Skin.CardTitle(noteCard, "Note")

    -- A sheet of parchment to write on, like a letter from the mailbox.
    local well = Skin.Parchment(noteCard)
    well:SetPoint("TOPLEFT", noteCard, "TOPLEFT", 11, -28)
    well:SetPoint("BOTTOMRIGHT", noteCard, "BOTTOMRIGHT", -11, 10)
    pane.noteWell = well

    pane.scroll = MakeTextArea(well)
    pane.scroll:SetPoint("TOPLEFT", well, "TOPLEFT", 10, -8)
    pane.scroll:SetPoint("BOTTOMRIGHT", well, "BOTTOMRIGHT", -26, 8)

    -- Ink, not the default pale UI text: on parchment light text is unreadable.
    pane.scroll.edit:SetTextColor(unpack(Skin.INK))

    return pane
end

local function SelectedTag(pane)
    return pane.selectedTag
end

local function RefreshTagStrip(pane)
    for _, b in ipairs(pane.tagButtons) do b:Hide() end

    local tagNames = PN.Data.TagList(current.name, current.realm)

    -- Group by category, keeping the order tags were listed in. Tags that
    -- share a category stack in one column; each new category starts a
    -- column of its own, so related tags read together.
    local order, byCat = {}, {}
    for _, tagName in ipairs(tagNames) do
        local cat = PN.Tags.CategoryOf and PN.Tags.CategoryOf(tagName) or "Custom"
        if not byCat[cat] then
            byCat[cat] = {}
            order[#order + 1] = cat
        end
        local bucket = byCat[cat]
        bucket[#bucket + 1] = tagName
    end

    -- Where each tag lands, worked out before any chip is placed.
    local slot = {}
    for col, cat in ipairs(order) do
        for depth, tagName in ipairs(byCat[cat]) do
            slot[tagName] = { col = col, depth = depth }
        end
    end

    local colWidth, rowsUsed = {}, 0
    for i, tagName in ipairs(tagNames) do
        local b = pane.tagButtons[i]
        if not b then
            b = CreateFrame("Button", nil, pane.tagHolder)
            b:SetHeight(20)
            b.bg = b:CreateTexture(nil, "BACKGROUND")
            b.bg:SetAllPoints()
            Skin.ChipFace(b.bg, Skin.CHIP_BODY)
            -- A thin edge in the tag's own colour, so a chip reads as an
            -- object on the card rather than a smear of colour behind text.
            b.edge = b:CreateTexture(nil, "BORDER")
            b.edge:SetPoint("TOPLEFT", b, "TOPLEFT", -1, 1)
            b.edge:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 1, -1)
            Skin.ChipFace(b.edge, Skin.CHIP_EDGE)
            b.icon = b:CreateTexture(nil, "ARTWORK")
            b.icon:SetSize(14, 14)
            b.icon:SetPoint("LEFT", b, "LEFT", 3, 0)
            b.text = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            b.text:SetPoint("LEFT", b.icon, "RIGHT", 3, 0)
            pane.tagButtons[i] = b
        end

        local color = PN.Tags.Color(tagName)
        b.icon:SetTexture(PN.Tags.IconPath(tagName))
        b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        b.text:SetText(tagName)
        b.text:SetTextColor(color.r, color.g, color.b)
        b.text:SetWidth(0)
        b.text:SetWordWrap(false)
        local chipW = math.min(b.text:GetStringWidth() + 26, math.max(44, pane.tagScroll:GetWidth() - 4))
        b.text:SetWidth(chipW - 26)
        b:SetWidth(chipW)
        -- Remember the widest chip in each column so the next column can
        -- start clear of it. Placement happens in a second pass below.
        local at = slot[tagName] or { col = 1, depth = i }
        colWidth[at.col] = math.max(colWidth[at.col] or 0, chipW)
        rowsUsed = math.max(rowsUsed, at.depth)
        b.pnSlot = at

        local selected = (pane.selectedTag == tagName)
        b.bg:SetVertexColor(color.r * 0.30, color.g * 0.30, color.b * 0.30,
            selected and 0.95 or 0.65)
        b.edge:SetVertexColor(color.r, color.g, color.b, selected and 0.90 or 0.45)

        b.tagName = tagName
        b:SetScript("OnClick", function(self, button)
            if button == "RightButton" then
                PN.Data.RemoveTag(current.name, current.realm, self.tagName)
                if pane.selectedTag == self.tagName then pane.selectedTag = nil end
                RefreshTagStrip(pane)
                Window.RefreshTagChoices(pane)
                if PN.Plate then PN.Plate.Update() end
                return
            end
            if pane.selectedTag == self.tagName then
                pane.selectedTag = nil
            else
                pane.selectedTag = self.tagName
            end
            RefreshTagStrip(pane)
        end)
        b:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(self.tagName, color.r, color.g, color.b)
            local subs = PN.Data.SubtagList(current.name, current.realm, self.tagName)
            if #subs > 0 then
                GameTooltip:AddLine("Subtags: " .. table.concat(subs, ", "), 0.7, 0.7, 0.75, true)
            end
            GameTooltip:AddLine("Click to select, right-click to remove.", 0.5, 0.5, 0.55)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        b:Show()
    end

    -- One row per tag now, so `row` is already the count. Grow the strip and
    -- the card with it, so a long tag list never covers the boxes below.
    -- Place the chips now that each column's width is known: a column's x
    -- depends on every chip measured in the columns before it, so this
    -- cannot happen in the same pass that sets their text.
    pane.tagHolder:SetWidth(math.max(1, pane.tagScroll:GetWidth()))
    local avail = pane.tagHolder:GetWidth() or 0
    if avail < 40 then
        avail = (pane.tagCard and (pane.tagCard:GetWidth() - 24)) or 0
    end
    local colX, colBand, running, band, bandRows = {}, {}, 0, 0, 0
    for col = 1, #order do
        local w = colWidth[col] or 0
        -- A column that would run past the card starts a new band below the
        -- tallest column of the one before it.
        if avail >= 40 and running > 0 and (running + w) > avail then
            running, band = 0, band + bandRows
            bandRows = 0
        end
        colX[col], colBand[col] = running, band
        bandRows = math.max(bandRows, #byCat[order[col]])
        running = running + w + COL_GAP
    end
    for _, b in ipairs(pane.tagButtons) do
        if b:IsShown() and b.pnSlot then
            local at = b.pnSlot
            b:ClearAllPoints()
            local depth = (colBand[at.col] or 0) + at.depth
            b:SetPoint("TOPLEFT", pane.tagHolder, "TOPLEFT",
                colX[at.col] or 0, -(depth - 1) * TAG_ROW_H)
            b.pnDepth = depth
        end
    end

    local deepest = rowsUsed
    for _, b in ipairs(pane.tagButtons) do
        if b:IsShown() and b.pnDepth then deepest = math.max(deepest, b.pnDepth) end
    end
    local rows = math.max(1, deepest)
    pane.tagHolder:SetHeight(rows * TAG_ROW_H)
    local visible = math.min(rows, math.max(1, math.floor((pane:GetHeight() - TAG_CARD_BASE - pane.whoCard:GetHeight() - 109) / TAG_ROW_H)))
    pane.tagScroll:SetHeight(visible * TAG_ROW_H)
    pane.tagScroll.SyncGoldBar()
    if pane.tagCard then
        pane.tagCard:SetHeight(TAG_CARD_BASE + visible * TAG_ROW_H)
    end

    if #tagNames == 0 then
        if not pane.noTags then
            pane.noTags = Label(pane.tagHolder, "No tags yet.", 11)
            pane.noTags:SetTextColor(0.5, 0.5, 0.55)
            pane.noTags:SetPoint("LEFT", pane.tagHolder, "LEFT", 2, 0)
        end
        pane.noTags:Show()
    elseif pane.noTags then
        pane.noTags:Hide()
    end

    -- The subtag box only makes sense with a tag selected.
    local hasSelection = pane.selectedTag ~= nil
    pane.subBox:SetEnabled(hasSelection)
    pane.addSub:SetEnabled(hasSelection)
    pane.subHint:SetText(hasSelection
        and ("subtag of " .. pane.selectedTag)
        or "select a tag above first")
end

--- Fill in our OWN details, which nothing else ever records.
---
--- Level, class, race and guild are captured from a UNIT - a target, or a
--- right-click menu. Neither ever fires for the player themselves, so your
--- own page showed a bare name with no class, race or guild while everyone
--- you had ever targeted had the lot.
local function RecordMyself()
    local me = PN.MyFullName and PN.MyFullName()
    if not me or me == "" then return end
    local realm = GetRealmName and GetRealmName() or nil
    local rec = PN.Data.Get(me,realm) or {}
    if type(rec) ~= "table" then return end

    local function try(fn, ...)
        if type(fn) ~= "function" then return nil end
        local ok, a, b = pcall(fn, ...)
        if not ok then return nil end
        return a, b
    end

    local lvl = try(UnitLevel, "player")
    if type(lvl) == "number" and lvl > 0 then rec.level = lvl end

    local class, classFile = try(UnitClass, "player")
    if type(class) == "string" and class ~= "" then rec.class = class end
    if type(classFile) == "string" and classFile ~= "" then
        rec.classFile = classFile
    end

    local race, raceFile = try(UnitRace, "player")
    if type(race) == "string" and race ~= "" then rec.race = race end
    if type(raceFile) == "string" and raceFile ~= "" then rec.raceFile = raceFile end

    local sex = try(UnitSex, "player")
    if type(sex) == "number" then rec.sex = sex end

    local faction = try(UnitFactionGroup, "player")
    if type(faction) == "string" and faction ~= "" then rec.faction = faction end

    -- The guild, which is the one most worth having here.
    local guild = try(GetGuildInfo, "player")
    if type(guild) == "string" and guild ~= "" then
        rec.guild = guild
    elseif IsInGuild and not IsInGuild() then
        -- Left the guild: clear it rather than keeping a stale name.
        rec.guild = nil
    end

    if not rec.name then PN.Data.RememberAppearance(me,realm,rec) end
    rec.lastSeen = time()
end

local function RefreshNotePane(pane)
    if not current.name then return end

    local rec = PN.Data.Get(current.name, current.realm)
    local display = current.name
    if current.realm and current.realm ~= (GetRealmName and GetRealmName()) then
        display = display .. "-" .. current.realm
    end
    pane.header:SetText(display)

    local bits = {}
    local zoneLine = nil
    if rec then
        if rec.level and rec.level > 0 then bits[#bits + 1] = "Level " .. rec.level end
        if rec.class then bits[#bits + 1] = rec.class end
        if rec.race then bits[#bits + 1] = rec.race end
        -- Light blue, so the guild reads as a separate fact from the
        -- class and race beside it rather than more of the same line.
        if rec.guild and rec.guild ~= "" then
            bits[#bits + 1] = "|cff8ec6ff<" .. rec.guild .. ">|r"
        end
        -- Zone goes on its OWN line below, not in the dash-joined run:
        -- it is the longest fact here and a zone name pushed the whole
        -- line past the card.
        if rec.zone and rec.zone ~= "" then zoneLine = "last seen in " .. rec.zone end
    end
    if current.hostile then table.insert(bits, 1, "|cffff4040Enemy|r") end
    local function WithZone(text)
        if zoneLine and zoneLine ~= "" then
            return (text ~= "" and (text .. "\n") or "") .. zoneLine
        end
        return text
    end
    local line = WithZone(#bits > 0 and table.concat(bits, "  -  ") or "")
    pane.sub:SetText(line ~= "" and line or "Nothing recorded about them yet.")

    if pane.portrait then
        local who = PN.Portrait.Resolve(current.name, current.realm, rec)
        pane.portrait:Update(who)
        -- The live reading may have filled in details the record lacked.
        if who and (who.class or who.race) then
            local extra = {}
            if rec and rec.level and rec.level > 0 then extra[#extra+1] = "Level " .. rec.level end
            if who.class then extra[#extra+1] = who.class end
            if who.race then extra[#extra+1] = who.race end
            if rec and rec.guild and rec.guild ~= "" then
                extra[#extra+1] = "|cff8ec6ff<" .. rec.guild .. ">|r"
            end
            if rec and rec.zone and rec.zone ~= "" then
                zoneLine = "last seen in " .. rec.zone
            end
            if current.hostile then table.insert(extra, 1, "|cffff4040Enemy|r") end
            if #extra > 0 then
                pane.sub:SetText(WithZone(table.concat(extra, "  -  ")))
            end
        end
    end

    -- The eye reflects whoever this pane is now showing.
    if Window.RefreshTracking then pcall(Window.RefreshTracking) end
    Window.RefreshRemove()

    pane.whoCard:SetHeight(math.max(76, 41 + math.ceil(pane.sub:GetStringHeight())))
    -- A side-tab change is not a request to discard an unsaved draft.
    local key = PN.Data.Key(current.name, current.realm)
    if pane.loadedKey ~= key then
        pane.loadedKey = key
        pane.selectedTag = nil
        pane.tagBox:SetText("")
        pane.subBox:SetText("")
        pane.tagBox:Hide()
        pane.addTag:Hide()
        pane.tagPick.pnValue = nil
        pane.tagScroll:SetVerticalScroll(0)
        pane.savedText = PN.Data.GetNote(current.name, current.realm) or ""
        pane.scroll.edit:SetText(pane.savedText)
        pane.scroll.edit:SetCursorPosition(0)
        pane.scroll:SetVerticalScroll(0)
    end
    RefreshTagStrip(pane)
    Window.RefreshTagChoices(pane)
end

-- ---------------------------------------------------------------------------
-- Guild tab: what guildmates recorded
-- ---------------------------------------------------------------------------

local function BuildGuildPane(parent)
    local pane = CreateFrame("Frame", nil, parent)
    pane:SetAllPoints()

    local card = Skin.Card(pane, MARK_GUILD)
    card:SetAllPoints()
    pane.card = card
    Skin.CardTitle(card, "Guild notes")

    pane.hint = Label(card, "", 11)
    pane.hint:SetTextColor(unpack(Skin.MUTED))
    pane.hint:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -28)
    pane.hint:SetPoint("TOPRIGHT", card, "TOPRIGHT", -12, -28)
    pane.hint:SetJustifyH("LEFT")

    local well = Skin.Parchment(card)
    well:SetPoint("TOPLEFT", pane.hint, "BOTTOMLEFT", -1, -8)
    well:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -11, 10)
    pane.well = well

    pane.content, pane.scroll = Skin.ScrollList(well, 6, 6, 7, 24)
    pane.rows = {}

    return pane
end

local function RefreshGuildPane(pane)
    for _, row in ipairs(pane.rows) do row:Hide() end

    local entries = PN.Sync and PN.Sync.GuildNotesFor(current.name, current.realm) or {}

    if #entries == 0 then
        pane.hint:SetText(current.name
            and ("No guildmate has written about " .. current.name .. " yet.")
            or "Open a player to see what your guild recorded.")
        pane.content:Finish(1)
        return
    end
    pane.hint:SetText(string.format("%d guildmate%s wrote about %s:",
        #entries, #entries == 1 and "" or "s", current.name or "them"))

    local y = 0
    for i, entry in ipairs(entries) do
        local row = pane.rows[i]
        if not row then
            row = CreateFrame("Frame", nil, pane.content)
            row:SetHeight(40)
            row.who = Label(row, "", 12)
            row.who:SetPoint("TOPLEFT", row, "TOPLEFT", 2, 0)
            row.who:SetShadowOffset(0, 0)
            row.who:SetShadowColor(0, 0, 0, 0)
            row.body = Label(row, "", 11)
            row.body:SetTextColor(unpack(Skin.INK))
            -- Ink on parchment: no shadow, same as the note box.
            row.body:SetShadowOffset(0, 0)
            row.body:SetShadowColor(0, 0, 0, 0)
            row.body:SetJustifyH("LEFT")
            row.body:SetPoint("TOPLEFT", row.who, "BOTTOMLEFT", 0, -2)
            row.tags = Label(row, "", 11)
            row.tags:SetPoint("TOPLEFT", row.body, "BOTTOMLEFT", 0, -2)
            row.tags:SetJustifyH("LEFT")
            row.tags:SetWordWrap(true)
            pane.rows[i] = row
        end

        Skin.PlaceRow(row, y)
        row.who:SetText("|cff1a4f7a" .. (entry.author or "?") .. "|r")
        row.who:SetJustifyH("LEFT")
        row.body:SetText(entry.note ~= "" and entry.note or "|cff6b5b45(tags only)|r")

        local decorated = {}
        for _, tagName in ipairs(entry.tags or {}) do
            decorated[#decorated + 1] = PN.Tags.Decorate(tagName, 12)
        end
        row.tags:SetShown(#decorated > 0)
        row.tags:SetText(table.concat(decorated, " "))

        local h = 4 + Skin.RowText(row.who, row, 4, 2, 8, true)
        h = h + 4 + Skin.RowText(row.body, row, 4, h, 8, true)
        if #decorated > 0 then h = h + Skin.RowText(row.tags, row, 4, h, 8, true) + 4 end
        row:SetHeight(h)
        y = y + h + 8
        row:Show()
    end
    pane.content:Finish(y)
end

-- ---------------------------------------------------------------------------
-- The window
-- ---------------------------------------------------------------------------

local TAB_NOTE, TAB_GUILD, TAB_SERVICES, TAB_NEEDS = 1, 2, 3, 4

local function ShowPane(index)
    if not panes then return end
    for i = TAB_NOTE, TAB_NEEDS do
        local pane = panes[i]
        if pane then
            if i == index then pane:Show() else pane:Hide() end
        end
    end
    frame.activeTab = index
    Window.RefreshRemove()
    frame.saveButton:SetShown(index == TAB_NOTE)
    frame.saveCloseButton:SetShown(index == TAB_NOTE)
    if tabs then Skin.SelectTab(tabs, index) end
    if index == TAB_NOTE then RefreshNotePane(panes[TAB_NOTE]) end
    if index == TAB_GUILD then RefreshGuildPane(panes[TAB_GUILD]) end
    if index == TAB_SERVICES and PN.Services then PN.Services.Refresh(panes[TAB_SERVICES]) end
    if index == TAB_NEEDS and PN.NeedsPane then PN.NeedsPane.Refresh(panes[TAB_NEEDS]) end
end

Window.ShowPane = ShowPane

--- Refresh the guild pane in place. Used when a guildmate's note arrives:
--- the pane's contents change, but the player stays on whatever tab they
--- were using.
--- Paint the tracking eye, everywhere it appears in this window.
---
--- Hidden on our OWN page: tracking yourself would alert on your own
--- portrait, and the right-click menu offers Services there instead.
function Window.RefreshTracking()
    if not panes then return end
    for _, pane in pairs(panes) do
        if pane and pane.eye then
            local name, realm = current.name, current.realm
            local mine = name and PN.Tracking and PN.Tracking.IsSelf(name, realm)
            if not name or mine then
                pane.eye:Hide()
                if pane.eyeText then pane.eyeText:SetText("") end
            else
                local on = PN.Tracking and PN.Tracking.Is(name, realm)
                pane.eye:Show()
                -- The spyglass, which is the Track tag's own icon, so the
                -- toggle and the tag read as the same thing. It was
                -- Interface\\Common\\VoiceChat-Unmute, which does not exist
                -- on a 3.3.5 client: SetTexture failed and the icon simply
                -- vanished whenever tracking was ON. Full colour when
                -- tracking, greyed when not.
                pane.eye.art:SetTexture(
                    "Interface\\Icons\\inv_misc_spyglass_02")
                pane.eye.art:SetTexCoord(0.07, 0.93, 0.07, 0.93)
                pane.eye.art:SetDesaturated(not on)
                pane.eye.art:SetAlpha(on and 1 or 0.55)
                if pane.eyeText then
                    pane.eyeText:SetText(on
                        and "|cff8ec6ffTracking|r"
                        or  "|cff8a8178Not tracking|r")
                end
            end
        end
    end
end

--- The note panes, by name. Tests only, mirroring Search.__Window.
function Window.__Panes() return panes end

--- The tracking eye's label and whether it is shown, for the pane on
--- screen. Tests only, mirroring Search.__Window.
function Window.__Eye()
    if not panes then return nil end
    for _, pane in pairs(panes) do
        if pane and pane.eye and pane.eye:IsShown() then
            return (pane.eyeText and pane.eyeText:GetText()) or ""
        end
    end
    -- Built but hidden (our own page), or not built at all.
    for _, pane in pairs(panes) do
        if pane and pane.eye then return false end
    end
    return nil
end

function Window.RefreshGuild()
    if panes and panes[TAB_GUILD] then
        RefreshGuildPane(panes[TAB_GUILD])
    end
end

-- The personal action confirms in place. A guild clear always requires
-- a separate decision for the player currently open in this window.
local function CancelRemoval()
    if not frame or not frame.removeButton then return end
    frame.removeTarget = nil
    frame.removeButton:SetText("Remove Note")
    frame.removeCancel:Hide()
    frame.removeDialog:Hide()
end

function Window.RefreshRemove()
    if not frame or not frame.removeButton then return end
    CancelRemoval()
    local active = frame.activeTab==TAB_NOTE or frame.activeTab==TAB_GUILD
    local name = current.name
    frame.removeButton:SetShown(active and name ~= nil and
        (PN.NoteRemoval.HasMine(name) or (PN.NoteRemoval.Allowed() and PN.NoteRemoval.HasAny(name))))
end

function Window.NoteChanged(key,reset,keepDraft)
    if not frame or not frame:IsShown() or key ~= PN.Data.Key(current.name) then return end
    local pane = panes[TAB_NOTE]
    if reset then
        local draft = keepDraft and pane.loadedKey == key and pane.scroll.edit:GetText()
        if draft == pane.savedText then draft = nil end
        pane.loadedKey = nil
        RefreshNotePane(pane)
        if draft then pane.scroll.edit:SetText(draft) end
    elseif frame.activeTab==TAB_NOTE then
        RefreshTagStrip(pane)
        Window.RefreshTagChoices(pane)
    end
    if frame.activeTab==TAB_GUILD then Window.RefreshGuild() end
    Window.RefreshRemove()
end

local function FinishRemoval(all)
    if not frame:IsShown() or not frame.removeTarget or frame.removeTarget ~= PN.Data.Key(current.name) then
        CancelRemoval()
        return
    end
    if all and not (frame.removeDialog:IsShown() and frame.removeDialog.confirming) then return end
    local name = current.name
    CancelRemoval()
    if not PN.NoteRemoval.Remove(name,all) then Window.RefreshRemove() return end
    if not PN.NoteRemoval.HasAny(name) then frame:Hide()
    else ShowPane(TAB_GUILD) end
end

local function BuildRemoval()
    local function Button(parent,text,w)
        local b=CreateFrame("Button",nil,parent,"UIPanelButtonTemplate")
        b:SetSize(w,24)
        b:SetText(text)
        return b
    end
    local remove = Button(frame,"Remove Note",132)
    remove:SetPoint("BOTTOMLEFT",frame,"BOTTOMLEFT",12,10)
    local cancel = Button(frame,"Cancel",76)
    cancel:SetPoint("LEFT",remove,"RIGHT",6,0)
    frame.removeButton,frame.removeCancel = remove,cancel
    local shield = CreateFrame("Frame","GuildGateNoteRemoval",frame)
    shield:SetAllPoints(frame)
    shield:SetFrameStrata("DIALOG")
    shield:SetFrameLevel(frame:GetFrameLevel()+80)
    shield:EnableMouse(true)
    local shade=shield:CreateTexture(nil,"BACKGROUND")
    shade:SetAllPoints()
    shade:SetColorTexture(0,0,0,0.68)
    local panel=Skin.Card(shield)
    panel:SetPoint("CENTER")
    panel:SetSize(428,194)
    local heading=Label(panel,"",15,"GameFontNormalLarge")
    heading:SetPoint("TOP",panel,"TOP",0,-18)
    heading:SetWidth(390)
    heading:SetTextColor(unpack(Skin.GOLD))
    local message=Label(panel,"",13)
    message:SetPoint("TOP",heading,"BOTTOM",0,-12)
    message:SetWidth(382)
    message:SetWordWrap(true)
    message:SetTextColor(unpack(Skin.BODY))
    local mine=Button(panel,"Remove Mine",130)
    local all=Button(panel,"Clear All Notes",144)
    local back=Button(panel,"Cancel",92)
    mine:SetPoint("BOTTOMLEFT",panel,"BOTTOMLEFT",18,16)
    back:SetPoint("BOTTOMRIGHT",panel,"BOTTOMRIGHT",-18,16)
    shield.mine,shield.all,shield.cancel=mine,all,back
    shield.message,shield.heading=message,heading
    frame.removeDialog=shield
    tinsert(UISpecialFrames,"GuildGateNoteRemoval")
    shield:SetScript("OnHide",function(self) self.confirming=false;frame.removeTarget=nil end)
    cancel:SetScript("OnClick",CancelRemoval)
    back:SetScript("OnClick",CancelRemoval)
    mine:SetScript("OnClick",function()
        if shield:IsShown() and not shield.confirming then FinishRemoval(false) end
    end)
    local function Prompt(confirm)
        panes[TAB_NOTE].scroll.edit:ClearFocus()
        local name=current.name
        shield.confirming=confirm
        heading:SetText((confirm and "Clear all notes on " or "Remove a note on ") .. name .. "?")
        message:SetText(confirm and
            "This clears every contributor's shared note, tags, subtags and tracking for this player. You cannot undo this."
            or "Remove Mine clears your text, tags, subtags and tracking. Clear All Notes also removes every guildmate's shared contributions for this player.")
        mine:SetShown(not confirm)
        mine:SetEnabled(PN.NoteRemoval.HasMine(name))
        -- Move the destructive action out from under the first click.
        all:ClearAllPoints()
        if confirm then
            all:SetSize(128,24)
            all:SetPoint("BOTTOMLEFT",panel,"BOTTOMLEFT",18,16)
        else
            all:SetSize(144,24)
            all:SetPoint("BOTTOM",panel,"BOTTOM",16,16)
        end
        all:SetText(confirm and "Yes, clear all" or "Clear All Notes")
        panel:SetHeight(math.max(166,heading:GetStringHeight()+message:GetStringHeight()+98))
        shield:Show()
    end
    all:SetScript("OnClick",function()
        if not shield:IsShown() or not PN.NoteRemoval.Allowed() then Window.RefreshRemove() return end
        if shield.confirming then FinishRemoval(true) else Prompt(true) end
    end)
    remove:SetScript("OnEnter",function(self)
        GameTooltip:SetOwner(self,"ANCHOR_TOP")
        GameTooltip:AddLine("Remove Note")
        GameTooltip:AddLine("Remove your text, tags, subtags and tracking for this player.",1,1,1,true)
        if not Settings().guildSync then GameTooltip:AddLine("Sharing off. Only your local copy will change.",1,0.8,0.2,true) end
        GameTooltip:Show()
    end)
    remove:SetScript("OnLeave",function() GameTooltip:Hide() end)
    remove:SetScript("OnClick",function()
        if not current.name or not frame:IsShown() or shield:IsShown() then return end
        if frame.removeTarget then FinishRemoval(false) return end
        frame.removeTarget=PN.Data.Key(current.name)
        if GameTooltip then GameTooltip:Hide() end
        if PN.NoteRemoval.Allowed() then Prompt(false)
        elseif PN.NoteRemoval.HasMine(current.name) then
            remove:SetText("Confirm removal")
            cancel:Show()
        else CancelRemoval() end
    end)
    CancelRemoval()
end

local function SaveGeometry()
    if not frame then return end
    local cfg = Settings()
    local point, _, _, x, y = frame:GetPoint()
    cfg.windowPoint = point or "CENTER"
    cfg.windowX, cfg.windowY = x, y
    cfg.windowWidth = math.floor(frame:GetWidth() + 0.5)
    cfg.windowHeight = math.floor(frame:GetHeight() + 0.5)
end

local function LayoutPanes()
    if not panes then return end
    local notePane = panes[TAB_NOTE]
    if notePane and notePane.scroll then
        local sf = notePane.scroll
        local edit = sf.edit
        edit:SetWidth(math.max(20, (sf:GetWidth() or 100) - 8))
        sf.SyncGoldBar()
    end
end

local function Build()
    if frame then return frame end

    local cfg = Settings()

    -- The client's own panel look, with the addon icon in the portrait ring.
    frame = Skin.Window("GuildGateFrame", UIParent, "GuildGate", ADDON_ICON)
    -- Your own settings, reachable from here too.
    Skin.SettingsCog(frame)
    frame:SetSize(math.max(MIN_W, cfg.windowWidth or 560), math.max(MIN_H, cfg.windowHeight or 520))
    frame:SetPoint(cfg.windowPoint or "CENTER", UIParent, cfg.windowPoint or "CENTER",
        cfg.windowX or 0, cfg.windowY or 0)
    frame:SetFrameStrata("DIALOG")
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SaveGeometry()
    end)
    frame:Hide()
    tinsert(UISpecialFrames, "GuildGateFrame")   -- Escape closes it

    -- Resizable, with the grip in the bottom-right.
    if frame.SetResizable then frame:SetResizable(true) end
    if frame.SetResizeBounds then
        frame:SetResizeBounds(MIN_W, MIN_H, MAX_W, MAX_H)
    elseif frame.SetMinResize then
        frame:SetMinResize(MIN_W, MIN_H)
        if frame.SetMaxResize then frame:SetMaxResize(MAX_W, MAX_H) end
    end

    local grip = CreateFrame("Button", nil, frame)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -2, 2)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetScript("OnMouseDown", function() frame:StartSizing("BOTTOMRIGHT") end)
    grip:SetScript("OnMouseUp", function()
        frame:StopMovingOrSizing()
        SaveGeometry()
        LayoutPanes()
    end)
    frame:SetScript("OnSizeChanged", function()
        LayoutPanes()
        if panes and frame.activeTab == TAB_NOTE then
            local pane = panes[TAB_NOTE]
            pane.whoCard:SetHeight(math.max(76, 41 + math.ceil(pane.sub:GetStringHeight())))
            RefreshTagStrip(pane)
        elseif panes and frame.activeTab == TAB_GUILD then RefreshGuildPane(panes[TAB_GUILD]) end
        if panes and frame.activeTab == TAB_SERVICES then PN.Services.Refresh(panes[TAB_SERVICES]) end
        if panes and frame.activeTab == TAB_NEEDS then PN.NeedsPane.Refresh(panes[TAB_NEEDS]) end
    end)

    -- Title and close button come from the template; no hand-made ones here.

    -- Tabs down the right edge, as the Professions panel has them. Top tabs
    -- sat above the frame edge and the body card overlapped them.
    tabs = Skin.SideTabs(frame, {
        { label = "Note",     icon = "Interface\\Icons\\INV_Misc_Note_01" },
        { label = "Guild",    icon = "Interface\\Icons\\INV_Shirt_GuildTabard_01" },
        { label = "Services",  icon = "Interface\\Icons\\Trade_BlackSmithing" },
        { label = "Needs",     icon = "Interface\\Icons\\INV_Misc_Bag_08" },
    }, function(i) ShowPane(i) end, 40)

    -- Pane area. The template brings an inset panel; without one we leave our
    -- own margin instead, so the cards do not sit against the border.
    local body = CreateFrame("Frame", nil, frame)
    if frame.Inset then
        body:SetPoint("TOPLEFT", frame.Inset, "TOPLEFT", 6, -6)
        body:SetPoint("BOTTOMRIGHT", frame.Inset, "BOTTOMRIGHT", -6, 32)
    else
        body:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, -60)
        body:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -14, 40)
    end
    frame.body = body

    panes = {}
    panes[TAB_NOTE] = BuildNotePane(body)
    panes[TAB_GUILD] = BuildGuildPane(body)
    panes[TAB_SERVICES] = PN.Services and PN.Services.BuildPane(body) or nil
    panes[TAB_NEEDS] = PN.NeedsPane and PN.NeedsPane.Build(body) or nil

    -- Save / Save and close, bottom right as specced.
    local saveClose = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    saveClose:SetSize(110, 24)
    saveClose:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -12, 10)
    saveClose:SetText("Save and close")
    saveClose:SetScript("OnClick", function()
        if Window.Save() ~= false then frame:Hide() end
    end)

    local save = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    save:SetSize(80, 24)
    save:SetPoint("RIGHT", saveClose, "LEFT", -6, 0)
    save:SetText("Save")
    save:SetScript("OnClick", function()
        if Window.Save() ~= false then PN.Print("saved.") end
    end)

    frame.saveButton, frame.saveCloseButton = save, saveClose
    BuildRemoval()

    -- Note-pane buttons need the frame to exist, so they are wired here.
    local notePane = panes[TAB_NOTE]
    notePane.addTag:SetScript("OnClick", function()
        local text = notePane.tagBox:GetText()
        if not text or text:match("^%s*$") then return end
        if not Window.ApplyTag(text) then return end
        notePane.tagBox:SetText("")
        notePane.tagBox:Hide()
        notePane.addTag:Hide()
    end)
    notePane.tagBox:SetScript("OnEnterPressed", function() notePane.addTag:Click() end)

    notePane.addSub:SetScript("OnClick", function()
        local tagName = SelectedTag(notePane)
        if not tagName then
            PN.Print("select a tag first, then add a subtag to it.")
            return
        end
        local text = notePane.subBox:GetText()
        if not text or text:match("^%s*$") then return end
        local ok, reason = PN.Data.AddSubtag(current.name, current.realm, tagName, text)
        if not ok then
            PN.Print(reason)
            return
        end
        notePane.subBox:SetText("")
        RefreshTagStrip(notePane)
    end)
    notePane.subBox:SetScript("OnEnterPressed", function() notePane.addSub:Click() end)

    frame:SetScript("OnHide", function()
        CancelRemoval()
        notePane.loadedKey = nil
        SaveGeometry()
    end)

    LayoutPanes()
    frame.gateTabs = tabs
    Window.frame = frame
    return frame
end

--- The marker value the tag dropdown uses for its "Custom Tag" entry. A
--- plain string would collide with a preset of the same name.
PN.CUSTOM_TAG = PN.CUSTOM_TAG or {}

--- Put a tag on the player the window is open on, from the dropdown or from
--- the player's own words, and tell everything that shows tags to redraw.
function Window.ApplyTag(text)
    if not current.name or type(text) ~= "string" then return end
    local ok, reason = PN.Data.AddTag(current.name, current.realm, text, current.hostile)
    if not ok then
        PN.Print(reason)
        return false
    end
    if panes and panes[TAB_NOTE] then
        RefreshTagStrip(panes[TAB_NOTE])
        Window.RefreshTagChoices(panes[TAB_NOTE])
    end
    if PN.Sync then PN.Sync.BroadcastTag(current.name, current.realm, text) end
    Window.RefreshRemove()
    if PN.Plate then PN.Plate.Update() end
    return true
end

--- Fill the tag dropdown with what may be put on this player: a prompt, then
--- Custom Tag as the second entry, then every preset their side allows,
--- grouped by category and skipping ones they already carry.
function Window.RefreshTagChoices(pane)
    if not (pane and pane.tagPick and pane.tagPick.SetItems) then return end

    local have = {}
    for _, name in ipairs(PN.Data.TagList(current.name, current.realm) or {}) do
        have[name] = true
    end

    local items = {
        { text = "Choose a tag...", value = nil },
        { text = "|cffffd100Custom Tag...|r", value = PN.CUSTOM_TAG },
    }
    for _, bucket in ipairs(PN.Tags.AvailableByCategory(current.hostile) or {}) do
        for _, tag in ipairs(bucket.tags) do
            if not have[tag.name] then
                items[#items + 1] = {
                    text = PN.Tags.Decorate(tag.name, 14),
                    value = tag.name,
                }
            end
        end
    end
    pane.tagPick:SetItems(items)
end

Window.Build = Build

--- Write whatever is on screen back to the store.
function Window.Save()
    if not frame or not current.name then return end
    local notePane = panes[TAB_NOTE]
    if notePane and notePane.scroll then
        local text = notePane.scroll.edit:GetText()
        if not text:find("%S") and #PN.Data.TagList(current.name,current.realm)==0 then
            if PN.NoteRemoval.HasMine(current.name) then return PN.NoteRemoval.Remove(current.name,false) end
            PN.Data.Delete(current.name)
            Window.RefreshRemove()
            return true
        end
        PN.Data.SetNote(current.name, current.realm, text)
        notePane.savedText=text
        PN.NoteRemoval.Refresh(PN.Data.Key(current.name),false)
        if PN.Sync then PN.Sync.BroadcastNote(current.name, current.realm) end
    end
    if PN.Plate then PN.Plate.Update() end
end

--- Open the window on a player.
function Window.OpenForPlayer(name, realm, hostile, focus)
    Build()
    current.name, current.realm, current.hostile = name, realm, hostile and true or false

    -- Read their race and class NOW, while they are still targeted or
    -- moused over. By the time a note is saved the unit is often gone, and
    -- the portrait would fall back to a question mark for good.
    if PN.Portrait and PN.Portrait.FindUnit and PN.Portrait.ReadUnit then
        local okUnit, unit = pcall(PN.Portrait.FindUnit, name, realm)
        if okUnit and unit then
            local okRead, live = pcall(PN.Portrait.ReadUnit, unit)
            if okRead and type(live) == "table" and PN.Data then
                if PN.Data.RememberAppearance then
                    pcall(PN.Data.RememberAppearance, name, realm, live)
                end
            end
        end
    end

    -- Services is only for your own portrait. Compare keys, not raw names:
    -- the name may carry a realm suffix, and it may contain a hyphen.
    -- Full name: comparing a truncated "Needle" against a stored
    -- "Needle Work" key never matches, so your own portrait would
    -- not be recognised as yours.
    local myName = PN.MyFullName and PN.MyFullName() or UnitName("player")
    local isMe = false
    if myName then
        local mine = PN.Data and PN.Data.Key and PN.Data.Key(myName)
        local theirs = PN.Data and PN.Data.Key and PN.Data.Key(name, realm)
        if mine and theirs then
            isMe = (mine == theirs)
        else
            isMe = (name == myName)
        end
    end
    if tabs and tabs[TAB_SERVICES] then
        if isMe then tabs[TAB_SERVICES]:Show() else tabs[TAB_SERVICES]:Hide() end
    end
    if tabs and tabs[TAB_NEEDS] then
        if isMe then tabs[TAB_NEEDS]:Show() else tabs[TAB_NEEDS]:Hide() end
    end

    frame:Show()
    if frame.Raise then pcall(frame.Raise, frame) end
    ShowPane(TAB_NOTE)

    if focus == "customTag" and panes[TAB_NOTE] then
        local pane = panes[TAB_NOTE]
        pane.tagBox:Show()
        pane.addTag:Show()
        pane.tagPick.pnValue = PN.CUSTOM_TAG
        Skin.DropText(pane.tagPick, "Custom Tag...")
        pane.tagBox:SetFocus()
    end
end

--- Open straight to the Services tab, for your own portrait.
function Window.OpenServices()
    Build()
    -- MyFullName, not UnitName: on this client UnitName("player")
    -- answers the FIRST name only, and this value is what the window
    -- then displays, so your own note read "Needle" where everyone
    -- else read "Needle Work".
    local myName = PN.MyFullName and PN.MyFullName() or UnitName("player")
    local myRealm = GetRealmName and GetRealmName() or nil
    -- Nothing else ever records our own class, race or guild.
    RecordMyself()
    current.name, current.realm, current.hostile = myName, myRealm, false
    if tabs and tabs[TAB_SERVICES] then tabs[TAB_SERVICES]:Show() end
    if tabs and tabs[TAB_NEEDS] then tabs[TAB_NEEDS]:Show() end
    frame:Show()
    ShowPane(panes[TAB_SERVICES] and TAB_SERVICES or TAB_NOTE)
end

--- Straight to the Needs tab.
function Window.OpenNeeds()
    Build()
    -- MyFullName, not UnitName: on this client UnitName("player")
    -- answers the FIRST name only, and this value is what the window
    -- then displays, so your own note read "Needle" where everyone
    -- else read "Needle Work".
    local myName = PN.MyFullName and PN.MyFullName() or UnitName("player")
    local myRealm = GetRealmName and GetRealmName() or nil
    -- Nothing else ever records our own class, race or guild.
    RecordMyself()
    current.name, current.realm, current.hostile = myName, myRealm, false
    if tabs and tabs[TAB_SERVICES] then tabs[TAB_SERVICES]:Show() end
    if tabs and tabs[TAB_NEEDS] then tabs[TAB_NEEDS]:Show() end
    frame:Show()
    ShowPane(panes[TAB_NEEDS] and TAB_NEEDS or TAB_NOTE)
end

function Window.Toggle()
    Build()
    if frame:IsShown() then frame:Hide() else frame:Show() end
end

function Window.ApplySettings()
    if not frame then return end
    local cfg = Settings()
    local w = math.max(MIN_W, math.min(MAX_W, cfg.windowWidth or 560))
    local h = math.max(MIN_H, math.min(MAX_H, cfg.windowHeight or 520))
    frame:SetSize(w, h)
    frame:ClearAllPoints()
    frame:SetPoint(cfg.windowPoint or "CENTER", UIParent, cfg.windowPoint or "CENTER",
        cfg.windowX or 0, cfg.windowY or 0)
    LayoutPanes()
end

function Window.CurrentPlayer()
    return current.name, current.realm, current.hostile
end

return Window
