local _, ns = ...

-- Two ultra-minimal transient popups:
--   1. ML Start Prompt: 1-click confirmation on corpse loot open (with checkboxes)
--   2. Raider Loot Bars: slim 1-line inline bars per item with optional collapsible
--      note tray and smooth bottom timeout progress bar.
local Theme = ns.Theme
local W = ns.W

local PromptWindow = {}
ns.PromptWindow = PromptWindow

local ML_WIDTH = 340
local ML_ROW_H = 30
local ML_FALLBACK = "DANCOUNCIL_START_COUNCIL"
local BAR_WIDTH = 560
local BAR_H = 36
local BAR_GAP = 6
local NOTE_DRAWER_H = 28
local HEADER_H = 20
local MAX_BARS = 5
local PAD = 12

-- Shared item tooltip helper ------------------------------------------------

local function showItemTooltip(owner, item)
    if not (GameTooltip and item) then
        return
    end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    if item.link and item.link:find("|Hitem:") then
        GameTooltip:SetHyperlink(item.link)
    elseif item.itemID and item.itemID > 0 then
        GameTooltip:SetHyperlink("item:" .. tostring(item.itemID))
    else
        GameTooltip:SetText(item.name or "Item", 1, 1, 1)
    end
    GameTooltip:Show()
end

-- ML Start Prompt -----------------------------------------------------------

local mlFrame
local mlRows = {}
local mlItems = {}
local mlSelected = {}
local mlBoss = ""
local mlIsMock = false
local mlStartBtn
local fallbackFrame

local function countChecked()
    local n = 0
    for i = 1, #mlItems do
        if mlSelected[i] then
            n = n + 1
        end
    end
    return n
end

local function refreshMLPrompt()
    if not mlFrame then
        return
    end
    mlFrame.subtitle:SetText(mlBoss)
    local n = #mlItems
    local bodyH = math.max(1, n) * ML_ROW_H + 8
    mlFrame:SetHeight(W.TITLE_BAR_HEIGHT + W.FOOTER_BAR_HEIGHT + bodyH + 16)

    for i = 1, math.max(n, #mlRows) do
        local item = mlItems[i]
        local row = mlRows[i]
        if item then
            if not row then
                row = CreateFrame("Button", nil, mlFrame)
                row:SetHeight(ML_ROW_H)
                row:SetPoint("TOPLEFT", mlFrame, "TOPLEFT", PAD, -(W.TITLE_BAR_HEIGHT + 8 + (i - 1) * ML_ROW_H))
                row:SetPoint("TOPRIGHT", mlFrame, "TOPRIGHT", -PAD, -(W.TITLE_BAR_HEIGHT + 8 + (i - 1) * ML_ROW_H))

                row.box = W.Panel(row, "input", Theme.borderControl)
                row.box:SetSize(14, 14)
                row.box:SetPoint("LEFT", 2, 0)
                row.check = row.box:CreateTexture(nil, "OVERLAY")
                row.check:SetPoint("TOPLEFT", 3, -3)
                row.check:SetPoint("BOTTOMRIGHT", -3, 3)

                row.tile = W.IconTile(row, 22)
                row.tile:SetPoint("LEFT", row.box, "RIGHT", 8, 0)

                row.name = W.Text(row, 12, Theme.text)
                row.name:SetPoint("LEFT", row.tile, "RIGHT", 8, 0)
                row.name:SetPoint("RIGHT", -4, 0)

                row:SetScript("OnClick", function(self)
                    local idx = self.idx
                    mlSelected[idx] = not mlSelected[idx]
                    refreshMLPrompt()
                end)
                row:SetScript("OnEnter", function(self)
                    if self.item then
                        showItemTooltip(self, self.item)
                    end
                end)
                row:SetScript("OnLeave", function()
                    if GameTooltip then GameTooltip:Hide() end
                end)
                mlRows[i] = row
            end
            row.idx = i
            row.item = item
            row.check:SetColorTexture(Theme.accent[1], Theme.accent[2], Theme.accent[3], 1)
            row.check:SetShown(mlSelected[i] == true)
            row.tile.icon:SetTexture(item.texture or "Interface\\Icons\\INV_Misc_QuestionMark")
            row.tile:SetQuality(item.quality)
            row.name:SetText(Theme.QualityHex(item.quality) .. (item.name or "Item") .. "|r")
            row:Show()
        elseif row then
            row:Hide()
        end
    end

    local checked = countChecked()
    mlStartBtn:SetLabel("Start Council (" .. checked .. ")")
    mlStartBtn:SetDisabled(checked == 0)
end

local function buildMLPrompt()
    if mlFrame then
        return mlFrame
    end
    mlFrame = W.Window("DancouncilMLPrompt", ML_WIDTH, 160, "Start Council")
    mlFrame:ClearAllPoints()
    mlFrame:SetPoint("TOP", UIParent, "TOP", 0, -140)

    local skipBtn = W.Button(mlFrame, "Skip", 74, 22, function()
        mlFrame:Hide()
    end)
    skipBtn:SetPoint("BOTTOMLEFT", mlFrame, "BOTTOMLEFT", PAD, 6)

    mlStartBtn = W.Button(mlFrame, "Start Council", 136, 22, function()
        local chosen = {}
        for i, item in ipairs(mlItems) do
            if mlSelected[i] then
                chosen[#chosen + 1] = item
            end
        end
        mlFrame:Hide()
        if #chosen > 0 then
            ns.MasterLoot.StartSession(mlBoss, chosen, mlIsMock)
        end
    end)
    mlStartBtn:SetPoint("BOTTOMRIGHT", mlFrame, "BOTTOMRIGHT", -PAD, 6)
    mlStartBtn:SetTint(Theme.accent)
    return mlFrame
end

function PromptWindow.CheckMLPrompt()
    local frame = PromptWindow.MLFrame()
    if not frame or not frame:IsShown() or ns.MasterLoot.CanStartCouncil(mlIsMock) then return end
    if fallbackFrame then StaticPopup_Hide(ML_FALLBACK) end
    if mlFrame then mlFrame:Hide() end
end

local function showItemPicker()
    buildMLPrompt()
    refreshMLPrompt()
    mlFrame:Show()
end

-- A skin or widget error must still leave the ML a way to confirm the drops.
-- The native dialog starts all listed items and never auto-confirms.
local function showNativePrompt()
    if not StaticPopupDialogs or not StaticPopup_Show then return "popup unavailable" end
    StaticPopupDialogs[ML_FALLBACK] = {
        text = "Dancouncil\nStart a council for all listed items?\n\n%s",
        button1 = "Start Council",
        button2 = "Skip",
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
        OnAccept = function()
            ns.MasterLoot.StartSession(mlBoss, mlItems, mlIsMock)
        end,
        OnHide = function() fallbackFrame = nil end,
    }
    local names = {}
    for i, item in ipairs(mlItems) do
        names[i] = item.link or item.name
    end
    fallbackFrame = StaticPopup_Show(ML_FALLBACK, table.concat(names, "\n"))
    if fallbackFrame then return "native prompt" end
    return "popup unavailable"
end

function PromptWindow.ShowMLPrompt(boss, items, isMock)
    if not ns.MasterLoot.CanStartCouncil(isMock) then return "assignment changed" end
    if fallbackFrame then StaticPopup_Hide(ML_FALLBACK) end
    mlBoss = boss or "Boss Loot"
    mlItems = items or {}
    mlSelected = {}
    mlIsMock = (isMock == true)
    for i = 1, #mlItems do
        mlSelected[i] = true
    end
    local ok, err = pcall(showItemPicker)
    if ok and mlFrame:IsShown() then return "picker opened" end
    if mlFrame then mlFrame:Hide() end
    ns.Print("Start Council picker failed. " .. tostring(err or "Window hidden"))
    return showNativePrompt()
end

-- Raider 1-Line Inline Loot Bars --------------------------------------------

local raiderFrame
local raiderBars = {}
local expandedNotes = {} -- [item.idx] = true
local draftNotes = {}    -- [item.idx] = string
local timeoutStart = 0
local timeoutSessionId = nil

local function currentRemaining()
    local s = ns.Session.active
    local limit = s and tonumber(s.timeout) or 0
    if limit <= 0 or timeoutStart <= 0 then
        return nil, 0
    end
    local elapsed = (GetTime and GetTime() or ns.Now()) - timeoutStart
    local rem = math.max(0, limit - elapsed)
    return rem, limit
end

-- Bars are reused when a response removes a drop. Read the current item at
-- click time so the Dressing Room always previews the visible item.
local function bindLootItem(button, bar)
    button:SetScript("OnEnter", function(self)
        if bar.item then showItemTooltip(self, bar.item) end
    end)
    button:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)
    button:SetScript("OnClick", function()
        if not bar.item then return end
        local link = ns.ResolveItemLink(bar.item)
        if not link then return end
        if HandleModifiedItemClick then
            HandleModifiedItemClick(link)
        elseif IsModifiedClick and IsModifiedClick("DRESSUP") and DressUpItemLink then
            DressUpItemLink(link)
        elseif IsModifiedClick and IsModifiedClick("CHATLINK") and ChatEdit_InsertLink then
            ChatEdit_InsertLink(link)
        end
    end)
end

local function buildLootBar(parent)
    local bar = W.Panel(parent, { 0.06, 0.06, 0.07, 0.96 }, Theme.border)
    bar:SetWidth(BAR_WIDTH)
    bar:SetHeight(BAR_H)

    -- Subtle 3px rarity accent stripe along the left edge
    bar.accentStripe = bar:CreateTexture(nil, "OVERLAY", nil, 2)
    bar.accentStripe:SetPoint("TOPLEFT", 1, -1)
    bar.accentStripe:SetPoint("BOTTOMLEFT", 1, 1)
    bar.accentStripe:SetWidth(3)

    -- Square cropped item icon
    local iconBtn = CreateFrame("Button", nil, bar)
    iconBtn:SetSize(28, 28)
    iconBtn:SetPoint("TOPLEFT", 8, -4)
    bar.tile = W.IconTile(iconBtn, 28)
    bar.tile:SetAllPoints()
    bindLootItem(iconBtn, bar)

    -- Clickable/hoverable item name (single inline row)
    local nameBtn = CreateFrame("Button", nil, bar)
    nameBtn:SetPoint("TOPLEFT", iconBtn, "TOPRIGHT", 8, 0)
    nameBtn:SetSize(166, 28)
    bar.name = W.Text(nameBtn, 12, Theme.text)
    bar.name:SetPoint("LEFT", 0, 0)
    bar.name:SetPoint("RIGHT", 0, 0)
    bindLootItem(nameBtn, bar)

    -- Optional note toggle button on far right
    bar.noteToggle = W.Button(bar, "Note", 42, 22, function()
        if not bar.item then return end
        local idx = bar.item.idx
        expandedNotes[idx] = not expandedNotes[idx]
        PromptWindow.RefreshRaiderPopup()
        if expandedNotes[idx] and bar.noteBox then
            bar.noteBox:SetFocus()
        end
    end)
    bar.noteToggle:SetPoint("TOPRIGHT", -6, -7)

    -- Compact pass button right next to note toggle
    bar.passBtn = W.GlyphButton(bar, W.ICONS.close, "x", 22, 22, function()
        if not bar.item then return end
        local idx = bar.item.idx
        local note = draftNotes[idx] or ""
        draftNotes[idx] = nil
        expandedNotes[idx] = nil
        ns.MasterLoot.SubmitResponse(idx, ns.Store.PASS_ID, note, false)
    end, 10)
    bar.passBtn:SetPoint("RIGHT", bar.noteToggle, "LEFT", -4, 0)
    W.Tooltip(bar.passBtn, function(tip)
        tip:SetText("Pass", 1, 1, 1)
    end)

    -- Inline response buttons container
    bar.buttons = {}

    -- Collapsible 1-line note drawer (hidden until toggled)
    local drawer = CreateFrame("Frame", nil, bar)
    drawer:SetPoint("TOPLEFT", bar, "TOPLEFT", 8, -BAR_H)
    drawer:SetPoint("TOPRIGHT", bar, "TOPRIGHT", -8, -BAR_H)
    drawer:SetHeight(NOTE_DRAWER_H)
    drawer:Hide()
    bar.drawer = drawer

    bar.noteBox = W.InputBox(drawer, BAR_WIDTH - 16, 20, "Add an optional note for council...", function(text)
        if bar.item then
            draftNotes[bar.item.idx] = text
        end
    end)
    bar.noteBox:SetPoint("TOPLEFT", 0, -2)
    bar.noteBox:SetPoint("TOPRIGHT", 0, -2)

    -- Razor-thin 2px timeout progress bar along the bottom edge
    bar.timerTrack = bar:CreateTexture(nil, "OVERLAY", nil, 3)
    bar.timerTrack:SetPoint("BOTTOMLEFT", 1, 1)
    bar.timerTrack:SetPoint("BOTTOMRIGHT", -1, 1)
    bar.timerTrack:SetHeight(2)
    bar.timerTrack:SetColorTexture(1, 1, 1, 0.08)
    bar.timerTrack:Hide()

    bar.timerFill = bar:CreateTexture(nil, "OVERLAY", nil, 4)
    bar.timerFill:SetPoint("BOTTOMLEFT", 1, 1)
    bar.timerFill:SetHeight(2)
    bar.timerFill:Hide()

    return bar
end

local function layoutInlineResponses(bar, responses)
    local count = #(responses or {})
    local availW = BAR_WIDTH - 284 -- room for icon + name + pass + note
    local gap = 4
    local btnW = math.min(68, math.max(46, math.floor((availW - gap * math.max(0, count - 1)) / math.max(1, count))))

    -- Anchor right-to-left from passBtn so bars stay tightly aligned
    local anchor = bar.passBtn
    for i = count, 1, -1 do
        local spec = responses[i]
        local btn = bar.buttons[i]
        if not btn then
            btn = W.Button(bar, spec.label, btnW, 22, function(self)
                if not bar.item then return end
                local idx = bar.item.idx
                local note = draftNotes[idx] or ""
                draftNotes[idx] = nil
                expandedNotes[idx] = nil
                ns.MasterLoot.SubmitResponse(idx, self.responseId, note, false)
            end)
            bar.buttons[i] = btn
        end
        btn.responseId = spec.id
        btn:SetSize(btnW, 22)
        btn:ClearAllPoints()
        btn:SetPoint("RIGHT", anchor, "LEFT", -gap, 0)
        btn:SetLabel(spec.label)
        btn:SetTint(ns.HexToColor(spec.color))
        btn:Show()
        anchor = btn
    end
    for i = count + 1, #bar.buttons do
        bar.buttons[i]:Hide()
    end
end

local function onTimeoutTick()
    if not (raiderFrame and raiderFrame:IsShown()) then
        return
    end
    local s = ns.Session.active
    if not s then
        raiderFrame:Hide()
        return
    end
    local rem, limit = currentRemaining()
    if not rem or limit <= 0 then
        raiderFrame.timerText:SetText("")
        for _, bar in ipairs(raiderBars) do
            bar.timerTrack:Hide()
            bar.timerFill:Hide()
        end
        return
    end

    local frac = math.max(0, math.min(1, rem / limit))
    local secs = math.ceil(rem)
    local urgent = secs <= 10
    raiderFrame.timerText:SetText((urgent and Theme.Hex(Theme.bad) or Theme.Hex(Theme.muted)) .. secs .. "s|r")

    local fillW = math.max(1, math.floor((BAR_WIDTH - 2) * frac))
    for _, bar in ipairs(raiderBars) do
        if bar:IsShown() and bar.item then
            bar.timerTrack:Show()
            bar.timerFill:Show()
            bar.timerFill:SetWidth(fillW)
            if urgent then
                bar.timerFill:SetColorTexture(Theme.bad[1], Theme.bad[2], Theme.bad[3], 0.95)
            else
                local r, g, b = Theme.QualityBorderColor(bar.item.quality)
                if r then
                    bar.timerFill:SetColorTexture(r, g, b, 0.85)
                else
                    bar.timerFill:SetColorTexture(Theme.accent[1], Theme.accent[2], Theme.accent[3], 0.85)
                end
            end
        end
    end

    if rem <= 0 then
        local pending = ns.Session.PendingItemsForPlayer(ns.Sync.SelfName())
        for _, item in ipairs(pending) do
            ns.MasterLoot.SubmitResponse(item.idx, ns.Store.PASS_ID, draftNotes[item.idx] or "", true)
            draftNotes[item.idx] = nil
            expandedNotes[item.idx] = nil
        end
    end
end

local function buildRaiderPopup()
    if raiderFrame then
        return raiderFrame
    end
    raiderFrame = CreateFrame("Frame", "DancouncilRaiderPopup", UIParent)
    raiderFrame:SetSize(BAR_WIDTH, 120)
    raiderFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 140)
    raiderFrame:SetFrameStrata("DIALOG")
    raiderFrame:SetToplevel(true)
    raiderFrame:SetClampedToScreen(true)
    raiderFrame:SetMovable(true)
    raiderFrame:Hide()

    local pos = ns.db and ns.db.settings and ns.db.settings.popupPos
    if pos and pos.point then
        raiderFrame:ClearAllPoints()
        raiderFrame:SetPoint(pos.point, UIParent, pos.relPoint or pos.point, pos.x or 0, pos.y or 0)
    end

    -- Minimal slim draggable top strip above the inline bars
    local header = W.Panel(raiderFrame, { 0.04, 0.04, 0.05, 0.90 }, Theme.border)
    header:SetPoint("TOPLEFT", 0, 0)
    header:SetPoint("TOPRIGHT", 0, 0)
    header:SetHeight(HEADER_H)
    header:EnableMouse(true)
    header:RegisterForDrag("LeftButton")
    header:SetScript("OnDragStart", function() raiderFrame:StartMoving() end)
    header:SetScript("OnDragStop", function()
        raiderFrame:StopMovingOrSizing()
        local point, _, relPoint, x, y = raiderFrame:GetPoint()
        if point and x and y and ns.db and ns.db.settings then
            ns.db.settings.popupPos = { point = point, relPoint = relPoint or point, x = x, y = y }
        end
    end)

    local logo = header:CreateTexture(nil, "ARTWORK")
    logo:SetTexture(ns.ICON)
    logo:SetSize(13, 13)
    logo:SetPoint("LEFT", 6, 0)

    raiderFrame.titleText = W.Text(header, 10, Theme.muted)
    raiderFrame.titleText:SetPoint("LEFT", logo, "RIGHT", 5, 0)

    raiderFrame.timerText = W.Text(header, 10, Theme.muted, "RIGHT")
    raiderFrame.timerText:SetPoint("RIGHT", -8, 0)

    raiderFrame:SetScript("OnUpdate", onTimeoutTick)
    return raiderFrame
end

function PromptWindow.RefreshRaiderPopup()
    if not raiderFrame then
        return
    end
    local s = ns.Session.active
    if not s then
        raiderFrame:Hide()
        return
    end
    if timeoutSessionId ~= s.id then
        timeoutSessionId = s.id
        timeoutStart = (GetTime and GetTime() or ns.Now())
        expandedNotes = {}
        draftNotes = {}
    end

    local pending = ns.Session.PendingItemsForPlayer(ns.Sync.SelfName())
    if #pending == 0 then
        raiderFrame:Hide()
        return
    end

    local shown = math.min(#pending, MAX_BARS)
    local extra = (#pending > MAX_BARS) and ("  (+" .. (#pending - MAX_BARS) .. " more)") or ""
    raiderFrame.titleText:SetText(Theme.Hex(Theme.accent) .. ns.TITLE .. "|r  ·  " .. s.boss .. extra)

    local y = -(HEADER_H + 4)
    for i = 1, math.max(shown, #raiderBars) do
        local item = pending[i]
        local bar = raiderBars[i]
        if item and i <= MAX_BARS then
            if not bar then
                bar = buildLootBar(raiderFrame)
                raiderBars[i] = bar
            end
            bar.item = item
            bar:ClearAllPoints()
            bar:SetPoint("TOPLEFT", raiderFrame, "TOPLEFT", 0, y)

            local r, g, b = Theme.QualityBorderColor(item.quality)
            if r then
                bar.accentStripe:SetColorTexture(r, g, b, 0.95)
                bar:SetBorderColor(r * 0.55, g * 0.55, b * 0.55, 0.9)
            else
                bar.accentStripe:SetColorTexture(Theme.accent[1], Theme.accent[2], Theme.accent[3], 0.85)
                bar:SetBorderColor(Theme.border)
            end

            bar.tile.icon:SetTexture(item.texture or "Interface\\Icons\\INV_Misc_QuestionMark")
            bar.tile:SetQuality(item.quality)
            bar.name:SetText(Theme.QualityHex(item.quality) .. (item.name or "Item") .. "|r")

            layoutInlineResponses(bar, s.responses)

            local isOpen = expandedNotes[item.idx] == true
            local hasNote = (draftNotes[item.idx] or "") ~= ""
            bar.noteToggle:SetSelected(isOpen or hasNote)
            bar.drawer:SetShown(isOpen)
            if not bar.noteBox:HasFocus() then
                bar.noteBox:SetText(draftNotes[item.idx] or "")
            end

            local h = isOpen and (BAR_H + NOTE_DRAWER_H) or BAR_H
            bar:SetHeight(h)
            y = y - h - BAR_GAP
            bar:Show()
        elseif bar then
            bar.item = nil
            bar:Hide()
        end
    end

    raiderFrame:SetHeight(math.max(HEADER_H + BAR_H + 6, -y))
    onTimeoutTick()
end

function PromptWindow.ShowRaiderPopup()
    buildRaiderPopup()
    PromptWindow.RefreshRaiderPopup()
    local s = ns.Session.active
    if s and #ns.Session.PendingItemsForPlayer(ns.Sync.SelfName()) > 0 then
        raiderFrame:Show()
    end
end

local pollFrame

function PromptWindow.HideAll()
    if fallbackFrame then StaticPopup_Hide(ML_FALLBACK) end
    if mlFrame then mlFrame:Hide() end
    if raiderFrame then raiderFrame:Hide() end
    if pollFrame then pollFrame:Hide() end
end

-- Raid-wide tiebreaker Poll Popup with live mini bar graph ------------------

local POLL_W = 390
local POLL_ROW_H = 30
local POLL_ROW_GAP = 5
local MAX_POLL_ROWS = 8

local pollItemIdx = nil
local pollRows = {}
local pollStartedAt = 0

local function buildPollRow(parent, idx)
    local row = CreateFrame("Button", nil, parent)
    row:SetHeight(POLL_ROW_H)
    row:SetPoint("TOPLEFT", parent, "TOPLEFT", PAD, -(W.TITLE_BAR_HEIGHT + 48 + (idx - 1) * (POLL_ROW_H + POLL_ROW_GAP)))
    row:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -PAD, -(W.TITLE_BAR_HEIGHT + 48 + (idx - 1) * (POLL_ROW_H + POLL_ROW_GAP)))

    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    row.bg:SetColorTexture(unpack(Theme.inset))
    row.border = W.Border(row, Theme.border, "BORDER")

    -- Live percentage mini bar fill
    row.fill = row:CreateTexture(nil, "ARTWORK")
    row.fill:SetPoint("TOPLEFT", 1, -1)
    row.fill:SetPoint("BOTTOMLEFT", 1, 1)
    row.fill:SetWidth(1)
    row.fill:Hide()

    row.edge = row:CreateTexture(nil, "OVERLAY")
    row.edge:SetPoint("TOPLEFT", 1, -1)
    row.edge:SetPoint("BOTTOMLEFT", 1, 1)
    row.edge:SetWidth(3)

    row.hover = row:CreateTexture(nil, "HIGHLIGHT")
    row.hover:SetAllPoints()
    row.hover:SetColorTexture(unpack(Theme.hoverWash))

    row.name = W.Text(row, 12, Theme.text)
    row.name:SetPoint("LEFT", 10, 0)
    row.name:SetWidth(210)

    row.stats = W.Text(row, 11, Theme.muted, "RIGHT")
    row.stats:SetPoint("RIGHT", -10, 0)

    row:SetScript("OnClick", function(self)
        if not self.locked and pollItemIdx and self.candName then
            ns.MasterLoot.CastPollVote(pollItemIdx, self.candName)
        end
    end)
    return row
end

local function onPollTick()
    if not (pollFrame and pollFrame:IsShown() and pollItemIdx) then
        return
    end
    local s = ns.Session.active
    local item = s and s.items[pollItemIdx]
    local poll = item and item.poll
    if not poll then
        pollFrame:Hide()
        return
    end
    if not poll.active then
        pollFrame.subtitle:SetText("Closed")
        return
    end
    local dur = tonumber(poll.duration) or 0
    if dur <= 0 then
        pollFrame.subtitle:SetText("Open")
        return
    end
    local elapsed = (GetTime and GetTime() or ns.Now()) - pollStartedAt
    local rem = math.max(0, dur - elapsed)
    local secs = math.ceil(rem)
    pollFrame.subtitle:SetText((secs <= 5 and Theme.Hex(Theme.bad) or Theme.Hex(Theme.muted)) .. secs .. "s|r")
    if rem <= 0 and ns.MasterLoot.IsMasterLooter() then
        ns.MasterLoot.ClosePoll(pollItemIdx)
    end
end

local function buildPollPopup()
    if pollFrame then
        return pollFrame
    end
    pollFrame = W.Window("DancouncilPollPopup", POLL_W, 240, "Raid Poll")
    pollFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 40)

    local hdr = W.Panel(pollFrame, "inset")
    hdr:SetPoint("TOPLEFT", pollFrame, "TOPLEFT", PAD, -(W.TITLE_BAR_HEIGHT + 6))
    hdr:SetPoint("TOPRIGHT", pollFrame, "TOPRIGHT", -PAD, -(W.TITLE_BAR_HEIGHT + 6))
    hdr:SetHeight(34)

    local iconBtn = CreateFrame("Button", nil, hdr)
    iconBtn:SetSize(24, 24)
    iconBtn:SetPoint("LEFT", 6, 0)
    pollFrame.tile = W.IconTile(iconBtn, 24)
    pollFrame.tile:SetAllPoints()
    iconBtn:SetScript("OnEnter", function(self)
        local s = ns.Session.active
        local item = s and pollItemIdx and s.items[pollItemIdx]
        if item then showItemTooltip(self, item) end
    end)
    iconBtn:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)

    pollFrame.itemName = W.Text(hdr, 12, Theme.text)
    pollFrame.itemName:SetPoint("LEFT", iconBtn, "RIGHT", 8, 0)
    pollFrame.itemName:SetWidth(230)

    pollFrame.totalText = W.Text(hdr, 11, Theme.muted, "RIGHT")
    pollFrame.totalText:SetPoint("RIGHT", -8, 0)

    for i = 1, MAX_POLL_ROWS do
        pollRows[i] = buildPollRow(pollFrame, i)
        pollRows[i]:Hide()
    end

    pollFrame.hint = W.Text(pollFrame, 10, Theme.muted)
    pollFrame.hint:SetPoint("BOTTOMLEFT", pollFrame, "BOTTOMLEFT", PAD, 11)
    pollFrame.hint:SetText("Click a player to vote")

    pollFrame.closePollBtn = W.Button(pollFrame, "Close Poll", 78, 22, function()
        if pollItemIdx then
            ns.MasterLoot.ClosePoll(pollItemIdx)
        end
    end)
    pollFrame.closePollBtn:SetPoint("BOTTOMRIGHT", pollFrame, "BOTTOMRIGHT", -PAD, 6)

    pollFrame.awardBtn = W.Button(pollFrame, "Award Leader", 98, 22, function()
        if not pollItemIdx then return end
        local summary = ns.Session.PollSummary(pollItemIdx, ns.Sync.SelfName())
        if summary and summary.leader then
            ns.MasterLoot.ClosePoll(pollItemIdx)
            ns.MasterLoot.AwardItem(pollItemIdx, summary.leader)
            pollFrame:Hide()
        end
    end)
    pollFrame.awardBtn:SetPoint("RIGHT", pollFrame.closePollBtn, "LEFT", -6, 0)
    pollFrame.awardBtn:SetTint(Theme.good)

    pollFrame:SetScript("OnUpdate", onPollTick)
    return pollFrame
end

function PromptWindow.RefreshPollPopup()
    if not (pollFrame and pollItemIdx) then
        return
    end
    local s = ns.Session.active
    local item = s and s.items[pollItemIdx]
    local summary = item and ns.Session.PollSummary(pollItemIdx, ns.Sync.SelfName())
    if not (item and summary) then
        pollFrame:Hide()
        return
    end

    pollFrame.tile.icon:SetTexture(item.texture or "Interface\\Icons\\INV_Misc_QuestionMark")
    pollFrame.tile:SetQuality(item.quality)
    pollFrame.itemName:SetText(Theme.QualityHex(item.quality) .. (item.name or "Item") .. "|r")
    pollFrame.totalText:SetText(summary.total == 1 and "1 vote" or (summary.total .. " votes"))

    local locked = (not summary.active) or summary.hasVoted
    local count = math.min(#summary.rows, MAX_POLL_ROWS)
    local barMaxW = POLL_W - PAD * 2 - 2
    for i = 1, MAX_POLL_ROWS do
        local data = summary.rows[i]
        local row = pollRows[i]
        if data and i <= count then
            row.candName = data.name
            row.locked = locked
            local r, g, b = Theme.ClassColor(data.class)
            row.edge:SetColorTexture(r, g, b, data.isLeader and 1 or 0.65)
            if summary.reveal and data.frac > 0 then
                row.fill:SetColorTexture(r, g, b, data.isLeader and 0.34 or 0.22)
                row.fill:SetWidth(math.max(4, math.floor(barMaxW * data.frac)))
                row.fill:Show()
            else
                row.fill:Hide()
            end
            row.border:SetColor(unpack(data.votedByMe and Theme.accent or Theme.border))
            local mark = data.votedByMe and (Theme.Hex(Theme.accent) .. "* |r") or ""
            row.name:SetText(mark .. Theme.ClassHex(data.class) .. data.name .. "|r")
            if summary.reveal then
                row.stats:SetText(string.format("%d  (%d%%)", data.count, data.pct))
                row.stats:SetTextColor(unpack(data.isLeader and Theme.text or Theme.muted))
            else
                row.stats:SetText("")
            end
            row.hover:SetAlpha(locked and 0 or 1)
            row:Show()
        else
            row.candName = nil
            row.locked = true
            row:Hide()
        end
    end

    local isML = ns.MasterLoot.IsMasterLooter()
    pollFrame.closePollBtn:SetShown(isML and summary.active)
    pollFrame.awardBtn:SetShown(isML and not item.awardedTo)
    pollFrame.awardBtn:SetDisabled(not (summary.reveal and summary.leader))
    if not summary.active then
        pollFrame.hint:SetText(summary.leader and ("Winner: " .. summary.leader) or "Poll tied")
    elseif summary.hasVoted then
        pollFrame.hint:SetText("Vote locked in")
    else
        pollFrame.hint:SetText("Vote to see standings")
    end

    local totalH = W.TITLE_BAR_HEIGHT + 52 + count * (POLL_ROW_H + POLL_ROW_GAP) + W.FOOTER_BAR_HEIGHT + 8
    pollFrame:SetHeight(totalH)
    onPollTick()
end

function PromptWindow.ShowPollPopup(idx)
    buildPollPopup()
    pollItemIdx = idx
    pollStartedAt = (GetTime and GetTime() or ns.Now())
    PromptWindow.RefreshPollPopup()
    pollFrame:Show()
end

function PromptWindow.PollFrame()
    return pollFrame
end

function PromptWindow.MLFrame()
    return fallbackFrame or mlFrame
end

function PromptWindow.RaiderFrame()
    return raiderFrame
end

ns.OnRefresh(function()
    if raiderFrame and raiderFrame:IsShown() then
        PromptWindow.RefreshRaiderPopup()
    end
    if pollFrame and pollFrame:IsShown() then
        PromptWindow.RefreshPollPopup()
    end
end)
