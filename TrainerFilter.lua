local _, ns = ...

local TrainerFilter = {}
ns.TrainerFilter = TrainerFilter

local FONT_MAIN = "Fonts\\ARIALN.TTF"
local WHITE_TEX = "Interface\\Buttons\\WHITE8X8"

local panel = nil
local rows = {}
local activeCategory = "all" -- "all", "1h", "2h", "armor", "shield", "other"
local onlyAvailable = false
local searchText = ""

local ONE_HAND_LOCS = {
    INVTYPE_WEAPON = true,
    INVTYPE_WEAPONMAINHAND = true,
    INVTYPE_WEAPONOFFHAND = true,
}

local TWO_HAND_LOCS = {
    INVTYPE_2HWEAPON = true,
    INVTYPE_RANGED = true,
    INVTYPE_RANGEDRIGHT = true,
}

local SHIELD_LOCS = {
    INVTYPE_SHIELD = true,
    INVTYPE_HOLDABLE = true,
}

local ARMOR_LOCS = {
    INVTYPE_HEAD = true,
    INVTYPE_SHOULDER = true,
    INVTYPE_CLOAK = true,
    INVTYPE_CHEST = true,
    INVTYPE_ROBE = true,
    INVTYPE_WRIST = true,
    INVTYPE_HAND = true,
    INVTYPE_WAIST = true,
    INVTYPE_LEGS = true,
    INVTYPE_FEET = true,
    INVTYPE_NECK = true,
    INVTYPE_FINGER = true,
    INVTYPE_TRINKET = true,
}

local LOC_LABELS = {
    INVTYPE_WEAPON = "Tek El",
    INVTYPE_WEAPONMAINHAND = "Ana El",
    INVTYPE_WEAPONOFFHAND = "Yan El",
    INVTYPE_2HWEAPON = "Cift El",
    INVTYPE_RANGED = "Menzilli",
    INVTYPE_RANGEDRIGHT = "Menzilli",
    INVTYPE_SHIELD = "Kalkan",
    INVTYPE_HOLDABLE = "Yan El",
    INVTYPE_HEAD = "Kafa",
    INVTYPE_SHOULDER = "Omuz",
    INVTYPE_CLOAK = "Pelerin",
    INVTYPE_CHEST = "Gogus",
    INVTYPE_ROBE = "Gogus",
    INVTYPE_WRIST = "Bilek",
    INVTYPE_HAND = "Eldiven",
    INVTYPE_WAIST = "Kemer",
    INVTYPE_LEGS = "Pantolon",
    INVTYPE_FEET = "Bot",
    INVTYPE_NECK = "Boyun",
    INVTYPE_FINGER = "Yuzuk",
    INVTYPE_TRINKET = "Trinket",
}

local CATEGORIES = {
    { key = "all",    label = "Tumu",    w = 46 },
    { key = "1h",     label = "Tek El",  w = 50 },
    { key = "2h",     label = "Cift El", w = 52 },
    { key = "armor",  label = "Zirh",    w = 44 },
    { key = "shield", label = "Kalkan",  w = 52 },
    { key = "other",  label = "Diger",   w = 48 },
}

local function StyleFont(fs, size, r, g, b)
    fs:SetFont(FONT_MAIN, size or 11, "")
    fs:SetShadowOffset(1, -1)
    fs:SetShadowColor(0, 0, 0, 1)
    if r then fs:SetTextColor(r, g, b) end
end

local function FormatCost(copper)
    copper = math.floor(tonumber(copper) or 0)
    if copper <= 0 then return "Ucretsiz" end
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

local function CreateBtn(parent, w, h, label, onClick)
    local btn = CreateFrame("Button", nil, parent, "BackdropTemplate")
    btn:SetSize(w, h)
    btn:SetBackdrop({
        bgFile = WHITE_TEX,
        edgeFile = WHITE_TEX,
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    btn:SetBackdropColor(0.09, 0.13, 0.21, 0.88)
    btn:SetBackdropBorderColor(1.0, 1.0, 1.0, 0.20)

    local fs = btn:CreateFontString(nil, "OVERLAY")
    StyleFont(fs, 11, 0.92, 0.95, 1.0)
    fs:SetPoint("CENTER", btn, "CENTER", 0, 0)
    fs:SetText(label)
    btn.label = fs

    btn:SetScript("OnEnter", function(selfB)
        selfB:SetBackdropColor(0.16, 0.25, 0.38, 0.95)
    end)
    btn:SetScript("OnLeave", function(selfB)
        selfB:SetBackdropColor(0.09, 0.13, 0.21, 0.88)
    end)
    btn:SetScript("OnClick", onClick)
    return btn
end

local function ClassifyService(idx)
    local okL, link = ns:SafeGlobal("GetTrainerServiceItemLink", idx)
    local equipLoc = nil
    local itemIcon = nil

    if okL and ns:IsSafeString(link) and link ~= "" then
        local okInst, _, _, _, eLoc, ic = ns:TrySafeC("C_Item", "GetItemInfoInstant", link)
        if not okInst then
            okInst, _, _, _, eLoc, ic = ns:SafeGlobal("GetItemInfoInstant", link)
        end
        if okInst then
            equipLoc = ns:IsSafeString(eLoc) and eLoc or nil
            itemIcon = ic
        end
    end

    local cat = "other"
    if equipLoc then
        if ONE_HAND_LOCS[equipLoc] then
            cat = "1h"
        elseif TWO_HAND_LOCS[equipLoc] then
            cat = "2h"
        elseif SHIELD_LOCS[equipLoc] then
            cat = "shield"
        elseif ARMOR_LOCS[equipLoc] then
            cat = "armor"
        end
    end

    local tag = (equipLoc and LOC_LABELS[equipLoc]) or ""
    return cat, tag, (okL and ns:IsSafeString(link)) and link or nil, itemIcon
end

local function CollectTrainerServices()
    local okN, num = ns:SafeGlobal("GetNumTrainerServices")
    if not (okN and ns:IsSafeNumber(num) and num > 0) then
        return {}
    end

    local results = {}
    local q = searchText

    for i = 1, num do
        local okI, sName, sSub, sType = ns:SafeGlobal("GetTrainerServiceInfo", i)
        if okI and ns:IsSafeString(sName) and sType ~= "header" then
            local cat, tag, link, itemIcon = ClassifyService(i)
            local okIcon, srvIcon = ns:SafeGlobal("GetTrainerServiceIcon", i)
            local okCost, moneyCost = ns:SafeGlobal("GetTrainerServiceCost", i)
            local okSkill, reqSkillName, reqSkillLvl = ns:SafeGlobal("GetTrainerServiceSkillReq", i)

            local passCat = (activeCategory == "all") or (cat == activeCategory)
            local passAvail = (not onlyAvailable) or (sType == "available")
            local passSearch = true
            if q ~= "" then
                local hay = string.lower(sName .. " " .. (tag or "") .. " " .. (ns:IsSafeString(sSub) and sSub or ""))
                passSearch = (hay:find(q, 1, true) ~= nil)
            end

            if passCat and passAvail and passSearch then
                table.insert(results, {
                    index = i,
                    name = sName,
                    sub = ns:IsSafeString(sSub) and sSub or "",
                    sType = ns:IsSafeString(sType) and sType or "unavailable",
                    cat = cat,
                    tag = tag,
                    link = link,
                    icon = itemIcon or (okIcon and srvIcon) or "Interface\\Icons\\INV_Misc_QuestionMark",
                    cost = (okCost and ns:IsSafeNumber(moneyCost)) and moneyCost or 0,
                    reqSkill = (okSkill and ns:IsSafeNumber(reqSkillLvl) and reqSkillLvl > 0) and reqSkillLvl or 0,
                    reqSkillName = (okSkill and ns:IsSafeString(reqSkillName)) and reqSkillName or "",
                })
            end
        end
    end

    -- Once ogrenilebilir (available), sonra gelecek (unavailable), en son ogrenilmis (used)
    local typeOrder = { available = 1, unavailable = 2, used = 3 }
    table.sort(results, function(a, b)
        local oa = typeOrder[a.sType] or 2
        local ob = typeOrder[b.sType] or 2
        if oa ~= ob then return oa < ob end
        if a.reqSkill ~= b.reqSkill then return a.reqSkill < b.reqSkill end
        return a.name < b.name
    end)

    return results
end

local function GetOrCreateRow(parent, idx)
    local row = rows[idx]
    if row then return row end

    row = CreateFrame("Button", nil, parent, "BackdropTemplate")
    row:SetSize(316, 34)
    row:SetBackdrop({
        bgFile = WHITE_TEX,
        edgeFile = WHITE_TEX,
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    row:SetBackdropColor(0.07, 0.10, 0.16, 0.80)
    row:SetBackdropBorderColor(1.0, 1.0, 1.0, 0.10)

    local icon = row:CreateTexture(nil, "ARTWORK")
    icon:SetSize(26, 26)
    icon:SetPoint("LEFT", row, "LEFT", 5, 0)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.icon = icon

    local nameTxt = row:CreateFontString(nil, "OVERLAY")
    StyleFont(nameTxt, 11, 1, 1, 1)
    nameTxt:SetPoint("TOPLEFT", icon, "TOPRIGHT", 6, -1)
    nameTxt:SetPoint("RIGHT", row, "RIGHT", -72, 0)
    nameTxt:SetJustifyH("LEFT")
    nameTxt:SetWordWrap(false)
    row.nameTxt = nameTxt

    local subTxt = row:CreateFontString(nil, "OVERLAY")
    StyleFont(subTxt, 10, 0.72, 0.80, 0.90)
    subTxt:SetPoint("BOTTOMLEFT", icon, "BOTTOMRIGHT", 6, 1)
    subTxt:SetJustifyH("LEFT")
    row.subTxt = subTxt

    local costTxt = row:CreateFontString(nil, "OVERLAY")
    StyleFont(costTxt, 10, 1.0, 0.90, 0.55)
    costTxt:SetPoint("RIGHT", row, "RIGHT", -6, 0)
    costTxt:SetJustifyH("RIGHT")
    row.costTxt = costTxt

    row:SetScript("OnEnter", function(selfR)
        selfR:SetBackdropBorderColor(0.45, 0.85, 1.0, 0.78)
        if not (GameTooltip and selfR.data) then return end
        GameTooltip:SetOwner(selfR, "ANCHOR_RIGHT")
        if selfR.data.link then
            pcall(GameTooltip.SetHyperlink, GameTooltip, selfR.data.link)
        elseif type(GameTooltip.SetTrainerService) == "function" then
            pcall(GameTooltip.SetTrainerService, GameTooltip, selfR.data.index)
        else
            GameTooltip:SetText(selfR.data.name, 1, 0.85, 0.2)
        end
        if selfR.data.sType == "available" then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Sol tik: Bu tarifi ogren", 0.35, 1.0, 0.50)
        end
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function(selfR)
        selfR:SetBackdropBorderColor(1.0, 1.0, 1.0, 0.10)
        if GameTooltip then GameTooltip:Hide() end
    end)
    row:SetScript("OnClick", function(selfR)
        local d = selfR.data
        if not d then return end
        if type(_G.IsShiftKeyDown) == "function" and _G.IsShiftKeyDown() and d.link and type(_G.ChatEdit_InsertLink) == "function" then
            pcall(_G.ChatEdit_InsertLink, d.link)
            return
        end
        if d.sType == "available" and type(_G.BuyTrainerService) == "function" then
            pcall(_G.BuyTrainerService, d.index)
        elseif d.sType == "used" then
            ns:Print("Bu tarif zaten ogrenilmis: " .. d.name)
        else
            ns:Print("Bu tarif icin gereken skill henuz yeterli degil: " .. d.name)
        end
    end)

    row:Hide()
    rows[idx] = row
    return row
end

local function EnsurePanel()
    if panel then return panel end

    local f = CreateFrame("Frame", "QuestGoToZTrainerFilterFrame", UIParent, "BackdropTemplate")
    f:SetSize(340, 424)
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
    f:SetBackdropColor(0.03, 0.05, 0.09, 0.92)
    f:SetBackdropBorderColor(1.0, 1.0, 1.0, 0.24)

    local title = f:CreateFontString(nil, "OVERLAY")
    StyleFont(title, 13, 1.0, 0.86, 0.35)
    title:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -10)
    title:SetText("Egitmen Filtresi (Frkn)")
    f.title = title

    local countTxt = f:CreateFontString(nil, "OVERLAY")
    StyleFont(countTxt, 10, 0.72, 0.82, 0.92)
    countTxt:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, -12)
    f.countTxt = countTxt

    -- Kategori butonlari (Tumu | Tek El | Cift El | Zirh | Kalkan | Diger)
    f.catBtns = {}
    local curX = 10
    for i = 1, #CATEGORIES do
        local c = CATEGORIES[i]
        local b = CreateBtn(f, c.w, 20, c.label, function()
            activeCategory = c.key
            TrainerFilter:Refresh()
        end)
        b:SetPoint("TOPLEFT", f, "TOPLEFT", curX, -32)
        curX = curX + c.w + 4
        f.catBtns[c.key] = b
    end

    -- Arama kutusu + Sadece Ogrenilebilir butonu
    local searchBox = CreateFrame("EditBox", "QuestGoToZTrainerSearchBox", f, "InputBoxTemplate")
    searchBox:SetSize(188, 20)
    searchBox:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -58)
    searchBox:SetAutoFocus(false)
    searchBox:SetScript("OnTextChanged", function(selfB)
        local txt = selfB:GetText() or ""
        searchText = string.lower(strtrim and strtrim(txt) or txt:match("^%s*(.-)%s*$"))
        TrainerFilter:Refresh()
    end)
    searchBox:SetScript("OnEscapePressed", function(selfB) selfB:ClearFocus() end)
    searchBox:SetScript("OnEnterPressed", function(selfB) selfB:ClearFocus() end)
    f.searchBox = searchBox

    local ph = searchBox:CreateFontString(nil, "OVERLAY")
    StyleFont(ph, 10, 0.55, 0.62, 0.72)
    ph:SetPoint("LEFT", searchBox, "LEFT", 4, 0)
    ph:SetText("Tarif ara (orn: sword, axe)...")
    searchBox:HookScript("OnTextChanged", function(selfB)
        ph:SetShown((selfB:GetText() or "") == "")
    end)

    local availBtn = CreateBtn(f, 120, 20, "Tumu (Yesil/Kirmizi)", function()
        onlyAvailable = not onlyAvailable
        TrainerFilter:Refresh()
    end)
    availBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -10, -58)
    f.availBtn = availBtn

    -- Liste alani
    local scroll = CreateFrame("ScrollFrame", "QuestGoToZTrainerScroll", f)
    scroll:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -86)
    scroll:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -10, 24)
    scroll:EnableMouseWheel(true)

    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(316, 1)
    scroll:SetScrollChild(child)
    scroll:SetScript("OnMouseWheel", function(selfS, delta)
        local cur = selfS:GetVerticalScroll() or 0
        local maxS = selfS:GetVerticalScrollRange() or 0
        selfS:SetVerticalScroll(math.max(0, math.min(maxS, cur - delta * 74)))
    end)
    f.scroll = scroll
    f.child = child

    local emptyTxt = f:CreateFontString(nil, "OVERLAY")
    StyleFont(emptyTxt, 11, 0.70, 0.76, 0.86)
    emptyTxt:SetPoint("CENTER", scroll, "CENTER", 0, 10)
    emptyTxt:SetText("Bu filtreye uygun tarif bulunamadi.")
    emptyTxt:Hide()
    f.emptyTxt = emptyTxt

    local foot = f:CreateFontString(nil, "OVERLAY")
    StyleFont(foot, 10, 0.65, 0.72, 0.82)
    foot:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 12, 7)
    foot:SetText("Sol tik: Tarifi ogren  |  Hover: Esya statlari  |  Shift+Tik: Link")

    f:Hide()
    panel = f
    return f
end

function TrainerFilter:Refresh()
    if not panel or not panel:IsShown() then return end

    for key, btn in pairs(panel.catBtns) do
        if key == activeCategory then
            btn:SetBackdropBorderColor(1.0, 0.85, 0.25, 0.95)
            btn.label:SetTextColor(1.0, 0.88, 0.35)
        else
            btn:SetBackdropBorderColor(1.0, 1.0, 1.0, 0.18)
            btn.label:SetTextColor(0.85, 0.90, 0.96)
        end
    end

    if onlyAvailable then
        panel.availBtn.label:SetText("Sadece Ogrenilebilir")
        panel.availBtn.label:SetTextColor(0.35, 1.0, 0.50)
        panel.availBtn:SetBackdropBorderColor(0.30, 0.95, 0.45, 0.85)
    else
        panel.availBtn.label:SetText("Tum Seviyeler")
        panel.availBtn.label:SetTextColor(0.92, 0.95, 1.0)
        panel.availBtn:SetBackdropBorderColor(1.0, 1.0, 1.0, 0.20)
    end

    local list = CollectTrainerServices()
    panel.countTxt:SetText(string.format("%d tarif", #list))

    if #list == 0 then
        for i = 1, #rows do rows[i]:Hide() end
        panel.emptyTxt:Show()
        panel.child:SetHeight(1)
        return
    end

    panel.emptyTxt:Hide()
    local maxShow = math.min(#list, 100)
    for i = 1, math.max(maxShow, #rows) do
        local row = (i <= maxShow) and GetOrCreateRow(panel.child, i) or rows[i]
        local d = (i <= maxShow) and list[i] or nil
        if row and d then
            row.data = d
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", panel.child, "TOPLEFT", 0, -((i - 1) * 37))
            row.icon:SetTexture(d.icon)
            row.nameTxt:SetText(d.name)

            if d.sType == "available" then
                row.nameTxt:SetTextColor(0.35, 1.0, 0.50)
            elseif d.sType == "used" then
                row.nameTxt:SetTextColor(0.55, 0.58, 0.64)
            else
                row.nameTxt:SetTextColor(1.0, 0.42, 0.42)
            end

            local parts = {}
            if d.tag ~= "" then table.insert(parts, "[" .. d.tag .. "]") end
            if d.reqSkill > 0 then table.insert(parts, "Skill " .. d.reqSkill) end
            if d.sType == "used" then table.insert(parts, "Ogrenildi") end
            row.subTxt:SetText(table.concat(parts, "  •  "))
            row.costTxt:SetText(d.sType == "used" and "|cff888888-|r" or FormatCost(d.cost))
            row:Show()
        elseif row then
            row:Hide()
        end
    end
    panel.child:SetHeight(maxShow * 37 + 4)
    panel.scroll:SetVerticalScroll(0)
end

local function AnchorAndShow()
    local db = ns.db or ns.DEFAULTS
    if db.showTrainerFilter == false or ns:IsInCombat() then
        if panel then panel:Hide() end
        return
    end
    local f = EnsurePanel()
    f:ClearAllPoints()
    if _G.ClassTrainerFrame and _G.ClassTrainerFrame:IsShown() then
        f:SetPoint("TOPLEFT", _G.ClassTrainerFrame, "TOPRIGHT", 6, 0)
    else
        f:SetPoint("CENTER", UIParent, "CENTER", 240, 0)
    end
    f:Show()
    TrainerFilter:Refresh()
end

local evFrame = CreateFrame("Frame")
evFrame:RegisterEvent("TRAINER_SHOW")
evFrame:RegisterEvent("TRAINER_UPDATE")
evFrame:RegisterEvent("TRAINER_CLOSED")
evFrame:SetScript("OnEvent", function(_, event)
    if event == "TRAINER_SHOW" then
        AnchorAndShow()
        if _G.C_Timer and type(_G.C_Timer.After) == "function" then
            _G.C_Timer.After(0.15, function()
                if panel and panel:IsShown() then TrainerFilter:Refresh() end
            end)
        end
    elseif event == "TRAINER_UPDATE" then
        if panel and panel:IsShown() then
            TrainerFilter:Refresh()
        end
    elseif event == "TRAINER_CLOSED" then
        if panel then panel:Hide() end
    end
end)

ns:RegisterCallback("CONFIG_CHANGED", function()
    if ns.db and ns.db.showTrainerFilter == false and panel then
        panel:Hide()
    end
end)
