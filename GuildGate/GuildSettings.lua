-- GuildGate - the officer settings panel.
--
-- Rank thresholds, each a dropdown of this guild's OWN rank names plus
-- "Nobody" to turn the feature off. Only officers see the cog that opens it.
--
-- The note-clear threshold is shared. Existing listing and display
-- preferences stay local.

local ADDON_NAME, PN = ...
PN.GuildSettings = PN.GuildSettings or {}
local GS = PN.GuildSettings

local win

-- The window, and the widths derived from it. Named here because both the
-- window and the scrolling content inside it are sized from the same base.
local WIN_W, WIN_H = 470, 400
local DROP_W = 150
-- Body inset, card padding, the scroll bar's gutter: what is left for rows.
local CONTENT_W = WIN_W - 28 - 12 - 38

local ROWS = {
    { key = "rankRemoveAll", label = "May clear all notes",
      help = "Shared with the guild. Authors can always remove their own note." },
    { key = "rankService",   label = "May list a service",
      help = "Ranks at or above this may offer services on the guild page." },
    { key = "rankNeed",      label = "May post a need",
      help = "Ranks at or above this may ask the guild for items." },
    { key = "rankPropose",   label = "May propose an event",
      help = "Ranks at or above this may add proposals to the calendar." },
    { key = "rankTagsShown", label = "Tags shown from",
      help = "Only tags written by this rank or above appear in Players we know. Notes from everyone still show." },
}

local function Items()
    local items = {}
    for _, rank in ipairs(PN.Ranks.List()) do
        items[#items + 1] = { text = rank.name, value = rank.index }
    end
    -- Last, because it is the exception rather than a rung on the ladder.
    items[#items + 1] = { text = "Nobody (off)", value = PN.Ranks.OFF }
    return items
end

function GS.Refresh()
    if not win then return end
    local cfg = PN.Settings.Get()
    for _, row in ipairs(win.rows) do
        local value = row.key=="rankRemoveAll" and PN.NoteRemoval.Threshold() or cfg[row.key]
        local name = PN.Ranks.NameFor(value)
        for index,item in ipairs(row.drop.pnItems or {}) do
            if item.value==value then row.drop.pnIndex,row.drop.pnValue=index,value break end
        end
        PN.Skin.DropText(row.drop, value and value >= PN.Ranks.OFF and "Nobody (off)" or name)
        row.current:SetText("|cff9d9d9dnow:|r " .. (value and value >= PN.Ranks.OFF
            and "nobody" or name))
    end
    win.mine:SetText("Your rank: |cffffd100" .. (PN.Ranks.MyRankName() or "unknown") .. "|r")

    -- The guild-wide widgets. Another officer may have changed these,
    -- so they are re-read on every open rather than only at build.
    if win.theBox and PN.GuildTitle then
        -- Read live, every open: a different guild running this
        -- addon must see THEIR name here, and the roster may not
        -- have arrived the first time the window was opened.
        local guild = PN.GuildTitle.GuildName()
        if guild and guild ~= "" then
            win.theBox.text:SetText(
                'Heading reads "of the ' .. guild .. '"')
        else
            -- No guild name yet. "of the your guild" is not English;
            -- say what the box does without naming anyone.
            win.theBox.text:SetText(
                'Heading reads "of the <guild>"')
        end
        win.theBox:SetChecked(PN.GuildTitle.UsesThe())
    end
    if win.fontDrop and PN.GuildTitle then
        local entry = PN.GuildTitle.FontById(PN.GuildTitle.Font())
        PN.Skin.DropText(win.fontDrop, entry.label)
    end
end

function GS.Toggle()
    if win and win:IsShown() then win:Hide() return end
    if not PN.Ranks.IsOfficer() then
        PN.Print("only an officer can open guild settings.")
        return
    end
    if not win then GS.Build() end
    PN.Ranks.Scan(true)
    -- The dropdowns list this guild's rank names, which may have changed
    -- since the panel was built.
    for _, row in ipairs(win.rows) do
        if row.drop.SetItems then row.drop:SetItems(Items()) end
    end
    GS.Refresh()
    win:Show()
end

function GS.Build()
    if win then return win end

    win = PN.Skin.Window("GuildGateGuildSettings", UIParent, "GuildGate - guild settings",
        "Interface\\Icons\\INV_Misc_Gear_01")
    -- Taller than the 360 it was: four rows whose help text may wrap did
    -- not fit, and the footer had nowhere to go. The rows scroll too, so a
    -- guild with long rank names is no longer a layout problem.
    win:SetSize(WIN_W, WIN_H)
    win:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    tinsert(UISpecialFrames, "GuildGateGuildSettings")

    local body = CreateFrame("Frame", nil, win)
    if win.Inset then
        body:SetPoint("TOPLEFT", win.Inset, "TOPLEFT", 6, -6)
        body:SetPoint("BOTTOMRIGHT", win.Inset, "BOTTOMRIGHT", -6, 6)
    else
        body:SetPoint("TOPLEFT", win, "TOPLEFT", 14, -60)
        body:SetPoint("BOTTOMRIGHT", win, "BOTTOMRIGHT", -14, 14)
    end

    -- The footer sits OUTSIDE the scrolling area, pinned to the bottom, so
    -- it cannot be run over by the rows above it. It used to be anchored to
    -- the card's bottom while the rows were laid out downward on a fixed
    -- pitch, which meant the last row's help text and this paragraph drew
    -- in the same place as soon as any help wrapped to a second line.
    local note = body:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    note:SetPoint("BOTTOMLEFT", body, "BOTTOMLEFT", 14, 10)
    note:SetPoint("RIGHT", body, "RIGHT", -14, 0)
    note:SetJustifyH("LEFT")
    note:SetWordWrap(true)
    note:SetTextColor(0.55, 0.52, 0.47)
    note:SetText("Clear All Notes defaults to rank 1 and above. The other rank choices apply only to your client.")

    local card = PN.Skin.Card(body, nil)
    card:SetPoint("TOPLEFT", body, "TOPLEFT", 0, 0)
    card:SetPoint("TOPRIGHT", body, "TOPRIGHT", 0, 0)
    -- Stop clear of the footer, with a gap, instead of filling the body.
    card:SetPoint("BOTTOM", note, "TOP", 0, 8)
    PN.Skin.CardTitle(card, "Who may do what")

    win.mine = card:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    win.mine:SetPoint("TOPRIGHT", card, "TOPRIGHT", -12, -8)
    win.mine:SetTextColor(unpack(PN.Skin.MUTED))

    -- Rank names come from the guild, so a guild with long rank names or a
    -- client with a larger font can always overflow a fixed window. The
    -- rows therefore scroll, the way the main options panel already does.
    local scroll = CreateFrame("ScrollFrame", nil, card, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -30)
    scroll:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -26, 10)

    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(CONTENT_W, 1)
    scroll:SetScrollChild(content)
    win.scroll, win.content = scroll, content

    win.rows = {}
    local y = 4
    for _, spec in ipairs(ROWS) do
        local row = { key = spec.key }

        row.label = content:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        row.label:SetPoint("TOPLEFT", content, "TOPLEFT", 2, -y)
        row.label:SetText(spec.label)
        row.label:SetTextColor(unpack(PN.Skin.BODY))

        row.drop = PN.Skin.Dropdown(content, 150, Items(), function(value)
            if type(value) ~= "number" then return end
            if row.key=="rankRemoveAll" then
                PN.NoteRemoval.SetThreshold(value)
            else
                PN.Settings.Get()[row.key] = value
            end
            GS.Refresh()
            if PN.CalendarPane then PN.CalendarPane.Refresh() end
            -- The guild page gates on these, so redraw it now.
            if PN.GuildTab and PN.GuildTab.Fill then pcall(PN.GuildTab.Fill) end
            if PN.GuildTab and PN.GuildTab.RefreshBadge then pcall(PN.GuildTab.RefreshBadge) end
        end, "Pick a rank")
        row.drop:SetPoint("TOPRIGHT", content, "TOPRIGHT", -2, -(y - 2))

        row.current = content:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        row.current:SetPoint("TOPLEFT", row.label, "BOTTOMLEFT", 0, -2)
        row.current:SetTextColor(unpack(PN.Skin.MUTED))
        row.current:SetWidth(CONTENT_W - DROP_W - 24)
        row.current:SetWordWrap(false)
        row.current:SetJustifyH("LEFT")

        row.help = content:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        row.help:SetPoint("TOPLEFT", row.current, "BOTTOMLEFT", 0, -2)
        -- Width set outright rather than anchored to a RIGHT edge, because
        -- GetStringHeight below only reports a wrapped height once the
        -- string knows how wide it may run.
        row.help:SetWidth(CONTENT_W - DROP_W - 24)
        row.help:SetJustifyH("LEFT")
        row.help:SetWordWrap(true)
        row.help:SetText(spec.help)
        row.help:SetTextColor(0.55, 0.52, 0.47)

        -- Advance by what this row ACTUALLY occupies. The old fixed pitch of
        -- 68 assumed every help line fitted on one line; the longest one
        -- wraps to two, and from there every row below it was too high and
        -- the last one collided with the footer.
        local helpH = 12
        if row.help.GetStringHeight then
            local ok, h = pcall(row.help.GetStringHeight, row.help)
            if ok and type(h) == "number" and h > 0 then helpH = h end
        end
        local rowH = 18 + 14 + helpH + 20
        -- Never tighter than the dropdown standing beside the label.
        if rowH < 62 then rowH = 62 end

        win.rows[#win.rows + 1] = row
        y = y + rowH
    end

    -- ------------------------------------------------------------------
    -- Guild-wide settings
    -- ------------------------------------------------------------------
    -- These were in the personal options panel, which was wrong twice
    -- over: they are not personal (one officer sets them for everyone),
    -- and the panel they sat in is the one every member opens. They
    -- belong here, behind the cog only officers see.
    --
    -- Laid out in the same scrolling content as the rank rows, so a
    -- client with a larger font scrolls rather than overflows.
    y = y + 10

    local gw = content:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    gw:SetPoint("TOPLEFT", content, "TOPLEFT", 2, -y)
    gw:SetText("The guild page")
    gw:SetTextColor(unpack(PN.Skin.HEADING))
    y = y + 20

    local gwNote = content:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    gwNote:SetPoint("TOPLEFT", content, "TOPLEFT", 2, -y)
    gwNote:SetWidth(CONTENT_W - 8)
    gwNote:SetJustifyH("LEFT")
    gwNote:SetWordWrap(true)
    gwNote:SetTextColor(0.55, 0.52, 0.47)
    gwNote:SetText("Heading changes are shared with guildmates using GuildGate.")
    local noteH = 24
    if gwNote.GetStringHeight then
        local ok, h = pcall(gwNote.GetStringHeight, gwNote)
        if ok and type(h) == "number" and h > 0 then noteH = h end
    end
    y = y + noteH + 10

    -- "of the <guild>" in the heading.
    if PN.GuildTitle then
        local theBox = CreateFrame("CheckButton", nil, content,
            "UICheckButtonTemplate")
        theBox:SetSize(24, 24)
        theBox:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
        theBox.text = theBox:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        theBox.text:SetPoint("LEFT", theBox, "RIGHT", 4, 0)
        theBox.text:SetTextColor(unpack(PN.Skin.BODY))
        theBox:SetScript("OnClick", function(self)
            local wanted = self:GetChecked() and true or false
            if not PN.GuildTitle.SetUsesThe(wanted) then
                self:SetChecked(PN.GuildTitle.UsesThe())
                PN.Print("only an officer can change the guild title.")
            end
        end)
        win.theBox = theBox
        y = y + 30
    end

    -- The heading face.
    if PN.GuildTitle and PN.GuildTitle.AvailableFonts then
        local fontLabel = content:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        fontLabel:SetPoint("TOPLEFT", content, "TOPLEFT", 2, -(y + 4))
        fontLabel:SetText("Heading font")
        fontLabel:SetTextColor(unpack(PN.Skin.BODY))

        local items = {}
        for _, f in ipairs(PN.GuildTitle.AvailableFonts()) do
            items[#items + 1] = { text = f.label, value = f.id }
        end
        local fontDrop = PN.Skin.Dropdown(content, DROP_W, items,
            function(value)
                if not PN.GuildTitle.SetFont(value) then
                    PN.Print("only an officer can change the guild title.")
                end
                GS.Refresh()
            end, PN.GuildTitle.FontById(PN.GuildTitle.Font()).label)
        if fontDrop then
            fontDrop:SetPoint("TOPRIGHT", content, "TOPRIGHT", -2, -y)
        end
        win.fontDrop = fontDrop
        y = y + 34
    end

    content:SetHeight(math.max(y, 1))

    return win
end

return GS
