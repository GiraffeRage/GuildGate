-- GuildGate - a tab of our own on the guild window.
--
-- The page lies over the whole guild window, like Grudgekeeper's does, and
-- shows what the guild can do for each other: every service anyone has
-- listed, with a search over them and over the players themselves.
--
-- The rules this follows are Grudgekeeper's, and they matter:
--   - Nothing of the game's is hidden, moved or switched. The page is laid
--     over the window; CommunitiesFrame:SetDisplayMode is never called from
--     here, because a view the game did not choose itself leaves its roster
--     unable to refresh the next time the player asks for it.
--   - No secure button hangs on the window. One would make the whole guild
--     window protected, and then any addon could stop it opening in combat.
--   - The game's view wins: clicking one of its tabs puts our page away.
--   - Our tab only shows when the window is on the guild, which the game's
--     own Info tab showing is what tells us.
local ADDON, PN = ...

local GuildTab = {}
PN.GuildTab = GuildTab

-- The game's tabs down the window's right edge, top to bottom.
local THEIR_TABS = {
    "ChatTab", "RosterTab", "GuildBenefitsTab",
    "GuildInfoTab", "GuildPreferredPlaySettingsTab",
}

-- The page, in the window's own units. The window is 814 x 426 and its
-- frame's background runs a few units inside that, so the page sits just
-- within the bronze edge with the title bar left clear.
local PAGE = { 6, -22, -5, 5 }
local PAGE_W = 814 - PAGE[1] + PAGE[3]
local PAGE_H = 426 + PAGE[2] - PAGE[4]
-- Over everything the window holds: its chat box is at 1200, a member's
-- details at 1000, the title 510.
local LEVEL = 1300

local ICON = "Interface\\AddOns\\GuildGate\\Media\\Icon64"
-- The guild calendar button's face. Shipped rather than borrowed:
-- see where it is used for why nothing in the game's art fits.
local CALENDAR_ICON = "Interface\\AddOns\\GuildGate\\Media\\CalendarIcon64"

local host, tab, view
local chosen, seenMode = false, nil

local function Settings()
    return PN.Settings.Get()
end

local function Theirs(fn)
    for _, key in ipairs(THEIR_TABS) do
        local t = host and host[key]
        if type(t) == "table" then fn(t, key) end
    end
end

--- Which view the game is on, so we can tell when it changed under us.
local function Mode()
    if not host then return nil end
    if type(host.GetDisplayMode) == "function" then
        local ok, mode = pcall(host.GetDisplayMode, host)
        if ok then return mode end
    end
    local ok, mode = pcall(function() return host.displayMode end)
    return ok and mode or nil
end

local function Recheck()
    if not host then return end
    -- Put the game's own checked state back the way it had it.
    if type(host.UpdateCommunitiesTabs) == "function" then
        pcall(host.UpdateCommunitiesTabs, host)
    end
end

-- ---------------------------------------------------------------------------
-- The page
-- ---------------------------------------------------------------------------

-- "Players we know" keeps its header (title and the two filter checkboxes)
-- clear of the list, and the list itself scrolls. NOTE_ROWS is a pool of
-- reusable row frames, not a cap on how many players can be listed: Fill
-- grows the pool on demand, so a long list scrolls rather than truncating.
local NOTE_HEAD_H = 52
local NOTE_ROWS = 14
local ROW_H = 48

-- The "Players we know" cards stand taller than a list line: a name, a
-- details line and a strip of tag icons. Separate from ROW_H, which the
-- services list uses and must not grow with them.
-- The PITCH from one card to the next, not the card's own height: the
-- card body (row.bg) stops 20px short of this, and the tag icons
-- straddle that lower edge so they hang off the card the way they used
-- to. The leftover 20px is the clear air that keeps them from landing
-- on the card below -- at a 42 pitch with no such gap, they did.
local NOTE_ROW_H = 51
-- How far the card body stops short of the pitch.
local NOTE_CARD_FOOT = 11

--- Every service anyone has listed, mine and the guild's, newest first.
-- Declared here because Fill() below is written before them.
local AllNoted, BuildNoteRow, BuildRow

--- Everything the guild needs, shaped like AllServices so the same rows can
--- draw either list. Needs sweeps itself on read, so nothing stale appears.
local function AllNeeds()
    local out = {}
    if not (PN.Needs and PN.Needs.Search) then return out end
    for _, entry in ipairs(PN.Needs.Search("")) do
        out[#out + 1] = {
            author = entry.author,
            title = entry.title,
            kind = entry.kind, expiry = entry.expiry,
            details = entry.details,
            icon = entry.icon,
            ts = entry.ts,
        }
    end
    return out
end

local function AllServices()
    local out = {}
    if PN.Services and PN.Services.SweepAll then PN.Services.SweepAll() end
    local store = PN.Services and PN.Services.Store and PN.Services.Store()
    if type(store) ~= "table" then return out end

    local me = PN.MyFullName()
    for _, entry in ipairs(store.services or {}) do
        out[#out + 1] = {
            author = me, title = entry.title, price = entry.price, acquire = entry.acquire,
            details = entry.details, icon = entry.icon, ts = entry.ts,
        }
    end
    for author, list in pairs(store.guildServices or {}) do
        -- Our own broadcasts echoed back are already in the list above.
        local selfEcho = PN.Services.IsSelfAuthor and PN.Services.IsSelfAuthor(author)
        for _, entry in ipairs(not selfEcho and list or {}) do
            out[#out + 1] = {
                author = author, title = entry.title, price = entry.price, acquire = entry.acquire,
                details = entry.details, icon = entry.icon, ts = entry.ts,
            }
        end
    end

    table.sort(out, function(a, b)
        if (a.ts or 0) ~= (b.ts or 0) then return (a.ts or 0) > (b.ts or 0) end
        return (a.title or "") < (b.title or "")
    end)
    return out
end

local function Matches(entry, needle)
    if needle == "" then return true end
    local fields = { entry.title, entry.author or "", entry.price or "", entry.details or "", entry.kind or "", entry.acquire or "" }
    for _, field in ipairs(fields) do
        if type(field) == "string" and field:lower():find(needle, 1, true) then
            return true
        end
    end
    return false
end

local function Fill()
    if not view then return end
    local needle = (view.box:GetText() or ""):lower()
    needle = needle:gsub("^%s+", ""):gsub("%s+$", "")

    local all = (view.pane == "needed") and AllNeeds() or AllServices()
    local shown = {}
    for _, entry in ipairs(all) do
        if Matches(entry, needle) then shown[#shown + 1] = entry end
    end

    local list = view.list
    if not list then return end
    view.listEmpty:SetShown(#shown == 0)
    if #shown == 0 then
        local message = view.pane == "needed" and "No requests yet. Right-click your portrait, choose My Services and Needs, then open Needs."
            or "No services yet. Right-click your portrait, choose My Services and Needs, then open Services."
        view.listEmpty:SetText(needle ~= "" and "No matches. Try another search." or message)
    end
    for i = #view.rows + 1, #shown do view.rows[i] = BuildRow(list, i) end
    local y = 0
    for i, row in ipairs(view.rows) do
        local entry = shown[i]
        row.entry = entry
        if not entry then
            row:Hide()
        else
            PN.Skin.PlaceRow(row, y)
            row.key = (entry.author or "?") .. "/" .. (entry.title or "") .. "/" .. tostring(entry.ts)
            local open = view.openRow == row.key
            row.icon:SetTexture(entry.icon or "Interface\\Icons\\INV_Misc_Note_01")
            row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            row.title:SetText(entry.title or "")
            row.who:SetText(entry.author or "")
            row.arrow:SetText(open and "-" or "+")
            local whoW = math.min(145, math.max(40, (row.who.GetUnboundedStringWidth and row.who:GetUnboundedStringWidth() or 120) + 2))
            row.who:SetWidth(whoW)
            row.who:SetWordWrap(open)
            local titleH = PN.Skin.RowText(row.title, row, 44, 8, whoW + 34, open)
            local top = 12 + math.max(14, titleH, row.who:GetStringHeight() or 0)
            local bits = {}
            if view.pane == "needed" then
                local category = entry.kind or "Other"
                for _, kind in ipairs(PN.Needs.ICONS) do
                    if kind.key == category then category = kind.name break end
                end
                bits[1] = "|cffffd100" .. category .. "|r"
                if entry.expiry then bits[#bits + 1] = entry.expiry end
            else
                bits[1] = "|cffffd100" .. (entry.price or "Free") .. "|r"
                if open then bits[#bits + 1] = entry.acquire or "Ask the crafter" end
            end
            local notes = entry.details or ""
            if not open and notes ~= "" then bits[#bits + 1] = notes end
            row.detail:SetText(table.concat(bits, "   -   "))
            local detailH = PN.Skin.RowText(row.detail, row, 44, top, 24, open)
            local bottom = top + math.max(12, detailH)
            row.more:SetShown(open and notes ~= "")
            if row.more:IsShown() then
                row.more:SetText(notes)
                bottom = bottom + 7
                bottom = bottom + PN.Skin.RowText(row.more, row, 44, bottom, 18, true)
            end
            -- Use the measured value for the next anchor as well. A hidden
            -- frame can report its previous height until the next layout pass.
            local measuredHeight = math.max(ROW_H, bottom + 10)
            row:SetHeight(measuredHeight)
            row.bg:SetColorTexture(0, 0, 0, open and 0.81 or (i % 2 == 0 and 0.74 or 0.70))
            y = y + measuredHeight + 6
        end
    end
    list:Finish(y - 4)

    -- The noted players, narrowed by their OWN filter box.
    --
    -- A name is matched on each word as well as the whole, so "work" finds
    -- "Needle Work": names here are always two words and a player is as
    -- likely to be remembered by either half.
    local noteNeedle = (view.noteBox and view.noteBox:GetText() or ""):lower()
    noteNeedle = noteNeedle:gsub("^%s+", ""):gsub("%s+$", "")

    local noted, notedShown = AllNoted(), {}

    -- Guildmates only, when the box above the column is ticked. This culls
    -- the list BEFORE the text filter, so the summary strip's "N of M"
    -- counts both describe the list actually on screen rather than quietly
    -- counting people the player cannot see.
    --
    -- IsGuildMember answers nil, not false, when the roster has not arrived
    -- from the server yet. Treating that as "not a member" would blank the
    -- whole column for the first seconds after login, which looks exactly
    -- like data loss, so an unknown answer keeps the row.
    if PN.Settings.Get().guildOnlyNotes ~= false
        and PN.Ranks and PN.Ranks.IsGuildMember then
        local kept = {}
        for _, entry in ipairs(noted) do
            if PN.Ranks.IsGuildMember(entry.name) ~= false then
                kept[#kept + 1] = entry
            end
        end
        noted = kept
    end

    -- Tracked by me, the same way: cull before the text filter so the
    -- summary's counts describe what is actually on screen.
    if PN.Settings.Get().guildOnlyTracked and PN.Tracking then
        local kept = {}
        for _, entry in ipairs(noted) do
            if PN.Tracking.Is(entry.name, entry.realm) then
                kept[#kept + 1] = entry
            end
        end
        noted = kept
    end
    for _, entry in ipairs(noted) do
        local hit = noteNeedle == ""
        if not hit then
            local who = type(entry.name) == "string" and entry.name:lower() or ""
            if who:find(noteNeedle, 1, true) then
                hit = true
            else
                for word in who:gmatch("%S+") do
                    if word:find(noteNeedle, 1, true) then hit = true break end
                end
            end
            if not hit and type(entry.note) == "string"
                and entry.note:lower():find(noteNeedle, 1, true) then
                hit = true
            end
            if not hit then
                for _, tagName in ipairs(entry.tags or {}) do
                    if tostring(tagName):lower():find(noteNeedle, 1, true) then
                        hit = true
                        break
                    end
                end
            end
            -- Class and guild too: both are natural things to type when
            -- hunting for somebody half-remembered.
            if not hit and type(entry.class) == "string"
                and entry.class:lower():find(noteNeedle, 1, true) then
                hit = true
            end
            if not hit and type(entry.guild) == "string"
                and entry.guild:lower():find(noteNeedle, 1, true) then
                hit = true
            end
        end
        if hit then notedShown[#notedShown + 1] = entry end
    end

    -- Grow the pool to fit. The list scrolls now, so the only limit on how
    -- many players it shows is how many there are; rows beyond the pool
    -- used to be dropped silently off the bottom of the card.
    if view.noteList then
        for i = #view.noteRows + 1, #notedShown do
            view.noteRows[i] = BuildNoteRow(view.noteList, i)
        end
        -- The scroll child has to be as tall as its contents, or the bar
        -- has nothing to scroll through.
        -- NOTE_ROW_H, the same constant BuildNoteRow positions these
        -- rows by: a second pitch would drift out of step with them.
        view.noteList:Finish(#notedShown * NOTE_ROW_H)

        -- Something to read when there is nobody to list. Events, Needs
        -- and Services each say why they are empty; this card alone drew
        -- a title, a filter box and two checkboxes over blank parchment,
        -- which reads as broken rather than as new.
        if not view.noteEmpty then
            view.noteEmpty = view.noteList:CreateFontString(
                nil, "OVERLAY", "GameFontNormal")
            view.noteEmpty:SetTextColor(unpack(PN.Skin.OnPaper(view.noteList)
                and PN.Skin.INK_MUTED or PN.Skin.MUTED))
            view.noteEmpty:SetPoint("TOPLEFT", view.noteList, "TOPLEFT", 6, -6)
            view.noteEmpty:SetPoint("RIGHT", view.noteList, "RIGHT", -6, 0)
            view.noteEmpty:SetJustifyH("LEFT")
            view.noteEmpty:SetJustifyV("TOP")
            view.noteEmpty:SetWordWrap(true)
        end
        if #notedShown > 0 then
            view.noteEmpty:Hide()
        else
            -- Two reasons to be empty, and the player can act on each:
            -- loosen the filter, or go write a note. #noted counts every
            -- player we hold BEFORE filtering, so it tells the two apart.
            local why
            if #noted > 0 then
                why = "No player here matches what you are looking for. "
                   .. "Clear the filter, or untick the boxes above, to see "
                   .. "everyone you know."
            else
                why = "Nobody yet. Right-click another player's portrait and choose Player Note to write a note or Tags to add a tag."
            end
            view.noteEmpty:SetText(why)
            view.noteEmpty:Show()
        end
    end

    for i, row in ipairs(view.noteRows) do
        local entry = notedShown[i]
        if entry then
            local who = entry.name or ""
            if not entry.mine then who = who .. "  |cff6688aa(guild)|r" end
            row.who:SetText(who)

            -- The player's own class colour, as the chat frame uses. A
            -- class we have never recorded returns nil, and the name keeps
            -- the default ink rather than being given a guessed hue.
            local cr, cg, cb = PN.Tags.ClassColor(entry.classFile)
            if cr then
                row.who:SetTextColor(cr, cg, cb)
            else
                row.who:SetTextColor(unpack(PN.Skin.HEADING))
            end

            -- Tag ICONS only. Tags are still gated by the rank of whoever wrote
            -- them, so a large guild does not drown this column.
            --
            -- The note is deliberately NOT drawn here any more: it is the long
            -- free text, it is what pushed these rows wide, and the card opens
            -- the player's note page on click anyway. The tooltip still shows
            -- it on hover.
            local tags = {}
            if PN.Ranks.TagsVisibleFrom(entry) then
                for _, tagName in ipairs(entry.tags or {}) do
                    tags[#tags + 1] = tagName
                end
            end
            for i, art in ipairs(row.tagIcons) do
                local tagName = tags[i]
                if tagName then
                    art:SetTexture(PN.Tags.IconPath(tagName))
                    art:Show()
                else
                    art:Hide()
                end
            end
            local spare = #tags - #row.tagIcons
            row.tagMore:SetText(spare > 0 and ("+" .. spare) or "")

            -- Level and where they were last seen, on the line the row
            -- already had and was leaving blank. Kept to ONE short line:
            -- this is the narrow column, and the zone is the longest
            -- fact here, so it is truncated rather than allowed to push
            -- the row wider than the card.
            local facts = {}
            if entry.level and entry.level > 0 then
                facts[#facts + 1] = "Level " .. entry.level
            end
            if entry.zone and entry.zone ~= "" then
                local zone = entry.zone
                if #zone > 22 then zone = zone:sub(1, 21) .. "..." end
                facts[#facts + 1] = zone
            end
            row.detail:SetText(table.concat(facts, "  -  "))
            row.entry = entry
            row:Show()
        else
            row.entry = nil
            row:Hide()
        end
    end

    local total = #all
    local parts = {}
    -- The same strip shows services on one tab and needs on the other, so
    -- the noun follows the tab. It read "service(s)" on both.
    local thing = (view.pane == "needed") and "need" or "service"
    local function plural(n, word)
        return n .. " " .. word .. ((n == 1) and "" or "s")
    end
    if total == 0 then
        parts[#parts + 1] = (view.pane == "needed")
            and "nothing needed yet" or "no services listed yet"
    elseif #shown == total then
        parts[#parts + 1] = plural(total, thing)
    else
        parts[#parts + 1] = string.format("%d of %s", #shown, plural(total, thing))
    end
    if #noted > 0 then
        if #notedShown == #noted then
            parts[#parts + 1] = plural(#noted, "player") .. " noted"
        else
            parts[#parts + 1] = string.format("%d of %s", #notedShown,
                plural(#noted, "player"))
        end
    end
    view.summary:SetText(table.concat(parts, "   -   "))
end
GuildTab.Fill = Fill

function BuildRow(parent, index)
    local row = CreateFrame("Button", nil, parent)
    row:SetSize(1, ROW_H)
    -- Positioned in Fill, not here: an expanded row is taller than ROW_H, so
    -- every row below it has to move down by however much it grew.
    row.index = index

    -- Zebra striping, the look this list had before 3.0. The
    -- parchment is the page ground behind these rows now.
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    row.bg:SetColorTexture(0, 0, 0, index % 2 == 0 and 0.72 or 0.62)

    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(28, 28)
    row.icon:SetPoint("TOPLEFT", row, "TOPLEFT", 8, -10)

    row.title = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.title:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 8, -1)
    row.title:SetJustifyH("LEFT")

    row.who = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.who:SetPoint("TOPRIGHT", row, "TOPRIGHT", -24, -8)
    row.who:SetJustifyH("RIGHT")
    row.who:SetTextColor(0.6, 0.8, 1)

    row.detail = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.detail:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 8, -15)
    row.detail:SetPoint("RIGHT", row.who, "LEFT", -8, 0)
    row.detail:SetJustifyH("LEFT")
    row.detail:SetTextColor(0.75, 0.75, 0.8)

    -- The extra lines, shown only while this row is open.
    row.more = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.more:SetPoint("TOPLEFT", row.icon, "BOTTOMLEFT", 0, -4)
    row.more:SetPoint("RIGHT", row, "RIGHT", -10, 0)
    row.more:SetJustifyH("LEFT")
    row.more:SetJustifyV("TOP")
    row.more:SetTextColor(0.82, 0.78, 0.70)
    row.more:SetWordWrap(true)
    row.more:Hide()

    row.arrow = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.arrow:SetPoint("TOPRIGHT", row, "TOPRIGHT", -8, -8)
    row.arrow:SetTextColor(unpack(PN.Skin.MUTED))
    row.arrow:SetText("+")

    row:SetHighlightTexture("Interface\\Buttons\\UI-Listbox-Highlight", "ADD")
    -- Clicking a listing opens the listing, not its author. The name here is
    -- a label; going to someone's page is what the Players column is for.
    row:SetScript("OnClick", function(self)
        if not self.entry then return end
        view.openRow = (view.openRow ~= self.key) and self.key or nil
        view.list.focusRow = self
        Fill()
    end)
    return row
end

--- Every player anyone has written a note or a tag on: mine, and what the
--- guild has shared. One row each, newest contact first.
function AllNoted()
    local out, seen = {}, {}

    for _, rec in ipairs(PN.Data.All() or {}) do
        if not PN.Data.IsEmpty(rec) then
            local tags = {}
            for tagName in pairs(rec.tags or {}) do tags[#tags + 1] = tagName end
            table.sort(tags)
            local key = (rec.name or ""):lower()
            seen[key] = true
            out[#out + 1] = {
                name = rec.name, realm = rec.realm,
                note = rec.note, tags = tags,
                guild = rec.guild, level = rec.level, class = rec.class,
                -- The stable token ("ROGUE"), which is what a class colour
                -- is keyed by; rec.class is the localised name.
                classFile = rec.classFile,
                level = rec.level,
                zone = rec.zone,
                when = rec.lastSeen or rec.created or 0,
                mine = true,
            }
        end
    end

    -- What guildmates have shared about players we have nothing on ourselves,
    -- so the page shows the guild's knowledge and not just this character's.
    if PN.Sync and PN.Sync.GuildStore then
        local okStore, store = pcall(PN.Sync.GuildStore)
        if okStore and type(store) == "table" then
            for _, byAuthor in pairs(store) do
                for _, entry in pairs(byAuthor or {}) do
                    local who = entry.name
                    if type(who) == "string" and who ~= "" and not PN.Data.IsEmpty(entry) and not seen[who:lower()] then
                        seen[who:lower()] = true
                        -- A guildmate's note carries no class, but we may
                        -- have met the player ourselves, so check our own
                        -- record before giving up on colouring the name.
                        local ownRec = PN.Data.Get and PN.Data.Get(who, nil)
                        out[#out + 1] = {
                            name = who,
                            note = entry.note,
                            tags = entry.tags or {},
                            author = entry.author,
                            classFile = ownRec and ownRec.classFile or nil,
                            level = ownRec and ownRec.level or nil,
                            zone = ownRec and ownRec.zone or nil,
                            when = entry.ts or 0,
                            mine = false,
                        }
                    end
                end
            end
        end
    end

    table.sort(out, function(a, b) return (a.when or 0) > (b.when or 0) end)
    return out
end

function BuildNoteRow(parent, index)
    local row = CreateFrame("Button", nil, parent)
    row:SetSize(1, NOTE_ROW_H)
    row:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -(index - 1) * NOTE_ROW_H)
    row:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, -(index - 1) * NOTE_ROW_H)

    -- A card per player: a dark panel with a thin warm edge, the look
    -- this column had before 3.0. The parchment sits BEHIND the cards
    -- as the section's ground, so the cards stay dark to read against
    -- it -- made of paper they vanished into it.
    --
    -- A backdrop, not a flat texture with four 1px edge strips: the
    -- strips gave hard square corners, and this edge art rounds them
    -- gently. `row.bg` still names the card body, since the tag icons
    -- anchor to its lower edge.
    local panel = PN.Skin.RowPanel(row, NOTE_CARD_FOOT)
    if panel then
        row.bg = panel
    else
        -- No backdrop on this client: fall back to the flat card, with
        -- square corners but every other property intact. row.bg must
        -- exist either way -- the tag icons anchor to its lower edge.
        local tex = row:CreateTexture(nil, "BACKGROUND")
        tex:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -1)
        tex:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, NOTE_CARD_FOOT)
        row.bg = tex
    end

    row.Tint = function(self, hot)
        local p = self.panel
        if p and p.SetBackdropColor then
            p:SetBackdropColor(0, 0, 0, hot and 0.82 or 0.74)
            p:SetBackdropBorderColor(0.75, 0.62, 0.35, hot and 0.50 or 0.30)
        elseif self.bg and self.bg.SetColorTexture then
            self.bg:SetColorTexture(0, 0, 0, hot and 0.82 or 0.74)
        end
    end
    row:Tint(false)

    -- Tag ICONS, not words: this is the narrow column, and a few pictures
    -- say the same as a line of names without wrapping. The tooltip still
    -- spells every tag out in full on hover.
    row.tagIcons = {}
    for i = 1, 6 do
        local t = row:CreateTexture(nil, "ARTWORK")
        t:SetSize(14, 14)
        t:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        if i == 1 then
            -- Centred ON the card's bottom edge, so half the icon
            -- hangs below it: the tags read as badges pinned to the
            -- card rather than as a row of pictures inside it. The
            -- clear air below comes from NOTE_CARD_FOOT, so the hang
            -- cannot reach the card beneath.
            --
            -- Pinned at the RIGHT edge and chained leftwards. The
            -- icons fill 1..n in order, so growing right-to-left
            -- keeps the group flush to the right however many tags
            -- a player has.
            t:SetPoint("CENTER", row.bg, "BOTTOMRIGHT", -(9 + 7), 0)
        else
            t:SetPoint("RIGHT", row.tagIcons[i - 1], "LEFT", -3, 0)
        end
        t:Hide()
        row.tagIcons[i] = t
    end

    row.tagMore = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    -- On the LEFT of the group now: the icons run right-to-left, so
    -- icon 6 is the leftmost and "+n" continues past it.
    row.tagMore:SetPoint("RIGHT", row.tagIcons[6], "LEFT", -3, 0)
    row.tagMore:SetTextColor(unpack(PN.Skin.MUTED))

    -- -8, not -2: at two pixels the name sat right on the card's top edge.
    -- The card already insets by 2, so this is 6 inside the face.
    row.who = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.who:SetPoint("TOPLEFT", row, "TOPLEFT", 9, -6)
    row.who:SetPoint("TOPRIGHT", row, "TOPRIGHT", -9, -6)
    row.who:SetWordWrap(false)
    row.who:SetJustifyH("LEFT")

    row.detail = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.detail:SetPoint("TOPLEFT", row.who, "BOTTOMLEFT", 0, -1)
    row.detail:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    row.detail:SetJustifyH("LEFT")
    row.detail:SetJustifyH("LEFT")
    row.detail:SetWordWrap(false)
    row.detail:SetTextColor(0.75, 0.75, 0.8)

    -- No separator hairline: each row is its own card now, with air and a
    -- shadow between them, so a rule between cards only adds clutter.


    row:SetHighlightTexture("Interface\\Buttons\\UI-Listbox-Highlight", "ADD")
    row:SetScript("OnClick", function(self)
        if self.entry and self.entry.name and PN.Window then
            PN.Window.OpenForPlayer(self.entry.name, self.entry.realm, false)
            if not self.entry.mine then PN.Window.ShowPane(2) end
        end
    end)
    row:SetScript("OnEnter", function(self)
        local e = self.entry
        if not e then return end
        if self.Tint then self:Tint(true) end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine(e.name or "")
        if e.note and e.note ~= "" then
            GameTooltip:AddLine(e.note, 1, 1, 1, true)
        end
        if e.tags and #e.tags > 0 then
            GameTooltip:AddLine(" ")
            for _, tagName in ipairs(e.tags) do
                GameTooltip:AddLine(PN.Tags.Decorate(tagName, 12))
            end
        end
        if not e.mine and e.author then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("shared by " .. e.author, 0.6, 0.8, 1)
        end
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function(self)
        GameTooltip:Hide()
        if self.Tint then self:Tint(false) end
    end)
    return row
end

--- Lay the three header buttons out right-to-left, skipping whatever is not
--- showing, so a member (who has no cog) has search and calendar sitting
--- where the cog would otherwise be rather than leaving a gap.
---
--- Module level, not inside Build: other modules call these after an event
--- or a settings change, which can happen before the page has been built.
function GuildTab.LayoutButtons()
    if not (view and view.search and view.calendar and view.cog) then return end
    local officer = (PN.Ranks and PN.Ranks.IsOfficer()) or false
    view.cog:SetShown(officer)

 -- The three icons are different sizes (search 44, calendar 36, cog 36),
    -- so anchoring them all by their TOP edge stepped them diagonally down
    -- the page and let the cog sit low against the calendar. Centre each
    -- one on a single line instead, and step left by the icon's own width
    -- plus a gap, so the spacing holds whatever the sizes are.
    local CENTRE_Y = -38          -- the shared centreline, below the border
    local GAP = 10                -- clear air between two icons

    -- Declared before place() closes over it: written the other way round
    -- the closure would capture a global instead of this local.
    local right = -14

    local function place(button, size)
        button:ClearAllPoints()
        -- RIGHT anchors by the vertical middle, so a taller icon grows
        -- evenly instead of hanging below its neighbours.
        button:SetPoint("RIGHT", view, "TOPRIGHT", right, CENTRE_Y)
        right = right - size - GAP
    end
    if officer then
        place(view.cog, 36)
    end
    place(view.calendar, 36)
    place(view.search, 44)
end

--- The number of proposals waiting on an officer. Hidden for everyone else,
--- and hidden at zero: a badge showing "0" is just noise.
--- Repaint the Upcoming Events list, if it is the pane on show. Called
--- from Sync when an event or a sign-up arrives, so the list is live
--- rather than only correct when reopened.
function GuildTab.RefreshEvents()
    if PN.EventsPane and PN.EventsPane.Refresh then
        pcall(PN.EventsPane.Refresh)
    end
end

--- Re-draw the page heading. The guild name is not known at login, so
--- the title is built once the roster is, and again when an officer
--- changes whether it reads "of the".
function GuildTab.RefreshTitle()
    -- `view` is the file-local the rest of this file uses.
    if view and view.heading and PN.GuildTitle then
        view.heading:SetText(PN.GuildTitle.Text())
        -- The face too, not only the words: an officer changing the
        -- font must show without a reload.
        if PN.GuildTitle.ApplyFont then
            PN.GuildTitle.ApplyFont(view.heading)
        end
    end
end

function GuildTab.RefreshBadge()
    if not (view and view.calendar and view.calendar.badge) then return end
    local n = (PN.Calendar and PN.Calendar.PendingCount()) or 0
    local show = n > 0
    view.calendar.badge:SetShown(show)
    view.calendar.badgeText:SetShown(show)
    if show then
        view.calendar.badgeText:SetText(n > 99 and "99+" or tostring(n))
    end
    GuildTab.LayoutButtons()
end


local function Build()
    if view then return end

    view = CreateFrame("Frame", nil, host)
    -- The guild window's portrait ring hangs into the top-left corner,
    -- from x=-5..55 and y=7..-53 in the frame's own coordinates. Our page
    -- used to start at (6, -22), which painted over the lower-right of the
    -- crest. The page itself still starts there -- dropping it 32px would
    -- cost that height on every column -- but the heading row is inset
    -- past the ring instead, and the background stops short of it.
    view:SetPoint("TOPLEFT", host, "TOPLEFT", PAGE[1], PAGE[2])
    view:SetSize(PAGE_W, PAGE_H)
    view:SetFrameLevel(LEVEL)
    view:EnableMouse(true)
    view:Hide()

    -- The same dark slate the game's own guild panels use, so our page reads
    -- as part of the window rather than a sheet laid over it. A flat colour
    -- sits underneath, since the texture tiles with slight transparency.
    -- The background is drawn in two pieces, not one, so it leaves a notch
    -- clear at the top-left for the guild window's portrait ring. Drawn as
    -- a single SetAllPoints texture it covered the lower-right of the
    -- crest. RING_W/RING_H are the ring's reach in this page's own
    -- coordinates.
    local RING_W, RING_H = 49, 31

    local function TwoPiece(layer, sub, apply)
        -- The strip to the right of the ring, full height.
        local right = view:CreateTexture(nil, layer, nil, sub)
        right:SetPoint("TOPLEFT", view, "TOPLEFT", RING_W, 0)
        right:SetPoint("BOTTOMRIGHT", view, "BOTTOMRIGHT", 0, 0)
        apply(right)
        -- The strip below the ring, only as wide as the ring.
        local below = view:CreateTexture(nil, layer, nil, sub)
        below:SetPoint("TOPLEFT", view, "TOPLEFT", 0, -RING_H)
        below:SetPoint("BOTTOMLEFT", view, "BOTTOMLEFT", 0, 0)
        below:SetWidth(RING_W)
        apply(below)
        return right
    end

    local bg = TwoPiece("BACKGROUND", nil, function(t)
        t:SetColorTexture(0.05, 0.04, 0.03, 0.96)
    end)

    -- The page ground stays dark slate, as it always was. The parchment
    -- belongs INSIDE each section box (see Skin.PaperInset), not across
    -- the whole page: on the page it read as a sheet laid over the
    -- window with the sections floating on it.
    local slate = TwoPiece("BACKGROUND", 1, function(t)
        t:SetTexture("Interface\\FrameGeneral\\UI-Background-Rock",
                     "REPEAT", "REPEAT")
        if t.SetHorizTile then t:SetHorizTile(true) end
        if t.SetVertTile then t:SetVertTile(true) end
        t:SetVertexColor(0.55, 0.55, 0.60)
        t:SetAlpha(0.55)
    end)

    -- The heading, with the big search button beside it.
    local heading = view:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    -- Inset past the guild window's portrait ring, which hangs down to
    -- y=-53 of the frame and reaches x=55. The page starts at (6, -22), so
    -- in the page's own coordinates the ring ends at x=49, y=-31.
    heading:SetPoint("TOPLEFT", view, "TOPLEFT", 56, -14)
    -- The face is a GUILD setting an officer picks, so the catalogue
    -- and the probing live in GuildTitle next to it rather than here.
    -- Each candidate is still tried before it is used: a client
    -- missing a face falls back rather than drawing nothing.
    if PN.GuildTitle and PN.GuildTitle.ApplyFont then
        PN.GuildTitle.ApplyFont(heading)
    end
    heading:SetTextColor(unpack(PN.Skin.HEADING))
    heading:SetWidth(PAGE_W - 236)
    heading:SetWordWrap(false)
    heading:SetJustifyH("LEFT")
    view.heading = heading
    heading:SetText(PN.GuildTitle and PN.GuildTitle.Text()
        or "What the guild offers and needs")

    -- A big icon with a magnifying glass: opens the full search window.
    local search = CreateFrame("Button", nil, view)
    search:SetSize(44, 44)
    -- Clear of the window's own close and resize buttons, which live in the
    -- top-right corner of the frame above us.
    search:SetPoint("TOPRIGHT", view, "TOPRIGHT", -18, -16)

    search.art = search:CreateTexture(nil, "ARTWORK")
    search.art:SetAllPoints()
    search.art:SetTexture(ICON)

    search.glass = search:CreateTexture(nil, "OVERLAY")
    search.glass:SetSize(22, 22)
    search.glass:SetPoint("BOTTOMRIGHT", search, "BOTTOMRIGHT", -1, 1)
    if not PN.Skin.TryAtlas(search.glass, "common-search-magnifyingglass", false) then
        search.glass:SetTexture("Interface\\Common\\UI-Searchbox-Icon")
    end

    search:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    search:SetScript("OnClick", function()
        if PN.Search and PN.Search.Toggle then PN.Search.Toggle() end
    end)
    search:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("Search")
        GameTooltip:AddLine("Find a player by tag or name, or a service by what it is.",
            1, 1, 1, true)
        GameTooltip:Show()
    end)
    search:SetScript("OnLeave", function() GameTooltip:Hide() end)
    view.search = search

    -- The settings cog: officers only. Anchored first because it is the
    -- rightmost of the three, and the others hang off it.
    local cog = CreateFrame("Button", nil, view)
    -- 36, to match the calendar beside it: at 28 it read as a
    -- smaller afterthought next to search (44) and the calendar.
    cog:SetSize(36, 36)
    cog:SetPoint("TOPRIGHT", view, "TOPRIGHT", -18, -24)
    cog.art = cog:CreateTexture(nil, "ARTWORK")
    cog.art:SetAllPoints()
    -- Our own gear-and-padlock art when it is shipped: it says
    -- "settings only officers may change" far better than a plain
    -- cog. Falls back to the atlas, then the game's gear icon, so
    -- a missing file costs the look and never the button.
    cog.art:SetTexture("Interface\\AddOns\\GuildGate\\Media\\GuildSettings64")
    if not cog.art:GetTexture() then
        if not PN.Skin.TryAtlas(cog.art, "Warfronts-BaseMapIcons-Empty-Workshop", false) then
            cog.art:SetTexture("Interface\\Icons\\INV_Misc_Gear_01")
            cog.art:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        end
    end
    cog:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    cog:SetScript("OnClick", function()
        if PN.GuildSettings and PN.GuildSettings.Toggle then PN.GuildSettings.Toggle() end
    end)
    cog:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("Guild settings")
        GameTooltip:AddLine("Who may list services, post needs and propose events.",
            1, 1, 1, true)
        GameTooltip:Show()
    end)
    cog:SetScript("OnLeave", function() GameTooltip:Hide() end)
    view.cog = cog

    -- The calendar, to the right of search and left of the cog.
    local cal = CreateFrame("Button", nil, view)
    cal:SetSize(36, 36)
    cal.art = cal:CreateTexture(nil, "ARTWORK")
    cal.art:SetAllPoints()
    -- Our own calendar art, shipped with the addon.
    --
    -- This used to try a list of atlas names first and fall back to a game
    -- icon. Every one of those atlases is missing on this client, and the
    -- note tab already wears INV_Misc_Note_01, so nothing in the game's own
    -- art reads as "calendar" here. A file we ship always exists and always
    -- looks like what it is. No SetTexCoord crop: this art carries its own
    -- margin, unlike an Interface\\Icons file with a border baked into the
    -- outer edge of the image.
    cal.art:SetTexture(CALENDAR_ICON)
    cal:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")

    -- The pending badge: a number in the top-right corner, officers only.
    cal.badge = cal:CreateTexture(nil, "OVERLAY")
    cal.badge:SetSize(18, 18)
    cal.badge:SetPoint("TOPRIGHT", cal, "TOPRIGHT", 5, 4)
    cal.badge:SetColorTexture(0.70, 0.12, 0.12, 1)
    cal.badge:Hide()

    cal.badgeText = cal:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    cal.badgeText:SetPoint("CENTER", cal.badge, "CENTER", 0, 0)
    cal.badgeText:SetTextColor(1, 1, 1)
    cal.badgeText:Hide()

    cal:SetScript("OnClick", function()
        if PN.CalendarPane and PN.CalendarPane.Toggle then PN.CalendarPane.Toggle() end
    end)
    cal:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("Guild calendar")
        local pending = (PN.Calendar and PN.Calendar.PendingCount()) or 0
        if pending > 0 then
            GameTooltip:AddLine(pending .. " proposal(s) awaiting your answer.",
                1, 0.82, 0.27, true)
        else
            GameTooltip:AddLine("Propose an event, or see what the guild has planned.",
                1, 1, 1, true)
        end
        GameTooltip:Show()
    end)
    cal:SetScript("OnLeave", function() GameTooltip:Hide() end)
    view.calendar = cal

    -- Position them now that all three exist.
    GuildTab.LayoutButtons()
    GuildTab.RefreshBadge()



    -- A box to narrow the list on this page without leaving it.
    local box = PN.Skin.SearchBox(view, "filter by service, crafter or price")
    box:SetWidth(300)
    -- Anchored to the PAGE, not the heading: the heading is inset past
    -- the guild window's portrait ring, and hanging the content off it
    -- carried that inset all the way down the left column. Only the
    -- heading band has to clear the crest.
    box:SetPoint("TOPLEFT", view, "TOPLEFT", 22, -46)
    box:SetScript("OnTextChanged", function() Fill() end)
    view.box = box

    local summary = view:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    summary:SetPoint("LEFT", box, "RIGHT", 14, 0)
    summary:SetWidth(266)
    summary:SetWordWrap(false)
    summary:SetJustifyH("LEFT")
    summary:SetTextColor(0.6, 0.6, 0.65)
    view.summary = summary

    -- Two columns: what the guild offers, and who the guild has notes on.
    -- The filter narrows both at once.
    -- The players column was wider than its contents: a name and a row of
    -- tag chips, with slack to spare, while the services column -- which
    -- carries a title, a price and a details line -- had to wrap. Giving
    -- the width back to the busier column. The player rows anchor both
    -- edges to their list and their detail line truncates rather than
    -- wrapping, so they follow the narrower column without changes, and
    -- the row tooltip still shows every tag in full.
    local SPLIT = 0.64

    -- Keep all three tabs aligned to the panel below them.
    local TAB_W, TAB_H = 110, 26

    local function MakePaneTab(label, index)
        local b = CreateFrame("Button", nil, view)
        b:SetSize(TAB_W, TAB_H)

        -- Draw the same strip on every build, including clients with dropdown atlases.
        b.bg = b:CreateTexture(nil, "BACKGROUND")
        b.bg:SetPoint("TOPLEFT", b, "TOPLEFT", -1, 3)
        b.bg:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 1, -3)
        b.sheen = b:CreateTexture(nil, "BORDER")
        b.sheen:SetPoint("TOPLEFT", b, "TOPLEFT", 1, -1)
        b.sheen:SetPoint("TOPRIGHT", b, "TOPRIGHT", -1, -1)
        b.sheen:SetHeight(1)
        b.sheen:SetColorTexture(1, 1, 1, 0.10)

        -- A thin gold underline on the chosen tab: the clearest signal of
        -- which one is live, and it ties the tab to the card beneath it.
        b.active = b:CreateTexture(nil, "OVERLAY")
        b.active:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 4, 1)
        b.active:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -4, 1)
        b.active:SetHeight(2)
        b.active:SetColorTexture(unpack(PN.Skin.GOLD))
        b.active:Hide()

        b.text = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        b.text:SetPoint("CENTER", b, "CENTER", 0, 0)
        b.text:SetText(label)

        -- Hover and press states, so the tab answers the mouse.
        b:SetScript("OnEnter", function(self)
            if view.pane ~= self.index then
                self.bg:SetColorTexture(0.16, 0.13, 0.10, 0.95)
                self.text:SetTextColor(unpack(PN.Skin.BODY))
            end
        end)
        b:SetScript("OnLeave", function(self)
            self.text:SetPoint("CENTER", self, "CENTER", 0, 0)
            view.PaintTabs()
        end)
        b:SetScript("OnMouseDown", function(self)
            self.bg:SetColorTexture(0.24, 0.18, 0.12, 1)
            self.text:SetPoint("CENTER", self, "CENTER", 0, -1)
        end)
        b:SetScript("OnMouseUp", function(self)
            self.text:SetPoint("CENTER", self, "CENTER", 0, 0)
            view.PaintTabs()
        end)

        b.index = index
        return b
    end

    -- Events comes first: what the guild is DOING outranks what it is
    -- selling or asking for, and it is the page most people open for.
    local eventsTab = MakePaneTab("Events", "events")
    eventsTab:SetPoint("TOPLEFT", box, "BOTTOMLEFT", -6, -10)

    local offeredTab = MakePaneTab("Services", "offered")
    offeredTab:SetPoint("LEFT", eventsTab, "RIGHT", 2, 0)

    local neededTab = MakePaneTab("Needs", "needed")
    neededTab:SetPoint("LEFT", offeredTab, "RIGHT", 2, 0)

    -- Both cards hang off the FIRST tab, so the strip and the card below
    -- it stay aligned however many tabs there are.
    local card = PN.Skin.Card(view, nil)
    -- The three tabs all draw into this card, so the parchment goes on
    -- once here and serves Events, Services and Needs alike. This is the
    -- section's own ground; the rows on it stay dark panels.
    PN.Skin.PaperInset(card, 4)
    card:SetPoint("TOPLEFT", eventsTab, "BOTTOMLEFT", -3, 2)
    card:SetPoint("BOTTOM", view, "BOTTOM", 0, 12)
    card:SetWidth(math.floor((PAGE_W - 28) * SPLIT))

    -- The events card: wider than the services list, because an event
    -- row carries a date and an attendee line as well as a title.
    -- The events card shares the LEFT column with services, so it takes
    -- the same SPLIT. Without it the card was the full page wide and
    -- drew straight through "Players we know" on the right.
    local EVENTS_W = math.floor((PAGE_W - 28) * SPLIT)
    if PN.EventsPane and PN.EventsPane.Build then
        view.eventsCard = PN.EventsPane.Build(view, EVENTS_W)
        view.eventsCard:SetPoint("TOPLEFT", eventsTab, "BOTTOMLEFT", -3, 2)
        view.eventsCard:SetPoint("BOTTOM", view, "BOTTOM", 0, 12)
        view.eventsCard:Hide()
    end

    view.pane = "offered"
    view.paneTabs = {offered = offeredTab, needed = neededTab, events = eventsTab}

    local function PaintTabs()
        for _, b in ipairs({ eventsTab, offeredTab, neededTab }) do
            local on = (view.pane == b.index)
            b.active:SetShown(on)
            if on then
                b.bg:SetColorTexture(0.20, 0.16, 0.12, 0.98)
            else
                b.bg:SetColorTexture(0.10, 0.08, 0.06, 0.85)
            end
            b.text:SetTextColor(unpack(on and PN.Skin.GOLD or PN.Skin.MUTED))
        end
    end
    view.PaintTabs = PaintTabs

    --- Events has a card of its own rather than another mode of the
    --- services list: an event row carries a date, an attendee count and
    --- its own buttons, which the shared row shape cannot show. Switching
    --- tabs swaps which card is up.
    local function ShowPane(which)
        if view.pane ~= which then
            view.openRow = nil
            view.scroll:SetVerticalScroll(0)
            view.box:SetText("")
        end
        view.pane = which
        if view.box.hint then
            view.box.hint:SetText(which == "needed" and "filter by need, player or details"
                or "filter by service, crafter or price")
        end
        PaintTabs()
        local events = (which == "events")
        if view.eventsCard then view.eventsCard:SetShown(events) end
        if card then card:SetShown(not events) end
        if view.box then
            -- The two lists filter on different things, so the shared box
            -- would carry a stale needle across. Each card has its own.
            view.box:SetShown(not events)
        end
        if view.summary then view.summary:SetShown(not events) end
        if events then
            if PN.EventsPane and PN.EventsPane.Refresh then PN.EventsPane.Refresh() end
        else
            Fill()
        end
    end
    view.ShowPane = ShowPane

    eventsTab:SetScript("OnClick", function() ShowPane("events") end)
    offeredTab:SetScript("OnClick", function() ShowPane("offered") end)
    neededTab:SetScript("OnClick", function() ShowPane("needed") end)
    PaintTabs()

    view.list, view.scroll = PN.Skin.ScrollList(card, 10, 10)
    view.listEmpty = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    view.listEmpty:SetPoint("CENTER", view.scroll, "CENTER", 0, 0)
    view.listEmpty:SetWidth(360)
    view.listEmpty:SetWordWrap(true)
    view.listEmpty:SetTextColor(unpack(PN.Skin.INK))
    view.rows = {}

    -- The players column gets its own filter, sitting where the tab strip
    -- sits on the left so both columns start on the same line. One shared
    -- box could not serve both: narrowing to a crafter emptied the player
    -- list, and narrowing to a player emptied the services.
    local noteBox = PN.Skin.SearchBox(view, "filter by player or tag")
    noteBox:SetHeight(22)
    noteBox:SetPoint("TOPLEFT", card, "TOPRIGHT", 11, 26)
    noteBox:SetPoint("RIGHT", view, "RIGHT", -17, 0)
    noteBox:SetScript("OnTextChanged", function() Fill() end)
    view.noteBox = noteBox

    local noteCard = PN.Skin.Card(view, nil)
    -- Exposed so the layout can be checked from outside.
    view.noteCard = noteCard
    noteCard:SetPoint("TOPLEFT", card, "TOPRIGHT", 8, 0)
    noteCard:SetPoint("BOTTOMRIGHT", view, "BOTTOMRIGHT", -14, 12)
    -- The section's own ground: parchment inside the box, with the
    -- player cards as dark panels on top of it.
    PN.Skin.PaperInset(noteCard, 4)
    -- A bar for the title and the two filter ticks beside it.
    view.noteHeaderBar = PN.Skin.HeaderBar(noteCard, 44)
    view.noteTitle = PN.Skin.CardTitle(noteCard, "Players we know")

    -- Notes travel in from guildmates and are also kept on people met
    -- outside the guild, so this column could fill with strangers on a page
    -- that is otherwise entirely about the guild. On by default for that
    -- reason; unticking it brings back everyone the addon knows.
    local onlyGuild = CreateFrame("CheckButton", nil, noteCard, "UICheckButtonTemplate")
    onlyGuild:SetSize(20, 20)
    onlyGuild:SetPoint("TOPRIGHT", noteCard, "TOPRIGHT", -8, -6)
    onlyGuild.text = onlyGuild:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    onlyGuild.text:SetPoint("RIGHT", onlyGuild, "LEFT", -2, 0)
    onlyGuild.text:SetText("guild only")
    -- On the header bar, which is dark whatever it sits on.
    PN.Skin.BarInk(onlyGuild.text, PN.Skin.BAR_TEXT)
    onlyGuild:SetChecked(PN.Settings.Get().guildOnlyNotes ~= false)
    onlyGuild:SetScript("OnClick", function(self)
        PN.Settings.Get().guildOnlyNotes = self:GetChecked() and true or false
        Fill()
    end)
    onlyGuild:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("Guild members only")
        GameTooltip:AddLine(
            "Show only players on the guild roster. Untick to see everyone "
            .. "this character has notes on, guild or not.",
            0.8, 0.8, 0.85, true)
        GameTooltip:Show()
    end)
    onlyGuild:SetScript("OnLeave", function() GameTooltip:Hide() end)
    view.onlyGuild = onlyGuild

    -- Tracked by me. On its own line under "guild only": the column is the
    -- narrow one, and side by side the two labels collided.
    local onlyTracked = CreateFrame("CheckButton", nil, noteCard, "UICheckButtonTemplate")
    onlyTracked:SetSize(20, 20)
    onlyTracked:SetPoint("TOPRIGHT", onlyGuild, "BOTTOMRIGHT", 0, 2)
    onlyTracked.text = onlyTracked:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    onlyTracked.text:SetPoint("RIGHT", onlyTracked, "LEFT", -2, 0)
    onlyTracked.text:SetText("tracked by me")
    PN.Skin.BarInk(onlyTracked.text, PN.Skin.BAR_TEXT)
    onlyTracked:SetChecked(PN.Settings.Get().guildOnlyTracked and true or false)
    onlyTracked:SetScript("OnClick", function(self)
        PN.Settings.Get().guildOnlyTracked = self:GetChecked() and true or false
        Fill()
    end)
    onlyTracked:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("Tracked by me")
        GameTooltip:AddLine("Only players you have asked to be alerted "
            .. "about on sight.", 0.8, 0.8, 0.85, true)
        GameTooltip:Show()
    end)
    onlyTracked:SetScript("OnLeave", function() GameTooltip:Hide() end)
    view.onlyTracked = onlyTracked

    -- A rule under the title and checkboxes, so the controls read as a
    -- header rather than as the first entry in the list below them.
    local noteSplit = noteCard:CreateTexture(nil, "ARTWORK")
    noteSplit:SetHeight(1)
    noteSplit:SetPoint("TOPLEFT", noteCard, "TOPLEFT", 10, -NOTE_HEAD_H)
    noteSplit:SetPoint("TOPRIGHT", noteCard, "TOPRIGHT", -10, -NOTE_HEAD_H)
    noteSplit:SetColorTexture(0.75, 0.62, 0.35, 0.22)
    view.noteSplit = noteSplit

    -- The list scrolls: there are only so many rows, and before this the
    -- surplus was simply dropped off the bottom with nothing to reach it.
    local noteList, noteScroll = PN.Skin.ScrollList(noteCard, NOTE_HEAD_H + 6, 10, 10, 26)
    view.noteScroll, view.noteList = noteScroll, noteList

    view.noteRows = {}
    for i = 1, NOTE_ROWS do
        view.noteRows[i] = BuildNoteRow(noteList, i)
    end

    -- Close the page the way the game's own views are left: click a game tab.
    view:SetScript("OnShow", function()
        Fill()
        GuildTab.RefreshBadge()
        GuildTab.RefreshEvents()
    end)
end

-- ---------------------------------------------------------------------------
-- The tab
-- ---------------------------------------------------------------------------

-- Declared here because HookTheirs below is written before it.
local TheirClick

--- Hook the game's own tabs so clicking one puts our page away. They may
--- not exist when we first attach, so this runs again whenever the window
--- refreshes; each tab is hooked once.
local hooked = {}
local function HookTheirs()
    Theirs(function(t, key)
        if not hooked[key] and t.HookScript then
            hooked[key] = true
            t:HookScript("OnClick", TheirClick)
        end
    end)
end

local dimmed = {}
--- The game's own scroll bars made see-through while our page covers them.
--- They belong to the roster and chat views underneath and are drawn above
--- anything of ours, so without this one hangs down the middle of our page.
---
--- Alpha only: nothing of the game's is hidden, moved, re-parented or called,
--- and every bar is put back exactly as it was when our page goes away. That
--- matters because a view the game did not choose cannot refresh itself.
local function DimTheirScrollBars(on)
    if on then
        -- Anything of the game's drawn OVER our page is hidden while the page
        -- is up, then put back exactly as it was.
        --
        -- Matching on widget NAME was the mistake last time: this client
        -- builds the roster's bar lazily and does not name it the way the
        -- retail UI does, so the name test matched nothing and the bar stayed.
        -- Geometry is reliable - a tall, narrow frame of the game's sitting
        -- inside our page's rectangle is a scroll bar whatever it is called.
        if not view then return end
        local pageL, pageR = view:GetLeft(), view:GetRight()
        local pageT, pageB = view:GetTop(), view:GetBottom()
        if not (pageL and pageR and pageT and pageB) then return end

        local function Consider(frame, depth)
            if type(frame) ~= "table" or depth > 8 then return end
            if frame == view then return end
            if frame.GetParent and frame:GetParent() == view then return end

            if frame.IsShown and frame:IsShown() and frame.SetAlpha
                and frame.GetAlpha and frame.GetLeft then
                local l, r = frame:GetLeft(), frame:GetRight()
                local tp, b = frame:GetTop(), frame:GetBottom()
                if l and r and tp and b
                    and not (r < pageL or l > pageR or b > pageT or tp < pageB) then
                    local w = frame:GetWidth() or 0
                    local h = frame:GetHeight() or 0
                    if w > 0 and w < 40 and h > 60 then
                        if dimmed[frame] == nil then
                            dimmed[frame] = frame:GetAlpha() or 1
                            frame:SetAlpha(0)
                        end
                        return
                    end
                end
            end

            if frame.GetChildren then
                for _, child in ipairs({ frame:GetChildren() }) do
                    Consider(child, depth + 1)
                end
            end
        end
        if host then Consider(host, 0) end
    else
        for frame, alpha in pairs(dimmed) do
            if frame and frame.SetAlpha then pcall(frame.SetAlpha, frame, alpha) end
        end
        wipe(dimmed)
    end
end

local function Update()
    if not tab then return end

    local mode = Mode()
    if mode ~= seenMode then
        seenMode, chosen = mode, false      -- the game switched view: its view wins
    end

    -- Ours sits under the lowest of the game's tabs that shows. This client
    -- does not always expose those tabs by the names the retail UI uses (the
    -- diagnostic reported none showing on an open window), so when there is
    -- nothing to hang under, hang off the window's own top-right instead.
    local last
    Theirs(function(t) if t:IsShown() then last = t end end)

    local show = Settings().guildWindowTab ~= false
        and host ~= nil and host:IsShown()
        and IsInGuild and IsInGuild()
        and true or false

    if show then
        -- Hang below the lowest tab already on this edge, whoever owns it.
        -- Anchoring under the lowest GAME tab put ours on top of another
        -- addon's tab that had taken that spot, where it drew behind.
        local lowest, lowestBottom = last, nil
        if last then lowestBottom = last:GetBottom() end
        for _, child in ipairs({ host:GetChildren() }) do
            if child ~= tab and child.IsShown and child:IsShown()
                and child.GetBottom and child.GetWidth then
                local w, h = child:GetWidth() or 0, child:GetHeight() or 0
                -- A side tab is small and square-ish; the page panels are not.
                if w > 20 and w < 50 and h > 20 and h < 50 then
                    local bottom = child:GetBottom()
                    if bottom and (not lowestBottom or bottom < lowestBottom) then
                        lowest, lowestBottom = child, bottom
                    end
                end
            end
        end

        tab:ClearAllPoints()
        if lowest then
            tab:SetPoint("TOPLEFT", lowest, "BOTTOMLEFT", 0, -20)
        else
            -- Below where the game's own tabs would run, on the window's edge.
            tab:SetPoint("TOPLEFT", host, "TOPRIGHT", 2, -260)
        end
    end
    tab:SetShown(show)

    local open = show and chosen
    tab:SetChecked(open)
    if open then
        Theirs(function(t) t:SetChecked(false) end)   -- one tab chosen: ours
        if not view then Build() end
        view:Show()
        DimTheirScrollBars(true)
        Fill()
    else
        DimTheirScrollBars(false)
        if view then view:Hide() end
    end
end

local function Choose()
    chosen = not chosen
    if not chosen then Recheck() end
    Update()
end

function TheirClick()
    if not chosen then return end
    chosen = false
    Recheck()
    Update()
end

local function MakeTab()
    -- The game's own side tab, so ours wears what the others wear. On a
    -- build that has lost the template, the same three textures by hand.
    local ok, b = pcall(CreateFrame, "CheckButton", nil, host, "RightSideTabTemplate")
    if not ok or type(b) ~= "table" then
        b = CreateFrame("CheckButton", nil, host)
        b:SetSize(32, 32)
        local back = b:CreateTexture(nil, "BORDER")
        back:SetTexture("Interface\\SpellBook\\SpellBook-SkillLineTab")
        back:SetSize(64, 64)
        back:SetPoint("TOPLEFT", -3, 11)
        b.Icon = b:CreateTexture(nil, "ARTWORK")
        -- Positioned below, with the template path, so both fill the tab.
        b.Icon:SetPoint("CENTER")
        b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
        b:SetCheckedTexture("Interface\\Buttons\\CheckButtonHilight")
    end
    -- The template path sets no size of its own: a zero-sized button reports
    -- IsShown() as true while drawing nothing at all, which is exactly what
    -- "our tab shown: true" with no tab on screen looks like.
    if (b:GetWidth() or 0) < 8 or (b:GetHeight() or 0) < 8 then
        b:SetSize(32, 32)
    end
    -- Above the window's own frame art, like the game's tabs on this edge.
    b:SetFrameStrata(host:GetFrameStrata())
    b:SetFrameLevel((host:GetFrameLevel() or 0) + 6)

    if type(b.Icon) == "table" then
        b.Icon:SetTexture(ICON)
    else
        -- No Icon on this template: make one, or the tab is a blank frame.
        b.Icon = b:CreateTexture(nil, "ARTWORK")
        b.Icon:SetTexture(ICON)
    end

    -- Fill the tab, edge to edge.
    --
    -- The icon was 30x30 inside a 32x32 button, leaving a thin margin all
    -- round that read as the art floating in the tab rather than wearing
    -- it. Anchoring to the button's own corners instead of setting a fixed
    -- size means it fills whatever size the tab ends up being, including
    -- the game template's, which is not 32 on every build.
    b.Icon:ClearAllPoints()
    b.Icon:SetAllPoints(b)
    -- Crop the transparent border out of the source.
    --
    -- Icon64.tga is a 64x64 file whose art occupies only the middle 58x58:
    -- rings 0-2 are fully transparent on every edge (measured, not
    -- guessed). Drawn whole, roughly 9% of the tab was spent on empty
    -- pixels, which is what made the icon look small and inset however
    -- the frame was sized. 3/64 = 0.0469, 61/64 = 0.9531.
    if b.Icon.SetTexCoord then
        b.Icon:SetTexCoord(0.0469, 0.9531, 0.0469, 0.9531)
    end

    b:SetScript("OnClick", function()
        if SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON then
            pcall(PlaySound, SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        end
        Choose()
    end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("GuildGate")
        GameTooltip:AddLine("What the guild offers and needs, and a search over it.",
            1, 1, 1, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

local function Attach()
    if tab then return end
    local f = _G.CommunitiesFrame
    if type(f) ~= "table" or not f.GetObjectType then return end
    if type(f.UpdateCommunitiesTabs) ~= "function" then return end

    host = f
    tab = MakeTab()
    hooksecurefunc(f, "UpdateCommunitiesTabs", function()
        HookTheirs()
        Update()
    end)
    f:HookScript("OnShow", function()
        HookTheirs()
        Update()
    end)
    HookTheirs()

    seenMode = Mode()
    Update()
end

--- After the setting changed: the tab there or gone, at once.
function GuildTab.Refresh()
    if view and view:IsShown() then Fill() end
    Attach()
    if not tab then return end
    if Settings().guildWindowTab == false and chosen then
        chosen = false
        Recheck()
    end
    Update()
end

--- Why the tab is or is not there. /gate guildtab
function GuildTab.Report()
    local f = _G.CommunitiesFrame
    PN.Print("guild tab:")
    PN.Print(string.format("   setting on: %s", tostring(Settings().guildWindowTab ~= false)))
    PN.Print(string.format("   guild window loaded: %s", tostring(type(f) == "table")))
    if type(f) ~= "table" then
        PN.Print("   open the guild window once, then run this again.")
        return
    end
    if not tab then Attach() end
    PN.Print(string.format("   attached: %s", tostring(tab ~= nil)))
    PN.Print(string.format("   guild window open: %s", tostring(f:IsShown())))
    PN.Print(string.format("   in a guild: %s",
        tostring(IsInGuild and IsInGuild() or false)))
    if not f:IsShown() then
        PN.Print("   |cffffd100the window is shut, so the readings above are not the whole story.|r")
        PN.Print("   |cffffd100Open the guild window and repeat this check.|r")
        return
    end
    local shown = {}
    Theirs(function(t, key) if t:IsShown() then shown[#shown + 1] = key end end)
    PN.Print(string.format("   the game's tabs showing: %s",
        #shown > 0 and table.concat(shown, ", ") or "none (ours anchors to the window instead)"))
    if tab then
        PN.Print(string.format("   our tab shown: %s, visible: %s",
            tostring(tab:IsShown()), tostring(tab:IsVisible())))
        PN.Print(string.format("   size: %dx%d, alpha: %.2f",
            math.floor(tab:GetWidth() or 0), math.floor(tab:GetHeight() or 0),
            tab:GetAlpha() or 0))
        local l, b2 = tab:GetLeft(), tab:GetBottom()
        PN.Print(string.format("   at: %s, %s",
            l and math.floor(l) or "nowhere", b2 and math.floor(b2) or "nowhere"))
        if tab.Icon then
            PN.Print(string.format("   icon texture: %s",
                tostring(tab.Icon:GetTexture() or "none")))
        else
            PN.Print("   icon texture: no Icon on the tab")
        end
    end
end

--- Build the page against a given host, and hand back the view. Only for
--- tests: the addon itself builds it from Attach() when the guild window
--- appears. Without this the page could not be exercised at all outside
--- the game, which is how an untested tab shipped.
function GuildTab.__BuildFor(testHost)
    host = testHost or host or UIParent
    Build()
    return view
end

--- The page frame, once built. Tests only.
function GuildTab.View() return view end

function GuildTab.OpenForTour()
    if not (IsInGuild and IsInGuild() and Settings().guildWindowTab ~= false) then return end
    if not (_G.CommunitiesFrame and _G.CommunitiesFrame:IsShown()) then
        if ToggleGuildFrame then ToggleGuildFrame()
        elseif ToggleCommunitiesFrame then ToggleCommunitiesFrame() end
    end
    Attach()
    if tab and host:IsShown() then
        if not chosen then Choose() end
        return view
    end
end

function GuildTab.Start()
    -- The guild window loads on demand. It may already be loaded (then
    -- ADDON_LOADED has been and gone), it may load later, or it may only
    -- appear when the player first opens it. Cover all three.
    Attach()

    local watcher = CreateFrame("Frame")
    watcher:RegisterEvent("ADDON_LOADED")
    watcher:SetScript("OnEvent", function(_, _, name)
        if name == "Blizzard_Communities" then Attach() end
    end)

    -- If it is loaded but we could not attach yet, keep trying cheaply:
    -- every time the player asks for the guild window, and once a few
    -- seconds in, which covers a load that finished before we started.
    if type(_G.ToggleGuildFrame) == "function" then
        hooksecurefunc("ToggleGuildFrame", function() Attach() end)
    end
    if type(_G.ToggleCommunitiesFrame) == "function" then
        hooksecurefunc("ToggleCommunitiesFrame", function() Attach() end)
    end
    if C_Timer and C_Timer.After then
        C_Timer.After(5, Attach)
    end
end
