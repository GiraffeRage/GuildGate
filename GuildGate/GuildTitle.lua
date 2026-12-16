-- GuildGate - the guild tab's title
--
-- The heading reads "The Gate of <guild>", with an optional "the"
-- before the guild name: "The Gate of the Eternal Dream" reads
-- correctly, while "The Gate of the Blackrock Raiders" may not suit
-- every guild. Only an officer can set it, and the choice travels to the
-- rest of the guild so everyone sees the same heading.
--
-- The setting lives in the GUILD store, not in the player's settings: it
-- describes the guild, not a preference of the person reading it.

local ADDON_NAME, PN = ...

local GuildTitle = {}
PN.GuildTitle = GuildTitle

local function Store()
    if type(GuildGateDB) ~= "table" then GuildGateDB = {} end
    if type(GuildGateDB.guildTitle) ~= "table" then
        GuildGateDB.guildTitle = {}
    end
    return GuildGateDB.guildTitle
end

--- The guild's name, or nil when we are not in one.
function GuildTitle.GuildName()
    local ok, name = pcall(GetGuildInfo, "player")
    if ok and type(name) == "string" and name ~= "" then return name end
    return nil
end

--- The faces an officer may pick for the guild tab heading.
---
--- Only fonts the 3.3.5 client ships itself: an addon-supplied TTF
--- would have to be distributed with GuildGate and would be missing
--- for anyone who installed an older copy. Each entry is probed
--- before it is offered, so a client without one simply does not
--- list it.
---
--- `id` is what travels over Sync -- short, and stable even if the
--- label is reworded later.
-- The heading's typefaces.
--
-- The client itself has only FOUR distinct Latin faces. Its other
-- fonts (ARKai_T, ARKai_C, blei00d, K_Pagetext, 2002) are CJK fonts
-- whose Latin glyphs are near-identical plain forms -- offering them
-- gave nine entries that mostly looked the same.
--
-- The rest are bundled in Media/Fonts under the SIL Open Font
-- License, which permits redistribution; each licence file sits
-- beside its font. They are COPIES, so GuildGate does not depend on
-- the addon they came from being installed.
--
-- Every font another addon here bundles is a sans-serif, so there is
-- no serif or decorative face to add beyond the client's own.
local MEDIA = "Interface\\AddOns\\GuildGate\\Media\\Fonts\\"

GuildTitle.FONTS = {
    -- The client's own, and genuinely distinct from each other.
    { id = "morpheus", label = "Storybook",
      paths = { "Fonts\\MORPHEUS.TTF", "Fonts\\MORPHEUS_CYR.TTF" },
      size = 26 },
    { id = "friz", label = "Standard",
      paths = { "Fonts\\FRIZQT__.TTF" }, size = 24 },
    { id = "skurri", label = "Angular",
      paths = { "Fonts\\SKURRI.TTF", "Fonts\\SKURRI_CYR.TTF" },
      size = 26 },
    { id = "arial", label = "Narrow",
      paths = { "Fonts\\ARIALN.TTF" }, size = 24 },

    -- Bundled, open licence. Different widths and weights.
    { id = "condensed", label = "Condensed",
      paths = { MEDIA .. "BarlowSemiCondensed-Medium.ttf" }, size = 26 },
    { id = "modern", label = "Modern",
      paths = { MEDIA .. "FiraSans-Medium.ttf" }, size = 24 },
    { id = "bold", label = "Bold",
      paths = { MEDIA .. "OpenSans-Bold.ttf" }, size = 23 },
    { id = "tall", label = "Tall",
      paths = { MEDIA .. "PTSansNarrow-Bold.ttf" }, size = 26 },
}


--- The default face: the one the heading has always used.
GuildTitle.DEFAULT_FONT = "morpheus"

--- The entry for an id, or the default entry.
function GuildTitle.FontById(id)
    for _, f in ipairs(GuildTitle.FONTS) do
        if f.id == id then return f end
    end
    for _, f in ipairs(GuildTitle.FONTS) do
        if f.id == GuildTitle.DEFAULT_FONT then return f end
    end
    return GuildTitle.FONTS[1]
end

--- Which face the guild uses. Defaults to the original.
function GuildTitle.Font()
    local id = Store().font
    if type(id) ~= "string" or id == "" then
        return GuildTitle.DEFAULT_FONT
    end
    return id
end

--- Apply the guild face to a font string.
---
--- Probes each path and keeps the first that takes, exactly as the
--- heading did inline before: a client missing a face must not end up
--- with an unstyled or invisible title. Returns the id actually used,
--- which may not be the one asked for.
function GuildTitle.ApplyFont(fs, id)
    if not fs or not fs.SetFont then return nil end
    local entry = GuildTitle.FontById(id or GuildTitle.Font())
    for _, path in ipairs(entry.paths or {}) do
        if pcall(fs.SetFont, fs, path, entry.size or 26, "") then
            if fs:GetFont() then return entry.id end
        end
    end
    -- The chosen face is missing. Try the default before giving up.
    if entry.id ~= GuildTitle.DEFAULT_FONT then
        local fallback = GuildTitle.FontById(GuildTitle.DEFAULT_FONT)
        for _, path in ipairs(fallback.paths or {}) do
            if pcall(fs.SetFont, fs, path, fallback.size or 26, "") then
                if fs:GetFont() then return fallback.id end
            end
        end
    end
    -- No font file we know: the biggest object there is, so the title
    -- is still larger than the body text.
    local obj = _G.GameFontNormalHuge or _G.GameFontNormalLarge
    if obj and fs.SetFontObject then pcall(fs.SetFontObject, fs, obj) end
    return nil
end

--- Which faces this client can actually draw.
---
--- Probed on a throwaway font string, so a face missing from the
--- client is never offered in the menu.
--- Which licence file covers a bundled font. The SIL OFL allows
--- redistribution only while the licence travels with the font, so
--- this is the record that each one does.
GuildTitle.FONT_LICENCES = {
    BarlowSemiCondensed = "BarlowSemiCondensed-OFL.txt",
    FiraSans            = "FiraSans-OFL.txt",
    OpenSans            = "OpenSans-OFL.txt",
    PTSansNarrow        = "PTSans-OFL.txt",
}

function GuildTitle.__LicenceFor(stem)
    return GuildTitle.FONT_LICENCES[stem]
end

function GuildTitle.AvailableFonts()
    local out = {}
    local probe = UIParent and UIParent.CreateFontString
        and UIParent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    for _, f in ipairs(GuildTitle.FONTS) do
        local ok = false
        if probe then
            for _, path in ipairs(f.paths or {}) do
                if pcall(probe.SetFont, probe, path, f.size or 26, "") then
                    if probe:GetFont() then ok = true break end
                end
            end
        else
            ok = true
        end
        if ok then out[#out + 1] = f end
    end
    if #out == 0 then out[1] = GuildTitle.FONTS[1] end
    return out
end

--- Should "the" precede the guild name? Defaults to false.
function GuildTitle.UsesThe()
    return Store().usesThe and true or false
end

--- Set it, and tell the guild. Officers only; returns false otherwise.
function GuildTitle.SetUsesThe(value)
    if not (PN.Ranks and PN.Ranks.IsOfficer()) then return false end
    local store = Store()
    store.usesThe = value and true or false
    store.setBy = (PN.MyFullName and PN.MyFullName()) or "an officer"
    store.ts = time()
    GuildTitle.Broadcast()
    GuildTitle.Refresh()
    return true
end

--- Set the heading face, and tell the guild. Officers only.
function GuildTitle.SetFont(id)
    if not (PN.Ranks and PN.Ranks.IsOfficer()) then return false end
    local entry = GuildTitle.FontById(id)
    local store = Store()
    store.font = entry.id
    store.setBy = (PN.MyFullName and PN.MyFullName()) or "an officer"
    store.ts = time()
    GuildTitle.Broadcast()
    GuildTitle.Refresh()
    return true
end

--- Send the setting to the guild.
function GuildTitle.Broadcast()
    if not (PN.Sync and PN.Sync.Send) then return end
    local store = Store()
    -- "<the>|<font>". A 3.7.0 client sends a bare "1" or "0" and reads
    -- only the first character, so both directions stay compatible.
    pcall(PN.Sync.Send, "G", (store.usesThe and "1" or "0")
        .. "|" .. tostring(store.font or GuildTitle.DEFAULT_FONT))
end

--- An officer somewhere set it. See the note on kind "G" in Sync.lua for
--- why this is accepted without a rank check.
function GuildTitle.OnReceive(sender, body)
    if type(body) ~= "string" then return end
    local store = Store()
    local wanted = (body:sub(1, 1) == "1")
    -- The face is optional: a 3.7.0 client sends no "|" part at all,
    -- and must not be taken to mean "reset to the default".
    local font = body:match("|(.+)$")
    local changed = false
    if store.usesThe ~= wanted then
        store.usesThe = wanted
        changed = true
    end
    if font and font ~= "" then
        local entry = GuildTitle.FontById(font)
        -- An id we do not know falls back to the default rather than
        -- being stored, so a newer client cannot leave us with a face
        -- this one can never draw.
        if store.font ~= entry.id then
            store.font = entry.id
            changed = true
        end
    end
    if not changed then return end
    store.setBy = tostring(sender or "an officer")
    store.ts = time()
    GuildTitle.Refresh()
end

--- The heading itself. Falls back to the old wording with no guild, so a
--- player outside a guild still gets a sentence rather than a dangling
--- "The Guild Gate of".
function GuildTitle.Text()
    local guild = GuildTitle.GuildName()
    if not guild then
        return "What the guild offers and needs"
    end
    if GuildTitle.UsesThe() then
        return "The Gate of the " .. guild
    end
    return "The Gate of " .. guild
end

--- Re-draw the heading wherever it is shown.
function GuildTitle.Refresh()
    if PN.GuildTab and PN.GuildTab.RefreshTitle then
        pcall(PN.GuildTab.RefreshTitle)
    end
end

return GuildTitle
