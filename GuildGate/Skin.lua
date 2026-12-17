-- GuildGate - the shared look
--
-- One place for the window styling, so the notes window, the search popup and
-- the settings panel are visibly the same addon rather than three different
-- ones. Modelled on this client's Professions panel: a portrait-framed outer
-- window, section cards with a warm border and a faint watermark illustration,
-- and gold section headings.
--
-- ON ATLASES: nothing on this client is guaranteed to have the art a retail
-- build would. SetAtlas returns false when the atlas is missing, so every
-- atlas here is tried and checked, never assumed. ForeverDungeonJournal does
-- the same thing throughout, which is where the pattern comes from. When no
-- candidate exists we draw the same shape ourselves, so the window still looks
-- deliberate instead of showing a missing-texture block.

local ADDON_NAME, PN = ...

PN.Skin = PN.Skin or {}
local Skin = PN.Skin

-- Palette, read off the Professions panel: warm brown ground, muted gold
-- borders, gold headings.
Skin.GOLD      = { 1.00, 0.82, 0.27 }
Skin.HEADING   = { 1.00, 0.78, 0.26 }
Skin.BODY      = { 0.86, 0.82, 0.74 }
-- Lifted from 0.62/0.57/0.49 when the cards gained the parchment grain:
-- against that warmer surface the old grey fell to 3.8:1, which is
-- thin for text people actually read (counts, hints, timestamps).
Skin.MUTED     = { 0.72, 0.67, 0.58 }
Skin.CARD_BG   = { 0.11, 0.09, 0.07, 0.92 }
Skin.CARD_EDGE = { 0.42, 0.33, 0.20, 1.00 }
Skin.WELL_BG   = { 0.05, 0.04, 0.03, 0.85 }

-- Dark ink, for text drawn ON the parchment panes. The colours above are
-- light text for a dark ground: on paper they measure about 1.2:1, which
-- is invisible. These are measured against the parchment art's own mean
-- and its lightest patch:
--   INK_HEADING  6.0:1 / 7.9:1
--   INK_BODY     8.9:1 / 11.7:1
--   INK_MUTED    5.1:1 / 6.7:1
Skin.INK_HEADING = { 0.35, 0.20, 0.02 }
Skin.INK_BODY    = { 0.16, 0.12, 0.08 }
Skin.INK_MUTED   = { 0.33, 0.27, 0.19 }

-- For text drawn on a HeaderBar. Brighter than before: the old
-- 1.00/0.88/0.55 was 11.7:1 on the bar but only 1.42:1 against the
-- parchment the bar's wash lets through, and that is what made the
-- headings look washed out. No flat colour clears 4.5:1 on BOTH a
-- 0.80 dark bar and light parchment, so these are paired with a
-- black shadow (Skin.BarInk) that the glyph is read against: 18:1
-- on the glyph edge, and the shadow itself is 11.5:1 on the paper.
Skin.BAR_HEADING = { 1.00, 0.98, 0.92 }
Skin.BAR_TEXT    = { 0.97, 0.94, 0.88 }

--- Paint a font string as text sitting ON a header bar.
--- The shadow is what makes this safe: the bar is a semi-transparent
--- wash, so some of the parchment behind it always shows through, and
--- light ink alone disappears into it.
function Skin.BarInk(fs, colour)
    if not fs then return fs end
    fs:SetTextColor(unpack(colour or Skin.BAR_HEADING))
    if fs.SetShadowColor then
        fs:SetShadowColor(0, 0, 0, 1)
        fs:SetShadowOffset(1, -1)
    end
    return fs
end

--- Walk up from a frame to see whether it sits on a parchment pane, so
--- text can pick ink that is readable against its own ground.
function Skin.OnPaper(frame)
    local f, depth = frame, 0
    while f and depth < 12 do
        if f.isPaper then return true end
        if not f.GetParent then return false end
        f = f:GetParent()
        depth = depth + 1
    end
    return false
end

local TOOLTIP_BORDER = "Interface\\Tooltips\\UI-Tooltip-Border"
local WHITE          = "Interface\\Buttons\\WHITE8X8"

-- Side-tab art, exactly as Baganator builds its bank tabs on this client:
-- a 64x64 SkillLineTab behind a 32x32 button, with CheckButtonHilight to
-- show which one is current.
local TAB_BG      = "Interface\\SpellBook\\SpellBook-SkillLineTab"
local TAB_SEL     = "Interface\\Buttons\\CheckButtonHilight"
local TAB_HILIGHT = "Interface\\Buttons\\ButtonHilight-Square"

-- Aged parchment for the note sheet. The game ships no tileable parchment
-- page (ProfessionsBook is a sprite sheet of progress-bar pieces, and
-- Grudgekeeper painted its own for the same reason), so this one is ours:
-- a seamless 256px tile generated for the addon.
Skin.PARCHMENT = "Interface\\AddOns\\GuildGate\\Media\\Parchment"

--- The card face: real paper grain, for the row cards in the lists.
--- A separate file from PARCHMENT above, which backs whole windows: this
--- one is cropped from the clean middle of the sheet and mirrored into a
--- seamless tile, so a row 42px tall shows grain rather than the torn
--- edge of a page.
Skin.CARD_PAPER = "Interface\\AddOns\\GuildGate\\Media\\CardParchment"
Skin.CHIP_BODY = "Interface\\AddOns\\GuildGate\\Media\\ChipBody"
Skin.CHIP_EDGE = "Interface\\AddOns\\GuildGate\\Media\\ChipEdge"

-- Rounds off a square icon in a portrait ring. Confirmed present on this
-- client: Portrait.lua already masks with it.
local PORTRAIT_MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"

--- Try an atlas, and say honestly whether it took.
--- Returns false both when SetAtlas is missing and when the atlas is unknown,
--- so callers can fall back without the texture being left broken.
-- Returns true only if the atlas really exists and was applied.
--
-- SetAtlas is not a reliable test on its own. Given a name this client does
-- not have, it neither errors nor returns false: it returns nil and quietly
-- clears the texture. The old check read `done ~= false`, and nil is not
-- false, so a missing atlas reported SUCCESS. Callers that fall back to an
-- icon file never got the chance, which is why the calendar button drew
-- nothing at all - every one of its four candidate atlases is absent here.
--
-- C_Texture.GetAtlasInfo is the real test and is what the other addons on
-- this client use. It is checked FIRST so a miss costs nothing; where it is
-- unavailable the old SetAtlas attempt stands in, now also rejecting nil.
function Skin.TryAtlas(tex, name, useSize)
    if not (tex and tex.SetAtlas and type(name) == "string") then return false end
    if C_Texture and C_Texture.GetAtlasInfo then
        local okInfo, info = pcall(C_Texture.GetAtlasInfo, name)
        if not okInfo or not info then return false end
    end
    local ok, done = pcall(tex.SetAtlas, tex, name, useSize)
    if not ok then return false end
    -- nil means "did nothing" on this client, so only an explicit true, or
    -- a build that returns nothing at all but has the atlas, counts.
    if done == false then return false end
    if done == nil and not (C_Texture and C_Texture.GetAtlasInfo) then
        -- No way to confirm: trust it only if the texture now reports one.
        if tex.GetAtlas then
            local okAtlas, applied = pcall(tex.GetAtlas, tex)
            if okAtlas and (applied == nil or applied == "") then return false end
        end
    end
    return true
end

--- Try several atlases in order and return the first that exists, or nil.
function Skin.FirstAtlas(tex, candidates, useSize)
    for _, name in ipairs(candidates) do
        if Skin.TryAtlas(tex, name, useSize) then return name end
    end
    return nil
end

local CARD_BACKDROP = {
    bgFile   = WHITE,
    edgeFile = TOOLTIP_BORDER,
    edgeSize = 12,
    insets   = { left = 3, right = 3, top = 3, bottom = 3 },
}

-- A ROW card: the same family as the section panel, but a lighter
-- edge so the corners read as rounded rather than heavily framed.
-- 14 is about a 7px radius at this art's scale -- clearly rounded,
-- still well short of a pill.
local ROW_BACKDROP = {
    bgFile   = WHITE,
    edgeFile = TOOLTIP_BORDER,
    edgeSize = 14,
    insets   = { left = 2, right = 2, top = 2, bottom = 2 },
}

--- A list row drawn as a softly rounded card.
---
--- Replaces the old flat texture plus four 1px edge strips, which gave
--- hard square corners.
---
--- The backdrop goes on a frame BEHIND the row, never a child of it:
--- a child frame draws above every texture AND font string of its
--- parent, so a panel parented to the row painted over the player's
--- name and washed the card out. Same trap as the header bar.
---
--- The row keeps its own children; this only supplies the card behind
--- them. Returns the panel, or nil on a client without backdrops, in
--- which case the caller's fallback texture stands in.
function Skin.RowPanel(row, inset)
    local pad = inset or 0
    local parent = row:GetParent() or row
    local panel = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    if not panel.SetBackdrop then return nil end

    panel:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -1)
    panel:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, pad)
    panel:SetBackdrop(ROW_BACKDROP)

    -- Behind the row, so the row's name, detail line and tag icons all
    -- draw on top of the card rather than under it.
    if row.GetFrameLevel and panel.SetFrameLevel then
        local lvl = row:GetFrameLevel() or 2
        panel:SetFrameLevel(math.max(0, lvl - 1))
    end

    -- The panel is a SIBLING of the row, not a child, so it does not
    -- inherit the row being hidden. Rows are pooled and hidden when
    -- the list is shorter than the pool, which left the card of every
    -- unused row on screen as an empty stripe.
    --
    -- OnShow/OnHide rather than hooking Show/Hide: these fire however
    -- the row is hidden, including when a parent is hidden or the row
    -- is hidden before any script is set.
    row:HookScript("OnShow", function() panel:Show() end)
    row:HookScript("OnHide", function() panel:Hide() end)
    if not row:IsShown() then panel:Hide() end

    row.panel = panel
    return panel
end

--- A section card: the bordered panel the Professions window groups things in.
--- `watermark` is an icon path drawn very faintly inside, which is what gives
--- that panel its depth. Pass nil for a plain card.
--- Dress a texture as one face of a rounded chip. The art is a 64px rounded
--- rectangle; nine-slice keeps the corners their true size however wide the
--- chip grows, instead of stretching them into an oval. Without slicing the
--- texture still reads as rounded, just softer on a wide chip.
--- CORNER is 10 of 64, which lands at roughly 3px on a 20px chip: a slight
--- curve, not a pill.
local CHIP_CORNER = 10
function Skin.ChipFace(texture, path)
    texture:SetTexture(path)
    if texture.SetTextureSliceMargins then
        pcall(texture.SetTextureSliceMargins, texture,
            CHIP_CORNER, CHIP_CORNER, CHIP_CORNER, CHIP_CORNER)
        if texture.SetTextureSliceMode and Enum and Enum.UITextureSliceMode then
            pcall(texture.SetTextureSliceMode, texture,
                Enum.UITextureSliceMode.Stretched)
        end
    end
    return texture
end

--- Lay the parchment grain over a card.
---
--- The sheet art is light (mean RGB about 216/195/156), which is right for
--- a note page in dark ink but wrong behind this addon's pale text. So it
--- is drawn tinted well down: the grain, stains and edge darkening all
--- still read, while the surface stays dark enough for the existing
--- heading, body, muted and class colours to keep their contrast.
---
--- BACKGROUND layer and inset by the border, so the card's own bronze edge
--- is left to draw itself.
--- A settings cog, for the top-right of a window.
---
--- The guild page has had one since 2.6; this is the same button, factored
--- out so every window wears an identical one rather than three hand-rolled
--- copies drifting apart. That one opens GUILD settings (officers only);
--- this opens the player's own settings, which anyone may change.
function Skin.SettingsCog(parent, x, y)
    local cog = CreateFrame("Button", nil, parent)
    cog:SetSize(22, 22)
    -- Left of the close button, anchored TO it rather than to the window
    -- corner: templates place their close button differently, and a fixed
    -- corner offset would land on top of it on some of them.
    if parent.skinClose then
        cog:SetPoint("RIGHT", parent.skinClose, "LEFT", x or -2, y or 0)
    else
        cog:SetPoint("TOPRIGHT", parent, "TOPRIGHT", x or -28, y or -8)
    end
    -- The portrait template paints its title bar above ordinary children.
    -- Put the gear above that bar alongside Close. The workshop atlas can
    -- report success yet leave a blank square on Forever.
    local closeLevel = parent.skinClose and parent.skinClose:GetFrameLevel() or 0
    cog:SetFrameLevel(math.max(parent:GetFrameLevel()+8, closeLevel+1))
    cog.art = cog:CreateTexture(nil, "OVERLAY")
    cog.art:SetAllPoints()
    cog.art:SetTexture("Interface\\Icons\\INV_Misc_Gear_01")
    cog.art:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    cog:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    cog:SetScript("OnClick", function()
        if PN.Options and PN.Options.Toggle then PN.Options.Toggle() end
    end)
    cog:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("GuildGate settings")
        GameTooltip:AddLine("Your own options: alerts, what shows where, "
            .. "and what the addon shares.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    cog:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return cog
end

function Skin.Parchmentise(card, alpha)
    if not card or not card.CreateTexture then return card end
    local grain = card:CreateTexture(nil, "BACKGROUND")
    grain:SetTexture(Skin.PARCHMENT, true, true)
    if grain.SetHorizTile then grain:SetHorizTile(true) end
    if grain.SetVertTile then grain:SetVertTile(true) end
    grain:SetPoint("TOPLEFT", card, "TOPLEFT", 3, -3)
    grain:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -3, 3)
    -- Dark warm tint. Not a grey: the point is aged leather, not dirt.
    -- Measured against this addon's own palette: body text lands at
    -- 5.3:1, headings 5.1:1 and muted 4.4:1 on the resulting surface.
    grain:SetVertexColor(0.18, 0.144, 0.103, alpha or 0.90)
    card.grain = grain
    return card
end

function Skin.Card(parent, watermark)
    local card = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    if card.SetBackdrop then
        card:SetBackdrop(CARD_BACKDROP)
        card:SetBackdropColor(unpack(Skin.CARD_BG))
        card:SetBackdropBorderColor(unpack(Skin.CARD_EDGE))
    end

    if watermark then
        -- Faint, desaturated and pushed to a corner, the way the profession
        -- cards do it. BACKGROUND layer so everything else sits over it.
        local mark = card:CreateTexture(nil, "BACKGROUND")
        mark:SetTexture(watermark)
        mark:SetAlpha(0.06)
        -- Interface icons bake a border into the outer edge of the image;
        -- without this crop it reads as a hard rectangle rather than art.
        mark:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        mark:SetPoint("RIGHT", card, "RIGHT", -8, 0)
        mark:SetDesaturated(true)
        card.watermark = mark

        -- Size it from the card rather than a fixed 96, so it stays square
        -- and never outgrows a short card. Re-run whenever the card resizes.
        local function FitWatermark()
            local h = card:GetHeight() or 0
            local w = card:GetWidth() or 0
            if h <= 0 or w <= 0 then return end
            -- Vertically centred on the right edge: it holds its place as
            -- the card grows, while staying clear of the controls on the
            -- left. Capped against the width so it never dominates.
            local size = math.min(h - 12, w / 3, 96)
            if size < 24 then
                mark:Hide()
            else
                mark:Show()
                mark:SetSize(size, size)
            end
        end
        card:HookScript("OnSizeChanged", FitWatermark)
        FitWatermark()
        card.FitWatermark = FitWatermark
    end

    return card
end

--- Paper the INSIDE of a section box: the ground its own rows sit on.
--- Not the page behind it, and not the rows themselves -- the cards stay
--- dark panels and read against this.
function Skin.PaperInset(card, inset)
    if not card or not card.CreateTexture then return card end
    local pad = inset or 4
    local paper = card:CreateTexture(nil, "BACKGROUND", nil, 1)

    -- STRETCHED to fill, not tiled.
    --
    -- Tiling a photographed sheet repeats its stains and creases on a
    -- grid, and the eye finds that grid immediately -- the bigger the
    -- panel, the more obviously it is the same scrap over and over.
    -- The art is 512x256, larger than any panel it is drawn in, so one
    -- copy covers the whole thing and no seam exists to notice.
    paper:SetTexture(Skin.CARD_PAPER)
    if paper.SetHorizTile then paper:SetHorizTile(false) end
    if paper.SetVertTile then paper:SetVertTile(false) end

    paper:SetPoint("TOPLEFT", card, "TOPLEFT", pad, -pad)
    paper:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -pad, pad)
    paper:SetVertexColor(1, 1, 1, 1)
    card.paper = paper
    card.isPaper = true
    return paper
end

--- A gold section heading at a card's top-left, like "Engineering".
--- Turn a list row into a card: parchment face, rounded edge, and a soft
--- shadow under it. One helper, because the player list, Services and
--- Needs all want the same card and three hand-rolled copies would drift
--- apart the first time one of them was adjusted.
---
--- Returns the face frame. Tint(row, hot) brightens it on hover.
---
--- inset is how far the card sits inside the row: a couple of pixels of
--- air on every side is what makes a list read as separate cards rather
--- than as one block with lines drawn on it.
function Skin.RowCard(row, inset)
    inset = inset or 2

    -- The shadow is its own frame BEHIND the face, nudged down and right.
    -- The game's rounded tooltip edge gives the soft falloff, so there is
    -- no blurred texture to ship or to stretch.
    local shadow = CreateFrame("Frame", nil, row, "BackdropTemplate")
    shadow:SetPoint("TOPLEFT", row, "TOPLEFT", inset + 2, -(inset + 3))
    shadow:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -(inset - 2), -(inset - 1))
    if shadow.SetFrameLevel then
        shadow:SetFrameLevel(math.max(0, (row:GetFrameLevel() or 1) - 1))
    end
    if shadow.SetBackdrop then
        shadow:SetBackdrop({
            bgFile = WHITE,
            edgeFile = TOOLTIP_BORDER,
            edgeSize = 12,
            insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        shadow:SetBackdropColor(0, 0, 0, 0.30)
        shadow:SetBackdropBorderColor(0, 0, 0, 0.20)
    end

    local face = CreateFrame("Frame", nil, row, "BackdropTemplate")
    face:SetPoint("TOPLEFT", row, "TOPLEFT", inset, -inset)
    face:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -inset, inset)
    if face.SetBackdrop then
        -- The card sits ON the parchment pane, so it must not be
        -- parchment itself: paper on paper disappears. A dark warm
        -- panel reads as a card laid on the sheet, and keeps the light
        -- text that every row already uses legible.
        face:SetBackdrop({
            bgFile = WHITE,
            edgeFile = TOOLTIP_BORDER,
            edgeSize = 12,
            insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        -- 0.78, not opaque: the parchment behind shows faintly through,
        -- which is what makes the card read as laid ON the sheet rather
        -- than punched out of it.
        face:SetBackdropColor(0.13, 0.10, 0.075, 0.78)
        face:SetBackdropBorderColor(0.52, 0.42, 0.26, 0.85)
    end

    row.cardShadow, row.cardFace = shadow, face

    row.Tint = function(self, hot)
        local f = self.cardFace
        if not (f and f.SetBackdropColor) then return end
        f:SetBackdropColor(hot and 0.19 or 0.13, hot and 0.15 or 0.10,
                           hot and 0.11 or 0.075, hot and 0.88 or 0.78)
        f:SetBackdropBorderColor(0.72, 0.58, 0.34, hot and 1.0 or 0.85)
    end

    return face
end

--- A bar across the top of a card for its title and controls to sit on.
--- Without one, a title and its search box floated on the page's own
--- ground and read as loose text rather than a header.
function Skin.HeaderBar(card, height)
    -- TEXTURES on the card, not a child frame.
    --
    -- As a frame this could not win: at the card's own level the
    -- card's parchment drew over it and the bar vanished; raised, it
    -- covered the title and checkboxes, which are children of the
    -- CARD and so sit above any frame below them. A texture has no
    -- such conflict -- the BORDER layer is above the parchment
    -- (BACKGROUND) and below every child frame, which is exactly
    -- where a backdrop belongs.
    local bar = CreateFrame("Frame", nil, card)
    bar:SetPoint("TOPLEFT", card, "TOPLEFT", 3, -3)
    bar:SetPoint("TOPRIGHT", card, "TOPRIGHT", -3, -3)
    bar:SetHeight(height or 26)

    local fill = card:CreateTexture(nil, "BORDER")
    fill:SetColorTexture(0, 0, 0, 0.80)
    fill:SetPoint("TOPLEFT", bar, "TOPLEFT", 0, 0)
    fill:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", 0, 0)
    bar.fill = fill

    -- A warm hairline along the bottom, so the bar has an edge to read
    -- against the paper rather than just stopping.
    local edge = card:CreateTexture(nil, "BORDER", nil, 1)
    edge:SetColorTexture(0.75, 0.62, 0.35, 0.45)
    edge:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 0, 0)
    edge:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", 0, 0)
    edge:SetHeight(1)
    bar.edge = edge

    -- Kept so callers that read the backdrop still work.
    bar.__backdropColor = { 0, 0, 0, 0.80 }

    card.headerBar = bar
    return bar
end

function Skin.CardTitle(card, text)
    local fs = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    fs:SetText(text or "")
    if card.headerBar then
        -- Light ink with a shadow: the bar is a dark fill, and the
        -- shadow keeps the glyphs legible at the edges of it.
        Skin.BarInk(fs, Skin.BAR_HEADING)
        -- TOP-left of the bar, not centred on it. Centred, the title
        -- sat level with the filter box and tick boxes on the same
        -- bar and read as one more control in the row.
        fs:SetPoint("TOPLEFT", card.headerBar, "TOPLEFT", 12, -7)
    else
        fs:SetTextColor(unpack(Skin.OnPaper(card)
            and Skin.INK_HEADING or Skin.HEADING))
        fs:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -9)
    end
    card.title = fs
    return fs
end

--- A sunken well, for anything the player types into or scrolls through.
function Skin.Well(parent)
    local well = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    if well.SetBackdrop then
        well:SetBackdrop(CARD_BACKDROP)
        well:SetBackdropColor(unpack(Skin.WELL_BG))
        well:SetBackdropBorderColor(0.30, 0.24, 0.16, 1)
    end
    return well
end

--- A sheet of parchment, for the note itself: the warm tiled fill the game's
--- own letters use, with a soft inner shadow so it reads as paper rather than
--- a flat brown rectangle. Text drawn on this wants a dark ink colour.
function Skin.Parchment(parent)
    local sheet = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    if sheet.SetBackdrop then
        sheet:SetBackdrop({
            bgFile   = Skin.PARCHMENT,
            edgeFile = TOOLTIP_BORDER,
            edgeSize = 12,
            tile     = true,
            tileSize = 256,
            insets   = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        -- The art already carries the tone, so no tint: white keeps it true.
        sheet:SetBackdropColor(1, 1, 1, 1)
        sheet:SetBackdropBorderColor(0.52, 0.42, 0.26, 1)
    end

    -- A faint vignette at the edges, which is what stops a tiled fill from
    -- looking like wallpaper.
    local shade = sheet:CreateTexture(nil, "BORDER")
    shade:SetTexture(WHITE)
    shade:SetPoint("TOPLEFT", sheet, "TOPLEFT", 4, -4)
    shade:SetPoint("BOTTOMRIGHT", sheet, "BOTTOMRIGHT", -4, 4)
    shade:SetColorTexture(0.35, 0.24, 0.10, 0.10)
    sheet.shade = shade

    return sheet
end

-- Ink, for writing on parchment. Near-black brown, not pure black.
Skin.INK      = { 0.16, 0.11, 0.06 }
Skin.INK_FADE = { 0.42, 0.33, 0.22 }

--- A thin divider rule. Caller sets the points and width.
function Skin.Divider(parent)
    local t = parent:CreateTexture(nil, "ARTWORK")
    t:SetTexture(WHITE)
    t:SetHeight(1)
    t:SetVertexColor(0.42, 0.33, 0.20, 0.55)
    return t
end

--- The outer window: portrait frame where the client has one, a drawn panel
--- where it does not.
function Skin.Window(name, parent, title, iconPath)
    local f
    for _, template in ipairs({ "PortraitFrameTemplate", "ButtonFrameTemplate", "BasicFrameTemplateWithInset" }) do
        local ok, created = pcall(CreateFrame, "Frame", name, parent or UIParent, template)
        if ok and created then f = created break end
    end

    if not f then
        f = CreateFrame("Frame", name, parent or UIParent, "BackdropTemplate")
        if f.SetBackdrop then
            f:SetBackdrop(CARD_BACKDROP)
            f:SetBackdropColor(0.08, 0.07, 0.06, 0.97)
            f:SetBackdropBorderColor(0.48, 0.40, 0.27, 1)
        end
    end

    if f.SetTitle then
        pcall(f.SetTitle, f, title)
    else
        local fs = f.TitleText or (f.TitleContainer and f.TitleContainer.TitleText)
        if not fs then
            fs = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            fs:SetPoint("TOP", f, "TOP", 0, -6)
        end
        fs:SetText(title)
        f.windowTitle = fs
    end

    if iconPath then
        local portrait = f.portrait or (f.PortraitContainer and f.PortraitContainer.portrait)
        if portrait then
            portrait:SetTexture(iconPath)
            -- A mask overrides SetTexCoord here, so do not set both: the crop
            -- would be ignored and the art would draw corner to corner, where
            -- the round ring cuts it. The icon file carries its own margin.
            portrait:SetTexCoord(0, 1, 0, 1)
            -- A MASK TEXTURE, not SetMask: SetMask is a Retail API
            -- that this client ignores, so the round crop never
            -- happened here either.
            if f.CreateMaskTexture and portrait.AddMaskTexture then
                local ok, mask = pcall(f.CreateMaskTexture, f)
                if ok and mask then
                    -- The client's own circle: a custom TGA is not
                    -- reliably accepted as a mask texture.
                    pcall(mask.SetTexture, mask,
                        "Interface/Masks/CircleMaskScalable",
                        "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
                    if not mask:GetTexture() then
                        pcall(mask.SetTexture, mask, PORTRAIT_MASK,
                            "CLAMPTOBLACKADDITIVE",
                            "CLAMPTOBLACKADDITIVE")
                    end
                    mask:SetAllPoints(portrait)
                    pcall(portrait.AddMaskTexture, portrait, mask)
                end
            end
        elseif f.SetPortraitToAsset then
            pcall(f.SetPortraitToAsset, f, iconPath)
        end
    end

    -- Every template spells the close button differently.
    local close = f.CloseButton or f.closeButton
        or (f.TitleContainer and f.TitleContainer.CloseButton)
        or (f.BorderBox and f.BorderBox.CloseButton)
    if not close then
        close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -3, -3)
    end
    close:SetScript("OnClick", function() f:Hide() end)
    f.skinClose = close

    f:EnableMouse(true)
    -- Raise this window above its siblings when it is shown or clicked.
    -- Without it two windows on the same strata interleave by creation
    -- order, so the one opened second can sit behind the first.
    if f.SetToplevel then pcall(f.SetToplevel, f, true) end
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)

    return f
end

--- A row of top tabs in the client's own style.
--- `onSelect` is called with the index that was clicked.
function Skin.Tabs(f, labels, onSelect, anchorY)
    local tabs = {}
    for i, label in ipairs(labels) do
        local tab
        local ok, created = pcall(CreateFrame, "Button",
            (f:GetName() or "PNFrame") .. "SkinTab" .. i, f, "PanelTopTabButtonTemplate")
        if ok and created then tab = created end
        if not tab then
            -- No template: a plain button still reads as a tab in a row.
            tab = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
            tab:SetSize(80, 22)
            tab.isPlain = true
        end
        tab:SetText(label)
        if not tab.isPlain and PanelTemplates_TabResize then
            pcall(PanelTemplates_TabResize, tab, 15, nil, 70)
            tab:SetScript("OnShow", function(self)
                pcall(PanelTemplates_TabResize, self, 15, nil, 70)
            end)
        end
        if i == 1 then
            tab:SetPoint("TOPLEFT", f, "TOPLEFT", 12, anchorY or -34)
        else
            tab:SetPoint("LEFT", tabs[i - 1], "RIGHT", 2, 0)
        end
        tab:SetScript("OnClick", function() onSelect(i) end)
        tabs[i] = tab
    end
    return tabs
end


--- A vertical strip of tabs down the window's right edge, the way the
--- Professions and spellbook panels do it. Each entry is { label, icon }.
--- Returns the buttons, for Skin.SelectTab.
function Skin.SideTabs(f, entries, onSelect, topOffset)
    local tabs = {}
    for i, entry in ipairs(entries) do
        local tab = CreateFrame("Button", nil, f)
        tab:SetSize(32, 32)

        -- The flared tab backing, sized and offset as Baganator does it.
        local bg = tab:CreateTexture(nil, "BACKGROUND")
        bg:SetTexture(TAB_BG)
        bg:SetSize(64, 64)
        bg:SetPoint("TOPLEFT", tab, "TOPLEFT", -3, 11)
        tab.Background = bg

        local icon = tab:CreateTexture(nil, "ARTWORK")
        icon:SetAllPoints()
        icon:SetTexture(entry.icon)
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        tab.Icon = icon

        local sel = tab:CreateTexture(nil, "OVERLAY")
        sel:SetTexture(TAB_SEL)
        sel:SetBlendMode("ADD")
        sel:SetAllPoints()
        sel:Hide()
        tab.SelectedTexture = sel

        tab:SetHighlightTexture(TAB_HILIGHT, "ADD")

        tab:SetPoint("TOPLEFT", f, "TOPRIGHT", -2, -(topOffset or 36) - (i - 1) * 42)

        tab.label = entry.label
        tab:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(self.label, unpack(Skin.GOLD))
            GameTooltip:Show()
        end)
        tab:SetScript("OnLeave", function() GameTooltip:Hide() end)
        tab:SetScript("OnClick", function() onSelect(i) end)

        tabs[i] = tab
        tabs.isSide = true
    end
    return tabs
end

--- Mark one tab of a row, or a side strip, as the selected one.
function Skin.SelectTab(tabs, index)
    for i, tab in ipairs(tabs) do
        if tab.SelectedTexture then
            -- Side tab: the lit backing says which one is current.
            tab.SelectedTexture:SetShown(i == index)
        elseif tab.isPlain then
            local fs = tab:GetFontString()
            if fs then
                if i == index then fs:SetTextColor(unpack(Skin.GOLD))
                else fs:SetTextColor(0.65, 0.65, 0.65) end
            end
        elseif i == index then
            pcall(PanelTemplates_SelectTab, tab)
        else
            pcall(PanelTemplates_DeselectTab, tab)
        end
    end
end

--- A dropdown of choices. `items` is a list of { text, value }; picking one
--- calls onPick(value, text). WowStyle1DropdownTemplate is what this client's
--- own panels use (Baganator and Auctionator both build theirs from it), but
--- it is pcall-guarded like everything else, falling back to a button that
--- cycles the same list so the control always works.
-- WowStyle1DropdownTemplate carries its label through OverrideText. SetText
-- exists but shows nothing, which left the control an empty black box.
local function DropText(dd, text)
    if dd.OverrideText then
        dd:OverrideText(text or "")
    elseif dd.SetText then
        dd:SetText(text or "")
    end
end

Skin.DropText = DropText

function Skin.Dropdown(parent, width, items, onPick, defaultText)
    local dd
    local ok, created = pcall(CreateFrame, "DropdownButton", nil, parent,
        "WowStyle1DropdownTemplate")
    if ok and created and created.SetupMenu then dd = created end

    if dd then
        dd:SetWidth(width or 160)
        dd:SetHeight(24)
        dd.pnItems = items
        dd:SetupMenu(function(_, root)
            for _, item in ipairs(dd.pnItems or {}) do
                root:CreateButton(item.text, function()
                    dd.pnValue, dd.pnText = item.value, item.text
                    DropText(dd, item.text)
                    onPick(item.value, item.text)
                end)
            end
        end)
        DropText(dd, defaultText or (items[1] and items[1].text) or "")
        dd.pnValue = items[1] and items[1].value
        dd.SetItems = function(self, list)
            self.pnItems = list
            local keep = nil
            for _, item in ipairs(list or {}) do
                if item.value ~= nil and item.value == self.pnValue then
                    keep = item.text
                    break
                end
            end
            DropText(self, keep or defaultText
                or (list and list[1] and list[1].text) or "")
            if not keep then self.pnValue = nil end
            if self.SetupMenu then
                self:SetupMenu(function(_, root)
                    for _, item in ipairs(self.pnItems or {}) do
                        root:CreateButton(item.text, function()
                            self.pnValue, self.pnText = item.value, item.text
                            DropText(self, item.text)
                            onPick(item.value, item.text)
                        end)
                    end
                end)
            end
        end
        return dd
    end

    -- No dropdown template: a button that cycles the same choices.
    dd = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    dd:SetSize(width or 160, 22)
    dd.pnItems = items
    dd.pnIndex = 1
    dd.pnValue = items[1] and items[1].value
    dd:SetText(defaultText or (items[1] and items[1].text) or "")
    dd:SetScript("OnClick", function(self)
        local list = self.pnItems or {}
        if #list == 0 then return end
        self.pnIndex = (self.pnIndex % #list) + 1
        local item = list[self.pnIndex]
        self.pnValue, self.pnText = item.value, item.text
        self:SetText(item.text)
        onPick(item.value, item.text)
    end)
    dd.SetItems = function(self, list)
        self.pnItems, self.pnIndex = list, 1
        if list[1] then self:SetText(list[1].text) end
    end
    return dd
end

--- A search field with placeholder text that clears itself on focus.
--- A multi-line text box, for anything longer than a line.
---
--- SearchBox is a single-line EditBox: fine for a filter, useless for a
--- description, because the text scrolls sideways out of view as you type
--- and you cannot read back what you wrote. This is the same visual
--- treatment with a real writing area - a bordered well, a scroll frame so
--- long text stays reachable, and the same grey placeholder.
---
--- Returns the EditBox itself, so GetText/SetText work exactly as they do
--- on a SearchBox and callers need no special case.
--- Room reserved to the right of a DetailBox for its scroll bar, which is
--- moved out of the writing area. Callers anchoring the well's RIGHT edge
--- should leave at least this much clear of whatever is beside it.
Skin.SCROLL_GUTTER = 18

function Skin.GoldBar(scroll, list)
    local parent = scroll:GetParent()
    -- A native slider handles dragging. Keep the hit area wider than the art.
    local bar = CreateFrame("Slider", nil, parent)
    scroll.goldBar = bar
    bar:SetOrientation("VERTICAL")
    bar:SetWidth(14)
    bar:SetPoint("TOPLEFT", scroll, "TOPRIGHT", 1, 0)
    bar:SetPoint("BOTTOMLEFT", scroll, "BOTTOMRIGHT", 1, 0)
    bar:SetValueStep(1)
    bar:EnableMouse(true)
    local rim = bar:CreateTexture(nil, "BACKGROUND")
    rim:SetPoint("TOPLEFT", bar, "TOPLEFT", 4, 0)
    rim:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", -4, 0)
    rim:SetColorTexture(0.41, 0.34, 0.24)
    local track = bar:CreateTexture(nil, "BORDER")
    track:SetPoint("TOPLEFT", rim, "TOPLEFT", 0.6, -0.6)
    track:SetPoint("BOTTOMRIGHT", rim, "BOTTOMRIGHT", -0.6, 0.6)
    track:SetColorTexture(0.08, 0.07, 0.07)
    local thumb = bar:CreateTexture(nil, "ARTWORK")
    thumb:SetSize(5, 16)
    thumb:SetColorTexture(0.77, 0.60, 0.34)
    bar:SetThumbTexture(thumb)
    bar:SetScript("OnEnter", function() thumb:SetColorTexture(1, 0.82, 0.43) end)
    bar:SetScript("OnLeave", function() thumb:SetColorTexture(0.77, 0.60, 0.34) end)
    bar:Hide()

    local updating, maximum = false, 0
    local function SyncBar()
        if updating then return end
        updating = true
        local visible, full = scroll:GetHeight(), list:GetHeight()
        maximum = math.max(0, full - visible)
        local offset = math.max(0, math.min(scroll:GetVerticalScroll(), maximum))
        if scroll:GetVerticalScroll() ~= offset then scroll:SetVerticalScroll(offset) end
        bar:SetShown(maximum > 0 and visible > 0)
        if bar:IsShown() then
            thumb:SetHeight(math.min(visible, math.max(12, visible * visible / full)))
            bar:SetMinMaxValues(0, maximum)
            bar:SetValue(offset)
        end
        updating = false
    end
    bar:SetScript("OnValueChanged", function(_, value)
        if not updating then scroll:SetVerticalScroll(value) end
    end)
    local function Wheel(_, delta)
        scroll:SetVerticalScroll(math.max(0,
            math.min(maximum, scroll:GetVerticalScroll() - delta * 48)))
        SyncBar()
    end
    for _, target in ipairs({scroll, bar}) do
        target:EnableMouseWheel(true)
        target:SetScript("OnMouseWheel", Wheel)
    end
    scroll:SetScript("OnVerticalScroll", SyncBar)
    scroll:SetScript("OnScrollRangeChanged", SyncBar)
    scroll:SetScript("OnShow", SyncBar)
    scroll.SyncGoldBar = SyncBar
    return SyncBar
end

function Skin.DetailBox(parent, placeholder, height)
    height = tonumber(height) or 72

    local well = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    well:SetHeight(height)
    if well.SetBackdrop then
        well:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
        })
        well:SetBackdropColor(0.04, 0.03, 0.03, 0.85)
        well:SetBackdropBorderColor(unpack(Skin.CARD_EDGE))
    end

    local scroll = CreateFrame("ScrollFrame", nil, well)
    scroll:SetPoint("TOPLEFT", well, "TOPLEFT", 6, -6)
    scroll:SetPoint("BOTTOMRIGHT", well, "BOTTOMRIGHT", -6, 6)

    -- Put the scroll bar OUTSIDE the writing area.
    --
    -- Leave the reserved gutter free for the shared slider.
    local box = CreateFrame("EditBox", nil, scroll)
    box:SetMultiLine(true)
    box:SetAutoFocus(false)
    box:SetFontObject("ChatFontNormal")
    box:SetTextColor(unpack(Skin.BODY))
    -- Width is set from the scroll frame once it has one; an unsized
    -- multi-line EditBox collapses and swallows its own text.
    box:SetWidth(1)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    scroll:SetScrollChild(box)
    Skin.GoldBar(scroll, box)
    well.scrollBar = scroll.goldBar
    box:SetScript("OnCursorChanged", function(_, _, y, _, h)
        local pos = scroll:GetVerticalScroll()
        local offset = math.max(0, -y)
        if offset < pos then scroll:SetVerticalScroll(offset)
        elseif offset + h > pos + scroll:GetHeight() then
            scroll:SetVerticalScroll(math.max(0, offset + h - scroll:GetHeight()))
        end
    end)

    local function FitWidth()
        local w = scroll:GetWidth()
        -- Never 0 or negative: an unsized multi-line EditBox collapses and
        -- swallows its own text.
        if w and w > 0 then box:SetWidth(w) end
    end
    scroll:SetScript("OnSizeChanged", FitWidth)
    well:SetScript("OnSizeChanged", FitWidth)
    FitWidth()

    local hint = well:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    hint:SetPoint("TOPLEFT", well, "TOPLEFT", 8, -7)
    hint:SetText(placeholder or "")
    box.hint = hint

    local function UpdateHint()
        local t = box:GetText()
        hint:SetShown((t == nil or t == "") and not box:HasFocus())
    end
    box:HookScript("OnTextChanged", UpdateHint)
    box:HookScript("OnEditFocusGained", UpdateHint)
    box:HookScript("OnEditFocusLost", UpdateHint)
    UpdateHint()

    -- Clicking anywhere in the well starts typing, not just the text itself.
    well:EnableMouse(true)
    well:SetScript("OnMouseDown", function() box:SetFocus() end)
    scroll:EnableMouse(true)
    scroll:SetScript("OnMouseDown", function() box:SetFocus() end)

    -- Returns BOTH: the caller positions and shows the well, and reads and
    -- writes text through the box. box.well is kept so a caller holding only
    -- the box can still reach its frame.
    box.well = well
    return box, well
end

function Skin.SearchBox(parent, placeholder)
    local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    box:SetAutoFocus(false)
    box:SetHeight(20)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)

    local hint = box:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    hint:SetPoint("LEFT", box, "LEFT", 4, 0)
    hint:SetPoint("RIGHT", box, "RIGHT", -4, 0)
    hint:SetJustifyH("LEFT")
    hint:SetWordWrap(false)
    hint:SetText(placeholder or "")
    box.hint = hint

    local function UpdateHint()
        local t = box:GetText()
        hint:SetShown((t == nil or t == "") and not box:HasFocus())
    end
    box:HookScript("OnTextChanged", UpdateHint)
    box:HookScript("OnEditFocusGained", UpdateHint)
    box:HookScript("OnEditFocusLost", UpdateHint)
    UpdateHint()

    return box
end

-- A clipped list with expandable rows. Set the child width before measuring
-- wrapped labels. Reveal the row only on a click, never during passive sync.
function Skin.ScrollList(parent, top, bottom, left, right)
    local scroll = CreateFrame("ScrollFrame", nil, parent)
    scroll:SetPoint("TOPLEFT", parent, "TOPLEFT", left or 10, -top)
    scroll:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -(right or 28), bottom)
    local list = CreateFrame("Frame", nil, scroll)
    list:SetSize(math.max(1, scroll:GetWidth()), 1)
    scroll:SetScrollChild(list)

    local SyncBar = Skin.GoldBar(scroll, list)
    scroll:HookScript("OnSizeChanged", function(_, width)
        if width > 0 then list:SetWidth(width) end
        SyncBar()
    end)
    function list:Finish(height)
        self:SetHeight(math.max(1, height))
        local visible = scroll:GetHeight()
        local offset = scroll:GetVerticalScroll()
        if self.focusRow and self.focusRow:IsShown() then
            local topY = self.focusRow.listY or 0
            local endY = topY + self.focusRow:GetHeight()
            offset = math.min(topY, math.max(offset, endY - visible))
        end
        self.focusRow = nil
        scroll:SetVerticalScroll(math.max(0, math.min(offset, height - visible)))
        SyncBar()
    end
    return list, scroll
end

function Skin.PlaceRow(row, y)
    row.listY = y
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", row:GetParent(), "TOPLEFT", 0, -y)
    row:SetPoint("TOPRIGHT", row:GetParent(), "TOPRIGHT", 0, -y)
    row:Show()
end

-- Constrain both edges on the same baseline. A RIGHT anchor paired
-- with TOPLEFT can stretch the text vertically as its parent grows.
function Skin.RowText(label, row, left, top, right, wrap)
    label:ClearAllPoints()
    label:SetPoint("TOPLEFT", row, "TOPLEFT", left, -top)
    label:SetPoint("TOPRIGHT", row, "TOPRIGHT", -right, -top)
    label:SetJustifyV("TOP")
    label:SetWordWrap(wrap)
    if label.SetNonSpaceWrap then label:SetNonSpaceWrap(wrap) end
    return math.max(1, math.ceil(label:GetStringHeight() or 0))
end

return Skin
