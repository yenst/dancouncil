local _, ns = ...

-- Shared controls for the bundled flat look and optional DaylightUI or
-- EllesmereUI skins. Preserve icons and selection marks across repaints.
local Theme = ns.Theme
local W = {}
ns.W = W

W.TITLE_BAR_HEIGHT = 26
W.FOOTER_BAR_HEIGHT = 34
local ICON_BASE = "Interface\\AddOns\\Dancouncil\\Media\\icons\\"
W.ICONS = {
    up = ICON_BASE .. "up",
    down = ICON_BASE .. "down",
    left = ICON_BASE .. "left",
    right = ICON_BASE .. "right",
    close = ICON_BASE .. "close",
    roulette = ICON_BASE .. "roulette",
    poll = ICON_BASE .. "poll",
    roll = ICON_BASE .. "roll",
    disenchant = ICON_BASE .. "disenchant",
    bank = ICON_BASE .. "bank",
}

local ICON_CROP = 0.07
local SCROLL_TRACK_W = 6
local SCROLL_THUMB_W = 4
local SCROLL_MIN_THUMB = 18

local trackedFonts = setmetatable({}, { __mode = "k" })
local trackedAccents = {}

-- Helpers -------------------------------------------------------------------

local function disablePixelSnap(tex)
    if tex.SetSnapToPixelGrid then
        tex:SetSnapToPixelGrid(false)
        tex:SetTexelSnappingBias(0)
    end
end

function W.PixelSize(frame)
    local _, ph = GetPhysicalScreenSize and GetPhysicalScreenSize()
    local perfect = (ph and ph > 0) and (768 / ph) or 1
    local es = (frame and frame.GetEffectiveScale and frame:GetEffectiveScale())
        or (UIParent and UIParent.GetEffectiveScale and UIParent:GetEffectiveScale())
        or 1
    if type(es) ~= "number" or es <= 0 then
        es = 1
    end
    return perfect / es
end

local function makeSolid(parent, layer, color, sublevel)
    local tex = parent:CreateTexture(nil, layer, nil, sublevel)
    tex:SetColorTexture(color[1], color[2], color[3], color[4] or 1)
    tex:SetAllPoints()
    return tex
end

local function raiseAbove(parent, delta)
    local child = CreateFrame("Frame", nil, parent)
    child:SetAllPoints()
    if parent.GetFrameLevel and child.SetFrameLevel then
        child:SetFrameLevel((parent:GetFrameLevel() or 0) + (delta or 3))
    end
    return child
end

function W.Border(frame, color, layer, sublevel)
    local c = color or Theme.border
    local r, g, b, a = c[1], c[2], c[3], c[4] or 1
    layer = layer or "BORDER"
    sublevel = sublevel or 0

    local function strip()
        local t = frame:CreateTexture(nil, layer, nil, sublevel)
        t:SetColorTexture(r, g, b, a)
        disablePixelSnap(t)
        return t
    end

    local top, bottom, left, right = strip(), strip(), strip(), strip()
    local lastPx

    local function snap()
        local px = W.PixelSize(frame)
        if px == lastPx then
            return
        end
        lastPx = px
        top:ClearAllPoints()
        top:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
        top:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
        top:SetHeight(px)

        bottom:ClearAllPoints()
        bottom:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
        bottom:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
        bottom:SetHeight(px)

        left:ClearAllPoints()
        left:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -px)
        left:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, px)
        left:SetWidth(px)

        right:ClearAllPoints()
        right:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, -px)
        right:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, px)
        right:SetWidth(px)
    end

    snap()
    if frame.HookScript then
        frame:HookScript("OnShow", snap)
        frame:HookScript("OnSizeChanged", snap)
    end

    local border = { top = top, bottom = bottom, left = left, right = right }
    function border:SetColor(nr, ng, nb, na)
        if type(nr) == "table" then
            nr, ng, nb, na = nr[1], nr[2], nr[3], nr[4]
        end
        na = na or 1
        top:SetColorTexture(nr, ng, nb, na)
        bottom:SetColorTexture(nr, ng, nb, na)
        left:SetColorTexture(nr, ng, nb, na)
        right:SetColorTexture(nr, ng, nb, na)
    end
    return border
end

local function setBorderColor(target, r, g, b, a)
    if type(r) == "table" then
        r, g, b, a = r[1], r[2], r[3], r[4]
    end
    a = a or 1
    if type(target.border) == "table" and target.border.SetColor then
        target.border:SetColor(r, g, b, a)
        return
    end
    local eui = not Theme.daylight and _G.EllesmereUI
    local pp = eui and (eui.PanelPP or eui.PP)
    if pp and pp.SetBorderColor then
        pp.SetBorderColor(target, r, g, b, a)
    end
end

local function applyTextFont(fs, size, explicitFlags)
    local flags = (explicitFlags ~= nil) and explicitFlags or (Theme.fontFlags or "")
    local useShadow = (flags == "" or Theme.daylight ~= nil) and Theme.fontShadow ~= false
    local eui = not Theme.daylight and _G.EllesmereUI
    if eui and type(eui.PrimeFontShadow) == "function" then
        pcall(eui.PrimeFontShadow, fs, useShadow)
    end
    fs:SetFont(Theme.font, size, flags)
    if not fs:GetFont() then
        fs:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", size, flags)
    end
    if fs.SetShadowOffset then
        if useShadow then
            fs:SetShadowOffset(1, -1)
            if fs.SetShadowColor then
                fs:SetShadowColor(0, 0, 0, 0.85)
            end
        else
            fs:SetShadowOffset(0, 0)
        end
    end
end

Theme.OnChange(function()
    for fs, info in pairs(trackedFonts) do
        applyTextFont(fs, info.size, info.flags)
    end
    for i = 1, #trackedAccents do
        pcall(trackedAccents[i])
    end
end)

-- Typography & lines --------------------------------------------------------

function W.SetFont(fs, size, flags)
    trackedFonts[fs] = { size = size, flags = flags }
    applyTextFont(fs, size, flags)
end

function W.Text(parent, size, color, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    W.SetFont(fs, size or 12)
    fs:SetTextColor(unpack(color or Theme.text))
    fs:SetJustifyH(justify or "LEFT")
    fs:SetWordWrap(false)
    return fs
end

function W.Line(parent, color)
    local line = parent:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(unpack(color or Theme.hairline))
    line:SetHeight(W.PixelSize(parent))
    disablePixelSnap(line)
    return line
end

function W.Tooltip(frame, build)
    frame:HookScript("OnEnter", function(self)
        if not GameTooltip then
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        build(GameTooltip, self)
        GameTooltip:Show()
    end)
    frame:HookScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
end

-- Panels & icon tiles -------------------------------------------------------

local PANEL_STYLES = {
    inset = { bg = "inset", border = "border", eui = { inset = true } },
    raised = { bg = "bgRaised", border = "border", eui = {} },
    shade = { bg = "barBg", border = "border", eui = { shade = true } },
    input = { bg = "input", border = "border" },
}

-- Skinning lives on an inner bgFrame so EUI's Restrip pass never touches
-- caller-created textures on the panel itself.
function W.Panel(parent, styleOrBg, borderColor)
    local frame = CreateFrame("Frame", nil, parent)
    local bgFrame = CreateFrame("Frame", nil, frame)
    bgFrame:SetAllPoints()
    if frame.GetFrameLevel and bgFrame.SetFrameLevel then
        bgFrame:SetFrameLevel(frame:GetFrameLevel() or 0)
    end
    frame.bgFrame = bgFrame

    local spec = (type(styleOrBg) == "string") and PANEL_STYLES[styleOrBg] or nil
    local S = Theme.skin
    if S and S.Panel and spec and spec.eui and not borderColor then
        S.Panel(bgFrame, spec.eui)
    else
        local fill = (spec and Theme[spec.bg])
            or (type(styleOrBg) == "table" and styleOrBg)
            or Theme.bgRaised
        local edge = borderColor or (spec and Theme[spec.border]) or Theme.border
        bgFrame.bg = makeSolid(bgFrame, "BACKGROUND", fill, -6)
        bgFrame.border = W.Border(bgFrame, edge, "BORDER", -5)
    end

    function frame:SetBorderColor(r, g, b, a)
        setBorderColor(bgFrame, r, g, b, a)
    end
    return frame
end

function W.ItemTexture(itemID, fallback)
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

function W.IconTile(parent, size)
    local tile = W.Panel(parent, "input")
    tile:SetSize(size, size)
    tile.icon = tile:CreateTexture(nil, "ARTWORK")
    tile.icon:SetPoint("TOPLEFT", 1, -1)
    tile.icon:SetPoint("BOTTOMRIGHT", -1, 1)
    tile.icon:SetTexCoord(ICON_CROP, 1 - ICON_CROP, ICON_CROP, 1 - ICON_CROP)
    function tile:SetQuality(quality)
        local r, g, b = Theme.QualityBorderColor(quality)
        if r then
            self:SetBorderColor(r, g, b, 1)
        else
            self:SetBorderColor(Theme.border)
        end
    end
    return tile
end

-- Buttons, dropdowns & icon tabs --------------------------------------------

local function paintButton(btn)
    local tint = (type(btn.tint) == "table") and btn.tint or nil
    local S = Theme.skin
    if S and btn._skinned then
        local c = tint or Theme.accent
        if btn.selected then
            btn.text:SetTextColor(c[1], c[2], c[3], 1)
            if btn.selBar then
                btn.selBar:SetColorTexture(c[1], c[2], c[3], 0.95)
                btn.selBar:Show()
            end
        elseif tint then
            btn.text:SetTextColor(tint[1], tint[2], tint[3], 1)
            if btn.selBar then
                btn.selBar:SetColorTexture(tint[1], tint[2], tint[3], 0.65)
                btn.selBar:Show()
            end
        else
            btn.text:SetTextColor(unpack(Theme.text))
            if btn.selBar then
                btn.selBar:Hide()
            end
        end
        return
    end

    if btn.selected then
        local c = tint or Theme.accent
        btn.bg:SetColorTexture(c[1] * 0.25, c[2] * 0.25, c[3] * 0.25, 0.92)
        btn.border:SetColor(c[1], c[2], c[3], 1)
        btn.text:SetTextColor(c[1], c[2], c[3], 1)
        return
    end
    if btn.hover then
        btn.bg:SetColorTexture(unpack(Theme.bgHover))
        if tint then
            btn.border:SetColor(tint[1], tint[2], tint[3], 0.9)
            btn.text:SetTextColor(tint[1], tint[2], tint[3], 1)
        else
            btn.border:SetColor(unpack(Theme.muted))
            btn.text:SetTextColor(unpack(Theme.text))
        end
        return
    end
    btn.bg:SetColorTexture(unpack(Theme.bgRaised))
    if tint then
        btn.border:SetColor(tint[1], tint[2], tint[3], 0.55)
        btn.text:SetTextColor(tint[1], tint[2], tint[3], 1)
    else
        btn.border:SetColor(unpack(Theme.borderControl))
        btn.text:SetTextColor(unpack(Theme.text))
    end
end

function W.Button(parent, label, width, height, onClick)
    local btn = CreateFrame("Button", nil, parent)
    btn.disabled, btn.selected, btn.hover = false, false, false
    btn:SetSize(width, height or 22)

    local S = Theme.skin
    if S and S.Button then
        S.Button(btn)
        btn._skinned = true
        local overlay = raiseAbove(btn, 3)
        btn.selBar = overlay:CreateTexture(nil, "OVERLAY")
        btn.selBar:SetPoint("BOTTOMLEFT", 4, 1)
        btn.selBar:SetPoint("BOTTOMRIGHT", -4, 1)
        btn.selBar:SetHeight(2)
        btn.selBar:Hide()
    else
        btn.bg = makeSolid(btn, "BACKGROUND", Theme.bgRaised)
        btn.border = W.Border(btn, Theme.borderControl, "BORDER")
        btn.hoverTex = makeSolid(btn, "HIGHLIGHT", Theme.hoverWash)
    end

    btn.text = W.Text(btn, 11, Theme.text, "CENTER")
    btn.text:SetPoint("LEFT", 6, 0)
    btn.text:SetPoint("RIGHT", -6, 0)
    btn.text:SetText(label or "")

    btn:HookScript("OnEnter", function(self)
        self.hover = true
        paintButton(self)
    end)
    btn:HookScript("OnLeave", function(self)
        self.hover = false
        paintButton(self)
    end)
    btn:SetScript("OnClick", function(self, ...)
        if not self.disabled and onClick then
            onClick(self, ...)
        end
    end)
    function btn:SetDisabled(v)
        self.disabled = (v == true)
        self:SetAlpha(self.disabled and 0.4 or 1)
    end
    function btn:SetSelected(v)
        self.selected = (v == true)
        paintButton(self)
    end
    function btn:SetTint(color)
        self.tint = color
        paintButton(self)
    end
    function btn:SetLabel(text)
        self.text:SetText(text)
    end
    trackedAccents[#trackedAccents + 1] = function()
        paintButton(btn)
    end
    paintButton(btn)
    return btn
end

-- Rounded dropdown trigger matching Marketplace's W.DropdownButton.
function W.DropdownButton(parent, label, width, onClick)
    local btn = CreateFrame("Button", nil, parent)
    btn.disabled = false
    btn:SetSize(width, 24)

    btn.text = W.Text(btn, 11, Theme.text, "LEFT")
    btn.text:SetPoint("LEFT", 10, 0)
    btn.text:SetPoint("RIGHT", -22, 0)
    btn.text:SetText(label or "")

    local S = Theme.skin
    if S and S.Dropdown then
        -- Daylight detects label-less controls as centered, icon-only arrows.
        if Theme.daylight then btn.Text = btn.text end
        S.Dropdown(btn)
    else
        btn.bg = makeSolid(btn, "BACKGROUND", Theme.bgRaised)
        btn.border = W.Border(btn, Theme.borderControl, "BORDER")
        btn.hoverTex = makeSolid(btn, "HIGHLIGHT", Theme.hoverWash)
        local arrow = btn:CreateTexture(nil, "OVERLAY")
        arrow:SetTexture(W.ICONS.down)
        arrow:SetVertexColor(1, 1, 1, 0.72)
        arrow:SetSize(10, 10)
        arrow:SetPoint("RIGHT", -7, 0)
        btn.arrow = arrow
    end

    btn:SetScript("OnClick", function(self, ...)
        if not self.disabled and onClick then
            onClick(self, ...)
        end
    end)
    function btn:SetDisabled(v)
        self.disabled = (v == true)
        self:SetAlpha(self.disabled and 0.4 or 1)
    end
    function btn:SetLabel(text)
        self.text:SetText(text)
    end
    return btn
end

-- Square icon tab button (styled after Marketplace's side tabs, EUI-skinned).
function W.IconButton(parent, size, onClick, opts)
    local btn = CreateFrame("Button", nil, parent)
    btn.disabled, btn.selected, btn.hover = false, false, false
    btn:SetSize(size, size)

    -- Create icon before S.Button so keepKeys protects it from Restrip.
    btn.icon = btn:CreateTexture(nil, "ARTWORK")
    local pad = (opts and opts.pad) or 3
    btn.icon:SetPoint("TOPLEFT", pad, -pad)
    btn.icon:SetPoint("BOTTOMRIGHT", -pad, pad)
    if opts and opts.noCrop then
        btn.icon:SetTexCoord(0, 1, 0, 1)
    else
        btn.icon:SetTexCoord(ICON_CROP, 1 - ICON_CROP, ICON_CROP, 1 - ICON_CROP)
    end

    local S = Theme.skin
    if S and S.Button then
        S.Button(btn, { "icon" })
        btn._skinned = true
    else
        btn.bg = makeSolid(btn, "BACKGROUND", Theme.bgRaised)
        btn.border = W.Border(btn, Theme.borderControl, "BORDER")
        btn.hoverTex = makeSolid(btn, "HIGHLIGHT", Theme.hoverWash)
    end

    local chrome = raiseAbove(btn, 3)
    local side = opts and opts.side or "left"
    local selBar = chrome:CreateTexture(nil, "OVERLAY")
    selBar:SetWidth(2)
    if side == "left" then
        selBar:SetPoint("TOPRIGHT", -1, -2)
        selBar:SetPoint("BOTTOMRIGHT", -1, 2)
    else
        selBar:SetPoint("TOPLEFT", 1, -2)
        selBar:SetPoint("BOTTOMLEFT", 1, 2)
    end
    selBar:Hide()

    local selWash = chrome:CreateTexture(nil, "BACKGROUND")
    selWash:SetAllPoints()
    selWash:Hide()

    local badge = chrome:CreateTexture(nil, "OVERLAY", nil, 2)
    badge:SetSize(8, 8)
    badge:SetPoint("BOTTOMRIGHT", -3, 3)
    badge:Hide()
    btn.badge = badge

    local function paint(self)
        local lit = self.hover or self.selected
        self.icon:SetAlpha(self.dimmed and 0.45 or (lit and 1 or 0.72))
        selBar:SetColorTexture(Theme.accent[1], Theme.accent[2], Theme.accent[3], 1)
        selBar:SetShown(self.selected)
        selWash:SetColorTexture(Theme.accent[1], Theme.accent[2], Theme.accent[3], 0.12)
        selWash:SetShown(self.selected)
        if not self._skinned and self.border then
            if self.selected then
                self.border:SetColor(Theme.accent)
            elseif self.hover then
                self.border:SetColor(Theme.muted)
            elseif type(self.qualityColor) == "table" then
                self.border:SetColor(self.qualityColor[1], self.qualityColor[2], self.qualityColor[3], 0.85)
            else
                self.border:SetColor(Theme.borderControl)
            end
        end
    end

    function btn:SetIcon(path)
        self.icon:SetTexture(path or "Interface\\Icons\\INV_Misc_QuestionMark")
    end
    function btn:SetSelected(v)
        self.selected = (v == true)
        paint(self)
    end
    function btn:SetQuality(quality)
        local r, g, b = Theme.QualityBorderColor(quality)
        self.qualityColor = r and { r, g, b } or nil
        paint(self)
    end
    function btn:SetAwarded(awarded)
        self.dimmed = (awarded == true)
        if awarded then
            badge:SetColorTexture(Theme.good[1], Theme.good[2], Theme.good[3], 0.95)
            badge:Show()
        else
            badge:Hide()
        end
        paint(self)
    end

    btn:HookScript("OnEnter", function(self)
        self.hover = true
        paint(self)
    end)
    btn:HookScript("OnLeave", function(self)
        self.hover = false
        paint(self)
    end)
    btn:SetScript("OnClick", function(self, ...)
        if not self.disabled and onClick then
            onClick(self, ...)
        end
    end)
    trackedAccents[#trackedAccents + 1] = function()
        paint(btn)
    end
    paint(btn)
    return btn
end

-- Crisp bundled flat icon button (works identically with or without EllesmereUI).
function W.GlyphButton(parent, iconPath, fallbackText, width, height, onClick, iconSize)
    local btn = CreateFrame("Button", nil, parent)
    btn.disabled, btn.hover = false, false
    btn:SetSize(width or 20, height or 20)

    local S = Theme.skin
    if S and S.Button then
        S.Button(btn)
        btn._skinned = true
    else
        btn.bg = makeSolid(btn, "BACKGROUND", Theme.bgRaised)
        btn.border = W.Border(btn, Theme.borderControl, "BORDER")
        btn.hoverTex = makeSolid(btn, "HIGHLIGHT", Theme.hoverWash)
    end

    local holder = raiseAbove(btn, 3)
    local tex = holder:CreateTexture(nil, "OVERLAY")
    tex:SetSize(iconSize or 11, iconSize or 11)
    tex:SetPoint("CENTER")
    tex:SetTexture(iconPath)
    tex:SetVertexColor(1, 1, 1, 0.72)
    btn.glyphTex = tex

    local function paint()
        tex:SetVertexColor(1, 1, 1, btn.hover and 1 or 0.72)
        if not btn._skinned and btn.bg and btn.border then
            btn.bg:SetColorTexture(unpack(btn.hover and Theme.bgHover or Theme.bgRaised))
            btn.border:SetColor(unpack(btn.hover and Theme.muted or Theme.borderControl))
        end
    end

    btn:HookScript("OnEnter", function(self)
        if not self.disabled then
            self.hover = true
            paint()
        end
    end)
    btn:HookScript("OnLeave", function(self)
        self.hover = false
        paint()
    end)
    btn:SetScript("OnClick", function(self, ...)
        if not self.disabled and onClick then
            onClick(self, ...)
        end
    end)
    function btn:SetDisabled(v)
        self.disabled = (v == true)
        self:SetAlpha(self.disabled and 0.4 or 1)
    end

    trackedAccents[#trackedAccents + 1] = paint
    paint()
    return btn
end

-- Checkbox (delegates to S.Checkbox when EllesmereUI is active) -------------

function W.Toggle(parent, label, get, set)
    local S = Theme.skin
    if S and S.Checkbox then
        local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
        cb:SetSize(22, 22)
        S.Checkbox(cb)
        local text = W.Text(cb, 12, Theme.text)
        text:SetPoint("LEFT", cb, "RIGHT", 4, 0)
        text:SetText(label)
        cb.label = text
        cb.disabled = false

        function cb:Update()
            self:SetChecked(get() == true)
        end
        function cb:SetDisabled(v)
            self.disabled = (v == true)
            self:SetAlpha(self.disabled and 0.45 or 1)
        end
        cb:SetScript("OnClick", function(self)
            if self.disabled then
                self:Update()
                return
            end
            set(self:GetChecked() == true)
            self:Update()
        end)
        cb:Update()
        return cb
    end

    local btn = CreateFrame("Button", nil, parent)
    btn:SetSize(260, 20)

    local box = CreateFrame("Frame", nil, btn)
    box:SetSize(14, 14)
    box:SetPoint("LEFT")
    makeSolid(box, "BACKGROUND", Theme.input)
    local border = W.Border(box, Theme.borderControl, "BORDER")
    local check = box:CreateTexture(nil, "OVERLAY")
    check:SetPoint("TOPLEFT", 3, -3)
    check:SetPoint("BOTTOMRIGHT", -3, 3)

    local text = W.Text(btn, 12, Theme.text)
    text:SetPoint("LEFT", box, "RIGHT", 8, 0)
    text:SetText(label)
    btn.label = text

    function btn:Update()
        check:SetColorTexture(Theme.accent[1], Theme.accent[2], Theme.accent[3], 1)
        check:SetShown(get() == true)
    end
    btn:SetScript("OnClick", function(self)
        if self.disabled then
            return
        end
        set(not (get() == true))
        self:Update()
    end)
    btn:SetScript("OnEnter", function(self)
        if not self.disabled then
            border:SetColor(Theme.accent)
        end
    end)
    btn:SetScript("OnLeave", function()
        border:SetColor(Theme.borderControl)
    end)
    function btn:SetDisabled(v)
        self.disabled = (v == true)
        self:SetAlpha(self.disabled and 0.45 or 1)
    end
    trackedAccents[#trackedAccents + 1] = function()
        btn:Update()
    end
    btn:Update()
    return btn
end

-- Input / search box --------------------------------------------------------

function W.InputBox(parent, width, height, placeholder, onChange, onEnter)
    local box = CreateFrame("EditBox", nil, parent)
    -- Daylight caches the current font height, which starts at zero on bare
    -- edit boxes. Keep login inputs unfocused even if a skin fails to load.
    box:SetAutoFocus(false)
    W.SetFont(box, 11)
    box:SetSize(width, height or 22)
    -- Daylight measures the inset when it draws the focus border.
    box:SetTextInsets(8, 6, 0, 0)
    local S = Theme.skin
    if S and S.EditBox then
        S.EditBox(box)
        -- The kit now reapplies the scaled font on every Daylight style change.
        if Theme.daylight then trackedFonts[box] = nil end
    else
        makeSolid(box, "BACKGROUND", Theme.input)
        box.border = W.Border(box, Theme.border, "BORDER")
    end
    box:SetTextColor(unpack(Theme.text))

    local hint = W.Text(box, 11, Theme.dim)
    hint:SetPoint("LEFT", 8, 0)
    hint:SetText(placeholder or "")
    box.hint = hint

    box:SetScript("OnTextChanged", function(self)
        local text = self:GetText() or ""
        hint:SetShown(text == "")
        if onChange then
            onChange(text)
        end
    end)
    box:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
    end)
    box:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
        if onEnter then
            onEnter(self:GetText() or "")
        end
    end)
    box:HookScript("OnEditFocusGained", function(self)
        if self._readOnly then
            self:ClearFocus()
            return
        end
        setBorderColor(self, Theme.accent)
    end)
    box:HookScript("OnEditFocusLost", function(self)
        setBorderColor(self, Theme.border)
    end)
    -- Template-less EditBoxes have no DisabledFontObject, so SetEnabled(false)
    -- hides their text in WoW. Use SetReadOnly instead to keep text readable.
    function box:SetReadOnly(readonly)
        self._readOnly = (readonly == true)
        self:EnableMouse(not self._readOnly)
        if self.EnableKeyboard then
            self:EnableKeyboard(not self._readOnly)
        end
        if self._readOnly then
            self:ClearFocus()
            self:SetTextColor(unpack(Theme.muted))
        else
            self:SetTextColor(unpack(Theme.text))
        end
    end
    return box
end

-- Scrollbar -----------------------------------------------------------------

function W.ScrollBar(parent, onScroll)
    local track = CreateFrame("Frame", nil, parent)
    track:SetWidth(SCROLL_TRACK_W)
    track:EnableMouse(true)

    local thumb = CreateFrame("Button", nil, track)
    thumb:SetWidth(SCROLL_TRACK_W)
    thumb:SetPoint("TOP")
    local tex = thumb:CreateTexture(nil, "ARTWORK")
    tex:SetPoint("TOP")
    tex:SetPoint("BOTTOM")
    tex:SetWidth(SCROLL_THUMB_W)

    local curOffset, curVisible, curTotal = 0, 1, 0
    local dragging, hover = false, false

    local function paint()
        if dragging then
            tex:SetColorTexture(Theme.accent[1], Theme.accent[2], Theme.accent[3], 0.9)
        elseif hover then
            tex:SetColorTexture(1, 1, 1, 0.55)
        else
            tex:SetColorTexture(1, 1, 1, 0.25)
        end
    end

    local function setFromCursor()
        local maxOffset = math.max(0, curTotal - curVisible)
        local trackH = track:GetHeight() or 0
        local thumbH = thumb:GetHeight() or 0
        local range = trackH - thumbH
        if maxOffset == 0 or range <= 0 or not GetCursorPosition then
            return
        end
        local top = track:GetTop()
        local scale = track:GetEffectiveScale() or 1
        if not top or scale == 0 then
            return
        end
        local _, cy = GetCursorPosition()
        local frac = math.max(0, math.min(1, (top - (cy / scale) - thumbH / 2) / range))
        local nextOffset = math.floor(frac * maxOffset + 0.5)
        if nextOffset ~= curOffset then
            curOffset = nextOffset
            onScroll(nextOffset)
        end
    end

    thumb:SetScript("OnEnter", function() hover = true; paint() end)
    thumb:SetScript("OnLeave", function() hover = false; paint() end)
    thumb:SetScript("OnMouseDown", function(_, b)
        if b == "LeftButton" then
            dragging = true
            paint()
            track:SetScript("OnUpdate", setFromCursor)
        end
    end)
    thumb:SetScript("OnMouseUp", function()
        dragging = false
        track:SetScript("OnUpdate", nil)
        paint()
    end)
    track:SetScript("OnMouseDown", function(_, b)
        if b == "LeftButton" then
            setFromCursor()
        end
    end)

    function track:Update(offset, visible, total)
        curOffset, curVisible, curTotal = offset or 0, visible or 1, total or 0
        if curTotal <= curVisible then
            self:Hide()
            return
        end
        self:Show()
        local trackH = self:GetHeight() or 0
        if trackH <= 0 then
            return
        end
        local thumbH = math.max(SCROLL_MIN_THUMB, math.floor(trackH * (curVisible / curTotal) + 0.5))
        local maxOffset = curTotal - curVisible
        local travel = math.max(0, trackH - thumbH)
        local y = math.floor((math.max(0, math.min(curOffset, maxOffset)) / maxOffset) * travel + 0.5)
        thumb:SetHeight(thumbH)
        thumb:ClearAllPoints()
        thumb:SetPoint("TOP", self, "TOP", 0, -y)
    end

    paint()
    track:Hide()
    return track
end

-- Window --------------------------------------------------------------------

local function makeCloseButton(bar, frame)
    local close = CreateFrame("Button", nil, bar)
    close:SetSize(22, 22)
    close:SetPoint("RIGHT", -2, 0)
    if bar.GetFrameLevel and close.SetFrameLevel then
        close:SetFrameLevel((bar:GetFrameLevel() or 0) + 1)
    end

    local S = Theme.skin
    if S and S.CloseButton then
        S.CloseButton(close)
    else
        local tex = close:CreateTexture(nil, "OVERLAY")
        tex:SetSize(11, 11)
        tex:SetPoint("CENTER")
        tex:SetTexture(W.ICONS.close)
        tex:SetVertexColor(1, 1, 1, 0.65)
        close:SetScript("OnEnter", function()
            tex:SetVertexColor(1, 1, 1, 1)
        end)
        close:SetScript("OnLeave", function()
            tex:SetVertexColor(1, 1, 1, 0.65)
        end)
    end
    close:SetScript("OnClick", function() frame:Hide() end)
    return close
end

function W.Window(globalName, width, height, title, onMove)
    local frame = CreateFrame("Frame", globalName, UIParent)
    frame:SetSize(width, height)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("DIALOG")
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:Hide()
    if type(UISpecialFrames) == "table" and globalName then
        UISpecialFrames[#UISpecialFrames + 1] = globalName
    end

    local S = Theme.skin
    if S and S.Shell then
        S.Shell(frame, { bottomBar = W.FOOTER_BAR_HEIGHT })
    else
        makeSolid(frame, "BACKGROUND", Theme.bg, -8)
        local topStrip = frame:CreateTexture(nil, "BACKGROUND", nil, -5)
        topStrip:SetColorTexture(unpack(Theme.barBg))
        topStrip:SetPoint("TOPLEFT")
        topStrip:SetPoint("TOPRIGHT")
        topStrip:SetHeight(W.TITLE_BAR_HEIGHT)

        local botStrip = frame:CreateTexture(nil, "BACKGROUND", nil, -5)
        botStrip:SetColorTexture(unpack(Theme.barBg))
        botStrip:SetPoint("BOTTOMLEFT")
        botStrip:SetPoint("BOTTOMRIGHT")
        botStrip:SetHeight(W.FOOTER_BAR_HEIGHT)

        frame.border = W.Border(frame, Theme.border, "OVERLAY", 6)
    end

    local bar = CreateFrame("Frame", nil, frame)
    bar:SetPoint("TOPLEFT")
    bar:SetPoint("TOPRIGHT")
    bar:SetHeight(W.TITLE_BAR_HEIGHT)
    -- Sit cleanly above EUI's AtlasBorder overlay (+6).
    if frame.GetFrameLevel and bar.SetFrameLevel then
        bar:SetFrameLevel((frame:GetFrameLevel() or 0) + 10)
    end
    bar:EnableMouse(true)
    bar:RegisterForDrag("LeftButton")
    bar:SetScript("OnDragStart", function() frame:StartMoving() end)
    bar:SetScript("OnDragStop", function()
        frame:StopMovingOrSizing()
        if onMove then
            local point, _, relPoint, x, y = frame:GetPoint()
            if point and x and y then
                onMove(point, relPoint or point, x, y)
            end
        end
    end)

    local topRule = W.Line(bar, Theme.hairline)
    topRule:SetPoint("BOTTOMLEFT")
    topRule:SetPoint("BOTTOMRIGHT")

    local botRule = W.Line(frame, Theme.hairline)
    botRule:SetPoint("BOTTOMLEFT", 0, W.FOOTER_BAR_HEIGHT)
    botRule:SetPoint("BOTTOMRIGHT", 0, W.FOOTER_BAR_HEIGHT)

    local logo = bar:CreateTexture(nil, "ARTWORK")
    logo:SetTexture(ns.ICON)
    logo:SetSize(16, 16)
    logo:SetPoint("LEFT", 8, 0)

    frame.title = W.Text(bar, 13)
    frame.title:SetPoint("LEFT", logo, "RIGHT", 6, 0)
    local function paintTitle()
        local suffix = title and (Theme.Hex(Theme.muted) .. "  ·  " .. title .. "|r") or ""
        frame.title:SetText(Theme.Hex(Theme.accent) .. ns.TITLE .. "|r" .. suffix)
    end
    paintTitle()
    trackedAccents[#trackedAccents + 1] = paintTitle

    frame.subtitle = W.Text(bar, 11, Theme.muted, "RIGHT")
    frame.subtitle:SetPoint("RIGHT", -28, 0)
    frame.close = makeCloseButton(bar, frame)
    frame.bar = bar
    return frame
end
