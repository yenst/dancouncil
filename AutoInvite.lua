local _, ns = ...

-- Personal whisper invites. Keep the original sender for InviteUnit, including
-- Forever surnames and any realm suffix. GUIDs disambiguate roster matches.
local AutoInvite = {}
ns.AutoInvite = AutoInvite

local PARTY_SIZE = 5
local RAID_SIZE = MAX_RAID_MEMBERS or 40
local INVITE_TIMEOUT = 60
local CONVERSION_TIMEOUT = 10

-- Track party invitations until accepted, and hold new requests in order
-- while the server switches the roster from party units to raid units.
local invited = {}
local waiting

function AutoInvite.SetKeyword(text)
    local keyword = ns.Trim(text)
    if ns.db.settings.inviteKeyword == keyword then return end
    ns.db.settings.inviteKeyword = keyword
    invited = {}
    waiting = nil
end

function AutoInvite.Matches(keyword, message)
    local key = ns.Trim(keyword)
    return key ~= "" and key:lower() == ns.Trim(message):lower()
end

-- Group checks --------------------------------------------------------------

local function canInvite()
    if not IsInGroup() then return true end
    if UnitIsGroupLeader("player") then return true end
    return IsInRaid() and UnitIsGroupAssistant("player")
end

local function matchesUnit(request, unit)
    local guid = UnitGUID(unit)
    if request.guid and guid then return request.guid == guid end
    if unit == "player" then return request.name == ns.Sync.SelfName() end
    return request.name == ns.UnitFullName(unit)
end

local function isMember(request)
    if matchesUnit(request, "player") then return true end
    local raid = IsInRaid()
    local count = GetNumGroupMembers()
    if not raid then count = count - 1 end
    local prefix = raid and "raid" or "party"
    for i = 1, count do
        if matchesUnit(request, prefix .. i) then return true end
    end
    return false
end

-- Raid conversion -----------------------------------------------------------

local function invite(request)
    local send = C_PartyInfo and C_PartyInfo.InviteUnit or InviteUnit
    if not send then return end
    if not IsInRaid() then
        invited[request.sender] = request
        C_Timer.After(INVITE_TIMEOUT, function()
            if invited[request.sender] == request then invited[request.sender] = nil end
        end)
    end
    send(request.sender)
end

local function convert(request)
    local convertToRaid = C_PartyInfo and C_PartyInfo.ConvertToRaid or ConvertToRaid
    if not convertToRaid then return end
    if waiting then
        if not request then return end
        for _, queued in ipairs(waiting) do
            if queued.sender == request.sender then return end
        end
        if #waiting < RAID_SIZE - PARTY_SIZE then
            waiting[#waiting + 1] = request
        end
        return
    end

    local queue = { request }
    waiting = queue
    -- A refused conversion must never release old invites into a later raid.
    C_Timer.After(CONVERSION_TIMEOUT, function()
        if waiting == queue then waiting = nil end
    end)
    convertToRaid()
end

local function inviteWaitingPlayers()
    local queue = waiting or {}
    waiting = nil
    local slots = RAID_SIZE - GetNumGroupMembers()
    for _, request in ipairs(queue) do
        if slots <= 0 then break end
        if not isMember(request) then
            invite(request)
            slots = slots - 1
        end
    end
end

-- Events --------------------------------------------------------------------

function AutoInvite.OnRosterUpdate()
    if not waiting and not next(invited) then return end
    if not IsInGroup() or not canInvite() then
        waiting = nil
        invited = {}
        return
    end
    if IsInRaid() then
        invited = {}
        inviteWaitingPlayers()
        return
    end

    -- Only convert on a join if a whisper invite filled the party. A saved
    -- keyword alone must not turn unrelated dungeon groups into raids.
    for sender, request in pairs(invited) do
        if isMember(request) then
            invited[sender] = nil
            if GetNumGroupMembers() >= PARTY_SIZE then
                convert()
            end
        end
    end
end

function AutoInvite.OnWhisper(message, sender, guid)
    if canaccessvalue and (not canaccessvalue(message) or not canaccessvalue(sender) or not canaccessvalue(guid)) then
        return
    end
    if not ns.db or not AutoInvite.Matches(ns.db.settings.inviteKeyword, message) then return end
    local name = ns.ShortName(sender)
    if name == "" or not canInvite() then return end
    local request = { name = name, sender = sender, guid = guid }
    if isMember(request) then return end

    local size = GetNumGroupMembers()
    if size >= RAID_SIZE then return end
    if not IsInRaid() and size >= PARTY_SIZE then
        convert(request)
        return
    end
    invite(request)
end
