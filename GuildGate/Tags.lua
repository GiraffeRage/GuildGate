-- GuildGate - the tag catalog
--
-- Every preset tag, which players it may be put on, its colour and its icon.
--
-- Icons were taken from Wowhead's own spell data for this client rather than
-- guessed from the tag's name: Herbalism is spell_nature_naturetouchgrow, not
-- trade_herbalism, and Leatherworking is inv_misc_armorkit_17. The Trade_*
-- names were additionally confirmed against addons already installed here.
--
-- scope says where a tag may be used:
--   "friendly" - only on players of your own faction
--   "enemy"    - only on players of the opposing faction
--   "both"     - either (the guild tags, which cross faction on purpose)
--
-- officer = true means only a guild officer or the guild master may set it.

local ADDON_NAME, PN = ...

PN.Tags = PN.Tags or {}
local Tags = PN.Tags

local ICON_PATH = "Interface\\Icons\\"

-- ---------------------------------------------------------------------------
-- Categories, in the order they appear in menus
-- ---------------------------------------------------------------------------

Tags.CATEGORY_ORDER = { "Professions", "Positive", "Negative", "Enemy",
                        "Guild", "Watch" }

--- The tag that drives "alert me on sight". Named once here so the menu,
--- the note window, the search and the alert all agree on the spelling.
Tags.TRACK = "Track"

-- Colours are chosen to read against both the dark menu and a nameplate:
-- green for good, red for bad, amber for caution, blue for professions,
-- purple for guild standing.
local COLOR = {
    profession = { r = 0.40, g = 0.70, b = 1.00 },
    positive   = { r = 0.40, g = 0.85, b = 0.40 },
    negative   = { r = 1.00, g = 0.35, b = 0.35 },
    caution    = { r = 1.00, g = 0.70, b = 0.20 },
    danger     = { r = 1.00, g = 0.20, b = 0.20 },
    guildGood  = { r = 0.70, g = 0.55, b = 1.00 },
    guildBad   = { r = 0.85, g = 0.40, b = 0.75 },
    custom     = { r = 0.80, g = 0.80, b = 0.85 },
}

Tags.COLOR = COLOR

-- ---------------------------------------------------------------------------
-- The preset tags
-- ---------------------------------------------------------------------------

Tags.PRESETS = {
    -- Professions: a reference for "who can make me this?" ------------------
    { name = "Alchemy",        cat = "Professions", scope = "friendly", icon = "trade_alchemy",                color = COLOR.profession },
    { name = "Blacksmithing",  cat = "Professions", scope = "friendly", icon = "trade_blacksmithing",          color = COLOR.profession },
    { name = "Enchanting",     cat = "Professions", scope = "friendly", icon = "trade_engraving",              color = COLOR.profession },
    { name = "Engineering",    cat = "Professions", scope = "friendly", icon = "trade_engineering",            color = COLOR.profession },
    { name = "Herbalism",      cat = "Professions", scope = "friendly", icon = "spell_nature_naturetouchgrow", color = COLOR.profession },
    { name = "Leatherworking", cat = "Professions", scope = "friendly", icon = "inv_misc_armorkit_17",         color = COLOR.profession },
    { name = "Mining",         cat = "Professions", scope = "friendly", icon = "trade_mining",                 color = COLOR.profession },
    { name = "Skinning",       cat = "Professions", scope = "friendly", icon = "inv_misc_pelt_wolf_01",        color = COLOR.profession },
    { name = "Tailoring",      cat = "Professions", scope = "friendly", icon = "trade_tailoring",              color = COLOR.profession },
    { name = "Cooking",        cat = "Professions", scope = "friendly", icon = "inv_misc_food_15",             color = COLOR.profession },
    { name = "First Aid",      cat = "Professions", scope = "friendly", icon = "spell_holy_sealofsacrifice",   color = COLOR.profession },
    { name = "Fishing",        cat = "Professions", scope = "friendly", icon = "trade_fishing",                color = COLOR.profession },
    { name = "Poisons",        cat = "Professions", scope = "friendly", icon = "trade_brewpoison",             color = COLOR.profession },
    { name = "Lockpicking",    cat = "Professions", scope = "friendly", icon = "spell_nature_moonkey",         color = COLOR.profession },

    -- Positive, for your own faction -------------------------------------
    -- Grudgekeeper's kudos list, less Skilled, Kind and Fun to group with:
    -- those are better said in your own words than picked from a list, and
    -- the custom tag box covers them.
    { name = "Helpful",        cat = "Positive", scope = "friendly", icon = "spell_holy_renew",                color = COLOR.positive },
    { name = "Great Healer",   cat = "Positive", scope = "friendly", icon = "spell_holy_flashheal",            color = COLOR.positive },
    { name = "Great Tank",     cat = "Positive", scope = "friendly", icon = "ability_warrior_defensivestance", color = COLOR.positive },
    { name = "Fair Looter",    cat = "Positive", scope = "friendly", icon = "inv_misc_bag_08",                 color = COLOR.positive },
    { name = "Reliable",       cat = "Positive", scope = "friendly", icon = "inv_misc_pocketwatch_01",         color = COLOR.positive },
    { name = "Good Trader",    cat = "Positive", scope = "friendly", icon = "inv_misc_coin_02",                color = COLOR.positive },

    -- Negative, for your own faction --------------------------------------
    { name = "Ninja Looter",   cat = "Negative", scope = "friendly", icon = "ability_stealth",                 color = COLOR.negative },
    { name = "Toxic",          cat = "Negative", scope = "friendly", icon = "spell_nature_nullifypoison",      color = COLOR.negative },
    { name = "Scammer",        cat = "Negative", scope = "friendly", icon = "inv_misc_coin_01",                color = COLOR.negative },
    { name = "Griefer",        cat = "Negative", scope = "friendly", icon = "spell_shadow_possession",         color = COLOR.negative },
    { name = "Leaver",         cat = "Negative", scope = "friendly", icon = "ability_rogue_sprint",            color = COLOR.negative },
    { name = "Ignores Tactics",cat = "Negative", scope = "friendly", icon = "ability_creature_cursed_05",      color = COLOR.negative },

    -- Enemy faction only ---------------------------------------------------
    -- Kill on Sight gets a dagger so it is recognised instantly.
    { name = "Kill on Sight",  cat = "Enemy", scope = "enemy", icon = "inv_weapon_shortblade_15",  color = COLOR.danger },
    { name = "Dangerous",      cat = "Enemy", scope = "enemy", icon = "ability_warrior_rampage",   color = COLOR.danger },
    { name = "Ganker",         cat = "Enemy", scope = "enemy", icon = "ability_rogue_ambush",      color = COLOR.caution },
    { name = "Friendly",       cat = "Enemy", scope = "enemy", icon = "inv_misc_gift_01",          color = COLOR.positive },
    { name = "Avoid",          cat = "Enemy", scope = "enemy", icon = "spell_magic_lesserinvisibilty", color = COLOR.caution },
    { name = "Healer",         cat = "Enemy", scope = "enemy", icon = "spell_holy_flashheal",      color = COLOR.caution },

    -- Guild standing: crosses faction, officers only -----------------------
    { name = "Guild Ally",     cat = "Guild", scope = "both", icon = "inv_bannerpvp_02", color = COLOR.guildGood, officer = true },
    { name = "Guild Enemy",    cat = "Guild", scope = "both", icon = "inv_bannerpvp_01", color = COLOR.guildBad,  officer = true },
    { name = "Guild Friend",   cat = "Guild", scope = "both", icon = "inv_misc_groupneedmore", color = COLOR.guildGood, officer = true },

    -- Track: the tag behind "alert me on sight".
    --
    -- A tag rather than a separate list, because the alert pipeline in
    -- Plate.lua is already tag-driven, and because it then appears in the
    -- tag row, the search and the guild page for free. Scope "both": you
    -- may want warning of a friend or an enemy. Never officer-gated -- it
    -- is a note to yourself.
    { name = "Track",          cat = "Watch", scope = "both", icon = "inv_misc_spyglass_02", color = COLOR.caution },
}

local CUSTOM_ICON = "inv_misc_note_01"
Tags.CUSTOM_ICON = CUSTOM_ICON

-- Index for quick lookup.
local byName = {}
for _, tag in ipairs(Tags.PRESETS) do byName[tag.name] = tag end
Tags.BY_NAME = byName

-- ---------------------------------------------------------------------------
-- Queries
-- ---------------------------------------------------------------------------

function Tags.Get(name)
    return byName[name]
end

function Tags.IsPreset(name)
    return byName[name] ~= nil
end

--- Which column a tag belongs in. Tags the player invented have no preset
--- row, so they group together under "Custom" instead of borrowing someone
--- else's category.
function Tags.CategoryOf(name)
    local preset = byName[name]
    return (preset and preset.cat) or "Custom"
end

--- Texture path for a tag. A tag the player invented gets the note icon.
function Tags.IconPath(name)
    local tag = byName[name]
    return ICON_PATH .. ((tag and tag.icon) or CUSTOM_ICON)
end

--- Colour for a tag, defaulting to the neutral custom colour.
function Tags.Color(name)
    local tag = byName[name]
    return (tag and tag.color) or COLOR.custom
end

--- The game's own colour for a class, as the chat frame and the raid
--- frames use. classFile is the stable token ("ROGUE"), not the
--- localised class name, which is why records store both.
---
--- RAID_CLASS_COLORS is missing on some 3.3.5 builds, so the table below
--- is a fallback with the same values rather than a nil colour.
local CLASS_RGB = {
    DEATHKNIGHT = { 0.77, 0.12, 0.23 },
    DRUID       = { 1.00, 0.49, 0.04 },
    HUNTER      = { 0.67, 0.83, 0.45 },
    MAGE        = { 0.41, 0.80, 0.94 },
    PALADIN     = { 0.96, 0.55, 0.73 },
    PRIEST      = { 1.00, 1.00, 1.00 },
    ROGUE       = { 1.00, 0.96, 0.41 },
    SHAMAN      = { 0.00, 0.44, 0.87 },
    WARLOCK     = { 0.58, 0.51, 0.79 },
    WARRIOR     = { 0.78, 0.61, 0.43 },
    MONK        = { 0.00, 1.00, 0.59 },
    DEMONHUNTER = { 0.64, 0.19, 0.79 },
    EVOKER      = { 0.20, 0.58, 0.50 },
}

--- r, g, b for a class token, or nil when the class is unknown. A nil
--- answer is the signal to leave the text its normal colour rather than
--- guess, so an unrecorded player does not come out a random hue.
function Tags.ClassColor(classFile)
    if type(classFile) ~= "string" or classFile == "" then return nil end
    local token = classFile:upper()
    local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[token]
    if type(c) == "table" and c.r and c.g and c.b then
        return c.r, c.g, c.b
    end
    local fallback = CLASS_RGB[token]
    if fallback then return fallback[1], fallback[2], fallback[3] end
    return nil
end

--- Does this tag need officer rank to set?
function Tags.NeedsOfficer(name)
    local tag = byName[name]
    return tag ~= nil and tag.officer == true
end

--- Am I an officer or the guild master of my current guild?
--- C_GuildInfo.IsGuildOfficer with IsGuildLeader as the fallback; both are
--- pcall-guarded because a client without one must not error.
function Tags.IsOfficer()
    if not IsInGuild or not IsInGuild() then return false end

    -- The guild leader always counts.
    if IsGuildLeader then
        local ok, leader = pcall(IsGuildLeader)
        if ok and leader == true then return true end
    end

    -- C_GuildInfo.IsGuildOfficer is Legion and later. On a 3.3.5 client
    -- it simply does not exist, so this was the ONLY test that could
    -- pass for a non-leader -- and it never did. Anyone who was an
    -- officer but not the guild leader was treated as a regular member,
    -- which is why the officer-only settings never appeared for them.
    local info = C_GuildInfo
    if info and info.IsGuildOfficer then
        local ok, officer = pcall(info.IsGuildOfficer)
        if ok and officer == true then return true end
    end

    -- The 3.3.5 way: the officer-note privilege. On this client it is
    -- what the default UI itself uses to decide whether to show the
    -- officer-note tab, so holding it is what being an officer means.
    local editNote = (info and info.CanEditOfficerNote) or CanEditOfficerNote
    if editNote then
        local ok, canEdit = pcall(editNote)
        if ok and canEdit == true then return true end
    end

    -- Failing that, the guild-control privilege: rank edits, which only
    -- the senior ranks carry.
    if CanGuildControl then
        local ok, canControl = pcall(CanGuildControl)
        if ok and canControl == true then return true end
    end

    return false
end

--- May this tag be put on this player right now?
--- hostile: true for an opposing-faction player.
function Tags.CanApply(name, hostile)
    local tag = byName[name]
    if not tag then return true end           -- a tag the player typed: always
    if tag.officer and not Tags.IsOfficer() then return false end
    if tag.scope == "both" then return true end
    if tag.scope == "enemy" then return hostile == true end
    return hostile ~= true                     -- "friendly"
end

--- The preset tags that may go on this player, grouped in menu order.
--- Returns { { cat = "Professions", tags = { tagTable, ... } }, ... }
function Tags.AvailableByCategory(hostile)
    local buckets, order = {}, {}
    for _, tag in ipairs(Tags.PRESETS) do
        if Tags.CanApply(tag.name, hostile) then
            if not buckets[tag.cat] then
                buckets[tag.cat] = { cat = tag.cat, tags = {} }
                order[#order + 1] = tag.cat
            end
            local bucket = buckets[tag.cat]
            bucket.tags[#bucket.tags + 1] = tag
        end
    end
    local out = {}
    for _, cat in ipairs(Tags.CATEGORY_ORDER) do
        if buckets[cat] then out[#out + 1] = buckets[cat] end
    end
    return out
end

--- A tag with its icon inline, for a menu line or a tooltip.
function Tags.Decorate(name, size)
    size = size or 14
    local color = Tags.Color(name)
    return string.format("|T%s:%d:%d:0:0:64:64:5:59:5:59|t |cff%02x%02x%02x%s|r",
        Tags.IconPath(name), size, size,
        math.floor(color.r * 255), math.floor(color.g * 255), math.floor(color.b * 255),
        name)
end

return Tags
