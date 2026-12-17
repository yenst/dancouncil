local ADDON, ns = ...

-- Live scenery behind the roulette table. The scene clock never drives the draw.
local Club = { WING = 186 }
ns.RouletteClub = Club

local MEDIA = "Interface\\AddOns\\Dancouncil\\Media\\roulette\\"
local GOLD, BLUE, VIOLET = { 1, .77, .35 }, { .24, .61, 1 }, { .81, .32, 1 }
local DANCE, BLUFFWATCHER, ORC_FEMALE = 69, 2141, 1312
-- Display IDs for Father Winter's Helper and Winter's Little Helper.
local WINTER_HELPER, LITTLE_HELPER = 15660, 15663
local HOLLY, CRIMSON = { .15, 1, .49 }, { 1, .13, .22 }
local SNOW_TOP, SNOW_HEIGHT, SNOW_WIDTH = 142, 300, 144
local FRAME_INTERVAL, PULSE, FINALE = 1 / 30, .32, 1.45
local FLAKES, SPARKS = 42, 12
local MIRROR_SPEED = 22
local BALL_SIZE, FLOOR_Y, BALL_Y = 88, -145, 181
local MIRROR_COLUMNS, MIRROR_FRAMES = 4, 16
local STAGE_X = ns.Roulette.TABLE_SIZE / 2 + Club.WING / 2
local TAU = math.pi * 2

local function sprite(parent, file, w, h, color, level)
    local tex = parent:CreateTexture(nil, "ARTWORK", nil, level or 0)
    tex:SetTexture(MEDIA .. file)
    tex:SetSize(w, h)
    if color then
        tex:SetBlendMode("ADD")
        tex:SetVertexColor(unpack(color))
    end
    return tex
end

local function move(tex, anchor, x, y)
    tex:SetPoint("CENTER", anchor, "CENTER", x, y)
end

-- Models can finish streaming after the initial SetDisplayInfo call.
local function dance(model)
    if model.HasAnimation and model:HasAnimation(DANCE) == false then return end
    model:SetFacing(model.clubFacing)
    model:SetAnimation(DANCE)
end

local function loadDancer(model)
    model:Show()
    model:SetDisplayInfo(model.clubDisplay)
    dance(model)
end

local function dancer(parent, side)
    local model = CreateFrame("PlayerModel", nil, parent)
    model:EnableMouse(false)
    model:SetSize(Club.WING + 40, 266)
    move(model, parent, side * STAGE_X, -18)
    model.clubFacing = -side * .42
    model:SetScript("OnModelLoaded", function(self) pcall(dance, self) end)
    -- Some client builds only expose the model-loaded script.
    pcall(model.SetScript, model, "OnAnimFinished", function(self)
        if self:IsShown() then pcall(dance, self) end
    end)
    model:Hide()
    return model
end

local function wing(scene, side)
    local x = side * STAGE_X
    local tone = side < 0 and BLUE or VIOLET
    local arch = sprite(scene, "alcove", 257, 567)
    move(arch, scene, x, 12)
    local cable = scene:CreateTexture(nil, "ARTWORK")
    cable:SetColorTexture(.74, .6, .39, .85)
    cable:SetSize(2, 55)
    move(cable, scene, x, 249)
    local floor = sprite(scene, "floor", 236, 114, tone, 1)
    move(floor, scene, x, FLOOR_Y - 36)
    local pool = sprite(scene, "halo", 218, 54, tone, 2)
    move(pool, scene, x, FLOOR_Y)
    local ball = sprite(scene, "mirror", BALL_SIZE, BALL_SIZE, nil, 4)
    move(ball, scene, x, BALL_Y)
    local glint = sprite(scene, "glint", 47, 47, GOLD, 5)
    move(glint, scene, x - 22, BALL_Y + 24)
    local wingData = {
        x = x, side = side, ball = ball, glint = glint, floor = floor, pool = pool,
        mist = sprite(scene, "halo", 290, 94, tone, 1),
        beam = sprite(scene, "spot", 160, 360, tone, 2),
        gold = sprite(scene, "spot", 142, 390, GOLD, 3), sparkles = {},
    }
    for i = 1, SPARKS do
        wingData.sparkles[i] = sprite(scene, "glint", 6 + i % 4, 6 + i % 4, GOLD, 5)
    end
    local ok, model = pcall(dancer, scene, side)
    if ok then wingData.model = model end
    return wingData
end

-- Swap only the scenery, preserving draw, slam and celebration clocks.
function Club.SetGnomeMode(scene, enabled)
    scene.gnomeMode = enabled
    for _, w in ipairs(scene.wings) do
        local tone = w.side < 0 and BLUE or VIOLET
        local display = w.side < 0 and BLUFFWATCHER or ORC_FEMALE
        if enabled then
            tone = w.side < 0 and HOLLY or CRIMSON
            display = w.side < 0 and WINTER_HELPER or LITTLE_HELPER
        end
        for _, light in ipairs({ w.floor, w.pool, w.mist, w.beam }) do
            light:SetVertexColor(unpack(tone))
        end
        for _, star in ipairs(w.sparkles) do
            if enabled then star:SetVertexColor(1, 1, 1) else star:SetVertexColor(unpack(GOLD)) end
        end
        if w.model then
            w.model.clubDisplay = display
            if not pcall(loadDancer, w.model) then w.model:Hide() end
        end
    end
end

local function sparkle(scene, w, time, phase, pulse)
    for i, star in ipairs(w.sparkles) do
        local a = phase + i * 2.4
        if scene.gnomeMode then
            local fall = (i * .618 + time * (.21 + i % 4 * .034)) % 1
            local x = w.x + SNOW_WIDTH * ((i * 7 % SPARKS + .5) / SPARKS - .5)
            move(star, scene, x + 12 * math.sin(a), SNOW_TOP - SNOW_HEIGHT * fall)
            star:SetAlpha(math.sin(math.pi * fall) * (.75 + .25 * pulse))
        else
            move(star, scene, w.x + 82 * math.sin(a), 43 + 166 * math.cos(a * .5 + i))
            star:SetAlpha((.5 + .5 * math.sin(3 * a))^4 * (.55 + .45 * pulse))
        end
    end
end

local function aim(beam, scene, x, angle, reach)
    beam:SetRotation(angle)
    move(beam, scene, x + reach * math.sin(angle), BALL_Y - reach * math.cos(angle))
end

local function lightWing(scene, w, time, pulse, finale)
    local phase = time * 1.9 + w.side
    local beat = (.5 + .5 * math.cos(time * TAU * 2))^3
    local index = math.floor(time * MIRROR_SPEED + w.side * MIRROR_COLUMNS) % MIRROR_FRAMES
    local u, v = index % MIRROR_COLUMNS, math.floor(index / MIRROR_COLUMNS)
    local cell = 1 / MIRROR_COLUMNS
    w.ball:SetTexCoord(u * cell, (u + 1) * cell, v * cell, (v + 1) * cell)
    move(w.mist, scene, w.x + 37 * math.sin(time * .65), FLOOR_Y + 32 + 11 * math.cos(phase))
    w.mist:SetAlpha(.27 + pulse * .32)
    w.glint:SetAlpha(.45 + .55 * beat)
    local step = math.floor(time * 4 + w.side) % 4
    local x, y = step % 2 / 2, math.floor(step / 2) / 2
    w.floor:SetTexCoord(x, x + .5, y, y + .5)
    w.floor:SetAlpha(.35 + .35 * beat + .3 * pulse)
    w.pool:SetAlpha(.45 + .35 * pulse + .2 * beat)
    aim(w.beam, scene, w.x, .27 * math.sin(phase), 180)
    aim(w.gold, scene, w.x, -w.side * (.21 + .61 * finale) + .1 * math.cos(phase), 195)
    w.gold:SetAlpha(.24 + .43 * finale + .33 * pulse)
    sparkle(scene, w, time, phase, pulse)
end

local function rain(scene, t)
    for i, foil in ipairs(scene.confetti) do
        local age = math.max(0, t - (i % 6) * .026)
        local side = i % 2 == 0 and 1 or -1
        local x = side * (106 + i * 67 % 277) + 35 * math.sin(age * 8 + i)
        local y = 273 - age * (310 + i * 47 % 200) - 194 * age * age
        move(foil, scene, x, y)
        foil:SetRotation(i + age * 11)
        foil:SetAlpha(math.min(1, (1 - t) * 4) * math.abs(math.sin(age * 15 + i)))
    end
end

local function update(scene, delta)
    scene.clock = scene.clock + delta
    if scene.clock < scene.nextFrame then return end
    scene.nextFrame = scene.clock + FRAME_INTERVAL
    local pulse = math.max(0, 1 - (scene.clock - scene.hit) / PULSE)
    local finale = math.min(1, math.max(0, (scene.clock - scene.drop) / scene.bounces))
    for _, w in ipairs(scene.wings) do lightWing(scene, w, scene.clock, pulse, finale) end
    if not scene.won then return end
    local t = math.min(1, (scene.clock - scene.won) / FINALE)
    rain(scene, t)
    if t < 1 then return end
    for _, foil in ipairs(scene.confetti) do foil:Hide() end
    scene.won = nil
end

function Club.Create(parent, center)
    local scene = CreateFrame("Frame", nil, parent)
    scene:SetSize(2 * STAGE_X + Club.WING, 570)
    scene:SetPoint("TOP", parent, "TOPLEFT", center, -7)
    scene:EnableMouse(false)
    scene.wings = { wing(scene, -1), wing(scene, 1) }
    scene.confetti = {}
    local overlay = CreateFrame("Frame", nil, scene)
    overlay:SetAllPoints()
    overlay:EnableMouse(false)
    overlay:SetFrameLevel((parent:GetFrameLevel() or 0) + 7)
    for i = 1, FLAKES do
        local foil = overlay:CreateTexture(nil, "OVERLAY")
        foil:SetSize(3, 8)
        foil:SetColorTexture(unpack(GOLD))
        foil:Hide()
        scene.confetti[i] = foil
    end
    return scene
end

function Club.Start(scene, layout, elapsed)
    scene.clock, scene.nextFrame, scene.hit, scene.won = elapsed, elapsed, -PULSE, nil
    scene.drop, scene.bounces = layout.drop, layout.duration - layout.drop
    for _, foil in ipairs(scene.confetti) do foil:Hide() end
    Club.SetGnomeMode(scene, ns.db.settings.gnomeMode)
    update(scene, 0)
    scene:SetScript("OnUpdate", update)
end

function Club.Slam(scene)
    scene.hit = scene.clock
end

function Club.Reveal(scene)
    scene.won = scene.clock
    scene.drop = scene.clock - scene.bounces
    for _, foil in ipairs(scene.confetti) do foil:Show() end
    rain(scene, 0)
end

function Club.Stop(scene)
    scene:SetScript("OnUpdate", nil)
    for _, foil in ipairs(scene.confetti) do foil:Hide() end
    for _, w in ipairs(scene.wings) do
        if w.model then w.model:Hide() end
    end
end
