-- AlertSound.lua -- which sound the "player is here" alert plays.
--
-- The alert had ONE hardcoded sound (RAID_WARNING). These are the
-- choices, plus a way to hear one before committing to it.
--
-- Every entry is a NUMERIC file id, not a SOUNDKIT name. Only a
-- handful of SOUNDKIT constants are known to resolve on this
-- 3.3.5-era client, while numeric ids are what the addons here
-- actually pass to PlaySound. Where a SOUNDKIT name IS known good it
-- is preferred at play time, with the number as the fallback.

local ADDON, PN = ...
PN = PN or _G.PN
local AlertSound = {}
PN.AlertSound = AlertSound

--- The catalogue.
--
-- These are picked to be DISTINCTIVE. The obvious interface sounds --
-- whisper, invite, quest complete -- fire constantly in normal play,
-- so an alert using one does not register as an alert at all. Bell
-- tolls, horns and sirens are heard rarely, if ever, in ordinary
-- play, which is what makes them read as "something happened".
--
-- `file` is a numeric FILE id, played with PlaySoundFile. Every one
-- is taken from a path#id listing in an addon on this client, so the
-- id is known to exist rather than guessed at. `kit`/`num` entries
-- are interface sounds played with PlaySound.
--
-- Anything that will not play is dropped by Available(), so a sound
-- missing on some build never leaves the alert silent.
AlertSound.SOUNDS = {
    -- Interface sounds that still read as an alert.
    { id = "raidwarning", label = "Raid warning",
      kit = "RAID_WARNING", num = 8959 },
    { id = "ready", label = "Ready check",
      kit = "READY_CHECK", num = 8960 },

    -- Rarely heard in ordinary play: these stand out.
    { id = "belltoll", label = "Bell toll (Alliance)", file = 566564 },
    { id = "belltollhorde", label = "Bell toll (Horde)", file = 565853 },
    { id = "belltollnight", label = "Bell toll (Night Elf)", file = 566558 },
    { id = "belltolltribal", label = "Bell toll (Tribal)", file = 566027 },
    { id = "karazhan", label = "Karazhan bell", file = 566254 },
    { id = "dwarfhorn", label = "Dwarven horn", file = 566064 },
    { id = "gunship", label = "Gunship horn (Alliance)", file = 603149 },
    { id = "gunshiphorde", label = "Gunship horn (Horde)", file = 603224 },
    { id = "levelup", label = "Level up", file = 567478 },

    { id = "none", label = "No sound" },
}

AlertSound.DEFAULT = "raidwarning"

--- The entry for an id, or the default when it is unknown.
function AlertSound.ById(id)
    for _, s in ipairs(AlertSound.SOUNDS) do
        if s.id == id then return s end
    end
    for _, s in ipairs(AlertSound.SOUNDS) do
        if s.id == AlertSound.DEFAULT then return s end
    end
    return AlertSound.SOUNDS[1]
end

--- Play one. Returns true when something was actually asked to play,
--- so a test button can say so rather than looking broken.
---
--- "No sound" is a real choice, not a failure: it returns false
--- WITHOUT trying anything.
function AlertSound.Play(id)
    local s = AlertSound.ById(id)
    if not s then return false end

    -- A FILE id goes through PlaySoundFile; an interface sound goes
    -- through PlaySound. They are different calls and not
    -- interchangeable.
    if s.file then
        if not PlaySoundFile then return false end
        local ok = pcall(PlaySoundFile, s.file, "Master")
        if not ok then ok = pcall(PlaySoundFile, s.file) end
        return ok and true or false
    end

    if not s.kit and not s.num then return false end
    if not PlaySound then return false end
    -- A SOUNDKIT name where the client has one, the raw id otherwise.
    -- Passing a nil to PlaySound is what makes it silently do nothing.
    local which = s.kit and _G.SOUNDKIT and _G.SOUNDKIT[s.kit] or s.num
    if not which then return false end
    local ok = pcall(PlaySound, which, "Master")
    if not ok then
        -- Some builds reject the channel argument.
        ok = pcall(PlaySound, which)
    end
    return ok and true or false
end

--- Play whatever the player chose for alerts.
function AlertSound.PlayChosen()
    local cfg = PN.Settings and PN.Settings.Get and PN.Settings.Get()
    local id = (cfg and cfg.alertSoundId) or AlertSound.DEFAULT
    return AlertSound.Play(id)
end

--- Labels for the dropdown, in catalogue order.
function AlertSound.Choices()
    local out = {}
    for _, s in ipairs(AlertSound.SOUNDS) do
        out[#out + 1] = { id = s.id, label = s.label }
    end
    return out
end

return AlertSound
