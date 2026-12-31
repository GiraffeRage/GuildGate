-- GuildGate - settings (/gate)

local ADDON_NAME, PN = ...

PN.Options = PN.Options or {}
local Options = PN.Options

local PANEL_W, PANEL_H = 460, 620
-- Usable width inside a card: panel, less the template inset, the
-- scrollbar, and the card border. Every widget measures from this.
local CONTENT_W = PANEL_W - 76
local CARD_W    = CONTENT_W - 8
local ADDON_ICON = "Interface\\AddOns\\GuildGate\\Media\\Icon64"
-- Watermarks: the faint illustration inside each card.
local MARK_GENERAL = "Interface\\Icons\\INV_Misc_Note_01"
local MARK_PLATE   = "Interface\\Icons\\Ability_Hunter_SniperShot"
local MARK_ALERT   = "Interface\\Icons\\Spell_Holy_Excorcism"
local MARK_GUILD   = "Interface\\Icons\\INV_Shirt_GuildTabard_01"
local panel
local controls = {}

local function Settings() return PN.Settings.Get() end

local function Refresh()
    if PN.Plate then PN.Plate.Update() end
    -- The marker is drawn by RefreshMarker, not Update, so without
    -- this its sliders did nothing until the target changed.
    if PN.Plate and PN.Plate.RefreshMarker then PN.Plate.RefreshMarker() end
    if PN.Search then PN.Search.ApplyButtonSettings() end
    if PN.GuildTab and PN.GuildTab.Refresh then PN.GuildTab.Refresh() end
end

local function Label(parent, text, size, template)
    local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontNormal")
    fs:SetText(text or "")
    if size then
        local f, _, flags = fs:GetFont()
        fs:SetFont(f, size, flags)
    end
    return fs
end

local function MakeCheckbox(parent, label, key, tip)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(24, 24)
    cb.text = cb:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    cb.text:SetPoint("LEFT", cb, "RIGHT", 4, 0)
    cb.text:SetText(label)
    cb:SetScript("OnClick", function(self)
        Settings()[key] = self:GetChecked() and true or false
        if key=="autoGrudgekeeper" and Settings()[key] then PN.GrudgekeeperBridge.Run(false) end
        Refresh()
    end)
    if tip then
        cb:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(label)
            GameTooltip:AddLine(tip, 0.8, 0.8, 0.85, true)
            GameTooltip:Show()
        end)
        cb:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
    cb.Load = function() cb:SetChecked(Settings()[key] and true or false) end
    return cb
end

local function MakeSlider(parent, label, key, minV, maxV, step, normalize)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(CARD_W - 24, 46)

    local title = Label(holder, label)
    title:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, 0)

    local slider = CreateFrame("Slider", nil, holder, "OptionsSliderTemplate")
    slider:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, -18)
    slider:SetWidth(CARD_W - 110)
    slider:SetMinMaxValues(minV, maxV)
    slider:SetValueStep(step)
    slider:SetObeyStepOnDrag(true)
    if slider.Low then slider.Low:SetText(tostring(minV)) end
    if slider.High then slider.High:SetText(tostring(maxV)) end
    if slider.Text then slider.Text:SetText("") end

    local box = CreateFrame("EditBox", nil, holder, "InputBoxTemplate")
    box:SetSize(56, 20)
    box:SetPoint("LEFT", slider, "RIGHT", 14, 0)
    box:SetAutoFocus(false)
    box:SetNumeric(false)        -- negatives must be typeable

    local busy = false
    local function Apply(v)
        if busy then return end
        busy = true
        v = normalize and normalize(v) or math.max(minV, math.min(maxV, v))
        Settings()[key] = v
        slider:SetValue(v)
        box:SetText(tostring(math.floor(v * 100 + 0.5) / 100))
        Refresh()
        busy = false
    end

    slider:SetScript("OnValueChanged", function(_, v) Apply(v) end)
    box:SetScript("OnEnterPressed", function(self)
        local v = tonumber(self:GetText())
        if v then Apply(v) else holder.Load() end
        self:ClearFocus()
    end)
    box:SetScript("OnEscapePressed", function(self)
        holder.Load(); self:ClearFocus()
    end)

    holder.slider, holder.box = slider, box
    holder.Load = function()
        local v = Settings()[key] or minV
        if normalize then v = normalize(v) end
        busy = true
        slider:SetValue(math.max(minV, math.min(maxV, v)))
        box:SetText(tostring(math.floor(v * 100 + 0.5) / 100))
        busy = false
    end
    return holder
end

--- A list of tags to alert on: pick from what exists, or type your own.
--- A paragraph of explanation, for a card whose controls need context.
---
--- Its height is MEASURED, not assumed: Place advances the layout by
--- GetHeight, and a frame left at its default height would let the next
--- control draw on top of the wrapped text.
local function MakeNote(parent, text)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetWidth(CARD_W - 24)

    local body = Label(holder, text, 11)
    body:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, 0)
    body:SetWidth(CARD_W - 28)
    body:SetJustifyH("LEFT")
    body:SetTextColor(unpack(PN.Skin.MUTED))
    if body.SetWordWrap then body:SetWordWrap(true) end

    local h = 14
    if body.GetStringHeight then
        local ok, got = pcall(body.GetStringHeight, body)
        if ok and type(got) == "number" and got > 0 then h = got end
    end
    holder:SetHeight(h + 2)
    holder.body = body
    return holder
end

local function MakeAlertList(parent, label, key, tip)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(CARD_W - 24, 52)

    local title = Label(holder, label, 12)
    title:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, 0)

    local current = Label(holder, "", 11)
    current:SetTextColor(0.65, 0.65, 0.7)
    current:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -3)
    current:SetJustifyH("LEFT")
    current:SetWidth(CARD_W - 44)

    local box = CreateFrame("EditBox", nil, holder, "InputBoxTemplate")
    box:SetSize(150, 20)
    box:SetAutoFocus(false)
    box:SetPoint("TOPLEFT", current, "BOTTOMLEFT", 6, -4)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)

    local function Redraw()
        local list = Settings()[key] or {}
        current:SetText(#list > 0 and table.concat(list, ", ") or "|cff808080none yet|r")
    end

    local add = CreateFrame("Button", nil, holder, "UIPanelButtonTemplate")
    add:SetSize(50, 22)
    add:SetPoint("LEFT", box, "RIGHT", 6, 0)
    add:SetText("Add")
    add:SetScript("OnClick", function()
        local text = box:GetText()
        if not text or text:match("^%s*$") then return end
        text = text:gsub("^%s+", ""):gsub("%s+$", "")
        local list = Settings()[key]
        for _, existing in ipairs(list) do
            if existing:lower() == text:lower() then box:SetText("") return end
        end
        list[#list + 1] = text
        box:SetText("")
        Redraw()
    end)
    box:SetScript("OnEnterPressed", function() add:Click() end)

    -- Pick from the tags that actually exist.
    local pick = CreateFrame("Button", nil, holder, "UIPanelButtonTemplate")
    pick:SetSize(60, 22)
    pick:SetPoint("LEFT", add, "RIGHT", 6, 0)
    pick:SetText("Pick")
    pick:SetScript("OnClick", function(self)
        if not (MenuUtil and MenuUtil.CreateContextMenu) then
            PN.Print("type the tag name instead.")
            return
        end
        MenuUtil.CreateContextMenu(self, function(_, root)
            for _, tagName in ipairs(PN.Data.KnownTags("both")) do
                root:CreateButton(PN.Tags.Decorate(tagName, 14), function()
                    local list = Settings()[key]
                    for _, existing in ipairs(list) do
                        if existing:lower() == tagName:lower() then return end
                    end
                    list[#list + 1] = tagName
                    Redraw()
                end)
            end
        end)
    end)

    local clear = CreateFrame("Button", nil, holder, "UIPanelButtonTemplate")
    clear:SetSize(56, 22)
    clear:SetPoint("LEFT", pick, "RIGHT", 6, 0)
    clear:SetText("Clear")
    clear:SetScript("OnClick", function()
        Settings()[key] = {}
        Redraw()
    end)

    -- The alert lists carry their explanation on the title itself.
    if tip then
        holder:EnableMouse(true)
        holder:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(label)
            GameTooltip:AddLine(tip, 0.8, 0.8, 0.85, true)
            GameTooltip:Show()
        end)
        holder:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end

    holder.Load = Redraw
    return holder
end

local function Build()
    if panel then return panel end

    -- The client's own panel look, with the addon icon in the portrait ring.
    panel = PN.Skin.Window("GuildGateOptions", UIParent, "GuildGate", ADDON_ICON)
    panel:SetSize(PANEL_W, PANEL_H)
    panel:SetPoint("CENTER")
    panel:SetFrameStrata("DIALOG")
    panel:Hide()
    tinsert(UISpecialFrames, "GuildGateOptions")

    local scroll = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
    if panel.Inset then
        scroll:SetPoint("TOPLEFT", panel.Inset, "TOPLEFT", 8, -8)
        scroll:SetPoint("BOTTOMRIGHT", panel.Inset, "BOTTOMRIGHT", -26, 8)
    else
        scroll:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, -34)
        scroll:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -32, 14)
    end

    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(CONTENT_W, 1)
    scroll:SetScrollChild(content)

    -- Each group of settings gets its own card, the way the Professions
    -- panel boxes up Engineering, Skinning and Cooking. Widgets are placed
    -- into whichever card is open, and the card closes itself to fit.
    local y = 0
    local card, cardTop

    local function EndCard()
        if not card then return end
        local height = math.max(y - cardTop + 4, 40)
        card:SetHeight(height)
        -- Continue from the card's actual bottom, then leave a clean gap, so
        -- consecutive cards never sit on each other's borders.
        y = cardTop + height + 10
    end

    local function BeginCard(titleText, watermark)
        EndCard()
        card = PN.Skin.Card(content, watermark)
        card:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
        card:SetWidth(CARD_W)
        PN.Skin.CardTitle(card, titleText)
        y = y + 30
        cardTop = y - 30
        return card
    end

    local function Place(w, gap)
        w:SetParent(card or content)
        w:SetPoint("TOPLEFT", card or content, "TOPLEFT", 12, -(y - (cardTop or 0)))
        y = y + (w:GetHeight() or 24) + (gap or 8)
        controls[#controls + 1] = w
        return w
    end

    BeginCard("General", MARK_GENERAL)
    Place(MakeCheckbox(content, "Enable GuildGate", "enabled"))
    Place(MakeCheckbox(content, "Add \"Player Note\" to the right-click menu", "showMenuEntry"))
    Place(MakeCheckbox(content, "Show tags beside the menu entry", "showTagsInMenu",
        "Their first few tags appear next to Player Note when you right-click them."))
    Place(MakeCheckbox(content, "Show the minimap button", "minimapShow"))

    BeginCard("Under the nameplate", MARK_PLATE)
    Place(MakeCheckbox(content, "Show tags under your target", "showOnNameplate",
        "Falls back to the target frame when the mob has no nameplate."))
    Place(MakeSlider(content, "Offset X", "nameplateOffsetX", -400, 400, 1))
    Place(MakeSlider(content, "Offset Y", "nameplateOffsetY", -400, 400, 1))
    Place(MakeSlider(content, "Size", "nameplateScale", 0.5, 2.0, 0.05))
    Place(MakeSlider(content, "How many tags at once", "nameplateMaxTags", 1, 6, 1))

    BeginCard("Alerts", MARK_ALERT)
    local alertsTop=cardTop
    local quiet=CreateFrame("Button",nil,content,"UIPanelButtonTemplate")
    quiet:SetSize(166,24)
    quiet:SetText("Use quieter alerts")
    quiet:SetScript("OnClick",function()
        local cfg=Settings()
        cfg.alertTargeted=false
        cfg.alertStealth=true
        cfg.alertStealthTargetOnly=true
        cfg.alertCastTargeted=true
        cfg.alertPerSpell,cfg.alertLateStealth=false,false
        cfg.alertPossibleStealth,cfg.alertStealthOnSight=false,false
        cfg.alertPet,cfg.alertDebuff,cfg.alertArrival=false,false,false
        cfg.alertCrowd,cfg.alertOutnumbered,cfg.alertReport=false,false,false
        Options.Load()
    end)
    controls.quietAlerts=Place(quiet,4)
    Place(MakeNote(content, "This preset warns only when an enemy targeting you enters stealth or starts a cast. You can adjust each option below."))
    local function WarningRow(kind,label,enabledKey,soundKey)
        local tip=kind=="stealth" and "Includes Stealth, Vanish, Cat Form Prowl, Shadowmeld and Invisibility. Set the repeat delay for each ability under Timing and position."
        local toggle=Place(MakeCheckbox(content,label,enabledKey,tip),2)
        controls[enabledKey]=toggle
        if kind=="stealth" then
            local filter=MakeCheckbox(content,"Only if that enemy is targeting me","alertStealthTargetOnly",
                "Skip the warning if WoW cannot confirm that the enemy is targeting you.")
            local row=CreateFrame("Frame",nil,content)
            row:SetSize(CARD_W-24,24)
            filter:SetPoint("LEFT",row,"LEFT",26,0)
            row.Load=function()
                filter:Load()
                local enabled=Settings().alertStealth
                filter:SetEnabled(enabled)
                filter.text:SetAlpha(enabled and 1 or 0.5)
            end
            toggle:HookScript("OnClick",row.Load)
            controls.alertStealthTargetOnly=filter
            Place(row,2)
        end
        local row=CreateFrame("Frame",nil,content)
        row:SetSize(CARD_W-24,26)
        local title=Label(row,"Sound")
        title:SetPoint("LEFT",row,"LEFT",28,0)
        local items=PN.AlertSound.Choices()
        for _,item in ipairs(items) do item.text,item.value=item.label,item.id end
        local drop=PN.Skin.Dropdown(row,182,items,function(id)
            Settings()[soundKey]=id
            if id~="none" then PN.AlertSound.Play(id) end
        end,"No sound")
        drop:SetPoint("LEFT",row,"LEFT",78,0)
        local preview=CreateFrame("Button",nil,row,"UIPanelButtonTemplate")
        preview:SetSize(82,22)
        preview:SetPoint("RIGHT",row,"RIGHT",0,0)
        preview:SetText("Preview")
        preview:SetScript("OnClick",function() PN.EnemyAlerts.Preview(kind) end)
        row.Load=function()
            local selected=Settings()[soundKey]
            for i,item in ipairs(items) do
                if item.value==selected then
                    drop.pnIndex,drop.pnValue,drop.pnText=i,selected,item.text
                    PN.Skin.DropText(drop,item.text)
                    break
                end
            end
        end
        row.drop,row.preview=drop,preview
        controls[soundKey]=row
        Place(row,10)
    end
    WarningRow("target","Warn as soon as an enemy targets me","alertTargeted","alertTargetSoundId")
    WarningRow("stealth","Warn when an enemy enters stealth","alertStealth","alertStealthSoundId")
    WarningRow("cast","Warn if an enemy targeting me starts casting","alertCastTargeted","alertCastSoundId")
    Place(MakeNote(content, "Includes channels. The enemy may be targeting you while casting on someone else. Cast warnings take priority over targeting, then stealth, then tracking. Two smaller alerts can appear for 60% of the normal duration."))
    local tracked=Place(MakeCheckbox(content,"Only warn about enemies I track","alertThreatTrackedOnly",
        "Applies to targeting, stealth and cast warnings only."))

    -- Highlight complete rows, including their labels, without intercepting clicks.
    local warnings=CreateFrame("Frame",nil,card)
    warnings:SetPoint("TOPLEFT",controls.alertTargeted,"TOPLEFT",0,0)
    warnings:SetPoint("BOTTOMRIGHT",controls.alertCastSoundId,"BOTTOMRIGHT",0,0)
    local trackedRow=CreateFrame("Frame",nil,card)
    trackedRow:SetPoint("TOPLEFT",tracked,"TOPLEFT",0,0)
    trackedRow:SetPoint("BOTTOMRIGHT",tracked.text,"BOTTOMRIGHT",2,-4)
    panel.alertGuide={scroll=scroll,top=alertsTop,warnings=warnings,quiet=quiet,tracked=trackedRow}

    BeginCard("Tracking and tag alerts", MARK_PLATE)
    Place(MakeCheckbox(content, "Alert me about tagged friendly players", "alertFriendly"))
    Place(MakeAlertList(content, "Friendly tags to alert on:", "alertFriendlyTags"), 12)
    Place(MakeCheckbox(content, "Alert me about tagged enemy players", "alertEnemy"))
    Place(MakeAlertList(content, "Enemy tags to alert on:", "alertEnemyTags"), 12)
    Place(MakeCheckbox(content, "Play a sound for tracking and tag alerts", "alertSound"))

    -- WHICH sound, and a way to hear it without waiting for a real
    -- alert -- picking one blind, then logging off to find out, is
    -- the thing this avoids.
    local soundRow = CreateFrame("Frame", nil, content)
    soundRow:SetSize(300, 26)
    local soundLabel = soundRow:CreateFontString(nil, "OVERLAY",
        "GameFontNormal")
    soundLabel:SetPoint("LEFT", soundRow, "LEFT", 0, 0)
    soundLabel:SetText("Alert sound")

    local soundItems = {}
    for _, sdef in ipairs(PN.AlertSound.Choices()) do
        soundItems[#soundItems + 1] = { text = sdef.label, value = sdef.id }
    end
    local soundDrop = PN.Skin.Dropdown(soundRow, 150, soundItems,
        function(value)
            PN.Settings.Get().alertSoundId = value
            -- Play it on pick: choosing is when you want to hear it.
            PN.AlertSound.Play(value)
        end)
    if soundDrop then
        soundDrop:SetPoint("LEFT", soundLabel, "RIGHT", 10, 0)
    end

    local playBtn = CreateFrame("Button", nil, soundRow,
        "UIPanelButtonTemplate")
    playBtn:SetSize(52, 22)
    playBtn:SetText("Play")
    if soundDrop then
        playBtn:SetPoint("LEFT", soundDrop, "RIGHT", 6, 0)
    else
        playBtn:SetPoint("LEFT", soundLabel, "RIGHT", 10, 0)
    end
    playBtn:SetScript("OnClick", function()
        local id = PN.Settings.Get().alertSoundId
            or PN.AlertSound.DEFAULT
        if not PN.AlertSound.Play(id) then
            -- "No sound" is a choice, not a failure; say which it is.
            local s = PN.AlertSound.ById(id)
            if s and not s.num and not s.kit then
                PN.Print("that setting plays no sound.")
            else
                PN.Print("could not play that sound.")
            end
        end
    end)

    soundRow.Sync = function()
        if not soundDrop or not soundDrop.SetText then return end
        local s = PN.AlertSound.ById(PN.Settings.Get().alertSoundId)
        pcall(soundDrop.SetText, soundDrop, s and s.label or "")
    end
    soundRow:Sync()
    controls.alertSoundRow = soundRow
    Place(soundRow, 10)
    BeginCard("Nearby enemy players", MARK_ALERT)
    controls.showNearbyEnemies = Place(MakeCheckbox(content, "Show nearby enemy players", "showNearbyEnemies", "Enables enemy and always-on nameplates and requests 45 yd. Turn off to restore your previous settings."))
    controls.showNearbyEnemies:HookScript("OnClick", function() PN.Nearby.Refresh() end)
    controls.nearbyLocalChat = Place(MakeCheckbox(content, "Show local chat sightings", "nearbyLocalChat",
        "Opposite-faction speech, yells and emotes show a hint. Tracked players also trigger your tracking alert. Speakers may be out of range."))
    controls.nearbyLocalChat:HookScript("OnClick", function() PN.Nearby.Refresh(true) end)
    Place(MakeNote(content, "Enables always-on enemy plates and requests 45 yd. Turn off to restore prior settings. Drag the header to move. Outside combat, click a row to target and ping. Last seen lasts 10 seconds."))
    BeginCard("Optional PvP alerts", MARK_ALERT)
    panel.extraTop=cardTop
    local function Extra(label,key,tip)
        local box=Place(MakeCheckbox(content,label,key,tip),5)
        controls[key]=box
        return box
    end
    Place(MakeNote(content,"Off by default. Nearby notices share one sound setting and show at most once every three seconds. Threat warnings keep priority."))
    Extra("Warn about new untracked enemies","alertArrival","Several new enemies at once share one notice.")
    Extra("Warn when an enemy pet appears","alertPet","Names the owner when confirmed. The owner may be farther away.")
    Extra("Warn about new enemy player debuffs","alertDebuff","Requires a known hostile source. Repeated damage ticks are ignored.")
    Extra("Warn when the enemy count reaches a limit","alertCrowd")
    controls.crowdThreshold=Place(MakeSlider(content,"Enemy count", "crowdThreshold",2,20,1,
        function(n) return math.max(2,math.min(20,math.floor(n+.5))) end))
    Extra("Warn when enemies outnumber my group","alertOutnumbered","Compares locally detected enemies with you and nearby living party or raid members. Requires at least two enemies.")
    local extraSound=CreateFrame("Frame",nil,content)
    extraSound:SetSize(CARD_W-24,26)
    Label(extraSound,"Notice sound"):SetPoint("LEFT",extraSound,"LEFT",0,0)
    local choices=PN.AlertSound.Choices()
    for _,item in ipairs(choices) do item.text,item.value=item.label,item.id end
    local drop=PN.Skin.Dropdown(extraSound,186,choices,function(id)
        Settings().alertExtraSoundId=id
        if id~="none" then PN.AlertSound.Play(id) end
    end,"No sound")
    drop:SetPoint("RIGHT",extraSound,"RIGHT",0,0)
    extraSound.Load=function()
        for i,item in ipairs(choices) do
            if item.id==Settings().alertExtraSoundId then
                drop.pnIndex,drop.pnValue,drop.pnText=i,item.id,item.label
                PN.Skin.DropText(drop,item.label)
            end
        end
    end
    extraSound.drop=drop
    controls.alertExtraSoundId=Place(extraSound)
    BeginCard("Party and raid sightings", MARK_ALERT)
    Place(MakeNote(content,"Share direct enemy plate sightings with your party, raid or instance group. Reports include name, class, level, map or zone and time. They expire after eight seconds."))
    Extra("Share my sightings with my party or raid","shareSightings")
    local accept=Extra("Receive reports from nearby members","receiveSightings","Reports about players you track use your tracking alert even when general report popups are off.")
    local pop=Extra("Show a popup for new group reports","alertReport","Controls reports about untracked players. Tracked players use your tracking alert.")
    local function syncReports()
        pop:SetEnabled(Settings().receiveSightings)
        pop.text:SetAlpha(Settings().receiveSightings and 1 or .5)
    end
    accept:HookScript("OnClick",function() syncReports(); PN.Nearby.Refresh(true) end)
    pop:HookScript("OnClick",syncReports)
    local loadPop=pop.Load
    pop.Load=function() loadPop();syncReports() end
    Place(MakeNote(content,"Reports are dimmed and cannot be targeted. They never count as local enemies or trigger threat warnings."))
    BeginCard("Cast and stealth options",MARK_ALERT)
    Extra("Use separate delays for each spell","alertPerSpell","Applies when casting warnings are on. A different spell can warn immediately.")
    controls.alertCastDelay=Place(MakeSlider(content,"Repeat delay per spell (3-60 seconds)","alertCastDelay",3,60,1,PN.Settings.StealthDelay))
    Extra("Warn when first seen in stealth","alertStealthOnSight","Requires a readable stealth or invisibility buff. Uses the stealth warning sound and repeat delay.")
    Extra("Warn about possible stealth","alertPossibleStealth","Show a separate, unconfirmed warning after a suspicious close disappearance. Skipped in targeting-only mode. Camera turns, deaths and multiple lost plates suppress it.")
    Extra("Extend late stealth checks to 5 seconds","alertLateStealth")
    Place(MakeNote(content,"A confirmed stealth cast can arrive after a player disappears. Extend the normal 1.5-second window to 5 seconds. Skipped in targeting-only mode."))
    BeginCard("Detection check",MARK_ALERT)
    panel.checkTop=cardTop
    local status=MakeNote(content,PN.Awareness.Diagnostics())
    status:SetHeight(94)
    status.Load=function() status.body:SetText(PN.Awareness.Diagnostics()) end
    controls.detection=Place(status,2)
    local check=CreateFrame("Button",nil,content,"UIPanelButtonTemplate")
    check:SetSize(140,24)
    check:SetText("Check again")
    check:SetScript("OnClick",status.Load)
    controls.checkDetection=Place(check)
    Place(MakeNote(content,"Nearby detection requests 45 yd for both ranges. WoW may limit the actual distance. Changes wait until combat ends."))
    BeginCard("Timing and position", MARK_ALERT)
    controls.alertStealthThrottle = Place(MakeSlider(content, "Stealth repeat delay (3-60 seconds)",
        "alertStealthThrottle", 3, 60, 1, PN.Settings.StealthDelay))
    Place(MakeNote(content, "Applies to the same enemy using the same ability. A different ability can warn immediately."))
    Place(MakeSlider(content, "Other alert repeat delay (seconds)", "alertThrottle", 5, 300, 5))
    Place(MakeSlider(content, "Seconds the alert stays on screen",
        "alertSeconds", 1, 30, 1))
    Place(MakeCheckbox(content, "Quiet in dungeons and raids",
        "alertMuteInstance",
        "Inside a dungeon or raid everyone near you is already on "
        .. "your screen, so the alert is only noise over the fight."))
    Place(MakeCheckbox(content, "Quiet in battlegrounds and arenas",
        "alertMuteBattleground",
        "The same, for battlegrounds and arenas, where enemy players "
        .. "are constant."))
    Place(MakeNote(content, "Outside combat, left-click a live alert to select the player and ping Attack for enemies or Assist for allies. Right-click to dismiss. Previews never target anyone."))

    -- The positioning example is draggable. Live alerts stay put.
    local moveBtn = CreateFrame("Button", nil, content,
        "UIPanelButtonTemplate")
    moveBtn:SetSize(210, 22)
    moveBtn:SetScript("OnClick", function()
        if PN.Plate.AlertPreviewShown() then
            PN.Plate.SetAlertPreview(false)
        else
            PN.Plate.SetAlertPreview(true)
        end
        moveBtn:Sync()
    end)
    moveBtn.Sync = function(self)
        if PN.Plate.AlertPreviewShown() then
            self:SetText("Done moving the alert")
        else
            self:SetText("Move the alert")
        end
    end
    moveBtn:Sync()
    controls.moveAlertBtn = moveBtn
    Place(moveBtn, 8)
    Place(MakeNote(content, "Drag the example where you want it. "
        .. "Click it, or this button, to put it away."))

    BeginCard("Tracking", MARK_ALERT)
    -- Tracking is turned on per player (right-click them, or the eye on
    -- their note), so there is no master switch here: a global "track
    -- people" box would be a second thing to tick for an alert the user
    -- already asked for by name. These are the presentation choices only.
    Place(MakeNote(content, "Right-click a player, or click the eye on "
        .. "their note, to be alerted when they are seen. Tracking is "
        .. "stored as a tag. Guild sharing can include this tag and player details."))
    Place(MakeCheckbox(content, "Badge over a tracked player's portrait",
        "trackMarker",
        "Marks the target frame when the player you are looking at is "
        .. "one you track."))
    -- Where the badge sits and how big it is. These drive BOTH badges
    -- -- the tracked one and the one-click button -- because the two
    -- share a spot and are never shown at once. The labels said "eye",
    -- which named only one of them and not the icon actually drawn.
    Place(MakeSlider(content, "Badge offset X", "trackMarkerOffsetX",
        -200, 200, 1))
    Place(MakeSlider(content, "Badge offset Y", "trackMarkerOffsetY",
        -200, 200, 1))
    Place(MakeSlider(content, "Badge size", "trackMarkerScale",
        0.5, 2.5, 0.05))
    Place(MakeNote(content, "These three apply to both badges: the one "
        .. "over a player you track, and the one-click button below."))
    Place(MakeCheckbox(content, "One-click button on enemies I do not track",
        "shitListButton",
        "Adds to the Kill list. The button appears on an enemy "
        .. "target you are not tracking. Clicking it tracks them, tags "
        .. "them Kill on Sight and dates your note for them."))

    -- The button only appears on an enemy you are NOT tracking, so
    -- there is no way to look at it on demand. This shows it on
    -- whoever is targeted; clicking it ends the test without tagging
    -- anyone.
    local testBtn = CreateFrame("Button", nil, content,
        "UIPanelButtonTemplate")
    testBtn:SetSize(210, 22)
    testBtn:SetScript("OnClick", function()
        PN.Plate.SetButtonPreview(not PN.Plate.ButtonPreviewShown())
        testBtn:Sync()
    end)
    testBtn.Sync = function(self)
        if PN.Plate.ButtonPreviewShown() then
            self:SetText("Hide the test button")
        else
            self:SetText("Show the button to test it")
        end
    end
    testBtn:Sync()
    controls.testButtonBtn = testBtn
    Place(testBtn, 8)
    Place(MakeCheckbox(content, "Search lists only players I track",
        "searchTrackedOnly",
        "The same box as \"tracked by me\" in the search window."))
    Place(MakeCheckbox(content, "\"Players we know\" lists only players I track",
        "guildOnlyTracked",
        "The same box as \"tracked by me\" on the guild page."))

    BeginCard("Guild", MARK_GUILD)
    Place(MakeCheckbox(content, "Send guild updates, including player sightings", "guildSync",
        "Share notes, listings, events and available player details. When you see someone with a shared Gate Note, the guild can see their latest known zone even if you have never written a note."))
    Place(MakeCheckbox(content, "Receive guild updates and proposals", "guildSyncReceive",
        "Turn this off to keep your own view fixed. Others can still read what you share."))
    Place(MakeCheckbox(content, "Share my Services listings", "servicesSync"))
    Place(MakeCheckbox(content, "Share my Needs listings", "needsSync"))
    Place(MakeCheckbox(content, "A tab on the guild window", "guildWindowTab",
        "Adds a tab to the guild window showing every service the guild offers."))
    -- The guild-wide settings used to be a card here. They moved to
    -- the officer window (the cog on the guild page): they are not
    -- personal settings, and this panel is the one every member opens.
    -- One line left behind so an officer looking here knows where they
    -- went, shown only to someone who can actually open that window.
    if PN.Ranks and PN.Ranks.IsOfficer then
        local moved = MakeNote(content, "Guild-wide settings -- the page "
            .. "heading and its font -- are in the officer "
            .. "window, behind the cog on the guild page.")
        moved.Sync = function(self)
            if PN.Ranks.IsOfficer() then self:Show() else self:Hide() end
        end
        moved:Sync()
        controls.movedNote = moved
        Place(moved)
    end

    -- Grudgekeeper. A PERSONAL setting: it reads and writes your own
    -- Grudgekeeper saved variables, nobody else's, so it belongs in
    -- this panel rather than the officer window.
    --
    -- Offered only to someone who actually has Grudgekeeper. GuildGate
    -- does not depend on it, and showing these to everyone advertises
    -- an addon most players will not have.
    if PN.Sync and PN.Sync.HasGrudgekeeper and PN.Sync.HasGrudgekeeper() then
        BeginCard("Grudgekeeper", MARK_ALERT)
        Place(MakeNote(content, "Import tracked players, notes and available player details at login and every 30 seconds outside combat. Imported notes stay local. Shared Gate Notes can include player details."))
        Place(MakeCheckbox(content, "Automatically import from Grudgekeeper", "autoGrudgekeeper"))
        Place(MakeCheckbox(content, "Send tracked players back when supported", "importGrudgekeeper"))

        local gkBtn = CreateFrame("Button", nil, content,
            "UIPanelButtonTemplate")
        gkBtn:SetSize(210, 22)
        gkBtn:SetText("Sync with Grudgekeeper now")
        gkBtn:SetScript("OnClick", function()
            local pulled, pushed, reason = PN.Sync.SyncGrudgekeeper()
            if reason then
                PN.Print(reason)
            else
                PN.Print(("Grudgekeeper: %d brought in, %d sent over.")
                    :format(pulled or 0, pushed or 0))
            end
            if PN.GuildTab and PN.GuildTab.Fill then pcall(PN.GuildTab.Fill) end
        end)
        Place(gkBtn, 8)
    end

    EndCard()

    -- Reset sits outside the cards: it is about the whole panel, not a group.
    local resetBtn = CreateFrame("Button", nil, content, "UIPanelButtonTemplate")
    resetBtn:SetSize(150, 22)
    resetBtn:SetText("Reset to defaults")
    resetBtn:SetScript("OnClick", function()
        PN.Settings.ResetToDefaults()
        Options.Load()
    end)
    resetBtn:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
    y = y + 32

    content:SetHeight(y + 20)
    panel:SetScript("OnShow", function() Options.Load() end)
    Options.panel = panel
    return panel
end

function Options.AlertGuide()
    local f=Build()
    return f,f.alertGuide
end

--- The panel and every control on it. Tests only, mirroring
--- Search.__Window and Window.__Panes.
function Options.__Panel() return panel, controls end

function Options.Load()
    if not panel then return end
    for _, widget in ipairs(controls) do
        if widget.Load then widget.Load() end
    end
    -- Re-read guild rank on every open: the guild privileges are false
    -- until the roster arrives, so a note that depends on rank would
    -- otherwise never appear for an officer who opened Options early.
    if controls.movedNote and controls.movedNote.Sync then
        controls.movedNote:Sync()
    end
    -- The example can be dismissed by clicking it, away from this
    -- panel, so the button's label is re-read on every open.
    if controls.moveAlertBtn and controls.moveAlertBtn.Sync then
        controls.moveAlertBtn:Sync()
    end
    if controls.testButtonBtn and controls.testButtonBtn.Sync then
        controls.testButtonBtn:Sync()
    end
    if controls.alertSoundRow and controls.alertSoundRow.Sync then
        controls.alertSoundRow:Sync()
    end
end

--- Let the alert's example tell the button to re-read its label when
--- the player clicks the example away instead of the button.
function Options.SyncAlertButton()
    if controls.moveAlertBtn and controls.moveAlertBtn.Sync then
        controls.moveAlertBtn:Sync()
    end
end

--- Same, for the one-click button's test: it can be dismissed by
--- clicking the button itself, away from this panel.
function Options.SyncButtonPreview()
    if controls.testButtonBtn and controls.testButtonBtn.Sync then
        controls.testButtonBtn:Sync()
    end
end

function Options.Toggle()
    Build()
    if panel:IsShown() then panel:Hide() else panel:Show() end
end

-- ---------------------------------------------------------------------------
-- Slash commands
-- ---------------------------------------------------------------------------

SLASH_GUILDGATE1 = "/gate"
SLASH_GUILDGATE2 = "/guildgate"
-- Do NOT write to the SlashCmdList global, not even "SlashCmdList or {}".
-- Assigning the global marks the table itself as ours, and every addon's
-- slash commands live in it. Blizzard's chat parser reads SlashCmdList to
-- run any macro, so our taint spread into /ping and /target macros and the
-- game blocked SetRaidTarget(), blaming GuildGate - which is what the
-- "blocked from an action only available to the Blizzard UI" popup was.
-- Confirmed in Logs/taint.log, 2026-12-11.
--
-- Adding a KEY to the table is fine; replacing the table is not. The game
-- always creates SlashCmdList before addons load, so the fallback was
-- never needed anyway.
SlashCmdList.GUILDGATE = function(message)
    local cmd, rest = (message or ""):match("^%s*(%S*)%s*(.-)%s*$")
    cmd = (cmd or ""):lower()

    if cmd == "" or cmd == "config" or cmd == "options" then
        Options.Toggle()
    elseif cmd == "search" or cmd == "find" then
        PN.Search.Toggle()
        if rest ~= "" and PN.Search.window then
            PN.Search.window.box:SetText(rest)
        end
    elseif cmd == "whytrack" then
        -- Diagnostic: say exactly what the addon sees when you toggle
        -- tracking on your current target. Tracking state IS the Track
        -- tag, so when the two disagree this prints which step broke.
        local unit = "target"
        local okP, isP = pcall(UnitIsPlayer, unit)
        if not (okP and isP) then
            PN.Print("Target a player first, then repeat the tracking check.")
            return
        end
        local okN, name, realm = pcall(UnitName, unit)
        PN.Print(("UnitName(target) = %s / realm %s")
            :format(tostring(name), tostring(realm)))
        PN.Print(("my full name     = %s  (UnitName('player') = %s)")
            :format(tostring(PN.MyFullName and PN.MyFullName()),
                    tostring(UnitName("player"))))
        if not (okN and name) then return end
        local key = PN.Data and PN.Data.Key and PN.Data.Key(name, realm)
        PN.Print(("stored key       = %s"):format(tostring(key)))
        PN.Print(("IsSelf           = %s  (refuses to track you)")
            :format(tostring(PN.Tracking.IsSelf(name, realm))))
        PN.Print(("has Track tag    = %s")
            :format(tostring(PN.Data.HasTag(name, realm, "Track"))))
        PN.Print(("Tracking.Is      = %s")
            :format(tostring(PN.Tracking.Is(name, realm))))
        local before = PN.Data.HasTag(name, realm, "Track")
        PN.Tracking.Toggle(name, realm, false)
        local after = PN.Data.HasTag(name, realm, "Track")
        PN.Print(("after a toggle   = tag %s -> %s  %s")
            :format(tostring(before), tostring(after),
                    (before ~= after) and "(changed, working)"
                                       or "(UNCHANGED - this is the bug)"))
    elseif cmd == "reset" then
        -- Destructive, so it takes a second word. Settings are kept; this
        -- clears collected data only.
        if rest == "confirm" then
            local players, mine, authors, needs, needAuthors = PN.Data.WipeAll()
            if PN.Window and PN.Window.RefreshGuild then pcall(PN.Window.RefreshGuild) end
            if PN.GuildTab and PN.GuildTab.Refresh then pcall(PN.GuildTab.Refresh) end
            if PN.Search and PN.Search.Refresh then pcall(PN.Search.Refresh) end
            PN.Print(string.format(
                "cleared: %d player(s), %d of my service(s), %d guild service author(s), %d need(s), %d guild need author(s). Settings kept.",
                players, mine, authors, needs, needAuthors))
            PN.Print("|cffffd100Reload the interface or log out to save the reset.|r")
        else
            PN.Print("|cffff6060This clears every note, tag, service and need you have collected.|r")
            PN.Print("Settings are kept. Type |cffffd100/gate reset confirm|r to go ahead.")
        end
    elseif cmd == "events" or cmd == "calendar" then
        -- The calendar had no command, though it is one of the four main
        -- surfaces and every other one has had a word since 2.6.
        if PN.CalendarPane and PN.CalendarPane.Toggle then
            PN.CalendarPane.Toggle()
        end
    elseif cmd == "items" then
        if PN.Items and PN.Items.Report then PN.Items.Report() end
    elseif cmd == "needs" then
        if rest == "report" then
            if PN.Needs and PN.Needs.Report then PN.Needs.Report() end
        else
            PN.Window.OpenNeeds()
        end
    elseif cmd == "services" then
        if rest == "report" then
            if PN.Services and PN.Services.Report then PN.Services.Report() end
        else
            PN.Window.OpenServices()
        end
    elseif cmd == "note" then
        if rest == "" then
            PN.Print("Right-click a player's portrait and choose Player Note.")
        else
            PN.Window.OpenForPlayer(rest, nil, false)
        end
    elseif cmd == "import" then
        local count, reason = PN.Sync.ImportGrudgekeeper()
        PN.Print(count and count > 0
            and string.format("imported %d note(s) from Grudgekeeper.", count)
            or (reason or "nothing to import."))
    elseif cmd == "guildtab" then
        if PN.GuildTab and PN.GuildTab.Report then PN.GuildTab.Report() end
    elseif cmd == "sync" then
        PN.Sync.RequestAll()
        PN.Print("asked the guild for their notes.")
    elseif cmd == "defaults" then
        -- Was a second `cmd == "reset"` branch, which an elseif chain can
        -- never reach: "reset" above already matched. Restoring default
        -- settings therefore had no way to run at all. It is a different
        -- job from "reset" (which clears collected DATA and keeps
        -- settings), so it gets a word of its own.
        PN.Settings.ResetToDefaults()
        PN.Print("settings reset to defaults.")
        Options.Load()
        if PN.Window and PN.Window.ApplySettings then pcall(PN.Window.ApplySettings) end
        if PN.Search and PN.Search.ApplyButtonSettings then
            pcall(PN.Search.ApplyButtonSettings)
        end
    else
        PN.Print("Right-click your portrait and choose |cffffd100My Services and Needs|r to manage listings.")
        PN.Print("Right-click another player's portrait for |cffffd100Player Note|r or |cffffd100Tags|r.")
        PN.Print("Click the GuildGate minimap button to search or right-click it for settings. Open the guild page for the calendar.")
    end
end

return Options
