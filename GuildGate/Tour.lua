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

-- Keep settings usable during the lesson. Remember the scroll position
-- even if the player already had settings open before the tour started.
local alertVisit
local function LeaveAlerts()
    if not alertVisit then return end
    local visit=alertVisit
    alertVisit=nil
    visit.scroll:SetVerticalScroll(visit.offset)
    if visit.anchor then
        visit.frame:ClearAllPoints()
        visit.frame:SetPoint(unpack(visit.anchor,1,5))
    end
    if not visit.wasOpen then visit.frame:Hide() end
end

local function AlertTarget(key)
    if openedSearch and PN.Search.window then
        PN.Search.window:Hide()
        openedSearch=nil
    end
    local f,guide=PN.Options.AlertGuide()
    local scroll=guide.scroll
    if not alertVisit then
        alertVisit={frame=f,scroll=scroll,wasOpen=f:IsShown(),offset=scroll:GetVerticalScroll()}
    end
    f:Show()
    local space=panel:GetWidth()+24
    if f:GetLeft() and f:GetLeft()<space and UIParent:GetWidth()-f:GetRight()<space and not alertVisit.anchor then
        alertVisit.anchor={f:GetPoint()}
        f:ClearAllPoints()
        f:SetPoint("LEFT",UIParent,"LEFT",math.max(0,(UIParent:GetWidth()-f:GetWidth()-space)/2),0)
    end
    if scroll.UpdateScrollChildRect then scroll:UpdateScrollChildRect() end
    scroll:SetVerticalScroll(math.max(0,math.min(guide.top-8,scroll:GetVerticalScrollRange())))
    return guide[key]
end

local function Finish()
    LeaveAlerts()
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
    frame:SetAlpha(1)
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
    if key == "warnings" then return end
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

    -- A passive version of the selected target. The bar, portrait and
    -- level openings use coordinates in WoW's 256 x 128 target texture.
    local enemy = card(216)
    local selected = CreateFrame("Frame",nil,enemy)
    enemy.selected=selected
    selected:SetSize(230,92)
    selected:SetPoint("TOP",enemy,"TOP",-5,-27)
    local scale=1.16
    local function image(layer,path,x,y,w,h)
        local t=selected:CreateTexture(nil,layer)
        t:SetSize(w*scale,h*scale)
        t:SetPoint("TOPLEFT",selected,"TOPLEFT",(x-24)*scale,-(y-8)*scale)
        t:SetTexture(path)
        return t
    end
    local function bar(y,h,r,g,b)
        local t=image("BACKGROUND","Interface\\TargetingFrame\\UI-StatusBar",30,y,121,h)
        t:SetVertexColor(r,g,b)
        return t
    end
    selected.nameBar=bar(23,18,0.75,0.035,0.025)
    selected.health=bar(42,10,0.06,0.84,0.10)
    selected.power=bar(53,10,0.06,0.36,0.92)
    local alliance=UnitFactionGroup and UnitFactionGroup("player")=="Horde"
    local face=image("BORDER","Interface\\Glues\\CharacterCreate\\UI-CharacterCreate-Races",151,17,56,56)
    -- Both the female Night Elf and male Orc occupy column 3.
    local col=3
    local rowIndex=alliance and 2 or 1
    face:SetTexCoord((col+0.085)/8,(col+0.915)/8,(rowIndex+0.085)/4,(rowIndex+0.915)/4)
    if selected.CreateMaskTexture and face.AddMaskTexture then
        local mask=selected:CreateMaskTexture(nil,"ARTWORK")
        mask:SetTexture(PN.Plate.MASK_ART,"CLAMPTOBLACKADDITIVE","CLAMPTOBLACKADDITIVE")
        mask:SetAllPoints(face)
        face:AddMaskTexture(mask)
        selected.mask=mask
    end
    selected.face=face
    selected.trim=image("ARTWORK","Interface\\TargetingFrame\\UI-TargetingFrame",24,8,198,80)
    selected.trim:SetTexCoord(24/256,222/256,8/128,88/128)
    local faction=image("OVERLAY","Interface\\TargetingFrame\\UI-PVP-"..(alliance and "Alliance" or "Horde"),212,44,16,16)
    faction:SetTexCoord(0,0.625,0,0.65)
    local function title(text,x,y)
        local fs=selected:CreateFontString(nil,"OVERLAY","GameFontNormal")
        fs:SetPoint("CENTER",selected,"TOPLEFT",(x-24)*scale,-(y-8)*scale)
        fs:SetTextColor(1,0.88,0.3)
        fs:SetText(text)
        return fs
    end
    selected.name=title("Briar Moon",89,32)
    selected.level=title("60",201,66)
    enemy.enemy, enemy.alert = PN.Plate.TourPreview(enemy)
    enemy.enemy:SetPoint("CENTER",selected,"TOPLEFT",(201-24)*scale,-2)
    enemy.alert:SetPoint("TOP",enemy,"TOP",6,-133)
    enemy:SetHeight(150+enemy.alert:GetHeight())
    local warnings=card(1)
    local y=13
    for _,kind in ipairs({"target","stealth","cast"}) do
        local sample=PN.EnemyAlerts.TourExample(warnings,kind)
        sample:SetPoint("TOPLEFT",warnings,"TOPLEFT",22,-y)
        warnings[kind]=sample
        y=y+sample:GetHeight()+18
    end
    warnings:SetHeight(y-5)
    return {mine=mine,note=menu,tags=menu,current=menu,enemy=enemy,warnings=warnings}
end

local function ShowStep(n)
    if Combat() or n > #steps then panel:Hide() return end
    index = math.max(1, n)
    local s = steps[index]
    if panel.demo then panel.demo:Hide() end
    if s.find ~= PersonalTab then LeavePage() end
    local target
    if s.find~=AlertTarget then LeaveAlerts() end
    if s.example then
        if s.find~=AlertTarget then Finish() end
        if not panel.examples then panel.examples = Examples() end
    end
    if s.find then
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
    if target and s.find==AlertTarget and alertVisit then
        local f=alertVisit.frame
        if f:GetRight() and UIParent:GetWidth()-f:GetRight()>=panel:GetWidth()+20 then
            panel:SetPoint("TOPLEFT",f,"TOPRIGHT",18,-54)
        else
            panel:SetPoint("TOPRIGHT",f,"TOPLEFT",-18,-54)
        end
    elseif target and s.find == PersonalTab and target:GetRight()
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
    if demo and s.find~=AlertTarget then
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
        if alertVisit then
            -- The glow lives outside the scroll frame. Do not draw it over
            -- unrelated controls if the player scrolls the lesson away.
            local scroll=alertVisit.scroll
            if target:GetTop() and scroll:GetTop() and
                (target:GetTop()>scroll:GetTop() or target:GetBottom()<scroll:GetBottom()) then
                self:SetAlpha(0)
                return
            end
        end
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
        if not panel.demo or alertVisit then return end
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
    add("Track an enemy", "Select an enemy player. Click the purple button beside their portrait to apply Track and Kill on Sight and add a dated note. The alert below shows what you'll see when they return."
        .. (cfg.shitListButton == false and " Enable the one-click button under Tracking in Settings." or ""), nil, nil, "enemy")
    add("Search GuildGate", "Click the magnifying glass on the guild page or left-click the GuildGate minimap button. Search by name or tag, or choose Services to find a crafter.", SearchTarget, "box")
    add("Your settings", "Click this gear or right-click the GuildGate minimap button. Scroll to Alerts for enemy warnings. Under Guild, choose which updates to share.", SearchTarget, "settingsCog")
    add("Enemy warnings", "By default, you see targeting and stealth warnings, including Prowl, Shadowmeld and Invisibility. Cast warnings are optional. Outside combat, left-click a live alert to target and ping a visible enemy. Right-click to dismiss.", AlertTarget, "warnings", "warnings")
    add("Quieter alerts", "Click Use quieter alerts to skip the first targeting warning. You'll only see stealth and casts from enemies targeting you. For all nearby stealth alerts, uncheck Only if that enemy is targeting me.", AlertTarget, "quiet")
    add("Tracked enemies only", "Check Only warn about enemies I track to limit all three warnings to your Track list. Leave it unchecked for any nearby enemy. Each warning starts silent. Choose a sound and click Preview to try it.", AlertTarget, "tracked")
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
