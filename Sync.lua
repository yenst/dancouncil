local _, ns = ...

-- Marketplace-style GUILD gossip sync (Setup + 16-bucket History/Tombstones)
-- and live RAID/PARTY session messaging over hidden addon messages.
--
-- Everything guild-scoped travels on GUILD (prefix "Dancouncil", version "2",
-- <= 250 bytes/line) so one send updates everyone online and offline members
-- converge automatically when they log in:
--
--   H:2:<setupHash>:<setupStamp>:<code6>:<histDigest64>  login hello
--   D:2:<setupHash>:<setupStamp>:<histDigest64>          periodic 15m digest
--   CQ:2:<wantHash>                                      request Guild Setup
--   CS:2:<stamp>:<hash>:<rank>:<blind>:<ann>:<author>    setup begin
--   CM:2:<hash>:<m1>;<m2>...                             setup council members
--   CR:2:<hash>:<id>=<label>=<hex>;...                   setup response options
--   CE:2:<hash>                                          setup end
--   HL:2:<to>:<bucket>:<more>:<id>=<state>,...           history bucket listing
--   HR:2:<id>,<id>,...                                   request history items
--   HE:2:<id>:<t>:<itemID>:<win>:<cls>:<resp>:<hex>:<boss>:<ml>:<name>:<note>
--   HT:2:<id>:<delStamp>                                 history tombstone
--
-- Live raid session messages travel on RAID/PARTY (or loopback in Debug Mode):
--   SS / SR / SI / SG  session open
--   SP                 raider addon presence
--   RP                 raider response
--   VT                 council vote
--   CR                 Casino Royale: session:item:serial:time:ticket:count:duration:index=name;...
--   TS                 table slam: session:spin serial[:x:y] in table units from centre
--   AW                 ML award
--   SX                 session end
local Sync = {}
ns.Sync = Sync

Sync.PREFIX = "Dancouncil"
Sync.VERSION = "2"
Sync.BUCKETS = 16

local MAX_LINE = 250
local MAX_TICKET_NAME = 64
local SEND_INTERVAL = 0.25
local RETRY_INTERVAL = 1.0
local MAX_RETRIES = 10
local DIGEST_INTERVAL = 900
local DIGEST_SKIP_WINDOW = 600
local JITTER_MAX = 4.0

Sync.code = string.format("%06x", math.random(0, 16777215))
Sync.selfName = nil
Sync.seenPeers = {}
Sync.lastSyncAt = 0

-- Injectable hooks for pure-Lua unit testing.
local customSender = nil
local customTimer = nil

function Sync.SetSender(fn)
    customSender = fn
end

function Sync.SetTimer(fn)
    customTimer = fn
end

local function scheduleAfter(delay, fn)
    if customTimer then
        customTimer(delay, fn)
    elseif C_Timer and C_Timer.After then
        C_Timer.After(delay, fn)
    else
        fn()
    end
end

-- Chunking & bucket digests -------------------------------------------------

function Sync.Chunk(lines, head, items, sep)
    local line, count = head, 0
    for _, item in ipairs(items or {}) do
        if count > 0 and #line + #sep + #item > MAX_LINE then
            lines[#lines + 1] = line
            line, count = head, 0
        end
        line = line .. (count > 0 and sep or "") .. item
        count = count + 1
    end
    if count > 0 then
        lines[#lines + 1] = line
    end
end

function Sync.BucketOf(id)
    return tonumber(ns.Djb2(tostring(id or "")):sub(-4), 16) % Sync.BUCKETS
end

-- Builds { [id] = { state = "1"|"0", stamp = n } } across history + tombstones.
function Sync.HistoryState(guildData)
    local state = {}
    if not guildData then
        return state
    end
    for id, e in pairs(guildData.history or {}) do
        state[id] = { state = "1", stamp = tonumber(e.time) or 0 }
    end
    for id, stamp in pairs(guildData.tombstones or {}) do
        state[id] = { state = "0", stamp = tonumber(stamp) or 0 }
    end
    return state
end

-- 64 hex digits: 16 buckets x 4 hex chars (matching Marketplace/Sync.lua).
function Sync.HistoryDigest(guildData)
    local state = Sync.HistoryState(guildData)
    local buckets = {}
    for b = 0, Sync.BUCKETS - 1 do
        buckets[b] = {}
    end
    for _, id in ipairs(ns.SortedKeys(state)) do
        local list = buckets[Sync.BucketOf(id)]
        list[#list + 1] = state[id].state .. "=" .. id
    end
    local out = {}
    for b = 0, Sync.BUCKETS - 1 do
        out[#out + 1] = (#buckets[b] > 0) and ns.Djb2(ns.Djb2(table.concat(buckets[b], ","))):sub(-4) or "0000"
    end
    return table.concat(out)
end

function Sync.DiffBuckets(a, b)
    local out = {}
    if type(a) ~= "string" or type(b) ~= "string" or #a ~= Sync.BUCKETS * 4 or #b ~= Sync.BUCKETS * 4 then
        return out
    end
    for i = 0, Sync.BUCKETS - 1 do
        local s, e = i * 4 + 1, i * 4 + 4
        if a:sub(s, e) ~= b:sub(s, e) then
            out[#out + 1] = i
        end
    end
    return out
end

-- Compares a peer's bucket listing against our state.
-- wanted = IDs peer has (or tombstoned) that we need;
-- offer  = IDs we have (or tombstoned) that peer lacks or still thinks are live.
function Sync.CompareBucket(peerList, myState, bucket)
    local wanted, offer = {}, {}
    for _, id in ipairs(ns.SortedKeys(peerList)) do
        local peerState = peerList[id]
        local mine = myState[id]
        if not mine then
            wanted[#wanted + 1] = id
        elseif mine.state ~= peerState then
            -- Tombstone ("0") always beats live ("1").
            if peerState == "0" then
                wanted[#wanted + 1] = id
            else
                offer[#offer + 1] = id
            end
        end
    end
    for _, id in ipairs(ns.SortedKeys(myState)) do
        if not peerList[id] and Sync.BucketOf(id) == bucket then
            offer[#offer + 1] = id
        end
    end
    return wanted, offer
end

-- Setup codec ---------------------------------------------------------------

function Sync.EncodeSetup(setup)
    local hash = ns.Store.HashSetup(setup)
    local stamp = math.floor(tonumber(setup.stamp) or 0)
    local rank = tonumber(setup.councilRank)
    if rank == nil then
        rank = 1
    end
    local lines = {
        string.format("CS:%s:%d:%s:%d:%d:%d:%d:%d:%s",
            Sync.VERSION, stamp, hash, rank,
            setup.blindVoting and 1 or 0,
            setup.announceAwards ~= false and 1 or 0,
            math.max(0, math.floor(tonumber(setup.timeout) or 0)),
            math.max(0, math.floor(tonumber(setup.autoDeQuality) or 0)),
            ns.CleanField(setup.author or "", 28)),
    }
    Sync.Chunk(lines, "CM:" .. Sync.VERSION .. ":" .. hash .. ":", setup.councilMembers or {}, ";")
    Sync.Chunk(lines, "CD:" .. Sync.VERSION .. ":" .. hash .. ":", ns.Store.DERaiders(setup), ";")
    local respParts = {}
    for _, r in ipairs(setup.responses or {}) do
        respParts[#respParts + 1] = r.id .. "=" .. ns.CleanField(r.label, 20) .. "=" .. ns.ColorToHex(r.color)
    end
    Sync.Chunk(lines, "CR:" .. Sync.VERSION .. ":" .. hash .. ":", respParts, ";")
    lines[#lines + 1] = "CE:" .. Sync.VERSION .. ":" .. hash
    return lines, hash
end

function Sync.NewSetupDecoder()
    local pending = nil
    local dec = {}
    function dec.Feed(line)
        local kind, ver, rest = line:match("^(C%u):(%d+):(.*)$")
        if ver ~= Sync.VERSION then
            return nil
        end
        if kind == "CS" then
            local stamp, hash, rank, blind, ann, timeout, deQual, author =
                rest:match("^(%d+):(%x+):(%-?%d+):([01]):([01]):(%d+):(%d+):(.*)$")
            if not hash then
                pending = nil
                return nil
            end
            pending = {
                stamp = tonumber(stamp),
                hash = hash,
                councilRank = tonumber(rank),
                blindVoting = (blind == "1"),
                announceAwards = (ann == "1"),
                timeout = tonumber(timeout) or 0,
                autoDeQuality = tonumber(deQual) or 0,
                author = author,
                councilMembers = {},
                deRaiders = {},
                responses = {},
            }
            return nil
        end
        if not pending then
            return nil
        end
        if kind == "CM" then
            local hash, list = rest:match("^(%x+):(.*)$")
            if hash == pending.hash then
                for name in list:gmatch("[^;]+") do
                    pending.councilMembers[#pending.councilMembers + 1] = name
                end
            end
        elseif kind == "CD" then
            local hash, list = rest:match("^(%x+):(.*)$")
            if hash == pending.hash then
                for name in list:gmatch("[^;]+") do
                    pending.deRaiders[#pending.deRaiders + 1] = name
                end
            end
        elseif kind == "CR" then
            local hash, list = rest:match("^(%x+):(.*)$")
            if hash == pending.hash then
                for id, label, hex in list:gmatch("([^;=]+)=([^;=]+)=([^;=]+)") do
                    pending.responses[#pending.responses + 1] = { id = id, label = label, color = hex }
                end
            end
        elseif kind == "CE" then
            local done = pending
            pending = nil
            if done and rest == done.hash and ns.Store.HashSetup(done) == done.hash then
                return done
            end
        end
        return nil
    end
    return dec
end

-- History entry & tombstone codec -------------------------------------------

function Sync.EncodeHistoryEntry(e)
    local base = string.format("HE:%s:%s:%d:%d:%d:%s:%s:%s:%s:%s:%s:",
        Sync.VERSION,
        ns.CleanField(e.id, 36),
        math.floor(tonumber(e.time) or 0),
        math.floor(tonumber(e.itemID) or 0),
        math.floor(tonumber(e.itemQuality) or 4),
        ns.CleanField(e.winner, 28),
        ns.CleanField(e.winnerClass or "PRIEST", 12),
        ns.CleanField(e.response, 20),
        ns.ColorToHex(e.responseColor),
        ns.CleanField(e.boss, 28),
        ns.CleanField(e.ml, 28))
    local budget = MAX_LINE - #base - 1
    local nameBudget = math.max(12, math.min(48, math.floor(budget * 0.6)))
    local itemName = ns.CleanField(e.itemName or "", nameBudget)
    local noteBudget = math.max(0, budget - #itemName)
    local note = ns.CleanField(e.note or "", noteBudget)
    return base .. itemName .. ":" .. note
end

function Sync.DecodeHistoryEntry(line)
    local ver, id, t, itemID, qual, winner, cls, resp, hex, boss, ml, name, note =
        line:match("^HE:(%d+):([^:]+):(%d+):(%d+):(%d+):([^:]*):([^:]*):([^:]*):([^:]*):([^:]*):([^:]*):([^:]*):(.*)$")
    if ver ~= Sync.VERSION or not id then
        return nil
    end
    return {
        id = id,
        time = tonumber(t) or 0,
        itemID = tonumber(itemID) or 0,
        itemQuality = tonumber(qual) or 4,
        itemName = name,
        winner = winner,
        winnerClass = (cls ~= "" and cls) or "PRIEST",
        response = resp,
        responseColor = hex,
        boss = boss,
        ml = ml,
        note = note,
    }
end

function Sync.EncodeTombstone(id, stamp)
    return string.format("HT:%s:%s:%d", Sync.VERSION, ns.CleanField(id, 36), math.floor(tonumber(stamp) or 0))
end

function Sync.DecodeTombstone(line)
    local ver, id, stamp = line:match("^HT:(%d+):([^:]+):(%d+)$")
    if ver ~= Sync.VERSION or not id then
        return nil
    end
    return id, tonumber(stamp) or 0
end

-- Live session codec --------------------------------------------------------

function Sync.EncodeSessionStart(session)
    local lines = {
        string.format("SS:%s:%s:%d:%d:%s",
            Sync.VERSION,
            ns.CleanField(session.id, 24),
            session.blindVoting and 1 or 0,
            math.max(0, math.floor(tonumber(session.timeout) or 0)),
            ns.CleanField(session.boss, 40)),
    }
    local respParts = {}
    for _, r in ipairs(session.responses or {}) do
        respParts[#respParts + 1] = r.id .. "=" .. ns.CleanField(r.label, 20) .. "=" .. ns.ColorToHex(r.color)
    end
    Sync.Chunk(lines, "SR:" .. Sync.VERSION .. ":" .. ns.CleanField(session.id, 24) .. ":", respParts, ";")
    for _, item in ipairs(session.items or {}) do
        local head = string.format("SI:%s:%s:%d:%d:%d:%d:%d:%d:%s:",
            Sync.VERSION,
            ns.CleanField(session.id, 24),
            item.idx,
            tonumber(item.itemID) or 0,
            tonumber(item.ilvl) or 0,
            tonumber(item.quality) or 4,
            tonumber(item.typeID) or 0,
            tonumber(item.subTypeID) or 0,
            ns.CleanField(item.equipLoc or "", 24))
        local name = ns.CleanField(item.name or "", math.max(10, MAX_LINE - #head))
        lines[#lines + 1] = head .. name
    end
    lines[#lines + 1] = string.format("SG:%s:%s", Sync.VERSION, ns.CleanField(session.id, 24))
    return lines
end

function Sync.EncodeResponse(sessId, idx, payload)
    local head = string.format("RP:%s:%s:%d:%s:%d:%d:%d:%d:%d:",
        Sync.VERSION,
        ns.CleanField(sessId, 24),
        idx,
        ns.CleanField(payload.responseId or ns.Store.PASS_ID, 16),
        payload.autoPassed and 1 or 0,
        tonumber(ns.ItemIDFromLink(payload.gear1)) or 0,
        tonumber(payload.gear1Ilvl) or 0,
        tonumber(ns.ItemIDFromLink(payload.gear2)) or 0,
        tonumber(payload.gear2Ilvl) or 0)
    local note = ns.CleanField(payload.note or "", math.max(0, MAX_LINE - #head))
    return head .. note
end

function Sync.EncodeVote(sessId, idx, candidate)
    return string.format("VT:%s:%s:%d:%s",
        Sync.VERSION, ns.CleanField(sessId, 24), idx, ns.CleanField(candidate or "", 32))
end

function Sync.EncodeAward(sessId, idx, winner, reason, when)
    return string.format("AW:%s:%s:%d:%s:%s:%d",
        Sync.VERSION,
        ns.CleanField(sessId, 24),
        idx,
        ns.CleanField(winner or "", 32),
        ns.CleanField(reason or "", 24),
        math.floor(tonumber(when) or ns.Now()))
end

function Sync.EncodeRolls(sessId, idx, rollsMap)
    local parts = {}
    for _, name in ipairs(ns.SortedKeys(rollsMap)) do
        parts[#parts + 1] = ns.CleanField(name, 28) .. "=" .. math.floor(tonumber(rollsMap[name]) or 0)
    end
    local head = string.format("RL:%s:%s:%d:", Sync.VERSION, ns.CleanField(sessId, 24), idx)
    local lines = {}
    Sync.Chunk(lines, head, parts, ";")
    return lines
end

function Sync.EncodeSpin(sessId, idx, spin)
    local lines, entries = {}, {}
    for i, name in ipairs(spin.names) do
        entries[i] = i .. "=" .. ns.CleanField(name, MAX_TICKET_NAME)
    end
    local head = string.format("CR:%s:%s:%d:%d:%d:%d:%d:%d:", Sync.VERSION,
        ns.CleanField(sessId, 24), idx, spin.serial, spin.startedAt, spin.ticket, #entries, spin.duration)
    Sync.Chunk(lines, head, entries, ";")
    return lines
end

function Sync.EncodePollStart(sessId, idx, duration, candidates)
    local clean = {}
    for _, name in ipairs(candidates or {}) do
        clean[#clean + 1] = ns.CleanField(name, 28)
    end
    return string.format("PS:%s:%s:%d:%d:%s",
        Sync.VERSION, ns.CleanField(sessId, 24), idx,
        math.max(0, math.floor(tonumber(duration) or 30)),
        table.concat(clean, ";"))
end

function Sync.EncodePollVote(sessId, idx, candidate)
    return string.format("PV:%s:%s:%d:%s",
        Sync.VERSION, ns.CleanField(sessId, 24), idx, ns.CleanField(candidate or "", 32))
end

function Sync.EncodePollEnd(sessId, idx)
    return string.format("PE:%s:%s:%d", Sync.VERSION, ns.CleanField(sessId, 24), idx)
end

function Sync.EncodeReroll(sessId, idx, target)
    return string.format("RR:%s:%s:%d:%s",
        Sync.VERSION, ns.CleanField(sessId, 24), idx, ns.CleanField(target or "", 32))
end

function Sync.EncodeOverrideResponse(sessId, idx, target, responseId)
    return string.format("RO:%s:%s:%d:%s:%s",
        Sync.VERSION, ns.CleanField(sessId, 24), idx,
        ns.CleanField(target or "", 32), ns.CleanField(responseId or ns.Store.PASS_ID, 16))
end

-- Rate-limited transport queue ----------------------------------------------

local queue, pumping = {}, false

local function sendRaw(prefix, text, channel)
    if customSender then
        return customSender(prefix, text, channel)
    end
    if C_ChatInfo and C_ChatInfo.SendAddonMessage then
        return pcall(C_ChatInfo.SendAddonMessage, prefix, text, channel)
    end
    if SendAddonMessage then
        return pcall(SendAddonMessage, prefix, text, channel)
    end
    return false
end

local function pump()
    local item = queue[1]
    if not item then
        pumping = false
        return
    end
    local ok, result = sendRaw(item.prefix, item.text, item.channel)
    local codes = Enum and Enum.SendAddonMessageResult or {}
    local retry = ok and (result == false or result == (codes.AddonMessageThrottle or 3) or result == (codes.ChannelThrottle or 8))
    if retry then
        item.tries = (item.tries or 0) + 1
        retry = item.tries < MAX_RETRIES
    end
    if not retry then
        table.remove(queue, 1)
    end
    scheduleAfter(retry and RETRY_INTERVAL or SEND_INTERVAL, pump)
end

local function enqueue(text, channel, isControl, tag)
    local item = { prefix = Sync.PREFIX, text = text, channel = channel or "GUILD", tag = tag }
    if isControl then
        local at = 1
        while queue[at] and queue[at].control do
            at = at + 1
        end
        item.control = true
        table.insert(queue, at, item)
    else
        queue[#queue + 1] = item
    end
    if not pumping then
        pumping = true
        pump()
    end
end

local function cancelTag(tag)
    for i = #queue, 1, -1 do
        if queue[i].tag == tag then
            table.remove(queue, i)
        end
    end
end

function Sync.ClearQueue()
    queue = {}
    pumping = false
end

-- Forever identity detection (mirrors Marketplace/Sync.lua) -----------------

function Sync.IsMe(sender)
    local s = ns.ShortName(sender)
    if s == "" then
        return false
    end
    if Sync.selfName and ns.ShortName(Sync.selfName) == s then
        return true
    end
    local guid = UnitGUID and UnitGUID("player")
    if guid and ns.db and ns.db.selfNames and ns.db.selfNames[guid] then
        if ns.ShortName(ns.db.selfNames[guid]) == s then
            return true
        end
    end
    local u = ns.UnitFullName("player")
    if u ~= "" and u == s then
        return true
    end
    return false
end

function Sync.SelfName()
    if Sync.selfName and Sync.selfName ~= "" then
        return ns.ShortName(Sync.selfName)
    end
    local guid = UnitGUID and UnitGUID("player")
    if guid and ns.db and ns.db.selfNames and ns.db.selfNames[guid] then
        return ns.ShortName(ns.db.selfNames[guid])
    end
    local u = ns.UnitFullName("player")
    return u ~= "" and u or "Player"
end

function Sync.LearnSelf(sender)
    local clean = ns.ShortName(sender)
    if clean == "" then
        return
    end
    Sync.selfName = clean
    local guid = UnitGUID and UnitGUID("player")
    if guid then
        ns.RegisterUnitGUID(guid, clean)
        if ns.db then
            ns.db.selfNames = ns.db.selfNames or {}
            ns.db.selfNames[guid] = clean
        end
    elseif ns.db then
        ns.db.selfName = clean
    end
end

-- Deterministic per-sender jitter so one online guildmate answers first and
-- everyone else hears it and cancels their pending reply.
local function responderDelay(key)
    local h = tonumber(ns.Djb2(tostring(key) .. ":" .. Sync.SelfName()):sub(1, 4), 16) or 0
    return 0.4 + (h / 65535) * JITTER_MAX
end

-- Guild gossip state --------------------------------------------------------

local setupDecoders = {}
local pendingTimers = {} -- [token] = true (cancelled when another peer answers)
local lastMatchingDigestAt = 0
local lastSetupReqAt = 0

local function canUseGuild()
    if customSender then
        return true
    end
    return IsInGuild and IsInGuild() and ns.Store.ActiveGuildKey() ~= ns.Store.LOCAL_GUILD
end

local function sendGuild(text, isControl, tag)
    if not canUseGuild() then
        return
    end
    ns.DebugLog("TX GUILD: " .. text)
    enqueue(text, "GUILD", isControl, tag)
end

local function groupChannel()
    if IsInRaid and IsInRaid() then
        return "RAID"
    end
    if IsInGroup and IsInGroup() then
        return "PARTY"
    end
    return nil
end

local function sendGroup(text, isControl)
    if ns.Debug and ns.Debug.IsActive() then
        ns.DebugLog("TX LOOPBACK: " .. text)
        return
    end
    local ch = groupChannel()
    if not ch then
        return
    end
    ns.DebugLog("TX " .. ch .. ": " .. text)
    enqueue(text, ch, isControl)
end

-- Outgoing guild sync actions -----------------------------------------------

function Sync.SendHello()
    local g = ns.Store.Guild()
    if not g then
        return
    end
    local line = string.format("H:%s:%s:%d:%s:%s",
        Sync.VERSION,
        g.setup.hash or ns.Store.HashSetup(g.setup),
        math.floor(tonumber(g.setup.stamp) or 0),
        Sync.code,
        Sync.HistoryDigest(g))
    sendGuild(line, true)
end

function Sync.SendDigest()
    local g = ns.Store.Guild()
    if not g then
        return
    end
    if (ns.Now() - lastMatchingDigestAt) < DIGEST_SKIP_WINDOW then
        return
    end
    local line = string.format("D:%s:%s:%d:%s",
        Sync.VERSION,
        g.setup.hash or ns.Store.HashSetup(g.setup),
        math.floor(tonumber(g.setup.stamp) or 0),
        Sync.HistoryDigest(g))
    sendGuild(line, true)
end

function Sync.BroadcastSetup()
    local g = ns.Store.Guild()
    if not g then
        return
    end
    local lines, hash = Sync.EncodeSetup(g.setup)
    local tag = "setup:" .. hash
    cancelTag(tag)
    for _, line in ipairs(lines) do
        sendGuild(line, false, tag)
    end
    Sync.lastSyncAt = ns.Now()
end

function Sync.BroadcastHistoryEntry(entry)
    if not entry or entry.mock then
        return
    end
    local line = Sync.EncodeHistoryEntry(entry)
    sendGuild(line, false, "he:" .. entry.id)
end

function Sync.BroadcastTombstone(id, stamp)
    local line = Sync.EncodeTombstone(id, stamp)
    sendGuild(line, true, "ht:" .. id)
end

local function scheduleSetupOffer(hash)
    local token = "setup:" .. hash
    pendingTimers[token] = true
    scheduleAfter(responderDelay(token), function()
        if not pendingTimers[token] then
            return
        end
        pendingTimers[token] = nil
        local g = ns.Store.Guild()
        if g and g.setup and g.setup.hash == hash then
            Sync.BroadcastSetup()
        end
    end)
end

local function sendBucketList(toPeer, bucket)
    local g = ns.Store.Guild()
    if not g then
        return
    end
    local state = Sync.HistoryState(g)
    local items = {}
    for _, id in ipairs(ns.SortedKeys(state)) do
        if Sync.BucketOf(id) == bucket then
            items[#items + 1] = id .. "=" .. state[id].state
        end
    end
    local tag = "hl:" .. bucket
    if #items == 0 then
        sendGuild(string.format("HL:%s:%s:%d:0:", Sync.VERSION, ns.CleanField(toPeer, 24), bucket), false, tag)
        return
    end
    local lines = {}
    Sync.Chunk(lines, "", items, ",")
    for i, chunk in ipairs(lines) do
        local more = (i < #lines) and 1 or 0
        sendGuild(string.format("HL:%s:%s:%d:%d:%s", Sync.VERSION, ns.CleanField(toPeer, 24), bucket, more, chunk), false, tag)
    end
end

local function scheduleBucketList(toPeer, bucket)
    local token = "hl:" .. bucket
    if pendingTimers[token] then
        return
    end
    pendingTimers[token] = true
    scheduleAfter(responderDelay(token), function()
        if not pendingTimers[token] then
            return
        end
        pendingTimers[token] = nil
        sendBucketList(toPeer, bucket)
    end)
end

local function scheduleHistorySend(id)
    local token = "he:" .. id
    if pendingTimers[token] then
        return
    end
    pendingTimers[token] = true
    scheduleAfter(responderDelay(token), function()
        if not pendingTimers[token] then
            return
        end
        pendingTimers[token] = nil
        local g = ns.Store.Guild()
        if not g then
            return
        end
        if g.tombstones[id] then
            Sync.BroadcastTombstone(id, g.tombstones[id])
        elseif g.history[id] then
            Sync.BroadcastHistoryEntry(g.history[id])
        end
    end)
end

-- Outgoing live session actions ---------------------------------------------

function Sync.BroadcastSessionStart(session)
    for _, line in ipairs(Sync.EncodeSessionStart(session)) do
        sendGroup(line, true)
    end
end

function Sync.BroadcastPresence(sessId, classToken)
    sendGroup(string.format("SP:%s:%s:%s", Sync.VERSION, ns.CleanField(sessId, 24), ns.CleanField(classToken or "PRIEST", 16)), true)
end

function Sync.BroadcastResponse(sessId, idx, payload)
    sendGroup(Sync.EncodeResponse(sessId, idx, payload), true)
end

function Sync.BroadcastVote(sessId, idx, candidate)
    sendGroup(Sync.EncodeVote(sessId, idx, candidate), true)
end

function Sync.BroadcastAward(sessId, idx, winner, reason, when)
    sendGroup(Sync.EncodeAward(sessId, idx, winner, reason, when), true)
end

function Sync.BroadcastRolls(sessId, idx, rollsMap)
    for _, line in ipairs(Sync.EncodeRolls(sessId, idx, rollsMap)) do
        sendGroup(line, true)
    end
end

-- Cosmetic reaction. Identity comes from the group channel, never the payload.
function Sync.BroadcastSlam(sessId, serial, x, y)
    local line = string.format("TS:%s:%s:%d", Sync.VERSION, ns.CleanField(sessId, 24), serial)
    if x and y then line = string.format("%s:%d:%d", line, x, y) end
    sendGroup(line, false)
end

function Sync.BroadcastSpin(sessId, idx, spin)
    for _, line in ipairs(Sync.EncodeSpin(sessId, idx, spin)) do
        sendGroup(line, true)
    end
end

function Sync.BroadcastPollStart(sessId, idx, duration, candidates)
    sendGroup(Sync.EncodePollStart(sessId, idx, duration, candidates), true)
end

function Sync.BroadcastPollVote(sessId, idx, candidate)
    sendGroup(Sync.EncodePollVote(sessId, idx, candidate), true)
end

function Sync.BroadcastPollEnd(sessId, idx)
    sendGroup(Sync.EncodePollEnd(sessId, idx), true)
end

function Sync.BroadcastReroll(sessId, idx, target)
    sendGroup(Sync.EncodeReroll(sessId, idx, target), true)
end

function Sync.BroadcastOverrideResponse(sessId, idx, target, responseId)
    sendGroup(Sync.EncodeOverrideResponse(sessId, idx, target, responseId), true)
end

function Sync.BroadcastSessionEnd(sessId)
    sendGroup(string.format("SX:%s:%s", Sync.VERSION, ns.CleanField(sessId, 24)), true)
end

-- Incoming guild gossip handlers --------------------------------------------

local bucketAssemblers = {} -- [sender .. ":" .. bucket] = { [id] = state }

local function handleDigestCompare(sender, peerSetupHash, peerSetupStamp, peerHistDigest)
    local g = ns.Store.Guild()
    if not g then
        return
    end
    local myHash = g.setup.hash or ns.Store.HashSetup(g.setup)
    local myStamp = tonumber(g.setup.stamp) or 0
    local myDigest = Sync.HistoryDigest(g)

    if peerSetupHash == myHash and peerHistDigest == myDigest then
        lastMatchingDigestAt = ns.Now()
        return
    end

    if peerSetupHash ~= myHash then
        if ns.Store.NewerVersion(peerSetupStamp, peerSetupHash, myStamp, myHash) then
            if (ns.Now() - lastSetupReqAt) > 10 then
                lastSetupReqAt = ns.Now()
                sendGuild(string.format("CQ:%s:%s", Sync.VERSION, peerSetupHash), true)
            end
        else
            scheduleSetupOffer(myHash)
        end
    end

    local diff = Sync.DiffBuckets(myDigest, peerHistDigest)
    for _, bucket in ipairs(diff) do
        scheduleBucketList(sender, bucket)
    end
end

local function handleBucketList(sender, rest)
    local toPeer, bStr, moreStr, body = rest:match("^([^:]*):(%d+):([01]):(.*)$")
    local bucket = tonumber(bStr)
    if not bucket then
        return
    end
    -- Someone else already posted this bucket: cancel our own pending post.
    pendingTimers["hl:" .. bucket] = nil
    cancelTag("hl:" .. bucket)

    local key = sender .. ":" .. bucket
    local acc = bucketAssemblers[key] or {}
    bucketAssemblers[key] = acc
    for id, st in body:gmatch("([^=,]+)=([01])") do
        acc[id] = st
    end
    if moreStr == "1" then
        return
    end
    bucketAssemblers[key] = nil

    local g = ns.Store.Guild()
    if not g then
        return
    end
    local wanted, offer = Sync.CompareBucket(acc, Sync.HistoryState(g), bucket)
    if #wanted > 0 then
        local lines = {}
        Sync.Chunk(lines, "HR:" .. Sync.VERSION .. ":", wanted, ",")
        for _, line in ipairs(lines) do
            sendGuild(line, true)
        end
    end
    for _, id in ipairs(offer) do
        scheduleHistorySend(id)
    end
end

local function handleGuildLine(line, sender)
    local kind, ver, rest = line:match("^(%u%u?):(%d+):(.*)$")
    if ver ~= Sync.VERSION then
        return
    end

    if kind == "H" then
        local sHash, sStamp, code, hDigest = rest:match("^(%x+):(%d+):(%x+):(%x+)$")
        if not sHash then
            return
        end
        if code == Sync.code then
            Sync.LearnSelf(sender)
            return
        end
        Sync.seenPeers[ns.ShortName(sender)] = ns.Now()
        handleDigestCompare(sender, sHash, tonumber(sStamp), hDigest)
        return
    end

    if Sync.IsMe(sender) then
        return
    end
    Sync.seenPeers[ns.ShortName(sender)] = ns.Now()

    if kind == "D" then
        local sHash, sStamp, hDigest = rest:match("^(%x+):(%d+):(%x+)$")
        if sHash then
            handleDigestCompare(sender, sHash, tonumber(sStamp), hDigest)
        end
    elseif kind == "CQ" then
        local g = ns.Store.Guild()
        if g and g.setup and g.setup.hash == rest then
            scheduleSetupOffer(rest)
        end
    elseif kind == "CS" or kind == "CM" or kind == "CD" or kind == "CR" or kind == "CE" then
        -- Another peer is sending this setup: cancel our own queued send.
        local hash = (kind == "CS") and rest:match("^%d+:(%x+):") or rest:match("^(%x+)")
        if hash then
            pendingTimers["setup:" .. hash] = nil
            cancelTag("setup:" .. hash)
        end
        local dec = setupDecoders[sender]
        if not dec then
            dec = Sync.NewSetupDecoder()
            setupDecoders[sender] = dec
        end
        local decoded = dec.Feed(line)
        if decoded then
            local g = ns.Store.Guild()
            if g and ns.Store.ApplySyncedSetup(g, decoded) then
                Sync.lastSyncAt = ns.Now()
                ns.DebugLog("Applied guild setup from " .. sender)
                ns.Refresh()
            end
        end
    elseif kind == "HL" then
        handleBucketList(sender, rest)
    elseif kind == "HR" then
        for id in rest:gmatch("[^,]+") do
            scheduleHistorySend(id)
        end
    elseif kind == "HE" then
        local entry = Sync.DecodeHistoryEntry(line)
        if entry then
            pendingTimers["he:" .. entry.id] = nil
            cancelTag("he:" .. entry.id)
            local g = ns.Store.Guild()
            if g and ns.Store.AddHistoryEntry(g, entry) then
                Sync.lastSyncAt = ns.Now()
                ns.Refresh()
            end
        end
    elseif kind == "HT" then
        local id, stamp = Sync.DecodeTombstone(line)
        if id then
            pendingTimers["he:" .. id] = nil
            cancelTag("he:" .. id)
            cancelTag("ht:" .. id)
            local g = ns.Store.Guild()
            if g and ns.Store.DeleteHistoryEntry(g, id, stamp) then
                Sync.lastSyncAt = ns.Now()
                ns.Refresh()
            end
        end
    end
end

-- Incoming live session handlers --------------------------------------------

local incomingSessions = {} -- [sender] = staging table

-- Indexed tickets let long Forever names span packets in any delivery order.
local function receiveSpin(rest, sender)
    local s = ns.Session.active
    if not s or sender ~= s.ml or Sync.IsMe(sender) then return end
    local id, idx, serial, startedAt, ticket, count, body =
        rest:match("^([^:]+):(%d+):(%d+):(%d+):(%d+):(%d+):(.+)$")
    if id ~= s.id then return end
    idx, serial, ticket, count = tonumber(idx), tonumber(serial), tonumber(ticket), tonumber(count)
    -- Original CR packets went straight from count to tickets and ran for 10s.
    local seconds, entries = body:match("^(%d+):(.+)$")
    local duration = tonumber(seconds) or 10
    if duration < ns.Roulette.MIN_SECONDS or duration > ns.Roulette.MAX_SECONDS then return end
    body = entries or body
    local item = s.items[idx]
    if not item or item.awardedTo or serial <= s.spinSerial then return end
    if count < 2 or count > ns.Session.MAX_RAID or ticket < 1 or ticket > count then return end
    local pending = s.pendingSpin
    if not pending or serial > pending.serial then
        pending = {
            serial = serial, idx = idx, ticket = ticket, count = count, names = {}, received = 0,
            duration = duration, startedAt = startedAt,
        }
        s.pendingSpin = pending
    end
    if duration ~= pending.duration or startedAt ~= pending.startedAt then return end
    if serial ~= pending.serial or idx ~= pending.idx or count ~= pending.count or ticket ~= pending.ticket then
        return
    end
    for pos, name in body:gmatch("(%d+)=([^;]+)") do
        local i = tonumber(pos)
        if i >= 1 and i <= count and not pending.names[i] and ns.CleanField(name, MAX_TICKET_NAME) == name then
            pending.names[i] = name
            pending.received = pending.received + 1
        end
    end
    if pending.received ~= count then return end
    s.pendingSpin = nil
    local spin = ns.Session.ApplySpin(idx, serial, pending.names, ticket, duration)
    if not spin then return end
    spin.startedAt = tonumber(startedAt)
    if ns.MasterLoot then ns.MasterLoot.ShowSpin(idx, spin) end
end

local function receiveSlam(rest, sender)
    local id, serial, point = rest:match("^([^:]+):(%d+)(.*)$")
    local s = ns.Session.active
    if not s or s.id ~= id or not s.spinning or s.spinning.serial ~= tonumber(serial) then return end
    if sender == "" or Sync.IsMe(sender) or not ns.RouletteWindow then return end
    -- Older clients and the footer button send a seat-based hit without a point.
    if point == "" then return ns.RouletteWindow.Slam(sender) end
    local x, y = point:match("^:(%-?%d+):(%-?%d+)$")
    if not x then return end
    x, y = tonumber(x), tonumber(y)
    local limit = ns.Roulette.TABLE_SIZE / 2
    if math.abs(x) > limit or math.abs(y) > limit then return end
    ns.RouletteWindow.Slam(sender, x, y)
end

local function handleSessionLine(line, sender)
    local kind, ver, rest = line:match("^(%u%u):(%d+):(.*)$")
    if ver ~= Sync.VERSION then
        return
    end
    local cleanSender = ns.ShortName(sender)

    if kind == "SS" then
        local sessId, blind, timeout, boss = rest:match("^([^:]+):([01]):(%d+):(.*)$")
        if sessId then
            incomingSessions[cleanSender] = {
                id = sessId,
                ml = cleanSender,
                blindVoting = (blind == "1"),
                timeout = tonumber(timeout) or 0,
                boss = boss,
                responses = {},
                items = {},
            }
        end
    elseif kind == "SR" then
        local sessId, list = rest:match("^([^:]+):(.*)$")
        local st = incomingSessions[cleanSender]
        if st and st.id == sessId then
            for id, label, hex in list:gmatch("([^;=]+)=([^;=]+)=([^;=]+)") do
                st.responses[#st.responses + 1] = { id = id, label = label, color = hex }
            end
        end
    elseif kind == "SI" then
        local sessId, idx, itemID, ilvl, quality, typeID, subTypeID, equipLoc, name =
            rest:match("^([^:]+):(%d+):(%d+):(%d+):(%d+):(%d+):(%d+):([^:]*):(.*)$")
        local st = incomingSessions[cleanSender]
        if st and st.id == sessId then
            local idNum = tonumber(itemID) or 0
            local link = nil
            local texture = nil
            if GetItemInfo and idNum > 0 then
                local _, gotLink, _, _, _, _, _, _, _, gotTex = GetItemInfo(idNum)
                link = gotLink
                texture = gotTex
            end
            st.items[tonumber(idx)] = {
                itemID = idNum,
                ilvl = tonumber(ilvl) or 0,
                quality = tonumber(quality) or 4,
                typeID = tonumber(typeID) or 0,
                subTypeID = tonumber(subTypeID) or 0,
                equipLoc = equipLoc,
                name = name,
                link = link or ("item:" .. tostring(idNum)),
                texture = texture,
            }
        end
    elseif kind == "SG" then
        local st = incomingSessions[cleanSender]
        incomingSessions[cleanSender] = nil
        if st and st.id == rest and not Sync.IsMe(cleanSender) then
            if ns.MasterLoot and ns.MasterLoot.OnRemoteSessionStart then
                ns.MasterLoot.OnRemoteSessionStart(st)
            else
                ns.Session.Start(st)
                ns.Refresh()
            end
        end
    elseif kind == "SP" then
        local sessId, cls = rest:match("^([^:]+):(.*)$")
        if ns.Session.active and ns.Session.active.id == sessId then
            ns.Session.MarkHasAddon(cleanSender, cls)
            ns.Refresh()
        end
    elseif kind == "RP" then
        local sessId, idx, respId, autoPass, g1, g1i, g2, g2i, note =
            rest:match("^([^:]+):(%d+):([^:]+):([01]):(%d+):(%d+):(%d+):(%d+):(.*)$")
        if ns.Session.active and ns.Session.active.id == sessId then
            local g1Num, g2Num = tonumber(g1) or 0, tonumber(g2) or 0
            ns.Session.RecordResponse(tonumber(idx), cleanSender, {
                responseId = respId,
                autoPassed = (autoPass == "1"),
                gear1 = g1Num > 0 and ("item:" .. g1Num) or nil,
                gear1Ilvl = tonumber(g1i) or 0,
                gear2 = g2Num > 0 and ("item:" .. g2Num) or nil,
                gear2Ilvl = tonumber(g2i) or 0,
                note = note,
            })
            ns.Refresh()
        end
    elseif kind == "VT" then
        local sessId, idx, cand = rest:match("^([^:]+):(%d+):(.*)$")
        if ns.Session.active and ns.Session.active.id == sessId then
            ns.Session.SetVote(tonumber(idx), cleanSender, cand)
            ns.Refresh()
        end
    elseif kind == "AW" then
        local sessId, idx, winner, reason, when = rest:match("^([^:]+):(%d+):([^:]*):([^:]*):(%d+)$")
        if ns.Session.active and ns.Session.active.id == sessId then
            ns.Session.MarkAwarded(tonumber(idx), winner, reason, tonumber(when))
            ns.Refresh()
        end
    elseif kind == "TS" then
        receiveSlam(rest, cleanSender)
    elseif kind == "CR" then
        receiveSpin(rest, cleanSender)
    elseif kind == "RL" then
        local sessId, idx, body = rest:match("^([^:]+):(%d+):(.*)$")
        if ns.Session.active and ns.Session.active.id == sessId then
            local rolls = {}
            for name, val in body:gmatch("([^;=]+)=(%d+)") do
                rolls[name] = tonumber(val)
            end
            ns.Session.SetRolls(tonumber(idx), rolls)
            ns.Refresh()
        end
    elseif kind == "PS" then
        local sessId, idx, dur, list = rest:match("^([^:]+):(%d+):(%d+):(.*)$")
        if ns.Session.active and ns.Session.active.id == sessId then
            local cands = {}
            for name in list:gmatch("[^;]+") do
                cands[#cands + 1] = name
            end
            local iNum = tonumber(idx)
            ns.Session.StartPoll(iNum, cands, tonumber(dur) or 30)
            if ns.MasterLoot and ns.MasterLoot.OnPollStarted then
                ns.MasterLoot.OnPollStarted(iNum)
            else
                ns.Refresh()
            end
        end
    elseif kind == "PV" then
        local sessId, idx, cand = rest:match("^([^:]+):(%d+):(.*)$")
        if ns.Session.active and ns.Session.active.id == sessId then
            ns.Session.CastPollVote(tonumber(idx), cleanSender, cand)
            ns.Refresh()
        end
    elseif kind == "PE" then
        local sessId, idx = rest:match("^([^:]+):(%d+)$")
        if ns.Session.active and ns.Session.active.id == sessId then
            ns.Session.ClosePoll(tonumber(idx))
            ns.Refresh()
        end
    elseif kind == "RR" then
        local sessId, idx, target = rest:match("^([^:]+):(%d+):(.*)$")
        local iNum = tonumber(idx)
        if ns.Session.active and ns.Session.active.id == sessId and iNum then
            ns.Session.ClearResponse(iNum, target)
            if Sync.IsMe(target) and ns.MasterLoot and ns.MasterLoot.OnRerollRequested then
                ns.MasterLoot.OnRerollRequested(iNum)
            else
                ns.Refresh()
            end
        end
    elseif kind == "RO" then
        local sessId, idx, target, respId = rest:match("^([^:]+):(%d+):([^:]+):(.*)$")
        local iNum = tonumber(idx)
        if ns.Session.active and ns.Session.active.id == sessId and iNum then
            local item = ns.Session.GetItem(iNum)
            local prev = item and item.responses[ns.ShortName(target)]
            ns.Session.RecordResponse(iNum, target, {
                responseId = respId,
                note = prev and prev.note or "",
                gear1 = prev and prev.gear1,
                gear1Ilvl = prev and prev.gear1Ilvl or 0,
                gear2 = prev and prev.gear2,
                gear2Ilvl = prev and prev.gear2Ilvl or 0,
                autoPassed = false,
            })
            ns.Refresh()
        end
    elseif kind == "SX" then
        if ns.Session.active and ns.Session.active.id == rest then
            ns.Session.End()
            ns.Refresh()
        end
    end
end

-- Public dispatch & lifecycle -----------------------------------------------

function Sync.OnAddonMessage(prefix, message, channel, sender)
    if prefix ~= Sync.PREFIX or type(message) ~= "string" then
        return
    end
    ns.DebugLog("RX " .. tostring(channel) .. " (" .. tostring(sender) .. "): " .. message)
    if channel == "GUILD" then
        handleGuildLine(message, sender or "")
    elseif channel == "RAID" or channel == "PARTY" then
        handleSessionLine(message, sender or "")
    end
end

local tickerStarted = false

function Sync.Start()
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
        pcall(C_ChatInfo.RegisterAddonMessagePrefix, Sync.PREFIX)
    elseif RegisterAddonMessagePrefix then
        pcall(RegisterAddonMessagePrefix, Sync.PREFIX)
    end
    scheduleAfter(3, function()
        Sync.SendHello()
    end)
    if not tickerStarted then
        tickerStarted = true
        local function periodic()
            Sync.SendDigest()
            scheduleAfter(DIGEST_INTERVAL, periodic)
        end
        scheduleAfter(DIGEST_INTERVAL, periodic)
    end
end

function Sync.PeerCount()
    local n = 0
    for _ in pairs(Sync.seenPeers) do
        n = n + 1
    end
    return n
end
