local _, ns = ...

-- Dedicated Council / Voting window (/dc) with Marketplace-style loot item
-- icon tabs docked along the outer left edge and bare-bones candidate rows.
local Theme = ns.Theme
local W = ns.W

local CouncilWindow = {}
ns.CouncilWindow = CouncilWindow

local WIN_W = 632
local WIN_H = 420
local PAD = 12
local SIDE_TAB_SIZE = 34
local SIDE_TAB_GAP = 4
local MAX_SIDE_TABS = 10
local CAND_ROW_H = 28
local MAX_CAND_ROWS = 11

local win
local lootSideTabs = {}
local candRows = {}
local candOffset = 0
local candScroll
local itemHeader = {}
local activeBody
local emptyState

-- Helpers -------------------------------------------------------------------

local function showLinkTooltip(owner, linkOrID, fallbackName, anchor)
    if not GameTooltip then
        return
    end
    GameTooltip:SetOwner(owner, anchor or "ANCHOR_RIGHT")
    if type(linkOrID) == "string" and linkOrID:find("|Hitem:") then
        GameTooltip:SetHyperlink(linkOrID)
    elseif type(linkOrID) == "string" and linkOrID:find("^item:%d+") then
        GameTooltip:SetHyperlink(linkOrID)
    elseif type(linkOrID) == "number" and linkOrID > 0 then
        GameTooltip:SetHyperlink("item:" .. tostring(linkOrID))
    else
        GameTooltip:SetText(fallbackName or "Item", 1, 1, 1)
    end
    GameTooltip:Show()
end

local function itemTexture(itemID, fallback)
    if fallback then
        return fallback
    end
    if itemID and itemID > 0 then
        if C_Item and C_Item.GetItemIconByID then
            local tex = C_Item.GetItemIconByID(itemID)
            if tex then return tex end
        end
        if GetItemIcon then
            local tex = GetItemIcon(itemID)
            if tex then return tex end
        end
        if itemID == 16800 then
            return "Interface\\Icons\\INV_Boots_05"
        end
    end
    return "Interface\\Icons\\INV_Misc_QuestionMark"
end

-- Candidate rows ------------------------------------------------------------

local function createCandRow(parent, idx)
    local row = CreateFrame("Frame", nil, parent)
    row:SetHeight(CAND_ROW_H)
    row:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -((idx - 1) * CAND_ROW_H))
    row:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -10, -((idx - 1) * CAND_ROW_H))

    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    if idx % 2 == 0 then
        row.bg:SetColorTexture(unpack(Theme.rowAlt))
    else
        row.bg:SetColorTexture(0, 0, 0, 0)
    end

    row.name = W.Text(row, 12, Theme.text)
    row.name:SetPoint("LEFT", 6, 0)
    row.name:SetWidth(134)

    row.resp = W.Text(row, 11, Theme.muted)
    row.resp:SetPoint("LEFT", row.name, "RIGHT", 6, 0)
    row.resp:SetWidth(86)

    row.gear = {}
    for g = 1, 2 do
        local btn = CreateFrame("Button", nil, row)
        btn:SetSize(20, 20)
        btn:SetPoint("LEFT", row.resp, "RIGHT", 6 + (g - 1) * 24, 0)
        btn.tile = W.IconTile(btn, 20)
        btn.tile:SetAllPoints()
        btn:SetScript("OnEnter", function(self)
            if self.link then
                showLinkTooltip(self, self.link, "Equipped")
            end
        end)
        btn:SetScript("OnLeave", function()
            if GameTooltip then GameTooltip:Hide() end
        end)
        btn:Hide()
        row.gear[g] = btn
    end

    row.note = W.Text(row, 11, Theme.muted)
    row.note:SetPoint("LEFT", row.resp, "RIGHT", 58, 0)
    row.note:SetWidth(140)
    row.noteBtn = CreateFrame("Frame", nil, row)
    row.noteBtn:SetAllPoints(row.note)
    row.noteBtn:EnableMouse(true)
    W.Tooltip(row.noteBtn, function(tip)
        if row.fullNote and row.fullNote ~= "" then
            tip:SetText("Note", 1, 1, 1)
            tip:AddLine(row.fullNote, 0.85, 0.85, 0.85, true)
        end
    end)

    row.voteBtn = W.Button(row, "0", 62, 20, function()
        local s = ns.Session.active
        if s and row.candName then
            ns.MasterLoot.ToggleVote(s.selectedIdx, row.candName)
        end
    end)
    row.voteBtn:SetPoint("RIGHT", -76, 0)
    W.Tooltip(row.voteBtn, function(tip)
        if not row.candData then return end
        if not row.candData.votesVisible then
            tip:SetText("Blind Voting", 1, 1, 1)
            tip:AddLine("Votes reveal after you cast your vote.", 0.75, 0.75, 0.75, true)
            return
        end
        tip:SetText("Votes (" .. tostring(row.candData.votes) .. ")", 1, 1, 1)
        if #row.candData.voters == 0 then
            tip:AddLine("No votes yet.", 0.65, 0.65, 0.65)
        else
            for _, v in ipairs(row.candData.voters) do
                tip:AddLine(v, 0.9, 0.9, 0.9)
            end
        end
    end)

    row.awardBtn = W.Button(row, "Award", 66, 20, function()
        local s = ns.Session.active
        if s and row.candName then
            ns.MasterLoot.AwardItem(s.selectedIdx, row.candName)
        end
    end)
    row.awardBtn:SetPoint("RIGHT", -4, 0)

    return row
end

-- Window construction -------------------------------------------------------

local function buildWindow()
    if win then
        return win
    end
    win = W.Window("DancouncilCouncilWindow", WIN_W, WIN_H, "Council", function(point, relPoint, x, y)
        if ns.db and ns.db.settings then
            ns.db.settings.winPos = { point = point, relPoint = relPoint, x = x, y = y }
        end
    end)

    local pos = ns.db and ns.db.settings and ns.db.settings.winPos
    if pos and pos.point then
        win:ClearAllPoints()
        win:SetPoint(pos.point, UIParent, pos.relPoint or pos.point, pos.x or 0, pos.y or 0)
    end

    local body = CreateFrame("Frame", nil, win)
    body:SetPoint("TOPLEFT", win, "TOPLEFT", PAD, -(W.TITLE_BAR_HEIGHT + 8))
    body:SetPoint("BOTTOMRIGHT", win, "BOTTOMRIGHT", -PAD, W.FOOTER_BAR_HEIGHT + 8)

    -- Empty state
    emptyState = CreateFrame("Frame", nil, body)
    emptyState:SetAllPoints()
    local msg = W.Text(emptyState, 13, Theme.muted, "CENTER")
    msg:SetPoint("CENTER", 0, 14)
    msg:SetText("No active loot session.")

    local sub = W.Text(emptyState, 11, Theme.dim, "CENTER")
    sub:SetPoint("TOP", msg, "BOTTOM", 0, -6)
    sub:SetText("Open boss loot as Master Looter or run /dc test.")

    local testBtn = W.Button(emptyState, "Simulate Boss Loot", 148, 24, function()
        ns.Debug.SimulateBossLoot()
    end)
    testBtn:SetPoint("TOP", sub, "BOTTOM", 0, -14)
    testBtn:SetTint(Theme.accent)
    emptyState.testBtn = testBtn

    -- Active session view
    activeBody = CreateFrame("Frame", nil, body)
    activeBody:SetAllPoints()

    local bar = W.Panel(activeBody, "inset")
    bar:SetPoint("TOPLEFT", activeBody, "TOPLEFT", 0, 0)
    bar:SetPoint("TOPRIGHT", activeBody, "TOPRIGHT", 0, 0)
    bar:SetHeight(40)

    local iconBtn = CreateFrame("Button", nil, bar)
    iconBtn:SetSize(26, 26)
    iconBtn:SetPoint("LEFT", 8, 0)
    itemHeader.tile = W.IconTile(iconBtn, 26)
    itemHeader.tile:SetAllPoints()
    iconBtn:SetScript("OnEnter", function(self)
        if itemHeader.item then
            showLinkTooltip(self, itemHeader.item.link or itemHeader.item.itemID, itemHeader.item.name)
        end
    end)
    iconBtn:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)

    itemHeader.name = W.Text(bar, 12, Theme.text)
    itemHeader.name:SetPoint("TOPLEFT", iconBtn, "TOPRIGHT", 8, -1)
    itemHeader.name:SetWidth(285)

    itemHeader.meta = W.Text(bar, 10, Theme.muted)
    itemHeader.meta:SetPoint("BOTTOMLEFT", iconBtn, "BOTTOMRIGHT", 8, 1)

    itemHeader.endBtn = W.Button(bar, "End", 48, 20, function()
        ns.MasterLoot.EndSession()
    end)
    itemHeader.endBtn:SetPoint("RIGHT", -8, 0)

    itemHeader.bankBtn = W.Button(bar, "Bank", 50, 20, function()
        local s = ns.Session.active
        if s then
            ns.MasterLoot.AwardItem(s.selectedIdx, "Guild Bank", "Bank")
        end
    end)
    itemHeader.bankBtn:SetPoint("RIGHT", itemHeader.endBtn, "LEFT", -6, 0)

    itemHeader.deBtn = W.Button(bar, "DE", 40, 20, function()
        local s = ns.Session.active
        if s then
            ns.MasterLoot.AwardItem(s.selectedIdx, "Disenchant", "Disenchant")
        end
    end)
    itemHeader.deBtn:SetPoint("RIGHT", itemHeader.bankBtn, "LEFT", -6, 0)

    -- Column headers
    local cols = CreateFrame("Frame", nil, activeBody)
    cols:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -6)
    cols:SetPoint("TOPRIGHT", bar, "BOTTOMRIGHT", 0, -6)
    cols:SetHeight(16)
    local function colLbl(text, x)
        local l = W.Text(cols, 10, Theme.dim)
        l:SetPoint("LEFT", x, 0)
        l:SetText(text)
    end
    colLbl("PLAYER", 6)
    colLbl("RESPONSE", 146)
    colLbl("GEAR", 238)
    colLbl("NOTE", 290)
    colLbl("VOTES", 456)

    -- Candidate list
    local list = CreateFrame("Frame", nil, activeBody)
    list:SetPoint("TOPLEFT", cols, "BOTTOMLEFT", 0, -2)
    list:SetPoint("BOTTOMRIGHT", activeBody, "BOTTOMRIGHT", 0, 0)
    list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel", function(_, delta)
        local s = ns.Session.active
        if not s then return end
        local total = #ns.Session.BuildCandidateRows(s.selectedIdx, ns.Sync.SelfName())
        candOffset = math.max(0, math.min(math.max(0, total - MAX_CAND_ROWS), candOffset - delta))
        CouncilWindow.Refresh()
    end)

    candScroll = W.ScrollBar(list, function(off)
        candOffset = off
        CouncilWindow.Refresh()
    end)
    candScroll:SetPoint("TOPRIGHT", list, "TOPRIGHT", 0, 0)
    candScroll:SetPoint("BOTTOMRIGHT", list, "BOTTOMRIGHT", 0, 0)

    for i = 1, MAX_CAND_ROWS do
        candRows[i] = createCandRow(list, i)
    end

    -- Marketplace-style loot item icon tabs docked along the LEFT outer edge.
    for i = 1, MAX_SIDE_TABS do
        local tab = W.IconButton(win, SIDE_TAB_SIZE, function(self)
            if ns.Session.active and self.itemIdx then
                ns.Session.active.selectedIdx = self.itemIdx
                candOffset = 0
                CouncilWindow.Refresh()
            end
        end, { side = "left" })
        tab:SetPoint("TOPRIGHT", win, "TOPLEFT", -2, -(W.TITLE_BAR_HEIGHT + 10) - (i - 1) * (SIDE_TAB_SIZE + SIDE_TAB_GAP))
        tab:HookScript("OnEnter", function(self)
            if self.item then
                showLinkTooltip(self, self.item.link or self.item.itemID, self.item.name, "ANCHOR_LEFT")
                if self.item.awardedTo and GameTooltip then
                    GameTooltip:AddLine(" ")
                    GameTooltip:AddLine("Awarded to " .. self.item.awardedTo, 0.24, 0.86, 0.48)
                    GameTooltip:Show()
                end
            end
        end)
        tab:HookScript("OnLeave", function()
            if GameTooltip then GameTooltip:Hide() end
        end)
        tab:Hide()
        lootSideTabs[i] = tab
    end

    -- Footer bar: status + quick links to History & Settings (cleanly padded inside 34px footer)
    win.footerLeft = W.Text(win, 10, Theme.muted)
    win.footerLeft:SetPoint("BOTTOMLEFT", win, "BOTTOMLEFT", PAD, 11)

    local settingsBtn = W.Button(win, "Settings", 68, 22, function()
        if ns.Settings then ns.Settings.Open() end
    end)
    settingsBtn:SetPoint("BOTTOMRIGHT", win, "BOTTOMRIGHT", -PAD, 6)

    local histBtn = W.Button(win, "History", 64, 22, function()
        if ns.HistoryWindow then ns.HistoryWindow.Show() end
    end)
    histBtn:SetPoint("RIGHT", settingsBtn, "LEFT", -6, 0)

    return win
end

-- Refresh -------------------------------------------------------------------

local function refreshSideTabs()
    local s = ns.Session.active
    local items = s and s.items or {}
    for i = 1, MAX_SIDE_TABS do
        local tab = lootSideTabs[i]
        local item = items[i]
        if tab then
            if item then
                tab.itemIdx = i
                tab.item = item
                tab:SetIcon(itemTexture(item.itemID, item.texture))
                tab:SetQuality(item.quality)
                tab:SetAwarded(item.awardedTo ~= nil)
                tab:SetSelected(s.selectedIdx == i)
                tab:Show()
            else
                tab.itemIdx = nil
                tab.item = nil
                tab:Hide()
            end
        end
    end
end

function CouncilWindow.Refresh()
    if not win then
        return
    end
    local dbg = ns.Debug and ns.Debug.IsActive()
    win.subtitle:SetText(dbg and ("DEBUG · " .. tostring(ns.Debug.Role()):upper()) or "")
    local guildKey = ns.Store.ActiveGuildKey()
    local peers = ns.Sync.PeerCount()
    if dbg then
        win.footerLeft:SetText(Theme.Hex(Theme.accent) .. "Debug Mode active|r")
    elseif guildKey and guildKey ~= ns.Store.LOCAL_GUILD then
        win.footerLeft:SetText(guildKey .. "  ·  " .. peers .. (peers == 1 and " peer" or " peers"))
    else
        win.footerLeft:SetText("Solo / Local")
    end

    refreshSideTabs()

    local s = ns.Session.active
    if not s or #s.items == 0 then
        emptyState:Show()
        activeBody:Hide()
        emptyState.testBtn:SetShown(dbg == true)
        return
    end
    emptyState:Hide()
    activeBody:Show()

    if not s.items[s.selectedIdx] then
        s.selectedIdx = 1
    end
    local cur = s.items[s.selectedIdx]
    itemHeader.item = cur
    itemHeader.tile.icon:SetTexture(itemTexture(cur.itemID, cur.texture))
    itemHeader.tile:SetQuality(cur.quality)
    itemHeader.name:SetText(Theme.QualityHex(cur.quality) .. (cur.name or "Item") .. "|r")

    local status = cur.awardedTo
        and (Theme.Hex(Theme.good) .. "Awarded to " .. cur.awardedTo .. " (" .. (cur.awardReason or "") .. ")|r")
        or (s.boss .. (s.blindVoting and "  ·  Blind Voting" or ""))
    itemHeader.meta:SetText(status)

    local isML = ns.MasterLoot.IsMasterLooter()
    local isCouncil = ns.MasterLoot.IsPlayerCouncil()
    itemHeader.deBtn:SetShown(isML and not cur.awardedTo)
    itemHeader.bankBtn:SetShown(isML and not cur.awardedTo)
    itemHeader.endBtn:SetShown(isML)

    local rows = ns.Session.BuildCandidateRows(s.selectedIdx, ns.Sync.SelfName())
    local maxOff = math.max(0, #rows - MAX_CAND_ROWS)
    if candOffset > maxOff then
        candOffset = maxOff
    end
    candScroll:Update(candOffset, MAX_CAND_ROWS, #rows)

    for i = 1, MAX_CAND_ROWS do
        local data = rows[candOffset + i]
        local row = candRows[i]
        if data then
            row.candName = data.name
            row.candData = data
            row:SetAlpha((data.group == 3) and 0.55 or 1)
            row.name:SetText(Theme.ClassHex(data.class) .. data.name .. "|r")

            if data.response then
                row.resp:SetText("|cff" .. ns.ColorToHex(data.response.color) .. data.response.label .. "|r")
            elseif data.hasAddon then
                row.resp:SetText(Theme.Hex(Theme.dim) .. "Waiting|r")
            else
                row.resp:SetText(Theme.Hex(Theme.dim) .. "No addon|r")
            end

            local gears = { data.response and data.response.gear1, data.response and data.response.gear2 }
            for g = 1, 2 do
                local btn = row.gear[g]
                local gLink = gears[g]
                if gLink then
                    btn.link = gLink
                    btn.tile.icon:SetTexture(itemTexture(ns.ItemIDFromLink(gLink)))
                    btn:Show()
                else
                    btn.link = nil
                    btn:Hide()
                end
            end

            row.fullNote = data.response and data.response.note or ""
            row.note:SetText(row.fullNote)

            if data.votesVisible then
                row.voteBtn:SetLabel(data.votedByMe and ("* " .. data.votes) or tostring(data.votes))
            else
                row.voteBtn:SetLabel(data.votedByMe and "* ?" or "?")
            end
            row.voteBtn:SetSelected(data.votedByMe)
            row.voteBtn:SetDisabled(not isCouncil or cur.awardedTo ~= nil)

            row.awardBtn:SetShown(isML or data.isWinner)
            if data.isWinner then
                row.awardBtn:SetLabel("Winner")
                row.awardBtn:SetTint(Theme.good)
                row.awardBtn:SetDisabled(true)
            else
                row.awardBtn:SetLabel("Award")
                row.awardBtn:SetTint(nil)
                row.awardBtn:SetDisabled(cur.awardedTo ~= nil)
            end
            row:Show()
        else
            row.candName = nil
            row.candData = nil
            row:Hide()
        end
    end
end

function CouncilWindow.Show()
    buildWindow()
    CouncilWindow.Refresh()
    win:Show()
end

function CouncilWindow.Toggle()
    buildWindow()
    if win:IsShown() then
        win:Hide()
    else
        CouncilWindow.Refresh()
        win:Show()
    end
end

function CouncilWindow.Frame()
    return win
end

ns.OnRefresh(function()
    if win and win:IsShown() then
        CouncilWindow.Refresh()
    end
end)
