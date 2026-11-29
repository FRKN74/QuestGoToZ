local _, ns = ...

local BankViewer = {}
ns.BankViewer = BankViewer

local COLS = 10
local SLOT_SIZE = 37
local SLOT_GAP = 4

local bankFrame = nil
local bagBankBtn = nil
local slotButtons = {}
local isBankOpen = false
local searchQuery = ""
local bagHooksInstalled = false

local function GetCharKey()
    local okN, name = ns:SafeGlobal("UnitName", "player")
    local okR, realm = ns:SafeGlobal("GetNormalizedRealmName")
    if not (okR and ns:IsSafeString(realm) and realm ~= "") then
        okR, realm = ns:SafeGlobal("GetRealmName")
    end
    return ((okN and ns:IsSafeString(name)) and name or "Player") .. "-" .. ((okR and ns:IsSafeString(realm)) and realm or "Realm")
end

local function GetBankStore(create)
    if type(_G.QuestGoToZDB) ~= "table" then return nil end
    if create then
        _G.QuestGoToZDB.bankCache = _G.QuestGoToZDB.bankCache or {}
    end
    if type(_G.QuestGoToZDB.bankCache) ~= "table" then return nil end
    local key = GetCharKey()
    if create then
        _G.QuestGoToZDB.bankCache[key] = _G.QuestGoToZDB.bankCache[key] or { t = 0, totalSlots = 0, usedSlots = 0, slots = {} }
    end
    return _G.QuestGoToZDB.bankCache[key]
end

local function FormatAge(ts)
    if not ts or ts <= 0 then return "Henuz kaydedilmedi" end
    local okT, now = ns:SafeGlobal("time")
    if not (okT and ns:IsSafeNumber(now)) then return "Kaydedildi" end
    local diff = math.max(0, now - ts)
    if diff < 60 then return "Az once" end
    if diff < 3600 then return string.format("%d dk once", math.floor(diff / 60)) end
    if diff < 86400 then return string.format("%d sa once", math.floor(diff / 3600)) end
    return string.format("%d gun once", math.floor(diff / 86400))
end

local function GetQualityRGB(q)
    if type(_G.GetItemQualityColor) == "function" and ns:IsSafeNumber(q) then
        local ok, r, g, b = pcall(_G.GetItemQualityColor, q)
        if ok and ns:IsSafeNumber(r) then return r, g, b end
    end
    if q == 2 then return 0.12, 1.0, 0.0 end
    if q == 3 then return 0.0, 0.44, 0.87 end
    if q == 4 then return 0.64, 0.21, 0.93 end
    if q == 5 then return 1.0, 0.50, 0.0 end
    return 0.7, 0.7, 0.7
end

-- Banka acikken tum banka slotlarini ve banka cantalarini kaydet
local function BuildBankBagIDList()
    local ids = {}
    local seen = {}
    local function add(id)
        if ns:IsSafeNumber(id) and not seen[id] then
            seen[id] = true
            table.insert(ids, id)
        end
    end

    local bi = _G.Enum and _G.Enum.BagIndex
    if bi then
        add(bi.Bank or -1)
        for i = 1, 7 do
            add(bi["BankBag_" .. i])
        end
        if bi.Reagentbank then add(bi.Reagentbank) end
    else
        add(-1)
        local startBag = (_G.NUM_BAG_SLOTS or 4) + 1
        local numBankBags = _G.NUM_BANKBAGSLOTS or 7
        for b = startBag, startBag + numBankBags - 1 do
            add(b)
        end
    end
    return ids
end

function BankViewer:ScanOpenBank()
    if not isBankOpen then return end
    local bagIDs = BuildBankBagIDList()
    local totalSlots = 0
    local usedSlots = 0
    local slots = {}

    for _, bagID in ipairs(bagIDs) do
        local okN, numSlots = ns:TrySafeC("C_Container", "GetContainerNumSlots", bagID)
        if okN and ns:IsSafeNumber(numSlots) and numSlots > 0 then
            for slot = 1, numSlots do
                totalSlots = totalSlots + 1
                local okI, info = ns:TrySafeC("C_Container", "GetContainerItemInfo", bagID, slot)
                if okI and type(info) == "table" and ns:IsSafeString(info.hyperlink) then
                    usedSlots = usedSlots + 1
                    local iName = info.itemName
                    if not ns:IsSafeString(iName) then
                        local okG, n = ns:TrySafeC("C_Item", "GetItemInfo", info.hyperlink)
                        if okG and ns:IsSafeString(n) then iName = n end
                    end
                    slots[totalSlots] = {
                        icon = info.iconFileID or "Interface\\Icons\\INV_Misc_QuestionMark",
                        count = (ns:IsSafeNumber(info.stackCount) and info.stackCount) or 1,
                        quality = (ns:IsSafeNumber(info.quality) and info.quality) or 1,
                        link = info.hyperlink,
                        name = iName or "",
                    }
                else
                    slots[totalSlots] = false -- Bos slot
                end
            end
        end
    end

    if totalSlots > 0 then
        local store = GetBankStore(true)
        if store then
            local okT, now = ns:SafeGlobal("time")
            store.t = (okT and ns:IsSafeNumber(now)) and now or 0
            store.totalSlots = totalSlots
            store.usedSlots = usedSlots
            store.slots = slots
        end
        if bankFrame and bankFrame:IsShown() then
            self:RefreshUI()
        end
    end
end

-- =================================================================
-- BLIZZARD ORIJINAL OYUN ARAYUZU STILINDE BANKA PENCERESI
-- =================================================================
local function GetOrCreateSlotButton(parent, idx)
    local btn = slotButtons[idx]
    if btn then return btn end

    btn = CreateFrame("Button", nil, parent)
    btn:SetSize(SLOT_SIZE, SLOT_SIZE)

    -- Orijinal Blizzard bos slot arka plani
    local bg = btn:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetTexture("Interface\\Buttons\\UI-EmptySlot-Disabled")
    bg:SetTexCoord(0.14, 0.86, 0.14, 0.86)
    btn.bg = bg

    local icon = btn:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", 2, -2)
    icon:SetPoint("BOTTOMRIGHT", -2, 2)
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    btn.icon = icon

    -- Blizzard standart slot kenarligi
    local normBorder = btn:CreateTexture(nil, "OVERLAY")
    normBorder:SetAllPoints()
    normBorder:SetTexture("Interface\\Buttons\\UI-Quickslot2")
    normBorder:SetTexCoord(0.18, 0.82, 0.18, 0.82)
    btn.normBorder = normBorder

    -- Kalite rengi kenarligi (Uncommon/Rare/Epic/Legendary)
    local qBorder = btn:CreateTexture(nil, "OVERLAY")
    qBorder:SetPoint("TOPLEFT", -1, 1)
    qBorder:SetPoint("BOTTOMRIGHT", 1, -1)
    qBorder:SetTexture("Interface\\Common\\WhiteIconFrame")
    qBorder:Hide()
    btn.qBorder = qBorder

    -- Adet yazisi (Blizzard NumberFontNormalSmall stili)
    local countTxt = btn:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    countTxt:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -3, 3)
    countTxt:SetJustifyH("RIGHT")
    btn.countTxt = countTxt

    local hl = btn:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
    hl:SetBlendMode("ADD")

    btn:SetScript("OnEnter", function(selfB)
        if GameTooltip and selfB.item and selfB.item.link then
            GameTooltip:SetOwner(selfB, "ANCHOR_LEFT")
            pcall(GameTooltip.SetHyperlink, GameTooltip, selfB.item.link)
            GameTooltip:Show()
        end
    end)
    btn:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)
    btn:SetScript("OnClick", function(selfB)
        if selfB.item and selfB.item.link and type(_G.IsShiftKeyDown) == "function" and _G.IsShiftKeyDown() then
            if type(_G.ChatEdit_InsertLink) == "function" then
                pcall(_G.ChatEdit_InsertLink, selfB.item.link)
            end
        end
    end)

    btn:Hide()
    slotButtons[idx] = btn
    return btn
end

local function EnsureBankFrame()
    if bankFrame then return bankFrame end

    -- Blizzard'in kendi resmi BasicFrameTemplateWithInset pencere sablonu
    local f = CreateFrame("Frame", "QuestGoToZBankViewerFrame", UIParent, "BasicFrameTemplateWithInset")
    local width = 24 + COLS * SLOT_SIZE + (COLS - 1) * SLOT_GAP + 24
    f:SetSize(width, 410)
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

    if f.TitleText then
        f.TitleText:SetText("Banka (Onizleme)")
    elseif f.TitleBg then
        local t = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        t:SetPoint("CENTER", f.TitleBg, "CENTER", 0, 0)
        t:SetText("Banka (Onizleme)")
        f.TitleText = t
    end

    -- Blizzard orijinal arama kutusu (SearchBoxTemplate)
    local searchBox = CreateFrame("EditBox", "QuestGoToZBankSearchBox", f, "SearchBoxTemplate")
    searchBox:SetSize(width - 42, 20)
    searchBox:SetPoint("TOPLEFT", f, "TOPLEFT", 20, -30)
    searchBox:SetAutoFocus(false)
    searchBox:SetScript("OnTextChanged", function(selfB)
        if type(_G.SearchBoxTemplate_OnTextChanged) == "function" then
            pcall(_G.SearchBoxTemplate_OnTextChanged, selfB)
        end
        local txt = selfB:GetText() or ""
        searchQuery = string.lower(strtrim and strtrim(txt) or txt:match("^%s*(.-)%s*$"))
        BankViewer:RefreshUI()
    end)
    f.searchBox = searchBox

    -- Blizzard orijinal ScrollFrame
    local scroll = CreateFrame("ScrollFrame", "QuestGoToZBankScrollFrame", f, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -56)
    scroll:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -32, 30)

    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(COLS * SLOT_SIZE + (COLS - 1) * SLOT_GAP, 1)
    scroll:SetScrollChild(child)
    f.scroll = scroll
    f.child = child

    local emptyMsg = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    emptyMsg:SetPoint("CENTER", scroll, "CENTER", 0, 10)
    emptyMsg:SetWidth(width - 70)
    emptyMsg:SetJustifyH("CENTER")
    emptyMsg:SetText("Henuz banka verisi kaydedilmedi.\nBanka NPC'sini bir kez actiginizda tum banka esyalariniz burada gorunur.")
    emptyMsg:Hide()
    f.emptyMsg = emptyMsg

    local footer = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    footer:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 14, 9)
    footer:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -14, 9)
    footer:SetJustifyH("LEFT")
    f.footer = footer

    f:SetScript("OnShow", function()
        BankViewer:RefreshUI()
    end)

    f:Hide()
    bankFrame = f
    return f
end

function BankViewer:RefreshUI()
    if not bankFrame or not bankFrame:IsShown() then return end

    local store = GetBankStore(false)
    local total = (store and store.totalSlots) or 0
    local used = (store and store.usedSlots) or 0
    local slots = (store and store.slots) or {}

    if total == 0 then
        for i = 1, #slotButtons do slotButtons[i]:Hide() end
        bankFrame.emptyMsg:Show()
        bankFrame.footer:SetText("Banka verisi yok — Bankaya bir kez ugrayin.")
        bankFrame.child:SetHeight(1)
        return
    end

    bankFrame.emptyMsg:Hide()
    bankFrame.footer:SetText(string.format("Dolu: %d / %d slot   |   Son ziyaret: %s", used, total, FormatAge(store.t)))

    for i = 1, math.max(total, #slotButtons) do
        local btn = (i <= total) and GetOrCreateSlotButton(bankFrame.child, i) or slotButtons[i]
        if btn and i <= total then
            local col = (i - 1) % COLS
            local row = math.floor((i - 1) / COLS)
            btn:ClearAllPoints()
            btn:SetPoint("TOPLEFT", bankFrame.child, "TOPLEFT", col * (SLOT_SIZE + SLOT_GAP), -(row * (SLOT_SIZE + SLOT_GAP)))

            local item = slots[i]
            if type(item) == "table" and item.link then
                btn.item = item
                btn.icon:SetTexture(item.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
                btn.icon:Show()
                if (item.count or 1) > 1 then
                    btn.countTxt:SetText(tostring(item.count))
                    btn.countTxt:Show()
                else
                    btn.countTxt:Hide()
                end
                if (item.quality or 1) >= 2 then
                    local r, g, b = GetQualityRGB(item.quality)
                    btn.qBorder:SetVertexColor(r, g, b, 0.90)
                    btn.qBorder:Show()
                else
                    btn.qBorder:Hide()
                end

                -- Arama vurgusu (Blizzard cantasi gibi eslesmeyenler solar)
                if searchQuery ~= "" then
                    local nm = string.lower(item.name or "")
                    if nm:find(searchQuery, 1, true) then
                        btn:SetAlpha(1.0)
                    else
                        btn:SetAlpha(0.25)
                    end
                else
                    btn:SetAlpha(1.0)
                end
            else
                btn.item = nil
                btn.icon:Hide()
                btn.countTxt:Hide()
                btn.qBorder:Hide()
                btn:SetAlpha(searchQuery ~= "" and 0.25 or 0.75)
            end
            btn:Show()
        elseif btn then
            btn:Hide()
        end
    end

    local totalRows = math.ceil(total / COLS)
    bankFrame.child:SetHeight(totalRows * (SLOT_SIZE + SLOT_GAP) + 8)
end

function BankViewer:Toggle()
    if ns:IsInCombat() then
        ns:Print("Savas sirasinda banka onizlemesi acilamaz.")
        return
    end
    local f = EnsureBankFrame()
    if f:IsShown() then
        f:Hide()
        return
    end
    f:ClearAllPoints()
    local bag = (_G.ContainerFrameCombinedBags and _G.ContainerFrameCombinedBags:IsShown()) and _G.ContainerFrameCombinedBags
        or (_G.ContainerFrame1 and _G.ContainerFrame1:IsShown() and _G.ContainerFrame1) or nil
    if bag then
        f:SetPoint("TOPRIGHT", bag, "TOPLEFT", -8, 0)
    else
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    end
    f:Show()
end

-- =================================================================
-- CANTADA BLIZZARD STILI "Banka" BUTONU (UIParent-parented, Zero Taint)
-- =================================================================
local function UpdateBagButtonVisibility()
    if ns:IsInCombat() then return end
    local db = ns.db or ns.DEFAULTS
    if db.showOfflineBank == false then
        if bagBankBtn then bagBankBtn:Hide() end
        return
    end

    local anchorBag = nil
    if _G.ContainerFrameCombinedBags and _G.ContainerFrameCombinedBags:IsShown() then
        anchorBag = _G.ContainerFrameCombinedBags
    elseif _G.ContainerFrame1 and _G.ContainerFrame1:IsShown() then
        anchorBag = _G.ContainerFrame1
    end

    if not anchorBag then
        if bagBankBtn then bagBankBtn:Hide() end
        return
    end

    if not bagBankBtn then
        bagBankBtn = CreateFrame("Button", "QuestGoToZBagBankBtn", UIParent, "UIPanelButtonTemplate")
        bagBankBtn:SetSize(64, 20)
        bagBankBtn:SetText("Banka")
        bagBankBtn:SetFrameStrata("HIGH")
        bagBankBtn:SetScript("OnClick", function()
            BankViewer:Toggle()
        end)
        bagBankBtn:SetScript("OnEnter", function(selfB)
            if not GameTooltip then return end
            GameTooltip:SetOwner(selfB, "ANCHOR_TOP")
            GameTooltip:SetText("Bankadaki Esyalar", 1, 0.85, 0.2)
            local st = GetBankStore(false)
            if st and (st.totalSlots or 0) > 0 then
                GameTooltip:AddLine(string.format("Dolu: %d / %d slot (%s)", st.usedSlots or 0, st.totalSlots or 0, FormatAge(st.t)), 0.85, 0.90, 0.96)
            else
                GameTooltip:AddLine("Banka NPC'sini bir kez acinca kaydedilir.", 0.85, 0.75, 0.55)
            end
            GameTooltip:Show()
        end)
        bagBankBtn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    end

    bagBankBtn:ClearAllPoints()
    bagBankBtn:SetPoint("BOTTOMRIGHT", anchorBag, "TOPRIGHT", -24, 1)
    bagBankBtn:Show()
end

local function InstallBagHooks()
    if bagHooksInstalled then return end
    bagHooksInstalled = true

    local targets = { _G.ContainerFrameCombinedBags, _G.ContainerFrame1 }
    for i = 1, #targets do
        local cf = targets[i]
        if type(cf) == "table" and type(cf.HookScript) == "function" then
            cf:HookScript("OnShow", function()
                UpdateBagButtonVisibility()
            end)
            cf:HookScript("OnHide", function()
                if not ns:IsInCombat() then
                    UpdateBagButtonVisibility()
                end
            end)
        end
    end
end

local bankEv = CreateFrame("Frame")
bankEv:RegisterEvent("BANKFRAME_OPENED")
bankEv:RegisterEvent("BANKFRAME_CLOSED")
bankEv:RegisterEvent("PLAYERBANKSLOTS_CHANGED")
bankEv:RegisterEvent("BAG_UPDATE_DELAYED")
bankEv:SetScript("OnEvent", function(_, event)
    if event == "BANKFRAME_OPENED" then
        isBankOpen = true
        BankViewer:ScanOpenBank()
    elseif event == "BANKFRAME_CLOSED" then
        isBankOpen = false
    elseif event == "PLAYERBANKSLOTS_CHANGED" or event == "BAG_UPDATE_DELAYED" then
        if isBankOpen then
            BankViewer:ScanOpenBank()
        end
    end
end)

ns:RegisterCallback("PLAYER_LOGIN", function()
    InstallBagHooks()
    UpdateBagButtonVisibility()
end)

ns:RegisterCallback("CONFIG_CHANGED", function()
    UpdateBagButtonVisibility()
end)
