-- GuildGate - the Needs pane
--
-- The twin of Services.BuildPane: a list of what the player wants, with a
-- box to add more. Two ways to name a need, because they are different
-- things: a real item, looked up so its icon and link come along, or a
-- plain line of text for anything that is not an object (a dungeon run, a
-- raid slot, help with a quest) with an icon chosen from a short list.
--
-- Everything here expires after ten days; Needs.lua owns that rule and
-- sweeps on read, so this file only has to show what it is given.

local ADDON_NAME, PN = ...

local Pane = {}
PN.NeedsPane = Pane

local ROWS = 7
local ROW_H = 30

local function Needs() return PN.Needs end

--- Items matching what the player typed, from the index PN.Items keeps.
--- That index is every item this client has shown us, seeded with several
--- thousand ids at install and grown from bags, vendors, loot and chat, so
--- it reaches well past what the player happens to be carrying.
local function LookupItems(text)
    if PN.Items and PN.Items.Find then
        local hits = PN.Items.Find(text, 8)
        for _, hit in ipairs(hits) do
            hit.icon = PN.Items.Icon(hit.itemID)
        end
        return hits
    end
    return {}
end
Pane.LookupItems = LookupItems

--- Build the pane. Mirrors Services.BuildPane's contract: takes the body
--- frame, returns a frame the window shows and hides.
function Pane.Build(parent)
    local pane = CreateFrame("Frame", nil, parent)
    pane:SetAllPoints(parent)
    pane:Hide()

    local card = PN.Skin.Card(pane)
    -- Matches the guild page and the events pane.
    PN.Skin.Parchmentise(card)
    PN.Skin.CardTitle(card, "What I need")
    card:SetPoint("TOPLEFT", pane, "TOPLEFT", 0, 0)
    -- Leaves room for two rows of controls below: name + kind + Add on
    -- the first, details on the second.
    card:SetPoint("BOTTOMRIGHT", pane, "BOTTOMRIGHT", 0, 92)

    -- The rows.
    pane.rows = {}
    for i = 1, ROWS do
        local row = CreateFrame("Button", nil, card)
        row:SetHeight(ROW_H)
        row:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -28 - (i - 1) * ROW_H)
        row:SetPoint("RIGHT", card, "RIGHT", -10, 0)

        -- Zebra striping, the look this list had before 3.0. The
        -- parchment is the page ground behind these rows now.
        row.bg = row:CreateTexture(nil, "BACKGROUND")
        row.bg:SetAllPoints()
        row.bg:SetColorTexture(0, 0, 0, i % 2 == 0 and 0.72 or 0.62)

        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(22, 22)
        row.icon:SetPoint("LEFT", row, "LEFT", 4, 0)
        row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

        row.title = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        row.title:SetPoint("LEFT", row.icon, "RIGHT", 8, 6)
        row.title:SetJustifyH("LEFT")
        row.title:SetTextColor(0.92, 0.88, 0.80)

        row.detail = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        row.detail:SetPoint("TOPLEFT", row.title, "BOTTOMLEFT", 0, -2)
        row.detail:SetJustifyH("LEFT")
        row.detail:SetTextColor(0.65, 0.65, 0.70)

        -- The full detail text, shown only while this row is open. The
        -- single detail line above is one line and gets cut; a need with
        -- real notes on it had no way to show them.
        row.more = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        row.more:SetPoint("TOPLEFT", row.icon, "BOTTOMLEFT", 0, -2)
        row.more:SetPoint("RIGHT", row, "RIGHT", -28, 0)
        row.more:SetJustifyH("LEFT")
        row.more:SetJustifyV("TOP")
        row.more:SetTextColor(0.82, 0.78, 0.70)
        row.more:SetWordWrap(true)
        row.more:Hide()

        -- It was already a Button sitting over a list, so it invited a
        -- click and did nothing: no highlight, no handler. The rest of the
        -- addon expands a row on click, so do that here too.
        row:SetHighlightTexture("Interface\\Buttons\\UI-Listbox-Highlight", "ADD")
        row:SetScript("OnClick", function(self)
            if not self.entry then return end
            pane.openID = (pane.openID ~= self.entry.id) and self.entry.id or nil
            Pane.Refresh(pane)
        end)

        -- A quiet "+" when there is more to read, mirroring the guild
        -- page's rows. Blank when the need carries no details, so a row
        -- never offers to open onto nothing.
        row.arrow = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        row.arrow:SetPoint("RIGHT", row, "RIGHT", -26, 0)
        row.arrow:SetTextColor(unpack(PN.Skin.MUTED))
        row.arrow:SetText("")

        row.remove = CreateFrame("Button", nil, row, "UIPanelCloseButton")
        row.remove:SetSize(22, 22)
        row.remove:SetPoint("RIGHT", row, "RIGHT", -2, 0)
        row.remove:SetScript("OnClick", function()
            if row.entry and Needs() then
                Needs().Remove(row.entry.id)
                Pane.Refresh(pane)
                if PN.GuildTab and PN.GuildTab.Refresh then pcall(PN.GuildTab.Refresh) end
            end
        end)

        row:Hide()
        pane.rows[i] = row
    end

    -- Shown when there is nothing in the list, so the card explains
    -- itself instead of sitting blank.
    local empty = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    empty:SetPoint("TOPLEFT", card, "TOPLEFT", 16, -46)
    empty:SetPoint("RIGHT", card, "RIGHT", -16, 0)
    empty:SetJustifyH("LEFT")
    empty:SetJustifyV("TOP")
    empty:SetTextColor(unpack(PN.Skin.MUTED))
    empty:SetWordWrap(true)
    empty:SetText("Nothing yet. Name an item you want, or write anything "
        .. "else you need - a dungeon run, a raid slot, help with a quest.\n\n"
        .. "Guildmates running GuildGate see it on the guild page.")
    empty:Hide()
    pane.empty = empty

    -- The add box.
    local box = CreateFrame("EditBox", nil, pane, "InputBoxTemplate")
    box:SetSize(200, 22)
    box:SetPoint("TOPLEFT", card, "BOTTOMLEFT", 8, -10)
    box:SetAutoFocus(false)
    box:SetMaxLetters(80)
    pane.box = box

    local hint = pane:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hint:SetPoint("LEFT", box, "RIGHT", 0, 0)
    hint:SetText("")
    pane.hint = hint

    -- Kind picker: what the need IS, which decides its icon when it is not
    -- a real item.
    pane.kindKey = "other"

    local items = {}
    for _, row in ipairs(Needs() and Needs().ICONS or {}) do
        items[#items + 1] = { text = row.name, value = row.key }
    end
    if #items == 0 then items[1] = { text = "Other", value = "other" } end

    local kind = PN.Skin.Dropdown(pane, 110, items, function(value)
        pane.kindKey = value or "other"
    end, "Other")
    kind:SetPoint("LEFT", box, "RIGHT", 8, 0)
    pane.kind = kind

    -- What the need actually involves: when, how much, any conditions.
    -- Needs.Add has always accepted this and the row has always drawn it,
    -- but nothing could set it, so it was dead for every locally posted
    -- need. Services has had the same box all along.
    local detailBox = PN.Skin.SearchBox(pane, "details (optional) - how many, by when, conditions")
    detailBox:SetHeight(20)
    detailBox:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 0, -22)
    detailBox:SetPoint("RIGHT", pane, "RIGHT", -12, 0)
    if detailBox.SetMaxLetters and PN.Sync and PN.Sync.LIMITS then
        detailBox:SetMaxLetters(PN.Sync.LIMITS.body or 400)
    end
    pane.detailBox = detailBox

    local add = CreateFrame("Button", nil, pane, "UIPanelButtonTemplate")
    add:SetSize(70, 22)
    add:SetPoint("LEFT", kind, "RIGHT", 8, 0)
    add:SetText("Add")
    add:SetScript("OnClick", function()
        local text = (box:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", "")
        if text == "" or not Needs() then return end

        -- If the text names something the client knows, keep its id and icon
        -- so the row shows the real item rather than a generic picture.
        local itemID, icon
        if pane.chosen then
            itemID, icon, text = pane.chosen.itemID, pane.chosen.icon, pane.chosen.name
        end
        local found = (not itemID) and LookupItems(text) or {}
        for _, hit in ipairs(found) do
            if hit.name:lower() == text:lower() then
                itemID, icon, text = hit.itemID, hit.icon, hit.name
                break
            end
        end
        if not itemID and #found == 1 then
            itemID, icon, text = found[1].itemID, found[1].icon, found[1].name
        end

        local detailText = (detailBox:GetText() or "")
            :gsub("^%s+", ""):gsub("%s+$", "")
        if detailText == "" then detailText = nil end

        Needs().Add(text, itemID, itemID and "item" or pane.kindKey,
                    detailText, icon)
        box:SetText("")
        detailBox:SetText("")
        pane.chosen = nil
        if pane.suggest then pane.suggest:Hide() end
        Pane.Refresh(pane)
        if Needs().Broadcast then pcall(Needs().Broadcast) end
        if PN.GuildTab and PN.GuildTab.Refresh then pcall(PN.GuildTab.Refresh) end
    end)

    -- Suggestions as the player types, so a half-remembered name still finds
    -- the item. Click one to fill the box; the Add button does the rest.
    local suggest = CreateFrame("Frame", nil, pane)
    suggest:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 0, -18)
    suggest:SetSize(260, 1)
    suggest:Hide()
    suggest.bg = suggest:CreateTexture(nil, "BACKGROUND")
    suggest.bg:SetAllPoints()
    suggest.bg:SetColorTexture(0, 0, 0, 0.85)
    suggest.rows = {}
    for i = 1, 6 do
        local hit = CreateFrame("Button", nil, suggest)
        hit:SetHeight(18)
        hit:SetPoint("TOPLEFT", suggest, "TOPLEFT", 2, -2 - (i - 1) * 18)
        hit:SetPoint("RIGHT", suggest, "RIGHT", -2, 0)
        hit.icon = hit:CreateTexture(nil, "ARTWORK")
        hit.icon:SetSize(14, 14)
        hit.icon:SetPoint("LEFT", hit, "LEFT", 2, 0)
        hit.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        hit.text = hit:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        hit.text:SetPoint("LEFT", hit.icon, "RIGHT", 4, 0)
        hit.text:SetJustifyH("LEFT")
        hit:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
        hit:SetScript("OnClick", function(self)
            if self.hit then
                box:SetText(self.hit.name)
                pane.chosen = self.hit
                suggest:Hide()
                box:SetFocus()
            end
        end)
        hit:Hide()
        suggest.rows[i] = hit
    end
    pane.suggest = suggest

    local function ShowSuggestions()
        local text = box:GetText() or ""
        pane.chosen = nil
        local hits = LookupItems(text)
        local shown = 0
        for i, hit in ipairs(suggest.rows) do
            local found = hits[i]
            if found then
                hit.hit = found
                hit.icon:SetTexture(found.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
                hit.text:SetText(found.name)
                hit:Show()
                shown = shown + 1
            else
                hit.hit = nil
                hit:Hide()
            end
        end
        if shown > 0 then
            suggest:SetHeight(shown * 18 + 4)
            suggest:Show()
        else
            suggest:Hide()
        end
    end

    box:SetScript("OnTextChanged", function(self, byUser)
        if byUser then ShowSuggestions() end
    end)
    box:SetScript("OnEnterPressed", function() suggest:Hide() add:Click() end)
    box:SetScript("OnEscapePressed", function(self)
        suggest:Hide()
        self:ClearFocus()
    end)

    return pane
end

--- Draw what the player currently needs.
function Pane.Refresh(pane)
    if not pane or not pane.rows or not Needs() then return end
    local list = Needs().MyList()

    -- Nothing posted: say so, rather than leaving an empty card with a
    -- title on it. EventsPane and the services pane both do this.
    if pane.empty then
        pane.empty:SetShown(#list == 0)
    end

    local y = 0
    for i, row in ipairs(pane.rows) do
        local entry = list[i]
        if entry then
            row.icon:SetTexture(Needs().IconFor(entry))
            row.title:SetText(entry.title or "")

            local bits = {}
            local left = Needs().ExpiryLabel(entry)
            if left then bits[#bits + 1] = "|cffffd100" .. left .. "|r" end
            if entry.details and entry.details ~= "" then
                bits[#bits + 1] = entry.details
            end
            row.detail:SetText(table.concat(bits, "   -   "))

            -- Open rows show the whole detail text; closed ones show the
            -- single cut line above. A need with no details never opens,
            -- so it gets no arrow and no extra height.
            local open = (pane.openID ~= nil and entry.id == pane.openID)
            local hasMore = (entry.details ~= nil and entry.details ~= "")
            local grow = 0
            if open and hasMore then
                row.more:SetText(entry.details)
                row.more:Show()
                grow = (row.more:GetStringHeight() or 12) + 8
            else
                row.more:Hide()
            end
            if row.arrow then
                row.arrow:SetText(hasMore and (open and "-" or "+") or "")
            end

            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", row:GetParent(), "TOPLEFT", 10, -28 - y)
            row:SetPoint("RIGHT", row:GetParent(), "RIGHT", -10, 0)
            row:SetHeight(ROW_H + grow)
            y = y + ROW_H + grow

            row.entry = entry
            row:Show()
        else
            row.entry = nil
            row.more:Hide()
            row:Hide()
        end
    end
end

return Pane
