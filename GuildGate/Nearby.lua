-- A local view of visible hostile players. No notes, sync or alert timers.
local _, PN = ...
local Nearby = {}
PN.Nearby = Nearby

local WIDTH, HEADER, ROW, LIMIT = 232, 26, 36, 8
local panel, offset, entries = nil, 0, {}
local plates = {}
local dirty, elapsed = false, 0
local function Secret(v) return issecretvalue and issecretvalue(v) end
local function IsPlate(unit)
    return not Secret(unit) and type(unit)=="string" and unit:match("^nameplate%d+$")
end

local function Inspect(unit)
    local key, name = PN.EnemyAlerts.VisibleEnemy(unit)
    if not key then return end
    local class, token, level
    if UnitClass then
        local ok, label, file = pcall(UnitClass,unit)
        if ok then
            if not Secret(label) and type(label)=="string" and label~="" then class=label end
            if not Secret(file) and type(file)=="string" and PN.Tags.ClassColor(file) then token=file:upper() end
        end
    end
    if UnitLevel then
        local ok, n = pcall(UnitLevel,unit)
        if ok and not Secret(n) and type(n)=="number" and n>0 and n<1000 then level=n end
    end
    return {unit=unit,key=key,name=name,token=token,level=level,
        class=class or (token and LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[token]) or "Unknown class"}
end

local function Fill(parent,x,y,w,h,r,g,b,a)
    local t=parent:CreateTexture(nil,"BACKGROUND")
    t:SetPoint("TOPLEFT",parent,"TOPLEFT",x,-y)
    t:SetSize(w,h)
    t:SetColorTexture(r,g,b,a or 1)
end

local function Text(parent,x,y,width,size,align,r,g,b)
    local s=parent:CreateFontString(nil,"OVERLAY","GameFontNormal")
    local font=s:GetFont()
    if font then s:SetFont(font,size,"OUTLINE") end
    s:SetPoint("TOPLEFT",parent,"TOPLEFT",x,-y)
    s:SetWidth(width)
    s:SetJustifyH(align)
    s:SetWordWrap(false)
    s:SetTextColor(r,g,b)
    return s
end

local function Scroll(_,delta)
    local nextOffset=math.max(0,math.min(#entries-LIMIT,offset+(delta>0 and -1 or 1)))
    if nextOffset~=offset then offset=nextOffset; Nearby.Draw() end
end

-- The header and list are unprotected. Separate, screen-anchored buttons
-- handle actual clicks outside combat without locking layout or movement.
local function ClickArea(row)
    if InCombatLockdown() then return end
    local b=row.click
    local e=row.entry
    local macro=e and PN.Plate.AlertMacro(e.name)
    local x,y=row:GetCenter()
    if not macro or panel.dragging or not x or not y or not row:IsVisible() then
        if b then b:Hide(); b:SetAttribute("macrotext1",nil) end
        return
    end
    if not b then
        b=CreateFrame("Button",nil,UIParent,"SecureActionButtonTemplate")
        row.click=b
        b:Hide()
        b:SetFrameStrata("MEDIUM")
        b:SetFrameLevel(row:GetFrameLevel()+2)
        b:RegisterForClicks("LeftButtonUp")
        b:SetAttribute("type1","macro")
        b:SetSize(WIDTH,ROW-1)
        b:EnableMouseWheel(true)
        b:SetScript("OnMouseWheel",Scroll)
        b:SetScript("OnMouseDown",function(self)
            self.pressedKey=row.entry and row.entry.key
        end)
        b:SetScript("PreClick",function(self,button)
            if InCombatLockdown() or button~="LeftButton" then return end
            local current=row.entry
            local ok,key=pcall(PN.EnemyAlerts.VisibleEnemy,current and current.unit)
            local valid=current and plates[current.unit] and ok and key==current.key and key==self.pressedKey
            self.pressedKey=nil
            self:SetAttribute("macrotext1",valid and PN.Plate.AlertMacro(current.name,UnitExists("target")) or nil)
        end)
        RegisterStateDriver(b,"visibility","[combat] hide")
    end
    b:ClearAllPoints()
    b:SetPoint("CENTER",UIParent,"BOTTOMLEFT",x,y)
    b:SetAttribute("macrotext1",macro)
    b:Show()
end

local function ArrangeClicks()
    for _,row in ipairs(panel.rows) do ClickArea(row) end
end

local function Place(f)
    local cfg=PN.Settings.Get()
    f:ClearAllPoints()
    if type(cfg.nearbyX)=="number" and type(cfg.nearbyY)=="number" then
        f:SetPoint("TOPLEFT",UIParent,"TOPLEFT",cfg.nearbyX,cfg.nearbyY)
    else
        f:SetPoint("TOPRIGHT",UIParent,"TOPRIGHT",-64,-206)
    end
end

local function Build()
    local f=CreateFrame("Frame","GuildGateNearby",UIParent)
    panel=f
    f:Hide()
    f:SetFrameStrata("MEDIUM")
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:SetSize(WIDTH,HEADER)
    Place(f)
    local header=CreateFrame("Frame",nil,f)
    f.header=header
    header:SetPoint("TOPLEFT",f,"TOPLEFT")
    header:SetSize(WIDTH,HEADER)
    header:EnableMouse(true)
    header:RegisterForDrag("LeftButton")
    header:SetScript("OnDragStart",function()
        f.dragging=true
        ArrangeClicks()
        f:StartMoving()
    end)
    header:SetScript("OnDragStop",function()
        if not f.dragging then return end
        f:StopMovingOrSizing()
        f.dragging=nil
        local cfg=PN.Settings.Get()
        cfg.nearbyX=f:GetLeft()-UIParent:GetLeft()
        cfg.nearbyY=f:GetTop()-UIParent:GetTop()
        if f.SetUserPlaced then f:SetUserPlaced(false) end
        Place(f)
        Nearby.Refresh(true)
    end)
    Fill(header,0,0,WIDTH,HEADER-1,0.085,0.075,0.070,.97)
    Fill(header,0,HEADER-1,WIDTH,1,.8,.59,.27)
    for i=0,2 do
        for j=0,1 do Fill(header,8+4*j,8+i*4,2,2,.78,.64,.42) end
    end
    f.title=Text(header,21,6,177,12,"LEFT",1,.83,.48)
    f.title:SetText("Nearby enemy players")
    f.count=Text(header,WIDTH-36,6,27,12,"RIGHT",1,.86,.58)
    f.rows={}
    for i=1,LIMIT do
        local row=CreateFrame("Frame",nil,f)
        f.rows[i]=row
        row:SetSize(WIDTH,ROW-1)
        row:SetPoint("TOPLEFT",f,"TOPLEFT",0,-HEADER-(i-1)*ROW)
        Fill(row,0,0,WIDTH,ROW-1,.075,.094,.128,.95)
        row.icon=row:CreateTexture(nil,"ARTWORK")
        row.icon:SetPoint("TOPLEFT",row,"TOPLEFT",4,-3)
        row.icon:SetSize(29,29)
        row.icon:SetTexCoord(.07,.93,.07,.93)
        row.name=Text(row,40,3,142,13,"LEFT",1,.42,.38)
        row.class=Text(row,40,18,142,11,"LEFT",.9,.9,.9)
        row.level=Text(row,185,11,38,12,"RIGHT",1,.97,.87)
        row:Hide()
    end
    f.footerBar=CreateFrame("Frame",nil,f)
    f.footerBar:SetSize(WIDTH,19)
    f.footerBar:SetPoint("TOPLEFT",f,"TOPLEFT",0,-HEADER-LIMIT*ROW)
    Fill(f.footerBar,0,0,WIDTH,19,.085,.075,.070,.97)
    f.footer=Text(f.footerBar,0,3,WIDTH,11,"CENTER",1,.88,.65)
    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel",Scroll)
    header:EnableMouseWheel(true)
    header:SetScript("OnMouseWheel",Scroll)
end

function Nearby.Draw()
    if not panel and #entries==0 then return end
    if not panel then Build() end
    if panel.dragging then return end
    local n=#entries
    offset=math.max(0,math.min(n-LIMIT,offset))
    panel:SetHeight(HEADER+math.min(n,LIMIT)*ROW+(n>LIMIT and 19 or 0))
    panel.count:SetText(tostring(n))
    panel.footerBar:SetShown(n>LIMIT)
    if n>LIMIT then panel.footer:SetText(("Scroll    %d-%d of %d"):format(offset+1,offset+LIMIT,n)) end
    for i,row in ipairs(panel.rows) do
        local e=entries[i+offset]
        row.entry=e
        if e then
            row.name:SetText(e.name)
            row.class:SetText(e.class)
            local r,g,b=PN.Tags.ClassColor(e.token)
            row.class:SetTextColor(r or .8,g or .8,b or .8)
            row.level:SetText(e.level and ("Lv "..e.level) or "Lv ??")
            row.icon:SetTexture(e.token and ("Interface\\Icons\\ClassIcon_"..e.token) or "Interface\\Icons\\INV_Misc_QuestionMark")
        end
        row:SetShown(e~=nil)
    end
    panel:SetShown(n>0)
    ArrangeClicks()
end

function Nearby.Refresh(force)
    dirty, elapsed=false,0
    local cfg=PN.Settings.Get()
    local nextList, seen={},{}
    if cfg.enabled and cfg.showNearbyEnemies and not PN.Plate.AlertMutedHere() then
        for unit in pairs(plates) do
            local ok,e=pcall(Inspect,unit)
            if ok and e and not seen[e.key] then
                seen[e.key]=true
                nextList[#nextList+1]=e
            end
        end
    end
    table.sort(nextList,function(a,b) return a.key<b.key end)
    local changed=force or #nextList~=#entries
    if not changed then
        for i,e in ipairs(nextList) do
            local old=entries[i]
            if e.unit~=old.unit or e.name~=old.name or e.token~=old.token or e.class~=old.class or e.level~=old.level then
                changed=true
                break
            end
        end
    end
    entries=nextList
    if changed then Nearby.Draw() end
end

-- Rebuild from current plates after login or zoning. Never move or attach
-- widgets to Blizzard nameplates and never retain an entry after removal.
local function Seed()
    plates={}
    if not (C_NamePlate and C_NamePlate.GetNamePlates) then return end
    local ok,list=pcall(C_NamePlate.GetNamePlates)
    if not ok or Secret(list) or type(list)~="table" then return end
    for _,plate in ipairs(list) do
        local read,unit=pcall(function() return plate.namePlateUnitToken or (plate.UnitFrame and plate.UnitFrame.unit) end)
        if read and IsPlate(unit) then plates[unit]=true end
    end
end

local watcher=CreateFrame("Frame")
for _,event in ipairs({"NAME_PLATE_UNIT_ADDED","NAME_PLATE_UNIT_REMOVED","PLAYER_ENTERING_WORLD",
    "PLAYER_LEAVING_WORLD","PLAYER_REGEN_ENABLED","DISPLAY_SIZE_CHANGED","UI_SCALE_CHANGED"}) do
    watcher:RegisterEvent(event)
end
watcher:SetScript("OnEvent",function(_,event,unit)
    if event=="PLAYER_ENTERING_WORLD" then
        Seed()
    elseif event=="PLAYER_LEAVING_WORLD" then
        plates={}
    elseif event=="NAME_PLATE_UNIT_ADDED" or event=="NAME_PLATE_UNIT_REMOVED" then
        if IsPlate(unit) then
            plates[unit]=event=="NAME_PLATE_UNIT_ADDED" or nil
            dirty=true
        end
        return
    end
    Nearby.Refresh(true)
end)
watcher:SetScript("OnUpdate",function(_,dt)
    if not dirty and not next(plates) then return end
    elapsed=elapsed+dt
    if elapsed>=(dirty and .08 or .5) then Nearby.Refresh() end
end)
