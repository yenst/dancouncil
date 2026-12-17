-- Pure Lua 5.1 unit tests for Dancouncil's UI-free core modules.
-- Run from repo root: lua5.1 tests/run.lua

local passed, failed = 0, 0

local function assertEq(actual, expected, msg)
    if actual ~= expected then
        failed = failed + 1
        io.stderr:write(string.format("FAIL: %s\n  expected: %s\n  actual:   %s\n",
            msg or "assertEq", tostring(expected), tostring(actual)))
    else
        passed = passed + 1
    end
end

local function assertTrue(cond, msg)
    if not cond then
        failed = failed + 1
        io.stderr:write("FAIL: " .. (msg or "assertTrue") .. "\n")
    else
        passed = passed + 1
    end
end

local function loadModule(path, ns)
    local chunk, err = loadfile(path)
    assert(chunk, err)
    chunk("Dancouncil", ns)
end

local function newEnv()
    local ns = {}
    loadModule("Init.lua", ns)
    loadModule("Store.lua", ns)
    loadModule("AutoPass.lua", ns)
    loadModule("AutoInvite.lua", ns)
    loadModule("Session.lua", ns)
    loadModule("Roulette.lua", ns)
    loadModule("Sync.lua", ns)
    return ns
end

-- 1. Init helpers -----------------------------------------------------------
do
    local ns = newEnv()
    local oldClass = _G.UnitClass
    _G.UnitClass = function() return "Magier", "MAGE" end
    assertEq(ns.UnitClassToken("player"), "MAGE", "Use class token independently of client language")
    _G.UnitClass = oldClass
    assertEq(ns.ShortName("Aldric Vance-Forever"), "Aldric Vance", "ShortName strips realm preserving Forever last name")
    assertEq(ns.ShortName("  Mira Vane  "), "Mira Vane", "ShortName trims whitespace")
    assertEq(ns.ItemIDFromLink("|cffa335ee|Hitem:19379::::::::60:::::::|h[Neltharion's Tear]|h|r"), 19379, "ItemIDFromLink parses link")
    assertEq(ns.ItemNameFromLink("|cffa335ee|Hitem:19379::::::::60:::::::|h[Neltharion's Tear]|h|r"), "Neltharion's Tear", "ItemNameFromLink extracts name")
    local link = "|cnIQ4:|Hitem:19372::::::::60:::::::|h[Helm of Endless Rage]|h|r"
    local id, original = ns.ParseManualItem("  " .. link .. " ")
    assertEq(id, 19372, "Read item ID from a named-color chat link")
    assertEq(original, link, "Keep link details when parsing a manual item")
    assertEq(ns.ParseManualItem("19372"), 19372, "Allow a bare item ID")
    assertEq(ns.ParseManualItem("item:19372"), 19372, "Allow an item ID with item prefix")
    assertEq(ns.ParseManualItem(""), nil, "Empty input cannot stage loot")
    assertEq(ns.ParseManualItem("0"), nil, "Reject zero ID")
    assertEq(ns.ParseManualItem(link .. " " .. link), nil, "Require a single linked item")
    assertEq(ns.ParseManualItem("|Hspell:123|h[Test]|h"), nil, "Skip non-item links")
    assertEq(ns.Djb2("hello"), ns.Djb2("hello"), "Djb2 deterministic")
    assertEq(#ns.Djb2("hello"), 8, "Djb2 8 hex chars")
    assertEq(ns.ColorToHex({ 0.24, 0.86, 0.48 }), "3ddb7a", "ColorToHex rounds RGB")
    local rgb = ns.HexToColor("f0b946")
    assertTrue(rgb[1] > 0.9 and rgb[2] > 0.7 and rgb[3] < 0.3, "HexToColor decodes hex")

    _G.UnitName = function() return "Dan", "ForeverRealm" end
    _G.UnitGUID = function() return "Player-1-0001" end
    assertEq(ns.UnitFullName("player"), "Dan", "UnitFullName ignores 2nd realm return from UnitName")
    ns.RegisterUnitGUID("Player-1-0001", "Dan Pal-ForeverRealm")
    assertEq(ns.UnitFullName("player"), "Dan Pal", "UnitFullName resolves Forever First Last name via GUID map")
    _G.UnitName = nil
    _G.UnitGUID = nil
end

-- Local roulette preferences -----------------------------------------------
do
    local ns = newEnv()
    local db = ns.Store.Init({ version = 2, settings = {} })
    assertEq(db.settings.gnomeMode, false, "Existing players keep the original dancers")
    db.settings.gnomeMode = true
    assertTrue(ns.Store.Init(ns.DeepCopy(db)).settings.gnomeMode, "Gnome mode survives reload")
    assertEq(ns.Store.Setup().gnomeMode, nil, "Dancers are a personal preference")
end

-- Personal whisper invites --------------------------------------------------
do
    local ns = newEnv()
    local db = ns.Store.Init({ version = 2, settings = { autoPass = true } })
    assertEq(db.settings.inviteKeyword, "", "Existing profiles default to no whisper invites")
    assertTrue(db.settings.autoPass, "Adding the keyword preserves other settings")
    assertTrue(not ns.AutoInvite.Matches("  ", " "), "Blank keyword stays disabled")
    ns.AutoInvite.SetKeyword("  Raid+  ")
    local saved = ns.Store.Init(ns.DeepCopy(db))
    assertEq(saved.settings.inviteKeyword, "Raid+", "Trimmed personal keyword persists")
    assertEq(ns.Store.Setup().inviteKeyword, nil, "Whisper keyword stays out of guild setup")
    assertTrue(ns.AutoInvite.Matches(saved.settings.inviteKeyword, "  rAiD+ "), "Match ignores case and padding")
    assertTrue(not ns.AutoInvite.Matches("raid+", "raidd"), "Keyword punctuation is literal")
    assertTrue(not ns.AutoInvite.Matches("raid", "raid please"), "Only the whole whisper matches")
    ns.AutoInvite.SetKeyword("  ")
    assertTrue(not ns.AutoInvite.Matches(saved.settings.inviteKeyword, "Raid+"), "Clearing disables invites")
end

-- 2. Store: Setup, Council permissions, History & Tombstones ----------------
do
    local ns = newEnv()
    local oldV1 = { version = 1, legacyStuff = true }
    local db = ns.Store.Init(oldV1)
    assertEq(db.version, 2, "Legacy v1 DB replaced cleanly with v2")
    assertEq(db.legacyStuff, nil, "Legacy keys wiped")
    assertEq(db.settings.autoPass, false, "Auto-Pass disabled by default")

    local g = ns.Store.Guild("Test Guild")
    assertEq(#g.setup.responses, 4, "Default 4 response options")
    assertEq(g.setup.councilRank, 1, "Default council rank threshold is Officer+ (1)")
    assertEq(g.setup.timeout, 60, "Default timeout is 60s")
    assertEq(#g.setup.deRaiders, 0, "Default DE raiders queue empty")
    assertEq(g.setup.autoDeQuality, 0, "Default Auto-DE quality off (0)")

    -- Commit setup edit
    g.setup.councilMembers = { "Zara Kestrel", "Aldric Vance", "aldrIC vance" }
    g.setup.blindVoting = true
    ns.Store.CommitSetup(g.setup, "Aldric Vance", function() return 1000 end)
    assertEq(#g.setup.councilMembers, 2, "CommitSetup deduplicates case-insensitively")
    assertEq(g.setup.councilMembers[1], "Aldric Vance", "CommitSetup sorts council members")
    assertEq(g.setup.stamp, 1000, "CommitSetup stamps edit")

    -- Council & editor permissions (strictly GM rank 0 & max rank - 1 = rank 1)
    assertTrue(ns.Store.IsCouncilMember(g.setup, "Aldric Vance", 3, nil), "Named player is council")
    assertTrue(ns.Store.IsCouncilMember(g.setup, "Random Officer", 1, nil), "Rank <= threshold is council")
    assertTrue(not ns.Store.IsCouncilMember(g.setup, "Regular Raider", 2, nil), "Rank > threshold not council")
    assertTrue(ns.Store.IsCouncilMember(g.setup, "Regular Raider", 2, "Regular Raider"), "Active ML always counts as council")
    assertTrue(ns.Store.CanEditSetup(0), "GM (rank 0) can edit setup")
    assertTrue(ns.Store.CanEditSetup(1), "Max rank - 1 (rank 1) can edit setup")
    assertTrue(not ns.Store.CanEditSetup(2), "Rank 2 cannot edit guild setup")
    assertTrue(not ns.Store.CanEditSetup(3), "Rank 3 cannot edit guild setup")
    assertTrue(not ns.Store.CanEditSetup(nil), "Unknown rank cannot edit guild setup")

    -- ApplySyncedSetup newer wins, older rejected, tampered hash rejected
    local newer = ns.DeepCopy(g.setup)
    newer.blindVoting = false
    newer.stamp = 2000
    newer.hash = ns.Store.HashSetup(newer)
    assertTrue(ns.Store.ApplySyncedSetup(g, newer), "Newer synced setup applied")
    assertEq(g.setup.blindVoting, false, "Setup value updated")

    local older = ns.DeepCopy(g.setup)
    older.blindVoting = true
    older.stamp = 1500
    older.hash = ns.Store.HashSetup(older)
    assertTrue(not ns.Store.ApplySyncedSetup(g, older), "Older synced setup ignored")

    local tampered = ns.DeepCopy(g.setup)
    tampered.blindVoting = true
    tampered.stamp = 3000
    tampered.hash = "deadbeef"
    assertTrue(not ns.Store.ApplySyncedSetup(g, tampered), "Tampered hash rejected")

    -- History add, deduplicate, search, CSV, tombstone, mock cleanup
    assertTrue(ns.Store.AddHistoryEntry(g, {
        id = "e1", time = 1700000000, itemID = 19379, itemName = "Neltharion's Tear",
        winner = "Talia Crest", winnerClass = "MAGE", response = "BiS", responseColor = "3ddc7a",
        boss = "Nefarian", note = "Prio 1", ml = "Aldric Vance",
    }), "AddHistoryEntry stores entry")
    assertTrue(not ns.Store.AddHistoryEntry(g, { id = "e1", time = 1700000000, itemID = 19379 }), "Duplicate ID ignored")

    assertTrue(ns.Store.AddHistoryEntry(g, {
        id = "m1", time = 1700000100, itemID = 19372, itemName = "Helm of Endless Rage",
        winner = "Soren Hale", winnerClass = "WARRIOR", response = "Upgrade", responseColor = "4ea8f5",
        boss = "Vaelastrasz", mock = true,
    }), "Add mock history entry")

    assertEq(#ns.Store.SortedHistory(g, "talia"), 1, "Search filters by winner")
    assertEq(#ns.Store.SortedHistory(g, "vael"), 1, "Search filters by boss")

    local legacy = ns.Sync.DecodeHistoryEntry(ns.Sync.EncodeHistoryEntry({
        id = "old-de", itemName = "Old Shard", response = "Disenchant", note = "Auto-DE",
    }))
    ns.Store.AddHistoryEntry(g, legacy)
    assertEq(#ns.Store.SortedHistory(g, "Old Shard"), 0, "Older clients' automatic DE transfers stay hidden")
    assertTrue(g.history["old-de"] and not g.tombstones["old-de"], "Filtering does not delete shared records")
    local csv = ns.Store.ToCSV(ns.Store.SortedHistory(g))
    assertTrue(not csv:find("Old Shard", 1, true), "Auto-DE is excluded from history exports")
    assertTrue(csv:find("Neltharion's Tear", 1, true) ~= nil, "CSV includes item name")
    assertTrue(csv:find("Date,Boss,Item,ItemID,Winner", 1, true) ~= nil, "CSV has header")

    -- Tombstone deletes and blocks re-insertion
    assertTrue(ns.Store.DeleteHistoryEntry(g, "e1", 1700000500), "DeleteHistoryEntry removes entry")
    assertEq(g.history["e1"], nil, "Entry removed from history")
    assertEq(g.tombstones["e1"], 1700000500, "Tombstone recorded")
    assertTrue(not ns.Store.AddHistoryEntry(g, { id = "e1", time = 1700000000, itemID = 19379 }), "Tombstoned ID cannot be re-added")

    -- ClearMockHistory removes mock entries without touching real entries
    ns.Store.AddHistoryEntry(g, { id = "real1", time = 1700000200, itemID = 19382, itemName = "Pure Elementium Band", winner = "Mira Vane" })
    assertEq(ns.Store.ClearMockHistory(g), 1, "ClearMockHistory removes only mock entries")
    assertTrue(g.history["real1"] ~= nil, "Real history entry preserved")

    -- Infinite history retention (no pruning past 500)
    local gInf = ns.Store.Guild("Infinite Guild")
    for i = 1, 600 do
        ns.Store.AddHistoryEntry(gInf, { id = "inf-" .. i, time = 1000 + i, itemID = 19000 + i, itemName = "Item " .. i, winner = "Player" })
    end
    local infCount = #ns.Store.SortedHistory(gInf)
    assertEq(infCount, 600, "History retains unlimited entries without pruning")
end

-- 3. AutoPass ---------------------------------------------------------------
do
    local ns = newEnv()
    local plate = { typeID = 4, subTypeID = 4, equipLoc = "INVTYPE_HEAD" }
    local wand = { typeID = 2, subTypeID = 19, equipLoc = "INVTYPE_RANGEDRIGHT" }
    local ring = { typeID = 4, subTypeID = 0, equipLoc = "INVTYPE_FINGER" }
    local cloak = { typeID = 4, subTypeID = 1, equipLoc = "INVTYPE_CLOAK" }

    assertTrue(ns.AutoPass.ShouldPass(plate, "MAGE", true), "Mage auto-passes Plate")
    assertTrue(not ns.AutoPass.ShouldPass(plate, "WARRIOR", true), "Warrior does not auto-pass Plate")
    assertTrue(ns.AutoPass.ShouldPass(wand, "WARRIOR", true), "Warrior auto-passes Wand")
    assertTrue(not ns.AutoPass.ShouldPass(wand, "PRIEST", true), "Priest does not auto-pass Wand")
    assertTrue(not ns.AutoPass.ShouldPass(ring, "MAGE", true), "Ring never auto-passed")
    assertTrue(not ns.AutoPass.ShouldPass(cloak, "WARRIOR", true), "Cloak never auto-passed")
    assertTrue(not ns.AutoPass.ShouldPass(plate, "MAGE", false), "Disabled auto-pass never passes")
end

-- Session announcements -----------------------------------------------------
do
    local ns = newEnv()
    local a = "|cffa335ee|Hitem:278519::::::::60:::::::|h[Votive Ring]|h|r"
    local b = "|cffa335ee|Hitem:278207::::::::60:::::::|h[Ironoak Breastplate]|h|r"
    local items = { { link = a }, { link = b }, { link = a }, { link = b } }
    assertTrue(ns.Session.DropsAlreadyLinked(items, { items[2], items[1], items[3] }),
        "Reordered remaining drops were already announced")
    assertTrue(not ns.Session.DropsAlreadyLinked({ items[1], items[2] }, items),
        "An extra copy is new loot")
    local variant = { link = a:gsub(":60:", ":59:") }
    assertTrue(not ns.Session.DropsAlreadyLinked(items, { variant }),
        "A different link for the same item ID is new loot")
    local lines = ns.Session.LootChatLines(items)
    assertEq(#lines, 2, "Split a full chat line before the next hyperlink")
    assertEq(lines[1], "[Dancouncil] " .. a .. " " .. b .. " " .. a, "Keep drop order and duplicate items")
    assertEq(lines[2], "[Dancouncil] " .. b, "Continuation retains the complete link")
    assertTrue(#lines[1] <= 255 and #lines[2] <= 255, "Chat lines fit the byte limit")
    assertEq(#ns.Session.LootChatLines({}), 0, "No message without loot")
    local fallback = ns.Session.LootChatLines({ { link = "item:42", name = "Uncached item" } })
    assertEq(fallback[1], "[Dancouncil] Uncached item", "Never post a bare item string")
end

-- 4. Session & Blind Voting -------------------------------------------------
do
    local ns = newEnv()
    ns.Store.Init()
    local s = ns.Session.Start({
        id = "s1",
        ml = "Aldric Vance",
        boss = "Nefarian",
        blindVoting = true,
        roster = {
            { name = "Aldric Vance", class = "WARRIOR", hasAddon = true },
            { name = "Talia Crest", class = "MAGE", hasAddon = true },
            { name = "Mira Vane", class = "PRIEST", hasAddon = true },
            { name = "Dax Ember", class = "SHAMAN", hasAddon = false },
        },
        items = {
            { itemID = 19379, name = "Neltharion's Tear", quality = 4, ilvl = 83 },
        },
    })
    assertEq(#s.items, 1, "Session started with 1 item")
    assertEq(#ns.Session.PendingItemsForPlayer("Talia Crest"), 1, "Item pending for Talia")

    ns.Session.RecordResponse(1, "Talia Crest", { responseId = "bis", note = "Prio", gear1 = "item:12930", gear1Ilvl = 60 })
    ns.Session.RecordResponse(1, "Mira Vane", { responseId = "minor", note = "" })
    ns.Session.RecordResponse(1, "Aldric Vance", { responseId = "pass", autoPassed = true })
    assertEq(#ns.Session.PendingItemsForPlayer("Talia Crest"), 0, "No longer pending after response")

    -- Blind voting: Soren casts a vote; Aldric hasn't voted yet so votes are hidden
    ns.Session.ToggleVote(1, "Soren Hale", "Talia Crest")
    local countsHidden, visibleBefore = ns.Session.CountVotes(1, "Aldric Vance")
    assertTrue(not visibleBefore, "Blind voting hides other votes before viewer votes")
    assertEq(countsHidden["Talia Crest"], nil, "Hidden vote not counted for unvoted viewer")

    -- Once Aldric votes, all votes reveal
    ns.Session.ToggleVote(1, "Aldric Vance", "Talia Crest")
    local countsShown, visibleAfter = ns.Session.CountVotes(1, "Aldric Vance")
    assertTrue(visibleAfter, "Blind voting reveals once viewer casts a vote")
    assertEq(countsShown["Talia Crest"].count, 2, "Both votes visible")

    -- Clicking same candidate again removes vote
    assertEq(ns.Session.ToggleVote(1, "Aldric Vance", "Talia Crest"), nil, "ToggleVote unvotes on second click")

    -- Row ordering: BiS A-Z > Minor A-Z > No addon > Auto-Pass (voting does not reorder!)
    ns.Session.RecordResponse(1, "Bram Oakhart", { responseId = "bis", note = "" })
    ns.Session.ToggleVote(1, "Soren Hale", "Talia Crest") -- Talia has more votes than Bram
    local rows = ns.Session.BuildCandidateRows(1, "Soren Hale")
    assertEq(rows[1].name, "Bram Oakhart", "Same option stays A-Z even when Talia has more votes")
    assertEq(rows[2].name, "Talia Crest", "Talia stays second alphabetically in BiS")
    assertEq(rows[3].name, "Mira Vane", "Minor sorted after BiS")
    assertEq(rows[4].name, "Dax Ember", "Waiting/No-addon sorted before Pass")
    assertEq(rows[5].name, "Aldric Vance", "Auto-pass sorted last")

    -- Tiebreaker roll: picks tied vote leaders first, else top response tier, guarantees unique rolls
    ns.Session.ToggleVote(1, "Mira Vane", "Bram Oakhart") -- now Bram=1, Talia=1 (tied!)
    local tiedPicks = ns.Session.PickRollCandidates(1)
    assertEq(#tiedPicks, 2, "PickRollCandidates picks 2 tied vote leaders")
    assertEq(tiedPicks[1], "Bram Oakhart", "Tied pick #1")
    assertEq(tiedPicks[2], "Talia Crest", "Tied pick #2")

    local seq, seqIdx = { 50, 50, 88 }, 0
    local results, rollWinner = ns.Session.SimulateRoll(1, function()
        seqIdx = seqIdx + 1
        return seq[seqIdx]
    end)
    assertEq(#results, 2, "SimulateRoll produces 2 results")
    assertEq(rollWinner, "Talia Crest", "Higher unique roll wins tiebreaker")
    assertEq(results[1].roll, 88, "Duplicate 50 re-rolled cleanly to 88")
    assertEq(results[2].roll, 50, "Second roll is 50")

    -- AllResponders lists all non-Pass responders + Waiting/No-addon/voted raiders (Bram, Talia, Mira, Dax)
    local allResp = ns.Session.AllResponders(1)
    assertEq(#allResp, 4, "AllResponders returns all non-Pass responders plus Waiting/No-addon raiders")
    local customRes, customWin = ns.Session.SimulateRoll(1, function() return 70 end, { "Bram Oakhart", "Mira Vane" })
    assertEq(#customRes, 2, "SimulateRoll accepts custom 2-player subset across tiers")
    assertTrue(customWin == "Bram Oakhart" or customWin == "Mira Vane", "Custom subset roll chooses from picked players")

    local tickets = { "Talia Crest", "Dax Ember" }
    local spin = ns.Session.Spin(1, tickets, function(lo, hi)
        if lo == 10 then
            assertEq(hi, 20, "Spin duration upper bound")
            return hi
        end
        assertEq(lo, 1, "Roulette starts at ticket one")
        assertEq(hi, 2, "One ticket per selected player")
        return hi
    end)
    assertEq(spin.duration, 20, "Longest spin")
    local quick = ns.Session.Spin(1, tickets, function(lo) return lo end)
    assertEq(quick.duration, 10, "Shortest spin")
    assertEq(spin.winner, "Dax Ember", "No-addon player can win over vote leaders")
    assertEq(s.items[1].rollWinner, customWin, "Casino preserves tiebreaker")
    assertEq(s.items[1].awardedTo, nil, "Spin never awards")
    assertEq(ns.Session.Spin(1, { tickets[1], tickets[1] }), nil, "No duplicate tickets")
    assertEq(ns.Session.Spin(1, { tickets[1], "Aldric Vance" }), nil, "No auto-passes")
    assertEq(ns.Session.Spin(1, { tickets[1], "Unknown" }), nil, "No non-raiders")
    assertEq(ns.Session.Spin(1, { tickets[1] }), nil, "Need two tickets")

    -- Raid-wide tiebreaker poll (locked vote + hidden standings until voted or closed)
    local poll = ns.Session.StartPoll(1, nil, 30)
    assertTrue(poll ~= nil and #poll.candidates == 2, "StartPoll picks the 2 tied contenders")
    assertTrue(ns.Session.CastPollVote(1, "Voter1", "Talia Crest"), "Poll vote 1 recorded")
    assertTrue(not ns.Session.CastPollVote(1, "Voter1", "Bram Oakhart"), "Poll vote locks in (cannot change vote)")
    assertTrue(ns.Session.CastPollVote(1, "Voter2", "Talia Crest"), "Poll vote 2 recorded")
    assertTrue(ns.Session.CastPollVote(1, "Voter3", "Bram Oakhart"), "Poll vote 3 recorded")
    assertTrue(not ns.Session.CastPollVote(1, "Voter4", "Nobody"), "Poll rejects non-contender vote")

    local hiddenSum = ns.Session.PollSummary(1, "UnvotedRaider")
    assertEq(hiddenSum.reveal, false, "Standings hidden before viewer votes")
    assertEq(hiddenSum.rows[2].count, 0, "Hidden standing masks vote count")
    assertEq(hiddenSum.rows[2].pct, 0, "Hidden standing masks percentage")

    local summary = ns.Session.PollSummary(1, "Voter1")
    assertEq(summary.reveal, true, "Standings reveal after viewer votes")
    assertEq(summary.total, 3, "Poll total votes is 3")
    assertEq(summary.leader, "Talia Crest", "Poll leader is Talia Crest")
    assertEq(summary.rows[2].pct, 67, "Talia has 67% of votes")
    assertTrue(summary.rows[2].votedByMe, "Marks viewer's own vote")
    ns.Session.ClosePoll(1)
    assertEq(ns.Session.PollSummary(1, "UnvotedRaider").reveal, true, "Standings reveal to everyone once closed")
    assertTrue(not ns.Session.CastPollVote(1, "Voter4", "Bram Oakhart"), "Closed poll rejects new votes")

    -- Awarding reveals blind votes to everyone
    ns.Session.MarkAwarded(1, "Talia Crest", "BiS", 1700001000)
    assertTrue(ns.Session.CanSeeVotes(1, "Aldric Vance"), "Awarded item reveals blind votes")
    assertEq(ns.Session.Spin(1, tickets), nil, "No spins after award")
    assertTrue(ns.Session.AllAwarded(), "AllAwarded returns true when all items awarded")
end

-- 5. Sync: Marketplace-style two-peer GUILD gossip & RAID session wire ------
do
    local peerA = newEnv()
    local peerB = newEnv()

    -- Shared mock guild environment for A and B
    local function bindPeer(ns, name)
        ns.Store.Init()
        ns.Sync.LearnSelf(name)
        ns.Store.ActiveGuildKey = function() return "Order of the Lion" end
    end
    bindPeer(peerA, "Aldric Vance")
    bindPeer(peerB, "Talia Crest")

    -- Immediate synchronous timer & bus connecting A <-> B
    local bus = {}
    local function deliver(fromName, prefix, text, channel)
        bus[#bus + 1] = { from = fromName, prefix = prefix, text = text, channel = channel }
        assertTrue(#text <= 250, "Wire line <= 250 bytes: " .. text)
    end
    peerA.Sync.SetSender(function(p, t, c) deliver("Aldric Vance", p, t, c); return true end)
    peerB.Sync.SetSender(function(p, t, c) deliver("Talia Crest", p, t, c); return true end)
    peerA.Sync.SetTimer(function(_, fn) fn() end)
    peerB.Sync.SetTimer(function(_, fn) fn() end)

    local function flushBus()
        local guard = 0
        while #bus > 0 and guard < 200 do
            guard = guard + 1
            local msg = table.remove(bus, 1)
            peerA.Sync.OnAddonMessage(msg.prefix, msg.text, msg.channel, msg.from)
            peerB.Sync.OnAddonMessage(msg.prefix, msg.text, msg.channel, msg.from)
        end
    end

    -- Peer A modifies guild setup, adds 2 history entries, and tombstones 1
    local gA = peerA.Store.Guild()
    gA.setup.councilRank = 0
    gA.setup.councilMembers = { "Aldric Vance", "Mira Vane" }
    gA.setup.responses[1].label = "Mega BiS"
    gA.setup.blindVoting = true
    gA.setup.timeout = 45
    gA.setup.deRaiders = { "Zara Kestrel", "Aldric Vance", "zara kestrel" }
    gA.setup.autoDeQuality = 3
    peerA.Store.CommitSetup(gA.setup, "Aldric Vance", function() return 5000 end)
    assertEq(#gA.setup.deRaiders, 2, "CommitSetup deduplicates DE raiders")
    assertEq(gA.setup.deRaiders[1], "Zara Kestrel", "DE queue preserves priority order (not alphabetical)")

    peerA.Store.AddHistoryEntry(gA, {
        id = "h1", time = 4900, itemID = 19379, itemQuality = 5, itemName = "Neltharion's Tear",
        winner = "Talia Crest", winnerClass = "MAGE", response = "Mega BiS", responseColor = "3ddc7a",
        boss = "Nefarian", note = "Grats!", ml = "Aldric Vance",
    })
    peerA.Store.AddHistoryEntry(gA, {
        id = "h2", time = 4950, itemID = 19372, itemName = "Helm of Endless Rage",
        winner = "Soren Hale", winnerClass = "WARRIOR", response = "Upgrade", responseColor = "4ea8f5",
        boss = "Nefarian", ml = "Aldric Vance",
    })

    -- Peer B already has h2 (stale) and an entry h3 that A doesn't have yet
    local gB = peerB.Store.Guild()
    peerB.Store.AddHistoryEntry(gB, {
        id = "h2", time = 4950, itemID = 19372, itemName = "Helm of Endless Rage",
        winner = "Soren Hale", winnerClass = "WARRIOR", response = "Upgrade", responseColor = "4ea8f5",
        boss = "Nefarian", ml = "Aldric Vance",
    })
    peerB.Store.AddHistoryEntry(gB, {
        id = "h3", time = 4980, itemID = 19382, itemName = "Pure Elementium Band",
        winner = "Mira Vane", winnerClass = "PRIEST", response = "BiS", responseColor = "3ddc7a",
        boss = "Nefarian", ml = "Soren Hale",
    })
    -- Peer A deletes h2 -> tombstone must propagate to Peer B!
    peerA.Store.DeleteHistoryEntry(gA, "h2", 5010)

    -- Peer B logs in and sends Hello (H) -> full bidirectional convergence!
    peerB.Sync.SendHello()
    flushBus()

    assertEq(gB.setup.hash, gA.setup.hash, "Peer B converged on Peer A's Guild Setup")
    assertEq(gB.setup.responses[1].label, "Mega BiS", "Custom response option synced")
    assertEq(gB.setup.blindVoting, true, "Blind voting toggle synced")
    assertEq(gB.setup.timeout, 45, "Response timeout synced")
    assertEq(#gB.setup.deRaiders, 2, "DE raiders queue synced")
    assertEq(gB.setup.deRaiders[1], "Zara Kestrel", "DE queue priority #1 preserved over sync")
    assertEq(gB.setup.deRaiders[2], "Aldric Vance", "DE queue priority #2 preserved over sync")
    assertEq(gB.setup.autoDeQuality, 3, "Auto-DE quality threshold synced")
    assertEq(#gB.setup.councilMembers, 2, "Council members synced")

    assertTrue(gB.history["h1"] ~= nil, "Peer B received h1 from Peer A")
    assertEq(gB.history["h1"].itemQuality, 5, "History itemQuality synced")
    assertEq(gB.history["h2"], nil, "Peer B deleted h2 via Peer A's tombstone")
    assertTrue(gB.tombstones["h2"] ~= nil, "Peer B stored tombstone for h2")
    assertTrue(gA.history["h3"] ~= nil, "Peer A received h3 from Peer B")
    assertEq(peerA.Sync.HistoryDigest(gA), peerB.Sync.HistoryDigest(gB), "History digests match identically after gossip")

    -- Forever hello-echo self-learning
    local peerC = newEnv()
    peerC.Store.Init()
    peerC.Store.ActiveGuildKey = function() return "Order of the Lion" end
    local echo = string.format("H:2:%s:0:%s:%s", peerC.Store.Setup().hash, peerC.Sync.code, peerC.Sync.HistoryDigest(peerC.Store.Guild()))
    peerC.Sync.OnAddonMessage(peerC.Sync.PREFIX, echo, "GUILD", "Billy Joel-Forever")
    assertEq(peerC.Sync.selfName, "Billy Joel", "Hello echo teaches Forever full name")

    -- Live RAID session round-trip (Peer A starts -> Peer B receives, responds -> Peer A votes & awards)
    local sessionA = peerA.Session.Start({
        id = "raid-1",
        ml = "Aldric Vance",
        boss = "Chromaggus",
        blindVoting = false,
        responses = gA.setup.responses,
        items = { { itemID = 19352, name = "Chromatically Tempered Sword", quality = 4, ilvl = 77, equipLoc = "INVTYPE_WEAPON", typeID = 2, subTypeID = 7 } },
    })
    for _, line in ipairs(peerA.Sync.EncodeSessionStart(sessionA)) do
        peerB.Sync.OnAddonMessage(peerB.Sync.PREFIX, line, "RAID", "Aldric Vance")
    end
    assertTrue(peerB.Session.active ~= nil, "Peer B received live session")
    assertEq(peerB.Session.active.boss, "Chromaggus", "Boss name transmitted")

    local rpLine = peerB.Sync.EncodeResponse("raid-1", 1, { responseId = "bis", note = "Need MH", gear1 = "item:17075", gear1Ilvl = 66 })
    peerA.Sync.OnAddonMessage(peerA.Sync.PREFIX, rpLine, "RAID", "Talia Crest")
    assertEq(peerA.Session.active.items[1].responses["Talia Crest"].note, "Need MH", "Response received by ML")

    local vtLine = peerA.Sync.EncodeVote("raid-1", 1, "Talia Crest")
    peerB.Sync.OnAddonMessage(peerB.Sync.PREFIX, vtLine, "RAID", "Aldric Vance")
    assertEq(peerB.Session.active.items[1].votes["Aldric Vance"], "Talia Crest", "Vote received by peer")

    local names = {}
    for i = 1, 40 do names[i] = "Raider Longsurname" .. i end
    local packets = peerA.Sync.EncodeSpin("raid-1", 1, { names = names, ticket = 39, serial = 1, duration = 18, startedAt = 1234 })
    local function receive(line, sender)
        peerB.Sync.OnAddonMessage(peerB.Sync.PREFIX, line, "RAID", sender)
    end
    local remote = peerB.Session.GetItem(1)
    assertTrue(#packets > 1, "Full raid split into packets")
    for _, line in ipairs(packets) do
        assertTrue(#line <= 250, "Casino wire limit")
        receive(line, "Soren Hale")
    end
    assertEq(remote.spin, nil, "Reject non-ML spin")
    for i = #packets, 2, -1 do
        receive(packets[i], "Aldric Vance")
        receive(packets[i], "Aldric Vance")
    end
    assertEq(remote.spin, nil, "Incomplete draw stays hidden despite duplicate chunks")
    receive(packets[1], "Aldric Vance")
    local original = remote.spin
    assertEq(original.duration, 18, "Peers receive the ML duration")
    assertEq(original.startedAt, 1234, "Peers receive shared start time")
    assertEq(original.winner, names[39], "Reordered raid draw resolves to ML winner")
    assertEq(table.concat(original.names), table.concat(names), "Exact ticket order")
    for _, line in ipairs(packets) do receive(line, "Aldric Vance") end
    assertEq(remote.spin, original, "Ignore replayed spin")

    local reactions = {}
    peerB.RouletteWindow = { Slam = function(sender, x, y)
        reactions[#reactions + 1] = { sender = sender, x = x, y = y }
    end }
    peerB.Session.active.spinning = original
    local isRaid = IsInRaid
    IsInRaid = function() return true end
    peerA.Sync.BroadcastSlam("raid-1", original.serial, -183, 0)
    peerA.Sync.BroadcastSlam("raid-1", original.serial)
    IsInRaid = isRaid
    flushBus()
    assertEq(reactions[1].sender, "Aldric Vance", "Table slam uses the group sender")
    assertEq(reactions[1].x, -183, "Aimed slam shares signed horizontal position")
    assertEq(reactions[1].y, 0, "Aimed slam preserves zero")
    assertEq(reactions[2].x, nil, "Legacy slams have no coordinates")
    receive("TS:2:raid-1:1:0:-240", "Soren Hale")
    receive("TS:2:raid-1:1:240:50", "Soren Hale")
    receive("TS:2:raid-1:1:50", "Soren Hale")
    receive("TS:2:raid-1:1", "Talia Crest")
    receive("TS:2:raid-1:2", "Soren Hale")
    receive("TS:2:raid-2:1", "Soren Hale")
    peerB.Session.active.spinning = nil
    receive("TS:2:raid-1:1", "Soren Hale")
    assertEq(#reactions, 2, "Reject echoes, invalid points and reactions outside the active draw")
    peerB.RouletteWindow = nil

    local awLine = peerA.Sync.EncodeAward("raid-1", 1, "Talia Crest", "Mega BiS", 5100)
    peerB.Sync.OnAddonMessage(peerB.Sync.PREFIX, awLine, "RAID", "Aldric Vance")
    assertEq(peerB.Session.active.items[1].awardedTo, "Talia Crest", "Award received by peer")

    -- Sync tiebreaker rolls over RL wire message
    for _, rlLine in ipairs(peerA.Sync.EncodeRolls("raid-1", 1, { ["Aldric Vance"] = 41, ["Talia Crest"] = 94 })) do
        peerB.Sync.OnAddonMessage(peerB.Sync.PREFIX, rlLine, "RAID", "Aldric Vance")
    end
    assertEq(peerB.Session.active.items[1].rolls["Talia Crest"], 94, "Synced tiebreaker roll received by peer")
    assertEq(peerB.Session.active.items[1].rollWinner, "Talia Crest", "Synced tiebreaker roll winner computed")

    -- Sync Raid Poll start, vote, and close over PS/PV/PE
    peerB.Session.active.items[1].awardedTo = nil
    peerB.Sync.OnAddonMessage(peerB.Sync.PREFIX, peerA.Sync.EncodePollStart("raid-1", 1, 30, { "Aldric Vance", "Talia Crest" }), "RAID", "Aldric Vance")
    assertTrue(peerB.Session.active.items[1].poll ~= nil and peerB.Session.active.items[1].poll.active, "Peer B received Raid Poll start")
    peerB.Sync.OnAddonMessage(peerB.Sync.PREFIX, peerA.Sync.EncodePollVote("raid-1", 1, "Talia Crest"), "RAID", "Soren Hale")
    assertEq(peerB.Session.PollSummary(1).leader, "Talia Crest", "Peer B received live Raid Poll vote")
    peerB.Sync.OnAddonMessage(peerB.Sync.PREFIX, peerA.Sync.EncodePollEnd("raid-1", 1), "RAID", "Aldric Vance")
    assertTrue(not peerB.Session.active.items[1].poll.active, "Peer B received Raid Poll close")

    -- Sync ML right-click re-choose (RR) and override response (RO)
    peerB.Sync.OnAddonMessage(peerB.Sync.PREFIX, peerA.Sync.EncodeOverrideResponse("raid-1", 1, "Talia Crest", "minor"), "RAID", "Aldric Vance")
    assertEq(peerB.Session.active.items[1].responses["Talia Crest"].responseId, "minor", "RO override response received by peer")
    peerB.Sync.OnAddonMessage(peerB.Sync.PREFIX, peerA.Sync.EncodeReroll("raid-1", 1, "Talia Crest"), "RAID", "Aldric Vance")
    assertEq(peerB.Session.active.items[1].responses["Talia Crest"], nil, "RR re-choose clears response on peer")
end

-- All roster sizes must fit the supplied sector art and seat the right ticket.
do
    local wheel = newEnv().Roulette
    local labels = wheel.RimNames({ "Talia Crest", "Bram Oakhart", "Bram Étoile", "Mira Vane", "Mira Vale" })
    assertEq(labels[1], "Talia", "One first name on rim")
    assertEq(labels[2], "Bram O.", "Shared first name includes surname initial")
    assertEq(labels[3], "Bram É.", "Complete UTF-8 initial")
    assertEq(labels[4], "Mira #4", "Identical initials use ticket number")
    assertEq(labels[5], "Mira #5", "Second identical initial remains distinct")
    local names = { "First" }
    for count = 2, 40 do
        names[count] = "Player " .. count
        local layout = wheel.Layout({ names = names, ticket = count, serial = 3, duration = 10 + count % 11 })
        assertTrue(layout.pockets >= 20 and layout.pockets <= 40 and layout.pockets % count == 0,
            "Equal pockets at raid size " .. count)
        local rotor, ball, radius, height, ticket = wheel.Sample(layout, layout.duration)
        assertTrue(ticket == count and height == 0 and radius == 104
            and math.abs((ball - rotor) / layout.step - layout.target) < 0.0001, "Seat ticket " .. count)
    end
    local layout = wheel.Layout({ names = names, ticket = 7, serial = 2, duration = 20 })
    local seen = {}
    for serial = 1, 3 do
        local draw = { names = names, ticket = 7, serial = serial, duration = 20 }
        local path = wheel.Layout(draw)
        local _, angle = wheel.Sample(path, path.drop)
        local _, repeated = wheel.Sample(wheel.Layout(draw), path.drop)
        assertTrue(angle == repeated and not seen[angle], "Shared, varied ball path " .. serial)
        seen[angle] = true
        local _, _, _, _, result = wheel.Sample(path, path.duration)
        assertEq(result, 7, "Bounce variation preserves selected ticket")
    end
    local start, release = wheel.Sample(layout, 0)
    local rotor, ball, rim = wheel.Sample(layout, 1)
    assertTrue(rotor < start and ball > release and rim == 136, "Ball counter-rotates around track")
    local _, _, radius, height, ticket = wheel.Sample(layout, layout.duration - 2)
    assertTrue(radius < rim and height > 0 and ticket ~= 7, "Ball hops past the neighboring pockets")
end

print(string.format("Unit tests: %d passed, %d failed", passed, failed))
if failed > 0 then
    os.exit(1)
end
