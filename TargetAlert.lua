local _, ns = ...

local TargetAlert = {}
ns.TargetAlert = TargetAlert

local FONT_MAIN = "Fonts\\ARIALN.TTF"
local WHITE_TEX = "Interface\\Buttons\\WHITE8X8"
local ICON_TARGET = "Interface\\Icons\\Ability_Hunter_SniperShot"

local MAX_ROWS = 8
local ROW_HEIGHT = 20
local ROW_GAP = 2
local HEADER_HEIGHT = 22
local SCAN_INTERVAL = 0.25

local mainFrame = nil
local rows = {}
local scanTicker = nil
local eventFrame = nil
local testMode = false

-- Onceden uretilmis taranacak unit listesi (GC uretmez)
local SCAN_UNITS = { "target", "focus" }
for i = 1, 40 do SCAN_UNITS[#SCAN_UNITS + 1] = "nameplate" .. i end
for i = 1, 5 do SCAN_UNITS[#SCAN_UNITS + 1] = "boss" .. i end
for i = 1, 5 do SCAN_UNITS[#SCAN_UNITS + 1] = "arena" .. i end
for i = 1, 4 do SCAN_UNITS[#SCAN_UNITS + 1] = "party" .. i .. "target" end

local TARGET_OF = {}
for i = 1, #SCAN_UNITS do
    TARGET_OF[SCAN_UNITS[i]] = SCAN_UNITS[i] .. "target"
end

local function IsReadable(v)
    if type(_G.issecretvalue) == "function" then
        local ok, sec = pcall(_G.issecretvalue, v)
        if not ok or sec then return false end
    end
    return v ~= nil
end

local function SafeBool(fn, ...)
    local ok, res = ns:SafeGlobal(fn, ...)
    return ok and IsReadable(res) and res == true
end

local function StyleFont(fs, size, r, g, b)
    fs:SetFont(FONT_MAIN, size or 11, "")
    fs:SetShadowOffset(1, -1)
    fs:SetShadowColor(0, 0, 0, 1)
    if r then fs:SetTextColor(r, g, b) end
end

local function GetPanelAlpha()
    local db = ns.db or ns.DEFAULTS
    local pct = (db and ns:IsSafeNumber(db.panelAlpha)) and db.panelAlpha or 35
    return math.max(0.20, math.min(0.92, pct / 100))
end

local function CreateRow(parent, idx)
    local row = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    row:SetHeight(ROW_HEIGHT)
    row:SetBackdrop({
        bgFile = WHITE_TEX,
        edgeFile = WHITE_TEX,
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    row:SetBackdropColor(0.14, 0.04, 0.05, 0.72)
    row:SetBackdropBorderColor(1.0, 0.25, 0.25, 0.32)

    local leftTxt = row:CreateFontString(nil, "OVERLAY")
    StyleFont(leftTxt, 11, 1.0, 0.92, 0.92)
    leftTxt:SetPoint("LEFT", row, "LEFT", 6, 0)
    leftTxt:SetPoint("RIGHT", row, "RIGHT", -68, 0)
    leftTxt:SetJustifyH("LEFT")
    leftTxt:SetWordWrap(false)
    row.leftTxt = leftTxt

    local rightTxt = row:CreateFontString(nil, "OVERLAY")
    StyleFont(rightTxt, 10, 1.0, 0.78, 0.30)
    rightTxt:SetPoint("RIGHT", row, "RIGHT", -6, 0)
    rightTxt:SetJustifyH("RIGHT")
    row.rightTxt = rightTxt

    row:Hide()
    rows[idx] = row
    return row
end

local function EnsureMainFrame()
    if mainFrame then return mainFrame end

    local f = CreateFrame("Frame", "QuestGoToZTargetAlertFrame", UIParent, "BackdropTemplate")
    f:SetSize(230, HEADER_HEIGHT + 8)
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
    f:SetBackdropColor(0.05, 0.02, 0.03, GetPanelAlpha())
    f:SetBackdropBorderColor(1.0, 0.26, 0.26, 0.55)

    f:SetScript("OnDragStart", function(selfF)
        if ns:IsInCombat() or (ns.db and ns.db.locked) then return end
        selfF:StartMoving()
    end)
    f:SetScript("OnDragStop", function(selfF)
        selfF:StopMovingOrSizing()
        local p, _, rp, x, y = selfF:GetPoint(1)
        if ns.db and p then
            ns.db.targetAlertPos = {
                point = p,
                relativePoint = rp or p,
                x = math.floor((x or 0) + 0.5),
                y = math.floor((y or 0) + 0.5),
            }
        end
    end)

    local header = CreateFrame("Frame", nil, f)
    header:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    header:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -1)
    header:SetHeight(HEADER_HEIGHT)

    local hBg = header:CreateTexture(nil, "BACKGROUND")
    hBg:SetAllPoints()
    hBg:SetColorTexture(0.22, 0.05, 0.06, 0.80)

    local hIcon = header:CreateTexture(nil, "ARTWORK")
    hIcon:SetSize(14, 14)
    hIcon:SetPoint("LEFT", header, "LEFT", 6, 0)
    hIcon:SetTexture(ICON_TARGET)
    hIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    local title = header:CreateFontString(nil, "OVERLAY")
    StyleFont(title, 11, 1.0, 0.38, 0.38)
    title:SetPoint("LEFT", hIcon, "RIGHT", 5, 0)
    title:SetText("Bana Nisan Alanlar (0)")
    f.title = title

    for i = 1, MAX_ROWS do
        CreateRow(f, i)
    end

    f:Hide()
    mainFrame = f
    return f
end

function TargetAlert:ApplyPosition()
    local f = EnsureMainFrame()
    if ns:IsInCombat() then
        ns:RunOutOfCombat("target_alert_pos", function() TargetAlert:ApplyPosition() end)
        return
    end
    local pos = (ns.db and ns.db.targetAlertPos) or ns.DEFAULTS.targetAlertPos
    f:ClearAllPoints()
    f:SetPoint(pos.point or "CENTER", UIParent, pos.relativePoint or "CENTER", pos.x or -230, pos.y or 110)
    f:SetBackdropColor(0.05, 0.02, 0.03, GetPanelAlpha())
end

local function CollectTargeters()
    local db = ns.db or ns.DEFAULTS
    local enemiesOnly = (db.targetAlertEnemiesOnly ~= false)
    local list = {}
    local seenGUID = {}
    local seenUnits = {}

    for i = 1, #SCAN_UNITS do
        local u = SCAN_UNITS[i]
        if SafeBool("UnitExists", u) and not SafeBool("UnitIsUnit", u, "player") and not SafeBool("UnitIsDeadOrGhost", u) then
            local canAtk = SafeBool("UnitCanAttack", "player", u)
            if (not enemiesOnly) or canAtk then
                local uTarget = TARGET_OF[u]
                if SafeBool("UnitExists", uTarget) and SafeBool("UnitIsUnit", uTarget, "player") then
                    -- Tekrar eklemeyi onle (once GUID, yoksa UnitIsUnit)
                    local duplicate = false
                    local okG, guid = ns:SafeGlobal("UnitGUID", u)
                    if okG and IsReadable(guid) and type(guid) == "string" then
                        if seenGUID[guid] then
                            duplicate = true
                        else
                            seenGUID[guid] = true
                        end
                    else
                        for j = 1, #seenUnits do
                            if SafeBool("UnitIsUnit", u, seenUnits[j]) then
                                duplicate = true
                                break
                            end
                        end
                    end

                    if not duplicate then
                        seenUnits[#seenUnits + 1] = u
                        local okN, name = ns:SafeGlobal("UnitName", u)
                        local safeName = (okN and IsReadable(name) and type(name) == "string") and name or "Bilinmeyen"
                        local okL, lvl = ns:SafeGlobal("UnitLevel", u)
                        local lvlStr = (okL and IsReadable(lvl) and type(lvl) == "number")
                            and (lvl < 0 and "??" or tostring(lvl)) or "?"
                        local isPlayer = SafeBool("UnitIsPlayer", u)
                        local okCl, clsf = ns:SafeGlobal("UnitClassification", u)
                        local clsTag = ""
                        if isPlayer then
                            clsTag = "|cffff3333[PvP]|r "
                        elseif okCl and IsReadable(clsf) and (clsf == "worldboss" or clsf == "rareelite" or clsf == "elite") then
                            clsTag = "|cffffaa22[E]|r "
                        end

                        -- Sinif / dusman rengi
                        local r, g, b = 1.0, 0.86, 0.86
                        if isPlayer then
                            local okC, _, classFile = ns:SafeGlobal("UnitClass", u)
                            if okC and IsReadable(classFile) and _G.RAID_CLASS_COLORS and _G.RAID_CLASS_COLORS[classFile] then
                                local c = _G.RAID_CLASS_COLORS[classFile]
                                r, g, b = c.r, c.g, c.b
                            end
                        elseif not canAtk then
                            r, g, b = 0.50, 0.95, 0.60
                        end

                        -- Su an buyu atiyorsa (cast/channel) goster
                        local castStr = ""
                        local okCast, castName = ns:SafeGlobal("UnitCastingInfo", u)
                        if not (okCast and IsReadable(castName) and type(castName) == "string" and castName ~= "") then
                            okCast, castName = ns:SafeGlobal("UnitChannelInfo", u)
                        end
                        if okCast and IsReadable(castName) and type(castName) == "string" and castName ~= "" then
                            castStr = "|cffffcc33" .. castName:sub(1, 14) .. "|r"
                        else
                            castStr = "|cffb8c4d6Lv " .. lvlStr .. "|r"
                        end

                        list[#list + 1] = {
                            text = clsTag .. safeName,
                            right = castStr,
                            r = r, g = g, b = b,
                            isPlayer = isPlayer,
                        }
                    end
                end
            end
        end
    end

    -- Once PvP oyuncular, sonra moblar
    table.sort(list, function(a, b)
        if a.isPlayer ~= b.isPlayer then return a.isPlayer end
        return a.text < b.text
    end)

    return list
end

local function BuildTestList()
    return {
        { text = "|cffff3333[PvP]|r Golgerogue", right = "|cffb8c4d6Lv 60|r", r = 1.0, g = 0.96, b = 0.41, isPlayer = true },
        { text = "|cffffaa22[E]|r Scarlet Myrmidon", right = "|cffffcc33Strike|r", r = 1.0, g = 0.85, b = 0.85, isPlayer = false },
        { text = "Scarlet Wizard", right = "|cffffcc33Fireball|r", r = 1.0, g = 0.85, b = 0.85, isPlayer = false },
    }
end

function TargetAlert:Update()
    local db = ns.db or ns.DEFAULTS
    if not db.showTargetAlert then
        if mainFrame then mainFrame:Hide() end
        return
    end

    local f = EnsureMainFrame()
    local items = testMode and BuildTestList() or CollectTargeters()

    if #items == 0 then
        f:Hide()
        return
    end

    local shown = math.min(#items, MAX_ROWS)
    f.title:SetText(string.format("Bana Nisan Alanlar (%d)", #items))
    f:SetHeight(HEADER_HEIGHT + 8 + shown * (ROW_HEIGHT + ROW_GAP) - ROW_GAP)

    for i = 1, MAX_ROWS do
        local row = rows[i]
        local e = (i <= shown) and items[i] or nil
        if e then
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", f, "TOPLEFT", 5, -(HEADER_HEIGHT + 4 + (i - 1) * (ROW_HEIGHT + ROW_GAP)))
            row:SetPoint("TOPRIGHT", f, "TOPRIGHT", -5, -(HEADER_HEIGHT + 4 + (i - 1) * (ROW_HEIGHT + ROW_GAP)))
            row.leftTxt:SetText(e.text)
            row.leftTxt:SetTextColor(e.r, e.g, e.b)
            row.rightTxt:SetText(e.right)
            if e.isPlayer then
                row:SetBackdropColor(0.28, 0.05, 0.06, 0.85)
                row:SetBackdropBorderColor(1.0, 0.25, 0.25, 0.78)
            else
                row:SetBackdropColor(0.12, 0.04, 0.05, 0.72)
                row:SetBackdropBorderColor(1.0, 0.35, 0.35, 0.30)
            end
            row:Show()
        else
            row:Hide()
        end
    end

    f:Show()
end

local function StopRuntime()
    if scanTicker then scanTicker:Cancel(); scanTicker = nil end
    if eventFrame then eventFrame:UnregisterAllEvents() end
    testMode = false
    if mainFrame then mainFrame:Hide() end
end

local function StartRuntime()
    if not eventFrame then
        eventFrame = CreateFrame("Frame", "QuestGoToZTargetAlertEventFrame")
        eventFrame:SetScript("OnEvent", function()
            TargetAlert:Update()
        end)
    end
    eventFrame:RegisterEvent("UNIT_TARGET")
    eventFrame:RegisterEvent("PLAYER_TARGET_CHANGED")
    eventFrame:RegisterEvent("NAME_PLATE_UNIT_ADDED")
    eventFrame:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
    eventFrame:RegisterEvent("UNIT_SPELLCAST_START")
    eventFrame:RegisterEvent("UNIT_SPELLCAST_STOP")

    if not scanTicker and _G.C_Timer and type(_G.C_Timer.NewTicker) == "function" then
        scanTicker = _G.C_Timer.NewTicker(SCAN_INTERVAL, function()
            if ns.db and ns.db.showTargetAlert then
                TargetAlert:Update()
            end
        end)
    end
end

function TargetAlert:RefreshState()
    local db = ns.db or ns.DEFAULTS
    if not db.showTargetAlert then
        StopRuntime()
        return
    end
    EnsureMainFrame()
    self:ApplyPosition()
    StartRuntime()
    self:Update()
end

function TargetAlert:Toggle()
    if not ns.db then return end
    ns.db.showTargetAlert = not ns.db.showTargetAlert
    ns:FireCallback("CONFIG_CHANGED")
    ns:Print("Bana Nisan Alanlar: " .. (ns.db.showTargetAlert and "ACIK" or "KAPALI"))
end

function TargetAlert:ToggleTest()
    if not ns.db then return end
    if not ns.db.showTargetAlert then
        ns.db.showTargetAlert = true
        self:RefreshState()
    end
    testMode = not testMode
    self:Update()
    ns:Print("Bana Nisan Alanlar Test: " .. (testMode and "ACIK" or "KAPALI"))
end

ns:RegisterCallback("PLAYER_LOGIN", function()
    TargetAlert:RefreshState()
end)

ns:RegisterCallback("CONFIG_CHANGED", function()
    TargetAlert:RefreshState()
end)
