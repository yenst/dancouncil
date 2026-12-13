local ADDON, ns = ...

-- Addon bootstrap, WoW event wiring, and slash commands (/dc, /dancouncil).
local events = CreateFrame("Frame")

local function onAddonLoaded(name)
    if name ~= ADDON then
        return
    end
    DancouncilDB = ns.Store.Init(DancouncilDB)
end

local function onPlayerLogin()
    -- Build Settings & Minimap on PLAYER_LOGIN (matching Marketplace/Core.lua)
    -- so EllesmereUI's RegisterSkin callback has populated Theme.skin first.
    ns.Theme.Load()
    ns.MasterLoot.RequestGuildRoster()
    ns.Settings.Init()
    ns.Minimap.Init()
    ns.Sync.Start()
end

events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("CHAT_MSG_ADDON")
events:RegisterEvent("CHAT_MSG_WHISPER")
events:RegisterEvent("LOOT_READY")
events:RegisterEvent("LOOT_OPENED")
events:RegisterEvent("LOOT_SLOT_CLEARED")
events:RegisterEvent("LOOT_CLOSED")
events:RegisterEvent("UI_ERROR_MESSAGE")
events:RegisterEvent("ENCOUNTER_END")
events:RegisterEvent("GUILD_ROSTER_UPDATE")
events:RegisterEvent("GROUP_ROSTER_UPDATE")
events:RegisterEvent("PARTY_LOOT_METHOD_CHANGED")

events:SetScript("OnEvent", function(_, event, ...)
    if event == "ADDON_LOADED" then
        onAddonLoaded(...)
    elseif event == "PLAYER_LOGIN" then
        onPlayerLogin()
    elseif event == "CHAT_MSG_ADDON" then
        ns.Sync.OnAddonMessage(...)
    elseif event == "CHAT_MSG_WHISPER" then
        local message, sender = ...
        local guid = select(12, ...)
        ns.AutoInvite.OnWhisper(message, sender, guid)
    elseif event == "LOOT_READY" then
        ns.MasterLoot.OnLootReady()
    elseif event == "LOOT_OPENED" then
        ns.MasterLoot.OnLootOpened()
    elseif event == "LOOT_SLOT_CLEARED" then
        local slot = ...
        ns.MasterLoot.OnLootSlotCleared(slot)
    elseif event == "LOOT_CLOSED" then
        ns.MasterLoot.OnLootClosed()
    elseif event == "UI_ERROR_MESSAGE" then
        local _, msg = ...
        ns.MasterLoot.OnUIErrorMessage(msg)
    elseif event == "ENCOUNTER_END" then
        local _, encounterName = ...
        ns.MasterLoot.OnEncounterEnd(encounterName)
    elseif event == "GROUP_ROSTER_UPDATE" or event == "PARTY_LOOT_METHOD_CHANGED" then
        if event == "GROUP_ROSTER_UPDATE" then
            ns.MasterLoot.OnRosterUpdate()
            ns.AutoInvite.OnRosterUpdate()
        end
        ns.PromptWindow.CheckMLPrompt()
    elseif event == "GUILD_ROSTER_UPDATE" then
        ns.MasterLoot.ScanGuildRoster()
        ns.Refresh()
        if ns.Settings then
            ns.Settings.Refresh()
        end
    end
end)

-- Slash commands ------------------------------------------------------------

local function handleDebugCommand(arg)
    local sub = ns.Trim(arg):lower()
    if sub == "" then
        ns.Debug.SetActive(not ns.Debug.IsActive())
    elseif sub == "on" then
        ns.Debug.SetActive(true)
    elseif sub == "off" then
        ns.Debug.SetActive(false)
    elseif sub == "ml" or sub == "council" or sub == "raider" then
        if not ns.Debug.IsActive() then
            ns.Debug.SetActive(true)
        end
        ns.Debug.SetRole(sub)
    elseif sub == "loot" then
        ns.Debug.SimulateBossLoot()
    elseif sub == "seed" then
        ns.Debug.SeedHistory()
    elseif sub == "sync" then
        ns.Debug.SimulateGuildSync()
    elseif sub == "reset" then
        ns.Debug.Reset()
    elseif sub == "log" then
        ns.db.settings.debugLog = not ns.db.settings.debugLog
        ns.Print("Debug chat log " .. (ns.db.settings.debugLog and "on" or "off") .. ".")
    elseif sub == "info" then
        local gName, gRankName, gRankIdx = GetGuildInfo and GetGuildInfo("player")
        ns.Print(string.format("self=%s | guild=%s | rank=%s (%s) | officer=%s | council=%s | canEdit=%s",
            tostring(ns.Sync.SelfName()),
            tostring(gName),
            tostring(gRankName),
            tostring(ns.MasterLoot.GetPlayerGuildRank()),
            tostring(ns.MasterLoot.IsPlayerOfficer()),
            tostring(ns.MasterLoot.IsPlayerCouncil()),
            tostring(ns.MasterLoot.CanPlayerEditSetup())))
        ns.Print(ns.MasterLoot.LootStatus())
    else
        ns.Print("Debug usage: /dc debug [on|off|ml|council|raider|loot|seed|sync|reset|log|info]")
    end
end

local function handleSlash(msg)
    local cmd, rest = ns.Trim(msg):match("^(%S+)%s*(.*)$")
    cmd = (cmd or ""):lower()

    if cmd == "" then
        ns.CouncilWindow.Toggle()
    elseif cmd == "history" then
        ns.HistoryWindow.Toggle()
    elseif cmd == "settings" or cmd == "options" or cmd == "config" then
        ns.Settings.Open()
    elseif cmd == "add" then
        ns.MasterLoot.AddManualItem(rest)
    elseif cmd == "sync" then
        ns.Sync.SendHello()
        ns.Print("Requested guild sync.")
    elseif cmd == "test" then
        ns.Debug.SimulateBossLoot()
    elseif cmd == "debug" then
        handleDebugCommand(rest)
    else
        ns.Print("Commands: /dc | /dc settings | /dc history | /dc add <item> | /dc sync | /dc test | /dc debug")
    end
end

SLASH_DANCOUNCIL1 = "/dc"
SLASH_DANCOUNCIL2 = "/dancouncil"
SlashCmdList["DANCOUNCIL"] = handleSlash

ns.HandleSlash = handleSlash
ns.EventFrame = events
