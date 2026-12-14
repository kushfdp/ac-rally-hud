-- ============================================================================
-- [RACE] MOBILE — STANDALONE RETRO HANDSET SKELETON (v0.2.2-themes)
-- Architecture: Strict 6-Table Vertical Stack + Zero HUD Coupling
-- ============================================================================

-- === 01. CONSTANTS & HARDWARE SPECS =========================================
local CFG = {
  BRAND         = "DBWorks",
  MODEL         = "DW-2001",
  VERSION       = "v0.2.5-coherence",
  MIN_SCALE     = 0.65,
  MAX_SCALE     = 1.75,

  CHASSIS_BG    = rgbm(0.14, 0.15, 0.16, 0.97),
  CHASSIS_BDR   = rgbm(0.36, 0.39, 0.42, 0.95),
  CHASSIS_ACC   = rgbm(0.58, 0.78, 0.26, 1.00),
  CHASSIS_TXT   = rgbm(0.86, 0.89, 0.84, 1.00),
  LCD_BG_IDLE   = rgbm(0.11, 0.16, 0.07, 0.96),
  LCD_BG_FLASH  = rgbm(0.24, 0.34, 0.13, 0.98),
  LCD_BORDER    = rgbm(0.34, 0.50, 0.19, 0.90),
  LCD_INK       = rgbm(0.76, 0.96, 0.36, 1.00),
  LCD_INK_DIM   = rgbm(0.46, 0.64, 0.22, 0.85),
  LED_IDLE      = rgbm(0.16, 0.52, 0.26, 0.90),

  MENU_APPS     = {
    { id = "phone",   label = "PHONE",   sub = "PADDOCK VOICE" },
    { id = "sms",     label = "SMS",     sub = "INBOX / PAGE"  },
    { id = "options", label = "OPTIONS", sub = "HANDSET CFG"   },
    { id = "games",   label = "GAMES",   sub = "SNAKE.SIS"     }
  },

  ALERT_MODES   = { "MINI-DOCK", "AUTO-OPEN", "LED+AUDIO", "SILENT" },
  KEYPAD_MODES  = { "NAV ONLY", "FULL KEYPAD", "SCREEN ONLY" },
  SKIN_ORDER    = { "legacy_stock", "nokia_3320", "se_k800i", "moto_razr_v3" }
}

-- === 02. PERSISTENCE & RUNTIME STATE ========================================
local IPC = ac.storage({
  raceMobilePing    = 0,
  raceMobileMyNum   = "",
  raceMobileSmsSeq  = 0,
  raceMobileLastSms = "",
  raceMobileAckSeq  = 0,
  raceMobileLastAck = "",
  raceMobileTxSeq   = 0,
  raceMobileTxCmd   = ""
})

local STORE = ac.storage({
  posX        = 564,
  posY        = 180,
  uiScale     = 1.00,
  skinId      = "legacy_stock",
  alertIdx    = 1,
  keypadMode  = 1,
  smsRaw      = "7074-0-00000|20:30|0|STAGE CLEAR // STAND BY",
  contactsRaw = "",
  quick1      = "COPY THAT // PUSHING FLAT OUT",
  quick2      = "IN PITS // READY IN 2 MIN",
  quick3      = "ON STAGE // STAND BY"
})


local STATE = {
  open         = true,
  expanded     = true,
  lastPing     = IPC.raceMobilePing or 0,
  lastSmsSeq   = IPC.raceMobileSmsSeq or 0,
  lastAckSeq   = IPC.raceMobileAckSeq or 0,
  myNum        = "",
  myNumReqSent = false,
  pos          = vec2(STORE.posX, STORE.posY),
  dragging     = false,
  dragOffset   = vec2(0, 0),
  resizing     = false,
  resizeStart  = vec2(0, 0),
  scaleStart   = 1.0,

  screen       = "HOME",
  menuIdx      = 1,
  subIdx       = 1,
  k800WallIdx  = 1,
  razrWallIdx  = 1,
  smsThread       = nil,
  smsMode         = "LIST",
  dialDigits      = "",
  composeText     = "",
  ackBanner       = "",
  ackTimer        = 0,
  unreadCount     = 0,
  txCooldown      = 0,
  lastSmsHash     = "",
  lastSmsAt       = -10,
  myNumRetryTimer = 8.0,
  myNumRetries    = 0,
  replyTokens     = {},
  lastBurstAt     = {},
  contacts        = {},
  phoneMode       = "LIST",
  addContactStep  = 1,
  addContactNum   = "",
  addContactName  = "",
  editQuickIdx    = nil,
  editQuickText   = "",
  t9Key           = "",
  t9Idx           = 1,
  t9Timer         = 0,
  callState       = "IDLE",
  callTarget      = "PADDOCK RADIO",
  replyTimer      = 0,
  inbox           = {},
  
  clock        = 0,
  flashTimer   = 0,
  beepCount    = 0,
  statusLine   = "READY // STANDALONE MODE",
  player       = nil,
  bootTimer    = 0,
  bootDur      = 2.6
}


-- === 03. AUDIO BANK & SANDBOX UTILS =========================================
local UTIL = {}

UTIL.TEST_HTTPS_AUDIO = "https:" .. "//" .. "actions" .. "." .. "google" .. "." .. "com/sounds/v1/alarms/beep_short" .. "." .. "ogg"

function UTIL.playChirp()
  STATE.beepCount = STATE.beepCount + 1
  STATE.flashTimer = 0.22
  pcall(function()
    if not ui.MediaPlayer then return end
    if not STATE.player then
      STATE.player = ui.MediaPlayer()
      STATE.player:setSource(UTIL.TEST_HTTPS_AUDIO)
    end
    STATE.player:setVolume(0.85)
    STATE.player:setCurrentTime(0)
    STATE.player:play()
  end)
end

function UTIL.playEvent(slot)
  UTIL.playChirp()
end

function UTIL.sc(val)
  return val * (STORE.uiScale or 1.0)
end

function UTIL.clampScale(s)
  return math.max(CFG.MIN_SCALE, math.min(CFG.MAX_SCALE, s))
end

-- === [OPT-PASS] IN-GAME SIM CLOCK SYNC ======================================
function UTIL.getSimTimeStrings()
  local h24, m
  local ok, sim = pcall(ac.getSim)
  if ok and sim then
    local okH, th = pcall(function() return sim.timeHours end)
    local okM, tm = pcall(function() return sim.timeMinutes end)
    if okH and okM and type(th) == "number" and type(tm) == "number" then
      h24 = math.floor(th) % 24
      m   = math.floor(tm) % 60
    end
  end
  if not h24 then
    local totalMin = math.floor((STATE.clock or 0) / 60)
    h24 = math.floor(totalMin / 60) % 24
    m   = totalMin % 60
  end
  local key = h24 * 60 + m
  local c = UTIL._timeCache
  if c and c.min == key then return c end
  local h12 = h24 % 12
  if h12 == 0 then h12 = 12 end
  local ampm = (h24 >= 12) and "pm" or "am"
  c = {
    min   = key,
    hhmm  = string.format("%02d:%02d", h24, m),
    ampm  = string.format("%d:%02d %s", h12, m, ampm),
    dLong = "11-Dec-2026",
    dShrt = "11-Dec-26"
  }
  UTIL._timeCache = c
  return c
end


function UTIL.getRealTimeHHMM()
  local ok, res = pcall(os.date, "%H:%M")
  if ok and type(res) == "string" and #res >= 4 then return res end
  return string.format("%02d:%02d", math.floor((STATE.clock or 0) / 60) % 24, math.floor(STATE.clock or 0) % 60)
end

local _frameMousePos, _frameMouseClk = vec2(), false
function UTIL.zoneHit(x, y, w, h)
  local mp = _frameMousePos
  local hov = mp.x >= x and mp.x <= (x + w) and mp.y >= y and mp.y <= (y + h)
  return hov, hov and _frameMouseClk
end

function UTIL.pickFont(basePx)
  local px = (basePx or 12) * (STORE.uiScale or 1.0)
  if px >= 13 and ui.Font.Main then return ui.Font.Main end
  return ui.Font.Small
end

function UTIL.measure(str, basePx)
  local s = str or ""
  local px = basePx or 12
  local sc = STORE.uiScale or 1.0
  local cache = UTIL._mCache
  if not cache or cache.sc ~= sc then
    cache = { sc = sc }
    UTIL._mCache = cache
  end
  local key = tostring(px) .. ":" .. s
  local hit = cache[key]
  if hit then return hit end
  local f = UTIL.pickFont(px)
  if f then ui.pushFont(f) end
  local sz = ui.measureText(s)
  if f then ui.popFont() end
  cache[key] = sz
  return sz
end

function UTIL.drawTxt(pos, str, col, basePx)
  local f = UTIL.pickFont(basePx)
  if f then ui.pushFont(f) end
  ui.setCursor(pos)
  ui.textColored(str or "", col)
  if f then ui.popFont() end
end
function UTIL.fitText(str, maxW, basePx)
  local s = str or ""
  while #s > 4 and UTIL.measure(s, basePx).x > maxW do
    s = string.sub(s, 1, #s - 4) .. ".."
  end
  return s
end

function UTIL.sanitizeAscii(str, maxLen)
  local s = tostring(str or "")
  s = string.gsub(s, "[^\032-\126]", "")
  s = string.gsub(s, "|", "/")
  s = string.match(s, "^%s*(.-)%s*$") or ""
  if maxLen and #s > maxLen then s = string.sub(s, 1, maxLen) end
  return s
end

function UTIL.showErrorBanner(msg)
  STATE.ackBanner = UTIL.sanitizeAscii(msg, 28)
  STATE.ackTimer = 3.2
  STATE.statusLine = STATE.ackBanner
end

function UTIL.saveContacts()
  local lines = {}
  for i = 1, math.min(20, #STATE.contacts) do
    local c = STATE.contacts[i]
    table.insert(lines, UTIL.sanitizeAscii(c.name, 14) .. "|" .. (c.num or ""))
  end
  STORE.contactsRaw = table.concat(lines, "\n")
end

function UTIL.loadContacts()
  STATE.contacts = {}
  for line in string.gmatch(STORE.contactsRaw or "", "[^\r\n]+") do
    local nm, num = string.match(line, "^([^|]+)|([^|]+)$")
    local d6 = UTIL.normalizeSixDigits(num)
    if nm and d6 then
      table.insert(STATE.contacts, { name = UTIL.sanitizeAscii(nm, 14), num = d6 })
    end
  end
end

function UTIL.saveSimSms()
  local lines = {}
  for i = 1, math.min(20, #STATE.inbox) do
    local m = STATE.inbox[i]
    local cleanFrom = UTIL.sanitizeAscii(m.from or "UNK", 20)
    local tok = STATE.replyTokens[cleanFrom] or 0
    local cleanMsg  = UTIL.sanitizeAscii(m.msg or "", 180)
    table.insert(lines, cleanFrom .. "|" .. (m.time or "00:00") .. "|" .. tostring(tok) .. "|" .. cleanMsg)
  end
  STORE.smsRaw = table.concat(lines, "\n")
end

UTIL.SAKURAI_NUM = "000001"

function UTIL.extractDiscordTag(s6, sName, body)
  local c6 = string.upper(UTIL.sanitizeAscii(s6, 20))
  local cNm = string.upper(UTIL.sanitizeAscii(sName, 20))
  local bWork = string.gsub(body or "", "^00000?0?1?:%s*", "")
  bWork = string.gsub(bWork, "^7074%-0%-0000[01]:%s*", "")
  local isRelay = (c6 == "SMS" or c6 == "0000" or c6 == "00000" or c6 == "00001" or c6 == "000001" or c6 == "7074-0-00001" or c6 == "DISCORD" or string.sub(c6, 1, 1) == "@")
  if not isRelay then return nil, bWork end
  local function mkTag(raw)
    local clean = string.sub(string.gsub(string.gsub(raw, "^@", ""), "[^%w_%-]", "_"), 1, 12)
    return (#clean > 0) and ("@" .. clean) or "@DISCORD"
  end
  if string.sub(c6, 1, 1) == "@" and #c6 > 1 then
    return mkTag(c6), bWork
  end
  local isGeneric = (cNm == "" or cNm == "SMS" or cNm == "0000" or cNm == "00000" or cNm == "00001" or cNm == "000001" or cNm == "DISCORD" or cNm == "DISCORD_BOT" or cNm == "MISTER_SAKURAI" or cNm == "MR SAKURAI")
  if not isGeneric then
    return mkTag(cNm), bWork
  end
  local bUser, bRest = string.match(bWork, "^([%w%s_%-%.]+)[:/]%s*(.+)$")
  if bUser then
    local uClean = string.upper(UTIL.sanitizeAscii(bUser, 16))
    if uClean ~= "" and uClean ~= "ME" and uClean ~= "RACE_CTRL" and uClean ~= "0000" and uClean ~= "00000" and uClean ~= "00001" and uClean ~= "000001" then
      return mkTag(uClean), bRest
    end
  end
  return "@DISCORD", bWork
end

function UTIL.loadSimSms()
  STATE.inbox = {}
  STATE.replyTokens = {}
  local migrated = false
  for line in string.gmatch(STORE.smsRaw or "", "[^\r\n]+") do
    local f, t, tokOrMsg, rest = string.match(line, "^([^|]+)|([^|]+)|([^|]+)|?(.*)$")
    if f then
      local rawMsg = UTIL.sanitizeAscii((rest ~= nil and rest ~= "") and rest or tokOrMsg, 180)
      local dcTag, cleanBody = UTIL.extractDiscordTag(f, "", rawMsg)
      local key = dcTag or UTIL.formatPhone(f)
      if dcTag then rawMsg = cleanBody end
      if key ~= f then migrated = true end
      table.insert(STATE.inbox, { from = key, time = t, msg = rawMsg })
      if string.sub(key, 1, 1) == "@" then
        STATE.replyTokens[key] = 1
      end
    end
  end
  STATE.replyTokens[UTIL.formatPhone(UTIL.SAKURAI_NUM)] = 1
  if #STATE.inbox == 0 then
    table.insert(STATE.inbox, { from = "7074-0-00000", time = "20:30", msg = "STAGE CLEAR // STAND BY" })
  elseif migrated then
    UTIL.saveSimSms()
  end
end

function UTIL.pushSms(from, timeStr, msg)
  local sender = string.upper(from or "UNKNOWN")
  table.insert(STATE.inbox, 1, { from = sender, time = timeStr or "20:30", msg = msg or "" })
  local perSender, kept = {}, {}
  for _, m in ipairs(STATE.inbox) do
    perSender[m.from] = (perSender[m.from] or 0) + 1
    if perSender[m.from] <= 5 and #kept < 20 then
      table.insert(kept, m)
    end
  end
  STATE.inbox = kept
  UTIL.saveSimSms()
end

function UTIL.normalizeTarget(raw)
  local s = UTIL.sanitizeAscii(raw, 20)
  if string.sub(s, 1, 1) == "@" then
    local tag = string.gsub(string.sub(s, 2), "[^%w_%-]", "")
    if #tag > 0 then return "@" .. string.sub(tag, 1, 14) end
    return nil
  end
  local d = string.gsub(s, "%D", "")
  if #d == 10 and string.sub(d, 1, 4) == "7074" then
    d = string.sub(d, 5, 10)
  end
  if #d == 6 then return d end
  return nil
end

function UTIL.normalizeSixDigits(raw)
  local t = UTIL.normalizeTarget(raw)
  if t and string.sub(t, 1, 1) ~= "@" then return t end
  return nil
end

function UTIL.formatPhone(raw)
  local t = UTIL.normalizeTarget(raw)
  if t then
    if string.sub(t, 1, 1) == "@" then return string.upper(t) end
    return "7074-" .. string.sub(t, 1, 1) .. "-" .. string.sub(t, 2, 6)
  end
  local clean = string.upper(UTIL.sanitizeAscii(raw, 20))
  return (#clean > 0) and clean or "7074-?-?????"
end

function UTIL.resolveCallerId(rawFrom)
  local fmt = UTIL.formatPhone(rawFrom)
  if string.sub(fmt, 1, 1) == "@" then
    return "(DC)" .. string.sub(fmt, 2)
  end
  local d6 = UTIL.normalizeSixDigits(fmt)
  if d6 == UTIL.SAKURAI_NUM then return "MR SAKURAI" end
  if d6 then
    for _, c in ipairs(STATE.contacts or {}) do
      if c.num == d6 and c.name ~= "" then return string.upper(c.name) end
    end
  end
  return fmt
end

function UTIL.sendUplinkCmd(cmd)
  if type(cmd) ~= "string" or cmd == "" then return end
  if #cmd > 198 then cmd = string.sub(cmd, 1, 198) end
  IPC.raceMobileTxCmd = cmd
  IPC.raceMobileTxSeq = (IPC.raceMobileTxSeq or 0) + 1
  if ac.broadcastSharedEvent then
    pcall(function() ac.broadcastSharedEvent("race.mobile.tx", { cmd = cmd }) end)
  end
end

function UTIL.setMyNum(raw)
  local d = UTIL.normalizeSixDigits(raw)
  if d then
    STATE.myNum = d
    if IPC.raceMobileMyNum ~= d then IPC.raceMobileMyNum = d end
  end
end

function UTIL.ingestIncomingSms(payload)
  local raw = tostring(payload or "")
  raw = string.gsub(raw, "^%[HUD%]SMS|", "")
  if raw == "" then return end
  if raw == STATE.lastSmsHash and (STATE.clock - (STATE.lastSmsAt or -10)) < 0.6 then
    return
  end
  STATE.lastSmsHash = raw
  STATE.lastSmsAt = STATE.clock

  local s6, sName, body = string.match(raw, "^([^|]+)|([^|]+)|(.*)$")
  if not s6 or not body then return end
  local cleanS6 = UTIL.sanitizeAscii(s6, 20)
  local cleanName = string.upper(UTIL.sanitizeAscii(sName, 16))
  local cleanBody = UTIL.sanitizeAscii(body, 160)
  if cleanBody == "" then return end

  local dcTag, strippedBody = UTIL.extractDiscordTag(cleanS6, cleanName, cleanBody)
  local fmtNum, msgText
  if dcTag then
    fmtNum = dcTag
    msgText = strippedBody
    STATE.replyTokens[fmtNum] = 1
  else
    fmtNum = UTIL.formatPhone(cleanS6)
    local prefix = (#cleanName > 0 and cleanName ~= cleanS6 and cleanName ~= fmtNum) and (cleanName .. ": ") or ""
    msgText = prefix .. cleanBody
  end

  UTIL.pushSms(fmtNum, UTIL.getRealTimeHHMM(), msgText)

  if not (STATE.open and STATE.expanded and STATE.screen == "SMS" and STATE.smsThread == fmtNum) then
    STATE.unreadCount = math.min(99, (STATE.unreadCount or 0) + 1)
  end

  local mode = STORE.alertIdx or 1
  if mode ~= 4 then
    STATE.flashTimer = 0.55
    UTIL.playEvent("sms")
  end
  if mode == 1 and not STATE.open then
    STATE.open = true
    STATE.expanded = false
  elseif mode == 2 then
    STATE.open = true
    STATE.expanded = true
  end
end

function UTIL.ingestSmsAck(payload)
  local raw = tostring(payload or "")
  raw = string.gsub(raw, "^%[HUD%]SMSACK|", "")
  local t6, st = string.match(raw, "^([^|]+)|([^|]+)$")
  local code = string.upper(st or raw)
  local labels = {
    OK       = "SENT OK",
    OFFLINE  = "QUEUED (DISCORD)",
    NOTFOUND = "NOT IN SERVICE",
    RATE     = "RATE LIMIT",
    SPAM     = "SPAM BLOCKED",
    INVALID  = "INVALID NUMBER",
    ERR      = "SEND ERROR"
  }
  local label = labels[code] or ("ACK: " .. code)
  local who = t6 and UTIL.formatPhone(t6) or ""
  STATE.ackBanner = (who ~= "") and (label .. " > " .. who) or label
  STATE.ackTimer = 4.5
  STATE.statusLine = STATE.ackBanner
end

function UTIL.canReply(target)
  local fmt = UTIL.formatPhone(target)
  if fmt == "7074-0-00000" or fmt == "RACE_CTRL" then
    UTIL.showErrorBanner("SYSTEM MSG: NO REPLY")
    return false
  end
  if string.sub(fmt, 1, 1) == "@" and (STATE.replyTokens[fmt] or 0) <= 0 then
    UTIL.showErrorBanner("1 REPLY LIMIT // WAIT")
    return false
  end
  return true
end

function UTIL.canCall(target)
  local fmt = UTIL.formatPhone(target)
  if STATE.callState ~= "IDLE" then
    UTIL.showErrorBanner("LINE BUSY")
    return false
  end
  if fmt == "7074-0-00000" or string.sub(fmt, 1, 1) == "@" then
    UTIL.showErrorBanner("CANNOT CALL TARGET")
    return false
  end
  return true
end

function UTIL.transmitSms(targetRaw, bodyRaw)
  if (STATE.txCooldown or 0) > 0 then
    UTIL.showErrorBanner(string.format("WAIT %.1fS...", STATE.txCooldown))
    return false
  end
  if (STATE.myNum or "") == "" then
    UTIL.showErrorBanner("SIM REGISTERING...")
    return false
  end
  local wireTarget = UTIL.normalizeTarget(targetRaw)
  if not wireTarget then
    UTIL.showErrorBanner("INVALID NUMBER")
    return false
  end
  local fmtNum = UTIL.formatPhone(wireTarget)
  if fmtNum == "7074-0-00000" then
    UTIL.showErrorBanner("SYSTEM MSG: NO REPLY")
    return false
  end
  if string.sub(fmtNum, 1, 1) == "@" and (STATE.replyTokens[fmtNum] or 0) <= 0 then
    UTIL.showErrorBanner("1 REPLY LIMIT // WAIT")
    return false
  end
  local txt = UTIL.sanitizeAscii(bodyRaw, 160)
  if txt == "" then
    UTIL.showErrorBanner("EMPTY MESSAGE")
    return false
  end
  local isAtTag = (string.sub(fmtNum, 1, 1) == "@")
  local sendNum = isAtTag and UTIL.SAKURAI_NUM or wireTarget
  local sendBody = (isAtTag and fmtNum ~= "@DISCORD") and (fmtNum .. " " .. txt) or txt
  UTIL.sendUplinkCmd("!sms|" .. sendNum .. "|" .. sendBody)
  STATE.txCooldown = 1.65
  if isAtTag then
    STATE.replyTokens[fmtNum] = 0
  end
  UTIL.pushSms(fmtNum, UTIL.getRealTimeHHMM(), "ME: " .. txt)
  STATE.smsThread = fmtNum
  STATE.smsMode = "THREAD"
  STATE.composeText = ""
  STATE.subIdx = 1
  STATE.ackBanner = "SENDING > " .. fmtNum
  STATE.ackTimer = 3.0
  return true
end

function UTIL.sendSmsFromComposer()
  return UTIL.transmitSms(STATE.dialDigits, STATE.composeText)
end

function UTIL.getQuickReplies()
  return {
    UTIL.sanitizeAscii(STORE.quick1 or "COPY THAT // PUSHING FLAT OUT", 140),
    UTIL.sanitizeAscii(STORE.quick2 or "IN PITS // READY IN 2 MIN", 140),
    UTIL.sanitizeAscii(STORE.quick3 or "ON STAGE // STAND BY", 140)
  }
end

function UTIL.getPhoneDirectory()
  local list = {
    { kind = "SELF",  label = "MY NUM: " .. UTIL.formatPhone(STATE.myNum), num = STATE.myNum },
    { kind = "ADD",   label = "+ ADD CONTACT", num = "" },
    { kind = "SAVED", label = "MR SAKURAI [" .. UTIL.formatPhone(UTIL.SAKURAI_NUM) .. "]", name = "MR SAKURAI", num = UTIL.SAKURAI_NUM }
  }
  for idx, c in ipairs(STATE.contacts) do
    table.insert(list, { kind = "SAVED", label = c.name .. " [" .. UTIL.formatPhone(c.num) .. "]", name = c.name, num = c.num, contactIdx = idx })
  end
  local sim = ac.getSim and ac.getSim() or nil
  local count = sim and (sim.carsCount or 0) or 0
  for i = 1, math.min(48, count - 1) do
    local car = ac.getCar(i)
    if car and car.isConnected then
      local drv = UTIL.sanitizeAscii(ac.getDriverName(i) or ("DRIVER_" .. i), 14)
      if drv ~= "" then
        local matchedNum = ""
        for _, c in ipairs(STATE.contacts) do
          if string.upper(c.name) == string.upper(drv) then matchedNum = c.num break end
        end
        table.insert(list, { kind = "LIVE", label = "[LIVE] " .. drv, name = drv, num = matchedNum })
      end
    end
  end
  return list
end

UTIL.T9_MAP = {
  ["1"] = ".,-/1", ["2"] = "ABC2", ["3"] = "DEF3",
  ["4"] = "GHI4",  ["5"] = "JKL5", ["6"] = "MNO6",
  ["7"] = "PQRS7", ["8"] = "TUV8", ["9"] = "WXYZ9",
  ["0"] = " 0",    ["*"] = "*+@:?"
}

function UTIL.handleKeypadChar(ch)
  STATE.txtCtx = nil
  if STATE.screen == "SMS" and STATE.smsMode == "DIAL" then
    STATE.txtCtx, STATE.txtVal, STATE.txtMax, STATE.txtNum = "DIAL", STATE.dialDigits or "", 10, true
  elseif STATE.screen == "SMS" and STATE.smsMode == "COMPOSE" then
    STATE.txtCtx, STATE.txtVal, STATE.txtMax, STATE.txtNum = "COMPOSE", STATE.composeText or "", 160, false
  elseif STATE.screen == "PHONE" and STATE.phoneMode == "ADD" then
    if (STATE.addContactStep or 1) == 1 then
      STATE.txtCtx, STATE.txtVal, STATE.txtMax, STATE.txtNum = "ADD_NUM", STATE.addContactNum or "", 10, true
    else
      STATE.txtCtx, STATE.txtVal, STATE.txtMax, STATE.txtNum = "ADD_NAME", STATE.addContactName or "", 14, false
    end
  elseif STATE.screen == "OPTIONS" and STATE.editQuickIdx then
    STATE.txtCtx, STATE.txtVal, STATE.txtMax, STATE.txtNum = "EDIT_QUICK", STATE.editQuickText or "", 140, false
  end
  if not STATE.txtCtx then return false end

  if ch == "C" or ch == "#" then
    STATE.t9Key, STATE.t9Timer = "", 0
    STATE.txtVal = string.sub(STATE.txtVal, 1, math.max(0, #STATE.txtVal - 1))
  elseif STATE.txtNum then
    if not string.match(ch, "^[0-9]$") or #STATE.txtVal >= STATE.txtMax then return false end
    STATE.txtVal = STATE.txtVal .. ch
  elseif UTIL.T9_MAP[ch] then
    if STATE.t9Key == ch and (STATE.t9Timer or 0) > 0 and #STATE.txtVal > 0 then
      STATE.t9Idx = ((STATE.t9Idx or 1) % #UTIL.T9_MAP[ch]) + 1
      STATE.t9Timer = 0.85
      STATE.txtVal = string.sub(STATE.txtVal, 1, #STATE.txtVal - 1) .. string.sub(UTIL.T9_MAP[ch], STATE.t9Idx, STATE.t9Idx)
    elseif #STATE.txtVal < STATE.txtMax then
      STATE.t9Key, STATE.t9Idx, STATE.t9Timer = ch, 1, 0.85
      STATE.txtVal = STATE.txtVal .. string.sub(UTIL.T9_MAP[ch], 1, 1)
    end
  elseif #ch == 1 and #STATE.txtVal < STATE.txtMax then
    STATE.t9Key, STATE.t9Timer = "", 0
    STATE.txtVal = STATE.txtVal .. string.upper(ch)
  else
    return false
  end

  if STATE.txtCtx == "DIAL" then STATE.dialDigits = STATE.txtVal
  elseif STATE.txtCtx == "COMPOSE" then STATE.composeText = STATE.txtVal
  elseif STATE.txtCtx == "ADD_NUM" then STATE.addContactNum = STATE.txtVal
  elseif STATE.txtCtx == "ADD_NAME" then STATE.addContactName = STATE.txtVal
  elseif STATE.txtCtx == "EDIT_QUICK" then STATE.editQuickText = STATE.txtVal end
  return true
end

function UTIL.drawSmsComposeModal(x, y, w, h, pal)
  local isDial = (STATE.smsMode == "DIAL")
  ui.drawRectFilled(vec2(x, y), vec2(x + w, y + h), pal.lcdBg, UTIL.sc(3))
  ui.drawRect(vec2(x, y), vec2(x + w, y + h), pal.accent, UTIL.sc(3), 1.2)
  local hdr = isDial and "TO: 7074-X-XXXXX" or ("MSG > " .. UTIL.formatPhone(STATE.dialDigits))
  UTIL.drawTxt(vec2(x + 4, y + 2), UTIL.fitText(hdr, w - 8, 10), pal.accent, 10)

  local boxY = y + UTIL.sc(15)
  local boxH = UTIL.sc(24)
  ui.drawRectFilled(vec2(x + 3, boxY), vec2(x + w - 3, boxY + boxH), rgbm(0.02, 0.05, 0.10, 0.90), 2)
  ui.drawRect(vec2(x + 3, boxY), vec2(x + w - 3, boxY + boxH), pal.lcdInkDim, 2, 1.0)

  if isDial then
    ui.setCursor(vec2(x + 3, boxY))
    ui.pushItemWidth(w - 6)
    if STATE.kbdFocusedCtx ~= "DIAL" then
      ui.setKeyboardFocusHere()
      STATE.kbdFocusedCtx = "DIAL"
    end
    local upD, chD = ui.inputText("##raceMobileDialTxt", STATE.dialDigits or "", ui.InputTextFlags.CharsDecimal)
    ui.popItemWidth()
    if chD then
      STATE.dialDigits = string.sub(string.gsub(upD or "", "%D", ""), 1, 10)
    end
    local raw = STATE.dialDigits or ""
    local fmtPreview = UTIL.normalizeSixDigits(raw) and ("= " .. UTIL.formatPhone(raw)) or string.format("[%d/10 DIGITS]", #raw)
    UTIL.drawTxt(vec2(x + 4, boxY + boxH + UTIL.sc(3)), fmtPreview, pal.lcdInkDim, 9)
  else
    ui.setCursor(vec2(x + 3, boxY))
    ui.pushItemWidth(w - 6)
    if STATE.kbdFocusedCtx ~= "COMPOSE" then
      ui.setKeyboardFocusHere()
      STATE.kbdFocusedCtx = "COMPOSE"
    end
    local updated, changed = ui.inputText("##raceMobileSmsTxt", STATE.composeText or "", ui.InputTextFlags.None)
    ui.popItemWidth()
    if changed then
      STATE.composeText = UTIL.sanitizeAscii(updated, 160)
    end
    local cntStr = string.format("%d/160 CHARS", #(STATE.composeText or ""))
    UTIL.drawTxt(vec2(x + 4, boxY + boxH + UTIL.sc(3)), cntStr, pal.lcdInkDim, 9)
  end
end

function UTIL.drawQuickPickMenu(x, y, w, h, pal)
  ui.drawRectFilled(vec2(x, y), vec2(x + w, y + h), pal.lcdBg, UTIL.sc(3))
  ui.drawRect(vec2(x, y), vec2(x + w, y + h), pal.accent, UTIL.sc(3), 1.2)
  UTIL.drawTxt(vec2(x + 4, y + 2), "QUICK REPLY", pal.accent, 10)
  local presets = UTIL.getQuickReplies()
  local rows = {
    "1. " .. presets[1],
    "2. " .. presets[2],
    "3. " .. presets[3],
    "4. [CUSTOM TEXT...]"
  }
  STATE.subIdx = math.max(1, math.min(STATE.subIdx or 1, 4))
  local rowH = math.max(UTIL.sc(13), (h - UTIL.sc(16)) / 4)
  for i = 1, 4 do
    local ry = y + UTIL.sc(14) + (i - 1) * rowH
    local hov, clk = UTIL.zoneHit(x + 2, ry, w - 4, rowH - 1)
    if hov then STATE.subIdx = i end
    local sel = (STATE.subIdx == i)
    if sel then ui.drawRectFilled(vec2(x + 2, ry), vec2(x + w - 2, ry + rowH - 1), pal.accent, 2) end
    UTIL.drawTxt(vec2(x + 4, ry + 1), UTIL.fitText(rows[i], w - 10, 9), sel and rgbm(0.02, 0.06, 0.14, 1) or pal.lcdInk, 9)
    if clk then SKELETON.dispatch("SOFTKEY_L") end
  end
end

function UTIL.drawAddContactModal(x, y, w, h, pal)
  ui.drawRectFilled(vec2(x, y), vec2(x + w, y + h), pal.lcdBg, UTIL.sc(3))
  ui.drawRect(vec2(x, y), vec2(x + w, y + h), pal.accent, UTIL.sc(3), 1.2)
  local isStep1 = ((STATE.addContactStep or 1) == 1)
  UTIL.drawTxt(vec2(x + 4, y + 2), isStep1 and "STEP 1: 7074-X-XXXXX" or "STEP 2: DRIVER NAME", pal.accent, 10)
  local boxY = y + UTIL.sc(16)
  local boxH = UTIL.sc(22)
  ui.setCursor(vec2(x + 3, boxY))
  ui.pushItemWidth(w - 6)
  if isStep1 then
    local up, ch = ui.inputText("##raceAddNum", STATE.addContactNum or "", ui.InputTextFlags.None)
    ui.popItemWidth()
    if ch then STATE.addContactNum = string.sub(string.gsub(up or "", "%D", ""), 1, 10) end
    local prev = UTIL.normalizeSixDigits(STATE.addContactNum) and ("= " .. UTIL.formatPhone(STATE.addContactNum)) or "TYPE 6 OR 10 DIGITS"
    UTIL.drawTxt(vec2(x + 4, boxY + boxH + UTIL.sc(3)), prev, pal.lcdInkDim, 9)
  else
    local up, ch = ui.inputText("##raceAddName", STATE.addContactName or "", ui.InputTextFlags.None)
    ui.popItemWidth()
    if ch then STATE.addContactName = UTIL.sanitizeAscii(up, 14) end
    UTIL.drawTxt(vec2(x + 4, boxY + boxH + UTIL.sc(3)), string.format("%d/14 CHARS", #(STATE.addContactName or "")), pal.lcdInkDim, 9)
  end
end

function UTIL.drawQuickEditModal(x, y, w, h, pal)
  ui.drawRectFilled(vec2(x, y), vec2(x + w, y + h), pal.lcdBg, UTIL.sc(3))
  ui.drawRect(vec2(x, y), vec2(x + w, y + h), pal.accent, UTIL.sc(3), 1.2)
  UTIL.drawTxt(vec2(x + 4, y + 2), "EDIT QUICK #" .. tostring(STATE.editQuickIdx or 1), pal.accent, 10)
  local boxY = y + UTIL.sc(16)
  ui.setCursor(vec2(x + 3, boxY))
  ui.pushItemWidth(w - 6)
  local up, ch = ui.inputText("##raceEditQuick", STATE.editQuickText or "", ui.InputTextFlags.None)
  ui.popItemWidth()
  if ch then STATE.editQuickText = UTIL.sanitizeAscii(up, 140) end
  UTIL.drawTxt(vec2(x + 4, boxY + UTIL.sc(24)), string.format("%d/140 CHARS", #(STATE.editQuickText or "")), pal.lcdInkDim, 9)
end

function UTIL.wrapText(str, maxChars)
  local s = UTIL.sanitizeAscii(str or "", 200)
  local w = math.max(8, maxChars or 16)
  if s == "" then return { "(EMPTY)" } end
  local lines = {}
  local pos = 1
  while pos <= #s do
    local chunk = string.sub(s, pos, pos + w - 1)
    if (pos + w - 1) < #s then
      local sp = string.match(chunk, "^(.*)%s+%S*$")
      if sp and #sp >= math.floor(w * 0.45) then
        chunk = sp
        pos = pos + #sp + 1
      else
        pos = pos + w
      end
    else
      pos = pos + w
    end
    table.insert(lines, chunk)
  end
  return (#lines > 0) and lines or { s }
end

function UTIL.getSmsThreads()
  local map, list = {}, {}
  for _, m in ipairs(STATE.inbox) do
    local key = UTIL.formatPhone(m.from)
    local th = map[key]
    if not th then
      th = { from = key, callerId = UTIL.resolveCallerId(key), lastTime = m.time, lastMsg = m.msg, msgs = {} }
      map[key] = th
      table.insert(list, th)
    end
    table.insert(th.msgs, m)
  end
  return list, map
end

function UTIL.drawKeyBtn(pos, sz, lbl, pal, basePx)
  local hov, clk = UTIL.zoneHit(pos.x, pos.y, sz.x, sz.y)
  local bg = hov and pal.accent or pal.chassisBg
  local bd = hov and pal.titleText or pal.chassisBorder
  local tx = hov and pal.lcdBg or pal.titleText
  ui.drawRectFilled(pos, pos + sz, bg, UTIL.sc(3))
  ui.drawRect(pos, pos + sz, bd, UTIL.sc(3), 1.0)
  local m = UTIL.measure(lbl, basePx or 11)
  UTIL.drawTxt(
    vec2(pos.x + math.max(2, math.floor((sz.x - m.x) * 0.5)), pos.y + math.max(1, math.floor((sz.y - m.y) * 0.5))),
    lbl, tx, basePx or 11
  )
  return clk
end

function UTIL.bakeSprite(spr)
  if not spr or spr.spans then return spr end
  local spans, pal, haloPal, midPal, corePal = {}, spr.pal, {}, {}, {}
  local isPill = ((spr.w or 0) > 32)
  local a1 = isPill and 0.14 or 0.22
  local a2 = isPill and 0.26 or 0.42
  local a3 = isPill and 0.72 or 0.86
  for idx = 1, #pal do
    local c = pal[idx]
    if c then
      haloPal[idx] = rgbm(c.r, c.g, c.b, a1)
      midPal[idx]  = rgbm(c.r, c.g, c.b, a2)
      corePal[idx] = rgbm(c.r, c.g, c.b, a3)
    end
  end
  local rowIdx = 0
  for _, chunk in ipairs(spr.rle) do
    for line in string.gmatch(chunk, "[^\r\n]+") do
      rowIdx = rowIdx + 1
      local col = 0
      for cntStr, hexDig in string.gmatch(line, "(%d+):([0-9A-F])") do
        local cnt = tonumber(cntStr) or 0
        local idx = tonumber(hexDig, 16) or 0
        if idx > 0 and cnt > 0 and pal[idx] then
          spans[#spans + 1] = { rowIdx - 1, col, cnt, corePal[idx], midPal[idx], haloPal[idx] }
        end
        col = col + cnt
      end
    end
  end
  spr.spans = spans
  spr.rle = nil
  return spr
end

local _spP1, _spP2 = vec2(), vec2()
function UTIL.drawBakedSprite(spr, x0, y0, sx, sy, cx1, cy1, cx2, cy2)
  if not spr then return end
  if not spr.spans then UTIL.bakeSprite(spr) end
  local scaleX = sx or 1.0
  local scaleY = sy or scaleX
  local minX, minY = cx1 or -1e9, cy1 or -1e9
  local maxX, maxY = cx2 or  1e9, cy2 or  1e9
  local spans = spr.spans
  local n = #spans
  local maxFn, minFn, rectFn = math.max, math.min, ui.drawRectFilled
  if (spr.h or 0) >= 100 then
    local cX, cY = scaleX * 0.06, scaleY * 0.06
    for i = 1, n do
      local sp = spans[i]
      local px, py = x0 + sp[2] * scaleX, y0 + sp[1] * scaleY
      local x1, y1 = maxFn(minX, px - cX), maxFn(minY, py - cY)
      local x2, y2 = minFn(maxX, px + sp[3] * scaleX + cX), minFn(maxY, py + scaleY + cY)
      if x2 > x1 and y2 > y1 then
        _spP1.x, _spP1.y, _spP2.x, _spP2.y = x1, y1, x2, y2
        rectFn(_spP1, _spP2, sp[4], 0)
      end
    end
    return
  end
  local function drawClamped(px1, py1, px2, py2, col, rad)
    local x1, y1 = maxFn(minX, px1), maxFn(minY, py1)
    local x2, y2 = minFn(maxX, px2), minFn(maxY, py2)
    if x2 > x1 and y2 > y1 then
      local r = (x1 > px1 or y1 > py1 or x2 < px2 or y2 < py2) and 0 or rad
      _spP1.x, _spP1.y, _spP2.x, _spP2.y = x1, y1, x2, y2
      rectFn(_spP1, _spP2, col, r)
    end
  end
  local hX, hY = scaleX * 0.42, scaleY * 0.42
  local mX, mY = scaleX * 0.20, scaleY * 0.20
  local cX, cY = scaleX * 0.04, scaleY * 0.04
  local rHalo = minFn(scaleX, scaleY) * 0.55
  local rMid  = minFn(scaleX, scaleY) * 0.32
  for i = 1, n do
    local sp = spans[i]
    local px, py = x0 + sp[2] * scaleX, y0 + sp[1] * scaleY
    drawClamped(px - hX, py - hY, px + sp[3] * scaleX + hX, py + scaleY + hY, sp[6], rHalo)
  end
  for i = 1, n do
    local sp = spans[i]
    local px, py = x0 + sp[2] * scaleX, y0 + sp[1] * scaleY
    drawClamped(px - mX, py - mY, px + sp[3] * scaleX + mX, py + scaleY + mY, sp[5], rMid)
  end
  for i = 1, n do
    local sp = spans[i]
    local px, py = x0 + sp[2] * scaleX, y0 + sp[1] * scaleY
    drawClamped(px - cX, py - cY, px + sp[3] * scaleX + cX, py + scaleY + cY, sp[4], 0)
  end
end

local TFT_COL_SCAN = rgbm(0.03, 0.05, 0.08, 0.14)
local TFT_ROW_SCAN = rgbm(0.04, 0.06, 0.10, 0.13)
local TFT_SUB_R    = rgbm(1.00, 0.18, 0.18, 0.045)
local TFT_SUB_G    = rgbm(0.18, 1.00, 0.28, 0.040)
local TFT_SUB_B    = rgbm(0.22, 0.45, 1.00, 0.050)
local TFT_HAZE_TOP = rgbm(0.86, 0.94, 1.00, 0.09)
local TFT_HAZE_BTM = rgbm(0.72, 0.84, 0.96, 0.04)
local TFT_VIGNETTE = rgbm(0.02, 0.04, 0.08, 0.22)
local TFT_GLARE_HI = rgbm(1.00, 1.00, 1.00, 0.085)
local TFT_GLARE_LO = rgbm(1.00, 1.00, 1.00, 0.0)

function UTIL.drawTftGlass(lcdX, lcdY, lcdW, lcdH, cols, rows, prof)
  if lcdW <= 2 or lcdH <= 2 then return end
  local nCols = math.min(36, cols or 36)
  local nRows = math.min(48, rows or 48)
  local p0, p1 = vec2(lcdX, lcdY), vec2(lcdX + lcdW, lcdY + lcdH)
  local pitchX, pitchY = lcdW / nCols, lcdH / nRows
  local colScan = (prof and prof.colScan) or TFT_COL_SCAN
  local rowScan = (prof and prof.rowScan) or TFT_ROW_SCAN
  local subR    = (prof and prof.subR)    or TFT_SUB_R
  local subG    = (prof and prof.subG)    or TFT_SUB_G
  local subB    = (prof and prof.subB)    or TFT_SUB_B
  local hazeTop = (prof and prof.hazeTop) or TFT_HAZE_TOP
  local hazeBtm = (prof and prof.hazeBtm) or TFT_HAZE_BTM
  local glareHi = (prof and prof.glareHi) or TFT_GLARE_HI
  ui.drawRectFilledMultiColor(p0, p1, hazeTop, hazeTop, hazeBtm, hazeBtm)
  local rectFn = ui.drawRectFilled
  local rowThick = math.max(0.75, pitchY * 0.24)
  _spP1.x, _spP2.x = lcdX, lcdX + lcdW
  for r = 1, nRows - 1 do
    local y = lcdY + r * pitchY
    _spP1.y, _spP2.y = y, y + rowThick
    rectFn(_spP1, _spP2, rowScan, 0)
  end
  local colThick = math.max(0.70, pitchX * 0.22)
  local subW = pitchX * 0.333
  _spP1.y, _spP2.y = lcdY, lcdY + lcdH
  for c = 0, nCols - 1 do
    local x = lcdX + c * pitchX
    _spP1.x, _spP2.x = x, x + subW
    rectFn(_spP1, _spP2, subR, 0)
    _spP1.x, _spP2.x = x + subW, x + subW * 2.0
    rectFn(_spP1, _spP2, subG, 0)
    _spP1.x, _spP2.x = x + subW * 2.0, x + pitchX
    rectFn(_spP1, _spP2, subB, 0)
    if c > 0 then
      _spP1.x, _spP2.x = x, x + colThick
      rectFn(_spP1, _spP2, colScan, 0)
    end
  end
  local pad = math.max(2.0, math.min(lcdW, lcdH) * 0.03)
  ui.drawRect(vec2(lcdX + 0.5, lcdY + 0.5), vec2(lcdX + lcdW - 0.5, lcdY + lcdH - 0.5), TFT_VIGNETTE, 0, pad)
  ui.drawRectFilledMultiColor(p0, vec2(lcdX + lcdW, lcdY + lcdH * 0.34), glareHi, TFT_GLARE_LO, TFT_GLARE_LO, TFT_GLARE_LO)
end

function UTIL.drawK800TftGlass(lcdX, lcdY, lcdW, lcdH)
  UTIL.drawTftGlass(lcdX, lcdY, lcdW, lcdH, 120, 160, UTIL.k800TftProfile)
end

function UTIL.getPalette(skin)
  local sp = skin and skin.palette
  if sp then return sp end
  return {
    chassisBg     = CFG.CHASSIS_BG,
    chassisBorder = CFG.CHASSIS_BDR,
    accent        = CFG.CHASSIS_ACC,
    titleText     = CFG.CHASSIS_TXT,
    lcdBg         = CFG.LCD_BG_IDLE,
    lcdFlash      = CFG.LCD_BG_FLASH,
    lcdBorder     = CFG.LCD_BORDER,
    lcdInk        = CFG.LCD_INK,
    lcdInkDim     = CFG.LCD_INK_DIM
  }
end

function UTIL.drawAppGlyph(kind, cx, cy, r, bgCol)
  local wht = rgbm(0.96, 0.98, 1.00, 1.00)
  local cyn = rgbm(0.18, 0.78, 0.98, 1.00)
  local amb = rgbm(0.98, 0.68, 0.18, 1.00)
  local grn = rgbm(0.24, 0.90, 0.44, 1.00)
  local red = rgbm(0.94, 0.30, 0.36, 1.00)
  if kind == "phone" then
    ui.drawRectFilled(vec2(cx - r * 0.85, cy - r * 0.42), vec2(cx + r * 0.85, cy - r * 0.08), grn, 2)
    ui.drawRectFilled(vec2(cx - r * 0.85, cy - r * 0.25), vec2(cx - r * 0.38, cy + r * 0.38), grn, 1.5)
    ui.drawRectFilled(vec2(cx + r * 0.38, cy - r * 0.25), vec2(cx + r * 0.85, cy + r * 0.38), grn, 1.5)
  elseif kind == "sms" then
    ui.drawRectFilled(vec2(cx - r * 0.90, cy - r * 0.56), vec2(cx + r * 0.90, cy + r * 0.56), wht, 1.5)
    ui.drawLine(vec2(cx - r * 0.86, cy - r * 0.52), vec2(cx, cy + r * 0.12), amb, 1.5)
    ui.drawLine(vec2(cx + r * 0.86, cy - r * 0.52), vec2(cx, cy + r * 0.12), amb, 1.5)
  elseif kind == "web" then
    ui.drawCircleFilled(vec2(cx, cy), r * 0.82, rgbm(0.10, 0.42, 0.82, 1.00), 14)
    ui.drawCircle(vec2(cx, cy), r * 0.82, cyn, 14, 1.2)
    ui.drawLine(vec2(cx - r * 0.80, cy), vec2(cx + r * 0.80, cy), wht, 1.0)
    ui.drawLine(vec2(cx, cy - r * 0.80), vec2(cx, cy + r * 0.80), wht, 1.0)
  elseif kind == "games" then
    ui.drawRectFilled(vec2(cx - r * 0.88, cy - r * 0.42), vec2(cx + r * 0.88, cy + r * 0.36), rgbm(0.46, 0.26, 0.78, 1.00), 2.5)
    ui.drawLine(vec2(cx - r * 0.62, cy - r * 0.04), vec2(cx - r * 0.30, cy - r * 0.04), wht, 1.3)
    ui.drawLine(vec2(cx - r * 0.46, cy - r * 0.20), vec2(cx - r * 0.46, cy + r * 0.12), wht, 1.3)
    ui.drawCircleFilled(vec2(cx + r * 0.48, cy - r * 0.04), r * 0.14, amb, 8)
  elseif kind == "camera" then
    ui.drawRectFilled(vec2(cx - r * 0.90, cy - r * 0.46), vec2(cx + r * 0.90, cy + r * 0.56), rgbm(0.26, 0.30, 0.38, 1.00), 2)
    ui.drawRect(vec2(cx - r * 0.90, cy - r * 0.46), vec2(cx + r * 0.90, cy + r * 0.56), wht, 2, 1.1)
    ui.drawCircle(vec2(cx, cy + r * 0.05), r * 0.38, cyn, 12, 1.3)
  elseif kind == "contacts" then
    ui.drawRectFilled(vec2(cx - r * 0.82, cy - r * 0.64), vec2(cx - r * 0.15, cy - r * 0.40), amb, 1)
    ui.drawRectFilled(vec2(cx - r * 0.82, cy - r * 0.44), vec2(cx + r * 0.82, cy + r * 0.62), rgbm(0.92, 0.72, 0.24, 1.00), 2)
  elseif kind == "calendar" then
    ui.drawRectFilled(vec2(cx - r * 0.76, cy - r * 0.58), vec2(cx + r * 0.76, cy + r * 0.64), wht, 1.5)
    ui.drawRectFilled(vec2(cx - r * 0.76, cy - r * 0.58), vec2(cx + r * 0.76, cy - r * 0.22), red, 1)
  elseif kind == "music" then
    ui.drawRectFilled(vec2(cx - r * 0.30, cy - r * 0.72), vec2(cx + r * 0.62, cy - r * 0.48), amb, 0)
    ui.drawLine(vec2(cx - r * 0.28, cy - r * 0.58), vec2(cx - r * 0.28, cy + r * 0.50), wht, 1.4)
    ui.drawLine(vec2(cx + r * 0.60, cy - r * 0.64), vec2(cx + r * 0.60, cy + r * 0.40), wht, 1.4)
    ui.drawCircleFilled(vec2(cx - r * 0.46, cy + r * 0.52), r * 0.22, amb, 8)
    ui.drawCircleFilled(vec2(cx + r * 0.42, cy + r * 0.42), r * 0.22, amb, 8)
  else
    ui.drawLine(vec2(cx - r * 0.62, cy + r * 0.62), vec2(cx + r * 0.62, cy - r * 0.62), wht, 2.4)
    ui.drawCircleFilled(vec2(cx - r * 0.58, cy + r * 0.58), r * 0.28, wht, 8)
    ui.drawCircleFilled(vec2(cx + r * 0.58, cy - r * 0.58), r * 0.28, wht, 8)
    ui.drawCircleFilled(vec2(cx + r * 0.70, cy - r * 0.70), r * 0.14, bgCol or rgbm(0.05, 0.12, 0.28, 1), 6)
  end
end


-- === 03A. NOKIA 3320 84x48 STN VIRTUAL LCD FRAMEBUFFER ======================
local LCD3320 = {
  W = 84, H = 48,
  buf = {},
  prev = {},
  calMode = false,
  ICONS = {
    ant = "2.2#5.1#4.|1.3#4.3#3.|2.2#3.5#2.|2.2#5.1#4.|9.1#4.|9#5.",
    bat = "10.3#3.|9.2#1.2#2.|1.10#1.2#2.|1.10#1.2#2.|1.3#5.2#1.2#2.|10.3#3.|16.",
    sms = "1.12#2.|1.3#6.3#2.|1.1#2.2#2.2#2.1#2.|1.1#4.2#4.1#2.|1.1#10.1#2.|1.12#2.|15.",
    tel = "19.|4.10#5.|2.14#3.|1.4#8.4#2.|1.4#8.4#2.|2.2#10.2#3.|19.",
    set = "4.1#4.1#4.2#3.|4.1#4.1#4.1#1.1#2.|4.1#4.1#4.1#4.|2.3#2.3#2.3#4.|1.1#2.1#1.4#1.4#4.|2.2#3.2#3.2#5.",
    gam = "20.|1.2#3.1#3.1#2.1#1.1#1.1#2.|1.2#3.5#2.5#2.|1.2#3.4#3.4#3.|2.2#3.1#6.1#5.|3.1#4.1#6.1#4.|3.1#4.1#6.1#4."
  },
  FONT4 = {
    A="2#|#.#|###|#.#|#.#", B="##.|#.#|##.|#.#|##.", C=".##|#..|#..|#..|.##", D="##.|#.#|#.#|#.#|##.",
    E="###|#..|##.|#..|###", F="###|#..|##.|#..|#..", G=".##|#..|#.#|#.#|.##", H="#.#|#.#|###|#.#|#.#",
    I="###|.#.|.#.|.#.|###", J="..#|..#|..#|#.#|.#.", K="#.#|#.#|##.|#.#|#.#", L="#..|#..|#..|#..|###",
    M="#.#|###|###|#.#|#.#", N="#.#|###|###|###|#.#", O=".#.|#.#|#.#|#.#|.#.", P="##.|#.#|##.|#..|#..",
    Q=".#.|#.#|#.#|.##|..#", R="##.|#.#|##.|#.#|#.#", S=".##|#..|.#.|..#|##.", T="###|.#.|.#.|.#.|.#.",
    U="#.#|#.#|#.#|#.#|###", V="#.#|#.#|#.#|.#.|.#.", W="#.#|###|###|#.#|#.#", X="#.#|.#.|.#.|.#.|#.#",
    Y="#.#|.#.|.#.|.#.|.#.", Z="###|..#|.#.|#..|###", ["0"]=".#.|#.#|#.#|#.#|.#.", ["1"]=".#.|##.|.#.|.#.|###",
    ["2"]="##.|..#|.#.|#..|###", ["3"]="##.|..#|.#.|..#|##.", ["4"]="#.#|#.#|###|..#|..#", ["5"]="###|#..|##.|..#|##.",
    ["6"]=".##|#..|###|#.#|.#.", ["7"]="###|..#|.#.|.#.|.#.", ["8"]=".#.|#.#|.#.|#.#|.#.", ["9"]=".#.|#.#|.##|..#|##.",
    [":"]="...|.#.|...|.#.|...", ["-"]="...|...|###|...|...", ["."]="...|...|...|...|.#.",
    ["@"]=".##|#.#|###|#..|.##", ["("]=".#.|#..|#..|#..|.#.", [")"]=".#.|..#|..#|..#|.#.",
    ["_"]="...|...|...|...|###", ["/"]="..#|..#|.#.|#..|#..", ["+"]="...|.#.|###|.#.|...",
    [" "] ="...|...|...|...|..."
  }
}

for i = 1, 84 * 48 do
  LCD3320.buf[i] = 0
  LCD3320.prev[i] = 0
end

-- === 03B. AUTHENTIC HANDSET BOOT SEQUENCES ==================================
local LCDSL45, K800_SPRITES, RAZR_SPRITES
local BOOT = {}



function BOOT.trigger(skinId)
  local id = skinId or STORE.skinId
  if id == "se_k800i" then
    STATE.k800SplashDur = 0.3 + math.random() * 1.0
    STATE.bootDur = STATE.k800SplashDur + 0.25 + 1.50
  elseif id == "moto_razr_v3" then
    STATE.razrSplashDur = 0.3 + math.random() * 1.0
    STATE.bootDur = STATE.razrSplashDur + 0.55 + 2.90
    STATE.razrElTimer = STATE.bootDur + 0.6
  else
    STATE.bootDur = (id == "nokia_3320") and 3.95 or 3.4
  end
  STATE.bootTimer = STATE.bootDur
  STATE.screen = "IDLE"
  STATE.smsThread = nil
  if id == "se_k800i" then STATE.seAsleep = false; STATE.seIdleTimer = 0 end
  if id == "nokia_3320" then STATE.nokiaIdleTimer = 0 end
  if id == "legacy_stock" then STATE.oemIdleTimer = 0 end
end


BOOT.NOKIA_FRAMES = {
  {
    [6]="2.1#2.1#1.2#", [7]="4.1#4.1#", [8]="1#3.1#1.1#1.", [9]="3.1#1.1#", [10]="1#1.1#",
    [11]="5.1#1.1#1.1#1.", [12]="12.1#4.3#15.1#3.1#1.1#", [13]="1#9.1#12.1#5.1#3.1#3.1#",
    [14]="7.1#1.1#2.1#1.1#1.1#4.1#2.1#1.1#1.1#1.1#2.1#1.1#1.1#1.1#",
    [15]="1.1#2.1#1.1#3.1#1.5#1.7#1.1#1.1#1.1#1.",
    [16]="14.2#1.3#2.2#3.1#4.1#", [17]="2.1#2.1#7.1#", [18]="9.1#1.1#8.1#15.1#2.1#1.1#1.1#1.1#",
    [19]="4.1#27.1#1.1#3.2#27.1#1.2#1.2#",
    [20]="2.1#5.1#8.2#1.1#3.1#1.1#2.1#1.1#1.1#1.1#31.1#1.1#2.1#1.2#1.",
    [21]="1#4.1#1.1#2.5#1.2#1.2#1.2#1.1#1.2#1.1#1.1#1.1#4.1#32.1#4.1#1.1#",
    [22]="1.1#1.1#2.1#5.2#1.1#2.1#1.1#1.1#13.1#37.1#3.2#",
    [23]="8.1#2.1#14.1#2.1#2.1#1.1#1.1#2.1#1.1#33.1#3.1#2.1#",
    [24]="31.1#6.1#33.1#2.3#2.1#", [25]="7.1#4.1#8.1#2.2#1.1#2.2#36.1#2.2#1.1#1.4#2.2#",
    [26]="2.1#2.1#2.1#1.1#1.7#1.1#2.1#1.1#1.1#1.2#1.37.1#4.1#2.6#",
    [27]="1.1#2.1#2.1#1.6#1.1#2.1#8.1#2.1#37.1#2.1#3.4#2.1#",
    [28]="1.1#2.1#2.1#10.1#2.1#5.2#2.1#41.2#2.3#2.1#",
    [29]="2.1#2.1#3.1#2.1#2.1#3.1#4.1#1.1#42.1#1.1#3.1#5.3#",
    [30]="4#2.1#1.1#1.1#2.1#9.1#59.1#", [31]="1.1#2.1#69.1#1.1#1.3#", [32]="77.3#3.1#", [33]="75.1#"
  },
  {
    [5]="6.1#4.2#", [6]="4.1#3.1#1.1#1.", [7]="2.2#1.1#1.1#3.", [8]="1#1.1#2.2#1.2#",
    [9]="3.2#1.3#", [10]="4#1.1#", [11]="1.1#1.1#", [12]="12.1#2.1#",
    [13]="1#4.1#1.4#3.1#18.1#4.1#1.1#1.1#", [14]="2.1#3.1#2.3#1.1#1.3#1.1#7.1#3.1#1.1#2.1#1.3#2.",
    [15]="1#3.1#2.4#1.1#1.2#2.1#4.1#1.1#1.1#3.1#2.1#2#1.1#3.1#",
    [16]="1#1.1#2.19#1.10#2.5#24.1#16.1#",
    [17]="3.1#6.15#1.1#1.1#1.1#2.1#6.1#1.1#3.1#18.1#1.3#1.1#2.1#1.1#1.1#2.1#",
    [18]="1.1#3.1#1.1#1.1#1.15#1.1#1.1#1.1#1.1#2.1#4.1#1.1#2.16.8#1.2#1.2#2.3#",
    [19]="1#5.1#3.1#18.1#4.1#6.3#1.3#26.10#",
    [20]="4.1#5.2#2.3#5.1#4.1#4.1#3.1#2.2#1.5#30.8#",
    [21]="1#1.1#3.1#1.1#1.3#1.2#1.4#2.1#1.1#4.1#2.1#1.2#1.2#26.1#2.1#1.1#4.1#1.4#",
    [22]="1.2#1.1#1.3#1.12#1.5#1.6#1.1#1.1#1.25.1#2.1#1.13#",
    [23]="1#2.1#1.1#1.1#1.21#1.3#1.1#1.1#1.26.16#",
    [24]="2.1#4.1#1.17#1.1#1.1#2.11#21.5#1.4#1.1#1.5#",
    [25]="3.1#8.1#12.1#3.2#1.5#1.38.3#1.1#1.9#",
    [26]="1#3.1#1.1#1.1#1.1#4.1#3.1#1.1#1.1#2.3#1.1#1.4#31.9#1.7#",
    [27]="1.2#2.1#2.2#2.4#2.16#34.4#1.1#1.1#1.1#1.6#",
    [28]="1#2.1#1.18#1.2#1.1#1.4#32.1#1.1#8.1#1.6#",
    [29]="5#1.1#1.1#1.1#1.5#3.1#1.1#2.1#1.2#1.1#42.3#1.2#1.4#",
    [30]="10#1.3#1.15#43.5#1.5#", [31]="3#1.9#55.1#1.4#", [32]="7#64.1#"
  },
   {
    [5]="6.1#4.2#", [6]="4.1#3.1#1.1#1.", [7]="1#1.2#1.1#1.2#", [8]="1#1.1#2.2#1.2#",
    [9]="3.2#1.3#", [10]="4#1.1#", [11]="1.1#1.1#", [12]="12.1#2.2#",
    [13]="5.1#1.4#2.2#17.1#2.1#1.1#2.1#1.3#", [14]="2.1#3.1#2.3#1.1#1.1#1.1#1.1#7.1#3.1#1.1#2.1#1.3#2.",
    [15]="1#3.1#2.2#1.1#1.1#1.2#2.1#4.1#1.1#1.1#3.1#2.1#2#1.1#3.2#38.1#",
    [16]="1#1.1#2.16#1.2#1.10#2.3#1.2#24.1#3.1#12.1#",
    [17]="3.1#6.15#1.1#1.1#1.1#2.1#6.1#1.1#3.1#18.1#1.3#1.1#2.1#1.1#1.1#2.2#",
    [18]="1.1#3.1#1.1#1.1#1.15#1.1#1.1#1.1#1.1#2.1#4.1#1.1#1.1#17.8#1.2#1.2#2.3#",
    [19]="1#9.1#15.1#2.1#4.1#5.4#1.3#26.10#",
    [20]="4.1#5.2#2.2#6.1#4.1#4.1#3.1#2.2#1.5#29.9#",
    [21]="1#1.1#3.1#1.1#1.3#1.2#1.2#1.1#2.1#1.1#4.1#2.1#1.5#26.1#2.1#1.1#4.1#1.4#",
    [22]="1.2#1.1#1.16#1.5#1.6#1.1#1.1#1.25.1#2.1#1.13#",
    [23]="1#2.1#1.1#1.23#1.3#1.1#1.1#1.26.16#",
    [24]="2.1#4.1#1.17#1.1#1.1#2.2#1.2#2.5#21.5#1.1#1.2#1.1#1.5#",
    [25]="3.1#8.1#12.1#3.2#1.2#1.2#1.38.3#1.1#1.9#",
    [26]="1#3.1#1.1#1.1#1.1#4.1#3.1#1.1#1.1#1.1#2.3#1.1#1.4#31.9#1.7#",
    [27]="1.2#2.1#2.2#2.23#34.4#1.1#5.6#",
    [28]="1#2.1#1.18#1.2#1.1#1.4#32.1#1.1#8.1#1.6#",
    [29]="5#1.3#1.1#1.5#1.1#1.1#1.1#2.1#1.2#1.1#42.11#",
    [30]="10#1.1#1.17#43.11#", [31]="3#1.9#55.1#1.4#", [32]="7#64.1#"
  },
  {
    [5]="7.1#5.2#", [6]="4.1#2.2#1.5#", [7]="2.1#1.5#1.4#", [8]="1.1#3.1#1.5#",
    [9]="2.1#1.1#1.5#", [10]="8#", [11]="2.3#", [12]="1#", [13]="4.1#",
    [14]="3.1#6.1#2.1#1.1#3.1#1.1#15.1#1.1#1.1#1.2#2.2#17.2#1.1#1.4#5.3#",
    [15]="1#4.1#1.2#1.2#1.1#1.4#3.1#1.1#1.2#2.1#8.12#18.20#",
    [16]="2.2#2.1#2.13#1.2#1.2#1.2#1.1#1.12#28.2#1.11#",
    [17]="1.1#2.1#1.1#1.14#3.1#1.1#2.2#1.2#1.3#2.1#32.12#",
    [18]="4.2#1.23#1.2#1.2#3.1#6.3#15.1#1.1#1.1#1.2#1.1#1.7#",
    [19]="2.2#2.7#1.18#1.3#5.1#6.7#15.1#1.1#1.1#1.6#1.6#",
    [20]="1.1#3.1#2.1#4.2#1.2#1.2#12.1#6.1#2.7#13.1#1.21#",
    [21]="2.1#1.1#1.1#1.5#1.2#2.1#1.1#1.4#1.1#1.1#1.1#4.1#4.7#25.16#",
    [22]="1.1#1.4#2.13#1.2#1.1#1.2#1.1#1.1#2.7#24.3#6.2#1.6#",
    [23]="2.1#1.1#1.17#1.2#1.1#1.1#2.1#1.3#1.4#1.1#22.3#1.17#",
    [24]="45#18.3#10.8#", [25]="15#1.7#1.1#2.1#4.1#1.10#19.3#10.9#",
    [26]="1#1.1#2.1#1.1#1.4#2.2#9.1#2.1#1.1#1.1#1.2#1.2#33.9#1.4#",
    [27]="3#1.2#1.5#1.2#2.3#1.5#1.13#30.7#7.2#",
    [28]="1.1#1.2#2.1#1.22#1.3#33.1#12.1#",
    [29]="3#1.18#1.2#1.1#1.1#1.3#1.1#36.1#", [30]="10#1.23#", [31]="1#1.1#1.2#1.17#", [32]="10#"
  },
  {
    [5]="14.1#", [6]="4.1#3.1#1.1#1.3#", [7]="2.1#2.2#1.1#1.4#", [8]="1.1#3.1#2.4#",
    [9]="2.1#1.1#1.2#1.2#", [10]="1#3.4#", [11]="2.3#", [12]="1#", [14]="3.1#15.1#1.1#15.1#1.1#1.1#1.2#2.2#17.2#1.1#1.2#1.1#5.1#1.",
    [15]="1#4.1#1.2#1.2#2.5#3.1#1.1#1.2#2.1#9.1#1.3#17.17#2.1#",
    [16]="2.1#3.1#2.5#1.2#1.1#1.2#13.1#1.1#1.7#18.1#1.5#1.3#1.1#",
    [17]="1.1#2.1#1.1#1.12#1.1#3.1#1.1#2.2#1.2#1.3#2.1#33.1#1.10#",
    [18]="5.1#1.4#1.18#1.2#1.1#4.1#14.1#16.1#3.1#1.1#2.1#1.7#",
    [19]="6.2#4.1#1.3#1.12#1.1#2.1#14.1#16.1#3.1#1.1#2.1#1.7#",
    [20]="1.1#3.1#2.1#5.1#1.1#2.1#13.1#6.1#2.1#1.1#1.3#15.1#1.1#1.1#1.6#1.6#",
    [21]="2.1#1.1#1.1#2.2#1.1#1.2#2.1#1.1#1.1#4.1#1.1#1.1#4.1#4.6#13.1#21#",
    [22]="1.1#1.1#1.2#2.5#1.2#1.1#1.2#1.1#1.2#2.7#24.6#1.9#",
    [23]="2.1#1.1#1.14#1.2#1.2#1.1#1.1#2.1#1.3#1.4#1.1#22.3#1.2#1.1#1.12#",
    [24]="1.1#1.41#19.3#1.9#1.7#", [25]="1.1#1.2#1.1#1.2#1.4#1.5#1.1#1.2#1.4#1.1#1.2#1.3#19.1#1.1#11.7#",
    [26]="1#1.1#2.1#1.1#2.3#2.1#10.1#2.1#1.1#1.1#1.2#1.2#33.9#",
    [27]="1#1.1#1.1#3.1#1.1#10.4#2.13#31.8#7.2#",
    [28]="1.1#1.2#2.1#1.22#1.3#33.1#12.1#", [29]="3#1.18#1.2#1.1#1.1#1.3#1.1#36.1#",
    [30]="10#1.1#1.1#2.4#1.9#1.1#1.", [31]="1#1.1#1.2#1.17#", [32]="10#"
  },
  {
    [5]="15.2#2.1#", [6]="10.1#1.1#1.1#3.1#", [7]="8.1#6.4#", [8]="10.1#5.1#",
    [9]="2.1#1.1#1.1#1.8#", [10]="9.1#1.2#", [11]="5.1#2.3#", [12]="1.1#1.1#1.1#1.1#1.",
    [13]="6.2#", [14]="2.1#59.1#2.1#2.1#", [15]="6.1#2.1#52.3#1.1#1.1#1.1#1.1#",
    [16]="1#19.1#3.1#9.1#15.1#13.13#", [17]="2.1#2.1#1.1#1.2#1.1#1.6#2.1#2.1#6.1#6.1#1.1#1.1#15.1#1.2#1.4#1.1#3.1#",
    [18]="10.2#2.1#1.3#2.1#2.1#1.1#1.1#4.1#3.1#3.1#2.2#12.1#1.1#2.1#1.11#3.1#",
    [19]="2.1#4.1#1.9#2.5#2.1#2.1#1.1#2.2#1.4#2.2#11.13#1.2#1.4#1.1#",
    [20]="1#3.1#1.1#1.12#1.1#1.1#2.2#1.5#1.4#1.2#4.1#3.3#12.1#2.1#1.12#",
    [21]="3.1#3.1#2.2#1.1#1.27#2.2#3.1#12.1#2.2#1.12#",
    [22]="1.1#1.1#3.1#1.1#2.1#4.1#7.1#2.1#3.1#3.1#1.1#13.1#7.3#1.2#1.2#1.1#1.9#",
    [23]="5.1#2.1#1.5#1.2#5.1#2.1#16.1#2.7#7.3#1.2#1.12#",
    [24]="1.1#1.5#1.4#1.2#2.5#2.1#3.1#1.1#2.1#1.3#1.1#1.4#1.3#21.1#1.1#1.9#",
    [25]="1#1.21#1.2#2.3#1.1#1.4#1.9#25.1#1.10#",
    [26]="3#1.2#1.36#1.4#18.6#1.6#1.4#", [27]="17#2.2#1.6#1.12#26.1#1.17#",
    [28]="2.1#1.1#1.2#2.1#1.2#6.1#2.1#1.1#1.2#1.1#1.3#1.4#35.5#",
    [29]="2#1.1#1.1#2.2#1.5#1.4#2.1#2.1#1.2#1.3#1.4#44.2#",
    [30]="38#38.", [31]="2#1.3#1.17#1.1#1.1#1.6#", [32]="4#1.26#"
  },
  {
    [5]="16.1#3.1#3.1#", [6]="14.1#3.1#2.1#1.2#", [7]="11.1#4.1#3.1#2.1#", [8]="6.1#5.3#2.1#2.1#",
    [9]="4.1#2.2#6.2#1.1#1.1#", [10]="1.2#5.1#1.1#2.6#", [11]="5.1#1.1#1.1#2.4#", [12]="1#2.1#4.1#2.1#1.1#",
    [13]="7.2#1.3#45.1#1.1#2.1#", [14]="6.1#51.5#1.2#1.1#1.1#", [15]="1#2.1#8.3#43.1#1.1#1.3#1.2#1.1#1.2#1.1#2.2#",
    [16]="5.1#3.1#2.1#7.1#1.1#33.11#1.5#3.2#4.1#", [17]="1#1.1#4.1#2.2#2.3#7.1#1.1#31.4#1.6#1.3#2.1#3.3#",
    [18]="3.1#7.2#1.1#2.3#1.1#1.4#1.1#1.1#29.1#1.2#1.5#1.3#1.1#",
    [19]="2.1#2.1#2.1#2.2#2.4#1.1#1.1#1.1#1.1#2.1#4.1#2.1#3.3#2.1#2.1#7.2#1.1#1.4#1.6#1.4#1.1#",
    [20]="9.2#2.4#1.2#1.1#1.1#1.1#1.1#2.1#1.1#6.1#7.1#1.14#1.3#7.1#1.1#1.1#2.4#1.11#",
    [21]="1#1.1#1.1#1.3#1.18#1.1#1.1#1.1#1.1#1.14#1.3#7.2#1.2#1.2#1.9#",
    [22]="3.2#2.1#1.2#1.5#1.28#1.1#1.1#1.1#1.16#1.1#1.10#",
    [23]="1.1#3.1#1.1#1.6#1.1#2.1#1.1#3.1#14.1#1.1#1.1#3.1#1.1#16.3#1.2#1.3#1.1#1.8#1.1#1.3#",
    [24]="1.1#1.2#1.1#1.3#1.2#1.2#2.3#1.3#6.1#2.1#2.1#1.1#12.2#1.3#5.2#1.3#1.8#1.1#1.3#",
    [25]="1.3#1.2#1.2#1.4#2.2#1.3#1.1#1.1#2.1#2.1#6.5#2.5#9.13#1.6#",
    [26]="2#1.25#1.3#2.1#3.1#2.5#1.5#21.5#1.4#", [27]="50#26.4#1.3#",
    [28]="1.9#1.2#1.1#1.1#2.2#1.1#1.1#1.2#1.1#1.1#1.3#1.7#31.4#",
    [29]="1#1.1#1.1#1.1#2.6#1.1#1.1#1.2#1.1#2.3#1.2#1.8#", [30]="24#1.8#1.11#",
    [31]="22#1.3#1.1#1.7#1.3#", [32]="30#1.8#"
  },
  {
    [5]="16.1#3.1#3.1#", [6]="14.1#3.1#2.1#1.2#", [7]="11.1#4.1#3.1#1.1#", [8]="6.1#5.3#3.1#1.1#",
    [9]="4.1#2.2#1.1#4.2#1.1#1.1#", [10]="1.1#3.7#1.6#", [11]="5.1#1.1#1.1#2.4#", [12]="1#2.1#3.2#2.1#1.1#",
    [13]="7.2#2.2#45.1#1.1#2.1#", [14]="6.1#51.5#1.2#1.1#1.1#", [15]="1#2.1#8.3#41.1#1.1#1.1#1.3#1.2#1.1#1.4#3.3#",
    [16]="5.1#3.1#2.1#5.1#1.1#1.1#33.11#1.6#2.2#1.2#1.1#", [17]="1#1.1#4.1#2.2#2.2#8.1#1.1#31.4#1.6#1.3#2.2#3.3#",
    [18]="3.1#7.1#2.1#2.3#1.1#1.4#1.1#1.1#29.1#1.2#1.5#1.3#1.1#",
    [19]="2.1#2.1#2.1#2.3#1.4#1.1#1.1#1.1#1.1#2.1#1.1#4.1#2.1#2.1#2.1#2.1#4.2#1.1#1.4#1.11#1.1#",
    [20]="9.2#1.8#1.1#1.1#1.1#1.1#1.1#2.1#1.1#4.1#3.2#2.2#1.14#1.3#7.1#1.1#1.1#2.4#1.11#",
    [21]="1#1.1#1.1#1.3#1.15#1.2#1.1#1.1#1.1#1.14#1.3#7.2#2.1#1.2#1.9#",
    [22]="3.2#2.1#1.3#1.4#1.26#1.1#1.3#1.1#16.1#1.1#1.10#",
    [23]="1.1#3.1#1.1#1.6#1.1#2.1#1.1#3.1#14.1#1.1#1.1#3.1#1.1#16.3#1.2#1.3#1.1#1.8#1.1#1.3#",
    [24]="1.1#1.2#1.1#1.3#1.3#2.1#2.2#1.1#2.1#1.1#13.1#1.3#5.2#1.3#1.8#1.1#1.3#",
    [25]="1.3#1.10#2.2#1.3#1.1#1.2#2.1#6.5#2.5#9.13#1.6#",
    [26]="2#1.25#1.3#2.1#3.1#2.1#1.7#21.5#1.4#", [27]="50#27.3#1.3#",
    [28]="1.12#1.3#1.1#3.1#1.1#1.1#1.2#1.1#1.1#1.3#1.8#30.4#",
    [29]="1#1.1#1.1#1.1#2.8#1.1#1.1#1.2#1.1#2.3#1.2#1.9#", [30]="33#1.11#",
    [31]="22#1.3#1.1#1.7#1.3#", [32]="30#1.8#"
  },
  {
    [5]="27.1#1.1#1.1#", [6]="24.1#1.1#1.1#2.1#1.2#", [7]="21.1#1.1#1.1#2.1#1.2#", [8]="16.1#1.1#2.1#3.1#2.2#",
    [9]="13.2#2.1#1.2#1.1#1.3#", [10]="14.2#1.3#1.1#1.1#", [11]="5.1#3.5#2.1#2.5#", [12]="1#1.1#3.1#2.1#3.5#",
    [13]="1.1#4.1#1.1#3.1#3.1#2.2#", [14]="10.2#1.3#1.2#35.2#1.1#1.1#1.1#",
    [15]="3.1#2.1#1.1#1.1#1.1#1.2#1.3#35.3#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.",
    [16]="1#3.1#4.1#2.1#2.1#4.2#32.12#1.2#1.1#1.2#1.1#",
    [17]="2.1#4.1#3.2#1.3#1.2#3.1#1.1#27.1#1.17#2.1#2.1#1.4#",
    [18]="5.1#3.1#10.1#1.1#1.1#1.1#26.8#3.3#1.2#1.1#1.3#",
    [19]="1.1#3.1#3.1#11.1#3.1#4.2#1.1#20.15#1.1#1.1#1.1#3.1#",
    [20]="2.2#3.1#1.2#1.3#3.1#1.1#1.1#1.1#2.1#1.1#2.1#3.1#17.2#1.1#1.1#1.3#1.5#3.1#1.1#3.1#1.1#",
    [21]="1#1.1#2.2#1.1#8.2#1.1#1.2#2.1#3.2#1.1#5.1#18.1#1.1#1.1#1.1#1.1#1.11#3.1#",
    [22]="3#1.2#1.2#1.2#1.8#1.1#1.2#1.2#1.1#4.1#2.1#19.1#3.1#1.1#1.2#1.3#1.9#",
    [23]="1#1.1#1.1#1.2#1.2#1.3#1.1#1.7#1.2#1.2#1.1#1.2#6.3#3.2#1.1#1.1#2.1#10.5#2.2#1.4#1.2#",
    [24]="1#1.4#1.3#1.3#1.5#1.11#1.2#1.4#1.5#1.16#1.4#1.3#1.2#10.6#1.9#",
    [25]="1.4#1.2#1.1#1.2#1.2#1.1#1.2#1.1#4.1#1.5#1.16#1.4#1.3#1.1#5.5#1.1#1.8#",
    [26]="2#1.1#1.4#1.2#1.5#1.1#1.2#1.1#1.1#1.2#1.1#1.3#1.4#1.7#1.2#1.1#1.6#9.12#",
    [27]="26#1.1#2.1#1.1#1.1#1.1#1.3#1.7#1.2#1.1#1.6#14.7#",
    [28]="6#1.1#1.1#1.5#1.19#1.4#1.2#2.10#4.1#1.1#1.6#20.4#",
    [29]="6#1.1#1.1#1.15#1.7#1.3#2.7#1.3#1.4#1.1#20.4#",
    [30]="10#1.2#1.6#1.6#1.27#29.", [31]="25#1.1#1.1#1.1#3.2#1.5#1.4#1.11#30.",
    [32]="4.18#1.5#1.6#1.4#1.11#32.", [33]="21.22#41.", [34]="31.7#46."
  },
  {
    [5]="27.1#1.1#1.1#", [6]="24.1#1.1#1.1#2.1#1.2#", [7]="21.1#1.1#1.1#2.1#1.2#", [8]="16.1#1.1#2.1#3.1#2.2#",
    [9]="14.1#2.1#1.2#1.1#1.3#", [10]="14.2#3.3#1.1#1.1#1.1#", [11]="5.1#3.5#2.1#2.1#1.3#",
    [12]="1#1.1#3.1#2.1#6.5#", [13]="1.1#2.1#1.1#1.2#2.1#5.2#", [14]="10.2#1.2#2.2#35.2#1.1#1.1#1.1#",
    [15]="3.1#2.1#1.1#1.1#1.1#1.2#1.3#35.3#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.",
    [16]="1#3.1#4.1#5.2#2.1#32.12#1.2#1.1#1.2#6.1#",
    [17]="2.1#4.1#3.2#1.2#2.2#3.1#1.1#27.1#1.17#2.1#2.1#1.4#",
    [18]="5.1#3.1#12.1#1.1#1.1#26.8#3.3#1.2#1.1#1.3#",
    [19]="1.1#3.1#3.1#13.1#3.1#4.2#1.1#20.8#1.6#1.1#1.1#1.1#3.1#",
    [20]="3.1#3.1#1.2#1.3#3.3#1.1#2.1#1.1#2.1#3.1#17.2#1.1#1.1#1.3#1.5#3.1#1.1#3.1#2.2#",
    [21]="1#1.1#2.2#1.4#5.2#1.1#1.2#2.1#3.2#1.1#5.1#18.1#1.1#1.1#1.1#1.1#1.11#5.",
    [22]="3#1.2#1.2#1.2#1.8#1.1#1.2#1.2#1.1#4.1#2.1#19.1#3.1#1.1#1.2#1.3#1.9#",
    [23]="1#1.1#1.1#1.2#1.2#1.3#1.1#1.9#1.2#1.2#1.1#1.2#5.2#1.1#3.2#1.1#1.1#2.1#10.5#2.2#1.7#",
    [24]="1#1.4#1.3#1.9#1.6#1.5#1.1#1.2#1.4#1.5#1.9#1.6#1.4#1.3#1.2#10.4#1.1#1.9#",
    [25]="1.4#1.2#1.1#1.2#1.2#1.1#1.2#1.1#4.1#1.5#1.9#1.6#1.4#1.3#1.1#5.5#1.1#1.8#",
    [26]="2#1.1#1.4#1.2#1.7#1.2#1.1#1.1#1.2#1.1#1.3#1.4#1.10#1.1#1.6#9.12#",
    [27]="26#1.2#1.1#1.1#1.1#1.1#1.3#1.10#1.1#1.6#14.7#",
    [28]="6#1.1#1.1#1.5#1.19#1.4#1.2#2.1#1.10#1.1#1.6#20.4#",
    [29]="6#1.1#1.3#1.3#1.11#1.7#1.3#2.10#1.4#1.1#20.4#",
    [30]="15#1.2#1.4#1.4#1.28#29.", [31]="25#1.1#1.1#1.1#3.2#1.5#1.4#1.11#30.",
    [32]="4.18#1.5#1.6#1.4#1.11#32.", [33]="21.22#41.", [34]="31.7#46."
  }
}


BOOT.NOKIA_FRAMES[11] = {
  [5]="34.1#2.1#", [6]="31.1#1.1#2.1#2.1#", [7]="25.1#3.1#2.1#2.1#2.", [8]="21.1#1.1#2.1#2.1#2.2#",
  [9]="18.1#6.1#2.1#2.1#1.1#", [10]="17.1#4.2#1.1#3.3#2.", [11]="9.1#2.2#1.2#1.3#1.1#2.1#1.5#",
  [12]="11.2#4.1#2.1#1.1#1.4#", [13]="1.1#5.2#2.1#2.1#1.1#1.1#2.1#2.",
  [14]="6.1#3.1#3.1#2.1#2.1#2.1#23.12#1.2#1.1#1.1#1.1#1.4#",
  [15]="5.1#3.1#1.1#8.1#2.2#1.1#21.17#1.6#2.1#2.1#3.",
  [16]="1#5.1#4.1#1.6#1.1#2.1#2.1#21.18#1.1#1.1#1.1#2.1#2.2#",
  [17]="2.2#5.1#12.1#2.1#2.1#24.1#1.15#3.1#",
  [18]="8.1#2.1#4.1#3.1#1.1#2.1#4.1#2.1#17.10#1.3#3.1#",
  [19]="1.1#1.1#1.1#1.1#1.1#2.1#1.1#11.1#1.1#3.1#1.1#2.1#1.1#17.11#1.1#4.1#8.2#1.2#",
  [20]="1#3.1#2.1#1.1#3.1#2.1#1.1#1.1#1.1#2.1#4.1#1.1#2.1#1.1#1.1#18.1#1.1#1.5#1.1#2.1#1.1#1.3#6.2#",
  [21]="2.2#1.3#1.1#5.5#1.1#2.2#1.1#1.1#2.1#1.1#1.1#1.1#1.1#1.1#13.1#4.1#2.5#1.1#1.6#1.3#",
  [22]="2#1.2#1.1#1.9#1.1#1.1#1.1#2.1#1.1#1.1#1.1#1.1#2.7#1.1#9.6#1.2#1.3#1.1#1.11#1.2#",
  [23]="29#1.1#1.1#2.2#19.1#1.1#1.3#1.4#1.13#",
  [24]="15#1.9#1.4#1.2#1.3#1.1#1.1#1.1#24.2#1.14#",
  [25]="1.19#1.2#1.1#1.1#1.7#1.1#1.1#1.1#2.2#1.1#1.1#1.2#12.15#",
  [26]="25#3.1#1.1#1.14#1.1#4.3#3.1#2.1#2.1#7.11#",
  [27]="5#1.2#1.13#1.6#1.1#2.1#1.22#1.3#1.1#14.5#",
  [28]="32#1.1#1.1#2.1#1.1#2.16#1.4#16.2#",
  [29]="37#3.1#1.1#1.6#1.12#1.4#",
  [30]="6.20#1.1#1.1#1.1#1.8#1.2#2.1#1.1#1.1#1.2#2.4#1.4#",
  [31]="11.21#1.1#1.1#1.26#", [32]="24.33#", [33]="30.25#"
}
BOOT.NOKIA_FRAMES[12] = {
  [5]="34.1#2.1#", [6]="31.1#1.1#2.1#2.1#", [7]="25.1#1.1#1.1#2.1#2.1#2.", [8]="21.1#1.1#2.1#2.1#2.2#",
  [9]="18.2#5.1#2.1#2.1#1.1#", [10]="18.1#3.2#1.1#3.1#1.1#2.", [11]="9.1#3.1#1.2#1.1#1.3#2.1#1.5#",
  [12]="11.1#5.2#5.1#1.4#", [13]="1.1#5.2#2.2#2.1#1.1#1.1#2.1#2.",
  [14]="6.1#3.1#3.1#2.1#2.1#2.1#23.12#1.2#1.1#1.1#1.1#1.1#2.1#",
  [15]="5.1#3.1#1.1#8.1#2.2#1.1#21.17#1.3#1.2#1.2#1.1#2.1#3.",
  [16]="1#5.1#4.1#1.8#1.1#2.1#2.1#21.1#1.16#1.1#1.1#1.1#2.1#1.3#2.",
  [17]="2.2#5.1#1.1#10.1#2.1#2.1#24.1#1.15#3.1#",
  [18]="8.1#2.1#4.1#3.1#1.1#2.1#4.1#2.1#17.2#1.7#1.4#3.1#",
  [19]="1.1#1.1#1.1#1.1#1.1#2.1#1.1#11.1#1.1#3.1#1.1#2.1#1.1#17.12#1.1#4.1#8.2#1.2#",
  [20]="1#3.1#2.1#1.1#3.1#2.1#1.1#1.1#1.1#2.1#4.1#1.1#2.1#1.1#2.1#17.1#1.1#1.5#1.1#2.1#1.1#1.1#1.1#6.1#3.",
  [21]="2.2#1.3#1.1#5.5#1.1#2.2#1.1#1.1#2.1#1.1#1.1#1.1#1.1#1.1#13.1#4.1#2.5#1.1#1.1#1.1#1.1#1.6#2.",
  [22]="2#1.2#1.1#1.9#1.1#1.1#1.1#2.1#1.1#1.1#1.1#1.1#2.7#1.1#9.6#1.2#1.3#1.1#1.14#",
  [23]="31#1.2#2.2#19.3#1.4#1.13#", [24]="15#1.5#1.3#1.4#1.2#1.3#1.1#1.1#1.1#24.2#1.14#",
  [25]="1.19#1.2#1.1#1.1#1.7#1.1#1.1#1.1#2.2#1.1#1.1#1.2#12.15#",
  [26]="25#1.1#1.1#1.1#1.14#1.4#1.4#1.1#1.1#1.1#1.1#2.3#6.12#",
  [27]="5#1.2#1.13#1.6#1.1#2.1#1.1#1.14#1.5#1.3#1.1#14.5#",
  [28]="32#1.1#1.1#2.1#1.1#2.16#1.4#16.2#", [29]="41#1.1#1.6#1.12#1.4#",
  [30]="6.20#1.1#1.1#1.1#1.8#1.2#2.1#1.1#1.1#1.1#1.1#2.4#1.4#",
  [31]="11.21#1.1#1.1#1.26#", [32]="24.33#", [33]="30.25#"
}
BOOT.NOKIA_FRAMES[13] = {
  [6]="37.1#2.1#", [7]="35.1#2.1#2.1#", [8]="29.1#1.1#1.1#2.1#4.1#",
  [9]="25.1#1.1#2.1#1.1#1.1#2.1#1.3#", [10]="26.1#2.1#1.1#2.2#1.3#", [11]="15.1#1.1#6.1#2.1#2.2#1.1#1.2#",
  [12]="11.1#6.1#1.1#1.1#2.1#2.2#1.3#", [13]="21.1#4.5#", [14]="10.1#8.1#2.1#1.1#3.2#1.1#1.1#",
  [15]="3.1#1.1#2.1#2.1#6.1#3.1#1.1#27.6#1.1#1.3#1.",
  [16]="2.1#23.1#13.14#1.2#1.1#1.1#1.1#1.1#1.1#5.1#",
  [17]="4.1#4.1#1.1#9.1#4.1#1.1#10.22#1.6#4.1#1.1#1.1#",
  [18]="1.1#4.1#5.1#10.1#16.1#3.1#2.16#19.1#", [19]="7.1#4.1#18.1#1.1#7.1#2.15#18.1#",
  [20]="4.1#1.1#1.1#1.1#2.1#3.1#6.1#1.1#3.1#3.1#6.1#15.1#1.1#1.1#1.1#17.1#",
  [21]="1.1#6.1#2.2#16.1#3.1#2.1#6.10#3.1#17.1#", [22]="1#1.1#2.1#1.1#2.4#14.1#1.1#2.1#2.1#1.1#12.3#6.1#1.1#2.1#2.1#1.1#4.1#",
  [23]="1.1#1.2#1.6#1.4#2.2#3.1#1.1#2.1#1.1#3.1#3.1#10.22#1.4#2.5#",
  [24]="2.1#1.15#1.10#1.1#1.1#1.1#1.1#10.22#1.1#1.4#2.5#",
  [25]="6#1.29#1.1#1.1#14.1#5.1#2.2#1.16#", [26]="1#1.30#1.1#1.1#1.1#7.1#4.1#3.1#7.20#",
  [27]="27#1.1#1.13#1.22.17#", [28]="24#1.3#1.2#1.1#2.1#1.9#2.1#4.1#1.1#1.1#8.1#9.8#",
  [29]="27#1.2#1.2#1.1#2.2#1.11#2.1#6.1#", [30]="36#2.1#2.2#1.25#",
  [31]="9.11#1.4#1.2#1.1#1.5#1.2#2.1#2.4#1.10#1.1#1.1#",
  [32]="13.18#1.2#1.10#1.6#1.5#2.1#1.1#1.1#1.1#1.1#",
  [33]="17.7#2.43#", [34]="29.13#1.18#", [35]="34.19#1.5#"
}
BOOT.NOKIA_FRAMES[14] = {
  [6]="37.1#2.1#", [7]="34.2#2.2#1.1#", [8]="29.1#1.1#1.1#2.1#4.1#", [9]="25.1#1.1#2.1#1.1#1.1#2.1#1.3#",
  [10]="22.2#1.2#1.2#1.1#2.5#", [11]="14.4#6.1#2.1#2.2#1.1#2.", [12]="10.2#6.1#1.1#1.1#2.1#2.2#1.3#",
  [13]="8.1#3.1#3.1#1.1#1.1#5.5#", [14]="10.1#2.4#2.1#2.1#1.1#3.1#1.1#",
  [15]="3.1#1.1#2.1#1.4#4.1#3.1#1.1#2.1#1.1#15.1#1.1#1.8#1.1#1.1#1.1#8.1#1.1#",
  [16]="2.1#4.1#3.2#4.3#1.1#2.1#1.1#13.14#1.2#1.1#1.1#1.1#1.1#5.1#",
  [17]="4.1#4.1#3.3#9.1#4.1#1.1#10.20#1.1#1.6#4.1#1.1#1.1#",
  [18]="1.1#4.1#3.1#1.2#3.1#5.1#3.1#5.1#1.1#10.20#1.1#1.6#1.1#4.1#1.1#1.1#",
  [19]="1#1.1#4.1#4.1#2.1#2.1#3.1#5.1#2.1#11.1#2.16#2.1#10.1#2.1#2.1#",
  [20]="4.1#1.1#1.3#2.2#2.2#5.1#1.1#3.1#3.1#7.3#1.12#1.1#1.1#1.1#15.2#1.",
  [21]="1.1#3.1#1.3#1.3#5.1#1.1#1.1#4.1#3.1#2.1#6.10#3.1#17.1#4.1#",
  [22]="1#1.1#2.1#1.1#2.4#1.1#6.1#5.1#1.1#2.1#2.1#1.1#2.1#9.3#1.1#4.1#1.1#2.1#2.1#1.1#4.1#3.2#1.2#",
  [23]="1.1#1.2#1.6#1.4#2.2#3.1#1.1#2.1#1.1#3.1#3.1#13.21#1.1#1.4#1.6#",
  [24]="1.2#1.15#1.10#1.1#1.1#1.3#1.9#21.1#1.4#1.6#",
  [25]="6#1.29#1.1#1.1#1.1#1.3#3.1#4.1#5.1#2.2#1.16#",
  [26]="1#1.18#1.1#1.9#1.1#1.1#1.1#2.2#4.1#3.1#7.20#",
  [27]="25#1.1#1.1#1.13#1.13.1#1.3#1.2#17.9#",
  [28]="24#1.3#1.2#1.1#2.1#1.4#1.4#1.1#6.1#1.1#1.1#8.1#8.9#",
  [29]="37#1.1#1.2#1.12#1.6#1.1#", [30]="37#1.1#1.2#1.11#13.21#",
  [31]="9.11#1.4#1.2#1.1#1.5#1.2#1.2#2.1#1.4#1.10#1.1#1.1#",
  [32]="13.18#1.2#1.5#1.4#1.6#2.2#2.2#1.1#1.1#1.1#1.1#",
  [33]="26.24#1.3#1.14#", [34]="29.13#1.18#", [35]="34.19#1.5#"
}
BOOT.NOKIA_FRAMES[15] = {
  [7]="38.1#1.1#1.1#2.1#", [8]="34.1#2.1#2.1#2.4#", [9]="28.1#2.1#1.1#2.1#2.4#",
  [10]="29.1#2.1#1.1#3.3#", [11]="15.1#9.1#1.1#1.1#1.1#2.2#3.3#", [12]="13.1#3.1#2.2#1.1#4.1#2.1#1.2#2.1#",
  [13]="15.1#8.1#2.2#3.3#", [14]="10.1#3.1#4.1#7.1#2.1#1.1#1.1#24.2#1.1#",
  [15]="6.1#6.1#7.1#2.1#2.1#28.1#2.2#2.1#11.1#",
  [16]="25.1#2.1#15.1#3.2#2.2#1.1#11.1#",
  [17]="6.1#1.1#1.1#3.1#2.1#1.1#1.1#1.1#2.1#2.2#6.1#4.19#3.1#2.1#11.1#1.1#1.1#",
  [18]="1#3.1#7.1#20.1#3.23#3.1#2.1#14.",
  [19]="1#7.1#1.1#5.1#13.1#3.23#3.1#",
  [20]="2.1#1.1#1.1#2.1#1.1#1.1#5.1#2.1#2.1#2.1#8.4#1.16#1.1#4.1#14.1#",
  [21]="1#7.1#1.1#1.1#2.1#8.1#5.1#1.1#1.1#1.1#1.1#2.1#15.1#10.1#2.1#2.1#1.1#",
  [22]="2.1#3.1#1.1#1.1#1.3#2.1#3.1#1.1#6.1#1.1#2.1#1.1#2.1#12.1#8.1#6.1#1.1#1.1#2.1#",
  [23]="1#2.2#1.1#1.12#4.1#1.1#1.1#2.1#2.1#2.1#1.1#3.1#3.1#3.1#2.1#1.1#1.1#3.1#2.1#2.1#1.1#1.2#2.2#",
  [24]="1#1.2#1.17#1.1#3.1#2.2#2.1#1.1#3.1#1.6#1.4#2.26#",
  [25]="1#1.29#2.2#3.1#4.10#1.5#24#",
  [26]="4.1#1.22#2.4#2.1#1.1#1.1#1.1#1.3#1.4#1.16#1.4#1.1#1.1#1.8#",
  [27]="2#1.1#1.4#1.2#1.1#2.1#1.1#1.1#1.1#1.3#1.7#2.1#1.6#1.1#1.1#1.15#12.1#",
  [28]="26#1.2#1.1#1.15#1.1#2.11#2.1#14.4#",
  [29]="23#1.1#1.15#1.7#1.3#2.1#1.8#1.3#1.4#1.1#20.4#",
  [30]="34#4.1#1.2#1.15#1.7#1.1#20.", [31]="12.13#1.2#1.1#1.2#1.11#1.2#1.2#1.5#1.11#30.",
  [32]="16.5#1.5#1.6#1.4#1.11#32.", [33]="21.22#41.", [34]="31.7#46."
}
BOOT.NOKIA_FRAMES[16] = {
  [6]="43.1#1.2#", [7]="37.1#1.1#1.1#1.2#2.1#", [8]="32.1#2.1#1.1#1.1#1.2#2.2#",
  [9]="30.1#3.1#2.1#3.1#1.2#2.4#", [10]="25.1#3.1#1.2#2.1#1.2#2.1#1.4#",
  [11]="19.1#2.1#5.1#2.1#2.1#1.2#1.1#1.3#", [12]="15.1#5.1#2.1#1.1#3.1#2.1#1.2#1.2#",
  [13]="10.1#16.2#1.7#", [14]="13.2#1.1#1.1#3.1#2.1#1.2#1.1#2.1#2.1#",
  [15]="8.3#1.1#3.1#5.1#1.1#1.1#8.1#1.1#1.1#2.1#4.1#1.2#1.1#1.2#2.1#",
  [16]="6.1#2.1#5.2#4.1#1.1#6.1#1.1#1.1#1.1#1.1#2.1#1.2#1.1#1.5#1.3#1.1#1.4#1.2#1.1#",
  [17]="1.1#2.1#5.2#4.1#1.1#6.1#1.1#1.1#1.1#2.1#2.2#1.2#1.15#2.2#5.1#2.1#1.1#1.2#2.2#",
  [18]="3.1#2.1#1.1#6.1#4.1#1.1#11.2#1.1#2.1#1.19#3.1#4.1#1.1#2.1#1.1#1.1#3.1#1.",
  [19]="1#1.1#3.1#1.1#3.2#2.1#3.1#1.1#6.1#4.1#1.1#3.1#1.1#1.15#1.2#15.1#2.1#4.3#1.",
  [20]="5.1#3.3#1.5#4.1#2.1#4.1#3.1#1.1#1.13#8.1#5.1#10.1#4.1#",
  [21]="1#2.1#2.3#1.1#2.2#10.1#4.1#5.1#3.1#1.1#1.13#8.1#11.1#2.1#4.1#",
  [22]="2.1#2.1#1.1#1.4#1.1#1.1#3.1#3.1#1.1#3.1#2.1#1.3#7.1#1.1#8.1#2.1#2.1#1.1#3.1#2.2#1.1#1.1#2.3#1.",
  [23]="1.1#1.1#1.1#1.7#1.1#2.1#2.1#1.1#2.1#1.1#1.1#3.1#1.1#3.1#2.1#1.2#1.1#1.1#1.1#1.30#",
  [24]="2.1#1.1#1.8#1.5#1.1#2.1#2.1#2.1#1.1#1.3#1.5#2.1#1.2#1.31#",
  [25]="1.1#1.1#1.18#1.5#1.9#1.22#1.21#", [26]="1.2#1.1#1.50#3.11#1.4#1.2#2.2#",
  [27]="24#1.5#2.2#1.1#1.4#1.15#3.11#1.1#1.4#2.1#10.1#",
  [28]="24#1.1#1.5#1.2#1.3#1.4#1.1#1.4#1.1#1.1#1.1#1.1#1.1#1.4#1.6#10.1#8.1#",
  [29]="42#1.11#1.1#1.6#24.", [30]="12.9#1.2#1.2#1.3#2.1#1.1#1.3#1.1#1.1#1.1#1.3#1.1#1.1#1.12#28.",
  [31]="16.10#1.3#1.2#2.1#1.1#1.1#1.1#1.1#1.11#1.1#1.1#1.2#1.2#1.3#1.1#34.",
  [32]="24.14#2.1#1.11#1.1#1.1#2.1#1.3#2.9#38.", [33]="34.11#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#33.",
  [34]="38.29#17."
}
BOOT.NOKIA_FRAMES[17] = {
  [6]="43.1#2.1#", [7]="39.1#1.1#2.1#2.2#", [8]="32.1#2.1#1.1#1.1#2.1#2.1#1.1#",
  [9]="30.1#3.1#2.1#3.1#1.2#1.2#", [10]="31.1#1.1#1.1#2.1#1.2#1.1#1.3#",
  [11]="22.1#5.1#2.1#2.1#1.2#1.1#1.3#", [12]="21.1#2.1#1.1#3.1#2.1#1.2#1.2#",
  [13]="20.1#7.2#1.6#", [14]="22.1#2.1#1.1#3.1#2.1#1.2#1.1#2.1#2.1#",
  [15]="8.1#1.1#1.1#1.1#5.1#2.1#1.1#8.1#1.1#1.1#15.1#4.1#2.1#6.1#",
  [16]="31.1#1.1#1.1#1.1#1.1#1.1#1.1#1.2#15.1#4.1#2.1#6.1#",
  [17]="1.1#2.1#6.1#4.1#1.1#6.1#1.1#1.1#1.1#2.1#2.2#1.2#1.15#2.2#1.1#18.1#2.2#",
  [18]="3.1#2.1#1.1#6.1#4.1#1.1#11.2#1.1#2.1#1.15#1.3#3.1#15.1#2.1#1.1#1.1#3.1#1.",
  [19]="1#1.1#3.1#1.1#3.2#2.1#3.1#1.1#6.1#4.1#1.1#3.1#1.1#1.13#1.1#1.2#15.1#2.1#6.1#2.1#",
  [20]="5.1#4.2#1.3#2.1#4.1#2.1#4.1#3.1#1.1#1.13#8.1#5.1#10.1#5.1#5.1#",
  [21]="1#2.1#3.2#1.1#2.2#10.1#4.1#5.1#3.1#1.1#1.13#8.1#11.1#2.1#4.1#",
  [22]="2.1#2.1#1.1#1.4#1.1#1.1#3.1#3.1#1.1#3.1#2.1#1.3#7.1#1.1#8.1#2.1#2.1#1.1#3.1#2.2#1.1#1.1#2.1#1.1#1.",
  [23]="1.1#1.1#1.1#1.2#1.4#1.1#2.1#2.1#1.1#2.1#1.1#1.1#3.1#1.1#3.1#2.1#1.2#1.1#1.1#1.1#1.29#1.",
  [24]="2.1#3.8#1.5#1.1#2.1#2.1#2.1#1.1#1.3#1.5#2.1#1.2#1.20#1.10#",
  [25]="1.1#1.1#1.18#1.5#1.9#1.22#1.21#", [26]="1.2#1.1#1.50#3.11#1.4#1.2#2.2#",
  [27]="21#1.2#1.5#2.2#1.1#1.4#1.15#3.11#1.1#1.4#2.1#10.1#",
  [28]="8#1.15#1.1#1.5#1.2#1.3#1.4#1.1#1.4#1.1#1.1#1.1#1.1#1.1#1.4#1.6#10.1#8.1#",
  [29]="42#1.11#1.1#1.6#24.", [30]="12.9#1.2#1.2#1.3#2.1#1.1#1.3#1.1#1.1#1.1#1.3#1.1#1.1#1.12#28.",
  [31]="16.10#1.3#1.2#2.1#1.1#1.1#1.1#1.1#1.7#1.3#1.1#1.1#1.2#1.2#1.3#1.1#34.",
  [32]="24.14#2.1#1.11#1.1#1.1#2.1#1.3#2.9#38.", [33]="34.11#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#33.",
  [34]="38.29#17."
}
BOOT.NOKIA_FRAMES[18] = {
  [6]="42.1#3.2#", [7]="40.1#3.2#1.1#", [8]="35.1#1.1#1.1#1.1#4.3#",
  [9]="32.1#3.1#1.1#1.1#3.3#", [10]="30.1#1.1#1.1#1.1#3.3#", [11]="22.1#1.1#5.1#4.1#1.1#1.4#",
  [12]="20.1#1.1#1.1#1.1#3.1#2.1#1.1#1.1#1.4#", [13]="22.1#3.1#2.5#", [14]="20.1#3.1#2.1#1.1#3.3#",
  [15]="14.1#7.1#1.1#6.1#1.1#1.1#12.3#5.1#1.1#", [16]="16.1#11.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#",
  [17]="7.1#15.1#1.1#6.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.",
  [18]="1.1#1.1#16.1#1.1#6.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#",
  [19]="3.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.",
  [20]="1#1.1#3.1#1.1#3.1#1.1#3.1#1.1#3.1#1.1#3.1#1.1#3.1#1.1#3.1#1.1#3.1#1.1#3.1#1.1#3.1#1.1#3.1#1.1#3.1#1.1#3.1#1.1#3.1#1.1#3.1#1.1#3.1#1.",
  [21]="1#3.1#1.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.",
  [22]="1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.",
  [23]="54.5#1.3#1.1#1.5#1.5#2.1#", [24]="6.1#1.1#1.1#1.2#1.4#2.14.1#7.1#2.9#1.4#1.6#1.15#",
  [25]="9.9#1.3#1.5#1.1#1.1#2.1#1.46#", [26]="1.1#2.1#1.5#1.7#2.2#1.1#1.13#1.9#6.2#1.16#3.7#",
  [27]="26#1.1#1.1#1.1#1.17#24.2#7.1#", [28]="27#1.1#1.1#1.1#1.2#1.1#2.10#1.20.3#7.1#",
  [29]="35#1.1#1.1#1.3.5#1.7#1.3#1.1#2.1#1.1#1.1#1.1#", [30]="8.34#1.2#9.24#",
  [31]="14.15#1.1#1.1#1.2#1.10#7.1#1.1#1.1#5.1#1.2#1.4#1.2#",
  [32]="20.13#1.3#5.3#1.6#1.8.2#1.2#1.7#"
}
BOOT.NOKIA_FRAMES[19] = {
  [6]="42.1#3.2#", [7]="40.1#3.2#1.1#", [8]="35.1#1.1#1.1#1.1#4.3#",
  [9]="32.1#3.1#1.1#1.1#3.3#", [10]="30.1#1.1#1.1#1.1#3.3#", [11]="22.1#1.1#5.1#4.1#1.1#1.4#",
  [12]="20.1#1.1#1.1#1.1#3.1#2.1#1.1#1.1#1.4#", [13]="22.1#3.1#2.5#", [14]="20.1#3.1#2.1#1.1#3.3#",
  [15]="14.1#7.1#1.1#6.1#1.1#1.1#12.3#5.1#1.1#", [16]="16.1#11.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#",
  [17]="7.1#15.1#1.1#6.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.",
  [18]="1.1#1.1#16.1#1.1#6.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#",
  [19]="3.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.",
  [20]="1#1.1#3.1#1.1#3.1#1.1#3.1#1.1#3.1#1.1#3.1#1.1#3.1#1.1#3.1#1.1#3.1#1.1#3.1#1.1#3.1#1.1#3.1#1.1#3.1#1.1#3.1#1.1#3.1#1.1#3.1#1.1#3.1#1.",
  [21]="1#3.1#1.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.",
  [22]="1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.",
  [23]="54.5#1.3#1.1#1.5#1.5#2.1#", [24]="6.1#1.1#1.1#1.2#1.4#2.14.1#7.1#2.9#1.4#1.6#1.15#",
  [25]="9.9#1.3#1.5#1.1#1.1#2.1#1.46#", [26]="1.1#2.1#1.5#1.7#2.2#1.1#1.13#1.9#6.2#1.16#3.7#",
  [27]="26#1.1#1.1#1.1#1.17#24.2#7.1#", [28]="27#1.1#1.1#1.1#1.2#1.1#2.10#1.20.3#7.1#",
  [29]="35#1.1#1.1#1.3.5#1.7#1.3#1.1#2.1#1.1#1.1#1.1#", [30]="8.34#1.2#9.24#",
  [31]="14.15#1.1#1.1#1.2#1.10#7.1#1.1#1.1#5.1#1.2#1.4#1.2#",
    [32]="20.13#1.3#5.3#1.6#1.8.2#1.2#1.7#"
}
BOOT.NOKIA_FRAMES[20] = {
  [5]="48.1#", [6]="43.5#1.1#", [7]="39.1#1.2#1.1#3.2#", [8]="36.1#1.1#2.1#1.2#1.3#",
  [9]="33.1#1.1#1.1#2.1#2.1#1.2#1.1#", [10]="25.1#1.1#1.1#1.1#2.1#3.1#1.1#1.2#",
  [11]="23.1#6.1#2.1#3.1#1.2#1.3#", [12]="21.1#3.1#1.1#1.1#2.2#2.1#1.4#",
  [13]="14.1#5.1#1.2#3.1#1.1#2.4#", [14]="12.2#2.1#1.1#6.1#4.1#1.1#1.1#1.1#1.4#1.3#5.1#1.1#1.1#2.1#",
  [15]="15.1#3.1#1.1#1.1#4.1#1.1#1.1#1.4#1.5#5.1#19.1#1.1#1.1#1.1#",
  [16]="12.2#3.2#1.1#1.1#4.1#1.1#1.1#1.4#1.5#5.1#19.1#1.1#1.1#1.1#",
  [17]="7.2#1.2#4.1#8.1#9.1#1.3#1.2#2.1#15.1#10.2#1.6#",
  [18]="12.1#2.1#3.1#1.1#1.1#1.1#3.1#8.1#2.1#1.6#5.1#11.1#3.1#3.1#5.1#3.1#1.",
  [19]="7.1#1.2#2.2#2.1#2.1#1.1#1.1#3.1#8.1#2.1#1.6#5.1#11.1#1.1#1.1#3.1#5.1#3.1#1.",
  [20]="1.1#1.1#1.1#2.1#2.1#1.1#1.1#14.1#1.1#5.1#14.1#1.1#2.1#5.1#1.4#1.2#1.1#2.2#",
  [21]="1.1#4.1#1.1#1.1#3.1#3.1#1.1#1.1#1.1#1.1#1.1#5.1#2.1#10.1#1.1#2.1#1.4#1.1#1.4#1.1#1.2#",
  [22]="4.1#2.1#1.1#1.1#2.2#3.1#2.1#1.1#1.1#5.1#2.1#3.2#2.2#2.1#1.7#1.3#1.12#",
  [23]="2#1.2#2.1#1.1#1.7#1.2#4.1#1.1#4.1#5.1#2.1#20.1#1.20#",
  [24]="2.1#1.2#1.14#1.4#1.1#3.1#1.6#1.6#20.1#1.20#",
  [25]="1.1#1.2#1.19#1.1#1.24#1.2#1.2#1.1#2.3#1.12#",
  [26]="1.1#1.1#1.1#1.11#1.1#1.3#1.1#1.1#1.1#1.1#1.15#3.2#1.1#3.11#1.1#1.5#",
  [27]="35#1.1#1.4#1.15#3.11#1.1#1.4#2.1#10.1#", [28]="29#1.1#1.4#1.1#1.1#2.3#1.24#1.9#4.",
  [29]="49#2.1#1.1#2.1#1.6#1.13#1.2#5.", [30]="49#2.1#1.1#2.1#1.3#1.1#1.12#1.3#6.",
  [31]="13.15#1.2#1.2#1.2#1.6#1.2#1.7#2.9.2#1.5#11.", [32]="19.20#1.3#1.1#1.1#6.22#13."
}
BOOT.NOKIA_FRAMES[21] = {
  [6]="46.4#", [7]="40.1#2.1#5.2#", [8]="36.1#1.1#3.3#2.1#1.", [9]="33.1#1.1#3.3#2.1#1.2#",
  [10]="28.1#2.2#1.1#2.1#1.1#1.1#1.3#", [11]="23.1#1.1#6.1#4.1#1.1#1.3#",
  [12]="19.1#6.1#1.1#1.1#3.1#1.1#1.3#", [13]="18.1#6.1#1.1#1.1#2.2#1.3#",
  [14]="13.3#4.1#1.1#1.1#3.1#2.1#2.3#3.1#1.3#2.2#1.1#",
  [15]="12.1#3.1#1.1#1.3#2.1#4.1#1.1#3.1#1.1#1.3#2.1#1.1#7.1#1.1#1.1#1.1#",
  [16]="10.2#3.1#1.3#2.1#4.1#1.1#3.1#1.1#1.3#2.1#1.1#2.1#1.1#18.1#1.1#1.1#",
  [17]="8.1#3.2#7.1#1.1#2.1#4.1#4.1#1.4#1.1#5.1#9.1#5.1#2.1#2.2#2.2#",
  [18]="6.1#2.1#5.1#1.1#1.1#1.1#4.1#4.1#1.1#4.1#5.1#8.1#7.1#6.1#2.1#6.2#1.1#",
  [19]="1#1.1#3.3#2.1#3.3#1.1#1.1#4.1#4.1#1.1#4.1#5.1#12.1#12.1#2.1#1.1#2.1#3.1#5.2#",
  [20]="4.1#2.1#1.1#2.3#3.1#4.1#1.1#4.1#5.1#2.4#9.1#5.1#1.2#1.3#3.1#3.5#2.1#",
  [21]="1#1.1#2.1#2.1#2.2#2.3#3.1#11.1#4.1#2.1#2.2#1.3#2.3#2.2#2.2#3.1#1.1#1.1#1.2#1.5#1.1#",
  [22]="1.1#2.1#2.2#1.1#1.4#1.1#2.1#2.1#8.1#5.1#2.3#1.12#1.1#1.6#1.4#1.6#1.2#",
  [23]="1#2.1#2.2#1.1#1.6#2.2#1.1#2.1#1.1#1.2#2.1#3.1#2.1#1.33#1.7#",
  [24]="1.1#2.8#1.11#1.3#2.1#1.6#1.17#1.1#1.2#1.1#1.1#1.1#1.2#1.13#",
  [25]="1.1#1.1#1.1#2.2#1.10#1.2#1.5#1.3#1.1#1.17#1.2#1.4#1.1#2.1#1.2#1.5#1.6#",
  [26]="1#1.1#1.1#1.16#1.2#1.5#1.3#1.1#1.14#1.2#38.3#1.",
  [27]="34#1.2#2.38#3.1#", [28]="1.32#1.3#1.3#3.10#1.2#2.5#1.5#1.4#6.",
  [29]="54#2.1#1.1#2.1#1.3#1.1#1.4#10.", [30]="13.21#1.2#1.2#1.3#1.6#1.15#4.3#1.5#13.",
  [31]="19.21#1.2#2.2#1.3#1.6#1.24#15.", [32]="84."
}
BOOT.NOKIA_FRAMES[22] = {
  [8]="40.1#", [9]="36.1#1.1#3.1#1.4#1.1#", [10]="31.1#2.1#2.1#1.1#5.3#2.2#",
  [11]="24.1#6.1#5.1#1.1#1.1#1.4#", [12]="21.1#3.1#1.1#1.1#3.1#2.1#1.1#1.1#1.3#",
  [13]="30.2#2.7#", [14]="19.1#1.1#1.1#1.1#5.1#2.1#1.1#2.6#2.1#4.1#1.1#",
  [15]="17.1#2.1#5.1#1.1#1.1#2.1#1.9#11.1#1.1#1.1#1.1#",
  [16]="30.1#3.1#1.9#13.1#13.1#1.1#1.1#", [17]="13.1#2.1#5.1#1.1#7.1#6.6#2.1#13.1#13.1#1.1#1.1#",
  [18]="9.1#1.1#8.1#8.1#7.1#3.4#3.1#10.1#4.1#1.1#1.1#2.1#10.1#1.",
  [19]="1.1#1.1#1.1#14.1#12.1#7.5#15.1#5.2#1.1#2.1#2.1#6.1#",
  [20]="6.1#1.1#1.1#1.1#1.1#1.1#4.1#6.1#10.1#2.1#10.1#2.1#1.1#6.1#2.2#1.3#1.4#1.1#1.1#1.2#",
  [21]="1#1.1#1.1#4.1#2.3#2.1#1.1#2.1#1.1#4.1#4.1#3.1#13.1#4.1#1.13#1.3#1.4#1.1#1.2#",
  [22]="1.1#1.1#3.1#1.1#1.3#1.3#2.2#2.1#1.1#1.1#3.1#4.1#1.1#8.10#1.1#1.13#1.10#",
  [23]="1#3.1#1.1#1.1#1.3#1.3#2.2#1.1#3.1#1.1#1.1#1.1#1.1#4.39#",
  [24]="2.1#1.1#2.1#1.13#1.5#1.2#2.1#2.2#5.12#1.1#1.28#",
  [25]="1#1.1#2.1#1.22#2.2#1.4#1.16#4.1#3.1#1.7#1.10#",
  [26]="1.1#1.1#2.1#1.12#1.5#1.2#1.2#1.3#4.16#1.1#1.2#2.1#1.3#1.5#4.3#",
  [27]="32#2.1#2.38#9.", [28]="2#1.31#1.6#1.7#1.9#5.1#1.1#2.1#1.1#1.6#13.",
  [29]="56#1.1#1.11#14.", [30]="55#1.1#2.6#20.", [31]="13.20#2.1#1.2#1.1#2.1#1.1#1.13#26.",
  [32]="19.35#30."
}
BOOT.NOKIA_FRAMES[23] = {
  [9]="37.1#2.1#1.2#1.1#1.1#1.1#", [10]="34.1#3.1#1.2#2.3#1.2#",
  [11]="27.1#1.1#9.1#1.1#1.6#", [12]="22.1#1.1#1.1#4.1#1.1#1.1#1.1#3.1#1.4#",
  [13]="27.1#1.1#2.1#2.2#1.4#2.1#", [14]="18.1#5.1#2.1#1.1#3.1#1.1#1.4#2.2#1.1#9.1#1.1#1.1#1.1#1.1#",
  [15]="13.1#3.1#2.1#1.1#3.1#3.1#1.1#1.1#1.4#1.8#11.1#5.1#1.1#1.1#",
  [16]="25.1#2.1#3.1#1.1#1.8#11.1#5.1#11.1#",
  [17]="9.1#14.1#14.3#3.3#11.1#5.1#11.1#1.1#2.",
  [18]="7.1#3.1#1.1#7.1#1.1#3.1#2.1#3.1#2.1#2.2#1.5#3.3#8.1#13.1#1.1#3.1#6.",
  [19]="1.1#2.2#3.1#18.1#12.1#2.1#1.5#15.1#3.1#2.2#1.12#",
  [20]="3.1#5.1#3.2#3.1#3.1#3.1#10.1#4.1#3.1#3.1#7.1#3.1#1.2#2.2#1.1#1.3#1.1#1.1#1.1#6.",
  [21]="1#4.1#1.2#2.4#3.1#3.1#3.1#1.1#2.1#2.1#1.1#4.1#1.1#2.1#2.1#2.1#7.1#2.1#2.2#1.6#1.7#1.1#",
  [22]="2.1#1.1#2.1#8.1#2.1#1.1#1.1#2.1#1.1#2.1#1.1#3.1#1.1#2.1#3.6#3.1#1.10#1.12#",
  [23]="1#2.1#1.1#1.13#1.1#2.1#1.1#2.1#1.1#2.1#1.1#2.1#2.2#1.36#",
  [24]="2.1#3.24#1.1#9.1#6.12#1.2#1.22#", [25]="2.2#2.21#1.4#1.5#1.9#2.2#1.1#1.1#1.1#1.8#1.12#",
  [26]="1.1#6.1#1.11#1.3#1.2#4.1#1.2#3.1#4.7#1.7#1.5#2.2#1.1#1.9#6.4#",
  [27]="27#2.1#1.1#1.15#2.1#6.1#1.6#1.1#1.8#3.1#1.4#1.4#12.1#",
  [28]="24#1.4#1.3#1.15#1.1#2.1#1.1#2.1#1.1#2.1#1.1#1.1#1.1#1.1#1.2#1.4#17.",
  [29]="64#1.9#11.", [30]="13.20#1.1#2.1#1.1#1.1#1.1#1.1#1.1#13.10#26.",
  [31]="19.20#1.1#1.1#1.15#29.", [32]="84.", [33]="26.1#57."
}
BOOT.NOKIA_FRAMES[24] = {
  [10]="41.3#", [11]="29.1#2.1#1.1#4.1#2.6#", [12]="27.1#2.1#6.1#2.1#1.1#1.5#",
  [13]="25.1#2.1#5.1#1.2#1.1#1.1#2.6#", [14]="20.1#3.1#6.1#1.1#1.1#1.4#1.1#2.2#4.1#2.1#2.1#2.1#",
  [15]="22.1#2.1#1.1#1.1#4.1#1.4#1.1#18.1#14.1#1.1#1.1#",
  [16]="21.1#1.1#1.1#2.1#6.1#1.8#15.1#22.1#",
  [17]="29.1#1.1#1.1#2.1#2.6#1.2#3.3#19.1#6.1#1.1#1.1#",
  [18]="10.1#2.1#5.1#1.1#1.1#1.1#6.1#5.1#1.3#2.3#11.1#1.1#1.1#1.1#1.1#3.1#3.1#1.1#1.",
  [19]="2.1#2.1#2.1#2.1#2.1#5.1#1.1#1.1#1.1#1.1#13.7#5.1#12.1#1.1#1.1#1.1#1.1#",
  [20]="1#5.1#1.1#3.1#1.1#2.2#1.9#1.1#2.3#2.2#6.1#2.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#6.1#",
  [21]="2.1#1.1#2.1#2.2#1.1#2.2#1.2#1.1#1.1#1.1#12.1#2.1#4.1#2.1#3.1#1.18#",
  [22]="2.1#1.1#2.1#8.1#3.1#1.1#1.1#1.1#1.1#1.1#1.1#4.1#2.1#1.1#2.1#1.30#",
  [23]="1.1#3.1#2.2#2.10#1.1#1.3#1.5#1.6#2.1#1.9#1.7#1.1#1.8#",
  [24]="1#2.2#1.2#1.19#1.12#1.5#1.9#1.26#",
  [25]="2#1.3#1.21#1.5#1.5#4.9#1.2#2.1#1.2#1.1#1.14#",
  [26]="1.1#1.1#1.19#1.1#1.2#2.1#1.6#1.1#1.10#1.3#1.1#1.2#1.7#9.4#",
  [27]="27#2.2#1.1#1.4#4.6#1.13#", [28]="24#1.1#1.2#1.1#3.1#1.11#1.3#1.4#1.3#1.22#",
  [29]="60#24.", [30]="40#2.16#26.", [31]="13.12#1.3#1.1#2.2#1.3#1.10#34.",
  [32]="19.18#1.8#38.", [33]="26.10#48."
}
BOOT.NOKIA_FRAMES[25] = {
  [10]="37.1#1.5#2.1#", [11]="27.1#1.1#4.1#1.1#1.1#2.2#1.5#", [12]="25.1#4.1#1.1#7.10#",
  [13]="28.1#3.1#5.1#2.4#1.2#4.1#3.1#1.1#1.1#", [14]="21.1#5.1#3.1#2.1#1.1#1.1#1.1#4.1#3.1#2.4#10.1#6.1#1.1#2.1#",
  [15]="13.1#3.1#1.1#3.1#2.1#1.1#1.1#1.1#4.1#9.1#9.1#10.1#6.1#1.1#2.1#",
  [16]="22.1#1.1#1.1#1.1#1.1#4.1#5.1#1.4#14.1#4.1#5.1#2.1#5.4#",
  [17]="6.1#1.1#1.1#1.1#5.1#1.1#1.1#1.1#2.1#1.1#5.1#1.1#2.1#1.3#2.5#14.1#4.1#1.1#9.1#1.2#",
  [18]="1#1.1#3.1#14.1#1.1#1.1#13.8#12.1#1.1#3.1#1.1#1.2#12.",
  [19]="4.1#4.1#2.2#7.7#2.2#7.1#1.1#2.1#8.8#12.1#1.1#3.1#1.1#1.1#2.1#1.1#1.1#1.1#",
  [20]="2.1#2.2#1.1#2.1#1.2#1.1#1.1#1.1#13.1#1.1#2.1#8.4#5.1#6.1#2.2#1.2#1.1#1.2#1.1#1.4#1.1#",
  [21]="1.1#3.1#1.2#1.4#2.2#1.1#1.1#1.1#1.1#13.1#2.2#6.1#1.1#13.14#1.4#1.",
  [22]="2.1#2.3#2.12#2.1#1.1#4.1#2.1#6.1#32#", [23]="1#2.1#4.5#1.4#1.1#2.1#1.1#1.1#3.1#1.1#1.1#2.1#2.1#1.2#1.1#21.3#1.9#",
  [24]="1.1#2.24#1.5#1.6#2.1#3.7#1.4#1.2#1.21#", [25]="1.2#1.1#2.19#1.3#1.9#1.2#1.10#1.1#1.1#1.2#1.6#1.13#",
  [26]="1#1.1#1.18#1.1#2.2#1.1#1.1#1.3#4.14#1.1#1.4#1.6#8.5#",
  [27]="29#3.7#1.8#1.5#3.1#1.2#14.1#", [28]="30#2.2#1.15#1.5#3.1#2.2#22.",
  [29]="8#1.27#1.16#1.7#23.", [30]="43#1.2#1.1#2.1#1.1#1.7#26.",
  [31]="13.15#2.1#1.1#2.1#2.2#1.1#1.7#35.", [32]="19.27#38.", [33]="26.9#49."
}
BOOT.NOKIA_FRAMES[26] = {
  [10]="39.1#1.3#", [11]="27.1#1.1#4.1#1.1#1.1#3.1#1.5#", [12]="25.1#4.1#1.1#7.2#1.1#1.2#",
  [13]="28.1#3.1#5.1#2.1#1.1#1.2#2.1#", [14]="21.1#5.1#3.1#2.1#1.1#1.1#1.1#4.1#1.1#1.1#7.1#3.1#4.1#1.1#1.1#",
  [15]="13.1#3.1#1.1#3.1#2.1#1.1#1.1#1.1#4.1#5.1#1.1#19.1#6.1#1.1#2.1#",
  [16]="22.1#1.1#1.1#1.1#1.1#4.1#5.1#1.5#1.1#27.1#5.1#1.1#",
  [17]="6.1#1.1#9.1#1.1#1.1#1.1#2.1#1.1#5.1#1.1#2.1#1.3#3.2#1.1#14.1#4.1#1.1#10.1#1.1#",
  [18]="1#1.1#9.1#3.1#3.1#1.1#1.1#14.4#1.1#12.1#1.1#3.1#1.1#11.1#1.",
  [19]="4.1#4.1#2.2#7.7#1.1#8.1#1.1#2.1#8.4#1.1#12.1#1.1#3.1#1.1#1.1#2.1#9.",
  [20]="2.1#2.2#1.1#2.1#1.2#1.1#1.1#1.1#16.1#2.1#14.1#6.1#2.2#1.2#1.1#1.2#1.1#1.4#1.1#",
  [21]="1.1#3.1#1.2#1.2#1.1#2.2#1.1#1.1#1.1#1.1#16.1#8.1#13.5#1.1#1.4#1.1#1.4#",
  [22]="2.1#2.3#3.2#1.4#1.1#2.1#1.1#4.1#2.1#6.1#5.3#1.4#1.10#1.3#2.1#",
  [23]="1#2.1#4.3#1.1#1.1#1.2#1.1#2.1#1.1#1.1#3.1#1.1#1.1#2.1#2.1#1.2#1.1#2.18#1.3#1.9#",
  [24]="2#3.3#3.6#1.2#1.5#2.1#1.5#2.1#3.3#1.1#21.1#1.21#",
  [25]="1.1#1.1#2.4#1.1#2.8#1.4#3.1#1.9#1.2#1.10#1.1#1.1#1.2#1.6#1.13#",
  [26]="1#1.1#1.3#1.6#2.1#3.1#1.2#1.1#1.3#4.2#1.2#1.1#1.6#1.4#1.6#9.4#",
  [27]="1.4#4.5#1.1#3.5#1.3#2.5#2.2#1.5#3.1#1.2#15.1#",
  [28]="30#2.2#1.11#1.3#1.5#3.1#2.2#22.", [29]="8#1.8#1.18#1.16#1.6#24.",
  [30]="8.19#1.4#1.4#7.2#1.1#1.7#26.", [31]="13.15#2.1#1.1#2.1#2.2#1.1#1.7#35.",
  [32]="20.26#38."
}
BOOT.NOKIA_FRAMES[27] = {
  [10]="40.1#1.2#2.1#", [11]="27.1#1.1#4.1#1.1#1.1#3.1#1.4#", [12]="25.1#4.1#1.1#7.2#1.1#1.2#",
  [13]="32.1#1.1#3.1#1.1#1.2#2.1#", [14]="21.1#5.1#3.1#2.1#1.1#1.1#1.1#4.1#1.1#1.1#9.1#3.1#4.1#1.1#1.1#",
  [15]="17.1#1.1#3.1#2.1#1.1#1.1#1.1#4.1#1.1#1.1#18.1#6.1#1.1#2.1#",
  [16]="26.1#1.1#1.1#1.1#4.1#6.1#1.1#20.1#20.",
  [17]="6.1#1.1#11.1#1.1#1.1#2.1#1.1#5.1#1.1#2.1#1.2#1.3#2.1#1.1#14.1#4.1#1.1#10.1#5.1#",
  [18]="1#1.1#15.1#3.1#1.1#1.1#15.3#1.1#12.1#1.1#3.1#1.1#13.",
  [19]="4.1#4.1#3.1#18.1#1.1#1.1#15.4#1.1#12.1#1.1#3.1#1.1#12.",
  [20]="2.1#2.2#1.1#3.5#2.1#8.1#1.1#2.1#8.4#5.1#6.1#2.2#1.2#1.1#1.2#1.1#1.4#1.1#",
  [21]="1.1#3.1#1.2#2.1#1.1#11.1#1.1#1.1#1.1#13.1#1.1#1.1#1.1#1.1#5.1#13.5#1.1#1.4#1.1#1.2#1.2#",
  [22]="2.1#2.3#3.2#1.4#4.1#1.1#4.1#2.1#6.1#14.1#3.4#1.14#2.1#",
  [23]="1#2.1#4.3#1.1#1.4#2.1#1.1#1.1#3.1#1.1#1.1#2.1#2.1#1.2#1.1#2.18#1.3#1.9#",
  [24]="1.1#2.4#1.10#1.5#2.1#1.1#1.1#3.2#1.3#2.1#1.20#1.21#",
  [25]="1.2#1.1#2.19#1.3#1.9#1.2#1.10#1.1#1.1#1.2#1.6#1.13#",
  [26]="1#1.1#1.3#1.14#1.1#2.1#1.2#1.1#1.3#4.2#1.2#1.11#1.6#9.4#",
  [27]="1.24#1.1#1.1#3.5#1.1#1.6#4.8#1.6#5.5#1.15#",
  [28]="30#2.2#1.15#1.5#3.1#2.2#22.", [29]="8#1.8#1.27#1.16#1.6#24.",
  [30]="27#1.10#1.1#7.1#1.11#26.", [31]="13.15#2.1#1.1#2.1#2.2#1.1#1.7#35.",
  [32]="19.27#38.", [39]="5.1#16.1#5.1#4.1#6.1#27.1#2.1#1.1#",
  [40]="6.1#1.1#2.1#3.1#5.1#2.1#11.1#2.1#1.1#15.1#1.1#10.1#3.1#",
  [41]="23.1#9.1#1.1#30.1#1.1#3.1#", [42]="4.1#2.1#16.1#9.1#1.1#2.1#19.1#5.1#1.1#4.1#2.1#",
  [43]="5.1#12.1#2.1#11.1#8.1#14.1#6.1#4.1#1.1#2.1#4.1#", [44]="28.1#1.1#9.1#17.1#4.1#2.1#"
}
BOOT.NOKIA_FRAMES[28] = {
  [10]="32.1#6.5#2.1#", [11]="27.1#1.1#4.1#1.1#1.1#3.1#1.5#", [12]="25.1#4.1#1.1#6.3#1.2#",
  [13]="20.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#3.9#13.1#",
  [14]="14.2#5.1#5.1#3.1#2.1#1.1#1.1#1.1#4.2#1.1#1.1#2.2#3.1#3.1#4.1#1.1#1.1#",
  [15]="13.1#3.1#1.1#3.1#2.1#1.1#1.1#1.1#4.1#1.1#1.1#2.1#4.1#1.2#1.1#10.1#6.1#1.1#2.1#",
  [16]="10.1#2.1#3.1#1.1#1.1#1.1#1.1#1.1#4.2#1.1#1.1#2.1#1.1#1.1#5.1#1.1#14.1#",
  [17]="14.2#15.1#1.1#5.1#1.4#1.1#14.1#4.1#1.1#10.1#5.1#",
  [18]="6.1#1.1#9.1#1.1#1.1#1.1#2.1#1.1#5.1#1.1#2.1#1.3#3.3#1.1#14.1#4.1#1.1#8.1#2.1#",
  [19]="1#1.1#3.1#1.1#1.1#6.1#1.1#1.1#1.1#1.1#14.4#1.1#8.1#4.1#1.1#3.1#1.1#2.1#3.1#1.5#",
  [20]="4.1#4.1#2.7#1.1#2.1#1.1#1.1#1.1#15.4#5.1#6.1#2.2#1.2#1.1#1.2#1.1#1.1#1.4#",
  [21]="1.1#3.1#1.2#3.3#5.1#2.1#1.1#1.1#1.1#15.3#2.1#4.1#5.1#13.15#2.",
  [22]="2.1#2.3#2.3#1.1#1.2#1.2#1.1#4.1#2.1#6.1#7.1#1.5#3.4#1.15#2.",
  [23]="1#2.1#4.3#1.4#1.2#2.1#1.1#1.1#3.1#1.1#1.1#2.1#2.1#1.2#1.1#2.18#1.3#1.9#",
  [24]="2#1.5#1.10#1.5#2.5#1.6#6.7#1.4#1.2#1.21#",
  [25]="1.2#1.1#2.19#1.3#1.9#1.2#1.10#1.1#1.1#1.2#1.6#1.13#",
  [26]="1#1.1#1.3#1.14#1.1#2.1#1.2#1.1#1.3#3.15#1.6#9.4#",
  [27]="25#1.1#1.1#3.7#1.8#1.2#1.1#12.16#",
  [28]="30#2.2#1.15#1.5#3.1#2.2#22.", [29]="8#1.27#1.23#24.",
  [30]="37#2.1#1.1#2.14#26.", [31]="13.15#2.1#1.1#2.1#2.2#1.1#1.7#35.",
  [32]="19.27#38.", [38]="31.1#",
  [39]="4.7#5.2#1.1#2.4#1.6#2.2#7.5#2.2#10.1#1.4#",
  [40]="4.1#1.2#1.2#1.1#2.5#1.2#1.1#8.1#2.1#1.1#2.2#4.7#1.1#8.1#1.2#1.2#1.1#",
  [41]="4.2#1.1#1.5#2.3#1.2#8.1#2.1#1.2#2.1#8.4#6.1#1.2#2.3#1.1#",
  [42]="4.2#1.1#3.2#2.4#8.1#2.1#1.4#1.5#7.1#1.2#4.1#1.1#1.4#1.5#",
  [43]="5.1#1.1#4.7#2.1#2.1#8.1#2.2#2.1#2.6#5.2#1.1#4.1#1.2#1.1#1.4#",
  [44]="4.4#5.6#3.7#1.3#1.2#3.1#1.2#5.5#1.1#1.2#1.5#10.5#"
}
BOOT.NOKIA_FRAMES[29] = {
  [10]="37.1#1.5#", [11]="27.1#1.1#4.1#1.1#1.1#3.1#1.5#", [12]="25.1#4.1#1.1#7.2#1.1#1.2#",
  [13]="28.1#3.1#5.1#2.1#1.1#1.2#2.1#", [14]="21.1#5.1#3.1#2.1#1.1#1.1#1.1#4.1#1.1#1.1#7.1#3.1#4.1#1.1#1.1#",
  [15]="13.1#3.1#1.1#3.1#2.1#1.1#1.1#1.1#4.1#1.1#1.1#17.1#6.1#1.1#2.1#",
  [16]="17.1#4.1#1.1#1.1#1.1#4.1#5.1#1.1#20.1#20.",
  [17]="14.1#15.1#1.1#5.1#1.4#1.1#14.1#4.1#1.1#10.1#4.1#",
  [18]="6.1#1.1#9.1#1.1#1.1#1.1#2.1#1.1#5.1#1.1#2.1#1.3#3.2#1.1#14.1#4.1#1.1#10.1#1.",
  [19]="1#1.1#3.1#10.1#1.1#1.1#1.1#14.4#1.1#8.1#4.1#1.1#3.1#1.1#2.1#9.",
  [20]="4.1#4.1#2.7#1.1#8.1#1.1#2.1#8.4#5.1#6.1#2.2#1.2#1.1#1.2#1.1#2.3#",
  [21]="1.1#3.1#1.2#2.1#1.1#1.1#1.1#11.1#1.1#1.1#1.1#16.1#7.1#1.4#1.4#1.5#",
  [22]="2.1#2.3#3.2#1.4#1.1#2.1#1.1#4.1#2.1#6.1#7.1#1.5#3.4#1.10#3.2#1.",
  [23]="1#2.1#4.3#1.1#1.4#2.1#1.1#1.1#3.1#1.1#1.1#2.1#2.1#1.2#1.1#2.18#1.3#1.9#",
  [24]="2#1.3#2.10#1.5#2.5#1.6#2.1#1.3#2.1#1.20#1.21#",
  [25]="1.2#1.1#2.13#1.5#1.3#1.9#1.2#1.10#1.1#1.1#1.2#1.6#1.13#",
  [26]="1#1.1#1.3#1.9#1.4#1.1#2.1#1.2#1.1#1.3#4.2#1.2#1.11#1.6#9.4#",
  [27]="1.24#1.1#1.1#3.5#1.1#2.5#4.6#1.4#12.16#",
  [28]="30#2.2#1.11#1.3#1.5#3.1#2.2#22.", [29]="8#1.8#1.27#1.16#1.6#24.",
  [30]="8.19#1.9#7.2#1.12#26.", [31]="14.14#2.1#1.1#2.1#2.2#1.1#1.7#35.",
  [32]="19.27#38.", [39]="4.8#3.4#2.15#2.4#5.6#2.4#8.6#",
  [40]="4.9#2.4#2.4#8.4#2.4#2.6#5.4#7.9#", [41]="4.4#1.5#1.4#2.4#8.4#2.10#7.4#5.5#2.5#",
  [42]="4.4#2.9#2.4#8.4#2.4#1.5#7.4#4.15#", [43]="4.4#4.7#2.4#8.4#2.4#3.5#5.4#3.17#",
  [44]="4.4#5.6#3.14#3.4#5.7#1.4#2.5#9.5#"
}
BOOT.NOKIA_FRAMES[30] = {
  [10]="32.1#6.5#2.1#", [11]="27.1#1.1#4.1#1.1#1.1#3.1#1.5#", [12]="25.1#4.1#1.1#7.2#1.1#1.2#",
  [13]="22.1#1.1#1.1#1.1#1.1#1.1#1.1#3.6#1.1#14.1#",
  [14]="14.2#5.1#5.1#3.1#2.1#1.1#1.1#1.1#4.2#1.3#2.2#3.1#3.1#4.1#1.1#1.1#",
  [15]="13.1#3.1#1.1#3.1#2.1#1.1#1.1#1.1#4.1#1.1#1.1#1.1#5.1#1.1#11.1#6.1#1.1#2.1#",
  [16]="10.1#2.1#3.1#1.1#1.1#1.1#1.1#1.1#4.2#1.1#1.1#1.1#5.1#1.1#18.1#",
  [17]="14.2#15.1#1.1#5.1#1.4#1.1#14.1#4.1#1.1#10.1#5.1#",
  [18]="6.1#1.1#9.1#1.1#1.1#1.1#2.1#1.1#5.1#1.1#2.1#1.3#3.2#1.1#14.1#4.1#1.1#10.1#1.",
  [19]="1#1.1#3.1#1.1#8.1#1.1#1.1#1.1#14.4#1.1#8.1#4.1#1.1#3.1#1.1#2.1#9.",
  [20]="4.1#4.1#2.7#1.1#8.1#1.1#2.1#8.4#5.1#6.1#2.2#1.2#1.1#2.1#1.4#",
  [21]="1.1#3.1#1.2#3.3#1.1#4.1#2.1#1.1#1.1#1.1#16.1#3.1#4.1#5.1#13.14#2.",
  [22]="2.1#2.3#3.2#1.4#1.1#2.1#1.1#4.1#2.1#6.1#7.1#1.5#3.4#1.14#2.1#",
  [23]="1#2.1#4.3#1.1#1.4#2.1#1.1#1.1#3.1#1.1#1.1#2.1#2.1#1.2#1.1#2.18#1.3#1.9#",
  [24]="2#1.5#1.10#1.5#2.5#1.1#1.6#3.7#1.4#1.2#1.21#",
  [25]="1.2#1.1#2.13#1.5#1.3#1.9#1.2#1.10#1.1#1.1#1.2#1.6#1.13#",
  [26]="1#1.1#1.3#1.9#1.4#1.1#2.1#1.2#1.1#1.3#3.2#1.2#1.11#1.6#9.4#",
  [27]="1.24#1.1#1.1#3.5#1.3#8.1#1.4#12.16#",
  [28]="30#2.2#1.15#1.5#3.1#2.2#22.", [29]="8#1.8#1.27#1.16#1.6#24.",
  [30]="8.19#1.9#7.2#1.12#26.", [31]="14.14#2.1#1.1#2.1#2.2#1.1#1.7#35.",
  [32]="19.27#38.", [38]="28.1#",
  [39]="4.8#3.4#2.16#2.4#5.6#2.4#8.7#",
  [40]="4.9#2.4#2.4#8.4#2.4#2.6#5.4#7.9#", [41]="4.4#1.5#1.4#2.4#8.4#2.10#7.4#5.5#2.5#",
  [42]="4.4#2.9#2.4#8.4#2.4#1.5#7.4#4.15#", [43]="4.4#4.7#2.4#8.4#2.4#3.6#4.4#3.17#",
  [44]="4.4#5.6#3.14#3.4#5.7#1.4#1.6#9.5#"
}
BOOT.NOKIA_FRAMES[31] = {
  [10]="37.1#1.5#2.1#", [11]="27.1#1.1#4.1#1.1#1.1#3.1#1.4#", [12]="25.1#4.1#1.1#7.2#1.1#1.2#",
  [13]="22.1#3.1#3.1#1.1#1.1#2.8#15.1#", [14]="14.1#6.1#5.1#3.1#2.1#1.1#1.1#1.1#4.1#2.1#1.2#2.1#2.1#3.1#4.1#1.1#1.1#",
  [15]="13.1#3.1#1.1#3.1#2.1#1.1#1.1#1.1#4.1#1.3#1.1#18.1#6.1#1.1#2.1#",
  [16]="10.1#2.1#10.1#1.1#1.1#1.1#4.2#1.1#1.1#1.1#5.1#1.1#18.1#",
  [17]="14.1#1.1#14.1#1.1#5.1#1.6#14.1#4.1#1.1#10.1#5.1#",
  [18]="6.1#1.1#1.1#7.1#1.1#1.1#1.1#2.1#1.1#5.1#1.1#2.1#1.3#3.3#1.1#14.1#4.1#1.1#10.1#1.",
  [19]="1#1.1#3.1#1.1#8.1#1.1#1.1#1.1#14.4#1.2#7.1#4.1#1.1#3.1#1.1#2.1#9.",
  [20]="4.1#4.1#3.6#1.1#8.1#1.1#2.1#8.4#5.1#6.1#2.2#1.2#1.1#2.1#1.4#",
  [21]="1.1#3.1#1.6#3.1#4.1#2.1#1.1#1.1#1.1#13.1#1.2#8.1#5.1#13.14#2.",
  [22]="2.1#2.3#3.2#1.1#1.1#2.1#1.1#4.1#2.1#6.1#7.1#1.5#3.4#1.10#1.4#1.",
  [23]="1#2.1#4.3#1.1#1.4#2.1#1.1#1.1#3.1#1.1#1.1#2.1#2.1#1.2#1.1#2.18#1.3#1.9#",
  [24]="2#1.5#1.7#1.2#1.5#2.1#1.1#1.3#1.6#6.7#1.4#1.2#1.21#",
  [25]="1.2#1.1#2.13#1.5#1.3#1.9#1.2#1.10#1.1#1.1#1.2#1.6#1.13#",
  [26]="1#1.1#1.3#1.9#1.4#1.1#2.1#1.2#1.1#1.3#4.2#1.11#1.6#9.4#",
  [27]="25#1.1#1.1#3.5#1.3#8.1#1.2#1.1#12.16#", [28]="30#2.2#1.15#1.5#3.1#2.2#22.",
  [29]="8#1.8#1.27#1.16#1.6#24.", [30]="8.29#5.1#1.12#26.",
  [31]="14.14#2.1#1.1#2.1#2.2#1.1#1.7#35.", [32]="19.27#38.",
  [39]="4.8#3.4#2.16#2.4#5.6#2.4#8.7#", [40]="4.9#2.4#2.4#8.4#2.4#2.6#5.4#7.9#",
  [41]="4.4#1.5#1.4#2.4#8.4#2.10#7.4#5.5#2.5#", [42]="4.4#2.9#2.4#8.4#2.10#7.4#4.15#",
  [43]="4.4#4.7#2.4#8.4#2.4#3.6#4.4#3.17#", [44]="4.4#5.6#3.14#3.4#5.7#1.4#2.5#9.5#"
}
BOOT.NOKIA_FRAMES[32] = {
  [10]="32.1#6.5#", [11]="27.1#1.1#4.1#1.1#1.1#3.1#1.4#", [12]="25.1#4.1#1.1#6.3#1.2#",
  [13]="20.1#1.1#1.1#1.1#1.1#1.1#1.1#1.1#3.1#1.4#11.1#4.1#",
  [14]="14.2#5.1#5.1#3.1#2.1#1.1#1.1#1.1#4.1#1.3#1.1#3.3#2.1#3.1#4.1#1.1#1.1#",
  [15]="12.1#4.1#1.1#3.1#2.1#1.1#1.1#1.1#4.2#1.3#1.1#1.1#3.1#1.1#1.3#5.1#4.1#14.1#",
  [16]="10.1#2.1#3.1#1.1#1.1#1.1#1.1#1.1#4.2#1.3#1.1#1.1#1.1#3.1#1.1#1.1#5.1#1.1#18.1#",
  [17]="14.1#16.1#1.1#5.1#1.6#14.1#4.1#1.1#10.1#5.1#",
  [18]="6.1#4.1#6.1#1.1#1.1#1.1#2.1#1.1#5.1#1.1#2.1#1.4#2.2#1.1#14.1#4.1#1.1#10.1#1.",
  [19]="1#1.1#3.1#1.1#1.1#6.1#1.1#1.1#1.1#1.1#14.4#1.2#1.2#4.1#4.1#1.1#3.1#1.1#2.2#5.",
  [20]="4.1#4.1#3.3#1.2#1.1#8.1#1.1#2.1#8.1#1.2#5.1#6.1#2.2#1.2#1.1#2.3#1.4#",
  [21]="2#1.1#1.1#6.2#2.3#2.1#1.1#1.1#1.1#2.1#1.6#5.3#1.5#1.1#5.1#13.11#",
  [22]="2.1#2.3#3.2#1.1#4.1#4.1#2.1#6.1#14.7#1.4#1.10#3.2#1.",
  [23]="1#2.1#4.3#1.1#1.4#2.1#1.1#1.1#3.1#1.1#1.1#2.1#2.1#1.2#1.1#5.3#1.2#1.4#1.4#1.3#1.9#",
  [24]="2#1.5#1.7#1.2#1.5#2.1#1.1#1.10#1.4#7.2#1.3#1.2#1.21#",
  [25]="1.2#1.1#2.13#1.5#1.3#1.9#1.2#1.10#1.1#1.1#1.2#1.6#1.13#",
  [26]="1#1.1#1.3#1.9#1.4#1.1#2.1#1.2#1.1#1.3#4.2#1.11#1.6#9.4#",
  [27]="1.1#1.22#1.1#1.1#1.1#3.5#1.3#8.1#1.2#1.2#1.6#5.5#16.",
  [28]="30#2.2#1.11#1.3#1.5#3.1#2.2#22.", [29]="8#1.8#1.27#1.16#1.6#24.",
  [30]="8.19#1.9#5.1#1.12#26.", [31]="14.14#2.1#1.1#2.4#1.6#35.",
  [32]="20.26#38.", [38]="4.6#14.11#4.3#8.5#2.2#11.3#",
  [39]="4.8#3.4#2.16#1.5#5.6#2.4#8.7#", [40]="4.9#2.4#2.4#8.4#2.4#2.6#5.4#7.9#",
  [41]="4.4#1.5#1.4#2.4#8.4#2.10#7.4#5.5#2.5#", [42]="4.4#2.9#2.4#8.4#1.5#1.5#7.4#4.15#",
  [43]="4.4#4.7#2.4#8.4#1.5#3.5#5.4#3.17#", [44]="4.4#5.6#2.15#3.4#5.7#1.4#1.6#9.5#"
}
BOOT.NOKIA_FRAMES[33] = {
  [10]="37.1#1.5#2.1#", [11]="27.1#1.1#4.1#1.1#1.1#3.1#1.4#", [12]="25.1#4.1#1.1#7.2#1.1#1.2#",
  [13]="22.1#3.1#1.1#1.1#1.1#2.8#15.1#", [14]="14.1#6.1#5.1#3.1#2.1#1.1#1.1#1.1#4.1#2.1#1.2#2.1#2.1#3.1#4.1#1.1#1.1#",
  [15]="13.1#5.1#3.1#2.1#1.1#1.1#1.1#4.1#1.6#18.1#6.1#1.1#2.1#",
  [16]="13.1#5.1#4.1#1.1#1.1#1.1#4.2#1.1#1.1#1.1#5.1#1.1#18.1#",
  [17]="14.1#16.1#1.1#5.1#1.6#14.1#4.1#1.1#10.1#5.1#",
  [18]="6.1#1.1#1.1#7.1#1.1#1.1#1.1#2.1#1.1#5.1#1.1#2.1#1.3#3.3#1.1#14.1#4.1#1.1#10.1#1.",
  [19]="1#1.1#3.1#1.1#10.1#1.1#1.1#1.1#14.4#1.2#7.1#4.1#1.1#3.1#1.1#2.1#9.",
  [20]="4.1#4.1#3.6#1.1#8.1#1.1#2.1#8.4#5.1#6.1#2.2#1.2#1.1#2.1#1.4#",
  [21]="1.1#3.1#1.2#3.3#1.1#4.1#2.1#1.1#1.1#1.1#13.1#1.2#1.1#4.1#1.1#5.1#13.14#2.",
  [22]="2.1#2.3#3.2#1.1#1.1#2.1#1.1#4.1#2.1#6.1#7.1#1.5#3.4#1.14#2.2#",
  [23]="1#2.1#4.3#1.1#1.4#2.1#1.1#1.1#3.1#1.1#1.1#2.1#2.1#1.2#1.1#2.18#1.3#1.9#",
  [24]="2#1.5#1.10#1.5#2.1#1.1#1.3#1.6#6.7#1.4#1.2#1.21#",
  [25]="1.2#1.1#2.13#1.5#1.3#1.9#1.2#1.10#1.1#1.1#1.2#1.6#1.13#",
  [26]="1#1.1#1.3#1.9#1.4#1.1#2.1#1.2#1.1#1.3#4.2#1.11#1.6#9.4#",
  [27]="25#1.1#1.1#1.1#5.1#3.8#1.2#1.1#12.16#", [28]="30#2.2#1.15#1.5#3.1#2.2#22.",
  [29]="8#1.8#1.27#1.16#1.6#24.", [30]="8.30#4.1#1.12#26.",
  [31]="14.14#2.1#1.1#2.1#2.2#1.1#1.7#35.", [32]="19.27#38.",
  [39]="4.8#3.4#2.16#2.4#5.6#2.4#8.7#", [40]="4.9#2.4#2.4#8.4#2.4#2.6#5.4#7.9#",
  [41]="4.4#1.5#1.4#2.4#8.4#2.10#7.4#5.5#2.5#", [42]="4.4#2.9#2.4#8.4#2.10#7.4#4.14#",
  [43]="4.4#4.7#2.4#8.4#2.4#3.6#4.4#3.17#", [44]="4.4#5.6#3.14#3.4#5.7#1.4#2.5#9.5#"
}

BOOT.K800_PAL = {
  rgbm(0.988, 0.988, 0.988, 1.0), rgbm(0.969, 0.984, 0.933, 1.0), rgbm(0.965, 0.882, 0.525, 1.0),
  rgbm(0.973, 0.741, 0.675, 1.0), rgbm(0.890, 0.925, 0.718, 1.0), rgbm(0.886, 0.784, 0.694, 1.0),
  rgbm(0.749, 0.820, 0.725, 1.0), rgbm(0.525, 0.894, 0.435, 1.0), rgbm(0.973, 0.647, 0.631, 1.0),
  rgbm(0.973, 0.525, 0.553, 1.0), rgbm(0.902, 0.580, 0.475, 1.0), rgbm(0.745, 0.576, 0.643, 1.0),
  rgbm(0.933, 0.396, 0.384, 1.0), rgbm(0.937, 0.227, 0.412, 1.0), rgbm(0.773, 0.267, 0.380, 1.0)
}

BOOT.K800_FRAMES = {}

BOOT.K800_FRAMES[1] = { w = 120, h = 160, rle = { [[
20:7|2:2|1:6|45:7|44:2|1:6|7:7
20:7|1:2|2:6|45:7|1:6|43:2|1:6|7:7
20:7|3:6|45:7|2:6|40:2|1:6|1:2|1:6|7:7
19:7|1:2|2:6|48:7|3:6|37:2|1:6|1:2|1:6|7:7
18:7|1:6|1:2|1:6|50:7|2:6|36:2|2:6|1:2|8:7
18:7|2:6|53:7|2:6|34:2|2:6|9:7
74:7|1:6|39:2|6:7
16:7|1:2|2:6|55:7|1:6|35:2|10:7
16:7|1:2|2:6|59:7|30:2|12:7
15:7|2:2|1:6|62:7|25:2|15:7
15:7|1:2|1:6|63:7|25:2|15:7
14:7|2:2|1:6|64:7|22:2|17:7
13:7|4:2|65:7|19:2|19:7
12:7|4:2|67:7|14:2|23:7
12:7|4:2|71:7|10:2|23:7
12:7|3:2|105:7
12:7|2:2|106:7
12:7|2:2|106:7
12:7|1:2|107:7
11:7|2:2|107:7
9:7|3:2|108:7
9:7|3:2|108:7
8:7|3:2|109:7
7:7|4:2|109:7
7:7|3:2|1:6|109:7
6:7|4:2|110:7
6:7|3:2|111:7
5:7|5:2|110:7
5:7|4:2|111:7
4:7|5:2|111:7
4:7|4:2|1:6|111:7
4:7|4:2|112:7
4:7|3:2|113:7
4:7|3:2|113:7
3:7|4:2|113:7
3:7|4:2|113:7
3:7|3:2|1:6|113:7
2:7|4:2|1:6|113:7
2:7|4:2|114:7
2:7|3:2|1:6|114:7
2:7|3:2|115:7
2:7|3:2|115:7
2:7|3:2|115:7
2:7|3:2|115:7
1:7|4:2|115:7
1:7|4:2|115:7
1:7|4:2|115:7
1:7|4:2|115:7
1:7|4:2|115:7
1:7|4:2|115:7
1:7|4:2|115:7
1:7|4:2|115:7
1:7|4:2|115:7
1:7|4:2|115:7
5:2|115:7
5:2|115:7
5:2|1:6|114:7
5:2|1:6|114:7
6:2|114:7
6:2|114:7
6:2|114:7
6:2|114:7
6:2|114:7
7:2|113:7
7:2|113:7
7:2|113:7
7:2|113:7
8:2|112:7
9:2|111:7
9:2|111:7
10:2|110:7
10:2|1:6|109:7
10:2|1:6|109:7
10:2|2:6|2:7|1:2|105:7
10:2|2:6|2:7|1:2|105:7
10:2|2:6|2:7|1:2|105:7
10:2|2:6|3:2|105:7
11:2|1:6|5:2|103:7
12:2|2:6|6:2|100:7
12:2|2:6|4:2|102:7
16:2|1:6|2:2|5:7|4:6|19:7|1:2|72:7
17:2|1:6|1:2|5:7|4:6|92:7
20:2|18:6|11:7|1:2|70:7
19:2|20:6|10:7|2:2|2:7|1:2|66:7
19:2|20:6|8:7|8:2|65:7
19:2|21:6|9:7|8:2|63:7
20:2|23:6|6:7|10:2|61:7
21:2|22:6|6:7|13:2|58:7
8:2|2:1|12:2|21:6|6:7|25:2|46:7
3:1|5:2|2:1|13:2|20:6|2:7|1:6|1:7|30:2|43:7
4:1|5:2|1:1|14:2|20:6|1:7|1:6|1:7|1:2|1:7|32:2|39:7
5:1|3:2|2:1|14:2|20:6|1:7|1:6|1:7|1:2|1:7|33:2|38:7
11:1|14:2|21:6|37:2|37:7
12:1|14:2|1:6|1:2|11:6|1:2|5:6|39:2|5:7|2:2|29:7
11:1|20:2|8:6|1:2|5:6|42:2|1:7|4:2|28:7
11:1|17:2|1:6|13:2|3:6|47:2|28:7
10:1|18:2|1:6|1:2|1:6|62:2|27:7
10:1|18:2|1:6|1:2|1:6|62:2|27:7
10:1|20:2|1:6|64:2|25:7
3:1|1:2|6:1|2:2|2:1|16:2|1:6|65:2|24:7
14:1|84:2|22:7
13:1|85:2|22:7
12:1|4:2|1:1|81:2|22:7
10:1|91:2|19:7
10:1|29:2|7:6|21:2|7:1|28:2|18:7
10:1|29:2|7:6|21:2|9:1|27:2|17:7
9:1|29:2|1:6|1:2|1:6|1:2|2:6|21:2|13:1|25:2|17:7
4:1|1:2|3:1|2:2|3:1|26:2|5:6|22:2|12:1|26:2|16:7
4:1|6:2|3:1|28:2|2:6|23:2|14:1|24:2|16:7
4:1|65:2|11:1|24:2|16:7
3:1|21:2|1:1|2:2|1:1|42:2|11:1|23:2|16:7
3:1|24:2|2:1|42:2|11:1|21:2|17:7
3:1|20:2|1:1|1:2|3:1|44:2|11:1|21:2|16:7
3:1|21:2|5:1|44:2|11:1|23:2|13:7
26:2|2:1|3:2|1:1|41:2|10:1|24:2|13:7
31:2|1:1|42:2|9:1|24:2|13:7
29:2|1:1|1:2|1:1|41:2|3:1|2:2|5:1|24:2|13:7
31:2|2:1|42:2|1:1|1:2|6:1|23:2|14:7
30:2|2:1|2:2|1:1|43:2|5:1|23:2|14:7
32:2|1:1|1:2|3:1|43:2|3:1|23:2|14:7
1:2|1:1|31:2|5:1|42:2|3:1|23:2|14:7
26:2|1:1|8:2|1:1|41:2|3:1|1:2|2:1|23:2|14:7
79:2|3:1|23:2|15:7
81:2|1:1|23:2|15:7
38:2|2:1|64:2|16:7
39:2|2:1|64:2|15:7
106:2|14:7
20:2|4:1|20:2|2:1|55:2|1:6|2:7|1:2|15:7
20:2|8:1|17:2|2:1|55:2|2:6|1:7|2:2|13:7
20:2|8:1|19:2|1:1|56:2|2:7|2:2|12:7
20:2|8:1|12:2|1:4|14:2|1:1|51:2|1:7|9:2|1:7|2:2
20:2|8:1|12:2|2:4|1:2|1:4|1:2|2:4|4:2|2:1|1:2|3:1|63:2
20:2|8:1|15:2|6:4|5:2|3:1|63:2
20:2|8:1|15:2|9:4|3:2|3:1|62:2
20:2|8:1|15:2|1:4|6:2|2:4|5:2|4:1|1:2|2:1|10:2|1:1|3:2|2:1|1:2|1:1|38:2
24:2|7:1|15:2|9:4|6:2|16:1|43:2
14:2|3:1|7:2|7:1|15:2|11:4|8:2|3:1|1:2|7:1|2:2|3:1|38:2|1:7
24:2|7:1|16:2|9:4|4:2|2:4|7:2|11:1|38:2|2:7
24:2|7:1|21:2|4:4|4:2|7:4|1:6|7:2|1:1|1:2|1:1|38:2|2:7|2:2
24:2|7:1|31:2|5:4|1:2|1:6|41:2|2:6|1:2|1:6|2:2|1:7|3:2
16:2|2:1|6:2|7:1|33:2|8:4|2:2|2:4|38:2|4:6|2:2
16:2|2:1|6:2|7:1|33:2|4:4|2:2|6:4|36:2|1:6|1:2|1:6|1:7|2:6|1:7|1:2
16:2|1:1|15:2|2:1|39:2|2:4|14:2|1:1|19:2|1:6|5:2|1:7|4:2
16:2|1:1|15:2|2:1|86:2
16:2|2:1|14:2|2:1|86:2
1:7|16:2|3:1|12:2|2:1|86:2
3:7|19:2|2:1|8:2|2:1|47:2|1:1|38:2
3:7|20:2|1:1|8:2|2:1|41:2|6:1|39:2
3:7|29:2|2:1|46:2|1:1|39:2
7:7|19:2|5:1|43:2|6:1|38:2|2:7
9:7|16:2|7:1|42:2|1:1|1:2|4:1|1:2|1:1|36:2|2:7
11:7|63:2|1:1|1:2|6:1|36:2|2:7
12:7|21:2|1:1|30:2|16:1|39:2|1:7
14:7|21:2|1:1|24:2|20:1|39:2|1:7
14:7|22:2|3:1|5:2|1:1|1:2|2:1|2:2|17:1|52:2|1:7
14:7|22:2|3:1|5:2|1:1|1:2|2:1|2:2|22:1|47:2|1:7
17:7|31:2|20:1|50:2|2:7
17:7|58:2|3:1|40:2|2:7
18:7|57:2|3:1|39:2|3:7
18:7|57:2|3:1|39:2|3:7
]] } }
BOOT.K800_FRAMES[2] = { w = 120, h = 160, rle = { [[
6:2|4:6|43:4|4:6|2:2|4:6|5:4|6:2|9:4|1:6|2:4|22:6|7:7|1:6|4:2
5:2|5:6|43:4|4:6|2:2|4:6|5:4|5:2|13:4|22:6|8:7|2:6|2:2
4:2|4:6|45:4|4:6|2:2|4:6|5:4|4:2|10:4|2:6|4:4|20:6|10:7|1:6|1:2
3:2|4:6|46:4|3:6|3:2|4:6|5:4|4:2|11:4|2:6|3:4|22:6|10:7
2:2|3:6|48:4|4:6|4:2|6:6|21:4|23:6|9:7
1:2|4:6|14:4|12:6|1:4|1:6|3:4|1:6|6:4|1:6|9:4|4:6|6:2|4:6|21:4|24:6|8:7
3:6|4:4|4:6|5:4|18:6|1:4|1:6|16:4|5:6|6:2|4:6|19:4|1:6|1:4|25:6|7:7
2:6|4:4|5:6|1:4|2:6|2:4|18:6|1:4|1:6|15:4|13:2|3:6|22:4|26:6|5:7
2:6|3:4|31:6|1:4|1:6|12:4|1:6|13:2|3:6|19:4|3:6|1:4|26:6|4:7
4:4|32:6|1:4|2:6|13:4|12:2|3:6|18:4|1:6|2:4|29:6|3:7
2:4|21:6|1:C|16:6|4:4|1:6|7:4|1:6|11:2|3:6|19:4|1:6|5:4|25:6|3:7
2:4|15:6|1:C|22:6|12:4|2:6|10:2|3:6|23:4|2:6|1:4|25:6|2:7
1:4|20:6|4:C|17:6|10:4|1:6|11:2|3:6|24:4|1:6|2:4|24:6|2:7
2:6|4:C|12:6|1:C|1:6|9:C|13:6|10:4|1:6|11:2|3:6|9:4|1:6|17:4|25:6|1:7
1:6|5:C|7:6|1:C|3:6|9:C|17:6|3:4|2:6|4:4|3:6|11:2|2:6|6:4|3:6|13:4|2:6|3:4|3:6|8:C|14:6
1:6|5:C|6:6|15:C|16:6|4:4|2:6|4:4|3:6|7:2|5:6|3:4|1:6|1:4|3:6|20:4|2:6|8:C|14:6
4:C|8:6|16:C|16:6|3:4|4:6|3:4|4:6|4:2|6:6|3:4|5:6|20:4|2:6|12:C|10:6
4:C|7:6|17:C|16:6|3:4|6:6|3:4|3:6|1:2|7:6|4:4|5:6|14:4|1:6|5:4|3:6|11:C|10:6
4:C|5:6|20:C|1:6|1:C|21:6|5:4|7:6|7:4|5:6|20:4|4:6|11:C|9:6
3:C|5:6|24:C|21:6|5:4|4:6|9:4|5:6|21:4|3:6|11:C|9:6
3:C|4:6|24:C|24:6|19:4|1:6|22:4|3:6|12:C|8:6
2:C|4:6|26:C|20:6|2:4|3:6|18:4|1:6|21:4|4:6|12:C|7:6
2:C|4:6|27:C|34:6|1:4|9:6|19:4|1:6|3:4|1:6|12:C|7:6
1:C|4:6|28:C|34:6|1:4|10:6|19:4|1:6|2:4|1:6|12:C|7:6
1:C|2:6|31:C|34:6|2:4|10:6|2:4|2:6|17:4|12:C|1:6|2:C|4:6
1:C|2:6|31:C|50:6|17:4|2:6|10:C|1:6|1:C|5:6
3:6|32:C|51:6|16:4|1:6|14:C|3:6
2:6|34:C|52:6|13:4|1:2|2:6|13:C|3:6
2:6|33:C|53:6|1:4|1:6|13:4|1:6|11:C|5:6
2:6|34:C|54:6|13:4|1:6|11:C|5:6
1:C|1:6|34:C|54:6|13:4|2:6|10:C|5:6
37:C|53:6|14:4|1:6|10:C|5:6
39:C|50:6|13:4|1:2|1:4|1:6|10:C|5:6
39:C|50:6|13:4|2:2|2:6|8:C|6:6
40:C|50:6|12:4|3:2|1:6|8:C|6:6
42:C|48:6|12:4|3:2|1:6|8:C|6:6
43:C|47:6|11:4|1:6|1:4|2:2|1:6|9:C|5:6
43:C|47:6|11:4|1:6|1:4|2:2|1:6|9:C|5:6
42:C|48:6|11:4|1:6|1:4|3:2|1:6|8:C|5:6
45:C|45:6|11:4|2:6|3:2|1:6|8:C|5:6
46:C|27:6|2:C|17:6|9:4|1:6|1:4|3:2|1:6|1:C|1:6|6:C|5:6
45:C|26:6|9:C|12:6|9:4|1:6|1:4|3:2|1:6|1:C|1:6|6:C|5:6
46:C|23:6|12:C|11:6|11:4|3:2|1:4|1:6|6:C|6:6
46:C|21:6|14:C|11:6|10:4|1:6|4:2|1:6|6:C|6:6
46:C|20:6|17:C|9:6|11:4|4:2|1:6|5:C|7:6
46:C|16:6|23:C|8:6|10:4|4:2|2:6|4:C|7:6
46:C|11:6|27:C|9:6|10:4|1:6|3:2|2:6|4:C|7:6
46:C|10:6|28:C|9:6|10:4|1:6|3:2|2:6|4:C|7:6
47:C|8:6|28:C|8:6|12:4|1:6|3:2|2:6|4:C|7:6
48:C|3:6|34:C|6:6|12:4|1:6|3:2|2:6|4:C|7:6
1:6|84:C|6:6|12:4|2:6|3:2|1:6|4:C|7:6
1:6|84:C|6:6|1:4|1:6|11:4|1:6|3:2|1:6|4:C|1:6|1:C|5:6
85:C|6:6|13:4|1:6|3:2|7:C|5:6
1:6|84:C|6:6|14:4|3:2|1:6|6:C|5:6
2:6|83:C|6:6|14:4|2:2|1:4|6:C|6:6
2:6|84:C|7:6|13:4|1:2|1:4|7:C|2:6|1:4|2:6
2:6|84:C|7:6|13:4|1:2|1:4|1:6|6:C|5:6
2:6|85:C|6:6|1:4|1:6|10:4|1:6|1:2|1:4|8:C|4:6
2:6|15:C|1:6|69:C|8:6|10:4|1:6|1:2|1:6|8:C|4:6
2:6|11:C|3:6|2:C|1:6|68:C|8:6|10:4|3:6|8:C|4:6
3:6|13:C|1:6|70:C|7:6|11:4|3:6|9:C|3:6
3:6|8:C|1:6|4:C|1:6|1:C|1:6|13:C|1:9|55:C|7:6|10:4|3:6|9:C|3:6
3:6|7:C|10:6|1:4|1:6|1:4|1:C|4:9|1:C|6:9|53:C|8:6|9:4|3:6|10:C|2:6
4:6|3:C|1:6|2:C|10:6|3:4|1:C|11:9|1:C|2:9|51:C|7:6|8:4|2:6|1:4|1:6|10:C|2:6
3:6|3:C|4:6|1:C|7:6|1:4|1:6|3:4|19:9|46:C|9:6|10:4|1:6|11:C|1:6
3:6|1:C|14:6|5:4|1:9|1:4|7:9|4:4|4:9|1:4|5:9|44:C|9:6|6:4|1:2|1:6|13:C
16:6|26:4|6:9|43:C|9:6|5:4|2:6|13:C
16:6|30:4|3:9|42:C|11:6|4:4|1:6|13:C
16:6|30:4|5:9|40:C|11:6|3:4|2:6|13:C
13:6|36:4|2:9|2:4|38:C|1:6|1:C|9:6|3:4|1:6|14:C
12:6|37:4|2:9|2:4|39:C|1:6|2:C|7:6|4:4|14:C
12:6|38:4|2:9|4:4|38:C|8:6|4:4|14:C
14:6|43:4|38:C|3:6|1:C|3:6|3:4|1:6|14:C
2:4|8:6|50:4|40:C|2:6|3:4|15:C
2:4|8:6|52:4|38:C|2:6|3:4|15:C
2:4|8:6|54:4|36:C|1:6|4:4|15:C
2:4|8:6|58:4|32:C|1:6|3:4|16:C
1:4|3:6|68:4|28:C|1:6|3:4|16:C
74:4|24:C|2:6|4:4|16:C
48:4|4:2|3:4|2:2|18:4|23:C|2:6|3:4|17:C
36:4|2:2|17:4|3:2|18:4|22:C|2:6|3:4|17:C
57:4|3:2|1:4|1:2|15:4|21:C|1:6|4:4|17:C
42:4|11:2|3:4|5:2|16:4|20:C|2:6|3:4|18:C
32:4|24:2|2:4|2:2|19:4|18:C|1:6|4:4|18:C
31:4|28:2|20:4|1:9|17:C|5:4|18:C
28:4|34:2|4:4|1:2|12:4|1:9|1:4|15:C|5:4|1:9|18:C
30:4|1:2|2:4|31:2|2:4|1:2|13:4|9:9|6:C|1:6|4:4|2:9|18:C
30:4|1:2|1:4|33:2|16:4|7:9|7:C|5:4|20:C
30:4|1:2|1:4|3:2|1:4|1:6|29:2|16:4|7:9|6:C|5:4|20:C
30:4|1:2|1:4|34:2|16:4|8:9|4:C|1:6|4:4|2:9|19:C
30:4|5:2|1:6|31:2|4:4|1:6|1:2|1:6|9:4|9:9|2:C|5:4|1:9|4:4|1:C|1:4|14:C
30:4|1:2|1:4|36:2|2:4|3:6|11:4|8:9|1:C|16:4|11:C
28:4|1:2|3:4|36:2|18:4|3:9|21:4|10:C
28:4|1:2|4:4|35:2|18:4|2:9|1:4|1:C|22:4|8:C
28:4|1:2|4:4|37:2|17:4|1:9|1:C|24:4|4:C|1:9|2:C
28:4|1:2|4:4|37:2|44:4|3:C|1:9|2:C
33:4|37:2|43:4|1:C|1:4|1:C|4:9
2:2|5:4|1:6|3:4|1:2|21:4|37:2|44:4|2:C|2:9|2:4
1:4|1:2|8:4|3:2|20:4|37:2|50:4
2:4|4:2|3:4|1:2|1:4|2:2|1:4|1:2|18:4|2:2|1:6|30:2|1:4|2:2|51:4
8:4|1:2|1:6|6:4|1:6|16:4|33:2|8:4|1:6|7:4|1:6|3:4|1:2|33:4
8:4|6:2|20:4|2:2|2:6|27:2|9:4|1:6|6:4|3:6|2:4|2:2|32:4
7:4|8:2|1:6|1:2|19:4|2:6|25:2|9:4|10:6|1:4|4:2|33:4
8:4|4:2|1:4|1:6|2:4|2:2|19:4|2:2|1:6|23:2|11:4|5:6|4:4|3:2|33:4|1:9
7:4|3:2|2:6|1:4|3:6|6:2|16:4|2:2|2:6|20:2|17:4|1:6|5:2|33:4|2:9
8:4|1:6|2:2|4:6|1:2|1:6|7:2|14:4|2:2|1:4|3:6|10:2|3:6|3:2|16:4|1:2|1:4|1:6|5:2|34:4|2:9
9:4|16:2|15:4|6:2|8:6|2:2|1:4|1:2|16:4|9:2|34:4|1:9|2:4
9:4|1:6|15:2|1:6|2:2|2:4|2:2|6:4|1:2|3:4|11:2|1:4|1:2|17:4|10:2|38:4
11:4|3:6|24:2|2:4|2:6|8:2|1:4|3:2|16:4|1:2|2:4|7:2|1:6|39:4
14:4|25:2|3:6|12:2|13:4|12:2|1:6|40:4
15:4|20:2|4:6|1:4|6:6|7:2|1:6|10:4|1:6|1:4|11:2|43:4
16:4|1:6|23:2|6:6|4:2|2:6|2:2|1:6|8:4|1:6|2:4|9:2|45:4
17:4|1:6|35:2|1:6|2:2|7:4|1:6|2:4|6:2|48:4
19:4|1:6|36:2|10:4|1:2|53:4
21:4|1:6|34:2|1:6|1:4|1:6|6:4|2:6|53:4
23:4|1:6|32:2|1:6|16:4|1:9|46:4
26:4|29:2|13:4|3:9|49:4
28:4|1:6|25:2|13:4|2:9|1:4|1:9|49:4
32:4|1:6|17:2|3:6|16:4|2:9|49:4
36:4|6:2|1:6|3:2|1:6|2:4|1:6|70:4
120:4
120:4
120:4
120:4
120:4
120:4
42:4|4:9|4:4|1:9|25:4|5:9|39:4
40:4|20:9|7:4|11:9|1:4|2:9|39:4
41:4|37:9|42:4
42:4|36:9|42:4
42:4|36:9|42:4
42:4|36:9|42:4
42:4|36:9|42:4
42:4|35:9|43:4
42:4|35:9|43:4
48:4|4:9|1:4|24:9|43:4
52:4|27:9|41:4
54:4|24:9|42:4
66:4|12:9|42:4
67:4|11:9|42:4
120:4
2:2|118:4
3:2|117:4
4:2|116:4
6:2|114:4
1:6|5:2|114:4
2:6|7:2|111:4
3:6|7:2|110:4
4:6|6:2|110:4
4:6|1:2|1:6|6:2|108:4
8:6|5:2|107:4
8:6|5:2|106:4|1:6
1:2|7:6|7:2|104:4|1:6
2:2|6:6|7:2|105:4
4:2|6:6|6:2|103:4|1:6
5:2|6:6|5:2|103:4|1:6
6:2|6:6|6:2|100:4|2:6
7:2|6:6|7:2|95:4|1:6|1:4|3:6
8:2|5:6|7:2|96:4|4:6
9:2|4:6|7:2|96:4|4:6
]] } }
BOOT.K800_FRAMES[3] = { w = 120, h = 160, rle = { [[
5:4|37:9|19:4|30:9|21:C|1:6|2:C|2:6|1:4|2:2
4:4|2:9|1:A|35:9|19:4|30:9|26:C|2:6|1:2
3:4|2:9|2:A|35:9|19:4|30:9|27:C|2:6
1:4|3:9|3:A|35:9|19:4|16:9|1:C|4:9|3:C|7:9|28:C
4:9|2:A|3:C|5:9|11:C|13:9|1:4|3:9|19:4|15:9|1:4|5:9|4:C|7:9|27:C
3:9|5:C|3:9|1:C|1:9|13:C|12:9|1:4|3:9|18:4|21:9|7:C|1:9|1:C|3:9|27:C
1:9|7:C|1:9|1:C|1:9|16:C|11:9|1:4|3:9|18:4|20:9|1:C|1:9|10:C|3:9|25:C
28:C|10:9|2:4|2:9|19:4|22:9|37:C
29:C|12:9|21:4|21:9|37:C
29:C|12:9|21:4|21:9|37:C
30:C|8:9|3:4|1:9|20:4|24:9|34:C
30:C|9:9|23:4|24:9|34:C
30:C|9:9|3:4|1:9|18:4|25:9|34:C
31:C|9:9|1:4|1:9|19:4|27:9|32:C
31:C|10:9|1:4|2:9|18:4|26:9|32:C
32:C|10:9|2:4|1:9|18:4|24:9|33:C
33:C|10:9|19:4|26:9|32:C
34:C|8:9|18:4|1:9|1:4|27:9|15:C|1:9|15:C
34:C|10:9|2:4|2:9|10:4|31:9|16:C|1:9|14:C
35:C|16:9|6:4|33:9|16:C|1:9|13:C
35:C|1:9|1:C|15:9|3:4|36:9|15:C|2:9|12:C
38:C|35:9|2:C|16:9|16:C|1:9|12:C
39:C|34:9|1:C|2:9|1:C|15:9|16:C|1:9|11:C
40:C|30:9|7:C|15:9|16:C|1:9|11:C
42:C|27:9|9:C|15:9|27:C
43:C|22:9|13:C|15:9|27:C
43:C|21:9|14:C|16:9|16:C|2:9|8:C
45:C|18:9|15:C|16:9|16:C|2:9|8:C
45:C|17:9|17:C|13:9|1:4|1:9|16:C|2:9|8:C
47:C|14:9|18:C|12:9|3:4|16:C|2:9|8:C
49:C|9:9|20:C|14:9|2:4|1:9|15:C|3:9|7:C
54:C|1:9|23:C|14:9|3:4|1:9|14:C|4:9|6:C
80:C|12:9|4:4|15:C|3:9|6:C
80:C|12:9|4:4|15:C|3:9|6:C
80:C|12:9|4:4|16:C|2:9|6:C
80:C|12:9|4:4|1:9|15:C|1:9|1:C|1:9|5:C
81:C|11:9|4:4|1:9|15:C|3:9|5:C
81:C|11:9|5:4|17:C|2:9|4:C
82:C|10:9|5:4|17:C|2:9|4:C
80:C|12:9|5:4|17:C|2:9|4:C
81:C|11:9|6:4|17:C|2:9|3:C
81:C|11:9|6:4|9:C|2:9|5:C|3:9|3:C
81:C|11:9|6:4|8:C|1:9|2:C|1:9|5:C|2:9|3:C
81:C|11:9|6:4|8:C|2:9|1:C|1:9|4:C|3:9|3:C
82:C|10:9|6:4|9:C|3:9|4:C|4:9|2:C
82:C|8:9|8:4|1:9|8:C|3:9|4:C|4:9|2:C
82:C|10:9|6:4|1:9|8:C|3:9|4:C|4:9|2:C
82:C|10:9|6:4|1:9|8:C|3:9|4:C|4:9|2:C
82:C|10:9|6:4|1:9|8:C|3:9|5:C|3:9|2:C
81:C|11:9|6:4|1:9|7:C|5:9|5:C|2:9|2:C
82:C|10:9|6:4|1:9|8:C|8:9|1:C|2:9|2:C
82:C|11:9|6:4|8:C|8:9|2:C|1:9|2:C
82:C|12:9|5:4|8:C|9:9|1:C|2:9|1:C
82:C|12:9|5:4|9:C|8:9|1:C|2:9|1:C
82:C|13:9|4:4|9:C|8:9|1:C|2:9|1:C
82:C|13:9|3:4|1:9|10:C|5:9|1:C|1:9|1:C|2:9|1:C
83:C|12:9|3:4|1:9|11:C|9:9|1:C
83:C|13:9|2:4|1:9|12:C|8:9|1:C
84:C|12:9|2:4|1:9|15:C|5:9|1:C
84:C|12:9|2:4|17:C|4:9|1:C
85:C|11:9|2:4|17:C|4:9|1:C
85:C|11:9|2:4|18:C|3:9|1:C
86:C|10:9|2:4|18:C|3:9|1:C
86:C|10:9|1:4|1:9|18:C|3:9|1:C
86:C|10:9|1:4|19:C|3:9|1:C
90:C|6:9|1:4|19:C|2:9|2:C
91:C|5:9|1:4|19:C|2:9|2:C
30:C|2:9|1:C|3:9|55:C|6:9|23:C
30:C|9:9|54:C|2:9|1:4|1:9|19:C|2:9|2:C
22:C|18:9|2:C|2:9|49:C|2:9|1:4|20:C|1:9|3:C
7:C|3:9|11:C|25:9|46:C|4:9|20:C|2:9|2:C
7:C|3:9|10:C|27:9|44:C|5:9|20:C|2:9|2:C
6:C|4:9|7:C|3:9|4:C|24:9|43:C|3:9|1:4|1:9|20:C|2:9|2:C
10:9|6:C|36:9|38:C|5:9|21:C|1:9|3:C
10:9|5:C|38:9|38:C|4:9|20:C|1:9|4:C
10:9|4:C|41:9|36:C|4:9|19:C|2:9|4:C
10:9|4:C|45:9|32:C|3:9|19:C|3:9|4:C
10:9|1:C|50:9|1:C|1:9|27:C|4:9|7:C|3:A|9:C|3:9|4:C
10:9|1:C|52:9|27:C|3:9|9:C|2:A|9:C|3:9|4:C
10:9|1:C|25:9|10:4|17:9|26:C|4:9|20:C|3:9|4:C
9:9|2:C|12:9|6:4|3:9|19:4|13:9|25:C|3:9|21:C|2:9|5:C
9:9|3:C|10:9|31:4|12:9|23:C|2:9|1:4|1:9|4:C|6:A|10:C|3:9|5:C
10:9|2:C|9:9|32:4|13:9|2:C|1:9|19:C|4:9|3:C|7:A|10:C|2:9|6:C
10:9|2:C|9:9|34:4|12:9|1:C|2:9|17:C|2:9|1:4|2:9|1:C|9:A|9:C|3:9|6:C
21:9|36:4|14:9|16:C|5:9|11:A|7:C|3:9|7:C
21:9|37:4|14:9|14:C|2:9|1:4|2:9|1:C|12:A|1:C|2:A|3:C|3:9|7:C
23:9|36:4|14:9|12:C|2:9|2:4|1:9|2:C|17:A|4:9|7:C
23:9|36:4|10:9|1:C|3:9|12:C|1:9|2:4|2:9|1:C|18:A|3:9|8:C
23:9|38:4|8:9|1:C|2:9|12:C|2:9|1:4|2:9|2:C|17:A|4:9|8:C
23:9|38:4|12:9|10:C|2:9|2:4|5:9|16:A|4:9|3:C|1:A|4:C
24:9|38:4|11:9|9:C|2:9|2:4|9:9|12:A|4:9|3:C|3:A|3:C
24:9|38:4|12:9|7:C|2:9|2:4|11:9|10:A|4:9|4:C|3:A|3:C
24:9|38:4|12:9|6:C|2:9|3:4|12:9|6:A|7:9|5:A|1:C|1:A|3:C
23:9|39:4|12:9|5:C|3:9|2:4|26:9|7:A|3:C
23:9|38:4|14:9|3:C|3:9|2:4|2:9|1:A|23:9|8:A|3:C
23:9|2:4|1:9|34:4|15:9|3:C|2:9|2:4|4:9|1:A|21:9|9:A|3:C
24:9|35:4|14:9|1:C|5:9|2:4|2:9|1:C|2:9|1:A|21:9|1:C|11:A
2:4|22:9|36:4|17:9|3:4|2:9|1:C|3:9|1:A|21:9|1:C|1:9|10:A
2:9|1:4|21:9|1:4|1:9|33:4|17:9|3:4|2:9|1:C|28:9|10:A
1:9|1:4|24:9|32:4|17:9|3:4|33:9|9:A
2:4|1:9|2:4|24:9|27:4|17:9|4:4|36:9|7:A
10:4|21:9|25:4|16:9|5:4|1:9|1:C|5:A|4:9|1:A|25:9|6:A
1:9|12:4|19:9|19:4|20:9|4:4|2:9|1:C|1:9|13:A|23:9|5:A
1:9|13:4|18:9|17:4|2:9|1:4|18:9|4:4|5:9|13:A|26:9|2:A
1:9|16:4|17:9|12:4|1:9|1:4|21:9|4:4|3:9|1:A|1:9|10:A|1:9|3:A|26:9|1:A|1:9
2:9|24:4|8:9|9:4|2:9|1:4|22:9|2:4|4:9|1:C|2:A|1:9|13:A|29:9
3:9|29:4|2:9|4:4|30:9|1:4|3:9|17:A|31:9
5:9|33:4|2:9|1:4|30:9|17:A|32:9
6:9|43:4|20:9|18:A|33:9
7:9|44:4|15:9|20:A|34:9
8:9|45:4|11:9|20:A|36:9
10:9|46:4|4:9|22:A|18:9|1:A|19:9
12:9|1:4|1:9|43:4|3:9|22:A|9:9|2:A|3:9|4:A|20:9
15:9|41:4|4:9|20:A|8:9|5:A|3:9|4:A|20:9
18:9|36:4|3:9|22:A|9:9|13:A|19:9
20:9|31:4|4:9|20:A|9:9|17:A|19:9
24:9|25:4|3:9|50:A|18:9
30:9|15:4|5:9|49:A|21:9
21:9|3:A|25:9|47:A|24:9
21:9|12:A|13:9|50:A|24:9
19:9|1:A|2:9|74:A|24:9
18:9|78:A|24:9
17:9|77:A|26:9
17:9|78:A|25:9
17:9|78:A|25:9
17:9|79:A|24:9
15:9|81:A|24:9
17:9|79:A|24:9
20:9|76:A|24:9
20:9|75:A|25:9
20:9|76:A|24:9
20:9|75:A|25:9
17:9|1:A|1:9|3:A|2:9|70:A|26:9
18:9|1:A|4:9|69:A|28:9
21:9|1:A|2:9|68:A|28:9
21:9|70:A|29:9
22:9|69:A|29:9
23:9|67:A|30:9
24:9|66:A|30:9
25:9|65:A|30:9
25:9|64:A|31:9
25:9|64:A|31:9
30:9|58:A|32:9
30:9|57:A|33:9
34:9|51:A|35:9
35:9|49:A|36:9
38:9|44:A|38:9
1:4|38:9|42:A|39:9
2:4|38:9|38:A|42:9
3:4|41:9|33:A|43:9
7:4|38:9|31:A|44:9
1:4|1:6|6:4|39:9|27:A|46:9
1:4|2:6|4:4|45:9|19:A|49:9
1:2|2:4|1:6|4:4|112:9
2:2|7:4|111:9
3:2|2:4|1:6|4:4|110:9
4:2|1:4|2:6|4:4|108:9|1:C
5:2|6:4|107:9|2:C
6:2|6:4|105:9|3:C
7:2|5:4|104:9|3:C|1:9
]] } }
BOOT.K800_FRAMES[4] = { w = 120, h = 160, rle = { [[
4:9|1:B|19:D|16:A|7:9|35:A|36:C|2:9
2:9|2:A|20:D|16:A|7:9|35:A|37:C|1:A
1:9|1:A|22:D|16:A|7:9|36:A|37:C
1:A|9:D|5:F|10:D|15:A|7:9|37:A|36:C
8:D|12:F|6:D|14:A|7:9|24:A|1:C|2:A|2:C|8:A|36:C
7:D|15:F|4:D|14:A|7:9|25:A|1:F|1:A|10:C|2:A|4:C|1:F|1:C|1:F|27:C
5:D|18:F|3:D|14:A|7:9|1:A|2:9|12:A|2:D|9:A|1:F|2:A|13:C|9:F|22:C
3:D|20:F|3:D|15:A|6:9|1:A|1:9|14:A|4:D|7:A|1:F|1:A|1:C|6:E|5:C|10:F|22:C
2:D|22:F|2:D|14:A|10:9|14:A|4:D|7:A|1:F|1:C|8:E|4:C|10:F|21:C
24:F|2:D|14:A|9:9|14:A|9:D|3:A|3:F|8:E|4:C|12:F|18:C
24:F|2:D|14:A|10:9|12:A|3:D|1:A|6:D|4:A|3:F|8:E|3:C|13:F|17:C
25:F|1:D|14:A|10:9|15:A|8:D|4:A|4:F|7:E|2:C|1:A|1:F|1:C|13:F|14:C
25:F|2:D|13:A|10:9|16:A|2:D|1:A|5:D|3:A|1:E|1:F|1:E|2:F|7:E|4:C|15:F|12:C
25:F|2:D|14:A|9:9|15:A|3:D|1:A|6:D|3:A|2:F|1:E|1:F|8:E|3:C|16:F|11:C
26:F|1:D|13:A|9:9|13:A|3:D|1:A|1:D|3:A|5:D|4:A|4:F|6:E|1:F|1:E|3:C|17:F|9:C
26:F|2:D|18:A|3:9|13:A|13:D|5:A|3:F|6:E|2:F|1:E|2:C|19:F|7:C
26:F|2:D|34:A|10:D|1:E|3:D|4:A|4:F|3:E|1:F|6:E|1:C|20:F|5:C
26:F|4:D|10:A|1:9|20:A|11:D|2:E|1:A|1:D|5:A|3:F|4:E|1:F|5:E|2:C|20:F|4:C
26:F|4:D|11:A|1:9|18:A|12:D|3:E|7:A|5:F|8:E|2:C|20:F|3:C
27:F|3:D|30:A|9:D|1:E|3:D|2:E|2:D|5:A|5:F|8:E|3:C|22:F
29:F|1:D|30:A|9:D|2:E|1:D|3:E|3:D|5:A|4:F|9:E|2:C|22:F
29:F|2:D|30:A|8:D|5:E|5:D|4:A|4:F|10:E|2:C|21:F
29:F|4:D|28:A|7:D|1:F|1:D|4:E|2:D|1:E|2:D|5:A|4:F|9:E|3:C|20:F
30:F|3:D|28:A|4:D|5:F|4:E|2:D|1:E|2:D|5:A|4:F|10:E|1:C|1:A|20:F
31:F|2:C|27:A|4:D|1:F|1:D|1:F|1:D|2:F|5:E|4:D|5:A|1:E|3:F|1:E|2:F|6:E|3:A|20:F
32:F|2:C|25:A|4:D|7:F|5:E|5:D|5:A|2:F|2:E|2:F|7:E|2:A|1:E|19:F
33:F|2:C|23:A|5:D|7:F|5:E|5:D|6:A|2:F|1:E|2:F|7:E|3:A|1:E|18:F
33:F|3:C|21:A|5:D|8:F|6:E|4:D|6:A|2:F|1:E|1:F|9:E|2:A|1:E|18:F
33:F|4:C|19:A|6:D|10:F|3:E|5:D|6:A|3:F|11:E|2:A|1:E|17:F
33:F|6:C|17:A|6:D|10:F|2:E|6:D|7:A|2:F|11:E|2:A|1:E|17:F
34:F|7:C|14:A|3:C|1:D|13:F|1:E|8:D|4:A|1:9|1:A|2:F|11:E|3:A|1:E|16:F
35:F|8:C|7:A|7:C|16:F|7:D|5:A|1:9|2:A|2:F|11:E|2:A|1:E|16:F
35:F|18:C|20:F|7:D|5:A|2:9|1:A|3:F|12:E|1:A|16:F
35:F|1:C|1:F|15:C|21:F|7:D|4:A|3:9|2:A|2:F|12:E|1:A|1:E|15:F
37:F|14:C|22:F|7:D|4:A|4:9|1:A|2:F|11:E|1:C|1:A|2:E|14:F
39:F|11:C|22:F|8:D|4:A|4:9|1:A|2:F|11:E|1:C|1:A|2:E|14:F
38:F|11:C|24:F|6:D|5:A|4:9|1:A|2:F|11:E|1:C|2:A|1:E|14:F
39:F|9:C|25:F|6:D|5:A|5:9|1:A|1:F|11:E|3:A|1:E|14:F
42:F|5:C|25:F|6:D|6:A|5:9|1:A|1:F|11:E|3:A|1:E|14:F
73:F|4:D|7:A|5:9|1:A|1:F|11:E|4:A|1:E|13:F
72:F|4:D|8:A|5:9|1:A|1:F|11:E|4:A|1:E|13:F
73:F|3:D|8:A|5:9|1:A|1:F|12:E|3:A|1:E|13:F
72:F|3:D|9:A|6:9|1:F|12:E|1:C|2:A|1:E|13:F
72:F|3:D|9:A|6:9|1:A|12:E|1:C|3:A|13:F
72:F|3:D|9:A|6:9|1:A|13:E|1:C|2:A|1:E|2:F|2:E|8:F
72:F|3:D|9:A|6:9|1:A|13:E|1:C|2:A|1:E|3:F|1:E|8:F
72:F|2:D|10:A|6:9|1:A|13:E|1:C|2:A|1:E|3:F|1:E|8:F
72:F|2:D|11:A|5:9|1:A|13:E|1:C|2:A|1:E|12:F
71:F|3:D|11:A|5:9|1:A|14:E|2:A|1:E|2:F|2:E|8:F
71:F|3:D|11:A|5:9|1:A|14:E|2:A|1:E|12:F
72:F|2:D|11:A|5:9|1:A|1:F|13:E|2:A|2:E|1:F|4:E|1:F|3:E|2:F
72:F|2:D|12:A|4:9|1:A|1:F|14:E|1:A|2:E|1:F|4:E|1:F|3:E|2:F
72:F|2:D|12:A|4:9|1:A|1:F|14:E|1:A|2:E|1:F|8:E|2:F
72:F|3:D|11:A|4:9|1:A|1:F|14:E|1:A|2:E|1:F|8:E|2:F
28:F|2:E|42:F|3:D|12:A|3:9|1:A|15:E|1:A|2:E|1:F|8:E|2:F
24:F|2:E|2:F|3:E|41:F|4:D|12:A|2:9|1:A|15:E|1:A|1:E|2:F|9:E|1:F
24:F|4:E|6:F|5:E|33:F|4:D|12:A|1:9|2:A|15:E|1:A|1:E|1:F|10:E|1:F
24:F|16:E|32:F|6:D|10:A|1:9|1:A|1:C|15:E|1:A|1:E|1:F|11:E
23:F|18:E|32:F|12:D|3:A|1:9|1:A|1:F|15:E|1:A|1:E|1:F|11:E
18:F|2:E|4:F|18:E|32:F|11:D|3:A|1:9|1:A|1:F|17:E|1:F|11:E
16:F|28:E|30:F|11:D|3:A|1:9|1:A|1:F|17:E|1:F|11:E
15:F|28:E|31:F|11:D|5:A|1:F|17:E|1:F|11:E
10:F|3:E|2:F|30:E|30:F|1:D|3:F|6:D|5:A|1:F|17:E|1:F|11:E
10:F|38:E|32:F|5:D|4:A|1:C|1:F|16:E|2:F|11:E
6:F|37:E|1:F|1:E|2:F|1:E|1:F|3:E|28:F|1:E|1:F|1:E|3:D|3:A|19:E|1:F|11:E
5:F|42:E|1:F|5:E|31:F|2:D|2:A|19:E|2:F|11:E
3:F|39:E|5:F|6:E|26:F|2:E|3:F|1:D|3:A|19:E|1:F|12:E
2:F|50:E|25:F|7:E|1:D|3:A|19:E|1:F|12:E
53:E|1:F|1:E|21:F|8:E|1:D|3:A|32:E
54:E|2:F|1:E|19:F|8:E|4:A|32:E
49:E|1:A|8:E|19:F|7:E|4:A|1:F|31:E
47:E|4:A|7:E|21:F|3:E|1:F|1:E|3:A|33:E
30:E|23:A|8:E|19:F|2:E|1:F|4:A|33:E
25:E|28:A|9:E|18:F|3:E|3:A|34:E
17:E|37:A|13:E|1:F|1:E|11:F|3:E|3:A|34:E
12:E|1:A|3:E|38:A|15:E|11:F|2:E|4:A|34:E
1:F|11:E|43:A|18:E|5:F|1:E|1:F|2:E|3:A|35:E
2:F|9:E|46:A|17:E|6:F|2:E|3:A|35:E
11:E|46:A|19:E|2:F|3:E|3:A|36:E
11:E|47:A|18:E|1:F|4:E|3:A|36:E
11:E|21:A|1:9|1:A|6:9|18:A|16:E|3:F|3:E|4:A|36:E
10:E|17:A|16:9|16:A|15:E|2:F|3:E|4:A|37:E
11:E|13:A|22:9|13:A|19:E|5:A|37:E
11:E|12:A|24:9|12:A|19:E|4:A|38:E
11:E|11:A|26:9|10:A|19:E|4:A|39:E
12:E|9:A|28:9|10:A|18:E|4:A|39:E
11:E|10:A|28:9|8:A|19:E|4:A|40:E
11:E|10:A|28:9|9:A|17:E|5:A|40:E
11:E|10:A|10:9|7:4|11:9|9:A|16:E|5:A|41:E
11:E|10:A|9:9|9:4|10:9|10:A|14:E|6:A|41:E
11:E|9:A|5:9|1:4|3:9|11:4|9:9|10:A|13:E|5:A|43:E
1:D|10:E|10:A|4:9|2:4|2:9|12:4|8:9|10:A|12:E|5:A|44:E
4:D|6:E|1:D|10:A|4:9|16:4|7:9|12:A|10:E|6:A|18:E|2:A|24:E
8:D|2:E|1:D|10:A|4:9|15:4|7:9|14:A|9:E|5:A|18:E|2:A|25:E
8:D|2:E|1:D|10:A|6:9|15:4|5:9|11:A|1:E|2:A|6:E|7:A|18:E|2:A|26:E
5:A|3:D|1:E|2:D|10:A|6:9|14:4|5:9|10:A|1:D|8:E|9:A|46:E
4:A|1:D|2:A|3:D|12:A|7:9|10:4|6:9|10:A|2:D|6:E|9:A|18:E|2:A|28:E
23:A|7:9|6:4|8:9|10:A|3:D|4:E|10:A|19:E|2:A|28:E
24:A|18:9|9:A|7:D|1:E|11:A|19:E|2:A|29:E
25:A|16:9|8:A|1:D|1:A|7:D|11:A|20:E|1:A|30:E
27:A|12:9|9:A|2:D|4:A|2:D|12:A|52:E
46:A|12:D|9:A|53:E
46:A|11:D|4:A|1:9|4:A|19:E|1:A|34:E
46:A|2:D|1:A|1:D|2:A|2:D|6:A|2:9|2:A|1:D|20:E|1:A|34:E
59:A|2:9|2:A|1:D|56:E
58:A|2:9|1:A|2:D|57:E
58:A|1:9|1:A|2:D|58:E
15:A|1:9|43:A|2:D|59:E
9:A|15:9|33:A|3:D|60:E
9:A|22:9|5:A|1:9|5:A|6:9|8:A|3:D|61:E
6:A|1:9|2:A|41:9|2:A|1:B|5:D|62:E
1:D|9:A|31:9|4:4|5:9|2:A|7:D|4:E|3:D|54:E
2:D|9:A|13:9|1:4|7:9|1:4|7:9|5:4|3:9|2:A|16:D|54:E
2:D|10:A|12:9|19:4|3:9|2:A|20:D|52:E
2:D|15:A|11:9|2:4|1:9|7:4|5:9|3:A|1:B|23:D|50:E
3:D|3:A|7:B|8:A|18:9|3:A|1:B|2:A|25:D|50:E
3:D|4:A|13:B|20:A|1:B|30:D|49:E
3:D|4:A|9:B|1:D|2:B|7:D|14:B|31:D|49:E
4:D|4:A|1:D|9:B|54:D|48:E
5:D|2:A|2:D|9:B|54:D|48:E
7:D|1:A|2:D|7:B|57:D|46:E
7:D|2:A|1:D|7:B|58:D|40:E|4:A|1:E
12:D|6:B|58:D|39:E|4:A|1:E
8:D|3:A|3:D|3:B|60:D|38:E|4:A|1:E
1:A|9:D|1:A|5:D|2:B|60:D|38:E|3:A|1:E
2:A|8:D|3:A|65:D|37:E|5:A
2:A|77:D|31:E|2:A|1:E|7:A
3:A|10:D|2:A|66:D|30:E|9:A
3:A|78:D|30:E|9:A
4:A|12:D|1:A|64:D|30:E|9:A
5:A|11:D|1:A|64:D|29:E|10:A
6:A|75:D|29:E|10:A
7:A|75:D|28:E|10:A
8:A|75:D|26:E|11:A
10:A|74:D|25:E|11:A
11:A|74:D|24:E|11:A
12:A|73:D|23:E|12:A
10:A|2:D|1:E|73:D|22:E|12:A
10:A|2:D|1:A|73:D|21:E|13:A
10:A|2:D|1:A|72:D|22:E|13:A
10:A|76:D|17:E|2:A|1:E|14:A
11:A|1:E|1:A|1:D|2:A|70:D|16:E|18:A
17:A|1:E|67:D|17:E|1:A|1:E|16:A
18:A|1:D|1:E|63:D|18:E|19:A
18:A|1:D|1:A|1:D|2:E|60:D|18:E|19:A
17:A|2:D|1:A|1:D|3:E|57:D|20:E|19:A
18:A|4:D|4:E|6:D|1:E|47:D|20:E|20:A
17:A|1:E|4:D|6:E|4:D|1:E|47:D|20:E|20:A
18:A|1:E|1:D|2:E|1:D|6:E|3:D|1:E|46:D|21:E|20:A
21:A|10:E|7:D|2:E|38:D|21:E|21:A
23:A|10:E|5:D|6:E|31:D|22:E|23:A
24:A|11:E|4:D|8:E|28:D|21:E|24:A
2:9|24:A|10:E|6:D|6:E|1:D|2:E|1:D|3:E|1:D|39:E|25:A
2:9|25:A|12:E|4:D|52:E|25:A
4:9|26:A|16:E|6:D|25:E|1:D|15:E|27:A
5:9|27:A|15:E|1:D|2:E|3:D|3:E|3:D|32:E|29:A
1:4|4:9|28:A|56:E|31:A
2:4|4:9|29:A|54:E|31:A
2:4|4:9|30:A|52:E|32:A
3:4|3:9|31:A|50:E|33:A
]] } }
BOOT.K800_FRAMES[5] = { w = 120, h = 160, rle = { [[
5:4|1:9|4:B|4:D|15:B|22:9|1:B|1:9|2:B|4:D|45:F|16:C
5:4|5:B|1:D|2:B|3:D|13:B|22:9|1:B|2:9|3:B|2:D|45:F|16:C
2:4|1:9|3:B|1:D|1:B|3:D|2:B|5:D|10:B|24:9|2:B|1:9|1:B|1:A|1:B|2:D|46:F|14:C
1:4|1:9|4:B|12:D|5:B|1:9|4:B|24:9|1:B|4:9|2:A|2:D|9:F|2:E|38:F|1:C|1:F|8:C
3:B|14:D|11:B|24:9|1:B|1:9|2:B|2:9|1:A|1:B|1:A|1:D|6:F|6:E|37:F|9:C
2:B|15:D|11:B|26:9|5:B|4:A|7:F|6:E|38:F|6:C
1:B|3:D|5:F|9:D|11:B|21:9|8:B|4:A|1:B|1:D|7:F|6:E|39:F|4:C
3:D|11:F|4:D|11:B|21:9|10:B|4:A|1:D|5:F|8:E|38:F|4:C
1:D|13:F|4:D|11:B|20:9|1:B|1:9|12:B|2:A|1:D|4:F|8:E|38:F|4:C
15:F|4:D|9:B|1:9|1:B|18:9|1:B|1:9|14:B|2:A|1:D|5:F|5:E|1:F|1:E|41:F
15:F|4:D|9:B|20:9|1:B|1:9|6:B|5:D|4:B|1:A|1:B|1:A|5:F|4:E|43:F
16:F|3:D|8:B|22:9|6:B|8:D|2:B|3:A|1:D|4:F|4:E|3:F|2:E|38:F
17:F|3:D|8:B|21:9|5:B|6:D|7:B|2:A|1:D|6:F|2:E|2:F|4:E|36:F
18:F|2:D|8:B|21:9|6:B|6:D|7:B|2:A|8:F|6:E|36:F
18:F|3:D|7:B|21:9|5:B|9:D|2:B|1:D|3:B|2:A|7:F|7:E|35:F
18:F|3:D|7:B|21:9|5:B|13:D|2:B|2:A|1:D|9:F|4:E|35:F
19:F|3:D|6:B|21:9|5:B|14:D|4:A|1:D|8:F|6:E|33:F
19:F|3:D|7:B|19:9|6:B|14:D|1:B|4:A|10:F|4:E|33:F
19:F|3:D|7:B|19:9|2:B|2:A|2:B|7:D|2:E|6:D|1:B|3:A|1:D|9:F|5:E|32:F
19:F|3:D|8:B|17:9|3:B|1:A|4:B|7:D|2:E|5:D|1:B|4:A|9:F|6:E|31:F
20:F|3:D|7:B|15:9|1:A|1:9|3:B|1:A|3:B|6:D|1:E|1:D|1:E|7:D|1:B|4:A|8:F|1:E|2:F|4:E|30:F
20:F|4:D|8:B|13:9|1:A|1:9|2:B|2:A|3:B|5:D|1:F|1:D|1:F|8:D|2:B|3:A|1:D|10:F|4:E|30:F
21:F|4:D|7:B|14:9|8:B|5:D|4:F|8:D|5:A|9:F|6:E|29:F
21:F|5:D|9:B|1:9|1:B|8:9|8:B|5:D|5:F|8:D|2:B|3:A|1:D|8:F|1:E|1:F|4:E|29:F
22:F|5:D|10:B|8:9|7:B|6:D|5:F|8:D|3:B|1:9|2:A|10:F|5:E|28:F
23:F|4:D|25:B|6:D|5:F|1:E|8:D|2:B|1:9|2:A|1:D|10:F|4:E|28:F
24:F|4:D|23:B|4:D|8:F|2:E|7:D|2:A|2:9|2:A|10:F|5:E|27:F
25:F|3:D|1:C|20:B|5:D|9:F|2:E|7:D|1:B|1:A|2:9|2:A|1:D|10:F|4:E|27:F
26:F|3:D|20:B|4:D|10:F|3:E|5:D|1:B|1:A|1:B|2:9|3:A|10:F|4:E|27:F
27:F|3:D|2:C|16:B|5:D|10:F|3:E|5:D|1:B|1:A|3:9|1:A|1:9|1:A|10:F|5:E|26:F
29:F|4:D|1:C|13:B|6:D|10:F|1:E|2:F|4:D|2:B|1:A|5:9|1:A|1:D|10:F|4:E|26:F
29:F|9:D|4:C|1:B|2:C|2:B|5:D|13:F|5:D|2:B|1:A|1:B|5:9|1:A|10:F|5:E|25:F
33:F|7:D|3:C|7:D|14:F|6:D|4:B|5:9|1:A|11:F|5:E|24:F
36:F|11:D|17:F|6:D|4:B|6:9|1:A|10:F|5:E|24:F
39:F|1:D|24:F|5:D|5:B|6:9|1:A|10:F|5:E|24:F
63:F|5:D|3:B|1:A|1:B|7:9|1:A|11:F|4:E|24:F
63:F|3:D|1:A|3:B|2:A|1:B|7:9|1:A|11:F|4:E|24:F
63:F|2:D|1:A|3:B|3:A|1:B|8:9|1:C|10:F|4:E|24:F
63:F|2:D|1:A|3:B|3:A|1:B|5:9|2:4|1:9|1:A|10:F|5:E|23:F
63:F|2:D|1:A|2:B|3:A|2:B|5:9|2:4|1:9|1:A|10:F|5:E|23:F
63:F|1:D|2:A|1:B|4:A|1:B|6:9|2:4|1:9|1:A|3:F|1:E|6:F|5:E|23:F
63:F|1:D|2:A|1:B|3:A|2:B|5:9|3:4|1:9|1:A|1:D|2:F|1:E|6:F|5:E|23:F
62:F|2:D|6:A|2:B|6:9|2:4|2:9|1:D|8:F|7:E|3:F|1:E|18:F
62:F|2:D|6:A|8:9|3:4|1:9|1:A|9:F|6:E|3:F|3:E|16:F
62:F|2:D|6:A|8:9|3:4|1:9|1:A|9:F|6:E|2:F|10:E|10:F
62:F|2:D|7:A|7:9|3:4|1:9|1:A|10:F|5:E|2:F|6:E|14:F
62:F|2:D|7:A|7:9|3:4|1:9|1:A|10:F|5:E|2:F|10:E|10:F
62:F|2:D|8:A|6:9|3:4|1:9|1:A|9:F|6:E|2:F|10:E|10:F
62:F|2:D|8:A|6:9|3:4|1:9|1:A|8:F|1:E|2:F|4:E|2:F|10:E|10:F
62:F|2:D|8:A|6:9|3:4|1:9|1:A|6:F|1:E|1:F|1:E|2:F|4:E|2:F|10:E|10:F
30:F|1:E|32:F|1:D|9:A|6:9|2:4|1:9|1:A|3:F|12:E|2:F|12:E|8:F
63:F|1:D|9:A|9:9|1:A|3:F|12:E|2:F|12:E|8:F
63:F|1:D|11:A|7:9|1:A|3:F|12:E|2:F|12:E|8:F
63:F|1:D|12:A|6:9|1:A|5:F|10:E|2:F|12:E|8:F
63:F|1:D|13:A|5:9|1:A|7:F|8:E|2:F|11:E|9:F
63:F|1:D|14:A|4:9|1:B|8:F|7:E|2:F|11:E|5:F|1:E|3:F
63:F|2:D|11:A|1:B|5:9|1:C|9:F|6:E|2:F|10:E|1:F|4:E|5:F
30:F|1:E|33:F|2:D|12:A|3:9|1:A|11:F|5:E|2:F|15:E|1:F|1:E|3:F
27:F|5:E|33:F|1:D|5:A|2:B|6:A|2:9|1:A|12:F|4:E|2:F|17:E|3:F
24:F|8:E|9:F|3:E|21:F|2:D|3:A|4:B|5:A|2:9|1:A|3:F|2:E|7:F|5:E|1:F|17:E|3:F
24:F|1:E|1:F|7:E|6:F|6:E|21:F|2:D|5:A|3:B|3:A|2:9|1:A|1:E|2:F|8:E|1:F|20:E|1:F|2:E|3:F
26:F|7:E|6:F|6:E|21:F|5:D|3:A|3:B|2:A|1:9|2:A|3:F|29:E|6:F
27:F|5:E|6:F|7:E|22:F|9:D|1:B|2:A|1:9|2:A|3:F|12:E|1:F|16:E|6:F
22:F|2:E|2:F|6:E|6:F|8:E|23:F|7:D|1:B|2:A|1:9|1:A|1:D|3:F|30:E|1:F|3:E|1:F
21:F|13:E|3:F|10:E|27:F|2:D|5:A|3:F|36:E
21:F|25:E|24:F|4:E|2:D|5:A|1:E|2:F|36:E
21:F|27:E|23:F|4:E|1:D|5:A|2:F|37:E
15:F|32:E|1:F|1:E|24:F|2:E|1:D|4:A|1:E|2:F|37:E
12:F|27:E|1:A|10:E|23:F|2:E|1:D|4:A|2:F|38:E
10:F|29:E|2:A|10:E|23:F|1:E|1:D|4:A|1:F|39:E
6:F|32:E|4:A|10:E|22:F|1:D|4:A|1:D|1:F|39:E
1:F|29:E|1:A|7:E|3:A|11:E|22:F|1:D|4:A|1:F|39:E|1:F
25:E|9:A|3:E|5:A|16:E|1:F|1:E|14:F|1:D|3:A|1:D|1:F|40:E
15:E|1:D|1:E|2:D|3:E|2:D|18:A|19:E|12:F|1:E|1:D|3:A|2:F|40:E
15:E|6:D|22:A|19:E|7:F|1:E|2:F|1:E|1:D|4:A|1:F|41:E
11:E|1:D|1:E|3:D|28:A|1:D|17:E|10:F|1:D|4:A|43:E
8:E|8:D|29:A|1:D|17:E|9:F|1:D|4:A|43:E
9:E|7:D|30:A|2:D|16:E|7:F|1:E|1:D|3:A|44:E
8:E|6:D|32:A|3:D|15:E|1:F|1:E|5:F|1:D|4:A|44:E
7:E|5:D|18:A|3:9|13:A|3:D|16:E|4:F|2:E|1:D|3:A|45:E
7:E|4:D|10:A|15:9|11:A|2:D|5:E|1:F|10:E|4:F|1:E|1:D|4:A|45:E
6:E|5:D|6:A|12:9|3:4|6:9|7:A|4:D|20:E|1:D|4:A|46:E
6:E|4:D|6:A|8:9|10:4|6:9|6:A|4:D|18:E|2:D|4:A|46:E
5:E|4:D|7:A|4:9|16:4|4:9|6:A|4:D|18:E|1:D|4:A|47:E
4:E|5:D|6:A|3:9|19:4|4:9|5:A|4:D|17:E|1:D|5:A|47:E
1:D|3:E|5:D|2:A|1:B|3:A|3:9|20:4|3:9|5:A|4:D|17:E|5:A|48:E
3:D|1:E|5:D|2:A|1:B|3:A|2:9|21:4|3:9|5:A|5:D|14:E|1:D|5:A|49:E
2:D|2:E|5:D|1:A|2:B|1:A|1:B|4:9|20:4|3:9|4:A|5:D|15:E|1:D|5:A|49:E
8:D|2:A|2:B|2:A|3:9|21:4|2:9|5:A|5:D|14:E|1:D|5:A|50:E
9:D|3:B|1:A|4:9|21:4|2:9|5:A|5:D|13:E|1:D|5:A|51:E
9:D|3:B|1:A|1:B|4:9|20:4|2:9|2:A|1:B|1:A|5:D|13:E|1:D|5:A|1:D|51:E
10:D|2:B|1:A|1:B|3:9|21:4|2:9|1:B|1:A|1:B|1:A|5:D|4:E|1:D|6:E|2:D|5:A|1:D|52:E
9:D|1:A|3:B|1:A|4:9|19:4|2:9|1:B|1:A|2:B|1:A|5:D|10:E|2:D|6:A|53:E
9:D|1:A|3:B|2:A|3:9|18:4|3:9|3:A|1:B|1:A|6:D|3:E|1:D|2:E|4:D|3:A|1:9|2:A|54:E
9:D|2:A|2:B|2:A|1:B|3:9|16:4|3:9|1:B|1:A|2:B|9:D|1:E|2:D|1:E|3:D|3:A|2:9|2:A|55:E
8:D|3:A|3:B|2:A|1:B|4:9|12:4|5:9|3:B|10:D|3:E|3:D|3:A|3:9|1:A|1:D|55:E
11:A|3:B|2:A|1:B|6:9|9:4|3:9|5:B|10:D|1:E|5:D|3:A|3:9|1:A|1:D|56:E
1:A|5:B|5:A|4:B|2:A|2:B|16:9|3:B|15:D|4:A|4:9|1:A|1:D|57:E
1:A|1:B|2:A|4:B|3:A|5:B|2:A|2:B|12:9|5:B|14:D|5:A|4:9|1:A|2:D|57:E
11:A|4:B|3:A|5:B|9:9|4:B|14:D|5:A|3:9|1:A|1:B|2:D|58:E
1:B|25:A|5:B|3:A|3:B|12:D|3:A|5:9|1:A|1:B|2:D|59:E
2:9|1:A|1:9|24:A|3:B|1:A|10:B|5:D|2:B|3:A|5:9|1:A|2:D|60:E
7:9|1:B|4:A|3:B|18:A|14:B|3:A|1:B|4:9|1:A|1:B|3:D|60:E
14:9|1:B|34:A|3:9|3:B|5:D|1:E|1:D|58:E
16:9|12:A|11:B|5:A|9:B|12:D|55:E
20:9|1:A|1:9|6:A|2:B|16:9|6:B|13:D|55:E
6:9|2:4|13:9|1:A|24:9|5:B|16:D|53:E
5:9|9:4|24:9|4:4|3:9|5:B|18:D|52:E
2:B|5:9|36:4|1:9|6:B|19:D|51:E
2:B|6:9|34:4|1:9|7:B|20:D|50:E
7:B|2:9|30:4|3:9|8:B|21:D|49:E
8:B|3:9|26:4|1:9|14:B|23:D|45:E
11:B|2:9|3:4|1:9|13:4|5:9|18:B|22:D|45:E
15:B|5:9|7:4|4:9|22:B|26:D|41:E
51:B|30:D|39:E
50:B|33:D|37:E
48:B|42:D|30:E
46:B|46:D|28:E
40:B|54:D|26:E
39:B|55:D|26:E
39:B|57:D|24:E
38:B|59:D|23:E
1:B|1:D|37:B|59:D|22:E
39:B|60:D|21:E
40:B|60:D|20:E
1:D|39:B|60:D|20:E
41:B|60:D|19:E
1:B|1:D|41:B|58:D|19:E
43:B|58:D|19:E
2:D|1:B|2:D|38:B|57:D|20:E
8:D|35:B|57:D|20:E
9:D|35:B|56:D|20:E
11:D|1:B|1:D|31:B|56:D|20:E
12:D|33:B|1:D|2:B|2:D|1:B|50:D|19:E
13:D|39:B|50:D|6:E|1:D|11:E
15:D|37:B|50:D|6:E|1:D|11:E
15:D|38:B|48:D|7:E|2:D|10:E
16:D|38:B|20:D|1:B|27:D|5:E|2:D|11:E
18:D|1:B|2:D|37:B|3:D|7:B|34:D|5:E|2:D|11:E
21:D|37:B|1:D|17:B|26:D|5:E|2:D|11:E
22:D|55:B|27:D|3:E|1:D|12:E
23:D|54:B|31:D|11:E|1:A
1:A|23:D|52:B|28:D|1:E|3:D|11:E|1:A
1:A|24:D|50:B|31:D|12:E|2:A
2:A|25:D|47:B|32:D|14:E
4:A|26:D|44:B|34:D|12:E
5:A|29:D|38:B|1:D|1:B|35:D|10:E|1:A
7:A|29:D|38:B|33:D|12:E|1:A
7:A|33:D|33:B|31:D|15:E|1:A
9:A|33:D|30:B|32:D|15:E|1:A
9:A|34:D|27:B|35:D|15:E
10:A|33:D|2:B|60:D|13:E|1:A|1:E
12:A|94:D|10:E|4:A
13:A|91:D|10:E|6:A
14:A|89:D|10:E|7:A
15:A|88:D|7:E|10:A
17:A|85:D|6:E|12:A
17:A|88:D|2:E|13:A
2:9|16:A|87:D|1:E|14:A
3:9|15:A|86:D|2:E|14:A
]] } }
BOOT.K800_FRAMES[6] = { w = 120, h = 160, rle = { [[
2:9|4:3|18:B|21:3|9:B|2:D|64:F
2:9|3:3|19:B|21:3|9:B|2:D|64:F
4:3|21:B|19:3|11:B|4:D|61:F
2:3|8:B|2:D|13:B|19:3|13:B|4:D|59:F
8:B|6:D|13:B|1:3|1:B|16:3|13:B|4:D|58:F
3:B|12:D|14:B|15:3|16:B|2:D|58:F
1:B|15:D|14:B|1:3|1:B|10:3|19:B|2:D|57:F
16:D|15:B|12:3|19:B|3:D|55:F
16:D|19:B|5:3|23:B|3:D|54:F
16:D|19:B|5:3|24:B|2:D|54:F
3:D|6:F|8:D|18:B|1:3|2:9|2:3|25:B|1:D|54:F
9:F|8:D|18:B|1:3|2:9|2:3|26:B|1:D|53:F
11:F|6:D|17:B|1:9|6:3|14:B|1:D|10:B|2:D|52:F
11:F|7:D|16:B|1:9|6:3|12:B|6:D|8:B|2:D|51:F
13:F|5:D|14:B|10:9|11:B|8:D|7:B|2:D|50:F
13:F|5:D|14:B|10:9|10:B|11:D|6:B|2:D|49:F
15:F|3:D|14:B|9:9|11:B|12:D|6:B|2:D|48:F
15:F|4:D|13:B|9:9|11:B|13:D|6:B|1:D|48:F
16:F|3:D|16:B|5:9|12:B|14:D|6:B|1:D|47:F
16:F|3:D|16:B|6:9|11:B|15:D|5:B|2:D|46:F
17:F|3:D|18:B|2:9|12:B|15:D|6:B|1:D|46:F
17:F|3:D|13:B|8:9|11:B|15:D|7:B|1:D|45:F
18:F|3:D|12:B|1:9|1:B|6:9|11:B|16:D|6:B|1:D|45:F
18:F|4:D|14:B|5:9|10:B|17:D|7:B|1:D|44:F
19:F|3:D|30:B|17:D|6:B|1:D|44:F
19:F|5:D|28:B|17:D|7:B|44:F
20:F|4:D|28:B|17:D|7:B|1:D|43:F
20:F|4:D|26:B|7:D|1:F|1:D|2:F|8:D|8:B|1:D|42:F
21:F|6:D|22:B|7:D|3:F|1:D|3:F|6:D|8:B|1:D|42:F
22:F|5:D|21:B|7:D|8:F|6:D|6:B|1:9|2:B|42:F
21:F|8:D|18:B|7:D|7:F|1:D|1:F|6:D|5:B|2:9|2:B|1:D|41:F
22:F|1:D|1:F|1:D|1:F|5:D|14:B|7:D|9:F|8:D|6:B|2:9|1:B|1:D|41:F
24:F|11:D|5:B|10:D|11:F|8:D|5:B|3:9|2:B|1:D|40:F
25:F|22:D|14:F|7:D|6:B|4:9|1:B|1:D|40:F
27:F|16:D|18:F|7:D|6:B|4:9|1:B|1:D|40:F
30:F|10:D|20:F|8:D|6:B|4:9|2:B|40:F
30:F|12:D|18:F|6:D|7:B|6:9|1:B|1:D|39:F
32:F|7:D|21:F|6:D|6:B|7:9|1:B|1:D|39:F
59:F|6:D|7:B|7:9|1:B|1:A|39:F
59:F|6:D|7:B|7:9|1:B|1:A|39:F
59:F|5:D|7:B|9:9|1:B|1:D|38:F
59:F|4:D|8:B|9:9|1:B|1:D|38:F
59:F|4:D|7:B|10:9|1:B|1:D|38:F
59:F|4:D|7:B|10:9|1:B|1:D|38:F
59:F|3:D|8:B|10:9|1:B|1:D|38:F
59:F|3:D|8:B|10:9|1:B|1:D|38:F
59:F|3:D|8:B|10:9|1:B|1:D|38:F
59:F|3:D|8:B|10:9|1:B|1:D|38:F
59:F|4:D|7:B|10:9|1:B|1:D|38:F
59:F|4:D|7:B|10:9|1:B|1:D|38:F
59:F|2:D|9:B|10:9|1:B|1:D|38:F
59:F|2:D|10:B|9:9|1:B|1:D|38:F
59:F|2:D|11:B|8:9|1:B|1:D|38:F
59:F|2:D|12:B|7:9|1:B|1:D|38:F
59:F|2:D|13:B|6:9|1:B|1:D|38:F
59:F|3:D|13:B|5:9|1:B|1:D|38:F
59:F|3:D|16:B|2:9|1:B|1:D|38:F
59:F|4:D|15:B|2:9|1:B|1:D|38:F
60:F|3:D|15:B|1:9|2:B|1:D|38:F
62:F|2:D|17:B|39:F
62:F|5:D|14:B|39:F
62:F|10:D|8:B|1:D|39:F
64:F|11:D|5:B|1:D|39:F
38:F|1:E|25:F|11:D|5:B|1:D|39:F
35:F|4:E|26:F|10:D|4:B|1:A|40:F
35:F|6:E|25:F|9:D|4:B|1:D|40:F
34:F|8:E|28:F|5:D|4:B|1:D|6:F|2:E|32:F
33:F|10:E|28:F|4:D|4:B|6:F|3:E|5:F|1:E|1:F|1:E|24:F
23:F|1:E|3:F|3:E|2:F|11:E|29:F|3:D|3:B|1:A|6:F|1:E|1:F|9:E|24:F
20:F|24:E|28:F|2:D|4:B|1:D|4:F|13:E|24:F
21:F|14:E|3:D|8:E|26:F|3:D|3:B|1:D|4:F|16:E|21:F
10:F|5:D|19:E|5:D|7:E|2:F|1:E|23:F|2:D|3:B|1:D|4:F|17:E|21:F
7:F|33:D|6:E|3:F|1:E|22:F|2:D|3:B|1:D|4:F|20:E|18:F
6:F|36:D|5:E|3:F|2:E|20:F|2:D|2:B|1:A|1:E|3:F|25:E|14:F
5:F|20:D|2:A|15:D|5:E|5:F|2:E|17:F|2:D|3:B|1:D|1:F|1:E|1:F|27:E|1:F|1:E|11:F
2:F|21:D|7:A|13:D|5:E|23:F|2:D|2:B|1:A|1:D|1:F|32:E|10:F
1:E|17:D|16:A|1:D|2:A|7:D|5:E|4:F|1:E|14:F|1:E|1:F|2:D|3:A|1:D|35:E|5:F|1:E|3:F
16:D|1:A|3:B|18:A|7:D|4:E|4:F|1:E|16:F|1:D|1:A|1:B|2:A|1:D|1:F|35:E|1:F|6:E|1:F
15:D|17:B|6:A|8:D|4:E|3:F|2:E|13:F|1:E|2:D|2:B|2:A|1:D|44:E
13:D|22:B|5:A|8:D|2:E|3:F|3:E|10:F|1:E|1:F|3:D|2:B|1:A|1:D|45:E
12:D|25:B|3:A|8:D|1:F|2:E|3:F|3:E|8:F|1:E|2:F|2:D|3:B|1:D|46:E
11:D|11:B|10:9|7:B|2:A|7:D|3:E|3:F|5:E|1:F|2:E|1:F|2:E|2:F|2:D|3:B|1:A|1:D|46:E
10:D|8:B|16:9|6:B|2:A|6:D|3:E|3:F|1:E|1:F|3:E|2:F|1:E|1:F|1:E|1:F|1:E|3:D|3:B|1:A|47:E
10:D|5:B|8:9|7:3|5:9|7:B|6:D|3:E|2:F|10:E|1:F|2:E|2:D|1:A|2:B|1:A|1:D|47:E
9:D|5:B|4:9|2:4|11:3|5:9|6:B|6:D|4:E|2:F|8:E|1:F|2:E|2:D|4:B|1:D|1:E|1:F|46:E
8:D|6:B|3:9|1:4|14:3|4:9|6:B|6:D|4:E|2:F|7:E|1:F|3:E|2:D|3:B|1:A|1:D|1:F|47:E
8:D|6:B|1:9|2:4|15:3|5:9|5:B|6:D|15:E|3:D|4:B|1:D|49:E
8:D|5:B|2:9|1:4|17:3|4:9|5:B|5:D|12:E|1:F|2:E|3:D|4:B|2:D|49:E
8:D|5:B|2:9|1:4|17:3|4:9|5:B|5:D|13:E|1:F|3:D|4:B|1:A|1:D|50:E
8:D|5:B|3:9|17:3|1:4|3:9|4:B|6:D|13:E|3:D|5:B|1:D|51:E
9:D|4:B|3:9|18:3|1:4|1:9|5:B|7:D|11:E|3:D|5:B|1:D|52:E
9:D|5:B|2:9|17:3|1:4|2:9|4:B|9:D|8:E|5:D|4:B|1:A|1:D|52:E
9:D|5:B|1:3|2:9|15:3|4:9|4:B|8:D|8:E|4:D|3:B|1:9|2:B|1:D|53:E
8:D|7:B|19:3|5:B|9:D|3:E|1:D|3:E|4:D|3:B|1:9|2:B|1:D|54:E
9:D|6:B|17:3|6:B|20:D|2:B|2:9|2:B|1:D|55:E
9:D|8:B|14:3|7:B|19:D|2:B|3:9|1:B|1:D|56:E
9:D|9:B|12:3|7:B|18:D|3:B|3:9|2:B|1:D|56:E
6:D|3:B|1:D|10:B|8:3|9:B|16:D|4:B|3:9|1:B|2:D|57:E
4:D|5:B|1:D|26:B|16:D|4:B|3:9|1:B|3:D|57:E
34:B|15:D|6:B|3:9|1:B|3:D|58:E
32:B|15:D|7:B|2:9|3:B|4:D|57:E
31:B|15:D|5:B|4:9|2:B|8:D|55:E
30:B|14:D|6:B|1:9|5:B|10:D|54:E
55:B|14:D|51:E
54:B|17:D|49:E
41:B|6:9|6:B|20:D|47:E
6:B|3:9|28:B|7:9|7:B|24:D|45:E
2:B|2:9|3:B|1:3|5:9|9:B|2:9|4:B|13:9|1:4|1:9|7:B|28:D|42:E
4:3|4:9|3:3|3:9|3:B|18:9|5:3|1:4|1:3|7:B|35:D|36:E
11:3|1:9|3:3|2:9|11:4|13:3|9:B|37:D|33:E
1:B|39:3|13:B|1:D|2:B|32:D|32:E
2:B|36:3|21:B|30:D|1:E|1:D|29:E
2:B|33:3|25:B|34:D|26:E
6:B|1:3|1:B|24:3|29:B|35:D|24:E
17:B|10:3|36:B|33:D|24:E
65:B|33:D|3:E|1:D|18:E
67:B|33:D|1:E|2:D|17:E
68:B|36:D|16:E
68:B|38:D|14:E
70:B|36:D|14:E
71:B|36:D|13:E
72:B|36:D|12:E
73:B|36:D|11:E
74:B|35:D|11:E
75:B|37:D|8:E
76:B|36:D|8:E
77:B|35:D|8:E
79:B|34:D|3:E|3:D|1:E
1:D|79:B|34:D|2:E|4:D
1:D|79:B|34:D|1:E|5:D
2:D|77:B|41:D
2:D|78:B|40:D
1:B|2:D|77:B|40:D
1:B|3:D|75:B|41:D
4:D|75:B|41:D
5:D|74:B|41:D
6:D|79:B|35:D
1:D|1:B|5:D|78:B|2:D|1:B|32:D
1:A|1:B|6:D|80:B|32:D
1:A|8:D|79:B|32:D
1:A|1:B|8:D|78:B|32:D
2:A|8:D|78:B|32:D
2:A|10:D|75:B|33:D
2:A|11:D|74:B|33:D
3:A|12:D|72:B|33:D
3:A|13:D|70:B|34:D
3:A|17:D|65:B|35:D
4:A|15:D|65:B|36:D
5:A|15:D|65:B|35:D
7:A|15:D|62:B|36:D
8:A|17:D|58:B|37:D
9:A|18:D|55:B|38:D
11:A|17:D|52:B|40:D
12:A|18:D|50:B|40:D
12:A|19:D|48:B|41:D
14:A|20:D|42:B|44:D
14:A|24:D|37:B|45:D
17:A|22:D|1:B|2:D|34:B|44:D
1:B|16:A|26:D|10:B|1:D|14:B|2:D|2:B|48:D
2:B|16:A|25:D|25:B|2:D|3:B|47:D
]] } }
BOOT.K800_FRAMES[7] = { w = 120, h = 160, rle = { [[
3:B|49:3|9:B|3:D|56:F
2:B|50:3|11:B|1:D|56:F
1:B|53:3|10:B|2:D|54:F
55:3|11:B|2:D|52:F
8:3|2:B|1:3|1:B|45:3|12:B|51:F
3:3|13:B|42:3|12:B|1:D|49:F
1:3|16:B|43:3|11:B|2:D|47:F
17:B|44:3|11:B|2:D|46:F
4:B|5:D|9:B|44:3|12:B|1:D|45:F
1:B|10:D|8:B|44:3|12:B|1:D|44:F
12:D|8:B|44:3|12:B|1:D|43:F
13:D|8:B|43:3|13:B|1:D|42:F
8:F|6:D|7:B|43:3|4:B|1:D|9:B|1:D|41:F
9:F|6:D|6:B|44:3|3:B|1:D|10:B|1:D|40:F
10:F|6:D|5:B|42:3|8:B|4:D|5:B|1:D|39:F
11:F|5:D|6:B|33:3|16:B|5:D|5:B|1:D|38:F
11:F|6:D|5:B|32:3|16:B|7:D|5:B|1:D|37:F
11:F|6:D|5:B|31:3|18:B|8:D|4:B|1:D|36:F
12:F|4:D|7:B|30:3|18:B|8:D|5:B|1:D|35:F
12:F|5:D|7:B|29:3|19:B|9:D|3:B|1:D|35:F
12:F|5:D|8:B|27:3|19:B|10:D|4:B|1:D|34:F
12:F|5:D|8:B|27:3|20:B|9:D|5:B|1:D|33:F
12:F|6:D|7:B|27:3|20:B|10:D|4:B|2:D|32:F
13:F|5:D|8:B|26:3|21:B|10:D|4:B|1:D|32:F
13:F|6:D|9:B|21:3|1:B|1:3|23:B|10:D|4:B|1:D|31:F
14:F|5:D|9:B|20:3|27:B|9:D|5:B|31:F
14:F|6:D|10:B|17:3|28:B|10:D|4:B|1:D|30:F
15:F|6:D|10:B|14:3|1:B|1:3|28:B|2:D|1:F|7:D|5:B|30:F
16:F|6:D|11:B|12:3|30:B|10:D|5:B|1:D|29:F
16:F|7:D|14:B|3:3|35:B|3:D|1:F|7:D|4:B|1:D|29:F
17:F|7:D|40:B|1:D|11:B|3:D|1:F|6:D|5:B|1:D|28:F
18:F|7:D|34:B|1:D|16:B|3:D|1:F|6:D|5:B|1:D|28:F
19:F|7:D|34:B|4:D|13:B|2:D|1:F|6:D|6:B|1:D|27:F
20:F|7:D|33:B|4:D|13:B|9:D|6:B|1:D|27:F
21:F|8:D|27:B|9:D|13:B|8:D|7:B|1:D|26:F
22:F|8:D|21:B|14:D|13:B|2:D|1:F|5:D|7:B|1:D|26:F
24:F|9:D|15:B|15:D|1:B|2:D|13:B|1:D|2:F|4:D|7:B|2:D|25:F
24:F|10:D|11:B|18:D|16:B|2:D|1:F|4:D|8:B|1:D|25:F
26:F|37:D|3:B|1:D|13:B|6:D|8:B|1:D|25:F
27:F|36:D|17:B|6:D|9:B|25:F
29:F|35:D|16:B|6:D|9:B|1:D|24:F
30:F|34:D|16:B|7:D|8:B|1:D|24:F
32:F|14:D|9:F|9:D|14:B|1:3|2:B|4:D|10:B|1:D|24:F
33:F|8:D|15:F|7:D|15:B|1:3|2:B|5:D|9:B|2:D|23:F
35:F|4:D|18:F|6:D|15:B|2:3|2:B|2:D|12:B|1:D|23:F
36:F|1:D|21:F|6:D|13:B|3:3|2:B|2:D|12:B|1:D|23:F
58:F|6:D|13:B|3:3|2:B|2:D|12:B|1:D|23:F
32:F|1:D|4:F|1:D|21:F|7:D|11:B|3:3|3:B|1:D|12:B|1:D|23:F
30:F|8:D|22:F|6:D|11:B|3:3|2:B|3:D|11:B|1:D|23:F
28:F|8:D|24:F|5:D|12:B|3:3|2:B|2:D|12:B|1:D|23:F
28:F|7:D|25:F|6:D|11:B|3:3|16:B|2:D|22:F
28:F|5:D|28:F|5:D|12:B|2:3|16:B|2:D|22:F
30:F|1:D|30:F|6:D|10:B|3:3|16:B|2:D|22:F
61:F|8:D|8:B|3:3|16:B|2:D|22:F
61:F|9:D|7:B|3:3|16:B|2:D|22:F
62:F|8:D|8:B|2:3|16:B|2:D|22:F
63:F|8:D|6:B|3:3|16:B|2:D|22:F
63:F|10:D|4:B|3:3|16:B|2:D|22:F
64:F|9:D|4:B|3:3|2:B|1:D|13:B|2:D|22:F
64:F|9:D|4:B|3:3|1:B|2:D|13:B|2:D|22:F
65:F|9:D|3:B|3:3|1:B|2:D|13:B|2:D|22:F
65:F|9:D|3:B|2:3|2:B|2:D|13:B|1:D|23:F
65:F|9:D|3:B|2:3|2:B|3:D|12:B|1:D|23:F
66:F|8:D|3:B|2:3|2:B|4:D|11:B|1:D|23:F
66:F|8:D|3:B|1:3|2:B|6:D|10:B|1:D|23:F
70:F|4:D|3:B|1:3|2:B|6:D|10:B|1:D|23:F
71:F|3:D|5:B|8:D|9:B|1:D|23:F
71:F|3:D|5:B|9:D|8:B|1:D|23:F
71:F|3:D|4:B|11:D|6:B|2:D|23:F
71:F|3:D|4:B|12:D|4:B|2:D|24:F
71:F|3:D|3:B|15:D|2:B|2:D|24:F
71:F|3:D|3:B|19:D|24:F
71:F|3:D|2:B|20:D|4:F|4:E|16:F
8:F|20:D|42:F|26:D|2:F|6:E|16:F
6:F|27:D|37:F|26:D|11:E|1:F|1:E|11:F
1:D|1:F|32:D|36:F|6:D|1:F|1:D|1:F|16:D|1:F|14:E|2:F|1:E|7:F
34:D|35:F|26:D|1:F|17:E|7:F
38:D|1:F|1:D|29:F|9:D|2:E|15:D|1:F|22:E|2:F
40:D|28:F|7:D|2:F|6:E|1:F|10:D|1:F|25:E
41:D|27:F|7:D|1:F|9:E|2:F|7:D|26:E
42:D|26:F|6:D|1:F|12:E|1:F|6:D|1:F|25:E
44:D|23:F|7:D|1:F|12:E|1:F|5:D|1:F|26:E
44:D|22:F|7:D|1:F|13:E|1:F|5:D|1:F|26:E
11:D|1:B|5:D|3:B|2:D|1:B|24:D|19:F|6:D|2:F|13:E|6:D|1:F|26:E
9:D|21:B|17:D|6:F|1:E|11:F|7:D|1:F|14:E|5:D|28:E
8:D|24:B|15:D|17:F|7:D|1:F|14:E|6:D|28:E
7:D|26:B|15:D|15:F|7:D|14:E|1:F|1:E|5:D|1:F|28:E
6:D|28:B|15:D|13:F|7:D|1:F|14:E|1:F|6:D|29:E
5:D|29:B|15:D|10:F|10:D|1:F|14:E|7:D|29:E
5:D|30:B|14:D|8:F|1:D|1:F|9:D|1:F|14:E|1:F|6:D|1:F|29:E
5:D|31:B|14:D|6:F|12:D|1:F|14:E|7:D|30:E
5:D|13:B|1:3|2:B|1:3|2:B|1:3|13:B|14:D|2:F|13:D|1:F|15:E|6:D|31:E
4:D|12:B|14:3|8:B|28:D|1:F|15:E|7:D|31:E
4:D|12:B|15:3|7:B|27:D|15:E|1:F|7:D|1:F|31:E
3:D|13:B|16:3|8:B|24:D|1:F|15:E|1:F|7:D|32:E
16:B|16:3|8:B|24:D|1:F|15:E|7:D|33:E
16:B|16:3|8:B|15:D|2:B|7:D|1:F|14:E|8:D|33:E
15:B|17:3|11:B|11:D|4:B|5:D|2:F|11:E|1:F|1:E|8:D|34:E
15:B|17:3|12:B|7:D|7:B|6:D|1:F|10:E|1:F|1:E|8:D|35:E
14:B|19:3|25:B|6:D|1:F|8:E|3:F|10:D|34:E
13:B|21:3|23:B|8:D|8:E|2:F|13:D|32:E
11:B|27:3|18:B|11:D|5:E|2:F|16:D|30:E
9:B|33:3|1:B|1:3|1:B|4:3|6:B|14:D|1:E|8:D|3:B|15:D|24:E
8:B|42:3|4:B|23:D|3:B|16:D|24:E
1:B|48:3|5:B|22:D|3:B|18:D|1:E|1:D|21:E
50:3|4:B|21:D|3:B|22:D|20:E
49:3|5:B|20:D|4:B|24:D|18:E
48:3|7:B|18:D|4:B|29:D|14:E
49:3|6:B|17:D|4:B|32:D|12:E
49:3|7:B|14:D|5:B|34:D|11:E
48:3|8:B|12:D|6:B|36:D|10:E
48:3|10:B|8:D|7:B|38:D|9:E
48:3|25:B|41:D|6:E
47:3|18:B|1:3|10:B|40:D|4:E
47:3|17:B|6:3|8:B|38:D|4:E
46:3|17:B|6:3|13:B|36:D|2:E
45:3|16:B|8:3|14:B|37:D
45:3|13:B|12:3|16:B|34:D
44:3|12:B|14:3|17:B|33:D
43:3|12:B|16:3|18:B|31:D
45:3|1:B|4:3|3:B|19:3|18:B|30:D
73:3|18:B|29:D
75:3|17:B|28:D
75:3|18:B|27:D
78:3|16:B|26:D
79:3|1:B|2:3|13:B|25:D
83:3|13:B|24:D
85:3|13:B|22:D
86:3|12:B|22:D
86:3|12:B|22:D
86:3|13:B|21:D
87:3|12:B|21:D
89:3|12:B|19:D
1:B|88:3|12:B|19:D
1:B|88:3|13:B|18:D
2:B|88:3|12:B|18:D
3:B|87:3|11:B|19:D
4:B|88:3|10:B|18:D
5:B|87:3|10:B|1:D|1:B|16:D
6:B|86:3|10:B|18:D
8:B|84:3|10:B|18:D
9:B|83:3|13:B|15:D
10:B|82:3|13:B|15:D
11:B|80:3|14:B|15:D
13:B|78:3|14:B|15:D
14:B|76:3|14:B|16:D
15:B|75:3|14:B|16:D
18:B|72:3|11:B|1:D|1:B|17:D
2:D|18:B|70:3|13:B|17:D
3:D|18:B|68:3|13:B|1:D|1:B|16:D
3:D|20:B|65:3|14:B|18:D
5:D|19:B|63:3|15:B|18:D
6:D|21:B|58:3|17:B|18:D
7:D|2:B|1:D|19:B|56:3|17:B|18:D
12:D|20:B|51:3|18:B|19:D
14:D|20:B|49:3|17:B|20:D
16:D|20:B|45:3|18:B|21:D
17:D|22:B|39:3|1:B|1:3|19:B|21:D
19:D|22:B|36:3|21:B|22:D
20:D|22:B|33:3|23:B|22:D
]] } }
BOOT.K800_FRAMES[8] = { w = 120, h = 160, rle = { [[
2:B|6:3|52:B|4:D|22:F|16:D|18:B
2:B|4:3|55:B|4:D|21:F|16:D|18:B
4:B|1:3|55:B|1:D|1:B|4:D|20:F|17:D|17:B
32:B|25:3|6:B|4:D|19:F|18:D|16:B
3:3|25:B|32:3|5:B|3:D|19:F|19:D|14:B
2:3|23:B|36:3|5:B|3:D|18:F|22:D|11:B
24:B|39:3|6:B|2:D|17:F|22:D|10:B
24:B|40:3|7:B|2:D|16:F|21:D|10:B
23:B|40:3|9:B|3:D|24:F|12:D|9:B
8:B|1:D|14:B|41:3|10:B|2:D|23:F|13:D|8:B
4:B|4:D|14:B|42:3|12:B|1:D|22:F|16:D|5:B
3:B|4:D|15:B|42:3|14:B|1:D|20:F|17:D|4:B
1:B|5:D|15:B|44:3|15:B|1:D|19:F|17:D|3:B
5:D|16:B|44:3|16:B|1:D|19:F|16:D|3:B
4:D|17:B|44:3|17:B|1:D|20:F|17:D
1:D|6:B|3:D|4:B|1:D|6:B|40:3|22:B|2:D|19:F|16:D
5:B|11:D|9:B|33:3|26:B|3:D|18:F|15:D
3:B|13:D|10:B|31:3|28:B|3:D|18:F|14:D
3:B|13:D|11:B|29:3|31:B|2:D|19:F|12:D
16:D|12:B|28:3|33:B|1:D|18:F|12:D
16:D|12:B|27:3|35:B|1:D|17:F|12:D
6:D|1:F|9:D|12:B|27:3|36:B|1:D|18:F|10:D
5:D|4:F|7:D|12:B|27:3|22:B|3:D|13:B|1:D|17:F|9:D
11:F|5:D|13:B|27:3|20:B|4:D|14:B|1:D|16:F|9:D
11:F|5:D|1:B|1:D|11:B|26:3|21:B|4:D|14:B|2:D|15:F|9:D
11:F|7:D|12:B|27:3|19:B|6:D|13:B|1:D|15:F|9:D
11:F|8:D|11:B|26:3|20:B|7:D|13:B|1:D|14:F|9:D
11:F|9:D|10:B|26:3|21:B|7:D|13:B|1:D|13:F|9:D
11:F|10:D|8:B|25:3|23:B|7:D|13:B|2:D|11:F|10:D
11:F|11:D|8:B|23:3|25:B|7:D|13:B|1:D|11:F|10:D
10:F|13:D|7:B|20:3|31:B|4:D|14:B|1:D|10:F|10:D
10:F|14:D|6:B|17:3|33:B|1:D|1:B|3:D|15:B|1:D|9:F|10:D
10:F|14:D|7:B|15:3|36:B|3:D|15:B|1:D|9:F|10:D
9:F|15:D|8:B|12:3|39:B|2:D|16:B|1:D|9:F|9:D
9:F|15:D|9:B|10:3|59:B|8:F|10:D
8:F|17:D|11:B|4:3|62:B|1:D|8:F|9:D
8:F|17:D|78:B|1:D|5:F|11:D
7:F|19:D|30:B|1:D|46:B|1:D|5:F|11:D
7:F|19:D|26:B|1:D|1:B|15:D|35:B|1:D|5:F|10:D
7:F|4:D|5:F|13:D|20:B|22:D|34:B|5:F|10:D
6:F|5:D|1:F|1:D|5:F|13:D|16:B|25:D|33:B|1:D|4:F|10:D
6:F|4:D|8:F|15:D|13:B|27:D|32:B|1:D|4:F|10:D
5:F|5:D|9:F|19:D|1:B|35:D|32:B|1:D|2:F|11:D
5:F|4:D|10:F|55:D|32:B|1:D|1:F|12:D
4:F|5:D|11:F|55:D|32:B|1:D|1:F|11:D
4:F|4:D|12:F|55:D|32:B|1:D|1:F|11:D
3:F|4:D|14:F|54:D|32:B|13:D
3:F|4:D|13:F|33:D|3:F|1:D|2:F|17:D|32:B|12:D
3:F|3:D|13:F|32:D|9:F|1:D|1:F|14:D|32:B|12:D
3:F|3:D|13:F|30:D|15:F|14:D|7:B|1:D|22:B|12:D
2:F|4:D|13:F|6:D|1:F|23:D|16:F|12:D|8:B|2:D|21:B|12:D
2:F|3:D|14:F|6:D|2:F|21:D|17:F|13:D|7:B|2:D|21:B|12:D
2:F|2:D|15:F|5:D|4:F|19:D|1:F|2:D|18:F|11:D|5:B|4:D|21:B|11:D
2:F|2:D|15:F|5:D|4:F|21:D|20:F|10:D|5:B|4:D|21:B|11:D
1:F|3:D|15:F|5:D|3:F|20:D|25:F|8:D|4:B|4:D|21:B|11:D
4:D|15:F|5:D|4:F|18:D|26:F|9:D|3:B|4:D|21:B|11:D
4:D|15:F|4:D|1:F|1:D|4:F|17:D|27:F|8:D|1:B|6:D|21:B|11:D
3:D|15:F|5:D|1:F|1:D|6:F|14:D|28:F|15:D|22:B|10:D
3:D|15:F|5:D|11:F|11:D|28:F|15:D|21:B|11:D
3:D|15:F|3:D|16:F|5:D|32:F|14:D|21:B|11:D
2:D|16:F|3:D|53:F|14:D|21:B|11:D
2:D|17:F|1:D|54:F|14:D|21:B|11:D
2:D|17:F|1:D|55:F|13:D|21:B|11:D
2:D|17:F|1:D|55:F|13:D|22:B|10:D
1:D|73:F|14:D|22:B|10:D
1:D|74:F|13:D|22:B|10:D
1:D|74:F|13:D|22:B|10:D
1:D|74:F|14:D|21:B|10:D
1:D|73:F|15:D|20:B|11:D
1:D|74:F|14:D|20:B|11:D
75:F|14:D|20:B|11:D
1:D|74:F|14:D|20:B|11:D
1:D|1:F|2:D|71:F|14:D|20:B|11:D
1:D|1:F|2:D|11:F|2:D|58:F|14:D|20:B|11:D
5:D|9:F|4:D|57:F|15:D|19:B|11:D
7:D|7:F|5:D|56:F|15:D|19:B|11:D
17:D|1:F|1:D|56:F|15:D|18:B|12:D
19:D|56:F|15:D|18:B|12:D
20:D|54:F|16:D|18:B|12:D
22:D|52:F|16:D|18:B|12:D
23:D|51:F|16:D|18:B|12:D
24:D|50:F|16:D|17:B|13:D
24:D|1:F|1:D|2:F|1:D|45:F|16:D|3:B|5:D|9:B|13:D
27:D|1:F|4:D|41:F|16:D|4:B|7:D|7:B|13:D
34:D|38:F|17:D|4:B|7:D|7:B|13:D
35:D|37:F|17:D|3:B|10:D|4:B|14:D
36:D|34:F|18:D|3:B|10:D|5:B|14:D
40:D|28:F|19:D|4:B|10:D|5:B|14:D
43:D|23:F|21:D|2:B|12:D|4:B|15:D
44:D|21:F|22:D|2:B|12:D|4:B|15:D
48:D|13:F|25:D|3:B|11:D|4:B|16:D
49:D|3:F|1:D|3:F|29:D|3:B|11:D|5:B|16:D
84:D|3:B|12:D|5:B|16:D
83:D|4:B|12:D|4:B|17:D
82:D|4:B|12:D|5:B|17:D
82:D|4:B|12:D|4:B|18:D
81:D|4:B|12:D|5:B|18:D
80:D|5:B|11:D|6:B|18:D
1:B|79:D|5:B|11:D|6:B|18:D
1:B|78:D|5:B|11:D|6:B|3:D|3:B|4:D|7:B|2:D
2:B|13:D|1:B|62:D|5:B|11:D|7:B|4:D|2:B|1:D|9:B|3:D
2:B|13:D|3:B|57:D|7:B|11:D|7:B|2:D|15:B|3:D
3:B|11:D|5:B|3:D|4:B|49:D|7:B|10:D|8:B|1:D|6:B|1:D|10:B|2:D
5:B|1:D|1:B|3:D|2:B|1:D|15:B|46:D|7:B|8:D|30:B|1:D
27:B|1:D|2:B|20:D|4:B|18:D|9:B|8:D|31:B
34:B|1:D|4:B|6:D|9:B|2:D|4:B|11:D|49:B
1:B|1:3|59:B|10:D|49:B
67:B|3:D|50:B
2:B|2:3|116:B
2:B|3:3|46:B|9:3|60:B
1:B|4:3|42:B|20:3|23:B|1:3|29:B
1:B|5:3|21:B|9:3|9:B|25:3|19:B|3:3|28:B
7:3|17:B|17:3|2:B|27:3|17:B|4:3|29:B
1:B|7:3|14:B|49:3|15:B|5:3|29:B
1:B|8:3|10:B|52:3|14:B|6:3|29:B
10:3|6:B|60:3|2:B|4:3|1:B|9:3|28:B
12:3|3:B|79:3|26:B
13:3|2:B|81:3|24:B
96:3|1:B|1:3|22:B
98:3|22:B
100:3|20:B
100:3|20:B
100:3|20:B
101:3|19:B
102:3|18:B
102:3|18:B
103:3|17:B
103:3|17:B
104:3|16:B
103:3|17:B
104:3|16:B
105:3|15:B
105:3|15:B
105:3|15:B
105:3|15:B
105:3|15:B
106:3|14:B
105:3|15:B
106:3|14:B
105:3|15:B
106:3|14:B
106:3|14:B
1:B|104:3|15:B
2:B|103:3|15:B
3:B|102:3|15:B
4:B|101:3|15:B
6:B|99:3|15:B
7:B|97:3|16:B
8:B|96:3|16:B
9:B|95:3|16:B
10:B|93:3|17:B
11:B|91:3|18:B
12:B|89:3|19:B
14:B|86:3|20:B
15:B|84:3|21:B
19:B|80:3|21:B
21:B|77:3|22:B
22:B|75:3|23:B
24:B|72:3|24:B
25:B|70:3|25:B
]] } }
BOOT.K800_FRAMES[9] = { w = 120, h = 160, rle = { [[
23:6|5:3|36:B|16:D|26:B|5:9|5:6|4:9
22:6|1:4|3:3|3:B|14:3|1:B|1:3|19:B|16:D|26:B|6:9|2:6|1:9|1:6|4:9
18:6|3:4|1:9|2:3|2:B|28:3|10:B|16:D|27:B|13:9
16:6|2:4|1:6|5:B|34:3|5:B|17:D|29:B|11:9
14:6|2:4|1:6|6:B|36:3|6:B|16:D|31:B|8:9
12:6|2:4|2:9|5:B|40:3|5:B|16:D|33:B|5:9
9:6|3:4|2:9|6:B|42:3|7:B|3:D|1:F|9:D|35:B|3:9
8:6|1:4|1:6|1:9|7:B|44:3|8:B|2:D|1:F|9:D|35:B|3:9
8:6|10:B|43:3|10:B|10:D|38:B|1:9
3:6|1:4|1:6|1:9|11:B|44:3|12:B|2:D|1:F|5:D|39:B
1:6|1:4|1:9|13:B|45:3|13:B|7:D|39:B
2:9|14:B|46:3|12:B|8:D|38:B
1:9|14:B|47:3|12:B|4:D|3:B|2:D|37:B
15:B|46:3|13:B|5:D|41:B
14:B|47:3|13:B|6:D|40:B
15:B|1:3|2:B|41:3|15:B|6:D|40:B
18:B|41:3|14:B|8:D|39:B
19:B|41:3|13:B|9:D|38:B
19:B|40:3|14:B|9:D|38:B
4:B|4:D|11:B|40:3|13:B|11:D|37:B
3:B|5:D|12:B|37:3|15:B|12:D|36:B
2:B|6:D|14:B|34:3|15:B|13:D|36:B
8:D|14:B|32:3|17:B|13:D|36:B
7:D|16:B|31:3|17:B|7:D|5:F|1:D|36:B
5:D|1:F|1:D|16:B|31:3|15:B|7:D|7:F|2:D|35:B
5:D|1:F|17:B|31:3|13:B|9:D|8:F|2:D|34:B
3:D|2:F|1:D|17:B|30:3|12:B|10:D|10:F|1:D|7:B|2:9|21:B|4:9
3:D|1:F|1:D|19:B|28:3|12:B|10:D|11:F|1:D|7:B|3:9|20:B|4:9
4:F|1:D|4:B|2:D|13:B|27:3|11:B|11:D|13:F|1:D|6:B|4:9|15:B|8:9
4:F|4:B|5:D|11:B|26:3|11:B|12:D|13:F|1:D|7:B|4:9|13:B|9:9
3:F|1:D|3:B|7:D|11:B|24:3|10:B|15:D|13:F|1:D|7:B|3:9|1:6|11:B|10:9
2:F|1:D|4:B|8:D|10:B|23:3|11:B|13:D|15:F|1:D|7:B|4:9|1:6|10:B|10:9
2:F|1:D|3:B|10:D|9:B|22:3|10:B|15:D|16:F|6:B|4:9|1:4|1:6|10:B|10:9
2:F|1:D|1:B|12:D|9:B|5:3|4:B|12:3|10:B|12:D|2:F|4:D|14:F|6:B|4:9|2:4|1:9|9:B|10:9
1:F|2:D|1:B|13:D|8:B|5:3|6:B|10:3|9:B|16:D|17:F|1:D|4:B|4:9|3:4|1:6|8:B|11:9
1:F|16:D|9:B|1:3|14:B|3:3|11:B|15:D|19:F|4:B|4:9|4:4|1:9|7:B|11:9
18:D|35:B|16:D|20:F|1:D|4:B|3:9|1:6|4:4|4:B|14:9
1:D|1:B|16:D|34:B|16:D|21:F|1:D|4:B|3:9|1:6|1:4|1:6|2:4|1:6|3:B|14:9
1:B|18:D|32:B|17:D|21:F|1:D|3:B|4:9|2:4|2:6|2:4|1:9|2:B|14:9
1:B|19:D|30:B|19:D|20:F|1:D|4:B|4:9|3:6|2:4|1:6|1:9|3:B|12:9
1:B|19:D|29:B|19:D|22:F|4:B|4:9|4:6|2:4|1:6|3:B|12:9
1:B|19:D|28:B|20:D|22:F|4:B|4:9|4:6|1:4|1:6|1:4|1:9|2:B|12:9
21:D|26:B|21:D|22:F|4:B|4:9|2:4|2:6|1:4|1:6|1:4|1:6|3:B|11:9
21:D|25:B|19:D|25:F|1:D|3:B|4:9|3:4|4:6|1:4|3:B|11:9
21:D|22:B|17:D|2:F|2:D|26:F|1:D|3:B|4:9|7:6|1:4|1:9|2:B|11:9
22:D|7:B|2:D|2:B|1:D|1:B|21:D|1:F|6:D|27:F|1:D|3:B|4:9|7:6|1:4|1:6|2:B|11:9
21:D|4:B|30:D|7:F|2:D|26:F|1:D|3:B|4:9|8:6|1:4|1:9|1:B|11:9
22:D|1:B|31:D|36:F|1:D|3:B|4:9|10:6|12:9
52:D|38:F|1:D|3:B|4:9|9:6|1:4|12:9
50:D|40:F|1:D|3:B|4:9|9:6|1:4|12:9
52:D|38:F|1:D|4:B|2:9|11:6|12:9
50:D|41:F|4:B|2:9|11:6|12:9
49:D|42:F|4:B|3:9|1:4|9:6|12:9
47:D|44:F|4:B|3:9|10:6|12:9
5:D|1:F|1:D|1:F|38:D|45:F|4:B|3:9|2:4|8:6|1:4|11:9
5:D|4:F|36:D|46:F|4:B|3:9|2:4|9:6|11:9
5:D|5:F|35:D|46:F|4:B|3:9|2:4|9:6|11:9
4:D|6:F|35:D|46:F|1:D|3:B|4:9|10:6|11:9
2:D|1:F|1:D|5:F|1:D|2:F|31:D|48:F|1:D|4:B|2:9|2:4|9:6|11:9
2:D|11:F|28:D|50:F|1:D|4:B|3:9|1:4|9:6|11:9
2:D|11:F|15:D|5:F|4:D|1:F|2:D|51:F|1:D|5:B|2:9|1:4|9:6|11:9
2:D|11:F|13:D|7:F|1:D|57:F|1:D|5:B|2:9|1:4|9:6|11:9
2:D|11:F|12:D|66:F|1:D|5:B|2:9|1:4|9:6|11:9
2:D|11:F|7:D|71:F|6:B|2:9|2:4|8:6|11:9
2:D|10:F|6:D|73:F|6:B|3:9|2:4|8:6|10:9
2:D|10:F|6:D|71:F|1:D|1:F|7:B|2:9|2:4|1:6|1:4|6:6|10:9
1:F|1:D|9:F|6:D|72:F|2:D|7:B|2:9|2:4|8:6|10:9
11:F|5:D|73:F|1:D|1:F|7:B|2:9|3:4|7:6|10:9
11:F|5:D|63:F|1:D|9:F|2:D|7:B|2:9|2:4|7:6|1:4|10:9
10:F|6:D|61:F|3:D|9:F|2:D|7:B|2:9|2:4|7:6|1:4|10:9
10:F|6:D|60:F|5:D|8:F|2:D|8:B|1:9|1:4|1:6|1:4|7:6|10:9
9:F|6:D|60:F|6:D|4:F|1:D|3:F|2:D|8:B|2:9|2:4|7:6|10:9
1:D|7:F|6:D|59:F|10:D|1:F|3:D|2:F|2:D|7:B|3:9|2:4|5:6|1:4|1:6|10:9
2:D|5:F|7:D|58:F|11:D|1:F|3:D|2:F|2:D|8:B|2:9|2:4|5:6|1:4|1:6|10:9
2:D|4:F|8:D|58:F|11:D|2:F|3:D|1:F|2:D|8:B|2:9|3:4|4:6|1:4|1:6|10:9
3:D|3:F|8:D|58:F|11:D|1:F|7:D|8:B|2:9|3:4|4:6|1:4|11:9
2:D|2:F|10:D|58:F|9:D|4:F|6:D|8:B|2:9|3:4|4:6|1:4|11:9
14:D|58:F|9:D|4:F|6:D|8:B|2:9|3:4|4:6|1:4|11:9
15:D|56:F|10:D|1:F|9:D|8:B|3:9|3:4|3:6|1:4|11:9
16:D|54:F|21:D|9:B|2:9|3:4|3:6|1:4|11:9
16:D|53:F|21:D|10:B|2:9|3:4|2:6|1:4|1:6|11:9
18:D|51:F|21:D|10:B|2:9|4:4|1:6|1:4|12:9
19:D|1:F|1:D|46:F|23:D|11:B|2:9|4:4|13:9
25:D|41:F|23:D|12:B|2:9|3:4|14:9
28:D|34:F|27:D|12:B|2:9|4:4|13:9
28:D|30:F|31:D|12:B|2:9|3:4|14:9
29:D|3:F|1:D|26:F|1:D|1:F|28:D|12:B|1:9|4:4|14:9
41:D|17:F|30:D|13:B|2:9|2:4|15:9
44:D|15:F|29:D|13:B|1:9|3:4|15:9
46:D|9:F|33:D|12:B|2:9|3:4|15:9
48:D|7:F|32:D|13:B|2:9|3:4|15:9
50:D|5:F|32:D|13:B|1:9|3:4|16:9
87:D|13:B|1:9|3:4|16:9
86:D|13:B|2:9|2:4|17:9
86:D|13:B|1:9|3:4|17:9
85:D|13:B|2:9|1:4|19:9
84:D|13:B|2:9|2:4|19:9
81:D|16:B|2:9|1:4|20:9
74:D|22:B|2:9|2:4|20:9
70:D|26:B|2:9|2:4|2:9|1:B|17:9
59:D|36:B|2:9|2:4|2:9|1:B|18:9
1:B|57:D|36:B|2:9|3:4|2:9|1:B|18:9
1:B|57:D|36:B|1:9|3:4|2:9|2:B|18:9
2:B|55:D|36:B|1:9|4:4|3:9|1:B|18:9
2:B|53:D|37:B|2:9|4:4|22:9
1:3|2:B|50:D|35:B|3:3|2:9|1:4|2:6|2:4|6:9|2:4|14:9
1:3|5:B|42:D|10:B|3:3|2:B|1:3|21:B|1:3|1:B|6:9|2:6|2:4|6:9|3:4|14:9
2:3|5:B|38:D|13:B|20:3|6:B|2:3|4:9|2:4|3:6|2:4|2:9|7:4|14:9
2:3|5:B|8:D|9:B|17:D|14:B|26:3|2:B|2:3|4:9|2:4|3:6|1:4|1:9|13:4|11:9
3:3|7:B|2:D|41:B|28:3|1:B|3:3|2:9|3:4|3:6|1:4|1:6|1:9|13:4|11:9
4:3|48:B|32:3|1:9|1:4|11:6|13:4|10:9
1:B|3:3|44:B|36:3|1:9|12:6|15:4|8:9
1:B|4:3|42:B|36:3|1:9|12:6|21:4|3:9
6:3|41:B|35:3|1:9|15:6|16:4|2:9|1:4|3:9
7:3|40:B|35:3|18:6|2:4|1:6|11:4|2:9|2:4|2:9
8:3|38:B|36:3|20:6|12:4|2:9|2:4|2:9
1:B|8:3|37:B|36:3|24:6|10:4|1:9|2:4|1:9
9:3|36:B|36:3|3:6|2:5|16:6|1:4|1:6|16:4
10:3|34:B|38:3|23:6|4:4|1:6|10:4
11:3|30:B|40:3|27:6|12:4
12:3|30:B|39:3|29:6|10:4
13:3|28:B|40:3|29:6|10:4
14:3|28:B|39:3|1:5|2:6|1:5|25:6|10:4
15:3|27:B|40:3|1:6|1:3|2:5|24:6|10:4
17:3|25:B|38:3|7:5|23:6|10:4
18:3|26:B|36:3|9:5|21:6|10:4
20:3|24:B|2:3|1:B|33:3|10:5|4:6|1:5|16:6|9:4
21:3|23:B|1:3|5:B|30:3|10:5|4:6|1:5|3:6|1:5|12:6|9:4
23:3|30:B|26:3|14:5|18:6|9:4
25:3|29:B|25:3|15:5|18:6|8:4
27:3|29:B|21:3|19:5|2:6|1:5|14:6|7:4
29:3|28:B|20:3|19:5|2:6|1:5|14:6|7:4
31:3|26:B|19:3|20:5|17:6|7:4
33:3|24:B|19:3|20:5|17:6|7:4
38:3|15:B|23:3|21:5|16:6|7:4
42:3|4:B|2:3|1:B|26:3|23:5|1:6|1:5|1:6|1:5|12:6|6:4
74:3|28:5|12:6|6:4
74:3|28:5|12:6|6:4
73:3|29:5|12:6|6:4
73:3|29:5|12:6|6:4
1:B|72:3|25:5|2:6|2:5|12:6|6:4
1:B|72:3|25:5|2:6|2:5|12:6|6:4
1:B|71:3|26:5|2:6|3:5|12:6|5:4
1:B|71:3|31:5|12:6|5:4
1:B|71:3|25:5|3:6|2:5|11:6|7:4
1:B|71:3|25:5|3:6|2:5|11:6|7:4
2:B|72:3|22:5|4:6|1:5|12:6|6:4|1:9
5:B|69:3|22:5|17:6|6:4|1:9
7:B|65:3|1:5|1:3|22:5|17:6|6:4|1:9
8:B|64:3|21:5|19:6|5:4|3:9
8:B|64:3|21:5|3:6|1:5|15:6|5:4|3:9
9:B|63:3|19:5|21:6|4:4|4:9
11:B|1:3|1:B|61:3|16:5|20:6|6:4|4:9
12:B|1:3|2:B|60:3|15:5|19:6|7:4|4:9
1:3|17:B|60:3|9:5|1:6|1:5|18:6|1:4|1:6|5:4|6:9
2:3|17:B|59:3|6:5|22:6|8:4|6:9
3:3|16:B|59:3|4:5|22:6|8:4|8:9
1:B|2:3|17:B|60:3|1:6|2:3|21:6|6:4|10:9
2:B|1:3|18:B|53:3|30:6|6:4|10:9
2:B|1:3|19:B|52:3|29:6|7:4|10:9
]] } }
BOOT.K800_FRAMES[10] = { w = 120, h = 160, rle = { [[
23:2|5:5|39:3|6:B|1:3|2:B|10:3|25:5|9:2
23:2|5:5|38:3|10:B|10:3|28:5|6:2
21:2|7:5|37:3|12:B|9:3|28:5|6:2
19:2|3:5|2:6|2:5|36:3|1:B|1:3|14:B|8:3|29:5|5:2
15:2|2:5|6:6|2:5|36:3|16:B|9:3|1:6|16:5|1:6|13:5|3:2
13:2|3:5|6:6|1:5|37:3|19:B|9:3|15:5|2:6|15:5
11:2|3:5|7:6|39:3|20:B|6:3|1:6|2:3|15:5|4:6|11:5|1:2
8:2|2:5|9:6|40:3|21:B|5:3|3:6|2:3|14:5|5:6|11:5
5:2|4:5|6:6|2:C|1:6|41:3|22:B|4:3|3:6|3:3|14:5|5:6|10:5
4:2|3:5|7:6|1:C|1:B|43:3|24:B|4:3|3:6|2:3|13:5|9:6|6:5
3:2|2:5|6:6|3:C|1:B|1:C|43:3|14:B|3:D|8:B|3:3|8:6|13:5|8:6|4:5
1:2|3:5|6:6|4:C|1:B|44:3|12:B|1:D|1:B|5:D|6:B|4:3|9:6|13:5|7:6|1:5|2:6
2:5|7:6|3:C|2:B|45:3|11:B|2:D|1:B|6:D|6:B|3:3|12:6|9:5|11:6
8:6|2:C|4:B|44:3|12:B|10:D|6:B|3:3|13:6|8:5|10:6
6:6|3:C|4:B|44:3|14:B|9:D|6:B|3:3|16:6|6:5|1:6|2:5|6:6
4:6|3:C|5:B|44:3|14:B|11:D|6:B|2:3|18:6|8:5|5:6
3:6|2:C|7:B|44:3|13:B|12:D|7:B|2:3|17:6|9:5|4:6
2:6|2:C|8:B|44:3|13:B|13:D|6:B|2:3|18:6|9:5|3:6
1:6|2:C|8:B|46:3|11:B|14:D|7:B|1:3|18:6|9:5|3:6
2:C|9:B|48:3|9:B|15:D|6:B|1:3|1:C|19:6|8:5|2:6
10:B|47:3|11:B|16:D|7:B|1:C|19:6|9:5
10:B|47:3|12:B|8:D|1:F|6:D|7:B|2:C|19:6|8:5
9:B|47:3|14:B|4:D|4:F|6:D|8:B|2:C|19:6|7:5
9:B|46:3|16:B|3:D|6:F|5:D|8:B|1:C|19:6|7:5
8:B|46:3|14:B|6:D|10:F|2:D|7:B|1:C|22:6|4:5
8:B|46:3|14:B|3:D|1:B|3:D|10:F|1:D|7:B|2:C|22:6|3:5
7:B|46:3|13:B|10:D|9:F|1:D|8:B|1:C|23:6|2:5
6:B|46:3|10:B|1:D|1:B|12:D|10:F|1:D|7:B|2:C|22:6|2:5
3:B|1:D|2:B|46:3|7:B|1:D|1:B|17:D|8:F|1:D|7:B|2:C|22:6|2:5
1:B|2:D|3:B|45:3|7:B|1:D|2:B|17:D|9:F|1:D|6:B|2:C|22:6|2:5
1:B|2:D|2:B|7:3|2:B|37:3|7:B|22:D|7:F|1:D|7:B|1:C|22:6|2:5
1:B|2:D|1:B|7:3|5:B|15:3|1:B|18:3|8:B|22:D|8:F|7:B|1:C|23:6|1:5
1:B|1:D|2:B|7:3|6:B|13:3|3:B|16:3|7:B|2:D|1:B|17:D|1:F|2:D|9:F|1:D|7:B|24:6
1:D|2:B|7:3|7:B|12:3|4:B|16:3|7:B|20:D|12:F|1:D|7:B|1:C|23:6
1:D|2:B|5:3|9:B|11:3|5:B|15:3|7:B|21:D|13:F|1:D|6:B|1:C|23:6
1:D|1:B|6:3|11:B|8:3|7:B|13:3|8:B|21:D|13:F|1:D|7:B|1:C|22:6
2:B|4:3|14:B|5:3|8:B|14:3|8:B|17:D|3:F|1:D|13:F|1:D|7:B|1:C|22:6
2:B|3:3|16:B|4:3|9:B|12:3|8:B|12:D|4:F|2:D|17:F|1:D|7:B|1:C|22:6
1:B|3:3|18:B|2:3|10:B|2:3|17:B|12:D|7:F|1:D|17:F|8:B|22:6
1:B|3:3|49:B|11:D|26:F|8:B|1:C|21:6
3:3|49:B|13:D|25:F|1:D|7:B|1:C|21:6
2:3|49:B|14:D|25:F|1:D|7:B|1:C|21:6
2:3|48:B|15:D|25:F|1:D|7:B|1:C|21:6
2:3|8:B|1:D|39:B|15:D|25:F|1:D|7:B|1:C|21:6
1:3|6:B|6:D|35:B|15:D|27:F|1:D|7:B|1:C|21:6
1:3|4:B|9:D|3:B|1:D|11:B|2:D|16:B|15:D|28:F|1:D|7:B|1:C|21:6
5:B|10:D|1:B|4:D|8:B|4:D|13:B|17:D|28:F|1:D|7:B|1:C|20:6|1:5
4:B|16:D|6:B|6:D|3:B|27:D|28:F|1:D|8:B|21:6
3:B|18:D|3:B|9:D|2:B|25:D|30:F|1:D|8:B|1:C|13:6|1:5|6:6
3:B|30:D|1:B|26:D|31:F|8:B|1:C|20:6
2:B|59:D|30:F|1:D|7:B|1:C|20:6
2:B|60:D|29:F|1:D|7:B|1:C|20:6
2:B|60:D|29:F|1:D|7:B|1:C|20:6
1:B|61:D|29:F|1:D|7:B|1:C|19:6|1:5
1:B|59:D|31:F|1:D|7:B|19:6|1:5|1:6
45:D|4:F|10:D|32:F|1:D|7:B|1:C|18:6|1:5|1:6
45:D|5:F|9:D|32:F|1:D|7:B|1:C|20:6
43:D|8:F|4:D|1:F|3:D|32:F|1:D|7:B|1:C|20:6
41:D|10:F|3:D|38:F|1:D|6:B|1:C|20:6
40:D|51:F|2:D|6:B|1:C|20:6
38:D|53:F|2:D|6:B|1:C|20:6
37:D|54:F|2:D|6:B|1:C|20:6
37:D|54:F|2:D|6:B|21:6
30:D|4:F|3:D|54:F|2:D|5:B|1:C|21:6
27:D|1:F|1:D|5:F|3:D|54:F|3:D|4:B|1:C|20:6|1:5
26:D|1:F|1:D|6:F|3:D|54:F|3:D|4:B|1:3|20:6|1:5
24:D|11:F|2:D|31:F|2:D|21:F|3:D|4:B|21:6|1:5
24:D|11:F|2:D|30:F|4:D|20:F|3:D|4:B|21:6|1:5
23:D|13:F|1:D|29:F|10:D|15:F|3:D|4:B|21:6|1:5
23:D|14:F|1:D|27:F|12:D|14:F|3:D|4:B|17:6|3:5|1:6|1:5
21:D|16:F|1:D|27:F|14:D|11:F|4:D|4:B|15:6|5:5|1:6|1:5
22:D|42:F|17:D|9:F|4:D|4:B|1:3|14:6|7:5
21:D|16:F|1:D|26:F|20:D|6:F|4:D|3:B|2:3|14:6|7:5
22:D|39:F|2:D|1:F|23:D|3:F|4:D|3:B|2:3|14:6|7:5
22:D|39:F|27:D|2:F|4:D|3:B|2:3|14:6|7:5
23:D|38:F|27:D|2:F|4:D|3:B|3:3|13:6|7:5
24:D|36:F|29:D|1:F|4:D|3:B|4:3|12:6|7:5
25:D|34:F|35:D|3:B|4:3|12:6|7:5
24:D|35:F|35:D|3:B|3:3|10:6|10:5
25:D|33:F|35:D|4:B|3:3|10:6|10:5
25:D|31:F|37:D|4:B|2:3|10:6|11:5
28:D|14:F|1:D|13:F|36:D|5:B|2:3|11:6|10:5
28:D|2:F|2:D|10:F|3:D|11:F|35:D|6:B|2:3|11:6|10:5
35:D|1:F|4:D|1:F|6:D|8:F|35:D|7:B|1:3|12:6|10:5
40:D|2:F|7:D|5:F|35:D|8:B|1:3|11:6|11:5
50:D|4:F|35:D|8:B|1:3|4:6|1:5|4:6|13:5
89:D|7:B|2:3|1:6|1:3|2:6|2:5|1:6|15:5
88:D|8:B|5:3|1:6|1:5|1:6|16:5
88:D|7:B|5:3|1:6|2:5|1:6|16:5
87:D|8:B|6:3|2:5|2:6|15:5
80:D|1:B|2:D|1:B|2:D|8:B|6:3|3:5|1:6|16:5
73:D|12:B|1:D|7:B|7:3|20:5
72:D|21:B|6:3|21:5
68:D|24:B|7:3|21:5
65:D|26:B|8:3|21:5
62:D|25:B|3:3|1:B|8:3|21:5
61:D|25:B|12:3|22:5
60:D|26:B|10:3|24:5
1:B|1:D|2:B|53:D|28:B|11:3|24:5
2:B|54:D|16:B|8:3|4:B|12:3|24:5
4:B|1:D|2:B|49:D|14:B|11:3|2:B|13:3|24:5
2:B|1:D|5:B|47:D|10:B|16:3|2:B|13:3|24:5
8:B|45:D|11:B|31:3|25:5
8:B|42:D|11:B|34:3|25:5
1:3|8:B|39:D|11:B|34:3|27:5
1:3|9:B|36:D|12:B|32:3|30:5
2:3|10:B|33:D|9:B|34:3|32:5
2:3|10:B|32:D|8:B|36:3|32:5
3:3|10:B|26:D|12:B|35:3|34:5
4:3|10:B|4:D|2:B|4:D|24:B|38:3|34:5
4:3|12:B|2:D|2:B|1:D|26:B|39:3|34:5
5:3|42:B|36:3|37:5
6:3|40:B|39:3|35:5
7:3|39:B|38:3|36:5
7:3|1:8|37:B|38:3|37:5
8:3|1:8|37:B|37:3|37:5
9:3|1:8|35:B|37:3|38:5
10:3|1:8|34:B|37:3|38:5
11:3|3:8|1:B|1:8|26:B|4:8|36:3|38:5
12:3|8:8|1:B|2:8|19:B|4:8|35:3|39:5
13:3|12:8|17:B|4:8|35:3|39:5
14:3|11:8|18:B|4:8|33:3|40:5
15:3|16:8|12:B|4:8|32:3|41:5
16:3|16:8|12:B|4:8|31:3|41:5
17:3|17:8|8:B|5:8|31:3|42:5
19:3|15:8|9:B|4:8|30:3|43:5
20:3|16:8|2:B|4:8|2:B|3:8|30:3|29:5|2:2|12:5
22:3|24:8|30:3|30:5|3:2|11:5
23:3|15:8|7:B|31:3|28:5|1:2|15:5
26:3|13:8|6:B|30:3|45:5
28:3|8:8|1:B|2:8|7:B|29:3|27:5|1:2|17:5
30:3|6:8|3:B|4:8|2:B|30:3|27:5|1:2|17:5
31:3|13:8|1:B|29:3|27:5|3:2|16:5
34:3|5:8|2:B|2:8|1:B|29:3|25:5|4:2|1:5|1:2|16:5
72:3|26:5|6:2|16:5
71:3|26:5|7:2|16:5
70:3|24:5|7:2|2:5|1:2|16:5
69:3|25:5|7:2|2:5|1:2|10:5|3:6|3:5
68:3|23:5|9:2|2:5|1:2|9:5|1:7|1:5|3:6|3:5
68:3|22:5|12:2|10:5|2:7|4:6|2:5
68:3|22:5|4:2|1:5|7:2|9:5|3:7|4:6|2:5
68:3|22:5|4:2|1:5|7:2|8:5|4:7|4:6|2:5
67:3|21:5|6:2|1:5|5:2|10:5|7:6|3:5
67:3|21:5|12:2|8:5|2:7|1:6|1:7|7:6|1:5
66:3|22:5|12:2|7:5|4:7|8:6|1:5
65:3|23:5|10:2|9:5|3:7|1:6|1:7|7:6|1:5
64:3|22:5|7:2|3:5|2:2|8:5|5:7|5:6|1:5|2:6|1:5
64:3|22:5|6:2|13:5|5:7|6:6|1:5|2:6|1:5
63:3|22:5|8:2|12:5|5:7|7:6|3:5
62:3|23:5|6:2|13:5|1:6|2:7|1:6|1:7|5:6|6:5
62:3|3:5|4:6|1:5|1:7|1:6|15:5|1:2|11:5|1:6|3:5|2:6|2:7|1:6|1:7|5:6|6:5
60:3|4:5|6:6|2:7|2:6|22:5|1:7|2:5|1:6|1:7|4:6|2:7|1:6|2:7|5:6|5:5
1:6|4:3|1:B|54:3|9:6|2:7|1:6|3:7|22:5|4:6|4:7|3:6|1:7|6:6|5:5
1:6|4:3|1:B|52:3|1:5|10:6|1:7|6:6|4:5|1:6|16:5|5:6|1:7|1:6|1:7|3:6|1:7|7:6|4:5
1:5|1:6|4:3|1:B|50:3|1:5|18:6|1:5|4:6|12:5|22:6|5:5
4:6|52:3|2:5|54:6|2:5|1:6|5:5
4:6|51:3|2:5|19:6|1:7|35:6|8:5
6:6|48:3|2:5|55:6|9:5
7:6|47:3|2:5|54:6|10:5
7:6|47:3|2:5|53:6|11:5
]] } }
BOOT.K800_FRAMES[11] = { w = 120, h = 160, rle = { [[
42:1|57:2|21:1
42:1|57:2|21:1
42:1|57:2|21:1
42:1|58:2|20:1
32:1|70:2|18:1
32:1|71:2|17:1
32:1|10:2|2:1|60:2|16:1
32:1|8:2|4:1|34:2|1:5|25:2|16:1
24:1|11:2|1:1|2:2|3:1|37:2|4:5|1:2|1:5|1:2|7:5|14:2|3:1|5:2|6:1
24:1|11:2|2:1|40:2|16:5|22:2|5:1
24:1|34:2|1:5|16:2|22:5|18:2|2:1|1:2|2:1
14:1|1:2|9:1|6:2|1:1|16:2|1:5|1:2|1:5|1:2|1:5|1:2|10:5|11:2|25:5|16:2|5:1
12:1|1:2|1:1|2:2|6:1|21:2|20:5|10:2|29:5|14:2|4:1
11:1|5:2|6:1|20:2|21:5|10:2|9:5|3:6|1:5|2:6|1:5|4:6|11:5|14:2|2:1
9:1|7:2|1:1|9:2|2:1|12:2|23:5|10:2|7:5|15:6|11:5|14:2
4:1|12:2|1:1|22:2|24:5|9:2|6:5|19:6|10:5|13:2
3:1|35:2|27:5|3:2|1:5|1:2|6:5|24:6|10:5|10:2
3:1|1:2|1:1|30:2|19:5|6:7|6:5|3:6|2:5|24:6|4:7|6:6|5:5|10:2
3:1|30:2|14:5|26:7|7:6|5:7|11:6|6:7|4:6|4:5|10:2
2:1|30:2|9:5|10:7|2:3|22:7|1:6|3:7|7:6|2:7|8:6|9:7|3:6|3:5|9:2
30:2|8:5|7:7|17:3|1:7|3:3|18:7|5:6|3:7|4:6|10:7|3:6|4:5|7:2
2:2|1:1|25:2|7:5|8:7|3:3|12:8|5:3|2:8|2:3|17:7|8:6|1:7|6:6|8:7|5:6|3:5|5:2
27:2|5:5|6:7|8:3|19:8|1:3|1:7|2:5|17:7|5:6|1:7|8:6|10:7|4:6|2:5|4:2
24:2|6:5|6:7|5:3|23:8|1:3|2:7|2:5|6:7|1:6|10:7|5:6|1:7|10:6|8:7|5:6|4:5|1:2
21:2|7:5|5:7|3:3|27:8|2:3|2:7|2:5|13:7|2:6|2:7|6:6|1:7|9:6|10:7|3:6|4:5|1:2
20:2|7:5|4:7|4:3|28:8|1:3|4:7|1:5|13:7|3:6|1:7|6:6|2:7|8:6|10:7|4:6|4:5
19:2|6:5|4:7|5:3|28:8|1:3|19:7|10:6|3:7|8:6|10:7|4:6|3:5
17:2|7:5|4:7|4:3|30:8|20:7|1:6|1:7|8:6|3:7|8:6|9:7|2:6|1:7|2:6|3:5
16:2|7:5|4:7|2:3|32:8|1:3|24:7|6:6|3:7|5:6|14:7|4:6|2:5
15:2|6:5|4:7|3:3|32:8|1:3|1:7|2:5|16:7|1:6|5:7|6:6|3:7|8:6|11:7|4:6|2:5
12:2|8:5|5:7|2:3|33:8|1:7|1:5|15:7|4:6|4:7|2:6|1:7|2:6|5:7|9:6|10:7|6:6
12:2|6:5|4:7|3:3|34:8|1:3|18:7|4:6|4:7|3:6|3:7|1:6|2:7|7:6|12:7|6:6
9:2|8:5|4:7|3:3|34:8|21:7|1:6|1:7|2:6|13:7|1:6|20:7|3:6
8:2|8:5|3:7|4:3|32:8|24:7|3:6|35:7|3:6
7:2|7:5|4:7|4:3|31:8|64:7|3:6
7:2|6:5|5:7|2:3|31:8|66:7|3:6
2:5|4:2|6:5|4:7|3:3|28:8|73:7
2:5|3:2|6:5|4:7|3:3|26:8|76:7
2:5|3:2|5:5|5:7|2:3|26:8|77:7
3:2|6:5|5:7|3:3|25:8|78:7
2:2|6:5|6:7|2:3|23:8|1:5|80:7
2:2|5:5|5:7|3:3|24:8|81:7
1:2|5:5|5:7|4:3|23:8|49:7|1:8|8:7|3:5|21:7
6:5|3:7|3:3|24:8|1:7|1:5|46:7|7:8|6:7|4:5|2:7|4:8|13:7
5:5|3:7|3:3|25:8|34:7|2:6|9:7|11:8|6:7|4:5|3:7|4:8|11:7
4:5|4:7|1:3|26:8|31:7|6:6|7:7|17:8|10:7|4:8|10:7
4:5|3:7|1:3|26:8|30:7|6:6|8:7|20:8|5:7|2:5|2:7|5:8|2:7|2:5|4:7
4:5|3:7|1:3|24:8|32:7|4:6|8:7|23:8|9:7|4:8|2:7|4:5|2:7
3:5|3:7|1:3|25:8|32:7|4:6|6:7|27:8|7:7|5:8|2:7|4:5|1:7
2:5|3:7|1:3|26:8|32:7|3:6|6:7|29:8|8:7|2:8|4:7|4:5
1:5|3:7|2:3|25:8|16:7|2:6|13:7|3:6|6:7|32:8|8:7|1:8|4:7|4:5
1:5|3:7|1:3|25:8|6:7|1:6|10:7|2:6|21:7|35:8|12:7|3:5
2:7|2:3|25:8|7:7|2:6|23:7|1:6|6:7|39:8|5:7|2:8|3:7|3:5
2:7|2:3|24:8|7:7|1:6|1:7|2:6|21:7|1:6|6:7|43:8|2:7|4:8|2:7|2:5
1:7|2:3|25:8|4:7|1:6|3:7|1:6|1:7|1:C|17:7|4:6|6:7|50:8|2:7|2:5
2:7|1:3|24:8|5:7|1:6|3:7|4:C|16:7|3:6|6:7|52:8|2:7|1:5
1:7|2:3|21:8|5:7|2:C|3:6|1:7|5:C|15:7|4:6|4:7|54:8|2:7|1:5
2:3|20:8|3:7|1:6|7:C|3:7|4:C|5:7|1:6|6:7|7:6|3:7|55:8|2:7|1:5
2:3|19:8|2:7|10:C|9:7|1:6|1:7|2:6|5:7|4:6|5:7|58:8|2:7
1:3|16:8|5:7|11:C|9:7|1:6|2:7|1:6|4:7|3:6|5:7|60:8|2:7
14:8|4:7|2:6|12:C|3:7|2:6|13:7|3:6|4:7|62:8|1:7
2:8|1:3|3:8|2:3|7:7|2:6|15:C|3:7|2:6|9:7|5:6|5:7|63:8|1:7
5:3|7:7|19:C|1:7|1:C|1:7|3:6|9:7|3:6|6:7|64:8|1:7
8:7|3:6|5:C|3:7|12:C|1:7|1:C|1:7|1:6|1:7|1:6|6:7|1:C|4:6|5:7|66:8|1:7
10:7|21:C|3:7|1:6|4:7|1:C|1:7|2:C|1:6|7:7|69:8
1:6|6:7|24:C|3:7|2:6|3:7|4:6|7:7|70:8
2:6|1:7|2:6|3:7|23:C|3:7|2:6|2:7|2:6|7:7|73:8
2:7|2:6|27:C|7:7|1:6|6:7|75:8
3:7|1:6|28:C|1:7|5:6|6:7|76:8
3:7|1:6|29:C|1:6|6:7|80:8
3:7|1:6|26:C|1:6|4:C|4:7|81:8
1:6|1:7|1:6|5:7|24:C|4:7|84:8
2:6|6:7|23:C|1:7|88:8
1:7|1:6|6:7|21:C|2:7|89:8
1:7|1:6|6:7|20:C|1:7|91:8
1:6|1:7|1:6|5:7|10:C|1:7|6:C|2:7|93:8
1:6|1:7|1:6|5:7|15:C|1:7|96:8
1:6|1:7|2:6|4:7|12:C|2:7|98:8
1:6|1:7|4:6|3:7|4:C|1:7|3:C|3:7|100:8
2:7|2:6|1:7|2:6|2:7|5:C|3:7|103:8
2:7|2:6|2:7|1:6|2:7|2:6|4:7|105:8
7:7|1:6|4:7|108:8
8:7|112:8
4:3|116:8
120:8
120:8
120:8
120:8
120:8
120:8
120:8
120:8
120:8
120:8
120:8
120:8
120:8
120:8
120:8
120:8
119:8|1:5
119:8|1:5
119:8|1:5
118:8|2:5
118:8|2:5
118:8|2:5
117:8|3:5
117:8|3:5
117:8|3:5
116:8|4:5
115:8|5:5
115:8|5:5
1:5|113:8|6:5
1:5|112:8|7:5
2:5|111:8|7:5
2:5|110:8|8:5
3:5|85:8|5:7|18:8|9:5
4:5|80:8|8:7|19:8|9:5
4:5|71:8|13:7|23:8|9:5
5:5|69:8|11:7|25:8|10:5
5:5|105:8|10:5
6:5|102:8|11:5|1:2
7:5|101:8|11:5|1:2
8:5|99:8|12:5|1:2
9:5|97:8|12:5|2:2
10:5|94:8|14:5|2:2
11:5|92:8|15:5|2:2
12:5|90:8|15:5|3:2
12:5|89:8|15:5|4:2
1:2|12:5|87:8|15:5|5:2
2:2|12:5|85:8|15:5|6:2
4:2|12:5|82:8|15:5|7:2
4:2|13:5|80:8|15:5|8:2
6:2|12:5|77:8|17:5|7:2|1:1
7:2|13:5|75:8|15:5|10:2
8:2|13:5|71:8|18:5|10:2
8:2|15:5|68:8|17:5|12:2
9:2|15:5|66:8|17:5|13:2
11:2|15:5|63:8|17:5|14:2
11:2|16:5|2:7|58:8|18:5|15:2
13:2|16:5|1:7|55:8|19:5|16:2
15:2|16:5|1:7|50:8|21:5|17:2
17:2|18:5|45:8|20:5|19:2|1:1
18:2|19:5|39:8|24:5|18:2|2:1
21:2|20:5|33:8|23:5|21:2|2:1
22:2|23:5|26:8|25:5|19:2|5:1
24:2|30:5|1:8|41:5|19:2|5:1
26:2|70:5|19:2|5:1
30:2|64:5|21:2|1:1|1:2|3:1
32:2|58:5|27:2|3:1
34:2|52:5|27:2|1:1|3:2|3:1
38:2|44:5|30:2|2:1|3:2|3:1
40:2|42:5|31:2|1:1|3:2|3:1
47:2|17:5|2:2|1:5|10:2|5:5|35:2|3:1
2:1|107:2|5:1|3:2|3:1
3:1|108:2|5:1|1:2|3:1
2:1|108:2|7:1|3:2
2:1|106:2|9:1|3:2
1:1|106:2|5:1|1:2|5:1|2:2
1:1|105:2|13:1|1:2
]] } }
BOOT.K800_FRAMES[12] = { w = 120, h = 160, rle = { [[
80:1|2:2|38:1
80:1|6:2|34:1
80:1|8:2|8:1|2:2|22:1
78:1|14:2|5:1|1:2|22:1
74:1|1:2|1:1|20:2|1:1|2:2|21:1
74:1|1:2|1:1|22:2|22:1
74:1|1:2|1:1|24:2|20:1
74:1|29:2|17:1
74:1|30:2|16:1
72:1|34:2|14:1
44:1|20:2|8:1|36:2|12:1
43:1|21:2|8:1|36:2|12:1
38:1|71:2|11:1
36:1|74:2|10:1
31:1|80:2|1:1|1:2|7:1
27:1|2:2|1:1|83:2|7:1
27:1|88:2|5:1
21:1|2:2|1:1|30:2|3:5|60:2|3:1
22:1|29:2|12:5|55:2|2:1
21:1|19:2|27:5|52:2|1:1
20:1|18:2|31:5|51:2
16:1|19:2|32:5|53:2
16:1|16:2|36:5|52:2
16:1|15:2|36:5|53:2
15:1|12:2|39:5|54:2
12:1|14:2|40:5|54:2
11:1|14:2|41:5|5:2|1:5|48:2
11:1|12:2|42:5|6:2|1:5|48:2
7:1|1:2|1:1|13:2|41:5|57:2
6:1|14:2|43:5|57:2
6:1|13:2|40:5|1:7|3:5|4:2|1:5|1:2|1:5|50:2
6:1|11:2|19:5|4:7|1:5|1:7|21:5|3:2|6:5|48:2
3:1|13:2|18:5|1:7|1:5|2:7|19:5|1:7|4:5|5:2|3:5|50:2
15:2|15:5|4:7|28:5|2:2|2:5|1:2|3:5|50:2
2:1|12:2|14:5|7:7|35:5|50:2
13:2|15:5|4:7|38:5|50:2
12:2|17:5|4:7|37:5|8:2|2:5|1:2|21:5|18:2
11:2|17:5|2:7|40:5|10:2|24:5|4:2|1:5|1:2|2:5|8:2
10:2|17:5|3:7|42:5|2:2|1:5|2:2|35:5|1:2|1:5|6:2
9:2|17:5|2:7|89:5|3:2
8:2|18:5|2:7|92:5
7:2|19:5|1:7|50:5|5:7|38:5
6:2|20:5|1:7|49:5|10:7|24:5|1:7|9:5
5:2|21:5|1:7|44:5|2:7|1:5|1:7|1:5|7:7|20:5|7:7|10:5
5:2|20:5|2:7|33:5|1:7|9:5|10:7|1:5|10:7|13:5|7:7|9:5
4:2|21:5|1:7|25:5|1:7|4:5|9:7|3:5|25:7|13:5|2:7|1:5|2:7|9:5
4:2|21:5|1:7|21:5|1:7|1:5|47:7|10:5|1:7|3:5|2:7|3:5|3:2|2:5
2:2|23:5|1:7|17:5|53:7|11:5|1:7|1:5|4:7|2:5|5:2
2:2|41:5|55:7|10:5|6:7|2:5|4:2
2:2|37:5|61:7|9:5|5:7|3:5|3:2
1:2|38:5|35:7|6:8|26:7|2:5|7:7|2:5|3:2
1:2|36:5|35:7|10:8|34:7|1:5|3:2
25:5|1:7|9:5|36:7|15:8|29:7|3:5|2:2
23:5|1:7|10:5|36:7|18:8|26:7|1:5|1:7|2:5|2:2
23:5|1:7|3:5|3:7|2:5|36:7|20:8|29:7|1:5|2:2
26:5|31:7|1:8|9:7|23:8|27:7|2:5|1:2
24:5|3:7|2:5|1:7|1:5|34:7|28:8|24:7|2:5|1:2
21:5|3:7|2:5|2:7|3:5|33:7|31:8|23:7|1:5|1:2
20:5|2:7|8:5|33:7|37:8|19:7|1:5
17:5|2:7|11:5|31:7|47:8|11:7|1:5
15:5|2:7|12:5|31:7|52:8|7:7|1:5
11:5|6:7|12:5|30:7|55:8|5:7|1:5
9:5|1:7|18:5|30:7|57:8|4:7|1:5
28:5|29:7|59:8|3:7|1:5
2:2|26:5|27:7|61:8|4:7
5:2|23:5|25:7|63:8|4:7
5:2|23:5|23:7|65:8|4:7
5:2|23:5|21:7|68:8|3:7
2:2|1:5|1:2|24:5|18:7|71:8|3:7
2:2|1:5|1:2|30:5|9:7|74:8|3:7
4:2|26:5|12:7|76:8|2:7
2:2|26:5|11:7|79:8|2:7
2:2|23:5|11:7|82:8|2:7
2:2|22:5|11:7|83:8|2:7
2:2|22:5|9:7|1:5|84:8|2:7
2:2|19:5|10:7|87:8|2:7
2:2|19:5|7:7|90:8|2:7
3:2|14:5|9:7|92:8|2:7
4:2|8:5|3:7|1:5|8:7|94:8|2:7
6:2|6:5|12:7|95:8|1:7
4:2|8:5|4:7|2:5|5:7|96:8|1:7
8:5|2:7|7:5|6:7|96:8|1:7
18:5|5:7|95:8|2:7
17:5|6:7|95:8|2:7
16:5|7:7|95:8|2:7
15:5|8:7|95:8|2:7
15:5|8:7|95:8|2:7
15:5|8:7|95:8|2:7
12:5|11:7|94:8|3:7
12:5|11:7|94:8|3:7
11:5|13:7|54:8|2:7|37:8|3:7
11:5|13:7|52:8|8:7|33:8|2:7|1:5
10:5|14:7|49:8|14:7|29:8|2:7|2:5
9:5|15:7|47:8|19:7|26:8|2:7|2:5
9:5|15:7|44:8|23:7|23:8|3:7|3:5
8:5|16:7|44:8|24:7|23:8|2:7|3:5
7:5|18:7|41:8|26:7|22:8|3:7|3:5
7:5|18:7|39:8|28:7|22:8|3:7|3:5
7:5|19:7|37:8|29:7|22:8|3:7|3:5
7:5|19:7|38:8|28:7|21:8|4:7|3:5
6:5|21:7|38:8|27:7|20:8|4:7|4:5
6:5|22:7|39:8|25:7|18:8|5:7|5:5
4:5|25:7|39:8|25:7|16:8|4:7|7:5
4:5|6:7|3:8|5:7|1:8|11:7|38:8|25:7|15:8|5:7|7:5
4:5|6:7|3:8|4:7|1:8|13:7|38:8|23:7|14:8|5:7|9:5
4:5|11:7|4:8|14:7|35:8|23:7|15:8|6:7|8:5
4:5|11:7|7:8|8:7|2:8|3:7|34:8|20:7|17:8|6:7|8:5
4:5|10:7|3:8|3:7|2:8|9:7|2:8|2:7|34:8|20:7|14:8|8:7|9:5
4:5|11:7|1:8|5:7|1:8|9:7|2:8|3:7|33:8|1:7|2:8|16:7|12:8|11:7|4:5|1:7|3:5|1:2
5:5|9:7|2:8|5:7|1:8|10:7|1:8|8:7|28:8|1:7|2:8|9:7|18:8|12:7|4:5|1:7|3:5|1:2
5:5|9:7|3:8|4:7|1:8|1:7|1:8|12:7|1:8|4:7|28:8|1:7|3:8|10:7|13:8|14:7|5:5|1:7|2:5|2:2
5:5|9:7|3:8|4:7|1:8|14:7|1:8|5:7|2:8|2:7|23:8|1:7|3:8|11:7|3:8|1:7|3:8|19:7|4:5|1:7|3:5|2:2
4:5|5:7|1:8|5:7|4:8|17:7|5:8|1:7|1:8|6:7|15:8|1:7|4:8|1:7|8:8|1:7|7:8|23:7|9:5|2:2
4:5|12:7|2:8|20:7|5:8|11:7|4:8|1:7|4:8|12:7|1:8|30:7|11:5|3:2
6:5|36:7|1:8|45:7|3:5|7:7|1:5|5:7|13:5|3:2
7:5|35:7|1:8|7:7|1:5|39:7|1:5|1:7|3:5|2:7|1:5|6:7|12:5|4:2
1:2|6:5|81:7|6:5|8:7|13:5|5:2
1:2|7:5|77:7|8:5|9:7|12:5|6:2
2:2|6:5|59:7|22:5|13:7|12:5|6:2
2:2|7:5|58:7|18:5|16:7|12:5|7:2
3:2|6:5|93:7|10:5|8:2
4:2|7:5|90:7|10:5|9:2
5:2|6:5|89:7|10:5|10:2
5:2|6:5|89:7|10:5|10:2
6:2|6:5|86:7|11:5|11:2
8:2|6:5|84:7|10:5|12:2
8:2|7:5|81:7|12:5|12:2
9:2|6:5|81:7|11:5|13:2
10:2|5:5|82:7|9:5|14:2
12:2|4:5|79:7|10:5|15:2
12:2|6:5|73:7|13:5|16:2
13:2|6:5|71:7|12:5|18:2
1:1|13:2|6:5|68:7|13:5|19:2
3:1|13:2|6:5|65:7|13:5|20:2
3:1|14:2|6:5|63:7|13:5|21:2
6:1|12:2|7:5|57:7|16:5|22:2
6:1|14:2|7:5|55:7|14:5|18:2|3:1|2:2|1:1
6:1|15:2|7:5|54:7|13:5|20:2|2:1|2:2|1:1
9:1|14:2|8:5|49:7|14:5|20:2|6:1
11:1|13:2|9:5|43:7|16:5|22:2|6:1
11:1|16:2|11:5|33:7|18:5|21:2|1:1|1:2|8:1
11:1|17:2|12:5|28:7|20:5|22:2|10:1
14:1|18:2|11:5|23:7|21:5|23:2|10:1
16:1|17:2|51:5|24:2|12:1
17:1|19:2|46:5|24:2|14:1
17:1|22:2|39:5|28:2|14:1
17:1|25:2|37:5|27:2|14:1
18:1|30:2|27:5|31:2|14:1
22:1|82:2|16:1
24:1|80:2|16:1
30:1|74:2|16:1
32:1|72:2|16:1
32:1|68:2|20:1
38:1|57:2|1:1|2:2|22:1
46:1|50:2|24:1
48:1|4:2|8:1|28:2|2:1|1:2|3:1|1:2|25:1
67:1|2:2|1:1|17:2|33:1
70:1|2:2|8:1|4:2|2:1|1:2|33:1
70:1|1:2|11:1|1:2|37:1
82:1|1:2|37:1
]] } }
BOOT.K800_FRAMES[13] = { w = 120, h = 160, rle = { [[
120:1
120:1
120:1
120:1
120:1
120:1
120:1
120:1
120:1
120:1
120:1
120:1
120:1
120:1
120:1
120:1
53:1|7:2|60:1
53:1|7:2|60:1
35:1|1:2|4:1|4:2|1:1|9:2|2:1|12:2|21:1|10:2|9:1|2:2|10:1
35:1|1:2|4:1|28:2|8:1|34:2|10:1
32:1|48:2|2:1|27:2|11:1
32:1|48:2|2:1|27:2|11:1
32:1|36:2|6:1|1:2|6:1|28:2|11:1
32:1|36:2|6:1|2:2|5:1|28:2|11:1
24:1|44:2|6:1|2:2|5:1|22:2|17:1
24:1|44:2|14:1|17:2|21:1
18:1|50:2|14:1|7:2|21:1|4:2|6:1
18:1|50:2|14:1|7:2|21:1|4:2|6:1
18:1|49:2|15:1|6:2|22:1|4:2|6:1
18:1|49:2|15:1|7:2|22:1|7:2|2:1
18:1|49:2|17:1|5:2|28:1|3:2
18:1|49:2|15:1|1:2|1:1|2:2|1:1|2:2|28:1|3:2
10:1|57:2|17:1|2:2|31:1|3:2
10:1|65:2|35:1|6:2|1:1|3:2
10:1|65:2|34:1|11:2
10:1|66:2|1:1|1:2|22:1|2:2|8:1|10:2
6:1|72:2|32:1|3:2|1:1|6:2
6:1|73:2|31:1|10:2
6:1|74:2|4:1|5:2|11:1|8:2|2:1|10:2
6:1|75:2|18:1|1:2|10:1|6:2|1:1|3:2
6:1|83:2|7:1|24:2
5:1|84:2|7:1|24:2
5:1|89:2|2:1|24:2
3:1|91:2|2:1|24:2
4:1|116:2
4:1|49:2|1:5|1:2|9:5|56:2
50:2|6:5|7:7|2:5|55:2
47:2|5:5|12:7|2:5|2:2|7:5|45:2
44:2|2:5|17:7|13:5|42:2|2:1
43:2|3:5|17:7|15:5|40:2|2:1
42:2|2:5|20:7|10:5|3:7|1:5|40:2|2:1
39:2|4:5|10:7|7:8|4:7|8:5|5:7|3:5|38:2|2:1
39:2|2:5|7:7|13:8|3:7|4:5|11:7|1:5|38:2|2:1
37:2|3:5|6:7|15:8|19:7|2:5|37:2|1:1
36:2|3:5|6:7|16:8|20:7|2:5|37:2
35:2|4:5|5:7|16:8|22:7|1:5|37:2
34:2|3:5|6:7|17:8|22:7|3:5|35:2
33:2|3:5|6:7|16:8|25:7|3:5|34:2
33:2|2:5|6:7|13:8|30:7|2:5|34:2
33:2|2:5|5:7|13:8|32:7|1:5|34:2
31:2|3:5|5:7|11:8|23:7|2:5|11:7|1:5|33:2
31:2|3:5|5:7|10:8|26:7|1:5|10:7|2:5|32:2
30:2|3:5|5:7|11:8|38:7|2:5|31:2
30:2|2:5|6:7|10:8|23:7|5:8|11:7|2:5|31:2
29:2|4:5|5:7|10:8|16:7|13:8|11:7|1:5|31:2
29:2|5:5|3:7|11:8|14:7|16:8|10:7|1:5|31:2
4:1|25:2|6:5|4:7|8:8|13:7|19:8|9:7|2:5|30:2
4:1|25:2|6:5|5:7|5:8|14:7|21:8|8:7|2:5|30:2
8:1|26:2|1:5|23:7|22:8|8:7|3:5|29:2
8:1|26:2|2:5|21:7|24:8|7:7|3:5|29:2
8:1|26:2|1:5|20:7|5:8|3:0|11:8|1:0|6:8|7:7|3:5|29:2
8:1|26:2|1:5|17:7|7:8|7:0|7:8|3:0|5:8|7:7|3:5|29:2
2:1|32:2|1:5|8:7|2:8|2:7|12:8|8:0|6:8|3:0|6:8|6:7|3:5|29:2
2:1|32:2|3:7|21:8|12:0|3:8|3:0|6:8|6:7|3:5|29:2
2:1|31:2|1:5|2:7|14:8|19:0|3:8|4:0|6:8|6:7|3:5|29:2
2:1|29:2|4:5|1:7|7:8|2:0|5:8|18:0|4:8|4:0|6:8|6:7|3:5|29:2
2:1|24:2|9:5|2:7|6:8|5:0|7:8|6:0|11:8|4:0|6:8|6:7|3:5|29:2
2:1|24:2|10:5|1:7|6:8|6:0|23:8|4:0|6:8|6:7|3:5|29:2
1:1|25:2|1:5|1:7|8:5|1:7|6:8|6:0|23:8|3:0|7:8|5:7|4:5|29:2
26:2|3:5|1:7|6:5|1:7|7:8|5:0|23:8|3:0|6:8|6:7|4:5|29:2
27:2|9:5|1:7|7:8|5:0|23:8|2:0|7:8|6:7|5:5|28:2
27:2|9:5|2:7|7:8|5:0|22:8|2:0|7:8|5:7|5:5|29:2
26:2|10:5|2:7|8:8|5:0|21:8|1:0|8:8|3:7|7:5|29:2
26:2|11:5|1:7|9:8|6:0|27:8|4:7|7:5|29:2
26:2|11:5|2:7|10:8|5:0|25:8|3:7|9:5|29:2
27:2|9:5|4:7|10:8|4:0|24:8|5:7|2:5|1:7|4:5|30:2
27:2|9:5|5:7|12:8|2:0|22:8|6:7|1:5|3:7|3:5|30:2
27:2|9:5|6:7|35:8|6:7|1:5|2:7|3:5|31:2
27:2|9:5|7:7|32:8|6:7|2:5|3:7|3:5|31:2
28:2|8:5|8:7|30:8|7:7|2:5|3:7|2:5|32:2
29:2|8:5|8:7|28:8|6:7|5:5|1:7|3:5|32:2
29:2|8:5|9:7|25:8|7:7|9:5|33:2
29:2|7:5|12:7|20:8|9:7|10:5|33:2
30:2|5:5|16:7|15:8|9:7|2:5|2:2|7:5|34:2
31:2|3:5|38:7|2:5|6:2|6:5|34:2
31:2|4:5|7:7|1:5|1:2|1:5|24:7|2:5|8:2|1:5|1:2|4:5|35:2
32:2|3:5|8:7|9:5|1:7|1:5|11:7|3:5|14:2|2:5|36:2
33:2|4:5|8:7|2:5|31:2|1:5|41:2
35:2|1:5|1:2|1:5|11:7|3:5|24:2|4:5|40:2
36:2|3:5|13:7|2:5|22:2|2:5|42:2
36:2|4:5|14:7|6:5|15:2|3:5|42:2
38:2|3:5|20:7|1:5|1:7|3:5|1:7|9:5|44:2
40:2|3:5|26:7|5:5|46:2
5:2|1:5|6:7|31:2|2:5|24:7|4:5|47:2
4:2|2:7|5:5|32:2|1:5|1:2|2:5|22:7|1:5|50:2
4:2|2:7|11:2|5:5|5:2|5:5|12:2|4:5|17:7|1:5|2:7|1:5|4:2|3:5|6:2|4:5|4:2|4:5|5:2|1:5|11:2|3:5|6:2
4:2|2:7|9:2|7:7|1:5|2:2|1:5|7:7|2:2|2:5|5:2|1:5|3:2|3:5|16:7|2:5|1:7|1:5|2:2|6:5|2:2|2:5|1:7|1:5|3:7|1:5|2:2|1:5|5:7|1:5|2:2|1:5|6:7|1:5|2:2|1:5|6:7|1:5|4:2
4:2|4:7|3:5|3:2|1:5|2:7|1:5|2:2|1:5|2:7|2:2|2:7|1:5|2:2|1:5|2:7|2:2|2:7|4:2|1:5|1:7|1:5|4:2|1:5|8:7|2:5|4:7|2:5|1:2|2:7|1:5|1:2|4:5|5:2|2:5|7:2|1:5|2:7|7:2|2:7|2:5|2:2|2:7|2:2|2:7|1:5|3:2|2:7|4:2
5:2|7:7|2:2|2:7|1:5|4:2|2:7|2:2|2:7|4:2|2:7|2:2|2:7|4:2|1:5|1:7|1:5|5:2|8:7|2:2|1:5|1:7|2:5|3:2|1:5|1:7|1:5|1:2|3:5|6:2|1:5|1:7|4:5|3:2|1:5|1:7|5:5|3:2|2:7|4:2|2:7|2:2|2:7|4:2|1:5|1:7|4:2
10:2|2:7|1:5|1:2|2:7|1:5|4:2|2:7|1:2|1:5|2:7|4:2|2:7|2:2|2:7|4:2|2:7|1:5|5:2|2:7|1:5|7:2|1:5|2:7|1:5|3:2|1:5|1:7|1:5|1:2|1:5|1:7|7:2|1:5|6:7|3:2|6:7|1:5|2:2|2:7|4:2|2:7|2:2|2:7|4:2|1:5|1:7|4:2
10:2|1:5|1:7|1:5|1:2|2:7|1:5|4:2|2:7|1:2|1:5|2:7|4:2|2:7|2:2|2:7|4:2|1:5|1:7|1:5|5:2|2:7|1:5|7:2|1:5|1:7|1:5|4:2|1:5|1:7|1:5|1:2|1:5|1:7|11:2|1:5|2:7|1:5|3:2|1:5|2:2|1:5|2:7|2:2|2:7|4:2|2:7|2:2|2:7|4:2|1:5|1:7|4:2
9:2|1:5|2:7|1:5|1:2|1:5|1:7|1:5|4:2|2:7|1:2|1:5|2:7|4:2|2:7|2:2|2:7|1:5|3:2|2:7|1:5|5:2|3:7|1:5|6:2|1:5|1:7|1:5|4:2|1:5|1:7|1:5|1:2|1:5|1:7|1:5|11:2|2:7|1:5|6:2|1:5|2:7|2:2|2:7|4:2|2:7|2:2|2:7|4:2|1:5|1:7|4:2
4:2|1:5|7:7|1:5|1:2|1:5|7:7|1:5|1:2|1:5|2:7|4:2|2:7|2:2|8:7|1:5|5:2|1:5|7:7|1:5|2:2|2:5|4:2|1:5|1:7|1:5|2:2|6:7|1:5|1:2|1:5|6:7|3:2|7:7|2:2|8:7|2:2|2:7|4:2|1:5|1:7|4:2
5:2|6:5|4:2|7:5|3:2|2:5|5:2|1:5|3:2|5:5|2:7|1:5|7:2|6:5|10:2|1:5|4:2|5:5|2:2|6:5|4:2|6:5|5:2|5:5|3:2|2:5|5:2|1:5|4:2
41:2|2:7|1:5|76:2
36:2|1:5|6:7|74:2|1:1|2:2
37:2|6:5|77:2
120:2
120:2
120:2
118:2|1:1|1:2
118:2|1:1|1:2
118:2|1:1|1:2
118:2|1:1|1:2
110:2|2:1|4:2|4:1
110:2|2:1|4:2|4:1
110:2|3:1|2:2|5:1
8:1|102:2|3:1|2:2|5:1
11:1|99:2|10:1
11:1|99:2|10:1
10:1|100:2|10:1
10:1|100:2|10:1
12:1|97:2|11:1
12:1|97:2|11:1
10:1|2:2|2:1|94:2|12:1
14:1|90:2|16:1
17:1|87:2|16:1
17:1|87:2|16:1
18:1|84:2|18:1
18:1|84:2|18:1
23:1|73:2|24:1
23:1|73:2|24:1
18:1|1:2|4:1|1:2|4:1|68:2|24:1
18:1|1:2|4:1|1:2|4:1|68:2|24:1
32:1|64:2|24:1
39:1|57:2|24:1
43:1|53:2|24:1
46:1|22:2|6:1|22:2|24:1
22:1|2:2|11:1|1:2|10:1|30:2|2:1|4:2|38:1
46:1|8:2|18:1|4:2|2:1|4:2|38:1
49:1|3:2|12:1|3:2|11:1|4:2|20:1|1:2|17:1
49:1|3:2|12:1|3:2|11:1|4:2|20:1|1:2|17:1
42:1|2:2|6:1|2:2|2:1|8:2|2:1|2:2|2:1|4:2|6:1|4:2|38:1
80:1|1:2|39:1
120:1
120:1
120:1
120:1
52:1|1:2|67:1
52:1|1:2|67:1
]] } }
BOOT.K800_FRAMES[14] = { w = 120, h = 160, rle = { [[
120:1
120:1
120:1
120:1
120:1
120:1
120:1
120:1
120:1
120:1
120:1
120:1
120:1
120:1
120:1
120:1
120:1
120:1
108:1|2:2|10:1
57:1|3:2|48:1|2:2|10:1
66:1|1:2|53:1
66:1|1:2|53:1
120:1
120:1
120:1
120:1
120:1
120:1
18:1|2:2|100:1
120:1
120:1
120:1
120:1
120:1
120:1
120:1
120:1
120:1
120:1
120:1
120:1
41:1|3:2|76:1
120:1
120:1
120:1
120:1
52:1|12:2|56:1
52:1|14:2|54:1
48:1|22:2|50:1
46:1|2:2|3:5|4:2|4:5|12:2|49:1
42:1|4:2|1:5|6:7|7:8|1:C|1:7|11:2|47:1
42:1|3:2|1:5|4:7|3:8|7:0|1:F|1:C|1:7|13:2|44:1
41:1|3:2|4:7|1:C|3:8|9:0|1:F|1:7|15:2|42:1
41:1|1:2|1:5|3:7|1:C|1:8|1:F|1:8|2:7|1:8|9:0|1:C|15:2|42:1
39:1|2:2|1:5|2:7|1:C|1:8|1:F|2:0|1:8|2:7|1:8|9:0|1:C|16:2|41:1
39:1|1:2|1:5|2:7|1:C|1:8|4:0|2:8|1:C|1:8|6:0|3:8|1:7|17:2|40:1
37:1|2:2|1:5|2:7|1:C|1:F|6:0|2:8|1:7|9:8|1:7|18:2|39:1
36:1|3:2|1:7|2:C|1:F|5:0|3:8|3:7|7:8|1:7|19:2|39:1
36:1|2:2|1:7|2:C|1:8|5:0|3:8|5:7|5:8|1:7|21:2|38:1
36:1|2:2|1:7|2:C|1:F|4:0|2:8|7:7|5:8|1:7|21:2|38:1
35:1|2:2|1:7|2:C|1:F|4:0|2:8|2:7|1:5|5:7|4:8|1:7|20:2|1:5|2:2|37:1
35:1|2:2|1:7|2:C|1:8|1:0|4:8|2:7|1:5|2:2|5:7|1:8|2:7|1:5|20:2|2:5|1:2|37:1
35:1|1:2|1:7|2:C|7:8|2:7|1:5|2:2|1:5|6:7|1:5|20:2|2:5|2:7|1:2|36:1
35:1|1:2|3:C|6:8|4:7|2:5|7:7|1:5|7:2|1:5|2:7|3:C|1:7|6:2|1:5|3:7|1:2|36:1
34:1|2:2|3:C|7:8|10:7|1:5|7:2|2:7|3:8|1:F|1:0|1:F|1:8|1:C|1:7|4:5|4:7|1:5|1:2|35:1
34:1|2:2|3:C|7:8|9:7|1:5|6:2|2:7|3:8|7:0|1:8|2:7|2:5|5:7|1:2|35:1
34:1|1:2|1:7|3:C|8:8|8:7|5:2|2:7|4:8|9:0|1:8|8:7|1:2|35:1
34:1|1:2|5:C|7:8|1:C|6:7|2:5|1:2|2:5|2:7|4:8|11:0|1:8|7:7|1:2|35:1
34:1|1:2|6:C|4:8|3:C|5:7|4:5|2:7|5:8|12:0|1:8|1:C|6:7|1:2|35:1
34:1|1:2|12:C|11:7|6:8|13:0|1:8|6:7|1:2|35:1
34:1|1:2|2:C|1:8|9:C|9:7|7:8|14:0|1:8|1:C|5:7|1:2|35:1
34:1|1:2|2:C|5:8|6:C|6:7|9:8|13:0|3:8|3:7|2:C|1:2|35:1
33:1|2:2|2:C|8:8|6:C|10:8|15:0|3:8|2:7|3:C|1:2|35:1
33:1|2:2|2:C|22:8|17:0|3:8|1:7|4:C|1:2|35:1
34:1|1:2|1:7|1:C|21:8|18:0|3:8|5:C|1:5|35:1
34:1|1:2|1:7|1:C|1:F|18:8|20:0|3:8|5:C|1:2|35:1
34:1|1:2|1:7|1:C|19:8|19:0|4:8|4:C|1:7|1:2|35:1
35:1|1:2|1:C|6:8|31:0|4:8|5:C|1:7|1:2|35:1
35:1|1:2|1:C|1:F|6:8|30:0|4:8|5:C|1:2|36:1
36:1|1:7|2:F|5:8|29:0|5:8|4:C|1:7|1:2|36:1
35:1|2:2|1:C|2:F|4:8|29:0|4:8|5:C|1:7|1:2|36:1
36:1|1:2|1:7|1:8|1:F|6:8|26:0|5:8|5:C|1:5|1:2|36:1
36:1|2:2|1:C|1:F|7:8|24:0|5:8|5:C|1:7|1:2|37:1
36:1|2:2|1:7|2:F|7:8|22:0|5:8|6:C|1:5|1:2|37:1
38:1|1:2|1:C|3:F|7:8|19:0|6:8|5:C|1:7|1:2|38:1
38:1|1:2|1:5|1:C|3:F|1:8|2:C|1:7|2:C|2:8|16:0|6:8|1:F|5:C|2:2|38:1
39:1|1:2|1:7|1:C|3:F|2:8|4:7|1:C|3:8|1:F|10:0|7:8|4:F|2:C|3:2|38:1
40:1|1:2|1:C|4:F|1:8|1:C|6:7|1:C|6:8|2:0|9:8|5:F|1:C|1:7|2:2|1:1|1:2|37:1
41:1|1:2|1:7|5:F|2:C|6:7|14:8|6:F|1:C|1:7|3:2|1:1|2:2|36:1
41:1|2:2|1:7|6:F|2:C|4:7|1:C|12:8|6:F|1:C|1:5|3:2|4:1|1:2|35:1
42:1|2:2|1:7|1:C|8:F|13:8|7:F|1:C|1:2|44:1
44:1|2:2|1:7|25:F|1:C|1:7|1:2|45:1
45:1|2:2|1:7|1:C|21:F|1:C|1:7|1:5|1:2|46:1
48:1|1:5|1:7|2:C|16:F|2:C|1:7|1:2|48:1
49:1|2:2|1:5|1:7|3:C|9:F|2:C|1:7|2:2|50:1
52:1|2:2|1:5|10:7|3:2|52:1
120:1
120:1
120:1
120:1
120:1
51:1|6:2|63:1
4:1|1:2|1:5|6:7|1:2|37:1|1:2|6:5|2:2|7:1|1:2|1:7|1:2|51:1
3:1|1:2|1:7|1:C|2:F|2:C|1:F|1:C|1:2|35:1|1:2|1:7|1:C|6:F|1:C|1:2|6:1|1:2|1:7|2:C|1:2|50:1
3:1|1:2|1:C|1:F|5:C|1:7|1:2|35:1|1:2|1:C|1:F|6:C|1:7|1:2|7:1|1:5|2:7|1:2|50:1
3:1|1:2|1:C|1:F|1:7|6:2|1:1|1:2|2:7|4:C|1:7|1:2|1:1|2:2|1:7|4:C|1:7|1:2|1:1|1:2|2:5|1:2|3:1|1:2|1:5|1:2|4:1|1:5|1:C|1:F|1:7|6:2|2:1|1:7|3:C|1:7|1:2|1:7|1:C|1:7|1:2|1:1|1:2|1:7|4:C|1:5|1:1|1:2|3:7|3:C|1:2|1:1|1:2|1:5|5:C|1:7|1:2|1:1|1:2|6:7|1:2|1:1|2:2|2:7|2:C|2:7|1:2|4:1
3:1|1:2|1:C|1:F|1:7|5:2|2:1|1:7|1:C|2:F|1:C|3:F|1:C|1:2|1:7|1:C|3:F|1:C|2:F|1:C|1:2|1:5|2:C|1:5|2:1|1:2|2:C|1:7|3:1|1:2|1:5|1:C|1:F|1:7|5:2|2:1|1:5|1:C|1:F|3:C|1:2|1:7|1:C|1:7|1:2|1:7|1:C|1:F|4:C|1:7|1:2|1:C|3:F|3:C|1:7|1:2|1:7|1:C|2:F|4:C|1:5|1:2|2:C|2:F|1:C|1:F|2:C|1:5|1:2|1:C|2:F|1:C|1:F|1:C|1:F|1:C|1:5|3:1
3:1|1:2|1:C|1:F|5:C|1:7|1:2|1:1|1:C|1:F|1:C|3:7|1:C|1:F|1:C|2:7|1:F|1:C|3:7|3:C|1:7|1:5|2:C|1:5|2:1|1:2|1:C|1:F|1:7|1:2|2:1|2:2|1:C|1:F|6:C|1:5|1:2|1:7|1:F|1:C|2:7|1:5|1:2|1:C|1:F|1:C|1:2|1:7|1:F|1:C|4:7|1:2|1:7|1:C|1:F|1:C|4:7|2:2|1:C|1:F|1:C|4:7|2:2|1:7|2:C|4:7|1:C|1:F|1:7|1:5|1:C|1:F|1:C|3:7|1:C|1:F|1:7|3:1
3:1|1:2|1:7|5:C|2:F|1:7|1:2|1:C|1:F|1:C|2:2|1:1|1:5|1:C|1:F|2:7|1:F|1:C|1:2|2:1|1:2|2:C|2:7|2:C|1:5|2:1|1:2|1:C|1:F|1:7|1:2|3:1|1:5|1:C|2:F|5:C|1:7|1:2|1:C|1:F|1:C|2:2|2:1|1:C|1:F|1:C|1:2|1:C|1:F|1:C|1:5|1:2|2:1|1:2|1:5|1:C|1:F|2:C|2:7|1:5|1:2|1:1|1:C|1:F|2:C|3:7|2:2|1:C|1:F|1:C|1:2|2:1|1:2|1:C|1:F|2:7|2:C|1:7|3:2|1:C|1:F|1:7|3:1
3:1|3:2|4:7|1:C|1:F|1:C|1:2|1:C|1:F|1:C|1:2|2:1|1:5|1:C|1:F|2:7|1:F|1:C|1:2|2:1|1:2|2:C|2:7|2:C|1:5|2:1|1:2|1:C|1:F|1:7|1:2|3:1|1:5|1:C|1:F|1:C|1:7|4:5|2:2|1:C|1:F|1:C|1:2|2:1|1:2|1:C|1:F|1:C|1:2|1:C|1:F|1:C|2:2|2:1|2:2|1:7|1:C|4:F|1:C|1:7|1:1|1:7|1:C|4:F|1:C|1:7|1:2|1:C|1:F|1:C|1:2|2:1|1:2|1:C|1:F|2:7|2:C|1:5|1:1|2:2|1:C|1:F|1:7|3:1
3:1|3:2|3:1|1:2|1:C|1:F|1:C|1:2|1:C|1:F|1:C|1:2|2:1|1:7|2:C|2:7|1:F|1:C|1:2|2:1|1:2|2:C|2:7|2:C|1:5|2:1|1:2|1:C|1:F|1:7|1:2|3:1|1:5|1:C|1:F|1:7|7:2|1:C|1:F|1:C|1:2|2:1|1:2|1:C|1:F|1:C|1:2|1:C|1:F|1:C|1:2|5:1|1:2|4:7|1:C|1:F|1:7|3:2|3:7|1:C|1:F|1:C|2:7|1:F|1:C|1:2|2:1|1:2|1:C|1:F|2:7|2:C|1:5|2:1|1:2|1:C|1:F|1:7|3:1
4:1|6:7|1:C|1:F|1:C|1:2|1:C|1:F|1:C|1:5|2:2|1:7|1:F|1:C|2:7|1:F|1:C|1:2|2:1|1:2|2:C|1:7|1:5|1:C|1:F|1:7|2:5|1:7|1:C|1:F|1:7|1:2|3:1|1:2|1:C|1:F|1:C|4:7|1:5|2:2|1:C|1:F|1:C|1:2|3:1|1:C|1:F|1:C|1:2|1:C|1:F|1:C|1:7|3:5|4:2|2:5|1:7|1:C|1:F|1:C|5:2|1:5|1:7|2:C|2:7|1:F|1:C|1:5|2:2|1:5|1:C|1:F|2:7|2:C|1:5|2:1|1:2|1:C|1:F|1:7|3:1
3:1|1:2|1:C|6:F|1:C|1:7|1:2|1:7|1:C|1:F|4:C|1:F|1:C|1:2|1:7|1:F|1:C|1:2|2:1|1:2|2:C|1:7|1:2|1:C|2:F|3:C|2:F|1:7|2:2|1:1|2:2|1:7|1:C|5:F|2:C|1:5|1:7|1:F|1:C|1:2|3:1|1:C|1:F|1:C|1:2|1:7|1:C|4:F|1:C|2:7|5:C|2:F|1:7|1:2|5:C|2:F|1:C|1:2|1:5|1:C|2:F|3:C|1:F|1:C|2:7|2:C|1:5|2:1|1:2|1:C|1:F|1:7|3:1
3:1|1:2|1:7|5:C|2:7|1:2|1:1|1:2|2:7|4:C|1:7|1:5|1:2|1:5|1:C|1:7|1:2|2:1|1:2|2:7|1:2|1:1|1:5|1:7|5:C|1:F|1:7|1:2|4:1|1:2|1:7|5:C|2:7|1:2|1:5|2:7|1:2|3:1|1:7|1:C|1:7|2:2|1:7|5:C|1:5|1:2|1:7|5:C|1:7|1:2|1:1|1:7|6:C|1:5|2:2|1:5|6:C|1:7|2:2|2:7|1:2|3:1|1:7|1:C|1:5|3:1
3:2|1:1|9:2|2:1|7:2|2:1|3:2|4:1|2:2|2:1|5:2|1:5|1:C|1:F|1:7|1:2|4:1|13:2|4:1|2:2|3:1|7:2|1:1|8:2|1:1|8:2|3:1|7:2|1:1|4:2|3:1|3:2|3:1
3:2|2:1|1:2|19:1|2:2|7:1|1:2|1:5|5:C|2:F|1:7|5:1|2:2|64:1|1:2|4:1
4:2|1:1|1:2|18:1|4:2|7:1|1:2|6:C|1:7|1:2|5:1|1:2|62:1|4:2|4:1
4:2|32:1|7:2|30:1|7:2|31:1|5:2|4:1
6:2|1:1|1:2|65:1|7:2|31:1|5:2|4:1
6:2|1:1|1:2|65:1|7:2|31:1|5:2|4:1
6:2|7:1|2:2|61:1|4:2|12:1|12:2|7:1|5:2|4:1
6:2|14:1|4:2|53:1|3:2|12:1|13:2|15:1
6:2|14:1|4:2|53:1|3:2|12:1|13:2|15:1
6:2|14:1|4:2|53:1|3:2|12:1|13:2|15:1
5:2|12:1|3:2|100:1
4:2|13:1|3:2|100:1
4:2|14:1|2:2|100:1
18:1|2:2|100:1
120:1
97:1|3:2|20:1
97:1|3:2|20:1
97:1|3:2|20:1
96:1|4:2|20:1
93:1|7:2|20:1
93:1|7:2|20:1
93:1|3:2|24:1
34:1|1:2|57:1|4:2|24:1
34:1|1:2|54:1|7:2|24:1
120:1
120:1
120:1
120:1
120:1
120:1
120:1
120:1
120:1
120:1
22:1|2:2|11:1|1:2|84:1
120:1
66:1|1:2|53:1
66:1|1:2|53:1
42:1|2:2|36:1|2:2|38:1
80:1|1:2|39:1
120:1
120:1
120:1
120:1
120:1
120:1
]] } }




-- [K800_FRAME_INSERT_ANCHOR]


for i = 1, #BOOT.K800_FRAMES do
  if BOOT.K800_FRAMES[i] then BOOT.K800_FRAMES[i].pal = BOOT.K800_PAL end
end

function BOOT.drawRle84(sparseRows, x0, y0, px, ink)
  for r, line in pairs(sparseRows) do
    local col = 0
    local py = y0 + (r - 1) * px
    for cntStr, ch in string.gmatch(line, "(%d+)([.#])") do
      local cnt = tonumber(cntStr) or 0
      if ch == "#" and cnt > 0 and col < 84 then
        ui.drawRectFilled(vec2(x0 + col * px, py), vec2(x0 + math.min(84, col + cnt) * px, py + px), ink, 0)
      end
      col = col + cnt
    end
  end
end

function BOOT.drawOem(lcdX, lcdY, lcdW, lcdH, pal, p)
  local lit = (p >= 0.12)
  local bgCol = lit and pal.lcdBg or rgbm(0.54, 0.56, 0.47, 0.99)
  local glowCol = lit and rgbm(0.95, 0.72, 0.24, 1.00) or rgbm(0.58, 0.60, 0.51, 1.00)
  local shdCol = lit and rgbm(0.32, 0.22, 0.06, 0.85) or rgbm(0.36, 0.38, 0.31, 0.65)
  local ink = pal.lcdInk

  ui.drawRectFilled(vec2(lcdX, lcdY), vec2(lcdX + lcdW, lcdY + lcdH), bgCol, 0)
  ui.drawRectFilled(vec2(lcdX + UTIL.sc(6), lcdY + UTIL.sc(5)), vec2(lcdX + lcdW - UTIL.sc(6), lcdY + lcdH - UTIL.sc(5)), glowCol, UTIL.sc(3))
  local shdW = math.max(2, math.floor(UTIL.sc(2.8)))
  ui.drawRectFilled(vec2(lcdX, lcdY), vec2(lcdX + lcdW, lcdY + shdW), shdCol, 0)
  ui.drawRectFilled(vec2(lcdX, lcdY + shdW), vec2(lcdX + shdW, lcdY + lcdH), shdCol, 0)
  ui.drawRect(vec2(lcdX, lcdY), vec2(lcdX + lcdW, lcdY + lcdH), ink, 0, 1.0)

  local px = math.min((lcdW - UTIL.sc(8)) / 101, (lcdH - UTIL.sc(6)) / 80)
  local gx = lcdX + (lcdW - 101 * px) * 0.5
  local gy = lcdY + (lcdH - 80 * px) * 0.5
  LCDSL45.clear(0)
  if p < 0.12 then
    LCDSL45.fillRect(0, 0, 101, math.floor((p / 0.12) * 80), 1)
  elseif p < 0.65 and #LCDSL45.BOOT_FRAMES > 0 then
    local fIdx = math.min(#LCDSL45.BOOT_FRAMES, math.floor(((p - 0.12) / 0.53) * #LCDSL45.BOOT_FRAMES) + 1)
    for _, seg in ipairs({ LCDSL45.BOOT_FRAMES[fIdx], LCDSL45.BOOT_WORDMARK }) do
      for rStr, line in string.gmatch(seg or "", "(%d+):([^|]+)") do
        local r, col = tonumber(rStr) or 1, 0
        for cntStr, ch in string.gmatch(line, "(%d+)([.#])") do
          local cnt = tonumber(cntStr) or 0
          if ch == "#" and cnt > 0 then LCDSL45.fillRect(col, r - 1, cnt, 1, 1) end
          col = col + cnt
        end
      end
    end
  elseif type(LCDSL45.SPLASH_SL45) == "string" and LCDSL45.SPLASH_SL45 ~= "" then
    LCDSL45.blitRle(LCDSL45.SPLASH_SL45, 0, 17, 1)
  else
    LCDSL45.drawText("DBWORKS", 30, 32, 1)
  end
  LCDSL45.render(gx, gy, px, ink)
end

function BOOT.draw(lcdX, lcdY, lcdW, lcdH, pal)
  local p = 1.0 - (STATE.bootTimer / math.max(0.1, STATE.bootDur))
  local id = STORE.skinId
  local midX, midY = lcdX + lcdW * 0.5, lcdY + lcdH * 0.5

  if id == "nokia_3320" then
    local bow = UTIL.sc(3.2)
    ui.pathClear()
    ui.pathLineTo(vec2(lcdX, lcdY + UTIL.sc(2)))
    ui.pathLineTo(vec2(lcdX + lcdW * 0.25, lcdY - bow * 0.6))
    ui.pathLineTo(vec2(midX, lcdY - bow))
    ui.pathLineTo(vec2(lcdX + lcdW * 0.75, lcdY - bow * 0.6))
    ui.pathLineTo(vec2(lcdX + lcdW, lcdY + UTIL.sc(2)))
    ui.pathLineTo(vec2(lcdX + lcdW, lcdY + lcdH - UTIL.sc(2)))
    ui.pathLineTo(vec2(lcdX + lcdW * 0.75, lcdY + lcdH + bow * 0.6))
    ui.pathLineTo(vec2(midX, lcdY + lcdH + bow))
    ui.pathLineTo(vec2(lcdX + lcdW * 0.25, lcdY + lcdH + bow * 0.6))
    ui.pathLineTo(vec2(lcdX, lcdY + lcdH - UTIL.sc(2)))
    ui.pathFillConvex(pal.lcdBg)

    local px = UTIL.sc(1.66)
    local gx = lcdX + (lcdW - 84 * px) * 0.5
    local gy = lcdY + (lcdH - 48 * px) * 0.5
    local elapsed = STATE.bootDur - STATE.bootTimer
    LCD3320.clear(0)
    if elapsed < 0.35 then
      local sweep = math.floor((elapsed / 0.35) * 48)
      LCD3320.fillRect(0, 0, 84, sweep, 1)
    else
      local animT = math.min(1.0, (elapsed - 0.35) / 1.60)
      local fIdx = math.min(33, math.floor(animT * 32) + 1)
      local frame = BOOT.NOKIA_FRAMES[fIdx] or BOOT.NOKIA_FRAMES[#BOOT.NOKIA_FRAMES]
      for r, line in pairs(frame) do
        local col = 0
        for cntStr, ch in string.gmatch(line, "(%d+)([.#])") do
          local cnt = tonumber(cntStr) or 0
          if ch == "#" and cnt > 0 then LCD3320.fillRect(col, r - 1, cnt, 1, 1) end
          col = col + cnt
        end
      end
    end
    LCD3320.render(gx, gy, px, pal.lcdInk)
    elseif id == "se_k800i" then
    ui.drawRectFilled(vec2(lcdX, lcdY), vec2(lcdX + lcdW, lcdY + lcdH), rgbm(0.01, 0.02, 0.04, 1.0), 0)
    local elapsed = STATE.bootDur - STATE.bootTimer
    local spDur = STATE.k800SplashDur or 0.8
    local fadeDur = 0.25
    if elapsed < (spDur + fadeDur) and K800_SPRITES.boot_k800_splash then
      local sp = K800_SPRITES.boot_k800_splash
      UTIL.drawBakedSprite(sp, lcdX, lcdY, lcdW / sp.w, lcdH / sp.h, lcdX, lcdY, lcdX + lcdW, lcdY + lcdH)
      if elapsed > spDur then
        local a = math.min(1.0, (elapsed - spDur) / fadeDur)
        ui.drawRectFilled(vec2(lcdX, lcdY), vec2(lcdX + lcdW, lcdY + lcdH), rgbm(0.01, 0.02, 0.04, a), 0)
      end
    elseif BOOT.K800_FRAMES and #BOOT.K800_FRAMES > 0 then
      local frames = BOOT.K800_FRAMES
      local animT = math.min(1.0, math.max(0, elapsed - spDur - fadeDur) / 1.50)
      local fIdx = math.min(#frames, math.floor(animT * (#frames - 1)) + 1)
      local fr = frames[fIdx] or frames[#frames]
      if fr then
        local fw, fh = fr.w or 120, fr.h or 160
        UTIL.drawBakedSprite(fr, lcdX, lcdY, lcdW / fw, lcdH / fh, lcdX, lcdY, lcdX + lcdW, lcdY + lcdH)
      end
    else
      local orbR = UTIL.sc(14 + math.sin(p * math.pi) * 6)
      ui.drawCircleFilled(vec2(midX, midY - UTIL.sc(16)), orbR, rgbm(0.18, 0.78, 0.42, 0.85), 20)
      ui.drawCircle(vec2(midX, midY - UTIL.sc(16)), orbR + UTIL.sc(3), pal.lcdInk, 20, 1.4)
      local m = UTIL.measure("Sony Ericsson", 12)
      UTIL.drawTxt(vec2(midX - m.x * 0.5, midY + UTIL.sc(8)), "Sony Ericsson", pal.lcdInk, 12)
    end
    UTIL.drawK800TftGlass(lcdX, lcdY, lcdW, lcdH)
  elseif id == "moto_razr_v3" then
    local blk = rgbm(0.01, 0.02, 0.04, 1.0)
    ui.drawRectFilled(vec2(lcdX, lcdY), vec2(lcdX + lcdW, lcdY + lcdH), blk, 0)
    local elapsed = STATE.bootDur - STATE.bootTimer
    local spDur = STATE.razrSplashDur or 0.7
    local blkDur = 0.55
    if elapsed < spDur and RAZR_SPRITES and RAZR_SPRITES.boot_bios_cl then
      local sp = RAZR_SPRITES.boot_bios_cl
      local bw, bh = lcdW * (sp.w / 176.0), lcdH * (sp.h / 220.0)
      UTIL.drawBakedSprite(sp, midX - bw * 0.5, midY - bh * 0.5, bw / sp.w, bh / sp.h, lcdX, lcdY, lcdX + lcdW, lcdY + lcdH)
    elseif elapsed >= (spDur + blkDur) and RAZR_SPRITES then
      local t = elapsed - spDur - blkDur
      local f1, f8 = RAZR_SPRITES.boot_cingular_anim_1, RAZR_SPRITES.boot_cingular_anim_8
      if t < 1.30 and f1 then
        UTIL.drawBakedSprite(f1, lcdX, lcdY, lcdW / f1.w, lcdH / f1.h, lcdX, lcdY, lcdX + lcdW, lcdY + lcdH)
        if t > 0.85 then
          local a = math.min(1.0, (t - 0.85) / 0.45)
          ui.drawRectFilled(vec2(lcdX, lcdY), vec2(lcdX + lcdW, lcdY + lcdH), rgbm(0.01, 0.02, 0.04, a), 0)
        end
      elseif f8 then
        UTIL.drawBakedSprite(f8, lcdX, lcdY, lcdW / f8.w, lcdH / f8.h, lcdX, lcdY, lcdX + lcdW, lcdY + lcdH)
        if t < 1.75 then
          local a = math.max(0.0, 1.0 - (t - 1.30) / 0.45)
          ui.drawRectFilled(vec2(lcdX, lcdY), vec2(lcdX + lcdW, lcdY + lcdH), rgbm(0.01, 0.02, 0.04, a), 0)
        elseif t > 2.45 then
          local a = math.min(1.0, (t - 2.45) / 0.45)
          ui.drawRectFilled(vec2(lcdX, lcdY), vec2(lcdX + lcdW, lcdY + lcdH), rgbm(0.01, 0.02, 0.04, a), 0)
        end
      end
    end
    UTIL.drawTftGlass(lcdX, lcdY, lcdW, lcdH, 176, 220)
  else
    BOOT.drawOem(lcdX, lcdY, lcdW, lcdH, pal, p)
  end
end

-- === 04. LEGACY SKELETON BACKBONE (FALLBACK UI & INPUT ROUTER) ==============
local SKELETON = {}

function SKELETON.dispatch(action)
  UTIL.playChirp()

  if (STATE.bootTimer or 0) > 0 and action ~= "TOGGLE_EXPAND" then
    STATE.bootTimer = 0
    return
  end

  if STORE.skinId == "se_k800i" and STATE.screen == "IDLE" and STATE.seAsleep and action ~= "TOGGLE_EXPAND" then
    STATE.seAsleep = false
    STATE.seIdleTimer = 0
    return
  end
  STATE.seIdleTimer = 0
    if STORE.skinId == "legacy_stock" and (STATE.oemIdleTimer or 0) > 16.0 and action ~= "TOGGLE_EXPAND" then
    STATE.oemIdleTimer = 0
    return
  end
  STATE.oemIdleTimer = 0
  if STORE.skinId == "legacy_stock" and action == "SOFTKEY_R" and STATE.screen ~= "IDLE" and STATE.screen ~= "HOME" and not STATE.smsThread then
    STATE.oemWaitTimer = 0.2 + math.random() * 0.8
  end
  if STORE.skinId == "nokia_3320" and (STATE.nokiaIdleTimer or 0) > 20.0 and action ~= "TOGGLE_EXPAND" then
    STATE.nokiaIdleTimer = 0
    return
  end
  STATE.nokiaIdleTimer = 0
  if STORE.skinId == "moto_razr_v3" then
    STATE.razrElTimer = 3.5
  end

  if action == "TOGGLE_EXPAND" then
    STATE.expanded = not STATE.expanded
    if not STATE.expanded then
      STATE.smsMode = "LIST"
      STATE.phoneMode = "LIST"
      STATE.editQuickIdx = nil
    end
    return
  elseif action == "HOME" then
    STATE.smsMode = "LIST"
    STATE.phoneMode = "LIST"
    STATE.editQuickIdx = nil
    if (STORE.skinId == "nokia_3320" or STORE.skinId == "se_k800i" or STORE.skinId == "legacy_stock") and STATE.screen == "HOME" then
      STATE.screen = "IDLE"
      STATE.seAsleep = false
      if STORE.skinId == "legacy_stock" then STATE.oemWaitTimer = 0.2 + math.random() * 0.8 end
    else
      if STORE.skinId == "legacy_stock" then STATE.oemWaitTimer = 0.2 + math.random() * 0.8 end
      STATE.screen = "HOME"
    end
    STATE.subIdx = 1
    return
  elseif action == "CALL" then
    if STATE.callState == "IDLE" then
      if not UTIL.canCall(STATE.callTarget) then return end
      STATE.callState = "RINGING"
      STATE.screen = "PHONE"
      STATE.statusLine = "DIALING " .. STATE.callTarget .. "..."
    elseif STATE.callState == "RINGING" then
      STATE.callState = "CONNECTED"
      STATE.statusLine = "CONNECTED: " .. STATE.callTarget
    end
    return
  elseif action == "END" then
    STATE.smsMode = "LIST"
    STATE.phoneMode = "LIST"
    STATE.editQuickIdx = nil
    if STATE.callState ~= "IDLE" then
      STATE.callState = "IDLE"
      STATE.statusLine = "CALL ENDED"
    elseif STORE.skinId == "legacy_stock" or STORE.skinId == "nokia_3320" then
      STATE.screen = "IDLE"
    else
      STATE.screen = "HOME"
    end
    return
  end

  if STORE.skinId == "se_k800i" and STATE.screen ~= "HOME" and STATE.screen ~= "IDLE" then
    if action == "DPAD_LEFT" then
      STATE.seTab = ((STATE.seTab or 1) > 1) and ((STATE.seTab or 1) - 1) or 3
      return
    elseif action == "DPAD_RIGHT" then
      STATE.seTab = ((STATE.seTab or 1) % 3) + 1
      return
    end
  end

  if STATE.screen == "HOME" then
    if STORE.skinId == "legacy_stock" then
      local n = #CFG.MENU_APPS
      if action == "DPAD_DOWN" then
        STATE.menuIdx = (STATE.menuIdx % n) + 1
      elseif action == "DPAD_UP" then
        STATE.menuIdx = (STATE.menuIdx > 1) and (STATE.menuIdx - 1) or n
      elseif action == "SOFTKEY_L" or action == "DPAD_OK" then
        local app = CFG.MENU_APPS[STATE.menuIdx]
        if app then
          STATE.screen = string.upper(app.id)
          STATE.subIdx = 1
          STATE.oemWaitTimer = 0.2 + math.random() * 0.8
        end
      elseif action == "SOFTKEY_R" then
        STATE.screen = "IDLE"
        STATE.oemWaitTimer = 0.2 + math.random() * 0.8
      end
      return
    elseif STORE.skinId == "nokia_3320" and (action == "DPAD_LEFT" or action == "DPAD_RIGHT") then
      local n = #CFG.MENU_APPS
      if action == "DPAD_RIGHT" then
        STATE.menuIdx = (STATE.menuIdx % n) + 1
      else
        STATE.menuIdx = (STATE.menuIdx > 1) and (STATE.menuIdx - 1) or n
      end
    elseif action == "DPAD_LEFT" or action == "DPAD_RIGHT" then
      STATE.menuIdx = (STATE.menuIdx % 2 == 1) and (STATE.menuIdx + 1) or (STATE.menuIdx - 1)
    elseif action == "DPAD_UP" or action == "DPAD_DOWN" then
      STATE.menuIdx = (STATE.menuIdx <= 2) and (STATE.menuIdx + 2) or (STATE.menuIdx - 2)
    elseif action == "SOFTKEY_L" or action == "DPAD_OK" then
      local app = CFG.MENU_APPS[STATE.menuIdx]
      if app then
        STATE.screen = string.upper(app.id)
        STATE.subIdx = 1
      end
    elseif action == "SOFTKEY_R" then
      STATE.expanded = false
    end

  elseif STATE.screen == "PHONE" then
    if STATE.phoneMode == "ADD" then
      if action == "SOFTKEY_L" or action == "DPAD_OK" then
        if (STATE.addContactStep or 1) == 1 then
          if UTIL.normalizeSixDigits(STATE.addContactNum) then
            STATE.addContactStep = 2
          else
            UTIL.showErrorBanner("INVALID NUMBER")
          end
        else
          local nm = UTIL.sanitizeAscii(STATE.addContactName, 14)
          local d6 = UTIL.normalizeSixDigits(STATE.addContactNum)
          if nm ~= "" and d6 then
            table.insert(STATE.contacts, 1, { name = nm, num = d6 })
            UTIL.saveContacts()
            STATE.phoneMode = "LIST"
            UTIL.showErrorBanner("SAVED: " .. nm)
          else
            UTIL.showErrorBanner("ENTER DRIVER NAME")
          end
        end
      elseif action == "SOFTKEY_R" then
        STATE.phoneMode = "LIST"
      end
      return
    end

    local dir = UTIL.getPhoneDirectory()
    local n = math.max(1, #dir)
    STATE.subIdx = math.max(1, math.min(STATE.subIdx or 1, n))
    if action == "DPAD_UP" then
      STATE.subIdx = (STATE.subIdx > 1) and (STATE.subIdx - 1) or n
    elseif action == "DPAD_DOWN" then
      STATE.subIdx = (STATE.subIdx < n) and (STATE.subIdx + 1) or 1
    elseif action == "SOFTKEY_L" or action == "DPAD_OK" then
      local entry = dir[STATE.subIdx]
      if not entry then return end
      if entry.kind == "SELF" then
        UTIL.showErrorBanner("MY NUM: " .. UTIL.formatPhone(STATE.myNum))
      elseif entry.kind == "ADD" then
        STATE.phoneMode = "ADD"
        STATE.addContactStep = 1
        STATE.addContactNum = ""
        STATE.addContactName = ""
      elseif entry.num and entry.num ~= "" then
        STATE.screen = "SMS"
        STATE.dialDigits = entry.num
        STATE.composeText = ""
        STATE.smsMode = "COMPOSE"
      else
        STATE.phoneMode = "ADD"
        STATE.addContactStep = 1
        STATE.addContactNum = ""
        STATE.addContactName = entry.name or ""
        UTIL.showErrorBanner("ENTER THEIR 7074 NUM")
      end
    elseif action == "SOFTKEY_R" then
      STATE.screen = "HOME"
      STATE.subIdx = 1
    end

  elseif STATE.screen == "SMS" then
    STATE.unreadCount = 0
    if STATE.smsMode == "DIAL" then
      if action == "SOFTKEY_L" or action == "DPAD_OK" then
        local raw = STATE.dialDigits or ""
        if string.sub(raw, 1, 1) == "@" then
          UTIL.showErrorBanner("DISCORD: REPLY ONLY")
        elseif UTIL.normalizeSixDigits(raw) then
          STATE.smsMode = "COMPOSE"
        else
          UTIL.showErrorBanner("INVALID NUMBER")
        end
      elseif action == "SOFTKEY_R" then
        STATE.smsMode = STATE.smsThread and "THREAD" or "LIST"
      end
      return
    elseif STATE.smsMode == "QUICKPICK" then
      STATE.subIdx = math.max(1, math.min(STATE.subIdx or 1, 4))
      if action == "DPAD_UP" then
        STATE.subIdx = (STATE.subIdx > 1) and (STATE.subIdx - 1) or 4
      elseif action == "DPAD_DOWN" then
        STATE.subIdx = (STATE.subIdx < 4) and (STATE.subIdx + 1) or 1
      elseif action == "SOFTKEY_L" or action == "DPAD_OK" then
        if STATE.subIdx <= 3 then
          local presets = UTIL.getQuickReplies()
          UTIL.transmitSms(STATE.dialDigits, presets[STATE.subIdx])
        else
          STATE.composeText = ""
          STATE.smsMode = "COMPOSE"
        end
      elseif action == "SOFTKEY_R" then
        STATE.smsMode = "THREAD"
        STATE.subIdx = 1
      end
      return
    elseif STATE.smsMode == "COMPOSE" then
      if action == "SOFTKEY_L" or action == "DPAD_OK" then
        UTIL.sendSmsFromComposer()
      elseif action == "SOFTKEY_R" then
        STATE.smsMode = STATE.smsThread and "QUICKPICK" or "DIAL"
      end
      return
    end

    local threads, threadMap = UTIL.getSmsThreads()
    if not STATE.smsThread then
      local n = #threads + 1
      STATE.subIdx = math.max(1, math.min(STATE.subIdx or 1, n))
      if action == "DPAD_UP" then
        STATE.subIdx = (STATE.subIdx > 1) and (STATE.subIdx - 1) or n
      elseif action == "DPAD_DOWN" then
        STATE.subIdx = (STATE.subIdx < n) and (STATE.subIdx + 1) or 1
      elseif action == "SOFTKEY_L" or action == "DPAD_OK" then
        if STATE.subIdx == 1 then
          STATE.dialDigits = ""
          STATE.composeText = ""
          STATE.smsMode = "DIAL"
        else
          local picked = threads[STATE.subIdx - 1]
          if picked then
            STATE.smsThread = picked.from
            STATE.smsMode = "THREAD"
            STATE.subIdx = 1
          end
        end
      elseif action == "SOFTKEY_R" then
        STATE.screen = "HOME"
        STATE.subIdx = 1
      end
    elseif STATE.smsMode == "READ" then
      local cur = threadMap[STATE.smsThread]
      local msgs = cur and cur.msgs or {}
      local msg = msgs[STATE.subIdx or 1] or msgs[1] or { msg = "" }
      local lines = UTIL.wrapText(msg.msg, 18)
      local maxScr = math.max(1, #lines)
      STATE.readScroll = math.max(1, math.min(STATE.readScroll or 1, maxScr))
      if action == "DPAD_UP" then
        STATE.readScroll = math.max(1, STATE.readScroll - 1)
      elseif action == "DPAD_DOWN" then
        STATE.readScroll = math.min(maxScr, STATE.readScroll + 1)
      elseif action == "SOFTKEY_L" or action == "DPAD_OK" then
        if UTIL.canReply(STATE.smsThread) then
          STATE.dialDigits = UTIL.normalizeTarget(STATE.smsThread) or ""
          STATE.smsMode = "QUICKPICK"
          STATE.subIdx = 1
        end
      elseif action == "SOFTKEY_R" then
        STATE.smsMode = "THREAD"
        STATE.readScroll = 1
      end
    else
      local cur = threadMap[STATE.smsThread]
      local msgs = cur and cur.msgs or {}
      STATE.subIdx = math.max(1, math.min(STATE.subIdx or 1, math.max(1, #msgs)))
      if action == "DPAD_UP" and #msgs > 0 then
        STATE.subIdx = (STATE.subIdx > 1) and (STATE.subIdx - 1) or #msgs
      elseif action == "DPAD_DOWN" and #msgs > 0 then
        STATE.subIdx = (STATE.subIdx < #msgs) and (STATE.subIdx + 1) or 1
      elseif (action == "DPAD_OK" or (STORE.skinId == "nokia_3320" and action == "SOFTKEY_L")) and #msgs > 0 then
        STATE.smsMode = "READ"
        STATE.readScroll = 1
      elseif action == "SOFTKEY_L" then
        if UTIL.canReply(STATE.smsThread) then
          STATE.dialDigits = UTIL.normalizeTarget(STATE.smsThread) or ""
          STATE.smsMode = "QUICKPICK"
          STATE.subIdx = 1
        end
      elseif action == "SOFTKEY_R" then
        STATE.smsThread = nil
        STATE.smsMode = "LIST"
        STATE.subIdx = 1
      end
    end

  elseif STATE.screen == "OPTIONS" then
    if STATE.editQuickIdx then
      if action == "SOFTKEY_L" or action == "DPAD_OK" then
        local txt = UTIL.sanitizeAscii(STATE.editQuickText, 140)
        if txt ~= "" then
          if STATE.editQuickIdx == 1 then STORE.quick1 = txt
          elseif STATE.editQuickIdx == 2 then STORE.quick2 = txt
          else STORE.quick3 = txt end
          UTIL.showErrorBanner("QUICK #" .. STATE.editQuickIdx .. " SAVED")
        else
          UTIL.showErrorBanner("EMPTY PRESET")
        end
        STATE.editQuickIdx = nil
      elseif action == "SOFTKEY_R" then
        STATE.editQuickIdx = nil
      end
      return
    end

    local hasWall = (STORE.skinId == "se_k800i" or STORE.skinId == "moto_razr_v3")
    local maxOpts = hasWall and 9 or 8
    STATE.subIdx = math.max(1, math.min(STATE.subIdx or 1, maxOpts))
    if action == "DPAD_UP" then
      STATE.subIdx = (STATE.subIdx > 1) and (STATE.subIdx - 1) or maxOpts
    elseif action == "DPAD_DOWN" then
      STATE.subIdx = (STATE.subIdx < maxOpts) and (STATE.subIdx + 1) or 1
    elseif action == "SOFTKEY_L" or action == "DPAD_OK" then
      if STATE.subIdx == 1 then
        local cur = 1
        for i, id in ipairs(CFG.SKIN_ORDER) do
          if id == STORE.skinId then cur = i break end
        end
        STORE.skinId = CFG.SKIN_ORDER[(cur % #CFG.SKIN_ORDER) + 1]
        STATE.statusLine = "THEME: " .. string.upper(STORE.skinId)
        BOOT.trigger(STORE.skinId)
      elseif STATE.subIdx == 2 then
        STORE.alertIdx = (STORE.alertIdx % #CFG.ALERT_MODES) + 1
      elseif STATE.subIdx == 3 then
        STORE.keypadMode = ((STORE.keypadMode or 1) % #CFG.KEYPAD_MODES) + 1
      elseif STATE.subIdx == 4 then
        STORE.uiScale = 1.00
      elseif STATE.subIdx == 5 then
        STATE.statusLine = "AUDIO CHIRP TEST #" .. tostring(STATE.beepCount)
      elseif STATE.subIdx >= 6 and STATE.subIdx <= 8 then
        local qIdx = STATE.subIdx - 5
        local presets = UTIL.getQuickReplies()
        STATE.editQuickIdx = qIdx
        STATE.editQuickText = presets[qIdx] or ""
      elseif STATE.subIdx == 9 then
        if STORE.skinId == "se_k800i" then
          STATE.k800WallIdx = ((STATE.k800WallIdx or 1) % 2) + 1
        elseif STORE.skinId == "moto_razr_v3" then
          STATE.razrWallIdx = ((STATE.razrWallIdx or 1) % 3) + 1
        end
      end
    elseif action == "SOFTKEY_R" then
      STATE.screen = "HOME"
      STATE.subIdx = 1
    end

  elseif STATE.screen == "GAMES" then
    if action == "SOFTKEY_R" or action == "DPAD_OK" then
      STATE.screen = "HOME"
    end
  end
end
function SKELETON.handleWindowTransform(x0, y0, w, h, hdrH)
  local mp = ui.mousePos()
  local gripSz = UTIL.sc(14)

  local inGrip = mp.x >= (x0 + w - gripSz) and mp.x <= (x0 + w) and mp.y >= (y0 + h - gripSz) and mp.y <= (y0 + h)
  if inGrip and ui.mouseClicked(ui.MouseButton.Left) then
    STATE.resizing = true
    STATE.resizeStart = mp
    STATE.scaleStart = STORE.uiScale or 1.0
  end
  if STATE.resizing then
    if ui.mouseDown(ui.MouseButton.Left) then
      local delta = ((mp.x - STATE.resizeStart.x) + (mp.y - STATE.resizeStart.y)) * 0.003
      STORE.uiScale = UTIL.clampScale(STATE.scaleStart + delta)
    else
      STATE.resizing = false
    end
    return STATE.pos.x, STATE.pos.y
  end

  local inHdr = mp.x >= x0 and mp.x <= (x0 + w - UTIL.sc(52)) and mp.y >= y0 and mp.y <= (y0 + hdrH)
  if inHdr and ui.mouseClicked(ui.MouseButton.Left) then
    STATE.dragging = true
    STATE.dragOffset = mp - STATE.pos
  end
  if STATE.dragging then
    if ui.mouseDown(ui.MouseButton.Left) then
      STATE.pos = mp - STATE.dragOffset
      STORE.posX, STORE.posY = STATE.pos.x, STATE.pos.y
    else
      STATE.dragging = false
    end
  end
  return STATE.pos.x, STATE.pos.y
end

function SKELETON.drawChassis(x0, y0, w, h, pal)
  ui.drawRectFilled(vec2(x0, y0), vec2(x0 + w, y0 + h), pal.chassisBg, UTIL.sc(6))
  ui.drawRect(vec2(x0, y0), vec2(x0 + w, y0 + h), pal.chassisBorder, UTIL.sc(6), 1.5)
  ui.drawRectFilled(vec2(x0 + 2, y0 + 1), vec2(x0 + w - 2, y0 + 3.5), pal.accent, 1)

  local ledCol = (STATE.flashTimer > 0 or STATE.replyTimer > 0) and pal.accent or CFG.LED_IDLE
  ui.drawCircleFilled(vec2(x0 + UTIL.sc(12), y0 + UTIL.sc(13)), UTIL.sc(4), ledCol, 12)

  UTIL.drawTxt(vec2(x0 + UTIL.sc(22), y0 + UTIL.sc(5)), CFG.BRAND .. " " .. CFG.MODEL, pal.titleText, 12)

  local expLbl = STATE.expanded and "_" or "+"
  if UTIL.drawKeyBtn(vec2(x0 + w - UTIL.sc(48), y0 + UTIL.sc(4)), vec2(UTIL.sc(20), UTIL.sc(17)), expLbl, pal, 11) then
    SKELETON.dispatch("TOGGLE_EXPAND")
  end

  if UTIL.drawKeyBtn(vec2(x0 + w - UTIL.sc(25), y0 + UTIL.sc(4)), vec2(UTIL.sc(20), UTIL.sc(17)), "X", pal, 11) then
    STATE.open = false
    return false
  end

  local g = UTIL.sc(10)
  ui.drawTriangleFilled(
    vec2(x0 + w - 3, y0 + h - 3),
    vec2(x0 + w - 3 - g, y0 + h - 3),
    vec2(x0 + w - 3, y0 + h - 3 - g),
    pal.chassisBorder
  )
  return true
end

function SKELETON.drawScreen(lcdX, lcdY, lcdW, lcdH, pal)
  local bgCol = (STATE.flashTimer > 0) and pal.lcdFlash or pal.lcdBg
  ui.drawRectFilled(vec2(lcdX, lcdY), vec2(lcdX + lcdW, lcdY + lcdH), bgCol, UTIL.sc(3))
  ui.drawRect(vec2(lcdX, lcdY), vec2(lcdX + lcdW, lcdY + lcdH), pal.lcdBorder, UTIL.sc(3), 1.2)

  local pad = UTIL.sc(7)
  local innerX, innerY = lcdX + pad, lcdY + pad
  local innerW, innerH = lcdW - pad * 2, lcdH - pad * 2

  if not STATE.expanded then
    local topMsg = STATE.inbox[1]
    local hdrLeft = (STATE.ackTimer > 0 and STATE.ackBanner ~= "") and STATE.ackBanner or UTIL.formatPhone(STATE.myNum)
    UTIL.drawTxt(vec2(innerX, innerY), UTIL.fitText(hdrLeft, innerW, 11), pal.lcdInk, 11)
    UTIL.drawTxt(vec2(innerX, innerY + UTIL.sc(15)), UTIL.fitText(topMsg and (topMsg.from .. ": " .. topMsg.msg) or STATE.statusLine, innerW, 11), pal.lcdInkDim, 11)
    return
  end

  local hdrH = UTIL.sc(16)
  UTIL.drawTxt(vec2(innerX, innerY), "Yill  " .. STATE.screen, pal.lcdInk, 12)
  local scaleTxt = string.format("%.1fx [==]", STORE.uiScale or 1.0)
  UTIL.drawTxt(vec2(innerX + innerW - UTIL.measure(scaleTxt, 11).x, innerY + 1), scaleTxt, pal.lcdInkDim, 11)
  ui.drawLine(vec2(innerX, innerY + hdrH), vec2(innerX + innerW, innerY + hdrH), pal.lcdBorder, 1.0)

  local bodyY = innerY + hdrH + UTIL.sc(5)
  local softH = UTIL.sc(16)
  local bodyH = innerH - hdrH - softH - UTIL.sc(8)
  local softL, softR = "SELECT", "BACK"

  if STATE.screen == "HOME" then
    softL, softR = "OPEN", "DOCK"
    local cols, rows = 2, 2
    local gap = UTIL.sc(5)
    local cellW = (innerW - gap) / cols
    local cellH = (bodyH - gap) / rows

    for i, app in ipairs(CFG.MENU_APPS) do
      local c = (i - 1) % cols
      local r = math.floor((i - 1) / cols)
      local cx = innerX + c * (cellW + gap)
      local cy = bodyY + r * (cellH + gap)
      local hov, clk = UTIL.zoneHit(cx, cy, cellW, cellH)
      if hov then STATE.menuIdx = i end
      local sel = (STATE.menuIdx == i)

      if sel then
        ui.drawRectFilled(vec2(cx, cy), vec2(cx + cellW, cy + cellH), pal.lcdInk, UTIL.sc(2))
      else
        ui.drawRect(vec2(cx, cy), vec2(cx + cellW, cy + cellH), pal.lcdBorder, UTIL.sc(2), 1.0)
      end
      if clk then SKELETON.dispatch("SOFTKEY_L") end

      local txtCol = sel and pal.lcdBg or pal.lcdInk
      local subCol = sel and pal.lcdBg or pal.lcdInkDim
      UTIL.drawTxt(vec2(cx + UTIL.sc(6), cy + UTIL.sc(6)), (sel and "> " or "  ") .. app.label, txtCol, 12)
      UTIL.drawTxt(vec2(cx + UTIL.sc(6), cy + UTIL.sc(22)), UTIL.fitText(app.sub, cellW - UTIL.sc(10), 10), subCol, 10)
    end

  elseif STATE.screen == "PHONE" then
    if STATE.phoneMode == "ADD" then
      softL = ((STATE.addContactStep or 1) == 1) and "NEXT" or "SAVE"
      softR = "BACK"
      UTIL.drawAddContactModal(innerX, bodyY, innerW, bodyH, pal)
    else
      softL, softR = "SELECT", "HOME"
      local dir = UTIL.getPhoneDirectory()
      local vis = math.min(#dir, 4)
      STATE.subIdx = math.max(1, math.min(STATE.subIdx or 1, #dir))
      local startI = (STATE.subIdx > vis) and (STATE.subIdx - vis + 1) or 1
      for k = 0, vis - 1 do
        local i = startI + k
        local entry = dir[i]
        local ry = bodyY + k * UTIL.sc(16)
        local rh = UTIL.sc(14)
        local hov, clk = UTIL.zoneHit(innerX, ry - 1, innerW, rh)
        if hov then STATE.subIdx = i end
        local sel = (STATE.subIdx == i)
        if sel then ui.drawRectFilled(vec2(innerX, ry - 1), vec2(innerX + innerW, ry - 1 + rh), pal.lcdInk, UTIL.sc(2)) end
        UTIL.drawTxt(vec2(innerX + 3, ry), UTIL.fitText((sel and "> " or "  ") .. entry.label, innerW - 6, 10), sel and pal.lcdBg or pal.lcdInkDim, 10)
        if clk then SKELETON.dispatch("SOFTKEY_L") end
      end
    end

  elseif STATE.screen == "SMS" then
    if STATE.smsMode == "QUICKPICK" then
      softL, softR = "SEND", "BACK"
      UTIL.drawQuickPickMenu(innerX, bodyY, innerW, bodyH, pal)
    elseif STATE.smsMode == "DIAL" or STATE.smsMode == "COMPOSE" then
      softL = (STATE.smsMode == "DIAL") and "NEXT" or "SEND"
      softR = "BACK"
      UTIL.drawSmsComposeModal(innerX, bodyY, innerW, bodyH, pal)
    else
      local threads, threadMap = UTIL.getSmsThreads()
      if not STATE.smsThread then
        softL, softR = "OPEN", "HOME"
        local rows = { "+ NEW SMS (" .. UTIL.formatPhone(STATE.myNum) .. ")" }
        for _, th in ipairs(threads) do
          table.insert(rows, string.format("%s (%d): %s", th.callerId or th.from, #th.msgs, th.lastMsg))
        end
        for i = 1, math.min(4, #rows) do
          local ry = bodyY + (i - 1) * UTIL.sc(16)
          local rh = UTIL.sc(14)
          local hov, clk = UTIL.zoneHit(innerX, ry - 1, innerW, rh)
          if hov then STATE.subIdx = i end
          local sel = (STATE.subIdx == i)
          if sel then ui.drawRectFilled(vec2(innerX, ry - 1), vec2(innerX + innerW, ry - 1 + rh), pal.lcdInk, UTIL.sc(2)) end
          UTIL.drawTxt(vec2(innerX + 3, ry), UTIL.fitText((sel and "> " or "  ") .. rows[i], innerW - 6, 10), sel and pal.lcdBg or pal.lcdInkDim, 10)
          if clk then SKELETON.dispatch("SOFTKEY_L") end
        end
      elseif STATE.smsMode == "READ" then
        softL, softR = "REPLY", "BACK"
        local cur = threadMap[STATE.smsThread]
        local msgs = cur and cur.msgs or {}
        local msg = msgs[STATE.subIdx] or msgs[1] or { from = STATE.smsThread, time = "--:--", msg = "EMPTY" }
        local lines = UTIL.wrapText(msg.msg, 24)
        local scr = math.max(1, math.min(STATE.readScroll or 1, #lines))
        UTIL.drawTxt(vec2(innerX + 2, bodyY), UTIL.fitText(UTIL.resolveCallerId(msg.from) .. " " .. msg.time, innerW - 4, 10), pal.lcdInk, 10)
        for k = 0, 2 do
          local ln = lines[scr + k]
          if ln then UTIL.drawTxt(vec2(innerX + 2, bodyY + UTIL.sc(13 + k * 12)), ln, pal.lcdInkDim, 10) end
        end
      else
        softL, softR = "REPLY", "THREADS"
        local cur = threadMap[STATE.smsThread]
        local msgs = cur and cur.msgs or {}
        local msg = msgs[STATE.subIdx] or msgs[1] or { from = STATE.smsThread, time = "--:--", msg = "EMPTY" }
        local _, mClk = UTIL.zoneHit(innerX, bodyY, innerW, UTIL.sc(32))
        UTIL.drawTxt(vec2(innerX + 2, bodyY), UTIL.fitText(string.format("%s [%d/%d] (%s)", UTIL.resolveCallerId(msg.from), STATE.subIdx, #msgs, msg.time), innerW - 4, 10), pal.lcdInk, 10)
        UTIL.drawTxt(vec2(innerX + 2, bodyY + UTIL.sc(14)), UTIL.fitText(msg.msg, innerW - 4, 10), pal.lcdInkDim, 10)
        if mClk then SKELETON.dispatch("DPAD_OK") end
      end
    end
    if STATE.ackTimer > 0 and STATE.ackBanner ~= "" then
      ui.drawRectFilled(vec2(innerX, bodyY + bodyH - UTIL.sc(13)), vec2(innerX + innerW, bodyY + bodyH), pal.lcdInk, 1)
      UTIL.drawTxt(vec2(innerX + 3, bodyY + bodyH - UTIL.sc(13)), UTIL.fitText(STATE.ackBanner, innerW - 6, 9), pal.lcdBg, 9)
    end

  elseif STATE.screen == "OPTIONS" then
    if STATE.editQuickIdx then
      softL, softR = "SAVE", "BACK"
      UTIL.drawQuickEditModal(innerX, bodyY, innerW, bodyH, pal)
    else
      softL, softR = "TOGGLE", "HOME"
      local skinNames = { legacy_stock = "DW-2001 OEM", nokia_3320 = "NOKIA 3320", se_k800i = "SE K800i", moto_razr_v3 = "RAZR V3" }
      local presets = UTIL.getQuickReplies()
      local items = {
        "THEME: " .. (skinNames[STORE.skinId] or "DW-2001 OEM"),
        "ALERT: " .. CFG.ALERT_MODES[STORE.alertIdx],
        "KEYPAD: " .. (CFG.KEYPAD_MODES[STORE.keypadMode or 1] or "NAV ONLY"),
        "RESET SCALE (1.0x)",
        "TEST AUDIO CHIRP",
        "QUICK 1: " .. presets[1],
        "QUICK 2: " .. presets[2],
        "QUICK 3: " .. presets[3]
      }
      local vis = math.min(#items, 4)
      STATE.subIdx = math.max(1, math.min(STATE.subIdx or 1, #items))
      local startI = (STATE.subIdx > vis) and (STATE.subIdx - vis + 1) or 1
      for k = 0, vis - 1 do
        local i = startI + k
        local ry = bodyY + k * UTIL.sc(16)
        local rh = UTIL.sc(14)
        local hov, clk = UTIL.zoneHit(innerX, ry - 1, innerW, rh)
        if hov then STATE.subIdx = i end
        local sel = (STATE.subIdx == i)
        if sel then ui.drawRectFilled(vec2(innerX, ry - 1), vec2(innerX + innerW, ry - 1 + rh), pal.lcdInk, UTIL.sc(2)) end
        UTIL.drawTxt(vec2(innerX + 3, ry), UTIL.fitText((sel and "> " or "  ") .. items[i], innerW - 6, 10), sel and pal.lcdBg or pal.lcdInkDim, 10)
        if clk then SKELETON.dispatch("SOFTKEY_L") end
      end
    end

  elseif STATE.screen == "GAMES" then
    softL, softR = "PLAY", "HOME"
    local hovG, clkG = UTIL.zoneHit(innerX, bodyY + UTIL.sc(4), innerW, UTIL.sc(36))
    if hovG then
      ui.drawRectFilled(vec2(innerX, bodyY + UTIL.sc(4)), vec2(innerX + innerW, bodyY + UTIL.sc(40)), pal.lcdInk, UTIL.sc(2))
    end
    UTIL.drawTxt(vec2(innerX + 4, bodyY + UTIL.sc(6)), "SNAKE.SIS // v0.3", hovG and pal.lcdBg or pal.lcdInk, 12)
    UTIL.drawTxt(vec2(innerX + 4, bodyY + UTIL.sc(22)), "STUB CARTRIDGE LOADED", hovG and pal.lcdBg or pal.lcdInkDim, 11)
    if clkG then UTIL.playChirp() end
  end

  local softY = innerY + innerH - softH
  ui.drawLine(vec2(innerX, softY - 2), vec2(innerX + innerW, softY - 2), pal.lcdBorder, 1.0)

  local lTxt = "[" .. softL .. "]"
  local lW = UTIL.measure(lTxt, 11).x + UTIL.sc(6)
  local lHov, lClk = UTIL.zoneHit(innerX - 2, softY - 1, lW, softH)
  if lHov then
    ui.drawRectFilled(vec2(innerX - 2, softY - 1), vec2(innerX - 2 + lW, softY - 1 + softH), pal.lcdInk, UTIL.sc(2))
  end
  UTIL.drawTxt(vec2(innerX + 1, softY), lTxt, lHov and pal.lcdBg or pal.lcdInk, 11)
  if lClk then SKELETON.dispatch("SOFTKEY_L") end

  local rTxt = "[" .. softR .. "]"
  local rW = UTIL.measure(rTxt, 11).x + UTIL.sc(6)
  local rX = innerX + innerW - rW + 2
  local rHov, rClk = UTIL.zoneHit(rX, softY - 1, rW, softH)
  if rHov then
    ui.drawRectFilled(vec2(rX, softY - 1), vec2(rX + rW, softY - 1 + softH), pal.lcdInk, UTIL.sc(2))
  end
  UTIL.drawTxt(vec2(rX + 3, softY), rTxt, rHov and pal.lcdBg or pal.lcdInk, 11)
  if rClk then SKELETON.dispatch("SOFTKEY_R") end
end
function SKELETON.drawKeypad(x0, y0, w, keyY, keyH, pal)
  local pad = UTIL.sc(10)
  local gap = UTIL.sc(6)
  local colW = (w - pad * 2 - gap * 2) / 3
  local rowH = (keyH - gap * 2) / 3

  if UTIL.drawKeyBtn(vec2(x0 + pad, keyY), vec2(colW, rowH), "SOFT L", pal, 11) then SKELETON.dispatch("SOFTKEY_L") end
  if UTIL.drawKeyBtn(vec2(x0 + pad + colW + gap, keyY), vec2(colW, rowH), "HOME", pal, 11) then SKELETON.dispatch("HOME") end
  if UTIL.drawKeyBtn(vec2(x0 + pad + (colW + gap) * 2, keyY), vec2(colW, rowH), "SOFT R", pal, 11) then SKELETON.dispatch("SOFTKEY_R") end

  local r2Y = keyY + rowH + gap
  if UTIL.drawKeyBtn(vec2(x0 + pad, r2Y), vec2(colW, rowH), "CALL", pal, 11) then SKELETON.dispatch("CALL") end
  if UTIL.drawKeyBtn(vec2(x0 + pad + colW + gap, r2Y), vec2(colW, rowH), "^", pal, 11) then SKELETON.dispatch("DPAD_UP") end
  if UTIL.drawKeyBtn(vec2(x0 + pad + (colW + gap) * 2, r2Y), vec2(colW, rowH), "END", pal, 11) then SKELETON.dispatch("END") end

  local r3Y = keyY + (rowH + gap) * 2
  if UTIL.drawKeyBtn(vec2(x0 + pad, r3Y), vec2(colW, rowH), "<", pal, 11) then SKELETON.dispatch("DPAD_LEFT") end
  if UTIL.drawKeyBtn(vec2(x0 + pad + colW + gap, r3Y), vec2(colW, rowH), "v", pal, 11) then SKELETON.dispatch("DPAD_DOWN") end
  if UTIL.drawKeyBtn(vec2(x0 + pad + (colW + gap) * 2, r3Y), vec2(colW, rowH), ">", pal, 11) then SKELETON.dispatch("DPAD_RIGHT") end
end

function SKELETON.render(skin)
  local m = skin.metrics
  local pal = UTIL.getPalette(skin)
  local kMode = STORE.keypadMode or 1
  local navH = m.navH or 56

  local baseW = STATE.expanded and m.fullW or m.miniW
  local baseH = STATE.expanded
    and (kMode == 2 and m.fullH or (kMode == 1 and (m.keypadY + navH + 14) or (m.fullLcd.y + m.fullLcd.h + 12)))
    or m.miniH
  local w, h = UTIL.sc(baseW), UTIL.sc(baseH)

  local x0, y0 = SKELETON.handleWindowTransform(STATE.pos.x, STATE.pos.y, w, h, UTIL.sc(24))

  if skin.drawChassis then
    if not skin.drawChassis(x0, y0, w, h, pal) then return end
  else
    if not SKELETON.drawChassis(x0, y0, w, h, pal) then return end
  end

  local lcdRect = STATE.expanded and m.fullLcd or m.miniLcd
  local lx = x0 + UTIL.sc(lcdRect.x)
  local ly = y0 + UTIL.sc(lcdRect.y)
  local lw = UTIL.sc(lcdRect.w)
  local lh = UTIL.sc(lcdRect.h)

  if skin.drawScreen then
    skin.drawScreen(lx, ly, lw, lh, pal)
  else
    SKELETON.drawScreen(lx, ly, lw, lh, pal)
  end

  STATE.txtCtx = nil
  if STATE.expanded then
    if STATE.screen == "SMS" and STATE.smsMode == "DIAL" then
      STATE.txtCtx, STATE.txtVal, STATE.txtMax, STATE.txtNum = "DIAL", STATE.dialDigits or "", 10, true
    elseif STATE.screen == "SMS" and STATE.smsMode == "COMPOSE" then
      STATE.txtCtx, STATE.txtVal, STATE.txtMax, STATE.txtNum = "COMPOSE", STATE.composeText or "", 160, false
    elseif STATE.screen == "PHONE" and STATE.phoneMode == "ADD" then
      if (STATE.addContactStep or 1) == 1 then
        STATE.txtCtx, STATE.txtVal, STATE.txtMax, STATE.txtNum = "ADD_NUM", STATE.addContactNum or "", 10, true
      else
        STATE.txtCtx, STATE.txtVal, STATE.txtMax, STATE.txtNum = "ADD_NAME", STATE.addContactName or "", 14, false
      end
    elseif STATE.screen == "OPTIONS" and STATE.editQuickIdx then
      STATE.txtCtx, STATE.txtVal, STATE.txtMax, STATE.txtNum = "EDIT_QUICK", STATE.editQuickText or "", 140, false
    end
  end
  if not STATE.txtCtx then STATE.kbdFocusedCtx = nil end

  if STATE.txtCtx and (STORE.skinId == "nokia_3320" or STORE.skinId == "legacy_stock") then
    ui.setCursor(vec2(lx + 2, ly + 2))
    ui.pushItemWidth(1)
    if STATE.kbdFocusedCtx ~= STATE.txtCtx then
      ui.setKeyboardFocusHere()
      STATE.kbdFocusedCtx = STATE.txtCtx
    end
    local up, ch = ui.inputText("##racePixelKbd_" .. STATE.txtCtx, STATE.txtVal, STATE.txtNum and ui.InputTextFlags.CharsDecimal or ui.InputTextFlags.None)
    ui.popItemWidth()
    if ch then
      STATE.txtVal = STATE.txtNum and string.sub(string.gsub(up or "", "%D", ""), 1, STATE.txtMax) or UTIL.sanitizeAscii(up, STATE.txtMax)
      if STATE.txtCtx == "DIAL" then STATE.dialDigits = STATE.txtVal
      elseif STATE.txtCtx == "COMPOSE" then STATE.composeText = STATE.txtVal
      elseif STATE.txtCtx == "ADD_NUM" then STATE.addContactNum = STATE.txtVal
      elseif STATE.txtCtx == "ADD_NAME" then STATE.addContactName = STATE.txtVal
      elseif STATE.txtCtx == "EDIT_QUICK" then STATE.editQuickText = STATE.txtVal end
    end
  end


  if STATE.expanded and kMode ~= 3 then
    local ky = y0 + UTIL.sc(m.keypadY)
    local kh = UTIL.sc(kMode == 1 and navH or m.keypadH)
    if skin.drawKeypad then
      skin.drawKeypad(x0, y0, w, ky, kh, pal, kMode == 1)
    else
      SKELETON.drawKeypad(x0, y0, w, ky, kh, pal, kMode == 1)
    end
  end
end

-- === 05. HANDSET OS & CHASSIS SKINS (STANDALONE THEME SUITE) =================
local SKINS = {}

-- === 04B. SIEMENS SL45 (DW-2001) 101x80 STN VIRTUAL LCD ====================
LCDSL45 = {
  W = 101, H = 80,
  buf = {}, prev = {},
  ICONS = {
    m_menu  = "30#|30#|30#|30#|30#|7#1.6#1.15#|6#2.5#2.15#|5#3.4#3.15#|4#4.3#4.2#5.8#|3#5.2#5.2#5.8#|4#4.3#4.2#5.8#|5#3.4#3.15#|6#2.5#2.15#|7#1.6#1.15#|30#|30#|30#|30#",
    m_book  = "30#|16#13.1#|15#1.11#2.1#|14#1.11#1.1#1.1#|13#1.2#7.2#1.2#1.1#|12#1.11#1.3#1.1#|11#1.2#7.2#1.3#2.1#|10#1.11#1.3#1.1#1.1#|9#1.2#7.2#1.3#1.2#1.1#|8#1.11#1.3#1.3#1.1#|7#1.11#1.3#1.3#1.2#|6#1.11#1.3#1.3#1.3#|5#1.11#1.3#1.3#1.4#|4#1.11#1.3#1.3#1.5#|3#1.11#1.3#1.3#1.6#|2#1.11#1.3#1.3#1.7#|30#|30#",
    msg_new = "2#26.2#|2#26.2#|2#2.22#2.2#|2#3.20#3.2#|2#4.18#4.2#|2#2.1#2.16#2.1#2.2#|2#2.2#2.14#2.2#2.2#|2#2.3#2.12#2.3#2.2#|2#2.4#2.10#2.4#2.2#|2#2.5#2.8#2.5#2.2#|2#2.6#2.6#2.6#2.2#|2#2.7#2.4#2.7#2.2#|2#2.8#2.2#2.8#2.2#|2#2.9#4.9#2.2#|2#2.10#2.10#2.2#|2#2.22#2.2#|2#26.2#|2#26.2#",
    s_beep  = "5#7.18#|4#4.1#4.17#|4#3.4#2.17#|3#3.4#4.16#|3#2.3#6.16#|3#2.2#7.16#|2#2.2#9.4#8.3#|2#2.1#10.4#8.3#|2#13.4#2.4#2.3#|2#13.4#2.4#2.3#|1#15.3#2.4#2.3#|1#15.3#2.4#2.3#|17.2#2.4#2.3#|17.2#2.4#2.3#|8#1.10#2.4#2.3#|7#3.9#2.4#2.3#|6#5.5#5.4#5.|7#3.6#5.4#5.",
    s_iract = "6#2.22#|6#4.9#2.9#|6#5.8#2.9#|6#6.8#2.8#|6#7.3#2.2#2.8#|6#8.2#2.3#2.7#|6#9.2#2.2#2.7#|6#9.2#2.2#2.7#|6#9.2#2.2#2.7#|6#9.2#2.2#2.7#|6#9.2#2.2#2.7#|6#9.2#2.2#2.7#|6#8.2#2.3#2.7#|6#7.3#2.2#2.8#|6#6.8#2.8#|6#5.8#2.9#|6#4.9#2.9#|6#2.22#"
  },
  FONT5 = {
    A=".###.|#...#|#...#|#####|#...#|#...#|#...#", B="####.|#...#|#...#|####.|#...#|#...#|####.",
    C=".####|#....|#....|#....|#....|#....|.####", D="####.|#...#|#...#|#...#|#...#|#...#|####.",
    E="#####|#....|#....|####.|#....|#....|#####", F="#####|#....|#....|####.|#....|#....|#....",
    G=".####|#....|#....|#..##|#...#|#...#|.####", H="#...#|#...#|#...#|#####|#...#|#...#|#...#",
    I=".###.|..#..|..#..|..#..|..#..|..#..|.###.", J="..###|...#.|...#.|...#.|#..#.|#..#.|.##..",
    K="#...#|#..#.|#.#..|##...|#.#..|#..#.|#...#", L="#....|#....|#....|#....|#....|#....|#####",
    M="#...#|##.##|#.#.#|#...#|#...#|#...#|#...#", N="#...#|##..#|#.#.#|#..##|#...#|#...#|#...#",
    O=".###.|#...#|#...#|#...#|#...#|#...#|.###.", P="####.|#...#|#...#|####.|#....|#....|#....",
    Q=".###.|#...#|#...#|#...#|#.#.#|#..#.|.##.#", R="####.|#...#|#...#|####.|#.#..|#..#.|#...#",
    S=".####|#....|#....|.###.|....#|....#|####.", T="#####|..#..|..#..|..#..|..#..|..#..|..#..",
    U="#...#|#...#|#...#|#...#|#...#|#...#|.###.", V="#...#|#...#|#...#|#...#|.#.#.|.#.#.|..#..",
    W="#...#|#...#|#...#|#.#.#|#.#.#|##.##|#...#", X="#...#|.#.#.|..#..|..#..|..#..|.#.#.|#...#",
    Y="#...#|.#.#.|..#..|..#..|..#..|..#..|..#..", Z="#####|....#|...#.|..#..|.#...|#....|#####",
    ["0"]=".###.|#..##|#.#.#|##..#|#...#|#...#|.###.", ["1"]="..#..|.##..|..#..|..#..|..#..|..#..|.###.",
    ["2"]=".###.|#...#|....#|..##.|.#...|#....|#####", ["3"]=".###.|#...#|....#|..##.|....#|#...#|.###.",
    ["4"]="...#.|..##.|.#.#.|#..#.|#####|...#.|...#.", ["5"]="#####|#....|####.|....#|....#|#...#|.###.",
    ["6"]=".###.|#....|####.|#...#|#...#|#...#|.###.", ["7"]="#####|....#|...#.|..#..|..#..|..#..|..#..",
    ["8"]=".###.|#...#|#...#|.###.|#...#|#...#|.###.", ["9"]=".###.|#...#|#...#|.####|....#|....#|.###.",
    [":"]=".....|..#..|..#..|.....|..#..|..#..|.....", ["-"]=".....|.....|.....|#####|.....|.....|.....",
    ["."]=".....|.....|.....|.....|.....|..#..|..#..", ["/"]="....#|...#.|...#.|..#..|.#...|.#...|#....",
    ["("]="...#.|..#..|.#...|.#...|.#...|..#..|...#.", [")"]=".#...|..#..|...#.|...#.|...#.|..#..|.#...",
    ["["]="..###|..#..|..#..|..#..|..#..|..#..|..###", ["]"]="###..|..#..|..#..|..#..|..#..|..#..|###..",
    [">"]=".#...|..#..|...#.|....#|...#.|..#..|.#...", [" "] =".....|.....|.....|.....|.....|.....|....."
  },
  DIG7 = {
    ["0"]=".#####.|##...##|##...##|##...##|##...##|##...##|##...##|##...##|##...##|##...##|.#####.",
    ["1"]="...##..|.####..|...##..|...##..|...##..|...##..|...##..|...##..|...##..|...##..|.######",
    ["2"]=".#####.|##...##|.....##|.....##|....##.|...##..|..##...|.##....|##.....|##.....|#######",
    ["3"]=".#####.|##...##|.....##|.....##|..####.|.....##|.....##|.....##|.....##|##...##|.#####.",
    ["4"]="....###|...####|..##.##|.##..##|##...##|#######|.....##|.....##|.....##|.....##|.....##",
    ["5"]="#######|##.....|##.....|######.|.....##|.....##|.....##|.....##|.....##|##...##|.#####.",
    ["6"]=".#####.|##...##|##.....|##.....|######.|##...##|##...##|##...##|##...##|##...##|.#####.",
    ["7"]="#######|##...##|.....##|....##.|....##.|...##..|...##..|..##...|..##...|..##...|..##...",
    ["8"]=".#####.|##...##|##...##|##...##|.#####.|##...##|##...##|##...##|##...##|##...##|.#####.",
    ["9"]=".#####.|##...##|##...##|##...##|.######|.....##|.....##|.....##|.....##|##...##|.#####.",
    [":"]=".......|.......|..###..|..###..|.......|.......|.......|..###..|..###..|.......|......."
  },
  SPLASH_SL45 = "101.|101.|101.|101.|9.7#3.4#3.11#2.5#7.5#3.11#3.4#5.3#5.7#4.|7.9#3.4#3.11#2.6#5.6#3.11#3.5#4.3#3.9#4.|6.4#5.1#3.4#3.11#2.6#5.6#3.11#3.5#4.3#2.4#5.1#4.|6.4#9.4#3.4#9.7#4.6#3.5#9.6#3.3#2.4#10.|6.6#7.4#3.4#9.7#3.7#3.5#9.7#2.3#2.6#8.|6.8#5.4#3.4#9.7#3.7#3.5#9.2#1.4#2.3#2.8#6.|7.8#4.4#3.10#3.3#1.4#1.3#1.4#3.10#4.2#1.5#1.3#3.8#5.|8.8#3.4#3.10#3.3#1.4#1.3#1.4#3.10#4.2#2.4#1.3#4.8#4.|11.6#2.4#3.4#9.3#2.6#2.4#3.5#9.2#2.8#7.6#3.|13.4#2.4#3.4#9.3#2.6#2.4#3.5#9.2#3.7#9.4#3.|13.4#2.4#3.4#9.3#2.6#2.4#3.5#9.2#3.7#2.1#6.4#3.|6.11#2.4#3.11#2.3#3.4#3.4#3.11#3.2#4.6#2.10#4.|6.10#3.4#3.11#2.3#3.4#3.4#3.11#3.2#5.5#2.10#4.|6.8#5.4#3.11#2.3#4.2#4.4#3.11#3.2#5.5#3.7#6.|101.|101.|101.|101.|101.|101.|101.|26.5#6.3#15.4#6.7#29.|24.9#4.3#14.5#6.7#29.|23.10#4.3#13.6#5.3#34.|23.3#4.4#3.3#13.2#1.3#5.3#34.|23.3#11.3#12.3#1.3#5.3#34.|23.4#10.3#12.2#2.3#5.7#30.|24.6#7.3#11.3#2.3#4.9#29.|25.8#4.3#11.2#3.3#4.3#3.4#28.|27.6#4.3#10.3#3.3#11.3#28.|30.4#3.3#10.2#4.3#11.3#28.|31.3#3.3#9.12#9.3#28.|22.4#4.4#3.3#9.12#2.3#4.3#28.|23.11#3.10#9.3#4.4#2.3#29.|23.10#4.10#9.3#5.8#29.|25.6#6.10#9.3#6.5#31.|101.|101.|101.|101.|101.",
  WAIT_FRAMES = {
    "16.|16.|6.1#9.|5.1#10.|4.1#11.|4.1#3.1#7.|4.1#3.1#7.|4.1#3.1#7.|5.1#3.1#6.|2.11#3.|2.11#3.|2.14#|2.11#2.1#|2.11#2.1#|2.11#2.1#|2.11#1.1#1.|2.13#1.|2.11#3.|2.11#3.|2.11#3.|2.11#3.|2.11#3.|2#1.9#1.2#1.|1#3.7#3.1#1.|1#3.7#3.1#1.|1.2#9.2#2.|3.9#4.|16.|16.|16.",
    "8.1#7.|8.1#7.|8.1#7.|9.1#6.|10.1#5.|6.1#3.1#5.|6.1#3.1#5.|6.1#3.1#5.|5.1#3.1#6.|2.11#3.|2.1#9.1#3.|2.1#9.4#|2.11#2.1#|2.11#2.1#|2.11#2.1#|2.11#1.1#1.|2.13#1.|2.11#3.|2.11#3.|2.11#3.|2.11#3.|2.11#3.|2#1.9#1.2#1.|1#3.7#3.1#1.|1#3.7#3.1#1.|1.2#9.2#2.|3.9#4.|16.|16.|16.",
    "16.|16.|16.|9.1#6.|10.1#5.|10.1#5.|10.1#5.|5.2#2.1#6.|5.1#3.1#6.|2.11#3.|2.1#9.1#3.|2.1#9.4#|2.1#9.1#2.1#|2.1#9.1#2.1#|2.1#9.1#2.1#|2.11#1.1#1.|2.13#1.|2.11#3.|2.11#3.|2.11#3.|2.11#3.|2.11#3.|2#1.9#1.2#1.|1#3.7#3.1#1.|1#3.7#3.1#1.|1.2#9.2#2.|3.9#4.|16.|16.|16.",
    "16.|16.|16.|16.|16.|10.1#5.|10.1#5.|6.1#2.1#6.|5.1#3.1#6.|2.11#3.|2.1#9.1#3.|2.1#9.4#|2.1#9.1#2.1#|2.1#9.1#2.1#|2.1#9.1#2.1#|2.1#9.1#1.1#1.|2.1#9.3#1.|2.1#9.1#3.|2.11#3.|2.11#3.|2.11#3.|2.11#3.|2#1.9#1.2#1.|1#3.7#3.1#1.|1#3.7#3.1#1.|1.2#9.2#2.|3.9#4.|16.|16.|16.",
    "16.|16.|16.|16.|16.|16.|16.|16.|16.|2.11#3.|2.1#9.1#3.|2.1#9.4#|2.1#9.1#2.1#|2.1#9.1#2.1#|2.1#9.1#2.1#|2.1#9.1#1.1#1.|2.1#9.3#1.|2.1#9.1#3.|2.1#9.1#3.|2.1#9.1#3.|2.1#9.1#3.|2.1#9.1#3.|2#1.1#7.1#1.2#1.|1#3.1#5.1#3.1#1.|1#3.7#3.1#1.|1.2#9.2#2.|3.9#4.|16.|16.|16."
  },
  HOURGLASS_FRAMES = {
    "19.|19.|19.|19.|19.|3.14#2.|3.5#8.1#2.|4.12#3.|4.1#1.8#1.1#3.|4.1#1.8#1.1#3.|5.1#1.6#1.1#4.|5.1#2.4#2.1#4.|6.1#1.4#1.1#5.|7.1#1.2#1.1#6.|8.1#2.1#7.|8.1#2.1#7.|7.1#4.1#6.|6.1#6.1#5.|5.1#8.1#4.|5.1#8.1#4.|4.1#10.1#3.|4.1#10.1#3.|4.12#3.|3.5#8.1#2.|3.14#2.|19.|19.|19.|19.|19.",
    "19.|19.|19.|19.|19.|3.14#2.|3.1#8.5#2.|4.12#3.|4.1#10.1#3.|4.1#1.8#1.1#3.|5.1#1.6#1.1#4.|5.1#1.5#2.1#4.|6.1#1.4#1.1#5.|7.1#1.2#1.1#6.|8.2#1.1#7.|8.4#7.|7.1#1.2#1.1#6.|6.1#6.1#5.|5.1#4.1#3.1#4.|5.1#8.1#4.|4.1#5.2#3.1#3.|4.1#2.5#3.1#3.|4.12#3.|3.1#8.5#2.|3.14#2.|19.|19.|19.|19.|19.",
    "19.|19.|19.|19.|19.|3.14#2.|3.1#8.5#2.|4.12#3.|4.1#10.1#3.|4.1#10.1#3.|5.1#8.1#4.|5.1#8.1#4.|6.1#1.4#1.1#5.|7.1#1.2#1.1#6.|8.2#1.1#7.|8.4#7.|7.1#1.2#1.1#6.|6.1#3.1#2.1#5.|5.1#3.2#3.1#4.|5.1#4.1#3.1#4.|4.1#4.2#4.1#3.|4.1#3.4#3.1#3.|4.12#3.|3.1#8.5#2.|3.14#2.|19.|19.|19.|19.|19.",
    "19.|19.|19.|19.|19.|3.14#2.|3.1#8.5#2.|4.12#3.|4.1#10.1#3.|4.1#10.1#3.|5.1#8.1#4.|5.1#8.1#4.|6.1#6.1#5.|7.1#4.1#6.|8.1#2.1#7.|8.1#2.1#7.|7.1#1.2#1.1#6.|6.1#1.4#1.1#5.|5.1#2.4#2.1#4.|5.1#1.6#1.1#4.|4.1#1.8#1.1#3.|4.12#3.|4.12#3.|3.1#8.5#2.|3.14#2.|19.|19.|19.|19.|19.",
    "19.|19.|19.|19.|19.|11.3#5.|10.2#2.1#4.|12.5#2.|9.1#3.1#2.1#2.|9.1#4.1#2.1#1.|9.1#4.5#|9.1#6.3#|9.1#7.2#|5.5#7.2#|3.3#2.1#6.3#1.|2.3#1.4#1.4#4.|2.9#8.|1.10#8.|1.1#2.5#1.1#8.|2.7#1.1#8.|3.1#2.3#1.1#8.|4.1#2.2#1.1#8.|4.6#9.|6.4#9.|7.2#10.|19.|19.|19.|19.|19.",
    "19.|19.|19.|19.|19.|19.|19.|19.|1.2#13.2#1.|1.1#1.2#9.2#1.1#1.|1.1#1.1#1.2#5.2#1.1#1.1#1.|1.1#1.2#2.1#3.1#3.1#1.1#1.|1.1#1.3#2.1#1.1#4.1#1.1#1.|1.1#1.5#1.1#5.1#1.1#1.|1.1#1.6#6.1#1.1#1.|1.1#1.6#6.1#1.1#1.|1.1#1.5#1.1#5.1#1.1#1.|1.5#2.1#1.1#4.3#1.|1.4#2.1#3.1#3.3#1.|1.3#1.2#5.2#1.3#1.|1.4#9.4#1.|1.2#13.2#1.|19.|19.|19.|19.|19.|19.|19.|19.",
    "19.|19.|19.|19.|19.|6.1#1.1#10.|5.1#2.2#9.|4.5#1.1#8.|3.1#2.3#1.1#8.|2.2#1.4#1.1#8.|2.7#1.1#8.|1.10#8.|1.10#8.|1.14#4.|2.3#2.2#2.1#1.3#3.|3.6#6.3#1.|7.3#7.2#|9.1#6.3#|9.1#5.2#1.1#|9.1#4.2#1.2#|9.1#3.2#1.2#1.|9.1#2.2#1.2#2.|10.1#1.4#3.|10.5#4.|11.3#5.|19.|19.|19.|19.|19."
  },
  BOOT_WORDMARK = "60:9.7#4.4#3.9#2.5#7.5#3.9#3.4#4.3#4.7#9.|61:8.9#3.4#3.9#2.6#5.6#3.9#3.4#4.3#3.9#8.|62:8.3#4.2#3.4#3.9#2.6#5.6#3.9#3.5#3.3#3.3#4.2#8.|63:8.4#8.4#3.3#8.7#3.7#3.3#9.5#3.3#3.4#13.|64:8.5#7.4#3.3#8.8#1.8#3.3#9.6#2.3#3.5#12.|65:9.5#6.4#3.8#3.17#3.9#3.7#1.3#4.5#11.|66:10.5#5.4#3.8#3.3#1.9#1.3#3.9#3.11#5.5#10.|67:11.5#4.4#3.8#3.3#2.7#2.3#3.9#3.3#1.7#6.5#9.|68:12.5#3.4#3.3#8.3#2.7#2.3#3.3#9.3#2.6#7.5#8.|69:13.4#3.4#3.3#8.3#3.5#3.3#3.3#9.3#3.5#8.4#8.|70:8.2#4.3#3.4#3.9#2.3#3.5#3.3#3.9#3.3#3.5#3.2#4.3#8.|71:8.9#3.4#3.9#2.3#4.3#4.3#3.9#3.3#4.4#3.9#8.|72:9.7#4.4#3.9#2.3#4.3#4.3#3.9#3.3#4.4#4.7#9.",
  BOOT_FRAMES = {
    "8:51.3#1.1#|9:46.14#|10:43.20#|11:41.23#|12:40.26#|13:38.1#1.27#|14:38.1#1.24#|15:35.30#|16:34.32#|17:33.34#|18:33.2#3.1#1.1#1.24#|19:32.5#6.9#1.12#|20:31.7#6.7#4.6#|21:31.6#7.5#7.5#|22:30.2#1.2#10.3#10.5#|23:30.4#11.2#11.1#1.3#|24:29.3#13.2#13.3#|25:29.5#12.1#|26:29.5#13.1#22.1#|27:29.4#26.1#|28:29.4#24.1#1.1#6.2#|29:29.3#26.2#4.3#|30:28.4#27.2#3.3#|31:29.2#2.1#26.2#3.2#7.2#|32:29.3#2.1#26.1#13.1#|33:29.2#1.1#42.2#|34:29.3#2.1#|35:29.2#1.2#2.1#|36:30.2#1.2#1.1#34.2#2.1#|37:30.4#1.1#2.1#30.6#|38:31.1#1.2#1.1#2.1#29.6#|39:31.5#1.1#3.1#26.7#|40:31.1#1.2#1.1#1.1#3.1#22.9#|41:32.1#1.2#1.1#1.1#1.1#22.10#|42:33.1#2.1#1.1#1.1#3.1#1.1#18.9#|43:34.2#1.1#1.1#1.1#1.1#3.1#2.1#13.5#1.2#|44:36.1#1.1#1.1#1.1#1.2#2.1#3.1#1.1#1.1#2.1#3.3#3.2#|45:36.4#1.1#1.1#2.1#1.1#1.1#6.1#3.1#4.1#1.1#|46:39.1#1.1#1.2#1.1#2.1#1.2#1.1#4.1#2.1#1.1#3.1#|47:38.1#1.2#2.1#1.2#1.1#2.1#1.1#1.1#3.1#1.1#1.3#|48:39.1#1.1#1.1#1.1#2.1#1.2#2.2#1.3#1.1#1.1#1.1#|49:42.3#1.2#1.1#2.2#2.2#2.1#1.2#|50:46.1#1.1#1.2#3.1#1.2#1.1#|51:51.1#1.1#",
    "8:51.2#1.1#|9:47.11#|10:44.17#|11:42.22#|12:40.2#4.2#2.16#|13:38.3#4.2#3.17#|14:40.8#2.18#|15:35.1#6.28#|16:34.1#2.1#2.7#2.22#|17:33.7#1.6#2.1#1.21#|18:33.7#2.6#8.17#|19:32.9#1.9#7.15#|20:31.9#2.10#6.9#1.6#|21:31.10#2.8#9.5#3.5#|22:30.11#3.3#14.3#6.3#|23:30.12#2.1#16.2#8.2#|24:29.14#18.2#9.2#|25:29.15#1.2#15.1#10.1#|26:29.18#|27:28.18#|28:29.17#|29:28.1#1.13#29.1#2.1#|30:29.14#29.1#2.1#|31:28.1#1.12#31.1#2.1#|32:28.1#1.11#32.1#|33:29.1#1.10#|34:29.12#|35:29.1#1.11#|36:30.12#|37:31.11#4.1#|38:30.1#1.10#2.3#|39:30.1#1.9#3.3#27.1#|40:31.1#1.7#4.3#26.1#|41:32.9#3.2#27.1#|42:32.1#1.6#1.1#3.1#26.1#|43:34.1#1.4#1.1#28.1#|44:35.5#2.2#1.2#1.1#19.1#|45:36.1#2.1#1.1#2.1#2.1#1.1#1.1#14.1#2.1#|46:36.2#1.1#2.1#2.1#3.1#2.1#1.1#1.1#3.1#1.1#1.1#2.1#|47:38.3#1.2#2.2#1.2#1.1#1.1#2.1#4.1#2.1#1.1#|48:40.2#2.2#7.1#1.1#1.2#1.1#2.2#1.1#|49:42.2#2.3#1.3#3.1#1.1#1.2#1.1#|50:46.3#1.1#2.3#1.1#1.1#|51:50.2#1.1#",
    "9:51.9#|10:47.15#|11:43.10#4.2#1.4#|12:43.1#5.3#5.2#2.5#|13:41.1#11.3#2.2#2.6#|14:39.2#14.5#3.6#|15:39.7#3.1#6.15#|16:38.23#2.9#|17:37.17#3.5#2.1#1.7#|18:35.20#2.5#5.1#1.4#|19:35.21#2.6#1.1#4.4#|20:34.22#3.8#4.4#|21:33.24#3.6#6.3#|22:33.25#3.2#10.1#|23:30.1#1.27#|24:33.27#14.1#|25:30.1#2.31#|26:33.31#|27:29.1#1.1#1.4#3.23#|28:41.22#|29:29.1#12.18#|30:30.1#1.1#9.18#|31:30.1#11.16#|32:30.1#1.1#10.15#|33:29.1#3.1#10.14#|34:29.2#1.1#11.14#|35:31.1#2.1#9.14#|36:30.1#1.2#1.1#8.15#|37:30.1#13.14#4.2#|38:31.3#1.2#6.15#4.1#|39:33.1#3.1#6.12#5.2#|40:32.1#1.2#1.1#1.1#5.10#5.2#|41:33.1#4.1#6.11#4.2#|42:33.1#1.2#4.1#3.10#5.1#|43:35.1#1.1#2.1#1.1#4.6#18.1#|44:36.1#1.1#4.1#1.1#1.6#17.1#|45:37.1#2.2#2.1#4.1#18.1#|46:37.2#3.1#1.1#1.2#1.1#1.1#1.1#8.1#3.1#|47:38.3#2.1#3.1#3.1#2.2#1.1#1.1#2.2#1.1#1.1#|48:41.2#1.2#2.1#1.1#1.1#3.1#3.1#3.1#1.1#|49:43.1#3.1#1.1#3.1#1.1#2.1#1.1#1.2#|50:47.1#1.1#1.1#1.2#2.1#1.1#|51:55.1#",
    "9:56.1#|10:54.8#|11:53.12#|12:53.1#5.4#2.1#|13:49.4#8.1#4.1#|14:50.1#13.2#1.1#|15:49.10#8.4#|16:48.17#2.5#|17:47.20#1.4#|18:46.22#2.3#|19:45.23#1.1#1.1#1.1#|20:45.24#1.3#|21:45.25#1.3#|22:30.1#13.27#2.2#|23:44.28#1.1#|24:30.1#14.28#|25:45.28#|26:29.1#16.29#|27:29.1#1.1#15.6#3.19#|28:29.2#27.16#|29:28.3#28.15#|30:28.4#27.14#|31:29.4#26.13#|32:29.6#25.12#|33:29.6#25.12#|34:29.7#25.11#|35:29.6#25.12#|36:30.5#25.12#|37:30.6#1.1#22.11#2.1#|38:30.5#1.1#22.11#3.1#|39:31.4#2.2#21.9#3.1#|40:31.4#4.1#20.9#3.1#|41:32.1#1.2#1.1#1.1#2.1#18.8#|42:32.2#3.1#2.1#19.8#|43:34.2#2.1#3.1#1.1#2.1#13.5#|44:35.2#2.1#1.1#1.1#1.1#2.1#12.4#3.1#1.1#|45:36.3#1.1#3.1#1.1#2.1#1.1#1.1#7.1#4.1#|46:38.2#1.2#1.1#2.1#2.1#3.1#2.1#5.1#3.2#|47:39.1#4.2#2.1#1.1#1.1#2.1#2.1#1.1#3.2#|48:40.3#3.2#3.1#1.1#2.1#1.1#2.2#2.1#|49:42.4#2.1#1.1#1.1#1.2#1.1#1.3#1.2#1.1#|50:46.1#1.1#1.1#1.2#1.1#1.2#|51:51.1#",
    "10:43.2#|11:40.2#20.3#|12:39.2#21.4#|13:37.2#22.2#4.1#|14:36.1#25.1#|15:34.1#27.6#|16:33.1#28.7#|17:33.1#27.11#|18:32.1#27.13#|19:60.14#|20:32.1#27.14#|21:31.1#1.1#26.15#|22:60.15#|23:29.2#29.16#|24:29.2#1.2#27.15#|25:30.1#1.4#26.14#|26:29.8#26.14#|27:28.1#2.9#24.4#2.7#|28:29.1#1.10#31.5#|29:29.12#31.5#|30:28.1#1.13#29.5#|31:29.16#1.1#26.4#|32:28.20#25.4#|33:29.21#23.4#|34:29.21#23.3#|35:31.18#24.4#|36:29.1#1.17#24.4#|37:30.1#2.15#24.3#|38:30.3#1.13#24.4#|39:31.16#25.2#|40:33.14#24.3#|41:32.1#1.13#24.3#|42:32.2#1.9#3.1#23.2#|43:34.1#1.8#1.2#3.1#6.1#8.1#3.1#|44:35.9#3.2#2.1#1.1#1.1#3.1#2.1#1.1#2.1#1.1#|45:36.6#1.1#1.2#2.1#2.1#3.1#3.1#5.1#1.1#|46:37.5#1.1#1.1#1.1#1.2#2.2#3.1#2.1#1.2#2.1#|47:38.3#1.2#1.1#1.1#2.2#2.3#1.2#1.1#2.2#|48:40.2#1.1#1.1#1.3#2.2#2.1#2.1#1.3#1.1#|49:41.3#1.2#1.1#1.3#1.2#1.5#1.1#|50:46.1#2.1#1.1#1.3#1.2#|51:51.1#",
    "9:49.5#|10:43.9#|11:42.9#|12:40.4#2.3#|13:38.9#|14:37.9#|15:35.9#|16:34.6#32.1#|17:34.3#6.1#28.1#|18:34.3#35.2#|19:33.4#35.3#|20:34.2#36.3#|21:34.2#2.2#33.3#|22:31.1#5.4#32.3#|23:30.1#8.2#33.3#|24:30.1#9.1#5.3#25.3#|25:31.1#8.1#3.9#22.3#|26:29.1#2.1#11.10#21.2#|27:30.1#13.13#19.2#|28:29.2#1.1#11.14#|29:29.1#3.1#8.17#|30:29.3#10.19#|31:31.1#1.1#1.1#6.21#|32:29.2#1.1#9.24#|33:30.1#1.1#1.1#2.1#4.25#|34:29.3#1.1#1.1#7.24#|35:30.1#1.1#1.1#8.23#|36:30.1#1.1#2.1#2.1#6.20#|37:31.3#1.1#1.1#7.20#|38:31.1#1.2#1.1#1.1#1.1#1.1#4.17#|39:32.1#1.2#2.1#9.16#|40:32.1#1.3#1.2#1.1#6.15#|41:33.1#2.1#2.1#2.1#1.1#3.13#12.1#|42:33.3#1.2#1.2#1.1#3.13#|43:35.3#1.2#2.1#1.1#1.11#12.1#|44:36.2#1.1#1.2#1.1#1.1#1.10#2.1#2.1#1.1#1.1#1.1#1.1#|45:37.2#1.1#1.1#2.1#1.9#2.1#2.1#2.1#4.1#|46:38.3#1.2#1.1#1.9#3.1#1.1#3.1#1.2#|47:40.2#1.1#1.1#1.6#2.2#1.1#1.1#1.2#1.2#|48:41.2#1.1#1.1#1.4#1.2#1.1#2.1#1.1#1.2#1.1#|49:44.2#1.4#1.2#1.1#1.2#1.1#1.2#|50:48.3#1.4#1.1#|51:51.1#4.1#",
    "8:50.1#|9:46.7#3.3#|10:43.18#|11:43.10#3.5#|12:42.14#1.3#|13:41.18#|14:41.18#|15:42.12#1.2#|16:42.8#|17:44.5#|18:44.5#|19:45.4#|20:32.1#12.4#4.1#|21:46.4#2.2#|22:30.1#21.4#|23:30.1#23.2#|24:30.1#24.2#6.1#|25:30.1#1.1#28.7#|26:29.1#30.9#|27:30.1#1.1#28.9#|28:29.2#29.12#|29:29.2#28.14#|30:29.1#1.1#1.1#24.16#|31:29.2#1.1#26.16#|32:30.1#1.1#1.1#24.17#|33:29.2#1.1#26.17#|34:30.1#1.1#1.1#1.1#22.17#|35:29.3#1.1#26.15#|36:30.1#1.2#2.1#2.1#21.14#|37:30.2#2.1#2.1#24.13#|38:32.1#1.2#1.1#2.1#22.11#|39:31.2#1.1#1.1#1.1#2.1#22.9#|40:32.2#1.1#1.1#1.1#2.1#20.10#|41:32.1#1.1#1.1#1.1#1.1#2.1#19.8#|42:33.2#1.2#1.1#1.1#3.1#2.1#13.8#2.1#|43:34.3#1.1#2.1#4.1#1.1#13.7#2.1#|44:36.2#1.2#1.4#3.1#1.2#1.1#1.1#2.1#1.7#1.2#|45:36.1#1.2#1.1#4.2#1.1#3.1#3.1#3.5#|46:37.1#1.6#1.1#1.1#1.2#2.1#1.1#2.6#1.3#|47:39.1#4.1#1.1#1.1#2.1#1.1#1.1#1.1#1.6#1.1#|48:40.4#1.2#1.2#1.2#1.1#1.6#2.1#1.1#|49:41.1#1.2#2.1#2.1#2.1#1.1#2.7#|50:47.1#1.1#1.3#3.1#3.1#|51:54.2#",
    "8:49.8#1.1#|9:47.1#2.10#|10:52.11#|11:41.1#10.14#|12:39.2#11.12#1.2#|13:38.1#13.16#|14:37.1#15.16#|15:35.2#18.14#|16:34.1#23.6#4.1#|17:59.5#|18:32.2#26.4#|19:61.3#|20:31.1#29.4#|21:31.1#1.1#28.3#3.1#|22:30.1#1.1#35.2#|23:30.1#2.1#35.2#|24:30.2#38.1#|25:29.2#1.1#1.1#39.2#|26:29.2#43.3#|27:29.2#1.2#40.3#|28:29.3#4.1#37.4#|29:29.3#1.1#1.1#37.5#|30:28.5#1.1#38.5#|31:29.1#1.5#1.2#33.6#|32:28.2#1.5#1.1#1.1#33.5#|33:29.2#1.5#3.1#32.5#|34:29.3#1.2#1.3#2.1#31.4#|35:30.3#1.2#1.1#1.1#2.1#30.4#|36:30.8#2.1#1.1#31.3#|37:30.6#1.1#1.1#4.1#1.1#27.2#|38:31.8#1.2#1.1#1.1#6.2#20.2#|39:31.8#2.1#3.1#1.1#25.3#|40:32.11#2.1#1.1#25.2#|41:32.8#2.2#1.1#2.1#1.1#2.1#14.1#1.1#1.2#|42:33.9#2.1#2.1#3.1#2.1#1.1#1.1#2.1#2.1#1.1#4.3#|43:34.8#2.1#1.1#2.3#1.1#1.1#1.1#1.1#1.1#1.1#1.1#2.4#|44:36.8#1.4#3.1#1.1#1.1#2.1#2.1#2.2#2.2#|45:36.7#1.2#1.1#1.3#1.1#1.1#1.2#1.2#2.1#2.3#|46:38.2#1.4#1.3#1.3#1.1#1.1#2.1#1.5#1.3#|47:39.3#1.3#1.8#1.2#1.1#1.1#1.1#1.2#|48:40.4#1.2#1.3#1.1#1.2#1.10#|49:43.2#1.2#1.5#1.3#1.1#1.2#1.1#|50:46.1#1.2#1.1#1.3#1.4#|51:49.5#1.2#",
    "8:50.3#1.1#1.1#|9:46.4#4.2#1.4#|10:43.6#11.4#|11:41.7#14.3#|12:39.7#16.5#|13:38.6#4.1#14.5#|14:36.5#2.1#20.5#|15:34.6#26.5#|16:34.6#28.4#|17:33.7#28.5#|18:32.7#31.3#|19:31.6#34.2#|20:31.5#36.1#|21:31.3#38.2#|22:30.4#3.1#36.1#|23:30.3#|24:29.5#4.1#|25:29.1#2.1#|26:29.2#7.2#|27:29.2#1.1#2.1#|28:29.3#3.2#|29:28.3#2.3#1.1#|30:28.1#1.6#3.1#2.1#|31:28.4#1.2#1.2#2.1#2.4#|32:28.1#1.2#2.1#1.2#7.5#|33:28.6#12.5#|34:30.1#1.1#1.2#1.1#1.1#6.3#1.2#|35:29.5#1.1#2.1#9.1#3.2#|36:29.2#1.1#1.1#1.1#3.1#1.3#3.1#|37:30.2#1.1#1.1#1.1#1.6#3.2#|38:31.4#1.1#1.12#|39:31.1#1.2#1.15#22.1#|40:31.2#1.18#|41:32.3#1.17#20.1#|42:32.2#1.19#17.1#|43:34.3#1.17#1.1#3.1#1.1#5.1#1.1#|44:35.1#1.17#3.1#6.3#2.1#|45:35.3#1.3#1.1#1.11#2.1#1.4#3.3#|46:36.2#1.1#1.1#1.2#1.7#3.1#1.1#4.1#1.1#1.1#|47:38.4#1.2#1.9#1.1#1.6#1.2#|48:39.1#1.2#1.2#3.1#1.1#2.4#1.3#1.3#|49:40.1#1.2#1.4#1.4#1.1#1.2#1.1#1.2#|50:46.6#1.1#1.2#1.1#|51:53.1#2.1#",
    "8:51.1#1.2#|9:47.11#|10:44.15#|11:42.18#|12:40.18#|13:39.14#2.2#|14:37.16#8.1#|15:36.18#|16:35.19#|17:34.19#|18:33.20#|19:32.18#|20:32.7#1.6#|21:33.4#3.6#|22:33.2#7.5#|23:30.1#2.2#7.5#|24:30.1#1.2#10.3#|25:30.1#2.1#11.1#|26:30.1#1.2#8.1#13.1#|27:30.1#3.1#16.1#|28:29.1#1.1#8.1#2.1#6.2#|29:30.1#2.1#8.2#3.5#|30:29.2#1.1#9.2#4.4#|31:29.1#1.1#1.1#9.2#3.3#2.2#6.1#1.1#|32:29.1#1.1#2.1#9.2#16.5#|33:29.2#1.1#1.1#29.4#|34:30.2#1.1#1.1#10.1#1.1#15.2#1.1#|35:31.2#1.1#2.1#30.1#|36:30.2#1.1#1.1#1.1#1.1#19.3#3.1#|37:31.2#1.1#1.1#19.6#3.1#|38:31.1#1.2#1.1#1.2#1.1#13.9#1.2#|39:32.1#1.1#1.1#2.1#2.1#12.12#|40:32.3#1.2#1.1#3.1#7.1#1.15#|41:33.1#1.1#1.1#2.2#2.1#5.18#|42:33.2#1.1#1.2#2.1#3.1#1.1#1.18#5.1#|43:35.1#1.3#1.2#1.2#1.1#2.17#2.1#1.1#|44:36.1#1.1#1.1#1.1#2.1#1.2#2.7#1.8#4.1#|45:37.1#1.1#1.1#1.2#1.1#2.1#1.4#3.1#1.6#1.1#1.2#|46:37.2#1.1#1.1#2.1#1.1#2.1#3.1#1.1#5.2#1.1#1.2#|47:38.4#1.3#1.2#1.3#1.1#1.3#1.1#1.2#1.1#1.1#|48:41.2#2.2#1.1#1.1#1.1#1.1#3.3#1.2#1.2#|49:43.3#1.1#1.1#1.1#1.1#1.3#3.1#1.2#|50:48.2#1.1#1.3#1.1#1.1#|51:47.1#2.1#5.1#"
  }
}


for i = 1, 101 * 80 do LCDSL45.buf[i] = 0; LCDSL45.prev[i] = 0 end

function LCDSL45.clear(v)
  local val = v or 0
  for i = 1, 8080 do LCDSL45.buf[i] = val end
end

function LCDSL45.setPx(x, y, v)
  if x >= 0 and x < 101 and y >= 0 and y < 80 then
    LCDSL45.buf[y * 101 + x + 1] = v or 1
  end
end

function LCDSL45.fillRect(x, y, w, h, v)
  local x1, y1 = math.max(0, x), math.max(0, y)
  local x2, y2 = math.min(100, x + w - 1), math.min(79, y + h - 1)
  local val = v or 1
  for py = y1, y2 do
    local off = py * 101 + 1
    for px = x1, x2 do LCDSL45.buf[off + px] = val end
  end
end

function LCDSL45.blitRle(rows, x0, y0, v)
  local list = (type(rows) == "table") and rows or nil
  local val = v or 1
  if list then
    for r, line in ipairs(list) do
      local col = 0
      for cntStr, ch in string.gmatch(line, "(%d+)([.#])") do
        local cnt = tonumber(cntStr) or 0
        if ch == "#" and cnt > 0 then LCDSL45.fillRect(x0 + col, y0 + r - 1, cnt, 1, val) end
        col = col + cnt
      end
    end
  else
    local py = y0
    for rowStr in string.gmatch(rows or "", "[^|]+") do
      local col = 0
      for cntStr, ch in string.gmatch(rowStr, "(%d+)([.#])") do
        local cnt = tonumber(cntStr) or 0
        if ch == "#" and cnt > 0 then LCDSL45.fillRect(x0 + col, py, cnt, 1, val) end
        col = col + cnt
      end
      py = py + 1
    end
  end
end

function LCDSL45.blitHalf(rle, x0, y0, v)
  local sy, val = 0, v or 1
  for rowStr in string.gmatch(rle or "", "[^|]+") do
    if sy % 2 == 0 then
      local col = 0
      for cntStr, ch in string.gmatch(rowStr, "(%d+)([.#])") do
        local cnt = tonumber(cntStr) or 0
        if ch == "#" and cnt > 0 then
          local hx1 = math.floor(col * 0.5)
          local hx2 = math.max(hx1 + 1, math.floor((col + cnt + 1) * 0.5))
          LCDSL45.fillRect(x0 + hx1, y0 + math.floor(sy * 0.5), hx2 - hx1, 1, val)
        end
        col = col + cnt
      end
    end
    sy = sy + 1
  end
end

function LCDSL45.drawText(str, x0, y0, v)
  local cx, up = x0, string.upper(str or "")
  for i = 1, #up do
    local g = LCDSL45.FONT5[string.sub(up, i, i)]
    if g then
      local py = y0
      for rStr in string.gmatch(g, "[^|]+") do
        for k = 1, #rStr do
          if string.sub(rStr, k, k) == "#" then LCDSL45.setPx(cx + k - 1, py, v or 1) end
        end
        py = py + 1
      end
    end
    cx = cx + 6
  end
end

function LCDSL45.drawClock7x11(str, x0, y0, v)
  local cx = x0
  for i = 1, #str do
    local g = LCDSL45.DIG7[string.sub(str, i, i)]
    if g then
      local py = y0
      for rStr in string.gmatch(g, "[^|]+") do
        for k = 1, #rStr do
          if string.sub(rStr, k, k) == "#" then LCDSL45.setPx(cx + k - 1, py, v or 1) end
        end
        py = py + 1
      end
    end
    cx = cx + 8
  end
end

local function oemDrawChassis(x0, y0, w, h, pal)
  local midX = x0 + w * 0.5
  local rimSlate = rgbm(0.42, 0.45, 0.50, 0.96)
  local antDark  = rgbm(0.18, 0.20, 0.23, 1.00)
  local antHi    = rgbm(0.34, 0.37, 0.42, 1.00)
  local silvHi   = rgbm(0.90, 0.92, 0.95, 1.00)
  local silvMid  = rgbm(0.80, 0.83, 0.87, 1.00)
  local silvShd  = rgbm(0.56, 0.59, 0.64, 1.00)
  local darkInk  = rgbm(0.12, 0.14, 0.17, 1.00)

  if not STATE.expanded then
    ui.drawRectFilled(vec2(x0 - 1, y0 - 1), vec2(x0 + w + 1, y0 + h + 1), rimSlate, UTIL.sc(14))
    ui.drawRectFilled(vec2(x0, y0), vec2(x0 + w, y0 + h), silvMid, UTIL.sc(13))
    UTIL.drawTxt(vec2(x0 + UTIL.sc(14), y0 + UTIL.sc(6)), "DBWorks DW-2001", darkInk, 11)
  else
    local bodyTop = y0 + UTIL.sc(46)
    local waistY  = y0 + UTIL.sc(222)
    local botIn   = UTIL.sc(11)

    local antX, antW = x0 + UTIL.sc(24), UTIL.sc(21)
    ui.drawRectFilled(vec2(antX - 1, y0 - 1), vec2(antX + antW + 1, bodyTop + UTIL.sc(16)), rimSlate, UTIL.sc(10))
    ui.drawRectFilled(vec2(antX, y0), vec2(antX + antW, bodyTop + UTIL.sc(14)), antDark, UTIL.sc(9))
    ui.drawRectFilled(vec2(antX + UTIL.sc(4), y0 + UTIL.sc(4)), vec2(antX + UTIL.sc(9), bodyTop + UTIL.sc(4)), antHi, UTIL.sc(2))

    ui.drawRectFilled(vec2(x0 - 1, bodyTop - 1), vec2(x0 + w + 1, waistY + UTIL.sc(36)), rimSlate, UTIL.sc(40))
    ui.drawRectFilled(vec2(x0 + botIn - 1, waistY - UTIL.sc(28)), vec2(x0 + w - botIn + 1, y0 + h + 1), rimSlate, UTIL.sc(38))
    ui.drawRectFilled(vec2(x0, bodyTop), vec2(x0 + w, waistY + UTIL.sc(36)), silvMid, UTIL.sc(39))
    ui.drawRectFilled(vec2(x0 + botIn, waistY - UTIL.sc(28)), vec2(x0 + w - botIn, y0 + h), silvMid, UTIL.sc(37))

    local mL, mR = x0 + UTIL.sc(10), x0 + w - UTIL.sc(10)
    ui.drawLine(vec2(mL, bodyTop + UTIL.sc(28)), vec2(mL + UTIL.sc(6), waistY - UTIL.sc(8)), silvShd, 1.2)
    ui.drawLine(vec2(mR, bodyTop + UTIL.sc(28)), vec2(mR - UTIL.sc(6), waistY - UTIL.sc(8)), silvShd, 1.2)
    ui.drawLine(vec2(mL + UTIL.sc(6), waistY - UTIL.sc(8)), vec2(midX - UTIL.sc(34), waistY - UTIL.sc(2)), silvShd, 1.1)
    ui.drawLine(vec2(mR - UTIL.sc(6), waistY - UTIL.sc(8)), vec2(midX + UTIL.sc(34), waistY - UTIL.sc(2)), silvShd, 1.1)
    ui.drawLine(vec2(midX - UTIL.sc(34), waistY - UTIL.sc(2)), vec2(midX + UTIL.sc(34), waistY - UTIL.sc(2)), silvHi, 1.1)

    local epY, epR = bodyTop + UTIL.sc(20), UTIL.sc(13.5)
    ui.drawCircleFilled(vec2(midX, epY), epR, silvHi, 24)
    ui.drawCircle(vec2(midX, epY), epR, silvShd, 24, 1.2)

    local dbM = UTIL.measure("DBWorks", 10)
    UTIL.drawTxt(vec2(midX - dbM.x * 0.5, bodyTop + UTIL.sc(38)), "DBWorks", darkInk, 10)

    local bzL, bzR = x0 + UTIL.sc(26), x0 + w - UTIL.sc(26)
    local bzT, bzB = bodyTop + UTIL.sc(57), waistY - UTIL.sc(18)
    ui.drawRect(vec2(bzL, bzT), vec2(bzR, bzB), silvShd, UTIL.sc(2), 1.0)

    local dwM = UTIL.measure("DW-2001", 10)
    UTIL.drawTxt(vec2(midX - dwM.x * 0.5, waistY - UTIL.sc(14)), "DW-2001", darkInk, 10)
  end

  local wY = STATE.expanded and (y0 + UTIL.sc(52)) or (y0 + UTIL.sc(7))
  local expLbl = STATE.expanded and "_" or "+"
  local eHov, eClk = UTIL.zoneHit(x0 + w - UTIL.sc(46), wY, UTIL.sc(15), UTIL.sc(13))
  ui.drawRectFilled(vec2(x0 + w - UTIL.sc(46), wY), vec2(x0 + w - UTIL.sc(31), wY + UTIL.sc(13)), eHov and pal.accent or silvShd, UTIL.sc(3))
  UTIL.drawTxt(vec2(x0 + w - UTIL.sc(41), wY - 1), expLbl, eHov and silvHi or darkInk, 10)
  if eClk then SKELETON.dispatch("TOGGLE_EXPAND") end

  local cHov, cClk = UTIL.zoneHit(x0 + w - UTIL.sc(28), wY, UTIL.sc(15), UTIL.sc(13))
  ui.drawRectFilled(vec2(x0 + w - UTIL.sc(28), wY), vec2(x0 + w - UTIL.sc(13), wY + UTIL.sc(13)), cHov and rgbm(0.85, 0.25, 0.25, 1.0) or silvShd, UTIL.sc(3))
  UTIL.drawTxt(vec2(x0 + w - UTIL.sc(23), wY), "X", cHov and silvHi or darkInk, 10)
  if cClk then STATE.open = false return false end

  local g = UTIL.sc(8)
  local gx = x0 + w - (STATE.expanded and UTIL.sc(26) or 4)
  ui.drawTriangleFilled(vec2(gx, y0 + h - 7), vec2(gx - g, y0 + h - 7), vec2(gx, y0 + h - 7 - g), silvShd)
  return true
end

function LCDSL45.composeIdle()
  LCDSL45.clear(0)
  -- Zone A: Top Status Bar (y = 0..9)
  LCDSL45.fillRect(3, 1, 1, 8, 1)
  LCDSL45.setPx(2, 1, 1); LCDSL45.setPx(4, 1, 1)
  for b = 1, 5 do
    LCDSL45.fillRect(4 + b * 2, 9 - (b + 2), 1, b + 2, 1)
  end
  if (STATE.unreadCount or 0) > 0 then
    LCDSL45.blitHalf(LCDSL45.ICONS.msg_new, 20, 0, 1)
    LCDSL45.drawText(tostring(STATE.unreadCount), 36, 1, 1)
  end
  if STORE.alertIdx == 4 then LCDSL45.blitHalf(LCDSL45.ICONS.s_beep, 40, 0, 1) end
  LCDSL45.blitHalf(LCDSL45.ICONS.s_iract, 58, 0, 1)

  -- Right Siemens 4-segment battery icon (x = 83..98)
  LCDSL45.fillRect(83, 2, 14, 1, 1); LCDSL45.fillRect(83, 8, 14, 1, 1)
  LCDSL45.fillRect(83, 2, 1, 7, 1); LCDSL45.fillRect(96, 2, 1, 7, 1)
  LCDSL45.fillRect(97, 4, 2, 3, 1)
  for seg = 0, 3 do LCDSL45.fillRect(85 + seg * 3, 4, 2, 3, 1) end

  -- Zone B: Top Hairline Rule (y = 10)
  LCDSL45.fillRect(1, 10, 99, 1, 1)

  -- Zone C: SIM Phone Number & 7x11 Digital Clock (y = 13..35)
  local simStr = UTIL.formatPhone(STATE.myNum)
  LCDSL45.drawText(simStr, math.max(2, math.floor((101 - #simStr * 6) * 0.5)), 13, 1)
  LCDSL45.drawClock7x11(UTIL.getSimTimeStrings().hhmm, 31, 23, 1)

  -- Zone D: Looping Terra/Wait_1..7 Hourglass Animation (y = 37..67)
  if #LCDSL45.WAIT_FRAMES > 0 then
    local wIdx = (math.floor(STATE.clock * 4) % #LCDSL45.WAIT_FRAMES) + 1
    LCDSL45.blitRle(LCDSL45.WAIT_FRAMES[wIdx], 42, 37, 1)
  end

  -- Zone E: Bottom Softkey Bar (y = 69..79)
  LCDSL45.fillRect(1, 69, 99, 1, 1)
  LCDSL45.fillRect(50, 70, 1, 9, 1)
  LCDSL45.blitHalf(LCDSL45.ICONS.m_menu, 2, 70, 1)
  LCDSL45.drawText("MENU", 19, 71, 1)
  LCDSL45.drawText("BOOK", 58, 71, 1)
  LCDSL45.blitHalf(LCDSL45.ICONS.m_book, 84, 70, 1)
end

function LCDSL45.composeApp()
  LCDSL45.clear(0)
  local titles = { HOME = "MAIN MENU", PHONE = "PHONE BOOK", SMS = "MESSAGES", OPTIONS = "SETTINGS", GAMES = "GAMES" }
  LCDSL45.blitHalf(LCDSL45.ICONS.m_menu, 2, 0, 1)
  LCDSL45.drawText(titles[STATE.screen] or STATE.screen, 19, 1, 1)
  LCDSL45.fillRect(1, 10, 99, 1, 1)

  local rLbl = "SELECT"
  if STATE.screen == "HOME" or STATE.screen == "PHONE" or STATE.screen == "OPTIONS" then
    if STATE.screen == "PHONE" and STATE.phoneMode == "ADD" then
      rLbl = ((STATE.addContactStep or 1) == 1) and "NEXT" or "SAVE"
      local step1 = ((STATE.addContactStep or 1) == 1)
      LCDSL45.drawText(step1 and "ENTER 7074 NUM" or "ENTER NAME", 3, 16, 1)
      LCDSL45.drawText(string.sub(step1 and (STATE.addContactNum or "") or (STATE.addContactName or ""), 1, 16), 3, 28, 1)
      LCDSL45.fillRect(1, 69, 99, 1, 1); LCDSL45.fillRect(50, 70, 1, 9, 1)
      LCDSL45.drawText("BACK", 3, 71, 1); LCDSL45.drawText(rLbl, 98 - #rLbl * 6, 71, 1)
      return
    elseif STATE.screen == "OPTIONS" and STATE.editQuickIdx then
      rLbl = "SAVE"
      LCDSL45.drawText("EDIT QUICK #" .. tostring(STATE.editQuickIdx), 3, 16, 1)
      LCDSL45.drawText(string.sub(STATE.editQuickText or "", 1, 16), 3, 28, 1)
      LCDSL45.drawText(string.sub(STATE.editQuickText or "", 17, 32), 3, 38, 1)
      LCDSL45.fillRect(1, 69, 99, 1, 1); LCDSL45.fillRect(50, 70, 1, 9, 1)
      LCDSL45.drawText("BACK", 3, 71, 1); LCDSL45.drawText(rLbl, 98 - #rLbl * 6, 71, 1)
      return
    end
    local skinNames = { legacy_stock = "DW2001", nokia_3320 = "3320", se_k800i = "K800I", moto_razr_v3 = "RAZR" }
    local presets = UTIL.getQuickReplies()
    local rows = { "PHONE BOOK", "MESSAGES", "SETTINGS", "GAMES" }
    if STATE.screen == "PHONE" then
      rows = {}
      for _, e in ipairs(UTIL.getPhoneDirectory()) do table.insert(rows, e.label) end
      rLbl = "SELECT"
    elseif STATE.screen == "OPTIONS" then
      rows = { "THEME:" .. (skinNames[STORE.skinId] or "DW2001"), "ALERT:" .. CFG.ALERT_MODES[STORE.alertIdx], "KEYS:" .. CFG.KEYPAD_MODES[STORE.keypadMode or 1], "RESET 1.0X", "AUDIO TEST", "Q1:" .. presets[1], "Q2:" .. presets[2], "Q3:" .. presets[3] }
      rLbl = "CHANGE"
    end
    local cur = (STATE.screen == "HOME") and STATE.menuIdx or STATE.subIdx
    local vis = math.min(#rows, 5)
    local startI = (cur > vis) and (cur - vis + 1) or 1
    for k = 0, vis - 1 do
      local i = startI + k
      local ry = 13 + k * 11
      local sel = (cur == i)
      if sel then LCDSL45.fillRect(2, ry, 97, 9, 1) end
      LCDSL45.drawText(string.sub((sel and ">" or " ") .. rows[i], 1, 16), 3, ry + 1, sel and 0 or 1)
    end
  elseif STATE.screen == "SMS" then
    if STATE.smsMode == "QUICKPICK" then
      rLbl = "SEND"
      local presets = UTIL.getQuickReplies()
      local qRows = { "1." .. presets[1], "2." .. presets[2], "3." .. presets[3], "4.CUSTOM TEXT" }
      STATE.subIdx = math.max(1, math.min(STATE.subIdx or 1, 4))
      for i = 1, 4 do
        local ry = 13 + (i - 1) * 11
        local sel = (STATE.subIdx == i)
        if sel then LCDSL45.fillRect(2, ry, 97, 9, 1) end
        LCDSL45.drawText(string.sub(qRows[i], 1, 16), 3, ry + 1, sel and 0 or 1)
      end
    elseif STATE.smsMode == "DIAL" or STATE.smsMode == "COMPOSE" then
      rLbl = (STATE.smsMode == "DIAL") and "NEXT" or "SEND"
      local hdr = (STATE.smsMode == "DIAL") and "TO:7074-X-XXXXX" or string.sub(UTIL.formatPhone(STATE.dialDigits), 1, 16)
      local val = (STATE.smsMode == "DIAL") and (STATE.dialDigits or "") or (STATE.composeText or "")
      LCDSL45.drawText(hdr, 3, 14, 1)
      LCDSL45.drawText(string.sub(val, 1, 16), 3, 26, 1)
      LCDSL45.drawText(string.sub(val, 17, 32), 3, 36, 1)
    else
      local threads, threadMap = UTIL.getSmsThreads()
      if not STATE.smsThread then
        rLbl = "OPEN"
        local rows = { "+ NEW SMS" }
        for _, th in ipairs(threads) do
          local cid = th.callerId or th.from
          local shortCid = (string.sub(cid, 1, 5) == "7074-") and string.sub(cid, 6, 12) or string.sub(cid, 1, 11)
          table.insert(rows, string.format("%s(%d)", shortCid, #th.msgs))
        end
        for i = 1, math.min(5, #rows) do
          local ry = 13 + (i - 1) * 11
          local sel = (STATE.subIdx == i)
          if sel then LCDSL45.fillRect(2, ry, 97, 9, 1) end
          LCDSL45.drawText(string.sub((sel and ">" or " ") .. rows[i], 1, 16), 3, ry + 1, sel and 0 or 1)
        end
      elseif STATE.smsMode == "READ" then
        rLbl = "REPLY"
        local cur = threadMap[STATE.smsThread]
        local msgs = cur and cur.msgs or {}
        local msg = msgs[STATE.subIdx] or msgs[1] or { from = STATE.smsThread, time = "--:--", msg = "EMPTY" }
        local lines = UTIL.wrapText(msg.msg, 16)
        local scr = math.max(1, math.min(STATE.readScroll or 1, #lines))
        LCDSL45.drawText(string.sub(UTIL.resolveCallerId(msg.from), 1, 16), 3, 13, 1)
        for k = 0, 3 do
          local ln = lines[scr + k]
          if ln then LCDSL45.drawText(string.sub(ln, 1, 16), 3, 24 + k * 10, 1) end
        end
      else
        rLbl = "REPLY"
        local cur = threadMap[STATE.smsThread]
        local msgs = cur and cur.msgs or {}
        local msg = msgs[STATE.subIdx] or msgs[1] or { from = STATE.smsThread, time = "--:--", msg = "EMPTY" }
        local lines = UTIL.wrapText(msg.msg, 16)
        local cid = UTIL.resolveCallerId(msg.from)
        local shortCid = (string.sub(cid, 1, 5) == "7074-") and string.sub(cid, 6, 12) or string.sub(cid, 1, 10)
        LCDSL45.drawText(string.format("%s %d/%d", shortCid, STATE.subIdx, #msgs), 3, 13, 1)
        local visLines = 4
        local off = 1
        if #lines > visLines then
          local maxOff = #lines - visLines + 1
          local cycle = maxOff + 2
          local step = math.floor((STATE.clock or 0) * 1.1) % cycle
          off = math.max(1, math.min(maxOff, step))
        end
        for k = 0, visLines - 1 do
          local ln = lines[off + k]
          if ln then LCDSL45.drawText(string.sub(ln, 1, 16), 3, 24 + k * 10, 1) end
        end
      end
    end
    if STATE.ackTimer > 0 and STATE.ackBanner ~= "" then
      LCDSL45.fillRect(2, 58, 97, 9, 1)
      LCDSL45.drawText(string.sub(STATE.ackBanner, 1, 16), 3, 59, 0)
    end
  elseif STATE.screen == "GAMES" then
    rLbl = "PLAY"
    LCDSL45.drawText("SNAKE.SIS V0.3", 4, 18, 1)
    LCDSL45.drawText("CARTRIDGE OK", 4, 30, 1)
  end

  LCDSL45.fillRect(1, 69, 99, 1, 1)
  LCDSL45.fillRect(50, 70, 1, 9, 1)
  LCDSL45.drawText("BACK", 3, 71, 1)
  LCDSL45.drawText(rLbl, 98 - #rLbl * 6, 71, 1)
end

function LCDSL45.render(gx, gy, px, ink)
  local ghostCol = rgbm(ink.r, ink.g, ink.b, 0.18)
  local bleedCol = rgbm(ink.r, ink.g, ink.b, 0.30)
  local pad = px * 0.08
  local shdOff = UTIL.sc(1.0)
  local r05, r07, r03 = UTIL.sc(0.5), UTIL.sc(0.7), UTIL.sc(0.3)
  local rectFn = ui.drawRectFilled
  for y = 0, 79 do
    local rowOff = y * 101 + 1
    local py = gy + y * px
    local x = 0
    while x < 101 do
      local idx = rowOff + x
      local prv = LCDSL45.prev[idx]
      if LCDSL45.buf[idx] == 1 then
        local s = x
        while x < 101 and LCDSL45.buf[rowOff + x] == 1 do
          LCDSL45.prev[rowOff + x] = 1
          x = x + 1
        end
        local x1, x2 = gx + s * px, gx + x * px
        _spP1.x, _spP1.y, _spP2.x, _spP2.y = x1 + shdOff, py + shdOff, x2 + shdOff, py + px + shdOff
        rectFn(_spP1, _spP2, ghostCol, r05)
        _spP1.x, _spP1.y, _spP2.x, _spP2.y = x1 - pad, py - pad, x2 + pad, py + px + pad
        rectFn(_spP1, _spP2, bleedCol, r07)
        _spP1.x, _spP1.y, _spP2.x, _spP2.y = x1 + pad, py + pad, x2 - pad, py + px - pad
        rectFn(_spP1, _spP2, ink, r03)
      else
        if prv > 0.04 then
          _spP1.x, _spP1.y, _spP2.x, _spP2.y = gx + x * px + pad, py + pad, gx + (x + 1) * px - pad, py + px - pad
          rectFn(_spP1, _spP2, rgbm(ink.r, ink.g, ink.b, prv * 0.22), r03)
          LCDSL45.prev[idx] = prv * 0.78
        else
          LCDSL45.prev[idx] = 0
        end
        x = x + 1
      end
    end
  end
end

local function oemDrawScreen(lcdX, lcdY, lcdW, lcdH, pal)
  if not STATE.expanded then
    SKELETON.drawScreen(lcdX, lcdY, lcdW, lcdH, pal)
    return
  end
  if (STATE.bootTimer or 0) > 0 then BOOT.draw(lcdX, lcdY, lcdW, lcdH, pal); return end

  local _, scrClk = UTIL.zoneHit(lcdX, lcdY, lcdW, lcdH)
  if scrClk then STATE.oemIdleTimer = 0 end

  local dimStage = ((STATE.oemIdleTimer or 0) > 4.5) and (STATE.flashTimer <= 0)
  local bgCol  = dimStage and rgbm(0.54, 0.56, 0.47, 0.99) or ((STATE.flashTimer > 0) and pal.lcdFlash or pal.lcdBg)
  local bgGlow = dimStage and rgbm(0.58, 0.60, 0.51, 1.00) or rgbm(0.95, 0.72, 0.24, 1.00)
  local shdCol = dimStage and rgbm(0.36, 0.38, 0.31, 0.65) or rgbm(0.32, 0.22, 0.06, 0.85)
  local ink    = pal.lcdInk

  ui.drawRectFilled(vec2(lcdX, lcdY), vec2(lcdX + lcdW, lcdY + lcdH), bgCol, 0)
  ui.drawRectFilled(vec2(lcdX + UTIL.sc(6), lcdY + UTIL.sc(5)), vec2(lcdX + lcdW - UTIL.sc(6), lcdY + lcdH - UTIL.sc(5)), bgGlow, UTIL.sc(3))
  local shdW = math.max(2, math.floor(UTIL.sc(2.8)))
  ui.drawRectFilled(vec2(lcdX, lcdY), vec2(lcdX + lcdW, lcdY + shdW), shdCol, 0)
  ui.drawRectFilled(vec2(lcdX, lcdY + shdW), vec2(lcdX + shdW, lcdY + lcdH), shdCol, 0)
  ui.drawRect(vec2(lcdX, lcdY), vec2(lcdX + lcdW, lcdY + lcdH), ink, 0, 1.0)

  local px = math.min((lcdW - UTIL.sc(8)) / 101, (lcdH - UTIL.sc(6)) / 80)
  local gx = lcdX + (lcdW - 101 * px) * 0.5
  local gy = lcdY + (lcdH - 80 * px) * 0.5

  if (STATE.oemWaitTimer or 0) > 0 then
    LCDSL45.clear(0)
    LCDSL45.fillRect(6, 12, 89, 56, 1)
    LCDSL45.fillRect(7, 13, 87, 54, 0)
    if #LCDSL45.HOURGLASS_FRAMES > 0 then
      local hIdx = (math.floor(STATE.clock * 10) % #LCDSL45.HOURGLASS_FRAMES) + 1
      LCDSL45.blitRle(LCDSL45.HOURGLASS_FRAMES[hIdx], 41, 18, 1)
    end
    LCDSL45.drawText("PLEASE WAIT", 18, 53, 1)
  elseif (STATE.oemIdleTimer or 0) > 16.0 then
    LCDSL45.clear(0)
    LCDSL45.drawClock7x11(UTIL.getSimTimeStrings().hhmm, 31, 28, 1)
    LCDSL45.drawText("DW-2001 STANDBY", 6, 65, 1)
  elseif STATE.screen == "IDLE" then
    LCDSL45.composeIdle()
  else
    LCDSL45.composeApp()
  end

  LCDSL45.render(gx, gy, px, ink)

  local _, lClk = UTIL.zoneHit(lcdX, lcdY + lcdH - UTIL.sc(18), UTIL.sc(56), UTIL.sc(18))
  if lClk then
    if (STATE.oemIdleTimer or 0) > 16.0 then STATE.oemIdleTimer = 0; UTIL.playChirp()
    elseif STATE.screen == "IDLE" then SKELETON.dispatch("HOME")
    elseif STATE.screen == "HOME" then STATE.screen = "IDLE"; UTIL.playChirp()
    else SKELETON.dispatch("SOFTKEY_R") end
  end
  local _, rClk = UTIL.zoneHit(lcdX + lcdW - UTIL.sc(56), lcdY + lcdH - UTIL.sc(18), UTIL.sc(56), UTIL.sc(18))
  if rClk and (STATE.oemIdleTimer or 0) <= 16.0 then
    if STATE.screen == "IDLE" then STATE.screen = "SMS"; STATE.subIdx = 1; UTIL.playChirp()
    else SKELETON.dispatch("SOFTKEY_L") end
  end
end




local function oemDrawKeypad(x0, y0, w, keyY, keyH, pal, navOnly)
  local midX = x0 + w * 0.5
  local keyHi   = rgbm(0.95, 0.97, 0.99, 1.00)
  local keyCap  = rgbm(0.88, 0.90, 0.94, 1.00)
  local keyDown = rgbm(0.70, 0.73, 0.78, 1.00)
  local groove  = rgbm(0.56, 0.59, 0.65, 1.00)
  local darkInk = rgbm(0.12, 0.14, 0.17, 1.00)
  local mDown   = ui.mouseDown(ui.MouseButton.Left)

  local navH = UTIL.sc(66)
  local dCy, dR = keyY + navH * 0.5, UTIL.sc(26)
  local wingW, wingH = UTIL.sc(38), UTIL.sc(20)
  local wings = {
    { x = midX - dR - wingW - UTIL.sc(2), y = keyY + UTIL.sc(6), act = "SOFTKEY_L", k = 1 },
    { x = midX + dR + UTIL.sc(2),         y = keyY + UTIL.sc(6), act = "SOFTKEY_R", k = 1 },
    { x = midX - dR - wingW - UTIL.sc(4), y = keyY + navH - wingH - UTIL.sc(6), act = "CALL", k = 2 },
    { x = midX + dR + UTIL.sc(4),         y = keyY + navH - wingH - UTIL.sc(6), act = "END",  k = 3 }
  }
  for _, wg in ipairs(wings) do
    local hov, clk = UTIL.zoneHit(wg.x, wg.y, wingW, wingH)
    local pr = hov and mDown
    local rad = math.min(wingW, wingH) * 0.44
    ui.drawRectFilled(vec2(wg.x, wg.y), vec2(wg.x + wingW, wg.y + wingH), pr and keyDown or (hov and keyHi or keyCap), rad)
    ui.drawRect(vec2(wg.x, wg.y), vec2(wg.x + wingW, wg.y + wingH), groove, rad, 1.0)
    local lipY = pr and (wg.y + 1.5) or (wg.y + wingH - 2.0)
    ui.drawLine(vec2(wg.x + rad * 0.7, lipY), vec2(wg.x + wingW - rad * 0.7, lipY), groove, 1.6)
    local cx, cy = wg.x + wingW * 0.5, wg.y + wingH * 0.5 + (pr and 0.8 or 0)
    if wg.k == 1 then
      ui.drawLine(vec2(cx - UTIL.sc(5.5), cy), vec2(cx + UTIL.sc(5.5), cy), darkInk, 1.8)
    elseif wg.k == 2 then
      ui.drawLine(vec2(cx - UTIL.sc(5.5), cy - UTIL.sc(1.5)), vec2(cx, cy + UTIL.sc(2)), darkInk, 2.0)
      ui.drawLine(vec2(cx, cy + UTIL.sc(2)), vec2(cx + UTIL.sc(5.5), cy + UTIL.sc(2.5)), darkInk, 2.0)
    else
      ui.drawLine(vec2(cx - UTIL.sc(6.5), cy + UTIL.sc(2.5)), vec2(cx - UTIL.sc(1.5), cy + UTIL.sc(1)), darkInk, 2.0)
      ui.drawLine(vec2(cx - UTIL.sc(1.5), cy + UTIL.sc(1)), vec2(cx + UTIL.sc(3), cy - UTIL.sc(1.5)), darkInk, 2.0)
      ui.drawCircle(vec2(cx + UTIL.sc(6.5), cy), UTIL.sc(2.4), darkInk, 10, 1.1)
    end
    if clk then
      if wg.act == "SOFTKEY_L" or wg.act == "CALL" then
        if STATE.screen == "IDLE" then
          SKELETON.dispatch("HOME")
        elseif STATE.screen == "HOME" then
          STATE.screen = "IDLE"; UTIL.playChirp()
        else
          SKELETON.dispatch("SOFTKEY_R")
        end
      else
        if STATE.screen == "IDLE" then
          STATE.screen = "SMS"; STATE.subIdx = 1; UTIL.playChirp()
        else
          SKELETON.dispatch("SOFTKEY_L")
        end
      end
    end
  end

  local dHov = UTIL.zoneHit(midX - dR, dCy - dR, dR * 2, dR * 2)
  ui.drawCircleFilled(vec2(midX, dCy), dR, (dHov and mDown) and keyDown or keyCap, 28)
  ui.drawCircleFilled(vec2(midX, dCy - UTIL.sc(2)), dR * 0.84, (dHov and mDown) and keyCap or keyHi, 24)
  ui.drawCircle(vec2(midX, dCy), dR, groove, 28, 1.1)

  local tOff, tSz = dR - UTIL.sc(5.5), UTIL.sc(2.8)
  ui.drawTriangleFilled(vec2(midX, dCy - tOff - tSz), vec2(midX - tSz, dCy - tOff + 1), vec2(midX + tSz, dCy - tOff + 1), darkInk)
  ui.drawTriangleFilled(vec2(midX, dCy + tOff + tSz), vec2(midX - tSz, dCy + tOff - 1), vec2(midX + tSz, dCy + tOff - 1), darkInk)
  ui.drawTriangleFilled(vec2(midX - tOff - tSz, dCy), vec2(midX - tOff + 1, dCy - tSz), vec2(midX - tOff + 1, dCy + tSz), darkInk)
  ui.drawTriangleFilled(vec2(midX + tOff + tSz, dCy), vec2(midX + tOff - 1, dCy - tSz), vec2(midX + tOff - 1, dCy + tSz), darkInk)

  local _, clkU = UTIL.zoneHit(midX - UTIL.sc(10), dCy - dR, UTIL.sc(20), UTIL.sc(14))
  local _, clkD = UTIL.zoneHit(midX - UTIL.sc(10), dCy + dR - UTIL.sc(14), UTIL.sc(20), UTIL.sc(14))
  local _, clkL = UTIL.zoneHit(midX - dR, dCy - UTIL.sc(10), UTIL.sc(14), UTIL.sc(20))
  local _, clkR = UTIL.zoneHit(midX + dR - UTIL.sc(14), dCy - UTIL.sc(10), UTIL.sc(14), UTIL.sc(20))
  if clkU then SKELETON.dispatch("DPAD_UP")
  elseif clkD then SKELETON.dispatch("DPAD_DOWN")
  elseif clkL then SKELETON.dispatch("DPAD_LEFT")
  elseif clkR then SKELETON.dispatch("DPAD_RIGHT") end


  if navOnly then return end

  local gridY = keyY + navH + UTIL.sc(8)
  local rowH  = (keyH - navH - UTIL.sc(34.5)) / 4
  local gap   = UTIL.sc(3.5)
  local keys  = {
    { "1", "oo" }, { "2", "ABC" }, { "3", "DEF" },
    { "4", "GHI" }, { "5", "JKL" }, { "6", "MNO" },
    { "7", "PQRS" }, { "8", "TUV" }, { "9", "WXYZ" },
    { "*", "" }, { "0", "+" }, { "#", "d" }
  }
  for r = 1, 4 do
    local rowW = (w - UTIL.sc(56)) - UTIL.sc((r - 1) * 8.4)
    local colW = (rowW - gap * 2) / 3
    local by   = gridY + (r - 1) * (rowH + gap)
    for c = 1, 3 do
      local idx = (r - 1) * 3 + c
      local bx  = (midX - rowW * 0.5) + (c - 1) * (colW + gap)
      local rad = math.min(colW, rowH) * 0.34
      local hov, clk = UTIL.zoneHit(bx, by, colW, rowH)
      local pr  = hov and mDown
      ui.drawRectFilled(vec2(bx, by), vec2(bx + colW, by + rowH), pr and keyDown or (hov and keyHi or keyCap), rad)
      ui.drawRect(vec2(bx, by), vec2(bx + colW, by + rowH), groove, rad, 1.0)
      local tyOff = pr and 0.8 or 0
      UTIL.drawTxt(vec2(bx + UTIL.sc(5), by + (rowH - UTIL.measure(keys[idx][1], 11).y) * 0.5 + tyOff), keys[idx][1], darkInk, 11)
      if idx == 10 then
        local blX, blY = bx + UTIL.sc(16), by + rowH * 0.5 + tyOff
        ui.drawTriangleFilled(vec2(blX, blY - UTIL.sc(2.8)), vec2(blX - UTIL.sc(2.8), blY + UTIL.sc(1.8)), vec2(blX + UTIL.sc(2.8), blY + UTIL.sc(1.8)), groove)
        ui.drawCircleFilled(vec2(blX, blY + UTIL.sc(2.8)), UTIL.sc(1.0), groove, 8)
      else
        UTIL.drawTxt(vec2(bx + UTIL.sc(14), by + (rowH - UTIL.measure(keys[idx][2], 9).y) * 0.5 + 1 + tyOff), keys[idx][2], groove, 9)
      end
      if clk then
        if UTIL.handleKeypadChar(keys[idx][1]) then UTIL.playChirp()
        elseif idx == 2 then SKELETON.dispatch("DPAD_UP")
        elseif idx == 8 then SKELETON.dispatch("DPAD_DOWN")
        elseif idx == 4 then SKELETON.dispatch("DPAD_LEFT")
        elseif idx == 6 then SKELETON.dispatch("DPAD_RIGHT")
        else UTIL.playChirp() end
      end
    end
  end
end

SKINS.legacy_stock = {
  name = "DBWorks DW-2001 OEM",
  palette = {
    chassisBg     = rgbm(0.79, 0.82, 0.86, 0.99),
    chassisBorder = rgbm(0.18, 0.20, 0.23, 1.00),
    accent        = rgbm(0.92, 0.66, 0.16, 1.00),
    titleText     = rgbm(0.10, 0.12, 0.15, 1.00),
    lcdBg         = rgbm(0.86, 0.63, 0.18, 0.99),
    lcdFlash      = rgbm(0.98, 0.78, 0.30, 1.00),
    lcdBorder     = rgbm(0.18, 0.15, 0.08, 1.00),
    lcdInk        = rgbm(0.10, 0.08, 0.04, 1.00),
    lcdInkDim     = rgbm(0.28, 0.21, 0.08, 0.92)
  },
  metrics = {
    miniW   = 236,
    miniH   = 76,
    miniLcd = { x = 16, y = 26, w = 204, h = 40 },
    fullW   = 216,
    fullH   = 464,
    fullLcd = { x = 27, y = 105, w = 162, h = 94 },
    keypadY = 230,
    navH    = 66,
    keypadH = 212
  },
  drawChassis = oemDrawChassis,
  drawScreen  = oemDrawScreen,
  drawKeypad  = oemDrawKeypad
}

-- === 05B. NOKIA 3320 84x48 VIRTUAL LCD COMPOSITOR & STN RENDERER ============
function LCD3320.clear(v)
  local val = v or 0
  for i = 1, 4032 do LCD3320.buf[i] = val end
end

function LCD3320.setPx(x, y, v)
  if x >= 0 and x < 84 and y >= 0 and y < 48 then
    LCD3320.buf[y * 84 + x + 1] = v or 1
  end
end

function LCD3320.fillRect(x, y, w, h, v)
  local x1 = math.max(0, x)
  local y1 = math.max(0, y)
  local x2 = math.min(83, x + w - 1)
  local y2 = math.min(47, y + h - 1)
  local val = v or 1
  for py = y1, y2 do
    local rowOff = py * 84 + 1
    for px = x1, x2 do LCD3320.buf[rowOff + px] = val end
  end
end

function LCD3320.invertRect(x, y, w, h)
  local x1 = math.max(0, x)
  local y1 = math.max(0, y)
  local x2 = math.min(83, x + w - 1)
  local y2 = math.min(47, y + h - 1)
  for py = y1, y2 do
    local rowOff = py * 84 + 1
    for px = x1, x2 do
      local idx = rowOff + px
      LCD3320.buf[idx] = (LCD3320.buf[idx] == 0) and 1 or 0
    end
  end
end

function LCD3320.blitRle(rle, x0, y0, v)
  local py = y0
  local val = v or 1
  for rowStr in string.gmatch(rle, "[^|]+") do
    local px = x0
    for cntStr, ch in string.gmatch(rowStr, "(%d+)([.#])") do
      local cnt = tonumber(cntStr) or 0
      if ch == "#" then
        for k = 0, cnt - 1 do LCD3320.setPx(px + k, py, val) end
      end
      px = px + cnt
    end
    py = py + 1
  end
end

function LCD3320.drawText(str, x0, y0, v)
  local cx = x0
  local up = string.upper(str or "")
  for i = 1, #up do
    local g = LCD3320.FONT4[string.sub(up, i, i)]
    if g then
      local py = y0
      for rStr in string.gmatch(g, "[^|]+") do
        for k = 1, #rStr do
          if string.sub(rStr, k, k) == "#" then LCD3320.setPx(cx + k - 1, py, v or 1) end
        end
        py = py + 1
      end
    end
    cx = cx + 4
  end
end

function LCD3320.composeCal()
  LCD3320.clear(0)
  LCD3320.fillRect(0, 0, 84, 1, 1)
  LCD3320.fillRect(0, 47, 84, 1, 1)
  LCD3320.fillRect(0, 0, 1, 48, 1)
  LCD3320.fillRect(83, 0, 1, 48, 1)
  for y = 3, 18 do
    for x = 3, 26 do
      if (x + y) % 2 == 0 then LCD3320.setPx(x, y, 1) end
    end
  end
  LCD3320.blitRle(LCD3320.ICONS.ant, 30, 3, 1)
  LCD3320.blitRle(LCD3320.ICONS.bat, 48, 3, 1)
  LCD3320.blitRle(LCD3320.ICONS.sms, 30, 12, 1)
  LCD3320.blitRle(LCD3320.ICONS.tel, 48, 12, 1)
  LCD3320.drawText("84X48 PCD8544 CAL", 6, 24, 1)
  LCD3320.fillRect(5, 33, 74, 9, 1)
  LCD3320.drawText("INVERSE ROW TEST", 9, 35, 0)
end

function LCD3320.composeStandby(deepSleep)
  LCD3320.clear(0)
  for b = 0, 3 do
    local bw = 2 + (4 - b)
    local by = 2 + b * 7
    LCD3320.fillRect(1, by, bw, 5, 1)
    LCD3320.fillRect(83 - bw, by, bw, 5, 1)
  end
  LCD3320.drawText("D", 8, 2, 1)
  if (STATE.unreadCount or 0) > 0 then
    LCD3320.blitRle(LCD3320.ICONS.sms, 14, 1, 1)
    LCD3320.drawText(tostring(STATE.unreadCount), 30, 2, 1)
  end
  LCD3320.blitRle(LCD3320.ICONS.ant, 1, 31, 1)
  LCD3320.blitRle(LCD3320.ICONS.bat, 67, 30, 1)
  local simStr = UTIL.formatPhone(STATE.myNum)
  if deepSleep then
    LCD3320.drawText(UTIL.getSimTimeStrings().hhmm, 32, 14, 1)
    LCD3320.drawText(simStr, math.max(12, math.floor((84 - #simStr * 4) * 0.5)), 23, 1)
    LCD3320.drawText("UNLOCK", 1, 41, 1)
  else
    LCD3320.drawText("NOKIA 3320", 22, 13, 1)
    LCD3320.drawText(simStr, math.max(12, math.floor((84 - #simStr * 4) * 0.5)), 22, 1)
    LCD3320.drawText("MENU", 1, 41, 1)
    LCD3320.drawText("NAMES", 63, 41, 1)
  end
end

function LCD3320.blitRle2x(rle, x0, y0, v)
  local py = y0
  local val = v or 1
  for rowStr in string.gmatch(rle, "[^|]+") do
    local px = x0
    for cntStr, ch in string.gmatch(rowStr, "(%d+)([.#])") do
      local cnt = tonumber(cntStr) or 0
      if ch == "#" then LCD3320.fillRect(px, py, cnt * 2, 2, val) end
      px = px + cnt * 2
    end
    py = py + 2
  end
end

function LCD3320.composeHome()
  LCD3320.clear(0)
  LCD3320.drawText(tostring(STATE.menuIdx), 78, 1, 1)
  local titles = { "PHONE BOOK", "MESSAGES", "SETTINGS", "GAMES" }
  local icons  = { LCD3320.ICONS.tel, LCD3320.ICONS.sms, LCD3320.ICONS.set, LCD3320.ICONS.gam }
  local widths = { 19, 15, 19, 20 }
  local t = titles[STATE.menuIdx] or "MENU"
  LCD3320.drawText(t, math.max(2, math.floor((84 - #t * 4) * 0.5)), 8, 1)
  LCD3320.drawText("<", 4, 21, 1)
  LCD3320.drawText(">", 76, 21, 1)
  local iw = (widths[STATE.menuIdx] or 16) * 2
  LCD3320.blitRle2x(icons[STATE.menuIdx] or LCD3320.ICONS.tel, math.floor((84 - iw) * 0.5), 17, 1)
  LCD3320.drawText("SELECT", 1, 41, 1)
  LCD3320.drawText("BACK", 67, 41, 1)
end

function LCD3320.composeSubmenu()
  LCD3320.clear(0)
  local idxStr = string.format("%d-%d", STATE.menuIdx, STATE.subIdx)
  LCD3320.drawText(idxStr, 83 - #idxStr * 4, 1, 1)
  local subTitles = { PHONE = "PHONE BOOK", SMS = "MESSAGES", OPTIONS = "SETTINGS", GAMES = "GAMES" }
  LCD3320.drawText(subTitles[STATE.screen] or STATE.screen, 1, 1, 1)
  LCD3320.fillRect(0, 7, 84, 1, 1)

  local lLbl = "SELECT"
  if STATE.screen == "PHONE" or STATE.screen == "OPTIONS" then
    if STATE.screen == "PHONE" and STATE.phoneMode == "ADD" then
      lLbl = ((STATE.addContactStep or 1) == 1) and "NEXT" or "SAVE"
      local step1 = ((STATE.addContactStep or 1) == 1)
      LCD3320.drawText(step1 and "ENTER 7074 NUM" or "ENTER NAME", 2, 10, 1)
      LCD3320.drawText(string.sub(step1 and (STATE.addContactNum or "") or (STATE.addContactName or ""), 1, 20), 2, 19, 1)
      LCD3320.drawText(lLbl, 1, 41, 1); LCD3320.drawText("BACK", 67, 41, 1)
      return
    elseif STATE.screen == "OPTIONS" and STATE.editQuickIdx then
      lLbl = "SAVE"
      LCD3320.drawText("EDIT QUICK #" .. tostring(STATE.editQuickIdx), 2, 10, 1)
      LCD3320.drawText(string.sub(STATE.editQuickText or "", 1, 20), 2, 18, 1)
      LCD3320.drawText(string.sub(STATE.editQuickText or "", 21, 40), 2, 25, 1)
      LCD3320.drawText(lLbl, 1, 41, 1); LCD3320.drawText("BACK", 67, 41, 1)
      return
    end
    local skinNames = { legacy_stock = "DW2001", nokia_3320 = "3320", se_k800i = "K800I", moto_razr_v3 = "RAZR" }
    local presets = UTIL.getQuickReplies()
    local rows = {}
    if STATE.screen == "PHONE" then
      for _, e in ipairs(UTIL.getPhoneDirectory()) do table.insert(rows, e.label) end
      lLbl = "SELECT"
    else
      rows = { "THEME:" .. (skinNames[STORE.skinId] or "3320"), "ALERT:" .. CFG.ALERT_MODES[STORE.alertIdx], "KEYS:" .. CFG.KEYPAD_MODES[STORE.keypadMode or 1], "RESET 1.0X", "CHIRP TEST", "Q1:" .. presets[1], "Q2:" .. presets[2], "Q3:" .. presets[3] }
      lLbl = "CHANGE"
    end
    local vis = math.min(#rows, 4)
    local startI = (STATE.subIdx > vis) and (STATE.subIdx - vis + 1) or 1
    for k = 0, vis - 1 do
      local i = startI + k
      local ry = 9 + k * 7
      local sel = (STATE.subIdx == i)
      if sel then LCD3320.fillRect(1, ry, 80, 7, 1) end
      LCD3320.drawText(string.sub(rows[i], 1, 19), 2, ry + 1, sel and 0 or 1)
    end
    LCD3320.fillRect(82, 9, 1, 28, 1)
    local thumbY = 9 + math.floor(((STATE.subIdx - 1) / math.max(1, #rows - 1)) * 22)
    LCD3320.fillRect(81, thumbY, 3, 6, 1)
  elseif STATE.screen == "SMS" then
    if STATE.smsMode == "QUICKPICK" then
      lLbl = "SEND"
      local presets = UTIL.getQuickReplies()
      local qRows = { "1." .. presets[1], "2." .. presets[2], "3." .. presets[3], "4.CUSTOM TEXT" }
      STATE.subIdx = math.max(1, math.min(STATE.subIdx or 1, 4))
      for i = 1, 4 do
        local ry = 9 + (i - 1) * 7
        local sel = (STATE.subIdx == i)
        if sel then LCD3320.fillRect(1, ry, 82, 7, 1) end
        LCD3320.drawText(string.sub(qRows[i], 1, 20), 2, ry + 1, sel and 0 or 1)
      end
    elseif STATE.smsMode == "DIAL" or STATE.smsMode == "COMPOSE" then
      lLbl = (STATE.smsMode == "DIAL") and "NEXT" or "SEND"
      local hdr = (STATE.smsMode == "DIAL") and "TO:7074-X-XXXXX" or UTIL.formatPhone(STATE.dialDigits)
      local val = (STATE.smsMode == "DIAL") and (STATE.dialDigits or "") or (STATE.composeText or "")
      LCD3320.drawText(string.sub(hdr, 1, 20), 2, 10, 1)
      LCD3320.drawText(string.sub(val, 1, 20), 2, 18, 1)
      LCD3320.drawText(string.sub(val, 21, 40), 2, 25, 1)
    else
      local threads, threadMap = UTIL.getSmsThreads()
      if not STATE.smsThread then
        lLbl = "OPEN"
        local rows = { "+ NEW SMS" }
        for _, th in ipairs(threads) do
          table.insert(rows, string.format("%s(%d)", th.callerId or th.from, #th.msgs))
        end
        for i = 1, math.min(4, #rows) do
          local ry = 9 + (i - 1) * 7
          local sel = (STATE.subIdx == i)
          if sel then LCD3320.fillRect(1, ry, 82, 7, 1) end
          LCD3320.drawText(string.sub(rows[i], 1, 20), 2, ry + 1, sel and 0 or 1)
        end
      elseif STATE.smsMode == "READ" then
        lLbl = "REPLY"
        local cur = threadMap[STATE.smsThread]
        local msgs = cur and cur.msgs or {}
        local m = msgs[STATE.subIdx] or msgs[1] or { from = STATE.smsThread, time = "--:--", msg = "EMPTY" }
        local lines = UTIL.wrapText(m.msg, 20)
        local scr = math.max(1, math.min(STATE.readScroll or 1, #lines))
        LCD3320.drawText(string.sub(UTIL.resolveCallerId(m.from), 1, 20), 2, 9, 1)
        for k = 0, 2 do
          local ln = lines[scr + k]
          if ln then LCD3320.drawText(string.sub(ln, 1, 20), 2, 16 + k * 7, 1) end
        end
      else
        lLbl = "OPEN"
        local cur = threadMap[STATE.smsThread]
        local msgs = cur and cur.msgs or {}
        local vis = math.min(#msgs, 2)
        local startI = (STATE.subIdx > vis) and (STATE.subIdx - vis + 1) or 1
        for k = 0, vis - 1 do
          local idx = startI + k
          local m = msgs[idx]
          local ry = 9 + k * 14
          local sel = (STATE.subIdx == idx)
          if sel then LCD3320.fillRect(1, ry, 82, 13, 1) end
          LCD3320.drawText(string.sub(m.time .. " " .. UTIL.resolveCallerId(m.from), 1, 20), 2, ry + 1, sel and 0 or 1)
          LCD3320.drawText(string.sub(m.msg, 1, 20), 2, ry + 7, sel and 0 or 1)
        end
      end
    end
    if STATE.ackTimer > 0 and STATE.ackBanner ~= "" then
      LCD3320.fillRect(1, 33, 82, 7, 1)
      LCD3320.drawText(string.sub(STATE.ackBanner, 1, 20), 2, 34, 0)
    end
  elseif STATE.screen == "GAMES" then
    lLbl = "PLAY"
    LCD3320.fillRect(4, 11, 76, 1, 1)
    LCD3320.fillRect(4, 31, 76, 1, 1)
    LCD3320.blitRle(LCD3320.ICONS.gam, 8, 14, 1)
    LCD3320.drawText("SNAKE II", 32, 15, 1)
    LCD3320.drawText("PRESS SELECT", 18, 24, 1)
  end

  LCD3320.drawText(lLbl, 1, 41, 1)
  LCD3320.drawText("BACK", 67, 41, 1)
end

function LCD3320.render(gx, gy, px, ink)
  local ghostCol = rgbm(ink.r, ink.g, ink.b, 0.20)
  local bleedCol = rgbm(ink.r, ink.g, ink.b, 0.34)
  local pad = px * 0.08
  local shdOff = UTIL.sc(1.1)
  local r06, r08, r04 = UTIL.sc(0.6), UTIL.sc(0.8), UTIL.sc(0.4)
  local rectFn = ui.drawRectFilled

  for y = 0, 47 do
    local rowOff = y * 84 + 1
    local py = gy + y * px
    local x = 0
    while x < 84 do
      local idx = rowOff + x
      local cur = LCD3320.buf[idx]
      local prv = LCD3320.prev[idx]
      if cur == 1 then
        local s = x
        while x < 84 and LCD3320.buf[rowOff + x] == 1 do
          LCD3320.prev[rowOff + x] = 1
          x = x + 1
        end
        local x1, x2 = gx + s * px, gx + x * px
        _spP1.x, _spP1.y, _spP2.x, _spP2.y = x1 + shdOff, py + shdOff, x2 + shdOff, py + px + shdOff
        rectFn(_spP1, _spP2, ghostCol, r06)
        _spP1.x, _spP1.y, _spP2.x, _spP2.y = x1 - pad, py - pad, x2 + pad, py + px + pad
        rectFn(_spP1, _spP2, bleedCol, r08)
        _spP1.x, _spP1.y, _spP2.x, _spP2.y = x1 + pad, py + pad, x2 - pad, py + px - pad
        rectFn(_spP1, _spP2, ink, r04)
      else
        if prv > 0.04 then
          _spP1.x, _spP1.y, _spP2.x, _spP2.y = gx + x * px + pad, py + pad, gx + (x + 1) * px - pad, py + px - pad
          rectFn(_spP1, _spP2, rgbm(ink.r, ink.g, ink.b, prv * 0.24), r04)
          LCD3320.prev[idx] = prv * 0.78
        else
          LCD3320.prev[idx] = 0
        end
        x = x + 1
      end
    end
  end
end

SKINS.nokia_3320 = {
  name = "Nokia 3320 Brick",
  palette = {
    chassisBg     = rgbm(0.10, 0.15, 0.26, 0.99),
    chassisBorder = rgbm(0.04, 0.07, 0.13, 1.00),
    accent        = rgbm(0.78, 0.82, 0.88, 1.00),
    titleText     = rgbm(0.94, 0.96, 1.00, 1.00),
    lcdBg         = rgbm(0.52, 0.64, 0.36, 0.99),
    lcdFlash      = rgbm(0.67, 0.80, 0.47, 1.00),
    lcdBorder     = rgbm(0.18, 0.24, 0.13, 1.00),
    lcdInk        = rgbm(0.06, 0.09, 0.04, 1.00),
    lcdInkDim     = rgbm(0.18, 0.26, 0.11, 0.92)
  },
  metrics = {
    miniW   = 236,
    miniH   = 76,
    miniLcd = { x = 18, y = 26, w = 200, h = 40 },
    fullW   = 226,
    fullH   = 446,
    fullLcd = { x = 35, y = 74, w = 156, h = 130 },
    keypadY = 210,
    navH    = 68,
    keypadH = 224
  },

  drawChassis = function(x0, y0, w, h, pal)
    local cache = SKINS.nokia_3320._cache
    if not cache then
      cache = {
        rimDark  = rgbm(0.03, 0.05, 0.10, 0.99),
        navyDeep = rgbm(0.06, 0.09, 0.17, 0.98),
        navyHi   = rgbm(0.18, 0.26, 0.42, 0.50),
        silvMid  = rgbm(0.78, 0.82, 0.88, 1.00),
        silvShd  = rgbm(0.50, 0.54, 0.61, 1.00),
        dotBlk   = rgbm(0.01, 0.02, 0.04, 1.00),
        closeRed = rgbm(0.85, 0.25, 0.25, 1.00),
        hw = {}, cosTop = {}, sinTop = {}, cosBot = {}, sinBot = {}
      }
      local steps, segs = 48, 36
      for i = 0, steps do
        local t = i / steps
        if t <= 0.14 then
          local u = 1.0 - (t / 0.14)
          cache.hw[i] = 0.92 * math.sqrt(math.max(0, 1.0 - u * u))
        elseif t <= 0.46 then
          local u = (t - 0.14) / 0.32
          cache.hw[i] = 0.92 + 0.075 * math.sin(u * math.pi * 0.65)
        elseif t >= 0.87 then
          local u = (t - 0.87) / 0.13
          cache.hw[i] = 0.86 * math.sqrt(math.max(0, 1.0 - u * u))
        else
          local m = (t - 0.46) / 0.41
          cache.hw[i] = 0.985 - 0.125 * math.pow(m, 1.1)
        end
      end
      for i = 0, segs do
        local aTop = math.pi + (i / segs) * math.pi
        local aBot = (i / segs) * math.pi
        cache.cosTop[i], cache.sinTop[i] = math.cos(aTop), math.sin(aTop)
        cache.cosBot[i], cache.sinBot[i] = math.cos(aBot), math.sin(aBot)
      end
      SKINS.nokia_3320._cache = cache
    end
    local midX = x0 + w * 0.5
    local rimDark, navyDeep, navyHi = cache.rimDark, cache.navyDeep, cache.navyHi
    local silvMid, silvShd = cache.silvMid, cache.silvShd

    if not STATE.expanded then
      ui.drawRectFilled(vec2(x0 - 1.5, y0 - 1.5), vec2(x0 + w + 1.5, y0 + h + 1.5), rimDark, UTIL.sc(18))
      ui.drawRectFilled(vec2(x0, y0), vec2(x0 + w, y0 + h), pal.chassisBg, UTIL.sc(16))
      UTIL.drawTxt(vec2(x0 + UTIL.sc(18), y0 + UTIL.sc(6)), "NOKIA 3320", pal.titleText, 11)
    else
      local base = w * 0.5
      local steps, segs = 48, 36
      for pad = 2.0, 0.0, -2.0 do
        local col = (pad > 0) and rimDark or pal.chassisBg
        ui.pathClear()
        for i = 0, steps do
          local t = i / steps
          local hw = base * cache.hw[i] + pad
          ui.pathLineTo(vec2(midX + hw, y0 - pad + (h + pad * 2) * t))
        end
        for i = steps, 0, -1 do
          local t = i / steps
          local hw = base * cache.hw[i] + pad
          ui.pathLineTo(vec2(midX - hw, y0 - pad + (h + pad * 2) * t))
        end
        ui.pathFillConvex(col)
      end

      local inset = UTIL.sc(3.0)
      for i = 1, steps - 1 do
        local t1, t2 = i / steps, (i + 1) / steps
        local hw1, hw2 = base * cache.hw[i] - inset, base * cache.hw[i + 1] - inset
        local y1R, y2R = y0 + h * t1, y0 + h * t2
        ui.drawLine(vec2(midX + hw1, y1R), vec2(midX + hw2, y2R), rimDark, 1.0)
        ui.drawLine(vec2(midX - hw1, y1R), vec2(midX - hw2, y2R), rimDark, 1.0)
      end

      local uTopY = y0 + UTIL.sc(3.0)
      local uBotY = y0 + UTIL.sc(275)
      local uInBotY = y0 + UTIL.sc(237)
      local rxOut = w * 0.478
      local rxIn  = w * 0.425

      ui.pathClear()
      for i = 0, segs do
        ui.pathLineTo(vec2(midX + cache.cosTop[i] * (rxOut * 0.92), uTopY + UTIL.sc(46) + cache.sinTop[i] * UTIL.sc(46)))
      end
      for i = 0, segs do
        ui.pathLineTo(vec2(midX + cache.cosBot[i] * (rxOut * 0.95), uBotY - UTIL.sc(54) + cache.sinBot[i] * UTIL.sc(54)))
      end
      ui.pathFillConvex(silvMid)

      ui.pathClear()
      for i = 0, segs do
        ui.pathLineTo(vec2(midX + cache.cosTop[i] * (rxIn * 0.92), uTopY + UTIL.sc(5.5) + UTIL.sc(41) + cache.sinTop[i] * UTIL.sc(41)))
      end
      for i = 0, segs do
        ui.pathLineTo(vec2(midX + cache.cosBot[i] * (rxIn * 0.95), uInBotY - UTIL.sc(33) + cache.sinBot[i] * UTIL.sc(33)))
      end
      ui.pathFillConvex(pal.chassisBg)

      -- 5 Slightly Larger, Darker Black Vertical Earpiece Dots inside subtle recessed channel
      local epTop = y0 + UTIL.sc(14)
      ui.drawRectFilled(vec2(midX - UTIL.sc(2.6), epTop - UTIL.sc(2)), vec2(midX + UTIL.sc(2.6), epTop + UTIL.sc(31)), navyHi, UTIL.sc(2.2))
      for i = 0, 4 do
        local ey = epTop + UTIL.sc(2) + i * UTIL.sc(6.4)
        ui.drawCircleFilled(vec2(midX, ey), UTIL.sc(1.85), rgbm(0.01, 0.02, 0.04, 1.00), 12)
      end

      -- Tightened Silver-Rimmed Dark Recessed Plaque Hugging NOKIA Wordmark
      local nkM = UTIL.measure("NOKIA", 10)
      local pW = nkM.x + UTIL.sc(10)
      local pH = nkM.y + UTIL.sc(2.5)
      local pX, pY = midX - pW * 0.5, y0 + UTIL.sc(51)
      ui.drawRect(vec2(pX, pY), vec2(pX + pW, pY + pH), silvMid, UTIL.sc(1.8), 1.0)
      ui.drawRectFilled(vec2(pX + 1, pY + 1), vec2(pX + pW - 1, pY + pH - 1), navyDeep, UTIL.sc(1.2))
      UTIL.drawTxt(vec2(midX - nkM.x * 0.5, pY + (pH - nkM.y) * 0.5 - 0.5), "NOKIA", pal.titleText, 10)

      -- Soft Pillow-Shaped Navy Bevel Recess for LCD (no sharp black rectangle)
      local lx, ly = x0 + UTIL.sc(35), y0 + UTIL.sc(74)
      local lw, lh = UTIL.sc(156), UTIL.sc(130)
      local bow = UTIL.sc(4.0)
      ui.pathClear()
      ui.pathLineTo(vec2(lx - UTIL.sc(2), ly))
      ui.pathLineTo(vec2(lx + lw * 0.25, ly - bow * 0.65))
      ui.pathLineTo(vec2(midX, ly - bow))
      ui.pathLineTo(vec2(lx + lw * 0.75, ly - bow * 0.65))
      ui.pathLineTo(vec2(lx + lw + UTIL.sc(2), ly))
      ui.pathLineTo(vec2(lx + lw + UTIL.sc(2), ly + lh))
      ui.pathLineTo(vec2(lx + lw * 0.75, ly + lh + bow * 0.65))
      ui.pathLineTo(vec2(midX, ly + lh + bow))
      ui.pathLineTo(vec2(lx + lw * 0.25, ly + lh + bow * 0.65))
      ui.pathLineTo(vec2(lx - UTIL.sc(2), ly + lh))
      ui.pathFillConvex(navyDeep)

      -- Bottom chin microphone pinhole
      ui.drawCircleFilled(vec2(midX, y0 + h - UTIL.sc(7.5)), UTIL.sc(1.5), rimDark, 10)
    end

    -- Minimalist top-right window controls
    local expLbl = STATE.expanded and "_" or "+"
    local eHov, eClk = UTIL.zoneHit(x0 + w - UTIL.sc(44), y0 + UTIL.sc(8), UTIL.sc(16), UTIL.sc(14))
    ui.drawRectFilled(vec2(x0 + w - UTIL.sc(44), y0 + UTIL.sc(8)), vec2(x0 + w - UTIL.sc(28), y0 + UTIL.sc(22)), eHov and silvMid or rimDark, UTIL.sc(4))
    UTIL.drawTxt(vec2(x0 + w - UTIL.sc(39), y0 + UTIL.sc(7)), expLbl, eHov and rimDark or pal.titleText, 10)
    if eClk then SKELETON.dispatch("TOGGLE_EXPAND") end

    local cHov, cClk = UTIL.zoneHit(x0 + w - UTIL.sc(25), y0 + UTIL.sc(8), UTIL.sc(16), UTIL.sc(14))
    ui.drawRectFilled(vec2(x0 + w - UTIL.sc(25), y0 + UTIL.sc(8)), vec2(x0 + w - UTIL.sc(9), y0 + UTIL.sc(22)), cHov and rgbm(0.85, 0.25, 0.25, 1.0) or rimDark, UTIL.sc(4))
    UTIL.drawTxt(vec2(x0 + w - UTIL.sc(20), y0 + UTIL.sc(8)), "X", pal.titleText, 10)
    if cClk then STATE.open = false return false end

    -- Subtle bottom-right resize grip
    local g = UTIL.sc(8)
    local gx = x0 + w - (STATE.expanded and UTIL.sc(18) or 4)
    ui.drawTriangleFilled(
      vec2(gx, y0 + h - 6),
      vec2(gx - g, y0 + h - 6),
      vec2(gx, y0 + h - 6 - g),
      silvShd
    )
    return true
  end,

  drawScreen = function(lcdX, lcdY, lcdW, lcdH, pal)
    if not STATE.expanded then
      SKELETON.drawScreen(lcdX, lcdY, lcdW, lcdH, pal)
      return
    end
    if (STATE.bootTimer or 0) > 0 then BOOT.draw(lcdX, lcdY, lcdW, lcdH, pal); return end

    local _, scrClk = UTIL.zoneHit(lcdX, lcdY, lcdW, lcdH)
    if scrClk then STATE.nokiaIdleTimer = 0 end

    local lightOff = ((STATE.nokiaIdleTimer or 0) > 6.5) and (STATE.flashTimer <= 0)
    local deepSleep = ((STATE.nokiaIdleTimer or 0) > 20.0) and (STATE.flashTimer <= 0)
    local bgCol = (STATE.flashTimer > 0) and pal.lcdFlash or (lightOff and rgbm(0.41, 0.49, 0.34, 0.99) or pal.lcdBg)
    local ink = pal.lcdInk
    local midX = lcdX + lcdW * 0.5
    local bow = UTIL.sc(3.2)

    ui.pathClear()
    ui.pathLineTo(vec2(lcdX, lcdY + UTIL.sc(2)))
    ui.pathLineTo(vec2(lcdX + lcdW * 0.25, lcdY - bow * 0.6))
    ui.pathLineTo(vec2(midX, lcdY - bow))
    ui.pathLineTo(vec2(lcdX + lcdW * 0.75, lcdY - bow * 0.6))
    ui.pathLineTo(vec2(lcdX + lcdW, lcdY + UTIL.sc(2)))
    ui.pathLineTo(vec2(lcdX + lcdW, lcdY + lcdH - UTIL.sc(2)))
    ui.pathLineTo(vec2(lcdX + lcdW * 0.75, lcdY + lcdH + bow * 0.6))
    ui.pathLineTo(vec2(midX, lcdY + lcdH + bow))
    ui.pathLineTo(vec2(lcdX + lcdW * 0.25, lcdY + lcdH + bow * 0.6))
    ui.pathLineTo(vec2(lcdX, lcdY + lcdH - UTIL.sc(2)))
    ui.pathFillConvex(bgCol)

    local _, calClk = UTIL.zoneHit(lcdX + lcdW - UTIL.sc(24), lcdY, UTIL.sc(24), UTIL.sc(20))
    if calClk then LCD3320.calMode = not LCD3320.calMode; UTIL.playChirp() end

    local px = UTIL.sc(1.66)
    local gx = lcdX + (lcdW - 84 * px) * 0.5
    local gy = lcdY + (lcdH - 48 * px) * 0.5

    if LCD3320.calMode then
      LCD3320.composeCal()
    elseif STATE.screen == "IDLE" then
      LCD3320.composeStandby(deepSleep)
    elseif STATE.screen == "HOME" then
      LCD3320.composeHome()
      local _, lArrC = UTIL.zoneHit(gx, gy + 14 * px, 22 * px, 22 * px)
      local _, rArrC = UTIL.zoneHit(gx + 62 * px, gy + 14 * px, 22 * px, 22 * px)
      local _, midC  = UTIL.zoneHit(gx + 24 * px, gy + 14 * px, 36 * px, 22 * px)
      if lArrC then SKELETON.dispatch("DPAD_LEFT")
      elseif rArrC then SKELETON.dispatch("DPAD_RIGHT")
      elseif midC then SKELETON.dispatch("SOFTKEY_L") end
    else
      LCD3320.composeSubmenu()
    end

    LCD3320.render(gx, gy, px, ink)

    local _, lClk = UTIL.zoneHit(lcdX, lcdY + lcdH - UTIL.sc(20), UTIL.sc(52), UTIL.sc(20))
    if lClk then
      if deepSleep then STATE.nokiaIdleTimer = 0; UTIL.playChirp()
      elseif STATE.screen == "IDLE" then SKELETON.dispatch("HOME")
      else SKELETON.dispatch("SOFTKEY_L") end
    end
    local _, rClk = UTIL.zoneHit(lcdX + lcdW - UTIL.sc(52), lcdY + lcdH - UTIL.sc(20), UTIL.sc(52), UTIL.sc(20))
    if rClk and not deepSleep then
      if STATE.screen == "IDLE" then STATE.screen = "PHONE"; STATE.subIdx = 1; UTIL.playChirp()
      else SKELETON.dispatch("SOFTKEY_R") end
    end
  end,

  drawKeypad = function(x0, y0, w, keyY, keyH, pal, navOnly)
    local midX = x0 + w * 0.5
    local silvBtn  = rgbm(0.85, 0.88, 0.93, 1.00)
    local silvHov  = rgbm(0.96, 0.98, 1.00, 1.00)
    local silvRim  = rgbm(0.24, 0.29, 0.36, 1.00)
    local darkInk  = rgbm(0.08, 0.11, 0.16, 1.00)
    local cyanMark = rgbm(0.10, 0.68, 0.82, 1.00)

    local function drawPebbleKey(pts, cx, cy, wHit, hHit, lbl, lblCol, basePx)
      local hov, clk = UTIL.zoneHit(cx - wHit * 0.5, cy - hHit * 0.5, wHit, hHit)
      ui.pathClear()
      for _, pt in ipairs(pts) do ui.pathLineTo(vec2(pt.x, pt.y + 1.4)) end
      ui.pathFillConvex(silvRim)
      ui.pathClear()
      for _, pt in ipairs(pts) do ui.pathLineTo(pt) end
      ui.pathFillConvex(hov and silvHov or silvBtn)
      if lbl and lbl ~= "" then
        local m = UTIL.measure(lbl, basePx or 10)
        UTIL.drawTxt(vec2(cx - m.x * 0.5, cy - m.y * 0.5), lbl, lblCol or darkInk, basePx or 10)
      end
      return clk
    end

    -- 1A. UPPER NAV ROW (Scaled down ~7% & shifted up to leave a distinct dark-navy moat above the silver U-bridge)
    local u1Y = keyY
    local lSoftPts = {
      vec2(x0 + UTIL.sc(33), u1Y + UTIL.sc(1)),
      vec2(x0 + UTIL.sc(66), u1Y + UTIL.sc(4)),
      vec2(midX - UTIL.sc(20), u1Y + UTIL.sc(8)),
      vec2(midX - UTIL.sc(22), u1Y + UTIL.sc(19)),
      vec2(x0 + UTIL.sc(54), u1Y + UTIL.sc(20)),
      vec2(x0 + UTIL.sc(35), u1Y + UTIL.sc(12))
    }
    local lsCx, lsCy = x0 + UTIL.sc(60), u1Y + UTIL.sc(11.5)
    if drawPebbleKey(lSoftPts, lsCx, lsCy, UTIL.sc(54), UTIL.sc(19), "", nil, 11) then
      if (STATE.nokiaIdleTimer or 0) > 20.0 then STATE.nokiaIdleTimer = 0; UTIL.playChirp()
      elseif STATE.screen == "IDLE" then SKELETON.dispatch("HOME")
      else SKELETON.dispatch("SOFTKEY_L") end
    end
    ui.drawLine(vec2(lsCx - UTIL.sc(6.5), lsCy), vec2(lsCx + UTIL.sc(6.5), lsCy), cyanMark, 2.0)

    -- Rounded Dome / Shield Up Button with distinct navy moat around all sides
    local upPts = {
      vec2(midX - UTIL.sc(14), u1Y + UTIL.sc(9)),
      vec2(midX - UTIL.sc(7), u1Y + UTIL.sc(4.5)),
      vec2(midX, u1Y + UTIL.sc(3)),
      vec2(midX + UTIL.sc(7), u1Y + UTIL.sc(4.5)),
      vec2(midX + UTIL.sc(14), u1Y + UTIL.sc(9)),
      vec2(midX + UTIL.sc(16), u1Y + UTIL.sc(19.5)),
      vec2(midX - UTIL.sc(16), u1Y + UTIL.sc(19.5))
    }
    local upCx, upCy = midX, u1Y + UTIL.sc(12.5)
    if drawPebbleKey(upPts, upCx, upCy, UTIL.sc(32), UTIL.sc(17), "", nil, 11) then
      if STATE.screen == "HOME" then SKELETON.dispatch("DPAD_LEFT") else SKELETON.dispatch("DPAD_UP") end
    end
    ui.drawLine(vec2(upCx - UTIL.sc(6.5), upCy + UTIL.sc(2)), vec2(upCx, upCy - UTIL.sc(2.5)), darkInk, 2.0)
    ui.drawLine(vec2(upCx, upCy - UTIL.sc(2.5)), vec2(upCx + UTIL.sc(6.5), upCy + UTIL.sc(2)), darkInk, 2.0)

    local rSoftPts = {
      vec2(midX + UTIL.sc(20), u1Y + UTIL.sc(8)),
      vec2(x0 + w - UTIL.sc(66), u1Y + UTIL.sc(4)),
      vec2(x0 + w - UTIL.sc(33), u1Y + UTIL.sc(1)),
      vec2(x0 + w - UTIL.sc(35), u1Y + UTIL.sc(12)),
      vec2(x0 + w - UTIL.sc(54), u1Y + UTIL.sc(20)),
      vec2(midX + UTIL.sc(22), u1Y + UTIL.sc(19))
    }
    local rsCx, rsCy = x0 + w - UTIL.sc(60), u1Y + UTIL.sc(11.5)
    if drawPebbleKey(rSoftPts, rsCx, rsCy, UTIL.sc(54), UTIL.sc(19), "", nil, 11) then
      if (STATE.nokiaIdleTimer or 0) > 20.0 then STATE.nokiaIdleTimer = 0; UTIL.playChirp()
      elseif STATE.screen == "IDLE" then
        STATE.screen = "PHONE"; STATE.subIdx = 1; UTIL.playChirp()
      else
        SKELETON.dispatch("SOFTKEY_R")
      end
    end
    ui.drawLine(vec2(rsCx - UTIL.sc(6.5), rsCy), vec2(rsCx + UTIL.sc(6.5), rsCy), cyanMark, 2.0)

    -- 1B. LOWER NAV ROW (Embedded cleanly inside the silver horseshoe bridge below the navy moat)
    local u2Y = u1Y + UTIL.sc(28.5)
    local callPts = {
      vec2(x0 + UTIL.sc(32), u2Y),
      vec2(midX - UTIL.sc(21), u2Y + UTIL.sc(5)),
      vec2(midX - UTIL.sc(20), u2Y + UTIL.sc(17)),
      vec2(x0 + UTIL.sc(74), u2Y + UTIL.sc(27)),
      vec2(x0 + UTIL.sc(46), u2Y + UTIL.sc(20)),
      vec2(x0 + UTIL.sc(34), u2Y + UTIL.sc(10))
    }
    local cCx, cCy = x0 + UTIL.sc(60), u2Y + UTIL.sc(14)
    if drawPebbleKey(callPts, cCx, cCy, UTIL.sc(58), UTIL.sc(25), "", nil, 10) then
      SKELETON.dispatch("CALL")
    end
    local grn = rgbm(0.10, 0.68, 0.24, 1.00)
    ui.drawLine(vec2(cCx - UTIL.sc(7), cCy - UTIL.sc(2)), vec2(cCx, cCy + UTIL.sc(2)), grn, 2.1)
    ui.drawLine(vec2(cCx, cCy + UTIL.sc(2)), vec2(cCx + UTIL.sc(7), cCy + UTIL.sc(3)), grn, 2.1)

    local dnPts = {
      vec2(midX - UTIL.sc(18), u2Y + UTIL.sc(3)),
      vec2(midX + UTIL.sc(18), u2Y + UTIL.sc(3)),
      vec2(midX + UTIL.sc(16), u2Y + UTIL.sc(14)),
      vec2(midX + UTIL.sc(8), u2Y + UTIL.sc(19)),
      vec2(midX, u2Y + UTIL.sc(21)),
      vec2(midX - UTIL.sc(8), u2Y + UTIL.sc(19)),
      vec2(midX - UTIL.sc(16), u2Y + UTIL.sc(14))
    }
    local dnCx, dnCy = midX, u2Y + UTIL.sc(11)
    if drawPebbleKey(dnPts, dnCx, dnCy, UTIL.sc(36), UTIL.sc(19), "", nil, 11) then
      if STATE.screen == "HOME" then SKELETON.dispatch("DPAD_RIGHT") else SKELETON.dispatch("DPAD_DOWN") end
    end
    ui.drawLine(vec2(dnCx - UTIL.sc(7), dnCy - UTIL.sc(2)), vec2(dnCx, dnCy + UTIL.sc(3)), darkInk, 2.1)
    ui.drawLine(vec2(dnCx, dnCy + UTIL.sc(3)), vec2(dnCx + UTIL.sc(7), dnCy - UTIL.sc(2)), darkInk, 2.1)

    local endPts = {
      vec2(midX + UTIL.sc(21), u2Y + UTIL.sc(5)),
      vec2(x0 + w - UTIL.sc(32), u2Y),
      vec2(x0 + w - UTIL.sc(34), u2Y + UTIL.sc(10)),
      vec2(x0 + w - UTIL.sc(46), u2Y + UTIL.sc(20)),
      vec2(x0 + w - UTIL.sc(74), u2Y + UTIL.sc(27)),
      vec2(midX + UTIL.sc(20), u2Y + UTIL.sc(17))
    }
    local eCx, eCy = x0 + w - UTIL.sc(60), u2Y + UTIL.sc(14)
    if drawPebbleKey(endPts, eCx, eCy, UTIL.sc(58), UTIL.sc(25), "", nil, 10) then
      if STATE.callState == "IDLE" and STATE.screen == "HOME" then
        STATE.screen = "IDLE"; UTIL.playChirp()
      else
        SKELETON.dispatch("END")
      end
    end
    local red = rgbm(0.84, 0.16, 0.16, 1.00)
    ui.drawLine(vec2(eCx - UTIL.sc(7), eCy + UTIL.sc(3)), vec2(eCx, eCy + UTIL.sc(1)), red, 2.1)
    ui.drawLine(vec2(eCx, eCy + UTIL.sc(1)), vec2(eCx + UTIL.sc(7), eCy - UTIL.sc(2)), red, 2.1)

    if navOnly then return end

    -- 2. FULL-BLEED SMILE-ARCHED JELLYBEAN KEYPAD
    local gridY = keyY + UTIL.sc(80)
    local rowStep = UTIL.sc(31.5)
    local kW = UTIL.sc(50)
    local kH = UTIL.sc(22.5)
    local colOffsets = { -UTIL.sc(62), 0, UTIL.sc(62) }
    local colYShift  = { -UTIL.sc(2.0), UTIL.sc(9.5), -UTIL.sc(2.0) }
    local colTilts   = { 0.25, 0.0, -0.25 }

    local keys = {
      { "1 oo", "2 abc", "3 def" },
      { "4 ghi", "5 jkl", "6 mno" },
      { "7 pqrs", "8 tuv", "9 wxyz" },
      { "* +", "0 _", "# ^" }
    }
    for r = 1, 4 do
      for c = 1, 3 do
        local cx = midX + colOffsets[c]
        local cy = gridY + (r - 1) * rowStep + colYShift[c]
        local tilt = colTilts[c]
        local rx, ry = kW * 0.5, kH * 0.5
        local pts = {}
        local seg = 16
        for s = 0, seg - 1 do
          local a = (s / seg) * math.pi * 2
          local lx = math.cos(a) * rx
          local ly = math.sin(a) * ry
          local wx = cx + lx * math.cos(tilt) - ly * math.sin(tilt)
          local wy = cy + lx * math.sin(tilt) + ly * math.cos(tilt)
          table.insert(pts, vec2(wx, wy))
        end
        if drawPebbleKey(pts, cx, cy, kW, kH, keys[r][c], darkInk, 10) then
          local ch = string.sub(keys[r][c], 1, 1)
          if UTIL.handleKeypadChar(ch) then UTIL.playChirp()
          elseif r == 1 and c == 2 then SKELETON.dispatch("DPAD_UP")
          elseif r == 3 and c == 2 then SKELETON.dispatch("DPAD_DOWN")
          elseif r == 2 and c == 1 then SKELETON.dispatch("DPAD_LEFT")
          elseif r == 2 and c == 3 then SKELETON.dispatch("DPAD_RIGHT")
          elseif r == 2 and c == 2 then SKELETON.dispatch("DPAD_OK")
          else UTIL.playChirp() end
        end
      end
    end
  end
}


K800_SPRITES = {
  k800_desktop_highlight = {
    w = 48, h = 36,
    pal = {
    rgbm(0.8745, 0.8431, 0.9333, 1.00), -- 1
    rgbm(0.8706, 0.8392, 0.9294, 1.00), -- 2
    rgbm(0.8667, 0.8353, 0.9294, 1.00), -- 3
    rgbm(0.8627, 0.8275, 0.9255, 1.00), -- 4
    rgbm(0.8588, 0.8235, 0.9255, 1.00), -- 5
    rgbm(0.8549, 0.8157, 0.9216, 1.00), -- 6
    rgbm(0.8471, 0.8118, 0.9176, 1.00), -- 7
    rgbm(0.8314, 0.7922, 0.8980, 1.00), -- 8
    rgbm(0.8039, 0.7647, 0.8706, 1.00), -- 9
    rgbm(0.7765, 0.7373, 0.8392, 1.00), -- A
    rgbm(0.7490, 0.7137, 0.8118, 1.00), -- B
    rgbm(0.7255, 0.6902, 0.7843, 1.00), -- C
    rgbm(0.6980, 0.6627, 0.7569, 1.00), -- D
    rgbm(0.6706, 0.6392, 0.7255, 1.00), -- E
    rgbm(0.5882, 0.3569, 0.6588, 1.00), -- F
    },
    rle = { [[
1:0|9:F|23:1|1:2|3:3|1:9|9:F|1:0
3:F|7:D|21:1|2:2|4:3|1:7|7:E|3:F
1:F|1:E|28:1|2:2|4:3|3:4|3:5|2:6|2:7|1:E|1:F
1:F|1:B|18:1|10:2|5:3|2:4|3:5|3:6|3:7|1:C|1:F
1:F|1:B|16:1|10:2|6:3|2:4|3:5|3:6|3:7|1:8|1:D|1:F
1:F|1:B|14:1|2:2|14:3|3:4|3:5|3:6|3:7|2:8|1:D|1:F
1:F|1:B|12:1|3:2|14:3|3:4|2:5|4:6|3:7|3:8|1:D|1:F
1:F|1:B|11:1|2:2|15:3|2:4|3:5|4:6|3:7|3:8|1:9|1:D|1:F
1:F|1:B|9:1|3:2|7:3|10:4|3:5|4:6|3:7|3:8|2:9|1:D|1:F
1:D|1:7|7:1|3:2|6:3|12:4|3:5|3:6|4:7|3:8|2:9|1:A|1:B|1:F
7:1|3:2|7:3|11:4|4:5|3:6|4:7|3:8|3:9|2:A|1:B
5:1|3:2|8:3|3:4|11:5|4:6|4:7|3:8|3:9|2:A|2:B
5:1|3:2|7:3|3:4|12:5|4:6|3:7|4:8|2:9|3:A|2:B
3:1|3:2|7:3|4:4|11:5|5:6|3:7|4:8|2:9|3:A|3:B
2:1|3:2|7:3|3:4|4:5|12:6|4:7|4:8|3:9|2:A|3:B|1:C
1:1|2:2|8:3|3:4|3:5|13:6|4:7|3:8|4:9|3:A|2:B|2:C
2:2|6:3|4:4|4:5|12:6|5:7|3:8|3:9|3:A|3:B|3:C
6:3|3:4|4:5|4:6|13:7|4:8|3:9|4:A|3:B|3:C|1:D
4:3|3:4|4:5|4:6|5:7|11:8|4:9|4:A|3:B|3:C|3:D
2:3|3:4|3:5|4:6|5:7|11:8|4:9|4:A|4:B|4:C|3:D|1:E
1:3|2:4|3:5|5:6|4:7|3:8|13:9|4:A|4:B|4:C|3:D|2:E
2:4|3:5|4:6|5:7|3:8|12:9|4:A|4:B|5:C|4:D|2:E
2:4|2:5|4:6|4:7|4:8|4:9|12:A|4:B|4:C|5:D|3:E
1:4|2:5|4:6|4:7|3:8|4:9|12:A|4:B|5:C|5:D|4:E
3:5|3:6|4:7|4:8|3:9|13:A|4:B|5:C|5:D|4:E
2:5|3:6|4:7|3:8|4:9|5:A|11:B|5:C|6:D|5:E
1:5|3:6|4:7|3:8|3:9|4:A|13:B|4:C|7:D|6:E
1:F|1:C|1:6|3:7|3:8|4:9|4:A|11:B|6:C|6:D|6:E|2:F
1:F|1:C|3:7|3:8|4:9|3:A|4:B|13:C|6:D|8:E|2:F
1:F|1:C|2:7|3:8|3:9|4:A|3:B|13:C|6:D|10:E|2:F
1:F|1:C|1:7|3:8|3:9|3:A|3:B|5:C|13:D|13:E|2:F
1:F|1:C|3:8|2:9|4:A|3:B|4:C|13:D|15:E|2:F
1:F|1:C|2:8|2:9|3:A|3:B|4:C|12:D|18:E|2:F
2:F|1:8|2:9|3:A|3:B|3:C|4:D|28:E|2:F
3:F|3:E|4:F|3:C|3:D|22:E|10:F
1:0|9:F|1:C|4:D|23:E|9:F|1:0
]] }
  },
  k800_list_highlight = {
    w = 114, h = 14,
    pal = {
    rgbm(0.5608, 0.5098, 0.5765, 1.00), -- 1
    rgbm(0.3961, 0.3647, 0.4039, 1.00), -- 2
    rgbm(0.3647, 0.3412, 0.3686, 1.00), -- 3
    rgbm(0.3176, 0.3020, 0.3216, 1.00), -- 4
    rgbm(0.2784, 0.2667, 0.2824, 1.00), -- 5
    rgbm(0.2549, 0.2471, 0.2549, 1.00), -- 6
    rgbm(0.2235, 0.2196, 0.2235, 1.00), -- 7
    rgbm(0.2039, 0.2039, 0.2039, 1.00), -- 8
    },
    rle = { [[
114:1
114:2
114:3
114:4
114:5
114:6
114:7
114:8
114:8
114:8
114:8
114:8
114:8
114:8
]] }
  },
  k800_title_bar = {
    w = 120, h = 14,
    pal = {
    rgbm(0.2157, 0.1961, 0.2196, 1.00), -- 1
    rgbm(0.2000, 0.1882, 0.2039, 1.00), -- 2
    rgbm(0.1922, 0.1804, 0.1922, 1.00), -- 3
    rgbm(0.1804, 0.1765, 0.1843, 1.00), -- 4
    rgbm(0.1725, 0.1686, 0.1725, 1.00), -- 5
    rgbm(0.1647, 0.1647, 0.1647, 1.00), -- 6
    },
    rle = { [[
120:6
120:6
120:6
120:6
120:6
120:6
120:6
120:6
120:6
120:5
120:4
120:3
120:2
120:1
]] }
  },
  k800_status_bar = {
    w = 120, h = 11,
    pal = {
    rgbm(0.1569, 0.1569, 0.1569, 1.00), -- 1
    rgbm(0.1255, 0.1255, 0.1255, 1.00), -- 2
    rgbm(0.1098, 0.1098, 0.1098, 1.00), -- 3
    rgbm(0.1020, 0.1020, 0.1020, 1.00), -- 4
    rgbm(0.0902, 0.0902, 0.0902, 1.00), -- 5
    rgbm(0.0745, 0.0745, 0.0745, 1.00), -- 6
    rgbm(0.0627, 0.0627, 0.0627, 1.00), -- 7
    rgbm(0.0471, 0.0471, 0.0471, 1.00), -- 8
    rgbm(0.0314, 0.0314, 0.0314, 1.00), -- 9
    rgbm(0.0235, 0.0235, 0.0235, 1.00), -- A
    rgbm(0.0196, 0.0196, 0.0196, 1.00), -- B
    rgbm(0.0118, 0.0118, 0.0118, 1.00), -- C
    rgbm(0.0078, 0.0078, 0.0078, 1.00), -- D
    rgbm(0.0039, 0.0039, 0.0039, 1.00), -- E
    rgbm(0.0000, 0.0000, 0.0000, 1.00), -- F
    },
    rle = { [[
33:3|2:4|1:5|1:6|1:7|1:8|1:9|1:B|1:C|1:D|16:E|1:F|7:E|2:D|2:C|1:B|1:A|1:9|2:8|2:7|2:6|3:5|1:4|2:3|5:2|29:1
30:3|2:4|2:5|1:6|1:7|2:8|1:9|1:B|1:C|1:D|16:E|4:F|7:E|3:D|1:C|1:B|1:A|2:9|3:8|2:7|3:6|2:5|2:4|2:3|5:2|24:1
26:3|4:4|2:5|2:6|1:7|1:8|1:9|1:B|1:C|2:D|15:E|7:F|8:E|2:D|2:C|1:B|1:A|3:9|5:8|2:7|3:6|2:5|1:4|1:3|8:2|1:1|1:2|3:1|2:2|5:1|1:2|2:1|1:2|2:1
21:3|5:4|3:5|2:6|1:7|2:8|1:9|1:B|2:C|1:D|16:E|10:F|8:E|2:D|1:C|3:B|1:A|4:9|5:8|3:7|2:6|2:5|2:4|3:3|19:2
5:3|14:4|4:5|4:6|2:7|2:8|2:9|2:B|1:C|2:D|15:E|15:F|7:E|2:D|2:C|3:B|2:A|5:9|5:8|2:7|3:6|5:5|13:4|1:5|1:4|1:5
9:4|8:5|4:6|3:7|4:8|2:9|1:A|2:B|1:C|3:D|14:E|19:F|8:E|2:D|2:C|6:B|3:A|3:9|5:8|3:7|16:6|2:7
4:4|4:5|6:6|2:7|5:8|3:9|1:A|4:B|1:C|6:D|11:E|28:F|9:E|5:D|3:C|4:B|1:A|5:9|14:8|4:9
4:5|5:6|3:7|5:8|3:9|2:A|2:B|3:C|8:D|9:E|36:F|10:E|4:D|2:C|4:B|1:A|14:9|2:A|3:B
1:5|4:6|3:7|6:8|3:9|1:A|3:B|3:C|10:D|6:E|48:F|6:E|3:D|3:C|6:B|2:A|8:B|4:C
2:6|3:7|6:8|3:9|1:A|3:B|3:C|13:D|1:E|58:F|4:E|4:D|3:C|7:B|4:C|4:D|1:E
2:7|6:8|4:9|1:A|3:B|3:C|9:D|2:E|90:F
]] }
  },
  k800_softkey_bar = {
    w = 120, h = 12,
    pal = {
    rgbm(0.0510, 0.0510, 0.0510, 1.00), -- 1
    rgbm(0.0471, 0.0471, 0.0471, 1.00), -- 2
    rgbm(0.0392, 0.0392, 0.0392, 1.00), -- 3
    rgbm(0.0353, 0.0353, 0.0353, 1.00), -- 4
    rgbm(0.0314, 0.0314, 0.0314, 1.00), -- 5
    rgbm(0.0275, 0.0275, 0.0275, 1.00), -- 6
    rgbm(0.0235, 0.0235, 0.0235, 1.00), -- 7
    rgbm(0.0196, 0.0196, 0.0196, 1.00), -- 8
    rgbm(0.0118, 0.0118, 0.0118, 1.00), -- 9
    rgbm(0.0078, 0.0078, 0.0078, 1.00), -- A
    rgbm(0.0039, 0.0039, 0.0039, 1.00), -- B
    rgbm(0.0000, 0.0000, 0.0000, 1.00), -- C
    },
    rle = { [[
120:C
120:C
120:C
120:C
108:C|9:B|3:A
8:C|20:B|78:C|9:B|5:A
10:B|15:A|8:B|69:C|8:B|5:A|5:9
3:B|9:A|11:9|6:A|8:B|61:C|8:B|5:A|7:9|2:8
3:9|7:8|13:7|5:8|3:9|5:A|10:B|48:C|5:B|5:A|6:9|10:8
3:7|7:6|13:5|4:6|3:7|2:8|3:9|8:A|6:B|43:C|4:B|3:A|5:9|12:8|4:7
8:3|1:2|2:3|1:2|4:3|1:2|1:3|1:2|2:3|1:2|5:3|3:4|2:5|1:6|3:7|4:8|4:9|4:A|4:B|37:C|3:B|2:A|2:9|5:8|19:7
27:1|3:2|3:3|1:4|2:5|3:6|2:7|3:8|3:9|3:A|4:B|33:C|3:B|1:A|2:9|4:8|23:7
]] }
  },
  k800_tab_selected = {
    w = 38, h = 12,
    pal = {
    rgbm(0.9059, 0.9020, 0.9059, 1.00), -- 1
    rgbm(0.8039, 0.8000, 0.8039, 1.00), -- 2
    rgbm(0.7490, 0.7294, 0.7569, 1.00), -- 3
    rgbm(0.7059, 0.6824, 0.7137, 1.00), -- 4
    rgbm(0.5333, 0.4784, 0.5490, 1.00), -- 5
    rgbm(0.4118, 0.4000, 0.4118, 1.00), -- 6
    rgbm(0.3804, 0.3020, 0.4039, 1.00), -- 7
    rgbm(0.2863, 0.2784, 0.2863, 1.00), -- 8
    rgbm(0.2471, 0.2471, 0.2471, 1.00), -- 9
    rgbm(0.2471, 0.2392, 0.2471, 1.00), -- A
    rgbm(0.2471, 0.2157, 0.2471, 1.00), -- B
    rgbm(0.2784, 0.1882, 0.3098, 1.00), -- C
    rgbm(0.2471, 0.1843, 0.2588, 1.00), -- D
    rgbm(0.2471, 0.1843, 0.2471, 1.00), -- E
    },
    rle = { [[
1:0|1:1|34:2|2:1
1:1|36:4|1:1
1:1|36:5|1:2
1:1|36:7|1:2
1:1|36:C|1:4
1:3|36:D|1:5
1:6|36:E|1:7
1:8|36:B|1:8
1:8|36:A|1:8
1:0|36:9|1:0
1:0|36:9|1:0
1:0|36:9|1:0
]] }
  },
  k800_tab_unselected = {
    w = 38, h = 12,
    pal = {
    rgbm(1.0000, 1.0000, 1.0000, 1.00), -- 1
    rgbm(0.9725, 0.9725, 0.9725, 1.00), -- 2
    rgbm(0.8863, 0.8863, 0.8863, 1.00), -- 3
    rgbm(0.7333, 0.7294, 0.7333, 1.00), -- 4
    rgbm(0.5804, 0.5843, 0.5843, 1.00), -- 5
    rgbm(0.3647, 0.3451, 0.3686, 1.00), -- 6
    rgbm(0.3176, 0.2902, 0.3255, 1.00), -- 7
    rgbm(0.3137, 0.2863, 0.3216, 1.00), -- 8
    rgbm(0.2863, 0.2627, 0.2902, 1.00), -- 9
    rgbm(0.2588, 0.2392, 0.2627, 1.00), -- A
    rgbm(0.2235, 0.2078, 0.2235, 1.00), -- B
    rgbm(0.2078, 0.1961, 0.2118, 1.00), -- C
    rgbm(0.1961, 0.1843, 0.1961, 1.00), -- D
    rgbm(0.1882, 0.1765, 0.1882, 1.00), -- E
    },
    rle = { [[
38:0
36:7|2:6
1:5|36:7|1:5
1:4|36:7|1:4
1:4|36:8|1:4
1:3|36:9|1:3
1:3|36:A|1:3
1:2|36:B|1:2
1:1|36:C|1:1
1:1|36:D|1:1
1:1|36:E|1:1
38:0
]] }
  },
  k800_popup_bg = {
    w = 104, h = 88,
    pal = {
    rgbm(0.4275, 0.4039, 0.4431, 1.00), -- 1
    rgbm(0.3529, 0.3333, 0.3686, 1.00), -- 2
    rgbm(0.3176, 0.2941, 0.3333, 1.00), -- 3
    },
    rle = { [[
3:0|98:1|3:0
2:0|100:2|2:0
1:0|102:3|1:0
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
104:3
1:0|102:3|1:0
2:0|100:3|2:0
3:0|98:3|3:0
]] }
  },
  k800_popup_title = {
    w = 104, h = 14,
    pal = {
    rgbm(0.3922, 0.3765, 0.3922, 1.00), -- 1
    rgbm(0.3098, 0.2941, 0.3098, 1.00), -- 2
    rgbm(0.2588, 0.2392, 0.2588, 1.00), -- 3
    rgbm(0.1882, 0.1647, 0.1882, 1.00), -- 4
    rgbm(0.1333, 0.1098, 0.1373, 1.00), -- 5
    rgbm(0.1176, 0.0941, 0.1216, 1.00), -- 6
    },
    rle = { [[
3:0|98:1|3:0
1:0|102:2|1:0
104:3
104:4
104:5
104:6
104:6
104:6
104:6
104:6
104:6
104:6
104:6
104:6
]] }
  },
  k800_popup_highlight = {
    w = 98, h = 13,
    pal = {
    rgbm(0.3294, 0.3176, 0.3412, 1.00), -- 1
    rgbm(0.3255, 0.3176, 0.3412, 1.00), -- 2
    rgbm(0.3255, 0.3137, 0.3373, 1.00), -- 3
    rgbm(0.1882, 0.1882, 0.1961, 1.00), -- 4
    rgbm(0.1882, 0.1843, 0.1961, 1.00), -- 5
    rgbm(0.1843, 0.1843, 0.1922, 1.00), -- 6
    rgbm(0.1804, 0.1804, 0.1882, 1.00), -- 7
    rgbm(0.1686, 0.1686, 0.1765, 1.00), -- 8
    rgbm(0.1647, 0.1686, 0.1765, 1.00), -- 9
    rgbm(0.1647, 0.1686, 0.1725, 1.00), -- A
    rgbm(0.1686, 0.1647, 0.1725, 1.00), -- B
    rgbm(0.1647, 0.1647, 0.1725, 1.00), -- C
    rgbm(0.1647, 0.1647, 0.1686, 1.00), -- D
    rgbm(0.1608, 0.1647, 0.1725, 1.00), -- E
    rgbm(0.1608, 0.1647, 0.1686, 1.00), -- F
    },
    rle = { [[
25:3|3:2|6:1|5:2|2:1|37:2|6:1|6:2|1:3|1:2|3:1|3:3
28:7|52:6|2:5|9:6|1:4|1:5|5:6
13:F|8:E|1:F|5:E|4:C|2:A|10:C|28:A|7:C|2:A|2:8|1:A|4:C|2:E|1:A|1:8|2:C|5:E
12:F|2:E|14:F|4:C|3:A|5:C|2:A|14:F|14:A|6:F|3:D|1:A|1:8|1:A|1:C|1:D|4:C|1:8|1:9|2:C|6:E
11:F|8:E|2:C|3:E|1:C|1:E|5:C|2:A|1:C|2:A|1:C|42:A|3:8|2:A|2:C|1:9|1:8|1:A|1:C|8:E
10:F|4:E|14:F|7:C|7:A|2:F|12:D|14:A|3:F|5:D|1:A|2:8|1:A|1:C|1:D|1:A|2:8|4:C|7:E
10:F|9:E|14:C|46:A|3:8|2:A|1:8|1:A|3:C|3:E|1:C|5:E
9:F|12:E|10:C|47:A|3:8|2:9|1:8|1:A|4:C|2:E|3:C|4:E
8:F|6:E|14:F|2:C|12:A|4:D|3:C|7:D|14:A|7:D|1:C|3:8|1:C|1:8|11:C|4:E
8:F|15:E|5:C|50:A|4:8|4:A|7:C|5:E
7:F|7:E|14:F|14:A|5:C|9:D|14:A|3:D|4:C|1:8|1:B|1:8|1:B|2:C|1:D|3:A|5:C|6:E
6:F|15:E|5:C|49:A|6:8|8:A|4:C|5:E
6:F|8:E|14:F|14:A|7:C|7:D|14:A|1:D|4:C|1:A|3:8|1:B|2:C|2:D|5:A|5:C|4:E
]] }
  },
  wallpaper_k800_nightshot_anim_1 = {
    w = 120, h = 160,
    pal = {
    rgbm(0.6510, 0.3216, 0.4392, 1.00), -- 1
    rgbm(0.2863, 0.0706, 0.1765, 1.00), -- 2
    rgbm(0.1255, 0.0314, 0.0745, 1.00), -- 3
    rgbm(0.0627, 0.0314, 0.0353, 1.00), -- 4
    rgbm(0.2431, 0.0078, 0.2627, 1.00), -- 5
    rgbm(0.4431, 0.0000, 0.4824, 1.00), -- 6
    rgbm(0.3059, 0.0000, 0.3333, 1.00), -- 7
    rgbm(0.0706, 0.0000, 0.0784, 1.00), -- 8
    rgbm(0.0314, 0.0000, 0.1333, 1.00), -- 9
    rgbm(0.0314, 0.0000, 0.0314, 1.00), -- A
    rgbm(0.0314, 0.0000, 0.0000, 1.00), -- B
    rgbm(0.0078, 0.0000, 0.0078, 1.00), -- C
    rgbm(0.0039, 0.0000, 0.0078, 1.00), -- D
    rgbm(0.0000, 0.0000, 0.0039, 1.00), -- E
    rgbm(0.0000, 0.0000, 0.0000, 1.00), -- F
    },
    rle = { [[
19:A|15:C|2:A|15:C|2:D|2:C|51:F|1:A|13:F
22:A|13:C|2:A|13:C|3:D|2:C|51:F|1:8|13:F
23:A|2:C|1:A|9:C|2:A|14:C|1:D|3:C|51:F|2:A|12:F
23:A|1:C|3:A|9:C|2:A|14:C|2:D|2:C|51:F|1:8|12:F
29:A|1:C|1:A|21:C|1:D|3:C|51:F|1:8|12:F
19:A|1:C|3:A|1:C|2:A|31:C|50:F|2:A|11:F
22:A|31:C|2:D|2:C|51:F|1:3|11:F
22:A|31:C|1:D|3:C|51:F|1:9|11:F
15:A|1:C|3:A|1:C|1:A|1:C|1:A|35:C|50:F|1:8|1:A|10:F
19:A|1:C|1:A|2:C|1:A|34:C|50:F|1:C|1:3|10:F
17:A|1:C|1:A|1:C|5:A|33:C|51:F|1:3|10:F
1:A|1:C|1:A|1:C|22:A|32:C|51:F|1:3|1:A|3:F|1:C|5:F
2:A|1:C|1:A|2:C|21:A|32:C|50:F|1:8|1:5|3:F|1:C|5:F
1:C|2:A|2:C|1:A|1:C|22:A|2:C|2:A|26:C|51:F|1:5|3:F|1:C|5:F
1:C|1:A|1:C|4:A|1:C|25:A|1:C|2:A|23:C|51:F|1:5|3:F|1:C|5:F
1:A|3:C|1:A|1:C|32:A|15:C|1:D|6:C|50:F|1:9|1:8|2:F|1:C|5:F
2:A|1:C|35:A|2:C|1:A|12:C|1:D|5:C|51:F|1:8|1:5|2:F|1:C|5:F
2:A|1:C|38:A|12:C|2:D|4:C|51:F|1:C|1:7|2:F|1:C|5:F
2:C|41:A|1:C|1:A|8:C|2:D|4:C|52:F|1:7|2:F|1:C|5:F
11:A|1:C|32:A|1:C|2:A|12:C|52:F|1:3|1:8|1:F|1:C|5:F
47:A|2:C|1:A|9:C|52:F|1:8|1:5|1:F|1:C|5:F
47:A|11:C|53:F|1:A|1:7|1:F|1:C|5:F
47:A|11:C|53:F|1:C|1:6|1:F|2:C|4:F
45:A|14:C|53:F|1:7|3:C|4:F
44:A|15:C|1:E|52:F|1:5|1:3|2:C|4:F
1:C|46:A|12:C|2:E|51:F|1:8|1:7|1:B|1:C|4:F
1:C|46:A|5:C|1:D|7:C|1:E|51:F|1:A|1:6|1:B|1:C|4:F
1:C|44:A|7:C|1:D|6:C|1:F|1:C|51:F|1:A|1:6|1:A|1:C|4:F
48:A|10:C|1:F|2:E|1:C|50:F|1:C|1:6|1:A|1:C|4:F
47:A|10:C|3:F|1:E|52:F|1:6|1:8|1:C|4:F
46:A|13:C|54:F|1:7|1:2|1:C|4:F
45:A|13:C|55:F|1:5|1:7|1:C|4:F
46:A|10:C|1:E|56:F|1:9|1:6|1:C|4:F
44:A|1:C|1:A|10:C|1:E|56:F|1:A|1:6|1:B|1:F|1:C|2:F
28:A|1:C|15:A|1:C|2:A|10:C|56:F|1:C|1:6|1:A|2:C|2:F
28:A|2:C|14:A|13:C|55:F|1:C|1:A|1:6|1:8|1:C|3:F
28:A|3:C|14:A|5:C|1:D|4:C|2:E|54:F|2:C|1:A|1:6|1:8|3:C|1:F
28:A|4:C|12:A|2:C|1:A|8:C|1:E|55:F|2:C|1:B|1:6|1:8|3:C|1:F
28:A|6:C|10:A|1:C|1:A|8:C|58:F|1:C|1:B|1:6|1:3|2:C|2:F
26:A|1:C|2:A|6:C|6:A|3:C|1:A|7:C|58:F|3:C|1:B|1:6|1:5|3:C|1:F
27:A|1:C|1:A|7:C|5:A|12:C|57:F|4:C|1:6|1:5|4:C
28:A|1:C|1:A|7:C|1:A|11:C|1:D|2:C|2:F|1:C|56:F|2:C|1:B|1:6|1:7|3:C|1:F
28:A|1:C|1:A|23:C|58:F|2:C|1:B|1:6|1:7|3:C|1:F
28:A|19:C|1:D|5:C|58:F|2:C|1:B|2:6|2:C|1:D|1:F
29:A|18:C|1:D|4:C|59:F|2:C|1:B|2:6|2:C|1:D|1:C
28:A|18:C|2:D|2:C|1:E|1:C|1:F|3:E|55:F|2:C|1:B|2:6|4:C
25:A|1:C|1:A|19:C|2:D|2:C|1:E|60:F|2:C|1:B|2:6|4:C
23:A|23:C|1:D|4:C|60:F|2:C|1:B|2:6|4:C
20:A|2:C|1:A|1:C|2:A|20:C|1:D|4:C|60:F|2:C|1:B|2:6|4:C
4:A|2:C|1:A|2:C|9:A|1:C|1:A|26:C|2:D|4:E|57:F|4:C|1:B|2:6|4:C
46:C|2:D|2:E|59:F|4:C|1:B|2:6|4:C
34:C|1:D|12:C|2:D|1:E|58:F|5:C|1:A|1:6|1:7|4:C
32:C|4:D|13:C|1:E|57:F|6:C|1:A|1:6|1:7|1:B|3:C
23:C|1:D|25:C|1:E|57:F|5:C|1:B|1:A|1:6|1:5|4:C
37:C|2:E|10:C|1:E|58:F|4:C|1:B|1:A|1:6|1:5|4:C
10:C|2:D|1:C|1:D|19:C|1:F|4:C|2:E|9:C|2:E|60:F|1:C|1:B|1:A|1:6|1:9|4:C
13:C|4:D|15:C|4:F|3:C|1:E|9:C|1:E|59:F|3:C|1:B|1:A|1:6|1:8|4:C
12:C|6:D|13:C|6:F|3:C|1:E|7:C|2:E|58:F|4:C|1:B|1:8|1:6|1:8|4:C
13:C|5:D|12:C|8:F|3:C|2:E|5:C|2:E|57:F|5:C|1:B|1:5|1:6|1:8|4:C
13:C|2:D|1:C|1:D|13:C|8:F|4:C|2:E|2:C|4:E|57:F|5:C|1:B|1:7|1:6|1:A|4:C
29:C|10:F|2:C|2:F|1:C|6:E|58:F|3:C|2:B|2:6|1:A|4:C
28:C|11:F|2:C|2:F|1:E|1:C|5:E|58:F|3:C|1:B|1:A|2:6|1:B|4:C
27:C|12:F|2:C|2:F|1:C|1:E|1:C|4:E|56:F|5:C|1:B|1:8|1:6|1:5|1:A|4:C
18:C|2:F|6:C|13:F|2:C|2:F|1:E|1:C|4:E|59:F|3:C|1:B|1:8|1:6|1:9|1:B|4:C
4:C|1:D|12:C|1:E|2:F|6:C|13:F|2:C|2:F|1:E|1:C|1:E|62:F|3:C|1:B|1:3|1:6|1:8|1:B|4:C
15:C|1:E|2:C|6:F|2:C|13:F|1:C|3:F|2:C|61:F|5:C|1:B|1:7|1:6|1:A|1:B|4:C
10:C|1:E|3:C|1:E|2:C|1:E|15:F|1:C|5:F|1:C|3:F|2:C|62:F|3:C|2:B|2:6|1:A|5:C
12:C|3:E|1:C|1:E|1:C|14:F|1:C|6:F|1:C|66:F|4:C|1:B|1:8|1:6|1:7|1:A|1:B|4:C
13:C|1:E|1:C|1:E|2:C|13:F|1:C|6:F|1:C|66:F|5:C|1:B|1:3|1:6|1:3|1:A|4:C|1:D
11:C|1:E|1:C|3:E|2:C|13:F|1:C|6:F|1:C|67:F|4:C|1:B|1:5|1:6|2:A|5:C
14:C|1:E|3:C|1:E|12:F|1:C|1:F|1:C|3:F|1:C|67:F|4:C|2:B|2:6|2:A|3:C|1:D|1:3
14:C|1:E|2:C|2:E|12:F|4:C|2:F|1:C|67:F|4:C|1:B|1:8|2:6|2:A|3:C|1:8|1:7
13:C|7:E|1:C|7:F|7:C|1:F|4:C|65:F|4:C|1:B|1:3|1:6|1:3|2:A|3:C|2:7
9:C|1:D|5:C|4:E|1:F|1:E|7:F|11:C|65:F|5:C|1:B|1:5|1:6|3:A|2:C|1:5|1:6|1:8
6:C|2:D|1:C|1:D|3:C|1:D|2:C|3:E|1:F|2:E|1:C|1:E|2:F|2:E|10:C|66:F|5:C|1:B|2:6|1:A|1:B|1:A|1:C|1:3|1:6|1:3|1:E
4:C|1:D|1:C|2:D|1:C|1:D|1:C|1:D|1:C|2:D|1:C|3:E|1:F|2:E|1:C|3:E|11:C|67:F|4:C|1:B|1:8|1:6|1:5|1:A|2:B|1:8|1:6|1:5|1:C|1:F
4:C|4:D|1:C|1:D|1:C|3:D|1:C|3:E|2:F|1:E|3:C|2:E|6:C|4:E|68:F|4:C|1:B|1:5|1:6|1:8|2:B|1:A|2:7|1:A|2:F
1:A|3:C|1:D|1:C|4:D|1:C|2:D|3:C|2:E|2:F|2:C|2:E|1:F|3:E|75:F|4:C|2:B|2:6|3:A|2:7|1:A|1:C|2:F
1:A|3:C|1:D|1:C|4:D|1:C|1:D|4:C|2:E|1:F|4:C|2:E|1:F|2:E|75:F|4:C|1:B|1:3|1:6|1:5|2:A|1:5|1:6|1:8|1:C|3:F
1:A|3:C|1:D|1:C|4:D|1:C|2:D|6:C|1:E|2:C|3:E|79:F|3:C|1:B|1:5|1:6|1:A|1:B|1:5|1:6|1:3|1:C|1:E|3:F
2:A|4:C|4:D|1:C|2:D|6:C|8:E|75:F|4:C|2:B|1:6|1:7|1:A|1:3|1:6|1:5|3:C|3:F
4:A|2:C|4:D|1:C|3:D|4:C|10:E|73:F|5:C|1:B|1:5|1:6|1:5|1:3|1:6|1:5|3:C|4:F
4:A|3:C|1:D|1:C|1:D|1:C|5:D|4:C|7:E|74:F|5:C|1:B|2:6|1:3|1:6|1:5|4:C|4:F
4:A|4:C|1:D|2:C|4:D|1:C|1:D|3:C|8:E|73:F|4:C|1:B|1:8|1:6|1:7|1:6|1:5|1:A|3:C|1:F|1:E|3:F
5:A|6:C|5:D|6:C|5:E|74:F|4:C|1:B|1:7|2:6|1:5|1:A|4:C|1:E|4:F
6:A|5:C|6:D|6:C|5:E|71:F|5:C|1:B|1:8|2:6|1:5|1:A|1:B|2:C|1:D|1:C|5:F
1:C|6:A|4:C|7:D|6:C|3:E|71:F|6:C|1:B|1:7|1:6|1:5|1:A|2:B|1:C|1:D|3:C|4:F
1:C|6:A|5:C|1:D|1:C|4:D|6:C|2:E|2:F|1:E|69:F|5:C|1:B|1:5|1:6|1:7|1:A|2:B|2:C|1:D|2:C|5:F
8:A|5:C|2:D|1:C|1:D|1:C|1:D|5:C|1:E|3:F|1:C|2:E|67:F|4:C|1:B|1:5|2:6|1:3|2:A|1:B|3:C|1:D|1:C|5:F
1:A|1:C|2:A|1:C|2:A|1:C|1:A|5:C|1:D|2:C|2:D|4:C|1:E|4:F|1:C|68:F|4:C|1:A|1:7|2:6|1:7|1:A|2:B|6:C|5:F
4:C|1:A|2:C|1:A|1:C|1:A|6:C|1:D|8:C|72:F|3:C|1:A|1:7|3:6|1:8|1:B|1:A|1:C|2:D|4:C|5:F
8:C|1:A|17:C|1:F|1:C|69:F|2:C|1:8|1:6|1:7|1:3|1:6|1:5|2:B|1:C|4:D|3:C|5:F
30:C|1:F|1:C|14:F|2:C|1:F|1:C|46:F|2:C|1:5|1:6|1:5|1:8|2:6|1:A|1:B|1:C|6:D|2:C|5:F
31:C|1:F|1:C|2:F|1:C|2:F|2:C|1:F|8:C|46:F|1:C|1:A|1:7|1:6|1:5|1:B|1:5|1:6|1:3|2:B|4:D|2:C|2:D|1:C|5:F
24:C|1:D|22:C|48:F|1:3|2:7|1:8|1:C|1:8|2:6|2:B|1:C|1:D|1:C|2:D|3:C|1:F|1:D|5:F
24:C|4:D|19:C|1:E|45:F|1:A|1:5|1:6|1:5|1:A|1:C|1:A|2:6|1:A|1:B|1:C|1:D|3:C|1:D|1:C|1:F|1:E|1:F|1:C|5:F
27:C|2:D|17:C|1:E|44:F|1:C|1:3|2:7|1:9|3:C|1:5|1:6|1:5|1:B|7:C|3:F|1:E|1:C|5:F
32:C|5:D|9:C|1:E|43:F|1:A|1:5|1:6|1:5|1:A|3:C|1:3|1:6|1:7|1:B|1:C|3:D|4:C|4:F|1:C|5:F
17:C|1:D|18:C|1:D|2:C|1:D|5:C|1:E|42:F|1:A|1:5|1:6|1:7|1:A|4:C|1:A|2:6|1:A|2:C|2:D|1:C|1:D|2:C|11:F
45:C|41:F|1:C|1:9|2:7|1:8|1:F|5:C|1:7|1:6|1:3|2:C|1:D|1:C|2:D|1:C|1:D|12:F
14:C|1:D|2:C|1:D|25:C|41:F|1:C|1:8|2:7|1:9|1:F|6:C|1:5|1:6|1:5|3:C|2:D|1:C|1:D|2:C|12:F
14:C|2:D|1:C|1:D|25:C|1:E|39:F|1:8|2:7|1:3|1:C|4:F|3:C|1:3|1:6|1:7|1:C|3:D|5:C|13:F
13:C|4:D|25:C|1:E|37:F|1:D|1:5|1:7|1:5|1:8|1:C|3:F|5:C|1:A|1:6|1:7|1:A|1:C|2:D|1:C|1:D|4:C|13:F
11:C|1:D|2:C|1:D|1:C|2:D|24:C|36:F|1:8|1:5|1:7|1:5|1:8|1:C|4:F|6:C|2:6|1:A|2:C|1:D|2:C|1:D|1:E|3:C|13:F
9:C|1:D|2:C|1:D|2:C|1:D|1:C|1:D|10:C|1:D|13:C|33:F|1:A|3:5|1:8|1:A|6:F|5:C|1:A|2:6|1:A|1:C|2:D|4:C|1:F|2:C|14:F
9:C|1:D|3:C|1:D|2:C|1:D|12:C|1:D|11:C|30:F|1:C|1:8|1:3|2:5|1:9|1:A|10:F|3:C|1:A|2:6|1:A|4:D|1:E|2:C|2:F|1:C|15:F
7:C|1:D|3:C|1:D|2:C|1:D|15:C|1:D|10:C|1:D|25:F|1:A|1:8|1:3|2:5|1:3|1:8|1:C|14:F|1:C|1:A|1:7|1:6|1:A|2:C|2:D|1:C|1:F|1:E|1:C|2:F|1:C|15:F
2:C|5:D|2:C|1:D|5:C|1:D|23:C|6:F|1:C|1:D|7:C|2:F|3:C|3:A|3:8|3:3|1:8|1:A|19:F|1:A|1:7|1:6|2:C|3:D|1:F|1:C|2:F|1:C|2:F|1:C|15:F
2:C|6:D|1:C|1:D|3:C|1:D|24:C|1:E|12:F|2:C|2:A|5:8|2:A|1:C|25:F|1:A|1:7|1:6|2:F|1:C|2:D|1:C|1:F|1:C|21:F
2:C|4:D|1:C|2:D|5:C|1:D|20:C|3:E|49:F|1:A|1:6|1:7|4:F|2:C|2:F|1:C|21:F
1:C|3:D|1:C|1:D|2:C|1:D|16:C|1:D|1:E|3:C|1:E|1:C|4:E|50:F|1:8|1:6|1:5|5:F|1:C|3:F|1:C|21:F
6:D|2:C|1:D|1:C|1:D|1:C|2:E|2:C|1:E|3:C|2:D|1:C|1:D|1:C|1:D|1:C|1:D|1:C|1:D|3:C|5:E|47:F|1:5|1:6|1:3|32:F
4:D|1:C|1:D|2:C|1:D|1:C|1:D|1:C|1:D|2:C|1:D|2:C|1:D|1:C|2:D|1:C|4:D|2:C|1:D|1:E|1:D|1:C|3:E|48:F|1:7|1:6|1:A|33:F
4:D|1:C|7:D|1:C|3:D|1:C|8:D|1:C|2:D|4:C|1:D|4:E|45:F|1:C|1:7|1:5|1:A|34:F
2:D|1:C|3:D|8:C|12:D|1:C|2:D|1:C|1:E|2:C|3:E|45:F|1:5|1:6|1:9|36:F
15:C|8:D|1:C|1:D|1:C|1:D|6:C|2:E|44:F|1:8|1:7|1:5|1:C|37:F
15:C|5:D|2:C|1:D|1:C|1:D|10:C|42:F|1:A|1:5|1:7|1:8|39:F
19:C|1:D|2:C|1:D|12:C|40:F|1:C|1:3|1:5|1:3|41:F
35:C|39:F|1:8|1:5|1:3|43:F
35:C|36:F|1:C|1:8|1:5|1:8|45:F
35:C|34:F|1:A|1:9|1:5|1:C|47:F
18:C|1:B|16:C|31:F|1:C|1:A|1:5|1:8|50:F
12:C|4:B|2:C|1:B|1:C|1:B|4:C|1:B|1:C|1:B|7:C|29:F|1:A|1:3|1:A|1:C|52:F
12:C|3:B|3:C|4:B|1:C|1:B|1:C|1:B|1:C|1:B|1:C|1:B|6:C|24:F|1:C|1:8|1:C|1:A|1:C|55:F
2:B|3:C|3:B|2:C|1:B|1:C|4:B|1:C|5:B|1:C|1:B|1:C|5:B|1:C|1:B|4:C|19:F|1:A|1:C|1:F|1:C|1:D|60:F
5:C|25:B|1:C|2:B|3:C|2:F|4:C|78:F
30:B|1:C|2:B|10:C|77:F
35:B|7:C|78:F
36:B|2:C|1:B|2:C|79:F
9:B|1:A|11:B|1:A|1:B|4:A|12:B|1:C|2:F|2:C|76:F
1:A|3:B|2:A|2:B|1:A|1:B|1:A|2:B|1:A|2:B|5:A|1:4|1:A|1:4|1:A|1:4|1:A|3:4|1:B|5:4|3:B|1:C|1:A|1:8|78:F
8:A|1:B|4:A|2:4|2:A|2:4|1:A|11:4|2:3|4:4|1:B|1:3|1:2|80:F
6:A|3:8|3:A|11:4|1:3|1:4|1:3|1:4|9:3|1:7|1:2|1:C|81:F
3:8|14:4|2:3|1:4|9:3|4:2|1:1|1:6|1:7|1:8|1:A|4:C|78:F
2:8|10:4|11:3|7:2|3:1|1:6|1:5|1:8|2:A|3:C|79:F
1:4|14:3|1:2|2:3|7:2|7:1|1:5|1:3|1:8|2:A|1:D|1:C|81:F
2:3|3:2|1:3|2:2|2:3|11:2|9:1|1:5|1:3|2:9|2:A|2:C|1:F|1:C|80:F
13:2|14:1|1:7|1:2|1:5|2:8|3:A|4:C|1:F|1:E|79:F
23:1|4:2|2:3|1:8|1:9|4:A|3:C|1:E|1:C|1:F|1:E|78:F
2:2|2:6|14:1|6:2|4:3|2:8|4:A|5:C|1:E|1:C|1:F|1:E|77:F
2:3|19:2|4:3|1:9|2:8|1:9|6:A|5:C|1:F|1:E|78:F
1:4|8:3|8:2|6:3|5:8|6:A|4:C|3:E|1:F|1:E|77:F
6:4|13:3|7:8|1:A|1:8|5:A|4:C|5:E|1:F|1:E|76:F
1:8|11:4|3:3|7:8|1:A|1:8|6:A|1:C|1:A|4:C|1:E|1:C|5:E|1:F|1:E|75:F
5:A|11:8|1:A|2:8|10:A|8:C|7:E|76:F
6:A|3:8|3:A|3:8|13:A|6:C|2:D|6:E|78:F
1:B|1:A|1:B|21:A|1:C|1:A|1:C|1:A|5:C|3:D|5:E|79:F
4:B|18:A|1:C|1:A|1:C|1:A|7:C|2:D|7:E|78:F
1:B|1:A|4:B|10:A|1:C|2:A|1:C|2:A|1:C|1:A|6:C|1:D|1:C|2:D|1:C|4:E|1:F|1:E|79:F
1:C|1:B|1:C|5:B|1:A|1:B|9:A|2:C|1:A|9:C|2:D|2:C|3:E|1:F|1:E|80:F
12:C|3:A|2:C|2:A|1:C|2:A|7:C|1:D|6:C|84:F
28:C|2:D|5:C|85:F
26:C|1:D|1:C|1:D|6:C|85:F
35:C|85:F
34:C|86:F
33:C|87:F
33:C|87:F
33:C|87:F
30:C|1:F|2:C|87:F
30:C|1:F|2:C|87:F
]] }
  },
  wallpaper_k800_nightshot_anim_2 = {
    w = 120, h = 160,
    pal = {
    rgbm(0.6549, 0.3176, 0.4392, 1.00), -- 1
    rgbm(0.2235, 0.0667, 0.1412, 1.00), -- 2
    rgbm(0.1490, 0.0314, 0.0745, 1.00), -- 3
    rgbm(0.0941, 0.0314, 0.0667, 1.00), -- 4
    rgbm(0.0627, 0.0314, 0.0353, 1.00), -- 5
    rgbm(0.2157, 0.0118, 0.2235, 1.00), -- 6
    rgbm(0.2745, 0.0000, 0.3059, 1.00), -- 7
    rgbm(0.0627, 0.0000, 0.0706, 1.00), -- 8
    rgbm(0.0314, 0.0000, 0.1333, 1.00), -- 9
    rgbm(0.0314, 0.0000, 0.0314, 1.00), -- A
    rgbm(0.0314, 0.0000, 0.0000, 1.00), -- B
    rgbm(0.0078, 0.0000, 0.0078, 1.00), -- C
    rgbm(0.0039, 0.0000, 0.0078, 1.00), -- D
    rgbm(0.0000, 0.0000, 0.0039, 1.00), -- E
    rgbm(0.0000, 0.0000, 0.0000, 1.00), -- F
    },
    rle = { [[
7:C|7:D|23:C|8:F|1:3|1:6|1:F|4:B|3:5|14:B|18:C|3:F|1:C|15:F|1:A|13:F
5:C|8:D|21:C|11:F|1:E|1:6|1:7|3:B|4:5|1:B|2:5|11:B|1:C|1:B|18:C|1:F|2:C|14:F|1:9|13:F
5:C|5:D|17:C|2:F|1:C|8:F|8:C|1:D|2:2|6:5|1:B|3:5|12:B|17:C|1:F|2:C|15:F|1:8|1:A|12:F
2:C|7:D|39:C|1:1|1:7|2:5|3:4|1:5|1:4|3:5|14:B|13:C|1:F|2:C|17:F|1:8|12:F
3:D|1:C|1:D|15:C|4:F|24:C|1:A|1:1|1:7|1:4|1:3|1:4|1:3|1:4|1:3|1:4|4:5|13:B|1:C|2:B|11:C|2:F|1:C|1:F|1:C|13:F|1:3|12:F
17:C|1:F|3:C|2:F|5:C|1:D|19:C|2:A|1:1|1:2|6:3|1:4|4:5|11:B|1:C|2:B|11:C|2:F|1:C|1:F|1:C|14:F|2:8|4:F|2:C|5:F
12:C|1:E|2:C|1:F|2:C|4:F|1:C|2:F|23:C|3:A|1:1|1:2|6:3|1:4|4:5|1:B|2:5|10:B|11:C|1:F|2:C|1:F|1:C|1:F|1:C|13:F|1:6|4:F|2:C|5:F
10:C|1:F|1:C|1:E|29:C|9:A|1:4|1:1|9:3|1:4|3:5|10:B|1:C|3:B|10:C|1:F|1:C|1:F|1:C|14:F|1:6|4:F|2:C|5:F
9:C|1:E|5:C|2:E|25:C|10:A|1:6|1:1|1:2|7:3|3:4|1:5|13:B|1:C|1:B|8:C|1:F|3:C|2:F|1:C|12:F|1:3|1:9|3:F|2:C|5:F
11:C|1:E|3:C|8:F|21:C|9:A|1:7|1:1|8:3|1:4|3:5|14:B|11:C|2:F|1:C|13:F|1:A|1:6|3:F|2:C|5:F
12:C|7:F|24:C|10:A|1:8|2:1|1:2|6:3|4:4|1:5|14:B|10:C|1:F|1:C|1:F|2:C|12:F|1:7|3:F|2:C|5:F
9:C|10:F|24:C|11:A|1:4|2:1|1:2|7:3|3:4|14:B|11:C|1:F|2:C|13:F|1:6|1:8|2:F|2:C|5:F
9:C|8:F|25:C|12:A|1:8|1:6|2:1|2:2|6:3|3:4|1:8|1:A|12:B|13:C|13:F|1:9|1:7|2:F|2:C|5:F
6:C|2:E|12:F|24:C|11:A|1:8|3:1|1:2|6:3|3:4|1:5|13:B|12:C|1:F|2:C|11:F|1:A|1:7|2:F|2:C|5:F
4:C|14:F|24:C|12:A|3:8|3:1|2:2|6:3|2:4|1:8|3:A|11:B|1:C|1:B|12:C|11:F|1:7|4:C|5:F
22:F|24:C|11:A|1:9|3:1|1:2|6:3|2:4|1:8|1:A|12:B|1:C|1:B|10:C|1:F|1:C|12:F|2:6|3:C|5:F
2:C|17:F|24:C|12:A|3:8|1:7|2:1|1:7|1:2|5:3|3:4|1:8|1:5|4:A|9:B|1:C|1:B|13:C|9:F|1:9|1:7|3:C|5:F
23:F|24:C|11:A|1:8|3:1|1:7|2:2|4:3|3:4|1:8|1:A|10:B|2:C|1:B|11:C|1:F|1:C|10:F|1:A|1:7|3:C|5:F
21:F|24:C|12:A|2:8|1:9|3:1|2:2|4:3|3:4|1:5|1:8|3:A|9:B|1:C|1:B|14:C|9:F|1:7|1:A|1:C|1:B|5:F
21:F|25:C|12:A|2:8|1:7|3:1|1:2|6:3|2:4|1:5|3:A|12:B|14:C|8:F|1:7|1:6|2:B|1:C|4:F
25:F|21:C|1:A|1:C|12:A|1:8|3:1|1:7|1:2|5:3|2:4|1:8|2:A|11:B|13:C|11:F|1:3|1:7|2:B|1:C|4:F
26:F|20:C|14:A|1:8|1:9|3:1|1:7|1:2|4:3|2:4|1:5|1:8|3:A|12:B|11:C|9:F|1:C|1:8|1:7|2:B|1:C|4:F
26:F|21:C|14:A|1:8|1:7|2:1|1:7|2:2|4:3|2:4|1:8|3:A|11:B|12:C|9:F|1:C|1:8|1:7|2:B|1:C|4:F
27:F|24:C|11:A|1:9|3:1|1:7|2:2|3:3|3:4|1:5|2:A|10:B|1:C|1:B|12:C|8:F|2:C|1:7|1:3|1:B|2:C|2:F|1:C
26:F|24:C|12:A|1:8|1:6|2:1|1:7|3:2|3:3|2:4|1:A|1:8|2:A|10:B|1:C|1:B|13:C|5:F|3:C|2:7|1:B|2:C|1:F|1:C|1:F
24:F|25:C|13:A|1:8|1:9|3:1|1:7|3:2|3:3|2:4|1:8|4:A|11:B|15:C|2:F|3:C|2:7|1:B|4:C|1:F
25:F|25:C|12:A|2:8|1:9|2:1|1:7|3:2|2:3|1:4|1:3|1:4|1:A|1:5|5:A|6:B|1:C|2:B|1:C|1:B|13:C|2:F|3:C|1:3|1:7|1:A|5:C
30:F|24:C|10:A|1:8|1:7|1:1|2:7|3:2|2:3|1:4|1:5|1:4|3:A|10:B|14:C|6:F|2:C|1:8|1:7|1:8|1:B|4:C
30:F|24:C|10:A|1:8|1:9|2:1|1:7|3:2|2:3|2:4|2:8|2:A|12:B|13:C|4:F|3:C|1:8|1:7|1:3|1:B|4:C
31:F|24:C|10:A|1:9|1:7|2:1|4:2|2:3|2:4|1:5|3:A|12:B|12:C|1:F|6:C|1:A|2:7|1:B|4:C
31:F|21:C|1:A|1:C|11:A|1:8|1:9|2:1|1:7|3:2|3:3|1:4|1:8|4:A|10:B|14:C|4:F|2:C|1:B|2:7|1:B|4:C
31:F|23:C|11:A|2:8|1:7|2:1|4:2|2:3|1:4|1:5|1:A|1:8|2:A|12:B|12:C|3:F|3:C|1:B|2:7|1:A|4:C
31:F|24:C|11:A|1:8|1:9|2:1|1:7|3:2|3:3|2:5|3:A|11:B|19:C|1:B|2:7|1:A|3:C|1:D
32:F|24:C|10:A|1:8|1:9|1:7|2:1|3:2|3:3|1:4|2:8|2:A|12:B|18:C|1:B|2:7|1:8|4:C
33:F|24:C|10:A|1:8|1:6|2:1|4:2|2:3|2:4|1:8|3:A|11:B|13:C|1:F|4:C|1:B|1:3|1:7|1:8|4:C
33:F|24:C|10:A|1:8|1:9|3:1|4:2|1:3|1:4|1:8|1:5|1:8|3:A|10:B|14:C|1:F|3:C|1:B|1:8|1:7|1:4|4:C
34:F|23:C|11:A|1:8|1:6|2:1|1:7|2:2|2:3|2:4|3:8|2:A|11:B|13:C|1:F|4:C|1:A|1:7|1:3|4:C
34:F|24:C|10:A|1:8|1:9|2:1|4:2|2:3|1:8|1:4|3:8|2:A|10:B|18:C|1:A|1:7|1:3|4:C
32:F|23:C|13:A|1:8|1:9|1:7|2:1|4:2|4:4|1:5|2:8|3:A|7:B|1:C|3:B|15:C|1:A|1:7|1:6|1:B|3:C
35:F|24:C|10:A|1:8|1:9|2:1|4:2|1:3|3:4|2:8|1:A|1:8|11:B|17:C|1:A|2:7|1:B|3:C
35:F|24:C|10:A|1:8|1:9|1:7|2:1|3:2|1:3|3:4|1:5|1:A|2:8|1:A|10:B|17:C|1:A|2:7|4:C
36:F|24:C|9:A|1:8|1:9|1:6|2:1|3:2|1:3|3:4|3:8|3:A|9:B|16:C|2:B|2:7|4:C
36:F|24:C|10:A|1:8|1:9|2:1|3:2|1:3|2:4|1:8|1:4|4:8|2:A|7:B|18:C|1:B|2:7|3:C|1:D
36:F|25:C|9:A|1:8|1:9|1:7|2:1|2:2|1:3|1:4|1:8|2:4|3:8|4:A|5:B|2:C|1:B|16:C|1:B|2:7|2:C|2:D
37:F|24:C|9:A|1:8|1:9|1:6|2:1|2:2|1:3|3:4|3:8|1:A|1:8|4:A|4:B|1:C|2:B|16:C|1:B|2:7|2:C|1:D|1:C
37:F|24:C|9:A|2:8|1:6|3:1|1:2|1:3|5:4|3:8|5:A|2:B|1:C|4:B|15:C|1:B|2:7|4:C
35:F|24:C|11:A|2:8|1:9|3:1|2:2|1:3|3:4|1:8|2:5|1:8|6:A|6:B|15:C|1:B|2:7|4:C
37:F|25:C|9:A|1:8|1:9|1:6|3:1|1:2|3:4|1:8|1:4|2:8|8:A|4:B|16:C|1:B|2:7|4:C
38:F|25:C|8:A|1:8|1:9|1:6|3:1|1:2|1:3|4:4|1:5|1:A|2:8|7:A|3:B|16:C|1:B|2:7|4:C
38:F|24:C|9:A|1:8|2:9|3:1|1:2|1:3|4:4|4:8|7:A|3:B|16:C|1:B|2:7|4:C
36:F|24:C|11:A|2:8|1:9|1:7|2:1|1:2|1:4|2:3|1:4|1:8|1:4|3:8|9:A|16:C|1:B|1:A|2:7|4:C
38:F|25:C|9:A|1:8|1:9|1:7|2:1|1:2|2:3|4:4|2:8|9:A|17:C|1:B|1:A|2:7|4:C
39:F|24:C|9:A|1:8|1:9|1:6|2:1|1:2|2:3|4:4|1:8|9:A|18:C|1:B|1:A|2:7|1:B|3:C
37:F|25:C|10:A|1:8|2:9|2:1|1:2|1:3|5:4|1:8|1:A|2:8|7:A|17:C|1:B|1:A|2:7|4:C
39:F|24:C|9:A|2:8|1:6|2:1|1:2|1:4|2:3|2:4|5:8|5:A|19:C|1:B|1:A|1:7|1:6|4:C
39:F|24:C|9:A|2:8|1:9|2:1|1:2|3:3|2:4|1:8|1:5|2:8|6:A|2:C|1:A|4:C|1:D|11:C|1:B|1:A|1:7|1:9|4:C
39:F|23:C|10:A|2:8|1:9|1:7|2:1|3:3|1:4|1:8|2:4|1:5|1:8|8:A|6:C|1:D|10:C|1:B|1:8|1:7|1:4|4:C
40:F|24:C|9:A|1:8|1:9|1:7|2:1|2:3|1:4|1:8|3:4|2:8|7:A|6:C|3:D|8:C|2:B|1:4|1:7|1:8|4:C
40:F|24:C|9:A|1:8|1:9|1:6|2:1|1:3|5:4|2:5|1:8|7:A|7:C|2:D|9:C|1:B|1:6|1:7|1:8|4:C
40:F|24:C|9:A|1:8|1:9|1:6|2:1|7:4|2:8|7:A|7:C|3:D|8:C|1:B|2:7|1:A|4:C
40:F|25:C|9:A|2:9|2:1|1:4|1:3|4:4|1:5|1:8|7:A|7:C|4:D|7:C|2:B|2:7|1:A|4:C
47:F|20:C|7:A|2:9|2:1|2:3|3:4|3:8|5:A|10:C|5:D|1:C|1:F|4:C|1:A|2:7|1:B|4:C
42:F|24:C|8:A|2:9|2:1|2:3|3:4|3:8|6:A|10:C|4:D|5:C|1:B|1:8|2:7|1:A|4:C
41:F|24:C|8:A|1:8|2:9|2:1|2:3|3:4|3:8|7:A|9:C|5:D|4:C|1:B|1:4|1:7|1:9|1:A|4:C
41:F|24:C|8:A|2:8|1:9|2:1|2:3|2:4|5:8|5:A|9:C|6:D|4:C|1:B|1:3|1:7|1:8|1:A|4:C
41:F|24:C|9:A|1:8|1:9|2:1|2:3|1:4|2:8|1:5|2:8|7:A|9:C|4:D|5:C|1:B|2:7|1:8|1:B|4:C
41:F|24:C|9:A|1:8|1:9|1:7|1:1|2:3|1:4|1:8|2:5|1:8|8:A|10:C|4:D|3:C|2:B|2:7|1:A|1:B|3:C|1:F
42:F|24:C|8:A|1:8|1:9|1:7|1:1|1:3|1:4|2:8|2:4|1:8|8:A|9:C|4:D|4:C|1:B|1:8|2:7|1:A|3:C|1:D|1:C
42:F|24:C|8:A|1:8|1:9|1:7|1:1|2:4|1:8|2:4|2:8|7:A|9:C|1:D|1:C|2:D|5:C|1:B|1:3|1:7|1:3|1:A|2:C|1:D|1:C|1:D
49:F|9:C|4:D|11:C|2:A|1:9|1:2|1:7|3:8|1:4|1:5|1:8|4:A|1:C|1:A|14:C|1:D|1:E|3:D|1:C|1:B|1:3|1:7|2:A|2:C|1:D|2:F
49:F|6:C|8:D|10:C|2:A|1:9|2:7|2:8|1:4|1:5|1:4|1:8|6:A|14:C|5:D|1:C|1:B|2:7|2:A|1:C|1:D|1:C|1:D|1:8
49:F|6:C|8:D|10:C|2:A|1:9|1:7|1:2|1:8|1:4|1:8|1:5|2:8|4:A|15:C|2:D|3:E|2:C|1:A|2:7|2:A|1:D|2:E|1:A|1:7
50:F|4:C|1:D|1:C|8:D|9:C|2:A|1:9|1:1|1:2|1:4|1:8|1:5|1:4|1:8|6:A|1:C|1:A|12:C|1:D|3:E|2:D|1:C|1:3|1:7|1:8|1:A|1:C|1:D|2:E|1:6|1:7
48:F|5:C|8:D|10:C|4:A|1:9|1:1|1:3|2:5|2:4|1:8|8:A|12:C|5:D|2:C|1:6|1:7|1:A|2:C|1:D|1:E|1:3|1:7|1:A
44:F|9:C|7:D|11:C|4:A|1:9|1:1|1:3|2:5|1:4|2:8|6:A|15:C|3:D|2:C|1:B|2:7|4:C|1:8|1:7|1:8|1:E
51:F|2:C|11:D|6:C|2:A|1:C|2:A|1:9|1:1|1:4|1:5|2:4|1:8|6:A|16:C|3:E|1:D|1:C|1:A|1:7|1:3|4:C|1:7|1:3|2:F
51:F|3:C|10:D|6:C|5:A|1:8|1:1|1:5|3:4|1:8|6:A|16:C|3:E|1:D|1:C|1:3|1:7|4:C|2:6|3:F
50:F|2:E|17:D|4:C|2:A|1:8|1:1|1:5|1:4|2:5|1:8|2:A|2:C|1:A|12:C|1:D|3:C|4:E|2:C|2:7|1:D|2:C|1:3|1:6|1:C|3:F
49:F|11:E|8:D|5:C|1:B|1:A|1:9|1:7|1:5|1:4|2:5|3:A|18:C|1:E|1:C|3:E|2:C|1:7|1:9|2:C|1:8|1:7|1:C|4:F
48:F|3:E|14:D|6:C|4:A|2:3|3:4|1:5|2:A|20:C|1:E|1:C|3:E|1:3|1:7|2:C|1:A|1:7|1:A|1:C|4:F
48:F|19:E|3:C|2:D|1:C|1:B|1:A|1:7|3:4|2:5|1:A|22:C|4:E|1:7|1:6|1:C|1:A|1:7|3:C|4:F
44:F|3:E|2:F|13:E|10:C|2:B|1:A|1:7|3:4|1:5|2:A|20:C|1:E|2:C|2:E|1:C|1:7|2:A|1:6|1:A|2:C|5:F
43:F|22:E|3:C|2:D|2:C|2:B|1:5|1:7|2:4|1:5|1:A|23:C|4:E|1:6|1:7|1:C|1:6|1:8|3:C|5:F
41:F|19:E|5:C|4:D|2:C|2:B|1:5|1:3|1:2|2:4|1:A|25:C|3:E|1:7|1:8|1:6|1:8|4:C|5:F
40:F|18:E|6:C|4:D|2:C|3:B|1:5|1:2|2:4|1:5|1:A|4:C|1:D|19:C|1:E|1:C|1:E|1:8|1:7|1:3|1:8|1:F|4:C|5:F
38:F|2:E|1:F|14:E|8:C|3:D|3:C|3:B|1:5|1:4|1:7|1:4|1:5|1:A|24:C|4:E|1:7|1:6|1:A|2:E|4:C|5:F
38:F|3:E|1:F|14:E|8:C|2:D|3:C|2:B|1:5|1:4|1:3|1:2|1:4|1:A|4:C|1:D|3:C|1:D|16:C|3:E|1:A|1:7|1:A|3:E|1:D|3:C|5:F
36:F|19:E|5:C|5:D|1:C|4:B|2:5|1:4|2:3|1:8|1:A|5:C|1:D|3:C|1:D|15:C|2:E|1:D|1:7|1:8|4:E|4:C|5:F
35:F|2:E|1:F|18:E|5:C|1:D|2:C|1:D|1:C|4:B|1:5|2:4|1:2|2:A|4:C|1:D|1:C|1:D|19:C|1:E|1:C|1:3|1:7|3:E|1:F|1:E|1:D|3:C|5:F
33:F|20:E|6:C|2:D|4:C|4:B|1:5|3:4|1:2|2:A|4:C|2:D|1:C|1:D|19:C|1:9|1:7|1:A|4:E|1:F|4:C|5:F
31:F|20:E|7:C|2:D|4:C|4:B|1:5|3:4|1:3|1:8|2:A|4:C|3:D|5:C|1:E|13:C|1:8|1:E|1:6|4:E|1:F|1:E|4:C|5:F
29:F|24:E|9:C|5:B|1:5|3:4|1:8|1:3|1:A|4:C|3:D|3:C|3:E|2:C|1:E|6:C|4:E|1:A|1:C|1:E|1:7|1:C|4:E|2:F|1:E|3:C|5:F
27:F|25:E|10:C|4:B|1:5|3:4|1:8|1:A|1:3|1:A|3:C|3:D|5:C|3:E|2:C|1:E|4:C|4:E|1:A|1:C|1:E|1:A|1:8|5:E|3:F|3:C|5:F
25:F|24:E|12:C|4:B|1:5|3:4|1:5|1:A|1:3|1:A|4:C|1:D|1:C|1:D|6:C|3:E|2:C|1:E|4:C|1:E|1:C|1:A|2:E|1:D|1:6|6:E|3:F|3:C|5:F
23:F|24:E|6:C|2:D|4:C|5:B|1:5|3:4|1:5|1:8|1:A|1:4|1:A|6:C|1:D|6:C|4:E|2:C|1:E|5:C|3:E|1:8|1:C|6:E|3:F|3:C|5:F
23:F|22:E|7:C|1:D|5:C|4:B|2:5|4:4|1:8|1:A|2:8|4:C|1:D|1:A|1:D|6:C|6:E|2:C|1:E|2:C|4:E|1:A|1:8|2:F|5:E|3:F|3:C|5:F
23:F|21:E|12:C|5:B|2:5|4:4|1:8|2:A|1:4|5:C|1:A|8:C|7:E|2:C|1:E|1:C|4:E|1:8|4:F|4:E|5:F|1:C|5:F
24:F|19:E|6:C|2:D|4:C|5:B|2:5|4:4|1:8|3:A|1:8|3:C|1:D|1:C|1:8|7:C|9:E|1:C|5:E|1:A|6:F|3:E|5:F|1:C|5:F
25:F|16:E|7:C|1:D|5:C|3:B|2:A|2:5|3:4|2:8|3:A|1:4|1:B|3:C|1:D|1:3|5:C|13:E|1:C|1:E|1:F|1:E|1:C|1:A|7:F|1:E|6:F|1:C|5:F
24:F|1:E|1:F|14:E|6:C|2:D|4:C|4:B|1:A|2:5|4:4|1:8|6:A|1:B|2:C|1:D|2:8|6:C|10:E|2:F|3:E|1:F|1:C|1:E|14:F|1:C|5:F
21:F|17:E|6:C|3:D|3:C|5:B|1:A|2:5|5:4|1:8|4:A|1:8|2:B|3:C|1:3|2:B|5:C|11:E|4:F|1:E|22:F
22:F|15:E|6:C|1:D|5:C|5:B|2:5|6:4|1:8|5:A|3:B|2:D|1:7|2:B|2:C|1:E|1:C|14:E|26:F
22:F|12:E|6:C|3:D|3:C|7:B|2:5|5:4|3:8|6:A|2:B|1:D|1:2|1:3|1:B|3:C|17:E|25:F
20:F|12:E|7:C|3:D|3:C|6:B|2:5|6:4|3:8|4:A|1:8|3:A|1:B|1:A|1:2|1:B|4:C|17:E|25:F
19:F|12:E|6:C|3:D|3:C|6:B|3:5|6:4|2:8|6:A|1:8|2:A|2:8|1:7|1:4|5:C|14:E|1:F|1:E|26:F
18:F|14:E|4:C|1:D|4:C|3:B|4:A|2:5|7:4|1:8|1:A|1:8|1:A|2:8|2:A|2:8|2:A|1:4|1:7|1:2|2:A|3:C|16:E|27:F
18:F|11:E|5:C|3:D|3:C|1:B|5:A|3:5|7:4|2:8|3:A|7:8|1:A|1:7|1:2|2:A|2:C|1:D|13:E|1:F|3:E|27:F
14:F|1:E|1:F|12:E|4:C|1:D|5:C|1:B|5:A|3:5|7:4|1:5|3:8|2:A|6:8|1:5|1:8|1:2|1:1|1:8|2:A|1:C|2:D|14:E|30:F
14:F|2:E|1:F|10:E|9:C|1:B|5:A|3:5|8:4|1:8|1:A|1:8|3:A|3:8|5:5|1:2|1:1|1:9|1:8|1:A|3:C|10:E|1:F|4:E|30:F
13:F|1:E|1:F|9:E|10:C|2:B|4:A|3:5|8:4|1:5|4:8|1:A|1:8|1:A|2:8|1:5|4:4|1:2|1:1|1:3|1:8|2:A|4:C|9:E|2:F|3:E|30:F
13:C|2:D|1:C|2:D|1:C|4:D|9:C|3:B|1:A|1:B|2:A|2:5|9:4|1:5|3:8|1:A|5:8|1:5|4:4|1:2|1:1|1:6|1:9|1:8|2:A|5:C|9:E|34:F
14:C|2:D|1:C|2:D|1:C|1:D|8:C|1:B|1:C|3:B|3:A|3:5|8:4|1:5|2:8|2:A|6:8|1:5|2:4|2:3|1:2|1:1|1:7|1:3|2:8|2:A|5:C|8:E|35:F
15:C|2:D|1:C|1:D|10:C|4:B|3:A|2:5|8:4|1:5|3:8|3:A|4:8|2:5|2:4|2:3|1:2|1:1|1:7|1:3|1:8|3:A|5:C|1:E|2:C|1:F|3:E|37:F
16:C|2:D|6:C|1:B|5:A|2:B|2:A|5:5|4:4|2:5|5:8|2:A|3:8|2:5|3:4|2:3|1:2|2:1|1:6|1:9|1:8|3:A|5:C|1:E|2:C|1:E|40:F
21:C|1:A|1:C|1:A|1:B|2:A|2:B|2:A|9:5|1:4|1:5|5:8|2:A|5:8|1:5|4:4|2:3|1:2|2:1|1:7|1:3|2:8|2:A|5:C|1:E|3:C|2:E|39:F
21:C|3:B|1:A|1:B|1:A|1:B|1:A|3:5|3:8|5:5|5:8|3:A|5:8|1:5|3:4|3:3|1:2|2:1|1:7|1:6|1:9|1:8|3:A|9:C|1:E|40:F
21:C|1:B|1:A|1:B|1:A|1:B|2:A|5:8|1:A|1:8|1:A|1:8|4:A|1:8|7:A|3:8|3:4|3:3|1:2|3:1|1:7|1:6|1:9|2:8|2:A|6:C|2:F|2:E|41:F
20:C|3:B|23:A|5:8|4:4|2:3|1:2|3:1|1:7|1:6|1:9|2:8|3:A|4:C|3:E|1:F|2:E|41:F
18:C|26:A|5:8|4:4|2:3|2:2|3:1|1:7|1:6|1:9|2:8|3:A|4:C|6:E|42:F
8:C|3:D|3:C|3:A|3:C|6:B|1:A|2:B|14:A|5:8|1:5|3:4|2:3|1:2|4:1|2:6|1:9|2:8|4:A|3:C|8:E|41:F
1:C|5:D|12:C|4:B|18:A|6:8|1:5|3:4|3:3|1:2|4:1|1:7|1:6|2:9|2:8|3:A|3:C|1:D|6:E|43:F
18:C|4:B|1:A|1:B|2:A|1:B|13:A|5:8|4:4|2:3|2:2|4:1|1:7|1:6|1:9|3:8|4:A|3:C|1:D|6:E|43:F
15:C|1:B|1:C|9:B|1:A|1:B|9:A|6:8|1:5|3:4|2:3|3:2|3:1|1:7|1:6|2:9|3:8|4:A|4:C|1:D|5:E|44:F
8:C|5:B|1:C|9:B|3:A|1:B|10:A|2:8|3:5|4:4|2:3|2:2|4:1|1:7|1:6|2:9|3:8|4:A|3:C|3:D|4:E|45:F
6:C|7:B|1:C|7:B|13:A|4:8|2:5|4:4|3:3|2:2|4:1|1:7|2:6|1:9|3:8|4:A|5:C|2:D|3:E|46:F
8:C|15:B|9:A|5:8|2:5|3:4|3:3|2:2|5:1|1:7|1:6|2:9|3:8|5:A|3:C|3:D|1:C|2:E|47:F
1:D|5:C|11:B|13:A|3:8|3:5|4:4|3:3|2:2|5:1|1:7|1:6|2:9|4:8|5:A|5:C|1:D|1:C|2:E|48:F
1:D|5:C|10:B|11:A|3:8|2:5|1:8|1:5|4:4|3:3|3:2|5:1|1:7|1:6|2:9|4:8|5:A|5:C|2:D|1:C|5:E|45:F
6:C|5:B|14:A|3:8|2:5|2:4|1:5|3:4|3:3|3:2|5:1|1:7|1:2|3:9|4:8|5:A|5:C|1:D|2:C|1:D|4:E|46:F
2:C|2:A|6:B|11:A|4:8|3:5|5:4|4:3|3:2|6:1|1:7|1:6|2:9|4:8|5:A|11:C|3:E|47:F
2:C|2:B|14:A|2:8|2:5|1:8|1:5|1:8|5:4|4:3|4:2|6:1|1:7|1:2|2:9|4:8|1:A|1:8|4:A|7:C|2:D|1:C|1:E|1:C|1:F|1:E|48:F
2:C|12:A|4:8|2:5|2:4|1:5|2:4|1:3|1:4|4:3|5:2|6:1|1:7|1:2|1:6|2:9|5:8|6:A|7:C|1:D|2:C|1:F|1:C|50:F
2:C|7:A|5:8|4:5|1:4|1:5|3:4|1:3|1:4|4:3|5:2|6:1|2:7|1:6|1:4|1:9|5:8|7:A|11:C|1:E|1:C|50:F
1:C|6:A|1:8|1:A|5:5|6:4|5:3|6:2|7:1|1:7|1:2|1:6|1:3|1:9|4:8|1:A|1:8|7:A|7:C|1:D|4:C|52:F
6:A|3:5|6:4|6:3|1:2|1:3|5:2|8:1|1:7|2:2|1:3|2:9|4:8|8:A|1:C|1:A|6:C|1:D|5:C|52:F
3:A|3:8|4:4|8:3|7:2|9:1|1:7|2:2|1:3|1:4|1:9|5:8|9:A|6:C|1:D|7:C|52:F
2:A|2:8|2:4|5:3|10:2|10:1|1:7|2:2|2:3|1:4|6:8|9:A|6:C|1:D|1:C|1:D|6:C|53:F
1:A|2:8|3:3|10:2|1:7|10:1|1:7|4:2|2:3|1:4|5:8|1:A|1:8|8:A|1:C|1:A|6:C|1:D|8:C|53:F
5:7|18:1|1:7|5:2|2:3|2:4|6:8|9:A|1:C|1:A|7:C|1:D|8:C|54:F
1:A|1:4|1:3|1:2|1:6|2:7|7:1|3:7|8:2|3:3|2:4|5:8|11:A|10:C|1:D|8:C|55:F
2:B|1:5|2:8|3:3|6:2|1:3|6:2|3:3|1:4|1:3|2:4|6:8|11:A|9:C|1:D|9:C|56:F
4:B|2:4|14:3|1:4|1:3|2:4|7:8|12:A|9:C|4:D|8:C|56:F
4:B|2:5|13:4|1:8|1:4|5:8|15:A|10:C|3:D|10:C|56:F
2:C|4:B|1:A|5:8|2:5|8:8|17:A|11:C|2:D|12:C|56:F
1:C|5:B|5:A|2:8|1:A|1:8|3:A|1:8|16:A|13:C|1:D|1:C|1:D|12:C|57:F
2:C|5:B|28:A|3:C|1:A|7:C|2:D|1:C|1:D|13:C|57:F
2:C|7:B|15:A|1:C|1:A|1:C|4:A|14:C|2:D|15:C|58:F
6:C|5:B|2:A|1:B|10:A|1:C|3:A|5:C|1:A|9:C|1:D|17:C|59:F
6:C|2:B|5:A|2:C|4:A|1:C|2:A|1:C|1:A|1:C|1:A|3:C|2:A|10:C|2:D|17:C|60:F
18:C|1:A|1:C|2:A|1:C|1:A|1:C|1:A|10:C|1:D|21:C|62:F
2:F|16:C|1:A|16:C|1:D|22:C|62:F
2:F|55:C|63:F
2:F|54:C|64:F
2:F|52:C|1:F|1:C|64:F
2:F|51:C|67:F
2:F|50:C|68:F
2:F|48:C|70:F
2:F|48:C|70:F
2:F|45:C|73:F
3:F|43:C|74:F
]] }
  },
  wallpaper_k800_nightshot_anim_3 = {
    w = 120, h = 160,
    pal = {
    rgbm(0.6431, 0.3216, 0.4392, 1.00), -- 1
    rgbm(0.2627, 0.0706, 0.1686, 1.00), -- 2
    rgbm(0.1765, 0.0314, 0.1059, 1.00), -- 3
    rgbm(0.0941, 0.0314, 0.0627, 1.00), -- 4
    rgbm(0.0627, 0.0314, 0.0392, 1.00), -- 5
    rgbm(0.2157, 0.0157, 0.2078, 1.00), -- 6
    rgbm(0.1843, 0.0000, 0.2275, 1.00), -- 7
    rgbm(0.0627, 0.0000, 0.0706, 1.00), -- 8
    rgbm(0.0314, 0.0000, 0.1333, 1.00), -- 9
    rgbm(0.0314, 0.0000, 0.0314, 1.00), -- A
    rgbm(0.0314, 0.0000, 0.0000, 1.00), -- B
    rgbm(0.0078, 0.0000, 0.0078, 1.00), -- C
    rgbm(0.0039, 0.0000, 0.0078, 1.00), -- D
    rgbm(0.0000, 0.0000, 0.0039, 1.00), -- E
    rgbm(0.0000, 0.0000, 0.0000, 1.00), -- F
    },
    rle = { [[
54:F|8:E|3:C|3:D|2:C|3:A|2:5|4:B|14:C|13:F|1:9|3:F|3:C|7:F
54:F|9:E|2:C|3:D|3:C|2:A|1:8|2:5|3:B|15:C|12:F|1:6|1:C|2:F|3:C|7:F
54:F|9:E|3:C|1:D|4:C|3:A|2:5|5:B|14:C|11:F|1:3|1:9|2:F|3:C|7:F
55:F|8:E|3:C|2:D|3:C|2:A|1:8|1:A|2:5|4:B|14:C|11:F|1:D|1:7|2:F|3:C|7:F
54:F|1:C|7:E|4:C|2:D|3:C|3:A|1:8|3:5|3:B|16:C|10:F|1:6|1:A|1:F|4:C|6:F
50:F|1:C|5:F|6:E|4:C|3:D|3:C|2:A|1:8|1:5|1:4|2:5|3:B|16:C|9:F|1:7|1:6|5:C|6:F
51:F|1:C|1:F|1:E|1:C|7:E|5:C|1:D|4:C|3:A|1:8|1:5|1:4|1:5|4:B|16:C|8:F|1:8|1:6|5:C|6:F
52:F|2:C|2:E|3:C|1:E|11:C|1:B|3:A|2:8|2:4|1:5|3:B|19:C|6:F|1:6|1:8|5:C|5:F
53:F|1:C|1:F|2:C|2:E|1:C|1:E|1:C|1:E|10:C|2:A|1:8|1:4|1:5|1:4|1:5|1:A|3:B|17:C|7:F|2:6|1:B|4:C|5:F
54:F|1:B|3:C|2:E|2:C|1:E|5:C|1:D|3:C|1:B|3:A|1:8|1:5|2:4|1:5|1:A|2:B|17:C|6:F|1:C|1:7|1:6|2:B|3:C|5:F
55:F|3:C|1:E|4:C|1:E|8:C|2:B|2:A|1:8|2:5|1:4|1:5|1:A|3:B|17:C|6:F|1:A|1:1|1:4|1:B|3:C|5:F
55:F|18:C|1:B|3:A|1:8|3:4|1:5|1:A|2:B|17:C|4:F|3:C|2:6|3:B|1:C|3:F|1:C|1:F
56:F|1:A|11:C|1:D|4:C|2:B|2:A|1:8|1:4|1:5|1:4|2:5|1:A|2:B|16:C|2:F|5:C|2:6|3:B|4:C|2:F
57:F|1:A|2:C|1:E|13:C|1:B|3:A|1:8|3:4|1:5|2:A|1:B|17:C|3:F|3:C|1:7|1:1|1:8|2:B|3:C|2:F|1:C
58:F|1:A|2:C|1:E|13:C|1:B|2:A|1:8|1:4|1:5|1:4|2:5|1:A|2:B|16:C|1:F|5:C|1:8|1:1|1:6|3:B|4:C|1:F
58:F|2:B|1:C|1:E|13:C|1:B|3:A|1:8|3:4|1:5|2:A|1:B|17:C|3:F|2:C|1:B|2:6|3:B|1:C|1:F|1:C|2:F
59:F|1:8|13:C|1:B|2:C|1:B|2:A|1:8|3:4|1:5|3:A|22:C|1:B|2:6|1:A|2:B|3:C|1:F|1:C
59:F|1:C|1:A|13:C|1:B|1:C|1:B|3:A|1:5|2:4|2:5|3:A|16:C|2:F|3:C|1:B|1:3|1:1|1:8|2:B|2:C|1:F|1:C|1:F
60:F|1:B|1:8|12:C|3:B|3:A|1:8|3:4|1:5|3:A|1:C|1:B|20:C|1:4|1:1|1:6|1:A|1:B|1:C|1:D|2:C|1:F
61:F|1:8|13:C|3:B|3:A|3:4|1:5|4:A|15:C|2:F|4:C|1:A|2:6|2:B|3:C|2:F
60:F|2:C|1:4|12:C|3:B|3:A|1:8|2:4|2:5|2:A|16:C|1:F|5:C|1:B|2:6|1:A|1:B|2:C|1:D|2:C
61:F|1:C|1:A|1:8|12:C|1:B|1:C|1:B|2:A|1:8|3:4|1:5|2:A|2:C|1:B|12:C|4:F|3:C|1:B|1:3|1:1|2:B|4:C|1:F
61:F|2:C|1:4|12:C|1:B|1:C|1:B|3:A|1:8|2:4|1:5|3:A|1:B|14:C|3:F|3:C|1:B|1:4|1:1|1:4|1:B|4:C|1:F
61:F|3:C|1:4|8:C|1:B|2:C|1:B|1:C|1:B|3:A|1:8|3:4|3:A|1:C|1:B|19:C|1:B|1:8|1:1|1:6|1:A|3:C|1:D|1:C
63:F|1:C|1:A|1:B|8:C|1:B|4:C|1:B|3:A|3:4|1:5|2:A|1:B|4:C|1:D|7:C|1:F|1:C|3:F|4:C|1:A|2:6|1:B|2:C|1:D|1:C|1:E
62:F|3:C|1:3|8:C|3:B|2:C|2:B|2:A|3:4|1:5|3:A|1:B|1:C|1:B|2:C|1:D|9:C|2:F|3:C|2:B|2:6|1:A|3:C|1:D|1:E
62:F|4:C|1:A|7:C|3:B|1:C|2:B|3:A|1:8|2:4|1:5|4:A|1:B|3:C|2:D|2:C|1:E|5:C|1:F|5:C|1:B|1:6|1:1|1:8|3:C|2:D
62:F|4:C|1:3|4:C|1:B|1:C|5:B|1:C|2:B|3:A|3:4|3:A|2:B|4:C|1:D|2:C|1:E|6:C|2:F|3:C|1:B|1:4|1:1|1:8|2:C|2:D|1:C
63:F|4:C|1:4|3:C|6:B|1:C|4:B|2:A|3:4|4:A|1:B|4:C|1:D|3:C|1:E|5:C|1:F|5:C|1:8|1:1|1:3|2:C|1:D|2:C
63:F|1:C|1:D|2:C|1:3|1:B|2:C|11:B|2:A|1:5|2:4|1:5|2:A|2:B|4:C|1:D|15:C|1:8|1:1|1:6|4:C|1:D
65:F|3:C|1:4|2:C|7:B|1:C|3:B|2:A|1:8|2:4|1:5|2:A|2:B|9:C|3:E|6:F|1:C|1:B|1:A|1:1|1:6|5:C
63:F|3:C|1:D|1:C|1:3|1:A|13:B|2:A|2:4|1:5|3:A|1:B|5:C|1:D|3:C|4:E|2:C|3:F|1:C|2:B|2:6|1:A|4:C
65:F|2:C|1:D|1:B|1:4|8:B|1:C|5:B|1:A|3:4|2:A|2:B|11:C|3:E|2:F|4:C|1:B|2:6|1:A|3:C|1:D
64:F|1:C|1:D|1:C|1:D|1:C|1:3|14:B|1:A|3:4|3:A|12:C|4:E|5:C|1:B|1:6|1:1|1:8|3:C|1:D
63:F|2:C|1:E|3:C|1:8|1:3|7:B|1:C|5:B|1:A|1:5|2:4|1:A|1:B|13:C|4:E|1:F|4:C|1:B|1:4|1:1|1:8|3:C|1:D
60:F|5:C|1:E|1:C|1:E|1:C|1:A|1:6|1:5|1:B|2:5|10:B|1:A|2:4|1:A|1:B|2:C|1:B|9:C|5:E|2:F|3:C|1:B|1:8|1:1|1:4|3:C|1:D
66:F|2:E|2:C|2:3|2:5|1:B|1:5|2:B|1:C|6:B|1:A|2:4|1:B|1:C|2:B|9:C|7:E|1:F|4:C|1:A|1:1|1:8|2:C|1:D|1:C
50:F|17:C|1:D|2:C|1:A|1:6|1:4|2:5|1:B|1:5|8:B|1:A|2:4|1:B|3:A|8:C|2:E|2:C|4:E|2:F|3:C|1:A|1:1|1:3|1:C|3:D
46:F|24:C|1:A|1:6|2:4|3:5|8:B|1:A|2:4|3:B|8:C|1:E|4:C|4:E|1:F|4:C|1:A|1:1|1:3|4:D
47:F|20:C|1:D|2:C|1:A|1:9|1:2|2:4|1:5|1:4|9:B|1:8|1:4|3:B|13:C|5:E|1:F|3:C|1:B|1:6|1:7|4:D
55:F|13:C|1:D|1:C|1:A|1:9|1:2|4:4|9:B|1:8|1:4|3:B|5:C|1:D|7:C|6:E|1:F|2:C|1:B|2:6|1:D|3:E
47:F|23:C|2:A|1:6|1:3|3:4|9:B|1:A|1:4|3:B|13:C|6:E|1:F|3:C|2:6|4:E
47:F|24:C|1:A|1:9|1:2|1:3|2:4|1:5|8:B|1:A|1:4|2:B|1:C|1:B|12:C|5:E|2:F|3:C|2:6|1:F|3:E
47:F|24:C|1:A|1:9|1:6|2:3|2:4|1:A|7:B|1:A|1:4|1:B|1:C|2:B|13:C|3:E|4:F|2:C|1:6|1:7|2:F|2:E
47:F|24:C|1:A|1:9|2:2|2:3|1:4|1:A|8:B|1:4|2:B|14:C|5:E|3:F|2:C|1:7|1:3|4:F
40:F|30:C|2:A|2:9|1:2|2:3|1:4|2:A|7:B|1:4|3:B|7:C|1:D|4:C|5:D|4:F|2:C|1:7|1:3|4:F
47:F|24:C|2:A|1:7|2:2|1:3|1:4|2:A|7:B|1:5|1:B|1:C|1:B|12:C|4:E|5:F|2:C|1:3|1:8|4:F
40:F|29:C|4:A|1:9|3:2|1:4|5:A|4:B|1:8|2:B|1:A|7:C|3:D|2:C|4:D|2:C|3:F|2:C|2:8|4:F
47:F|25:C|1:A|1:9|3:2|1:4|4:A|5:B|1:8|1:B|1:C|1:A|14:C|1:E|6:F|2:C|2:8|4:F
40:F|29:C|4:A|2:9|2:2|1:3|1:8|6:A|2:B|1:8|2:B|1:8|2:B|6:C|3:D|2:C|3:D|3:C|2:F|2:C|2:8|4:F
47:F|25:C|1:A|1:9|1:7|2:2|1:3|5:A|4:B|1:A|2:B|1:8|12:C|1:D|1:C|2:E|6:F|1:C|2:A|4:F
40:F|29:C|5:A|1:4|1:2|1:1|1:3|1:8|1:5|1:8|5:A|1:B|1:A|2:B|1:4|2:B|5:C|2:D|3:C|3:D|1:C|1:D|3:C|2:F|1:C|2:A|4:F
45:F|26:C|3:A|1:9|1:2|1:1|1:3|1:5|1:8|6:A|1:B|1:A|2:B|1:4|1:B|12:C|3:D|6:F|1:C|2:A|4:F
47:F|25:C|2:A|1:9|1:2|1:1|1:2|1:8|1:A|1:8|4:A|2:B|1:A|2:B|1:4|1:B|13:C|1:F|1:E|6:F|1:C|1:8|1:C|4:F
40:F|28:C|6:A|1:9|1:6|1:1|1:2|1:8|3:5|1:8|5:A|1:B|1:A|1:8|3:B|20:C|1:8|5:F
40:F|27:C|1:A|1:C|5:A|1:9|1:6|1:1|1:2|1:4|2:5|1:8|6:A|1:B|1:4|1:A|2:B|19:C|1:F|1:C|1:A|5:F
48:F|24:C|2:A|1:9|1:7|1:1|1:2|1:4|1:5|1:8|6:A|2:B|1:4|2:B|13:C|8:F|2:C|5:F
41:F|28:C|5:A|1:8|1:7|1:1|1:2|1:4|1:5|4:8|4:A|1:8|1:4|3:B|22:C|5:F
40:F|28:C|6:A|1:8|1:7|2:1|1:4|2:8|1:5|1:8|1:5|4:A|1:5|1:4|6:B|19:C|5:F
40:F|28:C|6:A|1:8|1:7|1:2|1:1|1:4|1:8|2:5|1:8|1:5|4:A|1:4|1:3|6:B|19:C|5:F
40:F|29:C|5:A|1:8|1:7|1:2|1:1|3:4|3:5|1:8|2:A|1:5|1:4|1:2|6:B|17:C|1:F|1:C|5:F
43:F|28:C|4:A|1:9|2:1|2:4|4:5|2:8|1:5|1:8|1:4|1:2|6:B|16:C|2:F|1:C|5:F
41:F|29:C|4:A|1:8|1:9|1:2|1:1|3:4|4:5|2:8|2:4|1:2|1:A|4:B|18:C|1:F|1:C|5:F
41:F|28:C|5:A|1:8|1:9|1:2|1:1|3:4|5:5|1:8|1:4|1:3|1:2|1:5|5:B|19:C|5:F
40:F|29:C|5:A|1:8|1:9|1:2|1:1|3:4|2:5|1:4|1:5|2:8|1:4|2:2|1:4|1:A|4:B|19:C|5:F
40:F|26:C|8:A|1:8|1:9|1:2|1:1|1:3|4:4|1:5|1:8|1:5|2:4|1:2|1:3|1:4|4:A|1:B|19:C|5:F
40:F|26:C|8:A|1:8|1:4|2:1|1:3|4:4|3:5|1:4|1:3|1:1|1:3|1:4|4:A|1:B|19:C|5:F
40:F|26:C|8:A|1:8|1:4|2:1|1:3|4:4|1:5|2:4|2:3|1:1|1:3|1:4|1:8|3:A|20:C|5:F
40:F|26:C|8:A|1:8|1:3|2:1|1:3|3:4|1:5|3:4|1:3|1:2|1:1|1:3|1:4|1:8|3:A|20:C|5:F
41:F|25:C|8:A|1:8|1:3|1:1|1:2|1:3|7:4|1:3|2:2|1:3|1:5|3:A|21:C|5:F
41:F|26:C|6:A|2:8|1:3|1:1|1:2|7:4|1:3|1:2|1:1|1:2|1:4|1:8|4:A|20:C|5:F
40:F|26:C|7:A|1:8|1:4|1:6|1:1|1:2|7:4|1:3|1:2|1:1|1:2|1:4|1:5|3:A|21:C|5:F
40:F|26:C|7:A|1:8|1:4|1:2|1:1|1:2|6:4|2:3|1:2|1:1|1:3|1:4|1:8|3:A|8:C|1:E|10:C|1:F|1:C|5:F
40:F|25:C|8:A|1:8|1:4|1:2|1:1|1:3|6:4|1:3|1:2|2:1|1:3|1:4|1:8|3:A|7:C|1:E|1:C|1:E|10:C|6:F
40:F|25:C|8:A|1:8|1:4|1:2|1:1|1:3|5:4|2:3|1:2|1:1|1:2|1:3|1:4|4:A|8:C|1:E|11:C|6:F
21:F|44:C|7:A|2:8|1:3|1:2|1:1|2:3|3:4|2:3|2:2|1:1|1:2|1:3|1:4|4:A|5:C|1:D|3:C|1:E|9:C|7:F
38:F|26:C|7:A|2:8|1:4|1:3|1:2|1:1|3:3|1:4|3:3|1:2|2:1|1:2|1:3|1:8|3:A|5:C|2:D|4:C|1:E|10:C|5:F
39:F|26:C|7:A|1:8|1:4|1:3|2:1|7:3|1:2|1:1|1:2|2:3|1:8|3:A|5:C|2:D|14:C|6:F
16:F|48:C|7:A|2:8|1:4|1:6|2:1|1:3|1:4|4:3|2:2|1:1|1:2|2:3|1:8|3:A|6:C|1:D|13:C|7:F
17:F|45:C|8:A|2:8|1:4|1:3|3:2|2:3|1:4|2:3|2:2|2:1|1:2|1:3|1:4|1:8|4:A|6:C|2:D|14:C|4:F
38:F|25:C|8:A|1:5|1:4|1:3|1:2|1:1|5:3|3:2|2:1|1:2|1:3|1:8|4:A|5:C|2:D|4:C|1:D|8:C|7:F
14:F|49:C|7:A|1:8|2:4|1:3|2:2|6:3|1:2|2:1|1:2|1:6|1:3|1:8|3:A|6:C|2:D|4:C|1:E|8:C|7:F
12:F|50:C|8:A|1:8|1:4|1:3|1:2|2:1|4:3|3:2|2:1|1:2|1:3|1:9|1:8|3:A|7:C|2:D|3:C|1:E|8:C|7:F
12:F|50:C|7:A|1:8|1:5|1:4|1:3|3:2|5:3|1:2|3:1|1:2|1:3|2:8|2:A|8:C|1:E|12:C|8:F
12:F|49:C|7:A|2:8|1:5|1:4|1:3|3:2|3:3|3:2|2:1|1:2|1:6|1:3|1:8|3:A|6:C|5:D|2:C|2:E|6:C|8:F
10:F|52:C|6:A|2:8|1:4|1:3|2:2|1:1|5:3|1:2|3:1|1:2|1:3|1:9|1:8|3:A|7:C|1:D|1:C|1:E|2:C|1:E|8:C|8:F
9:F|52:C|1:B|5:A|2:8|1:5|1:4|1:3|3:2|3:3|3:2|3:1|1:6|1:3|2:8|3:A|6:C|2:D|3:C|1:D|8:C|9:F
9:F|49:C|1:B|1:C|1:B|6:A|2:8|1:5|1:4|1:3|3:2|2:3|3:2|3:1|1:2|1:6|1:3|1:8|4:A|7:C|3:D|1:C|2:D|1:E|7:C|8:F
8:F|49:C|1:B|2:C|7:A|1:8|1:5|1:4|1:3|3:2|4:3|2:2|3:1|1:6|1:7|1:9|1:8|3:A|7:C|2:D|3:C|1:D|2:E|6:C|9:F
7:F|50:C|2:B|6:A|3:8|2:4|2:3|1:2|1:1|3:3|2:2|3:1|1:2|1:6|1:9|2:8|2:A|1:C|1:A|7:C|2:D|14:C|6:F
7:F|49:C|2:B|8:A|1:8|1:5|2:4|1:3|3:2|1:3|1:2|1:3|2:2|3:1|1:6|1:3|1:9|1:8|4:A|6:C|2:D|1:E|3:C|1:D|7:C|1:E|9:F
6:F|49:C|2:B|1:C|6:A|3:8|1:5|1:4|1:3|1:6|1:2|1:1|5:2|3:1|1:2|1:6|1:9|2:8|4:A|11:C|2:D|7:C|10:F
5:F|50:C|1:A|1:B|8:A|1:8|1:5|2:4|1:3|3:2|2:3|2:2|4:1|1:6|1:3|1:9|1:8|4:A|7:C|1:D|4:C|2:D|6:C|11:F
52:C|3:A|1:B|7:A|3:8|2:4|2:3|3:2|1:3|3:2|3:1|1:2|1:6|2:9|2:8|3:A|9:C|1:D|2:C|2:D|1:E|8:C|8:F
51:C|12:A|2:8|1:5|1:4|2:3|2:2|1:1|4:2|4:1|1:6|1:7|1:9|2:8|4:A|11:C|3:D|6:C|1:E|1:C|9:F
51:C|4:B|7:A|2:8|1:5|2:4|2:3|3:2|1:3|3:2|3:1|1:2|1:6|2:9|1:8|4:A|8:C|2:D|1:E|2:D|7:C|2:E|10:F
51:C|3:B|7:A|3:8|1:5|2:4|1:3|2:2|1:1|4:2|4:1|1:6|2:9|2:8|4:A|7:C|1:D|3:C|2:D|1:E|5:C|3:E|10:F
51:C|2:B|8:A|2:8|1:5|2:4|2:3|1:6|5:2|4:1|1:6|1:7|1:9|2:8|4:A|8:C|2:D|1:C|4:D|5:C|3:E|10:F
50:C|2:B|8:A|2:8|1:5|3:4|1:3|1:6|1:2|1:1|4:2|3:1|1:2|1:7|2:9|2:8|4:A|8:C|2:D|2:E|3:D|1:E|3:C|4:E|10:F
49:C|2:B|9:A|3:8|1:4|3:3|1:6|5:2|4:1|1:6|1:7|2:9|2:8|4:A|7:C|2:D|1:C|2:D|1:E|3:D|3:C|4:E|10:F
48:C|3:B|8:A|2:8|2:5|1:4|2:3|1:6|1:2|1:1|4:2|3:1|1:6|1:7|2:9|2:8|4:A|8:C|1:E|1:D|1:C|3:D|1:E|5:C|1:F|3:E|10:F
47:C|3:B|9:A|2:8|1:5|1:4|3:3|6:2|3:1|1:2|1:7|2:9|2:8|4:A|1:C|1:A|7:C|2:E|5:D|4:C|2:E|1:F|1:E|11:F
43:C|6:B|7:A|3:8|1:5|3:4|2:3|2:2|1:1|3:2|4:1|1:6|1:7|2:9|2:8|5:A|5:C|1:D|2:C|1:D|1:E|5:D|1:E|2:C|4:E|12:F
46:C|2:B|8:A|3:8|3:4|2:3|1:6|1:2|1:1|3:2|4:1|1:6|1:7|2:9|2:8|5:A|7:C|2:D|1:C|5:D|1:E|1:D|2:C|4:E|12:F
40:C|5:B|9:A|5:8|2:4|2:3|7:2|3:1|1:2|1:7|3:9|3:8|3:A|1:C|1:A|7:C|7:D|1:E|2:C|1:E|1:C|4:E|11:F
44:C|2:B|9:A|2:8|1:5|2:4|3:3|1:6|1:2|1:1|3:2|3:1|1:2|2:7|2:9|3:8|5:A|6:C|2:D|1:C|1:E|1:D|1:E|2:D|1:E|1:D|2:C|6:E|11:F
41:C|1:A|2:B|9:A|4:8|2:4|3:3|1:6|2:2|2:1|1:2|3:1|1:2|1:6|1:7|3:9|2:8|4:A|1:C|1:A|7:C|2:D|2:C|4:D|6:E|1:F|2:E|11:F
37:C|6:B|1:A|1:B|7:A|3:8|4:4|2:3|1:2|1:6|1:2|2:1|1:2|4:1|1:6|1:7|3:9|3:8|5:A|7:C|2:D|1:C|6:D|1:E|3:C|3:E|1:F|1:E|11:F
41:C|2:B|2:A|1:B|5:A|4:8|3:4|3:3|1:6|1:2|2:1|2:2|3:1|1:6|1:7|3:9|3:8|3:A|1:C|1:A|8:C|1:D|2:C|1:E|1:D|1:E|2:D|9:E|12:F
39:C|2:B|9:A|4:8|3:4|3:3|2:2|2:1|2:2|3:1|1:6|1:7|3:9|3:8|5:A|7:C|1:D|2:C|1:D|1:C|3:D|1:E|1:D|1:E|4:C|4:E|12:F
32:C|7:B|3:A|1:B|6:A|4:8|3:4|3:3|1:6|2:2|1:1|2:2|3:1|1:2|1:7|1:3|2:9|3:8|4:A|10:C|2:D|1:E|1:D|1:E|1:D|1:E|1:D|9:E|1:F|1:E|11:F
31:C|7:B|9:A|4:8|4:4|3:3|1:6|2:2|1:1|2:2|3:1|1:2|1:6|1:7|2:9|5:8|4:A|8:C|2:D|1:C|1:D|1:C|1:D|1:E|1:D|1:E|1:D|3:E|1:C|2:E|1:F|1:E|13:F
31:C|5:B|9:A|6:8|3:4|4:3|2:2|1:1|2:2|4:1|1:6|1:7|2:9|5:8|4:A|8:C|2:D|1:C|1:D|1:C|1:D|1:E|1:D|1:E|1:D|2:E|1:C|2:E|1:F|2:E|1:F|1:E|12:F
34:C|3:B|9:A|4:8|1:5|2:4|3:3|1:2|1:6|1:2|2:1|1:2|3:1|1:2|2:7|3:9|2:8|6:A|6:C|4:D|1:C|3:D|1:E|1:D|1:E|1:D|4:E|1:F|2:E|1:F|2:E|13:F
30:C|1:B|1:C|5:B|8:A|4:8|3:4|3:3|1:2|1:6|1:2|1:1|2:2|3:1|1:2|1:6|1:7|3:9|3:8|6:A|8:C|1:E|1:D|1:C|1:D|1:E|2:D|1:E|1:D|1:E|1:D|2:C|2:E|1:F|2:E|1:F|1:E|13:F
27:C|4:B|2:A|1:B|9:A|4:8|1:5|3:4|3:3|3:2|2:1|1:2|3:1|1:2|1:6|1:7|3:9|5:8|5:A|7:C|2:D|2:E|1:C|4:D|1:E|1:D|2:E|1:C|1:E|1:F|1:E|1:F|2:E|1:F|1:E|12:F
26:C|5:B|11:A|4:8|1:5|2:4|4:3|3:2|2:1|1:2|3:1|1:2|1:6|1:7|3:9|5:8|5:A|7:C|1:D|1:C|1:D|2:C|4:D|1:E|1:D|1:E|1:D|4:E|1:F|1:E|1:F|1:E|14:F
24:C|6:B|11:A|3:8|1:5|3:4|4:3|1:6|2:2|2:1|1:2|3:1|1:2|2:7|3:9|5:8|6:A|6:C|3:D|1:E|1:C|1:D|1:E|1:D|1:E|2:D|1:E|1:D|6:E|1:F|1:E|1:F|1:E|13:F
22:C|6:B|11:A|4:8|1:5|3:4|4:3|1:6|2:2|2:1|1:2|3:1|1:2|2:7|3:9|5:8|6:A|7:C|1:D|1:E|1:D|2:E|2:D|1:E|1:D|1:E|2:D|2:E|1:F|1:E|1:F|1:E|1:F|1:E|1:F|1:E|14:F
19:C|1:B|1:C|3:B|14:A|4:8|1:5|3:4|4:3|1:6|1:2|2:1|1:2|4:1|1:2|2:7|3:9|5:8|6:A|7:C|1:D|1:C|1:D|1:C|2:D|1:E|1:D|2:E|1:D|5:E|1:F|1:E|1:F|1:E|1:F|1:E|1:F|1:E|13:F
19:C|3:B|14:A|4:8|1:5|1:8|2:4|5:3|1:6|1:2|7:1|1:6|2:7|3:9|4:8|7:A|8:C|1:D|1:E|2:D|2:E|1:D|4:E|1:D|3:E|1:F|1:E|1:F|1:E|1:F|1:E|1:F|1:E|14:F
16:C|1:B|2:C|1:A|1:B|13:A|5:8|1:5|4:4|4:3|2:2|7:1|2:6|3:9|6:8|7:A|8:C|1:D|1:E|3:D|1:E|2:D|1:E|1:D|6:E|1:F|1:E|1:F|1:E|1:F|1:E|15:F
16:C|2:B|3:A|1:B|12:A|5:8|3:4|4:3|1:6|2:2|7:1|1:6|1:7|3:9|6:8|6:A|9:C|1:E|2:D|2:E|2:D|2:E|1:D|5:E|1:F|2:E|1:F|1:E|1:F|1:E|1:F|1:E|14:F
13:C|2:B|19:A|3:8|3:4|1:3|1:4|3:3|3:2|7:1|1:6|1:7|3:9|5:8|6:A|12:C|3:D|2:E|2:D|6:E|1:F|1:E|1:F|2:E|1:F|1:E|1:F|1:E|15:F
13:C|1:B|1:A|1:B|14:A|1:8|1:A|3:8|2:5|3:4|3:3|1:2|1:6|2:2|6:1|1:2|2:7|3:9|6:8|6:A|8:C|1:D|1:C|3:D|1:E|2:D|2:E|1:D|6:E|2:F|1:E|1:F|3:E|17:F
7:C|1:D|5:C|1:A|1:B|15:A|4:8|4:4|4:3|4:2|6:1|1:6|1:7|3:9|5:8|7:A|7:C|1:D|4:C|4:D|1:E|1:D|8:E|1:F|1:E|2:F|1:E|1:F|2:E|17:F
13:C|16:A|5:8|3:4|3:3|4:2|7:1|2:7|3:9|5:8|7:A|1:C|1:A|11:C|2:D|1:E|1:C|10:E|2:F|1:E|2:F|1:E|19:F
12:C|14:A|1:8|1:A|2:8|1:5|1:8|3:4|4:3|4:2|6:1|1:2|1:7|4:9|6:8|6:A|1:C|1:A|11:C|2:D|1:E|2:D|9:E|2:F|1:E|23:F
10:C|1:A|1:C|1:B|13:A|4:8|4:4|4:3|3:2|7:1|1:2|1:7|3:9|7:8|6:A|13:C|4:D|12:E|2:F|1:E|4:F|1:E|17:F
11:C|11:A|7:8|4:4|3:3|3:2|7:1|1:2|1:6|3:9|6:8|8:A|15:C|13:E|1:F|2:E|2:F|1:E|21:F
9:C|11:A|6:8|4:4|4:3|4:2|6:1|1:2|1:6|1:7|3:9|6:8|6:A|1:C|1:A|1:C|1:A|13:C|1:D|13:E|2:F|2:E|2:F|1:E|20:F
6:C|1:A|1:C|1:A|1:C|6:A|1:8|2:A|5:8|1:5|3:4|5:3|1:6|2:2|6:1|2:2|1:7|3:9|6:8|8:A|3:C|1:A|8:C|4:D|16:E|2:F|2:E|2:F|1:E|19:F
10:C|6:A|1:8|2:A|1:5|1:8|1:5|4:4|4:3|4:2|7:1|1:2|1:6|3:9|6:8|9:A|1:C|1:A|11:C|3:D|15:E|1:F|2:E|2:F|2:E|21:F
10:C|5:A|4:8|1:5|3:4|1:3|1:4|3:3|4:2|6:1|2:2|1:6|1:3|2:9|7:8|10:A|13:C|2:D|14:E|1:F|1:E|2:F|2:E|2:F|2:E|20:F
7:C|7:A|1:8|1:5|1:4|1:8|1:5|1:3|1:4|3:3|1:2|1:3|3:2|7:1|2:2|1:6|1:3|2:9|6:8|1:A|1:8|10:A|14:C|1:D|14:E|3:F|1:E|2:F|2:E|23:F
13:A|1:8|1:5|4:4|3:3|5:2|6:1|2:2|1:6|2:3|1:4|1:9|7:8|7:A|1:C|1:A|18:C|1:D|15:E|2:F|2:E|2:F|2:E|22:F
12:A|1:5|3:4|2:3|1:2|1:3|3:2|7:1|3:2|3:3|1:4|1:9|5:8|11:A|18:C|2:D|17:E|1:F|1:E|4:F|1:E|22:F
10:A|1:8|1:4|4:3|3:2|7:1|3:2|1:6|3:3|2:4|7:8|10:A|11:C|1:D|9:C|15:E|7:F|2:E|23:F
10:3|1:6|2:2|9:1|5:2|2:3|1:4|1:3|2:4|7:8|10:A|15:C|2:D|5:C|17:E|3:F|1:E|27:F
3:F|1:C|1:A|1:4|1:3|1:2|1:6|4:2|4:3|2:2|6:3|1:4|1:3|3:4|6:8|11:A|14:C|1:D|3:C|3:D|3:C|19:E|2:F|2:E|26:F
8:F|1:C|1:B|3:5|2:3|3:4|1:3|2:4|1:3|4:4|1:5|4:8|14:A|16:C|3:D|2:C|5:D|14:E|2:F|4:E|1:F|3:E|25:F
7:F|1:C|4:B|1:5|1:4|1:8|3:4|1:8|2:4|1:5|5:8|17:A|14:C|3:D|1:C|3:D|1:C|3:D|15:E|4:F|4:E|1:F|2:E|25:F
6:F|1:C|7:B|1:A|1:8|1:5|6:8|18:A|15:C|3:D|1:C|2:D|1:C|5:D|15:E|6:F|3:E|28:F
5:F|3:C|7:B|24:A|15:C|3:D|1:C|10:D|14:E|8:F|2:E|28:F
4:F|5:C|7:B|13:A|1:C|1:A|2:C|3:A|4:C|1:A|11:C|6:D|1:C|8:D|14:E|39:F
4:F|7:C|6:B|8:A|4:C|3:A|1:C|1:A|3:C|2:A|11:C|9:D|1:C|6:D|15:E|39:F
3:F|9:C|4:B|1:A|2:C|5:A|1:C|2:A|2:C|2:A|3:C|1:A|9:C|1:D|3:C|1:D|1:C|15:D|16:E|39:F
2:F|17:C|1:A|26:C|16:D|19:E|39:F
4:F|41:C|1:D|1:C|8:D|1:C|5:D|15:E|5:F|8:E|31:F
5:F|2:C|1:F|25:C|1:D|2:C|1:D|7:C|1:D|1:C|1:D|1:C|5:D|1:C|2:D|1:C|4:D|15:E|5:F|6:E|33:F
10:F|21:C|2:D|12:C|1:D|1:C|1:D|4:C|2:D|1:C|2:D|1:C|2:D|17:E|4:F|5:E|34:F
10:F|38:C|1:D|1:C|1:D|2:C|2:D|1:C|2:D|1:C|13:E|2:F|4:E|3:F|5:E|34:F
10:F|39:C|1:D|1:C|1:D|2:C|2:D|1:F|2:E|1:F|10:E|5:F|4:E|2:F|4:E|35:F
10:F|42:C|1:D|1:C|1:F|1:D|1:E|1:F|5:E|1:F|2:E|1:F|1:E|8:F|3:E|3:F|2:E|36:F
10:F|43:C|1:E|1:F|1:C|2:E|1:F|4:E|2:F|1:E|2:F|1:E|9:F|2:E|40:F
10:F|41:C|1:D|2:F|1:E|2:F|1:E|4:F|1:E|6:F|1:E|2:F|1:E|6:F|1:E|40:F
10:F|40:C|2:F|1:E|2:F|1:E|2:F|1:E|11:F|1:E|2:F|1:E|46:F
10:F|40:C|70:F
11:F|36:C|73:F
12:F|34:C|74:F
]] }
  },
  wallpaper_k800_nightshot_anim_4 = {
    w = 120, h = 160,
    pal = {
    rgbm(0.7451, 0.4196, 0.5569, 1.00), -- 1
    rgbm(0.3451, 0.0863, 0.2039, 1.00), -- 2
    rgbm(0.2157, 0.0235, 0.1608, 1.00), -- 3
    rgbm(0.1294, 0.0275, 0.0980, 1.00), -- 4
    rgbm(0.0863, 0.0275, 0.0706, 1.00), -- 5
    rgbm(0.1137, 0.0000, 0.1451, 1.00), -- 6
    rgbm(0.0627, 0.0000, 0.0941, 1.00), -- 7
    rgbm(0.0627, 0.0000, 0.0627, 1.00), -- 8
    rgbm(0.0314, 0.0000, 0.1333, 1.00), -- 9
    rgbm(0.0314, 0.0000, 0.0314, 1.00), -- A
    rgbm(0.0314, 0.0000, 0.0000, 1.00), -- B
    rgbm(0.0078, 0.0000, 0.0078, 1.00), -- C
    rgbm(0.0039, 0.0000, 0.0078, 1.00), -- D
    rgbm(0.0000, 0.0000, 0.0039, 1.00), -- E
    rgbm(0.0000, 0.0000, 0.0000, 1.00), -- F
    },
    rle = { [[
75:F|1:A|9:F|3:C|32:F
75:F|2:B|8:F|4:C|31:F
76:F|1:A|7:F|6:C|30:F
77:F|1:8|6:F|6:C|30:F
77:F|1:8|1:C|5:F|6:C|30:F
78:F|1:4|5:F|6:C|30:F
78:F|1:5|5:F|6:C|30:F
79:F|1:4|4:F|7:C|29:F
79:F|1:8|1:C|3:F|7:C|29:F
80:F|1:3|3:F|7:C|29:F
80:F|1:8|1:C|2:F|7:C|29:F
76:F|1:E|3:F|1:C|1:2|2:F|7:C|29:F
76:F|1:E|1:F|1:E|2:F|1:5|1:C|1:F|2:C|2:B|4:C|28:F
76:F|4:E|1:F|1:C|1:3|1:F|1:C|3:B|3:C|1:F|1:C|27:F
76:F|5:E|1:F|1:3|1:A|1:C|5:B|2:C|28:F
76:F|6:E|1:F|1:4|6:B|1:C|1:F|1:C|27:F
75:F|1:E|1:F|2:E|2:C|1:E|1:F|1:2|6:B|2:C|1:F|1:C|26:F
76:F|3:E|3:C|1:E|1:8|1:4|1:B|1:8|4:B|1:F|1:C|27:F
77:F|2:E|5:C|1:2|1:8|1:B|1:8|2:B|2:C|1:F|1:C|26:F
76:F|2:E|1:C|1:E|3:C|1:A|1:2|1:4|1:5|2:8|2:B|1:F|1:C|1:F|1:C|25:F
54:F|24:C|1:E|2:D|2:C|1:A|1:7|1:2|1:4|1:5|2:8|1:B|1:C|1:F|2:C|25:F
55:F|23:C|1:E|3:D|3:A|1:2|1:4|2:5|1:8|1:B|5:C|24:F
52:F|26:C|1:D|1:E|1:D|2:C|2:A|1:2|1:3|1:4|2:5|1:B|2:C|1:F|1:C|25:F
53:F|25:C|2:D|2:C|2:A|1:8|1:6|1:2|1:4|2:5|2:B|4:C|24:F
56:F|24:C|1:D|1:B|1:C|2:A|1:4|1:2|1:3|2:5|1:8|5:C|24:F
49:F|30:C|1:D|2:C|1:A|1:C|2:8|1:2|2:3|1:4|2:B|5:C|23:F
57:F|23:C|1:D|1:B|1:C|2:A|1:4|2:2|1:3|1:4|1:5|2:B|4:C|23:F
48:F|34:C|1:A|1:C|1:8|1:A|1:4|1:2|1:3|1:4|1:5|2:B|5:C|22:F
52:F|29:C|1:B|1:C|2:A|1:5|1:4|2:2|1:3|1:4|1:A|2:B|3:C|23:F
47:F|32:C|1:D|2:C|1:A|1:C|1:A|1:5|1:4|3:2|1:4|1:A|2:B|3:C|23:F
27:F|54:C|1:B|1:C|2:A|1:8|1:4|3:2|1:4|1:8|1:A|2:B|4:C|21:F
46:F|36:C|3:A|1:8|1:4|1:3|1:1|1:2|1:3|2:A|1:B|5:C|21:F
46:F|36:C|1:A|1:C|1:A|1:8|1:4|1:3|1:1|1:2|1:3|2:8|1:B|4:C|22:F
25:F|58:C|3:A|2:4|1:1|1:2|1:3|1:5|1:A|3:B|2:C|22:F
45:F|34:C|1:D|2:C|1:B|3:A|1:5|1:4|1:2|1:1|1:2|1:8|2:A|2:B|4:C|20:F
23:F|54:C|2:D|3:C|1:A|1:B|1:A|1:8|2:4|1:2|1:1|1:2|1:4|1:8|2:A|5:C|20:F
23:F|60:C|3:A|2:4|1:2|1:1|1:2|1:4|1:5|2:A|5:C|20:F
44:F|35:C|1:D|3:C|3:A|1:5|1:4|1:2|1:1|1:2|1:4|1:5|2:A|1:B|4:C|20:F
22:F|55:C|2:D|4:C|3:A|1:5|1:4|1:2|2:1|1:3|1:5|2:A|1:B|4:C|20:F
20:F|57:C|2:D|4:C|2:A|2:8|1:4|1:3|2:1|1:4|1:5|1:8|2:A|4:C|20:F
6:F|1:E|1:F|2:E|2:C|10:F|55:C|2:D|4:C|3:A|1:8|1:4|1:3|2:1|1:6|1:4|1:8|2:A|1:B|3:C|20:F
5:F|1:E|1:F|1:E|2:C|1:D|4:C|29:F|35:C|2:D|2:C|3:A|1:5|1:4|1:3|2:1|1:3|1:4|1:8|2:A|4:C|20:F
5:F|1:E|3:C|2:D|1:C|1:D|2:C|9:F|54:C|1:D|1:C|1:D|1:C|4:A|1:5|1:4|1:3|2:1|1:3|1:4|1:5|2:A|1:B|3:C|20:F
4:F|4:C|2:D|3:C|1:D|3:C|4:F|56:C|2:D|4:C|2:A|1:8|1:5|1:4|1:3|2:1|1:2|1:4|1:5|1:8|2:A|3:C|20:F
3:F|1:E|1:C|2:E|2:D|9:C|1:F|58:C|2:D|3:C|3:A|2:8|1:4|1:3|2:1|1:2|1:4|1:5|1:8|1:A|4:C|1:E|19:F
1:F|1:C|3:E|1:C|2:D|69:C|2:D|3:C|4:A|1:8|1:4|1:3|2:1|1:2|1:4|1:5|1:8|2:A|2:C|2:E|19:F
1:C|1:F|2:C|1:E|2:D|7:C|1:A|61:C|2:D|4:C|4:A|1:5|1:4|1:3|2:1|1:2|1:4|1:5|1:8|2:A|3:C|1:E|19:F
1:C|1:F|2:C|2:D|6:C|1:A|3:C|2:D|58:C|3:D|3:C|4:A|1:5|1:4|1:3|2:1|1:2|2:4|1:8|2:A|3:C|2:E|18:F
1:F|3:C|1:D|4:C|3:A|6:C|1:D|56:C|4:D|4:C|2:A|1:8|1:5|1:4|1:3|2:1|1:2|2:4|1:8|2:A|3:C|1:F|1:E|18:F
1:F|3:C|1:D|3:C|8:A|60:C|2:D|5:C|2:A|1:8|1:5|1:4|1:3|2:1|1:2|2:4|1:8|2:A|3:C|1:E|19:F
9:C|8:A|1:C|1:A|57:C|2:D|4:C|3:A|1:8|1:5|1:4|1:3|2:1|1:2|2:4|1:8|2:A|2:C|3:E|18:F
2:C|2:D|5:C|6:A|1:C|4:A|56:C|2:D|4:C|3:A|1:8|1:5|1:4|1:2|2:1|1:2|2:4|1:8|2:A|2:C|1:D|2:E|18:F
2:C|1:D|6:C|12:A|54:C|3:D|4:C|3:A|1:8|1:5|1:4|1:2|2:1|1:2|2:4|1:8|2:A|3:C|2:E|18:F
9:C|13:A|10:C|1:D|42:C|3:D|4:C|3:A|1:8|1:5|1:4|1:2|2:1|1:2|2:4|1:8|1:A|3:C|2:E|19:F
9:C|14:A|52:C|3:D|4:C|3:A|1:8|1:5|1:4|1:2|2:1|1:2|1:3|1:4|1:8|2:A|2:C|3:E|18:F
8:C|6:A|1:C|9:A|51:C|3:D|4:C|3:A|1:8|1:5|1:4|1:2|2:1|1:2|1:3|1:4|3:A|2:C|4:E|17:F
8:C|4:A|2:C|11:A|50:C|2:D|5:C|3:A|1:8|1:4|1:3|1:2|2:1|1:2|1:3|1:4|1:8|2:A|2:C|4:E|17:F
6:C|19:A|5:C|2:D|49:C|3:A|2:8|1:4|1:3|1:2|2:1|1:2|1:6|1:4|1:8|1:A|3:C|4:E|17:F
1:E|5:C|19:A|56:C|3:A|1:8|1:5|1:4|1:3|1:2|2:1|1:2|1:3|1:4|2:A|3:C|4:E|17:F
1:E|13:C|12:A|3:C|1:D|44:C|3:D|4:C|3:A|1:8|1:5|1:4|1:2|3:1|1:2|1:4|1:7|2:A|3:C|4:E|17:F
1:E|14:C|12:A|47:C|2:D|5:C|3:A|1:8|1:5|1:4|1:2|3:1|1:2|2:4|2:A|3:C|4:E|17:F
1:E|6:C|2:A|6:C|13:A|1:D|52:C|3:A|1:8|1:4|1:3|1:2|3:1|1:2|2:4|2:A|3:C|4:E|17:F
1:E|14:C|13:A|52:C|4:A|1:5|1:4|1:3|1:2|3:1|1:2|1:4|1:8|2:A|3:C|4:E|17:F
17:C|10:A|1:B|45:C|2:D|5:C|3:A|1:8|1:5|1:4|1:3|1:2|3:1|1:3|1:4|1:8|2:A|3:C|4:E|17:F
15:C|10:A|1:C|1:A|1:B|45:C|1:D|6:C|3:A|1:8|1:5|1:4|2:2|3:1|1:3|1:4|1:8|1:A|4:C|4:E|17:F
1:C|1:D|11:C|11:A|3:C|2:B|1:C|3:A|46:C|4:A|1:8|1:5|1:4|1:2|3:1|1:2|1:3|1:4|1:8|1:A|4:C|4:E|17:F
15:C|1:A|3:C|5:A|4:C|2:B|43:C|2:D|4:C|4:A|1:8|1:4|1:3|1:2|3:1|1:2|2:4|1:8|1:A|4:C|4:E|17:F
4:C|1:A|14:C|4:A|6:C|2:B|47:C|4:A|1:8|1:5|1:4|1:3|1:2|3:1|1:2|1:4|1:7|2:A|4:C|4:E|17:F
78:C|4:A|1:8|1:5|1:4|1:3|1:2|3:1|1:2|1:4|1:7|2:A|4:C|4:E|17:F
1:C|2:D|25:C|1:D|42:C|3:D|4:C|4:A|1:8|1:5|1:4|2:2|3:1|1:2|1:4|1:8|2:A|4:C|4:E|17:F
7:C|1:A|20:C|1:D|48:C|4:A|1:8|1:5|1:4|1:3|1:2|4:1|1:3|1:4|1:8|2:A|4:C|4:E|17:F
1:E|1:C|1:D|25:C|2:D|40:C|3:D|5:C|3:A|1:8|1:5|1:4|1:3|1:2|3:1|1:2|1:3|1:7|2:A|4:C|6:E|16:F
1:D|7:C|2:A|17:C|3:D|46:C|5:A|1:8|1:5|1:4|1:3|1:2|3:1|1:2|1:3|1:7|2:A|4:C|5:E|17:F
1:E|8:C|2:A|17:C|2:D|47:C|3:A|2:8|1:5|1:3|2:2|3:1|1:2|1:6|1:8|2:A|4:C|5:E|17:F
2:D|8:C|1:A|17:C|3:D|45:C|4:A|1:8|1:5|1:4|1:3|1:2|3:1|2:2|1:6|1:8|2:A|4:C|5:E|17:F
2:E|2:C|1:D|22:C|4:D|37:C|1:D|7:C|4:A|1:8|1:5|1:4|1:3|1:2|3:1|1:2|1:3|1:4|2:A|5:C|5:E|17:F
2:D|8:C|2:A|11:C|1:D|1:C|4:D|46:C|4:A|2:8|1:5|1:4|2:2|3:1|1:2|1:3|1:6|2:A|3:C|1:D|5:E|18:F
1:D|10:C|2:A|9:C|7:D|45:C|5:A|1:8|1:5|1:4|1:3|1:2|3:1|2:2|1:6|1:7|2:A|4:C|5:E|18:F
2:C|2:E|2:C|1:D|15:C|5:D|41:C|1:D|5:C|5:A|1:8|1:5|1:4|1:3|1:2|3:1|1:2|1:3|1:6|1:7|1:A|5:C|5:E|18:F
1:C|2:D|20:C|6:D|44:C|5:A|2:8|2:4|2:2|3:1|1:2|1:3|1:6|1:7|1:A|4:C|6:E|18:F
1:C|2:D|16:C|1:D|3:C|7:D|43:C|5:A|1:8|1:5|1:4|1:3|1:2|3:1|1:2|1:3|2:6|1:8|1:A|4:C|6:E|18:F
2:C|3:D|13:C|14:D|38:C|1:A|1:C|5:A|2:8|1:5|1:4|1:3|1:2|3:1|1:2|1:3|1:6|1:7|1:A|5:C|5:E|19:F
3:C|3:E|2:C|1:D|10:C|12:D|33:C|1:D|7:C|5:A|2:8|1:4|1:3|1:2|3:1|2:2|2:6|1:7|1:A|5:C|5:E|19:F
2:C|2:D|18:C|3:D|2:C|5:D|38:C|6:A|2:8|1:5|1:4|1:3|1:2|3:1|1:2|1:3|2:6|1:8|1:A|5:C|4:E|20:F
2:C|1:D|1:C|2:D|17:C|6:D|41:C|6:A|1:8|1:5|2:4|2:2|3:1|1:2|1:3|1:6|1:7|1:8|1:A|4:C|6:E|19:F
2:C|2:D|1:C|2:D|16:C|2:D|44:C|5:A|3:8|1:5|1:4|1:3|1:2|3:1|1:2|1:3|2:6|1:7|2:A|4:C|5:E|20:F
3:C|3:F|10:C|4:D|46:C|1:A|2:B|5:A|2:8|1:5|2:4|1:3|1:2|3:1|1:2|1:3|1:6|1:7|1:8|2:A|3:C|6:E|20:F
9:C|1:D|8:C|1:D|2:C|1:D|40:C|1:D|2:C|4:B|4:A|3:8|1:5|1:4|1:3|1:2|3:1|1:2|1:3|2:6|1:7|1:8|1:A|4:C|6:E|20:F
20:C|2:D|40:C|1:B|1:C|4:B|5:A|3:8|2:4|1:3|1:2|3:1|1:2|1:3|2:6|1:7|2:A|4:C|6:E|20:F
61:C|4:B|1:A|1:B|6:A|1:5|1:8|1:5|1:4|1:3|1:2|3:1|2:2|2:6|1:7|1:8|2:A|3:C|6:E|21:F
8:C|1:D|6:C|1:D|43:C|5:B|1:A|1:B|6:A|2:8|1:5|2:4|1:3|1:2|3:1|1:2|1:3|1:6|2:7|3:A|2:C|7:E|21:F
8:C|1:D|50:C|5:B|1:A|1:B|6:A|2:8|1:5|1:4|1:3|1:2|3:1|1:2|1:3|2:6|1:7|3:A|4:C|6:E|21:F
62:C|4:B|5:A|1:8|2:5|2:4|2:2|3:1|1:2|2:6|2:7|3:A|3:C|6:E|22:F
57:C|8:B|5:A|1:8|1:5|1:8|1:5|1:4|1:3|1:2|3:1|1:2|1:3|2:6|1:7|1:8|2:A|4:C|6:E|22:F
56:C|4:B|2:A|2:B|6:A|1:8|1:4|1:5|2:4|2:2|3:1|1:2|2:6|2:7|3:A|3:C|6:E|23:F
56:C|7:B|5:A|2:8|3:5|1:4|1:3|1:2|3:1|1:2|1:3|1:6|2:7|1:8|3:A|2:C|1:D|6:E|23:F
55:C|7:B|5:A|3:8|1:4|1:5|1:4|1:3|1:2|3:1|1:2|1:3|2:6|1:7|1:8|3:A|3:C|1:D|5:E|24:F
54:C|7:B|5:A|3:8|1:5|3:4|1:3|1:2|3:1|1:2|3:6|1:7|1:8|2:A|4:C|1:D|4:E|25:F
53:C|7:B|5:A|4:8|3:4|1:3|1:2|3:1|1:2|1:3|2:6|1:7|1:8|3:A|4:C|1:D|2:E|1:F|2:E|24:F
52:C|7:B|5:A|4:8|3:4|1:3|2:2|2:1|1:2|1:3|3:6|1:7|1:8|2:A|6:C|3:E|26:F
49:C|6:B|1:A|1:B|6:A|3:8|1:5|1:4|1:3|1:4|2:3|1:2|3:1|1:2|3:6|1:7|1:8|3:A|4:C|2:D|4:E|25:F
48:C|9:B|5:A|3:8|2:5|3:4|1:3|1:2|3:1|1:2|1:3|2:6|2:7|3:A|4:C|3:D|3:E|26:F
44:C|2:B|1:C|6:B|7:A|1:8|1:A|2:8|1:5|2:4|1:3|1:4|1:3|2:2|2:1|1:2|1:3|3:6|1:7|1:8|4:A|3:C|3:D|3:E|26:F
46:C|8:B|5:A|5:8|1:5|1:4|1:3|1:4|1:3|2:2|3:1|1:2|3:6|1:7|1:8|4:A|4:C|1:D|1:C|3:E|27:F
43:C|3:B|1:C|5:B|7:A|3:8|2:5|2:4|2:3|2:2|3:1|1:2|1:3|2:6|2:7|5:A|3:C|1:D|1:C|1:D|1:F|2:E|27:F
45:C|3:B|10:A|2:8|3:5|2:4|2:3|2:2|3:1|1:2|1:3|3:6|1:7|1:8|5:A|6:C|2:E|28:F
44:C|5:B|8:A|3:8|2:5|2:4|2:3|2:2|3:1|1:2|1:3|3:6|1:7|1:8|5:A|4:C|1:D|2:C|2:E|28:F
39:C|7:B|9:A|4:8|1:5|3:4|1:3|2:2|1:3|1:2|3:1|1:2|3:6|1:7|2:8|4:A|8:C|1:D|29:F
42:C|2:B|11:A|3:8|2:5|3:4|2:2|1:3|1:2|3:1|1:2|3:6|2:7|6:A|8:C|1:D|29:F
41:C|2:B|11:A|3:8|2:5|3:4|2:2|1:3|1:2|3:1|1:2|1:3|2:6|2:7|2:8|4:A|10:C|29:F
32:C|9:B|1:A|1:B|8:A|4:8|3:5|2:4|2:3|1:2|1:3|1:2|3:1|1:2|1:3|2:6|3:7|4:A|11:C|30:F
31:C|7:B|12:A|4:8|3:5|2:4|2:3|1:2|1:3|1:2|3:1|1:2|1:3|2:6|3:7|1:8|5:A|8:C|1:D|5:C|26:F
31:C|7:B|12:A|3:8|2:5|3:4|2:3|1:2|2:3|3:1|1:2|1:3|3:6|1:7|2:8|5:A|13:C|28:F
37:C|2:B|11:A|3:8|2:5|3:4|1:3|2:2|1:3|3:1|1:2|1:3|3:6|2:7|7:A|9:C|32:F
34:C|3:B|11:A|3:8|3:5|3:4|1:3|3:2|3:1|1:2|1:3|3:6|2:7|1:8|6:A|14:C|28:F
28:C|5:B|2:A|1:B|9:A|5:8|2:5|3:4|2:3|3:2|3:1|1:2|1:3|3:6|3:7|1:8|5:A|5:C|1:D|8:C|29:F
26:C|6:B|12:A|5:8|2:5|4:4|4:2|3:1|1:2|1:3|3:6|2:7|2:8|6:A|4:C|1:D|1:C|1:D|6:C|30:F
1:C|1:B|22:C|1:B|1:C|5:B|13:A|4:8|2:5|3:4|1:3|4:2|3:1|1:2|1:3|3:6|2:7|2:8|5:A|6:C|1:D|2:C|2:D|3:C|31:F
2:B|21:C|8:B|11:A|5:8|2:5|3:4|1:3|4:2|3:1|1:2|1:3|3:6|2:7|1:8|8:A|4:C|5:D|1:E|2:C|32:F
1:B|22:C|6:B|12:A|3:8|4:5|3:4|1:3|4:2|3:1|1:2|1:3|3:6|2:7|1:8|7:A|5:C|2:D|1:C|3:D|2:E|33:F
20:C|7:B|1:A|1:B|10:A|5:8|2:5|4:4|1:3|4:2|3:1|1:2|1:3|2:6|1:9|3:7|1:8|7:A|5:C|4:D|1:C|2:E|1:F|1:C|1:F|2:C|29:F
19:C|4:B|1:A|3:B|10:A|5:8|3:5|4:4|1:3|3:2|4:1|1:2|1:3|2:6|3:7|2:8|6:A|6:C|4:D|2:C|1:E|7:C|28:F
17:C|7:B|1:A|1:B|9:A|6:8|3:5|4:4|4:2|3:1|1:2|1:3|3:6|3:7|2:8|6:A|7:C|2:D|2:C|1:D|9:C|28:F
17:C|4:B|1:A|1:B|11:A|5:8|3:5|4:4|1:3|4:2|3:1|1:2|1:3|4:6|1:7|3:8|7:A|2:C|1:A|4:C|1:D|2:C|1:D|9:C|29:F
2:C|1:D|11:C|2:B|1:C|1:A|2:B|14:A|4:8|3:5|3:4|2:3|3:2|4:1|1:2|1:3|2:6|1:9|3:7|10:A|5:C|2:D|14:C|28:F
13:C|3:B|1:C|4:A|1:B|10:A|4:8|3:5|4:4|2:3|2:2|4:1|1:2|1:3|3:6|1:9|3:7|1:8|7:A|2:C|1:A|4:C|1:D|5:C|1:D|10:C|28:F
13:C|1:B|2:A|1:C|1:A|2:B|9:A|1:8|1:A|3:8|4:5|3:4|2:3|3:2|4:1|1:2|1:3|4:6|3:7|2:8|7:A|1:C|2:A|11:C|2:D|8:C|28:F
13:C|3:A|1:C|2:A|1:B|8:A|4:8|4:5|4:4|2:3|2:2|4:1|2:2|4:6|3:7|2:8|10:A|3:C|1:B|7:C|2:D|1:C|2:D|7:C|28:F
13:C|14:A|4:8|3:5|4:4|2:3|2:2|5:1|1:2|1:3|3:6|1:9|3:7|2:8|10:A|3:C|1:B|7:C|3:D|10:C|28:F
13:C|11:A|1:8|1:A|3:8|1:5|1:8|1:5|4:4|2:3|3:2|4:1|2:2|3:6|1:9|3:7|2:8|12:A|3:C|1:A|7:C|2:D|1:C|1:D|2:C|1:D|6:C|28:F
13:C|11:A|1:8|1:A|2:8|2:5|4:4|3:3|3:2|3:1|2:2|1:3|2:6|4:7|3:8|12:A|2:C|2:A|7:C|4:D|1:C|2:D|7:C|28:F
12:C|10:A|1:8|1:A|2:8|3:5|3:4|2:3|4:2|3:1|2:2|1:3|2:6|1:9|5:7|1:8|13:A|12:C|7:D|6:C|29:F
8:C|2:A|2:C|9:A|3:8|3:5|4:4|1:3|3:2|4:1|2:2|1:3|1:6|1:4|1:6|1:9|4:7|2:8|13:A|3:C|1:A|8:C|5:D|3:C|1:D|4:C|30:F
6:C|4:A|2:C|6:A|5:8|1:5|4:4|3:3|2:2|4:1|2:2|2:3|1:4|1:6|4:7|1:8|1:7|1:8|12:A|1:C|1:A|1:C|1:A|1:C|1:A|8:C|3:D|10:C|31:F
3:C|14:A|4:8|1:5|4:4|2:3|3:2|3:1|3:2|1:3|2:4|1:7|1:6|4:7|3:8|12:A|3:C|1:A|10:C|1:D|12:C|32:F
3:B|11:A|1:8|1:A|1:8|2:5|1:8|1:5|3:4|2:3|2:2|3:1|3:2|2:3|2:4|1:6|2:7|1:8|1:7|3:8|15:A|1:C|1:A|2:C|1:A|23:C|31:F
1:A|1:B|11:A|2:8|4:5|2:4|2:3|2:2|3:1|3:2|2:3|3:4|1:6|4:7|1:8|17:A|29:C|32:F
12:A|1:8|1:5|4:4|1:3|3:2|3:1|2:2|3:3|4:4|4:7|1:8|1:A|1:8|13:A|1:C|1:A|31:C|33:F
2:5|9:4|2:3|9:2|2:3|8:4|1:7|1:8|1:7|1:8|17:A|27:C|1:D|5:C|34:F
5:C|1:8|1:5|8:4|1:7|2:4|1:3|2:4|8:5|1:8|1:A|2:8|13:A|1:C|5:A|33:C|35:F
11:C|1:B|1:8|1:4|1:5|2:8|1:5|10:8|22:A|29:C|2:D|2:C|37:F
10:C|3:B|3:A|1:8|3:A|2:8|2:A|1:8|18:A|1:C|2:A|1:C|2:A|20:C|1:D|10:C|1:D|2:C|3:F|1:C|33:F
9:C|5:B|1:A|1:B|3:A|1:B|21:A|3:C|2:A|23:C|5:D|8:C|1:E|37:F
8:C|3:B|1:C|1:B|2:A|2:B|13:A|1:C|8:A|29:C|2:D|1:C|2:D|5:C|2:D|1:C|1:E|38:F
2:C|5:D|5:C|1:B|2:A|2:B|10:A|1:C|2:A|1:C|6:A|33:C|1:D|7:C|1:D|1:C|40:F
1:D|2:C|3:D|7:C|2:B|2:C|1:B|1:A|2:C|2:A|1:C|1:A|1:C|1:A|1:C|2:A|1:C|3:A|1:C|1:A|32:C|3:D|6:C|1:D|1:C|1:E|1:C|1:E|38:F
5:D|8:C|1:B|10:C|1:A|1:C|1:A|1:C|1:A|3:C|1:A|36:C|2:D|2:C|1:D|1:C|2:D|1:C|3:E|39:F
5:D|1:C|4:D|19:C|3:A|30:C|1:D|7:C|1:D|1:C|2:D|3:C|2:E|41:F
9:D|1:C|1:D|5:C|1:D|10:C|3:A|31:C|1:D|6:C|2:D|3:C|1:D|1:C|3:E|42:F
7:D|1:C|4:D|4:C|1:D|7:C|1:A|3:C|2:A|31:C|1:D|2:C|1:D|4:C|2:D|3:C|3:E|43:F
1:C|11:D|10:C|1:A|1:C|1:A|3:C|1:A|31:C|2:D|1:C|3:D|2:C|2:E|1:D|1:C|3:E|45:F
4:C|8:D|10:C|1:A|1:C|1:A|3:C|1:A|30:C|3:D|2:C|1:D|2:C|1:E|1:C|5:E|46:F
5:C|2:D|1:C|1:D|47:C|4:D|1:C|2:D|3:E|1:C|1:E|1:C|4:E|47:F
8:C|4:D|4:C|1:D|40:C|1:D|1:C|2:E|1:C|2:D|2:C|1:F|1:E|52:F
5:C|2:E|5:D|4:C|1:D|39:C|1:E|2:C|4:E|2:C|3:F|1:C|51:F
16:C|1:D|9:C|1:D|10:C|1:D|7:C|1:D|1:C|1:D|1:C|1:D|4:C|1:E|2:C|1:E|2:C|4:E|2:F|1:C|53:F
5:E|1:C|3:E|14:C|20:D|3:C|1:D|1:C|1:D|1:C|3:E|2:C|1:E|2:C|1:E|1:C|5:E|55:F
12:E|1:D|9:C|24:D|1:C|1:D|1:C|1:E|1:C|2:E|3:C|1:E|2:C|5:E|56:F
13:E|2:D|2:E|4:C|9:D|1:E|12:D|1:E|2:D|5:E|1:C|2:E|1:C|1:E|2:C|3:E|59:F
1:F|17:E|1:D|1:C|4:E|1:D|1:E|1:D|1:E|2:D|1:E|9:D|4:E|2:D|4:E|1:C|1:E|1:C|2:E|1:C|5:E|59:F
]] }
  },
  wallpaper_k800_nightshot_anim_5 = {
    w = 120, h = 160,
    pal = {
    rgbm(0.5608, 0.2510, 0.4431, 1.00), -- 1
    rgbm(0.1412, 0.0392, 0.1020, 1.00), -- 2
    rgbm(0.2039, 0.0078, 0.2196, 1.00), -- 3
    rgbm(0.0902, 0.0039, 0.1922, 1.00), -- 4
    rgbm(0.1843, 0.0000, 0.2392, 1.00), -- 5
    rgbm(0.0784, 0.0000, 0.1412, 1.00), -- 6
    rgbm(0.0627, 0.0000, 0.0941, 1.00), -- 7
    rgbm(0.0627, 0.0000, 0.0627, 1.00), -- 8
    rgbm(0.0314, 0.0000, 0.1333, 1.00), -- 9
    rgbm(0.0314, 0.0000, 0.0314, 1.00), -- A
    rgbm(0.0314, 0.0000, 0.0000, 1.00), -- B
    rgbm(0.0078, 0.0000, 0.0078, 1.00), -- C
    rgbm(0.0039, 0.0000, 0.0078, 1.00), -- D
    rgbm(0.0000, 0.0000, 0.0039, 1.00), -- E
    rgbm(0.0000, 0.0000, 0.0000, 1.00), -- F
    },
    rle = { [[
1:8|42:A|2:8|2:7|4:6|1:7|1:8|4:A|2:C|2:A|6:C|2:B|3:A|1:8|1:2|2:1|1:3|3:2|2:8|4:B|1:C|1:B|22:C|1:D|9:C
2:8|41:A|2:8|2:7|4:6|1:7|1:8|4:A|3:C|1:A|6:C|2:B|3:A|1:8|1:6|1:5|2:1|1:3|3:2|2:8|5:B|1:A|31:C
43:A|2:8|2:7|4:6|1:7|1:8|3:A|6:C|4:A|3:B|3:A|2:8|1:2|1:3|2:1|1:3|3:2|2:8|3:B|2:A|31:C
2:8|41:A|2:8|2:7|4:6|1:7|1:8|4:A|6:C|2:A|4:B|3:A|2:8|1:6|1:2|2:1|1:3|4:2|2:8|1:B|5:A|25:C|1:A|2:C|1:F
3:8|40:A|2:8|2:7|1:6|1:4|2:6|2:7|5:A|6:C|1:A|1:B|1:A|3:B|2:A|3:8|1:2|1:3|2:1|1:3|3:2|2:8|7:A|23:C|1:A|2:C|2:F
5:8|38:A|2:8|2:7|1:6|1:4|2:6|2:7|4:A|9:C|1:B|2:C|2:B|2:A|2:8|1:6|1:2|3:1|1:3|3:2|2:8|6:A|22:C|1:A|2:C|3:F
6:8|37:A|1:8|3:7|1:6|1:4|2:6|2:7|5:A|5:C|4:A|4:B|2:A|3:8|1:2|1:3|2:1|1:3|3:2|2:8|5:A|1:C|1:A|20:C|1:A|1:C|1:D|4:F
7:8|36:A|1:8|2:7|2:6|2:4|1:6|2:7|6:A|1:C|1:A|4:C|1:A|5:B|2:A|3:8|2:2|3:1|1:3|3:2|2:8|5:A|20:C|1:A|1:C|1:D|5:F
1:A|8:8|34:A|1:8|2:7|2:6|2:4|1:6|2:7|7:A|1:C|1:A|4:C|1:A|4:B|3:A|2:8|1:6|1:2|1:3|2:1|2:3|3:2|1:8|7:A|15:C|1:A|1:C|2:A|1:D|6:F
2:A|9:8|31:A|2:8|2:7|2:6|2:4|2:6|1:7|11:A|1:C|2:A|5:B|2:A|3:8|1:2|1:5|3:1|1:3|3:2|3:8|5:A|1:C|1:A|1:C|2:A|6:C|1:A|1:C|5:A|1:C|7:F
3:A|4:8|1:7|4:8|31:A|1:8|2:7|2:6|2:4|2:6|1:7|7:A|1:C|6:A|1:C|4:B|3:A|2:8|1:6|1:2|1:3|2:1|2:3|3:2|1:8|7:A|1:C|3:A|5:C|1:A|1:C|5:A|1:C|8:F
4:A|4:8|1:7|4:8|29:A|2:8|2:7|2:6|2:4|2:6|1:7|15:A|1:C|3:B|3:A|2:8|2:2|1:3|3:1|1:3|3:2|3:8|4:A|1:C|3:A|5:C|7:A|1:C|9:F
5:A|4:8|3:7|2:8|28:A|2:8|2:7|2:6|2:4|2:6|1:7|17:A|2:B|3:A|2:8|1:6|2:2|1:3|3:1|1:3|2:2|3:8|3:A|1:C|3:A|5:C|7:A|1:C|10:F
6:A|4:8|3:7|2:8|3:A|1:8|5:A|6:8|12:A|2:8|2:7|2:6|2:4|2:6|1:7|10:A|1:C|7:A|1:B|3:A|3:8|2:2|1:3|3:1|1:3|3:2|2:8|7:A|3:C|8:A|1:C|11:F
7:A|2:8|6:7|1:8|1:A|2:8|9:A|1:8|1:A|6:8|4:A|1:8|1:A|2:8|2:7|2:6|2:4|2:6|1:7|22:A|4:8|1:2|1:3|4:1|1:3|2:2|3:8|5:A|3:C|8:A|1:C|12:F
8:A|3:8|5:7|4:8|2:A|1:8|8:A|1:8|1:A|5:8|4:A|1:8|3:7|2:6|3:4|1:6|1:7|22:A|3:8|3:2|1:3|3:1|1:3|3:2|1:8|6:A|2:C|8:A|1:C|13:F
6:A|4:8|7:7|18:8|1:A|5:8|1:A|1:8|3:7|2:6|3:4|1:6|1:7|22:A|3:8|1:6|2:2|1:3|4:1|1:3|2:2|2:8|4:A|1:C|9:A|1:C|14:F
7:A|1:8|1:A|2:8|7:7|25:8|3:7|1:6|4:4|1:6|1:7|21:A|4:8|1:6|2:2|1:3|1:5|3:1|2:3|2:2|1:8|13:A|1:C|15:F
10:A|2:8|7:7|1:8|1:A|22:8|3:7|1:6|4:4|1:6|1:7|11:A|1:C|10:A|5:8|1:2|1:5|1:3|3:1|2:3|2:2|1:8|12:A|1:C|16:F
11:A|2:8|7:7|23:8|3:7|1:6|4:4|1:6|1:7|11:A|2:C|10:A|3:8|2:6|1:2|1:3|4:1|1:3|2:2|1:8|11:A|1:C|17:F
11:A|3:8|8:7|21:8|3:7|1:6|4:4|1:6|1:7|23:A|4:8|2:2|2:3|3:1|2:3|1:2|1:8|10:A|1:C|18:F
12:A|3:8|8:7|20:8|3:7|1:6|4:4|1:6|1:7|11:A|2:C|10:A|4:8|1:6|2:2|1:3|4:1|1:3|1:2|2:8|8:A|1:C|19:F
10:A|5:8|6:7|1:6|2:7|19:8|3:7|1:6|4:4|1:6|1:7|22:A|5:8|1:6|2:2|1:3|4:1|1:3|2:2|1:8|7:A|1:C|20:F
12:A|4:8|3:7|1:6|2:7|1:6|2:7|18:8|3:7|1:6|4:4|1:6|1:7|1:8|22:A|3:8|1:7|1:8|3:2|1:3|3:1|2:3|1:2|2:8|5:A|1:C|21:F
13:A|4:8|2:7|2:6|1:7|3:6|1:7|17:8|3:7|1:6|4:4|1:6|1:7|1:8|22:A|5:8|1:7|1:2|1:5|1:3|4:1|1:3|1:2|1:7|1:8|4:A|1:C|22:F
11:A|7:8|2:7|6:6|1:7|16:8|3:7|1:6|4:4|1:6|1:7|1:8|18:A|1:8|3:A|4:8|1:7|1:2|1:6|1:2|1:3|4:1|1:3|1:2|3:8|2:A|3:C|21:F
12:A|6:8|2:7|7:6|1:7|14:8|4:7|1:6|4:4|1:6|1:7|1:8|20:A|5:8|1:7|2:8|2:2|1:3|4:1|1:3|1:2|1:6|2:8|2:A|3:C|21:F
10:A|9:8|2:7|7:6|1:7|14:8|2:7|2:6|1:4|1:5|2:4|1:6|1:7|1:8|10:A|3:8|8:A|4:8|2:7|1:2|1:6|1:2|1:5|1:3|4:1|1:2|1:6|2:8|1:A|1:B|4:C|20:F
13:A|6:8|3:7|7:6|1:7|12:8|4:7|1:6|1:4|1:5|2:4|1:6|1:7|1:8|15:A|1:8|4:A|6:8|2:7|1:2|1:6|1:2|1:3|4:1|1:3|1:2|1:7|1:A|2:B|3:C|21:F
9:A|2:8|1:A|9:8|2:7|7:6|1:7|11:8|3:7|2:6|1:4|1:5|2:4|1:6|1:7|1:8|6:A|9:8|3:A|5:8|4:7|1:8|1:7|2:2|1:3|4:1|1:3|1:2|1:8|2:A|1:B|3:C|21:F
14:A|6:8|3:7|8:6|1:7|10:8|3:7|2:6|1:4|1:5|2:4|1:6|1:7|1:8|5:A|5:8|2:A|7:8|1:A|1:8|1:A|3:8|4:7|2:2|1:3|4:1|1:3|1:2|1:8|2:A|4:C|21:F
12:A|8:8|4:7|6:6|1:2|1:6|1:7|9:8|3:7|2:6|1:4|2:5|1:4|1:6|1:7|1:8|3:A|21:8|3:7|1:8|3:2|2:3|3:1|1:3|1:2|2:8|1:A|2:B|3:C|20:F
12:A|7:8|1:7|1:8|4:7|2:6|1:4|3:6|1:2|2:6|8:8|3:7|2:6|1:4|1:5|2:4|2:6|1:8|2:A|14:8|1:7|7:8|5:7|2:2|2:3|4:1|1:2|2:8|1:A|1:B|4:C|20:F
14:A|6:8|6:7|2:6|2:2|1:6|1:2|1:4|1:2|1:6|1:7|5:8|4:7|2:6|1:4|2:5|1:4|2:6|3:8|1:7|2:8|1:7|9:8|1:7|1:8|1:7|7:8|4:7|1:6|2:2|1:3|4:1|1:2|1:6|1:8|2:A|4:C|20:F
13:A|9:8|4:7|2:6|1:2|1:4|1:2|1:4|1:2|1:5|1:2|1:6|1:7|3:8|1:7|1:8|3:7|2:6|1:4|2:5|1:4|2:6|7:7|1:8|1:7|1:8|1:7|4:8|1:7|1:8|1:7|6:8|1:7|1:8|4:7|3:2|1:3|4:1|2:2|1:8|2:A|1:B|3:C|20:F
15:A|6:8|6:7|2:6|1:2|2:4|1:2|2:5|1:2|1:6|2:7|1:8|4:7|3:6|1:4|2:5|2:4|1:6|7:7|2:8|1:7|4:8|1:7|1:8|3:7|2:8|1:7|3:8|6:7|2:2|1:3|4:1|2:2|1:8|2:A|1:B|3:C|20:F
15:A|6:8|7:7|1:6|1:2|1:4|2:5|1:4|3:5|1:6|6:7|2:6|1:4|4:5|1:4|2:6|8:7|4:8|9:7|2:8|6:7|2:6|2:2|1:3|3:1|1:3|1:2|2:8|2:A|3:C|20:F
17:A|5:8|6:7|2:6|1:2|7:5|1:6|5:7|2:6|1:4|4:5|2:4|1:6|29:7|1:8|1:6|2:2|1:3|3:1|1:3|1:2|2:8|2:A|3:C|1:E|19:F
15:A|8:8|5:7|3:6|1:4|7:5|1:6|3:7|3:6|1:2|4:5|2:4|2:6|28:7|2:8|1:6|1:2|1:3|3:1|1:3|1:2|1:6|1:8|2:A|3:C|1:E|19:F
16:A|7:8|5:7|3:6|1:2|8:5|1:2|2:7|3:6|1:2|5:5|1:4|1:6|26:7|5:8|1:6|1:2|1:3|3:1|1:3|1:2|1:6|1:8|1:A|4:C|1:E|19:F
17:A|6:8|5:7|4:6|1:2|8:5|1:2|4:6|1:2|5:5|1:4|1:6|26:7|1:8|2:A|3:8|1:2|1:3|3:1|1:3|1:2|1:6|1:8|2:A|1:C|1:D|1:C|2:E|18:F
20:A|5:8|3:7|4:6|1:2|10:5|3:6|1:4|5:5|1:4|1:6|7:7|1:6|1:7|1:6|4:7|2:6|10:7|3:A|3:8|1:2|1:3|4:1|1:2|1:6|1:8|2:A|3:C|2:E|18:F
21:A|5:8|4:7|3:6|1:2|10:5|1:6|1:2|6:5|1:4|2:6|5:7|1:6|1:7|1:6|4:7|2:6|9:7|1:8|4:A|3:8|2:2|4:1|1:2|1:6|1:8|2:A|3:C|2:E|18:F
23:A|5:8|3:7|3:6|1:2|10:5|1:4|6:5|1:4|3:6|3:7|4:6|1:7|1:6|1:7|5:6|6:7|1:8|5:A|3:8|2:2|1:3|3:1|1:3|1:6|1:8|2:A|3:C|2:E|18:F
21:A|5:8|4:7|3:6|2:2|18:5|1:4|18:6|4:7|1:8|7:A|2:8|2:2|1:3|3:1|1:3|1:6|1:8|3:A|2:C|2:D|18:C
20:A|5:8|6:7|2:6|2:2|18:5|1:2|18:6|4:7|8:A|2:8|2:2|1:3|3:1|1:3|1:6|1:7|3:A|3:C|2:D|17:C
16:A|7:8|5:7|3:6|4:2|2:5|1:3|3:5|1:3|1:1|11:5|2:2|1:4|2:2|1:4|3:6|2:4|9:6|1:7|1:8|7:A|3:8|2:2|1:3|2:1|2:3|1:2|1:7|5:A|20:C
16:A|7:8|2:7|1:8|1:7|3:6|4:2|2:5|2:3|3:5|3:1|1:3|2:1|11:5|1:4|3:2|2:4|1:2|2:4|6:6|1:7|1:8|4:A|1:8|3:A|2:8|1:6|2:2|1:3|2:1|1:3|2:2|1:7|1:8|5:A|19:C
16:A|8:8|3:7|1:2|1:6|5:2|2:5|2:3|3:5|6:1|6:5|1:3|9:5|5:4|5:6|1:7|5:A|1:8|2:A|4:8|2:2|1:3|2:1|1:3|2:2|1:7|1:8|6:A|18:C
17:A|8:8|3:7|2:6|4:2|2:5|2:3|3:5|1:3|4:1|1:5|2:1|16:5|1:4|1:2|1:4|4:6|1:7|1:8|5:A|1:8|2:A|4:8|2:2|1:3|2:1|1:3|1:2|1:6|1:8|4:A|21:C
18:A|8:8|3:7|2:6|4:2|2:5|1:3|4:5|7:1|16:5|1:4|1:2|4:6|1:7|2:8|10:A|2:8|1:6|1:2|1:3|2:1|1:3|1:2|1:6|1:8|3:A|2:C|3:D|14:C|3:F
20:A|6:8|1:7|1:8|1:7|1:2|1:6|4:2|1:5|1:3|2:5|1:3|2:5|7:1|16:5|1:4|2:2|2:6|1:7|5:8|3:A|2:8|1:A|4:8|2:2|1:3|2:1|1:3|2:2|2:8|4:A|20:C
19:A|9:8|1:7|2:6|4:2|8:5|5:1|16:5|1:4|2:2|2:6|1:7|6:8|3:A|6:8|1:6|2:2|1:3|2:1|1:3|2:2|2:8|10:A|14:C
17:A|10:8|3:7|2:6|3:2|2:5|1:3|6:5|5:1|16:5|1:2|2:6|1:7|7:8|3:A|6:8|1:6|2:2|1:3|2:1|1:3|2:2|2:8|4:A|20:C
18:A|9:8|1:7|1:8|2:7|1:6|3:2|2:5|1:3|6:5|1:3|5:1|15:5|1:2|2:6|9:8|2:A|6:8|1:6|2:2|1:3|2:1|1:3|2:2|1:8|4:A|1:C|1:A|19:C
19:A|9:8|4:7|1:6|1:2|11:5|5:1|12:5|3:4|1:6|1:7|8:8|4:A|6:8|1:6|1:2|2:3|2:1|1:3|2:2|2:8|8:A|16:C
21:A|7:8|1:7|1:8|1:7|1:6|2:2|3:5|1:3|7:5|6:1|12:5|1:4|1:2|1:6|11:8|2:A|6:8|1:6|2:2|3:1|2:3|1:6|1:7|1:8|9:A|15:C
3:C|20:A|5:8|1:7|1:8|1:7|1:6|2:2|3:5|2:3|6:5|6:1|11:5|1:2|2:6|11:8|3:A|5:8|2:6|2:2|3:1|1:3|2:2|1:6|1:8|14:A|10:C
4:C|19:A|6:8|1:7|2:6|2:2|4:5|1:3|7:5|5:1|9:5|1:4|1:2|2:6|11:8|5:A|5:8|1:6|1:2|1:3|4:1|2:2|1:7|15:A|10:C
1:C|1:A|3:C|18:A|5:8|2:7|2:6|2:2|12:5|5:1|9:5|1:4|2:6|11:8|6:A|5:8|1:6|1:2|1:3|3:1|2:3|1:6|1:8|13:A|2:C|1:B|9:C
6:C|17:A|5:8|1:7|3:6|1:2|2:5|1:2|3:5|1:3|5:5|7:1|9:5|1:6|1:7|1:8|1:7|11:8|3:A|6:8|2:2|1:3|3:1|2:3|1:6|1:8|14:A|1:C|2:B|2:C|1:A|5:C
2:C|20:A|5:8|2:7|3:6|3:2|4:5|1:3|6:5|5:1|10:5|2:6|1:7|2:8|1:7|17:8|1:6|2:2|1:3|3:1|1:3|1:2|1:6|1:7|7:A|8:C|1:B|3:C|1:A|5:C
20:A|6:8|2:7|3:6|4:2|11:5|5:1|9:5|2:2|1:6|1:7|3:8|2:7|15:8|3:2|1:3|3:1|1:3|1:2|2:7|6:A|8:C|1:B|3:C|1:7|6:C
20:A|5:8|3:7|5:6|4:2|10:5|4:1|8:5|1:2|4:6|1:7|11:8|3:A|4:8|1:6|2:2|1:3|4:1|1:3|1:2|1:7|1:8|10:A|4:C|3:B|1:C|1:5|6:C
21:A|3:8|3:7|7:6|3:2|10:5|4:1|7:5|1:4|1:2|4:6|2:7|9:8|1:A|1:8|1:A|6:8|2:2|1:3|4:1|1:3|1:2|1:7|1:8|11:A|3:C|3:B|1:A|1:3|6:C
21:A|2:8|4:7|6:6|3:2|5:5|1:3|6:5|3:1|6:5|2:4|1:2|5:6|2:7|11:8|1:A|5:8|2:2|1:3|4:1|1:2|1:6|1:7|1:8|12:A|2:C|3:B|1:A|1:3|6:C
21:A|2:8|3:7|6:6|2:2|5:5|1:3|8:5|3:1|5:5|1:2|3:4|5:6|2:7|6:8|6:A|5:8|2:2|1:3|4:1|1:2|1:6|1:7|14:A|1:C|3:B|2:7|4:C|2:B
20:A|2:8|4:7|4:6|5:2|3:5|2:3|8:5|1:3|1:1|1:3|4:5|1:4|10:6|2:7|6:8|5:A|4:8|1:6|1:2|2:3|4:1|1:2|1:7|2:8|12:A|1:C|4:B|1:3|4:C|3:B
17:A|1:8|1:A|2:8|5:7|4:6|4:2|14:5|2:3|1:1|3:5|2:4|11:6|2:7|6:8|2:A|6:8|2:2|1:3|4:1|1:3|1:2|1:7|1:8|11:A|2:C|4:B|1:A|1:1|3:C|3:B|1:C
15:A|2:8|1:A|2:8|5:7|6:6|1:2|2:4|15:5|2:3|3:5|1:2|11:6|4:7|1:8|6:A|6:8|2:2|1:3|4:1|1:3|1:6|1:7|1:8|5:A|8:C|4:B|1:8|1:1|7:C
17:A|2:8|5:7|7:6|1:2|2:4|15:5|2:3|3:5|1:4|12:6|4:7|1:8|7:A|3:8|1:6|2:2|1:3|4:1|1:3|1:6|1:7|3:A|10:C|5:B|2:5|1:C|1:B|4:C|1:2
4:C|13:A|1:8|8:7|4:6|3:4|1:5|1:2|2:4|12:5|2:3|1:5|1:3|1:2|4:6|5:7|3:6|5:7|1:8|7:A|3:8|1:6|2:2|1:3|4:1|1:3|1:7|1:8|3:A|13:C|2:B|1:1|1:3|1:B|4:C|1:8|1:5
16:A|2:8|7:7|5:6|1:2|1:4|4:2|2:4|10:5|3:3|1:5|1:3|4:6|6:7|4:6|5:7|1:8|6:A|3:8|2:2|1:3|5:1|1:3|1:7|1:8|2:A|13:C|2:B|1:8|1:1|1:A|2:B|2:C|1:A|1:5|1:3
2:C|15:A|2:8|6:7|6:6|1:4|3:2|4:4|9:5|3:3|2:5|2:6|1:7|2:6|8:7|1:6|6:7|1:8|5:A|3:8|2:2|1:3|4:1|1:3|1:2|1:7|3:A|12:C|3:B|1:3|1:1|2:B|3:C|1:5|1:3|1:8
7:C|10:A|3:8|6:7|5:6|1:2|2:6|1:2|4:4|9:5|4:3|1:5|1:6|20:7|1:8|4:A|2:8|1:6|2:2|1:3|4:1|1:3|1:2|1:8|2:A|4:C|5:D|5:C|2:B|2:3|3:B|1:C|1:2|1:3|1:2|1:C
12:C|6:A|3:8|6:7|7:6|5:4|7:5|5:3|1:5|1:2|1:6|6:7|5:8|8:7|3:8|3:A|3:8|1:2|1:3|5:1|1:3|1:6|1:8|2:A|3:C|6:D|4:C|2:B|1:2|1:1|1:3|3:B|1:8|1:3|1:5|2:C
11:C|8:A|3:8|4:7|1:6|1:7|1:6|1:7|6:6|5:4|5:5|1:2|3:3|2:5|1:2|8:7|7:8|4:7|5:8|2:A|2:8|1:6|1:2|1:3|4:1|2:3|1:6|2:A|4:C|5:E|2:F|4:C|1:B|1:3|1:1|1:A|1:B|1:C|1:A|1:5|1:3|1:A|2:F
10:C|10:A|1:8|8:7|6:6|6:4|4:5|3:2|3:3|1:5|1:2|3:7|1:8|1:7|1:8|2:7|7:8|6:7|7:8|2:2|1:3|4:1|2:3|1:6|2:A|4:C|5:E|1:F|4:C|2:B|2:3|1:B|2:C|1:3|1:5|1:A|1:C|2:F
3:F|7:C|11:A|1:8|1:7|1:8|4:7|1:6|1:7|5:6|5:4|3:5|1:4|3:2|1:5|3:3|1:5|1:2|2:7|14:8|6:7|1:8|3:7|2:8|2:2|4:1|2:3|1:2|1:7|2:A|4:C|5:E|1:F|4:C|1:B|1:2|1:1|1:3|2:B|1:3|1:1|1:8|1:C|3:F
9:C|12:A|2:8|6:7|5:6|5:4|3:5|1:4|2:6|3:2|3:3|1:5|1:2|2:7|6:8|2:7|7:8|9:7|1:6|2:2|1:3|4:1|2:3|1:2|1:7|2:A|3:C|6:E|1:F|4:C|1:B|1:3|1:1|1:A|1:C|1:3|1:1|1:7|1:C|4:F
8:C|12:A|2:8|6:7|5:6|5:4|3:5|1:4|1:6|1:7|1:2|1:6|2:2|1:5|2:3|1:2|1:6|1:7|9:8|1:7|2:8|1:A|4:8|8:7|1:6|2:2|1:3|4:1|1:3|1:5|1:6|1:8|1:A|4:C|6:E|4:C|2:B|1:1|1:3|1:B|1:2|1:1|1:5|1:C|1:D|4:F
7:C|12:A|2:8|8:7|4:6|5:4|2:5|1:6|2:7|1:8|2:7|2:2|1:5|2:3|1:2|1:6|1:7|6:8|1:A|6:8|1:A|4:8|6:7|1:6|2:2|1:3|4:1|2:3|1:2|1:6|1:8|5:C|5:E|5:C|1:B|1:3|1:1|1:3|1:2|1:1|1:3|1:C|1:D|1:C|1:E|3:F
3:F|5:C|11:A|1:8|1:7|1:8|8:7|4:6|3:4|1:5|1:4|1:6|2:7|1:8|3:7|1:6|2:2|1:5|1:3|1:2|1:6|1:7|2:A|1:8|6:A|4:8|1:A|4:8|6:7|1:6|2:2|1:3|4:1|1:3|1:5|1:6|1:7|1:A|5:C|5:E|5:C|1:B|1:3|1:1|1:2|1:3|1:5|1:C|1:D|1:C|1:E|1:F|1:E|2:F
5:C|13:A|3:8|8:7|4:6|3:4|1:5|1:4|1:6|2:7|2:8|3:7|1:6|3:2|1:3|1:2|1:6|1:8|1:A|1:8|1:A|2:8|4:A|10:8|3:7|2:6|2:2|2:3|4:1|1:3|1:2|1:6|1:7|1:A|5:C|4:E|5:C|1:B|1:8|1:1|3:3|1:B|3:C|5:F
4:C|14:A|4:8|7:7|5:6|3:4|1:6|1:7|5:8|2:7|1:6|3:2|1:5|1:2|1:6|1:8|11:A|4:8|1:A|3:8|4:7|1:6|2:2|1:3|4:1|2:3|1:6|2:7|1:A|4:C|6:E|1:F|3:C|1:B|1:3|1:1|2:3|1:A|1:C|2:E|1:F|1:E|4:F
4:C|13:A|6:8|5:7|5:6|3:4|1:6|3:8|3:A|2:8|2:7|5:2|1:6|1:8|13:A|7:8|2:7|1:6|3:2|1:3|4:1|1:3|1:5|1:6|1:7|1:8|1:A|4:C|4:E|1:D|4:C|1:B|1:8|2:1|1:3|1:A|2:C|1:D|2:C|5:F
5:C|13:A|5:8|5:7|5:6|1:4|2:6|3:8|5:A|1:8|2:7|5:2|1:6|1:8|14:A|6:8|2:7|1:6|2:2|1:3|4:1|2:3|1:4|1:6|1:7|1:8|1:A|3:C|5:E|1:D|4:C|1:B|1:3|1:1|1:3|1:A|2:C|2:D|1:C|6:F
4:C|13:A|1:8|1:A|4:8|5:7|6:6|1:7|3:8|5:A|3:8|1:7|4:2|1:6|1:7|16:A|6:8|2:6|2:2|1:3|4:1|1:3|1:5|1:4|1:6|1:7|2:A|3:C|4:E|2:D|4:C|1:3|1:1|1:5|1:A|3:C|1:D|1:C|7:F
1:C|17:A|5:8|5:7|5:6|1:7|10:A|2:8|1:7|5:2|1:7|1:8|15:A|3:8|3:7|1:6|2:2|1:3|4:1|1:3|2:5|1:6|2:7|1:A|4:C|4:E|2:D|3:C|1:3|2:1|1:2|1:A|2:C|1:D|1:C|1:D|7:F
19:A|3:8|5:7|5:6|1:7|11:A|2:8|1:7|5:2|1:7|1:8|16:A|2:8|2:7|2:6|2:2|1:3|4:1|2:5|1:4|1:6|2:7|1:8|1:A|2:C|4:E|2:D|3:C|1:5|2:1|1:3|1:A|2:C|2:D|1:C|8:F
19:A|4:8|5:7|3:6|1:7|12:A|2:8|1:7|1:6|3:2|1:6|1:7|17:A|1:8|3:7|1:6|2:2|1:3|4:1|1:3|2:5|2:6|2:7|1:8|1:A|1:C|5:E|2:D|2:C|1:5|1:3|2:1|1:8|2:C|4:D|8:F
1:C|17:A|4:8|5:7|3:6|1:7|13:A|2:8|1:7|1:6|3:2|1:6|1:7|16:A|3:8|1:7|1:6|3:2|1:3|4:1|1:3|1:5|1:4|2:6|2:7|3:A|1:C|4:E|2:D|1:A|1:5|1:3|1:8|1:1|1:5|3:C|3:D|1:E|8:F
2:C|15:A|5:8|4:7|3:6|1:8|15:A|1:8|1:7|1:6|3:2|1:6|1:7|17:A|2:8|1:7|1:6|2:2|1:3|4:1|1:3|1:5|1:4|2:6|2:7|2:8|3:A|1:C|4:E|1:8|1:5|1:2|1:A|2:1|1:A|3:C|3:D|2:E|7:F
1:C|16:A|4:8|5:7|1:6|1:7|1:8|15:A|2:8|1:7|1:6|3:2|1:6|1:7|16:A|3:8|1:6|3:2|1:3|4:1|1:3|1:5|1:4|2:6|2:7|2:8|4:A|1:C|2:E|1:2|1:5|1:8|1:C|1:2|1:1|1:7|2:C|1:D|2:C|1:D|1:C|1:F|2:E|6:F
18:A|2:8|7:7|1:8|16:A|2:8|1:7|1:6|3:2|1:6|1:7|15:A|3:8|1:7|1:6|2:2|1:3|4:1|2:3|1:4|2:6|3:7|2:8|5:A|1:C|1:5|1:2|2:C|1:A|1:1|1:3|5:D|3:C|9:F
17:A|3:8|6:7|1:8|18:A|1:8|1:7|4:2|1:6|1:7|15:A|3:8|1:6|3:2|1:3|3:1|1:3|2:5|2:6|3:7|3:8|4:A|1:7|1:5|1:8|2:F|1:C|2:3|1:C|3:D|1:C|3:D|1:C|1:F|1:E|7:F
16:A|3:8|6:7|1:8|19:A|1:8|1:7|4:2|1:6|1:7|14:A|3:8|1:7|1:6|2:2|1:3|4:1|1:3|1:5|1:4|1:6|3:7|4:8|3:A|1:7|1:6|1:A|1:C|1:D|1:F|1:8|1:1|1:A|6:C|1:D|2:C|2:F|1:E|6:F
16:A|3:8|5:7|1:8|19:A|2:8|1:7|5:2|1:7|14:A|3:8|1:7|2:2|1:3|4:1|2:3|1:4|1:6|3:7|2:8|1:A|1:8|2:A|1:8|1:7|4:A|2:C|1:3|1:2|1:F|8:C|1:F|1:E|8:F
15:A|3:8|5:7|1:8|21:A|1:8|1:7|5:2|1:7|13:A|3:8|2:6|2:2|1:3|4:1|2:5|1:4|1:6|3:7|1:8|4:A|1:8|7:A|2:5|2:F|6:C|1:F|1:C|10:F
14:A|3:8|5:7|1:8|22:A|1:8|1:7|5:2|1:7|13:A|2:8|1:7|2:6|1:2|1:3|4:1|1:3|1:5|1:4|1:6|3:7|1:8|12:A|1:8|1:3|1:C|1:D|1:F|6:C|12:F
14:A|2:8|1:7|1:8|3:7|24:A|1:8|2:7|3:2|2:7|12:A|3:8|1:6|3:2|1:3|3:1|1:3|1:5|1:4|1:6|3:7|1:8|13:A|1:5|2:A|1:C|1:D|1:F|5:C|12:F
13:A|5:8|2:7|25:A|1:8|2:7|4:2|1:7|12:A|3:8|1:6|2:2|1:3|3:1|1:3|2:5|1:4|1:9|2:7|2:8|12:A|1:2|4:A|1:C|1:D|4:C|13:F
12:A|4:8|3:7|26:A|2:8|1:7|4:2|1:7|10:A|4:8|1:6|3:2|4:1|1:3|1:5|1:4|1:6|2:7|2:8|12:A|1:7|6:A|5:C|13:F
12:A|6:8|27:A|2:8|1:7|4:2|1:7|11:A|1:8|1:7|2:6|2:2|1:3|3:1|2:5|1:4|1:6|3:7|23:A|3:C|13:F
11:A|6:8|28:A|2:8|1:7|1:6|2:2|2:7|10:A|3:8|1:6|2:2|1:3|3:1|2:3|1:4|1:6|2:7|2:8|24:A|1:C|14:F
11:A|5:8|29:A|2:8|1:7|1:6|1:2|1:6|2:7|8:A|4:8|1:6|2:2|1:3|3:1|1:3|1:5|1:4|2:6|2:7|1:8|13:A|3:C|9:A|1:C|1:D|13:F
10:A|5:8|5:A|1:C|24:A|2:8|1:7|1:6|2:2|2:7|8:A|3:8|2:6|2:2|3:1|1:3|2:5|1:6|3:7|1:8|14:A|4:C|9:A|1:C|1:D|12:F
9:A|5:8|5:A|2:C|24:A|3:8|1:6|2:2|2:7|8:A|1:8|1:7|2:6|2:2|4:1|1:3|1:5|1:4|1:6|2:7|1:8|15:A|5:C|8:A|2:C|1:D|11:F
8:A|1:8|1:A|3:8|4:A|3:C|25:A|3:8|1:6|1:2|1:6|1:8|1:7|7:A|3:8|1:6|2:2|1:3|3:1|1:3|1:5|1:4|1:6|2:7|1:8|6:A|1:C|2:A|2:C|4:A|7:C|8:A|2:C|1:D|10:F
9:A|1:8|1:A|1:8|5:A|4:C|24:A|3:8|1:6|2:2|1:8|1:7|6:A|3:8|2:6|1:2|1:3|3:1|1:3|2:4|1:6|2:7|2:8|6:A|1:C|1:A|4:C|1:A|10:C|7:A|4:C|9:F
17:A|3:C|25:A|3:8|2:6|1:2|2:8|4:A|5:8|1:6|2:2|3:1|2:5|2:6|3:7|1:8|5:A|20:C|7:A|4:C|8:F
17:A|2:C|26:A|3:8|1:2|1:6|1:2|1:8|1:7|1:8|3:A|4:8|1:6|2:2|3:1|1:3|1:5|1:4|1:6|3:7|1:8|5:A|3:C|1:A|18:C|7:A|4:C|7:F
18:A|1:C|4:A|1:C|21:A|2:8|1:7|1:6|2:2|1:8|1:7|1:8|2:A|4:8|1:6|2:2|3:1|1:3|1:5|1:4|1:6|2:7|2:8|4:A|26:C|6:A|4:C|6:F
23:A|1:C|21:A|3:8|3:2|1:8|1:7|1:8|1:A|3:8|1:7|2:6|1:2|3:1|2:3|1:4|1:6|2:7|1:8|5:A|14:C|1:D|13:C|6:A|4:C|5:F
16:A|2:C|5:A|1:C|22:A|2:8|3:2|1:7|6:8|2:6|1:2|1:3|2:1|2:3|1:4|1:6|3:7|7:A|28:C|5:A|5:C|4:F
16:A|3:C|26:A|3:8|4:2|5:8|2:6|1:2|1:3|2:1|1:3|1:5|1:4|1:6|3:7|1:A|1:8|5:A|16:C|1:D|13:C|5:A|5:C|3:F
6:A|1:B|10:A|2:C|4:A|1:C|21:A|2:8|1:7|3:2|2:7|4:8|1:6|1:2|1:3|2:1|1:3|1:5|1:4|1:6|2:7|2:8|7:A|9:C|1:D|2:C|1:D|2:C|1:D|1:C|1:D|13:C|5:A|5:C|2:F
5:A|1:B|2:A|3:B|9:A|1:C|25:A|2:8|4:2|2:8|1:7|2:6|1:2|3:1|1:3|1:4|1:6|3:7|1:8|6:A|12:C|3:D|1:C|1:D|1:C|4:D|13:C|5:A|5:C|1:F
1:8|3:A|2:B|10:A|4:C|26:A|2:8|3:2|2:6|1:8|2:6|1:2|3:1|1:5|2:6|3:7|1:8|7:A|8:C|1:D|2:C|2:D|2:C|1:D|1:C|1:D|2:C|3:D|14:C|4:A|5:C
1:8|2:A|1:C|1:B|1:A|1:B|9:A|3:C|26:A|2:8|1:7|2:2|1:6|1:2|3:6|1:2|3:1|1:3|2:6|3:7|2:8|5:A|1:C|1:A|8:C|1:D|2:C|1:D|3:C|1:E|1:C|1:D|3:C|2:D|15:C|4:A|4:C
2:A|2:B|1:A|1:B|13:A|1:C|25:A|2:8|1:7|1:6|1:2|1:6|4:2|2:1|1:3|1:5|1:6|3:7|3:8|5:A|10:C|2:D|2:C|2:E|1:C|4:E|4:C|3:D|14:C|4:A|3:C
1:A|2:C|1:A|2:C|9:A|5:C|25:A|2:8|1:7|1:6|4:2|1:3|2:1|1:3|1:5|1:6|3:7|1:8|7:A|1:C|1:A|7:C|4:D|1:C|9:E|4:C|1:D|1:C|1:D|14:C|4:A|2:C
6:C|9:A|5:C|5:A|1:C|20:A|1:7|5:2|3:1|1:3|1:6|3:7|2:8|8:A|8:C|4:D|1:C|8:E|2:F|2:E|3:C|3:D|14:C|4:A|1:C
6:C|1:A|1:C|6:A|6:C|2:A|3:C|20:A|2:8|4:2|3:1|1:5|2:6|1:7|2:8|7:A|1:C|2:A|7:C|5:D|8:E|4:F|3:E|2:C|4:D|13:C|3:A|1:C
9:C|5:A|15:C|1:A|1:C|5:A|1:C|1:A|1:C|6:A|1:8|1:6|2:2|1:3|2:1|1:3|1:2|1:6|3:7|8:A|9:C|1:D|2:C|4:D|7:E|6:F|3:E|2:C|4:D|14:C|2:A
11:C|7:A|10:C|2:A|7:C|7:A|2:8|2:2|3:1|1:3|1:2|1:6|1:7|2:8|9:A|9:C|2:D|3:C|1:D|7:E|8:F|3:E|2:C|4:D|14:C|1:A
27:C|2:A|8:C|1:A|1:C|5:A|1:8|1:2|1:3|2:1|1:3|1:2|2:6|1:7|1:8|11:A|6:C|9:D|6:E|10:F|3:E|2:C|4:D|14:C
26:C|2:A|10:C|5:A|1:8|1:2|1:3|2:1|1:3|1:2|2:6|1:7|1:8|11:A|8:C|7:D|6:E|12:F|3:E|2:C|4:D|13:C
25:C|2:A|9:C|6:A|1:8|1:3|2:1|1:3|2:2|1:6|3:7|11:A|6:C|9:D|6:E|14:F|3:E|2:C|4:D|12:C
24:C|2:B|1:A|11:C|1:A|1:C|1:A|1:2|2:1|1:3|2:2|2:6|3:7|1:8|7:A|1:C|2:A|6:C|10:D|4:E|17:F|3:E|3:C|3:D|11:C
23:C|3:B|12:C|1:A|1:7|1:3|1:1|3:2|2:8|3:7|1:8|1:7|1:8|5:A|10:C|10:D|4:E|19:F|3:E|5:C|1:D|10:C
12:C|1:D|15:C|2:D|7:C|1:A|1:3|1:1|1:2|4:8|1:A|2:8|2:7|3:8|5:A|11:C|9:D|2:E|1:F|1:E|20:F|3:E|3:C|1:D|1:C|1:D|9:C
17:C|1:D|12:C|1:D|5:C|2:3|2:8|1:A|1:8|4:A|1:8|2:7|3:8|2:A|14:C|9:D|2:E|24:F|4:E|2:C|1:D|1:C|2:D|7:C
14:C|1:B|5:C|2:B|8:C|1:D|1:C|1:D|1:8|1:3|1:2|1:A|3:B|7:A|1:8|2:7|2:8|2:A|10:C|1:D|1:C|10:D|2:E|26:F|4:E|2:C|1:D|1:C|3:D|5:C
13:C|1:B|3:C|2:D|1:C|1:B|1:C|3:D|6:C|1:3|1:2|1:8|1:A|1:C|4:B|2:A|1:B|4:A|1:8|2:7|2:8|2:A|8:C|1:D|1:C|11:D|4:E|26:F|4:E|2:C|1:D|1:C|3:D|4:C
12:C|1:D|1:C|1:B|2:C|1:D|3:C|6:D|1:C|3:2|1:A|3:D|4:B|1:C|1:A|1:C|5:A|5:8|2:A|4:C|1:D|1:C|15:D|31:F|5:E|1:C|1:D|1:C|3:D|3:C
14:C|1:B|2:C|2:B|1:C|4:D|1:A|1:2|2:8|1:A|5:D|1:C|1:B|5:C|6:A|4:8|2:A|5:C|1:D|1:C|14:D|33:F|5:E|1:C|1:D|1:C|3:D|2:C
5:C|1:D|1:C|6:D|5:B|2:C|1:A|3:8|1:A|1:C|7:D|5:C|1:D|2:C|1:A|1:C|4:A|4:8|2:A|5:C|13:D|1:C|36:F|5:E|1:C|1:D|1:C|3:D|1:C
4:C|8:D|1:C|3:A|1:B|1:A|1:8|3:A|1:B|3:C|1:D|1:C|4:D|4:C|4:D|3:C|4:A|4:8|3:A|1:C|15:D|1:F|1:C|38:F|4:E|3:C|3:D
4:C|8:D|1:C|6:8|1:A|1:B|14:C|4:D|4:C|4:A|4:8|2:A|1:C|14:D|2:C|41:F|4:E|3:C|2:D
13:C|3:8|2:A|25:C|4:A|4:8|2:A|1:C|12:D|2:C|1:F|1:C|42:F|4:E|3:C|1:D
14:C|1:D|2:C|2:D|9:C|9:D|4:C|2:D|2:C|3:A|2:8|3:A|1:C|9:D|4:C|46:F|4:E|3:C
11:C|1:E|3:C|1:D|2:C|2:D|9:C|2:E|3:C|1:E|3:C|2:E|3:D|2:C|3:A|2:8|3:A|1:C|7:D|6:C|47:F|4:E|2:C
10:C|5:F|1:C|1:D|2:C|2:D|9:C|2:E|4:C|4:E|1:D|1:C|1:D|5:A|2:8|3:A|1:C|4:D|9:C|48:F|4:E|1:C
13:C|4:E|4:C|2:E|1:C|3:E|4:C|3:E|1:C|5:E|3:D|2:C|3:A|2:8|3:A|11:C|52:F|4:E
16:C|1:F|1:E|5:C|1:E|1:C|8:E|1:C|6:E|3:D|2:C|3:A|2:8|3:A|7:C|1:F|2:C|54:F|3:E
9:F|1:C|3:F|7:C|1:D|1:C|1:D|2:C|2:E|2:C|1:E|3:C|7:E|3:D|2:C|3:A|2:8|3:A|6:C|2:F|1:C|56:F|2:E
19:F|1:C|1:E|2:C|1:D|4:E|3:F|1:C|2:F|1:E|1:F|1:E|3:F|5:C|3:A|2:8|3:A|5:C|61:F|1:E
21:F|1:E|1:C|2:E|15:F|5:C|3:A|2:8|3:A|3:C|1:F|1:C|62:F
22:F|3:E|15:F|5:C|4:A|1:8|3:A|1:C|3:F|1:C|62:F
24:F|2:E|16:F|3:C|4:A|1:8|3:A|1:C|66:F
25:F|2:E|15:F|4:C|3:A|1:8|3:A|1:C|66:F
26:F|2:E|14:F|4:C|7:A|1:C|66:F
27:F|1:E|14:F|4:C|7:A|1:C|66:F
28:F|1:E|13:F|4:C|7:A|1:C|66:F
29:F|1:E|12:F|4:C|7:A|1:C|66:F
30:F|1:E|11:F|4:C|7:A|1:C|66:F
42:F|4:C|7:A|1:C|66:F
42:F|4:C|7:A|1:C|66:F
42:F|4:C|7:A|1:C|66:F
]] }
  },
  wallpaper_k800_nightshot_anim_6 = {
    w = 120, h = 160,
    pal = {
    rgbm(0.7176, 0.3569, 0.4980, 1.00), -- 1
    rgbm(0.3569, 0.1059, 0.2353, 1.00), -- 2
    rgbm(0.1569, 0.0353, 0.0824, 1.00), -- 3
    rgbm(0.0863, 0.0314, 0.0549, 1.00), -- 4
    rgbm(0.2392, 0.0118, 0.2431, 1.00), -- 5
    rgbm(0.4431, 0.0000, 0.4824, 1.00), -- 6
    rgbm(0.2784, 0.0000, 0.2902, 1.00), -- 7
    rgbm(0.0863, 0.0000, 0.0902, 1.00), -- 8
    rgbm(0.0627, 0.0000, 0.0667, 1.00), -- 9
    rgbm(0.0314, 0.0000, 0.0314, 1.00), -- A
    rgbm(0.0314, 0.0000, 0.0000, 1.00), -- B
    rgbm(0.0078, 0.0000, 0.0078, 1.00), -- C
    rgbm(0.0039, 0.0000, 0.0078, 1.00), -- D
    rgbm(0.0000, 0.0000, 0.0039, 1.00), -- E
    rgbm(0.0000, 0.0000, 0.0000, 1.00), -- F
    },
    rle = { [[
51:A|16:C|1:B|1:A|2:4|2:3|1:2|3:1|2:2|2:3|3:4|3:B|3:C|16:F|1:A|13:F
50:A|16:C|3:B|3:4|1:3|1:5|1:2|3:1|1:2|2:3|3:4|4:B|3:C|15:F|1:9|13:F
51:A|14:C|5:B|2:4|2:3|1:2|3:1|2:2|1:3|4:4|3:B|3:C|15:F|2:A|12:F
52:A|13:C|5:B|1:A|1:4|3:3|1:2|3:1|1:2|2:3|3:4|4:B|3:C|15:F|1:9|12:F
52:A|12:C|7:B|2:4|2:3|1:5|1:2|3:1|1:2|2:3|3:4|3:B|3:C|15:F|1:8|12:F
53:A|12:C|6:B|1:A|1:9|3:3|1:2|3:1|2:2|1:3|3:4|3:B|3:C|15:F|2:A|11:F
34:A|4:C|15:A|12:C|7:B|1:4|3:3|1:5|1:2|3:1|1:2|2:3|3:4|2:B|4:C|15:F|1:8|11:F
34:A|5:C|6:A|1:C|7:A|12:C|7:B|1:9|1:4|3:3|1:2|3:1|2:2|1:3|3:4|3:B|3:C|15:F|1:8|11:F
35:A|5:C|6:A|1:C|7:A|12:C|6:B|1:9|1:4|3:3|1:5|1:2|3:1|1:2|2:3|3:4|2:B|4:C|14:F|1:8|1:A|10:F
36:A|6:C|11:A|1:B|13:C|5:B|1:A|1:8|1:4|3:3|1:2|3:1|2:2|1:3|3:4|2:B|4:C|14:F|1:C|1:3|10:F
39:A|3:C|5:A|1:C|5:A|1:B|14:C|4:B|1:A|1:9|2:4|2:3|1:5|1:2|3:1|1:2|2:3|2:4|2:B|4:C|15:F|1:3|10:F
40:A|4:C|4:A|1:C|5:A|14:C|4:B|1:A|2:9|1:4|3:3|1:2|3:1|2:2|1:3|3:4|2:B|4:C|14:F|1:3|1:A|3:F|1:C|5:F
40:A|4:C|4:A|3:C|3:A|15:C|3:B|2:A|1:9|1:8|3:3|1:5|1:2|3:1|1:2|2:3|2:4|2:B|4:C|14:F|1:9|1:5|3:F|1:C|5:F
1:C|2:A|2:C|1:A|1:C|34:A|4:C|3:A|1:C|2:A|18:C|3:B|2:A|2:9|1:4|3:3|1:2|3:1|2:2|1:3|2:4|2:B|4:C|15:F|1:5|3:F|1:C|5:F
42:A|1:C|6:A|3:C|2:A|16:C|2:B|2:A|2:9|1:4|3:3|1:5|4:1|1:2|2:3|1:4|2:B|5:C|14:F|1:5|3:F|1:C|5:F
49:A|2:C|2:A|17:C|2:B|3:A|2:9|1:4|2:3|1:5|1:2|3:1|1:2|1:5|1:3|2:4|2:B|5:C|13:F|1:8|1:9|2:F|1:C|5:F
44:A|1:C|8:A|18:C|1:B|4:A|1:9|2:4|2:3|1:5|1:6|3:1|1:2|2:3|1:4|2:B|4:C|14:F|1:9|1:7|2:F|1:C|5:F
48:A|1:C|4:A|18:C|2:B|3:A|2:9|1:4|2:3|1:5|1:2|3:1|1:2|2:3|1:4|3:B|3:C|14:F|1:C|1:7|2:F|1:C|5:F
48:A|2:C|2:A|20:C|1:B|3:A|2:9|1:4|3:3|1:2|3:1|2:2|2:3|1:A|2:B|4:C|14:F|1:7|2:F|1:C|5:F
53:A|19:C|1:B|3:A|3:9|1:4|2:3|1:5|1:2|3:1|1:2|2:3|1:A|2:B|4:C|14:F|1:3|1:9|1:F|1:C|5:F
54:A|18:C|1:A|1:B|3:A|2:9|1:4|2:3|1:5|1:2|3:1|1:2|1:5|1:3|1:4|1:A|1:B|4:C|14:F|1:8|1:7|1:F|1:C|5:F
51:A|3:C|1:A|17:C|2:B|4:A|1:9|1:8|1:4|2:3|1:2|3:1|2:2|1:3|1:4|1:A|2:B|3:C|14:F|1:A|1:7|1:F|1:C|5:F
52:A|20:C|3:B|3:A|2:9|1:4|2:3|1:5|1:2|3:1|1:2|1:3|1:4|1:A|2:B|4:C|13:F|1:C|1:6|1:F|2:C|4:F
53:A|1:C|1:A|17:C|1:B|1:A|1:B|3:A|2:9|1:8|2:3|1:5|1:2|3:1|1:2|1:5|1:3|1:9|1:A|2:B|3:C|14:F|1:7|3:C|4:F
50:A|9:C|1:D|14:C|1:B|4:A|1:9|2:4|2:3|1:2|3:1|1:2|1:5|1:3|1:9|1:A|2:B|3:C|14:F|1:5|1:3|2:C|4:F
49:A|5:C|1:A|18:C|1:A|2:B|3:A|2:9|1:4|2:3|1:5|1:6|3:1|1:2|1:3|1:9|2:A|1:B|4:C|13:F|1:9|1:7|1:B|1:C|4:F
1:C|48:A|11:C|1:D|14:C|2:B|3:A|2:9|2:3|1:5|1:2|3:1|1:2|1:3|1:4|2:A|1:B|4:C|13:F|1:A|1:6|1:B|1:C|4:F
51:A|23:C|1:B|5:A|1:9|2:4|2:3|1:2|3:1|1:2|1:3|1:4|1:9|1:A|2:B|4:C|12:F|1:A|1:6|1:A|1:C|4:F
50:A|9:C|2:D|15:C|4:A|2:9|1:4|2:3|1:5|3:1|1:2|2:3|1:9|1:A|2:B|3:C|13:F|1:C|1:6|1:A|1:C|4:F
51:A|24:C|1:B|5:A|1:9|1:4|2:3|1:5|1:2|3:1|1:2|1:3|1:4|2:A|4:C|14:F|1:6|1:9|1:C|4:F
51:A|24:C|2:B|4:A|1:9|2:4|1:3|1:5|1:2|3:1|1:2|1:3|1:4|2:A|1:B|3:C|14:F|1:7|1:3|1:C|4:F
50:A|26:C|5:A|2:9|1:4|2:3|1:2|3:1|1:2|1:3|1:4|1:9|2:A|3:C|14:F|1:5|1:7|1:C|4:F
50:A|6:C|1:D|19:C|1:B|5:A|1:9|1:4|2:3|1:5|3:1|1:2|1:3|1:4|1:9|2:A|3:C|14:F|1:8|1:6|1:C|4:F
49:A|7:C|1:D|20:C|1:A|1:B|3:A|1:9|1:4|1:8|1:3|1:5|1:6|2:1|1:2|1:3|1:8|1:9|2:A|4:C|13:F|1:A|1:6|1:B|1:F|1:C|2:F
50:A|27:C|5:A|2:9|1:4|1:3|1:5|1:2|2:1|1:2|2:3|1:9|2:A|4:C|13:F|1:C|1:6|1:A|2:C|2:F
49:A|29:C|1:B|4:A|1:9|1:4|1:3|1:5|1:2|2:1|1:2|2:3|1:9|2:A|4:C|12:F|1:C|1:A|1:6|1:9|1:C|3:F
48:A|7:C|2:D|21:C|1:B|4:A|2:4|2:3|1:2|3:1|1:5|1:3|1:9|3:A|3:C|1:E|10:F|2:C|1:A|1:6|1:9|3:C|1:F
48:A|7:C|1:D|21:C|6:A|1:9|1:4|2:3|1:5|3:1|1:5|1:3|1:9|3:A|1:C|1:D|1:C|1:E|10:F|2:C|1:B|1:6|1:8|3:C|1:F
31:A|2:C|14:A|30:C|1:B|1:C|1:B|3:A|1:9|2:4|1:3|1:5|1:6|2:1|1:5|1:3|1:8|2:A|2:C|1:D|1:C|1:E|11:F|1:C|1:B|1:6|1:8|2:C|2:F
30:A|4:C|12:A|32:C|2:B|3:A|2:9|1:4|1:3|1:5|1:6|2:1|1:5|1:3|1:8|2:A|2:C|1:D|1:C|2:E|8:F|3:C|1:B|1:6|1:5|3:C|1:F
31:A|5:C|11:A|31:C|2:B|4:A|2:4|2:3|1:2|2:1|1:5|1:3|1:8|2:A|2:C|1:D|1:C|2:E|8:F|4:C|1:6|1:7|4:C
32:A|5:C|7:A|1:C|2:A|31:C|3:B|3:A|1:9|1:4|2:3|1:2|2:1|1:5|1:3|1:8|3:A|1:C|1:D|3:E|9:F|2:C|1:B|1:6|1:7|3:C|1:F
32:A|6:C|4:A|37:C|3:B|2:A|1:9|1:4|2:3|1:5|2:1|1:5|1:3|1:8|1:9|2:A|1:C|1:D|3:E|9:F|2:C|1:B|1:6|1:7|3:C|1:F
29:A|1:C|1:A|8:C|2:A|39:C|2:B|2:A|1:9|1:4|1:8|1:3|1:5|2:1|1:2|1:3|1:4|2:A|3:C|3:E|9:F|2:C|1:B|2:6|2:C|1:D|1:F
30:A|1:C|3:A|8:C|1:A|37:C|2:B|2:A|1:9|2:4|1:3|1:5|2:1|1:2|1:3|1:8|2:A|2:C|1:D|3:E|9:F|2:C|1:B|2:6|2:C|1:D|1:C
30:A|2:C|6:A|12:C|1:D|2:C|3:D|24:C|2:B|3:A|1:9|1:4|1:3|1:5|2:1|1:2|1:3|1:8|2:A|3:C|4:E|8:F|2:C|1:B|2:6|4:C
30:A|2:C|6:A|12:C|1:D|29:C|2:B|3:A|1:9|1:4|1:3|1:5|2:1|1:5|1:3|1:8|1:9|1:A|3:C|4:E|8:F|2:C|1:B|2:6|4:C
31:A|19:C|1:D|30:C|2:B|3:A|1:4|2:3|2:1|1:5|1:3|1:8|2:A|4:C|3:E|8:F|2:C|1:B|2:6|4:C
20:A|2:C|9:A|7:C|1:A|42:C|3:B|2:A|1:4|2:3|2:1|1:5|2:8|2:A|3:C|4:E|8:F|2:C|1:B|2:6|4:C
4:A|2:C|1:A|2:C|9:A|1:C|1:A|4:C|5:A|19:C|4:D|30:C|2:B|1:A|1:9|1:4|2:3|2:1|1:5|2:8|2:A|3:C|4:E|6:F|4:C|1:B|2:6|4:C
48:C|2:D|32:C|2:B|2:A|1:4|2:3|1:2|1:1|1:5|1:8|1:9|2:A|3:C|4:E|6:F|4:C|1:B|2:6|4:C
34:C|1:D|12:C|3:D|32:C|3:B|1:A|2:4|1:3|1:2|1:1|1:3|1:8|1:9|2:A|4:C|3:E|5:F|5:C|1:A|1:6|1:7|4:C
32:C|4:D|13:C|1:E|2:F|31:C|2:B|1:A|2:4|1:8|1:2|1:1|1:3|1:8|3:A|3:C|4:E|4:F|6:C|1:A|1:6|1:7|1:B|3:C
23:C|1:D|25:C|1:E|4:F|29:C|2:B|1:A|2:9|1:4|1:2|1:1|1:3|1:8|2:A|4:C|4:E|4:F|5:C|1:B|1:A|1:6|1:7|4:C
37:C|2:D|10:C|1:D|33:C|3:B|1:A|1:9|1:4|1:2|1:1|1:8|1:9|2:A|4:C|4:E|5:F|4:C|1:B|1:A|1:6|1:5|4:C
10:C|2:D|1:C|1:D|19:C|1:F|4:C|2:E|9:C|2:E|6:F|26:C|3:B|1:A|1:9|1:3|1:2|1:1|1:8|2:A|5:C|5:E|7:F|1:C|1:B|1:A|1:6|1:8|4:C
13:C|4:D|15:C|4:F|3:C|1:E|9:C|1:E|6:F|27:C|4:B|2:4|1:2|1:1|1:4|1:A|6:C|4:E|6:F|3:C|1:B|1:A|1:6|1:8|4:C
12:C|6:D|13:C|6:F|3:C|1:E|7:C|2:E|6:F|28:C|4:B|1:4|2:2|1:9|2:A|5:C|4:E|5:F|4:C|1:B|1:8|1:6|1:8|4:C
13:C|5:D|12:C|8:F|3:C|2:E|5:C|2:E|9:F|26:C|3:B|1:4|2:2|2:A|6:C|4:E|4:F|5:C|1:B|1:5|1:6|1:9|4:C
13:C|2:D|1:C|1:D|13:C|8:F|4:C|2:E|2:C|4:E|29:F|5:C|4:B|1:4|1:2|1:5|1:A|4:C|7:E|4:F|5:C|1:B|1:2|1:6|1:A|4:C
29:C|10:F|2:C|2:F|1:C|6:E|29:F|1:C|1:F|4:C|4:B|1:2|1:3|4:C|1:E|1:C|6:E|5:F|3:C|2:B|2:6|1:A|4:C
28:C|11:F|2:C|2:F|1:E|1:C|5:E|31:F|4:C|2:B|2:C|1:2|1:3|1:F|4:C|7:E|5:F|3:C|1:B|1:A|2:6|1:B|4:C
27:C|12:F|2:C|2:F|1:C|1:E|1:C|4:E|31:F|8:C|1:2|1:8|2:F|3:C|5:E|1:F|1:E|3:F|5:C|1:B|1:9|1:6|1:7|1:A|4:C
18:C|2:F|6:C|13:F|2:C|2:F|1:E|1:C|4:E|31:F|5:C|1:F|2:C|1:A|1:5|1:8|3:F|1:E|1:C|5:E|7:F|3:C|1:B|1:8|1:6|1:8|1:B|4:C
4:C|1:D|12:C|1:E|2:F|6:C|13:F|2:C|2:F|1:E|1:C|1:E|35:F|3:C|2:F|2:C|3:8|4:F|6:E|7:F|3:C|1:B|1:8|1:6|1:9|1:B|4:C
15:C|1:E|2:C|6:F|2:C|13:F|1:C|3:F|2:C|36:F|2:C|3:F|2:C|1:8|2:9|6:F|3:E|1:F|1:E|4:F|5:C|1:B|1:7|1:6|1:A|1:B|4:C
10:C|1:E|3:C|1:E|2:C|1:E|15:F|1:C|5:F|1:C|3:F|2:C|36:F|1:C|5:F|1:C|1:A|2:9|7:F|2:E|7:F|3:C|2:B|2:6|1:A|5:C
12:C|3:E|1:C|1:E|1:C|14:F|1:C|6:F|1:C|47:F|1:C|1:9|1:A|1:9|8:F|1:E|6:F|4:C|1:B|1:9|1:6|1:7|1:A|1:B|4:C
13:C|1:E|1:C|1:E|2:C|13:F|1:C|6:F|1:C|48:F|1:C|3:A|14:F|5:C|1:B|1:8|1:6|1:3|1:A|4:C|1:D
11:C|1:E|1:C|3:E|2:C|13:F|1:C|6:F|1:C|48:F|2:C|2:A|15:F|4:C|1:B|1:5|1:6|2:A|5:C
14:C|1:E|3:C|1:E|12:F|1:C|1:F|1:C|3:F|1:C|49:F|2:C|2:A|14:F|4:C|2:B|2:6|2:A|3:C|1:D|1:3
14:C|1:E|2:C|2:E|12:F|4:C|2:F|1:C|50:F|1:C|2:A|14:F|4:C|1:B|1:9|2:6|2:A|3:C|1:9|1:7
13:C|7:E|1:C|7:F|7:C|1:F|4:C|48:F|1:C|2:A|14:F|4:C|1:B|1:8|1:6|1:3|2:A|3:C|2:7
9:C|1:D|5:C|4:E|1:F|1:E|7:F|11:C|49:F|1:C|2:A|13:F|5:C|1:B|1:5|1:6|3:A|2:C|1:5|1:6|1:8
6:C|2:D|1:C|1:D|3:C|1:D|2:C|3:E|1:F|2:E|1:C|1:E|2:F|2:E|10:C|50:F|1:C|2:A|13:F|5:C|1:B|2:6|1:A|1:B|1:A|1:C|1:3|1:6|1:3|1:E
4:C|1:D|1:C|2:D|1:C|1:D|1:C|1:D|1:C|2:D|1:C|3:E|1:F|2:E|1:C|3:E|11:C|51:F|2:C|1:A|13:F|4:C|1:B|1:8|1:6|1:7|1:A|2:B|1:9|1:6|1:5|1:C|1:F
4:C|4:D|1:C|1:D|1:C|3:D|1:C|3:E|2:F|1:E|3:C|2:E|6:C|4:E|53:F|1:C|1:A|13:F|4:C|1:B|1:5|1:6|1:9|2:B|1:A|2:7|1:A|2:F
1:A|3:C|1:D|1:C|4:D|1:C|2:D|3:C|2:E|2:F|2:C|2:E|1:F|3:E|61:F|2:C|12:F|4:C|2:B|2:6|3:A|2:7|1:A|1:C|2:F
1:A|3:C|1:D|1:C|4:D|1:C|1:D|4:C|2:E|1:F|4:C|2:E|1:F|2:E|61:F|2:C|12:F|4:C|1:B|1:8|1:6|1:7|2:A|1:7|1:6|1:9|1:C|3:F
1:A|3:C|1:D|1:C|4:D|1:C|2:D|6:C|1:E|2:C|3:E|64:F|2:C|13:F|3:C|1:B|1:7|1:6|1:A|1:B|1:5|1:6|1:8|1:C|1:E|3:F
2:A|4:C|4:D|1:C|2:D|6:C|8:E|62:F|2:C|11:F|4:C|2:B|1:6|1:7|1:A|1:3|1:6|1:5|3:C|3:F
4:A|2:C|4:D|1:C|3:D|4:C|10:E|61:F|2:C|10:F|5:C|1:B|1:5|1:6|1:5|1:3|1:6|1:5|3:C|4:F
4:A|3:C|1:D|1:C|1:D|1:C|5:D|4:C|7:E|62:F|2:C|10:F|5:C|1:B|2:6|1:3|1:6|1:5|4:C|4:F
4:A|4:C|1:D|2:C|4:D|1:C|1:D|3:C|8:E|61:F|2:C|10:F|4:C|1:B|1:8|1:6|1:7|1:6|1:7|1:A|3:C|1:F|1:E|3:F
5:A|6:C|5:D|6:C|5:E|62:F|2:C|10:F|4:C|1:B|1:7|2:6|1:7|1:A|4:C|1:E|4:F
6:A|5:C|6:D|6:C|5:E|61:F|2:C|8:F|5:C|1:B|1:9|2:6|1:7|1:A|1:B|2:C|1:D|1:C|5:F
1:C|6:A|4:C|7:D|6:C|3:E|62:F|2:C|7:F|6:C|1:B|1:7|1:6|1:7|1:A|2:B|1:C|1:D|3:C|4:F
1:C|6:A|5:C|1:D|1:C|4:D|6:C|2:E|2:F|1:E|60:F|2:C|7:F|5:C|1:B|1:5|1:6|1:7|1:A|2:B|2:C|1:D|2:C|5:F
8:A|5:C|2:D|1:C|1:D|1:C|1:D|5:C|1:E|3:F|1:C|2:E|58:F|2:C|7:F|4:C|1:B|1:5|2:6|1:8|2:A|1:B|3:C|1:D|1:C|5:F
1:A|1:C|2:A|1:C|2:A|1:C|1:A|5:C|1:D|2:C|2:D|4:C|1:E|4:F|1:C|60:F|2:C|6:F|4:C|1:A|1:7|2:6|1:7|1:A|2:B|6:C|5:F
4:C|1:A|2:C|1:A|1:C|1:A|6:C|1:D|8:C|64:F|2:C|6:F|3:C|1:A|1:7|3:6|1:9|1:B|1:A|1:C|2:D|4:C|5:F
8:C|1:A|17:C|1:F|1:C|62:F|1:C|6:F|2:C|1:8|1:6|1:7|1:8|1:6|1:5|2:B|1:C|4:D|3:C|5:F
30:C|1:F|1:C|14:F|2:C|1:F|1:C|40:F|1:C|5:F|2:C|1:5|1:6|1:7|1:9|2:6|1:A|1:B|1:C|6:D|2:C|5:F
31:C|1:F|1:C|2:F|1:C|2:F|2:C|1:F|8:C|41:F|1:C|4:F|1:C|1:A|1:7|1:6|1:5|1:B|1:5|1:6|1:8|2:B|4:D|2:C|2:D|1:C|5:F
24:C|1:D|22:C|43:F|1:C|4:F|1:3|2:7|1:8|1:C|1:8|2:6|2:B|1:C|1:D|1:C|2:D|3:C|1:F|1:D|5:F
24:C|4:D|19:C|1:E|42:F|1:C|2:F|1:A|1:7|1:6|1:5|1:A|1:C|1:A|2:6|1:A|1:B|1:C|1:D|3:C|1:D|1:C|1:F|1:E|1:F|1:C|5:F
27:C|2:D|17:C|1:E|43:F|2:C|1:3|2:7|1:8|3:C|1:5|1:6|1:5|1:B|7:C|3:F|1:E|1:C|5:F
32:C|5:D|9:C|1:E|43:F|1:9|1:7|1:6|1:5|1:A|3:C|1:8|1:6|1:7|1:B|1:C|3:D|4:C|4:F|1:C|5:F
17:C|1:D|18:C|1:D|2:C|1:D|5:C|1:E|42:F|1:A|1:5|1:6|1:7|1:A|4:C|1:A|2:6|1:A|2:C|2:D|1:C|1:D|2:C|11:F
45:C|41:F|1:C|1:8|2:7|1:8|1:F|5:C|1:7|1:6|1:3|2:C|1:D|1:C|2:D|1:C|1:D|12:F
14:C|1:D|2:C|1:D|25:C|41:F|1:C|1:8|2:7|1:8|1:F|6:C|1:7|1:6|1:5|3:C|2:D|1:C|1:D|2:C|12:F
14:C|2:D|1:C|1:D|25:C|1:E|39:F|1:8|2:7|1:8|1:C|4:F|3:C|1:3|1:6|1:7|1:C|3:D|5:C|13:F
13:C|4:D|25:C|1:E|37:F|1:D|1:5|2:7|1:9|1:C|3:F|5:C|1:A|1:6|1:7|1:A|1:C|2:D|1:C|1:D|4:C|13:F
11:C|1:D|2:C|1:D|1:C|2:D|24:C|36:F|1:9|1:5|1:7|1:5|1:9|1:C|4:F|6:C|2:6|1:A|2:C|1:D|2:C|1:D|1:E|3:C|13:F
9:C|1:D|2:C|1:D|2:C|1:D|1:C|1:D|10:C|1:D|13:C|33:F|1:A|1:5|1:7|1:5|1:8|1:A|6:F|5:C|1:A|2:6|1:A|1:C|2:D|4:C|1:F|2:C|14:F
9:C|1:D|3:C|1:D|2:C|1:D|12:C|1:D|11:C|30:F|1:C|1:8|1:3|2:5|1:8|1:A|10:F|3:C|1:A|2:6|1:A|4:D|1:E|2:C|2:F|1:C|15:F
7:C|1:D|3:C|1:D|2:C|1:D|15:C|1:D|10:C|1:D|25:F|1:A|1:8|1:3|2:5|1:3|1:9|1:C|14:F|1:C|1:A|1:7|1:6|1:A|2:C|2:D|1:C|1:F|1:E|1:C|2:F|1:C|15:F
2:C|5:D|2:C|1:D|5:C|1:D|23:C|6:F|1:C|1:D|7:C|2:F|3:C|3:A|2:9|1:8|3:3|1:8|1:A|19:F|1:A|1:7|1:6|2:C|3:D|1:F|1:C|2:F|1:C|2:F|1:C|15:F
2:C|6:D|1:C|1:D|3:C|1:D|24:C|1:E|12:F|2:C|2:A|5:9|2:A|1:C|25:F|1:A|1:7|1:6|2:F|1:C|2:D|1:C|1:F|1:C|21:F
2:C|4:D|1:C|2:D|5:C|1:D|20:C|3:E|49:F|1:A|1:6|1:7|4:F|2:C|2:F|1:C|21:F
1:C|3:D|1:C|1:D|20:C|2:E|2:C|1:E|1:C|4:E|50:F|1:9|1:6|1:7|5:F|1:C|3:F|1:C|21:F
6:D|4:C|1:D|1:C|2:E|2:C|1:E|16:C|5:E|47:F|1:5|1:6|1:3|32:F
4:D|1:C|1:D|2:C|1:D|1:C|1:D|3:C|1:E|2:C|1:E|9:C|2:E|1:C|1:E|1:C|4:E|48:F|1:7|1:6|1:A|33:F
4:D|3:C|6:D|12:C|1:E|2:C|2:E|1:C|1:E|1:C|4:E|45:F|1:C|1:7|1:5|1:A|34:F
2:D|1:C|1:D|2:C|2:D|1:C|3:D|1:C|1:D|12:C|1:E|2:C|7:E|45:F|1:5|1:6|1:8|36:F
2:D|3:C|2:D|2:C|3:D|1:C|2:D|10:C|1:E|1:C|8:E|44:F|1:9|1:7|1:5|1:C|37:F
2:D|23:C|2:E|1:C|6:E|43:F|1:A|1:5|1:7|1:8|39:F
1:C|1:B|11:C|1:E|2:C|2:E|2:C|1:E|2:C|10:E|42:F|1:C|1:3|1:7|1:3|41:F
2:B|13:C|4:E|2:C|2:E|1:C|8:E|42:F|1:8|1:7|1:3|43:F
1:B|10:C|1:E|1:C|1:E|1:C|5:E|2:C|1:E|2:C|1:E|1:C|4:E|40:F|1:C|1:8|1:5|1:8|45:F
14:C|1:D|2:C|1:D|7:C|5:E|39:F|1:A|1:8|1:5|1:C|47:F
20:C|1:E|5:C|3:E|37:F|1:C|1:A|1:5|1:9|50:F
21:C|7:E|36:F|1:A|1:3|1:A|1:C|52:F
1:C|1:D|20:C|5:E|33:F|1:C|1:9|1:C|1:A|1:C|55:F
2:C|1:D|19:C|1:F|3:E|29:F|1:A|1:C|1:F|1:C|1:D|60:F
3:C|2:D|16:C|99:F
4:C|2:D|2:C|1:E|3:C|1:E|3:C|2:E|3:C|99:F
5:C|2:D|1:C|1:E|3:C|6:E|102:F
6:C|2:D|2:E|1:C|1:E|2:F|4:E|102:F
9:C|1:E|1:C|1:E|108:F
6:C|2:E|3:C|1:E|108:F
10:C|1:D|109:F
9:C|1:E|1:D|1:E|108:F
7:C|1:E|2:F|1:C|1:F|1:E|107:F
6:C|1:E|2:C|1:F|1:C|1:F|1:C|1:E|106:F
7:C|1:E|1:C|1:F|1:C|109:F
5:C|3:F|1:C|111:F
4:C|1:F|2:C|113:F
5:C|115:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
]] }
  },
  boot_k800_splash = {
    w = 120, h = 160,
    pal = {
    rgbm(0.9412, 0.9490, 0.9451, 1.00), -- 1
    rgbm(0.8980, 0.9059, 0.9059, 1.00), -- 2
    rgbm(0.8510, 0.8510, 0.8510, 1.00), -- 3
    rgbm(0.7255, 0.8235, 0.7020, 1.00), -- 4
    rgbm(0.6471, 0.6510, 0.6510, 1.00), -- 5
    rgbm(0.3804, 0.7804, 0.3922, 1.00), -- 6
    rgbm(0.1725, 0.6157, 0.2902, 1.00), -- 7
    rgbm(0.4941, 0.5059, 0.5059, 1.00), -- 8
    rgbm(0.0902, 0.5098, 0.2118, 1.00), -- 9
    rgbm(0.3255, 0.3451, 0.3451, 1.00), -- A
    rgbm(0.0353, 0.3529, 0.1216, 1.00), -- B
    rgbm(0.1490, 0.2471, 0.1804, 1.00), -- C
    rgbm(0.0078, 0.2314, 0.0510, 1.00), -- D
    rgbm(0.0784, 0.1373, 0.0863, 1.00), -- E
    rgbm(0.0078, 0.0078, 0.0078, 1.00), -- F
    },
    rle = { [[
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
56:F|1:A|1:4|7:2|1:3|1:A|53:F
53:F|1:E|3:3|7:2|4:1|1:2|1:E|50:F
52:F|1:4|3:3|5:2|8:1|2:2|49:F
50:F|1:A|2:4|2:3|1:8|6:B|1:8|7:1|2:2|1:8|47:F
49:F|2:5|1:4|1:3|1:C|9:D|1:4|7:1|2:2|1:3|46:F
48:F|2:5|1:4|1:8|1:D|1:A|2:1|7:D|1:8|7:1|3:2|1:3|45:F
47:F|3:5|1:C|2:D|1:C|1:1|1:3|3:B|2:9|2:B|1:3|7:1|3:2|2:3|44:F
46:F|1:A|2:5|1:E|1:D|4:B|2:1|2:6|3:7|1:9|9:1|3:2|1:3|1:8|43:F
46:F|2:5|1:C|1:D|3:9|2:6|1:4|3:6|3:7|1:2|8:1|4:2|2:3|43:F
45:F|3:8|1:E|3:9|1:6|2:4|2:6|1:1|2:6|1:7|1:4|9:1|4:2|3:3|42:F
44:F|1:E|1:8|1:5|1:D|3:9|1:6|5:4|3:6|1:5|9:1|5:2|3:3|1:E|41:F
44:F|2:8|1:A|1:9|2:7|1:6|2:4|1:2|1:1|2:4|3:6|1:2|10:1|4:2|3:3|1:5|41:F
44:F|2:8|1:9|3:7|1:6|2:4|2:3|2:4|2:6|2:2|7:1|6:2|3:3|2:4|41:F
43:F|1:E|2:8|3:7|3:6|4:4|1:6|1:4|3:2|2:1|1:2|2:1|1:8|1:B|3:D|1:8|1:2|4:3|2:4|1:C|40:F
43:F|1:A|2:8|1:6|2:7|7:6|1:3|7:2|1:6|3:B|4:D|1:B|4:3|2:4|1:8|40:F
43:F|4:8|1:6|1:7|5:6|1:5|3:3|4:2|1:4|2:9|2:B|6:D|1:B|2:3|2:4|2:5|40:F
43:F|1:A|5:8|1:7|2:6|1:5|2:4|4:3|2:2|1:7|3:9|2:B|6:D|1:B|1:8|2:4|3:5|40:F
43:F|1:A|5:8|5:5|3:4|2:3|1:4|1:7|3:9|2:B|7:D|1:9|1:B|1:4|4:5|40:F
43:F|2:A|1:7|4:8|5:5|2:4|1:3|2:7|3:9|3:B|7:D|2:9|5:5|40:F
43:F|2:A|2:7|4:8|5:5|3:7|4:9|2:B|8:D|2:9|5:5|40:F
43:F|2:A|1:7|3:9|2:7|2:6|2:7|6:9|3:B|9:D|1:7|1:9|1:8|3:5|1:8|40:F
43:F|2:A|1:7|14:9|4:B|9:D|1:7|1:9|3:5|2:8|40:F
43:F|1:C|2:A|3:9|2:B|7:9|5:B|9:D|3:7|2:5|2:8|1:A|40:F
44:F|2:A|3:9|12:B|11:D|3:7|4:8|1:E|40:F
44:F|2:A|4:9|9:B|12:D|1:9|2:7|5:8|41:F
44:F|1:C|2:A|1:9|2:7|21:D|3:7|4:8|1:A|41:F
45:F|3:A|3:7|19:D|3:7|5:8|42:F
45:F|1:C|2:A|2:7|2:6|17:D|4:7|4:8|1:A|42:F
46:F|1:C|2:A|4:6|1:B|13:D|1:B|1:9|3:7|4:8|1:A|43:F
47:F|2:C|1:A|3:6|2:4|1:B|9:D|1:B|3:9|2:7|3:8|2:A|1:E|43:F
47:F|1:E|2:C|1:A|1:8|5:4|1:6|1:7|3:B|1:9|1:7|5:9|1:7|1:8|4:A|1:C|44:F
48:F|1:E|4:C|5:4|4:6|2:7|4:9|6:A|1:C|45:F
49:F|1:E|4:C|1:A|1:8|2:4|4:6|3:7|8:A|1:E|46:F
51:F|5:C|16:A|48:F
52:F|1:E|6:C|11:A|1:C|49:F
54:F|1:E|3:C|1:A|2:C|1:A|6:C|1:E|51:F
57:F|1:E|7:C|1:E|54:F
120:F
120:F
120:F
120:F
120:F
120:F
19:F|1:5|4:3|1:A|27:F|1:A|5:1|1:E|5:F|1:E|1:1|1:E|53:F
18:F|1:A|1:4|1:A|3:C|1:E|27:F|1:1|1:3|4:A|7:F|1:A|54:F
18:F|1:A|1:4|6:F|1:E|1:3|3:2|1:3|2:F|1:8|3:3|1:2|1:A|1:F|1:8|1:5|3:F|2:5|3:F|1:E|1:1|1:8|6:F|3:1|1:A|1:E|1:2|1:E|1:F|1:5|4:1|1:F|1:8|4:2|1:C|1:F|1:8|4:1|1:C|1:F|1:8|3:3|1:4|1:A|2:F|1:4|2:3|1:4|1:5|19:F
18:F|1:A|1:4|3:8|1:A|2:F|2:3|2:E|1:C|1:2|1:8|1:F|1:3|1:8|2:E|1:5|1:3|1:F|1:5|1:1|3:F|1:1|1:3|4:F|1:1|1:4|4:8|1:F|1:E|1:1|1:C|1:E|1:F|1:E|1:2|1:E|1:F|1:1|1:8|3:C|1:F|1:2|1:5|3:C|2:F|1:1|1:5|3:C|2:F|1:3|1:8|2:C|1:8|1:3|1:F|1:5|1:3|1:A|2:C|1:4|1:8|18:F
19:F|1:A|2:5|1:4|1:3|1:4|1:F|2:3|3:F|1:2|1:5|1:F|1:3|1:C|2:F|1:A|1:3|1:F|1:5|1:1|3:F|1:1|1:3|3:F|1:E|1:1|1:2|4:3|1:F|1:E|1:1|3:F|1:E|1:2|2:E|1:1|5:F|1:2|1:3|2:8|1:A|2:F|1:1|1:3|2:5|1:A|1:F|1:E|1:3|1:E|2:F|1:C|1:3|1:F|1:5|1:3|3:F|1:4|1:8|18:F
23:F|1:5|1:4|1:F|2:3|3:F|1:2|1:5|1:F|1:3|1:C|2:F|1:A|1:3|1:F|1:5|1:1|3:F|1:1|1:3|3:F|1:E|1:1|1:8|5:F|1:E|1:1|3:F|1:E|1:2|2:E|1:1|5:F|1:E|3:5|1:2|1:8|1:F|1:C|1:5|2:4|1:1|1:8|1:E|1:3|1:E|2:F|1:C|1:3|1:F|1:5|1:3|3:F|1:4|1:8|18:F
23:F|2:4|1:F|2:3|3:F|1:2|1:8|1:F|1:3|1:C|2:F|1:A|1:3|1:F|1:5|1:1|3:F|1:1|1:3|4:F|1:1|1:5|5:F|1:E|1:1|3:F|1:E|1:2|2:E|1:1|1:E|8:F|1:3|1:5|5:F|1:1|1:5|1:F|1:3|1:E|2:F|1:C|1:4|1:F|1:5|1:3|3:F|1:4|1:8|18:F
18:F|1:A|5:4|1:A|1:F|1:C|2:3|3:2|2:F|1:3|1:C|2:F|1:A|1:3|1:F|1:E|5:1|1:3|4:F|1:5|5:1|2:E|1:1|3:F|1:E|1:2|1:E|1:F|5:1|1:F|5:2|1:C|1:F|5:1|1:C|1:F|1:4|4:3|1:5|1:F|1:5|1:3|3:F|1:4|1:8|18:F
46:F|1:1|1:3|72:F
42:F|4:2|1:1|1:5|72:F
42:F|4:A|1:C|73:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
120:F
]] }
  },
  highlight_fill = {
    w = 48, h = 36,
    pal = { rgbm(0.165,0.027,0.169,0.88), rgbm(0.176,0.027,0.176,0.88), rgbm(0.125,0.043,0.133,0.88), rgbm(0.227,0.027,0.227,0.88), rgbm(0.157,0.027,0.161,0.88), rgbm(0.141,0.031,0.145,0.88), rgbm(0.118,0.059,0.125,0.88), rgbm(0.110,0.071,0.118,0.88), rgbm(0.188,0.027,0.188,0.88), rgbm(0.200,0.031,0.200,0.88), rgbm(0.243,0.027,0.243,0.88), rgbm(0.384,0.090,0.388,0.95), rgbm(0.212,0.027,0.212,0.88), rgbm(0.149,0.027,0.153,0.88), rgbm(0.137,0.031,0.145,0.88) },
    rle = {
      "48:0","48:0","48:0","5:0|39:C|4:0","4:0|41:B|3:0","3:0|43:B|2:0",
      "2:0|1:2|43:B|1:C|1:0","2:0|44:4|1:B|1:0","2:0|45:4|1:0","2:0|45:D|1:0",
      "2:0|45:D|1:0","2:0|45:A|1:0","2:0|45:A|1:0","2:0|45:9|1:0","2:0|45:2|1:0",
      "2:0|45:2|1:0","2:0|45:2|1:0","2:0|45:1|1:0","2:0|45:1|1:0","2:0|45:5|1:0",
      "2:0|45:5|1:0","2:0|45:E|1:0","2:0|45:E|1:0","2:0|45:6|1:0","2:0|45:6|1:0",
      "2:0|45:F|1:0","2:0|45:F|1:0","2:0|45:3|1:0","2:0|45:3|1:0",
      "2:0|1:A|43:3|1:7|1:0","2:0|1:C|43:7|1:8|1:0","3:0|43:7|2:0",
      "4:0|41:8|3:0","5:0|1:C|38:8|4:0","48:0","48:0"
    }
  },
      phone = {
    w = 24, h = 24,
    pal = { rgbm(0.153,0.235,0.180,1), rgbm(0.388,0.663,0.345,1), rgbm(0.514,0.749,0.431,1), rgbm(0.235,0.475,0.290,1), rgbm(0.310,0.600,0.318,1) },
    rle = {
      "24:0","24:0","5:0|1:1|1:4|1:1|16:0","4:0|1:4|2:3|1:2|1:4|15:0",
      "4:0|1:4|2:3|1:4|1:5|1:2|1:4|13:0","3:0|1:1|3:3|1:2|1:4|2:5|1:1|12:0",
      "3:0|1:4|2:3|1:2|1:3|2:5|1:2|1:4|12:0","3:0|1:4|2:3|5:2|1:4|12:0",
      "3:0|1:4|3:2|2:5|1:2|1:5|1:1|12:0","3:0|1:1|1:5|2:2|1:5|1:4|1:1|13:0",
      "3:0|1:4|2:2|1:5|1:4|1:1|14:0","3:0|1:1|1:5|1:2|1:5|1:4|1:1|14:0",
      "3:0|1:1|1:4|2:2|1:5|1:4|1:1|14:0","4:0|1:1|1:5|3:2|1:4|1:1|3:0|2:1|8:0",
      "4:0|1:4|1:5|1:2|1:3|1:2|1:5|1:1|3:0|1:2|1:3|1:2|1:5|1:1|6:0",
      "5:0|1:4|1:5|1:2|1:3|1:2|1:5|1:1|1:0|1:4|2:3|2:2|1:5|6:0",
      "6:0|1:1|1:4|1:5|1:2|2:3|1:5|1:4|1:2|2:3|2:5|1:2|1:5|3:0",
      "7:0|1:1|1:4|1:5|1:2|3:3|2:2|2:3|1:5|1:2|1:3|1:1|2:0",
      "7:0|1:1|1:4|1:5|4:2|2:5|4:3|1:1|2:0","8:0|1:1|2:4|1:5|3:2|1:5|1:4|2:5|1:4|2:0",
      "9:0|1:1|2:4|2:5|3:4|1:1|4:0","12:0|2:1|4:4|1:1|5:0","24:0","24:0"
    }
  },
  sms = {
    w = 24, h = 24,
    pal = { rgbm(0.690,0.565,0.365,1), rgbm(0.890,0.722,0.380,1), rgbm(0.984,0.871,0.482,1), rgbm(0.788,0.859,0.902,1), rgbm(0.941,0.941,0.839,1), rgbm(0.906,0.827,0.584,1), rgbm(0.996,0.914,0.573,1), rgbm(0.196,0.157,0.122,1), rgbm(0.243,0.255,0.259,1) },
    rle = {
      "24:0","14:0|1:8|1:0|4:8|4:0","13:0|1:8|7:9|3:0",
      "13:0|1:9|8:4|2:0","13:0|1:4|7:5|1:4|1:9|1:0",
      "12:0|1:8|1:4|7:5|1:4|1:9|1:0","3:0|1:9|8:1|1:9|1:4|7:5|1:4|1:9|1:0",
      "2:0|1:8|1:6|9:5|2:4|3:5|2:4|1:5|1:4|1:9|1:0","2:0|1:1|1:6|2:5|7:7|1:6|7:4|1:1|2:0",
      "2:0|1:1|1:7|1:2|1:6|8:7|1:6|1:4|1:6|1:2|1:1|1:2|1:1|1:8|2:0",
      "2:0|1:1|1:7|1:3|1:2|1:6|1:5|6:7|1:6|1:1|1:6|2:2|1:3|1:6|1:9|2:0",
      "2:0|1:1|1:7|2:3|1:2|1:6|1:5|6:7|1:6|2:2|2:3|1:6|1:9|2:0",
      "2:0|1:1|1:7|1:3|1:7|1:3|2:2|1:5|4:7|1:6|2:2|3:3|1:6|1:8|2:0",
      "2:0|1:1|1:7|4:3|2:2|2:5|1:7|1:6|1:1|1:2|4:3|1:6|1:8|2:0",
      "2:0|1:1|1:7|3:3|1:2|1:6|1:3|1:2|2:6|1:2|1:3|1:6|4:3|1:6|1:9|2:0",
      "2:0|1:1|1:7|2:3|1:2|1:6|1:7|2:3|2:2|2:3|1:7|1:6|3:3|1:2|1:9|2:0",
      "2:0|1:1|1:7|1:3|1:2|1:6|1:7|8:3|1:7|1:6|1:2|1:3|1:2|1:9|2:0",
      "2:0|1:1|1:7|1:2|1:6|11:3|1:7|1:6|1:3|1:2|1:8|2:0",
      "2:0|1:1|1:2|1:6|13:3|1:7|1:6|1:2|1:9|2:0","3:0|1:8|1:1|16:2|1:1|2:0",
      "20:0|1:8|3:0","24:0","24:0","24:0"
    }
  },
  settings = {
    w = 24, h = 24,
    pal = { rgbm(0.14,0.16,0.20,1), rgbm(0.32,0.36,0.42,1), rgbm(0.56,0.61,0.67,1), rgbm(0.78,0.82,0.87,1), rgbm(0.95,0.97,1.00,1), rgbm(0.24,0.16,0.06,1), rgbm(0.56,0.38,0.12,1), rgbm(0.84,0.60,0.18,1), rgbm(0.98,0.80,0.34,1), rgbm(0.16,0.44,0.74,1), rgbm(0.36,0.72,0.96,1) },
    rle = {
      "24:0","24:0","13:0|3:1|8:0","12:0|1:1|3:4|1:1|7:0",
      "11:0|1:1|2:5|2:0|1:1|7:0","11:0|1:1|2:4|2:0|1:4|1:1|6:0",
      "11:0|1:1|3:4|2:5|1:1|6:0","10:0|1:1|4:4|2:3|1:1|6:0",
      "9:0|1:1|3:5|2:3|1:1|8:0","8:0|1:1|3:5|2:3|1:1|1:6|2:6|6:0",
      "7:0|1:1|3:5|2:3|1:1|1:6|1:8|2:9|1:6|5:0",
      "6:0|1:1|3:5|2:3|1:1|1:6|2:8|1:7|2:8|1:6|4:0",
      "5:0|1:1|3:5|2:3|1:1|1:6|1:9|1:8|1:A|1:8|1:9|1:6|4:0",
      "4:0|1:1|3:5|2:3|1:1|1:6|1:8|1:7|1:B|1:7|1:8|1:6|4:0",
      "3:0|1:1|3:5|2:3|1:1|2:6|2:8|1:7|2:8|1:6|4:0",
      "3:0|1:1|1:5|1:A|1:4|1:3|1:1|3:6|1:8|2:9|1:6|5:0",
      "3:0|1:1|1:4|1:B|1:3|1:2|1:1|4:6|2:6|6:0",
      "4:0|1:1|2:3|2:2|1:1|15:0","5:0|4:1|15:0","24:0",
      "24:0","24:0","24:0","24:0"
    }
  },
    games = {
    w = 24, h = 24,
    pal = { rgbm(0.196,0.216,0.255,1), rgbm(0.384,0.427,0.490,1), rgbm(0.647,0.678,0.710,1), rgbm(0.741,0.761,0.780,1), rgbm(0.549,0.557,0.596,1), rgbm(0.600,0.616,0.620,1) },
    rle = {
      "24:0","24:0","24:0","24:0","24:0",
      "4:0|1:6|1:1|3:0|3:1|1:0|1:1|3:0|3:1|4:0",
      "3:0|1:6|1:2|3:4|1:3|6:1|1:4|2:3|1:5|1:1|4:0",
      "3:0|1:2|15:6|1:3|1:2|3:0",
      "2:0|1:1|2:6|1:5|1:2|1:3|8:6|1:3|2:4|1:6|1:3|3:0",
      "2:0|1:4|1:6|1:5|2:2|1:5|1:3|1:6|3:3|2:6|1:3|4:4|1:3|1:2|2:0",
      "2:0|1:4|1:3|4:2|1:5|1:3|1:2|1:3|1:4|1:5|1:3|2:5|1:3|1:4|1:2|1:4|1:2|2:0",
      "2:0|1:5|1:3|1:5|2:2|1:5|2:3|1:4|2:3|1:4|2:3|1:4|1:5|2:4|1:3|1:2|2:0",
      "1:0|1:1|1:4|1:3|1:6|1:5|1:2|1:3|2:5|3:6|1:3|1:2|1:5|1:3|1:2|1:5|1:3|1:5|1:2|2:0",
      "1:0|1:1|1:3|1:5|1:4|2:3|1:4|2:2|1:4|2:3|1:5|2:2|1:3|2:4|3:5|2:0",
      "1:0|1:2|1:3|1:4|1:5|2:2|1:4|2:2|1:5|2:2|1:5|1:2|2:5|1:2|3:5|1:4|1:1|1:0",
      "1:0|1:2|1:3|3:5|2:2|1:5|1:2|1:1|2:0|1:2|1:5|1:2|1:1|1:2|3:5|1:4|1:2|1:0",
      "1:0|1:2|3:4|1:5|1:2|1:1|2:0|1:1|6:0|1:2|4:5|1:1|1:0",
      "1:0|1:2|3:5|1:2|1:1|9:0|1:1|1:2|3:5|1:1|1:0",
      "1:0|1:1|3:2|1:1|12:0|4:2|2:0",
      "2:0|3:1|14:0|3:1|2:0","24:0","24:0","24:0","24:0"
    }
  },
  web = {
    w = 24, h = 24,
    pal = { rgbm(0.208,0.388,0.624,1), rgbm(0.220,0.427,0.675,1), rgbm(0.278,0.529,0.741,1), rgbm(0.447,0.741,0.867,1), rgbm(0.584,0.824,0.902,1), rgbm(0.333,0.620,0.812,1), rgbm(0.376,0.682,0.847,1), rgbm(0.204,0.333,0.471,1) },
    rle = {
      "24:0","8:0|1:8|1:0|2:8|3:0|1:8|8:0",
      "9:0|1:8|1:0|4:1|1:0|1:8|1:0|1:8|6:0",
      "7:0|1:2|2:6|3:7|1:6|2:3|1:0|1:8|6:0",
      "6:0|6:4|1:7|1:4|3:6|1:3|6:0",
      "5:0|2:4|4:5|4:4|2:6|2:3|1:8|4:0",
      "3:0|1:8|1:0|1:4|1:6|1:4|4:5|1:4|1:5|2:4|1:7|1:6|1:3|2:2|1:8|3:0",
      "3:0|1:3|1:4|6:5|3:4|1:7|1:6|1:3|1:6|2:3|4:0",
      "3:0|1:8|1:7|1:4|6:5|4:4|1:7|2:6|1:3|2:2|2:8|1:0",
      "4:0|1:7|1:4|6:5|1:4|1:5|2:4|1:7|3:6|2:2|4:0",
      "2:0|1:3|1:6|1:4|1:5|1:4|4:5|3:4|2:7|1:6|2:3|2:2|1:1|1:8|1:0",
      "1:0|1:8|1:3|2:6|1:4|1:7|4:4|4:7|2:6|2:3|2:2|1:1|2:0",
      "1:0|1:8|1:2|2:3|2:6|3:7|1:4|5:6|1:3|2:2|1:1|1:2|1:1|2:0",
      "2:0|1:3|3:6|1:3|4:7|1:6|2:7|3:6|2:2|1:1|2:2|1:8|1:0",
      "4:0|2:3|1:6|1:3|1:6|3:7|1:6|1:7|3:6|1:3|2:2|1:1|1:2|1:0|1:8|1:0",
      "3:0|1:8|2:3|2:6|1:3|3:6|5:3|1:1|1:2|1:1|1:2|1:3|2:8|1:0",
      "2:0|2:8|1:1|1:2|2:3|1:2|6:3|1:2|3:1|1:2|1:3|1:1|3:0",
      "3:0|1:8|1:0|1:2|3:1|3:3|4:2|3:1|1:2|1:3|1:0|1:8|3:0",
      "6:0|4:1|2:2|5:1|1:2|2:3|6:0",
      "7:0|2:2|7:1|1:2|1:3|1:6|7:0",
      "7:0|1:1|1:2|1:1|5:2|2:3|8:0",
      "10:0|4:1|10:0","10:0|1:8|1:0|4:8|1:8|7:0","24:0"
    }
  },
    camera = {
    w = 24, h = 24,
    pal = { rgbm(0.408,0.443,0.478,1), rgbm(0.522,0.549,0.584,1), rgbm(0.600,0.631,0.663,1), rgbm(0.749,0.765,0.780,1), rgbm(0.816,0.831,0.839,1), rgbm(0.698,0.714,0.725,1), rgbm(0.722,0.741,0.757,1), rgbm(0.224,0.271,0.325,1) },
    rle = {
      "24:0","24:0","24:0","5:0|1:8|18:0",
      "7:0|1:8|1:0|1:8|14:0","3:0|1:8|1:1|1:2|1:1|1:0|1:8|2:2|1:8|3:0|4:8|5:0",
      "1:0|1:8|3:3|1:6|2:3|4:4|4:7|1:4|2:7|2:6|1:2|1:8|1:0",
      "1:0|1:1|6:5|1:4|1:6|6:4|1:7|1:3|1:6|1:7|1:3|1:6|1:1|1:0",
      "1:0|1:1|1:7|2:4|2:6|1:4|1:3|1:1|2:4|3:7|1:4|2:3|2:5|1:6|1:3|1:1|1:0",
      "2:0|1:4|1:5|1:6|1:2|1:6|1:4|1:7|1:4|1:7|1:3|2:6|2:3|1:7|1:6|1:7|1:4|1:6|1:3|1:1|1:0",
      "2:0|2:5|1:7|1:2|1:6|2:4|1:6|1:7|1:5|1:4|2:6|1:7|1:3|3:4|1:7|1:3|1:1|1:0",
      "2:0|2:5|1:7|1:2|1:6|1:4|1:7|1:6|1:5|1:3|1:2|1:1|1:0|1:2|1:6|1:2|2:7|1:6|1:3|1:1|1:0",
      "2:0|2:5|1:7|1:2|1:6|1:4|1:6|1:5|2:3|1:5|1:1|2:0|1:3|1:2|1:3|1:4|1:7|1:3|1:1|1:0",
      "2:0|2:5|1:7|1:2|1:6|1:4|1:3|1:4|1:1|1:3|1:1|2:0|1:1|2:2|1:3|1:4|1:7|1:3|1:1|1:0",
      "2:0|2:5|1:7|1:2|1:3|1:4|1:3|1:6|1:1|2:0|1:8|1:1|2:2|2:3|1:4|1:7|1:3|1:1|1:0",
      "2:0|2:5|1:7|1:2|1:3|1:4|1:6|1:3|1:2|2:0|1:1|1:3|1:2|1:7|1:2|1:3|1:4|1:7|1:3|1:1|1:0",
      "2:0|2:5|1:7|1:2|1:3|2:7|1:2|1:3|1:2|2:1|1:2|1:4|1:3|1:2|2:7|1:6|1:3|1:1|1:0",
      "1:0|1:1|2:5|1:7|1:2|1:3|3:7|4:2|2:3|1:2|1:6|1:4|3:3|1:1|1:0",
      "1:0|1:1|3:6|1:2|1:3|4:7|1:3|3:2|1:3|1:6|1:4|1:7|1:3|1:6|1:3|1:1|1:0",
      "1:8|1:0|2:1|18:2|1:0|1:8","5:8|1:0|16:8|1:8|1:0","24:0","24:0","24:0"
    }
  },
  contacts = {
    w = 24, h = 24,
    pal = { rgbm(0.561,0.314,0.192,1), rgbm(0.584,0.357,0.212,1), rgbm(0.729,0.439,0.239,1), rgbm(0.765,0.506,0.278,1), rgbm(0.725,0.600,0.475,1), rgbm(0.776,0.475,0.251,1), rgbm(0.796,0.494,0.255,1), rgbm(0.227,0.125,0.086,1), rgbm(0.235,0.169,0.141,1), rgbm(0.373,0.373,0.294,1) },
    rle = {
      "24:0","7:0|1:8|16:0","4:0|1:1|1:2|1:1|11:4|1:9|5:0",
      "2:0|1:8|1:9|1:3|2:2|1:4|10:7|1:2|1:8|4:0",
      "2:0|1:8|1:9|1:3|2:2|1:4|10:7|2:3|1:1|3:0",
      "2:0|1:8|1:9|3:2|1:4|10:7|1:3|1:7|1:2|3:0",
      "3:0|1:9|3:2|1:4|4:7|2:6|4:7|1:3|1:7|1:2|3:0",
      "3:0|1:9|3:2|1:4|3:7|1:2|1:1|1:2|1:6|3:7|1:3|1:7|1:1|3:0",
      "3:0|1:9|3:2|1:4|2:7|1:6|1:1|1:2|1:1|1:3|3:7|2:2|1:9|3:0",
      "3:0|1:9|1:2|2:1|1:4|2:7|1:6|1:2|2:1|1:3|3:7|1:2|1:A|1:9|1:8|2:0",
      "2:0|1:8|1:9|1:2|2:1|1:4|3:7|1:3|1:2|1:3|3:6|1:7|1:2|2:A|3:0",
      "2:0|1:8|1:9|1:2|2:1|1:4|2:6|1:3|3:1|1:2|2:6|1:7|1:2|2:A|1:8|2:0",
      "3:0|1:9|1:2|2:1|1:4|1:7|1:3|5:1|1:2|2:6|1:2|2:A|3:0",
      "3:0|1:9|1:2|2:1|1:4|1:7|1:3|5:1|1:2|2:7|1:2|1:A|1:9|1:8|2:0",
      "3:0|1:9|1:2|2:1|1:4|3:6|4:3|3:6|1:2|2:A|1:8|2:0",
      "2:0|1:8|1:9|1:2|2:1|11:6|1:2|2:A|1:8|2:0",
      "2:0|1:8|1:9|1:2|2:1|9:6|2:3|1:2|2:A|1:8|2:0",
      "2:0|1:8|1:9|1:2|2:1|8:6|3:3|1:2|2:A|1:8|2:0",
      "3:0|1:9|3:1|6:6|5:3|1:1|1:9|4:0",
      "3:0|1:9|2:1|1:9|10:1|2:2|1:9|4:0",
      "2:0|1:8|1:9|1:1|13:5|1:4|1:9|4:0",
      "3:0|1:9|1:1|1:2|11:5|1:4|1:1|1:9|1:8|3:0",
      "4:0|1:9|14:8|5:0","5:0|1:8|12:0|1:8|5:0"
    }
  },
    calendar = {
    w = 24, h = 24,
    pal = { rgbm(0.494,0.494,0.494,1), rgbm(0.729,0.278,0.271,1), rgbm(0.851,0.851,0.851,1), rgbm(0.988,0.988,0.988,1), rgbm(1.000,1.000,1.000,1), rgbm(0.961,0.898,0.898,1), rgbm(0.973,0.969,0.969,1), rgbm(0.831,0.776,0.773,1), rgbm(0.831,0.824,0.824,1), rgbm(0.631,0.631,0.631,1), rgbm(0.886,0.886,0.886,1), rgbm(0.929,0.929,0.929,1), rgbm(0.906,0.337,0.184,1), rgbm(0.878,0.341,0.251,1), rgbm(0.447,0.275,0.282,1) },
    rle = {
      "24:0","5:0|1:E|1:0|2:0|1:E|1:0|3:0|1:0|9:0",
      "3:0|1:F|1:0|2:D|1:F|1:0|2:D|1:0|1:0|1:D|1:0|1:0|2:D|1:F|1:0|4:0",
      "2:0|1:F|1:0|1:C|1:D|1:3|2:C|1:3|1:D|2:C|1:3|2:C|1:D|1:3|2:C|1:F|1:E|2:0",
      "3:0|1:E|1:0|2:1|2:D|2:1|2:D|2:1|1:D|2:1|2:D|2:1|1:C|1:0|1:E|1:0",
      "2:0|1:E|1:0|3:1|1:C|2:1|1:C|3:1|1:C|3:1|1:C|2:1|1:C|1:0|1:F|1:0",
      "2:0|1:F|1:0|17:1|1:C|1:0|1:F|1:0",
      "2:0|1:F|1:0|1:C|16:2|1:C|1:0|1:E|1:0",
      "2:0|1:F|1:E|1:3|3:7|3:6|5:7|1:6|3:7|1:6|1:D|1:0|1:F|1:0",
      "2:0|1:F|1:E|1:6|5:5|1:4|1:6|1:4|1:6|1:4|1:6|1:7|2:6|1:5|1:7|1:D|1:C|1:F|1:0",
      "2:0|1:F|1:E|1:6|5:5|1:4|1:3|1:7|1:3|1:7|2:6|2:3|1:5|1:7|1:D|1:C|1:F|1:0",
      "2:0|1:F|1:0|1:6|1:5|1:7|1:6|1:4|3:6|1:7|1:6|1:4|1:7|1:4|1:7|1:6|1:5|1:6|1:D|1:C|1:F|1:0",
      "2:0|1:F|1:0|1:6|1:5|1:6|1:3|1:7|1:3|1:6|1:3|1:7|1:3|1:6|1:3|1:6|2:3|1:5|1:7|1:D|1:C|1:F|1:0",
      "2:0|1:F|1:E|1:6|1:5|1:4|2:7|1:3|1:7|1:6|1:4|1:7|1:4|1:7|1:4|2:7|1:5|1:7|1:D|1:C|1:F|1:0",
      "2:0|1:F|1:E|1:6|1:5|1:6|1:3|1:7|1:3|1:7|1:3|1:7|1:3|1:6|1:3|1:6|1:3|1:2|1:5|1:6|1:D|1:C|1:F|1:0",
      "2:0|1:F|1:0|1:6|1:5|1:4|1:7|1:4|1:7|1:4|1:7|5:4|1:7|1:6|1:5|1:3|1:D|1:C|1:F|1:0",
      "2:0|1:0|1:C|1:6|1:5|1:6|1:3|1:7|1:3|1:7|1:3|1:7|4:5|2:6|1:3|1:D|1:3|1:C|1:F|1:0",
      "2:0|1:0|1:D|1:4|1:5|1:7|1:6|1:4|1:7|1:4|1:6|1:4|3:5|1:4|1:6|1:7|3:3|1:C|1:F|1:0",
      "1:F|1:0|1:3|12:5|1:7|3:3|1:6|1:3|1:C|1:F|1:0",
      "2:0|1:0|1:D|13:3|1:2|1:3|2:6|1:3|1:C|1:F|1:0",
      "3:0|1:0|1:C|1:2|15:3|1:2|1:0|1:F|1:0",
      "3:0|1:F|1:C|12:D|2:C|1:D|1:C|1:0|1:E|1:0",
      "4:0|1:F|15:0|1:F|1:0|1:E|1:0","1:F|23:0"
    }
  },
  music = {
    w = 24, h = 24,
    pal = { rgbm(0.333,0.169,0.133,1), rgbm(0.416,0.329,0.325,1), rgbm(0.941,0.580,0.212,1), rgbm(0.894,0.663,0.388,1), rgbm(0.659,0.380,0.216,1), rgbm(0.839,0.455,0.204,1), rgbm(0.078,0.184,0.247,1) },
    rle = {
      "1:0|2:0|6:0|6:0|1:0|4:0|4:0",
      "2:0|1:0|3:0|1:0|1:0|6:5|1:1|1:0|1:0|5:0|1:0",
      "1:0|2:0|2:0|1:0|1:5|1:6|5:4|2:6|1:5|1:1|1:0|4:0",
      "1:0|3:0|1:0|1:1|2:6|2:2|5:7|1:2|2:6|1:1|1:0|4:0",
      "1:0|3:0|1:0|1:0|2:6|3:7|4:0|2:7|1:5|1:6|1:1|1:0|3:0",
      "1:0|3:0|1:5|1:6|1:1|1:7|7:0|1:7|1:6|1:5|3:0",
      "2:0|1:0|1:1|1:5|1:6|1:0|1:0|1:0|2:0|2:0|2:1|2:5|1:1|1:5|1:6|1:1|1:0|2:0",
      "3:0|1:2|1:5|1:1|1:0|1:0|2:1|1:5|4:4|1:3|2:1|1:5|1:2|1:0|2:0",
      "3:0|2:2|1:0|1:1|1:5|5:4|4:3|1:1|1:0|2:2|3:0",
      "2:0|1:0|2:2|1:7|1:1|3:4|7:3|1:1|1:7|2:2|3:0",
      "2:0|1:0|1:5|3:2|1:4|3:3|2:6|1:5|1:1|1:5|1:3|3:2|1:5|3:0",
      "2:0|1:0|1:2|2:4|2:2|1:4|1:6|1:5|1:1|4:0|1:5|1:3|1:1|1:2|2:4|1:5|2:0",
      "2:0|1:0|1:5|2:4|2:2|1:4|1:5|3:0|3:0|1:5|1:3|1:1|2:2|1:3|1:6|2:0",
      "2:0|1:0|1:5|1:3|1:5|2:2|1:3|1:5|5:0|1:5|1:3|1:1|2:2|1:3|1:5|2:0",
      "2:0|1:0|1:1|1:6|1:5|1:7|1:2|1:3|1:5|4:0|1:5|1:3|1:2|1:7|1:2|1:6|1:1|2:0",
      "2:0|1:0|1:0|1:5|1:2|1:7|1:2|1:3|1:5|4:0|1:5|1:3|1:1|1:7|1:2|1:5|3:0",
      "3:0|2:0|1:0|1:7|1:1|1:3|1:5|4:0|2:5|1:6|1:3|1:1|2:7|3:0",
      "1:0|2:0|1:0|2:0|1:1|1:3|1:5|3:0|1:5|2:4|1:3|1:6|1:1|1:0|4:0",
      "3:0|1:0|1:5|2:6|1:3|1:5|2:0|1:1|1:3|1:4|2:3|1:6|1:1|6:0",
      "3:0|1:5|2:4|2:3|1:5|1:0|1:0|1:1|1:6|2:3|1:6|1:5|1:0|6:0",
      "1:0|1:0|1:0|1:6|1:4|2:3|1:6|1:5|1:0|1:0|1:0|1:1|3:5|1:0|1:0|6:0",
      "3:0|1:5|3:6|1:5|1:1|1:0|1:0|1:0|2:0|2:0|1:0|1:0|6:0",
      "1:0|1:0|1:0|1:0|3:5|1:1|1:0|1:0|1:0|1:0|4:0|2:0|1:0|2:0|3:0",
      "2:0|1:0|1:0|3:0|1:0|11:0|1:0|3:0|1:0"
    }
  }
}







local function k800DrawWallpaper(lcdX, lcdY, lcdW, lcdH, isLockScreen)
  local wIdx = STATE.k800WallIdx or 1
  local spr = nil
  if wIdx == 2 and isLockScreen then
    spr = K800_SPRITES.boot_k800_splash
  else
    local fIdx = (math.floor(STATE.clock * 4.5) % 6) + 1
    spr = K800_SPRITES["wallpaper_k800_nightshot_anim_" .. tostring(fIdx)]
  end
  if spr then
    UTIL.drawBakedSprite(spr, lcdX, lcdY, lcdW / spr.w, lcdH / spr.h, lcdX, lcdY, lcdX + lcdW, lcdY + lcdH)
  end
end


SKINS.se_k800i = {
  name = "Sony Ericsson K800i",
  palette = {
    chassisBg     = rgbm(0.075, 0.08, 0.09, 0.99),
    chassisBorder = rgbm(0.02, 0.025, 0.03, 1.00),
    accent        = rgbm(0.16, 0.68, 0.94, 1.00),
    titleText     = rgbm(0.92, 0.94, 0.97, 1.00),
    lcdBg         = rgbm(0.05, 0.12, 0.24, 0.99),
    lcdFlash      = rgbm(0.16, 0.36, 0.58, 1.00),
    lcdBorder     = rgbm(0.03, 0.04, 0.05, 1.00),
    lcdInk        = rgbm(0.97, 0.99, 1.00, 1.00),
    lcdInkDim     = rgbm(0.66, 0.84, 0.98, 0.94)
  },
  metrics = {
    miniW   = 236,
    miniH   = 74,
    miniLcd = { x = 14, y = 26, w = 208, h = 40 },
    fullW   = 216,
    fullH   = 468,
    fullLcd = { x = 25, y = 58, w = 166, h = 194 },
    keypadY = 274,
    navH    = 58,
    keypadH = 182
  },

  drawChassis = function(x0, y0, w, h, pal)
    local midX = x0 + w * 0.5
    local rimDark = rgbm(0.02, 0.022, 0.028, 0.99)
    local silvTop = rgbm(0.84, 0.87, 0.91, 1.00)
    local silvMid = rgbm(0.62, 0.65, 0.70, 1.00)
    local bezChar = rgbm(0.13, 0.14, 0.16, 1.00)
    local bezEdge = rgbm(0.24, 0.26, 0.30, 1.00)

    if not STATE.expanded then
      ui.drawRectFilled(vec2(x0 - 1.5, y0 - 1.5), vec2(x0 + w + 1.5, y0 + h + 1.5), rimDark, UTIL.sc(8))
      ui.drawRectFilled(vec2(x0, y0), vec2(x0 + w, y0 + h), pal.chassisBg, UTIL.sc(7))
      ui.drawRectFilled(vec2(x0 + 2, y0), vec2(x0 + w - 2, y0 + UTIL.sc(3)), silvMid, UTIL.sc(2))
      UTIL.drawTxt(vec2(x0 + UTIL.sc(14), y0 + UTIL.sc(6)), "Sony Ericsson", pal.titleText, 11)
    else
      local rMon = UTIL.sc(8)
      -- 1. Monolithic dark gunmetal/obsidian body
      ui.drawRectFilled(vec2(x0 - 1.5, y0 - 1.5), vec2(x0 + w + 1.5, y0 + h + 1.5), rimDark, rMon + 1)
      ui.drawRectFilled(vec2(x0, y0), vec2(x0 + w, y0 + h), pal.chassisBg, rMon)

      -- 2. Brushed silver top/bottom caps & slender vertical side pinstripes
      ui.drawRectFilled(vec2(x0 + UTIL.sc(4), y0), vec2(x0 + w - UTIL.sc(4), y0 + UTIL.sc(3.2)), silvTop, UTIL.sc(1.5))
      ui.drawRectFilled(vec2(x0 + UTIL.sc(4), y0 + h - UTIL.sc(3.2)), vec2(x0 + w - UTIL.sc(4), y0 + h), silvMid, UTIL.sc(1.5))
      ui.drawRectFilled(vec2(x0 + UTIL.sc(1.5), y0 + UTIL.sc(5)), vec2(x0 + UTIL.sc(3.2), y0 + h - UTIL.sc(5)), silvMid, 0)
      ui.drawRectFilled(vec2(x0 + w - UTIL.sc(3.2), y0 + UTIL.sc(5)), vec2(x0 + w - UTIL.sc(1.5), y0 + h - UTIL.sc(5)), silvMid, 0)

      -- 3. Top Earpiece/Camera Stadium Bar + Two Flanking Horizontal Silver Sensor Slots
      local barW, barH = UTIL.sc(88), UTIL.sc(14)
      local barX, barY = midX - barW * 0.5, y0 + UTIL.sc(11)
      local senW, senH = UTIL.sc(12), UTIL.sc(3)
      local senY = barY + (barH - senH) * 0.5
      ui.drawRectFilled(vec2(barX - senW - UTIL.sc(8), senY), vec2(barX - UTIL.sc(8), senY + senH), silvMid, UTIL.sc(1.5))
      ui.drawRectFilled(vec2(barX + barW + UTIL.sc(8), senY), vec2(barX + barW + UTIL.sc(8) + senW, senY + senH), silvMid, UTIL.sc(1.5))

      ui.drawRectFilled(vec2(barX, barY), vec2(barX + barW, barY + barH), bezChar, barH * 0.5)
      ui.drawRect(vec2(barX, barY), vec2(barX + barW, barY + barH), silvMid, barH * 0.5, 1.0)
      for r = 0, 1 do
        for c = 0, 7 do
          local dx = barX + UTIL.sc(10) + c * UTIL.sc(5.4)
          local dy = barY + UTIL.sc(4.8) + r * UTIL.sc(4.4)
          ui.drawCircleFilled(vec2(dx, dy), UTIL.sc(1.0), rimDark, 6)
        end
      end
      local camX = barX + barW - UTIL.sc(13)
      local camY = barY + barH * 0.5
      ui.drawCircleFilled(vec2(camX, camY), UTIL.sc(5.2), rimDark, 14)
      ui.drawCircleFilled(vec2(camX, camY), UTIL.sc(2.5), rgbm(0.12, 0.26, 0.48, 1.00), 12)
      ui.drawCircleFilled(vec2(camX - 0.8, camY - 0.8), UTIL.sc(0.9), silvTop, 8)

      -- 4. Dark Charcoal/Black Screen Surround Bezel
      local bL, bR = x0 + UTIL.sc(10), x0 + w - UTIL.sc(10)
      local bT, bB = y0 + UTIL.sc(34), y0 + UTIL.sc(272)
      ui.drawRectFilled(vec2(bL, bT), vec2(bR, bB), bezChar, UTIL.sc(6))
      ui.drawRect(vec2(bL, bT), vec2(bR, bB), bezEdge, UTIL.sc(6), 1.0)

      local seM = UTIL.measure("Sony Ericsson", 11)
      UTIL.drawTxt(vec2(midX - seM.x * 0.5, bT + UTIL.sc(5)), "Sony Ericsson", silvMid, 11)

      local csM = UTIL.measure("Cyber-shot", 10)
      UTIL.drawTxt(vec2(midX - csM.x * 0.5, bB - UTIL.sc(15)), "Cyber-shot", silvMid, 10)

      local lx, ly = x0 + UTIL.sc(25), y0 + UTIL.sc(58)
      local lw, lh = UTIL.sc(166), UTIL.sc(194)
      ui.drawRectFilled(vec2(lx - 1.5, ly - 1.5), vec2(lx + lw + 1.5, ly + lh + 1.5), rimDark, 0)
    end

    local expLbl = STATE.expanded and "_" or "+"
    local eHov, eClk = UTIL.zoneHit(x0 + w - UTIL.sc(42), y0 + UTIL.sc(7), UTIL.sc(15), UTIL.sc(14))
    ui.drawRectFilled(vec2(x0 + w - UTIL.sc(42), y0 + UTIL.sc(7)), vec2(x0 + w - UTIL.sc(27), y0 + UTIL.sc(21)), eHov and silvMid or rimDark, UTIL.sc(3))
    UTIL.drawTxt(vec2(x0 + w - UTIL.sc(37), y0 + UTIL.sc(6)), expLbl, eHov and rimDark or pal.titleText, 10)
    if eClk then SKELETON.dispatch("TOGGLE_EXPAND") end

    local cHov, cClk = UTIL.zoneHit(x0 + w - UTIL.sc(24), y0 + UTIL.sc(7), UTIL.sc(15), UTIL.sc(14))
    ui.drawRectFilled(vec2(x0 + w - UTIL.sc(24), y0 + UTIL.sc(7)), vec2(x0 + w - UTIL.sc(9), y0 + UTIL.sc(21)), cHov and rgbm(0.85, 0.25, 0.25, 1.0) or rimDark, UTIL.sc(3))
    UTIL.drawTxt(vec2(x0 + w - UTIL.sc(19), y0 + UTIL.sc(7)), "X", pal.titleText, 10)
    if cClk then STATE.open = false return false end

    local g = UTIL.sc(8)
    ui.drawTriangleFilled(
      vec2(x0 + w - 5, y0 + h - 5),
      vec2(x0 + w - 5 - g, y0 + h - 5),
      vec2(x0 + w - 5, y0 + h - 5 - g),
      silvMid
    )
    return true
  end,
    drawScreen = function(lcdX, lcdY, lcdW, lcdH, pal)
    if not STATE.expanded then
      SKELETON.drawScreen(lcdX, lcdY, lcdW, lcdH, pal)
      return
    end
    if (STATE.bootTimer or 0) > 0 then BOOT.draw(lcdX, lcdY, lcdW, lcdH, pal); return end

    local shd = rgbm(0.02, 0.06, 0.14, 0.85)
    local function drawOutlinedTxt(pos, str, col, basePx, forceMain)
      local f = forceMain and ui.Font.Main or UTIL.pickFont(basePx)
      if f then ui.pushFont(f) end
      for _, off in ipairs({ vec2(-1, 0), vec2(1, 0), vec2(0, -1), vec2(0, 1), vec2(1.2, 1.2) }) do
        ui.setCursor(pos + off)
        ui.textColored(str, shd)
      end
      ui.setCursor(pos)
      ui.textColored(str, col)
      if f then ui.popFont() end
    end

    if STATE.screen == "IDLE" then
      if (STATE.seIdleTimer or 0) > 8.0 then STATE.seAsleep = true end

      local _, scrClk = UTIL.zoneHit(lcdX, lcdY, lcdW, lcdH)
      if scrClk and STATE.seAsleep then
        STATE.seAsleep = false
        STATE.seIdleTimer = 0
      end

      k800DrawWallpaper(lcdX, lcdY, lcdW, lcdH, true)
      local sx, sy = lcdW / 240.0, lcdH / 320.0
      local stSpr = K800_SPRITES.k800_status_bar
      if stSpr then UTIL.drawBakedSprite(stSpr, lcdX, lcdY, lcdW / stSpr.w, (24 * sy) / stSpr.h, lcdX, lcdY, lcdX + lcdW, lcdY + lcdH) end
      local skSpr = K800_SPRITES.k800_softkey_bar
      if skSpr then UTIL.drawBakedSprite(skSpr, lcdX, lcdY + 290 * sy, lcdW / skSpr.w, (30 * sy) / skSpr.h, lcdX, lcdY, lcdX + lcdW, lcdY + lcdH) end
      local sigBaseY = lcdY + 20 * sy
      ui.drawRectFilled(vec2(lcdX + 4 * sx, sigBaseY + 1 * sy), vec2(lcdX + 27 * sx, sigBaseY + 3 * sy), rgbm(0.08, 0.34, 0.72, 1.00), 0)
      for s = 1, 5 do
        local sh = (4 + s * 2.6) * sy
        local bx = lcdX + (4 + (s - 1) * 5) * sx
        ui.drawRectFilled(vec2(bx, sigBaseY - sh), vec2(bx + 3.5 * sx, sigBaseY), pal.lcdInk, 0)
      end

      local batX, batY = lcdX + 206 * sx, lcdY + 6 * sy
      local batW, batH = 28 * sx, 12 * sy
      ui.drawRect(vec2(batX, batY), vec2(batX + batW, batY + batH), pal.lcdInk, 1, 1.1)
      ui.drawRectFilled(vec2(batX + batW, batY + 3 * sy), vec2(batX + batW + 3 * sx, batY + 9 * sy), pal.lcdInk, 0)
      ui.drawRectFilled(vec2(batX + 2 * sx, batY + 2 * sy), vec2(batX + batW - 2 * sx, batY + batH - 2 * sy), rgbm(0.22, 0.90, 0.36, 1.00), 0)

      -- Text fields 1 & 2 (y = 34..56 and y = 58..80)
      local c1M = UTIL.measure("NL KPN", 13)
      drawOutlinedTxt(vec2(lcdX + (lcdW - c1M.x) * 0.5, lcdY + 34 * sy), "NL KPN", pal.lcdInk, 13, false)

      local simStr = UTIL.formatPhone(STATE.myNum)
      local c2M = UTIL.measure(simStr, 11)
      drawOutlinedTxt(vec2(lcdX + (lcdW - c2M.x) * 0.5, lcdY + 58 * sy), simStr, pal.lcdInk, 11, false)

      -- Text fields 11 & 12: Right-aligned to x2 = 236 at y = 210..234 and y = 238..262
      local rightX2 = lcdX + 236 * sx
      local simClk = UTIL.getSimTimeStrings()
      local tStr = simClk.ampm
      if ui.Font.Main then ui.pushFont(ui.Font.Main) end
      local tM = ui.measureText(tStr)
      if ui.Font.Main then ui.popFont() end
      drawOutlinedTxt(vec2(rightX2 - tM.x, lcdY + 210 * sy), tStr, pal.lcdInk, 15, true)

      local dStr = simClk.dLong
      local dM = UTIL.measure(dStr, 11)
      drawOutlinedTxt(vec2(rightX2 - dM.x, lcdY + 238 * sy), dStr, pal.lcdInk, 11, false)

      -- SoftKeys (y = 290..320, h = 30px)
      local tabW, tabH = 78 * sx, 26 * sy
      local tabY = lcdY + 292 * sy
      local darkTabTxt = rgbm(0.14, 0.18, 0.24, 1.00)

      local lTabX = lcdX + 6 * sx
      local lHov, lClk = UTIL.zoneHit(lTabX, tabY, tabW, tabH)
      if not K800_SPRITES.k800_softkey_bar then
        ui.drawRectFilled(vec2(lTabX, tabY), vec2(lTabX + tabW, tabY + tabH), rgbm(1, 1, 1, lHov and 0.92 or 0.78), UTIL.sc(3))
      end
      local cLblM = UTIL.measure("Calls", 11)
      UTIL.drawTxt(vec2(lTabX + (tabW - cLblM.x) * 0.5, tabY + (tabH - cLblM.y) * 0.5), "Calls", lHov and pal.accent or pal.lcdInk, 11)
      if lClk and not STATE.seAsleep then
        STATE.screen = "PHONE"; STATE.subIdx = 1; UTIL.playChirp()
      end

      local rTabX = lcdX + lcdW - tabW - 6 * sx
      local rHov, rClk = UTIL.zoneHit(rTabX, tabY, tabW, tabH)
      if not K800_SPRITES.k800_softkey_bar then
        ui.drawRectFilled(vec2(rTabX, tabY), vec2(rTabX + tabW, tabY + tabH), rgbm(1, 1, 1, rHov and 0.92 or 0.78), UTIL.sc(3))
      end
      local mLblM = UTIL.measure("Menu", 11)
      UTIL.drawTxt(vec2(rTabX + (tabW - mLblM.x) * 0.5, tabY + (tabH - mLblM.y) * 0.5), "Menu", rHov and pal.accent or pal.lcdInk, 11)
  
      if rClk and not STATE.seAsleep then
        SKELETON.dispatch("HOME")
      end

      if STATE.seAsleep then
        ui.drawRectFilled(vec2(lcdX, lcdY), vec2(lcdX + lcdW, lcdY + lcdH), rgbm(0.01, 0.02, 0.04, 0.80), 0)
        local slpY = lcdY + lcdH * 0.44
        ui.drawRectFilled(vec2(lcdX + 4, slpY), vec2(lcdX + lcdW - 4, slpY + UTIL.sc(18)), rgbm(0.75, 0.82, 0.88, 0.16), 2)
        local slpTxt = simClk.ampm .. "  [KEY TO WAKE]"
        local slpM = UTIL.measure(slpTxt, 10)
        UTIL.drawTxt(vec2(lcdX + (lcdW - slpM.x) * 0.5, slpY + UTIL.sc(3)), slpTxt, rgbm(0.85, 0.92, 0.98, 0.52), 10)
      end
      UTIL.drawK800TftGlass(lcdX, lcdY, lcdW, lcdH)
      return
    end
    -- Active Sony Ericsson DB2020 240x320 Layout (StatusRow 24px, Title 71px, SoftKeys 30px)
    local bgCol = (STATE.flashTimer > 0) and pal.lcdFlash or pal.lcdBg
    ui.drawRectFilled(vec2(lcdX, lcdY), vec2(lcdX + lcdW, lcdY + lcdH), bgCol, 0)
    if STATE.screen == "HOME" then
      k800DrawWallpaper(lcdX, lcdY, lcdW, lcdH)
    end

    local sx, sy = lcdW / 240.0, lcdH / 320.0
    local statusH = 24 * sy
    local titleFullH = 71 * sy
    local softH = 30 * sy
    local ix, iy = lcdX + 4 * sx, lcdY + statusH
    local iw, ih = lcdW - 8 * sx, lcdH - statusH

    -- StatusRow (y = 0..24): Left field 2 (x = 1..31), Right battery field 3 (x = 203..239)
    local sigBaseY = lcdY + 20 * sy
    for b = 1, 5 do
      local bh = (4 + b * 2.6) * sy
      ui.drawRectFilled(vec2(lcdX + (4 + (b - 1) * 5) * sx, sigBaseY - bh), vec2(lcdX + (7.5 + (b - 1) * 5) * sx, sigBaseY), pal.lcdInk, 0)
    end
    local batX, batY = lcdX + 206 * sx, lcdY + 6 * sy
    local batW, batH = 28 * sx, 12 * sy
    ui.drawRect(vec2(batX, batY), vec2(batX + batW, batY + batH), pal.lcdInk, 1, 1.0)
    ui.drawRectFilled(vec2(batX + batW, batY + 3 * sy), vec2(batX + batW + 3 * sx, batY + 9 * sy), pal.lcdInk, 0)
    ui.drawRectFilled(vec2(batX + 2 * sx, batY + 2 * sy), vec2(batX + batW - 2 * sx, batY + batH - 2 * sy), rgbm(0.24, 0.90, 0.38, 1.00), 0)

    local miniClk = UTIL.getSimTimeStrings().ampm
    local mcM = UTIL.measure(miniClk, 10)
    UTIL.drawTxt(vec2(lcdX + 200 * sx - mcM.x, lcdY + (statusH - mcM.y) * 0.5), miniClk, pal.lcdInkDim, 10)

    local lLbl, rLbl = "Select", "Back"

    if STATE.screen == "HOME" then
      local tbSpr = K800_SPRITES.k800_title_bar
      if tbSpr then UTIL.drawBakedSprite(tbSpr, lcdX, lcdY + statusH, lcdW / tbSpr.w, (47 * sy) / tbSpr.h, lcdX, lcdY, lcdX + lcdW, lcdY + lcdH) end
      local menuLabels = {
        [1] = "Phone", [2] = "Messaging", [3] = "Settings", [4] = "Games"
      }
      local titleStr = menuLabels[STATE.menuIdx] or "Menu"
      local tm = UTIL.measure(titleStr, 13)
      UTIL.drawTxt(vec2(lcdX + (lcdW - tm.x) * 0.5, lcdY + 34 * sy), titleStr, pal.lcdInk, 13)

      -- 3x3 Desktop Grid (inset 6px so 82x62 highlight pill & enlarged icon stay strictly inside LCD)
      local gridPadX = 6 * sx
      local gridX = lcdX + gridPadX
      local gridW = lcdW - gridPadX * 2
      local gridTop = lcdY + titleFullH + 2 * sy
      local gridH = (lcdY + lcdH - softH - 2 * sy) - gridTop
      local cellW = gridW / 3.0
      local cellH = gridH / 3.0
      local hlW, hlH = 82 * sx, 62 * sy

      local tiles = {
        { kind = "phone",    app = 1 },   { kind = "sms",      app = 2 },   { kind = "web",      app = nil },
        { kind = "settings", app = 3 },   { kind = "games",    app = 4 },   { kind = "camera",   app = nil },
        { kind = "contacts", app = nil }, { kind = "calendar", app = nil }, { kind = "music",    app = nil }
      }

      for idx, t in ipairs(tiles) do
        local c = (idx - 1) % 3
        local r = math.floor((idx - 1) / 3)
        local cx = gridX + (c + 0.5) * cellW
        local cy = gridTop + (r + 0.5) * cellH
        local hov, clk = UTIL.zoneHit(cx - cellW * 0.5, cy - cellH * 0.5, cellW, cellH)
        if hov and t.app then STATE.menuIdx = t.app end
        local sel = (t.app ~= nil and STATE.menuIdx == t.app)

        if sel then
          local hlSpr = K800_SPRITES.k800_desktop_highlight or K800_SPRITES.highlight_fill
          UTIL.drawBakedSprite(hlSpr, cx - hlW * 0.5, cy - hlH * 0.5, hlW / hlSpr.w, hlH / hlSpr.h, lcdX, lcdY, lcdX + lcdW, lcdY + lcdH)
        end
        local spr = K800_SPRITES[t.kind]
        if spr then
          local basePx = (sel and 52 or 42) * math.min(sx, sy) / math.max(spr.w, spr.h)
          local sw, sh = spr.w * basePx, spr.h * basePx
          UTIL.drawBakedSprite(spr, cx - sw * 0.5, cy - sh * 0.5, basePx, basePx, lcdX, lcdY, lcdX + lcdW, lcdY + lcdH)
        end
        if clk then
          if t.app then SKELETON.dispatch("SOFTKEY_L") else UTIL.playChirp() end
        end
      end

    else
      -- DB2020 TabMenuBar (y = 0..71): unselected 33px (y = 38..71), selected 39px pop-up (y = 32..71) with 11px overlap
      local tabSets = {
        PHONE   = { "All", "Missed", "Contacts" },
        SMS     = { "Inbox", "Write", "Sent" },
        OPTIONS = { "Display", "Sounds", "General" },
        GAMES   = { "Games", "Apps", "Info" }
      }
      local tabs = tabSets[STATE.screen] or { "List", "Info", "More" }
      local curTab = STATE.seTab or 1
      local tabBaseY = lcdY + titleFullH
      local unselH, selH = 33 * sy, 39 * sy
      local ovl = 11 * sx
      local tabW = lcdW / 3.0
      ui.drawRectFilled(vec2(lcdX, lcdY + statusH), vec2(lcdX + lcdW, tabBaseY), rgbm(0.04, 0.10, 0.22, 0.85), 0)
      for t = 1, 3 do
        if curTab ~= t then
          local tx = lcdX + (t - 1) * tabW
          local ty = tabBaseY - unselH
          local tHov, tClk = UTIL.zoneHit(tx, ty, tabW, unselH)
          local uTabSpr = K800_SPRITES.k800_tab_unselected
          if uTabSpr then
            UTIL.drawBakedSprite(uTabSpr, tx + 1, ty, (tabW - 2) / uTabSpr.w, unselH / uTabSpr.h, lcdX, lcdY, lcdX + lcdW, lcdY + lcdH)
          else
            ui.drawRectFilled(vec2(tx + 1, ty), vec2(tx + tabW - 1, tabBaseY), rgbm(0.10, 0.22, 0.40, 0.90), UTIL.sc(2))
          end
          local tm = UTIL.measure(tabs[t], 10)
          UTIL.drawTxt(vec2(tx + (tabW - tm.x) * 0.5, ty + (unselH - tm.y) * 0.5), tabs[t], tHov and pal.lcdInk or pal.lcdInkDim, 10)
          if tClk then
            STATE.seTab = t
            if STATE.screen == "SMS" then
              if t == 2 then
                STATE.smsThread = nil
                STATE.dialDigits = ""
                STATE.composeText = ""
                STATE.smsMode = "DIAL"
              else
                STATE.smsThread = nil
                STATE.smsMode = "LIST"
                STATE.subIdx = 1
              end
            end
            UTIL.playChirp()
          end
        end
      end
      local stX = math.max(lcdX + 2 * sx, lcdX + (curTab - 1) * tabW - ovl)
      local stX2 = math.min(lcdX + lcdW - 2 * sx, lcdX + curTab * tabW + ovl)
      local stW = stX2 - stX
      local stY = tabBaseY - selH
      local sTabSpr = K800_SPRITES.k800_tab_selected
      if sTabSpr then
        UTIL.drawBakedSprite(sTabSpr, stX, stY, stW / sTabSpr.w, selH / sTabSpr.h, lcdX, lcdY, lcdX + lcdW, lcdY + lcdH)
        local stm = UTIL.measure(tabs[curTab], 10)
        UTIL.drawTxt(vec2(stX + (stW - stm.x) * 0.5, stY + (selH - stm.y) * 0.5), tabs[curTab], pal.lcdInk, 10)
      else
        ui.drawRectFilled(vec2(stX, stY), vec2(stX2, tabBaseY), pal.accent, UTIL.sc(3))
        local stm = UTIL.measure(tabs[curTab], 10)
        UTIL.drawTxt(vec2(stX + (stW - stm.x) * 0.5, stY + (selH - stm.y) * 0.5), tabs[curTab], rgbm(0.03, 0.08, 0.16, 1), 10)
      end


      -- HIHGLIGHT_FULL_SCREEN_LIST (231x38 -> 4.5px side inset, y = 75..286)
      local listX = lcdX + 4.5 * sx
      local listW = 231 * sx
      local listY = tabBaseY + 4 * sy
      local rowH = 38 * sy
      local sY = lcdY + lcdH - softH
      if STATE.screen == "PHONE" or STATE.screen == "OPTIONS" then
        if STATE.screen == "PHONE" and STATE.phoneMode == "ADD" then
          lLbl = ((STATE.addContactStep or 1) == 1) and "Next" or "Save"
          rLbl = "Back"
          UTIL.drawAddContactModal(listX, listY, listW, 180 * sy, pal)
        elseif STATE.screen == "OPTIONS" and STATE.editQuickIdx then
          lLbl = "Save"
          rLbl = "Back"
          UTIL.drawQuickEditModal(listX, listY, listW, 180 * sy, pal)
        else
          local skinNames = { legacy_stock = "DW-2001", nokia_3320 = "3320", se_k800i = "K800i", moto_razr_v3 = "RAZR V3" }
          local wallNames = { "Nightshot Anim", "SE Lock Only" }
          local presets = UTIL.getQuickReplies()
          local rows = {}
          if STATE.screen == "PHONE" then
            for _, e in ipairs(UTIL.getPhoneDirectory()) do table.insert(rows, e.label) end
            lLbl = "Select"
          else
            rows = { "Theme: " .. (skinNames[STORE.skinId] or "K800i"), "Alert: " .. CFG.ALERT_MODES[STORE.alertIdx], "Keypad: " .. CFG.KEYPAD_MODES[STORE.keypadMode or 1], "Reset Scale 1.0x", "Test Ringtone", "Q1: " .. presets[1], "Q2: " .. presets[2], "Q3: " .. presets[3], "Wall: " .. (wallNames[STATE.k800WallIdx or 1] or "Nightshot Anim") }
            lLbl = "Edit"
          end
          local vis = math.min(#rows, 5)
          STATE.subIdx = math.max(1, math.min(STATE.subIdx or 1, math.max(1, #rows)))
          local startI = (STATE.subIdx > vis) and (STATE.subIdx - vis + 1) or 1
          for k = 0, vis - 1 do
            local i = startI + k
            local lbl = rows[i]
            local ry = listY + k * rowH
            local hov, clk = UTIL.zoneHit(listX, ry, listW, rowH - 1)
            if hov then STATE.subIdx = i end
            local sel = (STATE.subIdx == i)
            if sel then
              local lHiSpr = K800_SPRITES.k800_list_highlight
              if lHiSpr then
                UTIL.drawBakedSprite(lHiSpr, listX, ry, listW / lHiSpr.w, (rowH - 1.5) / lHiSpr.h, lcdX, lcdY, lcdX + lcdW, lcdY + lcdH)
              else
                ui.drawRectFilled(vec2(listX, ry), vec2(listX + listW, ry + rowH - 1.5), rgbm(0.16, 0.58, 0.92, 0.72), UTIL.sc(3))
              end
            end
            local lm = UTIL.measure(lbl, 11)
            UTIL.drawTxt(vec2(listX + 6 * sx, ry + (rowH - lm.y) * 0.5), UTIL.fitText(lbl, listW - 12 * sx, 11), pal.lcdInk, 11)
            if clk then SKELETON.dispatch("SOFTKEY_L") end
          end
        end
        if STATE.ackTimer > 0 and STATE.ackBanner ~= "" then
          ui.drawRectFilled(vec2(listX, sY - 22 * sy), vec2(listX + listW, sY - 2 * sy), pal.accent, UTIL.sc(2))
          UTIL.drawTxt(vec2(listX + 4 * sx, sY - 20 * sy), UTIL.fitText(STATE.ackBanner, listW - 8 * sx, 9), rgbm(0.02, 0.06, 0.14, 1), 9)
        end
       elseif STATE.screen == "SMS" then do
        if STATE.smsMode == "QUICKPICK" then
          lLbl = "Send"
          rLbl = "Back"
          UTIL.drawQuickPickMenu(listX, listY, listW, 180 * sy, pal)
        elseif STATE.smsMode == "DIAL" or STATE.smsMode == "COMPOSE" then
          lLbl = (STATE.smsMode == "DIAL") and "Next" or "Send"
          rLbl = "Back"
          UTIL.drawSmsComposeModal(listX, listY, listW, 180 * sy, pal)
        else
          local threads, threadMap = UTIL.getSmsThreads()
          if not STATE.smsThread then
            lLbl = "Open"
            local rows = { "+ New SMS (" .. UTIL.formatPhone(STATE.myNum) .. ")" }
            for _, th in ipairs(threads) do
              table.insert(rows, string.format("%s (%d)", th.callerId or th.from, #th.msgs))
            end
            local vis = math.min(5, #rows)
            STATE.subIdx = math.max(1, math.min(STATE.subIdx or 1, #rows))
            local startI = (STATE.subIdx > vis) and (STATE.subIdx - vis + 1) or 1
            for k = 0, vis - 1 do
              local i = startI + k
              local ry = listY + k * rowH
              local hov, clk = UTIL.zoneHit(listX, ry, listW, rowH - 1)
              if hov then STATE.subIdx = i end
              local sel = (STATE.subIdx == i)
              if sel then
                local lHiSpr = K800_SPRITES.k800_list_highlight
                if lHiSpr then
                  UTIL.drawBakedSprite(lHiSpr, listX, ry, listW / lHiSpr.w, (rowH - 1.5) / lHiSpr.h, lcdX, lcdY, lcdX + lcdW, lcdY + lcdH)
                else
                  ui.drawRectFilled(vec2(listX, ry), vec2(listX + listW, ry + rowH - 1.5), rgbm(0.16, 0.58, 0.92, 0.72), UTIL.sc(3))
                end
              end
              local rm = UTIL.measure(rows[i], 11)
              UTIL.drawTxt(vec2(listX + 6 * sx, ry + (rowH - rm.y) * 0.5), UTIL.fitText(rows[i], listW - 12 * sx, 11), pal.lcdInk, 11)
              if clk then SKELETON.dispatch("SOFTKEY_L") end
            end
          elseif STATE.smsMode == "READ" then
            lLbl = "Reply"
            rLbl = "Back"
            local cur = threadMap[STATE.smsThread]
            local msgs = cur and cur.msgs or {}
            local m = msgs[STATE.subIdx] or msgs[1] or { from = STATE.smsThread, time = "--:--", msg = "EMPTY" }
            local boxH = 198 * sy
            ui.drawRectFilled(vec2(listX, listY), vec2(listX + listW, listY + boxH), rgbm(0.05, 0.14, 0.28, 0.92), UTIL.sc(3))
            ui.drawRect(vec2(listX, listY), vec2(listX + listW, listY + boxH), pal.accent, UTIL.sc(3), 1.0)
            UTIL.drawTxt(vec2(listX + 6 * sx, listY + 4 * sy), UTIL.fitText(UTIL.resolveCallerId(m.from) .. "  " .. m.time, listW - 12 * sx, 9), pal.accent, 9)
            local lines = UTIL.wrapText(m.msg, 24)
            local scr = math.max(1, math.min(STATE.readScroll or 1, #lines))
            for k = 0, 5 do
              local ln = lines[scr + k]
              if ln then UTIL.drawTxt(vec2(listX + 6 * sx, listY + (24 + k * 26) * sy), ln, pal.lcdInk, 10) end
            end
          else
            lLbl = "Reply"
            local cur = threadMap[STATE.smsThread]
            local msgs = cur and cur.msgs or {}
            local vis = math.min(#msgs, 3)
            local startI = (STATE.subIdx > vis) and (STATE.subIdx - vis + 1) or 1
            local cardH = 65 * sy
            for k = 0, vis - 1 do
              local idx = startI + k
              local m = msgs[idx]
              local ry = listY + k * (cardH + 4 * sy)
              local hov, clk = UTIL.zoneHit(listX, ry, listW, cardH)
              if hov then STATE.subIdx = idx end
              local sel = (STATE.subIdx == idx)
              ui.drawRectFilled(vec2(listX, ry), vec2(listX + listW, ry + cardH), sel and rgbm(0.14, 0.44, 0.78, 0.85) or rgbm(0.06, 0.16, 0.32, 0.80), UTIL.sc(3))
              if sel then ui.drawRect(vec2(listX, ry), vec2(listX + listW, ry + cardH), pal.accent, UTIL.sc(3), 1.0) end
              UTIL.drawTxt(vec2(listX + 6 * sx, ry + 3 * sy), UTIL.fitText(string.format("%s  %s", m.time, UTIL.resolveCallerId(m.from)), listW - 12 * sx, 9), pal.accent, 9)
              UTIL.drawTxt(vec2(listX + 6 * sx, ry + 28 * sy), UTIL.fitText(m.msg, listW - 12 * sx, 10), pal.lcdInk, 10)
              if clk then SKELETON.dispatch("DPAD_OK") end
            end
          end
        end
        if STATE.ackTimer > 0 and STATE.ackBanner ~= "" then
          ui.drawRectFilled(vec2(listX, sY - 22 * sy), vec2(listX + listW, sY - 2 * sy), pal.accent, UTIL.sc(2))
          UTIL.drawTxt(vec2(listX + 4 * sx, sY - 20 * sy), UTIL.fitText(STATE.ackBanner, listW - 8 * sx, 9), rgbm(0.02, 0.06, 0.14, 1), 9)
        end
      end
      elseif STATE.screen == "GAMES" then
        lLbl = "Start"
        local cardH = 69 * sy -- HIHGLIGHT_FULL_SCREEN_LIST_LARGE (231x69)
        ui.drawRectFilled(vec2(listX, listY), vec2(listX + listW, listY + cardH), rgbm(0.16, 0.58, 0.92, 0.72), UTIL.sc(3))
        UTIL.drawTxt(vec2(listX + 6 * sx, listY + 8 * sy), "SNAKE.JAR (Java ME)", pal.lcdInk, 11)
        UTIL.drawTxt(vec2(listX + 6 * sx, listY + 36 * sy), "MIDP 2.0 // READY", pal.lcdInkDim, 10)
      end
    end

    -- SoftKeys (y = 290..320, h = 30px, TopOffset = 2)
    local softY = lcdY + lcdH - softH
    ui.drawRectFilled(vec2(lcdX, softY), vec2(lcdX + lcdW, lcdY + lcdH), rgbm(0.03, 0.08, 0.18, 0.92), 0)
    local lM = UTIL.measure(lLbl, 11)
    local lHov, lClk = UTIL.zoneHit(lcdX, softY, 88 * sx, softH)
    UTIL.drawTxt(vec2(lcdX + 8 * sx, softY + (softH - lM.y) * 0.5), lLbl, lHov and pal.accent or pal.lcdInk, 11)
    if lClk then SKELETON.dispatch("SOFTKEY_L") end

    local rM = UTIL.measure(rLbl, 11)
    local rHov, rClk = UTIL.zoneHit(lcdX + lcdW - 88 * sx, softY, 88 * sx, softH)
    UTIL.drawTxt(vec2(lcdX + lcdW - rM.x - 8 * sx, softY + (softH - rM.y) * 0.5), rLbl, rHov and pal.accent or pal.lcdInk, 11)
    if rClk then SKELETON.dispatch("SOFTKEY_R") end
    UTIL.drawK800TftGlass(lcdX, lcdY, lcdW, lcdH)
  end,
  drawKeypad = nil
}

local function k800DrawKeypad(x0, y0, w, keyY, keyH, pal, navOnly)
    local deckL = x0 + UTIL.sc(10)
    local deckR = x0 + w - UTIL.sc(10)
    local deckW = deckR - deckL
    local gunBtn  = rgbm(0.12, 0.13, 0.15, 1.00)
    local gunHov  = rgbm(0.20, 0.22, 0.26, 1.00)
    local silvRing = rgbm(0.76, 0.79, 0.84, 1.00)
    local silvHov  = rgbm(0.90, 0.93, 0.97, 1.00)
    local silvInk  = rgbm(0.86, 0.89, 0.94, 1.00)
    local seamCol  = rgbm(0.26, 0.28, 0.33, 1.00)
    local darkInk  = rgbm(0.10, 0.12, 0.15, 1.00)

    local function drawDarkCell(x, y, cw, ch, lbl, basePx)
      local hov, clk = UTIL.zoneHit(x, y, cw, ch)
      ui.drawRectFilled(vec2(x, y), vec2(x + cw, y + ch), hov and gunHov or gunBtn, 0)
      ui.drawRect(vec2(x, y), vec2(x + cw, y + ch), seamCol, 0, 1.0)
      if lbl and lbl ~= "" then
        local m = UTIL.measure(lbl, basePx or 10)
        UTIL.drawTxt(vec2(x + (cw - m.x) * 0.5, y + (ch - m.y) * 0.5), lbl, silvInk, basePx or 10)
      end
      return clk
    end

    -- 1. NAVIGATION CLUSTER (Dark Metallic Gunmetal Keys + Brushed Silver Center 5-Way D-Pad)
    local nH = UTIL.sc(54)
    local outerStripW = UTIL.sc(22)
    local circW = UTIL.sc(62)
    local innerColW = (deckW - outerStripW * 2 - circW) * 0.5
    local halfH = nH * 0.5

    -- Outer Left Strip: Full-height vertical Internet / Globe key
    local glX = deckL
    if drawDarkCell(glX, keyY, outerStripW, nH, "", 10) then
      if STATE.screen == "IDLE" then STATE.screen = "PHONE"; STATE.subIdx = 1; UTIL.playChirp() else UTIL.playChirp() end
    end
    local gCx, gCy = glX + outerStripW * 0.5, keyY + nH * 0.5
    ui.drawCircle(vec2(gCx, gCy), UTIL.sc(5.5), silvInk, 14, 1.1)
    ui.drawLine(vec2(gCx - UTIL.sc(5.5), gCy), vec2(gCx + UTIL.sc(5.5), gCy), silvInk, 1.0)
    ui.drawLine(vec2(gCx, gCy - UTIL.sc(5.5)), vec2(gCx, gCy + UTIL.sc(5.5)), silvInk, 1.0)

    -- Inner Left Column: Left Soft Key (—) + Return/Back Arrow (<-)
    local ilX = glX + outerStripW
    if drawDarkCell(ilX, keyY, innerColW, halfH, "-", 12) then
      if STATE.screen == "IDLE" then STATE.screen = "PHONE"; STATE.subIdx = 1; UTIL.playChirp() else SKELETON.dispatch("SOFTKEY_L") end
    end
    if drawDarkCell(ilX, keyY + halfH, innerColW, halfH, "<-", 10) then
      if STATE.screen == "IDLE" then UTIL.playChirp() else SKELETON.dispatch("HOME") end
    end

    -- Center Column: Brushed Silver Circular 5-Way D-Pad + Flanking Silver Accent Dashes
    local cX = ilX + innerColW
    ui.drawRectFilled(vec2(cX, keyY), vec2(cX + circW, keyY + nH), gunBtn, 0)
    ui.drawRect(vec2(cX, keyY), vec2(cX + circW, keyY + nH), seamCol, 0, 1.0)
    local dCx, dCy = cX + circW * 0.5, keyY + nH * 0.5
    local dR = UTIL.sc(23)

    -- Two tiny horizontal silver accent dashes flanking left and right of the silver ring
    ui.drawRectFilled(vec2(cX + UTIL.sc(2), dCy - UTIL.sc(1)), vec2(cX + UTIL.sc(6), dCy + UTIL.sc(1)), silvRing, 0)
    ui.drawRectFilled(vec2(cX + circW - UTIL.sc(6), dCy - UTIL.sc(1)), vec2(cX + circW - UTIL.sc(2), dCy + UTIL.sc(1)), silvRing, 0)

    ui.drawCircleFilled(vec2(dCx, dCy), dR, silvRing, 24)
    ui.drawCircle(vec2(dCx, dCy), dR, rgbm(0.18, 0.20, 0.24, 1.00), 24, 1.2)
    local sIn, sOut = UTIL.sc(9), dR - 1
    for _, ang in ipairs({ math.pi * 0.25, math.pi * 0.75, -math.pi * 0.25, -math.pi * 0.75 }) do
      ui.drawLine(
        vec2(dCx + math.cos(ang) * sIn, dCy + math.sin(ang) * sIn),
        vec2(dCx + math.cos(ang) * sOut, dCy + math.sin(ang) * sOut),
        darkInk, 1.1
      )
    end
    local _, clkU = UTIL.zoneHit(dCx - UTIL.sc(10), dCy - dR, UTIL.sc(20), UTIL.sc(14))
    local _, clkD = UTIL.zoneHit(dCx - UTIL.sc(10), dCy + dR - UTIL.sc(14), UTIL.sc(20), UTIL.sc(14))
    local _, clkL = UTIL.zoneHit(dCx - dR, dCy - UTIL.sc(10), UTIL.sc(14), UTIL.sc(20))
    local _, clkR = UTIL.zoneHit(dCx + dR - UTIL.sc(14), dCy - UTIL.sc(10), UTIL.sc(14), UTIL.sc(20))
    if clkU then SKELETON.dispatch("DPAD_UP")
    elseif clkD then SKELETON.dispatch("DPAD_DOWN")
    elseif clkL then SKELETON.dispatch("DPAD_LEFT")
    elseif clkR then SKELETON.dispatch("DPAD_RIGHT") end

    local jHov, jClk = UTIL.zoneHit(dCx - UTIL.sc(9), dCy - UTIL.sc(9), UTIL.sc(18), UTIL.sc(18))
    ui.drawCircleFilled(vec2(dCx, dCy), UTIL.sc(9), jHov and silvHov or rgbm(0.86, 0.89, 0.94, 1.00), 18)
    ui.drawCircle(vec2(dCx, dCy), UTIL.sc(9), darkInk, 18, 1.2)
    if jClk then
      if STATE.screen == "IDLE" then SKELETON.dispatch("HOME") else SKELETON.dispatch("DPAD_OK") end
    end

    -- Inner Right Column: Right Soft Key (—) + Clear (C)
    local irX = cX + circW
    if drawDarkCell(irX, keyY, innerColW, halfH, "-", 12) then
      SKELETON.dispatch("HOME")
    end
    if drawDarkCell(irX, keyY + halfH, innerColW, halfH, "C", 11) then
      if UTIL.handleKeypadChar("C") then UTIL.playChirp()
      elseif STATE.screen == "IDLE" then STATE.seAsleep = true; UTIL.playChirp()
      else SKELETON.dispatch("END") end
    end

    -- Outer Right Strip: Activity Menu (overlapping window squares)
    local actX = irX + innerColW
    if drawDarkCell(actX, keyY, outerStripW, nH, "", 10) then SKELETON.dispatch("HOME") end
    local aCx, aCy = actX + outerStripW * 0.5, keyY + nH * 0.5
    ui.drawRect(vec2(aCx - UTIL.sc(4.5), aCy - UTIL.sc(4.5)), vec2(aCx + UTIL.sc(1.5), aCy + UTIL.sc(1.5)), silvInk, 0, 1.1)
    ui.drawRectFilled(vec2(aCx - UTIL.sc(1.5), aCy - UTIL.sc(1.5)), vec2(aCx + UTIL.sc(4.5), aCy + UTIL.sc(4.5)), gunBtn, 0)
    ui.drawRect(vec2(aCx - UTIL.sc(1.5), aCy - UTIL.sc(1.5)), vec2(aCx + UTIL.sc(4.5), aCy + UTIL.sc(4.5)), silvInk, 0, 1.1)

    if navOnly then return end

    -- 2. UNIFIED 3x4 MATTE-BLACK KEYPAD (Tactile Pips on 5/1/*, Voicemail Reels, Rounded Outer Block)
    local gridY = keyY + nH + UTIL.sc(5)
    local gridH = keyH - nH - UTIL.sc(12)
    local cw = deckW / 3
    local ch = gridH / 4
    local keyBg  = rgbm(0.10, 0.105, 0.12, 1.00)
    local keyHov = rgbm(0.18, 0.20, 0.24, 1.00)
    local divCol = rgbm(0.42, 0.45, 0.51, 0.90)

    local keys = {
      { num = "1", sub = ""     }, { num = "2", sub = "ABC"  }, { num = "3", sub = "DEF"  },
      { num = "4", sub = "GHI"  }, { num = "5", sub = "JKL"  }, { num = "6", sub = "MNO"  },
      { num = "7", sub = "PQRS" }, { num = "8", sub = "TUV"  }, { num = "9", sub = "WXYZ" },
      { num = "*", sub = "a/A"  }, { num = "0", sub = "+"    }, { num = "#", sub = "_ -"  }
    }
    for r = 1, 4 do
      for c = 1, 3 do
        local idx = (r - 1) * 3 + c
        local k = keys[idx]
        local bx = deckL + (c - 1) * cw
        local by = gridY + (r - 1) * ch
        local hov, clk = UTIL.zoneHit(bx, by, cw, ch)
        ui.drawRectFilled(vec2(bx, by), vec2(bx + cw, by + ch), hov and keyHov or keyBg, 0)

        UTIL.drawTxt(vec2(bx + UTIL.sc(8), by + (ch - UTIL.measure(k.num, 12).y) * 0.5), k.num, pal.titleText, 12)
        if idx == 1 then
          -- Voicemail tape icon (rectangle with two linked circles)
          local vx, vy = bx + UTIL.sc(22), by + ch * 0.5
          ui.drawCircle(vec2(vx, vy), UTIL.sc(2.3), silvInk, 10, 1.0)
          ui.drawCircle(vec2(vx + UTIL.sc(6), vy), UTIL.sc(2.3), silvInk, 10, 1.0)
          ui.drawLine(vec2(vx, vy + UTIL.sc(2.3)), vec2(vx + UTIL.sc(6), vy + UTIL.sc(2.3)), silvInk, 1.0)
        else
          UTIL.drawTxt(vec2(bx + UTIL.sc(21), by + (ch - UTIL.measure(k.sub, 10).y) * 0.5 + 1), k.sub, silvInk, 10)
        end

        -- Subtle tactile corner pips on key 1 and key *
        if idx == 1 or idx == 10 then
          ui.drawCircleFilled(vec2(bx + UTIL.sc(4), by + UTIL.sc(4)), UTIL.sc(1.1), silvRing, 8)
        end

        if clk then
          if UTIL.handleKeypadChar(k.num) then UTIL.playChirp()
          elseif r == 1 and c == 2 then SKELETON.dispatch("DPAD_UP")
          elseif r == 3 and c == 2 then SKELETON.dispatch("DPAD_DOWN")
          elseif r == 2 and c == 1 then SKELETON.dispatch("DPAD_LEFT")
          elseif r == 2 and c == 3 then SKELETON.dispatch("DPAD_RIGHT")
          elseif r == 2 and c == 2 then SKELETON.dispatch("DPAD_OK")
          else UTIL.playChirp() end
        end
      end
    end

    for c = 1, 2 do
      local lx = deckL + c * cw
      ui.drawLine(vec2(lx, gridY), vec2(lx, gridY + gridH), divCol, 1.0)
    end
    for r = 1, 3 do
      local ly = gridY + r * ch
      ui.drawLine(vec2(deckL, ly), vec2(deckR, ly), divCol, 1.0)
    end
    -- Two raised silver tactile homing pips flanking the 5 key along its vertical dividers
    local k5MidY = gridY + ch * 1.5
    ui.drawCircleFilled(vec2(deckL + cw, k5MidY), UTIL.sc(1.6), silvTop, 10)
    ui.drawCircleFilled(vec2(deckL + cw * 2, k5MidY), UTIL.sc(1.6), silvTop, 10)

    ui.drawRect(vec2(deckL, gridY), vec2(deckR, gridY + gridH), divCol, UTIL.sc(8), 1.2)
end
SKINS.se_k800i.drawKeypad = k800DrawKeypad


RAZR_SPRITES = {
  phone = {
    w = 33, h = 33,
    pal = {
    rgbm(0.8235, 0.8706, 0.9333, 1.00), -- 1
    rgbm(0.3137, 0.8627, 1.0000, 1.00), -- 2
    rgbm(0.1059, 0.4510, 1.0000, 1.00), -- 3
    rgbm(0.0510, 0.2745, 0.7843, 1.00), -- 4
    },
    rle = { [[
33:0
33:0
33:0
7:0|19:1|7:0
6:0|1:1|19:4|1:1|6:0
5:0|1:1|2:4|17:3|2:4|1:1|5:0
4:0|1:1|1:4|21:3|1:4|1:1|4:0
3:0|1:1|2:4|21:3|2:4|1:1|3:0
3:0|1:1|1:4|23:3|1:4|1:1|3:0
3:0|1:1|1:4|23:3|1:4|1:1|3:0
3:0|1:1|1:4|23:3|1:4|1:1|3:0
3:0|1:1|1:4|23:3|1:4|1:1|3:0
3:0|1:1|1:4|3:3|17:2|3:3|1:4|1:1|3:0
3:0|1:1|1:4|3:3|17:2|3:3|1:4|1:1|3:0
3:0|1:1|2:4|2:3|17:2|2:3|2:4|1:1|3:0
3:0|1:1|2:4|2:3|17:2|2:3|2:4|1:1|3:0
3:0|1:1|4:4|17:2|4:4|1:1|3:0
3:0|1:1|4:4|17:2|4:4|1:1|3:0
3:0|1:1|4:4|5:2|7:4|5:2|4:4|1:1|3:0
3:0|1:1|4:4|5:2|7:4|5:2|4:4|1:1|3:0
3:0|1:1|4:4|5:2|7:4|5:2|4:4|1:1|3:0
3:0|1:1|4:4|5:2|7:4|5:2|4:4|1:1|3:0
3:0|1:1|25:4|1:1|3:0
3:0|1:1|25:4|1:1|3:0
3:0|1:1|25:4|1:1|3:0
3:0|1:1|25:4|1:1|3:0
4:0|1:1|23:4|1:1|4:0
5:0|1:1|21:4|1:1|5:0
6:0|1:1|19:4|1:1|6:0
7:0|19:1|7:0
33:0
33:0
33:0
]] }
  },
  sms = {
    w = 33, h = 33,
    pal = {
    rgbm(0.9725, 0.9882, 1.0000, 1.00), -- 1
    rgbm(0.8235, 0.8706, 0.9333, 1.00), -- 2
    rgbm(1.0000, 0.7647, 0.2157, 1.00), -- 3
    rgbm(0.1059, 0.4510, 1.0000, 1.00), -- 4
    rgbm(0.0510, 0.2745, 0.7843, 1.00), -- 5
    },
    rle = { [[
33:0
33:0
33:0
7:0|19:2|7:0
6:0|1:2|19:5|1:2|6:0
5:0|1:2|2:5|17:4|2:5|1:2|5:0
4:0|1:2|1:5|21:4|1:5|1:2|4:0
3:0|1:2|2:5|21:4|2:5|1:2|3:0
3:0|1:2|1:5|23:4|1:5|1:2|3:0
3:0|1:2|1:5|23:4|1:5|1:2|3:0
3:0|1:2|1:5|3:4|1:5|1:3|13:5|1:3|1:5|3:4|1:5|1:2|3:0
3:0|1:2|1:5|3:4|3:3|11:1|3:3|3:4|1:5|1:2|3:0
3:0|1:2|1:5|3:4|1:5|3:3|9:1|3:3|1:5|3:4|1:5|1:2|3:0
3:0|1:2|1:5|3:4|1:5|1:1|3:3|7:1|3:3|1:1|1:5|3:4|1:5|1:2|3:0
3:0|1:2|2:5|2:4|1:5|2:1|4:3|3:1|4:3|2:1|1:5|2:4|2:5|1:2|3:0
3:0|1:2|2:5|2:4|1:5|4:1|3:3|1:1|3:3|4:1|1:5|2:4|2:5|1:2|3:0
3:0|1:2|5:5|5:1|5:3|5:1|5:5|1:2|3:0
3:0|1:2|5:5|6:1|3:3|6:1|5:5|1:2|3:0
3:0|1:2|5:5|7:1|1:3|7:1|5:5|1:2|3:0
3:0|1:2|5:5|15:1|5:5|1:2|3:0
3:0|1:2|5:5|15:1|5:5|1:2|3:0
3:0|1:2|5:5|15:1|5:5|1:2|3:0
3:0|1:2|25:5|1:2|3:0
3:0|1:2|25:5|1:2|3:0
3:0|1:2|25:5|1:2|3:0
3:0|1:2|25:5|1:2|3:0
4:0|1:2|23:5|1:2|4:0
5:0|1:2|21:5|1:2|5:0
6:0|1:2|19:5|1:2|6:0
7:0|19:2|7:0
33:0
33:0
33:0
]] }
  },
  contacts = {
    w = 33, h = 33,
    pal = {
    rgbm(0.9725, 0.9882, 1.0000, 1.00), -- 1
    rgbm(0.8235, 0.8706, 0.9333, 1.00), -- 2
    rgbm(1.0000, 0.7647, 0.2157, 1.00), -- 3
    rgbm(0.1059, 0.4510, 1.0000, 1.00), -- 4
    rgbm(0.0510, 0.2745, 0.7843, 1.00), -- 5
    },
    rle = { [[
33:0
33:0
33:0
7:0|19:2|7:0
6:0|1:2|19:5|1:2|6:0
5:0|1:2|2:5|17:4|2:5|1:2|5:0
4:0|1:2|1:5|21:4|1:5|1:2|4:0
3:0|1:2|2:5|21:4|2:5|1:2|3:0
3:0|1:2|1:5|4:4|15:1|4:4|1:5|1:2|3:0
3:0|1:2|1:5|4:4|1:1|13:3|1:1|4:4|1:5|1:2|3:0
3:0|1:2|1:5|4:4|1:1|13:3|1:1|4:4|1:5|1:2|3:0
3:0|1:2|1:5|4:4|1:1|5:3|3:5|5:3|1:1|4:4|1:5|1:2|3:0
3:0|1:2|1:5|4:4|1:1|4:3|5:5|4:3|1:1|4:4|1:5|1:2|3:0
3:0|1:2|1:5|4:4|1:1|3:3|7:5|3:3|1:1|4:4|1:5|1:2|3:0
3:0|1:2|2:5|3:4|1:1|3:3|7:5|3:3|1:1|3:4|2:5|1:2|3:0
3:0|1:2|2:5|3:4|1:1|3:3|7:5|3:3|1:1|3:4|2:5|1:2|3:0
3:0|1:2|4:5|1:4|1:1|4:3|5:5|4:3|1:1|1:4|4:5|1:2|3:0
3:0|1:2|5:5|1:1|5:3|3:5|5:3|1:1|5:5|1:2|3:0
3:0|1:2|5:5|1:1|1:3|11:5|1:3|1:1|5:5|1:2|3:0
3:0|1:2|5:5|1:1|1:3|11:5|1:3|1:1|5:5|1:2|3:0
3:0|1:2|5:5|1:1|1:3|11:5|1:3|1:1|5:5|1:2|3:0
3:0|1:2|5:5|1:1|1:3|11:5|1:3|1:1|5:5|1:2|3:0
3:0|1:2|5:5|1:1|1:3|11:5|1:3|1:1|5:5|1:2|3:0
3:0|1:2|5:5|1:1|13:3|1:1|5:5|1:2|3:0
3:0|1:2|5:5|15:1|5:5|1:2|3:0
3:0|1:2|25:5|1:2|3:0
4:0|1:2|23:5|1:2|4:0
5:0|1:2|21:5|1:2|5:0
6:0|1:2|19:5|1:2|6:0
7:0|19:2|7:0
33:0
33:0
33:0
]] }
  },
  games = {
    w = 33, h = 33,
    pal = {
    rgbm(0.8235, 0.8706, 0.9333, 1.00), -- 1
    rgbm(1.0000, 0.7647, 0.2157, 1.00), -- 2
    rgbm(0.1059, 0.4510, 1.0000, 1.00), -- 3
    rgbm(0.0510, 0.2745, 0.7843, 1.00), -- 4
    },
    rle = { [[
33:0
33:0
33:0
7:0|19:1|7:0
6:0|1:1|19:4|1:1|6:0
5:0|1:1|2:4|17:3|2:4|1:1|5:0
4:0|1:1|1:4|21:3|1:4|1:1|4:0
3:0|1:1|2:4|21:3|2:4|1:1|3:0
3:0|1:1|1:4|23:3|1:4|1:1|3:0
3:0|1:1|1:4|23:3|1:4|1:1|3:0
3:0|1:1|1:4|23:3|1:4|1:1|3:0
3:0|1:1|1:4|5:3|13:1|5:3|1:4|1:1|3:0
3:0|1:1|1:4|3:3|17:1|3:3|1:4|1:1|3:0
3:0|1:1|1:4|3:3|17:1|3:3|1:4|1:1|3:0
3:0|1:1|2:4|1:3|4:1|2:4|7:1|2:2|4:1|1:3|2:4|1:1|3:0
3:0|1:1|2:4|1:3|4:1|2:4|6:1|4:2|3:1|1:3|2:4|1:1|3:0
3:0|1:1|3:4|2:1|5:4|5:1|4:2|3:1|3:4|1:1|3:0
3:0|1:1|3:4|2:1|5:4|6:1|2:2|4:1|3:4|1:1|3:0
3:0|1:1|3:4|4:1|2:4|13:1|3:4|1:1|3:0
3:0|1:1|3:4|4:1|2:4|13:1|3:4|1:1|3:0
3:0|1:1|4:4|17:1|4:4|1:1|3:0
3:0|1:1|4:4|17:1|4:4|1:1|3:0
3:0|1:1|6:4|13:1|6:4|1:1|3:0
3:0|1:1|25:4|1:1|3:0
3:0|1:1|25:4|1:1|3:0
3:0|1:1|25:4|1:1|3:0
4:0|1:1|23:4|1:1|4:0
5:0|1:1|21:4|1:1|5:0
6:0|1:1|19:4|1:1|6:0
7:0|19:1|7:0
33:0
33:0
33:0
]] }
  },
  web = {
    w = 33, h = 33,
    pal = {
    rgbm(0.9725, 0.9882, 1.0000, 1.00), -- 1
    rgbm(0.8235, 0.8706, 0.9333, 1.00), -- 2
    rgbm(0.3137, 0.8627, 1.0000, 1.00), -- 3
    rgbm(0.1059, 0.4510, 1.0000, 1.00), -- 4
    rgbm(0.0510, 0.2745, 0.7843, 1.00), -- 5
    },
    rle = { [[
33:0
33:0
33:0
7:0|19:2|7:0
6:0|1:2|19:5|1:2|6:0
5:0|1:2|2:5|17:4|2:5|1:2|5:0
4:0|1:2|1:5|21:4|1:5|1:2|4:0
3:0|1:2|2:5|21:4|2:5|1:2|3:0
3:0|1:2|1:5|9:4|2:3|1:1|2:3|9:4|1:5|1:2|3:0
3:0|1:2|1:5|7:4|4:3|1:1|4:3|7:4|1:5|1:2|3:0
3:0|1:2|1:5|6:4|3:3|2:4|1:1|2:4|3:3|6:4|1:5|1:2|3:0
3:0|1:2|1:5|5:4|2:3|4:4|1:1|4:4|2:3|5:4|1:5|1:2|3:0
3:0|1:2|1:5|4:4|2:3|5:4|1:1|5:4|2:3|4:4|1:5|1:2|3:0
3:0|1:2|1:5|4:4|2:3|5:4|1:1|5:4|2:3|4:4|1:5|1:2|3:0
3:0|1:2|2:5|2:4|2:3|6:4|1:1|6:4|2:3|2:4|2:5|1:2|3:0
3:0|1:2|2:5|2:4|2:3|6:4|1:1|6:4|2:3|2:4|2:5|1:2|3:0
3:0|1:2|4:5|17:1|4:5|1:2|3:0
3:0|1:2|4:5|2:3|6:4|1:1|6:4|2:3|4:5|1:2|3:0
3:0|1:2|4:5|2:3|6:4|1:1|6:4|2:3|4:5|1:2|3:0
3:0|1:2|5:5|2:3|5:4|1:1|5:4|2:3|5:5|1:2|3:0
3:0|1:2|5:5|2:3|5:4|1:1|5:4|2:3|5:5|1:2|3:0
3:0|1:2|6:5|2:3|4:4|1:1|4:4|2:3|6:5|1:2|3:0
3:0|1:2|7:5|3:3|2:4|1:1|2:4|3:3|7:5|1:2|3:0
3:0|1:2|8:5|4:3|1:1|4:3|8:5|1:2|3:0
3:0|1:2|10:5|2:3|1:1|2:3|10:5|1:2|3:0
3:0|1:2|25:5|1:2|3:0
4:0|1:2|23:5|1:2|4:0
5:0|1:2|21:5|1:2|5:0
6:0|1:2|19:5|1:2|6:0
7:0|19:2|7:0
33:0
33:0
33:0
]] }
  },
  calendar = {
    w = 33, h = 33,
    pal = {
    rgbm(0.9725, 0.9882, 1.0000, 1.00), -- 1
    rgbm(0.8235, 0.8706, 0.9333, 1.00), -- 2
    rgbm(1.0000, 0.7647, 0.2157, 1.00), -- 3
    rgbm(0.1059, 0.4510, 1.0000, 1.00), -- 4
    rgbm(0.0510, 0.2745, 0.7843, 1.00), -- 5
    },
    rle = { [[
33:0
33:0
33:0
7:0|19:2|7:0
6:0|1:2|19:5|1:2|6:0
5:0|1:2|2:5|17:4|2:5|1:2|5:0
4:0|1:2|1:5|21:4|1:5|1:2|4:0
3:0|1:2|2:5|21:4|2:5|1:2|3:0
3:0|1:2|1:5|23:4|1:5|1:2|3:0
3:0|1:2|1:5|3:4|17:3|3:4|1:5|1:2|3:0
3:0|1:2|1:5|3:4|17:3|3:4|1:5|1:2|3:0
3:0|1:2|1:5|3:4|17:3|3:4|1:5|1:2|3:0
3:0|1:2|1:5|3:4|17:3|3:4|1:5|1:2|3:0
3:0|1:2|1:5|3:4|17:3|3:4|1:5|1:2|3:0
3:0|1:2|2:5|2:4|17:1|2:4|2:5|1:2|3:0
3:0|1:2|2:5|2:4|17:1|2:4|2:5|1:2|3:0
3:0|1:2|4:5|3:1|4:4|3:1|4:4|3:1|4:5|1:2|3:0
3:0|1:2|4:5|3:1|4:4|3:1|4:4|3:1|4:5|1:2|3:0
3:0|1:2|4:5|3:1|4:4|3:1|4:4|3:1|4:5|1:2|3:0
3:0|1:2|4:5|3:1|4:4|3:1|4:4|3:1|4:5|1:2|3:0
3:0|1:2|4:5|17:1|4:5|1:2|3:0
3:0|1:2|4:5|17:1|4:5|1:2|3:0
3:0|1:2|4:5|17:1|4:5|1:2|3:0
3:0|1:2|4:5|17:1|4:5|1:2|3:0
3:0|1:2|4:5|17:1|4:5|1:2|3:0
3:0|1:2|25:5|1:2|3:0
4:0|1:2|23:5|1:2|4:0
5:0|1:2|21:5|1:2|5:0
6:0|1:2|19:5|1:2|6:0
7:0|19:2|7:0
33:0
33:0
33:0
]] }
  },
  settings = {
    w = 33, h = 33,
    pal = {
    rgbm(0.8235, 0.8706, 0.9333, 1.00), -- 1
    rgbm(0.3137, 0.8627, 1.0000, 1.00), -- 2
    rgbm(0.1059, 0.4510, 1.0000, 1.00), -- 3
    rgbm(0.0510, 0.2745, 0.7843, 1.00), -- 4
    },
    rle = { [[
33:0
33:0
33:0
7:0|19:1|7:0
6:0|1:1|19:4|1:1|6:0
5:0|1:1|2:4|17:3|2:4|1:1|5:0
4:0|1:1|1:4|21:3|1:4|1:1|4:0
3:0|1:1|2:4|21:3|2:4|1:1|3:0
3:0|1:1|1:4|23:3|1:4|1:1|3:0
3:0|1:1|1:4|9:3|5:1|9:3|1:4|1:1|3:0
3:0|1:1|1:4|7:3|9:1|7:3|1:4|1:1|3:0
3:0|1:1|1:4|6:3|11:1|6:3|1:4|1:1|3:0
3:0|1:1|1:4|5:3|4:1|5:3|4:1|5:3|1:4|1:1|3:0
3:0|1:1|1:4|5:3|3:1|7:3|3:1|5:3|1:4|1:1|3:0
3:0|1:1|2:4|3:3|3:1|3:3|3:2|3:3|3:1|3:3|2:4|1:1|3:0
3:0|1:1|2:4|3:3|3:1|2:3|5:2|2:3|3:1|3:3|2:4|1:1|3:0
3:0|1:1|4:4|1:3|3:1|2:3|5:2|2:3|3:1|1:3|4:4|1:1|3:0
3:0|1:1|5:4|3:1|2:4|5:2|2:4|3:1|5:4|1:1|3:0
3:0|1:1|5:4|3:1|3:4|3:2|3:4|3:1|5:4|1:1|3:0
3:0|1:1|6:4|3:1|7:4|3:1|6:4|1:1|3:0
3:0|1:1|6:4|4:1|5:4|4:1|6:4|1:1|3:0
3:0|1:1|7:4|11:1|7:4|1:1|3:0
3:0|1:1|8:4|9:1|8:4|1:1|3:0
3:0|1:1|10:4|5:1|10:4|1:1|3:0
3:0|1:1|25:4|1:1|3:0
3:0|1:1|25:4|1:1|3:0
4:0|1:1|23:4|1:1|4:0
5:0|1:1|21:4|1:1|5:0
6:0|1:1|19:4|1:1|6:0
7:0|19:1|7:0
33:0
33:0
33:0
]] }
  },
  camera = {
    w = 33, h = 33,
    pal = {
    rgbm(0.9725, 0.9882, 1.0000, 1.00), -- 1
    rgbm(0.8235, 0.8706, 0.9333, 1.00), -- 2
    rgbm(0.3137, 0.8627, 1.0000, 1.00), -- 3
    rgbm(0.1059, 0.4510, 1.0000, 1.00), -- 4
    rgbm(0.0510, 0.2745, 0.7843, 1.00), -- 5
    },
    rle = { [[
33:0
33:0
33:0
7:0|19:2|7:0
6:0|1:2|19:5|1:2|6:0
5:0|1:2|2:5|17:4|2:5|1:2|5:0
4:0|1:2|1:5|21:4|1:5|1:2|4:0
3:0|1:2|2:5|21:4|2:5|1:2|3:0
3:0|1:2|1:5|23:4|1:5|1:2|3:0
3:0|1:2|1:5|23:4|1:5|1:2|3:0
3:0|1:2|1:5|23:4|1:5|1:2|3:0
3:0|1:2|1:5|2:4|19:1|2:4|1:5|1:2|3:0
3:0|1:2|1:5|2:4|1:1|17:2|1:1|2:4|1:5|1:2|3:0
3:0|1:2|1:5|2:4|1:1|7:2|3:3|7:2|1:1|2:4|1:5|1:2|3:0
3:0|1:2|2:5|1:4|1:1|5:2|7:3|5:2|1:1|1:4|2:5|1:2|3:0
3:0|1:2|2:5|1:4|1:1|5:2|2:3|3:5|2:3|5:2|1:1|1:4|2:5|1:2|3:0
3:0|1:2|3:5|1:1|4:2|2:3|5:5|2:3|4:2|1:1|3:5|1:2|3:0
3:0|1:2|3:5|1:1|4:2|2:3|5:5|2:3|4:2|1:1|3:5|1:2|3:0
3:0|1:2|3:5|1:1|4:2|2:3|5:5|2:3|4:2|1:1|3:5|1:2|3:0
3:0|1:2|3:5|1:1|5:2|2:3|3:5|2:3|5:2|1:1|3:5|1:2|3:0
3:0|1:2|3:5|1:1|5:2|7:3|5:2|1:1|3:5|1:2|3:0
3:0|1:2|3:5|1:1|7:2|3:3|7:2|1:1|3:5|1:2|3:0
3:0|1:2|3:5|1:1|17:2|1:1|3:5|1:2|3:0
3:0|1:2|3:5|19:1|3:5|1:2|3:0
3:0|1:2|25:5|1:2|3:0
3:0|1:2|25:5|1:2|3:0
4:0|1:2|23:5|1:2|4:0
5:0|1:2|21:5|1:2|5:0
6:0|1:2|19:5|1:2|6:0
7:0|19:2|7:0
33:0
33:0
33:0
]] }
  },
  tools = {
    w = 33, h = 33,
    pal = {
    rgbm(0.8235, 0.8706, 0.9333, 1.00), -- 1
    rgbm(0.3137, 0.8627, 1.0000, 1.00), -- 2
    rgbm(0.1059, 0.4510, 1.0000, 1.00), -- 3
    rgbm(0.0510, 0.2745, 0.7843, 1.00), -- 4
    },
    rle = { [[
33:0
33:0
33:0
7:0|19:1|7:0
6:0|1:1|19:4|1:1|6:0
5:0|1:1|2:4|17:3|2:4|1:1|5:0
4:0|1:1|1:4|21:3|1:4|1:1|4:0
3:0|1:1|2:4|21:3|2:4|1:1|3:0
3:0|1:1|1:4|16:3|2:2|5:3|1:4|1:1|3:0
3:0|1:1|1:4|15:3|4:2|4:3|1:4|1:1|3:0
3:0|1:1|1:4|14:3|6:2|3:3|1:4|1:1|3:0
3:0|1:1|1:4|14:3|6:2|3:3|1:4|1:1|3:0
3:0|1:1|1:4|13:3|2:1|4:2|4:3|1:4|1:1|3:0
3:0|1:1|1:4|12:3|4:1|2:2|5:3|1:4|1:1|3:0
3:0|1:1|2:4|10:3|5:1|6:3|2:4|1:1|3:0
3:0|1:1|2:4|9:3|5:1|7:3|2:4|1:1|3:0
3:0|1:1|4:4|6:3|5:1|6:3|4:4|1:1|3:0
3:0|1:1|9:4|5:1|11:4|1:1|3:0
3:0|1:1|8:4|5:1|12:4|1:1|3:0
3:0|1:1|6:4|2:2|4:1|13:4|1:1|3:0
3:0|1:1|5:4|4:2|2:1|14:4|1:1|3:0
3:0|1:1|4:4|6:2|15:4|1:1|3:0
3:0|1:1|4:4|6:2|15:4|1:1|3:0
3:0|1:1|5:4|4:2|16:4|1:1|3:0
3:0|1:1|6:4|2:2|17:4|1:1|3:0
3:0|1:1|25:4|1:1|3:0
4:0|1:1|23:4|1:1|4:0
5:0|1:1|21:4|1:1|5:0
6:0|1:1|19:4|1:1|6:0
7:0|19:1|7:0
33:0
33:0
33:0
]] }
  },
  wallpaper_moto_anim_1 = {
    w = 176, h = 220,
    pal = {
    rgbm(1.0000, 1.0000, 1.0000, 1.00), -- 1
    rgbm(1.0000, 1.0000, 0.9686, 1.00), -- 2
    rgbm(0.9686, 1.0000, 0.9686, 1.00), -- 3
    rgbm(0.9255, 0.9725, 0.9412, 1.00), -- 4
    rgbm(0.8588, 0.9373, 0.9059, 1.00), -- 5
    rgbm(0.7373, 0.9098, 0.8667, 1.00), -- 6
    rgbm(0.4941, 0.8902, 0.8549, 1.00), -- 7
    rgbm(0.5686, 0.8039, 0.7725, 1.00), -- 8
    rgbm(0.2196, 0.7725, 0.8039, 1.00), -- 9
    rgbm(0.2784, 0.6118, 0.6745, 1.00), -- A
    rgbm(0.0980, 0.5686, 0.7608, 1.00), -- B
    rgbm(0.1490, 0.4039, 0.5725, 1.00), -- C
    rgbm(0.0706, 0.2431, 0.4588, 1.00), -- D
    rgbm(0.0196, 0.0667, 0.1765, 1.00), -- E
    rgbm(0.0039, 0.0039, 0.0196, 1.00), -- F
    },
    rle = { [[
10:D|1:E|3:F|2:E|19:F|13:E|2:F|4:E|13:F|3:E|1:F|1:E|1:D|2:E|76:F|1:E|1:B|1:9|1:D|1:C|1:7|1:5|18:4
11:D|1:E|3:F|1:E|20:F|12:E|3:F|2:E|14:F|5:E|1:D|2:E|75:F|1:E|1:C|1:9|1:C|1:D|1:7|1:5|19:4
11:D|1:E|4:F|1:E|19:F|12:E|3:F|3:E|13:F|4:E|1:F|1:D|2:E|75:F|1:D|1:9|1:B|1:E|1:8|1:6|20:4
12:D|1:E|3:F|2:E|19:F|11:E|20:F|3:E|1:F|2:D|1:E|74:F|1:D|2:9|1:E|1:8|1:6|1:5|20:4
13:D|1:E|3:F|1:E|50:F|3:E|1:F|2:D|1:E|73:F|1:E|1:B|1:9|1:D|1:A|1:6|1:5|21:4
5:D|9:E|54:F|3:E|1:F|1:E|2:D|1:E|71:F|1:E|1:C|1:9|1:C|1:D|2:6|22:4
4:E|64:F|3:E|1:F|4:E|71:F|1:D|1:9|1:A|1:D|1:8|1:6|23:4
68:F|3:E|1:F|4:E|65:F|1:E|4:F|1:E|2:9|1:E|1:8|1:6|1:5|23:4
68:F|8:E|55:F|1:E|1:F|11:E|1:F|1:E|1:B|1:9|1:C|1:A|1:6|1:5|24:4
69:F|1:E|1:D|1:E|1:F|3:E|53:F|5:E|9:D|1:E|1:F|1:C|1:9|1:A|1:D|1:6|1:5|25:4
69:F|1:E|1:D|1:E|1:F|3:E|41:F|3:E|3:F|6:E|3:D|1:E|3:D|2:C|1:D|1:C|2:D|1:E|1:F|1:E|2:9|1:E|1:8|1:5|4:4|1:3|8:4|1:3|12:4
69:F|1:E|1:D|1:E|1:F|3:E|27:F|2:E|3:D|1:E|4:F|7:E|1:F|8:E|4:D|4:B|1:D|2:C|1:D|1:E|1:F|1:E|1:B|1:9|1:D|1:8|1:5|5:4|2:3|5:4|4:3|1:4|1:3|9:4
1:E|68:F|1:E|1:D|1:E|1:F|2:E|1:D|22:F|1:E|2:D|3:C|2:D|1:E|3:F|10:E|1:F|3:E|1:D|1:E|1:F|1:D|1:C|2:B|1:D|4:B|4:D|3:E|1:C|1:9|1:C|1:A|2:5|1:3|3:4|3:3|1:4|2:3|2:4|6:3|3:4|5:3|1:4
1:C|1:E|67:F|1:E|2:D|1:F|2:E|1:D|1:E|21:F|1:D|1:C|2:D|2:E|3:F|1:E|2:F|9:E|1:F|1:E|1:D|1:C|2:B|2:E|3:B|1:D|2:C|3:D|1:E|3:D|1:E|1:F|1:D|1:9|1:A|1:C|1:6|1:5|1:4|2:3|2:4|12:3|1:4|3:3|1:4|5:3|1:4
1:D|1:C|1:E|6:F|1:E|5:F|7:E|2:F|1:E|1:F|1:E|1:F|9:E|1:F|12:E|19:F|1:E|2:D|2:E|2:D|1:E|8:F|5:E|8:F|2:E|6:F|2:E|2:F|8:E|2:F|1:C|3:B|1:C|1:F|1:D|1:B|1:C|1:D|1:E|9:D|1:F|1:E|2:9|1:D|1:6|1:5|1:4|2:3|3:4|3:3|1:4|3:3|1:4|5:3|2:4|2:3|2:4|4:3
1:E|1:D|1:C|1:D|5:F|4:E|1:F|8:E|2:D|2:E|1:D|2:C|8:B|2:E|1:C|10:B|1:D|9:F|4:E|2:F|5:E|1:D|2:E|2:D|1:E|4:F|1:E|3:F|5:E|15:F|3:E|1:F|1:E|1:F|2:E|1:D|1:C|2:B|1:C|2:E|2:B|1:9|1:B|2:E|6:D|2:C|2:D|2:B|1:C|2:E|1:A|1:9|1:D|1:8|1:5|1:4|29:3
1:C|1:E|1:D|1:C|1:D|4:F|6:E|3:D|1:C|6:B|1:E|1:D|5:B|1:9|5:B|1:E|1:D|11:B|1:E|8:F|4:E|2:F|3:E|1:F|1:E|1:D|2:E|2:D|1:E|4:F|2:E|2:F|4:E|10:F|5:E|1:F|2:E|2:F|1:D|1:C|6:B|1:D|1:F|1:C|3:9|1:C|2:E|4:D|1:C|3:B|1:D|2:B|1:C|1:D|1:F|1:C|1:7|2:A|1:5|1:4|30:3
1:9|1:C|1:E|1:D|1:C|1:D|1:E|1:F|5:E|1:F|12:E|1:F|1:E|5:D|5:C|1:D|1:F|1:C|10:B|1:D|9:F|4:E|1:F|3:E|1:F|1:E|1:D|1:E|1:F|2:D|1:E|4:F|2:E|14:F|7:E|1:D|2:C|2:E|3:B|4:9|1:B|2:E|2:B|1:C|1:D|2:E|1:D|2:B|1:D|1:B|2:9|1:B|1:C|1:D|1:C|1:D|1:E|1:F|1:D|1:7|1:A|1:C|1:5|1:4|31:3
1:B|1:9|1:A|1:E|1:D|1:C|1:D|20:E|1:F|11:E|2:F|11:E|9:F|4:E|1:F|3:E|1:F|1:E|2:D|1:F|3:D|20:F|3:E|1:D|1:C|3:B|1:9|1:C|1:F|1:D|4:9|2:B|1:C|1:D|7:E|1:C|2:9|1:B|1:C|3:B|1:C|3:D|1:E|1:F|1:E|1:9|1:7|1:D|1:6|1:5|1:4|30:3|1:4
3:9|1:A|1:E|1:D|1:C|1:D|32:E|1:F|11:E|18:F|1:E|2:D|1:E|3:D|20:F|1:D|2:B|1:9|1:B|4:9|1:D|1:F|1:C|2:B|1:C|1:D|11:E|3:B|1:D|2:C|2:B|2:D|1:C|1:D|2:E|1:A|1:7|1:C|1:8|1:5|1:4|30:3|2:4
1:9|2:7|2:9|2:E|1:D|1:C|1:E|1:F|3:E|1:D|38:E|1:F|3:E|14:F|2:D|1:E|3:D|20:F|1:D|8:9|17:E|4:D|1:C|3:B|2:C|2:B|1:D|1:E|1:C|1:7|1:C|1:8|1:5|1:4|31:3|2:4
1:9|1:A|3:7|1:A|2:E|2:C|2:E|3:D|1:C|1:D|2:E|9:D|26:E|1:F|10:E|6:F|2:D|2:E|2:D|9:F|3:E|8:F|1:C|4:9|2:B|1:C|1:D|13:E|2:D|2:E|2:D|1:C|1:D|2:B|2:9|1:C|3:B|1:E|1:D|1:7|1:A|1:C|1:5|1:4|30:3|3:4|1:5
2:9|1:B|1:9|2:7|1:9|1:E|1:D|1:C|1:D|2:E|1:B|3:9|1:C|1:E|1:B|9:9|1:C|1:E|1:C|4:B|5:C|1:D|1:E|6:D|5:E|1:F|10:E|6:F|2:D|2:E|2:D|1:E|4:F|1:E|2:F|2:E|2:D|1:E|6:F|1:E|3:B|1:C|1:D|15:E|2:B|1:9|1:B|1:E|1:D|2:B|1:C|1:B|3:9|1:B|1:C|1:B|1:D|2:E|1:9|1:7|1:D|1:6|1:4|30:3|3:4|1:6|1:D
2:7|6:9|2:D|1:C|1:D|1:E|1:D|1:B|3:9|1:C|1:E|1:B|9:9|1:D|1:E|10:9|1:E|1:D|9:9|1:B|1:E|8:F|3:E|2:F|2:E|1:F|1:E|2:D|1:E|2:D|1:E|3:F|3:E|1:F|1:E|3:D|1:E|6:F|16:E|3:D|1:E|1:A|3:9|1:D|1:E|3:9|1:C|1:9|3:B|1:D|1:B|1:C|2:E|1:C|1:7|1:C|1:8|1:5|1:4|29:3|3:4|1:8|1:E|1:F
1:9|1:7|2:6|1:7|1:9|1:B|2:9|2:D|2:C|1:E|1:D|4:9|2:D|1:B|9:9|1:E|1:D|9:9|1:B|1:E|1:A|9:9|1:C|8:F|3:D|1:E|1:F|1:E|1:D|2:E|2:D|1:E|1:D|1:C|1:E|2:F|4:E|1:F|1:E|3:D|1:E|4:F|1:E|1:F|13:E|1:C|1:B|3:9|2:E|3:9|1:A|1:E|1:C|1:9|1:B|2:C|3:B|1:C|2:B|1:D|1:F|1:D|1:7|2:A|1:5|1:4|29:3|3:4|1:A|1:F|1:E|1:A
3:9|5:7|2:9|2:D|2:C|1:E|1:D|1:B|2:9|1:B|2:D|9:9|1:B|1:E|1:B|9:9|2:D|9:9|1:B|1:E|7:F|1:D|1:C|1:D|1:E|1:F|1:E|1:D|2:E|2:D|1:E|1:D|1:C|1:D|1:F|1:E|1:F|3:E|1:F|1:E|1:D|8:E|1:F|7:E|2:D|1:E|1:D|6:9|1:A|1:E|1:C|1:9|1:A|1:C|1:D|1:E|1:C|2:B|1:C|2:B|1:9|1:B|1:C|1:9|1:B|2:E|2:9|1:C|1:5|1:4|30:3|1:4|1:5|1:C|1:F|1:E|1:A|1:8
3:7|3:9|1:7|1:8|1:6|2:7|2:D|1:B|1:C|4:E|2:D|2:E|8:D|1:C|2:E|6:C|3:B|1:C|1:E|1:C|9:9|1:D|1:E|6:F|1:E|1:C|2:D|1:F|1:E|1:D|2:E|2:D|1:E|1:D|1:C|1:D|3:F|3:E|1:F|14:E|1:D|1:C|1:A|2:9|1:C|1:E|1:B|5:9|1:B|1:D|1:E|2:D|3:E|1:D|2:B|1:C|1:B|3:9|3:B|2:E|1:B|1:7|1:C|1:6|2:4|29:3|1:4|1:5|1:D|1:F|1:D|1:8|1:6|1:4
1:9|1:7|2:6|5:9|3:7|1:C|1:D|1:B|1:C|3:E|3:D|2:E|9:D|2:E|9:D|9:E|2:D|1:E|1:F|1:E|5:F|1:E|2:D|6:E|2:D|1:E|1:D|1:C|1:D|1:E|2:F|2:E|2:F|11:E|1:D|1:B|6:9|2:D|1:9|1:A|1:C|2:D|4:E|1:D|1:E|3:D|3:9|1:B|3:9|1:B|1:C|1:B|1:D|1:E|1:C|1:7|1:C|1:8|1:4|30:3|1:4|1:8|2:E|1:C|1:8|1:6|2:3
2:7|1:9|6:7|3:9|1:7|1:C|1:D|1:B|1:C|3:E|3:D|1:E|10:D|1:E|10:D|2:E|1:D|20:E|1:F|1:E|2:F|1:E|1:D|2:E|1:C|1:D|1:F|5:E|1:F|7:E|2:F|1:E|1:F|1:A|7:9|6:E|3:D|1:E|4:D|1:E|1:C|2:9|1:C|2:B|2:9|1:C|2:B|2:E|1:9|2:A|1:5|29:3|2:4|1:8|2:E|1:A|1:8|1:5|2:3|1:4
1:7|2:6|2:7|2:9|1:7|2:6|1:7|2:9|1:7|1:C|1:D|2:B|2:E|1:D|3:C|4:D|6:C|1:D|1:E|1:D|1:C|8:D|1:E|5:D|16:E|1:F|4:E|2:D|1:E|2:C|10:E|1:D|5:F|2:E|4:9|1:A|1:C|1:D|5:E|5:D|1:E|1:C|1:B|1:9|1:C|1:D|1:C|2:B|1:C|3:9|1:B|2:9|1:D|1:E|1:A|1:8|1:C|1:5|30:3|1:4|1:A|1:F|1:D|2:8|3:3|1:4|1:5
1:6|7:7|1:9|6:7|1:A|1:D|2:B|1:D|1:C|4:9|1:D|1:A|1:9|5:7|1:9|1:7|1:C|1:E|5:9|3:A|1:B|1:D|1:E|3:C|6:D|11:E|1:F|4:E|2:D|1:E|2:C|6:E|1:F|1:D|2:C|1:D|5:F|1:E|1:D|1:B|1:C|8:E|6:D|1:E|1:A|3:7|1:D|1:C|1:B|1:9|1:B|1:9|2:7|1:9|2:B|1:C|1:E|1:C|1:7|1:C|1:5|1:4|29:3|1:5|1:D|1:F|1:C|1:8|1:6|2:3|1:4|1:8|1:C|1:E
1:3|1:4|1:6|4:7|2:6|1:7|3:9|1:7|1:6|1:7|1:A|1:D|2:B|1:D|1:C|1:9|2:7|1:9|1:D|1:9|8:7|1:C|1:D|8:7|1:9|1:E|1:9|8:7|1:C|1:E|1:D|5:F|3:D|2:E|1:D|2:E|2:D|1:E|1:D|1:C|2:E|1:F|3:D|1:E|1:D|2:C|1:D|4:F|9:E|1:D|2:E|2:D|1:A|1:9|2:7|1:C|1:E|3:7|1:C|1:D|2:7|1:9|1:B|3:9|2:B|1:C|1:E|1:D|1:7|1:A|1:8|1:4|29:3|1:8|2:E|1:A|1:8|1:5|1:4|1:5|1:A|2:E|1:D|1:8
2:3|1:4|1:6|1:7|1:5|1:6|4:7|1:6|2:7|1:9|2:7|1:A|1:D|2:B|1:D|1:C|4:9|1:D|1:9|8:7|1:D|1:A|8:7|1:C|1:D|9:7|1:E|1:D|5:F|1:D|2:B|1:D|1:E|2:C|3:D|1:E|2:C|1:D|2:E|1:D|1:C|1:D|1:E|2:C|1:D|12:E|1:D|1:C|1:A|1:E|1:C|6:7|2:D|1:A|1:C|2:D|1:C|2:9|1:B|3:9|1:B|2:9|1:D|1:E|1:7|2:8|1:4|27:3|2:4|1:8|2:E|1:8|1:6|1:4|1:8|1:C|2:E|1:A|1:6|1:4|1:3
4:3|1:6|2:7|1:6|5:7|1:5|1:6|1:7|2:9|1:A|1:D|2:B|1:D|1:E|1:D|2:C|2:D|9:C|1:E|1:C|2:B|6:A|1:E|1:A|1:9|7:7|1:D|1:E|5:F|1:E|2:B|1:D|1:E|2:C|3:D|1:E|1:C|1:B|1:D|2:E|1:D|1:C|1:D|12:E|1:D|1:C|1:A|1:9|2:7|1:A|1:E|1:9|2:7|1:A|1:C|2:D|1:E|5:D|1:B|1:9|1:B|1:9|3:7|1:B|1:9|1:C|1:E|1:A|1:7|1:C|1:4|28:3|1:4|1:A|1:F|1:D|1:8|1:6|1:8|1:D|1:F|1:D|1:8|1:5|4:3
5:3|1:4|1:6|3:7|1:6|1:5|5:7|1:6|1:7|1:8|1:C|2:B|3:D|2:C|3:D|4:C|1:D|2:C|1:D|1:E|9:D|1:E|9:D|7:E|3:D|1:E|5:D|1:E|1:D|1:B|1:C|16:E|1:9|6:7|1:C|1:D|1:C|9:D|1:C|1:D|1:A|2:7|1:9|1:7|2:9|1:B|1:9|1:B|1:E|1:C|1:7|1:C|1:5|1:4|27:3|1:5|1:C|1:E|1:A|1:8|1:A|2:E|1:C|1:6|1:4|4:3|1:4|1:8
6:3|1:4|1:6|1:7|1:6|2:7|2:6|4:7|2:6|1:8|1:C|1:B|1:9|2:D|1:C|2:B|1:C|1:D|8:C|2:D|5:C|11:D|4:E|2:D|11:E|1:C|2:D|1:B|1:C|11:E|3:F|2:E|4:7|1:9|1:A|1:C|1:E|8:D|1:C|1:9|1:7|1:A|1:D|2:9|1:B|5:9|1:7|2:E|1:7|1:A|1:8|1:4|26:3|1:4|1:6|1:D|1:E|2:8|1:D|1:E|1:A|1:5|1:4|5:3|1:6|1:C|1:D
8:3|1:6|1:7|1:6|1:5|4:7|2:5|3:7|1:8|1:C|1:B|1:9|1:D|1:C|3:7|1:A|1:C|1:9|2:7|5:9|1:D|1:C|3:9|4:B|1:C|1:E|8:D|2:E|5:D|2:E|1:D|5:E|1:C|1:D|1:E|1:B|1:C|6:E|1:D|1:C|1:B|1:E|4:F|1:E|1:C|1:9|1:A|1:C|4:D|1:E|4:D|1:C|1:A|1:C|1:D|3:7|1:C|1:B|2:9|1:B|3:7|1:9|1:7|1:C|1:E|3:A|1:4|24:3|2:4|1:3|1:8|1:E|1:D|2:8|1:D|1:8|1:5|6:3|1:4|1:8|1:D|2:A
9:3|1:5|2:7|1:6|1:7|1:5|1:6|2:7|2:6|2:7|1:8|1:C|1:B|1:9|1:D|1:A|3:7|1:A|1:B|8:7|1:D|1:7|7:6|2:C|7:7|1:8|1:E|1:C|5:E|1:D|1:C|1:D|1:E|2:D|1:E|1:D|1:C|1:E|2:B|3:E|2:C|1:E|3:B|1:E|3:F|2:E|9:D|1:C|1:A|1:8|3:7|1:D|1:A|1:7|1:9|1:B|1:C|2:7|1:9|2:7|1:9|1:B|1:9|1:B|1:E|1:C|1:7|1:C|1:5|24:3|1:4|1:5|1:8|1:A|1:E|1:C|3:8|1:4|7:3|1:5|1:C|1:D|1:A|1:C|1:8
10:3|1:4|3:6|1:7|1:6|1:5|1:6|3:7|1:6|1:5|1:7|1:C|1:A|1:9|1:D|1:A|2:8|1:7|1:C|1:A|7:7|1:8|1:C|1:7|6:6|1:7|1:D|1:8|5:6|2:7|1:A|1:E|5:F|1:C|1:9|1:B|1:E|1:C|1:B|2:D|1:C|1:E|2:B|1:C|1:D|1:E|1:B|1:C|1:E|2:B|1:C|3:E|2:D|1:E|3:D|1:C|1:A|1:9|1:7|1:D|1:B|3:7|1:8|1:9|1:C|1:D|1:C|2:D|1:C|3:9|1:B|3:9|2:7|2:D|1:7|1:C|1:5|22:3|1:5|1:8|1:A|1:D|2:F|1:E|1:C|1:8|1:5|8:3|1:4|1:8|1:D|3:A|1:4|1:2
11:3|1:4|2:6|1:5|3:6|1:7|1:6|1:5|2:7|1:6|1:8|1:C|1:B|1:9|2:D|3:B|2:C|7:B|1:C|1:D|2:B|1:C|2:B|2:A|1:C|1:D|3:A|2:8|1:9|1:8|1:A|2:E|4:F|1:E|2:9|1:D|1:C|1:B|1:C|1:D|1:C|1:E|2:B|1:C|1:D|1:E|1:C|1:D|1:E|1:D|1:E|6:D|1:E|1:A|1:8|5:7|1:D|1:B|1:A|3:C|1:B|1:C|1:D|4:C|1:9|1:7|1:9|3:7|2:9|1:C|1:E|1:8|1:A|1:8|1:4|16:3|2:4|1:5|1:8|1:A|1:D|1:E|1:F|1:E|1:C|1:A|1:8|1:6|1:5|9:3|1:6|1:D|1:C|2:A|1:5|3:2
3:4|10:3|1:5|4:6|1:5|2:6|2:5|2:6|1:7|1:C|1:A|1:9|1:C|1:D|3:B|1:C|8:B|1:D|1:C|1:B|6:C|2:D|3:C|5:D|1:E|1:D|5:E|1:D|2:E|1:D|1:E|1:D|1:C|1:E|2:C|1:D|5:E|3:D|5:E|1:D|4:7|1:8|1:A|1:C|1:D|3:C|1:B|2:C|1:D|1:8|2:7|1:B|1:9|2:7|1:9|2:7|1:9|1:7|1:9|1:E|1:A|2:8|1:4|14:3|1:4|1:5|1:8|1:A|1:D|1:E|1:F|1:E|1:C|1:A|2:8|1:C|1:A|1:6|1:5|8:3|1:4|1:A|1:D|2:A|1:8|1:3|1:2|1:1|2:2
1:8|1:5|3:4|9:3|1:4|1:6|2:5|1:6|2:5|4:6|1:5|1:6|2:A|1:9|2:C|3:7|1:B|1:9|5:7|2:9|1:D|7:B|1:C|1:D|7:C|1:D|1:E|6:D|3:E|1:D|1:E|1:D|1:C|2:D|1:C|1:D|2:E|2:D|1:E|1:C|2:B|1:E|3:F|1:E|1:C|1:9|1:A|2:C|1:D|1:C|2:D|2:C|1:A|1:9|1:8|2:C|2:6|1:8|1:B|3:9|5:7|1:D|1:C|1:8|1:A|1:4|11:3|1:4|1:5|1:8|1:A|1:D|1:E|1:F|1:E|1:C|1:8|1:6|1:5|2:4|1:A|1:E|1:A|1:5|1:4|8:3|1:6|1:D|1:C|2:A|1:5|1:2|3:1|2:2
2:F|1:E|1:D|1:A|1:8|1:6|1:5|1:4|1:3|1:4|4:3|1:4|2:6|1:5|2:6|1:5|1:6|2:5|1:7|1:6|1:7|2:A|1:9|1:D|1:A|3:6|1:B|1:8|4:6|2:5|1:8|1:C|1:6|4:5|2:6|2:A|2:6|3:7|2:8|1:D|1:C|5:E|2:C|1:E|3:D|1:C|2:D|2:C|2:D|2:B|1:E|1:B|2:9|5:E|3:D|2:C|1:B|1:9|1:D|1:A|1:8|2:6|1:7|1:8|1:D|1:A|3:B|1:9|5:7|1:9|1:7|1:C|1:D|1:7|1:A|1:5|8:3|1:4|1:6|1:8|1:C|1:D|2:E|1:D|1:A|1:8|1:6|2:4|3:3|1:5|1:C|1:D|1:8|1:5|8:3|1:4|1:A|1:D|2:A|1:6|4:2|2:1|2:2
1:8|1:A|2:D|1:E|2:F|1:E|1:D|1:C|2:8|1:5|1:4|2:3|1:4|1:5|3:6|2:5|2:6|1:5|1:6|1:5|1:6|1:8|1:A|1:9|2:C|1:8|1:7|1:8|1:C|2:8|1:7|3:8|1:7|2:A|7:6|1:D|1:8|6:6|1:A|1:D|1:E|3:F|1:E|2:9|1:D|1:C|1:9|3:C|1:D|2:B|1:C|1:D|1:9|1:B|1:E|2:C|4:D|1:C|1:D|1:C|1:A|1:9|1:8|2:6|1:8|1:D|2:8|4:C|1:D|4:B|2:7|1:9|4:7|1:8|1:E|1:8|1:A|1:6|1:4|4:3|1:4|1:6|1:8|1:C|1:E|1:F|1:E|1:D|1:A|1:8|1:5|1:4|7:3|1:8|1:E|1:C|1:6|1:4|8:3|1:8|1:D|2:A|1:8|1:4|2:2|2:1|5:2
1:6|1:8|2:C|2:8|1:A|1:C|1:D|1:E|2:F|2:E|1:C|1:A|1:8|3:6|1:5|4:6|2:5|1:6|2:5|1:8|1:B|1:9|1:C|1:D|1:B|1:9|1:B|1:C|6:9|1:B|1:C|7:B|2:C|7:A|6:E|1:C|1:A|1:C|1:D|1:C|2:D|1:C|1:E|1:B|1:A|1:C|1:E|2:D|1:E|8:D|1:8|3:6|1:7|1:8|1:C|3:D|3:C|1:D|1:A|1:7|1:6|1:B|1:9|4:7|1:8|1:B|1:C|1:E|1:A|2:8|3:4|1:6|1:8|1:C|3:E|1:D|1:A|1:8|1:5|1:4|9:3|1:4|1:8|1:E|1:8|1:5|8:3|1:5|1:A|1:C|2:A|1:6|3:2|3:1|5:2
1:3|1:5|1:6|1:A|1:D|1:8|3:4|1:6|1:8|1:A|1:C|1:D|1:E|3:F|1:E|1:D|1:C|1:A|2:8|1:5|2:6|2:5|2:6|1:8|1:A|1:9|1:C|1:D|3:9|1:B|7:9|1:C|1:B|6:9|1:D|7:B|2:D|2:C|5:D|1:E|1:D|1:E|1:D|1:C|1:E|1:B|1:C|1:E|3:D|1:E|1:C|1:B|1:A|1:E|2:F|1:E|1:D|2:8|1:A|1:C|4:D|2:C|1:A|2:8|1:C|2:6|1:8|1:B|1:7|1:8|1:C|2:B|2:C|1:E|1:D|1:8|1:A|1:6|1:8|1:C|1:E|1:F|1:E|1:D|1:A|1:8|1:5|1:4|12:3|1:4|1:A|1:D|1:8|1:5|8:3|1:8|1:D|2:A|1:8|1:3|5:2|2:1|5:2
2:3|1:4|1:5|1:8|1:C|1:D|1:6|4:3|2:4|1:5|1:6|1:8|1:A|1:D|1:E|3:F|1:E|1:D|2:A|1:8|3:6|1:5|1:8|1:A|1:9|1:D|1:C|2:5|1:8|1:A|1:6|2:5|3:6|1:8|1:B|6:7|1:8|1:C|2:8|1:7|3:9|1:A|1:D|1:C|4:D|2:C|1:E|3:D|1:C|1:E|1:B|1:A|1:E|1:D|1:C|1:B|1:D|3:9|3:E|6:D|1:C|1:A|1:D|1:A|1:8|2:6|1:8|1:A|1:C|1:9|3:B|1:C|5:D|2:E|1:8|1:A|1:8|1:E|1:F|1:D|1:A|1:8|1:5|1:4|15:3|1:5|1:D|1:C|1:6|1:4|7:3|1:4|1:A|1:C|2:A|1:5|9:2|3:1|2:2
4:3|1:4|1:6|1:8|1:D|1:A|1:5|8:3|1:4|1:5|1:6|1:8|1:A|1:D|2:E|3:F|1:E|1:D|1:A|2:8|1:A|1:9|1:D|1:C|2:8|2:A|6:6|2:A|6:5|1:C|1:8|6:5|2:C|4:E|2:7|1:D|2:C|1:D|1:C|1:D|1:C|1:A|2:C|1:A|1:9|1:D|2:B|1:C|2:D|1:C|2:D|1:C|1:A|1:8|1:7|1:6|1:8|1:D|1:8|1:A|2:C|5:D|4:E|5:F|1:8|1:A|1:6|2:8|1:5|1:4|18:3|1:8|1:E|1:A|1:5|8:3|1:8|1:D|1:A|1:C|1:8|11:2|3:1|2:2
6:3|1:5|1:6|1:A|1:D|1:8|12:3|1:5|1:6|2:8|1:A|1:D|2:E|2:F|1:E|2:A|1:9|1:E|1:D|1:C|1:B|1:C|1:D|1:C|1:B|1:C|3:B|1:D|6:A|1:C|1:D|1:A|5:8|1:A|3:E|1:F|1:E|1:8|1:7|2:C|1:B|1:D|1:C|1:D|1:C|2:B|3:C|7:D|1:E|1:C|1:7|3:8|1:A|1:D|5:E|5:F|4:E|2:D|1:C|3:A|1:8|1:4|21:3|1:8|1:E|1:8|1:5|7:3|1:4|1:A|1:C|2:A|1:4|2:2|2:1|13:2
1:4|6:3|1:4|1:5|1:8|1:C|1:A|1:5|11:3|3:5|1:4|2:6|2:8|1:C|2:D|1:8|1:C|1:A|1:E|4:F|12:E|2:D|9:E|7:D|1:E|1:D|1:E|3:D|1:B|1:D|4:E|3:D|1:E|3:F|3:E|4:F|4:E|1:D|2:C|1:A|4:8|1:6|3:5|1:8|1:A|1:8|1:A|1:4|20:3|1:4|1:A|1:D|1:8|1:4|5:3|1:2|1:3|1:6|1:C|2:A|1:8|1:3|5:1|13:2
1:C|1:6|6:3|1:2|1:4|1:6|1:A|1:D|1:8|1:4|10:3|1:4|3:5|2:4|2:6|1:5|1:6|2:8|2:C|5:D|8:E|19:F|2:E|3:F|1:E|1:C|1:D|1:B|1:F|1:E|7:F|4:E|1:D|2:C|2:A|3:9|3:7|2:9|1:7|1:9|1:6|5:3|1:4|1:A|1:7|1:A|1:4|20:3|1:4|2:C|1:5|7:3|1:4|1:A|1:C|1:A|1:8|1:4|1:1|2:2|4:1|13:2
1:5|2:A|1:6|7:3|1:5|1:6|2:C|1:5|3:3|1:2|7:3|1:4|3:5|1:4|2:5|2:6|1:4|1:6|1:A|2:9|1:A|14:9|1:A|1:B|5:C|3:D|8:E|2:F|1:E|1:C|1:E|1:C|3:E|2:D|2:C|2:B|1:9|1:B|1:A|1:7|2:6|1:5|1:6|1:8|1:C|1:B|5:9|1:6|1:5|1:7|1:4|5:3|3:8|1:5|20:3|1:5|1:D|1:8|1:5|6:3|1:2|1:6|1:C|2:A|1:5|3:2|6:1|13:2
2:3|1:5|2:A|1:5|1:3|2:2|4:3|1:5|1:8|1:C|1:8|1:4|10:3|1:4|3:5|1:4|5:5|1:6|1:A|1:7|1:A|1:B|2:9|1:A|6:9|2:B|5:9|2:B|3:9|9:B|3:C|1:D|1:C|1:D|1:A|1:B|1:C|2:B|1:C|3:B|3:D|1:C|2:6|1:7|3:9|1:B|1:9|2:7|1:6|1:9|1:7|1:6|1:7|1:6|5:3|1:6|1:A|1:6|1:8|20:3|1:8|1:D|1:8|1:4|2:2|2:3|1:2|1:3|1:4|1:8|1:C|1:A|1:8|1:4|10:1|13:2
3:2|1:3|1:6|1:A|1:8|1:5|6:3|1:4|1:6|1:A|1:C|1:6|10:3|2:4|4:5|2:4|2:5|1:6|1:A|1:7|1:9|1:8|2:5|1:8|1:6|4:5|1:6|1:A|3:6|2:7|1:8|1:B|1:7|3:8|1:7|1:8|1:C|1:A|3:C|1:9|1:A|1:C|1:B|1:C|1:B|1:C|1:9|1:C|1:D|3:C|1:9|1:7|1:A|2:E|1:D|1:B|4:9|1:7|1:B|1:8|1:6|3:7|1:9|3:7|5:3|1:4|1:A|1:6|1:8|1:4|18:3|1:4|1:A|1:C|1:5|3:3|3:2|1:3|1:5|3:A|1:5|2:2|10:1|13:2
5:2|1:3|1:6|1:A|1:8|1:4|1:3|1:2|2:3|1:2|1:3|1:4|1:6|2:A|1:4|1:2|8:3|1:4|1:5|1:4|1:5|2:4|1:5|1:4|3:5|1:A|1:7|1:9|1:A|1:7|2:9|5:7|2:9|5:7|1:A|1:8|5:6|2:A|2:E|1:D|1:6|1:7|1:C|1:7|1:8|1:B|1:C|2:A|2:9|1:7|1:A|2:9|1:A|2:B|2:9|1:7|1:6|2:5|1:7|1:B|3:9|1:7|1:9|1:6|1:5|1:7|1:5|5:3|3:8|1:4|18:3|1:5|1:C|1:A|1:5|3:3|1:2|1:3|1:2|1:4|1:8|1:A|2:8|1:3|1:2|12:1|13:2
7:2|1:3|1:6|1:A|1:8|1:3|1:2|2:3|2:2|1:3|1:5|1:8|1:C|1:8|9:3|1:4|1:6|1:5|2:4|1:5|2:4|1:5|1:4|1:5|3:8|1:A|2:7|1:A|5:7|1:9|1:B|5:9|1:C|1:9|11:B|1:C|3:B|1:C|1:B|1:9|5:B|1:9|1:A|2:D|1:6|1:8|2:7|4:9|1:7|2:6|1:7|1:9|3:7|5:3|1:6|2:8|1:5|18:3|1:6|1:D|1:8|1:4|1:3|3:2|1:3|1:5|1:A|1:C|1:A|1:8|1:4|1:1|1:2|13:1|13:2
9:2|1:3|1:6|1:A|1:8|3:3|2:2|1:3|1:4|1:5|1:8|1:A|1:5|7:3|1:2|1:5|3:6|1:5|1:4|1:5|1:4|1:5|1:4|1:5|4:8|1:5|1:6|1:7|5:5|1:8|1:6|4:4|2:8|3:5|2:6|1:B|1:8|1:C|1:D|1:C|1:8|2:A|1:9|1:B|1:A|1:C|1:9|2:B|1:7|1:9|2:7|1:A|1:D|1:B|2:9|2:7|2:5|1:9|6:7|1:5|1:6|1:5|4:3|1:4|1:8|1:6|1:8|18:3|1:8|1:C|1:5|1:3|1:2|2:3|1:4|1:8|1:C|1:D|2:8|1:6|1:1|2:2|14:1|13:2
6:2|5:1|1:3|1:6|1:A|1:6|1:3|4:2|1:3|1:4|1:6|1:A|1:8|1:4|1:2|4:3|2:2|1:3|1:6|2:7|1:6|2:5|1:4|1:5|1:4|1:5|4:8|2:7|1:9|1:7|4:9|1:A|5:7|1:A|5:7|1:9|1:8|1:C|1:D|1:C|1:6|1:7|1:9|1:7|2:9|1:C|1:9|1:7|1:9|1:7|1:B|3:9|1:B|2:7|2:6|2:7|2:9|2:7|2:6|1:9|3:7|5:3|1:8|1:6|1:8|1:3|2:2|14:3|1:4|2:A|1:5|3:3|1:5|1:8|2:C|1:A|2:8|1:4|1:2|23:1|2:2|5:1
6:2|5:1|2:2|1:4|1:8|1:A|1:8|1:4|1:3|2:2|1:1|1:3|1:4|1:8|1:A|1:6|1:3|2:2|1:3|3:2|1:3|2:6|1:7|2:9|1:7|2:5|1:4|1:5|2:8|1:7|1:8|1:5|1:6|1:7|4:5|1:6|1:8|2:6|2:7|1:8|1:9|4:7|1:9|1:A|2:9|1:B|2:9|1:C|2:B|1:9|1:C|1:9|2:B|1:9|1:B|1:7|1:6|1:A|1:D|1:7|3:9|2:7|1:6|1:7|1:6|4:7|1:6|1:7|1:5|4:3|3:8|1:4|16:3|1:5|1:A|1:8|1:4|1:3|1:4|1:8|2:A|1:8|2:A|1:8|1:5|33:1
6:2|6:1|2:2|1:1|1:4|1:8|1:C|1:A|1:8|1:4|3:2|1:3|1:5|2:8|1:4|2:3|2:2|1:3|1:2|1:3|1:4|1:5|1:8|1:C|1:B|2:7|1:6|2:5|2:8|2:7|1:6|2:7|4:6|1:9|1:7|4:6|1:A|1:6|4:5|1:9|1:5|1:A|1:D|1:8|1:6|1:9|3:7|1:C|1:7|2:9|1:6|1:9|2:7|2:9|2:7|1:6|2:5|1:6|3:7|2:6|1:7|3:6|4:3|1:5|1:8|1:6|1:5|5:3|2:2|6:3|1:2|2:3|1:6|1:C|1:6|1:3|1:5|1:8|1:C|1:A|1:5|1:8|1:A|2:8|1:3|34:1
5:2|11:1|1:2|1:3|1:6|1:A|1:C|1:A|1:6|1:3|1:1|1:2|1:4|1:6|1:A|1:6|1:3|1:1|4:2|1:3|1:2|1:3|1:5|2:8|1:6|1:7|1:B|1:9|1:7|2:8|2:7|1:5|2:7|3:6|1:7|1:9|5:7|1:9|1:7|6:9|1:B|1:9|1:7|3:9|1:7|1:A|1:7|4:9|2:7|1:B|1:8|1:6|4:7|1:6|1:7|3:6|2:7|2:6|1:5|4:3|1:8|2:6|12:3|1:2|3:3|1:8|1:A|1:5|1:6|1:A|1:C|1:8|1:3|1:4|1:8|1:A|1:8|1:5|36:1
5:2|14:1|1:4|1:8|2:A|1:C|1:A|1:6|2:3|1:4|2:8|1:5|4:2|3:3|2:2|1:3|1:4|1:6|1:8|1:C|1:B|3:8|3:6|1:7|4:6|2:7|4:5|1:8|5:5|1:8|1:6|1:7|1:B|2:7|1:9|2:7|1:A|7:7|1:9|3:7|2:5|2:6|2:7|2:6|1:7|3:6|4:3|3:6|10:3|2:2|4:3|1:8|1:A|1:8|1:C|1:A|1:6|2:3|1:5|2:A|1:8|1:3|37:1
5:2|13:1|3:2|1:4|3:8|1:A|1:C|1:A|1:6|1:4|1:6|1:A|1:8|1:4|2:2|2:3|2:2|1:1|1:3|1:1|2:3|1:5|4:6|1:8|1:6|1:8|1:5|1:7|4:6|2:7|2:6|2:7|1:9|4:7|1:9|2:7|1:B|1:9|1:7|1:9|1:7|1:9|1:A|2:7|1:9|1:7|1:9|1:7|1:6|1:7|1:6|2:7|2:6|1:5|2:7|1:6|3:7|1:5|1:6|1:4|1:2|2:3|1:5|2:6|1:4|14:3|1:4|1:A|3:8|1:5|2:2|1:4|1:8|1:A|1:8|1:5|1:2|38:1
4:2|18:1|1:2|1:5|1:8|1:6|1:5|1:6|1:A|1:C|1:A|1:6|1:8|1:A|1:6|1:3|1:2|1:3|4:2|1:3|4:2|1:3|1:4|1:5|1:6|1:8|1:6|1:7|1:6|1:7|4:6|1:7|3:6|1:5|1:8|1:6|3:5|1:6|1:7|1:6|1:7|1:9|1:6|1:9|1:6|1:7|1:8|1:9|7:7|6:6|1:7|2:6|1:5|2:7|2:6|1:3|1:2|1:3|1:4|2:6|1:5|1:3|1:2|1:3|2:2|4:3|2:2|1:3|1:5|1:6|1:A|1:C|1:6|2:4|3:2|1:6|1:A|1:8|1:6|1:2|40:1
4:2|19:1|1:2|1:1|1:4|1:8|1:6|1:3|1:4|1:8|1:A|1:C|3:8|1:3|1:2|4:3|8:2|1:3|1:5|1:8|2:6|1:5|2:6|3:5|1:7|1:6|3:5|1:7|4:6|5:7|1:9|3:7|1:9|4:7|4:6|1:7|1:6|2:5|1:6|1:7|2:6|1:5|1:6|2:5|1:4|3:3|2:6|1:5|10:3|1:6|1:8|3:C|1:8|1:4|1:3|3:2|1:3|1:8|1:A|1:8|1:4|42:1
4:2|23:1|1:5|1:8|1:6|1:3|1:1|1:4|1:8|2:6|1:A|1:8|1:6|1:4|1:2|7:3|4:2|1:4|1:8|2:6|1:5|2:6|1:5|1:6|1:5|1:7|4:6|1:7|3:6|2:7|1:6|6:7|1:A|5:7|1:6|2:5|1:7|4:6|1:7|1:6|2:7|1:6|2:5|3:3|1:4|2:6|1:3|1:2|4:3|1:4|1:6|1:8|1:A|1:C|1:A|1:8|1:4|2:8|1:3|4:2|1:5|2:8|1:5|1:2|43:1
3:2|26:1|1:5|2:6|1:3|2:2|1:3|1:5|1:A|2:D|1:C|1:A|1:8|1:6|1:5|2:3|1:2|1:3|1:2|3:3|1:4|3:6|1:5|5:6|1:7|3:6|2:7|3:6|1:7|4:6|3:7|1:A|5:7|2:6|1:5|1:6|2:5|5:6|1:7|2:6|1:4|1:2|1:3|1:4|2:6|1:4|1:2|1:3|1:4|1:6|2:A|1:C|1:A|1:8|1:5|1:3|1:2|1:4|1:8|1:6|1:2|2:1|1:2|1:3|2:8|1:5|1:3|44:1|1:2
3:2|27:1|1:2|1:5|1:8|1:5|1:3|1:1|1:2|1:3|1:5|1:8|1:C|1:D|1:C|3:D|2:A|1:6|1:5|1:4|3:3|1:4|2:6|1:7|3:6|2:5|1:6|1:7|2:6|1:5|1:6|3:5|2:6|1:5|2:6|3:7|1:9|1:6|1:7|7:6|2:5|1:6|2:7|1:6|1:5|1:6|2:5|3:3|1:8|1:6|1:5|1:6|1:A|2:C|1:A|1:8|1:5|1:3|1:2|2:3|1:2|1:5|1:8|1:4|3:2|1:4|2:8|1:6|1:4|1:2|45:1|1:2
3:2|28:1|2:2|1:5|1:6|1:5|3:2|1:3|1:8|1:C|3:E|6:D|1:C|1:A|1:8|1:5|1:4|2:6|1:7|1:5|1:6|2:5|1:4|1:6|4:5|1:6|3:5|1:7|1:5|2:6|1:7|1:6|2:7|1:6|3:7|1:6|1:5|2:4|3:7|8:6|1:5|4:8|1:C|1:A|1:8|1:5|1:3|1:2|1:3|3:2|1:3|1:2|1:6|1:8|1:3|1:1|1:2|1:5|1:8|1:A|1:8|1:5|48:1|1:2
3:2|1:1|1:2|28:1|1:2|1:3|1:5|1:8|1:5|1:3|2:2|1:4|1:8|1:C|1:E|1:F|1:E|2:F|2:E|5:D|1:C|2:8|1:A|1:8|1:A|4:8|3:6|1:8|3:6|1:7|4:6|2:7|1:8|1:6|1:7|1:6|1:5|1:6|1:5|2:6|4:A|2:C|1:D|3:E|2:D|1:C|1:A|1:8|1:4|1:3|3:2|1:3|5:2|1:3|2:6|1:2|1:3|1:6|3:8|1:6|1:3|48:1|2:2
3:2|1:1|1:2|28:1|1:2|2:1|1:3|1:8|1:A|1:8|1:6|1:3|1:2|1:5|1:A|1:D|1:E|6:F|4:E|1:C|2:8|1:C|1:D|12:E|5:D|1:C|2:8|3:D|5:E|1:D|2:E|2:D|6:E|1:A|1:5|1:3|10:2|1:4|1:8|1:4|1:5|2:8|3:6|1:4|50:1|2:2
4:2|34:1|1:2|1:5|1:8|1:A|1:8|1:5|1:4|1:6|1:A|6:E|2:F|1:E|2:F|1:E|1:8|1:7|1:C|1:E|6:F|11:E|2:8|1:C|8:E|9:F|1:C|1:6|1:4|2:2|1:3|7:2|1:5|1:8|1:6|2:8|1:4|1:5|1:8|1:5|1:2|2:1|1:2|48:1|2:2
4:2|11:1|1:2|23:1|1:2|1:3|1:5|1:6|3:8|1:5|1:8|1:D|1:E|1:F|6:E|2:F|1:E|2:8|1:C|1:E|15:F|1:E|2:8|1:A|16:F|1:D|1:8|1:4|9:2|1:3|2:6|1:8|1:6|1:3|1:4|2:6|1:4|1:1|1:2|51:1|2:2
4:2|11:1|1:2|23:1|3:2|1:3|3:5|3:8|1:C|2:E|3:F|6:E|1:8|1:7|1:C|16:F|1:8|1:7|1:A|15:F|1:E|1:8|1:5|5:2|2:3|1:4|4:8|1:3|1:2|1:1|1:5|1:6|1:5|1:2|54:1|2:2
5:2|37:1|1:2|1:1|1:3|1:4|1:5|1:3|3:5|3:8|1:A|1:D|1:E|2:F|1:E|1:F|1:E|1:8|1:6|1:C|1:E|14:F|1:A|1:6|1:8|2:E|12:F|1:E|1:A|1:5|2:3|1:2|1:3|1:5|4:8|1:6|1:5|1:3|1:2|1:4|2:8|1:6|1:3|51:1|2:2|3:1|2:2
3:2|1:1|1:2|41:1|1:3|2:5|1:4|1:2|1:4|1:8|2:A|4:8|1:A|1:C|2:E|1:8|1:6|1:C|14:F|1:D|1:5|1:8|14:E|1:D|1:8|1:4|1:5|4:8|1:5|1:4|1:2|1:4|1:5|1:3|1:5|3:6|1:4|1:2|51:1|3:2|3:1|2:2
3:2|1:1|1:2|40:1|2:2|1:3|1:4|2:8|1:5|2:4|1:5|1:4|1:5|1:6|6:8|1:5|1:8|2:C|3:D|10:E|1:5|1:8|4:E|1:D|1:C|2:A|2:8|6:6|2:8|1:5|1:4|3:2|1:3|3:5|1:6|3:5|1:3|53:1|3:2|3:1|2:2
2:2|45:1|2:2|1:1|1:4|3:6|2:5|1:4|1:3|2:2|1:3|1:5|1:6|2:8|1:6|1:5|4:8|2:6|4:5|2:6|2:8|2:5|1:6|2:5|1:6|10:8|1:5|1:3|1:1|4:2|2:3|1:5|2:6|1:5|1:4|1:5|1:4|1:2|11:1|3:2|38:1|5:2|3:1|2:2
1:2|47:1|4:2|1:3|1:4|1:5|3:6|1:8|1:6|1:4|5:2|1:3|3:5|2:6|9:8|1:6|1:5|3:8|1:6|1:5|1:4|1:3|5:2|1:3|1:4|1:3|3:2|1:3|1:4|3:6|2:4|2:6|1:5|2:2|12:1|3:2|38:1|5:2|3:1|2:2
1:2|47:1|3:2|2:1|1:2|1:4|2:5|1:4|1:5|1:8|1:A|3:8|1:6|1:5|2:3|1:4|1:3|6:2|3:3|2:2|1:3|1:4|1:3|10:2|1:3|1:4|1:3|1:2|1:5|4:6|1:5|1:4|4:5|1:3|1:2|14:1|3:2|38:1|5:2|3:1|2:2
1:2|44:1|3:2|7:1|1:2|1:5|1:6|3:5|3:6|5:8|7:5|2:4|2:3|2:2|1:4|2:3|1:4|2:5|2:6|5:8|1:5|1:8|2:6|1:5|2:3|1:4|4:5|1:4|1:2|8:1|2:2|15:1|3:2|29:1|3:2|1:1|6:2
1:2|44:1|3:2|10:1|1:3|5:5|2:4|2:5|3:6|11:8|1:4|7:8|4:6|1:5|1:4|1:3|1:2|1:3|1:4|2:5|1:4|3:5|1:3|10:1|3:2|14:1|3:2|29:1|10:2
1:2|44:1|3:2|8:1|1:2|2:1|1:2|4:5|3:8|1:6|1:5|1:4|1:3|2:4|3:5|4:6|2:5|1:4|1:5|2:6|1:5|1:4|2:2|1:1|1:2|1:3|1:4|1:3|8:5|1:4|1:3|1:1|2:2|9:1|3:2|14:1|3:2|29:1|10:2
1:2|15:1|3:2|34:1|6:2|3:1|1:3|5:5|1:6|3:8|1:5|4:6|3:5|4:4|2:5|3:6|3:8|1:6|2:5|1:4|1:3|1:4|1:5|1:4|2:5|1:4|2:2|12:1|3:2|5:1|6:2|3:1|3:2|3:1|3:2|20:1|13:2
1:2|15:1|3:2|34:1|6:2|4:1|1:2|1:4|1:5|1:4|1:6|2:8|2:6|2:5|1:8|7:6|2:5|3:6|2:5|6:4|2:5|1:4|3:5|2:2|1:1|1:2|12:1|3:2|5:1|6:2|3:1|3:2|3:1|3:2|20:1|13:2
1:2|15:1|3:2|34:1|6:2|3:1|4:2|1:4|1:5|1:4|1:5|4:8|2:5|5:6|2:5|1:4|4:6|3:8|1:4|1:5|3:4|3:5|1:3|2:1|2:2|13:1|3:2|8:1|3:2|3:1|3:2|3:1|2:2|21:1|13:2
1:2|15:1|3:2|26:1|3:2|8:1|3:2|3:1|3:2|2:1|1:2|1:4|1:5|3:6|1:5|2:6|2:5|5:6|1:5|1:6|2:5|3:6|6:4|1:5|1:4|1:2|21:1|2:2|3:1|6:2|3:1|3:2|26:1|13:2
1:2|15:1|3:2|26:1|3:2|14:1|3:2|4:1|1:2|1:4|2:5|1:6|3:5|2:6|1:8|2:6|1:5|1:4|5:6|1:5|4:4|2:5|1:3|23:1|2:2|3:1|6:2|3:1|3:2|26:1|13:2
1:2|15:1|3:2|25:1|4:2|8:1|3:2|3:1|3:2|2:1|2:2|2:1|1:2|1:5|2:6|4:5|4:6|1:4|1:6|4:5|3:4|1:5|1:8|1:4|1:2|24:1|2:2|3:1|6:2|3:1|3:2|26:1|13:2
1:2|15:1|3:2|25:1|9:2|3:1|17:2|1:4|4:6|5:5|1:4|4:5|3:4|1:6|1:8|1:4|2:2|3:1|3:2|3:1|9:2|3:1|3:2|5:1|3:2|6:1|6:2|23:1|13:2
1:2|15:1|3:2|25:1|9:2|3:1|18:2|1:1|1:4|2:6|2:5|1:6|2:8|4:6|1:5|1:4|1:5|1:8|1:5|4:2|3:1|3:2|3:1|9:2|3:1|3:2|5:1|3:2|6:1|6:2|23:1|13:2
1:2|15:1|3:2|25:1|9:2|3:1|21:2|1:4|1:5|1:6|1:7|6:5|3:6|1:3|1:1|4:2|4:1|2:2|3:1|9:2|3:1|3:2|5:1|3:2|6:1|6:2|23:1|13:2
1:2|15:1|6:2|11:1|3:2|8:1|6:2|3:1|12:2|3:1|9:2|2:1|1:3|1:5|1:6|3:7|1:9|1:8|1:6|1:4|1:1|6:2|6:1|3:2|3:1|6:2|3:1|5:2|3:1|6:2|3:1|9:2|20:1|13:2
1:2|15:1|6:2|11:1|3:2|8:1|6:2|3:1|12:2|3:1|8:2|1:1|2:2|1:1|1:2|1:3|1:4|3:5|1:4|9:2|6:1|3:2|3:1|6:2|3:1|5:2|3:1|6:2|3:1|9:2|20:1|13:2
1:2|15:1|5:2|12:1|3:2|8:1|7:2|2:1|12:2|2:1|11:2|1:1|2:2|2:1|5:2|2:1|6:2|6:1|3:2|3:1|5:2|4:1|6:2|2:1|6:2|3:1|9:2|20:1|13:2
1:2|15:1|5:2|12:1|3:2|9:1|28:2|3:1|6:2|3:1|11:2|3:1|3:2|3:1|6:2|6:1|14:2|3:1|9:2|20:1|13:2
1:2|15:1|5:2|12:1|3:2|9:1|28:2|3:1|6:2|3:1|11:2|3:1|3:2|3:1|6:2|6:1|14:2|3:1|9:2|20:1|13:2
1:2|12:1|8:2|12:1|3:2|9:1|57:2|3:1|8:2|4:1|6:2|2:1|18:2|20:1|13:2
1:2|8:1|1:2|3:1|8:2|12:1|3:2|9:1|20:2|3:1|34:2|3:1|9:2|3:1|5:2|3:1|18:2|20:1|13:2
1:2|8:1|1:2|3:1|8:2|12:1|3:2|9:1|20:2|2:1|35:2|3:1|9:2|3:1|5:2|3:1|18:2|20:1|13:2
16:1|5:2|12:1|3:2|8:1|12:2|3:1|17:2|9:1|3:2|3:1|6:2|11:1|3:2|14:1|6:2|3:1|9:2|20:1|13:2
16:1|6:2|11:1|3:2|8:1|12:2|3:1|20:2|6:1|3:2|3:1|5:2|12:1|3:2|14:1|6:2|3:1|9:2|20:1|13:2
16:1|6:2|11:1|3:2|8:1|12:2|3:1|18:2|14:1|5:2|12:1|3:2|14:1|6:2|3:1|9:2|20:1|13:2
45:1|3:2|37:1|3:2|3:1|3:2|14:1|3:2|23:1|9:2|22:1|11:2
45:1|3:2|23:1|2:2|12:1|3:2|3:1|3:2|14:1|3:2|23:1|9:2|23:1|10:2
45:1|3:2|37:1|3:2|20:1|3:2|23:1|3:2|3:1|3:2|23:1|10:2
27:1|1:3|3:2|2:3|2:2|1:1|1:2|2:1|1:2|5:1|2:2|1:1|1:2|8:1|1:2|2:1|1:2|1:1|2:2|112:1
22:1|1:2|1:3|5:4|1:5|1:A|1:C|1:A|1:5|1:4|1:6|2:A|1:8|1:5|1:4|1:5|3:6|1:5|1:4|3:3|1:4|2:3|3:2|2:1|1:2|2:1|1:2|4:1|2:2|108:1
18:1|1:2|10:3|1:4|1:5|1:6|1:5|2:4|1:5|3:8|1:5|1:4|1:6|1:8|1:A|1:8|1:A|1:6|1:4|1:6|4:A|1:6|2:4|1:5|2:A|1:8|2:4|1:5|2:6|1:5|2:3|3:4|4:3|1:2|1:1|1:2|98:1
14:1|2:2|28:3|1:4|1:3|3:4|5:5|2:4|1:5|2:8|1:6|1:5|1:4|1:6|2:A|1:8|2:5|1:A|1:C|1:A|2:5|1:8|2:C|1:8|1:4|1:5|1:8|1:A|2:8|2:5|1:6|1:8|1:6|2:4|6:3|80:1
10:1|56:3|1:4|2:3|4:4|1:5|2:6|3:5|1:7|1:8|1:9|1:7|2:6|1:A|1:9|1:B|1:8|3:5|1:B|2:9|1:6|4:4|1:3|75:1
4:1|1:2|3:3|1:4|47:3|1:4|12:3|1:4|3:3|1:4|2:3|10:4|2:5|4:4|3:5|6:4|1:2|74:1
4:3|1:4|54:3|1:4|3:3|2:4|3:3|1:4|3:3|1:4|3:3|1:4|1:3|6:4|1:5|4:4|3:3|1:4|3:3|2:4|1:3|1:4|2:3|1:2|73:1
2:4|21:3|1:4|29:3|1:4|3:3|2:4|3:3|3:4|1:3|2:4|3:3|1:4|3:3|5:4|1:5|3:4|1:5|4:4|8:3|1:4|2:3|1:4|3:3|72:1
2:4|4:3|4:4|2:3|3:4|4:3|2:4|3:3|2:4|3:3|3:4|3:3|1:4|5:3|1:4|4:3|1:4|4:3|1:4|4:3|2:4|3:3|2:4|2:3|9:4|1:3|5:4|1:5|3:4|1:5|5:4|3:3|1:4|3:3|3:4|1:3|1:4|3:3|71:1
6:4|2:3|4:4|3:3|2:4|4:3|2:4|4:3|2:4|4:3|1:4|5:3|1:4|4:3|1:4|4:3|2:4|3:3|2:4|4:3|1:4|4:3|1:4|3:3|1:4|1:5|4:4|1:5|3:4|2:5|3:4|1:5|5:4|3:3|1:4|4:3|6:4|1:3|1:2|70:1
3:4|3:3|2:4|3:3|3:4|3:3|4:4|2:3|5:4|1:3|4:4|3:3|2:4|4:3|2:4|3:3|2:4|4:3|2:4|3:3|2:4|4:3|1:5|1:4|3:3|1:5|1:4|1:3|2:4|1:5|4:4|2:5|3:4|2:5|3:4|1:5|1:4|3:3|1:4|2:3|7:4|1:3|1:4|1:3|69:1
1:3|4:4|2:3|11:4|3:3|3:4|4:3|2:4|4:3|2:4|3:3|3:4|1:3|6:4|1:3|2:4|1:5|1:4|3:3|2:4|4:3|1:5|1:4|3:3|1:4|1:5|4:4|1:5|4:4|1:6|4:4|2:5|3:4|1:5|3:4|1:3|2:4|3:3|6:4|1:3|1:4|1:2|68:1
2:5|2:4|2:5|9:4|3:3|3:4|4:3|3:4|3:3|4:4|2:3|5:4|2:3|2:4|4:3|2:4|4:3|2:4|3:3|1:4|1:5|5:4|1:5|4:4|2:5|4:4|1:6|4:4|1:6|1:5|4:4|1:5|5:4|1:3|1:4|1:3|7:4|1:3|1:4|1:3|67:1
5:4|4:3|3:4|3:3|4:4|3:3|10:4|4:3|2:4|4:3|2:4|4:3|1:4|1:5|1:4|1:3|3:4|1:5|5:4|2:5|4:4|1:5|5:4|1:6|4:4|1:5|1:6|1:4|3:5|1:6|4:5|1:4|1:5|4:4|1:5|8:4|1:3|2:4|1:3|1:4|1:3|66:1
1:5|4:4|4:5|7:4|4:3|3:4|4:3|2:4|4:3|3:4|4:3|1:4|1:5|6:4|1:5|5:4|1:5|1:4|4:3|2:5|4:3|1:4|1:5|4:4|1:6|1:5|1:4|3:5|2:6|4:5|1:6|4:5|1:4|1:6|5:4|1:5|4:3|1:5|8:4|1:3|65:1
6:4|4:3|4:4|2:3|2:4|1:5|6:4|2:5|5:4|1:5|9:4|4:3|2:4|4:3|1:4|1:5|1:4|2:3|2:4|2:5|5:4|1:6|3:4|2:5|1:6|5:5|1:6|4:5|1:4|1:6|1:5|1:4|2:5|1:4|1:5|3:4|2:3|1:5|5:4|1:5|4:4|2:5|2:4|1:3|64:1
10:5|5:4|3:5|2:4|2:3|1:4|1:5|2:4|4:3|3:4|4:3|1:4|1:5|5:4|2:5|3:4|1:5|1:4|3:5|4:4|2:5|5:4|1:6|2:4|2:3|1:4|1:7|1:6|2:4|1:5|2:4|1:6|4:5|6:6|1:5|1:6|3:5|2:4|2:5|4:4|2:5|4:4|1:5|1:4|1:3|1:4|1:3|63:1
5:3|1:4|1:5|1:4|3:3|2:4|3:5|4:4|10:5|6:4|1:6|1:5|4:4|1:3|2:5|5:3|1:4|1:5|5:3|1:5|1:6|3:4|2:5|2:6|3:5|2:6|1:8|3:5|1:6|2:5|1:8|1:5|1:6|3:5|1:6|3:5|3:4|1:6|1:5|1:8|3:3|1:5|4:3|1:4|2:5|4:4|1:6|3:4|1:3|62:1
5:5|7:4|1:5|1:4|4:3|1:4|1:5|1:4|5:3|1:4|1:5|1:4|3:3|2:4|2:5|5:4|3:5|4:4|2:5|1:6|4:5|1:4|1:5|1:6|6:4|1:6|1:4|2:3|1:4|1:8|1:9|1:6|1:3|4:4|1:5|1:6|1:5|10:6|1:5|1:6|1:5|1:6|11:5|4:4|2:5|2:3|1:4|1:3|61:1
2:6|6:4|3:5|5:4|4:5|4:4|3:5|5:4|3:5|1:4|4:3|1:4|1:5|1:4|5:3|2:5|1:3|4:4|1:5|1:6|3:4|3:5|1:8|4:5|2:6|1:8|10:6|1:5|1:6|1:5|2:6|4:5|1:4|1:6|1:4|2:8|1:4|1:3|1:4|1:6|1:3|4:4|1:5|1:6|4:4|2:5|3:4|1:3|60:1
3:4|2:3|1:4|2:5|1:4|5:3|1:4|1:5|1:4|1:3|5:4|2:5|5:4|1:5|1:6|2:5|2:4|1:5|1:4|3:5|6:4|1:6|1:5|6:4|1:6|1:5|5:4|2:6|3:3|1:4|1:9|1:A|1:8|2:4|4:5|1:8|6:6|1:8|4:7|2:6|1:8|4:6|2:5|1:6|6:5|1:6|1:5|4:4|2:6|1:4|1:3|1:4|1:3|8:1|3:2|6:1|3:2|39:1
3:4|1:5|1:6|2:5|5:4|3:5|6:4|2:5|1:4|5:3|2:5|1:4|1:2|4:3|1:4|1:5|1:4|1:3|5:4|1:6|1:5|2:4|4:5|8:6|1:8|5:5|1:6|1:8|1:6|3:5|1:6|2:5|1:8|5:5|1:4|2:6|1:5|2:4|1:5|1:3|1:5|1:6|1:4|1:C|1:B|1:5|1:4|1:5|1:6|5:4|1:5|1:8|2:6|3:5|2:6|3:5|1:3|7:1|3:2|6:1|3:2|39:1
1:4|2:6|1:5|3:4|3:5|2:6|1:5|1:4|9:5|4:4|1:5|1:6|1:5|6:4|1:5|1:6|5:4|1:3|1:4|1:6|1:4|6:3|1:6|1:4|5:3|1:4|1:8|1:5|3:4|1:8|2:A|1:8|1:6|1:5|5:6|1:8|1:6|4:7|1:6|1:8|2:7|5:6|1:8|1:5|2:6|2:5|1:4|1:8|1:5|5:4|2:6|5:4|1:6|1:4|2:3|1:4|1:3|6:1|3:2|6:1|3:2|39:1
1:6|2:4|4:3|1:4|1:5|1:6|1:4|5:3|1:4|2:5|1:4|2:3|4:4|2:6|1:5|4:4|2:5|1:6|1:5|6:4|1:5|1:6|1:5|5:4|1:5|1:6|1:5|6:4|2:6|4:4|1:8|2:A|1:8|3:4|2:5|1:4|1:6|1:8|6:5|1:8|1:6|3:5|3:6|1:8|2:6|1:A|1:8|1:6|1:5|1:6|1:8|6:6|1:8|6:6|1:8|4:5|5:6|6:5|3:4|3:3|1:2|2:1|1:2|36:1
6:5|2:6|7:5|2:6|1:5|5:4|1:3|1:5|1:6|1:4|6:3|1:5|1:6|1:4|6:3|1:5|1:6|7:4|1:8|1:6|6:5|1:6|1:8|1:5|6:6|1:8|7:6|2:8|6:6|1:7|1:8|1:6|1:5|2:6|1:5|1:4|1:8|1:6|1:4|1:B|1:C|1:A|2:3|1:8|1:4|5:3|1:5|1:6|5:5|1:6|1:8|1:5|2:4|1:5|2:7|1:6|11:7|2:6|1:5|1:3|1:2|37:1
3:5|1:6|1:8|3:6|1:5|5:6|1:8|1:6|7:5|2:6|1:5|6:4|2:6|6:4|1:3|2:6|1:4|6:3|2:6|7:3|1:8|1:5|2:3|2:4|1:A|1:C|1:A|1:8|3:5|1:8|1:6|1:8|1:6|1:A|1:7|1:6|5:7|2:8|2:7|1:6|1:7|2:6|2:8|4:6|2:5|2:6|4:5|2:4|1:8|1:6|5:5|1:6|1:8|1:4|1:3|1:4|2:5|2:4|4:5|2:6|1:5|7:6|1:3|37:1
1:3|1:5|2:6|7:3|1:5|1:6|1:5|4:4|3:5|2:8|8:5|1:8|4:5|1:4|1:5|2:4|2:6|7:5|1:6|1:8|6:5|1:4|1:6|1:8|4:5|1:8|1:A|1:B|1:A|1:6|3:4|1:6|1:5|1:4|1:5|1:9|5:5|1:6|1:5|2:8|1:5|4:6|1:5|1:6|1:8|1:5|1:8|1:C|1:A|1:8|2:5|1:8|7:5|1:8|3:6|3:5|1:6|1:8|1:6|3:5|9:4|2:3|2:4|1:3|2:4|2:3|1:2|29:1|1:2|2:1|1:2|2:1
2:6|7:4|1:5|2:6|1:4|6:3|2:6|1:5|7:3|2:6|1:4|1:3|5:4|1:5|1:8|1:6|7:5|2:8|3:5|3:6|1:5|1:6|1:8|3:6|1:7|1:6|3:7|1:A|4:6|4:7|1:A|7:6|1:9|1:8|3:6|1:5|1:6|2:5|1:8|1:5|1:6|1:C|1:D|1:C|1:6|1:3|1:6|1:5|6:3|1:6|1:8|2:4|4:5|2:6|4:5|1:4|2:3|2:4|2:3|2:4|2:3|7:4|1:2|26:1|2:2|1:1|1:2|1:4|2:5|1:6
3:6|4:5|1:6|1:8|1:6|7:5|1:6|1:8|1:6|1:5|6:4|1:5|1:8|1:6|3:4|4:3|1:5|1:8|1:5|7:3|1:6|1:8|4:3|4:4|1:8|5:5|1:A|2:C|1:A|1:8|2:6|1:7|1:8|1:7|1:8|1:7|2:8|7:7|2:8|4:7|3:6|1:8|8:6|1:8|7:5|1:8|1:6|6:5|1:8|1:6|2:3|1:4|1:5|1:4|2:3|1:4|1:5|7:4|1:5|6:4|22:1|1:2|1:3|2:4|1:5|2:6|4:8
1:6|2:8|4:6|1:8|8:6|2:8|1:6|7:5|1:6|1:8|1:6|7:5|1:6|1:8|1:6|2:5|2:4|1:5|2:4|1:6|1:8|1:5|6:4|1:3|2:8|4:3|1:8|1:C|1:D|1:C|1:A|1:4|1:3|1:4|1:5|1:8|1:5|1:6|1:5|2:8|4:6|2:8|1:6|2:8|1:6|1:8|2:6|1:7|2:6|2:8|1:6|1:8|1:A|2:8|2:6|2:8|7:6|1:8|5:6|2:5|1:8|1:6|4:5|2:4|1:3|3:4|1:3|4:4|1:3|2:4|2:3|2:4|2:3|11:1|1:2|3:1|1:2|1:3|1:4|2:5|2:6|9:8
1:8|11:6|2:5|1:6|1:8|1:6|7:5|1:6|2:8|9:6|1:8|1:6|7:5|1:6|1:A|8:6|1:8|1:A|4:6|1:5|1:6|2:8|1:9|1:8|1:5|3:6|1:7|3:6|1:A|2:6|1:5|1:6|2:5|2:6|2:8|1:6|3:5|1:8|1:5|1:4|1:5|1:8|1:4|1:8|2:E|1:D|1:A|1:3|1:5|1:8|4:4|3:5|1:6|7:8|1:6|2:8|2:6|1:5|1:6|2:4|1:3|1:4|1:5|8:4|1:5|2:4|2:5|2:4|8:1|2:3|1:4|2:5|5:6|12:8
2:8|15:6|2:5|2:4|2:3|1:5|1:8|1:5|8:3|2:8|8:5|1:6|1:A|9:6|1:A|1:8|8:6|1:A|2:6|7:7|1:A|8:7|2:9|1:7|1:8|4:7|2:6|1:A|1:5|1:6|4:C|1:5|1:4|1:8|1:6|3:4|4:3|1:8|1:6|6:3|1:4|1:8|1:5|2:3|1:4|1:5|4:4|1:5|2:4|1:3|2:4|2:3|3:4|1:3|4:4|1:3|2:4|2:5|9:6|15:8
2:E|1:D|1:C|1:A|3:8|15:6|1:8|1:5|3:4|4:3|1:4|2:8|8:3|1:5|1:8|1:5|8:3|2:8|3:4|1:5|1:6|3:D|1:A|1:8|3:6|1:8|1:9|1:8|2:7|1:9|1:A|2:7|1:8|5:7|1:9|1:A|8:7|1:A|1:8|5:7|3:6|1:8|1:6|1:7|6:6|1:A|8:6|1:8|1:5|2:4|1:5|1:6|4:4|1:5|7:4|1:5|1:6|1:5|10:6|1:7|4:8|2:7|4:8|2:A|1:C|2:E|1:A|6:8
6:F|2:E|1:D|1:C|1:A|2:8|8:6|2:8|9:6|2:8|3:5|5:4|1:5|1:A|1:6|1:4|1:3|1:4|5:3|1:6|1:8|1:4|4:3|1:A|2:E|1:D|1:A|1:6|3:4|1:6|1:8|1:5|2:6|2:8|3:6|1:8|1:6|1:8|2:6|1:9|7:8|1:6|5:8|2:A|3:8|1:6|1:A|1:7|2:8|1:7|1:8|2:7|1:6|2:8|6:6|1:5|1:6|1:8|5:6|3:4|4:5|5:6|1:8|2:6|4:8|2:6|2:7|6:8|1:A|1:C|1:D|3:E|5:F|1:E|1:A|5:8
1:E|11:F|1:E|1:D|1:C|1:A|3:8|1:6|1:8|10:6|1:8|10:6|2:8|7:6|1:5|1:6|1:A|1:6|4:5|1:6|1:A|3:C|1:A|4:5|1:A|1:8|3:6|1:A|4:8|1:9|1:8|1:A|1:8|1:6|1:9|1:8|2:5|2:6|1:5|1:8|2:4|1:6|1:8|1:4|1:6|4:E|1:C|1:4|1:6|1:8|2:5|4:6|2:5|11:8|7:6|1:8|1:6|18:8|1:A|1:C|1:D|3:E|10:F|1:E|1:F|1:D|2:A|3:8
1:C|3:D|3:E|11:F|1:E|4:8|6:6|2:8|21:6|2:8|9:6|2:8|9:7|1:C|8:7|1:9|2:A|2:7|3:6|1:A|1:6|1:5|1:6|1:A|1:5|1:4|1:D|4:E|1:8|1:4|1:A|1:5|2:3|3:4|2:5|1:6|1:8|7:6|2:8|2:6|6:8|1:6|10:8|1:A|2:C|2:D|2:E|11:F|6:E|1:D|1:C|1:E|1:D|1:C|2:A|1:8
2:8|1:9|2:B|2:C|3:D|4:E|3:F|1:D|1:8|8:6|2:8|1:C|1:A|3:8|17:6|2:8|17:6|5:8|4:7|3:8|3:7|1:8|7:7|4:8|1:6|6:8|1:6|1:8|4:6|1:8|1:6|1:8|1:6|1:8|1:6|11:8|1:6|7:8|2:A|1:C|2:D|4:E|11:F|5:E|4:D|2:C|1:B|1:A|1:8|2:A|1:B|2:D|2:A
3:4|2:5|1:6|2:8|1:9|2:B|2:C|3:D|1:A|10:6|1:8|1:E|4:F|4:E|2:D|2:C|2:A|4:8|2:6|3:8|20:6|2:8|17:6|1:8|2:6|1:8|3:6|1:8|2:6|1:8|1:6|3:8|1:6|20:8|2:A|2:D|4:E|14:F|4:E|4:D|2:C|1:B|1:A|2:8|1:6|2:5|4:4|1:6|1:A|1:9|1:B|1:D|1:C
9:4|2:5|1:6|1:8|1:9|1:A|11:6|1:8|1:C|17:F|4:E|2:D|2:C|2:A|10:8|5:6|5:8|2:6|2:8|2:6|1:8|1:6|1:8|4:6|3:8|1:6|4:8|4:6|15:8|1:A|3:C|2:D|4:E|17:F|5:E|3:D|2:C|1:B|1:A|1:9|1:8|2:6|1:5|12:4|1:5|1:8|2:9|1:C
1:5|12:4|1:5|11:6|1:8|1:A|2:E|1:D|7:E|24:F|6:E|3:D|4:C|11:A|19:8|1:C|3:D|4:E|25:F|3:E|5:D|1:C|1:B|1:A|2:8|1:6|1:5|14:4|2:5|1:6|1:8|1:A|4:C|1:A
5:A|1:8|1:6|1:5|4:4|3:6|4:8|5:6|1:A|1:C|1:E|1:D|1:A|3:C|1:B|4:C|5:D|6:E|46:F|1:E|1:6|3:8|1:6|4:8|1:C|17:F|8:E|8:D|1:9|1:C|1:B|1:A|2:8|1:5|15:4|1:5|1:6|1:8|2:A|1:C|3:A|1:8|1:6|1:5|2:4|2:5
2:4|2:5|1:6|1:8|1:A|2:C|1:A|12:6|1:8|2:A|1:D|1:C|2:8|1:4|3:5|2:6|2:8|3:9|4:B|4:C|5:D|5:E|36:F|1:E|10:8|4:F|6:E|9:D|3:C|3:B|4:A|2:9|4:8|1:5|12:4|1:5|1:6|2:8|2:A|1:C|2:A|1:8|2:6|1:5|9:4|1:5
8:4|1:5|12:6|1:8|1:A|1:C|1:D|1:C|1:8|1:6|9:4|1:3|3:4|2:5|1:7|1:9|1:7|2:8|2:9|4:B|3:C|3:D|1:C|24:D|10:E|10:8|1:D|1:C|4:D|4:C|1:B|2:A|1:9|2:8|1:9|5:B|1:5|11:4|1:8|1:6|1:5|4:4|2:5|1:6|2:8|1:A|2:C|2:A|1:8|1:6|1:5|17:4
8:4|12:6|1:8|1:A|1:C|1:E|2:A|1:8|2:6|2:5|3:4|2:3|1:4|2:3|2:4|1:3|1:4|1:9|1:7|4:4|2:5|2:9|1:7|2:8|2:9|2:B|1:9|1:C|28:B|3:C|1:B|1:D|10:8|2:A|2:9|1:B|1:9|2:6|9:5|5:B|1:7|1:3|10:4|1:5|1:8|2:6|1:8|1:A|2:C|2:A|2:8|1:6|1:5|21:4|2:5
6:4|1:5|1:6|1:8|10:6|1:8|1:A|1:C|1:E|1:A|4:8|2:A|2:C|4:A|2:8|1:6|2:5|2:4|2:7|5:4|1:5|1:9|1:7|2:5|1:7|1:6|3:7|1:8|1:9|2:7|1:6|1:7|14:9|1:B|6:9|1:B|6:9|1:C|11:8|1:A|1:8|1:7|1:9|1:B|1:6|10:5|1:7|1:B|3:9|1:7|1:5|1:6|3:8|2:A|6:C|1:A|2:8|1:6|1:5|28:4|2:5
5:4|1:6|8:8|3:6|2:8|1:A|1:C|1:D|1:A|1:8|1:6|9:4|1:5|2:6|2:8|1:A|3:C|4:A|4:8|1:9|1:7|2:6|1:7|1:6|1:9|2:7|1:8|1:7|3:6|1:7|25:9|3:7|1:C|11:8|1:A|1:8|1:7|2:9|2:6|1:5|3:6|4:8|2:A|3:C|3:D|1:C|1:A|2:8|2:6|1:5|6:4|1:8|1:6|1:5|23:4|2:5|1:6|2:8|1:A|2:C
2:8|1:6|1:5|1:6|2:8|2:7|1:6|8:8|1:A|1:C|1:D|1:A|1:8|1:6|15:4|1:5|2:7|3:5|2:6|2:8|6:C|4:A|1:8|1:A|4:8|1:A|1:8|2:A|1:9|1:A|20:9|3:7|1:C|1:9|11:8|2:A|8:C|2:A|4:8|1:6|1:8|4:B|1:9|1:5|12:4|1:8|1:6|1:5|16:4|2:5|1:6|2:8|1:A|3:C|2:A|1:8|1:6|1:5
2:A|8:8|1:7|5:8|2:A|1:C|1:E|1:A|1:8|1:6|12:4|1:3|2:4|1:5|1:9|1:7|1:5|3:4|3:5|1:7|1:9|1:7|3:6|3:7|1:9|2:8|4:A|16:C|1:D|1:C|10:D|1:C|3:A|11:8|1:A|2:8|1:9|1:B|1:7|1:6|1:5|1:6|8:5|1:6|5:B|1:9|13:4|1:8|1:6|1:5|9:4|1:5|2:6|1:8|2:A|2:C|2:A|2:8|1:6|7:5
1:5|1:6|7:8|2:7|2:6|2:8|2:A|1:D|1:E|1:A|1:8|1:5|15:4|1:6|1:9|1:7|1:5|1:4|6:5|1:9|1:7|2:6|1:5|1:7|1:6|1:7|2:9|1:6|1:A|4:6|15:9|10:B|3:9|2:7|1:A|1:B|11:8|1:A|1:8|1:7|3:9|1:6|2:5|1:6|8:5|1:9|5:B|1:6|13:4|2:8|1:5|2:4|1:5|1:6|2:8|1:A|3:C|2:A|1:8|1:6|2:5|2:4|10:5
14:8|2:A|2:D|1:A|2:C|2:A|2:8|1:6|2:5|9:4|1:7|1:9|1:7|7:5|1:7|1:9|4:6|2:7|2:9|1:7|1:8|1:9|3:6|1:7|12:9|13:B|2:9|1:B|3:7|1:B|12:8|1:A|1:8|1:7|1:9|1:B|4:6|8:5|1:7|5:B|1:9|1:5|8:4|2:5|1:6|2:8|1:A|2:8|3:C|1:A|2:8|2:5|9:4|10:5
13:8|1:A|1:C|2:D|2:A|3:6|2:8|2:A|3:C|3:A|4:8|1:6|1:8|1:7|8:5|1:9|1:7|3:6|2:7|3:9|1:7|1:A|4:6|13:9|18:B|1:7|1:B|12:8|1:A|1:8|1:7|1:9|1:B|1:9|4:6|1:5|1:6|6:5|6:9|4:8|4:A|2:C|3:A|4:8|1:6|1:5|14:4|11:5
2:8|1:7|9:8|1:A|1:C|1:E|1:D|1:9|1:8|1:5|10:4|2:5|2:6|2:8|7:C|2:A|3:8|1:9|1:8|3:6|1:7|3:9|1:7|1:8|2:7|2:6|1:7|11:9|16:B|1:9|1:B|2:9|1:7|1:B|1:9|12:8|1:A|2:7|2:9|1:7|2:6|5:8|3:A|4:C|4:D|1:C|1:A|1:8|2:6|2:5|8:4|2:8|1:6|11:4|14:5
3:8|1:7|4:8|1:7|1:8|1:9|1:A|1:C|1:D|1:C|1:9|1:8|1:5|16:4|1:5|2:9|1:6|3:5|2:6|2:8|6:C|2:D|3:C|1:8|2:A|1:8|1:A|1:8|5:A|1:9|1:A|18:9|2:B|4:9|2:7|1:C|1:A|12:8|1:C|1:A|2:C|2:D|5:C|1:A|4:8|3:6|1:7|1:9|4:B|1:9|14:4|2:8|1:6|10:4|13:5|1:6
1:7|8:8|2:A|1:C|1:E|1:C|1:9|1:8|1:5|17:4|1:7|1:9|1:7|7:5|1:6|1:B|1:9|4:7|5:9|1:8|1:C|2:A|8:C|25:D|1:E|2:A|1:B|12:8|2:A|1:9|1:C|1:9|1:B|2:7|10:6|1:5|1:7|1:B|1:9|3:B|1:9|15:4|2:8|1:6|7:4|10:5|1:6|2:8|1:A|1:C|1:D
1:7|7:8|1:A|2:C|1:E|1:C|1:9|1:8|1:5|17:4|1:7|1:9|1:7|8:5|3:9|1:7|1:6|1:7|5:9|1:7|1:8|3:7|15:9|15:B|1:9|3:B|1:9|1:A|1:B|13:8|1:A|1:8|2:9|1:B|1:9|12:6|1:7|6:B|1:8|15:4|2:8|1:6|2:4|1:5|1:4|4:5|2:6|2:8|1:A|3:C|1:D|2:A|2:8|1:6
2:7|2:8|1:7|2:8|2:A|1:D|1:E|1:C|1:9|1:8|1:5|17:4|1:5|2:9|1:6|7:5|1:7|2:9|1:7|1:6|2:7|5:9|1:8|4:7|15:9|15:B|2:9|2:B|1:A|1:9|1:C|1:9|12:8|1:C|1:8|1:7|1:9|2:B|1:7|12:6|1:7|6:B|1:7|14:4|1:5|2:8|3:6|3:8|5:C|1:A|2:8|1:6|7:5
5:7|1:8|2:A|1:D|1:E|1:C|1:A|2:D|1:C|2:A|2:8|3:6|3:5|7:4|1:6|2:9|8:5|2:9|2:7|1:6|1:7|5:9|1:7|1:8|4:7|13:9|17:B|2:9|3:B|1:7|1:C|1:9|12:8|2:A|1:8|2:9|1:B|2:7|12:6|7:B|1:5|5:4|3:5|3:6|3:8|1:A|1:C|1:A|1:8|1:D|2:C|1:A|2:8|1:6|13:5
1:8|2:7|2:8|2:A|1:D|1:E|1:C|1:9|1:A|2:6|3:8|2:A|2:C|3:D|1:C|3:A|1:8|4:6|2:7|7:5|1:6|2:9|4:7|5:9|1:7|1:A|4:7|10:9|20:B|2:9|3:B|1:7|1:C|1:9|1:8|1:A|11:8|1:C|1:8|2:9|1:B|1:9|5:7|8:6|1:7|1:B|4:9|1:7|1:8|1:6|1:8|3:A|1:C|3:D|3:C|2:A|2:8|1:A|1:8|1:6|19:5
1:7|2:8|3:A|2:D|1:B|1:9|1:8|9:5|1:4|3:5|1:6|2:8|2:A|1:C|1:D|1:E|2:D|2:C|2:A|4:8|3:7|1:6|3:7|4:9|2:7|1:9|3:7|8:9|28:B|1:7|2:B|7:8|1:7|1:8|1:7|3:8|1:C|1:A|1:7|2:9|1:B|7:7|4:8|1:A|3:C|2:D|4:E|1:D|2:A|2:8|1:6|11:5|2:8|1:6|18:5
2:7|2:A|1:B|2:E|1:A|1:9|1:8|5:5|4:4|3:5|1:4|1:5|4:4|1:5|1:6|2:9|1:7|2:6|3:8|2:A|1:C|1:D|1:E|2:D|3:C|5:A|2:8|5:7|10:9|2:B|3:9|15:B|1:9|4:B|1:9|1:A|1:B|1:7|6:8|1:7|1:8|1:7|4:8|5:A|1:C|2:D|1:C|4:D|3:C|2:A|1:8|1:7|1:9|6:B|1:9|1:5|1:4|14:5|2:8|1:6|17:5
1:8|2:A|1:C|1:E|1:D|1:B|1:A|1:8|11:5|1:4|5:5|1:4|1:5|1:6|2:9|1:7|6:5|2:6|1:7|2:9|4:7|2:B|1:C|2:D|1:C|1:8|33:D|8:C|2:A|1:C|1:9|8:8|1:7|4:8|1:C|1:A|3:C|1:D|1:B|1:9|11:7|2:6|1:9|6:B|1:8|8:5|1:4|7:5|2:8|1:6|16:5
1:C|1:A|1:C|1:E|1:D|1:B|1:A|1:8|19:5|1:6|2:9|1:7|1:5|1:6|3:5|3:6|1:7|2:9|4:7|6:9|1:7|1:8|1:9|3:7|1:9|5:B|2:9|6:B|1:C|2:B|21:C|1:9|1:C|1:9|6:8|3:7|4:8|2:A|1:7|1:9|3:B|13:7|1:6|1:7|7:B|1:7|16:5|3:8|15:5
2:C|1:E|1:D|1:B|1:A|1:8|19:5|1:6|2:9|1:7|1:5|8:6|3:9|2:7|8:9|1:8|1:A|2:7|5:9|1:B|4:9|30:B|1:9|1:C|1:9|12:8|1:7|1:8|1:C|1:8|1:9|3:B|1:9|15:7|7:B|1:7|16:5|3:8|12:5|2:6
1:D|1:E|1:D|1:B|1:A|1:8|19:5|1:6|2:9|1:7|1:6|1:5|7:6|1:7|4:9|2:7|6:9|1:7|1:8|1:B|5:9|1:B|4:9|6:B|3:9|23:B|1:9|1:C|1:B|8:8|1:7|3:8|1:7|1:8|1:C|1:A|1:9|1:B|1:9|2:B|15:7|1:9|6:B|1:8|17:5|3:8|3:5|3:6|3:8|1:A|1:C|2:D
1:E|1:D|2:C|1:8|4:6|16:5|1:7|2:9|9:6|1:7|1:B|2:9|4:7|6:9|1:8|1:A|1:9|2:7|6:9|4:B|3:9|1:B|1:9|25:B|1:7|1:C|1:B|14:8|2:A|1:8|4:B|14:7|1:6|1:7|6:B|1:9|15:5|3:6|2:8|1:A|1:8|1:A|2:C|1:D|1:E|1:D|1:C|2:A|1:8|1:6
1:D|1:B|2:D|1:E|3:D|1:C|2:A|4:8|4:6|5:5|1:7|2:9|1:7|9:6|1:9|1:B|1:9|4:7|6:9|1:7|1:8|1:C|3:7|2:9|1:B|2:9|2:B|2:9|1:B|2:9|28:B|1:9|2:C|1:9|13:8|1:A|1:C|1:A|1:9|2:B|1:C|1:9|15:7|6:B|1:9|5:5|4:6|4:8|1:A|2:C|4:D|1:C|1:8|1:C|1:A|2:8|7:6
1:A|1:C|1:8|1:5|2:6|3:8|2:A|1:C|7:D|1:C|3:A|2:8|3:7|8:6|1:7|1:B|2:9|4:7|6:9|2:8|1:B|3:7|2:9|1:B|2:9|2:B|2:9|1:B|3:9|27:B|1:9|1:A|1:C|1:9|7:A|2:8|1:A|3:8|1:A|1:C|1:A|1:9|2:B|1:C|1:B|16:7|1:9|5:8|3:A|1:C|6:D|2:C|2:A|3:8|3:6|1:8|1:A|1:8|3:6|1:5|2:6|1:5|1:6|2:5
1:C|1:6|14:5|2:6|2:8|2:A|8:D|2:C|2:A|4:8|6:7|5:9|2:8|1:A|1:9|3:7|5:9|2:B|2:9|1:B|3:9|28:B|1:A|1:D|1:A|1:7|14:8|1:C|1:A|1:9|3:B|7:7|2:8|2:A|3:C|5:D|1:E|4:D|1:C|1:A|2:6|15:5|1:8|1:A|1:8|4:6|2:5|3:6
1:6|21:5|3:9|1:6|3:7|1:8|3:A|2:C|1:D|2:E|3:D|3:C|2:A|1:8|1:9|3:A|1:8|4:7|12:9|29:B|1:9|1:D|1:B|15:8|1:C|2:A|4:C|4:D|2:E|2:D|2:C|3:A|1:9|4:7|6:B|1:9|18:5|1:8|1:A|1:8|4:6|1:5|3:6
21:5|1:6|2:9|1:7|6:6|2:7|1:6|1:7|2:B|4:9|1:A|2:C|2:D|2:E|1:C|1:A|26:D|21:C|1:B|1:D|1:C|15:8|1:A|1:C|1:A|3:D|2:C|1:A|3:9|13:7|1:9|1:B|1:9|4:B|1:8|18:5|1:8|1:A|1:8|7:6
21:5|1:7|2:9|1:7|6:6|1:7|2:6|1:7|1:B|1:9|5:7|4:9|2:B|2:8|1:D|4:9|2:B|6:C|7:D|2:C|22:D|3:E|1:A|2:C|2:9|1:8|2:A|11:8|1:D|1:A|2:9|3:B|2:9|16:7|1:B|1:9|5:B|1:7|18:5|1:8|1:A|1:8|6:6
20:5|1:6|3:9|7:6|1:7|1:6|1:7|3:9|4:7|7:9|1:8|2:A|1:9|1:7|4:9|2:B|2:9|32:B|3:C|1:D|1:9|2:C|1:A|2:8|1:A|2:8|1:A|9:8|1:C|1:A|2:9|1:B|1:9|2:B|17:7|1:9|1:B|1:9|5:B|1:6|18:5|1:8|1:A|1:8|5:6
20:5|1:7|1:B|1:9|1:7|6:6|1:7|1:6|2:7|1:B|2:9|4:7|6:9|1:7|1:8|1:C|6:9|2:B|2:9|36:B|1:C|2:A|1:D|1:A|15:8|1:A|1:C|1:A|3:9|2:B|1:9|17:7|1:9|7:B|1:6|18:5|1:8|1:A|1:8|4:6
19:5|1:6|3:9|5:6|5:7|1:9|1:B|1:9|5:7|6:9|2:8|1:C|6:9|1:B|1:9|35:B|4:C|1:A|1:B|1:D|1:B|1:8|1:9|1:8|3:A|1:8|1:A|2:8|2:A|4:8|1:D|1:A|1:7|1:9|1:B|1:9|2:B|2:9|15:7|2:9|6:B|1:8|18:5|1:6|1:8|1:A|1:8|1:7|2:6
19:5|1:7|2:9|1:7|4:6|6:7|1:B|2:9|4:7|6:9|1:7|1:8|1:A|1:B|6:9|37:B|5:C|1:B|1:D|1:B|1:8|1:9|5:A|1:8|4:A|2:8|5:A|3:9|2:B|2:9|15:7|2:9|7:B|1:6|18:5|1:6|1:8|1:A|1:8|2:7
19:5|3:9|4:6|6:7|1:9|1:B|2:9|3:7|6:9|1:B|2:8|1:B|6:9|39:B|1:C|1:B|2:C|1:9|1:D|1:C|1:A|3:8|3:A|2:8|5:A|2:8|1:A|1:D|1:A|2:9|4:B|1:9|16:7|2:9|6:B|1:9|11:5|1:6|4:5|3:6|1:7|3:8|1:9
2:8|3:6|13:5|1:6|2:B|1:9|1:6|1:7|1:6|7:7|3:9|3:7|2:9|2:B|4:9|1:8|1:A|1:B|5:9|3:B|1:9|30:B|2:C|4:B|2:C|1:B|1:C|1:B|2:C|1:A|2:8|10:A|2:9|2:A|1:C|2:A|5:B|2:9|1:7|2:9|12:7|1:9|1:B|1:9|6:B|1:6|4:5|4:6|6:8|3:A|2:C|3:D|1:8
2:D|1:C|5:A|5:8|5:6|1:7|2:9|11:7|1:B|11:9|1:B|2:8|1:B|5:9|3:B|2:9|36:B|2:C|1:B|1:C|1:9|1:B|1:C|17:A|2:C|1:A|1:9|4:B|6:9|12:7|1:B|1:9|1:B|5:9|4:8|4:A|1:C|2:D|6:E|1:D|2:C|3:A|1:C
2:A|2:C|2:D|6:E|1:D|3:C|3:A|5:8|7:7|1:9|1:B|12:9|2:8|1:B|3:9|2:B|1:9|2:B|1:9|37:B|4:C|1:9|1:B|1:D|1:B|13:A|3:8|1:A|1:D|1:A|2:9|4:B|3:9|1:7|1:9|8:7|4:8|4:A|2:C|2:D|5:E|2:D|1:C|2:A|2:8|1:7|1:8|3:7|2:6|1:7|3:6|1:8
8:6|2:7|3:8|2:A|1:C|7:E|3:D|2:C|2:A|5:8|1:7|1:8|6:9|1:B|2:8|2:B|1:9|1:B|2:9|33:B|1:C|1:B|3:C|4:B|3:C|1:D|1:A|1:B|1:D|1:B|1:8|7:A|1:8|4:A|2:9|1:8|1:A|1:C|2:A|2:9|3:B|4:9|4:A|3:C|2:D|6:E|6:D|4:C|1:9|19:6
15:6|1:9|2:B|1:9|2:7|2:9|2:A|2:C|2:D|6:E|3:D|3:C|3:A|6:8|1:7|3:8|8:9|1:A|1:9|1:B|1:A|31:B|1:C|1:A|1:B|1:D|1:B|15:A|1:9|2:A|1:D|2:A|3:C|3:D|6:E|2:D|2:C|2:B|7:9|9:B|19:6
14:6|1:7|2:B|1:9|10:7|1:9|3:B|1:9|3:B|3:D|4:E|1:A|1:8|1:D|10:E|14:D|17:C|1:D|4:C|2:D|3:C|1:D|1:C|1:B|1:D|1:C|11:A|1:9|2:A|2:9|2:A|1:D|2:A|2:E|4:D|2:B|18:9|8:B|1:7|18:6
13:6|1:7|3:B|11:7|3:B|5:9|7:B|2:8|1:D|5:B|7:C|20:D|21:E|1:A|1:C|1:D|19:A|1:C|1:A|6:B|18:9|1:7|2:9|8:B|18:6
12:6|1:7|3:B|11:7|1:9|2:B|5:9|7:B|1:9|2:A|1:B|5:9|38:B|2:C|3:B|3:C|2:D|1:A|1:C|1:D|1:B|1:8|17:A|1:E|1:A|1:9|6:B|19:9|1:B|1:9|7:B|1:8|17:6
12:6|1:9|2:B|1:9|7:7|1:9|2:7|1:9|2:B|6:9|7:B|2:8|1:C|1:B|6:9|44:B|2:C|1:D|1:A|1:B|1:D|1:C|1:8|7:A|1:9|2:A|1:9|6:A|1:C|2:A|6:B|19:9|1:B|1:9|8:B|1:7|16:6
11:6|1:9|2:B|1:9|8:7|1:9|1:7|1:9|3:B|5:9|7:B|1:9|2:8|1:B|5:9|1:B|1:9|45:B|1:C|1:D|1:A|1:B|1:E|1:C|1:9|18:A|1:D|1:A|1:9|5:B|20:9|8:B|1:C|1:B|1:7|13:6|2:7
2:6|2:7|6:6|1:7|3:B|8:7|4:9|2:B|6:9|7:B|2:8|1:C|1:B|5:9|47:B|1:C|1:D|2:B|1:E|1:C|18:A|1:9|1:E|2:A|6:B|20:9|7:B|2:C|1:9|1:7|4:6|1:7|7:6|2:7
1:6|3:7|4:6|2:7|3:B|1:9|1:7|1:9|1:7|8:9|3:B|5:9|8:B|2:8|1:C|1:B|5:9|44:B|5:C|2:B|1:D|1:C|19:A|2:C|1:A|1:9|5:B|20:9|7:B|3:C|3:7|1:6|5:7|2:6|4:7
6:7|2:6|1:7|3:B|3:9|1:7|8:9|3:B|6:9|7:B|2:8|1:A|1:B|5:9|45:B|6:C|1:B|1:C|1:D|1:B|19:A|1:E|2:A|4:B|1:C|1:B|20:9|8:B|1:C|1:B|4:7|1:6|9:7
8:7|1:9|3:B|2:9|1:7|9:9|3:B|5:9|7:B|1:C|2:8|1:C|1:B|5:9|45:B|5:C|1:D|1:A|1:C|1:D|1:C|19:A|1:D|2:A|5:B|1:C|1:B|20:9|1:B|1:C|2:B|1:C|1:B|3:C|1:B|13:7
8:7|3:B|12:9|3:B|6:9|6:B|1:C|1:A|1:8|1:A|1:C|5:9|42:B|1:C|4:B|4:C|1:D|1:A|1:B|1:D|1:C|19:A|1:C|1:D|1:A|1:9|4:B|1:C|1:B|21:9|1:B|1:C|2:B|5:C|1:B|12:7
7:7|3:B|13:9|3:B|5:9|7:B|1:C|2:8|1:D|1:B|5:9|41:B|2:C|3:B|5:C|1:D|1:A|1:B|1:E|1:C|20:A|1:E|2:A|4:B|2:C|1:B|21:9|1:B|2:C|1:B|5:C|1:A|1:8|10:7
6:7|1:9|1:B|1:C|1:B|12:9|3:B|6:9|7:B|3:A|1:D|5:9|40:B|4:C|3:B|4:C|2:D|1:A|1:B|1:E|2:C|10:A|9:C|1:D|2:C|1:9|4:B|2:C|21:9|10:B|9:A|2:C
5:8|4:A|1:8|4:7|8:9|1:C|2:B|5:9|6:B|2:C|2:8|1:D|1:B|5:9|40:B|4:C|3:B|5:C|1:D|1:B|1:C|2:D|1:C|1:A|7:C|1:A|1:C|10:A|1:E|2:A|2:B|1:C|1:B|2:C|1:B|17:9|7:A|3:B|7:C|1:D|2:E|2:F|2:E
2:E|3:D|5:C|3:A|8:8|2:A|7:9|6:B|1:C|1:B|1:A|1:9|1:D|5:9|41:B|4:C|3:B|5:C|1:D|1:C|1:B|1:C|1:D|1:C|20:A|1:E|1:A|1:C|2:B|1:C|2:B|1:C|1:B|5:9|9:A|5:C|1:D|5:C|1:A|8:C|2:B|1:A|3:9|1:7
1:A|1:B|1:C|13:E|4:D|1:C|13:A|2:9|1:A|1:9|1:C|1:A|1:B|5:9|21:B|1:C|2:B|10:C|1:B|18:C|2:D|1:B|1:C|1:E|1:C|20:A|1:C|1:D|1:C|1:A|1:B|2:A|1:B|5:A|4:C|3:D|9:E|1:D|4:C|2:A|4:C|6:A|5:7
2:9|1:C|2:D|1:B|1:9|5:B|3:C|2:D|3:E|4:F|5:E|3:D|2:C|4:A|2:C|42:A|1:B|4:A|12:B|2:C|1:B|1:C|1:E|1:D|6:A|2:9|13:A|1:E|1:A|2:C|2:D|12:E|3:D|2:C|8:B|1:C|1:B|2:8|4:C|2:8|5:A|4:7
1:7|1:9|2:D|1:C|9:9|1:B|2:9|1:B|1:C|3:D|3:C|3:D|3:E|5:F|1:A|2:C|16:E|10:D|38:C|2:E|1:C|5:A|3:9|12:A|1:D|3:C|1:F|4:E|1:D|3:C|8:B|6:9|5:B|1:C|2:6|1:B|2:C|1:B|2:8|1:C|4:A|1:8|3:7
1:9|2:D|1:C|13:9|1:B|2:D|1:C|7:B|7:D|1:E|1:8|1:A|1:E|5:D|26:E|31:F|2:C|1:E|1:D|1:C|9:A|1:9|10:A|1:C|1:E|2:A|6:D|9:B|8:9|5:B|1:A|2:6|1:A|2:C|1:A|1:8|1:6|1:A|1:C|4:A|3:7
1:B|2:D|1:B|13:9|1:C|1:D|1:C|7:B|1:C|2:D|3:C|2:D|2:A|1:8|1:D|5:B|3:C|48:D|6:E|2:C|2:D|1:C|21:A|1:E|3:C|2:D|1:C|2:D|9:B|8:9|5:B|1:8|2:6|1:8|1:B|1:C|1:8|1:6|1:8|1:A|2:C|3:A|3:7
2:D|1:B|13:9|1:B|2:D|1:C|7:B|1:C|1:D|2:C|1:D|1:C|2:D|1:8|1:A|1:D|6:B|3:C|4:D|6:C|44:D|3:C|1:E|1:D|21:A|1:C|1:D|1:C|1:A|2:D|1:C|2:D|1:C|10:B|5:9|6:B|4:6|2:B|1:8|2:6|1:8|3:C|2:A|3:7
1:D|1:C|13:9|1:B|1:C|1:D|1:C|7:B|4:C|1:D|2:C|1:D|1:C|1:A|1:8|1:D|5:B|14:C|10:D|1:C|34:D|2:C|1:E|1:D|22:A|1:E|1:A|2:C|5:D|9:B|1:9|3:B|2:9|5:B|1:A|2:6|1:8|1:6|2:A|1:6|2:8|1:6|1:B|2:C|1:B|1:A|3:7
1:D|1:B|9:9|1:B|3:9|1:B|2:D|1:C|7:B|3:C|2:D|1:C|2:D|1:8|1:A|2:C|5:B|3:C|1:D|9:C|6:D|6:C|34:D|1:B|1:C|1:E|1:D|1:C|21:A|1:D|2:C|1:B|2:D|1:C|2:D|1:C|12:B|2:9|5:B|2:8|2:B|1:A|2:8|1:A|1:B|1:C|1:8|1:A|3:C|1:B|3:7
1:B|6:9|2:B|1:9|2:B|1:9|2:B|2:D|1:C|7:B|2:C|3:D|1:C|2:D|1:C|1:A|1:8|1:D|5:B|8:C|1:D|1:C|3:D|1:C|3:D|1:C|2:D|6:C|33:D|1:E|1:A|1:C|1:E|1:D|1:C|11:A|1:C|9:A|1:C|1:E|1:C|1:A|1:C|5:D|19:B|1:8|4:B|2:8|2:C|1:B|1:C|1:8|4:C|1:B|2:7
6:9|8:B|1:C|2:D|1:C|6:B|2:C|7:D|1:8|2:A|1:D|5:B|8:C|5:D|1:C|11:D|1:C|33:D|1:E|1:A|1:C|1:E|1:D|1:C|22:A|1:E|1:A|1:C|1:B|2:D|1:C|3:D|18:B|1:8|4:B|2:A|3:C|1:B|1:8|4:C|1:D|1:B|1:7
2:B|2:9|10:B|2:D|1:C|7:B|9:D|2:8|1:D|5:B|4:C|1:D|2:C|53:D|1:E|1:B|1:C|3:D|11:A|1:C|10:A|2:D|1:C|1:A|2:D|1:C|3:D|17:B|2:A|7:B|3:C|2:A|3:C|2:D|1:B
1:B|3:9|9:B|3:D|1:C|6:B|1:C|2:D|1:C|5:D|1:A|1:C|1:8|1:D|5:B|3:C|57:D|1:E|1:C|2:D|1:E|1:D|22:A|1:C|1:E|1:B|2:C|5:D|1:C|16:B|1:A|9:B|3:C|1:A|1:B|2:C|3:D
2:9|10:B|1:C|2:D|1:C|7:B|2:D|1:C|6:D|1:8|1:A|2:C|5:B|3:C|57:D|1:E|1:D|2:C|1:E|1:D|1:C|22:A|1:E|1:C|1:D|1:B|2:D|1:C|3:D|28:B|2:C|1:B|4:C|1:D
12:B|3:D|7:B|1:C|1:D|2:C|5:D|1:C|1:A|1:8|1:D|5:B|2:C|1:D|1:C|59:D|1:B|1:C|1:E|1:D|1:C|16:A|1:B|5:A|1:C|1:E|1:C|1:B|1:C|1:D|2:C|2:D|1:C|28:B|2:C|1:B|4:C
11:B|1:C|2:D|1:C|7:B|3:C|2:D|2:C|2:D|1:9|1:A|1:C|1:D|5:B|4:C|6:D|5:C|47:D|1:E|1:B|1:C|1:E|1:D|1:C|6:A|1:C|7:A|1:B|1:A|1:C|1:B|4:A|1:B|1:E|1:B|1:D|1:B|2:D|2:C|2:D|28:B|3:C|1:B|3:C
11:B|2:D|2:C|6:B|1:C|1:D|1:C|3:D|1:C|2:D|1:C|1:A|1:8|1:D|1:C|5:B|3:C|6:D|6:C|25:D|1:C|4:D|1:C|6:D|2:C|8:D|1:E|1:B|1:D|1:E|2:D|1:A|1:B|4:A|1:C|3:A|1:C|5:A|2:C|1:A|1:C|2:B|1:A|2:D|1:C|1:A|6:D|1:C|25:B|1:C|1:B|1:9|1:C|1:D|1:C|1:B|2:C
10:B|3:D|1:C|7:B|5:D|1:C|3:D|3:A|1:D|5:B|4:C|6:D|5:C|38:D|2:C|8:D|1:E|1:A|4:D|6:A|1:B|2:C|1:B|1:A|1:C|3:A|2:B|1:C|2:B|1:A|3:C|1:E|1:B|2:C|2:D|1:C|3:D|26:B|1:D|2:B|1:C|2:D|1:B|1:D
9:B|1:C|3:D|7:B|1:C|9:D|2:A|1:D|1:C|5:B|4:C|6:D|3:C|41:D|2:C|7:D|1:E|1:B|1:C|1:D|1:E|1:D|1:C|1:A|1:C|1:B|2:A|1:B|2:C|1:B|1:A|3:B|1:A|1:B|3:C|5:B|1:E|1:C|1:D|1:B|2:D|1:C|3:D|1:C|26:B|1:D|1:C|1:B|3:D|1:C
9:B|3:D|1:C|6:B|1:C|9:D|2:A|1:8|1:E|6:B|4:C|6:D|3:C|41:D|2:C|7:D|1:E|3:C|1:E|1:D|1:C|1:A|1:B|1:C|1:B|1:A|3:C|2:A|1:C|1:B|2:C|1:B|4:C|1:B|3:C|1:D|1:E|2:C|3:D|1:C|3:D|1:C|26:B|1:D|1:C|1:B|3:D
]] }
  },
  wallpaper_moto_anim_2 = {
    w = 176, h = 220,
    pal = {
    rgbm(1.0000, 1.0000, 1.0000, 1.00), -- 1
    rgbm(1.0000, 1.0000, 0.9686, 1.00), -- 2
    rgbm(0.9686, 1.0000, 0.9686, 1.00), -- 3
    rgbm(0.9451, 0.9647, 0.9686, 1.00), -- 4
    rgbm(0.9255, 0.9725, 0.9412, 1.00), -- 5
    rgbm(0.8431, 0.9333, 0.9059, 1.00), -- 6
    rgbm(0.5882, 0.8902, 0.8588, 1.00), -- 7
    rgbm(0.5490, 0.8118, 0.8510, 1.00), -- 8
    rgbm(0.4000, 0.6588, 0.6745, 1.00), -- 9
    rgbm(0.1412, 0.6902, 0.7804, 1.00), -- A
    rgbm(0.1176, 0.5373, 0.7294, 1.00), -- B
    rgbm(0.1294, 0.3922, 0.5765, 1.00), -- C
    rgbm(0.0706, 0.2392, 0.4549, 1.00), -- D
    rgbm(0.0196, 0.0667, 0.1765, 1.00), -- E
    rgbm(0.0039, 0.0039, 0.0196, 1.00), -- F
    },
    rle = { [[
10:D|1:E|3:F|2:E|19:F|13:E|2:F|4:E|13:F|3:E|1:F|1:E|1:D|2:E|76:F|1:E|1:B|1:A|1:D|1:C|1:7|1:6|18:5
11:D|1:E|3:F|1:E|20:F|12:E|3:F|2:E|14:F|5:E|1:D|2:E|75:F|1:E|1:C|1:A|1:C|1:D|1:7|1:6|19:5
11:D|1:E|4:F|1:E|19:F|12:E|3:F|3:E|13:F|4:E|1:F|1:D|2:E|75:F|1:D|2:A|1:E|1:8|1:6|20:5
12:D|1:E|3:F|2:E|19:F|11:E|20:F|3:E|1:F|2:D|1:E|74:F|1:D|2:A|1:E|1:9|2:6|20:5
13:D|1:E|3:F|1:E|50:F|3:E|1:F|2:D|1:E|73:F|1:E|2:A|1:D|1:9|2:6|21:5
5:D|9:E|54:F|3:E|1:F|1:E|2:D|1:E|71:F|1:E|1:C|1:A|1:B|1:D|2:6|22:5
4:E|64:F|3:E|1:F|4:E|71:F|1:D|2:A|1:D|1:8|1:6|23:5
68:F|3:E|1:F|4:E|65:F|1:E|4:F|1:E|2:A|1:E|1:9|2:6|23:5
68:F|8:E|55:F|1:E|1:F|11:E|1:F|1:E|1:B|1:A|1:C|1:9|2:6|24:5
69:F|1:E|1:D|1:E|1:F|3:E|53:F|5:E|9:D|1:E|1:F|1:C|1:A|1:B|1:D|1:7|1:6|25:5
69:F|1:E|1:D|1:E|1:F|3:E|41:F|3:E|3:F|6:E|3:D|1:E|2:D|3:C|1:D|1:C|2:D|1:E|1:F|1:E|2:A|1:E|1:8|1:6|4:5|1:3|8:5|1:3|12:5
69:F|1:E|1:D|1:E|1:F|3:E|27:F|2:E|3:D|1:E|4:F|7:E|1:F|8:E|4:D|4:B|1:D|2:C|1:D|1:E|1:F|1:E|2:A|1:D|1:9|1:6|5:5|2:3|5:5|4:3|1:5|1:3|9:5
1:E|68:F|1:E|1:D|1:E|1:F|2:E|1:D|22:F|1:E|2:D|3:C|2:D|1:E|3:F|10:E|1:F|3:E|1:D|1:E|1:F|1:D|1:C|2:B|1:D|4:B|4:D|3:E|1:C|1:A|1:C|1:9|2:6|1:3|3:5|3:3|1:5|2:3|2:5|6:3|3:5|2:3|2:5|1:3|1:5
1:C|1:E|67:F|1:E|2:D|1:F|2:E|1:D|1:E|21:F|1:D|1:C|2:D|2:E|3:F|1:E|2:F|9:E|1:F|1:E|1:D|1:C|2:B|2:E|3:B|1:D|2:C|3:D|1:E|3:D|1:E|1:F|1:D|1:A|1:9|1:C|2:6|1:5|2:3|2:5|12:3|1:5|3:3|1:5|5:3|1:5
1:D|1:C|1:E|6:F|1:E|5:F|7:E|2:F|1:E|1:F|1:E|1:F|9:E|1:F|12:E|19:F|1:E|2:D|2:E|2:D|1:E|8:F|5:E|8:F|2:E|6:F|2:E|2:F|8:E|2:F|1:C|3:A|1:C|1:F|1:D|1:B|1:C|1:D|1:E|2:D|2:C|2:D|1:C|2:D|1:F|1:E|2:A|1:D|1:7|1:6|1:5|2:3|3:5|3:3|1:5|3:3|1:5|5:3|2:5|2:3|2:5|4:3
1:E|1:D|1:C|1:D|5:F|4:E|1:F|8:E|2:D|2:E|1:D|2:C|8:B|2:E|1:C|10:B|1:D|9:F|4:E|2:F|5:E|1:D|2:E|2:D|1:E|4:F|1:E|3:F|5:E|15:F|3:E|1:F|1:E|1:F|2:E|1:D|1:C|1:B|1:A|1:C|2:E|4:A|2:E|5:D|4:C|1:D|2:B|1:C|2:E|1:B|1:A|1:D|1:9|1:6|1:5|29:3
1:C|1:E|1:D|1:C|1:D|4:F|6:E|2:D|2:C|6:B|1:E|1:D|1:B|9:A|1:B|1:E|1:D|10:A|1:B|1:E|8:F|4:E|2:F|3:E|1:F|1:E|1:D|2:E|2:D|1:E|4:F|2:E|2:F|4:E|10:F|5:E|1:F|2:E|2:F|1:D|1:C|1:B|5:A|1:D|1:F|1:C|3:A|1:C|2:E|1:D|1:C|2:D|1:C|2:B|1:A|1:D|2:B|1:C|1:D|1:F|1:C|1:8|2:9|1:6|1:5|30:3
1:A|1:B|1:E|1:D|1:C|1:D|1:E|1:F|5:E|1:F|12:E|1:F|1:E|5:D|5:C|1:D|1:F|1:C|4:B|6:A|1:D|9:F|4:E|1:F|3:E|1:F|1:E|1:D|1:E|1:F|2:D|1:E|4:F|2:E|14:F|7:E|1:D|2:C|2:E|1:B|6:A|1:B|2:E|2:B|1:C|1:D|2:E|1:D|2:B|1:D|1:B|3:A|1:C|1:D|1:C|1:D|1:E|1:F|1:D|1:8|1:9|1:C|1:6|1:5|31:3
2:A|1:9|1:E|1:D|1:C|1:D|20:E|1:F|11:E|2:F|11:E|9:F|4:E|1:F|3:E|1:F|1:E|2:D|1:F|3:D|20:F|3:E|1:D|1:C|1:B|3:A|1:C|1:F|1:D|5:A|1:B|1:C|1:D|7:E|1:C|2:A|1:B|1:C|1:A|2:B|1:C|3:D|1:E|1:F|1:E|1:A|1:8|1:D|1:7|1:6|1:5|30:3|1:5
3:A|1:9|1:E|1:D|1:C|1:D|32:E|1:F|11:E|18:F|1:E|2:D|1:E|3:D|20:F|1:D|8:A|1:D|1:F|1:C|1:A|1:B|1:C|1:D|11:E|2:A|1:B|1:D|2:C|2:B|1:D|3:C|2:E|1:B|1:8|1:C|1:8|1:6|1:5|30:3|2:5
1:9|2:8|1:A|1:9|2:E|1:D|1:C|1:E|1:F|3:E|1:D|38:E|1:F|3:E|14:F|2:D|1:E|3:D|20:F|1:D|8:A|17:E|1:D|1:C|2:D|1:C|3:B|2:C|2:A|1:D|1:E|1:C|1:8|1:C|1:9|1:6|1:5|31:3|2:5
2:A|2:7|1:8|1:9|2:E|2:C|2:E|2:D|2:C|1:D|2:E|9:D|26:E|1:F|10:E|6:F|2:D|2:E|2:D|9:F|3:E|8:F|1:C|5:A|1:B|1:C|1:D|13:E|2:D|2:E|1:D|2:C|1:D|1:B|3:A|1:C|2:A|1:B|1:E|1:D|1:8|1:9|1:C|1:6|1:5|30:3|3:5|1:6
3:A|1:9|2:8|1:9|1:E|1:D|1:C|1:D|2:E|1:B|3:A|1:C|1:E|1:B|9:A|1:C|1:E|1:C|1:A|4:B|4:C|1:D|1:E|6:D|5:E|1:F|10:E|6:F|2:D|2:E|2:D|1:E|4:F|1:E|2:F|2:E|2:D|1:E|6:F|1:E|2:A|1:B|1:C|1:D|15:E|1:B|2:A|1:B|1:E|1:D|1:B|1:A|1:C|1:B|3:A|1:B|1:C|1:B|1:D|2:E|1:9|1:8|1:D|1:6|1:5|30:3|3:5|1:7|1:D
2:8|6:A|2:D|1:C|1:D|1:E|1:D|4:A|1:C|1:E|10:A|1:D|1:E|10:A|1:E|1:D|10:A|1:E|8:F|3:E|2:F|2:E|1:F|1:E|2:D|1:E|2:D|1:E|3:F|3:E|1:F|1:E|3:D|1:E|6:F|16:E|3:D|1:E|4:A|1:D|1:E|3:A|1:C|2:A|2:B|1:D|1:B|1:C|2:E|1:C|1:8|1:C|1:8|1:6|1:5|29:3|3:5|1:8|1:E|1:F
1:A|1:8|1:6|1:7|1:8|4:A|2:D|2:C|1:E|1:D|4:A|2:D|10:A|1:E|1:D|9:A|1:B|1:E|10:A|1:C|8:F|3:D|1:E|1:F|1:E|1:D|2:E|2:D|1:E|1:D|1:C|1:E|2:F|4:E|1:F|1:E|3:D|1:E|4:F|1:E|1:F|13:E|1:C|1:B|3:A|2:E|4:A|1:E|1:C|2:A|2:C|2:B|1:A|1:C|2:B|1:D|1:F|1:D|1:8|2:9|1:6|1:5|29:3|3:5|1:9|1:F|1:E|1:9
3:A|1:8|2:7|2:8|2:A|2:D|2:C|1:E|1:D|4:A|2:D|10:A|1:E|1:B|9:A|2:D|10:A|1:E|7:F|1:D|1:C|1:D|1:E|1:F|1:E|1:D|2:E|2:D|1:E|1:D|1:C|1:D|1:F|1:E|1:F|3:E|1:F|1:E|1:D|8:E|1:F|7:E|2:D|1:E|1:D|7:A|1:E|1:C|2:A|1:C|1:D|1:E|1:C|2:B|1:C|4:A|1:C|1:A|1:B|2:E|2:9|1:C|1:6|1:5|30:3|1:5|1:6|1:C|1:F|1:E|2:9
2:7|1:8|3:A|2:8|2:7|1:8|2:D|1:B|1:C|4:E|2:D|2:E|8:D|1:C|2:E|5:C|5:B|1:E|1:B|9:A|1:D|1:E|6:F|1:E|2:C|1:D|1:F|1:E|1:D|2:E|2:D|1:E|1:D|1:C|1:D|3:F|3:E|1:F|14:E|1:D|1:C|3:A|1:C|1:E|1:B|5:A|1:B|1:D|1:E|2:D|3:E|1:D|2:A|1:C|4:A|1:B|1:A|1:B|2:E|1:B|1:8|1:C|1:6|2:5|29:3|1:5|1:6|1:D|1:F|1:D|1:9|1:7|1:5
4:7|1:9|4:A|1:8|1:7|1:8|1:C|1:D|1:B|1:C|3:E|3:D|2:E|9:D|2:E|9:D|9:E|2:D|1:E|1:F|1:E|5:F|1:E|2:D|6:E|2:D|1:E|1:D|1:C|1:D|1:E|2:F|2:E|2:F|11:E|1:D|7:A|2:D|2:A|1:C|2:D|4:E|1:D|1:E|3:D|3:A|1:B|3:A|1:B|1:C|1:B|1:D|1:E|1:C|1:8|1:C|1:8|1:5|30:3|1:5|1:8|2:E|1:C|1:8|1:6|2:3
2:7|4:8|2:7|1:8|3:A|1:8|1:C|1:D|1:B|1:C|3:E|3:D|1:E|10:D|1:E|10:D|2:E|1:D|20:E|1:F|1:E|2:F|1:E|1:D|2:E|1:C|1:D|1:F|5:E|1:F|7:E|2:F|1:E|1:F|8:A|6:E|3:D|1:E|4:D|1:E|1:C|2:A|1:C|1:B|3:A|1:C|1:A|1:B|2:E|1:A|2:9|1:6|29:3|2:5|1:9|2:E|1:9|1:8|1:6|2:3|1:5
3:7|3:8|1:A|1:8|2:6|1:8|2:A|1:8|1:C|1:D|2:B|2:E|1:D|3:C|3:D|7:C|1:D|1:E|1:D|5:C|4:D|1:E|5:D|16:E|1:F|4:E|2:D|1:E|2:C|10:E|1:D|5:F|2:E|5:A|1:C|1:D|5:E|5:D|1:E|1:C|1:B|1:A|1:C|1:D|1:C|2:B|1:C|3:A|1:B|2:A|1:D|1:E|1:9|1:8|1:C|1:6|30:3|1:5|1:9|1:F|1:D|1:9|1:8|5:6
1:6|4:8|2:7|1:8|1:A|3:8|1:7|2:8|1:9|1:D|2:B|1:D|1:C|1:A|2:8|1:A|1:D|1:B|1:A|5:8|1:A|1:8|1:B|1:E|5:A|4:B|1:D|1:E|3:C|6:D|11:E|1:F|4:E|2:D|1:E|2:C|6:E|1:F|1:D|2:C|1:D|5:F|1:E|1:D|1:B|1:C|8:E|6:D|1:E|1:9|3:8|1:D|1:C|2:A|1:B|1:A|2:8|1:A|1:B|1:A|1:C|1:E|1:C|1:8|1:C|1:6|1:5|29:3|1:6|1:D|1:F|1:C|1:8|1:6|1:4|1:6|2:7|1:9|1:E
1:3|1:5|1:6|1:8|1:7|2:8|2:6|2:8|2:A|1:8|1:6|1:7|1:9|1:D|2:B|1:D|1:C|3:8|1:A|1:D|1:A|8:8|1:C|1:D|8:8|1:9|1:E|1:9|8:8|1:C|1:E|1:D|5:F|3:D|2:E|1:D|2:E|2:D|1:E|1:D|1:C|2:E|1:F|3:D|1:E|3:C|1:D|4:F|9:E|1:D|2:E|2:D|2:9|2:8|1:C|1:E|3:8|1:B|1:D|2:8|5:A|1:B|1:A|1:C|1:E|1:D|1:8|1:9|1:8|1:5|29:3|1:8|2:E|1:9|1:8|1:6|1:5|1:6|3:8|1:9|1:8
2:3|1:5|1:7|1:8|1:6|1:7|2:8|1:7|1:8|2:7|1:8|1:A|2:8|1:9|1:D|2:B|1:D|1:C|1:A|2:8|1:A|1:D|1:9|8:8|1:D|1:9|8:8|1:C|1:D|9:8|1:E|1:D|5:F|1:D|2:B|1:D|1:E|2:C|3:D|1:E|2:C|1:D|2:E|1:D|1:C|1:D|1:E|2:C|1:D|12:E|1:D|1:C|1:9|1:E|1:B|6:8|2:D|1:B|1:C|2:D|1:C|2:A|1:B|6:A|1:D|1:E|1:8|2:9|1:5|27:3|2:5|1:9|2:E|1:9|1:7|1:5|1:8|1:C|1:E|1:9|1:8|1:7|1:6|1:3
4:3|1:7|1:8|1:7|1:6|2:7|2:8|1:7|2:6|1:8|2:A|1:9|1:D|1:B|1:A|1:D|1:E|1:D|2:C|2:D|9:C|1:E|1:C|2:B|6:9|1:E|2:9|7:8|1:D|1:E|5:F|1:E|2:B|1:D|1:E|2:C|3:D|1:E|1:C|1:B|1:D|2:E|1:D|1:C|1:D|12:E|1:D|1:C|1:9|1:A|2:8|1:9|1:E|1:A|2:8|1:9|1:C|2:D|1:E|5:D|4:A|3:8|2:A|1:C|1:E|1:9|1:8|1:C|1:5|28:3|1:5|1:9|1:F|1:D|1:8|1:7|1:9|1:D|1:F|1:D|1:9|2:6|1:4|2:3
5:3|1:5|1:6|3:8|1:7|1:6|1:7|1:8|3:7|1:6|1:7|1:9|1:C|2:A|2:D|3:C|3:D|7:C|1:D|1:E|3:C|2:D|1:C|3:D|1:E|9:D|7:E|3:D|1:E|5:D|1:E|1:D|1:B|1:C|16:E|1:9|6:8|1:C|1:D|1:C|7:D|1:C|1:D|1:C|1:D|1:B|2:8|1:A|1:8|2:A|1:B|1:A|1:B|1:E|1:C|1:8|1:C|1:6|1:5|27:3|1:6|1:C|1:E|1:9|1:8|1:9|2:E|1:C|1:6|1:5|4:3|1:5|1:9
6:3|1:5|1:6|1:7|1:6|1:7|1:8|1:7|1:6|3:7|1:8|1:7|1:6|1:8|1:C|2:A|2:D|1:C|1:B|1:A|1:C|1:D|8:C|2:D|7:C|9:D|4:E|2:D|11:E|1:C|2:D|1:B|1:C|11:E|3:F|2:E|4:8|2:9|1:C|1:E|8:D|1:C|1:9|1:8|1:B|1:D|8:A|1:8|2:E|1:8|1:9|1:8|1:5|26:3|1:5|1:6|1:D|1:E|2:9|1:D|1:E|1:9|1:6|1:5|5:3|1:6|1:C|1:D
8:3|1:7|1:8|2:6|1:7|3:8|2:6|2:7|2:8|1:C|2:A|1:D|1:C|3:8|1:B|1:C|1:9|2:8|5:9|1:D|1:C|4:A|3:B|1:C|1:E|8:D|2:E|5:D|2:E|1:D|5:E|1:C|1:D|1:E|1:B|1:C|6:E|1:D|1:C|1:B|1:E|4:F|1:E|1:C|1:A|1:9|1:C|4:D|1:E|4:D|1:C|1:B|1:C|1:D|3:7|1:C|1:B|3:A|2:8|1:7|1:A|1:8|1:C|1:E|3:9|1:5|24:3|2:5|1:3|1:8|1:E|1:D|1:8|1:9|1:D|1:8|1:6|6:3|1:5|1:9|1:D|2:9
9:3|1:6|4:7|1:6|1:7|1:8|1:7|1:6|3:7|1:8|1:C|2:A|1:D|1:9|3:7|2:B|1:8|6:7|1:8|1:D|1:8|7:7|2:C|6:7|2:8|1:E|1:C|5:E|1:D|1:C|1:D|1:E|2:D|1:E|1:D|1:C|1:E|2:B|3:E|2:C|1:E|1:B|2:A|1:E|3:F|2:E|6:D|1:C|2:D|1:C|1:9|2:8|1:7|1:8|1:D|1:9|1:8|1:9|1:B|1:C|1:8|1:7|1:9|2:8|3:A|1:B|1:E|1:C|1:8|1:C|1:6|24:3|1:4|1:6|1:8|1:9|1:E|1:C|3:8|1:4|7:3|1:6|1:C|1:D|1:9|1:C|1:8
10:3|1:5|1:6|1:7|1:6|2:7|2:6|2:7|1:8|2:6|1:7|1:C|2:A|1:D|1:9|3:8|1:C|1:B|3:8|4:7|1:9|1:C|8:7|1:D|1:9|7:7|1:9|1:E|5:F|1:C|2:A|1:E|1:C|1:B|2:D|1:C|1:E|2:B|1:C|1:D|1:E|1:B|1:C|1:E|2:B|1:C|3:E|2:D|1:E|3:D|1:C|1:B|1:9|1:8|1:D|1:B|2:7|2:8|1:9|1:C|1:D|1:C|1:D|2:C|5:A|1:8|1:A|2:8|2:D|1:8|1:C|1:6|22:3|1:6|1:8|1:9|1:D|2:F|1:E|1:C|1:9|1:6|8:3|1:5|1:9|1:D|3:9|1:5|1:2
11:3|1:5|1:6|1:7|2:6|3:7|2:6|3:7|1:8|1:C|1:B|1:A|2:D|3:B|2:C|7:B|1:C|1:D|2:B|1:C|4:B|1:C|1:D|8:9|2:E|4:F|1:E|2:A|1:D|1:C|1:A|1:C|1:D|1:C|1:E|2:B|1:C|1:D|1:E|1:C|1:D|1:E|1:D|1:E|6:D|1:E|1:B|2:8|3:7|1:8|1:D|2:B|3:C|1:B|1:C|1:D|4:C|1:A|1:8|1:A|2:7|1:8|2:A|1:C|1:E|1:8|1:9|1:8|1:5|16:3|1:4|1:5|1:6|1:8|1:9|1:D|1:E|1:F|1:E|1:C|1:9|1:8|2:6|9:3|1:7|1:D|1:C|2:9|1:6|3:2
3:5|10:3|4:6|1:7|1:6|2:7|2:6|1:7|1:6|1:7|1:C|2:A|1:C|1:D|1:B|2:A|1:C|1:B|7:A|1:D|1:C|1:B|6:C|2:D|4:C|4:D|1:E|1:D|5:E|1:D|2:E|1:D|1:E|1:D|1:C|1:E|2:C|1:D|5:E|3:D|5:E|1:D|3:7|2:8|1:9|1:C|1:D|3:C|1:B|2:C|1:D|1:9|2:7|1:B|1:9|1:7|1:8|1:A|2:8|1:A|1:8|1:9|1:E|3:9|1:5|14:3|1:5|1:6|1:8|1:9|1:D|1:E|1:F|1:E|1:C|1:9|1:8|1:9|1:C|1:9|2:6|8:3|1:5|1:9|1:D|2:9|1:8|1:3|1:2|1:1|2:2
1:8|1:6|3:5|9:3|1:5|3:6|1:7|3:6|3:7|2:6|1:9|2:A|2:C|3:8|1:B|1:A|5:8|1:A|1:9|1:D|1:B|4:A|2:B|1:C|1:D|7:C|1:D|1:E|6:D|3:E|1:D|1:E|1:D|1:C|2:D|1:C|1:D|2:E|2:D|1:E|1:C|1:B|1:A|1:E|3:F|1:E|1:C|1:9|1:B|4:C|2:D|2:C|1:B|1:9|1:8|2:C|1:6|1:7|1:8|1:B|3:A|1:8|2:7|2:8|1:D|1:C|1:8|1:9|1:5|11:3|1:5|1:6|1:8|1:9|1:D|1:E|1:F|1:E|1:C|1:9|2:6|2:5|1:9|1:E|1:9|1:6|1:5|8:3|1:6|1:D|1:C|2:9|1:6|1:2|3:1|2:2
2:F|1:E|1:D|1:9|1:8|2:6|1:5|1:3|1:5|4:3|1:5|9:6|1:7|1:6|1:7|2:9|1:A|1:D|1:9|1:7|1:6|1:7|1:B|1:8|6:6|1:8|1:C|7:6|1:9|1:C|5:7|2:8|1:D|1:C|5:E|2:C|1:E|3:D|1:C|2:D|2:C|2:D|1:B|1:A|1:E|3:A|5:E|1:D|4:C|1:B|1:A|1:D|1:9|1:8|2:6|1:7|1:9|1:D|1:B|1:A|2:B|1:9|1:7|4:8|1:A|1:8|1:C|1:D|1:7|1:9|1:6|8:3|1:5|1:6|1:9|1:C|1:D|2:E|1:D|2:9|1:6|2:5|3:3|1:6|1:C|1:D|1:8|1:6|8:3|1:5|1:9|1:D|2:9|1:6|4:2|2:1|2:2
2:9|2:D|1:E|2:F|1:E|1:D|1:C|1:9|1:8|1:6|1:5|2:3|1:5|12:6|2:9|1:A|2:C|3:8|1:C|2:8|1:7|3:8|1:7|2:9|3:7|4:6|1:D|1:7|6:6|1:9|1:D|1:E|3:F|1:E|1:A|1:8|1:D|1:C|1:A|3:C|1:D|2:B|1:C|1:D|2:A|1:E|2:C|3:D|2:C|1:D|1:C|1:B|1:9|1:8|1:7|1:6|1:8|1:D|1:8|1:9|4:C|1:D|1:A|1:B|1:A|1:B|2:8|1:A|4:8|1:9|1:E|1:8|1:9|1:6|1:5|4:3|1:5|1:7|1:9|1:C|1:E|1:F|1:E|1:D|1:9|1:8|1:6|1:5|7:3|1:8|1:E|1:C|1:6|1:5|8:3|1:8|1:D|2:9|1:8|1:4|2:2|2:1|5:2
1:7|1:9|2:C|2:8|1:9|1:C|1:D|1:E|2:F|2:E|1:C|1:9|1:8|2:6|1:7|10:6|1:9|1:B|1:A|1:C|1:D|3:A|1:C|7:A|1:C|1:B|6:A|2:C|2:B|1:9|1:B|3:9|6:E|1:C|1:A|1:C|1:D|1:C|2:D|1:C|1:E|2:B|1:C|1:E|2:D|1:E|8:D|1:8|2:6|2:7|1:8|1:C|2:D|5:C|1:9|1:8|1:7|1:A|1:9|1:7|1:8|2:7|1:8|1:B|1:C|1:E|2:9|1:8|3:5|1:6|1:9|1:C|3:E|1:D|1:9|1:8|1:6|1:5|9:3|1:5|1:9|1:E|1:9|1:6|8:3|1:6|2:C|2:9|1:6|3:2|3:1|5:2
3:7|1:9|1:D|1:9|3:5|1:6|1:8|1:9|1:C|1:D|1:E|3:F|1:E|1:D|1:C|1:9|1:8|1:7|6:6|1:7|2:9|1:A|1:C|1:D|3:A|1:B|7:A|1:C|7:A|1:D|1:B|1:A|5:B|2:D|3:C|4:D|1:E|1:D|1:E|1:D|1:C|1:E|1:B|1:C|1:E|3:D|1:E|1:C|1:B|1:A|1:E|2:F|1:E|1:D|1:8|1:9|1:B|3:C|2:D|2:C|1:B|2:9|1:C|2:6|1:8|1:A|1:8|1:9|1:C|2:B|2:C|1:E|1:D|1:7|1:9|1:6|1:9|1:C|1:E|1:F|1:E|1:D|1:9|1:8|1:6|1:5|12:3|1:5|1:9|1:D|1:8|1:6|8:3|1:8|1:D|3:9|1:3|5:2|2:1|5:2
3:8|2:7|1:C|1:D|1:7|4:3|2:5|1:6|1:7|2:9|1:D|1:E|3:F|1:E|1:D|3:9|2:7|2:6|1:8|1:9|1:A|1:D|1:C|2:6|1:8|1:B|6:6|1:8|1:B|4:7|2:8|1:9|1:C|3:8|2:9|1:A|1:B|1:D|1:C|4:D|2:C|1:E|3:D|1:C|1:E|2:B|1:E|1:D|1:C|1:A|1:D|1:A|1:8|1:A|3:E|2:D|2:C|1:D|2:C|1:B|1:D|1:9|1:8|2:6|1:8|1:B|1:C|1:A|3:B|1:C|5:D|2:E|1:7|1:9|1:8|1:E|1:F|1:D|1:9|1:8|1:6|1:5|15:3|1:6|1:D|1:C|1:6|1:5|7:3|1:5|2:C|2:9|1:6|9:2|3:1|2:2
4:8|1:7|1:6|1:9|1:D|1:9|1:6|8:3|1:5|2:6|1:8|1:9|1:D|2:E|3:F|1:E|1:D|4:9|1:A|1:D|1:C|2:8|1:9|1:C|3:7|3:6|2:9|6:6|1:C|1:8|6:6|2:C|4:E|2:8|1:D|2:C|1:D|1:C|1:D|1:C|1:A|2:C|2:A|1:D|2:B|1:C|2:D|1:C|2:D|1:C|1:B|1:9|2:7|1:8|1:D|2:9|2:C|5:D|4:E|5:F|2:9|1:7|1:9|1:8|1:6|1:5|18:3|1:8|1:E|1:9|1:6|8:3|1:8|1:D|1:9|1:C|1:8|11:2|3:1|2:2
5:8|2:6|1:7|1:9|1:D|1:8|9:3|1:4|1:6|1:7|2:6|1:7|2:9|1:D|2:E|2:F|1:E|2:9|1:A|1:E|1:D|1:C|1:B|1:C|1:D|1:C|1:B|1:C|3:B|1:D|1:9|4:B|1:9|1:C|1:D|5:9|1:8|1:C|3:E|1:F|1:E|1:9|1:8|2:C|1:B|1:D|1:C|1:D|1:C|2:B|3:C|7:D|1:E|1:C|1:7|2:8|2:9|1:D|5:E|5:F|4:E|2:D|1:C|4:9|1:5|21:3|1:9|1:E|1:9|1:6|7:3|1:5|1:9|1:C|2:9|1:5|2:2|2:1|13:2
5:8|1:6|1:3|1:5|1:6|1:8|1:C|1:9|1:6|7:3|1:4|1:7|1:8|1:7|3:6|1:5|2:6|1:8|1:9|1:C|2:D|1:9|1:C|1:A|1:E|4:F|12:E|2:D|9:E|7:D|1:E|1:D|1:E|3:D|1:B|1:D|4:E|3:D|1:E|3:F|3:E|4:F|4:E|1:D|2:C|2:9|2:8|1:7|4:6|1:7|1:9|1:7|1:9|1:5|20:3|1:5|1:9|1:D|1:8|1:5|5:3|1:2|1:3|1:7|1:C|2:9|1:8|1:3|5:1|8:2|3:6|1:4|1:2
1:7|4:8|1:6|2:3|1:2|1:5|1:6|1:9|1:D|1:8|1:4|6:3|3:6|1:3|1:5|3:6|2:5|4:6|1:8|1:9|2:C|5:D|8:E|19:F|2:E|3:F|1:E|1:C|1:D|1:B|1:F|1:E|7:F|4:E|1:D|2:C|5:9|3:8|2:A|1:8|1:A|1:7|5:3|1:5|1:9|1:7|1:9|1:5|20:3|1:5|2:C|1:6|7:3|1:5|1:9|1:C|2:9|1:5|1:1|2:2|4:1|7:2|1:4|4:6|1:2
1:8|2:7|1:8|1:7|1:4|5:3|1:6|1:7|2:C|1:6|3:3|1:2|7:3|1:5|3:6|1:5|4:6|1:5|1:7|3:9|15:A|1:9|2:B|4:C|3:D|8:E|2:F|1:E|1:C|1:E|1:C|3:E|2:D|2:C|1:B|2:A|1:B|1:A|2:7|3:6|1:8|1:C|5:A|1:9|2:6|1:8|1:5|5:3|1:9|1:8|1:9|1:6|20:3|1:6|1:D|1:9|1:6|6:3|1:2|1:6|1:C|2:9|1:6|3:2|6:1|7:2|1:4|1:6|1:7|2:6|1:2
4:8|1:9|1:6|1:3|2:2|4:3|1:6|1:8|1:C|1:9|1:5|10:3|1:5|3:6|1:5|5:6|1:7|1:9|1:8|1:9|1:B|9:A|1:B|6:A|1:B|6:A|2:B|1:A|4:B|3:C|1:D|1:B|1:D|1:A|1:B|1:C|2:B|1:C|3:B|3:D|1:C|2:6|1:7|5:A|2:8|1:7|1:A|2:7|1:8|1:7|5:3|1:6|1:9|1:7|1:8|20:3|1:8|1:D|1:8|1:5|2:2|2:3|1:2|1:3|1:5|1:9|1:C|2:9|1:4|10:1|7:2|1:4|4:6|1:2
3:6|1:4|1:6|2:9|1:6|6:3|1:5|1:6|1:9|1:C|1:6|10:3|2:5|4:6|2:5|3:6|1:9|1:8|1:9|1:8|2:6|1:9|6:6|1:9|1:7|1:6|3:7|1:8|1:B|5:8|1:9|1:C|1:B|3:C|1:A|1:B|1:C|1:B|1:C|1:A|1:C|1:A|1:C|1:D|3:C|1:9|1:8|1:9|2:E|1:D|1:B|4:A|1:8|1:A|1:8|2:7|2:8|1:A|3:8|5:3|1:5|1:9|1:6|1:9|1:5|18:3|1:4|1:9|1:C|1:6|3:3|3:2|1:3|1:6|3:9|1:6|2:2|10:1|9:2|2:4|2:2
5:2|1:3|1:6|2:9|1:5|1:3|1:2|2:3|1:2|1:3|1:5|1:7|2:9|1:5|1:2|8:3|1:5|1:6|1:5|1:6|2:5|1:6|1:5|3:6|1:9|1:8|2:9|1:8|2:A|5:8|2:A|2:8|3:7|1:9|1:8|2:7|3:6|2:9|2:E|1:D|2:7|1:C|1:7|1:8|1:A|1:C|4:A|1:8|1:B|1:9|2:A|2:B|2:A|1:7|3:6|1:7|4:A|1:8|1:A|1:7|1:6|1:7|1:6|5:3|1:9|1:7|1:9|1:5|18:3|1:6|1:C|1:9|1:6|3:3|1:2|1:3|1:2|1:4|3:9|1:8|1:3|1:2|12:1|13:2
7:2|1:3|1:6|1:9|1:8|1:3|1:2|2:3|2:2|1:3|1:6|1:8|1:C|1:8|9:3|1:5|2:6|2:5|1:6|2:5|1:6|1:5|1:6|1:9|1:8|2:9|2:7|1:9|1:8|1:7|3:8|1:9|6:A|1:C|5:A|7:B|1:C|5:B|2:A|1:B|1:A|1:B|2:A|1:B|2:D|1:7|1:8|1:7|1:8|3:A|1:9|1:7|2:6|1:7|1:A|2:8|1:7|5:3|1:6|2:8|1:6|18:3|1:6|1:D|1:8|1:5|1:3|3:2|1:3|1:6|1:9|1:C|2:9|1:5|1:1|1:2|13:1|13:2
9:2|1:3|1:6|1:9|1:8|3:3|2:2|1:3|1:5|1:6|2:9|1:6|7:3|1:2|1:6|2:7|2:6|1:5|1:6|1:5|1:6|1:5|1:6|1:9|3:8|2:6|1:8|5:6|1:9|1:6|4:5|1:7|1:8|4:6|1:7|1:B|1:8|1:C|1:D|1:C|1:8|1:9|1:A|1:9|2:A|1:B|1:A|1:B|1:A|1:8|1:A|2:7|1:B|1:D|1:B|2:A|1:8|1:7|2:6|1:9|5:8|1:7|1:6|1:7|1:6|4:3|1:5|1:9|1:6|1:8|18:3|1:8|1:C|1:6|1:3|1:2|2:3|1:4|1:8|1:C|1:D|1:8|1:9|1:6|1:1|2:2|14:1|13:2
6:2|5:1|1:3|1:7|1:9|1:7|1:3|4:2|1:3|1:5|1:6|2:9|1:5|1:2|4:3|2:2|1:3|1:6|3:7|2:6|1:5|1:6|1:5|1:6|4:8|1:7|1:8|1:A|1:8|5:A|5:8|1:9|3:8|2:7|1:A|1:8|1:C|1:D|1:C|1:7|1:8|1:A|1:7|2:A|1:B|1:A|1:8|1:A|1:8|1:B|3:A|1:B|2:8|2:6|1:7|1:8|2:A|1:8|1:7|2:6|1:A|1:7|1:8|1:7|5:3|1:8|1:6|1:8|1:3|2:2|14:3|1:5|2:9|1:6|3:3|1:6|1:9|2:C|2:9|1:8|1:5|1:2|23:1|2:2|5:1
6:2|5:1|2:2|1:4|1:8|1:9|1:8|1:5|1:3|2:2|1:1|1:3|1:5|1:8|1:9|1:7|1:3|2:2|1:3|3:2|1:3|1:6|2:7|2:A|1:8|2:6|1:5|1:6|2:8|2:7|2:6|1:8|4:6|1:7|1:8|1:6|3:7|1:8|1:A|4:8|1:9|6:A|1:C|3:A|1:B|1:A|1:B|3:A|1:8|1:7|1:B|1:D|1:8|3:A|1:8|2:7|1:8|1:6|1:7|3:8|2:7|1:6|4:3|2:7|1:8|1:5|16:3|1:6|2:9|1:5|1:3|1:5|1:8|2:9|1:8|3:9|1:6|33:1
6:2|6:1|2:2|1:1|1:5|1:9|1:C|1:9|1:8|1:5|3:2|1:3|1:6|2:9|1:5|2:3|2:2|1:3|1:2|1:3|1:5|1:6|1:8|1:C|1:B|1:8|1:7|3:6|1:7|1:8|1:7|1:8|1:7|1:8|5:7|1:9|1:7|4:6|1:9|5:6|1:9|1:6|1:9|1:D|1:8|1:6|1:A|3:8|1:B|1:8|2:A|1:7|1:9|2:8|2:A|2:8|3:6|1:7|3:8|1:7|1:6|1:8|1:6|2:7|4:3|1:6|1:8|1:7|1:6|5:3|2:2|6:3|1:2|2:3|1:6|1:C|1:7|1:3|1:6|1:9|1:C|1:9|1:6|1:8|2:9|1:8|1:3|34:1
5:2|11:1|1:2|1:3|1:7|1:9|1:C|1:9|1:6|1:3|1:1|1:2|1:5|1:6|1:9|1:7|1:3|1:1|4:2|1:3|1:2|1:3|1:6|2:8|1:7|1:8|1:B|1:9|1:7|1:8|1:9|1:7|1:8|1:6|1:8|1:7|1:6|3:7|1:9|2:7|3:8|1:A|2:8|1:A|1:8|3:A|1:B|1:A|1:8|1:A|1:9|1:A|1:8|1:9|1:8|4:A|1:8|1:7|1:B|1:8|1:6|4:8|1:7|1:8|2:6|1:7|2:8|1:6|1:7|1:6|4:3|1:8|2:6|12:3|1:2|3:3|1:8|1:9|2:6|1:9|1:C|1:8|1:3|1:4|3:9|1:6|36:1
5:2|14:1|1:4|1:7|2:9|1:C|1:9|1:7|2:3|1:5|1:8|1:9|1:6|4:2|3:3|2:2|1:3|1:5|1:6|1:9|1:C|1:B|1:8|1:7|1:9|2:7|1:6|1:8|4:6|1:7|1:8|4:6|1:9|5:6|1:9|1:6|1:7|1:B|1:7|1:8|1:9|2:8|1:9|3:8|1:7|3:8|1:A|1:8|1:7|1:8|3:6|1:7|1:8|1:7|2:6|2:7|2:6|4:3|2:6|1:7|10:3|2:2|4:3|2:9|1:8|1:C|1:9|1:6|2:3|1:6|2:9|1:8|1:3|37:1
5:2|13:1|3:2|1:5|3:8|1:9|1:C|1:9|1:6|1:5|1:6|1:9|1:8|1:4|2:2|2:3|2:2|1:1|1:3|1:1|2:3|1:6|2:7|1:6|1:7|1:8|1:7|1:8|1:6|1:7|4:6|2:8|4:7|1:9|4:8|1:A|2:8|1:A|1:9|1:8|1:A|1:8|1:A|1:9|2:8|1:A|1:8|1:A|1:8|1:7|1:8|1:6|1:7|1:8|1:7|2:6|1:7|1:8|4:7|2:6|1:5|1:2|2:3|1:6|2:7|1:5|14:3|1:5|4:9|1:6|2:2|1:5|1:8|1:9|1:8|1:6|1:2|38:1
4:2|18:1|1:2|1:6|2:7|2:6|1:9|1:C|1:9|1:7|1:8|1:9|1:6|1:3|1:2|1:3|4:2|1:3|4:2|1:3|1:5|2:6|1:8|2:7|1:6|1:7|4:6|1:8|1:7|3:6|1:8|1:7|4:6|1:8|1:6|1:7|1:A|1:7|1:9|1:7|2:8|1:9|2:8|1:7|3:8|1:7|1:6|2:7|1:6|1:7|1:6|1:8|3:6|2:7|2:6|1:3|1:2|1:3|1:5|1:7|2:6|1:3|1:2|1:3|2:2|4:3|2:2|1:3|2:6|1:9|1:C|1:6|1:5|1:4|3:2|1:6|2:9|1:6|1:2|40:1
2:8|1:7|1:6|1:4|18:1|1:2|1:1|1:5|1:8|1:7|1:3|1:4|1:8|1:9|1:C|1:8|2:9|1:3|1:2|4:3|8:2|1:3|1:6|1:8|1:7|2:6|1:7|4:6|1:7|4:6|1:8|3:6|1:7|1:8|2:7|2:8|1:9|3:8|1:9|2:8|1:7|1:8|5:7|4:6|2:7|2:6|1:7|2:6|1:5|3:3|1:7|2:6|10:3|1:6|1:9|3:C|1:8|1:5|1:3|3:2|1:3|1:8|1:9|1:8|1:4|42:1
4:8|1:7|1:6|1:3|20:1|1:6|1:8|1:7|1:3|1:1|1:5|1:8|1:6|1:7|1:9|1:8|1:6|1:5|1:2|7:3|4:2|1:5|1:8|2:7|1:6|1:7|4:6|1:7|3:6|1:7|1:8|1:6|3:7|1:8|1:6|2:7|4:8|1:9|1:7|4:8|3:6|1:7|4:6|5:7|2:6|3:3|1:5|2:6|1:3|1:2|4:3|1:4|1:6|2:9|1:C|1:9|1:8|1:5|2:8|1:3|4:2|1:6|1:9|1:8|1:6|1:2|43:1
5:8|1:7|1:6|12:1|1:3|1:4|3:6|1:4|4:1|1:6|1:7|1:6|1:3|2:2|1:3|1:6|1:9|2:D|1:C|2:9|2:6|2:3|1:2|1:3|1:2|3:3|1:5|1:7|8:6|1:7|1:6|1:7|1:6|4:7|1:6|1:8|4:7|1:8|1:7|1:8|1:9|1:7|1:8|4:7|2:6|1:7|4:6|1:7|2:6|1:7|2:6|1:5|1:2|1:3|1:4|1:7|1:6|1:5|1:2|1:3|1:5|1:6|2:9|1:C|1:9|1:8|1:6|1:3|1:2|1:5|1:8|1:6|1:2|2:1|1:2|1:3|1:8|1:9|1:6|1:3|40:1|3:3|1:1|1:2
6:8|1:7|1:4|10:1|1:3|1:6|4:8|1:7|1:6|4:1|1:2|1:6|1:7|1:6|1:3|1:1|1:2|1:3|1:6|1:9|1:C|1:D|1:C|3:D|2:9|2:6|1:5|3:3|1:5|3:7|5:6|3:7|2:6|1:7|4:6|1:7|3:6|1:8|2:7|1:9|5:7|3:6|1:7|3:6|2:7|5:6|3:3|1:8|2:6|1:7|1:9|2:C|1:9|1:8|1:6|1:3|1:2|2:3|1:2|1:6|1:8|1:5|3:2|1:5|1:8|1:9|1:7|1:5|1:2|40:1|1:4|4:6|1:4
7:8|1:6|10:1|1:4|1:7|5:8|1:7|1:4|4:1|2:2|1:6|1:7|1:6|3:2|1:3|1:7|1:C|2:E|1:D|1:C|5:D|1:C|1:9|1:8|1:6|1:5|3:7|4:6|1:5|5:6|1:7|3:6|1:7|3:6|3:7|1:8|1:7|1:8|3:7|1:6|2:5|3:7|1:6|1:7|3:6|1:7|1:6|1:7|1:6|1:8|2:9|1:8|1:C|1:9|1:8|1:6|1:3|1:2|1:3|3:2|1:3|1:2|1:6|1:7|1:3|1:1|1:2|1:6|3:9|1:6|42:1|1:4|1:6|3:7|2:6
7:8|1:6|10:1|1:6|7:8|1:6|6:1|1:2|1:3|1:6|1:7|1:6|1:3|2:2|1:5|1:8|1:C|1:8|1:6|1:C|2:F|2:E|5:D|1:C|2:8|4:9|3:8|3:7|1:8|3:6|2:7|2:6|3:7|1:8|2:7|5:6|1:7|4:9|2:C|1:D|3:E|2:D|1:C|1:9|1:8|1:5|1:3|3:2|1:3|5:2|1:3|1:7|1:6|1:2|1:3|1:7|3:9|1:6|1:3|42:1|1:4|1:6|1:7|3:8|1:7|1:6
7:8|1:6|10:1|1:6|7:8|1:6|6:1|1:2|2:1|1:3|1:8|2:9|1:6|1:3|1:2|1:6|2:8|1:D|6:F|4:E|1:C|2:9|1:C|1:D|12:E|5:D|1:C|2:8|3:D|5:E|1:D|2:E|2:D|6:E|1:9|1:6|1:3|10:2|1:5|1:7|1:5|1:6|1:8|1:9|1:6|2:7|1:5|28:1|1:4|1:3|14:1|1:4|1:6|1:7|4:8|1:7
7:8|1:4|10:1|1:4|1:7|5:8|1:7|1:4|11:1|1:2|1:6|2:9|1:8|1:6|1:4|1:7|1:9|6:E|2:F|1:E|2:F|1:E|1:8|1:7|1:C|1:E|6:F|11:E|2:9|1:C|8:E|9:F|1:C|1:6|1:5|2:2|1:3|7:2|1:6|2:7|1:9|1:8|1:5|1:6|1:7|1:6|1:2|2:1|1:2|26:1|2:4|14:1|1:4|1:6|5:8|1:7
6:8|1:6|1:4|7:1|1:2|3:1|1:6|1:7|3:8|1:7|1:6|13:1|1:2|1:3|2:6|1:8|1:9|1:8|1:6|1:8|1:D|1:E|1:F|6:E|2:F|1:E|2:8|1:C|1:E|15:F|1:E|2:7|1:9|16:F|1:D|1:7|1:5|9:2|1:3|1:6|1:7|1:8|1:6|1:3|1:4|2:6|1:4|1:1|1:2|45:1|1:4|1:6|1:7|3:8|1:7|1:6
5:8|1:7|1:4|8:1|1:2|4:1|1:4|3:6|1:4|14:1|3:2|1:3|3:6|1:8|2:9|1:C|2:E|3:F|6:E|1:8|1:7|1:C|16:F|1:9|1:7|1:9|15:F|1:E|1:9|1:6|5:2|2:3|1:5|1:8|2:9|1:8|1:3|1:2|1:1|1:6|1:7|1:6|1:2|49:1|1:4|1:6|4:7|1:6
4:8|1:7|1:4|36:1|1:2|1:1|1:3|1:5|1:6|1:3|3:6|1:7|1:8|2:9|1:D|1:E|2:F|1:E|1:F|1:E|1:9|1:7|1:C|1:E|14:F|1:9|1:6|1:9|2:E|12:F|1:E|1:9|1:6|2:3|1:2|1:3|1:6|1:8|2:9|1:8|2:6|1:3|1:2|1:5|2:8|1:6|1:3|51:1|1:2|5:6|1:4
1:7|3:6|1:4|41:1|1:3|2:6|1:5|1:2|1:5|1:8|3:9|3:8|1:9|1:C|2:E|1:9|1:7|1:C|14:F|1:D|1:6|1:8|14:E|1:D|1:8|1:5|1:6|1:8|2:9|1:8|1:6|1:5|1:2|1:5|1:6|1:3|2:6|2:7|1:5|1:2|51:1|3:2|1:3|2:4|2:2
3:2|1:1|1:2|40:1|2:2|1:3|1:5|2:8|1:6|2:5|1:6|1:5|2:6|1:8|2:9|3:8|1:6|1:8|2:C|3:D|10:E|1:6|1:8|4:E|1:D|1:C|3:9|1:8|6:6|1:9|1:8|1:6|1:5|3:2|1:3|7:6|1:3|53:1|3:2|3:1|2:2
2:2|45:1|2:2|1:1|1:5|5:6|1:5|1:3|2:2|1:3|2:6|1:8|1:9|2:6|4:8|8:6|2:8|6:6|3:8|4:9|3:8|1:6|1:3|1:1|4:2|2:3|4:6|1:5|1:6|1:5|1:2|11:1|3:2|38:1|5:2|3:1|2:2
1:2|47:1|4:2|1:3|1:5|4:6|1:8|1:6|1:5|5:2|1:3|5:6|3:8|6:9|2:6|2:9|1:8|2:6|1:5|1:3|5:2|1:3|1:5|1:3|3:2|1:3|1:5|1:7|2:6|2:5|1:6|1:7|1:6|2:2|12:1|3:2|38:1|5:2|3:1|2:2
1:2|47:1|3:2|2:1|1:2|1:5|2:6|1:5|1:6|1:8|2:9|2:8|2:6|2:3|1:5|1:3|6:2|3:3|2:2|1:3|1:5|1:3|10:2|1:3|1:5|1:3|1:2|6:6|1:5|4:6|1:3|1:2|14:1|3:2|38:1|5:2|3:1|2:2
1:2|44:1|3:2|7:1|1:2|8:6|1:8|2:9|2:8|7:6|2:5|2:3|2:2|1:5|2:3|1:5|4:6|5:8|1:6|1:8|3:6|2:3|1:5|4:6|1:5|1:2|8:1|2:2|15:1|3:2|29:1|3:2|1:1|6:2
1:2|44:1|3:2|10:1|1:3|5:6|2:5|5:6|2:9|9:8|1:5|4:8|2:9|1:8|5:6|1:5|1:3|1:2|1:3|1:5|2:6|1:5|3:6|1:3|10:1|3:2|14:1|3:2|29:1|10:2
1:2|44:1|3:2|8:1|1:2|2:1|1:2|4:6|1:8|2:9|2:6|1:4|1:3|2:5|9:6|1:5|4:6|1:5|2:2|1:1|1:2|1:3|1:5|1:3|8:6|1:5|1:3|1:1|2:2|9:1|3:2|14:1|3:2|29:1|10:2
1:2|15:1|3:2|34:1|6:2|3:1|1:3|6:6|2:8|1:9|8:6|4:5|5:6|3:8|3:6|1:5|1:3|1:5|1:6|1:5|2:6|1:5|2:2|12:1|3:2|5:1|6:2|3:1|3:2|3:1|3:2|20:1|13:2
3:6|1:4|12:1|3:2|34:1|6:2|4:1|1:2|1:5|1:6|1:5|1:7|1:9|1:8|4:6|1:8|10:6|1:7|3:6|6:5|2:6|1:5|3:6|2:2|1:1|1:2|12:1|3:2|5:1|6:2|3:1|3:2|3:1|3:2|20:1|13:2
3:8|1:7|1:6|1:4|10:1|3:2|34:1|6:2|3:1|4:2|1:5|1:6|1:5|1:6|4:8|9:6|1:5|3:6|1:7|3:8|1:5|1:6|3:5|3:6|1:3|2:1|2:2|13:1|3:2|8:1|3:2|3:1|3:2|3:1|2:2|21:1|13:2
5:8|1:6|1:4|9:1|3:2|1:1|1:3|3:4|1:3|20:1|3:2|8:1|3:2|3:1|3:2|2:1|1:2|1:5|19:6|1:7|1:6|6:5|1:6|1:5|1:2|21:1|2:2|3:1|6:2|3:1|3:2|26:1|9:2|2:4|2:2
6:8|1:6|1:3|8:1|3:2|1:4|1:6|3:7|1:6|1:4|19:1|3:2|14:1|3:2|4:1|1:2|1:5|7:6|1:7|1:8|1:7|2:6|1:5|1:6|1:7|4:6|4:5|2:6|1:3|23:1|2:2|3:1|6:2|3:1|3:2|26:1|7:2|5:6|1:4
6:8|1:7|1:4|8:1|2:2|1:4|1:6|5:8|1:6|1:3|17:1|4:2|8:1|3:2|3:1|3:2|2:1|2:2|2:1|1:2|1:6|2:7|8:6|1:5|5:6|3:5|1:6|1:7|1:5|1:2|24:1|2:2|3:1|6:2|3:1|3:2|26:1|6:2|2:6|4:7|1:6
7:8|1:6|8:1|2:2|1:6|7:8|1:4|16:1|1:4|2:6|1:4|6:2|3:1|17:2|1:4|1:6|1:7|7:6|1:5|4:6|3:5|2:7|1:4|2:2|3:1|3:2|3:1|9:2|3:1|3:2|5:1|3:2|6:1|6:2|23:1|5:2|1:4|1:6|1:7|4:8|1:7
7:8|1:6|8:1|2:2|1:6|7:8|1:6|16:1|1:6|1:7|1:8|1:6|6:2|3:1|18:2|1:1|1:5|4:6|1:7|2:8|1:6|3:7|1:6|1:5|1:6|1:7|1:6|4:2|3:1|3:2|3:1|9:2|3:1|3:2|5:1|3:2|6:1|6:2|12:1|2:4|9:1|5:2|1:4|1:6|5:8|1:7
7:8|1:6|8:1|2:2|1:6|7:8|1:4|16:1|1:4|2:6|1:4|6:2|3:1|21:2|1:4|1:6|2:7|9:6|1:3|1:1|4:2|4:1|2:2|3:1|9:2|3:1|3:2|5:1|3:2|6:1|6:2|12:1|2:4|9:1|5:2|1:4|1:6|5:8|1:7
6:8|1:7|1:4|8:1|2:2|1:4|1:6|5:8|1:6|1:3|6:1|3:2|8:1|6:2|3:1|12:2|3:1|9:2|2:1|1:3|1:6|1:7|3:8|1:A|1:8|1:7|1:5|1:1|6:2|6:1|3:2|3:1|6:2|3:1|5:2|3:1|6:2|3:1|9:2|20:1|5:2|1:4|1:6|1:7|4:8|1:7
6:8|1:6|1:3|8:1|3:2|1:4|1:6|3:7|1:6|1:4|7:1|3:2|8:1|6:2|3:1|12:2|3:1|8:2|1:1|2:2|1:1|1:2|1:3|1:5|3:6|1:5|9:2|6:1|3:2|3:1|6:2|3:1|5:2|3:1|6:2|3:1|9:2|20:1|6:2|2:6|4:7|1:6
5:8|1:6|1:3|9:1|5:2|1:1|1:3|10:1|3:2|8:1|7:2|2:1|12:2|2:1|11:2|1:1|2:2|2:1|5:2|2:1|6:2|6:1|3:2|3:1|5:2|4:1|6:2|2:1|6:2|3:1|9:2|20:1|7:2|5:6|1:4
3:8|1:7|1:6|1:3|10:1|5:2|12:1|3:2|9:1|28:2|3:1|6:2|3:1|11:2|3:1|3:2|3:1|6:2|6:1|14:2|3:1|9:2|20:1|9:2|2:4|2:2
2:6|2:4|12:1|5:2|12:1|3:2|9:1|28:2|3:1|6:2|3:1|11:2|3:1|3:2|3:1|6:2|6:1|14:2|3:1|9:2|20:1|13:2
1:2|12:1|8:2|12:1|3:2|9:1|57:2|3:1|8:2|4:1|6:2|2:1|18:2|20:1|13:2
1:2|8:1|1:2|3:1|8:2|12:1|3:2|9:1|20:2|3:1|34:2|3:1|9:2|3:1|5:2|3:1|18:2|20:1|13:2
1:2|8:1|1:2|3:1|8:2|12:1|3:2|9:1|20:2|2:1|35:2|3:1|9:2|3:1|5:2|3:1|18:2|20:1|13:2
16:1|5:2|12:1|3:2|8:1|12:2|3:1|17:2|9:1|3:2|3:1|6:2|11:1|3:2|14:1|6:2|3:1|9:2|20:1|13:2
16:1|6:2|11:1|3:2|8:1|12:2|3:1|20:2|6:1|3:2|3:1|5:2|12:1|3:2|14:1|6:2|3:1|9:2|20:1|13:2
16:1|6:2|11:1|3:2|8:1|12:2|3:1|18:2|14:1|5:2|12:1|3:2|14:1|6:2|3:1|9:2|20:1|13:2
2:3|43:1|3:2|37:1|3:2|3:1|3:2|14:1|3:2|23:1|9:2|22:1|11:2
2:7|2:6|1:4|40:1|3:2|23:1|2:2|12:1|3:2|3:1|3:2|14:1|3:2|23:1|9:2|23:1|10:2
4:8|1:7|1:6|39:1|3:2|37:1|3:2|20:1|3:2|23:1|3:2|3:1|3:2|23:1|6:2|2:4|2:2
5:8|1:7|1:4|13:1|1:4|3:6|1:4|2:1|1:3|3:2|2:3|2:2|1:1|1:2|2:1|1:2|5:1|2:2|1:1|1:2|8:1|1:2|2:1|1:2|1:1|2:2|106:1|5:6|1:4
6:8|1:6|1:4|10:1|1:3|1:6|1:7|3:8|1:7|1:6|3:5|1:6|1:9|1:C|1:9|1:6|1:5|1:7|3:9|1:6|1:5|5:6|1:5|3:3|1:4|2:3|3:2|2:1|1:2|2:1|1:2|4:1|2:2|100:1|1:3|2:6|4:7|1:6
7:8|1:6|10:1|1:4|1:7|5:8|1:7|1:4|2:3|1:5|3:6|2:5|1:6|3:8|1:6|1:5|1:6|2:9|1:8|1:9|1:6|1:5|1:6|3:9|1:C|1:7|2:5|1:6|2:9|1:8|2:5|1:6|1:7|2:6|2:3|3:5|4:3|1:2|1:1|1:2|90:1|1:4|1:6|1:7|4:8|1:7
7:8|1:6|6:1|2:2|2:3|1:6|7:8|1:6|16:3|1:6|2:7|1:6|2:5|5:6|2:5|1:6|2:8|2:6|1:5|1:6|2:B|1:9|2:6|1:B|1:C|1:9|2:6|1:8|2:C|1:8|1:5|1:6|3:9|1:7|3:6|1:8|1:6|2:5|6:3|56:1|1:4|1:3|14:1|1:4|1:6|5:8|1:7
7:8|1:6|2:1|8:3|1:6|7:8|1:6|16:3|1:4|1:6|1:7|1:6|19:3|1:5|2:3|4:5|2:6|1:7|3:6|2:8|1:9|1:7|2:6|1:9|1:A|1:B|1:8|3:6|1:B|2:A|1:6|4:5|1:3|51:1|1:4|1:3|14:1|1:4|1:6|5:8|1:7
7:8|1:6|1:5|9:3|1:6|1:7|5:8|1:7|1:4|17:3|2:4|10:3|1:5|12:3|1:5|3:3|1:5|2:3|10:5|2:6|4:5|3:6|6:5|1:2|66:1|1:4|1:6|1:7|4:8|1:7
6:8|1:6|1:5|11:3|1:6|1:7|3:8|1:7|1:6|33:3|1:5|3:3|2:5|3:3|1:5|3:3|1:5|3:3|1:5|1:3|6:5|1:6|4:5|3:3|1:5|3:3|2:5|1:3|1:5|2:3|1:2|66:1|2:6|4:7|1:6
5:8|1:7|1:6|13:3|1:4|3:6|1:5|28:3|1:5|3:3|2:5|3:3|3:5|1:3|2:5|3:3|1:5|3:3|5:5|1:6|3:5|1:6|4:5|8:3|1:5|2:3|1:5|3:3|66:1|1:4|4:6|1:4
4:8|1:7|1:6|4:5|2:3|3:5|4:3|2:5|3:3|2:5|3:3|3:5|3:3|1:5|5:3|1:5|4:3|1:5|4:3|1:5|4:3|2:5|3:3|2:5|2:3|9:5|1:3|5:5|1:6|3:5|1:6|5:5|3:3|1:5|3:3|3:5|1:3|1:5|3:3|66:1|3:4|1:3|1:1
2:7|2:6|2:5|2:3|4:5|3:3|2:5|4:3|2:5|4:3|2:5|4:3|1:5|5:3|1:5|4:3|1:5|4:3|2:5|3:3|2:5|4:3|1:5|4:3|1:5|3:3|1:5|1:6|4:5|1:6|3:5|2:6|3:5|1:6|5:5|3:3|1:5|4:3|6:5|1:3|1:2|70:1
3:5|3:3|2:5|3:3|3:5|3:3|4:5|2:3|5:5|1:3|4:5|3:3|2:5|4:3|2:5|3:3|2:5|4:3|2:5|3:3|2:5|4:3|1:6|1:5|3:3|1:6|1:5|1:3|2:5|1:6|4:5|2:6|3:5|2:6|3:5|1:6|1:5|3:3|1:5|2:3|7:5|1:3|1:5|1:3|69:1
1:3|4:5|2:3|11:5|3:3|3:5|4:3|2:5|4:3|2:5|3:3|3:5|1:3|6:5|1:3|2:5|1:6|1:5|3:3|2:5|4:3|1:6|1:5|3:3|1:5|1:6|4:5|1:6|4:5|1:6|4:5|2:6|3:5|1:6|3:5|1:3|2:5|3:3|6:5|1:3|1:5|1:2|68:1
2:6|2:5|2:6|9:5|3:3|3:5|4:3|3:5|3:3|4:5|2:3|5:5|2:3|2:5|4:3|2:5|4:3|2:5|3:3|1:5|1:6|5:5|1:6|4:5|2:6|4:5|1:6|4:5|2:6|4:5|1:6|5:5|1:3|1:5|1:3|7:5|1:3|1:5|1:3|67:1
5:5|4:3|3:5|3:3|4:5|3:3|10:5|4:3|2:5|4:3|2:5|4:3|1:5|1:6|1:5|1:3|3:5|1:6|5:5|2:6|4:5|1:6|5:5|1:6|4:5|2:6|1:5|8:6|1:5|1:6|4:5|1:6|8:5|1:3|2:5|1:3|1:5|1:3|66:1
1:6|4:5|4:6|7:5|4:3|3:5|4:3|2:5|4:3|3:5|4:3|1:5|1:6|6:5|1:6|5:5|1:6|1:5|4:3|2:6|4:3|1:5|1:6|4:5|2:6|1:5|14:6|1:5|1:6|5:5|1:6|4:3|1:6|8:5|1:3|65:1
6:5|4:3|4:5|2:3|2:5|1:6|6:5|2:6|5:5|1:6|9:5|4:3|2:5|4:3|1:5|1:6|1:5|2:3|2:5|2:6|5:5|1:6|3:5|2:6|1:7|5:6|1:7|4:6|1:5|2:6|1:5|2:6|1:5|1:6|3:5|2:3|1:6|5:5|1:6|4:5|2:6|2:5|1:3|64:1
10:6|5:5|3:6|2:5|2:3|1:5|1:6|2:5|4:3|3:5|4:3|1:5|1:6|5:5|2:6|3:5|1:6|1:5|3:6|4:5|2:6|5:5|1:6|2:5|2:3|1:5|1:8|1:6|2:5|1:6|2:5|1:7|15:6|2:5|2:6|4:5|2:6|4:5|1:6|1:5|1:3|1:5|1:3|63:1
5:3|1:5|1:6|1:5|3:3|2:5|3:6|4:5|10:6|6:5|2:6|4:5|1:3|2:6|5:3|1:5|1:6|5:3|2:6|3:5|8:6|1:7|1:8|6:6|1:8|9:6|3:5|2:6|1:8|3:3|1:6|4:3|1:5|2:6|4:5|1:6|3:5|1:3|62:1
5:6|7:5|1:6|1:5|4:3|1:5|1:6|1:5|5:3|1:5|1:6|1:5|3:3|2:5|2:6|5:5|3:6|4:5|7:6|1:5|2:6|6:5|1:7|1:5|2:3|1:5|1:8|1:9|1:7|1:3|4:5|1:6|1:7|5:6|1:7|3:6|1:7|16:6|4:5|2:6|2:3|1:5|1:3|61:1
3:8|1:7|1:6|3:5|3:6|5:5|4:6|4:5|3:6|5:5|3:6|1:4|4:3|1:5|1:6|1:5|5:3|2:6|1:3|4:5|2:6|3:5|3:6|1:7|5:6|1:7|1:8|1:7|3:6|1:7|1:6|1:7|6:6|1:7|5:6|1:5|1:6|1:5|2:8|1:5|1:3|1:5|1:6|1:3|4:5|2:6|4:5|2:6|3:5|1:3|55:1|1:3|2:4|2:1
5:8|3:6|1:5|5:3|1:5|1:6|1:5|1:3|4:5|3:6|5:5|4:6|2:5|1:6|1:5|3:6|6:5|1:7|1:6|6:5|1:7|1:6|5:5|2:6|3:3|1:5|1:A|1:B|1:8|2:5|4:6|1:8|3:6|2:7|1:6|1:8|6:7|1:8|2:6|1:7|3:6|1:7|6:6|1:7|1:6|4:5|2:6|1:5|1:3|1:5|1:3|8:1|3:2|6:1|3:2|32:1|1:3|5:6|1:4
6:8|1:6|5:5|3:6|5:5|1:6|3:7|1:6|1:4|3:3|2:6|1:4|1:2|4:3|1:5|1:6|1:5|1:3|5:5|1:7|1:6|2:5|4:6|1:7|7:6|1:8|6:6|1:8|1:7|6:6|1:8|5:6|1:5|1:7|2:6|2:5|1:6|1:3|2:6|1:5|1:C|1:B|1:6|1:5|1:6|1:7|5:5|1:6|1:7|5:6|1:7|4:6|1:3|7:1|3:2|6:1|3:2|32:1|2:6|4:7|1:6
6:8|1:7|6:6|1:5|5:6|1:7|5:8|1:6|1:5|3:6|6:5|2:6|5:5|1:3|1:5|1:6|1:5|6:3|1:6|1:5|5:3|1:5|1:7|1:6|3:5|1:8|1:B|1:9|1:8|3:6|1:7|2:6|1:7|1:9|6:7|2:8|3:7|3:6|1:8|1:6|2:7|2:6|1:5|1:7|1:6|5:5|1:7|1:6|5:5|1:7|1:5|2:3|1:5|1:3|6:1|3:2|6:1|3:2|31:1|1:4|1:6|1:7|4:8|1:7
7:8|3:6|1:5|5:3|1:5|2:6|7:8|3:6|4:5|2:6|1:7|1:6|6:5|1:6|1:7|1:6|5:5|1:6|1:7|1:6|6:5|1:6|1:7|4:5|1:8|1:B|1:9|1:8|3:5|2:6|1:5|1:7|1:8|6:6|1:8|1:7|3:6|1:7|2:6|1:8|1:6|1:7|2:9|3:6|1:8|6:6|1:8|6:6|1:7|5:6|1:7|9:6|3:5|3:3|1:2|2:1|1:2|12:1|2:4|14:1|1:4|1:6|5:8|1:7
7:8|1:7|11:6|7:8|1:6|6:3|2:6|1:5|6:3|1:6|2:7|1:8|1:6|4:5|1:7|8:6|1:9|7:6|1:8|1:7|6:6|2:8|3:7|3:6|2:8|5:6|1:5|1:7|1:6|1:5|1:B|1:C|1:9|2:3|1:7|1:5|5:3|1:6|1:7|6:6|1:7|1:6|2:5|1:6|1:8|7:7|2:8|6:7|1:6|1:3|1:2|13:1|1:4|1:3|14:1|1:4|1:6|5:8|1:7
7:8|6:6|2:7|4:6|7:8|1:6|5:5|2:6|6:5|1:3|1:6|1:7|1:5|2:6|1:4|3:3|1:7|1:6|7:3|1:8|1:6|2:3|2:5|1:B|1:C|1:B|1:8|3:6|1:8|3:7|1:9|7:7|2:9|6:7|2:8|6:6|2:7|4:6|2:5|1:7|7:6|1:8|1:5|1:3|1:5|2:6|2:5|9:6|4:7|1:6|1:3|29:1|1:4|1:6|1:7|4:8|1:7
6:8|1:7|1:4|3:3|1:6|1:7|1:6|4:5|2:6|1:8|2:7|2:8|6:6|1:8|4:6|1:5|1:6|2:5|2:7|7:6|2:7|6:6|1:5|1:7|1:8|4:6|1:8|3:B|1:6|3:5|2:6|1:5|1:6|1:9|7:6|1:8|1:7|4:6|1:7|2:6|1:8|1:6|1:9|2:C|1:9|2:6|1:9|7:6|1:9|7:6|1:8|4:6|9:5|2:3|2:5|1:3|2:5|2:3|1:2|28:1|1:4|1:6|4:7|1:6
6:8|1:6|2:5|1:6|1:7|1:6|1:5|6:3|1:6|2:7|1:8|1:7|1:6|1:4|3:3|1:6|1:7|1:5|1:3|5:5|1:6|1:8|8:6|1:7|1:8|8:6|1:9|8:7|1:9|1:6|7:7|1:9|4:7|1:6|2:7|1:9|1:8|7:6|1:9|2:6|3:C|1:6|1:3|2:6|6:3|1:6|1:8|2:5|5:6|1:7|4:6|1:5|2:3|2:5|2:3|2:5|2:3|7:5|1:2|26:1|2:2|1:4|4:6|1:7
5:8|3:6|1:7|9:6|1:8|1:7|1:6|6:5|1:6|1:8|1:7|3:5|4:3|1:6|1:8|1:6|7:3|1:6|1:8|4:3|4:5|1:9|5:6|1:9|2:C|1:9|1:8|1:6|2:7|1:9|3:8|2:9|1:7|8:8|6:7|1:6|1:9|1:7|1:6|4:7|2:6|1:8|7:6|1:8|1:7|6:6|1:8|1:6|2:3|1:5|1:6|1:5|2:3|1:5|1:6|7:5|1:6|6:5|22:1|1:2|1:3|2:5|2:6|2:7|3:8
3:8|2:7|1:6|4:7|6:6|2:9|8:6|1:7|1:9|9:6|1:9|3:6|2:5|1:6|2:5|1:6|1:9|1:6|6:5|1:3|2:8|4:3|1:7|1:C|1:D|1:C|1:9|1:5|1:3|1:5|1:6|1:8|3:6|1:9|1:8|1:7|1:6|3:7|1:8|1:7|1:9|1:8|4:7|1:8|1:7|1:6|2:8|1:7|3:9|1:8|2:7|1:8|1:7|7:6|1:9|7:6|2:7|4:6|2:5|1:3|3:5|1:3|4:5|1:3|2:5|2:3|2:5|2:3|11:1|1:2|3:1|1:2|1:3|1:5|3:6|2:7|8:8
11:7|4:6|1:9|1:7|8:6|2:9|8:6|1:7|1:9|8:6|1:7|1:9|8:6|1:7|1:9|5:6|1:7|2:8|2:9|3:6|2:7|2:6|1:7|1:9|8:6|1:8|1:9|4:6|1:7|1:6|1:5|1:6|1:9|1:5|1:9|2:E|1:D|1:9|1:3|1:6|1:8|4:5|3:6|1:7|1:9|7:7|1:9|1:7|4:6|2:5|1:3|1:5|1:6|8:5|1:6|2:5|2:6|2:5|8:1|2:3|1:5|3:6|4:7|12:8
1:9|15:7|3:6|2:5|2:3|1:6|1:8|1:6|8:3|1:8|1:9|8:6|1:7|1:9|6:6|3:7|1:9|1:7|8:6|1:9|9:7|1:9|1:7|7:8|2:9|1:7|1:8|4:7|2:6|1:9|1:6|1:7|4:C|1:6|1:5|1:9|1:6|3:5|4:3|1:9|1:7|6:3|1:5|1:8|1:6|2:3|1:5|1:6|4:5|1:6|2:5|1:3|2:5|2:3|3:5|1:3|4:5|1:3|1:4|1:5|4:6|7:7|1:8|2:7|12:8
2:E|1:D|1:C|2:9|1:8|14:7|2:6|1:8|1:6|3:5|4:3|1:5|1:9|1:8|8:3|1:6|1:9|1:6|8:3|1:8|1:7|3:5|2:6|3:D|2:9|3:7|1:8|1:9|3:8|2:9|8:8|2:9|1:7|3:8|4:7|1:9|1:8|6:7|1:6|1:7|1:9|6:7|2:6|1:9|5:7|2:6|1:7|1:9|1:6|2:5|2:6|4:5|1:6|7:5|5:6|9:7|2:8|4:7|3:8|3:9|1:C|2:E|1:9|6:8
6:F|2:E|1:D|1:C|2:9|1:8|14:7|5:6|2:8|3:6|5:5|1:6|1:9|1:7|1:5|1:3|1:5|5:3|1:6|1:9|1:5|4:3|1:C|2:E|1:D|1:9|1:7|3:5|1:7|1:9|1:6|1:7|1:6|2:9|1:7|2:6|1:8|1:7|1:8|2:7|2:9|5:8|1:9|1:7|1:8|2:9|1:8|4:9|2:8|1:7|1:9|5:8|3:7|1:8|1:9|8:6|1:9|5:6|3:5|5:6|7:7|2:8|6:7|1:8|1:7|3:8|2:9|1:C|1:D|3:E|5:F|1:E|2:9|4:8
1:E|11:F|1:E|1:D|1:C|2:9|1:8|15:7|2:6|1:7|6:6|2:7|9:6|1:9|1:7|4:6|1:7|1:B|3:C|1:9|4:6|1:9|1:8|3:6|1:9|2:8|1:9|1:8|1:9|1:8|1:9|1:8|1:7|2:9|3:6|1:7|1:6|1:9|2:5|1:6|1:9|1:5|1:7|4:E|1:C|1:5|1:7|1:9|8:6|1:9|5:8|1:7|2:8|2:9|1:6|19:7|6:8|2:9|1:C|1:D|3:E|10:F|1:E|1:F|1:D|1:B|2:9|2:8
2:C|2:D|3:E|11:F|1:E|1:9|33:7|1:8|1:6|1:7|1:6|3:7|3:6|2:9|1:7|8:8|1:C|8:8|3:9|1:8|4:7|1:9|3:6|1:9|1:6|1:5|1:D|4:E|1:8|1:5|1:9|1:6|2:3|3:5|2:6|1:7|1:8|2:6|23:7|2:8|2:9|2:C|2:D|2:E|11:F|6:E|1:D|1:C|1:E|1:D|1:B|3:9
2:8|1:A|2:B|2:C|3:D|4:E|3:F|1:D|1:8|9:7|1:9|1:C|3:9|1:8|39:7|2:8|4:7|4:8|1:7|2:8|4:7|1:8|2:7|2:8|1:9|1:8|1:7|2:8|3:9|1:8|1:6|19:7|2:8|7:7|1:8|3:9|1:C|2:D|4:E|11:F|5:E|4:D|2:C|1:B|3:9|2:B|2:D|2:9
3:5|3:6|2:8|1:A|2:B|2:C|3:D|1:9|10:7|1:9|1:E|4:F|4:E|2:D|2:C|3:9|2:8|48:7|1:8|8:7|1:9|19:7|1:8|5:9|2:D|4:E|14:F|4:E|4:D|2:C|2:B|1:9|1:8|3:6|4:5|1:7|1:9|1:A|1:B|1:D|1:C
2:7|2:6|5:5|2:6|1:7|1:8|2:9|11:7|1:8|1:C|17:F|4:E|2:D|2:C|5:9|4:8|10:7|1:9|21:7|1:8|6:7|2:8|1:9|6:7|2:8|4:9|3:C|2:D|4:E|17:F|5:E|3:D|2:C|2:B|1:9|1:8|1:7|2:6|12:5|1:6|1:8|1:9|1:A|1:C
4:8|1:7|1:6|7:5|1:6|11:7|2:9|2:E|1:D|7:E|24:F|6:E|3:D|4:C|21:9|6:7|3:8|1:C|3:D|4:E|25:F|3:E|4:D|2:C|1:B|1:9|1:8|1:7|2:6|14:5|2:6|1:7|3:9|2:8|2:9
5:7|1:8|2:6|4:5|1:6|11:7|1:9|1:B|1:E|1:D|1:9|3:C|1:B|4:C|5:D|6:E|46:F|1:E|9:7|1:C|17:F|8:E|8:D|1:9|1:C|1:B|1:9|1:8|1:7|1:6|15:5|1:6|1:7|1:8|1:9|2:C|3:9|1:8|5:7|1:6
5:8|1:7|1:8|1:9|1:C|1:9|1:6|10:7|2:8|1:7|1:8|2:C|1:9|1:7|1:5|4:6|1:7|2:8|1:9|2:A|4:B|4:C|5:D|5:E|36:F|1:E|9:7|1:9|4:F|6:E|8:D|4:C|5:B|4:9|2:8|1:9|1:8|1:6|12:5|2:6|1:8|3:9|1:C|3:9|1:7|2:6|3:5|1:6|1:7|3:8|2:7
7:8|2:6|10:7|3:8|2:7|1:6|2:8|1:7|9:5|1:3|3:5|2:6|1:8|1:A|1:7|2:8|1:9|1:A|4:B|4:C|2:D|1:C|24:D|10:E|1:8|8:7|1:8|1:D|1:C|4:D|4:C|2:B|3:9|1:8|1:A|4:B|1:A|1:6|11:5|1:8|1:7|1:6|4:5|3:6|1:8|6:9|1:8|1:7|1:6|10:5|1:6|1:7|4:8|1:7
7:8|1:6|11:7|1:8|3:7|1:6|2:7|1:8|1:7|3:6|3:5|2:3|1:5|2:3|1:4|1:5|1:3|1:5|1:8|2:7|1:6|2:5|2:6|2:A|1:7|2:8|2:A|2:B|1:9|1:C|1:B|2:A|25:B|3:C|1:B|1:D|1:8|8:7|1:8|3:9|3:A|1:7|10:6|5:A|1:8|1:3|10:5|1:6|1:8|2:7|2:9|2:C|3:9|1:8|2:6|16:5|1:6|1:7|4:8|1:7
7:8|15:7|1:6|3:7|1:8|3:9|2:C|5:9|1:8|1:7|2:6|2:5|1:8|2:7|1:6|3:5|1:6|1:A|1:7|2:6|3:7|3:8|1:9|1:8|3:7|26:A|2:9|1:C|4:8|2:7|5:8|1:9|2:8|2:A|11:6|1:8|4:A|1:8|2:6|1:7|1:8|3:9|6:C|1:9|1:7|1:8|2:6|23:5|1:6|2:7|2:8|2:7
12:8|6:7|1:8|1:7|2:6|2:7|1:8|1:7|1:6|3:5|1:4|3:5|2:6|1:7|1:8|2:9|3:C|6:9|1:8|1:7|1:A|1:7|2:6|2:7|1:A|2:7|2:8|3:6|1:8|2:A|1:8|5:A|2:8|15:A|1:8|1:7|1:8|1:B|1:9|8:7|2:8|1:9|1:8|1:7|2:A|5:6|1:7|2:8|4:9|3:C|3:D|1:C|2:9|1:8|3:6|6:5|1:8|1:7|1:6|23:5|2:6|4:7|1:8|1:9
1:6|1:7|5:8|6:7|2:8|5:9|3:7|1:8|1:7|1:6|13:5|1:6|2:8|4:6|1:7|1:8|1:9|6:C|4:9|1:8|13:9|18:A|3:8|1:B|1:9|2:7|1:8|7:7|1:8|2:9|8:C|3:9|1:8|2:7|1:6|1:8|5:A|1:6|12:5|2:7|1:6|16:5|3:6|1:8|2:9|2:C|2:9|2:8|1:7|1:6
2:6|4:7|3:8|5:7|2:8|2:9|1:C|1:D|1:9|1:8|1:7|2:6|10:5|1:3|2:5|1:6|2:8|1:6|3:5|3:6|1:7|1:A|1:8|1:7|1:6|3:7|1:8|1:A|1:8|5:9|1:B|15:C|1:D|1:C|10:D|1:C|2:9|1:A|9:7|2:8|1:9|1:8|1:9|1:A|1:B|1:8|11:6|1:7|5:A|1:9|13:5|1:8|1:7|1:6|9:5|2:6|1:7|1:8|2:9|2:C|3:9|1:8|1:7|7:6
1:8|4:7|4:8|5:7|1:8|1:9|1:A|1:D|1:E|1:9|1:8|1:6|15:5|1:6|1:A|1:8|1:6|1:5|6:6|1:A|1:8|3:6|1:7|1:6|1:8|2:A|1:7|1:B|1:7|3:6|2:A|1:8|25:A|2:8|1:9|1:B|3:8|2:7|6:8|2:9|1:7|3:A|12:6|3:A|2:B|1:A|1:6|13:5|1:8|1:7|1:6|2:5|2:6|1:7|2:9|3:C|3:9|1:7|2:6|2:5|10:6
4:7|10:8|1:9|1:B|2:D|1:9|2:C|2:9|2:8|1:7|2:6|9:5|1:8|1:A|1:7|7:6|1:8|1:A|1:7|2:6|2:7|1:8|2:A|2:8|1:9|1:7|2:6|1:7|24:A|1:B|3:A|3:8|1:B|5:8|1:7|6:8|1:9|2:8|1:A|1:B|1:7|11:6|1:7|6:A|1:6|8:5|3:6|1:7|1:8|3:9|3:C|2:9|1:7|2:6|9:5|10:6
13:8|1:A|1:B|2:D|2:9|2:6|1:7|1:8|3:9|3:C|5:9|2:8|1:7|2:8|8:6|1:A|1:8|3:6|2:8|3:A|1:7|1:9|2:7|1:6|1:7|31:A|1:8|1:B|3:9|1:8|1:9|7:8|1:9|2:8|2:A|1:9|12:6|4:A|2:9|2:8|6:9|2:C|6:9|1:8|1:7|1:6|14:5|11:6
11:8|1:9|1:A|1:B|1:E|1:D|2:9|1:6|10:5|3:6|1:7|1:8|1:9|7:C|6:9|1:8|1:7|1:6|1:7|2:8|2:A|3:8|4:7|23:A|2:B|5:A|2:8|1:B|1:9|11:8|2:9|2:8|2:A|4:7|3:8|4:9|4:C|4:D|1:C|1:9|1:8|1:7|3:6|8:5|2:8|1:6|11:5|14:6
10:8|1:9|2:B|1:D|1:C|2:9|1:6|16:5|1:6|2:A|5:6|2:7|1:8|1:B|5:C|2:D|3:C|13:9|24:A|2:8|1:B|1:A|12:8|1:C|1:9|2:C|2:D|5:C|3:9|2:8|1:7|2:6|1:8|5:A|1:9|14:5|2:8|1:6|10:5|14:6
9:8|1:9|1:B|1:C|1:E|1:C|2:9|1:6|17:5|1:8|1:A|1:8|8:6|2:A|2:8|1:7|1:8|4:A|1:9|1:8|1:C|2:9|8:C|25:D|1:E|2:9|1:B|12:8|3:9|1:C|1:A|1:B|1:8|3:7|9:6|1:8|6:A|15:5|2:8|1:6|7:5|11:6|1:7|2:9|1:C|1:D
8:8|1:9|1:B|1:C|1:E|1:C|2:9|1:6|17:5|1:8|1:A|1:8|8:6|1:9|2:A|1:8|2:7|5:A|1:8|1:9|2:7|1:8|20:A|2:B|1:A|1:B|4:A|1:B|4:A|1:B|1:A|1:9|1:B|12:8|3:9|2:A|1:B|1:9|4:7|8:6|1:7|6:A|1:8|15:5|2:8|1:6|2:5|1:6|1:5|6:6|1:7|2:9|3:C|1:D|3:9|1:7|1:6
7:8|2:A|1:D|1:E|1:C|2:9|1:6|17:5|1:6|2:A|8:6|1:7|2:A|3:7|1:8|5:A|2:8|2:7|1:8|20:A|2:B|11:A|2:B|1:9|1:C|1:9|12:8|1:C|1:9|1:8|2:A|1:B|4:7|9:6|1:8|6:A|1:7|14:5|1:6|1:8|1:7|3:6|1:7|1:8|1:9|5:C|2:9|1:8|1:7|7:6
5:8|1:9|2:A|1:D|1:E|1:B|1:9|2:D|1:C|4:9|1:7|5:6|7:5|1:7|2:A|8:6|2:A|1:8|3:7|5:A|1:8|1:9|1:8|2:7|1:8|20:A|2:B|3:A|1:B|7:A|2:B|1:8|1:C|1:9|12:8|2:9|1:8|2:A|1:B|1:8|7:7|5:6|1:7|7:A|1:6|5:5|6:6|1:8|3:9|1:C|1:9|1:8|1:D|2:C|1:9|1:8|1:7|14:6
4:8|1:9|1:B|1:A|1:D|1:E|1:B|2:9|2:6|1:7|1:8|2:9|3:C|3:D|1:C|3:9|1:8|1:7|2:6|1:7|2:8|8:6|2:A|4:7|5:A|1:7|1:9|1:8|2:7|1:8|17:A|1:B|1:A|3:B|5:A|2:B|4:A|2:B|1:8|1:B|1:A|4:9|2:8|5:9|1:8|1:9|1:C|1:9|2:A|1:B|1:A|9:7|4:6|1:8|2:A|3:9|1:8|2:7|1:8|3:9|1:C|3:D|3:C|3:9|1:8|1:9|1:8|1:7|19:6
3:8|1:9|2:A|2:D|1:B|2:9|9:6|1:5|4:6|1:7|3:9|1:C|1:D|1:E|2:D|2:C|3:9|2:8|2:7|2:8|3:7|1:8|4:A|2:8|1:A|1:8|2:7|17:A|2:B|1:A|3:B|5:A|3:B|2:A|1:B|1:A|1:B|1:8|2:B|13:8|1:C|1:9|1:8|2:A|1:B|1:8|6:7|2:8|3:9|3:C|2:D|4:E|1:D|2:9|1:8|1:7|12:6|1:9|1:8|1:7|18:6
2:8|1:9|2:B|2:E|1:B|2:9|5:6|4:5|3:6|1:5|1:6|4:5|2:6|2:A|1:8|1:6|1:7|2:8|3:9|1:C|1:D|1:E|2:D|3:C|5:9|4:8|2:7|1:8|2:A|1:8|33:A|2:B|13:8|6:9|1:C|2:D|1:C|4:D|3:C|3:9|1:8|1:9|1:A|5:B|1:A|1:6|1:5|14:6|2:8|1:7|17:6
2:8|1:9|1:B|1:E|1:D|1:B|2:9|11:6|1:5|5:6|1:5|1:6|1:7|2:A|1:8|8:6|1:8|2:A|4:8|2:B|1:C|2:D|1:C|1:8|33:D|8:C|2:9|1:C|1:9|13:8|1:C|1:9|3:C|1:D|1:B|1:9|5:8|8:7|2:A|5:B|1:8|8:6|1:5|7:6|2:8|1:7|16:6
3:6|1:8|1:C|1:B|1:9|1:8|20:6|2:A|1:8|8:6|1:7|2:A|1:8|2:7|1:8|6:A|1:8|1:9|1:A|3:8|8:A|6:B|1:C|2:B|21:C|1:A|1:C|1:9|13:8|2:9|1:8|2:A|2:B|5:8|9:7|1:8|1:B|1:A|5:B|1:7|16:6|2:8|1:7|15:6
2:6|1:4|1:6|1:8|1:9|1:8|19:6|1:7|2:A|1:8|9:6|3:A|2:8|1:A|1:8|6:A|1:8|1:9|2:8|11:A|4:B|3:A|22:B|1:A|1:C|1:A|1:8|1:9|12:8|1:C|1:9|3:A|1:B|1:A|5:8|1:7|1:8|7:7|1:8|7:B|1:7|16:6|2:9|1:8|10:6|4:7
1:6|1:4|3:6|1:8|16:6|1:7|3:6|2:A|1:8|8:6|1:7|1:8|2:A|4:8|6:A|1:8|1:9|1:B|2:A|1:8|17:A|16:B|1:A|5:B|1:9|1:C|1:B|1:8|1:9|7:8|2:9|3:8|1:C|1:9|3:A|2:B|7:8|8:7|1:9|6:B|1:8|17:6|1:8|1:9|1:8|4:6|2:7|5:8|1:9|1:D
2:4|2:6|2:7|15:6|1:7|1:8|1:7|1:6|1:8|2:A|1:7|6:6|1:7|1:6|1:7|3:A|4:8|6:A|1:8|1:9|1:A|2:8|13:A|1:B|4:A|16:B|2:A|4:B|1:8|1:C|1:B|1:9|3:8|1:9|2:8|1:9|1:8|4:9|1:8|3:9|1:B|1:A|2:B|10:8|5:7|1:8|3:B|1:A|2:B|1:9|18:6|1:8|4:9|2:C|1:D|1:E|1:D|2:9|2:8|1:7
5:6|1:9|2:D|1:C|4:9|1:8|1:7|7:6|1:7|1:6|1:7|2:A|1:8|6:6|3:7|3:A|4:8|6:A|2:8|1:C|3:8|13:A|22:B|2:A|3:B|1:9|1:B|1:C|1:9|8:8|6:9|1:C|2:9|1:B|1:A|1:C|1:A|9:8|6:7|1:A|5:B|1:9|8:6|1:7|1:8|4:9|2:C|4:D|1:C|1:9|1:C|2:9|1:8|1:7|6:6
2:6|4:7|2:8|3:9|1:C|7:D|1:C|4:9|3:8|2:7|4:6|4:7|3:A|4:8|6:A|1:8|1:9|1:A|3:8|13:A|2:B|2:A|18:B|2:A|3:B|1:A|1:9|1:C|15:9|1:C|2:9|2:A|1:C|1:A|10:8|5:7|1:8|1:9|3:8|5:9|1:C|6:D|2:C|3:9|1:8|2:7|2:6|2:9|1:8|1:7|9:6
1:6|1:7|1:8|1:7|13:6|1:7|1:8|3:9|8:D|2:C|3:9|10:8|4:A|1:8|2:9|1:A|3:8|13:A|22:B|2:A|4:B|1:A|1:D|1:A|3:8|2:9|4:8|6:9|1:C|1:9|2:A|1:B|1:A|8:8|3:9|3:C|5:D|1:E|4:D|1:C|1:9|1:7|16:6|1:8|1:9|1:8|9:6
2:7|20:6|3:A|3:7|2:8|3:9|2:C|1:D|2:E|3:D|3:C|7:9|5:8|20:A|5:B|2:A|1:B|4:A|3:B|2:A|4:B|1:A|1:D|1:B|1:8|6:9|1:8|7:9|1:C|2:9|4:C|4:D|2:E|2:D|2:C|4:9|4:8|7:A|18:6|1:8|1:9|1:8|8:6
21:6|1:7|2:A|1:8|2:6|7:7|1:8|7:A|2:C|2:D|2:E|1:C|1:9|26:D|21:C|1:B|1:D|1:C|14:9|1:8|1:9|1:C|1:9|3:D|2:C|4:A|7:8|1:7|3:8|2:7|1:9|6:A|1:8|18:6|1:8|1:9|1:8|1:7|6:6
21:6|1:8|2:A|2:7|1:6|7:7|1:8|2:A|5:8|6:A|1:8|1:9|1:D|4:A|2:B|6:C|7:D|2:C|22:D|3:E|1:9|2:C|16:9|1:D|1:9|4:A|1:B|1:A|15:8|1:7|1:8|7:A|1:7|18:6|1:8|1:9|1:8|1:7|5:6
21:6|3:A|1:7|1:6|8:7|3:A|4:8|7:A|2:9|1:A|4:8|2:A|1:B|4:A|5:B|1:A|1:B|3:A|21:B|4:C|1:A|1:B|1:C|16:9|1:C|2:9|3:A|1:B|1:A|17:8|4:A|1:B|3:A|19:6|1:8|2:9|1:7|4:6
20:6|1:8|2:A|10:7|1:8|3:A|4:8|6:A|2:8|1:C|1:A|3:8|7:A|1:B|5:A|29:B|1:C|1:B|1:A|1:D|1:A|16:9|1:C|1:9|4:A|1:B|1:A|17:8|1:A|1:B|6:A|19:6|1:8|2:9|2:7|2:6
19:6|1:7|3:A|10:7|3:A|5:8|6:A|2:9|1:C|4:8|5:A|2:B|3:A|29:B|4:C|1:B|1:A|1:D|1:B|16:9|1:D|1:9|1:8|3:A|1:B|1:A|17:8|8:A|1:8|19:6|1:8|2:9|3:7
19:6|1:8|2:A|1:8|9:7|1:8|3:A|4:8|6:A|2:8|1:B|1:A|4:8|2:A|1:B|1:A|35:B|5:C|1:A|1:D|1:B|19:9|4:A|1:B|1:A|16:8|9:A|1:7|19:6|3:9|2:7
19:6|3:A|10:7|3:A|5:8|6:A|1:8|1:9|1:B|1:A|3:8|3:A|1:B|2:A|1:B|1:A|33:B|1:C|1:B|2:C|1:A|1:D|1:C|17:9|1:D|1:9|4:A|1:B|1:A|17:8|8:A|1:9|19:6|1:7|4:9
3:7|15:6|1:7|3:A|10:7|3:A|4:8|6:A|1:9|1:8|1:9|1:A|4:8|2:A|1:B|3:A|29:B|2:C|4:B|2:C|1:B|1:C|1:A|2:C|17:9|1:C|2:9|4:A|1:B|1:A|16:8|3:A|1:B|1:A|1:B|3:A|1:7|7:6|1:7|5:8|4:9|2:C|3:D|1:9
2:D|1:C|5:9|4:8|1:7|5:6|1:7|2:A|1:8|9:7|1:8|3:A|3:8|7:A|2:8|1:B|1:A|2:8|8:A|2:B|2:A|5:B|3:A|23:B|2:C|1:B|1:C|1:A|1:B|1:C|1:B|16:9|1:B|1:C|1:9|1:A|1:B|2:A|1:B|1:A|17:8|5:A|3:9|3:8|5:9|1:C|2:D|6:E|1:D|2:C|3:9|1:C
2:9|2:C|2:D|6:E|1:D|3:C|6:9|2:8|7:7|3:A|3:8|8:A|2:9|2:A|1:8|8:A|3:B|2:A|2:B|1:A|2:B|3:A|23:B|4:C|1:A|1:B|1:D|1:B|17:9|1:D|2:9|3:A|2:B|1:A|13:8|7:9|2:C|2:D|5:E|2:D|1:C|4:9|2:8|9:7|1:9
1:6|3:7|1:6|5:7|1:8|4:9|1:C|7:E|3:D|2:C|6:9|3:8|7:A|1:8|1:9|1:B|7:A|1:B|2:A|4:B|1:A|23:B|1:C|1:B|3:C|4:B|4:C|2:B|1:D|1:B|17:9|1:C|2:9|6:A|7:9|3:C|2:D|6:E|6:D|4:C|1:9|2:7|2:6|2:7|7:6|4:7|1:6|1:7
1:7|14:6|1:9|2:B|1:9|2:8|2:A|2:9|1:B|1:C|2:D|6:E|3:D|3:C|6:9|7:8|5:9|7:A|31:B|1:C|1:9|1:A|1:D|1:B|18:9|1:D|2:9|3:C|3:D|6:E|2:D|2:C|1:B|6:A|1:8|2:A|8:B|13:6|1:7|1:6|3:7|1:6
2:7|12:6|1:8|2:B|1:A|10:8|1:A|2:B|4:A|1:B|3:D|4:E|2:9|1:D|10:E|14:D|17:C|1:D|4:C|2:D|3:C|1:D|1:C|1:B|1:D|1:C|18:9|1:D|2:9|2:E|4:D|1:B|10:A|1:8|3:A|3:8|3:A|1:B|1:A|5:B|1:8|7:6|1:7|1:6|1:7|3:6|5:7
5:7|8:6|1:8|2:B|1:A|11:8|2:B|7:A|6:B|2:9|1:D|1:B|4:A|7:C|20:D|21:E|1:B|1:C|1:D|1:B|18:9|1:C|1:9|1:A|5:B|11:A|2:8|1:A|5:8|2:A|2:B|1:A|5:B|1:7|8:6|9:7
2:6|5:7|1:6|1:7|2:6|2:7|2:B|1:A|11:8|1:A|1:B|10:A|3:B|3:9|1:B|11:A|3:B|1:A|28:B|2:C|3:B|4:C|1:D|1:B|1:C|1:D|1:B|18:9|1:E|2:9|1:A|4:B|13:A|3:8|1:A|2:8|3:A|1:B|1:A|5:B|1:8|1:7|2:6|3:7|1:6|10:7
2:7|1:6|6:7|2:6|1:7|1:A|2:B|1:A|10:8|1:A|2:B|6:A|2:B|1:A|4:B|2:8|1:C|11:A|2:B|3:A|5:B|4:A|26:B|2:C|1:D|2:B|1:D|1:C|18:9|1:C|2:9|1:A|5:B|14:A|1:8|2:A|2:8|3:A|7:B|2:7|1:6|14:7
11:7|1:9|2:B|1:A|11:8|1:A|1:B|7:A|1:B|2:A|3:B|1:A|2:9|1:B|9:A|3:B|7:A|2:B|4:A|27:B|1:C|1:D|2:B|1:E|1:C|19:9|1:D|2:9|1:A|4:B|22:A|6:B|1:C|1:B|16:7
10:7|1:8|2:B|1:A|11:8|1:A|2:B|6:A|2:B|1:A|2:B|1:A|1:B|1:8|1:9|1:C|1:B|7:A|3:B|1:A|1:B|3:A|2:B|2:A|2:B|1:A|30:B|2:C|2:B|1:E|1:C|19:9|1:E|2:9|1:A|5:B|20:A|2:B|1:A|4:B|2:C|1:A|15:7
10:7|3:B|1:A|10:8|1:A|2:B|9:A|2:B|1:A|2:B|2:9|1:C|8:A|2:B|2:A|1:B|1:A|4:B|2:A|30:B|5:C|2:B|1:D|1:C|1:A|18:9|2:C|1:9|1:A|5:B|21:A|2:B|1:A|3:B|3:C|1:8|14:7
9:7|1:A|2:B|1:A|10:8|2:A|2:B|6:A|1:B|1:A|2:B|1:A|2:B|3:9|1:B|7:A|3:B|1:A|39:B|6:C|1:B|1:C|1:D|1:B|19:9|1:E|2:9|4:B|1:C|1:B|21:A|2:B|1:A|4:B|1:C|1:B|14:7
8:7|1:9|3:B|8:8|1:A|1:8|2:A|2:B|8:A|5:B|1:C|1:9|1:8|1:C|1:B|6:A|3:B|1:A|40:B|5:C|1:D|1:A|1:C|1:D|1:C|19:9|1:D|2:9|5:B|1:C|22:A|1:C|1:B|1:A|1:C|1:B|3:C|1:B|13:7
7:7|1:8|3:B|2:A|5:8|2:A|1:8|2:A|3:B|6:A|6:B|1:C|3:9|1:C|7:A|40:B|1:C|4:B|4:C|1:D|1:A|1:B|1:D|1:C|19:9|1:B|1:D|2:9|4:B|1:C|1:B|22:A|1:C|2:B|5:C|1:B|12:7
6:7|1:8|3:B|3:A|2:8|2:A|1:8|5:A|2:B|7:A|6:B|1:C|2:9|1:D|6:A|1:B|1:A|39:B|2:C|3:B|5:C|1:D|1:A|1:B|1:E|1:C|11:9|1:B|5:9|1:A|1:9|1:A|1:E|2:9|4:B|2:C|23:A|2:C|1:B|2:C|4:B|1:8|4:7|1:8|1:7|4:8
6:7|1:A|1:B|1:C|1:B|12:A|3:B|6:A|7:B|3:9|1:D|6:A|39:B|4:C|3:B|5:C|1:D|1:A|1:B|1:E|1:C|1:B|10:9|1:B|5:C|3:B|1:D|2:C|1:A|4:B|2:C|23:A|11:B|6:9|2:C
1:9|1:8|7:9|8:8|5:A|1:C|1:B|7:A|5:B|2:C|2:9|1:D|1:B|5:A|40:B|4:C|3:B|5:C|1:D|1:B|1:C|2:D|1:C|1:9|2:B|1:C|1:B|1:C|2:B|1:9|1:B|3:9|1:B|6:9|1:E|2:9|2:B|1:C|1:B|2:C|1:B|16:A|6:9|12:B|1:D|2:E|2:F|2:E
2:E|3:D|6:C|14:9|5:A|6:B|1:C|1:B|2:9|1:D|6:A|40:B|4:C|3:B|5:C|1:D|1:C|1:B|1:C|1:D|1:C|2:9|1:B|3:A|1:9|1:B|6:9|1:A|5:9|1:E|1:9|1:C|2:B|1:C|2:B|1:C|1:B|5:A|9:9|5:C|1:D|1:C|2:B|7:C|6:B|3:A|2:8
1:A|1:B|1:C|13:E|4:D|1:C|13:9|2:A|1:B|1:9|1:C|1:9|1:B|6:A|20:B|1:C|2:B|10:C|1:B|19:C|1:D|1:B|1:C|1:E|1:C|1:A|2:9|5:A|6:9|4:A|2:9|1:C|1:D|1:C|2:B|1:9|2:B|5:9|4:C|3:D|9:E|1:D|4:B|2:9|4:B|6:9|5:8
2:8|1:C|2:D|1:B|3:A|3:B|3:C|2:D|3:E|4:F|5:E|3:D|2:C|4:9|2:C|22:9|37:B|2:C|1:B|1:C|1:E|1:D|1:9|1:A|1:9|1:A|2:9|2:A|4:9|9:A|1:E|1:9|2:C|2:D|12:E|3:D|2:C|3:B|2:A|5:B|2:8|4:B|2:8|1:B|4:9|4:8
1:8|1:A|2:D|1:C|13:A|1:C|3:D|3:C|3:D|3:E|5:F|1:9|2:C|16:E|10:D|36:C|1:B|1:C|2:E|1:C|1:A|1:9|1:A|2:9|3:A|5:9|6:A|1:9|1:D|3:C|1:F|4:E|1:D|3:C|5:B|10:A|5:B|2:7|4:B|2:8|2:B|3:9|4:8
1:A|1:C|1:D|1:C|14:A|2:D|1:C|1:B|1:A|5:B|7:D|1:E|2:9|1:E|5:D|26:E|31:F|1:B|1:C|1:E|1:D|1:C|1:A|2:9|1:A|3:9|3:A|3:9|1:A|1:9|5:A|1:B|1:E|2:9|5:D|1:C|1:B|16:A|5:B|1:9|2:7|1:9|2:B|1:9|1:8|1:7|2:B|4:9|3:8
1:B|2:D|1:B|13:A|1:C|1:D|1:C|1:B|6:A|6:C|2:D|1:C|2:9|1:D|2:B|2:A|1:B|3:C|48:D|6:E|1:B|1:C|2:D|1:C|2:A|1:9|1:B|1:A|2:9|1:A|1:9|10:A|1:9|1:A|1:E|1:B|2:C|1:D|2:C|2:D|1:B|16:A|5:B|1:8|2:7|1:8|2:B|1:8|1:7|1:8|1:9|2:B|3:9|3:8
2:D|1:B|13:A|1:B|1:D|2:C|1:B|5:A|1:B|6:C|2:D|2:9|1:D|1:B|4:A|1:B|13:C|35:D|1:C|8:D|3:C|1:E|1:D|2:A|3:B|1:9|15:A|1:C|1:D|1:C|1:A|1:C|1:D|1:C|2:D|1:C|1:B|15:A|5:B|1:7|1:6|2:7|2:B|1:8|2:7|1:8|3:B|2:9|3:8
1:D|1:C|14:A|1:C|1:D|1:C|1:B|5:A|1:B|4:C|1:D|2:C|1:D|1:C|2:9|1:D|1:B|4:A|14:C|1:D|1:C|6:D|4:C|11:D|1:C|11:D|2:C|8:D|1:B|1:C|1:E|1:D|3:A|1:B|1:A|1:9|3:B|13:A|1:E|1:9|1:B|1:C|1:D|2:C|2:D|1:B|15:A|5:B|1:6|1:7|1:8|1:7|2:9|1:6|2:8|1:7|4:B|1:9|3:8
1:D|14:A|1:B|2:D|1:C|3:B|2:A|2:B|3:C|1:D|2:C|2:D|2:9|2:C|1:B|3:A|1:B|3:C|1:D|10:C|1:D|2:C|2:D|6:C|12:D|1:C|11:D|2:C|8:D|1:B|1:C|1:E|1:D|1:B|3:A|1:B|2:A|2:B|1:A|4:B|8:A|1:D|2:C|1:B|1:C|1:D|1:C|2:D|1:C|1:B|14:A|4:B|2:8|2:B|1:9|2:8|1:9|2:B|1:8|1:9|4:B|3:8
1:B|13:A|1:B|2:D|1:C|7:B|2:C|3:D|1:C|2:D|1:C|1:9|1:8|1:D|2:B|3:A|14:C|1:D|3:C|2:D|6:C|12:D|1:C|11:D|2:C|7:D|1:E|1:9|1:C|1:E|1:D|1:C|3:A|1:B|1:9|2:B|1:A|2:B|1:9|5:B|4:A|1:B|1:C|1:E|1:B|1:9|1:C|1:D|2:C|2:D|2:B|13:A|4:B|1:8|4:B|2:8|4:B|1:8|5:B|2:8
14:A|1:C|2:D|1:C|6:B|2:C|3:D|1:C|3:D|3:9|1:D|2:B|2:A|1:B|8:C|5:D|1:C|2:D|2:C|2:D|6:C|12:D|1:C|11:D|1:C|8:D|1:E|1:A|1:C|1:E|1:D|1:C|9:A|1:B|1:A|2:B|1:A|1:9|6:A|1:B|1:E|1:B|1:C|1:B|2:D|1:C|2:D|1:C|3:B|11:A|4:B|1:8|4:B|1:9|5:B|1:8|4:B|1:D|1:B|1:8
13:A|1:B|2:D|1:C|7:B|1:C|8:D|2:9|1:D|3:B|2:A|4:C|1:D|3:C|10:D|1:C|2:D|1:C|1:D|4:C|12:D|1:C|11:D|1:C|8:D|1:E|1:B|1:C|3:D|5:A|8:B|2:A|2:B|5:A|2:D|1:C|1:9|1:C|1:D|1:C|3:D|4:B|3:A|1:B|6:A|3:B|2:9|10:B|2:9|2:B|1:C|2:D|1:A
13:A|3:D|1:C|6:B|1:C|2:D|1:C|5:D|1:9|1:C|1:9|1:D|2:B|2:A|1:B|4:C|22:D|1:C|12:D|1:C|20:D|1:E|1:C|2:D|1:E|1:D|1:B|13:A|4:B|4:A|1:B|1:E|1:B|2:C|1:D|1:C|3:D|1:C|4:B|2:A|1:B|7:A|2:B|1:9|15:B|2:C|1:D|1:C
12:A|1:C|2:D|1:C|7:B|1:C|1:D|2:C|5:D|2:9|2:C|2:B|1:A|2:B|3:C|10:D|1:C|46:D|1:E|1:D|2:C|1:E|1:D|1:B|1:A|1:B|3:A|2:B|9:A|2:B|4:A|1:E|1:C|1:D|1:A|2:D|2:C|2:D|2:B|10:A|19:B|5:C
11:A|1:B|2:D|1:C|7:B|1:C|1:D|2:C|2:D|2:C|1:D|1:C|2:9|1:D|2:B|2:A|1:B|4:C|7:D|4:C|48:D|1:B|1:C|1:E|1:D|1:C|6:A|1:B|9:A|1:B|1:A|1:B|3:A|1:C|1:E|2:B|1:C|1:D|2:C|2:D|1:C|4:B|2:A|1:B|4:A|20:B|4:C
10:A|1:B|1:C|2:D|1:C|7:B|3:C|2:D|3:C|1:D|2:9|1:C|1:D|1:B|3:A|1:B|8:C|1:D|7:C|10:D|2:C|11:D|2:C|1:D|1:C|2:D|9:C|8:D|1:E|1:B|1:C|1:E|1:D|1:C|6:A|2:B|2:A|1:B|1:A|6:B|2:A|1:B|1:A|1:B|1:E|1:B|1:D|1:B|2:D|2:C|2:D|8:B|3:A|3:B|1:A|13:B|3:C|1:B|3:C
6:A|1:B|2:A|2:B|2:D|2:C|6:B|3:C|2:D|3:C|1:D|1:C|2:9|1:D|1:C|1:B|3:A|1:B|4:C|5:D|6:C|7:D|2:C|1:D|3:C|11:D|18:C|5:D|1:E|1:A|1:D|1:E|2:D|1:A|1:B|3:A|17:B|1:A|2:D|1:C|1:A|1:C|1:D|2:C|2:D|1:C|8:B|2:A|3:B|3:A|11:B|1:A|1:C|1:D|1:C|1:B|2:C
1:B|3:A|2:B|1:A|3:B|3:D|1:C|7:B|5:D|1:C|3:D|3:9|1:D|2:B|3:A|4:C|5:D|7:C|11:D|2:C|11:D|18:C|5:D|1:E|1:A|4:D|2:A|1:B|3:A|14:B|1:A|2:B|1:C|1:E|1:B|3:C|1:D|1:C|3:D|14:B|4:A|6:B|1:A|1:B|1:D|1:B|1:A|1:C|2:D|1:B|1:D
1:B|1:A|7:B|1:C|2:D|1:C|7:B|1:C|4:D|1:C|4:D|2:9|1:D|1:C|1:B|3:A|1:B|4:C|6:D|6:C|11:D|1:C|12:D|18:C|5:D|1:E|1:B|1:C|1:D|1:E|1:D|1:B|1:A|2:B|2:A|18:B|1:E|1:C|1:D|1:B|2:D|2:C|2:D|1:C|16:B|1:A|3:B|1:A|3:B|1:A|1:B|1:D|1:C|1:B|3:D|1:C
9:B|3:D|1:C|6:B|1:C|9:D|3:9|1:E|2:B|3:A|1:B|4:C|6:D|5:C|12:D|1:C|12:D|2:C|2:D|14:C|5:D|1:E|3:C|1:E|1:D|1:C|1:A|22:B|1:D|1:E|1:C|1:B|2:C|1:D|1:C|3:D|1:C|26:B|1:D|1:C|1:B|3:D
]] }
  },
  wallpaper_moto_anim_3 = {
    w = 176, h = 220,
    pal = {
    rgbm(1.0000, 1.0000, 1.0000, 1.00), -- 1
    rgbm(1.0000, 1.0000, 0.9686, 1.00), -- 2
    rgbm(0.9451, 0.9843, 0.9529, 1.00), -- 3
    rgbm(0.8510, 0.9255, 0.9843, 1.00), -- 4
    rgbm(0.8431, 0.9176, 0.9137, 1.00), -- 5
    rgbm(0.7059, 0.8549, 1.0000, 1.00), -- 6
    rgbm(0.7294, 0.8706, 0.9176, 1.00), -- 7
    rgbm(0.6471, 0.8431, 0.9765, 1.00), -- 8
    rgbm(0.5255, 0.8588, 0.9294, 1.00), -- 9
    rgbm(0.6118, 0.8078, 1.0000, 1.00), -- A
    rgbm(0.5804, 0.8078, 1.0000, 1.00), -- B
    rgbm(0.6510, 0.8275, 0.8314, 1.00), -- C
    rgbm(0.4078, 0.8196, 0.7882, 1.00), -- D
    rgbm(0.4039, 0.6941, 0.7412, 1.00), -- E
    rgbm(0.1098, 0.2706, 0.4118, 1.00), -- F
    },
    rle = { [[
21:4|8:3|48:4|1:C|74:F|1:E|1:D|2:F|1:C|1:5|18:3
21:4|8:3|49:4|1:E|7:F|1:E|2:C|3:5|2:C|58:F|1:E|2:F|1:C|1:5|19:3
22:4|9:3|48:4|1:E|5:F|1:C|6:5|3:C|1:E|55:F|2:E|1:F|1:C|1:7|20:3
22:4|9:3|48:4|1:C|4:F|1:C|4:5|7:C|1:E|53:F|2:E|1:F|1:E|1:7|1:5|20:3
22:4|9:3|41:4|3:7|5:4|3:F|1:C|1:4|3:5|5:C|2:5|2:C|1:E|51:F|1:E|1:D|1:F|1:E|1:7|1:5|21:3
22:4|9:3|39:4|1:7|6:C|1:7|2:4|1:E|1:F|1:E|2:4|2:5|4:C|1:3|1:5|2:3|1:5|1:3|1:C|13:F|1:E|2:C|1:E|34:F|1:D|1:E|1:F|2:7|22:3
23:4|9:3|37:4|1:7|8:C|1:7|1:4|1:C|1:F|1:C|2:4|2:5|2:C|5:5|1:3|3:5|1:E|11:F|1:C|4:3|1:5|32:F|1:D|1:E|1:F|1:C|1:7|23:3
23:4|9:3|36:4|1:7|3:C|4:4|1:5|2:C|1:7|1:C|1:F|1:C|1:4|2:5|1:C|1:E|1:C|6:5|4:C|10:F|1:C|1:5|1:3|4:5|1:C|30:F|1:E|1:D|1:F|1:E|1:7|1:5|23:3
23:4|10:3|20:4|4:7|11:4|2:C|1:7|6:4|1:7|3:C|1:F|1:C|1:4|1:5|1:C|2:E|3:C|3:5|1:C|1:E|3:C|1:E|8:F|1:E|8:5|1:E|14:F|2:E|12:F|1:E|1:D|1:F|1:E|1:7|1:5|24:3
23:4|10:3|19:4|1:7|4:C|1:7|9:4|1:7|2:C|8:4|3:C|1:F|1:C|2:4|1:C|1:E|1:C|5:5|1:C|1:F|3:C|1:5|1:C|8:F|1:C|8:5|1:C|13:F|1:E|2:C|1:E|11:F|1:D|1:E|1:F|1:7|1:5|25:3
24:4|9:3|19:4|1:7|1:C|1:7|1:4|2:C|9:4|1:7|1:C|1:7|8:4|1:5|1:C|1:E|1:F|1:E|2:4|1:C|1:E|2:C|3:5|1:E|4:C|2:5|1:C|1:E|6:F|1:E|1:C|8:5|1:C|1:E|11:F|1:E|1:C|2:5|1:C|1:E|9:F|2:E|1:F|1:C|1:5|26:3
24:4|9:3|19:4|1:7|1:C|2:4|2:C|9:4|1:7|1:C|1:7|8:4|1:7|1:C|1:E|2:F|2:7|1:C|1:E|1:C|2:5|6:C|3:5|1:C|1:E|6:F|1:E|1:C|8:5|1:C|1:E|11:F|1:E|1:C|1:5|1:7|1:C|1:D|1:E|7:F|1:E|1:D|1:F|1:E|1:5|27:3
24:4|9:3|19:4|1:7|2:C|1:7|2:C|9:4|1:7|2:C|8:4|2:C|3:F|1:E|1:4|1:C|1:E|1:C|1:5|6:C|4:5|1:C|1:E|6:F|1:E|1:C|8:5|1:C|1:E|10:F|2:E|1:C|2:7|1:C|1:E|8:F|1:D|1:F|1:E|2:5|27:3
24:4|9:3|20:4|1:7|3:C|1:7|10:4|2:C|1:7|7:4|1:C|1:E|4:F|1:E|1:C|1:E|1:C|1:5|5:C|1:5|1:3|2:5|2:C|1:E|7:F|1:C|8:5|1:C|5:F|2:E|3:F|2:E|1:F|1:E|2:C|1:E|8:F|1:D|1:E|1:F|2:5|28:3
1:4|2:7|22:4|8:3|21:4|2:7|12:4|1:7|2:C|6:4|1:C|1:E|6:F|1:E|6:C|1:5|2:3|3:5|1:C|1:E|8:F|1:E|1:C|3:5|1:3|2:5|1:C|1:E|3:F|3:E|3:F|1:E|14:F|1:E|1:D|1:F|1:C|1:5|29:3
2:4|2:7|30:4|3:6|2:4|11:6|19:4|3:C|4:7|2:C|10:F|1:E|1:C|2:5|2:3|3:5|2:C|10:F|1:E|1:C|3:5|1:7|1:C|1:D|1:E|2:F|4:E|12:F|2:E|3:F|1:E|1:D|1:F|1:E|1:5|30:3
3:4|2:7|13:4|1:7|5:6|4:4|10:6|2:4|11:6|18:4|2:7|6:C|13:F|1:E|1:C|1:5|4:C|1:E|12:F|1:E|3:C|1:9|1:D|1:E|3:F|3:E|8:F|3:E|1:F|2:E|4:F|1:D|2:E|1:5|31:3
1:8|3:4|2:7|20:4|1:3|8:4|1:7|2:6|2:4|1:7|4:6|2:7|4:6|20:4|2:7|1:C|1:7|1:C|1:E|14:F|2:E|2:C|2:E|12:F|4:E|1:D|1:E|1:D|1:E|2:F|2:E|6:F|1:E|1:F|4:E|7:F|1:D|1:E|1:F|1:5|32:3
1:6|1:8|1:6|25:4|1:3|1:4|4:3|25:4|1:7|15:4|1:7|1:E|25:F|4:E|3:F|6:E|10:F|2:E|2:F|2:E|8:F|2:D|1:F|1:C|1:5|32:3
1:8|1:6|1:8|1:6|5:4|1:7|18:4|5:3|43:4|1:7|1:E|10:F|4:E|6:F|8:E|3:F|1:E|14:F|3:E|11:F|1:E|1:D|1:F|1:C|1:5|1:3|1:2|31:3
1:8|1:A|3:8|1:7|22:4|2:3|1:4|1:3|46:4|1:E|7:F|1:C|1:5|1:3|3:5|2:C|1:E|3:F|6:E|1:D|1:E|24:F|1:E|2:F|2:E|3:F|1:D|1:F|1:E|1:5|34:3
1:8|1:6|3:A|1:8|2:7|4:4|3:7|14:4|2:3|1:4|1:3|45:4|1:7|1:E|4:F|1:C|1:5|1:3|2:5|1:3|6:5|1:C|2:E|2:D|3:E|23:F|3:E|1:D|1:F|2:E|3:F|1:D|1:E|1:F|1:5|34:3|1:5
1:8|2:6|1:8|2:A|1:8|3:7|3:4|2:6|2:8|1:7|1:4|10:6|1:4|1:3|1:4|3:6|1:7|2:6|2:7|32:4|1:7|2:4|2:7|2:4|1:C|3:F|1:7|1:4|1:3|6:5|2:C|3:5|1:C|1:D|1:E|17:F|2:E|1:D|1:E|2:F|2:E|1:F|1:E|3:D|1:E|5:F|1:E|1:D|1:F|1:5|2:3|3:2|29:3|1:C|1:F
2:A|3:8|1:6|2:8|1:6|2:7|3:4|3:6|1:8|1:7|1:4|10:6|2:4|10:6|2:4|10:6|16:4|4:7|1:C|1:8|1:7|2:4|1:7|1:E|1:F|1:7|1:4|1:3|4:5|8:C|1:7|1:C|11:F|1:C|2:5|2:7|1:C|1:E|3:D|2:F|3:D|1:F|4:E|6:F|1:D|1:F|1:C|1:5|2:3|3:2|9:3|1:2|18:3|1:C|2:F
2:8|2:A|5:8|2:7|1:6|1:7|2:4|4:6|1:7|1:4|10:6|2:4|10:6|1:4|10:6|15:4|1:7|8:C|4:7|2:4|1:3|3:5|11:C|1:E|8:F|1:E|2:7|1:6|2:8|2:5|1:8|1:9|1:D|1:E|2:F|2:E|2:F|3:E|2:F|1:E|3:F|1:D|2:E|1:5|4:3|3:2|8:3|1:2|17:3|1:E|2:F|1:E
3:8|3:A|4:8|4:6|2:7|4:6|2:4|10:6|1:3|1:4|9:6|2:4|10:6|13:4|1:7|3:C|2:7|1:4|1:7|1:C|1:E|1:C|2:7|2:4|2:3|2:5|4:C|1:5|4:3|1:5|3:C|7:F|1:D|5:8|2:C|1:7|2:6|1:E|4:F|1:E|1:F|4:E|1:F|1:D|1:E|2:F|2:E|1:F|1:5|2:3|1:2|2:3|3:2|11:3|1:2|12:3|1:5|3:F|2:E
3:A|5:8|2:A|1:8|1:7|3:6|2:7|4:4|1:5|15:4|2:7|4:6|1:7|1:4|8:6|2:8|2:7|7:4|2:7|1:4|1:7|2:C|1:7|4:4|1:7|2:6|2:C|1:5|4:4|1:5|3:C|1:5|8:3|1:5|1:C|2:E|2:D|2:F|1:E|4:8|6:C|1:5|1:C|2:F|2:E|1:F|1:E|3:D|3:E|2:F|1:C|1:8|1:E|1:7|6:3|3:2|1:3|1:2|1:3|1:2|7:3|1:2|11:3|1:5|3:F|1:E|1:C|1:3
1:8|3:A|5:8|2:A|1:8|4:6|2:7|33:4|2:7|5:C|1:7|7:4|1:7|2:C|1:7|5:4|1:7|1:6|2:7|2:C|1:5|3:4|1:5|3:C|7:3|1:5|1:7|1:6|1:8|4:D|2:F|1:D|1:8|1:7|1:C|1:7|4:5|1:7|2:C|1:5|2:E|2:D|1:E|2:D|2:E|4:F|1:C|1:8|1:7|2:8|1:4|1:3|1:2|3:3|4:2|2:3|1:2|4:3|1:2|2:3|1:2|10:3|1:C|3:F|1:C|1:5|2:2
1:A|3:8|4:A|5:8|3:6|1:8|3:7|31:4|1:7|2:C|2:7|3:C|1:7|6:4|1:7|2:C|4:4|5:7|1:4|1:5|1:C|1:5|3:4|1:5|2:C|1:5|7:3|1:7|2:6|1:8|1:9|3:D|2:F|1:E|1:5|1:C|2:5|1:3|1:5|2:3|1:5|1:7|1:C|1:5|1:E|1:D|1:E|1:F|4:E|1:F|1:E|3:F|1:8|1:C|1:7|2:A|1:4|18:2|1:3|1:2|9:3|1:E|2:F|1:E|1:C|1:5|2:2|1:3
1:8|2:A|1:8|1:A|2:8|3:A|4:8|9:6|27:4|1:7|2:C|3:4|1:7|2:C|1:7|5:4|2:7|1:C|1:5|3:4|3:7|1:4|1:7|1:4|1:3|1:4|2:C|3:4|1:5|2:C|1:5|7:3|2:6|1:8|1:6|1:C|5:F|1:E|2:C|4:5|1:3|1:5|2:7|2:C|1:E|1:F|1:E|1:F|3:D|1:E|2:D|2:F|1:E|2:C|2:8|1:B|1:4|20:2|8:3|1:E|2:F|1:E|1:C|4:3|1:5
1:A|4:8|3:A|1:8|5:A|1:8|6:6|3:8|1:6|1:4|9:6|1:7|1:4|9:6|2:4|1:6|1:7|1:8|1:C|1:7|1:4|2:6|2:7|1:C|1:7|5:4|1:7|2:C|1:5|3:4|2:7|6:4|2:C|3:4|1:7|1:C|1:7|1:4|6:3|1:5|1:7|3:5|1:E|6:F|2:C|3:5|1:3|1:7|3:8|2:C|1:D|2:E|4:D|2:E|3:F|1:9|1:C|2:8|1:6|1:7|1:3|20:2|6:3|1:5|3:F|1:C|1:5|2:3|1:5|1:C|2:F
2:B|1:A|4:8|2:A|4:8|3:A|6:6|3:A|1:8|1:4|9:6|2:4|1:6|7:8|1:6|1:4|1:6|1:8|1:A|7:8|2:C|5:4|1:7|2:C|2:4|3:7|7:4|2:C|1:7|2:4|1:7|1:C|1:7|1:5|2:3|9:5|1:E|6:F|2:C|2:8|1:7|1:5|3:8|1:7|2:C|2:D|1:E|2:D|1:E|1:F|1:E|3:F|1:D|1:E|1:C|1:6|2:4|1:3|21:2|5:3|1:C|2:F|1:E|1:C|1:5|1:3|1:5|1:E|3:F|1:C
3:B|1:A|1:8|2:A|2:8|4:A|2:8|1:A|2:8|3:6|1:7|1:6|2:8|1:A|1:6|1:4|3:6|1:8|5:6|1:4|1:6|8:8|1:6|1:4|1:8|1:A|3:8|4:A|1:C|1:7|6:4|1:8|1:C|1:7|1:4|2:6|3:4|1:3|4:4|2:C|1:7|2:4|1:7|2:C|1:5|1:3|10:5|1:E|1:F|1:E|1:F|1:E|3:D|2:8|1:6|2:5|2:7|2:5|1:C|1:D|1:E|1:F|2:E|1:D|2:E|1:D|2:F|1:D|2:E|1:7|1:4|1:3|22:2|5:3|1:E|2:F|1:E|1:C|1:3|1:C|3:F|1:E|1:7|1:3|1:2
4:B|1:A|2:8|8:A|4:8|9:6|11:4|2:6|1:7|1:6|1:7|4:6|1:4|1:7|1:6|3:8|3:A|1:8|1:C|1:7|6:4|1:6|2:C|1:7|2:6|3:4|1:3|3:4|1:7|2:E|1:7|2:4|1:5|2:C|9:5|2:7|1:C|1:9|1:D|1:E|1:F|3:D|2:E|1:C|6:5|1:C|2:D|2:E|2:D|1:9|1:E|1:D|2:F|1:E|1:D|1:F|3:3|23:2|4:3|1:E|2:F|2:C|1:E|3:F|1:E|1:5|4:2
6:B|1:A|3:8|9:A|1:8|4:6|1:7|3:6|15:4|1:7|6:4|2:7|6:C|1:7|1:5|6:4|1:7|2:C|1:7|7:4|1:6|1:7|1:C|2:F|1:C|2:3|1:5|2:C|7:5|1:6|3:8|1:9|2:D|8:F|2:C|2:7|2:C|1:E|1:D|1:9|1:E|3:D|3:E|2:F|1:D|1:F|1:5|1:3|24:2|1:3|1:2|1:3|1:5|2:F|1:E|1:C|1:E|3:F|1:C|1:3|4:2|1:3|1:E
7:B|3:A|2:8|8:A|1:8|4:6|1:7|3:6|12:4|1:7|8:4|1:7|1:6|1:8|4:C|1:7|8:4|1:7|3:C|7:4|1:6|1:C|1:E|3:F|1:C|1:4|2:5|2:C|6:5|3:8|1:C|1:D|1:E|10:F|1:E|2:C|1:E|1:F|2:D|2:E|5:D|2:F|1:D|1:E|1:C|1:3|24:2|3:3|1:5|2:F|2:E|2:F|1:E|1:5|1:3|5:2|1:5|2:F
8:B|1:A|1:8|2:A|3:8|6:A|1:8|3:6|1:7|1:6|3:8|1:6|1:4|8:6|1:4|1:7|8:6|1:7|2:6|1:8|1:6|2:7|8:4|3:7|3:C|5:4|1:7|1:A|1:C|5:F|1:E|2:5|1:7|2:C|4:5|1:7|1:6|1:7|1:C|1:E|9:F|1:E|2:F|1:9|1:C|1:9|1:F|1:E|2:D|1:E|1:D|2:9|1:E|1:D|2:F|3:E|1:3|7:2|1:3|14:2|1:3|1:2|3:3|1:C|2:F|1:C|1:E|1:F|1:C|1:5|6:2|1:3|1:E|1:F|2:E
10:B|3:A|1:8|2:A|1:8|6:A|2:6|1:8|1:6|4:8|1:6|1:4|7:8|1:6|1:4|1:6|7:A|2:6|3:A|4:8|1:6|4:4|2:7|1:4|3:7|7:C|1:D|1:E|6:F|1:E|1:D|2:C|2:E|4:C|2:E|7:F|1:E|1:D|3:9|1:F|1:E|1:9|2:E|1:F|1:D|1:9|1:E|3:D|3:E|2:F|1:D|1:F|1:5|24:2|1:3|1:5|1:C|1:E|2:F|3:C|1:3|7:2|1:5|2:F|1:E|1:F|1:C
11:B|3:A|1:8|7:A|1:B|1:A|2:6|1:8|5:6|2:4|3:6|4:8|1:6|1:4|1:8|7:A|1:6|1:8|4:A|3:8|1:6|2:4|2:7|2:4|3:6|1:7|1:8|1:A|4:C|2:E|3:F|1:E|3:F|2:E|1:F|3:E|6:F|2:E|1:D|1:F|1:E|3:9|1:D|1:E|6:F|1:E|2:D|1:E|4:D|1:9|2:F|1:D|1:F|1:5|1:3|17:2|1:3|1:2|2:3|1:5|1:C|1:E|5:F|1:E|1:5|8:2|1:3|1:E|1:F|3:E|1:3|1:2
12:B|13:A|2:6|1:8|1:6|3:4|1:7|6:4|3:6|2:4|1:6|1:7|1:6|1:8|4:6|1:7|8:6|1:4|2:7|4:4|1:6|1:7|1:4|1:7|1:6|4:7|1:C|1:E|7:F|1:E|6:C|2:E|1:D|3:9|1:C|1:9|1:F|2:E|10:F|3:D|1:9|1:C|1:9|1:E|1:D|2:F|1:D|1:E|1:C|1:3|15:2|3:3|1:5|1:C|1:E|5:F|1:E|1:C|1:7|1:5|9:2|1:C|2:F|2:E|1:5|3:2
14:B|12:A|4:6|1:4|3:6|2:4|7:6|1:4|2:6|1:8|4:6|1:7|9:4|3:7|14:4|1:C|5:F|1:C|9:5|2:8|1:C|1:9|1:D|1:E|9:F|1:E|2:C|1:E|1:D|1:C|6:D|1:E|1:F|3:E|1:3|14:2|1:3|1:5|1:C|1:E|5:F|1:E|1:C|1:E|1:F|1:E|1:7|1:5|8:2|1:3|1:E|1:F|2:E|1:C|2:2|1:1|2:2
1:8|2:A|12:B|10:A|1:B|1:A|3:6|2:4|3:6|1:4|6:6|2:8|1:6|4:8|3:6|3:4|1:6|1:7|3:4|1:6|1:7|1:4|1:6|14:4|1:7|1:E|2:F|1:E|1:7|2:4|2:7|6:5|1:6|2:7|1:C|6:F|2:E|1:D|2:F|2:7|1:D|1:E|3:D|3:9|2:D|2:F|1:C|1:E|1:3|11:2|1:3|1:5|1:C|1:E|5:F|1:E|1:C|1:5|2:3|1:E|1:F|1:E|1:5|1:3|8:2|1:7|2:F|2:E|1:5|1:2|3:1|2:2
3:4|1:7|1:6|1:8|1:A|9:B|2:A|1:B|9:A|2:6|1:8|1:4|1:6|1:8|1:A|1:8|1:4|1:6|7:A|1:6|2:A|1:B|4:A|2:6|1:A|2:8|3:A|1:8|1:7|1:4|1:3|4:4|1:6|1:7|8:4|1:7|2:E|2:6|1:3|1:7|1:6|1:7|6:5|3:7|1:5|1:C|1:D|1:F|1:E|1:C|2:7|1:C|1:E|1:F|1:E|1:C|2:7|4:8|1:C|1:9|2:D|2:F|1:C|1:E|1:5|8:2|1:3|1:5|1:E|5:F|2:E|1:5|2:3|3:2|1:5|2:F|1:C|1:5|8:2|1:3|1:E|1:F|2:E|1:C|4:2|2:1|2:2
1:8|1:6|5:4|2:7|2:8|2:A|5:B|11:A|3:6|2:4|3:6|1:4|2:6|2:8|3:A|2:6|7:A|1:4|1:8|6:A|1:6|1:4|1:3|4:4|1:6|1:8|1:7|2:8|1:C|2:7|1:4|1:7|1:6|2:7|2:6|2:4|4:5|6:C|4:8|1:F|1:D|1:E|4:F|1:E|4:7|2:8|1:6|3:8|1:C|1:E|1:F|1:C|1:E|1:7|1:3|1:2|1:3|1:2|2:3|1:C|1:E|5:F|1:E|1:C|1:5|1:3|6:2|1:3|1:C|2:F|1:7|1:3|8:2|1:C|1:F|2:E|1:C|1:3|2:2|2:1|5:2
1:A|1:8|2:6|2:8|1:6|5:7|4:6|1:8|13:A|3:6|2:4|3:6|1:4|2:6|3:8|8:6|1:7|1:6|2:4|1:6|2:8|4:6|6:4|1:6|1:8|7:C|1:6|1:7|5:4|4:5|4:C|6:8|1:7|1:E|5:F|1:E|1:7|2:8|1:7|6:8|2:7|3:E|1:C|3:3|1:C|1:E|5:F|1:E|2:7|1:4|1:3|8:2|1:3|1:E|1:F|1:E|1:5|8:2|1:5|1:E|1:F|2:E|1:5|3:2|3:1|5:2
2:B|1:A|1:6|1:7|1:6|2:B|2:A|2:8|10:6|1:8|8:A|1:6|1:7|1:6|2:4|4:6|7:8|1:7|7:6|1:7|2:8|2:6|1:7|6:4|2:7|2:C|1:7|4:4|1:6|2:C|1:6|6:4|2:7|2:C|3:5|1:8|1:6|3:7|3:C|1:E|1:F|2:E|1:C|1:7|3:8|1:C|1:8|3:C|3:7|1:3|1:7|1:C|1:E|1:7|1:E|5:F|1:E|1:C|1:6|1:A|4:B|1:6|1:4|6:2|1:3|1:E|1:F|1:C|1:5|8:2|1:C|1:F|3:E|6:2|2:1|5:2
4:B|1:8|2:6|1:8|1:B|1:A|4:B|2:A|1:8|5:6|3:7|3:6|4:A|1:6|1:7|1:6|2:4|3:A|1:8|6:A|2:6|6:8|1:A|1:C|1:8|6:6|3:4|1:6|2:C|1:7|7:4|2:C|1:7|2:4|1:6|1:4|1:7|1:8|2:C|1:5|1:3|6:5|1:4|1:6|3:C|2:7|2:C|1:4|1:6|1:7|7:C|1:7|1:5|1:3|1:6|1:7|1:C|3:F|1:E|1:C|1:5|1:3|1:4|1:6|1:A|6:B|1:6|1:4|4:2|1:5|2:F|1:7|1:3|7:2|1:3|1:E|1:F|2:E|1:5|9:2|3:1|2:2
5:B|1:A|1:8|1:7|1:6|1:A|10:B|1:A|1:8|2:6|3:7|4:4|3:6|1:4|1:6|1:4|1:7|1:8|1:A|1:8|1:6|6:A|2:6|2:A|4:8|1:C|1:8|6:A|1:4|1:7|1:4|2:C|1:7|2:6|6:4|1:7|2:C|1:7|2:6|1:4|1:7|2:C|1:7|4:5|1:4|1:7|1:6|3:8|1:7|2:C|3:F|2:5|1:7|2:C|2:5|2:3|2:5|2:C|1:6|1:7|1:8|2:C|1:5|2:3|3:2|1:4|1:A|3:B|1:A|4:B|1:6|3:2|1:C|1:F|1:E|1:5|8:2|1:C|1:E|1:C|1:E|1:C|11:2|3:1|2:2
7:B|1:A|2:6|1:8|13:B|2:A|1:8|2:6|5:4|3:6|2:7|5:6|1:7|2:4|2:6|1:4|1:7|1:8|2:C|1:A|1:8|3:C|6:6|1:4|1:7|1:C|1:5|1:4|2:6|7:4|1:6|1:C|1:7|3:4|1:5|2:C|4:5|1:7|3:8|1:6|1:7|2:5|1:C|1:E|3:F|1:3|1:5|2:C|4:5|3:4|1:7|1:C|2:8|1:B|1:4|7:2|1:6|1:B|4:8|1:B|1:A|2:B|1:8|2:2|1:E|1:F|1:E|1:5|7:2|1:3|1:E|1:C|2:7|1:A|1:4|1:2|2:1|13:2
8:B|1:A|1:8|1:7|1:6|1:A|12:B|1:A|2:B|3:A|2:6|2:4|3:8|3:6|2:7|7:4|1:7|2:C|1:7|3:4|1:7|1:C|1:5|6:4|1:7|1:C|7:4|1:3|3:4|1:7|1:C|1:7|3:4|1:7|2:C|5:3|1:5|6:3|1:C|1:E|2:F|1:E|2:7|2:C|3:8|3:A|1:6|1:7|1:8|1:7|1:A|1:B|1:4|7:2|1:6|1:8|1:6|2:8|1:6|1:8|3:B|1:A|1:3|1:E|1:F|1:C|1:3|7:2|1:C|1:F|1:E|1:C|1:8|2:B|1:4|3:1|13:2
1:6|1:A|8:B|1:A|1:8|1:7|1:8|2:B|1:A|14:B|5:A|1:8|4:6|1:7|8:4|1:7|1:E|1:7|3:4|1:3|1:4|1:C|1:7|6:4|2:C|1:5|7:3|4:4|2:C|1:5|1:3|1:4|1:5|2:C|3:3|4:5|4:7|1:6|1:8|1:9|3:D|2:8|1:C|1:8|6:B|1:7|1:8|1:7|1:8|1:A|1:B|1:4|7:2|2:6|1:8|2:B|2:8|3:B|1:6|2:F|1:5|1:3|6:2|1:3|1:E|1:F|2:E|1:7|2:A|1:8|1:4|3:1|13:2
1:B|2:6|1:A|8:B|1:A|2:6|1:A|16:B|4:A|1:B|1:A|1:6|2:8|9:6|1:8|1:C|1:8|4:6|1:7|1:C|1:8|2:7|4:4|1:7|1:C|4:4|4:3|4:4|2:C|3:4|1:7|1:C|5:7|2:8|3:A|1:8|2:7|1:8|4:D|1:8|1:A|2:8|5:B|1:6|1:8|1:6|2:8|2:A|1:4|7:2|1:4|1:6|1:A|2:B|2:8|2:B|1:8|2:E|1:5|7:2|1:7|1:F|2:E|1:5|2:2|3:4|4:1|13:2
2:B|1:A|2:6|1:A|3:B|1:A|4:B|1:8|2:6|15:B|2:A|2:B|1:A|1:B|1:A|1:6|1:8|8:6|4:8|4:6|3:8|5:6|1:7|1:8|1:C|1:7|1:4|1:6|8:4|1:6|2:C|1:7|2:4|1:6|1:C|1:7|3:5|1:7|1:A|2:8|2:6|2:7|1:6|1:8|1:9|1:7|1:E|1:C|4:8|4:B|1:8|1:7|4:8|1:A|1:6|8:2|1:3|1:4|1:6|1:B|1:A|1:6|1:8|1:B|1:8|1:E|1:C|1:3|6:2|1:3|1:E|1:F|2:E|1:3|10:1|13:2
4:B|1:A|1:6|1:8|1:B|1:A|6:B|1:A|2:6|1:A|13:B|1:A|1:B|1:A|3:B|2:A|4:6|2:A|1:6|1:A|2:B|1:A|9:8|1:7|1:8|4:6|1:8|1:C|1:8|3:4|2:6|1:4|1:6|1:4|1:6|1:4|1:8|1:C|1:7|3:4|1:6|1:8|1:C|3:5|3:7|2:6|1:8|1:7|3:8|1:9|1:D|1:E|1:D|1:9|1:8|2:6|4:B|1:7|1:8|1:6|1:A|1:6|1:8|1:6|1:4|10:2|1:4|3:6|1:8|1:7|1:E|1:5|7:2|1:5|3:E|1:5|2:2|10:1|13:2
6:B|1:A|2:8|8:B|1:A|2:6|18:B|3:A|6:6|7:8|1:C|5:8|2:6|2:8|2:A|1:8|2:C|3:4|2:8|1:4|1:8|2:6|1:4|2:8|4:6|2:8|1:C|4:7|2:8|2:A|1:8|1:7|2:8|3:D|1:7|1:5|1:C|1:7|3:6|2:B|1:6|1:8|1:6|1:A|3:6|1:4|12:2|1:3|2:4|2:E|1:5|6:2|1:3|3:E|1:C|2:2|12:1|13:2
8:B|1:A|1:6|1:8|8:B|1:A|1:6|1:8|10:B|1:A|6:B|1:A|1:B|1:A|4:6|2:A|1:6|9:8|3:6|1:4|4:6|1:7|1:8|2:C|7:4|1:6|1:8|2:C|1:8|1:7|1:6|1:4|1:7|1:8|2:C|1:5|1:8|1:6|2:8|4:6|2:8|1:7|1:9|3:D|1:C|1:2|1:4|1:6|1:8|1:6|4:8|1:6|1:8|1:6|1:4|14:2|1:7|1:F|1:C|1:3|5:2|1:5|1:E|1:F|2:E|1:3|1:1|1:2|13:1|13:2
10:B|1:A|1:6|1:A|8:B|1:8|1:6|1:A|9:B|3:A|4:B|1:A|1:B|1:A|1:6|2:8|3:A|1:6|4:A|1:B|1:6|1:A|3:B|1:A|2:6|3:A|4:8|1:C|2:7|2:6|1:7|2:8|2:C|1:D|1:E|1:8|2:6|2:8|1:7|2:C|1:8|1:6|2:8|2:A|1:6|1:8|1:C|3:D|1:9|1:5|1:7|1:5|2:2|1:3|1:4|1:7|1:C|1:7|1:C|2:6|1:4|1:3|14:2|1:C|1:F|1:5|4:2|1:3|1:C|2:F|1:C|1:E|1:7|1:1|2:2|14:1|13:2
12:B|1:A|1:6|1:A|7:B|1:A|2:6|9:B|5:A|2:B|1:A|1:B|3:A|1:8|1:6|1:8|5:6|1:8|2:6|4:8|1:6|1:4|2:6|3:8|1:6|1:8|3:C|2:8|1:A|2:8|1:C|1:E|3:D|1:8|1:6|1:7|2:6|1:7|7:8|2:C|1:9|2:7|1:D|2:9|1:C|4:2|1:3|1:D|1:7|1:C|1:4|1:3|15:2|1:3|2:E|1:5|3:2|1:5|1:E|2:F|2:E|1:C|1:3|1:2|23:1|2:2|5:1
14:B|1:A|1:6|2:A|6:B|2:8|1:A|8:B|3:A|2:6|1:8|1:A|2:B|1:A|1:8|1:6|1:8|1:6|1:A|2:8|5:A|1:8|4:A|1:8|7:6|8:8|1:D|1:E|1:D|3:E|1:D|2:8|1:7|1:5|7:8|1:D|1:7|2:9|1:D|1:9|1:7|1:C|1:5|4:2|3:C|1:3|16:2|1:5|2:E|1:3|1:2|1:3|1:C|2:E|1:C|3:E|1:5|33:1
16:B|1:8|2:6|1:A|6:B|2:6|9:B|1:A|1:6|2:4|1:8|4:A|1:8|1:6|1:8|1:6|1:8|1:6|3:8|2:A|1:6|5:A|1:6|5:A|1:6|1:A|1:7|1:4|1:6|1:8|1:6|2:8|1:D|1:E|3:D|1:7|1:D|1:C|1:8|1:6|7:8|1:9|1:D|1:9|2:7|1:D|3:7|4:2|1:5|2:C|1:5|16:2|1:C|1:F|1:C|1:2|1:5|1:E|1:F|1:E|1:5|1:C|2:E|1:C|1:2|34:1
16:B|1:A|1:B|1:A|3:6|1:A|4:B|1:A|1:6|1:A|5:B|1:A|3:B|1:A|1:6|1:8|1:A|1:8|1:7|1:6|1:8|2:6|2:8|1:A|2:8|2:A|2:8|1:6|1:8|1:A|1:8|2:A|3:8|11:6|1:9|1:E|4:D|1:8|1:6|1:8|1:7|1:8|1:A|1:6|1:8|1:6|4:8|2:7|2:9|2:7|1:5|4:2|1:C|1:7|1:5|1:2|1:3|14:2|1:C|1:E|2:5|1:E|1:F|1:C|1:2|1:3|3:E|1:5|36:1
20:B|1:A|4:6|1:A|3:B|1:8|1:6|1:A|11:B|1:A|1:6|2:4|1:6|1:8|1:6|2:8|1:A|1:8|4:A|1:8|1:6|3:A|1:B|1:8|1:A|2:B|2:A|1:6|1:A|1:8|1:7|5:6|1:C|1:9|1:D|2:8|4:6|2:8|1:6|2:A|6:8|1:C|2:7|1:5|4:2|3:7|1:6|4:A|1:6|2:4|8:2|2:E|1:C|1:F|1:E|1:5|2:2|1:5|2:E|1:C|1:2|37:1
22:B|1:A|1:8|1:A|1:8|2:6|1:A|1:B|1:A|2:6|7:B|1:A|4:B|1:A|2:8|1:A|1:8|1:6|2:8|1:A|1:8|3:A|1:8|1:6|4:8|1:A|1:8|4:A|3:6|3:8|4:6|1:C|1:8|4:6|1:8|1:6|1:A|1:8|1:6|2:8|1:A|6:8|1:5|1:7|1:3|3:2|1:5|1:C|1:8|1:A|7:B|1:8|1:4|1:3|4:2|1:3|4:E|1:5|2:2|1:3|1:C|1:E|1:C|1:5|1:2|38:1
24:B|2:A|1:B|1:A|3:6|2:8|1:6|1:A|14:B|2:A|1:6|2:8|1:A|1:8|4:A|1:6|1:8|3:A|1:8|2:A|2:B|1:8|1:A|2:8|1:C|4:8|2:6|1:8|1:6|1:8|3:6|1:8|1:A|8:8|1:A|3:8|1:7|3:2|1:3|1:C|1:8|1:A|9:B|1:A|1:6|1:4|1:5|1:C|1:E|1:F|1:C|2:3|3:2|1:5|2:C|1:7|2:4|1:3|38:1
17:B|1:A|8:B|2:8|2:B|1:6|1:7|1:6|1:A|2:8|15:B|1:A|6:8|3:A|1:8|4:A|1:8|2:A|3:8|1:A|2:8|1:6|5:8|2:6|1:8|1:6|14:8|1:A|1:8|1:7|3:2|2:8|1:A|10:B|1:8|1:7|1:C|1:E|1:F|1:C|1:3|4:2|1:3|1:C|2:6|4:B|1:A|1:6|1:3|36:1
16:B|1:A|10:B|1:A|1:6|1:8|3:B|1:8|2:A|2:6|1:A|12:B|1:A|1:8|1:C|5:8|3:A|1:8|3:A|4:8|6:A|2:6|4:8|1:6|1:8|2:6|3:A|10:8|2:A|1:6|1:3|1:2|1:7|2:8|7:B|1:8|1:7|2:4|1:7|1:6|1:A|2:C|5:2|1:7|1:C|1:8|1:A|7:B|1:6|1:3|14:1|1:3|3:4|1:2|16:1
29:B|1:A|1:8|1:A|4:B|1:A|1:6|2:4|2:7|1:6|1:8|1:A|5:B|1:A|2:6|4:8|1:6|2:8|3:A|7:8|2:A|1:8|4:A|3:8|1:C|1:8|2:6|3:8|1:A|3:8|2:A|7:8|2:A|2:4|2:8|2:B|2:A|1:8|4:7|1:8|2:A|1:B|1:A|1:6|1:8|1:4|2:1|2:2|2:C|1:8|10:B|1:6|1:2|11:1|1:2|1:4|1:6|3:A|1:6|1:4|14:1|1:2
15:B|1:A|13:B|1:A|1:B|1:A|1:8|1:A|4:B|1:A|1:6|1:7|3:4|1:7|2:4|2:6|1:8|2:6|3:B|6:8|2:A|6:8|8:A|13:8|3:A|3:8|2:A|3:8|1:A|1:6|1:C|1:8|1:A|1:8|1:6|1:4|2:7|2:8|2:6|1:8|2:B|1:A|1:6|2:A|1:4|1:2|1:3|1:C|1:E|1:C|1:8|11:B|1:A|1:4|10:1|1:2|1:4|6:B|1:6|1:4|13:1|1:2
33:B|2:A|5:B|1:8|8:4|1:7|1:C|1:7|2:6|2:A|5:8|5:A|1:6|1:8|1:A|1:8|3:A|1:8|3:A|9:8|1:A|2:6|5:8|1:A|7:8|2:C|1:6|2:4|1:6|2:8|1:6|1:8|2:B|1:8|1:6|2:8|1:6|3:B|1:6|3:E|1:5|1:4|13:B|1:6|1:2|9:1|1:4|1:8|7:B|1:4|13:1|1:2
33:B|4:8|1:A|4:B|1:6|2:4|3:3|1:5|1:C|1:7|6:4|3:6|1:C|1:8|3:6|5:8|3:A|2:8|2:A|2:8|2:A|1:8|4:A|3:8|2:6|2:7|6:4|1:5|1:C|2:7|1:C|1:A|3:B|1:A|1:6|1:8|4:B|3:8|2:B|1:8|1:6|1:C|1:E|1:7|2:2|1:6|13:B|1:6|1:2|9:1|1:4|1:A|7:B|1:6|1:2|11:1|2:2
33:B|1:8|2:B|4:8|1:A|2:B|1:A|1:6|1:4|2:3|1:5|1:C|1:5|4:3|3:4|2:6|1:C|1:7|3:4|1:7|1:C|11:4|1:7|1:6|2:A|1:C|1:7|2:4|1:7|1:C|1:7|9:4|1:3|1:5|1:C|1:7|1:8|1:6|4:B|1:8|1:6|4:B|1:A|1:8|1:6|2:8|1:6|2:8|1:C|1:3|2:1|1:2|1:4|13:B|1:6|1:2|9:1|1:4|1:A|7:B|1:6|1:2|11:1|2:2
32:B|1:A|1:8|1:A|2:B|1:8|1:B|1:A|3:8|1:A|1:B|1:8|2:4|1:5|1:C|1:5|7:3|1:4|3:8|3:4|1:7|1:C|3:4|4:3|6:4|1:6|1:A|1:C|3:7|2:C|1:5|10:3|1:5|1:C|1:8|2:6|4:B|1:8|1:6|3:B|1:A|2:6|1:C|1:8|2:A|1:6|1:A|1:6|1:2|1:1|1:2|1:1|1:4|13:B|1:4|10:1|1:3|1:8|7:B|1:4|12:1|2:2
10:B|1:A|4:B|1:A|17:B|2:8|1:A|1:8|4:B|2:A|1:8|1:6|1:8|1:A|1:6|1:7|2:C|8:3|1:7|1:C|1:8|1:7|2:4|1:5|1:C|1:5|6:3|4:4|1:3|1:4|2:8|1:C|2:7|1:5|3:C|10:3|1:7|2:8|2:4|1:A|3:B|1:A|1:6|1:A|1:B|1:8|2:6|1:8|1:6|1:A|2:8|1:B|1:A|1:4|4:1|1:3|1:6|11:B|1:8|1:4|11:1|1:4|1:A|4:B|1:A|1:6|1:3|12:1|2:2
34:B|1:A|1:8|1:A|6:B|1:A|1:B|1:A|1:8|2:6|1:7|1:C|1:5|6:3|1:4|2:C|2:8|2:4|1:7|2:C|5:3|4:4|3:3|3:8|2:4|1:5|3:C|1:5|8:3|1:4|3:8|1:4|1:3|1:6|3:B|1:A|1:8|1:C|1:6|1:8|1:B|1:A|1:6|2:8|1:A|2:B|1:6|1:3|4:1|1:2|1:4|1:A|10:B|1:4|1:2|12:1|1:4|1:6|2:8|1:6|1:4|1:3|13:1|2:2
49:B|4:8|2:6|3:4|1:5|1:C|1:5|1:4|1:6|1:8|1:4|1:5|2:C|1:5|9:3|2:4|1:C|2:8|1:4|2:3|1:5|3:C|2:5|6:3|1:6|2:8|1:6|2:2|1:4|2:6|1:7|1:6|2:8|3:6|3:8|4:B|1:4|6:1|1:2|1:4|1:A|7:B|1:A|1:6|1:2|14:1|1:2|3:3|10:1|2:2|3:1|2:2
32:B|1:A|14:B|1:A|2:B|1:A|1:6|1:8|3:6|2:8|3:7|2:4|1:6|1:8|1:4|1:5|2:C|1:5|7:3|2:4|2:C|1:8|1:6|1:4|3:3|1:5|3:C|4:5|1:3|1:4|1:7|3:8|1:C|2:E|1:C|1:7|1:A|1:B|3:A|4:8|1:A|3:B|1:A|1:6|8:1|1:2|1:4|1:6|5:A|1:6|1:4|1:2|28:1|3:2|3:1|2:2
49:B|2:8|1:B|1:8|1:6|1:8|1:6|3:8|5:6|1:A|1:6|2:7|2:C|8:4|3:C|1:A|1:8|3:4|1:3|1:5|1:7|4:C|6:8|1:6|1:C|1:5|1:3|2:2|1:3|1:4|1:8|2:A|1:8|3:A|4:B|1:A|1:4|1:3|10:1|1:2|5:4|1:3|30:1|3:2|3:1|2:2
51:B|3:A|3:8|1:A|3:B|1:A|3:6|1:8|1:A|2:8|1:C|10:8|1:C|1:6|1:A|1:8|2:A|1:8|1:6|2:8|2:7|5:C|2:8|1:4|6:2|1:5|1:7|1:C|1:8|2:A|4:B|1:A|1:6|1:4|1:2|5:1|3:2|38:1|5:2|3:1|2:2
54:B|2:A|2:8|1:6|1:8|1:A|1:B|1:A|4:B|1:A|4:8|2:C|2:7|4:C|1:E|1:C|1:7|1:8|3:6|1:8|1:A|1:B|3:A|2:8|2:A|1:6|1:4|3:2|1:3|1:C|1:7|1:C|2:3|1:7|1:C|1:7|4:6|2:4|1:2|7:1|3:2|38:1|5:2|3:1|2:2
36:B|1:A|18:B|4:A|1:6|1:4|3:6|1:8|1:A|5:B|1:A|4:8|1:A|1:8|1:4|3:2|1:3|1:4|1:6|1:A|8:B|2:A|1:6|1:4|3:5|2:C|1:5|1:3|4:5|6:2|10:1|3:2|38:1|5:2|3:1|2:2
36:B|1:A|19:B|1:A|1:8|1:A|1:B|1:A|3:8|5:6|9:A|1:4|3:2|1:3|1:4|1:6|3:A|8:8|1:7|1:C|2:5|2:2|1:3|4:5|1:3|1:2|8:1|2:2|15:1|3:2|29:1|3:2|1:1|6:2
54:B|1:A|5:B|4:A|2:B|1:A|4:8|7:6|4:C|1:4|3:8|5:C|1:A|2:C|1:A|1:B|1:A|1:6|1:4|1:3|2:5|1:3|3:5|1:2|1:1|1:2|1:3|6:4|1:3|3:2|14:1|3:2|29:1|10:2
55:B|1:A|5:B|3:A|3:6|2:8|2:B|1:A|8:8|1:5|1:7|1:8|1:A|1:8|2:A|8:B|3:A|1:8|1:7|3:5|1:3|1:2|1:1|1:2|1:3|1:4|1:6|1:A|4:B|1:A|1:6|1:4|1:3|1:2|14:1|3:2|29:1|10:2
56:B|1:A|2:B|1:A|5:B|3:A|3:8|1:C|7:8|1:A|1:8|1:A|2:B|3:A|2:8|3:C|3:8|4:A|1:8|1:4|1:5|1:3|3:2|1:4|1:8|10:B|1:8|1:4|1:2|4:1|6:2|1:1|1:3|3:4|1:3|1:2|2:1|3:2|20:1|13:2
38:B|1:A|12:B|1:A|1:B|1:A|2:8|3:A|7:B|1:A|6:8|1:A|8:8|2:A|3:8|3:A|8:8|2:A|1:8|1:4|1:2|1:1|1:2|1:4|1:8|12:B|1:8|1:4|4:1|5:2|1:3|1:4|1:6|3:8|1:6|2:4|1:1|3:2|20:1|13:2
51:B|1:A|1:8|5:6|1:8|8:B|4:8|3:6|3:A|5:8|2:A|2:8|1:A|4:C|2:8|2:A|4:8|2:A|1:4|2:2|1:4|1:A|14:B|1:A|1:4|6:1|1:2|1:4|1:6|7:B|1:8|1:4|2:2|14:1|2:2|5:1|13:2
50:B|1:8|2:6|1:8|2:B|1:8|2:6|1:8|2:B|1:A|4:B|1:6|1:8|1:B|2:A|1:8|1:A|1:8|3:A|5:8|1:A|1:8|3:A|2:C|1:8|5:B|1:A|1:8|1:6|1:8|1:A|1:8|2:3|1:6|7:B|2:A|7:B|1:6|1:3|2:1|3:2|1:4|1:8|9:B|1:A|1:4|13:1|1:3|1:4|2:6|2:4|1:2|2:1|13:2
36:B|1:A|12:B|1:A|1:6|1:8|6:B|1:8|1:6|1:8|5:B|1:8|1:6|3:B|6:A|6:8|1:A|4:8|1:C|1:8|1:B|1:A|2:B|2:A|2:B|2:6|1:A|1:B|2:4|1:A|5:B|1:8|4:6|1:8|5:B|1:A|1:4|2:1|2:2|1:3|1:6|11:B|1:6|1:3|11:1|1:4|1:6|1:A|3:B|1:8|1:4|1:2|1:1|13:2
34:B|2:8|1:A|3:B|1:A|8:B|1:8|1:6|8:B|2:6|1:A|4:B|1:6|1:8|4:B|8:A|3:8|3:A|3:8|2:B|2:A|1:8|1:A|4:B|1:6|1:8|1:A|1:6|1:4|3:B|1:A|1:B|1:8|1:6|1:8|2:B|1:8|1:6|1:8|1:B|1:A|3:B|1:6|1:2|1:1|2:2|1:4|1:A|12:B|1:4|10:1|1:3|1:6|6:B|1:A|1:4|1:1|13:2
33:B|4:8|1:A|11:B|1:6|1:8|9:B|1:6|1:A|3:B|1:A|1:6|7:B|6:A|3:8|3:A|3:8|1:B|1:A|1:8|1:C|6:B|1:A|1:6|1:A|2:6|5:B|1:6|1:8|4:B|1:8|1:6|5:B|1:6|1:2|1:1|2:2|1:4|13:B|1:6|1:2|9:1|1:4|1:A|7:B|1:6|14:2
32:B|2:8|2:B|1:A|1:8|10:B|1:A|1:6|1:A|9:B|1:6|1:8|3:B|1:8|1:6|9:B|4:A|1:6|5:8|1:C|1:8|1:B|1:A|1:8|1:A|7:B|1:A|1:6|2:8|1:6|4:B|1:A|1:6|6:B|1:6|1:A|4:B|1:6|1:3|1:1|2:2|1:6|13:B|1:6|1:2|9:1|1:4|1:A|7:B|1:6|14:2
32:B|2:8|1:A|1:B|1:A|1:8|10:B|1:A|1:6|10:B|1:6|1:8|3:B|1:8|1:6|11:B|2:A|3:8|3:A|4:8|1:A|8:B|1:A|1:6|1:8|2:6|4:B|1:A|1:6|6:B|1:6|1:A|4:B|1:6|1:2|1:1|2:2|1:4|13:B|1:6|1:2|9:1|1:4|1:A|7:B|1:6|14:2
33:B|4:8|1:A|11:B|1:6|1:8|9:B|1:6|1:A|3:B|1:A|1:6|13:B|1:A|2:8|2:6|1:8|1:C|2:8|10:B|1:A|1:6|1:A|1:6|1:4|1:A|4:B|1:6|1:8|4:B|1:8|1:6|5:B|1:4|1:2|1:1|2:2|1:4|1:A|11:B|1:A|1:4|1:2|9:1|1:3|1:6|6:B|1:8|1:4|1:1|13:2
34:B|3:8|12:B|1:8|1:6|8:B|2:6|5:B|1:6|1:8|12:B|1:A|1:6|5:A|2:6|9:B|1:A|2:6|1:A|2:4|1:8|4:B|1:8|1:6|1:8|2:B|1:8|1:6|1:8|4:B|1:A|1:4|2:1|2:2|1:3|1:6|11:B|1:6|1:3|1:2|10:1|1:3|1:6|1:A|3:B|1:8|1:4|1:2|1:1|13:2
49:B|1:A|1:6|1:8|6:B|1:8|1:6|1:8|5:B|1:8|1:6|12:B|1:6|1:8|1:A|3:B|2:A|1:6|1:8|8:B|1:8|1:6|1:A|1:6|1:3|1:2|1:6|3:B|1:A|1:B|1:8|4:6|1:8|1:B|1:A|3:B|1:6|1:2|2:1|3:2|1:3|1:6|9:B|1:8|1:4|2:2|11:1|1:2|4:4|1:3|3:1|13:2
50:B|1:8|2:6|1:8|2:B|1:A|2:6|1:8|7:B|2:6|3:B|4:A|3:B|1:8|1:6|1:A|5:B|1:A|1:8|1:6|1:8|6:B|1:8|1:6|1:8|1:A|1:4|2:1|1:3|1:8|6:B|2:A|6:B|1:8|1:4|7:2|1:4|1:6|1:A|6:B|1:6|1:4|3:2|14:1|1:2|5:1|13:2
51:B|2:8|6:6|8:B|1:8|2:6|6:B|1:A|1:B|1:8|1:6|1:8|1:A|3:B|1:A|2:B|1:A|1:8|2:6|3:A|1:8|2:6|1:8|1:A|1:6|1:3|3:1|1:4|1:6|12:B|1:8|1:4|9:2|1:3|1:4|1:6|3:8|1:6|1:4|1:3|4:2|20:1|13:2
54:B|1:8|3:A|10:B|1:8|2:6|1:8|3:B|1:A|1:8|2:6|1:8|1:6|1:8|5:B|1:A|1:B|2:A|6:6|2:A|1:6|1:4|1:2|3:1|1:2|1:4|1:6|1:A|8:B|1:A|1:6|1:4|3:2|2:1|9:2|1:3|8:2|20:1|13:2
55:B|1:A|13:B|1:A|8:6|1:8|1:6|1:3|1:4|1:8|8:B|2:A|2:8|3:A|1:6|1:4|2:2|3:1|2:2|1:3|1:4|1:6|1:8|4:B|1:8|1:6|1:4|1:3|3:2|3:1|18:2|20:1|13:2
54:B|1:A|17:B|3:8|3:A|1:6|1:4|2:2|1:4|1:6|12:B|1:A|1:6|1:3|3:2|3:1|5:2|1:3|4:4|1:3|6:2|3:1|18:2|20:1|13:2
72:B|4:A|2:B|1:6|1:3|2:1|1:2|1:4|1:A|11:B|1:A|1:4|1:2|9:1|7:2|10:1|6:2|3:1|9:2|20:1|13:2
72:B|1:A|2:8|4:A|1:4|1:2|1:3|1:6|1:A|13:B|1:A|1:4|1:2|8:1|1:3|1:4|2:6|2:8|2:6|1:4|1:3|7:1|6:2|3:1|9:2|20:1|13:2
60:B|1:A|8:B|1:A|8:6|2:A|1:4|1:6|6:B|1:A|1:B|3:A|2:8|2:A|2:B|1:6|1:3|5:1|1:3|1:4|1:6|8:B|1:8|1:4|1:3|5:1|6:2|3:1|9:2|20:1|13:2
53:B|1:A|2:8|2:A|10:B|1:8|2:6|1:8|4:B|3:6|1:8|1:A|8:B|2:A|5:6|1:8|3:A|1:4|1:2|3:1|1:3|1:6|1:A|10:B|1:A|1:6|1:3|10:1|1:2|5:4|1:3|5:2|22:1|11:2
51:B|1:A|1:8|5:6|1:8|8:B|1:8|2:6|8:B|1:8|1:6|1:8|1:A|2:B|1:A|3:B|1:A|1:8|1:6|1:8|4:A|2:6|1:8|1:A|1:8|1:4|2:1|1:2|1:6|14:B|1:6|1:2|7:1|1:3|1:4|1:6|1:A|3:B|1:A|1:8|1:4|1:3|3:2|23:1|10:2
50:B|1:8|2:6|1:8|2:B|1:A|2:6|1:8|7:B|1:6|1:8|3:B|4:A|3:B|1:8|1:6|1:A|1:B|1:A|3:B|1:A|1:8|1:6|1:A|6:B|1:A|1:6|1:8|1:A|1:6|2:2|1:4|4:B|1:A|2:B|2:A|7:B|1:4|6:1|1:2|1:6|1:A|8:B|1:6|1:3|2:2|12:1|1:3|2:4|1:3|1:2|6:1|10:2
49:B|1:A|1:6|1:8|6:B|1:8|1:6|1:8|5:B|1:8|1:6|12:B|2:6|1:A|4:B|1:A|1:6|1:A|8:B|1:A|1:6|2:A|1:4|1:3|1:6|5:B|1:8|4:6|1:8|5:B|1:8|1:4|4:1|1:2|1:4|11:B|1:4|1:2|12:1|1:4|1:6|1:8|1:A|1:8|1:4|1:3|15:1
10:B|1:A|4:B|1:A|12:B|2:A|2:6|1:8|1:A|2:8|3:6|1:A|1:B|5:A|3:B|2:6|8:B|1:8|1:6|5:B|1:6|1:8|12:B|1:A|1:6|1:A|3:B|1:A|1:6|1:8|10:B|1:6|1:8|1:A|2:4|1:A|2:B|1:A|1:B|1:8|1:6|1:8|2:B|1:8|1:6|1:8|1:B|1:A|2:B|1:A|1:4|4:1|1:4|1:8|11:B|1:A|1:4|11:1|1:4|1:A|5:B|1:6|1:3|14:1
29:B|4:A|2:8|2:A|1:8|1:6|3:A|2:8|1:A|1:6|1:A|1:B|1:8|1:C|3:8|1:A|2:B|1:A|1:8|1:6|1:8|1:6|1:8|4:A|1:6|13:B|1:A|1:6|1:8|3:B|1:A|1:6|1:A|10:B|1:A|1:6|1:A|2:6|5:B|1:6|1:8|4:B|1:8|1:6|5:B|1:6|1:2|3:1|1:4|13:B|1:4|1:2|9:1|1:4|1:8|7:B|1:4|14:1
32:B|2:8|1:A|1:B|1:A|1:8|10:B|1:8|1:6|3:A|4:B|1:A|1:8|1:A|3:8|2:6|1:A|1:8|1:B|2:6|1:8|1:B|1:A|1:6|2:4|1:6|2:A|1:6|1:7|1:C|1:8|2:A|3:8|1:A|1:B|1:A|8:B|1:A|1:6|1:A|1:8|1:6|4:B|1:A|1:6|6:B|1:6|1:A|4:B|1:6|1:3|3:1|1:4|13:B|1:6|1:2|9:1|1:4|1:A|7:B|1:6|1:2|13:1
32:B|2:8|1:A|1:B|1:A|1:8|10:B|1:A|1:6|1:A|9:B|1:6|1:8|3:B|1:8|1:6|6:B|1:A|2:8|3:A|2:6|3:8|1:A|1:7|1:8|1:C|1:8|3:A|1:7|2:6|2:A|2:B|1:A|1:6|1:A|1:8|1:6|4:B|1:A|1:6|6:B|1:6|1:A|4:B|1:6|1:3|3:1|1:4|13:B|1:6|1:2|9:1|1:4|1:A|7:B|1:6|1:2|13:1
32:B|1:A|4:8|1:A|11:B|1:6|1:8|8:B|1:A|1:6|1:A|3:B|1:A|1:6|13:B|1:A|1:6|1:8|1:B|3:A|2:8|3:B|7:A|1:8|1:6|1:A|2:6|5:B|1:6|1:8|4:B|1:8|1:6|5:B|1:6|1:2|3:1|1:4|13:B|1:4|1:2|9:1|1:4|1:8|7:B|1:4|14:1
34:B|3:8|12:B|1:8|1:6|8:B|1:8|1:6|5:B|1:6|1:8|12:B|1:8|1:6|1:8|1:B|3:A|1:6|1:8|9:B|1:A|1:6|1:8|1:A|2:4|1:A|2:B|1:A|1:B|1:8|1:6|1:8|2:B|1:8|1:6|1:8|1:B|1:A|2:B|1:A|1:4|4:1|1:4|1:8|11:B|1:A|1:4|11:1|1:4|1:A|5:B|1:6|1:3|14:1
49:B|1:A|1:6|1:8|6:B|1:8|1:6|1:8|5:B|2:8|8:B|2:A|1:B|1:A|2:8|1:A|1:B|1:A|1:B|2:A|1:6|1:8|1:A|7:B|1:8|1:6|1:8|1:A|2:4|1:6|5:B|1:8|4:6|1:8|5:B|1:6|1:3|4:1|1:2|1:4|1:A|10:B|1:4|1:2|12:1|1:4|1:6|1:8|1:A|1:6|1:4|1:3|15:1
50:B|1:8|2:6|1:8|2:B|1:A|2:6|1:8|3:B|1:A|3:B|1:6|1:8|2:B|8:A|3:8|1:A|1:B|4:A|3:8|6:B|2:6|1:8|1:A|1:6|2:3|1:4|4:B|1:A|2:B|2:A|2:B|1:A|4:B|1:4|6:1|1:2|1:6|1:A|8:B|1:6|1:3|14:1|1:3|2:4|1:3|1:2|16:1
32:B|1:A|18:B|1:A|1:8|4:6|2:8|6:B|1:A|1:B|1:8|2:6|1:A|4:B|3:A|3:8|5:A|1:B|2:A|1:8|2:6|1:8|2:A|1:8|2:6|1:8|1:A|1:8|1:4|3:3|1:6|1:A|13:B|1:6|1:2|7:1|1:2|1:4|1:6|1:A|3:B|1:A|1:8|1:4|1:3|36:1
53:B|1:A|2:8|4:A|4:B|1:A|3:B|2:8|1:6|1:8|1:A|1:B|2:A|3:6|2:8|1:A|1:B|8:A|3:6|1:8|2:6|3:A|1:7|5:3|1:6|1:A|10:B|1:A|1:6|1:3|10:1|1:2|5:4|1:3|38:1
60:B|1:A|2:B|1:A|6:B|1:8|3:6|1:8|2:6|3:8|1:7|1:8|6:A|1:B|4:A|2:8|4:A|1:7|7:3|1:4|1:6|8:B|1:6|1:4|1:2|56:1
62:B|1:A|5:B|1:A|3:B|1:A|3:8|2:A|1:8|1:6|2:3|1:6|5:A|1:B|2:A|4:B|1:A|1:B|1:8|1:7|10:3|1:4|6:6|1:4|1:3|58:1
36:B|1:A|12:B|1:A|3:B|1:A|7:B|1:A|2:B|1:A|2:B|1:A|5:B|2:A|1:B|2:A|1:7|1:5|1:3|2:5|1:7|1:8|4:A|1:B|1:A|4:B|1:A|1:6|1:4|11:3|1:2|2:1|2:2|62:1
53:B|2:A|5:B|2:A|2:B|1:A|5:B|7:A|1:8|1:7|5:5|1:6|1:8|5:A|4:B|1:8|1:7|1:3|1:2|2:3|1:5|8:3|1:2|65:1
53:B|2:A|5:B|1:A|2:B|1:A|2:B|1:A|4:B|6:8|1:A|1:8|1:7|2:5|1:4|1:6|1:8|4:A|1:B|5:A|1:B|1:A|1:7|1:4|3:3|1:5|4:3|2:5|1:3|1:5|5:4|1:3|59:1
2:A|3:B|1:A|2:B|1:A|33:B|1:A|2:B|1:A|1:B|1:A|4:B|1:A|1:B|6:A|1:B|1:A|3:B|1:8|1:A|2:B|1:A|3:8|2:6|2:8|1:6|1:8|1:6|1:5|1:7|1:8|1:A|1:8|5:A|5:8|3:A|1:6|1:4|2:3|2:5|4:3|1:7|1:6|1:8|1:A|2:B|1:A|1:8|1:6|1:4|1:3|57:1
31:B|1:A|4:B|1:A|14:B|1:A|1:B|1:A|3:8|1:A|1:8|1:B|1:A|3:B|4:A|3:8|5:A|6:8|2:A|1:8|5:A|4:8|3:6|1:8|1:A|1:6|1:4|1:2|1:3|2:5|1:3|1:4|1:8|3:A|6:B|1:A|1:6|1:4|12:1|1:2|3:3|1:2|39:1
3:B|1:A|4:B|1:A|26:B|1:A|2:B|1:A|3:B|1:A|6:B|3:A|7:8|1:A|4:B|1:A|2:B|1:8|1:6|1:8|1:6|1:A|4:B|2:A|7:8|2:A|12:8|1:A|1:8|4:5|1:4|1:8|1:A|1:B|2:A|2:B|1:A|5:B|1:8|1:4|9:1|1:3|1:4|2:6|1:8|2:6|1:4|1:3|37:1
3:A|6:B|1:A|7:B|1:A|7:B|1:A|1:B|1:A|5:B|1:A|14:B|1:A|1:B|1:8|2:6|1:A|2:B|1:A|1:8|1:6|1:8|3:A|1:6|3:A|5:8|5:A|5:8|2:A|1:8|3:A|4:8|1:A|2:6|1:B|1:A|3:8|1:A|1:7|2:3|1:7|1:8|5:A|3:8|1:A|5:B|1:8|1:3|7:1|1:4|1:6|1:A|6:B|1:6|1:4|36:1
23:B|1:A|4:B|1:A|2:B|3:A|5:B|1:A|7:B|3:A|1:6|1:8|3:B|1:A|2:B|1:A|1:6|1:8|1:B|2:A|2:B|1:8|1:6|1:8|1:6|1:8|1:B|5:A|1:6|2:A|4:8|1:6|11:8|2:A|4:8|2:5|1:6|1:8|4:A|3:8|2:6|1:8|1:B|1:A|3:B|1:6|1:3|2:1|3:2|1:4|1:8|9:B|1:A|1:4|13:1|1:3|1:4|2:6|2:4|1:2|15:1
4:B|2:A|4:B|1:A|1:B|2:A|16:B|1:A|3:B|3:8|1:B|1:A|2:B|1:A|4:B|1:A|1:B|1:A|2:8|2:B|6:A|2:8|1:A|1:8|3:A|2:8|1:A|1:8|7:A|1:6|2:A|3:8|1:A|2:8|1:A|1:6|1:8|1:A|1:B|1:A|1:8|1:A|2:4|1:A|1:B|1:A|1:8|1:6|1:A|2:4|1:8|1:A|1:8|1:A|9:8|4:B|1:A|1:4|2:1|2:2|1:3|1:6|11:B|1:6|1:3|11:1|1:3|1:6|1:A|3:B|1:8|1:4|1:2|14:1
3:A|7:B|2:A|3:B|1:A|3:B|2:A|3:B|1:A|3:B|2:A|3:B|2:8|1:A|1:8|1:A|7:B|1:A|3:B|1:6|1:8|2:B|1:A|5:B|1:A|1:6|1:A|3:B|2:8|3:6|4:A|3:8|1:6|6:8|2:6|6:8|1:6|1:A|2:8|3:A|2:8|1:A|1:6|1:7|1:A|1:B|1:8|2:A|1:6|1:8|2:B|1:8|1:A|1:8|1:6|2:A|3:B|1:4|1:2|1:1|2:2|1:4|1:A|11:B|1:A|1:4|10:1|1:2|1:6|6:B|1:8|1:4|14:1
1:A|7:B|2:A|7:B|3:A|5:B|3:A|4:B|2:8|3:A|1:8|5:B|2:A|3:B|1:A|1:8|2:B|2:A|6:B|1:8|1:A|3:B|1:8|1:A|3:6|3:B|2:A|1:B|1:8|1:6|3:A|2:8|1:A|1:6|5:8|2:A|1:6|1:A|1:8|2:7|2:A|5:8|1:A|1:8|1:A|6:8|1:A|1:6|1:A|2:8|2:A|3:8|4:5|1:6|2:A|1:B|1:A|9:B|1:6|1:2|9:1|1:4|1:A|7:B|1:6|14:1
5:B|4:A|6:B|2:A|8:B|1:A|6:B|2:8|1:A|1:B|1:A|1:8|4:B|2:A|4:B|1:A|1:6|1:B|2:A|6:B|1:A|1:C|1:8|3:B|1:A|1:8|1:A|1:6|1:8|2:A|1:8|3:A|8:8|2:6|3:8|3:A|1:6|2:A|1:7|1:4|1:7|1:B|1:A|1:C|2:8|1:6|3:B|1:A|2:8|5:A|3:8|2:A|1:6|2:8|5:C|2:6|2:8|2:C|2:8|1:A|4:B|1:6|1:2|9:1|1:4|1:A|7:B|1:6|1:2|13:1
3:B|13:A|3:B|1:A|2:B|4:A|6:B|1:A|4:8|1:A|3:B|2:A|6:B|1:6|2:A|7:B|1:A|1:8|1:A|3:B|1:A|1:C|1:8|1:6|3:A|1:6|3:8|1:6|2:A|5:8|2:6|6:8|2:6|5:A|4:8|1:6|4:A|3:8|4:A|1:8|1:C|1:A|2:B|2:A|1:6|1:3|3:5|1:7|3:A|2:8|2:C|2:8|1:A|3:B|1:6|1:2|9:1|1:4|1:A|7:B|1:6|14:1
1:B|3:A|8:B|1:A|2:B|1:A|4:B|3:A|1:B|1:A|4:B|4:A|1:B|1:A|1:8|4:B|2:A|7:B|2:A|7:B|2:A|1:8|1:A|2:B|1:A|1:8|1:C|2:8|3:B|4:A|1:6|2:A|1:B|1:A|2:8|1:A|2:6|1:A|4:8|2:A|1:6|1:A|1:6|1:4|1:7|1:6|3:8|1:6|1:7|5:A|9:8|4:A|1:7|4:3|1:4|1:A|11:B|1:A|1:4|10:1|1:3|1:6|6:B|1:A|1:4|8:1|1:2|2:1|1:2|2:1
2:A|3:B|1:A|4:B|2:A|7:B|4:A|6:B|2:A|5:B|1:A|2:B|3:A|6:B|2:A|2:8|7:A|1:8|4:A|3:8|1:C|5:A|2:8|2:6|5:8|1:A|1:8|2:6|1:A|4:8|2:A|1:6|2:A|2:4|1:7|1:8|1:A|1:8|1:7|1:4|1:A|4:B|2:8|2:6|6:8|2:A|1:8|1:7|4:3|1:5|1:6|10:B|1:A|1:6|1:4|11:1|1:4|1:6|4:B|1:A|1:4|1:2|6:1|2:2|1:1|1:2|1:3|2:5|1:C
5:A|2:B|4:A|1:B|2:A|2:B|2:A|1:8|1:A|8:B|2:A|3:B|1:A|4:B|1:A|8:B|2:A|1:B|1:8|2:6|1:8|2:B|1:A|1:C|2:8|1:B|2:A|1:6|1:4|1:6|1:8|1:A|1:8|5:A|1:8|2:6|1:8|1:6|5:8|2:6|7:8|1:6|8:8|1:C|1:5|1:6|5:A|4:8|4:A|1:6|1:8|1:B|1:6|1:3|1:5|4:3|1:5|1:8|2:B|1:A|6:B|1:A|1:4|2:3|11:1|1:3|1:4|2:6|2:4|5:1|2:2|2:3|1:5|1:7|5:C
16:A|2:8|1:A|7:B|1:A|1:8|1:A|3:B|1:A|3:B|1:A|1:8|1:A|7:B|1:A|1:8|3:B|1:A|1:8|3:6|3:A|3:B|1:8|2:4|1:7|1:8|1:A|2:6|1:B|1:A|1:B|1:A|1:B|6:8|2:6|1:8|2:6|10:8|2:C|3:8|1:7|2:C|1:7|1:8|5:A|1:6|7:A|1:6|1:8|1:7|3:5|4:3|1:4|1:6|1:A|1:B|1:A|3:B|1:A|1:8|1:4|3:3|2:2|11:1|2:2|2:1|2:2|1:3|2:5|1:7|8:C|2:D
13:A|1:B|1:A|1:8|1:A|1:B|1:A|4:B|2:A|2:8|9:A|1:8|2:A|6:B|1:A|1:6|15:A|5:8|1:A|4:8|1:B|2:A|1:8|1:A|3:8|2:A|1:8|1:A|2:6|4:A|2:8|1:6|1:8|1:C|1:6|1:C|3:5|1:C|1:4|1:5|1:C|1:3|1:4|1:8|4:A|1:8|1:6|7:8|2:C|4:5|4:3|1:5|1:4|1:6|3:A|1:6|1:7|2:5|2:3|2:5|2:3|8:1|2:2|1:3|2:5|1:7|16:C
1:8|17:A|5:B|1:A|1:8|1:A|5:B|1:A|2:B|1:A|1:8|4:B|1:A|2:B|2:A|1:8|9:A|2:8|2:A|2:8|4:A|1:6|4:A|5:8|1:C|3:8|1:A|2:8|4:6|1:8|1:6|6:8|1:6|2:8|2:4|1:7|1:E|1:5|1:3|1:E|1:5|1:3|1:4|1:6|1:A|3:B|1:6|1:8|3:B|1:A|1:6|1:4|1:3|1:C|1:5|2:2|1:3|1:5|4:3|1:5|15:3|1:2|2:3|3:5|1:7|13:C|1:D|6:C|2:D
3:7|2:6|2:8|18:A|5:B|1:A|2:B|1:8|1:A|7:B|1:A|1:B|1:8|9:B|2:8|1:B|2:A|1:B|1:A|5:6|7:A|2:8|4:A|1:8|1:D|1:9|3:8|1:6|1:8|6:6|1:8|1:7|1:6|3:8|3:C|1:7|1:C|1:E|2:C|1:7|1:C|2:8|1:A|1:8|1:7|3:8|1:7|1:C|2:7|1:C|1:E|1:5|2:3|2:5|4:3|1:5|7:3|4:5|1:7|18:C|3:E|3:F|1:E|1:D|5:C
6:7|1:6|1:7|3:6|1:8|22:A|9:B|1:8|1:A|8:B|1:A|1:6|5:B|3:6|1:7|1:6|1:A|3:B|2:A|1:B|3:A|1:8|2:A|1:8|1:C|1:7|2:C|4:8|5:6|2:8|3:6|1:C|3:E|1:D|2:C|1:E|1:D|2:C|1:D|3:C|1:7|1:C|1:D|3:7|4:5|1:7|1:E|1:7|3:5|1:7|3:3|5:5|20:C|2:E|11:F|2:E|4:C
14:7|2:6|1:8|36:A|1:6|1:8|3:A|1:B|1:A|5:6|4:B|4:A|1:8|1:C|3:A|1:C|2:D|1:E|2:C|1:A|1:C|2:A|2:8|1:A|1:6|2:A|1:8|1:6|1:8|1:7|5:F|1:3|1:C|1:E|6:5|2:7|1:E|8:C|2:E|1:7|25:C|2:E|18:F|3:E|2:D
2:6|1:7|1:6|1:7|1:6|13:7|1:8|30:A|4:8|9:A|2:8|4:A|5:8|1:C|4:8|2:9|1:D|1:C|1:A|1:8|1:7|1:C|4:8|1:6|3:8|1:7|1:8|1:6|1:E|4:F|1:C|1:3|1:E|1:5|2:3|1:4|1:7|1:6|3:8|1:C|1:7|1:5|25:C|2:E|27:F|4:E
1:A|1:8|6:6|10:7|1:8|9:A|1:8|2:6|2:8|15:A|4:8|1:A|3:8|14:A|1:8|6:A|3:8|2:C|3:A|3:C|7:8|1:C|3:8|1:C|1:D|2:E|1:C|1:7|2:C|1:7|10:8|16:C|3:E|29:F|6:E|2:F|2:E
5:B|2:A|1:8|5:6|3:7|1:6|10:A|1:8|6:7|1:6|3:7|2:6|1:8|1:6|2:8|1:A|6:8|1:A|6:8|20:A|3:8|5:A|2:C|12:8|3:C|1:E|3:C|12:8|5:C|5:E|30:F|3:E|1:C|1:7|2:5|4:3|1:C|3:E|2:F
10:B|3:A|2:8|11:A|1:8|1:6|14:7|7:4|1:7|4:C|3:8|3:A|1:8|11:A|1:8|13:A|4:C|4:8|1:6|6:8|2:C|1:E|2:C|2:8|2:6|4:8|1:6|2:7|2:4|1:7|1:E|10:F|1:C|5:5|1:C|14:F|3:E|2:C|1:7|1:5|12:3|1:5|1:D|2:E|1:F
1:A|2:B|1:A|9:B|12:A|1:8|1:6|14:7|3:4|1:1|1:3|1:4|2:7|3:C|2:7|3:6|1:7|3:C|2:7|2:6|1:8|1:C|1:E|1:8|5:6|1:8|4:6|1:8|2:C|1:8|2:6|5:C|2:6|3:7|1:6|5:8|3:C|1:E|3:4|2:5|6:C|1:5|4:3|8:F|1:E|1:5|3:3|2:5|2:3|1:5|1:E|6:F|2:E|1:D|1:C|1:7|1:5|4:3|2:4|1:5|7:3|2:5|1:C|2:E|4:F|1:E
1:8|2:6|3:8|1:A|5:B|12:A|1:8|1:6|1:7|1:6|1:8|3:6|2:8|3:A|1:8|1:6|1:7|2:4|2:3|2:4|3:7|1:C|1:E|1:7|2:6|1:4|2:7|1:4|1:7|2:C|1:7|1:4|2:7|1:C|1:E|1:C|2:6|3:7|1:6|2:4|4:7|1:C|1:E|1:C|1:7|1:4|2:C|2:E|3:5|1:3|1:2|1:3|2:8|1:6|4:8|3:C|3:3|1:5|2:C|4:5|2:C|1:5|3:3|1:C|6:F|1:E|4:5|1:4|4:5|1:7|1:4|2:E|1:D|1:C|1:5|9:3|1:4|1:6|2:8|1:6|1:7|1:5|2:C|2:E|1:F|3:E|2:C|1:5|2:3|2:5
3:B|2:A|1:8|4:6|13:A|2:6|1:7|1:6|1:8|1:A|3:B|6:A|3:6|1:4|1:6|1:7|4:6|1:8|2:C|1:7|3:6|1:7|1:6|2:7|3:C|1:7|1:4|1:7|1:C|1:E|1:C|3:7|1:6|9:7|1:E|1:C|1:7|1:6|2:C|1:E|1:C|3:5|3:3|1:6|6:8|2:C|1:6|3:3|1:5|1:C|1:5|4:3|1:5|1:C|1:7|1:5|2:4|1:7|1:E|4:F|1:E|1:C|6:7|5:6|1:8|1:4|11:3|1:7|1:8|2:6|3:7|1:C|2:E|1:C|2:5|9:3|1:5
6:B|1:A|2:B|13:A|1:8|1:6|1:7|1:6|1:8|1:A|4:B|1:A|1:8|1:A|1:B|1:A|1:8|2:B|3:A|2:8|1:A|2:8|1:A|1:C|1:A|1:6|1:8|6:6|1:8|2:C|1:7|2:6|1:C|1:E|1:6|3:7|3:6|6:7|1:6|2:C|1:7|1:6|2:C|1:E|1:C|4:5|2:3|1:6|6:8|2:C|1:6|2:4|1:5|1:7|1:C|5:4|1:7|1:C|1:8|3:6|1:7|1:C|4:E|1:7|1:A|10:B|2:8|1:7|4:3|2:5|1:7|1:C|3:E|1:C|1:7|1:6|2:8|3:A|1:7|14:3
8:B|13:A|2:6|1:7|1:6|2:8|2:A|3:B|1:A|1:8|1:A|1:B|2:8|5:B|1:8|1:A|3:B|1:A|1:6|1:A|2:8|2:A|2:8|2:6|1:8|2:C|2:6|1:8|1:A|1:C|13:6|1:8|1:C|1:A|1:8|1:6|7:C|1:5|1:7|1:4|1:6|2:8|1:6|4:8|1:C|1:6|2:7|1:6|1:8|1:C|1:7|1:8|4:A|2:8|4:A|1:C|4:E|1:C|11:B|1:A|1:6|1:8|1:C|2:E|2:F|3:E|1:C|1:5|1:7|1:A|7:B|1:6|12:3|2:5
6:B|13:A|2:8|1:6|1:7|1:6|4:8|4:6|1:8|1:C|5:8|1:A|3:B|2:A|4:B|1:6|2:8|1:A|2:B|3:A|3:8|3:A|1:B|1:A|1:8|1:A|9:8|3:6|1:8|1:B|1:8|2:6|8:C|1:7|1:4|4:6|1:8|1:C|2:8|1:C|2:6|1:7|1:6|3:8|4:A|3:8|4:A|1:8|4:E|1:C|1:A|1:8|1:6|1:8|1:6|5:7|2:5|1:7|3:C|2:5|6:3|1:4|1:A|7:B|1:6|12:3|2:5
5:B|13:A|1:8|2:6|1:7|1:6|1:8|1:A|8:B|1:A|5:8|8:6|2:8|5:A|1:B|2:A|1:8|1:A|2:8|2:A|2:B|1:A|15:8|1:B|1:8|1:6|1:8|9:C|1:5|2:6|5:8|2:C|4:6|2:8|1:C|7:8|2:6|2:7|1:C|4:F|1:E|2:4|1:7|1:6|2:8|3:A|4:B|1:7|2:C|1:5|2:3|1:5|5:3|1:8|6:B|1:A|1:7|6:3|3:5|1:C|2:E|2:F
1:6|1:8|13:A|3:8|2:6|1:7|1:6|1:8|1:A|5:B|1:A|10:B|2:A|2:B|3:A|3:8|2:C|3:8|2:6|1:8|3:A|1:8|3:A|1:8|1:A|1:C|1:A|4:8|1:6|8:8|1:A|2:8|9:C|2:7|2:6|1:8|1:C|1:8|1:6|2:C|2:8|1:6|4:7|4:C|4:7|3:6|1:C|1:7|1:D|3:E|1:8|1:6|1:A|9:B|1:A|1:4|1:3|2:C|1:5|7:3|1:7|1:A|5:B|1:8|1:4|2:5|1:7|1:C|2:E|3:F|2:E|2:C|1:5
1:6|1:7|1:6|1:8|12:A|1:8|2:6|1:7|1:6|1:8|1:A|16:B|2:A|7:B|1:A|1:8|1:A|2:8|1:A|1:8|1:A|1:8|1:C|2:A|4:8|2:6|1:A|2:C|1:8|8:6|1:8|2:C|1:A|1:8|2:6|1:7|3:C|1:E|5:C|1:7|6:8|2:C|1:8|7:6|4:8|5:A|1:8|2:5|1:7|3:E|1:D|1:7|1:6|9:B|1:7|3:3|2:C|1:5|7:3|1:7|1:8|1:A|2:8|1:C|2:E|2:F|3:E|2:C|7:5
1:A|5:8|9:A|5:6|1:8|1:A|15:B|1:A|1:8|1:A|7:B|1:A|1:8|4:A|5:8|1:A|1:8|1:A|2:B|1:A|2:8|1:A|3:8|1:A|5:8|2:6|2:B|3:8|2:6|4:C|2:D|1:E|6:C|3:8|4:C|2:8|1:7|1:6|1:8|1:6|2:7|8:A|1:7|3:5|4:E|1:C|1:7|1:A|6:B|1:A|1:8|1:5|4:3|2:C|1:5|2:3|2:5|1:C|2:E|1:F|5:E|1:C|2:5|2:3|10:5
3:8|1:6|3:8|7:A|1:8|1:6|2:7|5:6|1:8|3:A|10:B|1:8|1:6|1:A|7:B|2:8|5:A|3:8|2:A|1:8|1:A|2:B|1:A|3:8|1:A|5:8|2:6|1:8|1:A|2:B|2:8|2:6|1:8|1:6|2:C|2:E|1:C|2:E|3:C|1:E|2:C|3:8|5:C|2:8|1:7|2:8|1:6|1:7|1:8|6:A|1:8|4:5|1:C|4:E|1:D|1:8|1:A|4:B|1:A|1:7|2:3|2:5|1:7|2:C|3:E|3:F|2:E|1:C|2:5|9:3|10:5
2:8|3:6|3:8|4:A|1:8|2:6|1:7|1:6|2:8|3:A|2:8|9:6|2:8|1:A|1:8|2:6|1:A|6:B|1:A|2:8|6:A|2:8|1:A|1:6|2:A|1:B|1:A|8:8|6:B|2:8|1:6|1:8|4:6|2:C|2:E|6:C|1:E|3:C|1:6|7:C|1:8|1:7|2:8|1:6|1:7|1:6|5:A|1:6|6:5|1:D|5:E|4:C|4:E|2:F|6:E|2:C|1:5|14:3|11:5
5:6|4:8|2:A|1:8|2:6|1:7|1:6|2:8|12:B|4:A|2:8|1:7|2:4|1:7|3:6|5:8|4:A|4:8|2:A|1:8|4:A|2:8|1:6|3:8|1:6|1:A|7:8|1:6|1:8|1:D|1:B|3:6|1:C|3:E|2:C|1:E|3:C|1:E|13:C|1:6|2:8|1:6|1:7|4:8|3:C|4:E|9:F|1:E|2:C|3:5|8:3|2:C|1:5|11:3|14:5
8:6|3:8|2:6|1:7|1:6|2:8|18:B|2:8|7:A|1:8|11:6|4:8|1:A|9:8|2:6|7:8|3:D|2:8|1:6|10:C|1:E|13:C|1:E|1:C|2:7|1:5|2:C|2:E|2:F|3:E|1:D|2:C|2:7|1:D|5:E|1:D|14:3|2:C|1:5|10:3|14:5
4:8|7:6|2:7|1:6|2:8|18:B|2:8|1:A|1:B|3:A|3:B|1:A|1:6|1:8|4:A|1:6|2:8|1:6|1:8|1:A|1:6|3:8|16:6|1:8|1:E|4:F|1:E|2:C|9:E|1:C|1:E|1:C|1:D|10:C|3:E|1:F|2:E|1:D|1:C|8:7|3:5|1:D|6:E|15:3|2:C|1:5|7:3|10:5|1:7|1:C|2:E|2:F
1:6|5:8|3:6|3:4|1:6|2:8|18:B|1:A|2:8|2:B|4:A|2:B|3:8|3:A|5:8|5:A|4:8|1:6|3:8|2:6|2:8|3:A|2:8|1:B|8:E|1:C|1:E|6:C|1:D|2:E|1:D|1:C|1:D|9:C|3:E|2:D|1:E|1:D|9:7|3:5|1:C|6:E|1:D|15:3|2:C|1:7|2:3|1:5|1:3|5:5|1:7|1:C|2:E|4:F|3:E|1:C|1:7
2:6|4:8|2:6|1:7|3:4|1:6|1:8|19:B|2:8|2:A|2:B|5:A|1:6|1:8|4:A|5:8|5:A|4:8|1:6|4:8|1:A|2:8|1:B|1:8|1:B|3:8|1:D|5:E|2:D|5:C|2:D|2:C|1:9|1:E|1:D|1:C|2:D|1:C|1:D|4:C|1:D|1:C|1:D|1:F|1:E|1:D|3:E|1:C|10:7|2:5|1:D|6:E|1:C|14:3|1:5|2:C|1:7|1:5|1:7|2:C|1:E|5:F|2:E|2:C|7:5
1:8|7:6|2:4|1:6|1:7|2:4|1:7|2:6|2:8|4:A|9:B|1:A|2:8|5:B|3:A|1:8|1:6|4:A|5:8|1:A|1:8|4:A|8:8|1:A|2:8|8:B|1:D|3:E|1:C|1:8|6:C|1:8|1:6|2:7|1:8|1:C|1:9|1:C|3:D|4:C|4:D|2:E|2:D|2:E|1:9|1:C|12:7|7:E|1:5|5:3|5:5|1:7|1:C|3:E|1:F|1:E|1:C|3:F|1:E|2:C|14:5
5:6|2:7|2:4|3:6|2:A|3:8|11:6|1:8|4:A|1:8|1:A|5:B|3:A|2:6|4:A|5:8|1:A|1:8|3:A|1:8|1:6|4:8|2:6|2:8|2:B|1:A|1:8|3:6|1:8|1:A|2:C|2:E|1:B|2:6|5:C|1:7|1:6|1:7|2:4|1:6|1:4|1:6|1:C|3:E|2:D|5:E|4:C|2:9|2:D|3:C|1:9|1:C|8:7|1:D|1:E|5:D|3:C|3:E|7:F|3:E|1:C|1:E|1:D|1:C|19:5
6:6|2:4|3:6|4:A|9:B|2:A|2:8|3:6|2:7|3:6|1:8|1:6|1:8|2:A|2:8|1:6|1:8|4:A|3:8|1:A|4:8|2:A|2:8|1:6|2:8|1:6|3:8|1:B|1:8|8:6|1:A|1:C|1:D|1:B|3:6|4:C|2:4|1:7|1:4|1:7|1:4|1:6|2:7|1:8|3:C|1:D|2:C|1:D|3:C|2:8|2:7|2:8|2:C|1:8|7:C|1:D|3:E|10:F|2:E|2:C|1:7|11:5|1:E|1:D|1:C|18:5
3:6|4:4|3:6|5:A|14:B|1:A|2:8|4:A|2:8|2:6|1:8|1:7|3:4|1:7|3:6|2:8|2:A|1:8|1:A|3:8|1:A|7:8|1:A|3:8|2:6|4:8|2:6|2:8|1:B|1:A|2:8|1:6|1:7|2:C|2:6|3:7|1:6|1:7|1:6|1:7|1:4|1:6|1:8|1:C|5:D|1:C|4:8|1:6|4:7|1:C|1:7|1:C|1:E|8:F|3:E|1:D|8:E|1:5|1:3|14:5|1:C|1:D|1:C|17:5
1:6|2:7|3:4|3:6|8:A|2:B|1:A|8:B|1:A|2:8|10:A|1:8|1:6|1:8|1:6|3:8|2:6|1:8|2:C|1:A|2:8|3:C|1:8|2:7|4:6|3:C|10:6|3:C|2:7|1:4|1:7|1:C|1:7|7:4|2:7|1:4|2:6|1:C|4:D|1:C|4:8|2:6|1:4|1:7|2:4|1:7|1:C|2:8|4:D|3:9|4:C|1:7|1:8|4:C|1:D|2:E|1:D|16:5|2:D|1:C|16:5
2:4|1:7|3:4|2:6|11:A|8:B|1:A|3:8|9:A|2:8|2:A|6:8|1:A|1:B|2:8|4:A|1:B|1:8|4:6|1:8|1:6|1:A|1:C|1:8|11:6|2:C|1:7|2:4|1:7|1:C|1:7|3:4|1:5|4:4|1:7|1:4|1:7|1:6|1:8|1:C|3:D|1:C|3:8|3:6|2:7|2:6|1:7|2:C|2:8|2:D|4:9|4:C|3:8|2:C|2:7|1:C|2:E|1:C|16:5|2:D|1:C|15:5
4:4|3:6|13:A|6:B|1:A|2:6|1:8|9:A|1:8|1:6|1:8|1:A|1:8|3:6|5:8|1:A|1:6|2:A|1:8|1:A|1:B|1:8|3:6|2:8|1:6|1:A|1:C|1:8|11:6|1:A|1:8|1:7|1:4|2:6|1:C|1:7|8:4|1:6|1:4|1:7|1:6|1:8|1:C|3:D|4:8|4:6|1:4|2:6|1:7|1:8|1:C|2:8|1:9|2:D|6:9|5:8|1:C|3:7|1:D|2:E|1:C|13:5|2:7|1:4|2:E|1:C|12:5|1:7|1:C
1:4|1:3|1:4|3:6|15:A|4:B|1:A|2:6|1:8|9:A|1:8|1:6|3:8|2:A|2:6|5:8|1:A|1:6|4:A|1:B|1:8|1:6|1:8|1:6|1:8|2:6|1:8|1:B|8:6|1:8|2:6|1:4|1:A|1:8|1:7|2:4|1:6|1:C|1:7|8:4|1:6|1:4|1:7|1:6|1:8|1:C|2:D|1:C|1:6|3:8|4:6|1:4|1:7|1:6|1:7|1:8|1:C|1:7|1:6|1:9|3:D|4:9|1:C|6:8|3:7|1:C|2:E|1:D|12:5|1:6|2:A|1:8|1:7|1:C|1:E|1:C|3:5|2:7|2:C|1:D|2:E|3:F
1:3|3:4|2:8|17:A|2:B|1:8|2:6|10:A|1:6|2:8|4:A|2:6|1:7|2:8|1:A|1:8|5:A|1:8|1:B|3:8|3:6|1:8|1:A|1:B|1:A|7:6|4:4|1:C|1:8|1:7|2:4|1:7|1:C|1:8|2:4|3:7|3:4|1:6|2:4|1:6|1:8|1:C|1:D|1:E|1:C|1:6|3:8|4:6|2:7|1:6|1:7|2:C|1:7|1:8|1:9|3:D|4:9|7:8|4:7|2:E|1:D|11:5|1:4|1:8|3:A|1:6|1:7|1:D|4:E|6:F|2:E|2:C
10:4|1:7|3:6|2:8|7:A|1:B|1:A|2:6|10:A|1:8|1:6|1:8|5:A|1:8|4:6|1:A|1:8|1:C|1:8|2:A|1:8|2:B|2:8|3:6|1:8|1:6|1:A|1:B|1:8|1:6|3:8|2:6|4:4|1:6|1:C|1:6|1:7|2:4|1:7|2:C|1:7|2:4|2:7|3:4|1:6|2:4|1:6|2:C|2:D|1:C|1:6|2:8|1:C|1:8|4:6|1:4|1:7|1:8|1:C|1:8|1:7|1:6|1:9|4:D|3:9|7:8|1:6|2:7|1:C|2:E|1:D|5:5|1:7|2:5|2:C|2:E|1:C|3:7|1:E|4:F|1:E|1:F|2:E|1:C|6:7|1:5
1:6|1:4|1:6|2:A|2:8|3:6|10:4|4:6|3:8|10:A|1:8|1:6|1:8|4:A|3:8|3:6|1:8|2:A|3:8|1:B|1:8|2:A|1:8|2:6|2:8|1:6|1:8|2:B|1:A|4:6|4:4|1:7|1:A|1:8|1:7|3:4|1:7|1:6|1:C|1:6|2:4|2:7|3:4|2:7|1:4|1:8|2:C|3:E|3:6|2:C|1:8|3:6|2:7|2:C|1:6|2:7|8:D|1:9|6:8|2:6|1:8|1:C|1:D|5:E|9:F|1:E|4:C|3:7|2:E|1:D|3:7|4:5|1:7|2:5
1:4|1:8|15:A|2:8|3:6|3:4|3:7|7:6|1:8|1:A|3:8|4:A|3:8|4:6|1:8|2:A|1:8|1:A|1:8|1:A|1:6|1:A|1:8|2:6|2:8|1:6|1:8|1:A|1:B|1:C|2:6|5:4|1:7|1:8|1:A|2:7|3:4|2:7|2:C|1:7|1:4|2:7|3:4|3:7|1:C|1:8|1:C|1:D|1:E|1:D|1:8|1:6|2:8|3:C|1:8|4:C|1:8|2:7|1:C|9:D|1:C|4:7|3:5|1:C|7:F|1:E|1:C|1:7|15:5|1:C|1:E|1:D|4:7|2:5|3:7
1:8|21:A|3:6|2:A|1:8|1:A|2:8|1:6|1:8|2:6|1:7|8:6|4:8|3:6|1:8|4:A|16:8|1:7|1:6|2:7|1:8|2:A|1:6|1:7|4:4|2:7|1:6|2:C|3:7|3:4|1:7|1:8|2:C|1:8|1:D|3:E|1:C|1:8|2:6|4:8|1:C|1:8|3:7|1:5|1:7|1:E|10:F|1:C|3:7|1:6|1:8|1:C|2:9|7:E|18:5|1:C|1:E|1:D|4:7|1:5|3:7
22:A|2:6|1:8|10:A|1:8|1:6|3:8|4:6|1:7|2:6|1:7|2:6|1:4|1:7|1:8|12:6|2:7|2:4|2:7|6:C|2:7|9:4|2:7|2:C|4:7|2:C|2:7|1:C|5:E|1:C|1:8|4:6|3:8|1:6|1:5|1:7|1:5|1:E|3:F|2:E|7:D|2:9|2:C|4:9|1:D|1:E|1:D|4:E|1:D|18:5|1:C|1:E|1:D|7:7
21:A|3:6|1:8|10:A|1:6|2:8|2:A|6:8|2:6|2:8|1:4|1:7|1:6|2:8|5:6|1:8|2:6|2:7|6:4|6:7|3:4|2:7|4:4|2:3|3:5|6:C|1:6|1:7|1:C|1:D|6:E|1:C|1:8|5:6|2:7|1:5|1:7|1:9|1:D|3:E|7:D|1:9|2:D|7:9|1:D|7:E|1:C|18:5|1:C|1:E|1:D|6:7
21:A|3:6|10:A|3:8|4:A|8:8|1:6|1:7|1:6|2:8|1:A|1:8|3:6|1:8|1:A|1:8|2:6|3:4|1:7|2:4|3:7|1:4|1:7|4:4|1:7|1:E|1:D|1:7|8:4|5:7|1:4|1:7|1:C|9:E|1:D|7:C|3:E|1:D|1:E|1:D|2:E|6:D|2:9|1:D|8:9|1:D|7:E|1:7|18:5|1:C|2:E|1:C|4:7
20:A|3:6|1:8|3:A|2:8|5:A|1:6|2:8|4:A|4:8|2:6|3:8|1:A|1:8|2:6|2:8|1:6|3:8|1:6|1:7|2:6|14:4|1:7|4:E|1:8|9:4|2:7|2:4|1:C|1:E|1:F|11:E|4:D|2:E|1:F|1:E|2:D|3:E|10:D|5:9|1:D|1:9|2:D|7:E|1:7|18:5|1:C|2:E|4:7
19:A|1:8|3:6|2:A|1:8|1:A|4:8|2:A|1:8|1:6|1:8|4:A|5:8|2:6|3:8|1:A|1:8|3:6|1:8|7:6|15:4|2:E|1:F|3:E|1:C|1:7|5:4|5:7|3:E|1:F|17:E|1:F|1:E|2:D|4:E|12:D|2:9|1:D|2:9|8:E|1:D|18:5|1:7|1:D|2:E|1:C|2:7
19:A|3:6|1:8|3:A|7:8|1:6|2:8|4:A|5:8|1:6|2:8|1:6|1:8|2:A|3:6|2:8|2:6|17:4|1:7|2:E|2:F|5:E|1:D|1:C|2:7|4:C|2:E|2:F|1:E|1:F|20:E|1:D|4:E|16:D|1:9|1:D|8:E|1:7|18:5|1:7|3:E|2:C
19:A|3:6|1:A|9:8|2:6|2:8|4:A|2:8|2:6|1:8|1:6|2:8|1:6|4:8|5:6|2:4|1:6|15:4|1:8|1:E|2:F|2:E|5:F|4:E|1:D|4:E|2:F|1:E|2:F|17:E|1:F|1:E|2:D|4:E|16:D|1:9|1:E|1:D|6:E|1:D|16:5|3:7|1:C|4:E
2:6|2:8|14:A|1:8|3:6|10:8|3:6|3:8|1:A|1:8|2:6|2:8|1:6|4:8|2:A|2:8|2:6|1:4|2:6|1:7|11:4|7:7|1:8|1:E|1:F|2:E|3:F|1:E|1:D|5:C|2:7|2:C|3:E|2:F|17:E|1:F|7:E|18:D|1:E|1:D|6:E|1:7|4:5|3:7|5:C|1:D|4:E|5:F|1:E
4:4|8:6|2:8|1:A|2:8|1:A|1:8|3:6|9:8|4:6|5:8|1:6|3:8|1:6|1:8|1:A|1:8|1:A|3:8|6:6|1:7|9:4|1:6|1:7|1:6|1:8|4:A|1:C|1:6|1:A|3:E|1:F|1:E|1:C|2:7|2:C|1:7|1:4|2:7|3:4|1:7|1:C|1:D|1:E|1:F|9:E|1:D|4:C|1:D|3:E|1:F|7:E|17:D|1:E|1:D|3:E|6:D|5:E|12:F|3:E|1:F
2:6|12:4|2:7|8:6|7:8|5:6|1:8|4:6|6:8|1:A|2:8|1:6|1:7|1:4|2:6|1:7|1:6|1:7|3:4|1:6|1:7|5:4|1:7|2:8|1:A|1:6|2:7|1:6|2:C|1:8|1:C|3:E|1:C|1:7|1:4|1:7|1:C|2:7|2:4|1:7|3:4|1:5|1:7|1:C|1:E|1:F|8:E|8:C|2:E|1:F|7:E|14:D|7:E|12:F|4:E|1:D|2:C|1:9|1:C|2:7|1:C|3:7|1:E
10:8|5:6|1:7|1:4|2:3|9:4|11:6|8:8|1:A|1:8|5:6|2:7|1:6|4:4|1:6|5:4|1:7|1:6|1:A|1:8|1:7|5:4|1:8|1:C|1:6|2:E|1:C|2:4|1:7|2:C|1:7|1:5|5:4|3:5|1:C|1:D|2:F|6:E|3:C|4:7|3:C|1:E|1:F|7:E|1:D|7:E|21:F|1:D|19:7
3:8|12:A|10:6|1:7|12:4|2:7|4:6|1:8|3:A|2:8|3:6|4:8|9:6|1:4|1:7|1:8|1:C|1:7|7:4|1:C|1:8|2:C|1:7|2:4|1:7|1:C|5:7|1:4|1:7|1:5|5:C|1:E|1:F|5:E|1:D|1:C|8:7|1:C|1:D|1:E|1:F|2:E|8:F|4:E|4:F|3:E|6:D|9:E|19:7
2:8|2:A|1:8|9:A|4:6|2:8|9:6|2:4|5:6|5:4|2:7|1:6|2:8|4:6|2:4|1:5|1:C|1:5|1:7|1:C|1:7|9:4|1:7|1:C|1:7|8:4|1:7|1:C|1:7|4:4|1:7|1:C|1:7|3:4|3:5|6:C|1:E|1:F|5:E|1:C|9:7|2:C|1:E|1:F|2:E|6:F|1:E|1:D|4:C|14:D|8:E|1:D|18:7
6:8|4:A|2:8|1:A|1:6|2:4|1:6|3:8|23:6|1:8|1:A|7:6|2:7|2:4|2:7|10:4|1:C|1:7|8:4|1:5|1:C|1:7|4:4|1:7|1:C|1:5|2:3|9:5|1:7|1:C|1:F|5:E|1:C|10:7|1:C|2:E|1:F|3:E|1:F|1:E|2:F|1:D|1:9|4:C|1:9|12:D|1:E|1:D|8:E|18:7
13:8|3:4|1:6|4:8|6:6|1:7|1:4|14:6|1:8|1:A|1:6|5:8|1:6|2:8|1:6|1:7|1:8|2:7|8:4|1:7|1:A|1:6|8:4|1:7|1:A|1:7|4:4|1:7|1:C|1:7|1:4|2:5|6:C|2:5|1:7|1:C|1:F|5:E|1:C|10:7|1:C|2:E|1:F|3:E|1:F|2:E|1:F|1:E|1:9|3:C|1:7|1:C|13:D|9:E|1:D|17:7
8:8|1:A|3:8|1:6|2:4|5:6|2:8|5:6|1:4|14:6|3:8|1:6|5:8|1:6|5:8|2:7|1:6|7:4|1:7|2:8|8:4|1:8|1:A|1:7|4:4|1:7|1:C|2:7|6:C|4:5|1:7|1:C|2:F|4:E|1:C|10:7|1:C|1:D|1:E|1:F|6:E|1:F|1:E|1:D|2:C|1:7|3:C|12:D|3:E|1:F|1:E|3:F|2:E|1:C|16:7
10:8|1:A|1:6|2:4|6:6|2:8|4:6|2:4|12:6|1:4|5:6|4:8|2:6|1:8|2:6|4:7|8:4|1:7|2:8|1:6|6:4|1:7|1:C|1:8|1:7|4:4|1:7|8:C|1:7|4:5|1:C|1:D|2:F|3:E|1:D|1:C|10:7|1:C|1:D|2:E|1:F|3:E|1:F|2:E|1:F|1:E|1:D|5:C|13:D|3:E|1:F|1:E|4:F|1:E|1:C|13:7|2:C
10:8|1:6|3:4|6:6|2:8|4:6|2:4|12:6|1:4|2:6|2:7|1:6|4:8|5:6|2:4|2:7|8:4|2:7|1:8|1:A|1:6|4:4|1:7|1:A|1:8|1:7|5:4|1:7|6:C|2:7|5:5|1:C|1:E|2:F|4:E|2:C|8:7|2:C|3:E|1:F|6:E|1:F|1:E|1:D|1:9|4:C|14:D|3:E|1:F|1:E|4:F|1:E|1:C|4:7|1:C|7:7|2:C
10:8|3:4|9:6|1:8|2:6|3:4|11:6|2:4|2:6|1:7|2:6|3:8|2:6|1:8|1:6|1:8|1:6|2:4|1:7|11:4|1:7|1:8|2:C|2:8|2:C|1:8|1:7|6:4|1:7|5:C|1:7|7:5|1:C|1:E|2:F|4:E|3:C|6:7|3:C|3:E|2:F|3:E|1:F|1:E|2:F|1:E|2:D|2:9|15:D|1:E|1:F|2:E|1:F|1:E|4:F|1:D|2:C|1:7|5:C|2:7|4:C
9:8|1:6|2:4|13:6|1:7|13:6|1:4|3:6|1:7|4:6|1:8|3:6|3:8|1:6|13:4|2:7|1:6|1:8|1:C|2:8|1:6|2:7|6:4|1:7|5:C|1:5|3:7|1:5|1:7|2:C|2:E|2:F|5:E|10:C|1:D|4:E|1:F|3:E|1:F|2:E|2:F|20:D|1:E|2:F|1:E|1:F|1:E|4:F|1:9|3:C|1:7|6:C|2:9|1:C
8:8|1:6|3:4|12:6|2:7|12:6|2:4|2:6|1:4|11:6|1:8|2:6|15:4|5:7|3:4|1:6|1:8|3:4|1:5|13:C|2:E|3:F|4:E|1:D|8:C|1:D|5:E|1:F|4:E|1:F|1:E|2:F|1:E|20:D|1:E|2:F|1:E|5:F|1:E|2:9|4:C|2:9|2:C|3:9
7:8|1:6|3:4|12:6|2:7|12:6|2:4|2:6|1:7|1:4|13:6|1:7|23:4|1:D|1:E|1:8|2:4|1:5|2:7|1:5|1:7|9:C|1:F|2:E|2:F|6:E|5:C|1:D|8:E|1:F|4:E|4:F|21:D|1:E|2:F|1:E|5:F|1:E|12:9
7:8|3:4|13:6|2:7|7:6|2:4|1:6|1:4|2:6|1:4|2:6|1:4|13:6|1:8|1:6|1:7|21:4|1:8|1:E|1:F|1:E|1:8|1:4|2:7|3:5|1:7|7:C|2:F|2:E|2:F|20:E|1:F|4:E|1:F|1:E|2:F|1:E|21:D|1:E|2:F|1:E|5:F|1:E|1:D|8:9|2:D
6:8|1:6|3:4|12:6|2:4|1:7|6:6|2:4|1:6|1:7|1:4|1:6|1:4|3:6|1:4|9:6|1:7|4:6|1:8|1:6|20:4|1:7|1:D|1:E|2:F|1:E|1:8|1:7|5:5|5:7|1:C|1:E|2:F|2:E|2:F|12:E|5:F|3:E|3:F|2:E|5:F|1:E|20:D|19:E|2:F
22:6|2:4|1:7|6:6|7:4|2:6|1:4|8:6|1:4|4:6|1:8|1:6|1:8|1:6|1:7|18:4|1:7|1:E|5:F|2:E|3:C|2:5|2:7|2:C|1:E|4:F|1:E|4:F|3:E|1:F|1:E|1:F|14:E|1:F|2:E|1:F|1:E|4:F|2:E|4:D|1:E|10:D|11:E|14:F
1:3|10:4|10:6|1:7|9:6|6:4|3:6|1:4|7:6|4:4|8:6|16:4|1:6|1:E|8:F|8:E|7:F|1:E|3:F|20:E|1:F|1:E|1:F|1:E|5:F|1:E|4:D|10:E|11:F|1:E|8:F|4:E|3:D
1:6|2:4|3:3|2:4|6:3|7:4|1:7|13:6|1:7|2:6|1:7|10:6|1:7|9:6|1:A|15:4|1:8|1:E|24:F|1:E|3:F|20:E|3:F|10:E|21:F|2:E|4:F|6:E|1:D|4:9
2:6|4:4|3:6|10:4|6:3|7:4|1:7|29:6|1:4|3:7|1:4|9:6|1:D|22:E|2:F|1:E|3:F|5:E|1:D|4:C|1:D|10:E|1:F|1:E|22:F|7:E|1:F|2:E|1:C|4:F|1:C|6:E|4:9
2:6|3:4|13:6|18:4|1:6|1:4|1:6|18:4|1:6|1:7|1:6|1:7|15:4|1:7|1:E|12:F|2:E|4:C|2:E|3:F|1:E|4:F|3:E|7:C|1:D|9:E|14:F|1:E|1:F|16:E|1:F|1:C|1:7|1:E|2:F|1:E|2:C|1:F|4:E|1:D|3:9
1:6|3:4|14:6|4:4|1:6|3:4|1:6|1:7|8:4|2:6|21:4|2:7|2:4|3:3|1:4|1:3|3:4|1:5|1:7|2:5|1:7|2:5|10:F|2:E|1:C|2:5|4:C|1:E|3:F|1:E|4:F|2:E|2:C|5:7|3:C|9:E|1:F|2:E|1:F|3:E|2:F|13:E|2:D|8:E|2:7|1:E|2:F|1:E|1:C|1:7|1:E|1:F|4:E|3:9
4:4|13:6|4:4|1:7|1:6|1:4|3:6|8:4|1:6|1:7|1:6|1:4|4:6|16:4|3:7|8:4|2:7|2:C|1:7|1:C|3:7|1:E|5:F|1:E|3:C|7:5|2:C|1:E|2:F|1:E|4:F|1:E|1:D|2:C|7:7|1:C|1:D|8:E|1:F|22:E|1:D|8:E|2:7|1:C|1:E|1:F|1:C|1:7|1:C|1:E|2:F|3:E|3:D
3:4|13:6|5:4|1:7|2:6|1:4|1:6|9:4|2:6|2:4|4:6|17:4|2:7|8:4|1:7|1:C|1:7|2:4|3:7|1:4|1:C|4:F|1:C|1:5|3:C|8:5|2:C|1:E|6:F|1:E|2:C|8:7|2:C|8:E|2:F|1:E|5:C|23:E|1:8|3:7|2:E|1:C|2:7|1:C|3:F|2:E|3:D
2:4|14:6|4:4|4:7|1:6|9:4|3:6|1:4|5:6|26:4|3:7|4:4|1:7|1:C|1:7|1:4|1:E|2:F|1:C|1:4|1:5|2:C|10:5|1:C|1:E|2:F|1:E|3:F|1:E|2:C|7:7|3:C|9:E|1:F|7:C|22:E|1:7|1:8|1:C|1:7|2:E|1:6|2:C|1:7|1:E|2:F|2:E|3:D
2:4|13:6|7:4|1:7|11:4|3:6|1:4|5:6|26:4|1:7|1:C|1:7|5:4|1:C|1:7|1:4|1:C|1:F|1:E|2:4|1:5|2:C|10:5|1:C|1:E|2:F|1:E|3:F|1:E|1:C|8:7|3:C|11:E|6:C|1:E|1:F|20:E|1:C|7:E|1:F|2:E|3:F|1:E|3:D
1:4|13:6|6:4|1:7|13:4|1:6|1:8|1:4|5:6|27:4|3:7|4:4|1:7|1:C|1:7|1:4|1:C|1:F|1:C|2:4|1:5|2:C|10:5|1:C|1:E|2:F|1:E|3:F|1:E|1:C|8:7|3:C|11:E|6:C|1:E|2:F|18:E|1:C|6:E|2:F|1:E|1:F|1:C|4:F|1:E|2:D
14:6|19:4|3:6|1:4|2:6|2:7|1:6|28:4|2:7|4:4|2:7|2:4|1:7|1:E|1:7|2:4|1:5|3:C|10:5|1:E|2:F|1:E|3:F|1:E|2:C|7:7|3:C|11:E|5:C|2:E|2:F|18:E|1:C|6:E|3:F|2:E|5:F|1:E|1:D
9:6|1:7|3:6|20:4|2:6|1:4|1:7|4:6|29:4|8:7|2:4|1:7|1:E|1:7|2:4|1:5|1:7|2:C|10:5|1:E|2:F|1:E|4:F|2:C|6:7|3:C|13:E|3:C|3:E|3:F|25:E|3:F|2:E|5:F|1:E
12:6|20:4|1:6|1:7|1:6|1:4|5:6|30:4|6:7|3:4|1:7|1:E|1:7|2:4|2:5|2:C|1:7|8:5|1:C|8:F|1:E|1:C|5:7|4:C|12:E|1:F|1:E|1:C|3:E|4:F|26:E|3:F|2:E|5:F
12:6|20:4|2:6|1:7|1:4|5:6|39:4|1:C|1:F|1:C|3:4|2:5|3:C|6:5|1:C|1:E|8:F|1:E|1:D|1:C|1:6|1:7|5:C|13:E|3:F|1:E|7:F|27:E|2:F|1:E|5:F
7:6|1:4|3:6|22:4|1:6|1:4|1:7|4:6|40:4|1:C|1:F|1:E|3:4|2:5|1:7|4:C|2:7|3:C|5:F|1:E|4:F|2:E|5:C|15:E|2:F|2:E|7:F|28:E|7:F
10:6|21:4|1:6|3:4|1:7|1:6|2:7|1:6|40:4|1:E|2:F|1:7|2:4|3:5|1:7|7:C|1:E|5:F|1:E|4:F|23:E|1:F|1:E|1:F|1:E|6:F|28:E|7:F
5:6|2:4|2:6|22:4|2:6|2:4|4:7|1:6|39:4|1:7|3:F|1:E|1:7|6:5|2:7|1:C|2:7|1:C|6:F|1:E|4:F|23:E|3:F|1:E|7:F|25:E|1:F|1:E|1:D|3:F|1:E|2:F
2:4|1:6|1:7|2:4|1:7|23:4|1:6|1:4|1:6|2:4|1:7|1:6|2:7|40:4|1:E|4:F|1:E|1:7|9:5|1:C|7:F|1:E|4:F|23:E|2:F|1:E|9:F|25:E|2:F|1:E|3:F|1:E|1:F
30:4|2:6|4:4|2:6|1:7|39:4|1:C|7:F|1:E|1:C|1:7|2:5|1:7|2:C|1:E|8:F|1:E|4:F|24:E|3:F|1:E|7:F|25:E|8:F
29:4|1:6|1:4|1:6|3:4|1:7|2:6|1:7|38:4|1:C|10:F|4:E|17:F|23:E|3:F|1:E|8:F|25:E|7:F
]] }
  },  wallpaper_moto_anim_4 = {
    w = 176, h = 220,
    pal = {
    rgbm(0.9255, 0.9608, 0.9098, 1.00), -- 1
    rgbm(0.8706, 0.9373, 0.9569, 1.00), -- 2
    rgbm(0.8510, 0.9216, 0.8941, 1.00), -- 3
    rgbm(0.8314, 0.9059, 0.9608, 1.00), -- 4
    rgbm(0.7765, 0.8863, 1.0000, 1.00), -- 5
    rgbm(0.7882, 0.8824, 0.8706, 1.00), -- 6
    rgbm(0.6863, 0.8471, 1.0000, 1.00), -- 7
    rgbm(0.6471, 0.8392, 1.0000, 1.00), -- 8
    rgbm(0.6118, 0.8392, 1.0000, 1.00), -- 9
    rgbm(0.6980, 0.8549, 0.9608, 1.00), -- A
    rgbm(0.7020, 0.8627, 0.7451, 1.00), -- B
    rgbm(0.6118, 0.8078, 1.0000, 1.00), -- C
    rgbm(0.5804, 0.8078, 1.0000, 1.00), -- D
    rgbm(0.6314, 0.8314, 0.8157, 1.00), -- E
    rgbm(0.5490, 0.6980, 0.8784, 1.00), -- F
    },
    rle = { [[
10:4|11:2|8:1|8:2|3:4|1:2|1:4|25:2|3:4|2:2|3:4|10:2|17:1|1:3|2:B|2:3|45:1|1:5|1:A|2:4|1:8|1:C|2:D|1:C|15:D
11:4|10:2|8:1|8:2|1:4|3:2|1:4|26:2|2:4|2:2|3:4|10:2|16:1|1:3|2:B|2:3|45:1|1:4|1:A|1:4|1:2|1:8|1:C|5:D|1:C|13:D
12:4|10:2|9:1|37:2|2:4|2:2|3:4|10:2|1:3|3:1|1:3|10:1|3:B|1:3|46:1|1:4|1:A|1:5|1:1|1:7|1:8|1:C|19:D
13:4|9:2|9:1|37:2|2:4|2:2|3:4|10:2|4:1|2:3|8:1|1:3|2:B|1:3|47:1|2:A|1:1|1:A|1:8|1:C|8:D|1:C|11:D
13:4|9:2|9:1|37:2|2:4|2:2|3:4|10:2|13:1|3:B|1:3|47:1|1:5|1:A|1:4|1:5|1:8|1:C|10:D|1:C|10:D
1:5|11:4|10:2|9:1|38:2|2:4|1:2|4:4|9:2|1:3|11:1|1:3|1:B|2:3|47:1|1:4|1:A|2:4|2:8|1:C|21:D
1:6|2:4|20:2|9:1|38:2|1:4|2:2|2:4|10:2|1:1|2:3|8:1|2:B|1:3|1:B|7:1|2:3|38:1|1:3|2:A|1:3|1:A|1:8|1:C|12:D|1:C|9:D
1:E|1:6|10:2|1:4|2:6|1:B|2:6|5:2|9:1|37:2|2:4|2:2|3:4|8:2|1:3|7:B|2:3|6:B|2:1|3:3|3:B|2:3|36:1|1:3|2:A|1:3|1:A|2:C|13:D|1:C|9:D
2:E|1:4|8:2|1:4|1:6|1:B|1:E|1:B|1:E|2:6|4:2|10:1|36:2|2:4|2:2|3:4|8:2|1:3|14:B|1:3|1:1|1:3|6:B|38:1|1:6|1:A|1:3|1:6|2:C|14:D|1:C|9:D
2:E|1:6|8:2|1:6|1:B|1:E|1:6|1:4|1:6|1:E|1:B|1:4|3:2|10:1|36:2|2:4|2:2|3:4|9:2|6:B|1:3|6:B|1:3|1:1|7:B|1:3|33:1|2:3|2:1|1:3|1:A|1:6|1:3|1:8|1:C|15:D|1:C|9:D
1:6|1:E|1:6|7:2|1:4|1:6|1:E|4:2|1:6|1:E|1:6|4:2|9:1|36:2|2:4|2:2|3:4|9:2|5:B|1:3|6:B|2:1|7:B|1:3|24:1|1:3|1:1|5:3|1:1|3:3|2:1|1:3|2:A|1:3|1:A|1:C|26:D
1:B|1:E|1:6|7:2|1:4|1:B|1:E|4:2|1:B|1:E|1:6|4:2|9:1|36:2|3:4|1:2|3:4|8:2|1:4|3:B|2:3|6:B|2:1|1:B|1:3|5:B|2:3|23:1|1:3|1:1|1:3|4:6|1:1|3:3|3:1|1:6|1:A|1:3|1:A|1:C|27:D
2:E|1:6|1:4|7:2|1:B|1:E|1:6|2:2|1:4|2:E|1:6|4:2|9:1|36:2|3:4|1:2|3:4|9:2|3:B|1:1|6:B|2:1|7:B|2:3|22:1|3:6|1:1|4:6|1:3|1:1|1:3|4:1|1:6|1:A|2:6|2:C|27:D
1:F|1:E|1:4|8:2|1:6|2:E|1:B|1:6|2:E|1:6|1:4|4:2|9:1|36:2|3:4|1:2|3:4|9:2|2:B|1:3|6:B|2:1|1:3|6:B|1:3|17:1|1:3|3:6|2:1|3:6|6:3|1:1|2:3|3:1|1:3|2:A|1:3|2:C|28:D
1:E|1:A|1:5|1:4|8:2|1:6|4:E|1:6|2:4|5:2|8:1|8:2|1:4|28:2|2:4|2:2|2:4|8:2|3:1|1:3|4:B|1:3|5:1|1:3|2:B|1:3|15:1|1:3|2:1|1:4|1:5|1:A|1:5|1:3|1:1|1:3|1:6|12:3|1:1|1:3|2:A|1:3|1:8|1:C|29:D
3:A|1:5|2:4|6:2|2:4|3:6|2:2|1:4|1:2|3:4|3:2|2:4|8:5|1:4|1:2|11:5|1:4|10:2|2:4|7:2|2:4|2:2|2:4|9:2|1:1|1:3|4:B|1:3|6:1|2:3|13:1|1:2|2:4|1:5|1:4|2:1|3:A|1:5|2:1|5:2|4:4|1:2|3:4|2:1|2:A|1:4|1:A|1:C|30:D
1:A|1:2|1:4|1:5|1:A|2:4|7:2|3:4|8:5|2:2|8:5|2:7|1:5|1:2|1:4|10:7|1:5|10:2|3:4|6:2|2:4|2:2|3:4|7:2|1:1|1:3|4:B|1:3|6:1|2:3|10:1|1:3|1:4|2:5|4:A|1:3|1:1|1:4|3:A|1:4|2:1|4:2|2:4|2:5|1:2|2:5|1:4|2:1|1:4|1:A|1:5|1:A|2:C|30:D
1:A|1:5|2:2|2:A|3:4|17:2|1:1|5:2|2:4|4:5|1:4|1:2|5:5|2:A|4:7|1:4|9:2|3:4|6:2|3:4|1:2|3:4|8:2|4:B|1:3|2:1|1:3|3:1|2:3|6:1|1:3|2:4|2:1|1:5|6:A|1:5|1:1|1:3|2:5|2:3|2:1|1:3|1:4|1:5|1:3|1:5|3:A|4:3|2:1|1:3|2:A|1:4|2:C|31:D
1:7|1:8|1:7|1:4|1:2|1:5|5:4|1:2|2:4|2:2|3:4|1:2|3:4|5:2|1:1|1:2|4:1|2:2|1:4|8:2|1:4|1:2|5:4|15:2|1:4|2:2|3:4|1:2|2:4|1:5|1:4|6:2|1:6|3:B|6:1|3:3|3:1|1:3|1:4|2:5|2:A|1:4|1:1|1:3|4:A|2:5|1:4|1:3|7:1|1:3|2:A|2:4|2:5|2:4|1:3|1:2|1:3|3:1|2:A|1:4|1:8|1:C|32:D
1:8|1:7|1:8|1:7|5:4|1:6|4:4|4:2|5:4|5:2|5:1|3:2|2:4|33:2|2:4|1:2|2:4|1:5|6:2|2:5|1:3|1:B|6:1|3:3|1:1|1:3|1:5|7:A|1:3|1:1|1:4|1:5|1:4|2:3|11:1|2:5|1:4|1:3|4:4|4:3|2:1|1:5|1:A|1:4|1:A|1:C|33:D
1:8|1:C|2:8|1:A|1:5|1:4|2:5|1:2|6:4|2:2|6:4|4:2|2:1|1:2|1:1|12:2|1:4|26:2|2:4|1:2|3:4|4:2|1:4|2:5|1:4|1:3|6:1|3:3|2:1|1:3|8:A|18:1|4:3|5:4|2:5|1:3|1:1|1:4|1:A|1:5|1:A|1:C|34:D
1:8|1:7|2:C|1:9|1:8|1:A|2:5|1:4|2:2|4:5|1:4|2:2|6:4|4:2|2:1|1:2|1:1|4:2|4:4|4:2|2:4|1:2|2:4|1:2|1:4|19:2|4:4|1:5|1:4|4:2|2:5|2:4|1:2|2:1|1:3|2:1|3:3|3:1|1:4|5:A|1:5|1:4|1:3|13:1|2:3|2:1|4:3|2:5|2:A|1:4|2:A|1:4|1:1|1:3|2:A|1:4|1:C|34:D|1:C
1:8|2:7|1:8|1:C|1:9|1:8|1:A|1:5|1:A|1:5|2:2|1:5|1:A|2:8|1:5|1:2|1:5|8:7|1:5|1:4|1:1|1:4|10:5|1:2|11:4|9:2|1:4|7:2|4:4|1:5|1:4|2:2|1:4|1:5|3:4|1:2|5:1|3:3|3:1|1:3|1:A|1:5|2:4|1:3|14:1|1:3|1:4|2:A|1:5|1:1|1:3|1:5|1:A|1:4|1:5|3:A|1:5|1:3|1:4|1:3|2:1|2:A|1:4|1:8|1:C|33:D|1:8|1:3
1:9|1:C|3:8|1:7|2:8|3:A|1:5|1:2|1:4|3:7|1:8|1:5|1:4|10:7|2:2|10:7|2:4|10:7|1:4|8:2|3:4|5:2|3:4|1:2|1:5|1:4|1:2|1:4|2:5|2:4|1:2|1:1|1:3|3:1|3:3|20:1|3:3|1:1|1:5|3:A|1:3|1:1|3:A|1:4|1:A|2:5|1:4|1:3|2:4|1:3|1:1|1:4|1:A|1:4|1:A|2:C|25:D|1:C|6:D|1:A|2:1
2:8|2:C|5:8|4:A|2:4|1:5|3:7|1:5|1:4|10:7|1:2|1:4|9:7|1:5|1:2|10:7|1:5|8:2|1:4|1:5|2:4|1:2|2:4|1:2|3:4|1:2|4:5|3:4|2:2|1:1|1:3|2:1|3:3|17:1|1:3|1:4|1:5|3:A|2:3|3:A|1:5|1:1|1:4|1:A|1:5|2:4|3:5|2:4|1:5|1:3|1:1|1:3|1:A|1:5|1:A|1:C|2:D|1:C|30:D|1:A|2:1|1:5
3:8|1:9|2:C|4:8|2:7|2:A|1:6|3:5|2:7|1:4|1:5|9:7|1:5|1:1|1:5|9:7|1:5|1:4|10:7|8:2|1:4|1:5|2:4|1:2|3:4|1:2|2:4|1:2|1:4|1:5|1:A|2:5|1:4|2:2|2:1|5:3|13:1|2:3|1:1|1:3|6:A|1:5|1:1|1:4|2:A|1:4|1:3|1:1|2:4|1:5|1:4|2:5|1:A|1:5|1:4|1:A|1:5|2:1|2:A|1:4|2:C|28:D|1:C|2:D|1:C|1:4|1:1|1:3|2:A
2:C|1:9|5:8|2:9|1:8|1:A|3:7|1:A|1:5|1:4|2:2|1:4|1:2|10:4|2:2|2:4|2:5|2:A|2:5|1:7|1:A|1:2|1:5|9:7|1:4|1:2|3:4|4:2|1:5|4:4|1:5|1:4|1:2|2:4|1:2|1:A|1:7|1:A|1:4|6:2|1:1|2:3|11:1|1:2|1:4|1:5|2:A|1:4|1:1|1:5|5:A|1:5|1:3|1:1|1:2|1:3|3:1|1:4|2:5|1:4|4:A|1:4|1:A|1:5|2:1|1:5|1:A|1:4|1:8|1:C|4:D|1:C|26:D|1:8|1:4|1:1|1:4|1:A|1:8|1:D
1:8|1:9|2:C|5:8|2:C|1:8|3:7|2:A|1:5|2:4|3:2|5:4|9:2|8:4|1:2|10:4|1:2|2:4|1:5|1:4|3:2|3:4|1:2|3:4|2:2|1:5|1:4|1:A|1:7|1:A|1:4|1:2|1:1|4:2|1:1|2:3|8:1|1:3|7:A|1:3|1:1|2:A|1:4|2:3|6:1|1:3|2:1|3:A|1:5|3:A|1:5|2:4|1:3|1:1|1:4|1:A|1:4|1:A|1:C|31:D|1:A|2:1|1:5|1:A|1:9|2:D
1:9|3:8|1:C|1:9|1:C|1:9|5:8|5:A|2:5|3:4|1:2|4:4|9:2|8:4|1:2|7:4|2:2|8:4|1:2|3:4|2:2|1:4|2:2|1:4|4:A|1:5|1:2|2:1|4:2|1:1|1:3|9:1|1:5|7:A|8:1|1:3|6:1|1:4|2:A|1:4|2:5|2:A|1:4|1:5|1:4|1:1|1:3|3:A|2:C|30:D|1:A|2:1|2:A|1:C|3:D
2:9|1:C|1:8|1:9|2:8|3:9|3:8|1:9|3:C|1:A|2:5|2:A|2:5|2:2|8:4|2:2|3:4|3:5|13:4|1:5|2:4|1:5|9:4|4:2|1:5|2:A|2:5|1:4|1:1|6:2|1:3|10:1|5:A|3:3|2:1|7:3|1:1|1:3|1:5|1:A|2:3|2:4|1:5|1:4|3:A|1:5|2:A|1:3|1:1|2:A|1:4|1:C|30:D|1:C|1:5|1:1|1:3|2:A|4:D|1:9
1:C|4:8|2:C|1:9|1:8|1:9|1:C|1:9|2:C|1:9|1:8|1:C|1:8|1:7|1:5|1:7|3:8|1:7|1:4|1:5|8:7|1:5|1:2|1:5|5:7|1:A|1:7|1:5|2:4|8:5|1:A|1:4|1:5|9:4|3:2|1:4|3:5|3:4|5:2|1:4|1:2|3:3|1:4|6:1|1:3|1:6|2:3|6:1|7:3|1:1|1:6|3:A|2:3|2:A|1:6|4:A|1:6|1:A|1:3|1:1|1:6|1:A|1:6|1:9|30:D|1:C|1:3|1:1|1:6|1:A|1:9|2:D|1:C|1:A|1:3|1:1
1:8|2:C|4:8|1:9|1:C|4:8|4:C|1:A|2:7|1:5|1:7|3:C|1:A|1:4|2:7|1:8|6:7|2:4|1:7|7:8|1:7|1:4|1:7|8:8|1:7|1:4|1:5|5:2|1:4|2:5|2:2|3:5|2:4|2:2|1:4|3:2|3:4|1:1|4:3|13:1|1:3|2:1|2:3|1:6|3:A|1:6|1:3|3:A|1:6|1:3|3:A|1:6|3:A|3:6|1:1|1:3|1:A|1:6|1:A|9:D|1:C|20:D|1:8|1:3|1:1|2:A|1:C|1:D|1:C|1:A|1:3|1:1|1:3|1:A
1:9|2:D|1:9|1:8|2:C|2:8|4:C|4:9|1:8|1:A|2:7|1:A|1:7|2:8|1:C|1:7|1:5|1:7|1:8|7:7|1:2|1:5|8:8|1:5|1:4|5:8|3:C|1:8|2:4|5:2|1:4|2:5|2:4|2:A|1:5|1:4|1:2|1:1|1:4|1:5|1:4|2:2|2:4|1:2|1:1|4:3|11:1|1:3|2:6|1:1|1:6|6:A|2:3|2:6|2:3|1:6|2:A|1:6|3:A|1:6|2:A|2:3|3:A|30:D|1:A|1:1|1:3|1:A|1:8|1:D|1:A|1:6|2:1|1:6|1:8|2:D
4:D|1:C|2:8|1:C|1:9|6:C|3:9|1:8|1:A|2:7|2:5|2:A|1:7|1:5|1:2|1:4|7:5|1:4|1:2|2:5|1:A|1:7|1:A|4:7|1:4|1:A|2:7|2:8|4:9|1:A|1:4|6:2|2:5|1:A|1:5|1:A|1:7|1:5|1:4|1:2|1:1|1:4|1:5|5:4|2:2|1:3|10:1|1:3|1:6|4:A|1:6|1:1|4:A|1:6|2:3|1:1|5:3|1:6|1:A|1:6|4:A|1:6|1:A|1:3|1:1|1:6|1:A|1:6|1:C|29:D|1:6|1:1|1:3|1:A|1:8|1:A|1:3|1:1|1:3|1:A|1:C|4:D
6:D|1:C|3:8|3:C|1:9|5:C|1:8|2:7|1:8|4:A|1:7|1:5|1:2|6:4|1:2|1:4|2:2|2:4|5:5|2:4|1:2|1:4|2:A|2:5|2:A|1:4|8:2|1:5|1:A|1:7|1:5|2:4|2:2|1:4|1:2|1:4|1:5|2:4|4:2|11:1|2:A|2:8|3:A|2:3|1:6|11:3|1:6|6:A|1:6|1:A|1:6|1:1|1:3|1:A|1:6|1:C|28:D|1:C|1:3|1:1|1:6|1:A|1:6|2:1|1:6|1:8|6:D|1:A
7:D|1:C|2:9|2:8|1:9|7:C|1:8|3:7|3:A|1:7|2:5|9:4|1:2|1:4|6:5|3:4|1:5|2:A|1:5|2:A|2:4|3:2|1:4|3:2|1:4|3:5|1:4|4:2|3:4|1:5|1:4|5:2|10:1|1:3|1:A|2:8|2:A|2:6|1:1|8:3|1:6|3:A|1:3|9:A|2:3|1:A|1:6|1:A|28:D|1:8|2:3|2:A|2:3|1:A|1:C|6:D|1:C|1:6|1:3
8:D|1:C|1:8|2:C|3:8|1:9|5:C|1:8|3:7|2:A|3:8|1:5|1:4|8:7|1:4|1:5|4:7|2:5|7:A|1:5|3:4|2:2|1:4|2:2|1:4|1:5|2:A|2:4|4:2|3:4|2:5|5:2|1:1|1:3|2:6|6:1|1:6|1:A|1:6|5:3|1:1|4:3|1:6|1:A|2:3|3:8|2:6|4:A|2:8|2:A|1:6|1:1|3:A|17:D|1:C|3:D|1:C|6:D|1:A|2:3|2:A|1:3|1:A|1:C|7:D|1:A|1:3|2:6
10:D|2:9|1:C|1:8|2:C|1:8|1:C|2:9|3:C|1:A|1:7|1:8|2:A|3:8|2:5|7:8|1:7|1:4|1:7|7:C|2:7|3:C|4:8|1:7|2:4|2:2|1:6|1:5|1:4|1:5|2:4|4:2|2:5|1:4|2:5|3:2|2:4|1:1|1:5|2:6|6:1|9:3|1:6|2:A|3:8|1:3|3:A|2:6|1:A|1:8|3:A|1:8|2:A|1:6|1:1|1:6|1:A|1:6|1:C|16:D|1:C|6:D|1:C|1:D|1:C|1:A|1:6|1:1|1:6|2:A|1:8|8:D|1:C|1:6|1:3|1:A|1:6|1:8
11:D|1:C|2:9|1:8|4:9|3:C|1:D|1:C|1:A|1:7|1:8|1:A|4:7|1:4|1:5|3:7|4:8|1:7|1:5|1:8|7:C|1:7|1:8|2:C|2:9|3:8|1:5|2:2|2:6|2:4|1:5|1:7|1:5|1:2|2:5|1:4|2:5|1:2|2:5|1:4|2:2|2:5|1:1|1:5|1:6|1:3|4:1|1:3|1:1|3:3|2:6|2:A|1:3|1:6|2:8|3:A|1:6|5:3|5:A|1:8|2:A|1:8|2:3|1:A|1:6|1:C|22:D|1:C|1:A|1:6|1:3|3:1|1:6|1:A|1:C|1:D|1:C|7:D|1:A|1:3|2:6|1:A|2:D
12:D|4:C|1:9|1:C|1:9|6:C|1:A|1:7|1:8|5:5|2:4|8:5|1:4|1:5|3:A|3:7|1:A|1:5|7:7|1:5|1:4|1:6|1:5|2:4|2:2|2:5|1:4|1:5|1:7|1:5|1:4|1:5|1:2|2:5|1:4|2:2|2:4|1:1|2:3|1:1|5:3|1:1|1:6|1:A|4:8|1:A|1:3|3:6|2:3|1:6|3:3|3:6|3:A|3:8|2:A|2:3|3:A|19:D|1:C|1:A|1:6|1:3|2:1|1:3|2:6|1:A|1:8|1:C|9:D|1:8|1:3|1:6|1:A|1:6|1:C|3:D
14:D|3:C|1:9|8:C|3:7|1:5|1:4|3:5|1:4|6:5|2:7|2:5|2:A|3:7|2:A|2:4|2:5|4:4|2:5|1:A|1:5|2:4|6:2|4:4|1:2|1:4|1:5|5:2|1:1|3:3|5:1|1:3|4:8|2:A|1:6|3:3|4:6|1:3|1:A|2:8|1:6|1:A|1:8|7:A|1:1|3:A|16:D|1:C|1:A|1:6|1:3|2:1|1:3|1:6|1:A|1:8|1:A|1:6|1:A|1:8|1:C|9:D|1:A|1:3|1:A|1:6|1:A|5:D
1:8|2:C|12:D|1:9|9:C|1:D|1:C|3:7|2:5|3:7|2:5|5:7|1:8|3:A|3:8|2:7|1:5|1:4|1:2|4:5|2:4|2:A|3:5|7:2|1:4|5:2|1:4|5:2|1:1|1:4|2:6|5:1|1:6|1:A|2:6|6:3|2:6|2:A|2:6|1:C|1:8|1:A|1:6|3:A|3:8|2:A|1:3|1:6|2:A|1:C|12:D|1:C|1:A|1:6|1:3|2:1|1:3|1:6|1:A|1:8|2:C|1:D|1:A|1:1|1:A|1:C|9:D|1:8|1:3|1:6|2:A|1:C|6:D
2:2|1:4|1:5|1:A|1:8|1:C|9:D|2:C|1:D|9:C|2:7|1:8|2:5|1:8|1:C|1:8|1:5|1:7|7:C|1:7|2:C|1:D|3:C|1:9|2:5|1:C|2:8|1:9|1:C|1:9|1:8|1:5|1:4|1:1|3:2|1:4|2:5|1:2|2:4|1:2|1:4|2:2|1:5|1:4|2:2|2:5|1:1|3:A|5:1|4:3|2:6|1:A|1:3|2:A|2:C|1:8|1:A|1:3|1:6|1:A|2:6|1:A|1:8|1:A|3:8|2:A|1:6|1:3|1:8|1:6|1:C|3:D|1:C|5:D|1:9|1:A|1:5|1:3|2:1|1:3|1:6|1:A|1:8|5:D|1:C|2:3|1:A|1:C|8:D|1:C|1:6|1:3|1:A|1:6|1:8|8:D
1:8|1:7|2:5|3:4|1:5|2:A|1:8|1:9|17:C|1:7|1:5|1:7|1:4|1:5|3:7|1:4|2:7|2:8|3:C|2:7|2:C|1:9|3:C|1:9|1:4|1:8|6:C|1:7|1:2|1:1|4:2|2:7|1:4|2:5|3:4|1:2|2:5|1:4|1:2|2:5|1:2|1:4|8:3|1:6|1:A|2:8|1:C|1:8|1:3|2:A|1:6|4:3|4:6|4:A|2:8|2:A|1:3|2:A|1:8|5:D|1:C|1:8|1:A|1:6|1:3|2:1|1:4|1:5|1:A|1:C|8:D|1:A|1:3|1:6|1:C|9:D|1:A|1:3|1:6|2:A|10:D
1:C|1:8|2:7|2:8|1:7|2:A|5:5|2:7|1:8|1:C|1:9|11:C|1:7|1:5|1:7|1:4|1:2|3:5|1:4|1:7|2:A|2:8|2:7|2:A|1:7|3:5|1:A|1:7|2:5|3:A|1:7|1:A|1:7|1:5|6:2|3:5|1:2|1:5|1:4|1:2|1:4|1:2|2:5|1:4|5:2|7:3|1:8|2:9|3:8|1:6|7:3|2:A|1:8|2:A|1:8|1:A|2:8|1:A|2:6|1:3|3:A|2:D|1:C|1:8|1:A|1:6|1:3|1:1|2:3|1:5|1:A|1:C|11:D|1:A|1:3|1:A|1:C|8:D|1:C|1:5|1:6|1:A|1:6|1:8|11:D
2:D|1:C|1:7|1:5|1:7|2:D|2:C|1:8|1:A|2:7|5:5|2:7|2:8|8:C|1:7|1:5|1:7|2:4|3:7|1:A|7:8|2:5|3:7|1:A|1:5|1:7|1:5|2:A|2:7|3:5|2:4|3:5|4:4|4:2|1:4|1:2|2:5|5:2|1:4|1:6|1:5|1:3|3:1|1:3|1:8|1:A|1:5|7:3|1:5|2:A|1:3|1:8|1:9|1:A|1:5|1:8|1:A|3:6|2:3|1:1|1:4|1:7|1:A|1:8|1:A|1:4|1:3|2:1|1:3|1:5|1:A|1:C|13:D|1:C|1:6|1:3|1:A|1:C|8:D|1:A|1:3|2:5|1:A|13:D
4:D|1:8|1:A|1:5|1:8|1:C|5:D|2:C|1:8|2:7|4:5|3:A|2:7|1:9|3:C|1:7|1:5|1:7|1:4|1:5|3:C|1:8|6:C|1:7|1:5|7:8|1:A|1:8|5:7|1:5|1:4|3:5|4:4|4:2|1:5|1:2|2:5|2:2|1:4|1:5|1:2|3:A|3:1|6:3|1:4|1:5|1:3|1:A|1:8|2:9|1:A|1:5|1:4|1:A|1:5|2:6|5:3|3:2|1:7|1:5|1:7|2:1|1:3|1:5|1:A|1:C|16:D|1:9|2:3|1:8|8:D|1:C|1:5|1:4|2:5|1:C|8:D|1:C|5:D
5:D|1:C|1:8|1:A|1:7|1:C|10:D|1:C|1:8|1:7|2:A|2:5|2:4|3:5|2:7|1:5|1:7|1:4|1:A|1:8|1:C|1:8|1:7|6:C|1:5|1:7|6:C|1:A|1:8|6:C|2:5|2:2|1:1|1:2|2:7|1:2|2:4|1:2|1:4|1:2|2:5|2:4|1:5|1:7|1:2|2:5|6:3|1:4|1:5|1:A|2:8|1:A|1:3|2:A|1:5|8:3|7:1|2:A|1:8|2:A|1:C|19:D|1:A|1:3|1:A|1:C|8:D|1:A|1:3|1:5|1:6|1:A|16:D
7:D|1:C|1:7|1:5|1:8|11:D|1:C|1:D|2:C|1:8|1:7|2:5|1:4|3:2|1:7|1:5|1:7|2:A|3:7|3:A|4:5|1:4|2:5|1:7|2:A|1:7|1:5|1:4|6:7|1:5|1:4|1:2|2:1|1:2|2:7|1:5|1:4|1:5|1:2|1:4|1:2|1:4|2:5|3:4|2:2|6:3|1:6|2:8|3:A|1:3|12:1|1:3|1:2|3:4|2:5|2:A|22:D|1:A|1:3|1:A|1:C|4:D|1:C|2:D|1:C|1:A|1:6|1:5|1:A|1:C|17:D
1:9|7:D|1:C|1:8|1:A|1:7|1:C|1:D|2:9|6:D|1:C|2:D|1:C|2:D|3:C|1:7|2:5|1:4|1:7|1:A|1:7|3:5|1:A|1:5|1:4|7:2|1:4|2:A|3:5|2:2|1:3|3:2|2:4|10:2|1:1|3:4|1:5|6:2|2:3|5:1|1:3|7:1|4:3|1:6|4:A|2:8|3:C|1:7|1:5|1:8|1:A|22:D|1:A|1:2|1:A|6:D|1:C|1:D|1:8|1:3|1:5|1:6|1:A|19:D
1:F|1:C|8:D|1:C|1:8|1:A|1:8|2:D|1:9|14:D|2:C|1:9|2:C|1:8|4:7|1:A|5:4|3:2|1:4|1:A|3:4|1:2|2:1|6:2|12:1|1:2|1:5|1:2|1:5|11:1|4:3|1:6|1:5|11:A|1:8|6:D|1:5|1:8|1:A|1:C|20:D|1:C|2:4|1:9|8:D|1:A|1:6|1:5|1:A|1:C|20:D
2:8|1:7|1:C|8:D|1:C|2:A|1:C|16:D|4:C|1:D|1:C|1:7|2:8|1:A|8:7|1:A|4:7|8:5|2:4|7:2|4:1|1:2|1:4|1:2|1:4|1:1|3:2|2:4|2:6|2:A|2:5|1:A|1:8|1:9|2:C|1:8|1:6|6:A|2:9|1:A|6:D|3:A|1:9|20:D|1:8|1:3|1:A|1:C|7:D|1:8|1:6|1:A|1:5|1:8|15:D|1:C|6:D
1:8|2:D|2:7|1:C|1:D|1:C|6:D|1:C|1:A|1:8|16:D|1:C|2:D|1:C|1:D|1:C|1:7|1:8|1:7|1:5|2:7|1:5|3:7|2:8|1:7|1:A|3:5|3:7|1:5|1:A|1:7|12:5|2:4|1:2|1:5|1:2|2:5|1:4|2:5|1:4|1:5|2:6|3:3|1:6|1:9|2:8|7:A|1:8|1:A|2:8|1:7|1:8|5:D|1:8|1:A|1:8|1:A|20:D|1:A|1:3|1:A|8:D|1:A|1:4|2:A|16:D|1:C|7:D
4:D|1:C|1:7|1:8|1:C|7:D|1:C|1:8|1:A|1:C|3:D|1:C|9:D|1:C|1:D|1:C|4:D|1:C|4:7|2:C|1:7|1:C|2:D|2:C|1:9|1:5|6:8|1:5|1:8|5:7|2:5|2:4|3:5|1:4|3:5|1:4|2:5|1:2|1:4|1:5|1:4|3:A|1:1|2:3|1:6|7:A|2:8|3:A|3:7|6:D|1:A|1:8|1:A|1:C|19:D|1:A|1:6|1:9|7:D|1:8|1:5|2:A|1:9|25:D
6:D|1:C|2:8|8:D|1:C|1:A|1:7|18:D|3:C|6:7|5:8|2:7|1:A|5:8|1:5|1:7|2:8|3:9|2:5|3:2|2:8|1:5|1:8|1:7|1:5|1:4|2:5|3:7|1:5|2:A|2:6|1:5|2:A|2:8|2:C|1:8|6:A|1:8|1:C|1:8|1:C|5:D|1:A|1:8|1:A|1:C|8:D|1:C|1:D|1:C|7:D|1:C|1:6|1:A|1:C|4:D|1:C|2:D|1:A|1:5|2:A|18:D|1:C|8:D
8:D|1:C|1:7|1:8|8:D|1:C|1:A|1:8|9:D|2:C|6:D|1:9|1:D|1:C|4:7|2:C|1:7|3:8|8:7|14:5|1:4|5:5|1:7|5:5|1:A|1:5|2:3|1:8|1:A|2:8|4:A|4:8|1:A|1:7|1:A|1:8|5:D|1:8|2:A|1:C|12:D|1:C|5:D|1:8|1:3|1:A|6:D|1:C|1:A|1:4|2:A|1:C|28:D
9:D|2:C|1:7|1:C|8:D|1:8|1:7|1:C|8:D|4:C|1:D|1:C|2:D|1:C|1:D|1:C|1:7|2:8|3:C|1:7|4:C|1:D|1:7|1:9|3:D|1:C|2:7|3:C|2:8|1:5|1:7|2:4|1:5|1:7|2:5|1:7|3:5|1:7|2:5|1:7|1:5|2:8|1:6|1:3|1:5|3:A|1:8|2:C|1:A|1:8|1:A|3:7|1:8|1:C|1:8|1:C|4:D|1:C|1:A|2:8|18:D|1:A|1:4|1:9|5:D|1:A|2:4|2:A|1:8|1:D|1:C|28:D
10:D|1:C|1:D|1:C|1:7|1:C|4:D|1:C|2:D|1:C|2:7|9:D|5:C|2:D|1:C|1:D|2:C|1:9|1:8|1:7|1:8|5:7|1:8|2:7|4:8|1:7|1:5|2:7|3:8|1:5|1:8|1:4|1:2|1:4|1:8|1:7|1:5|1:8|1:7|2:5|4:7|1:5|3:A|1:5|2:8|2:C|2:8|2:A|1:7|3:8|1:A|3:8|5:D|1:A|1:9|1:A|17:D|1:C|2:A|1:C|3:D|1:C|1:A|1:6|1:4|1:5|2:A|32:D
12:D|2:C|1:9|1:7|3:C|5:D|1:8|1:A|1:C|8:D|1:C|2:9|2:7|1:8|1:C|2:D|1:C|1:8|1:7|1:8|1:7|1:C|2:8|4:C|1:9|1:8|4:C|1:8|4:7|1:A|1:7|1:5|1:7|2:5|1:7|4:5|1:7|1:5|1:7|4:5|1:A|1:8|1:6|1:3|1:8|4:A|2:8|1:7|1:9|1:8|3:A|2:8|1:C|4:D|2:8|1:A|17:D|1:C|1:6|1:A|3:D|1:A|2:6|4:A|1:9|33:D
16:D|1:8|2:7|1:C|6:D|2:7|9:D|1:C|1:7|2:5|1:8|4:C|1:8|1:7|1:8|1:7|1:8|1:7|3:8|2:9|1:7|1:9|4:C|1:7|5:C|1:7|1:C|1:5|1:2|1:7|1:9|1:5|3:7|1:5|3:7|1:8|2:7|3:A|1:8|1:A|3:C|1:8|3:A|1:8|1:C|1:A|1:9|2:8|4:D|1:C|1:A|1:8|1:C|16:D|1:8|1:6|1:8|1:D|1:C|1:A|1:6|1:A|1:C|1:8|1:5|2:A|35:D
16:D|1:C|1:D|1:C|1:7|1:A|1:7|1:C|4:D|1:C|1:7|1:C|5:D|1:C|3:D|1:C|1:7|1:8|1:C|1:8|1:A|1:7|1:8|2:7|2:8|1:C|2:8|1:C|1:9|2:8|1:7|1:8|1:9|1:8|2:C|3:8|5:7|2:5|1:7|1:5|3:7|1:5|4:7|1:5|1:7|1:8|1:5|1:A|1:C|1:A|1:8|1:7|2:8|1:A|4:8|1:A|1:C|1:8|2:C|3:D|1:A|2:8|10:D|1:C|5:D|1:A|1:5|1:C|1:8|1:5|1:4|1:A|2:D|3:A|1:C|36:D
20:D|1:C|4:7|1:C|3:D|1:8|1:7|1:C|11:D|1:C|1:7|2:5|1:7|1:8|1:7|2:8|1:C|1:8|1:9|1:C|1:9|1:C|1:8|1:7|1:C|1:9|1:C|1:D|1:8|1:C|2:D|2:C|1:7|1:C|1:8|1:5|5:7|1:5|3:7|1:8|3:7|2:A|1:8|1:7|2:C|2:8|1:A|1:8|2:C|1:7|2:8|1:C|4:D|1:8|1:9|1:8|16:D|3:A|1:4|1:5|1:8|2:D|1:8|2:A|1:7|38:D
22:D|1:9|1:8|1:9|1:8|2:7|1:C|1:D|1:9|2:7|7:D|1:C|4:D|1:C|2:8|1:9|1:8|1:7|2:8|1:C|1:8|1:9|2:C|1:8|1:7|4:8|1:9|1:8|3:C|1:8|3:7|1:5|1:7|1:8|1:5|2:7|1:5|6:7|1:8|1:7|1:9|1:8|1:7|2:8|1:9|6:8|1:C|1:9|4:D|1:C|2:8|15:D|1:C|1:5|3:A|1:C|3:D|3:A|1:C|39:D
24:D|2:C|1:D|1:C|1:7|1:5|1:7|2:8|1:7|1:C|14:D|2:C|1:7|2:8|1:C|1:8|1:9|2:C|1:9|1:7|1:8|3:C|1:8|2:C|2:D|1:C|1:8|1:C|1:8|1:5|1:8|1:7|1:8|3:7|1:8|1:7|1:8|3:7|1:8|1:9|2:8|1:9|2:8|1:7|3:9|3:8|1:9|4:D|2:8|1:C|9:D|1:C|2:D|1:C|1:8|1:5|1:4|1:8|1:C|4:D|1:8|1:A|1:7|1:8|32:D|1:C|8:D
26:D|2:8|2:D|1:7|2:A|1:C|2:8|1:D|1:C|13:D|1:C|1:7|2:8|1:C|1:8|4:C|1:8|4:C|1:8|4:C|1:8|1:C|2:8|8:7|1:8|1:7|5:8|1:9|2:C|1:9|2:8|1:9|1:C|1:8|3:C|3:D|2:8|1:9|10:D|1:8|1:A|3:4|1:7|1:C|5:D|1:7|1:A|1:7|4:D|1:C|38:D
27:D|1:C|1:7|1:8|2:C|1:D|1:8|2:9|2:7|1:9|1:C|12:D|1:9|1:7|2:8|1:C|1:8|4:C|1:8|3:C|1:8|1:7|1:9|6:C|1:9|5:7|1:8|1:7|1:8|2:7|1:9|1:C|1:9|1:8|3:9|1:C|5:8|2:9|3:D|1:C|2:8|7:D|1:8|1:A|2:4|1:A|1:7|1:C|2:7|5:D|1:C|1:A|1:7|1:C|37:D|1:C|6:D
29:D|1:C|1:8|1:C|4:D|1:C|1:A|1:5|1:4|1:5|1:A|1:7|1:8|1:C|9:D|3:8|1:C|2:9|3:C|3:8|1:9|3:8|2:C|1:8|4:C|2:8|1:7|1:A|1:8|2:7|3:8|1:9|1:C|1:8|1:C|1:9|1:C|3:8|1:9|1:8|3:9|1:C|2:D|2:8|2:D|2:C|1:8|1:A|2:4|1:5|1:7|2:C|1:D|1:C|1:7|1:9|5:D|2:7|1:9|46:D
31:D|1:C|1:8|1:C|4:D|1:C|1:7|1:5|1:4|6:5|1:7|2:C|4:D|3:8|1:C|1:9|3:C|4:8|1:C|1:8|8:C|3:8|1:7|5:8|1:9|1:8|1:9|1:8|2:C|1:9|3:8|1:C|1:9|2:C|3:D|1:7|1:8|1:9|1:8|1:5|2:4|1:5|1:7|1:C|5:D|1:C|1:7|2:C|3:D|1:7|1:A|1:8|48:D
33:D|2:C|5:D|1:8|1:5|2:2|2:4|3:2|2:4|2:5|1:7|2:C|3:8|1:C|1:9|8:C|1:8|3:C|1:8|3:C|4:8|1:9|4:8|1:9|2:D|5:8|1:9|3:8|1:9|1:8|1:9|4:7|2:4|1:7|1:C|8:D|1:8|1:7|3:D|1:C|1:A|1:5|1:7|1:C|49:D
35:D|1:C|1:8|1:C|4:D|1:7|1:4|1:2|4:1|2:2|5:4|1:5|2:7|1:5|1:7|1:5|4:7|4:8|3:C|2:8|2:9|2:8|4:C|1:9|1:C|1:9|1:C|1:9|1:8|1:7|3:5|2:4|5:2|2:4|1:5|1:7|1:C|11:D|1:8|1:9|2:D|1:8|3:7|1:8|51:D
37:D|1:8|1:A|1:8|1:C|1:D|2:C|1:5|1:2|9:1|2:2|1:5|1:7|2:5|15:2|2:4|1:5|1:A|2:C|1:A|2:5|1:4|12:2|3:1|1:5|1:C|11:D|1:C|1:8|2:C|2:7|3:8|1:C|52:D
39:D|1:C|2:A|1:8|1:C|1:D|1:8|1:5|1:2|10:1|1:2|1:7|1:8|1:5|8:2|4:1|5:2|1:4|1:7|1:8|3:A|1:4|1:3|13:1|1:4|1:8|11:D|1:C|2:7|1:A|1:7|2:C|1:7|1:C|54:D
15:D|1:C|25:D|2:C|1:8|1:7|1:8|1:C|1:7|1:4|10:1|1:2|2:7|1:5|1:2|10:1|4:2|1:1|1:2|2:8|1:A|2:5|1:3|13:1|1:2|1:8|11:D|1:8|2:7|1:8|2:D|2:8|56:D
43:D|1:C|1:D|1:C|1:8|2:7|1:4|1:2|9:1|1:2|1:7|1:8|1:5|1:2|8:1|4:2|3:1|1:7|1:8|1:7|1:2|1:4|3:3|10:1|1:2|1:7|1:C|8:D|2:7|1:A|1:7|3:D|1:C|1:8|1:C|57:D
49:D|2:C|3:7|1:5|1:4|1:2|4:1|1:2|1:7|1:8|1:4|13:1|2:2|1:5|1:8|1:7|1:2|4:1|1:3|9:1|1:5|1:C|4:D|1:C|1:7|2:A|1:7|2:8|3:D|2:7|1:8|59:D
47:D|1:C|3:D|1:C|1:7|2:5|4:7|1:5|1:4|2:2|1:7|1:8|1:4|11:1|3:2|1:4|1:C|1:7|1:2|7:1|1:3|2:1|1:3|1:1|2:2|1:7|1:D|1:C|1:7|2:A|1:7|2:C|1:D|1:C|1:9|2:C|3:8|61:D
39:D|1:C|9:D|2:8|1:D|1:C|1:D|3:C|1:8|1:7|1:A|4:7|1:C|1:7|3:4|12:2|1:9|1:8|3:2|1:1|1:2|1:4|2:6|2:A|3:8|1:A|2:8|1:5|1:7|1:8|5:D|2:C|1:9|1:8|2:9|1:C|53:D|1:C|8:D
32:D|1:C|4:D|2:C|12:D|6:C|4:D|1:C|2:7|1:5|1:8|1:C|4:7|2:8|4:9|3:8|1:7|1:C|1:9|1:8|2:C|1:8|2:7|8:A|1:C|8:D|1:C|2:8|3:C|54:D|1:C|9:D
54:D|2:C|1:9|1:8|1:7|1:8|1:C|1:D|1:C|4:D|3:C|2:8|9:7|1:8|1:C|4:7|1:8|1:C|1:D|2:C|10:D|1:C|3:8|2:D|2:8|1:C|65:D
36:D|1:C|18:D|4:C|1:7|2:5|2:7|1:8|1:C|5:D|1:C|13:D|1:C|8:D|1:C|1:9|2:D|1:C|3:8|1:7|1:C|1:D|2:C|1:9|1:C|67:D
36:D|1:C|19:D|1:C|1:8|1:C|1:D|1:C|3:8|5:7|2:C|1:9|1:C|1:9|4:C|7:D|3:C|2:8|5:A|1:9|2:8|2:C|3:D|2:C|1:9|1:C|69:D
54:D|1:C|5:D|4:C|2:D|1:C|4:8|11:7|1:D|1:8|7:A|1:C|1:E|1:A|1:C|1:D|1:C|2:D|1:C|2:E|1:D|1:C|1:E|1:C|70:D
55:D|1:C|5:D|3:C|3:7|2:8|2:D|4:C|1:9|6:8|1:D|1:C|1:8|2:C|8:D|7:C|1:F|1:9|43:D|1:C|28:D
65:D|3:C|1:8|3:7|1:C|4:8|1:9|4:C|2:D|3:C|2:8|3:A|3:C|1:D|3:C|1:D|2:C|74:D
67:D|1:8|1:7|3:8|2:C|8:8|2:C|3:8|4:C|4:D|1:C|2:D|3:C|24:D|1:C|50:D
39:D|1:C|29:D|1:C|1:8|3:7|2:C|1:9|4:8|1:9|2:C|2:8|1:C|4:A|2:C|3:D|3:C|69:D|1:C|1:D|1:C|5:D
70:D|1:C|1:9|1:8|1:9|1:8|1:9|2:C|1:9|4:8|1:C|1:8|3:C|1:A|1:C|6:D|1:C|79:D
71:D|2:C|1:9|1:C|1:9|1:C|5:8|1:9|1:C|3:8|3:C|1:D|1:C|2:D|2:C|80:D
41:D|1:C|30:D|2:C|1:9|3:C|5:9|1:C|1:9|4:C|2:D|2:C|1:8|1:C|81:D
74:D|3:C|1:9|1:C|2:9|7:C|3:D|1:8|1:A|83:D
76:D|4:C|3:7|4:8|1:C|1:D|1:C|1:A|1:C|84:D
78:D|2:C|1:8|7:C|2:8|1:C|85:D
80:D|2:C|1:8|2:7|2:A|1:C|88:D
41:D|1:C|41:D|3:C|90:D
176:D
176:D
39:D|1:C|136:D
176:D
176:D
176:D
176:D
176:D
176:D
176:D
39:D|1:C|136:D
176:D
176:D
27:D|3:C|2:5|1:7|1:C|1:D|1:C|2:5|1:7|1:C|1:D|5:C|3:D|1:C|126:D
29:D|2:C|1:9|1:C|2:D|1:C|1:8|2:7|1:C|1:D|1:C|2:8|1:9|1:7|1:9|1:D|1:8|1:7|2:A|1:8|1:C|2:D|1:C|1:A|2:7|2:D|4:C|110:D
49:D|4:C|4:D|1:9|1:8|1:C|2:D|1:8|1:7|1:A|1:7|2:D|2:7|1:A|1:D|1:C|1:7|2:4|1:7|2:C|1:7|1:5|2:7|2:C|1:8|1:7|1:8|1:C|1:D|1:C|85:D
73:D|1:C|2:8|3:C|4:7|1:8|1:C|2:A|1:5|1:A|1:C|1:9|1:C|3:5|1:9|1:C|79:D
80:D|3:C|1:D|2:C|1:9|1:C|4:D|6:C|78:D
79:D|2:C|3:D|1:C|91:D
76:D|1:C|2:D|2:C|1:D|1:C|1:D|1:C|91:D
71:D|1:C|3:D|1:C|2:D|3:C|1:D|1:C|1:D|4:C|88:D
39:D|1:C|30:D|1:9|4:D|9:C|1:9|1:C|1:D|3:C|53:D|1:C|32:D
64:D|1:C|8:D|9:C|1:D|7:C|77:D|1:C|8:D
63:D|1:C|10:D|1:C|2:D|2:C|1:9|8:C|1:D|3:C|7:D|1:C|76:D
62:D|1:C|5:D|1:C|4:D|2:C|2:D|2:C|1:9|3:C|2:9|3:C|1:D|2:C|4:D|1:C|4:D|1:C|75:D
36:D|1:C|12:D|1:C|3:D|1:C|7:D|1:C|2:D|1:C|2:D|1:C|5:D|1:9|1:C|1:D|1:C|1:9|1:C|1:9|4:C|1:9|4:C|1:D|1:C|4:D|1:C|4:D|3:C|2:D|1:C|70:D
53:D|2:C|5:D|2:C|2:D|1:C|5:D|2:C|1:9|5:C|2:9|4:C|1:8|6:C|5:D|1:C|4:D|1:C|4:D|2:C|68:D
53:D|1:C|6:D|1:C|2:D|1:C|2:D|1:C|4:D|1:C|1:8|5:C|1:8|5:C|1:9|4:C|1:D|5:C|1:D|1:9|4:D|4:C|2:D|2:C|67:D
2:C|3:D|1:C|2:D|1:C|29:D|1:C|3:D|1:C|2:D|1:C|1:D|1:C|4:D|1:C|1:D|6:C|1:D|1:C|3:D|1:8|1:C|4:D|1:8|1:C|2:D|3:C|1:8|4:C|1:9|1:8|4:9|1:C|1:9|4:C|1:D|1:9|1:C|4:D|2:C|4:D|1:C|67:D
31:D|2:C|3:D|3:C|12:D|1:C|5:D|1:C|1:9|5:D|1:C|1:9|12:C|1:7|1:C|1:9|3:C|1:8|2:C|1:9|1:C|1:9|1:C|1:9|1:C|1:8|3:D|1:C|5:D|8:C|65:D
3:D|1:C|31:D|1:C|3:D|1:C|2:D|1:C|6:D|2:C|1:D|1:C|3:D|1:C|1:9|6:D|1:C|4:D|2:7|1:C|4:D|1:C|1:9|1:8|1:C|2:9|3:8|2:9|3:8|1:C|1:8|1:C|1:8|11:C|2:D|1:C|1:D|2:C|2:D|1:9|11:D|1:C|50:D
2:C|23:D|1:C|1:D|1:C|1:D|1:C|3:D|1:C|6:D|1:C|7:D|1:C|7:D|1:C|3:D|3:C|1:7|1:9|4:C|3:8|5:C|2:8|5:C|1:8|1:9|1:C|1:9|3:C|1:8|1:C|2:7|1:D|1:C|1:D|1:9|5:D|1:C|1:9|5:C|1:9|56:D|1:C|1:D|1:C|5:D
23:D|1:C|7:D|3:C|5:D|1:C|1:D|1:C|5:D|2:C|6:D|1:C|6:D|1:C|1:9|4:D|1:8|1:7|1:8|1:D|5:C|1:7|2:9|4:8|1:7|11:8|1:C|1:9|1:8|6:C|1:8|2:C|1:9|2:C|2:9|63:D
4:D|2:C|6:D|2:C|16:D|1:C|7:D|1:C|7:D|1:C|2:D|1:C|4:D|8:C|1:8|6:C|1:8|7:C|1:7|6:C|2:8|1:9|3:C|1:D|1:9|1:8|1:C|2:4|1:C|1:D|1:9|1:8|1:C|3:D|2:C|1:8|2:9|3:C|1:8|1:9|3:C|59:D
3:C|7:D|2:C|3:D|1:C|3:D|3:C|2:D|1:C|3:D|1:C|7:D|2:C|7:D|1:C|7:D|1:C|7:D|1:C|4:D|1:7|1:A|1:5|1:7|3:C|1:9|3:8|1:7|6:8|2:7|6:8|1:7|1:C|2:8|3:C|1:8|5:C|1:D|1:8|2:9|4:D|1:8|1:C|2:D|1:C|58:D
2:C|6:D|2:C|7:D|2:C|6:D|3:C|6:D|3:C|5:D|3:C|7:D|2:C|6:D|2:C|4:D|1:7|2:5|1:7|3:D|2:C|1:D|1:8|1:7|2:C|1:9|3:C|1:7|1:8|3:C|1:8|1:C|1:9|1:7|1:9|1:8|2:A|1:9|1:C|1:9|1:8|1:9|1:8|2:9|1:8|1:9|1:7|5:8|1:9|1:7|4:C|1:9|2:8|1:9|7:C|46:D
5:D|4:C|6:D|2:C|8:D|1:C|2:D|1:C|5:D|1:C|7:D|2:C|7:D|2:C|6:D|1:C|1:8|3:D|4:C|1:7|1:8|2:C|1:8|2:9|1:C|7:8|1:9|2:7|1:8|2:C|1:9|2:C|1:7|1:9|1:C|1:5|1:4|1:A|1:D|1:C|1:7|6:D|1:C|1:8|5:C|1:9|1:7|1:C|1:D|2:C|1:7|3:8|2:A|1:8|3:7|2:8|1:E|1:A|2:8|1:C|39:D
3:D|13:C|5:D|5:C|2:D|1:C|3:D|2:C|7:D|2:C|7:D|2:C|7:D|1:8|5:D|3:A|1:7|3:C|1:7|3:8|1:7|2:C|3:8|1:7|1:8|1:A|2:7|5:8|2:7|1:C|3:9|2:C|2:8|6:C|1:8|1:9|5:C|1:8|1:7|3:D|2:C|1:D|3:C|1:D|1:C|2:9|1:C|1:8|1:C|2:E|2:8|1:9|38:D
2:D|2:C|8:D|1:C|8:D|2:9|7:D|1:C|1:9|1:C|7:D|2:C|7:D|4:C|5:D|1:C|1:9|1:C|3:D|1:C|1:A|1:5|1:7|1:8|3:D|1:9|3:C|1:5|7:C|2:7|1:9|2:8|1:9|1:8|2:9|1:A|1:C|1:A|1:4|1:5|1:A|2:C|1:A|7:C|1:A|3:9|3:C|1:9|1:7|4:C|54:D
2:C|3:D|1:C|4:D|2:C|7:D|3:C|7:D|2:C|5:D|1:C|2:D|1:9|2:C|6:D|1:C|1:8|8:C|1:8|5:C|3:8|1:7|5:C|2:8|1:7|1:5|3:8|2:C|1:9|1:8|2:7|2:9|1:8|1:C|1:8|1:C|1:9|1:A|1:C|1:9|3:4|1:8|1:D|1:8|1:9|6:D|1:9|1:7|6:C|2:8|4:C|16:D|1:C|33:D|2:C|1:8
5:C|2:D|7:C|3:D|1:C|1:8|2:C|7:D|1:9|1:C|8:D|1:9|1:D|1:C|6:D|1:C|1:9|8:D|1:8|1:C|2:D|2:C|3:5|1:7|1:8|2:C|2:9|2:C|1:8|1:7|1:A|5:7|2:8|2:7|7:8|1:A|6:8|1:C|1:9|1:A|7:C|1:7|1:8|6:C|1:7|1:8|3:D|1:C|8:D|1:C|6:D|1:9|1:C|3:D|1:C|5:D|1:C|17:D|3:C|2:8|3:A
16:C|2:8|2:C|6:D|1:C|1:8|4:C|4:D|1:C|1:8|2:C|6:D|1:C|1:8|4:D|1:C|3:D|2:C|4:D|1:8|1:5|1:4|1:5|1:A|4:D|1:C|1:D|1:C|1:D|6:8|2:7|1:8|2:7|7:8|1:7|1:A|1:8|4:A|2:8|1:7|2:8|4:9|1:C|1:9|1:A|1:9|2:C|2:9|2:C|1:7|1:8|5:C|5:D|1:C|1:D|1:C|3:D|1:C|25:D|3:C|6:8|4:A
15:C|1:8|1:C|1:D|1:C|4:D|2:C|2:8|6:C|2:9|1:C|1:8|3:C|5:D|1:C|1:7|9:C|1:A|3:C|1:9|1:C|5:8|8:C|1:7|3:C|2:9|1:C|1:8|1:C|2:7|1:9|1:C|2:9|1:8|1:C|1:D|1:C|1:A|1:D|1:A|3:1|1:A|1:D|1:C|1:A|3:D|4:C|1:8|1:A|7:8|1:A|1:8|2:9|1:C|1:9|1:C|7:D|2:9|3:D|1:C|1:D|4:C|12:D|2:C|1:9|7:8|3:A|2:8|4:A
1:8|17:C|5:D|1:C|1:8|1:C|8:D|1:C|1:8|1:C|3:D|1:C|2:D|2:C|1:8|4:C|1:9|4:C|1:7|1:8|1:C|1:9|2:8|4:C|1:7|9:C|1:7|4:9|2:8|4:7|1:8|1:7|2:8|1:7|1:8|1:9|1:8|1:A|1:C|1:8|4:4|1:C|1:D|1:A|1:8|3:D|1:C|3:D|1:A|1:8|3:D|1:C|2:D|1:C|1:A|1:C|3:D|2:C|3:D|1:C|12:D|1:C|5:D|2:C|1:9|12:8|11:A
1:5|2:A|2:7|2:8|16:C|1:9|1:C|5:D|1:C|2:D|1:8|1:9|7:D|1:C|1:D|1:8|9:D|2:8|1:D|2:C|1:D|1:C|2:7|1:A|2:7|2:C|1:9|3:C|2:9|1:8|1:7|9:8|2:A|6:7|1:8|1:A|1:7|8:8|1:A|6:8|1:9|1:8|1:A|8:8|1:A|4:C|1:9|1:C|3:D|1:C|4:D|1:C|2:D|4:C|17:8|1:7|3:A|1:5|1:4|1:2|1:3|7:A
7:5|2:A|2:7|1:8|1:9|20:C|1:9|9:D|1:8|1:C|8:D|1:C|1:7|5:D|1:7|2:5|1:A|1:7|1:C|3:D|2:C|1:D|2:C|2:8|8:C|1:8|3:A|3:7|1:A|2:8|1:A|2:7|5:A|1:7|1:8|1:A|6:7|2:8|2:7|3:8|3:9|1:C|1:8|1:7|1:8|3:9|1:8|2:C|1:D|4:C|1:9|7:8|2:7|4:8|1:7|3:8|2:7|3:A|2:4|1:2|7:1|1:3|1:5|5:A
12:5|3:A|1:7|1:8|1:9|34:C|1:9|1:5|1:8|3:C|1:D|1:C|5:7|4:D|1:8|4:C|1:7|7:8|2:C|1:8|1:A|2:C|2:8|1:C|1:A|2:C|1:8|1:A|1:C|1:8|4:1|1:4|1:9|1:8|1:7|3:C|5:9|9:7|2:A|20:8|1:A|5:7|1:A|1:5|2:4|15:1|1:3|1:5|4:A
1:A|1:7|1:A|1:5|1:A|13:5|1:A|1:8|29:C|1:9|4:8|9:C|2:8|1:C|2:9|2:C|3:9|1:8|1:7|1:8|2:C|1:9|1:8|3:9|2:8|2:A|4:8|1:A|1:9|1:C|1:9|1:5|2:C|1:4|4:1|1:7|1:C|1:A|1:C|4:D|3:C|1:8|1:7|2:9|6:8|1:7|15:8|2:7|2:A|2:6|1:4|2:2|19:1|1:3|1:4|2:3|1:5|3:A
1:C|1:8|3:7|6:A|6:5|1:A|1:8|9:C|1:8|2:7|2:8|1:9|3:C|1:9|10:C|4:8|22:C|1:8|1:9|5:C|2:9|2:C|3:A|1:8|6:7|1:A|1:7|1:8|1:7|4:A|1:7|20:8|2:7|7:8|3:A|1:5|1:4|2:3|1:2|20:1|1:3|2:2|2:4|1:5|4:A|1:5|2:3|1:5|1:A
5:D|1:C|1:9|1:8|3:7|5:A|1:7|10:C|1:8|1:A|6:5|6:A|1:7|2:8|1:9|5:8|1:9|35:C|1:E|1:A|6:8|1:7|8:8|1:7|17:8|4:7|3:A|2:4|1:2|23:1|2:3|1:2|3:4|3:A|1:8|2:C|3:D|1:C|1:8|2:A|1:5|1:3|1:4
10:D|2:C|1:9|2:8|11:C|1:8|1:A|16:5|4:2|1:5|4:A|2:7|6:8|1:9|10:C|1:8|13:C|3:A|5:8|1:7|6:8|4:7|3:8|5:7|3:A|3:4|3:2|25:1|4:3|2:4|1:5|2:A|1:8|1:9|2:C|2:D|1:C|8:D|1:C|3:A|1:4
1:C|12:D|12:C|1:8|1:7|3:A|1:5|1:A|10:5|1:4|1:2|2:1|1:2|1:6|1:A|10:5|2:4|4:5|1:7|1:A|1:8|6:7|1:A|10:7|1:A|3:6|2:A|1:5|3:A|1:7|4:8|4:7|2:4|3:2|32:1|3:3|2:4|2:6|1:A|1:8|1:9|1:C|11:D|1:C|2:D|2:C|1:8|2:A|1:5|3:4|1:A
1:8|2:7|1:A|2:8|1:C|5:D|12:C|1:8|1:7|2:A|1:8|4:A|5:7|1:A|1:5|1:4|1:2|2:1|7:5|2:A|7:5|3:4|2:5|2:A|1:7|2:5|3:A|12:5|1:3|4:B|1:3|4:1|2:8|1:7|3:8|1:7|2:8|1:4|24:1|3:3|3:2|3:3|1:A|2:5|2:A|1:8|1:9|14:D|2:C|1:8|2:A|4:5|2:A|1:8|5:C
3:D|2:C|1:8|4:7|13:C|2:7|1:A|1:7|1:8|1:C|3:D|4:C|2:8|1:7|4:5|1:A|2:7|2:A|1:7|4:A|2:5|1:A|6:5|1:4|2:5|2:A|1:5|2:A|15:5|1:3|4:B|1:3|4:1|1:7|8:8|1:7|12:1|7:2|5:4|2:5|8:A|1:7|1:C|12:D|2:C|1:7|2:A|3:5|2:A|1:8|1:9|3:C|1:D|7:C
9:D|13:C|1:8|1:7|1:A|1:7|1:8|1:C|13:D|2:C|2:8|1:C|3:8|3:7|1:A|5:7|4:A|3:5|1:A|1:7|1:5|3:A|3:5|10:A|1:5|6:B|1:3|3:1|1:7|6:8|3:7|2:4|4:2|5:4|1:5|3:A|1:7|1:A|4:4|1:5|2:C|10:D|1:A|1:8|1:C|4:D|2:C|1:8|2:A|3:6|2:5|1:A|1:8|3:C|10:D|5:C
8:D|12:C|1:9|2:7|1:A|1:7|2:8|1:C|1:9|14:D|1:8|1:C|6:D|2:8|2:C|2:8|3:7|1:8|1:A|2:7|1:8|20:7|1:6|6:B|2:6|1:2|1:7|2:8|1:7|3:8|1:7|1:8|1:7|1:A|1:5|2:A|1:5|1:A|1:8|2:9|8:C|1:A|4:5|1:7|11:D|1:C|1:7|2:8|1:A|4:6|1:5|1:A|1:8|2:C|15:D|1:C|1:D|1:C|1:D|4:C
6:D|13:C|2:8|1:7|1:A|1:7|4:8|6:7|1:5|3:7|2:C|3:D|2:C|6:D|1:8|1:C|2:D|3:C|4:8|1:9|1:C|1:D|1:C|11:8|3:7|1:8|4:7|1:A|2:B|1:6|1:E|3:6|1:A|1:4|11:7|1:5|2:7|2:A|1:9|10:C|1:7|4:A|1:7|1:9|1:8|1:7|3:A|3:5|3:6|1:5|1:A|1:8|1:A|2:9|21:D|9:C
5:D|1:C|1:9|1:C|4:9|6:C|1:8|2:7|1:A|1:7|1:8|1:C|3:D|1:C|5:D|3:C|2:8|8:7|2:8|2:C|1:8|2:C|1:D|2:C|1:8|2:C|2:9|1:C|2:D|1:C|17:8|1:7|1:8|1:A|3:6|2:E|1:A|1:E|1:A|1:6|1:A|1:7|6:8|3:7|1:5|1:7|1:8|2:A|1:8|1:9|1:C|1:9|2:8|2:7|3:A|1:5|3:4|3:2|1:4|3:A|1:8|3:C|5:D|1:A|1:8|1:C|20:D|6:C|1:7|2:A|2:4
1:7|1:8|11:C|2:9|3:8|1:7|2:A|2:8|1:C|16:D|2:9|2:D|3:C|2:8|4:7|2:A|3:7|1:8|1:C|2:8|1:9|1:C|1:9|2:8|1:A|5:8|1:7|11:8|1:A|1:6|1:B|3:E|3:A|1:6|1:A|6:7|4:8|1:7|2:A|8:4|1:5|1:A|3:7|2:8|1:A|5:5|1:C|9:D|1:C|2:D|1:7|1:8|1:C|3:D|1:C|11:D|3:C|1:8|2:A|1:5|3:4|1:5|2:A|1:8|1:C
2:5|1:7|1:8|3:9|9:C|1:8|1:7|2:A|2:8|1:C|6:D|1:C|9:D|2:9|7:D|1:9|1:8|6:C|4:8|1:7|3:8|2:7|6:A|4:7|9:A|1:6|8:B|2:6|11:7|1:5|1:7|2:A|1:5|1:7|1:9|1:C|1:9|8:C|1:8|5:5|1:7|13:D|1:7|1:8|1:C|3:D|1:C|4:D|3:C|1:8|2:A|1:5|2:4|2:5|2:A|1:8|7:C
1:C|5:8|1:9|8:C|2:7|2:5|1:7|1:8|1:C|15:D|1:C|1:8|1:9|7:D|1:C|1:8|1:9|3:C|1:9|2:C|2:8|1:C|1:A|1:C|2:D|1:C|12:8|4:7|1:A|4:7|1:E|3:B|1:E|2:B|2:E|2:B|3:A|2:8|1:A|1:7|6:A|1:8|3:A|2:C|2:9|8:C|1:A|5:5|1:9|6:D|1:C|6:D|1:A|1:8|1:C|1:D|2:C|3:E|2:6|3:B|2:A|1:8|7:C|1:9|6:C
3:8|1:7|3:8|2:9|4:C|1:9|1:8|1:7|2:A|1:7|1:A|3:7|1:8|3:C|5:D|1:C|4:D|2:8|1:C|7:D|2:8|6:C|2:8|1:C|2:8|1:C|2:D|1:C|12:8|7:7|1:A|1:7|7:B|3:E|1:B|1:E|1:A|1:7|2:8|1:7|1:A|1:7|8:A|1:5|1:8|1:C|2:9|8:C|1:8|5:5|1:A|1:C|4:D|1:C|2:D|4:C|2:A|1:6|2:A|4:B|1:E|1:A|2:C|4:D|2:C|2:D|11:C
2:8|3:7|3:8|1:9|2:C|1:9|1:8|2:7|2:A|2:8|3:C|2:8|4:7|1:A|4:7|2:8|1:C|1:8|2:7|1:C|6:D|1:C|2:8|4:C|1:9|1:C|2:8|1:C|1:7|2:C|1:D|1:C|6:8|3:7|3:8|5:7|1:8|4:7|9:B|1:E|1:B|2:E|1:A|1:7|8:A|1:5|3:A|1:5|1:A|5:9|7:C|10:A|4:B|1:6|3:B|1:6|4:A|1:E|1:C|2:D|1:C|5:D|1:C|2:D|5:C|1:9|8:C
5:7|4:8|1:9|1:C|1:8|2:7|2:A|2:8|12:D|3:C|1:9|2:8|1:A|2:5|1:A|3:7|1:A|4:8|1:9|3:C|4:8|2:9|1:8|4:C|2:8|1:7|3:8|1:7|1:8|14:7|8:B|2:E|2:B|2:E|15:A|4:8|6:A|1:5|4:4|4:3|1:4|1:5|2:8|2:C|1:9|1:D|1:C|1:D|1:C|4:D|1:E|1:A|2:C|5:D|2:C|1:D|1:C|1:D|14:C
8:7|3:8|2:7|2:A|2:8|18:D|2:8|6:C|1:9|1:8|1:7|1:A|2:7|1:A|1:7|1:A|4:7|4:8|1:C|9:8|2:7|10:8|1:7|1:8|1:7|1:E|7:B|2:E|2:B|1:E|11:A|2:5|2:4|2:3|4:4|1:5|5:A|2:8|1:9|3:A|2:5|2:A|4:D|1:C|6:D|1:C|2:D|2:A|2:C|4:D|3:C|1:D|2:C|1:D|12:C
4:8|5:7|1:5|1:7|3:A|2:8|18:D|2:8|1:C|1:D|3:C|3:D|1:C|1:7|1:8|1:C|1:9|1:C|1:9|1:7|2:8|1:7|1:8|1:C|1:7|3:8|3:7|7:A|1:7|9:A|2:7|1:A|1:5|12:B|2:A|1:7|9:A|1:5|2:A|1:4|1:A|1:5|1:A|4:8|5:9|3:C|3:A|3:5|1:A|1:D|1:C|13:D|1:8|1:A|2:C|1:D|2:C|2:D|2:C|1:D|8:C|2:8|1:A|3:6
1:7|5:8|2:7|3:5|1:4|1:7|2:8|18:D|1:9|1:7|1:8|2:D|4:C|2:D|3:8|3:C|5:8|5:C|4:8|1:7|3:8|2:7|5:8|9:7|1:A|9:B|1:E|1:A|1:4|1:7|4:A|1:8|7:A|1:5|3:A|1:5|1:A|4:8|2:9|1:8|2:9|3:C|1:8|1:5|1:A|4:5|1:A|9:D|1:C|5:D|2:A|1:C|2:D|7:C|1:E|2:A|7:6|1:A|1:8|1:C
2:7|4:8|1:7|1:5|1:A|1:4|1:2|1:5|2:8|2:D|3:C|14:D|2:8|1:C|3:D|5:C|1:7|1:8|4:C|5:8|5:C|4:8|1:7|6:8|1:7|3:8|1:7|2:8|7:7|1:E|4:B|1:E|2:B|1:6|1:5|1:7|1:4|7:A|1:8|5:A|1:4|3:A|2:5|6:8|6:9|1:C|1:A|6:5|1:8|12:D|3:C|1:A|2:8|2:C|1:8|2:A|1:6|1:4|1:3|1:6|1:B|1:6|2:A|1:8|7:C
1:8|5:7|1:A|1:5|1:4|1:2|1:5|1:A|1:4|1:5|2:A|1:7|2:8|4:C|9:D|1:C|2:8|5:D|3:C|1:A|1:7|4:C|5:8|1:9|1:8|1:9|2:C|1:9|11:8|13:7|1:A|1:6|4:B|1:A|1:7|1:5|2:4|1:7|1:4|13:7|5:A|1:4|1:7|8:8|4:9|1:8|4:5|1:4|1:5|1:A|2:C|4:D|5:C|1:8|4:A|1:6|2:A|1:3|1:6|1:5|2:A|1:8|1:9|13:C
4:7|3:A|1:4|1:2|1:5|2:7|2:9|3:8|3:7|1:A|1:7|1:5|2:A|3:7|1:8|4:C|1:8|1:C|1:D|2:C|2:D|2:C|1:9|1:A|1:7|4:C|5:8|1:9|1:8|3:C|1:8|1:7|4:8|2:7|2:8|16:7|1:E|3:B|1:6|2:A|1:5|2:4|1:7|1:4|1:A|2:7|2:A|2:7|7:A|1:4|3:A|1:4|1:A|11:8|2:9|1:7|6:A|2:8|1:A|5:6|2:3|3:6|1:5|5:A|1:8|19:C
1:8|2:7|3:5|2:4|1:5|2:7|4:C|7:D|1:9|1:D|2:C|2:8|3:7|4:A|1:7|1:A|1:7|1:8|1:9|1:C|2:8|1:7|1:8|3:C|1:9|4:8|1:9|2:8|3:C|2:8|1:7|2:8|1:7|3:8|17:7|1:A|1:B|1:6|1:4|3:5|1:4|1:5|1:4|1:7|2:5|13:7|1:4|1:A|1:7|2:A|1:4|1:7|6:8|3:7|2:A|3:4|5:3|1:1|1:3|1:6|2:A|1:8|4:C|2:D|6:C|2:A|1:8|18:C
2:7|1:A|2:5|2:2|1:5|2:7|5:C|7:D|1:C|6:D|1:C|2:8|1:9|3:C|2:8|2:7|2:A|1:4|1:2|1:5|2:A|2:7|2:8|1:7|1:8|1:9|1:8|1:9|3:C|9:8|1:7|1:8|2:7|4:8|7:7|3:A|1:6|3:5|2:A|3:5|1:7|1:A|1:4|13:7|1:A|1:5|1:A|3:5|5:4|3:2|3:4|1:5|4:A|6:6|1:A|13:C|1:9|2:C|2:A|1:8|17:C
3:A|1:5|2:2|1:5|2:7|8:C|5:D|1:C|5:D|1:C|2:8|1:9|9:C|1:A|1:7|1:8|1:7|2:8|1:A|3:7|1:A|1:7|1:9|2:7|3:A|1:7|2:A|2:7|12:A|2:7|4:A|2:5|2:4|1:2|8:4|1:5|1:A|1:4|1:A|13:7|1:4|1:A|3:4|1:2|1:4|2:A|3:7|9:8|1:A|6:6|1:A|8:C|1:D|7:C|2:A|1:8|16:C
2:A|1:5|1:4|1:2|2:5|1:7|6:C|2:8|3:C|4:D|1:C|3:D|1:9|3:8|9:C|2:8|2:C|10:8|1:9|3:C|1:8|13:7|1:A|2:7|1:A|2:7|3:A|2:5|8:4|1:3|4:4|1:A|1:4|1:A|13:7|2:5|2:A|1:5|2:4|5:7|10:8|6:6|1:5|1:A|16:C|2:A|1:8|7:C|1:9|7:C
1:A|1:4|1:2|1:4|2:5|1:7|1:9|5:C|1:8|2:C|1:8|3:C|3:D|1:C|2:D|1:C|2:7|1:8|3:C|1:9|5:C|3:8|1:C|1:8|3:7|6:8|1:7|2:C|3:8|4:7|2:8|14:7|8:5|3:4|1:5|5:4|1:A|1:4|1:A|1:7|1:A|12:7|1:4|2:A|2:5|1:4|1:A|4:7|10:8|1:A|1:6|1:5|1:6|2:5|1:4|1:5|1:8|16:C|3:A|7:C|1:9|5:C|1:8
1:A|2:2|2:5|1:7|1:C|1:9|5:C|1:8|2:C|1:8|4:C|2:D|1:C|1:D|1:C|2:7|1:8|9:C|1:8|1:7|3:8|1:9|1:C|3:7|5:8|1:7|2:C|1:9|2:8|2:7|1:8|14:7|1:8|1:7|4:5|2:4|2:5|4:4|2:5|4:4|1:A|1:4|1:5|1:7|1:A|7:7|3:A|2:7|1:4|2:A|1:5|1:A|1:4|1:5|4:7|1:A|10:8|1:A|6:5|1:A|17:C|3:A|3:C|3:8|3:A|2:6|2:3
1:6|1:2|1:4|1:5|1:A|1:8|3:9|5:C|2:8|6:C|1:9|1:C|1:D|1:8|2:7|10:C|1:7|2:8|3:C|1:9|1:7|3:A|2:8|1:9|1:7|1:9|2:C|6:8|14:7|9:5|5:4|3:5|3:4|1:A|2:4|2:A|2:7|5:A|5:7|1:A|1:5|1:A|1:4|1:5|2:4|5:A|11:8|6:6|1:A|7:C|1:9|7:C|2:9|1:8|5:A|1:4|4:3|1:4|1:5|2:A|1:8
1:4|1:5|1:4|1:2|5:4|1:5|2:A|2:7|3:8|1:9|4:C|2:9|1:C|2:7|1:9|1:C|1:9|7:C|1:8|1:7|1:8|2:9|2:C|1:9|1:8|1:A|3:7|1:9|1:8|1:7|3:C|3:8|1:C|1:8|3:7|1:8|1:7|2:8|2:7|4:A|3:5|1:4|2:5|1:4|4:5|6:4|2:5|3:4|1:A|2:4|3:A|1:7|1:A|1:7|1:A|1:7|7:A|1:4|2:A|2:5|1:4|6:A|10:8|1:A|2:6|1:5|2:6|1:A|8:C|1:8|5:A|2:6|4:3|1:6|1:A|1:5|3:A|1:8|1:9|2:C|1:9|2:C
2:5|1:7|2:9|2:8|2:7|2:5|7:4|4:5|2:7|3:8|3:C|1:9|2:C|1:9|3:C|2:7|1:8|1:9|3:C|3:8|1:7|1:5|1:A|3:8|2:C|1:9|2:8|1:7|1:C|1:8|2:7|2:8|1:7|3:8|2:7|1:A|13:5|6:4|2:5|3:4|2:A|1:4|15:A|1:4|2:A|1:5|1:A|2:6|7:A|8:8|9:A|2:6|3:3|7:6|3:A|1:8|2:9|3:A|1:8|1:9|1:C|1:9|6:C
1:5|1:8|15:C|2:8|2:7|1:5|2:4|2:5|2:A|7:7|1:8|1:9|3:8|4:C|3:8|1:7|1:5|2:7|1:8|2:C|2:9|2:8|1:7|1:C|1:8|2:7|2:8|1:7|2:8|3:7|3:5|2:4|4:5|1:4|5:5|5:4|2:5|3:4|1:5|1:A|1:2|1:5|1:7|1:A|1:7|12:A|1:4|2:A|3:6|10:A|3:5|1:4|11:3|1:A|1:8|16:C|3:A|1:8|1:9|6:C|1:9
1:8|19:C|1:9|1:C|3:7|2:9|1:8|1:C|2:8|1:7|3:A|4:5|1:7|3:A|1:7|1:A|3:8|1:7|1:5|1:7|1:8|2:C|2:9|12:8|1:A|19:5|2:4|3:5|4:4|1:A|1:2|1:4|8:A|6:7|1:A|1:4|5:6|9:3|2:4|1:5|7:A|1:5|1:A|3:5|2:A|18:C|3:A|1:8|6:C|1:9
18:C|1:9|2:C|1:9|2:7|1:8|10:C|1:A|1:7|2:8|3:7|4:A|1:5|2:A|1:7|1:4|1:5|1:A|5:7|1:A|4:7|3:A|2:5|1:4|3:2|3:4|1:2|7:4|1:5|13:4|1:5|2:4|8:A|3:7|5:A|2:6|5:3|1:5|6:A|1:8|2:A|7:8|1:A|1:5|1:A|2:5|1:A|1:5|1:A|18:C|3:A|1:8|6:C
13:C|5:9|3:C|3:7|1:8|1:9|5:C|1:9|2:C|1:9|1:7|2:8|2:9|6:8|2:7|2:8|1:4|1:A|1:7|2:8|2:7|3:A|2:7|2:A|1:5|1:4|20:2|5:1|2:2|4:1|1:5|2:4|8:A|1:7|7:A|2:6|4:A|1:6|4:A|1:8|2:A|10:8|1:A|1:5|2:A|3:5|1:6|1:8|18:C|3:A|1:8|1:C|1:9|3:C
21:C|3:7|3:9|3:C|1:9|3:C|3:8|4:C|8:8|1:7|1:A|1:7|2:8|1:C|4:7|1:A|1:9|1:8|2:7|2:5|1:4|1:5|1:4|4:5|4:4|5:5|14:4|1:2|1:A|2:4|16:A|2:6|4:A|1:6|4:A|2:8|1:A|2:8|1:A|8:8|1:A|1:6|2:A|3:6|1:A|19:C|3:A|1:8|2:C|2:E
20:C|1:7|2:5|1:8|3:9|2:8|2:9|3:C|1:7|2:8|1:9|1:C|2:9|4:8|2:7|2:8|1:A|1:C|1:8|2:7|2:8|1:7|2:8|3:A|12:5|7:4|1:5|15:4|1:A|1:5|1:2|1:5|2:A|2:7|12:A|2:6|1:A|4:6|6:A|3:8|1:A|7:8|2:A|7:6|19:C|1:A|1:6|5:E
19:C|1:8|2:5|1:7|2:9|1:8|1:9|4:8|2:C|1:8|1:7|1:8|4:9|5:8|2:7|2:8|1:A|1:C|1:8|3:7|1:8|4:7|13:5|8:4|3:5|12:4|1:3|1:5|1:A|1:3|1:5|16:A|2:6|2:A|4:6|6:A|8:8|1:A|2:8|2:A|6:6|1:A|19:C|1:E|1:B|4:E
19:C|1:7|2:5|1:8|3:9|7:8|2:7|1:8|4:9|5:8|1:7|2:8|1:7|1:8|2:9|3:7|3:A|15:5|1:4|1:5|1:4|3:5|2:4|3:5|11:4|2:3|1:5|1:A|1:3|1:5|16:A|3:6|1:A|4:6|6:A|1:8|4:A|6:8|2:A|7:6|18:C|3:E|1:B|3:E
19:C|2:5|1:7|1:9|9:8|3:7|1:8|4:9|2:8|2:7|1:A|1:7|2:8|1:7|4:8|2:7|18:5|7:4|2:5|16:4|1:A|2:4|17:A|1:3|1:6|2:A|4:6|13:A|1:8|1:A|2:8|1:6|1:A|6:6|1:A|16:C|8:E
2:7|2:8|2:9|12:C|1:8|2:5|1:7|10:8|3:7|3:8|1:C|1:8|2:7|2:8|1:7|4:8|2:9|2:8|1:7|5:5|1:4|6:5|2:4|8:5|4:4|2:5|10:4|1:5|5:4|1:A|1:4|1:3|17:A|2:6|1:A|5:6|12:A|3:8|1:A|1:8|1:A|1:6|1:A|6:6|1:8|6:C|2:E|1:A|6:E|7:B|1:E
1:6|2:4|4:5|5:7|2:8|1:9|2:8|1:9|1:8|2:5|1:7|10:8|1:5|2:7|9:8|1:7|1:8|1:9|1:8|1:C|3:8|1:7|6:5|1:4|4:5|1:4|1:5|2:4|7:5|1:4|1:5|1:4|4:5|9:4|2:5|5:4|1:A|3:6|1:A|24:6|12:A|1:8|2:A|1:8|1:A|1:6|1:A|1:6|8:A|1:E|2:6|18:B
2:A|1:5|2:4|7:2|1:4|1:5|4:A|6:7|7:8|1:7|1:5|3:7|1:8|3:7|7:8|1:C|2:8|1:7|1:A|3:5|1:A|7:5|1:4|18:5|10:4|1:5|3:4|1:3|3:6|2:B|3:6|14:A|2:6|1:A|5:6|18:A|7:6|3:3|7:B|13:E|1:A
10:8|1:7|4:A|1:E|1:B|1:3|6:2|2:4|4:5|9:7|8:8|1:C|1:8|1:7|1:5|1:7|14:5|2:4|4:5|9:4|1:5|6:4|2:3|5:4|3:3|4:B|17:A|4:6|1:A|3:6|4:A|9:6|10:3|3:6|1:3|2:B|19:E|1:C
3:8|7:9|1:C|5:8|2:C|1:8|4:7|3:5|3:4|6:2|3:4|1:5|2:A|3:7|1:8|2:C|1:9|2:8|3:7|1:A|4:7|29:5|2:6|3:5|1:4|2:6|5:B|1:3|1:6|18:A|7:6|4:3|1:1|4:3|6:6|6:A|8:6|1:B|1:E|4:C|13:E|1:C
3:8|1:9|1:8|6:9|3:8|1:7|1:5|1:A|1:9|2:8|1:7|1:8|7:7|3:5|1:7|3:5|5:4|1:5|1:A|1:7|1:8|1:A|2:7|1:5|1:A|1:4|16:2|19:4|2:3|3:4|2:3|1:6|5:B|4:6|17:A|3:6|5:3|3:6|18:A|7:6|1:B|2:E|3:C|13:E|1:8
6:8|4:9|3:8|1:7|3:5|1:8|1:9|1:8|1:7|1:8|6:7|3:5|5:7|5:5|1:7|1:A|1:8|1:C|6:7|1:5|5:4|27:2|8:1|1:3|5:B|1:3|4:6|17:A|9:6|19:A|1:6|1:A|4:6|4:B|1:E|2:C|13:E|1:C|1:8
13:8|3:5|1:7|1:8|1:9|3:8|5:7|1:A|2:5|5:7|6:5|2:7|1:A|1:C|1:7|6:8|24:5|3:4|3:5|7:4|2:6|6:B|2:3|2:6|1:3|1:6|1:A|1:6|16:A|1:3|1:6|1:A|6:6|19:A|1:6|1:A|1:6|6:B|1:E|2:C|13:E|1:C|1:8
8:8|1:9|4:8|1:A|1:5|2:7|1:9|1:8|1:7|2:8|5:7|1:4|2:5|5:7|7:5|2:8|1:A|1:7|6:8|1:A|31:5|2:4|3:6|6:B|3:6|1:3|2:6|1:3|1:6|3:A|1:6|14:A|9:6|19:A|2:6|8:B|16:E|1:C
10:8|1:9|2:A|1:8|4:9|4:8|4:7|3:5|5:7|7:5|3:7|1:A|1:7|4:8|4:7|2:5|1:4|27:5|1:4|2:6|7:B|7:6|1:3|1:6|2:A|1:6|2:A|1:6|12:A|3:6|1:A|6:6|18:A|1:E|10:B|16:E
10:8|1:7|2:5|1:A|3:8|3:7|2:8|3:7|3:5|6:7|7:5|2:7|2:A|1:7|4:8|4:7|2:5|1:4|27:5|1:4|1:6|6:B|9:6|1:3|2:6|1:A|2:6|1:A|2:6|12:A|1:3|8:6|17:A|3:E|10:B|15:E
10:8|3:5|6:7|1:8|2:7|1:8|2:7|3:5|5:7|8:5|2:7|2:5|1:7|4:8|1:7|1:A|1:7|2:A|1:5|1:4|14:5|2:4|2:5|1:4|3:5|1:4|4:5|1:4|1:6|4:B|14:6|1:A|5:6|12:A|3:6|1:A|6:6|14:A|5:E|10:B|15:E
9:8|1:5|2:4|1:5|12:7|3:5|2:7|1:A|2:7|7:5|2:7|2:5|4:7|1:8|3:7|3:A|1:7|12:5|5:4|3:5|3:4|6:5|1:6|3:B|15:6|1:A|5:6|7:A|1:6|4:A|1:6|1:3|1:6|1:A|6:6|12:A|8:E|10:B|1:E|1:C|12:E
8:8|1:7|2:4|1:5|12:7|3:5|5:7|8:5|2:7|1:4|1:5|5:7|1:A|4:7|2:A|3:5|1:4|8:5|12:4|5:5|1:6|2:B|14:6|1:3|1:6|1:A|5:6|5:A|4:6|3:A|1:6|1:3|9:6|9:A|2:E|4:B|5:E|10:B|13:E
7:8|1:7|3:4|12:7|1:A|2:5|6:7|7:5|2:7|1:A|1:4|12:7|2:A|2:5|1:4|4:5|1:4|3:5|12:4|5:5|14:6|1:3|2:6|1:3|1:6|1:A|6:6|4:A|1:6|7:A|3:6|1:A|6:6|7:A|2:E|1:B|2:E|3:B|5:E|11:B|12:E
7:8|1:5|2:4|1:5|12:7|3:5|5:7|8:5|2:7|1:4|1:5|5:7|1:5|2:7|1:A|3:7|3:A|1:5|3:4|1:5|3:4|4:5|2:4|4:5|3:4|6:5|14:6|1:3|2:6|1:3|2:6|1:A|5:6|4:A|3:6|2:A|4:6|1:3|9:6|4:A|1:6|10:B|2:E|2:B|1:E|7:B|6:F|9:E
6:8|1:5|2:4|1:5|12:7|2:5|1:A|6:7|8:5|2:7|1:4|5:7|4:5|1:A|4:7|2:A|1:5|5:4|4:5|1:4|1:5|3:4|3:5|1:4|1:5|1:4|5:5|1:4|14:6|1:3|2:6|1:3|21:6|1:3|10:6|2:A|2:E|19:B|10:F|1:E|7:B
6:7|3:5|11:7|1:A|1:5|1:4|1:5|1:A|5:7|7:5|1:4|2:7|1:4|1:5|5:7|6:5|2:A|1:7|3:A|1:5|1:4|1:5|2:4|7:5|1:4|3:5|2:4|7:5|1:4|14:6|1:3|2:6|2:3|16:6|4:A|1:6|1:3|1:6|1:A|7:6|11:B|5:E|5:B|1:E|12:F|7:B
1:1|3:2|3:4|6:5|7:7|2:A|1:5|7:7|5:5|1:4|2:5|2:7|1:4|5:7|8:5|1:A|1:7|3:A|1:5|4:4|3:5|1:4|4:5|1:4|11:5|1:4|14:6|1:3|3:6|1:3|16:6|3:A|2:6|1:3|7:6|4:B|1:E|18:B|15:F|1:6|1:B|3:E
1:A|1:5|1:4|3:1|2:2|6:1|3:2|4:4|4:5|6:7|1:A|1:7|2:5|1:A|1:5|1:7|2:A|1:5|5:7|8:5|6:7|3:5|5:4|1:5|6:4|6:5|4:4|6:6|1:B|7:6|2:3|2:6|1:3|12:6|1:A|15:6|23:B|5:F|1:E|4:F|1:B|6:F|4:E
1:8|1:7|1:4|2:2|1:4|5:5|4:4|1:2|1:4|2:2|6:1|2:2|2:4|26:5|6:7|24:5|1:A|17:6|2:3|5:6|5:A|1:6|1:A|9:6|1:3|3:6|24:B|5:F|1:B|1:3|4:F|1:3|1:6|5:F|1:8|1:A|2:E
1:9|1:A|1:4|1:2|1:4|5:5|2:7|2:A|3:8|1:A|1:5|3:2|6:4|8:2|3:5|13:2|1:4|1:2|1:4|3:5|1:A|1:7|1:A|1:5|11:4|2:5|9:4|1:5|18:6|2:3|4:6|8:A|9:6|1:3|1:6|25:B|6:F|1:6|1:1|4:F|1:1|1:2|6:F|1:A|2:E
1:9|1:E|1:5|1:4|5:5|1:7|2:A|6:9|1:A|1:5|1:4|7:5|7:4|1:2|2:7|6:4|12:2|3:4|2:5|1:4|1:2|3:1|1:2|1:1|3:2|15:1|1:3|2:1|1:3|5:1|6:3|2:6|2:3|5:6|2:A|3:6|1:A|7:6|1:A|3:6|26:B|6:F|2:1|1:E|3:F|2:1|6:F|1:8|1:A|1:E
1:5|1:E|2:A|1:7|4:5|1:7|1:A|2:9|1:A|2:5|2:A|1:E|1:A|7:5|3:4|2:5|2:4|1:5|3:A|1:4|5:5|13:4|3:5|2:A|1:4|3:2|1:4|18:2|16:3|2:6|2:3|21:6|27:B|5:F|1:E|2:1|1:4|2:F|1:5|2:1|1:A|5:F|2:8|1:A
1:2|3:A|5:5|1:A|1:8|1:9|1:A|4:5|1:2|1:A|1:E|1:A|6:5|5:4|2:5|1:A|1:8|1:A|7:5|14:4|4:5|7:4|15:2|1:4|6:3|3:6|7:3|3:6|1:3|19:6|29:B|5:F|1:5|3:1|2:F|3:1|1:2|5:F|1:C|1:8|1:A
1:2|1:5|1:9|2:A|4:5|1:A|1:9|1:8|4:5|2:2|1:4|1:F|2:A|4:5|6:4|4:A|1:8|1:A|6:5|26:4|10:2|1:4|2:2|2:4|1:3|1:6|4:3|3:6|7:3|3:6|2:3|16:6|30:B|1:E|5:F|1:2|1:4|1:5|1:1|2:F|1:1|1:4|1:2|1:1|6:F|2:8
1:2|1:A|1:9|1:A|1:7|3:5|2:A|1:9|1:A|3:5|1:4|2:2|1:4|1:C|1:8|1:A|4:5|1:4|1:2|4:4|2:A|1:7|4:A|5:5|28:4|1:2|3:4|4:2|1:4|3:2|1:4|1:3|1:6|4:3|3:6|8:3|2:6|2:3|14:6|33:B|5:F|1:A|3:F|1:5|1:A|3:F|1:B|1:E|4:F|1:C|1:8|1:A
1:5|1:A|1:9|2:A|4:5|1:A|1:9|1:A|3:5|3:2|1:5|1:C|1:A|4:5|5:2|2:4|1:5|2:A|1:8|3:A|4:5|28:4|1:2|1:4|7:2|1:4|3:2|1:4|6:3|1:6|10:3|2:6|2:3|13:6|34:B|4:F|1:5|4:F|1:A|1:6|4:F|1:B|4:F|1:6|2:A
1:5|1:A|1:9|2:A|4:5|1:A|2:8|1:A|1:5|1:4|2:2|1:4|1:A|1:C|1:A|3:5|1:4|6:2|2:4|2:A|1:8|5:A|3:5|6:4|1:2|10:4|1:2|8:4|10:2|1:4|3:2|1:4|3:3|1:6|2:3|5:6|6:3|2:6|2:3|11:6|34:B|2:6|4:F|1:A|10:F|1:A|4:F|1:3|1:6|1:A
1:A|1:9|1:8|1:A|6:5|1:A|1:9|1:8|1:5|3:2|1:5|1:C|1:8|1:A|3:5|8:2|1:4|2:A|1:5|2:A|6:5|7:4|1:2|9:4|1:2|6:4|12:2|1:4|4:2|2:3|1:6|13:3|1:1|1:6|4:3|9:6|33:B|3:6|1:5|19:F|1:E|2:3|1:A
1:A|1:9|2:A|6:5|1:A|1:8|1:C|1:E|1:6|1:5|1:A|1:F|1:C|1:A|3:5|1:4|8:2|1:5|1:A|1:7|1:4|7:5|17:4|3:2|1:4|2:2|3:4|16:2|17:3|1:6|2:3|1:1|1:3|7:6|33:B|2:6|4:5|1:A|18:F|4:3
1:9|1:8|1:A|8:5|3:A|2:E|1:C|2:A|3:5|1:4|9:2|2:7|8:5|17:4|26:2|1:4|17:3|1:6|1:3|1:1|1:3|1:6|3:A|2:6|32:B|3:6|1:A|5:6|1:A|16:F|1:A|4:3
1:8|1:A|10:5|2:4|1:5|3:A|4:5|1:4|8:2|2:5|1:7|1:2|6:5|2:4|1:5|14:4|24:2|4:4|15:3|1:1|1:3|2:6|1:1|1:3|1:6|1:5|2:6|33:B|3:6|1:5|6:6|1:5|15:F|1:E|1:6|4:3
1:A|10:5|1:4|2:2|1:4|6:5|1:4|9:2|1:7|2:5|1:4|2:5|2:A|5:5|1:4|1:5|12:4|1:2|1:4|6:2|10:4|4:2|6:4|17:3|1:6|1:3|1:1|2:3|1:6|34:B|7:6|4:5|2:6|14:F|2:3|1:6|3:3
10:5|1:4|3:2|1:4|6:5|1:4|5:2|1:4|2:2|1:4|1:5|1:7|1:2|1:4|1:5|3:A|4:5|1:4|1:5|10:4|1:2|1:4|2:2|1:4|2:2|14:4|3:2|6:4|18:3|1:A|1:3|1:1|1:3|33:B|1:3|9:6|2:5|2:6|3:B|1:E|10:F|1:6|1:A|3:3|1:6|2:3
10:5|3:2|5:4|2:5|1:4|9:2|3:5|1:2|3:5|2:A|1:5|1:4|2:5|12:4|11:2|4:4|5:2|1:4|3:2|2:4|1:2|3:4|17:3|1:1|1:6|2:3|34:B|2:3|8:6|1:5|2:6|3:B|3:6|1:A|6:F|1:A|1:6|1:3|2:6|3:3|1:6|1:3
9:5|1:4|3:2|8:4|9:2|2:5|1:2|1:4|4:5|1:A|2:4|2:5|13:4|4:2|7:4|10:2|1:4|1:2|6:4|15:3|1:4|1:3|1:1|1:6|34:B|1:3|1:4|3:3|5:6|1:5|2:6|4:B|14:6|2:3|1:6|4:3
8:5|1:4|3:2|8:4|9:2|2:5|1:7|1:2|1:4|5:5|2:4|2:5|13:4|4:2|3:4|2:2|2:4|9:2|1:4|2:2|6:4|15:3|1:1|1:3|34:B|1:6|5:3|1:2|1:3|3:6|1:4|1:6|4:B|17:6|2:3|1:6|3:3
]] }
  },
  wallpaper_pacific = {
    w = 176, h = 220,
    pal = {
    rgbm(1.0000, 0.6549, 0.5294, 1.00), -- 1
    rgbm(1.0000, 0.6118, 0.5059, 1.00), -- 2
    rgbm(1.0000, 0.5294, 0.5137, 1.00), -- 3
    rgbm(0.9922, 0.5255, 0.4588, 1.00), -- 4
    rgbm(1.0000, 0.4157, 0.5020, 1.00), -- 5
    rgbm(0.9961, 0.3098, 0.3529, 1.00), -- 6
    rgbm(0.9137, 0.2431, 0.3686, 1.00), -- 7
    rgbm(0.7608, 0.1569, 0.2078, 1.00), -- 8
    rgbm(0.6314, 0.0941, 0.1725, 1.00), -- 9
    rgbm(0.4941, 0.0588, 0.1569, 1.00), -- A
    rgbm(0.3843, 0.0353, 0.1373, 1.00), -- B
    rgbm(0.2863, 0.0039, 0.0980, 1.00), -- C
    rgbm(0.0667, 0.0078, 0.0235, 1.00), -- D
    rgbm(0.1176, 0.0000, 0.0392, 1.00), -- E
    rgbm(0.0000, 0.0000, 0.0000, 1.00), -- F
    },
    rle = { [[
136:5|40:7
144:5|32:7
145:5|3:7|3:5|25:7
153:5|23:7
158:5|18:7
162:5|14:7
167:5|9:7
174:5|2:7
175:5|1:7
176:5
176:5
176:5
176:5
176:5
176:5
176:5
176:5
176:5
176:5
44:5|25:3|3:5|8:3|96:5
33:5|3:3|3:5|48:3|1:5|5:3|83:5
29:5|3:3|1:5|68:3|75:5
16:5|1:3|3:5|87:3|69:5
12:5|100:3|64:5
1:5|119:3|2:5|3:3|51:5
128:3|48:5
137:3|39:5
140:3|36:5
148:3|28:5
152:3|24:5
152:3|24:5
154:3|22:5
64:3|4:1|12:3|2:1|80:3|14:5
54:3|2:1|8:3|7:1|3:3|12:1|76:3|14:5
24:3|78:1|63:3|11:5
21:3|88:1|59:3|8:5
19:3|95:1|56:3|6:5
11:3|110:1|52:3|3:5
5:3|122:1|49:3
3:3|125:1|48:3
132:1|4:3|1:1|39:3
134:1|4:2|38:3
136:1|5:2|35:3
137:1|6:2|1:3|1:2|31:3
138:1|13:2|25:3
141:1|13:2|22:3
138:1|17:2|21:3
139:1|20:2|17:3
136:1|26:2|14:3
1:2|135:1|27:2|13:3
137:1|28:2|11:3
137:1|30:2|9:3
1:2|135:1|32:2|2:3|6:4
1:2|132:1|34:2|9:4
7:2|122:1|37:2|10:4
13:2|115:1|34:2|14:4
14:2|66:1|1:4|45:1|36:2|14:4
16:2|60:1|1:2|1:4|1:A|1:E|1:D|1:B|38:1|40:2|16:4
22:2|54:1|1:B|5:F|1:8|37:1|39:2|17:4
29:2|46:1|1:2|1:D|2:F|1:D|2:F|1:A|34:1|41:2|18:4
34:2|41:1|1:8|1:F|1:D|2:F|1:D|1:F|1:B|30:1|45:2|18:4
37:2|3:1|3:2|32:1|1:C|1:D|5:F|1:C|20:1|1:2|4:1|48:2|20:4
55:2|1:1|8:2|10:1|1:4|7:F|1:C|3:1|1:2|4:1|59:2|26:4
2:2|3:4|65:2|1:1|2:2|1:1|1:8|5:F|1:D|1:F|1:C|1:2|1:1|1:2|1:1|61:2|28:4
1:2|6:4|1:2|1:4|3:2|1:4|1:2|1:4|58:2|1:1|1:A|7:F|1:C|1:2|1:1|45:2|1:4|3:2|1:4|4:2|37:4
8:4|2:2|1:4|62:2|1:1|1:B|7:F|1:C|47:2|3:4|2:2|1:4|1:2|39:4
11:4|2:2|1:4|2:2|2:4|4:2|1:4|50:2|1:1|1:C|7:F|1:C|43:2|3:4|1:2|1:4|1:1|44:4
19:4|3:2|2:4|50:2|1:C|7:F|1:D|1:4|18:2|5:4|5:2|17:4|2:2|1:9|2:D|1:C|40:4|1:8
36:4|12:2|1:4|25:2|1:E|8:F|1:8|1:1|11:2|32:4|1:2|1:4|1:B|4:F|1:8|1:2|38:4|1:9
62:4|2:2|1:4|9:2|1:E|8:F|1:A|1:1|3:2|41:4|1:E|1:D|4:F|1:9|1:2|38:4|1:A
72:4|1:2|1:4|1:D|8:F|1:A|1:2|44:4|1:E|5:F|1:B|38:4|1:8|1:E
15:4|1:8|2:A|1:6|53:4|1:2|1:8|9:F|1:8|1:2|44:4|1:D|3:F|1:D|1:F|1:A|37:4|1:6|1:C|1:F
13:4|1:8|1:B|1:E|1:D|1:C|1:B|53:4|1:8|1:E|9:F|1:9|44:4|1:8|4:F|1:D|1:F|1:A|34:4|2:6|1:4|1:A|2:F
14:4|1:8|1:C|1:E|1:F|1:E|1:6|51:4|1:A|1:D|8:F|1:D|1:F|1:9|1:2|43:4|1:8|6:F|1:B|28:4|5:6|3:4|1:8|1:D|2:F
15:4|1:C|1:D|2:F|1:7|50:4|1:B|9:F|1:D|2:F|1:A|44:4|1:8|6:F|1:C|22:4|13:6|1:9|1:E|3:F
14:4|1:B|1:D|1:F|1:D|1:F|1:9|48:4|1:A|1:E|10:F|1:D|2:F|1:9|44:4|1:6|2:F|2:D|2:F|1:E|16:4|17:6|1:4|1:8|5:F
13:4|1:7|1:D|3:F|2:D|1:B|46:4|1:8|1:D|13:F|1:D|1:6|44:4|1:8|2:F|1:D|3:F|1:D|13:4|21:6|1:C|5:F
13:4|1:B|1:F|1:D|1:F|2:D|2:F|1:9|44:4|1:8|1:E|14:F|1:B|45:4|1:7|7:F|1:6|3:4|3:6|1:4|25:6|1:B|6:F
10:4|1:6|1:4|1:8|1:D|7:F|1:E|44:4|1:8|13:F|1:D|1:F|1:A|3:4|1:8|23:4|16:6|1:4|1:6|1:8|1:D|6:F|1:9|1:4|30:6|1:8|1:D|2:F|1:D|3:F
6:6|2:4|2:6|1:4|1:8|1:E|8:F|1:E|1:6|43:4|1:8|1:F|1:D|13:F|1:A|1:4|1:8|1:E|1:A|3:4|1:6|2:4|33:6|1:4|1:8|1:D|1:F|1:D|1:F|1:D|3:F|1:A|1:4|30:6|1:B|7:F
3:6|1:4|1:6|1:4|2:6|1:4|1:6|1:C|9:F|1:D|1:F|1:8|1:4|5:6|1:4|2:6|3:4|21:6|2:4|2:6|4:4|1:6|1:4|1:C|1:F|1:D|13:F|1:B|1:9|1:D|1:F|1:C|1:6|1:4|3:6|1:4|34:6|1:B|8:F|1:C|31:6|2:D|6:F
7:6|1:4|1:8|1:E|1:F|1:D|10:F|1:8|1:4|40:6|1:4|1:A|2:F|1:D|12:F|3:D|3:F|1:B|39:6|1:C|8:F|1:D|1:8|29:6|1:8|8:F
7:6|1:8|1:E|13:F|1:8|36:6|1:4|2:6|2:4|1:8|1:E|16:F|1:D|4:F|1:D|1:E|38:6|1:C|9:F|1:A|29:6|1:9|8:F
6:6|1:8|1:E|1:F|2:D|11:F|1:8|39:6|1:9|1:C|1:E|4:F|1:D|16:F|1:D|1:F|1:D|1:8|37:6|1:C|9:F|1:C|29:6|1:A|8:F
6:6|1:C|2:F|2:D|11:F|1:8|38:6|1:8|1:D|3:F|1:D|22:F|1:8|37:6|1:C|9:F|1:D|1:8|28:6|1:C|8:F
5:6|1:8|16:F|1:8|38:6|1:A|23:F|1:D|3:F|1:8|37:6|1:E|10:F|1:8|28:6|1:C|8:F
5:6|1:A|16:F|1:8|38:6|1:A|18:F|1:D|8:F|1:A|36:6|1:8|11:F|1:8|28:6|1:C|8:F
5:6|2:D|15:F|1:A|1:8|37:6|1:C|27:F|1:A|36:6|1:A|11:F|1:8|27:6|1:8|1:D|8:F
4:6|1:A|1:D|16:F|1:D|1:E|1:8|35:6|1:8|1:D|27:F|1:8|36:6|1:E|11:F|1:9|27:6|1:A|9:F
3:6|1:8|1:E|19:F|1:8|35:6|1:A|2:F|1:D|24:F|1:D|1:8|36:6|1:E|11:F|1:C|3:6|1:8|22:6|1:8|1:B|9:F
1:6|1:8|1:6|1:B|1:F|1:D|18:F|1:9|35:6|1:B|28:F|1:8|36:6|1:D|11:F|1:E|9:6|1:8|2:6|1:8|7:6|1:8|1:6|2:8|1:6|2:8|1:C|9:F
3:8|1:E|20:F|1:B|1:6|1:8|1:6|1:8|1:6|1:8|29:6|1:B|28:F|1:A|35:6|1:8|1:D|10:F|2:D|2:8|16:6|3:8|1:6|5:8|1:E|9:F
3:8|1:D|2:F|1:D|17:F|1:C|1:6|5:8|1:6|8:8|18:6|1:8|1:6|1:C|28:F|1:C|1:6|1:8|33:6|1:8|13:F|1:9|6:6|1:8|1:6|2:8|2:6|13:8|1:6|1:E|9:F
2:8|1:B|21:F|1:D|33:8|1:6|1:8|1:D|1:F|1:D|26:F|1:E|1:8|1:6|1:8|7:6|6:8|1:6|18:8|1:A|11:F|1:D|1:F|1:C|1:8|1:9|1:B|23:8|1:E|1:D|8:F
2:8|1:C|2:F|1:D|19:F|1:9|33:8|1:9|2:F|1:D|27:F|1:A|34:8|1:C|14:F|1:E|1:D|1:F|1:B|22:8|2:D|8:F
1:8|1:9|1:E|1:F|1:D|20:F|1:B|33:8|1:E|30:F|1:D|1:9|33:8|1:E|13:F|1:D|3:F|1:E|1:9|9:8|6:9|1:8|3:9|1:8|1:A|10:F
1:E|1:D|23:F|1:E|32:8|1:9|1:D|31:F|1:D|1:C|1:A|7:9|1:A|22:9|1:A|19:F|1:C|2:9|1:A|8:9|5:A|1:9|3:A|1:B|10:F
1:D|25:F|1:A|4:9|1:8|8:9|1:A|14:9|1:A|2:C|1:E|33:F|1:E|1:A|1:9|5:A|5:9|1:A|8:9|3:A|1:9|2:A|1:C|1:B|1:A|1:9|1:C|19:F|1:C|1:9|19:A|1:B|1:D|9:F
26:F|1:C|1:A|1:9|2:A|1:B|4:C|2:E|3:D|1:C|1:A|1:9|2:A|1:9|8:A|1:E|37:F|1:C|1:A|1:9|20:A|1:9|1:A|1:C|1:D|1:F|1:C|2:A|1:C|19:F|1:E|18:A|1:B|1:A|1:B|1:E|9:F
26:F|1:C|1:9|1:A|1:C|1:D|10:F|1:D|1:B|1:9|10:A|1:B|1:F|1:D|34:F|1:D|1:F|1:D|1:C|22:A|1:C|3:F|1:B|2:A|1:E|20:F|1:C|2:A|2:B|2:A|14:B|1:C|1:D|8:F
26:F|1:C|1:A|1:E|11:F|1:D|1:F|1:D|1:C|10:A|1:C|39:F|1:D|1:C|19:A|1:B|1:C|1:D|3:F|1:E|2:C|1:D|20:F|1:E|21:B|1:D|8:F
26:F|1:E|1:C|13:F|1:D|1:F|1:E|10:A|1:E|40:F|1:E|6:A|1:B|9:A|1:B|1:C|1:E|2:D|29:F|2:C|19:B|1:D|8:F
25:F|3:D|16:F|1:B|1:A|1:B|4:A|1:B|2:A|1:D|41:F|1:E|1:B|4:A|1:B|2:A|6:B|1:A|1:E|1:D|32:F|1:D|2:E|17:B|1:C|9:F
44:F|1:C|2:A|1:9|4:A|1:9|1:A|1:D|42:F|3:E|2:C|1:B|9:A|1:E|6:F|1:D|28:F|1:D|1:B|4:A|12:B|1:C|9:F
44:F|1:C|7:9|1:8|1:A|48:F|2:D|2:E|1:C|1:A|4:9|2:D|35:F|1:E|1:A|1:9|14:A|1:E|9:F
44:F|1:E|2:9|2:A|1:9|1:A|1:9|1:A|1:C|49:F|1:D|2:F|1:D|1:E|2:A|1:C|1:E|1:D|37:F|1:E|1:B|11:A|1:B|1:A|1:B|1:E|9:F
44:F|1:E|7:A|1:B|1:E|53:F|1:E|2:A|1:D|40:F|1:B|8:A|1:B|3:A|1:9|1:A|1:E|9:F
45:F|2:E|2:D|3:E|1:D|54:F|1:D|1:B|1:C|41:F|1:C|6:A|1:B|1:E|1:D|1:E|2:C|2:B|1:D|9:F
107:F|1:D|1:C|1:D|38:F|1:D|2:F|1:E|1:A|1:B|2:A|1:B|1:C|1:D|6:F|1:D|10:F
107:F|2:D|42:F|1:D|1:E|3:C|1:E|19:F
49:F|1:D|126:F
107:F|1:D|44:F|1:D|23:F
176:F
176:F
176:F
108:F|3:D|65:F
107:F|1:D|2:E|66:F
107:F|2:E|1:D|66:F
108:F|1:D|67:F
176:F
176:F
176:F
176:F
176:F
176:F
176:F
176:F
176:F
79:F|1:D|19:F|2:D|75:F
94:F|1:D|3:F|2:D|4:F|1:D|30:F|1:D|5:F|34:D|1:F
56:F|1:D|4:F|5:D|3:F|13:D|4:E|5:C|4:B|1:A|2:B|1:A|1:C|13:F|1:D|1:E|1:C|6:E|14:C|1:B|4:A|11:9|7:8|7:9|5:A|2:B|2:C|1:E
35:F|7:D|4:E|8:C|4:B|1:C|7:B|4:C|2:E|3:C|6:E|2:C|3:B|3:A|2:9|8:8|1:A|4:E|3:D|6:F|1:D|1:B|4:9|2:A|4:9|3:A|2:B|5:C|2:B|2:A|11:9|3:8|13:9|2:A|2:B|5:C|1:E
2:F|7:D|2:E|5:D|10:E|3:C|5:E|1:C|1:B|1:A|5:B|4:A|5:9|9:8|2:9|1:A|1:B|2:C|1:E|4:D|1:E|2:C|3:E|2:D|1:F|1:E|1:C|2:B|4:A|3:9|7:8|1:7|1:8|1:9|4:A|2:B|1:C|2:E|2:D|1:F|1:D|1:A|10:8|1:9|2:A|1:B|6:C|1:B|2:A|2:9|24:8|2:9|2:A|2:B|4:C|2:E
1:C|1:B|1:A|13:B|2:C|4:B|3:A|6:9|3:A|1:9|11:8|2:7|6:8|1:7|6:8|1:9|1:A|6:B|5:C|2:E|4:D|1:E|1:C|2:B|4:A|2:9|9:8|1:7|6:8|2:9|1:A|1:B|4:C|1:9|1:7|9:8|1:9|2:A|1:B|6:C|1:B|2:A|2:9|25:8|1:9|2:A|2:B|5:C|1:E
5:9|8:A|6:B|3:A|3:9|11:8|15:7|1:8|5:7|5:8|3:9|4:A|3:B|3:C|5:E|2:C|2:B|3:A|3:9|2:8|4:7|2:8|3:7|8:8|2:9|3:A|1:8|5:7|5:8|2:9|1:A|1:B|6:C|1:B|2:A|1:9|26:8|2:9|1:A|3:B|5:C
4:8|4:9|4:A|7:B|3:A|1:9|5:8|7:7|1:6|6:7|12:6|5:7|3:8|3:9|3:A|2:B|3:C|7:E|2:C|3:B|2:A|2:9|7:8|7:7|8:8|3:9|1:8|3:7|7:8|2:9|1:A|2:B|5:C|1:B|2:A|2:9|25:8|2:9|2:A|2:B|5:C
2:7|4:8|3:9|3:A|3:B|3:C|2:B|2:A|1:9|3:8|1:7|31:6|1:7|3:8|3:9|2:A|3:B|2:C|4:E|2:D|3:E|2:C|1:B|3:A|2:9|9:8|5:7|22:8|2:9|1:A|2:B|5:C|1:B|2:A|3:9|24:8|1:9|3:A|2:B|5:C
1:6|1:7|4:8|3:9|3:A|2:B|5:C|2:B|1:A|1:9|3:8|1:7|31:6|1:7|3:8|3:9|2:A|3:B|3:C|3:E|2:D|3:E|2:C|1:B|3:A|2:9|9:8|3:7|24:8|2:9|1:A|2:B|5:C|1:B|2:A|4:9|22:8|2:9|2:A|3:B|5:C
2:6|4:8|2:9|3:A|2:B|7:C|1:B|1:A|1:9|3:8|33:6|1:7|2:8|3:9|2:A|3:B|3:C|3:E|3:D|3:E|1:C|2:B|2:A|2:9|36:8|1:9|2:A|2:B|5:C|1:B|2:A|5:9|21:8|2:9|2:A|3:B|5:C
3:6|3:8|3:9|2:A|2:B|7:C|1:B|1:A|1:9|3:8|33:6|1:7|2:8|3:9|3:A|2:B|4:C|2:E|4:D|2:E|2:C|1:B|2:A|2:9|35:8|2:9|2:A|2:B|4:C|2:B|2:A|5:9|21:8|2:9|2:A|3:B|5:C
3:6|4:8|2:9|3:A|2:B|6:C|1:B|1:A|1:9|2:8|34:6|4:8|2:9|3:A|2:B|4:C|3:E|3:D|2:E|2:C|1:B|2:A|2:9|36:8|1:9|2:A|2:B|4:C|2:B|2:A|4:9|22:8|2:9|2:A|4:B|4:C
3:6|4:8|3:9|3:A|1:B|5:C|1:B|2:A|1:9|2:8|34:6|4:8|3:9|3:A|2:B|3:C|3:E|3:D|2:E|2:C|1:B|2:A|2:9|36:8|2:9|1:A|3:B|3:C|2:B|2:A|4:9|22:8|3:9|2:A|3:B|4:C
3:6|5:8|3:9|2:A|2:B|4:C|1:B|1:A|2:9|2:8|33:6|1:7|5:8|2:9|3:A|3:B|3:C|3:E|2:D|2:E|2:C|1:B|2:A|2:9|9:8|3:7|24:8|2:9|2:A|2:B|3:C|2:B|2:A|3:9|24:8|2:9|2:A|3:B|4:C
3:6|1:7|5:8|2:9|3:A|6:B|1:A|1:9|3:8|33:6|1:7|5:8|2:9|4:A|2:B|3:C|7:E|2:C|1:B|1:A|2:9|4:8|10:7|23:8|2:9|2:A|2:B|3:C|2:B|2:A|2:9|25:8|2:9|3:A|3:B|3:C
3:6|1:7|5:8|3:9|3:A|4:B|2:A|1:9|3:8|33:6|1:7|5:8|3:9|4:A|2:B|3:C|6:E|1:C|1:B|2:A|2:9|4:8|11:7|22:8|2:9|2:A|3:B|2:C|2:B|1:A|3:9|25:8|2:9|3:A|3:B|3:C
4:6|5:8|3:9|3:A|4:B|2:A|1:9|2:8|1:7|33:6|1:7|5:8|3:9|4:A|2:B|3:C|6:E|1:C|1:B|2:A|2:9|4:8|20:7|14:8|1:9|2:A|2:B|3:C|1:B|2:A|2:9|26:8|2:9|3:A|3:B|3:C
3:6|1:7|6:8|3:9|3:A|2:B|2:A|2:9|2:8|1:7|33:6|1:7|5:8|3:9|4:A|2:B|3:C|6:E|1:C|1:B|2:A|2:9|4:8|23:7|11:8|1:9|2:A|2:B|2:C|2:B|2:A|2:9|27:8|1:9|3:A|3:B|3:C
3:6|1:7|6:8|4:9|6:A|2:9|2:8|1:7|33:6|1:7|5:8|4:9|3:A|3:B|2:C|5:E|2:C|1:B|2:A|2:9|4:8|24:7|10:8|1:9|2:A|2:B|2:C|2:B|2:A|2:9|27:8|1:9|3:A|3:B|3:C
2:6|1:7|7:8|4:9|6:A|1:9|3:8|1:7|33:6|1:7|5:8|4:9|4:A|2:B|3:C|4:E|2:C|1:B|2:A|2:9|4:8|23:7|11:8|1:9|2:A|2:B|2:C|2:B|2:A|2:9|27:8|1:9|3:A|3:B|3:C
2:6|1:7|7:8|4:9|6:A|1:9|3:8|1:7|31:6|3:7|6:8|3:9|4:A|2:B|3:C|4:E|2:C|1:B|1:A|3:9|4:8|22:7|12:8|2:9|1:A|3:B|1:C|2:B|2:A|2:9|27:8|1:9|3:A|4:B|2:C
3:7|7:8|4:9|5:A|2:9|3:8|2:7|29:6|4:7|6:8|4:9|3:A|2:B|3:C|4:E|2:C|1:B|1:A|2:9|6:8|18:7|1:8|1:7|13:8|2:9|1:A|3:B|1:C|2:B|2:A|1:9|28:8|2:9|3:A|3:B|2:C
2:7|8:8|5:9|4:A|2:9|4:8|2:7|27:6|5:7|6:8|4:9|3:A|2:B|3:C|4:E|2:C|1:B|1:A|2:9|6:8|15:7|1:8|4:7|13:8|2:9|1:A|6:B|2:A|1:9|27:8|3:9|3:A|3:B|2:C
2:7|9:8|4:9|3:A|3:9|4:8|5:7|1:6|11:7|10:6|6:7|7:8|4:9|4:A|1:B|3:C|4:E|1:C|2:B|1:A|2:9|8:8|10:7|21:8|2:9|1:A|6:B|2:A|1:9|27:8|3:9|3:A|3:B|2:C
1:7|10:8|4:9|3:A|3:9|4:8|24:7|1:6|8:7|7:8|4:9|4:A|2:B|2:C|3:E|2:C|1:B|2:A|2:9|8:8|9:7|22:8|2:9|1:A|6:B|1:A|2:9|27:8|3:9|3:A|3:B|2:C
11:8|4:9|1:A|5:9|5:8|32:7|7:8|5:9|3:A|2:B|2:C|3:E|2:C|1:B|2:A|2:9|17:8|1:7|21:8|2:9|1:A|6:B|1:A|2:9|27:8|3:9|3:A|4:B|1:C
11:8|10:9|5:8|31:7|8:8|5:9|3:A|2:B|3:C|2:E|2:C|1:B|1:A|3:9|39:8|2:9|2:A|5:B|1:A|2:9|27:8|3:9|4:A|3:B|1:C
11:8|10:9|6:8|29:7|10:8|4:9|3:A|2:B|3:C|2:E|2:C|1:B|1:A|3:9|39:8|2:9|2:A|4:B|2:A|2:9|27:8|3:9|4:A|4:B
11:8|10:9|6:8|4:7|3:8|4:7|2:8|1:7|2:8|4:7|18:8|6:9|3:A|1:B|7:C|1:B|1:A|3:9|39:8|2:9|2:A|4:B|2:A|2:9|27:8|3:9|4:A|4:B
11:8|10:9|44:8|6:9|3:A|1:B|7:C|1:B|1:A|2:9|40:8|2:9|2:A|4:B|2:A|2:9|27:8|3:9|4:A|4:B
12:8|8:9|45:8|6:9|3:A|1:B|7:C|1:B|1:A|2:9|40:8|2:9|2:A|4:B|2:A|2:9|26:8|4:9|4:A|4:B
11:8|9:9|46:8|5:9|3:A|2:B|5:C|2:B|1:A|3:9|39:8|2:9|2:A|4:B|2:A|2:9|26:8|4:9|4:A|4:B
11:8|9:9|46:8|5:9|3:A|2:B|5:C|1:B|2:A|2:9|40:8|2:9|3:A|2:B|3:A|2:9|25:8|5:9|4:A|4:B
11:8|9:9|46:8|6:9|2:A|2:B|5:C|1:B|2:A|2:9|39:8|3:9|3:A|2:B|3:A|2:9|25:8|5:9|4:A|4:B
10:8|10:9|46:8|6:9|2:A|2:B|5:C|1:B|1:A|4:9|38:8|3:9|2:A|3:B|3:A|3:9|2:8|2:9|13:8|11:9|6:A|3:B
11:8|9:9|46:8|6:9|2:A|2:B|5:C|1:B|1:A|4:9|38:8|3:9|8:A|7:9|5:8|19:9|6:A|3:B
11:8|9:9|45:8|7:9|2:A|3:B|4:C|1:B|1:A|4:9|37:8|4:9|8:A|31:9|6:A|3:B
11:8|9:9|44:8|8:9|3:A|2:B|3:C|2:B|1:A|4:9|36:8|5:9|8:A|31:9|6:A|3:B
10:8|10:9|44:8|8:9|3:A|2:B|3:C|2:B|1:A|5:9|34:8|6:9|8:A|31:9|6:A|3:B
6:8|2:9|2:8|11:9|43:8|8:9|3:A|4:B|1:C|2:B|1:A|5:9|26:8|14:9|8:A|30:9|7:A|3:B
3:8|18:9|38:8|13:9|3:A|7:B|1:A|6:9|3:8|1:9|8:8|5:9|4:8|18:9|8:A|30:9|8:A|2:B
27:9|21:8|6:9|3:8|15:9|3:A|7:B|1:A|44:9|9:A|29:9|9:A|2:B
72:9|3:A|7:B|1:A|44:9|9:A|28:9|10:A|2:B
72:9|3:A|6:B|2:A|43:9|10:A|22:9|16:A|2:B
71:9|4:A|6:B|3:A|42:9|11:A|19:9|18:A|2:B
71:9|4:A|6:B|3:A|41:9|15:A|1:9|6:A|5:9|22:A|2:B
70:9|5:A|6:B|3:A|41:9|48:A|3:B
12:9|7:A|47:9|9:A|6:B|4:A|37:9|50:A|4:B
11:9|9:A|45:9|10:A|6:B|5:A|31:9|2:A|1:9|51:A|5:B
21:A|37:9|17:A|6:B|7:A|1:9|82:A|5:B
32:A|7:9|35:A|7:B|88:A|7:B
74:A|7:B|50:A|1:B|36:A|8:B
74:A|7:B|49:A|3:B|33:A|10:B
73:A|8:B|48:A|5:B|26:A|3:B|2:A|11:B
73:A|9:B|46:A|6:B|24:A|18:B
72:A|10:B|44:A|10:B|6:A|34:B
72:A|10:B|43:A|51:B
71:A|12:B|40:A|53:B
6:B|4:A|6:B|54:A|15:B|2:A|1:B|12:A|76:B
37:B|3:A|133:B|3:C
171:B|5:C
171:B|5:C
168:B|8:C
159:B|17:C
152:B|1:C|4:B|19:C
130:B|46:C
126:B|2:C|2:B|46:C
74:B|6:C|14:B|1:C|17:B|64:C
70:B|13:C|1:B|4:C|13:B|2:C|1:B|72:C
56:C|6:B|114:C
176:C
176:C
176:C
176:C
176:C
168:C|8:E
164:C|12:E
150:C|26:E
148:C|28:E
123:C|1:E|2:C|50:E
115:C|5:E|1:C|55:E
16:C|1:E|95:C|64:E
36:E|24:C|1:E|11:C|104:E
176:E
176:E
176:E
176:E
176:E
176:E
166:E|10:D
153:E|7:D|3:E|13:D
]] }
  },
  wallpaper_luminescence = {
    w = 176, h = 220,
    pal = {
    rgbm(0.0549, 0.8118, 0.9843, 1.00), -- 1
    rgbm(0.0000, 0.8627, 0.9961, 1.00), -- 2
    rgbm(0.0000, 0.7804, 0.9765, 1.00), -- 3
    rgbm(0.0902, 0.6118, 0.8431, 1.00), -- 4
    rgbm(0.0039, 0.6157, 0.8745, 1.00), -- 5
    rgbm(0.0000, 0.6784, 0.9098, 1.00), -- 6
    rgbm(0.0000, 0.5608, 0.8392, 1.00), -- 7
    rgbm(0.0706, 0.2824, 0.5294, 1.00), -- 8
    rgbm(0.0000, 0.2980, 0.6275, 1.00), -- 9
    rgbm(0.0157, 0.1098, 0.4706, 1.00), -- A
    rgbm(0.0000, 0.1059, 0.5216, 1.00), -- B
    rgbm(0.0196, 0.0392, 0.2784, 1.00), -- C
    rgbm(0.0039, 0.0431, 0.4118, 1.00), -- D
    rgbm(0.0000, 0.0667, 0.4745, 1.00), -- E
    rgbm(0.0000, 0.0353, 0.3804, 1.00), -- F
    },
    rle = { [[
14:E|2:D|13:E|129:D|2:F|8:D|2:F|4:D|2:F
9:E|7:D|9:E|133:D|2:F|3:D|13:F
8:E|5:D|1:E|158:D|1:F|1:D|1:F|1:D
12:D|2:E|162:D
176:D
31:D|1:E|144:D
28:D|4:E|8:D|9:E|6:D|1:E|34:D|2:E|76:D|1:F|6:D|1:F
14:D|10:E|3:D|5:E|8:D|11:E|2:D|17:E|2:D|4:E|98:D|2:F
3:D|14:E|4:D|35:E|1:D|6:E|1:D|8:E|8:D|2:E|46:D|2:E|46:D
77:E|99:D
76:E|97:D|1:F|2:D
78:E|88:D|2:F|4:D|3:F|1:D
16:E|2:D|65:E|83:D|2:F|4:D|4:F
16:E|3:D|68:E|1:D|8:E|70:D|2:F|3:D|5:F
116:E|54:D|6:F
16:E|1:B|103:E|4:D|4:E|3:D|11:E|26:D|8:F
16:E|1:A|6:E|1:A|1:D|2:A|2:E|1:B|1:E|1:B|6:E|1:B|107:E|22:D|6:F|2:D
10:E|5:B|1:E|1:A|1:E|4:B|1:D|3:C|1:8|1:D|1:A|3:B|2:E|3:B|1:A|108:E|22:D|7:F|1:D
2:E|14:B|1:A|5:B|1:D|4:C|1:8|1:C|1:B|1:A|5:B|1:E|1:B|1:E|1:A|7:B|1:E|5:B|93:E|20:D|10:F
22:B|1:A|5:C|3:8|1:A|24:B|56:E|2:D|32:E|18:D|12:F
20:B|1:A|2:B|1:A|5:C|1:8|1:1|1:4|1:8|1:A|1:E|3:B|1:A|19:B|54:E|3:D|31:E|22:D|8:F
20:B|1:A|3:B|1:E|5:C|1:8|1:4|1:1|1:4|5:B|1:A|19:B|53:E|4:D|24:E|1:D|5:E|24:D|6:F
26:B|5:C|1:8|2:1|1:4|1:A|26:B|13:E|1:B|14:E|11:B|9:E|10:D|18:E|6:D|2:E|25:D|1:F|4:D
25:B|1:E|1:B|5:C|1:8|2:1|1:8|1:A|26:B|10:E|6:B|9:E|13:B|8:E|3:D|1:E|9:D|15:E|2:D|3:E|2:D|2:E|30:D
26:B|2:A|5:C|1:8|1:1|1:4|1:8|1:A|4:B|2:A|18:B|13:E|5:B|10:E|13:B|3:E|5:D|1:E|6:D|11:E|1:D|5:E|1:D|3:E|3:D|2:E|32:D
29:B|5:C|1:8|1:1|1:4|1:8|23:B|13:E|5:B|11:E|12:B|5:E|2:D|30:E|2:D|2:E|33:D
30:B|1:A|4:C|1:8|1:1|2:C|3:B|1:E|1:A|15:B|14:E|6:B|12:E|14:B|34:E|3:D|2:E|32:D
31:B|5:C|1:8|2:C|1:8|1:B|1:E|17:B|13:E|4:B|14:E|21:B|1:E|18:B|10:E|1:D|3:E|32:D
32:B|1:A|7:C|1:8|1:A|22:B|2:E|10:B|1:E|2:A|10:E|39:B|16:E|32:D
33:B|1:8|5:C|1:8|1:C|1:8|1:A|41:B|3:E|41:B|11:E|2:D|3:E|32:D
33:B|1:4|9:C|1:A|82:B|15:E|35:D
33:B|3:8|7:C|2:A|80:B|16:E|35:D
32:B|1:A|1:B|1:4|1:C|1:8|8:C|1:A|3:B|1:A|78:B|16:E|23:D|1:F|5:D|3:F
32:B|1:A|1:B|1:4|3:8|8:C|1:A|81:B|17:E|28:D|3:F
32:B|1:A|2:B|1:4|3:8|7:C|2:8|1:B|1:A|78:B|22:E|24:D|2:F
35:B|1:4|3:8|1:4|1:8|6:C|1:8|1:A|1:B|1:A|77:B|26:E|22:D
35:B|1:A|1:4|3:8|1:4|1:8|7:C|1:8|78:B|27:E|1:D|3:E|6:D|3:E|8:D
36:B|1:4|3:8|1:4|1:1|1:8|6:C|2:8|3:B|1:A|74:B|1:A|6:E|1:B|23:E|1:D|8:E|7:D
37:B|1:4|3:8|1:4|1:1|1:4|6:C|2:8|2:A|76:B|1:A|5:E|1:B|36:E|3:D
33:B|1:A|3:B|5:8|1:4|1:1|1:4|7:C|1:8|78:B|1:A|4:E|1:A|39:E
32:B|1:A|5:B|1:4|3:8|1:4|2:1|8:C|1:8|1:A|84:B|37:E
33:B|1:E|4:B|4:8|3:4|1:A|1:F|5:C|1:8|2:C|1:A|82:B|38:E
39:B|4:8|2:4|1:8|1:E|6:C|1:8|1:C|1:8|1:A|81:B|38:E
39:B|1:A|3:8|1:4|1:1|1:8|1:A|7:C|2:8|1:C|1:B|1:A|73:B|1:A|4:B|39:E
32:B|1:A|7:B|1:A|1:4|2:8|2:1|1:8|8:C|1:8|1:C|1:8|2:A|2:B|1:A|69:B|3:E|1:B|5:E|1:A|34:E
32:B|1:A|8:B|1:A|3:4|2:1|9:C|1:8|2:C|1:8|1:A|67:B|2:A|1:B|9:E|2:A|34:E
32:B|1:A|9:B|1:8|2:4|2:1|12:C|1:8|1:A|67:B|3:A|8:E|3:A|33:E|1:D
43:B|1:8|3:1|11:C|1:8|2:C|67:B|4:A|7:E|3:A|32:E|2:D
37:B|1:A|1:B|1:A|4:B|1:8|2:1|6:C|1:A|7:C|2:8|17:B|2:A|6:B|1:A|5:B|1:A|2:B|1:A|10:B|1:A|5:B|3:E|5:B|1:E|4:B|7:A|2:E|1:B|39:E
44:B|1:A|1:8|1:1|6:C|1:F|1:A|8:C|2:B|1:A|10:B|3:A|6:B|3:A|3:B|2:A|2:B|3:A|6:B|1:A|1:B|3:A|1:B|1:A|3:E|2:B|2:E|1:A|2:E|2:B|1:E|1:A|2:E|1:B|4:A|44:E
40:B|1:E|3:B|1:A|1:8|1:4|3:C|1:8|1:1|1:C|1:D|2:A|8:C|1:8|1:B|1:A|1:B|1:A|1:B|1:E|1:B|1:A|2:B|1:A|14:B|5:A|1:B|1:A|1:B|3:A|1:E|3:B|4:A|1:B|1:E|6:B|1:A|2:B|1:E|2:A|1:E|1:B|2:E|1:B|2:A|6:E|1:B|39:E
44:B|1:A|1:B|1:9|3:C|1:8|2:1|1:8|1:A|2:B|8:C|1:8|1:A|4:B|1:A|1:E|5:B|2:A|8:B|1:A|5:B|1:E|1:A|1:8|3:B|3:A|1:B|3:8|1:4|1:8|2:B|1:D|2:B|2:A|2:B|2:A|3:B|1:A|1:E|2:B|49:E
47:B|3:C|1:8|3:1|1:8|2:B|1:A|9:C|1:B|1:E|1:B|1:A|6:B|2:A|1:B|1:E|7:B|2:A|1:B|1:E|1:D|1:E|6:8|4:4|2:8|2:C|1:8|1:A|2:B|1:A|3:B|2:A|1:D|2:A|1:E|3:B|2:E|1:B|4:E|1:A|43:E
42:B|2:A|3:B|3:C|1:8|4:1|1:4|1:A|2:B|8:C|1:8|3:A|2:B|3:A|1:B|2:E|4:A|3:B|2:E|1:A|6:8|1:C|2:8|9:C|3:8|2:A|1:B|2:E|4:B|2:A|6:B|1:A|2:E|2:A|43:E|1:D
47:B|4:C|1:4|4:1|1:4|3:B|1:F|5:C|3:8|6:A|6:B|5:8|2:4|3:8|7:C|3:8|6:4|3:8|1:C|1:A|6:B|1:E|2:B|1:E|1:A|1:E|3:A|1:B|4:A|3:E|1:A|38:E|2:D
40:B|1:A|6:B|4:C|2:4|5:1|1:8|1:B|1:A|5:C|4:8|3:A|1:B|4:8|1:4|7:8|1:C|6:8|4:4|3:8|11:C|1:F|2:A|2:E|3:A|2:8|1:A|1:E|1:B|7:A|2:E|3:A|37:E|3:D
41:B|2:A|4:B|4:C|1:8|2:4|5:1|1:8|2:A|1:F|5:C|1:8|1:C|7:8|1:C|6:8|4:4|4:8|16:C|1:F|3:A|1:D|1:A|1:B|1:E|3:8|3:C|3:E|3:A|44:E|4:D
47:B|5:C|1:8|3:4|4:1|1:4|2:B|1:D|5:C|1:8|1:C|12:8|17:C|1:8|1:C|2:A|2:B|1:E|3:B|1:E|1:A|1:B|1:8|1:4|1:1|1:4|1:8|2:4|1:C|2:8|1:A|1:E|1:B|1:E|1:B|1:A|44:E|3:D
47:B|6:C|1:8|3:4|5:1|1:8|2:A|2:C|6:8|18:C|3:A|2:E|4:C|1:8|1:D|2:A|1:B|3:A|1:E|2:A|1:4|5:1|3:4|1:8|3:C|1:A|2:B|41:E|8:D
47:B|7:C|1:8|4:4|4:1|1:4|1:8|17:C|1:F|4:A|1:E|1:A|1:D|4:A|1:B|1:A|1:D|4:C|1:8|1:A|1:B|2:E|1:D|1:A|1:8|1:4|5:1|2:4|1:8|7:C|1:A|1:E|1:B|35:E|13:D
47:B|7:C|1:D|1:A|5:4|4:1|1:4|1:8|9:C|1:D|1:A|1:D|4:B|1:E|5:B|1:E|1:A|1:B|1:A|2:B|2:A|6:C|2:E|1:8|3:4|4:1|1:4|2:8|7:C|1:F|3:A|33:E|16:D
42:B|2:A|3:B|7:C|3:A|1:8|5:4|4:1|1:4|5:C|1:8|3:C|1:D|1:B|1:E|1:B|10:A|2:B|4:A|1:D|4:C|2:8|2:4|1:8|1:4|2:1|1:4|2:8|9:C|1:F|1:A|2:D|1:E|1:B|32:E|16:D
43:B|1:A|3:B|7:C|1:A|2:B|1:E|1:8|6:4|4:1|1:8|7:C|1:8|2:A|1:B|2:A|5:B|6:A|2:B|1:E|1:A|5:C|3:8|3:4|1:8|10:C|1:F|1:A|1:B|1:A|2:D|1:A|26:E|23:D
40:B|1:A|1:B|2:A|1:B|1:A|1:B|7:C|1:A|1:B|1:A|1:B|1:E|1:A|1:8|6:4|3:1|1:8|8:C|1:F|3:E|2:B|1:E|3:A|3:B|4:E|1:A|1:D|1:8|4:C|1:8|2:4|1:8|8:C|6:A|3:E|1:B|1:A|1:D|1:A|25:E|23:D
40:B|1:E|1:B|1:E|1:B|3:A|7:C|1:A|2:B|1:E|4:A|1:8|7:4|1:1|1:8|8:C|1:D|1:A|2:B|1:E|5:A|3:E|2:D|1:A|4:8|13:C|2:A|1:B|1:E|3:A|2:D|25:E|4:D|1:E|8:D|1:E|7:D|1:E|7:D
40:B|1:E|1:B|1:E|1:B|3:A|7:C|1:D|1:E|4:A|1:B|1:E|1:B|1:8|8:4|1:8|4:C|1:8|1:4|2:8|1:A|1:D|3:E|2:B|1:A|1:E|2:A|5:8|2:4|1:8|11:C|1:F|1:A|3:E|6:A|6:E|1:A|8:E|3:D|7:E|5:D|8:E|16:D
40:B|1:A|3:B|1:A|1:B|1:A|7:C|1:A|2:B|2:E|1:A|1:B|2:E|2:A|1:8|7:4|1:8|4:C|1:8|6:4|5:8|6:4|2:8|10:C|1:D|2:A|1:E|1:B|3:E|1:A|10:E|1:A|4:E|1:D|5:E|4:D|6:E|2:D|10:E|16:D
40:B|1:E|1:B|1:E|1:B|1:A|1:B|1:A|7:C|1:D|1:E|1:B|4:E|2:A|1:E|3:A|1:8|6:4|1:8|4:C|1:8|14:4|1:8|13:C|1:D|1:E|1:B|19:E|5:D|1:E|24:D|8:F|8:D
36:B|5:E|1:B|1:E|1:B|2:A|1:E|7:C|1:D|2:E|1:B|1:A|2:E|1:A|1:E|1:B|3:E|2:A|1:8|5:4|1:8|4:C|1:8|10:4|2:8|15:C|2:D|3:F|3:D|4:F|7:D|1:F|2:D|23:F|15:C|4:F|2:D|2:F
21:B|3:E|8:B|9:E|1:B|1:E|1:B|3:E|7:C|1:D|3:E|1:B|1:A|1:E|2:A|2:E|1:B|3:E|2:A|1:8|4:4|1:8|4:C|1:8|7:4|1:8|9:C|1:8|1:A|18:C|1:F|56:C
20:B|4:E|8:B|15:E|7:C|1:D|5:E|2:A|4:E|2:A|2:E|2:D|1:F|1:A|1:8|3:4|5:C|3:4|1:8|9:C|3:8|1:F|76:C
20:B|5:E|6:B|16:E|7:C|1:D|10:E|1:D|2:F|1:D|2:F|5:C|3:8|5:C|1:8|8:C|3:8|1:A|79:C
8:B|5:E|7:B|3:E|6:B|12:E|3:B|3:E|1:F|6:C|1:D|7:E|1:D|3:F|13:C|1:8|12:C|2:F|82:C
8:E|8:B|16:E|1:B|6:E|1:B|1:E|1:B|5:E|7:C|1:F|4:E|1:D|1:F|1:D|1:F|14:C|1:8|98:C
8:E|8:A|25:E|1:B|4:E|1:A|8:C|1:D|1:E|1:D|2:F|116:C
2:E|6:B|11:E|1:B|14:E|2:B|3:E|2:D|6:E|9:C|1:F|119:C
18:E|4:B|15:E|1:D|3:F|3:D|3:F|57:C|1:F|71:C
13:F|5:D|5:E|7:D|2:E|2:D|2:F|17:C|1:8|122:C
17:C|3:F|1:D|6:F|1:C|6:F|142:C
19:C|3:F|154:C
107:C|1:F|68:C
104:C|4:F|9:C|2:F|5:C|2:F|2:C|24:F|3:C|19:F|2:C
7:F|12:C|7:F|7:C|1:F|1:C|5:F|3:D|2:F|1:A|2:F|15:C|29:F|12:D|2:F|2:D|1:F|1:D|1:F|5:C|1:F|1:E|1:D|1:E|1:D|2:F|53:D
21:D|1:E|6:D|1:E|1:A|8:E|1:D|1:A|2:E|1:F|2:C|1:8|14:C|1:F|2:E|1:D|45:E|1:B|1:E|5:C|1:8|1:D|2:E|1:A|2:D|17:E|2:A|34:E
7:B|1:A|3:E|8:B|2:A|1:B|1:A|8:B|1:A|1:E|7:B|2:A|15:C|1:F|1:D|1:A|3:B|2:A|1:B|2:E|37:B|1:A|2:B|1:A|2:B|1:F|5:C|1:B|1:E|1:A|1:B|2:A|1:B|1:A|2:B|1:A|8:B|8:A|8:B|24:A
19:B|3:A|1:B|2:A|9:B|1:A|1:B|2:A|2:8|15:C|2:A|4:B|2:A|42:B|1:A|5:B|1:A|5:C|1:8|1:A|4:B|2:A|2:B|1:A|16:B|8:A|8:B|11:A|5:B
30:B|2:A|2:B|2:A|16:C|1:A|5:B|4:A|49:B|2:A|5:C|1:8|57:B
29:B|2:A|2:8|1:A|1:F|17:C|1:A|60:B|6:C|57:B
27:B|1:A|3:8|1:C|1:8|13:C|8:A|60:B|5:C|1:8|4:B|1:A|51:B
25:B|5:8|13:C|1:F|1:A|2:8|67:B|1:F|4:C|1:8|1:A|55:B
22:B|3:A|2:C|1:8|2:4|10:C|1:A|73:B|1:A|5:C|1:A|55:B
20:B|2:9|2:B|13:C|1:F|1:A|9:B|1:9|66:B|1:F|5:C|1:A|3:B|2:9|49:B
22:B|1:A|1:D|11:C|1:D|4:B|1:9|74:B|1:A|5:C|2:A|4:B|1:A|16:B|8:A|24:B
21:B|1:A|11:C|1:F|1:A|3:B|4:A|6:B|1:A|15:B|8:A|8:B|16:A|8:B|8:A|1:B|3:A|5:C|3:A|3:B|1:A|4:B|31:A|5:B|6:A|2:B
21:9|1:8|2:A|10:C|2:A|1:B|9:9|2:8|14:9|2:8|10:9|6:8|2:9|6:8|1:9|7:8|3:B|3:8|2:B|8:8|1:A|2:8|1:A|4:C|1:A|2:8|1:A|3:8|12:B|21:8|7:A|1:8|1:B|2:8|5:B
23:9|1:B|2:8|1:A|2:C|1:8|6:C|2:A|2:8|4:9|2:8|4:9|5:8|6:9|19:8|22:B|2:A|7:B|1:8|1:A|2:B|1:F|3:C|1:A|2:B|1:8|2:B|1:9|18:B|3:A|1:B|4:A|8:B|2:A|6:B|1:A|7:B
16:9|3:8|5:9|2:B|4:8|8:C|2:A|5:8|2:9|1:B|3:9|5:B|1:9|2:B|3:9|52:B|1:A|3:C|1:F|57:B
8:9|1:8|4:9|3:B|2:9|2:8|4:9|1:B|1:9|1:8|1:B|2:8|1:F|1:C|2:A|6:C|3:A|2:B|2:9|1:8|1:B|2:8|4:B|1:9|5:8|8:B|3:8|35:B|5:9|2:8|1:A|3:C|1:A|1:8|56:9
30:9|2:B|7:A|1:8|6:A|3:8|65:9|3:8|59:9
42:9|12:8|59:9|4:8|59:9
43:9|11:8|59:9|4:8|59:9
48:9|6:8|58:9|5:8|59:9
40:9|7:8|4:9|2:8|61:9|2:8|60:9
51:9|3:8|122:9
51:9|2:8|23:9|3:7|25:9|1:7|12:9|1:7|58:9
16:9|33:7|7:9|10:7|14:9|1:7|1:9|16:7|5:9|4:7|69:9
5:9|3:7|1:9|28:7|2:9|6:7|6:9|2:8|53:9|1:7|4:9|1:8|64:9
11:9|13:7|27:9|3:8|52:9|1:7|4:9|1:8|64:9
47:7|1:9|1:7|6:9|1:7|26:9|1:7|6:9|6:7|4:9|3:7|4:9|1:7|9:9|2:7|58:9
49:7|6:9|1:7|20:9|2:7|5:9|22:7|8:9|7:7|1:9|3:7|2:9|23:7|6:9|5:7|2:9|14:7
49:7|6:9|25:7|2:9|23:7|5:9|66:7
49:7|6:9|15:7|1:5|5:6|2:4|5:7|2:4|1:5|19:7|5:9|66:7
49:7|6:9|25:7|3:9|22:7|4:9|67:7
49:7|6:9|24:7|1:4|2:7|3:9|1:7|3:9|16:7|4:9|67:7
49:7|3:9|1:7|2:9|13:7|4:5|1:4|2:6|5:5|3:7|9:4|1:5|12:7|2:9|69:7
50:7|5:9|10:7|1:5|3:6|6:1|2:4|4:7|1:5|2:6|4:1|1:6|2:1|3:6|2:4|9:7|2:9|69:7
50:7|1:9|1:7|3:9|10:7|9:5|20:7|3:5|7:7|3:9|69:7
51:7|1:9|1:7|2:9|21:7|4:5|5:7|1:5|12:7|2:5|76:7
51:7|1:9|1:7|1:4|1:7|1:4|2:5|12:6|2:5|7:6|1:5|3:7|1:5|4:6|2:5|21:7|4:5|61:7
53:7|4:1|5:6|1:5|3:6|10:5|5:7|11:5|1:7|4:5|7:7|8:5|3:6|4:5|57:7
48:7|1:5|4:7|5:1|3:6|4:5|2:6|6:5|2:7|1:5|2:7|1:5|6:7|4:5|1:7|2:5|18:7|7:5|59:7
48:7|1:5|4:7|2:4|1:5|5:6|11:5|1:7|2:5|15:7|1:5|21:7|2:5|62:7
59:7|1:5|4:7|3:5|2:7|3:5|104:7
50:7|1:9|4:7|15:5|106:7
47:7|1:5|1:1|1:4|3:7|2:4|3:6|5:5|1:6|8:5|3:7|1:5|3:7|1:5|9:7|9:5|6:7|2:5|1:7|9:5|60:7
11:7|9:5|2:7|8:5|2:7|9:5|2:7|3:5|1:6|3:1|3:7|2:1|2:6|15:5|13:7|3:5|2:7|1:5|5:7|2:5|1:7|1:5|3:7|3:5|1:7|9:5|60:7
41:5|1:7|4:5|1:6|3:1|3:7|2:1|17:6|4:5|5:7|17:5|6:7|12:5|60:7
16:7|2:5|5:7|7:5|2:7|4:5|3:7|1:5|4:7|3:5|1:6|1:4|1:5|3:7|2:4|12:6|5:1|1:3|2:6|1:5|4:7|11:5|4:6|4:5|5:7|7:5|3:6|2:5|60:7
47:7|2:5|4:7|2:4|2:5|6:6|10:1|1:6|1:5|5:7|15:5|2:6|3:5|4:7|7:5|4:6|3:5|1:7|1:5|56:7
45:7|1:5|1:7|2:4|4:7|1:5|1:4|1:5|7:6|8:1|3:6|1:5|3:7|6:5|2:7|15:5|3:7|8:5|2:6|3:5|2:7|1:5|56:7
40:7|1:5|4:7|1:5|1:6|2:1|1:4|3:7|19:6|2:5|2:7|41:5|2:7|2:5|1:7|2:5|2:7|1:5|1:7|4:5|4:7|3:5|37:7
5:7|4:5|3:7|26:5|1:7|6:5|1:6|3:1|1:4|3:7|11:6|46:5|6:6|5:5|1:7|2:5|5:7|3:5|4:7|1:5|39:7
44:5|1:6|1:3|3:1|1:4|2:7|1:5|2:1|9:6|3:5|2:6|29:5|3:7|9:5|2:6|1:3|1:1|1:3|2:6|1:5|1:6|2:5|1:7|2:5|52:7
45:5|1:6|3:1|1:5|3:7|2:1|5:6|7:1|1:3|1:6|2:5|3:7|37:5|1:7|1:6|1:3|1:1|1:3|4:6|8:5|48:7
17:5|3:7|3:5|1:7|21:5|2:6|2:1|4:7|1:1|1:4|1:6|11:1|1:6|1:5|5:7|6:5|2:7|13:5|1:6|15:5|1:7|2:5|5:6|15:5|2:7|2:5|38:7
4:7|4:5|1:7|9:5|6:7|21:5|4:6|4:7|12:1|1:6|2:5|6:7|21:5|1:6|16:5|3:7|26:5|1:7|2:5|7:7|1:5|14:7|2:5|8:7
2:7|39:5|4:6|2:1|2:6|1:5|3:7|1:6|1:4|2:1|1:3|6:1|1:6|1:5|2:7|48:5|1:7|25:5|34:7
40:5|3:6|6:1|1:6|2:7|1:5|1:1|1:6|2:3|7:6|52:5|2:7|25:5|33:7
38:5|5:6|6:1|1:6|2:7|1:5|13:6|32:5|11:6|8:5|1:7|24:5|2:7|4:5|28:7
38:5|4:6|1:3|6:1|1:6|2:7|1:5|6:6|1:3|2:6|1:3|1:1|1:3|2:6|18:5|25:6|45:5|13:7|1:5|7:7
39:5|8:6|2:1|1:6|2:7|1:5|3:6|8:1|1:3|1:6|101:5|1:7|2:5|1:7|3:5|2:7
42:5|5:6|2:1|1:6|3:7|1:3|9:1|2:6|6:5|1:6|6:5|2:6|87:5|9:7
38:5|2:6|1:5|6:6|2:1|1:6|3:7|1:6|1:3|7:1|2:6|5:5|3:6|98:5|2:7|1:5|3:7
17:5|11:6|5:5|1:6|3:5|8:6|4:3|1:6|1:5|1:7|1:5|2:6|6:3|3:6|6:5|2:6|102:5|2:7
11:5|4:6|1:5|16:6|4:5|2:6|1:3|2:6|1:3|1:6|3:3|2:1|1:3|2:6|2:5|10:6|6:5|11:6|96:5
8:5|24:6|1:5|4:6|3:3|1:6|1:3|1:6|2:3|4:1|1:6|3:5|6:6|2:5|2:6|2:5|3:6|1:5|3:6|4:5|2:6|98:5
6:5|26:6|1:5|4:6|2:3|3:6|1:3|1:6|1:3|4:1|1:3|3:5|4:6|1:5|13:6|13:5|1:6|15:5|1:6|23:5|1:6|51:5
4:5|28:6|1:5|4:6|1:3|4:6|1:3|1:6|1:3|4:1|1:3|1:5|1:6|2:5|18:6|10:5|6:6|1:5|5:6|4:5|5:6|2:5|1:6|8:5|2:6|3:5|1:6|3:5|4:6|49:5
29:6|2:5|1:6|1:5|4:6|2:3|3:6|2:3|5:1|1:6|1:5|2:6|1:5|53:6|7:5|6:6|3:5|6:6|47:5
29:6|2:5|1:6|1:5|4:6|2:3|2:6|3:3|5:1|59:6|5:5|8:6|2:5|8:6|45:5
37:6|2:3|2:6|3:3|4:1|1:3|60:6|3:5|21:6|2:5|1:6|40:5
38:6|1:3|4:6|1:3|4:1|1:3|60:6|2:5|33:6|11:5|4:6|12:5|5:6
38:6|1:3|2:6|2:3|5:1|128:6
38:6|4:3|6:1|128:6
38:6|2:3|8:1|128:6
38:6|2:3|8:1|128:6
38:6|2:3|7:1|1:3|128:6
37:6|3:3|7:1|129:6
37:6|3:3|7:1|129:6
37:6|2:3|1:1|2:3|3:1|1:3|130:6
36:6|9:3|59:6|2:3|70:6
36:6|6:3|9:6|1:3|52:6|1:3|71:6
36:6|9:3|69:6|2:3|60:6
35:6|10:3|131:6
29:6|1:3|5:6|7:3|134:6
3:3|7:6|3:3|19:6|2:3|1:6|11:3|47:6|3:3|80:6
4:3|4:6|9:3|4:6|1:3|2:6|1:3|5:6|4:3|1:6|11:3|4:6|3:3|15:6|1:3|11:6|5:3|6:6|7:3|78:6
5:3|3:6|10:3|3:6|2:3|1:6|3:3|2:6|18:3|1:6|8:3|4:6|3:3|1:6|8:3|2:6|1:3|5:6|24:3|6:6|5:3|8:6|2:3|5:6|1:3|12:6|2:3|31:6
127:3|1:6|31:3|1:6|2:3|6:6|2:3|6:6
165:3|3:6|3:3|5:6
174:3|2:6
176:3
176:3
176:3
176:3
176:3
176:3
176:3
176:3
176:3
176:3
176:3
176:3
176:3
176:3
176:3
176:3
176:3
176:3
165:3|1:2|10:3
166:3|2:2|8:3
94:3|3:2|15:3|3:2|51:3|2:2|8:3
84:3|6:2|4:3|3:2|9:3|4:2|3:3|2:2|3:3|3:2|5:3|2:2|39:3|1:2|6:3|2:2
85:3|6:2|2:3|5:2|6:3|18:2|4:3|3:2|4:3|1:2|16:3|1:2|16:3|1:2|5:3|3:2
79:3|1:2|6:3|5:2|2:3|6:2|1:3|2:2|2:3|18:2|4:3|4:2|3:3|4:2|3:3|3:2|6:3|3:2|1:3|2:2|6:3|2:2|10:3|3:2
58:3|2:2|18:3|2:2|4:3|60:2|5:3|6:2|6:3|2:2|9:3|4:2
57:3|4:2|14:3|5:2|3:3|61:2|1:3|1:2|2:3|8:2|5:3|2:2|10:3|2:2|1:3
8:3|2:2|12:3|5:2|7:3|6:2|4:3|3:2|5:3|4:2|1:3|14:2|3:3|73:2|1:3|9:2|4:3|2:2|9:3|3:2|1:3
3:3|162:2|2:3|1:2|3:3|5:2
165:2|2:3|3:2|1:3|5:2
176:2
176:2
176:2
176:2
176:2
176:2
176:2
176:2
176:2
176:2
176:2
176:2
176:2
176:2
176:2
176:2
176:2
176:2
176:2
176:2
]] }
  },
  header_banner = {
    w = 156, h = 42,
    pal = {
    rgbm(0.0745, 0.6157, 0.9922, 1.00), -- 1
    rgbm(0.0235, 0.5725, 0.9882, 1.00), -- 2
    rgbm(0.0196, 0.5529, 0.9725, 1.00), -- 3
    rgbm(0.0196, 0.5216, 0.9490, 1.00), -- 4
    rgbm(0.0118, 0.5059, 0.9373, 1.00), -- 5
    rgbm(0.0157, 0.4824, 0.9137, 1.00), -- 6
    rgbm(0.0353, 0.4471, 0.9020, 1.00), -- 7
    rgbm(0.0078, 0.4510, 0.8902, 1.00), -- 8
    rgbm(0.0118, 0.4196, 0.8667, 1.00), -- 9
    rgbm(0.0196, 0.3882, 0.8353, 1.00), -- A
    rgbm(0.0078, 0.3608, 0.8157, 1.00), -- B
    rgbm(0.0000, 0.3412, 0.8039, 1.00), -- C
    rgbm(0.0039, 0.3333, 0.7961, 1.00), -- D
    rgbm(0.0000, 0.3333, 0.7961, 1.00), -- E
    rgbm(0.0039, 0.2902, 0.9176, 1.00), -- F
    },
    rle = { [[
156:F
1:F|47:1|1:2|1:1|6:3|5:4|8:5|5:6|81:7|1:F
1:F|51:1|3:3|8:4|5:6|87:7|1:F
1:F|35:1|5:3|7:4|3:5|4:6|14:7|7:9|5:A|1:9|73:A|1:F
1:F|26:1|5:3|1:4|1:3|9:4|1:6|1:4|4:6|15:7|7:9|84:A|1:F
1:F|14:2|1:3|1:2|8:3|6:4|1:5|1:4|2:5|1:6|1:5|5:6|1:7|1:6|1:7|1:8|1:7|1:8|1:7|1:8|2:7|1:9|1:7|7:9|1:A|1:9|11:A|1:B|1:A|79:B|1:F
1:F|13:2|8:3|7:4|5:5|7:6|9:8|9:9|10:A|8:B|3:C|7:D|3:E|3:D|3:E|3:D|1:E|1:D|1:E|1:D|1:E|4:D|1:E|4:D|6:E|1:D|4:E|3:D|3:E|1:D|2:E|2:D|4:E|3:D|2:E|4:D|1:E|3:D|3:E|1:F
1:F|12:2|8:3|7:4|7:5|7:6|9:8|7:9|8:A|9:B|7:C|73:E|1:F
1:F|11:2|8:3|8:4|5:5|1:6|1:5|7:6|9:8|7:9|8:A|9:B|8:C|72:E|1:F
1:F|11:2|9:3|7:4|7:5|6:6|10:8|7:9|8:A|10:B|6:C|73:E|1:F
1:F|11:2|8:3|8:4|5:5|1:6|1:5|7:6|8:8|9:9|8:A|8:B|7:C|73:E|1:F
1:F|12:2|8:3|7:4|5:5|8:6|10:8|7:9|9:A|8:B|8:C|72:E|1:F
1:F|12:2|8:3|7:4|7:5|7:6|9:8|7:9|9:A|8:B|8:C|72:E|1:F
1:F|12:2|7:3|8:4|7:5|6:6|10:8|8:9|7:A|9:B|8:C|72:E|1:F
1:F|12:2|7:3|8:4|7:5|6:6|10:8|8:9|8:A|8:B|8:C|72:E|1:F
1:F|12:2|8:3|7:4|5:5|1:6|1:5|6:6|9:8|8:9|9:A|9:B|6:C|73:E|1:F
1:F|11:2|1:3|1:2|6:3|8:4|7:5|6:6|10:8|8:9|8:A|8:B|7:C|73:E|1:F
1:F|11:2|9:3|7:4|7:5|7:6|9:8|8:9|8:A|8:B|8:C|72:E|1:F
1:F|12:2|8:3|7:4|7:5|7:6|9:8|8:9|8:A|8:B|8:C|72:E|1:F
1:F|12:2|8:3|7:4|6:5|8:6|9:8|8:9|8:A|8:B|9:C|71:E|1:F
1:F|11:2|1:3|1:2|6:3|8:4|7:5|7:6|9:8|8:9|8:A|8:B|9:C|71:E|1:F
1:F|12:2|7:3|8:4|5:5|1:6|1:5|7:6|9:8|8:9|7:A|10:B|7:C|72:E|1:F
1:F|12:2|8:3|6:4|8:5|7:6|8:8|9:9|8:A|8:B|8:C|72:E|1:F
1:F|13:2|6:3|8:4|7:5|6:6|10:8|8:9|8:A|8:B|8:C|72:E|1:F
1:F|11:2|9:3|6:4|8:5|6:6|10:8|7:9|9:A|8:B|7:C|73:E|1:F
1:F|10:2|1:3|2:2|6:3|7:4|9:5|5:6|10:8|8:9|7:A|9:B|9:C|71:E|1:F
1:F|11:2|8:3|8:4|7:5|7:6|9:8|7:9|8:A|10:B|7:C|72:E|1:F
1:F|12:2|7:3|8:4|5:5|1:6|1:5|7:6|9:8|8:9|8:A|8:B|7:C|73:E|1:F
1:F|12:2|7:3|8:4|5:5|1:6|1:5|6:6|10:8|8:9|8:A|9:B|7:C|72:E|1:F
1:F|11:2|9:3|7:4|7:5|6:6|10:8|7:9|9:A|8:B|8:C|72:E|1:F
1:F|11:2|9:3|7:4|8:5|6:6|8:8|9:9|8:A|8:B|8:C|72:E|1:F
1:F|12:2|7:3|8:4|7:5|6:6|10:8|8:9|7:A|10:B|6:C|73:E|1:F
1:F|13:2|7:3|7:4|7:5|7:6|9:8|7:9|9:A|8:B|8:C|72:E|1:F
1:F|12:2|7:3|7:4|8:5|6:6|9:8|9:9|8:A|8:B|8:C|72:E|1:F
1:F|11:2|9:3|7:4|7:5|7:6|8:8|9:9|8:A|8:B|7:C|73:E|1:F
1:F|12:2|7:3|8:4|7:5|7:6|9:8|7:9|9:A|9:B|7:C|72:E|1:F
1:F|11:2|1:3|1:2|7:3|7:4|6:5|7:6|10:8|8:9|8:A|8:B|7:C|73:E|1:F
1:F|11:2|8:3|8:4|7:5|6:6|10:8|8:9|8:A|8:B|7:C|73:E|1:F
1:F|11:2|8:3|8:4|7:5|6:6|10:8|8:9|8:A|8:B|7:C|73:E|1:F
1:F|12:2|7:3|8:4|6:5|8:6|8:8|9:9|7:A|9:B|8:C|72:E|1:F
1:F|12:2|7:3|8:4|5:5|1:6|1:5|6:6|10:8|8:9|7:A|9:B|8:C|72:E|1:F
1:F|154:C|1:F
]] }
  },
  chrome_top_bar = {
    w = 172, h = 43,
    pal = {
    rgbm(0.0745, 0.6157, 0.9922, 1.00), -- 1
    rgbm(0.0235, 0.5725, 0.9882, 1.00), -- 2
    rgbm(0.0196, 0.5529, 0.9725, 1.00), -- 3
    rgbm(0.0196, 0.5216, 0.9490, 1.00), -- 4
    rgbm(0.0157, 0.4980, 0.9294, 1.00), -- 5
    rgbm(0.0196, 0.4745, 0.9137, 1.00), -- 6
    rgbm(0.0235, 0.4431, 0.8863, 1.00), -- 7
    rgbm(0.0157, 0.4039, 0.8510, 1.00), -- 8
    rgbm(0.0157, 0.3765, 0.8275, 1.00), -- 9
    rgbm(0.0078, 0.3490, 0.8078, 1.00), -- A
    rgbm(0.0078, 0.3333, 0.8078, 1.00), -- B
    rgbm(0.0000, 0.3373, 0.8000, 1.00), -- C
    rgbm(0.0000, 0.3333, 0.8000, 1.00), -- D
    rgbm(0.0000, 0.3333, 0.7961, 1.00), -- E
    rgbm(0.0039, 0.2902, 0.9176, 1.00), -- F
    },
    rle = { [[
172:F
1:F|50:1|4:2|8:3|4:4|1:5|1:4|5:5|96:6|1:7|1:F
1:F|51:1|3:3|8:4|5:5|6:6|1:7|1:6|95:7|1:F
1:F|35:1|3:3|9:4|1:5|1:4|1:5|10:6|8:7|101:8|1:9|1:F
1:F|26:1|2:3|15:4|8:6|11:7|12:8|96:9|1:F
1:F|16:2|9:3|6:4|3:5|1:6|1:5|10:6|10:7|9:8|11:9|94:A|1:F
1:F|14:2|9:3|7:4|4:5|9:6|8:7|9:8|1:9|1:8|1:9|1:8|8:9|6:A|1:C|3:A|6:C|3:E|1:C|1:E|1:C|6:E|1:C|12:E|1:C|5:E|1:C|2:E|1:C|4:E|1:C|1:E|1:C|7:E|1:C|9:E|1:C|5:E|2:C|4:E|2:C|1:E|1:C|5:E|1:C|1:E|1:F
1:F|12:2|9:3|7:4|6:5|7:6|10:7|10:8|8:9|6:A|1:C|1:A|5:C|3:E|1:C|84:E|1:F
1:F|11:2|9:3|9:4|5:5|8:6|9:7|10:8|9:9|7:A|5:C|88:E|1:F
1:F|11:2|10:3|8:4|5:5|8:6|9:7|10:8|8:9|7:A|7:C|87:E|1:F
1:F|12:2|9:3|8:4|5:5|7:6|10:7|10:8|9:9|7:A|5:C|88:E|1:F
1:F|12:2|8:3|9:4|5:5|7:6|10:7|10:8|10:9|5:A|7:C|87:E|1:F
1:F|12:2|9:3|8:4|5:5|8:6|9:7|10:8|9:9|6:A|7:C|87:E|1:F
1:F|12:2|8:3|9:4|5:5|8:6|9:7|10:8|9:9|6:A|7:C|87:E|1:F
1:F|12:2|9:3|8:4|5:5|8:6|9:7|9:8|10:9|7:A|6:C|87:E|1:F
1:F|12:2|9:3|8:4|5:5|7:6|10:7|11:8|8:9|6:A|6:C|88:E|1:F
1:F|11:2|1:3|1:2|7:3|9:4|5:5|7:6|10:7|10:8|9:9|7:A|4:C|1:D|88:E|1:F
1:F|12:2|9:3|8:4|5:5|8:6|9:7|10:8|10:9|5:A|7:C|87:E|1:F
1:F|12:2|8:3|9:4|5:5|8:6|9:7|10:8|8:9|8:A|6:C|87:E|1:F
1:F|12:2|9:3|7:4|6:5|7:6|9:7|11:8|9:9|7:A|6:C|87:E|1:F
1:F|13:2|8:3|8:4|5:5|7:6|9:7|11:8|9:9|6:A|7:C|87:E|1:F
1:F|12:2|9:3|8:4|5:5|8:6|9:7|10:8|10:9|5:A|6:C|88:E|1:F
1:F|12:2|9:3|7:4|6:5|8:6|9:7|10:8|9:9|6:A|7:C|87:E|1:F
1:F|13:2|8:3|8:4|5:5|8:6|9:7|10:8|9:9|6:A|7:C|87:E|1:F
1:F|11:2|9:3|9:4|5:5|8:6|9:7|10:8|9:9|7:A|6:C|87:E|1:F
1:F|10:2|1:3|2:2|8:3|7:4|7:5|6:6|10:7|10:8|9:9|6:A|7:C|87:E|1:F
1:F|11:2|9:3|9:4|5:5|8:6|8:7|11:8|9:9|7:A|6:C|87:E|1:F
1:F|12:2|9:3|8:4|5:5|8:6|9:7|11:8|8:9|6:A|7:C|87:E|1:F
1:F|12:2|9:3|7:4|6:5|7:6|10:7|9:8|9:9|7:A|7:C|87:E|1:F
1:F|12:2|9:3|8:4|5:5|8:6|9:7|10:8|9:9|6:A|6:C|88:E|1:F
1:F|11:2|9:3|9:4|6:5|6:6|10:7|9:8|9:9|7:A|6:C|88:E|1:F
1:F|12:2|9:3|8:4|5:5|7:6|10:7|10:8|9:9|7:A|6:C|87:E|1:F
1:F|13:2|7:3|8:4|6:5|7:6|10:7|10:8|8:9|7:A|6:C|88:E|1:F
1:F|12:2|9:3|8:4|5:5|7:6|10:7|9:8|9:9|6:A|7:C|88:E|1:F
1:F|11:2|9:3|9:4|5:5|7:6|10:7|10:8|9:9|6:A|6:C|88:E|1:F
1:F|12:2|9:3|8:4|5:5|7:6|10:7|10:8|8:9|6:A|8:C|87:E|1:F
1:F|13:2|7:3|8:4|6:5|8:6|9:7|10:8|9:9|6:A|5:C|1:D|1:C|87:E|1:F
1:F|11:2|10:3|8:4|5:5|7:6|10:7|10:8|9:9|7:A|5:C|88:E|1:F
1:F|12:2|9:3|8:4|5:5|8:6|9:7|10:8|9:9|6:A|6:C|88:E|1:F
1:F|12:2|8:3|9:4|5:5|8:6|9:7|10:8|9:9|6:A|6:C|1:D|87:E|1:F
1:F|12:2|8:3|9:4|5:5|7:6|10:7|10:8|8:9|7:A|6:C|88:E|1:F
1:F|11:2|1:3|1:2|7:3|9:4|5:5|7:6|10:7|10:8|9:9|6:A|5:C|1:D|88:E|1:F
1:F|170:B|1:F
]] }
  },
  softkey_left = {
    w = 78, h = 22,
    pal = {
    rgbm(0.1882, 0.4980, 0.9059, 1.00), -- 1
    rgbm(0.1333, 0.4314, 0.8980, 1.00), -- 2
    rgbm(0.1373, 0.4039, 0.8431, 1.00), -- 3
    rgbm(0.1137, 0.3843, 0.8392, 1.00), -- 4
    rgbm(0.1294, 0.3529, 0.7608, 1.00), -- 5
    rgbm(0.0980, 0.3333, 0.7490, 1.00), -- 6
    rgbm(0.1216, 0.3098, 0.6863, 1.00), -- 7
    rgbm(0.0902, 0.2941, 0.6941, 1.00), -- 8
    rgbm(0.0863, 0.2706, 0.6627, 1.00), -- 9
    rgbm(0.0941, 0.2588, 0.6196, 1.00), -- A
    rgbm(0.0784, 0.2392, 0.6157, 1.00), -- B
    rgbm(0.0745, 0.2314, 0.5804, 1.00), -- C
    rgbm(0.0706, 0.2196, 0.5765, 1.00), -- D
    rgbm(0.0706, 0.2196, 0.5686, 1.00), -- E
    rgbm(0.0314, 0.1961, 0.7529, 1.00), -- F
    },
    rle = { [[
21:F|12:6|8:4|8:3|2:2|27:1
1:A|28:7|16:5|7:3|26:1
8:A|31:7|12:5|9:3|18:1
1:C|33:A|1:9|12:7|10:5|9:3|4:2|8:1
1:E|28:C|4:B|6:A|4:9|5:8|1:7|6:6|3:5|6:4|5:3|9:2
8:E|1:D|1:E|2:D|1:C|6:D|9:E|1:D|4:C|2:B|4:A|5:9|6:8|6:6|3:5|8:4|2:3|9:2
28:E|1:D|4:C|4:B|2:A|5:9|6:8|6:6|3:5|8:4|2:3|9:2
28:E|1:D|4:C|4:B|2:A|5:9|6:8|6:6|3:5|8:4|2:3|9:2
28:E|1:D|4:C|4:B|2:A|5:9|6:8|6:6|3:5|8:4|2:3|9:2
28:E|1:D|4:C|4:B|2:A|5:9|6:8|6:6|3:5|8:4|2:3|9:2
28:E|1:D|4:C|4:B|2:A|5:9|6:8|6:6|3:5|8:4|2:3|9:2
28:E|1:D|4:C|4:B|2:A|5:9|6:8|6:6|3:5|8:4|2:3|9:2
28:E|1:D|4:C|4:B|2:A|5:9|6:8|6:6|3:5|8:4|2:3|9:2
28:E|1:D|4:C|4:B|2:A|5:9|6:8|6:6|3:5|8:4|2:3|9:2
28:E|1:D|4:C|4:B|2:A|5:9|6:8|6:6|3:5|8:4|2:3|9:2
28:E|1:D|4:C|4:B|2:A|5:9|6:8|6:6|3:5|8:4|2:3|9:2
28:E|1:D|4:C|4:B|2:A|5:9|6:8|6:6|3:5|8:4|2:3|9:2
28:E|1:D|4:C|4:B|2:A|5:9|6:8|6:6|3:5|8:4|2:3|9:2
28:E|1:D|4:C|4:B|2:A|5:9|6:8|6:6|3:5|8:4|2:3|9:2
28:E|1:D|4:C|4:B|2:A|5:9|6:8|6:6|3:5|8:4|2:3|9:2
28:E|1:D|4:C|4:B|2:A|5:9|6:8|6:6|3:5|8:4|2:3|9:2
28:E|1:D|4:C|4:B|2:A|5:9|6:8|6:6|3:5|8:4|2:3|9:2
]] }
  },
  softkey_right = {
    w = 78, h = 22,
    pal = {
    rgbm(0.1882, 0.4980, 0.9059, 1.00), -- 1
    rgbm(0.1333, 0.4314, 0.8980, 1.00), -- 2
    rgbm(0.1373, 0.4039, 0.8431, 1.00), -- 3
    rgbm(0.1137, 0.3843, 0.8392, 1.00), -- 4
    rgbm(0.1294, 0.3529, 0.7608, 1.00), -- 5
    rgbm(0.0980, 0.3333, 0.7490, 1.00), -- 6
    rgbm(0.1216, 0.3098, 0.6863, 1.00), -- 7
    rgbm(0.0902, 0.2941, 0.6941, 1.00), -- 8
    rgbm(0.0863, 0.2706, 0.6627, 1.00), -- 9
    rgbm(0.0941, 0.2588, 0.6196, 1.00), -- A
    rgbm(0.0784, 0.2392, 0.6157, 1.00), -- B
    rgbm(0.0745, 0.2314, 0.5804, 1.00), -- C
    rgbm(0.0706, 0.2196, 0.5765, 1.00), -- D
    rgbm(0.0706, 0.2196, 0.5686, 1.00), -- E
    rgbm(0.0314, 0.1961, 0.7529, 1.00), -- F
    },
    rle = { [[
27:1|2:2|8:3|8:4|12:6|21:F
26:1|7:3|16:5|28:7|1:A
18:1|9:3|12:5|31:7|8:A
8:1|4:2|9:3|10:5|12:7|1:9|33:A|1:C
9:2|5:3|6:4|3:5|6:6|1:7|5:8|4:9|6:A|4:B|28:C|1:E
9:2|2:3|8:4|3:5|6:6|6:8|5:9|4:A|2:B|4:C|1:D|9:E|6:D|1:C|2:D|1:E|1:D|8:E
9:2|2:3|8:4|3:5|6:6|6:8|5:9|2:A|4:B|4:C|1:D|28:E
9:2|2:3|8:4|3:5|6:6|6:8|5:9|2:A|4:B|4:C|1:D|28:E
9:2|2:3|8:4|3:5|6:6|6:8|5:9|2:A|4:B|4:C|1:D|28:E
9:2|2:3|8:4|3:5|6:6|6:8|5:9|2:A|4:B|4:C|1:D|28:E
9:2|2:3|8:4|3:5|6:6|6:8|5:9|2:A|4:B|4:C|1:D|28:E
9:2|2:3|8:4|3:5|6:6|6:8|5:9|2:A|4:B|4:C|1:D|28:E
9:2|2:3|8:4|3:5|6:6|6:8|5:9|2:A|4:B|4:C|1:D|28:E
9:2|2:3|8:4|3:5|6:6|6:8|5:9|2:A|4:B|4:C|1:D|28:E
9:2|2:3|8:4|3:5|6:6|6:8|5:9|2:A|4:B|4:C|1:D|28:E
9:2|2:3|8:4|3:5|6:6|6:8|5:9|2:A|4:B|4:C|1:D|28:E
9:2|2:3|8:4|3:5|6:6|6:8|5:9|2:A|4:B|4:C|1:D|28:E
9:2|2:3|8:4|3:5|6:6|6:8|5:9|2:A|4:B|4:C|1:D|28:E
9:2|2:3|8:4|3:5|6:6|6:8|5:9|2:A|4:B|4:C|1:D|28:E
9:2|2:3|8:4|3:5|6:6|6:8|5:9|2:A|4:B|4:C|1:D|28:E
9:2|2:3|8:4|3:5|6:6|6:8|5:9|2:A|4:B|4:C|1:D|28:E
9:2|2:3|8:4|3:5|6:6|6:8|5:9|2:A|4:B|4:C|1:D|28:E
]] }
  },
  softkey_center = {
    w = 20, h = 22,
    pal = {
    rgbm(1.0000, 1.0000, 1.0000, 1.00), -- 1
    rgbm(0.2667, 0.6549, 0.9647, 1.00), -- 2
    rgbm(0.2314, 0.5765, 0.9725, 1.00), -- 3
    rgbm(0.1882, 0.5255, 0.9686, 1.00), -- 4
    rgbm(0.1608, 0.4941, 0.9647, 1.00), -- 5
    rgbm(0.1451, 0.4784, 0.9647, 1.00), -- 6
    rgbm(0.1373, 0.4784, 0.9804, 1.00), -- 7
    rgbm(0.1373, 0.4745, 0.9686, 1.00), -- 8
    rgbm(0.1373, 0.4706, 0.9686, 1.00), -- 9
    rgbm(0.1373, 0.4667, 0.9608, 1.00), -- A
    rgbm(0.1294, 0.4627, 0.9569, 1.00), -- B
    rgbm(0.1373, 0.4588, 0.9412, 1.00), -- C
    rgbm(0.1294, 0.4549, 0.9451, 1.00), -- D
    rgbm(0.1294, 0.4510, 0.9451, 1.00), -- E
    rgbm(0.1294, 0.4471, 0.9373, 1.00), -- F
    },
    rle = { [[
20:2
4:3|11:2|5:3
2:4|15:3|3:4
2:5|15:4|3:5
2:C|1:A|3:6|7:7|3:6|1:A|3:C
1:E|1:D|1:B|1:A|12:1|1:B|1:D|1:E|1:F
1:E|1:D|1:B|1:A|12:1|1:B|1:D|1:E|1:F
1:E|1:D|1:B|1:A|12:1|1:B|1:D|1:E|1:F
1:E|1:D|1:B|1:A|1:9|1:8|7:7|1:8|1:9|1:A|1:B|1:D|1:E|1:F
1:E|1:D|1:B|1:A|1:9|1:8|8:1|1:9|1:A|1:B|1:D|1:E|1:F
1:E|1:D|1:B|1:A|1:9|1:8|8:1|1:9|1:A|1:B|1:D|1:E|1:F
1:E|1:D|1:B|1:A|1:9|1:8|7:7|1:8|1:9|1:A|1:B|1:D|1:E|1:F
1:E|1:D|1:B|1:A|1:9|1:8|8:1|1:9|1:A|1:B|1:D|1:E|1:F
1:E|1:D|1:B|1:A|1:9|1:8|8:1|1:9|1:A|1:B|1:D|1:E|1:F
1:E|1:D|1:B|1:A|1:9|1:8|7:7|1:8|1:9|1:A|1:B|1:D|1:E|1:F
1:E|1:D|1:B|1:A|1:9|1:8|8:1|1:9|1:A|1:B|1:D|1:E|1:F
1:E|1:D|1:B|1:A|1:9|1:8|8:1|1:9|1:A|1:B|1:D|1:E|1:F
1:E|1:D|1:B|1:A|1:9|1:8|7:7|1:8|1:9|1:A|1:B|1:D|1:E|1:F
1:E|1:D|1:B|1:A|1:9|1:8|7:7|1:8|1:9|1:A|1:B|1:D|1:E|1:F
1:E|1:D|1:B|1:A|1:9|1:8|7:7|1:8|1:9|1:A|1:B|1:D|1:E|1:F
1:E|1:D|1:B|1:A|1:9|1:8|7:7|1:8|1:9|1:A|1:B|1:D|1:E|1:F
1:E|1:D|1:B|1:A|1:9|1:8|7:7|1:8|1:9|1:A|1:B|1:D|1:E|1:F
]] }
  },
  grid_pill_active = {
    w = 45, h = 45,
    pal = {
    rgbm(0.2314, 0.6039, 0.9020, 1.00), -- 1
    rgbm(0.2314, 0.6000, 0.9020, 1.00), -- 2
    rgbm(0.2196, 0.5804, 0.8902, 1.00), -- 3
    rgbm(0.2118, 0.5647, 0.8824, 1.00), -- 4
    rgbm(0.2118, 0.5608, 0.8824, 1.00), -- 5
    rgbm(0.2078, 0.5608, 0.8824, 1.00), -- 6
    rgbm(0.2039, 0.5490, 0.8745, 1.00), -- 7
    rgbm(0.1961, 0.5373, 0.8706, 1.00), -- 8
    rgbm(0.1882, 0.5255, 0.8627, 1.00), -- 9
    rgbm(0.1804, 0.5098, 0.8549, 1.00), -- A
    rgbm(0.1765, 0.5020, 0.8549, 1.00), -- B
    rgbm(0.1686, 0.4863, 0.8471, 1.00), -- C
    rgbm(0.1529, 0.4627, 0.8353, 1.00), -- D
    rgbm(0.1412, 0.4431, 0.8235, 1.00), -- E
    },
    rle = { [[
1:0|1:9|1:4|1:1|37:2|1:1|1:4|1:9|1:0
1:B|1:2|1:3|1:6|37:5|1:6|1:3|1:2|1:B
1:4|1:3|41:0|1:3|1:4
1:3|1:7|41:0|1:7|1:3
1:3|1:7|41:0|1:7|1:3
1:4|1:8|41:0|1:8|1:4
1:6|1:9|41:0|1:9|1:6
1:7|1:9|41:0|1:9|1:7
1:8|1:A|41:0|1:A|1:8
1:8|1:B|41:0|1:B|1:8
1:9|1:C|41:0|1:C|1:9
1:9|1:C|41:0|1:C|1:9
1:9|1:C|41:0|1:C|1:9
1:A|1:D|41:0|1:D|1:A
1:A|1:D|41:0|1:D|1:A
1:A|1:D|41:0|1:D|1:A
1:A|1:D|41:0|1:D|1:A
1:A|1:E|41:0|1:E|1:A
1:A|1:E|41:0|1:E|1:A
1:B|1:E|41:0|1:E|1:B
1:B|1:E|41:0|1:E|1:B
1:B|1:E|41:0|1:E|1:B
1:B|1:E|41:0|1:E|1:B
1:B|1:E|41:0|1:E|1:B
1:B|1:E|41:0|1:E|1:B
1:B|1:E|41:0|1:E|1:B
1:B|1:E|41:0|1:E|1:B
1:B|1:E|41:0|1:E|1:B
1:A|1:E|41:0|1:E|1:A
1:A|1:D|41:0|1:D|1:A
1:A|1:D|41:0|1:D|1:A
1:9|1:D|41:0|1:D|1:9
1:9|1:D|41:0|1:D|1:9
1:9|1:C|41:0|1:C|1:9
1:9|1:C|41:0|1:C|1:9
1:8|1:C|41:0|1:C|1:8
1:8|1:B|41:0|1:B|1:8
1:8|1:A|41:0|1:A|1:8
1:7|1:9|41:0|1:9|1:7
1:7|1:9|41:0|1:9|1:7
1:4|1:8|41:0|1:8|1:4
1:3|1:7|41:0|1:7|1:3
1:4|1:3|41:0|1:3|1:4
1:B|1:2|1:3|1:5|37:4|1:5|1:3|1:2|1:B
1:0|1:9|1:4|1:1|37:2|1:1|1:4|1:9|1:0
]] }
  },
  list_pill_active = {
    w = 159, h = 22,
    pal = {
    rgbm(0.2588, 0.6471, 0.9255, 1.00), -- 1
    rgbm(0.2275, 0.5922, 0.8980, 1.00), -- 2
    rgbm(0.2157, 0.5765, 0.8902, 1.00), -- 3
    rgbm(0.2078, 0.5608, 0.8824, 1.00), -- 4
    rgbm(0.2039, 0.5529, 0.8784, 1.00), -- 5
    rgbm(0.1882, 0.5294, 0.8667, 1.00), -- 6
    rgbm(0.1882, 0.5216, 0.8627, 1.00), -- 7
    rgbm(0.1804, 0.5059, 0.8549, 1.00), -- 8
    rgbm(0.1725, 0.4941, 0.8510, 1.00), -- 9
    rgbm(0.1686, 0.4863, 0.8471, 1.00), -- A
    rgbm(0.1647, 0.4824, 0.8431, 1.00), -- B
    rgbm(0.1608, 0.4745, 0.8392, 1.00), -- C
    rgbm(0.1529, 0.4549, 0.8314, 1.00), -- D
    rgbm(0.1451, 0.4471, 0.8275, 1.00), -- E
    rgbm(0.1451, 0.4431, 0.8275, 1.00), -- F
    },
    rle = { [[
1:2|158:1
1:2|62:3|1:4|1:3|4:4|1:3|1:4|21:3|1:4|1:3|2:4|62:3|1:2
1:2|132:5|2:4|3:3|2:4|18:5|1:2
1:2|2:7|1:6|1:7|1:6|3:7|1:6|2:7|1:6|1:7|1:6|3:7|1:6|1:7|1:6|1:7|1:6|1:7|1:6|1:7|1:6|3:7|1:6|3:7|1:6|3:7|1:6|2:7|1:6|3:7|1:6|2:7|1:6|3:7|1:6|4:7|1:6|1:7|1:6|5:7|1:6|4:7|1:6|3:7|1:6|6:7|1:6|1:7|2:6|1:7|1:6|3:7|1:6|3:7|1:6|2:7|1:6|3:7|1:6|2:7|1:6|3:7|1:6|4:7|1:6|1:7|1:6|3:7|1:6|1:7|3:6|1:4|3:2|1:4|4:6|1:5|1:3|3:2|1:3|1:5|2:6|1:7|1:6|2:7|1:6|3:7|1:6|1:7|1:6|1:7|1:6|1:7|1:6|1:7|1:4
1:2|122:8|1:7|1:4|3:1|1:4|1:7|2:8|1:7|1:6|1:5|1:3|1:2|1:3|1:5|1:6|1:7|17:8|1:5
1:2|122:9|1:8|1:6|1:3|1:2|1:3|1:6|1:8|3:9|1:8|1:7|3:6|1:7|1:8|17:9|1:A|1:6
1:2|122:B|1:A|1:9|1:8|1:7|1:8|1:9|1:A|3:B|2:A|1:9|1:8|2:9|2:A|3:9|1:A|13:B|1:6
1:2|124:C|3:B|7:C|5:B|1:9|3:8|1:A|2:B|11:C|1:6
1:2|11:D|1:C|125:D|1:C|1:B|1:8|1:7|1:6|1:8|1:9|1:C|12:D|1:6
1:2|8:E|1:D|2:C|1:B|2:C|1:D|122:E|1:D|1:C|1:A|2:8|1:9|1:B|2:D|11:E|1:6
1:1|6:F|2:E|1:D|1:B|3:8|1:B|1:D|2:E|119:F|2:E|1:D|2:C|1:B|1:C|2:D|2:E|10:F|1:6
1:1|6:F|1:E|1:D|1:C|1:8|1:6|1:5|1:6|1:8|1:C|1:D|1:E|121:F|2:E|3:D|2:E|12:F|1:6
1:1|8:E|1:D|1:C|1:A|1:9|1:A|1:C|1:D|142:E|1:7
1:2|143:D|2:C|12:D|1:6
1:2|116:C|5:B|20:C|2:B|2:A|1:B|6:C|2:B|3:C|1:6
1:2|116:A|1:8|1:7|1:6|1:7|1:8|36:A|1:5
1:2|115:9|1:8|1:6|3:2|1:6|1:8|35:9|1:5
1:2|115:8|1:7|1:4|3:1|1:4|1:7|35:8|1:5
1:2|115:7|1:6|1:5|3:2|1:5|1:6|35:7|1:4
1:2|157:4|1:2
1:1|62:2|8:3|21:2|4:3|63:2
158:1|1:2
]] }
  },
  boot_bios_cl = {
    w = 96, h = 80,
    pal = {
    rgbm(1.0000, 1.0000, 1.0000, 1.00), -- 1
    rgbm(0.9294, 0.9569, 0.9882, 1.00), -- 2
    rgbm(0.7686, 0.8706, 0.9529, 1.00), -- 3
    rgbm(0.5176, 0.8118, 0.9922, 1.00), -- 4
    rgbm(0.2118, 0.6157, 0.8431, 1.00), -- 5
    rgbm(0.4157, 0.3255, 0.7216, 1.00), -- 6
    rgbm(0.0471, 0.0824, 0.4078, 1.00), -- 7
    rgbm(0.3255, 0.0039, 0.6078, 1.00), -- 8
    },
    rle = { [[
1:6|22:5|1:4|3:2|2:4|3:3|3:2|1:3|1:4|4:5|16:4|7:5|1:4|1:3|3:2|1:4|5:5|1:4|4:3|12:5|4:7
22:5|1:3|2:2|1:3|1:4|7:3|1:4|2:5|4:4|15:3|5:4|5:5|1:4|1:3|2:2|1:3|1:4|4:5|1:4|4:3|1:4|10:5|4:7
20:5|1:4|3:2|1:3|1:4|6:3|1:4|1:5|3:4|4:3|16:2|4:3|3:4|4:5|1:3|3:2|1:3|1:4|4:5|1:4|4:3|10:5|3:7
19:5|1:4|3:2|1:3|1:4|6:3|3:4|2:3|4:2|17:1|4:2|3:3|2:4|3:5|1:4|1:3|2:2|1:3|1:4|4:5|1:4|4:3|10:5|2:7
18:5|1:4|3:2|1:3|1:4|5:3|3:4|2:3|2:2|25:1|3:2|2:3|2:4|3:5|1:3|2:2|2:3|4:5|1:4|4:3|10:5|1:7
17:5|1:4|3:2|1:3|2:6|4:3|1:4|2:3|3:2|30:1|2:2|2:3|2:4|2:5|1:3|2:2|2:3|1:4|3:5|1:4|4:3|9:5|1:7
16:5|1:4|3:2|1:3|4:6|1:3|2:4|1:3|2:2|35:1|2:2|2:3|2:4|1:5|1:4|2:2|2:3|1:4|3:5|1:4|4:3|9:5
15:5|1:4|3:2|1:3|4:6|1:3|1:4|2:3|1:2|39:1|2:2|1:3|2:4|1:5|1:4|2:2|2:3|1:4|3:5|1:4|4:3|8:5
14:5|1:4|3:2|1:3|4:6|3:3|2:2|42:1|2:2|1:3|1:4|1:5|1:4|2:2|2:3|1:4|3:5|5:3|7:5
14:5|3:2|1:3|4:6|2:3|2:2|45:1|2:2|1:3|3:4|2:2|2:3|1:4|3:5|4:3|1:4|6:5
13:5|3:2|1:3|4:6|2:3|2:2|48:1|1:2|1:3|3:4|2:2|2:3|3:5|1:4|4:3|1:4|5:5
12:5|1:3|3:2|4:6|2:3|1:2|18:1|1:2|1:3|2:6|8:7|3:6|1:2|17:1|1:2|2:3|1:4|1:3|1:2|3:3|3:5|1:4|4:3|5:5
11:5|1:4|3:2|4:6|2:3|1:2|16:1|1:2|1:6|18:7|1:6|1:2|15:1|1:2|2:3|1:4|1:3|1:2|2:3|1:4|3:5|5:3|4:5
11:5|3:2|1:3|3:6|2:3|1:2|15:1|1:3|1:6|22:7|1:6|1:3|14:1|1:2|1:3|2:4|1:3|1:2|2:3|1:4|2:5|1:4|4:3|1:4|3:5
10:5|1:3|3:2|3:6|2:3|1:2|14:1|1:3|1:6|26:7|1:6|1:3|13:1|1:2|1:3|2:4|1:2|3:3|3:5|1:4|4:3|3:5
9:5|1:4|3:2|4:6|1:3|2:2|13:1|1:6|30:7|1:6|1:2|12:1|1:2|1:3|1:4|1:3|1:2|2:3|1:4|3:5|4:3|1:4|2:5
9:5|3:2|1:3|3:6|2:3|1:2|12:1|1:3|1:6|32:7|1:6|1:3|12:1|1:2|1:3|1:4|4:3|3:5|1:4|4:3|2:5
8:5|1:4|3:2|3:6|2:3|2:2|11:1|1:3|36:7|1:3|11:1|1:2|1:3|2:4|1:2|2:3|1:4|3:5|4:3|1:4|1:5
8:5|3:2|4:6|1:3|3:2|10:1|1:3|38:7|1:3|11:1|1:2|1:3|1:4|1:3|1:2|2:3|3:5|1:4|4:3|1:5
7:5|1:4|1:1|2:2|1:8|2:6|2:3|4:2|8:1|1:3|11:7|2:6|14:7|2:6|11:7|1:3|11:1|1:2|1:3|1:4|1:2|2:3|1:4|3:5|4:3|1:4
7:5|1:2|1:1|1:2|1:6|1:8|1:6|2:3|6:2|6:1|1:3|12:7|1:6|1:3|14:7|2:3|12:7|1:3|10:1|1:2|1:3|1:4|4:3|3:5|1:4|4:3
6:5|1:4|2:1|1:2|2:8|1:6|1:4|1:3|7:2|4:1|1:3|13:7|1:3|1:1|14:7|1:1|1:2|13:7|1:3|10:1|1:2|1:3|1:4|1:2|2:3|1:4|3:5|4:3
6:5|1:3|2:1|1:6|1:8|1:6|1:4|1:3|9:2|3:1|1:6|13:7|2:1|1:6|12:7|1:6|2:1|1:6|12:7|1:6|1:2|9:1|1:2|1:3|1:4|4:3|3:5|1:4|3:3
6:5|2:1|1:2|2:8|1:6|1:4|1:3|11:2|1:6|13:7|1:6|2:1|1:3|12:7|1:3|2:1|1:6|13:7|1:6|10:1|1:2|1:3|1:4|1:2|2:3|1:4|2:5|1:4|3:3
5:5|1:4|2:1|1:6|2:8|1:4|2:3|10:2|1:3|14:7|1:3|3:1|12:7|1:2|2:1|1:3|14:7|1:3|9:1|1:2|1:3|1:4|1:2|2:3|1:4|3:5|3:3
5:5|1:3|2:1|2:8|1:6|1:4|1:3|11:2|1:6|14:7|4:1|1:6|10:7|1:6|4:1|14:7|1:6|10:1|1:2|1:4|4:3|3:5|1:4|2:3
5:5|2:1|1:3|2:8|1:6|2:3|10:2|1:3|14:7|1:6|4:1|1:3|10:7|1:6|4:1|1:6|14:7|1:3|9:1|1:2|1:3|1:4|1:2|2:3|1:4|2:5|1:4|2:3
5:5|2:1|1:6|2:8|1:4|2:3|10:2|1:6|14:7|1:3|4:1|1:2|10:7|1:2|4:1|1:3|14:7|1:6|9:1|1:2|1:3|1:4|1:2|2:3|1:4|3:5|2:3
4:5|1:4|2:1|2:8|1:6|1:4|2:3|9:2|1:3|15:7|1:2|5:1|1:6|9:7|6:1|15:7|1:2|9:1|1:2|1:4|4:3|3:5|2:3
4:5|1:3|1:1|1:3|2:8|1:6|1:4|3:3|8:2|1:6|14:7|1:6|6:1|1:6|8:7|1:6|6:1|1:6|14:7|1:6|9:1|1:2|5:3|3:5|1:4|1:3
4:5|2:1|1:6|2:8|1:4|5:3|7:2|15:7|1:6|6:1|1:3|8:7|1:3|6:1|1:3|15:7|9:1|1:2|1:3|1:4|3:3|1:4|2:5|1:4|1:3
4:5|2:1|1:6|2:8|1:4|6:3|5:2|1:3|15:7|1:2|7:1|8:7|7:1|1:2|15:7|1:2|8:1|1:2|1:3|1:4|3:3|1:4|2:5|1:4|1:3
4:5|2:1|3:8|1:4|7:3|4:2|1:4|14:7|1:6|8:1|1:6|6:7|1:6|8:1|1:6|14:7|1:3|9:1|1:2|1:4|3:3|1:4|3:5|1:3
3:5|1:4|1:1|1:2|2:8|1:6|1:4|8:3|3:2|1:6|14:7|1:6|8:1|1:3|6:7|1:3|8:1|1:6|14:7|1:6|9:1|1:2|5:3|3:5|1:3
3:5|1:4|1:1|1:3|2:8|1:6|1:4|10:3|1:2|1:6|14:7|1:3|9:1|6:7|1:2|8:1|1:2|14:7|1:6|9:1|1:2|5:3|3:5|1:3
3:5|1:4|1:1|1:3|2:8|1:6|1:4|11:3|15:7|10:1|1:6|4:7|1:6|10:1|1:6|14:7|9:1|1:2|5:3|3:5|1:3
3:5|1:3|1:1|1:3|2:8|1:3|1:4|11:3|14:7|1:6|10:1|1:3|4:7|1:6|10:1|1:6|14:7|9:1|1:2|5:3|3:5|1:3
3:5|1:3|1:1|1:6|2:8|1:3|1:4|11:3|14:7|1:3|10:1|1:2|4:7|1:2|10:1|1:3|14:7|9:1|1:2|5:3|3:5|1:3
3:5|1:3|1:1|1:6|2:8|1:3|1:4|11:3|14:7|12:1|1:6|3:7|12:1|14:7|9:1|1:2|1:3|1:4|3:3|1:4|2:5|1:3
3:5|1:3|1:1|1:6|2:8|1:3|1:4|11:3|13:7|1:6|5:1|3:3|4:1|1:6|2:7|1:6|4:1|1:2|2:3|5:1|1:6|13:7|9:1|1:2|1:3|1:4|3:3|3:5|1:3
3:5|1:3|1:1|1:6|2:8|1:3|1:4|11:3|13:7|1:3|3:1|1:3|4:7|1:6|1:2|2:1|1:2|2:7|1:3|2:1|1:2|1:6|4:7|1:6|3:1|1:3|13:7|9:1|1:2|5:3|3:5|1:3
3:5|1:3|1:1|1:6|2:8|1:3|1:4|11:3|13:7|1:2|2:1|1:3|6:7|1:6|1:2|2:1|2:7|2:1|1:2|1:6|6:7|1:6|3:1|13:7|9:1|1:2|5:3|3:5|1:3
3:5|1:4|1:1|1:3|2:8|1:3|1:4|11:3|12:7|1:6|2:1|1:3|8:7|1:6|2:1|2:6|2:1|1:6|8:7|1:3|2:1|1:6|12:7|9:1|1:2|5:3|2:5|1:4|1:3
3:5|1:4|1:1|1:3|2:8|13:3|1:6|11:7|1:6|2:1|10:7|1:6|1:1|2:3|1:1|1:6|10:7|1:2|1:1|1:3|11:7|1:6|9:1|1:2|4:3|1:4|2:5|1:4|1:3
4:5|1:1|1:3|2:8|2:3|1:4|10:3|1:6|11:7|1:2|1:1|1:3|11:7|1:2|1:1|2:2|11:7|1:6|1:1|1:2|11:7|1:6|9:1|1:2|4:3|1:4|2:5|1:4|1:3
4:5|1:1|1:3|2:8|1:6|1:3|1:4|10:3|1:6|11:7|2:1|12:7|1:6|2:1|1:6|12:7|2:1|1:6|10:7|1:3|9:1|1:2|4:3|1:4|2:5|1:4|1:3
4:5|2:1|2:8|1:6|1:3|1:4|10:3|1:4|10:7|1:6|1:1|1:3|13:7|2:2|13:7|1:3|1:1|1:6|10:7|1:2|9:1|1:2|4:3|3:5|2:3
4:5|1:2|1:1|2:8|1:6|1:3|2:4|10:3|10:7|1:3|1:1|1:6|13:7|2:6|13:7|1:6|1:1|1:3|10:7|10:1|1:2|3:3|1:4|3:5|2:3
4:5|1:3|1:1|1:6|2:8|1:2|2:4|10:3|1:6|9:7|2:1|30:7|1:2|1:1|9:7|1:6|10:1|1:2|3:3|1:4|2:5|1:4|2:3
4:5|1:4|1:1|1:6|2:8|2:3|2:4|9:3|1:4|8:7|1:6|1:1|1:3|30:7|1:3|1:1|1:6|8:7|1:2|9:1|1:2|4:3|3:5|1:4|2:3
5:5|1:1|1:6|2:8|2:3|2:4|10:3|1:6|7:7|1:3|1:1|1:6|30:7|1:6|1:1|1:3|7:7|1:6|10:1|1:2|4:3|3:5|3:3
5:5|1:2|1:3|2:8|1:6|1:3|3:4|9:3|1:4|7:7|1:2|1:1|1:6|31:7|2:1|7:7|1:3|10:1|1:2|3:3|1:4|2:5|1:4|3:3
5:5|1:4|1:2|2:8|1:6|1:2|1:3|4:4|8:3|1:6|6:7|2:6|32:7|2:6|6:7|1:6|11:1|1:2|3:3|3:5|1:4|3:3
6:5|1:1|1:6|1:8|1:6|1:2|1:3|5:4|7:3|1:4|48:7|1:3|10:1|1:2|3:3|1:4|3:5|4:3
6:5|1:2|1:6|2:8|1:2|1:3|6:4|7:3|1:6|46:7|1:6|11:1|1:2|3:3|1:4|2:5|1:4|4:3
6:5|1:4|1:3|2:8|1:3|1:2|1:3|6:4|7:3|45:7|1:6|12:1|1:2|3:3|3:5|5:3
7:5|1:1|2:8|1:6|1:2|1:3|7:4|6:3|1:4|44:7|1:2|11:1|1:2|3:3|1:4|2:5|1:4|4:3|1:4
7:5|1:3|1:6|2:8|2:2|1:3|7:4|6:3|1:4|42:7|1:3|12:1|1:2|3:3|3:5|1:4|4:3|1:5
8:5|1:3|2:8|1:3|1:2|1:3|8:4|6:3|1:6|40:7|1:3|12:1|2:2|2:3|1:4|2:5|1:4|4:3|1:4|1:5
8:5|1:3|1:6|1:8|1:6|1:1|1:2|1:3|8:4|6:3|1:6|38:7|1:3|13:1|1:2|3:3|3:5|5:3|2:5
9:5|1:3|2:8|1:3|1:2|1:3|10:4|5:3|1:4|36:7|1:3|1:2|12:1|2:2|2:3|1:4|2:5|1:4|4:3|1:4|2:5
9:5|1:4|2:8|1:6|1:1|1:2|1:3|10:4|5:3|1:4|33:7|1:6|1:3|1:2|13:1|1:2|2:3|1:4|3:5|5:3|3:5
10:5|1:6|2:8|1:3|1:1|1:2|11:4|6:3|1:6|30:7|1:6|4:2|11:1|1:2|1:3|1:2|1:3|3:5|1:4|4:3|4:5
10:5|1:4|2:8|1:6|1:1|1:2|1:3|11:4|6:3|1:4|1:6|26:7|1:6|1:3|6:2|10:1|1:2|2:3|1:4|2:5|1:4|4:3|1:4|4:5
11:5|1:4|2:8|1:6|1:1|1:2|1:3|11:4|7:3|1:4|1:6|22:7|1:6|1:3|9:2|8:1|1:2|1:3|1:2|1:4|3:5|5:3|5:5
12:5|1:6|2:8|1:2|1:1|1:2|1:3|11:4|8:3|1:4|1:6|18:7|1:6|1:3|12:2|6:1|3:2|1:4|3:5|1:4|4:3|6:5
1:6|12:5|2:8|1:6|2:1|1:2|1:3|11:4|10:3|1:4|3:6|8:7|2:6|1:4|1:3|16:2|4:1|3:2|1:3|3:5|1:4|4:3|1:4|6:5
2:6|11:5|1:6|2:8|1:6|1:1|2:2|1:3|12:4|24:3|22:2|1:3|3:5|1:4|4:3|1:4|6:5|1:7
2:6|12:5|3:8|1:3|1:1|2:2|1:3|12:4|24:3|20:2|1:3|3:5|1:4|5:3|7:5|1:7
3:6|12:5|3:8|1:3|1:1|2:2|1:3|12:4|24:3|18:2|1:3|3:5|1:4|5:3|7:5|2:7
4:6|12:5|3:8|4:2|1:3|12:4|24:3|16:2|1:3|3:5|1:4|5:3|7:5|3:7
5:6|12:5|2:8|1:6|4:2|1:3|12:4|25:3|11:2|3:3|3:5|1:4|5:3|7:5|4:7
6:6|12:5|2:8|1:6|5:2|1:3|11:4|25:3|9:2|2:3|1:4|3:5|1:4|5:3|7:5|5:7
7:6|12:5|2:8|1:6|1:3|4:2|1:3|11:4|25:3|6:2|3:3|1:4|3:5|1:4|5:3|8:5|5:7
8:6|12:5|3:8|1:3|5:2|12:4|24:3|3:2|3:3|2:4|2:5|1:4|6:3|8:5|6:7
9:6|12:5|3:8|1:3|5:2|1:3|11:4|27:3|2:4|3:5|1:4|6:3|8:5|7:7
10:6|12:5|3:8|1:6|6:2|1:3|10:4|24:3|3:4|2:5|1:4|6:3|1:4|7:5|9:7
11:6|12:5|1:6|2:8|1:6|1:3|6:2|2:3|8:4|21:3|3:4|2:5|1:4|7:3|1:4|7:5|10:7
13:6|12:5|3:8|1:6|7:2|2:3|8:4|16:3|4:4|1:5|2:4|8:3|8:5|11:7
14:6|12:5|1:6|2:8|1:6|1:3|7:2|4:3|8:4|8:3|8:4|9:3|1:4|8:5|12:7
]] }
  },
  boot_cingular_anim_1 = {
    w = 176, h = 220,
    pal = {
    rgbm(1.0000, 1.0000, 1.0000, 1.00), -- 1
    rgbm(0.9333, 0.9608, 0.9608, 1.00), -- 2
    rgbm(0.8078, 0.8588, 0.8980, 1.00), -- 3
    rgbm(0.9098, 0.8471, 0.5294, 1.00), -- 4
    rgbm(0.7686, 0.9059, 0.5529, 1.00), -- 5
    rgbm(0.7412, 0.8078, 0.8706, 1.00), -- 6
    rgbm(0.5529, 0.8157, 0.8196, 1.00), -- 7
    rgbm(0.7176, 0.6784, 0.6078, 1.00), -- 8
    rgbm(0.3686, 0.5843, 0.7451, 1.00), -- 9
    rgbm(0.6353, 0.4824, 0.6000, 1.00), -- A
    rgbm(0.1137, 0.5216, 0.6902, 1.00), -- B
    rgbm(0.5490, 0.2627, 0.3529, 1.00), -- C
    rgbm(0.0980, 0.3569, 0.4824, 1.00), -- D
    rgbm(0.0980, 0.1216, 0.5412, 1.00), -- E
    rgbm(0.0000, 0.0314, 0.4863, 1.00), -- F
    },
    rle = { [[
48:B|74:9|54:B
45:B|80:9|51:B
42:B|85:9|49:B
40:B|90:9|46:B
37:B|46:9|4:B|45:9|44:B
35:B|35:9|2:B|26:D|2:B|35:9|41:B
33:B|31:9|1:B|39:D|2:B|31:9|39:B
31:B|28:9|2:B|48:D|1:B|29:9|37:B
29:B|27:9|57:D|1:B|27:9|35:B
27:B|25:9|1:B|64:D|25:9|34:B
26:B|3:9|2:7|13:6|3:7|2:9|1:B|70:D|24:9|32:B
24:B|1:9|1:7|23:6|1:7|1:9|71:D|1:B|23:9|30:B
22:B|1:9|29:6|1:7|1:9|71:D|1:B|21:9|29:B
19:B|1:9|1:7|32:6|1:3|1:7|1:9|72:D|21:9|27:B
18:B|1:7|37:6|1:7|1:9|72:D|20:9|26:B
16:B|1:9|41:6|1:7|1:9|72:D|20:9|24:B
14:B|1:9|45:6|1:9|73:D|19:9|23:B
13:B|1:7|47:6|1:7|1:9|73:D|19:9|21:B
12:B|1:7|50:6|1:9|74:D|18:9|20:B
10:B|1:9|53:6|1:7|74:D|1:B|17:9|19:B
9:B|1:9|55:6|1:7|75:D|18:9|17:B
8:B|1:9|57:6|1:7|75:D|1:B|17:9|16:B
7:B|1:9|59:6|1:7|76:D|17:9|15:B
6:B|1:9|61:6|1:7|17:D|3:9|4:7|6:3|1:6|3:7|1:A|2:9|40:D|16:9|14:B
5:B|1:9|63:6|1:9|10:D|1:9|2:7|1:3|24:1|1:3|1:6|1:7|2:9|34:D|16:9|13:B
5:B|65:6|1:9|4:D|1:9|1:7|1:3|1:2|35:1|1:3|1:7|1:9|31:D|1:B|15:9|12:B
4:B|1:7|66:6|2:9|1:3|44:1|1:3|1:7|1:9|29:D|15:9|11:B
3:B|1:7|30:6|1:7|1:9|1:7|1:9|2:7|32:6|50:1|1:7|1:9|27:D|15:9|10:B
2:B|1:9|27:6|1:9|1:B|1:E|8:F|1:E|1:B|1:9|1:7|1:3|26:6|1:3|51:1|1:2|1:7|1:9|25:D|1:B|14:9|9:B
1:B|1:9|25:6|1:A|1:B|16:F|1:D|1:9|26:6|1:2|53:1|1:2|1:7|25:D|14:9|8:B
1:9|1:7|23:6|1:9|2:E|19:F|1:E|1:9|24:6|1:3|56:1|1:7|1:9|23:D|14:9|7:B
1:9|23:6|1:B|24:F|1:D|1:7|23:6|1:3|12:1|3:2|12:3|3:2|1:1|1:2|25:1|1:3|1:9|22:D|14:9|6:B
1:7|21:6|1:9|1:E|27:F|1:9|23:6|6:1|2:2|27:3|2:2|22:1|1:3|1:9|21:D|14:9|5:B
21:6|1:9|30:F|1:B|22:6|1:3|2:2|37:3|2:2|19:1|1:2|1:9|20:D|14:9|4:B
20:6|1:B|9:F|1:B|12:F|1:B|9:F|1:B|22:6|43:3|1:2|18:1|1:3|1:9|19:D|14:9|3:B
19:6|1:9|10:F|1:2|12:F|1:3|1:E|9:F|1:B|21:6|12:3|1:2|1:6|6:5|26:3|1:2|17:1|1:7|19:D|14:9|2:B
18:6|1:9|10:F|1:B|1:1|1:B|10:F|1:E|1:1|1:9|10:F|1:9|1:3|19:6|12:3|10:5|27:3|1:2|15:1|1:2|1:9|18:D|14:9|1:B
17:6|1:7|11:F|1:7|1:1|1:7|10:F|1:9|1:1|1:3|11:F|1:7|20:6|9:3|14:5|27:3|1:2|15:1|1:3|18:D|14:9
17:6|1:D|11:F|1:2|1:1|1:3|10:F|1:7|2:1|1:E|10:F|1:E|20:6|8:3|6:5|3:8|6:5|29:3|1:2|14:1|1:2|1:7|17:D|13:9
16:6|1:9|10:F|2:E|3:1|1:E|9:F|3:1|1:9|11:F|1:9|19:6|8:3|4:5|1:8|1:9|4:D|1:9|1:8|4:5|31:3|14:1|1:6|17:D|12:9
16:6|1:E|11:F|1:7|3:1|1:9|8:F|1:B|3:1|1:7|12:F|20:6|6:3|4:5|1:8|3:D|1:C|1:B|3:D|1:8|4:5|32:3|13:1|1:2|1:9|16:D|11:9
15:6|1:9|12:F|1:3|3:1|1:3|8:F|1:7|4:1|12:F|1:9|19:6|6:3|3:5|1:8|2:D|1:9|1:8|1:7|1:8|1:7|1:A|2:D|4:5|33:3|1:2|13:1|1:9|16:D|10:9
15:6|1:E|11:F|1:E|5:1|1:E|7:F|1:3|4:1|1:B|12:F|1:3|18:6|5:3|4:5|1:9|1:D|1:9|3:8|1:7|1:5|1:8|1:9|1:D|1:A|3:5|1:6|34:3|1:2|12:1|1:7|16:D|9:9
14:6|1:7|12:F|1:9|5:1|1:9|5:F|2:E|5:1|1:7|12:F|1:9|18:6|5:3|4:5|2:D|1:8|1:7|1:8|1:7|2:8|1:7|1:8|1:D|1:9|4:5|36:3|12:1|1:2|15:D|1:B|8:9
14:6|1:B|12:F|1:6|5:1|1:7|6:F|1:A|5:1|1:2|12:F|1:B|19:6|4:3|4:5|2:D|1:5|1:8|1:7|1:5|1:7|2:8|1:9|1:D|1:9|3:5|1:6|37:3|1:2|11:1|1:2|1:9|14:D|1:B|7:9
13:6|1:3|1:E|11:F|1:E|6:1|1:2|6:F|1:3|6:1|1:E|12:F|19:6|4:3|4:5|2:D|1:8|1:7|1:5|1:8|1:5|1:8|1:7|1:8|1:D|1:9|4:5|39:3|11:1|1:2|1:9|14:D|7:9
14:6|12:F|1:9|7:1|1:B|4:F|1:E|7:1|1:7|12:F|1:7|18:6|5:3|3:5|1:A|1:D|1:9|1:5|1:8|1:7|1:8|1:7|1:8|1:9|1:D|1:9|3:5|41:3|12:1|1:9|14:D|6:9
13:6|1:7|12:F|1:7|7:1|1:7|4:F|1:9|7:1|1:3|12:F|1:9|18:6|5:3|3:5|1:8|2:D|1:8|1:7|1:8|1:7|1:8|1:9|2:D|4:5|42:3|1:2|11:1|1:9|14:D|5:9
13:6|1:9|12:F|1:2|7:1|1:3|4:F|1:7|8:1|1:E|11:F|1:9|18:6|5:3|4:5|1:A|2:D|3:9|3:D|1:8|4:5|38:3|1:6|2:3|1:6|2:3|11:1|1:9|13:D|1:B|4:9
13:6|1:9|11:F|1:B|9:1|1:E|2:F|1:E|9:1|1:9|11:F|1:9|18:6|6:3|4:5|1:8|6:D|1:8|4:5|1:4|6:8|26:3|1:6|2:9|1:B|1:9|1:7|2:3|1:6|2:3|1:6|1:3|11:1|1:9|13:D|4:9
13:6|1:9|11:F|1:7|9:1|1:9|2:F|1:B|9:1|1:6|11:F|1:9|18:6|6:3|6:5|2:8|1:A|6:5|1:4|9:8|1:4|1:6|21:3|1:6|1:9|3:B|1:7|1:B|2:6|4:3|1:6|1:3|11:1|1:9|13:D|3:9
13:6|1:9|11:F|1:3|4:1|1:3|4:1|1:3|2:F|1:7|4:1|1:3|5:1|1:E|10:F|1:9|18:6|7:3|14:5|13:8|20:3|1:7|2:B|1:8|1:5|2:B|1:9|3:3|1:6|1:3|1:6|1:3|1:6|11:1|1:9|12:D|1:B|2:9
13:6|1:9|10:F|1:E|3:1|1:9|1:E|2:F|1:9|3:1|1:E|1:F|1:2|2:1|1:7|1:E|1:F|1:E|1:9|1:2|2:1|1:9|10:F|1:9|18:6|8:3|11:5|1:4|15:8|1:4|18:3|1:7|1:B|1:9|2:4|1:8|1:B|1:7|1:8|5:3|1:6|2:3|1:2|9:1|1:2|1:9|12:D|2:9
13:6|1:9|10:F|1:9|2:1|1:9|5:F|1:9|2:1|1:9|1:E|2:1|1:9|4:F|2:E|2:1|1:7|10:F|1:9|18:6|9:3|2:4|6:5|1:4|19:8|17:3|1:7|1:9|1:B|1:8|1:5|1:B|2:9|2:3|1:6|1:3|1:6|2:3|1:6|1:3|1:6|1:2|9:1|1:2|13:D|1:9
13:6|1:7|10:F|1:3|1:1|1:7|7:F|1:9|1:1|2:7|1:1|1:7|7:F|1:9|1:1|1:2|10:F|1:9|18:6|8:3|5:8|1:4|1:8|1:4|22:8|16:3|1:6|1:B|1:9|1:B|1:9|1:B|1:9|1:7|4:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:2|9:1|1:3|12:D|1:B
13:6|1:7|9:F|1:E|2:1|1:E|8:F|1:3|1:1|1:3|1:2|1:E|8:F|1:3|1:1|1:B|9:F|1:7|18:6|7:3|32:8|15:3|1:6|1:3|1:B|1:9|1:B|1:9|1:7|3:3|1:6|2:3|1:6|3:3|1:6|1:3|1:6|1:2|9:1|1:6|12:D
14:6|9:F|1:9|1:1|1:7|9:F|1:B|2:1|1:9|9:F|1:9|1:1|1:7|9:F|19:6|6:3|34:8|17:3|1:7|2:6|5:3|1:6|2:3|1:6|1:3|1:6|1:3|1:6|2:3|1:2|9:1|1:7|11:D
12:6|1:3|1:6|1:B|8:F|1:7|1:1|1:E|10:F|1:6|1:2|1:E|9:F|1:E|1:1|1:3|8:F|1:E|19:6|5:3|36:8|3:3|3:8|1:6|10:3|1:6|5:3|1:6|2:3|1:6|2:3|1:6|1:3|1:6|1:3|1:6|1:3|1:2|9:1|1:9|10:D
14:6|1:9|7:F|1:E|1:1|1:3|11:F|1:9|1:A|11:F|1:7|1:1|1:E|7:F|1:B|19:6|4:3|16:8|1:4|4:A|17:8|1:A|4:D|1:C|1:D|1:8|16:3|1:6|2:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|9:1|1:2|10:D
15:6|7:F|1:B|1:1|1:A|24:F|1:9|1:1|1:9|7:F|1:7|18:6|5:3|13:8|1:A|10:C|13:8|3:D|1:C|1:D|1:C|3:D|1:A|13:3|1:6|2:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|2:3|9:1|1:3|9:D
15:6|1:B|6:F|1:7|1:1|1:D|24:F|1:E|1:1|1:3|6:F|1:D|19:6|4:3|13:8|13:C|1:A|10:8|1:D|1:C|1:D|1:5|4:4|1:5|1:C|1:D|1:A|13:3|1:6|2:3|1:6|1:3|1:6|1:3|1:6|1:3|3:6|2:3|9:1|1:7|8:D
15:6|1:9|6:F|2:2|26:F|1:6|1:1|1:E|5:F|1:9|19:6|3:3|1:4|12:8|16:C|8:8|1:D|1:C|1:D|7:4|1:5|2:D|1:8|10:3|1:6|2:3|1:6|2:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|2:6|1:3|9:1|1:9|7:D
16:6|1:D|4:F|1:E|2:9|26:F|1:B|1:A|1:E|4:F|1:E|1:3|19:6|3:3|11:8|1:A|18:C|7:8|2:D|9:4|1:5|1:C|1:D|11:3|1:6|2:3|2:6|3:7|1:6|1:3|1:6|1:3|2:6|1:3|1:6|1:2|8:1|1:3|7:D
16:6|1:7|40:F|1:7|19:6|4:3|11:8|7:C|1:8|4:4|1:8|7:C|5:8|1:A|1:C|1:5|10:4|2:D|1:6|12:3|2:6|6:7|1:3|2:6|1:3|2:6|1:3|9:1|1:7|6:D
17:6|1:9|38:F|1:B|20:6|3:3|1:8|1:4|9:8|6:C|4:4|1:3|4:4|1:8|5:C|1:A|4:8|1:C|1:D|1:C|10:4|1:D|1:C|1:5|1:6|10:3|2:6|2:7|1:6|1:5|1:6|3:7|1:6|1:3|4:6|1:3|8:1|1:2|6:D
17:6|1:3|1:E|36:F|1:E|21:6|2:3|1:2|10:8|1:A|5:C|2:4|1:3|1:4|1:3|4:4|1:3|2:4|5:C|4:8|1:C|1:D|1:5|10:4|1:C|1:D|1:7|10:3|1:6|1:3|2:7|1:5|1:6|1:5|1:6|1:5|2:7|3:6|1:3|2:6|2:3|8:1|1:3|5:D
19:6|36:F|1:7|20:6|4:3|10:8|5:C|4:4|1:3|2:4|1:3|3:4|1:3|1:4|1:8|4:C|1:A|3:8|1:C|1:D|1:5|10:4|2:D|1:6|12:3|2:7|1:6|1:5|1:6|1:5|1:6|2:7|2:6|1:3|2:6|1:3|1:6|1:3|9:1|1:9|4:D
19:6|1:7|33:F|1:E|1:7|21:6|4:3|10:8|4:C|1:A|1:3|2:4|1:3|2:4|1:3|1:4|1:3|1:4|1:3|3:4|5:C|3:8|1:A|1:C|1:D|9:4|1:5|2:D|13:3|1:9|1:8|1:7|1:6|1:5|1:7|1:6|2:7|3:6|1:3|4:6|1:3|8:1|1:2|4:D
20:6|1:7|1:E|31:F|1:7|22:6|3:3|1:4|9:8|5:C|2:4|1:3|3:4|1:3|3:4|1:3|3:4|1:3|1:A|4:C|4:8|1:D|1:C|1:D|8:4|2:D|1:A|1:6|10:3|1:6|1:3|2:7|1:5|1:7|1:5|1:6|1:5|2:7|1:6|1:3|4:6|1:3|2:6|1:2|8:1|1:9|3:D
21:6|1:7|1:E|28:F|1:E|1:7|22:6|3:3|1:2|10:8|5:C|4:4|1:3|2:4|1:3|1:4|1:3|1:4|1:3|1:4|1:3|2:4|4:C|1:A|3:8|1:A|2:D|1:5|5:4|1:5|1:C|1:D|1:C|10:3|1:6|2:3|2:6|2:7|1:5|1:7|1:6|3:7|1:3|1:6|1:3|1:6|1:3|4:6|1:3|8:1|1:2|3:D
1:9|22:6|1:B|26:F|1:B|1:7|23:6|4:3|1:4|9:8|4:C|1:A|4:4|1:3|3:4|1:3|3:4|1:3|3:4|4:C|1:A|4:8|1:A|1:D|1:C|1:D|2:5|1:C|3:D|1:C|1:8|12:3|1:6|2:3|7:7|2:6|1:3|1:6|1:3|4:6|1:3|1:6|1:3|8:1|1:7|2:D
1:D|1:7|22:6|1:9|1:E|22:F|1:E|1:9|24:6|5:3|1:4|9:8|5:C|1:3|2:4|1:3|1:4|1:3|1:4|1:3|1:4|1:3|1:4|1:3|2:4|1:3|1:4|4:C|1:A|5:8|1:A|2:D|1:C|2:D|1:C|1:D|1:A|1:6|12:3|1:6|2:3|1:6|1:3|1:6|3:7|2:6|1:3|6:6|1:3|4:6|8:1|1:2|2:D
1:D|1:9|24:6|1:9|1:E|19:F|1:9|1:7|24:6|6:3|10:8|5:C|1:3|5:4|1:3|3:4|1:3|3:4|1:3|1:4|4:C|1:A|8:8|1:C|2:A|1:8|1:6|12:3|1:6|3:3|1:6|1:3|1:6|2:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|2:6|1:3|5:6|1:3|8:1|1:7|1:D
2:D|1:7|25:6|1:9|1:B|14:F|1:B|1:9|27:6|6:3|1:4|9:8|5:C|3:4|1:3|4:4|1:3|2:4|1:3|1:4|1:3|1:4|1:8|4:C|10:8|18:3|1:6|2:3|1:6|2:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|2:6|1:3|2:6|1:3|4:6|1:2|8:1|1:D
3:D|27:6|1:3|2:9|1:B|1:E|1:B|1:E|1:B|1:E|2:B|1:9|1:7|29:6|7:3|1:4|9:8|1:A|4:C|1:8|1:3|2:4|1:3|3:4|1:3|3:4|1:3|2:4|5:C|10:8|19:3|1:6|2:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|2:6|1:3|9:6|1:3|8:1|1:9
3:D|1:9|30:6|1:3|1:6|1:3|1:6|1:3|32:6|9:3|10:8|5:C|2:4|1:3|1:4|1:3|1:4|1:3|1:4|1:3|5:4|5:C|10:8|20:3|1:6|2:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|4:6|1:3|7:6|1:2|7:1|1:3
4:D|1:9|66:6|9:3|10:8|5:C|1:A|4:4|1:3|3:4|1:3|3:4|5:C|10:8|1:4|21:3|1:6|2:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|2:6|1:3|6:6|1:3|8:1
5:D|1:7|64:6|10:3|1:4|10:8|6:C|1:4|1:3|2:4|1:3|1:4|1:3|3:4|6:C|10:8|20:3|1:6|2:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|2:6|1:3|2:6|1:3|2:6|1:3|5:6|8:1
6:D|63:6|12:3|10:8|1:4|6:C|1:4|1:3|2:4|1:3|2:4|1:A|6:C|11:8|1:6|20:3|1:6|2:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|2:6|1:3|10:6|1:3|7:1
7:D|61:6|13:3|11:8|1:A|18:C|11:8|1:4|19:3|1:6|3:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|2:6|1:3|3:6|1:3|8:6|7:1
8:D|59:6|1:3|1:2|2:3|1:2|9:3|1:4|11:8|17:C|12:8|1:6|17:3|1:6|2:3|1:6|1:3|1:6|2:3|1:6|1:3|1:6|1:3|2:6|1:3|2:6|1:3|1:6|1:3|9:6|1:2|6:1
9:D|57:6|1:3|1:2|1:3|1:2|12:3|12:8|1:A|14:C|13:8|24:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|2:6|1:3|5:6|1:3|6:6|1:3|6:1
10:D|55:6|1:3|1:2|3:3|1:2|11:3|1:4|13:8|1:A|10:C|14:8|21:3|1:6|2:3|1:6|2:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|2:6|1:3|11:6|1:2|5:1
11:D|1:7|52:6|1:3|1:2|2:3|1:2|14:3|15:8|2:A|4:C|1:A|15:8|1:4|23:3|1:6|2:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|2:6|1:3|2:6|1:3|9:6|1:3|5:1
12:D|1:7|50:6|2:3|1:2|1:3|1:2|1:3|1:2|2:3|1:2|11:3|36:8|23:3|1:6|2:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|2:6|1:3|2:6|1:3|10:6|1:3|5:1
13:D|1:2|47:6|2:3|1:2|1:3|1:2|1:3|1:2|2:3|1:2|13:3|1:4|34:8|1:6|21:3|1:6|3:3|1:6|3:3|1:6|1:3|1:6|1:3|2:6|1:3|1:6|1:3|4:6|1:3|8:6|1:2|4:1
12:D|1:9|2:1|1:3|44:6|1:3|2:2|1:3|1:2|1:3|1:2|1:3|1:2|16:3|1:4|32:8|25:3|1:6|2:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|4:6|1:3|12:6|1:3|4:1
12:D|1:3|3:1|1:2|1:3|40:6|1:3|2:2|1:3|2:2|1:3|1:2|1:3|1:2|2:3|1:2|15:3|1:4|30:8|27:3|1:6|2:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|3:6|1:3|10:6|1:3|4:1
12:D|6:1|1:3|37:6|2:3|2:2|1:3|2:2|1:3|1:2|1:3|1:2|2:3|1:2|2:3|1:2|14:3|1:4|28:8|24:3|1:6|2:3|1:6|1:3|1:6|2:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|16:6|1:2|3:1
11:D|1:9|8:1|1:2|1:3|32:6|2:3|6:2|1:3|1:2|1:3|1:2|2:3|1:2|1:3|1:2|18:3|25:8|1:4|32:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|2:6|1:3|1:6|1:3|2:6|1:3|9:6|1:2|3:1
11:D|1:7|10:1|1:2|2:3|26:6|2:3|6:2|1:3|3:2|1:3|1:2|1:3|1:2|23:3|1:4|22:8|29:3|1:6|2:3|1:6|2:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|2:6|1:3|2:6|1:3|1:6|1:3|8:6|1:3|3:1
11:D|1:3|13:1|1:2|2:3|20:6|2:3|11:2|1:3|2:2|1:3|1:2|1:3|1:2|1:3|1:2|22:3|1:4|18:8|1:4|31:3|1:6|2:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|2:6|1:3|16:6|3:1
11:D|1:2|16:1|2:2|3:3|9:6|4:3|17:2|1:3|1:2|1:3|1:2|4:3|1:2|23:3|13:8|1:4|31:3|1:6|3:3|1:6|2:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|2:6|1:3|1:6|1:3|13:6|3:1
11:D|23:1|1:2|1:1|1:2|1:1|1:2|1:1|20:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|29:3|6:4|37:3|1:6|2:3|1:6|2:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|2:6|1:3|2:6|1:3|11:6|1:3|2:1
10:D|1:9|19:1|1:2|2:1|1:2|1:1|1:2|1:1|1:2|1:1|2:2|1:1|22:2|1:3|1:2|2:3|1:2|2:3|1:2|71:3|1:6|2:3|1:6|2:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|2:6|1:3|13:6|1:3|2:1
10:D|1:7|21:1|1:2|1:1|1:2|1:1|1:2|1:1|2:2|1:1|1:2|1:1|15:2|1:3|2:2|1:3|2:2|1:3|1:2|1:3|1:2|1:3|1:2|74:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|3:6|1:3|4:6|1:3|10:6|1:3|2:1
10:D|1:6|24:1|1:2|1:1|1:2|1:1|2:2|1:1|18:2|1:3|2:2|1:3|1:2|1:3|1:2|78:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|2:6|1:3|4:6|1:3|13:6|2:1
10:D|1:3|20:1|1:2|2:1|1:2|1:1|1:2|1:1|2:2|1:1|20:2|1:3|2:2|1:3|1:2|2:3|1:2|2:3|1:2|71:3|1:6|4:3|1:6|1:3|1:6|1:3|1:6|1:3|2:6|1:3|1:6|1:3|14:6|1:3|1:2|1:1
10:D|11:1|1:3|6:7|1:3|1:1|1:3|6:7|2:6|13:7|1:3|7:7|2:2|1:3|1:2|1:3|1:2|1:3|3:7|1:9|3:7|1:2|9:3|1:6|1:7|5:9|1:7|5:3|1:6|2:7|1:9|1:7|1:9|1:7|1:9|2:7|4:3|1:7|2:9|1:7|3:9|1:7|1:9|1:7|4:3|1:6|6:9|1:7|1:6|4:3|12:9|1:7|3:9|1:7|2:6|1:3|1:6|1:7|6:9|8:6|1:2|1:1
10:D|11:1|6:9|1:B|1:3|1:1|1:7|6:9|1:7|13:9|1:B|1:3|1:B|6:9|5:2|1:3|1:6|7:9|8:3|1:6|3:9|1:7|1:6|3:7|2:9|1:6|3:3|10:9|3:3|1:6|9:9|1:7|2:3|1:6|1:9|1:B|1:9|2:7|1:6|1:7|1:6|1:9|1:B|1:7|2:3|1:6|1:B|15:9|1:7|1:3|1:6|1:9|1:B|1:9|2:7|1:6|2:7|1:9|1:B|1:9|6:6|1:3|1:1
9:D|1:9|11:1|1:9|1:3|3:1|1:2|1:B|2:1|1:9|1:7|4:1|1:9|1:6|1:B|1:2|10:1|1:3|1:9|1:6|1:9|4:1|1:7|1:9|1:3|2:2|1:3|1:2|1:3|1:7|1:9|4:1|1:9|1:7|7:3|1:7|1:B|1:7|8:1|1:6|1:B|1:6|2:3|1:9|1:6|6:1|1:3|1:B|3:3|1:7|1:9|7:1|1:9|1:6|1:3|1:6|2:9|1:2|7:1|1:3|1:9|1:7|1:6|1:7|1:9|14:1|1:B|1:7|1:6|2:9|1:2|7:1|1:2|2:9|5:6|1:3|1:1
9:D|1:9|10:1|1:2|1:B|4:1|1:6|1:9|2:1|1:9|1:3|3:1|1:2|1:B|1:3|1:B|11:1|1:7|1:9|1:7|1:9|4:1|1:9|1:7|1:2|1:3|2:2|1:3|1:2|1:9|1:6|4:1|1:9|1:6|6:3|1:6|1:9|1:3|10:1|1:6|1:9|2:3|1:9|1:3|6:1|1:3|1:B|3:3|1:9|1:6|6:1|1:2|1:B|1:3|1:6|1:9|1:6|10:1|1:3|1:9|1:6|1:9|1:7|13:1|1:2|1:B|1:6|1:9|1:7|10:1|1:2|1:B|1:7|4:6|1:3|1:1
9:D|1:9|10:1|1:6|1:9|4:1|1:7|1:9|1:1|1:2|1:B|1:2|3:1|1:6|1:9|1:6|1:9|11:1|1:9|1:7|1:9|1:6|4:1|1:9|1:6|2:2|1:3|2:2|1:3|1:9|1:3|3:1|1:3|1:B|1:2|6:3|1:9|1:6|5:1|1:3|1:2|4:1|1:2|1:B|1:3|1:6|1:9|7:1|1:3|1:B|2:3|1:7|1:9|7:1|1:6|1:9|1:3|1:9|1:7|5:1|2:3|5:1|1:9|1:7|1:9|1:6|13:1|1:6|3:9|5:1|2:3|5:1|2:9|4:6|1:3|1:1
9:D|1:7|10:1|1:7|1:9|4:1|1:9|1:6|1:1|1:6|1:9|4:1|1:7|2:9|1:7|4:1|1:7|7:9|1:6|1:9|1:3|3:1|1:2|1:B|1:2|1:3|2:2|1:3|1:2|1:6|1:B|4:1|1:6|1:9|6:3|1:7|1:9|4:1|1:3|1:9|1:B|1:9|1:2|4:1|1:B|1:6|1:7|1:9|7:1|1:3|1:B|2:3|1:9|1:7|7:1|1:7|1:9|1:7|1:9|1:2|4:1|1:9|2:B|1:6|4:1|1:9|1:7|1:B|3:7|1:6|1:7|4:1|1:3|1:7|1:6|2:7|2:9|1:B|1:3|4:1|1:9|2:B|1:7|4:1|1:7|1:9|4:6|1:3|1:1
9:D|1:7|10:1|1:9|1:6|4:1|1:B|1:3|1:1|2:7|4:1|1:9|1:6|1:9|1:6|4:1|1:B|8:6|1:B|4:1|1:6|1:9|2:2|1:3|2:2|1:3|1:7|1:9|4:1|2:7|6:3|1:9|1:6|4:1|1:9|1:7|1:3|1:9|1:7|4:1|1:B|1:6|1:9|1:7|7:1|1:3|1:B|1:3|1:7|1:9|1:2|7:1|1:9|1:7|1:9|1:7|4:1|1:7|1:9|1:6|1:7|1:9|4:1|2:9|1:7|5:9|4:1|1:7|7:9|4:1|1:7|1:9|1:6|1:7|1:9|4:1|1:7|1:9|5:6|1:1
9:D|1:7|10:1|1:B|1:3|3:1|1:2|1:B|1:1|1:2|1:9|1:6|4:1|1:9|1:3|1:B|1:2|3:1|1:3|1:9|7:2|1:7|1:9|4:1|2:7|5:2|1:3|1:9|1:7|4:1|1:9|1:7|5:3|1:6|1:9|4:1|1:6|1:9|2:3|1:9|1:6|4:1|1:9|1:7|1:9|1:6|7:1|1:3|1:B|1:3|1:9|1:7|8:1|1:9|1:7|1:B|1:3|3:1|1:2|1:B|1:6|1:3|2:9|4:1|2:9|3:3|1:6|1:9|1:7|4:1|1:9|1:7|1:3|1:6|1:3|1:6|1:9|1:6|4:1|1:9|1:7|1:6|1:7|1:9|4:1|1:6|1:9|5:6|1:1
9:D|1:6|9:1|1:3|1:B|4:1|1:6|1:9|2:3|1:9|1:3|3:1|1:3|1:B|1:3|1:9|4:1|1:7|1:9|6:6|1:2|2:7|4:1|1:9|1:6|2:2|1:3|1:2|1:3|1:2|1:9|1:6|4:1|1:B|6:3|1:9|1:7|4:1|2:9|2:3|1:9|1:3|4:1|1:B|1:6|1:B|1:2|3:1|1:2|3:1|1:3|1:B|1:6|1:B|1:2|3:1|1:3|3:1|1:3|1:9|1:7|1:9|4:1|1:6|1:9|2:3|1:9|1:7|4:1|1:9|1:7|4:3|1:9|1:6|4:1|1:B|2:6|1:3|2:6|1:B|1:2|3:1|1:3|1:9|2:6|1:7|1:9|4:1|1:7|1:9|5:6|1:1
9:D|1:3|9:1|1:6|1:9|4:1|1:7|4:B|4:1|1:6|1:9|1:7|1:9|4:1|2:9|5:B|1:9|1:2|1:9|1:6|4:1|1:B|1:6|4:2|1:3|1:2|1:B|1:2|3:1|1:3|1:9|6:3|1:9|1:6|4:1|1:9|1:6|2:3|1:B|1:2|3:1|1:3|1:B|1:6|1:9|4:1|1:6|3:1|1:2|1:B|1:9|1:7|3:1|1:6|1:2|3:1|1:6|2:9|1:7|4:1|2:9|2:3|1:9|1:6|4:1|1:9|1:7|3:3|1:6|1:B|1:2|3:1|1:3|1:9|1:3|1:6|1:3|1:6|1:7|1:9|4:1|1:7|1:9|1:6|1:3|1:9|1:7|4:1|1:9|1:7|5:6|1:1
9:D|1:3|9:1|1:9|1:7|13:1|2:7|1:9|1:7|10:1|1:7|1:9|1:2|1:B|1:2|3:1|1:3|1:9|2:2|1:3|3:2|1:6|1:9|4:1|1:6|1:9|1:2|5:3|1:B|1:2|3:1|1:3|1:B|1:2|1:3|1:6|1:9|4:1|1:6|1:9|1:7|1:9|4:1|1:9|4:1|2:B|1:2|3:1|1:9|4:1|3:9|1:6|4:1|1:9|1:7|2:3|1:B|1:3|3:1|1:2|1:B|1:6|3:3|1:7|1:9|4:1|1:7|1:9|2:6|1:3|1:6|1:9|1:7|4:1|2:9|1:3|1:6|1:9|1:6|4:1|1:9|1:7|5:6|1:2
9:D|1:3|9:1|1:9|1:6|13:1|1:9|1:6|1:9|1:3|10:1|1:9|1:7|1:6|1:9|4:1|1:6|1:9|4:2|1:3|1:2|1:7|1:9|4:1|1:9|1:7|5:3|1:6|1:9|4:1|1:6|1:9|2:3|1:7|1:9|4:1|1:7|2:9|1:7|4:1|1:B|4:1|1:B|1:9|3:1|1:6|1:7|4:1|1:9|1:7|1:B|1:2|3:1|1:2|1:B|2:3|1:6|1:B|4:1|1:6|1:9|4:3|2:9|4:1|2:9|1:6|1:3|1:6|1:3|1:9|1:6|4:1|1:B|1:7|1:6|1:3|1:B|1:3|3:1|1:2|1:B|6:6|1:2
9:D|1:3|8:1|1:2|1:B|1:2|13:1|1:B|1:6|1:B|1:2|10:1|1:9|1:6|1:7|1:9|4:1|2:7|1:2|1:3|1:2|1:3|1:2|1:3|1:9|1:7|4:1|1:9|1:6|5:3|1:7|1:9|4:1|2:7|2:3|1:9|1:7|4:1|1:9|1:7|1:9|1:3|3:1|1:3|1:B|4:1|1:B|1:3|3:1|1:9|1:6|4:1|1:B|1:7|1:9|4:1|1:6|1:9|2:3|1:7|1:9|4:1|1:7|1:9|4:3|1:9|1:7|4:1|1:9|1:7|1:3|1:6|1:3|1:6|1:B|1:2|3:1|1:3|1:B|1:3|1:6|1:7|1:9|4:1|1:6|1:9|6:6|1:2
9:D|1:3|8:1|1:3|1:9|4:1|1:3|1:7|1:6|2:7|4:1|1:3|1:9|1:6|1:9|4:1|1:3|1:7|1:6|2:7|1:6|1:7|1:B|1:2|1:9|1:7|4:1|1:9|1:6|6:2|1:9|1:3|4:1|1:B|6:3|1:9|1:7|4:1|1:9|1:7|2:3|1:9|1:6|4:1|1:B|1:6|1:B|4:1|1:7|1:B|4:1|1:9|3:1|1:3|1:B|1:3|3:1|1:3|1:9|1:7|1:9|4:1|1:7|1:9|2:3|1:9|1:7|4:1|1:9|1:7|2:3|2:6|1:9|1:3|3:1|1:2|1:B|2:6|1:3|1:6|1:7|1:9|4:1|1:6|1:9|2:6|1:7|1:9|4:1|1:7|1:9|6:6|1:2
9:D|1:3|8:1|1:7|1:9|4:1|2:9|2:7|1:9|4:1|1:6|1:9|2:7|4:1|2:9|6:7|1:2|1:9|1:6|4:1|1:B|3:2|1:3|2:2|1:3|1:B|1:2|3:1|1:6|1:9|6:3|1:9|1:3|4:1|1:B|1:6|2:3|1:B|1:2|3:1|1:3|1:9|1:7|1:9|4:1|1:9|1:B|4:1|1:6|3:1|1:9|1:B|4:1|1:7|2:9|1:7|4:1|1:9|1:7|2:3|1:9|1:6|4:1|1:B|1:7|3:3|1:6|1:B|1:2|3:1|1:6|1:9|2:3|1:6|1:3|2:9|4:1|1:7|1:9|1:6|1:3|1:9|1:7|4:1|1:9|1:7|6:6|1:2
9:D|1:3|8:1|1:9|1:7|4:1|1:9|1:3|1:1|1:6|1:9|4:1|2:7|1:9|1:6|4:1|1:B|1:6|7:2|1:B|1:2|3:1|1:3|1:9|4:2|1:3|1:2|1:6|1:9|4:1|1:7|1:9|5:3|1:2|1:B|1:2|3:1|1:3|1:B|2:3|1:7|1:9|4:1|1:7|3:9|4:1|1:9|1:B|7:1|1:2|1:B|1:9|4:1|1:9|1:7|1:9|1:6|4:1|1:B|1:7|1:3|1:6|1:B|4:1|1:3|1:9|4:3|1:7|1:9|4:1|1:7|1:9|1:3|1:6|1:3|1:6|1:9|1:7|4:1|1:9|1:7|2:6|1:9|1:3|4:1|1:B|7:6|1:1
9:D|1:7|8:1|1:9|1:3|3:1|1:2|1:B|1:2|1:1|1:9|1:7|4:1|1:9|1:6|1:9|1:3|3:1|1:3|1:B|7:2|1:6|1:9|4:1|1:7|1:9|1:2|1:3|3:2|1:3|1:7|1:9|4:1|1:9|1:7|1:2|4:3|1:6|1:B|4:1|1:3|1:9|2:3|1:9|1:6|4:1|1:9|1:7|1:9|1:6|4:1|1:B|1:9|1:2|6:1|1:7|1:B|1:7|4:1|1:9|1:7|1:9|1:6|4:1|1:B|1:6|1:3|2:9|4:1|1:7|1:9|4:3|1:9|1:7|4:1|1:9|1:7|1:6|1:3|1:6|1:3|1:9|1:7|4:1|1:9|1:7|1:3|1:7|1:9|1:2|3:1|1:6|1:9|7:6|1:1
9:D|1:7|7:1|1:2|1:B|4:1|1:6|1:9|2:1|1:9|1:6|4:1|1:B|1:3|1:B|4:1|1:6|1:9|7:2|1:7|1:9|4:1|2:9|5:6|1:3|1:9|1:6|4:1|1:9|1:7|5:6|1:7|1:B|4:1|1:6|1:9|1:3|1:6|1:B|1:2|3:1|1:2|1:B|1:6|1:B|1:3|3:1|1:6|1:9|1:B|6:1|1:2|1:B|1:9|1:6|3:1|1:2|1:B|1:3|1:B|1:3|3:1|1:3|1:9|1:3|1:6|1:9|1:6|4:1|1:9|1:7|4:3|1:9|1:6|4:1|1:B|2:6|1:3|1:6|1:3|1:9|1:6|4:1|1:B|1:7|1:6|1:9|1:7|4:1|2:9|7:6|1:1
9:D|1:7|7:1|1:6|1:9|4:1|2:7|2:2|1:B|4:1|1:3|1:9|1:6|1:9|4:1|1:7|3:B|1:9|3:B|2:9|1:7|4:1|1:9|6:B|2:9|1:6|3:1|1:3|3:B|1:9|3:B|1:9|1:B|4:1|1:3|3:9|1:7|4:1|1:7|1:9|1:6|1:B|4:1|1:7|1:9|1:B|6:1|1:7|1:9|1:B|1:2|3:1|1:6|1:9|1:3|1:B|1:3|4:1|4:9|4:1|1:6|1:9|5:3|1:B|1:3|3:1|1:3|1:B|2:3|1:6|1:3|1:6|1:9|1:6|4:1|4:9|4:1|1:2|1:B|8:6|1:1
9:D|1:7|7:1|2:7|4:1|1:9|1:6|1:1|1:3|1:9|4:1|1:7|1:9|2:7|4:1|7:3|1:9|1:7|1:9|1:3|10:1|1:9|1:7|1:B|11:1|1:9|1:6|1:B|5:1|1:6|1:7|1:6|4:1|1:2|1:B|1:6|1:7|1:9|4:1|1:9|1:7|1:B|5:1|1:2|1:9|1:7|1:9|4:1|1:7|1:9|1:3|1:9|1:6|4:1|1:2|1:7|1:6|5:1|2:9|3:3|2:6|1:B|4:1|1:6|1:9|1:3|1:6|1:3|2:6|1:9|1:7|4:1|1:2|2:7|5:1|2:9|7:6|1:3|1:1
9:D|1:9|7:1|1:9|1:6|4:1|1:B|1:3|1:1|1:7|1:9|4:1|1:9|1:7|1:9|1:6|11:1|1:9|1:7|1:B|11:1|1:9|1:7|1:9|10:1|1:2|1:B|1:3|1:9|1:6|11:1|2:9|1:3|1:9|1:7|4:1|1:9|1:6|1:B|1:2|4:1|1:7|1:9|1:7|1:9|4:1|1:9|1:7|1:3|2:9|11:1|1:7|1:9|5:3|1:7|1:9|4:1|1:7|1:9|1:6|1:3|1:6|1:3|1:6|1:7|1:9|11:1|1:6|1:9|8:6|1:3|1:1
9:D|1:9|7:1|1:9|1:3|3:1|1:2|1:B|2:1|1:9|1:7|4:1|1:9|1:3|1:B|1:3|10:1|1:2|1:B|1:6|1:9|10:1|1:2|1:B|1:9|1:7|10:1|1:6|1:9|1:3|1:6|1:9|1:3|8:1|1:2|2:9|2:3|1:9|1:6|3:1|1:2|1:B|1:3|1:B|1:3|4:1|1:9|1:7|1:9|1:7|4:1|1:B|1:6|1:3|1:6|1:9|1:6|9:1|1:7|1:9|1:6|4:3|1:6|1:9|1:7|4:1|1:9|1:7|1:3|1:6|2:3|2:6|1:9|1:7|9:1|1:7|1:9|1:7|8:6|1:3|1:1
10:D|6:1|1:3|1:B|5:7|1:9|2:1|1:9|2:7|1:6|2:7|1:B|1:3|1:B|1:7|1:6|2:7|1:6|3:7|1:6|3:7|3:9|1:7|1:6|3:7|1:6|3:7|1:6|4:9|3:7|1:6|3:7|1:6|2:7|2:9|1:2|1:3|2:9|1:7|1:3|1:2|2:1|1:3|1:6|1:7|1:B|1:7|3:3|1:B|5:7|1:9|1:2|1:B|2:7|1:6|2:7|1:9|1:3|1:9|5:7|1:B|3:3|1:7|1:9|1:7|1:6|1:2|2:1|1:2|1:3|1:7|2:9|2:6|5:3|2:9|3:7|1:6|1:B|1:6|2:3|2:6|1:3|2:6|1:B|1:9|1:6|1:3|3:1|1:3|1:7|2:9|10:6|1:3|1:1
10:D|6:1|1:3|6:9|1:6|1:1|1:2|6:9|1:7|1:6|14:9|1:7|12:9|1:7|13:9|1:7|3:3|1:6|2:9|4:B|2:9|4:3|1:6|6:9|1:7|1:3|6:9|1:7|1:3|7:9|4:3|1:6|2:9|4:B|2:9|1:7|8:3|7:9|1:6|1:3|1:6|1:3|1:6|1:3|3:6|2:9|4:B|2:9|1:7|11:6|1:2|1:1
10:D|1:3|22:1|1:2|1:1|1:2|1:1|24:2|1:3|1:2|1:3|1:2|1:3|1:2|2:3|1:2|1:3|1:2|1:3|1:2|8:3|1:2|63:3|1:6|2:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|2:6|1:3|12:6|1:2|1:1
10:D|1:3|21:1|1:2|1:1|1:2|1:1|1:2|1:1|1:2|1:1|25:2|1:3|1:2|1:3|1:2|76:3|1:6|2:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|4:6|1:3|13:6|2:1
10:D|1:7|22:1|1:2|1:1|1:2|1:1|1:2|1:1|1:2|1:1|3:2|1:1|15:2|1:3|2:2|1:3|1:2|2:3|1:2|4:3|1:2|67:3|1:6|2:3|1:6|2:3|1:6|2:3|1:6|1:3|1:6|1:3|3:6|1:3|16:6|1:3|2:1
10:D|1:9|23:1|1:2|1:1|1:2|1:1|1:2|1:1|1:2|1:1|14:2|1:3|5:2|1:3|2:2|1:3|1:2|3:3|1:2|8:3|2:6|1:7|1:6|3:7|1:6|1:7|3:6|53:3|1:6|2:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|2:6|1:3|1:6|1:3|13:6|1:3|2:1
10:D|1:9|20:1|1:2|1:1|1:2|1:1|1:2|1:1|1:2|1:1|3:2|1:1|15:2|1:3|5:2|1:3|1:2|1:3|1:2|1:3|1:2|5:3|1:6|17:7|2:6|47:3|1:6|2:3|1:6|2:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|2:6|1:3|2:6|1:3|11:6|1:3|2:1
11:D|21:1|1:2|1:1|1:2|1:1|1:2|1:1|2:2|1:1|20:2|1:3|1:2|1:3|2:2|2:3|1:2|2:3|1:2|2:6|22:7|1:6|47:3|1:6|2:3|1:6|2:3|1:6|1:3|1:6|1:3|2:6|1:3|16:6|1:2|2:1
11:D|1:3|21:1|1:2|1:1|1:2|1:1|1:2|1:1|2:2|1:1|15:2|1:3|2:2|1:3|3:2|1:3|1:2|1:3|1:2|2:3|1:6|27:7|1:6|44:3|1:6|2:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|3:6|1:3|1:6|1:3|13:6|3:1
11:D|1:7|19:1|1:2|2:1|1:2|1:1|1:2|1:1|1:2|1:1|22:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:6|30:7|41:3|1:6|3:3|1:6|3:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|5:6|1:3|9:6|1:3|3:1
11:D|1:9|23:1|1:2|1:1|1:2|1:1|2:2|1:1|17:2|1:3|3:2|1:3|1:2|1:3|1:2|1:6|33:7|1:6|41:3|1:6|2:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|4:6|1:3|13:6|1:3|3:1
12:D|18:1|1:2|3:1|1:2|1:1|1:2|1:1|2:2|1:1|17:2|1:3|2:2|1:3|3:2|1:3|1:6|35:7|1:6|39:3|1:6|2:3|1:6|2:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|2:6|1:3|11:6|1:2|3:1
12:D|1:3|19:1|1:2|2:1|1:2|1:1|1:2|1:1|21:2|1:3|2:2|2:3|39:7|36:3|1:6|3:3|1:6|2:3|1:6|1:3|1:6|1:3|1:6|1:3|3:6|1:3|2:6|1:3|12:6|4:1
12:D|1:7|21:1|1:2|1:1|1:2|1:1|1:2|1:1|1:2|1:1|19:2|1:3|2:2|41:7|38:3|1:6|2:3|1:6|2:3|1:6|1:3|1:6|1:3|1:6|1:3|2:6|1:3|4:6|1:3|8:6|1:3|4:1
12:D|1:9|17:1|1:2|3:1|2:2|1:1|1:2|1:1|3:2|1:1|16:2|1:3|2:2|1:3|17:7|9:5|17:7|39:3|1:6|2:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|2:6|1:3|12:6|1:2|4:1
13:D|1:2|19:1|1:2|1:1|1:2|1:1|1:2|1:1|1:2|1:1|21:2|15:7|15:5|15:7|25:3|1:5|1:8|1:5|1:6|5:3|1:6|2:3|1:6|2:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|2:6|1:3|2:6|1:3|10:6|5:1
13:D|1:6|18:1|1:2|1:1|1:2|1:1|1:2|1:1|1:2|1:1|1:2|1:1|18:2|1:3|1:6|13:7|19:5|13:7|1:6|20:3|11:5|1:6|3:3|1:6|2:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|3:6|1:3|10:6|1:3|5:1
13:D|1:9|18:1|1:2|2:1|1:2|1:1|1:2|1:1|21:2|1:3|12:7|23:5|12:7|1:6|16:3|1:6|15:5|2:6|2:3|1:6|3:3|1:6|1:3|1:6|1:3|1:6|1:3|2:6|1:3|4:6|1:3|7:6|1:2|5:1
14:D|16:1|1:2|2:1|1:2|2:1|1:2|1:1|3:2|1:1|17:2|1:3|12:7|25:5|12:7|15:3|1:8|18:5|1:3|1:6|2:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|3:6|1:3|10:6|1:3|6:1
14:D|1:6|17:1|1:2|1:1|1:2|1:1|1:2|1:1|1:2|1:1|18:2|1:3|1:6|11:7|27:5|11:7|1:6|13:3|21:5|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|2:6|1:3|8:6|1:3|6:1
14:D|1:9|18:1|1:2|1:1|1:2|1:1|1:2|1:1|1:2|1:1|17:2|1:3|11:7|29:5|11:7|12:3|23:5|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|3:6|1:3|2:6|1:3|9:6|7:1
15:D|1:2|14:1|1:2|3:1|1:2|1:1|1:2|1:1|3:2|1:1|16:2|1:6|10:7|31:5|10:7|1:6|10:3|10:5|6:A|9:5|1:6|2:3|1:6|1:3|1:6|1:3|1:6|1:3|2:6|1:3|4:6|1:3|5:6|1:3|7:1
15:D|1:7|15:1|1:2|1:1|1:2|1:1|1:2|1:1|1:2|1:1|3:2|1:1|14:2|1:3|10:7|33:5|10:7|9:3|1:6|7:5|1:4|10:A|8:5|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|4:6|1:3|6:6|1:3|1:6|1:2|7:1
16:D|16:1|1:2|1:1|1:2|1:1|1:2|1:1|2:2|1:1|4:2|2:6|6:7|2:3|2:2|1:6|10:7|33:5|10:7|1:6|8:3|7:5|13:A|7:5|2:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|2:6|1:3|6:6|1:3|8:1
16:D|1:6|16:1|1:2|1:1|1:2|1:1|1:2|1:1|2:2|1:1|1:2|1:6|5:7|1:9|5:7|1:6|1:2|10:7|35:5|10:7|7:3|1:6|6:5|5:A|1:8|1:A|3:8|5:A|6:5|1:8|1:3|1:6|1:3|1:6|1:3|3:6|1:3|10:6|1:2|7:1|1:2
16:D|1:9|15:1|1:2|1:1|1:2|1:1|1:2|1:1|1:2|1:1|1:2|1:3|4:7|2:8|1:5|1:8|1:5|2:8|13:7|37:5|9:7|6:3|1:6|6:5|5:A|1:8|1:9|1:7|1:9|1:7|2:9|1:8|4:A|6:5|1:3|1:6|1:3|1:6|1:3|1:6|1:3|2:6|1:3|1:6|1:3|2:6|1:3|3:6|1:3|8:1|1:7
17:D|1:3|12:1|1:2|2:1|1:2|1:1|1:2|1:1|1:2|1:1|1:2|1:3|3:7|1:8|9:5|1:8|11:7|37:5|9:7|1:6|5:3|1:6|6:5|3:A|1:8|1:9|7:7|1:9|1:8|4:A|5:5|1:8|1:3|1:6|1:3|1:6|1:3|1:6|1:3|2:6|1:3|2:6|1:3|1:6|1:3|2:6|1:2|8:1|1:D
17:D|1:9|16:1|1:2|1:1|1:2|1:1|2:2|3:7|3:5|1:4|5:C|1:4|3:5|10:7|37:5|9:7|1:6|5:3|6:5|4:A|1:9|5:7|1:9|3:7|1:9|1:8|3:A|6:5|1:3|1:6|1:3|1:6|1:3|2:6|1:3|8:6|1:3|8:1|1:7|1:D
18:D|1:2|13:1|1:2|2:1|1:2|1:1|1:2|1:1|3:7|2:5|1:4|9:C|1:4|2:5|8:7|39:5|9:7|5:3|6:5|3:A|1:8|1:9|2:7|1:8|4:4|1:9|2:7|1:9|3:A|6:5|1:6|1:3|1:6|1:3|1:6|1:3|2:6|1:3|1:6|1:3|5:6|1:2|8:1|2:D
18:D|1:9|12:1|1:2|2:1|1:2|1:1|1:2|1:1|1:3|1:7|1:9|2:5|1:4|11:C|1:4|2:5|1:7|1:9|5:7|39:5|9:7|5:3|6:5|3:A|1:9|2:7|1:8|5:4|1:5|1:9|2:7|4:A|5:5|1:3|1:6|1:3|1:6|1:3|1:6|1:3|2:6|1:3|2:6|1:3|2:6|1:3|8:1|1:7|2:D
19:D|1:2|10:1|1:2|3:1|2:2|1:1|1:2|2:7|1:8|1:5|1:4|6:C|1:A|1:8|5:C|1:4|1:5|1:8|6:7|39:5|9:7|1:6|4:3|6:5|3:A|3:7|1:5|6:4|3:7|1:8|3:A|5:5|1:6|1:3|1:6|1:3|3:6|1:3|7:6|1:2|8:1|3:D
19:D|1:9|11:1|1:2|2:1|1:2|1:1|2:2|2:7|2:5|5:C|2:A|1:9|2:A|5:C|2:5|6:7|39:5|9:7|1:6|4:3|5:5|1:4|3:A|1:7|1:9|1:7|7:4|2:7|1:8|4:A|5:5|1:6|1:3|1:6|1:3|1:6|1:3|2:6|1:3|2:6|1:3|2:6|1:3|8:1|1:7|3:D
20:D|1:6|11:1|1:2|2:1|1:2|1:1|1:6|2:7|1:5|1:4|4:C|1:A|1:C|4:D|1:A|4:C|2:5|5:7|41:5|8:7|1:6|4:3|6:5|3:A|3:7|1:8|5:4|1:5|1:9|2:7|4:A|5:5|2:6|1:3|1:6|1:3|1:6|1:3|3:6|1:3|2:6|1:3|8:1|1:2|4:D
20:D|1:9|10:1|1:2|2:1|1:2|1:1|1:2|1:6|1:7|1:8|1:5|1:4|3:C|1:A|1:C|5:D|1:9|1:A|3:C|1:4|1:5|1:8|1:9|3:7|38:5|2:8|1:A|2:7|1:9|5:7|1:6|4:3|6:5|3:A|1:8|2:7|1:9|1:5|4:4|1:9|3:7|3:A|6:5|1:6|1:3|1:6|1:3|1:6|1:3|2:6|1:3|4:6|1:2|8:1|1:7|4:D
21:D|1:7|11:1|1:2|2:1|1:2|2:7|1:8|1:5|4:C|1:A|7:D|1:A|4:C|1:5|1:8|4:7|35:5|1:8|10:A|3:7|1:6|4:3|1:8|5:5|4:A|3:7|1:9|1:7|1:8|1:A|3:7|1:9|1:8|3:A|6:5|1:6|1:3|1:6|1:3|2:6|1:3|2:6|1:3|2:6|1:3|8:1|1:3|5:D
22:D|1:2|12:1|1:2|1:1|2:7|1:8|1:4|1:5|3:C|1:A|7:D|1:A|4:C|1:5|1:8|4:7|33:5|1:8|14:A|1:9|1:6|5:3|6:5|4:A|4:7|1:9|4:7|1:8|4:A|5:5|1:8|1:3|1:6|1:3|1:6|1:3|2:6|1:3|2:6|2:3|9:1|1:9|5:D
22:D|1:9|10:1|1:2|1:1|1:2|1:1|1:6|1:7|1:8|1:5|1:4|3:C|1:A|1:C|5:D|1:C|1:A|3:C|1:4|1:5|1:8|1:9|4:7|31:5|17:A|1:7|5:3|6:5|4:A|1:8|1:9|5:7|1:9|1:8|4:A|6:5|2:6|1:3|1:6|1:3|1:6|1:3|2:6|1:3|2:6|1:2|8:1|1:6|6:D
23:D|1:3|10:1|1:2|1:1|1:2|1:6|1:7|1:8|1:5|1:4|3:C|2:A|5:D|2:A|3:C|1:4|1:5|1:8|5:7|30:5|20:A|4:3|7:5|6:A|1:8|1:7|1:9|1:8|5:A|7:5|1:6|1:3|1:6|1:3|1:6|1:3|2:6|1:3|2:6|1:3|9:1|7:D
24:D|1:2|10:1|1:2|1:1|1:3|2:7|2:5|4:C|2:A|2:C|1:9|2:A|4:C|2:5|6:7|29:5|21:A|1:7|4:3|7:5|13:A|7:5|1:8|1:3|1:6|1:3|1:6|1:3|1:6|1:3|3:6|1:3|9:1|1:9|7:D
24:D|1:9|11:1|1:2|1:1|1:7|1:9|1:8|1:5|1:4|5:C|3:A|5:C|1:4|1:5|1:8|6:7|28:5|23:A|1:7|3:3|8:5|11:A|7:5|1:8|1:3|1:6|1:3|1:6|1:3|1:6|1:3|2:6|2:3|9:1|1:3|8:D
25:D|1:6|10:1|1:2|1:1|1:6|1:7|1:9|3:5|11:C|1:4|2:5|2:7|1:9|5:7|26:5|1:8|9:A|1:8|1:5|1:4|1:5|1:4|10:A|4:3|9:5|7:A|9:5|1:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|1:2|8:1|1:2|9:D
26:D|1:2|10:1|2:2|2:7|1:8|2:5|1:4|9:C|3:5|1:8|8:7|26:5|9:A|8:5|8:A|1:7|3:3|1:6|23:5|1:6|2:3|1:6|1:3|1:6|1:3|1:6|1:3|2:6|1:2|9:1|1:9|9:D
26:D|1:9|11:1|1:2|1:3|2:7|1:8|2:5|1:4|7:C|1:4|2:5|1:8|9:7|25:5|1:8|7:A|1:4|10:5|8:A|5:3|21:5|1:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|1:6|1:3|1:2|9:1|1:7|10:D
27:D|1:9|11:1|1:2|1:3|3:7|4:5|3:4|4:5|12:7|24:5|1:8|7:A|12:5|7:A|1:6|4:3|1:6|19:5|1:6|2:3|1:6|2:3|1:6|1:3|1:6|1:3|1:6|1:3|9:1|1:3|11:D
28:D|1:6|11:1|1:2|1:3|2:7|1:9|2:8|5:5|2:8|2:7|1:9|10:7|24:5|7:A|13:5|7:A|1:7|6:3|1:6|16:5|2:3|1:6|2:3|1:6|1:3|1:6|1:3|1:6|2:3|9:1|1:2|12:D
29:D|1:3|11:1|1:2|1:3|2:7|1:9|10:7|2:3|10:7|23:5|7:A|14:5|6:A|1:7|8:3|1:8|12:5|5:3|1:6|2:3|1:6|1:3|1:6|2:3|9:1|1:2|1:9|12:D
30:D|1:2|10:1|3:2|1:3|5:7|1:9|3:7|1:3|3:2|1:6|10:7|22:5|7:A|14:5|6:A|1:7|11:3|1:6|1:8|2:5|2:8|3:6|3:3|1:6|3:3|1:6|2:3|1:6|2:3|10:1|1:9|13:D
30:D|1:9|1:2|10:1|5:2|5:3|6:2|1:3|4:7|3:A|4:7|20:5|1:8|7:A|14:5|7:A|24:3|1:6|1:3|1:6|2:3|1:6|2:3|10:1|1:9|14:D
31:D|1:9|11:1|16:2|1:6|1:7|3:C|1:A|3:C|3:7|20:5|7:A|14:5|6:A|1:7|25:3|1:6|2:3|1:6|2:3|10:1|1:7|15:D
32:D|1:9|11:1|14:2|2:3|1:C|1:A|5:8|1:A|1:C|3:7|19:5|7:A|13:5|1:4|6:A|1:7|23:3|1:6|3:3|1:6|1:3|1:2|10:1|1:7|16:D
33:D|1:9|11:1|14:2|1:C|1:A|7:8|2:C|3:7|18:5|1:8|6:A|1:8|12:5|7:A|1:6|24:3|1:6|1:3|1:6|1:3|1:2|10:1|1:7|16:D|1:9
34:D|1:9|12:1|10:2|1:3|1:8|1:C|9:8|1:C|1:9|4:7|16:5|1:8|7:A|11:5|1:4|7:A|1:6|22:3|1:6|4:3|11:1|1:7|16:D|2:9
35:D|1:9|12:1|8:2|1:3|1:2|1:C|1:A|9:8|1:A|1:C|6:7|14:5|1:8|8:A|10:5|8:A|25:3|1:6|1:3|11:1|1:7|17:D|2:9
36:D|1:9|12:1|9:2|1:C|10:8|1:A|1:C|9:7|9:5|4:7|8:A|7:5|1:8|8:A|1:6|26:3|11:1|1:7|17:D|3:9
37:D|1:9|12:1|8:2|1:C|1:A|9:8|1:A|1:C|22:7|12:A|1:8|11:A|25:3|1:2|11:1|1:7|17:D|4:9
38:D|1:9|1:2|12:1|6:2|1:A|1:C|9:8|1:C|1:A|23:7|22:A|25:3|12:1|1:9|17:D|1:B|4:9
39:D|1:9|1:3|12:1|3:2|1:3|1:2|1:3|1:C|9:8|1:C|24:7|21:A|1:6|23:3|1:2|11:1|1:2|1:9|18:D|5:9
41:D|1:3|13:1|4:2|1:A|1:C|7:8|1:C|1:A|26:7|18:A|1:6|23:3|12:1|1:2|1:9|18:D|6:9
1:B|41:D|1:7|13:1|4:2|2:C|1:A|3:8|2:C|1:A|1:6|27:7|16:A|1:6|22:3|1:2|12:1|1:3|19:D|7:9
1:9|42:D|1:9|1:2|13:1|3:2|1:8|5:C|1:8|2:3|1:6|27:7|13:A|1:7|22:3|1:2|13:1|1:7|19:D|1:B|7:9
2:9|43:D|1:3|14:1|3:2|2:3|1:2|2:3|1:2|2:3|1:2|1:6|23:7|1:6|2:3|1:6|1:7|7:A|2:7|22:3|1:2|13:1|1:2|1:9|19:D|1:B|8:9
3:9|43:D|1:7|15:1|2:2|1:3|1:2|1:3|1:2|2:3|1:2|4:3|1:6|17:7|1:6|9:3|4:6|23:3|1:2|14:1|1:6|21:D|9:9
4:9|43:D|1:9|1:3|15:1|1:2|1:3|1:2|1:3|1:2|9:3|2:6|1:7|1:6|6:7|3:6|37:3|1:2|14:1|1:2|1:9|21:D|10:9
5:9|44:D|1:7|16:1|2:2|3:3|1:2|54:3|16:1|1:6|22:D|11:9
6:9|45:D|1:3|17:1|1:2|53:3|1:2|16:1|1:3|1:9|22:D|12:9
6:9|1:B|45:D|1:9|1:3|18:1|2:2|46:3|1:2|18:1|1:7|23:D|13:9
7:9|1:B|46:D|1:7|20:1|2:2|39:3|2:2|19:1|1:7|24:D|14:9
8:9|1:B|47:D|1:7|1:2|21:1|2:2|31:3|2:2|21:1|1:6|25:D|14:9|1:B
9:9|1:B|48:D|1:7|1:2|25:1|2:2|1:3|1:2|17:3|3:2|24:1|1:7|26:D|14:9|2:B
10:9|1:B|49:D|1:9|1:3|32:1|1:2|1:1|1:2|1:1|1:2|31:1|1:2|1:7|27:D|14:9|3:B
12:9|50:D|1:9|1:6|64:1|1:3|1:9|28:D|14:9|4:B
13:9|52:D|1:7|1:3|58:1|1:2|1:7|1:9|29:D|14:9|5:B
14:9|53:D|1:9|1:7|1:2|52:1|1:2|1:6|1:9|31:D|14:9|6:B
15:9|55:D|1:9|1:7|1:3|46:1|1:2|1:7|1:9|33:D|14:9|7:B
1:B|15:9|58:D|1:9|1:7|1:3|38:1|1:3|1:6|1:9|36:D|14:9|8:B
2:B|15:9|1:B|60:D|2:9|1:7|1:3|28:1|1:2|1:6|1:7|1:9|38:D|1:B|14:9|9:B
3:B|16:9|65:D|2:9|2:7|3:3|10:1|3:3|3:7|1:9|1:B|42:D|15:9|10:B
4:B|16:9|130:D|15:9|11:B
5:B|16:9|127:D|1:B|15:9|12:B
7:B|16:9|124:D|16:9|13:B
8:B|16:9|122:D|16:9|14:B
9:B|16:9|1:B|118:D|17:9|15:B
10:B|17:9|116:D|17:9|16:B
11:B|18:9|112:D|18:9|17:B
12:B|18:9|1:B|108:D|1:B|17:9|19:B
14:B|18:9|106:D|18:9|20:B
15:B|19:9|102:D|19:9|21:B
17:B|19:9|98:D|19:9|23:B
18:B|20:9|94:D|20:9|24:B
19:B|21:9|90:D|20:9|26:B
21:B|21:9|85:D|1:B|21:9|27:B
22:B|22:9|1:B|80:D|1:B|21:9|29:B
24:B|23:9|75:D|1:B|23:9|30:B
26:B|23:9|1:B|70:D|24:9|32:B
28:B|24:9|1:B|64:D|25:9|34:B
29:B|27:9|1:B|56:D|1:B|26:9|36:B
31:B|28:9|2:B|48:D|1:B|29:9|37:B
33:B|32:9|39:D|2:B|31:9|39:B
35:B|35:9|2:B|26:D|1:B|35:9|42:B
38:B|94:9|44:B
]] }
  },
  boot_cingular_anim_8 = {
    w = 176, h = 220,
    pal = {
    rgbm(1.0000, 1.0000, 1.0000, 1.00), -- 1
    rgbm(1.0000, 1.0000, 0.9686, 1.00), -- 2
    rgbm(1.0000, 0.9686, 0.9686, 1.00), -- 3
    rgbm(1.0000, 0.9686, 0.9373, 1.00), -- 4
    rgbm(1.0000, 0.9686, 0.9020, 1.00), -- 5
    rgbm(0.9686, 0.9961, 0.9961, 1.00), -- 6
    rgbm(1.0000, 0.9373, 0.9020, 1.00), -- 7
    rgbm(1.0000, 0.9373, 0.8706, 1.00), -- 8
    rgbm(1.0000, 0.9020, 0.8314, 1.00), -- 9
    rgbm(0.9686, 0.9098, 0.8941, 1.00), -- A
    rgbm(0.9686, 0.8980, 0.8078, 1.00), -- B
    rgbm(0.9686, 0.8706, 0.7608, 1.00), -- C
    rgbm(0.8275, 0.8706, 0.9020, 1.00), -- D
    rgbm(0.9608, 0.8275, 0.6941, 1.00), -- E
    rgbm(0.5569, 0.5843, 0.6314, 1.00), -- F
    },
    rle = { [[
38:E|1:C|1:E|20:C|1:B|1:C|1:B|1:C|1:B|1:C|6:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|7:B|1:C|1:B|1:C|1:B|2:C|1:B|17:C|1:E|1:C|1:E|1:C|40:E
37:E|1:C|1:E|2:C|1:E|14:C|1:9|1:C|1:9|1:C|1:B|1:C|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|25:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:C|1:9|2:C|1:9|16:C|1:E|1:C|1:E|1:C|1:E|1:C|37:E
34:E|1:C|1:E|1:C|1:E|1:C|1:E|11:C|1:9|1:C|1:9|1:C|1:9|1:C|1:B|1:C|6:B|3:9|1:B|2:9|3:B|1:9|1:B|1:9|1:B|2:9|1:B|2:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|2:9|1:B|4:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|3:B|1:9|1:B|1:C|1:9|1:C|1:9|1:C|1:9|13:C|1:E|1:C|1:E|1:C|37:E
33:E|1:C|1:E|11:C|1:9|3:C|1:9|1:C|1:9|2:C|1:9|2:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|2:9|1:B|1:9|1:B|2:9|1:B|6:9|1:B|1:9|1:B|1:9|1:B|3:9|1:B|1:9|1:B|3:9|1:B|2:9|1:B|2:9|1:B|2:9|1:B|2:9|1:B|1:9|1:B|2:9|2:B|1:C|1:9|2:C|1:9|12:C|1:E|2:C|1:E|1:C|35:E
30:E|1:C|1:E|1:C|1:E|2:C|1:E|11:C|1:9|2:C|1:9|1:C|6:B|1:9|1:B|1:9|1:B|2:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|8:9|1:B|3:9|1:B|1:8|2:9|1:8|1:B|1:9|1:B|1:8|1:B|7:9|1:B|2:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|2:B|1:C|1:9|2:C|1:9|15:C|1:E|1:C|34:E
29:E|1:C|1:E|14:C|1:9|1:C|1:B|1:C|2:9|2:B|2:9|1:B|1:9|2:B|1:9|2:B|4:9|1:B|1:9|1:B|11:9|1:8|1:9|1:8|1:9|1:8|1:9|1:8|2:9|1:8|1:9|1:8|1:9|1:8|9:9|1:8|5:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|2:9|3:B|1:9|2:C|1:9|1:C|1:9|12:C|1:E|2:C|32:E
27:E|1:C|1:E|2:C|1:E|11:C|1:9|2:C|1:9|1:C|1:B|1:9|2:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|2:9|1:B|7:9|1:B|1:8|1:9|1:8|1:B|1:8|1:9|1:8|1:B|1:8|1:9|1:8|1:B|1:8|1:9|1:8|1:9|2:8|1:9|1:8|3:9|1:8|1:B|1:8|1:9|1:8|3:9|1:B|1:8|2:9|1:B|1:8|4:9|1:B|3:9|1:B|1:9|2:B|1:9|1:B|1:9|2:B|1:9|1:C|1:B|1:C|1:9|13:C|1:E|1:C|1:E|1:C|29:E
26:E|1:C|1:E|1:C|1:E|12:C|1:9|1:C|2:9|3:B|1:9|1:B|3:9|1:B|3:9|1:B|2:9|1:B|1:9|1:B|1:8|1:B|1:8|1:B|1:8|1:9|1:8|1:9|1:8|1:9|1:8|1:9|9:8|1:9|3:8|1:9|8:8|2:9|1:8|1:9|1:8|1:9|1:8|1:9|1:8|1:B|1:9|1:8|1:B|3:9|1:B|1:9|1:B|1:9|1:B|2:9|1:B|1:9|1:B|1:9|2:B|1:C|1:9|2:C|1:9|13:C|1:E|1:C|29:E
24:E|1:C|1:E|2:C|1:E|10:C|1:9|1:C|1:9|1:C|1:9|1:C|1:B|1:9|3:B|5:9|1:B|1:8|3:9|1:B|1:8|1:9|1:8|1:9|1:8|1:9|5:8|1:9|31:8|1:9|3:8|2:9|1:8|1:9|1:B|1:8|3:9|1:B|1:9|1:B|1:9|1:B|1:9|2:B|1:9|1:B|1:9|1:B|1:9|1:B|1:C|1:9|1:C|1:9|12:C|1:E|2:C|26:E
23:E|1:C|1:E|1:C|1:E|11:C|1:9|2:C|1:B|1:9|2:B|1:9|2:B|1:9|1:B|1:9|1:B|1:9|1:B|6:9|1:8|1:9|1:8|1:9|1:8|1:9|4:8|1:9|36:8|1:9|2:8|2:9|1:8|7:9|1:B|1:9|2:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:C|1:9|2:C|1:9|9:C|1:E|1:C|1:E|1:C|26:E
23:E|11:C|1:9|1:C|1:9|2:C|3:B|1:9|2:B|1:9|1:B|1:9|1:B|1:9|1:B|3:9|1:B|1:8|2:9|1:8|2:9|1:8|1:B|49:8|1:9|1:8|1:B|1:8|2:9|1:B|1:8|3:9|1:B|1:9|1:B|1:9|2:B|1:9|1:B|1:9|2:B|1:C|1:9|1:C|1:9|9:C|1:E|1:C|1:E|1:C|25:E
21:E|3:C|1:E|12:C|3:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|7:9|22:8|1:7|1:8|1:7|1:8|1:7|1:8|1:7|1:8|1:7|1:8|1:7|1:8|1:7|1:8|1:7|1:8|1:7|1:8|1:7|1:8|1:7|19:8|1:9|1:8|7:9|1:B|3:9|2:B|1:9|1:B|1:9|1:C|1:9|2:C|1:9|10:C|1:E|2:C|23:E
19:E|1:C|1:E|11:C|1:9|1:C|1:9|1:C|1:9|1:B|1:9|1:B|1:9|1:B|2:9|1:B|1:9|1:B|1:9|1:B|1:8|2:9|1:8|1:B|2:8|1:9|11:8|1:7|2:8|1:7|1:8|1:7|1:8|1:7|1:8|1:7|1:8|1:7|1:8|1:7|1:8|1:7|1:8|4:7|1:8|1:7|1:8|1:7|1:8|1:7|1:8|1:7|1:8|1:7|1:8|1:7|1:8|1:7|1:8|1:7|14:8|1:9|1:8|3:9|1:B|1:8|1:9|1:B|1:8|1:B|1:9|2:B|1:9|1:B|3:9|2:C|1:9|11:C|1:E|1:C|22:E
18:E|1:C|1:E|14:C|1:B|1:9|1:B|1:9|3:B|2:9|1:B|5:9|1:8|1:B|1:8|1:9|1:8|1:9|11:8|1:7|2:8|1:7|1:8|1:7|2:8|1:7|1:8|9:7|1:5|2:7|1:8|10:7|1:8|1:7|1:8|1:7|2:8|1:7|11:8|1:9|3:8|1:9|1:8|1:9|1:8|1:B|3:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|2:C|1:B|12:C|1:E|1:C|20:E
17:E|1:C|1:E|10:C|1:9|1:C|1:9|1:B|1:9|3:B|2:9|1:B|1:9|1:B|4:9|1:B|1:8|1:9|2:8|1:9|10:8|1:7|1:8|1:7|1:8|3:7|1:8|7:7|1:5|3:7|1:5|2:7|1:5|2:7|1:5|2:7|1:5|2:7|1:5|3:7|1:5|7:7|1:8|2:7|1:8|1:7|16:8|4:9|1:B|1:9|1:B|1:9|1:B|2:9|1:B|1:9|2:B|1:C|1:9|10:C|1:E|1:C|1:E|1:C|19:E
16:E|1:C|1:E|1:C|1:E|10:C|1:B|1:C|2:B|1:9|2:B|1:9|1:B|1:9|1:B|1:9|1:B|2:9|1:8|1:9|1:8|1:9|9:8|1:7|1:8|1:7|1:8|1:7|1:8|2:7|1:8|5:7|1:5|2:7|1:5|2:7|1:5|1:7|1:5|2:7|1:5|2:7|1:5|2:7|1:5|1:7|1:5|2:7|1:5|1:7|1:5|2:7|1:5|2:7|1:5|2:7|1:5|6:7|1:8|1:7|10:8|1:9|1:8|1:9|1:8|1:B|1:8|3:9|1:B|1:9|4:B|1:9|1:B|1:9|1:B|1:C|1:9|1:C|1:9|7:C|1:E|2:C|1:E|1:C|17:E
14:E|2:C|1:E|9:C|1:9|1:C|1:9|1:C|2:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:8|2:9|1:8|1:B|11:8|1:7|1:8|9:7|1:5|1:7|1:5|1:7|1:5|2:7|1:5|4:7|1:5|2:7|2:5|1:4|1:5|2:7|1:4|1:5|1:7|1:5|1:7|1:5|1:7|1:5|1:7|2:5|2:7|1:5|2:7|1:5|10:7|1:8|1:7|12:8|1:9|1:8|5:9|1:B|1:9|2:B|1:9|2:B|1:9|1:C|1:B|10:C|1:E|1:C|1:E|1:C|16:E
14:E|1:C|1:E|9:C|1:9|2:C|1:B|1:9|1:B|2:9|2:B|1:9|1:B|1:9|1:B|1:8|2:9|12:8|1:7|1:8|2:7|1:8|3:7|1:5|2:7|1:5|4:7|1:5|2:7|1:4|1:7|1:4|1:7|2:4|1:7|2:4|1:7|1:4|1:5|1:4|1:7|2:4|1:7|2:4|1:5|2:4|1:7|1:4|1:7|1:4|1:7|1:4|1:7|2:5|2:7|2:5|2:7|1:5|7:7|1:8|1:7|9:8|1:9|3:8|1:B|1:8|1:B|2:9|1:B|2:9|1:B|1:9|2:B|1:9|1:C|1:9|9:C|1:E|1:C|1:E|1:C|15:E
12:E|1:C|1:E|9:C|1:9|2:C|1:9|3:B|1:9|1:B|1:9|1:B|1:9|1:B|2:9|1:8|1:B|1:8|1:9|1:8|1:9|8:8|1:7|1:8|9:7|1:5|2:7|1:5|2:7|1:4|1:5|1:7|1:4|1:7|1:4|1:5|1:4|1:7|1:4|1:7|1:4|1:7|2:4|1:7|2:4|1:7|1:4|1:5|1:7|2:4|1:5|1:7|2:4|1:5|1:7|1:4|1:5|1:4|1:7|1:4|1:7|1:4|2:7|1:5|2:7|1:5|7:7|1:8|1:7|1:8|1:7|9:8|1:9|1:8|1:B|1:8|1:9|1:B|1:8|1:B|1:9|4:B|2:9|1:C|1:9|1:C|1:9|7:C|1:E|1:C|1:E|1:C|14:E
11:E|1:C|1:E|1:C|1:E|9:C|2:9|1:B|1:9|3:B|1:9|1:B|1:9|1:B|1:8|1:B|1:8|1:9|1:8|1:9|8:8|1:7|1:8|7:7|1:5|1:7|1:5|1:7|1:5|1:7|1:5|1:7|1:4|1:5|1:4|1:7|2:4|2:5|26:4|1:7|1:4|1:7|1:4|1:5|1:4|1:7|1:4|5:7|1:5|1:7|1:5|7:7|1:8|1:7|9:8|1:9|1:8|1:B|1:8|2:9|1:B|1:9|3:B|1:9|1:B|1:9|1:C|1:9|9:C|1:E|1:C|1:E|1:C|13:E
10:E|1:C|1:E|1:C|1:E|7:C|1:9|1:C|1:9|1:C|1:B|1:9|1:B|3:9|1:B|1:8|1:B|2:9|1:8|1:9|1:8|1:9|7:8|1:7|1:8|3:7|1:8|2:7|1:5|1:7|1:5|3:7|1:4|1:7|3:4|1:5|1:4|1:7|27:4|1:7|6:4|1:5|1:4|1:7|1:4|1:7|2:4|1:5|1:7|1:4|11:7|1:8|1:7|1:8|1:7|7:8|1:9|1:8|4:9|1:B|1:9|1:B|1:9|1:B|1:9|2:B|1:9|1:C|1:9|8:C|1:E|1:C|1:E|1:C|12:E
11:E|11:C|1:B|1:C|1:9|1:B|1:9|2:B|1:9|1:B|1:9|1:B|1:8|1:B|1:8|1:9|9:8|1:7|1:8|1:7|1:8|3:7|1:5|4:7|1:5|1:4|1:7|1:4|1:5|1:4|1:7|1:4|1:5|2:4|1:7|38:4|1:7|1:4|1:7|2:4|1:7|1:5|3:7|1:5|1:7|1:5|4:7|1:8|1:7|8:8|1:9|1:8|1:9|1:8|4:9|1:B|2:9|1:B|1:9|2:B|1:9|1:C|1:9|8:C|1:E|2:C|12:E
8:E|1:C|1:E|1:C|1:E|7:C|1:9|1:C|1:9|1:B|1:9|1:B|1:9|1:B|2:9|1:B|1:8|2:9|2:8|1:9|2:8|1:9|4:8|1:7|1:8|6:7|1:5|3:7|1:5|1:7|2:4|1:7|1:4|1:7|50:4|1:5|1:4|1:7|2:4|5:7|1:5|5:7|1:8|1:7|9:8|1:B|1:8|1:9|1:B|1:8|1:B|1:9|1:B|1:9|2:B|1:C|2:B|1:C|1:9|8:C|1:E|1:C|1:E|1:C|9:E
7:E|1:C|1:E|9:C|1:9|1:C|3:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|2:9|1:8|1:9|7:8|1:7|1:8|5:7|1:5|3:7|1:4|1:7|2:4|1:7|1:4|1:7|25:4|1:3|2:4|1:3|27:4|1:7|1:4|1:5|1:4|1:7|1:5|1:7|1:5|1:7|1:5|4:7|1:8|1:7|6:8|1:9|1:8|6:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|10:C|1:E|1:C|10:E
6:E|1:C|1:E|4:C|1:E|3:C|1:9|2:C|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:8|2:9|1:8|1:B|7:8|1:7|1:8|5:7|1:5|2:7|1:5|1:7|1:4|1:5|1:4|1:7|1:4|1:7|19:4|1:3|1:4|1:3|2:4|1:3|3:4|1:3|2:4|1:3|1:4|1:3|2:4|1:3|2:4|1:3|19:4|1:5|1:4|1:5|1:4|1:7|1:5|8:7|1:8|1:7|6:8|1:9|1:8|1:9|1:8|1:B|1:8|1:B|1:9|4:B|2:9|1:C|1:B|1:C|1:9|8:C|1:E|1:C|9:E
5:E|1:C|1:E|8:C|1:9|2:C|1:9|1:B|1:9|3:B|1:9|1:B|4:9|1:8|1:9|8:8|5:7|1:5|3:7|1:5|1:7|2:4|1:7|16:4|1:3|2:4|1:3|2:4|1:3|1:4|1:3|1:4|2:3|1:4|3:3|1:4|4:3|1:4|3:3|1:4|1:3|3:4|1:3|2:4|1:3|16:4|1:7|1:4|1:7|1:4|1:5|1:7|1:5|1:7|1:5|5:7|1:8|1:7|7:8|5:9|1:B|1:9|1:B|3:9|1:C|1:9|1:C|1:9|8:C|1:E|2:C|7:E
4:E|1:C|1:E|1:C|1:E|8:C|3:B|1:9|1:B|2:9|1:B|3:9|1:B|1:9|1:8|1:B|6:8|1:7|1:8|1:7|1:8|2:7|1:5|3:7|1:5|1:7|2:4|1:7|15:4|1:3|1:4|1:3|1:4|1:3|2:4|2:3|1:4|1:3|1:4|1:2|1:3|1:4|1:2|1:3|1:4|1:2|1:3|1:4|1:3|1:4|1:2|2:3|1:4|1:2|5:3|1:4|1:3|2:4|1:3|2:4|1:3|10:4|1:7|2:4|1:7|1:4|1:7|1:4|1:5|1:7|1:4|2:7|1:5|3:7|1:8|1:7|1:8|1:7|6:8|1:9|1:8|1:B|2:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|2:C|1:9|8:C|1:E|1:C|7:E
3:E|1:C|1:E|9:C|1:9|1:C|2:9|3:B|1:9|1:B|1:9|1:B|2:9|8:8|1:7|1:8|4:7|1:5|2:7|1:5|1:4|1:7|3:4|1:7|12:4|1:3|2:4|1:3|1:4|1:3|1:4|1:3|1:4|2:3|1:2|1:3|2:2|2:3|1:4|2:3|1:4|2:3|1:2|1:3|1:2|2:3|1:4|1:2|2:3|1:4|1:3|1:4|1:2|1:4|1:3|1:4|3:3|1:4|1:3|3:4|1:3|1:2|12:4|1:7|1:4|1:5|1:4|1:7|1:5|1:7|1:5|3:7|1:8|1:7|1:8|1:7|8:8|3:9|1:B|2:9|1:B|1:9|1:B|1:9|1:B|1:C|1:9|9:C|1:E|1:C|5:E
2:E|1:C|1:E|1:C|1:E|6:C|1:9|2:C|1:9|1:C|1:B|1:9|1:B|1:9|1:B|2:9|1:8|1:B|8:8|1:7|1:8|3:7|1:5|2:7|1:5|1:7|1:4|1:5|1:4|1:7|12:4|1:3|3:4|1:3|1:4|2:3|1:4|1:2|2:3|2:2|1:3|1:4|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|3:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|4:3|1:2|1:4|1:3|1:4|1:2|4:3|2:4|1:1|1:4|1:3|12:4|1:7|1:4|1:5|1:4|1:5|1:7|1:5|5:7|1:8|1:7|7:8|1:9|1:B|1:8|2:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:C|1:9|7:C|1:E|1:C|1:E|1:C|4:E
1:E|1:C|1:E|1:C|1:E|8:C|1:9|2:B|1:9|1:B|2:9|1:B|1:8|1:B|3:9|1:8|1:9|5:8|1:7|1:8|5:7|1:5|1:7|1:4|1:7|1:4|1:5|13:4|1:3|2:4|1:3|1:4|2:3|1:2|1:4|3:3|1:4|1:2|2:3|1:2|8:3|1:2|2:3|1:2|6:3|1:2|2:3|1:2|1:3|1:2|1:3|1:4|1:2|1:3|1:4|1:3|1:4|1:2|1:4|2:3|3:4|1:3|13:4|1:5|1:4|1:7|1:4|1:7|1:5|1:7|1:5|3:7|1:8|1:7|6:8|1:9|1:8|4:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:C|1:9|7:C|1:E|1:C|1:E|1:C|3:E
1:E|1:C|1:E|7:C|1:9|1:C|1:9|1:C|2:B|1:9|1:B|1:9|1:B|2:9|1:8|1:9|1:8|1:9|6:8|1:7|1:8|3:7|1:5|1:7|1:5|1:7|1:4|1:5|1:4|1:5|10:4|1:3|1:4|1:3|1:4|3:3|1:4|1:2|3:3|1:2|1:3|1:2|1:3|1:2|2:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|2:2|1:3|2:2|1:3|1:2|1:3|2:2|1:3|1:2|2:3|1:2|4:3|1:2|1:3|1:2|1:3|1:2|3:3|1:2|1:4|3:3|1:4|1:3|1:4|1:3|11:4|1:5|1:4|1:7|1:4|1:7|1:5|6:7|1:8|1:7|6:8|1:9|1:B|1:8|3:9|1:B|1:9|2:B|1:9|1:B|1:C|1:9|7:C|1:E|1:C|4:E
1:C|1:E|9:C|1:B|1:C|1:9|2:B|2:9|1:B|1:8|1:B|2:9|7:8|1:7|1:8|3:7|2:5|1:7|1:4|1:7|1:5|1:4|1:7|11:4|1:3|2:4|2:3|1:4|1:2|1:4|3:3|1:2|6:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|7:3|1:2|1:4|1:3|2:4|1:2|1:4|2:3|2:4|1:3|11:4|1:5|1:4|1:7|1:4|1:7|1:5|1:7|1:5|3:7|1:8|1:7|4:8|1:9|2:8|4:9|1:B|1:9|3:B|1:9|1:B|1:C|1:9|7:C|1:E|2:C|2:E
1:E|7:C|1:9|1:C|1:9|1:C|1:B|2:9|1:B|1:9|1:B|1:9|1:B|1:8|1:9|1:8|1:9|5:8|1:7|1:8|7:7|1:5|1:7|1:4|1:7|10:4|1:3|2:4|2:3|1:4|4:3|1:2|3:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|2:3|1:2|1:3|1:2|3:3|1:2|1:4|1:3|1:4|1:3|1:4|1:3|9:4|1:7|1:4|2:7|1:4|2:5|4:7|1:8|1:7|7:8|1:9|1:8|1:B|2:9|1:B|1:9|3:B|1:9|2:C|1:9|7:C|1:E|1:C|2:E
10:C|1:9|1:B|2:9|1:B|1:9|1:B|2:9|3:8|1:9|4:8|1:7|1:8|8:7|1:4|1:7|12:4|1:3|2:4|1:3|1:4|1:2|4:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|3:2|1:3|3:2|1:3|3:2|1:3|3:2|1:3|2:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|5:3|1:2|2:3|1:4|3:3|2:4|1:3|8:4|1:5|2:4|1:7|1:5|1:7|1:5|1:7|1:5|3:7|1:8|1:7|6:8|1:9|1:8|3:9|1:B|1:9|3:B|2:9|1:C|1:9|7:C|1:E|1:C|1:E
7:C|1:9|1:C|1:9|1:B|1:9|1:B|1:9|2:B|1:9|1:B|1:8|1:9|1:8|1:9|6:8|1:7|2:8|2:7|2:5|1:7|1:4|1:5|5:4|1:3|5:4|1:3|1:4|2:3|1:4|1:2|1:4|1:1|1:2|1:3|1:2|2:3|1:2|1:3|1:2|3:3|1:2|1:3|1:2|1:3|6:2|1:1|1:2|1:3|1:1|1:2|1:3|1:2|1:1|1:2|1:3|1:2|1:1|1:2|1:3|1:2|1:3|1:2|1:3|4:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|2:2|1:3|1:2|2:3|1:2|2:3|1:4|1:2|1:3|3:4|1:3|9:4|1:5|2:4|1:5|7:7|1:8|1:7|6:8|1:9|1:8|1:B|2:9|1:B|1:9|3:B|1:9|2:C|1:9|7:C|1:E|1:C
9:C|2:B|1:9|1:B|1:9|1:B|4:9|5:8|1:5|1:8|1:7|1:8|2:7|1:5|2:7|1:4|1:7|1:4|1:7|11:4|1:3|1:4|1:3|1:4|1:2|2:3|2:4|3:3|1:2|2:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|2:2|1:3|1:2|1:1|1:3|1:2|2:3|1:2|2:3|1:2|1:1|3:3|6:1|1:2|2:1|1:2|1:3|1:1|5:2|1:3|2:2|1:3|1:2|1:3|1:2|2:3|1:2|2:3|1:2|1:3|1:4|1:3|1:4|2:3|2:4|1:3|10:4|1:7|2:4|1:7|1:5|5:7|7:8|1:B|1:8|5:9|1:B|1:9|1:B|2:9|9:C|1:E
5:C|1:9|1:C|1:9|2:B|1:9|1:B|1:9|1:B|2:9|1:B|7:8|1:7|1:8|3:7|1:5|1:7|1:5|1:7|1:5|1:4|1:7|9:4|1:3|1:4|1:3|1:4|2:3|1:4|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|3:3|1:2|1:1|1:3|1:2|1:3|1:2|1:1|1:3|3:1|1:2|1:3|1:1|2:3|2:2|1:1|1:2|1:1|1:2|1:1|1:2|1:1|1:2|1:1|1:3|1:2|1:1|2:3|1:2|1:1|1:3|1:2|1:3|1:1|4:2|1:3|1:2|1:3|1:2|1:3|2:2|1:3|1:2|2:3|1:4|1:2|3:3|1:4|2:3|1:4|1:3|8:4|1:7|2:4|1:7|1:5|1:7|1:5|4:7|1:8|1:7|6:8|1:9|1:8|1:B|2:9|1:B|1:9|2:B|1:9|1:C|1:B|1:C|1:9|7:C
6:C|1:B|1:C|3:B|1:9|1:B|1:9|1:B|1:9|1:8|2:9|5:8|1:7|1:8|5:7|1:4|1:7|1:4|1:7|9:4|1:3|1:4|1:3|3:4|1:3|1:2|5:3|1:2|4:3|1:2|2:3|2:1|1:2|1:3|1:1|1:2|1:3|2:2|2:3|1:1|1:2|1:1|1:2|1:1|1:2|1:1|1:2|1:1|1:2|1:1|1:2|3:1|1:2|1:1|1:2|1:1|1:2|1:1|1:3|1:2|1:1|1:3|2:2|1:1|1:3|1:1|1:3|1:2|1:1|2:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|2:3|1:2|1:3|1:4|1:2|1:4|2:3|1:4|1:3|1:4|1:3|7:4|1:5|2:4|1:7|1:5|1:7|1:5|2:7|1:8|1:7|4:8|1:9|1:8|1:9|2:8|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:C|1:9|8:C
3:C|1:9|1:C|1:9|1:C|2:B|2:9|1:B|1:9|1:B|1:8|2:9|5:8|1:7|2:8|2:7|1:5|1:7|3:5|1:4|1:5|8:4|1:3|2:4|1:3|1:4|3:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|3:2|2:3|1:1|1:2|1:3|1:1|1:2|1:1|1:2|2:1|1:2|1:1|1:3|1:1|1:2|3:1|1:2|1:1|1:3|1:1|1:2|1:1|1:2|1:1|1:2|1:1|1:3|1:1|1:2|2:1|1:2|1:1|3:3|3:2|1:1|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:4|1:2|2:3|1:2|2:3|1:2|2:3|1:2|1:4|1:3|10:4|1:7|1:4|1:7|1:4|3:7|1:5|2:7|1:8|1:7|6:8|2:9|1:8|1:B|1:9|3:B|1:9|2:B|2:C|1:9|5:C
2:C|1:9|2:C|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|3:9|7:8|3:7|1:5|3:7|1:4|1:5|9:4|1:3|1:4|2:3|1:4|1:3|1:4|1:2|4:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:4|1:2|1:3|1:1|1:3|1:1|1:3|1:2|1:1|1:2|1:1|1:2|1:1|1:2|1:1|1:2|2:1|1:2|2:1|1:2|3:1|1:2|1:1|1:2|2:1|1:3|4:1|1:2|2:1|1:2|1:1|1:2|1:1|1:2|2:1|1:2|1:1|1:3|1:2|1:1|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|2:3|1:2|2:3|1:4|3:3|2:4|1:3|7:4|1:7|1:5|1:4|1:5|4:7|1:8|1:7|7:8|1:B|1:8|1:B|2:9|1:B|1:9|1:B|1:9|1:B|1:9|6:C
4:C|1:9|1:B|1:9|1:B|1:9|1:B|2:9|1:8|2:9|5:8|1:7|1:8|5:7|1:5|1:7|2:4|1:5|2:3|6:4|1:3|1:4|1:3|1:4|1:2|2:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|2:2|1:3|1:1|1:2|1:1|1:3|1:2|1:1|1:2|1:1|1:3|1:1|1:2|1:1|1:3|3:1|1:3|3:1|1:3|2:1|1:2|5:1|1:3|1:1|1:2|1:3|1:2|2:1|1:3|2:1|1:2|1:1|1:2|1:1|1:2|1:1|1:2|1:1|1:2|1:1|1:3|2:1|1:3|1:1|2:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|2:3|1:2|2:3|2:4|1:3|1:4|1:3|9:4|1:7|1:5|1:7|1:5|1:7|1:5|2:7|1:8|1:7|5:8|1:9|1:8|1:B|1:8|1:9|1:B|1:9|1:B|1:9|2:B|1:C|1:B|5:C
2:C|1:9|1:C|1:B|1:9|1:B|1:9|1:B|1:9|1:B|3:9|7:8|3:7|1:5|1:7|2:5|2:4|1:7|7:4|1:3|1:4|1:3|1:4|1:2|3:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|2:2|2:1|1:2|1:1|1:3|1:4|1:2|1:1|1:2|1:1|1:2|4:1|1:2|2:1|1:2|2:1|1:2|19:1|1:2|2:1|1:3|2:1|1:2|2:1|1:2|2:1|1:2|1:1|1:2|1:1|1:3|1:1|1:3|1:1|5:2|1:3|1:2|1:3|1:2|2:3|1:2|2:3|1:2|1:3|1:4|1:3|1:4|1:3|9:4|8:7|5:8|1:9|1:8|3:9|1:B|1:9|1:B|1:9|2:B|2:C|1:9|3:C
1:C|1:9|1:C|1:B|1:9|1:B|3:9|1:B|1:8|1:9|1:8|1:9|7:8|2:7|1:5|1:7|1:5|1:4|1:5|11:4|4:3|1:2|1:3|1:2|2:3|1:2|1:3|1:2|1:3|2:2|2:1|1:2|1:1|1:3|1:2|2:1|1:3|7:1|1:3|2:1|1:2|8:1|1:2|3:1|1:2|7:1|1:2|6:1|1:2|3:1|1:2|4:1|1:3|1:1|1:2|1:1|3:2|1:3|1:1|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|2:3|1:2|4:3|1:4|1:3|8:4|1:5|2:4|2:7|1:5|3:7|1:8|1:7|6:8|1:9|1:8|1:B|1:9|1:B|1:9|4:B|1:9|4:C
2:C|2:B|1:9|2:B|1:9|1:B|4:9|5:8|1:7|1:8|2:7|1:5|2:7|1:4|1:7|1:4|1:5|7:4|1:3|1:4|1:3|1:4|2:2|4:3|2:2|1:3|1:2|1:3|1:2|2:3|1:2|1:3|1:1|1:3|1:2|1:1|1:2|1:1|1:2|3:1|1:2|4:1|1:2|26:1|1:2|3:1|1:3|1:1|1:2|7:1|1:2|1:1|1:2|1:1|1:3|1:1|2:2|1:1|1:2|1:3|2:2|1:3|1:2|1:3|1:2|2:3|1:4|1:3|1:4|1:2|1:3|1:4|1:3|8:4|1:7|1:4|3:7|1:5|3:7|5:8|1:9|1:8|4:9|5:B|2:C|1:9|2:C
1:C|2:B|1:9|1:B|2:9|1:B|1:8|1:9|1:8|1:9|5:8|6:7|2:5|1:7|9:4|1:3|1:4|4:3|1:2|1:3|1:2|1:3|1:2|1:3|4:2|1:3|1:2|1:3|1:1|1:2|1:3|2:1|1:2|1:3|1:2|2:1|1:3|11:1|1:2|3:1|1:2|3:1|1:2|3:1|1:2|3:1|1:2|3:1|1:2|3:1|1:2|7:1|1:3|4:1|1:2|1:1|1:2|1:1|1:2|1:1|1:2|1:3|1:1|1:2|1:3|2:2|1:3|1:2|1:3|1:2|2:3|1:2|2:3|1:4|1:3|1:4|1:3|6:4|1:7|1:4|1:5|1:4|3:7|1:5|2:7|1:8|1:7|6:8|2:9|1:B|1:9|1:B|2:9|2:B|1:9|3:C
1:C|2:B|1:9|1:B|1:9|1:B|4:9|6:8|1:7|1:8|2:7|1:5|1:7|1:4|1:7|9:4|1:3|1:4|1:3|1:2|1:4|1:2|2:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:1|1:3|1:2|1:3|1:1|1:2|1:1|1:2|1:1|1:2|11:1|1:2|38:1|1:3|3:1|1:2|2:1|1:3|1:2|1:1|1:3|1:2|1:1|1:3|2:2|1:3|1:2|1:3|1:2|2:3|1:2|2:3|1:2|1:3|1:4|1:3|8:4|1:5|1:4|1:7|1:5|3:7|1:8|1:7|5:8|1:9|1:8|1:B|1:8|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:C|1:9|1:C
1:B|1:C|1:9|1:B|1:9|1:B|4:9|6:8|1:7|1:8|4:7|1:5|1:4|1:5|1:4|1:7|6:4|1:3|1:4|2:3|1:2|2:3|1:2|2:3|1:2|1:3|1:2|1:3|2:2|1:3|2:1|1:2|1:3|1:1|1:2|1:1|1:2|1:1|1:3|2:1|1:2|3:1|1:2|7:1|1:2|3:1|1:2|3:1|1:2|3:1|1:2|3:1|1:2|3:1|1:2|12:1|1:2|2:1|1:2|5:1|1:2|3:1|2:2|1:3|2:2|1:3|2:2|1:3|1:2|1:3|1:2|2:3|1:2|2:3|1:4|1:3|1:4|1:3|8:4|1:7|1:4|1:7|1:5|3:7|1:8|1:7|5:8|4:9|1:B|1:9|2:B|1:9|1:B|1:C|1:B|1:C
1:B|1:9|1:B|1:9|1:B|1:9|1:B|2:9|6:8|1:7|1:8|3:7|1:5|1:4|1:7|1:4|1:7|7:4|1:3|1:4|1:3|1:4|1:2|1:3|1:2|2:3|1:2|1:3|2:2|1:3|1:2|1:1|1:2|1:1|2:2|1:1|1:2|2:1|1:2|1:1|1:3|1:2|54:1|1:3|2:1|1:2|1:1|1:3|1:2|2:1|1:3|1:1|1:2|1:1|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|2:3|1:2|1:4|1:3|1:4|1:3|8:4|1:7|1:4|2:7|1:5|4:7|5:8|1:9|1:8|2:9|1:B|1:9|4:B|1:9|1:C
1:B|1:9|1:B|1:9|1:B|3:9|1:8|1:B|5:8|3:7|1:5|1:7|1:5|1:7|1:4|1:7|7:4|1:3|1:4|3:3|1:4|2:3|1:2|2:3|1:2|1:3|3:2|1:1|1:2|1:1|1:2|1:1|1:3|1:1|1:2|20:1|1:2|36:1|1:2|2:1|1:2|5:1|1:2|1:1|1:2|1:3|1:1|2:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|2:2|2:3|1:2|2:4|1:3|8:4|1:7|1:4|5:7|2:8|1:7|4:8|1:B|1:9|1:B|1:8|1:B|1:9|4:B|1:C
2:B|1:9|1:B|2:9|1:B|6:8|1:7|1:8|6:7|1:4|1:5|7:4|1:3|1:4|2:3|2:2|1:3|1:2|2:3|1:2|1:3|2:2|2:3|1:2|2:1|1:2|1:3|1:2|1:1|1:2|65:1|1:2|1:1|1:2|1:1|1:2|1:1|1:2|1:3|1:2|1:1|1:3|1:2|1:3|1:2|1:3|1:2|2:3|1:2|1:3|1:4|2:3|1:4|1:3|1:2|5:4|1:5|1:4|2:5|1:7|1:5|2:7|1:8|1:7|6:8|2:9|1:8|1:B|1:9|1:B|1:9|1:B|1:9|1:B
1:9|2:B|3:9|1:8|1:9|4:8|1:7|1:8|3:7|1:5|1:7|1:5|1:4|1:7|9:4|1:1|1:3|1:4|1:2|2:3|2:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:1|1:2|1:1|1:2|12:1|1:2|35:1|1:2|14:1|1:6|1:2|3:1|1:3|3:1|1:3|1:1|1:2|1:1|1:2|1:1|2:2|1:3|1:2|1:3|1:2|1:3|1:2|2:3|1:2|2:3|1:2|1:3|10:4|1:7|1:4|6:7|4:8|1:9|1:8|3:9|1:B|1:9|1:B|1:9|1:B|1:C
1:9|1:B|1:9|1:B|3:9|7:8|2:7|1:5|2:7|1:4|1:7|9:4|1:3|1:1|1:4|1:2|2:3|1:2|1:3|2:2|1:3|1:2|4:1|1:2|1:1|1:2|1:3|3:1|1:2|4:1|1:2|61:1|1:2|2:1|1:2|1:1|2:2|1:1|2:3|1:1|1:3|1:2|1:3|1:1|2:2|4:3|1:2|1:4|1:3|8:4|1:7|1:4|1:5|1:7|1:5|1:7|1:5|1:7|6:8|1:9|1:8|3:9|1:B|1:9|1:B|1:9|1:B
1:B|3:9|1:B|6:8|1:7|1:8|2:7|1:5|2:7|1:4|1:7|7:4|1:3|1:4|2:3|1:2|3:3|1:2|1:3|1:2|1:3|2:2|1:1|2:3|1:2|1:1|1:2|1:1|1:3|11:1|1:2|23:1|1:2|1:6|5:1|1:6|20:1|1:2|3:1|1:2|7:1|1:3|3:1|1:3|1:1|1:2|3:3|1:2|1:3|2:2|1:3|1:2|3:3|1:4|1:3|1:4|1:3|6:4|1:7|1:4|1:7|2:5|3:7|1:8|1:7|4:8|1:9|1:8|1:B|2:9|1:B|1:9|1:B|1:9
1:B|1:9|1:B|1:9|6:8|1:7|1:8|2:7|1:5|2:7|1:5|1:4|1:7|6:4|1:3|1:4|1:3|1:2|2:3|1:1|1:2|1:3|1:2|1:3|1:2|1:3|1:2|3:3|1:2|1:1|1:2|1:1|1:2|1:1|1:2|1:1|1:2|70:1|1:2|2:1|1:2|1:1|1:2|1:1|1:3|1:2|1:1|1:3|2:2|1:3|1:2|1:3|1:2|1:3|1:2|2:3|1:2|1:4|1:3|10:4|3:7|1:5|1:7|1:8|1:7|5:8|1:9|1:8|3:9|1:B|1:9|1:B
1:9|1:B|1:8|2:9|6:8|7:7|9:4|1:3|1:4|1:2|1:3|1:1|2:3|1:2|1:3|1:2|1:3|1:2|1:3|1:1|1:2|2:1|1:2|1:1|1:3|7:1|1:2|59:1|1:2|3:1|1:2|7:1|1:3|1:1|1:2|2:1|1:3|1:2|1:3|1:1|1:2|1:3|1:2|1:3|1:2|1:3|1:2|3:3|2:4|1:3|6:4|1:7|1:4|1:7|1:4|1:5|3:7|1:8|1:7|6:8|1:B|1:8|1:B|1:9|1:B|1:9
1:B|3:9|6:8|3:7|1:5|2:7|2:4|1:5|5:4|1:3|1:4|1:3|1:4|1:3|1:2|3:3|1:2|1:3|1:2|1:3|2:2|1:1|2:3|1:1|1:2|3:1|1:2|79:1|1:2|2:1|1:2|1:1|1:3|2:1|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|2:3|1:2|1:3|1:4|1:3|6:4|1:5|1:4|2:7|1:5|1:7|1:5|2:7|7:8|4:9|1:B
3:9|1:8|1:9|3:8|1:7|1:8|1:7|1:5|2:7|1:5|1:4|1:7|8:4|2:3|1:2|1:4|1:3|1:2|1:3|1:2|1:3|1:4|1:3|1:2|4:3|1:1|1:2|1:1|1:3|3:1|1:3|7:1|1:2|59:1|1:2|3:1|1:2|3:1|1:2|3:1|1:3|1:1|1:2|1:1|1:2|1:1|1:2|1:1|1:3|1:2|1:3|1:2|2:3|1:1|2:2|3:3|1:4|1:3|7:4|7:7|1:8|1:7|4:8|2:9|1:B|1:8|1:B|1:9
1:B|1:9|1:8|1:9|5:8|4:7|1:5|1:4|1:7|1:4|1:7|5:4|1:3|2:4|1:3|1:4|3:3|1:2|1:3|1:2|3:3|1:2|2:3|1:1|1:2|1:1|1:2|2:1|1:2|12:1|1:6|56:1|1:6|14:1|1:2|1:1|1:3|1:1|2:2|1:3|2:2|1:3|1:2|1:3|1:2|2:3|1:2|1:3|8:4|1:7|2:4|1:7|1:5|1:7|1:5|2:7|4:8|1:9|1:8|1:9|1:8|1:9|1:B|1:9
1:9|1:8|1:B|4:8|1:7|2:8|2:7|1:5|1:7|1:5|8:4|3:3|2:2|1:3|1:2|1:3|1:2|1:3|2:2|1:1|1:2|1:3|2:1|1:2|4:1|1:2|4:1|1:2|3:1|1:2|63:1|1:2|3:1|1:2|3:1|1:2|2:1|1:2|2:1|1:2|2:1|1:2|1:1|1:2|1:3|1:1|1:2|2:3|1:2|1:3|1:2|1:3|1:4|2:3|1:4|1:3|6:4|1:7|1:4|1:7|1:5|2:7|1:8|1:7|6:8|3:9|1:B
2:9|6:8|2:7|1:5|2:7|1:5|1:4|1:7|6:4|1:3|1:4|1:2|1:4|4:3|1:2|1:3|1:2|1:3|1:2|2:1|1:2|1:1|1:2|4:1|1:2|12:1|1:6|72:1|1:3|3:1|1:2|1:1|1:2|1:3|1:1|1:2|1:3|1:2|1:3|1:2|3:3|1:2|2:4|1:3|8:4|1:7|1:5|2:7|1:5|2:7|6:8|1:9|1:8|1:B|1:9
1:9|1:8|1:9|4:8|1:7|1:8|2:7|1:5|1:7|1:4|1:7|8:4|1:3|1:4|1:3|1:2|1:3|1:2|1:3|1:2|1:3|3:2|1:1|1:2|1:1|1:3|9:1|1:2|3:1|1:2|67:1|1:2|3:1|1:2|3:1|1:2|2:1|1:2|3:1|1:2|1:1|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:4|1:2|1:4|1:3|6:4|1:5|1:4|6:7|1:8|1:7|4:8|1:9|1:B|1:8|1:B
5:8|1:7|1:8|2:7|1:5|2:7|1:4|1:7|6:4|1:3|1:4|1:3|1:2|1:4|4:3|1:2|1:3|1:2|1:3|1:1|1:3|1:2|1:1|1:2|1:1|1:2|1:1|1:2|12:1|1:6|66:1|1:6|10:1|1:3|2:1|1:3|2:1|1:3|1:2|1:1|2:2|1:3|1:2|2:3|1:2|1:3|1:2|1:3|1:4|1:3|7:4|1:7|1:4|2:7|1:5|2:7|5:8|1:9|1:8|2:9
1:9|5:8|4:7|1:5|1:4|1:5|1:4|1:5|6:4|1:3|1:4|2:3|1:2|1:3|1:2|1:3|1:2|1:3|2:2|1:3|1:1|1:2|1:1|1:2|1:1|1:3|2:1|1:3|3:1|1:2|3:1|1:2|1:1|1:6|70:1|1:3|2:1|1:2|3:1|1:2|2:1|1:3|4:1|1:3|1:1|1:3|1:2|1:3|1:2|1:3|1:2|2:3|1:2|1:3|1:4|1:2|1:4|1:3|5:4|1:5|1:4|1:7|2:5|2:7|1:8|1:7|5:8|1:9|1:8|1:B
5:8|1:7|1:8|1:7|1:5|3:7|8:4|1:3|1:4|4:3|1:2|1:3|1:2|1:3|1:2|1:3|1:1|1:2|2:1|1:2|1:3|8:1|1:2|1:6|1:2|36:1|1:6|41:1|1:6|2:2|6:1|2:2|1:1|1:3|1:2|1:1|1:2|1:3|1:2|1:3|1:2|2:3|1:2|1:3|1:4|1:3|8:4|1:5|1:4|2:7|1:5|1:7|1:8|1:7|5:8|2:9
4:8|1:7|1:8|3:7|1:5|1:7|1:4|1:7|6:4|1:3|1:4|2:3|1:2|1:3|1:2|1:3|1:2|1:3|3:2|1:3|1:1|1:2|57:1|1:6|42:1|1:2|3:1|1:2|2:3|1:2|1:1|1:2|1:3|1:2|4:3|1:4|1:2|1:4|1:3|6:4|1:7|1:4|1:7|1:5|3:7|1:8|1:7|3:8|1:9|1:8|1:9
5:8|2:7|1:5|2:7|1:4|1:7|6:4|1:3|1:4|1:3|1:4|4:3|1:2|1:3|2:2|1:1|1:3|3:2|1:3|1:2|1:1|1:2|93:1|1:2|1:1|1:2|1:1|1:3|1:1|1:2|1:1|1:2|1:1|1:3|1:2|1:1|2:2|1:3|1:2|1:3|1:2|3:3|8:4|1:7|1:4|2:7|1:5|2:7|6:8|1:9
4:8|4:7|1:5|1:7|9:4|2:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|3:1|1:2|3:1|1:2|1:3|2:1|1:2|11:1|1:6|69:1|1:6|9:1|1:2|3:1|1:2|1:1|1:3|1:1|2:2|1:1|1:2|1:3|1:2|1:3|1:2|2:3|1:2|1:3|1:4|1:3|1:4|1:3|6:4|2:7|1:5|3:7|1:8|1:7|4:8|1:9
3:8|3:7|1:5|2:7|1:4|2:7|6:4|1:3|1:4|1:3|1:4|4:3|1:2|1:3|1:2|1:1|1:2|1:3|2:1|1:2|1:1|1:2|101:1|1:2|1:1|1:2|4:1|2:2|1:3|1:2|1:3|1:2|1:3|1:4|1:2|2:3|7:4|1:7|1:4|2:7|1:5|2:7|5:8|1:9
4:8|3:7|1:5|1:4|1:5|7:4|1:3|1:4|1:2|2:3|1:2|1:3|2:2|1:3|1:2|1:1|1:3|1:1|1:2|5:1|1:2|99:1|1:2|2:1|2:3|1:2|1:3|1:1|1:2|1:3|2:2|3:3|1:2|2:3|2:4|1:3|5:4|1:7|1:4|1:5|3:7|1:8|1:7|5:8
3:8|2:7|1:5|1:7|1:4|1:7|1:5|6:4|1:3|1:4|1:3|1:4|1:3|1:2|2:3|1:2|1:3|2:2|1:1|1:2|1:3|1:2|1:1|1:2|1:1|1:2|102:1|1:2|5:1|1:3|3:2|1:3|1:2|1:3|1:2|2:3|1:4|2:3|7:4|1:7|1:4|2:7|1:5|1:7|1:8|1:7|4:8
2:8|1:7|1:8|2:7|1:5|1:7|1:4|1:7|8:4|4:3|1:2|1:3|1:2|1:3|1:2|1:3|2:1|1:3|1:1|1:2|104:1|1:2|1:1|1:3|2:2|3:1|1:3|1:1|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|7:4|1:7|2:4|5:7|1:8|1:7|4:8
1:8|1:7|1:8|1:7|1:5|2:7|1:4|1:7|6:4|1:3|1:4|2:3|2:2|2:3|1:2|1:3|2:2|1:1|1:3|1:2|1:1|1:2|3:1|1:2|109:1|1:2|1:1|1:3|1:2|1:3|1:2|4:3|1:2|1:4|1:3|7:4|1:5|1:4|1:5|1:7|1:5|1:7|5:8
1:8|4:7|1:5|1:7|1:4|1:5|7:4|1:3|1:2|3:3|1:2|1:3|1:2|1:3|3:2|2:1|1:2|1:1|1:3|1:1|1:2|45:1|1:2|51:1|1:2|4:1|1:2|1:1|1:2|1:3|1:1|1:2|1:1|1:3|1:1|1:3|1:1|1:3|1:2|1:3|1:2|1:3|1:2|4:3|6:4|1:7|1:4|6:7|1:8|1:7|2:8
2:8|2:7|1:5|1:7|1:5|1:4|1:7|5:4|1:3|1:4|1:3|1:4|1:3|1:2|2:3|1:2|1:3|1:2|1:3|2:1|1:3|1:2|6:1|1:2|102:1|1:2|1:1|1:2|1:1|1:2|1:1|5:3|2:2|1:3|1:2|1:3|1:4|1:2|1:4|1:3|7:4|1:7|1:4|1:5|1:7|1:5|2:7|3:8
1:8|1:7|1:5|2:7|1:5|1:4|1:7|7:4|3:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:1|1:2|1:3|1:1|1:2|3:1|1:2|4:1|1:2|82:1|1:6|12:1|1:2|7:1|1:3|1:2|2:1|1:2|1:3|1:1|1:2|1:3|1:1|1:2|1:3|1:2|2:3|1:2|1:4|1:3|6:4|3:7|1:5|2:7|1:8|1:7|2:8
5:7|1:5|1:7|7:4|1:3|1:4|2:2|3:3|1:2|1:3|1:2|3:3|1:1|1:2|1:1|1:2|1:1|1:2|109:1|1:2|4:1|1:3|1:2|2:3|2:2|2:3|1:2|1:4|1:3|9:4|1:7|1:5|4:7|3:8
1:8|2:7|1:5|2:7|1:4|1:7|5:4|1:3|1:4|1:3|2:4|1:2|1:3|1:2|1:3|1:2|1:3|2:2|1:1|1:2|1:1|1:2|106:1|1:2|7:1|1:3|1:2|2:1|1:3|1:1|1:2|1:1|1:2|1:3|1:2|2:3|1:4|1:3|1:4|1:3|5:4|1:7|1:4|3:7|1:5|2:7|2:8
2:7|1:5|2:7|1:4|1:5|5:4|1:3|1:4|1:3|1:4|5:3|1:2|1:3|1:2|2:3|1:2|1:1|1:2|1:1|1:2|111:1|1:2|1:3|2:1|1:2|1:1|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|2:3|7:4|1:5|1:4|1:7|1:5|2:7|1:8|1:7|1:8
3:7|1:5|1:7|1:4|1:7|6:4|1:3|1:4|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|2:2|1:3|2:1|1:2|5:1|1:2|108:1|1:2|1:1|1:2|2:1|1:2|1:3|1:1|1:3|1:2|1:3|1:2|3:3|1:4|1:2|1:4|1:3|4:4|1:7|2:4|5:7|1:8|1:7
1:7|1:5|2:7|1:4|1:7|8:4|1:3|1:4|2:3|1:2|1:3|1:2|1:3|1:2|2:3|1:2|1:1|1:2|2:1|1:2|113:1|2:2|2:1|1:2|1:1|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:4|1:3|7:4|1:7|1:4|1:5|1:7|1:5|2:7|1:8
2:7|1:5|2:7|1:4|1:7|5:4|4:3|1:2|1:3|1:2|1:3|3:2|1:1|1:3|1:2|1:1|1:2|8:1|1:2|103:1|1:2|2:1|1:2|2:1|2:2|1:3|2:1|1:3|1:2|1:3|1:2|5:3|1:4|1:3|5:4|1:7|1:4|5:7|2:8
1:5|2:7|1:4|1:7|6:4|1:3|1:4|1:2|1:4|2:3|1:2|1:3|1:2|2:3|1:1|2:2|1:1|1:2|1:1|1:2|116:1|1:2|3:1|1:3|1:2|1:1|1:3|1:2|2:3|1:2|1:3|1:2|1:4|1:3|7:4|1:5|1:7|1:4|1:5|1:7|1:5|1:7|1:8
1:7|1:5|2:7|1:4|1:5|6:4|1:3|1:2|1:3|1:2|2:3|2:2|1:3|2:2|1:1|1:3|2:1|1:3|1:1|1:2|116:1|1:3|1:6|2:1|1:3|2:2|1:3|1:2|6:3|1:4|1:3|6:4|7:7
3:7|1:4|1:5|5:4|1:3|1:4|1:2|3:3|1:2|1:3|1:2|1:3|2:2|1:1|1:2|1:1|1:2|2:1|1:2|116:1|1:3|1:1|1:2|1:1|1:2|1:1|1:3|1:2|1:3|1:2|1:3|1:2|1:3|2:2|1:3|1:4|1:3|8:4|1:7|1:5|2:7|1:8
1:7|1:5|1:7|1:5|1:7|6:4|1:3|1:4|1:3|1:4|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:1|1:3|1:2|1:1|1:2|9:1|1:2|103:1|1:2|2:1|1:2|5:1|1:3|1:2|2:3|1:2|1:3|1:2|1:3|1:2|2:3|1:4|1:3|1:4|1:3|4:4|1:7|1:4|1:7|1:5|1:7|1:5|2:7
2:7|1:4|1:7|5:4|1:3|2:4|1:3|1:4|2:3|1:2|1:3|1:2|1:3|1:2|1:3|2:2|1:1|1:2|2:1|1:2|118:1|1:3|1:1|1:2|1:1|1:3|1:1|2:2|1:3|1:2|2:3|1:4|1:2|2:3|6:4|1:5|1:4|4:7|1:8
1:7|1:5|1:7|7:4|1:3|1:4|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:1|1:2|1:1|1:2|124:1|1:2|4:3|2:2|1:3|1:2|1:3|1:2|1:3|1:2|8:4|1:7|1:4|1:7|1:5|2:7
1:5|1:7|2:5|7:4|1:3|1:4|3:3|1:2|1:3|1:2|1:3|2:1|1:3|1:1|1:2|1:3|1:1|1:2|120:1|1:2|1:1|1:2|2:3|2:2|1:3|1:2|1:3|1:2|2:3|1:2|1:4|1:3|5:4|1:7|1:4|1:7|1:5|3:7
2:7|1:4|1:7|6:4|2:3|1:2|1:4|1:2|2:3|1:2|1:3|2:2|1:3|1:1|1:2|1:1|1:3|2:1|1:2|111:1|1:2|8:1|1:2|1:1|1:2|1:3|2:1|1:2|1:3|1:2|3:3|1:4|1:3|1:4|1:3|5:4|1:7|1:4|4:7
1:7|1:4|1:7|6:4|1:3|2:4|1:3|1:2|2:3|1:2|1:3|1:2|1:1|1:2|1:1|1:3|1:1|1:2|1:1|1:2|122:1|2:2|1:3|2:1|1:2|1:3|1:2|1:3|1:2|1:3|1:2|3:3|6:4|1:7|1:4|1:7|1:5|2:7
1:7|1:5|1:4|1:7|6:4|1:3|1:2|2:3|2:2|1:3|1:2|1:3|1:1|1:2|2:1|1:3|3:1|1:2|2:1|1:2|115:1|1:2|2:1|1:2|2:1|2:2|1:1|1:3|1:2|2:3|1:2|2:3|1:4|1:2|7:4|1:7|1:4|1:5|2:7
1:7|1:4|1:7|5:4|1:3|1:4|1:3|1:4|1:3|1:2|2:3|1:2|1:3|2:2|1:1|1:3|1:2|1:1|1:2|1:1|1:2|123:1|1:2|1:1|1:3|2:2|1:3|1:2|1:3|1:2|2:3|1:2|1:3|1:4|1:3|5:4|1:7|1:4|2:7|1:5|1:7
1:5|1:7|2:4|1:7|4:4|1:3|1:4|1:3|1:2|2:3|1:2|1:3|1:2|3:3|2:1|1:2|1:3|7:1|1:2|116:1|1:3|1:1|2:2|2:3|1:2|1:3|1:2|1:3|1:2|3:3|1:2|1:4|1:3|6:4|1:7|1:4|2:7
1:7|1:4|1:7|7:4|1:3|1:4|2:3|1:2|1:3|1:2|2:3|1:2|1:1|1:3|1:1|3:2|121:1|1:3|1:2|1:1|1:2|1:1|1:3|2:2|1:3|1:2|1:3|1:2|2:3|1:4|1:2|1:4|1:3|7:4|2:7|1:5|1:7
1:5|2:4|1:5|4:4|1:3|1:4|1:3|1:2|1:3|1:2|1:3|1:2|1:3|2:2|1:3|1:2|1:1|1:2|65:1|1:D|1:F|1:D|61:1|1:2|1:1|1:3|2:2|1:3|1:2|1:3|1:2|1:3|1:4|1:3|7:4|1:7|1:4|3:7
1:7|1:4|1:5|6:4|1:3|1:4|1:3|1:2|2:3|1:1|2:3|2:1|1:2|1:1|1:3|1:1|1:2|1:1|1:2|15:1|1:6|1:D|1:6|43:1|1:D|2:F|60:1|1:2|1:6|1:3|1:1|1:2|1:3|1:2|1:3|1:2|1:3|1:4|4:3|6:4|1:7|1:4|1:5|1:7
1:5|1:7|5:4|1:3|1:4|2:3|1:1|1:3|1:2|1:3|1:2|1:7|1:E|1:C|1:2|1:3|11:1|1:2|9:1|3:F|43:1|1:D|1:F|1:D|58:1|2:2|1:1|5:2|1:3|2:1|2:2|1:3|1:4|1:3|1:4|1:3|4:4|1:5|1:4|1:5|2:7
1:7|8:4|1:3|1:C|1:E|1:C|2:3|1:2|4:E|2:1|1:4|2:E|1:7|16:1|1:D|2:F|37:1|1:2|5:1|1:D|1:F|1:D|59:1|1:2|1:1|1:2|1:1|1:3|1:1|1:4|1:1|1:2|1:3|1:2|3:3|1:4|1:3|7:4|1:7|1:5|1:7
1:5|1:7|6:4|1:1|1:A|2:F|2:E|1:2|1:3|4:F|2:1|2:E|2:F|9:1|1:6|7:1|1:6|44:1|1:D|1:F|1:D|58:1|1:2|4:1|2:2|1:3|1:2|1:3|1:2|2:3|1:2|1:4|1:3|7:4|1:7|1:4|2:7
1:7|6:4|1:3|1:2|1:A|4:F|1:3|1:2|3:F|1:B|1:1|1:9|4:F|10:1|1:6|51:1|1:D|1:F|1:D|60:1|1:2|1:1|1:2|1:1|1:2|2:3|1:2|2:3|1:2|2:3|1:4|1:3|7:4|1:5|1:7|1:5
1:5|1:7|6:4|1:3|1:1|1:E|3:F|1:E|1:1|1:2|1:E|1:B|1:1|1:2|1:E|3:F|1:7|6:1|1:2|1:1|3:D|1:6|5:1|1:6|5:1|1:6|2:1|3:D|1:A|8:1|1:6|3:D|2:1|2:6|3:1|2:6|6:1|2:6|3:1|1:D|1:F|1:D|5:1|1:6|3:D|1:6|6:1|1:6|2:1|1:6|2:D|39:1|1:3|2:2|1:3|1:1|1:2|1:3|1:2|3:3|2:2|2:3|5:4|1:7|1:5|2:7
1:7|6:4|1:3|1:4|1:2|1:4|1:6|1:E|2:F|1:7|1:3|1:1|2:2|1:E|2:F|1:C|1:2|6:1|1:6|1:D|5:F|1:D|3:1|1:D|1:F|1:D|3:1|2:F|1:D|6:F|1:6|4:1|1:A|6:F|1:D|2:F|3:1|1:D|1:F|1:6|5:1|2:F|1:6|2:1|1:D|1:F|1:D|3:1|1:D|7:F|1:6|3:1|1:D|1:F|2:D|3:F|36:1|2:2|1:1|1:2|2:1|2:2|1:3|2:2|1:3|1:2|4:3|5:4|1:5|2:4|1:5|1:7
1:4|1:7|6:4|3:3|1:2|1:3|1:6|2:F|1:C|1:4|1:7|1:E|1:F|1:E|8:1|1:6|3:F|3:D|2:F|1:D|2:1|1:D|1:F|1:D|3:1|4:F|3:D|2:F|1:D|3:1|1:D|3:F|3:D|4:F|3:1|2:F|1:6|5:1|2:F|1:6|2:1|1:D|1:F|1:D|3:1|1:D|2:F|3:D|2:F|1:D|3:1|1:D|4:F|2:D|41:1|1:3|1:2|1:3|2:2|1:3|1:2|2:3|1:2|1:3|7:4|1:5|1:4|2:7
1:4|1:5|5:4|1:3|1:4|1:2|3:3|1:1|1:3|2:F|2:E|2:F|2:1|1:2|6:1|3:F|4:1|1:6|1:D|1:6|2:1|1:D|1:F|1:D|3:1|3:F|1:D|3:1|1:D|2:F|2:1|1:2|2:F|1:D|4:1|1:6|3:F|3:1|2:F|1:6|5:1|2:F|1:6|2:1|1:D|1:F|1:D|3:1|2:D|4:1|1:6|2:F|3:1|1:D|2:F|1:D|39:1|1:2|2:1|1:2|1:1|1:2|1:3|1:1|1:2|1:3|1:2|2:3|1:2|1:4|1:3|1:4|1:3|6:4|1:7|1:5|1:7
1:5|7:4|3:3|1:2|2:3|1:1|5:F|1:8|4:1|1:2|2:1|1:2|1:6|2:F|1:6|9:1|1:D|1:F|1:D|3:1|2:F|1:D|5:1|2:F|2:1|1:D|2:F|6:1|1:D|2:F|1:6|2:1|2:F|1:6|4:1|1:6|2:F|1:6|2:1|1:D|1:F|1:D|10:1|2:F|1:6|2:1|1:D|2:F|44:1|3:2|1:1|2:2|5:3|1:4|1:2|6:4|1:7|1:4|1:7|1:5
1:4|1:7|6:4|1:2|1:4|1:2|2:3|1:2|1:3|1:E|4:F|1:4|1:2|7:1|1:D|2:F|10:1|1:D|1:F|1:D|3:1|2:F|1:D|5:1|2:F|2:1|1:D|1:F|1:D|7:1|2:F|3:1|2:F|1:6|4:1|1:3|2:F|1:6|2:1|1:D|1:F|1:D|4:1|1:6|1:D|6:F|1:6|2:1|1:D|2:F|42:1|1:2|3:1|2:2|1:3|2:2|1:3|3:2|2:3|6:4|1:7|1:4|1:5|1:7
1:4|1:5|6:4|2:3|1:2|1:3|1:2|1:4|1:2|1:E|4:F|1:E|8:1|1:D|2:F|10:1|1:D|1:F|1:D|3:1|2:F|1:D|5:1|2:F|1:6|1:1|1:D|1:F|1:D|7:1|2:F|3:1|2:F|1:6|4:1|1:6|2:F|1:6|2:1|1:D|1:F|1:D|3:1|1:D|8:F|1:6|2:1|1:D|2:F|41:1|1:3|1:1|1:2|3:1|1:2|2:3|1:2|5:3|1:4|1:3|6:4|1:7|1:4|1:7
1:4|1:7|6:4|1:2|1:4|1:3|1:2|1:3|1:2|1:E|2:F|1:E|3:F|1:4|2:1|1:2|4:1|1:D|2:F|10:1|1:D|1:F|1:D|3:1|2:F|1:D|5:1|2:F|2:1|1:D|1:F|1:D|7:1|2:F|3:1|2:F|1:6|5:1|2:F|1:6|2:1|1:D|1:F|1:D|2:1|1:6|2:F|1:D|1:6|3:1|2:F|1:6|2:1|1:D|2:F|40:1|1:2|4:1|1:3|2:1|1:3|1:2|1:3|1:2|2:3|2:4|1:3|1:2|5:4|1:7|1:4|2:5
1:5|6:4|1:3|1:4|3:3|1:5|1:E|1:F|1:E|1:2|1:1|1:2|1:1|1:F|1:E|1:9|5:1|1:2|1:6|2:F|1:6|9:1|1:D|1:F|1:D|3:1|2:F|1:6|5:1|2:F|2:1|1:A|2:F|1:6|5:1|1:D|2:F|1:6|2:1|2:F|1:D|4:1|1:6|2:F|1:6|2:1|1:D|1:F|1:D|2:1|1:D|2:F|5:1|2:F|1:6|2:1|1:D|2:F|42:1|1:2|1:3|1:1|1:2|1:3|2:1|1:3|1:2|4:3|1:2|1:3|1:A|1:D|5:4|1:7|1:4|1:7
1:4|1:7|6:4|1:3|1:2|1:7|2:E|2:F|1:1|1:2|1:1|1:3|1:2|1:7|1:F|2:E|1:C|5:1|3:F|4:1|1:6|1:D|1:6|2:1|1:D|1:F|1:D|3:1|2:F|1:D|4:1|1:2|2:F|3:1|3:F|1:6|3:1|1:D|3:F|1:6|2:1|1:D|2:F|4:1|3:F|1:6|2:1|1:D|1:F|1:D|2:1|1:D|2:F|4:1|1:D|2:F|1:6|2:1|1:D|2:F|44:1|1:2|3:3|1:2|2:3|1:2|1:1|1:2|1:A|2:D|2:F|4:4|1:7|1:4|1:5|1:7
1:4|1:5|6:4|1:3|1:2|2:E|2:F|1:7|1:3|1:1|1:4|1:1|1:3|1:2|1:E|1:F|3:E|4:1|1:6|3:F|3:D|2:F|1:D|2:1|1:D|1:F|1:D|3:1|2:F|1:D|5:1|2:F|1:6|2:1|1:6|10:F|3:1|1:D|3:F|2:D|4:F|1:6|2:1|1:D|1:F|1:D|2:1|1:6|3:F|2:D|4:F|1:6|2:1|1:D|2:F|40:1|1:2|1:3|1:1|1:2|1:1|2:3|1:2|1:3|2:2|1:1|1:A|1:D|5:F|5:4|1:5|1:4|1:5
1:4|1:7|4:4|1:3|1:4|1:2|1:A|4:F|1:2|1:3|1:1|3:3|1:2|1:3|4:F|5:1|1:6|6:F|1:D|1:6|1:1|1:6|1:D|1:F|1:D|3:1|2:F|1:D|5:1|2:F|4:1|1:6|1:D|5:F|1:6|2:F|4:1|1:D|5:F|1:D|2:F|1:6|2:1|1:D|1:F|1:D|3:1|1:D|5:F|2:D|1:F|1:D|2:1|1:D|2:F|42:1|1:2|1:1|1:2|1:3|1:1|3:2|1:D|6:F|2:D|4:4|1:7|1:4|2:5
1:5|5:4|4:2|3:F|1:7|1:1|2:2|3:1|1:3|1:1|1:E|2:F|1:E|2:1|1:2|4:1|1:6|3:D|1:6|5:1|1:6|4:1|2:6|6:1|2:6|7:1|3:6|2:1|2:F|1:6|5:1|3:D|1:6|1:1|1:6|1:D|4:1|2:6|4:1|1:6|3:D|1:6|2:1|1:6|5:1|1:6|40:1|1:2|2:1|1:3|1:1|2:2|2:D|5:F|1:D|1:A|1:4|2:D|1:5|4:4|1:7|1:5|1:7
1:4|1:7|6:4|3:3|1:8|1:6|1:3|1:2|2:3|1:2|1:1|2:3|2:1|1:4|1:A|1:1|1:2|43:1|2:F|79:1|1:2|2:1|1:D|5:F|1:D|1:F|1:D|3:4|2:D|4:4|1:7|1:4|1:5|1:7
1:4|1:7|5:4|1:3|1:4|1:3|1:2|1:1|1:2|1:3|1:2|1:3|1:2|2:3|1:2|1:1|1:2|38:1|1:6|2:D|6:1|1:D|2:F|40:1|1:3|12:1|1:3|25:1|1:A|1:D|5:F|2:D|1:2|1:F|1:A|2:3|1:2|2:D|5:4|1:7|1:4|1:7
1:4|1:7|6:4|2:3|1:2|2:3|1:2|1:3|1:2|1:1|2:3|2:2|1:1|1:2|9:1|1:6|27:1|1:6|3:F|1:D|3:6|1:D|2:F|1:6|12:1|1:2|1:E|1:7|4:1|1:8|1:E|18:1|1:C|1:E|11:1|1:8|1:E|1:7|21:1|1:2|2:D|6:F|1:1|1:2|1:1|1:2|1:F|1:A|1:4|2:3|2:D|1:6|3:4|1:7|1:4|1:5|1:7
1:5|7:4|3:3|1:2|1:3|1:2|1:3|2:2|2:1|1:2|1:1|1:3|1:1|1:2|1:1|1:2|35:1|1:D|8:F|1:D|13:1|1:4|1:E|1:B|4:1|2:E|1:3|14:1|1:4|1:8|1:1|2:E|11:1|1:8|1:E|1:7|19:1|1:A|1:D|5:F|1:D|1:A|2:D|2:1|1:2|1:1|1:F|1:A|1:3|2:2|2:D|1:5|4:4|1:7|1:4|1:7
1:7|7:4|2:2|2:3|1:2|1:3|1:2|1:3|1:1|3:3|1:1|1:2|1:1|1:3|39:1|1:D|4:F|1:D|1:6|11:1|1:2|3:1|1:2|6:1|1:3|3:1|1:2|11:1|2:E|1:1|2:E|11:1|1:8|1:E|1:4|6:1|1:3|5:1|1:3|4:1|1:A|1:D|5:F|1:D|2:3|1:1|2:D|1:2|1:3|1:2|1:3|1:F|1:D|1:4|1:2|1:4|2:D|4:4|1:7|1:4|1:5|1:7
1:4|1:7|5:4|1:3|1:4|4:3|1:2|2:1|1:3|3:1|1:2|1:1|1:2|52:1|1:3|3:E|1:9|3:E|1:B|1:1|1:E|1:5|1:C|2:E|1:C|1:8|1:E|1:7|4:E|1:5|1:1|1:C|4:E|1:8|1:1|1:C|8:E|2:1|3:E|1:C|2:1|1:8|4:E|1:C|1:1|1:8|3:E|1:5|1:7|3:E|4:1|1:D|3:F|1:D|1:A|1:F|1:A|3:1|2:D|1:3|1:2|1:3|1:2|1:F|1:D|3:3|2:D|5:4|1:7|1:4|1:5
1:7|9:4|4:3|1:2|1:3|2:2|2:3|1:1|1:2|2:1|1:2|1:1|1:2|48:1|1:6|2:E|1:C|1:9|1:E|1:C|2:E|1:2|1:E|1:C|3:E|1:C|2:E|1:B|2:E|1:C|2:E|1:8|5:E|1:C|1:1|1:8|2:E|1:C|3:E|1:C|1:E|2:C|1:E|1:C|2:E|1:C|1:1|1:8|2:E|1:C|2:E|1:C|1:9|1:E|1:C|2:E|1:8|2:E|1:C|4:1|1:D|1:F|1:D|1:6|1:1|1:2|1:F|1:D|1:1|1:3|1:1|2:D|1:2|1:3|1:2|1:1|1:F|1:A|1:3|1:4|1:3|2:D|1:6|3:4|1:7|1:4|2:7
1:4|1:7|6:4|1:3|1:4|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:1|1:2|1:3|54:1|1:3|1:E|1:B|2:1|1:C|3:E|1:8|1:E|1:C|2:E|1:C|1:3|2:E|1:8|1:E|1:7|1:1|4:E|1:6|1:1|1:2|1:E|1:9|2:1|2:E|1:1|2:E|1:3|1:1|8:E|1:1|1:8|1:E|1:8|2:1|2:E|1:1|1:C|3:E|1:9|1:E|6:1|2:D|4:1|1:F|1:6|1:1|1:2|1:1|2:D|1:6|1:2|1:3|1:2|2:D|1:3|2:2|1:A|1:D|1:5|4:4|1:7|1:5|1:7
1:7|6:4|1:3|1:4|2:2|3:3|1:2|1:3|1:2|1:3|1:2|2:1|1:2|53:1|1:6|1:E|1:7|1:1|5:E|1:8|1:E|1:8|1:4|3:E|1:C|1:E|1:B|1:E|1:4|1:1|4:E|3:1|1:E|1:C|2:1|2:E|1:1|2:E|2:1|7:E|1:9|1:1|1:8|1:E|1:4|2:1|7:E|1:9|1:E|5:1|1:D|1:F|1:D|2:1|1:3|1:D|1:F|1:A|1:2|1:3|1:D|1:F|1:D|1:2|1:1|1:4|1:D|1:F|1:A|1:3|1:2|2:D|1:F|4:4|1:7|1:4|1:5|1:7
2:7|6:4|1:3|1:4|1:2|1:3|1:2|1:3|1:2|1:3|2:2|1:3|1:1|1:2|2:3|2:1|1:2|49:1|1:3|1:E|1:7|1:1|2:E|1:2|2:E|1:8|1:E|1:C|1:E|1:1|1:C|3:E|1:8|1:E|1:7|1:1|2:E|1:C|1:E|1:C|1:4|2:E|1:B|2:1|2:E|1:6|2:E|2:1|4:E|1:4|1:3|1:E|1:7|1:1|1:8|2:E|1:4|1:7|4:E|1:1|2:E|1:8|1:E|4:1|1:D|3:F|1:2|1:A|3:F|1:A|1:2|1:D|3:F|1:1|1:5|3:F|1:D|1:4|1:D|3:F|1:2|4:4|1:5|1:4|1:5
1:7|6:4|1:3|1:4|1:3|1:4|3:3|1:2|1:3|1:2|1:3|1:2|1:3|1:1|1:2|2:1|1:2|50:1|1:6|1:E|1:7|1:1|1:C|4:E|1:7|1:E|1:9|4:E|1:C|1:E|1:9|1:E|1:4|1:1|2:E|1:1|5:E|1:C|2:1|1:B|4:E|2:1|2:E|1:1|4:E|1:4|1:1|1:8|5:E|1:1|5:E|1:8|1:E|4:1|3:F|1:D|1:1|1:D|3:F|1:7|1:1|3:F|1:D|1:3|1:D|3:F|1:A|1:2|3:F|1:D|5:4|1:7|1:5|1:7
2:7|6:4|3:3|1:2|1:3|1:2|1:3|1:2|1:3|2:2|2:3|1:1|1:2|1:1|2:3|50:1|1:3|3:1|1:4|1:9|1:1|1:2|4:1|1:9|1:7|2:1|1:4|5:1|1:3|1:2|2:1|1:4|1:2|1:E|1:8|3:1|1:7|1:8|1:3|7:1|2:8|6:1|1:8|1:7|3:1|1:5|1:9|3:1|1:6|4:1|3:D|2:1|1:6|2:D|1:A|2:1|3:D|1:6|1:2|1:3|3:D|1:3|1:4|3:D|5:4|1:7|1:4|2:7
1:7|8:4|1:2|1:4|1:3|1:2|2:3|1:2|1:3|1:2|2:3|1:2|1:1|1:2|2:1|1:2|73:1|1:9|2:E|1:9|2:E|41:1|1:2|2:1|1:2|2:1|1:2|2:1|2:2|1:3|1:2|1:1|1:2|1:3|1:4|1:3|1:2|1:3|5:4|1:5|1:4|1:7|1:5|1:7
1:5|1:7|5:4|1:3|1:4|4:3|1:2|1:3|1:2|1:3|2:2|1:3|1:1|2:3|3:1|1:2|73:1|4:E|1:4|46:1|1:2|2:1|1:2|2:3|1:2|4:3|1:2|1:3|1:4|1:2|1:3|4:4|1:7|1:4|2:7|1:5
1:7|1:4|1:7|8:4|1:2|2:3|1:2|1:3|1:2|3:3|1:1|1:2|1:3|1:1|1:2|123:1|1:2|2:1|1:2|1:1|1:3|1:1|1:3|1:2|1:3|1:2|1:3|1:2|1:4|1:3|1:4|1:3|3:4|1:3|3:4|4:7
1:7|2:4|1:5|4:4|1:3|1:4|1:3|1:4|1:2|2:3|1:2|1:3|1:2|1:3|1:1|1:2|1:3|1:2|2:1|1:3|2:1|1:2|119:1|1:3|1:1|1:2|1:1|1:3|1:1|1:2|2:3|1:2|1:3|1:2|3:3|2:4|1:3|5:4|1:7|1:4|1:7|1:5|1:7
1:7|1:4|1:7|6:4|1:3|1:4|3:3|1:2|1:3|1:2|1:3|1:2|2:3|1:2|1:1|1:3|2:1|1:2|118:1|1:2|2:1|1:3|2:1|1:2|2:3|1:2|1:3|1:2|1:3|1:2|1:3|2:2|1:3|1:4|1:3|7:4|1:7|1:5|2:7
1:5|1:4|1:5|7:4|1:3|1:4|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:1|1:3|1:1|1:2|3:1|1:2|118:1|2:2|1:1|1:2|2:1|1:2|1:3|1:1|1:2|1:3|1:2|4:3|1:2|2:4|1:3|4:4|1:7|1:4|4:7
1:4|1:7|1:4|1:7|6:4|1:3|1:2|2:3|1:2|1:3|1:2|1:3|1:1|1:2|1:3|1:2|5:1|1:2|122:1|1:2|2:1|1:3|2:2|1:3|1:2|1:3|1:2|1:3|1:4|1:2|1:3|6:4|1:5|1:4|1:7|1:5|2:7
2:7|2:4|1:5|5:4|2:3|1:4|1:2|1:3|1:2|1:3|1:2|1:3|2:2|1:3|1:2|9:1|1:2|107:1|1:2|8:1|1:2|1:1|1:2|2:1|1:2|1:3|1:2|2:3|1:2|3:3|1:4|1:3|6:4|1:7|1:4|2:7|1:5
1:5|1:4|1:7|6:4|1:3|2:4|4:3|1:2|1:3|1:2|1:1|2:3|1:2|1:1|1:2|2:1|1:2|121:1|1:3|1:2|1:1|2:3|1:2|1:3|1:2|1:3|1:2|2:3|2:4|1:3|6:4|1:7|1:4|1:7|1:5|2:7
2:7|1:4|1:7|6:4|3:3|1:4|1:2|1:3|1:2|1:3|3:2|1:1|1:3|4:1|1:3|1:1|1:2|4:1|1:2|107:1|1:2|3:1|1:2|2:1|1:2|1:1|1:2|1:1|1:2|2:3|1:2|4:3|1:4|1:2|1:4|1:3|4:4|1:7|2:4|2:7|1:5|1:7
1:7|1:4|1:7|10:4|1:3|1:2|3:3|1:2|1:3|1:1|1:3|1:2|1:1|1:2|1:3|4:1|1:2|114:1|1:2|1:3|1:1|1:2|1:1|1:2|1:1|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:4|1:3|1:4|1:3|7:4|1:7|1:5|3:7
1:7|1:5|1:7|1:4|1:7|5:4|1:3|1:4|1:3|1:4|1:3|1:2|1:3|1:2|1:3|1:2|1:1|1:3|1:2|2:1|1:3|6:1|1:2|3:1|1:2|103:1|1:2|2:1|1:3|6:1|1:3|2:1|2:3|1:2|2:3|1:2|2:3|1:2|1:3|5:4|1:7|1:4|1:5|2:7|1:5|1:7|1:8
3:7|1:4|1:5|4:4|1:3|4:4|3:3|1:2|1:3|3:2|1:3|1:1|1:2|2:1|1:3|2:1|1:2|114:1|1:2|3:1|1:2|3:3|1:2|1:3|1:2|1:3|1:2|2:3|1:4|1:3|7:4|1:7|1:4|1:5|4:7
2:7|2:5|1:4|1:7|5:4|3:3|2:2|2:3|1:2|1:3|1:2|1:3|1:1|1:3|1:1|1:2|1:3|2:1|1:2|4:1|1:2|103:1|1:2|9:1|1:2|1:1|1:2|1:3|1:2|1:3|1:2|1:3|1:2|2:3|1:2|1:3|2:4|1:3|6:4|2:7|1:5|2:7|1:8
1:7|1:5|1:7|1:4|1:7|5:4|1:3|3:4|1:2|2:3|1:2|1:3|1:2|2:3|1:2|1:6|1:3|3:1|1:2|2:1|1:2|111:1|1:2|1:1|1:2|1:1|1:2|1:1|1:3|2:1|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:4|1:3|4:4|1:5|1:4|1:7|1:4|5:7
2:7|2:5|1:4|1:7|6:4|1:3|1:2|2:3|1:2|1:3|1:2|2:3|1:2|1:1|1:3|1:1|1:3|1:1|1:2|1:1|1:2|2:1|1:2|3:1|1:2|99:1|1:2|10:1|1:2|1:1|1:2|1:1|1:3|1:1|1:2|5:3|1:2|1:4|1:3|6:4|1:7|1:4|1:7|1:5|3:7|1:8
4:7|2:4|1:5|4:4|1:3|1:4|1:3|1:4|1:2|2:3|1:2|1:3|1:2|1:1|1:2|1:3|1:1|1:3|1:2|1:3|3:1|1:2|112:1|1:3|2:1|1:3|1:2|1:1|1:3|2:2|1:3|1:2|1:3|1:2|1:3|1:2|1:4|1:3|5:4|1:7|1:4|1:5|1:4|1:5|4:7|1:8
2:7|1:5|1:7|1:4|1:7|7:4|2:3|1:4|1:2|2:3|1:2|1:3|2:2|2:1|1:2|1:3|3:1|1:3|3:1|1:2|106:1|1:2|1:3|1:2|1:1|1:2|1:1|1:3|1:2|1:3|1:1|1:2|1:3|1:2|7:3|1:4|1:3|5:4|2:5|4:7|1:8|1:7
5:7|1:4|1:5|6:4|1:3|1:4|3:3|1:2|1:3|1:2|1:3|1:1|1:2|2:3|1:1|1:2|79:1|1:2|32:1|1:2|4:1|3:3|1:1|2:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:4|1:3|8:4|1:5|1:4|1:5|4:7|1:8
1:8|2:7|1:5|1:7|9:4|1:3|2:2|2:3|1:2|1:3|2:2|1:3|1:2|1:3|1:1|1:2|1:3|51:1|1:2|65:1|1:2|1:1|1:3|1:1|1:2|1:3|1:2|1:3|1:2|4:3|1:4|1:3|5:4|1:5|1:7|1:4|3:7|1:5|1:8|1:7|1:8
5:7|1:5|1:7|6:4|1:3|1:4|1:3|1:4|1:3|1:2|2:3|1:2|1:3|2:2|2:3|4:1|1:2|112:1|1:2|2:1|1:3|1:2|2:3|1:2|1:3|1:2|1:3|1:2|2:3|1:4|1:3|5:4|1:7|2:4|1:5|1:7|1:5|3:7|2:8
1:8|1:7|1:5|2:7|1:4|1:5|7:4|1:3|1:4|3:3|1:2|1:3|1:2|1:3|2:2|2:1|1:3|1:2|1:1|1:3|111:1|1:3|2:1|1:2|1:1|1:2|1:1|3:3|1:2|4:3|1:4|1:2|1:4|1:3|5:4|1:7|1:4|1:7|1:5|2:7|1:8|1:7|2:8
4:7|1:5|1:7|1:4|1:7|5:4|1:3|1:4|1:3|1:4|1:2|2:3|1:2|1:3|1:2|1:3|4:1|1:2|3:1|1:2|21:1|1:6|67:1|1:6|8:1|1:6|10:1|1:3|2:2|2:1|2:3|3:2|2:3|1:2|2:4|1:3|1:4|1:3|7:4|1:7|1:5|4:7|3:8
2:8|3:7|1:5|1:7|1:4|1:5|6:4|2:3|1:4|1:2|2:3|1:2|1:3|1:2|1:3|2:2|4:1|1:2|1:3|99:1|1:2|1:6|5:1|1:2|4:1|1:3|1:2|2:3|1:2|2:3|2:2|3:3|1:4|1:3|2:4|1:5|4:4|1:7|1:4|1:7|1:4|1:5|2:7|1:8|1:7|2:8
1:8|2:7|1:5|3:7|1:5|1:4|1:7|6:4|1:2|2:3|1:2|2:3|1:2|1:3|1:2|1:1|1:2|2:1|1:2|1:1|1:3|108:1|2:3|1:1|1:2|3:3|2:2|1:3|1:2|2:3|1:2|1:3|1:2|1:3|1:4|1:3|5:4|1:7|1:4|1:7|1:5|5:7|3:8
2:8|3:7|1:5|1:7|1:4|1:7|8:4|1:3|1:4|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:1|1:2|2:3|1:1|1:2|7:1|1:6|19:1|1:6|1:1|1:6|53:1|1:6|13:1|1:2|3:1|1:2|5:1|1:2|3:1|2:2|1:3|1:2|1:3|1:2|1:3|1:2|2:3|1:2|1:4|1:3|8:4|1:7|1:5|1:7|1:5|2:7|5:8
1:8|1:7|1:8|1:7|1:5|3:7|1:4|1:5|5:4|1:3|1:4|1:2|1:4|4:3|1:2|1:3|1:2|1:3|1:2|1:3|2:1|1:2|4:1|1:2|24:1|1:6|51:1|1:6|1:1|1:6|30:1|1:2|1:1|1:2|1:3|1:2|1:3|1:2|1:3|1:4|1:3|1:4|1:3|6:4|1:5|1:4|1:7|1:5|4:7|4:8
2:8|1:7|1:8|2:7|1:5|1:4|1:7|7:4|1:3|1:4|1:3|1:4|1:3|1:2|1:3|1:2|2:3|1:2|1:3|1:1|2:3|1:1|1:2|3:1|1:3|3:1|1:2|3:1|1:2|17:1|1:2|51:1|1:6|17:1|1:2|3:1|1:2|2:1|1:3|4:1|2:3|2:2|1:3|1:2|4:3|1:4|1:3|1:2|7:4|1:7|1:4|2:7|1:5|1:7|1:8|1:7|4:8
3:8|4:7|1:5|1:7|1:4|1:7|7:4|1:3|1:4|4:3|1:2|1:3|2:2|1:3|1:1|2:2|1:1|1:2|3:1|1:6|99:1|1:2|1:1|1:6|1:2|1:1|1:2|1:3|1:1|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|2:3|1:4|1:3|6:4|1:7|1:4|1:7|1:5|4:7|5:8
4:8|1:7|1:5|2:7|1:5|1:7|1:4|1:5|5:4|1:3|1:4|1:3|1:4|1:2|1:3|1:2|1:3|1:2|1:3|3:2|1:1|1:3|1:1|1:2|1:1|1:3|1:1|1:2|4:1|1:2|3:1|1:2|16:1|1:6|70:1|1:2|3:1|1:3|2:1|1:2|2:3|2:2|1:3|1:2|1:3|1:2|4:3|1:4|1:3|1:4|1:3|6:4|1:5|1:4|1:7|1:5|1:7|1:8|2:7|3:8|1:9
3:8|1:7|1:8|5:7|1:4|1:5|7:4|7:3|1:2|1:3|1:2|1:1|1:3|1:1|1:2|1:1|1:2|1:1|1:6|1:1|1:2|96:1|1:2|1:1|1:2|1:1|1:2|1:6|1:1|1:2|1:3|1:2|1:3|1:2|1:3|1:2|2:3|1:2|1:3|1:4|1:3|6:4|1:7|1:4|1:7|2:5|4:7|4:8|1:9|1:8
4:8|3:7|2:5|1:4|1:5|2:4|1:7|6:4|1:3|1:4|1:3|1:2|1:3|1:2|1:3|1:2|1:3|2:2|1:3|1:1|1:2|1:1|1:2|3:1|1:2|4:1|1:2|83:1|1:2|7:1|1:3|1:1|1:2|1:1|1:2|2:1|1:3|1:1|1:2|1:3|1:2|2:3|1:2|1:3|1:4|1:2|1:4|1:3|6:4|1:5|1:4|4:7|1:5|6:8|1:9
4:8|1:7|1:8|3:7|1:5|1:4|1:7|7:4|1:3|1:2|1:4|5:3|1:2|2:3|1:1|2:3|1:1|2:2|2:1|1:2|95:1|1:2|2:1|1:2|3:1|2:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|3:3|6:4|1:5|1:4|1:7|1:5|1:7|1:5|2:7|5:8|2:9
5:8|1:7|1:8|2:7|1:5|1:7|1:4|1:7|7:4|1:3|1:4|2:3|1:2|1:3|1:2|1:3|2:2|1:3|1:2|1:1|1:3|2:1|1:2|4:1|1:2|4:1|1:2|18:1|1:6|45:1|1:6|14:1|1:2|3:1|1:2|2:1|1:2|1:1|1:3|2:1|1:2|1:3|3:1|2:2|1:3|1:2|1:3|1:2|2:3|1:2|1:3|9:4|5:7|1:8|1:7|6:8|1:B
6:8|1:7|1:5|2:7|1:4|1:7|1:4|1:5|5:4|1:3|1:4|1:3|1:4|7:3|2:2|1:3|1:2|1:1|1:2|1:1|1:3|2:1|1:2|99:1|1:2|1:3|1:2|1:3|1:2|1:3|1:2|3:3|3:4|1:3|6:4|1:5|1:4|3:7|1:5|2:7|5:8|1:9|1:8|1:9
1:9|6:8|2:7|1:5|1:7|1:5|1:4|1:7|7:4|2:3|1:4|1:3|1:2|3:3|2:2|1:3|1:2|1:3|1:2|2:3|1:1|1:2|1:1|1:3|2:1|1:2|4:1|1:2|75:1|1:2|3:1|1:2|2:1|1:2|1:1|1:3|1:1|2:2|1:3|1:2|2:1|1:2|1:3|1:2|1:3|1:2|1:3|1:2|4:3|1:2|6:4|1:7|1:4|1:5|4:7|1:8|1:7|4:8|1:9|1:8|2:9
1:8|1:9|4:8|1:7|1:8|4:7|1:5|1:4|1:7|5:4|1:3|2:4|1:2|1:4|2:3|1:2|1:3|1:1|1:3|2:2|1:1|1:2|1:3|1:1|1:2|1:1|1:2|2:1|1:2|89:1|1:2|1:1|1:2|1:3|3:1|1:3|1:1|3:3|1:2|1:3|1:2|1:3|1:4|1:2|1:3|1:2|1:3|1:4|1:3|3:4|1:5|1:4|1:7|1:4|1:7|1:5|3:7|4:8|1:9|1:8|3:9
1:9|1:8|1:9|4:8|3:7|1:5|3:7|8:4|2:3|1:4|1:3|1:2|2:3|1:1|1:2|1:3|1:2|2:1|2:2|1:1|1:3|1:1|1:2|9:1|1:2|71:1|1:2|3:1|1:2|2:1|1:2|1:1|1:3|2:1|1:3|3:2|1:1|1:3|2:2|1:3|1:2|5:3|1:2|8:4|1:7|1:4|1:5|5:7|1:8|1:7|4:8|1:9|1:8|1:B|1:9
3:9|6:8|3:7|1:5|1:7|1:5|1:7|8:4|1:2|1:4|3:3|1:2|1:3|1:2|1:1|2:2|1:3|1:2|2:3|1:2|1:1|1:2|2:1|1:2|7:1|1:2|75:1|1:2|3:1|1:2|1:1|1:2|2:3|1:1|2:3|1:2|1:3|1:2|2:3|1:2|1:3|1:2|3:4|1:3|8:4|2:7|1:5|1:7|1:8|1:7|5:8|1:9|1:8|1:B|1:8|1:B
1:9|1:8|1:9|1:8|1:9|3:8|1:7|1:8|2:7|1:5|1:7|1:4|1:5|1:7|7:4|1:3|2:4|3:3|1:2|1:3|1:2|2:3|1:1|1:2|1:1|1:2|2:3|2:1|1:2|1:1|1:3|2:1|1:2|3:1|1:2|67:1|1:2|8:1|1:3|1:2|2:3|2:2|1:3|1:2|1:3|2:2|1:3|1:2|1:3|1:2|3:3|9:4|1:7|1:4|1:5|1:7|1:4|1:5|3:7|6:8|1:9|1:B|1:8|1:B|1:9
1:9|1:B|1:8|1:9|6:8|5:7|2:4|1:7|5:4|1:3|1:4|1:3|1:2|1:4|3:3|1:2|2:3|2:2|1:3|1:2|1:3|1:1|1:2|1:3|1:2|3:1|1:2|2:1|1:2|76:1|1:2|2:1|1:3|1:1|1:2|1:1|1:3|1:1|1:3|1:1|1:2|1:3|1:2|1:3|1:2|3:3|1:4|1:2|1:3|1:4|1:3|8:4|1:7|1:5|1:7|1:5|2:7|6:8|2:9|1:8|1:9|1:B|1:9
2:9|1:B|7:8|3:7|1:5|1:7|1:5|2:4|1:7|6:4|2:2|1:4|1:3|1:2|2:3|1:2|2:3|1:2|1:3|1:1|1:2|1:3|1:1|1:3|1:1|1:3|1:1|1:2|4:1|1:2|3:1|1:2|63:1|1:2|3:1|1:2|7:1|1:2|1:1|1:2|1:1|2:3|1:1|2:2|1:3|1:2|6:3|2:4|1:3|5:4|1:7|1:4|1:7|1:4|4:7|6:8|1:9|1:8|1:B|1:9|1:B|1:8|1:B
1:B|4:9|4:8|1:7|1:8|7:7|7:4|1:3|1:2|1:3|1:4|2:3|1:1|2:3|2:1|1:3|2:1|1:3|1:2|1:1|1:3|1:2|4:1|1:2|74:1|1:2|5:1|1:2|1:1|1:6|1:2|1:1|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|2:3|1:2|1:4|1:3|9:4|1:7|1:5|1:7|1:5|2:7|1:8|1:7|4:8|1:9|1:8|1:B|1:8|3:9|1:B
1:9|1:B|2:9|1:8|1:9|4:8|1:7|1:8|5:7|1:4|1:5|1:4|1:7|5:4|1:3|1:4|4:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:1|1:2|1:1|1:2|2:1|1:3|3:1|1:3|2:1|1:2|3:1|1:2|3:1|1:2|55:1|1:2|3:1|1:2|7:1|1:3|1:1|2:2|1:3|1:1|1:2|1:3|1:2|1:3|1:2|1:3|1:2|3:3|1:4|1:3|6:4|1:3|1:4|1:5|1:4|2:7|1:5|3:7|1:8|1:7|5:8|3:9|1:B|1:9|2:B
1:B|1:9|1:B|1:9|1:B|1:8|1:9|5:8|2:7|1:5|1:7|1:5|1:7|1:4|1:7|7:4|1:3|2:4|1:2|2:3|1:2|1:3|1:2|1:3|1:2|1:3|2:2|1:3|1:2|1:3|2:1|2:2|73:1|1:2|1:1|1:2|2:1|1:2|2:1|1:2|2:3|3:2|2:3|1:2|1:3|1:2|2:3|1:2|1:3|1:4|1:3|7:4|1:7|1:4|1:7|1:4|4:7|1:8|1:7|5:8|1:9|1:8|1:B|1:9|1:B|2:9|1:B
1:B|2:9|1:B|1:8|1:9|1:8|1:9|4:8|1:7|1:8|3:7|1:5|1:7|1:4|1:5|7:4|2:3|1:4|3:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:1|1:2|1:1|2:2|2:3|2:2|1:1|1:3|1:1|1:2|4:1|1:2|3:1|1:2|62:1|1:2|2:1|1:2|1:3|1:1|1:2|1:3|2:2|1:3|1:2|3:3|1:2|1:3|1:4|1:3|2:4|1:3|7:4|1:7|1:5|1:7|1:5|3:7|6:8|1:9|1:8|1:B|1:8|1:B|1:9|2:B|1:9
1:B|1:9|1:B|1:9|1:B|2:9|5:8|1:7|1:8|1:7|1:5|2:7|1:4|1:7|1:4|1:7|8:4|1:3|2:4|4:3|1:1|1:2|1:1|1:3|2:2|1:1|1:2|1:1|1:3|1:1|1:2|35:1|1:2|30:1|1:3|11:1|1:2|1:1|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|3:3|1:2|1:4|1:2|1:4|1:3|7:4|1:7|1:5|1:7|1:5|2:7|1:8|1:7|5:8|1:9|1:8|2:9|1:B|2:9|1:B|1:9|1:B
1:B|2:9|1:B|1:8|3:9|5:8|1:7|1:8|3:7|1:5|2:7|1:4|1:5|8:4|1:3|1:4|2:3|1:2|1:6|1:1|2:3|1:2|1:3|1:2|2:3|1:1|2:2|1:3|1:1|1:2|4:1|1:2|8:1|1:2|43:1|1:2|9:1|1:2|2:1|1:3|1:1|1:2|1:6|1:1|1:2|1:1|1:2|1:1|1:2|1:3|1:2|1:3|1:2|4:3|1:2|1:4|1:3|2:4|1:3|6:4|1:7|1:4|6:7|1:8|1:7|5:8|2:9|1:B|2:9|4:B|1:C
1:B|2:9|1:B|1:9|1:B|1:9|1:8|1:9|6:8|4:7|1:5|1:4|1:7|7:4|1:3|1:4|1:2|1:3|1:2|2:3|1:2|2:3|1:2|3:3|1:2|1:1|1:3|1:1|1:3|1:2|1:1|1:2|1:1|1:2|1:1|1:2|2:1|1:2|58:1|1:2|3:1|1:2|2:1|1:2|1:1|1:3|1:1|1:3|1:1|2:3|1:2|1:3|1:2|3:3|1:2|3:3|1:4|1:3|7:4|1:5|1:4|1:7|1:4|1:7|1:5|2:7|1:8|1:7|5:8|1:9|1:8|1:B|1:8|1:B|1:9|1:B|1:9|1:B|1:9|1:C
1:B|1:9|2:B|2:9|1:B|1:8|1:9|1:8|1:9|3:8|1:7|1:8|3:7|1:5|1:7|1:5|1:7|1:4|1:7|6:4|1:3|1:4|1:3|1:4|1:2|1:3|1:2|2:3|2:2|1:1|1:2|1:1|1:2|1:3|1:1|1:2|1:3|1:1|1:3|1:1|1:2|1:1|1:2|3:1|1:2|2:1|1:2|3:1|1:2|3:1|1:2|31:1|1:2|3:1|1:2|3:1|1:2|2:1|1:2|1:1|1:2|2:1|1:3|1:2|1:1|2:2|1:3|1:1|1:2|1:3|2:2|1:1|1:2|1:3|1:2|6:3|1:2|1:3|8:4|1:7|1:4|1:7|1:5|1:7|1:5|3:7|6:8|1:9|1:8|1:B|1:8|1:B|1:9|1:B|1:9|2:B|1:C|1:B
2:B|1:9|1:B|1:9|1:B|1:8|1:B|2:9|5:8|1:7|1:8|3:7|1:5|1:4|1:7|1:5|1:4|1:5|8:4|1:3|1:4|3:3|1:2|2:3|1:2|1:3|1:2|1:3|2:2|1:3|4:2|1:1|1:4|1:2|1:1|1:2|2:1|1:2|50:1|1:2|4:1|1:2|4:1|2:3|3:1|2:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:4|1:3|8:4|1:5|2:4|1:7|1:4|1:7|1:5|2:7|1:8|1:7|5:8|1:9|1:8|1:B|1:8|1:B|1:9|1:B|1:9|2:B|1:C|1:9|1:C
1:C|1:9|3:B|1:9|1:B|1:8|2:9|1:8|1:9|4:8|1:7|1:8|4:7|1:5|1:4|1:7|7:4|1:3|2:4|1:3|1:2|1:4|2:3|1:2|1:3|1:1|2:3|1:2|1:3|1:2|2:1|1:3|1:1|2:3|2:1|1:3|1:1|1:2|1:1|1:3|2:1|1:2|4:1|1:2|3:1|1:2|3:1|1:2|3:1|1:2|11:1|1:2|3:1|1:2|3:1|1:2|3:1|1:2|3:1|1:2|4:1|1:2|2:1|1:3|2:1|1:2|1:3|3:2|1:3|1:1|1:2|1:3|1:2|1:3|1:2|8:3|1:4|1:3|7:4|1:7|1:4|6:7|1:8|1:7|6:8|4:9|1:B|1:9|1:B|1:9|1:B|3:C
1:C|1:B|1:9|1:B|1:9|1:B|2:9|1:B|3:9|6:8|5:7|1:5|1:7|1:4|1:7|8:4|1:3|1:4|2:3|1:2|2:3|1:2|2:3|1:2|1:3|1:2|1:3|2:2|1:3|1:2|2:1|1:2|1:1|1:2|1:1|1:2|2:1|1:2|2:1|1:2|41:1|1:2|2:1|1:2|1:1|1:2|1:1|1:2|1:1|1:2|1:1|1:2|1:3|1:1|2:3|1:1|1:3|1:2|1:3|1:2|1:3|1:2|1:4|1:1|1:2|1:3|1:2|1:4|1:3|10:4|1:7|1:4|1:7|1:5|1:7|1:5|2:7|1:8|1:7|5:8|1:9|1:8|2:9|1:B|1:9|1:B|1:9|1:B|1:C|1:9|1:C|1:9|1:C
1:B|1:C|1:9|1:B|1:9|2:B|3:9|1:B|2:8|1:9|4:8|1:7|1:8|2:7|1:5|1:7|1:5|1:7|1:4|1:7|9:4|1:3|1:4|2:3|1:2|1:3|1:2|1:3|1:2|3:3|1:2|1:3|2:1|1:3|2:1|1:2|1:1|1:3|1:1|1:2|1:1|1:3|4:1|1:2|1:1|1:2|4:1|1:2|3:1|1:2|3:1|1:2|3:1|1:2|3:1|1:2|3:1|1:2|3:1|1:2|3:1|1:2|2:1|1:2|5:1|1:3|3:1|1:2|1:1|2:3|1:1|4:2|1:3|1:1|2:3|2:1|1:3|1:2|4:3|1:4|1:3|8:4|1:7|1:4|1:7|1:4|5:7|6:8|1:9|1:8|1:B|1:9|1:B|1:8|1:B|1:9|2:B|1:9|1:C|1:9|2:C
1:C|1:9|1:C|3:B|1:9|1:B|1:9|1:B|1:8|2:9|4:8|1:7|1:8|1:7|1:8|5:7|1:5|1:4|1:5|9:4|1:2|1:4|7:3|1:1|1:3|1:2|1:3|1:1|1:3|3:2|1:3|2:1|1:2|1:1|1:2|2:1|1:2|1:1|1:2|3:1|1:2|33:1|1:2|2:1|1:2|2:1|1:2|2:1|1:2|1:1|1:3|1:2|1:3|1:1|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|2:3|1:2|2:3|1:2|1:4|1:3|8:4|1:7|1:5|1:4|1:7|1:5|2:7|1:5|1:7|1:8|1:7|7:8|5:9|2:B|2:9|1:C|1:9|3:C
2:C|1:B|1:C|1:9|2:B|1:9|1:B|3:9|1:8|1:B|6:8|5:7|1:5|2:7|1:4|1:7|7:4|1:3|1:4|1:3|1:4|3:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|2:2|1:3|2:2|1:3|1:2|1:1|1:3|1:2|1:1|1:2|1:1|1:3|1:1|1:2|1:1|1:3|2:1|1:2|2:1|1:2|1:1|1:2|2:1|1:2|3:1|1:2|3:1|1:2|3:1|1:2|2:1|1:2|1:1|1:2|1:1|1:2|1:1|1:2|1:1|1:2|2:1|1:2|1:1|1:3|1:1|1:2|1:1|1:2|2:1|1:2|1:3|1:1|1:2|3:3|1:2|1:3|1:2|1:3|1:2|4:3|1:4|1:3|12:4|1:7|1:4|7:7|5:8|1:9|1:8|1:B|1:9|1:B|1:8|1:B|1:9|1:B|1:9|1:B|1:C|1:B|4:C
2:C|1:9|1:C|1:9|1:B|1:9|2:B|1:9|1:B|1:9|1:B|1:8|1:9|6:8|1:7|1:8|1:7|1:5|2:7|1:4|1:7|1:4|1:7|9:4|1:3|2:2|1:4|5:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|2:2|2:3|1:1|1:2|1:3|1:2|5:1|1:2|2:1|1:2|4:1|1:2|3:1|1:2|3:1|1:2|3:1|1:2|2:1|1:2|10:1|1:3|1:2|1:1|1:2|1:1|1:2|3:3|1:1|1:2|1:1|2:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|2:3|1:2|1:3|1:4|1:2|1:3|1:4|1:3|7:4|1:5|1:4|1:7|1:4|1:8|1:7|1:5|3:7|1:8|1:7|4:8|1:9|1:8|1:9|1:8|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:C|1:9|5:C
3:C|1:9|1:C|2:B|1:9|2:B|1:9|1:B|2:9|1:B|8:8|3:7|1:5|1:7|1:5|1:7|1:4|1:5|8:4|5:3|1:2|2:3|1:2|2:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|2:2|5:1|1:3|4:1|1:3|1:1|1:2|1:3|1:1|1:2|1:1|1:3|18:1|1:2|1:3|1:1|1:2|1:1|1:3|1:1|1:2|1:1|1:3|2:2|3:1|2:2|1:3|1:2|1:3|1:2|1:3|2:2|1:3|1:2|6:3|1:2|12:4|1:7|1:4|1:7|1:5|4:7|2:8|1:7|6:8|1:B|1:9|1:B|1:8|1:B|1:9|4:B|1:C|1:B|5:C
4:C|1:9|1:C|1:B|2:9|1:B|1:9|1:B|1:9|1:B|1:9|1:8|1:9|4:8|1:7|1:8|1:7|1:8|5:7|1:4|1:7|1:4|1:5|7:4|1:3|1:4|1:3|1:2|2:4|3:3|1:2|1:3|1:2|2:3|1:2|1:3|1:2|1:3|1:2|1:3|2:2|1:3|1:2|1:3|1:1|1:2|1:3|1:1|1:3|1:1|1:2|2:1|1:2|4:1|1:2|1:1|1:3|1:1|1:2|2:1|1:2|2:1|1:3|1:1|1:2|1:1|1:2|1:1|1:2|1:1|1:2|1:1|1:2|1:1|1:2|1:1|1:3|2:1|1:3|1:1|2:3|1:2|1:1|1:2|1:3|1:2|2:3|1:2|2:3|1:2|2:3|1:2|2:3|2:2|1:3|1:4|1:3|9:4|1:7|1:4|1:7|1:5|1:7|1:5|3:7|1:8|1:7|4:8|1:9|1:8|1:9|1:8|1:B|1:9|1:B|1:9|2:B|1:9|1:B|1:C|1:9|6:C
5:C|1:9|1:C|2:B|2:9|1:B|4:9|1:8|1:9|6:8|3:7|1:5|1:7|1:5|1:7|1:5|1:7|9:4|1:3|1:2|1:3|1:4|1:3|2:4|2:3|1:2|2:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|2:1|1:2|1:1|1:3|2:2|1:3|1:2|1:3|1:1|1:2|1:1|1:3|1:1|1:2|1:1|1:3|2:1|1:2|1:1|1:3|1:1|1:2|1:3|2:1|1:2|1:1|1:3|1:1|1:2|2:1|1:2|1:1|1:3|2:2|2:1|2:2|2:1|2:2|1:3|1:1|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|2:3|1:2|1:3|1:4|1:3|3:4|1:3|8:4|1:5|2:4|1:7|1:4|4:7|1:8|1:7|7:8|4:9|1:B|1:9|2:B|1:9|1:B|1:C|1:9|7:C
6:C|1:9|1:C|4:B|1:9|1:B|1:8|1:B|2:9|1:8|1:9|3:8|1:7|2:8|6:7|2:5|1:4|1:7|10:4|1:3|1:4|1:3|1:4|3:3|1:2|5:3|1:2|1:3|1:2|1:3|1:2|1:3|1:6|1:1|1:2|1:1|1:2|3:3|1:2|1:3|2:1|1:2|2:3|1:1|1:3|1:1|1:3|2:1|1:2|1:1|1:2|1:1|1:3|1:1|1:3|1:2|1:1|1:3|1:2|1:1|1:3|1:2|1:1|1:3|1:1|2:2|1:3|1:2|1:3|2:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|4:3|1:4|1:3|1:4|1:3|1:2|1:3|8:4|1:7|1:4|1:5|1:7|1:5|4:7|1:8|1:7|5:8|1:9|1:8|1:9|1:8|1:B|1:9|1:B|1:9|2:B|1:9|1:B|1:C|1:9|8:C
7:C|1:9|3:B|1:9|2:B|4:9|7:8|1:7|1:8|3:7|1:5|1:7|1:4|2:5|1:4|1:5|9:4|1:2|1:3|1:4|1:2|2:4|3:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|2:3|1:2|1:3|1:2|1:3|1:2|1:3|3:2|2:3|2:1|2:3|1:2|3:3|1:1|1:2|3:3|1:1|1:3|1:2|2:3|1:2|1:3|1:1|1:2|2:3|3:2|1:3|2:2|1:1|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|2:3|1:2|5:3|2:4|1:3|1:4|1:3|9:4|1:5|2:4|1:5|1:7|1:4|1:5|4:7|2:8|1:7|5:8|4:9|1:B|1:9|2:B|1:9|1:B|1:9|8:C|1:E|1:C
6:C|1:9|2:C|1:B|1:9|1:B|2:9|1:B|1:9|1:B|2:9|1:8|1:9|5:8|1:7|1:8|5:7|1:5|1:7|2:4|1:7|7:4|1:3|2:4|1:3|1:4|1:3|1:2|2:4|6:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|2:2|1:3|1:1|1:3|2:2|2:3|1:2|1:3|1:1|1:3|1:2|2:3|1:2|1:3|1:2|1:3|1:2|1:3|1:1|1:3|2:1|2:2|1:3|1:2|1:1|1:3|1:2|3:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|2:3|1:2|2:3|1:2|1:3|4:4|1:3|12:4|1:7|1:4|1:5|1:7|1:5|4:7|1:8|1:7|6:8|2:9|1:8|1:B|1:9|1:B|1:9|1:B|1:9|2:B|1:C|1:9|8:C|1:E
8:C|1:9|1:C|1:B|1:9|1:B|1:9|1:B|1:9|1:B|3:9|7:8|1:7|1:8|6:7|1:5|1:7|1:4|1:5|1:7|12:4|2:3|1:4|1:3|1:4|2:3|1:2|3:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|2:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|4:2|1:3|3:2|1:3|1:1|2:2|1:1|1:3|1:2|1:3|2:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|2:3|1:1|3:3|1:2|6:3|1:4|1:3|10:4|1:7|1:4|1:7|1:5|1:4|1:5|5:7|2:8|1:7|4:8|1:9|1:8|3:9|1:B|1:9|1:B|1:9|1:B|1:9|2:B|8:C|1:E|2:C|1:E
1:E|8:C|1:9|1:C|1:B|1:9|1:B|1:9|1:B|2:9|1:B|1:8|1:B|1:8|1:9|6:8|1:7|1:8|2:7|1:5|2:7|1:4|1:7|2:4|1:7|9:4|1:3|1:2|1:3|2:4|1:2|1:3|1:4|3:3|1:2|4:3|1:2|1:3|1:2|1:3|1:2|2:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|2:3|1:2|3:3|1:2|3:3|3:2|1:4|1:3|13:4|1:7|1:4|1:7|1:5|2:7|1:5|3:7|1:8|1:7|4:8|1:9|2:8|3:9|1:B|1:9|1:B|1:9|1:B|2:9|1:C|1:9|8:C|1:E|1:C|1:E
1:C|1:E|8:C|1:9|1:C|1:B|1:9|2:B|1:9|1:B|1:8|1:B|2:9|1:8|1:9|6:8|1:7|1:8|3:7|1:5|1:7|1:5|1:7|1:5|1:4|1:7|1:4|1:5|10:4|1:3|1:4|2:3|1:2|1:4|2:3|1:2|1:3|1:2|2:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|2:3|1:2|1:3|2:2|1:3|1:2|1:3|1:2|1:3|1:2|2:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|3:3|1:2|2:3|1:2|4:3|3:4|1:3|1:2|1:3|1:4|1:3|9:4|1:7|1:4|1:5|1:4|1:7|1:5|5:7|2:8|1:7|6:8|2:9|1:8|1:B|2:9|1:B|2:9|2:B|1:C|1:9|10:C|2:E
1:E|2:C|1:E|7:C|1:9|1:C|1:B|1:9|2:B|1:9|1:B|1:9|1:B|3:9|1:8|1:9|3:8|1:7|1:8|1:7|1:8|6:7|1:4|1:5|1:4|1:7|1:4|1:5|14:4|1:3|1:2|1:4|10:3|1:2|2:3|1:2|3:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|2:2|1:3|1:2|1:3|1:2|1:3|1:2|8:3|1:2|1:3|1:2|5:3|1:4|1:3|1:4|1:3|1:4|1:3|1:4|1:3|11:4|1:5|1:4|1:7|1:4|1:7|1:5|5:7|2:8|1:7|6:8|4:9|1:B|1:9|1:B|1:9|3:B|1:C|1:9|7:C|1:E|1:C|4:E
1:E|11:C|1:9|2:B|1:9|2:B|1:9|1:B|1:9|1:B|3:9|7:8|1:7|1:8|3:7|1:5|2:7|1:5|1:7|1:4|1:7|12:4|1:3|1:4|1:3|2:4|2:3|1:4|1:3|1:4|2:3|1:2|1:3|1:2|2:3|1:2|2:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|2:3|1:2|5:3|1:2|1:3|1:2|1:3|1:2|1:3|1:2|2:3|1:2|2:3|1:2|2:4|1:3|1:2|1:3|2:4|1:3|12:4|1:5|1:4|1:7|1:4|2:7|1:5|4:7|1:8|1:7|1:8|1:7|4:8|1:9|1:8|3:9|1:B|2:9|2:B|1:9|1:B|1:C|1:B|3:C|1:9|4:C|1:E|2:C|1:E|1:C|2:E
3:E|1:C|1:E|6:C|1:9|2:C|2:B|1:9|2:B|1:9|1:B|1:8|1:B|1:8|1:B|1:8|1:9|5:8|1:7|1:8|1:7|1:8|3:7|1:5|1:7|1:5|1:7|1:5|1:4|1:7|1:4|1:5|11:4|1:3|1:4|1:3|2:4|2:3|1:2|1:4|1:3|1:4|4:3|1:2|10:3|1:2|2:3|1:2|2:3|1:2|1:3|1:2|8:3|1:2|2:3|1:4|1:2|1:3|1:4|1:3|1:4|1:3|2:4|1:3|12:4|1:7|1:4|1:7|1:4|1:7|1:5|6:7|1:8|1:7|6:8|1:9|1:8|3:9|1:B|1:9|2:B|1:9|1:B|1:C|1:9|1:C|1:9|6:C|1:E|1:C|1:E|1:C|4:E
2:E|1:C|1:E|1:C|1:E|7:C|1:9|2:C|1:B|1:9|2:B|1:9|1:B|1:9|1:B|2:9|1:8|1:B|7:8|1:7|1:8|5:7|1:5|1:7|1:5|1:7|1:4|1:5|1:4|1:7|13:4|1:3|3:4|2:3|1:4|1:3|1:4|14:3|1:2|3:3|1:2|10:3|1:4|1:3|1:4|2:3|2:4|1:3|15:4|1:5|1:4|1:7|1:4|1:7|1:4|6:7|1:8|1:7|1:8|1:7|5:8|1:9|1:8|1:B|1:9|1:B|1:8|1:B|1:9|2:B|1:9|2:B|1:C|1:B|9:C|1:E|1:C|5:E
3:E|1:C|1:E|10:C|1:9|1:C|2:9|1:B|2:9|1:B|1:9|1:B|1:9|1:B|1:8|1:9|1:8|1:9|3:8|1:7|2:8|1:7|1:8|1:7|1:5|7:7|1:5|1:4|1:5|15:4|1:3|3:4|1:3|1:2|1:4|1:3|1:4|1:3|1:4|1:3|1:4|1:3|1:4|1:3|1:4|1:2|1:4|2:3|1:2|1:3|1:4|1:3|1:4|1:3|1:4|1:3|1:4|1:3|1:4|1:3|1:4|1:2|1:3|1:4|1:3|3:4|1:3|1:4|1:3|13:4|1:7|1:4|1:7|1:5|1:7|1:5|2:7|1:5|4:7|1:8|1:7|6:8|1:9|3:8|1:B|2:9|1:B|1:9|1:B|1:9|2:B|1:C|1:9|1:C|1:9|7:C|1:E|1:C|6:E
5:E|1:C|1:E|9:C|1:9|1:C|1:B|1:9|4:B|1:9|1:B|2:9|1:B|2:8|1:9|6:8|1:7|1:8|2:7|1:8|2:7|1:5|1:7|1:5|1:4|3:7|1:4|1:7|18:4|1:3|6:4|2:3|1:4|1:3|1:4|1:3|2:4|1:3|2:4|2:3|1:2|1:4|1:3|2:4|1:3|4:4|1:3|2:4|1:3|14:4|1:5|1:4|1:7|1:4|1:7|1:4|7:7|1:8|1:7|8:8|1:9|1:8|1:B|1:9|1:B|1:9|1:B|1:9|2:B|1:9|1:B|1:9|11:C|1:E|1:C|7:E
7:E|1:C|1:E|5:C|1:9|2:C|1:B|1:C|1:9|4:B|1:9|1:B|1:9|1:B|1:8|2:9|1:8|1:9|6:8|1:7|1:8|1:7|1:8|6:7|1:4|1:7|1:4|1:7|2:4|1:7|9:4|1:3|8:4|1:3|1:4|1:3|1:4|1:3|2:4|1:3|1:4|1:3|2:4|1:3|2:4|1:3|3:4|1:3|2:4|1:3|2:4|1:3|1:4|1:3|15:4|1:7|1:4|1:7|1:4|1:5|1:4|2:7|1:5|1:7|1:5|3:7|1:8|1:7|8:8|1:9|1:8|2:9|1:8|1:B|1:9|1:B|1:9|2:B|1:9|2:B|1:C|1:9|9:C|1:E|1:C|8:E
6:E|1:C|1:E|1:C|1:E|8:C|1:9|1:C|1:B|1:9|3:B|1:9|1:B|3:9|1:B|2:8|1:9|8:8|4:7|1:5|1:7|1:5|2:7|1:5|1:7|2:5|2:4|1:7|19:4|1:3|2:4|1:3|2:4|1:3|1:4|1:3|2:4|1:3|2:4|1:3|2:4|1:3|19:4|1:7|2:4|1:5|2:4|1:7|1:4|2:7|1:5|6:7|1:8|1:7|8:8|1:9|1:8|1:B|1:8|1:B|1:9|1:B|1:9|2:B|1:9|1:B|1:9|11:C|1:E|1:C|9:E
7:E|1:C|1:E|10:C|1:9|1:C|2:B|1:9|2:B|1:9|1:B|1:9|1:B|1:9|1:8|1:B|1:8|1:9|1:8|1:9|8:8|7:7|1:5|1:7|1:4|1:5|1:7|1:5|1:4|1:7|1:4|1:7|50:4|1:7|1:4|1:5|1:4|1:7|1:4|2:7|1:5|1:7|1:5|5:7|2:8|1:7|6:8|1:9|1:8|2:9|1:8|1:B|1:9|1:B|2:9|1:B|1:9|1:B|1:9|2:B|2:C|1:9|8:C|1:E|1:C|10:E
9:E|2:C|1:E|8:C|1:9|1:C|2:B|1:9|1:B|2:9|1:B|1:9|1:B|1:9|1:8|1:B|1:8|1:9|8:8|1:7|2:8|6:7|1:5|2:7|1:4|2:5|1:4|1:7|1:4|1:5|1:4|1:7|43:4|1:7|1:4|1:5|1:7|1:4|1:5|1:4|2:7|1:5|9:7|1:8|1:7|9:8|2:9|1:B|1:8|1:9|1:B|1:9|1:B|2:9|1:B|1:9|1:B|1:9|1:C|1:9|9:C|1:E|1:C|11:E
11:E|10:C|1:9|1:C|2:B|1:9|2:B|1:9|1:B|2:9|1:B|4:9|8:8|1:7|1:8|1:7|1:8|2:7|1:5|3:7|1:5|1:7|1:4|1:7|1:5|1:7|1:4|1:5|1:4|1:7|1:4|1:5|40:4|1:7|2:4|1:7|2:4|2:7|1:4|1:5|2:7|1:5|1:7|1:5|3:7|2:8|1:7|7:8|1:9|1:8|1:9|1:8|3:9|1:B|2:9|1:B|1:9|1:B|1:9|1:C|1:9|1:C|1:9|9:C|1:E|1:C|12:E
11:E|2:C|1:E|8:C|1:9|2:C|1:B|1:9|2:B|1:9|1:B|1:9|1:B|1:9|1:B|1:8|2:9|2:8|1:9|8:8|1:7|1:8|7:7|1:5|4:7|1:5|1:7|1:5|1:4|1:7|1:4|1:7|1:4|1:7|1:4|1:7|26:4|1:5|1:4|1:7|1:4|1:7|1:4|1:5|1:4|2:7|1:4|2:7|1:5|8:7|1:8|1:7|1:8|1:7|7:8|1:9|2:8|2:9|1:B|1:8|1:B|1:9|1:B|1:9|5:B|2:C|1:9|7:C|1:E|1:C|1:E|1:C|13:E
13:E|10:C|1:9|1:C|1:9|1:C|1:B|1:9|3:B|1:9|1:B|1:9|1:B|5:9|1:8|1:9|9:8|1:7|1:8|2:7|1:5|3:7|1:5|1:7|1:5|1:7|1:4|4:7|1:4|1:5|1:4|1:5|1:4|1:5|1:4|1:7|1:4|1:7|16:4|1:7|1:4|1:7|1:4|1:7|1:4|1:5|1:4|1:5|1:4|4:7|1:4|1:5|1:7|1:5|2:7|1:5|5:7|1:8|1:7|8:8|1:9|1:8|1:9|1:8|1:B|1:8|1:B|1:8|1:B|2:9|5:B|1:9|1:C|1:9|8:C|1:E|1:C|1:E|1:C|14:E
12:E|1:C|1:E|1:C|1:E|8:C|1:9|1:C|1:B|1:C|2:B|1:9|1:B|1:9|1:B|2:9|1:B|1:8|2:9|1:8|1:9|1:8|1:9|9:8|1:7|1:8|8:7|1:5|1:7|2:5|1:7|1:4|2:7|1:4|1:7|1:4|1:7|2:4|1:7|1:4|1:5|1:7|1:4|1:7|1:4|1:7|1:4|1:7|1:4|1:7|1:4|1:7|1:4|1:7|1:4|1:5|1:4|1:7|3:4|1:7|1:4|1:7|1:4|1:7|1:5|1:7|1:4|3:7|1:5|5:7|1:8|1:7|1:8|1:7|3:8|1:7|7:8|1:B|1:8|2:9|1:B|1:9|1:B|1:9|2:B|1:9|1:B|1:9|2:B|12:C|1:E|1:C|15:E
13:E|1:C|1:E|2:C|1:E|9:C|1:9|1:C|2:9|2:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:8|1:B|1:8|1:9|13:8|1:7|1:8|12:7|1:5|1:7|1:4|1:7|1:5|1:7|1:5|1:7|1:4|1:7|1:5|3:7|1:5|1:7|1:5|1:7|1:5|2:7|1:5|1:4|1:7|1:4|1:5|1:7|1:5|2:7|1:5|6:7|1:5|6:7|1:8|1:7|11:8|4:9|1:8|1:B|2:9|1:B|1:9|1:B|1:9|2:B|2:9|1:C|1:9|9:C|1:E|1:C|1:E|1:C|16:E
15:E|1:C|1:E|1:C|1:E|9:C|1:B|1:C|1:B|1:9|1:B|1:9|1:B|2:9|1:B|1:8|1:B|1:9|1:B|1:8|2:9|1:8|1:9|12:8|1:7|1:8|6:7|1:5|3:7|1:5|2:7|1:5|1:7|1:5|2:7|1:4|3:7|1:4|1:7|1:4|2:5|1:7|1:4|7:7|1:5|2:7|1:5|6:7|1:5|3:7|1:8|1:7|1:8|1:7|12:8|2:9|1:8|1:B|1:8|1:9|1:B|1:8|1:B|1:9|2:B|1:9|1:B|1:9|2:B|1:C|1:B|9:C|1:E|1:C|1:E|1:C|17:E
18:E|1:C|1:E|1:C|1:E|7:C|1:9|2:C|2:B|1:9|1:B|2:9|1:B|1:9|1:B|2:9|1:B|1:8|1:B|1:8|2:9|1:8|1:9|13:8|1:7|1:8|16:7|1:5|1:7|1:5|2:7|1:5|2:7|1:5|7:7|1:5|3:7|1:5|6:7|1:8|1:7|11:8|1:9|1:8|1:9|2:8|5:9|1:B|1:9|1:B|1:9|1:B|1:9|2:B|2:9|1:C|1:9|10:C|1:E|2:C|19:E
16:E|1:C|2:E|12:C|1:9|2:C|1:B|1:9|1:B|1:9|2:B|1:9|1:B|1:9|1:B|4:9|1:8|1:9|1:8|1:9|1:8|1:9|11:8|1:7|1:8|1:7|2:8|3:7|1:5|6:7|1:5|14:7|1:5|7:7|1:8|1:7|2:8|1:7|13:8|1:9|1:8|2:9|1:8|2:9|1:B|1:8|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|2:C|1:B|10:C|1:E|1:C|21:E
17:E|1:C|1:E|1:C|1:E|1:C|1:E|10:C|1:9|1:B|1:C|1:B|1:9|3:B|1:9|1:B|1:9|1:B|1:8|1:B|1:8|1:B|1:8|1:B|1:8|1:9|1:8|1:9|7:8|1:7|5:8|1:7|1:8|1:7|1:8|1:7|1:8|2:7|1:8|1:7|1:5|6:7|1:5|2:7|1:5|4:7|1:5|4:7|1:8|2:7|2:8|1:7|1:8|1:7|12:8|1:9|1:8|1:9|2:8|1:B|1:8|1:B|1:8|1:B|1:9|1:B|1:9|1:B|1:9|2:B|1:9|3:B|2:C|1:9|10:C|1:E|1:C|1:E|1:C|20:E
20:E|1:C|1:E|1:C|1:E|11:C|1:9|1:C|1:B|3:9|2:B|2:9|1:B|1:9|1:B|1:9|1:B|1:8|3:9|1:8|1:B|1:8|2:9|17:8|1:7|1:8|1:7|1:8|1:7|1:8|1:7|1:8|1:7|1:8|1:7|1:8|1:7|1:8|1:7|1:8|1:7|1:8|1:7|1:8|1:7|5:8|1:7|14:8|1:9|1:8|3:9|1:B|1:8|1:9|1:B|2:9|1:B|1:9|2:B|1:9|1:B|1:9|2:B|1:C|1:9|11:C|1:E|1:C|24:E
21:E|1:C|1:E|2:C|1:E|9:C|1:9|1:C|1:B|1:C|1:9|2:B|1:9|2:B|1:9|1:B|1:9|1:B|2:9|1:B|4:9|1:8|1:9|1:8|1:9|1:8|1:9|49:8|1:9|1:8|1:9|1:8|2:9|1:8|1:B|5:9|1:B|2:9|4:B|1:9|1:B|3:9|1:C|1:9|11:C|1:E|1:C|1:E|1:C|23:E
23:E|1:C|1:E|1:C|1:E|10:C|1:9|1:C|1:B|1:C|1:9|1:B|1:9|2:B|1:9|1:B|1:9|1:B|2:9|1:B|1:8|2:9|1:B|1:8|1:9|1:8|1:B|1:8|1:9|1:8|1:9|43:8|1:9|3:8|1:B|1:8|1:9|1:8|1:B|1:8|2:9|1:B|1:8|1:B|1:9|1:B|1:9|1:B|1:9|1:B|2:9|3:B|1:C|1:9|12:C|1:E|1:C|1:E|1:C|24:E
24:E|1:C|1:E|2:C|1:E|11:C|1:9|1:C|2:B|1:9|1:B|1:9|2:B|1:9|2:B|1:9|1:B|1:9|1:B|2:9|1:B|5:9|1:8|2:9|1:8|1:9|36:8|1:9|1:8|1:9|1:8|1:9|1:8|1:9|1:8|1:B|1:9|1:B|1:8|1:B|1:9|1:B|1:9|1:B|1:9|1:B|2:9|5:B|1:9|2:C|1:9|11:C|1:E|1:C|1:E|1:C|26:E
26:E|1:C|1:E|2:C|1:E|7:C|1:9|2:C|1:B|1:C|1:9|1:B|1:9|2:B|1:9|1:B|1:9|1:B|1:9|1:B|2:9|1:B|2:9|1:B|2:9|1:8|1:B|2:9|1:8|1:9|1:8|1:9|1:8|1:9|1:8|1:9|1:8|1:9|1:8|1:9|20:8|1:9|2:8|1:9|1:8|2:9|1:8|1:B|1:8|2:9|1:B|1:8|2:9|1:B|1:8|1:B|1:9|1:B|1:9|1:B|1:9|2:B|1:9|1:B|1:9|3:B|2:C|1:B|12:C|1:E|1:C|29:E
26:E|1:C|1:E|1:C|1:E|12:C|1:9|1:C|1:B|1:C|4:B|1:9|1:B|2:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:8|1:B|1:8|1:B|2:9|1:8|1:B|1:8|1:9|1:8|1:9|1:8|1:9|1:8|3:9|1:8|1:9|3:8|1:9|3:8|1:9|3:8|2:9|1:8|1:9|1:8|3:9|1:8|1:9|1:8|1:B|1:8|5:9|1:B|2:9|1:B|1:9|1:B|1:9|1:B|1:9|2:B|1:9|3:B|1:C|1:B|2:C|1:9|11:C|1:E|1:C|1:E|1:C|1:E|1:C|27:E
29:E|1:C|1:E|1:C|1:E|12:C|1:9|2:C|1:9|1:C|1:B|1:9|1:B|1:9|4:B|1:9|1:B|1:9|1:B|1:9|1:B|1:8|1:B|1:9|1:B|1:8|1:B|1:9|1:B|1:8|1:B|3:9|1:B|2:9|1:8|1:9|1:8|1:9|1:8|1:9|1:8|1:9|1:8|1:9|1:8|1:9|1:8|3:9|1:B|1:8|2:9|1:B|1:8|2:9|1:B|1:8|1:B|1:9|1:B|1:9|1:B|2:9|1:B|1:9|2:B|1:9|1:B|1:9|2:B|1:9|1:B|1:C|1:B|1:C|1:9|12:C|1:E|2:C|1:E|1:C|31:E
30:E|1:C|1:E|15:C|1:9|1:C|1:B|1:C|1:B|1:9|2:B|1:9|1:B|2:9|2:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:8|1:B|1:9|1:8|1:B|1:9|1:8|1:B|1:8|1:B|1:8|1:B|1:8|1:B|1:9|1:B|1:8|1:B|1:9|1:B|1:8|1:B|3:9|1:8|1:B|1:8|1:B|1:8|1:B|1:9|1:B|1:8|1:B|1:9|1:B|2:9|1:B|1:9|6:B|1:9|3:B|1:9|1:C|1:B|1:C|1:9|15:C|1:E|1:C|32:E
31:E|1:C|2:E|1:C|1:E|13:C|1:9|2:C|1:B|1:C|2:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|2:9|3:B|1:9|1:B|1:9|1:B|1:9|1:B|2:9|1:B|2:9|1:B|1:9|1:B|1:8|1:B|7:9|1:B|1:9|1:B|1:8|1:B|1:9|1:B|1:9|1:B|2:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|3:B|1:9|2:B|2:9|1:B|1:9|1:C|1:B|2:C|1:B|12:C|1:E|1:C|1:E|1:C|1:E|1:C|33:E
33:E|1:C|1:E|1:C|1:E|1:C|1:E|13:C|1:9|2:C|1:9|1:C|1:9|4:B|1:9|1:B|1:9|1:B|2:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|1:9|1:B|2:9|1:B|1:9|1:B|1:9|1:B|2:9|5:B|1:9|1:B|1:9|2:B|1:9|2:B|1:9|2:C|1:9|15:C|1:E|1:C|1:E|1:C|36:E
]] }
  },
}

local function razrDrawChassis(x0, y0, w, h, pal)
  local midX = x0 + w * 0.5
  local rimDark = rgbm(0.16, 0.18, 0.22, 0.99)
  local silvHi  = rgbm(0.91, 0.93, 0.96, 1.00)
  local silvMid = rgbm(0.76, 0.79, 0.84, 1.00)
  local silvShd = rgbm(0.46, 0.49, 0.55, 1.00)
  local darkInk = rgbm(0.10, 0.12, 0.15, 1.00)
  local lensBlk = rgbm(0.05, 0.06, 0.08, 1.00)

  if not STATE.expanded then
    ui.drawRectFilled(vec2(x0 - 1.5, y0 - 1.5), vec2(x0 + w + 1.5, y0 + h + 1.5), rimDark, UTIL.sc(14))
    ui.drawRectFilled(vec2(x0, y0), vec2(x0 + w, y0 + h), silvMid, UTIL.sc(13))
    UTIL.drawTxt(vec2(x0 + UTIL.sc(14), y0 + UTIL.sc(6)), "MOTOROLA V3", darkInk, 11)
  else
    local scrOnly = ((STORE.keypadMode or 1) == 3)
    local hingeY = scrOnly and (y0 + h - UTIL.sc(2)) or (y0 + UTIL.sc(230))
    local hingeH = UTIL.sc(13)
    local lidL, lidR = x0 + UTIL.sc(5), x0 + w - UTIL.sc(5)

    -- 1. Bright Anodized Silver Upper Flip Shell (safe rounded rect, zero pathFillConvex)
    ui.drawRectFilled(vec2(lidL - 1.5, y0 - 1.5), vec2(lidR + 1.5, hingeY + 2), rimDark, UTIL.sc(22))
    ui.drawRectFilled(vec2(lidL, y0), vec2(lidR, hingeY + 2), silvMid, UTIL.sc(21))
    ui.drawRectFilled(vec2(lidL + UTIL.sc(8), y0 + 2), vec2(lidR - UTIL.sc(8), y0 + UTIL.sc(18)), silvHi, UTIL.sc(8))

    -- Top Crown Motorola (M) Emblem + Slanted V-Wing Earpiece Slots
    local mY, mR = y0 + UTIL.sc(13), UTIL.sc(6.5)
    ui.drawLine(vec2(midX - UTIL.sc(34), mY + UTIL.sc(3)), vec2(midX - mR - UTIL.sc(4), mY - UTIL.sc(1)), silvShd, 1.8)
    ui.drawLine(vec2(midX + mR + UTIL.sc(4), mY - UTIL.sc(1)), vec2(midX + UTIL.sc(34), mY + UTIL.sc(3)), silvShd, 1.8)
    ui.drawCircleFilled(vec2(midX, mY), mR, silvShd, 16)
    ui.drawCircle(vec2(midX, mY), mR, silvHi, 16, 1.1)
    ui.drawLine(vec2(midX - mR * 0.55, mY + mR * 0.4), vec2(midX - mR * 0.25, mY - mR * 0.48), silvHi, 1.2)
    ui.drawLine(vec2(midX - mR * 0.25, mY - mR * 0.48), vec2(midX, mY + mR * 0.14), silvHi, 1.2)
    ui.drawLine(vec2(midX, mY + mR * 0.14), vec2(midX + mR * 0.25, mY - mR * 0.48), silvHi, 1.2)
    ui.drawLine(vec2(midX + mR * 0.25, mY - mR * 0.48), vec2(midX + mR * 0.55, mY + mR * 0.4), silvHi, 1.2)

    -- Glossy Black Screen Bezel + Silver MOTOROLA Lettering
    local gL, gR = lidL + UTIL.sc(12), lidR - UTIL.sc(12)
    local gT, gB = y0 + UTIL.sc(24), hingeY - UTIL.sc(5)
    ui.drawRectFilled(vec2(gL, gT), vec2(gR, gB), lensBlk, UTIL.sc(7))
    ui.drawRect(vec2(gL, gT), vec2(gR, gB), silvShd, UTIL.sc(7), 1.0)
    local motM = UTIL.measure("MOTOROLA", 10)
    UTIL.drawTxt(vec2(midX - motM.x * 0.5, gT + UTIL.sc(7)), "MOTOROLA", silvHi, 10)

    if not scrOnly then
      -- 2. Bright Metallic Silver Barrel Hinge with Shaded Edges
      ui.drawRectFilled(vec2(x0 - 1.5, hingeY - 1.5), vec2(x0 + w + 1.5, hingeY + hingeH + 1.5), rimDark, UTIL.sc(5))
      ui.drawRectFilled(vec2(x0, hingeY), vec2(x0 + w, hingeY + hingeH), silvShd, UTIL.sc(4))
      ui.drawRectFilled(vec2(x0 + 1, hingeY + UTIL.sc(2)), vec2(x0 + w - 1, hingeY + hingeH - UTIL.sc(2)), silvHi, UTIL.sc(3))
      ui.drawLine(vec2(x0 + UTIL.sc(22), hingeY), vec2(x0 + UTIL.sc(22), hingeY + hingeH), rimDark, 1.3)
      ui.drawLine(vec2(x0 + w - UTIL.sc(22), hingeY), vec2(x0 + w - UTIL.sc(22), hingeY + hingeH), rimDark, 1.3)

      -- 3. Bright Silver Lower Body + Sculpted Chin + Gunmetal Bottom Lip
      local lowY = hingeY + hingeH - 2
      local chinTop = y0 + h - UTIL.sc(25)
      ui.drawRectFilled(vec2(lidL - 1.5, lowY), vec2(lidR + 1.5, y0 + h + 1.5), rimDark, UTIL.sc(13))
      ui.drawRectFilled(vec2(lidL, lowY), vec2(lidR, y0 + h), silvMid, UTIL.sc(12))
      ui.drawRectFilled(vec2(lidL + 2, y0 + h - UTIL.sc(6)), vec2(lidR - 2, y0 + h), rgbm(0.30, 0.33, 0.38, 1.00), UTIL.sc(4))
      ui.drawRectFilled(vec2(lidL + 1, chinTop), vec2(lidR - 1, y0 + h - UTIL.sc(4)), silvHi, UTIL.sc(10))
      for s = 0, 7 do
        local sx = midX - UTIL.sc(14) + s * UTIL.sc(3.8)
        ui.drawRectFilled(vec2(sx, chinTop + UTIL.sc(4.5)), vec2(sx + UTIL.sc(1.6), chinTop + UTIL.sc(9.5)), rimDark, 0.5)
      end
    end
  end

  local expLbl = STATE.expanded and "_" or "+"
  local eHov, eClk = UTIL.zoneHit(x0 + w - UTIL.sc(42), y0 + UTIL.sc(8), UTIL.sc(15), UTIL.sc(13))
  ui.drawRectFilled(vec2(x0 + w - UTIL.sc(42), y0 + UTIL.sc(8)), vec2(x0 + w - UTIL.sc(27), y0 + UTIL.sc(21)), eHov and pal.accent or silvShd, UTIL.sc(3))
  UTIL.drawTxt(vec2(x0 + w - UTIL.sc(37), y0 + UTIL.sc(7)), expLbl, eHov and darkInk or silvHi, 10)
  if eClk then SKELETON.dispatch("TOGGLE_EXPAND") end

  local cHov, cClk = UTIL.zoneHit(x0 + w - UTIL.sc(24), y0 + UTIL.sc(8), UTIL.sc(15), UTIL.sc(13))
  ui.drawRectFilled(vec2(x0 + w - UTIL.sc(24), y0 + UTIL.sc(8)), vec2(x0 + w - UTIL.sc(9), y0 + UTIL.sc(21)), cHov and rgbm(0.85, 0.25, 0.25, 1.0) or silvShd, UTIL.sc(3))
  UTIL.drawTxt(vec2(x0 + w - UTIL.sc(19), y0 + UTIL.sc(8)), "X", silvHi, 10)
  if cClk then STATE.open = false return false end

  local g = UTIL.sc(8)
  local gx = x0 + w - (STATE.expanded and UTIL.sc(9) or 4)
  ui.drawTriangleFilled(vec2(gx, y0 + h - 4), vec2(gx - g, y0 + h - 4), vec2(gx, y0 + h - 4 - g), silvShd)
  return true
end

local function razrDrawWallpaper(lcdX, lcdY, lcdW, lcdH)
  local wIdx = STATE.razrWallIdx or 1
  local spr = nil
  if wIdx == 1 then
    -- 12.0s cycle at 4Hz (48 ticks): 22-tick (~5.5s) hold on frame 1 & frame 4, 2-tick transitions
    local t = STATE.clock % 12.0
    local f = 1
    if t < 5.50 then f = 1
    elseif t < 5.75 then f = 2
    elseif t < 6.00 then f = 3
    elseif t < 11.50 then f = 4
    elseif t < 11.75 then f = 3
    else f = 2 end
    spr = RAZR_SPRITES["wallpaper_moto_anim_" .. tostring(f)]
  elseif wIdx == 2 then
    spr = RAZR_SPRITES.wallpaper_pacific
  elseif wIdx == 3 then
    spr = RAZR_SPRITES.wallpaper_luminescence
  end
  if spr then
    UTIL.drawBakedSprite(spr, lcdX, lcdY, lcdW / spr.w, lcdH / spr.h, lcdX, lcdY, lcdX + lcdW, lcdY + lcdH)
  end
end

local function razrDrawScreen(lcdX, lcdY, lcdW, lcdH, pal)
  if not STATE.expanded then
    SKELETON.drawScreen(lcdX, lcdY, lcdW, lcdH, pal)
    return
  end
  if (STATE.bootTimer or 0) > 0 then BOOT.draw(lcdX, lcdY, lcdW, lcdH, pal); return end

  local _, scrClk = UTIL.zoneHit(lcdX, lcdY, lcdW, lcdH)
  if scrClk then STATE.razrElTimer = 3.5 end

  ui.drawRectFilled(vec2(lcdX, lcdY), vec2(lcdX + lcdW, lcdY + lcdH), pal.lcdBg, 0)
  if STATE.screen == "IDLE" or STATE.screen == "HOME" then
    razrDrawWallpaper(lcdX, lcdY, lcdW, lcdH)
  end

  local pad = UTIL.sc(5)
  local ix, iy = lcdX + pad, lcdY + pad
  local iw, ih = lcdW - pad * 2, lcdH - pad * 2

  for b = 1, 5 do
    local sh = UTIL.sc(2 + b * 1.3)
    ui.drawRectFilled(vec2(ix + (b - 1) * UTIL.sc(2.8), iy + UTIL.sc(9) - sh), vec2(ix + (b - 1) * UTIL.sc(2.8) + UTIL.sc(1.8), iy + UTIL.sc(9)), pal.lcdInk, 0)
  end
  UTIL.drawTxt(vec2(ix + UTIL.sc(17), iy - 1), "G", pal.accent, 10)

  local batW, batH = UTIL.sc(14), UTIL.sc(7.5)
  local batX = ix + iw - batW - UTIL.sc(1)
  ui.drawRect(vec2(batX, iy + UTIL.sc(1.5)), vec2(batX + batW, iy + UTIL.sc(1.5) + batH), pal.lcdInk, 1, 1.0)
  ui.drawRectFilled(vec2(batX + batW, iy + UTIL.sc(3.5)), vec2(batX + batW + UTIL.sc(1.5), iy + UTIL.sc(7)), pal.lcdInk, 0)
  ui.drawRectFilled(vec2(batX + 1.5, iy + UTIL.sc(3)), vec2(batX + batW - 1.5, iy + UTIL.sc(7.5)), rgbm(0.24, 0.92, 0.42, 1.00), 0)

  local sx, sy = lcdW / 176.0, lcdH / 220.0
  local softH = 21 * sy
  local softY = lcdY + 198 * sy
  if RAZR_SPRITES.softkey_left and RAZR_SPRITES.softkey_center and RAZR_SPRITES.softkey_right then
    local skL, skC, skR = RAZR_SPRITES.softkey_left, RAZR_SPRITES.softkey_center, RAZR_SPRITES.softkey_right
    UTIL.drawBakedSprite(skL, lcdX, softY, (77 * sx) / skL.w, softH / skL.h, lcdX, lcdY, lcdX + lcdW, lcdY + lcdH)
    UTIL.drawBakedSprite(skC, lcdX + 78 * sx, softY, (19 * sx) / skC.w, softH / skC.h, lcdX, lcdY, lcdX + lcdW, lcdY + lcdH)
    UTIL.drawBakedSprite(skR, lcdX + 98 * sx, softY, (77 * sx) / skR.w, softH / skR.h, lcdX, lcdY, lcdX + lcdW, lcdY + lcdH)
  else
    ui.drawRectFilled(vec2(lcdX, softY), vec2(lcdX + lcdW, lcdY + lcdH), rgbm(0.02, 0.06, 0.16, 0.88), 0)
  end

  local lLbl = (STATE.screen == "IDLE") and "Contacts" or "Select"
  if STATE.screen == "PHONE" then
    if STATE.phoneMode == "ADD" then lLbl = ((STATE.addContactStep or 1) == 1) and "Next" or "Save"
    else lLbl = "Select" end
  elseif STATE.screen == "SMS" then
    if STATE.smsMode == "DIAL" then lLbl = "Next"
    elseif STATE.smsMode == "COMPOSE" or STATE.smsMode == "QUICKPICK" then lLbl = "Send"
    elseif not STATE.smsThread then lLbl = "Open"
    else lLbl = "Reply" end
  elseif STATE.screen == "OPTIONS" then lLbl = STATE.editQuickIdx and "Save" or "Change"
  elseif STATE.screen == "GAMES" then lLbl = "Start" end
  local rLbl = (STATE.screen == "IDLE") and "Messages" or "Back"

  local lHov, lClk = UTIL.zoneHit(lcdX, softY, UTIL.sc(58), softH)
  UTIL.drawTxt(vec2(lcdX + UTIL.sc(4), softY + 1.5), lLbl, lHov and pal.accent or pal.lcdInk, 10)
  if lClk then
    if STATE.screen == "IDLE" then STATE.screen = "PHONE"; STATE.subIdx = 1; UTIL.playChirp() else SKELETON.dispatch("SOFTKEY_L") end
  end

  local mCx, mCy = lcdX + lcdW * 0.5, softY + softH * 0.5
  local mHov, mClk = UTIL.zoneHit(mCx - UTIL.sc(12), softY, UTIL.sc(24), softH)
  for ln = -1, 1 do
    ui.drawLine(vec2(mCx - UTIL.sc(5), mCy + ln * UTIL.sc(2.5)), vec2(mCx + UTIL.sc(5), mCy + ln * UTIL.sc(2.5)), mHov and pal.accent or pal.lcdInk, 1.2)
  end
  if mClk then SKELETON.dispatch("HOME") end

  local rM = UTIL.measure(rLbl, 10)
  local rHov, rClk = UTIL.zoneHit(lcdX + lcdW - UTIL.sc(58), softY, UTIL.sc(58), softH)
  UTIL.drawTxt(vec2(lcdX + lcdW - rM.x - UTIL.sc(4), softY + 1.5), rLbl, rHov and pal.accent or pal.lcdInk, 10)
  if rClk then
    if STATE.screen == "IDLE" then STATE.screen = "SMS"; STATE.subIdx = 1; UTIL.playChirp()
    elseif STATE.screen == "HOME" then STATE.screen = "IDLE"; UTIL.playChirp()
    else SKELETON.dispatch("SOFTKEY_R") end
  end

  if STATE.screen == "IDLE" then
    local simStr = UTIL.formatPhone(STATE.myNum)
    local cM = UTIL.measure(simStr, 11)
    UTIL.drawTxt(vec2(ix + (iw - cM.x) * 0.5, iy + UTIL.sc(16)), simStr, pal.lcdInk, 11)
    local simClk = UTIL.getSimTimeStrings()
    local tM = UTIL.measure(simClk.ampm, 15)
    UTIL.drawTxt(vec2(ix + (iw - tM.x) * 0.5, iy + ih * 0.42), simClk.ampm, pal.lcdInk, 15)
    local dM = UTIL.measure(simClk.dShrt, 11)
    UTIL.drawTxt(vec2(ix + (iw - dM.x) * 0.5, iy + ih * 0.42 + tM.y + UTIL.sc(2)), simClk.dShrt, pal.lcdInkDim, 11)
    UTIL.drawTxt(vec2(ix + (iw - dM.x) * 0.5, iy + ih * 0.42 + tM.y + UTIL.sc(2)), "11-Dec-26", pal.lcdInkDim, 11)
  elseif STATE.screen == "HOME" then
    local tbSpr = RAZR_SPRITES.chrome_top_bar or RAZR_SPRITES.header_banner
    if tbSpr then UTIL.drawBakedSprite(tbSpr, lcdX, lcdY + 14 * sy, lcdW / tbSpr.w, (20 * sy) / tbSpr.h, lcdX, lcdY, lcdX + lcdW, lcdY + lcdH) end
    local activeApp = CFG.MENU_APPS[STATE.menuIdx] or CFG.MENU_APPS[1]
    local hdrTxt = activeApp.label
    local tM = UTIL.measure(hdrTxt, 11)
    UTIL.drawTxt(vec2(lcdX + (lcdW - tM.x) * 0.5, lcdY + 15 * sy), hdrTxt, pal.lcdInk, 11)

    local colsX = { 14, 66, 118 }
    local rowsY = { 36, 88, 140 }
    local tiles = {
      { kind = "phone",    app = 1 },   { kind = "sms",      app = 2 },   { kind = "web",      app = nil },
      { kind = "settings", app = 3 },   { kind = "games",    app = 4 },   { kind = "camera",   app = nil },
      { kind = "contacts", app = nil }, { kind = "calendar", app = nil }, { kind = "tools",    app = nil }
    }
    for idx, t in ipairs(tiles) do
      local c = ((idx - 1) % 3) + 1
      local r = math.floor((idx - 1) / 3) + 1
      local px, py = lcdX + colsX[c] * sx, lcdY + rowsY[r] * sy
      local pw, ph = 44 * sx, 44 * sy
      local hov, clk = UTIL.zoneHit(px, py, pw, ph)
      if hov and t.app then STATE.menuIdx = t.app end
      local sel = (t.app ~= nil and STATE.menuIdx == t.app)
      if sel and RAZR_SPRITES.grid_pill_active then
        local gp = RAZR_SPRITES.grid_pill_active
        UTIL.drawBakedSprite(gp, px, py, pw / gp.w, ph / gp.h, lcdX, lcdY, lcdX + lcdW, lcdY + lcdH)
      end
      local ic = RAZR_SPRITES[t.kind]
      if ic then
        local iw2, ih2 = 38 * sx, 38 * sy
        UTIL.drawBakedSprite(ic, px + (pw - iw2) * 0.5, py + (ph - ih2) * 0.5, iw2 / ic.w, ih2 / ic.h, lcdX, lcdY, lcdX + lcdW, lcdY + lcdH)
      end
      if clk then
        if t.app then SKELETON.dispatch("SOFTKEY_L") else UTIL.playChirp() end
      end
    end
    UTIL.drawTftGlass(lcdX, lcdY, lcdW, lcdH, 176, 220)
    return
  else
    local hdrY, hdrH = iy + UTIL.sc(11), UTIL.sc(15)
    ui.drawRectFilled(vec2(lcdX, hdrY), vec2(lcdX + lcdW, hdrY + hdrH), rgbm(0.02, 0.08, 0.22, 0.78), 0)
    local subTitles = { PHONE = "Phonebook", SMS = "Messages", OPTIONS = "Settings", GAMES = "Games & Apps" }
    local st = subTitles[STATE.screen] or STATE.screen
    local tM = UTIL.measure(st, 11)
    UTIL.drawTxt(vec2(ix + (iw - tM.x) * 0.5, hdrY + 1), st, pal.lcdInk, 11)

    local listY = hdrY + hdrH + UTIL.sc(3)
    local listH = softY - listY - UTIL.sc(3)
    local sbX = ix + iw - UTIL.sc(4)
    ui.drawRectFilled(vec2(sbX, listY), vec2(sbX + UTIL.sc(3), listY + listH), rgbm(0.02, 0.08, 0.20, 0.65), 1)

    if STATE.screen == "PHONE" or STATE.screen == "OPTIONS" then
      if STATE.screen == "PHONE" and STATE.phoneMode == "ADD" then
        UTIL.drawAddContactModal(ix, listY, iw - UTIL.sc(6), listH, pal)
      elseif STATE.screen == "OPTIONS" and STATE.editQuickIdx then
        UTIL.drawQuickEditModal(ix, listY, iw - UTIL.sc(6), listH, pal)
      else
        local skinNames = { legacy_stock = "DW-2001", nokia_3320 = "3320", se_k800i = "K800i", moto_razr_v3 = "RAZR V3" }
        local wallNames = { "Moto (Anim)", "Pacific", "Luminescence" }
        local presets = UTIL.getQuickReplies()
        local rows = {}
        if STATE.screen == "PHONE" then
          for _, e in ipairs(UTIL.getPhoneDirectory()) do table.insert(rows, e.label) end
        else
          rows = { "Theme: " .. (skinNames[STORE.skinId] or "RAZR V3"), "Alert: " .. CFG.ALERT_MODES[STORE.alertIdx], "Keypad: " .. CFG.KEYPAD_MODES[STORE.keypadMode or 1], "Reset Scale 1.0x", "Test Ringtone", "Q1: " .. presets[1], "Q2: " .. presets[2], "Q3: " .. presets[3], "Wall: " .. (wallNames[STATE.razrWallIdx or 1] or "Moto (Anim)") }
        end
        local rowH = 20 * sy
        local vis = math.min(#rows, 5)
        STATE.subIdx = math.max(1, math.min(STATE.subIdx or 1, math.max(1, #rows)))
        local startI = (STATE.subIdx > vis) and (STATE.subIdx - vis + 1) or 1
        local thumbH = math.max(UTIL.sc(10), listH * (vis / math.max(1, #rows)))
        local thumbY = listY + ((STATE.subIdx - 1) / math.max(1, #rows - 1)) * (listH - thumbH)
        ui.drawRectFilled(vec2(sbX, thumbY), vec2(sbX + UTIL.sc(3), thumbY + thumbH), pal.accent, 1)

        for k = 0, vis - 1 do
          local i = startI + k
          local lbl = rows[i]
          local ry = listY + k * rowH
          local hov, clk = UTIL.zoneHit(ix, ry, iw - UTIL.sc(6), rowH - 1)
          if hov then STATE.subIdx = i end
          local sel = (STATE.subIdx == i)
          if sel then
            local lp = RAZR_SPRITES.list_pill_active
            if lp then
              UTIL.drawBakedSprite(lp, ix, ry, (iw - UTIL.sc(6)) / lp.w, (rowH - 1) / lp.h, lcdX, lcdY, lcdX + lcdW, lcdY + lcdH)
            else
              ui.drawRectFilled(vec2(ix, ry), vec2(iw + ix - UTIL.sc(6), ry + rowH - 2), pal.accent, UTIL.sc(4))
            end
          end
          UTIL.drawTxt(vec2(ix + UTIL.sc(4), ry + 1.5), UTIL.fitText(lbl, iw - UTIL.sc(12), 10), pal.lcdInk, 10)
          if clk then SKELETON.dispatch("SOFTKEY_L") end
        end
      end
      if STATE.ackTimer > 0 and STATE.ackBanner ~= "" then
        ui.drawRectFilled(vec2(ix, softY - UTIL.sc(14)), vec2(ix + iw - UTIL.sc(6), softY - 2), pal.accent, UTIL.sc(2))
        UTIL.drawTxt(vec2(ix + 4, softY - UTIL.sc(14)), UTIL.fitText(STATE.ackBanner, iw - UTIL.sc(12), 9), rgbm(0.02, 0.06, 0.14, 1), 9)
      end
    elseif STATE.screen == "SMS" then do
      if STATE.smsMode == "QUICKPICK" then
        UTIL.drawQuickPickMenu(ix, listY, iw - UTIL.sc(6), listH, pal)
      elseif STATE.smsMode == "DIAL" or STATE.smsMode == "COMPOSE" then
        UTIL.drawSmsComposeModal(ix, listY, iw - UTIL.sc(6), listH, pal)
      else
        local threads, threadMap = UTIL.getSmsThreads()
        if not STATE.smsThread then
          local rowH = UTIL.sc(18)
          local rows = { "+ New SMS (" .. UTIL.formatPhone(STATE.myNum) .. ")" }
          for _, th in ipairs(threads) do
            table.insert(rows, string.format("%s (%d)", th.callerId or th.from, #th.msgs))
          end
          local vis = math.min(4, #rows)
          STATE.subIdx = math.max(1, math.min(STATE.subIdx or 1, #rows))
          local startI = (STATE.subIdx > vis) and (STATE.subIdx - vis + 1) or 1
          for k = 0, vis - 1 do
            local i = startI + k
            local ry = listY + k * rowH
            local hov, clk = UTIL.zoneHit(ix, ry, iw - UTIL.sc(6), rowH - 1)
            if hov then STATE.subIdx = i end
            local sel = (STATE.subIdx == i)
            if sel then
              local lp = RAZR_SPRITES.list_pill_active
              if lp then
                UTIL.drawBakedSprite(lp, ix, ry, (iw - UTIL.sc(6)) / lp.w, (rowH - 1) / lp.h, lcdX, lcdY, lcdX + lcdW, lcdY + lcdH)
              else
                ui.drawRectFilled(vec2(ix, ry), vec2(iw + ix - UTIL.sc(6), ry + rowH - 2), pal.accent, UTIL.sc(4))
              end
            end
            UTIL.drawTxt(vec2(ix + 4, ry + 1.5), UTIL.fitText(rows[i], iw - UTIL.sc(12), 10), pal.lcdInk, 10)
            if clk then SKELETON.dispatch("SOFTKEY_L") end
          end
        elseif STATE.smsMode == "READ" then
          local cur = threadMap[STATE.smsThread]
          local msgs = cur and cur.msgs or {}
          local m = msgs[STATE.subIdx] or msgs[1] or { from = STATE.smsThread, time = "--:--", msg = "EMPTY" }
          local boxW = iw - UTIL.sc(6)
          ui.drawRectFilled(vec2(ix, listY), vec2(ix + boxW, listY + listH), rgbm(0.03, 0.12, 0.28, 0.92), UTIL.sc(4))
          ui.drawRect(vec2(ix, listY), vec2(ix + boxW, listY + listH), pal.accent, UTIL.sc(4), 1.0)
          UTIL.drawTxt(vec2(ix + 4, listY + 2), UTIL.fitText(UTIL.resolveCallerId(m.from) .. "  " .. m.time, boxW - 8, 9), pal.accent, 9)
          local lines = UTIL.wrapText(m.msg, 22)
          local scr = math.max(1, math.min(STATE.readScroll or 1, #lines))
          for k = 0, 5 do
            local ln = lines[scr + k]
            if ln then UTIL.drawTxt(vec2(ix + 4, listY + UTIL.sc(14 + k * 12)), ln, pal.lcdInk, 10) end
          end
        else
          local cur = threadMap[STATE.smsThread]
          local msgs = cur and cur.msgs or {}
          local vis = math.min(#msgs, 3)
          local startI = (STATE.subIdx > vis) and (STATE.subIdx - vis + 1) or 1
          local bubW = iw - UTIL.sc(12)
          local bubH = UTIL.sc(26)
          local thumbH = math.max(UTIL.sc(10), listH / math.max(1, #msgs))
          local thumbY = listY + ((STATE.subIdx - 1) / math.max(1, #msgs - 1)) * (listH - thumbH)
          ui.drawRectFilled(vec2(sbX, thumbY), vec2(sbX + UTIL.sc(3), thumbY + thumbH), pal.accent, 1)

          for k = 0, vis - 1 do
            local idx = startI + k
            local m = msgs[idx]
            local ry = listY + k * (bubH + UTIL.sc(3))
            local isOut = (string.sub(m.msg or "", 1, 4) == "ME: ")
            local bx = isOut and (ix + UTIL.sc(5)) or ix
            local hov, clk = UTIL.zoneHit(bx, ry, bubW, bubH)
            if hov then STATE.subIdx = idx end
            local sel = (STATE.subIdx == idx)
            local fillCol = sel and pal.accent or (isOut and rgbm(0.08, 0.30, 0.58, 0.88) or rgbm(0.03, 0.12, 0.28, 0.88))
            local txtCol = sel and rgbm(0.02, 0.06, 0.14, 1) or pal.lcdInk
            ui.drawRectFilled(vec2(bx, ry), vec2(bx + bubW, ry + bubH), fillCol, UTIL.sc(5))
            UTIL.drawTxt(vec2(bx + 4, ry + 1.5), UTIL.fitText(UTIL.resolveCallerId(m.from) .. " " .. m.time .. (isOut and " [SENT]" or ""), bubW - 8, 9), sel and txtCol or pal.accent, 9)
            UTIL.drawTxt(vec2(bx + 4, ry + UTIL.sc(12)), UTIL.fitText(m.msg, bubW - 8, 10), txtCol, 10)
            if clk then SKELETON.dispatch("DPAD_OK") end
          end
        end
      end
      if STATE.ackTimer > 0 and STATE.ackBanner ~= "" then
        ui.drawRectFilled(vec2(ix, softY - UTIL.sc(14)), vec2(ix + iw - UTIL.sc(6), softY - 2), pal.accent, UTIL.sc(2))
        UTIL.drawTxt(vec2(ix + 4, softY - UTIL.sc(14)), UTIL.fitText(STATE.ackBanner, iw - UTIL.sc(12), 9), rgbm(0.02, 0.06, 0.14, 1), 9)
      end
    end
    elseif STATE.screen == "GAMES" then
      ui.drawRectFilled(vec2(ix, listY), vec2(iw + ix - UTIL.sc(6), listY + UTIL.sc(24)), pal.accent, UTIL.sc(4))
      UTIL.drawTxt(vec2(ix + 4, listY + 2), "ASPHALT2.JAR // J2ME", rgbm(0.02, 0.06, 0.14, 1), 10)
      UTIL.drawTxt(vec2(ix + 4, listY + UTIL.sc(13)), "COMING SOON", rgbm(0.02, 0.06, 0.14, 1), 9)
    end
  end
  UTIL.drawTftGlass(lcdX, lcdY, lcdW, lcdH, 176, 220)
end

local function razrDrawKeypad(x0, y0, w, keyY, keyH, pal, navOnly)
  local kc = SKINS.moto_razr_v3._keyCache
  if not kc then
    kc = {
      pewterDark = rgbm(0.20, 0.22, 0.26, 1.00),
      pewterMid  = rgbm(0.31, 0.34, 0.39, 1.00),
      pewterHi   = rgbm(0.42, 0.46, 0.52, 1.00),
      silvRing   = rgbm(0.84, 0.87, 0.92, 1.00),
      wingHov    = rgbm(0.12, 0.56, 1.00, 0.25),
      menuHov    = rgbm(0.12, 0.56, 1.00, 0.45),
      keyHov     = rgbm(0.12, 0.56, 1.00, 0.20),
      dpadRim    = rgbm(0.22, 0.25, 0.30, 1.00),
      triIdle    = rgbm(0.16, 0.20, 0.26, 1.00),
      okHov      = rgbm(0.10, 0.24, 0.46, 1.00),
      okIdle     = rgbm(0.06, 0.09, 0.16, 1.00),
      okDot      = rgbm(0.12, 0.56, 1.00, 1.00),
      cosWave    = {}
    }
    for s = 0, 28 do
      kc.cosWave[s] = math.cos((s / 28) * math.pi * 2)
    end
    SKINS.moto_razr_v3._keyCache = kc
  end
  local midX = x0 + w * 0.5
  local deckL, deckR = x0 + UTIL.sc(12), x0 + w - UTIL.sc(12)
  local deckW = deckR - deckL
  local pewterDark, pewterMid, pewterHi, silvRing = kc.pewterDark, kc.pewterMid, kc.pewterHi, kc.silvRing

  if STATE.flashTimer > 0.18 then STATE.razrElTimer = 3.5 end
  local elGlow = math.min(1.0, STATE.razrElTimer / 1.2)
  local elCol = rgbm(
    0.94 * (1 - elGlow) + 0.12 * elGlow,
    0.96 * (1 - elGlow) + 0.58 * elGlow,
    1.00,
    0.92 + 0.08 * elGlow
  )
  local elAura = rgbm(0.00, 0.75, 1.00, 0.26 * elGlow)

  local function drawElLine(p1, p2, thick)
    if elGlow > 0.05 then ui.drawLine(p1, p2, elAura, (thick or 1.2) + 2.2) end
    ui.drawLine(p1, p2, elCol, thick or 1.2)
  end

  local navH = UTIL.sc(64)
  local dCy, dR = keyY + navH * 0.54, UTIL.sc(27)
  local wingW = UTIL.sc(56)
  local rWingX = deckR - wingW

  ui.drawRectFilled(vec2(deckL, keyY + UTIL.sc(4)), vec2(deckR, keyY + navH), pewterDark, UTIL.sc(6))
  ui.drawRectFilled(vec2(deckL + UTIL.sc(14), keyY + UTIL.sc(8)), vec2(deckR - UTIL.sc(14), keyY + navH - UTIL.sc(4)), pewterMid, UTIL.sc(5))

  local mW, mH = UTIL.sc(34), UTIL.sc(11)
  local mX, mY = midX - mW * 0.5, keyY
  local mHov, mClk = UTIL.zoneHit(mX, mY, mW, mH)
  ui.drawRectFilled(vec2(mX, mY), vec2(mX + mW, mY + mH), mHov and rgbm(0.12, 0.56, 1, 0.45) or pewterDark, UTIL.sc(4))
  ui.drawRect(vec2(mX, mY), vec2(mX + mW, mY + mH), elCol, UTIL.sc(4), 1.1)
  drawElLine(vec2(midX - UTIL.sc(6), mY + mH * 0.5), vec2(midX + UTIL.sc(6), mY + mH * 0.5), 1.5)
  if mClk then SKELETON.dispatch("HOME") end

  local rowH = navH / 3
  for r = 0, 2 do
    local ry = keyY + r * rowH
    local lHov, lClk = UTIL.zoneHit(deckL, ry, wingW, rowH)
    local rHov, rClk = UTIL.zoneHit(rWingX, ry, wingW, rowH)
    if lHov then ui.drawRectFilled(vec2(deckL, ry), vec2(deckL + wingW, ry + rowH), rgbm(0.12, 0.56, 1, 0.25), 2) end
    if rHov then ui.drawRectFilled(vec2(rWingX, ry), vec2(deckR, ry + rowH), rgbm(0.12, 0.56, 1, 0.25), 2) end
    if r > 0 then
      drawElLine(vec2(deckL + 2, ry), vec2(midX - dR - UTIL.sc(3), ry), 1.1)
      drawElLine(vec2(midX + dR + UTIL.sc(3), ry), vec2(deckR - 2, ry), 1.1)
    end
    local lCx, lCy = deckL + wingW * 0.44, ry + rowH * 0.5
    local rCx, rCy = rWingX + wingW * 0.56, ry + rowH * 0.5
    if r == 0 then
      ui.drawCircleFilled(vec2(lCx, lCy), UTIL.sc(2.2), elCol, 10)
      ui.drawCircleFilled(vec2(rCx, rCy), UTIL.sc(2.2), elCol, 10)
      if lClk then
        if STATE.screen == "IDLE" then STATE.screen = "PHONE"; STATE.subIdx = 1; UTIL.playChirp() else SKELETON.dispatch("SOFTKEY_L") end
      end
      if rClk then
        if STATE.screen == "IDLE" then STATE.screen = "SMS"; STATE.subIdx = 1; UTIL.playChirp()
        elseif STATE.screen == "HOME" then STATE.screen = "IDLE"; UTIL.playChirp()
        else SKELETON.dispatch("SOFTKEY_R") end
      end
    elseif r == 1 then
      ui.drawCircle(vec2(lCx, lCy), UTIL.sc(4.8), elCol, 12, 1.1)
      drawElLine(vec2(lCx - UTIL.sc(4.8), lCy), vec2(lCx + UTIL.sc(4.8), lCy), 1.0)
      drawElLine(vec2(lCx, lCy - UTIL.sc(4.8)), vec2(lCx, lCy + UTIL.sc(4.8)), 1.0)
      ui.drawRect(vec2(rCx - UTIL.sc(5.5), rCy - UTIL.sc(3.8)), vec2(rCx + UTIL.sc(5.5), rCy + UTIL.sc(3.8)), elCol, 1, 1.1)
      drawElLine(vec2(rCx - UTIL.sc(5.5), rCy - UTIL.sc(3.5)), vec2(rCx, rCy + UTIL.sc(1)), 1.0)
      drawElLine(vec2(rCx + UTIL.sc(5.5), rCy - UTIL.sc(3.5)), vec2(rCx, rCy + UTIL.sc(1)), 1.0)
      if lClk then UTIL.playChirp() end
      if rClk then STATE.screen = "SMS"; STATE.subIdx = 1; UTIL.playChirp() end
    else
      local grn = rgbm(0.14, 0.92, 0.36, 0.75 + 0.25 * elGlow)
      local red = rgbm(0.96, 0.22, 0.24, 0.75 + 0.25 * elGlow)
      ui.drawLine(vec2(lCx - UTIL.sc(6), lCy - UTIL.sc(1.5)), vec2(lCx, lCy + UTIL.sc(2)), grn, 2.1)
      ui.drawLine(vec2(lCx, lCy + UTIL.sc(2)), vec2(lCx + UTIL.sc(6), lCy + UTIL.sc(2.5)), grn, 2.1)
      ui.drawLine(vec2(rCx - UTIL.sc(6), rCy + UTIL.sc(2.5)), vec2(rCx, rCy + UTIL.sc(1)), red, 2.1)
      ui.drawLine(vec2(rCx, rCy + UTIL.sc(1)), vec2(rCx + UTIL.sc(6), rCy - UTIL.sc(1.5)), red, 2.1)
      if lClk then SKELETON.dispatch("CALL") end
      if rClk then SKELETON.dispatch("END") end
    end
  end

  ui.drawCircleFilled(vec2(midX, dCy), dR, silvRing, 28)
  if elGlow > 0.05 then ui.drawCircle(vec2(midX, dCy), dR + 1, elAura, 28, 2.6) end
  ui.drawCircle(vec2(midX, dCy), dR, rgbm(0.22, 0.25, 0.30, 1.00), 28, 1.3)

  local tOff, tSz = dR - UTIL.sc(6.5), UTIL.sc(3.0)
  local triCol = (elGlow > 0.15) and elCol or rgbm(0.16, 0.20, 0.26, 1.00)
  ui.drawTriangleFilled(vec2(midX, dCy - tOff - tSz), vec2(midX - tSz, dCy - tOff + 1), vec2(midX + tSz, dCy - tOff + 1), triCol)
  ui.drawTriangleFilled(vec2(midX, dCy + tOff + tSz), vec2(midX - tSz, dCy + tOff - 1), vec2(midX + tSz, dCy + tOff - 1), triCol)
  ui.drawTriangleFilled(vec2(midX - tOff - tSz, dCy), vec2(midX - tOff + 1, dCy - tSz), vec2(midX - tOff + 1, dCy + tSz), triCol)
  ui.drawTriangleFilled(vec2(midX + tOff + tSz, dCy), vec2(midX + tOff - 1, dCy - tSz), vec2(midX + tOff - 1, dCy + tSz), triCol)

  local _, clkU = UTIL.zoneHit(midX - UTIL.sc(11), dCy - dR, UTIL.sc(22), UTIL.sc(14))
  local _, clkD = UTIL.zoneHit(midX - UTIL.sc(11), dCy + dR - UTIL.sc(14), UTIL.sc(22), UTIL.sc(14))
  local _, clkL = UTIL.zoneHit(midX - dR, dCy - UTIL.sc(11), UTIL.sc(14), UTIL.sc(22))
  local _, clkR = UTIL.zoneHit(midX + dR - UTIL.sc(14), dCy - UTIL.sc(11), UTIL.sc(14), UTIL.sc(22))
  if clkU then SKELETON.dispatch("DPAD_UP")
  elseif clkD then SKELETON.dispatch("DPAD_DOWN")
  elseif clkL then SKELETON.dispatch("DPAD_LEFT")
  elseif clkR then SKELETON.dispatch("DPAD_RIGHT") end

  local selR = UTIL.sc(11)
  local cHov, cClk = UTIL.zoneHit(midX - selR, dCy - selR, selR * 2, selR * 2)
  ui.drawCircleFilled(vec2(midX, dCy), selR, cHov and rgbm(0.10, 0.24, 0.46, 1.0) or rgbm(0.06, 0.09, 0.16, 1.0), 20)
  ui.drawCircle(vec2(midX, dCy), selR, silvRing, 20, 1.2)
  ui.drawCircleFilled(vec2(midX, dCy), UTIL.sc(2.2), rgbm(0.12, 0.56, 1.00, 1.00), 10)
  if cClk then SKELETON.dispatch("DPAD_OK") end


  if navOnly then return end

  local gridY = keyY + navH + UTIL.sc(6)
  local gridH = keyH - navH - UTIL.sc(14)
  local cw, ch = deckW / 3, gridH / 4

  ui.drawRectFilled(vec2(deckL, gridY), vec2(deckR, gridY + gridH), pewterDark, UTIL.sc(9))
  ui.drawRectFilled(vec2(deckL + UTIL.sc(10), gridY + UTIL.sc(10)), vec2(deckR - UTIL.sc(10), gridY + gridH - UTIL.sc(10)), pewterMid, UTIL.sc(8))
  ui.drawRectFilled(vec2(deckL + UTIL.sc(34), gridY + UTIL.sc(26)), vec2(deckR - UTIL.sc(34), gridY + gridH - UTIL.sc(26)), pewterHi, UTIL.sc(8))
  if elGlow > 0.05 then ui.drawRect(vec2(deckL, gridY), vec2(deckR, gridY + gridH), elAura, UTIL.sc(9), 2.8) end
  ui.drawRect(vec2(deckL, gridY), vec2(deckR, gridY + gridH), elCol, UTIL.sc(9), 1.3)

  local waveAmp = UTIL.sc(4.2)
  local spanW = deckW - 4
  for r = 1, 3 do
    local baseY = gridY + r * ch
    for s = 0, 27 do
      drawElLine(
        vec2(deckL + 2 + spanW * (s / 28), baseY - kc.cosWave[s] * waveAmp),
        vec2(deckL + 2 + spanW * ((s + 1) / 28), baseY - kc.cosWave[s + 1] * waveAmp),
        1.2
      )
    end
  end

  local keys = {
    { num = "1", sub = ".@"   }, { num = "2", sub = "ABC"  }, { num = "3", sub = "DEF"  },
    { num = "4", sub = "GHI"  }, { num = "5", sub = "JKL"  }, { num = "6", sub = "MNO"  },
    { num = "7", sub = "PQRS" }, { num = "8", sub = "TUV"  }, { num = "9", sub = "WXYZ" },
    { num = "*", sub = "a/A"  }, { num = "0", sub = "+"    }, { num = "#", sub = "_ -"  }
  }
  for r = 1, 4 do
    for c = 1, 3 do
      local k = keys[(r - 1) * 3 + c]
      local bx = deckL + (c - 1) * cw
      local by = gridY + (r - 1) * ch + ((c == 2) and (-waveAmp * 0.55) or (waveAmp * 0.35))
      local hov, clk = UTIL.zoneHit(bx, gridY + (r - 1) * ch, cw, ch)
      if hov then
        ui.drawRectFilled(vec2(bx + 2, gridY + (r - 1) * ch + 2), vec2(bx + cw - 2, gridY + r * ch - 2), rgbm(0.12, 0.56, 1, 0.20), 4)
      end
      local numM = UTIL.measure(k.num, 13)
      local subM = UTIL.measure(k.sub, 10)
      local ny, sy = by + (ch - numM.y) * 0.5, by + (ch - subM.y) * 0.5 + 1
      if c == 3 then
        UTIL.drawTxt(vec2(bx + UTIL.sc(6), sy), k.sub, elCol, 10)
        UTIL.drawTxt(vec2(bx + cw - numM.x - UTIL.sc(8), ny), k.num, elCol, 13)
      else
        UTIL.drawTxt(vec2(bx + UTIL.sc(8), ny), k.num, elCol, 13)
        UTIL.drawTxt(vec2(bx + UTIL.sc(20), sy), k.sub, elCol, 10)
      end
      if clk then
        if UTIL.handleKeypadChar(k.num) then UTIL.playChirp()
        elseif r == 1 and c == 2 then SKELETON.dispatch("DPAD_UP")
        elseif r == 3 and c == 2 then SKELETON.dispatch("DPAD_DOWN")
        elseif r == 2 and c == 1 then SKELETON.dispatch("DPAD_LEFT")
        elseif r == 2 and c == 3 then SKELETON.dispatch("DPAD_RIGHT")
        elseif r == 2 and c == 2 then SKELETON.dispatch("DPAD_OK")
        else UTIL.playChirp() end
      end
    end
  end
end

SKINS.moto_razr_v3 = {
  name = "Motorola RAZR V3",
  palette = {
    chassisBg     = rgbm(0.76, 0.79, 0.84, 0.99),
    chassisBorder = rgbm(0.16, 0.18, 0.22, 1.00),
    accent        = rgbm(0.12, 0.58, 1.00, 1.00),
    titleText     = rgbm(0.10, 0.12, 0.15, 1.00),
    lcdBg         = rgbm(0.05, 0.12, 0.26, 0.99),
    lcdFlash      = rgbm(0.14, 0.34, 0.62, 1.00),
    lcdBorder     = rgbm(0.04, 0.05, 0.08, 1.00),
    lcdInk        = rgbm(0.95, 0.98, 1.00, 1.00),
    lcdInkDim     = rgbm(0.48, 0.84, 1.00, 0.94)
  },
  metrics = {
    miniW   = 224,
    miniH   = 78,
    miniLcd = { x = 16, y = 26, w = 192, h = 42 },
    fullW   = 222,
    fullH   = 492,
    fullLcd = { x = 27, y = 52, w = 168, h = 154 },
    keypadY = 248,
    navH    = 68,
    keypadH = 216
  },
  drawChassis = razrDrawChassis,
  drawScreen  = razrDrawScreen,
  drawKeypad  = razrDrawKeypad
}


-- === 06. LIFECYCLE & STANDALONE EXPORTS =====================================
UTIL.loadSimSms()
UTIL.loadContacts()
UTIL.setMyNum(IPC.raceMobileMyNum)
if STATE.myNum == "" and not STATE.myNumReqSent then
  STATE.myNumReqSent = true
  UTIL.sendUplinkCmd("!mynum")
end
if ac.onSharedEvent then
  pcall(function()
    ac.onSharedEvent("race.mobile.mynum", function(ev)
      local val = (type(ev) == "table") and (ev.num or ev.raw) or ev
      UTIL.setMyNum(val)
    end)
    ac.onSharedEvent("race.mobile.sms", function(ev)
      local raw = (type(ev) == "table") and ev.raw or ev
      if raw and raw ~= "" then UTIL.ingestIncomingSms(raw) end
    end)
    ac.onSharedEvent("race.mobile.smsack", function(ev)
      local raw = (type(ev) == "table") and ev.raw or ev
      if raw and raw ~= "" then UTIL.ingestSmsAck(raw) end
    end)
  end)
end
for _, list in ipairs({ BOOT.K800_FRAMES, K800_SPRITES, RAZR_SPRITES }) do
  if type(list) == "table" then
    for _, spr in pairs(list) do
      if type(spr) == "table" and spr.rle then
        UTIL.bakeSprite(spr)
      end
    end
  end
end
BOOT.trigger(STORE.skinId)

local API = {}

function API.update(dt)
  local d = dt or 0.016
  STATE.clock = STATE.clock + d
  if STATE.bootTimer > 0 then STATE.bootTimer = math.max(0, STATE.bootTimer - d) end
  if (STATE.oemWaitTimer or 0) > 0 then STATE.oemWaitTimer = math.max(0, STATE.oemWaitTimer - d) end
  if STATE.flashTimer > 0 then STATE.flashTimer = math.max(0, STATE.flashTimer - d) end
  if (STATE.ackTimer or 0) > 0 then STATE.ackTimer = math.max(0, STATE.ackTimer - d) end
  if (STATE.txCooldown or 0) > 0 then STATE.txCooldown = math.max(0, STATE.txCooldown - d) end
  if (STATE.t9Timer or 0) > 0 then
    STATE.t9Timer = math.max(0, STATE.t9Timer - d)
    if STATE.t9Timer == 0 then STATE.t9Key = "" end
  end
  if STORE.skinId == "nokia_3320" and (STATE.bootTimer or 0) <= 0 then
    STATE.nokiaIdleTimer = (STATE.nokiaIdleTimer or 0) + d
  elseif STORE.skinId == "legacy_stock" and (STATE.bootTimer or 0) <= 0 then
    STATE.oemIdleTimer = (STATE.oemIdleTimer or 0) + d
  elseif STORE.skinId == "se_k800i" and STATE.screen == "IDLE" and (STATE.bootTimer or 0) <= 0 then
    STATE.seIdleTimer = (STATE.seIdleTimer or 0) + d
  elseif STORE.skinId == "moto_razr_v3" and (STATE.razrElTimer or 0) > 0 then
    STATE.razrElTimer = math.max(0, STATE.razrElTimer - d)
  end
  if STATE.replyTimer > 0 then STATE.replyTimer = math.max(0, STATE.replyTimer - d) end

  if not STATE.open then
    if STATE.phoneMode == "ADD" then STATE.phoneMode = "LIST" end
    if STATE.editQuickIdx then STATE.editQuickIdx = nil end
    if STATE.smsMode == "DIAL" or STATE.smsMode == "COMPOSE" then
      STATE.smsMode = STATE.smsThread and "THREAD" or "LIST"
    end
  end

  local storedNum = IPC.raceMobileMyNum or ""
  if storedNum ~= "" and storedNum ~= STATE.myNum then
    UTIL.setMyNum(storedNum)
  end

  if STATE.myNum == "" and (STATE.myNumRetries or 0) < 3 then
    STATE.myNumRetryTimer = (STATE.myNumRetryTimer or 8.0) - d
    if STATE.myNumRetryTimer <= 0 then
      STATE.myNumRetries = (STATE.myNumRetries or 0) + 1
      STATE.myNumRetryTimer = 8.0
      UTIL.sendUplinkCmd("!mynum")
    end
  end

  local smsSeqNow = IPC.raceMobileSmsSeq or 0
  if smsSeqNow ~= STATE.lastSmsSeq then
    STATE.lastSmsSeq = smsSeqNow
    if (IPC.raceMobileLastSms or "") ~= "" then
      UTIL.ingestIncomingSms(IPC.raceMobileLastSms)
    end
  end

  local ackSeqNow = IPC.raceMobileAckSeq or 0
  if ackSeqNow ~= STATE.lastAckSeq then
    STATE.lastAckSeq = ackSeqNow
    if (IPC.raceMobileLastAck or "") ~= "" then
      UTIL.ingestSmsAck(IPC.raceMobileLastAck)
    end
  end

  local pingNow = IPC.raceMobilePing or 0
  if pingNow ~= STATE.lastPing then
    STATE.lastPing = pingNow
    STATE.open = not STATE.open
  end
end

function API.toggle()
  STATE.open = not STATE.open
end

function API.drawUI()
  if not STATE.open then return end
  _frameMousePos = ui.mousePos()
  _frameMouseClk = ui.mouseClicked(ui.MouseButton.Left)
  local activeSkin = SKINS[STORE.skinId] or SKINS.legacy_stock
  SKELETON.render(activeSkin)
end

return API
