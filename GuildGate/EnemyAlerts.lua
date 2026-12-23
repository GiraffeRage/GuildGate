-- Local PvP warnings. Only consume readable events for nearby player units.
-- A disappearing plate is never evidence of stealth.
local _, PN = ...
local Alerts = {}
PN.EnemyAlerts = Alerts

local spells = {
    [1784]="Stealth", [1785]="Stealth", [1786]="Stealth", [1787]="Stealth",
    [5215]="Prowl", [6783]="Prowl", [9913]="Prowl",
    [1856]="Vanish", [1857]="Vanish", [11327]="Vanish", [11329]="Vanish",
    [20580]="Shadowmeld", -- active Night Elf racial, never the passive
    [66]="Lesser Invisibility", [885]="Invisibility", [10228]="Greater Invisibility",
    [16380]="Greater Invisibility", [32612]="Invisibility", [110959]="Greater Invisibility",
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

-- Some builds report the effect under a different ID from the cast.
-- Match only the full spell name. Detect Invisibility and the passive
-- Shadowmeld bonus must never count as entering stealth.
local invisibility = {["Invisibility"]=true, ["Lesser Invisibility"]=true, ["Greater Invisibility"]=true}
local function HiddenSpell(id, name)
    if Secret(id) then return end
    if spells[id] then return spells[id] end
    if Secret(name) then return end
    if invisibility[name] then return name end
end

local function CastSpell(id)
    if Secret(id) or type(id)~="number" then return end
    if spells[id] then return spells[id] end
    return HiddenSpell(id, Read(C_Spell and C_Spell.GetSpellName,id))
end

local function Enemy(unit, previous, hiding)
    if not Read(UnitIsPlayer,unit) or Read(UnitIsUnit,unit,"player") then return end
    if Read(UnitIsDeadOrGhost,unit) or Read(UnitIsFriend,"player",unit) then return end
    -- A hidden player can stop being attackable before the aura update.
    -- Only retain hostility for the very same, still-present nameplate.
    if not (Read(UnitIsEnemy,"player",unit) or Read(UnitCanAttack,"player",unit)) then
        if not (hiding and previous and previous.guid and unit:match("^nameplate")
            and Read(UnitGUID,unit)==previous.guid) then return end
    end
    local ok,first,last=pcall(UnitName,unit)
    if not ok or Secret(first) or Secret(last) then return end
    -- The last visible name is safe to reuse only with a matching GUID.
    if not first or first=="" or first==UNKNOWNOBJECT or first==UNKNOWN then
        if hiding and previous and previous.guid and unit:match("^nameplate")
            and Read(UnitGUID,unit)==previous.guid then return previous.key,previous.name end
        return
    end
    if type(first)~="string" then return end
    if not first:find("[%s%-]") and type(last)=="string" and last:match("^[^%s%-]+$") then
        first=first.." "..last
    end
    local key,name=PN.Data.Key(first)
    if not key or name==UNKNOWNOBJECT or name==UNKNOWN or name:find("[|%c]") then return end
    return key,name
end

-- The nearby list uses the live checks only, without stealth history.
function Alerts.VisibleEnemy(unit)
    if UnitIsVisible and not Read(UnitIsVisible,unit) then return end
    return Enemy(unit)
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
    if invisibility[spell] then return "Used "..spell end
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
            PN.Print(name.." "..label:sub(1,1):lower()..label:sub(2)..".")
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
    -- Repeat delay is per ability. A Prowl must not suppress a later
    -- Shadowmeld. Vanish and the immediate Stealth buff are one action.
    local key=kind
    local repeatDelay=tonumber(cfg.alertThrottle) or 60
    if kind=="stealth" then
        repeatDelay=PN.Settings.StealthDelay(cfg.alertStealthThrottle)
        key=invisibility[spell] and "Invisibility" or spell
        if (spell=="Vanish" or spell=="Stealth") and s.rogueAt and now-s.rogueAt<2 then return false end
    end
    if s[key] and now-s[key]<repeatDelay then return false end
    local level=Read(UnitLevel,unit)
    if type(level)~="number" or level<=0 then level=nil end
    if Warn(kind,name,level,spell,false,icon) then
        s[key]=now
        if spell=="Vanish" or spell=="Stealth" then s.rogueAt=now end
        return true
    end
end

local function AuraSpell(aura)
    if Secret(aura) or type(aura)~="table" then return end
    return HiddenSpell(aura.spellId,aura.name)
end

-- Ignore an unreadable slot without losing a later readable buff. An
-- incomplete scan can confirm a positive, but cannot establish removal.
local function Scan(unit)
    local get=C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
    if not get then return end
    local incomplete=false
    for i=1,80 do
        local ok,aura=pcall(get,unit,i,"HELPFUL")
        if not ok then return end
        if Secret(aura) then
            incomplete=true
        elseif not aura then
            if not incomplete then return false end
            return
        elseif Secret(aura.spellId) then
            incomplete=true
        else
            local spell=AuraSpell(aura)
            if spell then return spell end
        end
    end
end

local function UpdatedSpell(unit,info)
    local get=C_UnitAuras and C_UnitAuras.GetAuraDataByAuraInstanceID
    if not get or Secret(info.updatedAuraInstanceIDs) or not info.updatedAuraInstanceIDs then return end
    for _,instance in ipairs(info.updatedAuraInstanceIDs) do
        if not Secret(instance) then
            local spell=AuraSpell(Read(get,unit,instance))
            if spell then return spell end
        end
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
    local spell,scan,updated
    local previous=units[unit]
    local channel=event=="UNIT_SPELLCAST_CHANNEL_START"
    local casting=channel or event=="UNIT_SPELLCAST_START"
    if casting then
        if not cfg.alertCastTargeted then return end
        -- Stealth abilities use the successful cast/aura path only.
        if CastSpell(id) then return end
    elseif event=="UNIT_SPELLCAST_SUCCEEDED" then
        if not cfg.alertStealth or Secret(id) then return end
        spell=CastSpell(id)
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
            if info and not info.isFullUpdate then
                if info.updatedAuraInstanceIDs then
                    updated=UpdatedSpell(unit,info)
                else
                    local state=previous and players[previous.key]
                    if not (info.removedAuraInstanceIDs and state and state.hidden) then return end
                end
            end
            scan=true
        end
    elseif event=="UNIT_TARGET" and not cfg.alertTargeted then return end

    if PN.Plate.AlertPreviewShown() or PN.Plate.AlertMutedHere() then return end
    local key,name=Enemy(unit,previous,spell or scan)
    if not key then
        -- A transient loss of attackability can arrive just before the
        -- successful stealth cast. Retain only the same readable plate.
        if not (previous and previous.guid and unit:match("^nameplate")
            and Read(UnitGUID,unit)==previous.guid) then units[unit]=nil end
        return
    end
    if cfg.alertThreatTrackedOnly and not PN.Tracking.Is(name) then return end
    local known=previous and previous.key==key
    local guid=Read(UnitGUID,unit)
    if known and guid and previous.guid and guid~=previous.guid then known=false end
    -- A confirmed cast or a readable aura transition can arrive after the
    -- model fades. A lost nameplate, by itself, is never a stealth signal.
    if UnitIsVisible and not Read(UnitIsVisible,unit) then
        if not (known and (spell or scan) and unit:match("^nameplate")) then return end
    elseif not known or (guid and not previous.guid) then
        units[unit]={key=key,guid=guid,name=name}
    end
    local now=GetTime()
    local s=State(key,now)
    if casting then
        if not TargetingMe(unit) then return end
        local label,icon=CastDetails(id,channel)
        return Notify(s,"cast",unit,name,label,now,cfg,icon)
    end
    if cfg.alertStealth and (scan or (not known and not spell)) then
        local found=updated or Scan(unit)
        if found~=nil then
            if scan and known and found and s.hidden~=nil and found~=s.hidden then spell=found end
            s.hidden=found
        end
    end
    if spell then
        s.hidden=spell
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
