local _, ns = ...

-- Reusable light and loot layers for one wheel. Effects sample the shared
-- timeline, never the loot RNG. The only post-spin animation is a finite burst.
local W, Theme = ns.W, ns.Theme
local Effects = {}
ns.RouletteEffects = Effects

local MEDIA = "Interface\\AddOns\\Dancouncil\\Media\\roulette\\"
local GOLD = { 1, 0.62, 0.16 }
local IVORY = { 1, 0.92, 0.62 }
local TRAIL_COUNT, TRAIL_STEP = 14, 0.007
local STAR_COUNT, STAR_SPACING = 24, 2.399963
local BURST_SECONDS, POP_SECONDS = 1.45, 0.44
local TILE_SIZE, WIN_SIZE = 38, 64
local HALO_SIZE, RAY_SIZE = 148, 166
local PULSE_SECONDS = 0.34
local TAU = 2 * math.pi

local function light(win, texture, color, level)
    local tex = win:CreateTexture(nil, "ARTWORK", nil, level)
    tex:SetTexture(MEDIA .. texture)
    tex:SetBlendMode("ADD")
    tex:SetVertexColor(unpack(color))
    tex:SetPoint("CENTER", win.track)
    tex:SetAlpha(0)
    return tex
end

local function move(tex, anchor, x, y, size, alpha)
    tex:ClearAllPoints()
    tex:SetPoint("CENTER", anchor, "CENTER", x, y)
    tex:SetSize(size, size)
    tex:SetAlpha(alpha)
end

function Effects.Create(win)
    local fx = {
        anchor = win.track,
        glow = light(win, "halo", GOLD, 4),
        rays = light(win, "rays", GOLD, 5),
        wave = light(win, "wave", IVORY, 6),
        spark = light(win, "glint", IVORY, 7),
        tile = W.IconTile(win, TILE_SIZE),
        trail = {}, stars = {},
    }
    fx.tile:SetPoint("CENTER", win.track)
    for i = 1, TRAIL_COUNT do
        fx.trail[i] = light(win, "halo", GOLD, 5)
    end
    for i = 1, STAR_COUNT do
        fx.stars[i] = light(win, "glint", IVORY, 7)
    end
    return fx
end

-- Clear a previous celebration even if the ML spins again before it finishes.
function Effects.Reset(fx, item)
    fx.tile.icon:SetTexture(W.ItemTexture(item.itemID, item.texture))
    fx.tile:SetQuality(item.quality)
    fx.tile:Hide()
    fx.wave:SetAlpha(0)
    fx.spark:SetAlpha(0)
    fx.hit = nil
    local r, g, b = Theme.QualityBorderColor(item.quality)
    if not r then r, g, b = unpack(GOLD) end
    fx.glow:SetVertexColor(r, g, b)
    for i, star in ipairs(fx.stars) do
        star:SetAlpha(0)
        if i % 2 == 0 then star:SetVertexColor(r, g, b) end
    end
end

-- Time samples keep the comet the same length across different frame rates.
local function paintTrail(fx, layout, elapsed)
    -- As the ball slows, dots overlap. Dim them before the track washes out.
    local intensity = 0.075 + 0.65 * math.max(0, 1 - elapsed / layout.drop)
    for i, dot in ipairs(fx.trail) do
        local time = math.max(0, elapsed - i * TRAIL_STEP)
        local _, angle, radius, height = ns.Roulette.Sample(layout, time)
        local fade = 1 - (i - 1) / TRAIL_COUNT
        local x = math.sin(angle) * radius
        local y = math.cos(angle) * radius + height
        move(dot, fx.anchor, x, y, 7 + 19 * fade, intensity * fade * fade)
    end
end

-- A small glint stays where the ball hit the divider while the ball moves on.
function Effects.Contact(fx, elapsed, angle, radius)
    fx.hit = elapsed
    move(fx.spark, fx.anchor, math.sin(angle) * radius, math.cos(angle) * radius, 34, 1)
end

function Effects.Spin(fx, layout, elapsed)
    paintTrail(fx, layout, elapsed)
    local charge = math.max(0, elapsed - layout.drop) / (layout.duration - layout.drop)
    local pulse = 0
    if fx.hit then pulse = math.max(0, 1 - (elapsed - fx.hit) / PULSE_SECONDS) end
    fx.spark:SetAlpha(pulse)
    fx.spark:SetRotation(pulse)
    fx.glow:SetSize(HALO_SIZE, HALO_SIZE)
    fx.glow:SetAlpha(0.18 + 0.58 * charge + 0.2 * pulse)
    fx.rays:SetSize(RAY_SIZE, RAY_SIZE)
    fx.rays:SetRotation(elapsed * 0.55)
    fx.rays:SetAlpha(0.32 * charge + 0.16 * pulse)
    if elapsed < layout.drop then return end
    local size = TILE_SIZE + 10 * charge + 5 * pulse
    fx.tile:SetSize(size, size)
    fx.tile:SetAlpha(math.min(1, (elapsed - layout.drop) * 5))
    fx.tile:Show()
end

-- Golden-angle spacing makes the burst repeatable without a visible grid.
local function scatter(fx, progress)
    for i, star in ipairs(fx.stars) do
        local t = math.min(1, progress * (1 + (i % 5) * 0.12))
        local angle = STAR_SPACING * i
        local radius = 30 + (82 + i % 6 * 9) * (1 - (1 - t)^3)
        local x = radius * math.sin(angle)
        local y = radius * math.cos(angle) - 36 * t * t
        star:SetRotation(angle + t * TAU)
        move(star, fx.anchor, x, y, 8 + i % 4 * 3, (1 - t) * (1 - t))
    end
end

local function celebrate(fx, elapsed)
    local t = math.min(1, elapsed / BURST_SECONDS)
    local pop = math.min(1, elapsed / POP_SECONDS)
    local size = WIN_SIZE + (1 - pop) * (26 * math.sin(pop * math.pi) - 16)
    fx.tile:SetSize(size, size)
    fx.glow:SetAlpha(1 - 0.55 * t)
    fx.rays:SetRotation(t * 0.9)
    fx.rays:SetAlpha(0.8 - 0.68 * t)
    local diameter = 82 + 238 * (1 - (1 - pop)^2)
    fx.wave:SetSize(diameter, diameter)
    fx.wave:SetAlpha(1 - pop)
    scatter(fx, t)
end

function Effects.Reveal(fx, win)
    for _, dot in ipairs(fx.trail) do dot:SetAlpha(0) end
    fx.spark:SetAlpha(0)
    fx.tile:SetAlpha(1)
    fx.tile:Show()
    if PlaySoundFile then PlaySoundFile(MEDIA .. "win.ogg", "SFX") end
    local elapsed = 0
    celebrate(fx, elapsed)
    win:SetScript("OnUpdate", function(self, delta)
        elapsed = elapsed + delta
        celebrate(fx, elapsed)
        if elapsed >= BURST_SECONDS then self:SetScript("OnUpdate", nil) end
    end)
end
