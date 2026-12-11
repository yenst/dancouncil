-- Mocked WoW Forever API smoke test for Dancouncil.
-- Verifies TOC load order, UI construction, Master Loot corpse flow,
-- GiveMasterLoot awarding, native Blizzard Settings panel, and Debug Mode.
-- Run from repo root: lua5.1 tests/smoke.lua

local passed, failed = 0, 0
local function check(cond, msg)
    if not cond then
        failed = failed + 1
        io.stderr:write("SMOKE FAIL: " .. tostring(msg) .. "\n")
    else
        passed = passed + 1
    end
end

-- Minimal WoW Forever frame & API mocks -------------------------------------

_G.STANDARD_TEXT_FONT = "Fonts\\FRIZQT__.TTF"
_G.UISpecialFrames = {}
_G.SlashCmdList = {}
_G.LOOT_SLOT_ITEM = 1
_G.RAID_CLASS_COLORS = {
    WARRIOR = { r = 0.78, g = 0.61, b = 0.43 },
    MAGE = { r = 0.25, g = 0.78, b = 0.92 },
    PRIEST = { r = 1, g = 1, b = 1 },
}

local printed = {}
_G.DEFAULT_CHAT_FRAME = {
    AddMessage = function(_, msg) printed[#printed + 1] = msg end,
}

local chatSent = {}
_G.SendChatMessage = function(msg, ch)
    chatSent[#chatSent + 1] = { msg = msg, ch = ch }
end

local addonSent = {}
_G.C_ChatInfo = {
    RegisterAddonMessagePrefix = function() return true end,
    SendAddonMessage = function(prefix, text, ch)
        addonSent[#addonSent + 1] = { prefix = prefix, text = text, ch = ch }
        return true
    end,
}

_G.C_Timer = {
    After = function(_, fn) end, -- defer periodic timers in smoke test
}

local mockNow = 1700000000
_G.GetServerTime = function() return mockNow end
_G.GetTime = function() return 100 end
_G.GetPhysicalScreenSize = function() return 1920, 1080 end
_G.UnitName = function(unit)
    if unit == "player" then return "Aldric", nil end
    if unit == "raid1" then return "Aldric", nil end
    if unit == "raid2" then return "Talia", nil end
    if unit == "target" then return "Nefarian", nil end
    return nil
end
_G.UnitGUID = function(unit)
    if unit == "player" or unit == "raid1" then return "Player-1-0001" end
    if unit == "raid2" then return "Player-1-0002" end
    return nil
end
_G.UnitClass = function(unit)
    if unit == "raid2" then return "Mage", "MAGE" end
    return "Warrior", "WARRIOR"
end
_G.UnitExists = function() return true end
_G.UnitIsDead = function() return true end
_G.UnitIsUnit = function(a, b) return a == "raid1" and b == "player" end
_G.IsInGuild = function() return true end
_G.GetGuildInfo = function() return "Order of the Lion", "Officer", 1 end
_G.CanEditOfficerNote = function() return true end
_G.GuildControlGetNumRanks = function() return 4 end
_G.GuildControlGetRankName = function(i) return ({ "Guild Master", "Officer", "Raider", "Trial" })[i] end
_G.GetNumGuildMembers = function() return 2 end
_G.GetGuildRosterInfo = function(i)
    local rows = {
        { "Aldric Vance-Forever", "Officer", 1, 60, "Warrior", "Stormwind", "", "", true, 0, "WARRIOR", 0, 0, false, false, 0, "Player-1-0001" },
        { "Talia Crest-Forever", "Raider", 2, 60, "Mage", "Stormwind", "", "", true, 0, "MAGE", 0, 0, false, false, 0, "Player-1-0002" },
    }
    if rows[i] then
        return unpack(rows[i])
    end
end
_G.IsInRaid = function() return true end
_G.IsInGroup = function() return true end
_G.GetNumGroupMembers = function() return 2 end
_G.GetLootMethod = function() return "master", 0, 1 end
_G.GetLootThreshold = function() return 4 end
_G.GetInventoryItemLink = function() return "|cffa335ee|Hitem:16800::::::::60:::::::|h[Arcanist Boots]|h|r" end

local ITEM_DB = {
    [19379] = { "Neltharion's Tear", "|cffa335ee|Hitem:19379::::::::60:::::::|h[Neltharion's Tear]|h|r", 4, 83, 60, "Armor", "Misc", 1, "INVTYPE_TRINKET", "tex1", 0, 4, 0 },
    [19372] = { "Helm of Endless Rage", "|cffa335ee|Hitem:19372::::::::60:::::::|h[Helm of Endless Rage]|h|r", 4, 74, 60, "Armor", "Plate", 1, "INVTYPE_HEAD", "tex2", 0, 4, 4 },
    [19002] = { "Head of Nefarian", "|cffa335ee|Hitem:19002::::::::60:::::::|h[Head of Nefarian]|h|r", 4, 60, 60, "Quest", "Quest", 1, "", "tex3", 0, 12, 0 },
    [16800] = { "Arcanist Boots", "|cffa335ee|Hitem:16800::::::::60:::::::|h[Arcanist Boots]|h|r", 4, 66, 60, "Armor", "Cloth", 1, "INVTYPE_FEET", "tex4", 0, 4, 1 },
}

_G.GetItemInfo = function(item)
    local id = type(item) == "number" and item or tonumber(tostring(item):match("item:(%d+)"))
    local row = id and ITEM_DB[id]
    if row then
        return unpack(row)
    end
end
_G.GetItemIcon = function() return "tex" end

local CORPSE_SLOTS = {
    [1] = ITEM_DB[19379][2],
    [2] = ITEM_DB[19372][2],
    [3] = ITEM_DB[19002][2], -- quest item: must be filtered out
}
_G.GetNumLootItems = function() return #CORPSE_SLOTS end
_G.GetLootSlotType = function() return 1 end
_G.GetLootSlotLink = function(slot) return CORPSE_SLOTS[slot] end
_G.GetMasterLootCandidate = function(_, ci) return ({ "Aldric Vance", "Talia Crest" })[ci] end

local playedSounds = {}
_G.PlaySoundFile = function(path, channel)
    playedSounds[#playedSounds + 1] = { path = path, channel = channel }
    return true, 1
end
local givenLoot = {}
_G.GiveMasterLoot = function(slot, ci)
    givenLoot[#givenLoot + 1] = { slot = slot, ci = ci }
end

local registeredSettings = {}
_G.Settings = {
    RegisterCanvasLayoutCategory = function(frame, title)
        local cat = { frame = frame, title = title, GetID = function() return 42 end }
        registeredSettings[#registeredSettings + 1] = cat
        return cat
    end,
    RegisterAddOnCategory = function() end,
    OpenToCategory = function() end,
}

-- Frame widget mock
local function makeObj(kind)
    local o = {
        _kind = kind,
        _shown = true,
        _scripts = {},
        _text = "",
        _w = 100,
        _h = 100,
        _enabled = true,
    }
    local mt = {}
    function mt:__index(k)
        if type(k) ~= "string" or not k:match("^[A-Z]") then
            return nil
        end
        return function(self, ...)
            if k == "Show" then self._shown = true; if self._scripts.OnShow then self._scripts.OnShow(self) end
            elseif k == "Hide" then self._shown = false
            elseif k == "SetShown" then local v = ...; self._shown = v and true or false
            elseif k == "IsShown" then return self._shown
            elseif k == "SetSize" then self._w, self._h = ...
            elseif k == "SetWidth" then self._w = ...
            elseif k == "SetHeight" then self._h = ...
            elseif k == "GetWidth" then return self._w
            elseif k == "GetHeight" then return self._h
            elseif k == "GetEffectiveScale" then return 1
            elseif k == "SetText" then self._text = tostring((...) or "")
            elseif k == "GetText" then return self._text
            elseif k == "GetFont" then return "Fonts\\FRIZQT__.TTF"
            elseif k == "HasFocus" then return false
            elseif k == "SetEnabled" then self._enabled = (...) == true
            elseif k == "SetScript" then local ev, fn = ...; self._scripts[ev] = fn
            elseif k == "HookScript" then
                local ev, fn = ...
                local prev = self._scripts[ev]
                self._scripts[ev] = function(...)
                    if prev then prev(...) end
                    fn(...)
                end
            elseif k == "CreateTexture" then return makeObj("Texture")
            elseif k == "CreateFontString" then return makeObj("FontString")
            elseif k == "GetPoint" then return "CENTER", nil, "CENTER", 0, 0
            elseif k == "Click" then if self._scripts.OnClick then self._scripts.OnClick(self, "LeftButton") end
            end
        end
    end
    return setmetatable(o, mt)
end

_G.UIParent = makeObj("UIParent")
_G.GameTooltip = makeObj("GameTooltip")
_G.CreateFrame = function(frameType, globalName)
    local f = makeObj(frameType)
    if globalName then
        _G[globalName] = f
    end
    return f
end

-- Load all Lua files listed in Dancouncil.toc -------------------------------

local ns = {}
local tocFiles = {}
for line in io.lines("Dancouncil.toc") do
    local file = line:match("^([%w_%-/]+%.lua)%s*$")
    if file then
        tocFiles[#tocFiles + 1] = file
    end
end
check(#tocFiles >= 12, "TOC contains addon Lua files")

for _, file in ipairs(tocFiles) do
    local chunk, err = loadfile(file)
    assert(chunk, "Failed to load " .. file .. ": " .. tostring(err))
    chunk("Dancouncil", ns)
end

-- Fire ADDON_LOADED + PLAYER_LOGIN ------------------------------------------

local onEvent = ns.EventFrame._scripts.OnEvent
check(type(onEvent) == "function", "Core registered OnEvent")
onEvent(ns.EventFrame, "ADDON_LOADED", "Dancouncil")
onEvent(ns.EventFrame, "PLAYER_LOGIN")

check(DancouncilDB and DancouncilDB.version == 2, "DancouncilDB initialized to schema v2")
check(#registeredSettings == 1, "Native Blizzard Settings panel registered")
check(ns.MasterLoot.ClassForName("Aldric Vance") == "WARRIOR", "ClassForName resolves guildmate class from roster")
check(ns.MasterLoot.ClassForName("Talia Crest") == "MAGE", "ClassForName resolves Talia Crest as MAGE")

-- Corpse-direct Master Loot flow --------------------------------------------

onEvent(ns.EventFrame, "LOOT_READY")
local mlPrompt = ns.PromptWindow.MLFrame()
check(mlPrompt and mlPrompt:IsShown(), "ML Start Prompt shown on boss corpse loot")

-- Start session directly with the 2 eligible drops (quest item was filtered)
local session = ns.MasterLoot.StartSession("Nefarian", {
    { itemID = 19379, name = "Neltharion's Tear", link = ITEM_DB[19379][2], quality = 4, ilvl = 83, equipLoc = "INVTYPE_TRINKET", lootSlot = 1, typeID = 4, subTypeID = 0 },
    { itemID = 19372, name = "Helm of Endless Rage", link = ITEM_DB[19372][2], quality = 4, ilvl = 74, equipLoc = "INVTYPE_HEAD", lootSlot = 2, typeID = 4, subTypeID = 4 },
}, false)
check(session ~= nil, "MasterLoot started session")
check(ns.CouncilWindow.Frame() and ns.CouncilWindow.Frame():IsShown(), "Council window opened automatically for ML/Council")
check(ns.PromptWindow.RaiderFrame() and ns.PromptWindow.RaiderFrame():IsShown(), "Raider popup opened for pending items")

-- Re-opening corpse must silently re-bind slots without re-showing ML Prompt
mlPrompt:Hide()
onEvent(ns.EventFrame, "LOOT_READY")
check(not mlPrompt:IsShown(), "Re-opening corpse re-binds slots without re-prompting")

-- Raider submits response, council votes, ML tests tiebreaker Roll, then awards via GiveMasterLoot
ns.MasterLoot.SubmitResponse(1, "bis", "Last piece", false)
ns.MasterLoot.OverrideResponse(1, "Talia Crest", "upgrade")
check(ns.Session.active.items[1].responses["Talia Crest"].responseId == "upgrade", "OverrideResponse updates candidate response")
ns.MasterLoot.RequestReroll(1, "Aldric Vance")
check(ns.Session.active.items[1].responses["Aldric Vance"] == nil and ns.PromptWindow.RaiderFrame():IsShown(), "RequestReroll clears self response and re-opens Raider popup")
ns.MasterLoot.SubmitResponse(1, "bis", "Last piece", false)
ns.Session.RecordResponse(1, "Talia Crest", { responseId = "bis", note = "Prio", class = "MAGE" })
local rollRes, rollWin = ns.MasterLoot.SimulateRoll(1)
check(rollRes and #rollRes == 2 and rollWin ~= nil, "SimulateRoll breaks tie between 2 BiS contenders")
local poll = ns.MasterLoot.StartPoll(1, { "Aldric Vance", "Talia Crest" })
check(poll ~= nil and ns.PromptWindow.PollFrame() and ns.PromptWindow.PollFrame():IsShown(), "StartPoll opens live Raid Poll popup")
check(#playedSounds == 1 and playedSounds[1].path:find("poll%.mp3") ~= nil, "StartPoll plays bundled poll.mp3 voice cue")
ns.db.settings.pollSound = false
check(not ns.MasterLoot.PlayPollSound(), "Disabling Raid Poll Voice Cue suppresses sound")
ns.db.settings.pollSound = true
ns.MasterLoot.CastPollVote(1, "Talia Crest")
ns.MasterLoot.ClosePoll(1)
ns.MasterLoot.ToggleVote(1, "Aldric Vance")
local awarded = ns.MasterLoot.AwardItem(1, "Talia Crest")
check(awarded, "AwardItem succeeded")
check(#givenLoot == 1 and givenLoot[1].slot == 1 and givenLoot[1].ci == 2, "GiveMasterLoot called with slot 1, candidate 2 (Talia)")
check(#chatSent == 2 and chatSent[2].ch == "RAID", "Raid chat roll + award announcements sent")

local hist = ns.Store.SortedHistory(ns.Store.Guild())
check(#hist == 1 and hist[1].winner == "Talia Crest", "Award written to guild History")

-- Slash commands & Debug Mode flow ------------------------------------------

-- Test DE fallback queue: #1 offline/missing (skipped) -> #2 Talia bags full (UI_ERROR_MESSAGE) -> #3 Aldric succeeds (LOOT_SLOT_CLEARED)
local g = ns.Store.Guild()
g.setup.deRaiders = { "Offline Ghost", "Talia Crest", "Aldric Vance" }
g.setup.autoDeQuality = 3
mockNow = mockNow + 5
ns.MasterLoot.AwardItem(2, "Disenchant", "Disenchant")
check(#givenLoot == 2 and givenLoot[2].slot == 2 and givenLoot[2].ci == 2, "DE queue skips absent #1 and tries #2 (Talia)")
onEvent(ns.EventFrame, "UI_ERROR_MESSAGE", 1, "That player's inventory is full.")
check(#givenLoot == 3 and givenLoot[3].slot == 2 and givenLoot[3].ci == 1, "DE queue retries #3 (Aldric) after bags-full error")
onEvent(ns.EventFrame, "LOOT_SLOT_CLEARED", 2)
local histAfterDE = ns.Store.SortedHistory(ns.Store.Guild())
check(#histAfterDE == 2 and histAfterDE[1].winner == "Aldric Vance" and histAfterDE[1].response == "Disenchant", "DE award recorded to #3 fallback winner on LOOT_SLOT_CLEARED")

-- Reset debug check (council-only debug role cannot edit guild settings)
ns.HandleSlash("settings")
ns.HandleSlash("history")
check(ns.HistoryWindow.Frame() and ns.HistoryWindow.Frame():IsShown(), "/dc history opens standalone History window")

ns.HandleSlash("debug on")
check(ns.Debug.IsActive(), "/dc debug on activates Debug Mode")

ns.HandleSlash("debug council")
check(not ns.MasterLoot.CanPlayerEditSetup(), "Debug Council-only role cannot edit guild setup")

-- Switch to Raider role: cannot edit setup, /dc test opens Raider Popup
ns.HandleSlash("debug raider")
check(not ns.MasterLoot.CanPlayerEditSetup(), "Debug Raider role cannot edit setup")
ns.HandleSlash("test")
check(ns.Session.active and ns.Session.active.isMock, "/dc test launches mock session")

-- Switch back to ML role, seed history, test guild sync, then reset cleanly
ns.HandleSlash("debug ml")
check(ns.MasterLoot.CanPlayerEditSetup(), "Debug ML role can edit setup")
ns.HandleSlash("debug seed")
ns.HandleSlash("debug sync")
local histWithMock = ns.Store.SortedHistory(ns.Store.Guild())
check(#histWithMock > 1, "Debug seed + loopback sync populated history")

ns.HandleSlash("debug reset")
check(ns.Session.active == nil, "Debug reset ends mock session")
local histAfterReset = ns.Store.SortedHistory(ns.Store.Guild())
check(#histAfterReset == 2 and histAfterReset[1].winner == "Aldric Vance", "Debug reset clears mock history while keeping real awards")

print(string.format("Smoke tests: %d passed, %d failed", passed, failed))
if failed > 0 then
    os.exit(1)
end
