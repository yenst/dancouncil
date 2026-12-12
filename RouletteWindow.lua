local _, ns = ...

-- Stationary raceway, moving rotor and independent ball for the shared draw.
local W, Theme, Roulette = ns.W, ns.Theme, ns.Roulette
local Effects = ns.RouletteEffects
local MEDIA = "Interface\\AddOns\\Dancouncil\\Media\\roulette"
local RouletteWindow = {}
ns.RouletteWindow = RouletteWindow

local WHEEL_WIDTH, HEIGHT = 478, 606
local RIM_RADIUS, RIM_LABEL_WIDTH, RIM_FONT_SIZE = 196, 66, 12
local POINTER_RADIUS, POINTER_SIZE = 151, 22
local HALF_TURN = math.pi
local FALLBACK_WIDTH = 42
local FALLBACK_OFFSET = 23
local COLUMN_WIDTH, COLUMN_ROWS = 184, 20
local LIST_TOP, LIST_HEIGHT, MAX_ROW_HEIGHT = 61, 494, 24
local NUMBER_WIDTH, GUTTER = 28, 8
local TRACK_SIZE, HUB_SIZE, SECTOR_SIZE = 320, 144, 64
local SECTOR_RADIUS, NUMBER_RADIUS = 94, 79
local POCKET_FONT_SIZE = 10
local DENSE_POCKETS, OUTER_NUMBER_RADIUS = 32, 89
local RAIL_TICK_ANGLE = math.pi / 2
local BALL_SIZE, SHADOW_SIZE = 16, 20
local RESULT_SECONDS = 9
local RUBY, BLACK, GREEN = { 0.88, 0.09, 0.19 }, { 0.22, 0.22, 0.29 }, { 0.06, 0.58, 0.41 }
local win, currentItem, currentSpin, layout

local function label(size, color, y)
    local text = W.Text(win, size, color, "CENTER")
    text:SetWidth(WHEEL_WIDTH - 24)
    text:SetPoint("TOP", win, "TOPLEFT", WHEEL_WIDTH / 2, -y)
    return text
end

local function sprite(name, size, layer, level)
    local texture = win:CreateTexture(nil, layer, nil, level)
    texture:SetSize(size, size)
    if name then texture:SetTexture(MEDIA .. "\\" .. name) end
    return texture
end

-- Ticket list ---------------------------------------------------------------

local function buildList()
    win.tickets = {}
    local rule = win:CreateTexture(nil, "ARTWORK")
    rule:SetColorTexture(unpack(Theme.hairline))
    rule:SetWidth(W.PixelSize(win))
    rule:SetPoint("TOPLEFT", WHEEL_WIDTH, -W.TITLE_BAR_HEIGHT)
    rule:SetPoint("BOTTOMLEFT", WHEEL_WIDTH, W.FOOTER_BAR_HEIGHT)
    win.listTitle = W.Text(win, 12, Theme.muted)
    win.listTitle:SetPoint("TOPLEFT", WHEEL_WIDTH + GUTTER * 2, -39)
    win.myTicket = W.Text(win, 12, Theme.accent, "RIGHT")
    win.myTicket:SetPoint("TOPRIGHT", -GUTTER * 2, -39)
    win.highlight = win:CreateTexture(nil, "BACKGROUND", nil, 1)
    win.highlight:SetColorTexture(unpack(Theme.hoverWash))
end

local function makeTicket(i)
    local row = CreateFrame("Frame", nil, win)
    row.number = W.Text(row, 11, Theme.muted, "CENTER")
    row.number:SetWidth(NUMBER_WIDTH)
    row.number:SetPoint("LEFT")
    row.number:SetText(tostring(i))
    row.name = W.Text(row, 12, Theme.text)
    row.name:SetPoint("LEFT", NUMBER_WIDTH, 0)
    row.name:SetPoint("RIGHT", -GUTTER, 0)
    row:EnableMouse(true)
    W.Tooltip(row, function(tip)
        tip:SetText(string.format("Ticket %d   ·   %s", i, row.owner), Theme.ClassColor(row.class))
    end)
    return row
end

-- The wire order is the wheel order, including players absent from the local roster.
local function prepareTickets(names)
    local columns = math.ceil(#names / COLUMN_ROWS)
    local rows = math.ceil(#names / columns)
    local height = math.min(MAX_ROW_HEIGHT, math.floor(LIST_HEIGHT / rows))
    local me = ns.Sync.SelfName()
    local labels = Roulette.RimNames(names)
    win:SetWidth(WHEEL_WIDTH + COLUMN_WIDTH * columns)
    win.listTitle:SetText(string.format("Tickets (%d)", #names))
    win.myTicket:SetText("")
    for i, name in ipairs(names) do
        local row = win.tickets[i] or makeTicket(i)
        win.tickets[i] = row
        row.owner = name
        row.shortName = labels[i]
        row.mine = name == me
        row:ClearAllPoints()
        row:SetSize(COLUMN_WIDTH - GUTTER * 2, height)
        local x = WHEEL_WIDTH + GUTTER + math.floor((i - 1) / rows) * COLUMN_WIDTH
        row:SetPoint("TOPLEFT", x, -LIST_TOP - ((i - 1) % rows) * height)
        local member = ns.Session.active.roster[name]
        row.class = ns.MasterLoot.ClassForName(name) or (member and member.class)
        row.hex = Theme.ClassHex(row.class)
        row.name:SetText(row.hex .. name .. "|r")
        row.number:SetTextColor(Theme.ClassColor(row.class))
        if row.mine then
            win.myTicket:SetText("|cff5cfff1You|r  " .. row.hex .. "#" .. i .. "|r")
        end
        row:Show()
    end
    for i = #names + 1, #win.tickets do win.tickets[i]:Hide() end
    win.highlight:SetColorTexture(unpack(Theme.hoverWash))
end

-- Wheel ---------------------------------------------------------------------

local function build()
    win = W.Window("DancouncilRoulette", WHEEL_WIDTH + COLUMN_WIDTH, HEIGHT, "Casino Royale")
    win:ClearAllPoints()
    win:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
    win.pockets = {}
    buildList()
    win.prize = label(13, Theme.text, 38)
    win.track = sprite("track", TRACK_SIZE, "ARTWORK", 0)
    win.track:SetPoint("TOP", win, "TOPLEFT", WHEEL_WIDTH / 2, -132)
    win.wheel = sprite("hub", HUB_SIZE, "ARTWORK", 3)
    win.wheel:SetPoint("CENTER", win.track)
    win.shadow = sprite("shadow", SHADOW_SIZE, "OVERLAY", 2)
    win.ball = sprite("ball", BALL_SIZE, "OVERLAY", 3)
    win.fx = Effects.Create(win)
    win.playerName = label(18, Theme.text, 534)
    win.status = W.Text(win, 12, Theme.muted, "CENTER")
    win.status:SetPoint("BOTTOM", 0, 10)
    win.award = W.Button(win, "Award to Winner", 158, 24, function()
        ns.MasterLoot.AwardSpin(currentItem, currentSpin)
    end)
    win.award:SetTint(Theme.accent)
    win.award:SetPoint("BOTTOM", 0, 5)
    win:HookScript("OnHide", function(self) self:SetScript("OnUpdate", nil) end)
end

local function makePocket()
    -- Keep class colors legible over red, black and the gold winning pocket.
    local number = W.Text(win, POCKET_FONT_SIZE, Theme.text, "CENTER")
    W.SetFont(number, POCKET_FONT_SIZE, "OUTLINE")
    return {
        face = sprite(nil, SECTOR_SIZE, "ARTWORK", 1),
        edge = sprite("divider", SECTOR_SIZE, "ARTWORK", 2),
        number = number,
        label = W.Text(win, RIM_FONT_SIZE, Theme.text, "CENTER"),
        pointer = sprite("pointer", POINTER_SIZE, "OVERLAY", 1),
    }
end

local function bindPocket(pocket, i)
    local ticket = (i - 1) % layout.count + 1
    local row = win.tickets[ticket]
    local color = BLACK
    if i % 2 == 1 then color = RUBY end
    if i == layout.pockets and i % 2 == 1 then color = GREEN end
    pocket.face:SetTexture(MEDIA .. "\\p" .. layout.pockets)
    pocket.face:SetVertexColor(unpack(color))
    -- Stagger adjacent two-digit numbers on a full raid wheel.
    pocket.numberRadius = NUMBER_RADIUS
    if layout.pockets >= DENSE_POCKETS and i % 2 == 0 then
        pocket.numberRadius = OUTER_NUMBER_RADIUS
    end
    pocket.number:SetText(ticket)
    pocket.number:SetTextColor(Theme.ClassColor(row.class))
    pocket.labelRadius = RIM_RADIUS
    pocket.label:SetWidth(RIM_LABEL_WIDTH)
    if not pocket.label.SetRotation then
        pocket.label:SetWidth(FALLBACK_WIDTH)
        if i % 2 == 0 then
            pocket.labelRadius = RIM_RADIUS + FALLBACK_OFFSET
        else
            pocket.labelRadius = RIM_RADIUS - FALLBACK_OFFSET
        end
    end
    pocket.label:SetText(row.shortName)
    pocket.label:SetTextColor(Theme.ClassColor(row.class))
    pocket.mine = row.mine
    pocket.pointer:SetShown(row.mine)
end

local function preparePockets()
    for i = 1, math.max(#win.pockets, layout.pockets) do
        local pocket = win.pockets[i] or makePocket()
        win.pockets[i] = pocket
        local visible = i <= layout.pockets
        pocket.face:SetShown(visible)
        pocket.edge:SetShown(visible)
        pocket.number:SetShown(visible)
        pocket.label:SetShown(visible)
        if visible then
            bindPocket(pocket, i)
        else
            pocket.pointer:Hide()
        end
    end
end

local function place(region, angle, radius, offset, rotate)
    region:ClearAllPoints()
    region:SetPoint("CENTER", win.track, "CENTER", math.sin(angle) * radius, math.cos(angle) * radius + offset)
    if rotate then region:SetRotation(-angle) end
end

local function rotateWheel(angle)
    win.wheel:SetRotation(-angle)
    for i = 1, layout.pockets do
        local pocket = win.pockets[i]
        local a = angle + (i - 1) * layout.step
        place(pocket.face, a, SECTOR_RADIUS, 0, true)
        place(pocket.edge, a + layout.step / 2, SECTOR_RADIUS, 0, true)
        place(pocket.number, a, pocket.numberRadius, 0, false)
        place(pocket.label, a, pocket.labelRadius, 0, false)
        -- Flip labels at twelve and six so neither side reads upside down.
        if pocket.label.SetRotation then pocket.label:SetRotation(HALF_TURN / 2 - a % HALF_TURN) end
        if pocket.mine then
            place(pocket.pointer, a, POINTER_RADIUS, 0, true)
        end
    end
end

-- Subtle rail clicks slow with the ball. Play individual contacts so muted
-- SFX, a late arrival or closing the popup never leaves a soundtrack running.
local function playContact(elapsed, ball, radius, impact)
    local rail = math.floor(ball / RAIL_TICK_ANGLE)
    if win.impact and impact > win.impact and elapsed < layout.duration then
        Effects.Contact(win.fx, elapsed, ball, radius)
        if PlaySoundFile then
            PlaySoundFile(MEDIA .. "\\note" .. impact .. ".ogg", "SFX")
            PlaySoundFile(MEDIA .. "\\clack.ogg", "SFX")
        end
    elseif PlaySoundFile and win.rail and impact == 0 and rail ~= win.rail then
        PlaySoundFile(MEDIA .. "\\tick.ogg", "SFX")
    end
    win.rail, win.impact = rail, impact
end

local function paint(elapsed)
    local wheel, ball, radius, height, ticket, impact = Roulette.Sample(layout, elapsed)
    rotateWheel(wheel)
    place(win.shadow, ball, radius, -2, false)
    place(win.ball, ball, radius, height, false)
    local size = BALL_SIZE + height * 0.35
    win.ball:SetSize(size, size)
    if ticket ~= win.ticket then
        win.highlight:ClearAllPoints()
        win.highlight:SetAllPoints(win.tickets[ticket])
        win.playerName:SetText(currentSpin.names[ticket])
        win.status:SetText(string.format("Ticket %s%d|r   ·   %d raiders", win.tickets[ticket].hex, ticket, layout.count))
        win.ticket = ticket
    end
    playContact(elapsed, ball, radius, impact)
    Effects.Spin(win.fx, layout, elapsed)
end

local function reveal(spin)
    win.showingResult = true
    paint(layout.duration)
    Effects.Reveal(win.fx, win)
    win.pockets[layout.target + 1].face:SetVertexColor(Theme.accent[1], Theme.accent[2], Theme.accent[3])
    win.highlight:SetColorTexture(Theme.accent[1], Theme.accent[2], Theme.accent[3], 0.18)
    local hex = win.tickets[spin.ticket].hex
    win.playerName:SetText(hex .. "#" .. spin.ticket .. "|r   " .. Theme.Hex(Theme.accent) .. spin.winner .. "|r")
    if spin.winner == ns.Sync.SelfName() then
        win.status:SetText(Theme.Hex(Theme.accent) .. "You won!|r   ·   " .. currentItem.name)
    else
        win.status:SetText(string.format("Winner   ·   Ticket %s%d|r of %d", hex, spin.ticket, layout.count))
    end
    if ns.MasterLoot.CanAwardSpin(currentItem, spin) then
        win.status:Hide()
        win.award:Show()
        return
    end
    C_Timer.After(RESULT_SECONDS, function()
        if currentSpin == spin then win:Hide() end
    end)
end

function RouletteWindow.Show(item, spin, elapsed)
    if not win then build() end
    currentItem, currentSpin = item, spin
    layout = Roulette.Layout(spin)
    win.showingResult = false
    Effects.Reset(win.fx, item)
    prepareTickets(spin.names)
    preparePockets()
    win.award:Hide()
    win.status:Show()
    win.ticket, win.impact, win.rail = nil, nil, nil
    win.prize:SetText(Theme.QualityHex(item.quality) .. item.name .. "|r")
    paint(elapsed)
    win:SetScript("OnUpdate", function(_, delta)
        elapsed = math.min(layout.duration, elapsed + delta)
        paint(elapsed)
    end)
    win:Show()
end

ns.OnRefresh(function()
    if not win or not win:IsShown() then return end
    local s = ns.Session.active
    if not s or s.items[currentItem.idx] ~= currentItem or currentItem.awardedTo or currentItem.spin ~= currentSpin then
        win:Hide()
    elseif currentSpin.revealed and not win.showingResult then
        reveal(currentSpin)
    end
end)
