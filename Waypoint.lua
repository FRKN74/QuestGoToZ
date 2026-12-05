local _, ns = ...

local Waypoint = {}
ns.Waypoint = Waypoint

-- Objective Tracker bloklarina karsilik gelen 16x16 "Git" butonlari
-- Blizzard blok tablolarini taint etmemek icin harici tabloda saklanir.
local blockButtons = {}
local activeTrackerBlocks = {}
local hookedModules = {}
local lastKnownComplete = {}

-- Bir gorevin hedef konumunu (mapID, x, y) cozumler.
-- Gorev baska haritadaysa bulundugun haritadaki cikis noktasini (GetNextWaypointForMap) kullanir.
function ns:GetQuestLocation(questID)
    if not self:IsSafeNumber(questID) then
        return nil
    end

    local okTitle, title = self:TrySafeC("C_QuestLog", "GetTitleForQuestID", questID)
    if not okTitle or not self:IsSafeString(title) then
        title = "Gorev #" .. tostring(questID)
    end

    local okComp, isComplete = self:TrySafeC("C_QuestLog", "IsComplete", questID)
    isComplete = (okComp and isComplete == true) or false

    local okPlayerMap, playerMapID = self:SafeC("C_Map", "GetBestMapForUnit", "player")
    if not okPlayerMap or not self:IsSafeNumber(playerMapID) then
        playerMapID = nil
    end

    -- 1. Yontem: C_QuestLog.GetNextWaypoint (gorevin asil hedef haritasi ve koordinati)
    local okNext, mapID, x, y = self:SafeC("C_QuestLog", "GetNextWaypoint", questID)
    if okNext and self:IsSafeNumber(mapID) and self:IsSafeNumber(x) and self:IsSafeNumber(y) and (x > 0 or y > 0) then
        -- Gorev baska haritadaysa bulundugun haritadaki cikis/gecis noktasini al
        if playerMapID and mapID ~= playerMapID then
            local okExit, ex, ey = self:TrySafeC("C_QuestLog", "GetNextWaypointForMap", questID, playerMapID)
            local okTxt, wpText = self:TrySafeC("C_QuestLog", "GetNextWaypointText", questID)
            local finalZone = self:GetMapName(mapID)
            if okExit and self:IsSafeNumber(ex) and self:IsSafeNumber(ey) and (ex > 0 or ey > 0) then
                return {
                    questID = questID,
                    mapID = playerMapID,
                    x = ex,
                    y = ey,
                    finalMapID = mapID,
                    finalZoneName = finalZone,
                    waypointText = (okTxt and self:IsSafeString(wpText) and wpText ~= "") and wpText or nil,
                    isCrossMap = true,
                    title = title,
                    zoneName = finalZone,
                    isComplete = isComplete,
                }
            end
            return {
                questID = questID,
                mapID = mapID,
                x = x,
                y = y,
                finalMapID = mapID,
                finalZoneName = finalZone,
                waypointText = (okTxt and self:IsSafeString(wpText) and wpText ~= "") and wpText or nil,
                isCrossMap = true,
                title = title,
                zoneName = finalZone,
                isComplete = isComplete,
            }
        end

        return {
            questID = questID,
            mapID = mapID,
            x = x,
            y = y,
            finalMapID = mapID,
            isCrossMap = false,
            title = title,
            zoneName = self:GetMapName(mapID),
            isComplete = isComplete,
        }
    end

    -- 2. Yontem: Bulunulan haritada GetNextWaypointForMap / GetQuestsOnMap
    if playerMapID then
        local okForMap, fx, fy = self:TrySafeC("C_QuestLog", "GetNextWaypointForMap", questID, playerMapID)
        if okForMap and self:IsSafeNumber(fx) and self:IsSafeNumber(fy) and (fx > 0 or fy > 0) then
            local okTxt, wpText = self:TrySafeC("C_QuestLog", "GetNextWaypointText", questID)
            return {
                questID = questID,
                mapID = playerMapID,
                x = fx,
                y = fy,
                isCrossMap = (okTxt and self:IsSafeString(wpText) and wpText ~= "") and true or false,
                waypointText = (okTxt and self:IsSafeString(wpText) and wpText ~= "") and wpText or nil,
                title = title,
                zoneName = self:GetMapName(playerMapID),
                isComplete = isComplete,
            }
        end

        local okOnMap, questsOnMap = self:SafeC("C_QuestLog", "GetQuestsOnMap", playerMapID)
        if okOnMap and type(questsOnMap) == "table" then
            for i = 1, #questsOnMap do
                local info = questsOnMap[i]
                if type(info) == "table" and info.questID == questID then
                    if self:IsSafeNumber(info.x) and self:IsSafeNumber(info.y) and (info.x > 0 or info.y > 0) then
                        return {
                            questID = questID,
                            mapID = playerMapID,
                            x = info.x,
                            y = info.y,
                            isCrossMap = false,
                            title = title,
                            zoneName = self:GetMapName(playerMapID),
                            isComplete = isComplete,
                        }
                    end
                end
            end
        end
    end

    return nil
end

-- Aktif hedefi temizler (Blizzard harita pinlemesi kullanilmaz)
function ns:ClearQuestWaypoint(silent)
    self.activeQuestID = nil
    self.activeTarget = nil
    if not silent then
        self:Print("Hedef rota temizlendi.")
    end
    self:FireCallback("TARGET_CHANGED", nil)
    Waypoint:RequestTrackerRefresh()
    Waypoint:RefreshWorldMapCompletedCircles()
end

-- Goreve tiklandiginda nerede ne yapilacagini sohbete kisaca yazar
function ns:PrintQuestGuidance(loc)
    if type(loc) ~= "table" then
        return
    end
    local zoneName = loc.zoneName or (loc.mapID and self:GetMapName(loc.mapID))
    local whereText = ""
    if zoneName then
        whereText = " [" .. zoneName .. "]"
    end
    if self:IsSafeNumber(loc.x) and self:IsSafeNumber(loc.y) and (loc.x > 0 or loc.y > 0) then
        whereText = whereText .. string.format(" (%.1f, %.1f)", loc.x * 100, loc.y * 100)
    end

    if loc.isCorpse then
        self:Print("Ceset Konumu: |cff88ccff" .. (loc.title or "Ceset") .. "|r" .. whereText)
        return
    end

    if loc.isTrainer then
        self:Print("Class Trainer: |cffff88ff" .. (loc.title or "") .. "|r" .. whereText)
        return
    end

    if loc.isAvailable then
        self:Print("Gorev NPC'si: |cff33ccff" .. (loc.title or "") .. "|r" .. whereText)
        return
    end

    if loc.isComplete then
        self:Print("Teslim edilmeye hazir: |cff33ff66" .. (loc.title or "") .. "|r" .. whereText)
        return
    end

    if loc.isCrossMap then
        local dest = loc.finalZoneName or loc.zoneName or "Baska Harita"
        local exitHint = loc.waypointText and (" -> " .. loc.waypointText) or (" -> " .. dest .. " cikisi")
        self:Print("|cff38a8ff[Baska Harita]|r |cffffff00" .. (loc.title or "") .. "|r" .. exitHint .. whereText)
        return
    end

    self:Print("Yonlendirildi: |cffffff00" .. (loc.title or "") .. "|r" .. whereText)
    if self:IsSafeNumber(loc.questID) then
        local okObj, objectives = self:TrySafeC("C_QuestLog", "GetQuestObjectives", loc.questID)
        if okObj and type(objectives) == "table" then
            local shown = 0
            for i = 1, #objectives do
                local obj = objectives[i]
                if type(obj) == "table" and not obj.finished and self:IsSafeString(obj.text) and obj.text ~= "" then
                    self:Print("  - " .. obj.text)
                    shown = shown + 1
                    if shown >= 3 then
                        break
                    end
                end
            end
        end
    end
end

-- Verilen hedef konumu (loc) icin ic rota + ok + (gorev alma/teslim ise) NPC pingi ayarlar
-- Blizzard UserWaypoint harita pinlemesi tamamen kaldirildi.
function ns:SetQuestWaypointWithLoc(loc, silent)
    if type(loc) ~= "table" or not self:IsSafeNumber(loc.mapID)
        or not self:IsSafeNumber(loc.x) or not self:IsSafeNumber(loc.y) then
        return false
    end

    self.activeQuestID = loc.questID
    self.activeTarget = loc
    if self:IsSafeNumber(loc.questID) then
        lastKnownComplete[loc.questID] = loc.isComplete and true or false
    end

    -- Gorev alma (!) veya teslim (?) NPC'si ise minimap & haritada otomatik pingle
    if (loc.isAvailable or loc.isComplete) and type(self.PingQuestNPC) == "function" then
        self:PingQuestNPC(loc, loc.isComplete and "turnin" or "available")
    end

    if not silent then
        self:PrintQuestGuidance(loc)
    end

    self:FireCallback("TARGET_CHANGED", loc)
    Waypoint:RequestTrackerRefresh()
    Waypoint:RefreshWorldMapCompletedCircles()
    return true
end

-- Belirtilen gorev icin UserWaypoint + SuperTrack ayarlar
function ns:SetQuestWaypoint(questID, silent)
    if not self:IsSafeNumber(questID) then
        return false
    end

    local loc = self:GetQuestLocation(questID)
    if not loc then
        if not silent then
            self:Print("Bu gorev icin konum bilgisi bulunamadi.")
        end
        return false
    end

    return self:SetQuestWaypointWithLoc(loc, silent)
end

-- Ayni goreve tekrar basilirsa temizler, farkli goreve basilirsa waypoint koyar
function ns:ToggleQuestWaypoint(questID, fallbackLoc)
    if not self:IsSafeNumber(questID) then
        return
    end
    if self.activeQuestID == questID then
        self:ClearQuestWaypoint(false)
    else
        if fallbackLoc and (fallbackLoc.isAvailable or fallbackLoc.isTrainer or fallbackLoc.isService) then
            self:SetQuestWaypointWithLoc(fallbackLoc, false)
        elseif not self:SetQuestWaypoint(questID, false) and fallbackLoc then
            self:SetQuestWaypointWithLoc(fallbackLoc, false)
        end
    end
end

-- Bulunulan haritadaki siradaki en iyi gorevi puanlayarak secer (Ozellik 2 & 5)
function ns:SelectNearestQuest(excludeQuestID)
    local db = self.db or self.DEFAULTS
    if not db.autoSelectNearest then
        return false
    end
    if self.SmartQuest and type(self.SmartQuest.SelectBestQuest) == "function" then
        local ok = self.SmartQuest:SelectBestQuest(excludeQuestID, false)
        return ok
    end
    return false
end

-- Objective Tracker bloklari icin 16x16 "Git" butonu olusturma
-- Taint onlemek icin Blizzard block icine degil, UIParent uzerine olusturulur.
local function CreateTrackerButton()
    local btn = CreateFrame("Button", nil, UIParent)
    btn:SetSize(16, 16)
    btn:SetFrameStrata("MEDIUM")
    btn:SetMotionScriptsWhileDisabled(true)

    local icon = btn:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints()
    icon:SetTexture("Interface\\Minimap\\MinimapArrow")
    btn.icon = icon

    local highlight = btn:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints()
    highlight:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
    highlight:SetBlendMode("ADD")

    btn:SetScript("OnClick", function(selfBtn)
        if ns:IsInCombat() then
            ns:Print("Combat sirasinda UI degisikligi engellendi.")
            return
        end
        if selfBtn.questID then
            ns:ToggleQuestWaypoint(selfBtn.questID)
        end
    end)

    btn:SetScript("OnEnter", function(selfBtn)
        if not GameTooltip then
            return
        end
        GameTooltip:SetOwner(selfBtn, "ANCHOR_RIGHT")
        if not selfBtn.hasLocation then
            GameTooltip:SetText("Konum bilgisi yok", 1, 0.35, 0.35)
        elseif ns.activeQuestID == selfBtn.questID then
            GameTooltip:SetText("QuestGoToZ: Waypoint'i kaldir", 0.3, 1, 0.4)
            GameTooltip:AddLine("Tekrar tiklayarak isareti temizleyin.", 0.8, 0.8, 0.8, true)
        else
            local title = selfBtn.isComplete and "QuestGoToZ: Teslim NPC'sine git" or "QuestGoToZ: Git"
            GameTooltip:SetText(title, 1, 0.85, 0.2)
            GameTooltip:AddLine("Bu goreve waypoint koymak icin tiklayin.", 0.8, 0.8, 0.8, true)
        end
        GameTooltip:Show()
    end)

    btn:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)

    return btn
end

-- Tek bir Objective Tracker blogunu gunceller
local function UpdateBlockButton(block)
    if type(block) ~= "table" or not block.IsShown then
        return
    end
    local questID = block.id
    if not ns:IsSafeNumber(questID) then
        return
    end

    local btn = blockButtons[block]
    if not btn then
        btn = CreateTrackerButton()
        blockButtons[block] = btn
    end

    activeTrackerBlocks[block] = true
    btn.questID = questID

    btn:ClearAllPoints()
    btn:SetPoint("TOPRIGHT", block, "TOPRIGHT", 18, -2)

    local loc = ns:GetQuestLocation(questID)
    if loc then
        btn.hasLocation = true
        btn.isComplete = loc.isComplete
        btn:Enable()
        btn.icon:SetDesaturated(false)
        if ns.activeQuestID == questID then
            btn.icon:SetVertexColor(0.2, 1.0, 0.3, 1.0)
        elseif loc.isComplete then
            btn.icon:SetVertexColor(0.3, 0.85, 1.0, 1.0)
        else
            btn.icon:SetVertexColor(1.0, 0.85, 0.2, 1.0)
        end
    else
        btn.hasLocation = false
        btn.isComplete = false
        btn:Disable()
        btn.icon:SetDesaturated(true)
        btn.icon:SetVertexColor(0.5, 0.5, 0.5, 0.65)
    end

    btn:Show()
end

-- Retail 11.0+ / Midnight (usedBlocks[template][id] = block) ve duz (usedBlocks[id] = block) yapilarini tarar
local function ScanModuleBlocks(module)
    if type(module) ~= "table" or type(module.usedBlocks) ~= "table" then
        return
    end
    for _, v in pairs(module.usedBlocks) do
        if type(v) == "table" then
            if v.IsShown and v.id then
                if v:IsShown() then
                    UpdateBlockButton(v)
                end
            else
                for _, block in pairs(v) do
                    if type(block) == "table" and block.IsShown and block:IsShown() and block.id then
                        UpdateBlockButton(block)
                    end
                end
            end
        end
    end
end

local TRACKER_MODULE_NAMES = {
    "QuestObjectiveTracker",
    "CampaignQuestObjectiveTracker",
    "WorldQuestObjectiveTracker",
    "BonusObjectiveTracker",
}

function Waypoint:RefreshTrackerButtons()
    if ns:IsInCombat() then
        ns:RunOutOfCombat("refresh_tracker_buttons", function()
            Waypoint:RefreshTrackerButtons()
        end)
        return
    end

    if ns.db and ns.db.enableQuestModule == false then
        for _, btn in pairs(blockButtons) do
            btn:Hide()
        end
        return
    end

    wipe(activeTrackerBlocks)

    for i = 1, #TRACKER_MODULE_NAMES do
        local modName = TRACKER_MODULE_NAMES[i]
        local mod = _G[modName]
        if type(mod) == "table" then
            local ok, err = pcall(ScanModuleBlocks, mod)
            if not ok then
                ns:PrintError("scan_" .. modName, modName .. " tarama hatasi: " .. tostring(err))
            end
        end
    end

    -- Artik gorunmeyen veya kullanilmayan blok butonlarini gizle
    for block, btn in pairs(blockButtons) do
        if not activeTrackerBlocks[block] then
            btn:Hide()
        end
    end
end

function Waypoint:RequestTrackerRefresh()
    ns:RunOutOfCombat("refresh_tracker_buttons", function()
        Waypoint:RefreshTrackerButtons()
    end)
end

-- Objective Tracker yeniden cizildiginde hooksecurefunc ile butonlari yeniden konumlandir
local function HookTrackerModule(modName)
    if hookedModules[modName] then
        return
    end
    local mod = _G[modName]
    if type(mod) ~= "table" then
        return
    end
    if type(mod.Update) == "function" then
        hooksecurefunc(mod, "Update", function()
            Waypoint:RequestTrackerRefresh()
        end)
        hookedModules[modName] = true
    end
end

function Waypoint:InstallTrackerHooks()
    for i = 1, #TRACKER_MODULE_NAMES do
        HookTrackerModule(TRACKER_MODULE_NAMES[i])
    end

    if type(_G.ObjectiveTrackerFrame) == "table" and type(_G.ObjectiveTrackerFrame.Update) == "function" and not hookedModules["ObjectiveTrackerFrame"] then
        hooksecurefunc(_G.ObjectiveTrackerFrame, "Update", function()
            Waypoint:RequestTrackerRefresh()
        end)
        hookedModules["ObjectiveTrackerFrame"] = true
    end

    -- Eski/alternatif tracker fonksiyonu icin guvenli yedek kanca
    if type(_G.ObjectiveTracker_Update) == "function" and not hookedModules["ObjectiveTracker_Update"] then
        hooksecurefunc("ObjectiveTracker_Update", function()
            Waypoint:RequestTrackerRefresh()
        end)
        hookedModules["ObjectiveTracker_Update"] = true
    end
end

-- Aktif gorev durumunu (ornegin tamamlanip teslim NPC'sine donmesini) kontrol et
local function CheckActiveQuestUpdate()
    if not ns.activeQuestID then
        return
    end

    local okOn, isOnQuest = ns:TrySafeC("C_QuestLog", "IsOnQuest", ns.activeQuestID)
    if ns.activeTarget and (ns.activeTarget.isTrainer or ns.activeTarget.isCorpse) then
        return
    end
    if ns.activeTarget and ns.activeTarget.isAvailable then
        if okOn and isOnQuest then
            ns:SetQuestWaypoint(ns.activeQuestID, true)
        end
        return
    end

    if okOn and not isOnQuest then
        ns:ClearQuestWaypoint(true)
        return
    end

    local loc = ns:GetQuestLocation(ns.activeQuestID)
    if not loc then
        return
    end

    local prevComplete = lastKnownComplete[ns.activeQuestID]
    ns.activeTarget = loc

    -- Gorev yeni tamamlandiysa ses cal + ayar aciksa oku teslim NPC konumuna cevir (Ozellik 5 & 7)
    if loc.isComplete and not prevComplete then
        lastKnownComplete[ns.activeQuestID] = true
        local db = ns.db or ns.DEFAULTS
        if db.objectiveCompleteSound then
            local soundID = (type(_G.SOUNDKIT) == "table" and (_G.SOUNDKIT.READY_CHECK or _G.SOUNDKIT.IG_QUEST_LIST_COMPLETE)) or 8960
            ns:PlayAddonSound(soundID)
        end
        if db.autoTurnInRedirect then
            ns:Print("Gorev tamamlandi! Ok teslim NPC'sine cevrildi: |cff33ff66" .. loc.title .. "|r")
            ns:SetQuestWaypoint(ns.activeQuestID, true)
        else
            ns:FireCallback("TARGET_UPDATED", loc)
        end
    else
        ns:FireCallback("TARGET_UPDATED", loc)
    end
end

ns:RegisterCallback("PLAYER_LOGIN", function()
    Waypoint:InstallTrackerHooks()
    Waypoint:RequestTrackerRefresh()
end)

-- =====================================================================
-- Dunya Haritasi (M): Questie Tarzi Gorev Pinleri (Tamamlanan Yesil Daire + Devam Eden + Alinabilir !)
-- =====================================================================
local worldMapOverlay = nil
local worldMapPins = {}
local worldMapHooked = false

local function GetQuestPinKind(questID)
    local okObj, objectives = ns:TrySafeC("C_QuestLog", "GetQuestObjectives", questID)
    if okObj and type(objectives) == "table" then
        local hasLoot, hasObject, hasKill = false, false, false
        for i = 1, #objectives do
            local obj = objectives[i]
            if type(obj) == "table" and not obj.finished then
                if obj.type == "object" or obj.type == "event" then
                    hasObject = true
                elseif obj.type == "item" then
                    hasLoot = true
                elseif obj.type == "monster" then
                    hasKill = true
                end
            end
        end
        if hasLoot then return "loot" end
        if hasObject then return "object" end
        if hasKill then return "kill" end
    end
    return "kill"
end

-- Gruptaki oyuncularin bu goreve sahip olup olmadigini (Blizzard API + PartySync) dondurur
local function GetWorldMapPartyOwnership(questID)
    if not ns:IsSafeNumber(questID) or questID <= 0 then return nil end

    -- 1) PartySync detayli veri varsa (ilerleme yuzdesi dahil) once onu kullan
    if ns.PartySync and type(ns.PartySync.GetDetailedPartyStatus) == "function" then
        if type(ns.PartySync.RequestQuestStatus) == "function" then
            ns.PartySync:RequestQuestStatus(questID)
        end
        local pRows = ns.PartySync:GetDetailedPartyStatus(questID)
        if pRows and #pRows > 0 then
            return pRows
        end
    end

    -- 2) Dogrudan Blizzard API ile parti uyelerinde gorev var mi kontrol et (digerlerinde addon olmasa bile calisir)
    local okGrp, inGroup = ns:SafeGlobal("IsInGroup")
    if not (okGrp and inGroup) then return nil end

    local rows = {}
    for i = 1, 4 do
        local unit = "party" .. i
        local okEx, exists = ns:SafeGlobal("UnitExists", unit)
        if okEx and exists then
            local okN, name = ns:SafeGlobal("UnitName", unit)
            local safeName = (okN and ns:IsSafeString(name)) and name or unit
            local cr, cg, cb = 0.85, 0.90, 1.0
            local okC, _, classFile = ns:SafeGlobal("UnitClass", unit)
            if okC and ns:IsSafeString(classFile) and _G.RAID_CLASS_COLORS and _G.RAID_CLASS_COLORS[classFile] then
                local c = _G.RAID_CLASS_COLORS[classFile]
                cr, cg, cb = c.r, c.g, c.b
            end

            local onQuest = false
            local okOn, resOn = ns:TrySafeC("C_QuestLog", "IsUnitOnQuest", unit, questID)
            if okOn and resOn == true then
                onQuest = true
            else
                local okOn2, resOn2 = ns:SafeGlobal("IsUnitOnQuestByQuestID", questID, unit)
                if okOn2 and resOn2 == true then
                    onQuest = true
                end
            end

            table.insert(rows, {
                name = safeName,
                cr = cr, cg = cg, cb = cb,
                label = onQuest and "Bu gorevde" or "Gorev yok",
                lr = onQuest and 0.30 or 0.58,
                lg = onQuest and 1.00 or 0.62,
                lb = onQuest and 0.45 or 0.68,
            })
        end
    end
    return (#rows > 0) and rows or nil
end

-- =====================================================================
-- Gorev Zinciri (Adim Adim) & Shift + Hover XP / Para Odulu Yardimcilari
-- =====================================================================
local hoveredWorldMapPin = nil
local chainNextIndex = nil
local chainIndexBuilt = false

local function GetQuestDBField(qid, field)
    local qdb = _G.QuestDB
    if type(qdb) ~= "table" or type(qdb.Get) ~= "function" then
        return nil
    end
    local ok, val = pcall(qdb.Get, qid, field)
    if ok then return val end
    return nil
end

local function EnsureChainNextIndex()
    if chainIndexBuilt then return end
    chainIndexBuilt = true
    chainNextIndex = {}

    local qdb = _G.QuestDB
    if type(qdb) ~= "table" or type(qdb.Get) ~= "function" then
        return
    end

    local allIDs = nil
    if type(qdb.GetAllIds) == "function" then
        local ok, ids = pcall(qdb.GetAllIds)
        if ok and type(ids) == "table" then allIDs = ids end
    elseif type(qdb.ids) == "table" then
        allIDs = qdb.ids
    end

    if type(allIDs) == "table" then
        for _, qid in ipairs(allIDs) do
            if type(qid) == "number" then
                local preS = GetQuestDBField(qid, "preQuestSingle")
                if type(preS) == "table" and type(preS[1]) == "number" and not chainNextIndex[preS[1]] then
                    chainNextIndex[preS[1]] = qid
                end
                local preG = GetQuestDBField(qid, "preQuestGroup")
                if type(preG) == "table" and type(preG[1]) == "number" and not chainNextIndex[preG[1]] then
                    chainNextIndex[preG[1]] = qid
                end
            end
        end
    end
end

local function IsQuestDoneSafe(qid)
    local ok, done = ns:TrySafeC("C_QuestLog", "IsQuestFlaggedCompleted", qid)
    if ok and done then return true end
    if type(_G.IsQuestFlaggedCompleted) == "function" then
        local ok2, done2 = pcall(_G.IsQuestFlaggedCompleted, qid)
        if ok2 and done2 then return true end
    end
    return false
end

local function IsOnQuestSafe(qid)
    local ok, onQ = ns:TrySafeC("C_QuestLog", "IsOnQuest", qid)
    if ok and onQ then return true end
    return false
end

local function GetQuestChainSteps(questID)
    if not ns:IsSafeNumber(questID) then return nil, nil end
    EnsureChainNextIndex()

    local function GetPrev(qid)
        local preS = GetQuestDBField(qid, "preQuestSingle")
        if type(preS) == "table" and type(preS[1]) == "number" and preS[1] > 0 then
            return preS[1]
        end
        local preG = GetQuestDBField(qid, "preQuestGroup")
        if type(preG) == "table" and type(preG[1]) == "number" and preG[1] > 0 then
            return preG[1]
        end
        return nil
    end

    local function GetNext(qid)
        local nxt = GetQuestDBField(qid, "nextQuestInChain")
        if type(nxt) == "number" and nxt > 0 then return nxt end
        local bc = GetQuestDBField(qid, "breadcrumbForQuestId")
        if type(bc) == "number" and bc > 0 then return bc end
        local children = GetQuestDBField(qid, "childQuests")
        if type(children) == "table" and type(children[1]) == "number" and children[1] > 0 then
            return children[1]
        end
        if chainNextIndex and chainNextIndex[qid] then
            return chainNextIndex[qid]
        end
        return nil
    end

    -- 1. Zincirin baslangic gorevine kadar geri git (max 12 adim)
    local root = questID
    local seenBack = { [questID] = true }
    for _ = 1, 12 do
        local p = GetPrev(root)
        if not p or seenBack[p] then break end
        seenBack[p] = true
        root = p
    end

    -- 2. Baslangictan ileri dogru tum adimlari topla (max 14 adim)
    local steps = {}
    local seenFwd = {}
    local cur = root
    local currentIdx = nil

    for _ = 1, 14 do
        if not cur or seenFwd[cur] then break end
        seenFwd[cur] = true
        local name = GetQuestDBField(cur, "name") or ns:GetQuestTitle(cur) or ("Gorev #" .. tostring(cur))
        local lvl = GetQuestDBField(cur, "questLevel")
        local isCur = (cur == questID)
        local idx = #steps + 1
        if isCur then currentIdx = idx end
        steps[idx] = {
            id = cur,
            name = name,
            level = (type(lvl) == "number" and lvl > 0) and lvl or nil,
            done = IsQuestDoneSafe(cur),
            active = IsOnQuestSafe(cur),
            isCurrent = isCur,
        }
        cur = GetNext(cur)
    end

    -- Eger mevcut gorev geri/ileri zincirde 2'den az adim ciktiysa zincir degildir
    if #steps < 2 then
        return nil, nil
    end
    return steps, currentIdx
end

local function FormatCopper(copper)
    if not ns:IsSafeNumber(copper) or copper <= 0 then
        return nil
    end
    if type(_G.GetCoinTextureString) == "function" then
        local ok, s = pcall(_G.GetCoinTextureString, copper)
        if ok and ns:IsSafeString(s) and s ~= "" then
            return s
        end
    end
    local g = math.floor(copper / 10000)
    local s = math.floor((copper % 10000) / 100)
    local c = copper % 100
    local parts = {}
    if g > 0 then parts[#parts + 1] = string.format("|cffffd700%dg|r", g) end
    if s > 0 or g > 0 then parts[#parts + 1] = string.format("|cffc7c7cf%ds|r", s) end
    parts[#parts + 1] = string.format("|cffeda55f%dc|r", c)
    return table.concat(parts, " ")
end

local function EstimateQuestXPByLevel(lvl)
    if not ns:IsSafeNumber(lvl) or lvl <= 0 then return nil end
    local l = math.min(60, math.max(1, math.floor(lvl)))
    -- Classic/Forever standart gorev XP egrisi yaklasimi
    local base = math.floor((45 + (l * 45) + (l * l * 1.65)) / 10) * 10
    return base
end

local function FormatNumberComma(n)
    local s = tostring(math.floor(n or 0))
    return s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
end

local function GetQuestRewardInfo(questID)
    local xp, xpEstimated = nil, false
    local money = nil

    local okXP, rawXP = ns:SafeGlobal("GetQuestLogRewardXP", questID)
    if okXP and ns:IsSafeNumber(rawXP) and rawXP > 0 then
        xp = rawXP
    end

    local okM, rawM = ns:SafeGlobal("GetQuestLogRewardMoney", questID)
    if okM and ns:IsSafeNumber(rawM) and rawM > 0 then
        money = rawM
    end

    -- Gorev henuz alinmadiysa (! pin) ve Blizzard API 0 donduyse QuestieDB seviyesinden XP tahmini yap
    if not xp then
        local qLvl = GetQuestDBField(questID, "questLevel")
        local est = EstimateQuestXPByLevel(qLvl)
        if est and est > 0 then
            xp = est
            xpEstimated = true
        end
    end

    return xp, xpEstimated, money
end

local function RenderWorldMapPinTooltip(selfPin)
    if not GameTooltip or not selfPin or not selfPin.pinData then
        return
    end
    local d = selfPin.pinData
    GameTooltip:SetOwner(selfPin, "ANCHOR_RIGHT")
    if d.pinType == "service" then
        GameTooltip:SetText(d.title or "Hizmet Noktasi", 1.0, 0.86, 0.30)
        if d.serviceLabel then
            GameTooltip:AddLine("Kategori: " .. d.serviceLabel, 0.55, 0.88, 1.0)
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(string.format("Konum: %.1f, %.1f  |  Sol tik: Pingle & Yol goster", d.x * 100, d.y * 100), 0.72, 0.80, 0.90)
        GameTooltip:Show()
        return
    end

    local displayTitle = ns:GetQuestTitle(d.questID, d.title)
    GameTooltip:SetText(displayTitle or ("Gorev #" .. tostring(d.questID)), 1, 0.85, 0.2)
    if d.isMain then
        GameTooltip:AddLine("Ana Gorev (Hikaye)", 1.0, 0.62, 0.14)
    else
        GameTooltip:AddLine("Yan Gorev", 0.78, 0.82, 0.90)
    end
    if d.pinType == "completed" then
        GameTooltip:AddLine("Durum: Tamamlandi (Teslim NPC'si ?)", 0.25, 1.0, 0.40)
    elseif d.pinType == "available" then
        GameTooltip:AddLine("Durum: Alinabilir Gorev (!)", 0.30, 0.85, 1.0)
    elseif d.pinType == "locked" then
        GameTooltip:AddLine("Durum: Henuz Acik Degil (Kilitli !)", 0.78, 0.82, 0.92)
        if ns:IsSafeString(d.subLabel) and d.subLabel ~= "" then
            GameTooltip:AddLine("Kilit Sebebi: " .. d.subLabel, 1.0, 0.52, 0.45)
        end
    else
        if d.kind == "loot" then
            GameTooltip:AddLine("Tur: Toplama / Loot", 1.0, 0.84, 0.28)
        elseif d.kind == "object" then
            GameTooltip:AddLine("Tur: Nesne / Etkilesim", 0.35, 0.88, 1.0)
        else
            GameTooltip:AddLine("Tur: Mob Kesme", 1.0, 0.42, 0.35)
        end
        if ns:IsSafeString(d.subLabel) and d.subLabel ~= "" then
            GameTooltip:AddLine("Hedef: " .. d.subLabel, 1.0, 0.94, 0.72)
        end
        local okObj, objectives = ns:TrySafeC("C_QuestLog", "GetQuestObjectives", d.questID)
        if okObj and type(objectives) == "table" then
            for i = 1, math.min(#objectives, 5) do
                local obj = objectives[i]
                if type(obj) == "table" and ns:IsSafeString(obj.text) and obj.text ~= "" then
                    if obj.finished then
                        GameTooltip:AddLine("- " .. obj.text, 0.35, 1.0, 0.4)
                    else
                        GameTooltip:AddLine("- " .. obj.text, 0.92, 0.92, 0.92)
                    end
                end
            end
        end
    end

    -- Gorev Zinciri (ister ! ister ? ister aktif gorev olsun adim adim goster)
    local steps, curIdx = GetQuestChainSteps(d.questID)
    if steps and #steps >= 2 then
        GameTooltip:AddLine(" ")
        local hdr = curIdx
            and string.format("Gorev Zinciri (Adim %d / %d):", curIdx, #steps)
            or string.format("Gorev Zinciri (%d Adim):", #steps)
        GameTooltip:AddLine(hdr, 0.98, 0.78, 0.25)

        for i = 1, #steps do
            local st = steps[i]
            local lvlTag = st.level and string.format("[%d] ", st.level) or ""
            if st.isCurrent then
                GameTooltip:AddLine(string.format("  > %d. %s%s (Bu gorev)", i, lvlTag, st.name), 0.30, 0.95, 1.0)
            elseif st.done then
                GameTooltip:AddLine(string.format("  + %d. %s%s", i, lvlTag, st.name), 0.35, 0.95, 0.45)
            elseif st.active then
                GameTooltip:AddLine(string.format("  * %d. %s%s (Aktif)", i, lvlTag, st.name), 1.0, 0.90, 0.45)
            else
                GameTooltip:AddLine(string.format("    %d. %s%s", i, lvlTag, st.name), 0.68, 0.72, 0.80)
            end
        end
    end

    -- Shift basili tutuluyorsa XP ve Para odulunu goster
    if type(_G.IsShiftKeyDown) == "function" and _G.IsShiftKeyDown() then
        local xp, xpEst, money = GetQuestRewardInfo(d.questID)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Oduller (Shift):", 1.0, 0.84, 0.25)
        if xp then
            local xpStr = (xpEst and "~" or "") .. FormatNumberComma(xp) .. " XP" .. (xpEst and " (Tahmini)" or "")
            GameTooltip:AddDoubleLine("  Tecrube (XP):", xpStr, 0.80, 0.86, 0.95, 0.68, 0.48, 1.0)
        else
            GameTooltip:AddDoubleLine("  Tecrube (XP):", "Bilgi yok", 0.80, 0.86, 0.95, 0.60, 0.62, 0.68)
        end
        local coinStr = FormatCopper(money)
        if coinStr then
            GameTooltip:AddDoubleLine("  Para Odulu:", coinStr, 0.80, 0.86, 0.95, 1.0, 0.92, 0.55)
        elseif d.pinType == "available" or d.pinType == "locked" then
            GameTooltip:AddDoubleLine("  Para Odulu:", "Gorev alindiginda gorunur", 0.80, 0.86, 0.95, 0.65, 0.70, 0.78)
        else
            GameTooltip:AddDoubleLine("  Para Odulu:", "Yok", 0.80, 0.86, 0.95, 0.60, 0.62, 0.68)
        end
    else
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Shift basili tut: XP ve Para odulunu goster", 0.55, 0.88, 1.0)
    end

    -- Grupta kimlerin bu goreve sahip oldugunu goster
    local pRows = GetWorldMapPartyOwnership(d.questID)
    if pRows and #pRows > 0 then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Grupta Kimlerde Var:", 0.55, 0.86, 1.0)
        for i = 1, #pRows do
            local pr = pRows[i]
            GameTooltip:AddDoubleLine("  " .. pr.name, pr.label, pr.cr, pr.cg, pr.cb, pr.lr, pr.lg, pr.lb)
        end
    end

    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(string.format("Konum: %.1f, %.1f  |  Sol tik: Yol goster  |  Cift tik / Sag tik: Pingle", d.x * 100, d.y * 100), 0.72, 0.80, 0.90)
    GameTooltip:Show()
end

-- Shift tusuna basildiginda/birakildiginda acik tooltip'i anlik yenile
local modWatchFrame = CreateFrame("Frame")
modWatchFrame:RegisterEvent("MODIFIER_STATE_CHANGED")
modWatchFrame:SetScript("OnEvent", function(_, _, key)
    if key == "LSHIFT" or key == "RSHIFT" then
        if hoveredWorldMapPin and GameTooltip and GameTooltip:IsShown() then
            RenderWorldMapPinTooltip(hoveredWorldMapPin)
        end
    end
end)


local function GetOrCreateWorldMapPin(index)
    local pin = worldMapPins[index]
    if pin then
        return pin
    end
    pin = CreateFrame("Button", nil, worldMapOverlay)
    pin:SetSize(24, 24)
    pin:RegisterForClicks("LeftButtonUp", "RightButtonUp")

    -- Ic yari saydam daire dolgusu (tamamlanan yesil daire icin)
    local fill = pin:CreateTexture(nil, "BACKGROUND")
    fill:SetSize(20, 20)
    fill:SetPoint("CENTER", pin, "CENTER", 0, 0)
    fill:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
    fill:SetVertexColor(0.12, 0.92, 0.32, 0.42)
    pin.fill = fill

    -- Parlak dis halka
    local ring = pin:CreateTexture(nil, "OVERLAY", nil, 1)
    ring:SetSize(28, 28)
    ring:SetPoint("CENTER", pin, "CENTER", 0, 0)
    ring:SetTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    ring:SetBlendMode("ADD")
    pin.ring = ring

    -- Ikinci net cember (tamamlanan yesil daire)
    local ring2 = pin:CreateTexture(nil, "OVERLAY", nil, 2)
    ring2:SetSize(24, 24)
    ring2:SetPoint("CENTER", pin, "CENTER", 0, 0)
    ring2:SetTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    pin.ring2 = ring2

    -- Merkez ikon (alinabilir !, teslim ?, veya mob rozeti ile ayni saydam el/kilic)
    local icon = pin:CreateTexture(nil, "ARTWORK")
    icon:SetSize(16, 16)
    icon:SetPoint("CENTER", pin, "CENTER", 0, 0)
    local iconMask = pin:CreateMaskTexture()
    iconMask:SetAllPoints(icon)
    iconMask:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    icon:AddMaskTexture(iconMask)
    pin.icon = icon
    pin.iconMask = iconMask

    pin:SetScript("OnClick", function(selfPin, button)
        if ns:IsInCombat() or not selfPin.pinData then
            return
        end
        local d = selfPin.pinData
        local locData = {
            questID = d.questID,
            mapID = d.mapID,
            x = d.x,
            y = d.y,
            title = d.title,
            zoneName = ns:GetMapName(d.mapID),
            isComplete = (d.pinType == "completed"),
            isAvailable = (d.pinType == "available" or d.pinType == "locked"),
            isService = (d.pinType == "service"),
        }
        local pingKind = (d.pinType == "service" and "service")
            or (d.pinType == "completed" and "turnin")
            or ((d.pinType == "available" or d.pinType == "locked") and "available")
            or "quest"

        -- Sag tik: dogrudan pingle
        if button == "RightButton" then
            if type(ns.PingQuestNPC) == "function" then
                ns:PingQuestNPC(locData, pingKind)
            end
            return
        end

        -- Hizmet NPC'si (AH, Banka, Flight, Tamirci, Egitmen vb.): tek sol tikta hemen pingle + rota goster
        if d.pinType == "service" then
            if type(ns.PingQuestNPC) == "function" then
                ns:PingQuestNPC(locData, "service")
            end
            ns:ToggleQuestWaypoint(d.questID, locData)
            return
        end

        -- Gorevler: tek sol tik rota gosterir, cift sol tik (0.45 sn icinde) haritada & minimapte pingler
        local now = (type(_G.GetTime) == "function" and _G.GetTime()) or 0
        local isDouble = (selfPin._lastClickTime and (now - selfPin._lastClickTime) <= 0.45 and selfPin._lastClickQid == d.questID)
        selfPin._lastClickTime = now
        selfPin._lastClickQid = d.questID

        if isDouble then
            selfPin._lastClickTime = 0
            if type(ns.PingQuestNPC) == "function" then
                ns:PingQuestNPC(locData, pingKind)
            end
            -- Cift tikta waypoint kapanmasin, acik degilse ac
            if ns.activeQuestID ~= d.questID then
                ns:ToggleQuestWaypoint(d.questID, locData)
            end
            return
        end

        ns:ToggleQuestWaypoint(d.questID, locData)
    end)

    pin:SetScript("OnEnter", function(selfPin)
        hoveredWorldMapPin = selfPin
        RenderWorldMapPinTooltip(selfPin)
    end)

    pin:SetScript("OnLeave", function()
        hoveredWorldMapPin = nil
        if GameTooltip then GameTooltip:Hide() end
    end)

    pin:Hide()
    worldMapPins[index] = pin
    return pin
end

-- =====================================================================
-- Bagimsiz QuestieDB (LibQuestieDB / QuestDB / NpcDB / ItemDB / ObjectDB)
-- Questie ana addonu KAPALI olsa bile sadece QuestieDB acikken calisir!
-- =====================================================================
local uiMapToAreaCache = nil
local FALLBACK_UIMAP_TO_AREA = {
    [1429] = 12,   [37] = 12,   -- Elwynn Forest
    [1436] = 40,   [52] = 40,   -- Westfall
    [1433] = 44,   [49] = 44,   -- Redridge Mountains
    [1431] = 10,   [47] = 10,   -- Duskwood
    [1426] = 1,    [27] = 1,    -- Dun Morogh
    [1432] = 38,   [48] = 38,   -- Loch Modan
    [1437] = 11,   [56] = 11,   -- Wetlands
    [1417] = 45,   [14] = 45,   -- Arathi Highlands
    [1424] = 267,  [25] = 267,  -- Hillsbrad Foothills
    [1434] = 33,   [50] = 33,   -- Stranglethorn Vale
    [1420] = 85,   [18] = 85,   -- Tirisfal Glades
    [1421] = 130,  [21] = 130,  -- Silverpine Forest
    [1411] = 14,   [1]  = 14,   -- Durotar
    [1412] = 215,  [7]  = 215,  -- Mulgore
    [1413] = 17,   [10] = 17,   -- The Barrens
    [1438] = 141,  [57] = 141,  -- Teldrassil
    [1439] = 148,  [62] = 148,  -- Darkshore
    [1440] = 331,  [63] = 331,  -- Ashenvale
    [1446] = 440,  [71] = 440,  -- Tanaris
    [1453] = 1519, [84] = 1519, -- Stormwind City
    [1455] = 1537, [87] = 1537, -- Ironforge
    [1454] = 1637, [85] = 1637, -- Orgrimmar
    [1457] = 1657, [89] = 1657, -- Darnassus
    [1456] = 1638, [88] = 1638, -- Thunder Bluff
    [1458] = 1497, [90] = 1497, -- Undercity
}

local function GetAreaIDForUiMap(uiMapID)
    if not ns:IsSafeNumber(uiMapID) then return nil end
    if not uiMapToAreaCache then
        uiMapToAreaCache = {}
        local lib = _G.LibQuestieDB
        if type(lib) == "table" and type(lib.Support) == "table" and type(lib.Support.Get) == "function" then
            local okZ, zdb = pcall(lib.Support.Get, "ZoneDB")
            if okZ and type(zdb) == "table" and type(zdb.private) == "table" and type(zdb.private.areaIdToUiMapId) == "table" then
                for areaID, uID in pairs(zdb.private.areaIdToUiMapId) do
                    if ns:IsSafeNumber(uID) and not uiMapToAreaCache[uID] then
                        uiMapToAreaCache[uID] = areaID
                    end
                end
            end
        end
    end
    return uiMapToAreaCache[uiMapID] or FALLBACK_UIMAP_TO_AREA[uiMapID]
end

local function EmitQuestieDBSpawnsForQuest(qid, mapID, isComplete, questTitle, AddPin)
    local qdb = _G.QuestDB
    local ndb = _G.NpcDB
    local odb = _G.ObjectDB
    local idb = _G.ItemDB
    if type(qdb) ~= "table" or type(qdb.Get) ~= "function" then
        return 0
    end

    local areaID = GetAreaIDForUiMap(mapID)
    if not areaID then return 0 end

    local emitted = 0
    local maxPerQuest = 48
    local questTint = (qid % 5) + 1

    local function EmitCoordList(spawnsTbl, pinType, pinKind, subName)
        if type(spawnsTbl) ~= "table" then return end
        local coords = spawnsTbl[areaID]
        if type(coords) ~= "table" or #coords == 0 then return end
        local step = (#coords > 36) and math.max(1, math.floor(#coords / 32)) or 1
        for ci = 1, #coords, step do
            if emitted >= maxPerQuest then break end
            local pt = coords[ci]
            if type(pt) == "table" and ns:IsSafeNumber(pt[1]) and ns:IsSafeNumber(pt[2]) then
                local sx, sy = pt[1], pt[2]
                if sx > 0 and sy > 0 then
                    AddPin(qid, sx / 100, sy / 100, pinType, questTitle, pinKind, subName, questTint)
                    emitted = emitted + 1
                end
            end
        end
    end

    -- 1) Tamamlanmis gorev: Teslim NPC / Objesini (finishedBy) goster
    if isComplete then
        local okF, fin = pcall(qdb.Get, qid, "finishedBy")
        if okF and type(fin) == "table" then
            if type(fin[1]) == "table" and type(ndb) == "table" then
                for _, npcID in ipairs(fin[1]) do
                    local okS, sp = pcall(ndb.Get, npcID, "spawns")
                    local okN, nm = pcall(ndb.Get, npcID, "name")
                    if okS then EmitCoordList(sp, "completed", nil, (okN and ns:IsSafeString(nm)) and nm or nil) end
                end
            end
            if type(fin[2]) == "table" and type(odb) == "table" then
                for _, objID in ipairs(fin[2]) do
                    local okS, sp = pcall(odb.Get, objID, "spawns")
                    local okN, nm = pcall(odb.Get, objID, "name")
                    if okS then EmitCoordList(sp, "completed", nil, (okN and ns:IsSafeString(nm)) and nm or nil) end
                end
            end
        end
        return emitted
    end

    -- 2) Aktif gorev: objectives = { [1]=creatures, [2]=objects, [3]=items }
    local okO, objs = pcall(qdb.Get, qid, "objectives")
    if not (okO and type(objs) == "table") then
        return 0
    end

    -- Mob kesme hedefleri (objectives[1])
    if type(objs[1]) == "table" and type(ndb) == "table" then
        for _, cObj in ipairs(objs[1]) do
            if emitted >= maxPerQuest then break end
            local npcID = type(cObj) == "table" and cObj[1] or nil
            if ns:IsSafeNumber(npcID) then
                local okS, sp = pcall(ndb.Get, npcID, "spawns")
                local okN, nm = pcall(ndb.Get, npcID, "name")
                if okS then EmitCoordList(sp, "active", "kill", (okN and ns:IsSafeString(nm)) and nm or (type(cObj) == "table" and cObj[2] or nil)) end
            end
        end
    end

    -- Nesne/etkilesim hedefleri (objectives[2])
    if type(objs[2]) == "table" and type(odb) == "table" then
        for _, oObj in ipairs(objs[2]) do
            if emitted >= maxPerQuest then break end
            local objID = type(oObj) == "table" and oObj[1] or nil
            if ns:IsSafeNumber(objID) then
                local okS, sp = pcall(odb.Get, objID, "spawns")
                local okN, nm = pcall(odb.Get, objID, "name")
                if okS then EmitCoordList(sp, "active", "object", (okN and ns:IsSafeString(nm)) and nm or (type(oObj) == "table" and oObj[2] or nil)) end
            end
        end
    end

    -- Esya / Toplama hedefleri (objectives[3]) -> npcDrops + objectDrops
    if type(objs[3]) == "table" and type(idb) == "table" then
        for _, iObj in ipairs(objs[3]) do
            if emitted >= maxPerQuest then break end
            local itemID = type(iObj) == "table" and iObj[1] or nil
            if ns:IsSafeNumber(itemID) then
                local okIN, iNm = pcall(idb.Get, itemID, "name")
                local itemLabel = (okIN and ns:IsSafeString(iNm)) and iNm or (type(iObj) == "table" and iObj[2] or "Loot")
                local okND, npcDrops = pcall(idb.Get, itemID, "npcDrops")
                if okND and type(npcDrops) == "table" and type(ndb) == "table" then
                    for ni = 1, math.min(#npcDrops, 10) do
                        if emitted >= maxPerQuest then break end
                        local okS, sp = pcall(ndb.Get, npcDrops[ni], "spawns")
                        local okN, nm = pcall(ndb.Get, npcDrops[ni], "name")
                        local sub = (okN and ns:IsSafeString(nm)) and (nm .. " (" .. itemLabel .. ")") or itemLabel
                        if okS then EmitCoordList(sp, "active", "loot", sub) end
                    end
                end
                local okOD, objDrops = pcall(idb.Get, itemID, "objectDrops")
                if okOD and type(objDrops) == "table" and type(odb) == "table" then
                    for oi = 1, math.min(#objDrops, 8) do
                        if emitted >= maxPerQuest then break end
                        local okS, sp = pcall(odb.Get, objDrops[oi], "spawns")
                        local okN, nm = pcall(odb.Get, objDrops[oi], "name")
                        local sub = (okN and ns:IsSafeString(nm)) and nm or itemLabel
                        if okS then EmitCoordList(sp, "active", "object", sub) end
                    end
                end
            end
        end
    end

    return emitted
end

-- =====================================================================
-- Yakindaki Yuksek XP'li Alinabilir Gorevler ("Bu gorevi al!")
-- =====================================================================
local zoneQuestListCache = {}
local questXPDbCache = false

local function GetQuestXPFromDB(qid, questLevel)
    if questXPDbCache == false then
        questXPDbCache = nil
        local lib = _G.LibQuestieDB
        if type(lib) == "table" and type(lib.Support) == "table" and type(lib.Support.Get) == "function" then
            local okX, qxp = pcall(lib.Support.Get, "QuestXP")
            if okX and type(qxp) == "table" and type(qxp.db) == "table" then
                questXPDbCache = qxp.db
            end
        end
    end
    if questXPDbCache and questXPDbCache[qid] then
        local v = questXPDbCache[qid]
        if ns:IsSafeNumber(v) and v > 0 then return v end
        if type(v) == "table" then
            if ns:IsSafeNumber(v[2]) and v[2] > 0 then return v[2] end
            if ns:IsSafeNumber(v.xp) and v.xp > 0 then return v.xp end
        end
    end
    -- Yedek: Classic seviye bazli tahmini gorev XP'si
    local lv = (ns:IsSafeNumber(questLevel) and questLevel > 0) and questLevel or 1
    return math.floor(40 + lv * 55 + (lv * lv) * 1.6)
end

local function BuildZoneQuestCache(areaID)
    if zoneQuestListCache[areaID] ~= nil then
        return zoneQuestListCache[areaID]
    end
    local list = {}
    local qdb = _G.QuestDB
    local ndb = _G.NpcDB
    if type(qdb) == "table" and type(qdb.GetAllIds) == "function" and type(ndb) == "table" then
        local okIds, allIds = pcall(qdb.GetAllIds)
        if okIds and type(allIds) == "table" then
            for _, qid in ipairs(allIds) do
                local okZ, zos = pcall(qdb.Get, qid, "zoneOrSort")
                if okZ and zos == areaID then
                    local okSt, startedBy = pcall(qdb.Get, qid, "startedBy")
                    if okSt and type(startedBy) == "table" and type(startedBy[1]) == "table" and #startedBy[1] > 0 then
                        local npcID = startedBy[1][1]
                        local okSp, sp = pcall(ndb.Get, npcID, "spawns")
                        local coords = (okSp and type(sp) == "table") and sp[areaID] or nil
                        if type(coords) == "table" and type(coords[1]) == "table"
                            and ns:IsSafeNumber(coords[1][1]) and ns:IsSafeNumber(coords[1][2]) then
                            local okN, qName = pcall(qdb.Get, qid, "name")
                            local okRL, reqLvl = pcall(qdb.Get, qid, "requiredLevel")
                            local okQL, qLvl = pcall(qdb.Get, qid, "questLevel")
                            local okRR, reqRaces = pcall(qdb.Get, qid, "requiredRaces")
                            local okPreS, preSingle = pcall(qdb.Get, qid, "preQuestSingle")
                            local okPreG, preGroup = pcall(qdb.Get, qid, "preQuestGroup")
                            local okNpcN, npcName = pcall(ndb.Get, npcID, "name")
                            table.insert(list, {
                                questID = qid,
                                name = (okN and ns:IsSafeString(qName)) and qName or nil,
                                reqLvl = (okRL and ns:IsSafeNumber(reqLvl)) and reqLvl or 1,
                                questLevel = (okQL and ns:IsSafeNumber(qLvl)) and qLvl or 1,
                                reqRaces = (okRR and ns:IsSafeNumber(reqRaces)) and reqRaces or 0,
                                preSingle = (okPreS and type(preSingle) == "table") and preSingle or nil,
                                preGroup = (okPreG and type(preGroup) == "table") and preGroup or nil,
                                npcName = (okNpcN and ns:IsSafeString(npcName)) and npcName or nil,
                                x = coords[1][1] / 100,
                                y = coords[1][2] / 100,
                            })
                        end
                    end
                end
            end
        end
    end
    zoneQuestListCache[areaID] = list
    return list
end

function ns:GetNearbyHighXPQuests(playerMapID, px, py, mapWidth, mapHeight, maxDistMeters)
    local out = {}
    if not (self:IsSafeNumber(playerMapID) and self:IsSafeNumber(px) and self:IsSafeNumber(py)
        and self:IsSafeNumber(mapWidth) and self:IsSafeNumber(mapHeight) and mapWidth > 0 and mapHeight > 0) then
        return out
    end

    local areaID = GetAreaIDForUiMap(playerMapID)
    if not areaID then return out end

    local zoneQuests = BuildZoneQuestCache(areaID)
    if not zoneQuests or #zoneQuests == 0 then return out end

    local okLv, pLvl = self:SafeGlobal("UnitLevel", "player")
    local playerLvl = (okLv and self:IsSafeNumber(pLvl) and pLvl > 0) and pLvl or 1
    local okFac, faction = self:SafeGlobal("UnitFactionGroup", "player")
    local facMask = nil
    local lib = _G.LibQuestieDB
    if okFac and type(lib) == "table" and type(lib.Enum) == "table" and type(lib.Enum.factionRaceMasks) == "table" then
        facMask = lib.Enum.factionRaceMasks[faction]
    end

    local maxD = maxDistMeters or 260
    local minGoodXP = math.floor((40 + playerLvl * 55 + (playerLvl * playerLvl) * 1.6) * 0.70)

    for i = 1, #zoneQuests do
        local q = zoneQuests[i]
        local qid = q.questID
        -- Seviye ve fraksiyon uygunlugu
        local okLevel = (q.reqLvl <= playerLvl) and (q.questLevel >= math.max(1, playerLvl - 6)) and (q.questLevel <= playerLvl + 5)
        local okFaction = true
        if facMask and q.reqRaces and q.reqRaces > 0 and type(_G.bit) == "table" and type(_G.bit.band) == "function" then
            okFaction = (_G.bit.band(q.reqRaces, facMask) ~= 0)
        end

        if okLevel and okFaction then
            local okDone, isDone = self:TrySafeC("C_QuestLog", "IsQuestFlaggedCompleted", qid)
            local okOn, isOn = self:TrySafeC("C_QuestLog", "IsOnQuest", qid)
            if not (okDone and isDone == true) and not (okOn and isOn == true) then
                -- On gorev (preQuest) kontrolu
                local preOK = true
                if q.preSingle and #q.preSingle > 0 then
                    preOK = false
                    for _, pq in ipairs(q.preSingle) do
                        local okP, pDone = self:TrySafeC("C_QuestLog", "IsQuestFlaggedCompleted", pq)
                        if okP and pDone == true then preOK = true; break end
                    end
                end
                if preOK and q.preGroup and #q.preGroup > 0 then
                    for _, pq in ipairs(q.preGroup) do
                        local okP, pDone = self:TrySafeC("C_QuestLog", "IsQuestFlaggedCompleted", pq)
                        if not (okP and pDone == true) then preOK = false; break end
                    end
                end

                if preOK then
                    local dist = self:ComputeDistanceAndAngle(px, py, q.x, q.y, mapWidth, mapHeight)
                    if dist and dist <= maxD then
                        local xp = GetQuestXPFromDB(qid, q.questLevel)
                        if xp >= minGoodXP then
                            table.insert(out, {
                                questID = qid,
                                title = self:GetQuestTitle(qid, q.name),
                                questLevel = q.questLevel,
                                xp = xp,
                                dist = dist,
                                npcName = q.npcName,
                                mapID = playerMapID,
                                x = q.x,
                                y = q.y,
                            })
                        end
                    end
                end
            end
        end
    end

    table.sort(out, function(a, b)
        if a.xp ~= b.xp then return a.xp > b.xp end
        return a.dist < b.dist
    end)

    return out
end

-- Verilen haritadaki tum Questie tarzi gorev noktalarini toplar (World Map + Minimap ortak)
function Waypoint:CollectMapQuestPoints(mapID)
    local points = {}
    if not ns:IsSafeNumber(mapID) then
        return points
    end
    local seen = {}

    local function AddPin(questID, x, y, pinType, explicitTitle, explicitKind, explicitSub, tintIdx)
        if not ns:IsSafeNumber(questID) then
            return
        end
        if not ns:IsSafeNumber(x) or not ns:IsSafeNumber(y) or (x <= 0 and y <= 0) then
            return
        end
        local spotKey = string.format("%d:%d:%d", questID, math.floor(x * 65), math.floor(y * 65))
        if seen[spotKey] then
            return
        end
        seen[spotKey] = true
        local title = ns:GetQuestTitle(questID, explicitTitle)
        table.insert(points, {
            questID = questID,
            mapID = mapID,
            x = x,
            y = y,
            pinType = pinType,
            title = title,
            isMain = ns:IsMainQuest(questID, nil, mapID),
            kind = explicitKind or ((pinType == "active") and GetQuestPinKind(questID) or nil),
            subLabel = explicitSub,
            tintIdx = tintIdx,
        })
    end

    -- 1) Haritadaki aktif ve tamamlanmis gorevler
    local okOnMap, questsOnMap = ns:TrySafeC("C_QuestLog", "GetQuestsOnMap", mapID)
    if okOnMap and type(questsOnMap) == "table" then
        for i = 1, #questsOnMap do
            local info = questsOnMap[i]
            if type(info) == "table" and ns:IsSafeNumber(info.questID) then
                local okComp, isComp = ns:TrySafeC("C_QuestLog", "IsComplete", info.questID)
                local okOn, isOn = ns:TrySafeC("C_QuestLog", "IsOnQuest", info.questID)
                if okComp and isComp == true then
                    AddPin(info.questID, info.x, info.y, "completed", nil)
                elseif okOn and isOn == true then
                    AddPin(info.questID, info.x, info.y, "active", nil)
                else
                    AddPin(info.questID, info.x, info.y, "available", nil)
                end
            end
        end
    end

    -- 2) Gunlukteki TUM aktif ve tamamlanmis gorevler (C_QuestLog.GetQuestsOnMap dondurmese bile haritada goster!)
    local okNum, numEntries = ns:TrySafeC("C_QuestLog", "GetNumQuestLogEntries")
    if okNum and ns:IsSafeNumber(numEntries) then
        local okPM, playerMapID = ns:TrySafeC("C_Map", "GetBestMapForUnit", "player")
        for idx = 1, numEntries do
            local okInfo, info = ns:TrySafeC("C_QuestLog", "GetInfo", idx)
            if okInfo and type(info) == "table" and not info.isHeader and not info.isHidden and ns:IsSafeNumber(info.questID) then
                local qid = info.questID
                local okComp, isComp = ns:TrySafeC("C_QuestLog", "IsComplete", qid)
                local pType = (okComp and isComp == true) and "completed" or "active"

                local addedForQuest = false
                -- 2a) C_QuestLog.GetNextWaypointForMap(qid, mapID)
                local okFor, fx, fy = ns:TrySafeC("C_QuestLog", "GetNextWaypointForMap", qid, mapID)
                if okFor and ns:IsSafeNumber(fx) and ns:IsSafeNumber(fy) and (fx > 0 or fy > 0) then
                    AddPin(qid, fx, fy, pType, info.title)
                    addedForQuest = true
                end

                -- 2b) C_QuestLog.GetNextWaypoint(qid)
                if not addedForQuest then
                    local okNext, qMapID, nx, ny = ns:TrySafeC("C_QuestLog", "GetNextWaypoint", qid)
                    if okNext and qMapID == mapID and ns:IsSafeNumber(nx) and ns:IsSafeNumber(ny) and (nx > 0 or ny > 0) then
                        AddPin(qid, nx, ny, pType, info.title)
                        addedForQuest = true
                    end
                end

                -- 2c) QuestPOIGetIconInfo yedegi (mevcut haritada)
                if not addedForQuest and okPM and playerMapID == mapID and type(_G.QuestPOIGetIconInfo) == "function" then
                    local okPoi, _, pxPoi, pyPoi = pcall(_G.QuestPOIGetIconInfo, qid)
                    if okPoi and ns:IsSafeNumber(pxPoi) and ns:IsSafeNumber(pyPoi) and (pxPoi > 0 or pyPoi > 0) then
                        AddPin(qid, pxPoi, pyPoi, pType, info.title)
                        addedForQuest = true
                    end
                end

                -- 2d) Dogrudan QuestieDB (QuestDB/NpcDB/ItemDB/ObjectDB) ile mob/toplama/teslim spawnlarini ciz
                local qdbEmitted = EmitQuestieDBSpawnsForQuest(qid, mapID, (pType == "completed"), info.title, AddPin)
                if qdbEmitted > 0 then
                    addedForQuest = true
                end

                -- 2e) Eger Questie ana addonu da aciksa ve QuestieDB bos donduyse yedek olarak QuestieLoader'i dene
                if qdbEmitted == 0 and pType == "active" and type(_G.QuestieLoader) == "table" and type(_G.QuestieLoader.ImportModule) == "function" then
                    local okQDB, qdb = pcall(_G.QuestieLoader.ImportModule, _G.QuestieLoader, "QuestieDB")
                    local okZD, zdb = pcall(_G.QuestieLoader.ImportModule, _G.QuestieLoader, "ZoneDB")
                    if okQDB and type(qdb) == "table" and type(qdb.GetQuest) == "function" then
                        local areaID = nil
                        if okZD and type(zdb) == "table" and type(zdb.GetAreaIdByUiMapId) == "function" then
                            local okA, aID = pcall(zdb.GetAreaIdByUiMapId, zdb, mapID)
                            if okA and ns:IsSafeNumber(aID) then areaID = aID end
                        end
                        local okQ, qObj = pcall(qdb.GetQuest, qid)
                        if okQ and type(qObj) == "table" and areaID and type(qObj.ObjectiveData) == "table" then
                            local spawnAdded = 0
                            local maxPerQuest = 48
                            local questTint = (qid % 5) + 1

                            local function EmitSpawns(spawnsTbl, pinKind, subName)
                                if type(spawnsTbl) ~= "table" then return end
                                local coords = spawnsTbl[areaID]
                                if type(coords) ~= "table" or #coords == 0 then return end
                                local step = (#coords > 36) and math.max(1, math.floor(#coords / 32)) or 1
                                for ci = 1, #coords, step do
                                    if spawnAdded >= maxPerQuest then break end
                                    local pt = coords[ci]
                                    if type(pt) == "table" and ns:IsSafeNumber(pt[1]) and ns:IsSafeNumber(pt[2]) then
                                        AddPin(qid, pt[1] / 100, pt[2] / 100, "active", info.title, pinKind, subName, questTint)
                                        spawnAdded = spawnAdded + 1
                                    end
                                end
                            end

                            for _, oData in ipairs(qObj.ObjectiveData) do
                                if spawnAdded >= maxPerQuest then break end
                                if type(oData) == "table" and ns:IsSafeNumber(oData.Id) then
                                    if oData.Type == "monster" and type(qdb.QueryNPCSingle) == "function" then
                                        local okSp, sp = pcall(qdb.QueryNPCSingle, oData.Id, "spawns")
                                        local okNm, nm = pcall(qdb.QueryNPCSingle, oData.Id, "name")
                                        if okSp then EmitSpawns(sp, "kill", (okNm and ns:IsSafeString(nm)) and nm or oData.Text) end
                                    elseif oData.Type == "object" and type(qdb.QueryObjectSingle) == "function" then
                                        local okSp, sp = pcall(qdb.QueryObjectSingle, oData.Id, "spawns")
                                        local okNm, nm = pcall(qdb.QueryObjectSingle, oData.Id, "name")
                                        if okSp then EmitSpawns(sp, "object", (okNm and ns:IsSafeString(nm)) and nm or oData.Text) end
                                    elseif oData.Type == "item" and type(qdb.QueryItemSingle) == "function" then
                                        local okINm, iNm = pcall(qdb.QueryItemSingle, oData.Id, "name")
                                        local itemLabel = (okINm and ns:IsSafeString(iNm)) and iNm or oData.Text
                                        local okND, npcDrops = pcall(qdb.QueryItemSingle, oData.Id, "npcDrops")
                                        if okND and type(npcDrops) == "table" and type(qdb.QueryNPCSingle) == "function" then
                                            for ni = 1, math.min(#npcDrops, 10) do
                                                if spawnAdded >= maxPerQuest then break end
                                                local okSp, sp = pcall(qdb.QueryNPCSingle, npcDrops[ni], "spawns")
                                                local okNm, nm = pcall(qdb.QueryNPCSingle, npcDrops[ni], "name")
                                                local sub = (okNm and ns:IsSafeString(nm)) and (nm .. " (" .. (itemLabel or "Loot") .. ")") or itemLabel
                                                if okSp then EmitSpawns(sp, "loot", sub) end
                                            end
                                        end
                                        local okOD, objDrops = pcall(qdb.QueryItemSingle, oData.Id, "objectDrops")
                                        if okOD and type(objDrops) == "table" and type(qdb.QueryObjectSingle) == "function" then
                                            for oi = 1, math.min(#objDrops, 8) do
                                                if spawnAdded >= maxPerQuest then break end
                                                local okSp, sp = pcall(qdb.QueryObjectSingle, objDrops[oi], "spawns")
                                                local okNm, nm = pcall(qdb.QueryObjectSingle, objDrops[oi], "name")
                                                local sub = (okNm and ns:IsSafeString(nm)) and nm or itemLabel
                                                if okSp then EmitSpawns(sp, "object", sub) end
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

    -- 3) Haritadaki alinabilir gorevler (!)
    local okLines, questLines = ns:TrySafeC("C_QuestLine", "GetAvailableQuestLines", mapID)
    if okLines and type(questLines) == "table" then
        for i = 1, #questLines do
            local ql = questLines[i]
            if type(ql) == "table" and not ql.isHidden and ns:IsSafeNumber(ql.questID) and not seen[ql.questID] then
                local okDone, isDone = ns:TrySafeC("C_QuestLog", "IsQuestFlaggedCompleted", ql.questID)
                local okOn, isOn = ns:TrySafeC("C_QuestLog", "IsOnQuest", ql.questID)
                if not (okDone and isDone == true) and not (okOn and isOn == true) then
                    AddPin(ql.questID, ql.x, ql.y, "available", ql.questName)
                end
            end
        end
    end

    -- 4) QuestieDB uzerinden bolgedeki gecerli alinabilir & kilitli zincir gorevlerini goster
    --    (Event/tekrarlanabilir, karsi faction, exclusiveTo, nextQuest tamamlanmis veya meslek/itibar kilitli hayalet gorevler ELENIR)
    local areaID = GetAreaIDForUiMap(mapID)
    if areaID and type(_G.QuestDB) == "table" and type(_G.QuestDB.GetAllIds) == "function" then
        if not ns._zoneQuestsCache then
            ns._zoneQuestsCache = {}
            local okIds, allIds = pcall(_G.QuestDB.GetAllIds)
            local ndb = _G.NpcDB
            local odb = _G.ObjectDB
            if okIds and type(allIds) == "table" then
                for _, qid in ipairs(allIds) do
                    if type(qid) == "number" then
                        local started = GetQuestDBField(qid, "startedBy")
                        if type(started) == "table" then
                            local addedAreas = {}
                            local function AddStarterSpawns(spawnsTbl, starterNpcID)
                                if type(spawnsTbl) ~= "table" then return end
                                for aID, coords in pairs(spawnsTbl) do
                                    if type(aID) == "number" and not addedAreas[aID] and type(coords) == "table" and #coords > 0 then
                                        local pt = coords[1]
                                        if type(pt) == "table" and ns:IsSafeNumber(pt[1]) and ns:IsSafeNumber(pt[2]) and pt[1] > 0 and pt[2] > 0 then
                                            addedAreas[aID] = true
                                            local bucket = ns._zoneQuestsCache[aID]
                                            if not bucket then
                                                bucket = {}
                                                ns._zoneQuestsCache[aID] = bucket
                                            end
                                            bucket[#bucket + 1] = {
                                                qid = qid,
                                                x = pt[1] / 100,
                                                y = pt[2] / 100,
                                                npcID = starterNpcID,
                                            }
                                        end
                                    end
                                end
                            end
                            if type(started[1]) == "table" and type(ndb) == "table" and type(ndb.Get) == "function" then
                                for _, npcID in ipairs(started[1]) do
                                    local okS, sp = pcall(ndb.Get, npcID, "spawns")
                                    if okS then AddStarterSpawns(sp, npcID) end
                                end
                            end
                            if type(started[2]) == "table" and type(odb) == "table" and type(odb.Get) == "function" then
                                for _, objID in ipairs(started[2]) do
                                    local okS, sp = pcall(odb.Get, objID, "spawns")
                                    if okS then AddStarterSpawns(sp, nil) end
                                end
                            end
                        end
                    end
                end
            end
        end

        local zoneList = ns._zoneQuestsCache[areaID]
        if type(zoneList) == "table" then
            local playerLvl = (type(_G.UnitLevel) == "function" and _G.UnitLevel("player")) or 60
            local _, _, raceID = (type(_G.UnitRace) == "function" and _G.UnitRace("player")) or nil
            local _, _, classID = (type(_G.UnitClass) == "function" and _G.UnitClass("player")) or nil
            local playerFaction = (type(_G.UnitFactionGroup) == "function" and _G.UnitFactionGroup("player")) or nil
            local playerFactionChar = (playerFaction == "Alliance") and "A" or ((playerFaction == "Horde") and "H" or nil)

            local playerRaceMask = (type(raceID) == "number" and raceID > 0) and (2 ^ (raceID - 1)) or 0
            if type(_G.LibQuestieDB) == "table" and type(_G.LibQuestieDB.Constants) == "table"
                and type(_G.LibQuestieDB.Constants.raceMaskById) == "table" and raceID then
                playerRaceMask = _G.LibQuestieDB.Constants.raceMaskById[raceID] or playerRaceMask
            end
            local playerClassMask = (type(classID) == "number" and classID > 0) and (2 ^ (classID - 1)) or 0
            local band = (type(_G.bit) == "table" and _G.bit.band) or nil
            local ndb = _G.NpcDB

            local function IsQuestEliminated(qid, starterNpcID)
                -- 1. Irk / sinif kontrolu
                local reqRaces = GetQuestDBField(qid, "requiredRaces")
                if band and type(reqRaces) == "number" and reqRaces > 0 and playerRaceMask > 0 then
                    if band(reqRaces, playerRaceMask) == 0 then return true end
                end
                local reqClasses = GetQuestDBField(qid, "requiredClasses")
                if band and type(reqClasses) == "number" and reqClasses > 0 and playerClassMask > 0 then
                    if band(reqClasses, playerClassMask) == 0 then return true end
                end

                -- 2. Baslatici NPC faction kontrolu (Alliance'a Horde NPC'si gosterme!)
                if starterNpcID and playerFactionChar and type(ndb) == "table" and type(ndb.Get) == "function" then
                    local okF, fStr = pcall(ndb.Get, starterNpcID, "friendlyToFaction")
                    if okF and type(fStr) == "string" and fStr ~= "" and not fStr:find(playerFactionChar, 1, true) then
                        return true
                    end
                end

                -- 3. Tekrarlanabilir / sezonluk event gorevlerini ele (specialFlags bit 1 veya 2)
                local spFlags = GetQuestDBField(qid, "specialFlags")
                if band and type(spFlags) == "number" and spFlags > 0 and band(spFlags, 3) ~= 0 then
                    return true
                end

                -- 4. Meslek / ozel buyu / itibar / max seviye sinirli gorevleri ele
                if GetQuestDBField(qid, "requiredSkill") ~= nil then return true end
                if GetQuestDBField(qid, "requiredSpell") ~= nil then return true end
                if GetQuestDBField(qid, "requiredSpecialization") ~= nil then return true end
                if GetQuestDBField(qid, "requiredMinRep") ~= nil then return true end
                if GetQuestDBField(qid, "requiredMaxRep") ~= nil then return true end
                local maxLvl = GetQuestDBField(qid, "requiredMaxLevel")
                if type(maxLvl) == "number" and maxLvl > 0 and playerLvl > maxLvl then
                    return true
                end
                local parentQ = GetQuestDBField(qid, "parentQuest")
                if type(parentQ) == "number" and parentQ > 0 and not IsOnQuestSafe(parentQ) then
                    return true
                end

                -- 5. Zaten ilerlenmis veya birbirini iptal eden (exclusive/breadcrumb/next) gorevleri ele
                local nextQ = GetQuestDBField(qid, "nextQuestInChain")
                if type(nextQ) == "number" and nextQ > 0 and (IsQuestDoneSafe(nextQ) or IsOnQuestSafe(nextQ)) then
                    return true
                end
                local bcFor = GetQuestDBField(qid, "breadcrumbForQuestId")
                if type(bcFor) == "number" and bcFor > 0 and (IsQuestDoneSafe(bcFor) or IsOnQuestSafe(bcFor)) then
                    return true
                end
                local availUntil = GetQuestDBField(qid, "availableUntilCompleted")
                if type(availUntil) == "number" and availUntil > 0 and IsQuestDoneSafe(availUntil) then
                    return true
                end
                local disBy = GetQuestDBField(qid, "disabledByQuest")
                if type(disBy) == "number" and disBy > 0 and IsOnQuestSafe(disBy) then
                    return true
                end
                local excl = GetQuestDBField(qid, "exclusiveTo")
                if type(excl) == "table" then
                    for _, exId in ipairs(excl) do
                        if type(exId) == "number" and (IsQuestDoneSafe(exId) or IsOnQuestSafe(exId)) then
                            return true
                        end
                    end
                end

                -- 6. Cok yuksek seviye (oyuncudan +10 seviyeden fazla) gorevlerle haritayi bogma
                local reqLvl = GetQuestDBField(qid, "requiredLevel")
                if type(reqLvl) == "number" and reqLvl > (playerLvl + 10) then
                    return true
                end

                return false
            end

            for i = 1, #zoneList do
                local item = zoneList[i]
                local qid = item.qid
                if not seen[qid] and not IsQuestDoneSafe(qid) and not IsOnQuestSafe(qid) and not IsQuestEliminated(qid, item.npcID) then
                    local reasons = {}
                    local reqLvl = GetQuestDBField(qid, "requiredLevel")
                    if type(reqLvl) == "number" and reqLvl > playerLvl then
                        reasons[#reasons + 1] = "Seviye " .. tostring(reqLvl) .. " gerekli"
                    end

                    local preS = GetQuestDBField(qid, "preQuestSingle")
                    if type(preS) == "table" and #preS > 0 then
                        local anyDone = false
                        for _, pid in ipairs(preS) do
                            if IsQuestDoneSafe(pid) then anyDone = true; break end
                        end
                        if not anyDone then
                            local pName = GetQuestDBField(preS[1], "name") or ("#" .. tostring(preS[1]))
                            reasons[#reasons + 1] = "On gorev: " .. pName
                        end
                    end

                    local preG = GetQuestDBField(qid, "preQuestGroup")
                    if type(preG) == "table" and #preG > 0 then
                        for _, pid in ipairs(preG) do
                            if not IsQuestDoneSafe(pid) then
                                local pName = GetQuestDBField(pid, "name") or ("#" .. tostring(pid))
                                reasons[#reasons + 1] = "On gorev: " .. pName
                                break
                            end
                        end
                    end

                    local qName = GetQuestDBField(qid, "name") or ("Gorev #" .. tostring(qid))
                    if #reasons > 0 then
                        AddPin(qid, item.x, item.y, "locked", qName, nil, table.concat(reasons, " | "))
                    else
                        AddPin(qid, item.x, item.y, "available", qName)
                    end
                end
            end
        end
    end

    return points
end

-- =====================================================================
-- M Haritasi Sol Ust Filtre Ikonu + Sehir / Hizmet / Meslek Noktalari
-- =====================================================================
local MAP_FILTER_DEFS = {
    { key = "quests_active",    label = "Aktif Gorevler",            def = true,  icon = "Interface\\GossipFrame\\BattleMasterGossipIcon", color = {1.0, 0.45, 0.35} },
    { key = "quests_completed", label = "Tamamlanan / Teslim (?)",   def = true,  icon = "Interface\\GossipFrame\\ActiveQuestIcon",        color = {0.25, 1.0, 0.45} },
    { key = "quests_available", label = "Alinabilir Gorevler (!)",   def = true,  icon = "Interface\\GossipFrame\\AvailableQuestIcon",     color = {1.0, 0.85, 0.20} },
    { key = "quests_locked",    label = "Acik Olmayan / Zincir (!)", def = true,  icon = "Interface\\GossipFrame\\AvailableQuestIcon",     color = {0.25, 0.90, 1.0} },
    { key = "service_ah",       label = "Muzayede Evi (AH)",         def = true,  icon = "Interface\\Minimap\\Tracking\\Auctioneer",       color = {1.0, 0.84, 0.25} },
    { key = "service_bank",     label = "Banka",                     def = true,  icon = "Interface\\Minimap\\Tracking\\Banker",           color = {0.95, 0.78, 0.30} },
    { key = "service_flight",   label = "Ucus Noktasi (Flight)",     def = true,  icon = "Interface\\Minimap\\Tracking\\FlightMaster",     color = {0.35, 0.88, 1.0} },
    { key = "service_repair",   label = "Tamirci / Satici",          def = false, icon = "Interface\\Minimap\\Tracking\\Repair",           color = {0.95, 0.65, 0.30} },
    { key = "service_inn",      label = "Hanci (Innkeeper)",         def = false, icon = "Interface\\Minimap\\Tracking\\Innkeeper",        color = {0.55, 0.95, 0.65} },
    { key = "service_trainer",  label = "Sinif Egitmeni",            def = false, icon = "Interface\\Minimap\\Tracking\\Class",            color = {0.85, 0.55, 1.0} },
    { key = "prof_mining",      label = "Mining (Madencilik)",       def = false, icon = "Interface\\Icons\\Trade_Mining",                 color = {0.82, 0.72, 0.55} },
    { key = "prof_blacksmith",  label = "Blacksmithing (Demircilik)",def = false, icon = "Interface\\Icons\\Trade_BlackSmithing",          color = {1.0, 0.55, 0.25} },
    { key = "prof_herb",        label = "Herbalism / Alchemy",       def = false, icon = "Interface\\Icons\\Trade_Herbalism",              color = {0.35, 0.95, 0.45} },
    { key = "prof_craft",       label = "Eng / Tailor / LW / Ench",  def = false, icon = "Interface\\Icons\\Trade_Engineering",            color = {0.45, 0.80, 1.0} },
}

local FILTER_DEF_BY_KEY = {}
for i = 1, #MAP_FILTER_DEFS do
    FILTER_DEF_BY_KEY[MAP_FILTER_DEFS[i].key] = MAP_FILTER_DEFS[i]
end

local function GetMapFilters()
    if type(_G.QuestGoToZDB) ~= "table" then
        local tmp = {}
        for i = 1, #MAP_FILTER_DEFS do tmp[MAP_FILTER_DEFS[i].key] = MAP_FILTER_DEFS[i].def end
        return tmp
    end
    _G.QuestGoToZDB.mapFilters = _G.QuestGoToZDB.mapFilters or {}
    local mf = _G.QuestGoToZDB.mapFilters
    for i = 1, #MAP_FILTER_DEFS do
        local d = MAP_FILTER_DEFS[i]
        if mf[d.key] == nil then mf[d.key] = d.def end
    end
    return mf
end

-- Sehir ve bolge hizmet / meslek noktalari (bolge adiyla eslesir -> Forever/Classic/Retail tam uyumlu)
local ZONE_SERVICE_NODES = {
    ["stormwind city"] = {
        { cat = "service_ah",      x = 0.610, y = 0.710, title = "Muzayede Evi (Trade District)" },
        { cat = "service_ah",      x = 0.625, y = 0.355, title = "Muzayede Evi (Dwarven District)" },
        { cat = "service_bank",    x = 0.630, y = 0.735, title = "Stormwind Bankasi (Trade)" },
        { cat = "service_bank",    x = 0.640, y = 0.380, title = "Stormwind Bankasi (Dwarven)" },
        { cat = "service_flight",  x = 0.708, y = 0.726, title = "Gryphon Master (Ucus Noktasi)" },
        { cat = "service_inn",     x = 0.605, y = 0.750, title = "The Gilded Rose (Hanci)" },
        { cat = "service_repair",  x = 0.635, y = 0.370, title = "Tamirci / Demirci (Dwarven)" },
        { cat = "prof_mining",     x = 0.592, y = 0.378, title = "Mining Trainer & Ocak (Gelman Stonehand)" },
        { cat = "prof_blacksmith", x = 0.635, y = 0.372, title = "Blacksmithing Trainer & Ors (Therum Deepforge)" },
        { cat = "prof_herb",       x = 0.545, y = 0.840, title = "Herbalism & Alchemy (Mage Quarter)" },
        { cat = "prof_craft",      x = 0.615, y = 0.320, title = "Engineering Trainer (Dwarven District)" },
        { cat = "prof_craft",      x = 0.525, y = 0.765, title = "Tailoring & Enchanting (Mage Quarter)" },
        { cat = "service_trainer", x = 0.785, y = 0.695, title = "Warrior / Rogue / Hunter Egitmenleri (Old Town)" },
        { cat = "service_trainer", x = 0.505, y = 0.455, title = "Paladin / Priest Egitmenleri (Cathedral)" },
        { cat = "service_trainer", x = 0.495, y = 0.865, title = "Mage / Warlock Egitmenleri (Mage Quarter)" },
    },
    ["ironforge"] = {
        { cat = "service_ah",      x = 0.258, y = 0.715, title = "Ironforge Muzayede Evi" },
        { cat = "service_bank",    x = 0.355, y = 0.605, title = "Ironforge Bankasi" },
        { cat = "service_flight",  x = 0.556, y = 0.478, title = "Gryphon Master (Great Forge)" },
        { cat = "service_inn",     x = 0.185, y = 0.515, title = "Stonefire Tavern (Hanci)" },
        { cat = "prof_mining",     x = 0.505, y = 0.265, title = "Mining Trainer (Geofram Bouldertoe)" },
        { cat = "prof_blacksmith", x = 0.520, y = 0.420, title = "Blacksmithing Trainer (Great Forge)" },
        { cat = "prof_herb",       x = 0.675, y = 0.555, title = "Alchemy & Herbalism (Tinker Town)" },
        { cat = "prof_craft",      x = 0.685, y = 0.445, title = "Engineering Trainer (Tinker Town)" },
        { cat = "service_trainer", x = 0.690, y = 0.855, title = "Warrior / Hunter Egitmenleri (Military Ward)" },
    },
    ["darnassus"] = {
        { cat = "service_ah",      x = 0.565, y = 0.530, title = "Darnassus Muzayede Evi" },
        { cat = "service_bank",    x = 0.405, y = 0.435, title = "Darnassus Bankasi" },
        { cat = "service_inn",     x = 0.625, y = 0.325, title = "Hanci (Craftsmen's Terrace)" },
        { cat = "prof_herb",       x = 0.545, y = 0.390, title = "Herbalism & Alchemy" },
        { cat = "prof_craft",      x = 0.605, y = 0.365, title = "Tailoring / Leatherworking / Enchanting" },
    },
    ["orgrimmar"] = {
        { cat = "service_ah",      x = 0.538, y = 0.735, title = "Orgrimmar Muzayede Evi" },
        { cat = "service_bank",    x = 0.495, y = 0.695, title = "Orgrimmar Bankasi" },
        { cat = "service_flight",  x = 0.494, y = 0.592, title = "Wind Rider Master (Ucus Noktasi)" },
        { cat = "service_inn",     x = 0.540, y = 0.685, title = "Hanci (Valley of Strength)" },
        { cat = "prof_mining",     x = 0.730, y = 0.270, title = "Mining Trainer (Makaru)" },
        { cat = "prof_blacksmith", x = 0.805, y = 0.235, title = "Blacksmithing Trainer (Valley of Honor)" },
        { cat = "prof_herb",       x = 0.555, y = 0.395, title = "Herbalism & Alchemy (The Drag)" },
        { cat = "prof_craft",      x = 0.755, y = 0.250, title = "Engineering / Tailoring / LW" },
    },
    ["thunder bluff"] = {
        { cat = "service_ah",      x = 0.405, y = 0.515, title = "Thunder Bluff Muzayede Evi" },
        { cat = "service_bank",    x = 0.470, y = 0.585, title = "Thunder Bluff Bankasi" },
        { cat = "service_flight",  x = 0.470, y = 0.498, title = "Wind Rider Master" },
        { cat = "prof_mining",     x = 0.345, y = 0.575, title = "Mining Trainer" },
        { cat = "prof_blacksmith", x = 0.395, y = 0.555, title = "Blacksmithing Trainer" },
        { cat = "prof_herb",       x = 0.485, y = 0.385, title = "Herbalism & Alchemy" },
    },
    ["undercity"] = {
        { cat = "service_ah",      x = 0.645, y = 0.385, title = "Undercity Muzayede Evi" },
        { cat = "service_bank",    x = 0.660, y = 0.455, title = "Undercity Bankasi" },
        { cat = "service_flight",  x = 0.635, y = 0.485, title = "Bat Handler (Ucus Noktasi)" },
        { cat = "prof_mining",     x = 0.560, y = 0.375, title = "Mining Trainer" },
        { cat = "prof_blacksmith", x = 0.615, y = 0.295, title = "Blacksmithing Trainer" },
        { cat = "prof_herb",       x = 0.485, y = 0.695, title = "Herbalism & Alchemy (Apothecarium)" },
    },
    ["elwynn forest"] = {
        { cat = "service_inn",     x = 0.438, y = 0.658, title = "Lion's Pride Inn (Goldshire Hanci)" },
        { cat = "service_repair",  x = 0.417, y = 0.656, title = "Goldshire Demirci / Tamirci" },
        { cat = "prof_blacksmith", x = 0.417, y = 0.656, title = "Blacksmithing (Smith Argus)" },
        { cat = "prof_mining",     x = 0.385, y = 0.820, title = "Fargodeep Madeni (Mining)" },
        { cat = "service_trainer", x = 0.432, y = 0.658, title = "Goldshire Sinif Egitmenleri" },
    },
    ["westfall"] = {
        { cat = "service_flight",  x = 0.565, y = 0.526, title = "Sentinel Hill Ucus Noktasi" },
        { cat = "service_inn",     x = 0.528, y = 0.536, title = "Sentinel Hill Hanci" },
        { cat = "service_repair",  x = 0.554, y = 0.528, title = "Sentinel Hill Tamirci / Satici" },
        { cat = "prof_mining",     x = 0.415, y = 0.525, title = "Jangolode Madeni (Mining)" },
    },
    ["redridge mountains"] = {
        { cat = "service_flight",  x = 0.306, y = 0.594, title = "Lakeshire Ucus Noktasi" },
        { cat = "service_inn",     x = 0.270, y = 0.448, title = "Lakeshire Hanci" },
        { cat = "service_repair",  x = 0.298, y = 0.460, title = "Lakeshire Tamirci / Demirci" },
        { cat = "prof_blacksmith", x = 0.298, y = 0.460, title = "Lakeshire Ors & Demirci" },
    },
    ["duskwood"] = {
        { cat = "service_flight",  x = 0.775, y = 0.443, title = "Darkshire Ucus Noktasi" },
        { cat = "service_inn",     x = 0.738, y = 0.444, title = "Scarlet Raven Tavern (Hanci)" },
        { cat = "service_repair",  x = 0.742, y = 0.486, title = "Darkshire Tamirci / Demirci" },
        { cat = "prof_blacksmith", x = 0.742, y = 0.486, title = "Darkshire Ors & Demirci" },
    },
    ["dun morogh"] = {
        { cat = "service_inn",     x = 0.474, y = 0.525, title = "Thunderbrew Distillery (Kharanos)" },
        { cat = "service_repair",  x = 0.470, y = 0.520, title = "Kharanos Tamirci" },
        { cat = "prof_blacksmith", x = 0.470, y = 0.520, title = "Kharanos Blacksmithing" },
        { cat = "prof_mining",     x = 0.695, y = 0.555, title = "Gol'Bolar Quarry (Mining)" },
    },
    ["loch modan"] = {
        { cat = "service_flight",  x = 0.339, y = 0.509, title = "Thelsamar Ucus Noktasi" },
        { cat = "service_inn",     x = 0.355, y = 0.484, title = "Stoutlager Inn (Thelsamar)" },
        { cat = "service_repair",  x = 0.348, y = 0.488, title = "Thelsamar Tamirci" },
    },
    ["northern barrens"] = {
        { cat = "service_flight",  x = 0.515, y = 0.303, title = "Crossroads Ucus Noktasi" },
        { cat = "service_flight",  x = 0.631, y = 0.372, title = "Ratchet Ucus Noktasi" },
        { cat = "service_inn",     x = 0.520, y = 0.299, title = "Crossroads Hanci" },
        { cat = "service_bank",    x = 0.626, y = 0.375, title = "Ratchet Bankasi" },
        { cat = "service_repair",  x = 0.512, y = 0.306, title = "Crossroads Tamirci" },
    },
    ["tanaris"] = {
        { cat = "service_ah",      x = 0.518, y = 0.285, title = "Gadgetzan Muzayede Evi" },
        { cat = "service_bank",    x = 0.523, y = 0.288, title = "Gadgetzan Bankasi" },
        { cat = "service_flight",  x = 0.510, y = 0.293, title = "Gadgetzan Ucus Noktasi" },
        { cat = "service_inn",     x = 0.525, y = 0.279, title = "Gadgetzan Hanci" },
    },
}

local function CollectServicePinsForMap(mapID, filters)
    local out = {}
    local mapName = ns:GetMapName(mapID)
    local lowName = (ns:IsSafeString(mapName) and string.lower(mapName)) or ""

    local zoneList = ZONE_SERVICE_NODES[lowName]
    if not zoneList and lowName ~= "" then
        for k, v in pairs(ZONE_SERVICE_NODES) do
            if lowName:find(k, 1, true) then
                zoneList = v
                break
            end
        end
    end

    local seenSvc = {}
    if zoneList then
        for i = 1, #zoneList do
            local n = zoneList[i]
            if filters[n.cat] then
                local def = FILTER_DEF_BY_KEY[n.cat]
                local sk = n.cat .. ":" .. math.floor(n.x * 50) .. ":" .. math.floor(n.y * 50)
                if not seenSvc[sk] then
                    seenSvc[sk] = true
                    table.insert(out, {
                        questID = -10000 - i,
                        mapID = mapID,
                        x = n.x,
                        y = n.y,
                        pinType = "service",
                        serviceCat = n.cat,
                        serviceLabel = def and def.label or n.cat,
                        serviceIcon = def and def.icon or "Interface\\Icons\\INV_Misc_Map_01",
                        serviceColor = def and def.color or { 1, 0.85, 0.25 },
                        title = n.title,
                    })
                end
            end
        end
    end

    -- Dinamik Ucus Noktasi taramasi (her haritada otomatik calisir)
    if filters.service_flight then
        local okTaxi, nodes = ns:TrySafeC("C_TaxiMap", "GetAllTaxiNodes", mapID)
        if okTaxi and type(nodes) == "table" then
            local def = FILTER_DEF_BY_KEY.service_flight
            for i = 1, #nodes do
                local tn = nodes[i]
                if type(tn) == "table" and tn.position and type(tn.position.GetXY) == "function" then
                    local okXY, tx, ty = pcall(tn.position.GetXY, tn.position)
                    if okXY and ns:IsSafeNumber(tx) and ns:IsSafeNumber(ty) and (tx > 0 or ty > 0) then
                        local sk = "service_flight:" .. math.floor(tx * 50) .. ":" .. math.floor(ty * 50)
                        if not seenSvc[sk] then
                            seenSvc[sk] = true
                            table.insert(out, {
                                questID = -20000 - i,
                                mapID = mapID,
                                x = tx,
                                y = ty,
                                pinType = "service",
                                serviceCat = "service_flight",
                                serviceLabel = def.label,
                                serviceIcon = def.icon,
                                serviceColor = def.color,
                                title = (ns:IsSafeString(tn.name) and tn.name ~= "") and ("Ucus: " .. tn.name) or "Ucus Noktasi",
                            })
                        end
                    end
                end
            end
        end
    end

    return out
end

-- M Haritasi sol ustunde acilir/kapanir Filtre Ikonu ve Menusu
local wmFilterBtn = nil
local wmFilterMenu = nil
local wmFilterChecks = {}

local function RefreshFilterMenuChecks()
    local mf = GetMapFilters()
    for i = 1, #wmFilterChecks do
        local cb = wmFilterChecks[i]
        if cb and cb._filterKey then
            cb:SetChecked(mf[cb._filterKey] == true)
        end
    end
end

local function EnsureWorldMapFilterUI()
    if not WorldMapFrame or ns:IsInCombat() then return end

    if not wmFilterBtn then
        local btn = CreateFrame("Button", "QuestGoToZWorldMapFilterBtn", WorldMapFrame, "BackdropTemplate")
        btn:SetSize(28, 28)
        btn:SetPoint("TOPLEFT", WorldMapFrame, "TOPLEFT", 14, -36)
        btn:SetFrameStrata("DIALOG")
        btn:SetFrameLevel(500)
        btn:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
            insets = { left = 1, right = 1, top = 1, bottom = 1 },
        })
        btn:SetBackdropColor(0.05, 0.08, 0.14, 0.94)
        btn:SetBackdropBorderColor(1.0, 0.84, 0.28, 0.92)

        local ic = btn:CreateTexture(nil, "ARTWORK")
        ic:SetPoint("TOPLEFT", 3, -3)
        ic:SetPoint("BOTTOMRIGHT", -3, 3)
        ic:SetTexture("Interface\\Icons\\INV_Misc_Map_01")
        ic:SetTexCoord(0.08, 0.92, 0.08, 0.92)

        local hl = btn:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 1, 1, 0.22)

        btn:SetScript("OnEnter", function(selfB)
            if GameTooltip then
                GameTooltip:SetOwner(selfB, "ANCHOR_RIGHT")
                GameTooltip:SetText("QuestGoToZ Harita Filtreleri", 1.0, 0.86, 0.28)
                GameTooltip:AddLine("Gorevler, AH, Banka, Mining, Blacksmithing vb.", 0.82, 0.88, 0.96)
                GameTooltip:AddLine("Acip kapatmak icin tikla", 0.35, 1.0, 0.55)
                GameTooltip:Show()
            end
        end)
        btn:SetScript("OnLeave", function()
            if GameTooltip then GameTooltip:Hide() end
        end)

        -- Acilir Filtre Menusu
        local menu = CreateFrame("Frame", "QuestGoToZWorldMapFilterMenu", WorldMapFrame, "BackdropTemplate")
        menu:SetSize(236, 36 + #MAP_FILTER_DEFS * 22 + 34)
        menu:SetPoint("TOPLEFT", btn, "BOTTOMLEFT", 0, -4)
        menu:SetFrameStrata("DIALOG")
        menu:SetFrameLevel((btn:GetFrameLevel() or 40) + 10)
        menu:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
            insets = { left = 1, right = 1, top = 1, bottom = 1 },
        })
        menu:SetBackdropColor(0.04, 0.06, 0.11, 0.96)
        menu:SetBackdropBorderColor(0.45, 0.78, 1.0, 0.75)

        local mTitle = menu:CreateFontString(nil, "OVERLAY")
        mTitle:SetFont("Fonts\\ARIALN.TTF", 12, "")
        mTitle:SetShadowOffset(1, -1)
        mTitle:SetShadowColor(0, 0, 0, 1)
        mTitle:SetTextColor(1.0, 0.86, 0.32)
        mTitle:SetPoint("TOPLEFT", menu, "TOPLEFT", 10, -9)
        mTitle:SetText("Harita Gosterim Filtreleri")

        for i = 1, #MAP_FILTER_DEFS do
            local def = MAP_FILTER_DEFS[i]
            local yOff = -(30 + (i - 1) * 22)

            local cb = CreateFrame("CheckButton", nil, menu, "UICheckButtonTemplate")
            cb:SetSize(20, 20)
            cb:SetPoint("TOPLEFT", menu, "TOPLEFT", 8, yOff)
            cb._filterKey = def.key

            local icTex = menu:CreateTexture(nil, "ARTWORK")
            icTex:SetSize(14, 14)
            icTex:SetPoint("LEFT", cb, "RIGHT", 2, 0)
            icTex:SetTexture(def.icon)
            if def.icon:find("Interface\\Icons\\", 1, true) then
                icTex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            end

            local lbl = menu:CreateFontString(nil, "OVERLAY")
            lbl:SetFont("Fonts\\ARIALN.TTF", 11, "")
            lbl:SetShadowOffset(1, -1)
            lbl:SetShadowColor(0, 0, 0, 1)
            lbl:SetTextColor(0.92, 0.94, 0.98)
            lbl:SetPoint("LEFT", icTex, "RIGHT", 6, 0)
            lbl:SetText(def.label)

            cb:SetScript("OnClick", function(selfCB)
                local mf = GetMapFilters()
                mf[def.key] = selfCB:GetChecked() and true or false
                if ns.db and mf[def.key] then ns.db.showWorldMapPins = true end
                Waypoint:RefreshWorldMapCompletedCircles()
            end)
            wmFilterChecks[i] = cb
        end

        local function MakeQuickBtn(w, text, xOff, onClick)
            local qb = CreateFrame("Button", nil, menu, "BackdropTemplate")
            qb:SetSize(w, 20)
            qb:SetPoint("BOTTOMLEFT", menu, "BOTTOMLEFT", xOff, 8)
            qb:SetBackdrop({
                bgFile = "Interface\\Buttons\\WHITE8X8",
                edgeFile = "Interface\\Buttons\\WHITE8X8",
                edgeSize = 1,
                insets = { left = 1, right = 1, top = 1, bottom = 1 },
            })
            qb:SetBackdropColor(0.10, 0.16, 0.26, 0.90)
            qb:SetBackdropBorderColor(1, 1, 1, 0.22)
            local qt = qb:CreateFontString(nil, "OVERLAY")
            qt:SetFont("Fonts\\ARIALN.TTF", 10, "")
            qt:SetPoint("CENTER", 0, 0)
            qt:SetTextColor(0.95, 0.97, 1.0)
            qt:SetText(text)
            qb:SetScript("OnClick", onClick)
            return qb
        end

        MakeQuickBtn(68, "Hepsi Ac", 8, function()
            local mf = GetMapFilters()
            for i = 1, #MAP_FILTER_DEFS do mf[MAP_FILTER_DEFS[i].key] = true end
            if ns.db then ns.db.showWorldMapPins = true end
            RefreshFilterMenuChecks()
            Waypoint:RefreshWorldMapCompletedCircles()
        end)
        MakeQuickBtn(78, "Sadece Gorev", 80, function()
            local mf = GetMapFilters()
            for i = 1, #MAP_FILTER_DEFS do
                local k = MAP_FILTER_DEFS[i].key
                mf[k] = (k:sub(1, 7) == "quests_")
            end
            if ns.db then ns.db.showWorldMapPins = true end
            RefreshFilterMenuChecks()
            Waypoint:RefreshWorldMapCompletedCircles()
        end)
        MakeQuickBtn(66, "Kapat", 162, function()
            local mf = GetMapFilters()
            for i = 1, #MAP_FILTER_DEFS do mf[MAP_FILTER_DEFS[i].key] = false end
            RefreshFilterMenuChecks()
            Waypoint:RefreshWorldMapCompletedCircles()
        end)

        menu:Hide()
        wmFilterMenu = menu

        btn:SetScript("OnClick", function()
            if ns:IsInCombat() then return end
            if wmFilterMenu:IsShown() then
                wmFilterMenu:Hide()
            else
                RefreshFilterMenuChecks()
                wmFilterMenu:Show()
            end
        end)

        wmFilterBtn = btn
    end

    wmFilterBtn:Show()
end

function Waypoint:RefreshWorldMapCompletedCircles()
    if ns:IsInCombat() then
        ns:RunOutOfCombat("refresh_worldmap_pins", function()
            Waypoint:RefreshWorldMapCompletedCircles()
        end)
        return
    end
    if not WorldMapFrame or not WorldMapFrame:IsShown() then
        if wmFilterMenu then wmFilterMenu:Hide() end
        return
    end
    EnsureWorldMapFilterUI()

    local db = ns.db or ns.DEFAULTS
    if db.enableQuestModule == false then
        for i = 1, #worldMapPins do
            worldMapPins[i]:Hide()
        end
        return
    end
    if type(WorldMapFrame.GetCanvas) ~= "function" or type(WorldMapFrame.GetMapID) ~= "function" then
        return
    end

    local canvas = WorldMapFrame:GetCanvas()
    local mapID = WorldMapFrame:GetMapID()
    if not canvas or not ns:IsSafeNumber(mapID) then
        return
    end

    if not worldMapOverlay then
        worldMapOverlay = CreateFrame("Frame", "QuestGoToZWorldMapOverlay", canvas)
        worldMapOverlay:SetAllPoints(canvas)
        pcall(worldMapOverlay.SetFrameLevel, worldMapOverlay, math.max((canvas:GetFrameLevel() or 1) + 2200, 2200))
        worldMapOverlay:EnableMouse(false)
        worldMapOverlay:Show()
    elseif worldMapOverlay:GetParent() ~= canvas then
        worldMapOverlay:SetParent(canvas)
        worldMapOverlay:SetAllPoints(canvas)
        pcall(worldMapOverlay.SetFrameLevel, worldMapOverlay, math.max((canvas:GetFrameLevel() or 1) + 2200, 2200))
        worldMapOverlay:Show()
    end

    local cw = canvas:GetWidth() or 0
    local ch = canvas:GetHeight() or 0
    if cw <= 0 or ch <= 0 then
        return
    end

    local filters = GetMapFilters()
    local rawQuestPts = self:CollectMapQuestPoints(mapID)
    local points = {}
    for i = 1, #rawQuestPts do
        local pt = rawQuestPts[i]
        if (pt.pinType == "active" and filters.quests_active)
            or (pt.pinType == "completed" and filters.quests_completed)
            or (pt.pinType == "available" and filters.quests_available)
            or (pt.pinType == "locked" and filters.quests_locked) then
            table.insert(points, pt)
        end
    end

    local svcPts = CollectServicePinsForMap(mapID, filters)
    for i = 1, #svcPts do
        table.insert(points, svcPts[i])
    end

    for i = 1, #points do
        local pt = points[i]
        local pin = GetOrCreateWorldMapPin(i)
        pin.pinData = pt
        pin:ClearAllPoints()
        pin:SetPoint("CENTER", canvas, "TOPLEFT", pt.x * cw, -pt.y * ch)
        local isSelected = (ns.activeQuestID == pt.questID)

        if pt.pinType == "service" then
            pin:SetSize(18, 18)
            pin.fill:Hide()
            if isSelected then
                pin.ring:SetSize(22, 22)
                pin.ring:SetVertexColor(0.25, 1.0, 0.45, 0.75)
                pin.ring:Show()
            else
                pin.ring:Hide()
            end
            pin.ring2:Hide()
            pin.icon:SetSize(16, 16)
            pin.icon:SetTexture(pt.serviceIcon)
            pin.icon:SetVertexColor(1, 1, 1, 1)
            if pt.serviceIcon and pt.serviceIcon:find("Interface\\Icons\\", 1, true) then
                pin.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            else
                pin.icon:SetTexCoord(0, 1, 0, 1)
            end
            pin.icon:Show()
        elseif pt.pinType == "completed" then
            -- Sade, arkasiz altin teslim (?) ikonu
            pin:SetSize(18, 18)
            pin.fill:Hide()
            if isSelected then
                pin.ring:SetSize(22, 22)
                pin.ring:SetVertexColor(0.20, 1.0, 0.45, 0.80)
                pin.ring:Show()
            else
                pin.ring:Hide()
            end
            pin.ring2:Hide()
            pin.icon:SetSize(16, 16)
            pin.icon:SetTexture("Interface\\GossipFrame\\ActiveQuestIcon")
            pin.icon:SetTexCoord(0, 1, 0, 1)
            pin.icon:SetVertexColor(1, 1, 1, 1)
            pin.icon:Show()
        elseif pt.pinType == "available" then
            -- Sade, arkasiz altin alinabilir (!) ikonu
            pin:SetSize(18, 18)
            pin.fill:Hide()
            if isSelected then
                pin.ring:SetSize(22, 22)
                pin.ring:SetVertexColor(0.30, 0.90, 1.0, 0.80)
                pin.ring:Show()
            else
                pin.ring:Hide()
            end
            pin.ring2:Hide()
            pin.icon:SetSize(16, 16)
            pin.icon:SetTexture("Interface\\GossipFrame\\AvailableQuestIcon")
            pin.icon:SetTexCoord(0, 1, 0, 1)
            pin.icon:SetVertexColor(1, 1, 1, 1)
            pin.icon:Show()
        elseif pt.pinType == "locked" then
            -- Henuz acik olmayan / on kosullu zincir gorevi (parlak turkuaz/mavi !)
            pin:SetSize(19, 19)
            pin.fill:Hide()
            pin.ring:SetSize(isSelected and 24 or 20, isSelected and 24 or 20)
            pin.ring:SetVertexColor(0.15, 0.88, 1.0, isSelected and 0.95 or 0.65)
            pin.ring:Show()
            pin.ring2:Hide()
            pin.icon:SetSize(17, 17)
            pin.icon:SetTexture("Interface\\GossipFrame\\AvailableQuestIcon")
            pin.icon:SetTexCoord(0, 1, 0, 1)
            pin.icon:SetVertexColor(0.30, 0.94, 1.0, 1.0)
            pin.icon:Show()
        else
            -- Tamamen saydam, arkasiz ve bordersiz (mob rozetiyle ayni el/kilic)
            pin:SetSize(15, 15)
            pin.fill:Hide()
            pin.ring:Hide()
            pin.ring2:Hide()
            pin.icon:SetSize(14, 14)
            pin.icon:SetTexCoord(0, 1, 0, 1)
            if isSelected then
                pin.icon:SetVertexColor(0.45, 1.0, 0.55, 1.0)
            else
                pin.icon:SetVertexColor(1.0, 1.0, 1.0, 1.0)
            end
            if pt.kind == "loot" or pt.kind == "object" then
                pin.icon:SetTexture("Interface\\Cursor\\Pickup")
            else
                pin.icon:SetTexture("Interface\\Cursor\\Attack")
            end
            pin.icon:Show()
        end

        pin:Show()
    end

    for i = #points + 1, #worldMapPins do
        worldMapPins[i].pinData = nil
        worldMapPins[i]:Hide()
    end
end

local function InstallWorldMapHooks()
    if worldMapHooked or not WorldMapFrame then
        return
    end
    worldMapHooked = true

    WorldMapFrame:HookScript("OnShow", function()
        Waypoint:RefreshWorldMapCompletedCircles()
        ns:TrySafeC("C_Timer", "After", 0.08, function()
            Waypoint:RefreshWorldMapCompletedCircles()
        end)
    end)
    WorldMapFrame:HookScript("OnHide", function()
        if wmFilterMenu then wmFilterMenu:Hide() end
    end)

    if type(WorldMapFrame.SetMapID) == "function" then
        hooksecurefunc(WorldMapFrame, "SetMapID", function()
            Waypoint:RefreshWorldMapCompletedCircles()
            ns:TrySafeC("C_Timer", "After", 0.08, function()
                Waypoint:RefreshWorldMapCompletedCircles()
            end)
        end)
    end
    if type(WorldMapFrame.OnMapChanged) == "function" then
        hooksecurefunc(WorldMapFrame, "OnMapChanged", function()
            Waypoint:RefreshWorldMapCompletedCircles()
            ns:TrySafeC("C_Timer", "After", 0.08, function()
                Waypoint:RefreshWorldMapCompletedCircles()
            end)
        end)
    end
end

-- Gorev modulu acikken Blizzard'in kendi sagdaki ObjectiveTrackerFrame / QuestWatchFrame'ini gizle (combat-safe)
local blizzTrackerHooked = false

function Waypoint:SyncBlizzardObjectiveTrackerVisibility()
    ns:RunOutOfCombat("sync_blizz_tracker", function()
        local db = ns.db or ns.DEFAULTS
        local hideBlizz = (db.enableQuestModule ~= false) and (db.showQuestList ~= false)

        local frames = { _G.ObjectiveTrackerFrame, _G.QuestWatchFrame }
        for i = 1, #frames do
            local f = frames[i]
            if type(f) == "table" then
                if hideBlizz then
                    if type(f.SetAlpha) == "function" then pcall(f.SetAlpha, f, 0) end
                    if type(f.Hide) == "function" and f:IsShown() then pcall(f.Hide, f) end
                else
                    if type(f.SetAlpha) == "function" then pcall(f.SetAlpha, f, 1) end
                    if type(f.Show) == "function" and not f:IsShown() then pcall(f.Show, f) end
                end
            end
        end
    end)
end

local function HookBlizzardTrackerHide()
    if blizzTrackerHooked then return end
    blizzTrackerHooked = true
    local frames = { _G.ObjectiveTrackerFrame, _G.QuestWatchFrame }
    for i = 1, #frames do
        local f = frames[i]
        if type(f) == "table" and type(f.Show) == "function" and type(_G.hooksecurefunc) == "function" then
            hooksecurefunc(f, "Show", function(selfF)
                local db = ns.db or ns.DEFAULTS
                if (db.enableQuestModule ~= false) and (db.showQuestList ~= false) then
                    if type(selfF.SetAlpha) == "function" then pcall(selfF.SetAlpha, selfF, 0) end
                    if not ns:IsInCombat() and type(selfF.Hide) == "function" then
                        pcall(selfF.Hide, selfF)
                    end
                end
            end)
        end
    end
end

ns:RegisterCallback("PLAYER_LOGIN", function()
    InstallWorldMapHooks()
    HookBlizzardTrackerHide()
    Waypoint:SyncBlizzardObjectiveTrackerVisibility()
end)

ns:RegisterCallback("COMBAT_ENDED", function()
    Waypoint:SyncBlizzardObjectiveTrackerVisibility()
end)

ns:RegisterCallback("QUEST_LOG_UPDATE", function()
    CheckActiveQuestUpdate()
    Waypoint:RequestTrackerRefresh()
    Waypoint:RefreshWorldMapCompletedCircles()
end)

ns:RegisterCallback("QUEST_WATCH_LIST_CHANGED", function()
    Waypoint:RequestTrackerRefresh()
end)

ns:RegisterCallback("ZONE_CHANGED_NEW_AREA", function()
    -- Baska haritaya gecildiginde aktif gorevin yeni haritadaki cikis/hedef noktasini guncelle
    if ns.activeQuestID and ns.activeTarget and not ns.activeTarget.isTrainer and not ns.activeTarget.isCorpse and not ns.activeTarget.isAvailable then
        ns:SetQuestWaypoint(ns.activeQuestID, true)
    else
        CheckActiveQuestUpdate()
    end
    Waypoint:RequestTrackerRefresh()
    Waypoint:RefreshWorldMapCompletedCircles()
end)

ns:RegisterCallback("QUEST_ACCEPTED", function(questID)
    Waypoint:RequestTrackerRefresh()
    -- Gorev kabulunde sonraki en yakin gorevi otomatik sec (ayarla acilip kapanabilir)
    if ns.db and ns.db.autoSelectNearest then
        ns:TrySafeC("C_Timer", "After", 0.4, function()
            ns:SelectNearestQuest(nil)
        end)
    end
end)

ns:RegisterCallback("QUEST_TURNED_IN", function(questID)
    if ns.activeQuestID == questID then
        ns:ClearQuestWaypoint(true)
    end
    lastKnownComplete[questID] = nil
    Waypoint:RequestTrackerRefresh()
    Waypoint:RefreshWorldMapCompletedCircles()
    -- Gorev tesliminde sonraki en yakin gorevi otomatik sec
    if ns.db and ns.db.autoSelectNearest then
        ns:TrySafeC("C_Timer", "After", 0.4, function()
            ns:SelectNearestQuest(questID)
        end)
    end
end)

ns:RegisterCallback("QUEST_REMOVED", function(questID)
    if ns.activeQuestID == questID then
        ns:ClearQuestWaypoint(true)
    end
    lastKnownComplete[questID] = nil
    Waypoint:RequestTrackerRefresh()
    Waypoint:RefreshWorldMapCompletedCircles()
end)

ns:RegisterCallback("CONFIG_CHANGED", function()
    Waypoint:RequestTrackerRefresh()
    Waypoint:RefreshWorldMapCompletedCircles()
    Waypoint:SyncBlizzardObjectiveTrackerVisibility()
end)
