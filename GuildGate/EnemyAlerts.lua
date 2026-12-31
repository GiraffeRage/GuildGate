-- Local PvP warnings. Only consume readable events for nearby player units.
-- Confirmed abilities and optional, uncertain hints are kept separate.
local _, PN = ...
local Alerts = {}
PN.EnemyAlerts = Alerts

local spells = {
    [1784]="Stealth", [1785]="Stealth", [1786]="Stealth", [1787]="Stealth",
    [5215]="Prowl", [6783]="Prowl", [9913]="Prowl",
    [1856]="Vanish", [1857]="Vanish", [26889]="Vanish", [11327]="Vanish", [11329]="Vanish",
    [20580]="Shadowmeld", [58984]="Shadowmeld", -- active Night Elf racial, never the passive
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
-- Match the client's localized spell titles, including unlisted ranks.
-- Use active player abilities as references, never passive or pet effects.
local spellNames={Stealth="Stealth",Vanish="Vanish",Prowl="Prowl",Shadowmeld="Shadowmeld"}
local nextNames=0
local function MatchName(name)
    if type(name)~="string" or name=="" then return end
    if invisibility[name] then return name end
    local lookup=C_Spell and C_Spell.GetSpellName or GetSpellInfo
    if not spellNames[name] and GetTime()>=nextNames and lookup then
        nextNames=GetTime()+30
        for id,kind in pairs(spells) do
            local label=Read(lookup,id)
            if type(label)=="string" and label~="" and label~=UNKNOWN and label~=UNKNOWNOBJECT then
                spellNames[label]=kind
            end
        end
    end
    return spellNames[name]
end
local function HiddenSpell(id, name)
    if Secret(id) then return end
    if spells[id] then return spells[id] end
    if Secret(name) or id==21009 or id==24450 or id==768 then return end
    return MatchName(name)
end

local function CastSpell(id)
    if Secret(id) or type(id)~="number" then return end
    if spells[id] then return spells[id] end
    return HiddenSpell(id, Read(C_Spell and C_Spell.GetSpellName or GetSpellInfo,id))
end

local function LateWindow(cfg)
    return cfg.alertLateStealth and 5 or 1.5
end
local function SameFadingUnit(unit,previous)
    if not previous or not previous.guid or Read(UnitGUID,unit)~=previous.guid then return false end
    local window=LateWindow(PN.Settings.Get())
    return GetTime()-previous.at<=window
end

-- Only accept a complete, readable player name. Never make a clickable
-- identity from a class, a placeholder, or the text of a spell or title.
local function AlternateName(unit,first)
    local guid=Read(UnitGUID,unit)
    local function full(value)
        if Secret(value) or type(value)~="string" or #value>96 then return end
        local clean=value:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r",""):match("^%s*(.-)%s*$")
        if not clean:match("^[%a\128-\255']+[ %-][%a\128-\255']+$") then return end
        if first and clean:match("^([^ %-]+)")~=first then return end
        return clean
    end
    if guid and UnitNameFromGUID then
        local valid=full((Read(UnitNameFromGUID,guid)))
        if valid then return valid end
    end
    if guid and GetPlayerInfoByGUID then
        local ok,_,_,_,_,_,name=pcall(GetPlayerInfoByGUID,guid)
        local valid=ok and full(name)
        if valid then return valid end
    end
    if not unit:match("^nameplate%d+$") then return end
    local plate=Read(C_NamePlate and C_NamePlate.GetNamePlateForUnit,unit)
    if not plate then return end
    local uf=plate.UnitFrame or plate.unitFrame
    if uf and uf.unit and uf.unit~=unit then return end
    local function label(v)
        if Secret(v) then return end
        if type(v)=="table" then v=Read(v.GetText,v) end
        return full(v)
    end
    return label(plate.namePlateUnitName) or label(plate.actorName)
        or (uf and (label(uf.unitName) or label(uf.name) or label(uf.nameText)
        or (uf.healthBar and label(uf.healthBar.unitName))))
end

local function Enemy(unit, previous, hiding)
    local player=Read(UnitIsPlayer,unit)
    if player==nil and Read(UnitIsHumanPlayer,unit)==true then player=true end
    if player==nil then
        local guid=Read(UnitGUID,unit)
        player=type(guid)=="string" and guid:match("^Player%-")
        if not guid then
            player=Read(UnitPlayerControlled,unit) and Read(UnitIsOtherPlayersPet,unit)==false
                and Read(UnitIsUnit,unit,"pet")==false and not Read(UnitCreatureType,unit)
        end
    end
    if not player or Read(UnitIsUnit,unit,"player") then return end
    if Read(UnitIsDeadOrGhost,unit) or Read(UnitIsFriend,"player",unit) then return end
    -- A hidden player can stop being attackable before the aura update.
    -- Never carry hostility to another player when a unit token changes.
    local enemy,attack=Read(UnitIsEnemy,"player",unit),Read(UnitCanAttack,"player",unit)
    local reaction=enemy==nil and attack==nil and Read(UnitReaction,"player",unit)
    if not (enemy or attack or (type(reaction)=="number" and reaction<=3)) then
        if not (hiding and SameFadingUnit(unit,previous)) then return end
    end
    local ok,first,last=PN.Data.UnitNameParts(unit)
    if not ok or Secret(first) or Secret(last) then return end
    -- The last visible name is safe to reuse only with a matching GUID.
    if not first or first=="" or first==UNKNOWNOBJECT or first==UNKNOWN then
        if hiding and SameFadingUnit(unit,previous) then return previous.key,previous.name end
        first,last=Read(AlternateName,unit),nil
    end
    if type(first)~="string" then return end
    if not first:find("[%s%-]") and type(last)=="string" and last:match("^[^%s%-]+$") then
        first=first.." "..last
    elseif not first:find("[%s%-]") then
        first=Read(AlternateName,unit,first) or first
    end
    local key,name=PN.Data.Key(first)
    if not key or name==UNKNOWNOBJECT or name==UNKNOWN or name:find("[|%c]") then return end
    return key,name
end

-- Only inspect normal client-provided unit tokens. A party target must
-- also be locally visible to this player. Group membership alone is not
-- evidence that the enemy is in the same area.
local direct = { target=true, anyenemy=true, focus=true, mouseover=true, softenemy=true, softinteract=true, softfriend=true, softtarget=true,
    pettarget=true, targettarget=true, focustarget=true, mouseovertarget=true }
-- A local NPC may be fighting a player whose own plate is outside
-- range. Follow just one NPC target, never an arbitrary target chain.
local npcTargets={}
local function addNpcSource(token)
    npcTargets[token.."target"]=token
end
addNpcSource("softenemy")
addNpcSource("softinteract")
addNpcSource("pettarget")
for i=1,40 do
    addNpcSource("raid"..i.."target")
    addNpcSource("raidpet"..i.."target")
    if i<=4 then
        addNpcSource("party"..i.."target")
        addNpcSource("partypet"..i.."target")
    end
    if i<=5 then addNpcSource("boss"..i) end
end

local function LocalNpc(unit)
    return Read(UnitExists,unit) and Read(UnitIsVisible,unit)
        and Read(UnitIsPlayer,unit)==false and not Read(UnitIsDeadOrGhost,unit)
        and not Read(UnitIsFriend,"player",unit)
        and (Read(UnitIsEnemy,"player",unit) or Read(UnitCanAttack,"player",unit))
end

function Alerts.IsSource(unit)
    if not Secret(unit) and (unit=="softfriendtarget" or unit=="softenemytarget" or unit=="softinteracttarget") then
        local source=unit:sub(1,-7)
        if Read(UnitIsVisible,source) and Read(UnitIsPlayer,source) then return true end
    end
    return not Secret(unit) and type(unit)=="string" and (direct[unit]
        or unit:match("^nameplate%d+$") or unit:match("^party%dtarget$")
        or unit:match("^raid%d%d?target$") or unit:match("^arena%d$")
        or unit:match("^nameplate%d+target$") or unit:match("^partypet%dtarget$")
        or unit:match("^raidpet%d%d?target$")
        or (npcTargets[unit] and LocalNpc(npcTargets[unit])))
end

local function LocalUnit(unit)
    if Read(UnitIsVisible,unit) then return true end
    if unit:match("^nameplate%d+$") then
        if not UnitIsVisible then return true end
        -- Forever can keep a live plate behind the camera.
        return Read(C_NamePlateManager and C_NamePlateManager.IsNamePlateUnitBehindCamera,unit)==true
            and Read(UnitExists,unit)==true
    end
    return not UnitIsVisible and (unit=="target" or unit=="mouseover")
end

-- Only for a fresh local event. The client's enemy flag can be ready
-- before the model or faction. Never use this to poll remote aliases.
function Alerts.DirectEnemy(unit)
    if not (unit=="target" or unit=="mouseover" or unit:match("^nameplate%d+$"))
        or not Read(UnitExists,unit) or Read(UnitIsPlayer,unit)~=true then return end
    local enemy=UnitIsEnemy and UnitIsEnemy("player",unit)
    if Secret(enemy) or enemy==false then return end
    if enemy~=true then
        -- A missing enemy flag alone is not evidence of hostility.
        local reaction=Read(UnitReaction,"player",unit)
        local guid=Read(UnitGUID,unit)
        if not unit:match("^nameplate%d+$") or Read(UnitCanAttack,"player",unit)~=true
            or type(guid)~="string" or not guid:match("^Player%-")
            or type(reaction)~="number" or reaction<1 or reaction>3 then return end
    end
    -- Caller protects this read. Fail closed on an unreadable identity.
    local friend=UnitIsFriend and UnitIsFriend("player",unit)
    local dead=UnitIsDeadOrGhost and UnitIsDeadOrGhost(unit)
    local self=UnitIsUnit and UnitIsUnit(unit,"player")
    if Secret(friend) or Secret(dead) or Secret(self) or friend or dead or self then return end
    local name=PN.Data.ContactName(unit)
    if name and not PN.Tracking.IsSelf(name) then return PN.Data.Key(name) end
end

function Alerts.VisibleEnemy(unit)
    if not Alerts.IsSource(unit) or not LocalUnit(unit) then return end
    return Enemy(unit)
end

-- Test the particular enemy at the instant of the action. A cached
-- target, or another enemy looking at the player, cannot qualify it.
local function TargetingMe(unit)
    local victim=unit.."target"
    local match=Read(UnitIsUnit,victim,"player")
    if match~=nil then return match end
    -- No name matching or cached targets. Both GUIDs must be readable now.
    local guid=Read(UnitGUID,victim)
    if type(guid)=="string" and guid:match("^Player%-") then
        return guid==Read(UnitGUID,"player")
    end
end

Alerts.TargetingMe=TargetingMe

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

local function Warn(kind,name,level,spell,sample,icon,late,detected)
    local label=detected and ("Detected "..spell) or AlertLabel(kind,spell)
    local frame=PN.Plate.ShowAlert(name,label,level,nil,icon or icons[kind],late and "late" or kind,sample)
    if not frame then return false end
    if not sample then
        if detected then
            PN.Print(name.." has an active "..spell.." effect.")
        elseif kind=="target" then
            PN.Print(name.." is targeting you!")
        elseif kind=="cast" then
            PN.Print(name.." is "..label:sub(1,1):lower()..label:sub(2).." while targeting you.")
        else
            PN.Print(name.." "..label:sub(1,1):lower()..label:sub(2)..".")
        end
    end
    local cfg=PN.Settings.Get()
    local sound=cfg[soundKeys[kind]]
    local state=frame and frame.__notice
    if sound and sound~="none" and not (state and state.upgraded) then pcall(PN.AlertSound.Play,sound) end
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
local players,units,departed={},{},{}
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

local function Notify(s,kind,unit,name,spell,now,cfg,icon,id,late,detected)
    -- Repeat delay is per ability. A Prowl must not suppress a later
    -- Shadowmeld. Vanish and the immediate Stealth buff are one action.
    local key=kind
    local repeatDelay=tonumber(cfg.alertThrottle) or 60
    if kind=="stealth" then
        repeatDelay=PN.Settings.StealthDelay(cfg.alertStealthThrottle)
        key=invisibility[spell] and "Invisibility" or spell
        if (spell=="Vanish" or spell=="Stealth") and s.rogueAt and now-s.rogueAt<2 then return false end
    end
    if kind=="cast" and cfg.alertPerSpell then
        repeatDelay=PN.Settings.StealthDelay(cfg.alertCastDelay)
        if not Secret(id) and type(id)=="number" then key="cast:"..id end
    end
    if s[key] and now-s[key]<repeatDelay then return false end
    local level=Read(UnitLevel,unit)
    if type(level)~="number" or level<=0 then level=nil end
    if Warn(kind,name,level,spell,false,icon,late,detected) then
        if kind=="stealth" then s.confirmedAt=now end
        s[key]=now
        if spell=="Vanish" or spell=="Stealth" then s.rogueAt=now end
        return true
    end
end

-- Possible stealth is opt-in. Only a recent, identified local plate can
-- qualify. A guess never advances the confirmed spell's repeat timer.
local candidates,losses,deaths={}, {}, {}
local facing,turnedAt
local function Motion(now)
    local angle=Read(GetPlayerFacing)
    if type(angle)=="number" then
        if facing and math.cos(angle-facing)<.94 then turnedAt=now end
        facing=angle
    end
    if Read(IsMouseButtonDown,"LeftButton") or Read(IsMouseButtonDown,"RightButton") then turnedAt=now end
    local speed=Read(GetUnitSpeed,"player")
    return (type(speed)=="number" and speed>7.5) or Read(IsMounted) or Read(UnitOnTaxi,"player")
end

local function HintEnabled(cfg)
    return cfg.enabled and cfg.alertStealth and cfg.alertPossibleStealth and not cfg.alertStealthTargetOnly
end

local function InCenter(unit)
    local plate=Read(C_NamePlate and C_NamePlate.GetNamePlateForUnit,unit)
    if not plate or not WorldFrame then return false end
    local x,y=plate:GetCenter()
    local scale=Read(plate.GetEffectiveScale,plate)
    local world=Read(WorldFrame.GetEffectiveScale,WorldFrame)
    local w,h=Read(WorldFrame.GetWidth,WorldFrame),Read(WorldFrame.GetHeight,WorldFrame)
    if Secret(x) or Secret(y) or not (x and y and scale and world and w and h) then return false end
    local u,v=x*scale/(w*world),y*scale/(h*world)
    return u>.07 and u<.93 and v>.07 and v<.93
end

local function ObservePlate(e,s,now)
    local unit=e.unit
    if not e.guid or not unit:match("^nameplate%d+$") or not Read(UnitIsVisible,unit) then return end
    local race
    if UnitRace then
        local ok,_,token=pcall(UnitRace,unit)
        if ok and not Secret(token) then race=token end
    end
    if e.token~="ROGUE" and e.token~="DRUID" and e.token~="MAGE" and race~="NightElf" then return end
    if not InCenter(unit) or Read(UnitIsDeadOrGhost,unit) or Read(UnitIsFriend,"player",unit) then return end
    local close=Read(CheckInteractDistance,unit,2)
    local near=Read(CheckInteractDistance,unit,4)
    local selected=e.selected or Read(UnitIsUnit,unit,"target")
    local aiming=s.lastTarget and now-s.lastTarget<=1.5
    local recentCast=s.castAt and now-s.castAt<=.6
    if near==false and not close then return end
    if close or selected or aiming or (near and recentCast) then
        candidates[e.key]={at=now,guid=e.guid,unit=unit,name=e.name,level=e.level}
    end
end

local function Possible(s,name,level,now,cfg,label)
    local delay=PN.Settings.StealthDelay(cfg.alertStealthThrottle)
    if (s.confirmedAt and now-s.confirmedAt<delay) or (s.hintAt and now-s.hintAt<delay) then return end
    if PN.Plate.ShowAlert(name,label or "Possible stealth",level,nil,icons.stealth,"possible") then
        s.hintAt=now
        if cfg.alertStealthSoundId and cfg.alertStealthSoundId~="none" then
            pcall(PN.AlertSound.Play,cfg.alertStealthSoundId)
        end
    end
end

function Alerts.ReviewLosses(live,cfg,now)
    for guid,at in pairs(deaths) do if now-at>6 then deaths[guid]=nil end end
    if not HintEnabled(cfg) or PN.Plate.AlertPreviewShown() then
        if next(candidates) or next(losses) then candidates,losses={},{} end
        return
    end
    local fast=Motion(now)
    for i=#losses,1,-1 do if now-losses[i]>2 then table.remove(losses,i) end end
    for key,v in pairs(candidates) do
        local s=players[key]
        local current=live[key]
        if (current and current.unit) or not s or s.guid~=v.guid or deaths[v.guid]
            or (cfg.alertThreatTrackedOnly and not PN.Tracking.Is(v.name))
            or (s.confirmedAt and s.confirmedAt>=v.at-1) or fast or (turnedAt and now-turnedAt<1)
            or now-v.at>1.8 then
            candidates[key]=nil
        elseif not v.lost then
            if Read(UnitExists,v.unit) or now-v.at>.8 then candidates[key]=nil else v.lost=now end
        elseif now-v.lost>=.45 then
            candidates[key]=nil
            local enabled=Read(GetCVarBool,"nameplateShowEnemies")
            local always=Read(GetCVarBool,"nameplateShowAll")
            if enabled and always and #losses<=2 and not Read(UnitExists,v.unit)
                and not Read(UnitIsDeadOrGhost,"player") and not Read(UnitTokenFromGUID,v.guid) then
                Possible(s,v.name,v.level,now,cfg)
            end
        end
    end
    if fast or (turnedAt and now-turnedAt<.6) then return end
    for key,e in pairs(live) do
        if e.unit and players[key] then pcall(ObservePlate,e,players[key],now) end
    end
end

local function AuraSpell(aura)
    if Secret(aura) or type(aura)~="table" then return end
    return HiddenSpell(aura.spellId,aura.name)
end

-- Ignore an unreadable slot without losing a later readable buff. An
-- incomplete scan can confirm a positive, but cannot establish removal.
local function Scan(unit)
    local get=C_UnitAuras and (C_UnitAuras.GetAuraDataByIndex or C_UnitAuras.GetBuffDataByIndex)
    if not get then
        local list=Read(C_UnitAuras and C_UnitAuras.GetUnitAuras,unit,"HELPFUL",80)
        if type(list)~="table" then return end
        get=function(_,i) return list[i] end
    end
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

-- A group member's target can remain readable even when WoW stops
-- sending its unit events. Check current casts and channels once each.
-- Never assume a cast is aimed at us based on a previous target.
local function CurrentCast(fn,unit,channel)
    if not fn then return end
    local ok,name,_,_,start,finish,_,_,slot8,slot9=pcall(fn,unit)
    if not ok or Secret(name) or not name or Secret(start) or type(start)~="number" then return end
    if not Secret(finish) and type(finish)=="number" and finish<=GetTime()*1000 then return end
    local id=slot9
    if channel then id=slot8 end
    if Secret(id) or type(id)~="number" then return end
    return start,id
end

local function Detect(event,unit,info,id)
    if event=="PLAYER_ENTERING_WORLD" or event=="PLAYER_LEAVING_WORLD" or event=="ZONE_CHANGED_NEW_AREA" then
        players,units,departed={},{},{}
        candidates,losses,deaths,facing,turnedAt={},{},{},nil,nil
        return
    end
    if event=="UNIT_DIED" then
        if not Secret(unit) and type(unit)=="string" and unit:match("^Player%-") then
            if HintEnabled(PN.Settings.Get()) and not PN.Plate.AlertMutedHere() then deaths[unit]=GetTime() end
            for token,lost in pairs(departed) do if lost.who.guid==unit then departed[token]=nil end end
            for token,who in pairs(units) do if who.guid==unit then units[token]=nil end end
        end
        return
    end
    if not Alerts.IsSource(unit) then return end
    if event=="NAME_PLATE_UNIT_ADDED" then
        departed[unit]=nil
        -- A plate index can immediately belong to a different character.
        units[unit]=nil
    end
    if event=="NAME_PLATE_UNIT_REMOVED" then
        local prev=units[unit]
        if HintEnabled(PN.Settings.Get()) then
            losses[#losses+1]=GetTime()
            if prev and (Read(UnitIsDeadOrGhost,unit) or Read(UnitIsFriend,"player",unit)) then
                candidates[prev.key]=nil
            end
        end
        departed[unit]=nil
        -- Start the grace period at removal only after a fresh observation.
        local ok,identity=pcall(UnitGUID,unit)
        local current=ok and not Secret(identity) and identity
        local nameOnly=ok and not Secret(identity) and not identity and prev and not prev.guid
            and prev.name and prev.name:match("^%S+ %S+$")
        if ok and not Secret(identity) and prev and (prev.guid or nameOnly) and GetTime()-prev.at<1 and PN.Settings.Get().alertStealth
            and (not current or current==prev.guid) and not Read(UnitIsDeadOrGhost,unit)
            and not Read(UnitIsFriend,"player",unit) then
            departed[unit]={who=prev,at=GetTime()}
        end
        units[unit],units[unit.."target"]=nil,nil
        return
    end
    local cfg=GuildGateDB and GuildGateDB.settings or PN.Settings.Get()
    if not cfg.enabled or not (cfg.alertTargeted or cfg.alertStealth or cfg.alertCastTargeted) then return end
    local spell,scan,updated,starting
    local previous=units[unit]
    local channel=event=="UNIT_SPELLCAST_CHANNEL_START"
    local casting=channel or event=="UNIT_SPELLCAST_START"
    if casting then
        local conceal=CastSpell(id)
        if conceal then
            if not cfg.alertStealth or cfg.alertStealthTargetOnly then return end
            starting=conceal
        elseif not cfg.alertCastTargeted then return end
    elseif event=="UNIT_SPELLCAST_SUCCEEDED" then
        if previous and previous.guid and players[previous.key] and HintEnabled(cfg) and Read(UnitGUID,unit)==previous.guid then
            players[previous.key].castAt=GetTime()
        end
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

    if PN.Plate.AlertPreviewShown() or (event~="OBSERVE" and PN.Plate.AlertMutedHere()) then return end
    -- Only a real, readable successful cast can use the just-lost
    -- binding. Never infer stealth from disappearance or a cached target.
    local lost=departed[unit]
    if not lost and previous and previous.guid and spell and event=="UNIT_SPELLCAST_SUCCEEDED"
        and Read(UnitExists,unit)==false and not Read(UnitGUID,unit) and GetTime()-previous.at<=LateWindow(cfg) then
        lost={who=previous,at=previous.at}
        units[unit]=nil
    end
    if lost then
        local elapsed=GetTime()-lost.at
        local ok,guid=pcall(UnitGUID,unit)
        if not ok or Secret(guid) then departed[unit]=nil;return end
        if elapsed>(lost.who.guid and LateWindow(cfg) or 1.5) or elapsed<0 or event=="OBSERVE" or Read(UnitExists,unit)
            or (guid and guid~=lost.who.guid) then
            departed[unit]=nil
        elseif starting and not cfg.alertStealthTargetOnly then
            local prev=lost.who
            local prior=players[prev.key]
            if prior and prior.guid==prev.guid and (not cfg.alertThreatTrackedOnly or PN.Tracking.Is(prev.name)) then
                Possible(prior,prev.name,nil,GetTime(),cfg,"Casting "..starting)
            end
            return
        elseif spell and (event=="UNIT_SPELLCAST_SUCCEEDED" or (event=="UNIT_AURA" and guid and guid==lost.who.guid)) then
            departed[unit]=nil
            local prev=lost.who
            local prior=players[prev.key]
            if cfg.alertStealthTargetOnly or not prior or prior.guid~=prev.guid
                or (cfg.alertThreatTrackedOnly and not PN.Tracking.Is(prev.name)) then return end
            return Notify(prior,"stealth",unit,prev.name,spell,GetTime(),cfg,nil,nil,true)
        end
    end
    local key,name
    if event=="OBSERVE" then
        key,name=info.key,info.name
    else
        key,name=Enemy(unit,previous,spell or scan)
    end
    if not key then
        if not SameFadingUnit(unit,previous) then units[unit]=nil end
        return
    end
    if cfg.alertThreatTrackedOnly and not PN.Tracking.Is(name) then return end
    local aim=event=="OBSERVE" and info.aimUnit or unit
    local known=previous and previous.key==key
    local guid=event=="OBSERVE" and info.guid or Read(UnitGUID,unit)
    if known and guid and previous.guid and guid~=previous.guid then known=false end
    -- A confirmed cast or a readable aura transition can arrive after the
    -- model fades. A lost nameplate, by itself, is never a stealth signal.
    local now=GetTime()
    if event~="OBSERVE" and not LocalUnit(unit) then
        -- A fresh hostile plate can cast and vanish before its first
        -- visible frame. Require a real cast or a readable current target.
        if unit:match("^nameplate%d+$") and (known or not previous)
            and (event=="NAME_PLATE_UNIT_ADDED" or event=="UNIT_TARGET" or event=="PLATE_READY"
                or (not previous and event=="UNIT_SPELLCAST_SUCCEEDED" and spell))
            and Alerts.DirectEnemy(unit)==key then
            if not previous then units[unit]={key=key,guid=guid,name=name,at=now,loading=true} end
            local state=State(key,now)
            state.guid=guid
            local aimed=TargetingMe(unit)
            if spell and (not cfg.alertStealthTargetOnly or aimed) then
                return Notify(state,"stealth",unit,name,spell,now,cfg)
            end
            -- A current, readable target on a hostile plate is independent
            -- of whether the model has loaded. Do not infer from faction.
            if cfg.alertTargeted and Read(UnitIsEnemy,"player",unit)==true then
                if aimed and (not state.targeting or (not known and (not state.lastTarget or now-state.lastTarget>=2))) then
                    state.targeting,state.lastTarget=true,now
                    return Notify(state,"target",unit,name,nil,now,cfg)
                elseif aimed==false then state.targeting=false end
            end
            return
        end
        if previous and previous.loading and event~="UNIT_SPELLCAST_SUCCEEDED" then return end
        if not (known and (spell or scan)) then return end
        if unit:match("^nameplate%d+$") then
            if now-previous.at>LateWindow(cfg) then return end
        elseif not SameFadingUnit(unit,previous) then return end
    elseif not known or (guid and not previous.guid) then
        units[unit]={key=key,guid=guid,name=name,at=now}
    else
        if now-previous.at>2 and not unit:match("^nameplate%d+$") then known=false end
        previous.at,previous.loading=now,nil
    end
    local s=State(key,now)
    -- Carry a recent aura baseline across aliases for the same player.
    -- A buff already present on first sight is reported as detection, never a cast.
    local continuous=s.observed and now-s.observed<=2 and guid and s.guid==guid
    if not known and not continuous then s.hidden=nil end
    s.observed,s.guid=now,guid
    if starting then
        if event=="UNIT_SPELLCAST_START" or event=="UNIT_SPELLCAST_CHANNEL_START" then
            Possible(s,name,Read(UnitLevel,unit),now,cfg,"Casting "..starting)
        end
        return
    end
    if casting then
        local start,spellID=CurrentCast(channel and UnitChannelInfo or UnitCastingInfo,unit,channel)
        if start then s.castStart,s.castId=start,spellID end
        if not TargetingMe(unit) and Read(PlayerIsSpellTarget,unit)~=true then return end
        s.targeting,s.lastTarget=true,now
        local label,icon=CastDetails(id,channel)
        return Notify(s,"cast",unit,name,label,now,cfg,icon,id)
    end
    if event=="OBSERVE" and cfg.alertStealth and (not s.scanAt or now>=s.scanAt or not known and not continuous) then
        scan=true
        s.scanAt=now+.5
    end
    local detected=false
    if cfg.alertStealth and (scan or (not known and not spell)) then
        local found=updated or Scan(unit)
        if found~=nil then
            if found and found~=s.hidden and not spell then
                if s.hidden~=nil and (scan or continuous) and (known or continuous) then
                    spell=found
                elseif cfg.alertStealthOnSight and not cfg.alertStealthTargetOnly and not (s.confirmedAt and now-s.confirmedAt<2) then
                    spell,detected=found,true
                end
            end
            s.hidden=found
        end
    end
    if spell then
        s.hidden=spell
        if TargetingMe(aim) then s.targeting,s.lastTarget=true,now
        elseif cfg.alertStealthTargetOnly then return end
        return Notify(s,"stealth",unit,name,spell,now,cfg,nil,nil,nil,detected)
    end
    if event=="OBSERVE" and cfg.alertCastTargeted then
        local start,spellID=CurrentCast(UnitCastingInfo,unit,false)
        local isChannel=not start
        if isChannel then start,spellID=CurrentCast(UnitChannelInfo,unit,true) end
        if start and (s.castStart~=start or s.castId~=spellID) then
            s.castStart,s.castId=start,spellID
            if not CastSpell(spellID) and (TargetingMe(aim) or Read(PlayerIsSpellTarget,unit)==true) then
                local label,icon=CastDetails(spellID,isChannel)
                s.targeting,s.lastTarget=true,now
                if Notify(s,"cast",unit,name,label,now,cfg,icon,spellID) then return true end
            end
        end
    end
    if cfg.alertTargeted and event~="UNIT_AURA" then
        local targeted=TargetingMe(aim)
        if targeted then
            local changed=not s.targeting or (not known and not continuous and not (s.lastTarget and now-s.lastTarget<2))
            s.lastTarget=now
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
for _,event in ipairs({"PLAYER_ENTERING_WORLD","PLAYER_LEAVING_WORLD","UNIT_TARGET","UNIT_SPELLCAST_SUCCEEDED",
    "UNIT_SPELLCAST_START","UNIT_SPELLCAST_CHANNEL_START","UNIT_AURA","PLAYER_FOCUS_CHANGED","UNIT_DIED","ZONE_CHANGED_NEW_AREA"}) do
    pcall(watcher.RegisterEvent,watcher,event)
end
watcher:SetScript("OnEvent",function(_,event,unit,...)
    if event=="PLAYER_FOCUS_CHANGED" then unit="focus" end
    if event=="UNIT_TARGET" and not Secret(unit) and type(unit)=="string" then
        local other=unit.."target"
        if Alerts.IsSource(other) and Read(UnitExists,other) then Alerts.Check(event,other) end
    end
    Alerts.Check(event,unit,...)
end)
return Alerts
