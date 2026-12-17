local ADDON, ns = ...

-- A single reusable award banner for the council's item bar.
local Celebration = {}
ns.CouncilCelebration = Celebration

local MEDIA = "Interface\\AddOns\\Dancouncil\\Media\\roulette\\"
local GOLD = { 1, 0.68, 0.19 }
local IVORY = { 1, 0.94, 0.76 }
local ICON_SPACE, END_SPACE = 46, 60
local DURATION, FADE, REVEAL, BURST = 1.65, 0.30, 0.19, 0.86
local SPARK_PAIRS, REACH, SPREAD = 12, 234, 12
local banner

local function light(frame, asset, color)
    local tex = frame:CreateTexture(nil, "ARTWORK")
    tex:SetTexture(MEDIA .. asset)
    tex:SetVertexColor(unpack(color))
    tex:SetBlendMode("ADD")
    return tex
end

local function createBanner(parent)
    local frame = CreateFrame("Frame", nil, parent)
    frame:EnableMouse(false)
    local bg = frame:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.10, 0.075, 0.045, 1)
    frame.glow = light(frame, "halo", GOLD)
    frame.glow:SetPoint("CENTER")
    frame.glow:SetSize(480, 38)
    local title = ns.W.Text(frame, 10, GOLD, "CENTER")
    title:SetPoint("TOP", 0, -3)
    title:SetText("AWARDED TO")
    frame.winner = ns.W.Text(frame, 16, IVORY, "CENTER")
    frame.winner:SetWidth(320)
    frame.sparks = {}
    for i = 1, SPARK_PAIRS do
        local color = GOLD
        if i % 3 == 0 then color = IVORY end
        frame.sparks[i] = { light(frame, "glint", color), light(frame, "glint", color) }
    end
    return frame
end

-- Deterministic mirrored arcs keep visual effects independent of loot RNG.
local function burst(frame, t)
    local distance = REACH * (1 - (1 - t)^3)
    for i, pair in ipairs(frame.sparks) do
        local x = distance * (0.46 + 0.54 * i / SPARK_PAIRS)
        local y = SPREAD * math.sin(i * 2.4) * math.sin(math.pi * t)
        local size = (10 + i % 4 * 3) * (1 - 0.65 * t)
        for side, spark in ipairs(pair) do
            spark:ClearAllPoints()
            spark:SetPoint("CENTER", frame, "CENTER", (side * 2 - 3) * x, y)
            spark:SetSize(size, size)
            spark:SetAlpha(1 - t * t)
        end
    end
end

function Celebration.Stop()
    if not banner then return end
    banner:SetScript("OnUpdate", nil)
    banner:Hide()
end

local function update(frame, elapsed)
    local previous = frame.elapsed
    local time = previous + elapsed
    frame.elapsed = time
    if time >= DURATION then return Celebration.Stop() end
    frame:SetAlpha(math.min(1, (DURATION - time) / FADE))
    if previous < BURST then
        burst(frame, math.min(1, time / BURST))
        frame.glow:SetAlpha(0.18 + 0.72 * math.max(0, 1 - time / BURST)^3)
    end
    if previous < REVEAL then
        local remaining = math.max(0, 1 - time / REVEAL)^2
        frame.winner:SetAlpha(1 - remaining)
        frame.winner:ClearAllPoints()
        frame.winner:SetPoint("CENTER", frame, "CENTER", 0, -6 - 5 * remaining)
    end
end

-- Play(parent item bar, winner display name) restarts even during fade-out.
function Celebration.Play(parent, winner)
    banner = banner or createBanner(parent)
    banner:SetParent(parent)
    banner:ClearAllPoints()
    banner:SetPoint("TOPLEFT", parent, "TOPLEFT", ICON_SPACE, -1)
    banner:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -END_SPACE, 1)
    banner.winner:SetText(winner)
    banner.elapsed = 0
    update(banner, 0)
    banner:SetScript("OnUpdate", update)
    banner:Show()
    return banner
end
