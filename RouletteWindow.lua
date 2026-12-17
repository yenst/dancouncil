local _, ns = ...

-- Stationary raceway, moving rotor and independent ball for the shared draw.
local W, Theme, Roulette = ns.W, ns.Theme, ns.Roulette
local Effects, Club = ns.RouletteEffects, ns.RouletteClub
local MEDIA = "Interface\\AddOns\\Dancouncil\\Media\\roulette"
local RouletteWindow = {}
ns.RouletteWindow = RouletteWindow

local WHEEL_WIDTH, HEIGHT = Roulette.TABLE_SIZE, 606
local TABLE_CENTER = Club.WING + WHEEL_WIDTH / 2
local PANEL_X = WHEEL_WIDTH + Club.WING * 2 + 12
local PANEL_TOP = 26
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
local GLOSS_SIZE = 240
local BALL_SIZE, SHADOW_SIZE = 16, 20
local RESULT_SECONDS = 9
local RUBY, BLACK, GREEN = { 0.78, 0.075, 0.14 }, { 0.14, 0.16, 0.19 }, { 0.06, 0.58, 0.41 }
local win, currentItem, currentSpin, layout

local function label(size, color, y)
    local text = W.Text(win.surface, size, color, "CENTER")
    local shadow = win.surface:CreateTexture(nil, "BACKGROUND", nil, -1)
    shadow:SetTexture(MEDIA .. "\\halo")
    shadow:SetVertexColor(0, 0, 0, .97)
    shadow:SetSize(WHEEL_WIDTH, 96)
    shadow:SetPoint("CENTER", text)
    text:SetWidth(WHEEL_WIDTH - 24)
    text:SetPoint("TOP", win, "TOPLEFT", TABLE_CENTER, -y)
    return text
end

local function sprite(name, size, layer, level)
    local texture = win.surface:CreateTexture(nil, layer, nil, level)
    texture:SetSize(size, size)
    if name then texture:SetTexture(MEDIA .. "\\" .. name) end
    return texture
end

-- Spectator reactions -------------------------------------------------------

local TRACK_TOP, SLAM_COOLDOWN, SLAM_DURATION = 132, 0.25, 0.22
local SLAM_GAP, SLAM_HEIGHT = 0.45, 5
local TABLE_COLOR = { 0.024, 0.098, 0.082, 1 }
local TICKET_SIZE = 22
local BRASS = { 0.93, 0.78, 0.52, 1 }
local SLAM_LABEL = "Slam table"
local HAND_SIZE, PALM_OFFSET, DEFAULT_RADIUS = 236, 50, 134
local TAG_WIDTH, TAG_HEIGHT, TAG_OFFSET = 120, 19, 93
local HALF_TABLE = WHEEL_WIDTH / 2
local ANGLE_STEP = math.rad(11)
local APPROACH, HOLD, RETREAT = 0.085, 0.11, 0.13
local HAND_LIFETIME = HOLD + RETREAT
local MAX_HANDS, RIPPLE_SIZE = 5, 152
local HIT_DURATION, HIT_SIZE, HIT_GAP = 0.18, 54, 0.10
local GROUP_WINDOW, GROUP_COUNT, HORN_COOLDOWN = 0.6, 3, 5
local lastSlam, knocks, lastSound, lastHit, lastHorn
local recentHits = {}

local function shiftTable(offset)
    win.track:SetPoint("TOP", win, "TOPLEFT", TABLE_CENTER, -TRACK_TOP + offset)
end

local function createHand()
    local layer = CreateFrame("Frame", nil, win.handClip)
    layer:SetAllPoints()
    layer:EnableMouse(false)
    layer.shadow = layer:CreateTexture(nil, "BACKGROUND")
    layer.shadow:SetVertexColor(0, 0, 0)
    layer.ripple = layer:CreateTexture(nil, "ARTWORK")
    layer.ripple:SetTexture(MEDIA .. "\\wave")
    layer.ripple:SetBlendMode("ADD")
    layer.ripple:SetVertexColor(unpack(BRASS))
    -- Continue the pinstripe fabric beyond the sprite for centre-table hits.
    layer.sleeve = layer:CreateTexture(nil, "ARTWORK", nil, 1)
    layer.sleeve:SetTexture(MEDIA .. "\\hand2")
    layer.sleeve:SetTexCoord(0, 1, 0.80, 0.98)
    -- Keep all three poses loaded so a fast tap can show the palm immediately.
    layer.poses = {}
    for pose = 0, 2 do
        local art = layer:CreateTexture(nil, "ARTWORK", nil, 2)
        art:SetTexture(MEDIA .. "\\hand" .. pose .. ".tga")
        art:Hide()
        layer.poses[pose] = art
    end
    layer.hit = layer:CreateTexture(nil, "OVERLAY", nil, 1)
    layer.hit:SetTexture(MEDIA .. "\\hitmarker")
    layer.hit:SetPoint("CENTER", layer.ripple)
    layer.badge = layer:CreateTexture(nil, "ARTWORK", nil, 3)
    layer.badge:SetColorTexture(0.035, 0.042, 0.04, 0.94)
    layer.tag = W.Text(layer, 12, BRASS, "CENTER")
    layer.tag:SetWidth(TAG_WIDTH - 8)
    layer.tag:SetPoint("CENTER", layer.badge)
    return layer
end

-- Reserve one slot for local feedback even during a raid-wide flurry.
local function freeHand(mine, sender)
    local first, last = 2, MAX_HANDS
    if mine then first, last = 1, 1 end
    for i = first, last do
        local hand = win.hands[i]
        if not hand then
            hand = createHand()
            win.hands[i] = hand
        end
        if mine or not hand.started or hand.sender == sender then return hand end
    end
end

local function resetSlam()
    shiftTable(0)
    for _, hand in pairs(win.hands) do
        hand.started, hand.held = nil, nil
        hand:Hide()
    end
    win.slam:Hide()
    lastSlam, knocks, lastSound = nil, {}, nil
    lastHit, lastHorn, recentHits = nil, nil, {}
end

local function impact(hand, now)
    hand.landed = true
    lastSlam = now
    Club.Slam(win.club)
    if not PlaySoundFile then return end
    if not lastSound or now - lastSound >= SLAM_GAP then
        lastSound = now
        PlaySoundFile(MEDIA .. "\\slam.ogg", "SFX")
    end
    if hand.mine or not lastHit or now - lastHit >= HIT_GAP then
        lastHit = now
        PlaySoundFile(MEDIA .. "\\hitmarker.ogg", "SFX")
    end
    -- Fast repeats by one player must never trigger the group horn.
    recentHits[hand.sender] = now
    local players = 0
    for sender, time in pairs(recentHits) do
        if now - time <= GROUP_WINDOW then
            players = players + 1
        else
            recentHits[sender] = nil
        end
    end
    if players < GROUP_COUNT then return end
    if lastHorn and now - lastHorn < HORN_COOLDOWN then return end
    lastHorn = now
    PlaySoundFile(MEDIA .. "\\airhorn.ogg", "SFX")
end

local function placeHand(tex, hand, x, y, size, angle)
    tex:SetPoint("CENTER", hand, "CENTER", x, y)
    tex:SetSize(size, size)
    tex:SetRotation(angle)
end

-- The sprite pivot is the cuff. The raised hand casts a wider, softer shadow.
local function poseHand(hand, reach, lift, pose)
    if hand.pose ~= pose then
        if hand.art then hand.art:Hide() end
        hand.art = hand.poses[pose]
        hand.art:Show()
        hand.shadow:SetTexture(MEDIA .. "\\hand" .. pose .. ".tga")
        hand.pose = pose
    end
    local radius = PALM_OFFSET + hand.travel * reach
    local x = hand.x + hand.dx * radius
    local y = hand.y + hand.dy * radius
    local angle = hand.angle + lift * 0.13
    local size = HAND_SIZE * (1 + lift * 0.16)
    local shadow = 3 + lift * 19
    -- The open palm is slightly left of the texture centre.
    x, y = x + 13 * math.cos(angle), y + 13 * math.sin(angle)
    local dx, dy = math.sin(angle), -math.cos(angle)
    local extension = size * 0.94
    placeHand(hand.art, hand, x, y, size, angle)
    placeHand(hand.sleeve, hand, x + dx * extension, y + dy * extension, size, angle)
    local cuff = TAG_OFFSET - PALM_OFFSET
    hand.badge:SetPoint("CENTER", hand, "CENTER",
        x + dx * cuff - 16 * math.cos(angle), y + dy * cuff - 16 * math.sin(angle))
    placeHand(hand.shadow, hand, x + shadow, y - shadow, size, angle)
    hand.shadow:SetAlpha(0.65 - lift * 0.42)
end

local function animateHand(hand, now)
    local age = now - hand.started
    if hand.held or age < hand.windup then
        local t = math.min(1, age / APPROACH)
        poseHand(hand, (1 - t)^2, 1 - t^4 * 0.6, t < 0.58 and 0 or 1)
        return
    end
    local contact = age - hand.windup
    if contact >= HAND_LIFETIME then
        hand.started = nil
        hand:Hide()
        return
    end
    if not hand.landed then impact(hand, now) end
    local flash = math.min(1, contact / HIT_DURATION)
    local diameter = HIT_SIZE * (1 - 0.4 * flash)
    hand.hit:SetSize(diameter, diameter)
    hand.hit:SetAlpha(1 - flash^2)
    local t = math.min(1, contact / SLAM_DURATION)
    local size = RIPPLE_SIZE * (1 - (1 - t)^3)
    hand.ripple:SetSize(1 + size, 1 + size)
    hand.ripple:SetAlpha((1 - t)^2)
    local out = math.max(0, (contact - HOLD) / RETREAT)
    local rebound = 0.09 * math.sin(t * math.pi * 3) * (1 - t)^2
    poseHand(hand, out^2, math.sqrt(out) + rebound, out > 0.16 and 1 or 2)
end

-- Shake the common anchor. Rotor and ball still sample the same draw clock.
local function animateSlam(now)
    for _, hand in pairs(win.hands) do
        if hand.started then animateHand(hand, now) end
    end
    if lastSlam then
        local age = now - lastSlam
        local t = math.min(1, age / SLAM_DURATION)
        shiftTable(SLAM_HEIGHT * math.sin(t * math.pi * 6) * (1 - t)^2)
        if t == 1 then lastSlam = nil end
    end
    if win.slam.disabled and now >= win.readyAt then
        win.slam:SetDisabled(false)
        win.slam:SetLabel(SLAM_LABEL)
    end
end

local function distanceToEdge(point, direction)
    if direction == 0 then return math.huge end
    if direction > 0 then return (HALF_TABLE - point) / direction end
    return (-HALF_TABLE - point) / direction
end

-- Keep the cuff inside the felt even for corner clicks. Search either side
-- of the sender's preferred angle in the same order on every client.
local function aimHand(hand, sender, x, y)
    local hash = ns.Djb2Step(ns.DJB2_INIT, sender)
    local seat = math.rad(90 * (hash % 4) + 26 + (hash % 389) / 10)
    hand.x = x or math.sin(seat) * DEFAULT_RADIUS
    hand.y = y or -math.cos(seat) * DEFAULT_RADIUS
    hand.tag:SetText(sender)
    local width = math.min(TAG_WIDTH, (hand.tag:GetStringWidth() or TAG_WIDTH) + 10)
    hand.badge:SetSize(width, TAG_HEIGHT)
    local shortest = math.huge
    for i = 0, math.ceil(math.pi / ANGLE_STEP) * 2 do
        local offset = math.ceil(i / 2) * ANGLE_STEP
        if i % 2 == 1 then offset = -offset end
        local angle = seat + offset
        local dx, dy = math.sin(angle), -math.cos(angle)
        local tx = hand.x + dx * TAG_OFFSET
        local ty = hand.y + dy * TAG_OFFSET
        local distance = math.min(distanceToEdge(hand.x, dx), distanceToEdge(hand.y, dy))
        if distance < shortest and math.abs(tx) + TAG_WIDTH / 2 + 5 <= HALF_TABLE
            and math.abs(ty) + TAG_HEIGHT / 2 + 5 <= HALF_TABLE then
            hand.angle, hand.dx, hand.dy = angle, dx, dy
            shortest = distance
            if distance <= HAND_SIZE * 1.4 then break end
        end
    end
    hand.travel = shortest + HAND_SIZE / 2
end

local function startHand(sender, x, y, held)
    if not win or not win:IsShown() or win.showingResult or currentSpin.revealed then return false end
    local now = GetTime()
    if knocks[sender] and now - knocks[sender] < SLAM_COOLDOWN then return false end
    local mine = ns.Sync.IsMe(sender)
    local hand = freeHand(mine, sender)
    if not hand then return false end
    if not held then knocks[sender] = now end
    aimHand(hand, sender, x, y)
    hand.sender, hand.held = sender, held
    hand.started, hand.landed, hand.mine = now, false, mine
    -- Only remote viewers need a lead-in. Local mouse-up is the contact frame.
    hand.windup = mine and 0 or APPROACH
    hand.hit:SetAlpha(0)
    hand.ripple:SetPoint("CENTER", hand, "CENTER", hand.x, hand.y)
    hand.ripple:SetAlpha(0)
    hand:Show()
    animateHand(hand, now)
    return true
end

function RouletteWindow.Slam(sender, x, y)
    return startHand(sender, x, y, false)
end

local function slamTable(x, y)
    local session = ns.Session.active
    if not session or session.spinning ~= currentSpin then return end
    if not RouletteWindow.Slam(ns.Sync.SelfName(), x, y) then return end
    win.readyAt = GetTime() + SLAM_COOLDOWN
    win.slam:SetLabel("Recovering")
    win.slam:SetDisabled(true)
    if not session.isMock then ns.Sync.BroadcastSlam(session.id, currentSpin.serial, x, y) end
end

local function cursorPoint(tableFrame)
    local x, y = GetCursorPosition()
    local cx, cy = tableFrame:GetCenter()
    local scale = tableFrame:GetEffectiveScale()
    local function offset(pixel, center)
        return math.max(-HALF_TABLE, math.min(HALF_TABLE, math.floor(pixel / scale - center + 0.5)))
    end
    return offset(x, cx), offset(y, cy)
end

local function pressTable(self, button)
    if button ~= "LeftButton" or win.showingResult then return end
    local x, y = cursorPoint(self)
    startHand(ns.Sync.SelfName(), x, y, true)
end

local function releaseTable(self, button)
    local hand = win.hands[1]
    if button ~= "LeftButton" or not hand.held then return end
    slamTable(cursorPoint(self))
end

local function buildTable()
    win.baize = sprite("baize", WHEEL_WIDTH, "BACKGROUND", 0)
    win.baize:SetPoint("CENTER", win.track)
    win.hands = {}
    win.handClip = CreateFrame("Frame", nil, win)
    win.handClip:SetSize(WHEEL_WIDTH, WHEEL_WIDTH)
    win.handClip:SetPoint("CENTER", win.track)
    win.handClip:SetFrameLevel((win:GetFrameLevel() or 0) + 5)
    win.handClip:SetClipsChildren(true)
    win.handClip:EnableMouse(true)
    win.handClip:SetScript("OnMouseDown", pressTable)
    win.handClip:SetScript("OnMouseUp", releaseTable)
    win.hands[1] = createHand()
    win.hands[1]:Hide()
    win.slam = W.Button(win, SLAM_LABEL, 120, 24, function() slamTable() end)
    win.slam:SetTint(BRASS)
    win.slam:SetPoint("TOP", win.panel, "BOTTOM", 0, -GUTTER)
    W.Tooltip(win.slam, function(tip)
        tip:SetText("Slam the table")
        tip:AddLine("Hold to raise your hand. Release to slam up to four times per second.", 1, 1, 1, true)
    end)
end

-- Ticket list ---------------------------------------------------------------

local function buildList()
    win.tickets = {}
    win.panel = CreateFrame("Frame", nil, win)
    win.panel:SetPoint("TOPLEFT", PANEL_X, -PANEL_TOP)
    local cloth = win.panel:CreateTexture(nil, "BACKGROUND")
    cloth:SetAllPoints()
    cloth:SetColorTexture(unpack(TABLE_COLOR))
    W.Border(win.panel, { .58, .44, .25, .85 })
    local line = W.Line(win.panel, { .84, .66, .38, .48 })
    line:SetPoint("TOPLEFT", GUTTER, -LIST_TOP + PANEL_TOP + 3)
    line:SetPoint("TOPRIGHT", -GUTTER, -LIST_TOP + PANEL_TOP + 3)
    win.listTitle = W.Text(win.panel, 12, BRASS)
    win.listTitle:SetPoint("TOPLEFT", GUTTER, -10)
    win.myTicket = W.Text(win.panel, 12, Theme.accent, "RIGHT")
    win.myTicket:SetPoint("TOPRIGHT", -GUTTER, -10)
    win.highlight = win.surface:CreateTexture(nil, "BACKGROUND", nil, 1)
    win.marker = win.surface:CreateTexture(nil, "ARTWORK")
    win.marker:SetColorTexture(unpack(BRASS))
    win.marker:SetWidth(2)
    win.marker:SetPoint("TOPLEFT", win.highlight)
    win.marker:SetPoint("BOTTOMLEFT", win.highlight)
end

local function makeTicket(i)
    local row = CreateFrame("Frame", nil, win.surface)
    local chip = row:CreateTexture(nil, "BACKGROUND")
    chip:SetSize(TICKET_SIZE, TICKET_SIZE)
    chip:SetPoint("LEFT", (NUMBER_WIDTH - TICKET_SIZE) / 2, 0)
    chip:SetTexture(MEDIA .. "\\chip")
    local rule = W.Line(row, { 0.84, 0.66, 0.38, 0.15 })
    rule:SetPoint("BOTTOMLEFT", NUMBER_WIDTH, 0)
    rule:SetPoint("BOTTOMRIGHT")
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
    local width = PANEL_X + COLUMN_WIDTH * columns
    win:SetWidth(width)
    win.panel:SetSize(COLUMN_WIDTH * columns, LIST_TOP - PANEL_TOP + rows * height + GUTTER)
    win:SetScale(math.min(1, UIParent:GetWidth() * .96 / width, UIParent:GetHeight() * .95 / HEIGHT))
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
        local x = PANEL_X + GUTTER + math.floor((i - 1) / rows) * COLUMN_WIDTH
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
    win.highlight:SetColorTexture(0.95, 0.78, 0.46, 0.12)
end

-- Wheel ---------------------------------------------------------------------

-- The transparent root only owns layout. The prize strip is the drag handle.
local function createStage()
    win = CreateFrame("Frame", "DancouncilRoulette", UIParent)
    win:Hide()
    win:SetSize(PANEL_X + COLUMN_WIDTH, HEIGHT)
    win:SetPoint("CENTER")
    win:SetFrameStrata("DIALOG")
    win:SetClampedToScreen(true)
    win:SetMovable(true)
    win:SetToplevel(true)
    if UISpecialFrames then table.insert(UISpecialFrames, "DancouncilRoulette") end
    win.club = Club.Create(win, TABLE_CENTER)
    local handle = CreateFrame("Frame", nil, win)
    handle:SetSize(WHEEL_WIDTH, 32)
    handle:SetPoint("TOP", win, "TOPLEFT", TABLE_CENTER, -17)
    handle:EnableMouse(true)
    handle:RegisterForDrag("LeftButton")
    handle:SetScript("OnDragStart", function() win:StartMoving() end)
    handle:SetScript("OnDragStop", function() win:StopMovingOrSizing() end)
    win.close = W.GlyphButton(win, W.ICONS.close, "X", 22, 22, function() win:Hide() end, 12)
    win.close:SetPoint("TOPRIGHT")
end

local function build()
    createStage()
    -- EllesmereUI's shell can fade every texture directly on the window on
    -- a skin refresh. Keep the table, rotor and lighting on an unskinned child.
    win.surface = CreateFrame("Frame", nil, win)
    win.surface:SetAllPoints(win)
    win.surface:SetFrameLevel((win:GetFrameLevel() or 0) + 3)
    win.surface:EnableMouse(false)
    win.pockets = {}
    buildList()
    win.prize = label(14, Theme.text, 33)
    win.track = sprite("track", TRACK_SIZE, "ARTWORK", 0)
    shiftTable(0)
    buildTable()
    win.wheel = sprite("hub", HUB_SIZE, "ARTWORK", 3)
    win.wheel:SetPoint("CENTER", win.track)
    -- The salon light stays fixed while enamel pockets rotate underneath.
    win.gloss = sprite("gloss", GLOSS_SIZE, "ARTWORK", 4)
    win.gloss:SetPoint("CENTER", win.track)
    win.gloss:SetBlendMode("ADD")
    win.shadow = sprite("shadow", SHADOW_SIZE, "OVERLAY", 2)
    win.ball = sprite("ball", BALL_SIZE, "OVERLAY", 3)
    win.surface.track = win.track
    win.fx = Effects.Create(win.surface)
    win.playerName = label(19, Theme.text, 540)
    win.status = W.Text(win.surface, 12, Theme.text, "CENTER")
    win.status:SetPoint("BOTTOM", win, "BOTTOMLEFT", TABLE_CENTER, 10)
    win.status:SetWidth(WHEEL_WIDTH - 160)
    win.award = W.Button(win, "Award to Winner", 158, 24, function()
        ns.MasterLoot.AwardSpin(currentItem, currentSpin)
    end)
    win.award:SetTint(BRASS)
    win.award:SetPoint("BOTTOM", win, "BOTTOMLEFT", TABLE_CENTER, 5)
    win:HookScript("OnHide", function(self)
        self:SetScript("OnUpdate", nil)
        Club.Stop(win.club)
        resetSlam()
    end)
end

local function makePocket()
    -- Keep class colors legible over red, black and the gold winning pocket.
    local number = W.Text(win.surface, POCKET_FONT_SIZE, Theme.text, "CENTER")
    W.SetFont(number, POCKET_FONT_SIZE, "OUTLINE")
    return {
        face = sprite(nil, SECTOR_SIZE, "ARTWORK", 1),
        edge = sprite("divider", SECTOR_SIZE, "ARTWORK", 2),
        number = number,
        label = W.Text(win.surface, RIM_FONT_SIZE, Theme.text, "CENTER"),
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
    resetSlam()
    win.showingResult = true
    paint(layout.duration)
    Effects.Reveal(win.fx, win)
    Club.Reveal(win.club)
    win.pockets[layout.target + 1].face:SetVertexColor(Theme.accent[1], Theme.accent[2], Theme.accent[3])
    win.highlight:SetColorTexture(0.93, 0.78, 0.52, 0.25)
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

function RouletteWindow.RefreshDancers()
    if win and win:IsShown() then
        Club.SetGnomeMode(win.club, ns.db.settings.gnomeMode)
    end
end

function RouletteWindow.Show(item, spin, elapsed)
    if not win then build() end
    currentItem, currentSpin = item, spin
    layout = Roulette.Layout(spin)
    resetSlam()
    win.slam:SetDisabled(false)
    win.slam:SetLabel(SLAM_LABEL)
    win.slam:Show()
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
        animateSlam(GetTime())
        paint(elapsed)
    end)
    win:Show()
    Club.Start(win.club, layout, elapsed)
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
