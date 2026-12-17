-- GuildGate - what the player needs
--
-- The mirror of Services: Services is what you can do for others, Needs is
-- what you want from them. The two share a shape deliberately, so the guild
-- page can lay them out side by side and the sync code can treat them alike.
--
-- Everything here expires. A need that nobody filled is noise a week later,
-- and the player who posted it has usually forgotten it exists, so entries
-- carry a timestamp and are swept once they pass LIFETIME. The sweep is
-- lazy: it runs when the list is read, which is often enough and costs
-- nothing when the addon is idle.

local ADDON_NAME, PN = ...

PN.Needs = PN.Needs or {}
local Needs = PN.Needs

--- Ten days, in seconds. Entries older than this are dropped on read.
Needs.LIFETIME = 10 * 24 * 60 * 60

--- Shown as "3d left" only once an entry is inside this window, so the list
--- stays quiet until something is actually about to go.
Needs.WARN_WITHIN = 3 * 24 * 60 * 60

-- Icons offered when the need is not a specific item: the player picks one
-- rather than typing a texture path. Raids and dungeons are here because a
-- group is the most common thing to need that is not an object.
local NEED_ICONS = {
    { key = "item",    name = "Item",       icon = "Interface\\Icons\\INV_Misc_Bag_08" },
    { key = "dungeon", name = "Dungeon",    icon = "Interface\\Icons\\INV_Misc_Head_Dragon_01" },
    { key = "raid",    name = "Raid",       icon = "Interface\\Icons\\INV_Helmet_08" },
    { key = "quest",   name = "Quest help", icon = "Interface\\Icons\\INV_Misc_Note_01" },
    { key = "craft",   name = "Crafting",   icon = "Interface\\Icons\\Trade_BlackSmithing" },
    { key = "gold",    name = "Gold",       icon = "Interface\\Icons\\INV_Misc_Coin_01" },
    { key = "group",   name = "Group",      icon = "Interface\\Icons\\INV_Misc_GroupLooking" },
    { key = "other",   name = "Other",      icon = "Interface\\Icons\\INV_Misc_QuestionMark" },
}
Needs.ICONS = NEED_ICONS

local function Settings()
    return PN.Settings.Get()
end

local function Store()
    GuildGateDB = GuildGateDB or {}
    GuildGateDB.needs = GuildGateDB.needs or {}          -- mine
    GuildGateDB.guildNeeds = GuildGateDB.guildNeeds or {} -- theirs, by author
    return GuildGateDB
end
Needs.Store = Store

--- Has this entry outlived its ten days?
local function Expired(entry, now)
    local ts = tonumber(entry and entry.ts)
    if not ts then return false end        -- no timestamp: keep, do not guess
    return (now - ts) > Needs.LIFETIME
end
Needs.Expired = Expired

--- Seconds left before an entry expires, or nil when it has no timestamp.
function Needs.TimeLeft(entry)
    local ts = tonumber(entry and entry.ts)
    if not ts then return nil end
    return math.max(0, (ts + Needs.LIFETIME) - time())
end

--- "3d left" when an entry is near its end, otherwise nil so the row stays
--- clean. Days are rounded up: an entry with six hours left reads "1d left",
--- which is the honest reading for somebody deciding whether to act on it.
function Needs.ExpiryLabel(entry)
    local left = Needs.TimeLeft(entry)
    if not left or left > Needs.WARN_WITHIN then return nil end
    if left <= 0 then return "expired" end
    local days = math.ceil(left / 86400)
    if days <= 1 then
        local hours = math.ceil(left / 3600)
        if hours <= 1 then return "under 1h left" end
        return hours .. "h left"
    end
    return days .. "d left"
end

--- Drop everything past its lifetime, in place. Returns how many went.
--- Called on read, so a list is never shown with dead entries in it.
local function Sweep(list, now)
    if type(list) ~= "table" then return 0 end
    local gone = 0
    for i = #list, 1, -1 do
        if Expired(list[i], now) then
            table.remove(list, i)
            gone = gone + 1
        end
    end
    return gone
end

--- Sweep every list, mine and the guild's. Returns mine, theirs.
function Needs.SweepAll()
    local now = time()
    local db = Store()
    local mine = Sweep(db.needs, now)
    local theirs = 0
    for author, list in pairs(db.guildNeeds) do
        theirs = theirs + Sweep(list, now)
        if #list == 0 then db.guildNeeds[author] = nil end
    end
    return mine, theirs
end

--- My needs, swept first so callers never see a stale one.
local function MyList()
    local db = Store()
    Sweep(db.needs, time())
    return db.needs
end
Needs.MyList = MyList

--- entry = { id, title, itemID, icon, kind, details, ts }
--- `kind` is one of NEED_ICONS' keys; `itemID` is set only for a real item.
function Needs.Add(title, itemID, kind, details, icon)
    -- The guild may require a rank to post needs at all.
    do
        local cfg = PN.Settings.Get()
        if type(cfg.rankNeed) == "number" and PN.Ranks
            and not PN.Ranks.AtLeast(cfg.rankNeed) then
            if cfg.rankNeed >= PN.Ranks.OFF then
                return nil, "needs are turned off for this guild"
            end
            return nil, "you need to be "
                .. PN.Ranks.NameFor(cfg.rankNeed) .. " or above to post a need"
        end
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

    local list = MyList()
    for _, entry in ipairs(list) do
        if entry.title:lower() == title:lower() then
            -- Asking for the same thing again renews it rather than making
            -- a second row: the player means "still want this".
            entry.icon = PN.ListingIcons.Resolve(PN.ListingIcons.Key(icon))
            entry.ts = time()
            return entry
        end
    end

    local entry = {
        id = tostring(time()) .. "-" .. tostring(math.random(1000, 9999)),
        title = title,
        itemID = tonumber(itemID),
        kind = (type(kind) == "string" and kind ~= "") and kind or "other",
        details = Clean(details, LIM.body or 400),
        icon = PN.ListingIcons.Resolve(PN.ListingIcons.Key(icon)),
        ts = time(),
    }
    list[#list + 1] = entry
    return entry
end

--- Post it again, resetting the ten days.
function Needs.Renew(id)
    for _, entry in ipairs(MyList()) do
        if entry.id == id then entry.ts = time() return true end
    end
    return false
end

function Needs.Remove(id)
    local list = MyList()
    for i = #list, 1, -1 do
        if list[i].id == id then table.remove(list, i) return true end
    end
    return false
end

--- The icon to draw for an entry: the item's own if it has one, else the
--- icon chosen for its kind, else a question mark.
function Needs.IconFor(entry)
    if type(entry) ~= "table" then return NEED_ICONS[#NEED_ICONS].icon end
    if entry.icon and entry.icon ~= "" then return entry.icon end
    if entry.itemID and C_Item and C_Item.GetItemIconByID then
        local ok, tex = pcall(C_Item.GetItemIconByID, entry.itemID)
        if ok and tex then return tex end
    end
    for _, row in ipairs(NEED_ICONS) do
        if row.key == entry.kind then return row.icon end
    end
    return NEED_ICONS[#NEED_ICONS].icon
end

--- Everything the guild needs, mine included, matching an optional query.
--- Shaped like Services.Search so the guild page can treat them alike.
function Needs.Search(query)
    Needs.SweepAll()
    query = tostring(query or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")

    local out = {}
    local function consider(entry, author, mine)
        if query ~= "" then
            local hay = (entry.title or "") .. " " .. (entry.details or "")
            if not hay:lower():find(query, 1, true) then return end
        end
        out[#out + 1] = {
            title = entry.title,
            itemID = entry.itemID,
            kind = entry.kind,
            details = entry.details,
            icon = Needs.IconFor(entry),
            author = author,
            mine = mine and true or false,
            ts = entry.ts,
            expiry = Needs.ExpiryLabel(entry),
        }
    end

    local me = PN.MyFullName()
    for _, entry in ipairs(MyList()) do consider(entry, me, true) end

    for author, list in pairs(Store().guildNeeds) do
        -- Our own broadcasts echo back; they are already in MyList above.
        local isSelf = PN.Services and PN.Services.IsSelfAuthor
            and PN.Services.IsSelfAuthor(author)
        if not isSelf then
            for _, entry in ipairs(list or {}) do consider(entry, author, false) end
        end
    end

    table.sort(out, function(a, b)
        if a.mine ~= b.mine then return a.mine end
        return (a.ts or 0) > (b.ts or 0)
    end)
    return out
end

--- Send mine to the guild.
function Needs.Broadcast()
    if not Settings().needsSync then return end
    if not PN.Sync or not PN.Sync.SendNeeds then return end

    for _, entry in ipairs(MyList()) do
        local body = table.concat({
            PN.Sync.Esc(entry.title),
            tostring(entry.itemID or ""),
            PN.Sync.Esc(entry.kind or "other"),
            PN.Sync.Esc(entry.details or ""),
            tostring(entry.ts or time()),
        }, "~")
        -- A trailing key keeps the five original fields readable by older clients.
        local key = PN.ListingIcons.Key(entry.icon)
        if key then body = body .. "~" .. key end
        PN.Sync.SendNeeds(body)
    end
end

--- A need arriving from a guildmate. The sender's own timestamp is kept, so
--- an entry expires ten days after it was posted rather than ten days after
--- we happened to hear about it.
function Needs.OnReceive(sender, body, Unesc)
    if not Settings().needsSync then return end
    -- Escape-aware split; see Sync.SplitEsc for why a pattern is wrong.
    local Split = PN.Sync and PN.Sync.SplitEsc
    if not Split then return end
    local f = Split(body)
    local title, itemID, kind, details, ts = f[1], f[2], f[3], f[4], f[5]
    if not title or title == "" then return end

    -- Unescape ONCE into named locals, then clamp. Reading a decoded
    -- local everywhere below means no field can be unescaped twice
    -- (which eats real backslashes) or left encoded.
    local Clean = (PN.Sync and PN.Sync.Clean)
        or function(s) return (s ~= "" and s) or nil end
    local LIM = (PN.Sync and PN.Sync.LIMITS) or {}

    local titleText = Clean(Unesc(title), LIM.title or 80)
    if not titleText then return end
    local kindText = Clean(Unesc(kind or ""), LIM.kind or 24) or ""
    local detailsText = (details and details ~= "")
        and Clean(Unesc(details), LIM.body or 400) or nil

    local stamp = tonumber(ts) or time()
    local entry = {
        title = titleText,
        itemID = tonumber(itemID),
        kind = kindText,
        icon = PN.ListingIcons.Resolve(f[6]),
        details = detailsText,
        ts = stamp,
    }
    if Expired(entry, time()) then return end   -- already dead: ignore it

    local store = Store().guildNeeds
    store[sender] = store[sender] or {}
    -- Same per-sender cap as Services; see the note there.
    local CAP = LIM.needsPerSender or 40
    if #store[sender] >= CAP then
        local known = false
        for _, e in ipairs(store[sender]) do
            if e.title == entry.title then known = true break end
        end
        if not known then return end
    end

    for i = #store[sender], 1, -1 do
        if store[sender][i].title == entry.title then
            table.remove(store[sender], i)
        end
    end
    store[sender][#store[sender] + 1] = entry
end

--- What the addon holds and what the sweep would do. /gate needs report
function Needs.Report()
    local db = Store()
    PN.Print("needs report:")
    PN.Print("   mine: " .. #(db.needs or {}))
    for _, entry in ipairs(db.needs or {}) do
        PN.Print(string.format("      %q  kind=%s  %s",
            tostring(entry.title), tostring(entry.kind),
            Needs.ExpiryLabel(entry) or "fresh"))
    end
    local authors = 0
    for author, list in pairs(db.guildNeeds or {}) do
        authors = authors + 1
        PN.Print(string.format("   from %q: %d", tostring(author), #(list or {})))
    end
    PN.Print("   guild authors: " .. authors)
    local mine, theirs = Needs.SweepAll()
    PN.Print(string.format("   swept: %d of mine, %d of theirs", mine, theirs))
end

return Needs
