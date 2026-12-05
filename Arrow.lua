local _, ns = ...

local Arrow = {}
ns.Arrow = Arrow

local arrowFrame = nil
local minimapOverlay = nil
local worldMapGuide = nil
local updateTicker = nil

-- Modern nokta-yol ve Questie tarzi minimap ikon + NPC Ping durumu
local MINIMAP_ROUTE_DOTS = 16
local WORLDMAP_ROUTE_DOTS = 32
local MAX_MINIMAP_SEGS = 40
local MAX_WORLDMAP_SEGS = 72
local MAX_MINIMAP_PINS = 36
local minimapPins = {}
local lastMinimapPinRefresh = 0
local cachedMinimapPoints = nil
local cachedMinimapMapID = nil

local activePing = nil -- { mapID, x, y, title, kind, startedAt, duration }
local PING_DURATION = 5.5

-- Dairesel minimap sinirina segment kirpma (A* cok segmentli yollar disari tasmaz)
local function ClipSegmentToCircle(x1, y1, x2, y2, R)
    local dx, dy = x2 - x1, y2 - y1
    local a = dx * dx + dy * dy
    if a < 0.0001 then
        if (x1 * x1 + y1 * y1) <= R * R then
            return x1, y1, x2, y2
        end
        return nil
    end
    local b = 2 * (x1 * dx + y1 * dy)
    local c = x1 * x1 + y1 * y1 - R * R
    local disc = b * b - 4 * a * c
    if disc < 0 then
        return nil
    end
    local sq = math.sqrt(disc)
    local t1 = (-b - sq) / (2 * a)
    local t2 = (-b + sq) / (2 * a)
    local tMin = math.max(0, t1)
    local tMax = math.min(1, t2)
    if tMin >= tMax then
        return nil
    end
    return x1 + tMin * dx, y1 + tMin * dy, x1 + tMax * dx, y1 + tMax * dy
end

-- Cok segmentli polyline boyunca t in [0..1] konumunu ornekler
local function SamplePolyline(pts, cumLens, totalLen, t)
    if not pts or #pts < 2 or totalLen <= 0 then return nil, nil end
    local targetD = t * totalLen
    for i = 1, #pts - 1 do
        local s0 = cumLens[i]
        local s1 = cumLens[i + 1]
        if targetD <= s1 or i == #pts - 1 then
            local segLen = s1 - s0
            local u = (segLen > 0.0001) and ((targetD - s0) / segLen) or 0
            u = math.max(0, math.min(1, u))
            return pts[i].x + (pts[i + 1].x - pts[i].x) * u,
                   pts[i].y + (pts[i + 1].y - pts[i].y) * u
        end
    end
    return pts[#pts].x, pts[#pts].y
end

-- C_Minimap.GetViewRadius yoksa kullanilacak yedek yaricaplar (yarda)
local MINIMAP_RADIUS_OUTDOOR = { [0] = 233.33, [1] = 200.0, [2] = 166.67, [3] = 133.33, [4] = 100.0, [5] = 66.67 }
local MINIMAP_RADIUS_INDOOR  = { [0] = 150.0,  [1] = 120.0, [2] = 90.0,   [3] = 60.0,   [4] = 40.0,  [5] = 25.0 }

local function SaveArrowPosition(frame)
    if not ns.db or not frame then
        return
    end
    local point, _, relativePoint, x, y = frame:GetPoint(1)
    if point then
        ns.db.arrowPos = {
            point = point,
            relativePoint = relativePoint or point,
            x = math.floor((x or 0) + 0.5),
            y = math.floor((y or 0) + 0.5),
        }
    end
end

function Arrow:ApplyPosition()
    if not arrowFrame or ns:IsInCombat() then
        return
    end
    local pos = (ns.db and ns.db.arrowPos) or ns.DEFAULTS.arrowPos
    arrowFrame:ClearAllPoints()
    arrowFrame:SetPoint(pos.point, UIParent, pos.relativePoint, pos.x, pos.y)
end

function Arrow:UpdateLockState()
    if not arrowFrame or ns:IsInCombat() then
        return
    end
    local locked = ns.db and ns.db.locked
    arrowFrame:EnableMouse(not locked)
    arrowFrame:SetMovable(not locked)
end

-- Minimap gorunum yaricapini (yarda) dondurur
local function GetMinimapViewRadius()
    local okRad, rad = ns:TrySafeC("C_Minimap", "GetViewRadius")
    if okRad and ns:IsSafeNumber(rad) and rad > 0 then
        return rad
    end
    local zoom = (Minimap and type(Minimap.GetZoom) == "function") and Minimap:GetZoom() or 0
    local okCvar, indoor = ns:SafeGlobal("GetCVar", "minimapZoom")
    local isIndoor = (okCvar and indoor and tonumber(indoor) == zoom)
    local tbl = isIndoor and MINIMAP_RADIUS_INDOOR or MINIMAP_RADIUS_OUTDOOR
    return tbl[zoom] or 166.67
end

-- Minimap uzerinde hedefe dogru yesil yon cizgisi ve hedef halkasi olusturur
local function CreateMinimapOverlay()
    if minimapOverlay or not Minimap then
        return minimapOverlay
    end

    local f = CreateFrame("Frame", "QuestGoToZMinimapOverlay", Minimap)
    f:SetAllPoints(Minimap)
    f:SetFrameLevel((Minimap:GetFrameLevel() or 1) + 5)
    f:EnableMouse(false)

    -- Cok segmentli A* yol cizgileri (koyu golge + parlak ana cizgi havuzu)
    f.shadowLines = {}
    f.guideLines = {}
    for i = 1, MAX_MINIMAP_SEGS do
        local sl = f:CreateLine(nil, "OVERLAY", nil, 1)
        sl:SetThickness(5.6)
        sl:SetColorTexture(0.0, 0.0, 0.0, 0.62)
        sl:Hide()
        f.shadowLines[i] = sl

        local gl = f:CreateLine(nil, "OVERLAY", nil, 2)
        gl:SetThickness(3.0)
        gl:SetColorTexture(0.20, 1.0, 0.48, 0.86)
        gl:Hide()
        f.guideLines[i] = gl
    end
    f.shadowLine = f.shadowLines[1]
    f.guideLine = f.guideLines[1]

    -- Cizginin ucundaki hedef halkasi
    local targetRing = f:CreateTexture(nil, "OVERLAY", nil, 3)
    targetRing:SetSize(16, 16)
    targetRing:SetTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    targetRing:SetBlendMode("ADD")
    targetRing:SetVertexColor(0.25, 1.0, 0.55, 0.95)
    targetRing:Hide()
    f.targetRing = targetRing

    -- Merkez hedef noktasi
    local targetDot = f:CreateTexture(nil, "OVERLAY", nil, 4)
    targetDot:SetSize(6, 6)
    targetDot:SetColorTexture(0.30, 1.0, 0.55, 1.0)
    targetDot:Hide()
    f.targetDot = targetDot

    -- Hareketli nokta-yol (Minimap uzerinde yon hissi veren parlayan noktalar)
    f.routeDots = {}
    for i = 1, MINIMAP_ROUTE_DOTS do
        local d = f:CreateTexture(nil, "OVERLAY", nil, 3)
        d:SetSize(5, 5)
        d:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
        d:Hide()
        f.routeDots[i] = d
    end

    -- Minimap NPC Ping halkalari (3 dalga)
    f.pingRings = {}
    for i = 1, 3 do
        local pr = f:CreateTexture(nil, "OVERLAY", nil, 6)
        pr:SetSize(18, 18)
        pr:SetTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
        pr:SetBlendMode("ADD")
        pr:Hide()
        f.pingRings[i] = pr
    end
    local mStar = f:CreateTexture(nil, "OVERLAY", nil, 7)
    mStar:SetSize(18, 18)
    mStar:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcon_1")
    mStar:Hide()
    f.pingStar = mStar

    -- Questie tarzi Minimap gorev ikonlari (hover tooltip + tikla yonlendir destekli buton havuzu)
    for i = 1, MAX_MINIMAP_PINS do
        local mp = CreateFrame("Button", nil, f)
        mp:SetSize(14, 14)
        mp:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        local mTex = mp:CreateTexture(nil, "ARTWORK")
        mTex:SetAllPoints()
        mp.icon = mTex

        mp:SetScript("OnEnter", function(selfPin)
            if not GameTooltip or not selfPin.pinData then return end
            local d = selfPin.pinData
            GameTooltip:SetOwner(selfPin, "ANCHOR_LEFT")
            local displayTitle = ns:GetQuestTitle(d.questID, d.title)
            GameTooltip:SetText(displayTitle or ("Gorev #" .. tostring(d.questID)), 1, 0.85, 0.2)
            if d.pinType == "completed" then
                GameTooltip:AddLine("Durum: Tamamlandi (Teslim NPC'si)", 0.25, 1.0, 0.40)
            elseif d.pinType == "available" then
                GameTooltip:AddLine("Durum: Alinabilir Gorev (!)", 0.30, 0.85, 1.0)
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
                    for oi = 1, math.min(#objectives, 4) do
                        local obj = objectives[oi]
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

            -- Grupta kimlerde var bilgisi (PartySync + Blizzard API)
            if d.questID and d.questID > 0 then
                local okGrp, inGroup = ns:SafeGlobal("IsInGroup")
                if okGrp and inGroup then
                    local shownHdr = false
                    for pi = 1, 4 do
                        local u = "party" .. pi
                        local okEx, ex = ns:SafeGlobal("UnitExists", u)
                        if okEx and ex then
                            if not shownHdr then
                                GameTooltip:AddLine(" ")
                                GameTooltip:AddLine("Grupta Kimlerde Var:", 0.55, 0.86, 1.0)
                                shownHdr = true
                            end
                            local okN, nm = ns:SafeGlobal("UnitName", u)
                            local safeN = (okN and ns:IsSafeString(nm)) and nm or u
                            local cr, cg, cb = 0.85, 0.90, 1.0
                            local okC, _, cls = ns:SafeGlobal("UnitClass", u)
                            if okC and ns:IsSafeString(cls) and _G.RAID_CLASS_COLORS and _G.RAID_CLASS_COLORS[cls] then
                                local c = _G.RAID_CLASS_COLORS[cls]
                                cr, cg, cb = c.r, c.g, c.b
                            end
                            local onQ = false
                            local okOn, rOn = ns:TrySafeC("C_QuestLog", "IsUnitOnQuest", u, d.questID)
                            if okOn and rOn == true then
                                onQ = true
                            else
                                local okOn2, rOn2 = ns:SafeGlobal("IsUnitOnQuestByQuestID", d.questID, u)
                                if okOn2 and rOn2 == true then onQ = true end
                            end
                            GameTooltip:AddDoubleLine("  " .. safeN, onQ and "Bu gorevde" or "Gorev yok", cr, cg, cb, onQ and 0.30 or 0.58, onQ and 1.0 or 0.62, onQ and 0.45 or 0.68)
                        end
                    end
                end
            end

            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Sol tik: Yol goster  |  Sag tik: Pingle", 0.72, 0.80, 0.90)
            GameTooltip:Show()
        end)

        mp:SetScript("OnLeave", function()
            if GameTooltip then GameTooltip:Hide() end
        end)

        mp:SetScript("OnClick", function(selfPin, button)
            if ns:IsInCombat() or not selfPin.pinData then return end
            local d = selfPin.pinData
            local locData = {
                questID = d.questID,
                mapID = d.mapID,
                x = d.x,
                y = d.y,
                title = d.title,
                zoneName = ns:GetMapName(d.mapID),
                isComplete = (d.pinType == "completed"),
                isAvailable = (d.pinType == "available"),
            }
            if button == "RightButton" then
                if type(ns.PingQuestNPC) == "function" then
                    ns:PingQuestNPC(locData, d.pinType == "completed" and "turnin" or (d.pinType == "available" and "available" or "quest"))
                end
                return
            end
            ns:ToggleQuestWaypoint(d.questID, locData)
        end)

        mp:Hide()
        minimapPins[i] = mp
    end

    minimapOverlay = f
    return f
end

local function HideMinimapGuide()
    if not minimapOverlay then
        return
    end
    if minimapOverlay.shadowLines then
        for i = 1, #minimapOverlay.shadowLines do
            minimapOverlay.shadowLines[i]:Hide()
            minimapOverlay.guideLines[i]:Hide()
        end
    end
    minimapOverlay.targetRing:Hide()
    minimapOverlay.targetDot:Hide()
    if minimapOverlay.routeDots then
        for i = 1, #minimapOverlay.routeDots do
            minimapOverlay.routeDots[i]:Hide()
        end
    end
end

local function HideMinimapPins()
    for i = 1, #minimapPins do
        minimapPins[i]:Hide()
    end
end

local function HideMinimapPing()
    if minimapOverlay and minimapOverlay.pingRings then
        for i = 1, #minimapOverlay.pingRings do
            minimapOverlay.pingRings[i]:Hide()
        end
    end
    if minimapOverlay and minimapOverlay.pingStar then
        minimapOverlay.pingStar:Hide()
    end
end

-- Minimap uzerinde oyuncudan hedefe A* en kisa yol (cok segmentli) veya duz yon cizgisi cizer
local function UpdateMinimapGuide(playerMapID, px, py, mapWidth, mapHeight, dxYards, dyYards, facing, isCrossMap, roadPts)
    if not minimapOverlay then
        CreateMinimapOverlay()
    end
    if not minimapOverlay or not Minimap or not Minimap:IsShown() then
        HideMinimapGuide()
        return
    end

    local viewRadius = GetMinimapViewRadius()
    local mw = Minimap:GetWidth() or 140
    local mh = Minimap:GetHeight() or 140
    local pixelRadius = math.min(mw, mh) * 0.47
    if viewRadius <= 0 or pixelRadius <= 0 then
        HideMinimapGuide()
        return
    end

    local okRot, rotCvar = ns:SafeGlobal("GetCVar", "rotateMinimap")
    local doRotate = (okRot and rotCvar == "1" and ns:IsSafeNumber(facing))
    local cosF = doRotate and math.cos(-facing) or 1
    local sinF = doRotate and math.sin(-facing) or 0
    local scale = pixelRadius / viewRadius

    local function ToMinimapXY(dxY, dyY)
        local vx, vy = dxY, dyY
        if doRotate then
            vx = dxY * cosF - dyY * sinF
            vy = dxY * sinF + dyY * cosF
        end
        return vx * scale, vy * scale
    end

    local lr, lg, lb
    if isCrossMap then
        lr, lg, lb = 0.25, 0.72, 1.0
    elseif ns.activeTarget and ns.activeTarget.isAvailable then
        lr, lg, lb = 1.0, 0.84, 0.22
    else
        lr, lg, lb = 0.22, 1.0, 0.50
    end

    -- Minimap piksel koordinatlarinda kirpilmis polyline segmentlerini olustur
    local clippedSegs = {}
    local rawPts = {}

    if roadPts and #roadPts >= 2 and px and py and mapWidth and mapHeight and mapWidth > 0 and mapHeight > 0 then
        for i = 1, #roadPts do
            local mx, my = ToMinimapXY((roadPts[i].x - px) * mapWidth, (py - roadPts[i].y) * mapHeight)
            rawPts[i] = { x = mx, y = my }
        end
    else
        local mx, my = ToMinimapXY(dxYards, dyYards)
        rawPts[1] = { x = 0, y = 0 }
        rawPts[2] = { x = mx, y = my }
    end

    local totalClipLen = 0
    local dotPts = {}
    local dotCum = {}

    for i = 1, #rawPts - 1 do
        local p1, p2 = rawPts[i], rawPts[i + 1]
        local cx1, cy1, cx2, cy2 = ClipSegmentToCircle(p1.x, p1.y, p2.x, p2.y, pixelRadius)
        if cx1 then
            local segLen = math.sqrt((cx2 - cx1) * (cx2 - cx1) + (cy2 - cy1) * (cy2 - cy1))
            if segLen >= 2 then
                table.insert(clippedSegs, { x1 = cx1, y1 = cy1, x2 = cx2, y2 = cy2 })
                if #dotPts == 0 then
                    dotPts[1] = { x = cx1, y = cy1 }
                    dotCum[1] = 0
                end
                totalClipLen = totalClipLen + segLen
                dotPts[#dotPts + 1] = { x = cx2, y = cy2 }
                dotCum[#dotCum + 1] = totalClipLen
                if #clippedSegs >= MAX_MINIMAP_SEGS then break end
            end
        end
    end

    if #clippedSegs == 0 or totalClipLen < 4 then
        HideMinimapGuide()
        return
    end

    for i = 1, MAX_MINIMAP_SEGS do
        local seg = clippedSegs[i]
        local sl = minimapOverlay.shadowLines[i]
        local gl = minimapOverlay.guideLines[i]
        if seg then
            sl:SetStartPoint("CENTER", Minimap, seg.x1, seg.y1)
            sl:SetEndPoint("CENTER", Minimap, seg.x2, seg.y2)
            sl:Show()

            gl:SetColorTexture(lr, lg, lb, 0.85)
            gl:SetStartPoint("CENTER", Minimap, seg.x1, seg.y1)
            gl:SetEndPoint("CENTER", Minimap, seg.x2, seg.y2)
            gl:Show()
        else
            sl:Hide()
            gl:Hide()
        end
    end

    -- Hareketli parlayan noktalar A* yolunun kivrimlari boyunca akar
    local now = (type(GetTime) == "function") and GetTime() or 0
    local phase = (now * 0.85) % 1.0
    local dotCount = math.max(3, math.min(MINIMAP_ROUTE_DOTS, math.floor(totalClipLen / 10)))
    for i = 1, MINIMAP_ROUTE_DOTS do
        local d = minimapOverlay.routeDots[i]
        if i <= dotCount then
            local t = ((i - 1 + phase) / dotCount)
            if t > 0.06 and t < 0.96 then
                local sx, sy = SamplePolyline(dotPts, dotCum, totalClipLen, t)
                if sx then
                    d:ClearAllPoints()
                    d:SetPoint("CENTER", Minimap, "CENTER", sx, sy)
                    d:SetVertexColor(math.min(1, lr + 0.18), math.min(1, lg + 0.18), math.min(1, lb + 0.18), 0.96)
                    d:Show()
                else
                    d:Hide()
                end
            else
                d:Hide()
            end
        else
            d:Hide()
        end
    end

    local lastSeg = clippedSegs[#clippedSegs]
    minimapOverlay.targetRing:SetVertexColor(lr, lg, lb, 0.96)
    minimapOverlay.targetRing:ClearAllPoints()
    minimapOverlay.targetRing:SetPoint("CENTER", Minimap, "CENTER", lastSeg.x2, lastSeg.y2)
    minimapOverlay.targetRing:Show()

    minimapOverlay.targetDot:SetColorTexture(lr, lg, lb, 1.0)
    minimapOverlay.targetDot:ClearAllPoints()
    minimapOverlay.targetDot:SetPoint("CENTER", Minimap, "CENTER", lastSeg.x2, lastSeg.y2)
    minimapOverlay.targetDot:Show()
end

-- Questie tarzi Minimap gorev ikonlarini (!, ?, kilic/el) gunceller
local function UpdateMinimapQuestIcons(playerMapID, px, py, mapWidth, mapHeight, facing)
    if not minimapOverlay then
        CreateMinimapOverlay()
    end
    local db = ns.db or ns.DEFAULTS
    if not minimapOverlay or not Minimap or not Minimap:IsShown() or db.enableQuestModule == false then
        HideMinimapPins()
        return
    end
    if not (playerMapID and px and py and mapWidth and mapHeight and mapWidth > 0 and mapHeight > 0) then
        HideMinimapPins()
        return
    end

    local now = (type(GetTime) == "function") and GetTime() or 0
    if cachedMinimapMapID ~= playerMapID or (now - lastMinimapPinRefresh) >= 0.8 then
        lastMinimapPinRefresh = now
        cachedMinimapMapID = playerMapID
        if ns.Waypoint and type(ns.Waypoint.CollectMapQuestPoints) == "function" then
            cachedMinimapPoints = ns.Waypoint:CollectMapQuestPoints(playerMapID)
        else
            cachedMinimapPoints = nil
        end
    end

    if not cachedMinimapPoints or #cachedMinimapPoints == 0 then
        HideMinimapPins()
        return
    end

    local viewRadius = GetMinimapViewRadius()
    local mw = Minimap:GetWidth() or 140
    local mh = Minimap:GetHeight() or 140
    local pixelRadius = math.min(mw, mh) * 0.46
    if viewRadius <= 0 or pixelRadius <= 0 then
        HideMinimapPins()
        return
    end

    local okRot, rotCvar = ns:SafeGlobal("GetCVar", "rotateMinimap")
    local doRotate = (okRot and rotCvar == "1" and ns:IsSafeNumber(facing))
    local cosF = doRotate and math.cos(-facing) or 1
    local sinF = doRotate and math.sin(-facing) or 0
    local scale = pixelRadius / viewRadius

    local used = 0
    for i = 1, #cachedMinimapPoints do
        if used >= MAX_MINIMAP_PINS then break end
        local pt = cachedMinimapPoints[i]
        local dx = (pt.x - px) * mapWidth
        local dy = (py - pt.y) * mapHeight
        local vx, vy = dx, dy
        if doRotate then
            vx = dx * cosF - dy * sinF
            vy = dx * sinF + dy * cosF
        end
        local mx = vx * scale
        local my = vy * scale
        local pDist = math.sqrt(mx * mx + my * my)
        if pDist <= pixelRadius and pDist >= 5 then
            used = used + 1
            local pinBtn = minimapPins[used]
            local tex = pinBtn.icon
            pinBtn.pinData = pt
            pinBtn:ClearAllPoints()
            pinBtn:SetPoint("CENTER", Minimap, "CENTER", mx, my)
            if pt.pinType == "completed" then
                pinBtn:SetSize(15, 15)
                tex:SetTexture("Interface\\GossipFrame\\ActiveQuestIcon")
                tex:SetTexCoord(0, 1, 0, 1)
                tex:SetVertexColor(1.0, 1.0, 1.0, 1.0)
            elseif pt.pinType == "available" then
                pinBtn:SetSize(14, 14)
                tex:SetTexture("Interface\\GossipFrame\\AvailableQuestIcon")
                tex:SetTexCoord(0, 1, 0, 1)
                tex:SetVertexColor(1.0, 1.0, 1.0, 1.0)
            else
                pinBtn:SetSize(13, 13)
                tex:SetTexCoord(0, 1, 0, 1)
                tex:SetVertexColor(1.0, 1.0, 1.0, 1.0)
                if pt.kind == "loot" or pt.kind == "object" then
                    tex:SetTexture("Interface\\Cursor\\Pickup")
                else
                    tex:SetTexture("Interface\\Cursor\\Attack")
                end
            end
            pinBtn:Show()
        end
    end

    for i = used + 1, MAX_MINIMAP_PINS do
        minimapPins[i].pinData = nil
        minimapPins[i]:Hide()
    end
end

-- =====================================================================
-- Dunya Haritasi (M) Uzerinde Yesil / Mavi Yon Cizgisi
-- =====================================================================
local function HideWorldMapGuide()
    if not worldMapGuide then
        return
    end
    if worldMapGuide.shadowLines then
        for i = 1, #worldMapGuide.shadowLines do
            worldMapGuide.shadowLines[i]:Hide()
            worldMapGuide.guideLines[i]:Hide()
        end
    end
    worldMapGuide.targetRing:Hide()
    worldMapGuide.targetDot:Hide()
    if worldMapGuide.routeDots then
        for i = 1, #worldMapGuide.routeDots do
            worldMapGuide.routeDots[i]:Hide()
        end
    end
end

local function HideWorldMapPing()
    if worldMapGuide and worldMapGuide.pingRings then
        for i = 1, #worldMapGuide.pingRings do
            worldMapGuide.pingRings[i]:Hide()
        end
    end
    if worldMapGuide and worldMapGuide.pingStar then
        worldMapGuide.pingStar:Hide()
    end
end

local function EnsureWorldMapGuide(canvas)
    if not canvas then
        return nil
    end
    if not worldMapGuide then
        if ns:IsInCombat() then
            return nil
        end
        local f = CreateFrame("Frame", "QuestGoToZWorldMapGuideLine", canvas)
        f:SetAllPoints(canvas)
        pcall(f.SetFrameLevel, f, math.max((canvas:GetFrameLevel() or 1) + 2100, 2100))
        f:EnableMouse(false)
        f:Show()

        f.shadowLines = {}
        f.guideLines = {}
        for i = 1, MAX_WORLDMAP_SEGS do
            local sl = f:CreateLine(nil, "OVERLAY", nil, 1)
            sl:SetThickness(6.4)
            sl:SetColorTexture(0.0, 0.0, 0.0, 0.62)
            sl:Hide()
            f.shadowLines[i] = sl

            local gl = f:CreateLine(nil, "OVERLAY", nil, 2)
            gl:SetThickness(3.4)
            gl:SetColorTexture(0.20, 1.0, 0.48, 0.86)
            gl:Hide()
            f.guideLines[i] = gl
        end
        f.shadowLine = f.shadowLines[1]
        f.guideLine = f.guideLines[1]

        local targetRing = f:CreateTexture(nil, "OVERLAY", nil, 3)
        targetRing:SetSize(22, 22)
        targetRing:SetTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
        targetRing:SetBlendMode("ADD")
        targetRing:Hide()
        f.targetRing = targetRing

        local targetDot = f:CreateTexture(nil, "OVERLAY", nil, 4)
        targetDot:SetSize(7, 7)
        targetDot:Hide()
        f.targetDot = targetDot

        -- Dunya Haritasi (M) uzerinde hareketli parlayan nokta-yol
        f.routeDots = {}
        for i = 1, WORLDMAP_ROUTE_DOTS do
            local d = f:CreateTexture(nil, "OVERLAY", nil, 3)
            d:SetSize(6, 6)
            d:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
            d:Hide()
            f.routeDots[i] = d
        end

        -- Dunya Haritasi (M) NPC Ping halkalari (3 dalga)
        f.pingRings = {}
        for i = 1, 3 do
            local pr = f:CreateTexture(nil, "OVERLAY", nil, 6)
            pr:SetSize(24, 24)
            pr:SetTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
            pr:SetBlendMode("ADD")
            pr:Hide()
            f.pingRings[i] = pr
        end
        local wStar = f:CreateTexture(nil, "OVERLAY", nil, 7)
        wStar:SetSize(24, 24)
        wStar:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcon_1")
        wStar:Hide()
        f.pingStar = wStar

        worldMapGuide = f
    elseif worldMapGuide:GetParent() ~= canvas and not ns:IsInCombat() then
        worldMapGuide:SetParent(canvas)
        worldMapGuide:SetAllPoints(canvas)
        pcall(worldMapGuide.SetFrameLevel, worldMapGuide, math.max((canvas:GetFrameLevel() or 1) + 2100, 2100))
    end
    if worldMapGuide and not worldMapGuide:IsShown() and not ns:IsInCombat() then
        worldMapGuide:Show()
    end
    return worldMapGuide
end

local function UpdateWorldMapGuide(playerMapID, px, py, tx, ty, mapWidth, mapHeight, dxYards, dyYards, targetOnPlayerMap, isCrossMap, roadPts)
    if not WorldMapFrame or not WorldMapFrame:IsShown() then
        HideWorldMapGuide()
        return
    end
    if type(WorldMapFrame.GetCanvas) ~= "function" or type(WorldMapFrame.GetMapID) ~= "function" then
        HideWorldMapGuide()
        return
    end

    local viewMapID = WorldMapFrame:GetMapID()
    if not ns:IsSafeNumber(viewMapID) or viewMapID ~= playerMapID then
        HideWorldMapGuide()
        return
    end

    local canvas = WorldMapFrame:GetCanvas()
    local cw = canvas and canvas:GetWidth() or 0
    local ch = canvas and canvas:GetHeight() or 0
    if not canvas or cw <= 0 or ch <= 0 then
        HideWorldMapGuide()
        return
    end

    local g = EnsureWorldMapGuide(canvas)
    if not g then
        return
    end

    local poly = {}
    if targetOnPlayerMap and roadPts and #roadPts >= 2 then
        for i = 1, #roadPts do
            poly[i] = { x = roadPts[i].x * cw, y = -roadPts[i].y * ch }
        end
    else
        local endX, endY = tx, ty
        if not targetOnPlayerMap then
            if mapWidth and mapHeight and mapWidth > 0 and mapHeight > 0 then
                local rawX = px + (dxYards / mapWidth)
                local rawY = py - (dyYards / mapHeight)
                local vx = rawX - px
                local vy = rawY - py
                local tMax = 1.0
                if vx > 0 and (px + vx) > 0.98 then tMax = math.min(tMax, (0.98 - px) / vx) end
                if vx < 0 and (px + vx) < 0.02 then tMax = math.min(tMax, (0.02 - px) / vx) end
                if vy > 0 and (py + vy) > 0.98 then tMax = math.min(tMax, (0.98 - py) / vy) end
                if vy < 0 and (py + vy) < 0.02 then tMax = math.min(tMax, (0.02 - py) / vy) end
                endX = px + vx * tMax
                endY = py + vy * tMax
            else
                HideWorldMapGuide()
                return
            end
        end
        if not ns:IsSafeNumber(endX) or not ns:IsSafeNumber(endY) then
            HideWorldMapGuide()
            return
        end
        poly[1] = { x = px * cw, y = -py * ch }
        poly[2] = { x = endX * cw, y = -endY * ch }
    end

    local cumLens = { 0 }
    local totalLen = 0
    for i = 1, #poly - 1 do
        local d = math.sqrt((poly[i + 1].x - poly[i].x) ^ 2 + (poly[i + 1].y - poly[i].y) ^ 2)
        totalLen = totalLen + d
        cumLens[i + 1] = totalLen
    end
    if totalLen < 5 then
        HideWorldMapGuide()
        return
    end

    local lr, lg, lb
    if isCrossMap then
        lr, lg, lb = 0.25, 0.72, 1.0
    elseif ns.activeTarget and ns.activeTarget.isAvailable then
        lr, lg, lb = 1.0, 0.84, 0.22
    else
        lr, lg, lb = 0.22, 1.0, 0.50
    end

    local segCount = math.min(#poly - 1, MAX_WORLDMAP_SEGS)
    for i = 1, MAX_WORLDMAP_SEGS do
        local sl = g.shadowLines[i]
        local gl = g.guideLines[i]
        if i <= segCount then
            local p1, p2 = poly[i], poly[i + 1]
            sl:SetStartPoint("TOPLEFT", g, p1.x, p1.y)
            sl:SetEndPoint("TOPLEFT", g, p2.x, p2.y)
            sl:Show()

            gl:SetColorTexture(lr, lg, lb, 0.85)
            gl:SetStartPoint("TOPLEFT", g, p1.x, p1.y)
            gl:SetEndPoint("TOPLEFT", g, p2.x, p2.y)
            gl:Show()
        else
            sl:Hide()
            gl:Hide()
        end
    end

    -- Dunya Haritasinda A* yolu boyunca akan parlayan noktalar
    local now = (type(GetTime) == "function") and GetTime() or 0
    local phase = (now * 0.75) % 1.0
    local dotCount = math.max(4, math.min(WORLDMAP_ROUTE_DOTS, math.floor(totalLen / 16)))
    for i = 1, WORLDMAP_ROUTE_DOTS do
        local d = g.routeDots[i]
        if i <= dotCount then
            local t = (i - 1 + phase) / dotCount
            if t > 0.03 and t < 0.97 then
                local sx, sy = SamplePolyline(poly, cumLens, totalLen, t)
                if sx then
                    d:ClearAllPoints()
                    d:SetPoint("CENTER", canvas, "TOPLEFT", sx, sy)
                    d:SetVertexColor(math.min(1, lr + 0.18), math.min(1, lg + 0.18), math.min(1, lb + 0.18), 0.96)
                    d:Show()
                else
                    d:Hide()
                end
            else
                d:Hide()
            end
        else
            d:Hide()
        end
    end

    local lastPt = poly[#poly]
    g.targetRing:SetVertexColor(lr, lg, lb, 0.96)
    g.targetRing:ClearAllPoints()
    g.targetRing:SetPoint("CENTER", canvas, "TOPLEFT", lastPt.x, lastPt.y)
    g.targetRing:Show()

    g.targetDot:SetColorTexture(lr, lg, lb, 1.0)
    g.targetDot:ClearAllPoints()
    g.targetDot:SetPoint("CENTER", canvas, "TOPLEFT", lastPt.x, lastPt.y)
    g.targetDot:Show()
end

-- =====================================================================
-- Gorev Alma / Teslim NPC Ping Sistemi (Minimap + Dunya Haritasi M + Resmi Map Pin + Sari Yildiz Hedef Isareti)
-- =====================================================================
local function TrySetBlizzardUserPin(mapID, x, y)
    if type(_G.C_Map) == "table" and type(_G.C_Map.SetUserWaypoint) == "function"
        and type(_G.UiMapPoint) == "table" and type(_G.UiMapPoint.CreateFromCoordinates) == "function" then
        local okPt, pt = pcall(_G.UiMapPoint.CreateFromCoordinates, mapID, x, y)
        if okPt and pt then
            pcall(_G.C_Map.SetUserWaypoint, pt)
            if type(_G.C_SuperTrack) == "table" and type(_G.C_SuperTrack.SetSuperTrackedUserWaypoint) == "function" then
                pcall(_G.C_SuperTrack.SetSuperTrackedUserWaypoint, true)
            end
        end
    end
end

local function CanSetRaidMark()
    if type(_G.IsInGroup) ~= "function" or not _G.IsInGroup() then
        return true -- Tek basina oynarken kendi hedefini isaretleyebilir
    end
    if type(_G.UnitIsGroupLeader) == "function" and _G.UnitIsGroupLeader("player") then
        return true
    end
    if type(_G.UnitIsGroupAssistant) == "function" and _G.UnitIsGroupAssistant("player") then
        return true
    end
    return false
end

local function TryMarkTargetYellowStar(unit, matchName)
    if type(_G.SetRaidTarget) ~= "function" or type(_G.UnitExists) ~= "function" or not _G.UnitExists(unit) then
        return
    end
    if not CanSetRaidMark() then
        return
    end
    local existing = type(_G.GetRaidTargetIndex) == "function" and _G.GetRaidTargetIndex(unit) or nil
    if existing == 1 then
        return
    end
    if matchName and matchName ~= "" and type(_G.UnitName) == "function" then
        local uName = _G.UnitName(unit)
        if type(uName) == "string" and uName ~= "" then
            local a = uName:lower()
            local b = matchName:lower()
            if a == b or a:find(b, 1, true) or b:find(a, 1, true) then
                pcall(_G.SetRaidTarget, unit, 1) -- 1 = Sari Yildiz (UI-RaidTargetingIcon_1)
            end
        end
    end
end

local pendingStarTargetName = nil
local starMarkFrame = CreateFrame("Frame")
starMarkFrame:RegisterEvent("PLAYER_TARGET_CHANGED")
starMarkFrame:SetScript("OnEvent", function()
    if pendingStarTargetName then
        TryMarkTargetYellowStar("target", pendingStarTargetName)
    end
end)

function ns:PingQuestNPC(loc, kind, fromRemote)
    if type(loc) ~= "table" or not self:IsSafeNumber(loc.mapID)
        or not self:IsSafeNumber(loc.x) or not self:IsSafeNumber(loc.y) then
        return
    end
    local now = (type(GetTime) == "function") and GetTime() or 0
    activePing = {
        mapID = loc.mapID,
        x = loc.x,
        y = loc.y,
        title = loc.title or "NPC",
        kind = kind or "quest",
        startedAt = now,
        duration = PING_DURATION,
    }
    -- 1) Blizzard'in kendi resmi harita pini + 3D dunya isareti (kendin Ctrl+Tik atmis gibi)
    TrySetBlizzardUserPin(loc.mapID, loc.x, loc.y)

    -- 2) Hedeflenen NPC/mob ustune Sari Yildiz (Raid Target #1) isareti koy
    pendingStarTargetName = loc.title
    if type(_G.UnitExists) == "function" and _G.UnitExists("target") then
        TryMarkTargetYellowStar("target", loc.title)
    end

    -- 3) Gruptaysak tum grup uyelerine canli ping + resmi [Map Pin] linki yayinla
    if not fromRemote and type(self.PartySync) == "table" and type(self.PartySync.BroadcastPing) == "function" then
        self.PartySync:BroadcastPing(loc, kind)
    end

    -- Kisa ping sesi (Sessiz mod kapaliysa)
    local soundID = (type(_G.SOUNDKIT) == "table" and _G.SOUNDKIT.MAP_PING) or 3175
    if type(self.PlayAddonSound) == "function" then
        self:PlayAddonSound(soundID)
    end
end

local function UpdateNPCPingAnimations(playerMapID, px, py, mapWidth, mapHeight, facing)
    if not activePing then
        HideMinimapPing()
        HideWorldMapPing()
        return
    end
    local now = (type(GetTime) == "function") and GetTime() or 0
    local elapsed = now - (activePing.startedAt or 0)
    if elapsed < 0 or elapsed > (activePing.duration or PING_DURATION) then
        activePing = nil
        HideMinimapPing()
        HideWorldMapPing()
        return
    end

    -- Sari Yildiz (UI-RaidTargetingIcon_1) ping rengi
    local pr, pg, pb = 1.0, 0.86, 0.15

    -- 1) Minimap Ping Dalgalari
    if minimapOverlay and minimapOverlay.pingRings and Minimap and Minimap:IsShown()
        and playerMapID == activePing.mapID and px and py and mapWidth and mapHeight and mapWidth > 0 and mapHeight > 0 then
        local viewRadius = GetMinimapViewRadius()
        local mw = Minimap:GetWidth() or 140
        local mh = Minimap:GetHeight() or 140
        local pixelRadius = math.min(mw, mh) * 0.47
        if viewRadius > 0 and pixelRadius > 0 then
            local dx = (activePing.x - px) * mapWidth
            local dy = (py - activePing.y) * mapHeight
            local vx, vy = dx, dy
            local okRot, rotCvar = ns:SafeGlobal("GetCVar", "rotateMinimap")
            if okRot and rotCvar == "1" and ns:IsSafeNumber(facing) then
                local c, s = math.cos(-facing), math.sin(-facing)
                vx = dx * c - dy * s
                vy = dx * s + dy * c
            end
            local scale = pixelRadius / viewRadius
            local mx, my = vx * scale, vy * scale
            local pDist = math.sqrt(mx * mx + my * my)
            if pDist > pixelRadius then
                local r = pixelRadius / pDist
                mx, my = mx * r, my * r
            end
            for i = 1, 3 do
                local ring = minimapOverlay.pingRings[i]
                local wave = ((elapsed * 1.15) + (i - 1) * 0.33) % 1.0
                local sz = 12 + wave * 34
                local alpha = (1.0 - wave) * 0.95
                ring:SetSize(sz, sz)
                ring:SetVertexColor(pr, pg, pb, alpha)
                ring:ClearAllPoints()
                ring:SetPoint("CENTER", Minimap, "CENTER", mx, my)
                ring:Show()
            end
            if minimapOverlay.pingStar then
                local starSz = 18 + math.sin(elapsed * 8.0) * 3
                minimapOverlay.pingStar:SetSize(starSz, starSz)
                minimapOverlay.pingStar:ClearAllPoints()
                minimapOverlay.pingStar:SetPoint("CENTER", Minimap, "CENTER", mx, my)
                minimapOverlay.pingStar:Show()
            end
        else
            HideMinimapPing()
        end
    else
        HideMinimapPing()
    end

    -- 2) Dunya Haritasi (M) Ping Dalgalari
    if WorldMapFrame and WorldMapFrame:IsShown()
        and type(WorldMapFrame.GetCanvas) == "function" and type(WorldMapFrame.GetMapID) == "function" then
        local viewMapID = WorldMapFrame:GetMapID()
        local canvas = WorldMapFrame:GetCanvas()
        if viewMapID == activePing.mapID and canvas then
            local g = EnsureWorldMapGuide(canvas)
            local cw, ch = canvas:GetWidth() or 0, canvas:GetHeight() or 0
            if g and g.pingRings and cw > 0 and ch > 0 then
                local ex, ey = activePing.x * cw, -activePing.y * ch
                for i = 1, 3 do
                    local ring = g.pingRings[i]
                    local wave = ((elapsed * 1.15) + (i - 1) * 0.33) % 1.0
                    local sz = 16 + wave * 54
                    local alpha = (1.0 - wave) * 0.95
                    ring:SetSize(sz, sz)
                    ring:SetVertexColor(pr, pg, pb, alpha)
                    ring:ClearAllPoints()
                    ring:SetPoint("CENTER", canvas, "TOPLEFT", ex, ey)
                    ring:Show()
                end
                if g.pingStar then
                    local starSz = 24 + math.sin(elapsed * 8.0) * 4
                    g.pingStar:SetSize(starSz, starSz)
                    g.pingStar:ClearAllPoints()
                    g.pingStar:SetPoint("CENTER", canvas, "TOPLEFT", ex, ey)
                    g.pingStar:Show()
                end
            else
                HideWorldMapPing()
            end
        else
            HideWorldMapPing()
        end
    else
        HideWorldMapPing()
    end
end

-- Karakterin altinda sade, kutusuz, 3D derinlikli yon oku olusturur
local function CreateArrowFrame()
    if arrowFrame then
        return arrowFrame
    end

    local f = CreateFrame("Frame", "QuestGoToZArrowFrame", UIParent)
    f:SetSize(74, 78)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)

    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(selfFrame)
        if ns:IsInCombat() or (ns.db and ns.db.locked) then
            return
        end
        selfFrame:StartMoving()
    end)
    f:SetScript("OnDragStop", function(selfFrame)
        selfFrame:StopMovingOrSizing()
        SaveArrowPosition(selfFrame)
    end)

    -- Sag tik ile waypoint'i hizlica temizle
    f:SetScript("OnMouseUp", function(_, button)
        if button == "RightButton" then
            if ns:IsInCombat() then
                ns:Print("Combat sirasinda UI degisikligi engellendi.")
                return
            end
            ns:ClearQuestWaypoint(false)
        end
    end)

    -- Hover tooltip: gorev adi + hedef ilerlemesi (ekrani kalabaliklastirmadan)
    f:SetScript("OnEnter", function(selfFrame)
        if not GameTooltip then
            return
        end
        GameTooltip:SetOwner(selfFrame, "ANCHOR_TOP")
        local target = ns.activeTarget
        if target then
            local statusTag = target.isCorpse and " |cff88ccff(Ceset)|r"
                or (target.isTrainer and " |cffff88ff(Hizmet/Trainer)|r"
                or (target.isAvailable and " |cff33ccff(Alinabilir)|r"
                or (target.isComplete and " |cff33ff66(Teslim Hazir)|r" or "")))
            GameTooltip:SetText((target.title or "Gorev") .. statusTag, 1, 0.85, 0.2)
            local zoneName = target.finalZoneName or target.zoneName or (target.mapID and ns:GetMapName(target.mapID))
            if target.isCrossMap then
                local exitText = target.waypointText or ("Cikis noktasi -> " .. (zoneName or "Baska Harita"))
                GameTooltip:AddLine(exitText, 0.30, 0.75, 1.0, true)
            elseif zoneName then
                GameTooltip:AddLine("Bolge: " .. zoneName, 0.75, 0.85, 1.0)
            end

            if not target.isAvailable and not target.isComplete and ns:IsSafeNumber(target.questID) then
                local okObj, objectives = ns:TrySafeC("C_QuestLog", "GetQuestObjectives", target.questID)
                if okObj and type(objectives) == "table" then
                    for i = 1, math.min(#objectives, 4) do
                        local obj = objectives[i]
                        if type(obj) == "table" and ns:IsSafeString(obj.text) and obj.text ~= "" then
                            if obj.finished then
                                GameTooltip:AddLine("- " .. obj.text, 0.35, 1.0, 0.4)
                            else
                                GameTooltip:AddLine("- " .. obj.text, 0.9, 0.9, 0.9)
                            end
                        end
                    end
                end
            end
        else
            GameTooltip:SetText("QuestGoToZ Yon Oku", 0.3, 0.85, 1.0)
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Sol tik + surukle: Tasi | Sag tik: Temizle", 0.65, 0.72, 0.82)
        GameTooltip:Show()
    end)

    f:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)

    -- 1) 3D perspektif hissi veren hafif zemin halkasi (eliptik / yassi)
    local baseRing = f:CreateTexture(nil, "BACKGROUND")
    baseRing:SetSize(64, 24)
    baseRing:SetPoint("CENTER", f, "CENTER", 0, -6)
    baseRing:SetTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    baseRing:SetBlendMode("ADD")
    baseRing:SetAlpha(0.30)
    f.baseRing = baseRing

    -- 2) 3D derinlik icin alt golge oku (hafif asagi kaydirilmis)
    local shadowTex = f:CreateTexture(nil, "BORDER")
    shadowTex:SetSize(58, 58)
    shadowTex:SetPoint("CENTER", f, "CENTER", 0, 2)
    shadowTex:SetTexture("Interface\\Minimap\\MinimapArrow")
    shadowTex:SetDesaturated(true)
    shadowTex:SetVertexColor(0.0, 0.0, 0.0, 0.65)
    f.shadowTex = shadowTex

    -- 3) Ana parlak yon oku (yukari hafif yukseltilmis 3D kabartma)
    local arrowTex = f:CreateTexture(nil, "ARTWORK")
    arrowTex:SetSize(56, 56)
    arrowTex:SetPoint("CENTER", f, "CENTER", 0, 7)
    arrowTex:SetTexture("Interface\\Minimap\\MinimapArrow")
    arrowTex:SetDesaturated(true)
    f.arrowTex = arrowTex

    -- 4) Ust isik/parlama katmani (her zeminde net okunurluk)
    local glowTex = f:CreateTexture(nil, "OVERLAY")
    glowTex:SetSize(56, 56)
    glowTex:SetPoint("CENTER", f, "CENTER", 0, 7)
    glowTex:SetTexture("Interface\\Minimap\\MinimapArrow")
    glowTex:SetDesaturated(true)
    glowTex:SetBlendMode("ADD")
    glowTex:SetAlpha(0.28)
    f.glowTex = glowTex

    -- 4b) Hedefe <= 30 m kala donen ok yerine parlayan varis ikonu (Ozellik 7)
    local arrivalGlow = f:CreateTexture(nil, "ARTWORK")
    arrivalGlow:SetSize(52, 52)
    arrivalGlow:SetPoint("CENTER", f, "CENTER", 0, 7)
    arrivalGlow:SetTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    arrivalGlow:SetBlendMode("ADD")
    arrivalGlow:SetVertexColor(0.25, 1.0, 0.55, 0.90)
    arrivalGlow:Hide()
    f.arrivalGlow = arrivalGlow

    local arrivalIcon = f:CreateTexture(nil, "OVERLAY")
    arrivalIcon:SetSize(30, 30)
    arrivalIcon:SetPoint("CENTER", f, "CENTER", 0, 7)
    arrivalIcon:SetTexture("Interface\\COMMON\\Indicator-Green")
    arrivalIcon:Hide()
    f.arrivalIcon = arrivalIcon

    local ag = arrivalGlow:CreateAnimationGroup()
    ag:SetLooping("REPEAT")
    local p1 = ag:CreateAnimation("Alpha")
    p1:SetFromAlpha(0.35)
    p1:SetToAlpha(0.95)
    p1:SetDuration(0.55)
    p1:SetOrder(1)
    local p2 = ag:CreateAnimation("Alpha")
    p2:SetFromAlpha(0.95)
    p2:SetToAlpha(0.35)
    p2:SetDuration(0.55)
    p2:SetOrder(2)
    f.arrivalAnim = ag

    -- 5) Sade, kalın konturlu mesafe yazisi (kutusuz)
    local distText = f:CreateFontString(nil, "OVERLAY")
    distText:SetFont("Fonts\\FRIZQT__.TTF", 12, "OUTLINE")
    distText:SetPoint("BOTTOM", f, "BOTTOM", 0, 0)
    distText:SetJustifyH("CENTER")
    distText:SetText("")
    f.distText = distText

    arrowFrame = f
    Arrow:ApplyPosition()
    Arrow:UpdateLockState()
    f:Hide()
    return f
end

local function HideAllGuidesSafely()
    HideMinimapGuide()
    HideWorldMapGuide()
    if arrowFrame and arrowFrame:IsShown() and not ns:IsInCombat() then
        arrowFrame:Hide()
    end
end

function Arrow:UpdateOnce()
    if not arrowFrame then
        return
    end

    if ns.db and ns.db.enableQuestModule == false then
        HideAllGuidesSafely()
        HideMinimapPins()
        HideMinimapPing()
        HideWorldMapPing()
        return
    end

    -- Oyuncu konumu: instance vb. alanlarda nil donerse sessizce gizle
    local playerMapID, px, py, mapWidth, mapHeight = ns:GetPlayerPosition()
    if not playerMapID or not mapWidth then
        HideAllGuidesSafely()
        HideMinimapPins()
        HideMinimapPing()
        HideWorldMapPing()
        return
    end

    -- Oyuncu bakis acisi: instance vb. alanlarda nil donerse sessizce gizle
    local okFacing, facing = ns:SafeGlobal("GetPlayerFacing")
    if not okFacing or not ns:IsSafeNumber(facing) then
        HideAllGuidesSafely()
        HideMinimapPins()
        HideMinimapPing()
        HideWorldMapPing()
        return
    end

    -- Questie tarzi Minimap gorev ikonlari + NPC Ping animasyonlari (aktif hedef olmasa bile calisir)
    UpdateMinimapQuestIcons(playerMapID, px, py, mapWidth, mapHeight, facing)
    UpdateNPCPingAnimations(playerMapID, px, py, mapWidth, mapHeight, facing)

    local target = ns.activeTarget
    if not target then
        HideAllGuidesSafely()
        return
    end

    local dxYards, dyYards, dist, targetAngle
    local tx, ty = target.x, target.y
    local targetOnPlayerMap = (target.mapID == playerMapID)
    local isCrossMap = (target.isCrossMap == true)
        or (ns:IsSafeNumber(target.finalMapID) and target.finalMapID ~= playerMapID)
        or (ns:IsSafeNumber(target.mapID) and target.mapID ~= playerMapID)

    if target.mapID ~= playerMapID then
        local resolvedSameMap = false
        if not target.isAvailable and not target.isTrainer and not target.isCorpse and ns:IsSafeNumber(target.questID) and target.questID > 0 then
            -- Once bulundugun haritadaki cikis/gecis noktasini al
            local okExit, ex, ey = ns:TrySafeC("C_QuestLog", "GetNextWaypointForMap", target.questID, playerMapID)
            if okExit and ns:IsSafeNumber(ex) and ns:IsSafeNumber(ey) and (ex > 0 or ey > 0) then
                tx, ty = ex, ey
                isCrossMap = true
                targetOnPlayerMap = true
                resolvedSameMap = true
            else
                local refreshed = ns:GetQuestLocation(target.questID)
                if refreshed and refreshed.mapID == playerMapID then
                    target = refreshed
                    ns.activeTarget = refreshed
                    tx, ty = refreshed.x, refreshed.y
                    isCrossMap = (refreshed.isCrossMap == true)
                    targetOnPlayerMap = true
                    resolvedSameMap = true
                end
            end
        end

        if not resolvedSameMap then
            -- Farkli haritada ama ayni kitadaysa GetWorldPosFromMapPos ile yon ve mesafe hesapla
            if type(_G.CreateVector2D) == "function" and ns:IsSafeNumber(target.mapID)
                and ns:IsSafeNumber(tx) and ns:IsSafeNumber(ty) then
                local okP, pCont, pWorld = ns:TrySafeC("C_Map", "GetWorldPosFromMapPos", playerMapID, _G.CreateVector2D(px, py))
                local okT, tCont, tWorld = ns:TrySafeC("C_Map", "GetWorldPosFromMapPos", target.mapID, _G.CreateVector2D(tx, ty))
                if okP and okT and pCont and tCont and pCont == tCont and pWorld and tWorld then
                    local dNorth = (tWorld.x or 0) - (pWorld.x or 0)
                    local dWest = (tWorld.y or 0) - (pWorld.y or 0)
                    dxYards = -dWest
                    dyYards = dNorth
                    dist = math.sqrt(dxYards * dxYards + dyYards * dyYards) * 0.9144
                    targetAngle = math.atan2(-dxYards, dyYards)
                    isCrossMap = true
                    targetOnPlayerMap = false
                end
            end
            if not dist or not targetAngle then
                HideAllGuidesSafely()
                return
            end
        end
    end

    if not dist or not targetAngle then
        dist, targetAngle = ns:ComputeDistanceAndAngle(px, py, tx, ty, mapWidth, mapHeight)
        if not dist or not targetAngle then
            HideAllGuidesSafely()
            return
        end
        dxYards = (tx - px) * mapWidth
        dyYards = (py - ty) * mapHeight
    end

    -- A* / NavEngine en kisa yol agi (gercek yol/kopru/bina etrafindan en kisa rota)
    local roadPts = nil
    local isRoadPath = false
    if ns.RoadRouter and type(ns.RoadRouter.FindPath) == "function" then
        local qTargetMap = targetOnPlayerMap and playerMapID or target.mapID
        roadPts, isRoadPath = ns.RoadRouter:FindPath(playerMapID, px, py, tx, ty, mapWidth, mapHeight, qTargetMap)
        -- Yol takip ediliyorsa 3D yon okunu siradaki yol donusune (roadPts[2]) cevir
        if isRoadPath and roadPts and roadPts[2] then
            local _, nextTurnAngle = ns:ComputeDistanceAndAngle(px, py, roadPts[2].x, roadPts[2].y, mapWidth, mapHeight)
            if nextTurnAngle then
                targetAngle = nextTurnAngle
            end
        end
    end

    -- Minimap ve Dunya Haritasi (M) uzerinde A* en kisa yol cizgisini guncelle
    UpdateMinimapGuide(playerMapID, px, py, mapWidth, mapHeight, dxYards, dyYards, facing, isCrossMap, roadPts)
    UpdateWorldMapGuide(playerMapID, px, py, tx, ty, mapWidth, mapHeight, dxYards, dyYards, targetOnPlayerMap or (roadPts ~= nil), isCrossMap, roadPts)

    -- Okun gorunurlugunu yalnizca combat disinda ac
    if not arrowFrame:IsShown() then
        if ns:IsInCombat() then
            return
        end
        arrowFrame:Show()
    end

    -- Renk: Ceset ise buz-mavi, degilse mesafeye gore kirmizi/sari/yesil
    local r, g, b
    if target.isCorpse then
        r, g, b = 0.55, 0.85, 1.0
    else
        r, g, b = ns:GetColorForDistance(dist)
    end

    local db = ns.db or ns.DEFAULTS
    local arrivalRadius = db.arrivalRadius or 30

    if dist <= arrivalRadius then
        -- Ozellik 7: <= 30 m kala donen ok yerine parlayan varis ikonu
        arrowFrame.shadowTex:Hide()
        arrowFrame.arrowTex:Hide()
        arrowFrame.glowTex:Hide()
        arrowFrame.arrivalGlow:SetVertexColor(r, g, b, 0.90)
        arrowFrame.arrivalGlow:Show()
        arrowFrame.arrivalIcon:SetTexture(target.isCorpse and "Interface\\TargetingFrame\\UI-TargetingFrame-Skull" or "Interface\\COMMON\\Indicator-Green")
        arrowFrame.arrivalIcon:Show()
        if arrowFrame.arrivalAnim and not arrowFrame.arrivalAnim:IsPlaying() then
            arrowFrame.arrivalAnim:Play()
        end
    else
        if arrowFrame.arrivalAnim and arrowFrame.arrivalAnim:IsPlaying() then
            arrowFrame.arrivalAnim:Stop()
        end
        arrowFrame.arrivalGlow:Hide()
        arrowFrame.arrivalIcon:Hide()
        arrowFrame.shadowTex:Show()
        arrowFrame.arrowTex:Show()
        arrowFrame.glowTex:Show()

        local relAngle = targetAngle - facing
        arrowFrame.shadowTex:SetRotation(relAngle)
        arrowFrame.arrowTex:SetRotation(relAngle)
        arrowFrame.glowTex:SetRotation(relAngle)
        arrowFrame.arrowTex:SetVertexColor(r, g, b, 1.0)
        arrowFrame.glowTex:SetVertexColor(r, g, b, 0.30)
    end

    arrowFrame.baseRing:SetVertexColor(r, g, b, 0.35)
    if dist >= 1000 then
        arrowFrame.distText:SetText(string.format("%.1f km", dist / 1000))
    else
        arrowFrame.distText:SetText(string.format("%d m", math.floor(dist + 0.5)))
    end
    arrowFrame.distText:SetTextColor(r, g, b)
end

function Arrow:StartTicker()
    if updateTicker then
        return
    end
    local ok, ticker = ns:SafeC("C_Timer", "NewTicker", 0.05, function()
        Arrow:UpdateOnce()
    end)
    if ok and ticker then
        updateTicker = ticker
    end
end

ns:RegisterCallback("PLAYER_LOGIN", function()
    CreateArrowFrame()
    CreateMinimapOverlay()
    Arrow:StartTicker()
end)

ns:RegisterCallback("TARGET_CHANGED", function()
    Arrow:UpdateOnce()
end)

ns:RegisterCallback("TARGET_UPDATED", function()
    Arrow:UpdateOnce()
end)

ns:RegisterCallback("CONFIG_CHANGED", function()
    Arrow:UpdateLockState()
    Arrow:UpdateOnce()
end)
