-- Player facts are separate from the author's text. A profile alone never
-- creates a player or keeps one in the directory after the last removal.
local _, PN = ...
local Data, Sync = PN.Data, PN.Sync
local P = {}
PN.Profiles = P

local classes = {WARRIOR="Warrior",PALADIN="Paladin",HUNTER="Hunter",ROGUE="Rogue",
    PRIEST="Priest",SHAMAN="Shaman",MAGE="Mage",WARLOCK="Warlock",DRUID="Druid",
    DEATHKNIGHT="Death Knight",MONK="Monk",DEMONHUNTER="Demon Hunter",EVOKER="Evoker"}
local races = {human="Human",dwarf="Dwarf",gnome="Gnome",nightelf="NightElf",draenei="Draenei",
    worgen="Worgen",pandaren="Pandaren",tauren="Tauren",scourge="Scourge",undead="Scourge",
    troll="Troll",orc="Orc",bloodelf="BloodElf",goblin="Goblin",skyborne="Skyborne"}
local function Text(s,n)
    if type(s)~="string" or #s>500 then return end
    local v=Sync.Clean(s,n)
    if v and v~="?" and not v:find("[|%c]") then return v end
end
local function Stamp(t)
    t=tonumber(t)
    return t and t>=0 and t<=time()+300 and math.floor(t) or 0
end
local function Integer(x,a,b)
    x=tonumber(x)
    if x and x>=a and x<=b and x%1==0 then return x end
end

-- Merge per field. A newer sighting with no guild or zone must not blank
-- those fields. Do not confuse the time a note arrived with a sighting.
function P.Merge(out,s)
    if type(s)~="table" then return end
    local t=Stamp(s.lastSeen or s.last or s.t)
    local function put(field,value,at)
        local k=field.."At"
        if value and (out[field]==nil or at>(out[k] or out.lastSeen or 0)) then
            out[field],out[k]=value,at
        end
    end
    local cf=Text(s.classFile or s.c or s.class,32)
    cf=cf and cf:upper():gsub("%s","")
    if cf and (classes[cf] or (CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[cf])) then
        put("classFile",cf,Stamp(s.classFileAt or t))
    end
    local rf=Text(s.raceFile or s.rf or s.race or s.r,24)
    rf=rf and races[rf:lower():gsub("%s","")]
    if rf then put("raceFile",rf,Stamp(s.raceFileAt or t)) end
    put("sex",Integer(s.sex or s.sx,2,3),Stamp(s.sexAt or t))
    put("race",Text(s.race or s.r,32),Stamp(s.raceAt or t))
    put("class",Text(s.class,32),Stamp(s.classAt or t))
    put("level",Integer(s.level or s.l,1,255),Stamp(s.levelAt or t))
    put("guild",Text(s.guild or s.g,64),Stamp(s.guildAt or t))
    put("zone",Text(s.zone or s.z,80),Stamp(s.zoneAt or t))
    if s.faction=="friendly" or s.faction=="hostile" then put("faction",s.faction,t) end
    if t>0 then out.lastSeen=math.max(out.lastSeen or 0,t) end
end

local function Display(p)
    local cf=p.classFile
    if cf then
        local localized=p.sex==3 and LOCALIZED_CLASS_NAMES_FEMALE or LOCALIZED_CLASS_NAMES_MALE
        p.class=(localized and localized[cf]) or classes[cf] or p.class or cf
    end
    if not p.race and p.raceFile then
        local rf=p.raceFile
        p.race=rf=="Scourge" and "Undead" or rf:gsub("(%l)(%u)","%1 %2")
    end
    return p
end

local index={}
function P.SetIndex(records) index=records end
function P.Get(name,localOnly)
    local key=Data.Key(name)
    local out={}
    if not key then return out end
    local rec=Data.Get(key)
    P.Merge(out,rec)
    P.Merge(out,Data.PendingAppearance(key))
    local settings=PN.Settings.Get()
    if settings.autoGrudgekeeper or settings.importGrudgekeeper then P.Merge(out,index[key]) end
    if not localOnly then
        for _,e in pairs(Sync.GuildStore()[key] or {}) do
            if not Data.IsEmpty(e) then
                P.Merge(out,e.localProfile)
                P.Merge(out,e.profile)
            end
        end
    end
    return Display(out)
end

-- Extra fields use their own optional packet so legacy peers still read N.
-- Send only game identifiers and plain text, never texture paths or image data.
local fields={"classFile","class","raceFile","race","sex","level","guild","zone",
    "lastSeen","zoneAt","guildAt","levelAt","raceFileAt","sexAt"}
local function Encode(rec,p)
    if not (p.class or p.race or p.level or p.guild or p.zone) then return end
    local a={Sync.Esc(rec.name),tostring(rec.noteVersion or 0)}
    for _,field in ipairs(fields) do a[#a+1]=Sync.Esc(p[field] or "") end
    return table.concat(a,"|")
end
-- Re-send new facts for a contribution already shared during this session.
-- Do not send on every mouseover or introduce a note from a sighting alone.
local sent=setmetatable({},{__mode="k"})
local function Fingerprint(p)
    return table.concat({p.classFile or "",p.raceFile or "",p.sex or "",p.level or "",
        p.guild or "",p.zone or ""},"|")
end
function P.Send(rec,update)
    local last=sent[rec]
    if update and (not last or last.version~=rec.noteVersion or not rec.sharedGuild) then return end
    local profile=P.Get(rec.name,true)
    local sig=Fingerprint(profile)
    if update and sig==last.sig then return end
    local payload=Encode(rec,profile)
    if not payload or Sync.Send("H",payload) then sent[rec]={version=rec.noteVersion,sig=sig} end
end
function P.Receive(sender,body)
    if #body>650 then return end
    local a={}
    for token in (body.."|"):gmatch("([^|]*)|") do a[#a+1]=Sync.Unesc(token) end
    if #a~=#fields+2 or #a[1]>100 then return end
    local key,version=Data.Key(a[1]),tonumber(a[2])
    local by=key and Sync.GuildStore()[key]
    if not by or not version then return end
    local entry=by[sender]
    if not entry then
        for author,e in pairs(by) do
            if Sync.Canon(author)==Sync.Canon(sender) and not e.source then entry=e break end
        end
    end
    if not entry or entry.source or (entry.version or 0)~=version or Data.IsEmpty(entry) then return end
    local data={}
    for i,k in ipairs(fields) do if a[i+2]~="" then data[k]=a[i+2] end end
    entry.profile=entry.profile or {}
    P.Merge(entry.profile,data)
    PN.NoteRemoval.Refresh(key,false)
end

function P.Describe(p,hostile)
    local bits={}
    if hostile then bits[#bits+1]="|cffff4040Enemy|r" end
    if p.level then bits[#bits+1]="Level "..p.level end
    if p.class then bits[#bits+1]=p.class end
    if p.race then bits[#bits+1]=p.race end
    if p.guild then bits[#bits+1]="|cff8ec6ff<"..p.guild..">|r" end
    local line=table.concat(bits,"  -  ")
    if p.zone then line=line..(line~="" and "\n" or "").."Last seen in "..p.zone end
    return line~="" and line or "No player details yet."
end
return P
