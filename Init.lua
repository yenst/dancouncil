local ADDON, ns = ...

-- Shared addon namespace, pub/sub refresh, chat output, hashing, and
-- WoW Forever name & item helpers. Free of UI dependencies.
ns.name = ADDON
ns.TITLE = "Dancouncil"
ns.VERSION = "1.0.10"
ns.ICON = "Interface\\AddOns\\Dancouncil\\Media\\icon"

local listeners = {}

-- UI modules subscribe here; core and sync call ns.Refresh() on state changes.
function ns.OnRefresh(fn)
    if type(fn) == "function" then
        listeners[#listeners + 1] = fn
    end
end

function ns.Refresh()
    for i = 1, #listeners do
        pcall(listeners[i])
    end
end

-- Chat & logging ------------------------------------------------------------

function ns.Print(msg)
    if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
        DEFAULT_CHAT_FRAME:AddMessage("|T" .. ns.ICON .. ":14:14|t |cfff0b946" .. ns.TITLE .. "|r " .. tostring(msg))
    end
end

function ns.DebugLog(msg)
    local s = ns.db and ns.db.settings
    if s and s.debugLog then
        ns.Print("|cff8c949f[debug]|r " .. tostring(msg))
    end
end

-- Time & string helpers -----------------------------------------------------

function ns.Now()
    if GetServerTime then
        return GetServerTime()
    end
    return os.time and os.time() or 0
end

function ns.Trim(text)
    if type(text) ~= "string" then
        return ""
    end
    return (text:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- Strips wire delimiters so text travels safely inside structured lines.
function ns.CleanField(text, maxLen)
    local s = tostring(text or ""):gsub("[\r\n]", " "):gsub("[:;=,|]", " ")
    s = ns.Trim(s)
    if maxLen and #s > maxLen then
        s = s:sub(1, maxLen)
    end
    return s
end

-- Deterministic DJB2 hash (matching Marketplace/Sync.lua).
ns.DJB2_INIT = 5381

function ns.Djb2Step(h, text)
    local s = tostring(text or "")
    for i = 1, #s do
        h = (h * 33 + s:byte(i)) % 4294967296
    end
    return h
end

function ns.Djb2(text)
    return string.format("%08x", ns.Djb2Step(ns.DJB2_INIT, text))
end

function ns.SortedKeys(tbl)
    local keys = {}
    for k in pairs(tbl or {}) do
        keys[#keys + 1] = k
    end
    table.sort(keys, function(a, b)
        return tostring(a) < tostring(b)
    end)
    return keys
end

function ns.DeepCopy(value)
    if type(value) ~= "table" then
        return value
    end
    local copy = {}
    for k, v in pairs(value) do
        copy[ns.DeepCopy(k)] = ns.DeepCopy(v)
    end
    return copy
end

-- Color helpers -------------------------------------------------------------

function ns.ColorToHex(c)
    if type(c) == "string" then
        local clean = c:gsub("^#", "")
        if #clean == 6 and clean:match("^%x+$") then
            return clean:lower()
        end
        return "cccccc"
    end
    if type(c) ~= "table" then
        return "cccccc"
    end
    local r = math.max(0, math.min(255, math.floor((c[1] or 0.8) * 255 + 0.5)))
    local g = math.max(0, math.min(255, math.floor((c[2] or 0.8) * 255 + 0.5)))
    local b = math.max(0, math.min(255, math.floor((c[3] or 0.8) * 255 + 0.5)))
    return string.format("%02x%02x%02x", r, g, b)
end

function ns.HexToColor(hex)
    local s = tostring(hex or ""):gsub("^#", "")
    if #s ~= 6 or not s:match("^%x+$") then
        return { 0.8, 0.8, 0.8 }
    end
    return {
        tonumber(s:sub(1, 2), 16) / 255,
        tonumber(s:sub(3, 4), 16) / 255,
        tonumber(s:sub(5, 6), 16) / 255,
    }
end

-- WoW Forever name & item helpers -------------------------------------------

-- Maps unit GUID -> full Forever "First Last" name learned from the guild
-- roster or addon messages. On WoW Forever, UnitName(unit) returns only the
-- first name (and optional realm as 2nd return), NOT a surname.
local guidToFullName = {}

function ns.RegisterUnitGUID(guid, fullName)
    if type(guid) == "string" and guid ~= "" then
        local clean = ns.ShortName(fullName)
        if clean ~= "" then
            guidToFullName[guid] = clean
        end
    end
end

function ns.NameForGUID(guid)
    if type(guid) == "string" and guid ~= "" then
        return guidToFullName[guid]
    end
    return nil
end

-- Strips any trailing -Realm suffix while preserving Forever's "First Last"
-- two-part character names.
function ns.ShortName(name)
    if type(name) ~= "string" then
        return ""
    end
    return ns.Trim((name:gsub("%-[^%-]*$", "")))
end

-- UnitClass returns a localized label first. Class colors use the second value.
function ns.UnitClassToken(unit)
    if not UnitClass then return end
    local _, token = UnitClass(unit)
    return token
end

-- Resolves a unit's full Forever name: prefers guild-roster GUID mapping
-- (which always carries "First Last"), then saved self name for "player",
-- then UnitName(unit) stripped of any realm suffix.
function ns.UnitFullName(unit)
    if UnitGUID then
        local guid = UnitGUID(unit)
        local known = ns.NameForGUID(guid)
        if known then
            return known
        end
        if unit == "player" and ns.db and ns.db.selfNames and guid and ns.db.selfNames[guid] then
            return ns.db.selfNames[guid]
        end
    end
    if not UnitName then
        return ""
    end
    local first = UnitName(unit)
    if not first or first == "" then
        return ""
    end
    return ns.ShortName(first)
end

function ns.ItemIDFromLink(item)
    if type(item) == "number" then
        return item
    end
    if type(item) ~= "string" then
        return nil
    end
    local id = item:match("item:(%d+)")
    if id then
        return tonumber(id)
    end
    return tonumber(item)
end

function ns.ItemNameFromLink(link)
    if type(link) ~= "string" then
        return "Unknown Item"
    end
    return link:match("%[(.-)%]") or link
end

-- A remote drop may arrive as "item:ID" before the client's cache is ready.
-- Recheck on use, keeping any full link (including its variant) intact.
function ns.ResolveItemLink(item)
    if item.link and item.link:find("|Hitem:", 1, true) then return item.link end
    local lookup = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if lookup and item.itemID and item.itemID > 0 then
        local _, link = lookup(item.itemID)
        if link then return link end
    end
    return item.link
end

-- /dc add accepts one item. Keep the complete chat link since a lookup by
-- ID alone can return a different variant. Returns itemID, optional link.
function ns.ParseManualItem(text)
    local arg = ns.Trim(text)
    local id = tonumber(arg:match("^(%d+)$") or arg:match("^item:(%d+)$"))
    if id and id > 0 then return id end

    local link = arg:gsub("^|c%x%x%x%x%x%x%x%x", ""):gsub("^|cn%w+:", ""):gsub("|r$", "")
    id = tonumber(link:match("^|Hitem:(%d+)[^|]*|h%[[^|]+%]|h$"))
    if id and id > 0 then return id, arg end
    return nil
end
