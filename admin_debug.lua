-- ============================================================================
-- [ADMIN] LIVE TELEMETRY & HOT-RELOAD DEBUG DASHBOARD (admin_debug.lua)
-- ============================================================================
local dbgVisible = true
local dbgPos, dbgDragging, dbgOffset = vec2(30, 520), false, vec2(0, 0)
local keyCd = 0
local lastTelSent, lastHudPkt, lastReloadStatus = "None yet", "Waiting...", "Synced"
local pktLog = {}

local function pushLog(line)
  table.insert(pktLog, 1, string.format("[%.0fs] %s", os.clock(), line))
  if #pktLog > 6 then table.remove(pktLog) end
end

local function setReloadStatus(st)
  lastReloadStatus = st
  pushLog("Reload: " .. st)
end

local function onChatDbg(msg, sender)
  local low = string.lower(msg)
  if low == "!debug" then
    dbgVisible = not dbgVisible
    return true
  end
  if string.sub(low, 1, 5) == "!tel|" then
    lastTelSent = string.format("%d bytes (%s)", #msg, string.sub(msg, 1, 28) .. "...")
    pushLog("OUT !tel (" .. #msg .. "B)")
  elseif string.sub(low, 1, 6) == "!stat|" or low == "!arm" or low == "!disarm" or low == "!lb" then
    pushLog("OUT " .. msg)
  elseif string.sub(msg, 1, 5) == "[HUD]" then
    lastHudPkt = string.sub(msg, 1, 34)
    if string.sub(msg, 1, 9) ~= "[HUD]ROW|" then
      pushLog("IN " .. string.sub(msg, 1, 34))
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
  local sz, mp = vec2(430, 275), ui.mousePos()
  local inH = mp.x >= dbgPos.x and mp.x <= (dbgPos.x + sz.x) and mp.y >= dbgPos.y and mp.y <= (dbgPos.y + 26)
  if inH and ui.mouseClicked(ui.MouseButton.Left) then
    dbgDragging = true
    dbgOffset = mp - dbgPos
  end
  if dbgDragging then
    if ui.mouseDown(ui.MouseButton.Left) then dbgPos = mp - dbgOffset else dbgDragging = false end
  end

  ui.drawRectFilled(dbgPos, dbgPos + sz, rgbm(0.08, 0.06, 0.10, 0.90), 6)
  ui.drawRect(dbgPos, dbgPos + sz, rgbm(0.85, 0.45, 0.95, 0.85), 6, 1.2)
  ui.setCursor(dbgPos + vec2(10, 5))
  ui.pushFont(ui.Font.Title)
  ui.textColored("[ADMIN] LIVE SYSTEM MONITOR (Alt+D | !reload)", rgbm(0.95, 0.65, 1, 1))
  ui.popFont()

  local car = ac.getCar(0)
  local st = (hudMod and hudMod.getDebug) and hudMod.getDebug() or {}
  local y = dbgPos.y + 30
  local function line(k, v, col)
    ui.setCursor(vec2(dbgPos.x + 10, y))
    ui.pushFont(ui.Font.Small)
    ui.textColored(k, rgbm(0.70, 0.72, 0.80, 0.95))
    ui.setCursor(vec2(dbgPos.x + 155, y))
    ui.textColored(tostring(v), col or rgbm(0.95, 0.96, 0.98, 1))
    ui.popFont()
    y = y + 16
  end

  line("GitHub Live Sync:", lastReloadStatus .. " (polls: " .. tostring(meta.polls or 0) .. ")", rgbm(0.55, 1, 0.70, 1))
  line("HUD Module:", hudMod and ("Loaded (" .. tostring(meta.hudBytes or 0) .. " B)") or "NOT LOADED", hudMod and rgbm(0.55, 1, 0.70, 1) or rgbm(1, 0.45, 0.45, 1))
  line("Telemetry Recorder:", st.telActive and string.format("RECORDING (%.1fs)", st.telSec or 0) or "IDLE (waiting for start)", st.telActive and rgbm(0.55, 1, 0.70, 1) or rgbm(0.85, 0.85, 0.65, 1))
  line("Last !tel Sent:", lastTelSent, rgbm(1, 0.90, 0.55, 1))
  line("Launch State:", string.format("armed=%s | srvOK=%s | desync=%s", tostring(st.armed), tostring(st.confirmed), tostring(st.desync)))
  line("Spline / Start:", car and string.format("sp=%.4f / start=%.4f | inPit=%s", car.splinePosition or 0, st.startSp or 0, tostring(car.isInPit or car.isInPitlane)) or "N/A")
  line("Last [HUD] Pkt:", lastHudPkt)

  y = y + 4
  ui.setCursor(vec2(dbgPos.x + 10, y))
  ui.pushFont(ui.Font.Small)
  ui.textColored("RECENT SILENT PACKET TRACE:", rgbm(0.85, 0.60, 1, 1))
  for _, entry in ipairs(pktLog) do
    y = y + 14
    ui.setCursor(vec2(dbgPos.x + 10, y))
    ui.textColored(entry, rgbm(0.80, 0.82, 0.88, 0.90))
  end
  ui.popFont()
end

return {
  update = updateDbg,
  drawUI = drawDbg,
  onChat = onChatDbg,
  setReloadStatus = setReloadStatus
}
