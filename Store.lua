local _, ns = ...

-- SavedVariables v2 store, guild setup schema, council & editor permissions,
-- bounded loot history with tombstones, and CSV export. Pure Lua (no UI).
local Store = {}
ns.Store = Store

Store.SCHEMA_VERSION = 2
Store.LOCAL_GUILD = "__local__"
Store.PASS_ID = "pass"
Store.PASS_LABEL = "Pass"
Store.PASS_COLOR = "737882"

-- Built-in ML-only award reasons (never shown on the raider popup).
Store.SPECIAL_REASONS = {
    { id = "disenchant", label = "Disenchant", color = "a87ffb" },
    { id = "bank", label = "Bank", color = "5ec8f2" },
}

-- Color palette cycled in Settings when picking a response color.
Store.COLOR_SWATCHES = {
    { name = "Emerald", hex = "3ddc7a" },
    { name = "Sky", hex = "4ea8f5" },
    { name = "Amber", hex = "f2c14e" },
    { name = "Violet", hex = "a87ffb" },
    { name = "Coral", hex = "f26d5b" },
    { name = "Teal", hex = "38c9b8" },
    { name = "Rose", hex = "f078b8" },
    { name = "Silver", hex = "a4aab5" },
}

local function defaultResponses()
    return {
        { id = "bis", label = "BiS", color = "3ddc7a" },
        { id = "upgrade", label = "Upgrade", color = "4ea8f5" },
        { id = "minor", label = "Minor", color = "f2c14e" },
        { id = "offspec", label = "Offspec", color = "a87ffb" },
    }
end

function Store.DefaultSetup()
    local setup = {
        stamp = 0,
        hash = "",
        author = "",
        councilRank = 1, -- 0 = GM only, 1 = GM + Rank 1, -1 = named only
        councilMembers = {},
        responses = defaultResponses(),
        blindVoting = false,
        announceAwards = true,
        timeout = 60,       -- seconds (0 = no timeout)
        deRaiders = {},     -- ordered priority queue of disenchant raiders
        autoDeQuality = 0,  -- 0 = off, 2 = Uncommon & below, 3 = Rare & below, 4 = Epic & below
    }
    setup.hash = Store.HashSetup(setup)
    return setup
end

local function defaultSettings()
    return {
        autoPass = false,
        inviteKeyword = "",
        pollSound = true,
        gnomeMode = false,
        minimap = { hide = false },
        debugMode = false,
        debugRole = "ml", -- "ml" | "council" | "raider"
        debugLog = false,
        winPos = nil,
        histPos = nil,
        popupPos = nil,
    }
end

local function newGuildBucket()
    return {
        setup = Store.DefaultSetup(),
        history = {},
        tombstones = {},
    }
end

-- Ensures db has the clean v2 shape (wipes legacy v1 SavedVariables cleanly).
function Store.Init(saved)
    local db = (type(saved) == "table" and saved.version == Store.SCHEMA_VERSION) and saved or {}
    db.version = Store.SCHEMA_VERSION

    local defaults = defaultSettings()
    if type(db.settings) ~= "table" then
        db.settings = defaults
    else
        for k, v in pairs(defaults) do
            if db.settings[k] == nil then
                db.settings[k] = ns.DeepCopy(v)
            end
        end
    end
    if type(db.settings.minimap) ~= "table" then
        db.settings.minimap = { hide = false }
    end
    if type(db.guilds) ~= "table" then
        db.guilds = {}
    end
    if type(db.selfNames) ~= "table" then
        db.selfNames = {}
    end
    if type(db.classCache) ~= "table" then
        db.classCache = {}
    end

    ns.db = db
    return db
end

-- Active guild key; falls back to an isolated local bucket when unguilded so
-- setup & Debug Mode always work cleanly even outside a guild.
function Store.ActiveGuildKey()
    local inGuild = IsInGuild and IsInGuild()
    local gName = inGuild and GetGuildInfo and GetGuildInfo("player")
    if type(gName) == "string" and gName ~= "" then
        return gName
    end
    return Store.LOCAL_GUILD
end

function Store.Guild(guildKey)
    if not ns.db then
        Store.Init()
    end
    local key = guildKey or Store.ActiveGuildKey()
    if not key then
        return nil
    end
    local g = ns.db.guilds[key]
    if type(g) ~= "table" then
        g = newGuildBucket()
        ns.db.guilds[key] = g
    end
    if type(g.setup) ~= "table" then
        g.setup = Store.DefaultSetup()
    end
    if type(g.history) ~= "table" then
        g.history = {}
    end
    if type(g.tombstones) ~= "table" then
        g.tombstones = {}
    end
    return g
end

function Store.Setup(guildKey)
    local g = Store.Guild(guildKey)
    if g then
        return g.setup
    end
    return Store.DefaultSetup()
end

-- Setup normalization & hashing ---------------------------------------------

local function normalizeMembers(list)
    local seen, out = {}, {}
    for _, raw in ipairs(list or {}) do
        local name = ns.ShortName(raw)
        local key = name:lower()
        if name ~= "" and not seen[key] then
            seen[key] = true
            out[#out + 1] = name
        end
    end
    table.sort(out, function(a, b) return a:lower() < b:lower() end)
    return out
end

-- Preserves insertion order (priority queue) while deduplicating case-insensitively.
local function normalizeOrderedMembers(list, legacySingle)
    local seen, out = {}, {}
    local function push(raw)
        local name = ns.ShortName(raw)
        local key = name:lower()
        if name ~= "" and not seen[key] then
            seen[key] = true
            out[#out + 1] = name
        end
    end
    for _, raw in ipairs(list or {}) do
        push(raw)
    end
    if #out == 0 and type(legacySingle) == "string" and legacySingle ~= "" then
        push(legacySingle)
    end
    return out
end

local function slugFromLabel(label, fallbackIdx)
    local slug = tostring(label or ""):lower():gsub("[^a-z0-9]+", "")
    if slug == "" or slug == Store.PASS_ID then
        return "opt" .. tostring(fallbackIdx)
    end
    return slug:sub(1, 16)
end

local function normalizeResponses(list)
    local seen, out = { [Store.PASS_ID] = true }, {}
    for i, r in ipairs(list or {}) do
        local label = ns.CleanField(r and r.label, 20)
        if label ~= "" then
            local id = ns.CleanField(r.id, 16):lower():gsub("[^a-z0-9_-]", "")
            if id == "" or seen[id] then
                id = slugFromLabel(label, i)
                local suffix = 2
                while seen[id] do
                    id = slugFromLabel(label, i) .. suffix
                    suffix = suffix + 1
                end
            end
            seen[id] = true
            out[#out + 1] = {
                id = id,
                label = label,
                color = ns.ColorToHex(r.color),
            }
        end
    end
    if #out == 0 then
        return defaultResponses()
    end
    return out
end

function Store.HashSetup(setup)
    local rank = tonumber(setup.councilRank)
    if rank == nil then
        rank = 1
    end
    local members = normalizeMembers(setup.councilMembers)
    local deRaiders = normalizeOrderedMembers(setup.deRaiders, setup.deRaider)
    local responses = normalizeResponses(setup.responses)
    local timeout = math.max(0, math.floor(tonumber(setup.timeout) or 0))
    local autoDeQuality = math.max(0, math.floor(tonumber(setup.autoDeQuality) or 0))
    local parts = {
        "r=" .. tostring(rank),
        "b=" .. (setup.blindVoting and "1" or "0"),
        "a=" .. (setup.announceAwards ~= false and "1" or "0"),
        "t=" .. tostring(timeout),
        "q=" .. tostring(autoDeQuality),
        "d=" .. table.concat(deRaiders, ";"),
        "m=" .. table.concat(members, ";"),
    }
    local rParts = {}
    for _, r in ipairs(responses) do
        rParts[#rParts + 1] = r.id .. "=" .. r.label .. "=" .. r.color
    end
    parts[#parts + 1] = "o=" .. table.concat(rParts, ";")
    return ns.Djb2(table.concat(parts, "|"))
end

function Store.NewerVersion(aStamp, aHash, bStamp, bHash)
    aStamp = tonumber(aStamp) or 0
    bStamp = tonumber(bStamp) or 0
    if aStamp ~= bStamp then
        return aStamp > bStamp
    end
    return tostring(aHash or "") > tostring(bHash or "")
end

-- Normalizes, stamps, and hashes a local edit before broadcasting to GUILD.
function Store.CommitSetup(setup, author, nowFn)
    local clock = nowFn or ns.Now
    setup.councilRank = tonumber(setup.councilRank)
    if setup.councilRank == nil then
        setup.councilRank = 1
    end
    setup.councilMembers = normalizeMembers(setup.councilMembers)
    setup.deRaiders = normalizeOrderedMembers(setup.deRaiders, setup.deRaider)
    setup.deRaider = nil
    setup.responses = normalizeResponses(setup.responses)
    setup.blindVoting = setup.blindVoting == true
    setup.announceAwards = setup.announceAwards ~= false
    setup.timeout = math.max(0, math.floor(tonumber(setup.timeout) or 0))
    setup.autoDeQuality = math.max(0, math.floor(tonumber(setup.autoDeQuality) or 0))
    setup.author = ns.ShortName(author or "")
    setup.hash = Store.HashSetup(setup)
    setup.stamp = math.max(clock(), (setup.stamp or 0) + 1)
    return setup
end

-- Merges a guild-synced setup if newer (or higher hash on tie). Returns true if applied.
function Store.ApplySyncedSetup(guildData, incoming)
    if not (guildData and type(incoming) == "table") then
        return false
    end
    local candidate = {
        stamp = tonumber(incoming.stamp) or 0,
        author = ns.ShortName(incoming.author or ""),
        councilRank = tonumber(incoming.councilRank) or 1,
        councilMembers = normalizeMembers(incoming.councilMembers),
        deRaiders = normalizeOrderedMembers(incoming.deRaiders, incoming.deRaider),
        responses = normalizeResponses(incoming.responses),
        blindVoting = incoming.blindVoting == true,
        announceAwards = incoming.announceAwards ~= false,
        timeout = math.max(0, math.floor(tonumber(incoming.timeout) or 0)),
        autoDeQuality = math.max(0, math.floor(tonumber(incoming.autoDeQuality) or 0)),
    }
    candidate.hash = Store.HashSetup(candidate)
    if incoming.hash and incoming.hash ~= "" and incoming.hash ~= candidate.hash then
        return false
    end
    local cur = guildData.setup
    if cur and cur.hash == candidate.hash and (cur.stamp or 0) >= candidate.stamp then
        return false
    end
    if cur and not Store.NewerVersion(candidate.stamp, candidate.hash, cur.stamp, cur.hash) then
        return false
    end
    guildData.setup = candidate
    return true
end

-- Council membership & editor permissions -----------------------------------

function Store.IsNamedCouncil(setup, name)
    local target = ns.ShortName(name):lower()
    if target == "" or not setup then
        return false
    end
    for _, member in ipairs(setup.councilMembers or {}) do
        if ns.ShortName(member):lower() == target then
            return true
        end
    end
    return false
end

function Store.IsDERaider(setup, name)
    local target = ns.ShortName(name):lower()
    if target == "" or not setup then
        return false
    end
    for _, member in ipairs(setup.deRaiders or {}) do
        if ns.ShortName(member):lower() == target then
            return true
        end
    end
    return false
end

function Store.DERaiders(setup)
    if not setup then
        return {}
    end
    if type(setup.deRaiders) == "table" and #setup.deRaiders > 0 then
        return setup.deRaiders
    end
    if type(setup.deRaider) == "string" and setup.deRaider ~= "" then
        setup.deRaiders = { ns.ShortName(setup.deRaider) }
        setup.deRaider = nil
        return setup.deRaiders
    end
    setup.deRaiders = {}
    return setup.deRaiders
end

-- Council member: listed by name, meets guild rank threshold, or is active ML.
function Store.IsCouncilMember(setup, name, guildRankIndex, mlName)
    local target = ns.ShortName(name):lower()
    if target == "" then
        return false
    end
    if mlName and ns.ShortName(mlName):lower() == target then
        return true
    end
    if setup and type(setup.councilRank) == "number" and setup.councilRank >= 0 then
        if type(guildRankIndex) == "number" and guildRankIndex >= 0 and guildRankIndex <= setup.councilRank then
            return true
        end
    end
    return Store.IsNamedCouncil(setup, name)
end

-- Authorized setup editors: strictly Guild Master (rank 0) and max rank - 1
-- (rank 1). Council members below rank 1 can vote but cannot alter guild setup.
function Store.CanEditSetup(guildRankIndex)
    return type(guildRankIndex) == "number" and guildRankIndex >= 0 and guildRankIndex <= 1
end

-- Lookups for response buttons ----------------------------------------------

function Store.FindResponse(responses, id)
    if id == Store.PASS_ID then
        return { id = Store.PASS_ID, label = Store.PASS_LABEL, color = Store.PASS_COLOR }
    end
    for _, r in ipairs(responses or {}) do
        if r.id == id then
            return r
        end
    end
    for _, r in ipairs(Store.SPECIAL_REASONS) do
        if r.id == id or r.label:lower() == tostring(id or ""):lower() then
            return r
        end
    end
    return nil
end

-- Infinite History & Tombstones ---------------------------------------------

function Store.MakeEntryID(when, itemID, winner)
    local base = string.format("%d-%d-%s", math.floor(when or 0), tonumber(itemID) or 0, ns.Djb2(tostring(winner or "") .. tostring(when or 0)):sub(1, 6))
    return base
end

-- Adds a history entry unless it was tombstoned. Returns true if newly stored.
function Store.AddHistoryEntry(guildData, entry)
    if not (guildData and type(entry) == "table") then
        return false
    end
    local id = ns.CleanField(entry.id, 40)
    if id == "" then
        id = Store.MakeEntryID(entry.time or ns.Now(), entry.itemID, entry.winner)
    end
    if guildData.tombstones[id] then
        return false
    end
    if guildData.history[id] then
        return false
    end
    guildData.history[id] = {
        id = id,
        time = tonumber(entry.time) or ns.Now(),
        itemID = tonumber(entry.itemID) or 0,
        itemLink = entry.itemLink,
        itemName = ns.CleanField(entry.itemName or ns.ItemNameFromLink(entry.itemLink), 60),
        itemQuality = tonumber(entry.itemQuality) or 4,
        winner = ns.ShortName(entry.winner or ""),
        winnerClass = ns.CleanField(entry.winnerClass or "PRIEST", 16),
        response = ns.CleanField(entry.response or "", 24),
        responseColor = ns.ColorToHex(entry.responseColor),
        boss = ns.CleanField(entry.boss or "", 40),
        note = ns.CleanField(entry.note or "", 60),
        ml = ns.ShortName(entry.ml or ""),
        mock = entry.mock == true or nil,
    }
    return true
end

-- Deletes an entry and records a tombstone so the deletion syncs across the guild.
function Store.DeleteHistoryEntry(guildData, id, stamp)
    if not (guildData and type(id) == "string" and id ~= "") then
        return false
    end
    local delStamp = tonumber(stamp) or ns.Now()
    local existing = guildData.tombstones[id]
    if existing and existing >= delStamp and not guildData.history[id] then
        return false
    end
    guildData.history[id] = nil
    guildData.tombstones[id] = delStamp
    return true
end

function Store.ClearMockHistory(guildData)
    if not guildData then
        return 0
    end
    local removed = 0
    for id, e in pairs(guildData.history) do
        if e.mock then
            guildData.history[id] = nil
            removed = removed + 1
        end
    end
    return removed
end

function Store.SortedHistory(guildData, query)
    local out = {}
    if not guildData then
        return out
    end
    local q = ns.Trim(query or ""):lower()
    for _, e in pairs(guildData.history) do
        local matched = (q == "")
            or (e.itemName and e.itemName:lower():find(q, 1, true))
            or (e.winner and e.winner:lower():find(q, 1, true))
            or (e.response and e.response:lower():find(q, 1, true))
            or (e.boss and e.boss:lower():find(q, 1, true))
        -- Older clients tagged automatic transfers in the note. Keep the
        -- shared sync state intact while excluding them from history and CSV.
        local autoDE = e.response == "Disenchant" and e.note == "Auto-DE"
        if matched and not autoDE then
            out[#out + 1] = e
        end
    end
    table.sort(out, function(a, b)
        if (a.time or 0) ~= (b.time or 0) then
            return (a.time or 0) > (b.time or 0)
        end
        return tostring(a.id) > tostring(b.id)
    end)
    return out
end

-- CSV export ----------------------------------------------------------------

local function csvCell(value)
    local s = tostring(value or "")
    if s:find('[,"\r\n]') then
        return '"' .. s:gsub('"', '""') .. '"'
    end
    return s
end

function Store.FormatDate(epoch)
    local t = tonumber(epoch) or 0
    if t <= 0 then
        return ""
    end
    if date then
        return date("%Y-%m-%d %H:%M", t)
    end
    return tostring(t)
end

function Store.ToCSV(entries)
    local lines = { "Date,Boss,Item,ItemID,Winner,Class,Response,Note,ML" }
    for _, e in ipairs(entries or {}) do
        lines[#lines + 1] = table.concat({
            csvCell(Store.FormatDate(e.time)),
            csvCell(e.boss),
            csvCell(e.itemName),
            csvCell(e.itemID),
            csvCell(e.winner),
            csvCell(e.winnerClass),
            csvCell(e.response),
            csvCell(e.note),
            csvCell(e.ml),
        }, ",")
    end
    return table.concat(lines, "\n")
end
