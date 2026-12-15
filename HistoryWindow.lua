local _, ns = ...

-- Dedicated standalone Loot History window (/dc history): searchable/filterable
-- infinite guild-synced ledger, Copy CSV dialog, and guild-synced deletion.
local Theme = ns.Theme
local W = ns.W

local HistoryWindow = {}
ns.HistoryWindow = HistoryWindow

local WIN_W = 660
local WIN_H = 440
local PAD = 12
local BODY_PAD_Y = 8
local SEARCH_H = 22
local COLUMN_GAP = 8
local COLUMN_H = 16
local LIST_GAP = 2
local ROW_H = 26
-- WoW frames don't clip children, including the last row's delete button.
local BODY_H = WIN_H - W.TITLE_BAR_HEIGHT - W.FOOTER_BAR_HEIGHT - 2 * BODY_PAD_Y
local LIST_H = BODY_H - SEARCH_H - COLUMN_GAP - COLUMN_H - LIST_GAP
local MAX_ROWS = math.floor(LIST_H / ROW_H)

local win
local rows = {}
local scrollOffset = 0
local scrollBar
local query = ""
local countText
local csvDialog

-- Helpers -------------------------------------------------------------------

local function showLinkTooltip(owner, linkOrID, fallbackName)
    if not GameTooltip then
        return
    end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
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

local function resolveQuality(entry)
    if entry.itemID and entry.itemID > 0 then
        local fn = (C_Item and C_Item.GetItemInfo) or GetItemInfo
        if fn then
            local _, _, q = fn(entry.itemID)
            if type(q) == "number" then
                return q
            end
        end
    end
    return tonumber(entry.itemQuality) or 4
end
local function itemTexture(itemID)
    if itemID and itemID > 0 then
        if C_Item and C_Item.GetItemIconByID then
            local tex = C_Item.GetItemIconByID(itemID)
            if tex then return tex end
        end
        if GetItemIcon then
            local tex = GetItemIcon(itemID)
            if tex then return tex end
        end
    end
    return "Interface\\Icons\\INV_Misc_QuestionMark"
end

-- Copy CSV dialog -----------------------------------------------------------

local function showCSVDialog(csvText)
    if not csvDialog then
        csvDialog = W.Window("DancouncilCSVDialog", 500, 300, "Copy CSV")
        local scroll = CreateFrame("ScrollFrame", nil, csvDialog, "UIPanelScrollFrameTemplate")
        scroll:SetPoint("TOPLEFT", csvDialog, "TOPLEFT", PAD, -(W.TITLE_BAR_HEIGHT + 8))
        scroll:SetPoint("BOTTOMRIGHT", csvDialog, "BOTTOMRIGHT", -28, W.FOOTER_BAR_HEIGHT + 8)

        local eb = CreateFrame("EditBox", nil, scroll)
        eb:SetMultiLine(true)
        eb:SetWidth(452)
        eb:SetAutoFocus(true)
        W.SetFont(eb, 11)
        eb:SetTextColor(unpack(Theme.text))
        eb:SetScript("OnEscapePressed", function() csvDialog:Hide() end)
        scroll:SetScrollChild(eb)
        csvDialog.editBox = eb

        local hint = W.Text(csvDialog, 10, Theme.muted)
        hint:SetPoint("BOTTOMLEFT", csvDialog, "BOTTOMLEFT", PAD, 11)
        hint:SetText("Press Ctrl+C to copy")
    end
    csvDialog.editBox:SetText(csvText or "")
    csvDialog:Show()
    csvDialog.editBox:HighlightText()
    csvDialog.editBox:SetFocus()
end

-- Row construction ----------------------------------------------------------

local function createRow(parent, idx)
    local row = CreateFrame("Frame", nil, parent)
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -((idx - 1) * ROW_H))
    row:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -10, -((idx - 1) * ROW_H))

    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    if idx % 2 == 0 then
        row.bg:SetColorTexture(unpack(Theme.rowAlt))
    else
        row.bg:SetColorTexture(0, 0, 0, 0)
    end

    local iconBtn = CreateFrame("Button", nil, row)
    iconBtn:SetSize(20, 20)
    iconBtn:SetPoint("LEFT", 4, 0)
    row.tile = W.IconTile(iconBtn, 20)
    row.tile:SetAllPoints()
    iconBtn:SetScript("OnEnter", function(self)
        if row.entry then
            showLinkTooltip(self, row.entry.itemLink or row.entry.itemID, row.entry.itemName)
        end
    end)
    iconBtn:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)

    row.item = W.Text(row, 11, Theme.text)
    row.item:SetPoint("LEFT", iconBtn, "RIGHT", 6, 0)
    row.item:SetWidth(180)

    row.winner = W.Text(row, 11, Theme.text)
    row.winner:SetPoint("LEFT", row.item, "RIGHT", 6, 0)
    row.winner:SetWidth(116)

    row.resp = W.Text(row, 11, Theme.muted)
    row.resp:SetPoint("LEFT", row.winner, "RIGHT", 6, 0)
    row.resp:SetWidth(76)

    row.boss = W.Text(row, 11, Theme.muted)
    row.boss:SetPoint("LEFT", row.resp, "RIGHT", 6, 0)
    row.boss:SetWidth(104)

    row.date = W.Text(row, 10, Theme.dim, "RIGHT")
    row.date:SetPoint("RIGHT", -26, 0)
    row.date:SetWidth(90)

    row.delBtn = W.GlyphButton(row, W.ICONS.close, "x", 18, 18, function()
        if not row.entry or not ns.MasterLoot.CanPlayerEditSetup() then
            return
        end
        local g = ns.Store.Guild()
        if g then
            local stamp = ns.Now()
            local id = row.entry.id
            local wasMock = row.entry.mock
            if ns.Store.DeleteHistoryEntry(g, id, stamp) and not wasMock then
                ns.Sync.BroadcastTombstone(id, stamp)
            end
            ns.Refresh()
        end
    end, 9)
    row.delBtn:SetPoint("RIGHT", -2, 0)
    W.Tooltip(row.delBtn, function(tip)
        tip:SetText("Delete entry", 1, 1, 1)
        tip:AddLine("Removes this entry across the guild.", 0.75, 0.75, 0.75)
    end)

    return row
end

-- Window construction -------------------------------------------------------

local function buildWindow()
    if win then
        return win
    end
    win = W.Window("DancouncilHistoryWindow", WIN_W, WIN_H, "Loot History", function(point, relPoint, x, y)
        if ns.db and ns.db.settings then
            ns.db.settings.histPos = { point = point, relPoint = relPoint, x = x, y = y }
        end
    end)

    local pos = ns.db and ns.db.settings and ns.db.settings.histPos
    if pos and pos.point then
        win:ClearAllPoints()
        win:SetPoint(pos.point, UIParent, pos.relPoint or pos.point, pos.x or 0, pos.y or 0)
    end

    local body = CreateFrame("Frame", nil, win)
    body:SetPoint("TOPLEFT", win, "TOPLEFT", PAD, -(W.TITLE_BAR_HEIGHT + BODY_PAD_Y))
    body:SetPoint("BOTTOMRIGHT", win, "BOTTOMRIGHT", -PAD, W.FOOTER_BAR_HEIGHT + BODY_PAD_Y)

    local search = W.InputBox(body, 250, SEARCH_H, "Search item, winner, boss...", function(text)
        query = text
        scrollOffset = 0
        HistoryWindow.Refresh()
    end)
    search:SetPoint("TOPLEFT", 0, 0)

    local csvBtn = W.Button(body, "Copy CSV", 84, SEARCH_H, function()
        local g = ns.Store.Guild()
        local entries = ns.Store.SortedHistory(g, query)
        showCSVDialog(ns.Store.ToCSV(entries))
    end)
    csvBtn:SetPoint("TOPRIGHT", 0, 0)

    countText = W.Text(body, 11, Theme.muted, "RIGHT")
    countText:SetPoint("RIGHT", csvBtn, "LEFT", -10, 0)

    local cols = CreateFrame("Frame", nil, body)
    cols:SetPoint("TOPLEFT", search, "BOTTOMLEFT", 0, -COLUMN_GAP)
    cols:SetPoint("TOPRIGHT", csvBtn, "BOTTOMRIGHT", 0, -COLUMN_GAP)
    cols:SetHeight(COLUMN_H)
    local function colLbl(text, x)
        local l = W.Text(cols, 10, Theme.dim)
        l:SetPoint("LEFT", x, 0)
        l:SetText(text)
    end
    colLbl("ITEM", 30)
    colLbl("WINNER", 216)
    colLbl("RESPONSE", 338)
    colLbl("BOSS", 420)
    colLbl("DATE", 542)

    local list = CreateFrame("Frame", nil, body)
    list:SetPoint("TOPLEFT", cols, "BOTTOMLEFT", 0, -LIST_GAP)
    list:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, 0)
    list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel", function(_, delta)
        local total = #ns.Store.SortedHistory(ns.Store.Guild(), query)
        scrollOffset = math.max(0, math.min(math.max(0, total - MAX_ROWS), scrollOffset - delta))
        HistoryWindow.Refresh()
    end)

    scrollBar = W.ScrollBar(list, function(off)
        scrollOffset = off
        HistoryWindow.Refresh()
    end)
    scrollBar:SetPoint("TOPRIGHT", list, "TOPRIGHT", 0, 0)
    scrollBar:SetPoint("BOTTOMRIGHT", list, "BOTTOMRIGHT", 0, 0)

    for i = 1, MAX_ROWS do
        rows[i] = createRow(list, i)
    end

    win.footerLeft = W.Text(win, 10, Theme.muted)
    win.footerLeft:SetPoint("BOTTOMLEFT", win, "BOTTOMLEFT", PAD, 11)

    local settingsBtn = W.Button(win, "Settings", 68, 22, function()
        if ns.Settings then ns.Settings.Open() end
    end)
    settingsBtn:SetPoint("BOTTOMRIGHT", win, "BOTTOMRIGHT", -PAD, 6)

    local councilBtn = W.Button(win, "Council", 64, 22, function()
        if ns.CouncilWindow then ns.CouncilWindow.Show() end
    end)
    councilBtn:SetPoint("RIGHT", settingsBtn, "LEFT", -6, 0)

    return win
end

-- Refresh -------------------------------------------------------------------

function HistoryWindow.Refresh()
    if not win then
        return
    end
    local g = ns.Store.Guild()
    local entries = ns.Store.SortedHistory(g, query)
    local canDel = ns.MasterLoot.CanPlayerEditSetup()

    local n = #entries
    countText:SetText(n == 1 and "1 entry" or (n .. " entries"))

    local guildKey = ns.Store.ActiveGuildKey()
    local peers = ns.Sync.PeerCount()
    if guildKey and guildKey ~= ns.Store.LOCAL_GUILD then
        win.footerLeft:SetText(guildKey .. "  ·  " .. peers .. (peers == 1 and " peer" or " peers"))
    else
        win.footerLeft:SetText("Local history")
    end

    local maxOff = math.max(0, n - MAX_ROWS)
    if scrollOffset > maxOff then
        scrollOffset = maxOff
    end
    scrollBar:Update(scrollOffset, MAX_ROWS, n)

    for i = 1, MAX_ROWS do
        local e = entries[scrollOffset + i]
        local row = rows[i]
        if e then
            local q = resolveQuality(e)
            row.entry = e
            row.tile.icon:SetTexture(itemTexture(e.itemID))
            row.tile:SetQuality(q)
            local tag = e.mock and "|cfff0b946[D] |r" or ""
            row.item:SetText(tag .. Theme.QualityHex(q) .. (e.itemName or "Item") .. "|r")
            row.winner:SetText(Theme.ClassHex(e.winnerClass) .. (e.winner or "") .. "|r")
            row.resp:SetText("|cff" .. ns.ColorToHex(e.responseColor) .. (e.response or "") .. "|r")
            row.boss:SetText(e.boss or "")
            row.date:SetText(ns.Store.FormatDate(e.time):sub(6))
            row.delBtn:SetShown(canDel)
            row:Show()
        else
            row.entry = nil
            row:Hide()
        end
    end
end

function HistoryWindow.Show()
    buildWindow()
    HistoryWindow.Refresh()
    win:Show()
end

function HistoryWindow.Toggle()
    buildWindow()
    if win:IsShown() then
        win:Hide()
    else
        HistoryWindow.Refresh()
        win:Show()
    end
end

function HistoryWindow.Frame()
    return win
end

ns.OnRefresh(function()
    if win and win:IsShown() then
        HistoryWindow.Refresh()
    end
end)
