-- Optional PvP cues. Group reports and indirect evidence are never units,
-- saved profiles, tracking tags, or a basis for targeting/casting alerts.
local _,PN=...
local A={}
PN.Awareness=A
local function secret(x) return issecretvalue and issecretvalue(x) end
local function read(fn,...)
    if not fn then return end
    local ok,x,y=pcall(fn,...)
    if ok and not secret(x) then
        if secret(y) then return x end
        return x,y
    end
end
local function enabled()
    local c=PN.Settings.Get()
    if c.enabled and not PN.Plate.AlertMutedHere() and not PN.Plate.AlertPreviewShown() then return c end
end

local reports,sent,sources,contacts,muted,owners={},{},{},{},{},{}
local sendAt,quietUntil,cleanAt=0,0,0
local crowded,outnumbered=false,false
local prefix="GGScout1"
local registered=false
local function register()
    if registered then return true end
    if not (C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix) then return false end
    local ok,code=pcall(C_ChatInfo.RegisterAddonMessagePrefix,prefix)
    local codes=Enum and Enum.RegisterAddonMessagePrefixResult
    registered=ok and not secret(code) and code~=false and (not codes or type(code)~="number"
        or code==codes.Success or code==codes.DuplicatePrefix)
    return registered
end
local function reset()
    reports,sent,sources,contacts,muted,owners={},{},{},{},{},{}
    crowded,outnumbered=false,false
    sendAt,quietUntil,cleanAt=0,0,0
end
local icons={
    pet="Interface\\Icons\\Ability_Hunter_BeastCall",
    debuff="Interface\\Icons\\Spell_Shadow_ShadowWordPain",
    crowd="Interface\\Icons\\Ability_Warrior_BattleShout",
    report="Interface\\Icons\\INV_Misc_Spyglass_02",
    arrival="Interface\\Icons\\Ability_Hunter_SniperShot",
}
-- One optional popup per three seconds, including big pulls. Dismissal
-- does not reset the repeat window. Core threats have independent timers.
local function show(c,kind,key,name,label,level)
    local now=GetTime()
    key=kind..":"..key
    if now<quietUntil or (muted[key] and now<muted[key]) then return end
    muted[key]=now+math.max(5,tonumber(c.alertThrottle) or 60)
    if PN.Plate.ShowAlert(name,label,level,nil,icons[kind],kind) then
        quietUntil=now+3
        if c.alertExtraSoundId and c.alertExtraSoundId~="none" then
            pcall(PN.AlertSound.Play,c.alertExtraSoundId)
        end
    end
end

-- Use the client-provided identity only. A sender name can supply the
-- surname on Forever, but a conflicting or incomplete identity is rejected.
local factions={human="Alliance",nightelf="Alliance",dwarf="Alliance",gnome="Alliance",
    orc="Horde",troll="Horde",tauren="Horde",scourge="Horde",undead="Horde"}
function A.OpponentInfo(guid,sender)
    if not GetPlayerInfoByGUID or secret(guid) or type(guid)~="string"
        or not guid:match("^Player%-") or guid==read(UnitGUID,"player") then return end
    local ok,_,token,_,race,_,who,_,level=pcall(GetPlayerInfoByGUID,guid)
    if not ok then return end
    if secret(race) or secret(who) then return end
    -- A local speech event can arrive before the GUID cache is populated.
    -- Only a missing result is retryable, never a rejected identity.
    if race==nil or who==nil then return nil,nil,nil,nil,true end
    if type(race)~="string" or type(who)~="string" then return end
    local faction=factions[race:lower():gsub("%s","")]
    local mine=read(UnitFactionGroup,"player")
    if not faction or faction==mine or (mine~="Horde" and mine~="Alliance") then return end
    local key,name=PN.Data.Key(sender or who)
    local id,display=PN.Data.Key(who)
    if not key or not id then return end
    if key~=id then
        if key==id:match("^(%S+) ") then key,name=id,display
        elseif id~=key:match("^(%S+) ") then return end
    end
    if #name>64 or not name:match("^[%a\128-\255']+ [%a\128-\255']+$")
        or key==PN.Data.Key(PN.MyFullName()) then return end
    if secret(token) or type(token)~="string" or not PN.Tags.ClassColor(token) then token=nil end
    if secret(level) or type(level)~="number" or level<=0 or level>=1000 then level=nil end
    return name,key,token,level
end

-- A live unit takes precedence over cached or GUID-only identification.
-- A pet or DoT can persist after its owner has gone away.
local function owner(guid,source)
    if type(guid)~="string" or not guid:match("^Player%-") then return end
    local unit=source or read(UnitTokenFromGUID,guid)
    if unit and read(UnitGUID,unit)==guid then
        if read(UnitIsFriend,"player",unit) or read(UnitIsUnit,"player",unit)
            or read(UnitIsDeadOrGhost,unit) then return end
        local key,name=read(PN.EnemyAlerts.VisibleEnemy,unit)
        if key then return name end
    end
    local old=owners[guid]
    if old and GetTime()-old.at<=10 then return old.name end
    -- An owner can be beyond nameplate range. Only use a full name
    -- confirmed by the game, and keep this evidence out of live counts.
    local name=A.OpponentInfo(guid)
    return name
end

function A.Pet(unit)
    local c=GuildGateDB.settings
    if not c.alertPet or PN.Plate.AlertPreviewShown() or not read(UnitIsOtherPlayersPet,unit)
        or not read(UnitIsVisible,unit) or read(UnitIsDeadOrGhost,unit)
        or read(UnitIsFriend,"player",unit) or not read(UnitIsEnemy,"player",unit) then return end
    local guid=read(UnitOwnerGUID,unit)
    local id=guid or read(UnitGUID,unit)
    if type(id)~="string" then return end
    local key="pet:"..id
    local prev=contacts[key]
    local now=GetTime()
    contacts[key]=now
    if not prev or now-prev>=10 then
        local name=owner(guid)
        if not name or not PN.Plate.TrackedSighting(name,nil,"Pet nearby") then
            show(c,"pet",id,name or "Hostile pet",name and "Their pet is nearby" or "Owner unknown")
        end
    end
end

local function effects(info)
    local c=enabled()
    if not c or not c.alertDebuff or secret(info) or not info or secret(info.isFullUpdate) or info.isFullUpdate
        or secret(info.addedAuras) or type(info.addedAuras)~="table" then return end
    for _,a in ipairs(info.addedAuras) do
        if not secret(a) and not secret(a.isHarmful) and a.isHarmful==true then
            local unit=not secret(a.sourceUnit) and a.sourceUnit or nil
            local guid
            if not secret(a.auraInstanceID) and a.auraInstanceID then
                guid=read(C_UnitAuras and C_UnitAuras.GetAuraCasterGUID,"player",a.auraInstanceID)
            end
            if not guid and unit then guid=read(UnitGUID,unit) end
            local name=owner(guid,unit)
            if name then
                local label="Applied a debuff"
                if not secret(a.name) and type(a.name)=="string" and #a.name>0 and #a.name<=32 and not a.name:find("[|%c]") then
                    label="Applied "..a.name
                end
                if not PN.Plate.TrackedSighting(name,nil,label) then
                    show(c,"debuff",guid,name,label)
                end
            end
        end
    end
end

local function nearbyMember(unit)
    if read(UnitIsUnit,unit,"player") or read(UnitIsDeadOrGhost,unit)
        or read(UnitIsConnected,unit)==false then return false end
    local visible=read(UnitIsVisible,unit)
    if visible==nil or (visible and not read(UnitIsFriend,"player",unit)) then return nil end
    if not visible then return false end
    local dist,valid=read(UnitDistanceSquared,unit)
    if valid and type(dist)=="number" then return dist>=0 and dist<=1600 end
    local close,checked=read(UnitInRange,unit)
    if checked then return close==true end
    return nil
end
local function group()
    local raid=read(IsInRaid)
    local size=read(GetNumGroupMembers) or 0
    if size<2 then return end
    local instance=LE_PARTY_CATEGORY_INSTANCE and read(IsInGroup,LE_PARTY_CATEGORY_INSTANCE)
    local channel=instance and "INSTANCE_CHAT" or (raid and "RAID" or "PARTY")
    return channel,raid and "raid" or "party",math.min(size,raid and 40 or 4)
end
local function reporter(sender)
    local _,base,n=group()
    if not base or type(sender)~="string" or sender:find("[|%c]") then return end
    local key=PN.Data.Key(sender)
    if not key or key==PN.Data.Key(PN.MyFullName()) then return end
    for i=1,n do
        local u=base..i
        if read(UnitExists,u) and key==PN.Data.Key(read(PN.Data.UnitFullName,u)) and nearbyMember(u) then
            return u
        end
    end
end
local function validName(name)
    return type(name)=="string" and #name<=64 and name:match("^[%a\128-\255']+ [%a\128-\255']+$")
end
local function here()
    local map=read(C_Map and C_Map.GetBestMapForUnit,"player")
    if type(map)=="number" and map>0 then return tostring(map) end
    local zone=read(GetZoneText)
    if type(zone)=="string" and #zone>0 and #zone<=80 and not zone:find("[:|%c]") then
        return "z"..zone
    end
end
local function receive(p,msg,channel,sender)
    if secret(p) or p~=prefix or secret(msg) or secret(channel) or secret(sender)
        or type(msg)~="string" or #msg>240 then return end
    local c=enabled()
    if not c or not c.receiveSightings or (channel~="PARTY" and channel~="RAID" and channel~="INSTANCE_CHAT") or channel~=group() then return end
    local map,stamp,body=msg:match("^([^:]+):(%d+):(.+)$")
    local clock=read(GetServerTime)
    if not stamp or not clock or map~=here() then return end
    local age=clock-tonumber(stamp)
    if age< -1 or age>=8 then return end
    local now=GetTime()
    local u=reporter(sender)
    if not u or (sources[u] and now-sources[u]<1.5) then return end
    sources[u]=now
    local n=0
    for entry in body:gmatch("[^;]+") do
        n=n+1
        if n>3 then break end
        local name,token,lv=entry:match("^([^,]+),([A-Z]*),(%d+)$")
        if validName(name) and #token<16 and tonumber(lv)<=100 and (token=="" or PN.Tags.ClassColor(token)) then
            local key=PN.Data.Key(name)
            if key~=PN.Data.Key(PN.MyFullName()) and (not contacts[key] or now-contacts[key]>=10) then
                local prev=reports[key]
                reports[key]={key=key,name=name,token=token~="" and token or nil,
                    level=tonumber(lv)>0 and tonumber(lv) or nil,
                    class=channel=="INSTANCE_CHAT" and "Instance report" or (channel=="RAID" and "Raid report" or "Party report"),
                    report=true,source=u,map=map,expires=now+8-math.max(0,age),fresh=not prev}
            end
        end
    end
end


-- Low-volume, best-effort packets. Never queue a stale sighting or use
-- guild chat. Only locally observed hostile plates are eligible.
local function broadcast(live,now)
    local channel=group()
    if not channel or now<sendAt or not register() or (PN.Sync and PN.Sync.QueueLength()>0) then return end
    local map,clock=here(),read(GetServerTime)
    if not map or not clock then return end
    local text=map..":"..clock..":"
    local count=0
    for k,e in pairs(live) do
        if e.unit and e.unit:match("^nameplate%d+$") and validName(e.name)
            and (not sent[k] or now-sent[k]>=6) then
            local row=e.name..","..(e.token or "")..","..(e.level or 0)..";"
            if #text+#row>240 then break end
            text=text..row
            sent[k]=now
            count=count+1
            if count>=3 then break end
        end
    end
    if count>0 then
        sendAt=now+2
        read(C_ChatInfo.SendAddonMessage,prefix,text,channel)
    end
end
local function nearbyAllies()
    local _,base,size=group()
    local total=1
    for i=1,size or 0 do
        local u=base..i
        if read(UnitExists,u) then
            local close=nearbyMember(u)
            -- An unknown distance cannot establish that we are outnumbered.
            if close==nil then return end
            if close then total=total+1 end
        end
    end
    return total
end
local function cleanup(now)
    if now<cleanAt then return end
    cleanAt=now+10
    for k,t in pairs(sent) do if now-t>=6 then sent[k]=nil end end
    for k,t in pairs(contacts) do if now-t>=10 then contacts[k]=nil end end
    for k,t in pairs(muted) do if now>=t then muted[k]=nil end end
    for k,o in pairs(owners) do if now-o.at>10 then owners[k]=nil end end
end
function A.Update(live,rows,c,now)
    if PN.Plate.AlertPreviewShown() then return end
    if not (c.receiveSightings or c.shareSightings or c.alertArrival or c.alertDebuff or c.alertPet
        or c.alertOutnumbered or c.alertCrowd) then
        if next(contacts) or next(sent) or next(reports) or next(owners) or crowded or outnumbered then reset() end
        return
    end
    cleanup(now)
    if c.shareSightings then broadcast(live,now) end
    local count,arrivals,first=0,0,nil
    for k,e in pairs(live) do
        if e.unit then
            count=count+1
            reports[k]=nil
            if (c.alertPet or c.alertDebuff) and e.guid then owners[e.guid]={name=e.name,at=now} end
        end
        if e.unit or e.arrived then
            if c.alertArrival and not e.warned and (not contacts[k] or now-contacts[k]>=10)
                and not PN.Tracking.Is(e.name) then
                arrivals=arrivals+1
                first=first or e
            end
            contacts[k]=now
        end
    end
    local big=c.alertCrowd and count>=c.crowdThreshold
    local allies=c.alertOutnumbered and count>=2 and nearbyAllies()
    local danger=allies and count>allies
    if (big and not crowded) or (danger and not outnumbered) then
        show(c,"crowd","players",count.." enemies nearby",danger and ("Outnumbered  "..count.." vs "..allies) or "Enemy group nearby")
    elseif arrivals>1 then
        show(c,"crowd","arrivals",arrivals.." new enemies","Players nearby")
    elseif first then
        show(c,"arrival",first.key,first.name,"New enemy nearby",first.level)
    end
    crowded,outnumbered=big,danger
    if not c.receiveSightings then
        if next(reports) then reports={} end
        return
    end
    register()
    if not next(reports) then return end
    local map,checked=here(),{}
    for k,e in pairs(reports) do
        if checked[e.source]==nil then checked[e.source]=nearbyMember(e.source)==true end
        if now>=e.expires or not checked[e.source] or e.map~=map then
            reports[k]=nil
        elseif not live[k] then
            if c.showNearbyEnemies then rows[#rows+1]=e end
            if e.fresh and not PN.Plate.TrackedSighting(e.name,e.level,e.class) and c.alertReport then
                show(c,"report",k,e.name,e.class)
            end
            e.fresh=false
        end
    end
end

-- Only write on login / a feature toggle. Never fight the player's own
-- adjustments or repeatedly try a value that this client clamps.
local plateDefaults={nameplateShowEnemies=1,nameplateShowAll=1,
    nameplateMaxDistance=45,nameplatePlayerMaxDistance=45}
local plateMode
function A.ApplyPlateSettings()
    local cfg=PN.Settings.Get()
    local on=cfg.enabled and cfg.showNearbyEnemies or false
    if plateMode==on or read(InCombatLockdown) then return end
    local get=C_CVar and C_CVar.GetCVar or GetCVar
    local set=C_CVar and C_CVar.SetCVar or SetCVar
    if not get or not set then return end
    local saved=GuildGateDB.originalNameplates
    if type(saved)~="table" then saved={} end
    for key,want in pairs(plateDefaults) do
        local current=tonumber((read(get,key)))
        local old=saved[key]
        if type(old)~="table" or type(old.before)~="number" or type(old.applied)~="number" then old=nil end
        if current then
            if old and current~=old.applied then
                -- A later user edit takes precedence, including across reloads.
                saved[key]=nil
            elseif on and current<want then
                pcall(set,key,tostring(want))
                local actual=tonumber((read(get,key)))
                if actual and actual~=current then
                    saved[key]={before=old and old.before or current,applied=actual}
                end
            elseif not on and old then
                pcall(set,key,tostring(old.before))
                if tonumber((read(get,key)))==old.before then saved[key]=nil end
            end
        end
    end
    plateMode=on
    GuildGateDB.originalNameplates=next(saved) and saved or nil
end

function A.Diagnostics()
    local function setting(key)
        local value=read(C_CVar and C_CVar.GetCVar or GetCVar,key)
        if value=="1" or value==true then return "on" end
        if value=="0" or value==false then return "off" end
        return "unknown"
    end
    local cfg=PN.Settings.Get()
    local range=read(C_CVar and C_CVar.GetCVar or GetCVar,"nameplateMaxDistance")
    local playerRange=read(C_CVar and C_CVar.GetCVar or GetCVar,"nameplatePlayerMaxDistance")
    local pings=read(C_Ping and C_Ping.IsPingSystemEnabled)
    local lines={"Enemy nameplates  "..setting("nameplateShowEnemies").."     Always show  "..setting("nameplateShowAll"),
        "Plate range  "..(tonumber(range) and (range.." yd") or "unknown").."     Players  "..(tonumber(playerRange) and (playerRange.." yd") or "unknown"),
        "Cast alerts  "..(cfg.alertCastTargeted and "on" or "off"),
        "WoW ping system  "..(pings==true and "on" or pings==false and "off" or "unknown"),
        not cfg.enabled and "GuildGate is off." or PN.Plate.AlertMutedHere() and "Alerts are muted in this area."
            or cfg.alertThreatTrackedOnly and "Threat alerts are limited to tracked players." or "No area or tracked-player filter active."}
    return table.concat(lines,"\n")
end
A.Reset=reset
local frame=CreateFrame("Frame")
for _,event in ipairs({"PLAYER_ENTERING_WORLD","PLAYER_LEAVING_WORLD","GROUP_ROSTER_UPDATE","CHAT_MSG_ADDON","UNIT_AURA"}) do
    pcall(frame.RegisterEvent,frame,event)
end
frame:SetScript("OnEvent",function(_,event,a,b,...)
    if event=="UNIT_AURA" then
        if not secret(a) and a=="player" and GuildGateDB and GuildGateDB.settings and GuildGateDB.settings.alertDebuff then
            pcall(effects,b)
        end
    elseif event=="CHAT_MSG_ADDON" then
        pcall(receive,a,b,...)
    elseif event=="GROUP_ROSTER_UPDATE" then
        reports,sources={},{}
    else
        reset()
        if event=="PLAYER_ENTERING_WORLD" then
            A.ApplyPlateSettings()
            local c=PN.Settings.Get()
            if c.shareSightings or c.receiveSightings then register() end
        end
    end
end)

