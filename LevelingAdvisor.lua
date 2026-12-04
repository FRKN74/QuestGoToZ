local _, ns = ...

local Advisor = {}
ns.LevelingAdvisor = Advisor

local FONT_MAIN = "Fonts\\ARIALN.TTF"
local WHITE_TEX = "Interface\\Buttons\\WHITE8X8"

-- =====================================================================
-- 1. ALLIANCE 1-60 BOLGE ROTASI (Seviye Araligina Gore Onerilen Bolgeler)
-- =====================================================================
local ALLIANCE_ZONES = {
    { mapID = 37,  name = "Elwynn Forest",        minLv = 1,  maxLv = 12, nextZones = { "Westfall (10-20)", "Loch Modan (10-20)" } },
    { mapID = 27,  name = "Dun Morogh",           minLv = 1,  maxLv = 12, nextZones = { "Loch Modan (10-20)", "Westfall (10-20)" } },
    { mapID = 57,  name = "Teldrassil",           minLv = 1,  maxLv = 12, nextZones = { "Darkshore (10-20)", "Westfall (10-20)" } },
    { mapID = 52,  name = "Westfall",             minLv = 10, maxLv = 20, nextZones = { "Redridge Mountains (15-25)", "Loch Modan (10-20)" } },
    { mapID = 48,  name = "Loch Modan",           minLv = 10, maxLv = 20, nextZones = { "Redridge Mountains (15-25)", "Wetlands (20-30)" } },
    { mapID = 62,  name = "Darkshore",            minLv = 10, maxLv = 20, nextZones = { "Ashenvale (18-30)", "Redridge Mountains (15-25)" } },
    { mapID = 49,  name = "Redridge Mountains",   minLv = 15, maxLv = 25, nextZones = { "Duskwood (18-30)", "Wetlands (20-30)" } },
    { mapID = 47,  name = "Duskwood",             minLv = 18, maxLv = 30, nextZones = { "Wetlands (20-30)", "Stranglethorn Vale (30-45)" } },
    { mapID = 56,  name = "Wetlands",             minLv = 20, maxLv = 30, nextZones = { "Duskwood (18-30)", "Hillsbrad / Arathi (28-38)" } },
    { mapID = 63,  name = "Ashenvale",            minLv = 18, maxLv = 30, nextZones = { "Wetlands (20-30)", "Desolace (30-40)" } },
    { mapID = 25,  name = "Hillsbrad Foothills",  minLv = 24, maxLv = 34, nextZones = { "Stranglethorn Vale (30-45)", "Arathi Highlands (30-40)" } },
    { mapID = 14,  name = "Arathi Highlands",     minLv = 30, maxLv = 40, nextZones = { "Stranglethorn Vale (30-45)", "Dustwallow Marsh (35-45)" } },
    { mapID = 224, name = "Stranglethorn Vale",   minLv = 30, maxLv = 45, nextZones = { "Tanaris (40-50)", "Dustwallow Marsh (35-45)" } },
    { mapID = 50,  name = "Northern Stranglethorn", minLv = 30, maxLv = 38, nextZones = { "Cape of Stranglethorn (35-45)", "Dustwallow Marsh (35-45)" } },
    { mapID = 210, name = "Cape of Stranglethorn",  minLv = 35, maxLv = 45, nextZones = { "Tanaris (40-50)", "Feralas (40-50)" } },
    { mapID = 66,  name = "Desolace",             minLv = 30, maxLv = 40, nextZones = { "Dustwallow Marsh (35-45)", "Tanaris (40-50)" } },
    { mapID = 70,  name = "Dustwallow Marsh",     minLv = 35, maxLv = 45, nextZones = { "Tanaris (40-50)", "Feralas (40-50)" } },
    { mapID = 15,  name = "Badlands",             minLv = 36, maxLv = 45, nextZones = { "Tanaris (40-50)", "Searing Gorge (45-52)" } },
    { mapID = 71,  name = "Tanaris",              minLv = 40, maxLv = 50, nextZones = { "Un'Goro Crater (48-55)", "Feralas (40-50)" } },
    { mapID = 69,  name = "Feralas",              minLv = 40, maxLv = 50, nextZones = { "Hinterlands (44-52)", "Un'Goro Crater (48-55)" } },
    { mapID = 26,  name = "The Hinterlands",      minLv = 44, maxLv = 52, nextZones = { "Un'Goro Crater (48-55)", "Searing Gorge (45-52)" } },
    { mapID = 32,  name = "Searing Gorge",        minLv = 45, maxLv = 52, nextZones = { "Un'Goro Crater (48-55)", "Felwood (48-55)" } },
    { mapID = 77,  name = "Felwood",              minLv = 48, maxLv = 55, nextZones = { "Winterspring (53-60)", "Western Plaguelands (51-58)" } },
    { mapID = 78,  name = "Un'Goro Crater",       minLv = 48, maxLv = 55, nextZones = { "Western Plaguelands (51-58)", "Winterspring (53-60)" } },
    { mapID = 22,  name = "Western Plaguelands",  minLv = 51, maxLv = 58, nextZones = { "Eastern Plaguelands (54-60)", "Winterspring (53-60)" } },
    { mapID = 23,  name = "Eastern Plaguelands",  minLv = 54, maxLv = 60, nextZones = { "Winterspring (53-60)", "Lv 60 Zindanlar" } },
    { mapID = 83,  name = "Winterspring",         minLv = 53, maxLv = 60, nextZones = { "Eastern Plaguelands (54-60)", "Lv 60 Zindanlar" } },
    { mapID = 36,  name = "Burning Steppes",      minLv = 50, maxLv = 58, nextZones = { "Eastern Plaguelands (54-60)", "Winterspring (53-60)" } },
}

-- =====================================================================
-- 2. ALLIANCE 1-60 YUKSEK XP ZINCIR KATALOGU (Step-by-Step)
-- =====================================================================
-- Her zincir: name, zone, minLv, estTotalXP, priority (1-3), steps = { qid1, qid2, ... }
local ALLIANCE_CHAINS = {
    -- Elwynn Forest (1-12)
    { name = "Kobold Temizligi",       zone = "Elwynn Forest",      minLv = 2,  estTotalXP = 1400,  priority = 2, steps = { 7, 15, 21 } },
    { name = "Goldshire Madenleri",    zone = "Elwynn Forest",      minLv = 5,  estTotalXP = 2600,  priority = 3, steps = { 54, 62, 76, 40, 35, 37, 52 } },
    { name = "Goldtooth & Hogger",     zone = "Elwynn Forest",      minLv = 7,  estTotalXP = 2400,  priority = 3, steps = { 85, 86, 84, 87, 176 } },

    -- Westfall (10-20)
    { name = "Halk Milisleri",         zone = "Westfall",           minLv = 12, estTotalXP = 4200,  priority = 3, steps = { 12, 13, 14 } },
    { name = "Defias Kardesligi",      zone = "Westfall",           minLv = 14, estTotalXP = 9800,  priority = 3, steps = { 65, 132, 135, 141, 142, 155, 166 } },
    { name = "Westfall Yahni",         zone = "Westfall",           minLv = 10, estTotalXP = 2100,  priority = 2, steps = { 36, 38 } },

    -- Redridge Mountains (15-25)
    { name = "Blackrock Tehdidi",      zone = "Redridge Mountains", minLv = 18, estTotalXP = 7500,  priority = 3, steps = { 20, 115, 19, 128 } },
    { name = "Firtinakent Habercisi",  zone = "Redridge Mountains", minLv = 15, estTotalXP = 6400,  priority = 3, steps = { 120, 121, 143, 144, 145, 146 } },
    { name = "Verner & Kuyruklar",     zone = "Redridge Mountains", minLv = 16, estTotalXP = 3900,  priority = 2, steps = { 118, 119, 122 } },

    -- Duskwood (18-30)
    { name = "Stalvan Efsanesi",       zone = "Duskwood",           minLv = 22, estTotalXP = 18500, priority = 3, steps = { 66, 67, 68, 69, 70, 72, 74, 75, 78, 79, 80, 97, 98 } },
    { name = "Gece Nobeti",            zone = "Duskwood",           minLv = 19, estTotalXP = 6800,  priority = 3, steps = { 56, 57, 58 } },
    { name = "Sven & Morbent Fel",     zone = "Duskwood",           minLv = 21, estTotalXP = 15200, priority = 3, steps = { 95, 230, 262, 265, 266, 453, 268, 323, 269, 270, 55 } },
    { name = "Mumyacinin Gelini",      zone = "Duskwood",           minLv = 24, estTotalXP = 11400, priority = 3, steps = { 227, 228, 229, 231, 253 } },
    { name = "Yildizlara Bak",         zone = "Duskwood",           minLv = 22, estTotalXP = 7200,  priority = 2, steps = { 174, 175, 177, 181 } },

    -- Wetlands (20-30)
    { name = "Yesil Koruyucu",         zone = "Wetlands",           minLv = 21, estTotalXP = 7900,  priority = 3, steps = { 463, 276, 277, 275 } },
    { name = "Lanetli Murettebat",     zone = "Wetlands",           minLv = 23, estTotalXP = 10500, priority = 3, steps = { 288, 289, 290, 292, 293 } },
    { name = "Dragonmaw & Nek'rosh",   zone = "Wetlands",           minLv = 25, estTotalXP = 9200,  priority = 3, steps = { 473, 464, 465, 474 } },

    -- Stranglethorn Vale (30-45)
    { name = "Nesingwary: Kaplan",     zone = "Stranglethorn Vale", minLv = 30, estTotalXP = 11500, priority = 3, steps = { 185, 186, 187, 188 } },
    { name = "Nesingwary: Panter",     zone = "Stranglethorn Vale", minLv = 31, estTotalXP = 12200, priority = 3, steps = { 190, 191, 192, 193 } },
    { name = "Nesingwary: Raptor",     zone = "Stranglethorn Vale", minLv = 33, estTotalXP = 13500, priority = 3, steps = { 194, 195, 196, 197 } },
    { name = "Albay Kurzen",           zone = "Stranglethorn Vale", minLv = 32, estTotalXP = 14800, priority = 3, steps = { 203, 204, 205, 207, 202 } },
    { name = "Bloodsail Korsanlari",   zone = "Stranglethorn Vale", minLv = 38, estTotalXP = 16500, priority = 3, steps = { 595, 597, 599, 604, 608 } },

    -- Tanaris (40-50)
    { name = "Wastewander Adaleti",    zone = "Tanaris",            minLv = 41, estTotalXP = 13200, priority = 3, steps = { 1690, 1691, 1707 } },
    { name = "Guney Denizi Korsanlari",zone = "Tanaris",            minLv = 42, estTotalXP = 14500, priority = 3, steps = { 8365, 8366, 2876 } },
    { name = "Dunemaul & Bocekler",    zone = "Tanaris",            minLv = 45, estTotalXP = 15800, priority = 3, steps = { 5863, 3362, 82 } },

    -- Un'Goro Crater (48-55)
    { name = "Linken Macerasi",        zone = "Un'Goro Crater",     minLv = 50, estTotalXP = 32000, priority = 3, steps = { 3844, 3845, 3908, 3909, 3912, 3913, 3914, 3941, 3942, 3961, 3962 } },
    { name = "Un'Goro Gorilleri",      zone = "Un'Goro Crater",     minLv = 51, estTotalXP = 12800, priority = 2, steps = { 4289, 4301 } },
    { name = "Sefer Kurtarma",         zone = "Un'Goro Crater",     minLv = 49, estTotalXP = 11500, priority = 2, steps = { 3884, 3881 } },

    -- Western & Eastern Plaguelands (51-60)
    { name = "Scourge Kazanlari",      zone = "Western Plaguelands",minLv = 52, estTotalXP = 28500, priority = 3, steps = { 5092, 5215, 5216, 5219, 5222, 5225 } },
    { name = "Tirion Fordring",        zone = "Eastern Plaguelands",minLv = 55, estTotalXP = 34000, priority = 3, steps = { 5742, 5781, 5845, 5846, 5848, 5944 } },
}

-- Hizli arama indeksi: questID -> { chain = ..., stepIndex = i }
local QUEST_TO_CHAIN = {}
for cIdx = 1, #ALLIANCE_CHAINS do
    local ch = ALLIANCE_CHAINS[cIdx]
    for sIdx = 1, #ch.steps do
        QUEST_TO_CHAIN[ch.steps[sIdx]] = { chain = ch, stepIndex = sIdx }
    end
end

-- =====================================================================
-- 3. ZINCIR & XP ANALIZ MOTORU (Hibrit: Katalog + C_QuestLine API)
-- =====================================================================
local function FormatXP(xp)
    if not xp or xp <= 0 then return "?" end
    if xp >= 1000 then
        return string.format("%.1fk XP", xp / 1000)
    end
    return tostring(math.floor(xp + 0.5)) .. " XP"
end

-- Seviye bazli tahmini tek gorev XP'si (alinmamis gorevlerde API 0 donerse yedek)
local function EstimateQuestXPByLevel(qLevel)
    local lv = (ns:IsSafeNumber(qLevel) and qLevel > 0) and qLevel or (UnitLevel("player") or 10)
    if lv <= 10 then return 250 + lv * 55 end
    if lv <= 20 then return 750 + (lv - 10) * 85 end
    if lv <= 30 then return 1600 + (lv - 20) * 115 end
    if lv <= 40 then return 2800 + (lv - 30) * 145 end
    if lv <= 50 then return 4300 + (lv - 40) * 175 end
    return 6100 + (lv - 50) * 210
end

function Advisor:GetQuestXP(questID)
    if not ns:IsSafeNumber(questID) then return 0, false end
    local okXP, xpVal = ns:SafeGlobal("GetQuestLogRewardXP", questID)
    if okXP and ns:IsSafeNumber(xpVal) and xpVal > 0 then
        return xpVal, true
    end
    local okLv, qLv = ns:TrySafeC("C_QuestLog", "GetQuestDifficultyLevel", questID)
    if okLv and ns:IsSafeNumber(qLv) and qLv > 0 then
        return EstimateQuestXPByLevel(qLv), false
    end
    return EstimateQuestXPByLevel(UnitLevel("player") or 10), false
end

-- Bir gorevin zincir bilgisini dondurur (Adim X/Y, kalan toplam XP, sonraki adim)
function Advisor:GetChainInfo(questID, mapID)
    if not ns:IsSafeNumber(questID) then return nil end

    -- 1) Yerlesik Alliance 1-60 Katalogu
    local entry = QUEST_TO_CHAIN[questID]
    if entry then
        local ch = entry.chain
        local totalSteps = #ch.steps
        local idx = entry.stepIndex
        local remainingSteps = math.max(1, totalSteps - idx + 1)
        local estRemainingXP = math.floor((ch.estTotalXP * (remainingSteps / totalSteps)) + 0.5)
        local nextQID = (idx < totalSteps) and ch.steps[idx + 1] or nil
        return {
            name = ch.name,
            step = idx,
            total = totalSteps,
            remainingXP = estRemainingXP,
            totalXP = ch.estTotalXP,
            priority = ch.priority or 2,
            nextQuestID = nextQID,
            source = "catalog",
        }
    end

    -- 2) WoW Resmi C_QuestLine API'si (haritadaki dinamik zincirler)
    local useMap = mapID
    if not ns:IsSafeNumber(useMap) then
        local okM, m = ns:SafeC("C_Map", "GetBestMapForUnit", "player")
        if okM and ns:IsSafeNumber(m) then useMap = m end
    end
    if useMap then
        local okInfo, qlInfo = ns:TrySafeC("C_QuestLine", "GetQuestLineInfo", questID, useMap)
        if okInfo and type(qlInfo) == "table" and ns:IsSafeNumber(qlInfo.questLineID) then
            local okList, qList = ns:TrySafeC("C_QuestLine", "GetQuestLineQuests", qlInfo.questLineID)
            if okList and type(qList) == "table" and #qList >= 2 then
                local stepIdx = 1
                for i = 1, #qList do
                    if qList[i] == questID then
                        stepIdx = i
                        break
                    end
                end
                local remSteps = math.max(1, #qList - stepIdx + 1)
                local baseXP = self:GetQuestXP(questID)
                local remXP = math.floor(baseXP * remSteps * 1.1)
                local nextQID = (stepIdx < #qList) and qList[stepIdx + 1] or nil
                return {
                    name = (ns:IsSafeString(qlInfo.questLineName) and qlInfo.questLineName ~= "") and qlInfo.questLineName or "Gorev Zinciri",
                    step = stepIdx,
                    total = #qList,
                    remainingXP = remXP,
                    totalXP = math.floor(baseXP * #qList * 1.1),
                    priority = 2,
                    nextQuestID = nextQID,
                    source = "api",
                }
            end
        end
    end

    return nil
end

-- Bir gorev icin AL / ZINCIR / NORMAL / ATLA kararini uretir
function Advisor:EvaluateQuestVerdict(questID, mapID)
    local xp, isExact = self:GetQuestXP(questID)
    local chain = self:GetChainInfo(questID, mapID)
    local okTriv, isTriv = ns:TrySafeC("C_QuestLog", "IsQuestTrivial", questID)
    local isTrivial = (okTriv and isTriv == true) or false

    local playerLv = UnitLevel("player") or 10
    local baselineXP = EstimateQuestXPByLevel(playerLv)

    if isTrivial and not chain then
        return {
            tag = "ATLA",
            color = { 0.62, 0.65, 0.70 },
            summary = "Dusuk seviye (gri) - az XP",
            xp = xp,
            isExactXP = isExact,
            chain = nil,
            recommendAccept = false,
            scoreBonus = -20,
        }
    end

    if chain then
        local bonus = 24 + math.min(24, (chain.total - chain.step + 1) * 4)
        return {
            tag = string.format("ZINCIR %d/%d", chain.step, chain.total),
            color = { 1.0, 0.82, 0.22 },
            summary = string.format("%s | Kalan ~%s", chain.name, FormatXP(chain.remainingXP)),
            xp = xp,
            isExactXP = isExact,
            chain = chain,
            recommendAccept = true,
            scoreBonus = bonus,
        }
    end

    if xp >= baselineXP * 1.15 then
        return {
            tag = "AL • YUKSEK XP",
            color = { 0.25, 0.95, 0.42 },
            summary = string.format("Yuksek XP odulu (%s)", FormatXP(xp)),
            xp = xp,
            isExactXP = isExact,
            chain = nil,
            recommendAccept = true,
            scoreBonus = 18,
        }
    end

    return {
        tag = "NORMAL",
        color = { 0.72, 0.86, 1.0 },
        summary = string.format("Standart XP (%s)", FormatXP(xp)),
        xp = xp,
        isExactXP = isExact,
        chain = nil,
        recommendAccept = true,
        scoreBonus = 0,
    }
end

-- Oyuncunun seviyesine ve bulundugu haritaya gore bolge onerisi
function Advisor:GetZoneRecommendation()
    local playerLv = UnitLevel("player") or 1
    local okMap, mapID = ns:SafeC("C_Map", "GetBestMapForUnit", "player")
    local currentZone = nil
    if okMap and ns:IsSafeNumber(mapID) then
        for i = 1, #ALLIANCE_ZONES do
            if ALLIANCE_ZONES[i].mapID == mapID then
                currentZone = ALLIANCE_ZONES[i]
                break
            end
        end
    end

    -- Seviyeye en uygun bolgeleri bul
    local bestMatches = {}
    for i = 1, #ALLIANCE_ZONES do
        local z = ALLIANCE_ZONES[i]
        if playerLv >= z.minLv and playerLv <= z.maxLv then
            table.insert(bestMatches, z)
        end
    end

    local statusText = ""
    local nextText = ""
    if currentZone then
        if playerLv > currentZone.maxLv + 1 then
            statusText = string.format("%s (Lv %d-%d) artik senin icin dusuk!", currentZone.name, currentZone.minLv, currentZone.maxLv)
            nextText = "Onerilen gecis: " .. table.concat(currentZone.nextZones, " veya ")
        else
            statusText = string.format("%s (Lv %d-%d) - Seviyene uygun", currentZone.name, currentZone.minLv, currentZone.maxLv)
            nextText = "Sonraki bolge: " .. table.concat(currentZone.nextZones, " / ")
        end
    else
        if #bestMatches > 0 then
            local names = {}
            for i = 1, math.min(2, #bestMatches) do
                table.insert(names, string.format("%s (%d-%d)", bestMatches[i].name, bestMatches[i].minLv, bestMatches[i].maxLv))
            end
            statusText = string.format("Seviye %d Alliance Rota Onerisi", playerLv)
            nextText = "En iyi bolge: " .. table.concat(names, " veya ")
        else
            statusText = "Lv 60 - Maksimum Seviye"
            nextText = "Zindan ve Endgame gorevlerine gecebilirsin"
        end
    end

    return statusText, nextText, currentZone
end

-- =====================================================================
-- 4. NPC PENCERESINDE ANLIK ONERI SERIDI (QUEST_DETAIL & GOSSIP_SHOW)
-- =====================================================================
local npcBanner = nil

local function StyleText(fs, size, r, g, b)
    fs:SetFont(FONT_MAIN, size or 12, "")
    fs:SetShadowOffset(1, -1)
    fs:SetShadowColor(0, 0, 0, 1)
    if r then fs:SetTextColor(r, g, b) end
end

local function EnsureNpcBanner()
    if npcBanner then return npcBanner end

    local f = CreateFrame("Frame", "QuestGoToZNpcAdvisorBanner", UIParent, "BackdropTemplate")
    f:SetSize(330, 56)
    f:SetFrameStrata("DIALOG")
    f:SetBackdrop({
        bgFile = WHITE_TEX,
        edgeFile = WHITE_TEX,
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    f:SetBackdropColor(0.05, 0.08, 0.14, 0.94)
    f:SetBackdropBorderColor(0.95, 0.78, 0.25, 0.85)
    f:Hide()

    local tag = f:CreateFontString(nil, "OVERLAY")
    StyleText(tag, 12, 1.0, 0.84, 0.25)
    tag:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -8)
    f.tag = tag

    local xpTxt = f:CreateFontString(nil, "OVERLAY")
    StyleText(xpTxt, 11, 0.45, 0.95, 0.55)
    xpTxt:SetPoint("TOPRIGHT", f, "TOPRIGHT", -10, -8)
    f.xpTxt = xpTxt

    local sub = f:CreateFontString(nil, "OVERLAY")
    StyleText(sub, 11, 0.86, 0.90, 0.96)
    sub:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -25)
    sub:SetPoint("RIGHT", f, "RIGHT", -94, 0)
    sub:SetJustifyH("LEFT")
    f.sub = sub

    local btn = CreateFrame("Button", nil, f, "BackdropTemplate")
    btn:SetSize(82, 22)
    btn:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -8, 8)
    btn:SetBackdrop({
        bgFile = WHITE_TEX,
        edgeFile = WHITE_TEX,
        edgeSize = 1,
    })
    btn:SetBackdropColor(0.14, 0.45, 0.24, 0.95)
    btn:SetBackdropBorderColor(0.35, 0.85, 0.48, 0.90)
    local btxt = btn:CreateFontString(nil, "OVERLAY")
    StyleText(btxt, 11, 1, 1, 1)
    btxt:SetPoint("CENTER")
    btxt:SetText("Kabul Et")
    btn.txt = btxt
    f.actionBtn = btn

    npcBanner = f
    return f
end

local function HideNpcBanner()
    if npcBanner then npcBanner:Hide() end
end

local function ShowQuestDetailAdvice()
    local db = ns.db or ns.DEFAULTS
    if db.showLevelingAdvisor == false then HideNpcBanner(); return end
    if not QuestFrame or not QuestFrame:IsShown() then HideNpcBanner(); return end

    local okID, qid = ns:SafeGlobal("GetQuestID")
    if not okID or not ns:IsSafeNumber(qid) or qid <= 0 then
        HideNpcBanner()
        return
    end

    local v = Advisor:EvaluateQuestVerdict(qid)
    local f = EnsureNpcBanner()
    f:ClearAllPoints()
    f:SetPoint("BOTTOMLEFT", QuestFrame, "TOPLEFT", 4, 4)

    f.tag:SetText("[" .. v.tag .. "]")
    f.tag:SetTextColor(v.color[1], v.color[2], v.color[3])
    f.xpTxt:SetText((v.isExactXP and "" or "~") .. FormatXP(v.xp))
    f.sub:SetText(v.summary)
    f:SetBackdropBorderColor(v.color[1], v.color[2], v.color[3], 0.90)

    f.actionBtn.txt:SetText(v.recommendAccept and "Hemen Al" or "Yine de Al")
    f.actionBtn:SetBackdropColor(v.recommendAccept and 0.14 or 0.30, v.recommendAccept and 0.45 or 0.30, v.recommendAccept and 0.24 or 0.34, 0.95)
    f.actionBtn:SetScript("OnClick", function()
        if type(AcceptQuest) == "function" then
            pcall(AcceptQuest)
        end
    end)
    f.actionBtn:Show()
    f:Show()
end

local function ShowGossipAdvice()
    local db = ns.db or ns.DEFAULTS
    if db.showLevelingAdvisor == false then HideNpcBanner(); return end
    if not GossipFrame or not GossipFrame:IsShown() then HideNpcBanner(); return end
    if not C_GossipInfo or type(C_GossipInfo.GetAvailableQuests) ~= "function" then
        HideNpcBanner()
        return
    end

    local ok, avail = pcall(C_GossipInfo.GetAvailableQuests)
    if not ok or type(avail) ~= "table" or #avail == 0 then
        HideNpcBanner()
        return
    end

    local best = nil
    local bestVerdict = nil
    local chainCount = 0
    for i = 1, #avail do
        local q = avail[i]
        if type(q) == "table" and ns:IsSafeNumber(q.questID) then
            local v = Advisor:EvaluateQuestVerdict(q.questID)
            if v.chain then chainCount = chainCount + 1 end
            if not best or (v.scoreBonus > bestVerdict.scoreBonus) or (v.scoreBonus == bestVerdict.scoreBonus and v.xp > bestVerdict.xp) then
                best = q
                bestVerdict = v
            end
        end
    end

    if not best or not bestVerdict then HideNpcBanner(); return end

    local f = EnsureNpcBanner()
    f:ClearAllPoints()
    f:SetPoint("BOTTOMLEFT", GossipFrame, "TOPLEFT", 4, 4)

    f.tag:SetText(string.format("NPC Oneri (%d gorev%s)", #avail, chainCount > 0 and (" • " .. chainCount .. " zincir") or ""))
    f.tag:SetTextColor(bestVerdict.color[1], bestVerdict.color[2], bestVerdict.color[3])
    f.xpTxt:SetText(bestVerdict.tag)
    local bestTitle = (ns:IsSafeString(best.title) and best.title ~= "") and best.title or ("Gorev #" .. tostring(best.questID))
    f.sub:SetText("En iyi: " .. bestTitle .. " (" .. FormatXP(bestVerdict.xp) .. ")")
    f:SetBackdropBorderColor(bestVerdict.color[1], bestVerdict.color[2], bestVerdict.color[3], 0.90)

    f.actionBtn.txt:SetText("En Iyiyi Sec")
    f.actionBtn:SetBackdropColor(0.16, 0.42, 0.65, 0.95)
    f.actionBtn:SetScript("OnClick", function()
        if C_GossipInfo and type(C_GossipInfo.SelectAvailableQuest) == "function" then
            pcall(C_GossipInfo.SelectAvailableQuest, best.questID)
        end
    end)
    f.actionBtn:Show()
    f:Show()
end

-- =====================================================================
-- 5. ADIM ADIM LEVELING ROTA PANELI (/frkn rota)
-- =====================================================================
local routeFrame = nil
local routeRows = {}
local MAX_ROWS = 5

local function SaveRoutePos(f)
    if not ns.db or not f then return end
    local pt, _, rel, x, y = f:GetPoint(1)
    if pt then
        ns.db.routePos = { point = pt, relativePoint = rel or pt, x = math.floor((x or 0) + 0.5), y = math.floor((y or 0) + 0.5) }
    end
end

function Advisor:EnsureRouteFrame()
    if routeFrame then return routeFrame end

    local f = CreateFrame("Frame", "QuestGoToZRouteFrame", UIParent, "BackdropTemplate")
    f:SetSize(300, 212)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self)
        if not ns:IsInCombat() then self:StartMoving() end
    end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SaveRoutePos(self)
    end)
    f:SetBackdrop({
        bgFile = WHITE_TEX,
        edgeFile = WHITE_TEX,
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    f:SetBackdropColor(0.04, 0.06, 0.11, 0.86)
    f:SetBackdropBorderColor(0.95, 0.78, 0.28, 0.55)

    local pos = (ns.db and ns.db.routePos) or { point = "TOPLEFT", relativePoint = "TOPLEFT", x = 22, y = -260 }
    f:SetPoint(pos.point, UIParent, pos.relativePoint, pos.x, pos.y)

    -- Baslik
    local hdr = f:CreateFontString(nil, "OVERLAY")
    StyleText(hdr, 12, 1.0, 0.84, 0.28)
    hdr:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -8)
    hdr:SetText("Alliance 1-60 Leveling Rotasi")

    local closeBtn = CreateFrame("Button", nil, f)
    closeBtn:SetSize(18, 18)
    closeBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -6)
    local closeTxt = closeBtn:CreateFontString(nil, "OVERLAY")
    StyleText(closeTxt, 12, 0.85, 0.50, 0.50)
    closeTxt:SetPoint("CENTER")
    closeTxt:SetText("X")
    closeBtn:SetScript("OnClick", function() f:Hide() end)

    -- Bolge durumu & Sonraki bolge
    local zoneTxt = f:CreateFontString(nil, "OVERLAY")
    StyleText(zoneTxt, 10.5, 0.78, 0.90, 1.0)
    zoneTxt:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -25)
    zoneTxt:SetPoint("RIGHT", f, "RIGHT", -10, 0)
    zoneTxt:SetJustifyH("LEFT")
    f.zoneTxt = zoneTxt

    local nextZoneTxt = f:CreateFontString(nil, "OVERLAY")
    StyleText(nextZoneTxt, 10, 0.65, 0.75, 0.86)
    nextZoneTxt:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -39)
    nextZoneTxt:SetPoint("RIGHT", f, "RIGHT", -10, 0)
    nextZoneTxt:SetJustifyH("LEFT")
    f.nextZoneTxt = nextZoneTxt

    -- Ayirici
    local sep = f:CreateTexture(nil, "ARTWORK")
    sep:SetHeight(1)
    sep:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -55)
    sep:SetPoint("TOPRIGHT", f, "TOPRIGHT", -8, -55)
    sep:SetColorTexture(1, 1, 1, 0.14)

    -- En iyi 5 adim satirlari
    for i = 1, MAX_ROWS do
        local row = CreateFrame("Button", nil, f, "BackdropTemplate")
        row:SetSize(284, 28)
        row:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -60 - ((i - 1) * 30))
        row:SetBackdrop({ bgFile = WHITE_TEX })
        row:SetBackdropColor(0.08, 0.11, 0.18, 0.65)
        row:SetScript("OnEnter", function(self) self:SetBackdropColor(0.14, 0.20, 0.32, 0.90) end)
        row:SetScript("OnLeave", function(self) self:SetBackdropColor(0.08, 0.11, 0.18, 0.65) end)

        local stepBadge = row:CreateFontString(nil, "OVERLAY")
        StyleText(stepBadge, 10, 1.0, 0.84, 0.28)
        stepBadge:SetPoint("TOPLEFT", row, "TOPLEFT", 6, -3)
        row.badge = stepBadge

        local xpBadge = row:CreateFontString(nil, "OVERLAY")
        StyleText(xpBadge, 10, 0.45, 0.95, 0.55)
        xpBadge:SetPoint("TOPRIGHT", row, "TOPRIGHT", -6, -3)
        row.xp = xpBadge

        local title = row:CreateFontString(nil, "OVERLAY")
        StyleText(title, 11, 0.95, 0.97, 1.0)
        title:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 6, 3)
        title:SetPoint("RIGHT", row, "RIGHT", -6, 0)
        title:SetJustifyH("LEFT")
        title:SetWordWrap(false)
        row.title = title

        row:Hide()
        routeRows[i] = row
    end

    f:Hide()
    routeFrame = f
    return f
end

function Advisor:RefreshRouteFrame()
    if not routeFrame or not routeFrame:IsShown() then return end

    local statusTxt, nextTxt = self:GetZoneRecommendation()
    routeFrame.zoneTxt:SetText(statusTxt)
    routeFrame.nextZoneTxt:SetText(nextTxt)

    local candidates = (ns.SmartQuest and ns.SmartQuest.EvaluateAllCandidates)
        and ns.SmartQuest:EvaluateAllCandidates(nil) or {}

    for i = 1, MAX_ROWS do
        local row = routeRows[i]
        local c = candidates[i]
        if c then
            local actionLbl = c.isComplete and "TESLIM ET" or (c.isAvailable and "AL" or "YAP")
            local badgeColor = c.isComplete and { 0.30, 0.95, 0.45 } or (c.isAvailable and { 1.0, 0.82, 0.22 } or { 0.50, 0.82, 1.0 })
            local chainTxt = ""
            if c.chainInfo then
                chainTxt = string.format(" | Zincir %d/%d", c.chainInfo.step, c.chainInfo.total)
            end
            row.badge:SetText(string.format("%d. %s%s (%dm)", i, actionLbl, chainTxt, math.floor((c.dist or 0) + 0.5)))
            row.badge:SetTextColor(badgeColor[1], badgeColor[2], badgeColor[3])

            local showXP = (c.chainInfo and c.chainInfo.remainingXP and c.chainInfo.remainingXP > (c.xp or 0))
                and ("~" .. FormatXP(c.chainInfo.remainingXP))
                or FormatXP(c.xp or 0)
            row.xp:SetText(showXP)
            row.title:SetText(c.title or ("Gorev #" .. tostring(c.questID)))

            local cap = c
            row:SetScript("OnClick", function()
                if cap.isAvailable and ns.SetCustomWaypoint then
                    ns:SetCustomWaypoint(cap.mapID, cap.x, cap.y, "[AL] " .. (cap.title or "Gorev"))
                elseif ns.SetQuestWaypoint then
                    ns:SetQuestWaypoint(cap.questID)
                end
            end)
            row:Show()
        else
            row:Hide()
        end
    end
end

function Advisor:ToggleRouteFrame()
    local f = self:EnsureRouteFrame()
    if f:IsShown() then
        f:Hide()
    else
        f:Show()
        self:RefreshRouteFrame()
    end
end

-- =====================================================================
-- 6. EVENT BAGLANTILARI
-- =====================================================================
local evFrame = CreateFrame("Frame")
evFrame:RegisterEvent("QUEST_DETAIL")
evFrame:RegisterEvent("GOSSIP_SHOW")
evFrame:RegisterEvent("QUEST_FINISHED")
evFrame:RegisterEvent("GOSSIP_CLOSED")
evFrame:RegisterEvent("QUEST_ACCEPTED")
evFrame:RegisterEvent("QUEST_TURNED_IN")
evFrame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
evFrame:RegisterEvent("PLAYER_LEVEL_UP")

evFrame:SetScript("OnEvent", function(_, event)
    if event == "QUEST_DETAIL" then
        C_Timer.After(0.05, ShowQuestDetailAdvice)
    elseif event == "GOSSIP_SHOW" then
        C_Timer.After(0.05, ShowGossipAdvice)
    elseif event == "QUEST_FINISHED" or event == "GOSSIP_CLOSED" then
        HideNpcBanner()
    else
        if routeFrame and routeFrame:IsShown() then
            C_Timer.After(0.2, function() Advisor:RefreshRouteFrame() end)
        end
    end
end)
