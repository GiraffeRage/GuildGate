-- GuildGate - the item index
--
-- A name-to-id list of every item this client has shown us, kept in the saved
-- file so it survives a logout and grows the longer the addon is used.
--
-- WHY THIS EXISTS, and why it is not simply copied from another addon:
-- no addon on this client stores item NAMES. Auctionator's 5.7MB file is
-- serialised auction prices keyed by item id; Syndicator's is bag contents
-- by id. They all call GetItemInfo for the name, exactly as we do, because
-- Blizzard gives addons no readable item database to copy.
--
-- What the client WILL do is answer for any id on request:
-- C_Item.RequestLoadItemDataByID asks the server, and GET_ITEM_INFO_RECEIVED
-- fires with the name once it arrives. So the index is harvested from
-- everything the player sees - bags, bank, the merchant window, loot, the
-- auction house, links in chat - and each new name is kept for good.
--
-- The result is a list that is small at first and genuinely useful within a
-- session or two, without shipping a 10MB table or scraping another addon's
-- private data.

local ADDON_NAME, PN = ...

PN.Items = PN.Items or {}
local Items = PN.Items

local function DB()
    GuildGateDB = GuildGateDB or {}
    GuildGateDB.itemIndex = GuildGateDB.itemIndex or {}   -- [itemID] = name
    return GuildGateDB.itemIndex
end
Items.DB = DB

--- How many names we hold.
function Items.Count()
    local n = 0
    for _ in pairs(DB()) do n = n + 1 end
    return n
end

--- Remember one item. Safe to call with anything; only real names stick.
function Items.Remember(itemID, name)
    itemID = tonumber(itemID)
    if not itemID then return false end
    local index = DB()
    if index[itemID] then return false end

    if not name and C_Item and C_Item.GetItemInfo then
        local ok, got = pcall(C_Item.GetItemInfo, itemID)
        if ok then name = got end
    end
    if type(name) ~= "string" or name == "" then
        -- Not cached yet: ask the server and catch it on the event below.
        if C_Item and C_Item.RequestLoadItemDataByID then
            pcall(C_Item.RequestLoadItemDataByID, itemID)
        end
        return false
    end
    index[itemID] = name
    return true
end

--- Names matching what the player typed, best first. Exact match, then
--- prefix, then anything containing it - the order a person expects when
--- they half-remember a name.
function Items.Find(text, limit)
    limit = limit or 12
    text = tostring(text or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    if #text < 2 then return {} end

    local exact, prefix, contains = {}, {}, {}
    for itemID, name in pairs(DB()) do
        local low = name:lower()
        if low == text then
            exact[#exact + 1] = { itemID = itemID, name = name }
        elseif low:sub(1, #text) == text then
            prefix[#prefix + 1] = { itemID = itemID, name = name }
        elseif low:find(text, 1, true) then
            contains[#contains + 1] = { itemID = itemID, name = name }
        end
    end

    local function byName(a, b) return a.name < b.name end
    table.sort(prefix, byName)
    table.sort(contains, byName)

    local out = {}
    for _, group in ipairs({ exact, prefix, contains }) do
        for _, hit in ipairs(group) do
            if #out >= limit then return out end
            out[#out + 1] = hit
        end
    end
    return out
end

--- The icon for an id, when the client has it.
function Items.Icon(itemID)
    if not (itemID and C_Item and C_Item.GetItemIconByID) then return nil end
    local ok, tex = pcall(C_Item.GetItemIconByID, itemID)
    return ok and tex or nil
end

-- ---------------------------------------------------------------------------
-- Harvesting
-- ---------------------------------------------------------------------------

--- Everything in the player's bags.
local function ScanBags()
    if not (C_Container and C_Container.GetContainerNumSlots) then return 0 end
    local found = 0
    for bag = 0, 11 do
        local ok, slots = pcall(C_Container.GetContainerNumSlots, bag)
        if ok and (slots or 0) > 0 then
            for slot = 1, slots do
                local okInfo, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
                if okInfo and info and info.itemID then
                    if Items.Remember(info.itemID) then found = found + 1 end
                end
            end
        end
    end
    return found
end
Items.ScanBags = ScanBags

--- Everything a merchant is selling. Vendors carry a lot of ordinary goods,
--- so this is the single richest source outside the auction house.
local function ScanMerchant()
    if not GetMerchantNumItems then return 0 end
    local okCount, count = pcall(GetMerchantNumItems)
    if not okCount or not count then return 0 end
    local found = 0
    for i = 1, count do
        local okLink, link = pcall(GetMerchantItemLink, i)
        if okLink and link then
            local id = tonumber(link:match("item:(%d+)"))
            local name = link:match("%[(.-)%]")
            if id and Items.Remember(id, name) then found = found + 1 end
        end
    end
    return found
end

--- Any item link that passes through chat.
local function ScanText(text)
    if type(text) ~= "string" then return 0 end
    local found = 0
    for id, name in text:gmatch("item:(%d+).-%[(.-)%]") do
        if Items.Remember(tonumber(id), name) then found = found + 1 end
    end
    return found
end
Items.ScanText = ScanText

--- Start listening. Called once at login.
function Items.Start()
    local watcher = CreateFrame("Frame")
    watcher:RegisterEvent("PLAYER_LOGIN")
    watcher:RegisterEvent("BAG_UPDATE_DELAYED")
    watcher:RegisterEvent("MERCHANT_SHOW")
    watcher:RegisterEvent("LOOT_OPENED")
    watcher:RegisterEvent("GET_ITEM_INFO_RECEIVED")
    watcher:RegisterEvent("CHAT_MSG_LOOT")
    watcher:RegisterEvent("BANKFRAME_OPENED")
    watcher:RegisterEvent("TRADE_SHOW")

    watcher:SetScript("OnEvent", function(_, event, a1, a2)
        if event == "GET_ITEM_INFO_RECEIVED" then
            -- An id we asked about has arrived; a1 is the item id.
            if a1 then Items.Remember(a1) end

        elseif event == "MERCHANT_SHOW" then
            ScanMerchant()

        elseif event == "CHAT_MSG_LOOT" then
            ScanText(a1)

        elseif event == "LOOT_OPENED" then
            local slots = GetNumLootItems and GetNumLootItems() or 0
            for slot = 1, slots do
                local link = GetLootSlotLink and GetLootSlotLink(slot)
                if link then ScanText(link) end
            end

        else
            -- Bags, bank, trade: all read the same way.
            ScanBags()
        end
    end)

    ScanBags()

    -- Fill in the shipped list quietly in the background. Guarded because
    -- every other client API in this addon is: a private-server core is
    -- free to omit C_Timer, and losing cached item names is a small cost
    -- next to erroring out of the whole login path.
    if C_Timer and type(C_Timer.After) == "function" then
        C_Timer.After(5, function() if Items.Warm then Items.Warm() end end)
    end
end

--- Walk the shipped id list, asking the client for any name we do not have.
--- Spread over time on purpose: asking for five thousand items at once makes
--- the client stutter, and there is no hurry - the names are wanted when the
--- player opens the Needs box, not at the loading screen.
local warming
function Items.Warm()
    if warming then return end
    local seed = PN.ItemSeed
    if type(seed) ~= "table" or #seed == 0 then return end
    if not (C_Item and C_Item.RequestLoadItemDataByID) then return end
    -- Warm() is entirely a timed walk; with no ticker there is nothing it
    -- can usefully do, and indexing C_Timer below would error.
    if not (C_Timer and type(C_Timer.NewTicker) == "function") then return end

    warming = true
    local i = 1
    local PER_TICK = 25

    local ticker
    ticker = C_Timer.NewTicker(0.5, function()
        local index = DB()
        local asked = 0
        while i <= #seed and asked < PER_TICK do
            local id = seed[i]
            if not index[id] then
                -- Remember tries the cache first and only asks the server
                -- when it has to, so a warm cache costs nothing here.
                Items.Remember(id)
                asked = asked + 1
            end
            i = i + 1
        end
        if i > #seed then
            warming = false
            if ticker then ticker:Cancel() end
        end
    end)
end

--- What the index holds. /gate items
function Items.Report()
    PN.Print(string.format("item index: %d name(s) remembered.", Items.Count()))
    PN.Print("   It grows as you see items: bags, vendors, loot and links in chat.")
end

return Items
