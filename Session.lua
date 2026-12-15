local _, ns = ...

-- Active loot council session state: items, candidate responses, 1-click
-- council votes (with Blind Voting visibility), and awards. Pure Lua.
local Session = {}
ns.Session = Session

Session.active = nil
Session.MAX_RAID = 40
local RAID_CHAT_BYTES = 255
local LOOT_PREFIX = "[Dancouncil] "

local function buildResponseOrder(responses)
    local order = {}
    for i, r in ipairs(responses or {}) do
        order[r.id] = i
    end
    order[ns.Store.PASS_ID] = 999
    return order
end

local function normalizeItem(raw, idx)
    return {
        idx = idx,
        itemID = tonumber(raw.itemID) or 0,
        link = raw.link or ("item:" .. tostring(raw.itemID or 0)),
        name = raw.name or ns.ItemNameFromLink(raw.link),
        quality = tonumber(raw.quality) or 4,
        ilvl = tonumber(raw.ilvl) or 0,
        equipLoc = raw.equipLoc or "",
        texture = raw.texture,
        typeID = tonumber(raw.typeID),
        subTypeID = tonumber(raw.subTypeID),
        lootSlot = raw.lootSlot,
        awardedTo = nil,
        awardReason = nil,
        awardTime = nil,
        responses = {},
        votes = {}, -- [voterName] = candidateName
        rolls = {}, -- [candidateName] = 1..100 tiebreaker roll
        rollWinner = nil,
        poll = nil, -- { active, candidates, votes, startedAt, duration }
    }
end

-- Starts a new session.
-- opts: { id, ml, boss, blindVoting, responses, items, roster, isMock }
function Session.Start(opts)
    local responses = ns.DeepCopy(opts.responses or ns.Store.DefaultSetup().responses)
    local roster = {}
    for _, m in ipairs(opts.roster or {}) do
        local name = ns.ShortName(m.name)
        if name ~= "" then
            roster[name] = {
                name = name,
                class = m.class or "PRIEST",
                hasAddon = m.hasAddon == true,
            }
        end
    end

    local items = {}
    for i, raw in ipairs(opts.items or {}) do
        items[i] = normalizeItem(raw, i)
    end

    Session.active = {
        id = opts.id or string.format("%d-%04x", ns.Now(), math.random(0, 65535)),
        ml = ns.ShortName(opts.ml or ""),
        boss = ns.CleanField(opts.boss or "Boss Loot", 40),
        startedAt = opts.startedAt or ns.Now(),
        blindVoting = opts.blindVoting == true,
        timeout = math.max(0, math.floor(tonumber(opts.timeout) or 0)),
        responses = responses,
        responseOrder = buildResponseOrder(responses),
        roster = roster,
        items = items,
        selectedIdx = 1,
        spinSerial = 0,
        isMock = opts.isMock == true,
    }
    return Session.active
end

function Session.End()
    Session.active = nil
end

-- Raid announcements --------------------------------------------------------

-- A reopened corpse can have fewer drops in a different slot order. Count
-- copies by full link so two identical drops still get two links.
function Session.DropsAlreadyLinked(previous, drops)
    local counts = {}
    for _, item in ipairs(previous) do
        local key = item.link or item.itemID
        counts[key] = (counts[key] or 0) + 1
    end
    for _, item in ipairs(drops) do
        local key = item.link or item.itemID
        if not counts[key] or counts[key] == 0 then return false end
        counts[key] = counts[key] - 1
    end
    return true
end

local function chatItem(item)
    local link = ns.ResolveItemLink(item)
    if link and #link <= RAID_CHAT_BYTES and link:find("|Hitem:", 1, true) then return link end
    if item.name and item.name ~= "" and #item.name <= RAID_CHAT_BYTES then return item.name end
    return "Item " .. tostring(item.itemID)
end

-- Pack drops in order. Never cut a hyperlink across messages.
function Session.LootChatLines(items)
    local lines, line = {}, ""
    for _, item in ipairs(items) do
        local link = chatItem(item)
        if #line > 0 and #line + 1 + #link > RAID_CHAT_BYTES then
            lines[#lines + 1] = line
            line = ""
        end
        if #line > 0 then
            line = line .. " " .. link
        elseif #LOOT_PREFIX + #link <= RAID_CHAT_BYTES then
            line = LOOT_PREFIX .. link
        else
            line = link
        end
    end
    if #line > 0 then lines[#lines + 1] = line end
    return lines
end

function Session.GetItem(idx)
    local s = Session.active
    return s and s.items[idx] or nil
end

function Session.MarkHasAddon(player, classToken)
    local s = Session.active
    if not s then
        return
    end
    local name = ns.ShortName(player)
    if name == "" then
        return
    end
    local entry = s.roster[name]
    if entry then
        entry.hasAddon = true
        if classToken and classToken ~= "" then
            entry.class = classToken
        end
    else
        s.roster[name] = { name = name, class = classToken or "PRIEST", hasAddon = true }
    end
end

-- Records a raider's response for item idx.
-- payload: { responseId, note, gear1, gear1Ilvl, gear2, gear2Ilvl, autoPassed, class }
function Session.RecordResponse(idx, player, payload)
    local s = Session.active
    local item = s and s.items[idx]
    if not item then
        return false
    end
    local name = ns.ShortName(player)
    if name == "" then
        return false
    end
    Session.MarkHasAddon(name, payload.class)

    local respId = payload.responseId or ns.Store.PASS_ID
    local def = ns.Store.FindResponse(s.responses, respId)
    local label = def and def.label or (payload.autoPassed and "Auto-Pass" or ns.Store.PASS_LABEL)
    local color = def and def.color or ns.Store.PASS_COLOR

    item.responses[name] = {
        responseId = respId,
        label = payload.autoPassed and "Auto-Pass" or label,
        color = color,
        note = ns.CleanField(payload.note or "", 60),
        gear1 = payload.gear1,
        gear1Ilvl = tonumber(payload.gear1Ilvl) or 0,
        gear2 = payload.gear2,
        gear2Ilvl = tonumber(payload.gear2Ilvl) or 0,
        autoPassed = payload.autoPassed == true,
        time = ns.Now(),
    }
    return true
end

-- Clears a player's response on item idx (used when ML asks them to re-choose).
function Session.ClearResponse(idx, player)
    local s = Session.active
    local item = s and s.items[idx]
    if not item or item.awardedTo then
        return false
    end
    local name = ns.ShortName(player or "")
    if name == "" then
        return false
    end
    item.responses[name] = nil
    return true
end

-- Toggles a council member's single vote on item idx.
-- Clicking the same candidate again removes the vote.
function Session.ToggleVote(idx, voter, candidate)
    local s = Session.active
    local item = s and s.items[idx]
    if not item or item.awardedTo then
        return nil
    end
    local v = ns.ShortName(voter)
    local c = ns.ShortName(candidate or "")
    if v == "" then
        return nil
    end
    if c == "" or item.votes[v] == c then
        item.votes[v] = nil
        return nil
    end
    item.votes[v] = c
    return c
end

function Session.SetVote(idx, voter, candidate)
    local s = Session.active
    local item = s and s.items[idx]
    if not item then
        return false
    end
    local v = ns.ShortName(voter)
    if v == "" then
        return false
    end
    local c = ns.ShortName(candidate or "")
    item.votes[v] = (c ~= "") and c or nil
    return true
end

-- Blind Voting hides other voters until the viewer votes or the item is awarded.
function Session.CanSeeVotes(idx, viewerName)
    local s = Session.active
    local item = s and s.items[idx]
    if not item then
        return true
    end
    if not s.blindVoting or item.awardedTo then
        return true
    end
    local v = ns.ShortName(viewerName or "")
    return v ~= "" and item.votes[v] ~= nil
end

-- Returns map { [candidate] = { count = n, voters = { ... } } } respecting Blind Voting.
function Session.CountVotes(idx, viewerName)
    local s = Session.active
    local item = s and s.items[idx]
    local counts = {}
    if not item then
        return counts, true
    end
    local visible = Session.CanSeeVotes(idx, viewerName)
    local viewer = ns.ShortName(viewerName or "")
    for voter, cand in pairs(item.votes) do
        if visible or voter == viewer then
            local bucket = counts[cand]
            if not bucket then
                bucket = { count = 0, voters = {} }
                counts[cand] = bucket
            end
            bucket.count = bucket.count + 1
            bucket.voters[#bucket.voters + 1] = voter
        end
    end
    for _, bucket in pairs(counts) do
        table.sort(bucket.voters)
    end
    return counts, visible
end

function Session.MarkAwarded(idx, winner, reason, when)
    local s = Session.active
    local item = s and s.items[idx]
    if not item then
        return false
    end
    item.awardedTo = ns.ShortName(winner or "")
    item.awardReason = ns.CleanField(reason or "", 24)
    item.awardTime = tonumber(when) or ns.Now()
    return true
end

-- Picks candidates for a tiebreaker roll:
--   1. If >= 2 candidates are tied for the most votes, roll those tied leaders.
--   2. Else pick candidates in the highest-priority active response tier (>= 2).
--   3. Else all active non-Pass responders (>= 2).
function Session.PickRollCandidates(idx)
    local s = Session.active
    local item = s and s.items[idx]
    if not item then
        return {}
    end

    -- 1. Check tied vote leaders (using raw votes regardless of blind mode).
    local voteCounts, maxVotes = {}, 0
    for _, cand in pairs(item.votes) do
        local n = (voteCounts[cand] or 0) + 1
        voteCounts[cand] = n
        if n > maxVotes then
            maxVotes = n
        end
    end
    if maxVotes > 0 then
        local tied = {}
        for cand, n in pairs(voteCounts) do
            if n == maxVotes then
                tied[#tied + 1] = cand
            end
        end
        if #tied >= 2 then
            table.sort(tied, function(a, b) return a:lower() < b:lower() end)
            return tied
        end
    end

    -- 2. Group active responders by response priority tier.
    local byRank = {}
    local allActive = {}
    for name, resp in pairs(item.responses) do
        if resp.responseId ~= ns.Store.PASS_ID then
            local rank = s.responseOrder[resp.responseId] or 500
            byRank[rank] = byRank[rank] or {}
            byRank[rank][#byRank[rank] + 1] = name
            allActive[#allActive + 1] = name
        end
    end
    local ranks = {}
    for r in pairs(byRank) do
        ranks[#ranks + 1] = r
    end
    table.sort(ranks)
    for _, r in ipairs(ranks) do
        if #byRank[r] >= 2 then
            table.sort(byRank[r], function(a, b) return a:lower() < b:lower() end)
            return byRank[r]
        end
    end

    table.sort(allActive, function(a, b) return a:lower() < b:lower() end)
    return allActive
end

function Session.SetRolls(idx, rollsMap)
    local s = Session.active
    local item = s and s.items[idx]
    if not item then
        return false
    end
    item.rolls = {}
    local bestName, bestVal = nil, -1
    for name, val in pairs(rollsMap or {}) do
        local clean = ns.ShortName(name)
        local n = tonumber(val)
        if clean ~= "" and n then
            item.rolls[clean] = n
            if n > bestVal or (n == bestVal and (not bestName or clean:lower() < bestName:lower())) then
                bestVal = n
                bestName = clean
            end
        end
    end
    item.rollWinner = bestName
    return true
end

-- Returns everyone eligible to be picked for a Roll or Raid Poll:
-- all non-Pass responders, plus anyone with a council vote, plus Waiting / No-addon
-- raid members (only unvoted Pass / Auto-Pass players are excluded).
function Session.AllResponders(idx)
    local s = Session.active
    local item = s and s.items[idx]
    local out = {}
    if not item then
        return out
    end
    local voteCounts = {}
    for _, cand in pairs(item.votes) do
        voteCounts[cand] = (voteCounts[cand] or 0) + 1
    end

    local seen = {}
    local function push(name, classToken, hasAddon)
        if seen[name] then
            return
        end
        seen[name] = true
        local resp = item.responses[name]
        local votes = voteCounts[name] or 0
        local isPass = resp and resp.responseId == ns.Store.PASS_ID
        if isPass and votes == 0 then
            return
        end
        local group, rank, label, color
        if resp and not isPass then
            group = 1
            rank = s.responseOrder[resp.responseId] or 500
            label = resp.label
            color = resp.color
        else
            group = 2
            rank = (votes > 0) and 0 or (hasAddon and 1 or 2)
            label = isPass and resp.label or (hasAddon and "Waiting" or "No addon")
            color = ns.Store.PASS_COLOR
        end
        out[#out + 1] = {
            name = name,
            class = classToken or "PRIEST",
            label = label,
            color = color,
            votes = votes,
            group = group,
            rank = rank,
        }
    end

    for name, m in pairs(s.roster) do
        push(name, m.class, m.hasAddon)
    end
    for name in pairs(item.responses) do
        push(name, "PRIEST", true)
    end
    for cand in pairs(voteCounts) do
        push(cand, "PRIEST", true)
    end

    table.sort(out, function(a, b)
        if a.group ~= b.group then
            return a.group < b.group
        end
        if a.rank ~= b.rank then
            return a.rank < b.rank
        end
        return a.name:lower() < b.name:lower()
    end)
    return out
end

-- Casino Royale ------------------------------------------------------------

-- Keep waiting and addon-free players eligible, even without any votes.
function Session.RouletteRows(idx)
    local item = Session.GetItem(idx)
    local rows = {}
    if not item or item.awardedTo then return rows end
    for _, row in ipairs(Session.AllResponders(idx)) do
        local response = item.responses[row.name]
        if Session.active.roster[row.name] and (not response or response.responseId ~= ns.Store.PASS_ID) then
            rows[#rows + 1] = row
        end
    end
    return rows
end

-- The ordered names and winning index drive the same animation on every peer.
function Session.ApplySpin(idx, serial, names, ticket, duration)
    if not duration or duration < ns.Roulette.MIN_SECONDS or duration > ns.Roulette.MAX_SECONDS then return end
    local s = Session.active
    local item = Session.GetItem(idx)
    if not item or item.awardedTo or serial <= s.spinSerial then return end
    if #names < 2 or #names > Session.MAX_RAID or not names[ticket] then return end
    s.spinSerial = serial
    item.spin = {
        serial = serial, names = names, ticket = ticket, winner = names[ticket], duration = duration,
        startedAt = ns.Now(),
    }
    return item.spin
end

function Session.Spin(idx, chosen, rng)
    local eligible, names = {}, {}
    for _, row in ipairs(Session.RouletteRows(idx)) do
        eligible[row.name] = true
    end
    for _, name in ipairs(chosen) do
        -- A late Pass must not silently change the odds the ML confirmed.
        if not eligible[name] then return end
        eligible[name] = nil
        names[#names + 1] = name
    end
    if #names < 2 or #names > Session.MAX_RAID then return end
    local random = rng or math.random
    local ticket = random(1, #names)
    local duration = random(ns.Roulette.MIN_SECONDS, ns.Roulette.MAX_SECONDS)
    return Session.ApplySpin(idx, Session.active.spinSerial + 1, names, ticket, duration)
end

-- Runs a 1-100 tiebreaker roll with unique values so the tie actually breaks.
-- Optional customCandidates overrides the default smart tie/tier selection.
-- Returns sorted results { { name, roll }, ... } (highest first) and winner, or nil.
function Session.SimulateRoll(idx, rngFn, customCandidates)
    local s = Session.active
    local item = s and s.items[idx]
    if not item or item.awardedTo then
        return nil, "No open item."
    end
    local candidates = customCandidates or Session.PickRollCandidates(idx)
    if #candidates < 2 then
        return nil, "Need at least 2 contenders to roll."
    end

    local rand = rngFn or math.random
    local used, rolls = {}, {}
    for _, name in ipairs(candidates) do
        local v = rand(1, 100)
        local guard = 0
        while used[v] and guard < 200 do
            v = rand(1, 100)
            guard = guard + 1
        end
        used[v] = true
        rolls[name] = v
    end
    Session.SetRolls(idx, rolls)

    local results = {}
    for name, val in pairs(item.rolls) do
        results[#results + 1] = { name = name, roll = val }
    end
    table.sort(results, function(a, b)
        if a.roll ~= b.roll then
            return a.roll > b.roll
        end
        return a.name:lower() < b.name:lower()
    end)
    return results, item.rollWinner
end

-- Raid-wide tiebreaker poll -------------------------------------------------

function Session.StartPoll(idx, candidates, duration)
    local s = Session.active
    local item = s and s.items[idx]
    if not item or item.awardedTo then
        return nil, "No open item."
    end
    local list = candidates or Session.PickRollCandidates(idx)
    if #list < 2 then
        return nil, "Need at least 2 contenders for a raid poll."
    end
    local clean = {}
    for _, name in ipairs(list) do
        local n = ns.ShortName(name)
        if n ~= "" then
            clean[#clean + 1] = n
        end
    end
    item.poll = {
        active = true,
        candidates = clean,
        votes = {},
        startedAt = ns.Now(),
        duration = math.max(0, math.floor(tonumber(duration) or 30)),
    }
    return item.poll
end

function Session.CastPollVote(idx, voter, candidate)
    local s = Session.active
    local item = s and s.items[idx]
    local poll = item and item.poll
    if not (poll and poll.active) then
        return false
    end
    local v = ns.ShortName(voter)
    local c = ns.ShortName(candidate)
    if v == "" or c == "" then
        return false
    end
    -- Votes are locked in once cast (no changing).
    if poll.votes[v] ~= nil then
        return false
    end
    local allowed = false
    for _, name in ipairs(poll.candidates) do
        if name == c then
            allowed = true
            break
        end
    end
    if not allowed then
        return false
    end
    poll.votes[v] = c
    return true
end

function Session.ClosePoll(idx)
    local s = Session.active
    local item = s and s.items[idx]
    if item and item.poll then
        item.poll.active = false
        return true
    end
    return false
end

-- Returns { total, leader, rows = { { name, class, count, pct, isLeader, votedByMe }, ... } }
function Session.PollSummary(idx, viewerName)
    local s = Session.active
    local item = s and s.items[idx]
    local poll = item and item.poll
    if not poll then
        return nil
    end
    local counts, total = {}, 0
    for _, cand in pairs(poll.votes) do
        counts[cand] = (counts[cand] or 0) + 1
        total = total + 1
    end
    local maxCount, leader, tiedCount = 0, nil, 0
    for _, name in ipairs(poll.candidates) do
        local c = counts[name] or 0
        if c > maxCount then
            maxCount = c
            leader = name
            tiedCount = 1
        elseif c == maxCount and c > 0 then
            tiedCount = tiedCount + 1
        end
    end
    local viewer = ns.ShortName(viewerName or "")
    local myVote = poll.votes[viewer]
    local hasVoted = (myVote ~= nil)
    -- Standings stay hidden until the viewer locks in their vote or the poll closes.
    local reveal = (not poll.active) or hasVoted
    local rows = {}
    for _, name in ipairs(poll.candidates) do
        local c = counts[name] or 0
        local rosterEntry = s.roster[name]
        rows[#rows + 1] = {
            name = name,
            class = rosterEntry and rosterEntry.class or "PRIEST",
            count = reveal and c or 0,
            pct = (reveal and total > 0) and math.floor((c / total) * 100 + 0.5) or 0,
            frac = (reveal and total > 0) and (c / total) or 0,
            isLeader = reveal and (maxCount > 0 and c == maxCount) or false,
            votedByMe = (myVote == name),
        }
    end
    return {
        active = poll.active,
        total = total,
        hasVoted = hasVoted,
        reveal = reveal,
        leader = (tiedCount == 1) and leader or nil,
        rows = rows,
    }
end

function Session.AllAwarded()
    local s = Session.active
    if not s or #s.items == 0 then
        return false
    end
    for _, item in ipairs(s.items) do
        if not item.awardedTo then
            return false
        end
    end
    return true
end

-- Returns items in active session that player has not yet answered.
function Session.PendingItemsForPlayer(player)
    local s = Session.active
    local out = {}
    if not s then
        return out
    end
    local name = ns.ShortName(player)
    for _, item in ipairs(s.items) do
        if not item.awardedTo and not item.responses[name] then
            out[#out + 1] = item
        end
    end
    return out
end

-- Builds sorted candidate rows for the Council tab.
-- Stable order: active responders by response priority then A-Z (votes never
-- reorder rows while clicking), then waiting / no-addon A-Z, then passed A-Z.
function Session.BuildCandidateRows(idx, viewerName)
    local s = Session.active
    local item = s and s.items[idx]
    if not item then
        return {}
    end
    local voteCounts, votesVisible = Session.CountVotes(idx, viewerName)
    local viewer = ns.ShortName(viewerName or "")
    local myVote = item.votes[viewer]

    local seen, rows = {}, {}
    local function push(name, classToken, hasAddon)
        if seen[name] then
            return
        end
        seen[name] = true
        local resp = item.responses[name]
        local vc = voteCounts[name]
        local group, rank
        if resp and resp.responseId ~= ns.Store.PASS_ID then
            group = 1
            rank = s.responseOrder[resp.responseId] or 500
        elseif not resp then
            group = 2
            rank = hasAddon and 1 or 2
        else
            group = 3
            rank = resp.autoPassed and 2 or 1
        end
        rows[#rows + 1] = {
            name = name,
            class = classToken or "PRIEST",
            hasAddon = hasAddon or (resp ~= nil),
            response = resp,
            votes = vc and vc.count or 0,
            voters = vc and vc.voters or {},
            votesVisible = votesVisible,
            votedByMe = (myVote == name),
            roll = item.rolls and item.rolls[name] or nil,
            isRollWinner = (item.rollWinner ~= nil and item.rollWinner == name),
            isWinner = (item.awardedTo == name),
            group = group,
            rank = rank,
        }
    end

    for name, m in pairs(s.roster) do
        push(name, m.class, m.hasAddon)
    end
    for name in pairs(item.responses) do
        push(name, "PRIEST", true)
    end

    table.sort(rows, function(a, b)
        if a.isWinner ~= b.isWinner then
            return a.isWinner
        end
        if a.group ~= b.group then
            return a.group < b.group
        end
        if a.rank ~= b.rank then
            return a.rank < b.rank
        end
        return a.name:lower() < b.name:lower()
    end)

    return rows
end
