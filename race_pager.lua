-- ============================================================================
-- [RACE] MOBILE — STANDALONE RETRO HANDSET SKELETON (v0.2.2-themes)
-- Architecture: Strict 6-Table Vertical Stack + Zero HUD Coupling
-- ============================================================================

-- === 01. CONSTANTS & HARDWARE SPECS =========================================
local CFG = {
  BRAND         = "DBWorks",
  MODEL         = "DW-2001",
  VERSION       = "v0.2.2-themes",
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
  raceMobilePing = 0
})

local STORE = ac.storage({
  posX       = 564,
  posY       = 180,
  uiScale    = 1.00,
  skinId     = "legacy_stock",
  alertIdx   = 1,
  keypadMode = 1,
  smsRaw     = "RACE_CTRL|20:30|STAGE CLEAR // STAND BY"
})


local STATE = {
  open        = true,
  expanded    = true,
  lastPing    = IPC.raceMobilePing or 0,
  pos         = vec2(STORE.posX, STORE.posY),
  dragging    = false,
  dragOffset  = vec2(0, 0),
  resizing    = false,
  resizeStart = vec2(0, 0),
  scaleStart  = 1.0,

  screen      = "HOME",
  menuIdx     = 1,
  subIdx      = 1,
  smsThread   = nil,
  callState   = "IDLE",
  callTarget  = "PADDOCK RADIO",
  replyTimer  = 0,
  inbox       = {},
  
  clock       = 0,
  flashTimer  = 0,
  beepCount   = 0,
  statusLine  = "READY // STANDALONE MODE",
  player      = nil,
  bootTimer   = 0,
  bootDur     = 2.6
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

function UTIL.sc(val)
  return val * (STORE.uiScale or 1.0)
end

function UTIL.clampScale(s)
  return math.max(CFG.MIN_SCALE, math.min(CFG.MAX_SCALE, s))
end

function UTIL.zoneHit(x, y, w, h)
  local mp = ui.mousePos()
  local hov = mp.x >= x and mp.x <= (x + w) and mp.y >= y and mp.y <= (y + h)
  return hov, hov and ui.mouseClicked(ui.MouseButton.Left)
end

function UTIL.pickFont(basePx)
  local px = (basePx or 12) * (STORE.uiScale or 1.0)
  if px >= 13 and ui.Font.Main then return ui.Font.Main end
  return ui.Font.Small
end

function UTIL.measure(str, basePx)
  local f = UTIL.pickFont(basePx)
  if f then ui.pushFont(f) end
  local sz = ui.measureText(str or "")
  if f then ui.popFont() end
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

function UTIL.saveSimSms()
  local lines = {}
  for i = 1, math.min(20, #STATE.inbox) do
    local m = STATE.inbox[i]
    local cleanFrom = string.gsub(m.from or "UNK", "[|\n\r]", "")
    local cleanMsg  = string.gsub(m.msg or "", "[|\n\r]", " ")
    table.insert(lines, cleanFrom .. "|" .. (m.time or "00:00") .. "|" .. cleanMsg)
  end
  STORE.smsRaw = table.concat(lines, "\n")
end

function UTIL.loadSimSms()
  STATE.inbox = {}
  local raw = STORE.smsRaw or ""
  for line in string.gmatch(raw, "[^\r\n]+") do
    local f, t, msg = string.match(line, "^([^|]+)|([^|]+)|(.*)$")
    if f and msg then
      table.insert(STATE.inbox, { from = f, time = t, msg = msg })
    end
  end
  if #STATE.inbox == 0 then
    table.insert(STATE.inbox, { from = "RACE_CTRL", time = "20:30", msg = "STAGE CLEAR // STAND BY" })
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

function UTIL.getSmsThreads()
  local map, list = {}, {}
  for _, m in ipairs(STATE.inbox) do
    local th = map[m.from]
    if not th then
      th = { from = m.from, lastTime = m.time, lastMsg = m.msg, msgs = {} }
      map[m.from] = th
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


-- === 03B. AUTHENTIC HANDSET BOOT SEQUENCES ==================================
local BOOT = {}

function BOOT.trigger(skinId)
  local id = skinId or STORE.skinId
  STATE.bootDur = (id == "nokia_3320") and 3.95 or ((id == "legacy_stock") and 2.8 or 2.4)
  STATE.bootTimer = STATE.bootDur
  STATE.screen = "IDLE"
  STATE.smsThread = nil
  if id == "moto_razr_v3" then STATE.razrElTimer = 3.8 end
  if id == "se_k800i" then STATE.seAsleep = false; STATE.seIdleTimer = 0 end
  if id == "nokia_3320" then STATE.nokiaIdleTimer = 0 end
  if id == "legacy_stock" then STATE.oemIdleTimer = 0 end
end

BOOT.NOKIA_FRAMES = {
  { [14]="35.1#", [16]="17.1#", [20]="69.1#", [21]="23.1#3.1#", [22]="18.2#", [25]="27.1#", [26]="15.1#", [29]="83.1#" },
  {
    [8]="8.1#", [9]="3.1#2.2#", [10]="1#1.2#", [11]="3.1#", [13]="40.1#", [14]="40.2#",
    [15]="7.1#19.1#3.1#2.1#1.1#2.1#3.1#", [16]="9.6#1.2#5.1#1.7#",
    [17]="11.14#1.1#1.1#38.3#3.1#9.1#", [18]="12.3#2.9#21.1#18.7#1.2#4.1#",
    [19]="46.1#27.7#2.1#", [20]="38.1#2.5#30.2#1.5#", [21]="25.1#9.1#1.1#45.2#",
    [22]="10.4#1.2#3.2#3.10#1.1#32.1#3.4#2.3#1.1#", [23]="11.1#1.19#1.2#33.16#",
    [24]="14.12#1.1#12.1#24.1#2.1#1.2#1.1#5.5#", [25]="35.1#33.3#1.1#1.2#3.4#",
    [26]="27.2#1.1#1.4#31.9#1.2#1.4#", [27]="2.1#9.1#4.2#1.6#1.6#34.1#2.1#9.4#",
    [28]="5.20#2.1#1.4#32.1#1.1#10.6#", [29]="5#1.1#1.1#3.3#5.1#6.2#1.1#42.3#1.6#",
    [30]="4.1#2.1#7.2#1.8#47.5#5.1#", [31]="3#1.1#2.6#57.4#", [32]="6#"
  },
  {
    [7]="12.2#", [8]="8.1#", [9]="6.2#1.1#", [10]="5.1#", [11]="3.2#",
    [15]="45.1#18.2#1.1#1.2#", [16]="9.1#2.1#8.1#18.1#1.1#22.4#2.1#1.5#2.2#",
    [17]="6.1#3.2#19.1#2.1#2.1#39.1#1.5#2.3#", [18]="9.1#2.9#1.4#1.3#1.2#41.9#",
    [19]="14.16#47.6#", [20]="65.1#1.1#1.1#1.5#3.1#1.3#",
    [21]="44.1#1.2#15.17#1.3#", [22]="10.1#26.2#1.2#27.1#6.8#",
    [23]="6.3#1.1#1.2#2.2#3.2#1.2#1.1#1.2#1.3#1.4#24.3#6.1#2.1#1.2#1.1#",
    [24]="5.1#1.24#1.6#26.2#1.1#2.3#4.5#", [25]="3.2#1.1#1.2#3.2#1.3#1.1#1.1#1.2#8.2#3.2#22.1#12.5#",
    [26]="31.1#1.1#1.1#1.2#1.1#34.2#1.1#1.2#", [27]="1#1.1#26.1#1.1#1.4#1.1#32.4#1.3#1.4#",
    [28]="3.1#3.1#1.1#1.3#2.2#1.12#1.2#34.7#7.2#", [29]="3#1.18#1.2#1.1#1.1#1.3#",
    [30]="1#1.2#1.2#1.2#7.2#2.1#1.6#", [31]="1#1.1#1.1#2.1#2.14#", [32]="9#"
  },
  {
    [7]="17.2#", [9]="12.4#", [10]="9.1#1.1#", [12]="7.1#",
    [15]="63.2#1.1#1.1#", [16]="64.2#1.5#2.2#", [17]="9.1#8.2#28.1#19.2#1.4#",
    [18]="45.1#23.1#2.6#", [19]="12.6#2.2#1.2#16.2#3.1#13.6#2.1#1.2#1.2#1.3#",
    [20]="8.1#2.9#1.1#1.1#1.2#1.5#1.4#1.2#27.1#1.4#1.6#", [21]="13.25#34.12#",
    [22]="25.1#2.1#32.2#1.1#3.1#1.2#1.1#2.8#", [23]="46.2#2.3#7.2#2.4#2.1#1.4#1.3#1.3#",
    [24]="7.1#1.1#2.1#1.2#2.5#17.1#1.1#2.1#27.5#2.2#", [25]="1#1.21#1.2#2.2#5.2#2.9#27.6#",
    [26]="3#1.2#1.35#2.3#20.5#1.2#1.1#1.1#1.3#1.", [27]="1.1#1.4#1.2#1.1#2.1#7.3#2.5#3.3#1.1#32.6#1.1#",
    [28]="2.1#1.1#1.1#27.1#2.1#1.2#2.1#36.2#1.1#", [29]="2#6.1#5.2#1.1#1.2#5.1#2.1#1.3#1.3#44.2#",
    [30]="3#1.4#1.23#1.5#", [31]="2#1.3#1.7#1.6#1.4#1.1#1.6#", [32]="4#1.6#1.19#"
  },
  {
    [6]="24.1#", [8]="13.2#5.1#", [9]="16.1#", [10]="14.2#", [11]="12.1#1.1#", [13]="11.1#",
    [14]="60.5#1.1#", [15]="60.1#1.1#1.3#1.2#1.1#6.1#", [16]="58.15#4.1#",
    [17]="59.4#1.6#1.3#", [18]="18.2#44.2#1.5#1.3#", [19]="22.1#43.1#2.10#",
    [20]="9.1#5.2#2.1#1.1#5.1#1.1#20.1#2.1#4.2#1.1#1.1#4.4#1.8#",
    [21]="6.1#4.1#1.2#1.9#1.2#16.1#2.3#9.1#1.4#1.2#2.1#1.2#1.9#",
    [22]="9.2#2.1#2.1#1.26#26.1#3.5#1.4#", [23]="9.1#15.1#1.14#1.30.3#1.2#1.4#",
    [24]="3.2#1.1#5.1#42.1#8.1#3.1#1.4#1.3#1.1#1.3#",
    [25]="1.2#2.2#1.2#1.4#2.2#2.2#1.1#4.1#21.1#2.1#9.13#1.2#1.2#1.",
    [26]="2#1.25#1.3#2.1#5.2#2.1#3.5#21.5#1.4#", [27]="1.29#1.7#1.11#27.3#1.3#",
    [28]="1.9#1.2#1.2#6.1#2.1#1.1#1.2#1.1#1.1#1.3#1.7#32.3#",
    [29]="1#1.1#1.1#1.1#2.1#2.1#1.1#15.1#2.3#1.2#1.8#", [30]="24#2.4#2.1#2.6#",
    [31]="22#1.3#1.1#1.7#1.3#", [32]="19#1.10#1.7#"
  },
  {
    [7]="30.1#", [8]="30.1#", [9]="20.1#6.2#", [10]="25.1#", [11]="13.1#6.1#1.2#",
    [12]="18.1#2.1#", [13]="18.2#", [14]="14.1#2.2#37.1#", [15]="56.2#1.1#1.1#3.1#",
    [16]="54.12#2.1#1.1#1.2#", [17]="19.1#35.17#7.1#", [18]="61.7#3.2#", [19]="64.4#",
    [20]="55.1#1.1#1.1#1.3#1.1#1.5#", [21]="26.1#37.1#1.1#1.9#1.1#",
    [22]="1.1#8.2#3.2#5.1#1.2#2.1#35.1#1.1#4.10#", [23]="1#1.1#1.1#1.2#1.2#2.3#1.1#2.6#1.2#2.1#1.1#34.5#2.2#1.6#",
    [24]="1#1.4#1.3#1.2#2.2#2.1#1.6#1.2#1.1#1.2#22.1#2.1#1.1#4.3#2.9#",
    [25]="1.3#1.2#2.1#1.2#1.2#11.1#1.5#1.8#4.1#1.2#1.4#1.3#1.1#2.7#1.3#1.8#",
    [26]="2#1.1#1.4#1.2#1.1#2.2#1.1#1.1#9.1#1.3#1.4#1.16#1.4#5.5#1.1#1.8#",
    [27]="26#1.1#2.1#10.2#1.3#14.2#11.10#", [28]="1.1#1.1#1.5#1.19#1.3#24.4#15.7#",
    [29]="6#1.1#1.3#1.4#1.6#1.7#1.1#1.3#1.1#4.1#1.1#4.2#1.4#23.3#",
    [30]="10#1.2#2.3#2.11#11#1.14#", [31]="25#9.1#2.5#1.4#1.6#", [32]="4.18#1.5#1.6#1.4#1.11#"
  },
  {
    [7]="38.1#", [9]="34.1#", [11]="15.1#12.3#", [12]="24.4#", [13]="21.1#1.2#", [14]="23.1#",
    [15]="47.11#2.1#", [16]="47.12#2.2#2.1#", [17]="49.17#1.1#1.1#", [18]="53.17#",
    [19]="48.1#1.9#", [20]="49.11#", [21]="4.1#31.1#20.1#1.5#4.1#",
    [22]="2.1#2.2#55.11#", [23]="2#1.2#1.1#1.5#11.2#1.1#1.1#25.5#2.1#1.3#1.1#1.8#1.2#1.1#",
    [24]="1.26#1.1#1.1#32.2#1.4#1.13#", [25]="6#2.7#1.5#1.3#1.4#2.2#32.1#1.14#",
    [26]="1.17#1.2#1.2#1.2#1.1#1.7#1.1#31.15#", [27]="3#1.19#10.8#1.2#31.9#",
    [28]="5#1.16#1.6#8.1#1.8#1.5#1.5#1.3#1.1#14.5#", [29]="32#1.1#7.1#3.10#1.5#1.3#18.1#",
    [30]="1.34#1.1#11.2#4.6#1.2#", [31]="6.20#5.1#1.7#2.1#14.4#2.3#", [32]="11.21#1.1#1.1#1.9#1.16#"
  },
  {
    [9]="39.2#", [10]="29.1#", [11]="35.2#", [12]="29.1#1.3#", [13]="26.2#1.2#", [14]="23.1#",
    [16]="26.1#", [17]="26.1#13.14#1.2#", [18]="40.20#1.1#", [19]="45.1#2.15#",
    [20]="43.1#2.12#1.1#1.1#1.1#", [21]="42.10#", [22]="5.1#1.1#1.1#2.2#36.3#",
    [23]="3.2#1.4#1.1#1.2#1.2#1.1#33.4#1.1#1.2#1.2#", [24]="4.2#1.9#1.2#2.1#2.1#1.1#22.12#1.7#1.1#2.2#1.5#",
    [25]="35#19.1#7.2#1.2#1.16#", [26]="1#1.9#1.10#1.9#1.1#1.1#1.1#25.19#",
    [27]="19#1.5#1.1#1.1#1.8#1.2#31.12#", [28]="24#2.2#4.1#2.1#1.4#1.2#1.1#30.8#",
    [29]="27#1.2#1.1#5.1#1.9#", [30]="5.29#4.1#1.2#1.1#1.13#2.3#1.1#1.1#",
    [31]="10.15#1.2#1.1#1.5#1.1#5.1#2.17#1.1#", [32]="13.18#1.2#1.5#1.1#1.1#10.1#1.2#1.2#1.1#3.1#"
  },
  {
    [8]="45.1#", [9]="42.1#1.1#", [10]="32.1#9.1#", [11]="36.1#3.2#", [12]="33.1#1.2#",
    [13]="26.1#3.1#1.1#", [14]="28.3#", [16]="52.1#", [17]="42.1#2.1#",
    [18]="34.2#2.5#1.2#1.6#1.1#", [19]="35.22#", [20]="37.4#1.16#", [21]="40.14#",
    [22]="13.1#28.4#", [23]="3.1#2.1#1.5#2.1#1.1#26.1#33.1#1.1#",
    [24]="5.13#1.2#2.1#3.1#1.2#16.3#2.2#4.2#1.2#2.1#2.1#1.1#2.8#",
    [25]="1#1.29#1.2#2.2#8.7#7.24#", [26]="4#1.18#1.2#1.5#1.4#10.1#2.5#1.1#7.1#1.18#5.1#",
    [27]="6#1.15#1.2#1.2#1.7#1.2#1.1#1.1#13.1#1.1#13.6#", [28]="23#1.1#1.2#1.1#5.8#",
    [29]="34#6.2#1.4#", [30]="8.24#1.3#6.8#1.2#", [31]="13.12#1.2#1.10#7.16#1.3#3.1#",
    [32]="16.5#1.9#1.1#3.5#1.2#8.4#1.2#1.4#1.6#"
  },
  {
    [8]="46.1#", [10]="35.1#8.1#", [11]="41.2#", [12]="33.1#1.1#1.2#1.1#", [13]="34.3#",
    [14]="31.1#2.1#", [17]="44.2#", [18]="35.1#2.1#2.6#", [19]="37.14#",
    [20]="10.1#27.1#1.12#", [21]="11.1#4.1#26.3#28.1#", [22]="10.2#1.2#58.1#3.3#3.1#",
    [23]="6.7#2.4#12.1#8.1#11.1#2.1#1.2#2.1#2.1#1.2#1.7#1.4#1.",
    [24]="3.1#1.2#1.15#1.4#1.2#1.2#4.2#1.5#1.28#1.8#",
    [25]="1.2#1.13#1.3#1.5#1.9#1.1#1.1#1.1#18.1#21#",
    [26]="25#2.3#1.14#1.12.2#1.2#1.2#1.3#12.1#", [27]="24#1.5#1.1#7.7#",
    [28]="8#1.18#1.2#1.3#1.2#4.1#1.4#", [29]="7.27#1.4#1.2#4.9#18.1#",
    [30]="13.8#1.2#1.2#1.3#2.1#1.1#1.3#1.1#6.3#1.21#",
    [31]="16.10#1.3#1.2#2.1#4.6#11.3#1.2#1.2#1.3#1.1#",
    [32]="24.14#2.1#1.9#9.2#2.1#1.3#2.9#"
  }
}


BOOT.NOKIA_FRAMES[11] = {
  [6]="46.1#", [8]="47.1#", [9]="46.1#", [10]="34.1#1.1#7.2#", [11]="42.2#", [12]="34.1#1.1#1.3#",
  [13]="31.1#4.1#", [14]="34.2#", [15]="33.1#12.3#", [16]="33.1#7.2#1.1#", [17]="35.2#1.1#1.1#1.2#",
  [18]="36.4#1.3#1.1#", [19]="39.9#", [20]="42.8#", [21]="44.1#", [22]="63.1#3.2#3.2#",
  [23]="54.5#1.3#1.1#1.5#1.5#2.1#", [24]="6.1#1.1#1.1#1.2#1.4#2.14.1#7.1#2.9#1.4#1.6#1.15#",
  [25]="9.9#1.3#1.5#1.1#1.1#2.1#1.46#", [26]="1.1#2.1#1.5#1.7#2.2#1.1#1.13#1.9#6.2#1.16#3.7#",
  [27]="26#1.1#1.1#1.1#1.17#24.2#7.1#", [28]="27#1.1#1.1#1.1#1.2#1.1#2.10#1.20.3#7.1#",
  [29]="35#1.1#1.1#1.3.5#1.7#1.3#1.1#2.1#1.1#1.1#1.1#", [30]="8.34#1.2#9.24#",
  [31]="14.15#1.1#1.1#1.2#1.10#7.1#1.1#1.1#5.1#1.2#1.4#1.2#",
  [32]="20.13#1.3#5.3#1.6#1.8.2#1.2#1.7#"
}
BOOT.NOKIA_FRAMES[12] = {
  [10]="38.1#", [11]="39.1#2.2#", [12]="35.2#1.3#", [13]="34.1#", [14]="32.1#1.1#11.3#",
  [15]="35.1#4.3#", [16]="36.1#2.2#", [17]="37.3#1.1#2.1#", [18]="39.6#", [19]="41.5#",
  [20]="68.1#", [21]="63.1#1.4#1.1#1.1#2.1#", [22]="14.2#38.2#1.2#1.6#2.11#1.2#1.",
  [23]="12.2#1.3#3.1#12.1#10.18#1.19#", [24]="2.1#6.12#1.4#1.1#3.1#2.6#1.43#",
  [25]="1#1.1#1.1#2.5#1.13#1.1#1.24#1.2#1.2#1.1#2.3#1.12#",
  [26]="1#1.1#1.1#2.2#1.2#1.4#1.3#1.1#1.5#1.2#1.3#1.1#1.10#1.1#1.21.1#1.1#3.1#1.",
  [27]="1.25#1.1#1.3#1.8.13#15.1#1.3#1.2#5.1#", [28]="29#1.1#1.4#1.1#1.1#2.3#1.24#1.8#5.",
  [29]="49#7.1#1.2#1.5#1.9#1.2#5.", [30]="8.40#1.2#16.1#1.9#6.",
  [31]="14.14#1.2#1.2#1.2#6.1#2.7#2.9.2#1.5#11.", [32]="20.15#1.3#1.1#1.1#6.22#13."
}
BOOT.NOKIA_FRAMES[13] = {
  [9]="40.1#6.1#", [10]="38.1#5.2#", [11]="41.2#", [12]="38.2#", [13]="37.1#", [14]="34.3#",
  [15]="35.5#", [16]="38.2#1.2#", [17]="38.4#", [18]="40.6#", [20]="12.1#55.1#2.2#",
  [21]="59.1#2.1#3.1#1.1#1.1#1.2#", [22]="7.1#3.1#35.11#1.1#2.5#1.4#1.6#",
  [23]="6.1#3.1#1.1#4.1#2.1#11.1#1.1#8.40#", [24]="1.1#7.3#1.4#1.6#1.4#1.1#1.6#1.16#2.17#1.9#",
  [25]="1.1#1.1#1.1#2.2#1.7#1.4#2.1#1.3#1.2#1.16#1.2#19.2#1.10#",
  [26]="2.1#3.1#1.3#1.12#1.2#1.5#1.3#1.1#1.14#13.2#1.5#1.1#1.6#",
  [27]="4#1.24#1.4#5.23#1.1#1.6#1.8#4.", [28]="1.35#2.3#1.7#9.1#1.1#1.5#1.5#1.4#6.",
  [29]="50#1.1#13.1#1.2#1.4#10.", [30]="8.26#1.2#6.15#4.3#1.5#13.",
  [31]="13.21#4.1#2.3#1.24#15.", [32]="20.19#1.16#2.2#24."
}
BOOT.NOKIA_FRAMES[14] = {
  [9]="46.1#2.1#", [11]="39.1#5.1#", [12]="40.1#1.2#", [13]="37.1#", [14]="37.1#", [15]="35.5#",
  [16]="37.3#1.2#", [17]="39.4#", [18]="43.2#", [19]="42.4#", [20]="65.1#2.2#",
  [21]="59.2#2.2#1.1#2.3#1.1#1.1#", [22]="7.1#3.1#38.9#2.9#1.9#",
  [23]="14.1#7.1#23.29#2.4#", [24]="10.1#2.1#1.3#1.3#1.1#2.2#1.2#1.1#1.1#8.10#1.1#1.9#3.16#",
  [25]="8.2#1.11#1.1#2.3#1.2#1.3#3.15#14.5#1.10#",
  [26]="8.12#1.5#1.1#1.2#5.4#1.4#1.6#1.4#1.1#1.2#1.1#1.3#1.2#1.4#5.3#",
  [27]="2.1#1.1#2.1#1.13#1.6#2.1#7.8#4.1#5.8#1.8#10.",
  [28]="2#1.31#1.6#1.7#12.1#1.1#1.1#1.6#13.", [29]="50#1.1#1.1#1.1#1.1#1.11#14.",
  [30]="8.22#13.21#20.", [31]="13.20#1.1#2.1#1.1#2.2#1.13#26.", [32]="20.34#30."
}
BOOT.NOKIA_FRAMES[15] = {
  [11]="47.1#", [12]="41.1#1.3#", [13]="38.1#1.2#", [14]="37.2#", [15]="35.3#2.2#", [16]="36.3#2.2#",
  [17]="39.3#1.1#", [18]="42.3#", [19]="43.3#", [20]="44.1#21.2#2.2#",
  [21]="59.1#5.1#1.4#1.1#1.4#1.2#", [22]="52.1#1.2#1.3#1.4#1.8#1.4#1.3#",
  [23]="7.1#2.1#1.1#2.1#23.1#9.30#1.3#", [24]="6.1#1.5#1.3#2.3#1.1#2.1#2.1#2.1#1.1#1.1#7.6#1.3#7.10#1.10#",
  [25]="7.11#1.3#1.3#2.3#1.5#1.5#9#13.1#1.3#1.12#",
  [26]="1.1#1.6#1.5#1.5#1.3#2.1#4.1#1.1#1.1#4.6#1.7#1.5#1.2#1.9#7.3#",
  [27]="2#1.3#1.19#3.1#1.1#1.4#1.8#9.3#1.4#1.4#16.", [28]="24#1.4#1.3#1.13#12.2#1.4#18.",
  [29]="54#1.9#20.", [30]="8.27#13.10#26.", [31]="13.20#1.1#1.1#1.15#29.", [32]="20.29#35."
}
BOOT.NOKIA_FRAMES[16] = {
  [11]="44.1#", [12]="44.1#1.1#", [13]="39.1#1.3#1.2#", [14]="37.1#1.1#", [15]="36.1#1.2#",
  [16]="37.4#", [17]="39.1#1.1#37.1#", [18]="42.3#", [19]="42.2#", [20]="44.2#24.1#",
  [21]="59.1#7.1#1.3#2.1#3.1#1.2#", [22]="52.1#1.24#1.2#1.1#",
  [23]="8.1#9.2#20.1#9.9#1.7#1.5#1.1#1.4#1.3#", [24]="6.1#2.7#1.2#1.3#2.2#3.2#2.5#1.7#7#9.18#1.1#",
  [25]="4.1#2.8#1.2#1.3#1.5#2.4#1.5#6.7#10.1#1.2#1.1#1.14#",
  [26]="1.1#1.1#1.2#1.3#1.9#1.2#1.1#1.2#2.1#1.6#5.10#1.3#1.1#1.2#1.7#10.3#",
  [27]="1.2#1.1#1.21#5.1#1.1#1.2#4.5#8.10#19.", [28]="24#1.1#1.2#1.1#1.3#1.1#1.5#1.3#10.1#1.3#22.",
  [29]="60#24.", [30]="8.28#11.9#28.", [31]="13.12#1.3#1.1#5.2#1.10#34.", [32]="20.17#1.8#38."
}
BOOT.NOKIA_FRAMES[17] = {
  [11]="44.1#2.1#", [12]="40.1#2.1#1.2#", [13]="42.2#", [14]="38.1#2.1#", [15]="37.1#3.1#",
  [16]="36.5#", [17]="39.1#1.2#38.1#", [18]="42.3#4.1#", [19]="43.3#", [20]="15.1#29.1#21.1#4.1#",
  [21]="66.2#1.1#1.3#2.1#", [22]="6.1#45.3#3.2#2.3#1.14#2.1#",
  [23]="8.2#4.1#4.1#2.1#4.1#13.1#8.1#1.18#1.3#1.8#", [24]="6.1#3.6#1.2#1.5#2.1#1.2#2.1#5.1#1.6#7#2.2#2.2#1.21#",
  [25]="7.14#1.4#1.3#2.8#5.8#12.5#1.13#", [26]="2.1#1.3#1.10#1.3#1.1#1.2#2.1#2.1#1.1#1.3#4.5#1.1#2.5#1.1#1.4#1.5#10.4#",
  [27]="1.1#1.1#2.19#8.4#6.4#8.6#1.4#18.", [28]="30#1.2#1.15#2.1#2.1#2.2#22.",
  [29]="8#1.27#1.16#1.6#24.", [30]="8.19#1.4#1.4#10.9#28.", [31]="13.15#10.1#4.6#35.", [32]="20.26#38."
}
BOOT.NOKIA_FRAMES[18] = {
  [11]="44.1#2.1#", [12]="43.1#1.2#", [13]="42.2#", [14]="38.1#2.1#", [15]="37.1#3.1#",
  [16]="36.5#", [17]="39.1#1.2#38.1#", [18]="42.3#4.1#", [19]="43.3#", [20]="15.1#29.1#21.1#",
  [21]="66.2#1.1#1.3#2.1#", [22]="6.1#46.2#3.2#2.3#1.14#",
  [23]="8.2#4.1#4.1#2.1#4.1#13.1#8.1#1.18#1.3#1.8#", [24]="6.1#4.5#1.2#1.5#2.1#1.2#2.1#5.1#1.6#7#6.2#1.21#",
  [25]="7.14#1.4#1.3#2.8#5.8#12.5#1.13#", [26]="2.1#1.3#1.10#1.3#1.1#1.2#2.1#2.1#1.1#1.3#4.2#1.2#1.1#1.5#1.1#1.4#1.5#10.4#",
  [27]="1.1#1.1#2.19#8.4#6.4#8.6#1.4#18.", [28]="30#1.2#1.15#2.1#2.1#2.2#22.",
  [29]="8#1.27#1.16#1.6#24.", [30]="8.19#1.4#1.4#8.1#1.9#28.", [31]="13.15#10.1#4.6#35.",
  [32]="20.26#38.", [39]="5.1#1.2#7.2#5.1#2.2#1.1#1.1#2.2#4.1#9.3#4.2#11.1#2.1#",
  [40]="6.1#2.2#6.2#2.2#11.1#1.1#4.1#6.1#9.2#9.2#1.2#", [41]="4.1#2.1#3.1#4.2#3.1#1.2#11.1#2.2#4.2#10.1#10.1#5.1#",
  [42]="4.1#2.1#3.2#2.1#1.2#2.4#8.1#2.1#4.1#3.4#9.2#8.3#2.1#1.1#",
  [43]="7.1#5.1#1.2#1.1#5.1#8.1#1.2#2.1#2.1#7.1#5.2#1.1#4.3#2.1#1.1#4.1#",
  [44]="4.1#1.2#6.2#2.1#3.3#2.2#1.3#2.1#3.1#1.1#8.2#4.1#1.2#3.1#1.1#11.2#"
}
BOOT.NOKIA_FRAMES[19] = {
  [11]="44.1#2.1#", [12]="40.1#2.1#1.2#", [13]="42.2#", [14]="38.1#2.1#", [15]="37.1#3.1#",
  [16]="36.5#", [17]="39.1#1.2#38.1#", [18]="42.3#4.1#", [19]="43.3#", [20]="15.1#29.1#21.1#",
  [21]="66.2#1.1#1.3#2.1#", [22]="53.2#3.2#2.3#1.14#",
  [23]="8.2#4.1#4.1#2.1#18.1#8.1#1.18#1.3#1.8#", [24]="6.1#3.6#1.2#1.5#2.1#1.2#2.1#5.1#1.6#7#3.1#2.2#1.21#",
  [25]="7.14#1.4#1.3#2.8#5.8#12.5#1.13#", [26]="2.1#1.3#1.10#1.3#1.1#1.2#2.1#2.1#1.1#1.3#4.2#1.2#1.1#1.5#1.1#1.4#1.5#10.4#",
  [27]="1.1#1.1#2.19#8.4#6.4#8.6#1.4#18.", [28]="30#1.2#1.15#2.1#2.1#2.2#22.",
  [29]="8#1.27#1.16#1.6#24.", [30]="8.19#1.4#1.4#10.9#28.", [31]="14.14#10.1#4.6#35.",
  [32]="20.26#38.", [39]="4.7#5.3#3.14#3.4#6.5#2.4#8.6#",
  [40]="4.8#4.3#2.4#8.4#2.3#4.5#5.4#7.9#", [41]="4.4#1.5#2.3#2.4#8.4#2.4#1.5#7.4#6.4#2.5#",
  [42]="4.4#3.8#2.4#8.4#2.4#1.5#7.4#5.13#", [43]="4.4#4.7#2.4#8.4#2.4#3.5#5.4#3.16#",
  [44]="4.4#5.6#3.14#3.3#7.5#2.4#2.4#10.5#"
}

function BOOT.drawRle84(sparseRows, x0, y0, px, ink)
  for r, line in pairs(sparseRows) do
    local col = 0
    local py = y0 + (r - 1) * px
    for cntStr, ch in string.gmatch(line, "(%d+)([.#])") do
      local cnt = tonumber(cntStr) or 0
      if ch == "#" and cnt > 0 then
        ui.drawRectFilled(vec2(x0 + col * px, py), vec2(x0 + (col + cnt) * px, py + px), ink, 0)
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
  local midX = lcdX + lcdW * 0.5

  ui.drawRectFilled(vec2(lcdX, lcdY), vec2(lcdX + lcdW, lcdY + lcdH), bgCol, 0)
  ui.drawRectFilled(vec2(lcdX + UTIL.sc(8), lcdY + UTIL.sc(7)), vec2(lcdX + lcdW - UTIL.sc(8), lcdY + lcdH - UTIL.sc(7)), glowCol, UTIL.sc(3))
  local shdW = math.max(2, math.floor(UTIL.sc(2.8)))
  ui.drawRectFilled(vec2(lcdX, lcdY), vec2(lcdX + lcdW, lcdY + shdW), shdCol, 0)
  ui.drawRectFilled(vec2(lcdX, lcdY + shdW), vec2(lcdX + shdW, lcdY + lcdH), shdCol, 0)
  ui.drawRect(vec2(lcdX, lcdY), vec2(lcdX + lcdW, lcdY + lcdH), ink, 0, 1.0)
  if p < 0.12 then return end

  if p < 0.62 then
    local frames = {
      {
        "......##......", "....######....", "..##..##..##..", "##############",
        "..##..##..##..", "....######....", "......##......"
      },
      {
        "......##......", "....######....", "..###.##.###..", "##############",
        "..###.##.###..", "....######....", "......##......"
      },
      {
        "......##......", "....######....", "..####..####..", "##############",
        "..####..####..", "....######....", "......##......"
      },
      {
        "......##......", "....######....", "..##..##..##..", "##############",
        "..##..##..##..", "....######....", "......##......"
      },
      {
        "......##......", "....######....", "..#..####..#..", "##############",
        "..#..####..#..", "....######....", "......##......"
      },
      {
        "......##......", "....######....", "..#...##...#..", "##############",
        "..#...##...#..", "....######....", "......##......"
      }
    }
    local fIdx = (math.floor(((p - 0.12) / 0.50) * 18) % 6) + 1
    local grid = frames[fIdx]
    local px = math.max(2, math.floor(UTIL.sc(3.2)))
    local gx = midX - 7 * px
    local gy = lcdY + UTIL.sc(20)
    for r, row in ipairs(grid) do
      for c = 1, 14 do
        if string.sub(row, c, c) == "#" then
          ui.drawRectFilled(vec2(gx + (c - 1) * px, gy + (r - 1) * px), vec2(gx + c * px, gy + r * px), ink, 0)
        end
      end
    end
    local bootM = UTIL.measure("INITIALIZING...", 9)
    UTIL.drawTxt(vec2(midX - bootM.x * 0.5, gy + 7 * px + UTIL.sc(8)), "INITIALIZING...", ink, 9)
  else
    local bM = UTIL.measure("DBWorks", 14)
    local boxW = bM.x + UTIL.sc(14)
    local boxY = lcdY + UTIL.sc(16)
    ui.drawRectFilled(vec2(midX - boxW * 0.5, boxY), vec2(midX + boxW * 0.5, boxY + UTIL.sc(19)), ink, 0)
    UTIL.drawTxt(vec2(midX - bM.x * 0.5, boxY + UTIL.sc(2)), "DBWorks", glowCol, 14)
    local sM = UTIL.measure("DW-2001 // READY", 10)
    UTIL.drawTxt(vec2(midX - sM.x * 0.5, boxY + UTIL.sc(26)), "DW-2001 // READY", ink, 10)

    local wipe = math.min(1.0, (p - 0.62) / 0.24)
    if wipe < 1.0 then
      local strips = 8
      local sh = (lcdH - UTIL.sc(12)) / strips
      for s = 0, strips - 1 do
        local sy = lcdY + UTIL.sc(6) + s * sh
        local cover = sh * (1.0 - wipe)
        ui.drawRectFilled(vec2(lcdX + UTIL.sc(6), sy), vec2(lcdX + lcdW - UTIL.sc(6), sy + cover), ink, 0)
      end
    end
  end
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

    local px = UTIL.sc(1.7)
    local gx = lcdX + (lcdW - 84 * px) * 0.5
    local gy = lcdY + (lcdH - 48 * px) * 0.5
    local elapsed = STATE.bootDur - STATE.bootTimer
    if elapsed < 0.35 then
      local sweep = math.floor((elapsed / 0.35) * 48)
      ui.drawRectFilled(vec2(gx, gy), vec2(gx + 84 * px, gy + sweep * px), pal.lcdInk, 0)
    else
      local animT = math.min(1.0, (elapsed - 0.35) / 1.60)
      local fIdx = math.min(19, math.floor(animT * 18) + 1)
      BOOT.drawRle84(BOOT.NOKIA_FRAMES[fIdx], gx, gy, px, pal.lcdInk)
    end
  elseif id == "se_k800i" then
    ui.drawRectFilled(vec2(lcdX, lcdY), vec2(lcdX + lcdW, lcdY + lcdH), rgbm(0.03, 0.09, 0.20, 1.0), 0)
    local orbR = UTIL.sc(14 + math.sin(p * math.pi) * 6)
    ui.drawCircleFilled(vec2(midX, midY - UTIL.sc(16)), orbR, rgbm(0.18, 0.78, 0.42, 0.85), 20)
    ui.drawCircle(vec2(midX, midY - UTIL.sc(16)), orbR + UTIL.sc(3), pal.lcdInk, 20, 1.4)
    local m = UTIL.measure("Sony Ericsson", 12)
    UTIL.drawTxt(vec2(midX - m.x * 0.5, midY + UTIL.sc(8)), "Sony Ericsson", pal.lcdInk, 12)
    local bw = (lcdW - UTIL.sc(36)) * math.min(1, p * 1.15)
    ui.drawRect(vec2(lcdX + UTIL.sc(18), midY + UTIL.sc(28)), vec2(lcdX + lcdW - UTIL.sc(18), midY + UTIL.sc(34)), pal.accent, 2, 1.0)
    ui.drawRectFilled(vec2(lcdX + UTIL.sc(19), midY + UTIL.sc(29)), vec2(lcdX + UTIL.sc(19) + bw, midY + UTIL.sc(33)), pal.accent, 1)
  elseif id == "moto_razr_v3" then
    ui.drawRectFilled(vec2(lcdX, lcdY), vec2(lcdX + lcdW, lcdY + lcdH), rgbm(0.02, 0.07, 0.18, 1.0), 0)
    local r = UTIL.sc(16)
    ui.drawCircle(vec2(midX, midY - UTIL.sc(14)), r, pal.accent, 20, 1.8)
    ui.drawLine(vec2(midX - r * 0.55, midY - UTIL.sc(8)), vec2(midX - r * 0.25, midY - UTIL.sc(22)), pal.lcdInk, 1.6)
    ui.drawLine(vec2(midX - r * 0.25, midY - UTIL.sc(22)), vec2(midX, midY - UTIL.sc(12)), pal.lcdInk, 1.6)
    ui.drawLine(vec2(midX, midY - UTIL.sc(12)), vec2(midX + r * 0.25, midY - UTIL.sc(22)), pal.lcdInk, 1.6)
    ui.drawLine(vec2(midX + r * 0.25, midY - UTIL.sc(22)), vec2(midX + r * 0.55, midY - UTIL.sc(8)), pal.lcdInk, 1.6)
    local hm = UTIL.measure("HELLOMOTO", 12)
    UTIL.drawTxt(vec2(midX - hm.x * 0.5, midY + UTIL.sc(10)), "HELLOMOTO", pal.accent, 12)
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
    return
  elseif action == "HOME" then
    if (STORE.skinId == "nokia_3320" or STORE.skinId == "se_k800i" or STORE.skinId == "legacy_stock") and STATE.screen == "HOME" then
      STATE.screen = "IDLE"
      STATE.seAsleep = false
    else
      STATE.screen = "HOME"
    end
    STATE.subIdx = 1
    return
  elseif action == "CALL" then
    if STATE.callState == "IDLE" then
      STATE.callState = "RINGING"
      STATE.screen = "PHONE"
      STATE.statusLine = "DIALING " .. STATE.callTarget .. "..."
    elseif STATE.callState == "RINGING" then
      STATE.callState = "CONNECTED"
      STATE.statusLine = "CONNECTED: " .. STATE.callTarget
    end
    return
  elseif action == "END" then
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
        if app then STATE.screen = string.upper(app.id); STATE.subIdx = 1 end
      elseif action == "SOFTKEY_R" then
        STATE.screen = "IDLE"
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
    local peers = { "PADDOCK RADIO", "DBWORKS [HOST]", "MARCO_RALLY" }
    if action == "DPAD_UP" then
      STATE.subIdx = (STATE.subIdx > 1) and (STATE.subIdx - 1) or #peers
      STATE.callTarget = peers[STATE.subIdx]
    elseif action == "DPAD_DOWN" then
      STATE.subIdx = (STATE.subIdx < #peers) and (STATE.subIdx + 1) or 1
      STATE.callTarget = peers[STATE.subIdx]
    elseif action == "SOFTKEY_L" or action == "DPAD_OK" then
      SKELETON.dispatch("CALL")
    elseif action == "SOFTKEY_R" then
      STATE.screen = "HOME"
    end

  elseif STATE.screen == "SMS" then
    local threads, threadMap = UTIL.getSmsThreads()
    if not STATE.smsThread then
      local n = math.max(1, #threads)
      if action == "DPAD_UP" then
        STATE.subIdx = (STATE.subIdx > 1) and (STATE.subIdx - 1) or n
      elseif action == "DPAD_DOWN" then
        STATE.subIdx = (STATE.subIdx < n) and (STATE.subIdx + 1) or 1
      elseif action == "SOFTKEY_L" or action == "DPAD_OK" then
        local picked = threads[STATE.subIdx]
        if picked then
          STATE.smsThread = picked.from
          STATE.subIdx = 1
        end
      elseif action == "SOFTKEY_R" then
        STATE.screen = "HOME"
        STATE.subIdx = 1
      end
    else
      local cur = threadMap[STATE.smsThread]
      local msgs = cur and cur.msgs or {}
      if action == "DPAD_UP" and #msgs > 0 then
        STATE.subIdx = (STATE.subIdx > 1) and (STATE.subIdx - 1) or #msgs
      elseif action == "DPAD_DOWN" and #msgs > 0 then
        STATE.subIdx = (STATE.subIdx < #msgs) and (STATE.subIdx + 1) or 1
      elseif action == "SOFTKEY_L" or action == "DPAD_OK" then
        local tNow = string.format("%02d:%02d", math.floor(STATE.clock / 60) % 24, math.floor(STATE.clock) % 60)
        UTIL.pushSms(STATE.smsThread, tNow, "COPY THAT // PUSHING FLAT OUT")
        STATE.subIdx = 1
        STATE.replyTimer = 20.0
        STATE.flashTimer = 0.45
      elseif action == "SOFTKEY_R" then
        STATE.smsThread = nil
        STATE.subIdx = 1
      end
    end

  elseif STATE.screen == "OPTIONS" then
    local maxOpts = 5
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
      end
    elseif action == "SOFTKEY_R" then
      STATE.screen = "HOME"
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
    UTIL.drawTxt(vec2(innerX, innerY), string.format("[%s] %s", STATE.callState, topMsg and topMsg.from or "STANDBY"), pal.lcdInk, 12)
    UTIL.drawTxt(vec2(innerX, innerY + UTIL.sc(15)), UTIL.fitText(topMsg and topMsg.msg or STATE.statusLine, innerW, 11), pal.lcdInkDim, 11)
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
    softL, softR = (STATE.callState == "IDLE" and "DIAL" or "END"), "HOME"
    local peers = { "PADDOCK RADIO", "DBWORKS [HOST]", "MARCO_RALLY" }
    UTIL.drawTxt(vec2(innerX, bodyY), "STATUS: " .. STATE.callState, pal.lcdInk, 12)
    for i, name in ipairs(peers) do
      local ry = bodyY + UTIL.sc(16) + (i - 1) * UTIL.sc(17)
      local rh = UTIL.sc(15)
      local hov, clk = UTIL.zoneHit(innerX, ry - 1, innerW, rh)
      if hov then
        STATE.subIdx = i
        STATE.callTarget = name
      end
      local sel = (STATE.subIdx == i)
      if sel then
        ui.drawRectFilled(vec2(innerX, ry - 1), vec2(innerX + innerW, ry - 1 + rh), pal.lcdInk, UTIL.sc(2))
      end
      UTIL.drawTxt(vec2(innerX + 3, ry), UTIL.fitText((sel and "> " or "  ") .. name, innerW - 6, 11), sel and pal.lcdBg or pal.lcdInkDim, 11)
      if clk then SKELETON.dispatch(STATE.callState == "IDLE" and "CALL" or "END") end
    end

  elseif STATE.screen == "SMS" then
    local threads, threadMap = UTIL.getSmsThreads()
    if not STATE.smsThread then
      softL, softR = "OPEN", "HOME"
      for i, th in ipairs(threads) do
        local ry = bodyY + (i - 1) * UTIL.sc(17)
        local rh = UTIL.sc(15)
        local hov, clk = UTIL.zoneHit(innerX, ry - 1, innerW, rh)
        if hov then STATE.subIdx = i end
        local sel = (STATE.subIdx == i)
        if sel then ui.drawRectFilled(vec2(innerX, ry - 1), vec2(innerX + innerW, ry - 1 + rh), pal.lcdInk, UTIL.sc(2)) end
        local rowStr = string.format("%s (%d): %s", th.from, #th.msgs, th.lastMsg)
        UTIL.drawTxt(vec2(innerX + 3, ry), UTIL.fitText((sel and "> " or "  ") .. rowStr, innerW - 6, 11), sel and pal.lcdBg or pal.lcdInkDim, 11)
        if clk then SKELETON.dispatch("SOFTKEY_L") end
      end
    else
      softL, softR = "MOCK RX", "THREADS"
      local cur = threadMap[STATE.smsThread]
      local msgs = cur and cur.msgs or {}
      local msg = msgs[STATE.subIdx] or msgs[1] or { from = STATE.smsThread, time = "--:--", msg = "EMPTY" }
      UTIL.drawTxt(vec2(innerX + 2, bodyY), string.format("%s [%d/%d] (%s)", msg.from, STATE.subIdx, #msgs, msg.time), pal.lcdInk, 11)
      UTIL.drawTxt(vec2(innerX + 2, bodyY + UTIL.sc(16)), UTIL.fitText(msg.msg, innerW - 4, 11), pal.lcdInkDim, 11)
    end

  elseif STATE.screen == "OPTIONS" then
    softL, softR = "TOGGLE", "HOME"
    local skinNames = {
      legacy_stock = "DW-2001 OEM",
      nokia_3320   = "NOKIA 3320",
      se_k800i     = "SE K800i",
      moto_razr_v3 = "RAZR V3"
    }
    
    local items = {
      "THEME: " .. (skinNames[STORE.skinId] or "DW-2001 OEM"),
      "ALERT: " .. CFG.ALERT_MODES[STORE.alertIdx],
      "KEYPAD: " .. (CFG.KEYPAD_MODES[STORE.keypadMode or 1] or "NAV ONLY"),
      "RESET SCALE (1.0x)",
      "TEST AUDIO CHIRP"
    }
    
    for i, lbl in ipairs(items) do
      local ry = bodyY + (i - 1) * UTIL.sc(17)
      local rh = UTIL.sc(15)
      local hov, clk = UTIL.zoneHit(innerX, ry - 1, innerW, rh)
      if hov then STATE.subIdx = i end
      local sel = (STATE.subIdx == i)
      if sel then
        ui.drawRectFilled(vec2(innerX, ry - 1), vec2(innerX + innerW, ry - 1 + rh), pal.lcdInk, UTIL.sc(2))
      end
      UTIL.drawTxt(vec2(innerX + 3, ry), UTIL.fitText((sel and "> " or "  ") .. lbl, innerW - 6, 11), sel and pal.lcdBg or pal.lcdInkDim, 11)
      if clk then SKELETON.dispatch("SOFTKEY_L") end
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

local function oemDrawScreen(lcdX, lcdY, lcdW, lcdH, pal)
  if not STATE.expanded then
    SKELETON.drawScreen(lcdX, lcdY, lcdW, lcdH, pal)
    return
  end
  if (STATE.bootTimer or 0) > 0 then BOOT.draw(lcdX, lcdY, lcdW, lcdH, pal); return end

  STATE.oemIdleTimer = (STATE.oemIdleTimer or 0) + 0.016
  local _, scrClk = UTIL.zoneHit(lcdX, lcdY, lcdW, lcdH)
  if scrClk then STATE.oemIdleTimer = 0 end

  local dimStage = (STATE.oemIdleTimer > 4.5)
  local bgCol  = dimStage and rgbm(0.54, 0.56, 0.47, 0.99) or ((STATE.flashTimer > 0) and pal.lcdFlash or pal.lcdBg)
  local bgGlow = dimStage and rgbm(0.58, 0.60, 0.51, 1.00) or rgbm(0.95, 0.72, 0.24, 1.00)
  local shdCol = dimStage and rgbm(0.36, 0.38, 0.31, 0.65) or rgbm(0.32, 0.22, 0.06, 0.85)
  local ink    = pal.lcdInk

  ui.drawRectFilled(vec2(lcdX, lcdY), vec2(lcdX + lcdW, lcdY + lcdH), bgCol, 0)
  ui.drawRectFilled(vec2(lcdX + UTIL.sc(8), lcdY + UTIL.sc(7)), vec2(lcdX + lcdW - UTIL.sc(8), lcdY + lcdH - UTIL.sc(7)), bgGlow, UTIL.sc(3))
  local shdW = math.max(2, math.floor(UTIL.sc(2.8)))
  ui.drawRectFilled(vec2(lcdX, lcdY), vec2(lcdX + lcdW, lcdY + shdW), shdCol, 0)
  ui.drawRectFilled(vec2(lcdX, lcdY + shdW), vec2(lcdX + shdW, lcdY + lcdH), shdCol, 0)
  ui.drawRect(vec2(lcdX, lcdY), vec2(lcdX + lcdW, lcdY + lcdH), ink, 0, 1.0)

  if STATE.oemIdleTimer > 16.0 then
    if ui.Font.Main then ui.pushFont(ui.Font.Main) end
    local cM = ui.measureText("14:47")
    ui.setCursor(vec2(lcdX + (lcdW - cM.x) * 0.5, lcdY + (lcdH - cM.y) * 0.5 - UTIL.sc(4)))
    ui.textColored("14:47", ink)
    if ui.Font.Main then ui.popFont() end
    local sM = UTIL.measure("DW-2001 STANDBY", 9)
    UTIL.drawTxt(vec2(lcdX + (lcdW - sM.x) * 0.5, lcdY + lcdH - UTIL.sc(15)), "DW-2001 STANDBY", ink, 9)
    return
  end

  local pad = UTIL.sc(5)
  local ix, iy = lcdX + pad, lcdY + pad
  local iw, ih = lcdW - pad * 2, lcdH - pad * 2
  local softH = UTIL.sc(14)
  local softY = iy + ih - softH
  local lLbl, rLbl = "Back", "Select"

  if STATE.screen == "IDLE" then
    lLbl, rLbl = "Menu", "Inbox"
    for b = 1, 4 do
      local bh = UTIL.sc(2 + b * 1.6)
      ui.drawRectFilled(vec2(ix + (b - 1) * UTIL.sc(2.6), iy + UTIL.sc(9) - bh), vec2(ix + (b - 1) * UTIL.sc(2.6) + UTIL.sc(1.8), iy + UTIL.sc(9)), ink, 0)
    end
    local cM = UTIL.measure("DBWorks", 10)
    UTIL.drawTxt(vec2(ix + (iw - cM.x) * 0.5, iy - 1), "DBWorks", ink, 10)
    ui.drawRect(vec2(ix + iw - UTIL.sc(13), iy + UTIL.sc(2)), vec2(ix + iw - UTIL.sc(2), iy + UTIL.sc(8)), ink, 0, 1.0)
    ui.drawRectFilled(vec2(ix + iw - UTIL.sc(2), iy + UTIL.sc(3.5)), vec2(ix + iw, iy + UTIL.sc(6.5)), ink, 0)
    ui.drawRectFilled(vec2(ix + iw - UTIL.sc(11), iy + UTIL.sc(3.5)), vec2(ix + iw - UTIL.sc(4), iy + UTIL.sc(6.5)), ink, 0)

    local p = math.max(2, math.floor(UTIL.sc(2.4)))
    local art = {
      ".......#............", "......###...........", ".....#####.....####.",
      "....#######..######.", "...################.", "..########..#######.",
      ".###################", "###..##########..###", "...##..........##...",
      "####################"
    }
    local ax, ay = ix + (iw - 20 * p) * 0.5, iy + UTIL.sc(15)
    for r, row in ipairs(art) do
      for c = 1, 20 do
        if string.sub(row, c, c) == "#" then
          ui.drawRectFilled(vec2(ax + (c - 1) * p, ay + (r - 1) * p), vec2(ax + c * p, ay + r * p), ink, 0)
        end
      end
    end
    local tM = UTIL.measure("20:30  STAGE 1", 10)
    UTIL.drawTxt(vec2(ix + (iw - tM.x) * 0.5, ay + 10 * p + UTIL.sc(4)), "20:30  STAGE 1", ink, 10)
  else
    local hdrTitles = { HOME = "Main Menu", PHONE = "Phone Book", SMS = "Messages", OPTIONS = "Handset Cfg", GAMES = "Games" }
    ui.drawRect(vec2(ix, iy + 1), vec2(ix + UTIL.sc(7), iy + UTIL.sc(9)), ink, 0, 1.0)
    ui.drawLine(vec2(ix + 2, iy + UTIL.sc(4)), vec2(ix + UTIL.sc(5), iy + UTIL.sc(4)), ink, 1.0)
    ui.drawLine(vec2(ix + 2, iy + UTIL.sc(6.5)), vec2(ix + UTIL.sc(5), iy + UTIL.sc(6.5)), ink, 1.0)
    UTIL.drawTxt(vec2(ix + UTIL.sc(10), iy - 1), hdrTitles[STATE.screen] or STATE.screen, ink, 11)
    ui.drawLine(vec2(ix, iy + UTIL.sc(12)), vec2(ix + iw, iy + UTIL.sc(12)), ink, 1.2)

    local listY = iy + UTIL.sc(15)
    local listH = softY - listY - UTIL.sc(2)
    if STATE.screen == "HOME" or STATE.screen == "PHONE" or STATE.screen == "OPTIONS" then
      local skinNames = { legacy_stock = "DW-2001", nokia_3320 = "3320", se_k800i = "K800i", moto_razr_v3 = "RAZR V3" }
      local rows = (STATE.screen == "HOME") and { "Phone Book", "Messages", "Handset Cfg", "Games" }
        or ((STATE.screen == "PHONE") and { "PADDOCK RADIO", "DBWORKS [HOST]", "MARCO_RALLY" }
        or { "THEME: " .. (skinNames[STORE.skinId] or "DW-2001"), "ALERT: " .. CFG.ALERT_MODES[STORE.alertIdx], "KEYS: " .. CFG.KEYPAD_MODES[STORE.keypadMode or 1], "RESET 1.0x", "AUDIO TEST" })
      if STATE.screen == "PHONE" then rLbl = (STATE.callState == "IDLE") and "Dial" or "End" end
      if STATE.screen == "OPTIONS" then rLbl = "Change" end
      local rowH = listH / #rows
      for i, txt in ipairs(rows) do
        local ry = listY + (i - 1) * rowH
        local hov, clk = UTIL.zoneHit(ix, ry, iw, rowH)
        local isMenu = (STATE.screen == "HOME")
        if hov then
          if isMenu then STATE.menuIdx = i else STATE.subIdx = i end
          if STATE.screen == "PHONE" then STATE.callTarget = txt end
        end
        local sel = isMenu and (STATE.menuIdx == i) or (STATE.subIdx == i)
        local disp = UTIL.fitText(txt, iw - UTIL.sc(18), 10)
        local lblM = UTIL.measure(disp, 10)
        if sel then
          ui.drawRect(vec2(ix, ry), vec2(ix + math.min(iw, lblM.x + UTIL.sc(17)), ry + rowH - 1), ink, 0, 1.2)
          ui.drawRectFilled(vec2(ix + UTIL.sc(3), ry + rowH * 0.5 - UTIL.sc(2.5)), vec2(ix + UTIL.sc(8), ry + rowH * 0.5 + UTIL.sc(2.5)), ink, 0)
          UTIL.drawTxt(vec2(ix + UTIL.sc(12), ry + (rowH - lblM.y) * 0.5 - 0.5), disp, ink, 10)
        else
          UTIL.drawTxt(vec2(ix + UTIL.sc(2), ry + (rowH - lblM.y) * 0.5 - 0.5), disp, ink, 10)
        end
        if clk then SKELETON.dispatch("SOFTKEY_L") end
      end
    elseif STATE.screen == "SMS" then
      local threads, threadMap = UTIL.getSmsThreads()
      if not STATE.smsThread then
        rLbl = "Open"
        local rowH = listH / math.max(1, math.min(4, #threads))
        for i = 1, math.min(4, #threads) do
          local th = threads[i]
          local ry = listY + (i - 1) * rowH
          local hov, clk = UTIL.zoneHit(ix, ry, iw, rowH)
          if hov then STATE.subIdx = i end
          local sel = (STATE.subIdx == i)
          local disp = UTIL.fitText(string.format("%s (%d)", th.from, #th.msgs), iw - UTIL.sc(14), 10)
          if sel then ui.drawRect(vec2(ix, ry), vec2(ix + iw, ry + rowH - 1), ink, 0, 1.2) end
          UTIL.drawTxt(vec2(ix + UTIL.sc(4), ry + 1), (sel and "> " or "") .. disp, ink, 10)
          if clk then SKELETON.dispatch("SOFTKEY_L") end
        end
      else
        rLbl = "MockRX"
        local cur = threadMap[STATE.smsThread]
        local msgs = cur and cur.msgs or {}
        local msg = msgs[STATE.subIdx] or msgs[1] or { from = STATE.smsThread, time = "--:--", msg = "EMPTY" }
        ui.drawRect(vec2(ix, listY), vec2(ix + iw, listY + UTIL.sc(34)), ink, 0, 1.1)
        UTIL.drawTxt(vec2(ix + 3, listY + 2), string.format("%s [%d/%d]", msg.from, STATE.subIdx, #msgs), ink, 10)
        UTIL.drawTxt(vec2(ix + 3, listY + UTIL.sc(16)), UTIL.fitText(msg.msg, iw - 6, 10), ink, 10)
      end
    elseif STATE.screen == "GAMES" then
      rLbl = "Play"
      ui.drawRect(vec2(ix, listY + 2), vec2(ix + iw, listY + UTIL.sc(34)), ink, 0, 1.2)
      UTIL.drawTxt(vec2(ix + 4, listY + 5), "SNAKE.SIS // v0.3", ink, 10)
      UTIL.drawTxt(vec2(ix + 4, listY + UTIL.sc(18)), "CARTRIDGE READY", ink, 10)
    end
  end

  local lW = UTIL.measure(lLbl, 10).x + UTIL.sc(8)
  local _, lClk = UTIL.zoneHit(ix, softY, lW, softH)
  ui.drawRectFilled(vec2(ix, softY), vec2(ix + lW, softY + softH), ink, 0)
  UTIL.drawTxt(vec2(ix + UTIL.sc(4), softY + 1), lLbl, bgGlow, 10)
  if lClk then
    if STATE.screen == "IDLE" then SKELETON.dispatch("HOME")
    elseif STATE.screen == "HOME" then STATE.screen = "IDLE"; UTIL.playChirp()
    else SKELETON.dispatch("SOFTKEY_R") end
  end

  local rW = UTIL.measure(rLbl, 10).x + UTIL.sc(8)
  local rX = ix + iw - rW
  local _, rClk = UTIL.zoneHit(rX, softY, rW, softH)
  ui.drawRectFilled(vec2(rX, softY), vec2(ix + iw, softY + softH), ink, 0)
  UTIL.drawTxt(vec2(rX + UTIL.sc(4), softY + 1), rLbl, bgGlow, 10)
  if rClk then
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
        if idx == 2 then SKELETON.dispatch("DPAD_UP")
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
    local midX = x0 + w * 0.5
    local rimDark  = rgbm(0.03, 0.05, 0.10, 0.99)
    local navyDeep = rgbm(0.06, 0.09, 0.17, 0.98)
    local navyHi   = rgbm(0.18, 0.26, 0.42, 0.50)
    local silvTop  = rgbm(0.90, 0.93, 0.97, 1.00)
    local silvMid  = rgbm(0.78, 0.82, 0.88, 1.00)
    local silvShd  = rgbm(0.50, 0.54, 0.61, 1.00)

    if not STATE.expanded then
      ui.drawRectFilled(vec2(x0 - 1.5, y0 - 1.5), vec2(x0 + w + 1.5, y0 + h + 1.5), rimDark, UTIL.sc(18))
      ui.drawRectFilled(vec2(x0, y0), vec2(x0 + w, y0 + h), pal.chassisBg, UTIL.sc(16))
      UTIL.drawTxt(vec2(x0 + UTIL.sc(18), y0 + UTIL.sc(6)), "NOKIA 3320", pal.titleText, 11)
    else
      -- Elongated 3320 Candybar Contour
      local function halfWAt(t)
        local base = w * 0.5
        local topCap = 0.14
        local botCap = 0.13
        if t <= topCap then
          local u = 1.0 - (t / topCap)
          return base * 0.92 * math.sqrt(math.max(0, 1.0 - u * u))
        elseif t <= 0.46 then
          local u = (t - topCap) / (0.46 - topCap)
          return base * (0.92 + 0.075 * math.sin(u * math.pi * 0.65))
        elseif t >= (1.0 - botCap) then
          local u = (t - (1.0 - botCap)) / botCap
          return base * 0.86 * math.sqrt(math.max(0, 1.0 - u * u))
        else
          local m = (t - 0.46) / (1.0 - 0.46 - botCap)
          return base * (0.985 - 0.125 * math.pow(m, 1.1))
        end
      end

      local steps = 48
      for pad = 2.0, 0.0, -2.0 do
        local col = (pad > 0) and rimDark or pal.chassisBg
        ui.pathClear()
        for i = 0, steps do
          local t = i / steps
          local hw = halfWAt(t) + pad
          ui.pathLineTo(vec2(midX + hw, y0 - pad + (h + pad * 2) * t))
        end
        for i = steps, 0, -1 do
          local t = i / steps
          local hw = halfWAt(t) + pad
          ui.pathLineTo(vec2(midX - hw, y0 - pad + (h + pad * 2) * t))
        end
        ui.pathFillConvex(col)
      end

      -- Subtle continuous Xpress-on faceplate parting seam along outer navy perimeter
      for i = 1, steps - 1 do
        local t1, t2 = i / steps, (i + 1) / steps
        local inset = UTIL.sc(3.0)
        local x1R, y1R = midX + halfWAt(t1) - inset, y0 + h * t1
        local x2R, y2R = midX + halfWAt(t2) - inset, y0 + h * t2
        local x1L, x2L = midX - halfWAt(t1) + inset, midX - halfWAt(t2) + inset
        ui.drawLine(vec2(x1R, y1R), vec2(x2R, y2R), rimDark, 1.0)
        ui.drawLine(vec2(x1L, y1R), vec2(x2L, y2R), rimDark, 1.0)
      end

      -- Uniform Silver Horseshoe Halo (full crisp arch over top forehead, sweeping down cheeks into lower bridge)
      local segs = 36
      local uTopY = y0 + UTIL.sc(3.0)
      local uBotY = y0 + UTIL.sc(275)
      local uInBotY = y0 + UTIL.sc(237)
      local rxOut = w * 0.478
      local rxIn  = w * 0.425

      ui.pathClear()
      for i = 0, segs do
        local a = math.pi + (i / segs) * math.pi
        ui.pathLineTo(vec2(midX + math.cos(a) * (rxOut * 0.92), uTopY + UTIL.sc(46) + math.sin(a) * UTIL.sc(46)))
      end
      for i = 0, segs do
        local a = (i / segs) * math.pi
        ui.pathLineTo(vec2(midX + math.cos(a) * (rxOut * 0.95), uBotY - UTIL.sc(54) + math.sin(a) * UTIL.sc(54)))
      end
      ui.pathFillConvex(silvMid)

      -- Carve out inner navy cavity (leaves uniform silver top halo + generous navy moat around upper 3 nav keys)
      ui.pathClear()
      for i = 0, segs do
        local a = math.pi + (i / segs) * math.pi
        ui.pathLineTo(vec2(midX + math.cos(a) * (rxIn * 0.92), uTopY + UTIL.sc(5.5) + UTIL.sc(41) + math.sin(a) * UTIL.sc(41)))
      end
      for i = 0, segs do
        local a = (i / segs) * math.pi
        ui.pathLineTo(vec2(midX + math.cos(a) * (rxIn * 0.95), uInBotY - UTIL.sc(33) + math.sin(a) * UTIL.sc(33)))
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

    STATE.nokiaIdleTimer = (STATE.nokiaIdleTimer or 0) + 0.016
    local _, scrClk = UTIL.zoneHit(lcdX, lcdY, lcdW, lcdH)
    if scrClk then STATE.nokiaIdleTimer = 0 end

    local lightOff = (STATE.nokiaIdleTimer > 6.5) and (STATE.flashTimer <= 0)
    local deepSleep = (STATE.nokiaIdleTimer > 20.0) and (STATE.flashTimer <= 0)
    local bgCol = (STATE.flashTimer > 0) and pal.lcdFlash or (lightOff and rgbm(0.41, 0.49, 0.34, 0.99) or pal.lcdBg)
    local ink = pal.lcdInk
    local midX = lcdX + lcdW * 0.5
    local bow = UTIL.sc(3.2)

    -- Pillow-shaped green LCD viewport (gently bowed top & bottom edges, zero harsh black border)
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

    local pad = UTIL.sc(5)
    local ix, iy = lcdX + pad, lcdY + pad
    local iw, ih = lcdW - pad * 2, lcdH - pad * 2
    local softY = iy + ih - UTIL.sc(13)

    -- LEFT EDGE: Tall vertical column of 4 rectangular blocks (thickest at top, thinnest at bottom) above antenna icon + 'D'
    local colTop = iy + UTIL.sc(2)
    local colBot = softY - UTIL.sc(14)
    local blkStep = (colBot - colTop) / 4
    local blkH = blkStep - UTIL.sc(2.5)
    for row = 1, 4 do
      local bw = UTIL.sc(3.2 + (5 - row) * 1.6)
      local by = colTop + (row - 1) * blkStep
      ui.drawRectFilled(vec2(ix, by), vec2(ix + bw, by + blkH), ink, 0)
    end
    UTIL.drawTxt(vec2(ix + UTIL.sc(11), colTop - 1), "D", ink, 10)

    -- RIGHT EDGE: Matching tall vertical column of 4 rectangular blocks above vertical battery icon
    for row = 1, 4 do
      local bw = UTIL.sc(3.2 + (5 - row) * 1.6)
      local by = colTop + (row - 1) * blkStep
      ui.drawRectFilled(vec2(ix + iw - bw, by), vec2(ix + iw, by + blkH), ink, 0)
    end

    -- BOTTOM-LEFT: Antenna icon directly beneath left signal column & above 'Menu' / 'Select'
    local antX = ix + UTIL.sc(3.5)
    local antTop = softY - UTIL.sc(10)
    ui.drawLine(vec2(antX, antTop), vec2(antX, softY - UTIL.sc(2)), ink, 1.3)
    ui.drawLine(vec2(antX - UTIL.sc(3), antTop), vec2(antX, antTop + UTIL.sc(3.5)), ink, 1.3)
    ui.drawLine(vec2(antX + UTIL.sc(3), antTop), vec2(antX, antTop + UTIL.sc(3.5)), ink, 1.3)

    local batW, batH = UTIL.sc(5.5), UTIL.sc(8.5)
    local batX = ix + iw - batW - UTIL.sc(1)
    local batY = softY - UTIL.sc(10)
    ui.drawRectFilled(vec2(batX + UTIL.sc(1.5), batY - UTIL.sc(1.8)), vec2(batX + batW - UTIL.sc(1.5), batY), ink, 0)
    ui.drawRect(vec2(batX, batY), vec2(batX + batW, batY + batH), ink, 0, 1.1)
    ui.drawRectFilled(vec2(batX + 1.3, batY + 1.8), vec2(batX + batW - 1.3, batY + batH - 1.3), ink, 0)

    local lLbl = deepSleep and "Unlock" or ((STATE.screen == "IDLE") and "Menu" or "Select")
    local rLbl = deepSleep and "" or ((STATE.screen == "IDLE") and "Names" or "Back")
    local cxL, cxR = ix + UTIL.sc(13), ix + iw - UTIL.sc(13)
    local cw = cxR - cxL

    if deepSleep then
      local cM = UTIL.measure("20:30", 14)
      local nM = UTIL.measure("NOKIA 3320", 11)
      UTIL.drawTxt(vec2(cxL + (cw - cM.x) * 0.5, iy + ih * 0.34), "20:30", ink, 14)
      UTIL.drawTxt(vec2(cxL + (cw - nM.x) * 0.5, iy + ih * 0.52), "NOKIA 3320", ink, 11)
    elseif STATE.screen == "IDLE" then
      local l1M = UTIL.measure("NOKIA", 15)
      local l2M = UTIL.measure("3320", 15)
      local midY = iy + ih * 0.44
      UTIL.drawTxt(vec2(cxL + (cw - l1M.x) * 0.5, midY - l1M.y), "NOKIA", ink, 15)
      UTIL.drawTxt(vec2(cxL + (cw - l2M.x) * 0.5, midY + UTIL.sc(2)), "3320", ink, 15)
    elseif STATE.screen == "HOME" then
      UTIL.drawTxt(vec2(ix + iw - UTIL.sc(20), iy), tostring(STATE.menuIdx), ink, 10)
      local titles = { "Phone book", "Messages", "Settings", "Games" }
      local titleStr = titles[STATE.menuIdx] or "Menu"
      local tm = UTIL.measure(titleStr, 13)
      UTIL.drawTxt(vec2(ix + (iw - tm.x) * 0.5, iy + UTIL.sc(15)), titleStr, ink, 13)

      local iconY = iy + UTIL.sc(34)
      local iconH = UTIL.sc(40)
      local lArrH, lArrC = UTIL.zoneHit(ix + UTIL.sc(10), iconY, UTIL.sc(18), iconH)
      UTIL.drawTxt(vec2(ix + UTIL.sc(12), iconY + UTIL.sc(11)), "<", lArrH and pal.lcdBg or ink, 13)
      if lArrC then SKELETON.dispatch("DPAD_LEFT") end

      local rArrH, rArrC = UTIL.zoneHit(ix + iw - UTIL.sc(28), iconY, UTIL.sc(18), iconH)
      UTIL.drawTxt(vec2(ix + iw - UTIL.sc(20), iconY + UTIL.sc(11)), ">", rArrH and pal.lcdBg or ink, 13)
      if rArrC then SKELETON.dispatch("DPAD_RIGHT") end

      local cx, cy = ix + iw * 0.5, iconY + UTIL.sc(19)
      local p = math.max(2, math.floor(UTIL.sc(2.6)))
      local cHov, cClk = UTIL.zoneHit(cx - p * 6, iconY, p * 12, iconH)
      if STATE.menuIdx == 1 then
        ui.drawRectFilled(vec2(cx - p * 5, cy - p * 3), vec2(cx + p * 5, cy - p), ink, 0)
        ui.drawRectFilled(vec2(cx - p * 5, cy - p), vec2(cx - p * 2, cy + p * 2), ink, 0)
        ui.drawRectFilled(vec2(cx + p * 2, cy - p), vec2(cx + p * 5, cy + p * 2), ink, 0)
      elseif STATE.menuIdx == 2 then
        ui.drawRect(vec2(cx - p * 5, cy - p * 3), vec2(cx + p * 5, cy + p * 3), ink, 0, math.max(1.4, p * 0.55))
        ui.drawLine(vec2(cx - p * 5, cy - p * 3), vec2(cx, cy + p), ink, math.max(1.4, p * 0.55))
        ui.drawLine(vec2(cx + p * 5, cy - p * 3), vec2(cx, cy + p), ink, math.max(1.4, p * 0.55))
      elseif STATE.menuIdx == 3 then
        ui.drawRect(vec2(cx - p * 3, cy - p * 3), vec2(cx + p * 3, cy + p * 3), ink, 0, math.max(1.6, p * 0.65))
        ui.drawRectFilled(vec2(cx - p, cy - p * 4.5), vec2(cx + p, cy + p * 4.5), ink, 0)
        ui.drawRectFilled(vec2(cx - p * 4.5, cy - p), vec2(cx + p * 4.5, cy + p), ink, 0)
      else
        ui.drawRectFilled(vec2(cx - p * 5, cy - p * 3), vec2(cx + p * 4, cy - p * 1.5), ink, 0)
        ui.drawRectFilled(vec2(cx + p * 2.5, cy - p * 3), vec2(cx + p * 4, cy + p * 1.5), ink, 0)
        ui.drawRectFilled(vec2(cx - p * 4, cy), vec2(cx + p * 4, cy + p * 1.5), ink, 0)
        ui.drawRectFilled(vec2(cx - p * 4, cy), vec2(cx - p * 2.5, cy + p * 3.5), ink, 0)
        ui.drawRectFilled(vec2(cx - p * 4, cy + p * 2.5), vec2(cx + p * 5, cy + p * 4), ink, 0)
      end
      if cClk or (cHov and ui.mouseClicked(ui.MouseButton.Left)) then SKELETON.dispatch("SOFTKEY_L") end
    else
      local idxStr = string.format("%d-%d", STATE.menuIdx, STATE.subIdx)
      local idM = UTIL.measure(idxStr, 10)
      UTIL.drawTxt(vec2(cxR - idM.x, iy), idxStr, ink, 10)
      local subTitles = { PHONE = "Phone book", SMS = "Messages", OPTIONS = "Settings", GAMES = "Games" }
      UTIL.drawTxt(vec2(cxL, iy + UTIL.sc(10)), subTitles[STATE.screen] or STATE.screen, ink, 11)
      ui.drawLine(vec2(cxL, iy + UTIL.sc(22)), vec2(cxR, iy + UTIL.sc(22)), ink, 1.0)

      local listY = iy + UTIL.sc(25)
      local listH = softY - listY - UTIL.sc(3)
      if STATE.screen == "PHONE" or STATE.screen == "OPTIONS" then
        local skinNames = { legacy_stock = "DW-2001", nokia_3320 = "3320", se_k800i = "K800i", moto_razr_v3 = "RAZR V3" }
        local rows = (STATE.screen == "PHONE") and { "PADDOCK RADIO", "DBWORKS [HOST]", "MARCO_RALLY" }
          or { "THEME:" .. (skinNames[STORE.skinId] or "3320"), "ALERT:" .. CFG.ALERT_MODES[STORE.alertIdx], "KEYS:" .. CFG.KEYPAD_MODES[STORE.keypadMode or 1], "RESET 1.0x", "CHIRP TEST" }
        if STATE.screen == "PHONE" then lLbl = (STATE.callState == "IDLE") and "Dial" or "End" end
        if STATE.screen == "OPTIONS" then lLbl = "Change" end
        local vis = math.min(#rows, 4)
        local startI = (STATE.subIdx > vis) and (STATE.subIdx - vis + 1) or 1
        local rowH = listH / vis
        for k = 0, vis - 1 do
          local i = startI + k
          local ry = listY + k * rowH
          local hov, clk = UTIL.zoneHit(cxL, ry, cw, rowH)
          if hov then
            STATE.subIdx = i
            if STATE.screen == "PHONE" then STATE.callTarget = rows[i] end
          end
          local sel = (STATE.subIdx == i)
          if sel then ui.drawRectFilled(vec2(cxL, ry), vec2(cxR, ry + rowH - 1), ink, 0) end
          UTIL.drawTxt(vec2(cxL + 2, ry + 1), UTIL.fitText(rows[i], cw - 4, 10), sel and bgCol or ink, 10)
          if clk then SKELETON.dispatch("SOFTKEY_L") end
        end
      elseif STATE.screen == "SMS" then
        local threads, threadMap = UTIL.getSmsThreads()
        if not STATE.smsThread then
          lLbl = "Open"
          local rowH = listH / math.max(1, math.min(4, #threads))
          for i = 1, math.min(4, #threads) do
            local th = threads[i]
            local ry = listY + (i - 1) * rowH
            local hov, clk = UTIL.zoneHit(cxL, ry, cw, rowH)
            if hov then STATE.subIdx = i end
            local sel = (STATE.subIdx == i)
            if sel then ui.drawRectFilled(vec2(cxL, ry), vec2(cxR, ry + rowH - 1), ink, 0) end
            UTIL.drawTxt(vec2(cxL + 2, ry + 1), UTIL.fitText(string.format("%s(%d)", th.from, #th.msgs), cw - 4, 10), sel and bgCol or ink, 10)
            if clk then SKELETON.dispatch("SOFTKEY_L") end
          end
        else
          lLbl = "MockRX"
          local cur = threadMap[STATE.smsThread]
          local msgs = cur and cur.msgs or {}
          local vis = math.min(#msgs, 3)
          local startI = (STATE.subIdx > vis) and (STATE.subIdx - vis + 1) or 1
          local rowH = listH / math.max(1, vis)
          for k = 0, vis - 1 do
            local idx = startI + k
            local m = msgs[idx]
            local ry = listY + k * rowH
            local hov, clk = UTIL.zoneHit(cxL, ry, cw, rowH)
            if hov then STATE.subIdx = idx end
            local sel = (STATE.subIdx == idx)
            if sel then ui.drawRectFilled(vec2(cxL, ry), vec2(cxR, ry + rowH - 2), ink, 0) end
            UTIL.drawTxt(vec2(cxL + 2, ry + 1), m.time .. " " .. m.from, sel and bgCol or ink, 9)
            UTIL.drawTxt(vec2(cxL + 2, ry + UTIL.sc(11)), UTIL.fitText(m.msg, cw - 4, 10), sel and bgCol or ink, 10)
            if not sel and k < vis - 1 then
              ui.drawLine(vec2(cxL, ry + rowH - 1), vec2(cxR, ry + rowH - 1), ink, 1.0)
            end
            if clk then SKELETON.dispatch("SOFTKEY_L") end
          end
        end
      elseif STATE.screen == "GAMES" then
        lLbl = "Play"
        ui.drawRect(vec2(cxL, listY + 2), vec2(cxR, listY + UTIL.sc(32)), ink, 0, 1.1)
        UTIL.drawTxt(vec2(cxL + 3, listY + 4), "SNAKE II", ink, 11)
        UTIL.drawTxt(vec2(cxL + 3, listY + UTIL.sc(17)), "PRESS SELECT", ink, 10)
      end
    end

    local lW = UTIL.measure(lLbl, 11).x + UTIL.sc(5)
    local lHov, lClk = UTIL.zoneHit(ix - 2, softY - 1, lW, UTIL.sc(14))
    if lHov then ui.drawRectFilled(vec2(ix - 2, softY - 1), vec2(ix - 2 + lW, softY + UTIL.sc(13)), ink, 0) end
    UTIL.drawTxt(vec2(ix + 1, softY), lLbl, lHov and bgCol or ink, 11)
    if lClk then
      if deepSleep then STATE.nokiaIdleTimer = 0; UTIL.playChirp()
      elseif STATE.screen == "IDLE" then SKELETON.dispatch("HOME")
      else SKELETON.dispatch("SOFTKEY_L") end
    end

    if rLbl ~= "" then
      local rW = UTIL.measure(rLbl, 11).x + UTIL.sc(5)
      local rX = ix + iw - rW + 2
      local rHov, rClk = UTIL.zoneHit(rX, softY - 1, rW, UTIL.sc(14))
      if rHov then ui.drawRectFilled(vec2(rX, softY - 1), vec2(rX + rW, softY + UTIL.sc(13)), ink, 0) end
      UTIL.drawTxt(vec2(rX + 2, softY), rLbl, rHov and bgCol or ink, 11)
      if rClk then
        if STATE.screen == "IDLE" then
          STATE.screen = "PHONE"; STATE.subIdx = 1; UTIL.playChirp()
        else
          SKELETON.dispatch("SOFTKEY_R")
        end
      end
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
          if r == 1 and c == 2 then SKELETON.dispatch("DPAD_UP")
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
      STATE.seIdleTimer = (STATE.seIdleTimer or 0) + 0.016
      if STATE.seIdleTimer > 8.0 then STATE.seAsleep = true end

      local _, scrClk = UTIL.zoneHit(lcdX, lcdY, lcdW, lcdH)
      if scrClk and STATE.seAsleep then
        STATE.seAsleep = false
        STATE.seIdleTimer = 0
      end

      -- Classic Sony Ericsson Cyan-to-Deep-Blue Water Wallpaper Gradient
      local bands = 10
      local bh = lcdH / bands
      for b = 0, bands - 1 do
        local t = b / (bands - 1)
        local col = rgbm(
          0.14 * (1 - t) + 0.03 * t,
          0.66 * (1 - t) + 0.22 * t,
          0.92 * (1 - t) + 0.56 * t,
          1.00
        )
        ui.drawRectFilled(vec2(lcdX, lcdY + b * bh), vec2(lcdX + lcdW, lcdY + (b + 1) * bh + 0.5), col, 0)
      end

      local b1 = vec2(lcdX + lcdW * 0.24, lcdY + lcdH * 0.24)
      ui.drawCircleFilled(b1, UTIL.sc(15), rgbm(0.75, 0.95, 1.00, 0.22), 20)
      ui.drawCircle(b1, UTIL.sc(15), rgbm(0.90, 0.98, 1.00, 0.42), 20, 1.0)
      ui.drawCircleFilled(b1 - vec2(UTIL.sc(5), UTIL.sc(5)), UTIL.sc(3), rgbm(1, 1, 1, 0.55), 10)
      local b2 = vec2(lcdX + lcdW * 0.40, lcdY + lcdH * 0.16)
      ui.drawCircleFilled(b2, UTIL.sc(7), rgbm(0.75, 0.95, 1.00, 0.20), 14)

      local pad = UTIL.sc(6)
      local ix, iy = lcdX + pad, lcdY + pad
      local iw, ih = lcdW - pad * 2, lcdH - pad * 2

      ui.drawRectFilled(vec2(ix, iy + UTIL.sc(10)), vec2(ix + UTIL.sc(16), iy + UTIL.sc(12)), rgbm(0.08, 0.34, 0.72, 1.00), 0)
      for s = 1, 5 do
        local sh = UTIL.sc(2 + s * 1.4)
        local sx = ix + (s - 1) * UTIL.sc(3.2)
        ui.drawRectFilled(vec2(sx, iy + UTIL.sc(9.5) - sh), vec2(sx + UTIL.sc(2.2), iy + UTIL.sc(9.5)), pal.lcdInk, 0)
      end

      local batW, batH = UTIL.sc(16), UTIL.sc(8)
      local batX = ix + iw - batW - UTIL.sc(2)
      ui.drawRect(vec2(batX, iy + UTIL.sc(2)), vec2(batX + batW, iy + UTIL.sc(2) + batH), pal.lcdInk, 1, 1.1)
      ui.drawRectFilled(vec2(batX + batW, iy + UTIL.sc(4)), vec2(batX + batW + UTIL.sc(2), iy + UTIL.sc(8)), pal.lcdInk, 0)
      ui.drawRectFilled(vec2(batX + 1.5, iy + UTIL.sc(3.5)), vec2(batX + batW - 1.5, iy + UTIL.sc(8.5)), rgbm(0.22, 0.90, 0.36, 1.00), 0)

      local c1M = UTIL.measure("NL KPN", 13)
      local c1X = ix + (iw - c1M.x) * 0.5
      local c1Y = iy + UTIL.sc(26)
      drawOutlinedTxt(vec2(c1X, c1Y), "NL KPN", pal.lcdInk, 13, false)

      local c2M = UTIL.measure("EE", 11)
      local c2X = ix + (iw - c2M.x) * 0.5
      local c2Y = c1Y + c1M.y + UTIL.sc(2)
      drawOutlinedTxt(vec2(c2X, c2Y), "EE", pal.lcdInk, 11, false)

      -- Scaled-up Outlined Standby Clock (9:16 pm) & Date (11-Dec-2026)
      local tStr = "9:16 pm"
      if ui.Font.Main then ui.pushFont(ui.Font.Main) end
      local tM = ui.measureText(tStr)
      if ui.Font.Main then ui.popFont() end
      local tX = ix + iw - tM.x - UTIL.sc(6)
      local tY = iy + ih - UTIL.sc(56)
      drawOutlinedTxt(vec2(tX, tY), tStr, pal.lcdInk, 15, true)

      local dStr = "11-Dec-2026"
      local dM = UTIL.measure(dStr, 11)
      local dX = ix + iw - dM.x - UTIL.sc(6)
      local dY = tY + tM.y + UTIL.sc(3)
      drawOutlinedTxt(vec2(dX, dY), dStr, pal.lcdInk, 11, false)

      local tabW, tabH = UTIL.sc(54), UTIL.sc(17)
      local tabY = lcdY + lcdH - tabH - UTIL.sc(3)
      local darkTabTxt = rgbm(0.14, 0.18, 0.24, 1.00)

      local lTabX = lcdX + UTIL.sc(4)
      local lHov, lClk = UTIL.zoneHit(lTabX, tabY, tabW, tabH)
      ui.drawRectFilled(vec2(lTabX, tabY), vec2(lTabX + tabW, tabY + tabH), rgbm(1, 1, 1, lHov and 0.92 or 0.78), UTIL.sc(3))
      local cLblM = UTIL.measure("Calls", 11)
      UTIL.drawTxt(vec2(lTabX + (tabW - cLblM.x) * 0.5, tabY + (tabH - cLblM.y) * 0.5), "Calls", darkTabTxt, 11)
      if lClk and not STATE.seAsleep then
        STATE.screen = "PHONE"; STATE.subIdx = 1; UTIL.playChirp()
      end

      local rTabX = lcdX + lcdW - tabW - UTIL.sc(4)
      local rHov, rClk = UTIL.zoneHit(rTabX, tabY, tabW, tabH)
      ui.drawRectFilled(vec2(rTabX, tabY), vec2(rTabX + tabW, tabY + tabH), rgbm(1, 1, 1, rHov and 0.92 or 0.78), UTIL.sc(3))
      local mLblM = UTIL.measure("Menu", 11)
      UTIL.drawTxt(vec2(rTabX + (tabW - mLblM.x) * 0.5, tabY + (tabH - mLblM.y) * 0.5), "Menu", darkTabTxt, 11)
      if rClk and not STATE.seAsleep then
        SKELETON.dispatch("HOME")
      end

      if STATE.seAsleep then
        ui.drawRectFilled(vec2(lcdX, lcdY), vec2(lcdX + lcdW, lcdY + lcdH), rgbm(0.01, 0.02, 0.04, 0.80), 0)
        local slpY = lcdY + lcdH * 0.44
        ui.drawRectFilled(vec2(lcdX + 4, slpY), vec2(lcdX + lcdW - 4, slpY + UTIL.sc(18)), rgbm(0.75, 0.82, 0.88, 0.16), 2)
        local slpM = UTIL.measure("9:16 pm  [KEY TO WAKE]", 10)
        UTIL.drawTxt(vec2(lcdX + (lcdW - slpM.x) * 0.5, slpY + UTIL.sc(3)), "9:16 pm  [KEY TO WAKE]", rgbm(0.85, 0.92, 0.98, 0.52), 10)
      end
      return
    end
    -- Active Sony Ericsson 3x3 Main Menu (Clean centered white title, scaled selected icon + glow box, 9 vector silhouettes)
    local bgCol = (STATE.flashTimer > 0) and pal.lcdFlash or pal.lcdBg
    ui.drawRectFilled(vec2(lcdX, lcdY), vec2(lcdX + lcdW, lcdY + lcdH), bgCol, 0)

    local pad = UTIL.sc(5)
    local ix, iy = lcdX + pad, lcdY + pad
    local iw, ih = lcdW - pad * 2, lcdH - pad * 2

    -- Top Status Row: Left signal bars + Right mini clock beside green battery
    for b = 1, 5 do
      local bh = UTIL.sc(2 + b * 1.4)
      ui.drawRectFilled(vec2(ix + (b - 1) * UTIL.sc(3), iy + UTIL.sc(10) - bh), vec2(ix + (b - 1) * UTIL.sc(3) + UTIL.sc(2), iy + UTIL.sc(10)), pal.lcdInk, 0)
    end
    local batW, batH = UTIL.sc(14), UTIL.sc(7.5)
    local batX = ix + iw - batW - UTIL.sc(1)
    ui.drawRect(vec2(batX, iy + UTIL.sc(2)), vec2(batX + batW, iy + UTIL.sc(2) + batH), pal.lcdInk, 1, 1.0)
    ui.drawRectFilled(vec2(batX + batW, iy + UTIL.sc(4)), vec2(batX + batW + UTIL.sc(1.5), iy + UTIL.sc(7.5)), pal.lcdInk, 0)
    ui.drawRectFilled(vec2(batX + 1.5, iy + UTIL.sc(3.5)), vec2(batX + batW - 1.5, iy + UTIL.sc(8)), rgbm(0.24, 0.90, 0.38, 1.00), 0)

    local miniClk = "9:16 pm"
    local mcM = UTIL.measure(miniClk, 10)
    UTIL.drawTxt(vec2(batX - mcM.x - UTIL.sc(5), iy), miniClk, pal.lcdInkDim, 10)

    local softH = UTIL.sc(16)
    local lLbl, rLbl = "Select", "Back"

    if STATE.screen == "HOME" then
      -- Active Selection Title (clean centered white text, 1:1 with active vector icon)
      local menuLabels = {
        [1] = "Phone", [2] = "Messaging", [3] = "Settings", [4] = "Games"
      }
      local titleStr = menuLabels[STATE.menuIdx] or "Menu"
      local tm = UTIL.measure(titleStr, 13)
      UTIL.drawTxt(vec2(ix + (iw - tm.x) * 0.5, iy + UTIL.sc(14)), titleStr, pal.lcdInk, 13)

      -- 3x3 Sony Ericsson Geometric Vector Icon Matrix (4 active apps clustered in top-left 2x2 for D-pad reach)
      local gridY = iy + UTIL.sc(33)
      local gridH = ih - UTIL.sc(35) - softH
    local gap = UTIL.sc(4)
    local cw = (iw - gap * 2) / 3
    local ch = (gridH - gap * 2) / 3

    local tiles = {
      { kind = "phone",    app = 1 },   { kind = "sms",      app = 2 },   { kind = "web",      app = nil },
      { kind = "settings", app = 3 },   { kind = "games",    app = 4 },   { kind = "camera",   app = nil },
      { kind = "contacts", app = nil }, { kind = "calendar", app = nil }, { kind = "music",    app = nil }
    }

    local function drawSeVectorIcon(kind, cx, cy, r, sel)
      local wht = pal.lcdInk
      local cyn = rgbm(0.22, 0.78, 0.98, 1.00)
      local amb = rgbm(0.98, 0.68, 0.18, 1.00)
      local grn = rgbm(0.28, 0.88, 0.46, 1.00)
      local red = rgbm(0.94, 0.30, 0.36, 1.00)
      if kind == "phone" then
        ui.drawRectFilled(vec2(cx - r * 0.85, cy - r * 0.42), vec2(cx + r * 0.85, cy - r * 0.08), grn, 3)
        ui.drawRectFilled(vec2(cx - r * 0.85, cy - r * 0.25), vec2(cx - r * 0.38, cy + r * 0.38), grn, 2)
        ui.drawRectFilled(vec2(cx + r * 0.38, cy - r * 0.25), vec2(cx + r * 0.85, cy + r * 0.38), grn, 2)
      elseif kind == "web" then
        ui.drawCircleFilled(vec2(cx, cy), r * 0.85, rgbm(0.10, 0.42, 0.78, 1.00), 16)
        ui.drawCircle(vec2(cx, cy), r * 0.85, cyn, 16, 1.3)
        ui.drawLine(vec2(cx - r * 0.85, cy), vec2(cx + r * 0.85, cy), wht, 1.1)
        ui.drawLine(vec2(cx, cy - r * 0.85), vec2(cx, cy + r * 0.85), wht, 1.1)
      elseif kind == "games" then
        ui.drawRectFilled(vec2(cx - r * 0.9, cy - r * 0.45), vec2(cx + r * 0.9, cy + r * 0.35), rgbm(0.46, 0.26, 0.78, 1.00), 3)
        ui.drawCircleFilled(vec2(cx - r * 0.65, cy + r * 0.35), r * 0.36, rgbm(0.46, 0.26, 0.78, 1.00), 10)
        ui.drawCircleFilled(vec2(cx + r * 0.65, cy + r * 0.35), r * 0.36, rgbm(0.46, 0.26, 0.78, 1.00), 10)
        ui.drawLine(vec2(cx - r * 0.65, cy - r * 0.05), vec2(cx - r * 0.35, cy - r * 0.05), wht, 1.3)
        ui.drawLine(vec2(cx - r * 0.50, cy - r * 0.20), vec2(cx - r * 0.50, cy + r * 0.10), wht, 1.3)
        ui.drawCircleFilled(vec2(cx + r * 0.42, cy - r * 0.12), r * 0.12, amb, 8)
        ui.drawCircleFilled(vec2(cx + r * 0.62, cy + r * 0.04), r * 0.12, grn, 8)
      elseif kind == "camera" then
        ui.drawRectFilled(vec2(cx - r * 0.35, cy - r * 0.75), vec2(cx + r * 0.35, cy - r * 0.45), wht, 1)
        ui.drawRectFilled(vec2(cx - r * 0.92, cy - r * 0.48), vec2(cx + r * 0.92, cy + r * 0.58), rgbm(0.28, 0.32, 0.40, 1.00), 2)
        ui.drawRect(vec2(cx - r * 0.92, cy - r * 0.48), vec2(cx + r * 0.92, cy + r * 0.58), wht, 2, 1.1)
        ui.drawCircleFilled(vec2(cx, cy + r * 0.06), r * 0.42, rgbm(0.08, 0.14, 0.24, 1.00), 14)
        ui.drawCircle(vec2(cx, cy + r * 0.06), r * 0.42, cyn, 14, 1.2)
      elseif kind == "sms" then
        ui.drawRectFilled(vec2(cx - r * 0.90, cy - r * 0.58), vec2(cx + r * 0.90, cy + r * 0.58), wht, 1.5)
        ui.drawLine(vec2(cx - r * 0.88, cy - r * 0.55), vec2(cx, cy + r * 0.12), amb, 1.5)
        ui.drawLine(vec2(cx + r * 0.88, cy - r * 0.55), vec2(cx, cy + r * 0.12), amb, 1.5)
      elseif kind == "music" then
        ui.drawRectFilled(vec2(cx - r * 0.32, cy - r * 0.75), vec2(cx + r * 0.65, cy - r * 0.50), amb, 0)
        ui.drawLine(vec2(cx - r * 0.30, cy - r * 0.60), vec2(cx - r * 0.30, cy + r * 0.52), wht, 1.5)
        ui.drawLine(vec2(cx + r * 0.62, cy - r * 0.68), vec2(cx + r * 0.62, cy + r * 0.42), wht, 1.5)
        ui.drawCircleFilled(vec2(cx - r * 0.48, cy + r * 0.54), r * 0.24, amb, 10)
        ui.drawCircleFilled(vec2(cx + r * 0.44, cy + r * 0.44), r * 0.24, amb, 10)
      elseif kind == "contacts" then
        ui.drawRectFilled(vec2(cx - r * 0.85, cy - r * 0.68), vec2(cx - r * 0.15, cy - r * 0.42), amb, 1)
        ui.drawRectFilled(vec2(cx - r * 0.85, cy - r * 0.46), vec2(cx + r * 0.85, cy + r * 0.64), rgbm(0.92, 0.72, 0.24, 1.00), 2)
      elseif kind == "calendar" then
        ui.drawRectFilled(vec2(cx - r * 0.78, cy - r * 0.62), vec2(cx + r * 0.78, cy + r * 0.68), wht, 1.5)
        ui.drawRectFilled(vec2(cx - r * 0.78, cy - r * 0.62), vec2(cx + r * 0.78, cy - r * 0.24), red, 1)
        ui.drawLine(vec2(cx - r * 0.40, cy - r * 0.78), vec2(cx - r * 0.40, cy - r * 0.48), cyn, 1.5)
        ui.drawLine(vec2(cx + r * 0.40, cy - r * 0.78), vec2(cx + r * 0.40, cy - r * 0.48), cyn, 1.5)
      else
        ui.drawLine(vec2(cx - r * 0.65, cy + r * 0.65), vec2(cx + r * 0.65, cy - r * 0.65), wht, 2.6)
        ui.drawCircleFilled(vec2(cx - r * 0.62, cy + r * 0.62), r * 0.30, wht, 10)
        ui.drawCircleFilled(vec2(cx + r * 0.62, cy - r * 0.62), r * 0.30, wht, 10)
        ui.drawCircleFilled(vec2(cx + r * 0.74, cy - r * 0.74), r * 0.16, bgCol, 8)
      end
    end

    for idx, t in ipairs(tiles) do
      local c = (idx - 1) % 3
      local r = math.floor((idx - 1) / 3)
      local tx = ix + c * (cw + gap)
      local ty = gridY + r * (ch + gap)
      local hov, clk = UTIL.zoneHit(tx, ty, cw, ch)
      if hov and t.app then STATE.menuIdx = t.app end
      local sel = (t.app ~= nil and STATE.menuIdx == t.app)

      if sel then
        ui.drawRectFilled(vec2(tx, ty), vec2(tx + cw, ty + ch), rgbm(0.24, 0.56, 0.90, 0.32), UTIL.sc(5))
        ui.drawRect(vec2(tx, ty), vec2(tx + cw, ty + ch), rgbm(0.55, 0.86, 1.00, 0.85), UTIL.sc(5), 1.3)
      end
      local baseR = math.min(cw, ch) * 0.28
      drawSeVectorIcon(t.kind, tx + cw * 0.5, ty + ch * 0.5, sel and (baseR * 1.40) or baseR, sel)
      if clk then
        if t.app then SKELETON.dispatch("SOFTKEY_L") else UTIL.playChirp() end
      end
    end
    else
      local tabSets = {
        PHONE   = { "All", "Missed", "Contacts" },
        SMS     = { "Inbox", "Write", "Sent" },
        OPTIONS = { "Display", "Sounds", "General" },
        GAMES   = { "Games", "Apps", "Info" }
      }
      local tabs = tabSets[STATE.screen] or { "List", "Info", "More" }
      local curTab = STATE.seTab or 1
      local tabY, tabH = iy + UTIL.sc(13), UTIL.sc(16)
      local tabW = iw / 3
      for t = 1, 3 do
        local tx = ix + (t - 1) * tabW
        local tHov, tClk = UTIL.zoneHit(tx, tabY, tabW, tabH)
        local act = (curTab == t)
        ui.drawRectFilled(vec2(tx, tabY), vec2(tx + tabW - 1, tabY + tabH), act and pal.accent or rgbm(0.10, 0.22, 0.40, 0.90), UTIL.sc(2))
        local tm = UTIL.measure(tabs[t], 10)
        UTIL.drawTxt(vec2(tx + (tabW - tm.x) * 0.5, tabY + 2), tabs[t], act and rgbm(0.03, 0.08, 0.16, 1) or (tHov and pal.lcdInk or pal.lcdInkDim), 10)
        if tClk then STATE.seTab = t; UTIL.playChirp() end
      end

      local listY = tabY + tabH + UTIL.sc(4)
      local softY = iy + ih - softH
      local listH = softY - listY - UTIL.sc(3)
      if STATE.screen == "PHONE" or STATE.screen == "OPTIONS" then
        local skinNames = { legacy_stock = "DW-2001", nokia_3320 = "3320", se_k800i = "K800i", moto_razr_v3 = "RAZR V3" }
        local rows = (STATE.screen == "PHONE") and { "PADDOCK RADIO", "DBWORKS [HOST]", "MARCO_RALLY" }
          or { "Theme: " .. (skinNames[STORE.skinId] or "K800i"), "Alert: " .. CFG.ALERT_MODES[STORE.alertIdx], "Keypad: " .. CFG.KEYPAD_MODES[STORE.keypadMode or 1], "Reset Scale 1.0x", "Test Ringtone" }
        lLbl = (STATE.screen == "PHONE") and ((STATE.callState == "IDLE") and "Call" or "End") or "Edit"
        local rowH = UTIL.sc(21)
        for i, lbl in ipairs(rows) do
          local ry = listY + (i - 1) * rowH
          local hov, clk = UTIL.zoneHit(ix, ry, iw, rowH - 1)
          if hov then
            STATE.subIdx = i
            if STATE.screen == "PHONE" then STATE.callTarget = lbl end
          end
          local sel = (STATE.subIdx == i)
          if sel then
            ui.drawRectFilled(vec2(ix, ry), vec2(ix + iw, ry + rowH - 2), rgbm(0.16, 0.58, 0.92, 0.72), UTIL.sc(3))
            ui.drawRect(vec2(ix, ry), vec2(ix + iw, ry + rowH - 2), pal.accent, UTIL.sc(3), 1.0)
          end
          UTIL.drawTxt(vec2(ix + UTIL.sc(5), ry + 3), UTIL.fitText(lbl, iw - UTIL.sc(10), 11), pal.lcdInk, 11)
          if clk then SKELETON.dispatch("SOFTKEY_L") end
        end
      elseif STATE.screen == "SMS" then
        local threads, threadMap = UTIL.getSmsThreads()
        if not STATE.smsThread then
          lLbl = "Open"
          local rowH = UTIL.sc(21)
          for i = 1, math.min(4, #threads) do
            local th = threads[i]
            local ry = listY + (i - 1) * rowH
            local hov, clk = UTIL.zoneHit(ix, ry, iw, rowH - 1)
            if hov then STATE.subIdx = i end
            local sel = (STATE.subIdx == i)
            if sel then ui.drawRectFilled(vec2(ix, ry), vec2(ix + iw, ry + rowH - 2), rgbm(0.16, 0.58, 0.92, 0.72), UTIL.sc(3)) end
            UTIL.drawTxt(vec2(ix + 5, ry + 3), UTIL.fitText(string.format("%s (%d)", th.from, #th.msgs), iw - 10, 11), pal.lcdInk, 11)
            if clk then SKELETON.dispatch("SOFTKEY_L") end
          end
        else
          lLbl = "MockRX"
          local cur = threadMap[STATE.smsThread]
          local msgs = cur and cur.msgs or {}
          local vis = math.min(#msgs, 3)
          local startI = (STATE.subIdx > vis) and (STATE.subIdx - vis + 1) or 1
          local cardH = UTIL.sc(31)
          for k = 0, vis - 1 do
            local idx = startI + k
            local m = msgs[idx]
            local ry = listY + k * (cardH + UTIL.sc(3))
            local hov, clk = UTIL.zoneHit(ix, ry, iw, cardH)
            if hov then STATE.subIdx = idx end
            local sel = (STATE.subIdx == idx)
            ui.drawRectFilled(vec2(ix, ry), vec2(ix + iw, ry + cardH), sel and rgbm(0.14, 0.44, 0.78, 0.85) or rgbm(0.06, 0.16, 0.32, 0.80), UTIL.sc(3))
            if sel then ui.drawRect(vec2(ix, ry), vec2(ix + iw, ry + cardH), pal.accent, UTIL.sc(3), 1.0) end
            UTIL.drawTxt(vec2(ix + 4, ry + 2), string.format("%s  %s", m.time, m.from), pal.accent, 9)
            UTIL.drawTxt(vec2(ix + 4, ry + UTIL.sc(14)), UTIL.fitText(m.msg, iw - 8, 10), pal.lcdInk, 10)
            if clk then SKELETON.dispatch("SOFTKEY_L") end
          end
        end
      elseif STATE.screen == "GAMES" then
        lLbl = "Start"
        ui.drawRectFilled(vec2(ix, listY), vec2(ix + iw, listY + UTIL.sc(26)), rgbm(0.16, 0.58, 0.92, 0.72), UTIL.sc(3))
        UTIL.drawTxt(vec2(ix + 5, listY + 2), "SNAKE.JAR (Java ME)", pal.lcdInk, 11)
        UTIL.drawTxt(vec2(ix + 5, listY + UTIL.sc(14)), "MIDP 2.0 // READY", pal.lcdInkDim, 10)
      end
    end

    local softY = iy + ih - softH
    ui.drawRectFilled(vec2(lcdX, softY - 2), vec2(lcdX + lcdW, lcdY + lcdH), rgbm(0.03, 0.08, 0.18, 0.92), 0)
    local lHov, lClk = UTIL.zoneHit(ix, softY, UTIL.sc(54), softH)
    UTIL.drawTxt(vec2(ix + 2, softY + 1), lLbl, lHov and pal.accent or pal.lcdInk, 11)
    if lClk then SKELETON.dispatch("SOFTKEY_L") end

    local rM = UTIL.measure(rLbl, 11)
    local rHov, rClk = UTIL.zoneHit(ix + iw - UTIL.sc(54), softY, UTIL.sc(54), softH)
    UTIL.drawTxt(vec2(ix + iw - rM.x - 2, softY + 1), rLbl, rHov and pal.accent or pal.lcdInk, 11)
    if rClk then SKELETON.dispatch("HOME") end
  end,
  drawKeypad = function(x0, y0, w, keyY, keyH, pal, navOnly)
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
      if STATE.screen == "IDLE" then STATE.seAsleep = true; UTIL.playChirp() else SKELETON.dispatch("END") end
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
          if r == 1 and c == 2 then SKELETON.dispatch("DPAD_UP")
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
    local hingeY = y0 + UTIL.sc(230)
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

local function razrDrawScreen(lcdX, lcdY, lcdW, lcdH, pal)
  if not STATE.expanded then
    SKELETON.drawScreen(lcdX, lcdY, lcdW, lcdH, pal)
    return
  end
  if (STATE.bootTimer or 0) > 0 then BOOT.draw(lcdX, lcdY, lcdW, lcdH, pal); return end

  local _, scrClk = UTIL.zoneHit(lcdX, lcdY, lcdW, lcdH)
  if scrClk then STATE.razrElTimer = 3.5 end

  local bands = 8
  local bh = lcdH / bands
  for b = 0, bands - 1 do
    local t = b / (bands - 1)
    local col = rgbm(0.04 * (1 - t) + 0.08 * t, 0.14 * (1 - t) + 0.36 * t, 0.34 * (1 - t) + 0.68 * t, 1.00)
    ui.drawRectFilled(vec2(lcdX, lcdY + b * bh), vec2(lcdX + lcdW, lcdY + (b + 1) * bh + 0.5), col, 0)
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

  local softH = UTIL.sc(16)
  local softY = lcdY + lcdH - softH
  ui.drawRectFilled(vec2(lcdX, softY), vec2(lcdX + lcdW, lcdY + lcdH), rgbm(0.02, 0.06, 0.16, 0.88), 0)
  ui.drawLine(vec2(lcdX, softY), vec2(lcdX + lcdW, softY), pal.accent, 1.0)

  local lLbl = (STATE.screen == "IDLE") and "Contacts" or "Select"
  if STATE.screen == "PHONE" then lLbl = (STATE.callState == "IDLE") and "Call" or "End"
  elseif STATE.screen == "SMS" then lLbl = "MockRX"
  elseif STATE.screen == "OPTIONS" then lLbl = "Change"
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
    local cM = UTIL.measure("CINGULAR", 11)
    UTIL.drawTxt(vec2(ix + (iw - cM.x) * 0.5, iy + UTIL.sc(16)), "CINGULAR", pal.lcdInkDim, 11)
    local tM = UTIL.measure("9:16 pm", 15)
    UTIL.drawTxt(vec2(ix + (iw - tM.x) * 0.5, iy + ih * 0.42), "9:16 pm", pal.lcdInk, 15)
    local dM = UTIL.measure("11-Dec-26", 11)
    UTIL.drawTxt(vec2(ix + (iw - dM.x) * 0.5, iy + ih * 0.42 + tM.y + UTIL.sc(2)), "11-Dec-26", pal.lcdInkDim, 11)
  elseif STATE.screen == "HOME" then
    local hdrY, hdrH = iy + UTIL.sc(11), UTIL.sc(15)
    ui.drawRectFilled(vec2(lcdX, hdrY), vec2(lcdX + lcdW, hdrY + hdrH), rgbm(0.02, 0.08, 0.22, 0.78), 0)
    local activeApp = CFG.MENU_APPS[STATE.menuIdx] or CFG.MENU_APPS[1]
    local hdrTxt = "Menu: " .. activeApp.label
    local tM = UTIL.measure(hdrTxt, 11)
    UTIL.drawTxt(vec2(ix + (iw - tM.x) * 0.5, hdrY + 1), hdrTxt, pal.lcdInk, 11)

    local gridY = iy + UTIL.sc(26)
    local gridH = ih - UTIL.sc(26) - softH
    local gap = UTIL.sc(4)
    local cw = (iw - gap * 2) / 3
    local ch = (gridH - gap * 2) / 3
    local tiles = {
      { kind = "phone",    app = 1 },   { kind = "sms",      app = 2 },   { kind = "web",      app = nil },
      { kind = "settings", app = 3 },   { kind = "games",    app = 4 },   { kind = "camera",   app = nil },
      { kind = "contacts", app = nil }, { kind = "calendar", app = nil }, { kind = "music",    app = nil }
    }
    for idx, t in ipairs(tiles) do
      local c = (idx - 1) % 3
      local r = math.floor((idx - 1) / 3)
      local tx = ix + c * (cw + gap)
      local ty = gridY + r * (ch + gap)
      local hov, clk = UTIL.zoneHit(tx, ty, cw, ch)
      if hov and t.app then STATE.menuIdx = t.app end
      local sel = (t.app ~= nil and STATE.menuIdx == t.app)
      if sel then
        ui.drawRectFilled(vec2(tx, ty), vec2(tx + cw, ty + ch), rgbm(0.12, 0.56, 1.00, 0.34), UTIL.sc(4))
        ui.drawRect(vec2(tx, ty), vec2(tx + cw, ty + ch), pal.accent, UTIL.sc(4), 1.3)
      end
      local baseR = math.min(cw, ch) * 0.27
      UTIL.drawAppGlyph(t.kind, tx + cw * 0.5, ty + ch * 0.5, sel and (baseR * 1.32) or baseR, pal.lcdBg)
      if clk then
        if t.app then SKELETON.dispatch("SOFTKEY_L") else UTIL.playChirp() end
      end
    end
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
      local skinNames = { legacy_stock = "DW-2001", nokia_3320 = "3320", se_k800i = "K800i", moto_razr_v3 = "RAZR V3" }
      local rows = (STATE.screen == "PHONE") and { "PADDOCK RADIO", "DBWORKS [HOST]", "MARCO_RALLY" }
        or { "Theme: " .. (skinNames[STORE.skinId] or "RAZR V3"), "Alert: " .. CFG.ALERT_MODES[STORE.alertIdx], "Keypad: " .. CFG.KEYPAD_MODES[STORE.keypadMode or 1], "Reset Scale 1.0x", "Test Ringtone" }
      local rowH = UTIL.sc(18)
      local thumbH = math.max(UTIL.sc(10), listH / #rows)
      local thumbY = listY + ((STATE.subIdx - 1) / math.max(1, #rows - 1)) * (listH - thumbH)
      ui.drawRectFilled(vec2(sbX, thumbY), vec2(sbX + UTIL.sc(3), thumbY + thumbH), pal.accent, 1)

      for i, lbl in ipairs(rows) do
        local ry = listY + (i - 1) * rowH
        local hov, clk = UTIL.zoneHit(ix, ry, iw - UTIL.sc(6), rowH - 1)
        if hov then
          STATE.subIdx = i
          if STATE.screen == "PHONE" then STATE.callTarget = lbl end
        end
        local sel = (STATE.subIdx == i)
        if sel then
          ui.drawRectFilled(vec2(ix, ry), vec2(iw + ix - UTIL.sc(6), ry + rowH - 2), pal.accent, UTIL.sc(4))
        end
        UTIL.drawTxt(vec2(ix + UTIL.sc(4), ry + 1.5), UTIL.fitText(lbl, iw - UTIL.sc(12), 10), sel and rgbm(0.02, 0.06, 0.14, 1) or pal.lcdInk, 10)
        if clk then SKELETON.dispatch("SOFTKEY_L") end
      end
    elseif STATE.screen == "SMS" then
      local threads, threadMap = UTIL.getSmsThreads()
      if not STATE.smsThread then
        local rowH = UTIL.sc(18)
        for i = 1, math.min(4, #threads) do
          local th = threads[i]
          local ry = listY + (i - 1) * rowH
          local hov, clk = UTIL.zoneHit(ix, ry, iw - UTIL.sc(6), rowH - 1)
          if hov then STATE.subIdx = i end
          local sel = (STATE.subIdx == i)
          if sel then ui.drawRectFilled(vec2(ix, ry), vec2(iw + ix - UTIL.sc(6), ry + rowH - 2), pal.accent, UTIL.sc(4)) end
          UTIL.drawTxt(vec2(ix + 4, ry + 1.5), UTIL.fitText(string.format("%s (%d)", th.from, #th.msgs), iw - UTIL.sc(12), 10), sel and rgbm(0.02, 0.06, 0.14, 1) or pal.lcdInk, 10)
          if clk then SKELETON.dispatch("SOFTKEY_L") end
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
          local isOut = string.find(m.msg or "", "COPY THAT") ~= nil
          local bx = isOut and (ix + UTIL.sc(5)) or ix
          local hov, clk = UTIL.zoneHit(bx, ry, bubW, bubH)
          if hov then STATE.subIdx = idx end
          local sel = (STATE.subIdx == idx)
          local fillCol = sel and pal.accent or (isOut and rgbm(0.08, 0.30, 0.58, 0.88) or rgbm(0.03, 0.12, 0.28, 0.88))
          local txtCol = sel and rgbm(0.02, 0.06, 0.14, 1) or pal.lcdInk
          ui.drawRectFilled(vec2(bx, ry), vec2(bx + bubW, ry + bubH), fillCol, UTIL.sc(5))
          UTIL.drawTxt(vec2(bx + 4, ry + 1.5), m.time .. (isOut and " [SENT]" or ""), sel and txtCol or pal.accent, 9)
          UTIL.drawTxt(vec2(bx + 4, ry + UTIL.sc(12)), UTIL.fitText(m.msg, bubW - 8, 10), txtCol, 10)
          if clk then SKELETON.dispatch("SOFTKEY_L") end
        end
      end
    elseif STATE.screen == "GAMES" then
      ui.drawRectFilled(vec2(ix, listY), vec2(iw + ix - UTIL.sc(6), listY + UTIL.sc(24)), pal.accent, UTIL.sc(4))
      UTIL.drawTxt(vec2(ix + 4, listY + 2), "SNAKE.JAR // J2ME", rgbm(0.02, 0.06, 0.14, 1), 10)
      UTIL.drawTxt(vec2(ix + 4, listY + UTIL.sc(13)), "READY TO LAUNCH", rgbm(0.02, 0.06, 0.14, 1), 9)
    end
  end
end

local function razrDrawKeypad(x0, y0, w, keyY, keyH, pal, navOnly)
  local midX = x0 + w * 0.5
  local deckL, deckR = x0 + UTIL.sc(12), x0 + w - UTIL.sc(12)
  local deckW = deckR - deckL
  local pewterDark = rgbm(0.20, 0.22, 0.26, 1.00)
  local pewterMid  = rgbm(0.31, 0.34, 0.39, 1.00)
  local pewterHi   = rgbm(0.42, 0.46, 0.52, 1.00)
  local silvRing   = rgbm(0.84, 0.87, 0.92, 1.00)

  if STATE.flashTimer > 0.18 then STATE.razrElTimer = 3.5 end
  STATE.razrElTimer = math.max(0, (STATE.razrElTimer or 0) - 0.016)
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
  for r = 1, 3 do
    local baseY = gridY + r * ch
    for s = 0, 27 do
      local u1, u2 = s / 28, (s + 1) / 28
      drawElLine(
        vec2(deckL + 2 + (deckW - 4) * u1, baseY - math.cos(u1 * math.pi * 2) * waveAmp),
        vec2(deckL + 2 + (deckW - 4) * u2, baseY - math.cos(u2 * math.pi * 2) * waveAmp),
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
        if r == 1 and c == 2 then SKELETON.dispatch("DPAD_UP")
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
BOOT.trigger(STORE.skinId)

local API = {}

function API.update(dt)
  local d = dt or 0.016
  STATE.clock = STATE.clock + d
  if STATE.bootTimer > 0 then STATE.bootTimer = math.max(0, STATE.bootTimer - d) end
  if STATE.flashTimer > 0 then STATE.flashTimer = math.max(0, STATE.flashTimer - d) end
  if STATE.replyTimer > 0 then STATE.replyTimer = math.max(0, STATE.replyTimer - d) end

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
  local activeSkin = SKINS[STORE.skinId] or SKINS.legacy_stock
  SKELETON.render(activeSkin)
end

return API
