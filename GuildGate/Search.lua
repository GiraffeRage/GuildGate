-- GuildGate - minimap button and the search window
--
-- The button sits on the minimap edge at an angle the player can drag. The
-- window searches by tag, by subtag or by both, and can also search the
-- guild's Services listings. Clicking a result shows what we know of them.
--
-- LibDBIcon is not bundled: the button is 40 lines of trigonometry and one
-- fewer dependency to keep current.

local ADDON_NAME, PN = ...

PN.Search = PN.Search or {}
local Search = PN.Search

local MARK_SEARCH = "Interface\\Icons\\INV_Misc_Spyglass_02"
local ADDON_ICON  = "Interface\\AddOns\\GuildGate\\Media\\Icon64"

local button, win
local RefreshResults

local function Settings()
    return PN.Settings.Get()
end

-- ---------------------------------------------------------------------------
-- Minimap button

--- The minimap button's tooltip, in one place.
---
--- Separate from the OnEnter handler because button collectors re-home
--- loose buttons onto their own bar and draw their own tooltip.
---
--- Leatrix Plus is the one installed here. Its scan walks Minimap's
--- children and adopts any Button whose FRAME NAME does not contain
--- "LibDBIcon", hiding the original and showing "please ask the addon
--- author to use the standard LibDBIcon library instead". A plain
--- LibDataBroker object does not avoid that: the test is on the frame
--- name, not on whether a broker exists.
---
--- So when LibDBIcon is present we let it make the button -- its frames
--- are named LibDBIcon10_GuildGate and the scan skips them -- and only
--- fall back to our own frame when the library is missing. Both paths
--- draw this tooltip.
function Search.FillTooltip(owner)
    if owner then GameTooltip:SetOwner(owner, "ANCHOR_LEFT") end
    GameTooltip:AddLine("GuildGate")
    GameTooltip:AddLine("Left click to search, right click for settings",
        0.8, 0.8, 0.85)
    GameTooltip:Show()
end
-- ---------------------------------------------------------------------------

local function PositionButton()
    if not button or not Minimap then return end
    local angle = math.rad(Settings().minimapAngle or 220)
    local radius = (Minimap:GetWidth() / 2) + 10
    button:SetPoint("CENTER", Minimap, "CENTER",
        math.cos(angle) * radius, math.sin(angle) * radius)
end

--- Hand the button to LibDBIcon when the library is loaded.
---
--- Preferred over our own frame because a LibDBIcon button is what every
--- collector expects: it is named LibDBIcon10_GuildGate, so Leatrix's
--- "adopt anything not called LibDBIcon" scan leaves it alone, our own
--- tooltip survives, and the user gets the show/hide and drag handling
--- they already have for every other addon.
---
--- Entirely optional. LibStub is a global another addon has very likely
--- loaded; when it is absent we build our own button exactly as before.
--- Returns true when the library took it.
local function TryLibDBIcon()
    local ok, took = pcall(function()
        if type(LibStub) ~= "function" and type(LibStub) ~= "table" then
            return false
        end
        local ldb = LibStub("LibDataBroker-1.1", true)
        local icon = LibStub("LibDBIcon-1.0", true)
        if not (ldb and icon) then return false end

        local obj = ldb.GetDataObjectByName and ldb:GetDataObjectByName("GuildGate")
        if not obj then
            obj = ldb:NewDataObject("GuildGate", {
                type = "launcher",
                icon = ADDON_ICON,
                label = "GuildGate",
                OnClick = function(_, click)
                    if click == "RightButton" then
                        if PN.Options then PN.Options.Toggle() end
                    else
                        Search.Toggle()
                    end
                end,
                OnTooltipShow = function(tip)
                    if not tip then return end
                    tip:AddLine("GuildGate")
                    tip:AddLine("Left click to search, right click for settings",
                        0.8, 0.8, 0.85)
                end,
            })
        end
        if not obj then return false end

        -- LibDBIcon keeps its own position and hidden flag, so give it a
        -- table in our saved variables to write to.
        local cfg = PN.Settings.Get()
        cfg.minimapIcon = type(cfg.minimapIcon) == "table" and cfg.minimapIcon or {}
        if not icon:IsRegistered("GuildGate") then
            icon:Register("GuildGate", obj, cfg.minimapIcon)
        end
        Search.broker, Search.libIcon = obj, icon
        return true
    end)
    return ok and took or false
end

local function BuildButton()
    if button or not Minimap then return button end
    -- The library's button, when it is there, instead of our own.
    if TryLibDBIcon() then return nil end

    button = CreateFrame("Button", "GuildGateMinimapButton", Minimap)
    button:SetSize(31, 31)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(Minimap:GetFrameLevel() + 8)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")

    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetSize(19, 19)
    icon:SetPoint("CENTER", 0, 1)
    icon:SetTexture(ADDON_ICON)
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    -- Dragging moves it around the minimap edge.
    button:SetScript("OnDragStart", function(self) self.dragging = true end)
    button:SetScript("OnDragStop", function(self) self.dragging = false end)
    button:SetScript("OnUpdate", function(self)
        if not self.dragging then return end
        local mx, my = Minimap:GetCenter()
        local scale = Minimap:GetEffectiveScale()
        local cx, cy = GetCursorPosition()
        cx, cy = cx / scale, cy / scale
        Settings().minimapAngle = math.deg(math.atan2(cy - my, cx - mx)) % 360
        PositionButton()
    end)

    button:SetScript("OnClick", function(_, click)
        if click == "RightButton" then
            if PN.Options then PN.Options.Toggle() end
        else
            Search.Toggle()
        end
    end)

    button:SetScript("OnEnter", function(self)
        Search.FillTooltip(self)
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)

    PositionButton()
    Search.button = button
    return button
end

function Search.ApplyButtonSettings()
    local cfg = Settings()
    local show = cfg.minimapShow ~= false

    BuildButton()

    -- When LibDBIcon owns the button, it owns showing and hiding it too:
    -- our own frame does not exist on that path.
    if Search.libIcon then
        cfg.minimapIcon = type(cfg.minimapIcon) == "table" and cfg.minimapIcon or {}
        cfg.minimapIcon.hide = not show
        pcall(function()
            if show then
                Search.libIcon:Show("GuildGate")
            else
                Search.libIcon:Hide("GuildGate")
            end
        end)
        return
    end

    if not button then return end
    if not show then button:Hide() return end
    PositionButton()
    button:Show()
end

-- ---------------------------------------------------------------------------
-- Search window
-- ---------------------------------------------------------------------------

local function ClassColor(classFile)
    if classFile and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile] then
        local c = RAID_CLASS_COLORS[classFile]
        return c.r, c.g, c.b
    end
    return 0.9, 0.9, 0.95
end

local function BuildRow(index)
    local row = win.rows[index]
    if row then return row end

    row = CreateFrame("Button", nil, win.content)
    row:SetHeight(36)

    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    row.bg:SetColorTexture(0.55, 0.45, 0.28, 0.07)

    row.portrait = PN.Portrait.Create(row, 28)
    row.portrait:SetPoint("LEFT", row, "LEFT", 5, 0)

    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.name:SetPoint("TOPLEFT", row.portrait, "TOPRIGHT", 8, -1)
    row.name:SetJustifyH("LEFT")

    row.detail = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.detail:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -2)
    row.detail:SetTextColor(unpack(PN.Skin.MUTED))
    row.detail:SetJustifyH("LEFT")

    row:SetScript("OnEnter", function(self) self.bg:SetColorTexture(0.75, 0.62, 0.35, 0.18) end)
    row:SetScript("OnLeave", function(self) self.bg:SetColorTexture(0.55, 0.45, 0.28, 0.07) end)

    -- Shown only when a service row is expanded.
    -- A service has no face, but it does have an icon: the same one the
    -- guild page shows, so a listing looks the same in both places.
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(26, 26)
    row.icon:SetPoint("TOPLEFT", row, "TOPLEFT", 6, -5)
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.icon:Hide()


    row.more = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.more:SetJustifyH("LEFT")
    row.more:SetJustifyV("TOP")
    row.more:SetTextColor(0.82, 0.78, 0.70)
    row.more:SetWordWrap(true)
    row.more:Hide()

    -- A tiny +/- so the row reads as something that opens.
    row.arrow = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.arrow:SetPoint("TOPRIGHT", row, "TOPRIGHT", -8, -6)
    row.arrow:SetTextColor(unpack(PN.Skin.MUTED))
    row.arrow:SetText("")


    win.rows[index] = row
    return row
end

function RefreshResults()
    if not win then return end
    for _, row in ipairs(win.rows) do row:Hide() end

    local query = win.box:GetText() or ""
    local filter = table.concat({win.mode or "", query, win.kind or "", win.priceFilter or "",
        win.acquireFilter or "", tostring(PN.Settings.Get().searchGuildOnly),
        tostring(PN.Settings.Get().searchTrackedOnly)}, "\031")
    if win.lastFilter ~= filter then
        win.scroll:SetVerticalScroll(0)
        win.lastFilter = filter
        win.expanded = nil
    end
    local kind = win.kind or "Both"
    local y = 0
    local count = 0

    if win.mode == "Services" then
        local shown = 0
        for _, offer in ipairs(PN.Services.Search(query)) do
            -- The dropdowns narrow what Search returned. Both compare the
            -- stored words exactly, since both lists come from the same
            -- source the create form writes.
            local keepPrice = (not win.priceFilter)
                or (offer.price or "Free") == win.priceFilter
            local keepHow = (not win.acquireFilter)
                or (offer.acquire or "") == win.acquireFilter

            if keepPrice and keepHow then
                shown = shown + 1
                local row = BuildRow(shown)
                PN.Skin.PlaceRow(row, y)
                row.name:SetText(offer.title)
                row.name:SetTextColor(0.9, 0.9, 0.95)
                row.portrait:Hide()      -- a service has no face
                row.name:ClearAllPoints()
                row.icon:SetTexture(offer.icon or "Interface\\Icons\\INV_Misc_Note_01")
                row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                row.icon:Show()
                row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 8, -1)

                local bits = { "|cff66ccff" .. (offer.author or "?") .. "|r",
                               "|cffffd100" .. (offer.price or "Free") .. "|r" }
                if offer.keywords and #offer.keywords > 0 then
                    bits[#bits + 1] = table.concat(offer.keywords, ", ")
                end
                row.detail:SetText(table.concat(bits, "   -   "))

                -- Expanding a row shows what would not fit on one line.
                local key = (offer.author or "?") .. "/" .. (offer.title or "")
                local open = win.expanded and win.expanded[key]

                row.more:ClearAllPoints()
                row.more:SetPoint("TOPLEFT", row.detail, "BOTTOMLEFT", 0, -5)
                row.more:SetPoint("RIGHT", row, "RIGHT", -10, 0)

                if open then
                    local lines2 = {}
                    lines2[#lines2 + 1] = "|cff9d9d9dHow to acquire:|r "
                        .. (offer.acquire or "ask them")
                    if offer.details and offer.details ~= "" then
                        lines2[#lines2 + 1] = "|cff9d9d9dNotes:|r " .. offer.details
                    end
                    if offer.reagents and #offer.reagents > 0 then
                        local mats = {}
                        for _, r in ipairs(offer.reagents) do
                            if r.required ~= false then
                                mats[#mats + 1] = (r.count and r.count > 1)
                                    and (r.count .. "x " .. (r.name or "?"))
                                    or (r.name or "?")
                            end
                        end
                        if #mats > 0 then
                            lines2[#lines2 + 1] = "|cff9d9d9dYou supply:|r "
                                .. table.concat(mats, ", ")
                        end
                    end
                    row.more:SetText(table.concat(lines2, "\n"))
                    row.more:Show()
                    row.arrow:SetText("-")
                else
                    row.more:SetText("")
                    row.more:Hide()
                    row.arrow:SetText("+")
                end

                local top = 10 + math.max(14, PN.Skin.RowText(row.name, row, 40, 6, 26, open == true))
                local rowH = top + math.max(12, PN.Skin.RowText(row.detail, row, 40, top, 14, open == true)) + 8
                if open then
                    rowH = rowH + PN.Skin.RowText(row.more, row, 40, rowH, 14, true) + 8
                end
                row:SetHeight(rowH)

                row:SetScript("OnClick", function()
                    win.expanded = win.expanded or {}
                    win.expanded[key] = not win.expanded[key]
                    win.content.focusRow = row
                    RefreshResults()
                end)

                row:Show()
                y = y + rowH + 4
            end
        end
        count = shown
    else
        local kindArg = (kind == "Tags" and "tag") or (kind == "Subtags" and "subtag") or "both"

        -- Guildmates only, when the box is ticked. IsGuildMember answers
        -- nil (not false) while the roster is still arriving, and a nil
        -- keeps the row: blanking every result for the first seconds after
        -- login would read as the search being broken.
        local found = PN.Data.Search(query, kindArg)
        if PN.Settings.Get().searchGuildOnly ~= false
            and PN.Ranks and PN.Ranks.IsGuildMember then
            local kept = {}
            for _, rec in ipairs(found) do
                if PN.Ranks.IsGuildMember(rec.name) ~= false then
                    kept[#kept + 1] = rec
                end
            end
            found = kept
        end

        -- Tracked by me.
        if PN.Settings.Get().searchTrackedOnly and PN.Tracking then
            local kept = {}
            for _, rec in ipairs(found) do
                if PN.Tracking.Is(rec.name, rec.realm) then
                    kept[#kept + 1] = rec
                end
            end
            found = kept
        end

        for i, result in ipairs(found) do
            local rec = PN.Profiles.Get(result.name)
            rec.name,rec.realm,rec._match=result.name,result.realm,result._match
            rec.sharedOnly=result.sharedOnly
            local row = BuildRow(i)
            PN.Skin.PlaceRow(row, y)
            local r, g, b = ClassColor(rec.classFile)
            row.name:SetText(rec.name or "?")
            row.name:SetTextColor(r, g, b)
            -- Rows are pooled across modes: clear anything the service
            -- branch left on this one.
            row.more:Hide()
            row.arrow:SetText("")
            row.icon:Hide()        -- the portrait takes this spot for players
            row:SetHeight(44)
            row.portrait:Show()
            row.name:ClearAllPoints()
            row.name:SetPoint("TOPLEFT", row.portrait, "TOPRIGHT", 8, -1)
            local nameH = PN.Skin.RowText(row.name, row, 41, 6, 10, false)
            row.portrait:Update({
                raceFile = rec.raceFile, sex = rec.sex, classFile = rec.classFile,
            })

            local bits = {}
            if rec.level and rec.level > 0 then bits[#bits + 1] = "Level " .. rec.level end
            if rec.class then bits[#bits + 1] = rec.class end
            if rec.guild then bits[#bits + 1] = "<" .. rec.guild .. ">" end
            if rec._match then bits[#bits + 1] = "|cff00ff00" .. rec._match .. "|r" end
            if rec.zone then bits[#bits + 1] = rec.zone end
            row.detail:SetText(#bits > 0 and table.concat(bits, "  -  ") or "nothing else recorded")

            local detailTop = 10 + math.max(14, nameH)
            local detailH = PN.Skin.RowText(row.detail, row, 41, detailTop, 10, false)
            row:SetHeight(math.max(44, detailTop + detailH + 7))
            local recName, recRealm, hostile = rec.name, rec.realm, rec.faction == "hostile"
            row:SetScript("OnClick", function()
                -- Picking a result finishes the search, so close it rather
                -- than leaving it stacked over the note window.
                if win then win:Hide() end
                PN.Window.OpenForPlayer(recName, recRealm, hostile)
                if rec.sharedOnly then PN.Window.ShowPane(2) end
            end)
            row:Show()
            y = y + row:GetHeight() + 4
            count = i
        end
    end

    win.summary:SetText(count == 0 and "Nothing matched." or (count .. " found"))
    win.content:Finish(math.max(y - 4, 1))
end

local function BuildWindow()
    if win then return win end

    local cfg = Settings()
    win = PN.Skin.Window("GuildGateSearchFrame", UIParent, "GuildGate", ADDON_ICON)
    -- Your own settings, reachable from here too.
    win.settingsCog = PN.Skin.SettingsCog(win)
    win:SetSize(550, 480)
    win:SetPoint(cfg.searchPoint or "CENTER", UIParent, cfg.searchPoint or "CENTER",
        cfg.searchX or 0, cfg.searchY or 0)
    win:SetFrameStrata("DIALOG")
    win:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, _, x, y = self:GetPoint()
        local c = Settings()
        c.searchPoint, c.searchX, c.searchY = point, x, y
    end)
    win:Hide()
    tinsert(UISpecialFrames, "GuildGateSearchFrame")

    -- Two tabs rather than one button cycling through modes: looking for a
    -- person and looking for a service are different jobs, so each gets its
    -- own field and its own results.
    win.tabs = PN.Skin.SideTabs(win, {
        { label = "Players",  icon = "Interface\\Icons\\Achievement_GuildPerk_EverybodysFriend" },
        { label = "Services", icon = "Interface\\Icons\\Trade_BlackSmithing" },
    }, function(i)
        Search.SetMode(i == 2 and "Services" or "Players")
    end, 40)

    -- Body, inside the template's inset where there is one.
    local body = CreateFrame("Frame", nil, win)
    if win.Inset then
        body:SetPoint("TOPLEFT", win.Inset, "TOPLEFT", 6, -6)
        body:SetPoint("BOTTOMRIGHT", win.Inset, "BOTTOMRIGHT", -6, 6)
    else
        body:SetPoint("TOPLEFT", win, "TOPLEFT", 14, -60)
        body:SetPoint("BOTTOMRIGHT", win, "BOTTOMRIGHT", -14, 14)
    end
    win.body = body

    -- Card 1: what you are looking for.
    local queryCard = PN.Skin.Card(body, MARK_SEARCH)
    queryCard:SetPoint("TOPLEFT", body, "TOPLEFT", 0, 0)
    queryCard:SetPoint("TOPRIGHT", body, "TOPRIGHT", 0, 0)
    -- 112, not 84: the two dropdowns are stacked in a column beside
    -- the search box, and the checkboxes sit on their own line under
    -- it, so the card carries three rows of content now.
    queryCard:SetHeight(112)
    win.queryCard = queryCard
    win.queryTitle = PN.Skin.CardTitle(queryCard, "Find a player")

    local box = PN.Skin.SearchBox(queryCard, "tag, subtag or name")
    box:SetWidth(190)
    box:SetPoint("TOPLEFT", queryCard, "TOPLEFT", 18, -32)
    box:SetScript("OnTextChanged", function(self)
        if win.pick and win.pick.pnValue and self:GetText() ~= win.pick.pnValue then
            win.pick.pnValue = nil
            PN.Skin.DropText(win.pick, "Pick a tag")
        end
        RefreshResults()
    end)
    win.box = box

    -- The tags that can be picked, for the current match kind. Rebuilt
    -- whenever that kind changes, since it decides which list is offered.
    local function TagItems()
        local kindArg = (win.kind == "Subtags" and "subtag")
            or (win.kind == "Tags" and "tag") or "both"
        local items = { { text = "Pick a tag", value = nil } }
        for _, tagName in ipairs(PN.Data.KnownTags(kindArg) or {}) do
            items[#items + 1] = {
                text = PN.Tags.Decorate(tagName, 14),
                value = tagName,
            }
        end
        return items
    end

    -- Players only: which field of theirs to match on. A dropdown, like the
    -- note window's tag picker, rather than a button that cycles blind.
    local kindDrop = PN.Skin.Dropdown(queryCard, 184, {
        { text = "Both",    value = "Both" },
        { text = "Tags",    value = "Tags" },
        { text = "Subtags", value = "Subtags" },
    }, function(value)
        win.kind = value or "Both"
        if win.pick and win.pick.SetItems then
            win.pick:SetItems(TagItems())
        end
        RefreshResults()
    end, "Both")
    kindDrop:SetPoint("TOPLEFT", box, "TOPRIGHT", 10, 2)
    win.kindButton = kindDrop
    win.kind = "Both"
    kindDrop:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("What to match")
        GameTooltip:AddLine("Tags, subtags, or both.", 0.8, 0.8, 0.85, true)
        GameTooltip:Show()
    end)
    kindDrop:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- Guildmates only, matching the box on the guild page. Notes are kept
    -- on anyone met anywhere, so a search for a common tag can bury the
    -- handful of guildmates among strangers. Players mode only: a service
    -- is listed by a guildmate by definition.
    local guildOnly = CreateFrame("CheckButton", nil, queryCard, "UICheckButtonTemplate")
    guildOnly:SetSize(20, 20)
    guildOnly.text = guildOnly:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    guildOnly.text:SetPoint("LEFT", guildOnly, "RIGHT", 2, 0)
    guildOnly.text:SetText("guild only")
    guildOnly.text:SetTextColor(unpack(PN.Skin.MUTED))
    guildOnly:SetChecked(PN.Settings.Get().searchGuildOnly ~= false)
    guildOnly:SetScript("OnClick", function(self)
        PN.Settings.Get().searchGuildOnly = self:GetChecked() and true or false
        RefreshResults()
    end)
    guildOnly:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Guild members only")
        GameTooltip:AddLine(
            "Show only players on the guild roster. Untick to search "
            .. "everyone this character has notes on.",
            0.8, 0.8, 0.85, true)
        GameTooltip:Show()
    end)
    guildOnly:SetScript("OnLeave", function() GameTooltip:Hide() end)
    win.guildOnly = guildOnly

    -- Known tags, so the player can pick instead of typing.
    local pick = PN.Skin.Dropdown(queryCard, 184, TagItems(), function(value)
        if value then
            win.box:SetText(value)
        else
            win.box:SetText("")
        end
        RefreshResults()
    end, "Pick a tag")
    -- Under the kind dropdown, not beside it: stacked, each keeps
    -- its full width and the box gets the row back.
    pick:SetPoint("TOPLEFT", kindDrop, "BOTTOMLEFT", 0, -4)
    win.pick = pick

    -- Second row, under the search box. On one line with the two
    -- dropdowns the row needed 654px inside a 472px card, so the box
    -- was squeezed to its 90px floor and the dropdowns to 60 -- which
    -- is why they read "Bo..." and "Pic...".
    guildOnly:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 2, -8)

    -- Tracked by me: the people this character asked to be alerted about.
    local trackedOnly = CreateFrame("CheckButton", nil, queryCard, "UICheckButtonTemplate")
    trackedOnly:SetSize(20, 20)
    trackedOnly:SetPoint("LEFT", guildOnly.text, "RIGHT", 10, 0)
    trackedOnly.text = trackedOnly:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    trackedOnly.text:SetPoint("LEFT", trackedOnly, "RIGHT", 2, 0)
    trackedOnly.text:SetText("tracked by me")
    trackedOnly.text:SetTextColor(unpack(PN.Skin.MUTED))
    trackedOnly:SetChecked(PN.Settings.Get().searchTrackedOnly and true or false)
    trackedOnly:SetScript("OnClick", function(self)
        PN.Settings.Get().searchTrackedOnly = self:GetChecked() and true or false
        RefreshResults()
    end)
    trackedOnly:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Tracked by me")
        GameTooltip:AddLine("Only players you have asked to be alerted "
            .. "about on sight.", 0.8, 0.8, 0.85, true)
        GameTooltip:Show()
    end)
    trackedOnly:SetScript("OnLeave", function() GameTooltip:Hide() end)
    win.trackedOnly = trackedOnly

    -- Services only, sharing the row the tag pickers use for players. The
    -- options come from Services.PRICE_KINDS, the same list the create form
    -- offers, so the filter can never list a type nothing can be saved as.
    local priceItems = { { text = "Any payment", value = "" } }
    for _, kind in ipairs((PN.Services and PN.Services.PRICE_KINDS) or {}) do
        priceItems[#priceItems + 1] = { text = kind, value = kind }
    end
    local priceFilter = PN.Skin.Dropdown(queryCard, 184, priceItems, function(value)
        win.priceFilter = (value ~= "" and value) or nil
        RefreshResults()
    end, "Any payment")
    priceFilter:SetPoint("TOPLEFT", box, "TOPRIGHT", 10, 2)
    win.priceDrop = priceFilter
    priceFilter:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Payment")
        GameTooltip:AddLine("Show only listings of this type.", 0.8, 0.8, 0.85, true)
        GameTooltip:Show()
    end)
    priceFilter:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- And how to acquire, beside it.
    local acquireItems = { { text = "Any method", value = "" } }
    for _, kind in ipairs((PN.Services and PN.Services.ACQUIRE_KINDS) or {}) do
        acquireItems[#acquireItems + 1] = { text = kind, value = kind }
    end
    local acquireFilter = PN.Skin.Dropdown(queryCard, 184, acquireItems, function(value)
        win.acquireFilter = (value ~= "" and value) or nil
        RefreshResults()
    end, "Any method")
    acquireFilter:SetPoint("TOPLEFT", priceFilter, "BOTTOMLEFT", 0, -4)
    win.acquireDrop = acquireFilter


    -- Fit the query row to the card. The dropdowns are STACKED to the
    -- right of the box, so only ONE of them is on the box's line and
    -- the box gets the rest of the width. Side by side, this row needed
    -- 654px inside a 472px card: the box hit its 90px floor and the
    -- dropdowns were cut to 60, which is why they read as truncated.
    --
    -- The widths are measured, not assumed. An earlier version added up
    -- the players-mode dropdowns as fixed numbers, so when the services
    -- filters (which are wider) were showing instead, the row ran past
    -- the card's right edge.
    local function FitQueryRow()
        local inner = (queryCard:GetWidth() or 0) - 18 * 2
        if inner <= 0 then return end

        -- The visible dropdowns, which are stacked in one column. The
        -- column is as wide as its widest member, so that -- not the
        -- sum -- is what the box has to give up.
        local live = {}
        for _, widget in ipairs({ kindDrop, pick, priceFilter, acquireFilter }) do
            if widget and widget.IsShown and widget:IsShown() then
                widget.fullWidth = widget.fullWidth or widget:GetWidth() or 0
                live[#live + 1] = widget
            end
        end

        local colW = 0
        for _, widget in ipairs(live) do
            colW = math.max(colW, widget.fullWidth or 0)
        end

        local BOX_MIN, BOX_MAX, GAP = 90, 320, 10
        local box_w = math.max(BOX_MIN, math.min(BOX_MAX, inner - colW - GAP))

        -- Still over, on a very narrow card? Then the column gives up
        -- the rest, rather than the dropdowns hanging off the edge.
        local over = (box_w + colW + GAP) - inner
        if over > 0 then
            for _, widget in ipairs(live) do
                widget:SetWidth(math.max(60, (widget.fullWidth or 0) - over))
            end
        else
            for _, widget in ipairs(live) do
                widget:SetWidth(widget.fullWidth or widget:GetWidth() or 0)
            end
        end

        box:SetWidth(box_w)
    end
    win.FitQueryRow = FitQueryRow
    queryCard:HookScript("OnSizeChanged", FitQueryRow)

    local summary = queryCard:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    summary:SetTextColor(unpack(PN.Skin.MUTED))
    -- Under the checkbox line, which took the space below the box.
    summary:SetPoint("TOPLEFT", guildOnly, "BOTTOMLEFT", 0, -6)
    win.summary = summary

    -- Card 2: the results.
    local listCard = PN.Skin.Card(body, nil)
    listCard:SetPoint("TOPLEFT", queryCard, "BOTTOMLEFT", 0, -8)
    listCard:SetPoint("TOPRIGHT", queryCard, "BOTTOMRIGHT", 0, -8)
    listCard:SetPoint("BOTTOM", body, "BOTTOM", 0, 0)
    win.listCard = listCard
    win.listTitle = PN.Skin.CardTitle(listCard, "Results")

    local well = PN.Skin.Well(listCard)
    well:SetPoint("TOPLEFT", listCard, "TOPLEFT", 11, -28)
    well:SetPoint("BOTTOMRIGHT", listCard, "BOTTOMRIGHT", -11, 10)

    local content, scroll = PN.Skin.ScrollList(well, 6, 6, 7, 23)
    win.scroll, win.content, win.rows = scroll, content, {}

    Search.SetMode("Players")

    win.RefreshTags = function() win.pick:SetItems(TagItems()) end
    Search.window = win
    return win
end

--- Switch between looking for players and looking for services. Each mode
--- has its own prompt and its own controls, so the window always says what
--- it is about to search rather than leaving it to a button's label.
function Search.SetMode(mode)
    if not win then return end
    win.mode = mode
    -- Leaving services mode drops what was open: coming back to a stale
    -- set of expanded rows is more surprising than starting collapsed.
    win.expanded = nil

    local players = (mode ~= "Services")

    PN.Skin.SelectTab(win.tabs, players and 1 or 2)
    win.queryTitle:SetText(players and "Find a player" or "Find a service")
    win.listTitle:SetText(players and "Players" or "Services")

    win.kindButton:SetShown(players)
    win.pick:SetShown(players)
    -- Players mode only: every service is listed by a guildmate anyway.
    if win.guildOnly then win.guildOnly:SetShown(players) end
    if win.trackedOnly then win.trackedOnly:SetShown(players) end
    if win.priceDrop then win.priceDrop:SetShown(not players) end
    if win.acquireDrop then win.acquireDrop:SetShown(not players) end

    -- Which dropdowns are showing just changed, so the search box has to be
    -- re-measured: this is the moment the row would otherwise overflow.
    if win.FitQueryRow then win.FitQueryRow() end

    if win.box.hint then
        win.box.hint:SetText(players and "tag, subtag or name"
            or "item, keyword or crafter")
    end
    win.box:SetText("")
    if win.RefreshTags and players then win.RefreshTags() end

    RefreshResults()
end

function Search.Toggle()
    BuildWindow()
    if win:IsShown() then
        win:Hide()
    else
        win:Show()
        win.RefreshTags()
        if win.Raise then pcall(win.Raise, win) end
        RefreshResults()
        win.box:SetFocus()
    end
end

--- The window, once built. Tests only, mirroring CalendarPane.__Window.
function Search.__Window() return win end

function Search.Refresh()
    if win and win:IsShown() then RefreshResults() end
end

return Search
