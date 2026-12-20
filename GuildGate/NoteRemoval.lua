-- Gate Note removal. Never trust a claimed author or rank from an addon packet.
-- A personal removal is keyed by the actual guild sender. Only a verified rank
-- can remove other authors. Keep cutoffs separately, without note or tag text.
local _, PN = ...
local R, Data, Sync = {}, PN.Data, PN.Sync
PN.NoteRemoval = R

local function Guild()
    if not (IsInGuild and IsInGuild() and GetGuildInfo) then return end
    local guild = GetGuildInfo("player")
    if guild and guild ~= "" then return (GetRealmName() or "") .. "/" .. guild end
end

R.Guild = Guild

local function State()
    local db, guild = Data.Store(), Guild()
    if not guild then return end
    db.noteModeration = db.noteModeration or {}
    local s = db.noteModeration[guild]
    if not s then
        s = { rank = 1, policy = 0, all = {}, mine = {} }
        db.noteModeration[guild] = s
    end
    return s
end

local function Now()
    return (GetServerTime and GetServerTime() or time()) * 1000
end

-- A resync reuses the edit version. Saving again after a clear in the same
-- second must still produce a newer record.
local function Tick()
    local db = Data.Store()
    db.noteClock = math.max(Now(), (db.noteClock or 0) + 1)
    return db.noteClock
end

local function Observe(stamp)
    local db = Data.Store()
    db.noteClock = math.max(stamp, db.noteClock or 0)
end

function R.Touch(rec)
    rec.noteVersion = Tick()
    rec.sharedGuild = nil
end

function R.CanSend(rec)
    local s, key = State(),Data.Key(rec.name)
    if not s then return true end
    local own = s.mine[key] and s.mine[key][Sync.Canon(PN.MyFullName())]
    return (rec.noteVersion or 0) > math.max(own or -1, s.all[key] or -1)
end

function R.Shared(rec)
    rec.sharedGuild = Guild()
end

function R.Threshold()
    local s = State()
    return s and s.rank or 1
end

-- Read the current roster again at confirmation and on receipt. A cached
-- dropdown selection or a missing roster must never authorize a deletion.
local function Rank(sender)
    if not Guild() then return end
    if not sender and IsGuildLeader and IsGuildLeader() then return 0 end
    return PN.Ranks.RankOf(sender or PN.MyFullName())
end

function R.Allowed(sender)
    local limit = R.Threshold()
    if limit == PN.Ranks.OFF then return false end
    local rank = Rank(sender)
    return type(rank) == "number" and rank >= 0 and rank <= limit
end

local function Admin(sender)
    local rank = Rank(sender)
    return rank and rank >= 0 and rank <= 1
end

local function Emit(op, stamp, value)
    return Sync.Send("X", ("%s|%.0f|%s"):format(op, stamp, value))
end

local function Refresh(key, reset, keepDraft)
    if PN.Window and PN.Window.NoteChanged then PN.Window.NoteChanged(key,reset,keepDraft) end
    if PN.Search then PN.Search.Refresh() end
    local view = PN.GuildTab and PN.GuildTab.View()
    if view and view:IsVisible() then PN.GuildTab.Fill() end
    if reset and PN.Plate then PN.Plate.Refresh() end
end
R.Refresh = Refresh

local function UpdatePolicy(s, rank, stamp)
    if not rank or rank % 1 ~= 0 or rank < 0 or (rank > 9 and rank ~= PN.Ranks.OFF) then return false end
    if stamp < s.policy or (stamp == s.policy and rank >= s.rank) then return false end
    s.rank, s.policy = rank, stamp
    Observe(stamp)
    if PN.Window and PN.Window.RefreshRemove then PN.Window.RefreshRemove() end
    if PN.GuildSettings then PN.GuildSettings.Refresh() end
    return true
end

function R.SetThreshold(rank)
    local s = State()
    if not s or not Admin() or not PN.Ranks.IsOfficer() then
        PN.Print("Only the guild master or an officer in rank 1 can set note removal permissions.")
        return false
    end
    if not PN.Settings.Get().guildSync then
        PN.Print("Enable guild updates before changing this permission.")
        return false
    end
    local stamp = Tick()
    if not UpdatePolicy(s,rank,stamp) then return false end
    if not Emit("P",stamp,rank) then PN.Print("Permission saved locally. Guild sync is busy.") end
    return true
end

local function Cutoff(s,key,author)
    local by = s and s.mine[key]
    return math.max(s and s.all[key] or -1, by and by[author] or -1)
end

function R.CanImport(key,stamp)
    local cutoff=Cutoff(State(),key,Sync.Canon(PN.MyFullName()))
    return (tonumber(stamp) or 0)*1000 > cutoff
end

function R.Accept(key,sender,version)
    local s = State()
    if version < 0 or version > Now()+60000 or version <= Cutoff(s,key,Sync.Canon(sender)) then return false end
    Observe(version)
    return true
end

local function Clear(s,key,author,stamp,all,localAction,keepDraft)
    if s then
        if all then
            if (s.all[key] or -1) >= stamp then return false end
            s.all[key] = stamp
        else
            if Cutoff(s,key,author) >= stamp then return false end
            s.mine[key] = s.mine[key] or {}
            s.mine[key][author] = stamp
        end
    end
    Observe(stamp)
    local store, rec = Sync.GuildStore(), Data.Get(key)
    local by = store[key]
    if by then
        for who,entry in pairs(by) do
            if (all or (localAction and entry.importedMine) or Sync.Canon(who)==author) and (entry.version or 0) <= stamp then by[who] = nil end
        end
        if not next(by) then store[key] = nil end
    end
    -- A remote moderation request can clear a shared contribution, never
    -- private work, unrelated guild data or a newer edit.
    local remove = localAction or (all and rec and PN.Settings.Get().guildSync
        and rec.sharedGuild == Guild() and (rec.noteVersion or 0) <= stamp)
    if remove or (not rec and not store[key]) then Data.Delete(key) end
    if not store[key] and not Data.Get(key) then PN.Profiles.Forget(key) end
    Refresh(key,remove,keepDraft or not localAction)
    return true
end

function R.HasMine(name)
    local key = Data.Key(name)
    if not key then return false end
    if not Data.IsEmpty(Data.Get(key)) then return true end
    local me = Sync.Canon(PN.MyFullName())
    for who,entry in pairs(Sync.GuildStore()[key] or {}) do
        if (entry.importedMine or Sync.Canon(who)==me) and not Data.IsEmpty(entry) then return true end
    end
    return false
end

function R.HasAny(name)
    return R.HasMine(name) or #Sync.GuildNotesFor(name)>0
end

function R.Remove(name,all,keepDraft)
    local key, label = Data.Key(name)
    if not key then return false end
    local s, cfg = State(), PN.Settings.Get()
    if all then
        if not s or not R.Allowed() or not R.HasAny(name) then return false end
        if not cfg.guildSync or not cfg.guildSyncReceive then
            PN.Print("Enable sending and receiving guild updates to clear all notes.")
            return false
        end
    elseif not R.HasMine(name) then return false end
    local stamp = Tick()
    local send = s and cfg.guildSync
    if send and not Emit(all and "A" or "M",stamp,key) then
        PN.Print("Guild sync is busy. Try removing the note again in a moment.")
        return false
    end
    Clear(send and s or nil,key,Sync.Canon(PN.MyFullName()),stamp,all,true,keepDraft)
    PN.Print((all and "Cleared all shared notes on " or "Removed your note on ") .. label ..
        (send and ". Guild update queued." or " locally."))
    return true
end

function R.Receive(sender,body)
    local s = State()
    if not s or type(sender)~="string" or sender=="" or #body>150 then return end
    local op,raw,value = body:match("^([PAM])|(%d+)|([^|%c]+)$")
    local stamp = tonumber(raw)
    if not stamp or #raw~=13 or stamp < 1 or stamp > Now()+60000 or #value>100 then return end
    if op == "P" then
        if Admin(sender) then UpdatePolicy(s,tonumber(value),stamp) end
        return
    end
    if op == "A" and not R.Allowed(sender) then return end
    local key = Data.Key(value)
    if not key or key ~= value then return end
    Clear(s,key,Sync.Canon(sender),stamp,op=="A",false)
end

-- Only authors can replay their personal removals, and only a currently
-- authorized sender may replay a guild clear. No note content is retained.
function R.Answer()
    local s = State()
    if not s then return end
    if s.policy > 0 and Admin() then Emit("P",s.policy,s.rank) end
    local me = Sync.Canon(PN.MyFullName())
    for key,by in pairs(s.mine) do
        if by[me] and by[me] > (s.all[key] or 0) then Emit("M",by[me],key) end
    end
    if R.Allowed() then
        for key,stamp in pairs(s.all) do Emit("A",stamp,key) end
    end
end

function R.Prune()
    for key,rec in pairs(Data.Store().players) do
        if Data.IsEmpty(rec) then Data.Store().players[key] = nil end
    end
    for key,by in pairs(Sync.GuildStore()) do
        for who,entry in pairs(by) do
            if Data.IsEmpty(entry) then by[who] = nil end
        end
        if not next(by) then Sync.GuildStore()[key] = nil end
    end
end
return R
