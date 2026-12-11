local _, ns = ...

-- Active loot council session state: items, candidate responses, 1-click
-- council votes (with Blind Voting visibility), and awards. Pure Lua.
local Session = {}
ns.Session = Session

Session.active = nil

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
        isMock = opts.isMock == true,
    }
    return Session.active
end

function Session.End()
    Session.active = nil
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
