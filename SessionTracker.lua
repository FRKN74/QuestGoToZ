local _, ns = ...

local SessionTracker = {}
ns.SessionTracker = SessionTracker

local FONT_MAIN = "Fonts\\ARIALN.TTF"
local WHITE_TEX = "Interface\\Buttons\\WHITE8X8"

local mainFrame = nil
local ticker = nil
local eventFrame = nil

-- Oturum durumu
local isRunning = false
local elapsedBase = 0
local runStartTime = 0

local killCount = 0
local xpGained = 0
local moneyGained = 0
local lootCount = 0
local lootVendorValue = 0

local lastXP = nil
local lastMaxXP = nil
local lastMoney = nil
local lastKillStamp = 0
local playerGUID = nil

local function StyleFont(fs, size, r, g, b)
    fs:SetFont(FONT_MAIN, size or 11, "")
    fs:SetShadowOffset(1, -1)
    fs:SetShadowColor(0, 0, 0, 1)
    if r then fs:SetTextColor(r, g, b) end
end

local function GetNow()
    return (type(_G.GetTime) == "function") and _G.GetTime() or 0
end

local function GetElapsedSeconds()
    if isRunning then
        return elapsedBase + math.max(0, GetNow() - runStartTime)
    end
    return elapsedBase
end

local function FormatDuration(sec)
    sec = math.floor(math.max(0, sec or 0))
    local h = math.floor(sec / 3600)
    local m = math.floor((sec % 3600) / 60)
    local s = sec % 60
    return string.format("%02d:%02d:%02d", h, m, s)
end

local function FormatShortNum(n)
    n = tonumber(n) or 0
    if n >= 1000000 then
        return string.format("%.2fM", n / 1000000)
    elseif n >= 10000 then
        return string.format("%.1fk", n / 1000)
    elseif n >= 1000 then
        return string.format("%.2fk", n / 1000)
    end
    return tostring(math.floor(n + 0.5))
end

local function FormatSignedMoney(copper)
    copper = math.floor(tonumber(copper) or 0)
    local sign = ""
    if copper < 0 then
        sign = "-"
        copper = -copper
    elseif copper > 0 then
        sign = "+"
    end
    local g = math.floor(copper / 10000)
    local s = math.floor((copper % 10000) / 100)
    local c = copper % 100
    if g > 0 then
        return string.format("%s|cffffd700%dg|r |cffc7c7cf%ds|r", sign, g, s)
    elseif s > 0 then
        return string.format("%s|cffc7c7cf%ds|r |cffeda55f%dc|r", sign, s, c)
    end
    return string.format("%s|cffeda55f%dc|r", sign, c)
end

local function GetPanelAlpha()
    local db = ns.db or ns.DEFAULTS
    local pct = (db and ns:IsSafeNumber(db.panelAlpha)) and db.panelAlpha or 35
    return math.max(0.15, math.min(0.92, pct / 100))
end

local function CreateBtn(parent, w, h, label, onClick)
    local btn = CreateFrame("Button", nil, parent, "BackdropTemplate")
    btn:SetSize(w, h)
    btn:SetBackdrop({
        bgFile = WHITE_TEX,
        edgeFile = WHITE_TEX,
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    btn:SetBackdropColor(0.09, 0.14, 0.22, 0.88)
    btn:SetBackdropBorderColor(1.0, 1.0, 1.0, 0.22)

    local fs = btn:CreateFontString(nil, "OVERLAY")
    StyleFont(fs, 10, 0.94, 0.96, 1.0)
    fs:SetPoint("CENTER", btn, "CENTER", 0, 0)
    fs:SetText(label)
    btn.label = fs

    btn:SetScript("OnEnter", function(s) s:SetBackdropColor(0.16, 0.24, 0.36, 0.95) end)
    btn:SetScript("OnLeave", function(s) s:SetBackdropColor(0.09, 0.14, 0.22, 0.88) end)
    btn:SetScript("OnClick", onClick)
    return btn
end

local function SnapshotBaselines()
    local okX, curX = ns:SafeGlobal("UnitXP", "player")
    local okM, maxX = ns:SafeGlobal("UnitXPMax", "player")
    lastXP = (okX and ns:IsSafeNumber(curX)) and curX or nil
    lastMaxXP = (okM and ns:IsSafeNumber(maxX)) and maxX or nil

    local okMon, mon = ns:SafeGlobal("GetMoney")
    lastMoney = (okMon and ns:IsSafeNumber(mon)) and mon or nil

    local okG, g = ns:SafeGlobal("UnitGUID", "player")
    if okG and ns:IsSafeString(g) then
        playerGUID = g
    end
end

local ICON_TIME  = "Interface\\Icons\\INV_Misc_PocketWatch_01"
local ICON_KILLS = "Interface\\Icons\\Ability_DualWield"
local ICON_XP    = "Interface\\Icons\\Spell_Arcane_Arcane04"
local ICON_GOLD  = "Interface\\Icons\\INV_Misc_Coin_02"
local ICON_LOOT  = "Interface\\Icons\\INV_Misc_Bag_10"

local function EnsureMainFrame()
    if mainFrame then return mainFrame end

    local f = CreateFrame("Frame", "QuestGoToZSessionFrame", UIParent, "BackdropTemplate")
    f:SetSize(276, 206)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")

    f:SetBackdrop({
        bgFile = WHITE_TEX,
        edgeFile = WHITE_TEX,
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    f:SetBackdropColor(0.03, 0.05, 0.09, GetPanelAlpha())
    f:SetBackdropBorderColor(1.0, 1.0, 1.0, 0.24)

    f:SetScript("OnDragStart", function(selfF)
        if ns:IsInCombat() or (ns.db and ns.db.locked) then return end
        selfF:StartMoving()
    end)
    f:SetScript("OnDragStop", function(selfF)
        selfF:StopMovingOrSizing()
        local p, _, rp, x, y = selfF:GetPoint(1)
        if ns.db and p then
            ns.db.sessionPos = {
                point = p,
                relativePoint = rp or p,
                x = math.floor((x or 0) + 0.5),
                y = math.floor((y or 0) + 0.5),
            }
        end
    end)

    -- Ust Baslik
    local header = CreateFrame("Frame", nil, f)
    header:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    header:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -1)
    header:SetHeight(26)

    local hBg = header:CreateTexture(nil, "BACKGROUND")
    hBg:SetAllPoints()
    hBg:SetColorTexture(0.05, 0.08, 0.14, 0.78)

    local hSep = header:CreateTexture(nil, "ARTWORK")
    hSep:SetHeight(1)
    hSep:SetPoint("BOTTOMLEFT", header, "BOTTOMLEFT", 0, 0)
    hSep:SetPoint("BOTTOMRIGHT", header, "BOTTOMRIGHT", 0, 0)
    hSep:SetColorTexture(1.0, 0.86, 0.35, 0.28)

    local hIcon = header:CreateTexture(nil, "ARTWORK")
    hIcon:SetSize(16, 16)
    hIcon:SetPoint("LEFT", header, "LEFT", 7, 0)
    hIcon:SetTexture(ICON_TIME)
    hIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    local title = header:CreateFontString(nil, "OVERLAY")
    StyleFont(title, 12, 1.0, 0.86, 0.35)
    title:SetPoint("LEFT", hIcon, "RIGHT", 5, 0)
    title:SetText("Farm / XP Sayaci")
    f.title = title

    local resetBtn = CreateBtn(header, 44, 18, "Sifirla", function()
        SessionTracker:Reset()
    end)
    resetBtn:SetPoint("RIGHT", header, "RIGHT", -5, 0)
    f.resetBtn = resetBtn

    local startBtn = CreateBtn(header, 52, 18, "Baslat", function()
        SessionTracker:ToggleRun()
    end)
    startBtn:SetPoint("RIGHT", resetBtn, "LEFT", -4, 0)
    f.startBtn = startBtn

    -- Ikonlu ve ince kartli metrik satirlari
    local function MakeMetricRow(idx, iconTex, labelText, lr, lg, lb)
        local y = -32 - (idx - 1) * 28

        local row = CreateFrame("Frame", nil, f, "BackdropTemplate")
        row:SetPoint("TOPLEFT", f, "TOPLEFT", 7, y)
        row:SetPoint("TOPRIGHT", f, "TOPRIGHT", -7, y)
        row:SetHeight(24)
        row:SetBackdrop({
            bgFile = WHITE_TEX,
            edgeFile = WHITE_TEX,
            edgeSize = 1,
            insets = { left = 1, right = 1, top = 1, bottom = 1 },
        })
        row:SetBackdropColor(0.06, 0.09, 0.15, 0.58)
        row:SetBackdropBorderColor(lr, lg, lb, 0.22)

        local ic = row:CreateTexture(nil, "ARTWORK")
        ic:SetSize(18, 18)
        ic:SetPoint("LEFT", row, "LEFT", 4, 0)
        ic:SetTexture(iconTex)
        ic:SetTexCoord(0.08, 0.92, 0.08, 0.92)

        local lbl = row:CreateFontString(nil, "OVERLAY")
        StyleFont(lbl, 11, lr, lg, lb)
        lbl:SetPoint("LEFT", ic, "RIGHT", 6, 0)
        lbl:SetText(labelText)

        local val = row:CreateFontString(nil, "OVERLAY")
        StyleFont(val, 11, 0.97, 0.98, 1.0)
        val:SetPoint("RIGHT", row, "RIGHT", -6, 0)
        val:SetJustifyH("RIGHT")
        return val
    end

    f.valTime  = MakeMetricRow(1, ICON_TIME,  "Gecen Sure",     0.72, 0.88, 1.00)
    f.valKills = MakeMetricRow(2, ICON_KILLS, "Kesilen Mob",    1.00, 0.55, 0.42)
    f.valXP    = MakeMetricRow(3, ICON_XP,    "Kazanilan XP",   0.80, 0.58, 1.00)
    f.valMoney = MakeMetricRow(4, ICON_GOLD,  "Net Altin",      1.00, 0.86, 0.30)
    f.valLoot  = MakeMetricRow(5, ICON_LOOT,  "Toplanan Loot",  0.38, 0.95, 0.58)

    local footSep = f:CreateTexture(nil, "ARTWORK")
    footSep:SetHeight(1)
    footSep:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 8, 24)
    footSep:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -8, 24)
    footSep:SetColorTexture(1.0, 1.0, 1.0, 0.12)

    local statusTxt = f:CreateFontString(nil, "OVERLAY")
    StyleFont(statusTxt, 10, 0.72, 0.78, 0.88)
    statusTxt:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 9, 7)
    statusTxt:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -9, 7)
    statusTxt:SetJustifyH("LEFT")
    f.statusTxt = statusTxt

    f:Hide()
    mainFrame = f
    return f
end

function SessionTracker:UpdateDisplay()
    if not mainFrame or not mainFrame:IsShown() then return end

    local sec = GetElapsedSeconds()
    local hours = sec / 3600

    mainFrame.valTime:SetText(FormatDuration(sec))

    local killsPerHr = (hours > 0.002) and math.floor((killCount / hours) + 0.5) or 0
    if killsPerHr > 0 then
        mainFrame.valKills:SetText(string.format("%d  |cff9aa8bc(%d/sa)|r", killCount, killsPerHr))
    else
        mainFrame.valKills:SetText(tostring(killCount))
    end

    local xpPerHr = (hours > 0.002) and math.floor((xpGained / hours) + 0.5) or 0
    if xpPerHr > 0 then
        mainFrame.valXP:SetText(string.format("%s  |cffb898ff(%s/sa)|r", FormatShortNum(xpGained), FormatShortNum(xpPerHr)))
    else
        mainFrame.valXP:SetText(FormatShortNum(xpGained))
    end

    local moneyPerHr = (hours > 0.002) and math.floor((moneyGained / hours) + 0.5) or 0
    if moneyPerHr > 0 then
        mainFrame.valMoney:SetText(FormatSignedMoney(moneyGained) .. "  |cffc8b878(" .. FormatSignedMoney(moneyPerHr) .. "/sa)|r")
    else
        mainFrame.valMoney:SetText(FormatSignedMoney(moneyGained))
    end

    if lootVendorValue > 0 then
        mainFrame.valLoot:SetText(string.format("%d esya  |cff9aa8bc(~%s)|r", lootCount, FormatSignedMoney(lootVendorValue)))
    else
        mainFrame.valLoot:SetText(string.format("%d esya", lootCount))
    end

    if isRunning then
        mainFrame.startBtn.label:SetText("Durdur")
        mainFrame.startBtn.label:SetTextColor(1.0, 0.40, 0.40)
        mainFrame.startBtn:SetBackdropBorderColor(1.0, 0.35, 0.35, 0.85)
        local etaStr = ""
        if xpPerHr > 0 then
            local okX, curX = ns:SafeGlobal("UnitXP", "player")
            local okM, maxX = ns:SafeGlobal("UnitXPMax", "player")
            if okX and okM and ns:IsSafeNumber(curX) and ns:IsSafeNumber(maxX) and maxX > curX then
                local remMin = math.max(1, math.floor(((maxX - curX) / xpPerHr) * 60 + 0.5))
                etaStr = (remMin >= 60)
                    and string.format("  |  Lv ETA: %.1f sa", remMin / 60)
                    or string.format("  |  Lv ETA: %d dk", remMin)
            end
        end
        mainFrame.statusTxt:SetText("|cff33ff66● Calisiyor|r" .. etaStr)
    elseif elapsedBase > 0 then
        mainFrame.startBtn.label:SetText("Devam")
        mainFrame.startBtn.label:SetTextColor(1.0, 0.86, 0.30)
        mainFrame.startBtn:SetBackdropBorderColor(1.0, 0.84, 0.25, 0.85)
        mainFrame.statusTxt:SetText("|cffffcc33|| Duraklatildi|r")
    else
        mainFrame.startBtn.label:SetText("Baslat")
        mainFrame.startBtn.label:SetTextColor(0.35, 1.0, 0.50)
        mainFrame.startBtn:SetBackdropBorderColor(0.30, 0.95, 0.45, 0.85)
        mainFrame.statusTxt:SetText("Baslat'a basinca sayac baslar.")
    end
end

local function StopTicker()
    if ticker then
        ticker:Cancel()
        ticker = nil
    end
end

local function StartTicker()
    StopTicker()
    if _G.C_Timer and type(_G.C_Timer.NewTicker) == "function" then
        ticker = _G.C_Timer.NewTicker(1.0, function()
            if isRunning then
                SessionTracker:UpdateDisplay()
            end
        end)
    end
end

function SessionTracker:ToggleRun()
    if isRunning then
        elapsedBase = elapsedBase + math.max(0, GetNow() - runStartTime)
        isRunning = false
        StopTicker()
    else
        SnapshotBaselines()
        runStartTime = GetNow()
        isRunning = true
        StartTicker()
    end
    self:UpdateDisplay()
end

function SessionTracker:Reset()
    elapsedBase = 0
    killCount = 0
    xpGained = 0
    moneyGained = 0
    lootCount = 0
    lootVendorValue = 0
    SnapshotBaselines()
    if isRunning then
        runStartTime = GetNow()
    end
    self:UpdateDisplay()
end

function SessionTracker:ApplyPosition()
    local f = EnsureMainFrame()
    if ns:IsInCombat() then
        ns:RunOutOfCombat("session_apply_pos", function() SessionTracker:ApplyPosition() end)
        return
    end
    local pos = (ns.db and ns.db.sessionPos) or ns.DEFAULTS.sessionPos
    f:ClearAllPoints()
    f:SetPoint(pos.point or "BOTTOMLEFT", UIParent, pos.relativePoint or "BOTTOMLEFT", pos.x or 20, pos.y or 180)
    f:SetBackdropColor(0.03, 0.05, 0.09, GetPanelAlpha())
end

function SessionTracker:RefreshVisibility()
    local db = ns.db or ns.DEFAULTS
    local f = EnsureMainFrame()
    f:SetBackdropColor(0.03, 0.05, 0.09, GetPanelAlpha())
    if db.showSessionTracker then
        self:ApplyPosition()
        f:Show()
        self:UpdateDisplay()
    else
        if isRunning then
            elapsedBase = elapsedBase + math.max(0, GetNow() - runStartTime)
            isRunning = false
            StopTicker()
        end
        f:Hide()
    end
end

function SessionTracker:Toggle()
    if not ns.db then return end
    ns.db.showSessionTracker = not ns.db.showSessionTracker
    ns:FireCallback("CONFIG_CHANGED")
    ns:Print("Oturum Sayaci: " .. (ns.db.showSessionTracker and "ACIK" or "KAPALI"))
end

local function RecordKill()
    if not isRunning then return end
    local now = GetNow()
    if (now - lastKillStamp) < 0.25 then return end
    lastKillStamp = now
    killCount = killCount + 1
    SessionTracker:UpdateDisplay()
end

local function OnEvent(_, event, arg1)
    if not isRunning then return end

    if event == "PLAYER_XP_UPDATE" then
        local okX, curX = ns:SafeGlobal("UnitXP", "player")
        local okM, maxX = ns:SafeGlobal("UnitXPMax", "player")
        if okX and ns:IsSafeNumber(curX) then
            if lastXP ~= nil then
                if curX >= lastXP then
                    xpGained = xpGained + (curX - lastXP)
                elseif lastMaxXP ~= nil and lastMaxXP > lastXP then
                    -- Level atlandi
                    xpGained = xpGained + (lastMaxXP - lastXP) + curX
                end
            end
            lastXP = curX
        end
        if okM and ns:IsSafeNumber(maxX) and maxX > 0 then
            lastMaxXP = maxX
        end
        SessionTracker:UpdateDisplay()

    elseif event == "PLAYER_MONEY" then
        local okMon, mon = ns:SafeGlobal("GetMoney")
        if okMon and ns:IsSafeNumber(mon) then
            if lastMoney ~= nil then
                moneyGained = moneyGained + (mon - lastMoney)
            end
            lastMoney = mon
            SessionTracker:UpdateDisplay()
        end

    elseif event == "CHAT_MSG_COMBAT_XP_GAIN" then
        if ns:IsSafeString(arg1) then
            -- Mob kesiminden gelen XP mesaji ("... dies, you gain X experience")
            local low = string.lower(arg1)
            if low:find("dies", 1, true) or low:find("oldu", 1, true) or low:find("experience", 1, true) then
                RecordKill()
            end
        end

    elseif event == "COMBAT_LOG_EVENT_UNFILTERED" then
        local okI, _, subevent, _, srcGUID = ns:SafeGlobal("CombatLogGetCurrentEventInfo")
        if okI and ns:IsSafeString(subevent) and subevent == "PARTY_KILL" then
            if not playerGUID or (ns:IsSafeString(srcGUID) and srcGUID == playerGUID) then
                RecordKill()
            end
        end

    elseif event == "CHAT_MSG_LOOT" then
        if ns:IsSafeString(arg1) then
            local link = arg1:match("(|c%x+|Hitem:.-|h.-|h|r)")
            if link then
                local low = string.lower(arg1)
                -- Sadece kendi topladigimiz loot ("You receive loot:" / "Alinan ganimet:")
                if low:find("you receive", 1, true) or low:find("kazandin", 1, true) or low:find("aldin", 1, true) then
                    local qty = tonumber(arg1:match("x(%d+)")) or 1
                    lootCount = lootCount + qty
                    local okInfo, _, _, _, _, _, _, _, _, _, _, sellPrice = ns:TrySafeC("C_Item", "GetItemInfo", link)
                    if not okInfo then
                        okInfo, _, _, _, _, _, _, _, _, _, _, sellPrice = ns:SafeGlobal("GetItemInfo", link)
                    end
                    if okInfo and ns:IsSafeNumber(sellPrice) and sellPrice > 0 then
                        lootVendorValue = lootVendorValue + (sellPrice * qty)
                    end
                    SessionTracker:UpdateDisplay()
                end
            end
        end
    end
end

ns:RegisterCallback("PLAYER_LOGIN", function()
    if not eventFrame then
        eventFrame = CreateFrame("Frame", "QuestGoToZSessionEventFrame")
        eventFrame:RegisterEvent("PLAYER_XP_UPDATE")
        eventFrame:RegisterEvent("PLAYER_MONEY")
        eventFrame:RegisterEvent("CHAT_MSG_COMBAT_XP_GAIN")
        eventFrame:RegisterEvent("CHAT_MSG_LOOT")
        pcall(eventFrame.RegisterEvent, eventFrame, "COMBAT_LOG_EVENT_UNFILTERED")
        eventFrame:SetScript("OnEvent", OnEvent)
    end
    SnapshotBaselines()
    SessionTracker:RefreshVisibility()
end)

ns:RegisterCallback("CONFIG_CHANGED", function()
    SessionTracker:RefreshVisibility()
end)
