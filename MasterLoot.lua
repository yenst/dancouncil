local _, ns = ...

-- Corpse-direct Master Loot pipeline, guild permissions bridge, equipped gear
-- inspection, session orchestration, and optional Raid chat announcements.
local MasterLoot = {}
ns.MasterLoot = MasterLoot

MasterLoot.lootOpen = false
MasterLoot.lastBoss = ""
MasterLoot.rosterRankIndex = nil
local MISC_TYPE, MOUNT_SUBTYPE = 15, 5
local SPIN_REASON = "Casino Royale"
local LOOT_RETRY_DELAY = 0.1
local LOOT_RETRIES = 10
local DEFAULT_THRESHOLD = 3
local LEGACY_ITEM_SLOT = 1
local lootScan
local lastLinkedLoot -- { boss, drops } survives closing the picker without starting council
local rosterClasses = {}
local pendingDE = {} -- [lootSlot] = active DE transfer awaiting LOOT_SLOT_CLEARED / fallback retry
local deToken = 0

local function noteClass(name, classToken)
    local clean = ns.ShortName(name)
    if clean == "" or type(classToken) ~= "string" or classToken == "" then
        return
    end
    local key = clean:lower()
    local cls = classToken:upper()
    rosterClasses[key] = cls
    if ns.db and ns.db.classCache then
        ns.db.classCache[key] = cls
    end
end

function MasterLoot.ClassForName(name)
    local key = ns.ShortName(name):lower()
    if key == "" then
        return nil
    end
    if rosterClasses[key] then
        return rosterClasses[key]
    end
    if ns.Debug and ns.Debug.IsActive() then
        for _, m in ipairs(ns.Debug.BuildMockRoster()) do
            if m.name:lower() == key then
                return m.class
            end
        end
    end
    if ns.db and ns.db.classCache and ns.db.classCache[key] then
        return ns.db.classCache[key]
    end
    return nil
end

-- Skipped when scanning a corpse for council drops.
local SKIP_ITEM_TYPES = {
    [0] = true,  -- Consumable
    [7] = true,  -- Tradeskill
    [12] = true, -- Quest
}

local function readItemInfo(item)
    local fn = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if not fn then
        return nil
    end
    local name, link, quality, ilvl, _, _, _, _, equipLoc, texture, _, typeID, subTypeID = fn(item)
    if not name then
        return nil
    end
    return {
        itemID = ns.ItemIDFromLink(link) or ns.ItemIDFromLink(item) or 0,
        name = name,
        link = link,
        quality = quality or 1,
        ilvl = ilvl or 0,
        equipLoc = equipLoc or "",
        texture = texture,
        typeID = typeID,
        subTypeID = subTypeID,
    }
end

-- Permissions & guild roster bridge -----------------------------------------

function MasterLoot.GetLootMethod()
    if C_PartyInfo and C_PartyInfo.GetLootMethod then
        return C_PartyInfo.GetLootMethod()
    end
    if GetLootMethod then
        return GetLootMethod()
    end
    return nil
end

local function raidUsesMasterLoot(method)
    if not (IsInRaid and IsInRaid()) or method == nil then return false end
    if method == "master" then return true end
    if not (Enum and Enum.LootMethod) then return false end
    return method == Enum.LootMethod.Masterlooter
end

local function isRaidMasterLooter()
    local method, partyID, raidID = MasterLoot.GetLootMethod()
    if not raidUsesMasterLoot(method) then return false end
    -- Forever exposes the assignment directly even when GetLootMethod has
    -- no unit indices yet. Keep the index checks for older clients.
    if IsMasterLooter then
        local assigned = IsMasterLooter()
        if assigned ~= nil then return assigned end
    end
    if partyID == 0 then return true end
    if raidID and UnitIsUnit then
        return UnitIsUnit("raid" .. raidID, "player")
    end
    return false
end

function MasterLoot.IsMasterLooter()
    if ns.Debug.IsActive() then return ns.Debug.Role() == "ml" end
    local s = ns.Session.active
    if s and s.isMock then return not IsInGroup() and s.ml == ns.Sync.SelfName() end
    return isRaidMasterLooter()
end

-- A solo preview can control its own session, never process real LOOT_READY.
function MasterLoot.CanStartCouncil(isMock)
    if ns.Debug.IsActive() then return isMock == true and ns.Debug.Role() == "ml" end
    if isMock then return not IsInGroup() end
    return isRaidMasterLooter()
end

function MasterLoot.OnRosterUpdate()
    local s = ns.Session.active
    if s and s.isMock and not ns.Debug.IsActive() and IsInGroup() then
        MasterLoot.EndSession()
    end
end

-- Scans the guild roster to learn every guildmate's Forever "First Last" name
-- by GUID (since UnitName returns only the first name) and our own rank index.
function MasterLoot.ScanGuildRoster()
    if not (IsInGuild and IsInGuild() and GetNumGuildMembers and GetGuildRosterInfo) then
        MasterLoot.rosterRankIndex = nil
        return
    end
    local myGuid = UnitGUID and UnitGUID("player")
    local total = GetNumGuildMembers() or 0
    for i = 1, total do
        local name, _, rankIndex, _, _, _, _, _, _, _, classFile, _, _, _, _, _, guid = GetGuildRosterInfo(i)
        if name then
            noteClass(name, classFile)
        end
        if name and guid and guid ~= "" then
            ns.RegisterUnitGUID(guid, name)
            if myGuid and guid == myGuid then
                ns.Sync.LearnSelf(name)
                if type(rankIndex) == "number" then
                    MasterLoot.rosterRankIndex = rankIndex
                end
            end
        end
    end
end

function MasterLoot.RequestGuildRoster()
    if not (IsInGuild and IsInGuild()) then
        return
    end
    if C_GuildInfo and C_GuildInfo.GuildRoster then
        pcall(C_GuildInfo.GuildRoster)
    elseif GuildRoster then
        pcall(GuildRoster)
    end
    MasterLoot.ScanGuildRoster()
end

function MasterLoot.GetPlayerGuildRank()
    if IsInGuild and IsInGuild() then
        if GetGuildInfo then
            local _, _, rankIndex = GetGuildInfo("player")
            if type(rankIndex) == "number" then
                return rankIndex
            end
        end
        if type(MasterLoot.rosterRankIndex) == "number" then
            return MasterLoot.rosterRankIndex
        end
    end
    if ns.Debug and ns.Debug.IsActive() then
        local role = ns.Debug.Role()
        if role == "ml" or role == "council" then
            return 1
        end
        return 2
    end
    return nil
end

function MasterLoot.IsPlayerOfficer()
    if C_GuildInfo and C_GuildInfo.CanEditOfficerNote and C_GuildInfo.CanEditOfficerNote() then
        return true
    end
    if CanEditOfficerNote and CanEditOfficerNote() then
        return true
    end
    if CanGuildPromote and CanGuildPromote() then
        return true
    end
    if IsGuildLeader and IsGuildLeader() then
        return true
    end
    return false
end

function MasterLoot.IsPlayerCouncil()
    if ns.Debug and ns.Debug.IsActive() then
        local role = ns.Debug.Role()
        return role == "ml" or role == "council"
    end
    if not (IsInGuild and IsInGuild()) then
        return true
    end
    local setup = ns.Store.Setup()
    local ml = ns.Session.active and ns.Session.active.ml or (MasterLoot.IsMasterLooter() and ns.Sync.SelfName() or nil)
    return ns.Store.IsCouncilMember(setup, ns.Sync.SelfName(), MasterLoot.GetPlayerGuildRank(), ml)
end

function MasterLoot.CanPlayerEditSetup()
    if ns.Debug and ns.Debug.IsActive() then
        return ns.Debug.Role() == "ml"
    end
    -- When unguilded, allow configuring the local setup freely.
    if not (IsInGuild and IsInGuild()) then
        return true
    end
    return ns.Store.CanEditSetup(MasterLoot.GetPlayerGuildRank())
end

function MasterLoot.GuildRanks()
    local out = { { value = -1, label = "Named members only" } }
    local count = GuildControlGetNumRanks and GuildControlGetNumRanks() or 0
    if count > 0 and GuildControlGetRankName then
        for i = 1, count do
            local name = GuildControlGetRankName(i) or ("Rank " .. i)
            local idx = i - 1
            local label = (idx == 0) and name or (name .. " & above")
            out[#out + 1] = { value = idx, label = label }
        end
        return out
    end
    for idx = 0, 3 do
        local name = ns.Debug and ns.Debug.MOCK_RANKS[idx] or ("Rank " .. idx)
        out[#out + 1] = { value = idx, label = (idx == 0) and name or (name .. " & above") }
    end
    return out
end

-- Returns { { name, class, online }, ... } from guild roster, active group,
-- and Debug Mode mock raid, sorted online-first then alphabetically.
function MasterLoot.SuggestCandidates()
    local byKey, out = {}, {}
    local function upsert(raw, classToken, online)
        local n = ns.ShortName(raw)
        if n == "" then
            return
        end
        local key = n:lower()
        local existing = byKey[key]
        if existing then
            if online then existing.online = true end
            if classToken and classToken ~= "" then existing.class = classToken end
            return
        end
        local entry = { name = n, class = classToken or "PRIEST", online = online == true }
        if classToken and classToken ~= "" then
            noteClass(n, classToken)
        end
        byKey[key] = entry
        out[#out + 1] = entry
    end

    local total = GetNumGuildMembers and GetNumGuildMembers() or 0
    for i = 1, total do
        local name, _, _, _, _, _, _, _, isOnline, _, classFile = GetGuildRosterInfo(i)
        if name then
            upsert(name, classFile, isOnline)
        end
    end
    local n = GetNumGroupMembers and GetNumGroupMembers() or 0
    local inRaid = IsInRaid and IsInRaid()
    for i = 1, n do
        local unit = inRaid and ("raid" .. i) or (i == n and "player" or ("party" .. i))
        local name = ns.UnitFullName(unit)
        local cls = ns.UnitClassToken(unit)
        if name ~= "" then
            upsert(name, cls, true)
        end
    end
    if ns.Debug and ns.Debug.IsActive() then
        for _, m in ipairs(ns.Debug.BuildMockRoster()) do
            upsert(m.name, m.class, true)
        end
    end

    table.sort(out, function(a, b)
        if a.online ~= b.online then
            return a.online
        end
        return a.name:lower() < b.name:lower()
    end)
    return out
end

function MasterLoot.SuggestCandidateNames()
    local out = {}
    for _, c in ipairs(MasterLoot.SuggestCandidates()) do
        out[#out + 1] = c.name
    end
    return out
end

-- Roster & equipped gear ----------------------------------------------------

function MasterLoot.ReadGroupRoster(isMock)
    if isMock or ns.Debug.IsActive() then
        return ns.Debug.BuildMockRoster()
    end
    local list = {}
    local n = GetNumGroupMembers and GetNumGroupMembers() or 0
    if n == 0 then
        local cls = ns.UnitClassToken("player")
        return { { name = ns.Sync.SelfName(), class = cls or "WARRIOR", hasAddon = true } }
    end
    local inRaid = IsInRaid and IsInRaid()
    local me = ns.Sync.SelfName()
    for i = 1, n do
        local unit = inRaid and ("raid" .. i) or (i == n and "player" or ("party" .. i))
        local name = ns.UnitFullName(unit)
        if name ~= "" then
            local cls = ns.UnitClassToken(unit)
            list[#list + 1] = {
                name = name,
                class = cls or "PRIEST",
                hasAddon = (name == me),
            }
        end
    end
    return list
end

function MasterLoot.ReadEquippedGear(equipLoc)
    local slots = ns.AutoPass.EQUIP_SLOTS[equipLoc or ""] or {}
    local g1, g1i, g2, g2i = nil, 0, nil, 0
    if GetInventoryItemLink then
        if slots[1] then
            g1 = GetInventoryItemLink("player", slots[1])
            local info = g1 and readItemInfo(g1)
            g1i = info and info.ilvl or 0
        end
        if slots[2] then
            g2 = GetInventoryItemLink("player", slots[2])
            local info = g2 and readItemInfo(g2)
            g2i = info and info.ilvl or 0
        end
    end
    return g1, g1i, g2, g2i
end

-- Corpse loot scanning & slot re-binding ------------------------------------

-- Forever can restrict target data inside an instance, even after the kill.
-- Never branch on an unreadable value or send it to the raid as a boss name.
local function readable(value)
    if issecretvalue and issecretvalue(value) then return nil end
    if canaccessvalue and not canaccessvalue(value) then return nil end
    return value
end

local function deadTargetName()
    if not UnitIsDead or not UnitName then return end
    if not readable(UnitIsDead("target")) then return end
    local name = readable(UnitName("target"))
    if type(name) == "string" and name ~= "" then return name end
end

local function currentBossName()
    -- This is only a label. A failed unit query must not discard the drops.
    local ok, name = pcall(deadTargetName)
    if ok and name then return name end
    if MasterLoot.lastBoss ~= "" then
        return MasterLoot.lastBoss
    end
    return "Boss Loot"
end

local function findSessionItem(items, id, matched)
    for _, item in ipairs(items) do
        if item.lootSlot and not item.awardedTo and item.itemID == id and not matched[item] then
            return item
        end
    end
end

-- A single duplicate from an earlier boss must not suppress a new prompt.
-- Rebind only after every drop has a distinct, unawarded corpse item.
local function rebindActiveSessionSlots(corpseItems)
    local s = ns.Session.active
    if not s or s.isMock then return false end
    local matched = {}
    for _, drop in ipairs(corpseItems) do
        local item = findSessionItem(s.items, drop.itemID, matched)
        if not item then return false end
        matched[item] = drop.lootSlot
    end
    for item, slot in pairs(matched) do
        item.lootSlot = slot
    end
    return true
end

-- Direct GiveMasterLoot candidate lookup (exact Forever First Last match first,
-- then unique first-name fallback).
local function findMLCandidateIndex(slot, playerName)
    if not (GetMasterLootCandidate and slot) then
        return nil
    end
    local target = ns.ShortName(playerName):lower()
    local firstOnly = target:match("^(%S+)") or target
    local fallbackIdx, fallbackMatches = nil, 0
    for ci = 1, 40 do
        local cand = GetMasterLootCandidate(slot, ci)
        if cand then
            local clean = ns.ShortName(cand):lower()
            if clean == target then
                return ci
            end
            if (clean:match("^(%S+)") or clean) == firstOnly then
                fallbackIdx = ci
                fallbackMatches = fallbackMatches + 1
            end
        end
    end
    if fallbackMatches == 1 then
        return fallbackIdx
    end
    return nil
end

-- Checks if a group member matching playerName is explicitly disconnected.
local function isPlayerOfflineInGroup(playerName)
    if not (UnitIsConnected and GetNumGroupMembers) then
        return false
    end
    local n = GetNumGroupMembers() or 0
    if n == 0 then
        return false
    end
    local target = ns.ShortName(playerName):lower()
    local firstOnly = target:match("^(%S+)") or target
    local inRaid = IsInRaid and IsInRaid()
    for i = 1, n do
        local unit = inRaid and ("raid" .. i) or (i == n and "player" or ("party" .. i))
        local uName = ns.UnitFullName(unit):lower()
        if uName == target or (uName:match("^(%S+)") or uName) == firstOnly then
            return UnitIsConnected(unit) == false
        end
    end
    return false
end

-- Picks the first eligible, online DE raider in priority order not in triedSet.
function MasterLoot.PickNextDETarget(slot, triedSet)
    local list = ns.Store.DERaiders(ns.Store.Setup())
    for _, name in ipairs(list) do
        local key = ns.ShortName(name):lower()
        if key ~= "" and not (triedSet and triedSet[key]) and not isPlayerOfflineInGroup(name) then
            local ci = findMLCandidateIndex(slot, name)
            if ci then
                return ns.ShortName(name), ci
            end
        end
    end
    return nil, nil
end

local function recordManualDE(info, bossName, target)
    local when = ns.Now()
    local g = ns.Store.Guild()
    if g then
        local entry = {
            id = ns.Store.MakeEntryID(when, info.itemID, target),
            time = when,
            itemID = info.itemID,
            itemLink = info.link,
            itemName = info.name,
            itemQuality = info.quality or 4,
            winner = target,
            winnerClass = MasterLoot.ClassForName(target) or "PRIEST",
            response = "Disenchant",
            responseColor = "a87ffb",
            boss = bossName,
            ml = ns.Sync.SelfName(),
        }
        if ns.Store.AddHistoryEntry(g, entry) then
            ns.Sync.BroadcastHistoryEntry(g.history[entry.id])
        end
    end
    return when
end

local function announceAwardText(itemLink, winner, reason)
    local setup = ns.Store.Setup()
    if setup.announceAwards == false then
        return
    end
    local text = string.format("[Dancouncil] Awarded %s to %s (%s)", itemLink, winner, reason)
    if ns.Debug and ns.Debug.IsActive() then
        ns.Print("|cff9ad1ff[Raid Preview]|r " .. text)
        return
    end
    if SendChatMessage then
        if IsInRaid and IsInRaid() then
            SendChatMessage(text, "RAID")
        elseif IsInGroup and IsInGroup() then
            SendChatMessage(text, "PARTY")
        end
    end
end

local function finalizePendingDE(slot)
    local p = pendingDE[slot]
    if not p then
        return
    end
    pendingDE[slot] = nil
    local target = p.current
    if p.mode == "auto" then
        ns.Print("Auto-DE: sent " .. (p.item.link or p.item.name) .. " to " .. target .. ".")
        ns.Refresh()
        return
    end
    local when = recordManualDE(p.item, p.bossName, target)
    if p.sessionIdx and ns.Session.active then
        ns.Session.MarkAwarded(p.sessionIdx, target, "Disenchant", when)
        ns.Sync.BroadcastAward(ns.Session.active.id, p.sessionIdx, target, "Disenchant", when)
        announceAwardText(p.item.link or p.item.name, target, "Disenchant")
    end
    ns.Refresh()
end

local attemptDETransfer

local function retryNextDE(slot, reason)
    local p = pendingDE[slot]
    if not p then
        return
    end
    local prev = p.current
    local nextTarget, nextCi = MasterLoot.PickNextDETarget(slot, p.tried)
    if nextTarget and nextCi then
        ns.Print(string.format("DE failed for %s (%s) — trying next in queue: %s.", prev, reason or "unavailable", nextTarget))
        attemptDETransfer(slot, p, nextTarget, nextCi)
    else
        pendingDE[slot] = nil
        ns.Print("DE queue exhausted for " .. (p.item.link or p.item.name) .. " (" .. (reason or "unavailable") .. ") — loot manually.")
        ns.Refresh()
    end
end

attemptDETransfer = function(slot, p, target, ci)
    deToken = deToken + 1
    local myToken = deToken
    p.current = target
    p.tried[target:lower()] = true
    p.token = myToken
    pendingDE[slot] = p

    GiveMasterLoot(slot, ci)

    -- Verify after a brief tick in case the transfer failed without UI_ERROR_MESSAGE
    -- or succeeded without LOOT_SLOT_CLEARED.
    if C_Timer and C_Timer.After then
        C_Timer.After(0.5, function()
            local cur = pendingDE[slot]
            if not cur or cur.token ~= myToken then
                return
            end
            local stillLink = MasterLoot.lootOpen and GetLootSlotLink and GetLootSlotLink(slot)
            local stillID = stillLink and ns.ItemIDFromLink(stillLink)
            if stillID and stillID == cur.item.itemID then
                retryNextDE(slot, "bags full or out of range")
            else
                finalizePendingDE(slot)
            end
        end)
    end
end

function MasterLoot.OnLootSlotCleared(slot)
    if slot and pendingDE[slot] then
        finalizePendingDE(slot)
    end
end

function MasterLoot.OnUIErrorMessage(msg)
    if not next(pendingDE) then
        return
    end
    local text = tostring(msg or "")
    for slot in pairs(pendingDE) do
        retryNextDE(slot, text ~= "" and text or "failed")
        return
    end
end

-- Auto-sends drops at or below the configured DE quality threshold through the
-- DE priority queue on corpse open.
local function tryAutoDE(info, bossName)
    -- Keep mounts available for the raid even with epic auto-DE enabled.
    if info.typeID == MISC_TYPE and info.subTypeID == MOUNT_SUBTYPE then
        return false
    end
    local setup = ns.Store.Setup()
    local maxQual = tonumber(setup.autoDeQuality) or 0
    if maxQual <= 0 or info.quality > maxQual then
        return false
    end
    if not GiveMasterLoot then
        return false
    end
    local target, ci = MasterLoot.PickNextDETarget(info.lootSlot, nil)
    if not (target and ci) then
        return false
    end
    local p = {
        item = info,
        bossName = bossName,
        mode = "auto",
        tried = {},
    }
    attemptDETransfer(info.lootSlot, p, target, ci)
    return true
end

local function isItemSlot(slot)
    if LootSlotHasItem then return LootSlotHasItem(slot) end
    if not GetLootSlotType then return true end
    local itemType = Enum and Enum.LootSlotType and Enum.LootSlotType.Item
    return GetLootSlotType(slot) == (itemType or LOOT_SLOT_ITEM or LEGACY_ITEM_SLOT)
end

-- LOOT_READY can precede both the slot links and the item cache. Finish
-- collecting the window before issuing any irreversible auto-DE transfers.
local function readDrops()
    local num = GetNumLootItems and GetNumLootItems() or 0
    local threshold = GetLootThreshold and GetLootThreshold() or DEFAULT_THRESHOLD
    local drops = {}
    local pending = num == 0
    for slot = 1, num do
        if isItemSlot(slot) then
            local link = GetLootSlotLink and GetLootSlotLink(slot)
            local info = link and readItemInfo(link)
            if not info then
                pending = true
            elseif info.quality >= threshold and not SKIP_ITEM_TYPES[info.typeID] then
                info.link = link
                info.lootSlot = slot
                drops[#drops + 1] = info
            end
        end
    end
    return drops, pending
end

local function announceLoot(items)
    if ns.Store.Setup().announceAwards == false then return false end
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    if not send then return false end
    for _, line in ipairs(ns.Session.LootChatLines(items)) do
        if not pcall(send, line, "RAID") then
            ns.Print("Could not post loot links in raid chat.")
            return false
        end
    end
    return true
end

local function announceCorpseLoot(boss, drops)
    if lastLinkedLoot and lastLinkedLoot.boss == boss
        and ns.Session.DropsAlreadyLinked(lastLinkedLoot.drops, drops) then
        return
    end
    if announceLoot(drops) then
        lastLinkedLoot = { boss = boss, drops = drops }
    end
end

local function processDrops(items, scan)
    if #items == 0 then return end
    scan.stage = "boss label"
    local bossName = currentBossName()
    scan.stage = "auto-DE"
    local drops = {}
    for _, info in ipairs(items) do
        if not tryAutoDE(info, bossName) then
            drops[#drops + 1] = info
        end
    end
    if #items > #drops then ns.Refresh() end
    if #drops == 0 then return end
    if rebindActiveSessionSlots(drops) then
        scan.stage = "active session"
        ns.Refresh()
        return
    end
    announceCorpseLoot(bossName, drops)
    scan.stage = "opening prompt"
    scan.stage = ns.PromptWindow.ShowMLPrompt(bossName, drops, false)
end

local function scanLoot(scan, retries)
    if scan ~= lootScan then return end
    MasterLoot.lootOpen = MasterLoot.CanStartCouncil(false)
    if not MasterLoot.lootOpen then return end
    local drops, pending = readDrops()
    scan.eligible = #drops
    scan.pending = pending
    if pending and retries > 0 and C_Timer and C_Timer.After then
        C_Timer.After(LOOT_RETRY_DELAY, function() scanLoot(scan, retries - 1) end)
        return
    end
    scan.complete = true
    processDrops(drops, scan)
end

function MasterLoot.LootStatus()
    local method, partyID, raidID = MasterLoot.GetLootMethod()
    local prompt = ns.PromptWindow.MLFrame()
    local status = "closed"
    if lootScan then
        status = "not eligible"
        if lootScan.eligible then
            status = string.format("%d eligible, pending=%s", lootScan.eligible, tostring(lootScan.pending))
            if lootScan.stage then status = status .. ", " .. lootScan.stage end
        end
    end
    return string.format("raid=%s, method=%s, partyID=%s, raidID=%s, ML=%s, debug=%s, loot=%s, prompt=%s",
        tostring(IsInRaid()), tostring(method), tostring(partyID), tostring(raidID),
        tostring(isRaidMasterLooter()), tostring(ns.Debug.IsActive()), status, tostring(prompt and prompt:IsShown() or false))
end

function MasterLoot.OnLootReady()
    lootScan = {}
    scanLoot(lootScan, LOOT_RETRIES)
end

function MasterLoot.OnLootOpened()
    -- Both events can fire for one loot window. Don't repeat its prompt or DE.
    if lootScan and lootScan.complete then return end
    MasterLoot.OnLootReady()
end

function MasterLoot.OnLootClosed()
    lootScan = nil
    MasterLoot.lootOpen = false
    pendingDE = {}
end

function MasterLoot.OnEncounterEnd(encounterName)
    lastLinkedLoot = nil
    encounterName = readable(encounterName)
    if type(encounterName) == "string" and encounterName ~= "" then
        MasterLoot.lastBoss = encounterName
    end
end

-- Session lifecycle ---------------------------------------------------------

local function processLocalRaiderItems()
    local s = ns.Session.active
    if not s then
        return
    end
    local me = ns.Sync.SelfName()
    local myClass = ns.UnitClassToken("player") or "WARRIOR"
    local autoPassEnabled = (ns.db and ns.db.settings and ns.db.settings.autoPass == true)

    for _, item in ipairs(s.items) do
        if not item.awardedTo and not item.responses[me] then
            if ns.AutoPass.ShouldPass(item, myClass, autoPassEnabled) then
                MasterLoot.SubmitResponse(item.idx, ns.Store.PASS_ID, "", true)
            end
        end
    end

    local pending = ns.Session.PendingItemsForPlayer(me)
    if #pending > 0 and ns.PromptWindow then
        ns.PromptWindow.ShowRaiderPopup()
    end
end

function MasterLoot.StartSession(boss, items, isMock)
    -- Group membership or the assigned ML can change while the prompt is open.
    if not MasterLoot.CanStartCouncil(isMock) or not items or #items == 0 then
        return nil
    end
    local setup = ns.Store.Setup()
    local session = ns.Session.Start({
        ml = ns.Sync.SelfName(),
        boss = boss or currentBossName(),
        blindVoting = setup.blindVoting == true,
        timeout = tonumber(setup.timeout) or 0,
        responses = setup.responses,
        items = items,
        roster = MasterLoot.ReadGroupRoster(isMock),
        isMock = isMock == true,
    })
    if not isMock then
        ns.Sync.BroadcastSessionStart(session)
        -- Only /dc add has no corpse scan. Wait for confirmation in that case.
        if not session.items[1].lootSlot then announceLoot(session.items) end
    end
    processLocalRaiderItems()
    if ns.CouncilWindow and MasterLoot.IsPlayerCouncil() then
        ns.CouncilWindow.Show()
    end
    if isMock and ns.Debug then
        ns.Debug.SimulateResponsesAndVotes(session.id)
    end
    ns.Refresh()
    return session
end

function MasterLoot.OnRemoteSessionStart(st)
    -- Raiders respond to their ML even though they cannot start a council.
    if not st.isMock and not raidUsesMasterLoot(MasterLoot.GetLootMethod()) then return end
    st.roster = st.roster or MasterLoot.ReadGroupRoster()
    ns.Session.Start(st)
    local myClass = ns.UnitClassToken("player") or "WARRIOR"
    ns.Sync.BroadcastPresence(st.id, myClass)
    processLocalRaiderItems()
    if ns.CouncilWindow and MasterLoot.IsPlayerCouncil() then
        ns.CouncilWindow.Show()
    end
    ns.Refresh()
end

-- Manual /dc add <itemLink|itemID>
function MasterLoot.AddManualItem(arg)
    local id, link = ns.ParseManualItem(arg)
    if not id then
        ns.Print("Type /dc add followed by a space, then Shift-click an item or enter its ID.")
        return false
    end
    local isMock = ns.Debug.IsActive() or not IsInGroup()
    if not MasterLoot.CanStartCouncil(isMock) then
        ns.Print("Only the assigned raid Master Looter can start a live council. Use /dc add while solo to preview.")
        return false
    end
    local info = readItemInfo(link or id)
    if not info and link then info = readItemInfo(id) end
    if not info then
        info = { itemID = id, name = "Item " .. id, link = "item:" .. id, quality = 4 }
    end
    if link then
        info.link = link
        info.name = ns.ItemNameFromLink(link)
    end
    local title = isMock and "Solo preview" or currentBossName()
    ns.PromptWindow.ShowMLPrompt(title, { info }, isMock)
    return true
end

function MasterLoot.SubmitResponse(idx, responseId, note, autoPassed)
    local s = ns.Session.active
    local item = s and s.items[idx]
    if not item then
        return false
    end
    local me = ns.Sync.SelfName()
    local myClass = ns.UnitClassToken("player") or "WARRIOR"
    local g1, g1i, g2, g2i = MasterLoot.ReadEquippedGear(item.equipLoc)
    local payload = {
        responseId = responseId,
        note = note or "",
        autoPassed = autoPassed == true,
        gear1 = g1,
        gear1Ilvl = g1i,
        gear2 = g2,
        gear2Ilvl = g2i,
        class = myClass,
    }
    ns.Session.RecordResponse(idx, me, payload)
    ns.Sync.BroadcastResponse(s.id, idx, payload)
    ns.Refresh()
    return true
end

function MasterLoot.ToggleVote(idx, candidate)
    local s = ns.Session.active
    if not s or not MasterLoot.IsPlayerCouncil() then
        return nil
    end
    local chosen = ns.Session.ToggleVote(idx, ns.Sync.SelfName(), candidate)
    ns.Sync.BroadcastVote(s.id, idx, chosen or "")
    ns.Refresh()
    return chosen
end

local function announceRoll(text)
    local setup = ns.Store.Setup()
    if ns.Debug and ns.Debug.IsActive() then
        ns.Print("|cff9ad1ff[Raid Preview]|r " .. text)
    elseif setup.announceAwards ~= false and SendChatMessage then
        if IsInRaid and IsInRaid() then
            SendChatMessage(text, "RAID")
        elseif IsInGroup and IsInGroup() then
            SendChatMessage(text, "PARTY")
        end
    else
        ns.Print(text)
    end
end

-- Casino Royale ------------------------------------------------------------

-- Keep the reveal timer independent of the window so closing it cannot
-- suppress the announcement. Remote clients never announce to the group.
function MasterLoot.ShowSpin(idx, spin, localDraw)
    local s = ns.Session.active
    local item = s.items[idx]
    s.spinning = spin
    -- Account for the throttled packet queue on a full raid.
    local elapsed = math.min(spin.duration, math.max(0, ns.Now() - spin.startedAt))
    ns.RouletteWindow.Show(item, spin, elapsed)
    ns.Refresh()
    C_Timer.After(spin.duration - elapsed, function()
        if ns.Session.active ~= s or s.spinning ~= spin then return end
        s.spinning = nil
        if item.awardedTo then return end
        spin.revealed = true
        local text = string.format("[Dancouncil] Casino Royale: %s wins %s (ticket %d of %d)!",
            spin.winner, item.link or item.name, spin.ticket, #spin.names)
        if localDraw and MasterLoot.IsMasterLooter() then
            announceRoll(text)
        elseif not localDraw and ns.Store.Setup().announceAwards == false then
            ns.Print(text)
        end
        ns.Refresh()
    end)
end

-- When the corpse is open, use the same loot eligibility as manual Award.
local function canReceive(item, name)
    if ns.Session.active.isMock or not MasterLoot.lootOpen or not item.lootSlot or not GetMasterLootCandidate then
        return true
    end
    return findMLCandidateIndex(item.lootSlot, name) ~= nil
end

-- Bind the click to the revealed draw, even if the ML switches item tabs.
function MasterLoot.CanAwardSpin(item, spin)
    local s = ns.Session.active
    return s and item and spin and spin.revealed and s.items[item.idx] == item
        and item.spin == spin and not item.awardedTo and s.ml == ns.Sync.SelfName()
        and MasterLoot.IsMasterLooter()
end

function MasterLoot.AwardSpin(item, spin)
    if not MasterLoot.CanAwardSpin(item, spin) then return false end
    local slot = item.lootSlot
    if slot and not ns.Session.active.isMock then
        local link = MasterLoot.lootOpen and GetLootSlotLink and GetLootSlotLink(slot)
        if ns.ItemIDFromLink(link) ~= item.itemID then
            ns.Print("Reopen the original loot window before awarding this drop.")
            return false
        end
    end
    return MasterLoot.AwardItem(item.idx, spin.winner, SPIN_REASON)
end

function MasterLoot.RouletteRows(idx)
    local item = ns.Session.GetItem(idx)
    local rows = {}
    for _, row in ipairs(ns.Session.RouletteRows(idx)) do
        if canReceive(item, row.name) then
            rows[#rows + 1] = row
        end
    end
    return rows
end

function MasterLoot.Spin(idx, chosen)
    local s = ns.Session.active
    if not s or not MasterLoot.IsMasterLooter() or s.ml ~= ns.Sync.SelfName() then return end
    if s.spinning then
        ns.Print("Wait for the current spin to finish.")
        return
    end
    local item = s.items[idx]
    if not item or item.awardedTo then return end
    for _, name in ipairs(chosen) do
        if not canReceive(item, name) then
            ns.Print(name .. " cannot receive this drop. Review the list again.")
            return
        end
    end
    local spin = ns.Session.Spin(idx, chosen)
    if not spin then
        ns.Print("Check the raid list again and select at least two eligible players.")
        return
    end
    ns.Sync.BroadcastSpin(s.id, idx, spin)
    MasterLoot.ShowSpin(idx, spin, true)
    return spin
end

-- Simulates a 1-100 tiebreaker roll for chosen candidates (or smart default),
-- syncs results to council, and optionally announces the roll in Raid chat.
function MasterLoot.SimulateRoll(idx, candidates)
    local s = ns.Session.active
    local item = s and s.items[idx]
    if not item or not MasterLoot.IsMasterLooter() then
        return nil
    end
    local results, winnerOrErr = ns.Session.SimulateRoll(idx, nil, candidates)
    if not results then
        ns.Print(winnerOrErr or "Cannot roll.")
        return nil
    end
    ns.Sync.BroadcastRolls(s.id, idx, item.rolls)

    local parts = {}
    for _, r in ipairs(results) do
        parts[#parts + 1] = r.name .. " (" .. r.roll .. ")"
    end
    local text = string.format("[Dancouncil] Roll for %s: %s -> %s wins!",
        item.link or item.name, table.concat(parts, ", "), winnerOrErr)

    announceRoll(text)
    ns.Refresh()
    return results, winnerOrErr
end

-- Raid-wide tiebreaker poll + audio cue -------------------------------------

local POLL_SOUND_PATHS = {
    "Interface\\AddOns\\Dancouncil\\Media\\poll.mp3",
    "Interface\\AddOns\\Dancouncil\\Media\\poll.ogg",
}

function MasterLoot.PlayPollSound()
    if ns.db and ns.db.settings and ns.db.settings.pollSound == false then
        return false
    end
    if PlaySoundFile then
        for _, path in ipairs(POLL_SOUND_PATHS) do
            local ok, willPlay = pcall(PlaySoundFile, path, "Master")
            if ok and willPlay then
                return true
            end
        end
    end
    if PlaySound and SOUNDKIT and SOUNDKIT.READY_CHECK then
        pcall(PlaySound, SOUNDKIT.READY_CHECK, "Master")
        return true
    end
    return false
end

function MasterLoot.OnPollStarted(idx)
    MasterLoot.PlayPollSound()
    if ns.PromptWindow and ns.PromptWindow.ShowPollPopup then
        ns.PromptWindow.ShowPollPopup(idx)
    end
    ns.Refresh()
end

function MasterLoot.StartPoll(idx, candidates, duration)
    local s = ns.Session.active
    local item = s and s.items[idx]
    if not item or not MasterLoot.IsMasterLooter() then
        return nil
    end
    local poll, err = ns.Session.StartPoll(idx, candidates, duration or 30)
    if not poll then
        ns.Print(err or "Cannot start raid poll.")
        return nil
    end
    ns.Sync.BroadcastPollStart(s.id, idx, poll.duration, poll.candidates)
    MasterLoot.OnPollStarted(idx)

    if s.isMock and ns.Debug and ns.Debug.SimulatePollVotes then
        ns.Debug.SimulatePollVotes(s.id, idx)
    end
    return poll
end

function MasterLoot.CastPollVote(idx, candidate)
    local s = ns.Session.active
    if not s then
        return false
    end
    if ns.Session.CastPollVote(idx, ns.Sync.SelfName(), candidate) then
        ns.Sync.BroadcastPollVote(s.id, idx, candidate)
        ns.Refresh()
        return true
    end
    return false
end

function MasterLoot.ClosePoll(idx)
    local s = ns.Session.active
    if not s or not MasterLoot.IsMasterLooter() then
        return false
    end
    if ns.Session.ClosePoll(idx) then
        ns.Sync.BroadcastPollEnd(s.id, idx)
        ns.Refresh()
        return true
    end
    return false
end

-- ML right-click candidate actions: ask to re-choose & override response ----

function MasterLoot.OnRerollRequested(idx)
    local item = ns.Session.GetItem(idx)
    if item then
        ns.Print("Master Looter asked you to re-choose for " .. (item.link or item.name) .. ".")
    end
    if ns.PromptWindow and ns.PromptWindow.ShowRaiderPopup then
        ns.PromptWindow.ShowRaiderPopup()
    end
    ns.Refresh()
end

function MasterLoot.RequestReroll(idx, target)
    local s = ns.Session.active
    local item = s and s.items[idx]
    if not (item and not item.awardedTo and MasterLoot.IsMasterLooter()) then
        return false
    end
    local clean = ns.ShortName(target or "")
    if clean == "" then
        return false
    end
    ns.Session.ClearResponse(idx, clean)
    ns.Sync.BroadcastReroll(s.id, idx, clean)
    if ns.Sync.IsMe(clean) then
        MasterLoot.OnRerollRequested(idx)
    else
        ns.Print("Asked " .. clean .. " to re-choose for " .. (item.link or item.name) .. ".")
        ns.Refresh()
    end
    return true
end

function MasterLoot.OverrideResponse(idx, target, responseId)
    local s = ns.Session.active
    local item = s and s.items[idx]
    if not (item and not item.awardedTo and MasterLoot.IsMasterLooter()) then
        return false
    end
    local clean = ns.ShortName(target or "")
    if clean == "" then
        return false
    end
    local prev = item.responses[clean]
    local rosterEntry = s.roster[clean]
    ns.Session.RecordResponse(idx, clean, {
        responseId = responseId,
        note = prev and prev.note or "",
        gear1 = prev and prev.gear1,
        gear1Ilvl = prev and prev.gear1Ilvl or 0,
        gear2 = prev and prev.gear2,
        gear2Ilvl = prev and prev.gear2Ilvl or 0,
        autoPassed = false,
        class = rosterEntry and rosterEntry.class or MasterLoot.ClassForName(clean),
    })
    ns.Sync.BroadcastOverrideResponse(s.id, idx, clean, responseId)
    ns.Refresh()
    return true
end

-- Direct GiveMasterLoot + History write + optional Raid announcement --------

function MasterLoot.AwardItem(idx, winner, reasonOverride)
    local s = ns.Session.active
    local item = s and s.items[idx]
    if not item or item.awardedTo or not MasterLoot.IsMasterLooter() then
        return false
    end

    local setup = ns.Store.Setup()
    local isDE = (reasonOverride == "Disenchant")
    local isBank = (reasonOverride == "Bank")
    local deList = ns.Store.DERaiders(setup)

    -- Live corpse DE with a configured DE queue: run through the fallback queue
    -- so bags-full / offline / out-of-range automatically retries the next DE raider.
    if isDE and #deList > 0 and not s.isMock and MasterLoot.lootOpen and item.lootSlot and GiveMasterLoot then
        local target, ci = MasterLoot.PickNextDETarget(item.lootSlot, nil)
        if target and ci then
            local p = {
                item = item,
                bossName = s.boss,
                sessionIdx = idx,
                mode = "manual",
                tried = {},
            }
            attemptDETransfer(item.lootSlot, p, target, ci)
            return true
        end
    end

    local cleanWinner = ns.ShortName(winner or "")
    if isDE and #deList > 0 then
        cleanWinner = deList[1]
    end
    if cleanWinner == "" then
        return false
    end

    local resp = item.responses[cleanWinner]
    local reasonLabel = reasonOverride or (resp and resp.label) or "Awarded"
    local reasonDef = ns.Store.FindResponse(s.responses, reasonOverride) or (resp and { color = resp.color })
    local reasonColor = reasonDef and reasonDef.color or "f0b946"

    local handedOut = false
    if not s.isMock and MasterLoot.lootOpen and item.lootSlot and GiveMasterLoot then
        local lootTarget = (isDE or isBank) and ns.Sync.SelfName() or cleanWinner
        local ci = findMLCandidateIndex(item.lootSlot, lootTarget)
        if ci then
            GiveMasterLoot(item.lootSlot, ci)
            handedOut = true
        end
    end

    -- A live winner may have gone offline since the ball landed. Keep the
    -- result open for a retry instead of recording a manual transfer.
    if reasonOverride == SPIN_REASON and item.lootSlot and not s.isMock and not handedOut then
        ns.Print(cleanWinner .. " cannot receive this drop right now.")
        return false
    end
    local when = ns.Now()
    ns.Session.MarkAwarded(idx, cleanWinner, reasonLabel, when)
    -- Standalone previews leave no saved history, even locally.
    if s.isMock and not ns.Debug.IsActive() then
        ns.Refresh()
        return true
    end
    ns.Sync.BroadcastAward(s.id, idx, cleanWinner, reasonLabel, when)

    local rosterEntry = s.roster[cleanWinner]
    local g = ns.Store.Guild()
    if g then
        local entry = {
            id = ns.Store.MakeEntryID(when, item.itemID, cleanWinner),
            time = when,
            itemID = item.itemID,
            itemLink = item.link,
            itemName = item.name,
            itemQuality = item.quality or 4,
            winner = cleanWinner,
            winnerClass = (rosterEntry and rosterEntry.class) or MasterLoot.ClassForName(cleanWinner) or "PRIEST",
            response = reasonLabel,
            responseColor = reasonColor,
            boss = s.boss,
            note = resp and resp.note or "",
            ml = s.ml,
            mock = s.isMock,
        }
        if ns.Store.AddHistoryEntry(g, entry) and not s.isMock then
            ns.Sync.BroadcastHistoryEntry(g.history[entry.id])
        end
    end

    announceAwardText(item.link or item.name, cleanWinner, reasonLabel)
    if not handedOut and not s.isMock then
        ns.Print("Recorded award for " .. (item.link or item.name) .. " -> " .. cleanWinner .. ". Loot or trade it manually.")
    end

    ns.Refresh()
    return true
end

function MasterLoot.EndSession()
    local s = ns.Session.active
    if not s then
        return
    end
    local sid = s.id
    ns.Session.End()
    if not s.isMock then ns.Sync.BroadcastSessionEnd(sid) end
    if ns.PromptWindow then
        ns.PromptWindow.HideAll()
    end
    ns.Refresh()
end
