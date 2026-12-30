local _, ns = ...

-- Native Blizzard Settings panel (Options -> AddOns -> Dancouncil), styled
-- cleanly after Marketplace/Settings.lua & BestedXP/Settings.lua.
-- Only Guild Master (rank 0) and max rank - 1 (rank 1) can edit guild settings.
local Theme = ns.Theme
local W = ns.W

local Settings = {}
ns.Settings = Settings

local PAD = 16
local COL_W = 276
local MAX_OPTIONS = 6
local MAX_MEMBER_CHIPS = 8
local MENU_ROW_H = 22
local MAX_MENU_ROWS = 10
local GNOME_ROW_OFFSET = 120
local TIMEOUT_ROW_OFFSET = GNOME_ROW_OFFSET + 28
local INVITE_ROW_OFFSET = TIMEOUT_ROW_OFFSET + 28
local INVITE_LABEL_W = 106
local INVITE_INPUT_W = 146
local INVITE_INPUT_H = 22
local SECTION_GAP = 12

local TIMEOUT_CHOICES = {
    { value = 0, label = "No timeout" },
    { value = 30, label = "30 seconds" },
    { value = 45, label = "45 seconds" },
    { value = 60, label = "60 seconds" },
    { value = 90, label = "90 seconds" },
    { value = 120, label = "120 seconds" },
}

local AUTO_DE_CHOICES = {
    { value = 0, label = "Off (manual DE only)" },
    { value = 2, label = "|cff1eff00Uncommon|r & below" },
    { value = 3, label = "|cff0070ddRare|r & below" },
    { value = 4, label = "|cffa335eeEpic|r & below" },
}

local panel
local categoryID
local refreshers = {}
local openMenus = {}

-- Helpers -------------------------------------------------------------------

local function addRefresher(fn)
    refreshers[#refreshers + 1] = fn
end

local function closeAllMenus(except)
    for _, m in ipairs(openMenus) do
        if m ~= except then
            m:Hide()
        end
    end
end

local function commitSetupChange()
    local g = ns.Store.Guild()
    if not g then
        return
    end
    ns.Store.CommitSetup(g.setup, ns.Sync.SelfName())
    ns.Sync.BroadcastSetup()
    ns.Refresh()
    Settings.Refresh()
end

local function nextSwatchHex(currentHex)
    local cur = ns.ColorToHex(currentHex)
    local list = ns.Store.COLOR_SWATCHES
    for i, sw in ipairs(list) do
        if sw.hex == cur then
            return list[(i % #list) + 1].hex
        end
    end
    return list[1].hex
end

local function sectionHeader(parent, x, y, text)
    local lbl = W.Text(parent, 12, Theme.accent)
    lbl:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    lbl:SetText(text)
    addRefresher(function()
        lbl:SetTextColor(unpack(Theme.accent))
    end)
    return lbl
end

-- Reusable real dropdown menu with scrollable list --------------------------

local function makeDropdown(parent, x, y, labelText, labelW, btnW, getChoices, getVal, setVal, formatSelected)
    local lbl = W.Text(parent, 11, Theme.text)
    lbl:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y - 5)
    lbl:SetText(labelText)

    local menu = W.Panel(parent, { 0.05, 0.05, 0.05, 0.98 }, Theme.borderControl)
    menu:SetWidth(btnW)
    menu:SetFrameStrata("TOOLTIP")
    menu:EnableMouse(true)
    menu:EnableMouseWheel(true)
    menu:Hide()
    openMenus[#openMenus + 1] = menu

    local menuRows, items, offset = {}, {}, 0

    local function drawMenu()
        local total = #items
        if total == 0 then
            menu:Hide()
            return
        end
        local shown = math.min(total, MAX_MENU_ROWS)
        local maxOff = math.max(0, total - MAX_MENU_ROWS)
        if offset > maxOff then offset = maxOff end
        menu:SetHeight(shown * MENU_ROW_H + 6)
        local cur = getVal()
        for i = 1, MAX_MENU_ROWS do
            local entry = items[offset + i]
            local row = menuRows[i]
            if entry and i <= shown then
                row.choiceVal = entry.value
                local isCur = (entry.value == cur)
                row.label:SetText(entry.menuLabel or entry.label)
                if entry.rawColor then
                    row.label:SetTextColor(1, 1, 1, 1)
                else
                    row.label:SetTextColor(unpack(isCur and Theme.accent or Theme.text))
                end
                row:Show()
            else
                row.choiceVal = nil
                row:Hide()
            end
        end
        menu:Show()
    end

    menu:SetScript("OnMouseWheel", function(_, delta)
        local maxOff = math.max(0, #items - MAX_MENU_ROWS)
        offset = math.max(0, math.min(maxOff, offset - delta))
        drawMenu()
    end)

    for i = 1, MAX_MENU_ROWS do
        local row = CreateFrame("Button", nil, menu)
        row:SetHeight(MENU_ROW_H)
        row:SetPoint("TOPLEFT", menu, "TOPLEFT", 3, -3 - (i - 1) * MENU_ROW_H)
        row:SetPoint("TOPRIGHT", menu, "TOPRIGHT", -3, -3 - (i - 1) * MENU_ROW_H)
        row.hover = row:CreateTexture(nil, "BACKGROUND")
        row.hover:SetAllPoints()
        row.hover:SetColorTexture(unpack(Theme.hoverWash))
        row.hover:Hide()
        row.label = W.Text(row, 11, Theme.text)
        row.label:SetPoint("LEFT", 8, 0)
        row.label:SetPoint("RIGHT", -8, 0)
        row:SetScript("OnEnter", function(self) self.hover:Show() end)
        row:SetScript("OnLeave", function(self) self.hover:Hide() end)
        row:SetScript("OnClick", function(self)
            if self.choiceVal ~= nil then
                menu:Hide()
                setVal(self.choiceVal)
            end
        end)
        menuRows[i] = row
    end

    local btn = W.DropdownButton(parent, "", btnW, function()
        if not ns.MasterLoot.CanPlayerEditSetup() then
            return
        end
        if menu:IsShown() then
            menu:Hide()
            return
        end
        closeAllMenus(menu)
        items = getChoices()
        offset = 0
        drawMenu()
    end)
    btn:SetPoint("TOPLEFT", parent, "TOPLEFT", x + labelW, y)
    menu:SetPoint("TOPLEFT", btn, "BOTTOMLEFT", 0, -2)

    addRefresher(function()
        local canEdit = ns.MasterLoot.CanPlayerEditSetup()
        btn:SetDisabled(not canEdit)
        if not canEdit then
            menu:Hide()
        end
        local cur = getVal()
        if formatSelected then
            btn:SetLabel(formatSelected(cur))
            return
        end
        local list = getChoices()
        for _, c in ipairs(list) do
            if c.value == cur then
                btn:SetLabel(c.label)
                return
            end
        end
        btn:SetLabel(list[1] and list[1].label or "")
    end)

    return btn
end

-- Reusable typing + autocomplete + dropdown player list picker --------------
-- Used for both Council members and the prioritized DE fallback queue.
local function makePlayerListPicker(parent, x, y, opts)
    local placeholder = opts.placeholder or "Search or pick player..."
    local maxChips = opts.maxChips or 8
    local numbered = opts.numbered == true
    local getList = opts.getList
    local hasMember = opts.hasMember
    local addMember = opts.addMember
    local removeMember = opts.removeMember

    local addBox
    local suggestMenu
    local suggestRows = {}
    local suggestItems = {}
    local suggestOffset = 0
    local MAX_SUGGEST_ROWS = 8

    local function doAdd(rawName)
        if not ns.MasterLoot.CanPlayerEditSetup() then return end
        local name = ns.ShortName(rawName)
        if name ~= "" then
            addMember(name)
            addBox:SetText("")
            addBox:ClearFocus()
            if suggestMenu then suggestMenu:Hide() end
            commitSetupChange()
        end
    end

    local function filterSuggestions(query)
        local g = ns.Store.Guild()
        local setup = g and g.setup
        local q = ns.Trim(query or ""):lower()
        local matches = {}
        for _, c in ipairs(ns.MasterLoot.SuggestCandidates()) do
            if not hasMember(setup, c.name) then
                if q == "" or c.name:lower():find(q, 1, true) then
                    matches[#matches + 1] = c
                end
            end
        end
        return matches
    end

    local function drawSuggestMenu()
        if not suggestMenu then return end
        local total = #suggestItems
        if total == 0 then
            suggestMenu:Hide()
            return
        end
        local shown = math.min(total, MAX_SUGGEST_ROWS)
        local maxOff = math.max(0, total - MAX_SUGGEST_ROWS)
        if suggestOffset > maxOff then suggestOffset = maxOff end
        suggestMenu:SetHeight(shown * MENU_ROW_H + 6)
        for i = 1, MAX_SUGGEST_ROWS do
            local item = suggestItems[suggestOffset + i]
            local row = suggestRows[i]
            if item and i <= shown then
                row.candName = item.name
                local dot = item.online and "|cff3ddc7a* |r" or "|cff666a73* |r"
                row.label:SetText(dot .. Theme.ClassHex(item.class) .. item.name .. "|r")
                row:Show()
            else
                row.candName = nil
                row:Hide()
            end
        end
        suggestMenu:Show()
    end

    local function openSuggestions(query, allowEmpty)
        closeAllMenus(suggestMenu)
        if not ns.MasterLoot.CanPlayerEditSetup() then
            if suggestMenu then suggestMenu:Hide() end
            return
        end
        if not allowEmpty and ns.Trim(query or "") == "" then
            if suggestMenu then suggestMenu:Hide() end
            return
        end
        suggestItems = filterSuggestions(query)
        suggestOffset = 0
        drawSuggestMenu()
    end

    addBox = W.InputBox(parent, 168, 22, placeholder, function(text)
        if addBox:HasFocus() then
            openSuggestions(text, false)
        end
    end, function(text)
        local matches = filterSuggestions(text)
        if #matches > 0 then
            doAdd(matches[1].name)
        else
            doAdd(text)
        end
    end)
    addBox:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    addBox:HookScript("OnEscapePressed", function()
        if suggestMenu then suggestMenu:Hide() end
    end)

    local dropBtn = W.GlyphButton(parent, W.ICONS.down, "v", 24, 22, function()
        if suggestMenu and suggestMenu:IsShown() then
            suggestMenu:Hide()
        else
            openSuggestions(addBox:GetText() or "", true)
        end
    end, 10)
    dropBtn:SetPoint("LEFT", addBox, "RIGHT", 4, 0)

    local addBtn = W.Button(parent, "Add", 52, 22, function()
        local text = addBox:GetText() or ""
        local matches = filterSuggestions(text)
        if #matches == 1 then
            doAdd(matches[1].name)
        else
            doAdd(text)
        end
    end)
    addBtn:SetPoint("LEFT", dropBtn, "RIGHT", 4, 0)

    suggestMenu = W.Panel(parent, { 0.05, 0.05, 0.05, 0.98 }, Theme.borderControl)
    suggestMenu:SetWidth(196)
    suggestMenu:SetPoint("TOPLEFT", addBox, "BOTTOMLEFT", 0, -2)
    suggestMenu:SetFrameStrata("TOOLTIP")
    suggestMenu:EnableMouse(true)
    suggestMenu:EnableMouseWheel(true)
    suggestMenu:SetScript("OnMouseWheel", function(_, delta)
        local maxOff = math.max(0, #suggestItems - MAX_SUGGEST_ROWS)
        suggestOffset = math.max(0, math.min(maxOff, suggestOffset - delta))
        drawSuggestMenu()
    end)
    suggestMenu:Hide()
    openMenus[#openMenus + 1] = suggestMenu

    for i = 1, MAX_SUGGEST_ROWS do
        local row = CreateFrame("Button", nil, suggestMenu)
        row:SetHeight(MENU_ROW_H)
        row:SetPoint("TOPLEFT", suggestMenu, "TOPLEFT", 3, -3 - (i - 1) * MENU_ROW_H)
        row:SetPoint("TOPRIGHT", suggestMenu, "TOPRIGHT", -3, -3 - (i - 1) * MENU_ROW_H)
        row.hover = row:CreateTexture(nil, "BACKGROUND")
        row.hover:SetAllPoints()
        row.hover:SetColorTexture(unpack(Theme.hoverWash))
        row.hover:Hide()
        row.label = W.Text(row, 11, Theme.text)
        row.label:SetPoint("LEFT", 6, 0)
        row.label:SetPoint("RIGHT", -6, 0)
        row:SetScript("OnEnter", function(self) self.hover:Show() end)
        row:SetScript("OnLeave", function(self) self.hover:Hide() end)
        row:SetScript("OnClick", function(self)
            if self.candName then doAdd(self.candName) end
        end)
        suggestRows[i] = row
    end

    local chipY = y - 28
    local chips = {}
    local rowsCount = math.ceil(maxChips / 2)
    for i = 1, maxChips do
        local col = (i - 1) % 2
        local r = math.floor((i - 1) / 2)
        local chip = W.Button(parent, "", 124, 20, function(self)
            if not ns.MasterLoot.CanPlayerEditSetup() or not self.memberName then return end
            removeMember(self.memberName)
            commitSetupChange()
        end)
        chip:SetPoint("TOPLEFT", parent, "TOPLEFT", x + col * 130, chipY - r * 24)
        chip:Hide()
        chips[i] = chip
    end

    addRefresher(function()
        local canEdit = ns.MasterLoot.CanPlayerEditSetup()
        addBtn:SetDisabled(not canEdit)
        dropBtn:SetDisabled(not canEdit)
        addBox:SetReadOnly(not canEdit)
        if not canEdit then
            suggestMenu:Hide()
        end
        local members = getList() or {}
        for i = 1, maxChips do
            local name = members[i]
            local chip = chips[i]
            if name then
                chip.memberName = name
                local cls = ns.MasterLoot.ClassForName(name)
                local prefix = numbered and (Theme.Hex(Theme.dim) .. i .. ". |r") or ""
                local display = cls and (Theme.ClassHex(cls) .. name .. "|r") or name
                local suffix = canEdit and (Theme.Hex(Theme.dim) .. " x|r") or ""
                chip:SetLabel(prefix .. display .. suffix)
                chip:SetDisabled(not canEdit)
                chip:Show()
            else
                chip.memberName = nil
                chip:Hide()
            end
        end
    end)

    return chipY - rowsCount * 24 - 4
end

-- Council section (left column) ---------------------------------------------

local function buildCouncilSection(parent, x, y)
    sectionHeader(parent, x, y, "Council")

    local permTag = W.Text(parent, 10, Theme.muted)
    permTag:SetPoint("TOPLEFT", parent, "TOPLEFT", x + 56, y - 1)
    y = y - 22

    makeDropdown(parent, x, y, "Rank:", 46, 206,
        function() return ns.MasterLoot.GuildRanks() end,
        function() return ns.Store.Setup().councilRank end,
        function(val)
            local g = ns.Store.Guild()
            if g then
                g.setup.councilRank = val
                commitSetupChange()
            end
        end)
    y = y - 30

    local endY = makePlayerListPicker(parent, x, y, {
        placeholder = "Search or pick player...",
        maxChips = MAX_MEMBER_CHIPS,
        numbered = false,
        getList = function()
            local g = ns.Store.Guild()
            return g and g.setup and g.setup.councilMembers or {}
        end,
        hasMember = ns.Store.IsNamedCouncil,
        addMember = function(name)
            local g = ns.Store.Guild()
            if g then
                g.setup.councilMembers[#g.setup.councilMembers + 1] = name
            end
        end,
        removeMember = function(name)
            local g = ns.Store.Guild()
            if not g then return end
            for k = #g.setup.councilMembers, 1, -1 do
                if g.setup.councilMembers[k] == name then
                    table.remove(g.setup.councilMembers, k)
                end
            end
        end,
    })

    addRefresher(function()
        local canEdit = ns.MasterLoot.CanPlayerEditSetup()
        permTag:SetText(canEdit and "(Editable)" or "(GM / Rank 1 only)")
    end)

    return endY
end

-- Response Options section (right column) -----------------------------------

local function buildResponsesSection(parent, x, y)
    sectionHeader(parent, x, y, "Response Options")
    y = y - 22

    local rows = {}
    for i = 1, MAX_OPTIONS do
        local row = CreateFrame("Frame", nil, parent)
        row:SetSize(COL_W, 24)
        row:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y - (i - 1) * 26)

        local swatch = CreateFrame("Button", nil, row)
        swatch:SetSize(20, 20)
        swatch:SetPoint("LEFT", 0, 0)
        swatch.bg = swatch:CreateTexture(nil, "BACKGROUND")
        swatch.bg:SetAllPoints()
        swatch.border = W.Border(swatch, Theme.borderControl, "BORDER")
        swatch:SetScript("OnClick", function(self)
            if self.disabled or not ns.MasterLoot.CanPlayerEditSetup() then return end
            local g = ns.Store.Guild()
            local opt = g and g.setup.responses[i]
            if opt then
                opt.color = nextSwatchHex(opt.color)
                commitSetupChange()
            end
        end)
        swatch:SetScript("OnEnter", function(self)
            if not self.disabled then self.border:SetColor(Theme.accent) end
        end)
        swatch:SetScript("OnLeave", function(self)
            self.border:SetColor(Theme.borderControl)
        end)
        function swatch:SetDisabled(v)
            self.disabled = (v == true)
            self:SetAlpha(self.disabled and 0.45 or 1)
        end
        row.swatch = swatch

        local function commitLabel(text)
            if not ns.MasterLoot.CanPlayerEditSetup() then return end
            local g = ns.Store.Guild()
            local opt = g and g.setup.responses[i]
            local clean = ns.CleanField(text, 20)
            if opt and clean ~= "" and opt.label ~= clean then
                opt.label = clean
                commitSetupChange()
            end
        end
        local box = W.InputBox(row, 134, 20, "Label", nil, commitLabel)
        box:HookScript("OnEditFocusLost", function(self)
            commitLabel(self:GetText() or "")
        end)
        box:SetPoint("LEFT", swatch, "RIGHT", 6, 0)
        row.box = box

        local upBtn = W.GlyphButton(row, W.ICONS.up, "^", 22, 20, function()
            if not ns.MasterLoot.CanPlayerEditSetup() or i <= 1 then return end
            local g = ns.Store.Guild()
            local list = g and g.setup.responses
            if list and list[i] and list[i - 1] then
                list[i], list[i - 1] = list[i - 1], list[i]
                commitSetupChange()
            end
        end, 10)
        upBtn:SetPoint("LEFT", box, "RIGHT", 4, 0)
        row.upBtn = upBtn

        local dnBtn = W.GlyphButton(row, W.ICONS.down, "v", 22, 20, function()
            if not ns.MasterLoot.CanPlayerEditSetup() then return end
            local g = ns.Store.Guild()
            local list = g and g.setup.responses
            if list and list[i] and list[i + 1] then
                list[i], list[i + 1] = list[i + 1], list[i]
                commitSetupChange()
            end
        end, 10)
        dnBtn:SetPoint("LEFT", upBtn, "RIGHT", 2, 0)
        row.dnBtn = dnBtn

        local delBtn = W.GlyphButton(row, W.ICONS.close, "x", 22, 20, function()
            if not ns.MasterLoot.CanPlayerEditSetup() then return end
            local g = ns.Store.Guild()
            local list = g and g.setup.responses
            if list and #list > 1 and list[i] then
                table.remove(list, i)
                commitSetupChange()
            end
        end, 9)
        delBtn:SetPoint("LEFT", dnBtn, "RIGHT", 4, 0)
        row.delBtn = delBtn

        rows[i] = row
    end

    local addOptBtn = W.Button(parent, "+ Add Option", 104, 22, function()
        if not ns.MasterLoot.CanPlayerEditSetup() then return end
        local g = ns.Store.Guild()
        if not g or #g.setup.responses >= MAX_OPTIONS then return end
        local n = #g.setup.responses + 1
        local sw = ns.Store.COLOR_SWATCHES[((n - 1) % #ns.Store.COLOR_SWATCHES) + 1]
        g.setup.responses[n] = { id = "opt" .. n, label = "Option " .. n, color = sw.hex }
        commitSetupChange()
    end)
    addOptBtn:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y - MAX_OPTIONS * 26 - 2)

    local passNote = W.Text(parent, 10, Theme.dim)
    passNote:SetPoint("LEFT", addOptBtn, "RIGHT", 8, 0)
    passNote:SetText("Pass is always included")

    addRefresher(function()
        local g = ns.Store.Guild()
        local list = (g and g.setup and g.setup.responses) or ns.Store.DefaultSetup().responses
        local canEdit = ns.MasterLoot.CanPlayerEditSetup()
        for i = 1, MAX_OPTIONS do
            local opt = list[i]
            local row = rows[i]
            if opt then
                local rgb = ns.HexToColor(opt.color)
                row.swatch.bg:SetColorTexture(rgb[1], rgb[2], rgb[3], 1)
                row.swatch:SetDisabled(not canEdit)
                if not row.box:HasFocus() then
                    row.box:SetText(opt.label or "")
                    if row.box.SetCursorPosition then row.box:SetCursorPosition(0) end
                end
                row.box:SetReadOnly(not canEdit)
                row.upBtn:SetDisabled(not canEdit or i == 1)
                row.dnBtn:SetDisabled(not canEdit or i == #list)
                row.delBtn:SetDisabled(not canEdit or #list <= 1)
                row:Show()
            else
                row:Hide()
            end
        end
        addOptBtn:SetDisabled(not canEdit or #list >= MAX_OPTIONS)
    end)

    return y - MAX_OPTIONS * 26 - 30
end

-- Options, Auto-DE, Guild Sync & Debug Mode ---------------------------------

local function buildInviteKeyword(parent, x, y)
    local label = W.Text(parent, 11, Theme.text)
    label:SetText("Whisper auto-invite")
    local box = W.InputBox(parent, INVITE_INPUT_W, INVITE_INPUT_H, "Keyword (blank = off)")
    box:SetPoint("TOPLEFT", parent, "TOPLEFT", x + INVITE_LABEL_W, y)
    label:SetPoint("LEFT", box, "LEFT", -INVITE_LABEL_W, 0)
    W.Tooltip(box, function(tip)
        tip:SetText("Whisper auto-invite")
        tip:AddLine("Anyone who whispers this exact keyword gets an invite.")
        tip:AddLine("Case doesn't matter. Leave blank to turn off.")
        tip:AddLine("Full parties convert to raids when you lead.")
    end)

    local function refresh()
        if not box:HasFocus() then
            box:SetText(ns.db.settings.inviteKeyword)
        end
    end
    box:HookScript("OnEditFocusLost", function(self)
        ns.AutoInvite.SetKeyword(self:GetText())
        refresh()
    end)
    addRefresher(refresh)
    refresh()
    return y - INVITE_INPUT_H - SECTION_GAP
end

local function buildBottomSections(parent, y)
    local leftX = PAD
    local rightX = PAD + COL_W + 24

    sectionHeader(parent, leftX, y, "Options")
    sectionHeader(parent, rightX, y, "Disenchant & Sync")
    y = y - 22

    local blindCb = W.Toggle(parent, "Blind Voting (guild)",
        function() return ns.Store.Setup().blindVoting == true end,
        function(v)
            if not ns.MasterLoot.CanPlayerEditSetup() then return end
            local g = ns.Store.Guild()
            if g then
                g.setup.blindVoting = v
                commitSetupChange()
            end
        end)
    blindCb:SetPoint("TOPLEFT", parent, "TOPLEFT", leftX, y)

    local annCb = W.Toggle(parent, "Raid Announcements (guild)",
        function() return ns.Store.Setup().announceAwards ~= false end,
        function(v)
            if not ns.MasterLoot.CanPlayerEditSetup() then return end
            local g = ns.Store.Guild()
            if g then
                g.setup.announceAwards = v
                commitSetupChange()
            end
        end)
    annCb:SetPoint("TOPLEFT", parent, "TOPLEFT", leftX, y - 24)
    W.Tooltip(annCb, function(tip)
        tip:SetText("Raid Announcements")
        tip:AddLine("Link eligible drops in raid chat when the Master Looter opens boss loot.")
        tip:AddLine("Also announce confirmed manual items, rolls and awards.")
    end)

    local passCb = W.Toggle(parent, "Auto-Pass Unusable Gear",
        function() return ns.db and ns.db.settings and ns.db.settings.autoPass == true end,
        function(v)
            if ns.db then ns.db.settings.autoPass = v end
        end)
    passCb:SetPoint("TOPLEFT", parent, "TOPLEFT", leftX, y - 48)

    local mapCb = W.Toggle(parent, "Show Minimap Button",
        function() return not (ns.db and ns.db.settings and ns.db.settings.minimap and ns.db.settings.minimap.hide == true) end,
        function(v)
            if ns.Minimap then ns.Minimap.SetShown(v) end
        end)
    mapCb:SetPoint("TOPLEFT", parent, "TOPLEFT", leftX, y - 72)

    local soundCb = W.Toggle(parent, "Raid Poll Voice Cue",
        function() return not (ns.db and ns.db.settings and ns.db.settings.pollSound == false) end,
        function(v)
            if ns.db then ns.db.settings.pollSound = v end
        end)
    soundCb:SetPoint("TOPLEFT", parent, "TOPLEFT", leftX, y - 96)

    local gnomeCb = W.Toggle(parent, "Casino Royale Gnome Mode",
        function() return ns.db and ns.db.settings.gnomeMode == true end,
        function(enabled)
            if not ns.db then return end
            ns.db.settings.gnomeMode = enabled
            ns.RouletteWindow.RefreshDancers()
        end)
    gnomeCb:SetPoint("TOPLEFT", parent, "TOPLEFT", leftX, y - GNOME_ROW_OFFSET)
    W.Tooltip(gnomeCb, function(tip)
        tip:SetText("Gnome Mode")
        tip:AddLine("Show dancing Winter Veil helpers, snow and festive lights only on your screen.")
    end)

    makeDropdown(parent, leftX, y - TIMEOUT_ROW_OFFSET, "Timeout:", 62, 160,
        function() return TIMEOUT_CHOICES end,
        function() return tonumber(ns.Store.Setup().timeout) or 0 end,
        function(val)
            local g = ns.Store.Guild()
            if g then
                g.setup.timeout = val
                commitSetupChange()
            end
        end)

    local optionsEndY = buildInviteKeyword(parent, leftX, y - INVITE_ROW_OFFSET)

    -- Right column: Auto-DE threshold + multi-player fallback DE queue + Guild Sync
    makeDropdown(parent, rightX, y, "Auto-DE:", 64, 188,
        function() return AUTO_DE_CHOICES end,
        function() return tonumber(ns.Store.Setup().autoDeQuality) or 0 end,
        function(val)
            local g = ns.Store.Guild()
            if g then
                g.setup.autoDeQuality = val
                commitSetupChange()
            end
        end)

    local deEndY = makePlayerListPicker(parent, rightX, y - 30, {
        placeholder = "Add DE raider (priority)...",
        maxChips = 4,
        numbered = true,
        getList = function()
            local g = ns.Store.Guild()
            return g and ns.Store.DERaiders(g.setup) or {}
        end,
        hasMember = ns.Store.IsDERaider,
        addMember = function(name)
            local g = ns.Store.Guild()
            if g then
                local list = ns.Store.DERaiders(g.setup)
                list[#list + 1] = name
            end
        end,
        removeMember = function(name)
            local g = ns.Store.Guild()
            if not g then return end
            local list = ns.Store.DERaiders(g.setup)
            for k = #list, 1, -1 do
                if list[k] == name then
                    table.remove(list, k)
                end
            end
        end,
    })

    local syncInfo = W.Text(parent, 11, Theme.muted)
    syncInfo:SetPoint("TOPLEFT", parent, "TOPLEFT", rightX, deEndY - 2)

    local syncBtn = W.Button(parent, "Sync Now", 82, 22, function()
        ns.Sync.SendHello()
        ns.Print("Requested guild sync.")
    end)
    syncBtn:SetPoint("TOPLEFT", parent, "TOPLEFT", rightX, deEndY - 22)

    local councilBtn = W.Button(parent, "Council", 74, 22, function()
        if ns.CouncilWindow then ns.CouncilWindow.Show() end
    end)
    councilBtn:SetPoint("LEFT", syncBtn, "RIGHT", 6, 0)

    local histBtn = W.Button(parent, "History", 74, 22, function()
        if ns.HistoryWindow then ns.HistoryWindow.Show() end
    end)
    histBtn:SetPoint("LEFT", councilBtn, "RIGHT", 6, 0)

    -- Debug Mode section (full width below)
    local dy = math.min(optionsEndY, deEndY - 56)
    sectionHeader(parent, leftX, dy, "Debug Mode")
    dy = dy - 22

    local dbgCb = W.Toggle(parent, "Enable Debug Mode (solo raid simulator)",
        function() return ns.Debug and ns.Debug.IsActive() end,
        function(v)
            ns.Debug.SetActive(v)
            Settings.Refresh()
        end)
    dbgCb:SetPoint("TOPLEFT", parent, "TOPLEFT", leftX, dy)

    local logCb = W.Toggle(parent, "Sync & Session Chat Log",
        function() return ns.db and ns.db.settings and ns.db.settings.debugLog == true end,
        function(v)
            if ns.db then ns.db.settings.debugLog = v end
        end)
    logCb:SetPoint("TOPLEFT", parent, "TOPLEFT", rightX, dy)
    dy = dy - 28

    local roleLbl = W.Text(parent, 11, Theme.text)
    roleLbl:SetPoint("TOPLEFT", parent, "TOPLEFT", leftX, dy - 4)
    roleLbl:SetText("Role:")

    local roleBtns = {}
    local rx = leftX + 40
    for _, spec in ipairs(ns.Debug.ROLES) do
        local rb = W.Button(parent, spec.label, 96, 22, function()
            ns.Debug.SetRole(spec.value)
            Settings.Refresh()
        end)
        rb:SetPoint("TOPLEFT", parent, "TOPLEFT", rx, dy)
        rx = rx + 102
        roleBtns[spec.value] = rb
    end
    dy = dy - 30

    local simLootBtn = W.Button(parent, "Simulate Boss Loot", 132, 22, function()
        ns.Debug.SimulateBossLoot()
    end)
    simLootBtn:SetPoint("TOPLEFT", parent, "TOPLEFT", leftX, dy)

    local seedBtn = W.Button(parent, "Seed History", 98, 22, function()
        ns.Debug.SeedHistory()
    end)
    seedBtn:SetPoint("LEFT", simLootBtn, "RIGHT", 6, 0)

    local syncSimBtn = W.Button(parent, "Test Guild Sync", 110, 22, function()
        ns.Debug.SimulateGuildSync()
    end)
    syncSimBtn:SetPoint("LEFT", seedBtn, "RIGHT", 6, 0)

    local resetBtn = W.Button(parent, "Reset Debug", 96, 22, function()
        ns.Debug.Reset()
    end)
    resetBtn:SetPoint("LEFT", syncSimBtn, "RIGHT", 6, 0)

    addRefresher(function()
        local canEdit = ns.MasterLoot.CanPlayerEditSetup()
        blindCb:SetDisabled(not canEdit)
        annCb:SetDisabled(not canEdit)
        blindCb:Update()
        annCb:Update()
        passCb:Update()
        mapCb:Update()
        soundCb:Update()
        gnomeCb:Update()
        dbgCb:Update()
        logCb:Update()

        local g = ns.Store.Guild()
        local hCount = g and #ns.Store.SortedHistory(g) or 0
        syncInfo:SetText(string.format("%d peers  ·  %d history entries", ns.Sync.PeerCount(), hCount))

        local dbgOn = ns.Debug and ns.Debug.IsActive()
        local curRole = ns.Debug and ns.Debug.Role() or "ml"
        for val, rb in pairs(roleBtns) do
            rb:SetDisabled(not dbgOn)
            rb:SetSelected(dbgOn and val == curRole)
        end
        simLootBtn:SetDisabled(not dbgOn)
        seedBtn:SetDisabled(not dbgOn)
        syncSimBtn:SetDisabled(not dbgOn)
        resetBtn:SetDisabled(not dbgOn)
    end)
end

-- Panel registration --------------------------------------------------------

local function buildPanel()
    panel = CreateFrame("Frame")
    -- Blizzard takes ownership only after all the login controls are built.
    panel:Hide()
    panel.name = ns.TITLE

    local logo = panel:CreateTexture(nil, "ARTWORK")
    logo:SetSize(22, 22)
    logo:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, -14)
    logo:SetTexture(ns.ICON)

    local title = W.Text(panel, 16, Theme.text)
    title:SetPoint("LEFT", logo, "RIGHT", 8, 0)
    title:SetText(ns.TITLE)

    local leftEnd = buildCouncilSection(panel, PAD, -48)
    local rightEnd = buildResponsesSection(panel, PAD + COL_W + 24, -48)
    buildBottomSections(panel, math.min(leftEnd, rightEnd) - 8)

    panel:HookScript("OnShow", function()
        if ns.MasterLoot and ns.MasterLoot.RequestGuildRoster then
            ns.MasterLoot.RequestGuildRoster()
        end
        Settings.Refresh()
    end)
    panel:HookScript("OnHide", function()
        closeAllMenus()
    end)
    panel.OnCommit = function() end
    panel.OnDefault = function() end
    panel.OnRefresh = function() Settings.Refresh() end
end

function Settings.Init()
    if panel then
        return
    end
    buildPanel()
    if _G.Settings and type(_G.Settings.RegisterCanvasLayoutCategory) == "function" then
        local ok, cat = pcall(_G.Settings.RegisterCanvasLayoutCategory, panel, ns.TITLE)
        if ok and cat then
            pcall(_G.Settings.RegisterAddOnCategory, cat)
            categoryID = cat.GetID and cat:GetID() or nil
        end
    elseif type(_G.InterfaceOptions_AddCategory) == "function" then
        pcall(_G.InterfaceOptions_AddCategory, panel)
    end
end

function Settings.Refresh()
    for i = 1, #refreshers do
        pcall(refreshers[i])
    end
end

function Settings.Open()
    if not panel then
        Settings.Init()
    end
    Settings.Refresh()
    if categoryID and _G.Settings and type(_G.Settings.OpenToCategory) == "function" then
        _G.Settings.OpenToCategory(categoryID)
    elseif type(_G.InterfaceOptionsFrame_OpenToCategory) == "function" then
        _G.InterfaceOptionsFrame_OpenToCategory(panel)
    else
        ns.Print("Open Game Menu -> Options -> AddOns -> Dancouncil.")
    end
end

function Settings.Frame()
    return panel
end

ns.OnRefresh(function()
    if panel and panel:IsShown() then
        Settings.Refresh()
    end
end)
