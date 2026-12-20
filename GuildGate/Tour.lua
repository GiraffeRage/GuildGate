-- GuildGate's one-time introduction. The account-wide marker lives outside
-- resettable preferences. Only advance it after the welcome panel is visible.
local _, PN = ...
local Tour = {}
PN.Tour = Tour
local panel, glow, steps, index
local openedSearch, openedGuild, priorPane
local function Combat()
    return InCombatLockdown and InCombatLockdown()
end

local openedPage, portraitGlow
local function LeavePage()
    local f = PN.Window.frame
    if openedPage and f and (f.activeTab == 3 or f.activeTab == 4) then f:Hide() end
    openedPage = nil
end

-- Never replace another player's open note or switch away from a draft.
local function PersonalTab(tab)
    local f = PN.Window.frame
    if not f or not f:IsShown() then
        if tab == 4 then PN.Window.OpenNeeds() else PN.Window.OpenServices() end
        f = PN.Window.frame
        openedPage = true
    elseif f.activeTab ~= 3 and f.activeTab ~= 4 then
        openedPage = nil
        return
    end
    if openedPage and f.activeTab ~= tab then PN.Window.ShowPane(tab) end
    return f.gateTabs[tab]
end

local function Finish()
    LeavePage()
    glow:Hide()
    portraitGlow:Hide()
    if openedSearch and PN.Search.window then PN.Search.window:Hide() end
    openedSearch = nil
    local view = PN.GuildTab.View()
    if priorPane and view and view:IsVisible() then view.ShowPane(priorPane) end
    if openedGuild and not Combat() and CommunitiesFrame and CommunitiesFrame:IsShown() then
        if HideUIPanel then HideUIPanel(CommunitiesFrame)
        elseif ToggleGuildFrame then ToggleGuildFrame() end
    end
    openedGuild, priorPane = nil, nil
end

local function SearchTarget(key)
    if not PN.Search.window or not PN.Search.window:IsShown() then
        PN.Search.Toggle()
        openedSearch = true
        PN.Search.window.box:ClearFocus()
    end
    return PN.Search.window[key]
end

local function GuildTarget(key)
    if openedSearch and PN.Search.window then PN.Search.window:Hide() end
    local wasOpen = CommunitiesFrame and CommunitiesFrame:IsShown()
    local view = PN.GuildTab.OpenForTour()
    if not wasOpen and CommunitiesFrame and CommunitiesFrame:IsShown() then openedGuild = true end
    if not view or not view:IsVisible() then return end
    if not priorPane then priorPane = view.pane end
    if view.paneTabs[key] then
        if view.pane ~= key then view.ShowPane(key) end
        return view.paneTabs[key]
    end
    return view[key]
end

local function Outline(frame, target)
    frame:Hide()
    frame:ClearAllPoints()
    if not target or not target:IsVisible() then return end
    if frame == portraitGlow then
        -- Keep the guide independent of protected unit frame anchors.
        local x, y = target:GetCenter()
        if not x or not y then return end
        local owner = target.GetEffectiveScale and target or target:GetParent()
        local scale = owner:GetEffectiveScale() / UIParent:GetEffectiveScale()
        frame:SetSize(target:GetWidth()*scale+8, target:GetHeight()*scale+8)
        frame:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x*scale, y*scale)
    else
        frame:SetPoint("TOPLEFT", target, "TOPLEFT", -3, 3)
        frame:SetPoint("BOTTOMRIGHT", target, "BOTTOMRIGHT", 3, -3)
    end
    frame:Show()
end

local function PortraitTarget(key)
    if key == "mine" then return _G.PlayerFramePortrait or _G.PlayerFrame end
    if key == "enemy" then return _G.GuildGateShitList end
    if UnitIsPlayer and UnitIsPlayer("target") and not UnitIsUnit("player", "target") then
        return _G.TargetFramePortrait or _G.TargetFrame
    end
end

-- Passive menu examples work even when no other player is targeted.
local function Examples()
    local function card(h)
        local f = CreateFrame("Frame", nil, panel, "BackdropTemplate")
        f:SetSize(290,h)
        f:SetBackdrop({bgFile="Interface\\Buttons\\WHITE8X8",
            edgeFile="Interface\\Buttons\\WHITE8X8", edgeSize=1})
        f:SetBackdropColor(0.018,0.014,0.01,0.95)
        f:SetBackdropBorderColor(0.44,0.33,0.18,1)
        f:Hide()
        return f
    end
    local function label(parent, text, x, y, r,g,b)
        local t = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        t:SetPoint("TOPLEFT",parent,"TOPLEFT",x,-y)
        t:SetTextColor(r or 1,g or 1,b or 1)
        t:SetText(text)
    end
    local function row(parent,y,h)
        local f = CreateFrame("Frame", nil, parent)
        f:SetPoint("TOPLEFT",parent,"TOPLEFT",14,-y)
        f:SetSize(262,h)
        return f
    end
    local mine = card(68)
    label(mine,"GuildGate",16,10,unpack(PN.Skin.GOLD))
    mine.mine = row(mine,32,22)
    label(mine.mine,"My Services and Needs",5,4,0.4,0.8,1)

    local menu = card(168)
    label(menu,"GuildGate",16,10,unpack(PN.Skin.GOLD))
    menu.note = row(menu,31,20)
    label(menu.note,"Player Note",5,3)
    menu.tags = row(menu,59,20)
    label(menu.tags,"Tags",5,3)
    label(menu.tags,">",244,3,unpack(PN.Skin.GOLD))
    label(menu,"Alert me on sight of this player",19,89,0.76,0.64,0.85)
    menu.current = row(menu,113,42)
    for i, tag in ipairs({"Great Healer","Helpful"}) do
        local y = (i-1)*21+2
        local icon = menu.current:CreateTexture(nil,"ARTWORK")
        icon:SetSize(16,16)
        icon:SetPoint("TOPLEFT",menu.current,"TOPLEFT",5,-y)
        icon:SetTexture(PN.Tags.IconPath(tag))
        local c = PN.Tags.Color(tag)
        label(menu.current,tag,27,y+1,c.r,c.g,c.b)
    end

    local enemy = card(174)
    label(enemy,"Example target",18,16,unpack(PN.Skin.MUTED))
    label(enemy,"Briar Moon",18,38,1,0.38,0.32)
    local face = PN.Portrait.Create(enemy,42)
    face:SetPoint("TOPRIGHT",enemy,"TOPRIGHT",-73,-16)
    face:Update({classFile="WARRIOR"})
    enemy.enemy, enemy.alert = PN.Plate.TourPreview(enemy)
    enemy.enemy:SetPoint("TOPRIGHT",enemy,"TOPRIGHT",-22,-18)
    enemy.alert:SetPoint("TOP",enemy,"TOP",6,-83)
    enemy:SetHeight(103+enemy.alert:GetHeight())
    return {mine=mine,note=menu,tags=menu,current=menu,enemy=enemy}
end

local function ShowStep(n)
    if Combat() or n > #steps then panel:Hide() return end
    index = math.max(1, n)
    local s = steps[index]
    if panel.demo then panel.demo:Hide() end
    if s.find ~= PersonalTab then LeavePage() end
    local target
    if s.example then
        Finish()
        if not panel.examples then panel.examples = Examples() end
    elseif s.find then
        local ok, control = pcall(s.find, s.key)
        if ok and control and control:IsVisible() then target = control end
    elseif index == 1 then
        Finish()
    end
    portraitGlow:Hide()
    panel.heading:SetText(s.title)
    panel.count:SetText(index .. " / " .. #steps)
    panel.body:SetText(s.text)
    panel.back:SetShown(index > 1)
    panel.next:SetText(index == #steps and "Finish" or index == 1 and "Start tour" or "Next")
    local bodyH = math.max(40, panel.body:GetStringHeight() or 40)
    local demo = s.example and panel.examples[s.example]
    panel.demo = demo
    if demo then
        demo:ClearAllPoints()
        demo:SetPoint("TOP",panel,"TOP",0,-55-bodyH)
        demo:Show()
    end
    panel:SetHeight(90 + bodyH + (demo and demo:GetHeight()+14 or 0))
    panel:ClearAllPoints()
    if target and s.find == PersonalTab and target:GetRight()
        and target:GetRight()+panel:GetWidth()+22 < UIParent:GetWidth() then
        panel:SetPoint("LEFT", target, "RIGHT", 18, 0)
    elseif target and target:GetBottom() then
        local below = target:GetBottom() > panel:GetHeight() + 28
        panel:SetPoint(below and "TOP" or "BOTTOM", target,
            below and "BOTTOM" or "TOP", 0, below and -16 or 16)
    else
        panel:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    end
    panel:Show()
    Outline(glow, demo and demo[s.example] or target)
    if demo then
        local ok, unit = pcall(PortraitTarget,s.example)
        if ok and unit then pcall(Outline,portraitGlow,unit) end
    end
end

local function MakeGlow(name)
    local glow = CreateFrame("Frame", name, UIParent)
    glow:SetFrameStrata("TOOLTIP")
    glow:SetFrameLevel(2100)
    glow:EnableMouse(false)
    glow:Hide()
    -- Several translucent gold edges keep the highlighted control clickable.
    for i = 0, 5 do
        local edge = CreateFrame("Frame", nil, glow, "BackdropTemplate")
        edge:SetPoint("TOPLEFT", glow, "TOPLEFT", -i, i)
        edge:SetPoint("BOTTOMRIGHT", glow, "BOTTOMRIGHT", i, -i)
        edge:SetBackdrop({edgeFile="Interface\\Buttons\\WHITE8X8", edgeSize=1})
        edge:SetBackdropBorderColor(1, 0.76, 0.14, i == 0 and 1 or 0.6 / i)
    end
    glow:SetScript("OnUpdate", function(self)
        local _, target = self:GetPoint()
        if not target or not target:IsVisible() then self:Hide() return end
        self:SetAlpha(0.84 + 0.16 * math.sin(GetTime() * 4))
    end)

    return glow
end

local function Build()
    glow = MakeGlow("GuildGateTourGlow")
    portraitGlow = MakeGlow("GuildGatePortraitGlow")
    panel = CreateFrame("Frame", "GuildGateTour", UIParent, "BackdropTemplate")
    panel:Hide()
    panel:SetFrameStrata("TOOLTIP")
    panel:SetFrameLevel(2010)
    panel:SetClampedToScreen(true)
    panel:EnableMouse(true)
    panel:SetSize(334, 144)
    panel:SetBackdrop({bgFile="Interface\\Buttons\\WHITE8X8",
        edgeFile="Interface\\Tooltips\\UI-Tooltip-Border", edgeSize=14,
        insets={left=3, right=3, top=3, bottom=3}})
    panel:SetBackdropColor(0.085,0.063,0.045,0.99)
    panel:SetBackdropBorderColor(1,0.74,0.29,1)
    panel.heading = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    panel.heading:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, -15)
    panel.heading:SetTextColor(unpack(PN.Skin.GOLD))
    panel.count = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    panel.count:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -17, -18)
    panel.count:SetTextColor(unpack(PN.Skin.MUTED))
    panel.body = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    panel.body:SetPoint("TOPLEFT", panel, "TOPLEFT", 17, -43)
    panel.body:SetWidth(300)
    panel.body:SetJustifyH("LEFT")
    panel.body:SetWordWrap(true)
    panel.body:SetTextColor(unpack(PN.Skin.BODY))
    local function button(x, w, title, fn)
        local b = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
        b:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", x, 13)
        b:SetSize(w, 23)
        b:SetText(title)
        b:SetScript("OnClick", fn)
        return b
    end
    panel.skip = button(14, 72, "Skip", function() panel:Hide() end)
    panel.back = button(153, 70, "Back", function() ShowStep(index-1) end)
    panel.next = button(229, 90, "Next", function() ShowStep(index+1) end)
    -- The player may change targets while reading, or have none at first.
    local elapsed = 0
    panel:SetScript("OnUpdate", function(_, delta)
        if not panel.demo then return end
        elapsed = elapsed + delta
        if elapsed < 0.2 then return end
        elapsed = 0
        local ok, unit = pcall(PortraitTarget,steps[index].example)
        if ok then pcall(Outline,portraitGlow,unit) else portraitGlow:Hide() end
    end)
    panel:SetScript("OnHide", Finish)
    tinsert(UISpecialFrames, "GuildGateTour")
end

function Tour.Start()
    local cfg = PN.Settings.Get()
    if GuildGateDB.tourVersion == PN.VERSION or not cfg.enabled or Combat() then return end
    if not panel then Build() end
    steps = {}
    local function add(title, text, find, key, example)
        steps[#steps+1] = {title=title, text=text, find=find, key=key, example=example}
    end
    add("Welcome to GuildGate", "Take a quick tour of GuildGate " .. PN.VERSION
        .. ". Follow the gold outline to find each control. Skip now to dismiss this guide for this version.")
    if IsInGuild and IsInGuild() and cfg.guildWindowTab ~= false then
        add("Find a crafter", "Press J and choose the GuildGate tab. Open a Services card to see the price and how to contact the crafter.", GuildTarget, "offered")
        add("Help a guildmate", "Open Needs to see requests for items, groups or quest help. Select a card to read the full request and see who posted it.", GuildTarget, "needed")
        add("Join an event", "Open Events to see approved plans. Expand a card to see who's attending and sign up when the organizer allows it.", GuildTarget, "events")
        add("Guild calendar", "Click the calendar icon. Choose a day and use Add New Event to send a proposal if your rank allows it.", GuildTarget, "calendar")
        if PN.Calendar.CanRespond() then
            add("Review proposals", "The red badge counts unanswered proposals. Open the calendar and use Next pending to review them. Check the server time, then click Approve. Look for confirmation of the WoW Guild Event.", GuildTarget, "calendar")
            add("Officer settings", "Use this gear to set who may clear all notes on a player, adjust local rank settings and change the guild page heading.", GuildTarget, "cog")
        end
        add("Player notes", "Select a player here to open Player Note. Add tags or write a note, then save. The eye switches tracking on and off.", GuildTarget, "noteCard")
    end
    add("Your Gate Note", "Right-click your own portrait and choose My Services and Needs. Your Gate Note opens on Services. The Needs tab is just below it on the right."
        .. (cfg.showMenuEntry == false and " First, click the settings gear in Search and enable the right-click menu under General." or ""), nil, nil, "mine")
    add("Offer a service", "On your Gate Note, choose Services. Enter what you offer, pick a price and choose How to acquire. Add any details, then click Add.", PersonalTab, 3)
    add("Post a need", "Choose Needs on your Gate Note. Enter an item or request, choose a category and add details such as quantity or deadline. Click Add.", PersonalTab, 4)
    add("Another player's note", "Right-click another player's portrait and choose Player Note. Click Save to keep a note. Remove Note clears your text, tags and tracking. Check your guild sharing settings before writing anything private.", nil, nil, "note")
    add("Give a player a tag", "Right-click their portrait and open Tags. Choose a category, then a tag. For example, open Positive and select Great Healer. For a custom label, select Add your own tag...", nil, nil, "tags")
    add("See current tags", "Right-click their portrait to see up to five tags at the bottom of the menu. An asterisk marks selected tags in the Tags submenu. Open Player Note for the full list."
        .. (cfg.showTagsInMenu == false and " In Settings, open General and enable Show tags beside the menu entry." or ""), nil, nil, "current")
    add("Track an enemy", "Target an untracked enemy player. Click the purple button by their portrait to add them to the Kill list. This starts tracking, adds Kill on Sight and dates their note. When GuildGate spots them nearby, you'll see an alert like this unless muted."
        .. (cfg.shitListButton == false and " In Settings, enable the one-click button under Tracking." or ""), nil, nil, "enemy")
    add("Search GuildGate", "Click the magnifying glass on the guild page or left-click the GuildGate minimap button. Search by name or tag, or choose Services to find a crafter.", SearchTarget, "box")
    add("Your settings", "Click this gear or right-click the GuildGate minimap button. Under Alerts, click Use quieter alerts to limit warnings to stealth and casts while an enemy targets you. You can preview each warning and choose its sound. Under Guild, choose what to share.", SearchTarget, "settingsCog")
    ShowStep(1)
    if panel:IsShown() then GuildGateDB.tourVersion = PN.VERSION end
end

local watcher = CreateFrame("Frame")
watcher:RegisterEvent("PLAYER_ENTERING_WORLD")
watcher:RegisterEvent("PLAYER_REGEN_ENABLED")
watcher:RegisterEvent("PLAYER_REGEN_DISABLED")
local waiting = true
local function Ready()
    if not waiting or Combat() then return end
    waiting = false
    Tour.Start()
end
watcher:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_DISABLED" then
        if panel and panel:IsShown() then panel:Hide() end
    elseif waiting then
        if C_Timer and C_Timer.After then C_Timer.After(3, Ready) else Ready() end
    end
end)
