local _, ns = ...

local Nearby = {}
ns.Nearby = Nearby

local MAX_VISIBLE_HEIGHT = 295
local ROW_HEIGHT = 23
local GROUP_HEADER_HEIGHT = 21
local HEADER_HEIGHT = 25
local STATUS_BAR_HEIGHT = 42
local SEARCH_BAR_HEIGHT = 20
local FRAME_WIDTH = 276
local CONTENT_WIDTH = FRAME_WIDTH - 16

local nearbyFrame = nil
local statusBarFrame = nil
local searchEditBox = nil
local searchFilterText = ""
local profSlots = {}
local scrollFrame = nil
local scrollChild = nil
local slotPool = {}
local scanTicker = nil
local notifiedQuests = {}
local lastRequestedQuestLineMap = nil

-- XP/saat ve tahmini level suresi takibi
local xpSessionStart = nil
local xpSessionGained = 0
local lastObservedXP = nil
local lastObservedMaxXP = nil

local function RecordXPProgress(curXp, maxXp)
    if not ns:IsSafeNumber(curXp) or not ns:IsSafeNumber(maxXp) or maxXp <= 0 then
        return
    end
    local now = (type(GetTime) == "function") and GetTime() or 0
    if not xpSessionStart then
        xpSessionStart = now
        lastObservedXP = curXp
        lastObservedMaxXP = maxXp
        return
    end
    if lastObservedXP then
        if curXp > lastObservedXP then
            xpSessionGained = xpSessionGained + (curXp - lastObservedXP)
        elseif curXp < lastObservedXP and lastObservedMaxXP and lastObservedMaxXP > 0 then
            -- Seviye atlandi
            xpSessionGained = xpSessionGained + math.max(0, lastObservedMaxXP - lastObservedXP) + curXp
        end
    end
    lastObservedXP = curXp
    lastObservedMaxXP = maxXp
end

local function GetXPRateAndETA(curXp, maxXp)
    if not xpSessionStart or xpSessionGained <= 0 or not ns:IsSafeNumber(curXp) or not ns:IsSafeNumber(maxXp) or maxXp <= 0 then
        return nil, nil
    end
    local now = (type(GetTime) == "function") and GetTime() or 0
    local elapsedSec = now - xpSessionStart
    if elapsedSec < 15 then
        return nil, nil
    end
    local xpPerHour = (xpSessionGained / elapsedSec) * 3600
    if xpPerHour <= 0 then
        return nil, nil
    end
    local remXp = math.max(0, maxXp - curXp)
    local etaMin = (remXp / xpPerHour) * 60
    return xpPerHour, etaMin
end

-- Katlanabilir grup durumlari (anahtar -> boolean)
local collapsedGroups = {}

local function SaveNearbyPosition(frame)
    if not ns.db or not frame then
        return
    end
    local point, _, relativePoint, x, y = frame:GetPoint(1)
    if point then
        ns.db.nearbyPos = {
            point = point,
            relativePoint = relativePoint or point,
            x = math.floor((x or 0) + 0.5),
            y = math.floor((y or 0) + 0.5),
        }
    end
end

function Nearby:ApplyPosition()
    if not nearbyFrame or ns:IsInCombat() then
        return
    end
    local pos = (ns.db and ns.db.nearbyPos) or ns.DEFAULTS.nearbyPos
    local sz = (ns.db and ns.db.nearbySize) or ns.DEFAULTS.nearbySize
    nearbyFrame:ClearAllPoints()
    nearbyFrame:SetPoint(pos.point, UIParent, pos.relativePoint, pos.x, pos.y)
    local isCollapsed = ns.db and ns.db.panelCollapsed
    if isCollapsed then
        nearbyFrame:SetSize(sz.width or FRAME_WIDTH, HEADER_HEIGHT + 4)
    else
        nearbyFrame:SetSize(sz.width or FRAME_WIDTH, sz.height or 360)
    end
    self:ApplyAppearance()
    self:SyncContentWidth()
end

local nearbyHovered = false

local function ApplyNearbyBackdropAlpha()
    if not nearbyFrame then
        return
    end
    -- Oyun ici saydam HUD: normalde tamamen saydam (form gibi durmaz),
    -- yalnizca fare uzerindeyken cok hafif cam golge gorunur
    if nearbyHovered then
        nearbyFrame:SetBackdropColor(0.03, 0.05, 0.09, 0.24)
        nearbyFrame:SetBackdropBorderColor(1.0, 1.0, 1.0, 0.12)
    else
        nearbyFrame:SetBackdropColor(0.0, 0.0, 0.0, 0.0)
        nearbyFrame:SetBackdropBorderColor(0.0, 0.0, 0.0, 0.0)
    end
end

function Nearby:ApplyAppearance()
    if not nearbyFrame then
        return
    end
    local db = ns.db or ns.DEFAULTS

    ApplyNearbyBackdropAlpha()

    if statusBarFrame and statusBarFrame.barBg then
        statusBarFrame.barBg:SetColorTexture(0.0, 0.0, 0.0, 0.0)
    end
    if nearbyFrame.searchBg then
        nearbyFrame.searchBg:SetColorTexture(0.0, 0.0, 0.0, 0.14)
    end

    local isCollapsed = db.panelCollapsed and true or false
    if nearbyFrame.collapseTxt then
        nearbyFrame.collapseTxt:SetText(isCollapsed and "+" or "-")
    end

    if not ns:IsInCombat() then
        if db.enableQuestModule == false or db.showQuestList == false then
            nearbyFrame:Hide()
            return
        end
        if statusBarFrame then
            if isCollapsed then statusBarFrame:Hide() else statusBarFrame:Show() end
        end
        if nearbyFrame.searchHolder then
            if isCollapsed then nearbyFrame.searchHolder:Hide() else nearbyFrame.searchHolder:Show() end
        end
        if scrollFrame then
            if isCollapsed then scrollFrame:Hide() else scrollFrame:Show() end
        end
        if nearbyFrame.resizeBtn then
            if isCollapsed or db.locked then nearbyFrame.resizeBtn:Hide() else nearbyFrame.resizeBtn:Show() end
        end
        local sz = db.nearbySize or ns.DEFAULTS.nearbySize
        if isCollapsed then
            nearbyFrame:SetHeight(HEADER_HEIGHT + 4)
        else
            nearbyFrame:SetHeight(sz.height or 360)
        end
    end
end

function Nearby:ToggleCollapse()
    if ns:IsInCombat() or not ns.db then
        return
    end
    ns.db.panelCollapsed = not ns.db.panelCollapsed
    self:ApplyAppearance()
    if not ns.db.panelCollapsed then
        self:ScanOnce()
    end
end

function Nearby:ToggleVisibility()
    if ns:IsInCombat() or not ns.db then
        return
    end
    ns.db.showQuestList = not ns.db.showQuestList
    self:ApplyAppearance()
    if ns.db.showQuestList then
        self:ScanOnce()
    end
    ns:FireCallback("CONFIG_CHANGED")
end

function Nearby:SyncContentWidth()
    if not nearbyFrame then
        return
    end
    local w = math.max(180, (nearbyFrame:GetWidth() or FRAME_WIDTH) - 16)
    CONTENT_WIDTH = w
    if scrollChild then
        scrollChild:SetWidth(w)
    end
    for i = 1, #slotPool do
        slotPool[i]:SetWidth(w)
    end
    self:UpdateStatusBar()
end

function Nearby:UpdateLockState()
    if not nearbyFrame or ns:IsInCombat() then
        return
    end
    local locked = ns.db and ns.db.locked
    nearbyFrame:EnableMouse(not locked)
    nearbyFrame:SetMovable(not locked)
    if nearbyFrame.resizeBtn then
        if locked then
            nearbyFrame.resizeBtn:Hide()
        else
            nearbyFrame.resizeBtn:Show()
        end
    end
end

-- Tek seferlik kisa ses + vurgu animasyonu (sessiz mod destekli)
local function TriggerFirstApproachAlert(row)
    local db = ns.db or ns.DEFAULTS
    if db.soundEnabled then
        local soundID = (type(_G.SOUNDKIT) == "table" and (_G.SOUNDKIT.MAP_PING or _G.SOUNDKIT.IG_QUEST_LIST_OPEN)) or 3175
        ns:PlayAddonSound(soundID)
    end
    if row and row.pulseAnim then
        row.pulseAnim:Stop()
        row.pulseAnim:Play()
    end
end

-- Gorevin parti uyelerinden kimlerle paylasilabilecegini hesaplar
local function GetShareablePartyInfo(questID)
    if not ns:IsSafeNumber(questID) or questID <= 0 then
        return nil
    end
    local okGrp, inGroup = ns:SafeGlobal("IsInGroup")
    if not (okGrp and inGroup) then
        return nil
    end

    local okPush, isPushable = ns:TrySafeC("C_QuestLog", "IsPushableQuest", questID)
    if not okPush then
        local okIdx, logIdx = ns:TrySafeC("C_QuestLog", "GetLogIndexForQuestID", questID)
        if okIdx and ns:IsSafeNumber(logIdx) then
            local okP2, p2 = ns:SafeGlobal("GetQuestLogPushable", logIdx)
            if okP2 then isPushable = p2 end
        end
    end

    if isPushable == false then
        return { pushable = false, canShare = {}, alreadyOn = {} }
    end

    local canShare = {}
    local alreadyOn = {}
    for i = 1, 4 do
        local unit = "party" .. i
        local okEx, exists = ns:SafeGlobal("UnitExists", unit)
        if okEx and exists then
            local okN, name = ns:SafeGlobal("UnitName", unit)
            local okConn, connected = ns:SafeGlobal("UnitIsConnected", unit)
            local safeName = (okN and ns:IsSafeString(name)) and name or unit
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

            if onQuest then
                table.insert(alreadyOn, safeName)
            elseif okConn and connected then
                table.insert(canShare, safeName)
            end
        end
    end

    return {
        pushable = true,
        canShare = canShare,
        alreadyOn = alreadyOn,
    }
end

-- Dunya Haritasini (M) dogrudan gorevin haritasinda acip konumunu pingler
local function OpenQuestOnWorldMap(questID, fallbackLoc)
    if ns:IsInCombat() then
        ns:Print("Savas sirasinda harita acilamaz.")
        return
    end
    local loc = (ns:IsSafeNumber(questID) and questID > 0 and ns:GetQuestLocation(questID)) or fallbackLoc
    if not loc or not ns:IsSafeNumber(loc.mapID) then
        ns:Print("Bu gorev icin harita konumu bulunamadi.")
        return
    end

    if type(_G.OpenWorldMap) == "function" then
        pcall(_G.OpenWorldMap, loc.mapID)
    elseif _G.WorldMapFrame then
        if not _G.WorldMapFrame:IsShown() and type(_G.ToggleWorldMap) == "function" then
            pcall(_G.ToggleWorldMap)
        end
        if type(_G.WorldMapFrame.SetMapID) == "function" then
            pcall(_G.WorldMapFrame.SetMapID, _G.WorldMapFrame, loc.mapID)
        end
    end

    if type(ns.PingQuestNPC) == "function" then
        ns:PingQuestNPC(loc, loc.isComplete and "turnin" or (loc.isAvailable and "available" or "quest"))
    end
end

local function ShowQuestTooltip(anchor, row)
    if not GameTooltip or not row or not row.questID then
        return
    end
    GameTooltip:SetOwner(anchor, "ANCHOR_LEFT")
    GameTooltip:SetText(row.questTitle or ("Gorev #" .. tostring(row.questID)), 1, 0.85, 0.2)

    if row.zoneName and row.zoneName ~= "" then
        GameTooltip:AddLine("Bolge: " .. row.zoneName, 0.75, 0.85, 1.0)
    end

    if row.groupType == "trainer" then
        GameTooltip:AddLine("Durum: Sinifina en yakin egitmen", 0.90, 0.55, 1.0)
    elseif row.groupType == "service" then
        GameTooltip:AddLine("Durum: En yakin hizmet noktasi", 0.55, 0.85, 1.0)
    elseif row.groupType == "completed" then
        GameTooltip:AddLine("Durum: Tamamlandi (Teslim NPC'sine git)", 0.3, 1.0, 0.4)
    elseif row.groupType == "available" then
        GameTooltip:AddLine("Durum: Alinmamis (Gorev veren NPC)", 0.25, 0.85, 1.0)
    else
        GameTooltip:AddLine("Durum: Yapilmakta olan gorev", 1.0, 0.85, 0.25)
    end

    if row.groupType ~= "trainer" and row.groupType ~= "service" then
        if row.isMain then
            GameTooltip:AddLine("Tur: Ana Gorev (Hikaye)", 1.0, 0.62, 0.14)
        else
            GameTooltip:AddLine("Tur: Yan Gorev", 0.78, 0.82, 0.90)
        end
    end

    if row.fallbackLoc and ns:IsSafeNumber(row.fallbackLoc.x) and ns:IsSafeNumber(row.fallbackLoc.y)
        and (row.fallbackLoc.x > 0 or row.fallbackLoc.y > 0) then
        GameTooltip:AddLine(string.format("Konum: %.1f, %.1f", row.fallbackLoc.x * 100, row.fallbackLoc.y * 100), 0.75, 0.85, 1.0)
    end

    if row.groupType == "active" then
        local okObj, objectives = ns:TrySafeC("C_QuestLog", "GetQuestObjectives", row.questID)
        if okObj and type(objectives) == "table" and #objectives > 0 then
            GameTooltip:AddLine(" ")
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

    -- Parti uyelerinin detayli gorev durumu + kimlerle paylasilabilir bilgisi
    if ns.PartySync and row.questID and row.questID > 0 then
        ns.PartySync:RequestQuestStatus(row.questID)
        local pRows = ns.PartySync:GetDetailedPartyStatus(row.questID)
        if pRows and #pRows > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(string.format("Parti Durumu (%d kisi):", #pRows), 0.55, 0.85, 1.0)
            for i = 1, #pRows do
                local pr = pRows[i]
                GameTooltip:AddDoubleLine("  " .. pr.name, pr.label, pr.cr, pr.cg, pr.cb, pr.lr, pr.lg, pr.lb)
            end
        end
    end

    if row.questID and row.questID > 0 and row.groupType ~= "available" and row.groupType ~= "trainer" then
        local shareInfo = GetShareablePartyInfo(row.questID)
        if shareInfo then
            GameTooltip:AddLine(" ")
            if not shareInfo.pushable then
                GameTooltip:AddLine("Paylasim: Bu gorev paylasilamaz", 0.85, 0.45, 0.45)
            elseif #shareInfo.canShare > 0 then
                GameTooltip:AddLine("Paylasilabilir (" .. #shareInfo.canShare .. "): " .. table.concat(shareInfo.canShare, ", "), 0.30, 1.0, 0.50, true)
            else
                GameTooltip:AddLine("Paylasim: Gruptaki herkes bu gorevde", 0.70, 0.82, 0.95)
            end
        end
    end

    GameTooltip:AddLine(" ")
    if row.hasLocation then
        if row.questID and row.questID > 0 and row.groupType ~= "available" then
            GameTooltip:AddLine("Sol tik: Yol goster | ... ikonu: Haritada ac | Sag tik: Detay", 0.7, 0.8, 0.9)
        else
            GameTooltip:AddLine("Sol tik: Yol goster | ! ikonu: Haritada ac", 0.7, 0.8, 0.9)
        end
    else
        if row.questID and row.questID > 0 and row.groupType ~= "available" then
            GameTooltip:AddLine("Sag tik: Detay | Shift+Tik: Link", 0.7, 0.8, 0.9)
        else
            GameTooltip:AddLine("Bu gorev icin konum bilgisi bulunamadi.", 1.0, 0.4, 0.4)
        end
    end
    GameTooltip:Show()
end

local function OpenQuestDetailsPanel(questID)
    if not ns:IsSafeNumber(questID) or questID <= 0 then
        return
    end
    if ns:IsInCombat() then
        ns:Print("Savas sirasinda gorev detay penceresi acilamaz.")
        return
    end
    -- Gorev detayini acarken parti icinde kimlerle paylasilabilecegini de bilgi olarak goster
    local shareInfo = GetShareablePartyInfo(questID)
    if shareInfo then
        if not shareInfo.pushable then
            ns:Print("Gorev paylasimi: Bu gorev paylasilamaz.")
        elseif #shareInfo.canShare > 0 then
            ns:Print("|cff33ff66Paylasilabilecek parti uyeleri:|r " .. table.concat(shareInfo.canShare, ", "))
        else
            ns:Print("Gorev paylasimi: Gruptaki herkes zaten bu gorevde.")
        end
    end
    if type(_G.QuestMapFrame_OpenToQuestDetails) == "function" then
        pcall(_G.QuestMapFrame_OpenToQuestDetails, questID)
        return
    end
    if type(_G.QuestUtil) == "table" and type(_G.QuestUtil.OpenQuestDetails) == "function" then
        pcall(_G.QuestUtil.OpenQuestDetails, questID)
        return
    end
    ns:TrySafeC("C_QuestLog", "SetSelectedQuest", questID)
    if type(_G.ToggleQuestLog) == "function" then
        pcall(_G.ToggleQuestLog)
    end
end

local MAX_OBJECTIVE_SUBLINES = 5
local collapsedQuests = {} -- Tek tek gorevlerin hedeflerini gizlemek icin (-) butonu

local function GetQuestDifficultyRGB(level)
    if ns:IsSafeNumber(level) and level > 0 then
        local okCol, col = ns:SafeGlobal("GetQuestDifficultyColor", level)
        if okCol and type(col) == "table" and ns:IsSafeNumber(col.r) and ns:IsSafeNumber(col.g) and ns:IsSafeNumber(col.b) then
            return col.r, col.g, col.b
        end
    end
    return 1.0, 0.85, 0.20
end

local function GetQuestSpecialItem(questID)
    if not ns:IsSafeNumber(questID) or questID <= 0 then return nil, nil end
    local okIdx, logIdx = ns:TrySafeC("C_QuestLog", "GetLogIndexForQuestID", questID)
    if okIdx and ns:IsSafeNumber(logIdx) and logIdx > 0 then
        local okSp, link, icon = ns:SafeGlobal("GetQuestLogSpecialItemInfo", logIdx)
        if okSp and ns:IsSafeString(link) and icon then
            return link, icon
        end
    end
    return nil, nil
end

local function CreateSlot(parent)
    local row = CreateFrame("Button", nil, parent)
    row:SetSize(CONTENT_WIDTH, ROW_HEIGHT)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")

    local bg = row:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0, 0, 0, 0)
    row.bg = bg

    local flash = row:CreateTexture(nil, "OVERLAY")
    flash:SetAllPoints()
    flash:SetColorTexture(1.0, 0.85, 0.2, 0.0)
    row.flash = flash

    local ag = flash:CreateAnimationGroup()
    local a1 = ag:CreateAnimation("Alpha")
    a1:SetFromAlpha(0.0)
    a1:SetToAlpha(0.55)
    a1:SetDuration(0.25)
    a1:SetOrder(1)

    local a2 = ag:CreateAnimation("Alpha")
    a2:SetFromAlpha(0.55)
    a2:SetToAlpha(0.0)
    a2:SetDuration(0.55)
    a2:SetOrder(2)
    row.pulseAnim = ag

    local highlight = row:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints()
    highlight:SetColorTexture(1.0, 0.90, 0.55, 0.09)
    row.highlightTex = highlight

    -- 1) En solda WoW'un kendi net gorev ikonu (? teslim / ! alinabilir / el-kilic aktif) -> Tiklayinca M haritasini acip pingler
    local statusCircle = CreateFrame("Button", nil, row)
    statusCircle:SetSize(16, 16)
    statusCircle:SetPoint("TOPLEFT", row, "TOPLEFT", 2, -1)
    local scIcon = statusCircle:CreateTexture(nil, "ARTWORK")
    scIcon:SetAllPoints()
    scIcon:SetTexture("Interface\\Cursor\\Attack")
    statusCircle.icon = scIcon
    local scHl = statusCircle:CreateTexture(nil, "HIGHLIGHT")
    scHl:SetAllPoints()
    scHl:SetTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    scHl:SetBlendMode("ADD")
    statusCircle:SetScript("OnClick", function()
        OpenQuestOnWorldMap(row.questID, row.fallbackLoc)
    end)
    statusCircle:SetScript("OnEnter", function(selfBtn)
        if GameTooltip then
            GameTooltip:SetOwner(selfBtn, "ANCHOR_LEFT")
            GameTooltip:SetText(row.questTitle or "Gorev", 1, 0.85, 0.2)
            GameTooltip:AddLine("Tikla: Haritayi ac ve gorevin yerini goster", 0.35, 1.0, 0.55)
            GameTooltip:Show()
        end
    end)
    statusCircle:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)
    row.statusCircle = statusCircle

    -- 2a) Gorevin ozel kullanim esyasi ikonu (22x22 - savas disi guvenli kullanim butonu)
    local itemBtn = CreateFrame("Button", nil, row, "SecureActionButtonTemplate,BackdropTemplate")
    itemBtn:SetSize(22, 22)
    itemBtn:SetPoint("TOPLEFT", row, "TOPLEFT", 20, -1)
    itemBtn:SetBackdrop({
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
    })
    itemBtn:SetBackdropBorderColor(0.55, 0.45, 0.25, 0.80)
    local itemTex = itemBtn:CreateTexture(nil, "ARTWORK")
    itemTex:SetPoint("TOPLEFT", 1, -1)
    itemTex:SetPoint("BOTTOMRIGHT", -1, 1)
    itemTex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    itemBtn.icon = itemTex
    itemBtn:SetScript("OnEnter", function(selfBtn)
        if GameTooltip and selfBtn.itemLink then
            GameTooltip:SetOwner(selfBtn, "ANCHOR_LEFT")
            pcall(GameTooltip.SetHyperlink, GameTooltip, selfBtn.itemLink)
            GameTooltip:AddLine("Tikla: Gorev esyasini kullan", 0.35, 1.0, 0.50)
            GameTooltip:Show()
        end
    end)
    itemBtn:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)
    itemBtn:Hide()
    row.itemBtn = itemBtn

    -- 2b) Gorev esyasi yoksa kucuk kirmizi [-] daraltma kutusu
    local minusBtn = CreateFrame("Button", nil, row, "BackdropTemplate")
    minusBtn:SetSize(13, 13)
    minusBtn:SetPoint("TOPLEFT", row, "TOPLEFT", 20, -3)
    minusBtn:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    minusBtn:SetBackdropColor(0.35, 0.05, 0.05, 0.88)
    minusBtn:SetBackdropBorderColor(0.65, 0.18, 0.15, 0.85)
    local minusTxt = minusBtn:CreateFontString(nil, "OVERLAY")
    minusTxt:SetFont("Fonts\\ARIALN.TTF", 10, "")
    minusTxt:SetShadowColor(0, 0, 0, 1.0)
    minusTxt:SetShadowOffset(1, -1)
    minusTxt:SetPoint("CENTER", minusBtn, "CENTER", 0, 1)
    minusTxt:SetTextColor(1.0, 0.82, 0.30)
    minusTxt:SetText("-")
    minusBtn.txt = minusTxt
    minusBtn:SetScript("OnClick", function()
        if row.questID then
            collapsedQuests[row.questID] = not collapsedQuests[row.questID]
            Nearby:ScanOnce()
        end
    end)
    minusBtn:Hide()
    row.minusBtn = minusBtn

    -- 3) Gorev Basligi (Turkce karakter tam destekli ARIALN + yumusak golge, sert outline yok)
    local titleText = row:CreateFontString(nil, "OVERLAY")
    titleText:SetFont("Fonts\\ARIALN.TTF", 12, "")
    titleText:SetShadowColor(0, 0, 0, 0.95)
    titleText:SetShadowOffset(1, -1)
    titleText:SetTextColor(0.95, 0.96, 1.0)
    titleText:SetPoint("TOPLEFT", row, "TOPLEFT", 38, -2)
    titleText:SetPoint("TOPRIGHT", row, "TOPRIGHT", -6, -2)
    titleText:SetJustifyH("LEFT")
    titleText:SetWordWrap(false)
    row.titleText = titleText

    -- Mesafe yazisi
    local distText = row:CreateFontString(nil, "OVERLAY")
    distText:SetFont("Fonts\\ARIALN.TTF", 10, "")
    distText:SetShadowColor(0, 0, 0, 0.95)
    distText:SetShadowOffset(1, -1)
    distText:SetPoint("TOPRIGHT", row, "TOPRIGHT", -4, -3)
    distText:SetJustifyH("RIGHT")
    row.distText = distText

    -- 4) Gorev altindaki girintili hedef satirlari (Turkce karakter tam destekli)
    row.objLines = {}
    for k = 1, MAX_OBJECTIVE_SUBLINES do
        local ol = row:CreateFontString(nil, "OVERLAY")
        ol:SetFont("Fonts\\ARIALN.TTF", 11, "")
        ol:SetShadowColor(0, 0, 0, 0.95)
        ol:SetShadowOffset(1, -1)
        ol:SetTextColor(0.92, 0.92, 0.88)
        ol:SetPoint("TOPLEFT", row, "TOPLEFT", 46, -(17 + (k - 1) * 14))
        ol:SetPoint("TOPRIGHT", row, "TOPRIGHT", -6, -(17 + (k - 1) * 14))
        ol:SetJustifyH("LEFT")
        ol:SetWordWrap(false)
        ol:Hide()
        row.objLines[k] = ol
    end

    row:SetScript("OnClick", function(selfRow, button)
        if selfRow.isGroupHeader then
            if selfRow.groupKey then
                collapsedGroups[selfRow.groupKey] = not collapsedGroups[selfRow.groupKey]
                Nearby:ScanOnce()
            end
            return
        end
        if ns:IsInCombat() then
            ns:Print("Combat sirasinda UI degisikligi engellendi.")
            return
        end
        if button == "RightButton" then
            if selfRow.questID and selfRow.questID > 0 and selfRow.groupType ~= "available" then
                OpenQuestDetailsPanel(selfRow.questID)
            end
            return
        end
        -- Faz 1: Shift + Sol Tik ile sohbete gorev linki ekle
        if type(_G.IsShiftKeyDown) == "function" and _G.IsShiftKeyDown() and selfRow.questID and selfRow.questID > 0 then
            local okL, link = ns:SafeGlobal("GetQuestLink", selfRow.questID)
            if (not okL or not ns:IsSafeString(link)) then
                okL, link = ns:TrySafeC("C_QuestLog", "GetQuestLink", selfRow.questID)
            end
            if okL and ns:IsSafeString(link) and type(_G.ChatEdit_InsertLink) == "function" then
                pcall(_G.ChatEdit_InsertLink, link)
                return
            end
        end
        if selfRow.questID then
            ns:ToggleQuestWaypoint(selfRow.questID, selfRow.fallbackLoc)
        end
    end)

    row:SetScript("OnEnter", function(selfRow)
        if selfRow.isGroupHeader then
            return
        end
        ShowQuestTooltip(selfRow, selfRow)
    end)

    row:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)

    row:Hide()
    return row
end

local function GetSlot(index)
    if not slotPool[index] then
        slotPool[index] = CreateSlot(scrollChild)
    end
    return slotPool[index]
end

local function FormatShortNumber(n)
    if not ns:IsSafeNumber(n) then
        return "0"
    end
    if n >= 1000000 then
        return string.format("%.1fM", n / 1000000)
    elseif n >= 1000 then
        return string.format("%.1fK", n / 1000)
    end
    return tostring(math.floor(n + 0.5))
end

local function CreateStatusBar(parent)
    local bar = CreateFrame("Frame", nil, parent)
    bar:SetPoint("TOPLEFT", parent, "TOPLEFT", 8, -(HEADER_HEIGHT + 2))
    bar:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -8, -(HEADER_HEIGHT + 2))
    bar:SetHeight(STATUS_BAR_HEIGHT)

    local barBg = bar:CreateTexture(nil, "BACKGROUND")
    barBg:SetAllPoints()
    barBg:SetColorTexture(0.02, 0.04, 0.08, 0.26)
    bar.barBg = barBg

    -- 1. Satir: Level + XP Progress Bar
    local lvlText = bar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    lvlText:SetPoint("TOPLEFT", bar, "TOPLEFT", 4, -3)
    lvlText:SetWidth(40)
    lvlText:SetJustifyH("LEFT")
    lvlText:SetTextColor(1.0, 0.85, 0.20)
    bar.lvlText = lvlText

    local xpBar = CreateFrame("StatusBar", nil, bar)
    xpBar:SetPoint("TOPLEFT", bar, "TOPLEFT", 46, -3)
    xpBar:SetPoint("TOPRIGHT", bar, "TOPRIGHT", -4, -3)
    xpBar:SetHeight(14)
    xpBar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    xpBar:SetMinMaxValues(0, 1)
    xpBar:SetValue(0)
    xpBar:SetStatusBarColor(0.45, 0.25, 0.85, 0.95)
    xpBar:EnableMouse(true)

    local xpBg = xpBar:CreateTexture(nil, "BACKGROUND")
    xpBg:SetAllPoints()
    xpBg:SetColorTexture(0.10, 0.12, 0.18, 0.90)

    local xpText = xpBar:CreateFontString(nil, "OVERLAY")
    xpText:SetFont("Fonts\\FRIZQT__.TTF", 9, "OUTLINE")
    xpText:SetPoint("CENTER", xpBar, "CENTER", 0, 0)
    xpText:SetTextColor(1, 1, 1)
    bar.xpText = xpText
    bar.xpBar = xpBar

    xpBar:SetScript("OnEnter", function(selfBar)
        if not GameTooltip then
            return
        end
        GameTooltip:SetOwner(selfBar, "ANCHOR_LEFT")
        local okLvl, lvl = ns:SafeGlobal("UnitLevel", "player")
        local okXp, curXp = ns:SafeGlobal("UnitXP", "player")
        local okMax, maxXp = ns:SafeGlobal("UnitXPMax", "player")
        local okRest, restXp = ns:SafeGlobal("GetXPExhaustion")

        GameTooltip:SetText("Seviye " .. tostring(okLvl and lvl or "?"), 1, 0.85, 0.2)
        if okXp and okMax and ns:IsSafeNumber(curXp) and ns:IsSafeNumber(maxXp) and maxXp > 0 then
            local pct = (curXp / maxXp) * 100
            local rem = math.max(0, maxXp - curXp)
            GameTooltip:AddLine(string.format("XP: %s / %s (%.1f%%)", FormatShortNumber(curXp), FormatShortNumber(maxXp), pct), 0.9, 0.9, 0.9)
            GameTooltip:AddLine("Sonraki seviye icin kalan: " .. FormatShortNumber(rem) .. " XP", 0.75, 0.85, 1.0)
            local xpPerHour, etaMin = GetXPRateAndETA(curXp, maxXp)
            if xpPerHour and etaMin then
                local etaStr = (etaMin >= 60) and string.format("~%.1f sa", etaMin / 60) or string.format("~%d dk", math.max(1, math.floor(etaMin + 0.5)))
                GameTooltip:AddLine(string.format("Hiz: %s XP/saat  |  Tahmini: %s", FormatShortNumber(xpPerHour), etaStr), 0.35, 1.0, 0.55)
            end
            if okRest and ns:IsSafeNumber(restXp) and restXp > 0 then
                GameTooltip:AddLine("Dinlenmis (Rested): +" .. FormatShortNumber(restXp) .. " XP", 0.35, 0.75, 1.0)
            end
        else
            GameTooltip:AddLine("Maksimum seviye", 0.3, 1.0, 0.4)
        end
        GameTooltip:Show()
    end)

    xpBar:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)

    -- 2. Satir: Meslekler
    local profRow = CreateFrame("Frame", nil, bar)
    profRow:SetPoint("TOPLEFT", bar, "TOPLEFT", 3, -21)
    profRow:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", -3, 2)
    bar.profRow = profRow

    local noProfText = profRow:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    noProfText:SetPoint("LEFT", profRow, "LEFT", 2, 0)
    noProfText:SetText("Meslek ogrenilmemis")
    noProfText:Hide()
    bar.noProfText = noProfText

    for i = 1, 5 do
        local pBtn = CreateFrame("Button", nil, profRow)
        pBtn:SetHeight(16)
        pBtn:EnableMouse(true)

        local icon = pBtn:CreateTexture(nil, "ARTWORK")
        icon:SetSize(14, 14)
        icon:SetPoint("LEFT", pBtn, "LEFT", 0, 0)
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        pBtn.icon = icon

        local text = pBtn:CreateFontString(nil, "OVERLAY")
        text:SetFont("Fonts\\FRIZQT__.TTF", 9, "OUTLINE")
        text:SetPoint("LEFT", icon, "RIGHT", 3, 0)
        text:SetPoint("RIGHT", pBtn, "RIGHT", -2, 0)
        text:SetJustifyH("LEFT")
        text:SetWordWrap(false)
        pBtn.text = text

        pBtn:SetScript("OnEnter", function(selfBtn)
            if not GameTooltip or not selfBtn.profName then
                return
            end
            GameTooltip:SetOwner(selfBtn, "ANCHOR_LEFT")
            GameTooltip:SetText(selfBtn.profName, 1, 0.85, 0.2)
            local sl = selfBtn.skillLevel or 0
            local sm = selfBtn.maxSkillLevel or 0
            if sm > 0 then
                local pct = (sl / sm) * 100
                GameTooltip:AddLine(string.format("Seviye: %d / %d (%.0f%%)", sl, sm, pct), 0.35, 1.0, 0.45)
            else
                GameTooltip:AddLine("Seviye: " .. tostring(sl), 0.9, 0.9, 0.9)
            end
            GameTooltip:Show()
        end)

        pBtn:SetScript("OnLeave", function()
            if GameTooltip then
                GameTooltip:Hide()
            end
        end)

        pBtn:Hide()
        profSlots[i] = pBtn
    end

    statusBarFrame = bar
    return bar
end

function Nearby:UpdateStatusBar(forcedLevel)
    if not statusBarFrame then
        return
    end

    -- Level & XP (pcall + combat-safe)
    local okLvl, lvl = ns:SafeGlobal("UnitLevel", "player")
    if ns:IsSafeNumber(forcedLevel) and forcedLevel > 0 then
        lvl = forcedLevel
        okLvl = true
    end
    local okXp, curXp = ns:SafeGlobal("UnitXP", "player")
    local okMax, maxXp = ns:SafeGlobal("UnitXPMax", "player")
    local okRest, restXp = ns:SafeGlobal("GetXPExhaustion")

    statusBarFrame.lvlText:SetText("Lv " .. tostring((okLvl and ns:IsSafeNumber(lvl)) and lvl or "?"))

    if okXp and okMax and ns:IsSafeNumber(curXp) and ns:IsSafeNumber(maxXp) and maxXp > 0 then
        RecordXPProgress(curXp, maxXp)
        local safeCur = math.max(0, math.min(curXp, maxXp))
        local pct = (safeCur / maxXp) * 100
        statusBarFrame.xpBar:SetMinMaxValues(0, maxXp)
        statusBarFrame.xpBar:SetValue(safeCur)
        if okRest and ns:IsSafeNumber(restXp) and restXp > 0 then
            statusBarFrame.xpBar:SetStatusBarColor(0.18, 0.55, 0.95, 0.95)
        else
            statusBarFrame.xpBar:SetStatusBarColor(0.52, 0.26, 0.86, 0.95)
        end
        local _, etaMin = GetXPRateAndETA(safeCur, maxXp)
        if etaMin then
            local etaStr = (etaMin >= 60) and string.format("~%.1fs", etaMin / 60) or string.format("~%ddk", math.max(1, math.floor(etaMin + 0.5)))
            statusBarFrame.xpText:SetText(string.format("%.0f%% (%s/%s) %s", pct, FormatShortNumber(safeCur), FormatShortNumber(maxXp), etaStr))
        else
            statusBarFrame.xpText:SetText(string.format("%.0f%% (%s/%s)", pct, FormatShortNumber(safeCur), FormatShortNumber(maxXp)))
        end
    else
        statusBarFrame.xpBar:SetMinMaxValues(0, 1)
        statusBarFrame.xpBar:SetValue(1)
        statusBarFrame.xpBar:SetStatusBarColor(0.20, 0.72, 0.35, 0.90)
        statusBarFrame.xpText:SetText("MAX SEVIYE")
    end

    -- Meslekler (layout/Show/Hide yalnizca savas disinda guncellenir)
    if ns:IsInCombat() then
        return
    end

    local profs = {}
    local okP, p1, p2, arch, fish, cook = ns:SafeGlobal("GetProfessions")
    if okP then
        local indices = { p1, p2, cook, fish, arch }
        for i = 1, #indices do
            local idx = indices[i]
            if ns:IsSafeNumber(idx) then
                local okInfo, name, icon, skillLevel, maxSkillLevel = ns:SafeGlobal("GetProfessionInfo", idx)
                if okInfo and ns:IsSafeString(name) and name ~= "" then
                    table.insert(profs, {
                        name = name,
                        icon = icon,
                        skillLevel = ns:IsSafeNumber(skillLevel) and skillLevel or 0,
                        maxSkillLevel = ns:IsSafeNumber(maxSkillLevel) and maxSkillLevel or 0,
                    })
                end
            end
        end
    end

    local count = math.min(#profs, #profSlots)
    if count == 0 then
        statusBarFrame.noProfText:Show()
        for i = 1, #profSlots do
            profSlots[i]:Hide()
        end
        return
    end

    statusBarFrame.noProfText:Hide()
    local totalW = math.max(120, CONTENT_WIDTH - 6)
    local slotW = math.max(36, math.floor(totalW / count))

    for i = 1, #profSlots do
        local slot = profSlots[i]
        local p = profs[i]
        if p and i <= count then
            slot.profName = p.name
            slot.skillLevel = p.skillLevel
            slot.maxSkillLevel = p.maxSkillLevel
            slot:SetWidth(slotW)
            slot:ClearAllPoints()
            slot:SetPoint("LEFT", statusBarFrame.profRow, "LEFT", (i - 1) * slotW, 0)
            slot.icon:SetTexture(p.icon or "Interface\\Icons\\INV_Misc_QuestionMark")

            if count <= 2 then
                local shortName = (#p.name > 8) and (p.name:sub(1, 7) .. ".") or p.name
                slot.text:SetText(string.format("%s %d/%d", shortName, p.skillLevel, p.maxSkillLevel))
            elseif count == 3 then
                slot.text:SetText(string.format("%d/%d", p.skillLevel, p.maxSkillLevel))
            else
                slot.text:SetText(tostring(p.skillLevel))
            end

            if p.maxSkillLevel > 0 and p.skillLevel >= p.maxSkillLevel then
                slot.text:SetTextColor(0.30, 1.0, 0.45)
            else
                slot.text:SetTextColor(0.92, 0.92, 0.95)
            end
            slot:Show()
        else
            slot:Hide()
        end
    end
end

local function CreateNearbyFrame()
    if nearbyFrame then
        return nearbyFrame
    end

    local f = CreateFrame("Frame", "QuestGoToZNearbyFrame", UIParent, "BackdropTemplate")
    f:SetSize(FRAME_WIDTH, HEADER_HEIGHT + STATUS_BAR_HEIGHT + 24)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    -- Oyun ici saydam HUD cercevesi (normalde kutu/kenarlik yok)
    f:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    f:SetBackdropColor(0.0, 0.0, 0.0, 0.0)
    f:SetBackdropBorderColor(0.0, 0.0, 0.0, 0.0)

    f:SetScript("OnEnter", function()
        nearbyHovered = true
        ApplyNearbyBackdropAlpha()
    end)
    f:SetScript("OnLeave", function()
        if not (f:IsMouseOver()) then
            nearbyHovered = false
            ApplyNearbyBackdropAlpha()
        end
    end)

    -- Ust baslik altinda zarif ince altin cizgi
    local headerSep = f:CreateTexture(nil, "ARTWORK")
    headerSep:SetHeight(1)
    headerSep:SetPoint("TOPLEFT", f, "TOPLEFT", 6, -(HEADER_HEIGHT))
    headerSep:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -(HEADER_HEIGHT))
    headerSep:SetColorTexture(1.0, 0.86, 0.28, 0.28)

    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(selfFrame)
        if ns:IsInCombat() or (ns.db and ns.db.locked) then
            return
        end
        selfFrame:StartMoving()
    end)
    f:SetScript("OnDragStop", function(selfFrame)
        selfFrame:StopMovingOrSizing()
        SaveNearbyPosition(selfFrame)
    end)

    local header = f:CreateFontString(nil, "OVERLAY")
    header:SetFont("Fonts\\ARIALN.TTF", 13, "")
    header:SetShadowColor(0, 0, 0, 1.0)
    header:SetShadowOffset(1, -1)
    header:SetTextColor(1.0, 0.86, 0.28)
    header:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -7)
    header:SetPoint("RIGHT", f, "RIGHT", -138, 0)
    header:SetJustifyH("LEFT")
    header:SetWordWrap(false)
    header:SetText("Gorevler")
    f.header = header

    -- Pencereyi ac/kapa (daralt/genislet) butonu [-] / [+]
    local collapseBtn = CreateFrame("Button", nil, f)
    collapseBtn:SetSize(18, 16)
    collapseBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -7, -5)
    local colBg = collapseBtn:CreateTexture(nil, "BACKGROUND")
    colBg:SetAllPoints()
    colBg:SetColorTexture(0.10, 0.16, 0.26, 0.28)
    local colHl = collapseBtn:CreateTexture(nil, "HIGHLIGHT")
    colHl:SetAllPoints()
    colHl:SetColorTexture(0.35, 0.65, 1.0, 0.30)
    local colTxt = collapseBtn:CreateFontString(nil, "OVERLAY")
    colTxt:SetFont("Fonts\\ARIALN.TTF", 12, "")
    colTxt:SetShadowColor(0, 0, 0, 1.0)
    colTxt:SetShadowOffset(1, -1)
    colTxt:SetAllPoints()
    colTxt:SetText("-")
    colTxt:SetTextColor(0.92, 0.96, 1.0)
    f.collapseTxt = colTxt
    collapseBtn:SetScript("OnClick", function()
        Nearby:ToggleCollapse()
    end)
    collapseBtn:SetScript("OnEnter", function(selfBtn)
        if GameTooltip then
            GameTooltip:SetOwner(selfBtn, "ANCHOR_TOP")
            GameTooltip:SetText("Gorev Penceresini Ac / Kapa", 1, 0.85, 0.2)
            GameTooltip:Show()
        end
    end)
    collapseBtn:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)
    f.collapseBtn = collapseBtn

    -- Ozellik 2: Tek "Siradaki" butonu (en yuksek puanli gorevi secer, nedenini tooltip'te gosterir)
    local nextBtn = CreateFrame("Button", nil, f)
    nextBtn:SetSize(54, 16)
    nextBtn:SetPoint("RIGHT", collapseBtn, "LEFT", -4, 0)
    local nextBg = nextBtn:CreateTexture(nil, "BACKGROUND")
    nextBg:SetAllPoints()
    nextBg:SetColorTexture(0.14, 0.38, 0.22, 0.35)
    nextBtn.bg = nextBg
    local nextHl = nextBtn:CreateTexture(nil, "HIGHLIGHT")
    nextHl:SetAllPoints()
    nextHl:SetColorTexture(0.35, 0.85, 0.45, 0.28)
    local nextTxt = nextBtn:CreateFontString(nil, "OVERLAY")
    nextTxt:SetFont("Fonts\\ARIALN.TTF", 11, "")
    nextTxt:SetShadowColor(0, 0, 0, 1.0)
    nextTxt:SetShadowOffset(1, -1)
    nextTxt:SetAllPoints()
    nextTxt:SetText("Siradaki")
    nextTxt:SetTextColor(0.90, 1.0, 0.92)
    nextBtn:SetScript("OnClick", function()
        if ns:IsInCombat() then
            ns:Print("Savas sirasinda UI degisikligi engellendi.")
            return
        end
        if ns.SmartQuest then
            ns.SmartQuest:SelectBestQuest(nil, false)
        end
    end)
    nextBtn:SetScript("OnEnter", function(selfBtn)
        if not GameTooltip then
            return
        end
        GameTooltip:SetOwner(selfBtn, "ANCHOR_TOP")
        GameTooltip:SetText("Siradaki En Iyi Gorev", 0.3, 1.0, 0.45)
        local best = ns.SmartQuest and ns.SmartQuest:EvaluateBestQuest(nil)
        if best then
            GameTooltip:AddLine(best.title, 1, 0.85, 0.2)
            GameTooltip:AddLine("Secilme nedeni: " .. best.reason, 0.75, 0.90, 1.0, true)
            GameTooltip:AddLine(string.format("Puan: %.1f", best.score), 0.7, 0.7, 0.7)
        else
            GameTooltip:AddLine("Bu haritada uygun gorev bulunamadi.", 0.8, 0.5, 0.5)
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Tikla: Waypoint koy ve yonlendir", 0.75, 0.82, 0.90)
        GameTooltip:Show()
    end)
    nextBtn:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)
    f.nextBtn = nextBtn

    -- Ustte TR / EN gorev dili secici butonu
    local langBtn = CreateFrame("Button", nil, f)
    langBtn:SetSize(28, 16)
    langBtn:SetPoint("RIGHT", nextBtn, "LEFT", -4, 0)
    local langBg = langBtn:CreateTexture(nil, "BACKGROUND")
    langBg:SetAllPoints()
    langBg:SetColorTexture(0.14, 0.22, 0.36, 0.42)
    langBtn.bg = langBg
    local langHl = langBtn:CreateTexture(nil, "HIGHLIGHT")
    langHl:SetAllPoints()
    langHl:SetColorTexture(0.35, 0.72, 1.0, 0.28)
    local langTxt = langBtn:CreateFontString(nil, "OVERLAY")
    langTxt:SetFont("Fonts\\ARIALN.TTF", 10, "")
    langTxt:SetShadowColor(0, 0, 0, 1.0)
    langTxt:SetShadowOffset(1, -1)
    langTxt:SetAllPoints()
    langTxt:SetText("TR")
    langTxt:SetTextColor(1.0, 0.86, 0.30)
    f.langTxt = langTxt
    f.langBtn = langBtn
    langBtn:SetScript("OnClick", function()
        if not ns.db then return end
        ns.db.questLang = (ns.db.questLang == "en") and "tr" or "en"
        ns:FireCallback("CONFIG_CHANGED")
        Nearby:ScanOnce()
    end)
    langBtn:SetScript("OnEnter", function(selfBtn)
        if GameTooltip then
            GameTooltip:SetOwner(selfBtn, "ANCHOR_TOP")
            GameTooltip:SetText("Gorev Dili (TR / EN)", 1, 0.85, 0.2)
            GameTooltip:AddLine("Tikla: Gorev basliklarini Turkce / Ingilizce degistir", 0.82, 0.88, 0.96)
            GameTooltip:Show()
        end
    end)
    langBtn:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)

    local radiusLabel = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    radiusLabel:SetPoint("RIGHT", langBtn, "LEFT", -6, 0)
    f.radiusLabel = radiusLabel

    -- XP / Level status bar kaldirildi (temiz gorev alani)

    -- Faz 4: Hizli arama / filtre kutusu
    local searchHolder = CreateFrame("Frame", nil, f)
    searchHolder:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -(HEADER_HEIGHT + 4))
    searchHolder:SetPoint("TOPRIGHT", f, "TOPRIGHT", -8, -(HEADER_HEIGHT + 4))
    searchHolder:SetHeight(SEARCH_BAR_HEIGHT)
    local sBg = searchHolder:CreateTexture(nil, "BACKGROUND")
    sBg:SetAllPoints()
    sBg:SetColorTexture(0.02, 0.04, 0.08, 0.30)
    f.searchHolder = searchHolder
    f.searchBg = sBg

    local sBox = CreateFrame("EditBox", "QuestGoToZSearchBox", searchHolder)
    sBox:SetPoint("TOPLEFT", searchHolder, "TOPLEFT", 6, -2)
    sBox:SetPoint("BOTTOMRIGHT", searchHolder, "BOTTOMRIGHT", -20, 2)
    sBox:SetFont("Fonts\\ARIALN.TTF", 11, "")
    sBox:SetTextColor(0.95, 0.96, 1.0)
    sBox:SetAutoFocus(false)

    local placeholder = sBox:CreateFontString(nil, "OVERLAY")
    placeholder:SetFont("Fonts\\ARIALN.TTF", 11, "")
    placeholder:SetPoint("LEFT", sBox, "LEFT", 0, 0)
    placeholder:SetTextColor(0.55, 0.62, 0.72)
    placeholder:SetText("Gorev veya bolge ara...")

    local clearSearchBtn = CreateFrame("Button", nil, searchHolder)
    clearSearchBtn:SetSize(16, 16)
    clearSearchBtn:SetPoint("RIGHT", searchHolder, "RIGHT", -3, 0)
    local clearTxt = clearSearchBtn:CreateFontString(nil, "OVERLAY")
    clearTxt:SetFont("Fonts\\ARIALN.TTF", 11, "")
    clearTxt:SetAllPoints()
    clearTxt:SetText("|cffaaaaaaX|r")
    clearSearchBtn:Hide()
    clearSearchBtn:SetScript("OnClick", function()
        sBox:SetText("")
        sBox:ClearFocus()
    end)

    sBox:SetScript("OnTextChanged", function(selfBox)
        local txt = selfBox:GetText() or ""
        searchFilterText = string.lower(strtrim and strtrim(txt) or txt:match("^%s*(.-)%s*$"))
        if searchFilterText ~= "" then
            placeholder:Hide()
            clearSearchBtn:Show()
        else
            placeholder:Show()
            clearSearchBtn:Hide()
        end
        Nearby:ScanOnce()
    end)
    sBox:SetScript("OnEscapePressed", function(selfBox)
        selfBox:ClearFocus()
    end)
    sBox:SetScript("OnEnterPressed", function(selfBox)
        selfBox:ClearFocus()
    end)
    searchEditBox = sBox

    scrollFrame = CreateFrame("ScrollFrame", "QuestGoToZNearbyScrollFrame", f)
    scrollFrame:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -(HEADER_HEIGHT + SEARCH_BAR_HEIGHT + 8))
    scrollFrame:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -8, 16)
    scrollFrame:EnableMouseWheel(true)
    scrollFrame:SetScript("OnMouseWheel", function(selfScroll, delta)
        local cur = selfScroll:GetVerticalScroll() or 0
        local maxScroll = selfScroll:GetVerticalScrollRange() or 0
        local nextVal = cur - (delta * (ROW_HEIGHT * 2))
        if nextVal < 0 then
            nextVal = 0
        elseif nextVal > maxScroll then
            nextVal = maxScroll
        end
        selfScroll:SetVerticalScroll(nextVal)
    end)

    scrollChild = CreateFrame("Frame", nil, scrollFrame)
    scrollChild:SetSize(CONTENT_WIDTH, 1)
    scrollFrame:SetScrollChild(scrollChild)

    -- Koseden surukleyerek serbest boyutlandirma (Resize Grip)
    f:SetResizable(true)
    if type(f.SetResizeBounds) == "function" then
        f:SetResizeBounds(220, 140, 560, 740)
    elseif type(f.SetMinResize) == "function" then
        f:SetMinResize(220, 140)
        if type(f.SetMaxResize) == "function" then
            f:SetMaxResize(560, 740)
        end
    end

    local resizeBtn = CreateFrame("Button", nil, f)
    resizeBtn:SetSize(16, 16)
    resizeBtn:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -2, 2)
    resizeBtn:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    resizeBtn:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    resizeBtn:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    resizeBtn:SetScript("OnMouseDown", function(_, button)
        if button == "LeftButton" and not ns:IsInCombat() and not (ns.db and ns.db.locked) then
            f:StartSizing("BOTTOMRIGHT")
        end
    end)
    resizeBtn:SetScript("OnMouseUp", function()
        f:StopMovingOrSizing()
        if ns.db then
            ns.db.nearbySize = {
                width = math.floor((f:GetWidth() or FRAME_WIDTH) + 0.5),
                height = math.floor((f:GetHeight() or 360) + 0.5),
            }
        end
        Nearby:SyncContentWidth()
    end)
    resizeBtn:SetScript("OnEnter", function(selfBtn)
        if GameTooltip then
            GameTooltip:SetOwner(selfBtn, "ANCHOR_LEFT")
            GameTooltip:SetText("Surukleyerek boyutlandir", 1, 0.85, 0.2)
            GameTooltip:Show()
        end
    end)
    resizeBtn:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)
    f.resizeBtn = resizeBtn

    f:SetScript("OnSizeChanged", function()
        Nearby:SyncContentWidth()
    end)

    nearbyFrame = f
    Nearby:ApplyPosition()
    Nearby:UpdateLockState()
    f:Hide()
    return f
end

-- Sinifa gore Class Trainer konumlari (mapID = Retail/Forever UiMapID, x/y = 0..1)
local CLASS_TRAINERS = {
    WARRIOR = {
        { faction = "Alliance", mapID = 37,   name = "Lyria Du Lac",       x = 0.411, y = 0.658 }, -- Elwynn (Goldshire)
        { faction = "Alliance", mapID = 84,   name = "Wu Shen",            x = 0.786, y = 0.456 }, -- Stormwind
        { faction = "Alliance", mapID = 27,   name = "Granis Swiftaxe",    x = 0.474, y = 0.526 }, -- Dun Morogh (Kharanos)
        { faction = "Alliance", mapID = 87,   name = "Bilban Tosslespanner", x = 0.658, y = 0.884 }, -- Ironforge
        { faction = "Alliance", mapID = 57,   name = "Kyra Windblade",     x = 0.562, y = 0.592 }, -- Teldrassil (Dolanaar)
        { faction = "Alliance", mapID = 89,   name = "Arias'ta Bladesinger", x = 0.588, y = 0.348 }, -- Darnassus
        { faction = "Alliance", mapID = 103,  name = "Behomat",            x = 0.556, y = 0.822 }, -- Exodar
        { faction = "Horde",    mapID = 1,    name = "Tarshaw Jaggedscar", x = 0.542, y = 0.424 }, -- Durotar (Razor Hill)
        { faction = "Horde",    mapID = 85,   name = "Grezz Ragefist",     x = 0.798, y = 0.314 }, -- Orgrimmar
        { faction = "Horde",    mapID = 7,    name = "Krang Stonehoof",    x = 0.495, y = 0.606 }, -- Mulgore (Bloodhoof)
        { faction = "Horde",    mapID = 88,   name = "Torm Ragetotem",     x = 0.576, y = 0.872 }, -- Thunder Bluff
        { faction = "Horde",    mapID = 18,   name = "Austil de Mon",      x = 0.619, y = 0.525 }, -- Tirisfal (Brill)
        { faction = "Horde",    mapID = 90,   name = "Baltus Fowler",      x = 0.473, y = 0.171 }, -- Undercity
        { faction = "Horde",    mapID = 110,  name = "Alsia",              x = 0.916, y = 0.376 }, -- Silvermoon
    },
    PALADIN = {
        { faction = "Alliance", mapID = 37,   name = "Brother Wilhelm",    x = 0.411, y = 0.660 }, -- Elwynn (Goldshire)
        { faction = "Alliance", mapID = 84,   name = "Lord Grayson Shadowbreaker", x = 0.526, y = 0.451 }, -- Stormwind
        { faction = "Alliance", mapID = 27,   name = "Azar Stronghammer",  x = 0.476, y = 0.521 }, -- Dun Morogh
        { faction = "Alliance", mapID = 87,   name = "Brandur Ironhammer", x = 0.232, y = 0.062 }, -- Ironforge
        { faction = "Alliance", mapID = 103,  name = "Jol",                x = 0.380, y = 0.822 }, -- Exodar
        { faction = "Horde",    mapID = 110,  name = "Champion Bachi",     x = 0.920, y = 0.374 }, -- Silvermoon
        { faction = "Horde",    mapID = 85,   name = "Master Pyreanor",    x = 0.492, y = 0.712 }, -- Orgrimmar
        { faction = "Horde",    mapID = 88,   name = "Sunwalker Atohmo",   x = 0.630, y = 0.798 }, -- Thunder Bluff
    },
    HUNTER = {
        { faction = "Alliance", mapID = 37,   name = "Khelden Bremen",     x = 0.418, y = 0.656 }, -- Elwynn
        { faction = "Alliance", mapID = 84,   name = "Einris Brightspear", x = 0.616, y = 0.152 }, -- Stormwind
        { faction = "Alliance", mapID = 27,   name = "Grif Wildheart",     x = 0.458, y = 0.530 }, -- Dun Morogh
        { faction = "Alliance", mapID = 87,   name = "Olmin Burningbeard", x = 0.708, y = 0.836 }, -- Ironforge
        { faction = "Alliance", mapID = 57,   name = "Dazalar",            x = 0.567, y = 0.595 }, -- Teldrassil
        { faction = "Alliance", mapID = 89,   name = "Jocaste",            x = 0.404, y = 0.088 }, -- Darnassus
        { faction = "Alliance", mapID = 103,  name = "Deremiis",           x = 0.474, y = 0.892 }, -- Exodar
        { faction = "Horde",    mapID = 1,    name = "Thotar",             x = 0.518, y = 0.435 }, -- Durotar
        { faction = "Horde",    mapID = 85,   name = "Ormak Grimshot",     x = 0.660, y = 0.185 }, -- Orgrimmar
        { faction = "Horde",    mapID = 7,    name = "Yaw Sharpmane",      x = 0.478, y = 0.557 }, -- Mulgore
        { faction = "Horde",    mapID = 88,   name = "Kary Thunderhorn",   x = 0.584, y = 0.882 }, -- Thunder Bluff
        { faction = "Horde",    mapID = 110,  name = "Zandine",            x = 0.844, y = 0.280 }, -- Silvermoon
    },
    ROGUE = {
        { faction = "Alliance", mapID = 37,   name = "Keryn Sylvius",      x = 0.439, y = 0.659 }, -- Elwynn (Goldshire)
        { faction = "Alliance", mapID = 84,   name = "Osborne the Night Man", x = 0.746, y = 0.528 }, -- Stormwind
        { faction = "Alliance", mapID = 27,   name = "Hogral Bakkan",      x = 0.476, y = 0.526 }, -- Dun Morogh
        { faction = "Alliance", mapID = 87,   name = "Fenthwick",          x = 0.515, y = 0.153 }, -- Ironforge
        { faction = "Alliance", mapID = 57,   name = "Jannok Breezesong",  x = 0.564, y = 0.601 }, -- Teldrassil
        { faction = "Alliance", mapID = 89,   name = "Syurna",             x = 0.370, y = 0.219 }, -- Darnassus
        { faction = "Horde",    mapID = 1,    name = "Kaplak",             x = 0.520, y = 0.437 }, -- Durotar
        { faction = "Horde",    mapID = 85,   name = "Shenthul",           x = 0.431, y = 0.537 }, -- Orgrimmar
        { faction = "Horde",    mapID = 18,   name = "Marion Call",        x = 0.618, y = 0.520 }, -- Tirisfal (Brill)
        { faction = "Horde",    mapID = 90,   name = "Gregory Charles",    x = 0.846, y = 0.732 }, -- Undercity
        { faction = "Horde",    mapID = 110,  name = "Zelanis",            x = 0.796, y = 0.520 }, -- Silvermoon
    },
    PRIEST = {
        { faction = "Alliance", mapID = 37,   name = "Priestess Josetta",  x = 0.433, y = 0.657 }, -- Elwynn (Goldshire)
        { faction = "Alliance", mapID = 84,   name = "High Priestess Laurena", x = 0.497, y = 0.449 }, -- Stormwind
        { faction = "Alliance", mapID = 27,   name = "Maxan Anvol",        x = 0.473, y = 0.522 }, -- Dun Morogh
        { faction = "Alliance", mapID = 87,   name = "High Priest Rohan",  x = 0.250, y = 0.082 }, -- Ironforge
        { faction = "Alliance", mapID = 57,   name = "Laurna Morninglight", x = 0.556, y = 0.568 }, -- Teldrassil
        { faction = "Alliance", mapID = 89,   name = "Jandria",            x = 0.379, y = 0.827 }, -- Darnassus
        { faction = "Alliance", mapID = 103,  name = "Caedmos",            x = 0.386, y = 0.510 }, -- Exodar
        { faction = "Horde",    mapID = 1,    name = "Tai'jin",            x = 0.543, y = 0.429 }, -- Durotar
        { faction = "Horde",    mapID = 85,   name = "Ur'kyo",             x = 0.356, y = 0.878 }, -- Orgrimmar
        { faction = "Horde",    mapID = 18,   name = "Dark Cleric Beryl",  x = 0.616, y = 0.522 }, -- Tirisfal (Brill)
        { faction = "Horde",    mapID = 90,   name = "Aelthalyste",        x = 0.491, y = 0.183 }, -- Undercity
        { faction = "Horde",    mapID = 110,  name = "Belestra",           x = 0.554, y = 0.248 }, -- Silvermoon
    },
    SHAMAN = {
        { faction = "Alliance", mapID = 84,   name = "Farseer Umbrua",     x = 0.618, y = 0.838 }, -- Stormwind
        { faction = "Alliance", mapID = 87,   name = "Farseer Javad",      x = 0.552, y = 0.295 }, -- Ironforge
        { faction = "Alliance", mapID = 103,  name = "Farseer Nobundo",    x = 0.312, y = 0.278 }, -- Exodar
        { faction = "Horde",    mapID = 1,    name = "Swart",              x = 0.544, y = 0.426 }, -- Durotar
        { faction = "Horde",    mapID = 85,   name = "Sagorne Creststrider", x = 0.386, y = 0.360 }, -- Orgrimmar
        { faction = "Horde",    mapID = 7,    name = "Narm Skychaser",     x = 0.484, y = 0.592 }, -- Mulgore
        { faction = "Horde",    mapID = 88,   name = "Beram Skychaser",    x = 0.222, y = 0.190 }, -- Thunder Bluff
    },
    MAGE = {
        { faction = "Alliance", mapID = 37,   name = "Zaldimar Wefhellt",  x = 0.433, y = 0.662 }, -- Elwynn (Goldshire)
        { faction = "Alliance", mapID = 84,   name = "Elsharin",           x = 0.369, y = 0.812 }, -- Stormwind
        { faction = "Alliance", mapID = 27,   name = "Magis Sparkmantle",  x = 0.475, y = 0.521 }, -- Dun Morogh
        { faction = "Alliance", mapID = 87,   name = "Dink",               x = 0.271, y = 0.085 }, -- Ironforge
        { faction = "Alliance", mapID = 89,   name = "Mordent Evenshade",  x = 0.404, y = 0.816 }, -- Darnassus
        { faction = "Alliance", mapID = 103,  name = "Edirah",             x = 0.460, y = 0.614 }, -- Exodar
        { faction = "Horde",    mapID = 1,    name = "Un'Thuwa",           x = 0.563, y = 0.751 }, -- Durotar
        { faction = "Horde",    mapID = 85,   name = "Enyo",               x = 0.388, y = 0.857 }, -- Orgrimmar
        { faction = "Horde",    mapID = 18,   name = "Cain Firesong",      x = 0.619, y = 0.525 }, -- Tirisfal (Brill)
        { faction = "Horde",    mapID = 90,   name = "Anastasia Hartwell", x = 0.851, y = 0.100 }, -- Undercity
        { faction = "Horde",    mapID = 110,  name = "Inethven",           x = 0.570, y = 0.210 }, -- Silvermoon
    },
    WARLOCK = {
        { faction = "Alliance", mapID = 37,   name = "Maximillian Crowe",  x = 0.444, y = 0.662 }, -- Elwynn (Goldshire)
        { faction = "Alliance", mapID = 84,   name = "Demisette Cloyce",   x = 0.254, y = 0.782 }, -- Stormwind
        { faction = "Alliance", mapID = 27,   name = "Gimrizz Shadowcog",  x = 0.473, y = 0.537 }, -- Dun Morogh
        { faction = "Alliance", mapID = 87,   name = "Briarthorn",         x = 0.504, y = 0.062 }, -- Ironforge
        { faction = "Horde",    mapID = 1,    name = "Dhugru Gorelust",    x = 0.547, y = 0.415 }, -- Durotar
        { faction = "Horde",    mapID = 85,   name = "Mirket",             x = 0.486, y = 0.470 }, -- Orgrimmar
        { faction = "Horde",    mapID = 18,   name = "Rupert Boch",        x = 0.616, y = 0.524 }, -- Tirisfal (Brill)
        { faction = "Horde",    mapID = 90,   name = "Kaal Soulreaper",    x = 0.862, y = 0.159 }, -- Undercity
        { faction = "Horde",    mapID = 110,  name = "Alamma",             x = 0.744, y = 0.476 }, -- Silvermoon
    },
    DRUID = {
        { faction = "Alliance", mapID = 84,   name = "Celestine of the Harvest", x = 0.576, y = 0.248 }, -- Stormwind
        { faction = "Alliance", mapID = 57,   name = "Kal",                x = 0.559, y = 0.616 }, -- Teldrassil
        { faction = "Alliance", mapID = 89,   name = "Mathrengyl Bearwalker", x = 0.354, y = 0.084 }, -- Darnassus
        { faction = "Horde",    mapID = 85,   name = "Sesebi",             x = 0.350, y = 0.680 }, -- Orgrimmar
        { faction = "Horde",    mapID = 7,    name = "Gennia Runetotem",   x = 0.485, y = 0.596 }, -- Mulgore
        { faction = "Horde",    mapID = 88,   name = "Turak Runetotem",    x = 0.765, y = 0.272 }, -- Thunder Bluff
    },
    MONK = {
        { faction = "Alliance", mapID = 37,   name = "Bao",                x = 0.416, y = 0.654 }, -- Elwynn
        { faction = "Alliance", mapID = 84,   name = "Master Woo Ping",    x = 0.692, y = 0.194 }, -- Stormwind
        { faction = "Alliance", mapID = 87,   name = "Lo",                 x = 0.312, y = 0.228 }, -- Ironforge
        { faction = "Horde",    mapID = 85,   name = "Master Hwang",       x = 0.708, y = 0.494 }, -- Orgrimmar
        { faction = "Horde",    mapID = 88,   name = "Tuu",                x = 0.320, y = 0.652 }, -- Thunder Bluff
        { faction = "Horde",    mapID = 90,   name = "Ting, Strong of Stomach", x = 0.556, y = 0.506 }, -- Undercity
    },
    DEATHKNIGHT = {
        { faction = "Neutral",  mapID = 84,   name = "Stormwind Keep",     x = 0.786, y = 0.456 },
        { faction = "Neutral",  mapID = 85,   name = "Orgrimmar",          x = 0.798, y = 0.314 },
    },
    DEMONHUNTER = {
        { faction = "Alliance", mapID = 84,   name = "Stormwind Keep",     x = 0.786, y = 0.456 },
        { faction = "Horde",    mapID = 85,   name = "Orgrimmar",          x = 0.798, y = 0.314 },
    },
    EVOKER = {
        { faction = "Alliance", mapID = 84,   name = "Stormwind Keep",     x = 0.786, y = 0.456 },
        { faction = "Horde",    mapID = 85,   name = "Orgrimmar",          x = 0.798, y = 0.314 },
    },
}

-- Karakterin sinifina ve tarafina uygun EN YAKIN 1 Class Trainer'i bulur (limit = 1)
local function FindNearestClassTrainer(playerMapID, px, py, mapWidth, mapHeight)
    local okCls, _, classFile = ns:SafeGlobal("UnitClass", "player")
    if not okCls or not ns:IsSafeString(classFile) then
        return nil
    end

    local list = CLASS_TRAINERS[classFile]
    if type(list) ~= "table" or #list == 0 then
        return nil
    end

    local okFac, playerFaction = ns:SafeGlobal("UnitFactionGroup", "player")
    playerFaction = (okFac and ns:IsSafeString(playerFaction)) and playerFaction or nil

    -- Oyuncunun dunya koordinatini al (farkli haritalardaki ayni kita mesafesi icin)
    local pCont, pWorld = nil, nil
    if playerMapID and ns:IsSafeNumber(px) and ns:IsSafeNumber(py) and type(_G.CreateVector2D) == "function" then
        local okP, cont, wPos = ns:TrySafeC("C_Map", "GetWorldPosFromMapPos", playerMapID, _G.CreateVector2D(px, py))
        if okP and cont and wPos then
            pCont, pWorld = cont, wPos
        end
    end

    local best = nil
    local bestDist = math.huge
    local fallbackFirst = nil

    for i = 1, #list do
        local t = list[i]
        if t.faction == "Neutral" or not playerFaction or t.faction == playerFaction then
            if not fallbackFirst then
                fallbackFirst = t
            end

            local dist = nil
            if playerMapID and mapWidth and t.mapID == playerMapID then
                dist = ns:ComputeDistanceAndAngle(px, py, t.x, t.y, mapWidth, mapHeight)
            elseif pCont and pWorld and type(_G.CreateVector2D) == "function" then
                local okT, tCont, tWorld = ns:TrySafeC("C_Map", "GetWorldPosFromMapPos", t.mapID, _G.CreateVector2D(t.x, t.y))
                if okT and tCont and tCont == pCont and tWorld then
                    local dx = (tWorld.x or 0) - (pWorld.x or 0)
                    local dy = (tWorld.y or 0) - (pWorld.y or 0)
                    dist = math.sqrt(dx * dx + dy * dy) * 0.9144
                end
            end

            if dist and dist < bestDist then
                bestDist = dist
                best = t
            end
        end
    end

    local chosen = best or fallbackFirst
    if not chosen then
        return nil
    end

    local zoneName = ns:GetMapName(chosen.mapID) or "Sehir"
    return {
        questID = -(chosen.mapID * 1000 + math.floor(chosen.x * 100)), -- Benzersiz negatif ID (gorevlerle cakismaz)
        title = chosen.name .. " (" .. zoneName .. ")",
        groupType = "trainer",
        isComplete = false,
        isAvailable = false,
        isTrainer = true,
        mapID = chosen.mapID,
        x = chosen.x,
        y = chosen.y,
        dist = (best and bestDist < math.huge) and bestDist or nil,
        hasLocation = true,
        isNearby = false,
        zoneName = zoneName,
        isInCurrentZone = (playerMapID == chosen.mapID),
    }
end

-- Tum gorevleri bulundugun bolge + diger bolgeler seklinde gruplar
local function CollectZoneGroupedQuests(playerMapID, px, py, mapWidth, mapHeight, radius)
    local currentZoneName = (playerMapID and ns:GetMapName(playerMapID))
    if not currentZoneName then
        local okZone, zText = ns:SafeGlobal("GetRealZoneText")
        if okZone and ns:IsSafeString(zText) and zText ~= "" then
            currentZoneName = zText
        else
            currentZoneName = "Mevcut Bolge"
        end
    end

    local foundByID = {}
    local currentZoneGroups = {
        completed = {},
        main = {},
        side = {},
        available = {},
    }
    local otherZoneBuckets = {}
    local otherZoneOrder = {}

    if playerMapID and lastRequestedQuestLineMap ~= playerMapID then
        lastRequestedQuestLineMap = playerMapID
        ns:TrySafeC("C_QuestLine", "RequestQuestLinesForMap", playerMapID)
    end

    local function ComputeDist(qMapID, tx, ty)
        if playerMapID and mapWidth and qMapID == playerMapID and ns:IsSafeNumber(tx) and ns:IsSafeNumber(ty) and (tx > 0 or ty > 0) then
            return ns:ComputeDistanceAndAngle(px, py, tx, ty, mapWidth, mapHeight)
        end
        return nil
    end

    local function FormatQuestLevelTag(level)
        local db = ns.db or ns.DEFAULTS
        if not db.showQuestLevel or not ns:IsSafeNumber(level) or level <= 0 then
            return nil
        end
        local r, g, b = 1.0, 0.85, 0.20
        local okCol, col = ns:SafeGlobal("GetQuestDifficultyColor", level)
        if okCol and type(col) == "table" and ns:IsSafeNumber(col.r) and ns:IsSafeNumber(col.g) and ns:IsSafeNumber(col.b) then
            r, g, b = col.r, col.g, col.b
        end
        local rByte = math.max(0, math.min(255, math.floor(r * 255)))
        local gByte = math.max(0, math.min(255, math.floor(g * 255)))
        local bByte = math.max(0, math.min(255, math.floor(b * 255)))
        return string.format("|cff%02x%02x%02x[%d]|r", rByte, gByte, bByte, level)
    end

    local function AddItem(questID, groupType, title, qMapID, tx, ty, headerZoneName, questLevel, suggestedGroup, rawQuestInfo)
        if not ns:IsSafeNumber(questID) or foundByID[questID] then
            return
        end
        foundByID[questID] = true

        title = ns:GetQuestTitle(questID, title)

        local dist = ComputeDist(qMapID, tx, ty)
        local hasLoc = (ns:IsSafeNumber(qMapID) and ns:IsSafeNumber(tx) and ns:IsSafeNumber(ty) and (tx > 0 or ty > 0))
        local isNearby = (dist ~= nil and dist <= radius)

        -- Gorevin bolge adini belirle
        local mapZone = qMapID and ns:GetMapName(qMapID)
        local zoneName = mapZone or headerZoneName or currentZoneName

        local isInCurrentZone = false
        if playerMapID and qMapID == playerMapID then
            isInCurrentZone = true
        elseif zoneName == currentZoneName then
            isInCurrentZone = true
        end

        local isMain = ns:IsMainQuest(questID, rawQuestInfo, qMapID or playerMapID)

        local spLink, spIcon = GetQuestSpecialItem(questID)

        local entry = {
            questID = questID,
            title = title,
            groupType = groupType,
            isMain = isMain,
            isComplete = (groupType == "completed"),
            isAvailable = (groupType == "available"),
            mapID = qMapID,
            x = tx,
            y = ty,
            dist = dist,
            hasLocation = hasLoc,
            isNearby = isNearby,
            zoneName = zoneName,
            isInCurrentZone = isInCurrentZone,
            questLevel = questLevel,
            levelTag = FormatQuestLevelTag(questLevel),
            specialItemLink = spLink,
            specialItemIcon = spIcon,
            difficultyTag = ns.Comfort and ns.Comfort:GetQuestDifficultyTag(questID, suggestedGroup) or nil,
            isDroppable = ns.Comfort and ns.Comfort:IsQuestDroppable(questID, dist, isInCurrentZone, groupType == "completed") or false,
        }

        if isInCurrentZone then
            if groupType == "active" then
                table.insert(isMain and currentZoneGroups.main or currentZoneGroups.side, entry)
            else
                table.insert(currentZoneGroups[groupType], entry)
            end
        else
            if not otherZoneBuckets[zoneName] then
                otherZoneBuckets[zoneName] = {}
                table.insert(otherZoneOrder, zoneName)
            end
            table.insert(otherZoneBuckets[zoneName], entry)
        end
    end

    -- 1) Gorev gunlugundeki TUM yapilmakta olan ve tamamlanan gorevler (bolge basliklariyla birlikte)
    local okNum, numEntries = ns:TrySafeC("C_QuestLog", "GetNumQuestLogEntries")
    if okNum and ns:IsSafeNumber(numEntries) then
        local currentHeaderName = nil
        for idx = 1, numEntries do
            local okInfo, info = ns:TrySafeC("C_QuestLog", "GetInfo", idx)
            if okInfo and type(info) == "table" then
                if info.isHeader then
                    if ns:IsSafeString(info.title) and info.title ~= "" then
                        currentHeaderName = info.title
                    end
                elseif not info.isHidden and ns:IsSafeNumber(info.questID) then
                    local qid = info.questID
                    local okComp, isComplete = ns:TrySafeC("C_QuestLog", "IsComplete", qid)
                    local grp = (okComp and isComplete == true) and "completed" or "active"
                    local loc = ns:GetQuestLocation(qid)
                    if loc then
                        AddItem(qid, grp, info.title or loc.title, loc.mapID, loc.x, loc.y, currentHeaderName, info.level, info.suggestedGroup, info)
                    else
                        AddItem(qid, grp, info.title, nil, nil, nil, currentHeaderName, info.level, info.suggestedGroup, info)
                    end
                end
            end
        end
    end

    -- 2) Mevcut haritadaki gorev POI'leri
    if playerMapID then
        local okOnMap, questsOnMap = ns:SafeC("C_QuestLog", "GetQuestsOnMap", playerMapID)
        if okOnMap and type(questsOnMap) == "table" then
            for i = 1, #questsOnMap do
                local info = questsOnMap[i]
                if type(info) == "table" and ns:IsSafeNumber(info.questID) and not foundByID[info.questID] then
                    local okOn, isOn = ns:TrySafeC("C_QuestLog", "IsOnQuest", info.questID)
                    local okComp, isComp = ns:TrySafeC("C_QuestLog", "IsComplete", info.questID)
                    local grp = "available"
                    if okOn and isOn == true then
                        grp = (okComp and isComp == true) and "completed" or "active"
                    end
                    AddItem(info.questID, grp, nil, playerMapID, info.x, info.y, currentZoneName)
                end
            end
        end

        -- 3) Mevcut haritada alinmayan gorevler (C_QuestLine.GetAvailableQuestLines)
        local okLines, questLines = ns:TrySafeC("C_QuestLine", "GetAvailableQuestLines", playerMapID)
        if okLines and type(questLines) == "table" then
            for i = 1, #questLines do
                local ql = questLines[i]
                if type(ql) == "table" and not ql.isHidden and ns:IsSafeNumber(ql.questID) and not foundByID[ql.questID] then
                    local okDone, isDone = ns:TrySafeC("C_QuestLog", "IsQuestFlaggedCompleted", ql.questID)
                    local okOn, isOn = ns:TrySafeC("C_QuestLog", "IsOnQuest", ql.questID)
                    if not (okDone and isDone == true) and not (okOn and isOn == true) then
                        AddItem(ql.questID, "available", ql.questName, playerMapID, ql.x, ql.y, currentZoneName)
                    end
                end
            end
        end
    end

    local function SortItems(a, b)
        if a.isMain ~= b.isMain then
            return a.isMain == true
        end
        local da = a.dist or math.huge
        local dbVal = b.dist or math.huge
        if da ~= dbVal then
            return da < dbVal
        end
        if a.isComplete ~= b.isComplete then
            return a.isComplete
        end
        return (a.title or "") < (b.title or "")
    end

    table.sort(currentZoneGroups.completed, SortItems)
    table.sort(currentZoneGroups.main, SortItems)
    table.sort(currentZoneGroups.side, SortItems)
    table.sort(currentZoneGroups.available, SortItems)
    table.sort(otherZoneOrder)
    for i = 1, #otherZoneOrder do
        table.sort(otherZoneBuckets[otherZoneOrder[i]], SortItems)
    end

    -- Render edilecek bolum listesini olustur (HER GOREV LISTEDE YALNIZCA 1 KEZ GOSTERILIR)
    local sections = {}
    local shownQuestIDs = {}
    local db = ns.db or ns.DEFAULTS

    local function TakeUniqueItems(rawList, maxCount)
        local unique = {}
        for i = 1, #rawList do
            local it = rawList[i]
            local qid = it.questID
            if not qid or not shownQuestIDs[qid] then
                if qid then
                    shownQuestIDs[qid] = true
                end
                table.insert(unique, it)
                if maxCount and #unique >= maxCount then
                    break
                end
            end
        end
        return unique
    end

    -- 1) Levelling ile Devam: Yalnizca en oncelikli 3 oneri (+ varsa Bolge Onerisi)
    if db.levelingMode and ns.SmartQuest and playerMapID and mapWidth then
        local candidates = ns.SmartQuest:EvaluateAllCandidates(nil)
        local lvlItems = {}
        if ns.Comfort then
            local nextZone = ns.Comfort:GetRecommendedNextZone(playerMapID)
            if nextZone then
                table.insert(lvlItems, nextZone)
            end
        end
        local added = 0
        for i = 1, #candidates do
            if added >= 3 then break end
            local c = candidates[i]
            if not shownQuestIDs[c.questID] then
                shownQuestIDs[c.questID] = true
                added = added + 1
                local actionTag = c.isAvailable and "|cff33ccff[AL!]|r "
                    or (c.isComplete and "|cff33ff66[Teslim]|r " or "|cffffd100[YAP]|r ")
                table.insert(lvlItems, {
                    questID = c.questID,
                    title = actionTag .. c.title,
                    groupType = c.isAvailable and "available" or (c.isComplete and "completed" or "active"),
                    isMain = c.isMain,
                    isComplete = c.isComplete,
                    isAvailable = c.isAvailable,
                    mapID = c.mapID,
                    x = c.x,
                    y = c.y,
                    dist = c.dist,
                    hasLocation = true,
                    isNearby = (c.dist <= radius),
                    zoneName = currentZoneName,
                    isInCurrentZone = true,
                    difficultyTag = ns.Comfort and ns.Comfort:GetQuestDifficultyTag(c.questID, nil) or nil,
                    isDroppable = false,
                })
            end
        end
        if #lvlItems > 0 then
            table.insert(sections, {
                key = "leveling_plan",
                label = "Levelling ile Devam",
                color = "|cff44ffaa",
                bgR = 0.05, bgG = 0.28, bgB = 0.20,
                items = lvlItems,
            })
        end
    end

    -- 2) Birlikte yapilabilecek gorevler grubu (yalnizca yukarida gosterilmemislerden >=2 varsa)
    if db.showClusters and ns.SmartQuest and playerMapID and mapWidth then
        local clusters = ns.SmartQuest:GetCurrentMapClusters()
        for c = 1, #clusters do
            local cl = clusters[c]
            local clusterCandidates = {}
            for m = 1, #cl.members do
                local mem = cl.members[m]
                if not shownQuestIDs[mem.questID] then
                    table.insert(clusterCandidates, {
                        questID = mem.questID,
                        title = mem.title,
                        groupType = mem.isComplete and "completed" or "active",
                        isMain = ns:IsMainQuest(mem.questID, nil, playerMapID),
                        isComplete = mem.isComplete,
                        isAvailable = false,
                        mapID = mem.mapID,
                        x = mem.x,
                        y = mem.y,
                        dist = mem.dist,
                        hasLocation = true,
                        isNearby = (mem.dist <= radius),
                        zoneName = currentZoneName,
                        isInCurrentZone = true,
                        difficultyTag = ns.Comfort and ns.Comfort:GetQuestDifficultyTag(mem.questID, nil) or nil,
                        isDroppable = false,
                    })
                end
            end
            if #clusterCandidates >= 2 then
                local taken = TakeUniqueItems(clusterCandidates)
                table.insert(sections, {
                    key = "cluster_" .. c,
                    label = string.format("Bu bolgede %d gorev birlikte yapilabilir", #taken),
                    color = "|cff55ffcc",
                    bgR = 0.06, bgG = 0.24, bgB = 0.22,
                    items = taken,
                })
            end
        end
    end

    -- 0) Yakindaki Yuksek XP'li Alinabilir Gorevler ("Bu gorevi al!")
    if playerMapID and mapWidth and type(ns.GetNearbyHighXPQuests) == "function" then
        local highXP = ns:GetNearbyHighXPQuests(playerMapID, px, py, mapWidth, mapHeight, math.max(260, radius))
        if #highXP > 0 then
            local recItems = {}
            for i = 1, math.min(#highXP, 4) do
                local hq = highXP[i]
                if not shownQuestIDs[hq.questID] then
                    shownQuestIDs[hq.questID] = true
                    table.insert(recItems, {
                        questID = hq.questID,
                        title = hq.title,
                        groupType = "available",
                        isMain = false,
                        isComplete = false,
                        isAvailable = true,
                        isHighXP = true,
                        rewardXP = hq.xp,
                        npcName = hq.npcName,
                        mapID = hq.mapID,
                        x = hq.x,
                        y = hq.y,
                        dist = hq.dist,
                        hasLocation = true,
                        isNearby = true,
                        zoneName = currentZoneName,
                        isInCurrentZone = true,
                        questLevel = hq.questLevel,
                    })
                end
            end
            if #recItems > 0 then
                table.insert(sections, {
                    key = "nearby_high_xp",
                    label = "Bu Gorevleri Al! (Yuksek XP)",
                    color = "|cffffd233",
                    bgR = 0.0, bgG = 0.0, bgB = 0.0,
                    items = recItems,
                })
            end
        end
    end

    -- 3) Bulunulan sehir/bolgedeki tum gorevleri TEK baslik (orn. "Westfall") altinda topla
    -- Once tamamlananlar (yesil), sonra ana gorevler, sonra yan gorevler
    local remCompleted = TakeUniqueItems(currentZoneGroups.completed)
    local remMain = TakeUniqueItems(currentZoneGroups.main)
    local remSide = TakeUniqueItems(currentZoneGroups.side)
    local curZoneAll = {}
    for i = 1, #remCompleted do table.insert(curZoneAll, remCompleted[i]) end
    for i = 1, #remMain do table.insert(curZoneAll, remMain[i]) end
    for i = 1, #remSide do table.insert(curZoneAll, remSide[i]) end

    if #curZoneAll > 0 then
        table.insert(sections, {
            key = "cur_zone_" .. currentZoneName,
            label = currentZoneName,
            color = "|cfff5e6c0",
            bgR = 0.0, bgG = 0.0, bgB = 0.0,
            items = curZoneAll,
        })
    end
    local remAvail = TakeUniqueItems(currentZoneGroups.available)
    if #remAvail > 0 then
        table.insert(sections, {
            key = "cur_available",
            label = currentZoneName .. " - Alinmayan",
            color = "|cff33ccff",
            bgR = 0.06, bgG = 0.18, bgB = 0.26,
            items = remAvail,
        })
    end

    -- 4) Sinifa uygun EN YAKIN 1 Class Trainer (limit = 1)
    local nearestTrainer = FindNearestClassTrainer(playerMapID, px, py, mapWidth, mapHeight)
    if nearestTrainer then
        table.insert(sections, {
            key = "nearest_trainer",
            label = "En Yakin Sinif Egitmeni",
            color = "|cffff88ff",
            bgR = 0.22, bgG = 0.08, bgB = 0.26,
            items = { nearestTrainer },
        })
    end

    -- 5) En Yakin Hizmetler (Satici, Posta, Han, Ucus Noktasi)
    if ns.Comfort then
        local services = ns.Comfort:GetNearestServices(playerMapID, px, py, mapWidth, mapHeight)
        if #services > 0 then
            table.insert(sections, {
                key = "nearest_services",
                label = "En Yakin Hizmetler",
                color = "|cff88ccff",
                bgR = 0.08, bgG = 0.16, bgB = 0.26,
                items = services,
            })
        end
    end

    -- 6) Diger bolgelerdeki gorevler (tekrarsiz)
    for i = 1, #otherZoneOrder do
        local zName = otherZoneOrder[i]
        local uniqueOther = TakeUniqueItems(otherZoneBuckets[zName])
        if #uniqueOther > 0 then
            table.insert(sections, {
                key = "zone_" .. zName,
                label = zName,
                color = "|cffb8c4e0",
                bgR = 0.14, bgG = 0.16, bgB = 0.24,
                items = uniqueOther,
            })
        end
    end

    -- Faz 4: Arama filtresi aktifse sadece eslesen gorevleri/bolgeleri goster
    if searchFilterText ~= "" then
        local filteredSections = {}
        for i = 1, #sections do
            local sec = sections[i]
            local matched = {}
            local secMatch = string.lower(sec.label or ""):find(searchFilterText, 1, true) ~= nil
            for j = 1, #sec.items do
                local it = sec.items[j]
                local tMatch = string.lower(it.title or ""):find(searchFilterText, 1, true) ~= nil
                local zMatch = string.lower(it.zoneName or ""):find(searchFilterText, 1, true) ~= nil
                if secMatch or tMatch or zMatch then
                    table.insert(matched, it)
                end
            end
            if #matched > 0 then
                table.insert(filteredSections, {
                    key = sec.key,
                    label = sec.label,
                    color = sec.color,
                    bgR = sec.bgR, bgG = sec.bgG, bgB = sec.bgB,
                    items = matched,
                })
            end
        end
        sections = filteredSections
    end

    return currentZoneName, sections
end

function Nearby:ScanOnce()
    if not nearbyFrame or not scrollChild then
        return
    end

    local db = ns.db or ns.DEFAULTS
    if db.enableQuestModule == false or db.showQuestList == false then
        if not ns:IsInCombat() and nearbyFrame:IsShown() then
            nearbyFrame:Hide()
        end
        return
    end

    if nearbyFrame.langTxt then
        local isEN = (db.questLang == "en")
        nearbyFrame.langTxt:SetText(isEN and "EN" or "TR")
        if isEN then
            nearbyFrame.langTxt:SetTextColor(0.45, 0.86, 1.0)
        else
            nearbyFrame.langTxt:SetTextColor(1.0, 0.86, 0.30)
        end
    end

    if ns:IsInCombat() then
        return
    end

    if db.panelCollapsed then
        if not nearbyFrame:IsShown() then
            nearbyFrame:Show()
        end
        return
    end

    local playerMapID, px, py, mapWidth, mapHeight = ns:GetPlayerPosition()
    local radius = db.nearbyRadius or 150

    local currentZoneName, sections = CollectZoneGroupedQuests(playerMapID, px, py, mapWidth, mapHeight, radius)
    local headerText = currentZoneName
    if ns.Comfort then
        local zDone, zTotal = ns.Comfort:GetZoneProgress(playerMapID, currentZoneName)
        if zDone and zTotal and zTotal > 0 then
            headerText = string.format("%s (%d/%d)", currentZoneName, zDone, zTotal)
        end
        local logCount, logCap = ns.Comfort:GetQuestLogUsage()
        local warnT = db.questLogWarnThreshold or 22
        if logCount >= warnT then
            nearbyFrame.radiusLabel:SetText(string.format("|cffff5555%d/%d|r", logCount, logCap))
        else
            nearbyFrame.radiusLabel:SetText(string.format("%d/%d", logCount, logCap))
        end
    else
        nearbyFrame.radiusLabel:SetText(string.format("<=%dm", radius))
    end
    nearbyFrame.header:SetText(headerText)

    if #sections == 0 then
        for i = 1, #slotPool do
            slotPool[i].questID = nil
            slotPool[i].isGroupHeader = false
            slotPool[i]:Hide()
        end
        scrollChild:SetHeight(1)
        if not nearbyFrame:IsShown() then
            nearbyFrame:Show()
        end
        return
    end

    local slotIdx = 1
    local yCursor = 0

    for s = 1, #sections do
        local sec = sections[s]
        local items = sec.items
        local isCollapsed = collapsedGroups[sec.key] and true or false

        local hSlot = GetSlot(slotIdx)
        slotIdx = slotIdx + 1

        hSlot.isGroupHeader = true
        hSlot.groupKey = sec.key
        hSlot.questID = nil
        hSlot.fallbackLoc = nil
        hSlot:SetHeight(20)
        hSlot:ClearAllPoints()
        hSlot:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 0, -yCursor)
        hSlot.bg:SetColorTexture(0, 0, 0, 0)
        hSlot.highlightTex:SetAlpha(0.25)
        hSlot.statusCircle:Hide()
        hSlot.itemBtn:Hide()
        hSlot.minusBtn:Hide()
        for k = 1, MAX_OBJECTIVE_SUBLINES do hSlot.objLines[k]:Hide() end

        hSlot.titleText:ClearAllPoints()
        hSlot.titleText:SetPoint("LEFT", hSlot, "LEFT", 2, 0)
        hSlot.titleText:SetPoint("RIGHT", hSlot, "RIGHT", -4, 0)
        hSlot.titleText:SetFont("Fonts\\ARIALN.TTF", 13, "")
        hSlot.titleText:SetTextColor(0.96, 0.90, 0.75)
        local plusSuffix = isCollapsed and " |cffd6c7a1+|r" or ""
        hSlot.titleText:SetText(sec.label .. plusSuffix)
        hSlot.distText:SetText("")
        hSlot:Show()

        yCursor = yCursor + 20

        if not isCollapsed then
            for i = 1, #items do
                local item = items[i]
                local rSlot = GetSlot(slotIdx)
                slotIdx = slotIdx + 1

                rSlot.isGroupHeader = false
                rSlot.groupKey = nil
                rSlot.questID = item.questID
                rSlot.questTitle = item.title
                rSlot.zoneName = item.zoneName
                rSlot.groupType = item.groupType
                rSlot.isMain = item.isMain
                rSlot.isComplete = item.isComplete
                rSlot.hasLocation = item.hasLocation
                rSlot.fallbackLoc = item.hasLocation and {
                    questID = item.questID,
                    mapID = item.mapID,
                    x = item.x,
                    y = item.y,
                    title = item.title,
                    zoneName = item.zoneName,
                    isComplete = item.isComplete,
                    isAvailable = item.isAvailable,
                    isTrainer = item.isTrainer,
                } or nil

                local isActiveTarget = (ns.activeQuestID == item.questID)
                if isActiveTarget then
                    rSlot.bg:SetColorTexture(0.10, 0.36, 0.20, 0.24)
                else
                    rSlot.bg:SetColorTexture(0.0, 0.0, 0.0, 0.0)
                end
                rSlot.highlightTex:SetAlpha(1)

                -- 1) Sol net WoW gorev ikonu (? teslim / ! alinabilir / el-kilic aktif)
                rSlot.statusCircle:Show()
                if item.isComplete then
                    rSlot.statusCircle.icon:SetTexture("Interface\\GossipFrame\\ActiveQuestIcon")
                    rSlot.statusCircle.icon:SetVertexColor(1.0, 1.0, 1.0, 1.0)
                elseif item.isAvailable then
                    rSlot.statusCircle.icon:SetTexture("Interface\\GossipFrame\\AvailableQuestIcon")
                    rSlot.statusCircle.icon:SetVertexColor(1.0, 1.0, 1.0, 1.0)
                else
                    local isLoot = false
                    if ns:IsSafeNumber(item.questID) and item.questID > 0 then
                        local okObj, objs = ns:TrySafeC("C_QuestLog", "GetQuestObjectives", item.questID)
                        if okObj and type(objs) == "table" then
                            for oi = 1, #objs do
                                local o = objs[oi]
                                if type(o) == "table" and not o.finished and (o.type == "item" or o.type == "object") then
                                    isLoot = true
                                    break
                                end
                            end
                        end
                    end
                    rSlot.statusCircle.icon:SetTexture(isLoot and "Interface\\Cursor\\Pickup" or "Interface\\Cursor\\Attack")
                    rSlot.statusCircle.icon:SetVertexColor(1.0, 1.0, 1.0, 1.0)
                end

                -- 2) Gorev esyasi ikonu (22x22) VEYA kucuk kirmizi [-] kutusu
                local hasSpecialItem = (item.specialItemLink and item.specialItemIcon) and true or false
                if hasSpecialItem then
                    rSlot.minusBtn:Hide()
                    rSlot.itemBtn.itemLink = item.specialItemLink
                    rSlot.itemBtn.icon:SetTexture(item.specialItemIcon)
                    local itemID = item.specialItemLink:match("item:(%d+)")
                    if itemID then
                        rSlot.itemBtn:SetAttribute("type", "item")
                        rSlot.itemBtn:SetAttribute("item", "item:" .. itemID)
                    end
                    rSlot.itemBtn:Show()
                else
                    rSlot.itemBtn:Hide()
                    rSlot.minusBtn.txt:SetText(collapsedQuests[item.questID] and "+" or "-")
                    rSlot.minusBtn:Show()
                end

                -- 3) Baslik: [Lv] [Grup/Zindan] Gorev Adi (Tamamlananlar YESIL, digerleri zorluk renginde)
                local titleLeftX = hasSpecialItem and 46 or 38
                rSlot.titleText:ClearAllPoints()
                rSlot.titleText:SetPoint("TOPLEFT", rSlot, "TOPLEFT", titleLeftX, -2)
                rSlot.titleText:SetPoint("TOPRIGHT", rSlot, "TOPRIGHT", -6, -2)
                rSlot.titleText:SetFont("Fonts\\ARIALN.TTF", 12, "")

                if item.isComplete then
                    rSlot.titleText:SetTextColor(0.26, 0.98, 0.36)
                else
                    local dr, dg, dbCol = GetQuestDifficultyRGB(item.questLevel)
                    rSlot.titleText:SetTextColor(dr, dg, dbCol)
                end
                local lvPrefix = (ns:IsSafeNumber(item.questLevel) and item.questLevel > 0) and string.format("[%d] ", item.questLevel) or ""
                local diffTag = (item.difficultyTag and item.difficultyTag ~= "") and ("|cffff7733" .. item.difficultyTag .. "|r ") or ""
                rSlot.titleText:SetText(lvPrefix .. diffTag .. (item.title or ""))
                rSlot.distText:SetText("")

                -- 5) Alt satirlar: Gorev Tamamlandi! veya hedef ilerleme satirlari
                local subLinesShown = 0
                local subLeftX = hasSpecialItem and 48 or 42
                if not collapsedQuests[item.questID] then
                    if item.isComplete then
                        subLinesShown = 1
                        local ol = rSlot.objLines[1]
                        ol:ClearAllPoints()
                        ol:SetPoint("TOPLEFT", rSlot, "TOPLEFT", subLeftX, -17)
                        ol:SetPoint("TOPRIGHT", rSlot, "TOPRIGHT", -22, -17)
                        ol:SetTextColor(0.20, 0.95, 0.28)
                        ol:SetText("Görev Tamamlandı!")
                        ol:Show()
                    elseif item.isAvailable then
                        subLinesShown = 1
                        local ol = rSlot.objLines[1]
                        ol:ClearAllPoints()
                        ol:SetPoint("TOPLEFT", rSlot, "TOPLEFT", subLeftX, -17)
                        ol:SetPoint("TOPRIGHT", rSlot, "TOPRIGHT", -6, -17)
                        if item.isHighXP and item.rewardXP then
                            ol:SetTextColor(1.0, 0.86, 0.28)
                            local npcSuffix = (item.npcName and item.npcName ~= "") and (" • " .. item.npcName) or ""
                            ol:SetText(string.format("Bu görevi al! (+%d XP • %d m%s)", item.rewardXP, math.floor((item.dist or 0) + 0.5), npcSuffix))
                        else
                            ol:SetTextColor(0.45, 0.85, 1.0)
                            if item.dist then
                                ol:SetText(string.format("Alınabilir Görev (%d m)", math.floor(item.dist + 0.5)))
                            else
                                ol:SetText("Alınabilir Görev")
                            end
                        end
                        ol:Show()
                    elseif ns:IsSafeNumber(item.questID) and item.questID > 0 then
                        local okObj, objectives = ns:TrySafeC("C_QuestLog", "GetQuestObjectives", item.questID)
                        if okObj and type(objectives) == "table" then
                            for oi = 1, #objectives do
                                if subLinesShown >= MAX_OBJECTIVE_SUBLINES then break end
                                local obj = objectives[oi]
                                if type(obj) == "table" and ns:IsSafeString(obj.text) and obj.text ~= "" then
                                    subLinesShown = subLinesShown + 1
                                    local ol = rSlot.objLines[subLinesShown]
                                    ol:ClearAllPoints()
                                    ol:SetPoint("TOPLEFT", rSlot, "TOPLEFT", subLeftX, -(17 + (subLinesShown - 1) * 14))
                                    ol:SetPoint("TOPRIGHT", rSlot, "TOPRIGHT", -22, -(17 + (subLinesShown - 1) * 14))
                                    if obj.finished then
                                        ol:SetTextColor(0.30, 0.95, 0.38)
                                    else
                                        ol:SetTextColor(0.92, 0.92, 0.90)
                                    end
                                    ol:SetText(obj.text)
                                    ol:Show()
                                end
                            end
                        end
                    end
                end

                for k = subLinesShown + 1, MAX_OBJECTIVE_SUBLINES do
                    rSlot.objLines[k]:Hide()
                end

                local calcHeight = 18 + subLinesShown * 14 + 3
                if hasSpecialItem and calcHeight < 28 then
                    calcHeight = 28
                end
                rSlot:SetHeight(calcHeight)
                rSlot:ClearAllPoints()
                rSlot:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 0, -yCursor)
                rSlot:Show()

                if item.isNearby and not notifiedQuests[item.questID] then
                    notifiedQuests[item.questID] = true
                    TriggerFirstApproachAlert(rSlot)
                end

                yCursor = yCursor + calcHeight + 2
            end
        end

        yCursor = yCursor + 4
    end

    for i = slotIdx, #slotPool do
        slotPool[i].questID = nil
        slotPool[i].isGroupHeader = false
        slotPool[i]:Hide()
    end

    scrollChild:SetHeight(math.max(1, yCursor))
    scrollChild:SetWidth(CONTENT_WIDTH)

    if not nearbyFrame:IsShown() then
        nearbyFrame:Show()
    end
end

-- XP, Level ve Meslek degisikliklerini aninda yansitan hafif event cercevesi
local statusEventFrame = CreateFrame("Frame", "QuestGoToZStatusEventFrame")
statusEventFrame:RegisterEvent("PLAYER_XP_UPDATE")
statusEventFrame:RegisterEvent("PLAYER_LEVEL_UP")
statusEventFrame:RegisterEvent("UPDATE_EXHAUSTION")
statusEventFrame:RegisterEvent("SKILL_LINES_CHANGED")
statusEventFrame:RegisterEvent("CHAT_MSG_SKILL")
statusEventFrame:SetScript("OnEvent", function(_, event, arg1)
    if event == "PLAYER_LEVEL_UP" then
        local newLevel = ns:IsSafeNumber(arg1) and arg1 or nil
        pcall(Nearby.UpdateStatusBar, Nearby, newLevel)
        ns:TrySafeC("C_Timer", "After", 0.3, function()
            pcall(Nearby.UpdateStatusBar, Nearby)
        end)
    else
        pcall(Nearby.UpdateStatusBar, Nearby)
    end
end)

function Nearby:StartTicker()
    if scanTicker then
        return
    end
    local ok, ticker = ns:SafeC("C_Timer", "NewTicker", 1.0, function()
        Nearby:ScanOnce()
    end)
    if ok and ticker then
        scanTicker = ticker
    end
end

ns:RegisterCallback("PLAYER_LOGIN", function()
    CreateNearbyFrame()
    Nearby:StartTicker()
    Nearby:ScanOnce()
end)

ns:RegisterCallback("CONFIG_CHANGED", function()
    Nearby:UpdateLockState()
    Nearby:ApplyAppearance()
    Nearby:ScanOnce()
end)

ns:RegisterCallback("TARGET_CHANGED", function()
    Nearby:ScanOnce()
end)

ns:RegisterCallback("QUEST_LOG_UPDATE", function()
    Nearby:ScanOnce()
end)

ns:RegisterCallback("ZONE_CHANGED_NEW_AREA", function()
    lastRequestedQuestLineMap = nil
    Nearby:ScanOnce()
end)

ns:RegisterCallback("QUESTLINE_UPDATE", function()
    Nearby:ScanOnce()
end)

ns:RegisterCallback("QUEST_TURNED_IN", function(questID)
    if questID then
        notifiedQuests[questID] = nil
    end
end)

ns:RegisterCallback("QUEST_REMOVED", function(questID)
    if questID then
        notifiedQuests[questID] = nil
    end
end)
