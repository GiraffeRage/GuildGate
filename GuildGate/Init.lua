-- GuildGate - startup
--
-- Loads last, so every module exists before anything is wired up.

local ADDON_NAME, PN = ...

PN.VERSION = "3.15.10"
do
    local GetMeta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    if type(GetMeta) == "function" then
        local ok, value = pcall(GetMeta, ADDON_NAME or "GuildGate", "Version")
        if ok and type(value) == "string" and value ~= "" then PN.VERSION = value end
    end
end

--- One place for chat output, so every message looks the same.
function PN.Print(message)
    if type(message) ~= "string" then return end
    DEFAULT_CHAT_FRAME:AddMessage("|cff66ccffGuildGate:|r " .. message)
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
-- The guild roster is NOT loaded at PLAYER_LOGIN. Guild name and the
-- officer privileges both read roster data, so until this fires the
-- heading has no guild name and an officer looks like a regular member.
frame:RegisterEvent("GUILD_ROSTER_UPDATE")
frame:RegisterEvent("PLAYER_GUILD_UPDATE")

frame:SetScript("OnEvent", function(_, event)
    -- The roster arriving (or changing) only needs the guild-derived
    -- parts redrawn, not the whole login path re-run.
    if event == "GUILD_ROSTER_UPDATE" or event == "PLAYER_GUILD_UPDATE" then
        PN.Profiles.BindLegacy()
        if PN.GuildTab and PN.GuildTab.RefreshTitle then
            pcall(PN.GuildTab.RefreshTitle)
        end
        if PN.GuildTab then pcall(PN.GuildTab.RefreshBadge) end
        if PN.CalendarPane and PN.CalendarPane.__Window() and PN.CalendarPane.__Window():IsShown() then
            pcall(PN.CalendarPane.Refresh)
        end
        if PN.Options and PN.Options.Load then
            pcall(PN.Options.Load)
        end
        return
    end

    PN.Settings.Get()

    PN.Menu.Register()
    if not PN.Sync.Register() then
        PN.Print("Could not register guild sync. Incoming proposals and listings may be unavailable.")
    end

    -- Move notes and tags onto the key the corrected name rule gives, for
    -- records an older build filed under a wrong one. Safe and silent: it
    -- only re-derives each key from the record's own stored name.
    if PN.Data and PN.Data.RepairKeys then
        local okKeys, moved, merged = pcall(PN.Data.RepairKeys)
        if okKeys and ((moved or 0) > 0 or (merged or 0) > 0) then
            PN.Print(string.format(
                "repaired %d player record(s)%s.",
                (moved or 0) + (merged or 0),
                (merged or 0) > 0 and string.format(", merging %d duplicate(s)", merged) or ""))
        end
    end

    -- Fold a bare first-name record into its full-name twin. The note
    -- window used to open our own page under UnitName("player"), which is
    -- the first name only here, so a second record grew alongside the real
    -- one and the two never synced. The name sites are fixed; this puts
    -- an already-split save back together.
    if PN.Data and PN.Data.MergeFirstNames then
        local okFirst, foldedIn = pcall(PN.Data.MergeFirstNames)
        if okFirst and (foldedIn or 0) > 0 then
            PN.Print(string.format(
                "merged %d split player record(s) back together.", foldedIn))
        end
    end

    -- Reclaim any of this character's own services that an older build filed
    -- as a guildmate's under a truncated name. Harmless once there are none.
    if PN.Services and PN.Services.PurgeSelfEchoes then

        -- Two counts: reclaimed as your own, and dropped as exact
        -- duplicates. The single-count version that used to shadow this
        -- function deleted rather than reclaimed; see Services.lua.
        local okEcho, moved, dropped = pcall(PN.Services.PurgeSelfEchoes)
        if okEcho and ((moved or 0) + (dropped or 0)) > 0 then
            PN.Print(string.format(
                "reclaimed %d listing(s) of your own, cleared %d duplicate(s).",
                moved or 0, dropped or 0))
        end
    end
    if PN.Services and PN.Services.PurgeSelfNeeds then
        local okNeeds, movedNeeds = pcall(PN.Services.PurgeSelfNeeds)
        if okNeeds and (movedNeeds or 0) > 0 then
            PN.Print(string.format(
                "reclaimed %d need(s) of your own.", movedNeeds))
        end
    end

    -- Both boards expire after ten days. Sweeping at login means a stale
    -- entry never shows even once, and the saved file shrinks on its own.
    do
        local sMine, sTheirs = 0, 0
        if PN.Services and PN.Services.SweepAll then
            sMine, sTheirs = PN.Services.SweepAll()
        end
        local nMine, nTheirs = 0, 0
        if PN.Needs and PN.Needs.SweepAll then
            nMine, nTheirs = PN.Needs.SweepAll()
        end
        local gone = (sMine or 0) + (sTheirs or 0) + (nMine or 0) + (nTheirs or 0)
        if gone > 0 then
            PN.Print(string.format("%d listing(s) passed their ten days and were removed.", gone))
        end
    end
    PN.NoteRemoval.Prune()
    PN.Profiles.BindLegacy()
    PN.GrudgekeeperBridge.Start()
    PN.Search.ApplyButtonSettings()
    PN.GuildTab.Start()

    -- The calendar needs the roster to know who may propose and who may
    -- answer, and the roster arrives after login rather than with it.
    if PN.Ranks and PN.Ranks.Scan then pcall(PN.Ranks.Scan, true) end
    if PN.Calendar and PN.Calendar.Sweep then pcall(PN.Calendar.Sweep) end
    if PN.Calendar then pcall(PN.Calendar.RepairReviews) end
    if PN.Items and PN.Items.Start then PN.Items.Start() end
    PN.Plate.Update()
    -- The roster lands a moment after login; re-read it, then put the
    -- pending count on the calendar button.
    if C_Timer and C_Timer.After then
        C_Timer.After(6, function()
            if PN.Ranks and PN.Ranks.Scan then pcall(PN.Ranks.Scan, true) end
            if PN.GuildTab and PN.GuildTab.RefreshBadge then
                pcall(PN.GuildTab.RefreshBadge)
            end
        end)
    end


    -- Ask the guild what they have, once we are actually in the world.
    if C_Timer and C_Timer.After then
        C_Timer.After(5, function()
            if IsInGuild and IsInGuild() and PN.Settings.Get().guildSync then
                PN.Calendar.BroadcastMine()
                PN.Sync.RequestAll()
            end
        end)
    end

    PN.Print(string.format(
        "v%s loaded. Right-click a portrait for GuildGate options. Right-click the GuildGate minimap button for settings.",
        tostring(PN.VERSION)))
end)
