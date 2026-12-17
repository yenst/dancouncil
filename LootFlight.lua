local ADDON, ns = ...

-- Personal award feedback, independent of council visibility and the selected tab.
-- An award can require a manual trade, so this never claims receipt of an item.
local W, Theme = ns.W, ns.Theme
local MEDIA = "Interface\\AddOns\\Dancouncil\\Media\\roulette\\"
local GOLD = { 1, 0.72, 0.23, 1 }
local REVEAL, FLIGHT, LANDING = 1.05, 0.76, 0.42
local ICON, BAG, INSET = 62, 36, 54
local POP_TIME, NAME_WIDTH = 0.28, 420
local TITLE_OFFSET, NAME_OFFSET = 52, -55
local TRAIL, DELAY = 11, 0.018
local START_Y, ARC = 0.65, 0.19
local pending, seen = {}, setmetatable({}, { __mode = "k" })
local frame

-- Geometry in UIParent units -------------------------------------------------

local function bagCenter()
    local button = MainMenuBarBackpackButton
    if not button or not button:IsVisible() then return end
    local x, y = button:GetCenter()
    if not x or not y then return end
    local scale = button:GetEffectiveScale() / UIParent:GetEffectiveScale()
    x, y = x * scale, y * scale
    if x > 0 and y > 0 and x < UIParent:GetWidth() and y < UIParent:GetHeight() then
        return x, y
    end
end

local function position(region, x, y, size, alpha)
    region:ClearAllPoints()
    region:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x, y)
    region:SetSize(size, size)
    region:SetAlpha(alpha)
end

local function path(t)
    local p = t * t
    local x = frame.x + (frame.destX - frame.x) * p
    local y = frame.y + (frame.destY - frame.y) * p + frame.arc * 4 * p * (1 - p)
    return x, y
end

local function light(asset)
    local tex = frame:CreateTexture(nil, "ARTWORK")
    tex:SetTexture(MEDIA .. asset)
    tex:SetBlendMode("ADD")
    return tex
end

local function create()
    frame = CreateFrame("Frame", nil, UIParent)
    ns.LootFlight = frame
    frame:SetAllPoints(UIParent)
    frame:SetFrameStrata("TOOLTIP")
    frame:EnableMouse(false)
    frame.bag = frame:CreateTexture(nil, "BACKGROUND")
    frame.bag:SetTexture("Interface\\Icons\\INV_Misc_Bag_08")
    frame.halo = light("halo")
    frame.wave = light("wave")
    frame.trail = {}
    for i = 1, TRAIL do frame.trail[i] = light("glint") end
    frame.tile = W.IconTile(frame, ICON)
    frame.title = W.Text(frame, 13, GOLD, "CENTER")
    frame.title:SetText("AWARDED TO YOU")
    frame.name = W.Text(frame, 16, Theme.text, "CENTER")
    frame.name:SetWidth(NAME_WIDTH)
end

-- Timeline ------------------------------------------------------------------

local function animate(elapsed)
    local t = math.max(0, math.min(1, (elapsed - REVEAL) / FLIGHT))
    local hit = math.max(0, (elapsed - REVEAL - FLIGHT) / LANDING)
    local x, y = path(t)
    local pop = math.min(1, elapsed / POP_TIME)
    local size = ICON * (1 + 1.7 * (pop - 1)^3 + 1.1 * (pop - 1)^2 - 0.88 * t * t)
    position(frame.tile, x, y, size, math.min(1, pop * 4, (1 - t) * 8))
    position(frame.halo, x, y, ICON * (3 - t), (1 - hit) * (0.8 - t * 0.35))
    position(frame.wave, frame.destX, frame.destY, BAG * (1 + hit * 3), math.sin(math.pi * hit))
    frame.bag:SetAlpha(math.min(1, t * 3) * (1 - hit))
    local alpha = math.min(1, pop * 3, math.max(0, 1 - t * 5))
    frame.title:SetAlpha(alpha)
    frame.name:SetAlpha(alpha)
    for i, spark in ipairs(frame.trail) do
        local u = (elapsed - REVEAL - i * DELAY) / FLIGHT
        if u > 0 and u < 1 then
            local sx, sy = path(u)
            position(spark, sx, sy, 30 - i * 2, 1 - i / (TRAIL + 1))
        else
            spark:SetAlpha(0)
        end
    end
end

local function startNext()
    local item = table.remove(pending, 1)
    if not item then
        frame:SetScript("OnUpdate", nil)
        frame:Hide()
        return
    end
    local width, height = UIParent:GetWidth(), UIParent:GetHeight()
    frame.x, frame.y = width / 2, height * START_Y
    -- Some custom interfaces hide or restrict the Blizzard bag button.
    local ok, x, y = pcall(bagCenter)
    local fallback = not ok or not x
    if fallback then x, y = width - INSET, INSET end
    frame.destX, frame.destY = x, y
    -- Curve down instead when a relocated bag is near the top edge.
    frame.arc = height * ARC
    if y > frame.y then frame.arc = -frame.arc end
    frame.bag:SetShown(fallback)
    position(frame.bag, x, y, BAG, 0)
    frame.tile.icon:SetTexture(W.ItemTexture(item.itemID, item.texture))
    frame.tile:SetQuality(item.quality)
    frame.title:SetPoint("CENTER", frame, "CENTER", 0, frame.y - height / 2 + TITLE_OFFSET)
    frame.name:SetPoint("CENTER", frame, "CENTER", 0, frame.y - height / 2 + NAME_OFFSET)
    frame.name:SetText(Theme.QualityHex(item.quality) .. (item.name or "Loot") .. "|r")
    local r, g, b = Theme.QualityBorderColor(item.quality)
    if not r then r, g, b = unpack(GOLD) end
    frame.halo:SetVertexColor(r, g, b)
    frame.wave:SetVertexColor(unpack(GOLD))
    frame.elapsed = 0
    animate(0)
    frame:Show()
end

local function update(self, delta)
    self.elapsed = self.elapsed + delta
    if self.elapsed >= REVEAL + FLIGHT + LANDING then return startNext() end
    animate(self.elapsed)
end

-- Item identity distinguishes duplicate drops while ignoring repeated packets.
ns.OnRefresh(function()
    local session = ns.Session.active
    if not session then return end
    for _, item in ipairs(session.items) do
        if not seen[item] and item.awardedTo and ns.Sync.IsMe(item.awardedTo)
            and item.awardReason ~= "Disenchant" and item.awardReason ~= "Bank" then
            seen[item] = true
            pending[#pending + 1] = item
        end
    end
    if #pending == 0 then return end
    if not frame then create() end
    if frame:GetScript("OnUpdate") then return end
    startNext()
    frame:SetScript("OnUpdate", update)
end)
