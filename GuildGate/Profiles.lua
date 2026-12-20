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
function P.Now()
    return (GetServerTime and GetServerTime()) or time()
end
local function Stamp(t)
    t=tonumber(t)
    return t and t>=0 and t<=P.Now()+60 and math.floor(t) or 0
end
local function Integer(x,a,b)
    x=tonumber(x)
    if x and x>=a and x<=b and x%1==0 then return x end
end

-- Merge per field. A newer sighting with no guild or zone must not blank
-- those fields. Do not confuse the time a note arrived with a sighting.
function P.Merge(out,s,live)
    if type(s)~="table" then return end
    local t=Stamp(s.lastSeen or tonumber(s.last) or s.t)
    -- Freeze legacy timestamps before advancing lastSeen with a partial report.
    if out.lastSeen and not out.profileDated then
        out.profileDated=true
        for _,field in ipairs({"zone","guild","level","raceFile","sex","classFile","class","race"}) do
            if out[field] and not out[field.."At"] then out[field.."At"]=Stamp(out.lastSeen) end
        end
    end
    local function put(field,value,at)
        local k=field.."At"
        local previous=Stamp(out[k] or out.lastSeen)
        if value and (out[field]==nil or out[field]=="" or at>previous or (live and at==previous)) then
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
local function Collect(name,localOnly,guild)
    local key=Data.Key(name)
    local out={}
    if not key then return out end
    local rec=Data.Get(key)
    P.Merge(out,rec)
    P.Merge(out,Data.PendingAppearance(key))
    local settings=PN.Settings.Get()
    if settings.autoGrudgekeeper or settings.importGrudgekeeper then P.Merge(out,index[key]) end
    if not localOnly then
        if rec and rec.guildProfile and (not guild or rec.profileGuild==guild) then
            P.Merge(out,rec.guildProfile)
        end
        for _,e in pairs(Sync.GuildStore()[key] or {}) do
            if not Data.IsEmpty(e) and (not guild or (not e.source and e.sharedGuild==guild)) then
                P.Merge(out,e.localProfile)
                P.Merge(out,e.profile)
            end
        end
    end
    return Display(out)
end

function P.Get(name,localOnly)
    return Collect(name,localOnly)
end

-- Extra fields use their own optional packet so legacy peers still read N.
-- Send only game identifiers and plain text, never texture paths or image data.
local fields={"classFile","class","raceFile","race","sex","level","guild","zone",
    "lastSeen","zoneAt","guildAt","levelAt","raceFileAt","sexAt"}
local function Encode(key,version,p,owner)
    if not (p.class or p.race or p.sex or p.level or p.guild or p.zone) then return end
    local a={Sync.Esc(key),tostring(version)}
    for _,field in ipairs(fields) do a[#a+1]=Sync.Esc(p[field] or "") end
    if owner then a[#a+1]=Sync.Esc(owner) end
    return table.concat(a,"|")
end

-- H still belongs to the note author. A witness sends V against an existing
-- author and version. A sighting never grants authorship or creates a record.
-- Prior versions did not stamp received entries with the guild. Check the
-- roster once before allowing these entries to participate in a guild sync.
local checkedGuild
function P.BindLegacy()
    local guild=PN.NoteRemoval.Guild()
    if not guild or checkedGuild==guild or not GetNumGuildMembers or not GetGuildRosterInfo then return end
    local roster={}
    for i=1,GetNumGuildMembers() or 0 do
        local ok,name=pcall(GetGuildRosterInfo,i)
        if ok and type(name)=="string" then roster[Sync.Canon(name)]=true end
    end
    if not next(roster) then return end
    checkedGuild=guild
    for key,by in pairs(Sync.GuildStore()) do
        for who,e in pairs(by) do
            if not e.sharedGuild and not e.source and roster[Sync.Canon(who)] and not Data.IsEmpty(e) then
                e.sharedGuild=guild
                P.Offer(key)
            end
        end
    end
end

local function Anchor(key,guild,owner,version)
    if not guild then return end
    local rec=Data.Get(key)
    if rec and rec.sharedGuild==guild and not Data.IsEmpty(rec)
        and (not owner or (owner==Sync.Canon(PN.MyFullName()) and (rec.noteVersion or 0)==version)) then
        return rec,rec.noteVersion or 0
    end
    for who,e in pairs(Sync.GuildStore()[key] or {}) do
        if not e.source and e.sharedGuild==guild and not Data.IsEmpty(e)
            and (not owner or (owner==Sync.Canon(who) and (e.version or 0)==version)) then
            return e,e.version or 0,Sync.Canon(who)
        end
    end
end

local function Fingerprint(p)
    return table.concat({p.classFile or p.class or "",p.raceFile or p.race or "",p.sex or "",
        p.level or "",p.guild or "",p.zone or ""},"|")
end
local function Improves(p,known)
    if not known then return true end
    local merged={}
    P.Merge(merged,known)
    P.Merge(merged,p)
    return Fingerprint(merged)~=Fingerprint(known) or (merged.zoneAt or 0)>(known.zoneAt or 0)
end

-- Coalesce requests and let the first complete answer silence the rest.
-- A partial answer only suppresses fields it actually covered.
local offers,waiting={},false
local recent,delayed={},{}
function P.Forget(key)
    recent[key],offers[key],delayed[key]=nil,nil,nil
end
local function Heard(key,p)
    if offers[key] then P.Merge(offers[key],p) end
    local r=recent[key]
    if not r then r={};recent[key]=r end
    P.Merge(r,p)
    r.heardAt=P.Now()
end

local function Publish(key,reason,known)
    if not PN.Settings.Get().guildSync then return end
    local guild=PN.NoteRemoval.Guild()
    local entry,version,owner=Anchor(key,guild)
    if not entry then return end
    local p=Collect(key,false,guild)
    local payload=Encode(key,version,p,owner)
    if not payload then return end
    if reason=="answer" then
        if not Improves(p,known) then return end
    elseif reason=="update" then
        local r=recent[key]
        if r and not Improves(p,r) then return end
        -- Always send changes of zone immediately, including a return to a
        -- previously visited zone. Batch repeat sightings in the same zone.
        if r and Fingerprint(r)==Fingerprint(p) and r.heardAt+15>P.Now()
            and C_Timer and C_Timer.After then
            if not delayed[key] then
                delayed[key]=true
                C_Timer.After(r.heardAt+15-P.Now(),function()
                    delayed[key]=nil
                    P.Update(key)
                end)
            end
            return
        end
    end
    if Sync.Send(owner and "V" or "H",payload) then Heard(key,p) end
end

function P.Send(rec)
    Publish(Data.Key(rec.name),"author")
end

local refreshQueued=false
function P.RefreshLists()
    if refreshQueued then return end
    local function refresh()
        refreshQueued=false
        if PN.Search then PN.Search.Refresh() end
        local view=PN.GuildTab and PN.GuildTab.View()
        if view and view:IsVisible() then PN.GuildTab.Fill() end
    end
    if C_Timer and C_Timer.After then
        refreshQueued=true
        C_Timer.After(0.25,refresh)
    else refresh() end
end

function P.Update(name)
    local key=Data.Key(name)
    if key then Publish(key,"update") end
end

function P.Offer(key)
    if not PN.Settings.Get().guildSync then return end
    offers[key]=offers[key] or {}
    if waiting then return end
    waiting=true
    Sync.AnswerLater(function()
        local batch=offers
        offers,waiting={},false
        for k,known in pairs(batch) do Publish(k,"answer",known) end
    end)
end

function P.Answer()
    for key in pairs(Sync.GuildStore()) do P.Offer(key) end
end

function P.Receive(sender,body,witness)
    if #body>750 then return end
    local a={}
    for token in (body.."|"):gmatch("([^|]*)|") do a[#a+1]=Sync.Unesc(token) end
    if #a~=#fields+(witness and 3 or 2) or #a[1]>100 then return end
    local key,version=Data.Key(a[1]),tonumber(a[2])
    if not key or not version then return end
    local guild=PN.NoteRemoval.Guild()
    local author=Sync.Canon(witness and a[#a] or sender)
    if author=="" or #author>100 then return end
    local entry,_,owner=Anchor(key,guild,author,version)
    if not entry then return end
    local data={}
    for i,k in ipairs(fields) do if a[i+2]~="" then data[k]=a[i+2] end end
    local report={}
    P.Merge(report,data)
    if not next(report) then return end
    if owner then
        entry.profile=entry.profile or {}
        P.Merge(entry.profile,report)
    else
        if entry.profileGuild~=guild then entry.guildProfile=nil end
        entry.profileGuild=guild
        entry.guildProfile=entry.guildProfile or {}
        P.Merge(entry.guildProfile,report)
    end
    Heard(key,report)
    if PN.Window and PN.Window.CurrentPlayer() and Data.Key(PN.Window.CurrentPlayer())==key then
        PN.Window.RefreshProfile()
    end
    P.RefreshLists()
end


function P.Describe(p,hostile)
    local bits={}
    if hostile then bits[#bits+1]="|cffff4040Enemy|r" end
    if p.level then bits[#bits+1]="Level "..p.level end
    if p.class then bits[#bits+1]=p.class end
    if p.race then bits[#bits+1]=p.race end
    if p.guild then bits[#bits+1]="|cff8ec6ff<"..p.guild..">|r" end
    local line=table.concat(bits,"  -  ")
    if p.zone then
        line=line..(line~="" and "\n" or "").."Last seen in "..p.zone
        if p.zoneAt and p.zoneAt>0 and date then
            line=line.."  |cffbba990"..date("%b %d, %H:%M",p.zoneAt).." local|r"
        end
    end
    return line~="" and line or "No player details yet."
end
return P
