-- GuildGate - Services
--
-- What you can do for other people: items you can craft, and help you offer
-- that is not an item at all ("Help with dungeons 30-40"). Shared with
-- guildmates so they can search it.
--
-- REAGENTS: this client is game type "camelot" and loads the Classic-style
-- trade skill API, so reagents come from the global GetTradeSkill* functions
-- (the same ones Auctionator's Classic path uses), not C_TradeSkillUI. Those
-- only answer while a trade skill window is open, so the addon learns recipes
-- as you open your professions and remembers them.

local ADDON_NAME, PN = ...

PN.Services = PN.Services or {}
local Services = PN.Services

local PRICE_KINDS = { "Free", "Gold", "Mats", "Gold and Mats" }

-- How the buyer is meant to start the exchange. Kept beside PRICE_KINDS so
-- the create form and the search filter always offer the same words: a
-- filter that lists options the form cannot produce matches nothing.
local ACQUIRE_KINDS = {
    "Whisper me",
    "Send mats and a note",
    "Ask in guild chat",
    "Mail me",
    "Meet in person",
    "Check the guild bank",
}
Services.ACQUIRE_KINDS = ACQUIRE_KINDS
Services.PRICE_KINDS = PRICE_KINDS

-- A small set of icons for a listing. Each path is one that another installed
-- addon already uses, so none of them is a guess at art this client may not
-- have. SERVICE_ICONS[1] is the default when nothing is chosen.
local SERVICE_ICONS = {
    { path = "Interface\\Icons\\Trade_BlackSmithing",      label = "Blacksmithing" },
    { path = "Interface\\Icons\\Trade_Tailoring",          label = "Tailoring" },
    { path = "Interface\\Icons\\Trade_LeatherWorking",     label = "Leatherworking" },
    { path = "Interface\\Icons\\Trade_Alchemy",            label = "Alchemy" },
    { path = "Interface\\Icons\\Trade_Engineering",        label = "Engineering" },
    { path = "Interface\\Icons\\Trade_Engraving",          label = "Enchanting" },
    { path = "Interface\\Icons\\Trade_Herbalism",          label = "Herbalism" },
    { path = "Interface\\Icons\\Trade_Mining",             label = "Mining" },
    { path = "Interface\\Icons\\Trade_Fishing",            label = "Fishing" },
    { path = "Interface\\Icons\\INV_Misc_Food_15",         label = "Cooking" },
    { path = "Interface\\Icons\\Spell_Nature_Regeneration", label = "Healing" },
    { path = "Interface\\Icons\\INV_Misc_Note_01",         label = "Other" },
}
Services.ICONS = SERVICE_ICONS

local function Settings()
    return PN.Settings.Get()
end

local function Store()
    GuildGateDB = GuildGateDB or {}
    GuildGateDB.services = GuildGateDB.services or {}      -- mine
    GuildGateDB.guildServices = GuildGateDB.guildServices or {}
    GuildGateDB.recipes = GuildGateDB.recipes or {}        -- learned reagents
    return GuildGateDB
end

Services.Store = Store

--- One shape for a name, so the forms the client and the addon channel use
--- all compare equal: hyphens are the space in a "First Last" name here,
--- and only the first two words are the name.
local function Canon(text)
    text = tostring(text or ""):gsub("%-", " "):gsub("%s+", " ")
    text = (text:gsub("^%s+", ""):gsub("%s+$", "")):lower()
    local a, b = text:match("^(%S+)%s+(%S+)")
    if a and b then return a .. " " .. b end
    return text
end

--- Is this guild author really this player, under another spelling or the
--- truncated name an older build stored? Those entries are echoes of our
--- own broadcasts, never somebody else's listing.
local function IsSelfAuthor(author)
    local me = PN.MyFullName()
    if type(me) ~= "string" or me == "" then return false end
    local canonMe, canonAuthor = Canon(me), Canon(author)
    if canonAuthor == canonMe then return true end
    return canonAuthor == (canonMe:match("^(%S+)") or canonMe)
end
Services.IsSelfAuthor = IsSelfAuthor

--- Services expire on the same ten-day clock as needs: a listing nobody
--- renewed is as stale as a request nobody filled, and the player who posted
--- it has usually moved on. Swept lazily on read, like Needs.
local function SweepServices(list, now)
    if type(list) ~= "table" then return 0 end
    local gone = 0
    for i = #list, 1, -1 do
        local ts = tonumber(list[i] and list[i].ts)
        -- No timestamp means it predates expiry; stamp it now rather than
        -- deleting something the player never agreed to lose.
        if not ts then
            list[i].ts = now
        elseif (now - ts) > (PN.Needs and PN.Needs.LIFETIME or (10 * 24 * 60 * 60)) then
            table.remove(list, i)
            gone = gone + 1
        end
    end
    return gone
end
Services.Sweep = SweepServices

--- Sweep mine and the guild's. Returns mine, theirs.
function Services.SweepAll()
    local now = time()
    local db = Store()
    local mine = SweepServices(db.services, now)
    local theirs = 0
    for author, list in pairs(db.guildServices or {}) do
        theirs = theirs + SweepServices(list, now)
        if #list == 0 then db.guildServices[author] = nil end
    end
    return mine, theirs
end

--- How long a listing has left, phrased for a row. nil until it is close.
function Services.ExpiryLabel(entry)
    if PN.Needs and PN.Needs.ExpiryLabel then
        return PN.Needs.ExpiryLabel(entry)
    end
    return nil
end

local function MyList()
    local db = Store()
    SweepServices(db.services, time())
    return db.services
end

-- ---------------------------------------------------------------------------
-- Learning reagents from the player's own profession windows
-- ---------------------------------------------------------------------------

--- Walk the open trade skill window and remember each recipe's reagents.
local function ScanTradeSkill()
    if type(GetNumTradeSkills) ~= "function" then return 0 end
    local okCount, count = pcall(GetNumTradeSkills)
    if not okCount or not count or count == 0 then return 0 end

    local recipes = Store().recipes
    local learned = 0

    for i = 1, count do
        local okInfo, name, kind = pcall(GetTradeSkillInfo, i)
        if okInfo and name and kind ~= "header" then
            local reagents = {}
            local okNum, numReagents = pcall(GetTradeSkillNumReagents, i)
            if okNum and numReagents then
                for r = 1, numReagents do
                    local okR, reagentName, _, reagentCount = pcall(GetTradeSkillReagentInfo, i, r)
                    if okR and reagentName then
                        local link
                        local okL, l = pcall(GetTradeSkillReagentItemLink, i, r)
                        if okL then link = l end
                        reagents[#reagents + 1] = {
                            name = reagentName,
                            count = reagentCount or 1,
                            itemID = link and tonumber(tostring(link):match("item:(%d+)")) or nil,
                        }
                    end
                end
            end
            local okLink, itemLink = pcall(GetTradeSkillItemLink, i)
            recipes[name] = {
                name = name,
                reagents = reagents,
                itemID = okLink and itemLink and tonumber(tostring(itemLink):match("item:(%d+)")) or nil,
                ts = time(),
            }
            learned = learned + 1
        end
    end
    return learned
end

Services.ScanTradeSkill = ScanTradeSkill

--- What does making this cost? Returns a list of reagents, possibly empty.
function Services.ReagentsFor(itemName)
    if type(itemName) ~= "string" then return {} end
    local recipe = Store().recipes[itemName]
    return (recipe and recipe.reagents) or {}
end

--- Every recipe name we have learned, for suggesting as the player types.
function Services.KnownRecipes()
    local out = {}
    for name in pairs(Store().recipes) do out[#out + 1] = name end
    table.sort(out)
    return out
end

-- ---------------------------------------------------------------------------
-- My offerings
-- ---------------------------------------------------------------------------

--- Add something you can do.
--- entry = { title, itemID, price, details, icon,
---           reagents = { {name,count,required}, ... }, keywords = { "..." } }
function Services.Add(title, price, itemID, details, icon, acquire)
    -- The guild may require a rank to list services at all.
    local cfg = Settings()
    if type(cfg.rankService) == "number" and PN.Ranks
        and not PN.Ranks.AtLeast(cfg.rankService) then
        if cfg.rankService >= PN.Ranks.OFF then
            return nil, "services are turned off for this guild"
        end
        return nil, "you need to be "
            .. PN.Ranks.NameFor(cfg.rankService) .. " or above to list a service"
    end
    if type(title) ~= "string" or title:match("^%s*$") then
        return nil, "give it a name first"
    end

    -- Clamp to the SAME limits the receiving end applies. Without this the
    -- author kept the full text while every guildmate saw it cut to the
    -- wire limit, and nothing said so: a 300-character title read back
    -- perfectly on the author's own screen but arrived as 80 everywhere
    -- else. Clean also strips colour codes and control characters that a
    -- pasted title can carry in. Calendar.Add has always done this.
    local Clean = (PN.Sync and PN.Sync.Clean)
        or function(s, n)
            if type(s) ~= "string" then return nil end
            s = s:gsub("^%s+", ""):gsub("%s+$", "")
            if s == "" then return nil end
            return n and s:sub(1, n) or s
        end
    local LIM = (PN.Sync and PN.Sync.LIMITS) or {}

    title = Clean(title, LIM.title or 80)
    if not title then
        return nil, "give it a name first"
    end

    local entry = {
        id = tostring(time()) .. "-" .. tostring(math.random(1000, 9999)),
        title = title,
        price = Clean(price, LIM.price or 32) or "Free",
        acquire = Clean(acquire, LIM.acquire or 48),
        itemID = itemID,
        details = Clean(details, LIM.body or 400),
        icon = (type(icon) == "string" and icon ~= "") and icon or nil,
        keywords = {},
        reagents = {},
        ts = time(),
    }

    -- Pull in the reagents when we know the recipe, each required by default
    -- so the player only has to untick what they will supply themselves.
    for _, reagent in ipairs(Services.ReagentsFor(title)) do
        entry.reagents[#entry.reagents + 1] = {
            name = reagent.name,
            count = reagent.count,
            itemID = reagent.itemID,
            required = true,
        }
    end

    local list = MyList()
    list[#list + 1] = entry
    return entry
end

function Services.Remove(id)
    local list = MyList()
    for i = #list, 1, -1 do
        if list[i].id == id then table.remove(list, i) return true end
    end
    return false
end

function Services.AddKeyword(id, word)
    if type(word) ~= "string" or word:match("^%s*$") then return false end

    -- Same clamp as the wire. A keyword longer than LIM.keyword arrives
    -- cut, and keywords past LIM.keywordsPerEntry are dropped on receipt,
    -- so refuse them here where the player can be told rather than letting
    -- their list quietly differ from everyone else's.
    local Clean = (PN.Sync and PN.Sync.Clean)
        or function(s, n)
            if type(s) ~= "string" then return nil end
            s = s:gsub("^%s+", ""):gsub("%s+$", "")
            if s == "" then return nil end
            return n and s:sub(1, n) or s
        end
    local LIM = (PN.Sync and PN.Sync.LIMITS) or {}

    word = Clean(word, LIM.keyword or 32)
    if not word then return false end
    for _, entry in ipairs(MyList()) do
        if entry.id == id then
            entry.keywords = entry.keywords or {}
            for _, existing in ipairs(entry.keywords) do
                if existing:lower() == word:lower() then return true end
            end
            if #entry.keywords >= (LIM.keywordsPerEntry or 12) then
                return false, "that listing already has as many keywords as will travel"
            end
            entry.keywords[#entry.keywords + 1] = word
            return true
        end
    end
    return false
end

--- Search everything the guild has offered, plus your own.
function Services.Search(query)
    local needle = tostring(query or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    local out = {}

    local function consider(entry, author)
        local hay = (entry.title or ""):lower()
        local matched = (needle == "") or hay:find(needle, 1, true) ~= nil
        if not matched then
            for _, word in ipairs(entry.keywords or {}) do
                if tostring(word):lower():find(needle, 1, true) then matched = true break end
            end
        end
        if matched then
            out[#out + 1] = {
                author = author,
                title = entry.title,
                price = entry.price,
                acquire = entry.acquire,
                icon = entry.icon,
                details = entry.details,
                keywords = entry.keywords,
                reagents = entry.reagents,
                itemID = entry.itemID,
            }
        end
    end

    local me = PN.MyFullName()
    for _, entry in ipairs(MyList()) do consider(entry, me) end
    for author, list in pairs(Store().guildServices) do
        -- Skip our own broadcasts echoed back: they duplicate MyList above,
        -- and an older build filed them under a shortened name.
        if not IsSelfAuthor(author) then
            for _, entry in ipairs(list or {}) do consider(entry, author) end
        end
    end

    table.sort(out, function(a, b) return (a.title or "") < (b.title or "") end)
    return out
end

-- ---------------------------------------------------------------------------
-- Sharing
-- ---------------------------------------------------------------------------

local function Esc(text)
    return tostring(text or ""):gsub("\\", "\\\\"):gsub("|", "\\p"):gsub("\t", "\\t"):gsub("~", "\\~")
end

function Services.Broadcast()
    if not Settings().servicesSync then return end
    if not PN.Sync then return end

    for _, entry in ipairs(MyList()) do
        local body = table.concat({
            Esc(entry.title),
            Esc(entry.price),
            Esc(table.concat(entry.keywords or {}, ",")),
            tostring(entry.itemID or ""),
            Esc(entry.acquire or ""),
            Esc(entry.details or ""),
        }, "~")
        -- Sync handles chunking and the header.
        PN.Sync.SendServices(body)
    end
end

--- A listing arriving from a guildmate.
function Services.OnReceive(sender, body, Unesc)
    if not Settings().servicesSync then return end
    -- Split on real separators. A `[^~]*` pattern cannot do this: Esc
    -- turns a typed tilde into `\~` and a Lua character class has no
    -- lookbehind, so the pattern splits inside the escape and shifts every
    -- later field. A service title with a tilde in it used to arrive
    -- truncated with its price holding the rest of the title.
    local Split = PN.Sync and PN.Sync.SplitEsc
    if not Split then return end
    local f = Split(body)

    -- Field count decides the shape; the last two were added later.
    local title, price, keywords, itemID, acquire, details
    if #f >= 6 then
        title, price, keywords, itemID, acquire, details =
            f[1], f[2], f[3], f[4], f[5], f[6]
    else
        title, price, keywords, itemID = f[1], f[2], f[3], f[4]
        acquire, details = nil, nil
    end
    if not title or title == "" then return end

    -- Clamp and strip, for the same reasons the calendar does: these go
    -- straight into single-line UI rows, and nothing stops a guildmate on
    -- a modified build sending a 400-character title full of colour codes.
    -- Unescape ONCE, into named locals, then clamp. Every use below reads
    -- a decoded local, so no field can be unescaped twice (which eats real
    -- backslashes) or left encoded (which would show "\p" to the player).
    local Clean = (PN.Sync and PN.Sync.Clean)
        or function(s) return (s ~= "" and s) or nil end
    local LIM = (PN.Sync and PN.Sync.LIMITS) or {}

    local titleText = Clean(Unesc(title), LIM.title or 80)
    if not titleText then return end
    local priceText   = Clean(Unesc(price or ""), LIM.price or 32) or "Free"
    local acquireText = (acquire and acquire ~= "")
        and Clean(Unesc(acquire), LIM.acquire or 48) or nil
    local detailsText = (details and details ~= "")
        and Clean(Unesc(details), LIM.body or 400) or nil

    local store = Store().guildServices
    store[sender] = store[sender] or {}

    -- Keywords are a comma-separated list inside ONE field: decode the
    -- whole field first, then split, then clamp each word. Splitting
    -- before decoding would cut an escape sequence in half.
    local words = {}
    for word in tostring(Unesc(keywords or "")):gmatch("[^,]+") do
        local w = Clean(word, LIM.keyword or 32)
        if w then words[#words + 1] = w end
        if #words >= (LIM.keywordsPerEntry or 12) then break end
    end

    -- Cap how many listings one sender can occupy in our save file.
    -- Date-based sweeping does not help here: a thousand listings all
    -- posted today are all fresh. SavedVariables is rewritten every
    -- logout, so unbounded growth is a permanent login cost.
    -- Replacing an existing title is always allowed (checked below), so
    -- this only refuses genuinely NEW listings past the cap.
    local CAP = LIM.servicesPerSender or 40
    if #store[sender] >= CAP then
        local known = false
        for _, e in ipairs(store[sender]) do
            if e.title == titleText then known = true break end
        end
        if not known then return end
    end

    -- Replace this sender's entry with the same title rather than piling up.
    for i = #store[sender], 1, -1 do
        if store[sender][i].title == titleText then table.remove(store[sender], i) end
    end

    store[sender][#store[sender] + 1] = {
        title = titleText,
        price = priceText,
        acquire = acquireText,
        details = detailsText,
        keywords = words,
        itemID = tonumber(itemID),
        ts = time(),
    }
end

--- Repair guild entries that are really this player's own, filed under a
--- truncated name by the broadcast echo Sync used to let through (so
--- "Needle-Work" became "Needle"). Entries the player still has are dropped
--- as duplicates; any the player no longer has are moved back to their own
--- list, since that listing exists nowhere else. Returns moved, dropped.
--- What the purge sees, and what it would do. /gate services
function Services.Report()
    local store = Store().guildServices
    local me = PN.MyFullName()
    PN.Print("services:")
    PN.Print(string.format("   my name: %s", tostring(me)))
    PN.Print(string.format("   my own listings: %d", #MyList()))
    for _, entry in ipairs(MyList()) do
        PN.Print(string.format("      %s", tostring(entry.title)))
    end
    local authors = 0
    for author, list in pairs(store) do
        authors = authors + 1
        PN.Print(string.format("   guild author %q: %d listing(s), mine=%s",
            tostring(author), #(list or {}), tostring(IsSelfAuthor(author))))
        for _, entry in ipairs(list or {}) do
            PN.Print(string.format("      %s", tostring(entry.title)))
        end
    end
    if authors == 0 then PN.Print("   no guild listings stored") end
    local moved, dropped = Services.PurgeSelfEchoes()
    PN.Print(string.format("   purge now: moved %d, dropped %d",
        moved or 0, dropped or 0))
    PN.Print(string.format("   my own listings after: %d", #MyList()))
end

function Services.PurgeSelfEchoes()
    local store = Store().guildServices
    -- Without a readable name there is nothing to compare against, and
    -- every author would look like somebody else.
    local me = PN.MyFullName()
    if type(me) ~= "string" or me == "" then return 0, 0 end

    local mine = MyList()
    local haveTitle = {}
    for _, entry in ipairs(mine) do
        if entry.title then haveTitle[entry.title] = true end
    end

    local moved, dropped = 0, 0
    for author, list in pairs(store) do
        -- An echo is this player's own name in another shape: the hyphen
        -- form the client sometimes sends, or just the first word, which is
        -- what the old split left behind.
        if IsSelfAuthor(author) then
            for i = #list, 1, -1 do
                local entry = list[i]
                if entry and entry.title then
                    if haveTitle[entry.title] then
                        dropped = dropped + 1
                    else
                        -- Rebuild it as a local listing: the broadcast form
                        -- carries no details or icon, so only what it had.
                        mine[#mine + 1] = {
                            id = tostring(time()) .. "-" .. tostring(math.random(1000, 9999)),
                            title = entry.title,
                            price = entry.price or "Free",
                            itemID = entry.itemID,
                            keywords = entry.keywords or {},
                            reagents = entry.reagents or {},
                            ts = entry.ts or time(),
                        }
                        haveTitle[entry.title] = true
                        moved = moved + 1
                    end
                    table.remove(list, i)
                end
            end
            if #list == 0 then store[author] = nil end
        end
    end
    return moved, dropped
end

-- ---------------------------------------------------------------------------
-- The pane
-- ---------------------------------------------------------------------------

function Services.BuildPane(parent)
    local pane = CreateFrame("Frame", nil, parent)
    pane:SetAllPoints()
    pane:Hide()

    local MARK = "Interface\\Icons\\Trade_BlackSmithing"

    -- Card 1: adding something you offer.
    local addCard = PN.Skin.Card(pane, MARK)
    PN.Skin.Parchmentise(addCard)
    addCard:SetPoint("TOPLEFT", pane, "TOPLEFT", 0, 0)
    addCard:SetPoint("TOPRIGHT", pane, "TOPRIGHT", 0, 0)
    addCard:SetHeight(146)      -- one more row: "How to acquire"
    pane.addCard = addCard
    PN.Skin.CardTitle(addCard, "What I can do for people")

    local hint = addCard:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    hint:SetText("An item you can craft, or anything else you offer.")
    hint:SetTextColor(unpack(PN.Skin.MUTED))
    local f, _, fl = hint:GetFont(); hint:SetFont(f, 11, fl)
    hint:SetPoint("TOPLEFT", addCard, "TOPLEFT", 12, -28)

    -- Entry row
    local titleBox = PN.Skin.SearchBox(addCard, "item name, or what you offer")
    titleBox:SetWidth(226)
    -- Cap at what the wire carries, so the box cannot accept text that
    -- Services.Add would then clamp away without saying so.
    if titleBox.SetMaxLetters and PN.Sync and PN.Sync.LIMITS then
        titleBox:SetMaxLetters(PN.Sync.LIMITS.title or 80)
    end
    titleBox:SetPoint("TOPLEFT", hint, "BOTTOMLEFT", 6, -8)
    pane.titleBox = titleBox

    -- Price choice. A dropdown rather than a cycling button: a cycle hides
    -- the other options until you click through them, and gives no way back.
    local priceDrop = PN.Skin.Dropdown(addCard, 120,
        (function()
            local items = {}
            for _, kind in ipairs(PRICE_KINDS) do
                items[#items + 1] = { text = kind, value = kind }
            end
            return items
        end)(),
        function(value) pane.priceValue = value end, PRICE_KINDS[1])
    priceDrop:SetPoint("LEFT", titleBox, "RIGHT", 10 + 6, 0)
    pane.priceDrop = priceDrop
    pane.priceValue = PRICE_KINDS[1]

    -- Icon choice: a button showing the current icon, opening a small grid.
    local iconButton = CreateFrame("Button", nil, addCard)
    iconButton:SetSize(22, 22)
    iconButton:SetPoint("LEFT", priceDrop, "RIGHT", 8, 0)
    iconButton.texture = iconButton:CreateTexture(nil, "ARTWORK")
    iconButton.texture:SetAllPoints()
    iconButton.texture:SetTexture(SERVICE_ICONS[1].path)
    iconButton.texture:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local iconEdge = iconButton:CreateTexture(nil, "BACKGROUND")
    iconEdge:SetPoint("TOPLEFT", -1, 1)
    iconEdge:SetPoint("BOTTOMRIGHT", 1, -1)
    iconEdge:SetColorTexture(0, 0, 0, 0.8)
    iconButton:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    pane.iconButton = iconButton
    pane.iconValue = SERVICE_ICONS[1].path

    -- The grid itself, built once and toggled.
    local picker = CreateFrame("Frame", nil, addCard, "BackdropTemplate")
    local COLS, CELL = 6, 26
    picker:SetSize(COLS * CELL + 8, math.ceil(#SERVICE_ICONS / COLS) * CELL + 8)
    picker:SetPoint("TOPLEFT", iconButton, "BOTTOMLEFT", 0, -4)
    picker:SetFrameStrata("DIALOG")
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
    for i, entry in ipairs(SERVICE_ICONS) do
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
            pane.iconValue = entry.path
            iconButton.texture:SetTexture(entry.path)
            picker:Hide()
        end)
    end
    iconButton:SetScript("OnClick", function() picker:SetShown(not picker:IsShown()) end)
    iconButton:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Choose an icon for this listing")
        GameTooltip:Show()
    end)
    iconButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
    pane.iconPicker = picker

    -- Optional detail line, so a listing can say more than its name.
    -- How to acquire. The listing says what it costs; this says what the
    -- buyer actually DOES to start it, which otherwise ends up buried in
    -- the free-text details where no filter can reach it.
    local acquireLabel = addCard:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    acquireLabel:SetText("How to acquire")
    acquireLabel:SetTextColor(unpack(PN.Skin.MUTED))
    local af, _, afl = acquireLabel:GetFont(); acquireLabel:SetFont(af, 11, afl)
    acquireLabel:SetPoint("TOPLEFT", titleBox, "BOTTOMLEFT", 6, -12)

    local acquireDrop = PN.Skin.Dropdown(addCard, 170,
        (function()
            local items = {}
            for _, kind in ipairs(ACQUIRE_KINDS) do
                items[#items + 1] = { text = kind, value = kind }
            end
            return items
        end)(),
        function(value) pane.acquireValue = value end, ACQUIRE_KINDS[1])
    acquireDrop:SetPoint("LEFT", acquireLabel, "RIGHT", 8, 0)
    pane.acquireDrop = acquireDrop
    pane.acquireValue = ACQUIRE_KINDS[1]


    local detailBox = PN.Skin.SearchBox(addCard, "details (optional) - times, conditions, notes")
    if detailBox.SetMaxLetters and PN.Sync and PN.Sync.LIMITS then
        detailBox:SetMaxLetters(PN.Sync.LIMITS.body or 400)
    end
    detailBox:SetPoint("TOPLEFT", acquireLabel, "BOTTOMLEFT", -6, -10)
    detailBox:SetPoint("RIGHT", priceDrop, "RIGHT", 0, 0)
    pane.detailBox = detailBox

    local addButton = CreateFrame("Button", nil, addCard, "UIPanelButtonTemplate")
    addButton:SetSize(60, 22)
    addButton:SetPoint("LEFT", iconButton, "RIGHT", 8, 0)
    addButton:SetText("Add")
    addButton:SetScript("OnClick", function()
        local text = titleBox:GetText()
        local entry, reason = Services.Add(text, pane.priceValue, nil,
            detailBox:GetText(), pane.iconValue, pane.acquireValue)
        if not entry then
            PN.Print(reason)
            return
        end
        titleBox:SetText("")
        detailBox:SetText("")
        picker:Hide()
        Services.Refresh(pane)
        Services.Broadcast()
    end)
    detailBox:SetScript("OnEnterPressed", function() addButton:Click() end)
    titleBox:SetScript("OnEnterPressed", function() addButton:Click() end)

    -- Card 2: what is already listed.
    local listCard = PN.Skin.Card(pane, nil)
    PN.Skin.Parchmentise(listCard)
    listCard:SetPoint("TOPLEFT", addCard, "BOTTOMLEFT", 0, -8)
    listCard:SetPoint("TOPRIGHT", addCard, "BOTTOMRIGHT", 0, -8)
    listCard:SetPoint("BOTTOM", pane, "BOTTOM", 0, 0)
    pane.listCard = listCard
    PN.Skin.CardTitle(listCard, "Listed")

    local well = PN.Skin.Well(listCard)
    well:SetPoint("TOPLEFT", listCard, "TOPLEFT", 11, -28)
    well:SetPoint("BOTTOMRIGHT", listCard, "BOTTOMRIGHT", -11, 10)

    local scroll = CreateFrame("ScrollFrame", nil, well, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", well, "TOPLEFT", 7, -6)
    scroll:SetPoint("BOTTOMRIGHT", well, "BOTTOMRIGHT", -26, 6)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(10, 10)
    scroll:SetScrollChild(content)
    pane.scroll, pane.content, pane.rows = scroll, content, {}

    return pane
end

local function BuildRow(pane, index)
    local row = pane.rows[index]
    if row then return row end

    row = CreateFrame("Frame", nil, pane.content)
    row:SetHeight(42)

    -- Zebra striping, the look this list had before 3.0. The
    -- parchment is the page ground behind these rows now.
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    row.bg:SetColorTexture(0, 0, 0, index % 2 == 0 and 0.72 or 0.62)

    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(22, 22)
    row.icon:SetPoint("TOPLEFT", row, "TOPLEFT", 4, -4)
    row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

    row.title = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.title:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 6, -2)
    row.title:SetJustifyH("LEFT")

    row.detail = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.detail:SetPoint("TOPLEFT", row.title, "BOTTOMLEFT", 0, -2)
    row.detail:SetTextColor(0.65, 0.65, 0.7)
    row.detail:SetJustifyH("LEFT")

    row.remove = CreateFrame("Button", nil, row, "UIPanelCloseButton")
    row.remove:SetSize(20, 20)
    row.remove:SetPoint("TOPRIGHT", row, "TOPRIGHT", -2, -2)

    pane.rows[index] = row
    return row
end

function Services.Refresh(pane)
    if not pane or not pane.rows then return end
    for _, row in ipairs(pane.rows) do row:Hide() end

    local list = MyList()
    local y = 0
    for i, entry in ipairs(list) do
        local row = BuildRow(pane, i)
        row:SetPoint("TOPLEFT", pane.content, "TOPLEFT", 0, -y)
        row:SetWidth(math.max(pane.scroll:GetWidth() - 8, 100))

        local icon = "Interface\\Icons\\inv_misc_note_01"
        if entry.itemID and C_Item and C_Item.GetItemIconByID then
            local ok, path = pcall(C_Item.GetItemIconByID, entry.itemID)
            if ok and path then icon = path end
        end
        row.icon:SetTexture(icon)
        row.title:SetText(entry.title)

        local bits = { "|cffffd100" .. (entry.price or "Free") .. "|r" }
        if entry.reagents and #entry.reagents > 0 then
            local needed = 0
            for _, reagent in ipairs(entry.reagents) do
                if reagent.required then needed = needed + 1 end
            end
            bits[#bits + 1] = string.format("%d of %d mats from them", needed, #entry.reagents)
        end
        if entry.keywords and #entry.keywords > 0 then
            bits[#bits + 1] = "tags: " .. table.concat(entry.keywords, ", ")
        end
        if entry.details and entry.details ~= "" then
            table.insert(bits, 1, entry.details)
        end
        row.detail:SetText(table.concat(bits, "   -   "))

        -- The chosen icon, where the row has somewhere to put it.
        if row.icon then
            row.icon:SetTexture(entry.icon or SERVICE_ICONS[#SERVICE_ICONS].path)
            row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            row.icon:Show()
        end

        row.remove:SetScript("OnClick", function()
            Services.Remove(entry.id)
            Services.Refresh(pane)
        end)

        -- Mats, each tickable, so only what you actually want supplied is asked for.
        row:SetScript("OnEnter", function(self)
            if not entry.reagents or #entry.reagents == 0 then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(entry.title)
            GameTooltip:AddLine("Mats:", 0.7, 0.7, 0.75)
            for _, reagent in ipairs(entry.reagents) do
                GameTooltip:AddDoubleLine(
                    string.format("%s x%d", reagent.name, reagent.count or 1),
                    reagent.required and "|cffff8080they bring|r" or "|cff80ff80I bring|r")
            end
            GameTooltip:AddLine("Click a mat in the note window to switch who brings it.", 0.5, 0.5, 0.55, true)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)

        row:Show()
        y = y + 46
    end

    if #list == 0 then
        if not pane.empty then
            pane.empty = pane.content:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            pane.empty:SetTextColor(0.5, 0.5, 0.55)
            pane.empty:SetPoint("TOPLEFT", pane.content, "TOPLEFT", 4, -4)
            pane.empty:SetText("Nothing listed yet. Open your professions once so the\naddon learns your recipes, then add what you can make.")
            pane.empty:SetJustifyH("LEFT")
        end
        pane.empty:Show()
    elseif pane.empty then
        pane.empty:Hide()
    end

    pane.content:SetHeight(math.max(y, 10))
    pane.content:SetWidth(math.max(pane.scroll:GetWidth(), 10))
end

-- Learn recipes whenever a profession window is open.
local watcher = CreateFrame("Frame")
watcher:RegisterEvent("TRADE_SKILL_SHOW")
watcher:RegisterEvent("TRADE_SKILL_UPDATE")
watcher:SetScript("OnEvent", function()
    pcall(ScanTradeSkill)
end)

--- Drop guild entries that are really our own broadcasts echoed back.
---
--- Until the self-name was fixed, our own listings came back under the full
--- "First Last" name while our copy sat under the short one, so every
--- service and need we posted showed twice. The code no longer stores them,
--- but data saved before the fix still carries the echoes.
---
--- NOTE: there used to be a SECOND Services.PurgeSelfEchoes defined here,
--- below the real one. Lua takes the last definition, so the version that
--- actually ran was this one -- which DELETED the player's echoed
--- listings outright instead of reclaiming them, and returned one count
--- where the caller above unpacks two. The careful migration further up
--- this file had been dead code since the day it was written.
---
--- The reclaiming version is the one that survives. Needs are swept by
--- Services.PurgeSelfNeeds below, which is what the deleted version was
--- doing for guildNeeds.

--- The same reclaim for Needs: an echo of your own need, filed under a
--- truncated form of your name, becomes your own need again.
function Services.PurgeSelfNeeds()
    local store = Store().guildNeeds
    if type(store) ~= "table" then return 0 end
    local me = PN.MyFullName()
    if type(me) ~= "string" or me == "" then return 0 end

    local moved = 0
    for author, list in pairs(store) do
        if IsSelfAuthor(author) and type(list) == "table" then
            for i = #list, 1, -1 do
                local entry = list[i]
                if entry and entry.title and PN.Needs and PN.Needs.Add then
                    -- Re-add through the normal path so expiry and icon
                    -- defaults are applied the same way as a fresh post.
                    local ok = pcall(PN.Needs.Add, entry.title, entry.itemID,
                                     entry.kind, entry.details, entry.icon)
                    if ok then moved = moved + 1 end
                end
                table.remove(list, i)
            end
            if #list == 0 then store[author] = nil end
        end
    end
    return moved
end


return Services
