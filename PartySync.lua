local _, ns = ...

local PartySync = {}
ns.PartySync = PartySync

local PREFIX = "QUESTGOTOZ"
local lastBroadcastTime = 0
local BROADCAST_THROTTLE = 2.0
local lastQueryTime = {}
local QUERY_THROTTLE = 5.0

-- [questID] = { [senderShortName] = { state = "turnin"|"done"|"progress"|"missing", text = "5/8", ts = GetTime() } }
local partyProgress = {}
-- [senderShortName] = lastSeenTimestamp (QuestGoToZ kullanan grup uyeleri)
local knownSyncUsers = {}

local function StripRealm(name)
    if not ns:IsSafeString(name) then
        return nil
    end
    local short = name:match("^([^%-]+)")
    return short or name
end

local function GetSelfShortName()
    local okN, n = ns:SafeGlobal("UnitName", "player")
    if okN and ns:IsSafeString(n) then
        return StripRealm(n)
    end
    return nil
end

local function GetNow()
    return (type(_G.GetTime) == "function") and _G.GetTime() or 0
end

local function GetGroupChannel()
    local okInst, inInst = ns:SafeGlobal("IsInGroup", _G.LE_PARTY_CATEGORY_INSTANCE or 2)
    if okInst and ns:IsSafeBoolean(inInst) and inInst then
        return "INSTANCE_CHAT"
    end
    local okRaid, inRaid = ns:SafeGlobal("IsInRaid")
    if okRaid and ns:IsSafeBoolean(inRaid) and inRaid then
        return "RAID"
    end
    local okGrp, inGrp = ns:SafeGlobal("IsInGroup")
    if okGrp and ns:IsSafeBoolean(inGrp) and inGrp then
        return "PARTY"
    end
    return nil
end

local function GetLocalQuestStatusToken(qid)
    if not ns:IsSafeNumber(qid) or qid <= 0 then
        return "NO"
    end
    local okOn, isOn = ns:TrySafeC("C_QuestLog", "IsOnQuest", qid)
    if okOn and ns:IsSafeBoolean(isOn) and isOn then
        local okComp, isComp = ns:TrySafeC("C_QuestLog", "IsComplete", qid)
        if okComp and ns:IsSafeBoolean(isComp) and isComp then
            return "OK"
        end
        local okObj, objectives = ns:TrySafeC("C_QuestLog", "GetQuestObjectives", qid)
        if okObj and type(objectives) == "table" and #objectives > 0 then
            local sumCur, sumReq = 0, 0
            for i = 1, #objectives do
                local obj = objectives[i]
                if type(obj) == "table" and ns:IsSafeNumber(obj.numFulfilled) and ns:IsSafeNumber(obj.numRequired) and obj.numRequired > 0 then
                    sumCur = sumCur + obj.numFulfilled
                    sumReq = sumReq + obj.numRequired
                end
            end
            if sumReq > 0 then
                return string.format("%d/%d", sumCur, sumReq)
            end
        end
        return "0/1"
    end

    local okDone, isDone = ns:TrySafeC("C_QuestLog", "IsQuestFlaggedCompleted", qid)
    if okDone and ns:IsSafeBoolean(isDone) and isDone then
        return "DONE"
    end
    return "NO"
end

-- Kendi gorev ilerlememizi kisa formatta paketler (orn: "123:3/8;456:OK")
local function BuildProgressPayload()
    local okNum, numEntries = ns:TrySafeC("C_QuestLog", "GetNumQuestLogEntries")
    if not okNum or not ns:IsSafeNumber(numEntries) then
        return nil
    end

    local parts = {}
    local totalLen = 0
    for idx = 1, numEntries do
        local okInfo, info = ns:TrySafeC("C_QuestLog", "GetInfo", idx)
        if okInfo and type(info) == "table" and not info.isHeader and not info.isHidden and ns:IsSafeNumber(info.questID) then
            local qid = info.questID
            local statusStr = GetLocalQuestStatusToken(qid)
            if statusStr and statusStr ~= "NO" and statusStr ~= "DONE" then
                local token = tostring(qid) .. ":" .. statusStr
                if totalLen + #token + 1 > 230 then
                    break
                end
                table.insert(parts, token)
                totalLen = totalLen + #token + 1
            end
        end
    end

    if #parts == 0 then
        return "HELLO"
    end
    return table.concat(parts, ";")
end

local function StoreMemberQuestToken(qid, shortSender, st, now)
    if not (ns:IsSafeNumber(qid) and shortSender and st) then return end
    partyProgress[qid] = partyProgress[qid] or {}
    if st == "OK" then
        partyProgress[qid][shortSender] = { state = "turnin", text = "Tamam", ts = now }
    elseif st == "DONE" then
        partyProgress[qid][shortSender] = { state = "done", text = "Teslim Etti", ts = now }
    elseif st == "NO" then
        partyProgress[qid][shortSender] = { state = "missing", text = "Hic Almadi", ts = now }
    else
        partyProgress[qid][shortSender] = { state = "progress", text = st, ts = now }
    end
end

function PartySync:BroadcastNow(force)
    local db = ns.db or ns.DEFAULTS
    if not db.partySync then return end

    local channel = GetGroupChannel()
    if not channel then return end

    local now = GetNow()
    if not force and (now - lastBroadcastTime) < BROADCAST_THROTTLE then
        return
    end

    local payload = BuildProgressPayload()
    if not payload then return end

    lastBroadcastTime = now
    ns:TrySafeC("C_ChatInfo", "SendAddonMessage", PREFIX, payload, channel)
end

-- Hover yapilan bir gorev icin gruptaki QuestGoToZ uyelerinden kesin durum (DONE/NO/OK/X/Y) iste
function PartySync:RequestQuestStatus(questID)
    local db = ns.db or ns.DEFAULTS
    if not (db and db.partySync) or not ns:IsSafeNumber(questID) or questID <= 0 then
        return
    end
    local channel = GetGroupChannel()
    if not channel then return end

    local now = GetNow()
    if lastQueryTime[questID] and (now - lastQueryTime[questID]) < QUERY_THROTTLE then
        return
    end
    lastQueryTime[questID] = now
    ns:TrySafeC("C_ChatInfo", "SendAddonMessage", PREFIX, "Q:" .. tostring(questID), channel)
end

local lastPingBroadcastAt = 0

-- Gruptaki tum uyelere canli Sari Yildiz pingi + tiklanabilir resmi Blizzard [Map Pin] gonder
function PartySync:BroadcastPing(loc, kind)
    if type(loc) ~= "table" or not ns:IsSafeNumber(loc.mapID) or not ns:IsSafeNumber(loc.x) or not ns:IsSafeNumber(loc.y) then
        return
    end
    local channel = GetGroupChannel()
    if not channel then return end

    local now = GetNow()
    if (now - lastPingBroadcastAt) < 1.5 then
        return
    end
    lastPingBroadcastAt = now

    local safeTitle = (ns:IsSafeString(loc.title) and loc.title ~= "") and loc.title:gsub("[\r\n|:]", " "):sub(1, 60) or "NPC"
    local xInt = math.floor(loc.x * 10000 + 0.5)
    local yInt = math.floor(loc.y * 10000 + 0.5)

    -- 1) QuestGoToZ kullanan tum grup uyelerinin harita & minimapinde aninda Sari Yildiz pingi yak
    local payload = string.format("P:%d:%d:%d:%s", loc.mapID, xInt, yInt, safeTitle)
    ns:TrySafeC("C_ChatInfo", "SendAddonMessage", PREFIX, payload, channel)

    -- 2) Grupta addon olmayanlar dahil herkesin gormesi icin resmi Blizzard [Map Pin] + {rt1} (Sari Yildiz) paylas
    local pinLink = nil
    if type(_G.C_Map) == "table" and type(_G.C_Map.GetUserWaypointHyperlink) == "function" then
        local okL, lnk = pcall(_G.C_Map.GetUserWaypointHyperlink)
        if okL and ns:IsSafeString(lnk) and lnk ~= "" then
            pinLink = lnk
        end
    end
    if type(_G.SendChatMessage) == "function" then
        local coordText = string.format("(%.1f, %.1f)", loc.x * 100, loc.y * 100)
        local chatMsg = pinLink
            and string.format("{rt1} %s %s %s", safeTitle, coordText, pinLink)
            or string.format("{rt1} %s %s", safeTitle, coordText)
        pcall(_G.SendChatMessage, chatMsg, channel)
    end
end

local function ParseIncoming(sender, message)
    local db = ns.db or ns.DEFAULTS
    if not db.partySync then return end

    -- Gruptan gelen canli Sari Yildiz Ping'i: "P:mapID:x10000:y10000:title"
    if type(message) == "string" and message:sub(1, 2) == "P:" then
        local myName = type(_G.UnitName) == "function" and _G.UnitName("player") or ""
        local shortSender = (type(sender) == "string" and (sender:match("^([^%-]+)") or sender)) or ""
        if shortSender ~= "" and myName ~= "" and shortSender:lower() == myName:lower() then
            return -- Kendi pingimizi tekrar calistirma
        end
        local mStr, xStr, yStr, title = message:match("^P:(%d+):(%d+):(%d+):(.*)$")
        local mID, xi, yi = tonumber(mStr), tonumber(xStr), tonumber(yStr)
        if mID and xi and yi and type(ns.PingQuestNPC) == "function" then
            ns:PingQuestNPC({
                mapID = mID,
                x = xi / 10000,
                y = yi / 10000,
                title = (title and title ~= "" and (shortSender .. ": " .. title)) or shortSender,
            }, "party", true)
        end
        return
    end
    if not ns:IsSafeString(sender) or not ns:IsSafeString(message) then return end

    local shortSender = StripRealm(sender)
    local selfName = GetSelfShortName()
    if not shortSender or (selfName and shortSender == selfName) then
        return
    end

    local now = GetNow()
    knownSyncUsers[shortSender] = now

    if message == "HELLO" then
        return
    end

    -- 1) Durum istegi: Q:<questID> -> hemen R:<questID>:<STATUS> yaniti don
    local reqQ = message:match("^Q:(%d+)$")
    if reqQ then
        local qid = tonumber(reqQ)
        local channel = GetGroupChannel()
        if qid and channel then
            local st = GetLocalQuestStatusToken(qid)
            ns:TrySafeC("C_ChatInfo", "SendAddonMessage", PREFIX, "R:" .. tostring(qid) .. ":" .. st, channel)
        end
        return
    end

    -- 2) Durum yaniti: R:<questID>:<STATUS>
    local repQ, repSt = message:match("^R:(%d+):([%w/%-]+)$")
    if repQ and repSt then
        StoreMemberQuestToken(tonumber(repQ), shortSender, repSt, now)
        ns:FireCallback("PARTY_PROGRESS_UPDATED")
        return
    end

    -- 3) Teslim bildirimi: D:<questID>
    local doneQ = message:match("^D:(%d+)$")
    if doneQ then
        StoreMemberQuestToken(tonumber(doneQ), shortSender, "DONE", now)
        ns:FireCallback("PARTY_PROGRESS_UPDATED")
        return
    end

    -- 4) Toplu ilerleme yayini: "123:3/8;456:OK"
    local changed = false
    for token in message:gmatch("[^;]+") do
        local qStr, st = token:match("^(%d+):([%w/%-]+)$")
        local qid = qStr and tonumber(qStr)
        if qid and st then
            StoreMemberQuestToken(qid, shortSender, st, now)
            changed = true
        end
    end
    if changed then
        ns:FireCallback("PARTY_PROGRESS_UPDATED")
    end
end

-- Geriye donuk uyumluluk icin kisa ilerleme listesi
function PartySync:GetPartyProgress(questID)
    local db = ns.db or ns.DEFAULTS
    if not db.partySync or not ns:IsSafeNumber(questID) then return nil end

    local bucket = partyProgress[questID]
    if type(bucket) ~= "table" then return nil end

    local now = GetNow()
    local result = {}
    for name, info in pairs(bucket) do
        if type(info) == "table" and (now - (info.ts or 0)) <= 180 then
            table.insert(result, { name = name, text = info.text })
        else
            bucket[name] = nil
        end
    end
    if #result == 0 then return nil end
    table.sort(result, function(a, b) return a.name < b.name end)
    return result
end

local function CheckBlizzardUnitOnQuest(unit, questID)
    local ok1, res1 = ns:TrySafeC("C_QuestLog", "IsUnitOnQuest", unit, questID)
    if ok1 and ns:IsSafeBoolean(res1) then return res1 end
    local ok2, res2 = ns:SafeGlobal("IsUnitOnQuestByQuestID", questID, unit)
    if ok2 and ns:IsSafeBoolean(res2) then return res2 end
    return nil
end

local function GetUnitClassRGB(unit)
    local okC, _, cls = ns:SafeGlobal("UnitClass", unit)
    if okC and ns:IsSafeString(cls) and _G.RAID_CLASS_COLORS and _G.RAID_CLASS_COLORS[cls] then
        local c = _G.RAID_CLASS_COLORS[cls]
        return c.r or 0.9, c.g or 0.9, c.b or 0.9
    end
    return 0.85, 0.90, 0.98
end

-- Gruptaki TUM uyelerin bu gorevdeki detayli durumunu alt alta listelemek icin dondurur
-- Her satir: { name, cr, cg, cb, label, lr, lg, lb }
function PartySync:GetDetailedPartyStatus(questID)
    local db = ns.db or ns.DEFAULTS
    if not (db and db.partySync) or not ns:IsSafeNumber(questID) or questID <= 0 then
        return nil
    end

    local channel = GetGroupChannel()
    if not channel then return nil end

    local units = {}
    local okRaid, inRaid = ns:SafeGlobal("IsInRaid")
    if okRaid and ns:IsSafeBoolean(inRaid) and inRaid then
        local okNum, num = ns:SafeGlobal("GetNumGroupMembers")
        local cnt = (okNum and ns:IsSafeNumber(num)) and math.min(num, 40) or 0
        for i = 1, cnt do
            local u = "raid" .. i
            local okSelf, isSelf = ns:SafeGlobal("UnitIsUnit", u, "player")
            if not (okSelf and ns:IsSafeBoolean(isSelf) and isSelf) then
                table.insert(units, u)
            end
        end
    else
        for i = 1, 4 do
            local u = "party" .. i
            local okEx, ex = ns:SafeGlobal("UnitExists", u)
            if okEx and ns:IsSafeBoolean(ex) and ex then
                table.insert(units, u)
            end
        end
    end

    if #units == 0 then return nil end

    local now = GetNow()
    local bucket = partyProgress[questID]
    local rows = {}

    for i = 1, #units do
        local u = units[i]
        local okN, rawName = ns:SafeGlobal("UnitName", u)
        local shortName = (okN and ns:IsSafeString(rawName)) and StripRealm(rawName) or u
        local cr, cg, cb = GetUnitClassRGB(u)

        local rec = (type(bucket) == "table") and bucket[shortName] or nil
        if rec and (now - (rec.ts or 0)) > 240 then
            rec = nil
        end

        local label, lr, lg, lb
        if rec then
            if rec.state == "turnin" then
                label, lr, lg, lb = "Teslim Edecek (Tamam)", 0.30, 1.00, 0.45
            elseif rec.state == "done" then
                label, lr, lg, lb = "Teslim Etti", 0.40, 0.80, 1.00
            elseif rec.state == "missing" then
                label, lr, lg, lb = "Hic Almadi", 1.00, 0.38, 0.38
            else
                label, lr, lg, lb = "Yapiyor (" .. (rec.text or "?") .. ")", 1.00, 0.86, 0.25
            end
        else
            local hasAddon = knownSyncUsers[shortName] and ((now - knownSyncUsers[shortName]) <= 300)
            local blizzOn = CheckBlizzardUnitOnQuest(u, questID)
            if blizzOn == true then
                if hasAddon then
                    label, lr, lg, lb = "Yapiyor (senkron bekleniyor)", 1.00, 0.86, 0.25
                else
                    label, lr, lg, lb = "Gorevi Var (addon yok)", 0.95, 0.88, 0.50
                end
            elseif blizzOn == false then
                if hasAddon then
                    label, lr, lg, lb = "Almamis / Teslim Etti", 0.72, 0.76, 0.84
                else
                    label, lr, lg, lb = "Yok / Bitirmis (addon yok)", 0.58, 0.62, 0.68
                end
            else
                label, lr, lg, lb = "Bilinmiyor", 0.58, 0.62, 0.68
            end
        end

        table.insert(rows, {
            name = shortName,
            cr = cr, cg = cg, cb = cb,
            label = label,
            lr = lr, lg = lg, lb = lb,
        })
    end

    table.sort(rows, function(a, b) return a.name < b.name end)
    return rows
end

-- Gruptaki tum uyelerin aktif (devam eden) gorevlerini dondurur:
-- [questID] = { { name = "Oyuncu", text = "3/8" }, ... }
function PartySync:GetActivePartyQuests()
    local db = ns.db or ns.DEFAULTS
    if not (db and db.partySync) then
        return nil
    end
    if not GetGroupChannel() then
        return nil
    end

    local now = GetNow()
    local active = {}
    local hasAny = false

    for qid, bucket in pairs(partyProgress) do
        if type(bucket) == "table" then
            local members = {}
            for name, rec in pairs(bucket) do
                if type(rec) == "table" and (now - (rec.ts or 0)) <= 240 then
                    if rec.state == "progress" then
                        table.insert(members, { name = name, text = rec.text or "?" })
                    end
                else
                    bucket[name] = nil
                end
            end
            if #members > 0 then
                table.sort(members, function(a, b) return a.name < b.name end)
                active[qid] = members
                hasAny = true
            end
        end
    end

    return hasAny and active or nil
end

-- Belirli bir questID icin grupta bu goreve sahip uyeleri dondurur
-- (Hem QuestGoToZ PartySync verisini hem de addon olmayanlar icin Blizzard IsUnitOnQuest'i birlestirir)
function PartySync:GetPartyMembersOnQuest(questID)
    if not ns:IsSafeNumber(questID) or questID <= 0 then
        return nil
    end
    if not GetGroupChannel() then
        return nil
    end

    local units = {}
    local okRaid, inRaid = ns:SafeGlobal("IsInRaid")
    if okRaid and ns:IsSafeBoolean(inRaid) and inRaid then
        local okNum, num = ns:SafeGlobal("GetNumGroupMembers")
        local cnt = (okNum and ns:IsSafeNumber(num)) and math.min(num, 40) or 0
        for i = 1, cnt do
            local u = "raid" .. i
            local okSelf, isSelf = ns:SafeGlobal("UnitIsUnit", u, "player")
            if not (okSelf and ns:IsSafeBoolean(isSelf) and isSelf) then
                table.insert(units, u)
            end
        end
    else
        for i = 1, 4 do
            local u = "party" .. i
            local okEx, ex = ns:SafeGlobal("UnitExists", u)
            if okEx and ns:IsSafeBoolean(ex) and ex then
                table.insert(units, u)
            end
        end
    end
    if #units == 0 then
        return nil
    end

    local now = GetNow()
    local bucket = partyProgress[questID]
    local result = {}
    local seen = {}

    for i = 1, #units do
        local u = units[i]
        local okN, rawName = ns:SafeGlobal("UnitName", u)
        local shortName = (okN and ns:IsSafeString(rawName)) and StripRealm(rawName) or nil
        if shortName and not seen[shortName] then
            seen[shortName] = true
            local rec = (type(bucket) == "table") and bucket[shortName] or nil
            if rec and (now - (rec.ts or 0)) <= 240 then
                if rec.state == "progress" then
                    table.insert(result, { name = shortName, text = rec.text or "?" })
                elseif rec.state == "turnin" then
                    table.insert(result, { name = shortName, text = "Tamam" })
                end
            else
                local blizzOn = CheckBlizzardUnitOnQuest(u, questID)
                if blizzOn == true then
                    table.insert(result, { name = shortName, text = "Gorevi var" })
                end
            end
        end
    end

    if #result == 0 then
        return nil
    end
    table.sort(result, function(a, b) return a.name < b.name end)
    return result
end

local syncEventFrame = CreateFrame("Frame", "QuestGoToZPartySyncEventFrame")
syncEventFrame:RegisterEvent("CHAT_MSG_ADDON")
syncEventFrame:RegisterEvent("GROUP_ROSTER_UPDATE")
syncEventFrame:SetScript("OnEvent", function(_, event, prefix, msg, _, sender)
    if event == "CHAT_MSG_ADDON" then
        if prefix == PREFIX then
            ParseIncoming(sender, msg)
        end
    elseif event == "GROUP_ROSTER_UPDATE" then
        if not GetGroupChannel() then
            wipe(partyProgress)
            wipe(knownSyncUsers)
            ns:FireCallback("PARTY_PROGRESS_UPDATED")
        else
            ns:FireCallback("PARTY_PROGRESS_UPDATED")
            ns:TrySafeC("C_Timer", "After", 1.0, function()
                PartySync:BroadcastNow(true)
            end)
        end
    end
end)

ns:RegisterCallback("PLAYER_LOGIN", function()
    ns:TrySafeC("C_ChatInfo", "RegisterAddonMessagePrefix", PREFIX)
    ns:TrySafeC("C_Timer", "After", 3.0, function()
        PartySync:BroadcastNow(true)
    end)
end)

ns:RegisterCallback("QUEST_LOG_UPDATE", function() PartySync:BroadcastNow(false) end)
ns:RegisterCallback("QUEST_ACCEPTED", function() PartySync:BroadcastNow(true) end)
ns:RegisterCallback("QUEST_TURNED_IN", function(questID)
    local channel = GetGroupChannel()
    if channel and ns:IsSafeNumber(questID) and questID > 0 and ns.db and ns.db.partySync then
        ns:TrySafeC("C_ChatInfo", "SendAddonMessage", PREFIX, "D:" .. tostring(questID), channel)
    end
    PartySync:BroadcastNow(true)
end)
