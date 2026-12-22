local _, ns = ...

local GearAdvisor = {}
ns.GearAdvisor = GearAdvisor

local FONT_MAIN = "Fonts\\ARIALN.TTF"
local WHITE_TEX = "Interface\\Buttons\\WHITE8X8"

local mainFrame = nil
local minimapBtn = nil
local ahScanBtn = nil
local charQuickBtn = nil
local slotButtons = {}
local listRows = {}
local tradeRows = {}
local handFilterBtns = {}
local subFilterBtns = {}
local statFilterBtns = {}
local classPrefBtns = {}
local activeTab = "gear" -- "gear" veya "trade"
local showClassPrefs = false
local tradeFilter = "all" -- "all", "vendor", "flip"
local tradeSort = "profit" -- "profit" veya "pct"
local selectedSlotID = 5 -- Varsayilan: Chest
local minLvlFilter = 1
local maxLvlFilter = 80
local minQualityFilter = 2 -- 0=All, 2=Uncommon+, 3=Rare+, 4=Epic+
local armorTypeFilter = "CLASS" -- "CLASS", "ALL", 1=Cloth, 2=Leather, 3=Mail, 4=Plate
local searchQuery = ""
local selectedStats = {} -- Coklu efsun/stat secimi: { STA = true, STR = true, ... }
local itemStatCache = {} -- link -> { STA = 12, STR = 10, ... }
local weaponHandFilter = "ALL" -- "ALL", "1H", "2H", "MAINHAND", "OFFHAND", "RANGED", "SHIELD", "HOLDABLE"
local weaponSubFilter = -1 -- -1 = All Types, >=0 = weapon subClassID
local onlyUpgradesFilter = false
local filterInitialized = false

local scanActive = false
local scanMode = nil -- "browse" veya "replicate"
local scanTicker = nil
local scanIndex = 0
local scanTotal = 0
local scanPending = nil
local scanMarketPending = nil
local browseQueue = nil
local browseQueueIdx = 0
local browseResultsCaptured = 0
local browseLastProcessedIdx = 0
local auctImportTicker = nil
local pendingItemByID = {}
local auctionatorHooked = false
local itemRefreshPending = false

-- 16 Ekipman Slotu: Sol (8) ve Sag (8) duzeni (C ekrani gibi)
local SLOT_DEFS = {
    -- Sol sutun
    { slotID = 1,  side = "L", row = 1, name = "Kafa",      equipLocs = { INVTYPE_HEAD = true },      emptyTex = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Head" },
    { slotID = 2,  side = "L", row = 2, name = "Boyun",     equipLocs = { INVTYPE_NECK = true },      emptyTex = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Neck" },
    { slotID = 3,  side = "L", row = 3, name = "Omuz",      equipLocs = { INVTYPE_SHOULDER = true },  emptyTex = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Shoulder" },
    { slotID = 15, side = "L", row = 4, name = "Pelerin",   equipLocs = { INVTYPE_CLOAK = true },     emptyTex = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Chest" },
    { slotID = 5,  side = "L", row = 5, name = "Gogus",     equipLocs = { INVTYPE_CHEST = true, INVTYPE_ROBE = true }, emptyTex = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Chest" },
    { slotID = 9,  side = "L", row = 6, name = "Bilek",     equipLocs = { INVTYPE_WRIST = true },     emptyTex = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Wrists" },
    { slotID = 10, side = "L", row = 7, name = "Eldiven",   equipLocs = { INVTYPE_HAND = true },      emptyTex = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Hands" },
    { slotID = 16, side = "L", row = 8, name = "Ana Silah", isWeaponSlot = true, equipLocs = { INVTYPE_WEAPON = true, INVTYPE_2HWEAPON = true, INVTYPE_WEAPONMAINHAND = true, INVTYPE_RANGED = true, INVTYPE_RANGEDRIGHT = true }, emptyTex = "Interface\\PaperDoll\\UI-PaperDoll-Slot-MainHand" },

    -- Sag sutun
    { slotID = 6,  side = "R", row = 1, name = "Kemer",     equipLocs = { INVTYPE_WAIST = true },     emptyTex = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Waist" },
    { slotID = 7,  side = "R", row = 2, name = "Pantolon",  equipLocs = { INVTYPE_LEGS = true },      emptyTex = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Legs" },
    { slotID = 8,  side = "R", row = 3, name = "Bot",       equipLocs = { INVTYPE_FEET = true },      emptyTex = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Feet" },
    { slotID = 11, side = "R", row = 4, name = "Yuzuk 1",   equipLocs = { INVTYPE_FINGER = true },    emptyTex = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Finger" },
    { slotID = 12, side = "R", row = 5, name = "Yuzuk 2",   equipLocs = { INVTYPE_FINGER = true },    emptyTex = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Finger" },
    { slotID = 13, side = "R", row = 6, name = "Trinket 1", equipLocs = { INVTYPE_TRINKET = true },   emptyTex = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Trinket" },
    { slotID = 14, side = "R", row = 7, name = "Trinket 2", equipLocs = { INVTYPE_TRINKET = true },   emptyTex = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Trinket" },
    { slotID = 17, side = "R", row = 8, name = "Ikincil",   isOffhandSlot = true, equipLocs = { INVTYPE_WEAPON = true, INVTYPE_WEAPONOFFHAND = true, INVTYPE_SHIELD = true, INVTYPE_HOLDABLE = true }, emptyTex = "Interface\\PaperDoll\\UI-PaperDoll-Slot-SecondaryHand" },
}

local SLOT_BY_ID = {}
for i = 1, #SLOT_DEFS do
    SLOT_BY_ID[SLOT_DEFS[i].slotID] = SLOT_DEFS[i]
end

-- Silah alt siniflari (classID=2) -> WoW resmi terimleri ve el kategorisi
local WEAPON_SUBCLASS_INFO = {
    [0]  = { name = "One-Handed Axes",   short = "1H Axe",     hand = "1H",     order = 1 },
    [4]  = { name = "One-Handed Maces",  short = "1H Mace",    hand = "1H",     order = 2 },
    [7]  = { name = "One-Handed Swords", short = "1H Sword",   hand = "1H",     order = 3 },
    [15] = { name = "Daggers",           short = "Dagger",     hand = "1H",     order = 4 },
    [13] = { name = "Fist Weapons",      short = "Fist",       hand = "1H",     order = 5 },
    [9]  = { name = "Warglaives",        short = "Warglaive",  hand = "1H",     order = 6 },
    [1]  = { name = "Two-Handed Axes",   short = "2H Axe",     hand = "2H",     order = 7 },
    [5]  = { name = "Two-Handed Maces",  short = "2H Mace",    hand = "2H",     order = 8 },
    [8]  = { name = "Two-Handed Swords", short = "2H Sword",   hand = "2H",     order = 9 },
    [6]  = { name = "Polearms",          short = "Polearm",    hand = "2H",     order = 10 },
    [10] = { name = "Staves",            short = "Staff",      hand = "2H",     order = 11 },
    [2]  = { name = "Bows",              short = "Bow",        hand = "RANGED", order = 12 },
    [3]  = { name = "Guns",              short = "Gun",        hand = "RANGED", order = 13 },
    [18] = { name = "Crossbows",         short = "Crossbow",   hand = "RANGED", order = 14 },
    [19] = { name = "Wands",             short = "Wand",       hand = "RANGED", order = 15 },
}

local ARMOR_SUBCLASS_NAMES = {
    [1] = "Cloth",
    [2] = "Leather",
    [3] = "Mail",
    [4] = "Plate",
    [6] = "Shield",
}

-- Coklu secilebilir Efsun / Stat tanimlari (Blizzard GetItemStats anahtarlari + arama takma adlari)
local STAT_DEFS = {
    { key = "STA",   label = "STA",   w = 40, modKeys = { "ITEM_MOD_STAMINA_SHORT" },                                             aliases = { "sta", "stam", "stamina", "dayaniklilik", "can" } },
    { key = "STR",   label = "STR",   w = 40, modKeys = { "ITEM_MOD_STRENGTH_SHORT" },                                            aliases = { "str", "strength", "guc" } },
    { key = "AGI",   label = "AGI",   w = 40, modKeys = { "ITEM_MOD_AGILITY_SHORT" },                                             aliases = { "agi", "agility", "cevik", "ceviklik" } },
    { key = "INT",   label = "INT",   w = 38, modKeys = { "ITEM_MOD_INTELLECT_SHORT" },                                           aliases = { "int", "intellect", "zeka" } },
    { key = "SPI",   label = "SPI",   w = 38, modKeys = { "ITEM_MOD_SPIRIT_SHORT" },                                              aliases = { "spi", "spirit", "ruh" } },
    { key = "CRIT",  label = "CRIT",  w = 44, modKeys = { "ITEM_MOD_CRIT_RATING_SHORT", "ITEM_MOD_CRIT_MELEE_RATING_SHORT", "ITEM_MOD_CRIT_RANGED_RATING_SHORT", "ITEM_MOD_CRIT_SPELL_RATING_SHORT" }, aliases = { "crit", "krit", "kritik" } },
    { key = "HASTE", label = "HASTE", w = 50, modKeys = { "ITEM_MOD_HASTE_RATING_SHORT", "ITEM_MOD_HASTE_MELEE_RATING_SHORT", "ITEM_MOD_HASTE_RANGED_RATING_SHORT", "ITEM_MOD_HASTE_SPELL_RATING_SHORT" }, aliases = { "haste", "hiz" } },
    { key = "MAST",  label = "MAST",  w = 46, modKeys = { "ITEM_MOD_MASTERY_RATING_SHORT" },                                      aliases = { "mast", "mastery", "ustalik" } },
    { key = "VERS",  label = "VERS",  w = 46, modKeys = { "ITEM_MOD_VERSATILITY" },                                               aliases = { "vers", "versatility", "cokyon" } },
}

local STAT_ALIAS_TO_KEY = {}
for i = 1, #STAT_DEFS do
    local sd = STAT_DEFS[i]
    for j = 1, #sd.aliases do
        STAT_ALIAS_TO_KEY[sd.aliases[j]] = sd.key
    end
end

local function GetCachedItemStats(item)
    if type(item) ~= "table" then return nil end
    local ref = item.link or (item.id and ("item:" .. tostring(item.id)))
    if not ns:IsSafeString(ref) then return nil end

    local cached = itemStatCache[ref]
    if cached ~= nil then
        return cached
    end

    local ok, raw = ns:TrySafeC("C_Item", "GetItemStats", ref)
    if not ok or type(raw) ~= "table" then
        ok, raw = ns:SafeGlobal("GetItemStats", ref)
    end
    if not (ok and type(raw) == "table") then
        -- Esya henuz cache'e dusmemisse tekrar denenebilmesi icin bos tablo dondur ama cache'leme
        return {}
    end

    local parsed = {}
    local hasAny = false
    for i = 1, #STAT_DEFS do
        local sd = STAT_DEFS[i]
        local total = 0
        for j = 1, #sd.modKeys do
            local v = raw[sd.modKeys[j]]
            if ns:IsSafeNumber(v) and v > 0 then
                total = total + math.floor(v + 0.5)
            end
        end
        if total > 0 then
            parsed[sd.key] = total
            hasAny = true
        end
    end

    if hasAny then
        itemStatCache[ref] = parsed
    end
    return parsed
end

local function HasAnySelectedStat()
    for _, v in pairs(selectedStats) do
        if v then return true end
    end
    return false
end

local function ItemMatchesSelectedStats(item)
    if not HasAnySelectedStat() then return true end
    local stats = GetCachedItemStats(item)
    if type(stats) ~= "table" then return false end
    for statKey, active in pairs(selectedStats) do
        if active and not (stats[statKey] and stats[statKey] > 0) then
            return false
        end
    end
    return true
end

-- Arama kutusundaki her kelimeyi hem esya adinda hem de esyanin efsunlarinda (orn: "sta + str") arar
local function ItemMatchesSearchQuery(item, qLow)
    if not qLow or qLow == "" then return true end
    local nameLow = string.lower(item.name or "")
    local stats = nil

    for token in qLow:gmatch("[^%s,+;]+") do
        if token ~= "" then
            local matched = nameLow:find(token, 1, true) ~= nil
            if not matched then
                local statKey = STAT_ALIAS_TO_KEY[token]
                if statKey then
                    stats = stats or GetCachedItemStats(item)
                    if type(stats) == "table" and stats[statKey] and stats[statKey] > 0 then
                        matched = true
                    end
                end
            end
            if not matched then
                return false
            end
        end
    end
    return true
end

local function FormatItemStatSummary(item)
    local stats = GetCachedItemStats(item)
    if type(stats) ~= "table" then return "" end
    local parts = {}
    local anySel = HasAnySelectedStat()
    -- Once secili efsunlari goster, secili yoksa ilk 2 temel efsunu goster
    for i = 1, #STAT_DEFS do
        local k = STAT_DEFS[i].key
        local v = stats[k]
        if v and v > 0 then
            if (not anySel) or selectedStats[k] then
                table.insert(parts, string.format("+%d %s", v, STAT_DEFS[i].label))
                if not anySel and #parts >= 2 then break end
                if anySel and #parts >= 3 then break end
            end
        end
    end
    if #parts == 0 then return "" end
    return "  |cff5ce6a0" .. table.concat(parts, " ") .. "|r"
end

-- Siniflara gore giyilebilir zirh (classID=4: 1=Cloth, 2=Leather, 3=Mail, 4=Plate, 6=Shield)
-- ve silah alt siniflari (classID=2) + el/ikincil yetenekleri
local CLASS_RULES = {
    WARRIOR     = { label = "Warrior",      can1H = true, can2H = true,  canRanged = false, canDualWield = true,  canShield = true,  canHoldable = false, armorHigh = { [4] = true, [6] = true }, armorLow = { [3] = true, [4] = true, [6] = true }, weapons = { [0]=true,[1]=true,[4]=true,[5]=true,[6]=true,[7]=true,[8]=true,[10]=true,[13]=true,[15]=true } },
    PALADIN     = { label = "Paladin",      can1H = true, can2H = true,  canRanged = false, canDualWield = false, canShield = true,  canHoldable = true,  armorHigh = { [4] = true, [6] = true }, armorLow = { [3] = true, [4] = true, [6] = true }, weapons = { [0]=true,[1]=true,[4]=true,[5]=true,[6]=true,[7]=true,[8]=true } },
    DEATHKNIGHT = { label = "Death Knight", can1H = true, can2H = true,  canRanged = false, canDualWield = true,  canShield = false, canHoldable = false, armorHigh = { [4] = true },             armorLow = { [4] = true },                         weapons = { [0]=true,[1]=true,[4]=true,[5]=true,[6]=true,[7]=true,[8]=true } },
    HUNTER      = { label = "Hunter",       can1H = true, can2H = true,  canRanged = true,  canDualWield = true,  canShield = false, canHoldable = false, armorHigh = { [3] = true },             armorLow = { [2] = true, [3] = true },             weapons = { [0]=true,[1]=true,[2]=true,[3]=true,[6]=true,[7]=true,[8]=true,[10]=true,[13]=true,[15]=true,[18]=true } },
    SHAMAN      = { label = "Shaman",       can1H = true, can2H = true,  canRanged = false, canDualWield = true,  canShield = true,  canHoldable = true,  armorHigh = { [3] = true, [6] = true }, armorLow = { [2] = true, [3] = true, [6] = true }, weapons = { [0]=true,[1]=true,[4]=true,[5]=true,[10]=true,[13]=true,[15]=true } },
    EVOKER      = { label = "Evoker",       can1H = true, can2H = true,  canRanged = false, canDualWield = false, canShield = false, canHoldable = true,  armorHigh = { [3] = true },             armorLow = { [3] = true },                         weapons = { [0]=true,[1]=true,[4]=true,[5]=true,[7]=true,[8]=true,[10]=true,[13]=true,[15]=true } },
    ROGUE       = { label = "Rogue",        can1H = true, can2H = false, canRanged = false, canDualWield = true,  canShield = false, canHoldable = false, armorHigh = { [2] = true },             armorLow = { [2] = true },                         weapons = { [0]=true,[4]=true,[7]=true,[13]=true,[15]=true } },
    DRUID       = { label = "Druid",        can1H = true, can2H = true,  canRanged = false, canDualWield = false, canShield = false, canHoldable = true,  armorHigh = { [2] = true },             armorLow = { [2] = true },                         weapons = { [4]=true,[5]=true,[6]=true,[10]=true,[13]=true,[15]=true } },
    MONK        = { label = "Monk",         can1H = true, can2H = true,  canRanged = false, canDualWield = true,  canShield = false, canHoldable = true,  armorHigh = { [2] = true },             armorLow = { [2] = true },                         weapons = { [0]=true,[4]=true,[6]=true,[7]=true,[10]=true,[13]=true } },
    DEMONHUNTER = { label = "Demon Hunter", can1H = true, can2H = false, canRanged = false, canDualWield = true,  canShield = false, canHoldable = false, armorHigh = { [2] = true },             armorLow = { [2] = true },                         weapons = { [0]=true,[7]=true,[9]=true,[13]=true } },
    MAGE        = { label = "Mage",         can1H = true, can2H = true,  canRanged = true,  canDualWield = false, canShield = false, canHoldable = true,  armorHigh = { [1] = true },             armorLow = { [1] = true },                         weapons = { [7]=true,[10]=true,[15]=true,[19]=true } },
    PRIEST      = { label = "Priest",       can1H = true, can2H = true,  canRanged = true,  canDualWield = false, canShield = false, canHoldable = true,  armorHigh = { [1] = true },             armorLow = { [1] = true },                         weapons = { [4]=true,[10]=true,[15]=true,[19]=true } },
    WARLOCK     = { label = "Warlock",      can1H = true, can2H = true,  canRanged = true,  canDualWield = false, canShield = false, canHoldable = true,  armorHigh = { [1] = true },             armorLow = { [1] = true },                         weapons = { [7]=true,[10]=true,[15]=true,[19]=true } },
}

local UNIVERSAL_ARMOR_LOCS = {
    INVTYPE_NECK = true,
    INVTYPE_CLOAK = true,
    INVTYPE_FINGER = true,
    INVTYPE_TRINKET = true,
    INVTYPE_HOLDABLE = true,
}

local function GetPlayerClassInfo()
    local okCls, className, classFile = ns:SafeGlobal("UnitClass", "player")
    if okCls and ns:IsSafeString(classFile) and CLASS_RULES[classFile] then
        local c = (_G.RAID_CLASS_COLORS and _G.RAID_CLASS_COLORS[classFile]) or nil
        return classFile, CLASS_RULES[classFile], (ns:IsSafeString(className) and className) or CLASS_RULES[classFile].label,
            (c and c.r) or 0.45, (c and c.g) or 0.85, (c and c.b) or 1.0
    end
    return "WARRIOR", CLASS_RULES.WARRIOR, "Warrior", 0.78, 0.61, 0.43
end

-- Her sinif icin SavedVariables'ta saklanan ozel silah/ikincil tercihleri
local function GetClassPrefs(reset)
    local classFile, rule = GetPlayerClassInfo()
    if type(_G.QuestGoToZDB) ~= "table" then
        return {
            allow1H = rule.can1H,
            allow2H = rule.can2H,
            allowRanged = rule.canRanged,
            allowOffhand1H = rule.canDualWield,
            allowShield = rule.canShield,
            allowHoldable = rule.canHoldable,
            disabledWeapons = {},
        }
    end
    _G.QuestGoToZDB.classGearPrefs = _G.QuestGoToZDB.classGearPrefs or {}
    local p = _G.QuestGoToZDB.classGearPrefs[classFile]
    if reset or type(p) ~= "table" then
        p = {
            allow1H = rule.can1H,
            allow2H = rule.can2H,
            allowRanged = rule.canRanged,
            allowOffhand1H = rule.canDualWield,
            allowShield = rule.canShield,
            allowHoldable = rule.canHoldable,
            disabledWeapons = {},
        }
        _G.QuestGoToZDB.classGearPrefs[classFile] = p
    end
    if type(p.disabledWeapons) ~= "table" then p.disabledWeapons = {} end
    if p.allow1H == nil then p.allow1H = rule.can1H end
    if p.allow2H == nil then p.allow2H = rule.can2H end
    if p.allowRanged == nil then p.allowRanged = rule.canRanged end
    if p.allowOffhand1H == nil then p.allowOffhand1H = rule.canDualWield end
    if p.allowShield == nil then p.allowShield = rule.canShield end
    if p.allowHoldable == nil then p.allowHoldable = rule.canHoldable end
    return p
end

local function GetSortedClassWeapons(rule)
    local list = {}
    if not rule or type(rule.weapons) ~= "table" then return list end
    for subID, allowed in pairs(rule.weapons) do
        if allowed and WEAPON_SUBCLASS_INFO[subID] then
            table.insert(list, { id = subID, info = WEAPON_SUBCLASS_INFO[subID] })
        end
    end
    table.sort(list, function(a, b)
        return (a.info.order or 99) < (b.info.order or 99)
    end)
    return list
end

local function GetItemHandCategory(item)
    if type(item) ~= "table" then return nil end
    local loc = item.equipLoc
    if loc == "INVTYPE_2HWEAPON" then return "2H" end
    if loc == "INVTYPE_WEAPON" or loc == "INVTYPE_WEAPONMAINHAND" or loc == "INVTYPE_WEAPONOFFHAND" then return "1H" end
    if loc == "INVTYPE_RANGED" or loc == "INVTYPE_RANGEDRIGHT" then return "RANGED" end
    if loc == "INVTYPE_SHIELD" then return "SHIELD" end
    if loc == "INVTYPE_HOLDABLE" then return "HOLDABLE" end
    local wInfo = (item.classID == 2) and WEAPON_SUBCLASS_INFO[item.subClassID] or nil
    return wInfo and wInfo.hand or nil
end

local function GetItemTypeBadge(item)
    if type(item) ~= "table" then return "" end
    if item.classID == 2 then
        local wInfo = WEAPON_SUBCLASS_INFO[item.subClassID]
        if wInfo then return wInfo.short end
        local h = GetItemHandCategory(item)
        if h == "2H" then return "Two-Hand" end
        if h == "1H" then return "One-Hand" end
        if h == "RANGED" then return "Ranged" end
        return "Weapon"
    elseif item.classID == 4 then
        if item.equipLoc == "INVTYPE_SHIELD" then return "Shield" end
        if item.equipLoc == "INVTYPE_HOLDABLE" then return "Off-Hand" end
        if item.equipLoc == "INVTYPE_CLOAK" then return "Back" end
        if item.equipLoc == "INVTYPE_NECK" then return "Neck" end
        if item.equipLoc == "INVTYPE_FINGER" then return "Finger" end
        if item.equipLoc == "INVTYPE_TRINKET" then return "Trinket" end
        return ARMOR_SUBCLASS_NAMES[item.subClassID] or "Armor"
    end
    return ""
end

local function StyleFont(fs, size, r, g, b)
    fs:SetFont(FONT_MAIN, size or 12, "")
    fs:SetShadowOffset(1, -1)
    fs:SetShadowColor(0, 0, 0, 1)
    if r then fs:SetTextColor(r, g, b) end
end

local function GetRealmCacheKey()
    local okR, rName = ns:SafeGlobal("GetNormalizedRealmName")
    if not (okR and ns:IsSafeString(rName) and rName ~= "") then
        okR, rName = ns:SafeGlobal("GetRealmName")
    end
    local okF, fac = ns:SafeGlobal("UnitFactionGroup", "player")
    return ((okR and ns:IsSafeString(rName) and rName) or "Realm") .. "-" .. ((okF and ns:IsSafeString(fac) and fac) or "Any")
end

local function GetAHStore(create)
    if type(_G.QuestGoToZDB) ~= "table" then return nil end
    if create then
        _G.QuestGoToZDB.ahCache = _G.QuestGoToZDB.ahCache or {}
    end
    if type(_G.QuestGoToZDB.ahCache) ~= "table" then return nil end
    local key = GetRealmCacheKey()
    if create then
        _G.QuestGoToZDB.ahCache[key] = _G.QuestGoToZDB.ahCache[key] or { t = 0, items = {} }
    end
    return _G.QuestGoToZDB.ahCache[key]
end

local function FormatGold(copper)
    copper = math.floor(tonumber(copper) or 0)
    if copper <= 0 then return "-" end
    local g = math.floor(copper / 10000)
    local s = math.floor((copper % 10000) / 100)
    local c = copper % 100
    if g > 0 then
        return string.format("|cffffd700%dg|r |cffc7c7cf%ds|r", g, s)
    elseif s > 0 then
        return string.format("|cffc7c7cf%ds|r |cffeda55f%dc|r", s, c)
    end
    return string.format("|cffeda55f%dc|r", c)
end

local function FormatAge(ts)
    if not ts or ts <= 0 then return "Henuz taranmadi" end
    local okT, now = ns:SafeGlobal("time")
    if not (okT and ns:IsSafeNumber(now)) then return "Tarandi" end
    local diff = math.max(0, now - ts)
    if diff < 60 then return "Az once" end
    if diff < 3600 then return string.format("%d dk once", math.floor(diff / 60)) end
    return string.format("%d sa once", math.floor(diff / 3600))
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

local function GetSafeItemLevel(link)
    if not ns:IsSafeString(link) then return 0 end
    local ok, lvl = ns:TrySafeC("C_Item", "GetDetailedItemLevelInfo", link)
    if not ok then
        ok, lvl = ns:SafeGlobal("GetDetailedItemLevelInfo", link)
    end
    if ok and ns:IsSafeNumber(lvl) and lvl > 0 then
        return math.floor(lvl)
    end
    return 0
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
        }
    end
    return nil
end

local function IsItemUsableForPlayer(item, slotID, ignoreArmorTypeRule)
    if type(item) ~= "table" then return false end
    local _, rule = GetPlayerClassInfo()
    local okLvl, pLvl = ns:SafeGlobal("UnitLevel", "player")
    local level = (okLvl and ns:IsSafeNumber(pLvl)) and pLvl or 60
    if not rule then return true end
    local prefs = GetClassPrefs(false)

    if item.classID == 4 then
        if item.equipLoc == "INVTYPE_SHIELD" then
            return rule.canShield and prefs.allowShield == true
        end
        if item.equipLoc == "INVTYPE_HOLDABLE" then
            return prefs.allowHoldable == true
        end
        if UNIVERSAL_ARMOR_LOCS[item.equipLoc] then
            return true
        end
        if ignoreArmorTypeRule then
            return true
        end
        local allowed = (level < 40) and rule.armorLow or rule.armorHigh
        if allowed[item.subClassID] == true then
            return true
        end
        -- 40+ Plate/Mail siniflari icin alt zirh (orn. Mail/Leather) de giyilebilir
        if rule.armorLow and rule.armorLow[item.subClassID] == true then
            return true
        end
        return false
    elseif item.classID == 2 then
        if rule.weapons[item.subClassID] ~= true then
            return false
        end
        if prefs.disabledWeapons and prefs.disabledWeapons[item.subClassID] then
            return false
        end
        local hand = GetItemHandCategory(item)
        if slotID == 17 then
            return rule.canDualWield and prefs.allowOffhand1H == true and hand == "1H"
        end
        if hand == "2H" then
            return rule.can2H and prefs.allow2H == true
        elseif hand == "RANGED" then
            return rule.canRanged and prefs.allowRanged == true
        elseif hand == "1H" then
            return rule.can1H and prefs.allow1H == true
        end
        return true
    end
    return false
end

-- Belirli bir slot icin AH'deki uygun yukseltmeleri (veya tum uygun esyalari) getir
local function GetUpgradesForSlot(slotID, onlyHigherIlvl, applyInteractiveFilters)
    local store = GetAHStore(false)
    if not store or type(store.items) ~= "table" then
        return {}
    end
    local def = SLOT_BY_ID[slotID]
    if not def then return {} end

    local eq = GetEquippedSlotInfo(slotID)
    local curIlvl = (eq and eq.ilvl) or 0
    local results = {}
    local qLow = (applyInteractiveFilters and searchQuery and searchQuery ~= "") and string.lower(searchQuery) or nil
    local isArmorSlot = not (slotID == 16 or slotID == 17 or slotID == 2 or slotID == 15 or slotID == 11 or slotID == 12 or slotID == 13 or slotID == 14)

    for _, item in pairs(store.items) do
        if type(item) == "table" and def.equipLocs[item.equipLoc] then
            local req = item.reqLvl or 0
            local qual = item.quality or 1
            local levelOk = (req <= maxLvlFilter) and (req >= minLvlFilter or (req == 0 and minLvlFilter <= 1))
            local ignoreArmorRule = applyInteractiveFilters and isArmorSlot and (armorTypeFilter == "ALL" or type(armorTypeFilter) == "number")
            if levelOk
                and qual >= minQualityFilter
                and IsItemUsableForPlayer(item, slotID, ignoreArmorRule) then

                local passInteractive = true
                if applyInteractiveFilters then
                    if qLow and not ItemMatchesSearchQuery(item, qLow) then
                        passInteractive = false
                    end
                    if passInteractive and not ItemMatchesSelectedStats(item) then
                        passInteractive = false
                    end
                    if passInteractive and isArmorSlot and type(armorTypeFilter) == "number" then
                        if item.classID ~= 4 or item.subClassID ~= armorTypeFilter then
                            passInteractive = false
                        end
                    end
                    if passInteractive and (slotID == 16 or slotID == 17) then
                        if weaponHandFilter ~= "ALL" then
                            local hand = GetItemHandCategory(item)
                            if weaponHandFilter == "MAINHAND" then
                                if item.equipLoc ~= "INVTYPE_WEAPONMAINHAND" and item.equipLoc ~= "INVTYPE_WEAPON" then
                                    passInteractive = false
                                end
                            elseif weaponHandFilter == "OFFHAND" then
                                if item.equipLoc ~= "INVTYPE_WEAPONOFFHAND" and item.equipLoc ~= "INVTYPE_WEAPON" then
                                    passInteractive = false
                                end
                            elseif hand ~= weaponHandFilter then
                                passInteractive = false
                            end
                        end
                        if passInteractive and weaponSubFilter >= 0 then
                            if item.classID ~= 2 or item.subClassID ~= weaponSubFilter then
                                passInteractive = false
                            end
                        end
                    end
                end

                if passInteractive and ((not onlyHigherIlvl) or ((item.ilvl or 0) > curIlvl)) then
                    table.insert(results, item)
                end
            end
        end
    end

    local sortMode = (ns.db and ns.db.gearSortMode) or "price_asc"
    table.sort(results, function(a, b)
        local ap = a.price or 0
        local bp = b.price or 0
        local ai = a.ilvl or 0
        local bi = b.ilvl or 0
        if sortMode == "price" or sortMode == "price_asc" then
            if ap ~= bp then return ap < bp end
            if ai ~= bi then return ai > bi end
        elseif sortMode == "price_desc" then
            if ap ~= bp then return ap > bp end
            if ai ~= bi then return ai > bi end
        else
            if ai ~= bi then return ai > bi end
            if ap ~= bp then return ap < bp end
        end
        if (a.reqLvl or 0) ~= (b.reqLvl or 0) then
            return (a.reqLvl or 0) > (b.reqLvl or 0)
        end
        return (a.name or "") < (b.name or "")
    end)

    return results
end

-- =================================================================
-- AH TARAMA MOTORU (Canli C_AuctionHouse.SendBrowseQuery + Auctionator Entegrasyonu)
-- =================================================================
local scanToken = 0

local function IsAuctionatorLoaded()
    return type(_G.Auctionator) == "table"
        and (type(_G.Auctionator.API) == "table" or type(_G.Auctionator.Database) == "table")
end

-- Auctionator fiyat veritabanindan piyasa referansi (API v1 + canli Database + SavedVariables)
local function GetAuctionatorMarketPrice(itemID, itemLink)
    if type(_G.Auctionator) == "table" and type(_G.Auctionator.API) == "table" and type(_G.Auctionator.API.v1) == "table" then
        local api = _G.Auctionator.API.v1
        if ns:IsSafeString(itemLink) and type(api.GetAuctionPriceByItemLink) == "function" then
            local ok, p = pcall(api.GetAuctionPriceByItemLink, "QuestGoToZ", itemLink)
            if ok and ns:IsSafeNumber(p) and p > 0 then return p end
        end
        if ns:IsSafeNumber(itemID) and type(api.GetAuctionPriceByItemID) == "function" then
            local ok, p = pcall(api.GetAuctionPriceByItemID, "QuestGoToZ", itemID)
            if ok and ns:IsSafeNumber(p) and p > 0 then return p end
        end
    end
    if type(_G.Auctionator) == "table" and type(_G.Auctionator.Database) == "table" and type(_G.Auctionator.Database.db) == "table" then
        local entry = _G.Auctionator.Database.db[tostring(itemID)]
        if type(entry) == "table" and ns:IsSafeNumber(entry.m) and entry.m > 0 then
            return entry.m
        end
    end
    if type(_G.AUCTIONATOR_PRICE_DATABASE) ~= "table" then return nil end
    local idStr = tostring(itemID)
    for realmK, realmTbl in pairs(_G.AUCTIONATOR_PRICE_DATABASE) do
        if type(realmTbl) == "table" and realmK ~= "__dbversion" then
            local entry = realmTbl[idStr]
            if type(entry) == "table" and ns:IsSafeNumber(entry.m) and entry.m > 0 then
                return entry.m
            end
        end
    end
    return nil
end

local function ComputeTradeDeals(marketMap)
    local deals = {}
    if type(marketMap) ~= "table" then return deals end

    for itemID, m in pairs(marketMap) do
        local buy = m.min1 or 0
        if buy > 0 then
            -- 1) Risksiz Vendor Kari (NPC satis fiyati > AH alis fiyati)
            local sellP = m.sellPrice or 0
            if sellP > buy then
                local prof = sellP - buy
                if prof >= 10 then
                    table.insert(deals, {
                        id = itemID,
                        kind = "vendor",
                        name = m.name,
                        link = m.link,
                        icon = m.icon,
                        quality = m.quality or 1,
                        buy = buy,
                        sell = sellP,
                        profit = prof,
                        pct = math.floor((prof / buy) * 100),
                        listings = m.count or 1,
                    })
                end
            -- 2) Piyasa Alti Flip (2. en ucuz ilana veya Auctionator ortalamasina gore %15+ net kar)
            elseif (m.min2 and m.min2 > 0) and (m.count or 0) >= 2 then
                local refSell = m.min2
                local auctP = GetAuctionatorMarketPrice(itemID)
                if auctP and auctP > 0 and auctP < refSell then
                    refSell = auctP
                end
                local afterCut = math.floor(refSell * 0.95) -- %5 AH kesintisi dusulur
                local prof = afterCut - buy
                local pct = math.floor((prof / buy) * 100)
                if prof >= 1000 and pct >= 15 then -- en az 10s net kar ve %15 marj
                    table.insert(deals, {
                        id = itemID,
                        kind = "flip",
                        name = m.name,
                        link = m.link,
                        icon = m.icon,
                        quality = m.quality or 1,
                        buy = buy,
                        sell = refSell,
                        profit = prof,
                        pct = pct,
                        listings = m.count or 2,
                    })
                end
            end
        end
    end

    table.sort(deals, function(a, b)
        if a.profit ~= b.profit then return a.profit > b.profit end
        return a.pct > b.pct
    end)

    -- En iyi 120 firsati sakla (SavedVariables sismesin)
    if #deals > 120 then
        for i = #deals, 121, -1 do
            deals[i] = nil
        end
    end
    return deals
end

local function FinishScan(msgOverride)
    if scanTicker then
        scanTicker:Cancel()
        scanTicker = nil
    end
    scanActive = false
    scanMode = nil
    browseQueue = nil
    browseQueueIdx = 0
    if scanPending then
        local cnt = 0
        for _ in pairs(scanPending) do cnt = cnt + 1 end
        local deals = ComputeTradeDeals(scanMarketPending)
        if cnt > 0 or #deals > 0 then
            local store = GetAHStore(true)
            if store then
                local okT, now = ns:SafeGlobal("time")
                store.t = (okT and ns:IsSafeNumber(now)) and now or 0
                store.items = scanPending
                store.deals = deals
                store.source = IsAuctionatorLoaded() and "AH + Auctionator" or "AH"
            end
            ns:Print(string.format("AH taramasi bitti: %d ekipman, %d ticaret firsati bulundu.", cnt, #deals))
        elseif msgOverride then
            ns:Print(msgOverride)
        end
        scanPending = nil
        scanMarketPending = nil
    elseif msgOverride then
        ns:Print(msgOverride)
    end
    if ahScanBtn and ahScanBtn.label then
        ahScanBtn.label:SetText("AH Tara (Frkn)")
    end
    if mainFrame and mainFrame:IsShown() then
        GearAdvisor:RefreshAll()
    end
end

-- Varyant anahtari ile tek bir ekipman kaydini tabloya ekler (random enchant/suffix kaybetmeden)
-- Performans: Toplu ice aktarmada RequestLoadItemDataByID cagrilmaz (sunucu/UI donmasini onler)
local function UpsertGearEntry(targetTable, itemID, price, opts)
    if not (type(targetTable) == "table" and ns:IsSafeNumber(itemID) and itemID > 0 and ns:IsSafeNumber(price) and price > 0) then
        return false
    end
    local okInst, _, _, _, equipLoc, instIcon, classID, subClassID
    if _G.C_Item and type(_G.C_Item.GetItemInfoInstant) == "function" then
        okInst, _, _, _, equipLoc, instIcon, classID, subClassID = pcall(_G.C_Item.GetItemInfoInstant, itemID)
    elseif type(_G.GetItemInfoInstant) == "function" then
        okInst, _, _, _, equipLoc, instIcon, classID, subClassID = pcall(_G.GetItemInfoInstant, itemID)
    end
    if not (okInst and (classID == 2 or classID == 4) and type(equipLoc) == "string" and equipLoc ~= "") then
        return false
    end

    opts = opts or {}
    local itemRef = (type(opts.link) == "string" and opts.link ~= "") and opts.link or ("item:" .. itemID)
    local okInfo, iName, iLink, iQual, iLvl, reqLvl
    if _G.C_Item and type(_G.C_Item.GetItemInfo) == "function" then
        okInfo, iName, iLink, iQual, iLvl, reqLvl = pcall(_G.C_Item.GetItemInfo, itemRef)
    elseif type(_G.GetItemInfo) == "function" then
        okInfo, iName, iLink, iQual, iLvl, reqLvl = pcall(_G.GetItemInfo, itemRef)
    end

    local finalLink = (okInfo and type(iLink) == "string") and iLink or itemRef
    local finalName = (type(opts.name) == "string" and opts.name ~= "") and opts.name
        or ((okInfo and type(iName) == "string") and iName)
        or ("Item #" .. itemID)
    if type(opts.suffixLabel) == "string" and opts.suffixLabel ~= "" and not finalName:find(opts.suffixLabel, 1, true) then
        finalName = finalName .. " " .. opts.suffixLabel
    end

    local finalQual = (type(opts.quality) == "number" and opts.quality >= 0) and opts.quality
        or ((okInfo and type(iQual) == "number") and iQual)
        or 2
    local realIlvl = (type(opts.itemLevel) == "number" and opts.itemLevel > 0) and math.floor(opts.itemLevel)
        or ((okInfo and type(iLvl) == "number" and iLvl > 0) and math.floor(iLvl))
        or 0
    if realIlvl <= 0 and okInfo and type(iLink) == "string" then
        realIlvl = GetSafeItemLevel(finalLink)
    end
    local finalReq = (okInfo and type(reqLvl) == "number" and reqLvl >= 0) and reqLvl
        or (type(opts.reqLvl) == "number" and opts.reqLvl or 0)

    local variantKey = opts.variantKey
    if type(variantKey) ~= "string" or variantKey == "" then
        variantKey = tostring(itemID) .. ":" .. tostring(opts.itemSuffix or 0) .. ":" .. tostring(realIlvl or 0)
    end

    local existing = targetTable[variantKey]
    if not existing or price < existing.price then
        local entry = {
            id = itemID,
            key = variantKey,
            link = finalLink,
            name = finalName,
            icon = opts.icon or instIcon or "Interface\\Icons\\INV_Misc_QuestionMark",
            quality = finalQual,
            ilvl = realIlvl or 0,
            reqLvl = finalReq,
            equipLoc = equipLoc,
            classID = classID,
            subClassID = (type(subClassID) == "number") and subClassID or 0,
            price = price,
            qty = opts.qty or 1,
            fromAuctionator = opts.fromAuctionator or false,
        }
        targetTable[variantKey] = entry
        if entry.ilvl <= 0 or entry.name:sub(1, 6) == "Item #" then
            local bucket = pendingItemByID[itemID]
            if not bucket then
                bucket = {}
                pendingItemByID[itemID] = bucket
            end
            bucket[variantKey] = entry
        end
        return (existing == nil)
    end
    return false
end

-- Auctionator DB anahtarindan (12345, gr:12345:suffix, g:12345:ilvl) itemID ve varyant bilgisini cikarir
local function ParseAuctionatorDBKey(rawKey)
    if type(rawKey) ~= "string" then
        rawKey = tostring(rawKey or "")
    end
    local first = rawKey:sub(1, 2)
    if first == "p:" then return nil, nil, nil, nil end
    if first == "gr" then
        local idStr, suffix = rawKey:match("^gr:(%d+):(.+)$")
        if idStr then return tonumber(idStr), suffix, nil, rawKey end
        return nil, nil, nil, nil
    elseif first == "g:" then
        local gId, gIlvl = rawKey:match("^g:(%d+):(%d+)$")
        if gId then return tonumber(gId), nil, tonumber(gIlvl), rawKey end
        return nil, nil, nil, nil
    end
    local plainId = rawKey:match("^(%d+)$")
    if plainId then
        return tonumber(plainId), nil, nil, rawKey
    end
    return nil, nil, nil, nil
end

-- SIFIR DONMALI ASENKRON AUCTIONATOR ICE AKTARICI (Her karede maks 4 ms CPU butcesi)
local function TryImportExternalAHData(silent)
    if auctImportTicker then
        auctImportTicker:Cancel()
        auctImportTicker = nil
    end

    local sourceTbl = nil
    if type(_G.Auctionator) == "table" and type(_G.Auctionator.Database) == "table" and type(_G.Auctionator.Database.db) == "table" then
        sourceTbl = _G.Auctionator.Database.db
    elseif type(_G.AUCTIONATOR_PRICE_DATABASE) == "table" then
        for realmK, realmTbl in pairs(_G.AUCTIONATOR_PRICE_DATABASE) do
            if type(realmTbl) == "table" and realmK ~= "__dbversion" then
                sourceTbl = realmTbl
                break
            end
        end
    end

    if type(sourceTbl) ~= "table" then
        if not silent then
            ns:Print("Auctionator veritabani bulunamadi. AH acip Auctionator Full Scan veya 'AH Tara' yapin.")
        end
        return 0
    end

    local imported = {}
    local count = 0
    local scanned = 0
    local lastKey = nil
    wipe(pendingItemByID)

    if mainFrame and mainFrame.scanStatusText then
        mainFrame.scanStatusText:SetText("Auctionator okunuyor...")
    end

    local function ProcessChunk()
        local startMs = (type(_G.debugprofilestop) == "function") and _G.debugprofilestop() or 0
        local processedInChunk = 0

        while processedInChunk < 300 do
            local k, v = next(sourceTbl, lastKey)
            if k == nil then
                -- Tamamlandi!
                if auctImportTicker then
                    auctImportTicker:Cancel()
                    auctImportTicker = nil
                end
                if count > 0 then
                    local store = GetAHStore(true)
                    if store then
                        local okT, now = ns:SafeGlobal("time")
                        store.t = (okT and ns:IsSafeNumber(now)) and now or 0
                        store.items = imported
                        store.source = "Auctionator"
                    end
                    if not silent then
                        ns:Print(string.format("Auctionator senkronize edildi: %d ekipman yuklendi.", count))
                    end
                elseif not silent then
                    ns:Print("Auctionator veritabaninda ekipman bulunamadi.")
                end
                if mainFrame and mainFrame:IsShown() then
                    GearAdvisor:RefreshAll()
                end
                return
            end

            lastKey = k
            scanned = scanned + 1
            processedInChunk = processedInChunk + 1

            local price = (type(v) == "table" and v.m) or nil
            if type(price) == "number" and price > 0 then
                local itemID, suffixLabel, gIlvl, varKey = ParseAuctionatorDBKey(k)
                if itemID then
                    if UpsertGearEntry(imported, itemID, price, {
                        variantKey = varKey,
                        suffixLabel = suffixLabel,
                        itemLevel = gIlvl,
                        fromAuctionator = true,
                    }) then
                        count = count + 1
                    end
                end
            end

            if startMs > 0 and (processedInChunk % 40 == 0) then
                if (_G.debugprofilestop() - startMs) >= 3.5 then
                    break
                end
            end
        end

        if mainFrame and mainFrame.scanStatusText then
            mainFrame.scanStatusText:SetText(string.format("Auctionator... (%d esya)", count))
        end
    end

    if _G.C_Timer and type(_G.C_Timer.NewTicker) == "function" then
        auctImportTicker = _G.C_Timer.NewTicker(0.01, ProcessChunk)
        return 1 -- Asenkron baslatildi
    else
        ProcessChunk()
        return count
    end
end

-- Canli C_AuctionHouse.SendBrowseQuery tarama motoru (AH acikken 15 dk beklemesiz, O(N) artimli)
local function ConsumeCurrentBrowseResults()
    local ah = _G.C_AuctionHouse
    if not (ah and type(ah.GetBrowseResults) == "function") then return end
    local okR, results = pcall(ah.GetBrowseResults)
    if not (okR and type(results) == "table") then return end

    local startIdx = browseLastProcessedIdx + 1
    if startIdx > #results then
        startIdx = 1
    end
    for i = startIdx, #results do
        local res = results[i]
        if type(res) == "table" and type(res.itemKey) == "table" then
            local ik = res.itemKey
            local itemID = ik.itemID
            local price = res.minPrice
            if ns:IsSafeNumber(itemID) and itemID > 0 and ns:IsSafeNumber(price) and price > 0 then
                local keyInfo = nil
                if type(ah.GetItemKeyInfo) == "function" then
                    local okKI, ki = pcall(ah.GetItemKeyInfo, ik)
                    if okKI and type(ki) == "table" then keyInfo = ki end
                end
                local iSuffix = ns:IsSafeNumber(ik.itemSuffix) and ik.itemSuffix or 0
                local iLvl = ns:IsSafeNumber(ik.itemLevel) and ik.itemLevel or 0
                local varKey = string.format("%d:%d:%d", itemID, iSuffix, iLvl)
                local link = (keyInfo and ns:IsSafeString(keyInfo.appearanceLink)) and keyInfo.appearanceLink or ("item:" .. itemID)

                local added = UpsertGearEntry(scanPending, itemID, price, {
                    variantKey = varKey,
                    itemSuffix = iSuffix,
                    itemLevel = iLvl,
                    name = keyInfo and keyInfo.itemName or nil,
                    icon = keyInfo and keyInfo.iconFileID or nil,
                    quality = keyInfo and keyInfo.quality or nil,
                    link = link,
                    qty = ns:IsSafeNumber(res.totalQuantity) and res.totalQuantity or 1,
                })
                if added then
                    browseResultsCaptured = browseResultsCaptured + 1
                end

                -- Ticaret/Kar analizi icin piyasa haritasina da ekle
                if scanMarketPending then
                    local m = scanMarketPending[itemID]
                    if not m then
                        local okInfoM, iNameM, iLinkM, iQualM, _, _, _, _, _, _, iIconM, sellPrice = ns:TrySafeC("C_Item", "GetItemInfo", link)
                        scanMarketPending[itemID] = {
                            min1 = price,
                            min2 = nil,
                            count = ns:IsSafeNumber(res.totalQuantity) and res.totalQuantity or 1,
                            name = (keyInfo and ns:IsSafeString(keyInfo.itemName)) and keyInfo.itemName or ((okInfoM and ns:IsSafeString(iNameM)) and iNameM) or ("Item #" .. itemID),
                            link = (okInfoM and ns:IsSafeString(iLinkM)) and iLinkM or link,
                            icon = (keyInfo and keyInfo.iconFileID) or (okInfoM and iIconM) or "Interface\\Icons\\INV_Misc_QuestionMark",
                            quality = (keyInfo and ns:IsSafeNumber(keyInfo.quality)) and keyInfo.quality or ((okInfoM and ns:IsSafeNumber(iQualM)) and iQualM) or 1,
                            sellPrice = (okInfoM and ns:IsSafeNumber(sellPrice)) and sellPrice or 0,
                        }
                    elseif price < m.min1 then
                        m.min2 = m.min1
                        m.min1 = price
                        m.count = m.count + (ns:IsSafeNumber(res.totalQuantity) and res.totalQuantity or 1)
                    end
                end
            end
        end
    end
    browseLastProcessedIdx = #results

    if ahScanBtn and ahScanBtn.label then
        ahScanBtn.label:SetText(string.format("Taraniyor (%d)", browseResultsCaptured))
    end
    if mainFrame and mainFrame.scanStatusText then
        local stepLbl = (browseQueue and browseQueue[browseQueueIdx] and browseQueue[browseQueueIdx].label) or "AH"
        mainFrame.scanStatusText:SetText(string.format("%s taraniyor... (%d esya)", stepLbl, browseResultsCaptured))
    end
end

local function SendNextBrowseStep()
    if not (scanActive and scanMode == "browse" and type(browseQueue) == "table") then return end
    local ahOpen = (_G.AuctionHouseFrame and _G.AuctionHouseFrame:IsShown())
    if not ahOpen then
        FinishScan("AH penceresi kapatildi — tarama tamamlandi.")
        return
    end
    browseQueueIdx = browseQueueIdx + 1
    browseLastProcessedIdx = 0
    local step = browseQueue[browseQueueIdx]
    if not step then
        FinishScan("AH'de uygun ekipman bulunamadi.")
        return
    end

    local ah = _G.C_AuctionHouse
    if mainFrame and mainFrame.scanStatusText then
        mainFrame.scanStatusText:SetText(string.format("%s taraniyor... (%d)", step.label, browseResultsCaptured))
    end
    pcall(ah.SendBrowseQuery, {
        searchString = "",
        sorts = {},
        filters = {},
        itemClassFilters = { { classID = step.classID } },
    })
end

local function OnBrowseResultsEvent()
    if not (scanActive and scanMode == "browse") then return end
    ConsumeCurrentBrowseResults()
    local ah = _G.C_AuctionHouse
    local hasFull = true
    if ah and type(ah.HasFullBrowseResults) == "function" then
        local okF, full = pcall(ah.HasFullBrowseResults)
        if okF and ns:IsSafeBoolean(full) then
            hasFull = full
        end
    end
    if not hasFull and ah and type(ah.RequestMoreBrowseResults) == "function" then
        if _G.C_Timer and type(_G.C_Timer.After) == "function" then
            _G.C_Timer.After(0.15, function()
                if scanActive and scanMode == "browse" and _G.AuctionHouseFrame and _G.AuctionHouseFrame:IsShown() then
                    pcall(ah.RequestMoreBrowseResults)
                end
            end)
        else
            pcall(ah.RequestMoreBrowseResults)
        end
    else
        if _G.C_Timer and type(_G.C_Timer.After) == "function" then
            _G.C_Timer.After(0.25, SendNextBrowseStep)
        else
            SendNextBrowseStep()
        end
    end
end

local function StartLiveBrowseScan()
    local ah = _G.C_AuctionHouse
    if not (ah and type(ah.SendBrowseQuery) == "function") then return false end

    scanToken = scanToken + 1
    local myToken = scanToken
    if scanTicker then scanTicker:Cancel(); scanTicker = nil end
    scanActive = true
    scanMode = "browse"
    scanPending = {}
    scanMarketPending = {}
    browseResultsCaptured = 0
    browseQueueIdx = 0
    browseQueue = {
        { classID = 4, label = "Armor" },
        { classID = 2, label = "Weapons" },
    }

    if ahScanBtn and ahScanBtn.label then
        ahScanBtn.label:SetText("AH Taraniyor...")
    end
    if mainFrame and mainFrame.scanStatusText then
        mainFrame.scanStatusText:SetText("Canli AH taraniyor...")
    end
    ns:Print("Canli AH taramasi baslatildi (Armor + Weapons)...")
    SendNextBrowseStep()

    -- 25 sn guvenlik zaman asimi (takili kalmasin)
    if _G.C_Timer and type(_G.C_Timer.After) == "function" then
        _G.C_Timer.After(25, function()
            if myToken == scanToken and scanActive and scanMode == "browse" then
                FinishScan("AH taramasi tamamlandi.")
            end
        end)
    end
    return true
end

local function ProcessScanBatch()
    local okRun, err = pcall(function()
        local ah = _G.C_AuctionHouse
        if not (ah and type(ah.GetReplicateItemInfo) == "function") then
            FinishScan()
            return
        end

        local batchEnd = math.min(scanTotal, scanIndex + 600)
        for i = scanIndex, batchEnd - 1 do
            local ok, name, texture, stackCount, quality, _, repLevel, _, _, _, buyout, _, _, _, _, _, _, itemID = pcall(ah.GetReplicateItemInfo, i)
            if ok and ns:IsSafeNumber(itemID) and itemID > 0 and ns:IsSafeNumber(buyout) and buyout > 0 then
                local cnt = (ns:IsSafeNumber(stackCount) and stackCount > 0) and stackCount or 1
                local unitPrice = math.floor(buyout / cnt)
                local okL, link = pcall(ah.GetReplicateItemLink, i)
                local itemRef = (okL and ns:IsSafeString(link)) and link or ("item:" .. itemID)

                -- 1) Ticaret / Kar analizi icin tum urunlerin en ucuz 2 birim fiyatini topla
                if scanMarketPending and unitPrice > 0 then
                    local m = scanMarketPending[itemID]
                    if not m then
                        local okInfoM, iNameM, iLinkM, iQualM, _, _, _, _, _, _, iIconM, sellPrice = ns:TrySafeC("C_Item", "GetItemInfo", itemRef)
                        if not okInfoM then
                            okInfoM, iNameM, iLinkM, iQualM, _, _, _, _, _, _, iIconM, sellPrice = ns:SafeGlobal("GetItemInfo", itemRef)
                        end
                        m = {
                            min1 = unitPrice,
                            min2 = nil,
                            count = 1,
                            name = (okInfoM and ns:IsSafeString(iNameM)) and iNameM or (ns:IsSafeString(name) and name) or ("Esya #" .. itemID),
                            link = (okInfoM and ns:IsSafeString(iLinkM)) and iLinkM or itemRef,
                            icon = (okInfoM and iIconM) or texture or "Interface\\Icons\\INV_Misc_QuestionMark",
                            quality = (okInfoM and ns:IsSafeNumber(iQualM)) and iQualM or (ns:IsSafeNumber(quality) and quality or 1),
                            sellPrice = (okInfoM and ns:IsSafeNumber(sellPrice)) and sellPrice or 0,
                        }
                        scanMarketPending[itemID] = m
                    else
                        m.count = m.count + 1
                        if unitPrice < m.min1 then
                            m.min2 = m.min1
                            m.min1 = unitPrice
                        elseif not m.min2 or unitPrice < m.min2 then
                            m.min2 = unitPrice
                        end
                    end
                end

                -- 2) Ekipman yukseltme icin tum giyilebilir esyalari topla (random suffix varyantlariyla)
                if ns:IsSafeNumber(quality) and quality >= 1 then
                    UpsertGearEntry(scanPending, itemID, buyout, {
                        variantKey = itemRef,
                        name = ns:IsSafeString(name) and name or nil,
                        icon = texture,
                        quality = quality,
                        reqLvl = ns:IsSafeNumber(repLevel) and repLevel or 0,
                        link = itemRef,
                    })
                end
            end
        end

        scanIndex = batchEnd
        local pct = (scanTotal > 0) and math.floor((scanIndex / scanTotal) * 100) or 100
        if ahScanBtn and ahScanBtn.label then
            ahScanBtn.label:SetText(string.format("Taraniyor %d%%", pct))
        end
        if mainFrame and mainFrame.scanStatusText then
            mainFrame.scanStatusText:SetText(string.format("AH Taraniyor... %d%%", pct))
        end

        if scanIndex >= scanTotal then
            FinishScan()
        end
    end)

    if not okRun then
        FinishScan("AH tarama hatasi: " .. tostring(err))
    end
end

local function BeginReadingReplicateData()
    local ah = _G.C_AuctionHouse
    if not (ah and type(ah.GetNumReplicateItems) == "function") then return end
    local okN, total = pcall(ah.GetNumReplicateItems)
    if not (okN and ns:IsSafeNumber(total) and total > 0) then return end

    scanToken = scanToken + 1
    if scanTicker then scanTicker:Cancel(); scanTicker = nil end
    scanActive = true
    scanIndex = 0
    scanTotal = total
    scanPending = {}
    scanMarketPending = {}

    if _G.C_Timer and type(_G.C_Timer.NewTicker) == "function" then
        scanTicker = _G.C_Timer.NewTicker(0.02, ProcessScanBatch)
    end
end

local function IsAHScanEnabled()
    return ns.db and ns.db.enableAHScan == true
end

function GearAdvisor:StartAHScan()
    if not IsAHScanEnabled() then
        ns:Print("AH tarama ozelligi kapali. Acmak icin /frkn -> Canta & Konfor -> 'AH Tarama Ozelligi' kutucugunu isaretleyin.")
        if mainFrame and mainFrame.scanStatusText then
            mainFrame.scanStatusText:SetText("AH tarama kapali")
        end
        return
    end
    if scanActive then
        ns:Print("AH taramasi zaten devam ediyor...")
        return
    end

    local ahOpen = (_G.AuctionHouseFrame and _G.AuctionHouseFrame:IsShown())
    if not ahOpen then
        ns:Print("AH taramasi sadece Auction House (Muzayede Evi) acikken yapilabilir.")
        if mainFrame and mainFrame.scanStatusText then
            mainFrame.scanStatusText:SetText("Once Auction House acin!")
        end
        return
    end

    local ah = _G.C_AuctionHouse

    -- 1) Modern Canli Browse Taramasi (15 dk beklemesiz, tum Armor + Weapons ve random suffix varyantlari)
    if ah and type(ah.SendBrowseQuery) == "function" then
        StartLiveBrowseScan()
        return
    end

    -- 2) Yedek: ReplicateItems (eski AH API'si varsa)
    if ah and type(ah.GetNumReplicateItems) == "function" then
        local okN, existingTotal = pcall(ah.GetNumReplicateItems)
        if okN and ns:IsSafeNumber(existingTotal) and existingTotal > 0 then
            ns:Print(string.format("AH listesi hazir (%d kayit), okunuyor...", existingTotal))
            BeginReadingReplicateData()
            return
        end
    end

    if ah and type(ah.ReplicateItems) == "function" then
        scanToken = scanToken + 1
        local myToken = scanToken
        if ahScanBtn and ahScanBtn.label then
            ahScanBtn.label:SetText("Sunucu bekleniyor...")
        end
        if mainFrame and mainFrame.scanStatusText then
            mainFrame.scanStatusText:SetText("AH sunucusu bekleniyor...")
        end
        ns:Print("AH taramasi istendi...")
        pcall(ah.ReplicateItems)

        if _G.C_Timer and type(_G.C_Timer.After) == "function" then
            _G.C_Timer.After(15, function()
                if myToken ~= scanToken or scanActive then return end
                local okN, lateTotal = pcall(ah.GetNumReplicateItems)
                if okN and ns:IsSafeNumber(lateTotal) and lateTotal > 0 then
                    BeginReadingReplicateData()
                    return
                end
                local imp = TryImportExternalAHData(true)
                if imp > 0 then
                    FinishScan(string.format("Auctionator veritabanindan %d ekipman yuklendi.", imp))
                else
                    FinishScan("AH sunucusu yanit vermedi. Biraz sonra tekrar deneyin.")
                end
            end)
        end
        return
    end

    local imp = TryImportExternalAHData(false)
    if imp > 0 then
        self:RefreshAll()
    else
        ns:Print("AH tarama API'si bulunamadi.")
    end
end

local function SetChipVisual(btn, active, r, g, b)
    r = r or 0.35
    g = g or 0.82
    b = b or 1.0
    btn._active = active and true or false
    btn._ar, btn._ag, btn._ab = r, g, b
    if active then
        btn:SetBackdropColor(r * 0.24, g * 0.24, b * 0.24, 0.92)
        btn:SetBackdropBorderColor(r, g, b, 0.90)
        btn.label:SetTextColor(math.min(1, r + 0.22), math.min(1, g + 0.22), math.min(1, b + 0.22))
    else
        btn:SetBackdropColor(0.08, 0.11, 0.17, 0.82)
        btn:SetBackdropBorderColor(1.0, 1.0, 1.0, 0.14)
        btn.label:SetTextColor(0.72, 0.78, 0.88)
    end
end

local function CreateActionBtn(parent, w, h, label, onClick)
    local btn = CreateFrame("Button", nil, parent, "BackdropTemplate")
    btn:SetSize(w, h)
    btn:SetBackdrop({
        bgFile = WHITE_TEX,
        edgeFile = WHITE_TEX,
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    btn:SetBackdropColor(0.09, 0.13, 0.21, 0.90)
    btn:SetBackdropBorderColor(1.0, 1.0, 1.0, 0.18)

    local fs = btn:CreateFontString(nil, "OVERLAY")
    StyleFont(fs, 11, 0.92, 0.95, 1.0)
    fs:SetPoint("CENTER", btn, "CENTER", 0, 0)
    fs:SetText(label)
    btn.label = fs

    btn:SetScript("OnEnter", function(selfBtn)
        if selfBtn._active then
            selfBtn:SetBackdropColor((selfBtn._ar or 0.35) * 0.34, (selfBtn._ag or 0.82) * 0.34, (selfBtn._ab or 1.0) * 0.34, 0.98)
            selfBtn:SetBackdropBorderColor(selfBtn._ar or 0.35, selfBtn._ag or 0.82, selfBtn._ab or 1.0, 1.0)
        else
            selfBtn:SetBackdropColor(0.15, 0.22, 0.34, 0.96)
            selfBtn:SetBackdropBorderColor(0.45, 0.82, 1.0, 0.72)
        end
    end)
    btn:SetScript("OnLeave", function(selfBtn)
        if selfBtn._active ~= nil then
            SetChipVisual(selfBtn, selfBtn._active, selfBtn._ar, selfBtn._ag, selfBtn._ab)
        else
            selfBtn:SetBackdropColor(0.09, 0.13, 0.21, 0.90)
            selfBtn:SetBackdropBorderColor(1.0, 1.0, 1.0, 0.18)
        end
    end)
    btn:SetScript("OnClick", onClick)
    return btn
end

local function CreateCleanInput(parent, w, h, numeric, maxChars, placeholder)
    local boxBg = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    boxBg:SetSize(w, h)
    boxBg:SetBackdrop({
        bgFile = WHITE_TEX,
        edgeFile = WHITE_TEX,
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    boxBg:SetBackdropColor(0.04, 0.06, 0.10, 0.95)
    boxBg:SetBackdropBorderColor(1.0, 1.0, 1.0, 0.18)

    local eb = CreateFrame("EditBox", nil, boxBg)
    eb:SetPoint("TOPLEFT", boxBg, "TOPLEFT", 5, -1)
    eb:SetPoint("BOTTOMRIGHT", boxBg, "BOTTOMRIGHT", -5, 1)
    eb:SetFont(FONT_MAIN, 11, "")
    eb:SetTextColor(0.95, 0.97, 1.0)
    eb:SetAutoFocus(false)
    if numeric then eb:SetNumeric(true) end
    if maxChars then eb:SetMaxLetters(maxChars) end

    if placeholder then
        local ph = eb:CreateFontString(nil, "OVERLAY")
        StyleFont(ph, 10, 0.48, 0.54, 0.64)
        ph:SetPoint("LEFT", eb, "LEFT", 1, 0)
        ph:SetText(placeholder)
        eb.placeholder = ph
        eb:SetScript("OnTextChanged", function(selfE)
            if selfE.placeholder then
                selfE.placeholder:SetShown((selfE:GetText() or "") == "")
            end
        end)
    end

    eb:SetScript("OnEditFocusGained", function()
        boxBg:SetBackdropBorderColor(0.42, 0.82, 1.0, 0.85)
    end)
    eb:SetScript("OnEditFocusLost", function()
        boxBg:SetBackdropBorderColor(1.0, 1.0, 1.0, 0.18)
    end)
    eb:SetScript("OnEscapePressed", function(selfE) selfE:ClearFocus() end)

    eb.bg = boxBg
    return eb, boxBg
end

-- Modern Koyu Cam ComboBox (Dropdown) Bileseni
local activeComboMenu = nil
local comboMenuRows = {}

local function CloseComboMenu()
    if activeComboMenu then
        activeComboMenu:Hide()
        activeComboMenu._owner = nil
    end
end

local function OpenComboMenu(ownerBtn, options, currentVal, onSelect)
    if not activeComboMenu then
        local menu = CreateFrame("Frame", "QuestGoToZComboMenu", UIParent, "BackdropTemplate")
        menu:SetFrameStrata("TOOLTIP")
        menu:SetFrameLevel(100)
        menu:SetClampedToScreen(true)
        menu:SetBackdrop({
            bgFile = WHITE_TEX,
            edgeFile = WHITE_TEX,
            edgeSize = 1,
            insets = { left = 1, right = 1, top = 1, bottom = 1 },
        })
        menu:SetBackdropColor(0.04, 0.065, 0.115, 0.98)
        menu:SetBackdropBorderColor(0.42, 0.80, 1.0, 0.72)
        menu:EnableMouse(true)

        -- Disari tiklaninca kapatmak icin gorunmez arka katman
        local catcher = CreateFrame("Button", nil, menu)
        catcher:SetFrameStrata("TOOLTIP")
        catcher:SetFrameLevel(99)
        catcher:SetAllPoints(UIParent)
        catcher:SetScript("OnClick", CloseComboMenu)
        menu.catcher = catcher
        activeComboMenu = menu
    end

    if activeComboMenu:IsShown() and activeComboMenu._owner == ownerBtn then
        CloseComboMenu()
        return
    end

    local menu = activeComboMenu
    menu._owner = ownerBtn
    local menuW = math.max(ownerBtn:GetWidth() or 120, 136)
    local rowH = 20

    for i = 1, math.max(#options, #comboMenuRows) do
        local opt = options[i]
        local row = comboMenuRows[i]
        if opt then
            if not row then
                row = CreateFrame("Button", nil, menu, "BackdropTemplate")
                row:SetHeight(rowH)
                row:SetBackdrop({ bgFile = WHITE_TEX })
                local fs = row:CreateFontString(nil, "OVERLAY")
                StyleFont(fs, 11, 0.90, 0.94, 1.0)
                fs:SetPoint("LEFT", row, "LEFT", 8, 0)
                fs:SetPoint("RIGHT", row, "RIGHT", -8, 0)
                fs:SetJustifyH("LEFT")
                fs:SetWordWrap(false)
                row.label = fs
                comboMenuRows[i] = row
            end
            row:SetWidth(menuW - 4)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", menu, "TOPLEFT", 2, -2 - (i - 1) * rowH)
            local isSel = (opt.value == currentVal)
            row.label:SetText(opt.label)
            if isSel then
                row:SetBackdropColor(0.18, 0.42, 0.62, 0.88)
                row.label:SetTextColor(1.0, 0.90, 0.42)
            else
                row:SetBackdropColor(0, 0, 0, 0)
                row.label:SetTextColor(0.88, 0.92, 0.98)
            end
            row:SetScript("OnEnter", function(selfR)
                selfR:SetBackdropColor(0.14, 0.30, 0.48, 0.92)
            end)
            row:SetScript("OnLeave", function(selfR)
                if isSel then
                    selfR:SetBackdropColor(0.18, 0.42, 0.62, 0.88)
                else
                    selfR:SetBackdropColor(0, 0, 0, 0)
                end
            end)
            row:SetScript("OnClick", function()
                CloseComboMenu()
                if onSelect then onSelect(opt.value, opt.label) end
            end)
            row:Show()
        elseif row then
            row:Hide()
        end
    end

    menu:SetSize(menuW, #options * rowH + 4)
    menu:ClearAllPoints()
    menu:SetPoint("TOPLEFT", ownerBtn, "BOTTOMLEFT", 0, -2)
    menu:Show()
end

local function CreateComboBox(parent, w, h, getOptionsFn, getValueFn, onSelectFn)
    local btn = CreateFrame("Button", nil, parent, "BackdropTemplate")
    btn:SetSize(w, h)
    btn:SetBackdrop({
        bgFile = WHITE_TEX,
        edgeFile = WHITE_TEX,
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    btn:SetBackdropColor(0.06, 0.095, 0.16, 0.94)
    btn:SetBackdropBorderColor(0.42, 0.72, 0.98, 0.38)

    local lbl = btn:CreateFontString(nil, "OVERLAY")
    StyleFont(lbl, 11, 0.92, 0.95, 1.0)
    lbl:SetPoint("LEFT", btn, "LEFT", 7, 0)
    lbl:SetPoint("RIGHT", btn, "RIGHT", -16, 0)
    lbl:SetJustifyH("LEFT")
    lbl:SetWordWrap(false)
    btn.label = lbl

    local arrow = btn:CreateFontString(nil, "OVERLAY")
    StyleFont(arrow, 10, 0.55, 0.82, 1.0)
    arrow:SetPoint("RIGHT", btn, "RIGHT", -5, 0)
    arrow:SetText("v")
    btn.arrow = arrow

    btn:SetScript("OnEnter", function(selfB)
        selfB:SetBackdropColor(0.11, 0.17, 0.28, 0.98)
        selfB:SetBackdropBorderColor(0.48, 0.84, 1.0, 0.85)
    end)
    btn:SetScript("OnLeave", function(selfB)
        selfB:SetBackdropColor(0.06, 0.095, 0.16, 0.94)
        selfB:SetBackdropBorderColor(0.42, 0.72, 0.98, 0.38)
    end)
    btn:SetScript("OnClick", function(selfB)
        local opts = getOptionsFn and getOptionsFn() or {}
        if #opts == 0 then return end
        local cur = getValueFn and getValueFn() or nil
        OpenComboMenu(selfB, opts, cur, onSelectFn)
    end)
    return btn
end

-- =================================================================
-- ANA PENCERE: Modern Dark-Slate UI + Sinifa Ozel Silah Filtreleri
-- =================================================================
local function EnsureMainFrame()
    if mainFrame then return mainFrame end

    local _, classRule, className, cr, cg, cb = GetPlayerClassInfo()

    local f = CreateFrame("Frame", "QuestGoToZGearAdvisorFrame", UIParent, "BackdropTemplate")
    f:SetSize(784, 556)
    f:SetPoint("CENTER")
    f:SetFrameStrata("HIGH")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(selfF)
        if not ns:IsInCombat() then selfF:StartMoving() end
    end)
    f:SetScript("OnDragStop", function(selfF) selfF:StopMovingOrSizing() end)

    f:SetBackdrop({
        bgFile = WHITE_TEX,
        edgeFile = WHITE_TEX,
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    f:SetBackdropColor(0.035, 0.05, 0.085, 0.96)
    f:SetBackdropBorderColor(1.0, 1.0, 1.0, 0.16)

    -- Ust sinif rengi vurgu seridi
    local accentBar = f:CreateTexture(nil, "OVERLAY")
    accentBar:SetHeight(2)
    accentBar:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    accentBar:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -1)
    accentBar:SetColorTexture(cr, cg, cb, 0.95)
    f.accentBar = accentBar

    -- Ust Baslik Seridi
    local headerBg = f:CreateTexture(nil, "ARTWORK")
    headerBg:SetHeight(34)
    headerBg:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -3)
    headerBg:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -3)
    headerBg:SetColorTexture(0.055, 0.08, 0.135, 0.92)

    local title = f:CreateFontString(nil, "OVERLAY")
    StyleFont(title, 14, 1.0, 0.88, 0.38)
    title:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -12)
    title:SetText("QuestGoToZ AH")

    local tabGearBtn = CreateActionBtn(f, 142, 22, "Ekipman Yukseltme", function()
        activeTab = "gear"
        GearAdvisor:RefreshAll()
    end)
    tabGearBtn:SetPoint("LEFT", title, "RIGHT", 16, 0)
    f.tabGearBtn = tabGearBtn

    local tabTradeBtn = CreateActionBtn(f, 130, 22, "AH Ticaret (Kar)", function()
        activeTab = "trade"
        showClassPrefs = false
        GearAdvisor:RefreshAll()
    end)
    tabTradeBtn:SetPoint("LEFT", tabGearBtn, "RIGHT", 6, 0)
    f.tabTradeBtn = tabTradeBtn

    -- Sinifa Ozel Ayar Butonu (ustte hizli erisim)
    local classPrefBtn = CreateActionBtn(f, 128, 22, (classRule.label or className) .. " Ayari", function()
        activeTab = "gear"
        showClassPrefs = not showClassPrefs
        GearAdvisor:RefreshAll()
    end)
    classPrefBtn:SetPoint("LEFT", tabTradeBtn, "RIGHT", 10, 0)
    f.classPrefBtn = classPrefBtn

    local closeBtn = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -3, -4)

    -- Ust Kontrol Cubugu (Level Araligi + Siralama + Kalite + +iLvl + AH Tara)
    local bar = CreateFrame("Frame", nil, f, "BackdropTemplate")
    f.gearBar = bar
    bar:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -43)
    bar:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, -43)
    bar:SetHeight(34)
    bar:SetBackdrop({
        bgFile = WHITE_TEX,
        edgeFile = WHITE_TEX,
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    bar:SetBackdropColor(0.06, 0.09, 0.145, 0.88)
    bar:SetBackdropBorderColor(1.0, 1.0, 1.0, 0.11)

    local lblLv = bar:CreateFontString(nil, "OVERLAY")
    StyleFont(lblLv, 11, 0.78, 0.84, 0.92)
    lblLv:SetPoint("LEFT", bar, "LEFT", 10, 0)
    lblLv:SetText("Lv:")

    local minBox, minBg = CreateCleanInput(bar, 34, 20, true, 3)
    minBg:SetPoint("LEFT", lblLv, "RIGHT", 5, 0)
    f.minBox = minBox

    local dash = bar:CreateFontString(nil, "OVERLAY")
    StyleFont(dash, 11, 0.65, 0.72, 0.82)
    dash:SetPoint("LEFT", minBg, "RIGHT", 4, 0)
    dash:SetText("-")

    local maxBox, maxBg = CreateCleanInput(bar, 34, 20, true, 3)
    maxBg:SetPoint("LEFT", dash, "RIGHT", 4, 0)
    f.maxBox = maxBox

    local function ApplyLevelInputs()
        local a = tonumber(minBox:GetText()) or 1
        local b = tonumber(maxBox:GetText()) or 80
        if a < 1 then a = 1 end
        if b < a then b = a end
        minLvlFilter, maxLvlFilter = a, b
        minBox:SetText(tostring(a))
        maxBox:SetText(tostring(b))
        GearAdvisor:RefreshAll()
    end
    minBox:SetScript("OnEnterPressed", function(s) s:ClearFocus(); ApplyLevelInputs() end)
    maxBox:SetScript("OnEnterPressed", function(s) s:ClearFocus(); ApplyLevelInputs() end)
    minBox:HookScript("OnEditFocusLost", ApplyLevelInputs)
    maxBox:HookScript("OnEditFocusLost", ApplyLevelInputs)

    local myLvBtn = CreateActionBtn(bar, 58, 20, "1 - Lv", function()
        local okL, pLvl = ns:SafeGlobal("UnitLevel", "player")
        local lv = (okL and ns:IsSafeNumber(pLvl) and pLvl > 0) and pLvl or 60
        minLvlFilter = 1
        maxLvlFilter = lv
        minBox:SetText(tostring(minLvlFilter))
        maxBox:SetText(tostring(maxLvlFilter))
        GearAdvisor:RefreshAll()
    end)
    myLvBtn:SetPoint("LEFT", maxBg, "RIGHT", 6, 0)

    local sortCombo = CreateComboBox(bar, 122, 20,
        function()
            return {
                { value = "price_asc",  label = "Price: Low -> High" },
                { value = "price_desc", label = "Price: High -> Low" },
                { value = "ilvl",       label = "iLvl: High -> Low" },
            }
        end,
        function()
            local cur = (ns.db and ns.db.gearSortMode) or "price_asc"
            if cur == "price" then return "price_asc" end
            return cur
        end,
        function(val)
            if ns.db then ns.db.gearSortMode = val end
            GearAdvisor:RefreshAll()
        end
    )
    sortCombo:SetPoint("LEFT", myLvBtn, "RIGHT", 6, 0)
    f.sortBtn = sortCombo

    local upgFilterBtn = CreateActionBtn(bar, 82, 20, "Only +iLvl", function()
        onlyUpgradesFilter = not onlyUpgradesFilter
        GearAdvisor:RefreshAll()
    end)
    upgFilterBtn:SetPoint("LEFT", sortCombo, "RIGHT", 6, 0)
    f.upgFilterBtn = upgFilterBtn

    local qualCombo = CreateComboBox(bar, 96, 20,
        function()
            return {
                { value = 0, label = "Quality: All" },
                { value = 2, label = "Uncommon+" },
                { value = 3, label = "Rare+" },
                { value = 4, label = "Epic+" },
            }
        end,
        function() return minQualityFilter end,
        function(val)
            minQualityFilter = val
            GearAdvisor:RefreshAll()
        end
    )
    qualCombo:SetPoint("LEFT", upgFilterBtn, "RIGHT", 6, 0)
    f.qualBtn = qualCombo

    local scanBtn = CreateActionBtn(bar, 72, 22, "AH Tara", function()
        GearAdvisor:StartAHScan()
    end)
    scanBtn:SetPoint("RIGHT", bar, "RIGHT", -8, 0)
    SetChipVisual(scanBtn, true, 0.25, 0.85, 0.50)
    f.scanBtn = scanBtn

    local scanStatus = bar:CreateFontString(nil, "OVERLAY")
    StyleFont(scanStatus, 10, 0.68, 0.76, 0.86)
    scanStatus:SetPoint("RIGHT", scanBtn, "LEFT", -8, 0)
    scanStatus:SetJustifyH("RIGHT")
    scanStatus:SetText("Henuz taranmadi")
    f.scanStatusText = scanStatus

    -- SOL PANEL: Karakter Ozeti + 3D Model + 16 Slot
    local leftPanel = CreateFrame("Frame", nil, f, "BackdropTemplate")
    f.leftPanel = leftPanel
    leftPanel:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -8)
    leftPanel:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 12, 12)
    leftPanel:SetWidth(322)
    leftPanel:SetBackdrop({
        bgFile = WHITE_TEX,
        edgeFile = WHITE_TEX,
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    leftPanel:SetBackdropColor(0.05, 0.075, 0.125, 0.86)
    leftPanel:SetBackdropBorderColor(1.0, 1.0, 1.0, 0.10)

    -- Karakter Ozet Cubugu (Isim, Ort. iLvl, Yukseltme Sayisi)
    local charBar = CreateFrame("Frame", nil, leftPanel, "BackdropTemplate")
    charBar:SetPoint("TOPLEFT", leftPanel, "TOPLEFT", 1, -1)
    charBar:SetPoint("TOPRIGHT", leftPanel, "TOPRIGHT", -1, -1)
    charBar:SetHeight(28)
    charBar:SetBackdrop({ bgFile = WHITE_TEX })
    charBar:SetBackdropColor(0.075, 0.105, 0.165, 0.85)

    local charSummaryTxt = charBar:CreateFontString(nil, "OVERLAY")
    StyleFont(charSummaryTxt, 11, cr, cg, cb)
    charSummaryTxt:SetPoint("LEFT", charBar, "LEFT", 10, 0)
    charSummaryTxt:SetJustifyH("LEFT")
    f.charSummaryTxt = charSummaryTxt

    local upgradeSummaryTxt = charBar:CreateFontString(nil, "OVERLAY")
    StyleFont(upgradeSummaryTxt, 10, 0.35, 1.0, 0.52)
    upgradeSummaryTxt:SetPoint("RIGHT", charBar, "RIGHT", -10, 0)
    upgradeSummaryTxt:SetJustifyH("RIGHT")
    f.upgradeSummaryTxt = upgradeSummaryTxt

    -- 3D Canli Karakter Modeli (TryOn destekli)
    local model = CreateFrame("DressUpModel", nil, leftPanel)
    model:SetPoint("TOPLEFT", leftPanel, "TOPLEFT", 72, -36)
    model:SetPoint("BOTTOMRIGHT", leftPanel, "BOTTOMRIGHT", -72, 34)
    model:EnableMouse(true)
    local rotDragging = false
    local rotLastX = 0
    model:SetScript("OnMouseDown", function(_, btn)
        if btn == "LeftButton" then
            rotDragging = true
            rotLastX = GetCursorPosition()
        end
    end)
    model:SetScript("OnMouseUp", function() rotDragging = false end)
    model:SetScript("OnUpdate", function(selfM)
        if not rotDragging then return end
        local curX = GetCursorPosition()
        local dx = curX - rotLastX
        rotLastX = curX
        if type(selfM.GetFacing) == "function" and type(selfM.SetFacing) == "function" then
            selfM:SetFacing((selfM:GetFacing() or 0) + dx * 0.015)
        end
    end)
    f.model = model

    local resetModelBtn = CreateActionBtn(leftPanel, 104, 20, "Modeli Sifirla", function()
        if f.model and type(f.model.SetUnit) == "function" then
            pcall(f.model.SetUnit, f.model, "player")
            if type(f.model.Dress) == "function" then pcall(f.model.Dress, f.model) end
        end
    end)
    resetModelBtn:SetPoint("BOTTOM", leftPanel, "BOTTOM", 0, 8)

    -- 16 Ekipman Slotu + Yanindaki Modern Yukseltme Oku
    for i = 1, #SLOT_DEFS do
        local def = SLOT_DEFS[i]
        local yOff = -36 - (def.row - 1) * 51

        local sBtn = CreateFrame("Button", nil, leftPanel, "BackdropTemplate")
        sBtn:SetSize(42, 42)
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
        sBtn:SetBackdropColor(0.06, 0.09, 0.14, 0.94)
        sBtn:SetBackdropBorderColor(1.0, 1.0, 1.0, 0.22)

        local icon = sBtn:CreateTexture(nil, "ARTWORK")
        icon:SetPoint("TOPLEFT", 2, -2)
        icon:SetPoint("BOTTOMRIGHT", -2, 2)
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        icon:SetTexture(def.emptyTex)
        sBtn.icon = icon

        -- iLvl pill arka plani
        local ilvlBg = sBtn:CreateTexture(nil, "OVERLAY")
        ilvlBg:SetPoint("BOTTOMRIGHT", sBtn, "BOTTOMRIGHT", -2, 2)
        ilvlBg:SetSize(24, 12)
        ilvlBg:SetColorTexture(0.02, 0.03, 0.06, 0.82)
        sBtn.ilvlBg = ilvlBg

        local ilvlTxt = sBtn:CreateFontString(nil, "OVERLAY")
        StyleFont(ilvlTxt, 10, 1.0, 0.92, 0.55)
        ilvlTxt:SetPoint("CENTER", ilvlBg, "CENTER", 0, 0)
        sBtn.ilvlTxt = ilvlTxt

        -- Secili slot altin cercevesi
        local sel = CreateFrame("Frame", nil, sBtn, "BackdropTemplate")
        sel:SetAllPoints(sBtn)
        sel:SetBackdrop({ edgeFile = WHITE_TEX, edgeSize = 2 })
        sel:SetBackdropBorderColor(1.0, 0.84, 0.20, 1.0)
        sel:Hide()
        sBtn.selBorder = sel

        -- Slotun yanindaki tiklanabilir YESIL YUKSELTME OKU
        local arrowBtn = CreateFrame("Button", nil, leftPanel, "BackdropTemplate")
        arrowBtn:SetSize(20, 22)
        if def.side == "L" then
            arrowBtn:SetPoint("LEFT", sBtn, "RIGHT", 3, 0)
        else
            arrowBtn:SetPoint("RIGHT", sBtn, "LEFT", -3, 0)
        end
        arrowBtn:SetBackdrop({
            bgFile = WHITE_TEX,
            edgeFile = WHITE_TEX,
            edgeSize = 1,
            insets = { left = 1, right = 1, top = 1, bottom = 1 },
        })
        arrowBtn:SetBackdropColor(0.06, 0.34, 0.17, 0.90)
        arrowBtn:SetBackdropBorderColor(0.25, 1.0, 0.45, 0.92)
        local aTxt = arrowBtn:CreateFontString(nil, "OVERLAY")
        StyleFont(aTxt, 11, 0.35, 1.0, 0.52)
        aTxt:SetPoint("CENTER", 0, 0)
        aTxt:SetText(def.side == "L" and ">" or "<")
        arrowBtn.txt = aTxt
        arrowBtn:Hide()
        sBtn.arrowBtn = arrowBtn

        local function OnSelectSlot()
            CloseComboMenu()
            selectedSlotID = def.slotID
            weaponHandFilter = "ALL"
            weaponSubFilter = -1
            armorTypeFilter = "CLASS"
            showClassPrefs = false
            GearAdvisor:RefreshAll()
        end
        sBtn:SetScript("OnClick", OnSelectSlot)
        arrowBtn:SetScript("OnClick", OnSelectSlot)

        sBtn:SetScript("OnEnter", function(selfBtn)
            if not GameTooltip then return end
            GameTooltip:SetOwner(selfBtn, "ANCHOR_RIGHT")
            local eq = GetEquippedSlotInfo(def.slotID)
            if eq and eq.link then
                pcall(GameTooltip.SetHyperlink, GameTooltip, eq.link)
            else
                GameTooltip:SetText(def.name .. " (Bos)", 0.85, 0.85, 0.85)
            end
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Tikla: AH yukseltmelerini listele", 0.35, 1.0, 0.50)
            GameTooltip:Show()
        end)
        sBtn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)

        arrowBtn:SetScript("OnEnter", function(selfBtn)
            if not GameTooltip then return end
            GameTooltip:SetOwner(selfBtn, "ANCHOR_RIGHT")
            GameTooltip:SetText(def.name .. " — AH Yukseltme Var!", 0.35, 1.0, 0.48)
            GameTooltip:AddLine("Tikla: Daha iyi AH esyalarini gor", 0.90, 0.94, 1.0)
            GameTooltip:Show()
        end)
        arrowBtn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)

        sBtn.def = def
        slotButtons[def.slotID] = sBtn
    end

    -- SAG PANEL: Secili Slotun AH Yukseltme Listesi + Dinamik Silah Siniflandirma Cubugu
    local rightPanel = CreateFrame("Frame", nil, f, "BackdropTemplate")
    f.rightPanel = rightPanel
    rightPanel:SetPoint("TOPLEFT", leftPanel, "TOPRIGHT", 8, 0)
    rightPanel:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -12, 12)
    rightPanel:SetBackdrop({
        bgFile = WHITE_TEX,
        edgeFile = WHITE_TEX,
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    rightPanel:SetBackdropColor(0.05, 0.075, 0.125, 0.86)
    rightPanel:SetBackdropBorderColor(1.0, 1.0, 1.0, 0.10)

    local listHdr = rightPanel:CreateFontString(nil, "OVERLAY")
    StyleFont(listHdr, 12, 1.0, 0.88, 0.38)
    listHdr:SetPoint("TOPLEFT", rightPanel, "TOPLEFT", 10, -8)
    listHdr:SetPoint("TOPRIGHT", rightPanel, "TOPRIGHT", -10, -8)
    listHdr:SetJustifyH("LEFT")
    f.listHdr = listHdr

    -- Arama + Maks Altin Satiri
    local searchRow = CreateFrame("Frame", nil, rightPanel)
    searchRow:SetPoint("TOPLEFT", rightPanel, "TOPLEFT", 8, -26)
    searchRow:SetPoint("TOPRIGHT", rightPanel, "TOPRIGHT", -8, -26)
    searchRow:SetHeight(24)
    f.searchRow = searchRow

    local searchBox, searchBg = CreateCleanInput(searchRow, 286, 20, false, 48, "Item name or stat (e.g. sta str)...")
    searchBg:SetPoint("LEFT", searchRow, "LEFT", 0, 0)
    searchBox:HookScript("OnTextChanged", function(selfE)
        local txt = selfE:GetText() or ""
        if txt ~= searchQuery then
            searchQuery = txt
            GearAdvisor:RefreshAll()
        end
    end)
    f.searchBox = searchBox

    local auctSyncBtn = CreateActionBtn(searchRow, 74, 20, "Auctionator", function()
        TryImportExternalAHData(false)
    end)
    auctSyncBtn:SetPoint("LEFT", searchBg, "RIGHT", 5, 0)
    f.auctSyncBtn = auctSyncBtn

    local clearFilterBtn = CreateActionBtn(searchRow, 46, 20, "Reset", function()
        CloseComboMenu()
        searchQuery = ""
        weaponHandFilter = "ALL"
        weaponSubFilter = -1
        armorTypeFilter = "CLASS"
        minQualityFilter = 2
        onlyUpgradesFilter = false
        wipe(selectedStats)
        searchBox:SetText("")
        GearAdvisor:RefreshAll()
    end)
    clearFilterBtn:SetPoint("RIGHT", searchRow, "RIGHT", 0, 0)

    -- Coklu Efsun / Stat Secim Seridi (STA + STR + AGI + INT + ...)
    local statBar = CreateFrame("Frame", nil, rightPanel, "BackdropTemplate")
    statBar:SetPoint("TOPLEFT", searchRow, "BOTTOMLEFT", 0, -4)
    statBar:SetPoint("TOPRIGHT", searchRow, "BOTTOMRIGHT", 0, -4)
    statBar:SetHeight(24)
    statBar:SetBackdrop({
        bgFile = WHITE_TEX,
        edgeFile = WHITE_TEX,
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    statBar:SetBackdropColor(0.055, 0.085, 0.14, 0.85)
    statBar:SetBackdropBorderColor(1.0, 1.0, 1.0, 0.10)
    f.statBar = statBar

    local sxStat = 5
    for i = 1, #STAT_DEFS do
        local sd = STAT_DEFS[i]
        local sChip = CreateActionBtn(statBar, sd.w, 18, sd.label, function()
            if selectedStats[sd.key] then
                selectedStats[sd.key] = nil
            else
                selectedStats[sd.key] = true
            end
            GearAdvisor:RefreshAll()
        end)
        sChip.label:SetFont(FONT_MAIN, 10, "")
        sChip:SetPoint("LEFT", statBar, "LEFT", sxStat, 0)
        SetChipVisual(sChip, false, 0.28, 0.90, 0.58)
        sChip._statKey = sd.key
        statFilterBtns[i] = sChip
        sxStat = sxStat + sd.w + 3
    end

    -- Dinamik ComboBox Filtre Seridi (Silahlar: Slot/Hand + Weapon Type | Zirhlar: Armor Type)
    local weaponBar = CreateFrame("Frame", nil, rightPanel, "BackdropTemplate")
    weaponBar:SetPoint("TOPLEFT", statBar, "BOTTOMLEFT", 0, -4)
    weaponBar:SetPoint("TOPRIGHT", statBar, "BOTTOMRIGHT", 0, -4)
    weaponBar:SetHeight(28)
    weaponBar:SetBackdrop({
        bgFile = WHITE_TEX,
        edgeFile = WHITE_TEX,
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    weaponBar:SetBackdropColor(0.065, 0.10, 0.165, 0.85)
    weaponBar:SetBackdropBorderColor(cr, cg, cb, 0.35)
    weaponBar:Hide()
    f.weaponBar = weaponBar

    local handLbl = weaponBar:CreateFontString(nil, "OVERLAY")
    StyleFont(handLbl, 10, 0.72, 0.80, 0.90)
    handLbl:SetPoint("LEFT", weaponBar, "LEFT", 8, 0)
    handLbl:SetText("Slot:")
    f.handLbl = handLbl

    local handCombo = CreateComboBox(weaponBar, 146, 20,
        function() return f._handComboOpts or {} end,
        function() return weaponHandFilter end,
        function(val)
            weaponHandFilter = val
            weaponSubFilter = -1
            GearAdvisor:RefreshAll()
        end
    )
    handCombo:SetPoint("LEFT", handLbl, "RIGHT", 5, 0)
    f.handCombo = handCombo

    local subLbl = weaponBar:CreateFontString(nil, "OVERLAY")
    StyleFont(subLbl, 10, 0.72, 0.80, 0.90)
    subLbl:SetPoint("LEFT", handCombo, "RIGHT", 10, 0)
    subLbl:SetText("Type:")
    f.subLbl = subLbl

    local subCombo = CreateComboBox(weaponBar, 178, 20,
        function() return f._subComboOpts or {} end,
        function() return weaponSubFilter end,
        function(val)
            weaponSubFilter = val
            GearAdvisor:RefreshAll()
        end
    )
    subCombo:SetPoint("LEFT", subLbl, "RIGHT", 5, 0)
    f.subCombo = subCombo

    local armorLbl = weaponBar:CreateFontString(nil, "OVERLAY")
    StyleFont(armorLbl, 10, 0.72, 0.80, 0.90)
    armorLbl:SetPoint("LEFT", weaponBar, "LEFT", 8, 0)
    armorLbl:SetText("Armor Type:")
    f.armorLbl = armorLbl

    local armorCombo = CreateComboBox(weaponBar, 160, 20,
        function()
            return {
                { value = "CLASS", label = "Class Default" },
                { value = "ALL",   label = "All Armor" },
                { value = 1,       label = "Cloth" },
                { value = 2,       label = "Leather" },
                { value = 3,       label = "Mail" },
                { value = 4,       label = "Plate" },
            }
        end,
        function() return armorTypeFilter end,
        function(val)
            armorTypeFilter = val
            GearAdvisor:RefreshAll()
        end
    )
    armorCombo:SetPoint("LEFT", armorLbl, "RIGHT", 6, 0)
    f.armorCombo = armorCombo

    local scroll = CreateFrame("ScrollFrame", "QuestGoToZGearScroll", rightPanel)
    scroll:SetPoint("TOPLEFT", statBar, "BOTTOMLEFT", 0, -6)
    scroll:SetPoint("BOTTOMRIGHT", rightPanel, "BOTTOMRIGHT", -8, 26)
    scroll:EnableMouseWheel(true)

    local scrollChild = CreateFrame("Frame", nil, scroll)
    scrollChild:SetSize(414, 1)
    scroll:SetScrollChild(scrollChild)
    scroll:SetScript("OnMouseWheel", function(selfS, delta)
        local cur = selfS:GetVerticalScroll() or 0
        local maxS = selfS:GetVerticalScrollRange() or 0
        local nxt = math.max(0, math.min(maxS, cur - delta * 76))
        selfS:SetVerticalScroll(nxt)
    end)
    f.scroll = scroll
    f.scrollChild = scrollChild

    local emptyListTxt = rightPanel:CreateFontString(nil, "OVERLAY")
    StyleFont(emptyListTxt, 11, 0.70, 0.76, 0.86)
    emptyListTxt:SetPoint("CENTER", scroll, "CENTER", 0, 10)
    emptyListTxt:SetWidth(340)
    emptyListTxt:SetJustifyH("CENTER")
    f.emptyListTxt = emptyListTxt

    local footerHint = rightPanel:CreateFontString(nil, "OVERLAY")
    StyleFont(footerHint, 10, 0.62, 0.70, 0.80)
    footerHint:SetPoint("BOTTOMLEFT", rightPanel, "BOTTOMLEFT", 10, 7)
    footerHint:SetText("Sol tik: Karakterde dene (+AH aciksa ara)  |  Shift+Tik: Chat linki")

    -- =================================================================
    -- SINIFA OZEL SILAH & EKIPMAN OZELLESTIRME PANELI (Sag panel icinde)
    -- =================================================================
    local classPrefPanel = CreateFrame("Frame", nil, rightPanel, "BackdropTemplate")
    classPrefPanel:SetAllPoints(rightPanel)
    classPrefPanel:SetFrameLevel(rightPanel:GetFrameLevel() + 10)
    classPrefPanel:SetBackdrop({
        bgFile = WHITE_TEX,
        edgeFile = WHITE_TEX,
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    classPrefPanel:SetBackdropColor(0.045, 0.068, 0.115, 0.98)
    classPrefPanel:SetBackdropBorderColor(cr, cg, cb, 0.65)
    classPrefPanel:Hide()
    f.classPrefPanel = classPrefPanel

    local cpTitle = classPrefPanel:CreateFontString(nil, "OVERLAY")
    StyleFont(cpTitle, 13, cr, cg, cb)
    cpTitle:SetPoint("TOPLEFT", classPrefPanel, "TOPLEFT", 12, -10)
    cpTitle:SetText((classRule.label or className) .. " — Ekipman & Silah Tercihleri")
    f.cpTitle = cpTitle

    local cpSub = classPrefPanel:CreateFontString(nil, "OVERLAY")
    StyleFont(cpSub, 10, 0.70, 0.78, 0.88)
    cpSub:SetPoint("TOPLEFT", cpTitle, "BOTTOMLEFT", 0, -3)
    cpSub:SetText("Sadece sinifinin takabildigi silahlar gosterilir. Kapattiklarin AH listesinde ve ok isaretlerinde gizlenir.")

    local cpDoneBtn = CreateActionBtn(classPrefPanel, 76, 22, "Tamam", function()
        showClassPrefs = false
        GearAdvisor:RefreshAll()
    end)
    cpDoneBtn:SetPoint("TOPRIGHT", classPrefPanel, "TOPRIGHT", -10, -10)
    SetChipVisual(cpDoneBtn, true, 0.25, 0.88, 0.50)

    local cpBody = CreateFrame("Frame", nil, classPrefPanel)
    cpBody:SetPoint("TOPLEFT", classPrefPanel, "TOPLEFT", 12, -48)
    cpBody:SetPoint("BOTTOMRIGHT", classPrefPanel, "BOTTOMRIGHT", -12, 12)
    f.cpBody = cpBody

    -- =================================================================
    -- SEKME 2: AH TICARET (KAR) PANELI — Vendor Kari + Piyasa Alti Flip
    -- =================================================================
    local tradePanel = CreateFrame("Frame", nil, f)
    tradePanel:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -43)
    tradePanel:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -12, 12)
    tradePanel:Hide()
    f.tradePanel = tradePanel

    local tBar = CreateFrame("Frame", nil, tradePanel, "BackdropTemplate")
    tBar:SetPoint("TOPLEFT", tradePanel, "TOPLEFT", 0, 0)
    tBar:SetPoint("TOPRIGHT", tradePanel, "TOPRIGHT", 0, 0)
    tBar:SetHeight(34)
    tBar:SetBackdrop({
        bgFile = WHITE_TEX,
        edgeFile = WHITE_TEX,
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    tBar:SetBackdropColor(0.06, 0.09, 0.145, 0.88)
    tBar:SetBackdropBorderColor(1.0, 1.0, 1.0, 0.11)

    local tFilterBtn = CreateActionBtn(tBar, 134, 20, "Tur: Tumu", function()
        if tradeFilter == "all" then
            tradeFilter = "vendor"
        elseif tradeFilter == "vendor" then
            tradeFilter = "flip"
        else
            tradeFilter = "all"
        end
        GearAdvisor:RefreshAll()
    end)
    tFilterBtn:SetPoint("LEFT", tBar, "LEFT", 8, 0)
    f.tFilterBtn = tFilterBtn

    local tSortBtn = CreateActionBtn(tBar, 114, 20, "Sirala: Net Kar", function()
        tradeSort = (tradeSort == "pct") and "profit" or "pct"
        GearAdvisor:RefreshAll()
    end)
    tSortBtn:SetPoint("LEFT", tFilterBtn, "RIGHT", 6, 0)
    f.tSortBtn = tSortBtn

    local tScanBtn = CreateActionBtn(tBar, 74, 22, "AH Tara", function()
        GearAdvisor:StartAHScan()
    end)
    tScanBtn:SetPoint("RIGHT", tBar, "RIGHT", -8, 0)
    SetChipVisual(tScanBtn, true, 0.25, 0.85, 0.50)

    local tStatus = tBar:CreateFontString(nil, "OVERLAY")
    StyleFont(tStatus, 10, 0.72, 0.82, 0.92)
    tStatus:SetPoint("RIGHT", tScanBtn, "LEFT", -8, 0)
    tStatus:SetJustifyH("RIGHT")
    f.tStatus = tStatus

    local tBox = CreateFrame("Frame", nil, tradePanel, "BackdropTemplate")
    tBox:SetPoint("TOPLEFT", tBar, "BOTTOMLEFT", 0, -8)
    tBox:SetPoint("BOTTOMRIGHT", tradePanel, "BOTTOMRIGHT", 0, 0)
    tBox:SetBackdrop({
        bgFile = WHITE_TEX,
        edgeFile = WHITE_TEX,
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    tBox:SetBackdropColor(0.05, 0.075, 0.125, 0.86)
    tBox:SetBackdropBorderColor(1.0, 1.0, 1.0, 0.10)

    local tHdr = tBox:CreateFontString(nil, "OVERLAY")
    StyleFont(tHdr, 11, 1.0, 0.86, 0.35)
    tHdr:SetPoint("TOPLEFT", tBox, "TOPLEFT", 10, -8)
    tHdr:SetText("Esya & Strateji")
    local tHdrMid = tBox:CreateFontString(nil, "OVERLAY")
    StyleFont(tHdrMid, 11, 0.80, 0.86, 0.94)
    tHdrMid:SetPoint("TOP", tBox, "TOP", 48, -8)
    tHdrMid:SetText("AH Alis  ->  Hedef Satis")
    local tHdrRight = tBox:CreateFontString(nil, "OVERLAY")
    StyleFont(tHdrRight, 11, 0.35, 1.0, 0.50)
    tHdrRight:SetPoint("TOPRIGHT", tBox, "TOPRIGHT", -12, -8)
    tHdrRight:SetText("Tahmini Net Kar (%5 kesinti haric)")

    local tSep = tBox:CreateTexture(nil, "ARTWORK")
    tSep:SetHeight(1)
    tSep:SetPoint("TOPLEFT", tBox, "TOPLEFT", 8, -25)
    tSep:SetPoint("TOPRIGHT", tBox, "TOPRIGHT", -8, -25)
    tSep:SetColorTexture(1.0, 1.0, 1.0, 0.12)

    local tScroll = CreateFrame("ScrollFrame", "QuestGoToZTradeScroll", tBox)
    tScroll:SetPoint("TOPLEFT", tBox, "TOPLEFT", 6, -29)
    tScroll:SetPoint("BOTTOMRIGHT", tBox, "BOTTOMRIGHT", -6, 24)
    tScroll:EnableMouseWheel(true)

    local tChild = CreateFrame("Frame", nil, tScroll)
    tChild:SetSize(744, 1)
    tScroll:SetScrollChild(tChild)
    tScroll:SetScript("OnMouseWheel", function(selfS, delta)
        local cur = selfS:GetVerticalScroll() or 0
        local maxS = selfS:GetVerticalScrollRange() or 0
        selfS:SetVerticalScroll(math.max(0, math.min(maxS, cur - delta * 76)))
    end)
    f.tScroll = tScroll
    f.tChild = tChild

    local tEmpty = tBox:CreateFontString(nil, "OVERLAY")
    StyleFont(tEmpty, 11, 0.72, 0.78, 0.88)
    tEmpty:SetPoint("CENTER", tScroll, "CENTER", 0, 10)
    tEmpty:SetWidth(460)
    tEmpty:SetJustifyH("CENTER")
    f.tEmpty = tEmpty

    local tFoot = tBox:CreateFontString(nil, "OVERLAY")
    StyleFont(tFoot, 10, 0.65, 0.72, 0.82)
    tFoot:SetPoint("BOTTOMLEFT", tBox, "BOTTOMLEFT", 10, 6)
    tFoot:SetText("Sol tik: AH aciksa urunu direkt ara  |  Shift+Tik: Link  |  [VENDOR] = NPC'ye satarak %100 risksiz kar")

    f:SetScript("OnShow", function()
        if not filterInitialized then
            filterInitialized = true
            local okL, pLvl = ns:SafeGlobal("UnitLevel", "player")
            local lv = (okL and ns:IsSafeNumber(pLvl) and pLvl > 0) and pLvl or 60
            minLvlFilter = 1
            maxLvlFilter = lv
            f.minBox:SetText(tostring(minLvlFilter))
            f.maxBox:SetText(tostring(maxLvlFilter))
        end
        if f.model and type(f.model.SetUnit) == "function" then
            pcall(f.model.SetUnit, f.model, "player")
        end
        local st = GetAHStore(false)
        local hasAny = false
        if st and type(st.items) == "table" then
            for _ in pairs(st.items) do hasAny = true; break end
        end
        if not hasAny then
            TryImportExternalAHData(true)
        end
        GearAdvisor:RefreshAll()
    end)
    f:SetScript("OnHide", function()
        CloseComboMenu()
    end)

    f:Hide()
    mainFrame = f
    return f
end

local function GetOrCreateListRow(parent, idx)
    local row = listRows[idx]
    if row then return row end

    row = CreateFrame("Button", nil, parent, "BackdropTemplate")
    row:SetSize(412, 44)
    row:SetBackdrop({
        bgFile = WHITE_TEX,
        edgeFile = WHITE_TEX,
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    row:SetBackdropColor(0.068, 0.098, 0.155, 0.86)
    row:SetBackdropBorderColor(1.0, 1.0, 1.0, 0.09)

    -- Solda kalite renk seridi
    local qStrip = row:CreateTexture(nil, "ARTWORK")
    qStrip:SetSize(3, 40)
    qStrip:SetPoint("LEFT", row, "LEFT", 1, 0)
    row.qStrip = qStrip

    local iconFrame = CreateFrame("Frame", nil, row, "BackdropTemplate")
    iconFrame:SetSize(32, 32)
    iconFrame:SetPoint("LEFT", qStrip, "RIGHT", 6, 0)
    iconFrame:SetBackdrop({ edgeFile = WHITE_TEX, edgeSize = 1 })
    row.iconFrame = iconFrame

    local icon = iconFrame:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", 1, -1)
    icon:SetPoint("BOTTOMRIGHT", -1, 1)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.icon = icon

    local nameTxt = row:CreateFontString(nil, "OVERLAY")
    StyleFont(nameTxt, 11, 1, 1, 1)
    nameTxt:SetPoint("TOPLEFT", iconFrame, "TOPRIGHT", 8, -1)
    nameTxt:SetPoint("RIGHT", row, "RIGHT", -96, 0)
    nameTxt:SetJustifyH("LEFT")
    nameTxt:SetWordWrap(false)
    row.nameTxt = nameTxt

    local subTxt = row:CreateFontString(nil, "OVERLAY")
    StyleFont(subTxt, 10, 0.72, 0.80, 0.90)
    subTxt:SetPoint("BOTTOMLEFT", iconFrame, "BOTTOMRIGHT", 8, 1)
    subTxt:SetPoint("RIGHT", row, "RIGHT", -96, 0)
    subTxt:SetJustifyH("LEFT")
    subTxt:SetWordWrap(false)
    row.subTxt = subTxt

    local priceTxt = row:CreateFontString(nil, "OVERLAY")
    StyleFont(priceTxt, 11, 1.0, 0.90, 0.55)
    priceTxt:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    priceTxt:SetJustifyH("RIGHT")
    row.priceTxt = priceTxt

    row:SetScript("OnEnter", function(selfR)
        selfR:SetBackdropColor(0.10, 0.15, 0.24, 0.96)
        selfR:SetBackdropBorderColor(0.42, 0.82, 1.0, 0.75)
        if GameTooltip and selfR.item and selfR.item.link then
            GameTooltip:SetOwner(selfR, "ANCHOR_LEFT")
            pcall(GameTooltip.SetHyperlink, GameTooltip, selfR.item.link)
            GameTooltip:Show()
        end
    end)
    row:SetScript("OnLeave", function(selfR)
        selfR:SetBackdropColor(0.068, 0.098, 0.155, 0.86)
        selfR:SetBackdropBorderColor(1.0, 1.0, 1.0, 0.09)
        if GameTooltip then GameTooltip:Hide() end
    end)
    row:SetScript("OnClick", function(selfR)
        local item = selfR.item
        if not item then return end
        if type(_G.IsShiftKeyDown) == "function" and _G.IsShiftKeyDown() and type(_G.ChatEdit_InsertLink) == "function" then
            pcall(_G.ChatEdit_InsertLink, item.link)
            return
        end
        -- 1) 3D Karakter modelinde uzerinde dene!
        if mainFrame and mainFrame.model and type(mainFrame.model.TryOn) == "function" then
            pcall(mainFrame.model.TryOn, mainFrame.model, item.link)
        end
        -- 2) AH aciksa dogrudan Auctionator (varsa) veya Blizzard AH'de o esyayi ara!
        if _G.AuctionHouseFrame and _G.AuctionHouseFrame:IsShown() then
            local searchedViaAuct = false
            if type(_G.Auctionator) == "table" and type(_G.Auctionator.API) == "table"
                and type(_G.Auctionator.API.v1) == "table"
                and type(_G.Auctionator.API.v1.MultiSearchExact) == "function"
                and ns:IsSafeString(item.name) and item.name ~= "" then
                local okA = pcall(_G.Auctionator.API.v1.MultiSearchExact, "QuestGoToZ", { item.name })
                if okA then
                    searchedViaAuct = true
                    ns:Print("Auctionator'da araniyor: " .. (item.link or item.name))
                end
            end
            if not searchedViaAuct and _G.C_AuctionHouse and type(_G.C_AuctionHouse.SendBrowseQuery) == "function" then
                pcall(_G.C_AuctionHouse.SendBrowseQuery, {
                    searchString = item.name or "",
                    sorts = {},
                    filters = {},
                })
                ns:Print("AH'de araniyor: " .. (item.link or item.name or ""))
            end
        end
    end)

    row:Hide()
    listRows[idx] = row
    return row
end

local function GetOrCreateTradeRow(parent, idx)
    local row = tradeRows[idx]
    if row then return row end

    row = CreateFrame("Button", nil, parent, "BackdropTemplate")
    row:SetSize(740, 36)
    row:SetBackdrop({
        bgFile = WHITE_TEX,
        edgeFile = WHITE_TEX,
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    row:SetBackdropColor(0.07, 0.10, 0.16, 0.78)
    row:SetBackdropBorderColor(1.0, 1.0, 1.0, 0.10)

    local icon = row:CreateTexture(nil, "ARTWORK")
    icon:SetSize(26, 26)
    icon:SetPoint("LEFT", row, "LEFT", 5, 0)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.icon = icon

    local badge = row:CreateFontString(nil, "OVERLAY")
    StyleFont(badge, 10, 0.35, 1.0, 0.50)
    badge:SetPoint("LEFT", icon, "RIGHT", 6, 0)
    badge:SetWidth(58)
    badge:SetJustifyH("LEFT")
    row.badge = badge

    local nameTxt = row:CreateFontString(nil, "OVERLAY")
    StyleFont(nameTxt, 11, 1, 1, 1)
    nameTxt:SetPoint("LEFT", badge, "RIGHT", 2, 0)
    nameTxt:SetWidth(205)
    nameTxt:SetJustifyH("LEFT")
    nameTxt:SetWordWrap(false)
    row.nameTxt = nameTxt

    local midTxt = row:CreateFontString(nil, "OVERLAY")
    StyleFont(midTxt, 11, 0.88, 0.92, 0.98)
    midTxt:SetPoint("LEFT", nameTxt, "RIGHT", 6, 0)
    midTxt:SetWidth(195)
    midTxt:SetJustifyH("CENTER")
    row.midTxt = midTxt

    local profTxt = row:CreateFontString(nil, "OVERLAY")
    StyleFont(profTxt, 11, 0.30, 1.0, 0.45)
    profTxt:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    profTxt:SetJustifyH("RIGHT")
    row.profTxt = profTxt

    row:SetScript("OnEnter", function(selfR)
        selfR:SetBackdropBorderColor(0.35, 1.0, 0.55, 0.80)
        if GameTooltip and selfR.deal and selfR.deal.link then
            GameTooltip:SetOwner(selfR, "ANCHOR_LEFT")
            pcall(GameTooltip.SetHyperlink, GameTooltip, selfR.deal.link)
            GameTooltip:Show()
        end
    end)
    row:SetScript("OnLeave", function(selfR)
        selfR:SetBackdropBorderColor(1.0, 1.0, 1.0, 0.10)
        if GameTooltip then GameTooltip:Hide() end
    end)
    row:SetScript("OnClick", function(selfR)
        local d = selfR.deal
        if not d then return end
        if type(_G.IsShiftKeyDown) == "function" and _G.IsShiftKeyDown() and type(_G.ChatEdit_InsertLink) == "function" then
            pcall(_G.ChatEdit_InsertLink, d.link)
            return
        end
        if _G.AuctionHouseFrame and _G.AuctionHouseFrame:IsShown() and _G.C_AuctionHouse and type(_G.C_AuctionHouse.SendBrowseQuery) == "function" then
            pcall(_G.C_AuctionHouse.SendBrowseQuery, {
                searchString = d.name or "",
                sorts = {},
                filters = {},
            })
            ns:Print("AH'de araniyor: " .. (d.link or d.name or ""))
        else
            ns:Print("Satin almak icin Auction House (Muzayede Evi) acikken tiklayin: " .. (d.link or d.name or ""))
        end
    end)

    row:Hide()
    tradeRows[idx] = row
    return row
end

local function RefreshTradePanel()
    if not mainFrame then return end

    if tradeFilter == "vendor" then
        mainFrame.tFilterBtn.label:SetText("Tur: Vendor (Risksiz)")
    elseif tradeFilter == "flip" then
        mainFrame.tFilterBtn.label:SetText("Tur: Piyasa Alti (Flip)")
    else
        mainFrame.tFilterBtn.label:SetText("Tur: Tumu")
    end
    mainFrame.tSortBtn.label:SetText(tradeSort == "pct" and "Sirala: Kar %" or "Sirala: Net Kar")

    local store = GetAHStore(false)
    local rawDeals = (store and type(store.deals) == "table") and store.deals or {}

    -- Eger eski taramadan deals yoksa mevcut store.items + Auctionator'dan aninda hesapla
    if #rawDeals == 0 and store and type(store.items) == "table" then
        local quickDeals = {}
        for itemID, it in pairs(store.items) do
            if type(it) == "table" and ns:IsSafeNumber(it.price) and it.price > 0 then
                local okInfo, _, _, _, _, _, _, _, _, _, _, sellPrice = ns:TrySafeC("C_Item", "GetItemInfo", it.link or itemID)
                if not okInfo then
                    okInfo, _, _, _, _, _, _, _, _, _, _, sellPrice = ns:SafeGlobal("GetItemInfo", it.link or itemID)
                end
                if okInfo and ns:IsSafeNumber(sellPrice) and sellPrice > it.price then
                    local prof = sellPrice - it.price
                    table.insert(quickDeals, {
                        id = itemID,
                        kind = "vendor",
                        name = it.name,
                        link = it.link,
                        icon = it.icon,
                        quality = it.quality or 1,
                        buy = it.price,
                        sell = sellPrice,
                        profit = prof,
                        pct = math.floor((prof / it.price) * 100),
                        listings = 1,
                    })
                else
                    local auctP = GetAuctionatorMarketPrice(itemID)
                    if auctP and auctP > it.price then
                        local afterCut = math.floor(auctP * 0.95)
                        local prof = afterCut - it.price
                        local pct = math.floor((prof / it.price) * 100)
                        if prof >= 1000 and pct >= 15 then
                            table.insert(quickDeals, {
                                id = itemID,
                                kind = "flip",
                                name = it.name,
                                link = it.link,
                                icon = it.icon,
                                quality = it.quality or 1,
                                buy = it.price,
                                sell = auctP,
                                profit = prof,
                                pct = pct,
                                listings = 2,
                            })
                        end
                    end
                end
            end
        end
        if #quickDeals > 0 then
            store.deals = quickDeals
            rawDeals = quickDeals
        end
    end

    local list = {}
    for i = 1, #rawDeals do
        local d = rawDeals[i]
        if d and (tradeFilter == "all" or d.kind == tradeFilter) then
            table.insert(list, d)
        end
    end

    table.sort(list, function(a, b)
        if tradeSort == "pct" then
            if (a.pct or 0) ~= (b.pct or 0) then return (a.pct or 0) > (b.pct or 0) end
            return (a.profit or 0) > (b.profit or 0)
        else
            if (a.profit or 0) ~= (b.profit or 0) then return (a.profit or 0) > (b.profit or 0) end
            return (a.pct or 0) > (b.pct or 0)
        end
    end)

    mainFrame.tStatus:SetText(string.format("%s | %d firsat", store and FormatAge(store.t) or "Taranmadi", #list))

    if #list == 0 then
        for i = 1, #tradeRows do tradeRows[i]:Hide() end
        mainFrame.tEmpty:SetText("Henuz ticaret firsati yok.\nMuzayede Evini (AH) acip 'AH Tara' butonuna basin; risksiz Vendor kari ve piyasa alti Flip firsatlari burada listelenir.")
        mainFrame.tEmpty:Show()
        mainFrame.tChild:SetHeight(1)
        return
    end

    mainFrame.tEmpty:Hide()
    local maxShow = math.min(#list, 80)
    for i = 1, math.max(maxShow, #tradeRows) do
        local row = (i <= maxShow) and GetOrCreateTradeRow(mainFrame.tChild, i) or tradeRows[i]
        local d = (i <= maxShow) and list[i] or nil
        if row and d then
            row.deal = d
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", mainFrame.tChild, "TOPLEFT", 0, -((i - 1) * 37))
            row.icon:SetTexture(d.icon or "Interface\\Icons\\INV_Misc_QuestionMark")

            if d.kind == "vendor" then
                row.badge:SetText("|cff33ff66[VENDOR]|r")
            else
                row.badge:SetText("|cffffcc33[FLIP]|r")
            end

            local r, g, b = GetQualityRGB(d.quality)
            row.nameTxt:SetText(d.name or "?")
            row.nameTxt:SetTextColor(r, g, b)

            row.midTxt:SetText(FormatGold(d.buy) .. "  |cff8899aa->|r  " .. FormatGold(d.sell))
            row.profTxt:SetText(string.format("+%s |cff55ff88(+%d%%)|r", FormatGold(d.profit), d.pct or 0))
            row:Show()
        elseif row then
            row:Hide()
        end
    end
    mainFrame.tChild:SetHeight(maxShow * 37 + 4)
    mainFrame.tScroll:SetVerticalScroll(0)
end

local function RefreshWeaponFilterBar()
    if not mainFrame or not mainFrame.weaponBar then return end
    local wb = mainFrame.weaponBar
    local isWeapon = (selectedSlotID == 16)
    local isOffhand = (selectedSlotID == 17)
    local isArmorSlot = not (isWeapon or isOffhand or selectedSlotID == 2 or selectedSlotID == 15 or selectedSlotID == 11 or selectedSlotID == 12 or selectedSlotID == 13 or selectedSlotID == 14)

    if not (isWeapon or isOffhand or isArmorSlot) then
        wb:Hide()
        mainFrame.scroll:ClearAllPoints()
        mainFrame.scroll:SetPoint("TOPLEFT", mainFrame.statBar, "BOTTOMLEFT", 0, -6)
        mainFrame.scroll:SetPoint("BOTTOMRIGHT", mainFrame.rightPanel, "BOTTOMRIGHT", -8, 26)
        return
    end

    local _, rule = GetPlayerClassInfo()
    local prefs = GetClassPrefs(false)

    if isArmorSlot then
        mainFrame.handLbl:Hide()
        mainFrame.handCombo:Hide()
        mainFrame.subLbl:Hide()
        mainFrame.subCombo:Hide()
        mainFrame.armorLbl:Show()
        mainFrame.armorCombo:Show()

        local armorLabels = {
            CLASS = "Class Default",
            ALL = "All Armor",
            [1] = "Cloth",
            [2] = "Leather",
            [3] = "Mail",
            [4] = "Plate",
        }
        mainFrame.armorCombo.label:SetText(armorLabels[armorTypeFilter] or "Class Default")
        wb:SetHeight(28)
        wb:Show()
        mainFrame.scroll:ClearAllPoints()
        mainFrame.scroll:SetPoint("TOPLEFT", wb, "BOTTOMLEFT", 0, -6)
        mainFrame.scroll:SetPoint("BOTTOMRIGHT", mainFrame.rightPanel, "BOTTOMRIGHT", -8, 26)
        return
    end

    -- Silah / Ikincil slotlari: WoW terimli 2 ComboBox (Slot + Weapon Type)
    mainFrame.armorLbl:Hide()
    mainFrame.armorCombo:Hide()
    mainFrame.handLbl:Show()
    mainFrame.handCombo:Show()

    local handOpts = { { value = "ALL", label = "All" } }
    if isWeapon then
        if rule.can1H then
            table.insert(handOpts, { value = "1H", label = "One-Hand" })
            table.insert(handOpts, { value = "MAINHAND", label = "Main Hand" })
        end
        if rule.can2H then table.insert(handOpts, { value = "2H", label = "Two-Hand" }) end
        if rule.canRanged then table.insert(handOpts, { value = "RANGED", label = "Ranged" }) end
    else
        if rule.canDualWield then
            table.insert(handOpts, { value = "1H", label = "One-Hand" })
            table.insert(handOpts, { value = "OFFHAND", label = "Off-Hand" })
        end
        if rule.canShield then table.insert(handOpts, { value = "SHIELD", label = "Shield" }) end
        if rule.canHoldable then table.insert(handOpts, { value = "HOLDABLE", label = "Held In Off-hand" }) end
    end
    mainFrame._handComboOpts = handOpts

    local curHandLbl = "All"
    for i = 1, #handOpts do
        if handOpts[i].value == weaponHandFilter then
            curHandLbl = handOpts[i].label
            break
        end
    end
    mainFrame.handCombo.label:SetText(curHandLbl)

    local showSub = isWeapon or (isOffhand and rule.canDualWield and (weaponHandFilter == "ALL" or weaponHandFilter == "1H" or weaponHandFilter == "OFFHAND"))
    if showSub then
        local subOpts = { { value = -1, label = "All Types" } }
        local classWeapons = GetSortedClassWeapons(rule)
        for i = 1, #classWeapons do
            local cw = classWeapons[i]
            local allowedByPrefs = not (prefs.disabledWeapons and prefs.disabledWeapons[cw.id])
            local handMatch = true
            if isOffhand then
                handMatch = (cw.info.hand == "1H")
            elseif weaponHandFilter == "MAINHAND" then
                handMatch = (cw.info.hand == "1H")
            elseif weaponHandFilter ~= "ALL" then
                handMatch = (cw.info.hand == weaponHandFilter)
            end
            if allowedByPrefs and handMatch then
                table.insert(subOpts, { value = cw.id, label = cw.info.name })
            end
        end
        mainFrame._subComboOpts = subOpts

        local curSubLbl = "All Types"
        for i = 1, #subOpts do
            if subOpts[i].value == weaponSubFilter then
                curSubLbl = subOpts[i].label
                break
            end
        end
        mainFrame.subCombo.label:SetText(curSubLbl)
        mainFrame.subLbl:Show()
        mainFrame.subCombo:Show()
    else
        mainFrame.subLbl:Hide()
        mainFrame.subCombo:Hide()
    end

    wb:SetHeight(28)
    wb:Show()

    mainFrame.scroll:ClearAllPoints()
    mainFrame.scroll:SetPoint("TOPLEFT", wb, "BOTTOMLEFT", 0, -6)
    mainFrame.scroll:SetPoint("BOTTOMRIGHT", mainFrame.rightPanel, "BOTTOMRIGHT", -8, 26)
end

local classPrefHeaders = {}
local classPrefPills = {}

local function RefreshClassPrefsPanel()
    if not mainFrame or not mainFrame.classPrefPanel then return end
    local panel = mainFrame.classPrefPanel
    panel:SetShown(showClassPrefs)
    if not showClassPrefs then return end

    local _, rule, className, cr, cg, cb = GetPlayerClassInfo()
    local prefs = GetClassPrefs(false)
    local body = mainFrame.cpBody

    mainFrame.cpTitle:SetText((rule.label or className) .. " — Ekipman & Silah Tercihleri")

    for i = 1, #classPrefHeaders do classPrefHeaders[i]:Hide() end
    for i = 1, #classPrefPills do classPrefPills[i]:Hide() end
    local hIdx = 0
    local pIdx = 0

    local function GetOrCreateHeader(text, yOff)
        hIdx = hIdx + 1
        local obj = classPrefHeaders[hIdx]
        if not obj then
            obj = body:CreateFontString(nil, "OVERLAY")
            StyleFont(obj, 11, 0.92, 0.84, 0.45)
            classPrefHeaders[hIdx] = obj
        end
        obj:ClearAllPoints()
        obj:SetPoint("TOPLEFT", body, "TOPLEFT", 0, yOff)
        obj:SetText(text)
        obj:Show()
        return obj
    end

    local function GetOrCreatePill(w, h, text, active, ar, ag, ab, xOff, yOff, onClick)
        pIdx = pIdx + 1
        local btn = classPrefPills[pIdx]
        if not btn then
            btn = CreateActionBtn(body, w, h, text, onClick)
            classPrefPills[pIdx] = btn
        else
            btn:SetSize(w, h)
            btn.label:SetText(text)
            btn:SetScript("OnClick", onClick)
        end
        btn:ClearAllPoints()
        btn:SetPoint("TOPLEFT", body, "TOPLEFT", xOff, yOff)
        SetChipVisual(btn, active, ar, ag, ab)
        btn:Show()
        return btn
    end

    local y = 0

    -- 1) Hizli Hazir Sablonlar (Sinifa Ozel)
    GetOrCreateHeader("Hizli Sablonlar (" .. (rule.label or className) .. "):", y)
    y = y - 20
    local presets = {
        { label = "Tumu", fn = function() GetClassPrefs(true) end },
    }
    if rule.can2H then
        table.insert(presets, {
            label = "Sadece Cift El (2H)",
            fn = function()
                local p = GetClassPrefs(false)
                p.allow1H = false
                p.allow2H = true
                p.allowRanged = false
                p.allowOffhand1H = false
                p.allowShield = false
                p.allowHoldable = false
                p.disabledWeapons = {}
            end,
        })
    end
    if rule.can1H then
        table.insert(presets, {
            label = "Sadece Tek El (1H)",
            fn = function()
                local p = GetClassPrefs(false)
                p.allow1H = true
                p.allow2H = false
                p.allowRanged = false
                p.allowOffhand1H = rule.canDualWield
                p.allowShield = rule.canShield
                p.allowHoldable = rule.canHoldable
                p.disabledWeapons = {}
            end,
        })
    end
    if rule.canShield then
        table.insert(presets, {
            label = "1H + Kalkan",
            fn = function()
                local p = GetClassPrefs(false)
                p.allow1H = true
                p.allow2H = false
                p.allowRanged = false
                p.allowOffhand1H = false
                p.allowShield = true
                p.allowHoldable = false
                p.disabledWeapons = {}
            end,
        })
    end
    if rule.canRanged then
        table.insert(presets, {
            label = "Sadece Menzilli",
            fn = function()
                local p = GetClassPrefs(false)
                p.allow1H = false
                p.allow2H = false
                p.allowRanged = true
                p.allowOffhand1H = false
                p.allowShield = false
                p.allowHoldable = false
                p.disabledWeapons = {}
            end,
        })
    end

    local px = 0
    for i = 1, #presets do
        local pr = presets[i]
        local w = math.max(64, #pr.label * 6.8 + 16)
        if px + w > 400 then
            px = 0
            y = y - 26
        end
        GetOrCreatePill(w, 22, pr.label, false, cr, cg, cb, px, y, function()
            pr.fn()
            weaponHandFilter = "ALL"
            weaponSubFilter = -1
            GearAdvisor:RefreshAll()
        end)
        px = px + w + 6
    end
    y = y - 34

    -- 2) El Tipi & Ikincil El Secenekleri (Yalnizca sinifin takabildikleri)
    GetOrCreateHeader("El Tipi & Ikincil El Tercihleri:", y)
    y = y - 20
    local handToggles = {}
    if rule.can1H then
        table.insert(handToggles, { label = "Tek El (1H)", get = function() return prefs.allow1H end, toggle = function() prefs.allow1H = not prefs.allow1H end })
    end
    if rule.can2H then
        table.insert(handToggles, { label = "Cift El (2H)", get = function() return prefs.allow2H end, toggle = function() prefs.allow2H = not prefs.allow2H end })
    end
    if rule.canRanged then
        table.insert(handToggles, { label = "Menzilli", get = function() return prefs.allowRanged end, toggle = function() prefs.allowRanged = not prefs.allowRanged end })
    end
    if rule.canDualWield then
        table.insert(handToggles, { label = "Ikincil: Tek El", get = function() return prefs.allowOffhand1H end, toggle = function() prefs.allowOffhand1H = not prefs.allowOffhand1H end })
    end
    if rule.canShield then
        table.insert(handToggles, { label = "Ikincil: Kalkan", get = function() return prefs.allowShield end, toggle = function() prefs.allowShield = not prefs.allowShield end })
    end
    if rule.canHoldable then
        table.insert(handToggles, { label = "Ikincil: Off-Hand", get = function() return prefs.allowHoldable end, toggle = function() prefs.allowHoldable = not prefs.allowHoldable end })
    end

    px = 0
    for i = 1, #handToggles do
        local ht = handToggles[i]
        local w = math.max(92, #ht.label * 6.8 + 18)
        if px + w > 400 then
            px = 0
            y = y - 28
        end
        GetOrCreatePill(w, 24, ht.label, ht.get(), 0.28, 0.90, 0.50, px, y, function()
            ht.toggle()
            GearAdvisor:RefreshAll()
        end)
        px = px + w + 6
    end
    y = y - 36

    -- 3) Sinifa Ozel Silah Alt Turleri
    GetOrCreateHeader("Giyilebilir Silah Turleri (Ac / Kapa):", y)
    y = y - 20
    local classWeapons = GetSortedClassWeapons(rule)
    px = 0
    for i = 1, #classWeapons do
        local cw = classWeapons[i]
        local isOn = not (prefs.disabledWeapons and prefs.disabledWeapons[cw.id])
        local w = 94
        if px + w > 400 then
            px = 0
            y = y - 28
        end
        GetOrCreatePill(w, 24, cw.info.name, isOn, cr, cg, cb, px, y, function()
            prefs.disabledWeapons[cw.id] = isOn and true or nil
            if weaponSubFilter == cw.id and prefs.disabledWeapons[cw.id] then
                weaponSubFilter = -1
            end
            GearAdvisor:RefreshAll()
        end)
        px = px + w + 6
    end
end

function GearAdvisor:RefreshAll()
    if not mainFrame or not mainFrame:IsShown() then return end

    local _, classRule, className, cr, cg, cb = GetPlayerClassInfo()

    -- Aktif sekme gorunurlugu
    local isTrade = (activeTab == "trade")
    mainFrame.gearBar:SetShown(not isTrade)
    mainFrame.leftPanel:SetShown(not isTrade)
    mainFrame.rightPanel:SetShown(not isTrade)
    mainFrame.tradePanel:SetShown(isTrade)

    if isTrade then
        SetChipVisual(mainFrame.tabGearBtn, false)
        SetChipVisual(mainFrame.tabTradeBtn, true, 0.30, 0.95, 0.50)
        SetChipVisual(mainFrame.classPrefBtn, false, cr, cg, cb)
        RefreshTradePanel()
        return
    else
        SetChipVisual(mainFrame.tabGearBtn, true, 1.0, 0.84, 0.25)
        SetChipVisual(mainFrame.tabTradeBtn, false)
        mainFrame.classPrefBtn.label:SetText((classRule.label or className) .. " Ayari")
        SetChipVisual(mainFrame.classPrefBtn, showClassPrefs, cr, cg, cb)
    end

    local sortMode = (ns.db and ns.db.gearSortMode) or "price_asc"
    if sortMode == "price" or sortMode == "price_asc" then
        mainFrame.sortBtn.label:SetText("Price: Low -> High")
    elseif sortMode == "price_desc" then
        mainFrame.sortBtn.label:SetText("Price: High -> Low")
    else
        mainFrame.sortBtn.label:SetText("iLvl: High -> Low")
    end

    if mainFrame.upgFilterBtn then
        if onlyUpgradesFilter then
            mainFrame.upgFilterBtn.label:SetText("Only +iLvl")
            SetChipVisual(mainFrame.upgFilterBtn, true, 0.30, 0.95, 0.50)
        else
            mainFrame.upgFilterBtn.label:SetText("Only +iLvl")
            SetChipVisual(mainFrame.upgFilterBtn, false)
        end
    end

    if mainFrame.qualBtn then
        if minQualityFilter == 4 then
            mainFrame.qualBtn.label:SetText("Epic+")
        elseif minQualityFilter == 3 then
            mainFrame.qualBtn.label:SetText("Rare+")
        elseif minQualityFilter == 2 then
            mainFrame.qualBtn.label:SetText("Uncommon+")
        else
            mainFrame.qualBtn.label:SetText("Quality: All")
        end
    end

    if mainFrame.auctSyncBtn then
        local hasAuct = IsAuctionatorLoaded()
        SetChipVisual(mainFrame.auctSyncBtn, hasAuct, 0.25, 0.85, 0.50)
        mainFrame.auctSyncBtn.label:SetText(hasAuct and "Auctionator" or "No Auct.")
    end

    if mainFrame.scanBtn then
        local scanOn = IsAHScanEnabled()
        local ahOpenNow = (_G.AuctionHouseFrame and _G.AuctionHouseFrame:IsShown()) and true or false
        if not scanOn then
            SetChipVisual(mainFrame.scanBtn, false)
            mainFrame.scanBtn.label:SetText("AH Kapali")
        elseif ahOpenNow then
            SetChipVisual(mainFrame.scanBtn, true, 0.25, 0.88, 0.50)
            mainFrame.scanBtn.label:SetText("AH Tara")
        else
            SetChipVisual(mainFrame.scanBtn, false)
            mainFrame.scanBtn.label:SetText("AH Tara")
        end
    end

    local store = GetAHStore(false)
    local totalCached = 0
    if store and type(store.items) == "table" then
        for _ in pairs(store.items) do totalCached = totalCached + 1 end
    end
    if not scanActive then
        if not IsAHScanEnabled() then
            mainFrame.scanStatusText:SetText("AH tarama kapali (/frkn)")
        elseif totalCached > 0 then
            local srcTag = (store.source and store.source ~= "") and (" [" .. store.source .. "]") or ""
            mainFrame.scanStatusText:SetText(string.format("%s | %d%s", FormatAge(store.t), totalCached, srcTag))
        else
            mainFrame.scanStatusText:SetText("AH acip 'AH Tara' basin")
        end
    end

    -- 1) Sol 16 slotu, ort. iLvl ve yesil yukseltme oklarini TEK GECISTE (O(N)) hesapla
    local totalIlvl = 0
    local equippedCount = 0
    local upgradeSlotCount = 0
    local equippedIlvlBySlot = {}

    for i = 1, #SLOT_DEFS do
        local def = SLOT_DEFS[i]
        local sBtn = slotButtons[def.slotID]
        if sBtn then
            local eq = GetEquippedSlotInfo(def.slotID)
            if eq then
                sBtn.icon:SetTexture(eq.icon or def.emptyTex)
                local r, g, b = GetQualityRGB(eq.quality)
                sBtn:SetBackdropBorderColor(r, g, b, 0.90)
                if eq.ilvl > 0 then
                    sBtn.ilvlTxt:SetText(tostring(eq.ilvl))
                    sBtn.ilvlBg:Show()
                    totalIlvl = totalIlvl + eq.ilvl
                    equippedCount = equippedCount + 1
                    equippedIlvlBySlot[def.slotID] = eq.ilvl
                else
                    sBtn.ilvlTxt:SetText("")
                    sBtn.ilvlBg:Hide()
                    equippedIlvlBySlot[def.slotID] = 0
                end
            else
                sBtn.icon:SetTexture(def.emptyTex)
                sBtn:SetBackdropBorderColor(1.0, 1.0, 1.0, 0.18)
                sBtn.ilvlTxt:SetText("")
                sBtn.ilvlBg:Hide()
                equippedIlvlBySlot[def.slotID] = 0
            end
            sBtn.selBorder:SetShown(def.slotID == selectedSlotID)
        end
    end

    -- Tek geciste hangi slotlarda daha yuksek iLvl yukseltme oldugunu bul (16x tam tarama & sort yerine!)
    local hasUpgradeBySlot = {}
    if store and type(store.items) == "table" then
        local remainingSlots = #SLOT_DEFS
        for _, item in pairs(store.items) do
            if remainingSlots <= 0 then break end
            if type(item) == "table" then
                local req = item.reqLvl or 0
                local qual = item.quality or 1
                local ilvl = item.ilvl or 0
                if ilvl > 0 and qual >= minQualityFilter and req <= maxLvlFilter and (req >= minLvlFilter or (req == 0 and minLvlFilter <= 1)) then
                    local loc = item.equipLoc
                    for i = 1, #SLOT_DEFS do
                        local def = SLOT_DEFS[i]
                        local sid = def.slotID
                        if not hasUpgradeBySlot[sid] and def.equipLocs[loc] and ilvl > (equippedIlvlBySlot[sid] or 0) then
                            if IsItemUsableForPlayer(item, sid, false) then
                                hasUpgradeBySlot[sid] = true
                                remainingSlots = remainingSlots - 1
                            end
                        end
                    end
                end
            end
        end
    end

    for i = 1, #SLOT_DEFS do
        local def = SLOT_DEFS[i]
        local sBtn = slotButtons[def.slotID]
        if sBtn then
            if hasUpgradeBySlot[def.slotID] then
                upgradeSlotCount = upgradeSlotCount + 1
                sBtn.arrowBtn:Show()
            else
                sBtn.arrowBtn:Hide()
            end
        end
    end

    if mainFrame.charSummaryTxt then
        local okN, pName = ns:SafeGlobal("UnitName", "player")
        local avgIlvl = (equippedCount > 0) and math.floor((totalIlvl / equippedCount) + 0.5) or 0
        mainFrame.charSummaryTxt:SetText(string.format("%s  |cff9aa8bc•  Ort. iLvl %d|r", (okN and ns:IsSafeString(pName)) and pName or className, avgIlvl))
    end
    if mainFrame.upgradeSummaryTxt then
        if upgradeSlotCount > 0 then
            mainFrame.upgradeSummaryTxt:SetText(string.format("%d slotta yukseltme", upgradeSlotCount))
            mainFrame.upgradeSummaryTxt:SetTextColor(0.35, 1.0, 0.52)
        else
            mainFrame.upgradeSummaryTxt:SetText("Yukseltme yok")
            mainFrame.upgradeSummaryTxt:SetTextColor(0.60, 0.68, 0.78)
        end
    end

    -- 2) Coklu Efsun/Stat chiplerini, silah siniflandirma seridini ve sinif ayar panelini guncelle
    for i = 1, #statFilterBtns do
        local sChip = statFilterBtns[i]
        if sChip and sChip._statKey then
            SetChipVisual(sChip, selectedStats[sChip._statKey] == true, 0.28, 0.90, 0.58)
        end
    end
    RefreshWeaponFilterBar()
    RefreshClassPrefsPanel()

    -- 3) Sag listede secili slotun AH esyalarini goster
    local selDef = SLOT_BY_ID[selectedSlotID] or SLOT_DEFS[1]
    local eqSel = GetEquippedSlotInfo(selDef.slotID)
    local curIlvl = (eqSel and eqSel.ilvl) or 0
    local items = GetUpgradesForSlot(selDef.slotID, onlyUpgradesFilter, true)

    mainFrame.listHdr:SetText(string.format("%s  |cff9aa8bc(Mevcut: %d iLvl)|r  —  %d esya", selDef.name, curIlvl, #items))

    if #items == 0 then
        for i = 1, #listRows do listRows[i]:Hide() end
        if totalCached == 0 then
            mainFrame.emptyListTxt:SetText("Henuz AH verisi yok.\nAuction House (Muzayede Evi) acip 'AH Tara' butonuna basin (veya Auctionator Full Scan yapin).")
        else
            mainFrame.emptyListTxt:SetText(string.format("Secili filtrelerde '%s' icin uygun AH esyasi bulunamadi.\n(Level araligi, silah filtresi veya %s Ayari'ni kontrol edin.)", selDef.name, classRule.label or className))
        end
        mainFrame.emptyListTxt:Show()
        mainFrame.scrollChild:SetHeight(1)
        return
    end

    mainFrame.emptyListTxt:Hide()
    local maxShow = math.min(#items, 150)
    local lazyLoadRequested = 0
    for i = 1, math.max(maxShow, #listRows) do
        local row = (i <= maxShow) and GetOrCreateListRow(mainFrame.scrollChild, i) or listRows[i]
        local item = (i <= maxShow) and items[i] or nil
        if row and item then
            if lazyLoadRequested < 15 and item.id and ((item.ilvl or 0) <= 0 or (type(item.name) == "string" and item.name:sub(1, 6) == "Item #")) then
                lazyLoadRequested = lazyLoadRequested + 1
                ns:TrySafeC("C_Item", "RequestLoadItemDataByID", item.id)
            end
            row.item = item
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", mainFrame.scrollChild, "TOPLEFT", 0, -((i - 1) * 48))
            row.icon:SetTexture(item.icon or "Interface\\Icons\\INV_Misc_QuestionMark")

            local r, g, b = GetQualityRGB(item.quality)
            row.qStrip:SetColorTexture(r, g, b, 0.92)
            row.iconFrame:SetBackdropBorderColor(r, g, b, 0.85)
            row.nameTxt:SetText(item.name or "?")
            row.nameTxt:SetTextColor(r, g, b)

            local typeTag = GetItemTypeBadge(item)
            local tagStr = (typeTag ~= "") and ("|cff66c8ff[" .. typeTag .. "]|r  ") or ""

            local diff = (item.ilvl or 0) - curIlvl
            local diffStr = ""
            if diff > 0 then
                diffStr = string.format(" |cff33ff66(+%d)|r", diff)
            elseif diff < 0 then
                diffStr = string.format(" |cffff5555(%d)|r", diff)
            end
            local statStr = FormatItemStatSummary(item)
            row.subTxt:SetText(string.format("%siLvl %d%s  •  Lv %d%s", tagStr, item.ilvl or 0, diffStr, item.reqLvl or 1, statStr))
            row.priceTxt:SetText(FormatGold(item.price))
            row:Show()
        elseif row then
            row:Hide()
        end
    end
    mainFrame.scrollChild:SetHeight(maxShow * 48 + 4)
    mainFrame.scroll:SetVerticalScroll(0)
end

function GearAdvisor:Toggle()
    if ns:IsInCombat() then
        ns:Print("Savas sirasinda ekipman penceresi acilamaz.")
        return
    end
    local f = EnsureMainFrame()
    if f:IsShown() then f:Hide() else f:Show() end
end

-- =================================================================
-- MINIMAP BUTONU (OneForAll ikonunun hemen yaninda) + C PENCERE KISAYOLU
-- =================================================================
local function PositionMinimapButton(angle)
    if not minimapBtn or not _G.Minimap then return end
    local half = (_G.Minimap:GetWidth() or 140) / 2
    local radius = half + 5
    local rad = math.rad(angle or 252)
    local x, y = math.cos(rad), math.sin(rad)
    minimapBtn:ClearAllPoints()
    minimapBtn:SetPoint("CENTER", _G.Minimap, "CENTER", x * radius, y * radius)
end

local function CreateMinimapButton()
    if minimapBtn or not _G.Minimap then return end

    local btn = CreateFrame("Button", "QuestGoToZGearMinimapBtn", _G.Minimap, "BackdropTemplate")
    btn:SetSize(28, 28)
    btn:SetFrameStrata("MEDIUM")
    btn:SetFrameLevel(8)
    btn:SetBackdrop({
        bgFile = WHITE_TEX,
        edgeFile = WHITE_TEX,
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    btn:SetBackdropColor(0.05, 0.08, 0.14, 0.92)
    btn:SetBackdropBorderColor(1.0, 0.82, 0.25, 0.90)

    local icon = btn:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", 2, -2)
    icon:SetPoint("BOTTOMRIGHT", -2, 2)
    icon:SetTexture("Interface\\Icons\\INV_Chest_Plate06")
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
            if ns.db then ns.db.gearMinimapAngle = ang end
            PositionMinimapButton(ang)
        end)
    end)
    btn:SetScript("OnDragStop", function(selfB)
        dragging = false
        selfB:SetScript("OnUpdate", nil)
    end)
    btn:SetScript("OnClick", function()
        GearAdvisor:Toggle()
    end)
    btn:SetScript("OnEnter", function(selfB)
        if not GameTooltip then return end
        GameTooltip:SetOwner(selfB, "ANCHOR_LEFT")
        GameTooltip:SetText("QuestGoToZ — AH Ekipman Yukseltme", 1, 0.85, 0.2)
        GameTooltip:AddLine("Sol tik: Karakter & AH yukseltme ekranini ac", 0.85, 0.90, 0.96)
        GameTooltip:AddLine("Surukle: Minimap kenarinda konum degistir", 0.65, 0.72, 0.82)
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)

    minimapBtn = btn

    -- OneForAll ikonu varsa onun hemen yanina yerlestir
    local angle = (ns.db and ns.db.gearMinimapAngle) or 252
    if type(_G.OneForAllDB) == "table" and ns:IsSafeNumber(_G.OneForAllDB.minimapAngle)
        and (not ns.db or ns.db.gearMinimapAngle == ns.DEFAULTS.gearMinimapAngle) then
        angle = (_G.OneForAllDB.minimapAngle + 27) % 360
    end
    PositionMinimapButton(angle)
end

-- AH penceresi acilinca ustte UIParent-parented hizli "AH Tara" butonu
local function EnsureAHScanButton()
    if ahScanBtn then return ahScanBtn end
    ahScanBtn = CreateActionBtn(UIParent, 118, 22, "AH Tara (Frkn)", function()
        GearAdvisor:StartAHScan()
    end)
    ahScanBtn:SetFrameStrata("HIGH")
    ahScanBtn:Hide()
    return ahScanBtn
end

-- C penceresi (CharacterFrame) acilinca sag ustte UIParent-parented kisayol butonu
local function EnsureCharacterQuickButton()
    if charQuickBtn then return charQuickBtn end
    charQuickBtn = CreateActionBtn(UIParent, 98, 20, "AH Yukseltme", function()
        GearAdvisor:Toggle()
    end)
    charQuickBtn:SetFrameStrata("HIGH")
    charQuickBtn:Hide()
    return charQuickBtn
end

function GearAdvisor:RefreshButtons()
    local show = (not ns.db) or (ns.db.showGearAdvisorBtn ~= false)
    if minimapBtn then
        minimapBtn:SetShown(show)
    end
    if not show and charQuickBtn then
        charQuickBtn:Hide()
    end
    if ahScanBtn then
        local showAH = IsAHScanEnabled() and _G.AuctionHouseFrame and _G.AuctionHouseFrame:IsShown()
        ahScanBtn:SetShown(showAH and true or false)
    end
end

local function HookAuctionatorEvents()
    if auctionatorHooked then return end
    if type(_G.Auctionator) ~= "table" or type(_G.Auctionator.EventBus) ~= "table"
        or type(_G.Auctionator.EventBus.Register) ~= "function" then
        return
    end
    local events = {}
    if type(_G.Auctionator.FullScan) == "table" and type(_G.Auctionator.FullScan.Events) == "table" then
        if _G.Auctionator.FullScan.Events.ScanComplete then
            table.insert(events, _G.Auctionator.FullScan.Events.ScanComplete)
        end
    end
    if type(_G.Auctionator.IncrementalScan) == "table" and type(_G.Auctionator.IncrementalScan.Events) == "table" then
        if _G.Auctionator.IncrementalScan.Events.ScanComplete then
            table.insert(events, _G.Auctionator.IncrementalScan.Events.ScanComplete)
        end
    end
    if #events == 0 then return end

    auctionatorHooked = true
    local listener = {
        ReceiveEvent = function()
            if scanActive or not IsAHScanEnabled() then return end
            local imp = TryImportExternalAHData(true)
            if imp > 0 and mainFrame and mainFrame:IsShown() then
                GearAdvisor:RefreshAll()
            end
        end,
    }
    pcall(_G.Auctionator.EventBus.Register, _G.Auctionator.EventBus, listener, events)
end

local evFrame = CreateFrame("Frame")
evFrame:RegisterEvent("REPLICATE_ITEM_LIST_UPDATE")
evFrame:RegisterEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
evFrame:RegisterEvent("AUCTION_HOUSE_BROWSE_RESULTS_ADDED")
evFrame:RegisterEvent("GET_ITEM_INFO_RECEIVED")
evFrame:RegisterEvent("AUCTION_HOUSE_SHOW")
evFrame:RegisterEvent("AUCTION_HOUSE_CLOSED")
evFrame:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
evFrame:SetScript("OnEvent", function(_, event, arg1, arg2)
    if event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" or event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then
        if IsAHScanEnabled() then
            OnBrowseResultsEvent()
        end
    elseif event == "REPLICATE_ITEM_LIST_UPDATE" then
        if IsAHScanEnabled() and scanMode ~= "browse" then
            BeginReadingReplicateData()
        end
    elseif event == "GET_ITEM_INFO_RECEIVED" then
        local itemID = arg1
        if arg2 and ns:IsSafeNumber(itemID) and itemID > 0 then
            local bucket = pendingItemByID[itemID]
            if type(bucket) == "table" then
                pendingItemByID[itemID] = nil
                local updatedAny = false
                for _, it in pairs(bucket) do
                    local okInfo, iName, iLink, iQual, iLvl, reqLvl = ns:TrySafeC("C_Item", "GetItemInfo", it.link or itemID)
                    if okInfo and ns:IsSafeString(iName) then
                        it.name = iName
                        if ns:IsSafeString(iLink) then it.link = iLink end
                        if ns:IsSafeNumber(iQual) then it.quality = iQual end
                        local rIlvl = GetSafeItemLevel(it.link)
                        if rIlvl > 0 then it.ilvl = rIlvl elseif ns:IsSafeNumber(iLvl) and iLvl > 0 then it.ilvl = math.floor(iLvl) end
                        if ns:IsSafeNumber(reqLvl) then it.reqLvl = reqLvl end
                        updatedAny = true
                    end
                end
                if updatedAny and mainFrame and mainFrame:IsShown() and not itemRefreshPending then
                    itemRefreshPending = true
                    if _G.C_Timer and type(_G.C_Timer.After) == "function" then
                        _G.C_Timer.After(0.35, function()
                            itemRefreshPending = false
                            if mainFrame and mainFrame:IsShown() then GearAdvisor:RefreshAll() end
                        end)
                    else
                        itemRefreshPending = false
                        GearAdvisor:RefreshAll()
                    end
                end
            end
        end
    elseif event == "AUCTION_HOUSE_SHOW" then
        HookAuctionatorEvents()
        if IsAHScanEnabled() and not ns:IsInCombat() and _G.AuctionHouseFrame then
            local b = EnsureAHScanButton()
            b:ClearAllPoints()
            b:SetPoint("TOPRIGHT", _G.AuctionHouseFrame, "TOPRIGHT", -34, -2)
            b:Show()
        elseif ahScanBtn then
            ahScanBtn:Hide()
        end
        if mainFrame and mainFrame:IsShown() then
            GearAdvisor:RefreshAll()
        end
    elseif event == "AUCTION_HOUSE_CLOSED" then
        if scanActive and scanMode == "browse" then
            FinishScan("AH kapatildi — o ana kadar bulunan esyalar kaydedildi.")
        end
        if ahScanBtn then ahScanBtn:Hide() end
        if mainFrame and mainFrame:IsShown() then
            GearAdvisor:RefreshAll()
        end
    elseif event == "PLAYER_EQUIPMENT_CHANGED" then
        if mainFrame and mainFrame:IsShown() then
            GearAdvisor:RefreshAll()
        end
    end
end)

ns:RegisterCallback("PLAYER_LOGIN", function()
    CreateMinimapButton()
    GearAdvisor:RefreshButtons()
    HookAuctionatorEvents()

    if type(_G.CharacterFrame) == "table" and type(_G.CharacterFrame.HookScript) == "function" then
        _G.CharacterFrame:HookScript("OnShow", function()
            if ns:IsInCombat() or (ns.db and ns.db.showGearAdvisorBtn == false) then return end
            local qb = EnsureCharacterQuickButton()
            qb:ClearAllPoints()
            qb:SetPoint("BOTTOMRIGHT", _G.CharacterFrame, "TOPRIGHT", -28, 2)
            qb:Show()
        end)
        _G.CharacterFrame:HookScript("OnHide", function()
            if charQuickBtn then charQuickBtn:Hide() end
        end)
    end
end)

ns:RegisterCallback("CONFIG_CHANGED", function()
    GearAdvisor:RefreshButtons()
end)
