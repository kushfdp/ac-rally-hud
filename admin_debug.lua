-- ============================================================================
-- [ADMIN] LIVE SYSTEM MONITOR — 3-TAB DASHBOARD (admin_debug.lua)
-- ============================================================================
local admStore = ac.storage({ dbgX = 30, dbgY = 500, tab = "overview" })
local dbgVisible, dbgTab = false, admStore.tab
local dbgPos, dbgDragging, dbgOffset = vec2(admStore.dbgX, admStore.dbgY), false, vec2(0, 0)
local keyCd = 0
local lastTelSent, lastHudPkt, lastReloadStatus = "None yet", "Waiting...", "Synced"
local lastUpdateClock = os.clock()
local pktLog = {}

local function pushLog(line, warn)
  table.insert(pktLog, 1, { txt = string.format("[%.0fs] %s", os.clock(), line), warn = warn or false })
  if #pktLog > 11 then table.remove(pktLog) end
end

local function setReloadStatus(st)
  lastReloadStatus = st
  if string.sub(st, 1, 3) ~= "ERR" then
    lastUpdateClock = os.clock()
  end
  pushLog("Change detected -> " .. st, string.sub(st, 1, 3) == "ERR")
end

local function isDbgHov(x, y, w, h)
  local mp = ui.mousePos()
  return mp.x >= x and mp.x <= (x + w) and mp.y >= y and mp.y <= (y + h)
end

local function drawDbgBtn(pos, sz, lbl, act)
  local bg = act and rgbm(0.36, 0.22, 0.48, 0.95) or rgbm(0.14, 0.12, 0.18, 0.90)
  local bd = act and rgbm(0.85, 0.55, 1.00, 0.95) or rgbm(0.38, 0.32, 0.46, 0.75)
  ui.drawRectFilled(pos, pos + sz, bg, 4)
  ui.drawRect(pos, pos + sz, bd, 4, 1)
  ui.setCursor(pos + vec2(8, 3))
  ui.pushFont(ui.Font.Small)
  ui.textColored(lbl, act and rgbm(1, 1, 1, 1) or rgbm(0.82, 0.80, 0.88, 0.95))
  ui.popFont()
  return ui.mouseClicked(ui.MouseButton.Left) and isDbgHov(pos.x, pos.y, sz.x, sz.y)
end

local function onChatDbg(msg, sender)
  local low = string.lower(msg)
  if low == "!debug" then
    dbgVisible = not dbgVisible
    return true
  end
  if string.sub(low, 1, 5) == "!tel|" then
    lastTelSent = string.format("%dB (%s...)", #msg, string.sub(msg, 1, 22))
    pushLog("OUT !tel (" .. #msg .. "B)", #msg > 185)
  elseif string.sub(low, 1, 6) == "!stat|" or low == "!arm" or low == "!disarm" or low == "!lb" then
    pushLog("OUT " .. msg, false)
  elseif string.sub(msg, 1, 5) == "[HUD]" then
    lastHudPkt = string.sub(msg, 1, 36)
    if string.sub(msg, 1, 9) ~= "[HUD]ROW|" then
      pushLog("IN " .. string.sub(msg, 1, 36), false)
    end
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
local function drawDbg(hudMod, meta)
  if not dbgVisible then return end
  local sz, mp = vec2(455, 292), ui.mousePos()
  local inH = mp.x >= dbgPos.x and mp.x <= (dbgPos.x + sz.x - 28) and mp.y >= dbgPos.y and mp.y <= (dbgPos.y + 26)
  if inH and ui.mouseClicked(ui.MouseButton.Left) then
    dbgDragging = true
    dbgOffset = mp - dbgPos
  end
  if dbgDragging then
    if ui.mouseDown(ui.MouseButton.Left) then
      dbgPos = mp - dbgOffset
      admStore.dbgX, admStore.dbgY = dbgPos.x, dbgPos.y
    else
      dbgDragging = false
    end
  end

  ui.drawRectFilled(dbgPos, dbgPos + sz, rgbm(0.08, 0.06, 0.10, 0.92), 6)
  ui.drawRect(dbgPos, dbgPos + sz, rgbm(0.85, 0.45, 0.95, 0.88), 6, 1.2)
  ui.setCursor(dbgPos + vec2(10, 5))
  ui.pushFont(ui.Font.Title)
  ui.textColored("[ADMIN] LIVE SYSTEM MONITOR", rgbm(0.95, 0.65, 1, 1))
  ui.popFont()

  if drawDbgBtn(dbgPos + vec2(sz.x - 28, 4), vec2(22, 18), "X", false) then
    dbgVisible = false
    return
  end

  -- Navigation tabs + action buttons
  if drawDbgBtn(dbgPos + vec2(10, 28), vec2(74, 20), "Overview", dbgTab == "overview") then dbgTab = "overview"; admStore.tab = dbgTab end
  if drawDbgBtn(dbgPos + vec2(88, 28), vec2(68, 20), "Sensors", dbgTab == "sensors") then dbgTab = "sensors"; admStore.tab = dbgTab end
  if drawDbgBtn(dbgPos + vec2(160, 28), vec2(68, 20), "Packets", dbgTab == "packets") then dbgTab = "packets"; admStore.tab = dbgTab end
  if drawDbgBtn(dbgPos + vec2(sz.x - 156, 28), vec2(72, 20), "Sync LB", false) then ac.sendChatMessage("!lb") end
  if drawDbgBtn(dbgPos + vec2(sz.x - 80, 28), vec2(70, 20), "Reload", false) then ac.sendChatMessage("!reload") end

  local car, sim = ac.getCar(0), ac.getSim()
  local st = (hudMod and hudMod.getDebug) and hudMod.getDebug() or {}
  local rec = st.rec or {}
  local y = dbgPos.y + 56

  local function line(k, v, col)
    ui.setCursor(vec2(dbgPos.x + 12, y))
    ui.pushFont(ui.Font.Small)
    ui.textColored(k, rgbm(0.70, 0.72, 0.80, 0.95))
    ui.setCursor(vec2(dbgPos.x + 150, y))
    ui.textColored(tostring(v), col or rgbm(0.95, 0.96, 0.98, 1))
    ui.popFont()
    y = y + 16
  end

  if dbgTab == "overview" then
    local ago = math.max(0, math.floor(os.clock() - lastUpdateClock))
    local nextStr = meta.nextPoll and (" | next: " .. tostring(meta.nextPoll) .. "s") or ""
    line("GitHub Sync:", string.format("%s (%ds ago%s)", lastReloadStatus, ago, nextStr), rgbm(0.55, 1, 0.70, 1))
    line("HUD Module:", hudMod and ("Loaded (" .. tostring(meta.hudBytes or 0) .. " B)") or "NOT LOADED", hudMod and rgbm(0.55, 1, 0.70, 1) or rgbm(1, 0.45, 0.45, 1))
    line("Leaderboard Cache:", string.format("Overall: %d | Launch: %d | Cars: %d", st.rows or 0, st.rowsSs or 0, st.cars or 0))
    line("Telemetry State:", rec.active and string.format("RECORDING (%.1fs | %.0fm)", rec.runElapsed or 0, rec.distMeters or 0) or "IDLE (in pits)", rec.active and rgbm(0.55, 1, 0.70, 1) or rgbm(0.85, 0.85, 0.65, 1))
    line("Last !tel Sent:", rec.lastTelStatus or lastTelSent, rgbm(1, 0.90, 0.55, 1))
    line("Launch Start:", string.format("armed=%s | srvOK=%s | desync=%s | hold=%.1fs", tostring(st.armed), tostring(st.confirmed), tostring(st.desync), st.hold or 0))
    line("Spline / Start:", car and string.format("sp=%.4f / start=%.4f | inPit=%s", car.splinePosition or 0, st.startSp or 0, tostring(car.isInPit or car.isInPitlane)) or "N/A")
    line("Last [HUD] Pkt:", lastHudPkt)
    y = y + 4
    ui.setCursor(vec2(dbgPos.x + 12, y))
    ui.pushFont(ui.Font.Small)
    ui.textColored("LATEST TRACE:", rgbm(0.85, 0.60, 1, 1))
    for i = 1, math.min(4, #pktLog) do
      y = y + 14
      ui.setCursor(vec2(dbgPos.x + 12, y))
      ui.textColored(pktLog[i].txt, pktLog[i].warn and rgbm(1, 0.65, 0.35, 1) or rgbm(0.80, 0.82, 0.88, 0.90))
    end
    ui.popFont()

  elseif dbgTab == "sensors" then
    local tot = math.max(0.1, rec.runElapsed or 0)
    line("Run / Distance:", string.format("%.1fs | %.0fm | Input: %s", rec.runElapsed or 0, rec.distMeters or 0, tostring(rec.inputMode or "?")))
    local z100Val = rec.zeroTo100 or st.armedZeroTo100
    local z100Str = z100Val and string.format("%.2fs", z100Val) or ((st.armed and (st.armedLaunchTimer or 0) > 0) and string.format("%.1fs...", st.armedLaunchTimer) or "N/A")
    line("Speed / Peak:", car and string.format("%.1f km/h | Peak: %.1f km/h | 0-100: %s", car.speedKmh or 0, rec.topSpeed or 0, z100Str) or "N/A")
    line("Pedals (WOT/Brk/Cst):", string.format("%d%% / %d%% / %d%% | HB: %.1fs", math.floor(((rec.wotTime or 0) / tot) * 100), math.floor(((rec.brakeTime or 0) / tot) * 100), math.floor(((rec.coastTime or 0) / tot) * 100), rec.hbTime or 0))
    line("Surface & Drift:", string.format("WheelsOut=%d | Dirt=%.1fs | Air=%.1fs | Slide=%.1fs", car and (car.wheelsOutside or 0) or 0, rec.dirtTime or 0, rec.airTime or 0, rec.slideTime or 0))
    line("Peak G & Spins:", string.format("Lat: %.2fG | Brake: %.2fG | Spins: %d", rec.maxLatG or 0, rec.maxBrakeG or 0, rec.spins or 0))
    line("Drivetrain:", string.format("Shifts: %d | MaxRPM: %d | Limiter: %.1fs", rec.gearShifts or 0, math.floor(rec.maxRpm or 0), rec.limiterTime or 0))
    line("Env / Grip:", sim and string.format("W=%d | Amb:%dC Road:%dC | Grip:%d%%", sim.weatherType or 0, math.floor(sim.ambientTemperature or 0), math.floor(sim.roadTemperature or 0), math.floor((sim.roadGrip or 1) * 100)) or "N/A")
    y = y + 4
    ui.setCursor(vec2(dbgPos.x + 12, y))
    ui.pushFont(ui.Font.Small)
    ui.textColored("9-SECTOR SPLIT CHECKPOINTS (0.10 - 0.90 SPLINE):", rgbm(0.85, 0.60, 1, 1))
    y = y + 16
    local secs = rec.sectors or {}
    for s = 1, 9 do
      local bx = dbgPos.x + 12 + (s - 1) * 48
      local hit = (secs[s] or 0) > 0
      ui.drawRectFilled(vec2(bx, y), vec2(bx + 44, y + 32), hit and rgbm(0.16, 0.45, 0.26, 0.90) or rgbm(0.16, 0.14, 0.22, 0.90), 3)
      ui.setCursor(vec2(bx + 14, y + 2))
      ui.textColored("S" .. s, rgbm(0.92, 0.94, 0.98, 1))
      ui.setCursor(vec2(bx + 6, y + 16))
      ui.textColored(hit and string.format("%.0fs", secs[s]) or "--", hit and rgbm(0.65, 1, 0.75, 1) or rgbm(0.55, 0.58, 0.65, 1))
    end
    ui.popFont()

  elseif dbgTab == "packets" then
    if drawDbgBtn(dbgPos + vec2(sz.x - 86, y - 2), vec2(74, 18), "Clear Log", false) then pktLog = {} end
    ui.setCursor(vec2(dbgPos.x + 12, y))
    ui.pushFont(ui.Font.Small)
    ui.textColored("LIVE SILENT PACKET STREAM (MAX 200B TCP):", rgbm(0.85, 0.60, 1, 1))
    for _, entry in ipairs(pktLog) do
      y = y + 16
      ui.setCursor(vec2(dbgPos.x + 12, y))
      ui.textColored(entry.txt, entry.warn and rgbm(1, 0.65, 0.35, 1) or rgbm(0.82, 0.85, 0.92, 0.95))
    end
    ui.popFont()
  end
end

return {
  update = updateDbg,
  drawUI = drawDbg,
  onChat = onChatDbg,
  setReloadStatus = setReloadStatus,
  toggleDbg = function() dbgVisible = not dbgVisible end
}
