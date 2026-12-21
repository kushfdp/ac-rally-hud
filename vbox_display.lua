-- ============================================================================
-- [RACE] SPECTATOR BROADCAST & RACELOGIC VBOX MODULE (vbox_display.lua)
-- Version: v1.9.0-spec (Standalone Zero-Dependency Module)
-- ============================================================================
local VBOX = {
  version = "v1.9.0-spec",
  forcePreview = false,
  lastFocusIdx = -1,
  active = false,
  midRun = false,
  runElapsed = 0,
  lastRunMs = 0,
  prevPos = nil,
  prevVel = nil,
  prevLapMs = 0,
  latG = 0,
  longG = 0,
  peakG = 0,
  illumAlpha = 0,
  dragging = false,
  resizing = false,
  dragOffset = vec2(0, 0),
  resizeStartMouse = vec2(0, 0),
  resizeStartSize = vec2(840, 126),
  mapTrackKey = "",
  mapPts = {},
  mapBounds = { minX = -100, maxX = 100, minZ = -100, maxZ = 100 },
  keyCd = 0
}

local vboxStore = ac.storage({
  vboxVisible = true,
  vboxMph = false,
  vboxX = -1,
  vboxY = -1,
  vboxW = 840,
  vboxH = 126
})

local function isHov(x, y, w, h)
  local mp = ui.mousePos()
  return mp.x >= x and mp.x <= (x + w) and mp.y >= y and mp.y <= (y + h)
end

local function formatTimer(ms)
  local total = math.max(0, math.floor(ms or 0))
  local m = math.floor(total / 60000)
  local s = math.floor((total % 60000) / 1000)
  local t = math.floor((total % 1000) / 100)
  return string.format("%02d:%02d.%d", m, s, t)
end

function VBOX.getFocusedIdx()
  local sim = ac.getSim()
  local fIdx = (sim and sim.focusedCar) or 0
  if fIdx < 0 or (sim and sim.carsCount and fIdx >= sim.carsCount) then fIdx = 0 end
  return fIdx
end

function VBOX.isSpectating()
  return VBOX.getFocusedIdx() ~= 0
end

function VBOX.resetTracker(midRun)
  VBOX.active = false
  VBOX.midRun = midRun and true or false
  VBOX.runElapsed = 0
  VBOX.prevPos = nil
  VBOX.prevVel = nil
  VBOX.prevLapMs = 0
  VBOX.latG = 0
  VBOX.longG = 0
  VBOX.peakG = 0
end

function VBOX.buildTrackMap()
  local tk = "default"
  pcall(function() if ac.getTrackID then tk = ac.getTrackID() or "default" end end)
  if VBOX.mapTrackKey == tk and #VBOX.mapPts >= 16 then return end
  VBOX.mapTrackKey = tk
  VBOX.mapPts = {}
  if not ac.trackProgressToWorldCoordinate then return end
  local minX, maxX, minZ, maxZ = 1e9, -1e9, 1e9, -1e9
  local samples = 140
  for i = 0, samples - 1 do
    local w = ac.trackProgressToWorldCoordinate(i / samples)
    if w and w.x == w.x and w.z == w.z and (math.abs(w.x) + math.abs(w.z)) > 0.1 then
      table.insert(VBOX.mapPts, { x = w.x, z = w.z })
      if w.x < minX then minX = w.x end
      if w.x > maxX then maxX = w.x end
      if w.z < minZ then minZ = w.z end
      if w.z > maxZ then maxZ = w.z end
    end
  end
  if #VBOX.mapPts >= 8 then
    VBOX.mapBounds = { minX = minX, maxX = maxX, minZ = minZ, maxZ = maxZ }
  end
end

function VBOX.cycleCameraTarget(dir)
  local sim = ac.getSim()
  local total = (sim and sim.carsCount) or 1
  if total <= 1 or not ac.focusCar then return end
  local cur = VBOX.getFocusedIdx()
  for step = 1, total do
    local cand = (cur + dir * step) % total
    if cand ~= 0 then
      local c = ac.getCar(cand)
      local dName = (ac.getDriverName and ac.getDriverName(cand)) or ""
      if c and (c.isConnected or c.isActive or dName ~= "") then
        ac.focusCar(cand)
        return
      end
    end
  end
end

function VBOX.update(dt)
  if VBOX.keyCd > 0 then VBOX.keyCd = VBOX.keyCd - dt end
  if ac.isKeyDown(ac.KeyIndex.Menu) and ac.isKeyDown(ac.KeyIndex.V) and VBOX.keyCd <= 0 then
    VBOX.forcePreview = not VBOX.forcePreview
    if VBOX.forcePreview then vboxStore.vboxVisible = true end
    VBOX.keyCd = 0.35
  end

  if not (VBOX.isSpectating() or VBOX.forcePreview) then return end
  local fIdx = VBOX.getFocusedIdx()
  local car = ac.getCar(fIdx)
  if not car then return end
  VBOX.buildTrackMap()

  if VBOX.lastFocusIdx ~= fIdx then
    VBOX.lastFocusIdx = fIdx
    local inPit = car.isInPit or car.isInPitlane
    VBOX.resetTracker((not inPit) and (car.speedKmh or 0) > 12.0)
  end

  local targetIllum = (car.headlightsActive and true or false) and 1.0 or 0.0
  VBOX.illumAlpha = VBOX.illumAlpha + (targetIllum - VBOX.illumAlpha) * math.min(1, dt * 6.0)

  local rawLat, rawLong = 0, 0
  if car.acceleration then
    rawLat = car.acceleration.x or 0
    rawLong = -(car.acceleration.z or 0)
  end
  if (math.abs(rawLat) + math.abs(rawLong)) < 0.01 and car.velocity and car.look and dt > 0.0005 then
    if VBOX.prevVel then
      local ax = (car.velocity.x - VBOX.prevVel.x) / (dt * 9.81)
      local az = (car.velocity.z - VBOX.prevVel.z) / (dt * 9.81)
      local lk = car.look
      local len = math.sqrt((lk.x or 0)^2 + (lk.z or 1)^2)
      local fx, fz = (len > 0.001) and (lk.x / len) or 0, (len > 0.001) and (lk.z / len) or 1
      rawLong = -(ax * fx + az * fz)
      rawLat = ax * (-fz) + az * fx
    end
    VBOX.prevVel = vec3(car.velocity.x, car.velocity.y, car.velocity.z)
  else
    VBOX.prevVel = car.velocity and vec3(car.velocity.x, car.velocity.y, car.velocity.z) or nil
  end
  VBOX.latG = VBOX.latG + (math.max(-2.5, math.min(2.5, rawLat)) - VBOX.latG) * math.min(1, dt * 14.0)
  VBOX.longG = VBOX.longG + (math.max(-2.5, math.min(2.5, rawLong)) - VBOX.longG) * math.min(1, dt * 14.0)
  local magG = math.sqrt(VBOX.latG * VBOX.latG + VBOX.longG * VBOX.longG)
  if magG > VBOX.peakG then VBOX.peakG = magG else VBOX.peakG = math.max(magG, VBOX.peakG - dt * 0.18) end

  local inPits = car.isInPit or car.isInPitlane
  if inPits then
    VBOX.resetTracker(false)
    return
  end

  local lapMs = car.lapTimeMs or 0
  local lapJustStarted = (lapMs > 0) and (VBOX.prevLapMs == 0 or lapMs < VBOX.prevLapMs)
  VBOX.prevLapMs = lapMs
  if lapJustStarted and not VBOX.active then
    VBOX.active = true
    VBOX.midRun = false
    VBOX.runElapsed = 0
  elseif VBOX.active then
    VBOX.runElapsed = VBOX.runElapsed + dt
  end
end
function VBOX.drawAnalogSpeedo(cx, cy, radius, speedVal, maxScale, unitLbl, illumAlpha)
  local ia = math.max(0, math.min(1, illumAlpha or 0))
  local mScale = math.max(100, maxScale or 220)
  local spd = math.max(0, math.min(mScale * 1.04, speedVal or 0))
  local a0, aSpan = math.rad(145), math.rad(250)
  local frac = spd / mScale
  local needleAng = a0 + aSpan * frac

  -- 1. Sub-surface radial OEM amber backlight diffusion (when headlights ON)
  if ia > 0.01 then
    ui.drawCircleFilled(vec2(cx, cy), radius * 1.02, rgbm(1.00, 0.44, 0.06, 0.08 * ia), 28)
    ui.drawCircleFilled(vec2(cx, cy), radius * 0.84, rgbm(1.00, 0.56, 0.12, 0.11 * ia), 24)
    ui.drawCircleFilled(vec2(cx, cy), radius * 0.42, rgbm(1.00, 0.48, 0.10, 0.14 * ia), 18)
    ui.drawCircle(vec2(cx, cy), radius, rgbm(1.00, 0.58, 0.16, 0.48 * ia), 28, 1.3)
  end

  -- 2. Graduated Major & Minor Radial Ticks + Numerals (White -> Warm OEM Amber)
  local tickR = rgbm(1.0, 1.0 - 0.34 * ia, 1.0 - 0.80 * ia, 0.94)
  local minorCol = rgbm(1.0, 1.0 - 0.38 * ia, 1.0 - 0.82 * ia, 0.55)
  local stepVal = (mScale <= 220) and 20 or 40
  local totalSteps = math.floor(mScale / stepVal)
  ui.pushFont(ui.Font.Small)
  for i = 0, totalSteps * 2 do
    local tFrac = i / (totalSteps * 2)
    local ang = a0 + aSpan * tFrac
    local isMajor = (i % 2 == 0)
    local rOut = radius - 2
    local rIn = rOut - (isMajor and 7 or 4)
    local p1 = vec2(cx + math.cos(ang) * rIn, cy + math.sin(ang) * rIn)
    local p2 = vec2(cx + math.cos(ang) * rOut, cy + math.sin(ang) * rOut)
    if isMajor and ia > 0.05 then
      ui.drawLine(p1, p2, rgbm(1.00, 0.45, 0.08, 0.30 * ia), 3.0)
    end
    ui.drawLine(p1, p2, isMajor and tickR or minorCol, isMajor and 1.6 or 1.0)
    if isMajor and radius >= 42 then
      local numStr = tostring(math.floor((i / 2) * stepVal))
      local nM = ui.measureText(numStr)
      local rNum = rIn - 9
      ui.setCursor(vec2(cx + math.cos(ang) * rNum - nM.x * 0.5, cy + math.sin(ang) * rNum - nM.y * 0.5))
      ui.textColored(numStr, tickR)
    end
  end
  ui.popFont()

  -- 3. Digital Speed Readout + Clickable KM/H or MPH Unit Toggle
  ui.pushFont(ui.Font.Title)
  local spdStr = tostring(math.floor(spd + 0.5))
  local sM = ui.measureText(spdStr)
  local digCol = (ia > 0.2) and rgbm(1.00, 0.34, 0.16, 1.0) or rgbm(0.95, 0.24, 0.24, 1.0)
  ui.setCursor(vec2(cx - sM.x * 0.5, cy + radius * 0.14))
  ui.textColored(spdStr, digCol)
  ui.popFont()

  ui.pushFont(ui.Font.Small)
  local uStr = unitLbl or "KM/H"
  local uM = ui.measureText(uStr)
  local ux, uy = cx - uM.x * 0.5, cy + radius * 0.14 + sM.y - 2
  ui.setCursor(vec2(ux, uy))
  ui.textColored(uStr, tickR)
  local unitClicked = isHov(ux - 4, uy - 2, uM.x + 8, uM.y + 4) and ui.mouseClicked(ui.MouseButton.Left)
  ui.popFont()

  -- 4. 4-Pass Translucent Light-Piped Red Acrylic Needle
  local cosN, sinN = math.cos(needleAng), math.sin(needleAng)
  local perpX, perpY = -sinN, cosN
  local tip = vec2(cx + cosN * (radius - 4), cy + sinN * (radius - 4))
  local tail = vec2(cx - cosN * (radius * 0.20), cy - sinN * (radius * 0.20))

  if ia > 0.02 then
    ui.drawLine(tail, tip, rgbm(1.00, 0.14, 0.08, 0.26 * ia), 6.0)
  end
  ui.pathClear()
  ui.pathLineTo(vec2(tail.x + perpX * 2.2, tail.y + perpY * 2.2))
  ui.pathLineTo(vec2(tip.x + perpX * 0.5, tip.y + perpY * 0.5))
  ui.pathLineTo(vec2(tip.x - perpX * 0.5, tip.y - perpY * 0.5))
  ui.pathLineTo(vec2(tail.x - perpX * 2.2, tail.y - perpY * 2.2))
  ui.pathFillConvex(rgbm(0.96, 0.15, 0.12, 0.78 + 0.12 * ia))
  ui.drawLine(vec2(cx, cy), tip, rgbm(1.00, 0.44 + 0.18 * ia, 0.22, 0.95), 1.2)
  if ia > 0.02 then
    ui.drawCircleFilled(vec2(cx, cy), 7.5, rgbm(1.00, 0.30, 0.12, 0.55 * ia), 14)
  end
  ui.drawCircleFilled(vec2(cx, cy), 5.2, rgbm(0.06, 0.06, 0.08, 0.98), 14)
  ui.drawCircle(vec2(cx, cy), 5.2, rgbm(0.55, 0.58, 0.64, 0.75), 14, 1.0)

  return unitClicked
end

function VBOX.projectMapPt(wx, wz, boxX, boxY, boxW, boxH)
  local b = VBOX.mapBounds
  local spanX = math.max(10.0, b.maxX - b.minX)
  local spanZ = math.max(10.0, b.maxZ - b.minZ)
  local scale = math.min((boxW - 14) / spanX, (boxH - 14) / spanZ)
  local offX = boxX + (boxW - spanX * scale) * 0.5
  local offY = boxY + (boxH - spanZ * scale) * 0.5
  return vec2(offX + (wx - b.minX) * scale, offY + (wz - b.minZ) * scale)
end

function VBOX.drawTopTimerBox(car)
  local x0, y0, w, h = 22, 118, 174, 78
  ui.drawRectFilled(vec2(x0, y0), vec2(x0 + w, y0 + h), rgbm(0.05, 0.06, 0.08, 0.84), 4)
  ui.drawRect(vec2(x0, y0), vec2(x0 + w, y0 + h), rgbm(0.35, 0.38, 0.44, 0.65), 4, 1.0)

  ui.pushFont(ui.Font.Small)
  ui.setCursor(vec2(x0 + 10, y0 + 5))
  ui.textColored("TIME", rgbm(0.95, 0.24, 0.24, 1.0))
  ui.popFont()

  local liveMs = VBOX.active and (VBOX.runElapsed * 1000) or (VBOX.lastRunMs or 0)
  local mainStr = VBOX.midRun and "MID-RUN" or formatTimer(liveMs)
  ui.pushFont(ui.Font.Title)
  ui.setCursor(vec2(x0 + 10, y0 + 21))
  ui.textColored(mainStr, VBOX.midRun and rgbm(1.0, 0.72, 0.22, 1.0) or rgbm(0.96, 0.97, 0.99, 1.0))
  local lastMs = (car and car.previousLapTimeMs) or 0
  ui.setCursor(vec2(x0 + 10, y0 + 47))
  ui.textColored((lastMs > 0) and formatTimer(lastMs) or "00:00.0", rgbm(0.86, 0.88, 0.92, 0.92))
  ui.popFont()
end

function VBOX.drawTrackZone(x0, y0, w, h, car, focusIdx)
  local mapH = h - 24
  if #VBOX.mapPts >= 8 and mapH >= 36 then
    for i = 1, #VBOX.mapPts do
      local a = VBOX.mapPts[i]
      local b = VBOX.mapPts[(i % #VBOX.mapPts) + 1]
      local p1 = VBOX.projectMapPt(a.x, a.z, x0 + 6, y0 + 4, w - 12, mapH)
      local p2 = VBOX.projectMapPt(b.x, b.z, x0 + 6, y0 + 4, w - 12, mapH)
      ui.drawLine(p1, p2, rgbm(0.92, 0.94, 0.98, 0.85), 1.8)
    end
    local sim = ac.getSim()
    for i = 0, ((sim and sim.carsCount) or 1) - 1 do
      local oc = ac.getCar(i)
      if oc and oc.position and i ~= focusIdx and not (oc.isInPit or oc.isInPitlane) then
        local rp = VBOX.projectMapPt(oc.position.x, oc.position.z, x0 + 6, y0 + 4, w - 12, mapH)
        ui.drawCircleFilled(rp, 2.2, rgbm(0.65, 0.72, 0.85, 0.55), 8)
      end
    end
    if car and car.position then
      local mp = VBOX.projectMapPt(car.position.x, car.position.z, x0 + 6, y0 + 4, w - 12, mapH)
      ui.drawCircleFilled(mp, 5.5, rgbm(0.96, 0.18, 0.18, 0.35), 12)
      ui.drawCircleFilled(mp, 3.6, rgbm(0.98, 0.22, 0.22, 1.0), 12)
    end
  end

  local ovW, ovH = 74, 18
  local ox, oy = x0 + math.floor((w - ovW) * 0.5), y0 + h - ovH - 3
  ui.drawRectFilled(vec2(ox, oy), vec2(ox + ovW, oy + ovH), rgbm(0.08, 0.09, 0.12, 0.95), 9)
  ui.drawRect(vec2(ox, oy), vec2(ox + ovW, oy + ovH), rgbm(0.75, 0.78, 0.84, 0.85), 9, 1.2)
  ui.pushFont(ui.Font.Small)
  local bTxt = "[RACE]"
  ui.setCursor(vec2(ox + math.floor((ovW - ui.measureText(bTxt).x) * 0.5), oy + 2))
  ui.textColored(bTxt, rgbm(0.96, 0.97, 0.99, 1.0))
  ui.popFont()
end

function VBOX.drawGForceZone(x0, y0, w, h)
  ui.pushFont(ui.Font.Small)
  local hdr = "G-FORCE"
  ui.setCursor(vec2(x0 + math.floor((w - ui.measureText(hdr).x) * 0.5), y0 + 4))
  ui.textColored(hdr, rgbm(0.95, 0.24, 0.24, 1.0))
  ui.popFont()

  local mag = math.sqrt(VBOX.latG * VBOX.latG + VBOX.longG * VBOX.longG)
  ui.pushFont(ui.Font.Main)
  local valStr = string.format("%.2f", mag)
  ui.setCursor(vec2(x0 + math.floor((w - ui.measureText(valStr).x) * 0.5), y0 + 18))
  ui.textColored(valStr, rgbm(0.96, 0.97, 0.99, 1.0))
  ui.popFont()

  local r = math.max(22, math.min(math.floor(w * 0.38), math.floor((h - 42) * 0.5)))
  local cx = x0 + math.floor(w * 0.5)
  local cy = y0 + 38 + r
  local axCol = rgbm(0.88, 0.90, 0.94, 0.80)
  ui.drawLine(vec2(cx - r, cy), vec2(cx + r, cy), axCol, 1.2)
  ui.drawLine(vec2(cx, cy - r), vec2(cx, cy + r), axCol, 1.2)
  for tIdx = -3, 3 do
    if tIdx ~= 0 then
      local off = (tIdx / 3) * (r - 4)
      ui.drawLine(vec2(cx + off, cy - 2.5), vec2(cx + off, cy + 2.5), axCol, 1.0)
      ui.drawLine(vec2(cx - 2.5, cy + off), vec2(cx + 2.5, cy + off), axCol, 1.0)
    end
  end

  local maxG = 1.6
  local bx = cx + math.max(-1, math.min(1, VBOX.latG / maxG)) * (r - 4)
  local by = cy + math.max(-1, math.min(1, VBOX.longG / maxG)) * (r - 4)
  ui.drawCircleFilled(vec2(bx, by), 5.5, rgbm(0.96, 0.20, 0.20, 0.35), 12)
  ui.drawCircleFilled(vec2(bx, by), 3.6, rgbm(0.96, 0.22, 0.22, 1.0), 12)
end
local function drawMiniBtn(pos, sz, lbl, active)
  local hov = isHov(pos.x, pos.y, sz.x, sz.y)
  ui.drawRectFilled(pos, pos + sz, active and rgbm(0.22, 0.30, 0.42, 0.96) or (hov and rgbm(0.16, 0.20, 0.28, 0.95) or rgbm(0.10, 0.12, 0.16, 0.92)), 3)
  ui.drawRect(pos, pos + sz, active and rgbm(1.0, 0.84, 0.25, 0.95) or (hov and rgbm(0.65, 0.72, 0.85, 0.90) or rgbm(0.32, 0.36, 0.44, 0.75)), 3, 1.0)
  local m = ui.measureText(lbl)
  ui.setCursor(pos + vec2(math.max(3, math.floor((sz.x - m.x) * 0.5)), math.max(1, math.floor((sz.y - m.y) * 0.5))))
  ui.textColored(lbl, (active or hov) and rgbm(0.98, 0.99, 1.0, 1.0) or rgbm(0.84, 0.88, 0.94, 0.95))
  return hov and ui.mouseClicked(ui.MouseButton.Left)
end

function VBOX.drawInputsZone(x0, y0, w, h, car)
  ui.pushFont(ui.Font.Small)
  local hdr = "INPUTS"
  ui.setCursor(vec2(x0 + math.floor((w - ui.measureText(hdr).x) * 0.5), y0 + 4))
  ui.textColored(hdr, rgbm(0.72, 0.76, 0.84, 0.90))
  ui.popFont()

  local stX, stY, stW = x0 + 12, y0 + 21, w - 24
  ui.drawRectFilled(vec2(stX, stY), vec2(stX + stW, stY + 6), rgbm(0.16, 0.18, 0.22, 0.90), 2)
  local midX = stX + math.floor(stW * 0.5)
  ui.drawLine(vec2(midX, stY - 2), vec2(midX, stY + 8), rgbm(0.85, 0.88, 0.94, 0.85), 1.0)
  local steerLock = (car and car.steerLock and car.steerLock > 0) and car.steerLock or 450
  local steerNorm = math.max(-1, math.min(1, ((car and car.steer) or 0) / steerLock))
  local indX = midX + steerNorm * (stW * 0.5 - 3)
  ui.drawRectFilled(vec2(indX - 3, stY - 1), vec2(indX + 3, stY + 7), rgbm(1.0, 0.78, 0.20, 1.0), 1)

  local pTop, pBot = y0 + 36, y0 + h - 10
  local pH = math.max(24, pBot - pTop)
  local brk = math.max(0, math.min(1, (car and car.brake) or 0))
  local gas = math.max(0, math.min(1, (car and car.gas) or 0))

  local bX = x0 + 14
  ui.drawRectFilled(vec2(bX, pTop), vec2(bX + 10, pBot), rgbm(0.16, 0.18, 0.22, 0.90), 2)
  if brk > 0.01 then
    ui.drawRectFilled(vec2(bX, pBot - math.floor(pH * brk)), vec2(bX + 10, pBot), rgbm(0.96, 0.24, 0.24, 0.95), 2)
  end

  local gX = x0 + w - 24
  ui.drawRectFilled(vec2(gX, pTop), vec2(gX + 10, pBot), rgbm(0.16, 0.18, 0.22, 0.90), 2)
  if gas > 0.01 then
    ui.drawRectFilled(vec2(gX, pBot - math.floor(pH * gas)), vec2(gX + 10, pBot), rgbm(0.24, 0.92, 0.48, 0.95), 2)
  end

  local g = (car and car.gear) or 1
  local gStr = (g == 0) and "R" or ((g == 1) and "N" or tostring(g - 1))
  ui.pushFont(ui.Font.Title)
  local gM = ui.measureText(gStr)
  ui.setCursor(vec2(x0 + math.floor((w - gM.x) * 0.5), pTop + math.max(0, math.floor((pH - gM.y) * 0.5) - 4)))
  ui.textColored(gStr, rgbm(0.96, 0.97, 0.99, 1.0))
  ui.popFont()

  local rpm = (car and car.rpm) or 0
  local lim = (car and car.rpmLimiter and car.rpmLimiter > 0) and car.rpmLimiter or 8000
  local rFrac = math.max(0, math.min(1, rpm / lim))
  local rX, rW = bX + 16, math.max(20, (gX - 6) - (bX + 16))
  ui.drawRectFilled(vec2(rX, pBot - 6), vec2(rX + rW, pBot), rgbm(0.16, 0.18, 0.22, 0.90), 1)
  ui.drawRectFilled(vec2(rX, pBot - 6), vec2(rX + math.floor(rW * rFrac), pBot), (rFrac >= 0.92) and rgbm(0.96, 0.24, 0.24, 1.0) or rgbm(0.24, 0.76, 1.0, 1.0), 1)
end

function VBOX.drawSpeedoZone(x0, y0, w, h, car)
  local spdKmh = (car and car.speedKmh) or 0
  local isMph = vboxStore.vboxMph and true or false
  local dispSpd = isMph and (spdKmh * 0.621371) or spdKmh
  local maxScale = isMph and 200 or 320
  local rad = math.max(34, math.min(math.floor(w * 0.42), math.floor((h - 18) * 0.56)))
  local cx = x0 + math.floor(w * 0.5)
  local cy = y0 + rad + 6

  if VBOX.drawAnalogSpeedo(cx, cy, rad, dispSpd, maxScale, isMph and "MPH" or "KM/H", VBOX.illumAlpha) then
    vboxStore.vboxMph = not isMph
  end

  ui.pushFont(ui.Font.Small)
  local stamp = "RACELOGIC VBOX"
  ui.setCursor(vec2(cx - math.floor(ui.measureText(stamp).x * 0.5), y0 + h - 16))
  ui.textColored(stamp, rgbm(0.84, 0.86, 0.92, 0.88))
  ui.popFont()
end

function VBOX.drawUI()
  local activeSpec = VBOX.forcePreview or (VBOX.isSpectating() and vboxStore.vboxVisible ~= false)
  if not activeSpec then return end
  local fIdx = VBOX.getFocusedIdx()
  local car = ac.getCar(fIdx) or ac.getCar(0)
  if not car then return end

  VBOX.drawTopTimerBox(car)

  local minW, minH = 440, 112
  local bw = math.max(minW, math.min(1200, (vboxStore.vboxW and vboxStore.vboxW >= minW) and vboxStore.vboxW or 840))
  local bh = math.max(minH, math.min(220, (vboxStore.vboxH and vboxStore.vboxH >= minH) and vboxStore.vboxH or 126))
  local bx = (vboxStore.vboxX and vboxStore.vboxX >= 10 and vboxStore.vboxX <= 1600) and vboxStore.vboxX or 220
  local by = (vboxStore.vboxY and vboxStore.vboxY >= 40 and vboxStore.vboxY <= 900) and vboxStore.vboxY or 540

  local mp = ui.mousePos()
  local dirH = 22
  local dirY = by - dirH - 2

  if isHov(bx + bw - 16, by + bh - 16, 16, 16) and ui.mouseClicked(ui.MouseButton.Left) then
    VBOX.resizing, VBOX.resizeStartMouse, VBOX.resizeStartSize = true, mp, vec2(bw, bh)
  end
  if VBOX.resizing then
    if ui.mouseDown(ui.MouseButton.Left) then
      local d = mp - VBOX.resizeStartMouse
      bw = math.max(minW, math.min(1400, VBOX.resizeStartSize.x + d.x))
      bh = math.max(minH, math.min(220, VBOX.resizeStartSize.y + d.y))
      vboxStore.vboxW, vboxStore.vboxH = bw, bh
    else
      VBOX.resizing = false
    end
  end

  if not VBOX.resizing and isHov(bx + 62, dirY, bw - 148, dirH) and ui.mouseClicked(ui.MouseButton.Left) then
    VBOX.dragging, VBOX.dragOffset = true, mp - vec2(bx, by)
  end
  if VBOX.dragging then
    if ui.mouseDown(ui.MouseButton.Left) then
      bx = math.max(10, math.min(1600, mp.x - VBOX.dragOffset.x))
      by = math.max(40, math.min(960, mp.y - VBOX.dragOffset.y))
      vboxStore.vboxX, vboxStore.vboxY = bx, by
    else
      VBOX.dragging = false
    end
  end

  ui.drawRectFilled(vec2(bx, dirY), vec2(bx + bw, dirY + dirH), rgbm(0.05, 0.06, 0.08, 0.86), 4)
  ui.pushFont(ui.Font.Small)
  if drawMiniBtn(vec2(bx + 2, dirY + 1), vec2(56, 20), "< PREV", false) then VBOX.cycleCameraTarget(-1) end
  if drawMiniBtn(vec2(bx + bw - 82, dirY + 1), vec2(56, 20), "NEXT >", false) then VBOX.cycleCameraTarget(1) end
  if drawMiniBtn(vec2(bx + bw - 24, dirY + 1), vec2(22, 20), "X", false) then
    if VBOX.forcePreview then VBOX.forcePreview = false else vboxStore.vboxVisible = false end
  end

  local dName = (ac.getDriverName and ac.getDriverName(fIdx)) or "Spectating"
  local cName = (ac.getCarName and ac.getCarName(fIdx)) or ((ac.getCarID and ac.getCarID(fIdx)) or "")
  local bannerTitle = string.format("%s  |  %s", (dName ~= "" and dName or "Spectating"), cName)
  ui.setCursor(vec2(bx + math.max(64, math.floor((bw - ui.measureText(bannerTitle).x) * 0.5)), dirY + 4))
  ui.textColored(bannerTitle, rgbm(0.95, 0.96, 0.99, 1.0))
  ui.popFont()

  ui.drawRectFilled(vec2(bx, by), vec2(bx + bw, by + bh), rgbm(0.05, 0.06, 0.08, 0.82), 5)
  ui.drawRect(vec2(bx, by), vec2(bx + bw, by + bh), rgbm(0.32, 0.35, 0.42, 0.65), 5, 1.0)

  local showGForce = (bw >= 540)
  if showGForce then
    local z1W = math.floor(bw * 0.26)
    local z2W = math.floor(bw * 0.22)
    local z3W = math.floor(bw * 0.24)
    local z4W = bw - z1W - z2W - z3W
    VBOX.drawTrackZone(bx, by, z1W, bh, car, fIdx)
    ui.drawLine(vec2(bx + z1W, by + 10), vec2(bx + z1W, by + bh - 10), rgbm(1, 1, 1, 0.12), 1.0)
    VBOX.drawGForceZone(bx + z1W, by, z2W, bh)
    ui.drawLine(vec2(bx + z1W + z2W, by + 10), vec2(bx + z1W + z2W, by + bh - 10), rgbm(1, 1, 1, 0.12), 1.0)
    VBOX.drawInputsZone(bx + z1W + z2W, by, z3W, bh, car)
    ui.drawLine(vec2(bx + z1W + z2W + z3W, by + 10), vec2(bx + z1W + z2W + z3W, by + bh - 10), rgbm(1, 1, 1, 0.12), 1.0)
    VBOX.drawSpeedoZone(bx + z1W + z2W + z3W, by, z4W, bh, car)
  else
    local z1W = math.floor(bw * 0.32)
    local z3W = math.floor(bw * 0.32)
    local z4W = bw - z1W - z3W
    VBOX.drawTrackZone(bx, by, z1W, bh, car, fIdx)
    ui.drawLine(vec2(bx + z1W, by + 10), vec2(bx + z1W, by + bh - 10), rgbm(1, 1, 1, 0.12), 1.0)
    VBOX.drawInputsZone(bx + z1W, by, z3W, bh, car)
    ui.drawLine(vec2(bx + z1W + z3W, by + 10), vec2(bx + z1W + z3W, by + bh - 10), rgbm(1, 1, 1, 0.12), 1.0)
    VBOX.drawSpeedoZone(bx + z1W + z3W, by, z4W, bh, car)
  end

  ui.drawLine(vec2(bx + bw - 12, by + bh - 3), vec2(bx + bw - 3, by + bh - 12), rgbm(0.75, 0.78, 0.84, 0.75), 1.4)
  ui.drawLine(vec2(bx + bw - 7, by + bh - 3), vec2(bx + bw - 3, by + bh - 7), rgbm(0.75, 0.78, 0.84, 0.75), 1.4)
end

function VBOX.onChat(msg)
  local clean = string.lower(string.gsub(msg or "", "^%s*(.-)%s*$", "%1"))
  if clean == "!vbox" then
    VBOX.forcePreview = not VBOX.forcePreview
    if VBOX.forcePreview then vboxStore.vboxVisible = true end
    return true
  end
  return false
end

return {
  update = VBOX.update,
  drawUI = VBOX.drawUI,
  onChat = VBOX.onChat,
  togglePreview = function()
    VBOX.forcePreview = not VBOX.forcePreview
    if VBOX.forcePreview then vboxStore.vboxVisible = true end
  end
}
