local _, ns = ...

local GearQuest = {}
ns.GearQuest = GearQuest

local FONT_MAIN = "Fonts\\ARIALN.TTF"
local WHITE_TEX = "Interface\\Buttons\\WHITE8X8"

local mainFrame = nil
local minimapBtn = nil
local charQuickBtn = nil
local toastFrame = nil
local slotButtons = {}
local listRows = {}

local selectedSlotID = 16 -- Varsayilan: Ana Silah
local sourceFilter = "all" -- "all", "dungeon", "ah", "hunts"
local minLvlFilter = 1
local maxLvlFilter = 60
local filterInitialized = false
local itemRefreshQueued = false

-- 16 Ekipman Slotu (C ekrani duzeni)
local SLOT_DEFS = {
    { slotID = 1,  side = "L", row = 1, name = "Kafa",      equipLocs = { INVTYPE_HEAD = true },      emptyTex = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Head" },
    { slotID = 2,  side = "L", row = 2, name = "Boyun",     equipLocs = { INVTYPE_NECK = true },      emptyTex = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Neck" },
    { slotID = 3,  side = "L", row = 3, name = "Omuz",      equipLocs = { INVTYPE_SHOULDER = true },  emptyTex = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Shoulder" },
    { slotID = 15, side = "L", row = 4, name = "Pelerin",   equipLocs = { INVTYPE_CLOAK = true },     emptyTex = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Chest" },
    { slotID = 5,  side = "L", row = 5, name = "Gogus",     equipLocs = { INVTYPE_CHEST = true, INVTYPE_ROBE = true }, emptyTex = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Chest" },
    { slotID = 9,  side = "L", row = 6, name = "Bilek",     equipLocs = { INVTYPE_WRIST = true },     emptyTex = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Wrists" },
    { slotID = 10, side = "L", row = 7, name = "Eldiven",   equipLocs = { INVTYPE_HAND = true },      emptyTex = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Hands" },
    { slotID = 16, side = "L", row = 8, name = "Ana Silah", equipLocs = { INVTYPE_WEAPON = true, INVTYPE_2HWEAPON = true, INVTYPE_WEAPONMAINHAND = true, INVTYPE_RANGED = true, INVTYPE_RANGEDRIGHT = true }, emptyTex = "Interface\\PaperDoll\\UI-PaperDoll-Slot-MainHand" },

    { slotID = 6,  side = "R", row = 1, name = "Kemer",     equipLocs = { INVTYPE_WAIST = true },     emptyTex = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Waist" },
    { slotID = 7,  side = "R", row = 2, name = "Pantolon",  equipLocs = { INVTYPE_LEGS = true },      emptyTex = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Legs" },
    { slotID = 8,  side = "R", row = 3, name = "Bot",       equipLocs = { INVTYPE_FEET = true },      emptyTex = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Feet" },
    { slotID = 11, side = "R", row = 4, name = "Yuzuk 1",   equipLocs = { INVTYPE_FINGER = true },    emptyTex = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Finger" },
    { slotID = 12, side = "R", row = 5, name = "Yuzuk 2",   equipLocs = { INVTYPE_FINGER = true },    emptyTex = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Finger" },
    { slotID = 13, side = "R", row = 6, name = "Trinket 1", equipLocs = { INVTYPE_TRINKET = true },   emptyTex = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Trinket" },
    { slotID = 14, side = "R", row = 7, name = "Trinket 2", equipLocs = { INVTYPE_TRINKET = true },   emptyTex = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Trinket" },
    { slotID = 17, side = "R", row = 8, name = "Ikincil",   equipLocs = { INVTYPE_WEAPON = true, INVTYPE_WEAPONOFFHAND = true, INVTYPE_SHIELD = true, INVTYPE_HOLDABLE = true }, emptyTex = "Interface\\PaperDoll\\UI-PaperDoll-Slot-SecondaryHand" },
}

local SLOT_BY_ID = {}
local EQUIP_LOC_TO_SLOTS = {}
for i = 1, #SLOT_DEFS do
    local d = SLOT_DEFS[i]
    SLOT_BY_ID[d.slotID] = d
    for loc in pairs(d.equipLocs) do
        EQUIP_LOC_TO_SLOTS[loc] = EQUIP_LOC_TO_SLOTS[loc] or {}
        table.insert(EQUIP_LOC_TO_SLOTS[loc], d.slotID)
    end
end

-- 1-60 WoW Forever / Classic Onemli Zindan Boss Droplari Kataloğu
-- { itemID, reqLv, sourceText }
local DUNGEON_DROPS = {
    -- Ragefire Chasm (13-18)
    { 14148, 13, "RFC - Oggleflint" },
    { 14149, 13, "RFC - Taragaman" },
    { 14145, 13, "RFC - Taragaman" },
    { 14151, 14, "RFC - Jergosh" },
    { 14147, 14, "RFC - Jergosh" },
    -- Deadmines (17-24)
    { 5191,  19, "Deadmines - VanCleef" },
    { 10399, 19, "Deadmines - VanCleef" },
    { 5200,  18, "Deadmines - VanCleef" },
    { 7230,  18, "Deadmines - Mr. Smite" },
    { 5192,  18, "Deadmines - Mr. Smite" },
    { 5196,  18, "Deadmines - Mr. Smite" },
    { 5193,  17, "Deadmines - Rhahk'Zor" },
    { 872,   17, "Deadmines - Sneed" },
    { 5194,  17, "Deadmines - Gilnid" },
    { 5201,  18, "Deadmines - Cookie" },
    -- Wailing Caverns (17-24)
    { 6473,  18, "Wailing Caverns - Anacondra" },
    { 6472,  18, "Wailing Caverns - Cobrahn" },
    { 6465,  19, "Wailing Caverns - Pythas" },
    { 6448,  19, "Wailing Caverns - Serpentis" },
    { 6627,  20, "Wailing Caverns - Mutanus" },
    { 6461,  19, "Wailing Caverns - Verdan" },
    -- Shadowfang Keep (22-28)
    { 6320,  22, "SFK - Springvale" },
    { 6318,  22, "SFK - Odo" },
    { 6324,  24, "SFK - Arugal" },
    { 6220,  24, "SFK - Arugal" },
    { 6341,  23, "SFK - Baron Silverlaine" },
    { 6226,  23, "SFK - Razorclaw" },
    -- Blackfathom Deeps (24-30)
    { 6907,  24, "BFD - Ghamoo-ra" },
    { 6908,  25, "BFD - Lady Sarevess" },
    { 6905,  25, "BFD - Gelihast" },
    { 6906,  26, "BFD - Aku'mai" },
    { 6910,  26, "BFD - Aku'mai" },
    -- Gnomeregan (28-35)
    { 9445,  29, "Gnomeregan - Electrocutioner" },
    { 9446,  29, "Gnomeregan - Electrocutioner" },
    { 9449,  30, "Gnomeregan - Crowd Pummeler" },
    { 9454,  31, "Gnomeregan - Thermaplugg" },
    { 9452,  31, "Gnomeregan - Thermaplugg" },
    -- Razorfen Kraul (29-36)
    { 6681,  30, "RFK - Charlga" },
    { 6685,  30, "RFK - Charlga" },
    { 6686,  29, "RFK - Overlord Ramtusk" },
    { 6688,  29, "RFK - Agathelos" },
    -- Scarlet Monastery (32-42)
    { 7719,  37, "SM Armory - Herod" },
    { 7718,  37, "SM Armory - Herod" },
    { 7717,  37, "SM Armory - Herod" },
    { 10330, 37, "SM Armory - Herod" },
    { 7713,  34, "SM Library - Arcanist Doan" },
    { 7714,  34, "SM Library - Arcanist Doan" },
    { 7711,  34, "SM Library - Arcanist Doan" },
    { 7726,  39, "SM Cathedral - Mograine" },
    { 7724,  39, "SM Cathedral - Mograine" },
    { 7723,  39, "SM Cathedral - Mograine" },
    { 7720,  39, "SM Cathedral - Whitemane" },
    { 7721,  39, "SM Cathedral - Whitemane" },
    { 7722,  39, "SM Cathedral - Whitemane" },
    -- Razorfen Downs (37-43)
    { 10761, 38, "RFD - Tuten'kash" },
    { 10762, 39, "RFD - Mordresh" },
    { 10764, 40, "RFD - Amnennar" },
    { 10765, 40, "RFD - Amnennar" },
    { 10763, 40, "RFD - Amnennar" },
    -- Uldaman (40-47)
    { 9416,  42, "Uldaman - Grimlok" },
    { 9415,  42, "Uldaman - Grimlok" },
    { 9413,  44, "Uldaman - Archaedas" },
    { 9418,  44, "Uldaman - Archaedas" },
    { 9406,  41, "Uldaman - Ironaya" },
    -- Zul'Farrak (44-50)
    { 9473,  45, "Zul'Farrak - Witch Doctor" },
    { 9474,  45, "Zul'Farrak - Witch Doctor" },
    { 9479,  46, "Zul'Farrak - Chief Ukorz" },
    { 9477,  46, "Zul'Farrak - Chief Ukorz" },
    { 9476,  46, "Zul'Farrak - Gahz'rilla" },
    -- Maraudon (46-52)
    { 17713, 49, "Maraudon - Princess" },
    { 17710, 49, "Maraudon - Princess" },
    { 17714, 49, "Maraudon - Princess" },
    { 17715, 49, "Maraudon - Princess" },
    { 17705, 45, "Maraudon - Gorev (Thrash Blade)" },
    { 17738, 48, "Maraudon - Landslide" },
    -- Sunken Temple (50-55)
    { 10847, 51, "Sunken Temple - Eranikus" },
    { 10846, 51, "Sunken Temple - Eranikus" },
    { 10845, 51, "Sunken Temple - Eranikus" },
    { 10842, 50, "Sunken Temple - Jammal'an" },
    { 10843, 50, "Sunken Temple - Jammal'an" },
    -- Blackrock Depths (52-60)
    { 11815, 53, "BRD - General Angerforge" },
    { 11684, 55, "BRD - Emperor Thaurissan" },
    { 11812, 55, "BRD - Emperor Thaurissan" },
    { 11810, 55, "BRD - Emperor Thaurissan" },
    { 11726, 52, "BRD - Arena (Gorosh)" },
    { 11675, 54, "BRD - Ambassador Flamelash" },
    -- LBRS / UBRS / Stratholme / Scholomance / Dire Maul (55-60)
    { 12940, 58, "UBRS - Rend Blackhand" },
    { 12939, 58, "UBRS - Rend Blackhand" },
    { 12927, 55, "UBRS - Pyroguard Emberseer" },
    { 12590, 58, "UBRS - Rend Blackhand" },
    { 13143, 58, "UBRS - General Drakkisath" },
    { 13168, 58, "UBRS - General Drakkisath" },
    { 13965, 58, "Scholomance - Darkmaster Gandling" },
    { 13952, 57, "Scholomance - Jandice Barov" },
    { 13346, 58, "Stratholme - Baron Rivendare" },
    { 13397, 58, "Stratholme - Baron Rivendare" },
    { 13340, 58, "Stratholme - Baron Rivendare" },
    { 18523, 58, "Dire Maul - Gordok Tribute" },
    { 18521, 58, "Dire Maul - Gordok Tribute" },
    { 18495, 57, "Dire Maul - King Gordok" },
}

-- Sinif giyilebilirlik kurallari
local CLASS_RULES = {
    WARRIOR     = { defRole = "tank", armorHigh = { [4] = true, [6] = true }, armorLow = { [3] = true, [4] = true, [6] = true }, weapons = { [0]=true,[1]=true,[4]=true,[5]=true,[6]=true,[7]=true,[8]=true,[10]=true,[13]=true,[15]=true } },
    PALADIN     = { defRole = "tank", armorHigh = { [4] = true, [6] = true }, armorLow = { [3] = true, [4] = true, [6] = true }, weapons = { [0]=true,[1]=true,[4]=true,[5]=true,[6]=true,[7]=true,[8]=true } },
    DEATHKNIGHT = { defRole = "tank", armorHigh = { [4] = true },             armorLow = { [4] = true },                         weapons = { [0]=true,[1]=true,[4]=true,[5]=true,[6]=true,[7]=true,[8]=true } },
    HUNTER      = { defRole = "dps",  armorHigh = { [3] = true },             armorLow = { [2] = true, [3] = true },             weapons = { [0]=true,[1]=true,[2]=true,[3]=true,[6]=true,[7]=true,[8]=true,[10]=true,[13]=true,[15]=true,[18]=true } },
    SHAMAN      = { defRole = "heal", armorHigh = { [3] = true, [6] = true }, armorLow = { [2] = true, [3] = true, [6] = true }, weapons = { [0]=true,[1]=true,[4]=true,[5]=true,[10]=true,[13]=true,[15]=true } },
    EVOKER      = { defRole = "heal", armorHigh = { [3] = true },             armorLow = { [3] = true },                         weapons = { [0]=true,[1]=true,[4]=true,[5]=true,[7]=true,[8]=true,[10]=true,[13]=true,[15]=true } },
    ROGUE       = { defRole = "dps",  armorHigh = { [2] = true },             armorLow = { [2] = true },                         weapons = { [0]=true,[4]=true,[7]=true,[13]=true,[15]=true } },
    DRUID       = { defRole = "heal", armorHigh = { [2] = true },             armorLow = { [2] = true },                         weapons = { [4]=true,[5]=true,[6]=true,[10]=true,[13]=true,[15]=true } },
    MONK        = { defRole = "dps",  armorHigh = { [2] = true },             armorLow = { [2] = true },                         weapons = { [0]=true,[4]=true,[6]=true,[7]=true,[10]=true,[13]=true } },
    DEMONHUNTER = { defRole = "dps",  armorHigh = { [2] = true },             armorLow = { [2] = true },                         weapons = { [0]=true,[7]=true,[9]=true,[13]=true } },
    MAGE        = { defRole = "dps",  armorHigh = { [1] = true },             armorLow = { [1] = true },                         weapons = { [7]=true,[10]=true,[15]=true,[19]=true } },
    PRIEST      = { defRole = "heal", armorHigh = { [1] = true },             armorLow = { [1] = true },                         weapons = { [4]=true,[10]=true,[15]=true,[19]=true } },
    WARLOCK     = { defRole = "dps",  armorHigh = { [1] = true },             armorLow = { [1] = true },                         weapons = { [7]=true,[10]=true,[15]=true,[19]=true } },
}

local UNIVERSAL_ARMOR_LOCS = {
    INVTYPE_NECK = true,
    INVTYPE_CLOAK = true,
    INVTYPE_FINGER = true,
    INVTYPE_TRINKET = true,
    INVTYPE_HOLDABLE = true,
}

-- =================================================================
-- SINIF & ROL STAT AGIRLIK MOTORU (GearQuest Stat Weights)
-- =================================================================
local function GetActiveRole()
    local saved = ns.db and ns.db.gearQuestRole
    if saved == "tank" or saved == "dps" or saved == "heal" then
        return saved
    end
    local okC, _, cls = ns:SafeGlobal("UnitClass", "player")
    if okC and ns:IsSafeString(cls) and CLASS_RULES[cls] then
        return CLASS_RULES[cls].defRole
    end
    return "dps"
end

local function GetStatWeightsForPlayer()
    local role = GetActiveRole()
    local okC, _, cls = ns:SafeGlobal("UnitClass", "player")
    cls = (okC and ns:IsSafeString(cls)) and cls or "WARRIOR"

    if role == "tank" then
        return {
            ITEM_MOD_STAMINA_SHORT = 3.2,
            ITEM_MOD_STRENGTH_SHORT = 2.0,
            ITEM_MOD_AGILITY_SHORT = 1.6,
            ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = 3.0,
            ITEM_MOD_DODGE_RATING_SHORT = 2.6,
            ITEM_MOD_PARRY_RATING_SHORT = 2.6,
            ITEM_MOD_BLOCK_RATING_SHORT = 2.2,
            ITEM_MOD_BLOCK_VALUE_SHORT = 1.4,
            ITEM_MOD_HIT_RATING_SHORT = 2.0,
            ITEM_MOD_CRIT_RATING_SHORT = 1.2,
            ITEM_MOD_ATTACK_POWER_SHORT = 0.8,
            RESISTANCE0_NAME = 0.14, -- Armor
            ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 1.8,
        }
    elseif role == "heal" then
        return {
            ITEM_MOD_INTELLECT_SHORT = 2.8,
            ITEM_MOD_SPIRIT_SHORT = 2.2,
            ITEM_MOD_STAMINA_SHORT = 1.2,
            ITEM_MOD_SPELL_HEALING_DONE_SHORT = 2.6,
            ITEM_MOD_SPELL_POWER_SHORT = 2.2,
            ITEM_MOD_POWER_REGEN0_SHORT = 3.5, -- MP5
            ITEM_MOD_CRIT_RATING_SHORT = 1.6,
            ITEM_MOD_SPELL_CRIT_RATING_SHORT = 1.8,
            ITEM_MOD_HASTE_RATING_SHORT = 1.6,
            RESISTANCE0_NAME = 0.03,
        }
    else
        -- DPS: Caster vs Fiziksel sinif ayrimi
        if cls == "MAGE" or cls == "WARLOCK" or cls == "PRIEST" or cls == "EVOKER" then
            return {
                ITEM_MOD_INTELLECT_SHORT = 2.6,
                ITEM_MOD_SPELL_POWER_SHORT = 3.0,
                ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = 3.0,
                ITEM_MOD_CRIT_RATING_SHORT = 2.4,
                ITEM_MOD_SPELL_CRIT_RATING_SHORT = 2.5,
                ITEM_MOD_HIT_RATING_SHORT = 2.8,
                ITEM_MOD_SPELL_HIT_RATING_SHORT = 2.8,
                ITEM_MOD_HASTE_RATING_SHORT = 2.0,
                ITEM_MOD_STAMINA_SHORT = 1.0,
                ITEM_MOD_SPIRIT_SHORT = 1.0,
                RESISTANCE0_NAME = 0.02,
            }
        elseif cls == "ROGUE" or cls == "HUNTER" or cls == "DRUID" or cls == "MONK" or cls == "DEMONHUNTER" then
            return {
                ITEM_MOD_AGILITY_SHORT = 3.0,
                ITEM_MOD_STRENGTH_SHORT = 1.4,
                ITEM_MOD_ATTACK_POWER_SHORT = 1.4,
                ITEM_MOD_RANGED_ATTACK_POWER_SHORT = 1.4,
                ITEM_MOD_CRIT_RATING_SHORT = 2.6,
                ITEM_MOD_HIT_RATING_SHORT = 2.8,
                ITEM_MOD_HASTE_RATING_SHORT = 1.8,
                ITEM_MOD_STAMINA_SHORT = 1.1,
                ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 2.8,
                RESISTANCE0_NAME = 0.03,
            }
        else
            -- Warrior / Paladin / DK / Shaman DPS
            return {
                ITEM_MOD_STRENGTH_SHORT = 3.0,
                ITEM_MOD_AGILITY_SHORT = 1.8,
                ITEM_MOD_ATTACK_POWER_SHORT = 1.4,
                ITEM_MOD_CRIT_RATING_SHORT = 2.6,
                ITEM_MOD_HIT_RATING_SHORT = 2.8,
                ITEM_MOD_HASTE_RATING_SHORT = 1.8,
                ITEM_MOD_STAMINA_SHORT = 1.3,
                ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 3.0,
                RESISTANCE0_NAME = 0.04,
            }
        end
    end
end

local function GetSafeItemLevel(link)
    if not ns:IsSafeString(link) then return 0 end
    local ok, lvl = ns:TrySafeC("C_Item", "GetDetailedItemLevelInfo", link)
    if not ok then
        ok, lvl = ns:SafeGlobal("GetDetailedItemLevelInfo", link)
    end
    return (ok and ns:IsSafeNumber(lvl) and lvl > 0) and math.floor(lvl) or 0
end

function GearQuest:ScoreItem(link)
    if not ns:IsSafeString(link) then return 0 end
    local weights = GetStatWeightsForPlayer()
    local okS, stats = ns:TrySafeC("C_Item", "GetItemStats", link)
    if not okS or type(stats) ~= "table" then
        okS, stats = ns:SafeGlobal("GetItemStats", link)
    end
    local score = 0
    if okS and type(stats) == "table" then
        for statKey, val in pairs(stats) do
            if ns:IsSafeNumber(val) and val > 0 then
                local w = weights[statKey]
                if w then
                    score = score + (val * w)
                end
            end
        end
    end
    if score <= 0 then
        local ilvl = GetSafeItemLevel(link)
        score = ilvl * 1.15
    end
    return math.floor(score * 10 + 0.5) / 10
end

local function StyleFont(fs, size, r, g, b)
    fs:SetFont(FONT_MAIN, size or 11, "")
    fs:SetShadowOffset(1, -1)
    fs:SetShadowColor(0, 0, 0, 1)
    if r then fs:SetTextColor(r, g, b) end
end

local function GetQualityRGB(q)
    if type(_G.GetItemQualityColor) == "function" and ns:IsSafeNumber(q) then
        local ok, r, g, b = pcall(_G.GetItemQualityColor, q)
        if ok and ns:IsSafeNumber(r) then return r, g, b end
    end
    if q == 2 then return 0.12, 1.0, 0.0 end
    if q == 3 then return 0.0, 0.55, 1.0 end
    if q == 4 then return 0.72, 0.30, 1.0 end
    if q == 5 then return 1.0, 0.50, 0.0 end
    return 0.92, 0.92, 0.92
end

local function FormatGoldShort(copper)
    copper = math.floor(tonumber(copper) or 0)
    if copper <= 0 then return "" end
    local g = math.floor(copper / 10000)
    local s = math.floor((copper % 10000) / 100)
    if g > 0 then return string.format("%dg %ds", g, s) end
    return string.format("%ds", math.max(1, s))
end

local function GetHuntsStore(create)
    if type(_G.QuestGoToZDB) ~= "table" then return nil end
    if create then
        _G.QuestGoToZDB.hunts = _G.QuestGoToZDB.hunts or {}
    end
    return type(_G.QuestGoToZDB.hunts) == "table" and _G.QuestGoToZDB.hunts or nil
end

local function IsItemUsableForPlayer(classID, subClassID, equipLoc)
    local okCls, _, classFile = ns:SafeGlobal("UnitClass", "player")
    local okLvl, pLvl = ns:SafeGlobal("UnitLevel", "player")
    local level = (okLvl and ns:IsSafeNumber(pLvl)) and pLvl or 60
    local rule = (okCls and ns:IsSafeString(classFile)) and CLASS_RULES[classFile] or nil
    if not rule then return true end

    if classID == 4 then
        if UNIVERSAL_ARMOR_LOCS[equipLoc] then return true end
        local allowed = (level < 40) and rule.armorLow or rule.armorHigh
        return allowed[subClassID] == true
    elseif classID == 2 then
        return rule.weapons[subClassID] == true
    end
    return false
end

local function GetEquippedSlotInfo(slotID)
    local okL, link = ns:SafeGlobal("GetInventoryItemLink", "player", slotID)
    local okT, tex = ns:SafeGlobal("GetInventoryItemTexture", "player", slotID)
    local okQ, q = ns:SafeGlobal("GetInventoryItemQuality", "player", slotID)
    if okL and ns:IsSafeString(link) then
        return {
            link = link,
            icon = (okT and tex) or nil,
            quality = (okQ and ns:IsSafeNumber(q)) and q or 1,
            ilvl = GetSafeItemLevel(link),
            score = GearQuest:ScoreItem(link),
        }
    end
    return nil
end

-- Zindan + AH + Avlananlar birlesik aday listesi
local function CollectCandidatesForSlot(slotID, onlyUpgrades)
    local results = {}
    local seenIDs = {}
    local def = SLOT_BY_ID[slotID]
    local eq = def and GetEquippedSlotInfo(slotID) or nil
    local curScore = (eq and eq.score) or 0
    local hunts = GetHuntsStore(false) or {}

    -- "Avladiklarim" filtresinde tum slotlardan takip edilen esyalari goster
    if sourceFilter == "hunts" then
        for id, h in pairs(hunts) do
            if type(h) == "table" then
                local sc = GearQuest:ScoreItem(h.link or ("item:" .. tostring(id)))
                table.insert(results, {
                    id = id,
                    link = h.link or ("item:" .. tostring(id)),
                    name = h.name or ("Esya #" .. tostring(id)),
                    icon = h.icon or "Interface\\Icons\\INV_Misc_QuestionMark",
                    quality = h.quality or 3,
                    reqLvl = h.reqLvl or 1,
                    sourceKind = h.sourceKind or "dungeon",
                    sourceText = h.sourceText or "Avlanan Esya",
                    score = sc,
                    pctDiff = (curScore > 0) and math.floor(((sc - curScore) / curScore) * 100) or 100,
                })
            end
        end
        table.sort(results, function(a, b) return (a.score or 0) > (b.score or 0) end)
        return results
    end

    if not def then return results end

    -- 1) 1-60 Zindan Boss Droplari
    if sourceFilter == "all" or sourceFilter == "dungeon" then
        for i = 1, #DUNGEON_DROPS do
            local entry = DUNGEON_DROPS[i]
            local itemID, reqLv, srcTxt = entry[1], entry[2], entry[3]
            if reqLv >= minLvlFilter and reqLv <= maxLvlFilter then
                local okInst, _, _, _, equipLoc, instIcon, classID, subClassID = ns:TrySafeC("C_Item", "GetItemInfoInstant", itemID)
                if not okInst then
                    okInst, _, _, _, equipLoc, instIcon, classID, subClassID = ns:SafeGlobal("GetItemInfoInstant", itemID)
                end
                if okInst and def.equipLocs[equipLoc] and IsItemUsableForPlayer(classID, subClassID, equipLoc) then
                    local okInfo, iName, iLink, iQual, _, realReq = ns:TrySafeC("C_Item", "GetItemInfo", itemID)
                    if not okInfo then
                        okInfo, iName, iLink, iQual, _, realReq = ns:SafeGlobal("GetItemInfo", itemID)
                    end
                    if not okInfo and _G.C_Item and type(_G.C_Item.RequestLoadItemDataByID) == "function" then
                        pcall(_G.C_Item.RequestLoadItemDataByID, itemID)
                    end
                    local link = (okInfo and ns:IsSafeString(iLink)) and iLink or ("item:" .. itemID)
                    local sc = GearQuest:ScoreItem(link)
                    local pct = (curScore > 0) and math.floor(((sc - curScore) / curScore) * 100) or 100
                    if (not onlyUpgrades) or (sc > curScore) then
                        seenIDs[itemID] = true
                        table.insert(results, {
                            id = itemID,
                            link = link,
                            name = (okInfo and ns:IsSafeString(iName)) and iName or ("Zindan Esyasi #" .. itemID),
                            icon = instIcon or "Interface\\Icons\\INV_Misc_QuestionMark",
                            quality = (okInfo and ns:IsSafeNumber(iQual)) and iQual or 3,
                            reqLvl = (okInfo and ns:IsSafeNumber(realReq) and realReq > 0) and realReq or reqLv,
                            sourceKind = "dungeon",
                            sourceText = srcTxt,
                            score = sc,
                            pctDiff = pct,
                        })
                    end
                end
            end
        end
    end

    -- 2) AH Cache Esyalari (GearAdvisor'in taradigi guncel AH)
    if (sourceFilter == "all" or sourceFilter == "ah") and type(_G.QuestGoToZDB) == "table" and type(_G.QuestGoToZDB.ahCache) == "table" then
        for _, realmStore in pairs(_G.QuestGoToZDB.ahCache) do
            if type(realmStore) == "table" and type(realmStore.items) == "table" then
                for itemID, item in pairs(realmStore.items) do
                    if not seenIDs[itemID] and type(item) == "table" and def.equipLocs[item.equipLoc] then
                        local req = item.reqLvl or 1
                        if req >= minLvlFilter and req <= maxLvlFilter and IsItemUsableForPlayer(item.classID, item.subClassID, item.equipLoc) then
                            local sc = GearQuest:ScoreItem(item.link or ("item:" .. tostring(itemID)))
                            local pct = (curScore > 0) and math.floor(((sc - curScore) / curScore) * 100) or 100
                            if (not onlyUpgrades) or (sc > curScore) then
                                seenIDs[itemID] = true
                                table.insert(results, {
                                    id = itemID,
                                    link = item.link,
                                    name = item.name,
                                    icon = item.icon,
                                    quality = item.quality or 2,
                                    reqLvl = req,
                                    sourceKind = "ah",
                                    sourceText = "AH: " .. FormatGoldShort(item.price),
                                    score = sc,
                                    pctDiff = pct,
                                })
                            end
                        end
                    end
                end
                break
            end
        end
    end

    table.sort(results, function(a, b)
        if (a.score or 0) ~= (b.score or 0) then return (a.score or 0) > (b.score or 0) end
        return (a.name or "") < (b.name or "")
    end)

    return results
end

-- =================================================================
-- LOOT TOAST BILDIRIMI ("AV TAMAMLANDI!")
-- =================================================================
local function ShowHuntCompletedToast(hunt)
    local db = ns.db or ns.DEFAULTS
    if db.gearQuestToast == false then return end

    if not toastFrame then
        local tf = CreateFrame("Frame", "QuestGoToZHuntToast", UIParent, "BackdropTemplate")
        tf:SetSize(310, 58)
        tf:SetPoint("TOP", UIParent, "TOP", 0, -135)
        tf:SetFrameStrata("DIALOG")
        tf:SetBackdrop({
            bgFile = WHITE_TEX,
            edgeFile = WHITE_TEX,
            edgeSize = 1,
            insets = { left = 1, right = 1, top = 1, bottom = 1 },
        })
        tf:SetBackdropColor(0.04, 0.08, 0.06, 0.92)
        tf:SetBackdropBorderColor(1.0, 0.84, 0.22, 0.95)

        local ic = tf:CreateTexture(nil, "ARTWORK")
        ic:SetSize(38, 38)
        ic:SetPoint("LEFT", tf, "LEFT", 10, 0)
        ic:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        tf.icon = ic

        local hdr = tf:CreateFontString(nil, "OVERLAY")
        StyleFont(hdr, 12, 1.0, 0.86, 0.25)
        hdr:SetPoint("TOPLEFT", ic, "TOPRIGHT", 10, -2)
        hdr:SetText("AV TAMAMLANDI!")
        tf.hdr = hdr

        local nm = tf:CreateFontString(nil, "OVERLAY")
        StyleFont(nm, 12, 0.35, 1.0, 0.55)
        nm:SetPoint("BOTTOMLEFT", ic, "BOTTOMRIGHT", 10, 4)
        nm:SetPoint("RIGHT", tf, "RIGHT", -10, 0)
        nm:SetJustifyH("LEFT")
        nm:SetWordWrap(false)
        tf.nameTxt = nm

        tf:Hide()
        toastFrame = tf
    end

    toastFrame.icon:SetTexture(hunt.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
    local r, g, b = GetQualityRGB(hunt.quality)
    toastFrame.nameTxt:SetText(hunt.name or "Esya")
    toastFrame.nameTxt:SetTextColor(r, g, b)
    toastFrame:Show()

    local soundID = (_G.SOUNDKIT and (_G.SOUNDKIT.UI_EPICLOOT_TOAST or _G.SOUNDKIT.LEVELUP)) or 888
    ns:PlayAddonSound(soundID)

    if _G.C_Timer and type(_G.C_Timer.After) == "function" then
        _G.C_Timer.After(5.0, function()
            if toastFrame then toastFrame:Hide() end
        end)
    end
end

local function CheckBagsForHuntedItems()
    local hunts = GetHuntsStore(false)
    if not hunts then return end
    local anyHunt = false
    for _ in pairs(hunts) do anyHunt = true; break end
    if not anyHunt then return end

    for bag = 0, 4 do
        local okN, numSlots = ns:TrySafeC("C_Container", "GetContainerNumSlots", bag)
        if okN and ns:IsSafeNumber(numSlots) and numSlots > 0 then
            for slot = 1, numSlots do
                local okI, info = ns:TrySafeC("C_Container", "GetContainerItemInfo", bag, slot)
                if okI and type(info) == "table" and ns:IsSafeNumber(info.itemID) and hunts[info.itemID] then
                    local h = hunts[info.itemID]
                    hunts[info.itemID] = nil
                    ns:Print("Av Tamamlandi: " .. (h.link or h.name or "Esya"))
                    ShowHuntCompletedToast(h)
                    if mainFrame and mainFrame:IsShown() then
                        GearQuest:RefreshAll()
                    end
                end
            end
        end
    end
end

-- =================================================================
-- TOOLTIP STAT YUKSELTME SATIRI (Midnight 16001 Resmi TooltipDataProcessor)
-- =================================================================
local function AppendStatUpgradeToTooltip(tooltip, data)
    local db = ns.db or ns.DEFAULTS
    if not (db and db.gearQuestTooltip ~= false) then return end
    if not (tooltip and type(tooltip.AddLine) == "function") then return end

    local itemLink = nil
    if type(data) == "table" and ns:IsSafeString(data.hyperlink) then
        itemLink = data.hyperlink
    elseif type(tooltip.GetItem) == "function" then
        local okG, _, lnk = pcall(tooltip.GetItem, tooltip)
        if okG and ns:IsSafeString(lnk) then itemLink = lnk end
    end
    if not itemLink then return end

    local okInst, _, _, _, equipLoc, _, classID, subClassID = ns:TrySafeC("C_Item", "GetItemInfoInstant", itemLink)
    if not okInst then
        okInst, _, _, _, equipLoc, _, classID, subClassID = ns:SafeGlobal("GetItemInfoInstant", itemLink)
    end
    if not (okInst and (classID == 2 or classID == 4) and ns:IsSafeString(equipLoc) and EQUIP_LOC_TO_SLOTS[equipLoc]) then
        return
    end
    if not IsItemUsableForPlayer(classID, subClassID, equipLoc) then
        return
    end

    local candScore = GearQuest:ScoreItem(itemLink)
    if candScore <= 0 then return end

    -- Giyili slottaki en dusuk puanla karsilastir
    local slots = EQUIP_LOC_TO_SLOTS[equipLoc]
    local bestRefScore = math.huge
    for i = 1, #slots do
        local eq = GetEquippedSlotInfo(slots[i])
        if eq and eq.link == itemLink then
            return -- Zaten ustumuzde giyili olan esya
        end
        local eqSc = (eq and eq.score) or 0
        if eqSc < bestRefScore then bestRefScore = eqSc end
    end
    if bestRefScore == math.huge then bestRefScore = 0 end

    local roleName = string.upper(GetActiveRole())
    if bestRefScore <= 0 then
        tooltip:AddLine(string.format("GearQuest (%s): Yukseltme (Puan: %.0f)", roleName, candScore), 0.30, 1.0, 0.45)
    else
        local pct = math.floor(((candScore - bestRefScore) / bestRefScore) * 100 + 0.5)
        if pct > 0 then
            tooltip:AddLine(string.format("GearQuest (%s): +%d%% Yukseltme (%.0f -> %.0f)", roleName, pct, bestRefScore, candScore), 0.30, 1.0, 0.45)
        elseif pct < 0 then
            tooltip:AddLine(string.format("GearQuest (%s): %d%% (%.0f -> %.0f)", roleName, pct, bestRefScore, candScore), 1.0, 0.40, 0.40)
        end
    end
end

-- =================================================================
-- ANA PENCERE (3D Karakter + 16 Slot + Stat Puanli Zindan/AH/Av Listesi)
-- =================================================================
local function CreateBtn(parent, w, h, label, onClick)
    local btn = CreateFrame("Button", nil, parent, "BackdropTemplate")
    btn:SetSize(w, h)
    btn:SetBackdrop({
        bgFile = WHITE_TEX,
        edgeFile = WHITE_TEX,
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    btn:SetBackdropColor(0.10, 0.14, 0.24, 0.88)
    btn:SetBackdropBorderColor(1.0, 1.0, 1.0, 0.22)

    local fs = btn:CreateFontString(nil, "OVERLAY")
    StyleFont(fs, 11, 0.94, 0.96, 1.0)
    fs:SetPoint("CENTER", btn, "CENTER", 0, 0)
    fs:SetText(label)
    btn.label = fs

    btn:SetScript("OnEnter", function(s) s:SetBackdropColor(0.18, 0.26, 0.42, 0.96) end)
    btn:SetScript("OnLeave", function(s) s:SetBackdropColor(0.10, 0.14, 0.24, 0.88) end)
    btn:SetScript("OnClick", onClick)
    return btn
end

local function GetOrCreateListRow(parent, idx)
    local row = listRows[idx]
    if row then return row end

    row = CreateFrame("Button", nil, parent, "BackdropTemplate")
    row:SetSize(336, 38)
    row:SetBackdrop({
        bgFile = WHITE_TEX,
        edgeFile = WHITE_TEX,
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    row:SetBackdropColor(0.07, 0.10, 0.16, 0.78)
    row:SetBackdropBorderColor(1.0, 1.0, 1.0, 0.10)

    local icon = row:CreateTexture(nil, "ARTWORK")
    icon:SetSize(28, 28)
    icon:SetPoint("LEFT", row, "LEFT", 5, 0)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.icon = icon

    local nameTxt = row:CreateFontString(nil, "OVERLAY")
    StyleFont(nameTxt, 11, 1, 1, 1)
    nameTxt:SetPoint("TOPLEFT", icon, "TOPRIGHT", 6, -1)
    nameTxt:SetPoint("RIGHT", row, "RIGHT", -96, 0)
    nameTxt:SetJustifyH("LEFT")
    nameTxt:SetWordWrap(false)
    row.nameTxt = nameTxt

    local subTxt = row:CreateFontString(nil, "OVERLAY")
    StyleFont(subTxt, 10, 0.72, 0.82, 0.92)
    subTxt:SetPoint("BOTTOMLEFT", icon, "BOTTOMRIGHT", 6, 1)
    subTxt:SetPoint("RIGHT", row, "RIGHT", -96, 0)
    subTxt:SetJustifyH("LEFT")
    subTxt:SetWordWrap(false)
    row.subTxt = subTxt

    local pctTxt = row:CreateFontString(nil, "OVERLAY")
    StyleFont(pctTxt, 11, 0.35, 1.0, 0.50)
    pctTxt:SetPoint("RIGHT", row, "RIGHT", -52, 0)
    pctTxt:SetJustifyH("RIGHT")
    row.pctTxt = pctTxt

    local huntBtn = CreateBtn(row, 42, 20, "Avla", function()
        local it = row.item
        if not it then return end
        local hunts = GetHuntsStore(true)
        if not hunts then return end
        if hunts[it.id] then
            hunts[it.id] = nil
            ns:Print("Av listesinden cikarildi: " .. (it.link or it.name))
        else
            hunts[it.id] = {
                id = it.id,
                name = it.name,
                link = it.link,
                icon = it.icon,
                quality = it.quality,
                reqLvl = it.reqLvl,
                sourceKind = it.sourceKind,
                sourceText = it.sourceText,
            }
            ns:Print("Av listesine eklendi: " .. (it.link or it.name) .. " (" .. (it.sourceText or "") .. ")")
        end
        GearQuest:RefreshAll()
    end)
    huntBtn:SetPoint("RIGHT", row, "RIGHT", -5, 0)
    row.huntBtn = huntBtn

    row:SetScript("OnEnter", function(s)
        s:SetBackdropBorderColor(0.45, 0.85, 1.0, 0.78)
        if GameTooltip and s.item and s.item.link then
            GameTooltip:SetOwner(s, "ANCHOR_LEFT")
            pcall(GameTooltip.SetHyperlink, GameTooltip, s.item.link)
            GameTooltip:Show()
        end
    end)
    row:SetScript("OnLeave", function(s)
        s:SetBackdropBorderColor(1.0, 1.0, 1.0, 0.10)
        if GameTooltip then GameTooltip:Hide() end
    end)
    row:SetScript("OnClick", function(s)
        local it = s.item
        if not it then return end
        if type(_G.IsShiftKeyDown) == "function" and _G.IsShiftKeyDown() and type(_G.ChatEdit_InsertLink) == "function" then
            pcall(_G.ChatEdit_InsertLink, it.link)
            return
        end
        if mainFrame and mainFrame.model and type(mainFrame.model.TryOn) == "function" then
            pcall(mainFrame.model.TryOn, mainFrame.model, it.link)
        end
        if it.sourceKind == "ah" and _G.AuctionHouseFrame and _G.AuctionHouseFrame:IsShown() and _G.C_AuctionHouse and type(_G.C_AuctionHouse.SendBrowseQuery) == "function" then
            pcall(_G.C_AuctionHouse.SendBrowseQuery, { searchString = it.name or "", sorts = {}, filters = {} })
        end
    end)

    row:Hide()
    listRows[idx] = row
    return row
end

local function EnsureMainFrame()
    if mainFrame then return mainFrame end

    local f = CreateFrame("Frame", "QuestGoToZGearQuestFrame", UIParent, "BackdropTemplate")
    f:SetSize(690, 500)
    f:SetPoint("CENTER")
    f:SetFrameStrata("HIGH")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(s) if not ns:IsInCombat() then s:StartMoving() end end)
    f:SetScript("OnDragStop", function(s) s:StopMovingOrSizing() end)

    f:SetBackdrop({
        bgFile = WHITE_TEX,
        edgeFile = WHITE_TEX,
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    f:SetBackdropColor(0.03, 0.05, 0.09, 0.92)
    f:SetBackdropBorderColor(0.62, 0.45, 1.0, 0.45)

    local title = f:CreateFontString(nil, "OVERLAY")
    StyleFont(title, 15, 0.82, 0.65, 1.0)
    title:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -10)
    title:SetText("GearQuest — Stat Puanli Zindan & AH Avi")

    local closeBtn = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -3, -3)

    -- Ust Kontrol Cubugu
    local bar = CreateFrame("Frame", nil, f, "BackdropTemplate")
    bar:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -34)
    bar:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, -34)
    bar:SetHeight(32)
    bar:SetBackdrop({
        bgFile = WHITE_TEX,
        edgeFile = WHITE_TEX,
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    bar:SetBackdropColor(0.06, 0.09, 0.15, 0.80)
    bar:SetBackdropBorderColor(1.0, 1.0, 1.0, 0.14)

    -- Rol Secici (Tank / DPS / Heal)
    local roleBtn = CreateBtn(bar, 78, 20, "Rol: TANK", function()
        if not ns.db then return end
        local cur = GetActiveRole()
        if cur == "tank" then ns.db.gearQuestRole = "dps"
        elseif cur == "dps" then ns.db.gearQuestRole = "heal"
        else ns.db.gearQuestRole = "tank" end
        GearQuest:RefreshAll()
    end)
    roleBtn:SetPoint("LEFT", bar, "LEFT", 8, 0)
    f.roleBtn = roleBtn

    local lblLv = bar:CreateFontString(nil, "OVERLAY")
    StyleFont(lblLv, 11, 0.85, 0.90, 0.96)
    lblLv:SetPoint("LEFT", roleBtn, "RIGHT", 10, 0)
    lblLv:SetText("Lv:")

    local minBox = CreateFrame("EditBox", nil, bar, "InputBoxTemplate")
    minBox:SetSize(34, 18)
    minBox:SetPoint("LEFT", lblLv, "RIGHT", 6, 0)
    minBox:SetAutoFocus(false)
    minBox:SetNumeric(true)
    minBox:SetMaxLetters(2)
    f.minBox = minBox

    local dash = bar:CreateFontString(nil, "OVERLAY")
    StyleFont(dash, 12, 0.80, 0.85, 0.92)
    dash:SetPoint("LEFT", minBox, "RIGHT", 4, 0)
    dash:SetText("-")

    local maxBox = CreateFrame("EditBox", nil, bar, "InputBoxTemplate")
    maxBox:SetSize(34, 18)
    maxBox:SetPoint("LEFT", dash, "RIGHT", 6, 0)
    maxBox:SetAutoFocus(false)
    maxBox:SetNumeric(true)
    maxBox:SetMaxLetters(2)
    f.maxBox = maxBox

    local function ApplyLv()
        local a = tonumber(minBox:GetText()) or 1
        local b = tonumber(maxBox:GetText()) or 60
        if a < 1 then a = 1 end
        if b < a then b = a end
        minLvlFilter, maxLvlFilter = a, b
        minBox:SetText(tostring(a))
        maxBox:SetText(tostring(b))
        GearQuest:RefreshAll()
    end
    minBox:SetScript("OnEnterPressed", function(s) s:ClearFocus(); ApplyLv() end)
    maxBox:SetScript("OnEnterPressed", function(s) s:ClearFocus(); ApplyLv() end)
    minBox:SetScript("OnEditFocusLost", ApplyLv)
    maxBox:SetScript("OnEditFocusLost", ApplyLv)

    local myLvBtn = CreateBtn(bar, 62, 20, "Benim Lv", function()
        local okL, pLvl = ns:SafeGlobal("UnitLevel", "player")
        local lv = (okL and ns:IsSafeNumber(pLvl) and pLvl > 0) and pLvl or 60
        minLvlFilter = math.max(1, lv - 6)
        maxLvlFilter = math.min(60, lv + 4)
        minBox:SetText(tostring(minLvlFilter))
        maxBox:SetText(tostring(maxLvlFilter))
        GearQuest:RefreshAll()
    end)
    myLvBtn:SetPoint("LEFT", maxBox, "RIGHT", 8, 0)

    -- Kaynak Filtre Butonlari (Tumu | Zindan | AH | Avladiklarim)
    f.srcBtns = {}
    local srcDefs = {
        { key = "all",     label = "Tumu",         w = 48 },
        { key = "dungeon", label = "Zindan",       w = 56 },
        { key = "ah",      label = "AH",           w = 38 },
        { key = "hunts",   label = "Avladiklarim", w = 84 },
    }
    local rx = -8
    for i = #srcDefs, 1, -1 do
        local sd = srcDefs[i]
        local b = CreateBtn(bar, sd.w, 20, sd.label, function()
            sourceFilter = sd.key
            GearQuest:RefreshAll()
        end)
        b:SetPoint("RIGHT", bar, "RIGHT", rx, 0)
        rx = rx - sd.w - 4
        f.srcBtns[sd.key] = b
    end

    -- SOL PANEL: 3D Karakter + 16 Slot
    local leftPanel = CreateFrame("Frame", nil, f, "BackdropTemplate")
    leftPanel:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -8)
    leftPanel:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 12, 12)
    leftPanel:SetWidth(308)
    leftPanel:SetBackdrop({
        bgFile = WHITE_TEX,
        edgeFile = WHITE_TEX,
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    leftPanel:SetBackdropColor(0.05, 0.08, 0.13, 0.75)
    leftPanel:SetBackdropBorderColor(1.0, 1.0, 1.0, 0.12)

    local model = CreateFrame("DressUpModel", nil, leftPanel)
    model:SetPoint("TOPLEFT", leftPanel, "TOPLEFT", 68, -14)
    model:SetPoint("BOTTOMRIGHT", leftPanel, "BOTTOMRIGHT", -68, 34)
    model:EnableMouse(true)
    local rotDrag, rotX = false, 0
    model:SetScript("OnMouseDown", function(_, b) if b == "LeftButton" then rotDrag = true; rotX = GetCursorPosition() end end)
    model:SetScript("OnMouseUp", function() rotDrag = false end)
    model:SetScript("OnUpdate", function(selfM)
        if not rotDrag then return end
        local cx = GetCursorPosition()
        local dx = cx - rotX
        rotX = cx
        if type(selfM.GetFacing) == "function" and type(selfM.SetFacing) == "function" then
            selfM:SetFacing((selfM:GetFacing() or 0) + dx * 0.015)
        end
    end)
    f.model = model

    local resetBtn = CreateBtn(leftPanel, 100, 20, "Modeli Sifirla", function()
        if f.model and type(f.model.SetUnit) == "function" then
            pcall(f.model.SetUnit, f.model, "player")
            if type(f.model.Dress) == "function" then pcall(f.model.Dress, f.model) end
        end
    end)
    resetBtn:SetPoint("BOTTOM", leftPanel, "BOTTOM", 0, 8)

    for i = 1, #SLOT_DEFS do
        local def = SLOT_DEFS[i]
        local yOff = -10 - (def.row - 1) * 49

        local sBtn = CreateFrame("Button", nil, leftPanel, "BackdropTemplate")
        sBtn:SetSize(40, 40)
        if def.side == "L" then
            sBtn:SetPoint("TOPLEFT", leftPanel, "TOPLEFT", 10, yOff)
        else
            sBtn:SetPoint("TOPRIGHT", leftPanel, "TOPRIGHT", -10, yOff)
        end
        sBtn:SetBackdrop({
            bgFile = WHITE_TEX,
            edgeFile = WHITE_TEX,
            edgeSize = 1,
            insets = { left = 1, right = 1, top = 1, bottom = 1 },
        })
        sBtn:SetBackdropColor(0.08, 0.11, 0.16, 0.90)
        sBtn:SetBackdropBorderColor(1.0, 1.0, 1.0, 0.25)

        local icon = sBtn:CreateTexture(nil, "ARTWORK")
        icon:SetPoint("TOPLEFT", 2, -2)
        icon:SetPoint("BOTTOMRIGHT", -2, 2)
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        icon:SetTexture(def.emptyTex)
        sBtn.icon = icon

        local scoreTxt = sBtn:CreateFontString(nil, "OVERLAY")
        StyleFont(scoreTxt, 9, 0.85, 0.72, 1.0)
        scoreTxt:SetPoint("BOTTOMRIGHT", sBtn, "BOTTOMRIGHT", -2, 2)
        sBtn.scoreTxt = scoreTxt

        local sel = CreateFrame("Frame", nil, sBtn, "BackdropTemplate")
        sel:SetAllPoints(sBtn)
        sel:SetBackdrop({ edgeFile = WHITE_TEX, edgeSize = 2 })
        sel:SetBackdropBorderColor(0.75, 0.50, 1.0, 1.0)
        sel:Hide()
        sBtn.selBorder = sel

        local arrowBtn = CreateFrame("Button", nil, leftPanel, "BackdropTemplate")
        arrowBtn:SetSize(18, 22)
        if def.side == "L" then
            arrowBtn:SetPoint("LEFT", sBtn, "RIGHT", 2, 0)
        else
            arrowBtn:SetPoint("RIGHT", sBtn, "LEFT", -2, 0)
        end
        arrowBtn:SetBackdrop({
            bgFile = WHITE_TEX,
            edgeFile = WHITE_TEX,
            edgeSize = 1,
            insets = { left = 1, right = 1, top = 1, bottom = 1 },
        })
        arrowBtn:SetBackdropColor(0.08, 0.36, 0.18, 0.88)
        arrowBtn:SetBackdropBorderColor(0.25, 1.0, 0.45, 0.90)
        local aTxt = arrowBtn:CreateFontString(nil, "OVERLAY")
        StyleFont(aTxt, 12, 0.35, 1.0, 0.48)
        aTxt:SetPoint("CENTER", 0, 0)
        aTxt:SetText(def.side == "L" and ">" or "<")
        arrowBtn:Hide()
        sBtn.arrowBtn = arrowBtn

        local function OnSel()
            selectedSlotID = def.slotID
            if sourceFilter == "hunts" then sourceFilter = "all" end
            GearQuest:RefreshAll()
        end
        sBtn:SetScript("OnClick", OnSel)
        arrowBtn:SetScript("OnClick", OnSel)

        sBtn:SetScript("OnEnter", function(selfB)
            if not GameTooltip then return end
            GameTooltip:SetOwner(selfB, "ANCHOR_RIGHT")
            local eq = GetEquippedSlotInfo(def.slotID)
            if eq and eq.link then
                pcall(GameTooltip.SetHyperlink, GameTooltip, eq.link)
            else
                GameTooltip:SetText(def.name .. " (Bos)", 0.85, 0.85, 0.85)
            end
            GameTooltip:Show()
        end)
        sBtn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)

        slotButtons[def.slotID] = sBtn
    end

    -- SAG PANEL
    local rightPanel = CreateFrame("Frame", nil, f, "BackdropTemplate")
    rightPanel:SetPoint("TOPLEFT", leftPanel, "TOPRIGHT", 8, 0)
    rightPanel:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -12, 12)
    rightPanel:SetBackdrop({
        bgFile = WHITE_TEX,
        edgeFile = WHITE_TEX,
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    rightPanel:SetBackdropColor(0.05, 0.08, 0.13, 0.75)
    rightPanel:SetBackdropBorderColor(1.0, 1.0, 1.0, 0.12)

    local listHdr = rightPanel:CreateFontString(nil, "OVERLAY")
    StyleFont(listHdr, 12, 0.82, 0.65, 1.0)
    listHdr:SetPoint("TOPLEFT", rightPanel, "TOPLEFT", 10, -8)
    listHdr:SetPoint("TOPRIGHT", rightPanel, "TOPRIGHT", -10, -8)
    listHdr:SetJustifyH("LEFT")
    f.listHdr = listHdr

    local hdrSep = rightPanel:CreateTexture(nil, "ARTWORK")
    hdrSep:SetHeight(1)
    hdrSep:SetPoint("TOPLEFT", rightPanel, "TOPLEFT", 8, -26)
    hdrSep:SetPoint("TOPRIGHT", rightPanel, "TOPRIGHT", -8, -26)
    hdrSep:SetColorTexture(1.0, 1.0, 1.0, 0.12)

    local scroll = CreateFrame("ScrollFrame", "QuestGoToZGearQuestScroll", rightPanel)
    scroll:SetPoint("TOPLEFT", rightPanel, "TOPLEFT", 6, -30)
    scroll:SetPoint("BOTTOMRIGHT", rightPanel, "BOTTOMRIGHT", -6, 24)
    scroll:EnableMouseWheel(true)

    local scrollChild = CreateFrame("Frame", nil, scroll)
    scrollChild:SetSize(336, 1)
    scroll:SetScrollChild(scrollChild)
    scroll:SetScript("OnMouseWheel", function(s, delta)
        local cur = s:GetVerticalScroll() or 0
        local maxS = s:GetVerticalScrollRange() or 0
        s:SetVerticalScroll(math.max(0, math.min(maxS, cur - delta * 76)))
    end)
    f.scroll = scroll
    f.scrollChild = scrollChild

    local emptyTxt = rightPanel:CreateFontString(nil, "OVERLAY")
    StyleFont(emptyTxt, 11, 0.70, 0.76, 0.86)
    emptyTxt:SetPoint("CENTER", scroll, "CENTER", 0, 10)
    emptyTxt:SetWidth(300)
    emptyTxt:SetJustifyH("CENTER")
    f.emptyTxt = emptyTxt

    local foot = rightPanel:CreateFontString(nil, "OVERLAY")
    StyleFont(foot, 10, 0.65, 0.72, 0.82)
    foot:SetPoint("BOTTOMLEFT", rightPanel, "BOTTOMLEFT", 10, 6)
    foot:SetText("Sol tik: Karakterde dene  |  Avla: Dusunce bildirim al  |  Shift+Tik: Link")

    f:SetScript("OnShow", function()
        if not filterInitialized then
            filterInitialized = true
            local okL, pLvl = ns:SafeGlobal("UnitLevel", "player")
            local lv = (okL and ns:IsSafeNumber(pLvl) and pLvl > 0) and pLvl or 60
            minLvlFilter = math.max(1, lv - 6)
            maxLvlFilter = math.min(60, lv + 4)
            f.minBox:SetText(tostring(minLvlFilter))
            f.maxBox:SetText(tostring(maxLvlFilter))
        end
        if f.model and type(f.model.SetUnit) == "function" then
            pcall(f.model.SetUnit, f.model, "player")
        end
        GearQuest:RefreshAll()
    end)

    f:Hide()
    mainFrame = f
    return f
end

function GearQuest:RefreshAll()
    if not mainFrame or not mainFrame:IsShown() then return end

    local role = GetActiveRole()
    mainFrame.roleBtn.label:SetText("Rol: " .. string.upper(role))
    if role == "tank" then
        mainFrame.roleBtn.label:SetTextColor(0.40, 0.78, 1.0)
    elseif role == "heal" then
        mainFrame.roleBtn.label:SetTextColor(0.35, 1.0, 0.55)
    else
        mainFrame.roleBtn.label:SetTextColor(1.0, 0.55, 0.35)
    end

    local hunts = GetHuntsStore(false) or {}
    local huntCount = 0
    for _ in pairs(hunts) do huntCount = huntCount + 1 end
    mainFrame.srcBtns["hunts"].label:SetText(huntCount > 0 and string.format("Avlar (%d)", huntCount) or "Avladiklarim")

    for k, btn in pairs(mainFrame.srcBtns) do
        if k == sourceFilter then
            btn:SetBackdropBorderColor(0.75, 0.50, 1.0, 0.95)
            btn.label:SetTextColor(0.88, 0.72, 1.0)
        else
            btn:SetBackdropBorderColor(1.0, 1.0, 1.0, 0.18)
            btn.label:SetTextColor(0.85, 0.90, 0.96)
        end
    end

    for i = 1, #SLOT_DEFS do
        local def = SLOT_DEFS[i]
        local sBtn = slotButtons[def.slotID]
        if sBtn then
            local eq = GetEquippedSlotInfo(def.slotID)
            if eq then
                sBtn.icon:SetTexture(eq.icon or def.emptyTex)
                local r, g, b = GetQualityRGB(eq.quality)
                sBtn:SetBackdropBorderColor(r, g, b, 0.85)
                sBtn.scoreTxt:SetText(eq.score > 0 and tostring(math.floor(eq.score)) or "")
            else
                sBtn.icon:SetTexture(def.emptyTex)
                sBtn:SetBackdropBorderColor(1.0, 1.0, 1.0, 0.22)
                sBtn.scoreTxt:SetText("")
            end
            sBtn.selBorder:SetShown(sourceFilter ~= "hunts" and def.slotID == selectedSlotID)

            local ups = CollectCandidatesForSlot(def.slotID, true)
            sBtn.arrowBtn:SetShown(#ups > 0 and sourceFilter ~= "hunts")
        end
    end

    local selDef = SLOT_BY_ID[selectedSlotID] or SLOT_DEFS[1]
    local eqSel = GetEquippedSlotInfo(selDef.slotID)
    local curSc = (eqSel and eqSel.score) or 0
    local items = CollectCandidatesForSlot(selDef.slotID, false)

    if sourceFilter == "hunts" then
        mainFrame.listHdr:SetText(string.format("Avlanan Esyalar (%d) — Dusunce bildirim alirsin", #items))
    else
        mainFrame.listHdr:SetText(string.format("%s (Mevcut Puan: %.0f) — %d esya", selDef.name, curSc, #items))
    end

    if #items == 0 then
        for i = 1, #listRows do listRows[i]:Hide() end
        if sourceFilter == "hunts" then
            mainFrame.emptyTxt:SetText("Henuz avlanan esya yok.\nHerhangi bir zindan veya AH esyasinda 'Avla' butonuna basin.")
        else
            mainFrame.emptyTxt:SetText(string.format("Lv %d-%d araliginda '%s' icin uygun esya bulunamadi.", minLvlFilter, maxLvlFilter, selDef.name))
        end
        mainFrame.emptyTxt:Show()
        mainFrame.scrollChild:SetHeight(1)
        return
    end

    mainFrame.emptyTxt:Hide()
    local maxShow = math.min(#items, 60)
    for i = 1, math.max(maxShow, #listRows) do
        local row = (i <= maxShow) and GetOrCreateListRow(mainFrame.scrollChild, i) or listRows[i]
        local it = (i <= maxShow) and items[i] or nil
        if row and it then
            row.item = it
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", mainFrame.scrollChild, "TOPLEFT", 0, -((i - 1) * 41))
            row.icon:SetTexture(it.icon or "Interface\\Icons\\INV_Misc_QuestionMark")

            local r, g, b = GetQualityRGB(it.quality)
            row.nameTxt:SetText(it.name or "?")
            row.nameTxt:SetTextColor(r, g, b)

            local tag = (it.sourceKind == "dungeon") and "|cffaa88ff[Zindan]|r " or "|cffffd700[AH]|r "
            row.subTxt:SetText(tag .. (it.sourceText or "") .. string.format(" (Lv %d)", it.reqLvl or 1))

            local pct = it.pctDiff or 0
            if pct > 0 then
                row.pctTxt:SetText(string.format("+%d%%", pct))
                row.pctTxt:SetTextColor(0.30, 1.0, 0.45)
            elseif pct < 0 then
                row.pctTxt:SetText(string.format("%d%%", pct))
                row.pctTxt:SetTextColor(1.0, 0.42, 0.42)
            else
                row.pctTxt:SetText("0%")
                row.pctTxt:SetTextColor(0.75, 0.80, 0.86)
            end

            if hunts[it.id] then
                row.huntBtn.label:SetText("Avda")
                row.huntBtn.label:SetTextColor(1.0, 0.86, 0.25)
                row.huntBtn:SetBackdropBorderColor(1.0, 0.84, 0.22, 0.90)
            else
                row.huntBtn.label:SetText("Avla")
                row.huntBtn.label:SetTextColor(0.90, 0.94, 1.0)
                row.huntBtn:SetBackdropBorderColor(1.0, 1.0, 1.0, 0.22)
            end

            row:Show()
        elseif row then
            row:Hide()
        end
    end
    mainFrame.scrollChild:SetHeight(maxShow * 41 + 4)
    mainFrame.scroll:SetVerticalScroll(0)
end

function GearQuest:Toggle()
    if ns:IsInCombat() then
        ns:Print("Savas sirasinda GearQuest acilamaz.")
        return
    end
    local f = EnsureMainFrame()
    if f:IsShown() then f:Hide() else f:Show() end
end

-- =================================================================
-- BAGIMSIZ MINIMAP BUTONU (AH Ekipman yaninda) + C PENCERE KISAYOLU
-- =================================================================
local function PositionMinimapButton(angle)
    if not minimapBtn or not _G.Minimap then return end
    local half = (_G.Minimap:GetWidth() or 140) / 2
    local radius = half + 5
    local rad = math.rad(angle or 279)
    minimapBtn:ClearAllPoints()
    minimapBtn:SetPoint("CENTER", _G.Minimap, "CENTER", math.cos(rad) * radius, math.sin(rad) * radius)
end

local function CreateMinimapButton()
    if minimapBtn or not _G.Minimap then return end

    local btn = CreateFrame("Button", "QuestGoToZGearQuestMinimapBtn", _G.Minimap, "BackdropTemplate")
    btn:SetSize(28, 28)
    btn:SetFrameStrata("MEDIUM")
    btn:SetFrameLevel(8)
    btn:SetBackdrop({
        bgFile = WHITE_TEX,
        edgeFile = WHITE_TEX,
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    btn:SetBackdropColor(0.07, 0.05, 0.14, 0.92)
    btn:SetBackdropBorderColor(0.72, 0.48, 1.0, 0.92)

    local icon = btn:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", 2, -2)
    icon:SetPoint("BOTTOMRIGHT", -2, 2)
    icon:SetTexture("Interface\\Icons\\INV_Sword_39")
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    local hl = btn:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.22)

    local dragging = false
    btn:RegisterForDrag("LeftButton")
    btn:SetScript("OnDragStart", function(selfB)
        dragging = true
        selfB:SetScript("OnUpdate", function()
            if not dragging then return end
            local mx, my = _G.Minimap:GetCenter()
            if not mx then return end
            local scale = UIParent:GetEffectiveScale()
            local cx, cy = GetCursorPosition()
            cx, cy = cx / scale, cy / scale
            local ang = math.deg(math.atan2(cy - my, cx - mx))
            if ang < 0 then ang = ang + 360 end
            if ns.db then ns.db.gearQuestMinimapAngle = ang end
            PositionMinimapButton(ang)
        end)
    end)
    btn:SetScript("OnDragStop", function(selfB)
        dragging = false
        selfB:SetScript("OnUpdate", nil)
    end)
    btn:SetScript("OnClick", function() GearQuest:Toggle() end)
    btn:SetScript("OnEnter", function(selfB)
        if not GameTooltip then return end
        GameTooltip:SetOwner(selfB, "ANCHOR_LEFT")
        GameTooltip:SetText("GearQuest — Zindan & Stat Puanli Av", 0.82, 0.65, 1.0)
        GameTooltip:AddLine("Sol tik: Zindan/AH stat yukseltme ekranini ac", 0.85, 0.90, 0.96)
        GameTooltip:AddLine("Surukle: Minimap kenarinda konum degistir", 0.65, 0.72, 0.82)
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)

    minimapBtn = btn
    PositionMinimapButton((ns.db and ns.db.gearQuestMinimapAngle) or 279)
end

local function EnsureCharQuickButton()
    if charQuickBtn then return charQuickBtn end
    charQuickBtn = CreateBtn(UIParent, 84, 20, "GearQuest", function()
        GearQuest:Toggle()
    end)
    charQuickBtn:SetBackdropBorderColor(0.72, 0.48, 1.0, 0.90)
    charQuickBtn.label:SetTextColor(0.88, 0.74, 1.0)
    charQuickBtn:SetFrameStrata("HIGH")
    charQuickBtn:Hide()
    return charQuickBtn
end

function GearQuest:RefreshButtons()
    local show = (not ns.db) or (ns.db.showGearQuestBtn ~= false)
    if minimapBtn then minimapBtn:SetShown(show) end
    if not show and charQuickBtn then charQuickBtn:Hide() end
end

local evFrame = CreateFrame("Frame")
evFrame:RegisterEvent("BAG_UPDATE_DELAYED")
evFrame:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
evFrame:RegisterEvent("GET_ITEM_INFO_RECEIVED")
evFrame:SetScript("OnEvent", function(_, event)
    if event == "BAG_UPDATE_DELAYED" then
        CheckBagsForHuntedItems()
    elseif event == "PLAYER_EQUIPMENT_CHANGED" then
        if mainFrame and mainFrame:IsShown() then GearQuest:RefreshAll() end
    elseif event == "GET_ITEM_INFO_RECEIVED" then
        if mainFrame and mainFrame:IsShown() and not itemRefreshQueued then
            itemRefreshQueued = true
            if _G.C_Timer and type(_G.C_Timer.After) == "function" then
                _G.C_Timer.After(0.25, function()
                    itemRefreshQueued = false
                    if mainFrame and mainFrame:IsShown() then GearQuest:RefreshAll() end
                end)
            else
                itemRefreshQueued = false
            end
        end
    end
end)

ns:RegisterCallback("PLAYER_LOGIN", function()
    CreateMinimapButton()
    GearQuest:RefreshButtons()

    if type(_G.CharacterFrame) == "table" and type(_G.CharacterFrame.HookScript) == "function" then
        _G.CharacterFrame:HookScript("OnShow", function()
            if ns:IsInCombat() or (ns.db and ns.db.showGearQuestBtn == false) then return end
            local qb = EnsureCharQuickButton()
            qb:ClearAllPoints()
            qb:SetPoint("BOTTOMRIGHT", _G.CharacterFrame, "TOPRIGHT", -132, 2)
            qb:Show()
        end)
        _G.CharacterFrame:HookScript("OnHide", function()
            if charQuickBtn then charQuickBtn:Hide() end
        end)
    end

    if type(_G.TooltipDataProcessor) == "table" and type(_G.TooltipDataProcessor.AddTooltipPostCall) == "function"
        and _G.Enum and _G.Enum.TooltipDataType and _G.Enum.TooltipDataType.Item then
        pcall(_G.TooltipDataProcessor.AddTooltipPostCall, _G.Enum.TooltipDataType.Item, AppendStatUpgradeToTooltip)
    end
end)

ns:RegisterCallback("CONFIG_CHANGED", function()
    GearQuest:RefreshButtons()
end)
