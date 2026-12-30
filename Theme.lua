local ADDON, ns = ...

-- Keep the standalone palette when neither UI is available. If both load,
-- Daylight owns the windows so that only one skin ever touches a control.
local Theme = {
    bg = { 0.067, 0.067, 0.067, 0.97 },
    barBg = { 0, 0, 0, 0.50 },
    bgRaised = { 0.085, 0.085, 0.085, 0.92 },
    bgHover = { 0.13, 0.13, 0.13, 0.96 },
    inset = { 0.04, 0.04, 0.04, 0.85 },
    input = { 0.02, 0.02, 0.02, 1 },
    border = { 0.20, 0.20, 0.20, 1 },
    borderControl = { 0.25, 0.25, 0.25, 1 },
    hairline = { 1, 1, 1, 0.08 },
    hoverWash = { 1, 1, 1, 0.06 },
    rowAlt = { 1, 1, 1, 0.025 },
    text = { 0.95, 0.95, 0.95, 1 },
    muted = { 1, 1, 1, 0.55 },
    dim = { 1, 1, 1, 0.35 },
    accent = { 0.94, 0.72, 0.27, 1 }, -- warm gold matching icon when standalone
    good = { 0.24, 0.86, 0.48, 1 },
    bad = { 0.95, 0.38, 0.36, 1 },
    font = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF",
    fontFlags = "",
    fontShadow = true,
    ellesmere = false,
    skin = nil,
}
ns.Theme = Theme

local listeners = {}
local skinRegistered = false

local function readColor(c)
    if type(c) ~= "table" then
        return nil
    end
    local r, g, b = c.r or c[1], c.g or c[2], c.b or c[3]
    if type(r) == "number" and type(g) == "number" and type(b) == "number" then
        return r, g, b
    end
end

local function notifyListeners()
    for i = 1, #listeners do
        pcall(listeners[i])
    end
end

-- DaylightUI --------------------------------------------------------------

-- Keep alpha explicit. Daylight's ink is RGB, but these widgets also pass
-- the colors to SetColorTexture and SetVertexColor as RGBA.
local function useColor(key, color)
    local r, g, b = readColor(color)
    if r then
        Theme[key] = { r, g, b, color[4] or 1 }
    end
end

local function syncFromDaylight(api)
    useColor("accent", { api.Accent() })
    local font = api.Font()
    if type(font) == "string" and font ~= "" then
        Theme.font = font
    end
    Theme.fontFlags = api.GetSetting("general", "textOutline") or ""
    Theme.fontShadow = api.GetSetting("general", "textShadow") ~= false

    local ink = api.Colors()
    useColor("text", ink.TEXT)
    useColor("muted", ink.LABEL)
    useColor("dim", ink.OFF)
    useColor("good", ink.GOOD)
    useColor("bad", ink.BAD)
    local colors = api.CardColors and api.CardColors()
    if colors then
        useColor("bg", colors.window)
        useColor("bgRaised", colors.card)
        useColor("bgHover", colors.controlHover)
        useColor("inset", colors.sidebar)
        useColor("input", colors.stage)
        useColor("border", colors.cardEdge)
        useColor("borderControl", colors.cardLit)
        useColor("hairline", colors.line)
    end
end

-- Keep custom window contents and item art. Hand individual controls to
-- the kit and drop Ellesmere's icon keys because Kit.Button expects a host.
local function onDaylightSkin(kit)
    local api = Theme.daylight
    local function shell(frame, opts)
        local look = { window = true, noBorder = opts and opts.noBorder }
        api.Skin(frame, look)
        frame:HookScript("OnSizeChanged", function() api.Skin(frame, look) end)
    end
    local function panel(frame, opts)
        if opts.inset or opts.shade then
            kit.Inset(frame)
        else
            kit.Panel(frame)
        end
    end
    Theme.skin = {
        Shell = shell,
        Panel = panel,
        Button = function(button) kit.Button(button) end,
        CloseButton = kit.Close,
        Checkbox = kit.Check,
        EditBox = kit.EditBox,
        Dropdown = kit.Dropdown,
    }
end

local function registerDaylight()
    if Theme.daylight then return true end
    local api = type(_G.DaylightUI) == "table" and _G.DaylightUI.API
    if not (type(api) == "table" and api.major == 1 and api.For and api.On and api.Skin
            and api.Accent and api.Font and api.GetSetting and api.Colors) then
        return false
    end
    Theme.daylight = api
    Theme.skin = nil
    Theme.ellesmere = false
    api.On("Login", Theme.Load, ADDON)
    api.On("StyleChanged", Theme.Load, ADDON)
    local me = api.For(ADDON)
    if me and me.RegisterSkin then
        me.RegisterSkin(ADDON, onDaylightSkin)
    end
    return true
end

-- EllesmereUI --------------------------------------------------------------

local function syncFromSkin(S)
    if type(S) ~= "table" then
        return
    end
    Theme.ellesmere = true
    if type(S.GetAccentColor) == "function" then
        local ok, r, g, b = pcall(S.GetAccentColor)
        if ok and type(r) == "number" then
            Theme.accent = { r, g, b, 1 }
        end
    end
    if type(S.GetPanelColor) == "function" then
        local ok, r, g, b, a = pcall(S.GetPanelColor)
        if ok and type(r) == "number" then
            Theme.bgRaised = { r, g, b, a or 0.92 }
        end
    end
    if type(S.GetFont) == "function" then
        local ok, path, flags = pcall(S.GetFont)
        if ok and type(path) == "string" and path ~= "" then
            Theme.font = path
            Theme.fontFlags = type(flags) == "string" and flags or ""
            Theme.fontShadow = (Theme.fontFlags == "")
        end
    end
end

local function syncFromCore()
    local eui = _G.EllesmereUI
    local loaded = C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("EllesmereUI")
    if not (loaded and type(eui) == "table") then
        return
    end
    Theme.ellesmere = true
    local r, g, b = readColor(eui.ELLESMERE_GREEN)
    if r then
        Theme.accent = { r, g, b, 1 }
    end
    if type(eui.GetFontPath) == "function" then
        local ok, path = pcall(eui.GetFontPath, "blizzardSkin")
        if ok and type(path) == "string" and path ~= "" then
            Theme.font = path
        end
    end
    if type(eui.GetFontOutlineFlag) == "function" then
        local ok, flags = pcall(eui.GetFontOutlineFlag, "blizzardSkin")
        if ok and type(flags) == "string" then
            Theme.fontFlags = flags
            Theme.fontShadow = (flags == "")
        end
    end
end

local function onSkinReady(S)
    if Theme.daylight then return end
    Theme.skin = S
    syncFromSkin(S)
    if type(S.OnLooksChanged) == "function" then
        S.OnLooksChanged(function()
            if Theme.daylight then return end
            syncFromSkin(S)
            notifyListeners()
        end)
    end
    notifyListeners()
end

function Theme.OnChange(fn)
    if type(fn) == "function" then
        listeners[#listeners + 1] = fn
    end
end

function Theme.RegisterSkin()
    if registerDaylight() or skinRegistered then
        return
    end
    local eui = _G.EllesmereUI
    if type(eui) == "table" and type(eui.RegisterSkin) == "function" then
        skinRegistered = true
        eui.RegisterSkin(ADDON, onSkinReady)
    end
end

function Theme.Load()
    Theme.RegisterSkin()
    if Theme.daylight then
        syncFromDaylight(Theme.daylight)
    elseif Theme.skin then
        syncFromSkin(Theme.skin)
    else
        syncFromCore()
    end
    notifyListeners()
end

Theme.RegisterSkin()

function Theme.Hex(color)
    local c = color or Theme.text
    return string.format("|cff%02x%02x%02x",
        math.floor((c[1] or 1) * 255 + 0.5),
        math.floor((c[2] or 1) * 255 + 0.5),
        math.floor((c[3] or 1) * 255 + 0.5))
end

local QUALITY_COLORS = {
    [0] = { 0.62, 0.62, 0.62, "ff9d9d9d" },
    [1] = { 1.00, 1.00, 1.00, "ffffffff" },
    [2] = { 0.12, 1.00, 0.00, "ff1eff00" },
    [3] = { 0.00, 0.44, 0.87, "ff0070dd" },
    [4] = { 0.64, 0.21, 0.93, "ffa335ee" },
    [5] = { 1.00, 0.50, 0.00, "ffff8000" },
}

function Theme.QualityHex(quality)
    local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality or 1]
    if c and c.hex then
        return c.hex
    end
    local fb = QUALITY_COLORS[quality or 1] or QUALITY_COLORS[1]
    return "|c" .. fb[4]
end

function Theme.QualityBorderColor(quality)
    if not quality or quality < 2 then
        return nil
    end
    local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
    if c and type(c.r) == "number" then
        return c.r, c.g, c.b
    end
    local fb = QUALITY_COLORS[quality]
    if fb then
        return fb[1], fb[2], fb[3]
    end
    return nil
end

local CLASS_HEX = {
    WARRIOR = "c69b6d",
    PALADIN = "f48cba",
    HUNTER = "aad372",
    ROGUE = "fff468",
    PRIEST = "ffffff",
    SHAMAN = "0070dd",
    MAGE = "3fc7eb",
    WARLOCK = "8788ee",
    DRUID = "ff7c0a",
}

function Theme.ClassColor(classToken)
    local cls = tostring(classToken or ""):upper()
    local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[cls]
    if c and c.r then
        return c.r, c.g, c.b
    end
    local hex = CLASS_HEX[cls] or "cccccc"
    local rgb = ns.HexToColor(hex)
    return rgb[1], rgb[2], rgb[3]
end

function Theme.ClassHex(classToken)
    local r, g, b = Theme.ClassColor(classToken)
    return Theme.Hex({ r, g, b })
end
