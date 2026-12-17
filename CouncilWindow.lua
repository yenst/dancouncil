local _, ns = ...

-- Dedicated Council / Voting window (/dc) with Marketplace-style loot item
-- icon tabs docked along the outer left edge and interactive candidate rows.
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
local ACTION_BUTTON_SIZE = 26
local ACTION_GLYPH_SIZE = 18
local BODY_PAD_Y = 8
local ITEM_BAR_H = 40
local ITEM_ICON_SIZE = 34
local META_WIDTH = 230
local PROGRESS_X = 386
local HEADER_TEXT_WIDTH = PROGRESS_X - ITEM_ICON_SIZE - 16
local GEAR_SIZE = 17
local GEAR_SPACING = 24
local GEAR_LEVEL_SIZE = 9
local VOTE_STRIP_WIDTH = 3
local AWARD_IDLE_ALPHA = 0.65
local COLUMN_GAP = 6
local COLUMN_H = 16
local LIST_GAP = 2
local CAND_ROW_H = 28
local VOTE_SQUARES = 3
local SQUARE_SIZE = 9
local SQUARE_GAP = 3
local VOTE_INSET = 5
local VOTE_HEIGHT = 20
local RESPONSE_ALPHA = 0.16
-- WoW frames don't clip children. Only create rows that fit above the footer.
local BODY_H = WIN_H - W.TITLE_BAR_HEIGHT - W.FOOTER_BAR_HEIGHT - 2 * BODY_PAD_Y
local LIST_H = BODY_H - ITEM_BAR_H - COLUMN_GAP - COLUMN_H - LIST_GAP
local MAX_CAND_ROWS = math.floor(LIST_H / CAND_ROW_H)

local win
local lootSideTabs = {}
local candRows = {}
local candOffset = 0
local candScroll
local itemHeader = {}
local activeBody
local emptyState

-- Contender picker popover (shared by Roll, Poll and Casino Royale)
local PICKER_W = 248
local PICKER_ROW_H = 24
local MAX_PICKER_ROWS = 8
local pickerMenu
local pickerRows = {}
local pickerResponders = {}
local pickerChecked = {}
local pickerOffset = 0
local PICKER_TITLES = { roll = "Roll Contenders", poll = "Poll Contenders", roulette = "Casino Royale" }
local PICKER_VERBS = { roll = "Roll", poll = "Start Poll", roulette = "Spin" }
local pickerMode = "roll"
local pickerItem
local pickerTitle
local pickerGoBtn

-- Right-click candidate context menu
local CTX_W = 190
local CTX_ROW_H = 22
local MAX_CTX_ROWS = 12
local ctxMenu
local ctxTitle
local ctxRows = {}
local ctxTarget = nil
local openRowContextMenu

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

-- Candidate rows ------------------------------------------------------------

local function addVoteSquares(btn)
    btn.squares = {}
    for i = 1, VOTE_SQUARES do
        local square = btn:CreateTexture(nil, "ARTWORK")
        square:SetSize(SQUARE_SIZE, SQUARE_SIZE)
        square:SetPoint("LEFT", VOTE_INSET + (i - 1) * (SQUARE_SIZE + SQUARE_GAP), 0)
        btn.squares[i] = square
    end
end

local function refreshVoteButton(btn, data)
    btn:SetSelected(data.votedByMe)
    for i, square in ipairs(btn.squares) do
        square:SetShown(data.votesVisible)
        local color = Theme.borderControl
        if i <= data.votes then color = Theme.accent end
        square:SetColorTexture(unpack(color))
    end

    btn.text:ClearAllPoints()
    if not data.votesVisible then
        btn.text:SetPoint("CENTER")
        btn:SetLabel("?")
        return
    end
    -- The squares are a quick tally. The number remains exact beyond three.
    btn.text:SetPoint("RIGHT", -VOTE_INSET, 0)
    btn:SetLabel(tostring(data.votes))
end

local function refreshResponse(row, data)
    row.responseBg:SetShown(data.response ~= nil)
    if data.response then
        local hex = ns.ColorToHex(data.response.color)
        local rgb = ns.HexToColor(hex)
        row.responseBg:SetColorTexture(rgb[1], rgb[2], rgb[3], RESPONSE_ALPHA)
        row.resp:SetText("|cff" .. hex .. data.response.label .. "|r")
    elseif data.hasAddon then
        row.resp:SetText(Theme.Hex(Theme.dim) .. "Waiting|r")
    else
        row.resp:SetText(Theme.Hex(Theme.dim) .. "No addon|r")
    end
end

local function addGear(row)
    row.gear = {}
    for g = 1, 2 do
        local btn = CreateFrame("Button", nil, row)
        btn:SetSize(GEAR_SIZE, CAND_ROW_H)
        btn:SetPoint("LEFT", row.resp, "RIGHT", 6 + (g - 1) * GEAR_SPACING, 0)
        btn.tile = W.IconTile(btn, GEAR_SIZE)
        btn.tile:SetPoint("TOP", 0, -1)
        btn.level = W.Text(btn, GEAR_LEVEL_SIZE, Theme.text, "CENTER")
        btn.level:SetPoint("TOP", btn.tile, "BOTTOM", 0, 0)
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
end

local function refreshGear(btn, link, level)
    btn.link = link
    if not link then
        btn:Hide()
        return
    end
    local lookup = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local quality
    if lookup then
        local _, _, rarity = lookup(link)
        quality = rarity
    end
    btn.tile:SetQuality(quality)
    btn.tile.icon:SetTexture(W.ItemTexture(ns.ItemIDFromLink(link)))
    btn.level:SetText(level and level > 0 and tostring(level) or "")
    btn:Show()
end

local function refreshAwardAlpha(btn)
    if btn.disabled then return end
    btn:SetAlpha(btn.hover and 1 or AWARD_IDLE_ALPHA)
end

local function addRowHighlights(row)
    row.voteStrip = row:CreateTexture(nil, "ARTWORK")
    row.voteStrip:SetSize(VOTE_STRIP_WIDTH, VOTE_HEIGHT)
    row.voteStrip:SetPoint("LEFT")
    local wash = row:CreateTexture(nil, "BACKGROUND", nil, 1)
    row.hoverWash = wash
    wash:SetAllPoints()
    wash:SetColorTexture(unpack(Theme.hoverWash))
    wash:Hide()
    local function enter() wash:Show() end
    local function leave() wash:Hide() end
    -- Child controls take mouse focus from the row.
    for _, target in ipairs({ row, row.gear[1], row.gear[2], row.noteBtn, row.voteBtn, row.awardBtn }) do
        target:HookScript("OnEnter", enter)
        target:HookScript("OnLeave", leave)
    end
    row:HookScript("OnHide", leave)
end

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
    row.name:SetWidth(152)

    row.resp = W.Text(row, 11, Theme.muted, "CENTER")
    row.resp:SetPoint("LEFT", row.name, "RIGHT", 6, 0)
    row.resp:SetSize(82, VOTE_HEIGHT)
    row.responseBg = row:CreateTexture(nil, "BORDER")
    row.responseBg:SetAllPoints(row.resp)

    addGear(row)

    row.note = W.Text(row, 11, Theme.muted)
    row.note:SetPoint("LEFT", row.resp, "RIGHT", 58, 0)
    row.note:SetWidth(124)
    row.noteBtn = CreateFrame("Frame", nil, row)
    row.noteBtn:SetAllPoints(row.note)
    row.noteBtn:EnableMouse(true)
    W.Tooltip(row.noteBtn, function(tip)
        if row.fullNote and row.fullNote ~= "" then
            tip:SetText("Note", 1, 1, 1)
            tip:AddLine(row.fullNote, 0.85, 0.85, 0.85, true)
        end
    end)

    row.voteBtn = W.Button(row, "0", 66, VOTE_HEIGHT, function()
        local s = ns.Session.active
        if s and row.candName then
            ns.MasterLoot.ToggleVote(s.selectedIdx, row.candName)
        end
    end)
    row.voteBtn:SetPoint("RIGHT", -76, 0)
    addVoteSquares(row.voteBtn)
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

    row.awardBtn:HookScript("OnEnter", refreshAwardAlpha)
    row.awardBtn:HookScript("OnLeave", refreshAwardAlpha)
    addRowHighlights(row)
    row:EnableMouse(true)
    row:SetScript("OnMouseUp", function(self, button)
        if button == "RightButton" and self.candData and openRowContextMenu then
            openRowContextMenu(self, self.candData)
        end
    end)

    return row
end

-- Contender picker popover for Roll / Poll ----------------------------------

local function countPickerChecked()
    local list = {}
    for _, r in ipairs(pickerResponders) do
        if pickerChecked[r.name] then
            list[#list + 1] = r.name
        end
    end
    return list
end

local function refreshPicker()
    if not pickerMenu then
        return
    end
    local total = #pickerResponders
    local shown = math.min(total, MAX_PICKER_ROWS)
    local maxOff = math.max(0, total - MAX_PICKER_ROWS)
    if pickerOffset > maxOff then
        pickerOffset = maxOff
    end
    pickerTitle:SetText(PICKER_TITLES[pickerMode])
    local chosen = countPickerChecked()
    local prefixes = {}
    if pickerMode == "roulette" then
        for ticket, name in ipairs(chosen) do
            prefixes[name] = ticket .. "  "
        end
    end

    for i = 1, MAX_PICKER_ROWS do
        local r = pickerResponders[pickerOffset + i]
        local row = pickerRows[i]
        if r and i <= shown then
            row.candName = r.name
            row.check:SetColorTexture(Theme.accent[1], Theme.accent[2], Theme.accent[3], 1)
            row.check:SetShown(pickerChecked[r.name] == true)
            row.name:SetText(Theme.ClassHex(r.class) .. (prefixes[r.name] or "") .. r.name .. "|r")
            row.resp:SetText("|cff" .. ns.ColorToHex(r.color) .. (r.label or "") .. "|r")
            row:Show()
        else
            row.candName = nil
            row:Hide()
        end
    end

    local verb = PICKER_VERBS[pickerMode]
    pickerGoBtn:SetLabel(verb .. " (" .. #chosen .. ")")
    pickerGoBtn:SetDisabled(#chosen < 2)
    pickerMenu:SetHeight(28 + math.max(1, shown) * PICKER_ROW_H + 34)
end

local function ensurePickerMenu()
    if pickerMenu then
        return pickerMenu
    end
    pickerMenu = W.Panel(win, { 0.05, 0.05, 0.06, 0.98 }, Theme.borderControl)
    pickerMenu:SetWidth(PICKER_W)
    pickerMenu:SetFrameStrata("TOOLTIP")
    pickerMenu:EnableMouse(true)
    pickerMenu:EnableMouseWheel(true)
    pickerMenu:SetScript("OnMouseWheel", function(_, delta)
        local maxOff = math.max(0, #pickerResponders - MAX_PICKER_ROWS)
        pickerOffset = math.max(0, math.min(maxOff, pickerOffset - delta))
        refreshPicker()
    end)
    pickerMenu:Hide()

    pickerTitle = W.Text(pickerMenu, 11, Theme.accent)
    pickerTitle:SetPoint("TOPLEFT", 10, -8)

    local closeBtn = W.GlyphButton(pickerMenu, W.ICONS.close, "x", 18, 18, function()
        pickerMenu:Hide()
    end, 9)
    closeBtn:SetPoint("TOPRIGHT", -6, -5)

    for i = 1, MAX_PICKER_ROWS do
        local row = CreateFrame("Button", nil, pickerMenu)
        row:SetHeight(PICKER_ROW_H)
        row:SetPoint("TOPLEFT", pickerMenu, "TOPLEFT", 6, -26 - (i - 1) * PICKER_ROW_H)
        row:SetPoint("TOPRIGHT", pickerMenu, "TOPRIGHT", -6, -26 - (i - 1) * PICKER_ROW_H)

        row.hover = row:CreateTexture(nil, "BACKGROUND")
        row.hover:SetAllPoints()
        row.hover:SetColorTexture(unpack(Theme.hoverWash))
        row.hover:Hide()

        row.box = W.Panel(row, "input", Theme.borderControl)
        row.box:SetSize(13, 13)
        row.box:SetPoint("LEFT", 4, 0)
        row.check = row.box:CreateTexture(nil, "OVERLAY")
        row.check:SetPoint("TOPLEFT", 3, -3)
        row.check:SetPoint("BOTTOMRIGHT", -3, 3)

        row.name = W.Text(row, 11, Theme.text)
        row.name:SetPoint("LEFT", row.box, "RIGHT", 7, 0)
        row.name:SetWidth(134)

        row.resp = W.Text(row, 10, Theme.muted, "RIGHT")
        row.resp:SetPoint("RIGHT", -4, 0)
        row.resp:SetWidth(68)

        row:SetScript("OnEnter", function(self) self.hover:Show() end)
        row:SetScript("OnLeave", function(self) self.hover:Hide() end)
        row:SetScript("OnClick", function(self)
            if self.candName then
                pickerChecked[self.candName] = not pickerChecked[self.candName]
                refreshPicker()
            end
        end)
        pickerRows[i] = row
    end

    local cancelBtn = W.Button(pickerMenu, "Cancel", 64, 22, function()
        pickerMenu:Hide()
    end)
    cancelBtn:SetPoint("BOTTOMLEFT", 8, 6)

    pickerGoBtn = W.Button(pickerMenu, "Roll", 112, 22, function()
        local s = ns.Session.active
        local chosen = countPickerChecked()
        pickerMenu:Hide()
        if not s or pickerItem ~= s.items[s.selectedIdx] or #chosen < 2 then
            return
        end
        if pickerMode == "roulette" then
            ns.MasterLoot.Spin(s.selectedIdx, chosen)
        elseif pickerMode == "poll" then
            ns.MasterLoot.StartPoll(s.selectedIdx, chosen)
        else
            ns.MasterLoot.SimulateRoll(s.selectedIdx, chosen)
        end
    end)
    pickerGoBtn:SetPoint("BOTTOMRIGHT", -8, 6)
    pickerGoBtn:SetTint(Theme.accent)

    return pickerMenu
end

local function openContenderPicker(mode, anchorBtn)
    local s = ns.Session.active
    if not s then
        return
    end
    local list = ns.Session.AllResponders
    if mode == "roulette" then list = ns.MasterLoot.RouletteRows end
    local responders = list(s.selectedIdx)
    if #responders < 2 then
        ns.Print("Select an item with at least two eligible players.")
        return
    end
    ensurePickerMenu()
    if pickerMenu:IsShown() and pickerMode == mode then
        pickerMenu:Hide()
        return
    end
    pickerItem = s.items[s.selectedIdx]
    pickerMode = mode
    pickerResponders = responders
    pickerChecked = {}
    pickerOffset = 0

    if mode == "roulette" then
        for _, row in ipairs(responders) do
            pickerChecked[row.name] = true
        end
    else
        for _, name in ipairs(ns.Session.PickRollCandidates(s.selectedIdx)) do
            pickerChecked[name] = true
        end
    end

    pickerMenu:ClearAllPoints()
    pickerMenu:SetPoint("TOPRIGHT", anchorBtn, "BOTTOMRIGHT", 0, -4)
    if ctxMenu then ctxMenu:Hide() end
    refreshPicker()
    pickerMenu:Show()
end

-- Right-click candidate context menu ----------------------------------------

local function ensureCtxMenu()
    if ctxMenu then
        return ctxMenu
    end
    ctxMenu = W.Panel(win, { 0.05, 0.05, 0.06, 0.98 }, Theme.borderControl)
    ctxMenu:SetWidth(CTX_W)
    ctxMenu:SetFrameStrata("TOOLTIP")
    ctxMenu:EnableMouse(true)
    ctxMenu:Hide()

    ctxTitle = W.Text(ctxMenu, 11, Theme.text)
    ctxTitle:SetPoint("TOPLEFT", 10, -7)
    ctxTitle:SetWidth(CTX_W - 32)

    local closeBtn = W.GlyphButton(ctxMenu, W.ICONS.close, "x", 16, 16, function()
        ctxMenu:Hide()
    end, 8)
    closeBtn:SetPoint("TOPRIGHT", -5, -5)

    for i = 1, MAX_CTX_ROWS do
        local btn = CreateFrame("Button", nil, ctxMenu)
        btn:SetHeight(CTX_ROW_H)
        btn:SetPoint("TOPLEFT", ctxMenu, "TOPLEFT", 4, -24 - (i - 1) * CTX_ROW_H)
        btn:SetPoint("TOPRIGHT", ctxMenu, "TOPRIGHT", -4, -24 - (i - 1) * CTX_ROW_H)
        btn.hover = btn:CreateTexture(nil, "BACKGROUND")
        btn.hover:SetAllPoints()
        btn.hover:SetColorTexture(unpack(Theme.hoverWash))
        btn.hover:Hide()
        btn.label = W.Text(btn, 11, Theme.text)
        btn.label:SetPoint("LEFT", 6, 0)
        btn.label:SetPoint("RIGHT", -6, 0)
        btn:SetScript("OnEnter", function(self)
            if not self.isHeader then self.hover:Show() end
        end)
        btn:SetScript("OnLeave", function(self) self.hover:Hide() end)
        btn:SetScript("OnClick", function(self)
            if self.action then
                ctxMenu:Hide()
                self.action()
            end
        end)
        ctxRows[i] = btn
    end
    return ctxMenu
end

openRowContextMenu = function(anchorRow, candData)
    local s = ns.Session.active
    local item = s and s.items[s.selectedIdx]
    if not (s and item and candData) then
        return
    end
    ensureCtxMenu()
    if pickerMenu then pickerMenu:Hide() end

    local target = candData.name
    if ctxMenu:IsShown() and ctxTarget == target then
        ctxMenu:Hide()
        return
    end
    ctxTarget = target
    ctxTitle:SetText(Theme.ClassHex(candData.class) .. target .. "|r")

    local isML = ns.MasterLoot.IsMasterLooter()
    local open = (item.awardedTo == nil)
    local actions = {}

    if isML and open then
        actions[#actions + 1] = {
            label = "Ask to Re-choose",
            color = Theme.accent,
            action = function()
                ns.MasterLoot.RequestReroll(s.selectedIdx, target)
            end,
        }
        actions[#actions + 1] = {
            label = "Award Item",
            color = Theme.good,
            action = function()
                ns.MasterLoot.AwardItem(s.selectedIdx, target)
            end,
        }
    end

    actions[#actions + 1] = {
        label = "Whisper " .. target,
        color = Theme.text,
        action = function()
            if ChatFrame_SendTell then
                ChatFrame_SendTell(target)
            end
        end,
    }

    if isML and open then
        actions[#actions + 1] = {
            label = "Set Response:",
            color = Theme.dim,
            isHeader = true,
        }
        for _, r in ipairs(s.responses or {}) do
            local respId = r.id
            actions[#actions + 1] = {
                label = "  " .. r.label,
                color = ns.HexToColor(r.color),
                action = function()
                    ns.MasterLoot.OverrideResponse(s.selectedIdx, target, respId)
                end,
            }
        end
        actions[#actions + 1] = {
            label = "  Pass",
            color = Theme.muted,
            action = function()
                ns.MasterLoot.OverrideResponse(s.selectedIdx, target, ns.Store.PASS_ID)
            end,
        }
    end

    local count = math.min(#actions, MAX_CTX_ROWS)
    for i = 1, MAX_CTX_ROWS do
        local spec = actions[i]
        local btn = ctxRows[i]
        if spec and i <= count then
            btn.action = spec.action
            btn.isHeader = spec.isHeader == true
            btn.label:SetText(spec.label)
            btn.label:SetTextColor(unpack(spec.color or Theme.text))
            btn:Show()
        else
            btn.action = nil
            btn.isHeader = false
            btn:Hide()
        end
    end

    ctxMenu:SetHeight(28 + count * CTX_ROW_H + 4)
    ctxMenu:ClearAllPoints()
    ctxMenu:SetPoint("TOPLEFT", anchorRow, "BOTTOMLEFT", 60, 4)
    ctxMenu:Show()
end

-- Window construction -------------------------------------------------------

local function actionButton(bar, icon, onClick)
    return W.GlyphButton(bar, icon, nil, ACTION_BUTTON_SIZE, ACTION_BUTTON_SIZE, onClick, ACTION_GLYPH_SIZE)
end

local function buildWindow()
    if win then
        win:HookScript("OnHide", function()
        if pickerMenu then pickerMenu:Hide() end
        if ctxMenu then ctxMenu:Hide() end
    end)

    return win
    end
    win = W.Window("DancouncilCouncilWindow", WIN_W, WIN_H, "Council", function(point, relPoint, x, y)
        if ns.db and ns.db.settings then
            ns.db.settings.winPos = { point = point, relPoint = relPoint, x = x, y = y }
        end
    end)

    win:HookScript("OnHide", ns.CouncilCelebration.Stop)
    local pos = ns.db and ns.db.settings and ns.db.settings.winPos
    if pos and pos.point then
        win:ClearAllPoints()
        win:SetPoint(pos.point, UIParent, pos.relPoint or pos.point, pos.x or 0, pos.y or 0)
    end

    local body = CreateFrame("Frame", nil, win)
    body:SetPoint("TOPLEFT", win, "TOPLEFT", PAD, -(W.TITLE_BAR_HEIGHT + BODY_PAD_Y))
    body:SetPoint("BOTTOMRIGHT", win, "BOTTOMRIGHT", -PAD, W.FOOTER_BAR_HEIGHT + BODY_PAD_Y)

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
    bar:SetHeight(ITEM_BAR_H)

    local iconBtn = CreateFrame("Button", nil, bar)
    itemHeader.bar = bar
    iconBtn:SetSize(ITEM_ICON_SIZE, ITEM_ICON_SIZE)
    iconBtn:SetPoint("LEFT", 8, 0)
    itemHeader.tile = W.IconTile(iconBtn, ITEM_ICON_SIZE)
    itemHeader.tile:SetAllPoints()
    iconBtn:SetScript("OnEnter", function(self)
        if itemHeader.item then
            showLinkTooltip(self, itemHeader.item.link or itemHeader.item.itemID, itemHeader.item.name)
        end
    end)
    iconBtn:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)

    itemHeader.name = W.Text(bar, 14, Theme.text)
    itemHeader.name:SetPoint("TOPLEFT", iconBtn, "TOPRIGHT", 8, -1)
    itemHeader.name:SetWidth(HEADER_TEXT_WIDTH)

    itemHeader.meta = W.Text(bar, 10, Theme.muted)
    itemHeader.meta:SetPoint("BOTTOMLEFT", iconBtn, "BOTTOMRIGHT", 8, 1)

    itemHeader.progress = W.Text(bar, 10, Theme.muted, "RIGHT")
    itemHeader.progress:SetPoint("BOTTOMRIGHT", bar, "BOTTOMLEFT", PROGRESS_X, 4)

    itemHeader.endBtn = W.Button(bar, "End", 46, 24, function()
        ns.MasterLoot.EndSession()
    end)
    itemHeader.endBtn:SetPoint("RIGHT", -8, 0)
    W.Tooltip(itemHeader.endBtn, function(tip)
        tip:SetText("End Session", 1, 1, 1)
        tip:AddLine("Closes the active loot session for the raid.", 0.75, 0.75, 0.75, true)
    end)

    itemHeader.bankBtn = actionButton(bar, W.ICONS.bank, function()
        local s = ns.Session.active
        if s then
            ns.MasterLoot.AwardItem(s.selectedIdx, "Guild Bank", "Bank")
        end
    end)
    itemHeader.bankBtn:SetPoint("RIGHT", itemHeader.endBtn, "LEFT", -10, 0)
    W.Tooltip(itemHeader.bankBtn, function(tip)
        tip:SetText("Guild Bank", 1, 1, 1)
        tip:AddLine("Award item to Guild Bank.", 0.75, 0.75, 0.75, true)
    end)

    itemHeader.deBtn = actionButton(bar, W.ICONS.disenchant, function()
        local s = ns.Session.active
        if s then
            ns.MasterLoot.AwardItem(s.selectedIdx, "Disenchant", "Disenchant")
        end
    end)
    itemHeader.deBtn:SetPoint("RIGHT", itemHeader.bankBtn, "LEFT", -4, 0)
    W.Tooltip(itemHeader.deBtn, function(tip)
        tip:SetText("Disenchant", 1, 1, 1)
        tip:AddLine("Send item to your DE priority queue (or yourself if empty).", 0.75, 0.75, 0.75, true)
    end)

    itemHeader.rollBtn = actionButton(bar, W.ICONS.roll, function(self)
        openContenderPicker("roll", self)
    end)
    itemHeader.rollBtn:SetPoint("RIGHT", itemHeader.deBtn, "LEFT", -4, 0)
    W.Tooltip(itemHeader.rollBtn, function(tip)
        tip:SetText("Tiebreaker Roll (1-100)", 1, 1, 1)
        tip:AddLine("Pick any 2+ responders to roll off (tied/top contenders pre-selected).", 0.75, 0.75, 0.75, true)
    end)

    itemHeader.pollBtn = actionButton(bar, W.ICONS.poll, function(self)
        openContenderPicker("poll", self)
    end)
    itemHeader.pollBtn:SetPoint("RIGHT", itemHeader.rollBtn, "LEFT", -4, 0)
    W.Tooltip(itemHeader.pollBtn, function(tip)
        tip:SetText("Raid Poll", 1, 1, 1)
        tip:AddLine("Pick any 2+ responders for a live raid-wide vote bar graph.", 0.75, 0.75, 0.75, true)
    end)

    itemHeader.wheelBtn = actionButton(bar, W.ICONS.roulette, function(self)
        openContenderPicker("roulette", self)
    end)
    itemHeader.wheelBtn:SetPoint("RIGHT", itemHeader.pollBtn, "LEFT", -4, 0)
    W.Tooltip(itemHeader.wheelBtn, function(tip)
        tip:SetText("Casino Royale", 1, 1, 1)
        tip:AddLine("One ticket per checked raider. Passes are excluded. Review the list, spin, then award manually.", 0.75, 0.75, 0.75, true)
    end)

    -- Column headers
    local cols = CreateFrame("Frame", nil, activeBody)
    cols:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -COLUMN_GAP)
    cols:SetPoint("TOPRIGHT", bar, "BOTTOMRIGHT", 0, -COLUMN_GAP)
    cols:SetHeight(COLUMN_H)
    local divider = W.Line(cols)
    divider:SetPoint("BOTTOMLEFT")
    divider:SetPoint("BOTTOMRIGHT")
    local function colLbl(text, x)
        local l = W.Text(cols, 10, Theme.muted)
        l:SetPoint("LEFT", x, 0)
        l:SetText(text)
        return l
    end
    colLbl("PLAYER", 6)
    colLbl("RESPONSE", 177)
    colLbl("GEAR", 252)
    colLbl("NOTE", 304)
    itemHeader.votes = colLbl("VOTES", 456)

    -- Candidate list
    local list = CreateFrame("Frame", nil, activeBody)
    list:SetPoint("TOPLEFT", cols, "BOTTOMLEFT", 0, -LIST_GAP)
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
                if pickerMenu then pickerMenu:Hide() end
                if ctxMenu then ctxMenu:Hide() end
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

    win:HookScript("OnHide", function()
        if pickerMenu then pickerMenu:Hide() end
        if ctxMenu then ctxMenu:Hide() end
    end)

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
                tab:SetIcon(W.ItemTexture(item.itemID, item.texture))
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

local function refreshCandidate(row, data, isCouncil, isML, awarded)
    row.candName = data.name
    row.candData = data
    row:SetAlpha((data.group == 3) and 0.55 or 1)
    local rollTag = ""
    if data.roll then
        local rHex = data.isRollWinner and Theme.Hex(Theme.accent) or Theme.Hex(Theme.muted)
        rollTag = " " .. rHex .. "[" .. data.roll .. "]|r"
    end
    row.name:SetText(Theme.ClassHex(data.class) .. data.name .. "|r" .. rollTag)

    refreshResponse(row, data)

    local response = data.response or {}
    refreshGear(row.gear[1], response.gear1, response.gear1Ilvl)
    refreshGear(row.gear[2], response.gear2, response.gear2Ilvl)
    row.voteStrip:SetColorTexture(unpack(Theme.accent))
    row.voteStrip:SetShown(data.votedByMe)

    row.fullNote = response.note or ""
    row.note:SetText(row.fullNote)

    refreshVoteButton(row.voteBtn, data)
    row.voteBtn:SetDisabled(not isCouncil or awarded)

    row.awardBtn:SetShown(isML or data.isWinner)
    if data.isWinner then
        row.awardBtn:SetLabel("Winner")
        row.awardBtn:SetTint(Theme.good)
        row.awardBtn:SetDisabled(true)
        row.awardBtn:SetAlpha(1)
    else
        row.awardBtn:SetLabel("Award")
        row.awardBtn:SetTint(nil)
        row.awardBtn:SetDisabled(awarded)
        refreshAwardAlpha(row.awardBtn)
    end
    row:Show()
end

local function refreshProgress(rows, item)
    local show = not item.awardedTo and not item.spin and #rows > 0
    itemHeader.progress:SetShown(show)
    itemHeader.meta:SetWidth(show and META_WIDTH or HEADER_TEXT_WIDTH)
    if not show then return end
    local answered = 0
    for _, row in ipairs(rows) do
        if row.response then answered = answered + 1 end
    end
    itemHeader.progress:SetText(Theme.Hex(Theme.accent) .. answered .. "/" .. #rows .. "|r responded")
end

local function trackAward(item)
    -- Only celebrate the transition on the visible tab, never a revisit.
    if itemHeader.item ~= item then
        ns.CouncilCelebration.Stop()
    elseif item.awardedTo and not itemHeader.winner and win:IsShown()
        and item.awardReason ~= "Bank" and item.awardReason ~= "Disenchant" then
        ns.CouncilCelebration.Play(itemHeader.bar, item.awardedTo)
    end
    itemHeader.item = item
    itemHeader.winner = item.awardedTo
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
        ns.CouncilCelebration.Stop()
        itemHeader.item = nil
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
    trackAward(cur)
    itemHeader.tile.icon:SetTexture(W.ItemTexture(cur.itemID, cur.texture))
    itemHeader.tile:SetQuality(cur.quality)
    itemHeader.name:SetText(Theme.QualityHex(cur.quality) .. (cur.name or "Item") .. "|r")

    local status = cur.awardedTo
        and (Theme.Hex(Theme.good) .. "Awarded to " .. cur.awardedTo .. " (" .. (cur.awardReason or "") .. ")|r")
        or (s.boss .. (s.blindVoting and "  ·  Blind Voting" or ""))
    if cur.spin and not cur.awardedTo then
        status = "Casino Royale  ·  Spinning..."
        if cur.spin.revealed then
            status = Theme.Hex(Theme.accent) .. "Casino Royale  ·  " .. cur.spin.winner .. "|r"
        end
    end
    itemHeader.meta:SetText(status)

    local isML = ns.MasterLoot.IsMasterLooter()
    local isCouncil = ns.MasterLoot.IsPlayerCouncil()
    itemHeader.wheelBtn:SetShown(isML and not cur.awardedTo)
    itemHeader.pollBtn:SetShown(isML and not cur.awardedTo)
    itemHeader.rollBtn:SetShown(isML and not cur.awardedTo)
    itemHeader.deBtn:SetShown(isML and not cur.awardedTo)
    itemHeader.bankBtn:SetShown(isML and not cur.awardedTo)
    itemHeader.endBtn:SetShown(isML)

    local rows = ns.Session.BuildCandidateRows(s.selectedIdx, ns.Sync.SelfName())
    refreshProgress(rows, cur)
    -- Guild rank eligibility is local, so we only know how many votes were cast.
    local heading = "VOTES"
    if ns.Session.CanSeeVotes(s.selectedIdx, ns.Sync.SelfName()) then
        local total = 0
        for _ in pairs(cur.votes) do total = total + 1 end
        heading = heading .. "  " .. Theme.Hex(Theme.accent) .. total .. "|r"
    end
    itemHeader.votes:SetText(heading)
    local maxOff = math.max(0, #rows - MAX_CAND_ROWS)
    if candOffset > maxOff then
        candOffset = maxOff
    end
    candScroll:Update(candOffset, MAX_CAND_ROWS, #rows)

    for i = 1, MAX_CAND_ROWS do
        local data = rows[candOffset + i]
        local row = candRows[i]
        if data then
            refreshCandidate(row, data, isCouncil, isML, cur.awardedTo ~= nil)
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
    win:HookScript("OnHide", function()
        if pickerMenu then pickerMenu:Hide() end
        if ctxMenu then ctxMenu:Hide() end
    end)

    return win
end

ns.OnRefresh(function()
    if win and win:IsShown() then
        CouncilWindow.Refresh()
    end
end)
