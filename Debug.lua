local _, ns = ...

-- Solo Debug Mode & raid simulator so the guild can test setup, permissions,
-- ML prompt, auto-pass, raider popup, blind/open voting, awarding, history,
-- tombstones, and guild sync outside an actual raid environment.
local Debug = {}
ns.Debug = Debug

Debug.ROLES = {
    { value = "ml", label = "ML + Council" },
    { value = "council", label = "Council Only" },
    { value = "raider", label = "Raider Only" },
}

Debug.MOCK_RANKS = {
    [0] = "Guild Master",
    [1] = "Officer",
    [2] = "Raider",
    [3] = "Trial",
}

local MOCK_RAID = {
    { name = "Soren Hale", class = "WARRIOR", council = true, hasAddon = true },
    { name = "Mira Vane", class = "PRIEST", council = true, hasAddon = true },
    { name = "Talia Crest", class = "MAGE", council = false, hasAddon = true },
    { name = "Bram Oakhart", class = "PALADIN", council = false, hasAddon = true },
    { name = "Nyx Holloway", class = "ROGUE", council = false, hasAddon = true },
    { name = "Kaelen Frost", class = "HUNTER", council = false, hasAddon = true },
    { name = "Orin Moss", class = "DRUID", council = false, hasAddon = true },
    { name = "Dax Ember", class = "SHAMAN", council = false, hasAddon = false }, -- simulates no-addon raider
}

-- Diverse item types to exercise Auto-Pass, 1-slot & 2-slot equipped gear, and tooltips.
local MOCK_BOSS_LOOT = {
    {
        itemID = 19372,
        name = "Helm of Endless Rage",
        link = "|cffa335ee|Hitem:19372::::::::60:::::::|h[Helm of Endless Rage]|h|r",
        quality = 4,
        ilvl = 74,
        typeID = 4,
        subTypeID = 4, -- Plate
        equipLoc = "INVTYPE_HEAD",
        texture = "Interface\\Icons\\INV_Helmet_10",
    },
    {
        itemID = 19379,
        name = "Neltharion's Tear",
        link = "|cffa335ee|Hitem:19379::::::::60:::::::|h[Neltharion's Tear]|h|r",
        quality = 4,
        ilvl = 83,
        typeID = 4,
        subTypeID = 0, -- Misc (Trinket)
        equipLoc = "INVTYPE_TRINKET",
        texture = "Interface\\Icons\\INV_Stone_15",
    },
    {
        itemID = 19382,
        name = "Pure Elementium Band",
        link = "|cffa335ee|Hitem:19382::::::::60:::::::|h[Pure Elementium Band]|h|r",
        quality = 4,
        ilvl = 83,
        typeID = 4,
        subTypeID = 0, -- Misc (Ring)
        equipLoc = "INVTYPE_FINGER",
        texture = "Interface\\Icons\\INV_Jewelry_Ring_42",
    },
    {
        itemID = 19364,
        name = "Ashkandi, Greatsword of the Brotherhood",
        link = "|cffa335ee|Hitem:19364::::::::60:::::::|h[Ashkandi, Greatsword of the Brotherhood]|h|r",
        quality = 4,
        ilvl = 81,
        typeID = 2,
        subTypeID = 8, -- 2H Sword
        equipLoc = "INVTYPE_2HWEAPON",
        texture = "Interface\\Icons\\INV_Sword_50",
    },
    {
        itemID = 19872,
        name = "Swift Razzashi Raptor",
        link = "|cffa335ee|Hitem:19872::::::::60:::::::|h[Swift Razzashi Raptor]|h|r",
        quality = 4,
        ilvl = 60,
        typeID = 15,
        subTypeID = 5,
        equipLoc = "",
        texture = "Interface\\Icons\\Ability_Mount_Raptor",
    },
}

local MOCK_NOTES = {
    "Last piece for 4pc",
    "Big upgrade over blue",
    "Simmed +42 DPS",
    "",
    "Offspec tank set",
    "",
}

local function schedule(delay, fn)
    if C_Timer and C_Timer.After then
        C_Timer.After(delay, fn)
    else
        fn()
    end
end

function Debug.IsActive()
    return ns.db and ns.db.settings and ns.db.settings.debugMode == true
end

function Debug.Role()
    if not Debug.IsActive() then
        return nil
    end
    local r = ns.db.settings.debugRole
    if r == "council" or r == "raider" then
        return r
    end
    return "ml"
end

function Debug.SetActive(on)
    if not ns.db then
        return
    end
    ns.db.settings.debugMode = (on == true)
    if not on then
        if ns.Session.active and ns.Session.active.isMock then
            ns.Session.End()
        end
        if ns.PromptWindow then
            ns.PromptWindow.HideAll()
        end
    end
    ns.Print("Debug Mode " .. (on and "enabled" or "disabled") .. ".")
    ns.Refresh()
end

function Debug.SetRole(role)
    if not ns.db then
        return
    end
    if role ~= "ml" and role ~= "council" and role ~= "raider" then
        role = "ml"
    end
    ns.db.settings.debugRole = role
    ns.Print("Debug role set to " .. role .. ".")
    ns.Refresh()
end

function Debug.BuildMockRoster()
    local me = ns.Sync.SelfName()
    local myClass = ns.UnitClassToken("player") or "WARRIOR"
    local roster = {
        { name = me, class = myClass or "WARRIOR", hasAddon = true },
    }
    for _, m in ipairs(MOCK_RAID) do
        if m.name ~= me then
            roster[#roster + 1] = {
                name = m.name,
                class = m.class,
                hasAddon = m.hasAddon,
            }
        end
    end
    return roster
end

function Debug.MockNames()
    local out = {}
    for _, m in ipairs(MOCK_RAID) do
        out[#out + 1] = m.name
    end
    return out
end

-- Triggers the full ML Start Prompt (when role == "ml") or simulates a remote
-- ML starting a session (when role == "council" or "raider").
function Debug.SimulateBossLoot()
    if not Debug.IsActive() then
        Debug.SetActive(true)
    end
    local items = {}
    for i, item in ipairs(MOCK_BOSS_LOOT) do
        local copy = ns.DeepCopy(item)
        copy.lootSlot = i
        items[i] = copy
    end

    local role = Debug.Role()
    if role == "ml" then
        if ns.PromptWindow then
            ns.PromptWindow.ShowMLPrompt("Nefarian (Debug)", items, true)
        end
        ns.Print("Simulated boss corpse opened — use the Start Council prompt.")
    else
        local setup = ns.Store.Setup()
        local st = {
            id = "dbg-" .. tostring(ns.Now()),
            ml = "Soren Hale",
            boss = "Nefarian (Debug)",
            blindVoting = setup.blindVoting == true,
            timeout = tonumber(setup.timeout) or 0,
            responses = ns.DeepCopy(setup.responses),
            items = items,
            roster = Debug.BuildMockRoster(),
            isMock = true,
        }
        ns.MasterLoot.OnRemoteSessionStart(st)
        Debug.SimulateResponsesAndVotes(st.id)
        ns.Print("Simulated session started by Soren Hale (previewing as " .. role .. ").")
    end
end

-- Streams realistic responses & council votes from the mock raid.
function Debug.SimulateResponsesAndVotes(sessionId)
    local s = ns.Session.active
    if not s or (sessionId and s.id ~= sessionId) then
        return
    end
    local sid = s.id
    local respList = s.responses or {}
    local step = 0

    for _, m in ipairs(MOCK_RAID) do
        if m.hasAddon then
            step = step + 1
            local member = m
            local delay = 0.25 * step
            schedule(delay, function()
                local cur = ns.Session.active
                if not cur or cur.id ~= sid then
                    return
                end
                for idx, item in ipairs(cur.items) do
                    if not item.awardedTo then
                        local autoPass = ns.AutoPass.ShouldPass(item, member.class, true)
                        local chosenId = ns.Store.PASS_ID
                        local note = ""
                        if not autoPass and #respList > 0 then
                            local pick = ((idx + step) % (#respList + 1)) + 1
                            if pick <= #respList then
                                chosenId = respList[pick].id
                                note = MOCK_NOTES[((idx + step) % #MOCK_NOTES) + 1]
                            end
                        end
                        ns.Session.RecordResponse(idx, member.name, {
                            responseId = chosenId,
                            autoPassed = autoPass,
                            gear1 = "item:16800",
                            gear1Ilvl = 66,
                            note = note,
                            class = member.class,
                        })
                    end
                end
                ns.Refresh()
            end)
        end
    end

    -- Mock council peers cast votes after responses settle.
    schedule(0.25 * (step + 2), function()
        local cur = ns.Session.active
        if not cur or cur.id ~= sid then
            return
        end
        for idx, item in ipairs(cur.items) do
            if not item.awardedTo then
                local rows = ns.Session.BuildCandidateRows(idx, "Soren Hale")
                local top = rows[1]
                local second = rows[2]
                if top and top.response and top.response.responseId ~= ns.Store.PASS_ID then
                    ns.Session.SetVote(idx, "Soren Hale", top.name)
                end
                if second and second.response and second.response.responseId ~= ns.Store.PASS_ID then
                    ns.Session.SetVote(idx, "Mira Vane", second.name)
                elseif top then
                    ns.Session.SetVote(idx, "Mira Vane", top.name)
                end
            end
        end
        ns.Refresh()
    end)
end

-- Seeds realistic mock history entries (tagged mock=true so Reset cleans them cleanly).
function Debug.SeedHistory()
    local g = ns.Store.Guild()
    if not g then
        Debug.SetActive(true)
        g = ns.Store.Guild()
    end
    local now = ns.Now()
    local samples = {
        { dt = 300, itemID = 19379, qual = 4, name = "Neltharion's Tear", winner = "Talia Crest", cls = "MAGE", resp = "BiS", col = "3ddc7a", boss = "Nefarian", note = "Prio #1" },
        { dt = 1800, itemID = 19372, qual = 4, name = "Helm of Endless Rage", winner = "Soren Hale", cls = "WARRIOR", resp = "Upgrade", col = "4ea8f5", boss = "Vaelastrasz", note = "" },
        { dt = 3600, itemID = 19382, qual = 4, name = "Pure Elementium Band", winner = "Mira Vane", cls = "PRIEST", resp = "BiS", col = "3ddc7a", boss = "Nefarian", note = "Healer BiS" },
        { dt = 86400, itemID = 19019, qual = 5, name = "Thunderfury", winner = "Soren Hale", cls = "WARRIOR", resp = "BiS", col = "3ddc7a", boss = "Garr", note = "Main Tank" },
        { dt = 90000, itemID = 19352, qual = 4, name = "Chromatically Tempered Sword", winner = "Nyx Holloway", cls = "ROGUE", resp = "BiS", col = "3ddc7a", boss = "Chromaggus", note = "Main hand" },
        { dt = 172800, itemID = 13965, qual = 3, name = "Blackhand's Breadth", winner = "Mira Vane", cls = "PRIEST", resp = "Disenchant", col = "a87ffb", boss = "Vaelastrasz", note = "Auto-DE" },
    }
    local added = 0
    for i, s in ipairs(samples) do
        local t = now - s.dt
        local ok = ns.Store.AddHistoryEntry(g, {
            id = string.format("dbg-%d-%d", t, i),
            time = t,
            itemID = s.itemID,
            itemName = s.name,
            itemQuality = s.qual,
            winner = s.winner,
            winnerClass = s.cls,
            response = s.resp,
            responseColor = s.col,
            boss = s.boss,
            note = s.note,
            ml = ns.Sync.SelfName(),
            mock = true,
        })
        if ok then
            added = added + 1
        end
    end
    ns.Print("Seeded " .. added .. " debug history entries.")
    ns.Refresh()
end

-- Exercises the real Guild Sync wire decoder with a loopback peer message.
function Debug.SimulateGuildSync()
    if not Debug.IsActive() then
        Debug.SetActive(true)
    end
    local g = ns.Store.Guild()
    if not g then
        return
    end
    local entry = {
        id = "dbg-sync-" .. tostring(ns.Now()),
        time = ns.Now(),
        itemID = 19375,
        itemQuality = 4,
        itemName = "Mish'undare, Circlet of the Mind Flayer",
        winner = "Talia Crest",
        winnerClass = "MAGE",
        response = "BiS",
        responseColor = "3ddc7a",
        boss = "Nefarian",
        ml = "Soren Hale",
        note = "Synced via loopback",
    }
    local line = ns.Sync.EncodeHistoryEntry(entry)
    ns.Sync.OnAddonMessage(ns.Sync.PREFIX, line, "GUILD", "Soren Hale")
    if g.history[entry.id] then
        g.history[entry.id].mock = true
    end
    ns.Print("Simulated guild sync received 1 entry from Soren Hale.")
    ns.Refresh()
end

-- Clears active mock session and all mock-tagged history entries.
function Debug.Reset()
    if ns.Session.active and ns.Session.active.isMock then
        ns.Session.End()
    end
    if ns.PromptWindow then
        ns.PromptWindow.HideAll()
    end
    local g = ns.Store.Guild()
    local removed = ns.Store.ClearMockHistory(g)
    ns.Print("Cleared debug session and " .. removed .. " debug history entries.")
    ns.Refresh()
end

-- Streams staggered mock raid votes into an active Raid Poll so the live mini
-- bar graph can be previewed solo.
function Debug.SimulatePollVotes(sessionId, idx)
    local s = ns.Session.active
    local item = s and s.items[idx]
    if not (item and item.poll and item.poll.active) then
        return
    end
    local cands = item.poll.candidates
    if #cands == 0 then
        return
    end
    for i, m in ipairs(MOCK_RAID) do
        local voter = m.name
        local pick = cands[((i + idx) % #cands) + 1]
        schedule(0.35 * i, function()
            local cur = ns.Session.active
            local curItem = cur and cur.items[idx]
            if not (cur and cur.id == sessionId and curItem and curItem.poll and curItem.poll.active) then
                return
            end
            ns.Session.CastPollVote(idx, voter, pick)
            ns.Refresh()
        end)
    end
end
