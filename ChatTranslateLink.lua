local _, ns = ...

local ChatTr = {}
ns.ChatTr = ChatTr

local FONT_MAIN = "Fonts\\ARIALN.TTF"
local WHITE_TEX = "Interface\\Buttons\\WHITE8X8"

local MAX_CACHE = 200
local msgCache = {}
local nextMsgID = 0
local popupFrame = nil
local filtersInstalled = false

local WATCHED_EVENTS = {
    "CHAT_MSG_SAY",
    "CHAT_MSG_YELL",
    "CHAT_MSG_PARTY",
    "CHAT_MSG_PARTY_LEADER",
    "CHAT_MSG_RAID",
    "CHAT_MSG_RAID_LEADER",
    "CHAT_MSG_INSTANCE_CHAT",
    "CHAT_MSG_INSTANCE_CHAT_LEADER",
    "CHAT_MSG_WHISPER",
    "CHAT_MSG_GUILD",
    "CHAT_MSG_OFFICER",
}

local function CleanLinks(msg)
    if not ns:IsSafeString(msg) then return "" end
    local s = msg:gsub("|c%x%x%x%x%x%x%x%x|H.-|h(.-)|h|r", "%1")
    s = s:gsub("|H.-|h(.-)|h", "%1")
    s = s:gsub("|c%x%x%x%x%x%x%x%x", "")
    s = s:gsub("|r", "")
    return s
end

local function StripRealm(name)
    if not ns:IsSafeString(name) then return "" end
    return name:match("^([^%-]+)") or name
end

local function EnsurePopup()
    if popupFrame then return popupFrame end

    local f = CreateFrame("Frame", "QuestGoToZChatTrBox", UIParent, "BackdropTemplate")
    f:SetSize(420, 96)
    f:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 28, 220)
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(s) s:StartMoving() end)
    f:SetScript("OnDragStop", function(s) s:StopMovingOrSizing() end)

    f:SetBackdrop({
        bgFile = WHITE_TEX,
        edgeFile = WHITE_TEX,
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    f:SetBackdropColor(0.03, 0.05, 0.09, 0.94)
    f:SetBackdropBorderColor(0.35, 0.80, 1.0, 0.75)

    local hdr = f:CreateFontString(nil, "OVERLAY")
    hdr:SetFont(FONT_MAIN, 12, "")
    hdr:SetShadowOffset(1, -1)
    hdr:SetShadowColor(0, 0, 0, 1)
    hdr:SetTextColor(1.0, 0.86, 0.35)
    hdr:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -8)
    hdr:SetPoint("RIGHT", f, "RIGHT", -28, 0)
    hdr:SetJustifyH("LEFT")
    hdr:SetWordWrap(false)
    f.hdr = hdr

    local closeBtn = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -2, -2)

    local boxBg = CreateFrame("Frame", nil, f, "BackdropTemplate")
    boxBg:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -28)
    boxBg:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -10, 22)
    boxBg:SetBackdrop({
        bgFile = WHITE_TEX,
        edgeFile = WHITE_TEX,
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    boxBg:SetBackdropColor(0.06, 0.09, 0.14, 0.95)
    boxBg:SetBackdropBorderColor(1.0, 1.0, 1.0, 0.16)

    local eb = CreateFrame("EditBox", "QuestGoToZChatTrEditBox", boxBg)
    eb:SetMultiLine(true)
    eb:SetPoint("TOPLEFT", boxBg, "TOPLEFT", 6, -5)
    eb:SetPoint("BOTTOMRIGHT", boxBg, "BOTTOMRIGHT", -6, 5)
    eb:SetFont(FONT_MAIN, 12, "")
    eb:SetTextColor(0.95, 0.97, 1.0)
    eb:SetAutoFocus(true)
    eb:SetScript("OnEscapePressed", function() f:Hide() end)
    eb:SetScript("OnEnterPressed", function() f:Hide() end)
    f.editBox = eb

    local hint = f:CreateFontString(nil, "OVERLAY")
    hint:SetFont(FONT_MAIN, 10, "")
    hint:SetShadowOffset(1, -1)
    hint:SetShadowColor(0, 0, 0, 1)
    hint:SetTextColor(0.45, 0.88, 1.0)
    hint:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 10, 6)
    hint:SetText("Alt + R: Turkceye cevir  |  ESC veya Enter: Kapat")

    f:Hide()
    popupFrame = f
    return f
end

function ChatTr:OpenForID(id)
    local rec = msgCache[id]
    if not rec then return end

    local f = EnsurePopup()
    f.hdr:SetText((rec.sender ~= "" and (rec.sender .. " — ") or "") .. "Mesaj Cevirisi")
    f.editBox:SetText(rec.text or "")
    f:Show()
    f.editBox:SetFocus()
    f.editBox:HighlightText()
end

local function ChatFilter(_, _, msg, author, ...)
    local db = ns.db or ns.DEFAULTS
    if db and db.showChatTrLink == false then
        return false, msg, author, ...
    end
    if not ns:IsSafeString(msg) or msg == "" then
        return false, msg, author, ...
    end
    -- Zaten [TR] eklendiyse tekrar ekleme (birden fazla chat sekmesi icin)
    if msg:find("|Haddon:QuestGoToZ:", 1, true) then
        return false, msg, author, ...
    end

    local clean = CleanLinks(msg)
    if clean == "" then
        return false, msg, author, ...
    end

    nextMsgID = (nextMsgID % MAX_CACHE) + 1
    msgCache[nextMsgID] = {
        sender = StripRealm(author),
        text = clean,
    }

    -- Resmi Blizzard taint'siz ozel link formati: |Haddon:<addonName>:<veri>|h
    local prefix = string.format("|Haddon:QuestGoToZ:%d|h|cff4dd2ff[TR]|r|h ", nextMsgID)
    return false, prefix .. msg, author, ...
end

local function OnHyperlinkClick(link)
    if not ns:IsSafeString(link) then return end
    local idStr = link:match("^addon:QuestGoToZ:(%d+)$")
    if idStr then
        ChatTr:OpenForID(tonumber(idStr))
    end
end

function ChatTr:Install()
    if filtersInstalled then return end
    filtersInstalled = true

    if type(_G.ChatFrame_AddMessageEventFilter) == "function" then
        for i = 1, #WATCHED_EVENTS do
            _G.ChatFrame_AddMessageEventFilter(WATCHED_EVENTS[i], ChatFilter)
        end
    end

    -- _G.SetItemRef'i asla ezme (taint yapar)! Resmi hooksecurefunc ile dinle.
    if type(_G.SetItemRef) == "function" and type(_G.hooksecurefunc) == "function" then
        hooksecurefunc("SetItemRef", function(link)
            OnHyperlinkClick(link)
        end)
    elseif _G.EventRegistry and type(_G.EventRegistry.RegisterCallback) == "function" then
        _G.EventRegistry:RegisterCallback("SetItemRef", function(_, link)
            OnHyperlinkClick(link)
        end, ChatTr)
    end
end

ns:RegisterCallback("PLAYER_LOGIN", function()
    ChatTr:Install()
end)
