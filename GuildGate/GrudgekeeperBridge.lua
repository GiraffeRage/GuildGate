-- Read the current character's Grudgekeeper list and guild. Grudgekeeper
-- keeps its Lua namespace private on supported 1.17 and 1.18 builds.
local _, PN = ...
local Data, Sync, Profiles = PN.Data, PN.Sync, PN.Profiles
local B={}
PN.GrudgekeeperBridge=B
local function Table(v) return type(v)=="table" and v or {} end
local function Call(fn,...)
    if type(fn)=="function" then
        local ok,x=pcall(fn,...)
        if ok then return x end
    end
end

function B.Tracked()
    local db,char=_G.GrudgekeeperDB,_G.GrudgekeeperCharDB
    local api=Table(_G.Grudgekeeper or _G.GK)
    local live=Call(api.TrackedList)
    if type(live)=="table" then return live,api end
    if type(db)=="table" and db.deathNoteShared then
        local side=Call(UnitFactionGroup,"player")
        return Table(db.deathNotes)[side or "?"],api
    end
    return Table(char).tracked,api
end

local function Guild(db,char)
    local guilds=Table(db.guilds)
    if not (IsInGuild and IsInGuild()) then return Table(guilds["-"]) end
    local name,_,_,realm=GetGuildInfo("player")
    if not name or name=="" then return {} end
    local k=char.guild
    if type(k)=="string" and (k==name or k:sub(1,#name+1)==name.."-") and guilds[k] then
        return Table(guilds[k])
    end
    return Table(guilds[name.."-"..(realm or GetRealmName() or "")] or guilds[name])
end

local function BuildIndex(db,char,guild,tracked,api)
    local index={}
    local function add(name,e)
        local key=Data.Key(name)
        if not key or type(e)~="table" then return end
        local profile=index[key] or {}
        index[key]=profile
        Profiles.Merge(profile,e)
    end
    for _,source in ipairs({Table(guild.people),Table(db.players),Table(char.foes),
        Table(guild.wanted),Table(guild.slain),Table(guild.tormentors),Table(guild.board),tracked}) do
        for key,v in pairs(source) do add(key,v) end
    end
    -- Orders are keyed by order ID. The target and the actual observation
    -- time are on the order and its nested seen record respectively.
    for _,order in pairs(Table(guild.orders)) do
        if type(order)=="table" and type(order.seen)=="table" then
            add(order.n,order.seen)
        end
    end
    for name,entry in pairs(Table(guild.enemyGuilds)) do
        if type(entry)=="string" then add(name,{g=entry}) else add(name,entry) end
    end
    for _,events in ipairs({Table(char.log),Table(guild.feed),Table(guild.fights)}) do
        for _,e in pairs(events) do
            if type(e)=="table" then add(e.n or e.name,e) end
        end
    end
    for name,v in pairs(Table(db.looks)) do
        if type(v)=="string" then
            local rf,sx=v:match("^(%a+)([23])$")
            if rf then add(name,{rf=rf,sx=tonumber(sx)}) end
        elseif type(v)=="table" then add(name,v) end
    end
    for name,v in pairs(tracked) do
        if type(name)=="string" and type(v)=="table" then
            add(name,Call(api.Person,name,false))
            local sight=Call(api.Seen,name)
            if type(sight)=="table" then
                add(name,{c=sight.c,r=sight.r,l=sight.l,z=sight.z,g=sight.g,rf=sight.rf,sx=sight.sx,
                    t=time()-math.max(0,GetTime()-(tonumber(sight.t) or GetTime()))})
            end
            add(name,Call(api.FaceOf,name,v.c))
            local g=Call(api.EnemyGuild,name)
            if g then add(name,{g=g}) end
        end
    end
    Profiles.SetIndex(index)
    return index
end

-- A small change marker lets manual clears stand. No stale note text is
-- saved in this ledger. A new Grudgekeeper note or re-added track can return.
local function Signature(text)
    local h=17
    for i=1,#text do h=(h*131+text:byte(i))%2147483647 end
    return h
end

-- A local Death Note can be added between imports or during combat.
-- Look up just this exact player. Never import, sync, or resurrect an
-- already-processed track from inside an alert callback.
function B.PendingTrack(name)
    if not (GuildGateDB and GuildGateDB.settings and GuildGateDB.settings.autoGrudgekeeper) or not Sync.HasGrudgekeeper() then return false end
    local tracked=B.Tracked()
    local entry=type(tracked)=="table" and tracked[name]
    if type(entry)~="table" then return false end
    local key=Data.Key(name)
    local owner=Data.Key(PN.MyFullName())
    if not key or not owner or key==owner then return false end
    local imports=Data.Store().gkImports
    local memo=imports and imports[owner]
    if memo and memo[key] then return false end
    return PN.NoteRemoval.CanImport(key,entry.t)
end

local function PullTrack(name,e,memo,manual)
    local key,display=Data.Key(name)
    if not key or PN.Tracking.IsSelf(display) then return false end
    local line=Sync.Clean(e.note,Sync.LIMITS.note) or ""
    local sig=Signature(tostring(e.t or "").."|"..line)
    if not manual and (memo[key]==sig or (not memo[key] and not PN.NoteRemoval.CanImport(key,e.t))) then return false end
    memo[key]=sig
    local rec=Data.GetOrCreate(display)
    local changed=false
    -- Only locally imported tags are kept out of the guild note packet.
    for _,tag in ipairs({"Track","Kill on Sight"}) do
        if not rec.tags[tag] then
            rec.tags[tag]={subtags={},ts=time(),fromGK=true}
            changed=true
        end
    end
    if rec.gkLine and rec.gkLine~=line then
        local keep={}
        for part in (rec.note.."\n"):gmatch("([^\n]*)\n") do
            if part~=rec.gkLine then keep[#keep+1]=part end
        end
        rec.note,rec.gkLine=table.concat(keep,"\n"),nil
        changed=true
    end
    if line~="" and not Sync.NoteHasLine(rec.note,line) then
        rec.note,rec.gkLine=Sync.AppendLine(rec.note,line),line
        changed=true
    elseif line~="" then
        rec.gkLine=line
    end
    local by=Sync.GuildStore()[key]
    if by and by.Grudgekeeper and by.Grudgekeeper.source=="grudgekeeper" then
        by.Grudgekeeper=nil
        if not next(by) then Sync.GuildStore()[key]=nil end
    end
    return changed
end

-- Imported guild notes stay attributed to the original author. Multiple
-- notes by that author have independent IDs, including deletion markers.
local function PullPeople(people,memo,manual)
    local changed=0
    for name,person in pairs(Table(people)) do
        local key,display=Data.Key(name)
        if key and type(person)=="table" then
            for author,notes in pairs(Table(person.notes)) do
                for id,n in pairs(Table(notes)) do
                    if type(n)=="table" then
                        local who=Sync.Clean(tostring(author),64)
                        local text=Sync.Clean(n.text,Sync.LIMITS.note) or ""
                        local tag=Sync.Clean(n.tag,48)
                        local slot="Grudgekeeper:"..tostring(author)..":"..tostring(id)
                        local token=key.."\t"..slot
                        local sig=Signature(tostring(n.ts)..tostring(n.del)..text.."|"..(tag or ""))
                        if who and (manual or (memo[token]~=sig and (n.del or PN.NoteRemoval.CanImport(key,n.ts)))) then
                            memo[token]=sig
                            local store=Sync.GuildStore()
                            local by=store[key] or {}
                            local old=by["Grudgekeeper:"..tostring(author)]
                            if old and old.source=="grudgekeeper" then by["Grudgekeeper:"..tostring(author)]=nil end
                            if n.del or (text=="" and not tag) then
                                if by[slot] then by[slot]=nil;changed=changed+1 end
                                if not next(by) then store[key]=nil end
                            else
                                by[slot]={name=display,author=who.." (Grudgekeeper)",note=text,
                                    tags=tag and {tag} or {},ts=tonumber(n.ts) or time(),source="grudgekeeper",
                                    importedMine=Data.Key(who)==Data.Key(PN.MyFullName())}
                                store[key]=by
                                changed=changed+1
                            end
                        end
                    end
                end
            end
        end
    end
    return changed
end

function B.Run(manual)
    if not manual and not PN.Settings.Get().autoGrudgekeeper then return 0 end
    if not Sync.HasGrudgekeeper() then return 0,"Grudgekeeper is not loaded." end
    local db,char=Table(_G.GrudgekeeperDB),Table(_G.GrudgekeeperCharDB)
    local tracked,api=B.Tracked()
    tracked=Table(tracked)
    local guild=Guild(db,char)
    local index=BuildIndex(db,char,guild,tracked,api)
    local root=Data.Store()
    root.gkImports=root.gkImports or {}
    local owner=Data.Key(PN.MyFullName()) or "?"
    root.gkImports[owner]=root.gkImports[owner] or {}
    local memo=root.gkImports[owner]
    local changed=0
    for name,entry in pairs(tracked) do
        if type(entry)=="table" and PullTrack(name,entry,memo,manual) then changed=changed+1 end
    end
    changed=changed+PullPeople(guild.people,memo,manual)
    if db.players~=guild.people then changed=changed+PullPeople(db.players,memo,manual) end
    -- Backfill facts for existing personal records without creating entries
    -- for every fight, appearance or guild roster member.
    for key,rec in pairs(root.players) do
        if index[key] and type(rec)=="table" then
            Profiles.Merge(rec,index[key])
            local view=Profiles.Get(rec.name,true)
            if rec.classFile then rec.class=view.class end
            if rec.raceFile then rec.race=view.race end
            Profiles.Update(key)
        end
    end
    for key,by in pairs(Sync.GuildStore()) do
        if index[key] then
            if not root.players[key] then Profiles.Update(key) end
            for _,entry in pairs(by) do
                if entry.source=="grudgekeeper" then
                    entry.profile=entry.profile or {}
                    Profiles.Merge(entry.profile,index[key])
                end
            end
        end
    end
    if PN.Window and PN.Window.RefreshProfile then PN.Window.RefreshProfile(true) end
    if PN.Search and PN.Search.window and PN.Search.window:IsShown() then PN.Search.Refresh() end
    local view=PN.GuildTab and PN.GuildTab.View()
    if view and view:IsVisible() then PN.GuildTab.Fill() end
    if changed>0 and PN.Plate then PN.Plate.Refresh() end
    return changed
end

local started=false
function B.Start()
    if started then return end
    started=true
    local function update()
        if not PN.Settings.Get().autoGrudgekeeper or not Sync.HasGrudgekeeper() then return end
        if InCombatLockdown and InCombatLockdown() then return end
        local ok,problem=pcall(B.Run,false)
        if not ok and not B.warned then B.warned=true;PN.Print("Grudgekeeper import failed. "..tostring(problem)) end
    end
    if C_Timer and C_Timer.After then C_Timer.After(2,update) else update() end
    if C_Timer and C_Timer.NewTicker then B.timer=C_Timer.NewTicker(30,update) end
end
return B
