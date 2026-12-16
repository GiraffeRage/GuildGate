-- GuildGate - right-click menu
--
-- Adds a "Player Note" line, and a tag submenu, to the menu that opens when a
-- player is right-clicked: a unit frame, a nameplate, a chat name or the guild
-- and party rosters.
--
-- Menu.ModifyMenu is the modern path and is what this client uses. The
-- callback is (owner, rootDescription, contextData); the player is resolved
-- from contextData the same way the rest of the UI resolves it: a unit first,
-- then a name from chat or a roster, then a GUID.

local ADDON_NAME, PN = ...

-- Muted purple for the one menu entry that arms an alert, so it reads
-- apart from the gold of every other row. Desaturated on purpose: a
-- vivid purple competes with the class colours and WoW's own quality
-- colours, where bright purple already means epic.
local TRACK_COLOR = "|cffb48ec7"

PN.Menu = PN.Menu or {}
local Menu_ = PN.Menu

-- The friendly-player menus. ENEMY_PLAYER is handled separately because the
-- tags that may go on it differ.
local FRIENDLY_TAGS = {
    "SELF", "PLAYER", "PARTY", "RAID_PLAYER", "RAID",
    "FRIEND", "COMMUNITIES_GUILD_MEMBER", "GUILD",
}

local function Settings()
    return PN.Settings.Get()
end

local function Text(value)
    if type(value) ~= "string" or value == "" then return nil end
    return value
end

--- Who was right-clicked? Returns name, realm, hostile, unit.
local function ResolvePlayer(ctx)
    if type(ctx) ~= "table" then return nil end

    local unit = Text(ctx.unit)
    if unit then
        -- Guard every unit call: a secret value or a missing unit must not error.
        local okPlayer, isPlayer = pcall(UnitIsPlayer, unit)
        if not okPlayer or not isPlayer then return nil end
        local name = PN.Data.UnitFullName(unit)
        local okName, realm = name ~= nil, nil
        if not okName or not Text(name) then return nil end
        local hostile = false
        local okHostile, canAttack = pcall(UnitCanAttack, "player", unit)
        if okHostile and canAttack then hostile = true end
        return name, realm, hostile, unit
    end

    local name = Text(ctx.chatTarget) or Text(ctx.name)
    if name then
        -- A name from chat carries no faction, so treat it as friendly: the
        -- enemy menu reaches us through the enemy menu tag instead.
        -- Hand the whole string on: a name can contain a hyphen, and only
        -- Data.Key can tell a realm suffix from part of the name.
        local bare, realm = name, nil
        if PN.Data and PN.Data.Key then
            local _, cleanName, cleanRealm = PN.Data.Key(name)
            if cleanName then bare, realm = cleanName, cleanRealm end
        end
        return bare, realm, false, nil
    end

    local guid = Text(ctx.guid)
    if guid and GetPlayerInfoByGUID then
        local ok, _, _, _, _, _, gname, grealm = pcall(GetPlayerInfoByGUID, guid)
        if ok and Text(gname) then return gname, Text(grealm), false, nil end
    end
    return nil
end

--- Is this me? Writing notes on yourself is the Services tab instead.
local function IsMe(name, realm, unit)
    -- UnitIsUnit first, and it settles it. UnitName("player") returns the
    -- FIRST NAME ONLY on this client, so for a character called "Needle
    -- Work" the unit path resolved "Needle" and compared it against the
    -- stored "Needle Work": never equal, so your own portrait got the
    -- full stranger menu -- Player Note, Tags and the alert row, none of
    -- which mean anything about yourself.
    if unit then
        local ok, same = pcall(UnitIsUnit, unit, "player")
        if ok and same then return true end
    end

    -- No unit (a name from chat, or a GUID): fall back to comparing keys.
    local myName = PN.MyFullName and PN.MyFullName() or UnitName("player")
    if not myName then return false end
    local mine = PN.Data and PN.Data.Key and PN.Data.Key(myName)
    local theirs = PN.Data and PN.Data.Key and PN.Data.Key(name, realm)
    if mine and theirs and mine == theirs then return true end
    if name == myName then return true end

    -- Last resort: the first name the client gave us. This is what the
    -- unit path produces for a two-word name, so a stale or unitless
    -- context still recognises us.
    local firstName = UnitName and UnitName("player")
    if firstName and name == firstName then return true end
    return false
end

-- ---------------------------------------------------------------------------
-- Menu construction
-- ---------------------------------------------------------------------------

local function AddTagSubmenu(root, name, realm, hostile)
    local tagMenu = root:CreateButton("Tags")

    local applied = PN.Data.TagList(name, realm)
    local current = {}
    for _, tagName in ipairs(applied) do
        current[tagName] = true
    end

    -- Preset tags, grouped: Professions, Positive, Negative, Enemy, Guild.
    for _, group in ipairs(PN.Tags.AvailableByCategory(hostile)) do
        local catMenu = tagMenu:CreateButton(group.cat)
        for _, tag in ipairs(group.tags) do
            local label = PN.Tags.Decorate(tag.name, 14)
            if current[tag.name] then
                label = label .. " |cff00ff00*|r"
            end
            catMenu:CreateButton(label, function()
                if current[tag.name] then
                    PN.Data.RemoveTag(name, realm, tag.name)
                else
                    local ok, reason = PN.Data.AddTag(name, realm, tag.name, hostile)
                    if not ok then
                        PN.Print(reason)
                        return
                    end
                    if PN.Sync then PN.Sync.BroadcastTag(name, realm, tag.name) end
                end
                if PN.Plate then PN.Plate.Update() end
            end)
        end
    end

    -- Guild tags that exist but need rank the player does not have: shown
    -- greyed rather than hidden, so it is clear they exist and why.
    if not PN.Tags.IsOfficer() then
        local blocked = {}
        for _, tag in ipairs(PN.Tags.PRESETS) do
            if tag.officer then blocked[#blocked + 1] = tag.name end
        end
        if #blocked > 0 then
            local note = tagMenu:CreateButton("|cff808080Guild tags (officers only)|r", function() end)
            if note and note.SetEnabled then pcall(note.SetEnabled, note, false) end
        end
    end

    tagMenu:CreateDivider()
    tagMenu:CreateButton("Add your own tag...", function()
        PN.Window.OpenForPlayer(name, realm, hostile, "customTag")
    end)

    -- Taking a tag off, when there is one.
    local existing = PN.Data.TagList(name, realm)
    if #existing > 0 then
        local removeMenu = tagMenu:CreateButton("Remove a tag")
        for _, tagName in ipairs(existing) do
            removeMenu:CreateButton(PN.Tags.Decorate(tagName, 14), function()
                PN.Data.RemoveTag(name, realm, tagName)
                if PN.Plate then PN.Plate.Update() end
            end)
        end
    end
end

local function BuildMenu(root, ctx, hostile)
    local cfg = Settings()
    if cfg.enabled == false or cfg.showMenuEntry == false then return end
    if type(root) ~= "table" or not root.CreateButton then return end

    local name, realm, resolvedHostile, unit = ResolvePlayer(ctx)
    if not name then return end
    -- The menu tag is the authority on faction; the unit check is the fallback.
    if hostile ~= nil then resolvedHostile = hostile end

    -- Remember what we can see about them while the menu is open. A
    -- right-click in chat or the roster carries no unit token, so fall back
    -- to looking for one that happens to refer to the same player.
    if not unit and PN.Portrait and PN.Portrait.FindUnit then
        unit = PN.Portrait.FindUnit(name, realm)
    end
    if unit then
        -- Portrait.ReadUnit gives race, raceFile, sex, class and classFile.
        local info = PN.Portrait.ReadUnit(unit) or {}
        local ok, level = pcall(UnitLevel, unit); if ok then info.level = level end
        local okG, guild = pcall(GetGuildInfo, unit); if okG then info.guild = guild end
        info.zone = GetRealZoneText and GetRealZoneText() or nil
        info.faction = resolvedHostile and "hostile" or "friendly"
        PN.Data.RecordSighting(name, realm, info)
    end

    root:CreateDivider()

    -- A heading, so it is obvious which addon owns the lines below it. The
    -- menu is shared with the game and other addons, and "Player Note" and
    -- "Tags" on their own gave no clue where they came from.
    local function Header(root)
        if root.CreateTitle then
            root:CreateTitle("|cffffd100GuildGate|r")
        else
            -- No CreateTitle on this client: an inert button still puts the
            -- heading on its own line.
            root:CreateButton("|cffffd100GuildGate|r", function() end)
        end
    end
    Header(root)


    -- Your own portrait opens the Services tab instead of a note on yourself.
    if IsMe(name, realm, unit) then
        root:CreateButton("|cff66ccffMy Services and Needs|r", function()
            PN.Window.OpenServices()
        end)
        return
    end

    local note = PN.Data.GetNote(name, realm)
    local label = "Player Note"
    if note and note ~= "" then label = label .. " |cff00ff00*|r" end

    root:CreateButton(label, function()
        PN.Window.OpenForPlayer(name, realm, resolvedHostile)
    end)

    AddTagSubmenu(root, name, realm, resolvedHostile)

    -- Alert me on sight, below Tags. The Track tag is what actually
    -- drives the alert, so this is a one-click way to add or remove that
    -- tag; the Tags submenu above shows the same tag. Muted purple rather
    -- than the gold every other row uses, so the one entry that arms an
    -- alert does not read as just another menu item.
    if PN.Tracking then
        local tracked = PN.Tracking.Is(name, realm)
        local trackLabel = tracked
            and (TRACK_COLOR .. "Stop alerting me on sight|r")
            or  (TRACK_COLOR .. "Alert me on sight of this player|r")
        root:CreateButton(trackLabel, function()
            PN.Tracking.Toggle(name, realm, resolvedHostile)
            if PN.Tracking.Is(name, realm) then
                PN.Print(string.format(
                    "now alerting you when %s is seen.", name))
            else
                PN.Print(string.format("no longer alerting you about %s.", name))
            end
        end)
    end


    -- The tags this player has, listed on the root menu directly under the
    -- Tags row, so they are readable without opening the submenu. A title is
    -- not clickable, which suits a read-out: the Tags submenu above is what
    -- acts on them.
    if cfg.showTagsInMenu then
        local applied = PN.Data.TagList(name, realm)
        local limit = math.min(#applied, 5)
        for i = 1, limit do
            local decorated = PN.Tags.Decorate(applied[i], 12)
            if root.CreateTitle then
                root:CreateTitle(decorated)
            else
                -- No CreateTitle on this client: a button that does nothing
                -- still puts the tag on its own line.
                root:CreateButton(decorated, function() end)
            end
        end
        if #applied > limit then
            local more = string.format("|cff808080+%d more|r", #applied - limit)
            if root.CreateTitle then
                root:CreateTitle(more)
            else
                root:CreateButton(more, function() end)
            end
        end
    end
end

-- ---------------------------------------------------------------------------
-- Registration
-- ---------------------------------------------------------------------------

function Menu_.Register()
    if not (Menu and Menu.ModifyMenu) then
        PN.Print("this client has no Menu.ModifyMenu, so right-click entries are off.")
        return false
    end

    -- pcall each: a menu tag this client lacks must not stop the others.
    pcall(Menu.ModifyMenu, "MENU_UNIT_ENEMY_PLAYER", function(owner, root, ctx)
        BuildMenu(root, ctx, true)
    end)
    for _, which in ipairs(FRIENDLY_TAGS) do
        pcall(Menu.ModifyMenu, "MENU_UNIT_" .. which, function(owner, root, ctx)
            BuildMenu(root, ctx, false)
        end)
    end
    return true
end

--- Build the menu into a stand-in root. Tests only, so the item labels
--- can be read without a live dropdown.
function Menu_.__Build(root, name, realm, hostile)
    return BuildMenu(root, { name = name, realm = realm }, hostile)
end

--- Build the menu from a raw context, the way the game actually calls
--- us: {unit = "player"}, {unit = "target"}, {chatTarget = "..."} and so
--- on. __Build above only ever exercised the NAME path, which is why a
--- bug that only appears on the UNIT path went unseen.
function Menu_.__BuildCtx(root, ctx, hostile)
    return BuildMenu(root, ctx, hostile)
end

return Menu_
