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
            elseif k == "Hide" then
                self._shown = false
                if self._scripts.OnHide then self._scripts.OnHide(self) end
            elseif k == "SetAlpha" then self._alpha = ...
            elseif k == "SetShown" then local v = ...; self._shown = v and true or false
            elseif k == "IsShown" then return self._shown
            elseif k == "SetSize" then self._w, self._h = ...
            elseif k == "SetWidth" then self._w = ...
            elseif k == "SetHeight" then self._h = ...
            elseif k == "GetWidth" then return self._w
            elseif k == "GetHeight" then return self._h
            elseif k == "GetEffectiveScale" then return 1
            elseif k == "SetTextColor" or k == "SetColorTexture" then self._color = { ... }
            elseif k == "SetText" then self._text = tostring((...) or "")
            elseif k == "GetText" then return self._text
            elseif k == "SetAutoFocus" then self._autoFocus = ...
            elseif k == "SetFont" then self._font, self._fontHeight = ...
            elseif k == "GetFont" then return self._font or "Fonts\\FRIZQT__.TTF", self._fontHeight or 0
            elseif k == "RegisterEvent" then
                self._events = self._events or {}
                self._events[...] = true
            elseif k == "HasFocus" then return false
            elseif k == "ClearFocus" and self._scripts.OnEditFocusLost then
                self._scripts.OnEditFocusLost(self)
            elseif k == "SetEnabled" then self._enabled = (...) == true
            elseif k == "GetScript" then return self._scripts[...]
            elseif k == "SetTexture" then self._texture = ...
            elseif k == "SetAllPoints" then self._anchor = ...
            elseif k == "SetAnimation" then self._animation = ...
            elseif k == "SetDisplayInfo" then self._display = ...
            elseif k == "SetTexCoord" then self._uv = { ... }
            elseif k == "SetRotation" then self._rotation = ...
            elseif k == "SetScript" then local ev, fn = ...; self._scripts[ev] = fn
            elseif k == "HookScript" then
                local ev, fn = ...
                local prev = self._scripts[ev]
                self._scripts[ev] = function(...)
                    if prev then prev(...) end
                    fn(...)
                end
            elseif k == "CreateTexture" then
                local texture = makeObj("Texture")
                texture._parent = self
                self._textures = self._textures or {}
                self._textures[#self._textures + 1] = texture
                return texture
            elseif k == "CreateFontString" then
                local label = makeObj("FontString")
                self._labels = self._labels or {}
                self._labels[#self._labels + 1] = label
                return label
            elseif k == "GetPoint" then return "CENTER", nil, "CENTER", 0, 0
            elseif k == "Click" then if self._scripts.OnClick then self._scripts.OnClick(self, "LeftButton") end
            end
        end
    end
    return setmetatable(o, mt)
end

_G.UIParent = makeObj("UIParent")
_G.GameTooltip = makeObj("GameTooltip")
local buttons = {}
local editBoxes = {}
_G.CreateFrame = function(frameType, globalName, parent)
    local f = makeObj(frameType)
    f._parent = parent
    if frameType == "Button" then buttons[#buttons + 1] = f end
    if frameType == "EditBox" then editBoxes[#editBoxes + 1] = f end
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
check(not registeredSettings[1].frame:IsShown(), "Council settings stay hidden at login")
check(ns.MasterLoot.ClassForName("Aldric Vance") == "WARRIOR", "ClassForName resolves guildmate class from roster")
check(ns.MasterLoot.ClassForName("Talia Crest") == "MAGE", "ClassForName resolves Talia Crest as MAGE")

-- Personal whisper invites and asynchronous party conversion ----------------
do
    local raid, group, count, unitGUID = IsInRaid, IsInGroup, GetNumGroupMembers, UnitGUID
    local after, timers = C_Timer.After, {}
    local size, inRaid, leader, assistant = 0, false, false, false
    local invites, conversions = {}, 0
    IsInRaid = function() return inRaid end
    IsInGroup = function() return size > 0 end
    GetNumGroupMembers = function() return size end
    UnitIsGroupLeader = function() return leader end
    UnitIsGroupAssistant = function() return assistant end
    UnitGUID = function(unit)
        if unit == "party4" and size == 5 then return "Player-1-0005" end
        return unitGUID(unit)
    end
    C_Timer.After = function(_, fn) timers[#timers + 1] = fn end
    C_PartyInfo = {
        InviteUnit = function(name) invites[#invites + 1] = name end,
        ConvertToRaid = function() conversions = conversions + 1 end,
    }

    local keyword
    for _, box in ipairs(editBoxes) do
        if box.hint and box.hint:GetText() == "Keyword (blank = off)" then keyword = box end
    end
    local function whisper(sender, message, guid)
        onEvent(ns.EventFrame, "CHAT_MSG_WHISPER", message or "inv", sender,
            nil, nil, nil, nil, nil, nil, nil, nil, nil, guid)
    end
    local function roster()
        onEvent(ns.EventFrame, "GROUP_ROSTER_UPDATE")
    end

    check(ns.EventFrame._events.CHAT_MSG_WHISPER, "Listens for incoming whispers")
    whisper("Mira Vane")
    check(#invites == 0, "Auto-invites start disabled")
    keyword:SetText("  Inv ")
    keyword._scripts.OnEnterPressed(keyword)
    ns.Settings.Refresh()
    check(keyword:GetText() == "Inv" and ns.db.settings.inviteKeyword == "Inv", "Keyword saves on Enter")
    whisper("Mira Vane", "inv please")
    whisper("Aldric Vance-Forever")
    whisper("Mira Vane-Forever", " INV ")
    check(#invites == 1 and invites[1] == "Mira Vane-Forever", "Solo invites preserve the full whisper sender")

    size = 4
    whisper("Fifth Player")
    check(#invites == 1, "Party members without invite rights stay quiet")
    leader = true
    whisper("Fifth Player", "inv", "Player-1-0005")
    check(invites[2] == "Fifth Player" and conversions == 0, "Fifth invite goes out as a party invite")
    size = 5
    roster()
    roster()
    check(conversions == 1, "Fifth join converts once using the whisper GUID")
    whisper("Sixth Player")
    whisper("Sixth Player")
    whisper("Seventh Player")
    check(#invites == 2 and conversions == 1, "Whispers wait for a single conversion")
    inRaid = true
    roster()
    roster()
    check(#invites == 4 and invites[3] == "Sixth Player" and invites[4] == "Seventh Player",
        "Conversion releases each queued invite once in whisper order")
    leader, assistant = false, true
    whisper("Talia Crest-Forever")
    whisper("Eighth Player")
    size = 40
    whisper("Extra Player")
    check(#invites == 5 and invites[5] == "Eighth Player", "Raid assistants skip members and full raids")

    inRaid, leader, size = false, true, 5
    roster()
    check(conversions == 1, "Unrelated full parties stay parties")
    whisper("Late Arrival")
    check(conversions == 2 and #invites == 5, "Matching whisper converts an already full party")
    timers[#timers]()
    inRaid = true
    roster()
    check(#invites == 5, "Timed-out requests never carry over into a later raid")
    inRaid = false
    whisper("Another Arrival")
    check(conversions == 3, "A failed conversion can be retried")
    leader, assistant = false, false
    roster()
    inRaid, leader = true, true
    roster()
    check(#invites == 5, "Losing leadership cancels pending requests")
    inRaid = false
    whisper("Last Arrival")
    check(conversions == 4, "A new leader can start a fresh conversion")
    keyword:SetText(" ")
    keyword:ClearFocus()
    inRaid = true
    roster()
    whisper("Disabled Again")
    check(#invites == 5 and ns.db.settings.inviteKeyword == "", "Clearing on focus loss cancels queued invites")

    IsInRaid, IsInGroup, GetNumGroupMembers, UnitGUID = raid, group, count, unitGUID
    UnitIsGroupLeader, UnitIsGroupAssistant, C_PartyInfo = nil, nil, nil
    C_Timer.After = after
end

-- Only a raid Master Looter may start a live council -------------------------
do
    local raid, group, loot = IsInRaid, IsInGroup, GetLootMethod
    local function noStartPrompt()
        local prompt = ns.PromptWindow.MLFrame()
        return not prompt or not prompt:IsShown()
    end
    local drops = { { itemID = 19379, name = "Test drop" }, { itemID = 19372, name = "Test helm" } }
    local remote = { id = "gate-test", ml = "Talia Crest", items = drops }
    IsInRaid = function() return false end
    IsInGroup = function() return false end
    onEvent(ns.EventFrame, "LOOT_READY")
    check(noStartPrompt() and not ns.MasterLoot.lootOpen, "Solo loot ignores stale ML information")
    IsInGroup = group
    onEvent(ns.EventFrame, "LOOT_READY")
    ns.HandleSlash("add 19379")
    ns.MasterLoot.OnRemoteSessionStart(remote)
    check(noStartPrompt() and not ns.Session.active, "Party loot, manual staging and party sessions stay quiet")

    ns.HandleSlash("debug ml")
    onEvent(ns.EventFrame, "LOOT_READY")
    check(noStartPrompt(), "Debug ML never prompts on real loot")
    ns.HandleSlash("test")
    check(not noStartPrompt(), "Explicit test can still show simulated loot outside a raid")
    ns.HandleSlash("debug off")

    IsInRaid = raid
    GetLootMethod = function() return "group", 0, 1 end
    onEvent(ns.EventFrame, "LOOT_READY")
    ns.MasterLoot.OnRemoteSessionStart(remote)
    check(noStartPrompt() and not ns.Session.active, "Group Loot raid ignores local and remote starts")
    GetLootMethod = function() return "master", nil, 2 end
    onEvent(ns.EventFrame, "LOOT_READY")
    check(noStartPrompt(), "Ordinary raiders do not get the Start Council prompt")
    ns.MasterLoot.OnRemoteSessionStart(remote)
    check(ns.Session.active and ns.PromptWindow.RaiderFrame():IsShown(), "Raiders can respond to the raid ML")
    check(#chatSent == 0, "Raiders do not re-announce the session")
    local icon, name
    for _, button in ipairs(buttons) do
        local bar = button._parent
        if bar and bar._parent == ns.PromptWindow.RaiderFrame() and bar.item == ns.Session.GetItem(1) then
            if bar.tile._parent == button then icon = button end
            if button._labels and button._labels[1] == bar.name then name = button end
        end
    end
    local native, preview, inserted, modifier
    HandleModifiedItemClick = function(link) native = link end
    icon:Click()
    check(native == ITEM_DB[19379][2], "Icon forwards a resolved item link to WoW's modified-click handler")
    HandleModifiedItemClick = nil
    IsModifiedClick = function(action) return action == modifier end
    DressUpItemLink = function(link) preview = link end
    ChatEdit_InsertLink = function(link) inserted = link end
    modifier = "DRESSUP"
    name:Click()
    check(preview == ITEM_DB[19379][2] and not next(ns.Session.GetItem(1).responses),
        "Ctrl-clicking the item name previews without submitting a response")
    ns.MasterLoot.SubmitResponse(1, "pass")
    icon:Click()
    check(preview == ITEM_DB[19372][2], "Reused icon previews the next pending item")
    modifier = "CHATLINK"
    name:Click()
    check(inserted == ITEM_DB[19372][2], "Shift-click still inserts the item in chat")
    IsModifiedClick, DressUpItemLink, ChatEdit_InsertLink = nil, nil, nil
    ns.Session.End()
    ns.PromptWindow.HideAll()

    GetLootMethod = function() return "master", nil, 1 end
    onEvent(ns.EventFrame, "LOOT_READY")
    check(not noStartPrompt(), "Raid unit index identifies assigned ML")
    check(#chatSent == 1 and chatSent[1].ch == "RAID", "Only the assigned raid ML links loot on open")
    GetLootMethod = function() return "master", nil, 2 end
    onEvent(ns.EventFrame, "PARTY_LOOT_METHOD_CHANGED")
    check(noStartPrompt() and not ns.MasterLoot.StartSession("Test", drops, false),
        "ML reassignment dismisses prompt and blocks stale confirmation")
    GetLootMethod = loot
    onEvent(ns.EventFrame, "LOOT_READY")
    IsInRaid = function() return false end
    onEvent(ns.EventFrame, "GROUP_ROSTER_UPDATE")
    check(noStartPrompt(), "Leaving the raid dismisses the start prompt")
    IsInRaid = raid
    chatSent = {}
end

-- /dc add uses the same confirmation as corpse loot, without a loot slot.
do
    local function clickPromptButton(label)
        for _, button in ipairs(buttons) do
            if button.text and button.text:GetText() == label then
                button:Click()
                return
            end
        end
        error("Missing prompt button " .. label)
    end

    local link = ITEM_DB[19372][2]:gsub(":60:", ":59:")
    local prompt = ns.PromptWindow.MLFrame()
    onEvent(ns.EventFrame, "LOOT_CLOSED")
    local raid, group = IsInRaid, IsInGroup
    IsInRaid = function() return false end
    IsInGroup = function() return false end
    SlashCmdList.DANCOUNCIL("add")
    check(not prompt:IsShown() and printed[#printed]:find("Shift%-click"), "Missing item explains how to link loot")
    local uncached = "|cffa335ee|Hitem:99999::::::::60:::::::|h[Uncached Ring]|h|r"
    SlashCmdList.DANCOUNCIL("add " .. uncached)
    check(prompt:IsShown() and prompt.subtitle:GetText() == "Solo preview" and not ns.Session.active,
        "Solo link opens a clearly labeled preview before confirmation")
    clickPromptButton("Start Council (1)")
    local preview = ns.Session.active
    check(preview and preview.isMock and preview.items[1].link == uncached and preview.items[1].name == "Uncached Ring",
        "Preview works before the item is cached")
    check(not ns.Debug.IsActive() and ns.MasterLoot.IsMasterLooter() and preview.roster["Mira Vane"],
        "Solo preview uses simulated raiders without enabling persistent debug mode")
    onEvent(ns.EventFrame, "LOOT_READY")
    check(not ns.MasterLoot.lootOpen and not prompt:IsShown(), "A preview cannot enable corpse handling")
    check(ns.MasterLoot.AwardItem(1, "Mira Vane") and preview.items[1].awardedTo == "Mira Vane"
        and not next(ns.Store.Guild().history) and #givenLoot == 0, "Solo awards leave history and loot untouched")
    IsInGroup = group
    onEvent(ns.EventFrame, "GROUP_ROSTER_UPDATE")
    check(not ns.Session.active and not ns.PromptWindow.RaiderFrame():IsShown(), "Joining a group ends the solo preview")
    IsInRaid = raid

    SlashCmdList.DANCOUNCIL("add " .. link)
    check(prompt:IsShown() and not ns.Session.active, "Linked item waits for Start Council")
    clickPromptButton("Skip")
    check(not prompt:IsShown() and not ns.Session.active, "Skip cancels a manual start")
    check(#chatSent == 0, "Previewing or skipping a session sends no raid links")
    SlashCmdList.DANCOUNCIL("add " .. link)
    C_ChatInfo.SendChatMessage = SendChatMessage
    clickPromptButton("Start Council (1)")
    C_ChatInfo.SendChatMessage = nil
    check(#chatSent == 1 and chatSent[1].ch == "RAID" and chatSent[1].msg:find(link, 1, true),
        "Starting a manual session posts its exact linked variant")
    local s = ns.Session.active
    check(s and not s.isMock and #s.items == 1 and not prompt:IsShown(), "Confirm starts a live single-item session")
    local item = s.items[1]
    check(item.itemID == 19372 and item.name == "Helm of Endless Rage" and item.link == link,
        "Manual start preserves the exact linked item and multi-word name")
    onEvent(ns.EventFrame, "LOOT_READY")
    check(not item.lootSlot, "Opening a corpse with the same drop cannot claim a manually added item")
    ns.Session.End()
    ns.PromptWindow.HideAll()
    C_ChatInfo.SendChatMessage = function() error("chat unavailable") end
    ns.HandleSlash("add 19372")
    clickPromptButton("Start Council (1)")
    check(ns.Session.active and ns.PromptWindow.RaiderFrame():IsShown() and printed[#printed]:find("Could not post"),
        "A blocked chat post leaves the council session and raider popup active")
    C_ChatInfo.SendChatMessage = nil
    ns.Session.End()
    ns.PromptWindow.HideAll()
end

-- Forever can report the assignment before it has roster indices or item data.
do
    local originalSlots = CORPSE_SLOTS
    local ring = "|cffa335ee|Hitem:278519::::::::60:::::::|h[Votive Ring]|h|r"
    local chest = "|cffa335ee|Hitem:278207::::::::60:::::::|h[Ironoak Breastplate]|h|r"
    ITEM_DB[278519] = { "Votive Ring", ring, 4, 0, 60, "Armor", "Misc", 1, "INVTYPE_FINGER", "ring", 0, 4, 0 }
    ITEM_DB[278207] = { "Ironoak Breastplate", chest, 4, 0, 60, "Armor", "Plate", 1, "INVTYPE_CHEST", "plate", 0, 4, 4 }
    CORPSE_SLOTS = { ring, chest }
    local oldEnum, party, native = Enum, C_PartyInfo, IsMasterLooter
    local getItem, slotType, after = GetItemInfo, GetLootSlotType, C_Timer.After
    local prompt = ns.PromptWindow.MLFrame()
    local timers = {}
    Enum = { LootMethod = { Masterlooter = 2 }, LootSlotType = { Item = 7 } }
    C_PartyInfo = { GetLootMethod = function() return Enum.LootMethod.Masterlooter end }
    IsMasterLooter = function() return true end
    C_Timer.After = function(_, fn) timers[#timers + 1] = fn end
    GetLootSlotType = function() return Enum.LootSlotType.Item end
    onEvent(ns.EventFrame, "LOOT_CLOSED")
    chatSent = {}
    ns.HandleSlash("add " .. ring)
    check(prompt:IsShown(), "Native Master Looter can add linked items without raid indices")
    prompt:Hide()
    ns.HandleSlash("add 278519")
    check(prompt:IsShown(), "Votive Ring ID also opens the prompt")
    prompt:Hide()
    onEvent(ns.EventFrame, "LOOT_READY")
    check(prompt:IsShown(), "Native Master Looter gets the Forever loot prompt")
    check(#chatSent == 1 and chatSent[1].msg == "[Dancouncil] " .. ring .. " " .. chest
        and not ns.Session.active, "Both drops are linked before the ML chooses whether to start council")
    ns.HandleSlash("debug info")
    check(printed[#printed]:find("ML=true") and printed[#printed]:find("2 eligible")
        and printed[#printed]:find("prompt=true"), "Debug info explains live loot and prompt state")
    prompt:Hide()
    onEvent(ns.EventFrame, "LOOT_OPENED")
    check(not prompt:IsShown(), "Opening the same loot window cannot repeat a dismissed prompt")
    onEvent(ns.EventFrame, "LOOT_CLOSED")
    onEvent(ns.EventFrame, "LOOT_OPENED")
    check(ns.EventFrame._events.LOOT_OPENED and prompt:IsShown(), "LOOT_OPENED can populate the prompt by itself")
    check(#chatSent == 1, "Paired loot events and reopening after Skip do not repeat raid links")
    prompt:Hide()
    onEvent(ns.EventFrame, "LOOT_CLOSED")
    onEvent(ns.EventFrame, "ENCOUNTER_END", 1, "Nefarian")
    onEvent(ns.EventFrame, "LOOT_OPENED")
    check(#chatSent == 2, "A new encounter with identical drops posts on LOOT_OPENED alone")
    prompt:Hide()
    onEvent(ns.EventFrame, "LOOT_CLOSED")
    local oldDead, oldSecret, oldName = UnitIsDead, issecretvalue, UnitName
    local restricted = {}
    issecretvalue = function(value) return value == restricted end
    ns.MasterLoot.OnEncounterEnd("Bandalar")
    UnitIsDead = function() return restricted end
    onEvent(ns.EventFrame, "LOOT_READY")
    check(prompt:IsShown() and prompt.subtitle:GetText() == "Bandalar",
        "Restricted target death status falls back to the encounter")
    prompt:Hide()
    onEvent(ns.EventFrame, "LOOT_CLOSED")
    UnitIsDead = oldDead
    UnitName = function(unit)
        if unit == "target" then return restricted end
        return oldName(unit)
    end
    ns.MasterLoot.OnEncounterEnd(restricted)
    onEvent(ns.EventFrame, "LOOT_READY")
    check(prompt:IsShown() and prompt.subtitle:GetText() == "Bandalar",
        "Restricted boss name cannot block the two eligible drops")
    prompt:Hide()
    onEvent(ns.EventFrame, "LOOT_CLOSED")
    UnitIsDead = function() error("restricted target") end
    local opened = pcall(onEvent, ns.EventFrame, "LOOT_READY")
    check(opened and prompt:IsShown(), "Loot prompt survives unavailable target APIs")
    prompt:Hide()
    onEvent(ns.EventFrame, "LOOT_CLOSED")
    UnitIsDead, issecretvalue, UnitName = oldDead, oldSecret, oldName
    ns.MasterLoot.lastBoss = ""
    local old = ns.Session.Start({
        ml = ns.Sync.SelfName(),
        items = { { itemID = 278519, lootSlot = 3 } },
    })
    onEvent(ns.EventFrame, "LOOT_READY")
    check(prompt:IsShown() and old.items[1].lootSlot == 3,
        "A partial match with the previous corpse cannot suppress new loot or rebind its slots")
    ns.Session.End()
    prompt:Hide()
    onEvent(ns.EventFrame, "LOOT_CLOSED")

    local setTitle = prompt.subtitle.SetText
    prompt.subtitle.SetText = function() error("simulated widget failure") end
    local dialog, fallback
    StaticPopupDialogs = {}
    StaticPopup_Show = function(key, names)
        dialog = StaticPopupDialogs[key]
        fallback = makeObj("Frame")
        fallback:SetText(names)
        return fallback
    end
    StaticPopup_Hide = function(key)
        fallback:Hide()
        StaticPopupDialogs[key].OnHide()
    end
    onEvent(ns.EventFrame, "ENCOUNTER_END", 1, "Nefarian")
    chatSent = {}
    ns.Store.Setup().announceAwards = false
    onEvent(ns.EventFrame, "LOOT_READY")
    check(fallback and fallback:IsShown() and fallback:GetText():find("Votive Ring")
        and fallback:GetText():find("Ironoak Breastplate") and not ns.Session.active,
        "Native fallback lists both items and waits for confirmation on a widget failure")
    dialog.OnAccept()
    ns.Store.Setup().announceAwards = true
    check(#chatSent == 0, "Raid Announcements silences both loot opening and fallback confirmation")
    check(ns.Session.active and #ns.Session.active.items == 2 and ns.Session.active.items[2].lootSlot == 2,
        "Fallback confirmation starts both drops with their original slots")
    ns.MasterLoot.EndSession()
    check(not fallback:IsShown(), "Ending the session clears the fallback dialog")
    prompt.subtitle.SetText = setTitle
    StaticPopup_Show, StaticPopup_Hide, StaticPopupDialogs = nil, nil, nil
    onEvent(ns.EventFrame, "LOOT_CLOSED")
    GetItemInfo = function() return nil end
    onEvent(ns.EventFrame, "LOOT_READY")
    check(#chatSent == 0, "Wait for cached items before linking loot")
    GetItemInfo = getItem
    if timers[1] then timers[1]() end
    check(prompt:IsShown() and #chatSent == 1, "Delayed item cache retries and announces after LOOT_READY")
    prompt:Hide()
    onEvent(ns.EventFrame, "LOOT_CLOSED")
    timers = {}
    onEvent(ns.EventFrame, "ENCOUNTER_END", 1, "Nefarian")
    GetItemInfo = function() return nil end
    onEvent(ns.EventFrame, "LOOT_READY")
    onEvent(ns.EventFrame, "LOOT_CLOSED")
    GetItemInfo = getItem
    if timers[1] then timers[1]() end
    check(not prompt:IsShown(), "Expired scan cannot reopen a closed loot window")
    IsMasterLooter = function() return false end
    C_PartyInfo.GetLootMethod = function() return Enum.LootMethod.Masterlooter, 0, 1 end
    onEvent(ns.EventFrame, "LOOT_READY")
    check(not prompt:IsShown(), "Native non-ML result wins over stale roster indices")
    check(#chatSent == 1, "Expired retries and non-ML scans stay silent")
    prompt:Hide()
    onEvent(ns.EventFrame, "LOOT_CLOSED")
    Enum, C_PartyInfo, IsMasterLooter = oldEnum, party, native
    GetLootSlotType, C_Timer.After = slotType, after
    CORPSE_SLOTS = originalSlots
end

-- Corpse-direct Master Loot flow --------------------------------------------

chatSent = {}
onEvent(ns.EventFrame, "LOOT_READY")
local mlPrompt = ns.PromptWindow.MLFrame()
check(mlPrompt and mlPrompt:IsShown(), "ML Start Prompt shown on boss corpse loot")
check(#chatSent == 1 and chatSent[1].ch == "RAID"
    and chatSent[1].msg == "[Dancouncil] " .. ITEM_DB[19379][2] .. " " .. ITEM_DB[19372][2],
    "Opening the corpse links both eligible drops and excludes quest items")

-- Start session directly with the 2 eligible drops (quest item was filtered)
local session = ns.MasterLoot.StartSession("Nefarian", {
    { itemID = 19379, name = "Neltharion's Tear", link = ITEM_DB[19379][2], quality = 4, ilvl = 83, equipLoc = "INVTYPE_TRINKET", lootSlot = 1, typeID = 4, subTypeID = 0 },
    { itemID = 19372, name = "Helm of Endless Rage", link = ITEM_DB[19372][2], quality = 4, ilvl = 74, equipLoc = "INVTYPE_HEAD", lootSlot = 2, typeID = 4, subTypeID = 4 },
}, false)
check(session ~= nil, "MasterLoot started session")
check(#chatSent == 1, "Starting council does not repeat corpse links")
chatSent = {}
check(session.roster["Talia Crest"].class == "MAGE" and session.roster["Aldric Vance"].class == "WARRIOR",
    "Raid roster uses class tokens from the second UnitClass result")
check(ns.CouncilWindow.Frame() and ns.CouncilWindow.Frame():IsShown(), "Council window opened automatically for ML/Council")
check(ns.PromptWindow.RaiderFrame() and ns.PromptWindow.RaiderFrame():IsShown(), "Raider popup opened for pending items")

-- A full raid should scroll within the space above History and Settings.
do
    local originalRoster = session.roster
    session.roster = {}
    for i = 1, 40 do
        local name = string.format("Player %02d", i)
        session.roster[name] = { name = name, class = "MAGE" }
    end
    ns.CouncilWindow.Refresh()
    local rows = {}
    for _, button in ipairs(buttons) do
        local row = button._parent
        if row and row.awardBtn == button and row:IsShown() then
            rows[#rows + 1] = row
        end
    end
    check(#rows == 10 and rows[#rows].candName == "Player 10", "Ten complete rows fit above the council footer")
    local bar = rows[1]._parent._parent
    local progress
    for _, btn in ipairs(buttons) do
        if btn.glyphTex and btn._parent._parent == bar then
            for _, label in ipairs(btn._parent._labels) do
                if label:GetText():find("0/40", 1, true) then progress = label end
            end
        end
    end
    check(progress and progress:IsShown(), "Response progress includes offscreen candidates")
    local list = rows[1]._parent
    list:GetScript("OnMouseWheel")(list, -40)
    check(rows[1].candName == "Player 31" and rows[#rows].candName == "Player 40",
        "Scrolling reaches the last raider without adding a row over the footer")
    session.roster = originalRoster
    ns.CouncilWindow.Refresh()
end

-- Re-opening corpse must silently re-bind slots without re-showing ML Prompt
mlPrompt:Hide()
onEvent(ns.EventFrame, "LOOT_CLOSED")
onEvent(ns.EventFrame, "LOOT_READY")
check(not mlPrompt:IsShown(), "Re-opening corpse re-binds slots without re-prompting")
check(#chatSent == 0, "Reopening loot and refreshing council do not repeat announcements")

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
-- Exercise the actual wheel and preselected picker, including delayed reveal.
do
    local candidates = GetMasterLootCandidate
    GetMasterLootCandidate = function(_, ci) if ci == 1 then return "Talia Crest" end end
    check(#ns.MasterLoot.RouletteRows(1) == 1, "Exclude raiders unable to receive the drop")
    GetMasterLootCandidate = candidates
    local after, timers = C_Timer.After, {}
    C_Timer.After = function(delay, fn) timers[delay] = fn end
    local glyphs = {}
    for _, btn in ipairs(buttons) do
        if btn.glyphTex then glyphs[btn.glyphTex._texture] = btn end
    end
    for _, key in ipairs({ "roulette", "poll", "roll", "disenchant", "bank" }) do
        local btn = glyphs[ns.W.ICONS[key]]
        check(btn and btn:GetWidth() == 26 and btn.glyphTex:GetWidth() == 18, "Matching toolbar glyph for " .. key)
        local file = io.open("Media/icons/" .. key .. ".tga", "rb")
        check(file and file:seek("end") > 0, "Bundled toolbar texture for " .. key)
        if file then file:close() end
    end
    glyphs[ns.W.ICONS.roulette]:Click()
    local before = #chatSent
    for _, btn in ipairs(buttons) do
        if btn.text and btn.text:GetText() == "Spin (2)" then btn:Click() end
    end
    local spin, popup = session.spinning, DancouncilRoulette
    local club = popup.club
    local left, right = club.wings[1], club.wings[2]
    check(left.model._display == 2141 and right.model._display == 1312 and left.model:IsShown()
        and right.model:IsShown(), "Live Tauren and orc models flank the table")
    right.model._animation = nil
    right.model:GetScript("OnModelLoaded")(right.model)
    check(left.model._animation == 69 and right.model._animation == 69, "Dancing resumes after model streaming")
    local clock = club.clock
    local gnomeToggle
    for _, button in ipairs(buttons) do
        if button.label and button.label:GetText() == "Casino Royale Gnome Mode" then gnomeToggle = button end
    end
    check(gnomeToggle and not popup.gnome, "Gnome mode lives in settings only")
    gnomeToggle:Click()
    check(left.model._display == 15660 and right.model._display == 15663
        and ns.db.settings.gnomeMode, "Gnome mode selects both Winter Veil helpers")
    left.model._animation = nil
    left.model:GetScript("OnModelLoaded")(left.model)
    check(left.model._animation == 69 and right.model._animation == 69 and club.clock == clock
        and session.spinning == spin, "Gnomes dance without restarting the draw")
    local initialUV = left.ball._uv[1]
    club:GetScript("OnUpdate")(club, .1)
    check(initialUV ~= left.ball._uv[1] and right.beam._rotation ~= 0, "Facets move and lights sweep")
    check(spin and popup:IsShown() and #chatSent == before, "Wheel opens without announcing early")
    check(popup.tickets[1].number:GetText() == "1" and popup.tickets[1].name:GetText():find(spin.names[1], 1, true)
        and popup.tickets[2].name:GetText():find(spin.names[2], 1, true), "Roster lists the exact numbered tickets")
    local function matchesClass(label, ticket)
        local class = session.roster[spin.names[ticket]].class
        local r, g, b = ns.Theme.ClassColor(class)
        local color = label._color
        return color and color[1] == r and color[2] == g and color[3] == b
    end
    check(matchesClass(popup.tickets[1].number, 1) and matchesClass(popup.tickets[2].number, 2),
        "Ticket numbers match each player's class")
    -- EllesmereUI refreshes shell art by fading unprotected textures on the
    -- window itself. Text and textures belonging to child frames survive.
    for _, texture in ipairs(popup._textures or {}) do texture:SetAlpha(0) end
    for _, texture in ipairs({ popup.baize, popup.track, popup.wheel, popup.ball, popup.gloss,
        popup.pockets[1].face, popup.pockets[1].edge, popup.highlight }) do
        check(texture._alpha ~= 0 and texture:IsShown(), "Roulette artwork remains visible after shell fade")
    end
    local colored = 0
    check(popup.surface._parent == popup and popup.baize._parent == popup.surface
        and popup.track._parent == popup.surface and popup.wheel._parent == popup.surface
        and popup.fx.glow._parent == popup.surface, "Table and wheel survive shell texture stripping")
    for _, label in ipairs(popup.surface._labels) do
        local ticket = tonumber(label:GetText())
        if ticket and matchesClass(label, ticket) then colored = colored + 1 end
    end
    check(colored == ns.Roulette.Layout(spin).pockets, "Every repeated wheel number uses the owning class")
    local fx = popup.fx
    check(not fx.tile:IsShown() and fx.trail[1]._alpha > fx.trail[2]._alpha, "Gold trail fades behind ball")
    local myPockets = 0
    for i, pocket in ipairs(popup.pockets) do
        local ticket = (i - 1) % #spin.names + 1
        local mine = spin.names[ticket] == ns.Sync.SelfName()
        if pocket.pointer:IsShown() then myPockets = myPockets + 1 end
        check(pocket.label:GetText() == spin.names[ticket]:match("^%S+") and matchesClass(pocket.label, ticket)
            and pocket.pointer:IsShown() == mine, "Class name and personal arrow on pocket " .. i)
    end
    check(myPockets == 10, "All personal pockets marked in a two-player draw")
    local narrowWidth = popup:GetWidth()
    popup:GetScript("OnUpdate")(popup, 1)
    for _, pocket in ipairs(popup.pockets) do
        check(math.abs(pocket.label._rotation) <= math.pi / 2, "Names face upright on both halves")
    end
    check(popup.highlight._anchor == popup.tickets[popup.ticket], "Highlight follows current pocket")
    check(popup.wheel._rotation ~= 0 and not popup.award:IsShown(), "Wheel turns without an early award")
    check(playedSounds[1].path:find("tick") and playedSounds[1].channel == "SFX", "Rail ticks respect SFX")
    popup:GetScript("OnUpdate")(popup, spin.duration - 4)
    check(session.spinning == spin and not popup.award:IsShown() and #chatSent == before,
        "When the ball first drops, the winner is still hidden")
    popup:GetScript("OnUpdate")(popup, 1)
    check(popup.ball:GetWidth() > 16 and playedSounds[#playedSounds].path:find("clack"), "Ball bounces audibly")
    check(fx.tile:IsShown() and fx.tile.icon._texture == "tex" and fx.spark._alpha > 0,
        "Impact reveals loot icon and sparks")
    for _, delta in ipairs({ 0.5, 0.6, 0.5 }) do popup:GetScript("OnUpdate")(popup, delta) end
    local notes = {}
    for _, sound in ipairs(playedSounds) do
        local note = sound.path:match("note(%d)%.ogg")
        if note then notes[#notes + 1] = note end
    end
    check(table.concat(notes) == "12345", "All five contacts sound in ascending order")
    check(not ns.MasterLoot.Spin(1, spin.names), "No overlapping spins")
    timers[spin.duration]()
    check(popup.playerName:GetText():find(spin.winner, 1, true) and popup.wheel._rotation == 0, "Reel lands on winner")
    check(popup.highlight._anchor == popup.tickets[spin.ticket]
        and popup.playerName:GetText():find("#" .. spin.ticket, 1, true), "ML sees winning number and highlighted row")
    check(matchesClass(popup.tickets[spin.ticket].number, spin.ticket)
        and popup.playerName:GetText():find(ns.Theme.ClassHex(session.roster[spin.winner].class) .. "#" .. spin.ticket, 1, true),
        "Winning number retains its class color at reveal")
    check(#givenLoot == 0 and #chatSent == before + 1 and chatSent[#chatSent].ch == "RAID", "Announce without awarding")
    check(club.confetti[1]:IsShown(), "Winner triggers confetti")
    club:GetScript("OnUpdate")(club, 2)
    check(not club.confetti[1]:IsShown() and left.model:IsShown(), "Dancers stay while ML decides")
    check(popup.award:IsShown() and not timers[9], "ML result awaits a decision")
    local soundCount = #playedSounds
    ns.Refresh()
    check(playedSounds[soundCount].path:find("win%.ogg") and #playedSounds == soundCount,
        "Refreshing the result never repeats the win chime")
    popup:GetScript("OnUpdate")(popup, 0.2)
    check(fx.wave._alpha > 0 and fx.stars[1]._alpha > 0 and fx.tile:GetWidth() > 64, "Prize bursts on landing")
    local nextSpin = ns.MasterLoot.Spin(1, spin.names)
    check(left.model._display == 15660 and right.model._display == 15663, "Reroll keeps gnomes")
    gnomeToggle:Click()
    check(left.model._display == 2141 and right.model._display == 1312
        and not ns.db.settings.gnomeMode, "Toggle restores nightclub")
    check(not fx.tile:IsShown() and fx.wave._alpha == 0 and fx.stars[1]._alpha == 0, "Reroll clears celebration")
    check(not ns.MasterLoot.CanAwardSpin(session.items[1], spin), "Superseded result cannot award")
    popup:Hide()
    check(not popup:GetScript("OnUpdate") and not club:GetScript("OnUpdate")
        and not right.model:IsShown(), "Closing stops wheel and stage animations")
    timers[nextSpin.duration]()
    check(#playedSounds == soundCount, "Hidden spin does not play result effects")
    check(#chatSent == before + 2 and not session.spinning, "Dismissing animation preserves result")
    -- A receiving raider joins a delayed draw without echoing the ML's raid chat.
    local previousML = session.ml
    session.ml = "Talia Crest"
    local remote = { names = { "Guest One", "Guest Two" }, ticket = 2, serial = 3, duration = 19, startedAt = mockNow - 2 }
    local line = ns.Sync.EncodeSpin(session.id, 1, remote)[1]
    ns.Sync.OnAddonMessage(ns.Sync.PREFIX, line, "RAID", session.ml)
    check(popup:IsShown() and session.spinning.ticket == 2, "Raid packet opens the same draw")
    check(popup.myTicket:GetText() == "" and popup.slam:IsShown(), "A spectator without a ticket gets a slam button")
    local oldTime = GetTime
    local now = 100
    GetTime = function() return now end
    local function knock()
        ns.Sync.OnAddonMessage(ns.Sync.PREFIX, "TS:2:" .. session.id .. ":3", "RAID", "Talia Crest")
    end
    local function advance(seconds)
        now = now + seconds
        popup:GetScript("OnUpdate")(popup, seconds)
    end
    local function soundCountFor(name)
        local count = 0
        for _, sound in ipairs(playedSounds) do
            if sound.path:find(name, 1, true) and sound.channel == "SFX" then count = count + 1 end
        end
        return count
    end
    local beforeHit = soundCountFor("slam.ogg")
    local cursor = GetCursorPosition
    GetCursorPosition = function() return 720, 340 end
    popup.handClip.GetCenter = function() return 400, 150 end
    popup.handClip.GetEffectiveScale = function() return 2 end
    local press = popup.handClip:GetScript("OnMouseDown")
    local release = popup.handClip:GetScript("OnMouseUp")
    local mine = popup.hands[1]
    check(not mine:IsShown() and mine.poses[2]._texture:find("hand2.tga"), "Palm is preloaded before first click")
    press(popup.handClip, "LeftButton")
    advance(0.35)
    check(mine.held and mine.pose == 1 and not mine.landed and mine.art:IsShown()
        and soundCountFor("hitmarker.ogg") == 0, "Held palm stays raised without a premature impact")
    GetCursorPosition = function() return 740, 330 end
    release(popup.handClip, "LeftButton")
    check(club.hit == club.clock, "Slam lights are triggered on release")
    check(mine.x == -30 and mine.y == 15 and mine.tag:GetText() == ns.Sync.SelfName(),
        "Mouse-up uses scaled release coordinates and labels the sleeve")
    check(mine.landed and mine.pose == 2 and mine.art:IsShown() and not mine.poses[1]:IsShown()
        and mine.hit._alpha == 1 and soundCountFor("hitmarker.ogg") == 1, "Release shows palm and plays hitmarker synchronously")
    knock()
    local remoteHand = popup.hands[2]
    local angle = remoteHand.angle
    check(remoteHand.pose == 0 and not remoteHand.landed and mine.angle ~= angle, "Remote hand enters from another seat")
    advance(0.06)
    check(remoteHand.pose == 1 and not remoteHand.landed, "Remote fingers extend on approach")
    advance(0.04)
    check(remoteHand.pose == 2 and remoteHand.ripple._alpha > 0 and remoteHand.tag:GetText() == "Talia Crest"
        and remoteHand.hit._alpha > 0 and soundCountFor("slam.ogg") == beforeHit + 1, "Nearby slams share the thump")
    knock()
    check(not popup.hands[3], "Repeated remote packets respect cooldown")
    advance(0.14)
    check(popup.slam.disabled and remoteHand.pose == 1, "Cooldown still active after 240 ms")
    advance(0.02)
    check(not popup.slam.disabled and session.spinning.ticket == 2, "Ready after a quarter second without changing the ticket")
    local markers = soundCountFor("hitmarker.ogg")
    press(popup.handClip, "LeftButton")
    release(popup.handClip, "LeftButton")
    check(mine.landed and soundCountFor("hitmarker.ogg") == markers + 1 and soundCountFor("airhorn.ogg") == 0,
        "An instant tap hits without a frame delay and one player cannot trigger a group horn")
    ns.Sync.OnAddonMessage(ns.Sync.PREFIX, "TS:2:" .. session.id .. ":3:239:-239", "RAID", "Soren Hale")
    local third = popup.hands[3]
    check(third.x == 239 and third.y == -239 and third.dx < 0 and third.dy > 0,
        "Corner impact keeps the cuff on the felt")
    advance(0.12)
    check(soundCountFor("airhorn.ogg") == 1, "Three distinct players trigger one horn")
    advance(0.25)
    check(not remoteHand:IsShown() and not mine:IsShown() and not third:IsShown(), "All sleeves leave the table")
    knock()
    check(remoteHand.angle == angle and remoteHand:IsShown(), "Repeat slams use the same seat")
    popup.slam:Click()
    check(mine:IsShown() and mine.landed and mine.x ~= -30, "Footer shortcut lands immediately")
    GetCursorPosition = cursor
    GetTime = oldTime
    timers[remote.duration - 2]()
    check(not popup.slam:IsShown() and not mine:IsShown() and not remoteHand:IsShown(), "Reveal clears table reactions")
    check(popup.playerName:GetText():find(remote.names[2], 1, true) and #chatSent == before + 2,
        "Remote reveal accounts for queue delay without repeating raid chat")
    check(not popup.award:IsShown(), "Remote raider cannot award")
    timers[9]()
    check(not popup:IsShown(), "Raider popup closes after the result")
    local names = {}
    for i = 1, 39 do names[i] = "Guest " .. i end
    names[40] = ns.Sync.SelfName()
    local function draw(list, serial)
        local drawInfo = { names = list, ticket = #list, serial = serial, duration = 20, startedAt = mockNow }
        for _, packet in ipairs(ns.Sync.EncodeSpin(session.id, 1, drawInfo)) do
            ns.Sync.OnAddonMessage(ns.Sync.PREFIX, packet, "RAID", session.ml)
        end
        timers[drawInfo.duration]()
    end
    draw(names, 4)
    check(popup.status:GetText():find("You won!", 1, true), "Winner sees a personal message")
    popup:GetScript("OnUpdate")(popup, 2)
    check(not popup:GetScript("OnUpdate") and fx.tile:GetWidth() == 64 and fx.stars[1]._alpha == 0,
        "Burst settles and stops while winner stays visible")
    check(popup:GetWidth() > narrowWidth and popup.tickets[40]:IsShown()
        and popup.tickets[21].owner == names[21], "Full raid uses two columns in transmitted order")
    check(popup.myTicket:GetText():find("#40", 1, true) and popup.highlight._anchor == popup.tickets[40],
        "Personal ticket and winner match in the second column")
    check(popup.pockets[40].pointer:IsShown() and popup.pockets[40].label:GetText() == "Aldric",
        "Full raid points to local ticket 40")
    draw({ "Guest One", "Guest Two" }, 5)
    check(not popup.pockets[40].pointer:IsShown() and not popup.pockets[40].label:IsShown()
        and not popup.pockets[1].pointer:IsShown(), "Spectator has no lingering personal arrows")
    check(popup:GetWidth() == narrowWidth and not popup.tickets[3]:IsShown() and not popup.tickets[40]:IsShown()
        and popup.myTicket:GetText() == "", "Smaller spectator draw clears old rows and personal number")
    timers[9]()
    playedSounds = {}
    session.ml = previousML
    C_Timer.After = after
end
local poll = ns.MasterLoot.StartPoll(1, { "Aldric Vance", "Talia Crest" })
check(poll ~= nil and ns.PromptWindow.PollFrame() and ns.PromptWindow.PollFrame():IsShown(), "StartPoll opens live Raid Poll popup")
check(#playedSounds == 1 and playedSounds[1].path:find("poll%.mp3") ~= nil, "StartPoll plays bundled poll.mp3 voice cue")
ns.db.settings.pollSound = false
check(not ns.MasterLoot.PlayPollSound(), "Disabling Raid Poll Voice Cue suppresses sound")
ns.db.settings.pollSound = true
ns.MasterLoot.CastPollVote(1, "Talia Crest")
ns.MasterLoot.ClosePoll(1)
do
    local session = ns.Session.active
    local blind = session.blindVoting
    session.blindVoting = true
    local votes = session.items[1].votes
    votes["Talia Crest"] = "Aldric Vance"
    ns.CouncilWindow.Refresh()
    local vote
    for _, btn in ipairs(buttons) do
        if btn.squares and btn._parent.candName == "Aldric Vance" then vote = btn end
    end
    check(vote.text:GetText() == "?" and not vote.squares[1]:IsShown(), "Blind voting hides the tally")
    local row = vote._parent
    local gear = row.gear[1]
    check(gear:IsShown() and gear.level:GetText() == "66"
        and gear.tile.bgFrame.border.top._color[1] == ns.Theme.QualityBorderColor(4),
        "Equipped gear shows item level and epic border")
    local award = row.awardBtn
    award:GetScript("OnEnter")(award)
    check(row.hoverWash:IsShown() and award._alpha == 1, "Hover lights the row and Award button")
    award:GetScript("OnLeave")(award)
    check(not row.hoverWash:IsShown() and award._alpha < 1, "Award button dims on leave")
    check(vote._parent.responseBg:IsShown(), "Response has a tinted background")
    vote:Click()
    ns.CouncilWindow.Refresh()
    check(row.voteStrip:IsShown() and vote.selected and vote.text:GetText() == "2" and vote.squares[2]:IsShown()
        and vote.squares[2]._color[1] == ns.Theme.accent[1]
        and vote.squares[3]._color[1] == ns.Theme.borderControl[1], "Click reveals two filled squares and one empty")
    votes.PeerA, votes.PeerB = "Aldric Vance", "Aldric Vance"
    ns.CouncilWindow.Refresh()
    check(vote.text:GetText() == "4" and vote.squares[3]._color[1] == ns.Theme.accent[1],
        "Vote count stays exact beyond three squares")
    vote:Click()
    ns.CouncilWindow.Refresh()
    check(not row.voteStrip:IsShown() and not vote.selected and not vote.squares[3]:IsShown() and vote.text:GetText() == "?",
        "Withdrawing a blind vote hides the tally again")
    votes.PeerA, votes.PeerB, votes["Talia Crest"] = nil, nil, nil
    session.blindVoting = blind
end
ns.MasterLoot.ToggleVote(1, "Aldric Vance")
local playAward, banner, reveals = ns.CouncilCelebration.Play, nil, 0
ns.CouncilCelebration.Play = function(parent, name)
    reveals = reveals + 1
    banner = playAward(parent, name)
    return banner
end
local awarded = ns.MasterLoot.AwardItem(1, "Talia Crest")
ns.CouncilWindow.Refresh()
check(reveals == 1 and banner:IsShown() and banner.winner:GetText() == "Talia Crest",
    "Award reveals the winner once across refreshes")
banner:GetScript("OnUpdate")(banner, 0.3)
check(banner.winner._alpha == 1 and banner.sparks[1][1]._alpha > 0, "Gold burst reveals the winner")
session.selectedIdx = 2
ns.CouncilWindow.Refresh()
check(not banner:IsShown() and not banner:GetScript("OnUpdate"), "Switching tabs stops the award animation")
session.selectedIdx = 1
ns.CouncilWindow.Refresh()
check(reveals == 1, "Revisiting an awarded item does not replay the burst")
session.selectedIdx = 2
ns.CouncilWindow.Refresh()
local other = session.items[2]
other.awardedTo, other.awardReason = "Guild Bank", "Bank"
ns.CouncilWindow.Refresh()
other.awardedTo, other.awardReason = nil, nil
ns.CouncilWindow.Refresh()
check(reveals == 1, "Guild Bank skips the celebration")
check(awarded, "AwardItem succeeded")
check(#givenLoot == 1 and givenLoot[1].slot == 1 and givenLoot[1].ci == 2, "GiveMasterLoot called with slot 1, candidate 2 (Talia)")
check(#chatSent == 4 and chatSent[1].ch == "RAID" and chatSent[4].ch == "RAID"
    and chatSent[2].msg:find("Casino Royale") and chatSent[3].msg:find("Casino Royale"),
    "Raid chat sends one tiebreaker, two casino results and one award")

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
check(reveals == 1, "Disenchant skips the celebration")
ns.CouncilCelebration.Play = playAward
local histAfterDE = ns.Store.SortedHistory(ns.Store.Guild())
check(#histAfterDE == 2 and histAfterDE[1].winner == "Aldric Vance" and histAfterDE[1].response == "Disenchant", "DE award recorded to #3 fallback winner on LOOT_SLOT_CLEARED")

-- Mounts must still reach the picker at epic auto-DE threshold.
ITEM_DB[99999] = { "Test Mount", "item:99999", 4, 60, 60, "Misc", "Mount", 1, "", "tex", 0, 15, 5 }
CORPSE_SLOTS = { "item:99999" }
g.setup.autoDeQuality = 4
mlPrompt:Hide()
onEvent(ns.EventFrame, "LOOT_READY")
check(mlPrompt:IsShown() and #givenLoot == 3, "Mount bypasses epic auto-DE")
local digest = ns.Sync.HistoryDigest(g)
local broadcast = ns.Sync.BroadcastHistoryEntry
local sentHistory = false
ns.Sync.BroadcastHistoryEntry = function() sentHistory = true end
CORPSE_SLOTS = { ITEM_DB[16800][2] }
local beforeAutoDE = #chatSent
onEvent(ns.EventFrame, "LOOT_READY")
onEvent(ns.EventFrame, "LOOT_SLOT_CLEARED", 1)
check(#givenLoot == 4 and givenLoot[4].ci == 2, "Auto-DE still transfers eligible loot")
check(#chatSent == beforeAutoDE, "Auto-DE drops stay out of raid links")
check(not sentHistory and ns.Sync.HistoryDigest(g) == digest, "Auto-DE never stores or broadcasts a history entry")
ns.Sync.BroadcastHistoryEntry = broadcast
g.setup.autoDeQuality = 3

-- Reset debug check (council-only debug role cannot edit guild settings)
ns.HandleSlash("settings")
ns.HandleSlash("history")
check(ns.HistoryWindow.Frame() and ns.HistoryWindow.Frame():IsShown(), "/dc history opens standalone History window")

-- A 15-entry ledger used to put the thirteenth delete button over Settings.
do
    local original = g.history
    g.history = {}
    for i = 1, 15 do
        ns.Store.AddHistoryEntry(g, { id = "entry-" .. i, time = mockNow - i, itemName = "Drop " .. i })
    end
    ns.HistoryWindow.Refresh()
    local rows = {}
    for _, button in ipairs(buttons) do
        local row = button._parent
        if row and row.delBtn == button and row.entry and row:IsShown() then
            rows[#rows + 1] = row
        end
    end
    check(#rows == 12 and rows[12].entry.id == "entry-12", "Twelve full history rows fit above the footer")
    local list = rows[1]._parent
    list:GetScript("OnMouseWheel")(list, -15)
    check(rows[1].entry.id == "entry-4" and rows[12].entry.id == "entry-15",
        "Scrolling reaches the oldest entry in the last full row")
    g.history = original
    ns.HistoryWindow.Refresh()
    check(rows[1].entry == histAfterDE[1] and not rows[3]:IsShown(), "Shorter history clamps the scroll offset")
end

ns.HandleSlash("debug on")
check(ns.Debug.IsActive(), "/dc debug on activates Debug Mode")

ns.HandleSlash("debug council")
check(not ns.MasterLoot.CanPlayerEditSetup(), "Debug Council-only role cannot edit guild setup")

-- Switch to Raider role: cannot edit setup, /dc test opens Raider Popup
ns.HandleSlash("debug raider")
check(not ns.MasterLoot.CanPlayerEditSetup(), "Debug Raider role cannot edit setup")
ns.HandleSlash("test")
check(ns.Session.active and ns.Session.active.isMock, "/dc test launches mock session")

local mockItems = ns.Session.active.items
check(mockItems[#mockItems].subTypeID == 5, "Debug loot includes a mount")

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

-- Exercise the winner action on a live mount with a changed selected tab.
do
    ns.HandleSlash("debug off")
    local s = ns.MasterLoot.StartSession("Test", {
        { itemID = 99999, name = "Test Mount", link = "item:99999", lootSlot = 1 },
        { itemID = 19372, name = "Helm", lootSlot = 2 },
    }, false)
    local after, timers = C_Timer.After, {}
    C_Timer.After = function(delay, fn) timers[delay] = fn end
    local before = #givenLoot
    local spin = ns.MasterLoot.Spin(1, { "Aldric Vance", "Talia Crest" })
    local popup = DancouncilRoulette
    popup.award:Click()
    check(#givenLoot == before and not s.items[1].awardedTo, "Cannot award during spin")
    timers[spin.duration]()
    s.selectedIdx = 2
    CORPSE_SLOTS[1] = "item:19372"
    popup.award:Click()
    check(not s.items[1].awardedTo and #givenLoot == before, "Reject replaced loot slot")
    CORPSE_SLOTS[1] = "item:99999"
    local candidates = GetMasterLootCandidate
    GetMasterLootCandidate = function() end
    popup.award:Click()
    check(not s.items[1].awardedTo and popup:IsShown(), "Missing winner leaves award retryable")
    GetMasterLootCandidate = candidates
    popup.award:Click()
    popup.award:Click()
    check(#givenLoot == before + 1 and givenLoot[#givenLoot].ci == spin.ticket
        and givenLoot[#givenLoot].slot == 1, "One transfer to exact winner on original slot")
    check(s.items[1].awardedTo == spin.winner and s.items[1].awardReason == "Casino Royale"
        and not s.items[2].awardedTo and not popup:IsShown(), "Award recorded and result dismissed")
    C_Timer.After = after
end

-- Remote awards reach ordinary raiders even with no visible council.
do
    ns.CouncilWindow.Frame():Hide()
    local fx = ns.LootFlight
    if fx and fx:IsShown() then fx:GetScript("OnUpdate")(fx, 3) end
    UIParent:SetSize(1280, 720)
    local button = makeObj("Button")
    button.IsVisible = function() return true end
    button.GetCenter = function() return 400, 40 end
    button.GetEffectiveScale = function() return 2 end
    _G.MainMenuBarBackpackButton = button
    local raid = ns.Session.Start({
        id = "flight", ml = "Talia Crest", items = {
            { itemID = 19372, name = "Helm" }, { itemID = 19379, name = "Tear" },
            { itemID = 19379, name = "Tear" }, { itemID = 19379, name = "Tear" },
        },
    })
    local function award(idx, winner, reason)
        local line = ns.Sync.EncodeAward(raid.id, idx, winner, reason, mockNow)
        ns.Sync.OnAddonMessage(ns.Sync.PREFIX, line, "RAID", raid.ml)
    end
    local me = ns.Sync.SelfName()
    award(1, raid.ml, "BiS")
    award(2, me, "Disenchant")
    check(not ns.LootFlight or not ns.LootFlight:IsShown(), "Other winners and DE do not trigger personal loot")
    award(3, me, "BiS")
    fx = ns.LootFlight
    check(fx and fx:IsShown() and fx.name:GetText():find("Tear") and not fx.bag:IsShown()
        and fx.destX == 800 and fx.destY == 80, "Remote award targets scaled backpack on an unselected item")
    local tick = fx:GetScript("OnUpdate")
    tick(fx, 1.5)
    check(fx.tile:GetWidth() < 62 and fx.trail[1]._alpha > 0, "Flying loot shrinks and trails sparks")
    award(3, me, "BiS")
    award(4, me, "BiS")
    check(fx.elapsed == 1.5, "Rapid awards do not restart the first flight")
    tick(fx, 0.5)
    check(fx.wave._alpha > 0, "Backpack pulses on arrival")
    _G.MainMenuBarBackpackButton = nil
    ns.Session.End()
    ns.Refresh()
    tick(fx, 1)
    check(fx:IsShown() and fx.elapsed == 0 and fx.bag:IsShown(), "Second identical drop uses fallback bag after session ends")
    tick(fx, 3)
    check(not fx:IsShown() and not fx:GetScript("OnUpdate"), "No duplicate flight or lingering update handler")
end

-- Load a separate UI with both optional addons present. Daylight can register
-- its skin before or after this addon, but must never double-dress a control.
do
    local addon = "Dancouncil"
    local oldEUI, oldDUI = _G.EllesmereUI, _G.DaylightUI
    local events, calls, view = {}, {}, {}
    local accent, font = 0.6, "DaylightFont"
    local skin
    function view.RegisterSkin(name, fn)
        assert(name == addon and skin == nil)
        skin = fn
        return true
    end
    _G.DaylightUI = { API = {
        major = 1,
        For = function(name) assert(name == addon); return view end,
        On = function(key, fn, name)
            assert(name == addon and not events[key], "Duplicate Daylight listener")
            events[key] = fn
        end,
        Font = function() return font end,
        Accent = function() return accent, 0.7, 0.8 end,
        GetSetting = function(scope, key)
            assert(scope == "general")
            if key == "textOutline" then return "OUTLINE" end
            return false
        end,
        Colors = function() return { TEXT = {0.91, 0.9, 0.89}, LABEL = {0.75, 0.65, 0.55} } end,
        CardColors = function() return { card = {0.10, 0.11, 0.12}, line = {1, 1, 1, 0.07} } end,
        Skin = function(frame, opts)
            assert(opts.window)
            calls[frame] = (calls[frame] or 0) + 1
        end,
    } }
    _G.EllesmereUI = { RegisterSkin = function() error("Two skins registered") end }
    local ui = setmetatable({}, { __index = ns })
    assert(loadfile("Theme.lua"))(addon, ui)
    assert(loadfile("Widgets.lua"))(addon, ui)
    events.Login()
    ui.Theme.Load()
    assert(ui.Theme.font == font and ui.Theme.fontFlags == "OUTLINE" and not ui.Theme.fontShadow)
    assert(ui.Theme.accent[1] == accent and ui.Theme.text[4] == 1 and ui.Theme.muted[3] == 0.55)
    assert(ui.Theme.bgRaised[3] == 0.12 and ui.Theme.hairline[4] == 0.07)
    assert(ui.Theme.skin == nil, "Do not style controls before the Daylight skin is enabled")
    skin({
        Button = function(_, host)
            assert(host == nil, "Ellesmere icon keys leaked to Daylight")
            calls.buttons = (calls.buttons or 0) + 1
        end,
        Inset = function() calls.inset = true end,
        Panel = function() calls.panel = true end,
        Close = function() calls.close = true end,
        Dropdown = function(control) calls.label = control.Text:GetText() end,
        EditBox = function(edit)
            -- Daylight keeps the existing height, even on a bare EditBox.
            local _, height = edit:GetFont()
            assert(height > 0, "Daylight cannot skin an edit box with zero font height")
            edit:SetFont("DaylightScaled", height * 1.2)
            assert(edit._autoFocus == false, "Council input cannot take the keyboard at login")
            edit:HookScript("OnEditFocusGained", function() calls.focus = true end)
        end,
        Check = function() calls.check = true end,
    })
    local win = ui.W.Window(addon .. "DaylightTest", 300, 180, "Test")
    local area = ui.W.Panel(win, "inset")
    ui.W.Panel(area, "raised")
    local button = ui.W.Button(area, "Go", 75, 22, function() calls.clicked = true end)
    button:Click()
    assert(calls.clicked and calls.close and calls.inset and calls.panel)
    assert(calls[win] == 1)
    win:GetScript("OnSizeChanged")(win)
    assert(calls[win] == 2, "Window shell follows resizing")
    ui.W.DropdownButton(area, "Pick", 90, function() end)
    assert(calls.label == "Pick", "Daylight sees a text dropdown")
    ui.W.IconButton(area, 24, function() end)
    ui.W.Toggle(area, "On", function() return false end, function() end)
    local box = ui.W.InputBox(area, 120, 22, "Find")
    box:GetScript("OnEditFocusGained")(box)
    assert(calls.buttons == 2 and calls.focus and calls.check)
    font, accent = "SecondFont", 0.25
    events.StyleChanged()
    assert(box:GetFont() == "DaylightScaled", "Daylight retains the scaled edit font on repaint")
    assert(ui.Theme.font == font and win.title:GetText():find("|cff40b3cc", 1, true))
    _G.DaylightUI.API.major = 2
    _G.EllesmereUI = nil
    local fallback = {}
    assert(loadfile("Theme.lua"))(addon, fallback)
    fallback.Theme.Load()
    assert(not fallback.Theme.daylight and not fallback.Theme.skin, "Unsupported API keeps standalone UI")
    _G.EllesmereUI, _G.DaylightUI = oldEUI, oldDUI
end

print(string.format("Smoke tests: %d passed, %d failed", passed, failed))
if failed > 0 then
    os.exit(1)
end
