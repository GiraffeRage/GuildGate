-- GuildGate - tags under the nameplate
--
-- Shows a tagged player's tags beneath their nameplate while they are your
-- target, offset by however much the player chose. Falls back to the target
-- frame when nameplates are off, so the display never silently disappears.
--
-- Tracking and tag alerts share the same cooldown for every discovery path.

local ADDON_NAME, PN = ...

PN.Plate = PN.Plate or {}
local Plate = PN.Plate

local holder
local follow  -- the OnUpdate follower, created below; declared here so
              -- Plate.Update's kill switch can reach it as an upvalue.
local lastAlert = {}      -- key -> when we last alerted, to stop it repeating

local function Settings()
    return PN.Settings.Get()
end

local function EnsureHolder()
    if holder then return holder end

    holder = CreateFrame("Frame", "GuildGatePlateTags", UIParent)
    holder:SetSize(10, 18)
    holder:SetFrameStrata("HIGH")
    holder:Hide()
    holder.rows = {}
    Plate.frame = holder
    return holder
end
--- One tag chip: icon plus coloured name on a dark plate.
local function GetChip(index)
    local chip = holder.rows[index]
    if chip then return chip end

    chip = CreateFrame("Frame", nil, holder)
    chip:SetHeight(16)

    chip.bg = chip:CreateTexture(nil, "BACKGROUND")
    chip.bg:SetAllPoints()
    if PN.Skin and PN.Skin.ChipFace then
        PN.Skin.ChipFace(chip.bg, PN.Skin.CHIP_BODY)
    end

    chip.icon = chip:CreateTexture(nil, "ARTWORK")
    chip.icon:SetSize(12, 12)
    chip.icon:SetPoint("LEFT", chip, "LEFT", 2, 0)
    chip.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

    chip.text = chip:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    chip.text:SetPoint("LEFT", chip.icon, "RIGHT", 2, 0)

    holder.rows[index] = chip
    return chip
end

--- Where should the strip sit? The target's nameplate when there is one,
--- otherwise the target frame.
local function Anchor()
    local cfg = Settings()
    local dx, dy = cfg.nameplateOffsetX or 0, cfg.nameplateOffsetY or 0

    -- NEVER SetPoint against a nameplate.
    --
    -- Nameplates are Blizzard-owned and protected. Anchoring our frame to
    -- one creates a lasting relationship between a tainted frame (ours) and
    -- a protected one, which spreads our taint into the secure code that
    -- later moves that plate. The symptom is remote: a SECURE button
    -- elsewhere - Polestar's /target rows call SetAttribute in PreClick -
    -- is refused, and the game blames GuildGate.
    --
    -- Reading a frame's position is NOT protected, so we measure the plate
    -- and place ourselves at those coordinates against UIParent instead.
    -- The strip lands in the same spot with no link between the frames.
    local plate
    if C_NamePlate and C_NamePlate.GetNamePlateForUnit then
        local okPlate, found = pcall(C_NamePlate.GetNamePlateForUnit, "target")
        if okPlate then plate = found end
    end

    if plate then
        local okRead, left, bottom, width = pcall(function()
            local l, b, w = plate:GetLeft(), plate:GetBottom(), plate:GetWidth()
            return l, b, w
        end)
        if okRead and left and bottom and width then
            local scale = holder:GetEffectiveScale() or 1
            local pScale = (plate.GetEffectiveScale and plate:GetEffectiveScale()) or scale
            local ratio = pScale / scale
            holder:ClearAllPoints()
            holder:SetPoint("TOP", UIParent, "BOTTOMLEFT",
                (left + width / 2) * ratio + dx,
                bottom * ratio - 2 + dy)
            return true
        end
    end

    -- The target frame is ours to anchor to: it is not protected.
    if TargetFrame and TargetFrame:IsShown() then
        holder:ClearAllPoints()
        holder:SetPoint("TOP", TargetFrame, "BOTTOM", dx, -2 + dy)
        return true
    end
    return false
end

-- ---------------------------------------------------------------------------
-- The tracking marker
-- ---------------------------------------------------------------------------

--- An eye over the target's portrait while a tracked player is targeted.
---
--- Anchored to TargetFramePortrait, which is ours to anchor to: unlike a
--- nameplate it is not protected, so there is no taint risk (see Anchor
--- above for why that distinction matters so much here).
local marker
-- Declared HERE, beside marker, not beside the function that builds it:
-- PositionMarker below closes over both, and a local declared after that
-- function is a different variable entirely -- the name inside the
-- function resolves to a global, which is always nil, so the button was
-- never placed or sized.
local shitList

--- Dress a badge: dark disc, round icon, minimap ring.
---
--- MiniMap-TrackingBorder is NOT a centred ring. It is minimap-button
--- art: drawn at 53px its circular hole is about 22px across and sits
--- at (16.8, -16.3) from the TOP LEFT, not at the middle. Insetting it
--- symmetrically, as this did, left the ring both off-centre and far
--- too small to contain the icon, so square art bled out past it.
---
--- So the ring is sized and placed from the ICON instead: the hole is
--- 22/53 of the art's width, which makes the whole border
--- icon / (22/53) across, anchored so the hole lands on the icon.
---
--- The icon is also masked to a circle where the client can do it, so
--- square art cannot show its corners even if the ring shifts.
Plate.RING_ART = "Interface\\AddOns\\GuildGate\\Media\\BadgeRing256"
-- The client's OWN circle mask, not one of ours. Every working mask
-- on this client points at an Interface/Masks/ texture; a custom TGA
-- is not reliably accepted as a mask, which left the icon unmasked
-- and showing its square corners. Falls back to our own art.
Plate.MASK_ART = "Interface/Masks/CircleMaskScalable"
Plate.MASK_ART_FALLBACK =
    "Interface\\AddOns\\GuildGate\\Media\\BadgeMask256"
-- The opening in RING_ART, as a fraction of its width. The icon is
-- fitted to THIS, not to the frame, or it shows past the ring.
--
-- A narrow hole means a thick band, and the ring then overhangs the
-- badge so far that it reached over the alert's name. 0.87 keeps the
-- band slim enough to stay out of the text.
local RING_HOLE = 0.82
-- How far the icon grows past its frame to meet the ring's hole.
-- Measured from the art: the hole's radius is 0.5/RING_HOLE of the
-- badge, and a little overlap keeps a seam from showing.
local ICON_BLEED = 1.14

--- Fit a badge's icon and backing to the ring's hole.
---
--- FitRing already oversizes the ring so its hole lands exactly on
--- the frame's edge, so the icon FILLS the frame. It still needs a
--- hair of inset: the mask's circle and the ring's are both
--- antialiased, and at the same radius the icon's edge peeks through
--- the ring's inner rim.
local function FitArt(f, size)
    if not f then return end
    -- The icon is masked to a circle INSCRIBED in its frame, so its
    -- radius is half the frame. The ring is drawn oversized, and its
    -- hole sits a little outside that circle -- which left a bare
    -- ring of background between the art and the gold band.
    --
    -- Grow the icon past the frame so the circle reaches under the
    -- band. The small overlap hides both antialiased edges; the mask
    -- keeps the corners out of sight however far it grows.
    local inset = -(size * (ICON_BLEED - 1) * 0.5)
    for _, t in ipairs({ f.art, f.back }) do
        if t then
            t:ClearAllPoints()
            t:SetPoint("TOPLEFT", f, "TOPLEFT", inset, -inset)
            t:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -inset, inset)
        end
    end
end

local function DressBadge(f, iconPath)
    f.back = f:CreateTexture(nil, "BACKGROUND")
    -- INSET, not outset, and to the ring's hole like the icon: a
    -- square disc pushed PAST the frame put four dark corners
    -- outside the round ring.
    f.back:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
    f.back:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
    f.back:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    f.back:SetVertexColor(0, 0, 0, 0.85)

    f.art = f:CreateTexture(nil, "ARTWORK")
    -- Inset to the RING'S HOLE, not the frame. Filling the frame, the
    -- icon's masked circle spans 100% while the hole spans 77%, so a
    -- crescent of icon stuck out past the ring on every side -- the
    -- "edges sticking out". Set from RING_HOLE so the two cannot
    -- drift apart.
    f.art:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
    f.art:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
    f.art:SetTexture(iconPath)

    -- Round the icon with a MASK TEXTURE, not SetMask.
    --
    -- SetMask is a Retail API: no addon on this client uses it, while
    -- 155 calls to AddMaskTexture do. SetMask was silently doing
    -- nothing here, which is why the icon kept showing its square
    -- corners past the round border however the geometry was tuned.
    local masked = false
    if f.CreateMaskTexture and f.art.AddMaskTexture then
        local ok, mask = pcall(f.CreateMaskTexture, f)
        if ok and mask then
            -- Try the client's circle first, then our own art.
            for _, art in ipairs({ Plate.MASK_ART,
                                   Plate.MASK_ART_FALLBACK }) do
                pcall(mask.SetTexture, mask, art,
                    "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
                if mask:GetTexture() then break end
            end
            -- No GetTexture on some builds: go ahead regardless
            -- rather than silently skipping the mask, which is what
            -- left the corners showing.
            mask:SetAllPoints(f.art)
            if pcall(f.art.AddMaskTexture, f.art, mask) then
                f.mask = mask
                masked = true
            end
        end
    end
    if not masked then
        -- No mask support: pull the corners inside the ring instead.
        -- Not as clean, but nothing escapes the border.
        f.art:SetTexCoord(0.15, 0.85, 0.15, 0.85)
    end

    -- The disc gets the same mask: masking only the icon leaves a
    -- square of backing behind it.
    if f.mask and f.back.AddMaskTexture then
        pcall(f.back.AddMaskTexture, f.back, f.mask)
    end

    f.ring = f:CreateTexture(nil, "OVERLAY")
    -- OUR OWN ring, drawn at 256px, rather than the client's art.
    --
    -- Every Blizzard ring tried here is small -- MiniMap-TrackingBorder
    -- is about 53px and its hole only 41% of that; TotemBorder is
    -- proven only to about 48px. Drawn larger they soften, which is
    -- the blur, and their square sheets let corners show past the
    -- circle. This one is far larger than any size it is shown at, so
    -- it downscales cleanly, and everything outside the circle is
    -- fully transparent, so no corner can ever leak.
    f.ring:SetTexture(Plate.RING_ART)
    if not f.ring:GetTexture() then
        -- No Media folder (a broken install): fall back rather than
        -- drawing nothing at all.
        for _, path in ipairs({
            "Interface\\CharacterFrame\\TotemBorder",
            "Interface\\Minimap\\UI-Minimap-Border",
        }) do
            f.ring:SetTexture(path)
            if f.ring:GetTexture() then break end
        end
        f.ring:SetVertexColor(0.82, 0.68, 0.40, 1)
    end
    -- Flagged so FitRing uses the plain centred geometry rather than
    -- the off-centre hole the minimap art needed.
    f.ring.__iconRing = true
    f.isRound = masked and true or false
    return f
end

--- Size and place a badge's ring around its icon.
---
--- Separate from DressBadge because the icon is resized by the size
--- slider, and the ring has to follow it every time.
local function FitRing(f, size)
    if not (f and f.ring) then return end

    -- A round icon ring is a plain centred circle, not minimap-button
    -- art with an off-centre hole, so it needs none of the geometry
    -- below -- just a little larger than the icon it frames.
    if f.ring.__iconRing then
        -- Our ring's hole is 0.385 of its 0.5 radius -- 77% across --
        -- so it overhangs by (1/0.77 - 1)/2 to put that hole exactly
        -- on the icon's edge.
        local over = size * (1 / RING_HOLE - 1) * 0.5
        f.ring:ClearAllPoints()
        f.ring:SetPoint("TOPLEFT", f, "TOPLEFT", -over, over)
        f.ring:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", over, -over)
        return
    end
    -- Any other ring art: fall back to filling the frame rather than
    -- leaving it unplaced.
    f.ring:ClearAllPoints()
    f.ring:SetAllPoints(f)
end


--- The alert toast.
---
--- RaidWarningFrame gave one line of flat text: no icon, no level, and
--- the same loud red for everything.
---
--- The badge is a SIBLING of the card, not a child, and taller than
--- it: the card appears to slide out of the badge's right-hand side,
--- rather than the badge sitting boxed inside it.
local TOAST_ICON = 36          -- the badge, taller than the card
local TOAST_CARD = 30          -- the card the text sits in

-- Portrait.lua draws this same ring art at 48px with the same 0.17
-- overhang -- the largest size it is PROVEN good at here. The art
-- lives in the MPQ, so its true resolution cannot be read off disk;
-- 66 is a judgement, kept near that proven size. What is certain is
-- that letting the badge grow with the text, as it did at 75px, is
-- what made the border blurry.
local TOAST_ICON_MAX = 66
local function DressToast(toast, tourBorder)
    -- The card. It starts part-way across the badge so its left edge
    -- is hidden behind it, which is what sells the overhang.
    local card = CreateFrame("Frame", nil, toast, tourBorder and "BackdropTemplate" or nil)
    card:SetHeight(TOAST_CARD)
    card:SetPoint("LEFT", toast, "LEFT", TOAST_ICON * 0.5, 0)
    card:SetPoint("RIGHT", toast, "RIGHT", 0, 0)
    if card.SetBackdrop or BackdropTemplateMixin then
        local ok = pcall(function()
            if not card.SetBackdrop then
                Mixin(card, BackdropTemplateMixin)
            end
            card:SetBackdrop({
                bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
                edgeFile = tourBorder and "Interface\\Buttons\\WHITE8X8" or "Interface\\Tooltips\\UI-Tooltip-Border",
                edgeSize = tourBorder and 1 or 14,
                insets = { left = 3, right = 3, top = 3, bottom = 3 },
            })
            card:SetBackdropColor(0, 0, 0, 0.85)
            if tourBorder then card:SetBackdropBorderColor(0.85, 0.65, 0.32, 1) end
        end)
        if not ok then toast.__noBackdrop = true end
    end
    toast.card = card

    -- The badge, ABOVE the card so the overlap reads the right way.
    local badge = CreateFrame("Frame", nil, toast)
    badge:SetSize(TOAST_ICON, TOAST_ICON)
    badge:SetPoint("LEFT", toast, "LEFT", 0, 0)
    DressBadge(badge, "Interface\\Icons\\INV_Misc_Spyglass_02")

    FitRing(badge, TOAST_ICON)
    FitArt(badge, TOAST_ICON)
    if badge.SetFrameLevel and card.GetFrameLevel then
        badge:SetFrameLevel((card:GetFrameLevel() or 2) + 2)
    end
    toast.badge = badge

    -- Text clears the badge's overhang, and sits in the card.
    local pad = TOAST_ICON * 0.5 + 12

    -- The name: bold, and the thing the eye lands on first.
    toast.name = card:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    toast.name:SetPoint("TOPLEFT", toast, "TOPLEFT", pad, -3)
    toast.name:SetJustifyH("LEFT")

    -- Level, then the tag: tooltip-ish, so smaller and less vibrant --
    -- but on GameFontNormal, not Small, which was too fine to read.
    toast.level = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    toast.level:SetPoint("TOPLEFT", toast.name, "BOTTOMLEFT", 0, -2)
    toast.level:SetJustifyH("LEFT")
    toast.level:SetTextColor(0.62, 0.60, 0.55)

    toast.tag = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    toast.tag:SetPoint("TOPLEFT", toast.level, "BOTTOMLEFT", 0, -1)
    toast.tag:SetJustifyH("LEFT")
    toast.tag:SetTextColor(0.62, 0.60, 0.55)
end

local toast
local slots = {}
local sequence = 0
local active = {}
local Dismiss, Redraw

-- The game executes the macro only on the player's left-button release.
-- Use an exact name, never a first-name fallback or an old target. Names
-- are data, so reject macro syntax, line breaks and unexpected punctuation.
local function CurrentPlayerMatches(name)
    if not UnitIsPlayer("target") then return false end
    local current=PN.Data.ContactName("target")
    return current and PN.Data.Key(current)==PN.Data.Key(name)
end

local function AlertMacro(name, hadTarget, friendly)
    if type(name) ~= "string" or #name > 64
        or not name:match("^[%a\128-\255][%a\128-\255 '%-]*$") then return end
    -- Forever also accepts numeric ping types on non-English clients.
    local ping
    if friendly then
        local assist=(not PING_TYPE_ASSIST or PING_TYPE_ASSIST:lower()=="assist") and "assist" or "4"
        ping="/ping [@target,help,nodead] "..assist
    else
        local attack=(not PING_TYPE_ATTACK or PING_TYPE_ATTACK:lower()=="attack") and "attack" or "1"
        ping="/ping [@target,harm,nodead] "..attack
    end
    if hadTarget then
        local ok,same=pcall(CurrentPlayerMatches,name)
        if ok and same then return "/stopmacro [combat]\n"..ping end
    end
    return "/stopmacro [combat]\n/cleartarget\n/targetexact " .. name
        .. "\n"..ping
        .. (hadTarget and "\n/targetlasttarget [noexists]" or "")
end

Plate.AlertMacro = AlertMacro

-- The secure click overlay is hidden in combat. Both paths must check
-- that the card under the pointer still contains the warning pressed.
local function BeginAlertClick(self)
    self.pressed=self.__serial
end

local function DismissClick(self)
    local pressed=self.pressed
    self.pressed=nil
    if not pressed or pressed==self.__serial then Dismiss(self.__notice) end
end

local function UpdateAlertClick(toast)
    local alertClick=toast.__button
    if InCombatLockdown() then return end
    if alertClick then
        alertClick:Hide()
        alertClick:SetAttribute("macrotext1", nil)
    end
    if not toast:IsVisible() or toast.__preview or toast.__sample or toast.__detail then return end
    local macro = AlertMacro(toast.__who,nil,toast.__friendly)
    if not macro then return end

    -- Use a UIParent sibling. Anchoring a protected button to the changing
    -- alert would also lock its text, size and timeout during combat.
    if not alertClick then
        alertClick = CreateFrame("Button", "GuildGateAlertClick"..toast.__suffix, UIParent, "SecureActionButtonTemplate")
        toast.__button=alertClick
        alertClick:SetScript("OnMouseDown",function(self,button)
            if button=="LeftButton" then self.pressed=toast.__serial
            elseif button=="RightButton" then BeginAlertClick(toast) end
        end)
        alertClick:Hide()
        alertClick:SetFrameStrata("HIGH")
        alertClick:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        alertClick:SetAttribute("useOnKeyDown", false)
        alertClick:SetAttribute("type1", "macro")
        -- If the enemy has already disappeared, the conditional ping
        -- does nothing. Try to restore only a target the player actually had.
        alertClick:SetScript("PreClick", function(self, button)
            if button ~= "LeftButton" or InCombatLockdown() then return end
            local valid=not self.pressed or self.pressed==toast.__serial
            self.pressed=nil
            self:SetAttribute("macrotext1", valid and AlertMacro(toast.__who, UnitExists("target"), toast.__friendly) or nil)
        end)
        alertClick:SetScript("PostClick", function(_, button)
            if button=="RightButton" then DismissClick(toast) end
        end)
        -- No automatic show on leaving combat. Recheck the current alert first.
        RegisterStateDriver(alertClick, "visibility", "[combat] hide")
    end
    local x, y = toast:GetCenter()
    if not x or not y then return end
    alertClick:ClearAllPoints()
    local over = toast.badge:GetWidth() * (1 / RING_HOLE - 1) * 0.5
    alertClick:SetSize(toast:GetWidth()+over, toast:GetHeight()+2*over)
    alertClick:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x-over*0.5, y)
    alertClick:SetFrameLevel(toast.badge:GetFrameLevel()+2)
    alertClick:SetAttribute("macrotext1", macro)
    alertClick:Show()
end

local function EnsureToast(index)
    index=index or 1
    if slots[index] then return slots[index] end

    -- An invisible holder: the badge and the card are siblings inside
    -- it, so neither can clip the other.
    local suffix=index==1 and "" or tostring(index)
    local frame = CreateFrame("Frame", "GuildGateAlert"..suffix, UIParent)
    slots[index]=frame
    if index==1 then toast=frame end
    local toast=frame
    toast.__suffix=suffix
    toast:SetSize(280, TOAST_ICON)
    toast:SetFrameStrata("HIGH")
    toast:Hide()

    -- Wherever the player dragged it to, or the default spot.
    local cfg = Settings()
    if cfg.alertPoint and cfg.alertX and cfg.alertY then
        local ok = pcall(toast.SetPoint, toast, cfg.alertPoint, UIParent,
            cfg.alertPoint, cfg.alertX, cfg.alertY)
        if not ok then
            toast:SetPoint("TOP", UIParent, "TOP", 0, -140)
        end
    else
        toast:SetPoint("TOP", UIParent, "TOP", 0, -140)
    end

    toast:SetScript("OnHide", UpdateAlertClick)
    toast:SetScript("OnShow", UpdateAlertClick)
    toast:RegisterEvent("PLAYER_REGEN_ENABLED")
    toast:RegisterEvent("DISPLAY_SIZE_CHANGED")
    toast:RegisterEvent("UI_SCALE_CHANGED")
    toast:RegisterEvent("PLAYER_LEAVING_WORLD")
    toast:SetScript("OnEvent",function(self,event)
        if event=="PLAYER_LEAVING_WORLD" and not self.__preview then
            active={}
            self.__notice=nil
            self:Hide()
        end
        UpdateAlertClick(self)
    end)
    -- Only live, actionable alerts have a secure button over them.
    toast:SetScript("OnMouseDown",function(self,button)
        if button=="RightButton" then BeginAlertClick(self) end
    end)
    toast:SetScript("OnMouseUp", function(self, button)
        if self.__preview then
            Plate.SetAlertPreview(false)
            if PN.Options and PN.Options.SyncAlertButton then
                pcall(PN.Options.SyncAlertButton)
            end
            return
        end
        if button == "RightButton" or self.__sample then
            DismissClick(self)
            return
        end
        if button == "LeftButton" and not self.__detail and InCombatLockdown() then
            PN.Print("WoW locks alert targeting in combat. Select the player and ping manually.")
        end
    end)

    toast:SetMovable(true)
    toast:RegisterForDrag("LeftButton")
    toast:SetScript("OnDragStart", function(self)
        if self.__preview then self:StartMoving() end
    end)
    toast:SetScript("OnDragStop", function(self)
        if not self.__preview then return end
        self:StopMovingOrSizing()
        local point, _, _, x, y = self:GetPoint()
        local store = Settings()
        store.alertPoint, store.alertX, store.alertY = point, x, y
    end)

    DressToast(toast)
    if index>1 then
        toast.__compact=true
        toast.level:Hide()
        toast.tag:ClearAllPoints()
        toast.tag:SetPoint("TOPLEFT",toast.name,"BOTTOMLEFT",0,-1)
        local font=toast.name:GetFont()
        if font then toast.name:SetFont(font,10,"OUTLINE") end
        font=toast.tag:GetFont()
        if font then toast.tag:SetFont(font,10,"") end
    end
    return toast
end

--- Is the alert muted where we are standing?
---
--- IsInInstance returns a type: "party" and "raid" are dungeons and
--- raids, "pvp" is a battleground and "arena" an arena. Checked at
--- alert time rather than on zoning, so no event wiring can go stale.
local function AlertMutedHere()
    local cfg = Settings()
    if not IsInInstance then return false end
    local ok, inside, kind = pcall(IsInInstance)
    if not ok or not inside then return false end
    if kind == "party" or kind == "raid" then
        return cfg.alertMuteInstance ~= false
    end
    if kind == "pvp" or kind == "arena" then
        return cfg.alertMuteBattleground ~= false
    end
    return false
end

--- Test accessor: the mute decision, which is otherwise only
--- reachable from inside a real alert.
Plate.AlertMutedHere = AlertMutedHere
Plate.__AlertMutedHere = AlertMutedHere

local function PaintToast(f, name, tagName, nowLevel, seenLevel, iconPath)
    if iconPath and f.badge and f.badge.art then
        f.badge.art:SetTexture(iconPath)
    end

    f.name:SetText(name or "?")
    f.name:SetTextColor(1, 0.82, 0)

    -- "lvl 38. (Last seen lvl. 28)" -- the parenthesis only when we
    -- have an older reading AND it differs, so an unchanged level does
    -- not repeat itself on one line.
    local parts = {}
    if nowLevel and nowLevel > 0 then
        parts[#parts + 1] = ("lvl %d."):format(nowLevel)
    end
    if seenLevel and seenLevel > 0
       and (not nowLevel or nowLevel <= 0 or seenLevel ~= nowLevel) then
        parts[#parts + 1] = ("(Last seen lvl. %d)"):format(seenLevel)
    end
    if f.__threat=="cast" or (f.__threat=="stealth" and Settings().alertStealthTargetOnly) then
        parts[1]=parts[1] and ("Level %d  -  Targeting you"):format(nowLevel) or "Targeting you"
    end
    if f.__notice and f.__notice.tracked then
        parts[#parts+1]="Tracked"
        if f.__compact then tagName=tagName.." (Tracked)" end
    end
    f.level:SetText(f.__detail or (f.__threat and #parts==0 and "Enemy player" or table.concat(parts, " ")))

    -- "Track" is the tag's name on a chip, where space is tight. In a
    -- sentence-shaped alert it reads as an instruction, so say what is
    -- actually happening.
    local label = tagName or ""
    if label == ((PN.Tags and PN.Tags.TRACK) or "Track") then
        label = "Actively Tracking"
    end
    f.tag:SetText(label)

    -- Small cards keep the name and the action. Reserve only the lines
    -- that are actually drawn, including their gaps and top/bottom padding.
    local w,need=0,f.__compact and 7 or 13
    for _,fs in ipairs({f.name,f.level,f.tag}) do
        if not f.__compact or fs~=f.level then
            w=math.max(w,fs:GetStringWidth() or 0)
            need=need+math.ceil(fs:GetStringHeight() or 0)
        end
    end
    local cardH=math.max(TOAST_CARD,need)
    f.card:SetHeight(cardH)
    local iconH=f.__compact and 29 or math.min(TOAST_ICON_MAX,math.max(TOAST_ICON,cardH+14))
    f.badge:SetSize(iconH, iconH)
    FitRing(f.badge, iconH)
    FitArt(f.badge, iconH)
    f.card:ClearAllPoints()
    f.card:SetPoint("LEFT", f, "LEFT", iconH * 0.5, 0)
    f.card:SetPoint("RIGHT", f, "RIGHT", 0, 0)
    f.name:ClearAllPoints()
    -- Clear the RING, not just the badge. The ring overhangs the
    -- badge, so text placed at the badge's right edge ran under the
    -- border even though it cleared the icon.
    local ringOver = iconH * (1 / RING_HOLE - 1) * 0.5
    if f.SetHitRectInsets then f:SetHitRectInsets(-ringOver,0,-ringOver,-ringOver) end
    local textX = iconH + ringOver + (f.__compact and 6 or 8)
    f.name:SetPoint("TOPLEFT", f, "TOPLEFT", textX,
        -((math.max(iconH, cardH) - cardH) * 0.5) - (f.__compact and 3 or 5))
    f:SetHeight(math.max(iconH, cardH))
    f:SetWidth(math.max(f.__compact and 130 or 200, textX + w + (f.__compact and 10 or 16)))
end

local function PaintAlert(f,name,tagName,nowLevel,seenLevel,iconPath,threat)
    f.__threat=threat
    PaintToast(f, name, tagName, nowLevel, seenLevel, iconPath or "Interface\\Icons\\INV_Misc_Spyglass_02")
    if threat=="target" then
        f.tag:SetTextColor(1,0.48,0.19)
    elseif threat=="cast" then
        f.tag:SetTextColor(0.40,0.85,1)
    elseif threat=="stealth" or threat=="late" then
        f.tag:SetTextColor(0.84,0.60,1)
    else
        f.tag:SetTextColor(0.62,0.60,0.55)
    end
end

-- Examples share the renderer, never the live notification or its handlers.
function Plate.TourAlert(parent,kind,label,icon)
    local f=CreateFrame("Frame",nil,parent)
    f:SetSize(280,TOAST_ICON)
    DressToast(f)
    PaintAlert(f,"Briar Moon",label,60,nil,icon,kind)
    return f
end

-- Cards are presentation slots. Expiration, identity and priority belong
-- to the notice, so reordering never restarts a timer or a sound.
local priority={cast=4,target=3,stealth=2,arrival=0,pet=0,debuff=0,report=0,crowd=0}
local passive={pet="Enemy pet",debuff="Harmful effect",report="Group report",crowd="Local sightings",late="Recent sighting"}
priority.late=2
priority.possible=1
passive.possible="Unconfirmed"
local function Higher(a,b)
    if a.rank~=b.rank then return a.rank>b.rank end
    return a.serial>b.serial
end

local function Prune(now,remove)
    for i=#active,1,-1 do
        local notice=active[i]
        if notice==remove or now>=notice.expires then table.remove(active,i) end
    end
end

local function Fade(f)
    local notice=f.__notice
    if not notice or f.__preview then return end
    local remaining=notice.expires-GetTime()
    if remaining<=0 then
        Dismiss(notice)
    else
        f:SetAlpha(math.min(1,remaining/notice.fade))
    end
end

Redraw=function()
    local down=true
    for i=1,math.max(#active,#slots) do
        local f=EnsureToast(i)
        local n=active[i]
        f.__notice=n
        if not n then
            f:SetScript("OnUpdate",nil)
            f:EnableMouse(false)
            f:Hide()
        else
            f.__serial,f.__sample,f.__who=n.serial,n.sample,n.name
            f.__friendly=n.friendly
            f.__detail=passive[n.kind]
            if n.sample or f.__detail then f.__who=nil end
            f:SetFrameStrata((n.sample or f.__preview) and "FULLSCREEN_DIALOG" or "HIGH")
            PaintAlert(f,n.name,n.label,n.level,n.seen,n.icon,n.kind)
            if f.SetClampedToScreen then f:SetClampedToScreen(true) end
            if i>1 then
                -- Stack below unless the player placed the anchor near the bottom.
                local prev=slots[i-1]
                f:ClearAllPoints()
                -- Match the ring centers, even when fonts change badge sizes.
                local dx=(prev.badge:GetWidth()-f.badge:GetWidth())*.5
                local gap=i==2 and 15 or 10
                if down then f:SetPoint("TOPLEFT",prev,"BOTTOMLEFT",dx,-gap)
                else f:SetPoint("BOTTOMLEFT",prev,"TOPLEFT",dx,gap) end
            end
            f:SetAlpha(1)
            f:EnableMouse(true)
            if f:IsShown() then UpdateAlertClick(f) else f:Show() end
            if i==1 then down=(f:GetBottom() or 0)>130 end
            f:SetScript("OnUpdate",Fade)
        end
    end
end

Dismiss=function(notice)
    if not notice then return end
    for _,item in ipairs(active) do
        if item==notice then
            Prune(GetTime(),notice)
            Redraw()
            return
        end
    end
end

function Plate.ShowAlert(name, tagName, nowLevel, seenLevel, iconPath, threat, sample, friendly)
    local preview=Plate.AlertPreviewShown()
    if not sample and not preview and AlertMutedHere() then return end
    local now=GetTime()
    if preview or sample or (active[1] and active[1].sample) then active={} end
    Prune(now)
    local upgraded=false
    for i=#active,1,-1 do
        local old=active[i]
        if old.name==name then
            if priority[threat]==0 and (priority[old.kind] or 1)>0 then return end
            if old.kind=="possible" and (threat=="stealth" or threat=="late") then
                upgraded=true
                table.remove(active,i)
            elseif priority[old.kind]==0 and (priority[threat] or 1)>0 then
                table.remove(active,i)
            elseif not threat and old.kind then return
            elseif threat=="target" and old.kind=="cast" then return
            elseif not old.kind or old.kind==threat or (threat=="cast" and old.kind=="target") then
                table.remove(active,i)
            end
        end
    end
    sequence=sequence+1
    local duration=math.max(1,tonumber(Settings().alertSeconds) or 5)
    local notice={name=name,label=tagName,level=nowLevel,seen=seenLevel,icon=iconPath,upgraded=upgraded,
        kind=threat,rank=priority[threat] or 1,serial=sequence,sample=sample,friendly=friendly,
        expires=preview and math.huge or now+duration,fade=.35}
    -- One card for a tracked player already posing a threat. Keep the
    -- action, priority and sound of the targeting, cast or stealth warning.
    if not sample and not preview and notice.rank>=2 and PN.Tracking.Is(name) then
        notice.tracked=true
    end
    active[#active+1]=notice
    table.sort(active,Higher)
    local overflow
    if #active>3 then overflow=table.remove(active,4) end
    if overflow==notice then return false end
    if notice.tracked then lastAlert[PN.Data.Key(name)]=now end
    local slot
    for i,item in ipairs(active) do
        if i>1 then
            item.expires=math.min(item.expires,now+duration*.6)
            item.fade=.3
        end
        if item==notice then slot=i end
    end
    Redraw()
    if not preview and C_Timer and C_Timer.After then
        C_Timer.After(notice.expires-now,function() Dismiss(notice) end)
    end
    return slots[slot]
end

--- Show a draggable example so the player can place the alert, or put
--- it away again. Clicking the example is the same as turning it off,
--- which is the obvious thing to try first.
function Plate.SetAlertPreview(on)
    local f = EnsureToast()
    if on then
        f.__preview = true
        Plate.ShowAlert("Someone Here", (PN.Tags and PN.Tags.TRACK)
            or "Track", 60, 48, nil)
        f.__preview = true
        f:Show()
        -- It takes the mouse so it can be dragged and clicked away.
        -- The OnMouseUp set at build handles the preview case; setting
        -- another here -- and clearing it below -- left a real alert
        -- with no click behaviour after the first preview.
        f:EnableMouse(true)
    else
        f.__preview = nil
        Dismiss(f.__notice)
    end
    return f
end

--- Is the example currently up?
function Plate.AlertPreviewShown()
    return (toast and toast.__preview and true) or false
end



local function EnsureMarker()
    if marker then return marker end
    local host = _G.TargetFramePortrait or _G.TargetFrame
    if not host then return nil end

    marker = CreateFrame("Frame", "GuildGateTrackMarker", UIParent)
    marker:SetFrameStrata("HIGH")
    DressBadge(marker,
        "Interface\\Icons\\INV_Misc_Spyglass_02")

    marker:Hide()
    Plate.PositionMarker()
    return marker
end

--- Place and size the marker from the settings.
---
--- Split out of EnsureMarker so the sliders can move it while it is
--- on screen, the way the nameplate tag offsets already do.
function Plate.PositionMarker()
    local cfg = Settings()
    local host = _G.TargetFramePortrait or _G.TargetFrame
    if not host then return end

    local scale = tonumber(cfg.trackMarkerScale) or 1
    if scale < 0.5 then scale = 0.5 elseif scale > 2.5 then scale = 2.5 end
    -- 26 rather than the old 22. The ring is now sized FROM this
    -- number (FitRing), so the icon is never crowded by it.
    local size = 26 * scale
    local x = tonumber(cfg.trackMarkerOffsetX) or 0
    local y = -2 + (tonumber(cfg.trackMarkerOffsetY) or 0)

    -- Both badges, from the same numbers: the button stands exactly
    -- where the eye would, so moving one slider moves whichever is up.
    -- Named, NOT ipairs over a table literal: with marker still nil
    -- (an enemy targeted before any tracked player) ipairs stops at
    -- the first hole and never reaches the button, which then stayed
    -- unplaced and unsized -- 280px tall with no anchor at all.
    local function place(f)
        if not f then return end
        f:SetSize(size, size)
        f:ClearAllPoints()
        f:SetPoint("CENTER", host, "TOP", x, y)
        -- The ring is sized from the icon, so it has to follow the
        -- size slider rather than being set once at build.
        FitRing(f, size)
        FitArt(f, size)
    end
    place(marker)
    place(shitList)
end

-- ---------------------------------------------------------------------------
-- The Kill list button
-- ---------------------------------------------------------------------------

--- A one-click "add this enemy" button over the target portrait.
---
--- It sits in EXACTLY the place the tracking eye does, and the two are
--- mutually exclusive by definition: the eye means "tracked", this
--- button means "not tracked yet". Only one can ever apply to the same
--- player, so they never collide.
---
--- Enemy players only. It shows even when we already hold tags and a
--- note for them -- what it offers is TRACKING, which they do not have.

--- The icon: the owner's own art, 64px, in Media.
---
--- Named here and nowhere else, so it is a one-line change. The
--- button trims it to 0.12-0.88 and lays a round border over the
--- top, so the art's own square edges are never seen.
Plate.SHITLIST_ICON = "Interface\\AddOns\\GuildGate\\Media\\ShitList64"

-- The guide shares the actual artwork and layout, but never borrows
-- the live widgets, installs their click handlers or starts a timer.
function Plate.TourPreview(parent)
    local button = CreateFrame("Frame", nil, parent)
    button:SetSize(28, 28)
    DressBadge(button, Plate.SHITLIST_ICON)
    FitRing(button, 28)
    FitArt(button, 28)
    local alert = CreateFrame("Frame", nil, parent)
    alert:SetSize(280, TOAST_ICON)
    DressToast(alert, true)
    PaintToast(alert, "Briar Moon", PN.Tags.TRACK, 60, 48, PN.Tags.IconPath(PN.Tags.TRACK))
    return button, alert
end

local function EnsureShitList()
    if shitList then return shitList end
    local host = _G.TargetFramePortrait or _G.TargetFrame
    if not host then return nil end

    shitList = CreateFrame("Button", "GuildGateShitList", UIParent)
    shitList:SetFrameStrata("HIGH")
    DressBadge(shitList, Plate.SHITLIST_ICON)

    -- A faint glow, so it reads as something to CLICK rather than
    -- another status badge. The tracked badge deliberately has none:
    -- that one is only telling you something.
    --
    -- This BRIGHTENS THE RING rather than laying a second texture
    -- over it. UI-ActionButton-Border and ButtonHilight-Square are
    -- both SQUARE art, so either one over a round badge drew a
    -- boxy outline around the ring -- two borders at once.
    -- RING_ART is already gold, so these MULTIPLY it. Anything below
    -- 1 darkens the button's ring below the untinted tracked badge,
    -- which is backwards -- this one is the clickable one.
    shitList.__ringRest = { 1.12, 1.08, 0.92, 1 }
    shitList.__ringHot  = { 1.45, 1.38, 1.15, 1 }


    shitList:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if self.__preview then
            GameTooltip:AddLine("Test button")
            GameTooltip:AddLine("This is only a preview. Click it to "
                .. "put it away;", 0.8, 0.8, 0.8)
            GameTooltip:AddLine("it will not tag anyone.", 0.8, 0.8, 0.8)
            GameTooltip:Show()
            return
        end
        GameTooltip:AddLine("Adds to the Kill list")
        GameTooltip:AddLine("Tracks them, tags them Kill on Sight and",
            0.8, 0.8, 0.8)
        GameTooltip:AddLine("writes the date in your note for them.",
            0.8, 0.8, 0.8)
        GameTooltip:Show()
    end)
    shitList:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)
    -- Brighten on hover, so it confirms itself as clickable.
    local function tintRing(self, c)
        if self.ring then
            self.ring:SetVertexColor(c[1], c[2], c[3], c[4])
        end
    end
    tintRing(shitList, shitList.__ringRest)
    shitList:HookScript("OnEnter", function(self)
        tintRing(self, self.__ringHot)
    end)
    shitList:HookScript("OnLeave", function(self)
        tintRing(self, self.__ringRest)
    end)

    shitList:SetScript("OnClick", function(self)
        -- While it is only a test, clicking ends the test. It must
        -- NOT tag whoever happens to be targeted at the time.
        if self.__preview then
            Plate.SetButtonPreview(false)
            if PN.Options and PN.Options.SyncButtonPreview then
                pcall(PN.Options.SyncButtonPreview)
            end
            return
        end
        local name = PN.Data.UnitFullName("target")
        if type(name) ~= "string" or name == "" then return end
        pcall(PN.Portrait.Capture,name,nil)
        Plate.AddToShitList(name)
        Plate.RefreshMarker()
    end)

    shitList:Hide()
    Plate.PositionMarker()
    return shitList
end

--- Track them, tag them, and date-stamp the note. Returns true when
--- anything changed.
---
--- Separate from the click so it can be tested without a frame, and so
--- the menu could offer the same thing later.
function Plate.AddToShitList(name, realm)
    if type(name) ~= "string" or name == "" then return false end
    if PN.Tracking and PN.Tracking.IsSelf(name, realm) then return false end

    local changed = false
    if PN.Tracking and not PN.Tracking.Is(name, realm) then
        if PN.Tracking.Start(name, realm, true) then changed = true end
    end

    -- Two tags end up on them: Track and Kill on Sight.
    --
    -- Tracking IS a tag here (PN.Tags.TRACK, "Track"), so the call
    -- above has already applied one of the two. Only Kill on Sight is
    -- left to add, and only when it is not already on them.
    for _, tag in ipairs({ "Kill on Sight" }) do
        if PN.Data and PN.Data.HasTag and PN.Data.AddTag then
            local okHas, has = pcall(PN.Data.HasTag, name, realm, tag)
            if okHas and not has then
                if pcall(PN.Data.AddTag, name, realm, tag, true) then
                    changed = true
                end
            end
        end
    end

    -- "Added to the Kill list on <date> at <short time>", on the note's
    -- first free line. date() is the client's own clock, so this reads
    -- the same way the rest of the UI writes times.
    local stamp = ("Added to the Kill list on %s at %s")
        :format(date("%d/%m/%Y"), date("%H:%M"))
    if PN.Data and PN.Data.GetOrCreate then
        local okRec, rec = pcall(PN.Data.GetOrCreate, name, realm)
        if okRec and type(rec) == "table" then
            if not (PN.Sync and PN.Sync.NoteHasLine(rec.note, stamp)) then
                rec.note = PN.Sync and PN.Sync.AppendLine(rec.note, stamp)
                    or stamp
                PN.NoteRemoval.Touch(rec)
                changed = true
            end
        end
    end

    -- Straight over to Grudgekeeper, so the two lists stay in step
    -- without waiting for the next manual sync.
    if changed and PN.Sync and PN.Sync.PushGrudgekeeper
       and Settings().importGrudgekeeper then
        pcall(PN.Sync.PushGrudgekeeper)
    end

    if changed and PN.GuildTab and PN.GuildTab.Fill then
        pcall(PN.GuildTab.Fill)
    end
    return changed
end

--- Show or hide the marker for whoever is targeted now.
--- Show the one-click button on whoever is targeted, so it can be
--- looked at and placed without hunting down an enemy who is not
--- already tracked. Clicking it ends the test rather than tagging
--- anyone -- the test must not write to a real player's record.
function Plate.SetButtonPreview(on)
    if on then
        -- EnsureShitList returns nil when there is no target frame to
        -- hang it on, so the test simply cannot run then.
        if not EnsureShitList() then return nil end
        shitList.__preview = true
        Plate.PositionMarker()
        if marker then marker:Hide() end
        shitList:Show()
    elseif shitList then
        shitList.__preview = nil
        shitList:Hide()
    end
    Plate.RefreshMarker()
    return shitList
end

--- Is the test button up?
function Plate.ButtonPreviewShown()
    return (shitList and shitList.__preview and true) or false
end

function Plate.RefreshMarker()
    local cfg = Settings()

    -- The test button outranks the usual rules: it is up because the
    -- player asked to see it, not because of who is targeted. It must
    -- still be RE-SIZED here, though -- returning before
    -- PositionMarker meant the size slider did nothing while the
    -- preview was up, and only took effect once it was cycled off
    -- and on again.
    if shitList and shitList.__preview then
        if marker then marker:Hide() end
        Plate.PositionMarker()
        shitList:Show()
        return
    end

    -- Both badges live in the same spot and are mutually exclusive: the
    -- eye says "tracked", the button says "not tracked yet". Driving
    -- them from one place is what guarantees they are never both up.
    local function hideBoth()
        if marker then marker:Hide() end
        if shitList then shitList:Hide() end
    end

    if cfg.enabled == false then hideBoth() return end

    local okPlayer, isPlayer = pcall(UnitIsPlayer, "target")
    if not okPlayer or not isPlayer then hideBoth() return end

    local name = PN.Data.UnitFullName("target")
    if type(name) ~= "string" or name == "" then hideBoth() return end

    local tracked = PN.Tracking and PN.Tracking.Is
        and PN.Tracking.Is(name, nil)

    -- Enemy only, and only someone we could actually act on.
    local okAttack, hostile = pcall(UnitCanAttack, "player", "target")
    local enemy = okAttack and hostile and true or false
    local mine = PN.Tracking and PN.Tracking.IsSelf(name, nil)

    if tracked then
        if shitList then shitList:Hide() end
        if cfg.trackMarker == false then
            if marker then marker:Hide() end
            return
        end
        local m = EnsureMarker()
        if not m then return end
        Plate.PositionMarker()
        m:Show()
        return
    end

    if marker then marker:Hide() end

    -- Not tracked. An enemy gets the one-click button -- even when we
    -- already hold tags and a note for them, because what it offers is
    -- the tracking they do not have.
    if enemy and not mine and cfg.shitListButton ~= false then
        local b = EnsureShitList()
        if not b then return end
        Plate.PositionMarker()
        b:Show()
    elseif shitList then
        shitList:Hide()
    end
end

function Plate.Update()
    local cfg = Settings()

    if cfg.enabled == false or cfg.showOnNameplate == false then
        if holder then holder:Hide() end
        return
    end

    local okPlayer, isPlayer = pcall(UnitIsPlayer, "target")
    if not okPlayer or not isPlayer then
        if holder then holder:Hide() end
        return
    end

    local name = PN.Data.UnitFullName("target")
    local okName, realm = name ~= nil, nil
    if not okName or type(name) ~= "string" or name == "" then
        if holder then holder:Hide() end
        return
    end

    local tagNames = PN.Data.TagList(name, realm)
    if #tagNames == 0 then
        if holder then holder:Hide() end
        return
    end

    EnsureHolder()
    if not Anchor() then
        holder:Hide()
        return
    end

    holder:SetScale(cfg.nameplateScale or 1.0)

    local maxTags = math.max(1, cfg.nameplateMaxTags or 3)
    local shown, widest = 0, 0
    for i = 1, #holder.rows do holder.rows[i]:Hide() end

    for i = 1, math.min(#tagNames, maxTags) do
        local tagName = tagNames[i]
        local chip = GetChip(i)
        local color = PN.Tags.Color(tagName)

        chip.icon:SetTexture(PN.Tags.IconPath(tagName))
        chip.text:SetText(tagName)
        chip.text:SetTextColor(color.r, color.g, color.b)
        if PN.Skin and PN.Skin.ChipFace then
            chip.bg:SetVertexColor(0, 0, 0, 0.65)
        else
            chip.bg:SetColorTexture(0, 0, 0, 0.65)
        end

        local w = chip.text:GetStringWidth() + 20
        chip:SetWidth(w)
        chip:ClearAllPoints()
        -- LEFT edges aligned, not centres. Each chip is fitted to
        -- its own text, so centring them left a ragged stack: a
        -- short tag like "Track" sat inset from a long one like
        -- "Fair Looter" and read as a separate thing.
        chip:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, -(i - 1) * 17)
        chip:Show()

        widest = math.max(widest, w)
        shown = shown + 1
    end

    holder:SetSize(math.max(widest, 10), math.max(shown * 17, 10))
    holder:Show()
end
-- ---------------------------------------------------------------------------
-- Alerts
-- ---------------------------------------------------------------------------

--- Does this player carry any tag the user asked to be alerted about?
local function PendingTrack(name)
    local bridge=PN.GrudgekeeperBridge
    if not bridge or not bridge.PendingTrack then return false end
    local ok,tracked=pcall(bridge.PendingTrack,name)
    return ok and tracked
end

local function AlertTagFor(name, realm, hostile)
    local cfg = Settings()

    -- "Track" always alerts, friend or enemy, and is not subject to the
    -- alertFriendlyTags / alertEnemyTags lists below. Putting it there
    -- would mean ticking a box in two places to get the alert the user
    -- just asked for by name, which is not what "alert me on sight of
    -- this player" promises.
    if (PN.Tracking and PN.Tracking.Is and PN.Tracking.Is(name, realm)) or (hostile and PendingTrack(name)) then
        return (PN.Tags and PN.Tags.TRACK) or "Track"
    end

    local wanted = hostile and cfg.alertEnemyTags or cfg.alertFriendlyTags
    local on = hostile and cfg.alertEnemy or cfg.alertFriendly
    if not on or type(wanted) ~= "table" or #wanted == 0 then return nil end

    local have = {}
    for _, tagName in ipairs(PN.Data.TagList(name, realm)) do
        have[tagName:lower()] = tagName
    end
    for _, want in ipairs(wanted) do
        local match = have[tostring(want):lower()]
        if match then return match end
    end
    return nil
end

--- Fill in race, sex, class and level for someone we already track, so their
--- portrait and details sharpen just by running into them.
local function LearnUnit(unit)
    local okPlayer, isPlayer = pcall(UnitIsPlayer, unit)
    if not okPlayer or not isPlayer then return end
    local name = PN.Data.UnitFullName(unit)
    local okName, realm = name ~= nil, nil
    if not okName or type(name) ~= "string" or name == "" then return end
    local key=PN.Data.Key(name)
    if not PN.Data.Get(key) and not PN.Sync.GuildStore()[key] then return end
    local info=PN.Portrait.ReadUnit(unit)
    if info then
        PN.Data.RememberAppearance(name,realm,info)
        PN.Profiles.RefreshLists()
        if PN.Window and PN.Window.CurrentPlayer() and PN.Data.Key(PN.Window.CurrentPlayer())==key then
            PN.Window.RefreshProfile()
        end
    end
end

local function PublishSighting(cfg,name,tagName,hostile,nowLevel,source)
    local key = (PN.Data.Key(name)) or name
    local now = GetTime and GetTime() or 0
    -- Upgrade a visible indirect report when a local unit is confirmed.
    -- Keep its expiry, position and sound instead of announcing it twice.
    if not source and tagName==PN.Tags.TRACK then
        for _,n in ipairs(active) do
            if n.hint and PN.Data.Key(n.name)==key and n.expires>now then
                n.label,n.level,n.hint=tagName,nowLevel or n.level,nil
                Redraw()
                return
            end
        end
    end
    local throttle = cfg.alertThrottle or 60
    if lastAlert[key] and (now - lastAlert[key]) < throttle then return end
    for _,f in ipairs(slots) do
        if (priority[f.__threat] or 0)>0 and f:IsShown() and f.__who==name then return end
    end

    local seenLevel = PN.Profiles.Get(name).level

    local icon = PN.Tags and PN.Tags.IconPath
        and PN.Tags.IconPath(tagName) or nil
    local label=source and ("Tracking - "..source) or tagName
    local ok,shown=pcall(Plate.ShowAlert, name, label, nowLevel, seenLevel, icon, nil, nil, not hostile)
    if not ok or not shown then return end
    if source then shown.__notice.hint=true end
    lastAlert[key]=now
    if tagName ~= PN.Tags.TRACK then
        PN.Print(string.format("%s is here - %s", name, tagName))
    end

    -- The sound is a setting now, not one hardcoded raid warning.
    if cfg.alertSound and PN.AlertSound then
        pcall(PN.AlertSound.PlayChosen)
    end
end

-- Only validated hostile sightings may enter here. Indirect evidence
-- must never create a profile or be treated as a live unit or a cast.
function Plate.TrackedSighting(name,level,source)
    if not (PN.Tracking.Is(name) or PendingTrack(name)) or PN.Tracking.IsSelf(name) then return false end
    local cfg=Settings()
    if cfg.enabled and not AlertMutedHere() and not Plate.AlertPreviewShown() then
        PublishSighting(cfg,name,PN.Tags.TRACK,true,level,source)
    end
    return true
end

local function OpposingFaction(unit)
    if not UnitFactionGroup or not UnitExists or not UnitExists(unit) then return false end
    local mine=UnitFactionGroup("player")
    local theirs=UnitFactionGroup(unit)
    if issecretvalue and (issecretvalue(mine) or issecretvalue(theirs)) then return false end
    return (mine=="Alliance" and theirs=="Horde") or (mine=="Horde" and theirs=="Alliance")
end

local function MaybeAlert(unit, observedName, fresh)
    if AlertMutedHere() or Plate.AlertPreviewShown() then return end
    local cfg = Settings()
    if cfg.enabled == false then return end
    -- Tracking is per-player and explicit, so it is not gated behind the
    -- blanket friendly/enemy switches: this used to return before
    -- AlertTagFor ever ran, for anyone who had both of them off.
    if not (cfg.alertFriendly or cfg.alertEnemy
            or (PN.Tracking and PN.Tracking.Is)) then return end

    local okPlayer, isPlayer = pcall(UnitIsPlayer, unit)
    if not okPlayer or not isPlayer then return end

    -- Never alert on yourself. GuildGateDB is account-wide, so tracking
    -- an alt from another character leaves that alt tracked when you log
    -- into it -- and targeting yourself, or mousing over your own
    -- character, comes straight here. UnitIsUnit is the reliable test:
    -- comparing names fails because UnitName("player") answers the
    -- FIRST name only on this client.
    local okMe, isMe = pcall(UnitIsUnit, unit, "player")
    if okMe and isMe then return end

    local name = observedName or PN.Data.ContactName(unit)
    if type(name)~="string" or name=="" or name==UNKNOWN or name==UNKNOWNOBJECT then return end
    if UnitIsDeadOrGhost and UnitIsDeadOrGhost(unit) then return end
    -- A new plate, mouseover or target can identify a tracked opponent
    -- before the visibility and attack flags arrive. This exception is
    -- only for a tracking alert, never for threat logic or group sharing.
    local direct=fresh and (unit=="mouseover" or unit=="target" or unit:match("^nameplate%d+$"))
    local opposing=false
    if direct then
        local ok,other=pcall(OpposingFaction,unit)
        opposing=ok and other and not (UnitIsFriend and UnitIsFriend("player",unit))
    end
    local early=not observedName and UnitIsVisible and not UnitIsVisible(unit)
    if early and direct and not opposing then
        local key=PN.EnemyAlerts.DirectEnemy(unit)
        opposing=key and key==PN.Data.Key(name)
    end
    if early and not opposing then return end
    local realm

    -- Fallback for a client without UnitIsUnit, or a token that no
    -- longer resolves: match the name against our own characters.
    if PN.Tracking and PN.Tracking.IsSelf and PN.Tracking.IsSelf(name, realm) then
        return
    end


    local hostile = false
    local okHostile, canAttack = pcall(UnitCanAttack, "player", unit)
    if observedName or opposing or (okHostile and canAttack) or (UnitIsEnemy and UnitIsEnemy("player",unit)) then hostile = true end

    local tagName = AlertTagFor(name, realm, hostile)
    if not tagName or (early and tagName~=PN.Tags.TRACK) then return end

    local ok,level=pcall(UnitLevel,unit)
    if not ok or (issecretvalue and issecretvalue(level)) or type(level)~="number" or level<=0 then level=nil end
    PublishSighting(cfg,name,tagName,hostile,level)
end

-- ---------------------------------------------------------------------------
-- Events
-- ---------------------------------------------------------------------------

-- Nameplates move constantly, so the strip follows while it is shown.
follow = CreateFrame("Frame")
follow:Hide()
follow:SetScript("OnUpdate", function(self, elapsed)
    self.t = (self.t or 0) + elapsed
    if self.t < 0.05 then return end
    self.t = 0
    if holder and holder:IsShown() then Anchor() end
end)

local watcher = CreateFrame("Frame")
watcher:RegisterEvent("PLAYER_TARGET_CHANGED")
watcher:RegisterEvent("NAME_PLATE_UNIT_ADDED")
watcher:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
watcher:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
-- The strip is placed by coordinate now (see Anchor), so it never links
-- itself to a protected frame. Deferring the update out of the event is
-- still worth keeping: it does the repositioning work once per frame at
-- most, instead of on every event in a burst.
local pendingUpdate = false
local function UpdateSoon()
    if pendingUpdate then return end
    pendingUpdate = true
    local function run()
        pendingUpdate = false
        Plate.Update()
        if holder and holder:IsShown() then follow:Show() else follow:Hide() end
    end
    if C_Timer and C_Timer.After then
        C_Timer.After(0, run)
    else
        run()
    end
end

watcher:SetScript("OnEvent", function(_, event, unit)
    if event=="UPDATE_MOUSEOVER_UNIT" then unit="mouseover"
    elseif event=="PLAYER_TARGET_CHANGED" then unit="target" end
    if event=="NAME_PLATE_UNIT_REMOVED" then
        PN.EnemyAlerts.Check(event,unit)
    elseif type(unit)=="string" then
        local warned=PN.EnemyAlerts.Check(event,unit)
        if not warned then pcall(MaybeAlert,unit,nil,true) end
        pcall(LearnUnit,unit)
    end

    -- The eye over the portrait follows whoever is targeted.
    pcall(Plate.RefreshMarker)

    UpdateSoon()
end)

--- Redraw everything this module shows. Tracking calls it after a change.
--- Test accessor: drives the alert path for one unit token. The alert
--- was unreachable from a test, so the "never alert on yourself" guard
--- could not be checked.
function Plate.__MaybeAlert(unit) return MaybeAlert(unit) end
function Plate.AlertSighting(unit,name,fresh)
    pcall(MaybeAlert,unit,name,fresh)
end

function Plate.Refresh()
    pcall(Plate.RefreshMarker)
    if Plate.Update then pcall(Plate.Update) end
end

return Plate
