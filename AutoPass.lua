local _, ns = ...

-- WoW Forever class armor/weapon auto-pass rules and equip-location slot map.
-- Pure Lua (no UI dependencies).
local AutoPass = {}
ns.AutoPass = AutoPass

local CLASS_WEAPON = 2
local CLASS_ARMOR = 4

-- Forever armor subclasses: 1=Cloth, 2=Leather, 3=Mail, 4=Plate, 6=Shield,
-- 7=Libram, 8=Idol, 9=Totem. (0=Misc like rings/necks/trinkets/cloaks: never pass.)
local ARMOR_ALLOWED = {
    [1] = { WARRIOR = true, PALADIN = true, HUNTER = true, ROGUE = true, PRIEST = true, SHAMAN = true, MAGE = true, WARLOCK = true, DRUID = true },
    [2] = { WARRIOR = true, PALADIN = true, HUNTER = true, ROGUE = true, SHAMAN = true, DRUID = true },
    [3] = { WARRIOR = true, PALADIN = true, HUNTER = true, SHAMAN = true },
    [4] = { WARRIOR = true, PALADIN = true },
    [6] = { WARRIOR = true, PALADIN = true, SHAMAN = true },
    [7] = { PALADIN = true },
    [8] = { DRUID = true },
    [9] = { SHAMAN = true },
}

-- Forever weapon subclasses:
-- 0=1H Axe, 1=2H Axe, 2=Bow, 3=Gun, 4=1H Mace, 5=2H Mace, 6=Polearm,
-- 7=1H Sword, 8=2H Sword, 10=Staff, 13=Fist, 15=Dagger, 16=Thrown, 18=Crossbow, 19=Wand
local WEAPON_ALLOWED = {
    [0] = { WARRIOR = true, PALADIN = true, HUNTER = true, SHAMAN = true },
    [1] = { WARRIOR = true, PALADIN = true, HUNTER = true, SHAMAN = true },
    [2] = { WARRIOR = true, HUNTER = true, ROGUE = true },
    [3] = { WARRIOR = true, HUNTER = true, ROGUE = true },
    [4] = { WARRIOR = true, PALADIN = true, ROGUE = true, PRIEST = true, SHAMAN = true, DRUID = true },
    [5] = { WARRIOR = true, PALADIN = true, SHAMAN = true, DRUID = true },
    [6] = { WARRIOR = true, PALADIN = true, HUNTER = true },
    [7] = { WARRIOR = true, PALADIN = true, HUNTER = true, ROGUE = true, MAGE = true, WARLOCK = true },
    [8] = { WARRIOR = true, PALADIN = true, HUNTER = true },
    [10] = { WARRIOR = true, HUNTER = true, PRIEST = true, SHAMAN = true, MAGE = true, WARLOCK = true, DRUID = true },
    [13] = { WARRIOR = true, HUNTER = true, ROGUE = true, SHAMAN = true, DRUID = true },
    [15] = { WARRIOR = true, HUNTER = true, ROGUE = true, PRIEST = true, SHAMAN = true, MAGE = true, WARLOCK = true, DRUID = true },
    [16] = { WARRIOR = true, HUNTER = true, ROGUE = true },
    [18] = { WARRIOR = true, HUNTER = true, ROGUE = true },
    [19] = { PRIEST = true, MAGE = true, WARLOCK = true },
}

-- Maps equipLoc strings to WoW inventory slot indices for reading equipped gear.
AutoPass.EQUIP_SLOTS = {
    INVTYPE_HEAD = { 1 },
    INVTYPE_NECK = { 2 },
    INVTYPE_SHOULDER = { 3 },
    INVTYPE_BODY = { 4 },
    INVTYPE_CHEST = { 5 },
    INVTYPE_ROBE = { 5 },
    INVTYPE_WAIST = { 6 },
    INVTYPE_LEGS = { 7 },
    INVTYPE_FEET = { 8 },
    INVTYPE_WRIST = { 9 },
    INVTYPE_HAND = { 10 },
    INVTYPE_FINGER = { 11, 12 },
    INVTYPE_TRINKET = { 13, 14 },
    INVTYPE_CLOAK = { 15 },
    INVTYPE_WEAPON = { 16, 17 },
    INVTYPE_SHIELD = { 17 },
    INVTYPE_2HWEAPON = { 16 },
    INVTYPE_WEAPONMAINHAND = { 16 },
    INVTYPE_WEAPONOFFHAND = { 17 },
    INVTYPE_HOLDABLE = { 17 },
    INVTYPE_RANGED = { 18 },
    INVTYPE_RANGEDRIGHT = { 18 },
    INVTYPE_THROWN = { 18 },
    INVTYPE_RELIC = { 18 },
}

-- Returns true if the player's class cannot equip this armor/weapon type.
function AutoPass.ShouldPass(item, playerClass, enabled)
    if enabled == false or not item or not playerClass then
        return false
    end
    local cls = tostring(playerClass):upper()
    if item.equipLoc == "INVTYPE_CLOAK" then
        return false
    end
    if item.typeID == CLASS_ARMOR then
        local allowed = ARMOR_ALLOWED[item.subTypeID]
        if allowed then
            return not allowed[cls]
        end
    elseif item.typeID == CLASS_WEAPON then
        local allowed = WEAPON_ALLOWED[item.subTypeID]
        if allowed then
            return not allowed[cls]
        end
    end
    return false
end
