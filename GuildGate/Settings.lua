-- GuildGate - saved settings
--
-- One account-wide table. Defaults are merged in on every load so a setting
-- added in a later version appears without disturbing what the player chose.

local ADDON_NAME, PN = ...

PN.Settings = PN.Settings or {}
local Settings = PN.Settings

local DEFAULTS = {
    enabled = true,

    -- Right-click menu
    showMenuEntry = true,
    showTagsInMenu = true,         -- tags beside the Player Note line

    -- Nameplate / target display
    --
    -- The offsets are NOT 0,0. Centred under the target frame the
    -- chips sat beneath the health and power bars, where the frame's
    -- own art crowds them; out to the left and a little lower they
    -- stand clear, so a new player need not move them to read them.
    showOnNameplate = true,
    nameplateOffsetX = -50,        -- left of the portrait, clear of the frame
    nameplateOffsetY = -16,        -- below it, not overlapping the health bars
    nameplateScale = 1.0,
    nameplateMaxTags = 3,

    -- Alerts
    alertFriendly = false,
    alertEnemy = false,
    showNearbyEnemies = true,
    nearbyLocalChat = false,
    alertTargeted = true,
    alertStealth = true,
    alertStealthTargetOnly = false,
    alertCastTargeted = false,
    alertCastSoundId = "none",
    alertPerSpell = false,
    alertCastDelay = 10,
    alertLateStealth = false,
    alertPossibleStealth = false,
    alertStealthOnSight = true,
    alertDebuff = false,
    alertPet = false,
    alertArrival = false,
    alertCrowd = false,
    crowdThreshold = 3,
    alertOutnumbered = false,
    shareSightings = false,
    receiveSightings = false,
    alertReport = false,
    alertExtraSoundId = "none",
    alertThreatTrackedOnly = false,
    alertTargetSoundId = "none",
    alertStealthSoundId = "none",
    alertFriendlyTags = {},        -- list of tag names to alert on
    alertEnemyTags = {},
    alertSound = true,
    alertSoundId = "raidwarning",  -- which one; see AlertSound.SOUNDS
    alertThrottle = 60,            -- shared default for non-stealth repeat windows
    alertStealthThrottle = 10,     -- per enemy and stealth ability
    alertSeconds = 5,              -- how long the alert stays before fading

    -- Quiet where the alert would only be noise. Both ON by default:
    -- inside an instance everyone around you is already on your
    -- screen, and a popup over the fight helps nobody.
    alertMuteInstance = true,      -- dungeons and raids
    alertMuteBattleground = true,  -- battlegrounds and arenas

    -- Where the player dragged the alert to: alertPoint / alertX /
    -- alertY. They are deliberately NOT listed here -- a nil value is
    -- not a key, so pairs() over these defaults would skip them
    -- anyway, and their absence is what means "never moved it".

    -- Who may do what, as guild RANK INDEXES (0 = guild master, larger is
    -- more junior; 99 = nobody, which turns the feature off). Indexes, not
    -- names, because a guild can rename its ranks at any time.
    --
    -- 4 is the fifth rung down, which on an untouched guild ladder is the
    -- most junior rank. Guilds with fewer ranks simply never match it, and
    -- an officer can set each of these to whatever their guild actually uses.
    rankService = 4,               -- may list a service
    rankNeed = 4,                  -- may post a need
    rankPropose = 3,               -- may propose a calendar event
    rankTagsShown = 4,             -- whose tags show in "Players we know"
    guildOnlyNotes = true,         -- "Players we know" lists guildmates only
    searchGuildOnly = true,        -- player search lists guildmates only
    trackMarker = true,            -- eye over the portrait of a tracked player
    -- Where that marker sits and how big it is. The tags under the
    -- nameplate have had offsets and a size since 2.0; the marker had
    -- none, so a portrait covered by another addon could not be
    -- worked around.
    --
    -- These are NOT 0,0. Centred on the portrait's top the badge sat
    -- over the model's head; out here by the level ring it reads
    -- cleanly, so a new player need not move it before it looks right.
    -- The one-click enemy button shares these numbers -- the two are
    -- never shown at once -- so it lands in the same place.
    trackMarkerOffsetX = 83,       -- clear of the portrait, by the level ring
    trackMarkerOffsetY = 4,        -- level with the portrait's top
    trackMarkerScale = 1.0,        -- marker size, 1.0 being the old 22px
    -- The one-click "add this enemy" button, in the marker's place on
    -- an enemy we do not track yet.
    shitListButton = true,
    minimapIcon = {},              -- LibDBIcon's own position and hidden flag
    searchTrackedOnly = false,     -- player search lists only tracked players
    guildOnlyTracked = false,      -- "Players we know" lists only tracked players
    showGameCalendar = false,      -- fold Blizzard's own events into ours


    -- Guild sync
    guildWindowTab = true,   -- our tab on the guild window
    guildSync = true,              -- share my tags with the guild
    guildSyncReceive = true,       -- let guild tags update my view
    autoGrudgekeeper = true,      -- automatic, local, read-only imports
    importGrudgekeeper = false,  -- optional outbound integration

    -- Notes window geometry (remembered between sessions)
    windowX = nil,
    windowY = nil,
    windowPoint = "CENTER",
    windowWidth = 520,
    windowHeight = 420,

    -- Search window geometry
    searchX = nil,
    searchY = nil,
    searchPoint = "CENTER",

    -- Minimap button
    minimapShow = true,
    minimapAngle = 220,

    -- Services
    servicesSync = true,
    needsSync = true,
}

Settings.DEFAULTS = DEFAULTS

local function DeepCopy(value)
    if type(value) ~= "table" then return value end
    local out = {}
    for k, v in pairs(value) do out[k] = DeepCopy(v) end
    return out
end

PN.DeepCopy = DeepCopy

-- Fill in anything missing without overwriting what the player set.
local function ApplyDefaults(target, defaults)
    for key, value in pairs(defaults) do
        if target[key] == nil then
            target[key] = DeepCopy(value)
        elseif type(value) == "table" and type(target[key]) == "table" then
            ApplyDefaults(target[key], value)
        end
    end
end

function Settings.StealthDelay(value)
    local seconds = tonumber(value) or DEFAULTS.alertStealthThrottle
    return math.max(3, math.min(60, math.floor(seconds + 0.5)))
end

function Settings.Get()
    GuildGateDB = GuildGateDB or {}
    GuildGateDB.settings = GuildGateDB.settings or {}
    ApplyDefaults(GuildGateDB.settings, DEFAULTS)
    return GuildGateDB.settings
end

function Settings.ResetToDefaults()
    GuildGateDB = GuildGateDB or {}
    GuildGateDB.settings = DeepCopy(DEFAULTS)
    if PN.Window and PN.Window.ApplySettings then PN.Window.ApplySettings() end
    if PN.Plate and PN.Plate.Update then PN.Plate.Update() end
end


--- This player's name as the rest of the guild sees it: "First Last".
---
--- UnitName("player") returns the FIRST name only on this client, while the
--- addon channel stamps a sender with the whole thing. Comparing one against
--- the other silently failed, so our own broadcast came back looking like a
--- stranger's and every service we listed appeared twice - once under the
--- short name, once under the full one.
---
--- Asks each source in turn and takes the first that gives two words, since
--- a one-word answer is the truncation we are trying to avoid.
function PN.MyFullName()
    local candidates = {}

    if GetUnitName then
        local ok, n = pcall(GetUnitName, "player")
        if ok then candidates[#candidates + 1] = n end
    end
    if UnitFullName then
        local ok, n, realm = pcall(UnitFullName, "player")
        if ok and type(n) == "string" then
            -- A realm suffix is never part of the name here.
            candidates[#candidates + 1] = n
            if type(realm) == "string" and realm ~= "" then
                candidates[#candidates + 1] = n
            end
        end
    end
    if UnitName then
        local ok, n, surname = pcall(UnitName, "player")
        if ok and type(n)=="string" then
            if not n:find("[%s%-]") and type(surname)=="string" and surname:match("^[^%s%-]+$") then
                n=n.." "..surname
            end
            candidates[#candidates + 1] = n
        end
    end

    local fallback
    for _, n in ipairs(candidates) do
        if type(n) == "string" and n ~= "" then
            -- Strip a realm the client may have appended after a hyphen only
            -- when what follows looks like a realm and not a surname: on this
            -- client "First-Last" IS the name.
            local clean = n:gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
            fallback = fallback or clean
            if clean:match("^%S+%s+%S+") then return clean end
        end
    end
    return fallback or "me"
end

return Settings
