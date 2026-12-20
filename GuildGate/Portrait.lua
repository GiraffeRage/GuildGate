-- GuildGate - a face for a player
--
-- WHY NOT A REAL PORTRAIT: the game will only draw a player's actual face
-- from a live unit, and nothing reads it back, so a real portrait lasts only
-- as long as you have them targeted. Grudgekeeper's author hit the same wall
-- and wrote it up in UI/Letters.lua. So we show, in order of preference:
--
--   1. their race's icon, when we recorded race and sex
--   2. their class crest
--   3. a plain question mark
--
-- Race and sex are learned when you target or mouse over them, so the face
-- sharpens the more you run into someone.

local ADDON_NAME, PN = ...

PN.Portrait = PN.Portrait or {}
local Portrait = PN.Portrait

local CLASS_ICONS = "Interface\\TargetingFrame\\UI-Classes-Circles"
local FALLBACK = "Interface\\Icons\\inv_misc_questionmark"
-- The round mask the character frame uses; verified present on this client.
local MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"

-- Forever's race atlases are raceicon128-<race>-<sex>. Two the client spells
-- its own way: Scourge is "undead", and Skyborne alone carries a -c60 suffix.
local RACE_ATLAS = { Scourge = "undead" }
local RACE_SUFFIX = { Skyborne = "-c60" }
-- The built-in character creation sheet is also available on clients
-- without the modern atlas. Each row spans eight faces.
local tiles = { Human=0, Dwarf=1, Gnome=2, NightElf=3, Draenei=4, Worgen=5, Pandaren=6,
                Tauren=8, Scourge=9, Troll=10, Orc=11, BloodElf=12, Goblin=13 }

--- Point a texture at the best face we have.
--- info = { raceFile, sex, classFile }. Returns "race", "class" or "none".
function Portrait.Set(texture, info)
    if not texture then return "none" end
    info = info or {}

    local raceFile, sex = info.raceFile, info.sex
    -- sex is 2 male, 3 female; anything else has no race icon.
    if type(raceFile) == "string" and (sex == 2 or sex == 3) and texture.SetAtlas then
        local atlas = string.format("raceicon128-%s-%s%s",
            RACE_ATLAS[raceFile] or raceFile:lower(),
            sex == 3 and "female" or "male",
            RACE_SUFFIX[raceFile] or "")
        local known = not (C_Texture and C_Texture.GetAtlasInfo)
            or C_Texture.GetAtlasInfo(atlas)
        if known and pcall(texture.SetAtlas, texture, atlas) then
            -- SetAtlas already selected the correct rectangle on the sheet.
            return "race"
        end
    end

    if tiles[raceFile] and (sex==2 or sex==3) then
        local n=tiles[raceFile]+(sex==3 and 16 or 0)
        local x,y=n%8,math.floor(n/8)
        texture:SetTexture("Interface\\Glues\\CharacterCreate\\UI-CharacterCreate-Races")
        texture:SetTexCoord((x+0.08)/8,(x+0.92)/8,(y+0.08)/4,(y+0.92)/4)
        return "race"
    end

    local coords = info.classFile and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[info.classFile]
    if coords then
        -- CLASS_ICONS is a sheet of class icons, so this needs the crop.
        -- A mask texture added with AddMaskTexture composes with SetTexCoord
        -- rather than replacing it, so both work together here.
        texture:SetTexture(CLASS_ICONS)
        texture:SetTexCoord(unpack(coords))
        return "class"
    end

    texture:SetTexture(FALLBACK)
    texture:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    return "none"
end

--- Everything we can see about a unit, to store against their record.
function Portrait.ReadUnit(unit)
    if type(unit) ~= "string" then return nil end
    local okPlayer, isPlayer = pcall(UnitIsPlayer, unit)
    if not okPlayer or not isPlayer then return nil end

    local info = {}
    local okRace, race, raceFile = pcall(UnitRace, unit)
    if okRace then info.race, info.raceFile = race, raceFile end
    local okSex, sex = pcall(UnitSex, unit)
    if okSex then info.sex = sex end
    local okClass, class, classFile = pcall(UnitClass, unit)
    if okClass then info.class, info.classFile = class, classFile end
    local okLevel, level = pcall(UnitLevel,unit)
    if okLevel and type(level)=="number" and level>0 then info.level=level end
    local okGuild, guild = pcall(GetGuildInfo,unit)
    if okGuild and type(guild)=="string" and guild~="" then info.guild=guild end
    local nearby = unit=="player" or unit=="target" or unit=="mouseover" or unit:match("^nameplate")
    local okVisible,visible=pcall(UnitIsVisible,unit)
    if (okVisible and visible) or (not UnitIsVisible and nearby) then
        local zone=GetRealZoneText and GetRealZoneText()
        if not zone or zone=="" then zone=GetZoneText and GetZoneText() end
        if zone and zone~="" then info.zone=zone end
    end
    info.lastSeen=PN.Profiles.Now()
    return info
end

--- Find a unit token that currently refers to this player, so their details
--- can be read live. Right-clicking someone in chat or the guild roster gives
--- a name but no unit, which left their portrait blank; if they happen to be
--- the target, in the party or nearby, the game can still tell us about them.
function Portrait.FindUnit(name, realm)
    if type(name) ~= "string" then return nil end
    local want = PN.Data.Key(name,realm)
    local function Matches(unit)
        local ok, full = pcall(PN.Data.UnitFullName,unit)
        return ok and full and PN.Data.Key(full)==want
    end

    local candidates = { "target", "mouseover", "focus", "player" }
    for i = 1, 4 do candidates[#candidates + 1] = "party" .. i end
    for i = 1, 40 do candidates[#candidates + 1] = "raid" .. i end

    for _, unit in ipairs(candidates) do
        local okExists, exists = pcall(UnitExists, unit)
        if okExists and exists and Matches(unit) then return unit end
    end
    return nil
end

--- Capture while the unit is visible. A pending sighting can supply the first tag.
function Portrait.Capture(name,realm)
    local unit=Portrait.FindUnit(name,realm)
    local info=unit and Portrait.ReadUnit(unit)
    if info then PN.Data.RememberAppearance(name,realm,info) end
end

function Portrait.Resolve(name,realm)
    return PN.Profiles.Get(name)
end

--- A round framed face for the note window and search results.
function Portrait.Create(parent, size)
    size = size or 48

    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(size, size)

    holder.texture = holder:CreateTexture(nil, "ARTWORK")
    holder.texture:SetAllPoints()

    -- A mask texture, not SetMask: this one composes with SetTexCoord, so a
    -- cropped sprite sheet stays cropped AND round. SetMask replaced the
    -- coordinates, which is why the class sheet drew all nine icons.
    if holder.CreateMaskTexture then
        local okMask, mask = pcall(holder.CreateMaskTexture, holder)
        if okMask and mask then
            pcall(mask.SetTexture, mask, MASK,
                "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
            mask:SetAllPoints(holder.texture)
            if holder.texture.AddMaskTexture then
                pcall(holder.texture.AddMaskTexture, holder.texture, mask)
                holder.mask = mask
            end
        end
    end

    -- The ring around the face. This was a plain dark rectangle on the
    -- BACKGROUND layer, which the portrait itself (ARTWORK) drew straight
    -- over -- and once the face was masked to a circle, the corners that
    -- did show read as no border at all.
    --
    -- The game's own round ring, on OVERLAY so it sits in front of the
    -- face, is the same art the player frames use.
    -- MiniMap-TrackingBorder is NOT a plain ring: it is the minimap's
    -- tracking-button frame, a partial arc with a notch cut out for the
    -- button, which read as a broken circle around the portrait. Use a
    -- true closed ring, falling back through a few that exist on
    -- different clients.
    holder.border = holder:CreateTexture(nil, "OVERLAY", nil, 1)
    local RINGS = {
        "Interface\\CharacterFrame\\TotemBorder",
        "Interface\\Minimap\\UI-Minimap-Border",
        "Interface\\Minimap\\MiniMap-TrackingBorder",
    }
    for _, path in ipairs(RINGS) do
        holder.border:SetTexture(path)
        if holder.border:GetTexture() then break end
    end
    -- The ring art is drawn inside a larger square, so it needs to
    -- overhang the face to line up with its edge.
    holder.border:SetPoint("TOPLEFT", holder, "TOPLEFT", -size * 0.17, size * 0.17)
    holder.border:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", size * 0.17, -size * 0.17)
    holder.border:SetVertexColor(0.82, 0.68, 0.40, 1)
    -- A dark disc behind the face, so a portrait with transparent corners
    -- sits on something. It was a SQUARE pushed 1px past the holder, so
    -- its corners stuck out beyond the round ring as four black tabs.
    -- Inset instead of outset, and masked to a circle where the client
    -- supports it, so nothing can escape the ring.
    holder.backing = holder:CreateTexture(nil, "BACKGROUND")
    holder.backing:SetPoint("TOPLEFT", holder, "TOPLEFT", 1, -1)
    holder.backing:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", -1, 1)
    holder.backing:SetColorTexture(0, 0, 0, 0.6)
    if holder.backing.AddMaskTexture and holder.mask then
        pcall(holder.backing.AddMaskTexture, holder.backing, holder.mask)
    end

    -- The class crest sits on the shoulder of a race portrait, the way
    -- Grudgekeeper does it, so race and class are both readable at once.
    holder.badge = holder:CreateTexture(nil, "OVERLAY", nil, 2)
    holder.badge:SetSize(size * 0.42, size * 0.42)
    holder.badge:SetPoint("CENTER", holder.texture, "BOTTOMRIGHT",
        -size * 0.11, size * 0.11)
    holder.badge:Hide()

    function holder:Update(info)
        info = info or {}
        local kind = Portrait.Set(self.texture, info)
        -- Only beside a race face: never a class crest next to the crest.
        local coords = kind == "race" and info.classFile
            and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[info.classFile]
        if coords then
            self.badge:SetTexture(CLASS_ICONS)
            self.badge:SetTexCoord(unpack(coords))
            self.badge:Show()
        else
            self.badge:Hide()
        end
        return kind
    end

    return holder
end

return Portrait
