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
  gHistory = {},
  gHistAccum = 0,
  illumAlpha = 0,
  pulseClock = 0,
  needleSpd = 0,
  needleVel = 0,
  carMaxKmh = 200,
  chromeAlpha = 0,
  dragging = false,
  resizing = false,
  timeDragging = false,
  dragOffset = vec2(0, 0),
  timeDragOffset = vec2(0, 0),
  resizeStartMouse = vec2(0, 0),
  resizeStartSize = vec2(960, 178),
  splitFlashText = "",
  splitFlashCol = nil,
  splitFlashTimer = 0,
  mapTrackKey = "",
  mapPts = {},
  mapIsLoop = true,
  mapBounds = { minX = -100, maxX = 100, minZ = -100, maxZ = 100 },
  keyCd = 0
}

local vboxStore = ac.storage({
  vboxVisible = true,
  vboxMph = false,
  vboxX = -1,
  vboxY = -1,
  vboxW = 960,
  vboxH = 178,
  timeX = 24,
  timeY = 112
})

VBOX.carMaxByModel = {}

local function snapDialCeiling(rawKmh)
  local steps = { 160, 180, 200, 220, 240, 260, 280, 300, 320, 340, 360, 400 }
  for _, s in ipairs(steps) do
    if rawKmh <= s - 6 then return s end
  end
  return 400
end

function VBOX.readLocalCarVMax(carId)
  if not carId or carId == "" then return nil end
  local baseDir = (ac.getFolder and ac.FolderID and ac.FolderID.ContentCars and ac.getFolder(ac.FolderID.ContentCars)) or "content/cars"
  local path = baseDir .. "/" .. carId .. "/ui/ui_car.json"
  local ok, raw = pcall(function()
    local f = io.open(path, "r")
    if not f then return nil end
    local txt = f:read("*a")
    f:close()
    return txt
  end)
  if ok and type(raw) == "string" and raw ~= "" then
    local tsBlock = string.match(raw, '"topspeed"%s*:%s*"([^"]+)"')
    if tsBlock then
      local num = tonumber(string.match(tsBlock, "(%d+%.?%d*)"))
      if num and num > 60 then
        if string.find(string.lower(tsBlock), "mph", 1, true) then num = num * 1.60934 end
        return snapDialCeiling(num)
      end
    end
  end
  return nil
end

function VBOX.getCarDialMax(carId)
  if not carId or carId == "" then return nil end
  local low = string.lower(carId)
  if VBOX.carMaxByModel[low] then return VBOX.carMaxByModel[low] end
  local localMax = VBOX.readLocalCarVMax(carId)
  if localMax then
    VBOX.carMaxByModel[low] = localMax
    return localMax
  end
  return nil
end

local function clamp(v, lo, hi)
  if v < lo then return lo end
  if v > hi then return hi end
  return v
end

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
  VBOX.gHistory = {}
  VBOX.gHistAccum = 0
end

function VBOX.buildTrackMap()
  local tk = "default"
  pcall(function() if ac.getTrackID then tk = ac.getTrackID() or "default" end end)
  if VBOX.mapTrackKey == tk and #VBOX.mapPts >= 16 then return end
  VBOX.mapTrackKey = tk
  VBOX.mapPts = {}
  VBOX.mapIsLoop = true
  if not ac.trackProgressToWorldCoordinate then return end

  local minX, maxX, minZ, maxZ = 1e9, -1e9, 1e9, -1e9
  local samples = 180
  for i = 0, samples do
    local w = ac.trackProgressToWorldCoordinate(i / samples)
    if w and w.x == w.x and w.z == w.z and (math.abs(w.x) + math.abs(w.z)) > 0.1 then
      local prev = VBOX.mapPts[#VBOX.mapPts]
      if not prev or ((w.x - prev.x)^2 + (w.z - prev.z)^2) > 0.25 then
        table.insert(VBOX.mapPts, { x = w.x, z = w.z })
        if w.x < minX then minX = w.x end
        if w.x > maxX then maxX = w.x end
        if w.z < minZ then minZ = w.z end
        if w.z > maxZ then maxZ = w.z end
      end
    end
  end

  if #VBOX.mapPts >= 8 then
    VBOX.mapBounds = { minX = minX, maxX = maxX, minZ = minZ, maxZ = maxZ }
    local pFirst, pLast = VBOX.mapPts[1], VBOX.mapPts[#VBOX.mapPts]
    VBOX.mapIsLoop = (((pFirst.x - pLast.x)^2 + (pFirst.z - pLast.z)^2) <= 1225.0)
  end
end

function VBOX.update(dt)
  VBOX.pulseClock = (VBOX.pulseClock or 0) + (dt or 0.016)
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

  local isMph = vboxStore.vboxMph and true or false
  local rawDispSpd = isMph and ((car.speedKmh or 0) * 0.621371) or (car.speedKmh or 0)

  if VBOX.lastFocusIdx ~= fIdx then
    VBOX.lastFocusIdx = fIdx
    local inPit = car.isInPit or car.isInPitlane
    VBOX.resetTracker((not inPit) and (car.speedKmh or 0) > 12.0)
    local carId = (ac.getCarID and ac.getCarID(fIdx)) or ""
    VBOX.carMaxKmh = VBOX.getCarDialMax(carId) or 200
    VBOX.carMaxResolved = (VBOX.getCarDialMax(carId) ~= nil)
    VBOX.needleSpd = rawDispSpd
    VBOX.needleVel = 0
  elseif not VBOX.carMaxResolved then
    local carId = (ac.getCarID and ac.getCarID(fIdx)) or ""
    local cachedMax = VBOX.getCarDialMax(carId)
    if cachedMax then
      VBOX.carMaxKmh = cachedMax
      VBOX.carMaxResolved = true
    end
  end

  local targetIllum = (car.headlightsActive and true or false) and 1.0 or 0.0
  local illumRate = (targetIllum > VBOX.illumAlpha) and 8.5 or 4.5
  VBOX.illumAlpha = VBOX.illumAlpha + (targetIllum - VBOX.illumAlpha) * math.min(1, dt * illumRate)

  local dtSafe = math.min(0.05, math.max(0.001, dt))
  local accel = (rawDispSpd - VBOX.needleSpd) * 140.0 - VBOX.needleVel * 18.0
  VBOX.needleVel = VBOX.needleVel + accel * dtSafe
  VBOX.needleSpd = math.max(0, VBOX.needleSpd + VBOX.needleVel * dtSafe)
  if rawDispSpd < 0.05 and math.abs(VBOX.needleVel) < 0.2 and VBOX.needleSpd < 0.15 then
    VBOX.needleSpd = 0
    VBOX.needleVel = 0
  end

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
  if magG > (VBOX.peakG or 0) then VBOX.peakG = magG end
  VBOX.gHistAccum = (VBOX.gHistAccum or 0) + (dt or 0.016)
  if VBOX.gHistAccum >= 0.032 then
    VBOX.gHistAccum = 0
    table.insert(VBOX.gHistory, 1, { lat = VBOX.latG, long = VBOX.longG })
    if #VBOX.gHistory > 26 then table.remove(VBOX.gHistory) end
  end

  local inPits = car.isInPit or car.isInPitlane
  if inPits then
    VBOX.resetTracker(false)
    return
  end

  if (VBOX.splitFlashTimer or 0) > 0 then
    VBOX.splitFlashTimer = math.max(0, VBOX.splitFlashTimer - dt)
  end

  local lapMs = car.lapTimeMs or 0
  local lapJustStarted = (lapMs > 0) and (VBOX.prevLapMs == 0 or lapMs < VBOX.prevLapMs)
  VBOX.prevLapMs = lapMs
  if lapJustStarted then
    if VBOX.active and VBOX.runElapsed >= 5.0 then
      VBOX.lastRunMs = math.floor(VBOX.runElapsed * 1000 + 0.5)
      VBOX.splitFlashText = formatTimer(VBOX.lastRunMs)
      VBOX.splitFlashCol = rgbm(0.30, 0.94, 0.56, 1.0)
      VBOX.splitFlashTimer = 4.5
    end
    VBOX.active = true
    VBOX.midRun = false
    VBOX.runElapsed = 0
  elseif VBOX.active then
    VBOX.runElapsed = VBOX.runElapsed + dt
  end
end

VBOX.dbworksLogoUrl = "https://i.imgur.com/8uLnlAZ.png"

function VBOX.sanitizeImgurUrl(url)
  local s = string.gsub(url or "", "^%s*(.-)%s*$", "%1")
  s = string.gsub(s, "[;|%c%s]", "")
  s = string.gsub(s, "[%?#].*$", "")
  if #s < 14 or #s > 80 then return nil end
  local dom = "imgur" .. ".com/"
  local path = string.match(s, "^https?://[i%.]*" .. dom .. "(.+)$")
    or string.match(s, "^[i%.]*" .. dom .. "(.+)$")
  if not path then return nil end
  path = string.gsub(path, "^a/", "")
  path = string.gsub(path, "^gallery/", "")
  local imgId, imgExt = string.match(path, "^([%w]+)%.(%a+)$")
  if not imgId then
    imgId = string.match(path, "^([%w]+)$")
    imgExt = "png"
  end
  if imgId and #imgId >= 5 and #imgId <= 12 then
    local extLow = string.lower(imgExt or "png")
    if extLow == "jpg" or extLow == "jpeg" or extLow == "png" or extLow == "gif" or extLow == "webp" then
      return "https://" .. "i." .. dom .. imgId .. "." .. extLow
    end
  end
  return nil
end

function VBOX.projectMapPt(wx, wz, boxX, boxY, boxW, boxH)
  local b = VBOX.mapBounds
  local spanX = math.max(10.0, b.maxX - b.minX)
  local spanZ = math.max(10.0, b.maxZ - b.minZ)
  local scale = math.min((boxW - 16) / spanX, (boxH - 16) / spanZ)
  local offX = boxX + (boxW - spanX * scale) * 0.5
  local offY = boxY + (boxH - spanZ * scale) * 0.5
  return vec2(offX + (wx - b.minX) * scale, offY + (wz - b.minZ) * scale)
end

function VBOX.drawInputsZone(x0, y0, w, h, car)
  -- Top Micro-Header
  ui.pushFont(ui.Font.Small)
  ui.setCursor(vec2(x0 + 10, y0 + 2))
  ui.textColored("INPUTS", rgbm(0.76, 0.80, 0.88, 0.72))
  local rpmVal = math.floor(((car and car.rpm) or 0) + 0.5)
  local rpmTxt = string.format("%d RPM", rpmVal)
  ui.setCursor(vec2(x0 + w - ui.measureText(rpmTxt).x - 10, y0 + 2))
  ui.textColored(rpmTxt, rgbm(0.76, 0.80, 0.88, 0.72))
  ui.popFont()

  -- Left (BRK + HB pip) & Right (THR) Vertical Pedal Columns
  local pedTop = y0 + 22
  local pedBot = y0 + h - 22
  local pedH = math.max(36, pedBot - pedTop)
  local pedW = 9
  local bX = x0 + 14
  local gX = x0 + w - 14 - pedW

  local brk = clamp((car and car.brake) or 0, 0, 1)
  local gas = clamp((car and car.gas) or 0, 0, 1)
  local hb = clamp((car and car.handbrake) or 0, 0, 1)

  -- Brake Column + 50% Midpoint Tick (Broadcast Crimson)
  ui.drawRectFilled(vec2(bX, pedTop), vec2(bX + pedW, pedBot), rgbm(1.0, 1.0, 1.0, 0.08), 1)
  if brk > 0.01 then
    ui.drawRectFilled(vec2(bX, pedBot - math.floor(pedH * brk)), vec2(bX + pedW, pedBot), rgbm(0.96, 0.22, 0.22, 0.92), 1)
  end
  local midPedY = pedTop + math.floor(pedH * 0.5)
  ui.drawLine(vec2(bX - 2, midPedY), vec2(bX + pedW + 2, midPedY), rgbm(1.0, 1.0, 1.0, 0.22), 1.0)

  -- Throttle Column + 50% Midpoint Tick (Crisp Broadcast White/Silver)
  ui.drawRectFilled(vec2(gX, pedTop), vec2(gX + pedW, pedBot), rgbm(1.0, 1.0, 1.0, 0.08), 1)
  if gas > 0.01 then
    ui.drawRectFilled(vec2(gX, pedBot - math.floor(pedH * gas)), vec2(gX + pedW, pedBot), rgbm(0.92, 0.95, 0.98, 0.88), 1)
  end
  ui.drawLine(vec2(gX - 2, midPedY), vec2(gX + pedW + 2, midPedY), rgbm(1.0, 1.0, 1.0, 0.22), 1.0)

  -- Pedal Micro-Labels + Crimson Handbrake (HB) Pip
  ui.pushFont(ui.Font.Small)
  ui.setCursor(vec2(bX - 3, pedBot + 3))
  ui.textColored("BRK", rgbm(0.95, 0.28, 0.28, 0.86))
  if hb > 0.25 then
    ui.drawRectFilled(vec2(bX + pedW + 4, pedBot - 8), vec2(bX + pedW + 10, pedBot), rgbm(0.96, 0.22, 0.22, 0.95), 1)
  end
  ui.setCursor(vec2(gX - 4, pedBot + 3))
  ui.textColored("THR", rgbm(0.84, 0.87, 0.93, 0.82))
  ui.popFont()

  -- Center Column Top: Rotating 3-Spoke MOMO/Sparco Rim + Red TDC Band
  local cx = x0 + math.floor(w * 0.5)
  local wheelR = clamp(math.floor(math.min(w * 0.14, h * 0.16)), 15, 22)
  local wheelCy = pedTop + wheelR + 3
  local steerRad = math.rad((car and car.steer) or 0)

  -- Fixed 12-o'clock reference notch just above wheel
  ui.drawLine(vec2(cx, wheelCy - wheelR - 4), vec2(cx, wheelCy - wheelR - 1), rgbm(0.96, 0.97, 0.99, 0.85), 1.4)

  -- Outer & Inner Rim Circles
  ui.drawCircle(vec2(cx, wheelCy), wheelR, rgbm(0.90, 0.93, 0.97, 0.88), 24, 2.2)
  ui.drawCircle(vec2(cx, wheelCy), wheelR - 3.2, rgbm(0.65, 0.70, 0.78, 0.35), 24, 1.0)

  -- 3 Motorsport Spokes (Left, Right, Bottom rotated by steerRad)
  local spokeAngles = { steerRad, steerRad + math.pi, steerRad + math.pi * 0.5 }
  for _, ang in ipairs(spokeAngles) do
    local pIn = vec2(cx + math.cos(ang) * 4.5, wheelCy + math.sin(ang) * 4.5)
    local pOut = vec2(cx + math.cos(ang) * (wheelR - 1.5), wheelCy + math.sin(ang) * (wheelR - 1.5))
    ui.drawLine(pIn, pOut, rgbm(0.84, 0.87, 0.92, 0.78), 1.8)
  end
  ui.drawCircleFilled(vec2(cx, wheelCy), 4.2, rgbm(0.14, 0.16, 0.20, 0.98), 12)
  ui.drawCircle(vec2(cx, wheelCy), 4.2, rgbm(0.84, 0.87, 0.92, 0.75), 12, 1.0)

  -- Red 12-o'clock TDC Alignment Band rotating on rim
  local tdcAng = -math.pi * 0.5 + steerRad
  local bA0, bA1 = tdcAng - 0.16, tdcAng + 0.16
  ui.drawLine(
    vec2(cx + math.cos(bA0) * wheelR, wheelCy + math.sin(bA0) * wheelR),
    vec2(cx + math.cos(bA1) * wheelR, wheelCy + math.sin(bA1) * wheelR),
    rgbm(0.98, 0.20, 0.20, 1.0), 2.8
  )

  -- Center Column Middle: Bold Gear Numeral (-1=R, 0=N, 1+=Gear)
  local rawG = (car and car.gear) or 0
  local gStr = (rawG < 0) and "R" or ((rawG == 0) and "N" or tostring(rawG))
  ui.pushFont(ui.Font.Title)
  local gM = ui.measureText(gStr)
  local gearY = wheelCy + wheelR + 4
  ui.setCursor(vec2(cx - math.floor(gM.x * 0.5), gearY))
  ui.textColored(gStr, (rawG < 0) and rgbm(0.96, 0.22, 0.22, 1.0) or rgbm(0.96, 0.97, 0.99, 0.98))
  ui.popFont()

  -- Center Column Bottom: Unified White -> Crimson Redline Shift Strip
  local lim = (car and car.rpmLimiter and car.rpmLimiter > 1000) and car.rpmLimiter or 8000
  local rpmFrac = clamp(rpmVal / lim, 0, 1.05)
  local flash = (rpmFrac >= 0.96) and ((math.floor((VBOX.pulseClock or 0) * 18.0) % 2) == 0)
  local litCount = (rpmFrac > 0.42) and math.floor(((rpmFrac - 0.42) / 0.55) * 10 + 0.5) or 0

  local ledAreaX = bX + pedW + 10
  local ledAreaW = math.max(50, (gX - 10) - ledAreaX)
  local leds = 10
  local ledGap = 2
  local ledW = math.max(3, math.floor((ledAreaW - ledGap * (leds - 1)) / leds))
  local totalLedW = ledW * leds + ledGap * (leds - 1)
  local ledX0 = cx - math.floor(totalLedW * 0.5)
  local ledY = pedBot - 7

  for l = 1, leds do
    local lx = ledX0 + (l - 1) * (ledW + ledGap)
    local isOn = flash or (l <= litCount)
    local onCol = (l >= 9) and rgbm(0.96, 0.22, 0.22, 0.96)
      or rgbm(0.90, 0.93, 0.97, 0.84)
    ui.drawRectFilled(vec2(lx, ledY), vec2(lx + ledW, ledY + 7), isOn and onCol or rgbm(1.0, 1.0, 1.0, 0.08), 1)
  end
end

function VBOX.drawGForceZone(x0, y0, w, h)
  local mag = math.sqrt(VBOX.latG * VBOX.latG + VBOX.longG * VBOX.longG)

  -- Top Header Row: G-FORCE label + live scalar & peak micro-tag
  ui.pushFont(ui.Font.Small)
  ui.setCursor(vec2(x0 + 10, y0 + 2))
  ui.textColored("G-FORCE", rgbm(0.95, 0.22, 0.22, 0.96))
  local pkTxt = string.format("PK %.2f", VBOX.peakG or 0)
  ui.setCursor(vec2(x0 + w - ui.measureText(pkTxt).x - 10, y0 + 2))
  ui.textColored(pkTxt, rgbm(0.72, 0.76, 0.84, 0.58))
  ui.popFont()

  ui.pushFont(ui.Font.Main)
  local valStr = string.format("%.2f G", mag)
  ui.setCursor(vec2(x0 + math.floor((w - ui.measureText(valStr).x) * 0.5), y0 + 15))
  ui.textColored(valStr, rgbm(0.96, 0.97, 0.99, 0.96))
  ui.popFont()

  -- Fuller Orthogonal Crosshair Grid (no circular rings)
  local topOffset = 34
  local r = clamp(math.min(math.floor(w * 0.40), math.floor((h - topOffset - 6) * 0.5)), 26, 54)
  local cx = x0 + math.floor(w * 0.5)
  local cy = y0 + topOffset + r
  local maxG = 1.5

  -- Subtle outer square corner brackets framing the 1.5G telemetry field
  local bLen = 7
  local brkCol = rgbm(0.76, 0.80, 0.88, 0.26)
  ui.drawLine(vec2(cx - r, cy - r), vec2(cx - r + bLen, cy - r), brkCol, 1.0)
  ui.drawLine(vec2(cx - r, cy - r), vec2(cx - r, cy - r + bLen), brkCol, 1.0)
  ui.drawLine(vec2(cx + r, cy - r), vec2(cx + r - bLen, cy - r), brkCol, 1.0)
  ui.drawLine(vec2(cx + r, cy - r), vec2(cx + r, cy - r + bLen), brkCol, 1.0)
  ui.drawLine(vec2(cx - r, cy + r), vec2(cx - r + bLen, cy + r), brkCol, 1.0)
  ui.drawLine(vec2(cx - r, cy + r), vec2(cx - r, cy + r - bLen), brkCol, 1.0)
  ui.drawLine(vec2(cx + r, cy + r), vec2(cx + r - bLen, cy + r), brkCol, 1.0)
  ui.drawLine(vec2(cx + r, cy + r), vec2(cx + r, cy + r - bLen), brkCol, 1.0)

  -- Main orthogonal axes + 0.5G / 1.0G / 1.5G graduation ticks
  local axCol = rgbm(0.86, 0.89, 0.94, 0.72)
  ui.drawLine(vec2(cx - r, cy), vec2(cx + r, cy), axCol, 1.2)
  ui.drawLine(vec2(cx, cy - r), vec2(cx, cy + r), axCol, 1.2)
  for tIdx = -3, 3 do
    if tIdx ~= 0 then
      local off = (tIdx / 3) * (r - 2)
      local tickHalf = (math.abs(tIdx) == 2) and 3.5 or 2.2
      local tCol = (math.abs(tIdx) == 2) and rgbm(0.95, 0.96, 0.99, 0.88) or rgbm(0.76, 0.80, 0.88, 0.52)
      ui.drawLine(vec2(cx + off, cy - tickHalf), vec2(cx + off, cy + tickHalf), tCol, 1.0)
      ui.drawLine(vec2(cx - tickHalf, cy + off), vec2(cx + tickHalf, cy + off), tCol, 1.0)
    end
  end

  -- Fading motion history trail (vertical axis inverted: braking = up, accel = down)
  local hist = VBOX.gHistory or {}
  for idx = #hist, 2, -1 do
    local pA, pB = hist[idx], hist[idx - 1]
    local frac = 1.0 - (idx / (#hist + 1))
    local ax1 = cx + clamp(pA.lat / maxG, -1, 1) * (r - 3)
    local ay1 = cy - clamp(pA.long / maxG, -1, 1) * (r - 3)
    local ax2 = cx + clamp(pB.lat / maxG, -1, 1) * (r - 3)
    local ay2 = cy - clamp(pB.long / maxG, -1, 1) * (r - 3)
    ui.drawLine(vec2(ax1, ay1), vec2(ax2, ay2), rgbm(0.96, 0.22, 0.22, frac * 0.45), 1.4 + frac * 1.2)
  end

  -- Live G-Force glowing ball
  local bx = cx + clamp(VBOX.latG / maxG, -1, 1) * (r - 3)
  local by = cy - clamp(VBOX.longG / maxG, -1, 1) * (r - 3)
  ui.drawCircleFilled(vec2(bx, by), 6.2, rgbm(0.98, 0.18, 0.18, 0.30), 12)
  ui.drawCircleFilled(vec2(bx, by), 3.8, rgbm(0.98, 0.22, 0.22, 1.0), 12)
end

function VBOX.drawTrackZone(x0, y0, w, h, car, focusIdx)
  local topPad = 14
  local botReserve = 28
  local mapX = x0 + 10
  local mapY = y0 + topPad
  local mapW = math.max(40, w - 20)
  local mapH = math.max(36, h - topPad - botReserve)
  local pts = VBOX.mapPts

  if #pts >= 8 then
    local segCount = VBOX.mapIsLoop and #pts or (#pts - 1)

    -- Pass 1: Subtle offset drop shadow so the line stays readable over snow/sky
    for i = 1, segCount do
      local a = pts[i]
      local b = pts[(i % #pts) + 1]
      local p1 = VBOX.projectMapPt(a.x, a.z, mapX, mapY, mapW, mapH)
      local p2 = VBOX.projectMapPt(b.x, b.z, mapX, mapY, mapW, mapH)
      ui.drawLine(vec2(p1.x + 1.5, p1.y + 1.5), vec2(p2.x + 1.5, p2.y + 1.5), rgbm(0.0, 0.0, 0.0, 0.42), 2.5)
    end

    -- Pass 2: Crisp racing line
    for i = 1, segCount do
      local a = pts[i]
      local b = pts[(i % #pts) + 1]
      local p1 = VBOX.projectMapPt(a.x, a.z, mapX, mapY, mapW, mapH)
      local p2 = VBOX.projectMapPt(b.x, b.z, mapX, mapY, mapW, mapH)
      ui.drawLine(p1, p2, rgbm(0.93, 0.95, 0.98, 0.88), 1.7)
    end

    -- Subtle 25% / 50% / 75% stage ticks on open point-to-point rally/touge stages
    if not VBOX.mapIsLoop and #pts >= 20 then
      for _, frac in ipairs({ 0.25, 0.50, 0.75 }) do
        local idx = clamp(math.floor(#pts * frac + 0.5), 2, #pts - 1)
        local pPrev, pCur, pNext = pts[idx - 1], pts[idx], pts[idx + 1]
        local cPt = VBOX.projectMapPt(pCur.x, pCur.z, mapX, mapY, mapW, mapH)
        local pA = VBOX.projectMapPt(pPrev.x, pPrev.z, mapX, mapY, mapW, mapH)
        local pB = VBOX.projectMapPt(pNext.x, pNext.z, mapX, mapY, mapW, mapH)
        local dx, dy = pB.x - pA.x, pB.y - pA.y
        local len = math.sqrt(dx * dx + dy * dy)
        if len > 0.001 then
          local nx, ny = -dy / len, dx / len
          ui.drawLine(vec2(cPt.x - nx * 3.2, cPt.y - ny * 3.2), vec2(cPt.x + nx * 3.2, cPt.y + ny * 3.2), rgbm(0.78, 0.82, 0.90, 0.30), 1.1)
        end
      end
    end

    -- Perpendicular Checkered Finish Bar
    local function drawCheckeredLine(pPrev, pEnd)
      local dx, dy = pEnd.x - pPrev.x, pEnd.y - pPrev.y
      local len = math.sqrt(dx * dx + dy * dy)
      local nx, ny = (len > 0.001) and (-dy / len) or 0, (len > 0.001) and (dx / len) or 1
      local tx, ty = (len > 0.001) and (dx / len) or 1, (len > 0.001) and (dy / len) or 0
      local halfSpan, segs = 6.0, 4
      for r = 0, 1 do
        local offT = (r - 0.5) * 2.3
        for s = 0, segs - 1 do
          local f0 = -halfSpan + (s / segs) * (halfSpan * 2)
          local f1 = -halfSpan + ((s + 1) / segs) * (halfSpan * 2)
          local isWhite = ((r + s) % 2 == 0)
          ui.drawLine(
            vec2(pEnd.x + nx * f0 + tx * offT, pEnd.y + ny * f0 + ty * offT),
            vec2(pEnd.x + nx * f1 + tx * offT, pEnd.y + ny * f1 + ty * offT),
            isWhite and rgbm(0.98, 0.99, 1.0, 0.95) or rgbm(0.08, 0.09, 0.11, 0.95),
            2.3
          )
        end
      end
    end

    if not VBOX.mapIsLoop then
      local pStart = VBOX.projectMapPt(pts[1].x, pts[1].z, mapX, mapY, mapW, mapH)
      local pPreFin = VBOX.projectMapPt(pts[#pts - 1].x, pts[#pts - 1].z, mapX, mapY, mapW, mapH)
      local pFin = VBOX.projectMapPt(pts[#pts].x, pts[#pts].z, mapX, mapY, mapW, mapH)
      ui.drawCircleFilled(pStart, 2.8, rgbm(0.24, 0.90, 0.46, 0.90), 10)
      drawCheckeredLine(pPreFin, pFin)
    else
      local p0 = VBOX.projectMapPt(pts[1].x, pts[1].z, mapX, mapY, mapW, mapH)
      local p1 = VBOX.projectMapPt(pts[2].x, pts[2].z, mapX, mapY, mapW, mapH)
      drawCheckeredLine(p1, p0)
    end

    -- Rivals & Proximity Battle Highlight (< 120m warm amber, < 45m overtake pulse)
    local sim = ac.getSim()
    local myPos = car and car.position or nil
    for i = 0, ((sim and sim.carsCount) or 1) - 1 do
      local oc = ac.getCar(i)
      if oc and oc.position and i ~= focusIdx and not (oc.isInPit or oc.isInPitlane) then
        local rp = VBOX.projectMapPt(oc.position.x, oc.position.z, mapX, mapY, mapW, mapH)
        local distSq = 999999
        if myPos then
          local dx, dy, dz = oc.position.x - myPos.x, oc.position.y - myPos.y, oc.position.z - myPos.z
          distSq = dx * dx + dy * dy + dz * dz
        end
        if distSq <= 2025.0 then -- Within 45m: active overtake/battle
          ui.drawCircleFilled(rp, 5.2, rgbm(1.0, 0.68, 0.14, 0.28), 10)
          ui.drawCircleFilled(rp, 3.0, rgbm(1.0, 0.74, 0.18, 0.96), 10)
        elseif distSq <= 14400.0 then -- Within 120m: battle range
          ui.drawCircleFilled(rp, 2.7, rgbm(1.0, 0.66, 0.18, 0.85), 10)
        else
          ui.drawCircleFilled(rp, 2.1, rgbm(0.65, 0.72, 0.85, 0.45), 8)
        end
      end
    end

    -- Pure 90s Hot Version ~7fps Slow Red Pulse (Focused Car)
    if car and car.position then
      local mp = VBOX.projectMapPt(car.position.x, car.position.z, mapX, mapY, mapW, mapH)
      local qTime = math.floor((VBOX.pulseClock or 0) * 7.0) / 7.0
      local wave = 0.5 + 0.5 * math.sin(qTime * 2.6)
      local haloR = 5.2 + wave * 2.6
      local haloA = 0.16 + wave * 0.24
      ui.drawCircleFilled(mp, haloR, rgbm(0.98, 0.14, 0.14, haloA), 12)
      ui.drawCircleFilled(mp, 3.4, rgbm(0.98, 0.18 + wave * 0.10, 0.18, 0.92 + wave * 0.08), 12)
    end
  end

  -- Subtle Top-Left Progress / Lap Micro-Stamp
  ui.pushFont(ui.Font.Small)
  local microTxt = VBOX.mapIsLoop
    and string.format("LAP %d", math.max(1, ((car and car.lapCount) or 0) + 1))
    or string.format("%d%%", math.floor(clamp((car and car.splinePosition or 0) * 100, 0, 100) + 0.5))
  ui.setCursor(vec2(x0 + 10, y0 + 2))
  ui.textColored(microTxt, rgbm(0.74, 0.78, 0.86, 0.58))
  ui.popFont()

  -- Bottom-Left Broadcast Watermark (padded safely inside panel & clear of map box)
  local safeLogo = VBOX.sanitizeImgurUrl(VBOX.dbworksLogoUrl)
  local logoDrawn = false
  if safeLogo and ui.drawImage and ui.isImageReady then
    local isRdy = false
    pcall(function() isRdy = ui.isImageReady(safeLogo) end)
    if isRdy then
      local aspect = 1.56
      pcall(function()
        if ui.imageSize then
          local sz = ui.imageSize(safeLogo)
          if sz and sz.x and sz.y and sz.y > 0 then aspect = sz.x / sz.y end
        end
      end)
      local lh = 20
      local lw = math.floor(lh * aspect + 0.5)
      local lx = x0 + 12
      local ly = y0 + h - lh - 6
      pcall(function()
        ui.drawImage(safeLogo, vec2(lx, ly), vec2(lx + lw, ly + lh))
        logoDrawn = true
      end)
    end
  end

  if not logoDrawn then
    ui.pushFont(ui.Font.Small)
    ui.setCursor(vec2(x0 + 12, y0 + h - 18))
    ui.textColored("DBWorks", rgbm(0.72, 0.76, 0.84, 0.45))
    ui.popFont()
  end
end

function VBOX.resolveCarScale(car, isMph)
  if car and not VBOX.carMaxResolved then
    local spd = car.speedKmh or 0
    local rpm = car.rpm or 0
    local lim = (car.rpmLimiter and car.rpmLimiter > 1000) and car.rpmLimiter or 0
    local gear = car.gear or 0
    if gear >= 5 and rpm > 1800 and lim > rpm and spd > 40 then
      local redlineTop = spd * (lim / rpm)
      if redlineTop > VBOX.carMaxKmh and redlineTop < 420 then
        VBOX.carMaxKmh = redlineTop
      end
    end
    if spd > VBOX.carMaxKmh * 0.88 then
      VBOX.carMaxKmh = math.min(420, spd * 1.15)
    end
  end
  local targetMax = isMph and (VBOX.carMaxKmh * 0.621371) or VBOX.carMaxKmh
  local rounded = math.ceil(targetMax / 20) * 20
  return clamp(rounded, isMph and 120 or 160, isMph and 260 or 400)
end

function VBOX.drawVboxLogo(cx, yTop)
  ui.pushFont(ui.Font.Small)
  local rTxt = "RACELOGIC"
  local rM = ui.measureText(rTxt)
  ui.setCursor(vec2(cx - math.floor(rM.x * 0.5), yTop))
  ui.textColored(rTxt, rgbm(0.76, 0.80, 0.86, 0.88))

  local bxW, bxH = 54, 13
  local bxX, bxY = cx - math.floor(bxW * 0.5), yTop + rM.y
  ui.drawRectFilled(vec2(bxX, bxY), vec2(bxX + bxW, bxY + bxH), rgbm(0.88, 0.16, 0.18, 0.92), 1)
  ui.drawLine(vec2(bxX - 8, bxY + 6), vec2(bxX - 2, bxY + 6), rgbm(0.88, 0.16, 0.18, 0.85), 1.4)
  ui.drawLine(vec2(bxX + bxW + 2, bxY + 6), vec2(bxX + bxW + 8, bxY + 6), rgbm(0.88, 0.16, 0.18, 0.85), 1.4)
  local vTxt = "VBOX"
  local vM = ui.measureText(vTxt)
  ui.setCursor(vec2(cx - math.floor(vM.x * 0.5), bxY - 1))
  ui.textColored(vTxt, rgbm(0.98, 0.99, 1.0, 1.0))
  ui.popFont()
end

function VBOX.drawAnalogSpeedo(cx, cy, radius, speedVal, maxScale, unitLbl, illumAlpha)
  local ia = clamp(illumAlpha or 0, 0, 1)
  local mScale = math.max(100, maxScale or 220)
  local rawSpd = clamp(speedVal or 0, 0, mScale * 1.03)
  local dispNeedle = clamp(VBOX.needleSpd or 0, 0, mScale * 1.03)
  local a0, aSpan = math.rad(145), math.rad(250)
  local needleAng = a0 + aSpan * (dispNeedle / mScale)
  local isKmh = (unitLbl == "KM/H")

  -- Subtle fine inner track hairline (no outer shell)
  local rTrack = radius - 8
  local arcSegs = 36
  for s = 0, arcSegs - 1 do
    local pA = a0 + aSpan * (s / arcSegs)
    local pB = a0 + aSpan * ((s + 1) / arcSegs)
    ui.drawLine(
      vec2(cx + math.cos(pA) * rTrack, cy + math.sin(pA) * rTrack),
      vec2(cx + math.cos(pB) * rTrack, cy + math.sin(pB) * rTrack),
      rgbm(1.0, 1.0 - 0.30 * ia, 1.0 - 0.75 * ia, 0.16 + 0.14 * ia), 1.0
    )
  end

  -- Graduated major, minor & micro-ticks with spatial tungsten bulb falloff (exact 0..mScale division)
  local stepVal = (mScale <= 260) and 20 or ((mScale % 40 == 0) and 40 or ((mScale % 30 == 0) and 30 or 20))
  local totalSteps = math.floor(mScale / stepVal)
  local subDiv = (stepVal == 30) and 3 or 4
  ui.pushFont(ui.Font.Small)
  for i = 0, totalSteps * subDiv do
    local tFrac = i / (totalSteps * subDiv)
    local ang = a0 + aSpan * tFrac
    local cosA, sinA = math.cos(ang), math.sin(ang)
    local valAtTick = tFrac * mScale

    -- Subtle dual-bulb light-guide variance (10 o'clock & 2 o'clock peaks, gentle edge falloff)
    local bulb1 = math.cos(ang - math.rad(215))
    local bulb2 = math.cos(ang - math.rad(325))
    local bulbGain = 0.86 + 0.22 * math.max(0, math.max(bulb1, bulb2))
    local lum = clamp(1.0 - ia + ia * bulbGain, 0.78, 1.08)

    local isMajor = (i % subDiv == 0)
    local isMid = (not isMajor) and (i % 2 == 0)
    local isLegalMark = isKmh and (math.abs(valAtTick - 50) < 0.5 or math.abs(valAtTick - 90) < 0.5 or math.abs(valAtTick - 130) < 0.5)

    local rOut = radius - 1
    local rIn = rOut - (isMajor and 7.5 or (isMid and 5.0 or 2.8))
    local p1 = vec2(cx + cosA * rIn, cy + sinA * rIn)
    local p2 = vec2(cx + cosA * rOut, cy + sinA * rOut)

    local inkCol = isLegalMark
      and rgbm(0.98, 0.24, 0.20, 0.92)
      or rgbm(clamp(lum, 0, 1), clamp((1.0 - 0.30 * ia) * lum, 0, 1), clamp((1.0 - 0.76 * ia) * lum, 0, 1), isMajor and 0.95 or (isMid and 0.56 or 0.32))

    if ia > 0.03 and (isMajor or isMid) then
      local gA = (isMajor and 0.22 or 0.10) * ia * bulbGain
      ui.drawLine(p1, p2, isLegalMark and rgbm(1.0, 0.18, 0.12, gA) or rgbm(1.0, 0.46, 0.08, gA), isMajor and 3.2 or 2.0)
    end
    ui.drawLine(p1, p2, inkCol, isMajor and 1.5 or (isMid and 1.0 or 0.75))

    if isMajor and radius >= 46 then
      local numStr = tostring(math.floor(valAtTick + 0.5))
      local nM = ui.measureText(numStr)
      local rNum = rIn - 10
      local nx = cx + cosA * rNum - nM.x * 0.5
      local ny = cy + sinA * rNum - nM.y * 0.5

      -- Subtle red light-pipe reflection onto numeral when needle sweeps over it
      local angDist = math.abs(ang - needleAng)
      local needleBleed = clamp(1.0 - (angDist / 0.26), 0, 1) * (0.35 + 0.65 * ia)

      if ia > 0.03 then
        ui.drawCircleFilled(vec2(cx + cosA * rNum, cy + sinA * rNum), 7.0, rgbm(1.0, 0.42, 0.06, 0.08 * ia * bulbGain), 12)
      end
      local finalNumCol = rgbm(
        inkCol.r,
        inkCol.g * (1.0 - 0.38 * needleBleed),
        inkCol.b * (1.0 - 0.55 * needleBleed),
        inkCol.mult
      )
      ui.setCursor(vec2(nx, ny))
      ui.textColored(numStr, finalNumCol)
    end
  end
  ui.popFont()

  -- Digital speed readout + clickable KM/H / MPH unit toggle
  ui.pushFont(ui.Font.Title)
  local spdStr = tostring(math.floor(rawSpd + 0.5))
  local sM = ui.measureText(spdStr)
  local digCol = (ia > 0.15) and rgbm(1.00, 0.38, 0.14, 1.0) or rgbm(0.96, 0.97, 0.99, 0.96)
  ui.setCursor(vec2(cx - sM.x * 0.5, cy + radius * 0.18))
  ui.textColored(spdStr, digCol)
  ui.popFont()

  ui.pushFont(ui.Font.Small)
  local uStr = unitLbl or "KM/H"
  local uM = ui.measureText(uStr)
  local ux, uy = cx - uM.x * 0.5, cy + radius * 0.18 + sM.y - 3
  ui.setCursor(vec2(ux, uy))
  ui.textColored(uStr, rgbm(1.0, 1.0 - 0.34 * ia, 1.0 - 0.78 * ia, 0.52))
  local unitClicked = isHov(ux - 4, uy - 2, uM.x + 8, uM.y + 4) and ui.mouseClicked(ui.MouseButton.Left)
  ui.popFont()

  -- 4-Pass Translucent Red Acrylic Light-Piped Needle + Parallax Drop Shadow
  local cosN, sinN = math.cos(needleAng), math.sin(needleAng)
  local perpX, perpY = -sinN, cosN
  local tip = vec2(cx + cosN * (radius - 3), cy + sinN * (radius - 3))
  local tail = vec2(cx - cosN * (radius * 0.18), cy - sinN * (radius * 0.18))

  -- Parallax shadow cast onto faceplate 2.5px below pointer
  ui.drawLine(vec2(tail.x + 1.5, tail.y + 2.5), vec2(tip.x + 1.5, tip.y + 2.5), rgbm(0.0, 0.0, 0.0, 0.32), 2.4)

  if ia > 0.02 then
    ui.drawLine(tail, tip, rgbm(1.00, 0.14, 0.06, 0.24 * ia), 5.5)
  end
  ui.pathClear()
  ui.pathLineTo(vec2(tail.x + perpX * 2.1, tail.y + perpY * 2.1))
  ui.pathLineTo(vec2(tip.x + perpX * 0.45, tip.y + perpY * 0.45))
  ui.pathLineTo(vec2(tip.x - perpX * 0.45, tip.y - perpY * 0.45))
  ui.pathLineTo(vec2(tail.x - perpX * 2.1, tail.y - perpY * 2.1))
  ui.pathFillConvex(rgbm(0.96, 0.14, 0.12, 0.80 + 0.12 * ia))
  ui.drawLine(vec2(cx, cy), tip, rgbm(1.00, 0.48 + 0.18 * ia, 0.26, 0.96), 1.1)

  if ia > 0.02 then
    ui.drawCircleFilled(vec2(cx, cy), 8.0, rgbm(1.00, 0.34, 0.10, 0.36 * ia), 14)
  end
  ui.drawCircleFilled(vec2(cx, cy), 4.8, rgbm(0.05, 0.05, 0.07, 0.98), 14)
  ui.drawCircle(vec2(cx, cy), 4.8, rgbm(0.50, 0.54, 0.60, 0.65), 14, 1.0)

  return unitClicked
end

function VBOX.drawUI()
  local activeSpec = VBOX.forcePreview or (VBOX.isSpectating() and vboxStore.vboxVisible ~= false)
  if not activeSpec then return end
  local fIdx = VBOX.getFocusedIdx()
  local car = ac.getCar(fIdx) or ac.getCar(0)
  if not car then return end

  local win = ui.windowSize()
  local screenW = (win and win.x and win.x > 400) and win.x or 1920
  local screenH = (win and win.y and win.y > 300) and win.y or 1080
  local mp = ui.mousePos()

  -- Top-Left Borderless Smoky Stacked TIME Overlay (draggable)
  local tw, th = 176, 82
  local tx = clamp((vboxStore.timeX and vboxStore.timeX >= 8) and vboxStore.timeX or 24, 8, screenW - tw - 8)
  local ty = clamp((vboxStore.timeY and vboxStore.timeY >= 8) and vboxStore.timeY or 112, 8, screenH - th - 8)
  if isHov(tx, ty, tw, th) and ui.mouseClicked(ui.MouseButton.Left) then
    VBOX.timeDragging, VBOX.timeDragOffset = true, mp - vec2(tx, ty)
  end
  if VBOX.timeDragging then
    if ui.mouseDown(ui.MouseButton.Left) then
      tx = clamp(mp.x - VBOX.timeDragOffset.x, 8, screenW - tw - 8)
      ty = clamp(mp.y - VBOX.timeDragOffset.y, 8, screenH - th - 8)
      vboxStore.timeX, vboxStore.timeY = tx, ty
    else VBOX.timeDragging = false end
  end

  ui.drawRectFilled(vec2(tx, ty), vec2(tx + tw, ty + th), rgbm(0.03, 0.04, 0.06, 0.74), 2)
  ui.pushFont(ui.Font.Small)
  ui.setCursor(vec2(tx + 12, ty + 6))
  ui.textColored("TIME", rgbm(0.95, 0.22, 0.22, 1.0))
  ui.popFont()

  local liveMs = VBOX.active and (VBOX.runElapsed * 1000) or (VBOX.lastRunMs or 0)
  local mainStr = VBOX.midRun and "MID-RUN" or formatTimer(liveMs)
  ui.pushFont(ui.Font.Title)
  ui.setCursor(vec2(tx + 12, ty + 22))
  ui.textColored(mainStr, VBOX.midRun and rgbm(1.0, 0.72, 0.22, 1.0) or rgbm(0.96, 0.97, 0.99, 1.0))
  local refMs = (car and car.previousLapTimeMs) or 0
  local subStr = (VBOX.splitFlashTimer > 0 and VBOX.splitFlashText ~= "") and VBOX.splitFlashText or ((refMs > 0) and formatTimer(refMs) or "00:00.0")
  local subCol = (VBOX.splitFlashTimer > 0 and VBOX.splitFlashCol) and VBOX.splitFlashCol or rgbm(0.84, 0.86, 0.90, 0.90)
  ui.setCursor(vec2(tx + 12, ty + 49))
  ui.textColored(subStr, subCol)
  ui.popFont()

  -- Lower-Third Borderless Smoky Telemetry Overlay
  local minW, minH = 560, 156
  local maxW, maxH = math.min(1360, screenW - 40), 240
  local bw = clamp((vboxStore.vboxW and vboxStore.vboxW >= minW) and vboxStore.vboxW or 960, minW, maxW)
  local bh = clamp((vboxStore.vboxH and vboxStore.vboxH >= minH) and vboxStore.vboxH or 178, minH, maxH)
  local bx = (vboxStore.vboxX and vboxStore.vboxX >= 8 and vboxStore.vboxX <= (screenW - bw - 8)) and vboxStore.vboxX or math.floor((screenW - bw) * 0.5)
  local by = (vboxStore.vboxY and vboxStore.vboxY >= 24 and vboxStore.vboxY <= (screenH - bh - 8)) and vboxStore.vboxY or math.floor(screenH - bh - 34)

  local hdrH = 22
  local hovered = isHov(bx - 4, by - 4, bw + 8, bh + 8) or VBOX.dragging or VBOX.resizing
  VBOX.chromeAlpha = VBOX.chromeAlpha + ((hovered and 1.0 or 0.0) - VBOX.chromeAlpha) * 0.22

  if isHov(bx + bw - 18, by + bh - 18, 18, 18) and ui.mouseClicked(ui.MouseButton.Left) then
    VBOX.resizing, VBOX.resizeStartMouse, VBOX.resizeStartSize = true, mp, vec2(bw, bh)
  end
  if VBOX.resizing then
    if ui.mouseDown(ui.MouseButton.Left) then
      local d = mp - VBOX.resizeStartMouse
      bw, bh = clamp(VBOX.resizeStartSize.x + d.x, minW, maxW), clamp(VBOX.resizeStartSize.y + d.y, minH, maxH)
      vboxStore.vboxW, vboxStore.vboxH = bw, bh
    else VBOX.resizing = false end
  end

  if not VBOX.resizing and not VBOX.timeDragging and isHov(bx, by, bw - 28, hdrH) and ui.mouseClicked(ui.MouseButton.Left) then
    VBOX.dragging, VBOX.dragOffset = true, mp - vec2(bx, by)
  end
  if VBOX.dragging then
    if ui.mouseDown(ui.MouseButton.Left) then
      bx, by = clamp(mp.x - VBOX.dragOffset.x, 8, screenW - bw - 8), clamp(mp.y - VBOX.dragOffset.y, 24, screenH - bh - 8)
      vboxStore.vboxX, vboxStore.vboxY = bx, by
    else VBOX.dragging = false end
  end

  -- Pure borderless smoky screen tint (zero borders, zero highlight bars)
  ui.drawRectFilled(vec2(bx, by), vec2(bx + bw, by + bh), rgbm(0.03, 0.04, 0.06, 0.74), 2)

  local dName = (ac.getDriverName and ac.getDriverName(fIdx)) or ""
  if dName == "" then dName = VBOX.forcePreview and "PREVIEW MODE" or "SPECTATOR" end
  local cName = (ac.getCarName and ac.getCarName(fIdx)) or ((ac.getCarID and ac.getCarID(fIdx)) or "")
  ui.drawCircleFilled(vec2(bx + 12, by + math.floor(hdrH * 0.5)), 3.0, rgbm(0.95, 0.20, 0.20, 0.95), 10)
  ui.pushFont(ui.Font.Small)
  ui.setCursor(vec2(bx + 21, by + 4))
  ui.textColored(string.upper(dName), rgbm(0.96, 0.97, 0.99, 0.96))
  if cName ~= "" then
    ui.setCursor(vec2(bx + 27 + ui.measureText(string.upper(dName)).x, by + 4))
    ui.textColored("//  " .. cName, rgbm(0.68, 0.72, 0.80, 0.80))
  end
  if VBOX.chromeAlpha > 0.04 then
    local cx, cy, cw, ch = bx + bw - 22, by + 2, 18, 18
    local xHov = isHov(cx, cy, cw, ch)
    ui.drawRectFilled(vec2(cx, cy), vec2(cx + cw, cy + ch), rgbm(0.90, 0.18, 0.20, (xHov and 0.85 or 0.35) * VBOX.chromeAlpha), 2)
    local xm = ui.measureText("X")
    ui.setCursor(vec2(cx + math.floor((cw - xm.x) * 0.5), cy + math.floor((ch - xm.y) * 0.5)))
    ui.textColored("X", rgbm(1, 1, 1, VBOX.chromeAlpha))
    if xHov and ui.mouseClicked(ui.MouseButton.Left) then
      if VBOX.forcePreview then VBOX.forcePreview = false else vboxStore.vboxVisible = false end
    end
  end
  ui.popFont()

  local bodyY, bodyH = by + hdrH + 2, bh - hdrH - 4
  local showGForce = (bw >= 620)
  local z1W = showGForce and math.floor(bw * 0.24) or math.floor(bw * 0.30)
  local z2W = showGForce and math.floor(bw * 0.21) or 0
  local z3W = showGForce and math.floor(bw * 0.27) or math.floor(bw * 0.34)
  local z4W = bw - z1W - z2W - z3W
  local divCol = rgbm(1.0, 1.0, 1.0, 0.08)

  VBOX.drawTrackZone(bx, bodyY, z1W, bodyH, car, fIdx)
  ui.drawLine(vec2(bx + z1W, bodyY + 8), vec2(bx + z1W, bodyY + bodyH - 8), divCol, 1.0)
  if showGForce then
    VBOX.drawGForceZone(bx + z1W, bodyY, z2W, bodyH)
    ui.drawLine(vec2(bx + z1W + z2W, bodyY + 8), vec2(bx + z1W + z2W, bodyY + bodyH - 8), divCol, 1.0)
  end
  VBOX.drawInputsZone(bx + z1W + z2W, bodyY, z3W, bodyH, car)
  ui.drawLine(vec2(bx + z1W + z2W + z3W, bodyY + 8), vec2(bx + z1W + z2W + z3W, bodyY + bodyH - 8), divCol, 1.0)

  local z4X = bx + z1W + z2W + z3W
  local isMph = vboxStore.vboxMph and true or false
  local spdKmh = (car and car.speedKmh) or 0
  local dispSpd = isMph and (spdKmh * 0.621371) or spdKmh
  local maxScale = VBOX.resolveCarScale(car, isMph)
  local logoH = 26
  local dialAvailH = bodyH - logoH - 4
  local rad = clamp(math.min(math.floor(z4W * 0.42), math.floor(dialAvailH * 0.58)), 42, 74)
  local dialCx = z4X + math.floor(z4W * 0.5)
  local dialCy = bodyY + rad + 4
  if VBOX.drawAnalogSpeedo(dialCx, dialCy, rad, dispSpd, maxScale, isMph and "MPH" or "KM/H", VBOX.illumAlpha) then
    vboxStore.vboxMph = not isMph
  end
  VBOX.drawVboxLogo(dialCx, bodyY + bodyH - logoH)

  if VBOX.chromeAlpha > 0.04 then
    local gCol = rgbm(0.82, 0.86, 0.94, 0.65 * VBOX.chromeAlpha)
    ui.drawLine(vec2(bx + bw - 11, by + bh - 3), vec2(bx + bw - 3, by + bh - 11), gCol, 1.2)
    ui.drawLine(vec2(bx + bw - 6, by + bh - 3), vec2(bx + bw - 3, by + bh - 6), gCol, 1.2)
  end
end

function VBOX.onChat(msg)
  local trimmed = string.gsub(msg or "", "^%s*(.-)%s*$", "%1")
  if string.sub(trimmed, 1, 9) == "[HUD]CARS" then
    local body = string.match(trimmed, "^%[HUD%]CARS|(.+)$")
    if body then
      for tok in string.gmatch(body, "([^,]+)") do
        local _, mod, _, vm = string.match(tok, "^([%w][%w]):([^:]+):([^:]*):(%d+)")
        local numMax = tonumber(vm)
        if mod and numMax and numMax >= 120 and numMax <= 450 then
          local low = string.lower(mod)
          -- Prefer local ui_car.json if server only had default 240 fallback
          local localMax = (numMax == 240) and VBOX.readLocalCarVMax(mod) or nil
          VBOX.carMaxByModel[low] = localMax or math.floor(numMax + 0.5)
        end
      end
      VBOX.lastFocusIdx = -1
    end
    return false
  end
  local clean = string.lower(trimmed)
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
