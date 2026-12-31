-- Local sightings only. Never write a remembered row to a note or guild sync.
local _, PN = ...
local Nearby = {}
PN.Nearby = Nearby

local WIDTH, HEADER, ROW, LIMIT = 232, 26, 36, 8
local panel, offset, entries = nil, 0, {}
-- Plate values are true for a scan or the timestamp of an actual add event.
local plates, sightings, friendly = {}, {}, {}
local RECENT = 10
local away = false
local function Read(fn,...)
    if not fn then return end
    local ok,v=pcall(fn,...)
    if ok and not (issecretvalue and issecretvalue(v)) then return v end
end
local dirty, urgent, elapsed = false, false, 0
local function Secret(v) return issecretvalue and issecretvalue(v) end
local function IsPlate(unit)
    return not Secret(unit) and type(unit)=="string" and unit:match("^nameplate%d+$")
end

local function Inspect(unit,fresh)
    local key, name = PN.EnemyAlerts.VisibleEnemy(unit)
    local early=false
    if not key and fresh and IsPlate(unit) then
        key,name=PN.EnemyAlerts.DirectEnemy(unit)
        early=true
    end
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
    local guid=Read(UnitGUID,unit)
    if not token and guid and UnitClassFromGUID then
        local ok,label,file=pcall(UnitClassFromGUID,guid)
        if ok and not Secret(file) and type(file)=="string" and PN.Tags.ClassColor(file) then
            token=file:upper()
            if not Secret(label) and type(label)=="string" then class=label end
        end
    end
    return {unit=unit,key=key,name=name,token=token,level=level,early=early,
        guid=type(guid)=="string" and guid or nil,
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
        b:SetAttribute("useOnKeyDown",false)
        b:SetAttribute("type1","macro")
        b:SetSize(WIDTH,ROW-1)
        b:EnableMouseWheel(true)
        b:SetScript("OnMouseWheel",Scroll)
        b:SetScript("OnMouseDown",function(self)
            self.pressed=row.entry
        end)
        b:SetScript("PreClick",function(self,button)
            if InCombatLockdown() or button~="LeftButton" then return end
            local current=row.entry
            local pressed=self.pressed
            self.pressed=nil
            local valid=pressed and current and pressed.key==current.key and pressed.guid==current.guid
                and pressed.unit==current.unit and pressed.report==current.report and row:IsVisible()
            if valid and current.unit then
                local ok,key=pcall(PN.EnemyAlerts.VisibleEnemy,current.unit)
                valid=ok and key==current.key and (not IsPlate(current.unit) or plates[current.unit])
                    and (not current.guid or Read(UnitGUID,current.unit)==current.guid)
            elseif valid then
                -- A remembered card can only try its exact name. Never reuse
                -- its old unit token, which might point at somebody else.
                valid=current.expires and GetTime()<current.expires
            end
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
        f:SetPoint("TOPLEFT",UIParent,"TOPLEFT",11.5,-12.6665)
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
            row.class:SetText((e.unit or e.report) and e.class or (e.class.."  -  Last seen"))
            row:SetAlpha(e.unit and 1 or .65)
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

-- Unit tokens are aliases and can be recycled. Rebuild the live set
-- every pass, then keep only a short-lived last-seen row.
local direct={"target","focus","mouseover","anyenemy","softenemy","softinteract","softfriend","softtarget","softfriendtarget","softenemytarget","softinteracttarget","pettarget","targettarget",
    "focustarget","mouseovertarget"}
local party,raid,arena,partyPet,raidPet={},{},{},{},{}
for i=1,4 do party[i]="party"..i.."target"; partyPet[i]="partypet"..i.."target" end
for i=1,40 do raid[i]="raid"..i.."target"; raidPet[i]="raidpet"..i.."target" end
for i=1,5 do arena[i]="arena"..i end

-- Death or a friendly reaction only revokes a matching identity.
-- Losing access to a unit or recycling its token is just a loss of contact.
local function Revoked(old,u)
    if not u or not Read(UnitExists,u) then return false end
    if not (Read(UnitIsDeadOrGhost,u) or Read(UnitIsFriend,"player",u)) then return false end
    local guid=Read(UnitGUID,u)
    if guid and old.guid then return guid==old.guid end
    local name=Read(PN.Data.UnitFullName,u)
    return name and PN.Data.Key(name)==old.key
end

local function ScanUnits(now,cfg)
    local live,checked,friends,checkedMobs={},{},{},{}
    local function visit(unit,followNpc)
        if checked[unit] or (not IsPlate(unit) and not Read(UnitExists,unit)) then return end
        if not PN.EnemyAlerts.IsSource(unit) then return end
        checked[unit]=true
        -- Some plates finish loading without another name/faction event.
        -- Retry for one second after a real add, never on a seeded token.
        local added=plates[unit]
        local fresh=type(added)=="number" and now-added<=1
        local ok,e=pcall(Inspect,unit,fresh)
        if not ok then return end
        if e and e.early then
            if not sightings[e.key] and not live[e.key] then
                e.at,e.pending=now,true
                e.warned=PN.EnemyAlerts.Check("PLATE_READY",unit) or PN.Plate.TrackedSighting(e.name,e.level)
                sightings[e.key]=e
            end
            return
        end
        if not e then
            if cfg.alertPet and (IsPlate(unit) or unit=="target" or unit=="focus" or unit=="mouseover") then
                PN.Awareness.Pet(unit)
            end
            -- Several raid members often fight the same mob. Check its
            -- victim once per scan, and stop after that one extra target.
            local player=Read(UnitIsPlayer,unit)
            if followNpc and player==false then
                local guid=Read(UnitGUID,unit)
                if not guid or not checkedMobs[guid] then
                    local victim=unit.."target"
                    if Read(UnitExists,victim) then
                        visit(victim)
                        if guid and Read(UnitIsVisible,victim) then checkedMobs[guid]=true end
                    end
                end
            end
            -- Keep friendly tracking separate from the hostile list.
            if not IsPlate(unit) and player and Read(UnitIsVisible,unit)
                and Read(UnitIsFriend,"player",unit) and not Read(UnitIsDeadOrGhost,unit)
                and not Read(UnitIsUnit,unit,"player") then
                local name=Read(PN.Data.UnitFullName,unit)
                if name and not friends[name] then
                    friends[name]=true
                    if not friendly[name] then PN.Plate.AlertSighting(unit) end
                end
            end
            return
        end
        local existing=live[e.key]
        if existing then
            -- One token can have a readable target while another has none.
            -- Keep the plate for the row and use the positive alias for alerts.
            if not existing.guid or not e.guid or existing.guid==e.guid then
                if PN.EnemyAlerts.TargetingMe(unit) then existing.aimUnit=unit end
                if unit=="target" then existing.selected=true end
            end
            return
        end
        live[e.key]=e
        e.at=now
    end
    for unit in pairs(plates) do visit(unit) end
    for unit in pairs(plates) do visit(unit.."target") end
    for _,unit in ipairs(direct) do
        visit(unit,unit=="softenemy" or unit=="softinteract" or unit=="pettarget")
    end
    local size=Read(GetNumGroupMembers) or 0
    local inRaid=Read(IsInRaid)
    local group,pets=inRaid and raid or party,inRaid and raidPet or partyPet
    for i=1,math.min(size,#group) do visit(group[i],true);visit(pets[i],true) end
    for i=1,5 do visit("boss"..i.."target") end
    for _,unit in ipairs(arena) do visit(unit) end
    for key,old in pairs(sightings) do
        if not live[key] and (not old.expires or now<old.expires) then
            -- A GUID lookup is only a hint. Require a live, matching local
            -- unit before using it. A past sighting can never fire an alert.
            local alias=old.guid and Read(UnitTokenFromGUID,old.guid)
            if alias and PN.EnemyAlerts.IsSource(alias) and Read(UnitGUID,alias)==old.guid then
                if IsPlate(alias) and Read(UnitExists,alias) then plates[alias]=plates[alias] or true end
                visit(alias)
            else
                alias=nil
            end
            if not live[key] then
                local u=old.unit or old.lastUnit
                if not Revoked(old,u) and not Revoked(old,alias) then
                    live[key]={key=key,name=old.name,class=old.class,token=old.token,level=old.level,
                        guid=old.guid,at=old.at,lastUnit=u,expires=old.expires or now+RECENT,
                        -- Consume a between-frame arrival once. It is
                        -- never a live unit for counts, threats or sharing.
                        arrived=old.pending and now-old.at<1, warned=old.pending and old.warned}
                end
            end
        end
    end
    -- Check the current character's Death Note once per pass. A player
    -- may already be present when marked in Grudgekeeper. Only the change
    -- to a new entry should trigger a recheck, never a recurring alarm.
    local tracks
    if next(live) and cfg.autoGrudgekeeper and PN.Sync.HasGrudgekeeper() then
        local ok,list=pcall(PN.GrudgekeeperBridge.Tracked)
        if ok and type(list)=="table" then tracks=list end
    end
    for key,e in pairs(live) do
        if e.unit then
            local entry=tracks and tracks[e.name]
            e.deathNote=type(entry)=="table" and (entry.t or true) or nil
            local old=sightings[key]
            e.warned=PN.EnemyAlerts.Check("OBSERVE",e.unit,e) or (old and old.pending and old.warned)
            if not e.warned and (not old or not old.unit or old.pending) then
                PN.Plate.AlertSighting(e.unit,e.name)
            elseif not e.warned and e.deathNote and e.deathNote~=old.deathNote then
                PN.Plate.TrackedSighting(e.name,e.level)
            end
        end
    end
    sightings,friendly=live,friends
end

-- Only local speech and emotes have a useful proximity signal. Treat
-- them as short-lived hints outside the unit scan and threat pipeline.
local heard,waiting={},{}
local chatEvents={
    CHAT_MSG_SAY="Heard speech", CHAT_MSG_YELL="Heard yell",
    CHAT_MSG_EMOTE="Heard emote", CHAT_MSG_TEXT_EMOTE="Heard emote",
}
local function Identify(label,sender,guid,at)
    local name,key,token,level,pending=PN.Awareness.OpponentInfo(guid,sender)
    if not name then return pending end
    heard[key]={key=key,name=name,guid=guid,token=token,level=level,
        class=label,report=true,fresh=true,expires=at+RECENT}
    return false
end

local function Hear(label,...)
    local cfg=PN.Settings.Get()
    if away or not cfg.nearbyLocalChat or not cfg.enabled
        or not GetPlayerInfoByGUID or PN.Plate.AlertMutedHere() then return end
    -- Keep only the sender, never message contents.
    local sender=select(2,...)
    local guid=select(12,...)
    if Secret(sender) or type(sender)~="string" or #sender>96 or Secret(guid)
        or type(guid)~="string" or not guid:match("^Player%-") then return end
    local now=GetTime()
    local pending=Identify(label,sender,guid,now)
    if pending then
        if not waiting[guid] then
            local count=0
            for _ in pairs(waiting) do count=count+1 end
            if count<32 then waiting[guid]={label=label,sender=sender,at=now,due=now+.20} end
        end
    else
        waiting[guid]=nil
        if pending==false then dirty=true end
    end
end

local function RetryChat(now)
    for guid,item in pairs(waiting) do
        if now-item.at>2 then
            waiting[guid]=nil
        elseif now>=item.due then
            local ok,pending=pcall(Identify,item.label,item.sender,guid,item.at)
            if ok and pending then item.due=now+.20 else waiting[guid]=nil end
        end
    end
end

local function AppendHeard(rows,now,showList)
    if not next(heard) then return end
    local reported={}
    for _,e in ipairs(rows) do reported[e.key]=true end
    for key,e in pairs(heard) do
        local u=Read(UnitTokenFromGUID,e.guid)
        if now>=e.expires or Revoked(e,u) or (sightings[key] and sightings[key].unit) then
            heard[key]=nil
        elseif not sightings[key] and not reported[key] then
            if e.fresh then
                PN.Plate.TrackedSighting(e.name,e.level,e.class)
                e.fresh=false
            end
            if showList then rows[#rows+1]=e end
        end
    end
end

function Nearby.Refresh(force)
    dirty, urgent, elapsed=false,false,0
    PN.Awareness.ApplyPlateSettings()
    local cfg=PN.Settings.Get()
    local nextList={}
    if not away and cfg.enabled and not PN.Plate.AlertMutedHere() then
        local now=GetTime()
        ScanUnits(now,cfg)
        PN.EnemyAlerts.ReviewLosses(sightings,cfg,now)
        PN.Awareness.Update(sightings,nextList,cfg,now)
        if not cfg.nearbyLocalChat then
            if next(heard) or next(waiting) then heard,waiting={},{} end
        else
            RetryChat(now)
            AppendHeard(nextList,now,cfg.showNearbyEnemies)
        end
        if cfg.showNearbyEnemies then
            for _,e in pairs(sightings) do nextList[#nextList+1]=e end
        end
    else
        if next(sightings) or next(entries) then PN.Awareness.Reset() end
        sightings,friendly,heard,waiting={},{},{},{}
    end
    table.sort(nextList,function(a,b)
        if (not a.unit)~=(not b.unit) then return a.unit~=nil end
        return a.key<b.key
    end)
    local changed=force or #nextList~=#entries
    if not changed then
        for i,e in ipairs(nextList) do
            local old=entries[i]
            if e.expires~=old.expires or e.unit~=old.unit or e.report~=old.report or e.guid~=old.guid or e.name~=old.name or e.token~=old.token or e.class~=old.class or e.level~=old.level then
                changed=true
                break
            end
        end
    end
    entries=nextList
    if changed then Nearby.Draw() end
end

-- Rebuild from current plates after login or zoning.
local tokens={}
for i=1,40 do tokens[i]="nameplate"..i end
local function ProbePlates()
    for i=1,40 do
        local u=tokens[i]
        if not plates[u] and Read(UnitExists,u) then plates[u]=true end
    end
end

local function Seed(reset)
    if reset then plates={} end
    ProbePlates()
    if not (C_NamePlate and C_NamePlate.GetNamePlates) then return end
    local ok,list=pcall(C_NamePlate.GetNamePlates)
    if not ok or Secret(list) or type(list)~="table" then return end
    for _,plate in ipairs(list) do
        local read,unit=pcall(function()
            local token=Read(plate.GetUnit,plate)
            if IsPlate(token) then return token end
            return plate.namePlateUnitToken or (plate.UnitFrame and plate.UnitFrame.unit)
        end)
        if read and IsPlate(unit) and (reset or Read(UnitExists,unit)) then plates[unit]=plates[unit] or true end
    end
end

-- A mouseover or target can change again before the next frame. Read just
-- that unit now. Only the normal scan can promote a sighting to a live row.
local immediate={
    UPDATE_MOUSEOVER_UNIT="mouseover", PLAYER_TARGET_CHANGED="target",
    PLAYER_SOFT_TARGET_INTERACTION="softinteract",
    PLAYER_FOCUS_CHANGED="focus", PLAYER_SOFT_ENEMY_CHANGED="softenemy",
    PLAYER_SOFT_INTERACT_CHANGED="softinteract",
}
local function Remember(unit,fresh)
    if away or not Read(UnitExists,unit) then return end
    local cfg=PN.Settings.Get()
    if not cfg.enabled or PN.Plate.AlertMutedHere() then return end
    local ok,e=pcall(Inspect,unit,fresh)
    if not ok or not e then return end
    local previous=sightings[e.key]
    if previous and previous.unit and not previous.pending then return end
    -- A brief soft target or NPC victim can be gone by the next scan.
    -- Check its actual target first so an immediate threat takes priority.
    if e.early and previous and previous.pending and not previous.early then return end
    e.warned=PN.EnemyAlerts.Check(e.early and "PLATE_READY" or "OBSERVE",unit,e)
        or PN.Plate.TrackedSighting(e.name,e.level) or (previous and previous.pending and previous.warned)
    if not cfg.showNearbyEnemies and not cfg.alertArrival then return end
    -- Coalesce new contacts in one frame. Repeated combat events on
    -- known units keep the regular refresh budget.
    urgent=true
    e.at,e.pending=GetTime(),true
    sightings[e.key]=e
end

-- A mob may already have a target when its plate appears. Save brief
-- contacts even if it switches victims before the next regular scan.
local function RememberWithTarget(unit,fresh)
    Remember(unit,fresh)
    if PN.EnemyAlerts.IsSource(unit.."target") then
        Remember(unit.."target")
    end
end

-- Tooltips can finish resolving after UPDATE_MOUSEOVER_UNIT. Only trust
-- a currently visible local unit with the very same GUID, never tooltip text.
local function TooltipUnit(tooltip,data)
    if away or tooltip~=GameTooltip or Secret(data) or type(data)~="table" then return end
    local guid=data.guid
    if Secret(guid) or type(guid)~="string" or not guid:match("^Player%-") then return end
    local unit=Read(UnitTokenFromGUID,guid)
    if not unit or not PN.EnemyAlerts.IsSource(unit) then unit="mouseover" end
    if Read(UnitGUID,unit)~=guid or not Read(UnitIsVisible,unit) then return end
    if IsPlate(unit) then plates[unit]=plates[unit] or true end
    Remember(unit)
    dirty=true
end
if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    pcall(TooltipDataProcessor.AddTooltipPostCall,Enum.TooltipDataType.Unit,
        function(...) pcall(TooltipUnit,...) end)
end

-- These events can reveal a unit between scans. They only trigger a
-- fresh local inspection, never a warning from event text or damage alone.
local refreshUnit={
    UNIT_NAME_UPDATE=true,UNIT_FACTION=true,UNIT_TARGETABLE_CHANGED=true,
    UNIT_IN_RANGE_UPDATE=true,UNIT_COMBAT=true,UNIT_SPELLCAST_START=true,
    UNIT_SPELLCAST_CHANNEL_START=true,UNIT_SPELLCAST_SUCCEEDED=true,
    ARENA_OPPONENT_UPDATE=true,
}
-- Some clients provide an unrestricted combat event feed. Only use
-- readable player IDs that resolve to a current, locally visible enemy.
-- A damage event alone cannot establish anyone's location or target.
local function CombatUnit(guid)
    if Secret(guid) or type(guid)~="string" or not guid:match("^Player%-") then return end
    local unit=Read(UnitTokenFromGUID,guid)
    if not unit or not PN.EnemyAlerts.IsSource(unit) or Read(UnitGUID,unit)~=guid
        or not Read(UnitIsVisible,unit) then return end
    if IsPlate(unit) then plates[unit]=plates[unit] or true end
    Remember(unit)
    dirty=true
    return unit
end
local function CombatEvent()
    local log=C_CombatLog
    if away or not log or Read(log.IsCombatLogRestricted)~=false then return end
    local get=CombatLogGetCurrentEventInfo or log.GetCurrentEventInfo
    if not get then return end
    local _,kind,_,source,_,_,_,dest,_,_,_,spellID,spellName=get()
    if Secret(kind) then return end
    CombatUnit(source)
    local unit=CombatUnit(dest)
    if unit and (kind=="SPELL_AURA_APPLIED" or kind=="SPELL_AURA_REFRESH") then
        PN.EnemyAlerts.Check("UNIT_AURA",unit,{addedAuras={{spellId=spellID,name=spellName}}})
    end
end
local watcher=CreateFrame("Frame")
if C_CombatLog and (CombatLogGetCurrentEventInfo or C_CombatLog.GetCurrentEventInfo)
    and Read(C_CombatLog.IsCombatLogRestricted)==false then
    pcall(watcher.RegisterEvent,watcher,"COMBAT_LOG_EVENT_UNFILTERED")
end
for event in pairs(refreshUnit) do pcall(watcher.RegisterEvent,watcher,event) end
for _,event in ipairs({"NAME_PLATE_UNIT_ADDED","NAME_PLATE_UNIT_REMOVED","PLAYER_ENTERING_WORLD",
    "PLAYER_LEAVING_WORLD","PLAYER_REGEN_ENABLED","DISPLAY_SIZE_CHANGED","UI_SCALE_CHANGED",
    "NAME_PLATE_UNIT_BEHIND_CAMERA_CHANGED","PLAYER_TARGET_CHANGED","PLAYER_FOCUS_CHANGED",
    "PLAYER_SOFT_ENEMY_CHANGED","PLAYER_SOFT_TARGET_INTERACTION","PLAYER_SOFT_INTERACT_CHANGED","PLAYER_SOFT_FRIEND_CHANGED","UPDATE_MOUSEOVER_UNIT","GROUP_ROSTER_UPDATE","UNIT_TARGET"}) do
    pcall(watcher.RegisterEvent,watcher,event)
end
for event in pairs(chatEvents) do pcall(watcher.RegisterEvent,watcher,event) end
pcall(watcher.RegisterEvent,watcher,"ZONE_CHANGED_NEW_AREA")
watcher:SetScript("OnEvent",function(_,event,unit,...)
    if event=="COMBAT_LOG_EVENT_UNFILTERED" then
        pcall(CombatEvent)
        return
    end
    if refreshUnit[event] then
        if PN.EnemyAlerts.IsSource(unit) and Read(UnitExists,unit) then
            local fresh=false
            if IsPlate(unit) then
                local active=plates[unit]
                plates[unit]=active or true
                if type(active)=="number" and GetTime()-active<=1 and (event=="UNIT_NAME_UPDATE" or event=="UNIT_FACTION") then
                    PN.Plate.AlertSighting(unit,nil,true)
                    fresh=true
                elseif event=="UNIT_SPELLCAST_SUCCEEDED" then
                    fresh=true
                end
            end
            if event~="UNIT_COMBAT" or not dirty then Remember(unit,fresh) end
            dirty=true
        end
        return
    end
    if chatEvents[event] then
        pcall(Hear,chatEvents[event],unit,...)
        return
    elseif event=="ZONE_CHANGED_NEW_AREA" then
        heard,waiting={},{}
    elseif event=="PLAYER_ENTERING_WORLD" then
        heard,waiting={},{}
        sightings,friendly,away={},{},false
        Seed(true)
    elseif event=="PLAYER_REGEN_ENABLED" then
        Seed(false)
    elseif event=="PLAYER_LEAVING_WORLD" then
        plates,away,heard,waiting={},true,{},{}
    elseif event=="NAME_PLATE_UNIT_ADDED" or event=="NAME_PLATE_UNIT_REMOVED" then
        if IsPlate(unit) then
            plates[unit]=event=="NAME_PLATE_UNIT_ADDED" and GetTime() or nil
            if plates[unit] then
                RememberWithTarget(unit,true)
            else
                local deadline=GetTime()+RECENT
                for _,old in pairs(sightings) do
                    if old.unit==unit or old.unit==unit.."target" then
                        old.expires=old.expires or deadline
                    end
                end
            end
            dirty=true
        end
        return
    elseif event=="NAME_PLATE_UNIT_BEHIND_CAMERA_CHANGED" then
        if IsPlate(unit) and Read(UnitExists,unit) then plates[unit]=plates[unit] or true;dirty=true end
        return
    elseif event=="UNIT_TARGET" then
        if IsPlate(unit) and Read(UnitExists,unit) then
            plates[unit]=plates[unit] or true
            Remember(unit,true)
        end
        if not Secret(unit) and type(unit)=="string" and PN.EnemyAlerts.IsSource(unit.."target") then
            RememberWithTarget(unit.."target")
            dirty=true
        end
        return
    elseif event=="PLAYER_SOFT_FRIEND_CHANGED" then
        RememberWithTarget("softfriend")
        dirty=true
        return
    elseif immediate[event] then
        RememberWithTarget(immediate[event])
        if event=="PLAYER_SOFT_ENEMY_CHANGED" and not Read(UnitExists,"softenemy") then
            Remember("anyenemy")
        end
        dirty=true
        return
    elseif event~="PLAYER_REGEN_ENABLED" and event~="DISPLAY_SIZE_CHANGED" and event~="UI_SCALE_CHANGED" then
        dirty=true
        return
    end
    Nearby.Refresh(true)
end)
-- Recover a missed nameplate-added event without requiring a reload.
-- Never remove a live behind-camera token just because the frame is absent.
local rescan,probe=2,0
watcher:SetScript("OnUpdate",function(_,dt)
    if away then return end
    rescan,probe=rescan+dt,probe+dt
    if rescan>=2 then
        rescan,probe=0,0
        if PN.Settings.Get().enabled and not PN.Plate.AlertMutedHere() then Seed(false) end
    end
    elapsed=elapsed+dt
    if urgent or elapsed>=(dirty and .08 or .20) then
        -- Probe missing tokens only. Keep expensive frame enumeration
        -- on the slower timer, even when combat events are frequent.
        if probe>=.20 then
            probe=0
            if PN.Settings.Get().enabled and not PN.Plate.AlertMutedHere() then ProbePlates() end
        end
        Nearby.Refresh()
    end
end)
