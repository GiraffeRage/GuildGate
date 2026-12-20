-- Local PvP warnings. Only consume readable events for nearby player units.
-- A disappearing plate is never evidence of stealth.
local _, PN = ...
local Alerts = {}
PN.EnemyAlerts = Alerts

local spells = {
    [1784]="Stealth", [1785]="Stealth", [1786]="Stealth", [1787]="Stealth",
    [5215]="Prowl", [6783]="Prowl", [9913]="Prowl",
    [1856]="Vanish", [1857]="Vanish", [11327]="Vanish", [11329]="Vanish",
    [20580]="Shadowmeld",
}
local soundKeys = {target="alertTargetSoundId",stealth="alertStealthSoundId",cast="alertCastSoundId"}
local icons = {
    cast="Interface\\Icons\\Spell_Arcane_Blast",
    target="Interface\\Icons\\Ability_Hunter_SniperShot",
    stealth="Interface\\Icons\\Ability_Stealth",
}

local function Secret(value)
    return issecretvalue and issecretvalue(value)
end

local function Read(fn,...)
    if not fn then return end
    local ok,value=pcall(fn,...)
    if ok and not Secret(value) then return value end
end

local function Enemy(unit)
    if not Read(UnitIsPlayer,unit) or Read(UnitIsUnit,unit,"player") then return end
    if Read(UnitIsDeadOrGhost,unit) or Read(UnitIsFriend,"player",unit) then return end
    if not (Read(UnitIsEnemy,"player",unit) or Read(UnitCanAttack,"player",unit)) then return end
    local ok,first,last=pcall(UnitName,unit)
    if not ok or Secret(first) or Secret(last) or type(first)~="string" or first=="" then return end
    if not first:find("[%s%-]") and type(last)=="string" and last:match("^[^%s%-]+$") then
        first=first.." "..last
    end
    local key,name=PN.Data.Key(first)
    if not key or name==UNKNOWNOBJECT or name==UNKNOWN or name:find("[|%c]") then return end
    return key,name
end

-- Test the particular enemy at the instant of the action. A cached
-- target, or another enemy looking at the player, cannot qualify it.
local function TargetingMe(unit)
    return Read(UnitIsUnit,unit.."target","player")==true
end

local function CastDetails(id,channel)
    local verb=channel and "Channeling" or "Casting"
    if not Secret(id) and type(id)=="number" and C_Spell then
        local name=Read(C_Spell.GetSpellName,id)
        if type(name)=="string" and name~="" and #name<=90 and not name:find("[|%c]") then
            local icon=Read(C_Spell.GetSpellTexture,id)
            return verb.." "..name,type(icon)=="number" and icon>0 and icon or nil
        end
    end
    return verb.." a spell"
end

local function AlertLabel(kind,spell)
    if kind=="target" then return "Targeting you!" end
    if kind=="cast" then return spell end
    return "Entered stealth"..(spell and spell~="Stealth" and " ("..spell..")" or "")
end

local function Sample(kind)
    if kind=="cast" then return "Casting Frostbolt","Interface\\Icons\\Spell_Frost_FrostBolt02" end
    return "Vanish",icons[kind]
end

function Alerts.TourExample(parent,kind)
    local spell,icon=Sample(kind)
    return PN.Plate.TourAlert(parent,kind,AlertLabel(kind,spell),icon)
end

local function Warn(kind,name,level,spell,sample,icon)
    local label=AlertLabel(kind,spell)
    local frame=PN.Plate.ShowAlert(name,label,level,nil,icon or icons[kind],kind,sample)
    if not frame then return false end
    if not sample then
        if kind=="target" then
            PN.Print(name.." is targeting you!")
        elseif kind=="cast" then
            PN.Print(name.." is "..label:sub(1,1):lower()..label:sub(2).." while targeting you.")
        else
            PN.Print(name.." entered stealth"..(spell=="Stealth" and "." or " ("..spell..")."))
        end
    end
    local cfg=PN.Settings.Get()
    local sound=cfg[soundKeys[kind]]
    if sound and sound~="none" then pcall(PN.AlertSound.Play,sound) end
    return true
end

function Alerts.Preview(kind)
    if not icons[kind] then return end
    if PN.Plate.AlertPreviewShown() then
        PN.Plate.SetAlertPreview(false)
        PN.Options.SyncAlertButton()
    end
    local spell,icon=Sample(kind)
    Warn(kind,"Briar Moon",60,spell,true,icon)
end

-- Keep independent repeat windows. A targeting warning must never mute the
-- Vanish that follows it. Store only short-lived state, never Gate Notes.
local players,units={},{}
local sweepAt=0
local function State(key,now)
    if now>=sweepAt then
        for k,s in pairs(players) do
            if now-s.at>300 then players[k]=nil end
        end
        sweepAt=now+60
    end
    local s=players[key] or {}
    players[key],s.at=s,now
    return s
end

local function Notify(s,kind,unit,name,spell,now,cfg,icon)
    if s[kind] and now-s[kind]<(tonumber(cfg.alertThrottle) or 60) then return false end
    local level=Read(UnitLevel,unit)
    if type(level)~="number" or level<=0 then level=nil end
    if Warn(kind,name,level,spell,false,icon) then
        s[kind]=now
        return true
    end
end

local function AuraSpell(aura)
    if Secret(aura) or type(aura)~="table" then return end
    local id=aura.spellId
    if not Secret(id) then return spells[id] end
end

-- On initial sight, establish a baseline. Only a new aura or a confirmed
-- successful cast is an entry into stealth. Never infer it from plate loss.
local function Scan(unit)
    local get=C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
    if not get then return end
    for i=1,40 do
        local ok,aura=pcall(get,unit,i,"HELPFUL")
        if not ok or Secret(aura) then return end
        if not aura then return false end
        if Secret(aura.spellId) then return end
        local spell=AuraSpell(aura)
        if spell then return spell end
    end
end

local function Detect(event,unit,info,id)
    if event=="PLAYER_ENTERING_WORLD" then
        players,units={},{}
        return
    end
    if Secret(unit) or type(unit)~="string" then return end
    if unit~="target" and unit~="focus" and unit~="mouseover" and not unit:match("^nameplate%d+$") then return end
    if event=="NAME_PLATE_UNIT_REMOVED" then units[unit]=nil; return end
    local cfg=GuildGateDB and GuildGateDB.settings or PN.Settings.Get()
    if not cfg.enabled or not (cfg.alertTargeted or cfg.alertStealth or cfg.alertCastTargeted) then return end
    local spell,scan
    local channel=event=="UNIT_SPELLCAST_CHANNEL_START"
    local casting=channel or event=="UNIT_SPELLCAST_START"
    if casting then
        if not cfg.alertCastTargeted then return end
        -- Stealth abilities use the successful cast/aura path only.
        if not Secret(id) and spells[id] then return end
    elseif event=="UNIT_SPELLCAST_SUCCEEDED" then
        if not cfg.alertStealth or Secret(id) then return end
        spell=spells[id]
        if not spell then return end
    elseif event=="UNIT_AURA" then
        if not cfg.alertStealth or Secret(info) then return end
        if info and not Secret(info.addedAuras) and info.addedAuras then
            for _,a in ipairs(info.addedAuras) do
                spell=AuraSpell(a)
                if spell then break end
            end
        end
        if not spell then
            -- Ignore unrelated changes. With a delta update, only a
            -- previously active stealth aura needs a removal check.
            if info and not info.isFullUpdate and not info.updatedAuraInstanceIDs then
                local previous=players[units[unit]]
                if not (info.removedAuraInstanceIDs and previous and previous.hidden) then return end
            end
            scan=true
        end
    elseif event=="UNIT_TARGET" and not cfg.alertTargeted then return end

    if PN.Plate.AlertPreviewShown() or PN.Plate.AlertMutedHere() then return end
    local key,name=Enemy(unit)
    if not key then units[unit]=nil;return end
    if cfg.alertThreatTrackedOnly and not PN.Tracking.Is(name) then return end
    -- Vanish can hide the model during the cast event itself. Accept a
    -- positive spell signal for the same nearby unit until its plate goes.
    local known=units[unit]==key
    if UnitIsVisible and not Read(UnitIsVisible,unit) and not (known and spell and unit:match('^nameplate')) then return end
    units[unit]=key
    local now=GetTime()
    local s=State(key,now)
    if casting then
        if not TargetingMe(unit) then return end
        local label,icon=CastDetails(id,channel)
        return Notify(s,"cast",unit,name,label,now,cfg,icon)
    end
    if cfg.alertStealth and (scan or (not known and not spell)) then
        local found=Scan(unit)
        if found~=nil then
            if scan and found and s.hidden==false then spell=found end
            s.hidden=not not found
        end
    end
    if spell then
        s.hidden=true
        if cfg.alertStealthTargetOnly and not TargetingMe(unit) then return end
        return Notify(s,"stealth",unit,name,spell,now,cfg)
    end
    if cfg.alertTargeted and event~="UNIT_AURA" then
        local targeted=Read(UnitIsUnit,unit.."target","player")
        if targeted then
            local changed=not s.targeting or not known
            s.targeting=true
            if changed then return Notify(s,"target",unit,name,nil,now,cfg) end
        elseif targeted==false or (targeted==nil and Read(UnitExists,unit..'target')==false) then
            s.targeting=false
        end
    end
end

function Alerts.Check(...)
    -- Restricted maps and clients may reject an entire API call.
    local ok,shown=pcall(Detect,...)
    return ok and shown or false
end

local watcher=CreateFrame("Frame")
for _,event in ipairs({"PLAYER_ENTERING_WORLD","UNIT_TARGET","UNIT_SPELLCAST_SUCCEEDED",
    "UNIT_SPELLCAST_START","UNIT_SPELLCAST_CHANNEL_START","UNIT_AURA","PLAYER_FOCUS_CHANGED"}) do
    pcall(watcher.RegisterEvent,watcher,event)
end
watcher:SetScript("OnEvent",function(_,event,unit,...)
    if event=="PLAYER_FOCUS_CHANGED" then unit="focus" end
    Alerts.Check(event,unit,...)
end)
return Alerts
