-- ============================================================================
-- [ROOT@DBWORKS-OVNI // KERNEL_TTY0] — HACKER STEWARD & DIAGNOSTIC CONSOLE
-- Version: v1.6.2-admin
-- ============================================================================
local ADM_VER = "v1.6.2-admin"
local admStore = ac.storage({
  dbgX = 30, dbgY = 460, dbgW = 680, dbgH = 460,
  tab = "sys",
  cliHist = ""
})
local hudFinStore = ac.storage({ finishSpMap = "" })

local dbgVisible = false
local dbgTab = admStore.tab or "sys"
local dbgPos = vec2(admStore.dbgX or 30, admStore.dbgY or 460)
local dbgSize = vec2(math.max(580, admStore.dbgW or 680), math.max(380, admStore.dbgH or 460))
local dbgDragging, dbgResizing = false, false
local dbgOffset, dbgResizeStart, dbgResizeOrig = vec2(0, 0), vec2(0, 0), vec2(680, 460)
local keyCd = 0

local lastTel1Sent, lastTel2Sent, lastHudPkt, lastReloadStatus = "None yet", "None yet", "Waiting...", "Synced"
local toggleEditorFn = nil
local lastUpdateClock = os.clock()
local pktLog = {}
local pktFilter = "ALL" -- ALL | TX | RX | WARN
local pktFrozen = false
local pktScroll = 0
local pktSelectedIdx = 0
local copyToastUntil = 0
local copyToastMsg = ""

-- Command Deck & CLI State
local cliInput = ""
local cliHistory = {}
local cliHistIdx = 0
local startSpDraft = ""
local finishSpDraft = ""
local cutGraceDraft = "8.0"
local cutRateDraft = "0.35"
local expIdDraft = "1"
local expFromDraft = "0.0000"
local expToDraft = "0.0500"
local adminPwDraft = ""

-- Steward DB_PURGE State
local admRunsList = {}
local admRunsStatus = "Click [QUERY_DB] to load stage runs"
local armedWipeKey = nil
local runsScroll = 0

local C = {
  bg        = rgbm(0.016, 0.028, 0.020, 0.95),
  panel     = rgbm(0.028, 0.048, 0.034, 0.94),
  panelAlt  = rgbm(0.036, 0.062, 0.044, 0.94),
  border    = rgbm(0.10, 0.62, 0.30, 0.85),
  borderDim = rgbm(0.07, 0.34, 0.18, 0.72),
  green     = rgbm(0.10, 1.00, 0.43, 1.00),
  greenSoft = rgbm(0.10, 1.00, 0.43, 0.16),
  amber     = rgbm(1.00, 0.72, 0.18, 1.00),
  amberSoft = rgbm(1.00, 0.72, 0.18, 0.18),
  red       = rgbm(1.00, 0.18, 0.30, 1.00),
  redSoft   = rgbm(1.00, 0.18, 0.30, 0.22),
  cyan      = rgbm(0.20, 0.92, 0.96, 1.00),
  text      = rgbm(0.84, 0.98, 0.88, 1.00),
  muted     = rgbm(0.42, 0.66, 0.50, 0.95),
  scanline  = rgbm(0.00, 0.00, 0.00, 0.16)
}

local function setToast(msg)
  copyToastMsg = msg
  copyToastUntil = os.clock() + 2.4
end

local function copyToClipboard(txt, label)
  if not txt or txt == "" then return end
  local ok = pcall(function()
    if ac.setClipboardText then ac.setClipboardText(txt) end
  end)
  if ok then
    setToast("COPIED TO CLIPBOARD: " .. (label or (tostring(#txt) .. "B")))
  else
    setToast("CLIPBOARD API UNAVAILABLE")
  end
end

local function pushLog(dir, rawMsg, warn)
  if pktFrozen then return end
  local ts = string.format("%.1fs", os.clock())
  local bytes = #rawMsg
  local isOver = (bytes > 190) or (warn == true)
  table.insert(pktLog, 1, {
    ts = ts,
    dir = dir, -- "TX" | "RX" | "SYS"
    bytes = bytes,
    raw = rawMsg,
    warn = isOver
  })
  if #pktLog > 150 then table.remove(pktLog) end
end

local function setReloadStatus(st)
  lastReloadStatus = tostring(st or "Unknown")
  if string.sub(lastReloadStatus, 1, 3) ~= "ERR" then
    lastUpdateClock = os.clock()
  end
  pushLog("SYS", "HOT_RELOAD -> " .. lastReloadStatus, string.sub(lastReloadStatus, 1, 3) == "ERR")
end

local function execChatCmd(cmd)
  if not cmd or cmd == "" then return end
  local clean = string.gsub(cmd, "^%s*(.-)%s*$", "%1")
  if clean == "" then return end
  if #clean > 190 then
    setToast("BLOCKED: PACKET EXCEEDS 190B (" .. #clean .. "B)")
    return
  end
  table.insert(cliHistory, 1, clean)
  if #cliHistory > 25 then table.remove(cliHistory) end
  cliHistIdx = 0
  ac.sendChatMessage(clean)
  setToast("EXEC -> " .. string.sub(clean, 1, 44))
end

local function getTrackKeySafe()
  local id = "default"
  pcall(function()
    if ac.getTrackID then id = ac.getTrackID() or "default" end
  end)
  return string.gsub(id, "[^%w_%-]", "_")
end

local function getStoredFinishSpline()
  local tk = getTrackKeySafe()
  local val = string.match(hudFinStore.finishSpMap or "", tk .. "=([%d%.]+)")
  local num = tonumber(val)
  if num and num > 0.05 and num <= 1.0 then return num end
  return nil
end

local function isHov(x, y, w, h)
  local mp = ui.mousePos()
  return mp.x >= x and mp.x <= (x + w) and mp.y >= y and mp.y <= (y + h)
end

local function drawTermBtn(pos, sz, lbl, tone)
  local hov = isHov(pos.x, pos.y, sz.x, sz.y)
  local bg, bd, tx = C.panel, C.borderDim, C.text
  if tone == "active" then
    bg, bd, tx = C.greenSoft, C.green, C.green
  elseif tone == "danger" then
    bg, bd, tx = C.redSoft, C.red, C.red
  elseif tone == "amber" then
    bg, bd, tx = C.amberSoft, C.amber, C.amber
  elseif hov then
    bg, bd, tx = C.panelAlt, C.green, C.green
  end
  ui.drawRectFilled(pos, pos + sz, bg, 2)
  ui.drawRect(pos, pos + sz, bd, 2, (tone == "active" or tone == "danger" or hov) and 1.2 or 1.0)
  ui.pushFont(ui.Font.Small)
  local m = ui.measureText(lbl)
  ui.setCursor(pos + vec2(math.max(5, math.floor((sz.x - m.x) * 0.5)), math.max(2, math.floor((sz.y - m.y) * 0.5))))
  ui.textColored(lbl, tx)
  ui.popFont()
  return hov and ui.mouseClicked(ui.MouseButton.Left)
end

local function wrapLines(text, maxChars)
  local out = {}
  local str = tostring(text or "")
  if #str == 0 then return { "" } end
  local step = math.max(24, maxChars)
  local i = 1
  while i <= #str do
    table.insert(out, string.sub(str, i, i + step - 1))
    i = i + step
  end
  return out
end

local function onChatDbg(msg, sender)
  if not msg or msg == "" then return false end
  local trimmed = string.gsub(msg, "^%s*(.-)%s*$", "%1")
  local low = string.lower(trimmed)

  if low == "!debug" then
    dbgVisible = not dbgVisible
    return true
  end

  if string.sub(low, 1, 6) == "!tel1|" then
    lastTel1Sent = string.format("%dB (%s...)", #trimmed, string.sub(trimmed, 1, 20))
    pushLog("TX", trimmed, #trimmed > 190)
  elseif string.sub(low, 1, 6) == "!tel2|" then
    lastTel2Sent = string.format("%dB (%s...)", #trimmed, string.sub(trimmed, 1, 20))
    pushLog("TX", trimmed, #trimmed > 190)
  elseif string.sub(low, 1, 5) == "!tel|" then
    lastTel1Sent = string.format("LEGACY %dB", #trimmed)
    pushLog("TX", trimmed, #trimmed > 186)
  elseif string.sub(low, 1, 1) == "!" or string.sub(low, 1, 9) == "/setstart" or string.sub(low, 1, 10) == "/setfinish"
      or string.sub(low, 1, 8) == "/cutrule" or string.sub(low, 1, 7) == "/cutexp" then
    pushLog("TX", trimmed, #trimmed > 190)
  elseif string.sub(trimmed, 1, 5) == "[HUD]" then
    lastHudPkt = trimmed
    local payload = string.sub(trimmed, 6)
    if string.sub(payload, 1, 14) == "ADMRUNS|CLEAR|" then
      local cnt = string.match(payload, "^ADMRUNS|CLEAR|(%d+)") or "0"
      admRunsList = {}
      armedWipeKey = nil
      runsScroll = 0
      admRunsStatus = "LOADED " .. cnt .. " RUNS ON " .. getTrackKeySafe()
    elseif string.sub(payload, 1, 12) == "ADMRUNS|ROW|" then
      local idxS, guidS, drv, carId, msS, tStr, penS, cutsS, ssS =
        string.match(payload, "^ADMRUNS|ROW|([^|]+)|([^|]+)|([^|]+)|([^|]+)|([^|]+)|([^|]+)|([^|]+)|([^|]+)|([^|]+)$")
      if idxS and guidS then
        table.insert(admRunsList, {
          idx = tonumber(idxS) or (#admRunsList + 1),
          guid = guidS,
          driver = drv,
          carId = carId,
          lapMs = tonumber(msS) or 0,
          timeStr = tStr,
          penMs = tonumber(penS) or 0,
          cuts = tonumber(cutsS) or 0,
          ss = (ssS == "1")
        })
      end
    elseif string.sub(payload, 1, 11) == "ADMDEL|OK|" then
      admRunsStatus = "PURGED RUN -> RE-SYNCED"
      armedWipeKey = nil
      execChatCmd("!adm_runs")
    end
    pushLog("RX", trimmed, #trimmed > 190)
  end
  return false
end

local function updateDbg(dt)
  if keyCd > 0 then keyCd = keyCd - dt end
  if ac.isKeyDown(ac.KeyIndex.Menu) and ac.isKeyDown(ac.KeyIndex.D) and keyCd <= 0 then
    dbgVisible = not dbgVisible
    keyCd = 0.35
  end
end

local function fitText(str, maxW)
  local s = tostring(str or "")
  if maxW <= 12 or ui.measureText(s).x <= maxW then return s end
  while #s > 1 and ui.measureText(s .. "..").x > maxW do
    s = string.sub(s, 1, #s - 1)
  end
  return s .. ".."
end

local function drawKV(x, y, valX, k, v, vCol, maxRightX)
  ui.pushFont(ui.Font.Small)
  ui.setCursor(vec2(x, y))
  ui.textColored(k, C.muted)
  local disp = tostring(v)
  if maxRightX then
    disp = fitText(disp, maxRightX - valX - 6)
  end
  ui.setCursor(vec2(valX, y))
  ui.textColored(disp, vCol or C.text)
  ui.popFont()
end

local function drawSubBox(x, y, w, h, title, accentCol)
  local acCol = accentCol or C.border
  ui.drawRectFilled(vec2(x, y), vec2(x + w, y + h), C.panel, 2)
  ui.drawRect(vec2(x, y), vec2(x + w, y + h), C.borderDim, 2, 1.0)
  ui.drawRectFilled(vec2(x, y), vec2(x + w, y + 2), acCol, 0)
  ui.pushFont(ui.Font.Small)
  ui.setCursor(vec2(x + 8, y + 4))
  ui.textColored(title, acCol)
  ui.popFont()
end

local function drawDbg(hudMod, meta)
  if not dbgVisible then return end
  meta = meta or {}
  local mp = ui.mousePos()
  local x0, y0, w, h = dbgPos.x, dbgPos.y, dbgSize.x, dbgSize.y

  local inGrip = mp.x >= (x0 + w - 16) and mp.x <= (x0 + w) and mp.y >= (y0 + h - 16) and mp.y <= (y0 + h)
  if inGrip and ui.mouseClicked(ui.MouseButton.Left) then
    dbgResizing = true
    dbgResizeStart = mp
    dbgResizeOrig = vec2(w, h)
  end
  if dbgResizing then
    if ui.mouseDown(ui.MouseButton.Left) then
      local d = mp - dbgResizeStart
      w = math.max(580, math.floor(dbgResizeOrig.x + d.x))
      h = math.max(380, math.floor(dbgResizeOrig.y + d.y))
      dbgSize = vec2(w, h)
      admStore.dbgW, admStore.dbgH = w, h
    else
      dbgResizing = false
    end
  end

  local inHdr = not dbgResizing and mp.x >= x0 and mp.x <= (x0 + w - 34) and mp.y >= y0 and mp.y <= (y0 + 26)
  if inHdr and ui.mouseClicked(ui.MouseButton.Left) then
    dbgDragging = true
    dbgOffset = mp - dbgPos
  end
  if dbgDragging then
    if ui.mouseDown(ui.MouseButton.Left) then
      dbgPos = mp - dbgOffset
      x0, y0 = dbgPos.x, dbgPos.y
      admStore.dbgX, admStore.dbgY = x0, y0
    else
      dbgDragging = false
    end
  end

  ui.drawRectFilled(vec2(x0, y0), vec2(x0 + w, y0 + h), C.bg, 3)
  for sy = y0 + 4, y0 + h - 4, 4 do
    ui.drawLine(vec2(x0 + 2, sy), vec2(x0 + w - 2, sy), C.scanline, 1.0)
  end
  ui.drawRect(vec2(x0, y0), vec2(x0 + w, y0 + h), C.border, 3, 1.4)
  ui.drawRectFilled(vec2(x0 + 1, y0 + 1), vec2(x0 + w - 1, y0 + 24), rgbm(0.03, 0.11, 0.06, 0.96), 2)

  local blink = ((math.floor(os.clock() * 2.5) % 2) == 0) and "_" or " "
  ui.pushFont(ui.Font.Main)
  ui.setCursor(vec2(x0 + 10, y0 + 4))
  ui.textColored("[ROOT@DBWORKS-OVNI // KERNEL_TTY0]" .. blink, C.green)
  ui.popFont()

  ui.pushFont(ui.Font.Small)
  local verStr = ADM_VER .. " | UID=0(STEWARD)"
  local verW = ui.measureText(verStr).x
  ui.setCursor(vec2(x0 + w - verW - 36, y0 + 6))
  ui.textColored(verStr, C.muted)
  ui.popFont()

  if drawTermBtn(vec2(x0 + w - 28, y0 + 3), vec2(22, 18), "X", "danger") then
    dbgVisible = false
    return
  end

  local car, sim = ac.getCar(0), ac.getSim()
  local st = (hudMod and hudMod.getDebug) and hudMod.getDebug() or {}
  local rec = st.rec or {}
  local finSp = getStoredFinishSpline()

  -- Live Telemetry Status Ribbon (auto-clamped to window width)
  local ribY = y0 + 28
  ui.drawRectFilled(vec2(x0 + 8, ribY), vec2(x0 + w - 8, ribY + 20), C.panel, 2)
  ui.drawRect(vec2(x0 + 8, ribY), vec2(x0 + w - 8, ribY + 20), C.borderDim, 2, 1.0)
  ui.pushFont(ui.Font.Small)
  local tkName = getTrackKeySafe()
  local finBadge = finSp and string.format("FIN:%.4f", finSp) or (rec.finishCalibrated and "FIN:CAL" or "FIN:NONE")
  local gateBadge = st.armed and "GATE:ARMED" or "GATE:IDLE"
  local ribTxt = string.format("STAGE:%s | START:%.4f | %s | %s | BUF:%d/150",
    tkName, st.startSp or 0, finBadge, gateBadge, #pktLog)
  ui.setCursor(vec2(x0 + 14, ribY + 3))
  ui.textColored(fitText(ribTxt, w - 28), rec.desyncInvalid and C.red or C.cyan)
  ui.popFont()

  -- Navigation Tabs + Global Action Keys (scales dynamically with window width)
  local tabY = y0 + 52
  local tabs = {
    { id = "sys",  lbl = "01:SYS_MON",    short = "01:SYS" },
    { id = "cmd",  lbl = "02:ROOT_CMD",   short = "02:CMD" },
    { id = "runs", lbl = "03:DB_PURGE",   short = "03:DB" },
    { id = "ffi",  lbl = "04:FFI_PROBE",  short = "04:FFI" },
    { id = "wire", lbl = "05:WIRE_SNIFF", short = "05:WIRE" }
  }
  local actW = 226
  local tabsAreaW = w - 16 - actW - 6
  local tw = math.floor((tabsAreaW - (#tabs - 1) * 4) / #tabs)
  local useShort = tw < 86
  local tx = x0 + 8
  for _, tb in ipairs(tabs) do
    local lbl = useShort and ("[" .. tb.short .. "]") or ("[" .. tb.lbl .. "]")
    if drawTermBtn(vec2(tx, tabY), vec2(tw, 21), lbl, (dbgTab == tb.id) and "active" or nil) then
      dbgTab = tb.id
      admStore.tab = dbgTab
      if dbgTab == "runs" and #admRunsList == 0 then
        execChatCmd("!adm_runs")
      end
    end
    tx = tx + tw + 4
  end

  if drawTermBtn(vec2(x0 + w - 232, tabY), vec2(74, 21), "[3D_EDIT]", "active") then
    if toggleEditorFn then toggleEditorFn() else execChatCmd("!editor") end
  end
  if drawTermBtn(vec2(x0 + w - 154, tabY), vec2(70, 21), "[SYNC_LB]", "amber") then
    execChatCmd("!lb")
  end
  if drawTermBtn(vec2(x0 + w - 80, tabY), vec2(72, 21), "[!RELOAD]", "danger") then
    execChatCmd("!reload")
  end

  local bodyTop = tabY + 26
  if os.clock() < copyToastUntil then
    ui.drawRectFilled(vec2(x0 + 8, bodyTop), vec2(x0 + w - 8, bodyTop + 18), C.greenSoft, 2)
    ui.drawRect(vec2(x0 + 8, bodyTop), vec2(x0 + w - 8, bodyTop + 18), C.green, 2, 1.0)
    ui.pushFont(ui.Font.Small)
    ui.setCursor(vec2(x0 + 14, bodyTop + 2))
    ui.textColored(">> " .. copyToastMsg, C.green)
    ui.popFont()
    bodyTop = bodyTop + 22
  end

  local bx, by, bw, bh = x0 + 8, bodyTop, w - 16, (y0 + h - 10) - bodyTop

  -- ==========================================================================
  -- TAB 01: SYS_MON (Kernel Telemetry, Anti-Exploit Watchdog & Cut Daemon)
  -- ==========================================================================
  if dbgTab == "sys" then
    local halfW = math.floor((bw - 8) / 2)
    local topBoxH = math.max(134, math.floor((bh - 8) * 0.50))
    local stepL = math.max(15, math.floor((topBoxH - 24) / 6))
    local lMaxX = bx + halfW
    drawSubBox(bx, by, halfW, topBoxH, "KERNEL & GITHUB LIVE-RELOAD DAEMON", C.green)
    local ago = math.max(0, math.floor(os.clock() - lastUpdateClock))
    local nextStr = meta.nextPoll and (tostring(meta.nextPoll) .. "s") or "auto"
    local yL = by + 21
    drawKV(bx + 8, yL, bx + 106, "GitHub Sync:", string.format("%s (%ds ago | next:%s)", lastReloadStatus, ago, nextStr),
      string.sub(lastReloadStatus, 1, 3) == "ERR" and C.red or C.green, lMaxX)
    yL = yL + stepL
    drawKV(bx + 8, yL, bx + 106, "HUD Core:", hudMod and ("ONLINE (" .. tostring(meta.hudBytes or 0) .. " B)") or "OFFLINE",
      hudMod and C.green or C.red, lMaxX)
    yL = yL + stepL
    drawKV(bx + 8, yL, bx + 106, "LB Buckets:", string.format("Ov:%d | SS:%d | Cars:%d", st.rows or 0, st.rowsSs or 0, st.cars or 0), C.text, lMaxX)
    yL = yL + stepL
    drawKV(bx + 8, yL, bx + 106, "Last !tel1:", lastTel1Sent, C.amber, lMaxX)
    yL = yL + stepL
    drawKV(bx + 8, yL, bx + 106, "Last !tel2:", lastTel2Sent, C.amber, lMaxX)
    yL = yL + stepL
    drawKV(bx + 8, yL, bx + 106, "Recorder:", rec.lastTelStatus or (rec.active and "ACTIVE" or "STANDBY"), C.cyan, lMaxX)

    local rx = bx + halfW + 8
    local rMaxX = rx + halfW
    drawSubBox(rx, by, halfW, topBoxH, "TIMING & ANTI-EXPLOIT WATCHDOG", rec.desyncInvalid and C.red or C.cyan)
    local yR = by + 21
    local desyncActive = rec.desyncInvalid == true
    drawKV(rx + 8, yR, rx + 114, "START->START:", desyncActive and "LOCKED [DESYNC]" or "ARMED_OK", desyncActive and C.red or C.green, rMaxX)
    yR = yR + stepL
    drawKV(rx + 8, yR, rx + 114, "LeftStartZone:", tostring(rec.leftStartZone or false), rec.leftStartZone and C.amber or C.muted, rMaxX)
    yR = yR + stepL
    drawKV(rx + 8, yR, rx + 114, "Launch Gate:", string.format("arm=%s | srv=%s | %.1fs", tostring(st.armed), tostring(st.confirmed), st.hold or 0), C.text, rMaxX)
    yR = yR + stepL
    local zHold = rec.savedZeroTo100 or rec.zeroTo100 or st.armedZeroTo100
    drawKV(rx + 8, yR, rx + 114, "0-100 Hold:", zHold and string.format("%.2fs (lazy=%s)", zHold, tostring(rec.savedLaunchActive or false)) or "Waiting...", C.amber, rMaxX)
    yR = yR + stepL
    drawKV(rx + 8, yR, rx + 114, "Finish Sync:", string.format("cal=%s | srvNeeds=%s", tostring(rec.finishCalibrated or false), tostring(rec.serverNeedsFinish or false)),
      rec.finishCalibrated and C.green or C.amber, rMaxX)
    if desyncActive then
      if drawTermBtn(vec2(rx + 8, by + topBoxH - 23), vec2(halfW - 16, 19), "[OVERRIDE: CLEAR DESYNC]", "danger") then
        rec.desyncInvalid = false
        rec.leftStartZone = false
        setToast("CLEARED LOCAL TIMING DESYNC LOCKOUT")
      end
    end

    local botY = by + topBoxH + 8
    local botH = bh - topBoxH - 8
    local stepB = math.max(15, math.floor((botH - 24) / 5))
    local bMaxX = bx + bw
    drawSubBox(bx, botY, bw, botH, "RALLY CUT PENALTY DAEMON & SPLINE MONITOR", C.amber)
    local exCount = 0
    if rec.cutExceptions then
      for _ in pairs(rec.cutExceptions) do exCount = exCount + 1 end
    end
    local spNow = car and (car.splinePosition or 0) or 0
    local inPit = car and (car.isInPit or car.isInPitlane) or false
    local penSec = (rec.cutPenaltyMs or 0) / 1000.0
    local yB = botY + 21
    drawKV(bx + 8, yB, bx + 142, "Active Cut Rule:", string.format("Grace = %.1fm  |  Penalty = %.2fs/m", rec.cutGraceM or 8.0, rec.cutSecPerM or 0.35), C.amber, bMaxX)
    yB = yB + stepB
    drawKV(bx + 8, yB, bx + 142, "Cut Exceptions:", string.format("%d zone(s) loaded  |  InExemptNow = %s", exCount, tostring(rec.isCutExempt and rec.isCutExempt(spNow) or false)), C.cyan, bMaxX)
    yB = yB + stepB
    drawKV(bx + 8, yB, bx + 142, "Current Run Cuts:", string.format("%d jump(s)  |  Penalty = +%.2fs (%d ms)", rec.cutJumpCount or 0, penSec, rec.cutPenaltyMs or 0),
      penSec > 0 and C.red or C.green, bMaxX)
    yB = yB + stepB
    drawKV(bx + 8, yB, bx + 142, "Vehicle Spline:", string.format("sp = %.4f  |  start = %.4f  |  finish = %s  |  inPit = %s",
      spNow, st.startSp or 0, finSp and string.format("%.4f", finSp) or "UNSET", tostring(inPit)), C.text, bMaxX)
    yB = yB + stepB
    drawKV(bx + 8, yB, bx + 142, "Latest [HUD] RX:", lastHudPkt, C.muted, bMaxX)

  -- ==========================================================================
  -- TAB 02: ROOT_CMD (Interactive Steward Command Deck & Live CLI)
  -- ==========================================================================
  elseif dbgTab == "cmd" then
    local remH = bh - 18
    local b1H = math.max(72, math.floor(remH * 0.24))
    local b2H = math.max(94, math.floor(remH * 0.33))
    local b3H = math.max(50, math.floor(remH * 0.19))
    local b4H = math.max(52, remH - b1H - b2H - b3H)
    local curY = by

    drawSubBox(bx, curY, bw, b1H, "01 // STAGE SPLINE CALIBRATION (/setstart & /setfinish)", C.green)
    local spNow = car and (car.splinePosition or 0) or 0
    local spNowStr = string.format("%.4f", spNow)
    local r1Y, capW = curY + 20, math.floor((bw - 156) / 2)
    ui.pushFont(ui.Font.Small)
    ui.setCursor(vec2(bx + 8, r1Y + 3))
    ui.textColored("LIVE SP: " .. spNowStr, C.cyan)
    ui.popFont()
    if drawTermBtn(vec2(bx + 144, r1Y), vec2(capW, 20), "[CAP -> /setstart " .. spNowStr .. "]", "active") then
      execChatCmd("/setstart " .. spNowStr)
    end
    if drawTermBtn(vec2(bx + 148 + capW, r1Y), vec2(bw - 156 - capW, 20), "[CAP -> /setfinish " .. spNowStr .. "]", "amber") then
      execChatCmd("/setfinish " .. spNowStr)
    end

    local r2Y, halfCmdW = curY + math.max(44, b1H - 27), math.floor((bw - 24) / 2)
    ui.pushFont(ui.Font.Small)
    ui.setCursor(vec2(bx + 8, r2Y + 3))
    ui.textColored("Start:", C.muted)
    local sInpW = math.max(52, halfCmdW - 134)
    ui.setCursor(vec2(bx + 50, r2Y))
    local sIn = ui.inputText("##admStartSp", startSpDraft, ui.InputTextFlags.None, vec2(sInpW, 21))
    if sIn ~= nil then startSpDraft = sIn end
    if drawTermBtn(vec2(bx + 54 + sInpW, r2Y), vec2(78, 21), "SET_START", "active") and startSpDraft ~= "" then
      execChatCmd("/setstart " .. startSpDraft)
    end

    local rx2 = bx + halfCmdW + 16
    ui.setCursor(vec2(rx2, r2Y + 3))
    ui.textColored("Finish:", C.muted)
    local fInpW = math.max(52, halfCmdW - 142)
    ui.setCursor(vec2(rx2 + 48, r2Y))
    local fIn = ui.inputText("##admFinSp", finishSpDraft, ui.InputTextFlags.None, vec2(fInpW, 21))
    if fIn ~= nil then finishSpDraft = fIn end
    if drawTermBtn(vec2(rx2 + 52 + fInpW, r2Y), vec2(84, 21), "SET_FINISH", "amber") and finishSpDraft ~= "" then
      execChatCmd("/setfinish " .. finishSpDraft)
    end
    ui.popFont()
    curY = curY + b1H + 6

    drawSubBox(bx, curY, bw, b2H, "02 // RALLY CUT PENALTY DAEMON (/cutrule & /cutexp)", C.amber)
    local cr1Y = curY + 21
    ui.pushFont(ui.Font.Small)
    ui.setCursor(vec2(bx + 8, cr1Y + 3))
    ui.textColored("Grace:", C.muted)
    ui.setCursor(vec2(bx + 50, cr1Y))
    local gIn = ui.inputText("##cutGrace", cutGraceDraft, ui.InputTextFlags.None, vec2(46, 21))
    if gIn ~= nil then cutGraceDraft = gIn end

    ui.setCursor(vec2(bx + 102, cr1Y + 3))
    ui.textColored("Sec/m:", C.muted)
    ui.setCursor(vec2(bx + 144, cr1Y))
    local rIn = ui.inputText("##cutRate", cutRateDraft, ui.InputTextFlags.None, vec2(46, 21))
    if rIn ~= nil then cutRateDraft = rIn end

    local crArea, crX = bw - 202, bx + 196
    local crW = math.floor((crArea - 12) / 4)
    if drawTermBtn(vec2(crX, cr1Y), vec2(crW, 21), "SET_MAP", "amber") then
      execChatCmd("/cutrule " .. cutGraceDraft .. " " .. cutRateDraft)
    end
    if drawTermBtn(vec2(crX + crW + 4, cr1Y), vec2(crW, 21), "DEFAULT", nil) then
      execChatCmd("/cutrule default " .. cutGraceDraft .. " " .. cutRateDraft)
    end
    if drawTermBtn(vec2(crX + (crW + 4) * 2, cr1Y), vec2(crW, 21), "RESET", "danger") then
      execChatCmd("/cutrule reset")
    end
    if drawTermBtn(vec2(crX + (crW + 4) * 3, cr1Y), vec2(crArea - (crW + 4) * 3, 21), "SHOW", nil) then
      execChatCmd("/cutrule show")
    end

    local cr2Y = curY + math.floor(b2H * 0.48)
    ui.setCursor(vec2(bx + 8, cr2Y + 3))
    ui.textColored("Id:", C.muted)
    ui.setCursor(vec2(bx + 28, cr2Y))
    local eId = ui.inputText("##expId", expIdDraft, ui.InputTextFlags.None, vec2(28, 21))
    if eId ~= nil then expIdDraft = eId end

    ui.setCursor(vec2(bx + 62, cr2Y + 3))
    ui.textColored("From:", C.muted)
    ui.setCursor(vec2(bx + 98, cr2Y))
    local eFr = ui.inputText("##expFrom", expFromDraft, ui.InputTextFlags.None, vec2(56, 21))
    if eFr ~= nil then expFromDraft = eFr end

    ui.setCursor(vec2(bx + 160, cr2Y + 3))
    ui.textColored("To:", C.muted)
    ui.setCursor(vec2(bx + 182, cr2Y))
    local eTo = ui.inputText("##expTo", expToDraft, ui.InputTextFlags.None, vec2(56, 21))
    if eTo ~= nil then expToDraft = eTo end

    local exArea, exX = bw - 250, bx + 244
    local exW = math.floor((exArea - 8) / 3)
    if drawTermBtn(vec2(exX, cr2Y), vec2(exW, 21), "ADD_ZONE", "active") then
      execChatCmd("/cutexp " .. expIdDraft .. " " .. expFromDraft .. " " .. expToDraft)
    end
    if drawTermBtn(vec2(exX + exW + 4, cr2Y), vec2(exW, 21), "DEL_ZONE", "danger") then
      execChatCmd("/cutexp " .. expIdDraft .. " delete")
    end
    if drawTermBtn(vec2(exX + (exW + 4) * 2, cr2Y), vec2(exArea - (exW + 4) * 2, 21), "LIST", nil) then
      execChatCmd("/cutexp list")
    end

    local cr3Y, capHalf = curY + b2H - 23, math.floor((bw - 20) / 2)
    if drawTermBtn(vec2(bx + 8, cr3Y), vec2(capHalf, 19), "[CAPTURE CURRENT SP -> FROM]", nil) then
      expFromDraft = spNowStr
    end
    if drawTermBtn(vec2(bx + 12 + capHalf, cr3Y), vec2(bw - 20 - capHalf, 19), "[CAPTURE CURRENT SP -> TO]", nil) then
      expToDraft = spNowStr
    end
    ui.popFont()
    curY = curY + b2H + 6

    drawSubBox(bx, curY, bw, b3H, "03 // SYSTEM & AUTHENTICATION OPS", C.cyan)
    local sysY = curY + math.max(21, math.floor((b3H - 21) * 0.5) + 4)
    ui.pushFont(ui.Font.Small)
    ui.setCursor(vec2(bx + 8, sysY + 3))
    ui.textColored("/admin:", C.muted)
    local pwW = math.max(72, math.floor(bw * 0.17))
    ui.setCursor(vec2(bx + 54, sysY))
    local pwIn = ui.inputText("##admPw", adminPwDraft, ui.InputTextFlags.Password, vec2(pwW, 21))
    if pwIn ~= nil then adminPwDraft = pwIn end
    local qStart = bx + 58 + pwW
    local qArea = (bx + bw - 8) - qStart
    local qBtnW = math.floor((qArea - 20) / 6)
    if drawTermBtn(vec2(qStart, sysY), vec2(qBtnW, 21), "AUTH", "active") and adminPwDraft ~= "" then
      execChatCmd("/admin " .. adminPwDraft)
      adminPwDraft = ""
    end
    if drawTermBtn(vec2(qStart + qBtnW + 4, sysY), vec2(qBtnW, 21), "!syncarm", nil) then execChatCmd("!syncarm") end
    if drawTermBtn(vec2(qStart + (qBtnW + 4) * 2, sysY), vec2(qBtnW, 21), "!mynum", nil) then execChatCmd("!mynum") end
    if drawTermBtn(vec2(qStart + (qBtnW + 4) * 3, sysY), vec2(qBtnW, 21), "!adm_runs", "amber") then
      dbgTab = "runs"; admStore.tab = "runs"; execChatCmd("!adm_runs")
    end
    if drawTermBtn(vec2(qStart + (qBtnW + 4) * 4, sysY), vec2(qBtnW, 21), "!reload", nil) then execChatCmd("!reload") end
    if drawTermBtn(vec2(qStart + (qBtnW + 4) * 5, sysY), vec2(qArea - (qBtnW + 4) * 5, 21), "/reloadall", "danger") then execChatCmd("/reloadall") end
    ui.popFont()
    curY = curY + b3H + 6

    drawSubBox(bx, curY, bw, b4H, "04 // RAW KERNEL COMMAND PROMPT (TYPE ANY / OR ! COMMAND)", C.green)
    local cliY = curY + math.max(22, math.floor((b4H - 22) * 0.5) + 4)
    ui.pushFont(ui.Font.Small)
    ui.setCursor(vec2(bx + 8, cliY + 3))
    ui.textColored("root@ac:~#", C.green)
    local inpW = bw - 210
    ui.setCursor(vec2(bx + 82, cliY))
    local cIn = ui.inputText("##rawCli", cliInput, ui.InputTextFlags.None, vec2(inpW, 22))
    if cIn ~= nil then cliInput = cIn end
    if isHov(bx + 82, cliY, inpW, 22) and ac.isKeyDown(ac.KeyIndex.Return) and keyCd <= 0 and cliInput ~= "" then
      execChatCmd(cliInput)
      cliInput = ""
      keyCd = 0.25
    end
    if drawTermBtn(vec2(bx + 86 + inpW, cliY), vec2(58, 22), "EXEC", "active") and cliInput ~= "" then
      execChatCmd(cliInput)
      cliInput = ""
    end
    if drawTermBtn(vec2(bx + 148 + inpW, cliY), vec2(54, 22), "PASTE", nil) then
      pcall(function()
        if ac.getClipboardText then cliInput = ac.getClipboardText() or "" end
      end)
    end
    ui.popFont()

  -- ==========================================================================
  -- TAB 03: DB_PURGE (Steward Stage Run Audit & Deletion — LapData/.json)
  -- ==========================================================================
  elseif dbgTab == "runs" then
    drawSubBox(bx, by, bw, bh, "STEWARD DATABASE AUDIT // LapData/" .. getTrackKeySafe() .. ".json", C.red)
    if drawTermBtn(vec2(bx + 8, by + 20), vec2(118, 21), "[QUERY_DB (!adm_runs)]", "active") then
      execChatCmd("!adm_runs")
    end
    ui.pushFont(ui.Font.Small)
    ui.setCursor(vec2(bx + 134, by + 23))
    ui.textColored(admRunsStatus, C.amber)
    ui.popFont()

    local listTop = by + 46
    local listH = bh - 52
    local rowH = 22
    local visRows = math.max(1, math.floor(listH / rowH))
    local maxRunScr = math.max(0, #admRunsList - visRows)
    if isHov(bx, listTop, bw, listH) and maxRunScr > 0 and ui.mouseWheel then
      local mw = ui.mouseWheel()
      local wy = (type(mw) == "number") and mw or (mw and mw.y or 0)
      if wy ~= 0 then runsScroll = math.max(0, math.min(maxRunScr, runsScroll - (wy > 0 and 1 or -1))) end
    end
    runsScroll = math.max(0, math.min(maxRunScr, runsScroll))

    ui.pushFont(ui.Font.Small)
    if #admRunsList == 0 then
      ui.setCursor(vec2(bx + 10, listTop + 8))
      ui.textColored(fitText("No runs loaded. Click [QUERY_DB (!adm_runs)] to fetch stage records.", bw - 20), C.muted)
    else
      local rowMaxW = bw - 168
      for r = 1, visRows do
        local idx = runsScroll + r
        local item = admRunsList[idx]
        if not item then break end
        local ry = listTop + (r - 1) * rowH
        local rKey = item.guid .. "|" .. tostring(item.lapMs) .. "|" .. item.carId
        local isArmed = (armedWipeKey == rKey)
        ui.drawRectFilled(vec2(bx + 6, ry), vec2(bx + bw - 6, ry + rowH - 2), isArmed and C.redSoft or ((r % 2 == 0) and C.panelAlt or C.bg), 2)
        local penStr = (item.penMs > 0) and string.format(" [+%0.2fs/%dc]", item.penMs / 1000.0, item.cuts) or ""
        local ssStr = item.ss and " [SS]" or ""
        local rowTxt = string.format("#%02d | %s | %s | %s%s%s",
          item.idx, item.driver, item.carId, item.timeStr, penStr, ssStr)
        ui.setCursor(vec2(bx + 10, ry + 3))
        ui.textColored(fitText(rowTxt, rowMaxW), isArmed and C.red or C.text)

        if isArmed then
          if drawTermBtn(vec2(bx + bw - 148, ry + 1), vec2(84, rowH - 4), "[EXEC_RM -RF]", "danger") then
            execChatCmd("!adm_del|" .. rKey)
          end
          if drawTermBtn(vec2(bx + bw - 60, ry + 1), vec2(50, rowH - 4), "ABORT", nil) then
            armedWipeKey = nil
          end
        else
          if drawTermBtn(vec2(bx + bw - 92, ry + 1), vec2(82, rowH - 4), "[ARM_WIPE]", "amber") then
            armedWipeKey = rKey
          end
        end
      end
    end
    ui.popFont()

  -- ==========================================================================
  -- TAB 04: FFI_PROBE (Hardened Physics & Dynamic 9-Sector Array Dump)
  -- ==========================================================================
  elseif dbgTab == "ffi" then
    local secBoxH = math.max(68, math.floor(bh * 0.28))
    local topH = bh - secBoxH - 6
    local stepF = math.max(15, math.floor((topH - 24) / 7))
    local fMaxX = bx + bw
    drawSubBox(bx, by, bw, topH, "LUAJIT FFI VEHICLE MEMORY & SENSOR PROBE", C.cyan)
    local tot = math.max(0.1, rec.runElapsed or 0)
    local z100Val = rec.zeroTo100 or rec.savedZeroTo100 or st.armedZeroTo100
    local z100Str = z100Val and string.format("%.2fs", z100Val)
      or ((st.armed and (st.armedLaunchTimer or 0) > 0) and string.format("%.1fs...", st.armedLaunchTimer) or "N/A")

    local dF, dR, dL, dRi = 0, 0, 0, 0
    pcall(function()
      if car and car.damage ~= nil then
        dF = math.floor((car.damage[0] + 0) + 0.5)
        dR = math.floor((car.damage[1] + 0) + 0.5)
        dL = math.floor((car.damage[2] + 0) + 0.5)
        dRi = math.floor((car.damage[3] + 0) + 0.5)
      end
    end)

    local yF = by + 21
    drawKV(bx + 10, yF, bx + 162, "Elapsed / Dist:", string.format("%.2fs  |  %.1fm  |  Input: %s", rec.runElapsed or 0, rec.distMeters or 0, tostring(rec.inputMode or "?")), C.text, fMaxX)
    yF = yF + stepF
    drawKV(bx + 10, yF, bx + 162, "Speed / Peak / 0-100:", car and string.format("%.1f km/h  |  Peak: %.1f km/h  |  0-100: %s", car.speedKmh or 0, rec.topSpeed or 0, z100Str) or "N/A", C.green, fMaxX)
    yF = yF + stepF
    drawKV(bx + 10, yF, bx + 162, "Pedals (WOT/Brk/Cst):", string.format("%d%% / %d%% / %d%%  |  Handbrake: %.1fs",
      math.floor(((rec.wotTime or 0) / tot) * 100), math.floor(((rec.brakeTime or 0) / tot) * 100), math.floor(((rec.coastTime or 0) / tot) * 100), rec.hbTime or 0), C.text, fMaxX)
    yF = yF + stepF
    drawKV(bx + 10, yF, bx + 162, "Surface / Air / Slide:", string.format("WheelsOut=%d  |  Dirt=%.1fs  |  Air=%.1fs  |  Slide=%.1fs",
      car and (car.wheelsOutside or 0) or 0, rec.dirtTime or 0, rec.airTime or 0, rec.slideTime or 0), C.text, fMaxX)
    yF = yF + stepF
    drawKV(bx + 10, yF, bx + 162, "Peak G & Spins:", string.format("Lat: %.2fG  |  Brake: %.2fG  |  Spins: %d", rec.maxLatG or 0, rec.maxBrakeG or 0, rec.spins or 0), C.amber, fMaxX)
    yF = yF + stepF
    drawKV(bx + 10, yF, bx + 162, "Drivetrain & Damage:", string.format("Shifts=%d | MaxRPM=%d | Lim=%.1fs | Dmg[F:%d R:%d L:%d R:%d]",
      rec.gearShifts or 0, math.floor(rec.maxRpm or 0), rec.limiterTime or 0, dF, dR, dL, dRi), C.text, fMaxX)
    yF = yF + stepF
    drawKV(bx + 10, yF, bx + 162, "Environment / Grip:", sim and string.format("W=%d | Amb:%dC Road:%dC | Grip:%d%%",
      sim.weatherType or 0, math.floor(sim.ambientTemperature or 0), math.floor(sim.roadTemperature or 0), math.floor((sim.roadGrip or 1) * 100)) or "N/A", C.text, fMaxX)

    local secBoxY = by + topH + 6
    drawSubBox(bx, secBoxY, bw, secBoxH, string.format("DYNAMIC 9-SECTOR SPLINE ARRAY (%.4f -> %.4f)", st.startSp or 0, finSp or 1.0), C.green)
    local secs = rec.sectors or {}
    local s0, s1 = st.startSp or 0, finSp or 1.0
    local span = (s1 > s0) and (s1 - s0) or ((1.0 - s0) + s1)
    if span < 0.05 then span = 1.0 end
    local cellW = math.floor((bw - 16 - 32) / 9)
    local cellH = secBoxH - 27
    ui.pushFont(ui.Font.Small)
    for s = 1, 9 do
      local sx = bx + 8 + (s - 1) * (cellW + 4)
      local sy = secBoxY + 21
      local hit = (secs[s] or 0) > 0
      local tgtSp = (s0 + span * (s / 10.0)) % 1.0
      ui.drawRectFilled(vec2(sx, sy), vec2(sx + cellW, sy + cellH), hit and C.greenSoft or C.bg, 2)
      ui.drawRect(vec2(sx, sy), vec2(sx + cellW, sy + cellH), hit and C.green or C.borderDim, 2, 1.0)
      ui.setCursor(vec2(sx + 4, sy + 3))
      ui.textColored(fitText(string.format("S%d .%02d", s, math.floor(tgtSp * 100)), cellW - 6), C.muted)
      ui.setCursor(vec2(sx + 4, sy + math.max(18, math.floor(cellH * 0.52))))
      ui.textColored(fitText(hit and string.format("%.2fs", secs[s]) or "--", cellW - 6), hit and C.green or C.muted)
    end
    ui.popFont()

  -- ==========================================================================
  -- TAB 05: WIRE_SNIFF (150-Packet Full-Text Scrollable Sniffer + Copy/Dump)
  -- ==========================================================================
  elseif dbgTab == "wire" then
    drawSubBox(bx, by, bw, bh, "WIRE_SNIFF // 150-PACKET FULL-TEXT BUFFER (190B TCP CEILING)", C.green)

    local tbY = by + 20
    local fx = bx + 8
    for _, flt in ipairs({ "ALL", "TX", "RX", "WARN" }) do
      local fw = 48
      if drawTermBtn(vec2(fx, tbY), vec2(fw, 20), flt, (pktFilter == flt) and "active" or nil) then
        pktFilter = flt
        pktScroll = 0
      end
      fx = fx + fw + 4
    end

    if drawTermBtn(vec2(fx + 6, tbY), vec2(84, 20), pktFrozen and "[UNFREEZE]" or "[FREEZE_TTY]", pktFrozen and "amber" or nil) then
      pktFrozen = not pktFrozen
    end

    local filtered = {}
    for _, entry in ipairs(pktLog) do
      local keep = (pktFilter == "ALL")
        or (pktFilter == "TX" and entry.dir == "TX")
        or (pktFilter == "RX" and entry.dir == "RX")
        or (pktFilter == "WARN" and entry.warn)
      if keep then table.insert(filtered, entry) end
    end

    if drawTermBtn(vec2(bx + bw - 216, tbY), vec2(138, 20), "[PRINT_LOG (" .. #filtered .. ")]", "amber") then
      local dump = {
        string.format("=== [RACE] WIRE_SNIFF DUMP (%s | FILTER=%s | COUNT=%d) ===", ADM_VER, pktFilter, #filtered)
      }
      for i, e in ipairs(filtered) do
        table.insert(dump, string.format("#%03d [%s] [%s] (%dB) %s", i, e.ts, e.dir, e.bytes, e.raw))
      end
      local fullDump = table.concat(dump, string.char(10))
      copyToClipboard(fullDump, string.format("%d PACKETS (%d CHARS)", #filtered, #fullDump))
    end

    if drawTermBtn(vec2(bx + bw - 74, tbY), vec2(66, 20), "[FLUSH]", "danger") then
      pktLog = {}
      pktScroll = 0
      pktSelectedIdx = 0
    end

    local selTop = tbY + 24
    local selEntry = filtered[pktSelectedIdx] or filtered[1]
    local selText = selEntry and string.format("[%s] (%dB) %s", selEntry.dir, selEntry.bytes, selEntry.raw) or "Click any packet below to load into selectable buffer..."
    ui.pushFont(ui.Font.Small)
    ui.setCursor(vec2(bx + 8, selTop))
    local selBoxW = bw - 74
    ui.inputText("##pktSelBox", selText, ui.InputTextFlags.ReadOnly, vec2(selBoxW, 21))
    if drawTermBtn(vec2(bx + 12 + selBoxW, selTop), vec2(54, 21), "[COPY]", "active") and selEntry then
      copyToClipboard(selEntry.raw, selEntry.dir .. " " .. selEntry.bytes .. "B")
    end

    local streamTop = selTop + 26
    local streamBot = by + bh - 6
    local streamH = math.max(40, streamBot - streamTop)
    local charW = math.max(5.5, ui.measureText("M").x)
    local maxCols = math.max(42, math.floor((bw - 88) / charW))

    local visualLines = {}
    for idx, entry in ipairs(filtered) do
      local header = string.format("#%03d [%s] [%s %dB] ", idx, entry.ts, entry.dir, entry.bytes)
      local chunks = wrapLines(header .. entry.raw, maxCols)
      for cIdx, lineStr in ipairs(chunks) do
        table.insert(visualLines, {
          pktIdx = idx,
          isFirst = (cIdx == 1),
          txt = (cIdx == 1) and lineStr or ("      " .. lineStr),
          entry = entry
        })
      end
    end

    local lineH = 15
    local maxVisLines = math.max(1, math.floor(streamH / lineH))
    local maxScr = math.max(0, #visualLines - maxVisLines)

    if isHov(bx, streamTop, bw, streamH) and maxScr > 0 and ui.mouseWheel then
      local mw = ui.mouseWheel()
      local wy = (type(mw) == "number") and mw or (mw and mw.y or 0)
      if wy ~= 0 then
        pktScroll = math.max(0, math.min(maxScr, pktScroll - (wy > 0 and 3 or -3)))
      end
    end
    pktScroll = math.max(0, math.min(maxScr, pktScroll))

    ui.drawRectFilled(vec2(bx + 6, streamTop - 2), vec2(bx + bw - 6, streamBot + 2), rgbm(0.01, 0.018, 0.012, 0.96), 2)
    ui.drawRect(vec2(bx + 6, streamTop - 2), vec2(bx + bw - 6, streamBot + 2), C.borderDim, 2, 1.0)

    if #visualLines == 0 then
      ui.setCursor(vec2(bx + 12, streamTop + 6))
      ui.textColored("Buffer empty for filter [" .. pktFilter .. "].", C.muted)
    else
      for row = 1, maxVisLines do
        local vIdx = pktScroll + row
        local vLine = visualLines[vIdx]
        if not vLine then break end
        local ly = streamTop + (row - 1) * lineH
        local isSel = (vLine.pktIdx == pktSelectedIdx)
        local rowHov = isHov(bx + 8, ly, bw - 68, lineH)

        if isSel or rowHov then
          ui.drawRectFilled(vec2(bx + 8, ly), vec2(bx + bw - 62, ly + lineH), isSel and C.greenSoft or C.panelAlt, 1)
        end
        if rowHov and ui.mouseClicked(ui.MouseButton.Left) then
          pktSelectedIdx = vLine.pktIdx
        end

        local col = vLine.entry.warn and C.red
          or (vLine.entry.dir == "TX" and C.amber
          or (vLine.entry.dir == "RX" and C.green or C.cyan))
        ui.setCursor(vec2(bx + 12, ly + 1))
        ui.textColored(vLine.txt, col)

        if vLine.isFirst then
          if drawTermBtn(vec2(bx + bw - 58, ly), vec2(42, lineH - 1), "CPY", isSel and "active" or nil) then
            pktSelectedIdx = vLine.pktIdx
            copyToClipboard(vLine.entry.raw, vLine.entry.dir .. " " .. vLine.entry.bytes .. "B")
          end
        end
      end

      if maxScr > 0 then
        local sbX = bx + bw - 12
        local thumbH = math.max(18, math.floor(streamH * (maxVisLines / #visualLines)))
        local travel = math.max(1, streamH - thumbH)
        local thumbY = streamTop + math.floor((pktScroll / maxScr) * travel)
        ui.drawRectFilled(vec2(sbX, streamTop), vec2(sbX + 4, streamBot), C.panel, 2)
        ui.drawRectFilled(vec2(sbX, thumbY), vec2(sbX + 4, thumbY + thumbH), C.green, 2)
        if isHov(sbX - 4, streamTop, 12, streamH) and ui.mouseDown(ui.MouseButton.Left) then
          local rel = math.max(0, math.min(1, (mp.y - streamTop - thumbH * 0.5) / travel))
          pktScroll = math.floor(rel * maxScr + 0.5)
        end
      end
    end
    ui.popFont()
  end

  ui.drawLine(vec2(x0 + w - 12, y0 + h - 3), vec2(x0 + w - 3, y0 + h - 12), C.green, 1.5)
  ui.drawLine(vec2(x0 + w - 7, y0 + h - 3), vec2(x0 + w - 3, y0 + h - 7), C.green, 1.5)
end

return {
  update = updateDbg,
  drawUI = drawDbg,
  onChat = onChatDbg,
  setReloadStatus = setReloadStatus,
  setEditorToggle = function(fn) toggleEditorFn = fn end,
  toggleDbg = function() dbgVisible = not dbgVisible end
}

  
