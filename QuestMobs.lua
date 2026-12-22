local _, ns = ...

local QuestMobs = {}
ns.QuestMobs = QuestMobs

-- Blizzard nameplate tablolarini taint etmemek icin rozetler harici tabloda tutulur
local nameplateBadges = {}
local activeUnits = {} -- [unit] = nameplate
local activeMobQuestMap = {} -- [npcID] = { questID, questTitle, isLoot, progress, objectiveText }
local activeMobQuestMapByName = {} -- [lowerName] = { questID, questTitle, isLoot, progress, objectiveText }
local mobCacheDirty = true
local partyMobQuestMap = {} -- [npcID] = { { questID, questTitle, isLoot, members = { { name, text } } }, ... }
local partyMobQuestMapByName = {} -- [lowerName] = { ... }
local partyMobCacheDirty = true

local LINE_TYPE_QUEST_TITLE = Enum and Enum.TooltipDataLineType and Enum.TooltipDataLineType.QuestTitle
local LINE_TYPE_QUEST_OBJECTIVE = Enum and Enum.TooltipDataLineType and Enum.TooltipDataLineType.QuestObjective

local ICON_LOOT  = "Interface\\Cursor\\Pickup" -- Toplama / slottan dusen esya icin el ikonu
local ICON_KILL  = "Interface\\Cursor\\Attack" -- Oldurme gorevi icin kilic ikonu
local ICON_PARTY = "Interface\\Icons\\INV_Misc_GroupLooking" -- Gruptaki baska birine ait gorev ikonu

-- Birim GUID'inden NPC ID cikarir (Creature-0-xxxx-xxxx-xxxx-NPCID-xxxx)
local function GetUnitNpcID(unit)
    local okGuid, guid = ns:SafeGlobal("UnitGUID", unit)
    if not okGuid or not ns:IsSafeString(guid) then
        return nil
    end
    local unitType, _, _, _, _, npcIDStr = strsplit("-", guid)
    if unitType == "Creature" or unitType == "Vehicle" then
        return tonumber(npcIDStr)
    end
    return nil
end

-- Hedef metninden sayi, tire ve bosluklari temizleyip saf hedef adini cikarir
local function NormalizeObjectiveName(text)
    if not ns:IsSafeString(text) then
        return nil
    end
    local s = string.lower(text)
    s = s:gsub("%d+%s*/%s*%d+", "")
    s = s:gsub("%d+%s*%%", "")
    s = s:gsub("[%:%-%(%)%.]", " ")
    s = s:gsub("%s+", " ")
    s = s:gsub("^%s+", ""):gsub("%s+$", "")
    return (s ~= "") and s or nil
end

-- Gorev hedefinin esya dusurme/toplama (item/object) mi yoksa oldurme (monster) mi oldugunu belirler
local function IsLootObjective(questID, objectiveText, numFulfilled, numRequired)
    if ns:IsSafeNumber(questID) then
        local okObj, objectives = ns:TrySafeC("C_QuestLog", "GetQuestObjectives", questID)
        if okObj and type(objectives) == "table" then
            local normTarget = NormalizeObjectiveName(objectiveText)
            local hasAnyItem = false
            local hasAnyMonster = false
            local countMatchedType = nil

            for i = 1, #objectives do
                local obj = objectives[i]
                if type(obj) == "table" and not obj.finished then
                    local oType = obj.type
                    -- 1) Normalize edilmis hedef metni eslesiyorsa kesin tipi dondur
                    if normTarget and ns:IsSafeString(obj.text) then
                        local normObj = NormalizeObjectiveName(obj.text)
                        if normObj and (normTarget == normObj or normTarget:find(normObj, 1, true) or normObj:find(normTarget, 1, true)) then
                            if oType == "item" or oType == "object" then
                                return true
                            elseif oType == "monster" then
                                return false
                            end
                        end
                    end
                    -- 2) Sayi eslesmesi yedegi
                    if not countMatchedType and ns:IsSafeNumber(numFulfilled) and ns:IsSafeNumber(numRequired)
                        and ns:IsSafeNumber(obj.numFulfilled) and ns:IsSafeNumber(obj.numRequired)
                        and obj.numFulfilled == numFulfilled and obj.numRequired == numRequired then
                        countMatchedType = oType
                    end
                    if oType == "item" or oType == "object" then
                        hasAnyItem = true
                    elseif oType == "monster" then
                        hasAnyMonster = true
                    end
                end
            end

            if hasAnyItem and not hasAnyMonster then
                return true
            elseif hasAnyMonster and not hasAnyItem then
                return false
            elseif countMatchedType == "item" or countMatchedType == "object" then
                return true
            elseif countMatchedType == "monster" then
                return false
            end
        end
    end

    -- Yedek: hedef metnine gore ayirt et
    if ns:IsSafeString(objectiveText) then
        local lower = string.lower(objectiveText)
        if lower:find("slain", 1, true) or lower:find("killed", 1, true)
            or lower:find("defeated", 1, true) or lower:find("destroy", 1, true)
            or lower:find("oldur", 1, true) then
            return false
        end
        return true
    end
    return false
end

-- Bir hedefin metninden ilerleme bilgisini cikarir (orn. "3/8" veya "65%")
local function ExtractProgressText(text)
    if not ns:IsSafeString(text) then
        return nil
    end
    local cur, maxVal = text:match("(%d+)%s*/%s*(%d+)")
    if cur and maxVal then
        local cNum, mNum = tonumber(cur), tonumber(maxVal)
        if cNum and mNum and mNum > 0 then
            if cNum >= mNum then
                return nil, true -- Tamamlanmis
            end
            return cur .. "/" .. maxVal, false
        end
    end
    local pct = text:match("(%d+)%%")
    if pct then
        local pNum = tonumber(pct)
        if pNum and pNum >= 100 then
            return nil, true
        end
        return pct .. "%", false
    end
    return nil, false
end

-- Dungeon / Raid / PvP instance icinde Midnight nameplate kisitlamasi nedeniyle rozetleri kapat
local function IsRestrictedInstance()
    local okInst, inInstance, instType = ns:SafeGlobal("IsInInstance")
    if okInst and ns:IsSafeBoolean(inInstance) and inInstance then
        if not ns:IsSafeString(instType) or instType ~= "none" then
            return true
        end
    end
    return false
end

local function HideAllNameplateBadges()
    for _, badge in pairs(nameplateBadges) do
        badge:Hide()
    end
end

-- QuestieDB + Aktif Gorev Gunlugu ile NPC -> Kes/Topla haritasini gunceller
local function RebuildActiveMobQuestMap()
    mobCacheDirty = false
    wipe(activeMobQuestMap)
    wipe(activeMobQuestMapByName)

    local qdb = _G.QuestDB
    if type(qdb) ~= "table" or type(qdb.Get) ~= "function" then
        return
    end
    local ndb = _G.NpcDB
    local idb = _G.ItemDB

    local okNum, numEntries = ns:TrySafeC("C_QuestLog", "GetNumQuestLogEntries")
    if not okNum or not ns:IsSafeNumber(numEntries) then
        return
    end

    local function FindMatchingObjective(objectives, targetType, hintName)
        if type(objectives) ~= "table" or #objectives == 0 then
            return nil, false
        end
        local lowerHint = ns:IsSafeString(hintName) and string.lower(hintName) or nil
        local matchingTypeCount = 0
        local singleUnfinishedOfType = nil

        -- 1) Once TUM hedeflerde (bitmis olanlar dahil!) tam isim eslesmesine bak.
        --    Boylece bitmis bir hedefin mobu asla baska bir hedefin sayisini almaz!
        for j = 1, #objectives do
            local obj = objectives[j]
            if type(obj) == "table" then
                local oType = obj.type
                local typeMatches = (targetType == "monster" and oType == "monster")
                    or (targetType == "item" and (oType == "item" or oType == "object"))
                if lowerHint and ns:IsSafeString(obj.text) then
                    local lt = string.lower(obj.text)
                    if lt:find(lowerHint, 1, true) then
                        if obj.finished then
                            return nil, false -- Bu hedef zaten TAMAMLANMIS!
                        end
                        return obj, true
                    end
                end
                if typeMatches then
                    matchingTypeCount = matchingTypeCount + 1
                    if not obj.finished and not singleUnfinishedOfType then
                        singleUnfinishedOfType = obj
                    end
                end
            end
        end

        -- 2) Sadece bu tipte tek hedef varsa guvenle onu dondur (coklu hedeflerde yanlis sayi gostermemek icin)
        if matchingTypeCount == 1 and singleUnfinishedOfType then
            return singleUnfinishedOfType, true
        end
        return nil, false
    end

    local function RegisterMobEntry(npcID, qid, qTitle, isLoot, obj, npcNameHint)
        if not ns:IsSafeNumber(npcID) then
            return
        end
        local progText = nil
        local objText = nil
        if type(obj) == "table" then
            if ns:IsSafeString(obj.text) then
                objText = obj.text
                local pTxt, pDone = ExtractProgressText(obj.text)
                if pDone then
                    return
                end
                progText = pTxt
            end
            if not progText and ns:IsSafeNumber(obj.numFulfilled) and ns:IsSafeNumber(obj.numRequired) and obj.numRequired > 0 then
                if obj.numFulfilled >= obj.numRequired then
                    return
                end
                progText = tostring(obj.numFulfilled) .. "/" .. tostring(obj.numRequired)
            end
        end

        local isActiveTarget = (ns.activeQuestID ~= nil and qid == ns.activeQuestID)
        local entry = {
            questID = qid,
            questTitle = qTitle,
            objectiveText = objText,
            progress = progText,
            isLoot = isLoot,
            isActiveTarget = isActiveTarget,
        }

        local existing = activeMobQuestMap[npcID]
        if not existing
            or (isActiveTarget and not existing.isActiveTarget)
            or (existing.isActiveTarget == isActiveTarget and isLoot and not existing.isLoot) then
            activeMobQuestMap[npcID] = entry
        end

        -- UnitGUID Midnight'ta secret donebilecegi icin NPC adina gore de indeksle
        local nm = npcNameHint
        if (not ns:IsSafeString(nm) or nm == "") and type(ndb) == "table" and type(ndb.Get) == "function" then
            local okN, dbName = pcall(ndb.Get, npcID, "name")
            if okN and ns:IsSafeString(dbName) and dbName ~= "" then
                nm = dbName
            end
        end
        if ns:IsSafeString(nm) and nm ~= "" then
            local key = string.lower(nm)
            local existingByName = activeMobQuestMapByName[key]
            if not existingByName
                or (isActiveTarget and not existingByName.isActiveTarget)
                or (existingByName.isActiveTarget == isActiveTarget and isLoot and not existingByName.isLoot) then
                activeMobQuestMapByName[key] = entry
            end
        end
    end

    for idx = 1, numEntries do
        local okInfo, qInfo = ns:TrySafeC("C_QuestLog", "GetInfo", idx)
        if okInfo and type(qInfo) == "table" and not qInfo.isHeader and not qInfo.isHidden and ns:IsSafeNumber(qInfo.questID) then
            local qid = qInfo.questID
            local okComp, isComp = ns:TrySafeC("C_QuestLog", "IsComplete", qid)
            if not (okComp and ns:IsSafeBoolean(isComp) and isComp) then
                local okObj, objectives = ns:TrySafeC("C_QuestLog", "GetQuestObjectives", qid)
                local qTitle = ns:GetQuestTitle(qid, qInfo.title)
                local okO, dbObjs = pcall(qdb.Get, qid, "objectives")
                if okO and type(dbObjs) == "table" then
                    -- 1) Oldurme hedefleri (objectives[1] = creatures)
                    if type(dbObjs[1]) == "table" then
                        for cIdx, cObj in ipairs(dbObjs[1]) do
                            local npcID = type(cObj) == "table" and cObj[1] or nil
                            if ns:IsSafeNumber(npcID) then
                                local hintName = type(cObj) == "table" and cObj[2] or nil
                                if not ns:IsSafeString(hintName) and type(ndb) == "table" and type(ndb.Get) == "function" then
                                    local okN, nm = pcall(ndb.Get, npcID, "name")
                                    if okN and ns:IsSafeString(nm) then hintName = nm end
                                end
                                local matchedObj, hasUnfinished = FindMatchingObjective(objectives, "monster", hintName)
                                -- Yedek: coklu monster hedeflerinde birebir sira eslesmesi
                                if not matchedObj and not hasUnfinished and type(objectives) == "table" then
                                    local byIdx = objectives[cIdx]
                                    if type(byIdx) == "table" and not byIdx.finished and byIdx.type == "monster" then
                                        matchedObj, hasUnfinished = byIdx, true
                                    end
                                end
                                if hasUnfinished or type(objectives) ~= "table" or #objectives == 0 then
                                    RegisterMobEntry(npcID, qid, qTitle, false, matchedObj, hintName)
                                end
                            end
                        end
                    end

                    -- 2) Toplama / Loot hedefleri (objectives[3] = items -> npcDrops)
                    if type(dbObjs[3]) == "table" and type(idb) == "table" and type(idb.Get) == "function" then
                        for _, iObj in ipairs(dbObjs[3]) do
                            local itemID = type(iObj) == "table" and iObj[1] or nil
                            if ns:IsSafeNumber(itemID) then
                                -- Istemci dilindeki kesin esya adini once C_Item.GetItemNameByID ile al
                                local hintName = nil
                                local okCN, clientItemName = ns:TrySafeC("C_Item", "GetItemNameByID", itemID)
                                if okCN and ns:IsSafeString(clientItemName) and clientItemName ~= "" then
                                    hintName = clientItemName
                                end
                                if not hintName then
                                    local okIN, iNm = pcall(idb.Get, itemID, "name")
                                    if okIN and ns:IsSafeString(iNm) and iNm ~= "" then
                                        hintName = iNm
                                    elseif type(iObj) == "table" and ns:IsSafeString(iObj[2]) then
                                        hintName = iObj[2]
                                    end
                                end
                                local matchedObj, hasUnfinished = FindMatchingObjective(objectives, "item", hintName)
                                if hasUnfinished or type(objectives) ~= "table" or #objectives == 0 then
                                    local okND, npcDrops = pcall(idb.Get, itemID, "npcDrops")
                                    if okND and type(npcDrops) == "table" then
                                        for ni = 1, #npcDrops do
                                            RegisterMobEntry(npcDrops[ni], qid, qTitle, true, matchedObj, nil)
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

local function FormatObjectiveProgress(obj)
    if type(obj) ~= "table" then return nil end
    if ns:IsSafeNumber(obj.numFulfilled) and ns:IsSafeNumber(obj.numRequired) and obj.numRequired > 0 then
        if obj.numFulfilled >= obj.numRequired then
            return nil, true
        end
        return tostring(obj.numFulfilled) .. "/" .. tostring(obj.numRequired), false
    end
    if ns:IsSafeString(obj.text) then
        return ExtractProgressText(obj.text)
    end
    return nil, false
end

-- Gorev gunlugunden belirli bir questID veya mob adi icin canli ilerleme (orn. 1/10) ve Kes/Topla tipini bulur
local function FindProgressFromQuestLog(questID, objectiveText, unitName, preferLoot)
    local normTarget = NormalizeObjectiveName(objectiveText)
    local lowerUnit = ns:IsSafeString(unitName) and string.lower(unitName) or nil

    local function ScanQuest(qid)
        local okObj, objectives = ns:TrySafeC("C_QuestLog", "GetQuestObjectives", qid)
        if not okObj or type(objectives) ~= "table" or #objectives == 0 then
            return nil, nil
        end
        local firstUnfinished = nil
        local firstTypeMatched = nil

        for i = 1, #objectives do
            local obj = objectives[i]
            if type(obj) == "table" and not obj.finished then
                local prog, done = FormatObjectiveProgress(obj)
                if not done then
                    local objIsLoot = (obj.type == "item" or obj.type == "object")
                    if not firstUnfinished and prog then
                        firstUnfinished = { prog = prog, isLoot = objIsLoot }
                    end
                    if not firstTypeMatched and prog and preferLoot ~= nil and objIsLoot == preferLoot then
                        firstTypeMatched = { prog = prog, isLoot = objIsLoot }
                    end

                    local matched = false
                    if normTarget and ns:IsSafeString(obj.text) then
                        local normObj = NormalizeObjectiveName(obj.text)
                        if normObj and (normTarget == normObj or normTarget:find(normObj, 1, true) or normObj:find(normTarget, 1, true)) then
                            matched = true
                        end
                    end
                    if not matched and lowerUnit and ns:IsSafeString(obj.text) then
                        if string.lower(obj.text):find(lowerUnit, 1, true) then
                            matched = true
                        end
                    end

                    if matched and prog then
                        return prog, objIsLoot
                    end
                end
            end
        end

        if questID then
            if firstTypeMatched then
                return firstTypeMatched.prog, firstTypeMatched.isLoot
            end
            if firstUnfinished then
                return firstUnfinished.prog, firstUnfinished.isLoot
            end
        end
        return nil, nil
    end

    if ns:IsSafeNumber(questID) then
        return ScanQuest(questID)
    end

    if lowerUnit then
        local okNum, numEntries = ns:TrySafeC("C_QuestLog", "GetNumQuestLogEntries")
        if okNum and ns:IsSafeNumber(numEntries) then
            for idx = 1, numEntries do
                local okInfo, qInfo = ns:TrySafeC("C_QuestLog", "GetInfo", idx)
                if okInfo and type(qInfo) == "table" and not qInfo.isHeader and not qInfo.isHidden and ns:IsSafeNumber(qInfo.questID) then
                    local prog, isLoot = ScanQuest(qInfo.questID)
                    if prog then
                        return prog, isLoot, qInfo.questID
                    end
                end
            end
        end
    end

    return nil, nil
end

-- Forward declaration: parti mob gorevleri (tooltip ve nameplate rozeti icin ortak kullanilir)
local GetUnitPartyQuestInfos

-- Unit'in aktif (tamamlanmamis) bir gorev hedefi olup olmadigini kontrol eder
local function GetUnitQuestInfo(unit)
    if IsRestrictedInstance() or not ns:IsSafeString(unit) then
        return nil
    end

    local okExists, exists = ns:SafeGlobal("UnitExists", unit)
    if not okExists or not ns:IsSafeBoolean(exists) or not exists then
        return nil
    end

    local okPlayer, isPlayer = ns:SafeGlobal("UnitIsPlayer", unit)
    if okPlayer and ns:IsSafeBoolean(isPlayer) and isPlayer then
        return nil
    end

    local okDead, isDead = ns:SafeGlobal("UnitIsDead", unit)
    if okDead and ns:IsSafeBoolean(isDead) and isDead then
        return nil
    end

    if mobCacheDirty then
        RebuildActiveMobQuestMap()
    end

    local npcID = GetUnitNpcID(unit)
    local okNm, uName = ns:SafeGlobal("UnitName", unit)
    local safeUnitName = (okNm and ns:IsSafeString(uName) and uName ~= "") and uName or nil
    local dbMatch = npcID and activeMobQuestMap[npcID] or nil
    if not dbMatch and safeUnitName then
        dbMatch = activeMobQuestMapByName[string.lower(safeUnitName)]
    end

    -- 1) ONCELIK: Resmi C_TooltipInfo.GetUnit API'si (her mob icin birebir canli hedef sayisini verir!)
    local partyTooltipMatch = nil
    local okTip, tipData = ns:TrySafeC("C_TooltipInfo", "GetUnit", unit)
    if okTip and type(tipData) == "table" and type(tipData.lines) == "table" then
        local currentQuestID = nil
        local currentQuestTitle = nil
        local bestResult = nil

        for i = 1, #tipData.lines do
            local line = tipData.lines[i]
            if type(line) == "table" then
                local lType = line.type
                local lText = line.leftText
                local completedSafe = ns:IsSafeBoolean(line.completed) and line.completed or nil

                if LINE_TYPE_QUEST_TITLE and ns:IsSafeNumber(lType) and lType == LINE_TYPE_QUEST_TITLE then
                    currentQuestID = ns:IsSafeNumber(line.id) and line.id or nil
                    currentQuestTitle = ns:IsSafeString(lText) and lText or nil
                elseif (LINE_TYPE_QUEST_OBJECTIVE and ns:IsSafeNumber(lType) and lType == LINE_TYPE_QUEST_OBJECTIVE)
                    or (completedSafe == false and ns:IsSafeString(lText)) then
                    local isCompleted = (completedSafe == true)
                    local onQuestOk = true
                    if currentQuestID then
                        local okOn, isOn = ns:TrySafeC("C_QuestLog", "IsOnQuest", currentQuestID)
                        if okOn and ns:IsSafeBoolean(isOn) and not isOn then
                            onQuestOk = false
                        end
                    end

                    local progText, progDone = nil, false
                    local fulfilledSafe = ns:IsSafeNumber(line.numFulfilled) and line.numFulfilled or nil
                    local requiredSafe = ns:IsSafeNumber(line.numRequired) and line.numRequired or nil

                    -- Yuzdelik hedef degilse dogrudan sunucunun verdigi numFulfilled/numRequired sayisini kullan
                    local pct = ns:IsSafeString(lText) and lText:match("(%d+)%s*%%") or nil
                    if pct then
                        local pNum = tonumber(pct)
                        if pNum and pNum >= 100 then
                            progDone = true
                        else
                            progText = pct .. "%"
                        end
                    elseif fulfilledSafe and requiredSafe and requiredSafe > 0 then
                        if fulfilledSafe >= requiredSafe then
                            progDone = true
                        else
                            progText = tostring(fulfilledSafe) .. "/" .. tostring(requiredSafe)
                        end
                    else
                        progText, progDone = ExtractProgressText(lText)
                    end

                    if not isCompleted and not progDone then
                        if onQuestOk then
                            local isActiveTarget = (ns.activeQuestID ~= nil and currentQuestID ~= nil and currentQuestID == ns.activeQuestID)
                            local isLootVal = IsLootObjective(currentQuestID, lText, fulfilledSafe, requiredSafe)
                            if not progText then
                                local qLogProg, qLogLoot = FindProgressFromQuestLog(currentQuestID, lText, safeUnitName, isLootVal)
                                if qLogProg then progText = qLogProg end
                                if ns:IsSafeBoolean(qLogLoot) then isLootVal = qLogLoot end
                            end
                            -- Ayni gorev icin QuestieDB'de kesin Kes/Topla kaydi veya ilerleme varsa dogrula
                            if dbMatch and (not currentQuestID or dbMatch.questID == currentQuestID) then
                                if ns:IsSafeBoolean(dbMatch.isLoot) then
                                    isLootVal = dbMatch.isLoot
                                end
                                if (not progText or progText == "") and ns:IsSafeString(dbMatch.progress) and dbMatch.progress ~= "" then
                                    progText = dbMatch.progress
                                end
                            end
                            local info = {
                                questID = currentQuestID,
                                questTitle = currentQuestTitle,
                                objectiveText = ns:IsSafeString(lText) and lText or nil,
                                progress = progText,
                                isLoot = isLootVal,
                                isPartyQuest = false,
                                isActiveTarget = isActiveTarget,
                            }
                            if isActiveTarget then
                                return info
                            end
                            if not bestResult then
                                bestResult = info
                            end
                        elseif not partyTooltipMatch then
                            -- Oyuncuda olmayan ama Blizzard tooltip'in gosterdigi parti uyesi gorevi!
                            partyTooltipMatch = {
                                questID = currentQuestID,
                                questTitle = currentQuestTitle,
                                objectiveText = ns:IsSafeString(lText) and lText or nil,
                                progress = progText,
                                isLoot = false,
                                isPartyQuest = true,
                                isActiveTarget = false,
                            }
                        end
                    end
                end
            end
        end

        if bestResult then
            return bestResult
        end
    end

    -- 2) YEDEK: QuestieDB + Aktif Gorev Gunlugu (Blizzard tooltip satir vermediginde)
    if dbMatch then
        local prog = dbMatch.progress
        if not prog or prog == "" then
            local qLogProg = FindProgressFromQuestLog(dbMatch.questID, dbMatch.objectiveText, safeUnitName, dbMatch.isLoot)
            if qLogProg then prog = qLogProg end
        end
        return {
            questID = dbMatch.questID,
            questTitle = dbMatch.questTitle,
            objectiveText = dbMatch.objectiveText,
            progress = prog,
            isLoot = dbMatch.isLoot,
            isPartyQuest = false,
            isActiveTarget = (ns.activeQuestID ~= nil and dbMatch.questID == ns.activeQuestID),
        }
    end

    -- 3) Son Yedek (Kendi gorevi): C_QuestLog.UnitIsRelatedToActiveQuest
    local okRel, isRelated = ns:TrySafeC("C_QuestLog", "UnitIsRelatedToActiveQuest", unit)
    if okRel and ns:IsSafeBoolean(isRelated) and isRelated == true then
        local qLogProg, qLogLoot, qLogQid = FindProgressFromQuestLog(nil, nil, safeUnitName)
        return {
            questID = qLogQid,
            questTitle = nil,
            objectiveText = nil,
            progress = qLogProg,
            isLoot = (qLogLoot == true),
            isPartyQuest = false,
            isActiveTarget = (ns.activeQuestID ~= nil and qLogQid ~= nil and qLogQid == ns.activeQuestID),
        }
    end

    -- 4) PARTI GOREVI: Sende bu slotta gorev yoksa bile gruptaki birinin gorevi varsa farkli ikon + adeti goster!
    if type(GetUnitPartyQuestInfos) == "function" then
        local partyList = GetUnitPartyQuestInfos(unit)
        if type(partyList) == "table" and #partyList > 0 then
            local pItem = partyList[1]
            local pProg = nil
            if type(pItem.members) == "table" and #pItem.members > 0 then
                pProg = pItem.members[1].text
            end
            return {
                questID = pItem.questID,
                questTitle = pItem.questTitle,
                objectiveText = nil,
                progress = pProg,
                isLoot = pItem.isLoot,
                isPartyQuest = true,
                isActiveTarget = false,
            }
        end
    end
    if partyTooltipMatch then
        return partyTooltipMatch
    end

    return nil
end

-- Nameplate kenari icin hafif, tiklanamaz gorev hedefi rozeti
-- Tum UI'larda (Blizzard, EllesmereUI, Plater, ElvUI) calismasi icin dogrudan Blizzard nameplate'ine baglanir
local function GetOrCreateBadge(plate)
    local badge = nameplateBadges[plate]
    if badge then
        return badge
    end

    badge = CreateFrame("Frame", nil, plate)
    badge:SetSize(64, 22)
    badge:SetPoint("RIGHT", plate, "LEFT", -4, 0)
    badge:SetFrameStrata("MEDIUM")
    pcall(function()
        badge:SetFrameLevel((plate:GetFrameLevel() or 0) + 40)
    end)
    badge:EnableMouse(false)

    -- Arka parlama halkasi (ikonun arkasinda)
    local glow = badge:CreateTexture(nil, "BACKGROUND")
    glow:SetSize(22, 22)
    glow:SetPoint("RIGHT", badge, "RIGHT", 0, 0)
    glow:SetTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    glow:SetBlendMode("ADD")
    glow:SetVertexColor(1.0, 0.85, 0.15, 0.82)
    badge.glow = glow

    -- Zarif gorev hedef ikonu (el = toplama/item, kilic = oldurme)
    local icon = badge:CreateTexture(nil, "ARTWORK")
    icon:SetSize(16, 16)
    icon:SetPoint("CENTER", glow, "CENTER", 0, 0)
    icon:SetTexture(ICON_KILL)
    badge.icon = icon

    -- Ikonun hemen solunda net okunan ilerleme sayaci (orn. 1/10)
    local countText = badge:CreateFontString(nil, "OVERLAY", nil, 7)
    countText:SetFont("Fonts\\ARIALN.TTF", 12, "OUTLINE")
    countText:SetPoint("RIGHT", icon, "LEFT", -3, 0)
    countText:SetJustifyH("RIGHT")
    badge.countText = countText

    badge:Hide()
    nameplateBadges[plate] = badge
    return badge
end

function QuestMobs:UpdateUnit(unit)
    if (ns.db and ns.db.showQuestMobBadges == false) or IsRestrictedInstance() then
        HideAllNameplateBadges()
        return
    end
    if not ns:IsSafeString(unit) then
        return
    end

    local okPlate, plate = ns:TrySafeC("C_NamePlate", "GetNamePlateForUnit", unit, false)
    if not okPlate or not plate then
        okPlate, plate = ns:TrySafeC("C_NamePlate", "GetNamePlateForUnit", unit)
    end
    if not okPlate or not plate then
        return
    end
    if type(plate.IsForbidden) == "function" then
        local okForb, forb = pcall(plate.IsForbidden, plate)
        if not okForb or (ns:IsSafeBoolean(forb) and forb) or not ns:IsSafeBoolean(forb) then
            return
        end
    end
    activeUnits[unit] = plate

    local okInfo, info = pcall(GetUnitQuestInfo, unit)
    if not okInfo then
        info = nil
    end
    if info then
        local badge = GetOrCreateBadge(plate)
        pcall(function()
            if badge:GetParent() ~= plate then
                badge:SetParent(plate)
            end
            badge:ClearAllPoints()
            badge:SetPoint("RIGHT", plate, "LEFT", -6, 0)
            badge:SetFrameStrata("MEDIUM")
            badge:SetFrameLevel((plate:GetFrameLevel() or 0) + 40)
        end)
        if info.isPartyQuest then
            -- Gruptaki baska birinin gorevi: mavi parti ikonu + mavi vurgu
            badge.icon:SetTexture(ICON_PARTY)
            badge.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            badge.glow:SetVertexColor(0.35, 0.78, 1.0, 0.92)
            badge.countText:SetTextColor(0.55, 0.90, 1.0)
        else
            badge.icon:SetTexture(info.isLoot and ICON_LOOT or ICON_KILL)
            badge.icon:SetTexCoord(0, 1, 0, 1)
            if info.isActiveTarget then
                -- Secili aktif gorevin mobuysa parlak yesil vurgu
                badge.glow:SetVertexColor(0.20, 1.0, 0.40, 0.90)
                badge.countText:SetTextColor(0.30, 1.0, 0.45)
            elseif info.isLoot then
                -- Esya dusen / toplama gorevinde turkuaz-altin vurgu
                badge.glow:SetVertexColor(0.35, 0.85, 1.0, 0.78)
                badge.countText:SetTextColor(0.65, 0.95, 1.0)
            else
                -- Oldurme gorevinde altin sari vurgu
                badge.glow:SetVertexColor(1.0, 0.75, 0.15, 0.78)
                badge.countText:SetTextColor(1.0, 0.88, 0.25)
            end
        end

        if info.progress and info.progress ~= "" then
            badge.countText:SetText(info.progress)
            badge.countText:Show()
        else
            badge.countText:SetText("")
            badge.countText:Hide()
        end

        badge:Show()
    else
        local badge = nameplateBadges[plate]
        if badge then
            badge:Hide()
        end
    end
end

function QuestMobs:RemoveUnit(unit)
    local plate = activeUnits[unit]
    activeUnits[unit] = nil
    if plate and nameplateBadges[plate] then
        nameplateBadges[plate]:Hide()
    end
end

function QuestMobs:RefreshAllNameplates()
    if (ns.db and ns.db.showQuestMobBadges == false) or IsRestrictedInstance() then
        HideAllNameplateBadges()
        return
    end
    mobCacheDirty = true
    RebuildActiveMobQuestMap()
    local seen = {}
    local okAll, plates = ns:TrySafeC("C_NamePlate", "GetNamePlates", false)
    if not okAll or type(plates) ~= "table" then
        okAll, plates = ns:TrySafeC("C_NamePlate", "GetNamePlates")
    end
    if okAll and type(plates) == "table" then
        for i = 1, #plates do
            local p = plates[i]
            if type(p) == "table" and ns:IsSafeString(p.namePlateUnitToken) then
                seen[p.namePlateUnitToken] = true
                self:UpdateUnit(p.namePlateUnitToken)
            end
        end
    end
    for unit in pairs(activeUnits) do
        if not seen[unit] then
            self:UpdateUnit(unit)
        end
    end
end

-- Parti uyelerinin aktif gorevlerinden NPC -> Parti Gorevleri haritasini kurar
local function RebuildPartyMobQuestMap()
    partyMobCacheDirty = false
    wipe(partyMobQuestMap)
    wipe(partyMobQuestMapByName)

    if not (ns.PartySync and type(ns.PartySync.GetActivePartyQuests) == "function") then
        return
    end
    local partyQuests = ns.PartySync:GetActivePartyQuests()
    if type(partyQuests) ~= "table" then
        return
    end

    local qdb = _G.QuestDB
    if type(qdb) ~= "table" or type(qdb.Get) ~= "function" then
        return
    end
    local ndb = _G.NpcDB
    local idb = _G.ItemDB

    local function AddPartyMobEntry(npcID, qid, qTitle, isLoot, members, npcNameHint)
        if not ns:IsSafeNumber(npcID) then
            return
        end
        local function AppendToBucket(tbl, key)
            local list = tbl[key]
            if not list then
                list = {}
                tbl[key] = list
            end
            for i = 1, #list do
                if list[i].questID == qid then
                    if isLoot then list[i].isLoot = true end
                    return
                end
            end
            table.insert(list, {
                questID = qid,
                questTitle = qTitle,
                isLoot = isLoot,
                members = members,
            })
        end

        AppendToBucket(partyMobQuestMap, npcID)

        local nm = npcNameHint
        if (not ns:IsSafeString(nm) or nm == "") and type(ndb) == "table" and type(ndb.Get) == "function" then
            local okN, dbName = pcall(ndb.Get, npcID, "name")
            if okN and ns:IsSafeString(dbName) and dbName ~= "" then
                nm = dbName
            end
        end
        if ns:IsSafeString(nm) and nm ~= "" then
            AppendToBucket(partyMobQuestMapByName, string.lower(nm))
        end
    end

    for qid, members in pairs(partyQuests) do
        local okN, rawTitle = pcall(qdb.Get, qid, "name")
        local qTitle = ns:GetQuestTitle(qid, (okN and ns:IsSafeString(rawTitle)) and rawTitle or ("Gorev #" .. tostring(qid)))
        local okO, dbObjs = pcall(qdb.Get, qid, "objectives")
        if okO and type(dbObjs) == "table" then
            if type(dbObjs[1]) == "table" then
                for _, cObj in ipairs(dbObjs[1]) do
                    local npcID = type(cObj) == "table" and cObj[1] or nil
                    if ns:IsSafeNumber(npcID) then
                        local hintName = type(cObj) == "table" and cObj[2] or nil
                        AddPartyMobEntry(npcID, qid, qTitle, false, members, hintName)
                    end
                end
            end
            if type(dbObjs[3]) == "table" and type(idb) == "table" and type(idb.Get) == "function" then
                for _, iObj in ipairs(dbObjs[3]) do
                    local itemID = type(iObj) == "table" and iObj[1] or nil
                    if ns:IsSafeNumber(itemID) then
                        local okND, npcDrops = pcall(idb.Get, itemID, "npcDrops")
                        if okND and type(npcDrops) == "table" then
                            for ni = 1, #npcDrops do
                                AddPartyMobEntry(npcDrops[ni], qid, qTitle, true, members, nil)
                            end
                        end
                    end
                end
            end
        end
    end
end

-- Bir mob icin parti uyelerinin gorevlerini dondurur (oyuncunun kendisinde o gorev olmasa bile)
GetUnitPartyQuestInfos = function(unit)
    if IsRestrictedInstance() or not ns:IsSafeString(unit) then
        return {}
    end
    if partyMobCacheDirty then
        RebuildPartyMobQuestMap()
    end

    local npcID = GetUnitNpcID(unit)
    local found = npcID and partyMobQuestMap[npcID] or nil
    if not found then
        local okNm, uName = ns:SafeGlobal("UnitName", unit)
        if okNm and ns:IsSafeString(uName) and uName ~= "" then
            found = partyMobQuestMapByName[string.lower(uName)]
        end
    end
    return found or {}
end

-- Bir mob icin tum tamamlanmamis gorev eslesmelerini dondurur (coklu gorev destegi)
local function GetUnitAllQuestInfos(unit)
    if IsRestrictedInstance() or not ns:IsSafeString(unit) then
        return {}
    end
    local okExists, exists = ns:SafeGlobal("UnitExists", unit)
    if not okExists or not ns:IsSafeBoolean(exists) or not exists then
        return {}
    end
    local okPlayer, isPlayer = ns:SafeGlobal("UnitIsPlayer", unit)
    if okPlayer and ns:IsSafeBoolean(isPlayer) and isPlayer then
        return {}
    end

    local results = {}
    local seenKeys = {}
    local seenQuestIDs = {}

    if mobCacheDirty then
        RebuildActiveMobQuestMap()
    end
    local npcID = GetUnitNpcID(unit)
    local okNm, uName = ns:SafeGlobal("UnitName", unit)
    local safeUnitName = (okNm and ns:IsSafeString(uName) and uName ~= "") and uName or nil
    local dbMatch = npcID and activeMobQuestMap[npcID] or nil
    if not dbMatch and safeUnitName then
        dbMatch = activeMobQuestMapByName[string.lower(safeUnitName)]
    end

    -- 1) ONCELIK: Blizzard C_TooltipInfo.GetUnit (her mob icin birebir canli hedef sayisi)
    local okTip, tipData = ns:TrySafeC("C_TooltipInfo", "GetUnit", unit)
    if okTip and type(tipData) == "table" and type(tipData.lines) == "table" then
        local currentQuestID = nil
        local currentQuestTitle = nil

        for i = 1, #tipData.lines do
            local line = tipData.lines[i]
            if type(line) == "table" then
                local lType = line.type
                local lText = line.leftText
                local completedSafe = ns:IsSafeBoolean(line.completed) and line.completed or nil

                if LINE_TYPE_QUEST_TITLE and ns:IsSafeNumber(lType) and lType == LINE_TYPE_QUEST_TITLE then
                    currentQuestID = ns:IsSafeNumber(line.id) and line.id or nil
                    currentQuestTitle = ns:IsSafeString(lText) and lText or nil
                elseif (LINE_TYPE_QUEST_OBJECTIVE and ns:IsSafeNumber(lType) and lType == LINE_TYPE_QUEST_OBJECTIVE)
                    or (completedSafe == false and ns:IsSafeString(lText)) then
                    local isCompleted = (completedSafe == true)
                    local onQuestOk = true
                    if currentQuestID then
                        local okOn, isOn = ns:TrySafeC("C_QuestLog", "IsOnQuest", currentQuestID)
                        if okOn and ns:IsSafeBoolean(isOn) and not isOn then
                            onQuestOk = false
                        end
                    end

                    local progText, progDone = nil, false
                    local fulfilledSafe = ns:IsSafeNumber(line.numFulfilled) and line.numFulfilled or nil
                    local requiredSafe = ns:IsSafeNumber(line.numRequired) and line.numRequired or nil
                    local pct = ns:IsSafeString(lText) and lText:match("(%d+)%s*%%") or nil
                    if pct then
                        local pNum = tonumber(pct)
                        if pNum and pNum >= 100 then
                            progDone = true
                        else
                            progText = pct .. "%"
                        end
                    elseif fulfilledSafe and requiredSafe and requiredSafe > 0 then
                        if fulfilledSafe >= requiredSafe then
                            progDone = true
                        else
                            progText = tostring(fulfilledSafe) .. "/" .. tostring(requiredSafe)
                        end
                    else
                        progText, progDone = ExtractProgressText(lText)
                    end

                    if onQuestOk and not isCompleted and not progDone then
                        local qName = ns:IsSafeNumber(currentQuestID) and ns:GetQuestTitle(currentQuestID, currentQuestTitle) or currentQuestTitle
                        if ns:IsSafeString(qName) and qName ~= "" then
                            local dedupeKey = tostring(currentQuestID or qName)
                            if not seenKeys[dedupeKey] and not (currentQuestID and seenQuestIDs[currentQuestID]) then
                                seenKeys[dedupeKey] = true
                                if currentQuestID then seenQuestIDs[currentQuestID] = true end
                                local isLootVal = IsLootObjective(currentQuestID, lText, fulfilledSafe, requiredSafe)
                                if dbMatch and currentQuestID and dbMatch.questID == currentQuestID and ns:IsSafeBoolean(dbMatch.isLoot) then
                                    isLootVal = dbMatch.isLoot
                                end
                                table.insert(results, {
                                    questID = currentQuestID,
                                    questTitle = qName,
                                    progress = progText,
                                    isLoot = isLootVal,
                                    isActiveTarget = (ns.activeQuestID ~= nil and currentQuestID ~= nil and currentQuestID == ns.activeQuestID),
                                })
                            end
                        end
                    end
                end
            end
        end
    end

    -- 2) YEDEK: QuestieDB + Aktif Gorev Gunlugu (Blizzard tooltip satir vermediginde)
    if #results == 0 and dbMatch and ns:IsSafeString(dbMatch.questTitle) and dbMatch.questTitle ~= "" then
        table.insert(results, {
            questID = dbMatch.questID,
            questTitle = dbMatch.questTitle,
            progress = dbMatch.progress,
            isLoot = dbMatch.isLoot,
            isActiveTarget = (ns.activeQuestID ~= nil and dbMatch.questID ~= nil and dbMatch.questID == ns.activeQuestID),
        })
    end

    return results
end

-- Esya adi ile aktif gorev hedeflerini eslestirir (canta esyasi tooltip'i icin)
local function FindQuestsForItemName(itemName)
    if not ns:IsSafeString(itemName) or itemName == "" then
        return {}
    end
    local lowerItem = string.lower(itemName)
    local okNum, numEntries = ns:TrySafeC("C_QuestLog", "GetNumQuestLogEntries")
    if not okNum or not ns:IsSafeNumber(numEntries) then
        return {}
    end

    local matches = {}
    for idx = 1, numEntries do
        local okInfo, info = ns:TrySafeC("C_QuestLog", "GetInfo", idx)
        if okInfo and type(info) == "table" and not info.isHeader and not info.isHidden and ns:IsSafeNumber(info.questID) then
            local okObj, objectives = ns:TrySafeC("C_QuestLog", "GetQuestObjectives", info.questID)
            if okObj and type(objectives) == "table" then
                for j = 1, #objectives do
                    local obj = objectives[j]
                    if type(obj) == "table" and ns:IsSafeString(obj.text) then
                        if string.lower(obj.text):find(lowerItem, 1, true) then
                            local prog = ExtractProgressText(obj.text)
                            table.insert(matches, {
                                questID = info.questID,
                                title = ns:GetQuestTitle(info.questID, info.title),
                                progress = prog or (obj.finished and "Tamam" or nil),
                            })
                            break
                        end
                    end
                end
            end
        end
    end
    return matches
end

-- Faz 2 & Ozellik 3: Coklu mob tooltip'i + canta esyasi tooltip'i + parti ilerlemesi
-- Midnight'ta kisitli (secret) unit verisi nedeniyle bilgi alinamazsa sessizce satir eklemez.
local function InstallTooltipHook()
    if type(_G.TooltipDataProcessor) ~= "table"
        or type(_G.TooltipDataProcessor.AddTooltipPostCall) ~= "function"
        or not Enum or not Enum.TooltipDataType then
        return
    end

    -- 1) Unit (Mob) tooltip'i: kendi gorevleri + parti uyelerinin gorevleri (Gorev modulu kapali olsa da calisir)
    if Enum.TooltipDataType.Unit then
        pcall(_G.TooltipDataProcessor.AddTooltipPostCall, Enum.TooltipDataType.Unit, function(tooltip)
            local db = ns.db or ns.DEFAULTS
            local wantOwn = (db.showMobTooltip ~= false)
            local wantParty = (db.showPartyMobTooltip ~= false)
            if not wantOwn and not wantParty then
                return
            end
            if tooltip ~= GameTooltip or not tooltip.GetUnit then
                return
            end
            local okU, _, unit = pcall(tooltip.GetUnit, tooltip)
            if not okU or not ns:IsSafeString(unit) then
                return
            end

            local infos = GetUnitAllQuestInfos(unit)
            local shownQuestIDs = {}

            for i = 1, #infos do
                local info = infos[i]
                if ns:IsSafeNumber(info.questID) then
                    shownQuestIDs[info.questID] = true
                end

                if wantOwn then
                    local tag = info.isLoot and "[Topla] " or "[Kes] "
                    local progPart = (ns:IsSafeString(info.progress) and info.progress ~= "") and (" " .. info.progress) or ""
                    local lineText = "Gorev: " .. tag .. info.questTitle .. progPart
                    if info.isActiveTarget then
                        tooltip:AddLine("|cff33ff66" .. lineText .. "|r", 0.3, 1.0, 0.45)
                    else
                        tooltip:AddLine("|cffffd100" .. lineText .. "|r", 1.0, 0.85, 0.25)
                    end
                end

                if wantParty and ns.PartySync and ns:IsSafeNumber(info.questID) then
                    local pp = (type(ns.PartySync.GetPartyMembersOnQuest) == "function")
                        and ns.PartySync:GetPartyMembersOnQuest(info.questID)
                        or ns.PartySync:GetPartyProgress(info.questID)
                    if pp and #pp > 0 then
                        local parts = {}
                        for p = 1, #pp do
                            table.insert(parts, pp[p].name .. " (" .. pp[p].text .. ")")
                        end
                        local prefix = wantOwn and "  Parti: " or ("Parti Gorevi (" .. info.questTitle .. "): ")
                        tooltip:AddLine(prefix .. table.concat(parts, ", "), 0.45, 0.85, 1.0)
                    end
                end
            end

            -- Sadece parti uyelerinde olan (senden bagimsiz) gorevleri de bu slotta goster
            if wantParty then
                local partyOnly = GetUnitPartyQuestInfos(unit)
                for i = 1, #partyOnly do
                    local pInfo = partyOnly[i]
                    if not (pInfo.questID and shownQuestIDs[pInfo.questID]) then
                        local parts = {}
                        for m = 1, #pInfo.members do
                            table.insert(parts, pInfo.members[m].name .. " (" .. pInfo.members[m].text .. ")")
                        end
                        if #parts > 0 then
                            local tag = pInfo.isLoot and "[Topla] " or "[Kes] "
                            tooltip:AddLine("Parti Gorevi: " .. tag .. pInfo.questTitle .. " - " .. table.concat(parts, ", "), 0.45, 0.85, 1.0)
                        end
                    end
                end
            end
        end)
    end

    -- 2) Item (Esya) tooltip'i: cantadaki gorev esyasinin hangi goreve ait oldugunu goster
    if Enum.TooltipDataType.Item then
        pcall(_G.TooltipDataProcessor.AddTooltipPostCall, Enum.TooltipDataType.Item, function(tooltip)
            local db = ns.db or ns.DEFAULTS
            if not db.showMobTooltip then
                return
            end
            if tooltip ~= GameTooltip or not tooltip.GetItem then
                return
            end
            local okI, itemName = pcall(tooltip.GetItem, tooltip)
            if not okI or not ns:IsSafeString(itemName) or itemName == "" then
                return
            end
            local matches = FindQuestsForItemName(itemName)
            for i = 1, #matches do
                local m = matches[i]
                local progPart = m.progress and (" (" .. m.progress .. ")") or ""
                tooltip:AddLine("|cffff9922Gorev: " .. m.title .. progPart .. "|r", 1.0, 0.65, 0.20)
            end
        end)
    end
end

-- =====================================================================
-- Envanterdeki (Cantalar) Gorev Esyalari Icin Turuncu Border Vurgusu
-- Taint/ADDON_ACTION_BLOCKED onlemek icin Secure canta butonlarinin icine
-- child eklenmez; UIParent tabanli ayri bir overlay uzerinde konumlandirilir.
-- =====================================================================
local bagOverlayRoot = nil
local bagBorders = {}
local bagHooksInstalled = false

local function GetBagOverlayRoot()
    if not bagOverlayRoot then
        bagOverlayRoot = CreateFrame("Frame", "QuestGoToZBagOverlayRoot", UIParent)
        bagOverlayRoot:SetAllPoints(UIParent)
        bagOverlayRoot:SetFrameStrata("HIGH")
        bagOverlayRoot:EnableMouse(false)
    end
    return bagOverlayRoot
end

local function GetOrCreateBagBorder(itemButton)
    local border = bagBorders[itemButton]
    if border then
        return border
    end

    local f = CreateFrame("Frame", nil, GetBagOverlayRoot())
    f:SetAllPoints(itemButton)
    f:SetFrameStrata("HIGH")
    f:EnableMouse(false)

    local thickness = 2.5
    local r, g, b, a = 1.0, 0.50, 0.0, 1.0 -- Canli turuncu border

    local top = f:CreateTexture(nil, "OVERLAY", nil, 6)
    top:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
    top:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
    top:SetHeight(thickness)
    top:SetColorTexture(r, g, b, a)

    local bottom = f:CreateTexture(nil, "OVERLAY", nil, 6)
    bottom:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
    bottom:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
    bottom:SetHeight(thickness)
    bottom:SetColorTexture(r, g, b, a)

    local left = f:CreateTexture(nil, "OVERLAY", nil, 6)
    left:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -thickness)
    left:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, thickness)
    left:SetWidth(thickness)
    left:SetColorTexture(r, g, b, a)

    local right = f:CreateTexture(nil, "OVERLAY", nil, 6)
    right:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, -thickness)
    right:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, thickness)
    right:SetWidth(thickness)
    right:SetColorTexture(r, g, b, a)

    -- Hafif turuncu ic parlama
    local glow = f:CreateTexture(nil, "OVERLAY", nil, 5)
    glow:SetPoint("TOPLEFT", f, "TOPLEFT", 2, -2)
    glow:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -2, 2)
    glow:SetColorTexture(1.0, 0.48, 0.0, 0.16)

    f:Hide()
    bagBorders[itemButton] = f
    return f
end

-- Yalnizca ustunde AKTIF gorevi bulunan gorev esyalarini tespit etmek icin onbellek
local activeQuestIDs = {}
local activeSpecialItemIDs = {}
local activeObjectiveTexts = {}

local function RebuildActiveQuestItemCache()
    wipe(activeQuestIDs)
    wipe(activeSpecialItemIDs)
    wipe(activeObjectiveTexts)

    local okNum, numEntries = ns:TrySafeC("C_QuestLog", "GetNumQuestLogEntries")
    if not okNum or not ns:IsSafeNumber(numEntries) then
        return
    end

    for idx = 1, numEntries do
        local okInfo, info = ns:TrySafeC("C_QuestLog", "GetInfo", idx)
        if okInfo and type(info) == "table" and not info.isHeader and not info.isHidden and ns:IsSafeNumber(info.questID) then
            local qid = info.questID
            activeQuestIDs[qid] = true

            -- Goreve bagli kullanilabilir ozel gorev esyasi (GetQuestLogSpecialItemInfo)
            local okSpec, link = ns:SafeGlobal("GetQuestLogSpecialItemInfo", idx)
            if okSpec and ns:IsSafeString(link) then
                local itemID = tonumber(link:match("item:(%d+)"))
                if itemID then
                    activeSpecialItemIDs[itemID] = true
                end
            end

            -- Aktif gorev hedeflerindeki esya adlarini topla
            local okObj, objectives = ns:TrySafeC("C_QuestLog", "GetQuestObjectives", qid)
            if okObj and type(objectives) == "table" then
                for j = 1, #objectives do
                    local obj = objectives[j]
                    if type(obj) == "table" and ns:IsSafeString(obj.text) and obj.text ~= "" then
                        table.insert(activeObjectiveTexts, string.lower(obj.text))
                    end
                end
            end
        end
    end
end

-- Yalnizca ustunde aktif olarak bulunan bir goreve ait esya ise true doner
local function IsBagSlotQuestItem(bagID, slotID)
    if not ns:IsSafeNumber(bagID) or not ns:IsSafeNumber(slotID) then
        return false
    end

    local okID, itemID = ns:TrySafeC("C_Container", "GetContainerItemID", bagID, slotID)
    if not okID or not ns:IsSafeNumber(itemID) then
        return false
    end

    -- 1) Ustundeki aktif gorevin ozel kullanilabilir esyasi mi?
    if activeSpecialItemIDs[itemID] then
        return true
    end

    -- 2) C_Container.GetContainerItemQuestInfo ile bagli questID ustunde aktif mi?
    local okQ, qInfo = ns:TrySafeC("C_Container", "GetContainerItemQuestInfo", bagID, slotID)
    if okQ and type(qInfo) == "table" and ns:IsSafeNumber(qInfo.questID) and qInfo.questID > 0 then
        if activeQuestIDs[qInfo.questID] then
            return true
        end
    end

    -- 3) Esya adi ustundeki aktif gorevlerin hedeflerinden birinde geciyor mu?
    if #activeObjectiveTexts > 0 then
        local itemName = nil
        local okN, fetched = ns:TrySafeC("C_Item", "GetItemNameByID", itemID)
        if okN and ns:IsSafeString(fetched) and fetched ~= "" then
            itemName = fetched
        else
            local okI, name2 = ns:SafeGlobal("GetItemInfo", itemID)
            if okI and ns:IsSafeString(name2) and name2 ~= "" then
                itemName = name2
            end
        end
        if itemName then
            local lowerName = string.lower(itemName)
            for i = 1, #activeObjectiveTexts do
                if activeObjectiveTexts[i]:find(lowerName, 1, true) then
                    return true
                end
            end
        end
    end

    return false
end

-- Cantadaki daha yuksek ilvl giyilebilir esyalar icin yesil yukari ok (UIParent overlay)
local upgradeArrows = {}

local EQUIP_LOC_SLOTS = {
    INVTYPE_HEAD = { 1 },
    INVTYPE_NECK = { 2 },
    INVTYPE_SHOULDER = { 3 },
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
    INVTYPE_WEAPON = { 16 },
    INVTYPE_2HWEAPON = { 16 },
    INVTYPE_WEAPONMAINHAND = { 16 },
    INVTYPE_WEAPONOFFHAND = { 17 },
    INVTYPE_HOLDABLE = { 17 },
    INVTYPE_SHIELD = { 17 },
    INVTYPE_RANGED = { 16 },
    INVTYPE_RANGEDRIGHT = { 16 },
}

local function GetOrCreateUpgradeArrow(itemButton)
    local arr = upgradeArrows[itemButton]
    if arr then
        return arr
    end
    local f = CreateFrame("Frame", nil, GetBagOverlayRoot())
    f:SetSize(14, 14)
    f:SetPoint("TOPRIGHT", itemButton, "TOPRIGHT", -1, -1)
    f:SetFrameStrata("HIGH")
    f:EnableMouse(false)

    local tex = f:CreateTexture(nil, "OVERLAY", nil, 7)
    tex:SetAllPoints()
    tex:SetTexture("Interface\\Minimap\\MinimapArrow")
    tex:SetDesaturated(true)
    tex:SetVertexColor(0.20, 1.0, 0.35, 1.0)
    f.tex = tex

    f:Hide()
    upgradeArrows[itemButton] = f
    return f
end

local function GetSafeItemLevel(link)
    if not ns:IsSafeString(link) then
        return nil
    end
    local okD, ilvl = ns:TrySafeC("C_Item", "GetDetailedItemLevelInfo", link)
    if okD and ns:IsSafeNumber(ilvl) and ilvl > 0 then
        return ilvl
    end
    local okG, _, _, _, baseIlvl = ns:SafeGlobal("GetItemInfo", link)
    if okG and ns:IsSafeNumber(baseIlvl) and baseIlvl > 0 then
        return baseIlvl
    end
    return nil
end

local function IsBagSlotEquipmentUpgrade(bagID, slotID)
    local db = ns.db or ns.DEFAULTS
    if not db.showUpgradeArrows then
        return false
    end
    if not ns:IsSafeNumber(bagID) or not ns:IsSafeNumber(slotID) then
        return false
    end

    local okLink, link = ns:TrySafeC("C_Container", "GetContainerItemLink", bagID, slotID)
    if not okLink or not ns:IsSafeString(link) then
        return false
    end

    local okEq, isEq = ns:TrySafeC("C_Item", "IsEquippableItem", link)
    if not okEq then
        okEq, isEq = ns:SafeGlobal("IsEquippableItem", link)
    end
    if not (okEq and isEq == true) then
        return false
    end

    local okInfo, _, _, _, _, minLevel, _, _, _, equipLoc, _, _, classID = ns:TrySafeC("C_Item", "GetItemInfo", link)
    if not okInfo then
        okInfo, _, _, _, _, minLevel, _, _, _, equipLoc, _, _, classID = ns:SafeGlobal("GetItemInfo", link)
    end
    if not okInfo or not ns:IsSafeString(equipLoc) then
        return false
    end
    if classID ~= 2 and classID ~= 4 then -- Sadece Weapon (2) ve Armor (4)
        return false
    end

    local slots = EQUIP_LOC_SLOTS[equipLoc]
    if not slots then
        return false
    end

    local okLvl, playerLvl = ns:SafeGlobal("UnitLevel", "player")
    if okLvl and ns:IsSafeNumber(playerLvl) and ns:IsSafeNumber(minLevel) and minLevel > playerLvl then
        return false
    end

    local bagIlvl = GetSafeItemLevel(link)
    if not bagIlvl then
        return false
    end

    -- Giyili slottaki en dusuk ilvl ile karsilastir
    local lowestEquipped = math.huge
    for i = 1, #slots do
        local okEL, eqLink = ns:SafeGlobal("GetInventoryItemLink", "player", slots[i])
        if okEL and ns:IsSafeString(eqLink) then
            local eqIlvl = GetSafeItemLevel(eqLink) or 0
            if eqIlvl < lowestEquipped then
                lowestEquipped = eqIlvl
            end
        else
            lowestEquipped = 0
        end
    end

    return bagIlvl > lowestEquipped
end

local function UpdateBagButton(itemButton, explicitBagID)
    if type(itemButton) ~= "table" or not itemButton.IsShown or not itemButton:IsShown() then
        local b = bagBorders[itemButton]
        if b then b:Hide() end
        local a = upgradeArrows[itemButton]
        if a then a:Hide() end
        return
    end

    local bagID = explicitBagID
    if not ns:IsSafeNumber(bagID) and type(itemButton.GetBagID) == "function" then
        local okB, bID = pcall(itemButton.GetBagID, itemButton)
        if okB and ns:IsSafeNumber(bID) then
            bagID = bID
        end
    end

    local slotID = nil
    if type(itemButton.GetID) == "function" then
        local okS, sID = pcall(itemButton.GetID, itemButton)
        if okS and ns:IsSafeNumber(sID) then
            slotID = sID
        end
    end

    -- Cantadaki gorev esyasi turuncu kenarlik vurgusu kaldirildi; yalnizca ekipman yukseltme oku gosterilir.
    local border = bagBorders[itemButton]
    if border then
        border:Hide()
    end

    if IsBagSlotEquipmentUpgrade(bagID, slotID) then
        local arr = GetOrCreateUpgradeArrow(itemButton)
        arr:Show()
    else
        local arr = upgradeArrows[itemButton]
        if arr then
            arr:Hide()
        end
    end
end

local function ScanContainerFrame(frame)
    if type(frame) ~= "table" or not frame.IsShown or not frame:IsShown() then
        return
    end
    if type(frame.EnumerateValidItems) == "function" then
        for _, itemButton in frame:EnumerateValidItems() do
            UpdateBagButton(itemButton, nil)
        end
        return
    end
    -- Eski stil ayri canta butonlari (ContainerFrameXItemY)
    local frameName = (type(frame.GetName) == "function") and frame:GetName()
    local bagID = (type(frame.GetID) == "function") and frame:GetID()
    if ns:IsSafeString(frameName) and ns:IsSafeNumber(bagID) then
        for slot = 1, 36 do
            local btn = _G[frameName .. "Item" .. slot]
            if btn then
                UpdateBagButton(btn, bagID)
            end
        end
    end
end

local function HideAllBagBorders()
    for _, border in pairs(bagBorders) do
        border:Hide()
    end
    for _, arr in pairs(upgradeArrows) do
        arr:Hide()
    end
end

function QuestMobs:RefreshBagHighlights()
    if ns:IsInCombat() then
        ns:RunOutOfCombat("refresh_bag_highlights", function()
            QuestMobs:RefreshBagHighlights()
        end)
        return
    end

    HideAllBagBorders()

    if type(_G.ContainerFrameCombinedBags) == "table" then
        pcall(ScanContainerFrame, _G.ContainerFrameCombinedBags)
    end
    if type(_G.ContainerFrameContainer) == "table" and type(_G.ContainerFrameContainer.ContainerFrames) == "table" then
        for _, cf in ipairs(_G.ContainerFrameContainer.ContainerFrames) do
            pcall(ScanContainerFrame, cf)
        end
    end
    for i = 1, 6 do
        local cf = _G["ContainerFrame" .. i]
        if type(cf) == "table" then
            pcall(ScanContainerFrame, cf)
        end
    end
end

local function InstallBagHooks()
    if bagHooksInstalled then
        return
    end
    bagHooksInstalled = true

    if type(_G.ContainerFrameCombinedBags) == "table" then
        if type(_G.ContainerFrameCombinedBags.UpdateItems) == "function" then
            hooksecurefunc(_G.ContainerFrameCombinedBags, "UpdateItems", function()
                QuestMobs:RefreshBagHighlights()
            end)
        end
        if type(_G.ContainerFrameCombinedBags.HookScript) == "function" then
            _G.ContainerFrameCombinedBags:HookScript("OnHide", function()
                HideAllBagBorders()
            end)
        end
    end
    if type(_G.ContainerFrame_Update) == "function" then
        hooksecurefunc("ContainerFrame_Update", function()
            QuestMobs:RefreshBagHighlights()
        end)
    end
    if type(_G.ContainerFrameContainer) == "table" and type(_G.ContainerFrameContainer.ContainerFrames) == "table" then
        for _, cf in ipairs(_G.ContainerFrameContainer.ContainerFrames) do
            if type(cf.UpdateItems) == "function" then
                hooksecurefunc(cf, "UpdateItems", function()
                    QuestMobs:RefreshBagHighlights()
                end)
            end
            if type(cf.HookScript) == "function" then
                cf:HookScript("OnHide", function()
                    QuestMobs:RefreshBagHighlights()
                end)
            end
        end
    end
end

-- =====================================================================
-- Dusman vs Dost Nameplate Isim Ayrımı + Tank Aggro Can Bari Renkleri
-- Dusman ismi: Her zaman Kirmizi (Secili hedefte bile beyaza donup dostla karismaz!)
-- Notr mob ismi: Altin Sarisi  |  Dost oyuncu/NPC ismi: Parlak Dost Yesili
-- Tank Aggro Bari: Bende=Tank Mavisi (Dost yesiliyle asla karismaz!), Kayiyor=Turuncu, Degil=Kirmizi
-- Midnight secret/forbidden korumali: kisitliysa sessizce atlar, 0 hata.
-- =====================================================================
local threatHookInstalled = false

local function IsValidNameplateFrame(unitFrame)
    if type(unitFrame) ~= "table" then return nil end
    if type(unitFrame.IsForbidden) == "function" then
        local okF, forb = pcall(unitFrame.IsForbidden, unitFrame)
        if not okF or not ns:IsSafeBoolean(forb) or forb then
            return nil
        end
    end
    local unit = unitFrame.displayedUnit or unitFrame.unit
    if not ns:IsSafeString(unit) or not unit:match("^nameplate") then
        return nil
    end
    return unit
end

local function ApplyNameplateNameColor(unitFrame)
    local unit = IsValidNameplateFrame(unitFrame)
    if not unit then return end

    local nameFS = unitFrame.name
    if type(nameFS) ~= "table" or type(nameFS.SetVertexColor) ~= "function" then
        return
    end

    local okAtk, canAttack = ns:SafeGlobal("UnitCanAttack", "player", unit)
    local isAttackable = (okAtk and ns:IsSafeBoolean(canAttack) and canAttack) or false

    if isAttackable then
        local okCmb, inCombat = ns:SafeGlobal("UnitAffectingCombat", unit)
        local fighting = (okCmb and ns:IsSafeBoolean(inCombat) and inCombat) or false
        local okR, reaction = ns:SafeGlobal("UnitReaction", unit, "player")
        local isNeutral = (not fighting) and okR and ns:IsSafeNumber(reaction) and reaction == 4

        if isNeutral then
            -- Notr / Sari saldirilabilir mob
            pcall(nameFS.SetVertexColor, nameFS, 1.0, 0.86, 0.18)
        else
            -- Dusman mob veya PvP dusman oyuncu: Secili hedef olsa bile HER ZAMAN NET KIRMIZI!
            local okTgt, isTarget = ns:SafeGlobal("UnitIsUnit", unit, "target")
            if okTgt and ns:IsSafeBoolean(isTarget) and isTarget then
                pcall(nameFS.SetVertexColor, nameFS, 1.0, 0.34, 0.30)
            else
                pcall(nameFS.SetVertexColor, nameFS, 1.0, 0.22, 0.22)
            end
        end
        return
    end

    local okFr, isFriend = ns:SafeGlobal("UnitIsFriend", "player", unit)
    if okFr and ns:IsSafeBoolean(isFriend) and isFriend then
        local okP, isPlayer = ns:SafeGlobal("UnitIsPlayer", unit)
        if okP and ns:IsSafeBoolean(isPlayer) and isPlayer then
            -- Dost oyuncular: Parlak Turkuaz-Yesil (dusman kirmizisindan aninda ayrilir)
            pcall(nameFS.SetVertexColor, nameFS, 0.30, 0.96, 0.72)
        else
            -- Dost NPC'ler: Parlak Dost Yesili
            pcall(nameFS.SetVertexColor, nameFS, 0.32, 0.96, 0.42)
        end
    end
end

local function ApplyTankThreatColor(unitFrame)
    ApplyNameplateNameColor(unitFrame)

    local db = ns.db or ns.DEFAULTS
    if not db.tankThreatColors then
        return
    end

    local unit = IsValidNameplateFrame(unitFrame)
    if not unit then
        return
    end

    local hb = unitFrame.healthBar
    if type(hb) ~= "table" or type(hb.SetStatusBarColor) ~= "function" then
        return
    end

    local okP, isPlayer = ns:SafeGlobal("UnitIsPlayer", unit)
    if okP and ns:IsSafeBoolean(isPlayer) and isPlayer then
        return
    end

    local okAtk, canAttack = ns:SafeGlobal("UnitCanAttack", "player", unit)
    if not (okAtk and ns:IsSafeBoolean(canAttack) and canAttack) then
        return
    end

    local okCmb, inCombat = ns:SafeGlobal("UnitAffectingCombat", unit)
    if not (okCmb and ns:IsSafeBoolean(inCombat) and inCombat) then
        return
    end

    local okT, status = ns:SafeGlobal("UnitThreatSituation", "player", unit)
    if not okT then
        return
    end

    -- Midnight'ta status secret number donerse sessizce atla
    if status ~= nil and not ns:IsSafeNumber(status) then
        return
    end

    if status == 3 then
        -- Aggro kesin sende: PARLAK TANK MAVISI (Dost yesiliyle asla karismaz!)
        pcall(hb.SetStatusBarColor, hb, 0.20, 0.70, 1.0)
    elseif status == 2 then
        -- Aggro sende ama kaybetmek uzeresin: TURUNCU/SARI
        pcall(hb.SetStatusBarColor, hb, 1.0, 0.68, 0.10)
    else
        -- Savasta ama aggro sende DEGIL (nil, 0 veya 1): PARLAK KIRMIZI
        pcall(hb.SetStatusBarColor, hb, 1.0, 0.14, 0.14)
    end
end

function QuestMobs:RefreshThreatColors()
    local okAll, plates = ns:TrySafeC("C_NamePlate", "GetNamePlates")
    if okAll and type(plates) == "table" then
        for i = 1, #plates do
            local p = plates[i]
            if type(p) == "table" then
                local okF, forb = true, false
                if type(p.IsForbidden) == "function" then
                    okF, forb = pcall(p.IsForbidden, p)
                end
                if okF and ns:IsSafeBoolean(forb) and not forb and type(p.UnitFrame) == "table" then
                    pcall(ApplyTankThreatColor, p.UnitFrame)
                end
            end
        end
    end
end

local function InstallThreatHooks()
    if threatHookInstalled then
        return
    end
    threatHookInstalled = true

    if type(_G.CompactUnitFrame_UpdateHealthColor) == "function" then
        hooksecurefunc("CompactUnitFrame_UpdateHealthColor", function(frame)
            pcall(ApplyTankThreatColor, frame)
        end)
    end
    if type(_G.CompactUnitFrame_UpdateName) == "function" then
        hooksecurefunc("CompactUnitFrame_UpdateName", function(frame)
            pcall(ApplyNameplateNameColor, frame)
        end)
    end
    if type(_G.CompactUnitFrame_UpdateSelectionHighlight) == "function" then
        hooksecurefunc("CompactUnitFrame_UpdateSelectionHighlight", function(frame)
            pcall(ApplyNameplateNameColor, frame)
        end)
    end
end

-- Nameplate ve canta olaylari icin ayri hafif event cercevesi
local plateEventFrame = CreateFrame("Frame", "QuestGoToZMobEventFrame")
plateEventFrame:RegisterEvent("NAME_PLATE_UNIT_ADDED")
plateEventFrame:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
plateEventFrame:RegisterEvent("UNIT_QUEST_LOG_CHANGED")
plateEventFrame:RegisterEvent("QUEST_WATCH_UPDATE")
plateEventFrame:RegisterEvent("BAG_UPDATE_DELAYED")
plateEventFrame:RegisterEvent("UNIT_THREAT_SITUATION_UPDATE")
plateEventFrame:RegisterEvent("UNIT_THREAT_LIST_UPDATE")
local delayedBadgeRefresh = false
local function ScheduleNameplateBadgeRefresh()
    QuestMobs:RefreshAllNameplates()
    if not delayedBadgeRefresh then
        delayedBadgeRefresh = true
        ns:TrySafeC("C_Timer", "After", 0.18, function()
            delayedBadgeRefresh = false
            QuestMobs:RefreshAllNameplates()
        end)
    end
end

plateEventFrame:SetScript("OnEvent", function(_, event, unit)
    if event == "NAME_PLATE_UNIT_ADDED" then
        QuestMobs:UpdateUnit(unit)
        QuestMobs:RefreshThreatColors()
    elseif event == "NAME_PLATE_UNIT_REMOVED" then
        QuestMobs:RemoveUnit(unit)
    elseif (event == "UNIT_QUEST_LOG_CHANGED" and unit == "player") or event == "QUEST_WATCH_UPDATE" then
        ScheduleNameplateBadgeRefresh()
        QuestMobs:RefreshBagHighlights()
    elseif event == "BAG_UPDATE_DELAYED" then
        QuestMobs:RefreshBagHighlights()
        ScheduleNameplateBadgeRefresh()
    elseif event == "UNIT_THREAT_SITUATION_UPDATE" or event == "UNIT_THREAT_LIST_UPDATE" then
        QuestMobs:RefreshThreatColors()
    end
end)

ns:RegisterCallback("PLAYER_LOGIN", function()
    InstallTooltipHook()
    InstallBagHooks()
    InstallThreatHooks()
    QuestMobs:RefreshAllNameplates()
    QuestMobs:RefreshBagHighlights()
    QuestMobs:RefreshThreatColors()
end)

ns:RegisterCallback("QUEST_LOG_UPDATE", function()
    QuestMobs:RefreshAllNameplates()
    QuestMobs:RefreshBagHighlights()
end)

ns:RegisterCallback("ZONE_CHANGED_NEW_AREA", function()
    if IsRestrictedInstance() then
        HideAllNameplateBadges()
    else
        QuestMobs:RefreshAllNameplates()
    end
end)

ns:RegisterCallback("TARGET_CHANGED", function()
    QuestMobs:RefreshAllNameplates()
    QuestMobs:RefreshThreatColors()
end)

ns:RegisterCallback("CONFIG_CHANGED", function()
    QuestMobs:RefreshAllNameplates()
    QuestMobs:RefreshBagHighlights()
    QuestMobs:RefreshThreatColors()
end)

ns:RegisterCallback("PARTY_PROGRESS_UPDATED", function()
    partyMobCacheDirty = true
    ScheduleNameplateBadgeRefresh()
end)
