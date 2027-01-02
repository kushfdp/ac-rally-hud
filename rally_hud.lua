-- ============================================================================
-- [RACE] HUD & TELEMETRY SUITE (rally_hud.lua)
-- ============================================================================
local HUD_VERSION = "1.8.5-beta"


-- === 00. [RACE] ENGINE NAMESPACE ARCHITECTURE (v1.7.0-core) =================
local ENGINE = { version = HUD_VERSION, coreVersion = "1.7.0-core", locale = {} }
local STATE = {
  myCarIdx = 0,
  focusCarIdx = 0,
  mode = "STAGE",
  masterMode = "STAGE",
  scoring = "TIME_ASC",
  startRule = "ROLLING_OR_ARM",
  cutPolicy = "PENALTY_METER",
  splitMode = "AUTO",
  routeId = "default",
  gates = { start = 0, finish = 1.0, routes = {}, cutExp = {}, cutExp3D = {}, noCol3D = {} }
}

function ENGINE.setActiveMode(mode, scoring, startRule, cutPolicy, isMaster, splitMode)
  local m = string.upper(tostring(mode or "STAGE"))
  STATE.mode = m
  if isMaster then STATE.masterMode = m end
  if scoring and scoring ~= "" then STATE.scoring = string.upper(tostring(scoring)) end
  if startRule and startRule ~= "" then STATE.startRule = string.upper(tostring(startRule)) end
  if cutPolicy and cutPolicy ~= "" then STATE.cutPolicy = string.upper(tostring(cutPolicy)) end
  if splitMode and splitMode ~= "" then
    local upSp = string.upper(tostring(splitMode))
    STATE.splitMode = (upSp == "CP" or upSp == "SPLINE") and upSp or "AUTO"
  end
  ENGINE._modeLabelsCacheKey = nil
end

ENGINE.MODE_DICTIONARY = {
  STAGE    = { runNoun = "Stage", runsPlural = "Stages", timerTitle = "STAGE TIMER", metricLabel = "Stage Time", pbLabel = "STAGE PB", modeBadge = "STAGE" },
  CIRCUIT  = { runNoun = "Lap",   runsPlural = "Laps",   timerTitle = "LAP TIMER",   metricLabel = "Lap Time",   pbLabel = "LAP PB",   modeBadge = "CIRCUIT" },
  DRAG     = { runNoun = "Pass",  runsPlural = "Passes", timerTitle = "STRIP TIMER", metricLabel = "ET Time",    pbLabel = "STRIP PB", modeBadge = "DRAG" },
  DRIFT    = { runNoun = "Run",   runsPlural = "Runs",   timerTitle = "DRIFT TIMER", metricLabel = "Drift Run",  pbLabel = "DRIFT PB", modeBadge = "DRIFT" },
  FREEROAM = { runNoun = "Route", runsPlural = "Routes", timerTitle = "ROUTE TIMER", metricLabel = "Route Time", pbLabel = "ROUTE PB", modeBadge = "FREEROAM" }
}

function ENGINE.getModeLabels()
  local m = string.upper(tostring(STATE.mode or "STAGE"))
  if ENGINE._modeLabelsCacheKey ~= m or not ENGINE._modeLabelsCache then
    ENGINE._modeLabelsCacheKey = m
    ENGINE._modeLabelsCache = ENGINE.MODE_DICTIONARY[m] or ENGINE.MODE_DICTIONARY.STAGE
  end
  return ENGINE._modeLabelsCache
end
local NET = { transport = "chat" }
local TEL = { rules = {}, integrity = {} }
local UI = {}
local SOCIAL = {}
local APPS = {}

function STATE.getCar()
  return ac.getCar(STATE.focusCarIdx or 0)
end

function STATE.getCarId()
  return (ac.getCarID and ac.getCarID(STATE.focusCarIdx or 0)) or ""
end

function STATE.getDriverName()
  return (ac.getDriverName and ac.getDriverName(STATE.focusCarIdx or 0)) or ""
end

function STATE.isSpectating()
  if uiStore and uiStore.autoSpectator == false then return false end
  return (STATE.focusCarIdx or 0) ~= (STATE.myCarIdx or 0)
end

function STATE.syncFocusedCar()
  local sim = ac.getSim()
  local fIdx = (sim and sim.focusedCar) or 0
  if fIdx < 0 or (sim and sim.carsCount and fIdx >= sim.carsCount) then
    fIdx = 0
  end
  STATE.focusCarIdx = fIdx
  return fIdx
end
-- === 01. STATE & CONFIGURATION ==============================================
STATE.listsByRoute = {}
STATE.bucketRevsByRoute = {}
STATE.serverBucketRevsByRoute = {}
STATE.myRankByRoute = {}
STATE.refSectorsByRoute = {}
STATE.lbSyncInFlight = {}
STATE.lbSearch = { draft = "", activeQuery = "", bucket = "", routeId = "", rows = {}, total = 0, inFlight = false, sentAt = 0, showMyContext = false }

function STATE.ensureRouteStore(rId)
  local rk = (rId and rId ~= "") and rId or "default"
  if not STATE.listsByRoute[rk] then STATE.listsByRoute[rk] = { overall = {}, overall_ss = {} } end
  if not STATE.bucketRevsByRoute[rk] then STATE.bucketRevsByRoute[rk] = {} end
  if not STATE.serverBucketRevsByRoute[rk] then STATE.serverBucketRevsByRoute[rk] = {} end
  if not STATE.myRankByRoute[rk] then STATE.myRankByRoute[rk] = {} end
  if not STATE.refSectorsByRoute[rk] then STATE.refSectorsByRoute[rk] = {} end
  return STATE.listsByRoute[rk], STATE.bucketRevsByRoute[rk], STATE.serverBucketRevsByRoute[rk], STATE.myRankByRoute[rk], STATE.refSectorsByRoute[rk]
end

function STATE.setActiveRoute(rId, forceMode)
  local rk = (rId and rId ~= "") and rId or "default"
  local changed = (STATE.routeId ~= rk)
  STATE.routeId = rk
  STATE.lists, STATE.bucketRevs, STATE.serverBucketRevs, STATE.myRankByBucket, STATE.refSectorsByBucket = STATE.ensureRouteStore(rk)
  if changed then STATE.scrollY = 0 end

  local rt = STATE.gates and STATE.gates.routes and STATE.gates.routes[rk] or nil
  local canMorphMode = forceMode or (not telRec.active and not STATE.stageArmed and (STATE.holdTimer or 0) <= 0)
  if canMorphMode then
    local rtMode = rt and string.upper(rt.routeMode or "DEFAULT") or "DEFAULT"
    local targetMode = (rtMode ~= "DEFAULT") and rtMode or (STATE.masterMode or "STAGE")
    if STATE.mode ~= targetMode then
      ENGINE.setActiveMode(targetMode, nil, nil, nil, false)
    end
  end
  if changed then
    STATE.lbSearch.activeQuery = ""
    STATE.lbSearch.rows = {}
    STATE.lbSearch.showMyContext = false
    STATE.refRev = (STATE.refRev or 0) + 1
    if STATE.initialSynced and NET.requestLeaderboardBucketSync then
      local myPref = STATE.getCarBucketPrefix(STATE.getCarId and STATE.getCarId() or "")
      local myCarLow = string.lower(STATE.getCarId and STATE.getCarId() or "")
      if myPref ~= "" and not STATE.refSectorsByBucket[myCarLow] then
        NET.requestLeaderboardBucketSync(myPref, true)
      end
      if STATE.getSplitRefMode() == "overall" and not STATE.refSectorsByBucket["overall"] then
        NET.requestLeaderboardBucketSync("overall", true)
      end
    end
  end
  return changed
end

STATE.setActiveRoute("default", true)
STATE.carOrder, STATE.activeCarOrder, STATE.carLabels, STATE.carGroups = {}, {}, {}, {}
STATE.carByCid, STATE.cidByModel, STATE.carDialMax = {}, {}, {}
STATE.pendingCidLookups, STATE.requestedCidsAt = {}, {}

function STATE.resolveCarModel(token)
  if not token or token == "" or token == "00" or token == "unknown" then return "" end
  local up = string.upper(token)
  if #up == 2 and string.match(up, "^[%w][%w]$") then
    if STATE.carByCid[up] then return STATE.carByCid[up] end
    local nowT = STATE.timer or 0
    if not STATE.requestedCidsAt[up] or (nowT - STATE.requestedCidsAt[up]) > 15.0 then
      STATE.pendingCidLookups[up] = true
    end
  end
  return token
end

function STATE.getCarDialMax(token)
  local model = STATE.resolveCarModel(token)
  if model == "" then return 240 end
  return STATE.carDialMax[string.lower(model)] or 240
end

function STATE.getCarBucketPrefix(carId)
  local model = STATE.resolveCarModel(carId)
  if model == "" then return "" end
  local cid = STATE.cidByModel[string.lower(model)]
  if cid and #cid == 2 then return "car_" .. cid end
  return "car_" .. model
end

function STATE.normalizeBucketKey(bKey)
  if not bKey or bKey == "" then return bKey end
  local isSs = (string.sub(bKey, -3) == "_ss")
  local base = isSs and string.sub(bKey, 1, -4) or bKey
  if string.sub(base, 1, 4) == "car_" then
    local tok = string.sub(base, 5)
    local pref = STATE.getCarBucketPrefix(tok)
    if pref ~= "" then return pref .. (isSs and "_ss" or "") end
  end
  return bKey
end
STATE.activeTab, STATE.selectedCarId, STATE.selectedGroup, STATE.hoveredGroup = "overall", "", "", ""
STATE.carDropdownOpen, STATE.groupDropdownOpen, STATE.themeDropdownOpen, STATE.fontDropdownOpen, STATE.bootDropdownOpen = false, false, false, false, false
STATE.carInitialized, STATE.groupInitialized, STATE.standingFilter, STATE.hudVisible, STATE.initialSynced, STATE.lbReceived = false, false, false, true, false, false
STATE.activePage, STATE.activeAppletId, STATE.activeAppletTitle = "hud", nil, ""
APPS.loadedApplets = {}
APPS.appLoaderState = {
  activeBuiltin = nil,
  winOpen = false,
  winPos = vec2(564, 180),
  dragging = false,
  dragOffset = vec2(0, 0),
  treePhase = "idle",
  treeTimer = 0,
  treeDropDelay = 2.0,
  lastReactMs = nil,
  bestReactMs = nil
}

APPS.drag = {
  phase = "idle",          -- idle | callout | incoming | lineup | countdown | racing | done | canceled
  isPvp = false,
  oppPid = "",
  oppName = "",
  oppCarIdx = -1,
  timer = 0,
  dropDelay = 3.2,
  lightStage = 0,          -- 0=off, 1=RED, 2=AMBER, 3=GREEN, 4=RED_FOUL
  lastLights = nil,
  flashCount = 0,
  flashWindow = 0,
  abortBanner = nil,
  abortUntil = 0,
  my = { rt = nil, z100 = nil, t200 = nil, t400 = nil, trap = nil, startPos = nil, sent200 = false, sent400 = false, sentFinish = false },
  opp = { rt = nil, z100 = nil, t200 = nil, t400 = nil, trap = nil }
}

function APPS.drag.reset(keepBanner)
  local d = APPS.drag
  d.phase, d.isPvp, d.oppPid, d.oppName, d.oppCarIdx = "idle", false, "", "", -1
  d.timer, d.dropDelay, d.lightStage = 0, 3.2, 0
  if not keepBanner then d.abortBanner, d.abortUntil = nil, 0 end
  d.my = { rt = nil, z100 = nil, t200 = nil, t400 = nil, trap = nil, startPos = nil, sent200 = false, sent400 = false, sentFinish = false }
  d.opp = { rt = nil, z100 = nil, t200 = nil, t400 = nil, trap = nil }
end

function APPS.drag.findNearestRival(myPos, maxDistM)
  local sim = ac.getSim()
  local bestIdx, bestDist, bestName, bestPid = -1, maxDistM or 25.0, "", ""
  if not (sim and myPos) then return -1, 999, "", "" end
  for i = 1, (sim.carsCount or 1) - 1 do
    local oc = ac.getCar(i)
    local dName = string.gsub((ac.getDriverName and ac.getDriverName(i)) or "", "^%s*(.-)%s*$", "%1")
    if oc and oc.position and dName ~= "" then
      local dx, dy, dz = oc.position.x - myPos.x, oc.position.y - myPos.y, oc.position.z - myPos.z
      local dist = math.sqrt(dx * dx + dy * dy + dz * dz)
      if dist <= bestDist then
        local pid = SOCIAL.getDriverPid(dName)
        if pid ~= "" and pid ~= "0000" then
          bestIdx, bestDist, bestName, bestPid = i, dist, dName, pid
        end
      end
    end
  end
  return bestIdx, bestDist, bestName, bestPid
end

function APPS.drag.step(dt, car, inPits, inBox)
  local d = APPS.drag
  local nowT = STATE.timer or 0
  if not car or inPits then
    if d.phase ~= "idle" then d.reset(false) end
    return
  end

  local lightsOn = (car.headlightsActive and true or false)
  if d.lastLights ~= nil and lightsOn ~= d.lastLights then
    if d.flashWindow <= 0 then d.flashCount = 0 end
    d.flashCount = d.flashCount + 1
    d.flashWindow = 1.2
    if d.flashCount >= 2 then
      d.flashCount, d.flashWindow = 0, 0
      if d.phase == "incoming" and d.oppPid ~= "" then
        pfpState.queueCmd("!dragacc|" .. d.oppPid, true)
        d.phase, d.timer = "lineup", 0
      elseif d.phase == "idle" and not telRec.active and (STATE.mode == "FREEROAM" or STATE.mode == "STAGE" or STATE.mode == "DRAG") then
        local rIdx, _, rName, rPid = APPS.drag.findNearestRival(car.position, 25.0)
        if rIdx >= 0 and rPid ~= "" then
          d.reset(false)
          d.phase, d.isPvp, d.oppCarIdx, d.oppName, d.oppPid, d.timer = "callout", true, rIdx, rName, rPid, 0
        end
      end
    end
  end
  d.lastLights = lightsOn
  if d.flashWindow > 0 then d.flashWindow = math.max(0, d.flashWindow - dt) end

  local holdingHb = (((car.handbrake or 0) + 0) > 0.70) or (((car.brake or 0) + 0) > 0.70 and (car.speedKmh or 0) < 1.5)
  local spd = car.speedKmh or 0

  if d.phase == "callout" or d.phase == "incoming" then
    d.timer = d.timer + dt
    if d.timer >= 15.0 then
      d.reset(false)
      d.abortBanner, d.abortUntil = "DRAG CALLOUT EXPIRED", nowT + 4.0
    end
  elseif d.phase == "lineup" then
    d.timer = d.timer + dt
    local oc = (d.oppCarIdx >= 0) and ac.getCar(d.oppCarIdx) or nil
    if oc and oc.position and car.position then
      local dx, dz = oc.position.x - car.position.x, oc.position.z - car.position.z
      if math.sqrt(dx * dx + dz * dz) > 45.0 then
        d.reset(false)
        d.abortBanner, d.abortUntil = "DRAG RACE CANCELED — TOO FAR", nowT + 5.0
        return
      end
    end
    if d.timer >= 30.0 then
      d.reset(false)
      d.abortBanner, d.abortUntil = "DRAG LINEUP TIMED OUT", nowT + 4.0
    end
  elseif d.phase == "countdown" then
    d.timer = d.timer + dt
    if spd > 3.5 and not holdingHb then
      d.lightStage = 4
      if d.isPvp and d.oppPid ~= "" then
        pfpState.queueCmd("!dragsplit|" .. d.oppPid .. "|FOUL|0|0", true)
        d.reset(false)
        d.abortBanner, d.abortUntil = "RED LIGHT FOUL — JUMP START!", nowT + 5.0
      else
        TEL.rules.invalidateRun("DRAG RED-LIGHT FALSE START")
        d.reset(false)
      end
      return
    end
    local amberAt = math.max(0.6, d.dropDelay - 0.55)
    d.lightStage = (d.timer >= d.dropDelay) and 3 or ((d.timer >= amberAt) and 2 or 1)
    if d.lightStage == 3 then
      d.phase, d.timer = "racing", 0
      d.my.startPos = car.position and vec3(car.position.x, car.position.y, car.position.z) or nil
      if not d.isPvp then
        TEL.resetRecorder(car, true)
        telRec.reactionMs = 0
      end
    end
  elseif d.phase == "racing" then
    d.timer = d.timer + dt
    if not d.my.rt and (spd > 2.2 or not holdingHb) then
      d.my.rt = math.max(1, math.floor(d.timer * 1000 + 0.5))
      if not d.isPvp then telRec.reactionMs = d.my.rt end
      if d.isPvp and d.oppPid ~= "" then
        pfpState.queueCmd(string.format("!dragsplit|%s|RT|%d|0", d.oppPid, d.my.rt), true)
      end
    end
    if not d.my.z100 and spd >= 100.0 then
      d.my.z100 = math.floor(d.timer * 1000 + 0.5)
      if d.isPvp and d.oppPid ~= "" then
        pfpState.queueCmd(string.format("!dragsplit|%s|Z100|%d|100", d.oppPid, d.my.z100), true)
      end
    end
    if d.my.startPos and car.position then
      local dx, dz = car.position.x - d.my.startPos.x, car.position.z - d.my.startPos.z
      local dist = math.sqrt(dx * dx + dz * dz)
      if not d.my.sent200 and dist >= 200.0 then
        d.my.sent200 = true
        d.my.t200 = math.floor(d.timer * 1000 + 0.5)
        if d.isPvp and d.oppPid ~= "" then
          pfpState.queueCmd(string.format("!dragsplit|%s|200M|%d|%d", d.oppPid, d.my.t200, math.floor(spd + 0.5)), true)
        end
      end
      if not d.my.sent400 and dist >= 400.0 then
        d.my.sent400 = true
        d.my.t400 = math.floor(d.timer * 1000 + 0.5)
        d.my.trap = math.floor(spd + 0.5)
        if d.isPvp and d.oppPid ~= "" then
          pfpState.queueCmd(string.format("!dragsplit|%s|400M|%d|%d", d.oppPid, d.my.t400, d.my.trap), true)
          if not d.opp.t400 then pfpState.queueCmd("!dragwin|" .. d.oppPid, true) end
        end
        d.phase, d.timer = "done", 0
      end
    end
    if d.timer >= 35.0 then d.phase, d.timer = "done", 0 end
  elseif d.phase == "done" then
    d.timer = d.timer + dt
    if d.timer >= 10.0 then d.reset(false) end
  end
end

function APPS.drag.drawGantryStrip(x0, y0, w, t)
  local d = APPS.drag
  local h = 58
  local rad = math.max(1, (t.radius or 4) - 2)
  ui.drawRectFilled(vec2(x0, y0), vec2(x0 + w, y0 + h), t.cardBg, rad)
  ui.drawRect(vec2(x0, y0), vec2(x0 + w, y0 + h), t.accent, rad, 1.1)

  -- 3-Light Christmas Tree Gantry (RED -> AMBER -> GREEN)
  local lights = {
    { on = (d.lightStage == 1 or d.lightStage == 4), col = rgbm(0.96, 0.20, 0.20, 1.0), lbl = "RED" },
    { on = (d.lightStage == 2),                       col = rgbm(1.00, 0.68, 0.12, 1.0), lbl = "AMB" },
    { on = (d.lightStage == 3),                       col = rgbm(0.20, 0.94, 0.42, 1.0), lbl = "GRN" }
  }
  for idx, lt in ipairs(lights) do
    local cx = x0 + 22 + (idx - 1) * 28
    local cy = y0 + 22
    ui.drawCircleFilled(vec2(cx, cy), 9, lt.on and lt.col or t.btnBg, 16)
    ui.drawCircle(vec2(cx, cy), 9, lt.on and t.titleText or t.btnBorder, 16, 1.1)
  end

  ENGINE.pushFontStyle("small")
  local stTxt = (d.lightStage == 4) and "FOUL!" or ((d.lightStage == 3) and "GREEN — GO!" or ((d.lightStage == 2) and "SET..." or ((d.lightStage == 1) and "HOLD BRAKE..." or "STAGE BOX")))
  local stCol = (d.lightStage == 4) and t.gapText or ((d.lightStage == 3) and t.gainText or t.accent)
  ui.setCursor(vec2(x0 + 14, y0 + 38)); ui.textColored(stTxt, stCol)

  -- Live RT / 0-100 / Trap KPIs on Right
  local rx = x0 + 104
  local rw = w - 112
  local cW = math.floor((rw - 8) / 3)
  local kpis = {
    { k = "RT",    v = d.my.rt and (tostring(d.my.rt) .. "ms") or "--" },
    { k = "0-100", v = d.my.z100 and string.format("%.2fs", d.my.z100 / 1000) or "--" },
    { k = "TRAP",  v = (d.my.trap or math.floor(telRec.topSpeed or 0)) > 0 and (tostring(d.my.trap or math.floor(telRec.topSpeed or 0)) .. "km/h") or "--" }
  }
  for i, kp in ipairs(kpis) do
    local bx = rx + (i - 1) * (cW + 4)
    ui.drawRectFilled(vec2(bx, y0 + 6), vec2(bx + cW, y0 + h - 6), t.btnBg, 2)
    ui.setCursor(vec2(bx + 6, y0 + 9));  ui.textColored(kp.k, t.textMuted)
    ui.setCursor(vec2(bx + 6, y0 + 27)); ui.textColored(kp.v, t.titleText)
  end
  ENGINE.popFontStyle()
  return h
end

function APPS.drag.drawOverlay()
  local d = APPS.drag
  local nowT = STATE.timer or 0
  local hasBanner = (d.abortBanner ~= nil and (d.abortUntil or 0) > nowT)
  if d.phase == "idle" and not hasBanner then return end

  local t = ENGINE.getTheme()
  local vSz = ui.windowSize and ui.windowSize() or vec2(1920, 1080)
  local w = 420
  local x0 = math.floor((vSz.x - w) * 0.5)
  local y0 = 76

  if hasBanner and d.phase == "idle" then
    ENGINE.drawWinFrame(vec2(x0, y0), vec2(w, 34))
    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(x0 + 12, y0 + 9)); ui.textColored(d.abortBanner, t.gapText)
    ENGINE.popFontStyle()
    return
  end

  if d.phase == "callout" then
    local rem = math.max(0, 15.0 - d.timer)
    ENGINE.drawWinFrame(vec2(x0, y0), vec2(w, 84))
    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(x0 + 12, y0 + 8)); ui.textColored(string.format("HEADLIGHT CALLOUT -> %s (%.0fs)", string.upper(d.oppName), rem), t.accent)
    if UI.drawBtn(vec2(x0 + 12, y0 + 30), vec2(188, 24), "DRAG RACE (400m)", true, "small") then
      pfpState.queueCmd("!dragreq|" .. d.oppPid, true)
      d.phase, d.timer = "lineup", 0
    end
    UI.drawBtn(vec2(x0 + 208, y0 + 30), vec2(140, 24), "QUICK RACE [SOON]", false, "small")
    if UI.drawBtn(vec2(x0 + 354, y0 + 30), vec2(54, 24), "ESC", false, "small") then d.reset(false) end
    ui.setCursor(vec2(x0 + 12, y0 + 60)); ui.textColored("Keep within 45m while lining up.", t.textMuted)
    ENGINE.popFontStyle()
  elseif d.phase == "incoming" then
    local rem = math.max(0, 15.0 - d.timer)
    ENGINE.drawWinFrame(vec2(x0, y0), vec2(w, 68))
    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(x0 + 12, y0 + 8)); ui.textColored(string.format("STREET DRAG CHALLENGE FROM %s (%.0fs)", string.upper(d.oppName), rem), t.gold)
    if UI.drawBtn(vec2(x0 + 12, y0 + 32), vec2(250, 24), "ACCEPT (OR FLASH HEADLIGHTS 2x)", true, "small") then
      pfpState.queueCmd("!dragacc|" .. d.oppPid, true)
      d.phase, d.timer = "lineup", 0
    end
    if UI.drawBtn(vec2(x0 + 270, y0 + 32), vec2(138, 24), "DECLINE", false, "small") then d.reset(false) end
    ENGINE.popFontStyle()
  elseif d.phase == "lineup" then
    local rem = math.max(0, 30.0 - d.timer)
    ENGINE.drawWinFrame(vec2(x0, y0), vec2(w, 56))
    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(x0 + 12, y0 + 8)); ui.textColored(string.format("LINEUP VS %s — HOLD HANDBRAKE (%.0fs)", string.upper(d.oppName), rem), t.accent)
    ui.setCursor(vec2(x0 + 12, y0 + 28)); ui.textColored("Abort triggers automatically if separation exceeds 45m.", t.textMuted)
    ENGINE.popFontStyle()
  elseif d.isPvp and (d.phase == "countdown" or d.phase == "racing" or d.phase == "done") then
    -- Progressive 2-Row Rival KPI Card (YOU vs RIVAL across RT, 0-100, 200m, 400m + live GAP)
    local h = 104
    ENGINE.drawWinFrame(vec2(x0, y0), vec2(w, h))
    ENGINE.pushFontStyle("small")
    local stHdr = (d.phase == "countdown") and ((d.lightStage == 2) and "AMBER — READY!" or "RED — HOLD BRAKE!")
      or ((d.phase == "racing") and "GREEN — 400m SPRINT LIVE" or "400m SPRINT COMPLETE")
    ui.setCursor(vec2(x0 + 12, y0 + 7)); ui.textColored(stHdr, (d.lightStage == 3) and t.gainText or t.accent)

    local gapTxt = "GAP: --"
    if d.my.t400 and d.opp.t400 then gapTxt = string.format("400m GAP: %+.3fs", (d.my.t400 - d.opp.t400) / 1000)
    elseif d.my.t200 and d.opp.t200 then gapTxt = string.format("200m GAP: %+.3fs", (d.my.t200 - d.opp.t200) / 1000)
    elseif d.my.rt and d.opp.rt and d.opp.rt > 0 then gapTxt = string.format("RT GAP: %+dms", d.my.rt - d.opp.rt) end
    ui.setCursor(vec2(x0 + w - ui.measureText(gapTxt).x - 12, y0 + 7)); ui.textColored(gapTxt, t.gold)

    local cols = { "DRIVER", "RT", "0-100", "200m", "400m" }
    local cX = { x0 + 12, x0 + 126, x0 + 190, x0 + 264, x0 + 338 }
    for i, lbl in ipairs(cols) do ui.setCursor(vec2(cX[i], y0 + 27)); ui.textColored(lbl, t.textMuted) end

    local function fmtMs(v) return v and string.format("%.2fs", v / 1000) or "--" end
    local rows = {
      { name = "YOU",     rt = d.my.rt and (d.my.rt .. "ms") or "--",  z = fmtMs(d.my.z100),  m2 = fmtMs(d.my.t200),  m4 = fmtMs(d.my.t400),  col = t.accent },
      { name = d.oppName, rt = (d.opp.rt == -1) and "FOUL" or (d.opp.rt and (d.opp.rt .. "ms") or "--"), z = fmtMs(d.opp.z100), m2 = fmtMs(d.opp.t200), m4 = fmtMs(d.opp.t400), col = t.titleText }
    }
    for rIdx, r in ipairs(rows) do
      local ry = y0 + 46 + (rIdx - 1) * 24
      ui.drawRectFilled(vec2(x0 + 8, ry - 2), vec2(x0 + w - 8, ry + 18), (rIdx == 1) and t.accentSoft or t.cardBg, 2)
      local dShort = (#r.name > 13) and (string.sub(r.name, 1, 11) .. "..") or r.name
      ui.setCursor(vec2(cX[1], ry)); ui.textColored(dShort, r.col)
      ui.setCursor(vec2(cX[2], ry)); ui.textColored(r.rt, r.col)
      ui.setCursor(vec2(cX[3], ry)); ui.textColored(r.z, r.col)
      ui.setCursor(vec2(cX[4], ry)); ui.textColored(r.m2, r.col)
      ui.setCursor(vec2(cX[5], ry)); ui.textColored(r.m4, r.col)
    end
    ENGINE.popFontStyle()
  end
end
APPS.weatherForecastState = {
  lastWeatherId = -1,
  predictedId = 15,
  predictedProb = 32,
  runnerUpId = 31,
  runnerUpProb = 27,
  etaMins = 18
}
SOCIAL.selectedCarIdx = 0
SOCIAL.licWinOpen, SOCIAL.licWinPos, SOCIAL.licDragging, SOCIAL.licDragOffset = false, vec2(564, 180), false, vec2(0, 0)
SOCIAL.licCompareMode, SOCIAL.selectedLicenseProf, SOCIAL.myCachedProf, SOCIAL.licScrollY = false, nil, nil, 0
NET.profCooldown = 0
SOCIAL.profByDriver = {}
SOCIAL.allServerDrivers = {}
STATE.timer, STATE.keyCooldown, STATE.menuHoverAnim = 0, 0, 0
STATE.learnedFinishSp, STATE.lastRunTimeMs = 1.0, 0

-- Persistent UI layout & theme storage (survives hot-reloads & game restarts)
local uiStore = ac.storage({
  winX = 30, winY = 180, winW = 520, winH = 0, extraH = 0,
  telX = 564, telY = 180,
  showLiveStrip = true,
  finishSpMap = "",
  themeId = "flagship",
  fontId = "sans",
  accentIdx = 0,
  bgOpacity = 86,
  bgAlpha = 0.88,
  cornerRadius = -1,
  uiScale = 1.0,
  autoScale = false,
  timerSize = "medium",
  autoSpectator = true,
  animBoot = true,
  bootOnReopen = true,
  bootStyle = "modern",
  animButtons = true,
  animLb = true,
  animTel = true
})

function ENGINE.isBootLinkedToTheme()
  local m = string.match(uiStore.finishSpMap or "", "_bootLink=([01])")
  return m ~= "0"
end
function ENGINE.setBootLinkedToTheme(v)
  local cleaned = string.gsub(uiStore.finishSpMap or "", "_bootLink=[01];?", "")
  uiStore.finishSpMap = cleaned .. "_bootLink=" .. (v and "1" or "0") .. ";"
end

function ENGINE.isThemeFxEnabled()
  local m = string.match(uiStore.finishSpMap or "", "_themeFx=([01])")
  return m ~= "0"
end
function ENGINE.setThemeFxEnabled(v)
  local cleaned = string.gsub(uiStore.finishSpMap or "", "_themeFx=[01];?", "")
  uiStore.finishSpMap = cleaned .. "_themeFx=" .. (v and "1" or "0") .. ";"
end

function ENGINE.isFirmwareDownloaded(tid)
  if not tid or tid == "" or tid == "flagship" then return true end
  local raw = string.match(uiStore.finishSpMap or "", "_fwDl=([^;]*)") or ""
  return string.find("," .. raw .. ",", "," .. tid .. ",", 1, true) ~= nil
end

function ENGINE.markFirmwareDownloaded(tid)
  if not tid or tid == "" or ENGINE.isFirmwareDownloaded(tid) then return end
  local raw = string.match(uiStore.finishSpMap or "", "_fwDl=([^;]*)") or ""
  local cleaned = string.gsub(uiStore.finishSpMap or "", "_fwDl=[^;]*;?", "")
  local nextRaw = (raw ~= "") and (raw .. "," .. tid) or tid
  uiStore.finishSpMap = cleaned .. "_fwDl=" .. nextRaw .. ";"
end

function ENGINE.clearDownloadedFirmwares()
  uiStore.finishSpMap = string.gsub(uiStore.finishSpMap or "", "_fwDl=[^;]*;?", "")
end

function STATE.getSplitRefMode()
  local m = string.match(uiStore.finishSpMap or "", "_splitRef=([%a]+)")
  return (m == "car" or m == "overall") and m or "pb"
end

UI.splitRefMenu = { open = false, pos = vec2(0, 0), target = "hud" }

function STATE.setSplitRefMode(mode, isInspect)
  local nxt = (mode == "car" or mode == "overall") and mode or "pb"
  if isInspect then
    TEL.inspectRefMode = nxt
  else
    local cleaned = string.gsub(uiStore.finishSpMap or "", "_splitRef=[^;]*;?", "")
    uiStore.finishSpMap = cleaned .. "_splitRef=" .. nxt .. ";"
    STATE.refRev = (STATE.refRev or 0) + 1
  end
  if nxt == "overall" and STATE.initialSynced and NET.requestLeaderboardBucketSync and not STATE.refSectorsByBucket["overall"] then
    NET.requestLeaderboardBucketSync("overall", true)
  end
  return nxt
end

function UI.openSplitRefMenu(target)
  local mp = ui.mousePos()
  local vSz = ui.windowSize and ui.windowSize() or vec2(1920, 1080)
  local mW, mH = 148, 78
  UI.closeAllMenus()
  UI.splitRefMenu.open = true
  UI.splitRefMenu.target = target or "hud"
  UI.splitRefMenu.pos = vec2(
    math.max(6, math.min(vSz.x - mW - 6, math.floor(mp.x))),
    math.max(6, math.min(vSz.y - mH - 6, math.floor(mp.y)))
  )
end

function UI.drawSplitRefContextMenu()
  if not UI.splitRefMenu.open then return end
  local t = ENGINE.getTheme()
  local isInspect = (UI.splitRefMenu.target == "tel")
  local activeMode = isInspect and (TEL.inspectRefMode or "car") or STATE.getSplitRefMode()
  local mPos = UI.splitRefMenu.pos
  local mW, rowH = 148, 22
  local opts = {
    { id = "pb",      lbl = "Personal Best" },
    { id = "car",     lbl = "Car Record" },
    { id = "overall", lbl = "Overall #1" }
  }
  local mH = (#opts * rowH) + 8
  local barRad = math.max(0, t.radius - 2)
  ui.drawRectFilled(mPos, mPos + vec2(mW, mH), t.dropBg, barRad)
  ui.drawRect(mPos, mPos + vec2(mW, mH), t.dropBorder, barRad, 1.2)
  for idx, opt in ipairs(opts) do
    local isSel = (activeMode == opt.id)
    local tag = isSel and ("* " .. opt.lbl) or ("  " .. opt.lbl)
    if UI.drawBtn(vec2(mPos.x + 3, mPos.y + 4 + (idx - 1) * rowH), vec2(mW - 6, rowH - 2), tag, isSel, "small") then
      STATE.setSplitRefMode(opt.id, isInspect)
      UI.splitRefMenu.open = false
      return
    end
  end
  if ui.mouseClicked(ui.MouseButton.Left) and not UI.isHovered(mPos.x, mPos.y, mW, mH) then
    UI.splitRefMenu.open = false
  end
end

function STATE.isValidRefArray(arr)
  if type(arr) ~= "table" or #arr == 0 then return false end
  local anyPositive = false
  for i = 1, #arr do
    local v = tonumber(arr[i])
    if v == nil or v < 0 then return false end
    if v > 0 then anyPositive = true end
  end
  return anyPositive
end

function STATE.findDriverRowInBucket(bucketList, driverLow, carLow)
  if type(bucketList) ~= "table" then return nil end
  for _, row in ipairs(bucketList) do
    if string.lower(row.driver or "") == driverLow then
      if (not carLow) or carLow == "" or string.lower(row.carId or "") == carLow then
        return row
      end
    end
  end
  return nil
end

function STATE.resolveActiveCarLow(carId)
  local raw = (carId and carId ~= "") and carId
    or (STATE.getCarId and STATE.getCarId())
    or STATE.selectedCarId
    or ((ac.getCarID and ac.getCarID(0)) or "")
  return string.lower(raw or "")
end

function STATE.getLiveBenchmark(carId, modeOverride)
  local mode = modeOverride or STATE.getSplitRefMode()
  local lowCar = STATE.resolveActiveCarLow(carId)
  local ss = STATE.standingFilter and "_ss" or ""
  local rk = STATE.routeId or "default"
  local listsTbl = STATE.listsByRoute[rk] or STATE.lists or {}
  local refTbl = STATE.refSectorsByRoute[rk] or STATE.refSectorsByBucket or {}
  local carPref = (lowCar ~= "") and STATE.getCarBucketPrefix(lowCar) or ""
  local ovList = listsTbl["overall" .. ss] or listsTbl["overall"]
  local carList = (carPref ~= "") and (listsTbl[carPref .. ss] or listsTbl[carPref] or listsTbl["car_" .. lowCar .. ss] or listsTbl["car_" .. lowCar]) or nil
  local refArr, refTag, targetMs = nil, "VS MY PB", 0

  if mode == "overall" then
    refTag = "VS OV #1"
    local ovLeader = ovList and ovList[1] or nil
    if not ovLeader then
      local bestMs = nil
      for bKey, bList in pairs(listsTbl) do
        local isSs = string.sub(bKey, -3) == "_ss"
        if ((ss == "_ss") == isSs) and type(bList) == "table" and bList[1] and bList[1].time then
          local ms = STATE.parseLapTimeMs(bList[1].time)
          if ms and ms > 0 and (not bestMs or ms < bestMs) then
            bestMs, ovLeader = ms, bList[1]
          end
        end
      end
    end
    local ovCar = ovLeader and string.lower(ovLeader.carId or "") or ""
    if ovLeader and ovLeader.time then targetMs = STATE.parseLapTimeMs(ovLeader.time) or 0 end
    local cand = refTbl["overall"]
    if not STATE.isValidRefArray(cand) and ovCar ~= "" then
      cand = refTbl["car_" .. ovCar]
    end
    if STATE.isValidRefArray(cand) then refArr = cand end
  elseif mode == "car" then
    refTag = "VS CAR WR"
    local carLeader = carList and carList[1] or nil
    if carLeader and carLeader.time then targetMs = STATE.parseLapTimeMs(carLeader.time) or 0 end
    local cand = (lowCar ~= "") and refTbl["car_" .. lowCar] or nil
    if STATE.isValidRefArray(cand) then refArr = cand end
  else
    local myLow = string.lower((ac.getDriverName and ac.getDriverName(STATE.focusCarIdx or 0)) or "")
    local myRow = (myLow ~= "") and (STATE.findDriverRowInBucket(carList, myLow, nil) or STATE.findDriverRowInBucket(ovList, myLow, lowCar)) or nil
    local pbCand = (lowCar ~= "") and refTbl[lowCar] or nil
    if myRow and myRow.time then
      refTag = "VS MY PB"
      targetMs = STATE.parseLapTimeMs(myRow.time) or 0
      if STATE.isValidRefArray(pbCand) then refArr = pbCand end
    elseif STATE.isValidRefArray(pbCand) then
      refTag = "VS MY PB"
      refArr = pbCand
    else
      local carLeader = carList and carList[1] or nil
      if carLeader and carLeader.time then
        refTag = "VS CAR WR*"
        targetMs = STATE.parseLapTimeMs(carLeader.time) or 0
      end
      local fallbackCar = (lowCar ~= "") and refTbl["car_" .. lowCar] or nil
      if STATE.isValidRefArray(fallbackCar) then
        refTag = "VS CAR WR*"
        refArr = fallbackCar
      end
    end
  end

  return refArr, refTag, targetMs
end

function STATE.computeSplitDeltas(count, cumArr, refArr)
  local cells = {}
  local hasRef = STATE.isValidRefArray(refArr)
  local prevCum, refCum, lastHit = 0, 0, 0
  local targetTotalMs, lastCumDelta, hasAnyLive = 0, 0, false
  for s = 1, count do
    local cum = (cumArr and cumArr[s]) or 0
    local hit = cum > 0
    local segVal = hit and math.max(0, cum - prevCum) or 0
    if hit then
      prevCum = cum
      lastHit = s
    end
    local refSeg = (hasRef and s <= #refArr) and tonumber(refArr[s]) or nil
    if refSeg ~= nil and refSeg >= 0 then
      targetTotalMs = targetTotalMs + math.floor(refSeg * 1000 + 0.5)
      refCum = refCum + refSeg
    end
    local segDelta = (hit and refSeg ~= nil) and (segVal - refSeg) or nil
    local cumDelta = (hit and refSeg ~= nil and refCum > 0) and (cum - refCum) or nil
    if cumDelta ~= nil then
      lastCumDelta = cumDelta
      hasAnyLive = true
    end
    cells[s] = {
      hit = hit,
      cum = cum,
      segVal = segVal,
      refSeg = refSeg,
      segDelta = segDelta,
      cumDelta = cumDelta,
      isFaster = not (segDelta ~= nil and segDelta > 0.005)
    }
  end
  return {
    cells = cells,
    hasRef = hasRef,
    lastHit = lastHit,
    hasLiveDelta = (hasAnyLive and lastHit > 0),
    cumDeltaSec = lastCumDelta,
    isAhead = (lastCumDelta <= 0.005),
    targetTotalMs = targetTotalMs
  }
end

function STATE.recordCompletedRunSplits(runMs, cutPenMs)
  if (cutPenMs or 0) > 0 then return end
  local strat = STATE.resolveSplitStrategy()
  if strat.kind == "NONE" or (strat.count or 0) <= 0 then return end
  local segArr, prev = {}, 0
  for s = 1, strat.count do
    local cum = (strat.cumArr and strat.cumArr[s]) or 0
    if cum <= 0 or cum < prev then return end
    segArr[s] = cum - prev
    prev = cum
  end
  if not STATE.isValidRefArray(segArr, strat.count) then return end
  local lowCar = string.lower(STATE.getCarId())
  if lowCar == "" then return end
  local _, _, _, _, refTbl = STATE.ensureRouteStore(STATE.routeId)
  local _, _, pbTargetMs = STATE.getLiveBenchmark(lowCar, "pb", strat.count)
  if not STATE.isValidRefArray(refTbl[lowCar], strat.count) or (runMs > 0 and (pbTargetMs <= 0 or runMs <= pbTargetMs)) then
    refTbl[lowCar] = segArr
  end
  local _, _, carTargetMs = STATE.getLiveBenchmark(lowCar, "car", strat.count)
  if not STATE.isValidRefArray(refTbl["car_" .. lowCar], strat.count) or (runMs > 0 and (carTargetMs <= 0 or runMs <= carTargetMs)) then
    refTbl["car_" .. lowCar] = segArr
  end
  STATE.refRev = (STATE.refRev or 0) + 1
end


ENGINE.fwFlashState = {
  active = false,
  targetId = nil,
  isDownload = false,
  timer = 0,
  dur = 3.2,
  steps = {},
  dlStall = 0.35,
  flStall = 0.78
}


function SOCIAL.isFriendDriver(name)
  if not name or name == "" then return false end
  local safe = string.gsub(string.lower(name), "[^%w_%-]", "_")
  local raw = string.match(uiStore.finishSpMap or "", "_friends=([^;]*)") or ""
  return string.find("," .. raw .. ",", "," .. safe .. ",", 1, true) ~= nil
end

function SOCIAL.toggleFriendDriver(name)
  if not name or name == "" then return end
  local safe = string.gsub(string.lower(name), "[^%w_%-]", "_")
  local raw = string.match(uiStore.finishSpMap or "", "_friends=([^;]*)") or ""
  local list, found = {}, false
  for tok in string.gmatch(raw, "([^,]+)") do
    if tok == safe then found = true else table.insert(list, tok) end
  end
  if not found then table.insert(list, safe) end
  local cleaned = string.gsub(uiStore.finishSpMap or "", "_friends=[^;]*;?", "")
  if #list > 0 then
    uiStore.finishSpMap = cleaned .. "_friends=" .. table.concat(list, ",") .. ";"
  else
    uiStore.finishSpMap = cleaned
  end
end

local pfpState = {
  syncedToServer = false,
  editOpen = false,
  quoteDraft = "",
  zoomModalUrl = nil,
  zoomModalPos = nil,
  zoomDragging = false,
  zoomDragOffset = vec2(0, 0),
  myZoomed = false,
  rivalZoomed = false,
  myHoverAlpha = 0,
  rivalHoverAlpha = 0,
  firstReadyAt = {}
}

function SOCIAL.sanitizePfpUrl(url)
  local s = string.gsub(url or "", "^%s*(.-)%s*$", "%1")
  s = string.gsub(s, "[;|%c%s]", "")
  s = string.gsub(s, "[%?#].*$", "")
  if string.find(s, "..", 1, true) or #s < 28 or #s > 165 then return nil end
  local host, path = string.match(s, "^https?://([^/]+)(/[%w_%.%-/]+)$")
  if not host or not path then return nil end
  local lowHost = string.lower(host)
  local validHost = (lowHost == "steamcdn-a.akamaihd.net")
    or (string.match(lowHost, "^[a-z]+%.steamstatic%.com$") ~= nil)
    or (string.match(lowHost, "^[a-z]+%.[a-z]+%.steamstatic%.com$") ~= nil)
  if not validHost then return nil end
  local ext = string.match(string.lower(path), "%.([a-z]+)$")
  if ext == "jpg" or ext == "jpeg" or ext == "png" or ext == "gif" then
    return "https://" .. lowHost .. path
  end
  return nil
end

-- Purge legacy local _pfp / _phash keys now that avatars are auto-resolved from SteamID
do
  uiStore.finishSpMap = string.gsub(uiStore.finishSpMap or "", "_pfp=[^;]*;?", "")
  uiStore.finishSpMap = string.gsub(uiStore.finishSpMap or "", "_phash=[^;]*;?", "")
end

function SOCIAL.getSavedCustomQuote()
  local raw = string.match(uiStore.finishSpMap or "", "_quote=([^;]*)")
  return (raw and raw ~= "") and string.sub(raw, 1, 42) or ""
end

pfpState.SAFE_MTU, pfpState.chunkSeq, pfpState.inboundBuf = 182, 0, {}

function pfpState.djb2Hash4(str)
  local h = 5381
  for i = 1, #(str or "") do h = ((h * 33) + string.byte(str, i)) % 65536 end
  return string.format("%04X", h)
end

function pfpState.getMyPid() return string.match(uiStore.finishSpMap or "", "_pid=([%w]+)") or "" end
function pfpState.getMyEditKey() return string.match(uiStore.finishSpMap or "", "_pkey=([%w]+)") or "" end
function pfpState.getMyRev() return tonumber(string.match(uiStore.finishSpMap or "", "_prev=(%d+)")) or 0 end
function pfpState.getMySavedHash() return string.match(uiStore.finishSpMap or "", "_qhash=([%x]+)") or "" end
function SOCIAL.getSavedProfileStamp() return string.match(uiStore.finishSpMap or "", "_pstamp=(%d+)") or "00000000" end

function pfpState.setStoreKey(k, val)
  local cleaned = string.gsub(uiStore.finishSpMap or "", k .. "=[^;]*;?", "")
  uiStore.finishSpMap = (val and val ~= "") and (cleaned .. k .. "=" .. tostring(val) .. ";") or cleaned
end

function pfpState.setMyPid(pid, rev)
  if pid and #pid == 4 then pfpState.setStoreKey("_pid", string.upper(pid)) end
  if rev ~= nil then pfpState.setStoreKey("_prev", math.max(0, math.floor(tonumber(rev) or 0))) end
end
function pfpState.setMyEditKey(key) if key and #key >= 6 then pfpState.setStoreKey("_pkey", key) end end
function pfpState.setMyRev(rev) pfpState.setStoreKey("_prev", math.max(0, math.floor(tonumber(rev) or 0))) end
function pfpState.setMySavedHash(h) pfpState.setStoreKey("_qhash", h) end
function pfpState.setStamp(st) if st and st ~= "" then pfpState.setStoreKey("_pstamp", st) end end

function pfpState.saveCachedProfileEntry(pid, rev, url, quote, statsCsv, friendsCsv, rankLabel, rankColor, sigLabel, sigDesc)
  if not pid or #pid ~= 4 then return end
  pid = string.upper(pid)
  pfpState.cacheByPid = pfpState.cacheByPid or {}
  local prev = pfpState.cacheByPid[pid]
  local cleanUrl = SOCIAL.sanitizePfpUrl(url) or (prev and prev.pfpUrl) or ""
  local cleanQt = string.sub(string.gsub(quote ~= nil and quote or (prev and prev.quote) or "", "[;|~^\r\n]", ""), 1, 42)
  local cleanStats = string.gsub(statsCsv or (prev and prev.statsCsv) or "", "[;~^\r\n]", "")
  local cleanFr = string.gsub(friendsCsv or (prev and prev.friendsCsv) or "", "[;~^\r\n]", "")
  local cleanRk = string.sub(string.gsub(rankLabel or (prev and prev.rankLabel) or "", "[;|~^\r\n]", ""), 1, 20)
  local cleanCol = string.sub(string.gsub(rankColor or (prev and prev.rankColor) or "", "[;|~^\r\n]", ""), 1, 12)
  local cleanSig = string.sub(string.gsub(sigLabel or (prev and prev.sigLabel) or "", "[;|~^\r\n]", ""), 1, 24)
  local cleanDesc = string.sub(string.gsub(sigDesc or (prev and prev.sigDesc) or "", "[;|~^\r\n]", ""), 1, 72)
  local rNum = math.max(0, math.floor(tonumber(rev) or 0))
  pfpState.cacheByPid[pid] = {
    pid = pid, rev = rNum, pfpUrl = cleanUrl, quote = cleanQt, statsCsv = cleanStats, friendsCsv = cleanFr,
    rankLabel = cleanRk, rankColor = cleanCol, sigLabel = cleanSig, sigDesc = cleanDesc
  }
  local raw = string.match(uiStore.finishSpMap or "", "_pcache=([^;]*)") or ""
  local entries = { string.format("%s^%d^%s^%s^%s^%s^%s^%s^%s^%s", pid, rNum, cleanUrl, cleanQt, cleanStats, cleanFr, cleanRk, cleanCol, cleanSig, cleanDesc) }
  for item in string.gmatch(raw, "([^~]+)") do
    local ePid = string.match(item, "^([%w]+)%^")
    if ePid and string.upper(ePid) ~= pid and #entries < 128 then table.insert(entries, item) end
  end
  pfpState.setStoreKey("_pcache", table.concat(entries, "~"))
end

do
  pfpState.cacheByPid = {}
  local raw = string.match(uiStore.finishSpMap or "", "_pcache=([^;]*)") or ""
  for item in string.gmatch(raw, "([^~]+)") do
    local p = {}
    for tok in string.gmatch(item .. "^", "([^%^]*)%^") do table.insert(p, tok) end
    local ePid = p[1] or ""
    if #ePid == 4 then
      ePid = string.upper(ePid)
      pfpState.cacheByPid[ePid] = {
        pid = ePid, rev = tonumber(p[2]) or 0,
        pfpUrl = SOCIAL.sanitizePfpUrl(p[3]) or "", quote = p[4] or "",
        statsCsv = p[5] or "", friendsCsv = p[6] or "",
        rankLabel = p[7] or "", rankColor = p[8] or "",
        sigLabel = p[9] or "", sigDesc = p[10] or ""
      }
      if (p[6] or "") ~= "" then
        SOCIAL.friendsByPid = SOCIAL.friendsByPid or {}
        local fList = {}
        for fp in string.gmatch(p[6], "([^,]+)") do if #fp == 4 then table.insert(fList, string.upper(fp)) end end
        SOCIAL.friendsByPid[ePid] = fList
      end
    end
  end
end

function STATE.registerCarMeta(cid, model, grp, vMax, displayName, isActiveRoster)
  local cleanModel = string.gsub(model or "", "^%s*(.-)%s*$", "%1")
  if cleanModel == "" then return "" end
  local low = string.lower(cleanModel)
  local cleanCid = (cid and #cid == 2 and cid ~= "00") and string.upper(cid) or nil
  if cleanCid then
    STATE.carByCid[cleanCid] = cleanModel
    STATE.cidByModel[low] = cleanCid
    if STATE.pendingCidLookups then STATE.pendingCidLookups[cleanCid] = nil end
  end
  local cleanLbl = string.gsub(displayName or "", "^%s*(.-)%s*$", "%1")
  if cleanLbl ~= "" and string.lower(cleanLbl) ~= low then
    STATE.carLabels[low] = cleanLbl
  end
  local numMax = tonumber(vMax)
  if numMax and numMax >= 120 and numMax <= 450 then
    STATE.carDialMax[low] = math.floor(numMax + 0.5)
  end
  if STATE.ensureCar then
    STATE.ensureCar(cleanModel, grp, isActiveRoster)
  end
  return cleanModel
end

function STATE.saveCarRegistryCache()
  if not pfpState or not pfpState.setStoreKey then return end
  local parts = {}
  for cid, model in pairs(STATE.carByCid) do
    local low = string.lower(model)
    local grp = string.gsub(STATE.carGroups[low] or "Other", "[|^~;:]", "")
    local vm = STATE.carDialMax[low] or 240
    local lbl = string.gsub(STATE.carLabels[low] or "", "[|^~;:]", "")
    table.insert(parts, string.format("%s^%s^%s^%d^%s", cid, model, grp, vm, lbl))
    if #parts >= 256 then break end
  end
  pfpState.setStoreKey("_ccache", table.concat(parts, "~"))
end

function STATE.loadCarRegistryCache()
  local raw = string.match(uiStore.finishSpMap or "", "_ccache=([^;]*)") or ""
  for item in string.gmatch(raw, "([^~]+)") do
    local cid, model, grp, vm, lbl = string.match(item, "^([%w][%w])%^([^%^]+)%^([^%^]*)%^(%d+)%^?(.*)$")
    if cid and model then
      STATE.registerCarMeta(cid, model, grp, tonumber(vm), lbl)
      if (lbl or "") == "" and STATE.pendingCidLookups then
        STATE.pendingCidLookups[string.upper(cid)] = true
      end
    end
  end
end
STATE.loadCarRegistryCache()

function pfpState.enqueueSingleRaw(pkt, priority)
  if not pkt or pkt == "" or #pkt > pfpState.SAFE_MTU then return end
  pfpState.masterQueue = pfpState.masterQueue or {}
  for _, existing in ipairs(pfpState.masterQueue) do if existing == pkt then return end end
  if priority then table.insert(pfpState.masterQueue, 1, pkt) else table.insert(pfpState.masterQueue, pkt) end
end

function pfpState.queueCmd(pkt, priority)
  if not pkt or pkt == "" then return end
  if #pkt <= pfpState.SAFE_MTU then pfpState.enqueueSingleRaw(pkt, priority) return end
  pfpState.chunkSeq = ((pfpState.chunkSeq or 0) + 1) % 65536
  local msgId = string.format("%X", pfpState.chunkSeq)
  local maxSlice = pfpState.SAFE_MTU - (10 + #msgId)
  if maxSlice < 20 or #pkt > maxSlice * 16 then return end
  local total = math.ceil(#pkt / maxSlice)
  for idx = 1, total do
    local i = priority and (total - idx + 1) or idx
    pfpState.enqueueSingleRaw(string.format("!p|%s|%d/%d|%s", msgId, i, total, string.sub(pkt, (i - 1) * maxSlice + 1, i * maxSlice)), priority)
  end
end

function pfpState.enqueue(pkt) pfpState.queueCmd(pkt, false) end

function pfpState.canBatchCmd(cmd)
  if not cmd or string.find(cmd, ";", 1, true) then return false end
  return string.sub(cmd, 1, 10) == "!setquote|"
      or string.sub(cmd, 1, 6) == "!fadd|" or string.sub(cmd, 1, 6) == "!fdel|"
      or string.sub(cmd, 1, 11) == "!routeedit|" or string.sub(cmd, 1, 10) == "!routebox|"
      or string.sub(cmd, 1, 9) == "!routecp|" or string.sub(cmd, 1, 10) == "!routedel|"
      or string.sub(cmd, 1, 10) == "!cutexp3d|" or string.sub(cmd, 1, 9) == "!nocol3d|"
end

pfpState.mobileStore = ac.storage({
  raceMobileMyNum = "",
  raceMobileSmsSeq = 0,
  raceMobileLastSms = "",
  raceMobileAckSeq = 0,
  raceMobileLastAck = "",
  raceMobileTxSeq = 0,
  raceMobileTxCmd = ""
})
pfpState.lastSeenMobileTxSeq = pfpState.mobileStore.raceMobileTxSeq or 0

function pfpState.queueMobileTx(rawCmd)
  if type(rawCmd) ~= "string" then return end
  local trimmed = string.gsub(rawCmd, "^%s*(.-)%s*$", "%1")
  local low = string.lower(trimmed)
  if low == "!mynum" or (string.sub(low, 1, 5) == "!sms|" and #trimmed <= 190) then
    pfpState.queueCmd(trimmed, false)
  end
end

if ac.onSharedEvent then
  pcall(function()
    ac.onSharedEvent("race.mobile.tx", function(data)
      if type(data) == "table" and data.cmd then
        pfpState.queueMobileTx(data.cmd)
      end
    end)
    ac.onSharedEvent("race.engine.tx", function(data)
      if type(data) == "table" and type(data.cmd) == "string" and data.cmd ~= "" then
        pfpState.queueCmd(data.cmd, data.priority == true)
      end
    end)
  end)
end

function NET.pushMyProfileToServer(forcePush)
  local key = pfpState.getMyEditKey()
  if key == "" then pfpState.pendingProfilePush = true return end
  local qt = string.sub(string.gsub(SOCIAL.getSavedCustomQuote(), "[;|~\r\n%c]", ""), 1, 42)
  pfpState.setMySavedHash(pfpState.djb2Hash4(qt))
  if pfpState.getMyPid() ~= "" then pfpState.saveCachedProfileEntry(pfpState.getMyPid(), pfpState.getMyRev(), nil, qt) end
  if forcePush or qt ~= "" then pfpState.enqueue("!setquote|" .. key .. "|" .. qt) end
  pfpState.pushedThisSession, pfpState.pendingProfilePush = true, false
end

function SOCIAL.setSavedCustomQuote(quote)
  local cleanQt = string.sub(string.gsub(string.gsub(quote or "", "^%s*(.-)%s*$", "%1"), "[;|~\r\n%c]", ""), 1, 42)
  pfpState.setStoreKey("_quote", cleanQt)
  pfpState.setStoreKey("_pstamp", nil)
  pfpState.awaitingSaveStamp = true
  local myLow = string.lower(ac.getDriverName(0) or "")
  if myLow ~= "" then
    local existing = SOCIAL.profByDriver[myLow] or SOCIAL.buildFallbackProfile(ac.getDriverName(0) or "Driver", STATE.selectedCarId)
    existing.quote = cleanQt
    SOCIAL.profByDriver[myLow], SOCIAL.myCachedProf = existing, existing
  end
  NET.pushMyProfileToServer(true)
end

function SOCIAL.getActiveMyAvatarUrl()
  local myLow = string.lower(ac.getDriverName(0) or "")
  local memProf = myLow ~= "" and SOCIAL.profByDriver[myLow] or nil
  if memProf and memProf.pfpUrl then return SOCIAL.sanitizePfpUrl(memProf.pfpUrl) end
  local myPid = pfpState.getMyPid()
  local cached = (myPid ~= "" and pfpState.cacheByPid) and pfpState.cacheByPid[myPid] or nil
  return cached and SOCIAL.sanitizePfpUrl(cached.pfpUrl) or nil
end


function ENGINE.nextBootDuration()
  return 1.20 + math.random() * 1.80
end

local animState = {
  bootTimer = 0,
  bootDur = ENGINE.nextBootDuration(),
  bootReturnPage = nil,
  previewBootStyle = nil,
  lbReveal = 0,
  telHeight = 128,
  telAlpha = 0,
  btnHover = {}
}

-- === 01B. MODULAR THEME & TYPOGRAPHY ENGINE =================================
ENGINE.THEME_ORDER = { "flagship", "alpine", "motec", "hks", "defi", "apexi", "trip", "sony" }
ENGINE.THEMES = {
  flagship = {
    name = "[RACE] 2.0",
    winBg = rgbm(0.06, 0.07, 0.09, 0.88),
    winBorder = rgbm(0.36, 0.42, 0.52, 0.85),
    cardBg = rgbm(0.10, 0.12, 0.16, 0.90),
    rowAltBg = rgbm(1, 1, 1, 0.025),
    rowHoverBg = rgbm(0.22, 0.27, 0.36, 0.65),
    menuBg = rgbm(0.08, 0.09, 0.12, 0.98),
    accent = rgbm(1.00, 0.84, 0.25, 1.00),
    accentSoft = rgbm(1.00, 0.84, 0.25, 0.18),
    titleText = rgbm(0.96, 0.97, 0.99, 1.00),
    textPrimary = rgbm(0.93, 0.95, 0.98, 1.00),
    textMuted = rgbm(0.62, 0.67, 0.75, 0.95),
    btnBg = rgbm(0.12, 0.14, 0.19, 0.92),
    btnHover = rgbm(0.20, 0.25, 0.34, 0.96),
    btnActive = rgbm(0.25, 0.32, 0.45, 0.98),
    btnBorder = rgbm(0.30, 0.35, 0.44, 0.72),
    btnHoverBorder = rgbm(0.56, 0.64, 0.78, 0.90),
    btnActiveBorder = rgbm(0.75, 0.83, 0.98, 0.96),
    gapText = rgbm(0.95, 0.56, 0.46, 0.96),
    fastBg = rgbm(0.14, 0.42, 0.24, 0.92),
    fastText = rgbm(0.66, 1.00, 0.76, 1.00),
    slowBg = rgbm(0.48, 0.18, 0.18, 0.92),
    slowText = rgbm(1.00, 0.72, 0.70, 1.00),
    idleBoxBg = rgbm(0.14, 0.16, 0.21, 0.90),
    radius = 6, cardRadius = 4
  },
  alpine = {
    name = "ALPINE CVA",
    winBg = rgbm(0.03, 0.05, 0.10, 0.92),
    winBorder = rgbm(0.18, 0.66, 0.92, 0.88),
    cardBg = rgbm(0.05, 0.09, 0.16, 0.92),
    rowAltBg = rgbm(0.18, 0.78, 1.00, 0.03),
    rowHoverBg = rgbm(0.12, 0.30, 0.48, 0.68),
    menuBg = rgbm(0.04, 0.07, 0.13, 0.99),
    accent = rgbm(0.18, 0.78, 1.00, 1.00),
    accentSoft = rgbm(0.18, 0.78, 1.00, 0.18),
    titleText = rgbm(0.94, 0.98, 1.00, 1.00),
    textPrimary = rgbm(0.90, 0.96, 1.00, 1.00),
    textMuted = rgbm(0.54, 0.68, 0.82, 0.95),
    btnBg = rgbm(0.07, 0.12, 0.20, 0.94),
    btnHover = rgbm(0.12, 0.22, 0.36, 0.96),
    btnActive = rgbm(0.15, 0.32, 0.52, 0.98),
    btnBorder = rgbm(0.18, 0.36, 0.54, 0.78),
    btnHoverBorder = rgbm(0.32, 0.72, 0.96, 0.92),
    btnActiveBorder = rgbm(0.45, 0.86, 1.00, 0.98),
    gapText = rgbm(1.00, 0.62, 0.22, 0.96),
    fastBg = rgbm(0.10, 0.42, 0.30, 0.92),
    fastText = rgbm(0.58, 1.00, 0.82, 1.00),
    slowBg = rgbm(0.48, 0.18, 0.22, 0.92),
    slowText = rgbm(1.00, 0.72, 0.74, 1.00),
    idleBoxBg = rgbm(0.08, 0.14, 0.22, 0.92),
    radius = 3, cardRadius = 2
  },
  motec = {
    name = "MoTeC ADL",
    winBg = rgbm(0.05, 0.08, 0.03, 0.93),
    winBorder = rgbm(0.56, 0.80, 0.20, 0.88),
    cardBg = rgbm(0.07, 0.12, 0.08, 0.93),
    rowAltBg = rgbm(0.45, 0.98, 0.52, 0.03),
    rowHoverBg = rgbm(0.14, 0.32, 0.18, 0.68),
    menuBg = rgbm(0.05, 0.10, 0.06, 0.99),
    accent = rgbm(0.68, 0.94, 0.24, 1.00),
    accentSoft = rgbm(0.68, 0.94, 0.24, 0.18),
    titleText = rgbm(0.92, 1.00, 0.94, 1.00),
    textPrimary = rgbm(0.88, 0.98, 0.90, 1.00),
    textMuted = rgbm(0.52, 0.72, 0.56, 0.95),
    btnBg = rgbm(0.08, 0.15, 0.10, 0.94),
    btnHover = rgbm(0.14, 0.26, 0.17, 0.96),
    btnActive = rgbm(0.18, 0.36, 0.22, 0.98),
    btnBorder = rgbm(0.22, 0.42, 0.26, 0.78),
    btnHoverBorder = rgbm(0.40, 0.82, 0.46, 0.92),
    btnActiveBorder = rgbm(0.55, 1.00, 0.62, 0.98),
    gapText = rgbm(0.98, 0.62, 0.36, 0.96),
    fastBg = rgbm(0.12, 0.46, 0.24, 0.92),
    fastText = rgbm(0.64, 1.00, 0.72, 1.00),
    slowBg = rgbm(0.48, 0.18, 0.18, 0.92),
    slowText = rgbm(1.00, 0.72, 0.70, 1.00),
    idleBoxBg = rgbm(0.10, 0.17, 0.12, 0.92),
    radius = 2, cardRadius = 2
  },
  hks = {
    name = "HKS CAMP",
    winBg = rgbm(0.05, 0.02, 0.10, 0.93),
    winBorder = rgbm(0.58, 0.24, 0.92, 0.88),
    cardBg = rgbm(0.08, 0.04, 0.16, 0.93),
    rowAltBg = rgbm(0.54, 0.22, 0.88, 0.045),
    rowHoverBg = rgbm(0.28, 0.11, 0.44, 0.68),
    menuBg = rgbm(0.06, 0.03, 0.12, 0.99),
    accent = rgbm(0.68, 0.34, 1.00, 1.00),
    accentSoft = rgbm(0.58, 0.24, 0.92, 0.22),
    titleText = rgbm(0.98, 0.97, 1.00, 1.00),
    textPrimary = rgbm(0.94, 0.92, 1.00, 1.00),
    textMuted = rgbm(0.24, 0.84, 0.92, 0.95),
    btnBg = rgbm(0.10, 0.05, 0.19, 0.94),
    btnHover = rgbm(0.20, 0.10, 0.34, 0.96),
    btnActive = rgbm(0.28, 0.13, 0.46, 0.98),
    btnBorder = rgbm(0.42, 0.20, 0.68, 0.80),
    btnHoverBorder = rgbm(0.92, 0.18, 0.52, 0.94),
    btnActiveBorder = rgbm(0.68, 0.34, 1.00, 0.98),
    gapText = rgbm(0.94, 0.22, 0.54, 0.98),
    fastBg = rgbm(0.10, 0.42, 0.38, 0.92),
    fastText = rgbm(0.24, 0.96, 0.88, 1.00),
    slowBg = rgbm(0.50, 0.12, 0.28, 0.92),
    slowText = rgbm(1.00, 0.64, 0.78, 1.00),
    idleBoxBg = rgbm(0.12, 0.06, 0.22, 0.92),
    radius = 3, cardRadius = 2
  },
  defi = {
    name = "Defi-Link",
    winBg = rgbm(0.02, 0.02, 0.025, 0.94),
    winBorder = rgbm(0.32, 0.34, 0.38, 0.86),
    cardBg = rgbm(0.05, 0.05, 0.06, 0.94),
    rowAltBg = rgbm(1, 1, 1, 0.025),
    rowHoverBg = rgbm(0.20, 0.14, 0.12, 0.68),
    menuBg = rgbm(0.03, 0.03, 0.04, 0.99),
    accent = rgbm(1.00, 0.36, 0.14, 1.00),
    accentSoft = rgbm(1.00, 0.36, 0.14, 0.18),
    titleText = rgbm(0.98, 0.98, 1.00, 1.00),
    textPrimary = rgbm(0.92, 0.93, 0.95, 1.00),
    textMuted = rgbm(0.54, 0.56, 0.60, 0.95),
    btnBg = rgbm(0.06, 0.06, 0.075, 0.95),
    btnHover = rgbm(0.14, 0.13, 0.15, 0.96),
    btnActive = rgbm(0.22, 0.14, 0.11, 0.98),
    btnBorder = rgbm(0.22, 0.23, 0.26, 0.80),
    btnHoverBorder = rgbm(0.85, 0.38, 0.18, 0.92),
    btnActiveBorder = rgbm(1.00, 0.42, 0.16, 0.98),
    gapText = rgbm(1.00, 0.42, 0.22, 0.96),
    fastBg = rgbm(0.10, 0.36, 0.20, 0.92),
    fastText = rgbm(0.64, 0.98, 0.74, 1.00),
    slowBg = rgbm(0.44, 0.12, 0.12, 0.92),
    slowText = rgbm(1.00, 0.68, 0.66, 1.00),
    idleBoxBg = rgbm(0.07, 0.07, 0.085, 0.94),
    radius = 2, cardRadius = 2
  },
    apexi = {
    name = "APEXi RSM",
    winBg = rgbm(0.05, 0.04, 0.05, 0.94),
    winBorder = rgbm(0.92, 0.16, 0.22, 0.88),
    cardBg = rgbm(0.09, 0.07, 0.08, 0.94),
    rowAltBg = rgbm(0.92, 0.16, 0.22, 0.035),
    rowHoverBg = rgbm(0.32, 0.10, 0.13, 0.68),
    menuBg = rgbm(0.06, 0.05, 0.06, 0.99),
    accent = rgbm(0.94, 0.18, 0.24, 1.00),
    accentSoft = rgbm(0.94, 0.18, 0.24, 0.20),
    titleText = rgbm(0.98, 0.97, 0.98, 1.00),
    textPrimary = rgbm(0.93, 0.92, 0.94, 1.00),
    textMuted = rgbm(0.66, 0.60, 0.63, 0.95),
    btnBg = rgbm(0.11, 0.09, 0.10, 0.94),
    btnHover = rgbm(0.24, 0.12, 0.15, 0.96),
    btnActive = rgbm(0.36, 0.13, 0.17, 0.98),
    btnBorder = rgbm(0.42, 0.22, 0.25, 0.80),
    btnHoverBorder = rgbm(0.94, 0.22, 0.28, 0.94),
    btnActiveBorder = rgbm(1.00, 0.34, 0.38, 0.98),
    gapText = rgbm(1.00, 0.42, 0.36, 0.96),
    fastBg = rgbm(0.12, 0.42, 0.26, 0.92),
    fastText = rgbm(0.64, 1.00, 0.76, 1.00),
    slowBg = rgbm(0.50, 0.12, 0.16, 0.92),
    slowText = rgbm(1.00, 0.68, 0.70, 1.00),
    idleBoxBg = rgbm(0.12, 0.10, 0.11, 0.92),
    radius = 3, cardRadius = 2
  },

    trip = {
    name = "STACK ST8100",
    winBg = rgbm(0.06, 0.03, 0.01, 0.94),
    winBorder = rgbm(1.00, 0.44, 0.04, 0.88),
    cardBg = rgbm(0.11, 0.05, 0.015, 0.94),
    rowAltBg = rgbm(1.00, 0.44, 0.04, 0.04),
    rowHoverBg = rgbm(0.32, 0.14, 0.02, 0.68),
    menuBg = rgbm(0.08, 0.04, 0.015, 0.99),
    accent = rgbm(1.00, 0.46, 0.05, 1.00),
    accentSoft = rgbm(1.00, 0.46, 0.05, 0.22),
    titleText = rgbm(1.00, 0.96, 0.90, 1.00),
    textPrimary = rgbm(0.98, 0.88, 0.74, 1.00),
    textMuted = rgbm(0.82, 0.48, 0.16, 0.95),
    btnBg = rgbm(0.13, 0.06, 0.02, 0.94),
    btnHover = rgbm(0.26, 0.12, 0.03, 0.96),
    btnActive = rgbm(0.38, 0.17, 0.03, 0.98),
    btnBorder = rgbm(0.54, 0.25, 0.04, 0.80),
    btnHoverBorder = rgbm(1.00, 0.48, 0.06, 0.94),
    btnActiveBorder = rgbm(1.00, 0.62, 0.14, 0.98),
    gapText = rgbm(1.00, 0.36, 0.14, 0.96),
    fastBg = rgbm(0.14, 0.42, 0.20, 0.92),
    fastText = rgbm(0.66, 1.00, 0.72, 1.00),
    slowBg = rgbm(0.50, 0.15, 0.12, 0.92),
    slowText = rgbm(1.00, 0.70, 0.64, 1.00),
    idleBoxBg = rgbm(0.15, 0.07, 0.02, 0.92),
    radius = 3, cardRadius = 2
  },

  sony = {
    name = "Sony PS2 BIOS",
    winBg = rgbm(0.008, 0.014, 0.045, 0.92),
    winBorder = rgbm(0.26, 0.68, 1.00, 0.88),
    cardBg = rgbm(0.016, 0.032, 0.095, 0.88),
    rowAltBg = rgbm(0.22, 0.62, 1.00, 0.045),
    rowHoverBg = rgbm(0.10, 0.30, 0.66, 0.62),
    menuBg = rgbm(0.010, 0.020, 0.065, 0.99),
    accent = rgbm(0.28, 0.76, 1.00, 1.00),
    accentSoft = rgbm(0.22, 0.66, 1.00, 0.22),
    titleText = rgbm(0.96, 0.99, 1.00, 1.00),
    textPrimary = rgbm(0.88, 0.95, 1.00, 1.00),
    textMuted = rgbm(0.46, 0.66, 0.92, 0.95),
    btnBg = rgbm(0.022, 0.046, 0.130, 0.90),
    btnHover = rgbm(0.07, 0.18, 0.42, 0.94),
    btnActive = rgbm(0.14, 0.36, 0.74, 0.98),
    btnBorder = rgbm(0.18, 0.44, 0.82, 0.76),
    btnHoverBorder = rgbm(0.40, 0.84, 1.00, 0.96),
    btnActiveBorder = rgbm(0.80, 0.95, 1.00, 1.00),
    gapText = rgbm(1.00, 0.44, 0.48, 0.98),
    fastBg = rgbm(0.06, 0.38, 0.36, 0.90),
    fastText = rgbm(0.56, 1.00, 0.88, 1.00),
    slowBg = rgbm(0.44, 0.11, 0.22, 0.90),
    slowText = rgbm(1.00, 0.70, 0.76, 1.00),
    idleBoxBg = rgbm(0.020, 0.042, 0.115, 0.86),
    radius = 3, cardRadius = 2
  }

}

ENGINE.ACCENT_SWATCHES = {
  { name = "Theme Default", col = nil },
  { name = "Champ. Gold",   col = rgbm(1.00, 0.84, 0.25, 1.00) },
  { name = "Rally Crimson", col = rgbm(0.96, 0.28, 0.30, 1.00) },
  { name = "Motec Cyan",    col = rgbm(0.22, 0.76, 0.98, 1.00) },
  { name = "Apex Emerald",  col = rgbm(0.30, 0.90, 0.56, 1.00) },
  { name = "Tarmac Orange", col = rgbm(0.98, 0.54, 0.20, 1.00) },
  { name = "Hyper Violet",  col = rgbm(0.72, 0.48, 0.98, 1.00) },
  { name = "Pure White",    col = rgbm(0.96, 0.97, 0.99, 1.00) }
}

ENGINE.FONT_ORDER = { "sans", "mono", "bold", "compact", "italic" }
ENGINE.FONTS = {
  sans    = { name = "Modern Sans",   main = ui.Font.Main,                      small = ui.Font.Small,               title = ui.Font.Title },
  mono    = { name = "Tech Mono",     main = ui.Font.Monospace,                 small = ui.Font.Small,               title = ui.Font.Monospace },
  bold    = { name = "Bold Display",  main = ui.Font.Title,                     small = ui.Font.Main,                title = ui.Font.Title },
  compact = { name = "Compact Dense", main = ui.Font.Small,                     small = ui.Font.Small,               title = ui.Font.Main },
  italic  = { name = "Sport Italic", main = ui.Font.Italic, small = ui.Font.Italic, title = ui.Font.Title }
}

ENGINE.activeThemeCache = {}
function ENGINE.getTheme()
  local tid = uiStore.themeId or "flagship"
  if tid == "wrc_dark" then tid = "flagship" end
  local aIdx = uiStore.accentIdx or 0
  local op = math.max(0.10, math.min(1.0, uiStore.bgAlpha ~= nil and uiStore.bgAlpha or ((uiStore.bgOpacity or 88) / 100.0)))
  local cRad = uiStore.cornerRadius ~= nil and uiStore.cornerRadius or -1
  local cacheKey = tid .. "|" .. aIdx .. "|" .. string.format("%.2f", op) .. "|" .. cRad
  if cacheKey == animState.lastThemeCacheKey then return ENGINE.activeThemeCache end
  animState.lastThemeCacheKey = cacheKey

  local base = ENGINE.THEMES[tid] or ENGINE.THEMES.flagship
  for k, v in pairs(base) do ENGINE.activeThemeCache[k] = v end
  local sw = ENGINE.ACCENT_SWATCHES[aIdx + 1]
  if sw and sw.col then
    ENGINE.activeThemeCache.accent = sw.col
    ENGINE.activeThemeCache.accentSoft = rgbm(sw.col.r, sw.col.g, sw.col.b, 0.18)
  end
  ENGINE.activeThemeCache.winBg = rgbm(base.winBg.r, base.winBg.g, base.winBg.b, op)
  if cRad >= 0 then
    ENGINE.activeThemeCache.radius = cRad
    ENGINE.activeThemeCache.cardRadius = math.max(0, cRad - 2)
  end
  ENGINE.activeThemeCache.textMain = ENGINE.activeThemeCache.textPrimary
  ENGINE.activeThemeCache.cardTitle = ENGINE.activeThemeCache.accent
  ENGINE.activeThemeCache.gold = rgbm(1.00, 0.84, 0.25, 1.00)
  ENGINE.activeThemeCache.silver = rgbm(1.00, 1.00, 1.00, 1.00)
  ENGINE.activeThemeCache.bronze = rgbm(0.86, 0.58, 0.36, 1.00)
  ENGINE.activeThemeCache.rankRest = rgbm(0.73, 0.77, 0.84, 0.96)
  ENGINE.activeThemeCache.gainText = rgbm(0.55, 0.95, 0.65, 1.00)
  ENGINE.activeThemeCache.dropBg = ENGINE.activeThemeCache.menuBg
  ENGINE.activeThemeCache.dropBorder = ENGINE.activeThemeCache.btnHoverBorder
  ENGINE.activeThemeCache.rowAlt = ENGINE.activeThemeCache.rowAltBg
  ENGINE.activeThemeCache.rowHover = ENGINE.activeThemeCache.rowHoverBg
  ENGINE.activeThemeCache.secIdleBg = ENGINE.activeThemeCache.idleBoxBg
  ENGINE.activeThemeCache.secFastBg = ENGINE.activeThemeCache.fastBg
  ENGINE.activeThemeCache.secSlowBg = ENGINE.activeThemeCache.slowBg
  ENGINE.activeThemeCache.secIdleTx = ENGINE.activeThemeCache.textMuted
  ENGINE.activeThemeCache.secFastTx = ENGINE.activeThemeCache.fastText
  ENGINE.activeThemeCache.secSlowTx = ENGINE.activeThemeCache.slowText
  ENGINE.activeThemeCache.armedBg = rgbm(0.14, 0.55, 0.25, 0.85)
  ENGINE.activeThemeCache.syncingBg = rgbm(0.75, 0.48, 0.10, 0.90)
  ENGINE.activeThemeCache.desyncBg = rgbm(0.75, 0.18, 0.18, 0.90)
  return ENGINE.activeThemeCache
end

local THEME_RENDERERS = {}

function ENGINE.getActiveThemeRenderer()
  if not ENGINE.isThemeFxEnabled() then return nil end
  return THEME_RENDERERS[uiStore.themeId or "flagship"]
end

function ENGINE.drawWinFrame(pos, sz)
  local t = ENGINE.getTheme()
  local tr = ENGINE.getActiveThemeRenderer()
  if tr and tr.frame then
    tr.frame(pos, sz, t)
    return
  end
  ui.drawRectFilled(pos, pos + sz, t.winBg, t.radius)
  ui.drawRect(pos, pos + sz, t.winBorder, t.radius, 1.2)
  ui.drawRectFilled(pos + vec2(1, 1), pos + vec2(sz.x - 1, 3.5), t.accent, t.radius)
end

function ENGINE.getUiScale()
  return math.max(0.85, math.min(1.30, uiStore.uiScale or 1.0))
end

function ENGINE.pushHudFont(role)
  local f = ENGINE.FONTS[uiStore.fontId] or ENGINE.FONTS.sans
  local sc = ENGINE.getUiScale()
  local effRole = role
  if sc >= 1.15 then
    if role == "small" then effRole = "main"
    elseif role == "main" then effRole = "title" end
  end
  local fontObj = (effRole == "huge") and ui.Font.Huge
    or ((effRole == "title") and f.title
    or ((effRole == "small") and f.small or f.main))
  ui.pushFont(fontObj)
end

function ENGINE.popHudFont()
  ui.popFont()
end

ENGINE.pushFontStyle = ENGINE.pushHudFont
ENGINE.popFontStyle = ENGINE.popHudFont

-- Main leaderboard window state
STATE.winPos, STATE.winWidth, STATE.customWinH, STATE.lastAutoBodyH = vec2(uiStore.winX, uiStore.winY), uiStore.winW, uiStore.winH or 0, 190
STATE.scrollY, STATE.maxScrollY = 0, 0
STATE.dragging, STATE.resizing = false, false
STATE.dragOffset, STATE.resizeStartMouse, STATE.resizeStartSize = vec2(0, 0), vec2(0, 0), vec2(520, 220)

-- Telemetry inspector window state
TEL.winOpen, TEL.winPos, TEL.dragging = false, vec2(uiStore.telX, uiStore.telY), false
TEL.dragOffset, TEL.selectedRunStat, NET.pendingInspectMeta, NET.queuedStatReq = vec2(0, 0), nil, nil, nil
NET.lastStatKey, NET.statCooldown = "", 0

-- Launch start state machine
STATE.stageArmed, STATE.hasLaunched, STATE.serverConfirmedArm, STATE.armDesynced = false, false, false, false
STATE.holdTimer, STATE.armDuration, STATE.targetStartSp, STATE.startTolerance = 0, 1.5, 0, 0.0045
STATE.armedLaunchTimer, STATE.armedZeroTo100 = 0, nil
STATE.pitExitCooldown, STATE.syncPingTimer, STATE.awaitingSyncTime, STATE.armRetryTimer, STATE.prevSp, STATE.prevLapMs = 0, 0, 0, 0, -1, 0

-- Silent run telemetry recorder
local telRec = {
  active = false, sentForRun = false, lastLapCount = -1, runElapsed = 0, distMeters = 0, topSpeed = 0,
  launchStartActive = false, launchTimer = 0, zeroTo100 = nil,
  wotTime = 0, brakeTime = 0, coastTime = 0, hbTime = 0, airTime = 0, dirtTime = 0, slideTime = 0,
  maxLatG = 0, maxBrakeG = 0, spins = 0, spinCooldown = 0,
  gearShifts = 0, lastGear = nil, maxRpm = 0, limiterTime = 0, startFuel = 0,
  inputMode = "Wheel",
  sectors = { 0, 0, 0, 0, 0, 0, 0, 0, 0 }
}



ENGINE.store = uiStore
ENGINE.anim = animState
ENGINE.themes = THEME_RENDERERS
NET.pfp = pfpState
TEL.rec = telRec

function STATE.getLaunchBarState()
  if telRec.desyncInvalid then
    return { state = "invalid", text = "INVALID: " .. tostring(telRec.invalidReason or "RUN INVALID") .. " — Return to Pits", progress = 1.0, isAlert = true }
  end
  if STATE.armDesynced then
    return { state = "desync", text = "DESYNC — Re-Arm at Start", progress = 1.0, isAlert = true }
  end
  if STATE.stageArmed then
    return { state = "armed", text = STATE.serverConfirmedArm and "ARMED — Go!" or "ARMED — Syncing Start...", progress = 1.0, isArmed = true, confirmed = STATE.serverConfirmedArm }
  end
  if (STATE.holdTimer or 0) > 0 then
    local pct = math.max(0, math.min(1, STATE.holdTimer / math.max(0.1, STATE.armDuration or 1.5)))
    return { state = "arming", text = string.format("ARMING... %d%%", math.floor(pct * 100)), progress = pct, isArming = true }
  end
  if STATE.inStartBox then
    return { state = "ready", text = "START BOX: Ready (Hold Handbrake 1.5s)", progress = 0, isReady = true }
  end
  local m = STATE.mode or "STAGE"
  local idleTxt = (m == "DRAG") and "Stage Beams at Start Box"
    or ((m == "CIRCUIT") and "Ready for Flying or Standing Lap"
    or ((m == "DRIFT") and "Drift Scoring Active on Route"
    or ((m == "FREEROAM") and "Freeroam Active — Drive to Start Box" or "Ready for Run")))
  return { state = "idle", text = idleTxt, progress = 0 }
end

function STATE.getSplitDeltaEval(strat)
  strat = strat or STATE.resolveSplitStrategy()
  local count = strat.count or 0
  local refArr, refTag, lbTargetMs = STATE.getLiveBenchmark(nil, nil)
  if count <= 0 then
    return { cells = {}, hasRef = false, lastHit = 0, hasLiveDelta = false, cumDeltaSec = 0, isAhead = true, targetTotalMs = 0 }, refTag, lbTargetMs
  end
  local eval = STATE.computeSplitDeltas(count, strat.cumArr, refArr)
  return eval, refTag, lbTargetMs
end

function STATE.computeLivePaceDelta()
  local strat = STATE.resolveSplitStrategy()
  if strat.kind == "NONE" or strat.count <= 0 then
    local _, refTag, lbTargetMs = STATE.getLiveBenchmark(nil, nil)
    return { hasLiveDelta = false, deltaSec = 0, isAhead = true, refTag = refTag, targetMs = lbTargetMs }
  end
  local eval, refTag, lbTargetMs = STATE.getSplitDeltaEval(strat)
  local showLive = (telRec.active or telRec.finishedRun) and eval.hasLiveDelta
  local effTargetMs = (lbTargetMs > 0) and lbTargetMs or eval.targetTotalMs
  return {
    hasLiveDelta = showLive,
    deltaSec = eval.cumDeltaSec,
    isAhead = eval.isAhead,
    refTag = refTag,
    targetMs = effTargetMs
  }
end

-- === 02. INPUT, ASSIST & WEATHER HELPERS ====================================
APPS.wLabels = {
  [0] = "Lt. Storm", [1] = "Storm", [2] = "Hvy. Storm",
  [3] = "Lt. Drizzle", [4] = "Drizzle", [5] = "Hvy. Drizzle",
  [6] = "Lt. Rain", [7] = "Rain", [8] = "Hvy. Rain",
  [9] = "Lt. Snow", [10] = "Snow", [11] = "Hvy. Snow",
  [12] = "Lt. Sleet", [13] = "Sleet", [14] = "Hvy. Sleet",
  [15] = "Clear", [16] = "Few Clouds", [17] = "Scattered",
  [18] = "Broken", [19] = "Overcast", [20] = "Fog",
  [21] = "Mist", [22] = "Haze", [23] = "Dust",
  [24] = "Smoke", [25] = "Sand", [26] = "Squalls",
  [27] = "Tornado", [28] = "Hurricane", [29] = "Cold",
  [30] = "Hot", [31] = "Windy", [32] = "Hail"
}

function APPS.weatherLabel(w)
  return APPS.wLabels[w] or "Dynamic"
end

function NET.sendCmd(tag)
  local cmd = "!" .. string.lower(tag)
  local highPrio = (cmd == "!arm" or cmd == "!disarm")
  pfpState.queueCmd(cmd, highPrio)
end

function TEL.detectInputMode(car)
  local detected = nil
  pcall(function()
    local sim = ac.getSim()
    if sim and sim.inputMethod ~= nil then
      if sim.inputMethod == 1 then detected = "Pad"
      elseif sim.inputMethod == 2 then detected = "Keyb"
      elseif sim.inputMethod == 0 then detected = "Wheel" end
    end
  end)
  if detected then return detected end
  return (car and car.steerLock and car.steerLock <= 240) and "Pad" or "Wheel"
end

function TEL.getAssistSummary(car)
  local a = {}
  pcall(function()
    if car and (car.absMode or 0) > 0 then table.insert(a, "ABS") end
    if car and (car.tractionControlMode or 0) > 0 then table.insert(a, "TC") end
    if car and (car.stabilityControl or 0) > 0 then table.insert(a, "Stab") end
  end)
  pcall(function()
    local sim = ac.getSim()
    if sim and sim.autoClutch then table.insert(a, "AClutch") end
    if sim and sim.autoShift then table.insert(a, "AShift") end
    if sim and sim.idealLine then table.insert(a, "Line") end
  end)
  return (#a > 0) and table.concat(a, "+") or "Raw"
end

function TEL.captureEnvironmentIntegrity(car)
  local sim = ac.getSim()
  local extPhys, blankets = "0", "0"
  pcall(function()
    if sim then
      extPhys = (sim.extendedPhysics or sim.isExtendedPhysics) and "1" or "0"
      blankets = (sim.tyreBlankets or sim.hasTyreBlankets) and "1" or "0"
    end
  end)
  local assists = TEL.getAssistSummary(car)
  local inp = TEL.detectInputMode(car)
  TEL.integrity.extPhys = extPhys
  TEL.integrity.blankets = blankets
  TEL.integrity.assists = assists
  TEL.integrity.input = inp
  return string.format("E%sT%s:%s:%s", extPhys, blankets, assists, inp)
end

TEL.rules = {
  afkTimer = 0,
  wrongWayTimer = 0,
  pitFreezeUntil = 0,
  warnBanner = nil,
  warnUntil = 0,
  driftCombo = 1.0,
  driftBankTimer = 0
}

TEL.drift = {
  banked = 0,
  chain = 0,
  mult = 1,
  graceTimer = 0,
  cornerHold = 0,
  curAngle = 0,
  maxAngle = 0,
  bestChain = 0,
  clipHits = 0,
  clipCooldown = 0,
  lastClipIdx = 0,
  statusMsg = nil,
  statusUntil = 0,
  sessionPb = 0,
  runTime = 0,
  distM = 0
}

function TEL.drift.reset(keepPb)
  local d = TEL.drift
  local prevPb = d.sessionPb or 0
  d.banked, d.chain, d.mult, d.graceTimer, d.cornerHold = 0, 0, 1, 0, 0
  d.curAngle, d.maxAngle, d.bestChain, d.clipHits, d.clipCooldown, d.lastClipIdx = 0, 0, 0, 0, 0, 0
  d.statusMsg, d.statusUntil, d.runTime, d.distM = nil, 0, 0, 0
  d.sessionPb = keepPb and prevPb or 0
end

function TEL.drift.commitDriftRun(car, forceRouteFinish)
  local d = TEL.drift
  local totalPts = math.floor((d.banked or 0) + 0.5)
  if totalPts < 250 then return end
  if totalPts > (d.sessionPb or 0) then
    d.sessionPb = totalPts
    d.statusMsg = "NEW DRIFT HIGH SCORE: " .. tostring(totalPts) .. " PTS!"
    d.statusUntil = (STATE.timer or 0) + 5.0
  end
  telRec.driftScore = totalPts
  telRec.runElapsed = math.max(10.5, d.runTime or 12.0)
  telRec.distMeters = d.distM or 0
  telRec.slideTime = math.max(telRec.slideTime or 0, (d.maxAngle or 0) * 0.1)
  STATE.lastRunTimeMs = math.floor(telRec.runElapsed * 1000 + 0.5)
  TEL.sendRunTelemetry(car)
  if not forceRouteFinish then
    d.banked, d.chain, d.mult, d.runTime, d.distM = 0, 0, 1, 0, 0
  end
end

function TEL.drift.step(dt, car, inPits, activeRoute)
  local rtMode = activeRoute and activeRoute.routeMode or "DEFAULT"
  local isDriftMode = (STATE.mode == "DRIFT") or (rtMode == "DRIFT") or (string.find(string.lower(STATE.routeId or ""), "drift", 1, true) ~= nil)
  if not isDriftMode or not car then return false end
  local d = TEL.drift
  local nowT = STATE.timer or 0

  if inPits then
    if (d.banked or 0) >= 250 then d.commitDriftRun(car, false) end
    d.reset(true)
    return true
  end

  local spd = car.speedKmh or 0
  if spd > 10.0 then
    d.runTime = (d.runTime or 0) + dt
    d.distM = (d.distM or 0) + ((spd / 3.6) * dt)
    if spd > (telRec.topSpeed or 0) then telRec.topSpeed = spd end
  end

  local maxSlip = 0
  for w = 0, 3 do
    local wh = car.wheels and car.wheels[w]
    if wh then
      local sl = math.abs(wh.slipAngle or 0)
      if sl > maxSlip then maxSlip = sl end
    end
  end
  d.curAngle = maxSlip

  if (d.clipCooldown or 0) > 0 then d.clipCooldown = math.max(0, d.clipCooldown - dt) end
  local wallHit = ((car.collisionDepth or 0) + 0) > 0.002
  local spinOut = (maxSlip > 95.0) or ((car.angularVelocity and math.abs(car.angularVelocity.y or 0) or 0) > 3.4 and spd > 15.0)

  if (wallHit or spinOut) and (d.chain or 0) > 0 then
    d.chain, d.mult, d.graceTimer, d.cornerHold = 0, 1, 0, 0
    d.statusMsg = wallHit and "DRIFT LOST — WALL IMPACT!" or "DRIFT LOST — SPINOUT!"
    d.statusUntil = nowT + 3.0
    return true
  end

  -- Clipping-zone proximity check against route checkpoints
  if (d.chain or 0) > 0 and (d.clipCooldown or 0) <= 0 and activeRoute and activeRoute.checkpoints and car.position then
    for idx, cp in ipairs(activeRoute.checkpoints) do
      if idx ~= d.lastClipIdx then
        local dx, dy, dz = car.position.x - cp.posX, car.position.y - cp.posY, car.position.z - cp.posZ
        if math.abs(dy) <= 4.5 and (dx * dx + dz * dz) <= ((cp.halfWidth or 10.0) + 3.0)^2 then
          d.lastClipIdx = idx
          d.clipHits = (d.clipHits or 0) + 1
          d.clipCooldown = 3.0
          local bonus = 500 * (d.mult or 1)
          d.chain = (d.chain or 0) + bonus
          d.statusMsg = string.format("CLIPPING ZONE +%d!", bonus)
          d.statusUntil = nowT + 2.0
          break
        end
      end
    end
  end

  local isSliding = (maxSlip > 12.0 and spd > 25.0)
  if isSliding then
    if (d.graceTimer or 0) > 0 and (d.chain or 0) > 0 then
      d.mult = math.min(5, (d.mult or 1) + 1)
    end
    d.graceTimer = 2.5
    d.cornerHold = (d.cornerHold or 0) + dt
    if d.cornerHold >= 1.6 and (d.mult or 1) < 5 then
      d.mult = math.min(5, (d.mult or 1) + 1)
      d.cornerHold = 0
    end
    if maxSlip > (d.maxAngle or 0) then d.maxAngle = maxSlip end
    local rate = (maxSlip * 14.0) + (spd * 2.2)
    d.chain = (d.chain or 0) + (rate * dt * (d.mult or 1))
    if d.chain > (d.bestChain or 0) then d.bestChain = d.chain end
  elseif (d.chain or 0) > 0 then
    d.graceTimer = (d.graceTimer or 0) - dt
    if d.graceTimer <= 0 then
      local bankedGain = math.floor(d.chain + 0.5)
      d.banked = (d.banked or 0) + bankedGain
      d.chain, d.mult, d.graceTimer, d.cornerHold, d.lastClipIdx = 0, 1, 0, 0, 0
      d.statusMsg = string.format("DRIFT BANKED +%d PTS", bankedGain)
      d.statusUntil = nowT + 2.4
      if (d.banked or 0) > (d.sessionPb or 0) and (d.banked or 0) >= 250 then
        d.commitDriftRun(car, false)
      end
    end
  end

  if activeRoute and activeRoute.finishGate and STATE.checkGate3DCrossing(STATE.prevCarPos, car.position, activeRoute.finishGate) then
    if (d.chain or 0) > 0 then
      d.banked = (d.banked or 0) + math.floor(d.chain + 0.5)
      d.chain, d.mult = 0, 1
    end
    d.commitDriftRun(car, true)
    d.reset(true)
  end
  return true
end

function TEL.drift.drawDriftStrip(x0, y0, w, t)
  local d = TEL.drift
  local h = 64
  local rad = math.max(1, (t.radius or 4) - 2)
  local nowT = STATE.timer or 0
  ui.drawRectFilled(vec2(x0, y0), vec2(x0 + w, y0 + h), t.cardBg, rad)
  ui.drawRect(vec2(x0, y0), vec2(x0 + w, y0 + h), (d.chain > 0) and t.accent or t.winBorder, rad, 1.1)

  -- Top Row: Banked Score + Active Chain & Multiplier + Status Toast
  ENGINE.pushFontStyle("title")
  local bankStr = string.format("%d PTS", math.floor((d.banked or 0) + 0.5))
  ui.setCursor(vec2(x0 + 10, y0 + 5)); ui.textColored(bankStr, t.gold)
  local bankW = ui.measureText(bankStr).x
  ENGINE.popFontStyle()

  ENGINE.pushFontStyle("small")
  local hasToast = (d.statusMsg ~= nil and (d.statusUntil or 0) > nowT)
  if hasToast then
    local isLost = string.find(d.statusMsg, "LOST", 1, true) ~= nil
    ui.setCursor(vec2(x0 + 18 + bankW, y0 + 9))
    ui.textColored(d.statusMsg, isLost and t.gapText or t.gainText)
  elseif (d.chain or 0) > 0 then
    local chTxt = string.format("+%d  (%dx CHAIN)", math.floor(d.chain + 0.5), d.mult or 1)
    ui.setCursor(vec2(x0 + 18 + bankW, y0 + 9))
    ui.textColored(chTxt, t.accent)
  else
    ui.setCursor(vec2(x0 + 18 + bankW, y0 + 9))
    ui.textColored(string.format("PB: %d PTS", math.floor(d.sessionPb or 0)), t.textMuted)
  end

  local multBadge = string.format("[%dx]", d.mult or 1)
  local mbW = ui.measureText(multBadge).x + 12
  ui.drawRectFilled(vec2(x0 + w - mbW - 8, y0 + 6), vec2(x0 + w - 8, y0 + 24), (d.mult or 1) >= 3 and t.accentSoft or t.btnBg, 2)
  ui.setCursor(vec2(x0 + w - mbW - 2, y0 + 8)); ui.textColored(multBadge, (d.mult or 1) >= 3 and t.accent or t.titleText)

  -- Bottom Row: Grace/Bank Progress Bar + Slip Angle, Speed & Clipping Hits
  local barY, barW = y0 + 29, w - 20
  local graceFrac = math.max(0, math.min(1, (d.graceTimer or 0) / 2.5))
  ui.drawRectFilled(vec2(x0 + 10, barY), vec2(x0 + 10 + barW, barY + 5), t.btnBg, 1)
  if graceFrac > 0 then
    ui.drawRectFilled(vec2(x0 + 10, barY), vec2(x0 + 10 + math.floor(barW * graceFrac), barY + 5), t.accent, 1)
  end

  local cC = STATE.getCar()
  local spd = math.floor(((cC and cC.speedKmh) or 0) + 0.5)
  ui.setCursor(vec2(x0 + 10, y0 + 40))
  ui.textColored(string.format("ANGLE: %02d deg   |   SPEED: %03d km/h   |   CLIPS: %d", math.floor((d.curAngle or 0) + 0.5), spd, d.clipHits or 0), t.textPrimary)
  ENGINE.popFontStyle()
  return h
end

function TEL.rules.invalidateRun(reason)
  TEL.flushQueuedTelemetry()
  telRec.desyncInvalid = true
  telRec.invalidReason = reason or "INVALID RUN"
  TEL.clearTelemetryData(false)
  STATE.lastRunTimeMs = 0
end

function TEL.rules.enforcePitFreeze(offenseCode, label)
  TEL.rules.invalidateRun(label)
  TEL.rules.afkTimer = 0
  TEL.rules.wrongWayTimer = 0
  TEL.rules.pitFreezeUntil = (STATE.timer or 0) + 10.0
  TEL.rules.warnBanner = label .. " — TELEPORTED TO PITS (10s LOCK)"
  TEL.rules.warnUntil = (STATE.timer or 0) + 10.0
  pfpState.queueCmd("!offense|" .. offenseCode, true)
  pcall(function()
    if ac.tryToTeleportToPits then ac.tryToTeleportToPits() end
  end)
end

function TEL.rules.stepWatchdog(dt, car, inPits, inBox, stepSp, isStageDiscipline, isCircuitLoop)
  local nowT = STATE.timer or 0
  local mode = STATE.mode or "STAGE"
  if (TEL.rules.pitFreezeUntil or 0) > nowT then
    if not inPits then
      pcall(function() if ac.tryToTeleportToPits then ac.tryToTeleportToPits() end end)
    end
    pcall(function()
      if ac.setDriverHandbrake then ac.setDriverHandbrake(1.0) end
      if ac.setDriverThrottle then ac.setDriverThrottle(0.0) end
    end)
    return
  end

  local spd = (car and car.speedKmh) or 0
  -- 1. Sustained Wrong-Way / Reverse Guard (pit-freeze in STAGE/DRAG; clean lap timer reset in CIRCUIT)
  if telRec.active and not inPits and (isStageDiscipline or isCircuitLoop or mode == "DRAG") then
    local revMoving = ((car.gear == 0 or car.gear == -1) and spd > 22.0) or (isStageDiscipline and stepSp < -0.0018 and spd > 18.0)
    if revMoving then
      TEL.rules.wrongWayTimer = (TEL.rules.wrongWayTimer or 0) + dt
      if TEL.rules.wrongWayTimer >= 3.5 then
        TEL.rules.wrongWayTimer = 0
        if isStageDiscipline or mode == "DRAG" then
          TEL.rules.enforcePitFreeze("WRONG_WAY", "WRONG WAY / REVERSE GRIEFING")
        else
          TEL.clearTelemetryData(false)
          STATE.lastRunTimeMs = 0
        end
        return
      end
    else
      TEL.rules.wrongWayTimer = math.max(0, (TEL.rules.wrongWayTimer or 0) - dt * 2.0)
    end
  else
    TEL.rules.wrongWayTimer = 0
  end

  -- 2. Auto-AFK Pit Return ("MOVE OR BE DISQUALIFIED") in STAGE & CIRCUIT (disabled in FREEROAM & No-Collision zones)
  if (isStageDiscipline or isCircuitLoop) and mode ~= "FREEROAM" and not inPits and not inBox and not STATE.inNoColZone and not STATE.stageArmed and spd < 2.0 then
    TEL.rules.afkTimer = (TEL.rules.afkTimer or 0) + dt
    if TEL.rules.afkTimer >= 12.0 then
      TEL.rules.enforcePitFreeze("TRACK_BLOCK", "AFK TRACK BLOCKING")
      return
    end
  else
    TEL.rules.afkTimer = 0
  end
end

function STATE.isInsideNoCol3D(pos)
  local items = STATE.gates.noCol3D
  if not (pos and items and next(items) ~= nil) then return false end
  for _, item in pairs(items) do
    if item.kind == "ribbon" then
      if STATE.isInsideRibbon3D(pos, item) then return true end
    else
      local savedH = item.halfHeight
      item.halfHeight = math.max(savedH or 4.0, 6.0)
      local hit = STATE.isInsideBox3D(pos, item)
      item.halfHeight = savedH
      if hit then return true end
    end
  end
  return false
end

function STATE.updateNoColZone(curPos)
  local inside = STATE.isInsideNoCol3D(curPos)
  STATE.inNoColZone = inside
  if inside or STATE.wasInNoColZone then
    STATE.wasInNoColZone = inside
    pcall(function()
      if ac.setCarGhostMode then ac.setCarGhostMode(0, inside) end
      if ac.disableCarCollisions then ac.disableCarCollisions(0, inside) end
      if ac.setCarNoCollisions then ac.setCarNoCollisions(0, inside) end
      if physics and physics.disableCarCollisions then physics.disableCarCollisions(0, inside, true) end
    end)
  end
end
-- === 03. TELEMETRY RECORDER & PACKET SENDER =================================
function TEL.getCarFuelLiters(car)
  if not car then return 0 end
  local f = 0
  pcall(function()
    if car.fuel ~= nil and (car.fuel + 0) > 0 then
      f = car.fuel + 0
    elseif car.fuelLevel ~= nil and (car.fuelLevel + 0) > 0 then
      f = car.fuelLevel + 0
    end
  end)
  return f
end

function STATE.isInsideRibbon3D(pos, rib)
  if not (pos and rib and rib.points and #rib.points >= 2) then return false end
  local halfW = (rib.width or 8.0) * 0.5
  local maxSq = halfW * halfW
  local pts = rib.points
  for i = 1, #pts - 1 do
    local a, b = pts[i], pts[i + 1]
    if math.abs(pos.y - a.y) <= 4.5 or math.abs(pos.y - b.y) <= 4.5 then
      local vx, vz = b.x - a.x, b.z - a.z
      local wx, wz = pos.x - a.x, pos.z - a.z
      local lenSq = vx * vx + vz * vz
      local t = (lenSq > 0.0001) and math.max(0, math.min(1, (wx * vx + wz * vz) / lenSq)) or 0
      local dx, dz = pos.x - (a.x + vx * t), pos.z - (a.z + vz * t)
      if (dx * dx + dz * dz) <= maxSq then return true end
    end
  end
  return false
end

function telRec.isCutExempt(sp, prevPos, curPos)
  local items3D = STATE.gates.cutExp3D
  if items3D and next(items3D) ~= nil then
    for _, item in pairs(items3D) do
      if item.kind == "ribbon" then
        if STATE.isInsideRibbon3D(prevPos, item) or STATE.isInsideRibbon3D(curPos, item) then return true end
      else
        if STATE.isInsideBox3D(prevPos, item) or STATE.isInsideBox3D(curPos, item) then return true end
      end
    end
    return false
  end
  local zones = telRec.cutExceptions
  if not zones then return false end
  for _, z in pairs(zones) do
    if z.fromSp <= z.toSp then
      if sp >= z.fromSp and sp <= z.toSp then return true end
    else
      if sp >= z.fromSp or sp <= z.toSp then return true end
    end
  end
  return false
end

function telRec.formatPenaltyShort(penMs, finalTimeStr)
  local ms = math.floor(penMs or 0)
  if ms <= 0 then return nil end
  local totalSec = ms / 1000.0
  local penPart
  if totalSec >= 60.0 then
    local mins = math.floor(totalSec / 60)
    local secs = totalSec - (mins * 60)
    penPart = string.format("+%d:%05.2fs", mins, secs)
  else
    penPart = string.format("+%.2fs", totalSec)
  end
  local fm, fsc, fms = string.match(finalTimeStr or "", "^(%d+):(%d+)%.(%d+)$")
  local finalMs = (fm and fsc and fms) and (tonumber(fm) * 60000 + tonumber(fsc) * 1000 + tonumber(fms)) or nil
  if finalMs and finalMs > ms then
    local rawMs = finalMs - ms
    local rm = math.floor(rawMs / 60000)
    local rs = math.floor((rawMs % 60000) / 1000)
    local rms = rawMs % 1000
    return string.format("(%02d:%02d.%03d %s)", rm, rs, rms, penPart)
  end
  return penPart
end

function telRec.drawLiveCutPenalty(x, y, maxRightX)
  local penMs = math.floor(telRec.cutPenaltyMs or 0)
  if penMs <= 0 then return 0 end
  local txt = string.format("+%.2fs", penMs / 1000.0)
  ENGINE.pushFontStyle("small")
  local w = ui.measureText(txt).x
  if (not maxRightX) or (x + w <= maxRightX) then
    ui.setCursor(vec2(x, y))
    ui.textColored(txt, rgbm(1.0, 0.28, 0.28, 1.0))
  end
  ENGINE.popFontStyle()
  return w + 8
end

function TEL.flushQueuedTelemetry()
  if not pfpState.masterQueue then return end
  for i = #pfpState.masterQueue, 1, -1 do
    local pkt = pfpState.masterQueue[i]
    if type(pkt) == "string" and (string.sub(pkt, 1, 6) == "!tel1|" or string.sub(pkt, 1, 6) == "!tel2|") then
      table.remove(pfpState.masterQueue, i)
    end
  end
end

function TEL.resetRecorder(car, isStanding, keepQueuedTel)
  if not keepQueuedTel then
    TEL.flushQueuedTelemetry()
  end
  telRec.runSeq = (telRec.runSeq or 0) + 1
  telRec.active = true
  telRec.sentForRun = false
  telRec.finishedRun = false
  telRec.triggerFinishSend = false
  telRec.lastLapMs = 0
  telRec.frozenTimer = 0
  telRec.lastPeakTime = 0
  telRec.cutPenaltyMs = 0
  telRec.cutJumpCount = 0
  telRec.cutCooldown = 0
  telRec.prevTrackSp = nil
  telRec.invalidReason = nil
  telRec.lastPassedCpIdx = 0
  telRec.cpSplits = {}
  telRec.driftScore = 0
  telRec.inputMode = TEL.detectInputMode(car)
  TEL.captureEnvironmentIntegrity(car)
  telRec.leftStartZone = false
  telRec.passedMidStage = false
  telRec.runElapsed = 0
  telRec.distMeters = 0
  telRec.topSpeed = 0
  local wasArmedLaunch = (isStanding or STATE.armedLaunchTimer > 0 or STATE.armedZeroTo100 ~= nil)
  telRec.launchStartActive = wasArmedLaunch
  telRec.launchTimer = wasArmedLaunch and STATE.armedLaunchTimer or 0
  telRec.zeroTo100 = wasArmedLaunch and STATE.armedZeroTo100 or nil
  STATE.armedLaunchTimer = 0
  STATE.armedZeroTo100 = nil
  telRec.wotTime = 0
  telRec.brakeTime = 0
  telRec.coastTime = 0
  telRec.hbTime = 0
  telRec.airTime = 0
  telRec.dirtTime = 0
  telRec.slideTime = 0
  telRec.maxLatG = 0
  telRec.maxBrakeG = 0
  telRec.spins = 0
  telRec.spinCooldown = 0
  telRec.gearShifts = 0
  telRec.lastGear = car and car.gear or nil
  telRec.maxRpm = 0
  telRec.limiterTime = 0
  telRec.startFuel = TEL.getCarFuelLiters(car)
  telRec.sectors = { 0, 0, 0, 0, 0, 0, 0, 0, 0 }
end

function TEL.clearTelemetryData(keepFinishedPeak)
  telRec.active = false
  telRec.sentForRun = false
  telRec.finishedRun = false
  telRec.triggerFinishSend = false
  telRec.lastLapMs = 0
  telRec.frozenTimer = 0
  if not keepFinishedPeak then
    telRec.savedZeroTo100 = nil
    telRec.savedLaunchActive = false
    telRec.savedLaunchUntil = 0
  end
  telRec.runElapsed = 0
  telRec.distMeters = 0
  telRec.topSpeed = 0
  telRec.launchStartActive = false
  telRec.launchTimer = 0
  telRec.zeroTo100 = nil
  telRec.wotTime = 0
  telRec.brakeTime = 0
  telRec.coastTime = 0
  telRec.hbTime = 0
  telRec.airTime = 0
  telRec.dirtTime = 0
  telRec.slideTime = 0
  telRec.maxLatG = 0
  telRec.maxBrakeG = 0
  telRec.spins = 0
  telRec.spinCooldown = 0
  telRec.gearShifts = 0
  telRec.maxRpm = 0
  telRec.limiterTime = 0
  telRec.cutPenaltyMs = 0
  telRec.cutJumpCount = 0
  telRec.cutCooldown = 0
  telRec.prevTrackSp = nil
  telRec.cpSplits = {}
  telRec.sectors = { 0, 0, 0, 0, 0, 0, 0, 0, 0 }
end

function TEL.sendRunTelemetry(car, src)
  local d = src or telRec
  if not car or (d.runElapsed or 0) < 5.0 then return end
  telRec.lastTelStatus = "BUILDING..."
  local outerOk, outerErr = pcall(function()
  local sim = ac.getSim()
  local tot = math.max(0.1, d.runElapsed)
  local avgKmh = ((d.distMeters or 0) / tot) * 3.6

  -- Highest damage zone (safe vec4 / index read)
  local maxDmg, dmgZone = 0, ""
  pcall(function()
    local dmg = car.damage
    if dmg ~= nil then
      local zones = {
        { (dmg[0] + 0), "Front" },
        { (dmg[1] + 0), "Rear" },
        { (dmg[2] + 0), "Left" },
        { (dmg[3] + 0), "Right" }
      }
      for _, z in ipairs(zones) do
        if z[1] > maxDmg then
          maxDmg = z[1]
          dmgZone = z[2]
        end
      end
    end
  end)
  local dmgPct = math.min(100, math.floor(maxDmg + 0.5))

  -- Average tire life & core temperature (safe CSP call)
  local comp = "Rally"
  pcall(function()
    if ac.getTyresName then
      local fIdx = STATE.focusCarIdx or 0
      comp = ac.getTyresName(fIdx, 0) or ac.getTyresName(fIdx) or "Rally"
    end
  end)
  local wearSum, tempSum = 0, 0
  pcall(function()
    for w = 0, 3 do
      local wh = car.wheels[w]
      if wh then
        local rawW = wh.tyreWear or 1
        local lifePct = (rawW <= 1.0) and (rawW * 100.0) or (100.0 - rawW)
        wearSum = wearSum + lifePct
        tempSum = tempSum + (wh.tyreCoreTemperature or 0)
      end
    end
  end)
  local avgLife = math.max(0, math.min(100, math.floor((wearSum / 4) + 0.5)))
  local avgTemp = math.floor((tempSum / 4) + 0.5)

    local curFuel = TEL.getCarFuelLiters(car)
  local fuelUsed = (d.startFuel and d.startFuel > 0 and curFuel > 0) and math.max(0, d.startFuel - curFuel) or 0
  local ambT, roadT, windKmh, windDeg = 14, 16, 0, 0
  pcall(function()
    if sim then
      ambT = math.floor((sim.ambientTemperature or 14) + 0.5)
      roadT = math.floor((sim.roadTemperature or 16) + 0.5)
      windKmh = math.floor((sim.windSpeedKmh or 0) + 0.5)
      windDeg = math.floor((sim.windDirectionDeg or 0) + 0.5)
    end
  end)
  
  local strat = STATE.resolveSplitStrategy()
  local isLightProfile = (strat.kind == "CP") and (STATE.masterMode == "FREEROAM")
  local secParts = {}
  if strat.kind == "NONE" or strat.count <= 0 then
    table.insert(secParts, "0")
  else
    for s = 1, strat.count do
      table.insert(secParts, string.format("%.2f", strat.cumArr[s] or 0))
    end
  end

  local lazyValid = (telRec.savedLaunchUntil or 0) >= (STATE.timer or 0)
  local effZero = d.zeroTo100 or (lazyValid and telRec.savedZeroTo100 or nil)
  local effLaunch = d.launchStartActive or (lazyValid and telRec.savedLaunchActive)
  local z100 = effZero and string.format("%.2f", effZero)
    or (effLaunch and "-1" or "-2")
  telRec.savedZeroTo100 = nil
  telRec.savedLaunchActive = false
  telRec.savedLaunchUntil = 0

  local wType, gripPct, clockStr = 15, 100, "12:00"
  pcall(function()
    if sim then
      wType = sim.weatherType or 15
      gripPct = math.floor(((sim.roadGrip or 1) * 100) + 0.5)
      if sim.time then
        local mins = math.floor((sim.time / 60) % 1440)
        clockStr = string.format("%02d:%02d", math.floor(mins / 60), mins % 60)
      end
    end
  end)

  local penMs = math.max(0, math.floor((d.cutPenaltyMs or 0) + 0.5))
  local baseRunMs = (STATE.lastRunTimeMs and STATE.lastRunTimeMs > 0) and STATE.lastRunTimeMs or math.floor(tot * 1000 + 0.5)
  local finalRunMs = baseRunMs + penMs
  STATE.lastRunTimeMs = baseRunMs

  local ok, p1, p2 = pcall(function()
    local pkt1 = isLightProfile and table.concat({
      "!tel1",
      tostring(math.floor((d.topSpeed or 0) + 0.5)),
      string.format("%.1f", avgKmh),
      z100,
      "0", "0", "0", "0.0", "0.0", "0.0", "0.0", "0.00", "0.00",
      "0", "0", "0", "0.0", "0", "Street:100", "0", "0.0",
      "Touge:" .. (d.inputMode or TEL.detectInputMode(car)),
      tostring(d.runSeq or 1)
    }, "|") or table.concat({
      "!tel1",
      tostring(math.floor((d.topSpeed or 0) + 0.5)),
      string.format("%.1f", avgKmh),
      z100,
      tostring(math.floor(((d.wotTime or 0) / tot) * 100 + 0.5)),
      tostring(math.floor(((d.brakeTime or 0) / tot) * 100 + 0.5)),
      tostring(math.floor(((d.coastTime or 0) / tot) * 100 + 0.5)),
      string.format("%.1f", d.hbTime or 0),
      string.format("%.1f", d.airTime or 0),
      string.format("%.1f", d.dirtTime or 0),
      string.format("%.1f", d.slideTime or 0),
      string.format("%.2f", d.maxLatG or 0),
      string.format("%.2f", d.maxBrakeG or 0),
      tostring(d.spins or 0),
      tostring(d.gearShifts or 0),
      tostring(math.floor((d.maxRpm or 0) + 0.5)),
      string.format("%.1f", d.limiterTime or 0),
      (dmgPct > 0 and dmgZone ~= "") and (dmgPct .. ":" .. dmgZone) or "0",
      string.sub(comp, 1, 6) .. ":" .. tostring(avgLife),
      tostring(avgTemp),
      string.format("%.1f", fuelUsed),
      string.sub(TEL.getAssistSummary(car), 1, 12) .. ":" .. (d.inputMode or TEL.detectInputMode(car)),
      tostring(d.runSeq or 1)
    }, "|")
    local isDriftScore = (STATE.scoring == "POINTS_DESC") or (STATE.mode == "DRIFT") or ((d.driftScore or 0) > 0)
    local scorePrimary = isDriftScore
      and tostring(math.floor((d.driftScore or 0) + 0.5))
      or tostring(finalRunMs)
    local physTag = TEL.captureEnvironmentIntegrity(car)
    local pkt2 = table.concat({
      "!tel2",
      tostring(wType),
      ambT .. ":" .. roadT,
      windKmh .. ":" .. windDeg,
      tostring(gripPct),
      clockStr,
      table.concat(secParts, ","),
      tostring(finalRunMs),
      effLaunch and "1" or "0",
      tostring(penMs),
      tostring(d.cutJumpCount or 0),
      tostring(STATE.mode or "STAGE"),
      tostring(STATE.routeId or "default"),
      scorePrimary,
      tostring(math.floor((d.reactionMs or 0) + 0.5)),
      tostring(d.runSeq or 1),
      physTag
    }, "|")
    return pkt1, pkt2
  end)

  if not ok or not p1 or not p2 then
    telRec.lastTelStatus = "ERR: " .. tostring(p1)
    return
  end

  telRec.lastTelStatus = string.format("%dB+%dB (SENT)", #p1, #p2)
  pfpState.queueCmd(p1, true)
  pfpState.queueCmd(p2, true)
  end)
  if not outerOk then
    telRec.lastTelStatus = "ERR: " .. tostring(outerErr)
  end
end

-- === 04. SPLINE, TIME, CAR ROSTER & UI PRIMITIVES ===========================
function STATE.signedSplineDelta(sp, t)
  local d = sp - t
  if d > 0.5 then d = d - 1 end
  if d < -0.5 then d = d + 1 end
  return d
end

function STATE.getTrackKeySafe()
  local id, layout = "default", ""
  pcall(function()
    if ac.getTrackID then id = ac.getTrackID() or "default" end
    if ac.getTrackLayout then layout = ac.getTrackLayout() or "" end
  end)
  local safeId = string.gsub(id, "[^%w_%-]", "_")
  local safeLay = string.gsub(layout, "[^%w_%-]", "_")
  if safeLay ~= "" and safeLay ~= "default" then
    return safeId .. "_" .. safeLay
  end
  return safeId
end

function STATE.loadSavedFinishSp()
  local tk = STATE.getTrackKeySafe()
  local val = string.match(uiStore.finishSpMap or "", tk .. "=([%d%.]+)")
  local num = tonumber(val)
  if num and num > 0.05 and num <= 1.0 then
    STATE.learnedFinishSp = num
    telRec.finishCalibrated = true
  else
    telRec.finishCalibrated = false
  end
end

function STATE.saveLearnedFinishSp(sp, fromServer)
  if sp == nil or sp < 0 or sp > 1.0 then return end
  local effSp = (sp <= 0.05) and 1.0 or sp
  STATE.learnedFinishSp = effSp
  telRec.finishCalibrated = true
  local tk = STATE.getTrackKeySafe()
  local cleaned = string.gsub(uiStore.finishSpMap or "", tk .. "=[^;]*;?", "")
  uiStore.finishSpMap = cleaned .. tk .. "=" .. string.format("%.4f", effSp) .. ";"
  if fromServer then
    telRec.serverNeedsFinish = false
  elseif telRec.serverNeedsFinish then
    telRec.serverNeedsFinish = false
    pfpState.queueCmd("!finish|" .. string.format("%.4f", effSp), true)
  end
end

function telRec.drawCalibrationStrip(x0, y0, w, h, t, overrideMsg)
  local rad = math.max(1, (t.radius or 4) - 2)
  ui.drawRectFilled(vec2(x0, y0), vec2(x0 + w, y0 + h), overrideMsg and t.accentSoft or t.syncingBg, rad)
  ui.drawRect(vec2(x0, y0), vec2(x0 + w, y0 + h), t.accent, rad, 1.0)
  ENGINE.pushFontStyle("small")
  local msg = overrideMsg or "SPLIT CALIBRATION NEEDED — DRIVE TO FINISH LINE"
  local m = ui.measureText(msg)
  ui.setCursor(vec2(x0 + math.max(6, math.floor((w - m.x) * 0.5)), y0 + math.max(2, math.floor((h - m.y) * 0.5))))
  ui.textColored(msg, rgbm(1.0, 0.96, 0.88, 1.0))
  ENGINE.popFontStyle()
end

function STATE.getDynamicSectorTarget(idx)
  local s0 = STATE.targetStartSp or 0
  local s1 = (STATE.learnedFinishSp and STATE.learnedFinishSp > 0.05) and STATE.learnedFinishSp or 1.0
  local span = (s1 > s0) and (s1 - s0) or ((1.0 - s0) + s1)
  if span < 0.05 then span = 1.0 end
  return (s0 + span * (idx / 10.0)) % 1.0
end

function STATE.formatLiveTimer(ms)
  local total = math.max(0, math.floor(ms or 0))
  local m = math.floor(total / 60000)
  local s = math.floor((total % 60000) / 1000)
  local t = math.floor((total % 1000) / 100)
  return string.format("%02d:%02d.%d", m, s, t)
end

STATE.loadSavedFinishSp()

function STATE.formatMsToLapStr(ms)
  local total = math.max(0, math.floor(tonumber(ms) or 0))
  local m = math.floor(total / 60000)
  local s = math.floor((total % 60000) / 1000)
  local rem = total % 1000
  return string.format("%02d:%02d.%03d", m, s, rem)
end

function STATE.saveLeaderboardBucketCache(bucketKey, rev, rows, routeOverride)
  if not bucketKey or bucketKey == "" then return end
  local rId = (routeOverride and routeOverride ~= "") and routeOverride or (STATE.routeId or "default")
  local _, bRevs = STATE.ensureRouteStore(rId)
  local tk = STATE.getTrackKeySafe()
  local rNum = math.max(0, math.floor(tonumber(rev) or 0))
  bRevs[bucketKey] = rNum
  local rowParts = {}
  for i = 1, math.min(10, #(rows or {})) do
    local r = rows[i]
    local safeDrv = string.gsub(r.driver or "Driver", "[|^~;:]", "")
    local safeCar = string.gsub(r.carId or "", "[|^~;:]", "")
    local ms = STATE.parseLapTimeMs(r.time) or 0
    table.insert(rowParts, string.format("%d^%s^%s^%d^%d", i, safeDrv, safeCar, ms, math.floor(r.penMs or 0)))
  end
  local scopeKey = tk .. "@" .. rId
  local entry = string.format("%s|%s|%d|%s", scopeKey, bucketKey, rNum, table.concat(rowParts, ","))
  local raw = string.match(uiStore.finishSpMap or "", "_lbcache=([^;]*)") or ""
  local kept = { entry }
  local prefix = scopeKey .. "|" .. bucketKey .. "|"
  for item in string.gmatch(raw, "([^~]+)") do
    if string.sub(item, 1, #prefix) ~= prefix and #kept < 24 then
      table.insert(kept, item)
    end
  end
  pfpState.setStoreKey("_lbcache", table.concat(kept, "~"))
end

function STATE.loadLeaderboardCacheForTrack()
  local tk = STATE.getTrackKeySafe()
  local raw = string.match(uiStore.finishSpMap or "", "_lbcache=([^;]*)") or ""
  for item in string.gmatch(raw, "([^~]+)") do
    local itemScope, bKey, rStr, rowsCsv = string.match(item, "^([^|]+)|([^|]+)|(%d+)|(.*)$")
    local itemTk, itemRt = string.match(itemScope or "", "^([^@]+)@(.+)$")
    if not itemTk then itemTk, itemRt = itemScope, "default" end
    if itemTk == tk and bKey and bKey ~= "" then
      bKey = STATE.normalizeBucketKey(bKey)
      local listsTbl, bRevs = STATE.ensureRouteStore(itemRt)
      bRevs[bKey] = tonumber(rStr) or 0
      local list = {}
      for rTok in string.gmatch(rowsCsv or "", "([^,]+)") do
        local rk, drv, cId, msStr, penStr = string.match(rTok, "^(%d+)%^([^%^]*)%^([^%^]*)%^(%d+)%^(%d+)$")
        if rk and drv then
          table.insert(list, {
            rank = rk .. ".",
            driver = drv,
            carId = cId or "",
            car = STATE.getCarLabel and STATE.getCarLabel(cId or "") or (cId or ""),
            time = STATE.formatMsToLapStr(tonumber(msStr) or 0),
            penMs = tonumber(penStr) or 0
          })
        end
      end
      if #list > 0 then
        listsTbl[bKey] = list
        STATE.lbReceived = true
      end
    end
  end
end
STATE.loadLeaderboardCacheForTrack()

function NET.requestLeaderboardBucketSync(bucketKey, forceRefresh)
  if not bucketKey or bucketKey == "" then return end
  local rId = STATE.routeId or "default"
  local flightKey = rId .. ":" .. bucketKey
  local nowT = STATE.timer or 0
  if STATE.lbSyncInFlight[flightKey] and (nowT - STATE.lbSyncInFlight[flightKey]) <= 4.0 then return end
  local localRev = forceRefresh and -1 or (STATE.bucketRevs[bucketKey] or 0)
  local srvRev = STATE.serverBucketRevs[bucketKey]
  if not forceRefresh and srvRev and srvRev == localRev and STATE.lists[bucketKey] and #STATE.lists[bucketKey] > 0 then
    return
  end
  STATE.lbSyncInFlight[flightKey] = nowT
  pfpState.queueCmd("!lbsync|" .. bucketKey .. ":" .. tostring(localRev) .. "|" .. rId, false)
end

function NET.requestLeaderboardSearch(bucketKey, query)
  local q = string.gsub(string.gsub(query or "", "^%s*(.-)%s*$", "%1"), "[|;\r\n%c]", "")
  if #q < 2 or not bucketKey or bucketKey == "" then return end
  local rId = STATE.routeId or "default"
  STATE.lbSearch.activeQuery = q
  STATE.lbSearch.bucket = bucketKey
  STATE.lbSearch.routeId = rId
  STATE.lbSearch.rows = {}
  STATE.lbSearch.inFlight = true
  STATE.lbSearch.sentAt = STATE.timer or 0
  STATE.lbSearch.showMyContext = false
  pfpState.queueCmd("!lbsearch|" .. bucketKey .. "|" .. string.sub(q, 1, 20) .. "|" .. rId, true)
end

function STATE.parseGateCsv(csv)
  local p = {}
  for tok in string.gmatch(csv or "", "([^,]+)") do table.insert(p, tonumber(tok)) end
  if #p < 6 then return nil end
  local len = math.sqrt(p[4] * p[4] + p[5] * p[5])
  if len < 0.001 then return nil end
  return { posX = p[1], posY = p[2], posZ = p[3], dirX = p[4] / len, dirZ = p[5] / len, halfWidth = p[6], halfLength = p[7] or 4.0, penaltySec = p[7] or 15.0 }
end

function STATE.isInsideBox3D(pos, box)
  if not (pos and box) then return false end
  if math.abs(pos.y - box.posY) > (box.halfHeight or 4.5) then return false end
  local ox, oz = pos.x - box.posX, pos.z - box.posZ
  local fwd = ox * box.dirX + oz * box.dirZ
  local lat = math.abs(ox * (-box.dirZ) + oz * box.dirX)
  return math.abs(fwd) <= (box.halfLength or 4.0) and lat <= (box.halfWidth or 12.0)
end

STATE.isInsideStartBox3D = STATE.isInsideBox3D

function STATE.getBoxForwardOffset3D(pos, box)
  if not (pos and box) then return 0 end
  return (pos.x - box.posX) * box.dirX + (pos.z - box.posZ) * box.dirZ
end

function STATE.hasAnyStartBox3D()
  if not STATE.gates.routes then return false end
  for _, r in pairs(STATE.gates.routes) do
    if r.startBox then return true end
  end
  return false
end

function STATE.findActiveStartBox3D(pos)
  if not STATE.gates.routes then return nil, nil end
  local curId = STATE.routeId or "default"
  local curRt = STATE.gates.routes[curId]
  if curRt and curRt.startBox and STATE.isInsideBox3D(pos, curRt.startBox) then
    return curRt.startBox, curId
  end
  for rId, r in pairs(STATE.gates.routes) do
    if r.startBox and STATE.isInsideBox3D(pos, r.startBox) then
      return r.startBox, rId
    end
  end
  return curRt and curRt.startBox or nil, curId
end

function STATE.checkGate3DCrossing(prevPos, curPos, gate, allowReverse)
  if not (prevPos and curPos and gate) then return false end
  if math.abs(curPos.y - gate.posY) > 4.5 and math.abs(prevPos.y - gate.posY) > 4.5 then return false end
  local d0 = (prevPos.x - gate.posX) * gate.dirX + (prevPos.z - gate.posZ) * gate.dirZ
  local d1 = (curPos.x - gate.posX) * gate.dirX + (curPos.z - gate.posZ) * gate.dirZ
  local crossed = (d0 < 0 and d1 >= 0) or (allowReverse and d0 >= 0 and d1 < 0)
  if crossed then
    local denom = math.abs(d1 - d0)
    local frac = (denom > 0.00001) and (math.abs(d0) / denom) or 0.5
    local ix = prevPos.x + (curPos.x - prevPos.x) * frac
    local iz = prevPos.z + (curPos.z - prevPos.z) * frac
    local lat = math.abs((ix - gate.posX) * (-gate.dirZ) + (iz - gate.posZ) * gate.dirX)
    return lat <= (gate.halfWidth or 12.0)
  end
  return false
end

function STATE.checkGate3DBackwards(prevPos, curPos, gate)
  if not (prevPos and curPos and gate) then return false end
  if math.abs(curPos.y - gate.posY) > 4.5 and math.abs(prevPos.y - gate.posY) > 4.5 then return false end
  local d0 = (prevPos.x - gate.posX) * gate.dirX + (prevPos.z - gate.posZ) * gate.dirZ
  local d1 = (curPos.x - gate.posX) * gate.dirX + (curPos.z - gate.posZ) * gate.dirZ
  if d0 >= 0 and d1 < 0 then
    local denom = math.abs(d1 - d0)
    local frac = (denom > 0.00001) and (math.abs(d0) / denom) or 0.5
    local ix = prevPos.x + (curPos.x - prevPos.x) * frac
    local iz = prevPos.z + (curPos.z - prevPos.z) * frac
    local lat = math.abs((ix - gate.posX) * (-gate.dirZ) + (iz - gate.posZ) * gate.dirX)
    return lat <= (gate.halfWidth or 12.0)
  end
  return false
end

function STATE.projectSplineGateCsv(sp, fallbackCar)
  if ac.trackProgressToWorldCoordinate then
    local c = ac.trackProgressToWorldCoordinate(sp % 1.0)
    local p0 = ac.trackProgressToWorldCoordinate((sp - 0.0005) % 1.0)
    local p1 = ac.trackProgressToWorldCoordinate((sp + 0.0005) % 1.0)
    if c and p0 and p1 then
      local dx, dz = p1.x - p0.x, p1.z - p0.z
      local len = math.sqrt(dx * dx + dz * dz)
      if len > 0.001 then
        return string.format("%.2f,%.2f,%.2f,%.3f,%.3f,12.0", c.x, c.y, c.z, dx / len, dz / len)
      end
    end
  end
  if fallbackCar and fallbackCar.position and fallbackCar.look then
    local p, lk = fallbackCar.position, fallbackCar.look
    local len = math.sqrt((lk.x or 0) * (lk.x or 0) + (lk.z or 0) * (lk.z or 0))
    if len > 0.001 then
      return string.format("%.2f,%.2f,%.2f,%.3f,%.3f,12.0", p.x, p.y, p.z, (lk.x or 0) / len, (lk.z or 0) / len)
    end
  end
  return nil
end

function STATE.tryAutoCaptureCircuitLoop(car)
  if not STATE.gates.pendingAutoCapture or not STATE.gates.routesMissing or STATE.gates.autoCapturedSent then return end
  if STATE.mode ~= "CIRCUIT" or not (car and car.position and car.look) then return end
  local p, lk = car.position, car.look
  local len = math.sqrt((lk.x or 0) * (lk.x or 0) + (lk.z or 0) * (lk.z or 0))
  if len <= 0.001 then return end
  local gCsv = string.format("%.2f,%.2f,%.2f,%.3f,%.3f,12.0", p.x, p.y, p.z, (lk.x or 0) / len, (lk.z or 0) / len)
  local pkt = "!routeinit|default|" .. gCsv .. "|" .. gCsv .. "|1"
  if #pkt <= 190 then
    STATE.gates.autoCapturedSent = true
    STATE.gates.pendingAutoCapture = false
    pfpState.queueCmd(pkt, false)
  end
end

function STATE.tryAutoCaptureRoute(car)
  if not STATE.gates.pendingAutoCapture or not STATE.gates.routesMissing or STATE.gates.autoCapturedSent then return end
  if STATE.mode == "CIRCUIT" or not telRec.finishCalibrated then return end
  local startSp = STATE.targetStartSp or 0
  local finSp = (STATE.learnedFinishSp and STATE.learnedFinishSp > 0.05) and STATE.learnedFinishSp or 1.0
  local sCsv = STATE.projectSplineGateCsv(startSp, car)
  local fCsv = STATE.projectSplineGateCsv(finSp, car)
  if sCsv and fCsv then
    local pkt = "!routeinit|default|" .. sCsv .. "|" .. fCsv
    if #pkt <= 190 then
      STATE.gates.autoCapturedSent = true
      STATE.gates.pendingAutoCapture = false
      pfpState.queueCmd(pkt, false)
    end
  end
end

function STATE.parseLapTimeMs(s)
  if not s then return nil end
  local m, sc, ms = string.match(s, "^(%d+):(%d+)%.(%d+)$")
  if m and sc and ms then
    return tonumber(m) * 60000 + tonumber(sc) * 1000 + tonumber(ms)
  end
  return nil
end

function STATE.formatGapMs(d)
  if not d or d <= 0 then return "+0.000" end
  local ts = math.floor(d / 1000)
  local ms = d % 1000
  local mn = math.floor(ts / 60)
  local sc = ts % 60
  if mn > 0 then
    return string.format("+%d:%02d.%03d", mn, sc, ms)
  end
  return string.format("+%d.%03d", sc, ms)
end

function STATE.prettifyCarId(id)
  if not id or id == "" then return "Unknown Car" end
  local s = string.gsub(id, "_", " ")
  return string.gsub(" " .. s, "%s%l", string.upper):sub(2)
end

function STATE.refreshCarNames()
  local sim = ac.getSim()
  if not sim then return end
  if sim.carsCount == animState.lastCarNamesCount and (STATE.timer - (animState.lastCarNamesRefresh or -10)) < 2.0 then return end
  animState.lastCarNamesCount = sim.carsCount
  animState.lastCarNamesRefresh = STATE.timer
  for i = 0, sim.carsCount - 1 do
    local cid = ac.getCarID(i)
    if cid and cid ~= "" then
      local cn = ac.getCarName(i)
      if cn and cn ~= "" then
        STATE.carLabels[string.lower(cid)] = cn
      end
    end
  end
end

function STATE.getCarLabel(id)
  if not id or id == "" then return "Select Car" end
  if id == "00" then return "Unknown" end
  local resolved = STATE.resolveCarModel(id)
  local effId = (resolved ~= "") and resolved or id
  local l = string.lower(effId)
  if STATE.carLabels[l] and STATE.carLabels[l] ~= "" then
    return STATE.carLabels[l]
  end
  return STATE.prettifyCarId(effId)
end

function STATE.ensureCar(id, grp, isActiveRoster)
  if not id or id == "" then return end
  local l = string.lower(id)
  if grp and grp ~= "" then
    STATE.carGroups[l] = grp
  end
  local foundAll = false
  for _, e in ipairs(STATE.carOrder) do
    if string.lower(e) == l then foundAll = true break end
  end
  if not foundAll then
    table.insert(STATE.carOrder, id)
  end
  if isActiveRoster then
    local foundAct = false
    for _, e in ipairs(STATE.activeCarOrder) do
      if string.lower(e) == l then foundAct = true break end
    end
    if not foundAct then
      table.insert(STATE.activeCarOrder, id)
      animState.cachedGrpOrder = nil
    end
  end
  local pref = STATE.getCarBucketPrefix(id)
  if pref ~= "" then
    if not STATE.lists[pref] then STATE.lists[pref] = {} end
    if not STATE.lists[pref .. "_ss"] then STATE.lists[pref .. "_ss"] = {} end
  end
end
STATE.loadCarRegistryCache()


function STATE.getCarGroupLabel(id)
  if not id or id == "" then return "Other" end
  return STATE.carGroups[string.lower(id)] or "Other"
end

function STATE.getGroupedCars()
  local listSrc = (#STATE.activeCarOrder > 0) and STATE.activeCarOrder or STATE.carOrder
  if animState.cachedGrpOrder and animState.cachedGrpCount == #listSrc then
    return animState.cachedGrpOrder, animState.cachedByGrp
  end
  local grpOrder, byGrp = {}, {}
  for _, cid in ipairs(listSrc) do
    local g = STATE.getCarGroupLabel(cid)
    if not byGrp[g] then
      byGrp[g] = {}
      table.insert(grpOrder, g)
    end
    table.insert(byGrp[g], cid)
  end
  table.sort(grpOrder)
  animState.cachedGrpOrder, animState.cachedByGrp, animState.cachedGrpCount = grpOrder, byGrp, #listSrc
  return grpOrder, byGrp
end
function UI.isHovered(x, y, w, h)
  local mp = ui.mousePos()
  return mp.x >= x and mp.x <= (x + w) and mp.y >= y and mp.y <= (y + h)
end

function UI.isClicked(x, y, w, h)
  return ui.mouseClicked(ui.MouseButton.Left) and UI.isHovered(x, y, w, h)
end

function NET.parseProg(raw)
  local c, f, b, g, rest = string.match(raw or "", "^([^;]*);([^;]*);([^;]*);([^;]*);(.*)$")
  if not c or c == "" then
    return { count = "1", first = "N/A", best = "N/A", gain = "0.0s", hist = "Loading...", ideal = nil, bestSplits = nil }
  end
  local p = {}
  for tok in string.gmatch((rest or "") .. ";", "([^;]*);") do table.insert(p, tok) end
  local h = p[1] or ""
  local ideal = (p[2] and p[2] ~= "") and p[2] or nil
  local bSplits = nil
  if p[3] and p[3] ~= "" then
    bSplits = {}
    for numStr in string.gmatch(p[3], "([^,]+)") do
      table.insert(bSplits, tonumber(numStr) or 0)
    end
  end
  return { count = c, first = f, best = b, gain = g, hist = h, ideal = ideal, bestSplits = bSplits }
end

function NET.makePlaceholderStat(row, rk, fMs, stLbl, isLeg, progRaw)
  local rMs = STATE.parseLapTimeMs(row.time) or 0
  local secs = {}
  for i = 1, 9 do
    secs[i] = { label = "S" .. i, delta = 0 }
  end
  return {
    isLegacy = isLeg and true or false,
    isLoading = not isLeg,
    driver = row.driver, car = row.car, subtitle = row.car .. " | " .. stLbl,
    time = row.time, gap = (rk == 1) and "LEADER" or STATE.formatGapMs(rMs - (fMs or rMs)),
    launchStart = STATE.standingFilter and "Yes" or "No", zeroToHundred = "...",
    topSpeed = "...", avgSpeed = "...", fullThrottle = "...", braking = "...", coasting = "...",
    handbrakeTime = "...", airTime = "...", dirtTime = "...", maxLatG = "...", maxBrakeG = "...",
    slideTime = "...", gearShifts = "...", maxRpm = "...", limiterTime = "...",
    damage = "...", tireInfo = "...", tireTemp = "...", fuelUsed = "...", assistsInput = "...",
    weather = "...", temps = "...", wind = "...", grip = "...", spins = "...",
    runDate = "...", prog = NET.parseProg(progRaw), sectors = secs
  }
end

function UI.drawAccentCard(pX, y, cW, h, T)
  ui.drawRectFilled(vec2(pX, y), vec2(pX + cW, y + h), T.cardBg, T.cardRadius)
  ui.drawRectFilled(vec2(pX, y + 3), vec2(pX + 3, y + h - 3), T.accent, 1.5)
end

function NET.markTx()
  NET.txHoldUntil = (STATE.timer or 0) + 1.15
end

function NET.markRx()
  NET.rxHoldUntil = (STATE.timer or 0) + 1.15
end

function NET.getDataLinkState()
  local nowT = STATE.timer or 0
  local txBusy = (nowT < (NET.txHoldUntil or 0))
    or (pfpState.masterQueue ~= nil and #pfpState.masterQueue > 0)
    or (pfpState.socSyncInFlight == true) or (SOCIAL.searchInFlight == true)
    or (STATE.lbSyncInFlight ~= nil and next(STATE.lbSyncInFlight) ~= nil)
  local rxBusy = (nowT < (NET.rxHoldUntil or 0))
    or (pfpState.inboundBuf ~= nil and next(pfpState.inboundBuf) ~= nil)
  return (txBusy or rxBusy), txBusy, rxBusy
end

function NET.isDataLinkActive()
  local active = NET.getDataLinkState()
  return active
end

function UI.drawDataLinkIcon(x, y, h, t)
  local active, txOn, rxOn = NET.getDataLinkState()
  if not active then return 0 end
  local tr = ENGINE.getActiveThemeRenderer()
  if tr and tr.dataLink then
    return tr.dataLink(x, y, h, txOn, rxOn, t) or 22
  end
  local cx = x + 11
  local cy = y + math.floor(h * 0.5)
  local r = math.max(4.5, math.min(5.8, (h - 8) * 0.5))
  local headAng = ((STATE.timer or 0) * 6.2) % (math.pi * 2)

  local cA = txOn and t.accent or t.gainText
  local cB = (txOn and rxOn) and t.gainText or cA

  local segs = 16
  local step = (math.pi * 2) / segs
  for i = 0, segs - 1 do
    local frac = (i + 1) / segs
    local a0 = headAng - (segs - i) * step
    local a1 = a0 + step
    local fade = frac * frac
    local col = rgbm(
      cA.r + (cB.r - cA.r) * frac,
      cA.g + (cB.g - cA.g) * frac,
      cA.b + (cB.b - cA.b) * frac,
      0.06 + fade * 0.94
    )
    ui.drawLine(
      vec2(cx + math.cos(a0) * r, cy + math.sin(a0) * r),
      vec2(cx + math.cos(a1) * r, cy + math.sin(a1) * r),
      col, 1.8
    )
  end
  return 22
end

function STATE.hasValidTrackSpline()
  local sim = ac.getSim and ac.getSim() or nil
  if sim and sim.trackLengthM and sim.trackLengthM > 25.0 then return true end
  local car = STATE.getCar()
  if car and (car.splinePosition or 0) > 0.0005 then return true end
  return false
end

STATE.SPLIT_AUTO_PREF = {
  STAGE    = "SPLINE",
  CIRCUIT  = "CP",
  DRAG     = "CP",
  DRIFT    = "CP",
  FREEROAM = "CP"
}

function STATE.resolveSplitStrategy()
  local activeRt = STATE.gates.routes and STATE.gates.routes[STATE.routeId or "default"] or nil
  local cps = activeRt and activeRt.checkpoints or nil
  local cpCount = cps and math.min(24, #cps) or 0
  local rtSp = activeRt and string.upper(activeRt.splitMode or "INHERIT") or "INHERIT"
  local trkSp = string.upper(STATE.splitMode or "AUTO")
  local effMode = (rtSp == "CP" or rtSp == "SPLINE") and rtSp or trkSp
  if effMode == "AUTO" then
    local disc = (activeRt and activeRt.routeMode and activeRt.routeMode ~= "DEFAULT") and string.upper(activeRt.routeMode) or (STATE.mode or "STAGE")
    effMode = STATE.SPLIT_AUTO_PREF[disc] or "CP"
  end

  if effMode == "CP" and cpCount > 0 then
    return { kind = "CP", count = cpCount, cumArr = (telRec.cpSplits or {}), prefix = "CP", isCalibrated = true }
  end
  if STATE.hasValidTrackSpline() then
    return { kind = "SPLINE", count = 9, cumArr = (telRec.sectors or {}), prefix = nil, isCalibrated = (telRec.finishCalibrated == true) }
  end
  return { kind = "NONE", count = 0, cumArr = {}, prefix = nil, isCalibrated = true }
end

function STATE.getSplitGridLayout(count, singleRowH)
  if count <= 0 then return 0, 0, 0 end
  local rows = (count > 9) and 2 or 1
  local perRow = math.ceil(count / rows)
  local totalH = (rows == 1) and singleRowH or (singleRowH * 2 + 3)
  return rows, perRow, totalH
end

function UI.drawSectorGridCells(x0, y0, w, h, smallH, t, opts)
  opts = opts or {}
  local strat = STATE.resolveSplitStrategy()
  local count, cpPrefix = strat.count, strat.prefix
  if count <= 0 then return end
  local eval = STATE.getSplitDeltaEval(strat)
  local gap = opts.gap or 4
  local rows = (count > 9) and 2 or 1
  local perRow = math.ceil(count / rows)
  local cellH = (rows == 1) and h or math.max(18, math.floor((h - 3) / 2))
  local rad = opts.radius or 1
  local prefix = cpPrefix or (opts.prefix or "0")
  for s = 1, count do
    local cData = eval.cells[s]
    local rIdx = math.floor((s - 1) / perRow)
    local cIdx = (s - 1) % perRow
    local colsInThisRow = (rIdx == rows - 1) and (count - rIdx * perRow) or perRow
    local boxW = math.floor((w - gap * (colsInThisRow - 1)) / colsInThisRow)
    local bx = x0 + cIdx * (boxW + gap)
    local by = y0 + rIdx * (cellH + 3)
    local hit, splitVal, delta, isF = cData.hit, cData.segVal, cData.segDelta, cData.isFaster
    local bgCol = not hit and t.secIdleBg or (isF and t.secFastBg or t.secSlowBg)
    local txCol = not hit and t.secIdleTx or (isF and (opts.fastTx or t.secFastTx) or (opts.slowTx or t.secSlowTx))
    ui.drawRectFilled(vec2(bx, by), vec2(bx + boxW, by + cellH), bgCol, rad)
    if opts.showBorder ~= false then
      ui.drawRect(vec2(bx, by), vec2(bx + boxW, by + cellH), hit and t.accent or t.btnBorder, rad, 1.0)
    end
    if opts.leftAccent then
      ui.drawRectFilled(vec2(bx, by), vec2(bx + 2.5, by + cellH), not hit and t.btnBorder or (isF and t.accent or opts.leftAccent), 0)
    end
    ui.setCursor(vec2(bx + (opts.leftAccent and 5 or 3), by + 2))
    ui.textColored(prefix .. s, hit and (opts.lblHitCol or t.accent) or (opts.lblIdleCol or t.textMuted))
    ui.setCursor(vec2(bx + (opts.leftAccent and 5 or 3), by + 2 + smallH))
    ui.textColored(not hit and "--" or (delta and string.format("%+.2f", delta) or string.format("%.2f", splitVal)), txCol)
  end
end

function UI.drawMiniWeatherIcon(cx, cy, wId, col, scale)
  local s = scale or 1.0
  local th = 1.3 * s
  if wId == 15 or wId == 30 then
    ui.drawCircle(vec2(cx, cy), 4.8 * s, col, 16, th)
    for a = 0, 7 do
      local ang = a * (math.pi / 4)
      ui.drawLine(vec2(cx + math.cos(ang) * (6.8 * s), cy + math.sin(ang) * (6.8 * s)), vec2(cx + math.cos(ang) * (9.5 * s), cy + math.sin(ang) * (9.5 * s)), col, 1.15 * s)
    end
  elseif wId >= 0 and wId <= 2 then
    ui.drawCircle(vec2(cx - 2 * s, cy - 3 * s), 3.6 * s, col, 12, 1.1 * s)
    ui.drawRectFilled(vec2(cx - 6.5 * s, cy - 2 * s), vec2(cx + 6.5 * s, cy + 1.5 * s), col, 2)
    ui.drawLine(vec2(cx + 1.5 * s, cy + 1 * s), vec2(cx - 2 * s, cy + 4.5 * s), col, 1.5 * s)
    ui.drawLine(vec2(cx - 2 * s, cy + 4.5 * s), vec2(cx + 1.5 * s, cy + 4.5 * s), col, 1.5 * s)
    ui.drawLine(vec2(cx + 1.5 * s, cy + 4.5 * s), vec2(cx - 2 * s, cy + 8.5 * s), col, 1.5 * s)
  elseif wId >= 3 and wId <= 14 then
    ui.drawCircle(vec2(cx - 2.5 * s, cy - 3.5 * s), 3.8 * s, col, 12, 1.1 * s)
    ui.drawRectFilled(vec2(cx - 7.5 * s, cy - 3 * s), vec2(cx + 7.5 * s, cy + 1 * s), col, 2)
    ui.drawLine(vec2(cx - 4 * s, cy + 3 * s), vec2(cx - 6 * s, cy + 8 * s), col, 1.3 * s)
    ui.drawLine(vec2(cx + 0.5 * s, cy + 3 * s), vec2(cx - 1.5 * s, cy + 8 * s), col, 1.3 * s)
    ui.drawLine(vec2(cx + 5 * s, cy + 3 * s), vec2(cx + 3 * s, cy + 8 * s), col, 1.3 * s)
  elseif wId == 20 or wId == 21 or wId == 31 then
    ui.drawLine(vec2(cx - 8 * s, cy - 4 * s), vec2(cx + 8 * s, cy - 4 * s), col, th)
    ui.drawLine(vec2(cx - 6 * s, cy),         vec2(cx + 9 * s, cy),         col, th)
    ui.drawLine(vec2(cx - 8 * s, cy + 4 * s), vec2(cx + 6 * s, cy + 4 * s), col, th)
  else
    ui.drawCircle(vec2(cx - 3 * s, cy - 2 * s), 4.5 * s, col, 14, th)
    ui.drawRectFilled(vec2(cx - 7.5 * s, cy - 0.5 * s), vec2(cx + 8.5 * s, cy + 4.5 * s), col, 2)
  end
end

function UI.drawPair(x, y, cW, lbl, val, vCol)
  local T = ENGINE.getTheme()
  ui.setCursor(vec2(x, y))
  ENGINE.pushHudFont("small")
  ui.textColored(lbl, T.textMuted)
  ui.setCursor(vec2(x + cW - 96, y))
  ui.textColored(val, vCol or T.textPrimary)
  ENGINE.popHudFont()
end

function UI.drawBtn(pos, sz, lbl, act, role)
  local T = ENGINE.getTheme()
  local fRole = role or "main"
  ENGINE.pushHudFont(fRole)
  local m = ui.measureText(lbl)
  local fW = math.max(sz.x, math.ceil(m.x) + 16)
  local fH = math.max(sz.y, math.ceil(m.y) + 8)
  local hov = UI.isHovered(pos.x, pos.y, fW, fH)
  local bKey = lbl
  local hProg = hov and 1.0 or 0.0
  if uiStore.animButtons then
    local prev = animState.btnHover[bKey] or 0
    local dt = (ac.getDeltaT and ac.getDeltaT()) or 0.016
    local tr = ENGINE.getActiveThemeRenderer()
    local rate = (tr and tr.hoverRate) or 16
    hProg = prev + (hProg - prev) * math.min(1, dt * rate)
    animState.btnHover[bKey] = hProg
  end
  local bg = act and T.btnActive or (hov and T.btnHover or T.btnBg)
  local bd = act and T.accent or (hov and T.btnHoverBorder or T.btnBorder)
  local tx = (act or hov) and T.titleText or T.textPrimary
  ui.drawRectFilled(pos, pos + vec2(fW, fH), bg, T.cardRadius)
  if uiStore.animButtons and not act and hProg > 0.02 then
    ui.drawRectFilled(pos + vec2(1, 1), pos + vec2(1 + (fW - 2) * hProg, fH - 1), T.accentSoft, T.cardRadius)
  end
  ui.drawRect(pos, pos + vec2(fW, fH), bd, T.cardRadius, act and 1.2 or 1)
  ui.setCursor(pos + vec2(8, math.max(2, math.floor((fH - m.y) * 0.5))))
  ui.textColored(lbl, tx)
  ENGINE.popHudFont()
  return (hov and ui.mouseClicked(ui.MouseButton.Left)), fW, fH
end

-- === 05. TELEMETRY INSPECTOR WINDOW =========================================
function TEL.drawCardBox(pX, y, cW, h, title, lX)
  local t = ENGINE.getTheme()
  local tr = ENGINE.getActiveThemeRenderer()
  if tr and tr.telCard then
    tr.telCard(pX, y, cW, h, title, lX, t)
    return
  end
  local r = math.max(0, t.radius - 2)
  ui.drawRectFilled(vec2(pX, y), vec2(pX + cW, y + h), t.cardBg, r)
  ui.drawRectFilled(vec2(pX, y + 3), vec2(pX + 2.5, y + h - 3), t.accent, 1)
  ui.setCursor(vec2(lX, y + 4))
  ENGINE.pushFontStyle("main")
  ui.textColored(title, t.cardTitle)
  ENGINE.popFontStyle()
end

function TEL.parseNum(raw)
  local m = string.match(tostring(raw or ""), "%-?%d+%.?%d*")
  return m and tonumber(m) or 0
end

function TEL.drawGForceScope(cx, cy, rad, latG, brkG, t)
  ui.drawCircleFilled(vec2(cx, cy), rad, t.btnBg, 22)
  ui.drawCircle(vec2(cx, cy), rad, t.btnBorder, 22, 1.0)
  ui.drawCircle(vec2(cx, cy), math.floor(rad * 0.5), rgbm(t.btnBorder.r, t.btnBorder.g, t.btnBorder.b, 0.5), 18, 1.0)
  ui.drawLine(vec2(cx - rad, cy), vec2(cx + rad, cy), t.btnBorder, 1.0)
  ui.drawLine(vec2(cx, cy - rad), vec2(cx, cy + rad), t.btnBorder, 1.0)
  local nx = math.min(1.0, math.max(0, latG) / 1.8) * (rad - 3)
  local ny = math.min(1.0, math.max(0, brkG) / 1.8) * (rad - 3)
  local pt = vec2(cx + nx, cy - ny)
  ui.drawLine(vec2(cx, cy), pt, t.accent, 1.6)
  ui.drawCircleFilled(pt, 3.2, t.gold, 10)
end

TEL.detailsOpen = false

function TEL.drawKpiTile(x, y, w, h, topLbl, bigVal, subLbl, valCol, t)
  local r = math.max(1, (t.radius or 4) - 2)
  ui.drawRectFilled(vec2(x, y), vec2(x + w, y + h), t.btnBg, r)
  ui.drawRectFilled(vec2(x, y), vec2(x + w, y + 2), valCol, 0)
  ENGINE.pushFontStyle("small")
  ui.setCursor(vec2(x + 7, y + 5)); ui.textColored(topLbl, t.textMuted)
  ENGINE.popFontStyle()
  ENGINE.pushFontStyle("title")
  ui.setCursor(vec2(x + 7, y + 19)); ui.textColored(bigVal, valCol)
  ENGINE.popFontStyle()
  if subLbl and subLbl ~= "" then
    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(x + 7, y + h - 15)); ui.textColored(subLbl, t.textMuted)
    ENGINE.popFontStyle()
  end
end

function TEL.drawTelemetryWindow()
  if not TEL.winOpen or not TEL.selectedRunStat then
    animState.telHeight = 128
    return
  end
  local t = ENGINE.getTheme()
  local st = TEL.selectedRunStat
  local totalSplits = #(st.sectors or {})
  local splitRows = (totalSplits > 9) and 2 or 1
  local wrapW = 488 - 20
  local headTxt = (st.debriefHead and st.debriefHead ~= "") and st.debriefHead
    or string.format("Clean run completed in %s (%s full throttle).", tostring(st.time), tostring(st.fullThrottle))
  local subTxt = (st.debriefSub and st.debriefSub ~= "") and st.debriefSub
    or string.format("%s clean runs in this car — personal best %s (%s gained).",
      tostring(st.prog and st.prog.count or "1"), tostring(st.prog and st.prog.best or st.time), tostring(st.prog and st.prog.gain or "0.0s"))
  ENGINE.pushFontStyle("title")
  local headH = ui.measureText(headTxt, wrapW).y
  ENGINE.popFontStyle()
  ENGINE.pushFontStyle("main")
  local subH = ui.measureText(subTxt, wrapW).y
  ENGINE.popFontStyle()
  local debriefH = math.max(76, 23 + headH + 4 + subH + 10)
  local card3H = (totalSplits == 0) and 42 or ((splitRows == 2) and 168 or 110)
  local baseH = 46 + 124 + 8 + debriefH + 8 + card3H + 8 + 26 + 10
  local targetH = st.isLoading and 128 or (st.isLegacy and 212 or (baseH + (TEL.detailsOpen and 206 or 0)))

  if uiStore.animTel then
    local dt = (ac.getDeltaT and ac.getDeltaT()) or 0.016
    animState.telHeight = animState.telHeight + (targetH - animState.telHeight) * math.min(1, dt * 14)
    if math.abs(targetH - animState.telHeight) < 1.5 then animState.telHeight = targetH end
  else
    animState.telHeight = targetH
  end
  local tSz = vec2(512, math.floor(animState.telHeight))
  local mp = ui.mousePos()

  local inH = mp.x >= TEL.winPos.x and mp.x <= (TEL.winPos.x + tSz.x - 32)
          and mp.y >= TEL.winPos.y and mp.y <= (TEL.winPos.y + 28)
  if inH and ui.mouseClicked(ui.MouseButton.Left) then
    TEL.dragging = true
    TEL.dragOffset = mp - TEL.winPos
  end
  if TEL.dragging then
    if ui.mouseDown(ui.MouseButton.Left) then
      TEL.winPos = mp - TEL.dragOffset
      uiStore.telX, uiStore.telY = TEL.winPos.x, TEL.winPos.y
    else
      TEL.dragging = false
    end
  end

  ENGINE.drawWinFrame(TEL.winPos, tSz)
  ui.setCursor(TEL.winPos + vec2(12, 6))
  ENGINE.pushFontStyle("title")
  ui.textColored("[RUN TELEMETRY] " .. st.driver, t.accent)
  ENGINE.popFontStyle()

  local dispSub = st.subtitle or st.car
  if st.isLoading then
    dispSub = st.car .. " | Loading telemetry" .. string.rep(".", (math.floor(STATE.timer * 3) % 3) + 1)
  end
  ui.setCursor(TEL.winPos + vec2(12, 26))
  ENGINE.pushFontStyle("small")
  ui.textColored(dispSub, st.isLoading and t.accent or t.textMuted)
  ENGINE.popFontStyle()

  if UI.drawBtn(TEL.winPos + vec2(tSz.x - 32, 6), vec2(24, 20), "X", false, "small") then
    TEL.winOpen = false
    NET.lastStatKey = ""
    return
  end

  local pX, cW = TEL.winPos.x + 12, tSz.x - 24
  local hW = math.floor((cW - 16) / 2)
  local lX, rX = pX + 10, pX + hW + 14
  local y1 = TEL.winPos.y + 46

  if st.isLoading then
    UI.drawAccentCard(pX, y1, cW, 68, t)
    ui.setCursor(vec2(lX + 4, y1 + 14))
    ENGINE.pushFontStyle("main")
    ui.textColored("Fetching run telemetry" .. string.rep(".", (math.floor(STATE.timer * 3) % 3) + 1), t.accent)
    ENGINE.popFontStyle()
    ui.setCursor(vec2(lX + 4, y1 + 38))
    ENGINE.pushFontStyle("small")
    ui.textColored("Run Time: " .. (st.time or "--") .. "   |   Gap: " .. (st.gap or "--"), t.textMuted)
    ENGINE.popFontStyle()
    return
  end

  if st.isLegacy then
    TEL.drawCardBox(pX, y1, cW, 66, "1. LEGACY RUN SUMMARY", lX)
    UI.drawPair(lX, y1 + 20, hW, "Run Time:", st.time, t.gold)
    UI.drawPair(rX, y1 + 20, hW, "Gap to #1:", st.gap, t.gapText)
    UI.drawPair(lX, y1 + 35, hW, "Launch Start:", st.launchStart)
    ui.setCursor(vec2(lX, y1 + 50))
    ENGINE.pushFontStyle("small")
    ui.textColored("Recorded before telemetry v1.3.0 (sensor metrics unavailable).", t.textMuted)
    ENGINE.popFontStyle()
    UI.drawAccentCard(pX, y1 + 74, cW, 74, t)
    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(lX, y1 + 79)); ui.textColored("RACE ENGINEER DEBRIEF", t.cardTitle)
    ui.setCursor(vec2(lX, y1 + 96)); ui.textWrapped(st.debriefSub or st.debriefHead or "Legacy run logged prior to sensor telemetry.", lX + cW - 20)
    ENGINE.popFontStyle()
    return
  end
  TEL.inspectRefMode = TEL.inspectRefMode or "car"
  local refSplits, inspectRefTag, benchTargetMs = STATE.getLiveBenchmark(st.carId, TEL.inspectRefMode)

  -- Theoretical Best across all splits + final leg to finish line
  local runTotalMs = STATE.parseLapTimeMs(st.time) or 0
  local curSumMs, theoSplitsMs, refSumMs, anySplit = 0, 0, 0, false
  if st.sectors and #st.sectors > 0 then
    for idx, sec in ipairs(st.sectors) do
      local curS = sec.time or 0
      local refS = (refSplits and refSplits[idx] and refSplits[idx] > 0) and refSplits[idx] or nil
      if curS > 0 then
        anySplit = true
        local curMs = math.floor(curS * 1000 + 0.5)
        curSumMs = curSumMs + curMs
        local bestMs = (refS and refS < curS) and math.floor(refS * 1000 + 0.5) or curMs
        theoSplitsMs = theoSplitsMs + bestMs
      end
      if refS then refSumMs = refSumMs + math.floor(refS * 1000 + 0.5) end
    end
  end
  local effBenchMs = (benchTargetMs and benchTargetMs > 0) and benchTargetMs or refSumMs
  local theoMs = theoSplitsMs
  if anySplit and runTotalMs > curSumMs then
    local curFinalMs = runTotalMs - curSumMs
    local refFinalMs = (effBenchMs > refSumMs and refSumMs > 0) and (effBenchMs - refSumMs) or curFinalMs
    theoMs = theoSplitsMs + math.min(curFinalMs, refFinalMs)
  end

  -- Card 1: Run Hero, 4-Row Benchmark Ledger & 4-Column Conditions Bar
  TEL.drawCardBox(pX, y1, cW, 124, "1. RUN SUMMARY & BENCHMARK", lX)
  local splitX = pX + math.floor(cW * 0.53)
  local bX, bW = splitX + 10, (pX + cW - 10) - (splitX + 10)
  local condY = y1 + 88

  -- Left Hero Column (strictly clipped to left of splitX and above condY)
  ui.pushClipRect(vec2(lX, y1 + 19), vec2(splitX - 6, condY - 1), true)
  ENGINE.pushFontStyle("small")
  local isLeader = (st.gap == "LEADER")
  local gapBadge = isLeader and "LEADER" or ("GAP " .. tostring(st.gap))
  local gbW = ui.measureText(gapBadge).x + 10
  ui.drawRectFilled(vec2(lX, y1 + 20), vec2(lX + gbW, y1 + 34), isLeader and t.fastBg or t.slowBg, 2)
  ui.setCursor(vec2(lX + 5, y1 + 20)); ui.textColored(gapBadge, isLeader and t.gainText or t.gapText)

  local aPart, iPart = string.match(tostring(st.assistsInput or ""), "^([^|]+)%s*|%s*(.+)$")
  local isRaw = (string.upper(aPart or "RAW") == "RAW" or string.upper(aPart or "") == "OFF")
  local pillTxt = string.format("[%s] [%s]", string.upper(iPart or "WHEEL"), isRaw and "RAW" or string.upper(aPart or ""))
  local pillX = lX + gbW + 6
  local pillW = ui.measureText(pillTxt).x + 8
  ui.drawRectFilled(vec2(pillX, y1 + 20), vec2(pillX + pillW, y1 + 34), isRaw and t.accentSoft or t.btnBg, 2)
  ui.setCursor(vec2(pillX + 4, y1 + 20)); ui.textColored(pillTxt, isRaw and t.gold or t.textMuted)
  ENGINE.popFontStyle()

  ENGINE.pushFontStyle("huge")
  ui.setCursor(vec2(lX, y1 + 30)); ui.textColored(st.time or "--:--.---", t.gold)
  ENGINE.popFontStyle()
  ui.popClipRect()

  -- Right 4-Row Benchmark & Speed Ledger
  local idealDisp = (st.prog and st.prog.ideal and st.prog.ideal ~= "") and st.prog.ideal
    or ((anySplit and theoMs > 0) and STATE.formatMsToLapStr(theoMs) or "--:--.---")
  ui.drawLine(vec2(splitX, y1 + 22), vec2(splitX, condY - 4), t.btnBorder, 1.0)
  UI.drawPair(bX, y1 + 22, bW, inspectRefTag .. ":", (effBenchMs > 0) and STATE.formatMsToLapStr(effBenchMs) or "--:--.---", t.accent)
  UI.drawPair(bX, y1 + 38, bW, "Personal Ideal:", idealDisp, t.gainText)
  UI.drawPair(bX, y1 + 54, bW, "Top Speed:", tostring(st.topSpeed), t.titleText)
  UI.drawPair(bX, y1 + 70, bW, "Avg Speed:", tostring(st.avgSpeed), t.textPrimary)

  -- Bottom 4-Column Conditions Grid
  ui.drawLine(vec2(lX, condY), vec2(pX + cW - 10, condY), rgbm(1, 1, 1, 0.10), 1.0)
  local wSpd = TEL.parseNum(st.wind)
  local wDeg = tonumber(string.match(tostring(st.wind or ""), "%((%d+)")) or 0
  local hasLaunch = (st.launchStart == "Yes") and (st.zeroToHundred ~= "N/A (Rolling)")
  local condCols = {
    { k = "GRIP",        v = tostring(st.grip), col = t.gainText },
    { k = "AIR / TRACK", v = tostring(st.temps), col = t.titleText },
    { k = "CONDITIONS",  v = string.format("%s • %d km/h %s", tostring(st.weather), wSpd, APPS.degToCompass(wDeg)), col = t.textPrimary },
    { k = hasLaunch and "0-100 SPRINT" or "START TYPE", v = hasLaunch and tostring(st.zeroToHundred) or "Rolling Start", col = t.accent }
  }
  local cColW = math.floor((cW - 20) / 4)
  ENGINE.pushFontStyle("small")
  for idx, cc in ipairs(condCols) do
    local cx = lX + (idx - 1) * cColW
    ui.setCursor(vec2(cx, condY + 4));  ui.textColored(cc.k, t.textMuted)
    ui.setCursor(vec2(cx, condY + 18)); ui.textColored(cc.v, cc.col)
  end
  ENGINE.popFontStyle()

  -- Card 2: Dedicated Race Engineer Debrief Section
  local y2 = y1 + 132
  TEL.drawCardBox(pX, y2, cW, debriefH, "2. RACE ENGINEER DEBRIEF", lX)
  ENGINE.pushFontStyle("title")
  ui.setCursor(vec2(lX, y2 + 23)); ui.textWrapped(headTxt, lX + cW - 20)
  ENGINE.popFontStyle()
  ENGINE.pushFontStyle("main")
  ui.setCursor(vec2(lX, y2 + 23 + headH + 4)); ui.textWrapped(subTxt, lX + cW - 20)
  ENGINE.popFontStyle()

  -- Card 3: Open-Canvas Divergent Split Delta Chart
  local y3 = y2 + debriefH + 8
  local card3Title = (totalSplits == 0)
    and "3. SPLIT-BY-SPLIT DELTAS (SINGLE-GATE ROUTE)"
    or string.format("3. WHERE THE TIME WENT  (%s)", inspectRefTag)
  TEL.drawCardBox(pX, y3, cW, card3H, card3Title, lX)

  if totalSplits > 0 then
    if UI.isHovered(lX, y3 + 16, cW - 20, card3H - 20) then
      if ui.setTooltip and not UI.splitRefMenu.open then
        ui.setTooltip(inspectRefTag .. " — Right-click to switch")
      end
      if ui.mouseClicked(ui.MouseButton.Right) then
        UI.openSplitRefMenu("tel")
      end
    end

    local perRow = math.ceil(totalSplits / splitRows)
    local rowH = (splitRows == 2) and 68 or 82
    for idx, sec in ipairs(st.sectors) do
      local rIdx = math.floor((idx - 1) / perRow)
      local cIdx = (idx - 1) % perRow
      local colsInRow = (rIdx == splitRows - 1) and (totalSplits - rIdx * perRow) or perRow
      local colW = math.floor((cW - 20) / colsInRow)
      local bx = lX + cIdx * colW
      local by = y3 + 20 + rIdx * (rowH + 4)
      local zeroY = by + math.floor((rowH - 22) * 0.5)

      -- Continuous subtle baseline across chart
      ui.drawLine(vec2(bx, zeroY), vec2(bx + colW, zeroY), rgbm(1, 1, 1, 0.16), 1.0)
      if cIdx > 0 then
        ui.drawLine(vec2(bx, by + 4), vec2(bx, by + rowH - 22), rgbm(1, 1, 1, 0.05), 1.0)
      end

      local hasVal = (sec.time or 0) > 0
      local refSp = (refSplits and refSplits[idx] and refSplits[idx] > 0) and refSplits[idx] or nil
      local isIdealCmp = false
      if hasVal and refSp and math.abs(sec.time - refSp) < 0.005 and inspectRefTag == "VS MY PB" then
        local idealSp = st.prog and st.prog.bestSplits and st.prog.bestSplits[idx] or nil
        if idealSp and idealSp > 0 then
          refSp = idealSp
          isIdealCmp = true
        end
      end
      local delta = (hasVal and refSp) and (sec.time - refSp) or 0
      local isBench = hasVal and refSp and (math.abs(delta) < 0.005)
      local isF = not (hasVal and refSp and delta > 0.005)

      ENGINE.pushFontStyle("small")
      if hasVal and refSp and not isBench then
        local maxBarH = math.max(8, math.floor((rowH - 36) * 0.5))
        local mag = math.max(4, math.min(maxBarH, math.floor((math.abs(delta) / 0.70) * maxBarH + 0.5)))
        local dStr = string.format("%+.2f", delta)
        local dW = ui.measureText(dStr).x
        local barPad = math.max(8, math.floor(colW * 0.24))
        if delta < 0 then
          ui.drawRectFilled(vec2(bx + barPad, zeroY + 1), vec2(bx + colW - barPad, zeroY + 1 + mag), t.gainText, 1)
          ui.setCursor(vec2(bx + math.max(2, math.floor((colW - dW) * 0.5)), zeroY + mag + 2))
          ui.textColored(dStr, t.gainText)
        else
          ui.drawRectFilled(vec2(bx + barPad, zeroY - mag), vec2(bx + colW - barPad, zeroY), t.gapText, 1)
          ui.setCursor(vec2(bx + math.max(2, math.floor((colW - dW) * 0.5)), math.max(by, zeroY - mag - 13)))
          ui.textColored(dStr, t.gapText)
        end
      elseif hasVal then
        -- Benchmark / Uncompared Split: crisp centered duration pill above baseline
        local tStr = string.format("%.2fs", sec.time)
        local tW = ui.measureText(tStr).x
        ui.setCursor(vec2(bx + math.max(2, math.floor((colW - tW) * 0.5)), zeroY - 15))
        ui.textColored(tStr, t.titleText)
        local bTag = isBench and (isIdealCmp and "BEST" or "BENCH") or "--"
        ui.setCursor(vec2(bx + math.max(2, math.floor((colW - ui.measureText(bTag).x) * 0.5)), zeroY + 3))
        ui.textColored(bTag, t.accent)
      end

      -- Split Pill Badge along bottom axis
      local pillW = math.max(24, ui.measureText(sec.label).x + 10)
      local px0 = bx + math.floor((colW - pillW) * 0.5)
      local py0 = by + rowH - 17
      ui.drawRectFilled(vec2(px0, py0), vec2(px0 + pillW, py0 + 15), t.btnBg, 6)
      ui.setCursor(vec2(bx + math.floor((colW - ui.measureText(sec.label).x) * 0.5), py0 + 1))
      ui.textColored(sec.label, hasVal and (isF and t.titleText or t.textMuted) or t.textMuted)
      ENGINE.popFontStyle()
    end
  end

  -- Stowed Technical Details Toggle Button
  local btnY = y3 + card3H + 8
  local toggleLbl = TEL.detailsOpen and "[- Hide Technical Details]" or "[+ Technical Details]"
  if UI.drawBtn(vec2(pX, btnY), vec2(cW, 24), toggleLbl, TEL.detailsOpen, "small") then
    TEL.detailsOpen = not TEL.detailsOpen
  end

  if not TEL.detailsOpen then return end

  -- Tier 2: ACC-Style 6-Tile KPI Grid + 2D G-Force Quadrant Scope
  local y4 = btnY + 32
  TEL.drawCardBox(pX, y4, cW, 194, "4. INPUTS, CHASSIS & 2D G-FORCE TELEMETRY", lX)

  local wotV, brkV, cstV = TEL.parseNum(st.fullThrottle), TEL.parseNum(st.braking), TEL.parseNum(st.coasting)
  local partV = math.max(0, 100 - wotV - brkV - cstV)
  local dmgPct = TEL.parseNum(st.damage)
  local dmgZone = string.match(tostring(st.damage or ""), "%(([^%)]+)%)") or "Clean"
  local compName = string.match(tostring(st.tireInfo or ""), "^([^%(]+)") or tostring(st.tireInfo or "N/A")
  compName = string.gsub(compName, "^%s*(.-)%s*$", "%1")

  local gridW = math.floor((cW - 20) * 0.68)
  local tileW = math.floor((gridW - 12) / 3)
  local tileH = 54
  local tiles = {
    { k = "FULL THROTTLE", v = string.format("%d%%", wotV),    sub = "WOT commitment",                col = t.gainText },
    { k = "ON BRAKES",     v = string.format("%d%%", brkV),    sub = "Braking zones",                 col = t.gapText },
    { k = "PART THROTTLE", v = string.format("%d%%", partV),   sub = string.format("Coast: %d%%", cstV), col = t.accent },
    { k = "SLIDE / HB",    v = tostring(st.slideTime),         sub = "HB: " .. tostring(st.handbrakeTime), col = t.titleText },
    { k = "CHASSIS",       v = string.format("%d%% OK", math.max(0, 100 - dmgPct)), sub = (dmgPct > 0) and (dmgPct .. "% (" .. dmgZone .. ")") or "Zero damage", col = (dmgPct >= 20) and t.gapText or ((dmgPct > 0) and t.accent or t.gainText) },
    { k = "TIRES & TEMP",  v = tostring(st.tireTemp),          sub = "Compound: " .. compName,        col = t.titleText }
  }
  for idx, tl in ipairs(tiles) do
    local colI = (idx - 1) % 3
    local rowI = math.floor((idx - 1) / 3)
    TEL.drawKpiTile(lX + colI * (tileW + 6), y4 + 21 + rowI * (tileH + 6), tileW, tileH, tl.k, tl.v, tl.sub, tl.col, t)
  end

  -- Right Side: 2D G-Force Quadrant Scope + Powertrain Footer
  local scopeColX = lX + gridW + 8
  local scopeColW = (pX + cW - 10) - scopeColX
  local scopeCx = scopeColX + math.floor(scopeColW * 0.5)
  TEL.drawGForceScope(scopeCx, y4 + 56, 32, TEL.parseNum(st.maxLatG), TEL.parseNum(st.maxBrakeG), t)
  ENGINE.pushFontStyle("small")
  local gTxt = string.format("%s Lat | %s Brk", tostring(st.maxLatG), tostring(st.maxBrakeG))
  ui.setCursor(vec2(scopeCx - math.floor(ui.measureText(gTxt).x * 0.5), y4 + 93)); ui.textColored(gTxt, t.accent)
  local airTxt = string.format("Air: %s | Spins: %s", tostring(st.airTime), tostring(st.spins))
  ui.setCursor(vec2(scopeCx - math.floor(ui.measureText(airTxt).x * 0.5), y4 + 108)); ui.textColored(airTxt, t.textMuted)
  ENGINE.popFontStyle()

  -- Bottom Powertrain Strip inside Card 4
  local ptY = y4 + 138
  ui.drawLine(vec2(lX, ptY), vec2(pX + cW - 10, ptY), rgbm(1, 1, 1, 0.10), 1.0)
  local ptCols = {
    { k = "SHIFTS / MAX RPM", v = tostring(st.gearShifts) .. "  |  " .. tostring(st.maxRpm) },
    { k = "REV LIMITER",      v = tostring(st.limiterTime) },
    { k = "FUEL BURNED",      v = tostring(st.fuelUsed) },
    { k = "4-WHEEL DIRT",     v = tostring(st.dirtTime) }
  }
  local ptW = math.floor((cW - 20) / 4)
  ENGINE.pushFontStyle("small")
  for idx, pc in ipairs(ptCols) do
    local px = lX + (idx - 1) * ptW
    ui.setCursor(vec2(px, ptY + 6));  ui.textColored(pc.k, t.textMuted)
    ui.setCursor(vec2(px, ptY + 21)); ui.textColored(pc.v, t.textPrimary)
  end
  ENGINE.popFontStyle()
end

  
-- === 06. MAIN UPDATE LOOP: TELEMETRY & LAUNCH START =======================
function STATE.updateHud(dt)
  STATE.timer = STATE.timer + dt
  if STATE.keyCooldown > 0 then STATE.keyCooldown = STATE.keyCooldown - dt end
  if NET.statCooldown > 0 then
    NET.statCooldown = NET.statCooldown - dt
  elseif NET.queuedStatReq then
    local q = NET.queuedStatReq
    NET.queuedStatReq = nil
    NET.lastStatKey = q.key
    NET.statCooldown = 1.6
    NET.pendingInspectMeta = q.meta
    pfpState.queueCmd("!stat|" .. q.key, true)
  end
  if pfpState.mobileStore then
    local curTxSeq = pfpState.mobileStore.raceMobileTxSeq or 0
    if curTxSeq ~= (pfpState.lastSeenMobileTxSeq or 0) then
      pfpState.lastSeenMobileTxSeq = curTxSeq
      pfpState.queueMobileTx(pfpState.mobileStore.raceMobileTxCmd)
    end
  end
  if pfpState.socSyncInFlight and ((STATE.timer or 0) - (pfpState.socSyncSentAt or 0)) > 4.5 then
    pfpState.socSyncInFlight = false
  end
  if SOCIAL.searchInFlight and ((STATE.timer or 0) - (SOCIAL.searchSentAt or 0)) > 4.5 then
    SOCIAL.searchInFlight = false
  end
  if STATE.lbSearch.inFlight and ((STATE.timer or 0) - (STATE.lbSearch.sentAt or 0)) > 4.5 then
    STATE.lbSearch.inFlight = false
  end
  if STATE.initialSynced and STATE.pendingCidLookups and next(STATE.pendingCidLookups) ~= nil then
    local nowT = STATE.timer or 0
    local batch = {}
    for cid, _ in pairs(STATE.pendingCidLookups) do
      if not STATE.carByCid[cid] and (not STATE.requestedCidsAt[cid] or (nowT - STATE.requestedCidsAt[cid]) > 15.0) then
        STATE.requestedCidsAt[cid] = nowT
        table.insert(batch, cid)
        if #batch >= 20 then break end
      end
      STATE.pendingCidLookups[cid] = nil
    end
    if #batch > 0 then
      pfpState.queueCmd("!carinfo|" .. table.concat(batch, ","), false)
    end
  end
  if ENGINE.pendingReload then
    local busy = telRec.active or STATE.stageArmed or (pfpState.masterQueue and #pfpState.masterQueue > 0)
    if busy then
      ENGINE.reloadClearTimer = 0
    else
      ENGINE.reloadClearTimer = (ENGINE.reloadClearTimer or 0) + dt
      if ENGINE.reloadClearTimer >= 3.0 then
        ENGINE.pendingReload = false
        ENGINE.reloadClearTimer = 0
        if ac.broadcastSharedEvent then ac.broadcastSharedEvent("race.hud.reloadNow", {}) end
      end
    end
  end
  if NET.profCooldown > 0 then
    NET.profCooldown = NET.profCooldown - dt
  elseif pfpState.masterQueue and #pfpState.masterQueue > 0 then
    local nextPkt = table.remove(pfpState.masterQueue, 1)
    if nextPkt and pfpState.canBatchCmd(nextPkt) and #pfpState.masterQueue > 0 and pfpState.canBatchCmd(pfpState.masterQueue[1]) then
      local batched = "!batch|" .. nextPkt
      while #pfpState.masterQueue > 0 and pfpState.canBatchCmd(pfpState.masterQueue[1]) and #(batched .. ";" .. pfpState.masterQueue[1]) <= pfpState.SAFE_MTU do
        batched = batched .. ";" .. table.remove(pfpState.masterQueue, 1)
      end
      if batched ~= "!batch|" .. nextPkt then nextPkt = batched end
    end
    if nextPkt and #nextPkt <= pfpState.SAFE_MTU then
      NET.profCooldown = 1.65
      NET.markTx()
      ac.sendChatMessage(nextPkt)
    end
  end
  if ac.isKeyDown(ac.KeyIndex.Menu) and ac.isKeyDown(ac.KeyIndex.L) and STATE.keyCooldown <= 0 then
    STATE.hudVisible = not STATE.hudVisible
    if STATE.hudVisible and uiStore.bootOnReopen then
      animState.bootTimer = 0
      animState.bootDur = ENGINE.nextBootDuration()
    end
    STATE.keyCooldown = 0.35
  end

  STATE.refreshCarNames()
  STATE.syncFocusedCar()
  if STATE.isSpectating() then
    if telRec.active then
      TEL.rules.invalidateRun("SPECTATOR SWITCH")
    end
    if STATE.stageArmed or STATE.holdTimer > 0 then
      STATE.stageArmed = false
      STATE.hasLaunched = false
      STATE.serverConfirmedArm = false
      STATE.holdTimer = 0
      STATE.armedLaunchTimer = 0
      STATE.armedZeroTo100 = nil
      NET.sendCmd("DISARM")
    end
    TEL.rules.afkTimer = 0
    TEL.rules.wrongWayTimer = 0
    return
  end
  local car = STATE.getCar()


  if car and not STATE.carInitialized then
    local myId = STATE.getCarId()
    if myId and myId ~= "" then
      STATE.ensureCar(myId, nil, true)
      STATE.selectedCarId = myId
      STATE.carInitialized = true
    end
  end

  if STATE.carInitialized and not STATE.groupInitialized then
    local g = STATE.carGroups[string.lower(STATE.selectedCarId)]
    if g and g ~= "" then
      STATE.selectedGroup = g
      STATE.groupInitialized = true
    end
  end
  
  if not STATE.initialSynced and STATE.timer > 3.5 then
    NET.sendCmd("LB")
    local myPref = STATE.getCarBucketPrefix(STATE.resolveActiveCarLow())
    if myPref ~= "" then
      NET.requestLeaderboardBucketSync(myPref, true)
    end
    SOCIAL.getActiveMyAvatarUrl()
    STATE.initialSynced = true
  end

  if not car then return end
  STATE.tryAutoCaptureRoute(car)
  APPS.drag.step(dt, car, car.isInPit or car.isInPitlane, STATE.inStartBox)
  local activeRouteForDrift = STATE.gates.routes and STATE.gates.routes[STATE.routeId or "default"] or nil
  if TEL.drift.step(dt, car, car.isInPit or car.isInPitlane, activeRouteForDrift) then
    return
  end

  local sp = car.splinePosition
  local inPits = car.isInPit or car.isInPitlane
  local curPos = car.position
  local prevPos = STATE.prevCarPos
  STATE.prevCarPos = curPos and vec3(curPos.x, curPos.y, curPos.z) or nil
  STATE.updateNoColZone(curPos)

  local has3DBoxes = STATE.hasAnyStartBox3D()
  local matchedBox, matchedRouteId = STATE.findActiveStartBox3D(curPos)
  if has3DBoxes and matchedRouteId and STATE.isInsideBox3D(curPos, matchedBox) then
    STATE.setActiveRoute(matchedRouteId, false)
  elseif STATE.masterMode == "FREEROAM" and not telRec.active and not STATE.stageArmed and (STATE.holdTimer or 0) <= 0 then
    if STATE.mode ~= "FREEROAM" then
      ENGINE.setActiveMode("FREEROAM", nil, nil, nil, false)
    end
  end
  local activeRoute = STATE.gates.routes and STATE.gates.routes[STATE.routeId or "default"] or nil
  local activeBox = activeRoute and activeRoute.startBox or nil
  local delta = STATE.signedSplineDelta(sp, STATE.targetStartSp)
  local inBox = false
  if has3DBoxes then
    inBox = (activeBox ~= nil) and STATE.isInsideBox3D(curPos, activeBox)
  else
    inBox = (math.abs(delta) <= STATE.startTolerance)
  end
  STATE.inStartBox = inBox

  local lapMs = car.lapTimeMs or 0
  local rtMode = activeRoute and activeRoute.routeMode or "DEFAULT"
  local isStageDiscipline = (STATE.mode == "STAGE") or (rtMode == "STAGE")
  local isCircuitLoop = (not isStageDiscipline) and ((STATE.mode == "CIRCUIT") or (rtMode == "CIRCUIT") or (activeRoute ~= nil and activeRoute.isLoop == true))

  if telRec.triggerFinishSend then
    telRec.triggerFinishSend = false
    if (not isCircuitLoop) and telRec.active and not telRec.sentForRun and telRec.runElapsed >= 10.0 then
      STATE.lastRunTimeMs = math.floor(telRec.runElapsed * 1000 + 0.5)
      STATE.recordCompletedRunSplits(STATE.lastRunTimeMs, telRec.cutPenaltyMs)
      if not activeRoute then STATE.saveLearnedFinishSp(sp) end
      TEL.sendRunTelemetry(car)
      TEL.clearTelemetryData(false)
      telRec.sentForRun = true
      telRec.finishedRun = true
    end
  end

  local lapJustStarted = (lapMs > 0) and (STATE.prevLapMs == 0 or lapMs < STATE.prevLapMs)
  STATE.prevLapMs = lapMs
  if lapJustStarted then
    STATE.tryAutoCaptureCircuitLoop(car)
  end

  if (telRec.loopGateCooldown or 0) > 0 then
    telRec.loopGateCooldown = math.max(0, telRec.loopGateCooldown - dt)
  end
  local loopGate = isCircuitLoop and activeRoute and (activeRoute.startGate or activeRoute.finishGate) or nil
  local loopGateClear = true
  if isCircuitLoop and loopGate and curPos then
    local gdx, gdz = curPos.x - loopGate.posX, curPos.z - loopGate.posZ
    if (gdx * gdx + gdz * gdz) > (25.0 * 25.0) then
      telRec.loopClearedDist = true
    end
    loopGateClear = ((telRec.loopGateCooldown or 0) <= 0) and (telRec.loopClearedDist ~= false)
  end

  local crossed3DLoop = isCircuitLoop and loopGateClear and STATE.checkGate3DCrossing(prevPos, curPos, loopGate) or false
  local crossed3DStart = isCircuitLoop and crossed3DLoop or (activeRoute and STATE.checkGate3DCrossing(prevPos, curPos, activeRoute.startGate) or false)
  local crossed3DFinish = isCircuitLoop and crossed3DLoop or (activeRoute and STATE.checkGate3DCrossing(prevPos, curPos, activeRoute.finishGate) or false)

  local stepSp = (telRec.prevTrackSp ~= nil) and STATE.signedSplineDelta(sp, telRec.prevTrackSp) or 0
  telRec.prevTrackSp = sp

  if telRec.active and not inBox and ((not activeRoute and delta > STATE.startTolerance and delta < 0.5) or (activeRoute and (telRec.runElapsed or 0) > 2.0)) then
    telRec.leftStartZone = true
  end
  local reCrossed3DStart = activeRoute and telRec.active and telRec.leftStartZone and (not isCircuitLoop)
    and (STATE.checkGate3DCrossing(prevPos, curPos, activeRoute.startGate, true) or inBox)
  local startToStart = telRec.active and telRec.leftStartZone and (reCrossed3DStart or ((not activeRoute) and inBox))

  local didTeleport = false
  if prevPos and curPos and dt > 0 and dt < 0.5 then
    local jdx, jdy, jdz = curPos.x - prevPos.x, curPos.y - prevPos.y, curPos.z - prevPos.z
    if (jdx * jdx + jdy * jdy + jdz * jdz) > (45.0 * 45.0) then
      didTeleport = true
    end
  end

  TEL.rules.stepWatchdog(dt, car, inPits, inBox, stepSp, isStageDiscipline, isCircuitLoop)

  if inPits or (isCircuitLoop and didTeleport) then
    TEL.flushQueuedTelemetry()
    telRec.desyncInvalid = false
    telRec.invalidReason = nil
    STATE.armDesynced = false
    telRec.leftStartZone = false
    telRec.loopClearedDist = true
    TEL.clearTelemetryData(false)
    STATE.lastRunTimeMs = 0
    if inPits and STATE.masterMode == "FREEROAM" then
      STATE.setActiveRoute("default", true)
    end
  elseif telRec.desyncInvalid then
    -- Locked until player teleports back to pits
  elseif startToStart and isStageDiscipline and not (activeRoute and crossed3DFinish) then
    TEL.rules.invalidateRun("START->START EXPLOIT")
  elseif (not telRec.finishedRun) or isCircuitLoop then
    local startTriggered = activeRoute and crossed3DStart or lapJustStarted
    local canStartNow = (STATE.mode ~= "FREEROAM") or ((STATE.pitExitCooldown or 0) <= 0)
    if startTriggered and not telRec.active and canStartNow then
      if STATE.mode == "DRAG" and not STATE.stageArmed then
        TEL.rules.invalidateRun("DRAG UNARMED FALSE START")
      else
        TEL.resetRecorder(car, STATE.stageArmed)
        telRec.nextCpIdx = 1
        telRec.lastPassedCpIdx = 0
        if isCircuitLoop then
          telRec.loopGateCooldown = 4.0
          telRec.loopClearedDist = false
        end
        telRec.runElapsed = (not activeRoute and lapJustStarted and lapMs > 0 and lapMs < 1500) and (lapMs / 1000.0) or 0
        telRec.lastLapMs = lapMs
        STATE.lastRunTimeMs = 0
      end
    elseif telRec.active and isCircuitLoop and loopGate and STATE.checkGate3DBackwards(prevPos, curPos, loopGate) then
      TEL.rules.enforcePitFreeze("WRONG_WAY", "WRONG WAY GATE CROSSING")
    elseif telRec.active then
      local cps = activeRoute and activeRoute.checkpoints or nil
      local isRallyPenMode = isStageDiscipline
      if cps and #cps > 0 then
        local curIdx = telRec.nextCpIdx or 1
        for prevIdx = 1, (telRec.lastPassedCpIdx or 0) do
          if STATE.checkGate3DCrossing(prevPos, curPos, cps[prevIdx], true) then
            if isCircuitLoop then
              TEL.rules.enforcePitFreeze("WRONG_WAY", "WRONG WAY CHECKPOINT")
            else
              TEL.rules.invalidateRun("DUPLICATE CHECKPOINT")
            end
            break
          end
        end
        if not telRec.desyncInvalid then
          if isRallyPenMode then
            for checkIdx = curIdx, #cps do
              if STATE.checkGate3DCrossing(prevPos, curPos, cps[checkIdx]) then
                for mIdx = curIdx, checkIdx - 1 do
                  local addMs = math.floor(((cps[mIdx] and cps[mIdx].penaltySec) or 15.0) * 1000 + 0.5)
                  telRec.cutPenaltyMs = (telRec.cutPenaltyMs or 0) + addMs
                  telRec.cutJumpCount = (telRec.cutJumpCount or 0) + 1
                end
                telRec.lastPassedCpIdx = checkIdx
                telRec.nextCpIdx = checkIdx + 1
                telRec.cpSplits = telRec.cpSplits or {}
                telRec.cpSplits[checkIdx] = telRec.runElapsed
                break
              end
            end
          elseif curIdx <= #cps and STATE.checkGate3DCrossing(prevPos, curPos, cps[curIdx]) then
            telRec.lastPassedCpIdx = curIdx
            telRec.nextCpIdx = curIdx + 1
            telRec.cpSplits = telRec.cpSplits or {}
            telRec.cpSplits[curIdx] = telRec.runElapsed
          end
        end
      end
      local allCpsPassed = (not cps) or (#cps == 0) or ((telRec.nextCpIdx or 1) > #cps)
      local finDelta = (telRec.finishCalibrated and STATE.learnedFinishSp) and STATE.signedSplineDelta(sp, STATE.learnedFinishSp) or -1
      local startFarFromFinish = math.abs(STATE.signedSplineDelta(STATE.learnedFinishSp or 1.0, STATE.targetStartSp or 0)) > 0.03
      local crossedSplineFinish = (not activeRoute) and telRec.finishCalibrated and startFarFromFinish and telRec.runElapsed >= 10.0 and finDelta >= 0 and finDelta < 0.012
      local p2pVanillaFinish = (activeRoute and (not isCircuitLoop) and lapJustStarted and telRec.runElapsed >= 10.0)
      local crossedFinishLine = (activeRoute and crossed3DFinish and telRec.runElapsed >= 10.0) or crossedSplineFinish or p2pVanillaFinish
      if crossedFinishLine and not telRec.sentForRun and not telRec.desyncInvalid then
        if not isRallyPenMode and not allCpsPassed then
          if isCircuitLoop then
            TEL.resetRecorder(car, false)
            telRec.nextCpIdx = 1
            telRec.lastPassedCpIdx = 0
            telRec.leftStartZone = false
            telRec.loopGateCooldown = 4.0
            telRec.loopClearedDist = false
            STATE.lastRunTimeMs = 0
          else
            TEL.rules.invalidateRun("MISSED CHECKPOINT")
          end
        else
          if isRallyPenMode and activeRoute and cps and #cps > 0 then
            for mIdx = (telRec.nextCpIdx or 1), #cps do
              local addMs = math.floor(((cps[mIdx] and cps[mIdx].penaltySec) or 15.0) * 1000 + 0.5)
              telRec.cutPenaltyMs = (telRec.cutPenaltyMs or 0) + addMs
              telRec.cutJumpCount = (telRec.cutJumpCount or 0) + 1
            end
            telRec.nextCpIdx = #cps + 1
          end
          STATE.lastRunTimeMs = math.floor(telRec.runElapsed * 1000 + 0.5)
          STATE.recordCompletedRunSplits(STATE.lastRunTimeMs, telRec.cutPenaltyMs)
          if not activeRoute then STATE.saveLearnedFinishSp(sp) end
          TEL.sendRunTelemetry(car)
          if isCircuitLoop then
            TEL.resetRecorder(car, false, true)
            telRec.nextCpIdx = 1
            telRec.lastPassedCpIdx = 0
            telRec.leftStartZone = false
            telRec.loopGateCooldown = 4.0
            telRec.loopClearedDist = false
          else
            TEL.clearTelemetryData(false)
            telRec.sentForRun = true
            telRec.finishedRun = true
          end
        end
      elseif (not activeRoute) and (not telRec.finishCalibrated) and (telRec.lastLapMs or 0) > 10000 then
        if lapMs < (telRec.lastLapMs or 0) then
          telRec.frozenTimer = 1.0
        else
          telRec.frozenTimer = (telRec.frozenTimer or 0) + dt
        end
        if telRec.frozenTimer >= 0.05 and not telRec.sentForRun then
          STATE.lastRunTimeMs = math.floor(telRec.runElapsed * 1000 + 0.5)
          STATE.saveLearnedFinishSp(sp)
          TEL.sendRunTelemetry(car)
          TEL.clearTelemetryData(false)
          telRec.sentForRun = true
          telRec.finishedRun = true
        end
      end
    end
  end
  if telRec.active and not inPits and not telRec.desyncInvalid then
    if (telRec.cutCooldown or 0) > 0 then telRec.cutCooldown = telRec.cutCooldown - dt end
    local cutEnabled = (STATE.cutPolicy ~= "NONE" and isStageDiscipline)
    if cutEnabled and stepSp > 0 and (telRec.runElapsed or 0) > 1.5 and (telRec.cutCooldown or 0) <= 0 and not telRec.isCutExempt(sp, prevPos, curPos) then
      local simObj = ac.getSim()
      local trackLenM = (simObj and simObj.trackLengthM and simObj.trackLengthM > 100) and simObj.trackLengthM or 10000
      local roadMeters = stepSp * trackLenM
      local carMeters = ((car.speedKmh or 0) / 3.6) * dt
      local cutMeters = roadMeters - carMeters
      local graceM = telRec.cutGraceM or 8.0
      local secPerM = telRec.cutSecPerM or 0.35
      if cutMeters > graceM then
        local addPen = math.min(120000, math.floor(cutMeters * secPerM * 1000 + 0.5))
        telRec.cutPenaltyMs = (telRec.cutPenaltyMs or 0) + addPen
        telRec.cutJumpCount = (telRec.cutJumpCount or 0) + 1
        telRec.cutCooldown = 1.2
      end
    end
    local fNow = TEL.getCarFuelLiters(car)
    if fNow > 0 and ((telRec.startFuel or 0) <= 0 or (telRec.runElapsed < 1.0 and fNow > telRec.startFuel)) then
      telRec.startFuel = fNow
    end
    telRec.runElapsed = telRec.runElapsed + dt
    telRec.lastPeakTime = telRec.runElapsed
    local spd = car.speedKmh or 0
    telRec.distMeters = telRec.distMeters + ((spd / 3.6) * dt)
    if spd > telRec.topSpeed then telRec.topSpeed = spd end

    if telRec.launchStartActive and not telRec.zeroTo100 and spd > 1.5 then
      telRec.launchTimer = telRec.launchTimer + dt
      if spd >= 100 then telRec.zeroTo100 = telRec.launchTimer end
    end

    local gas, brk = car.gas or 0, car.brake or 0
    if gas > 0.95 then
      telRec.wotTime = telRec.wotTime + dt
    elseif brk > 0.05 then
      telRec.brakeTime = telRec.brakeTime + dt
    elseif gas < 0.05 and brk < 0.05 then
      telRec.coastTime = telRec.coastTime + dt
    end

    if (car.handbrake or 0) > 0.35 then telRec.hbTime = telRec.hbTime + dt end

    local airW, maxS = 0, 0
    for w = 0, 3 do
      local wh = car.wheels[w]
      if wh then
        if (wh.load or 0) <= 1 then airW = airW + 1 end
        local sl = math.abs(wh.slipAngle or 0)
        if sl > maxS then maxS = sl end
      end
    end
    if airW == 4 and spd > 15 then telRec.airTime = telRec.airTime + dt end
    if (car.wheelsOutside or 0) >= 3 and spd > 10 then telRec.dirtTime = telRec.dirtTime + dt end
    if maxS > 12 and spd > 25 then telRec.slideTime = telRec.slideTime + dt end

    if car.acceleration and (car.collisionDepth or 0) <= 0.001 then
      local lG = math.abs(car.acceleration.x or 0)
      local bG = math.max(0, -(car.acceleration.z or 0))
      if lG > telRec.maxLatG and lG < 2.8 then telRec.maxLatG = lG end
      if bG > telRec.maxBrakeG and bG < 2.8 then telRec.maxBrakeG = bG end
    end

    if telRec.spinCooldown > 0 then telRec.spinCooldown = telRec.spinCooldown - dt end
    local yaw = car.angularVelocity and math.abs(car.angularVelocity.y or 0) or 0
    if yaw > 2.6 and spd > 20 and telRec.spinCooldown <= 0 then
      telRec.spins = telRec.spins + 1
      telRec.spinCooldown = 4
    end

    if telRec.lastGear ~= nil and car.gear ~= telRec.lastGear then
      telRec.gearShifts = telRec.gearShifts + 1
    end
    telRec.lastGear = car.gear

    local rpm, lim = car.rpm or 0, car.rpmLimiter or 0
    if rpm > telRec.maxRpm then telRec.maxRpm = rpm end
    if lim > 0 and rpm >= (lim * 0.98) then
      telRec.limiterTime = telRec.limiterTime + dt
    end

    if telRec.finishCalibrated and STATE.hasValidTrackSpline() then
      for s = 1, 9 do
        local tS = STATE.getDynamicSectorTarget(s)
        local sDelta = STATE.signedSplineDelta(sp, tS)
        if telRec.sectors[s] == 0 and sDelta >= 0 and sDelta < 0.06 then
          telRec.sectors[s] = telRec.runElapsed
        end
      end
    end
  end

  if inPits then
    STATE.pitExitCooldown = (STATE.mode == "FREEROAM") and 5.0 or 1.5
  elseif STATE.pitExitCooldown > 0 then
    STATE.pitExitCooldown = math.max(0, STATE.pitExitCooldown - dt)
  end

  if STATE.stageArmed then
    local curSpd = car.speedKmh or 0
    telRec.savedLaunchActive = true
    telRec.savedLaunchUntil = (STATE.timer or 0) + 12.0
    if not STATE.armedZeroTo100 then
      if curSpd > 1.5 then
        STATE.armedLaunchTimer = STATE.armedLaunchTimer + dt
        if curSpd >= 100 then
          STATE.armedZeroTo100 = STATE.armedLaunchTimer
          telRec.savedZeroTo100 = STATE.armedZeroTo100
        end
      else
        STATE.armedLaunchTimer = 0
      end
    end
    if has3DBoxes and activeBox then
      local fwdOff = STATE.getBoxForwardOffset3D(curPos, activeBox)
      if not STATE.hasLaunched and fwdOff > (activeBox.halfLength or 4.0) then STATE.hasLaunched = true end
      local rev = (not STATE.hasLaunched) and ((car.gear == -1 and curSpd > 2.5) or fwdOff < -(activeBox.halfLength or 4.0))
    else
      if not STATE.hasLaunched and delta > STATE.startTolerance then STATE.hasLaunched = true end
      local rev = (not STATE.hasLaunched) and ((car.gear == -1 and curSpd > 2.5) or delta < -STATE.startTolerance)
    end
    if inPits or rev then
      STATE.stageArmed = false
      STATE.hasLaunched = false
      STATE.serverConfirmedArm = false
      STATE.armDesynced = false
      STATE.holdTimer = 0
      STATE.armedLaunchTimer = 0
      STATE.armedZeroTo100 = nil
      STATE.awaitingSyncTime = -1
      NET.sendCmd("DISARM")
    else
      if STATE.awaitingSyncTime >= 0 then
        STATE.awaitingSyncTime = STATE.awaitingSyncTime + dt
        if STATE.awaitingSyncTime >= 6 then
          STATE.stageArmed = false
          STATE.hasLaunched = false
          STATE.serverConfirmedArm = false
          STATE.armDesynced = true
          STATE.holdTimer = 0
          STATE.awaitingSyncTime = -1
        end
      end
      if STATE.stageArmed then
        if not STATE.serverConfirmedArm then
          STATE.armRetryTimer = STATE.armRetryTimer + dt
          if STATE.armRetryTimer >= 0.6 then
            STATE.armRetryTimer = 0
            NET.sendCmd("ARM")
          end
        end
        STATE.syncPingTimer = STATE.syncPingTimer + dt
        if STATE.syncPingTimer >= 25 then
          STATE.syncPingTimer = 0
          STATE.awaitingSyncTime = 0
          NET.sendCmd("SYNCARM")
        end
      end
    end
  elseif not inPits and STATE.pitExitCooldown <= 0 then
    if inBox and car.speedKmh < 2 and car.handbrake > 0.75 then
      STATE.holdTimer = math.min(STATE.armDuration, STATE.holdTimer + dt)
      if STATE.holdTimer >= STATE.armDuration then
        STATE.stageArmed = true
        STATE.hasLaunched = false
        STATE.serverConfirmedArm = false
        STATE.armDesynced = false
        STATE.armedLaunchTimer = 0
        STATE.armedZeroTo100 = nil
        STATE.syncPingTimer = 0
        STATE.awaitingSyncTime = 0
        STATE.armRetryTimer = 0
        NET.sendCmd("ARM")
        local curRt = STATE.gates.routes and STATE.gates.routes[STATE.routeId or "default"] or nil
        local isDragRoute = (STATE.mode == "DRAG") or (curRt and curRt.routeMode == "DRAG") or (string.find(string.lower(STATE.routeId or ""), "drag", 1, true) ~= nil)
        if isDragRoute and APPS.drag.phase == "idle" then
          APPS.drag.reset(false)
          APPS.drag.phase = "countdown"
          APPS.drag.isPvp = false
          APPS.drag.dropDelay = 2.6 + math.random() * 1.8
          APPS.drag.lightStage = 1
        end
      end
    else
      STATE.holdTimer = math.max(0, STATE.holdTimer - dt * 2)
    end
  else
    STATE.holdTimer = 0
  end
end
-- === 07. CHAT PROTOCOL HANDLER ==============================================
NET.CMD_HANDLERS = {
  CARS = function(payload)
    local rL = string.match(payload, "^CARS|(.+)$")
    if not rL then return end
    local isFromBootstrap = (STATE.pendingCidLookups == nil or next(STATE.pendingCidLookups) == nil)
    for tok in string.gmatch(rL, "([^,]+)") do
      local cId, mod, grp, vm, lbl = string.match(tok, "^([%w][%w]):([^:]+):([^:]*):(%d+):?(.*)$")
      local modelName
      if cId and mod then
        modelName = STATE.registerCarMeta(cId, mod, grp, tonumber(vm), lbl, isFromBootstrap)
      else
        local legCid, legGrp = string.match(tok, "^([^:]+):(.+)$")
        modelName = STATE.registerCarMeta(nil, legCid or tok, legGrp, nil, nil, true)
      end
      if modelName ~= "" and STATE.selectedCarId == "" then STATE.selectedCarId = modelName end
    end
    STATE.saveCarRegistryCache()
  end,
  DRIVERS = function(payload)
    local rL = string.match(payload, "^DRIVERS|(.+)$")
    if not rL then return end
    SOCIAL.driverByPid = SOCIAL.driverByPid or {}
    for tok in string.gmatch(rL, "([^,]+)") do
      local pid, dName, rawCid = string.match(tok, "^([%w]+):([^:]+):(.*)$")
      if not pid then dName, rawCid = string.match(tok, "^([^:]+):(.*)$"); pid = "" end
      local cid = STATE.resolveCarModel(rawCid or "")
      if dName and dName ~= "" then
        local low = string.lower(dName)
        pid = string.upper(pid or "")
        SOCIAL.allServerDrivers[low] = { pid = pid, name = dName, carId = cid }
        if #pid == 4 and pid ~= "0000" then
          SOCIAL.driverByPid[pid] = dName
          local cached = pfpState.cacheByPid and pfpState.cacheByPid[pid] or nil
          local existingProf = SOCIAL.profByDriver[low]
          if cached and (not existingProf or not existingProf.isServerSynced) then
            local pObj = existingProf or SOCIAL.buildFallbackProfile(dName, cid or "")
            pObj.pid, pObj.rev, pObj.pfpUrl, pObj.quote = pid, cached.rev, SOCIAL.sanitizePfpUrl(cached.pfpUrl), cached.quote or ""
            if (cached.rankLabel or "") ~= "" then
              pObj.rankLabel, pObj.rankColor = cached.rankLabel, (cached.rankColor ~= "" and cached.rankColor or "#EDF2FA")
              pObj.sigLabel = (cached.sigLabel ~= "" and cached.sigLabel or "CLEAN DRIVER")
              pObj.sigDesc = (cached.sigDesc ~= "" and cached.sigDesc or "Balanced throttle, tidy apexes & low wear.")
              if (cached.rev or 0) > 0 then pObj.isServerSynced = true end
            end
            if (cached.statsCsv or "") ~= "" then
              local sf = {}
              for st in string.gmatch(cached.statsCsv .. "|", "([^|]*)|") do table.insert(sf, st) end
              if #sf >= 15 then
                pObj.isServerSynced, pObj.fetchedAt = true, STATE.timer or 0
                pObj.stages, pObj.runs, pObj.podiums = tonumber(sf[1]) or 0, tonumber(sf[2]) or 0, tonumber(sf[3]) or 0
                pObj.favCar = STATE.getCarLabel(sf[4])
                pObj.wot, pObj.brk, pObj.slide, pObj.air = tonumber(sf[5]) or 0, tonumber(sf[6]) or 0, tonumber(sf[7]) or 0, tonumber(sf[8]) or 0
                pObj.latG, pObj.dmg, pObj.coast, pObj.hb = tonumber(sf[9]) or 0, tonumber(sf[10]) or 0, tonumber(sf[11]) or 0, tonumber(sf[12]) or 0
                pObj.dirt, pObj.brkG, pObj.spins = tonumber(sf[13]) or 0, tonumber(sf[14]) or 0, tonumber(sf[15]) or 0
              end
            end
            SOCIAL.profByDriver[low] = pObj
          end
        end
      end
    end
  end,
  ROUTECTX = function(payload)
    local rId = string.match(payload, "^ROUTECTX|(.+)$")
    if rId and rId ~= "" then NET.rxRouteId = rId end
  end,
  CLEAR = function(payload)
    STATE.lbReceived = true
    local body = string.match(payload, "^CLEAR|(.+)$")
    if body then
      local listsTbl = STATE.ensureRouteStore(NET.rxRouteId)
      for tok in string.gmatch(body, "([^,]+)") do
        local b = STATE.normalizeBucketKey(tok)
        if b and b ~= "" then listsTbl[b] = {} end
      end
      STATE.refRev = (STATE.refRev or 0) + 1
    end
  end,
  ROW = function(payload)
    STATE.lbReceived = true
    local rawB, rk, dr, rawCid, lT, pMs = string.match(payload, "^ROW|([^|]+)|([^|]+)|([^|]+)|([^|]+)|([^|]+)|?(.*)$")
    if rawB then
      local b = STATE.normalizeBucketKey(rawB)
      local cId = STATE.resolveCarModel(rawCid)
      local rId = NET.rxRouteId or "default"
      local listsTbl, _, srvRevs = STATE.ensureRouteStore(rId)
      if not listsTbl[b] then listsTbl[b] = {} end
      table.insert(listsTbl[b], { rank = rk .. ".", driver = dr, carId = cId, car = STATE.getCarLabel(cId), time = lT, penMs = tonumber(pMs) or 0 })
      STATE.refRev = (STATE.refRev or 0) + 1
      local srvR = srvRevs[b]
      if srvR and srvR > 0 then STATE.saveLeaderboardBucketCache(b, srvR, listsTbl[b], rId) end
    end
  end,
  LBREVS = function(payload)
    local body = string.match(payload, "^LBREVS|(.+)$")
    if not body then return end
    local listsTbl, bRevs, srvRevs = STATE.ensureRouteStore(NET.rxRouteId)
    for tok in string.gmatch(body, "([^,]+)") do
      local rawB, rStr = string.match(tok, "^([^:]+):(%d+)$")
      if rawB and rStr then
        local bKey = STATE.normalizeBucketKey(rawB)
        local srvR = tonumber(rStr) or 0
        srvRevs[bKey] = srvR
        if (bRevs[bKey] or 0) == srvR and listsTbl[bKey] and #listsTbl[bKey] > 0 then
          STATE.lbReceived = true
        end
      end
    end
  end,
  LBSYNC = function(payload)
    local rawB, rStr = string.match(payload, "^LBSYNC|OK|([^|]+)|(%d+)$")
    if rawB and rStr then
      local bKey = STATE.normalizeBucketKey(rawB)
      local rId = NET.rxRouteId or "default"
      local _, bRevs, srvRevs = STATE.ensureRouteStore(rId)
      STATE.lbSyncInFlight[rId .. ":" .. bKey] = nil
      bRevs[bKey] = tonumber(rStr) or 0
      srvRevs[bKey] = tonumber(rStr) or 0
      STATE.lbReceived = true
    end
  end,
  ROWS = function(payload)
    local rawB, rStr, partSpec, rowsCsv = string.match(payload, "^ROWS|([^|]+)|(%d+)|([^|]+)|(.*)$")
    if not rawB then return end
    local bKey = STATE.normalizeBucketKey(rawB)
    STATE.lbReceived = true
    local rId = NET.rxRouteId or "default"
    local listsTbl, _, srvRevs = STATE.ensureRouteStore(rId)
    local revNum = tonumber(rStr) or 0
    if string.sub(partSpec, 1, 2) == "1/" or not listsTbl[bKey] then
      listsTbl[bKey] = {}
    end
    if rowsCsv ~= "" and rowsCsv ~= "NONE" then
      for rTok in string.gmatch(rowsCsv, "([^,]+)") do
        local rk, pid, rawCid, msStr, penStr = string.match(rTok, "^(%d+):([%w]+):([^:]*):(%d+):(%d+)$")
        if rk and pid then
          local cId = STATE.resolveCarModel(rawCid or "")
          local _, dName = SOCIAL.resolveDriverKeyFromToken(pid)
          table.insert(listsTbl[bKey], {
            rank = rk .. ".",
            pid = string.upper(pid),
            driver = dName or ("Driver #" .. pid),
            carId = cId,
            car = STATE.getCarLabel(cId),
            time = STATE.formatMsToLapStr(tonumber(msStr) or 0),
            penMs = tonumber(penStr) or 0
          })
        end
      end
    end
    local pIdx, tCnt = string.match(partSpec, "^(%d+)/(%d+)$")
    if pIdx and pIdx == tCnt then
      STATE.lbSyncInFlight[rId .. ":" .. bKey] = nil
      srvRevs[bKey] = revNum
      STATE.refRev = (STATE.refRev or 0) + 1
      STATE.saveLeaderboardBucketCache(bKey, revNum, listsTbl[bKey], rId)
    end
  end,
  MYRANK = function(payload)
    local rawB, totStr, myRkStr, ctxCsv = string.match(payload, "^MYRANK|([^|]+)|(%d+)|(%d+)|(.*)$")
    if not rawB then return end
    local bKey = STATE.normalizeBucketKey(rawB)
    local _, _, _, myRkTbl = STATE.ensureRouteStore(NET.rxRouteId)
    local rows = {}
    for rTok in string.gmatch(ctxCsv or "", "([^,]+)") do
      local rk, pid, rawCid, msStr, penStr = string.match(rTok, "^(%d+):([%w]+):([^:]*):(%d+):(%d+)$")
      if rk and pid then
        local cId = STATE.resolveCarModel(rawCid or "")
        local _, dName = SOCIAL.resolveDriverKeyFromToken(pid)
        table.insert(rows, {
          rank = rk .. ".",
          rankNum = tonumber(rk) or 0,
          pid = string.upper(pid),
          driver = dName or ("Driver #" .. pid),
          carId = cId,
          car = STATE.getCarLabel(cId),
          time = STATE.formatMsToLapStr(tonumber(msStr) or 0),
          penMs = tonumber(penStr) or 0
        })
      end
    end
    myRkTbl[bKey] = {
      totalDrivers = tonumber(totStr) or 0,
      myRank = tonumber(myRkStr) or 0,
      rows = rows
    }
  end,
  LBSEARCH = function(payload)
    local rawB, totStr, rowsCsv = string.match(payload, "^LBSEARCH|([^|]+)|(%d+)|(.*)$")
    if not rawB then return end
    local bKey = STATE.normalizeBucketKey(rawB)
    STATE.lbSearch.inFlight = false
    STATE.lbSearch.bucket = bKey
    STATE.lbSearch.total = tonumber(totStr) or 0
    local rows = {}
    if rowsCsv ~= "" and rowsCsv ~= "NONE" then
      for rTok in string.gmatch(rowsCsv, "([^,]+)") do
        local rk, pid, rawCid, msStr, penStr = string.match(rTok, "^(%d+):([%w]+):([^:]*):(%d+):(%d+)$")
        if rk and pid then
          local cId = STATE.resolveCarModel(rawCid or "")
          local _, dName = SOCIAL.resolveDriverKeyFromToken(pid)
          table.insert(rows, {
            rank = rk .. ".",
            rankNum = tonumber(rk) or 0,
            pid = string.upper(pid),
            driver = dName or ("Driver #" .. pid),
            carId = cId,
            car = STATE.getCarLabel(cId),
            time = STATE.formatMsToLapStr(tonumber(msStr) or 0),
            penMs = tonumber(penStr) or 0
          })
        end
      end
    end
    STATE.lbSearch.rows = rows
  end,
  CUTEXP = function(payload)
    local rawZ = string.match(payload, "^CUTEXP|(.*)$") or ""
    telRec.cutExceptions = {}
    if rawZ ~= "" and rawZ ~= "NONE" then
      for tok in string.gmatch(rawZ, "([^,]+)") do
        local rId, fSp, tSp = string.match(tok, "^(%d+):([%d%.]+):([%d%.]+)$")
        if rId and fSp and tSp then
          telRec.cutExceptions[tonumber(rId)] = { fromSp = tonumber(fSp), toSp = tonumber(tSp) }
        end
      end
    end
  end,
  CUTEXP3D = function(payload)
    STATE.gates.cutExp3D = STATE.gates.cutExp3D or {}
    if payload == "CUTEXP3D|NONE" or payload == "CUTEXP3D|CLEAR" then
      STATE.gates.cutExp3D = {}
      return
    end
    local bId, bCsv = string.match(payload, "^CUTEXP3D|BOX|(%d+)|([^|]+)$")
    if bId and bCsv then
      local p = {}
      for tok in string.gmatch(bCsv, "([^,]+)") do table.insert(p, tonumber(tok)) end
      if #p >= 8 then
        local len = math.sqrt(p[4] * p[4] + p[5] * p[5])
        if len >= 0.001 then
          STATE.gates.cutExp3D[tonumber(bId)] = {
            id = tonumber(bId), kind = "box", posX = p[1], posY = p[2], posZ = p[3],
            dirX = p[4] / len, dirZ = p[5] / len, halfWidth = p[6], halfLength = p[7], halfHeight = p[8]
          }
        end
      end
      return
    end
    local rId, rW, partSpec, ptsCsv = string.match(payload, "^CUTEXP3D|RIB|(%d+)|([%d%.]+)|([^|]+)|([^|]+)$")
    if rId and ptsCsv then
      local idNum = tonumber(rId)
      local item = STATE.gates.cutExp3D[idNum]
      if not item or item.kind ~= "ribbon" or string.sub(partSpec, 1, 2) == "1/" then
        item = { id = idNum, kind = "ribbon", width = tonumber(rW) or 8.0, points = {} }
        STATE.gates.cutExp3D[idNum] = item
      end
      for ptTok in string.gmatch(ptsCsv, "([^;]+)") do
        local px, py, pz = string.match(ptTok, "^([%-%.%d]+),([%-%.%d]+),([%-%.%d]+)$")
        if px and py and pz then
          table.insert(item.points, { x = tonumber(px), y = tonumber(py), z = tonumber(pz) })
        end
      end
    end
  end,
  NOCOL3D = function(payload)
    STATE.gates.noCol3D = STATE.gates.noCol3D or {}
    if payload == "NOCOL3D|NONE" or payload == "NOCOL3D|CLEAR" then
      STATE.gates.noCol3D = {}
      return
    end
    local bId, bCsv = string.match(payload, "^NOCOL3D|BOX|(%d+)|([^|]+)$")
    if bId and bCsv then
      local p = {}
      for tok in string.gmatch(bCsv, "([^,]+)") do table.insert(p, tonumber(tok)) end
      if #p >= 8 then
        local len = math.sqrt(p[4] * p[4] + p[5] * p[5])
        if len >= 0.001 then
          STATE.gates.noCol3D[tonumber(bId)] = {
            id = tonumber(bId), kind = "box", posX = p[1], posY = p[2], posZ = p[3],
            dirX = p[4] / len, dirZ = p[5] / len, halfWidth = p[6], halfLength = p[7], halfHeight = p[8]
          }
        end
      end
      return
    end
    local rId, rW, partSpec, ptsCsv = string.match(payload, "^NOCOL3D|RIB|(%d+)|([%d%.]+)|([^|]+)|([^|]+)$")
    if rId and ptsCsv then
      local idNum = tonumber(rId)
      local item = STATE.gates.noCol3D[idNum]
      if not item or item.kind ~= "ribbon" or string.sub(partSpec, 1, 2) == "1/" then
        item = { id = idNum, kind = "ribbon", width = tonumber(rW) or 8.0, points = {} }
        STATE.gates.noCol3D[idNum] = item
      end
      for ptTok in string.gmatch(ptsCsv, "([^;]+)") do
        local px, py, pz = string.match(ptTok, "^([%-%.%d]+),([%-%.%d]+),([%-%.%d]+)$")
        if px and py and pz then
          table.insert(item.points, { x = tonumber(px), y = tonumber(py), z = tonumber(pz) })
        end
      end
    end
  end,
  CUTRULE = function(payload)
    local gStr, sStr = string.match(payload, "^CUTRULE|([%d%.]+)|([%d%.]+)$")
    if gStr and sStr then telRec.cutGraceM, telRec.cutSecPerM = tonumber(gStr) or 8.0, tonumber(sStr) or 0.35 end
  end,
  START = function(payload)
    local v = tonumber(string.match(payload, "^START|([%d%.]+)$"))
    if v then STATE.targetStartSp = v end
  end,
  FINISH = function(payload)
    if payload == "FINISH|NONE" then
      telRec.serverNeedsFinish = true
      if telRec.finishCalibrated and STATE.learnedFinishSp and STATE.learnedFinishSp > 0.05 and STATE.learnedFinishSp <= 1.0 then
        telRec.serverNeedsFinish = false
        pfpState.queueCmd("!finish|" .. string.format("%.4f", STATE.learnedFinishSp), true)
      end
    else
      local v = tonumber(string.match(payload, "^FINISH|([%d%.]+)$"))
      if v and v > 0.05 and v <= 1.0 then STATE.saveLearnedFinishSp(v, true) end
    end
  end,
  ROUTES = function(payload)
    if payload == "ROUTES|NONE" then
      STATE.gates.routes = {}
      STATE.gates.routesMissing = true
      STATE.gates.autoCapturedSent = false
      STATE.gates.pendingAutoCapture = true
    end
  end,
  ROUTE = function(payload)
    local rId, loopFlag, sCsv, fCsv, rMode, spMode = string.match(payload, "^ROUTE|([^|]+)|([01])|([^|]+)|([^|]+)|?([^|]*)|?(.*)$")
    if rId and sCsv and fCsv then
      local sg, fg = STATE.parseGateCsv(sCsv), STATE.parseGateCsv(fCsv)
      if sg and fg then
        STATE.gates.routes = STATE.gates.routes or {}
        local prev = STATE.gates.routes[rId]
        local cleanMode = (rMode and rMode ~= "") and string.upper(rMode) or "DEFAULT"
        local cleanSplit = (spMode == "CP" or spMode == "SPLINE") and spMode or "INHERIT"
        STATE.gates.routes[rId] = { routeId = rId, routeMode = cleanMode, splitMode = cleanSplit, isLoop = (loopFlag == "1"), startBox = prev and prev.startBox or nil, startGate = sg, finishGate = fg, checkpoints = {} }
        STATE.gates.routesMissing = false
      end
    end
  end,
  ROUTEBOX = function(payload)
    local rId, bCsv = string.match(payload, "^ROUTEBOX|([^|]+)|([^|]+)$")
    if rId and bCsv then
      local sb = STATE.parseGateCsv(bCsv)
      if sb then
        STATE.gates.routes = STATE.gates.routes or {}
        local prev = STATE.gates.routes[rId] or { routeId = rId, isLoop = false, checkpoints = {} }
        prev.startBox = sb
        STATE.gates.routes[rId] = prev
      end
    end
  end,
  ROUTECP = function(payload)
    local rId, partSpec, listCsv = string.match(payload, "^ROUTECP|([^|]+)|([^|]+)|([^|]+)$")
    if rId and listCsv then
      STATE.gates.routes = STATE.gates.routes or {}
      local prev = STATE.gates.routes[rId]
      if prev then
        if string.sub(partSpec, 1, 2) == "1/" or not prev.checkpoints then prev.checkpoints = {} end
        for cpCsv in string.gmatch(listCsv, "([^;]+)") do
          local g = STATE.parseGateCsv(cpCsv)
          if g then table.insert(prev.checkpoints, g) end
        end
      end
    end
  end,
  MODE = function(payload)
    local m, sc, sr, cp, spMode = string.match(payload, "^MODE|([^|]+)|([^|]+)|([^|]+)|([^|]+)|?(.*)$")
    if m then ENGINE.setActiveMode(m, sc, sr, cp, true, spMode) end
  end,
  SECS = function(payload)
    if not TEL.selectedRunStat then return end
    local sRaw = string.match(payload, "^SECS|(.*)$")
    if not sRaw then return end
    local secList, idx = {}, 1
    local lblPrefix = (STATE.resolveSplitStrategy().kind == "CP") and "CP" or "S"
    if sRaw ~= "0" and sRaw ~= "0.00" then
      for dS in string.gmatch(sRaw, "([^,]+)") do
        table.insert(secList, { label = lblPrefix .. idx, time = tonumber(dS) or 0 }); idx = idx + 1
      end
    end
    TEL.selectedRunStat.sectors = secList
  end,
  PROG = function(payload)
    if not TEL.selectedRunStat then return end
    local pRaw = string.match(payload, "^PROG|(.*)$")
    if pRaw then TEL.selectedRunStat.prog = NET.parseProg(pRaw) end
  end,
  DEBRIEF = function(payload)
    local dRaw = string.match(payload, "^DEBRIEF|(.*)$")
    if not dRaw or dRaw == "" then return end
    local head, sub = string.match(dRaw, "^([^|]*)|(.*)$")
    if not head then head, sub = dRaw, "" end
    sub = string.gsub(sub, "([a-z])([A-Z])", "%1 %2")
    sub = string.gsub(sub, "%.%s+", ".\n", 1)
    TEL.pendingDebriefHead = head
    TEL.pendingDebriefSub = sub
    if TEL.selectedRunStat then
      TEL.selectedRunStat.debriefHead = head
      TEL.selectedRunStat.debriefSub = sub
    end
  end,
  ARMED = function(payload)
    local v = string.match(payload, "^ARMED|(%d)$")
    STATE.awaitingSyncTime = -1
    if v == "1" then
      STATE.serverConfirmedArm, STATE.armDesynced = true, false
    else
      if telRec.active and not telRec.sentForRun and telRec.runElapsed >= 5.0 then telRec.triggerFinishSend = true end
      if STATE.stageArmed and not STATE.hasLaunched and not telRec.active then STATE.armDesynced = true end
      STATE.stageArmed, STATE.serverConfirmedArm, STATE.hasLaunched, STATE.holdTimer = false, false, false, 0
    end
  end,
  ADMIN = function(payload) pfpState.isServerAdmin = (string.match(payload, "^ADMIN|(%d)$") == "1") end,
  DRAGREQ = function(payload)
    local fromPid, fromName = string.match(payload, "^DRAGREQ|([%w]+)|(.+)$")
    if fromPid and fromName and APPS.drag.phase == "idle" and not telRec.active then
      APPS.drag.reset(false)
      APPS.drag.phase, APPS.drag.isPvp = "incoming", true
      APPS.drag.oppPid, APPS.drag.oppName = string.upper(fromPid), fromName
      local sim = ac.getSim()
      for i = 1, ((sim and sim.carsCount) or 1) - 1 do
        if string.lower((ac.getDriverName and ac.getDriverName(i)) or "") == string.lower(fromName) then
          APPS.drag.oppCarIdx = i; break
        end
      end
    end
  end,
  TREE = function(payload)
    local pA, pB, delayStr = string.match(payload, "^TREE|([%w]+)|([%w]+)|(%d+)$")
    if pA and pB and delayStr then
      local myPid = pfpState.getMyPid()
      local oppPid = (string.upper(pA) == myPid) and string.upper(pB) or string.upper(pA)
      local _, oppName = SOCIAL.resolveDriverKeyFromToken(oppPid)
      APPS.drag.reset(false)
      APPS.drag.phase, APPS.drag.isPvp = "countdown", true
      APPS.drag.oppPid, APPS.drag.oppName = oppPid, oppName or APPS.drag.oppName
      APPS.drag.dropDelay = math.max(1.5, (tonumber(delayStr) or 3000) / 1000.0)
      APPS.drag.lightStage = 1
    end
  end,
  DRAGSPLIT = function(payload)
    local fromPid, stg, msStr, kmhStr = string.match(payload, "^DRAGSPLIT|([%w]+)|([^|]+)|(%d+)|(%d+)$")
    if fromPid and stg and string.upper(fromPid) == APPS.drag.oppPid then
      local msVal, kmhVal = tonumber(msStr) or 0, tonumber(kmhStr) or 0
      if stg == "RT" then APPS.drag.opp.rt = msVal
      elseif stg == "Z100" then APPS.drag.opp.z100 = msVal
      elseif stg == "200M" then APPS.drag.opp.t200 = msVal
      elseif stg == "400M" then APPS.drag.opp.t400 = msVal; APPS.drag.opp.trap = kmhVal
      elseif stg == "FOUL" then APPS.drag.opp.rt = -1 end
    end
  end,
  WARN = function(payload)
    local reason, strike = string.match(payload, "^WARN|([^|]+)|(.*)$")
    if reason then
      TEL.rules.warnBanner = string.format("STEWARD WARNING [%s]: %s", strike or "!", reason)
      TEL.rules.warnUntil = (STATE.timer or 0) + 8.0
    end
  end,
  MYNUM = function(payload)
    local num6 = string.match(payload, "^MYNUM|(%d%d%d%d%d%d)$")
    if num6 and pfpState.mobileStore then
      pfpState.mobileStore.raceMobileMyNum = num6
      if ac.broadcastSharedEvent then pcall(function() ac.broadcastSharedEvent("race.mobile.mynum", { num = num6 }) end) end
    end
  end,
  SMS = function(payload)
    if pfpState.mobileStore then
      pfpState.mobileStore.raceMobileLastSms = payload
      pfpState.mobileStore.raceMobileSmsSeq = (pfpState.mobileStore.raceMobileSmsSeq or 0) + 1
      if ac.broadcastSharedEvent then pcall(function() ac.broadcastSharedEvent("race.mobile.sms", { raw = payload }) end) end
    end
  end,
  SMSACK = function(payload)
    if pfpState.mobileStore then
      pfpState.mobileStore.raceMobileLastAck = payload
      pfpState.mobileStore.raceMobileAckSeq = (pfpState.mobileStore.raceMobileAckSeq or 0) + 1
      if ac.broadcastSharedEvent then pcall(function() ac.broadcastSharedEvent("race.mobile.smsack", { raw = payload }) end) end
    end
  end
}

local function handlePbSec(payload)
  local tag, rawCid, csv = string.match(payload, "^([^|]+)|([^|]+)|(.+)$")
  if tag and rawCid and csv then
    local cId = STATE.resolveCarModel(rawCid)
    if cId == "" then cId = rawCid end
    local targetRoute = (NET.rxRouteId and NET.rxRouteId ~= "") and NET.rxRouteId or (STATE.routeId or "default")
    local _, _, _, _, refTbl = STATE.ensureRouteStore(targetRoute)
    local arr = {}
    for tok in string.gmatch(csv, "([^,]+)") do table.insert(arr, tonumber(tok) or 0) end
    local key = (tag == "CARPB") and ("car_" .. string.lower(cId)) or string.lower(cId)
    refTbl[key] = arr
    STATE.refRev = (STATE.refRev or 0) + 1
  end
end
NET.CMD_HANDLERS.PBSEC = handlePbSec
NET.CMD_HANDLERS.CARPB = handlePbSec

NET.CMD_HANDLERS.STAT = function(payload)
  local meta = NET.pendingInspectMeta
  if not meta then return end
  if payload == "STAT|NONE" or string.sub(payload, 1, 12) == "STAT|LEGACY|" then
    local ssFlag, pRaw = string.match(string.sub(payload, 13), "^([01])|(.*)$")
    if not ssFlag then pRaw = string.sub(payload, 13) end
    local legStat = NET.makePlaceholderStat(meta.row, meta.rank, meta.firstMs, "Legacy Run (Pre-v1.3)", true, pRaw)
    if ssFlag then legStat.launchStart = (ssFlag == "1") and "Yes" or "No" end
    TEL.selectedRunStat = legStat
    return
  end
  local f = {}
  for tok in string.gmatch(payload, "([^|]+)") do table.insert(f, tok) end
  if #f < 27 then return end
  local rMs = STATE.parseLapTimeMs(meta.row.time) or 0
  local secList = (TEL.selectedRunStat and TEL.selectedRunStat.sectors) or {}
  local prevHead = (TEL.selectedRunStat and TEL.selectedRunStat.debriefHead) or TEL.pendingDebriefHead
  local prevSub = (TEL.selectedRunStat and TEL.selectedRunStat.debriefSub) or TEL.pendingDebriefSub
  local zR = f[4] or "-2"
  local dP, dZ = string.match(f[18] or "0", "^(%d+):(.+)$")
  local tC, tL = string.match(f[19] or "", "^([^:]+):(%d+)$")
  local aV, rV = string.match(f[24] or "", "^([^:]+):([^:]+)$")
  local wS, wD = string.match(f[25] or "", "^([^:]+):([^:]+)$")
  local matchedCarId = (meta.row.carId and meta.row.carId ~= "") and meta.row.carId or nil
  if not matchedCarId then
    for _, cid in ipairs(STATE.carOrder) do
      if STATE.getCarLabel(cid) == meta.row.car then matchedCarId = cid break end
    end
  end
  TEL.selectedRunStat = {
    driver = meta.row.driver, car = meta.row.car, carId = matchedCarId,
    subtitle = meta.row.car .. " | Recorded " .. (f[27] or ""), time = meta.row.time,
    gap = (meta.rank == 1) and "LEADER" or STATE.formatGapMs(rMs - (meta.firstMs or rMs)),
    launchStart = ((f[28] ~= nil) and (f[28] == "1") or meta.standing) and "Yes" or "No",
    topSpeed = (f[2] or "0") .. " km/h", avgSpeed = (f[3] or "0") .. " km/h",
    zeroToHundred = (zR == "-2") and "N/A (Rolling)" or ((zR == "-1") and "N/A" or (zR .. " s")),
    fullThrottle = (f[5] or "0") .. "%", braking = (f[6] or "0") .. "%", coasting = (f[7] or "0") .. "%",
    handbrakeTime = (f[8] or "0") .. " s", airTime = (f[9] or "0") .. " s", dirtTime = (f[10] or "0") .. " s",
    slideTime = (f[11] or "0") .. " s", maxLatG = (f[12] or "0") .. " G", maxBrakeG = (f[13] or "0") .. " G",
    spins = f[14] or "0", gearShifts = f[15] or "0", maxRpm = (f[16] or "0") .. " rpm", limiterTime = (f[17] or "0") .. " s",
    damage = (dP and dZ) and (dP .. "% (" .. dZ .. ")") or ((f[18] or "0") .. "%"),
    tireInfo = (tC and tL) and (tC .. " (" .. tL .. "%)") or (f[19] or "N/A"),
    tireTemp = (f[20] or "0") .. " C", fuelUsed = (f[21] or "0") .. " L",
    assistsInput = (string.match(f[22] or "", "^([^:]+)") or "OFF") .. " | " .. (string.match(f[22] or "", ":(.+)$") or "Wheel"),
    weather = APPS.weatherLabel(tonumber(f[23]) or 15),
    temps = (aV and rV) and (aV .. " C / " .. rV .. " C") or (f[24] or "N/A"),
    wind = (wS and wD) and (wS .. " km/h (" .. wD .. " deg)") or (f[25] or "N/A"),
    grip = (f[26] or "100") .. "%", runDate = f[27] or "", sectors = secList, prog = NET.parseProg(f[29]),
    debriefHead = prevHead, debriefSub = prevSub
  }
end

function SOCIAL.resolveDriverKeyFromToken(tok)
  if not tok or tok == "" then return nil, nil end
  local up = string.upper(tok)
  if #up == 4 and SOCIAL.driverByPid and SOCIAL.driverByPid[up] then
    return string.lower(SOCIAL.driverByPid[up]), SOCIAL.driverByPid[up], up
  end
  if #up == 4 and up == pfpState.getMyPid() then
    local myN = ac.getDriverName(0) or "Driver"
    return string.lower(myN), myN, up
  end
  return string.lower(tok), tok, nil
end

NET.CMD_HANDLERS.MYPID = function(payload)
  local pid, revStr = string.match(payload, "^MYPID|([%w]+)|(%d+)$")
  if not pid or #pid ~= 4 then return end
  pid = string.upper(pid)
  local srvRev = tonumber(revStr) or 0
  pfpState.setMyPid(pid, srvRev)
  local myName = ac.getDriverName(0) or "Driver"
  local myLow = string.lower(myName)
  SOCIAL.driverByPid = SOCIAL.driverByPid or {}
  SOCIAL.driverByPid[pid] = myName
  local diskCached = pfpState.cacheByPid and pfpState.cacheByPid[pid] or nil
  local localAv = SOCIAL.getActiveMyAvatarUrl() or ""
  local localQt = SOCIAL.getSavedCustomQuote() or ""
  if localAv ~= "" or localQt ~= "" or (diskCached and (diskCached.rankLabel or "") ~= "") then
    local pObj = SOCIAL.profByDriver[myLow] or SOCIAL.buildFallbackProfile(myName, STATE.selectedCarId)
    pObj.pid, pObj.rev = pid, 0
    if localAv ~= "" then pObj.pfpUrl = localAv end
    if localQt ~= "" then pObj.quote = localQt end
    SOCIAL.profByDriver[myLow], SOCIAL.myCachedProf = pObj, pObj
  end
  if localQt ~= "" and not pfpState.pushedThisSession and (srvRev == 0 or pfpState.djb2Hash4(localQt) ~= pfpState.getMySavedHash()) then
    NET.pushMyProfileToServer(false)
  end
end

NET.CMD_HANDLERS.PKEY = function(payload)
  local pid, key = string.match(payload, "^PKEY|([%w]+)|([%w]+)$")
  if not pid or not key then return end
  pfpState.setMyPid(pid); pfpState.setMyEditKey(key)
  if pfpState.pendingProfilePush then NET.pushMyProfileToServer(true) end
end

NET.CMD_HANDLERS.PROFREV = function(payload)
  local pid, revStr = string.match(payload, "^PROFREV|([%w]+)|(%d+)$")
  if not pid or not revStr then return end
  pid = string.upper(pid)
  local newRev = tonumber(revStr) or 0
  if pid == pfpState.getMyPid() then
    pfpState.setMyRev(newRev)
    if pfpState.awaitingSaveStamp and (not pfpState.masterQueue or #pfpState.masterQueue == 0) then pfpState.awaitingSaveStamp = false end
  end
  local lowKey, dName = SOCIAL.resolveDriverKeyFromToken(pid)
  if lowKey and SOCIAL.profByDriver[lowKey] then
    local pObj = SOCIAL.profByDriver[lowKey]
    if (pObj.rev or 0) ~= newRev then pObj.isServerSynced = false end
    pObj.rev = newRev
    pfpState.saveCachedProfileEntry(pid, newRev, pObj.pfpUrl, pObj.quote)
  elseif dName then pfpState.saveCachedProfileEntry(pid, newRev, "", "") end
end

NET.CMD_HANDLERS.PROFBULK = function(payload)
  local f = {}
  for tok in string.gmatch(payload .. "|", "([^|]*)|") do table.insert(f, tok) end
  if #f < 14 then return end
  local pid, srvRev = string.upper(f[2] or ""), tonumber(f[3]) or 0
  local lowKey, dName = SOCIAL.resolveDriverKeyFromToken(pid)
  if not lowKey or not dName then return end
  local prev = SOCIAL.profByDriver[lowKey]
  local favModel = STATE.resolveCarModel(f[7] or "")
  local srvBestTime = (f[19] and f[19] ~= "" and f[19] ~= "No PB yet") and f[19] or nil
  local srvBestRank = (f[20] and f[20] ~= "" and f[20] ~= "--") and f[20] or nil
  local prof = {
    isServerSynced = true, fetchedAt = STATE.timer or 0, pid = pid, rev = srvRev, driver = dName,
    stages = tonumber(f[4]) or 0, runs = tonumber(f[5]) or 0, podiums = tonumber(f[6]) or 0,
    favCar = (favModel ~= "") and STATE.getCarLabel(favModel) or (prev and prev.favCar) or nil,
    bestTime = srvBestTime or (prev and prev.bestTime) or "No PB yet",
    bestRank = srvBestRank or (prev and prev.bestRank) or "--",
    srvBestTime = srvBestTime,
    srvBestRank = srvBestRank,
    wot = tonumber(f[8]) or 0, brk = tonumber(f[9]) or 0,
    slide = tonumber(f[10]) or 0, air = tonumber(f[11]) or 0, latG = tonumber(f[12]) or 0,
    dmg = tonumber(f[13]) or 0, coast = tonumber(f[14]) or 0, hb = tonumber(f[15]) or 0,
    dirt = tonumber(f[16]) or 0, brkG = tonumber(f[17]) or 0, spins = tonumber(f[18]) or 0,
    stageRuns = tonumber(f[23]) or (tonumber(f[5]) or 0),
    circuitLaps = tonumber(f[24]) or 0,
    dragWins = tonumber(f[25]) or 0,
    driftPts = tonumber(f[26]) or 0,
    driftLast5 = f[27] or "",
    driftPbsBeaten = tonumber(f[28]) or 0,
    rankLabel = prev and prev.rankLabel or nil, rankColor = prev and prev.rankColor or nil,
    sigLabel = prev and prev.sigLabel or nil, sigDesc = prev and prev.sigDesc or nil,
    pfpUrl = prev and prev.pfpUrl or nil, quote = (prev and prev.quote) or ""
  }
  local statsSlice = table.concat({ f[4], f[5], f[6], favModel, f[8], f[9], f[10], f[11], f[12], f[13], f[14], f[15], f[16], f[17], f[18] }, "|")
  local friendsCsv = f[22] or ""
  if friendsCsv ~= "" or f[19] ~= nil then
    local fList = {}
    for fp in string.gmatch(friendsCsv, "([^,]+)") do
      local cleanFp = string.upper(string.gsub(fp, "%s+", ""))
      if #cleanFp == 4 and cleanFp ~= "0000" then table.insert(fList, cleanFp) end
    end
    SOCIAL.friendsByPid[pid] = fList
    animState.lastSocialSync = -10
  end
  if pfpState.socSyncInFlight then pfpState.socSyncDone = (pfpState.socSyncDone or 0) + 1 end
  SOCIAL.profByDriver[lowKey] = prof
  pfpState.saveCachedProfileEntry(pid, srvRev, prof.pfpUrl, prof.quote, statsSlice, friendsCsv)
  if lowKey == string.lower(ac.getDriverName(0) or "") then SOCIAL.myCachedProf = prof; pfpState.setMyRev(srvRev) end
  if SOCIAL.selectedLicenseProf and string.lower(SOCIAL.selectedLicenseProf.driver) == lowKey then SOCIAL.selectedLicenseProf = prof end
end

SOCIAL.friendsByPid = SOCIAL.friendsByPid or {}
SOCIAL.searchResults = SOCIAL.searchResults or {}
SOCIAL.searchQuery = SOCIAL.searchQuery or ""
SOCIAL.searchInFlight = false

function SOCIAL.getDriverPid(driverName)
  if not driverName or driverName == "" then return "" end
  local low = string.lower(driverName)
  if low == string.lower(ac.getDriverName(0) or "") then return pfpState.getMyPid() end
  local info = SOCIAL.allServerDrivers[low]
  if info and info.pid and #info.pid == 4 and info.pid ~= "0000" then return info.pid end
  local cached = SOCIAL.profByDriver[low]
  return (cached and cached.pid and #cached.pid == 4) and cached.pid or ""
end

function SOCIAL.getMyFriendsList()
  local myPid = pfpState.getMyPid()
  return (myPid ~= "" and SOCIAL.friendsByPid[myPid]) or {}
end

function SOCIAL.isServerFriend(driverNameOrPid)
  local pid = (#(driverNameOrPid or "") == 4 and SOCIAL.driverByPid and SOCIAL.driverByPid[string.upper(driverNameOrPid)])
    and string.upper(driverNameOrPid) or SOCIAL.getDriverPid(driverNameOrPid)
  if pid == "" then return SOCIAL.isFriendDriver(driverNameOrPid) end
  for _, fPid in ipairs(SOCIAL.getMyFriendsList()) do
    if fPid == pid then return true end
  end
  return false
end

function SOCIAL.isMutualFriend(driverNameOrPid)
  local myPid = pfpState.getMyPid()
  local pid = (#(driverNameOrPid or "") == 4) and string.upper(driverNameOrPid) or SOCIAL.getDriverPid(driverNameOrPid)
  if myPid == "" or pid == "" or not SOCIAL.isServerFriend(pid) then return false end
  for _, theirFriend in ipairs(SOCIAL.friendsByPid[pid] or {}) do
    if theirFriend == myPid then return true end
  end
  return false
end

function SOCIAL.toggleServerFriend(driverName, explicitPid)
  local pid = (explicitPid and #explicitPid == 4) and string.upper(explicitPid) or SOCIAL.getDriverPid(driverName)
  local key = pfpState.getMyEditKey()
  local myPid = pfpState.getMyPid()
  if pid == "" or pid == "0000" or key == "" or myPid == "" or pid == myPid then
    SOCIAL.toggleFriendDriver(driverName)
    return
  end
  SOCIAL.friendsByPid[myPid] = SOCIAL.friendsByPid[myPid] or {}
  local list = SOCIAL.friendsByPid[myPid]
  local removedIdx = nil
  for i, fPid in ipairs(list) do if fPid == pid then removedIdx = i break end end
  if removedIdx then
    table.remove(list, removedIdx)
    pfpState.enqueue("!fdel|" .. key .. "|" .. pid)
  elseif #list < 24 then
    table.insert(list, pid)
    pfpState.enqueue("!fadd|" .. key .. "|" .. pid)
  end
  animState.lastSocialSync = -10
end

function NET.requestProfileSearch(query)
  local q = string.gsub(string.gsub(query or "", "^%s*(.-)%s*$", "%1"), "[|;\r\n%c]", "")
  if #q < 2 then return end
  SOCIAL.searchQuery = q
  SOCIAL.searchInFlight = true
  SOCIAL.searchSentAt = STATE.timer or 0
  pfpState.queueCmd("!psearch|" .. string.sub(q, 1, 24), true)
end


NET.CMD_HANDLERS.PROFFRIENDS = function(payload)
  local pid, csv = string.match(payload, "^PROFFRIENDS|([%w]+)|(.*)$")
  if not pid or #pid ~= 4 then return end
  pid = string.upper(pid)
  local list = {}
  for tok in string.gmatch(csv or "", "([^,]+)") do
    local fPid = string.upper(string.gsub(tok, "%s+", ""))
    if #fPid == 4 and fPid ~= "0000" then table.insert(list, fPid) end
  end
  SOCIAL.friendsByPid[pid] = list
  animState.lastSocialSync = -10
end

NET.CMD_HANDLERS.PSEARCH = function(payload)
  SOCIAL.searchInFlight = false
  SOCIAL.searchResults = {}
  local body = string.match(payload, "^PSEARCH|(.*)$") or ""
  if body == "" or body == "NONE" then return end
  SOCIAL.driverByPid = SOCIAL.driverByPid or {}
  for tok in string.gmatch(body, "([^,]+)") do
    local pid, dName, cid = string.match(tok, "^([%w]+):([^:]+):(.*)$")
    if pid and #pid == 4 and dName and dName ~= "" then
      pid = string.upper(pid)
      SOCIAL.driverByPid[pid] = dName
      SOCIAL.allServerDrivers[string.lower(dName)] = { pid = pid, name = dName, carId = cid or "" }
      table.insert(SOCIAL.searchResults, { pid = pid, name = dName, carId = cid or "", carName = STATE.getCarLabel(cid or "") })
    end
  end
end

NET.CMD_HANDLERS.SOCSYNC = function(payload)
  if payload == "SOCSYNC|DONE" then
    pfpState.socSyncInFlight = false
    pfpState.lastSocSyncAt = STATE.timer or 0
    if pfpState.pendingSingleSyncLow and SOCIAL.profByDriver[pfpState.pendingSingleSyncLow] then
      SOCIAL.profByDriver[pfpState.pendingSingleSyncLow].isServerSynced = true
      SOCIAL.profByDriver[pfpState.pendingSingleSyncLow].fetchedAt = STATE.timer or 0
    end
    pfpState.pendingSingleSyncLow = nil
  end
end

function SOCIAL.parseHexRgb(hex, fallbackCol)
  local h = string.match(hex or "", "^#?(%x%x%x%x%x%x)$")
  if not h then return fallbackCol end
  return rgbm(tonumber(string.sub(h, 1, 2), 16) / 255, tonumber(string.sub(h, 3, 4), 16) / 255, tonumber(string.sub(h, 5, 6), 16) / 255, 1.0)
end

NET.CMD_HANDLERS.PROFTITLE = function(payload)
  local tok, rLbl, rCol, sLbl, sDesc = string.match(payload, "^PROFTITLE|([^|]+)|([^|]*)|([^|]*)|([^|]*)|(.*)$")
  local lowKey, drv, pid = SOCIAL.resolveDriverKeyFromToken(tok)
  if lowKey and drv and drv ~= "" then
    local prof = SOCIAL.profByDriver[lowKey] or SOCIAL.buildFallbackProfile(drv, "")
    prof.rankLabel = (rLbl and rLbl ~= "") and rLbl or "C  AMATEUR"
    prof.rankColor = (rCol and rCol ~= "") and rCol or "#EDF2FA"
    prof.sigLabel = (sLbl and sLbl ~= "") and sLbl or "CLEAN DRIVER"
    prof.sigDesc = (sDesc and sDesc ~= "") and sDesc or "Balanced throttle, tidy apexes & low wear."
    SOCIAL.profByDriver[lowKey] = prof
    local targetPid = pid or prof.pid
    if targetPid and #targetPid == 4 then
      pfpState.saveCachedProfileEntry(targetPid, prof.rev or 0, prof.pfpUrl, prof.quote, nil, nil, prof.rankLabel, prof.rankColor, prof.sigLabel, prof.sigDesc)
    end
    if lowKey == string.lower(ac.getDriverName(0) or "") then SOCIAL.myCachedProf = prof end
    if SOCIAL.selectedLicenseProf and string.lower(SOCIAL.selectedLicenseProf.driver) == lowKey then SOCIAL.selectedLicenseProf = prof end
  end
end

NET.CMD_HANDLERS.PROFPFP = function(payload)
  local tok, rawU = string.match(payload, "^PROFPFP|([^|]+)|(.*)$")
  local lowKey, drv, pid = SOCIAL.resolveDriverKeyFromToken(tok)
  if lowKey and drv and drv ~= "" then
    local prof = SOCIAL.profByDriver[lowKey] or SOCIAL.buildFallbackProfile(drv, "")
    prof.pfpUrl, prof.isServerSynced, prof.fetchedAt = SOCIAL.sanitizePfpUrl(rawU), true, STATE.timer or 0
    SOCIAL.profByDriver[lowKey] = prof
    if pid or prof.pid then pfpState.saveCachedProfileEntry(pid or prof.pid, prof.rev or 0, prof.pfpUrl, prof.quote) end
    if lowKey == string.lower(ac.getDriverName(0) or "") then
      SOCIAL.myCachedProf = prof
    end
    if SOCIAL.selectedLicenseProf and string.lower(SOCIAL.selectedLicenseProf.driver) == lowKey then SOCIAL.selectedLicenseProf = prof end
  end
end

NET.CMD_HANDLERS.PROFQT = function(payload)
  local tok, rawQ = string.match(payload, "^PROFQT|([^|]+)|(.*)$")
  local lowKey, drv, pid = SOCIAL.resolveDriverKeyFromToken(tok)
  if lowKey and drv and drv ~= "" then
    local prof = SOCIAL.profByDriver[lowKey] or SOCIAL.buildFallbackProfile(drv, "")
    prof.quote, prof.isServerSynced, prof.fetchedAt = (rawQ and rawQ ~= "") and string.sub(rawQ, 1, 42) or "", true, STATE.timer or 0
    SOCIAL.profByDriver[lowKey] = prof
    if pid or prof.pid then pfpState.saveCachedProfileEntry(pid or prof.pid, prof.rev or 0, prof.pfpUrl, prof.quote) end
    if lowKey == string.lower(ac.getDriverName(0) or "") then
      SOCIAL.myCachedProf = prof
      if prof.quote ~= "" and SOCIAL.getSavedCustomQuote() == "" then pfpState.setStoreKey("_quote", prof.quote) end
    end
    if SOCIAL.selectedLicenseProf and string.lower(SOCIAL.selectedLicenseProf.driver) == lowKey then SOCIAL.selectedLicenseProf = prof end
  end
end

NET.CMD_HANDLERS.PROFSTAMP = function(payload)
  local drv, srvStamp = string.match(payload, "^PROFSTAMP|([^|]+)|(%d+)$")
  if drv and srvStamp and string.lower(drv) == string.lower(ac.getDriverName(0) or "") and srvStamp ~= "00000000" then
    pfpState.setStamp(srvStamp)
  end
end

function NET.onChatHud(message, sender)
  local clean = string.lower(string.gsub(message, "^%s*(.-)%s*$", "%1"))
  if string.sub(clean, 1, 5) ~= "[hud]" then
    local myN = ac.getDriverName(0) or ""
    if sender == nil or sender == 0 or (myN ~= "" and sender == myN) then NET.profCooldown = math.max(NET.profCooldown or 0, 1.65) end
  end
  if clean == "!hud" then
    STATE.hudVisible = not STATE.hudVisible
    if STATE.hudVisible and uiStore.bootOnReopen then animState.bootTimer, animState.bootDur = 0, ENGINE.nextBootDuration() end
    return true
  end
  if clean == "!gates" then STATE.gates.debugDraw = not STATE.gates.debugDraw; return true end
  if clean == "!arm" or clean == "!disarm" or clean == "!syncarm" or clean == "!lb" or clean == "!mynum"
     or string.sub(clean, 1, 9) == "!dragreq|" or string.sub(clean, 1, 9) == "!dragacc|"
     or string.sub(clean, 1, 11) == "!dragsplit|" or string.sub(clean, 1, 9) == "!dragwin|"
     or string.sub(clean, 1, 3) == "!p|" or string.sub(clean, 1, 7) == "!batch|" or string.sub(clean, 1, 9) == "!socsync|" or string.sub(clean, 1, 8) == "!lbsync|" or string.sub(clean, 1, 10) == "!lbsearch|" or string.sub(clean, 1, 9) == "!carinfo|"
     or string.sub(clean, 1, 6) == "!fadd|" or string.sub(clean, 1, 6) == "!fdel|" or string.sub(clean, 1, 9) == "!psearch|"
     or string.sub(clean, 1, 5) == "!sms|" or string.sub(clean, 1, 8) == "!report|" or string.sub(clean, 1, 8) == "!finish|"
     or string.sub(clean, 1, 11) == "!routeinit|" or string.sub(clean, 1, 10) == "!routebox|"
     or string.sub(clean, 1, 11) == "!routeedit|" or string.sub(clean, 1, 9) == "!routecp|"
     or string.sub(clean, 1, 10) == "!routedel|" or string.sub(clean, 1, 10) == "!cutexp3d|" or string.sub(clean, 1, 9) == "!nocol3d|"
     or string.sub(clean, 1, 6) == "!tel1|" or string.sub(clean, 1, 6) == "!tel2|" or string.sub(clean, 1, 6) == "!stat|"
     or string.sub(clean, 1, 6) == "!prof|" or string.sub(clean, 1, 9) == "!profchk|"
     or string.sub(clean, 1, 10) == "!setquote|" then
    return true
  end
  local trimmed = string.gsub(message, "^%s*(.-)%s*$", "%1")
  if string.sub(trimmed, 1, 5) == "[HUD]" then
    NET.markRx()
    local payload = string.sub(trimmed, 6)
    if string.sub(payload, 1, 2) == "P|" then
      local msgId, partStr, totalStr, slice = string.match(payload, "^P|([^|]+)|(%d+)/(%d+)|(.*)$")
      local pIdx, tCnt = tonumber(partStr), tonumber(totalStr)
      if msgId and pIdx and tCnt and pIdx >= 1 and tCnt >= 1 and tCnt <= 16 and pIdx <= tCnt then
        local nowT = STATE.timer or 0
        for kId, buf in pairs(pfpState.inboundBuf) do
          if (nowT - (buf.ts or 0)) > 12.0 then pfpState.inboundBuf[kId] = nil end
        end
        local entry = pfpState.inboundBuf[msgId]
        if not entry or entry.total ~= tCnt then entry = { total = tCnt, parts = {}, ts = nowT }; pfpState.inboundBuf[msgId] = entry end
        entry.parts[pIdx] = slice
        local complete = true
        for k = 1, tCnt do if entry.parts[k] == nil then complete = false; break end end
        if complete then
          pfpState.inboundBuf[msgId] = nil
          local fullPayload = table.concat(entry.parts)
          if string.sub(fullPayload, 1, 5) == "[HUD]" then fullPayload = string.sub(fullPayload, 6) end
          local fullCmd = string.match(fullPayload, "^([^|]+)")
          if fullCmd and NET.CMD_HANDLERS[fullCmd] then NET.CMD_HANDLERS[fullCmd](fullPayload) end
        end
      end
      return true
    end
    local cmd = string.match(payload, "^([^|]+)")
    if cmd and NET.CMD_HANDLERS[cmd] then NET.CMD_HANDLERS[cmd](payload) end
    return true
  end

  if string.find(message, "finished ") then
    local myName = ac.getDriverName(0) or ""
    if myName ~= "" and string.find(message, myName .. " finished ", 1, true) and telRec.active and not telRec.sentForRun and telRec.runElapsed >= 5.0 then
      telRec.triggerFinishSend = true
    end
    STATE.stageArmed, STATE.hasLaunched, STATE.serverConfirmedArm, STATE.armDesynced, STATE.holdTimer = false, false, false, false, 0
  end
  return false
end


-- === 08. MAIN LEADERBOARD UI & MODULE EXPORTS ===============================
THEME_RENDERERS.flagship = {
  meta = {
    ver = "v2.0",
    unitCode = "FIA-CTRL",
    tagline = "Powered by [RACE] Engine",
    desc = "Flagship multi-discipline [RACE] 2.0 display with live pace delta, 12-bar RPM & 9-sector splits."
  },
  hoverRate = 14,
  cascadeRate = 4.2,
  frame = function(pos, sz, t)
    local c = 10
    local x0, y0, x1, y1 = pos.x, pos.y, pos.x + sz.x, pos.y + sz.y
    local pts = {
      vec2(x0 + c, y0), vec2(x1 - c, y0), vec2(x1, y0 + c), vec2(x1, y1 - c),
      vec2(x1 - c, y1), vec2(x0 + c, y1), vec2(x0, y1 - c), vec2(x0, y0 + c)
    }
    ui.pathClear()
    for i = 1, 8 do ui.pathLineTo(pts[i]) end
    ui.pathFillConvex(t.winBg)
    for i = 1, 8 do
      ui.drawLine(pts[i], pts[(i % 8) + 1], t.winBorder, 1.2)
    end
    ui.drawRectFilled(vec2(x0 + c + 2, y0 + 1), vec2(x1 - c - 2, y0 + 3.5), t.accent, 1)
    ui.drawLine(vec2(x0 + 4, y0 + 18), vec2(x0 + 4, y0 + c), t.accent, 1.8)
    ui.drawLine(vec2(x0 + 4, y0 + c), vec2(x0 + c, y0 + 4), t.accent, 1.8)
    ui.drawLine(vec2(x1 - 4, y0 + 18), vec2(x1 - 4, y0 + c), t.accent, 1.8)
    ui.drawLine(vec2(x1 - 4, y0 + c), vec2(x1 - c, y0 + 4), t.accent, 1.8)
    ui.drawLine(vec2(x0 + 4, y1 - 18), vec2(x0 + 4, y1 - c), t.accent, 1.6)
    ui.drawLine(vec2(x0 + 4, y1 - c), vec2(x0 + c, y1 - 4), t.accent, 1.6)
  end,
  header = function(winPos, winSize, hdrH, verEndX, rightLimitX, t)
    local gx = verEndX + 12
    if gx + 86 < rightLimitX then
      local gy = winPos.y + math.floor((hdrH - 6) * 0.5)
      local secs = (telRec and telRec.sectors) or {}
      local isLive = telRec and telRec.active
      local pulse = 0.45 + 0.55 * math.abs(math.sin((STATE.timer or 0) * 5.0))
      local nextSec = 10
      for s = 1, 9 do
        if (secs[s] or 0) == 0 then nextSec = s break end
      end
      local dotCol = (STATE.stageArmed or isLive) and t.gainText or t.accent
      ui.drawCircleFilled(vec2(gx + 3, gy + 3), 3, dotCol, 10)
      for s = 1, 9 do
        local tx = gx + 12 + (s - 1) * 8
        local hit = (secs[s] or 0) > 0
        local isCur = isLive and (s == nextSec)
        local col = hit and t.accent or (isCur and rgbm(t.accent.r, t.accent.g, t.accent.b, pulse) or t.cardBg)
        ui.drawRectFilled(vec2(tx, gy), vec2(tx + 5, gy + 6), col, 1)
      end
    end
  end,
  launchBar = function(barPos, barSize, smallLineH, t)
    local x0, y0, x1, y1 = barPos.x, barPos.y, barPos.x + barSize.x, barPos.y + barSize.y
    local textY = y0 + math.max(2, math.floor((barSize.y - smallLineH) * 0.5))
    local lb = STATE.getLaunchBarState()

    ui.drawRectFilled(barPos, barPos + barSize, t.cardBg, 2)
    ENGINE.pushFontStyle("small")
    if lb.isAlert then
      local flash = 0.72 + 0.28 * math.abs(math.sin((STATE.timer or 0) * 8.0))
      ui.drawRectFilled(barPos, barPos + barSize, rgbm(t.desyncBg.r, t.desyncBg.g, t.desyncBg.b, flash), 2)
      ui.setCursor(vec2(x0 + 10, textY))
      ui.textColored(lb.text, rgbm(1, 0.95, 0.95, 1))
    elseif lb.isArmed then
      ui.drawRectFilled(barPos, barPos + barSize, lb.confirmed and t.armedBg or t.syncingBg, 2)
      ui.setCursor(vec2(x0 + 10, textY))
      ui.textColored(lb.text, rgbm(0.95, 1, 0.96, 1))
    elseif lb.isArming then
      ui.drawRectFilled(barPos, vec2(x0 + barSize.x * lb.progress, y1), t.syncingBg, 2)
      ui.setCursor(vec2(x0 + 10, textY))
      ui.textColored(lb.text, rgbm(1, 0.96, 0.88, 1))
    else
      ui.setCursor(vec2(x0 + 10, textY))
      ui.textColored(lb.text, lb.isReady and t.accent or t.textMuted)
    end
    ENGINE.popFontStyle()

    ui.drawRectFilled(vec2(x0, y0), vec2(x0 + 3, y1), t.accent, 0)
  end,
  
  timerStrip = function(stPos, contentW, tSizeMode, t)
    local mLbl = ENGINE.getModeLabels()
    local liveMs = telRec.active and (telRec.runElapsed * 1000) or STATE.lastRunTimeMs
    local stateLbl = telRec.active and "RUN" or (telRec.finishedRun and "END" or "STBY")
    local stateCol = telRec.active and t.titleText or (telRec.finishedRun and t.accent or t.textMuted)
    local timeStr = STATE.formatLiveTimer(liveMs)

    local timerRole = (tSizeMode == "large") and "huge" or ((tSizeMode == "medium") and "title" or "small")
    local dispTimer = (tSizeMode == "small") and (mLbl.timerTitle .. " // " .. timeStr) or timeStr
    local refTimer  = (tSizeMode == "small") and (mLbl.timerTitle .. " // 00:00.0") or "00:00.0"
    ENGINE.pushFontStyle(timerRole)
    local timerM = ui.measureText(refTimer)
    ENGINE.popFontStyle()
    ENGINE.pushFontStyle("small")
    local smallH = ui.measureText("Ag").y
    local bW = ui.measureText("[STBY]").x
    ENGINE.popFontStyle()

    local strat = STATE.resolveSplitStrategy()
    local _, _, botH = STATE.getSplitGridLayout(strat.count, math.max(24, math.ceil(smallH * 2) + 6))
    local topH = math.max(math.ceil(timerM.y) + 8, math.ceil(smallH) + 8)
    local stripH = topH + ((botH > 0) and (botH + 8) or 4)
    local x0, y0 = stPos.x, stPos.y

    ui.drawRectFilled(stPos, stPos + vec2(contentW, stripH), t.cardBg, 1)
    ui.drawRect(stPos, stPos + vec2(contentW, stripH), t.winBorder, 1, 1.0)

    ui.setCursor(vec2(x0 + 8, y0 + 3))
    ENGINE.pushFontStyle(timerRole)
    local actualTimerW = ui.measureText(dispTimer).x
    ui.textColored(dispTimer, stateCol)
    ENGINE.popFontStyle()

    local topMidY = y0 + 4 + math.max(0, math.floor((timerM.y - smallH) * 0.5))
    local penW = telRec.drawLiveCutPenalty(x0 + 14 + actualTimerW, topMidY, x0 + contentW - bW - 12)

    local pace = STATE.computeLivePaceDelta()
    ENGINE.pushFontStyle("small")
    local paceTxt = pace.hasLiveDelta and string.format("%+.2fs (%s)", pace.deltaSec, pace.refTag)
      or ((pace.targetMs > 0) and string.format("%s %s", pace.refTag, STATE.formatLiveTimer(pace.targetMs)) or pace.refTag)
    local paceCol = pace.hasLiveDelta and (pace.isAhead and t.gainText or t.gapText) or ((pace.targetMs > 0) and t.accent or t.textMuted)
    local wfW = 72
    local wfX0 = x0 + contentW - bW - wfW - 16
    local paceX = x0 + 14 + actualTimerW + penW
    if paceX + ui.measureText(paceTxt).x + 8 < wfX0 then
      ui.setCursor(vec2(paceX, topMidY))
      ui.textColored(paceTxt, paceCol)
    end

    ui.setCursor(vec2(x0 + contentW - bW - 8, topMidY))
    ui.textColored("[" .. stateLbl .. "]", telRec.active and t.accent or stateCol)

    if wfX0 > x0 + math.ceil(actualTimerW) + penW + 14 then
      local cC = STATE.getCar()
      local rpm = (cC and cC.rpm) or 0
      local lim = (cC and cC.rpmLimiter and cC.rpmLimiter > 0) and cC.rpmLimiter or 8000
      local rpmFrac = math.max(0, math.min(1, rpm / lim))
      local pkFrac  = math.max(rpmFrac, math.min(1, (telRec.maxRpm or 0) / lim))
      local lit, pkBlk = math.floor(rpmFrac * 12 + 0.5), math.floor(pkFrac * 12 + 0.5)
      local barTop = y0 + math.max(4, math.floor((topH - 6) * 0.5))
      for b = 1, 12 do
        local bx = wfX0 + (b - 1) * 6
        local col = (pkBlk > 1 and b == pkBlk) and t.accent or ((b <= lit) and ((b >= 10) and t.accent or t.titleText) or t.btnBg)
        ui.drawRectFilled(vec2(bx, barTop), vec2(bx + 4, barTop + 6), col, 0)
      end
    end

    UI.drawSectorGridCells(x0 + 6, y0 + topH + 3, contentW - 12, botH, smallH, t)
    ENGINE.popFontStyle()
    return stripH
  end,
  telCard = function(pX, y, cW, h, title, lX, t)
    local c = 5
    local x0, y0, x1, y1 = pX, y, pX + cW, y + h
    ui.pathClear()
    ui.pathLineTo(vec2(x0 + c, y0))
    ui.pathLineTo(vec2(x1, y0))
    ui.pathLineTo(vec2(x1, y1 - c))
    ui.pathLineTo(vec2(x1 - c, y1))
    ui.pathLineTo(vec2(x0, y1))
    ui.pathLineTo(vec2(x0, y0 + c))
    ui.pathFillConvex(t.cardBg)
    ui.drawRectFilled(vec2(x0, y0 + c), vec2(x0 + 3, y1 - 2), t.accent, 0)
    ui.setCursor(vec2(lX, y0 + 4))
    ENGINE.pushFontStyle("small")
    ui.textColored(title, t.cardTitle)
    ENGINE.popFontStyle()
  end,
    socialBg = function(pos, sz, t)
    local x0, y0, x1, y1 = pos.x + 4, pos.y + 4, pos.x + sz.x - 4, pos.y + sz.y - 4
    local c = rgbm(t.accent.r, t.accent.g, t.accent.b, 0.22)
    ui.drawLine(vec2(x0, y0 + 16), vec2(x0, y0), c, 1.4)
    ui.drawLine(vec2(x0, y0), vec2(x0 + 16, y0), c, 1.4)
    ui.drawLine(vec2(x1 - 16, y1), vec2(x1, y1), c, 1.4)
    ui.drawLine(vec2(x1, y1), vec2(x1, y1 - 16), c, 1.4)
  end,
  optionsBounds = function(wPos, wSz, vTop, vBot, vH, t)
    local x0, y0, w = wPos.x + 12, vTop + 2, wSz.x - 24
    local sideW = math.floor(w * 0.28)
    local c = 6
    ui.pathClear()
    ui.pathLineTo(vec2(x0 + c, y0)); ui.pathLineTo(vec2(x0 + sideW, y0))
    ui.pathLineTo(vec2(x0 + sideW, y0 + vH - 4 - c)); ui.pathLineTo(vec2(x0 + sideW - c, y0 + vH - 4))
    ui.pathLineTo(vec2(x0, y0 + vH - 4)); ui.pathLineTo(vec2(x0, y0 + c))
    ui.pathFillConvex(t.cardBg)
    ui.drawRectFilled(vec2(x0, y0 + c), vec2(x0 + 3, y0 + vH - 6), t.accent, 0)

    ENGINE.pushFontStyle("title")
    ui.setCursor(vec2(x0 + 10, y0 + 8)); ui.textColored("[RACE]", t.accent)
    ui.setCursor(vec2(x0 + 10, y0 + 28)); ui.textColored("DISPLAY", t.titleText)
    ENGINE.popFontStyle()
    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(x0 + 10, y0 + 54)); ui.textColored("HUD & TELEM", t.textMuted)
    ui.setCursor(vec2(x0 + 10, y0 + 68)); ui.textColored("CONFIG DECK", t.textMuted)
    for s = 1, 9 do
      local bx = x0 + 10 + ((s - 1) % 3) * 14
      local by = y0 + vH - 66 + math.floor((s - 1) / 3) * 10
      ui.drawRectFilled(vec2(bx, by), vec2(bx + 10, by + 6), (s <= 6) and t.accent or t.btnBg, 1)
    end
    ui.setCursor(vec2(x0 + 10, y0 + vH - 24))
    ui.textColored("Powered by [RACE] Engine", t.accent)
    ENGINE.popFontStyle()
    return { x = x0 + sideW + 6, y = y0, w = w - sideW - 6 }
  end,
  optionsCard = function(cx, cy, cw, ch, t)
    local c = 5
    ui.pathClear()
    ui.pathLineTo(vec2(cx + c, cy)); ui.pathLineTo(vec2(cx + cw, cy))
    ui.pathLineTo(vec2(cx + cw, cy + ch - c)); ui.pathLineTo(vec2(cx + cw - c, cy + ch))
    ui.pathLineTo(vec2(cx, cy + ch)); ui.pathLineTo(vec2(cx, cy + c))
    ui.pathFillConvex(t.cardBg)
    ui.drawRectFilled(vec2(cx, cy + c), vec2(cx + 3, cy + ch - 2), t.accent, 0)
  end,
  menuPage = function(pos, sz, sections, onSelect, t)
    local x0, y0, w, h = pos.x, pos.y, sz.x, sz.y
    local mLbl = ENGINE.getModeLabels()
    local trk = "ACTIVE TRACK"
    pcall(function() if ac.getTrackName then trk = string.upper(ac.getTrackName() or trk) end end)

    ui.drawRectFilled(vec2(x0, y0 + 2), vec2(x0 + w, y0 + 26), t.cardBg, 2)
    ui.drawRectFilled(vec2(x0, y0 + 2), vec2(x0 + 3.5, y0 + 26), t.accent, 0)
    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(x0 + 10, y0 + 7))
    ui.textColored("[RACE] // " .. trk, t.accent)
    local modeTxt = "[" .. mLbl.modeBadge .. "]"
    ui.setCursor(vec2(x0 + w - ui.measureText(modeTxt).x - 10, y0 + 7))
    ui.textColored(modeTxt, t.gainText)
    ENGINE.popFontStyle()

    -- 2x3 Chamfered WRC Tactical Cards
    local gridY = y0 + 32
    local gridH = h - 64
    local colW = math.floor((w - 8) / 2)
    local rowH = math.max(38, math.floor((gridH - 12) / 3))
    local c = 5
    for idx, sec in ipairs(sections) do
      local cx = x0 + ((idx - 1) % 2) * (colW + 8)
      local cy = gridY + math.floor((idx - 1) / 2) * (rowH + 6)
      local hov = UI.isHovered(cx, cy, colW, rowH)
      ui.pathClear()
      ui.pathLineTo(vec2(cx + c, cy)); ui.pathLineTo(vec2(cx + colW, cy))
      ui.pathLineTo(vec2(cx + colW, cy + rowH - c)); ui.pathLineTo(vec2(cx + colW - c, cy + rowH))
      ui.pathLineTo(vec2(cx, cy + rowH)); ui.pathLineTo(vec2(cx, cy + c))
      ui.pathFillConvex(hov and t.btnHover or t.cardBg)
      ui.drawRectFilled(vec2(cx, cy + c), vec2(cx + 3, cy + rowH - 2), (hov or sec.primary) and t.accent or t.btnBorder, 0)
      if hov then
        ui.drawLine(vec2(cx + c, cy), vec2(cx + colW, cy), t.accent, 1.2)
        ui.drawLine(vec2(cx, cy + rowH), vec2(cx + colW - c, cy + rowH), t.accent, 1.2)
      end

      ENGINE.pushFontStyle("main")
      ui.setCursor(vec2(cx + 12, cy + 5))
      ui.textColored(sec.code .. " // " .. sec.title, (hov or sec.primary) and t.accent or t.titleText)
      ENGINE.popFontStyle()
      ENGINE.pushFontStyle("small")
      ui.setCursor(vec2(cx + 12, cy + 23))
      ui.textColored(sec.desc, t.textMuted)
      ENGINE.popFontStyle()
      if hov and ui.mouseClicked(ui.MouseButton.Left) then onSelect(sec.target) end
    end

    local bY = y0 + h - 24
    local qW = math.floor((w - 12) / 3)
    if UI.drawBtn(vec2(x0, bY), vec2(qW, 22), "Reset to Pits", false, "small") then
      pcall(function() if ac.tryToTeleportToPits then ac.tryToTeleportToPits() end end)
      UI.navigateToPage("hud")
    end
    if UI.drawBtn(vec2(x0 + qW + 6, bY), vec2(qW, 22), "Open Mobile", false, "small") then
      if ac.broadcastSharedEvent then ac.broadcastSharedEvent("race.mobile.toggle", {}) end
    end
    if UI.drawBtn(vec2(x0 + (qW + 6) * 2, bY), vec2(w - (qW + 6) * 2, 22), "Hide HUD (Alt+L)", false, "small") then
      STATE.hudVisible = false
    end
  end,
  appLoaderPage = function(pos, sz, registry, t)
    local x0, y0, w, h = pos.x, pos.y, sz.x, sz.y
    local c = 5
    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(x0 + 4, y0 + 4))
    ui.textColored("[RACE] // AUXILIARY TELEMETRY & TRAINER MODULES", t.accent)
    ENGINE.popFontStyle()

    local curY = y0 + 22
    for _, app in ipairs(registry) do
      local itemH = 44
      local hov = UI.isHovered(x0, curY, w, itemH)
      ui.pathClear()
      ui.pathLineTo(vec2(x0 + c, curY)); ui.pathLineTo(vec2(x0 + w, curY))
      ui.pathLineTo(vec2(x0 + w, curY + itemH - c)); ui.pathLineTo(vec2(x0 + w - c, curY + itemH))
      ui.pathLineTo(vec2(x0, curY + itemH)); ui.pathLineTo(vec2(x0, curY + c))
      ui.pathFillConvex(hov and t.btnHover or t.cardBg)
      ui.drawRectFilled(vec2(x0, curY + c), vec2(x0 + 3, curY + itemH - 2), hov and t.accent or t.btnBorder, 0)

      ENGINE.pushFontStyle("small")
      ui.setCursor(vec2(x0 + 12, curY + 5))
      ui.textColored(app.code .. " // " .. app.title, t.titleText)
      ui.setCursor(vec2(x0 + 12, curY + 23))
      ui.textColored(app.desc, t.textMuted)
      local isBuiltin = (app.kind == "builtin")
      local isOpen = APPS.appLoaderState.winOpen and ((isBuiltin and APPS.appLoaderState.activeBuiltin == app.id) or (not isBuiltin and STATE.activeAppletId == app.module))
      if UI.drawBtn(vec2(x0 + w - 76, curY + 10), vec2(68, 24), isOpen and "OPEN" or "LAUNCH", isOpen, "small") then
        APPS.openAppPopout(app)
      end
      ENGINE.popFontStyle()
      curY = curY + itemH + 6
    end

    return (curY - y0)
  end,
  helpBanner = function(sx, sy, sw, hInfo, t)
    local h, c = 114, 8
    ui.pathClear()
    ui.pathLineTo(vec2(sx + c, sy)); ui.pathLineTo(vec2(sx + sw, sy))
    ui.pathLineTo(vec2(sx + sw, sy + h - c)); ui.pathLineTo(vec2(sx + sw - c, sy + h))
    ui.pathLineTo(vec2(sx, sy + h)); ui.pathLineTo(vec2(sx, sy + c))
    ui.pathFillConvex(t.cardBg)
    ui.drawRectFilled(vec2(sx, sy + c), vec2(sx + 4, sy + h - 2), t.accent, 0)
    ui.drawLine(vec2(sx + c, sy), vec2(sx + sw, sy), t.winBorder, 1.1)
    ui.drawLine(vec2(sx, sy + h), vec2(sx + sw - c, sy + h), t.winBorder, 1.1)

    ENGINE.pushFontStyle("title")
    ui.setCursor(vec2(sx + 14, sy + 8)); ui.textColored("[RACE] HUD 2.0  //  Powered by [RACE] Engine", t.accent)
    ENGINE.popFontStyle()

    local mW = 148
    local mx0 = sx + sw - mW - 10
    ui.drawRectFilled(vec2(mx0, sy + 30), vec2(mx0 + mW, sy + h - 10), t.btnBg, 2)
    ui.drawRect(vec2(mx0, sy + 30), vec2(mx0 + mW, sy + h - 10), t.btnBorder, 2, 1.0)
    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(mx0 + 8, sy + 33))
    ui.textColored("ENGINE // " .. tostring(STATE.mode or "STAGE"), t.accent)

    local scanIdx = (math.floor((STATE.timer or 0) * 5.0) % 9) + 1
    local baseLineY = sy + h - 16
    local barHeights = { 16, 22, 12, 24, 19, 14, 25, 20, 27 }
    local isFastBar  = { true, true, false, true, true, false, true, true, true }
    for s = 1, 9 do
      local bx = mx0 + 8 + (s - 1) * 15
      local bh = barHeights[s]
      local col = (s == scanIdx) and t.titleText or (isFastBar[s] and t.gainText or t.gapText)
      ui.drawRectFilled(vec2(bx, baseLineY - bh), vec2(bx + 10, baseLineY), col, 1)
    end

    ui.setCursor(vec2(sx + 14, sy + 32)); ui.textColored("FIRMWARE: " .. hInfo.activeTheme .. " (" .. hInfo.version .. " • " .. hInfo.author .. ")", t.titleText)
    ui.setCursor(vec2(sx + 14, sy + 49)); ui.textColored("SERVER:   " .. hInfo.serverName, t.textPrimary)
    ui.setCursor(vec2(sx + 14, sy + 66)); ui.textColored("TRACK:    " .. hInfo.trackName, t.textPrimary)
    ui.setCursor(vec2(sx + 14, sy + 83)); ui.textColored("ENGINE:   Modular multi-discipline telemetry & timing OS", t.textMuted)
    ENGINE.popFontStyle()
    return h
  end,
  quoteStrip = function(pos, sz, quote, t)
    local x0, y0, w, h, c = pos.x, pos.y, sz.x, sz.y, 4
    ui.pathClear()
    ui.pathLineTo(vec2(x0 + c, y0)); ui.pathLineTo(vec2(x0 + w, y0))
    ui.pathLineTo(vec2(x0 + w, y0 + h - c)); ui.pathLineTo(vec2(x0 + w - c, y0 + h))
    ui.pathLineTo(vec2(x0, y0 + h)); ui.pathLineTo(vec2(x0, y0 + c))
    ui.pathFillConvex(t.cardBg)
    ui.drawRectFilled(vec2(x0, y0 + c), vec2(x0 + 3, y0 + h - 2), t.accent, 0)
    ENGINE.pushFontStyle("small")
    local rawQ = quote
    local disp = "Quote: \"" .. rawQ .. "\""
    while #rawQ > 1 and ui.measureText(disp).x > (w - 18) do
      rawQ = string.sub(rawQ, 1, #rawQ - 1)
      disp = "Quote: \"" .. rawQ .. "...\""
    end
    ui.setCursor(vec2(x0 + 10, y0 + math.max(2, math.floor((h - ui.measureText("Ag").y) * 0.5))))
    ui.textColored(disp, t.textPrimary)
    ENGINE.popFontStyle()
  end
}

ENGINE.alpineOelState = { scroll = 0, peaks = {} }
function UI.drawAlpineOelVisualizer(x0, y0, w, h, isPlaying, t, alpAmb, compactMode)
  local dt = (ac.getDeltaT and ac.getDeltaT()) or 0.016
  local speed = isPlaying and 2.6 or 0.55
  ENGINE.alpineOelState.scroll = (ENGINE.alpineOelState.scroll + dt * speed) % 1.0
  local sc = ENGINE.alpineOelState.scroll
  local nowT = (STATE.timer or 0) * (isPlaying and 5.2 or 1.4)

  ui.pushClipRect(vec2(x0, y0), vec2(x0 + w, y0 + h), true)
  local cx = x0 + math.floor(w * 0.5)
  local horizonY = y0 + math.floor(h * 0.34)

  -- 1. 2001 Alpine OEL 3D Perspective Horizon Grid (scrolling toward the driver!)
  local gridCol = rgbm(t.accent.r, t.accent.g, t.accent.b, isPlaying and 0.30 or 0.16)
  local ambGrid = rgbm(alpAmb.r, alpAmb.g, alpAmb.b, isPlaying and 0.36 or 0.18)
  ui.drawLine(vec2(x0, horizonY), vec2(x0 + w, horizonY), ambGrid, 1.0)
  local rays = 7
  for r = -rays, rays do
    local frac = r / rays
    local topX = cx + frac * (w * 0.14)
    local botX = cx + frac * (w * 0.68)
    ui.drawLine(vec2(topX, horizonY), vec2(botX, y0 + h), (r == 0) and ambGrid or gridCol, 1.0)
  end
  for row = 0, 3 do
    local z = ((row + sc) / 4.0)
    local persp = z * z
    local ry = horizonY + math.floor((y0 + h - horizonY) * persp)
    ui.drawLine(vec2(x0, ry), vec2(x0 + w, ry), gridCol, 1.0)
  end

  -- 2. Center Glowing Harmonic Oscilloscope Ribbon (dual mirrored neon waves)
  local segs = 22
  local segW = w / segs
  local midY = y0 + math.floor(h * 0.52)
  local ampScale = (h * (isPlaying and 0.30 or 0.11))
  local prevTop, prevBot = nil, nil
  for s = 0, segs do
    local nx = s / segs
    local env = math.sin(nx * math.pi)
    local wv = (math.sin(nowT * 1.6 + nx * 9.0) * 0.55 + math.cos(nowT * 2.7 - nx * 14.0) * 0.45) * env
    local px = x0 + s * segW
    local pyTop = midY - math.abs(wv) * ampScale
    local pyBot = midY + math.abs(wv) * (ampScale * 0.65)
    local pTop, pBot = vec2(px, pyTop), vec2(px, pyBot)
    if prevTop then
      ui.drawLine(prevTop, pTop, isPlaying and alpAmb or t.accent, 1.5)
      ui.drawLine(prevBot, pBot, rgbm(t.accent.r, t.accent.g, t.accent.b, 0.65), 1.1)
    end
    prevTop, prevBot = pTop, pBot
  end

  -- 3. Foreground 16-Band Peak-Hold DSP Equalizer Bars
  local cols = compactMode and 14 or 18
  local step = math.max(4, math.floor((w - 10) / cols))
  local eqBase = y0 + h - 2
  local maxBarH = math.max(8, math.floor(h * (compactMode and 0.42 or 0.56)))
  for c = 1, cols do
    local norm = (c - 1) / math.max(1, cols - 1)
    local bass = math.pow(math.abs(math.sin(nowT * 1.15 + c * 0.25)), 2.0) * (1.0 - norm * 0.65)
    local mid  = math.abs(math.sin(nowT * 1.85 + c * 0.68)) * (0.35 + 0.55 * math.sin(norm * math.pi))
    local high = math.abs(math.cos(nowT * 2.95 - c * 1.12)) * (0.25 + norm * 0.65)
    local lvl = isPlaying
      and math.max(0.10, math.min(1.0, bass * 0.62 + mid * 0.48 + high * 0.36))
      or  (0.10 + 0.08 * math.abs(math.sin(nowT + c * 0.5)))

    local pk = ENGINE.alpineOelState.peaks[c] or lvl
    pk = (lvl >= pk) and lvl or math.max(lvl, pk - dt * 0.65)
    ENGINE.alpineOelState.peaks[c] = pk

    local bh = 2 + math.floor(lvl * (maxBarH - 2))
    local pkH = 2 + math.floor(pk * (maxBarH - 2))
    local bx = x0 + 5 + (c - 1) * step
    local bw = math.max(2, step - 2)
    ui.drawRectFilled(vec2(bx, eqBase - bh), vec2(bx + bw, eqBase), (lvl > 0.72) and alpAmb or t.accent, 0)
    ui.drawRectFilled(vec2(bx, eqBase - pkH - 1.5), vec2(bx + bw, eqBase - pkH), alpAmb, 0)
  end
  ui.popClipRect()
end

-- ALPINE CVA (alpine) Motorized Wide-Screen Head-Unit + Live Media Player Suite
THEME_RENDERERS.alpine = {
  meta = {
    ver = "v1.01-CVA",
    unitCode = "CVA-1014R",
    tagline = "Powered by [RACE] Engine",
    desc = "Blue & amber car stereo with music controls, live visualizer, compass & disc carousel."
  },
  hoverRate = 10,
  cascadeRate = 3.8,
  dataLink = function(x, y, h, txOn, rxOn, t)
    local cx = x + 11
    local cy = y + math.floor(h * 0.5)
    local r = math.max(4.5, math.min(5.5, (h - 8) * 0.5))
    local alpAmb = rgbm(1.00, 0.62, 0.14, 1.0)
    local spin = ((STATE.timer or 0) * 5.6) % (math.pi * 2)
    ui.drawCircle(vec2(cx, cy), r, rgbm(t.accent.r, t.accent.g, t.accent.b, 0.35), 16, 1.2)
    ui.drawCircleFilled(vec2(cx, cy), 1.6, t.titleText, 8)
    for lobe = 0, 1 do
      local baseA = spin + lobe * math.pi
      local col = (lobe == 0 and txOn) and alpAmb or (rxOn and t.accent or alpAmb)
      for s = 0, 3 do
        local a0 = baseA + s * 0.24
        local a1 = a0 + 0.24
        ui.drawLine(vec2(cx + math.cos(a0) * r, cy + math.sin(a0) * r), vec2(cx + math.cos(a1) * r, cy + math.sin(a1) * r), col, 1.9)
      end
    end
    return 22
  end,
  frame = function(pos, sz, t)
    local x0, y0, x1, y1 = pos.x, pos.y, pos.x + sz.x, pos.y + sz.y
    local alpAmb = rgbm(1.00, 0.62, 0.14, 0.92)
    ui.drawRectFilled(pos, pos + sz, t.winBg, 4)
    ui.drawRect(pos, pos + sz, t.winBorder, 4, 1.5)
    ui.drawRectFilled(vec2(x0 + 2, y0 + 1), vec2(x1 - 2, y0 + 3.5), t.accent, 2)
    ui.drawRectFilled(vec2(x0 + 4, y1 - 10), vec2(x1 - 4, y1 - 2), rgbm(0.01, 0.03, 0.07, 0.85), 2)
    local dinY, keys = y1 - 8, 6
    local kW = math.min(32, math.floor((sz.x - 48 - (keys - 1) * 6) / keys))
    if kW >= 8 then
      for k = 1, keys do
        local kx = x0 + 16 + (k - 1) * (kW + 6)
        ui.drawRectFilled(vec2(kx, dinY), vec2(kx + kW, dinY + 4), (k == 1) and alpAmb or rgbm(t.accent.r, t.accent.g, t.accent.b, 0.72), 1)
      end
    end
  end,
  header = function(winPos, winSize, hdrH, verEndX, rightLimitX, t)
    local gx = verEndX + 10
    if gx + 96 < rightLimitX then
      local h, gy = 10, winPos.y + math.floor((hdrH - 10) * 0.5)
      for ch = 0, 4 do
        local sx = gx + ch * 5
        ui.pathClear()
        ui.pathLineTo(vec2(sx + 3, gy))
        ui.pathLineTo(vec2(sx + 6, gy))
        ui.pathLineTo(vec2(sx + 3, gy + h))
        ui.pathLineTo(vec2(sx, gy + h))
        ui.pathFillConvex((ch == 0) and rgbm(1.00, 0.62, 0.14, 1.0) or t.accent)
      end
      ui.setCursor(vec2(gx + 32, winPos.y + math.max(7, math.floor((hdrH - ui.measureText("Ag").y) * 0.5))))
      ui.textColored("CVA-1014R", t.accent)
    end
  end,
  launchBar = function(barPos, barSize, smallLineH, t)
    local x0, y0, x1, y1 = barPos.x, barPos.y, barPos.x + barSize.x, barPos.y + barSize.y
    local textY = y0 + math.max(2, math.floor((barSize.y - smallLineH) * 0.5))
    local alpAmb = rgbm(1.00, 0.62, 0.14, 1.0)
    local okM, media = pcall(function() return ac.currentlyPlaying and ac.currentlyPlaying() end)
    local hasMedia = okM and media and media.isPlaying and (media.title or "") ~= ""

    local lb = STATE.getLaunchBarState()
    ui.drawRectFilled(barPos, barPos + barSize, t.cardBg, 3)
    ENGINE.pushFontStyle("small")
    if lb.isAlert then
      ui.drawRectFilled(barPos, barPos + barSize, t.desyncBg, 3)
      ui.setCursor(vec2(x0 + 14, textY))
      ui.textColored(lb.text, rgbm(1, 0.95, 0.95, 1))
    elseif lb.isArmed then
      ui.drawRectFilled(barPos, barPos + barSize, lb.confirmed and t.armedBg or t.syncingBg, 3)
      ui.setCursor(vec2(x0 + 14, textY))
      ui.textColored(lb.confirmed and "NAV LOCK // ARMED - GO!" or "NAV SYNC // LINKING DECK...", rgbm(0.95, 1, 0.96, 1))
    elseif lb.isArming then
      ui.drawRectFilled(barPos, vec2(x0 + barSize.x * lb.progress, y1), t.syncingBg, 3)
      ui.setCursor(vec2(x0 + 14, textY))
      ui.textColored(string.format("LOCKING TRK 01... %d%%", math.floor(lb.progress * 100)), rgbm(1, 0.96, 0.88, 1))
    elseif hasMedia and not lb.isReady then
      local song = ((media.artist and media.artist ~= "") and (media.artist .. " - ") or "") .. media.title
      if #song > 34 then song = string.sub(song, 1, 32) .. ".." end
      ui.setCursor(vec2(x0 + 14, textY))
      ui.textColored("CD/MEDIA: " .. song, t.accent)
    else
      ui.setCursor(vec2(x0 + 14, textY))
      ui.textColored(lb.text, lb.isReady and t.accent or t.textMuted)
    end
    ENGINE.popFontStyle()

    ui.drawRect(barPos, barPos + barSize, t.btnBorder, 3, 1.0)
    ui.pathClear()
    ui.pathLineTo(vec2(x0 + 3, y0 + 2)); ui.pathLineTo(vec2(x0 + 10, y0 + 2))
    ui.pathLineTo(vec2(x0 + 7, y1 - 2)); ui.pathLineTo(vec2(x0, y1 - 2))
    ui.pathFillConvex(alpAmb)
    local linkPad = NET.isDataLinkActive() and 24 or 0
    if hasMedia then
      local pFrac = math.max(0, math.min(1, media.trackProgress or 0))
      local mRight = x1 - 8 - linkPad
      ui.drawRectFilled(vec2(mRight - 56, y0 + 6), vec2(mRight, y1 - 6), t.btnBg, 1)
      ui.drawRectFilled(vec2(mRight - 56, y0 + 6), vec2(mRight - 56 + math.floor(56 * pFrac), y1 - 6), alpAmb, 1)
    end
  end,
  timerStrip = function(stPos, contentW, tSizeMode, t)
    local mLbl = ENGINE.getModeLabels()
    local liveMs = telRec.active and (telRec.runElapsed * 1000) or STATE.lastRunTimeMs
    local stateLbl = telRec.active and "PLAY" or (telRec.finishedRun and "FIN" or "STBY")
    local alpAmb = rgbm(1.00, 0.62, 0.14, 1.0)
    local stateCol = telRec.active and t.accent or (telRec.finishedRun and alpAmb or t.textMuted)
    local timeStr = STATE.formatLiveTimer(liveMs)

    local timerRole = (tSizeMode == "large") and "huge" or ((tSizeMode == "medium") and "title" or "small")
    ENGINE.pushFontStyle(timerRole)
    local timerM = ui.measureText(timeStr)
    ENGINE.popFontStyle()
    ENGINE.pushFontStyle("small")
    local smallH = ui.measureText("Ag").y
    ENGINE.popFontStyle()

    local cellH = math.max(18, math.ceil(smallH) + 5)
    local stripH = math.max((cellH * 3) + 12, math.ceil(timerM.y) + 34)
    local rowH = math.floor((stripH - 12) / 3)
    local x0, y0 = stPos.x, stPos.y

    ui.drawRectFilled(stPos, stPos + vec2(contentW, stripH), t.cardBg, 3)
    ui.drawRect(stPos, stPos + vec2(contentW, stripH), t.btnBorder, 3, 1.0)

    local okM, media = pcall(function() return ac.currentlyPlaying and ac.currentlyPlaying() end)
    local musicOn = (okM and media and media.isPlaying) and true or false

    local leftW = math.max(math.ceil(timerM.x) + 20, math.floor(contentW * 0.42))
    ui.drawRectFilled(vec2(x0 + 4, y0 + 4), vec2(x0 + leftW - 4, y0 + stripH - 4), rgbm(0.02, 0.05, 0.10, 0.78), 2)
    ui.pushFont(ui.Font.Small)
    local brandW = ui.measureText("CVA-1014R").x
    ui.setCursor(vec2(x0 + 10, y0 + 6))
    ui.textColored("CVA-1014R", t.textMuted)
    local bW = ui.measureText("[" .. stateLbl .. "]").x
    ui.setCursor(vec2(x0 + leftW - bW - 10, y0 + 6))
    ui.textColored("[" .. stateLbl .. "]", stateCol)
    ui.popFont()

    -- Vector Media Transport Keys in top-center space (auto-hidden if window is resized super narrow)
    local mbW, mbH, mbGap = 16, 12, 2
    local clusterW = (mbW * 3) + (mbGap * 2)
    local spaceStart = x0 + 12 + brandW
    local spaceEnd = x0 + leftW - bW - 12
    if (spaceEnd - spaceStart) >= clusterW then
      local mbX0 = spaceStart + math.floor(((spaceEnd - spaceStart) - clusterW) * 0.5)
      local mbY = y0 + 6
      for mIdx = 1, 3 do
        local bx = mbX0 + (mIdx - 1) * (mbW + mbGap)
        local hov = UI.isHovered(bx, mbY, mbW, mbH)
        local isPlayBtn = (mIdx == 2)
        local lit = hov or (isPlayBtn and musicOn)
        ui.drawRectFilled(vec2(bx, mbY), vec2(bx + mbW, mbY + mbH), lit and t.btnHover or t.btnBg, 2)
        ui.drawRect(vec2(bx, mbY), vec2(bx + mbW, mbY + mbH), hov and alpAmb or ((isPlayBtn and musicOn) and t.accent or t.btnBorder), 2, 1.0)
        local cx, cy = bx + math.floor(mbW * 0.5), mbY + math.floor(mbH * 0.5)
        local icCol = hov and alpAmb or ((isPlayBtn and musicOn) and t.accent or t.titleText)
        if mIdx == 1 then
          ui.drawRectFilled(vec2(cx - 3.5, cy - 2.5), vec2(cx - 2, cy + 2.5), icCol, 0)
          ui.pathClear()
          ui.pathLineTo(vec2(cx + 3.5, cy - 3)); ui.pathLineTo(vec2(cx + 3.5, cy + 3)); ui.pathLineTo(vec2(cx - 1, cy))
          ui.pathFillConvex(icCol)
        elseif mIdx == 2 then
          if musicOn then
            ui.drawRectFilled(vec2(cx - 3, cy - 2.5), vec2(cx - 1, cy + 2.5), icCol, 0)
            ui.drawRectFilled(vec2(cx + 1, cy - 2.5), vec2(cx + 3, cy + 2.5), icCol, 0)
          else
            ui.pathClear()
            ui.pathLineTo(vec2(cx - 2, cy - 3)); ui.pathLineTo(vec2(cx - 2, cy + 3)); ui.pathLineTo(vec2(cx + 3.5, cy))
            ui.pathFillConvex(icCol)
          end
        else
          ui.pathClear()
          ui.pathLineTo(vec2(cx - 3.5, cy - 3)); ui.pathLineTo(vec2(cx - 3.5, cy + 3)); ui.pathLineTo(vec2(cx + 1, cy))
          ui.pathFillConvex(icCol)
          ui.drawRectFilled(vec2(cx + 2, cy - 2.5), vec2(cx + 3.5, cy + 2.5), icCol, 0)
        end
        if hov and ui.mouseClicked(ui.MouseButton.Left) then
          pcall(function()
            if mIdx == 1 and ac.mediaPreviousTrack then ac.mediaPreviousTrack()
            elseif mIdx == 2 and ac.mediaPlayPause then ac.mediaPlayPause()
            elseif mIdx == 3 and ac.mediaNextTrack then ac.mediaNextTrack() end
          end)
        end
      end
    end

    ENGINE.pushFontStyle(timerRole)
    local tY = y0 + math.max(smallH + 6, math.floor((stripH - timerM.y) * 0.5) - 4)
    ui.setCursor(vec2(x0 + math.max(10, math.floor((leftW - timerM.x) * 0.5)), tY))
    ui.textColored(timeStr, stateCol)
    ENGINE.popFontStyle()

    local pace = STATE.computeLivePaceDelta()
    ENGINE.pushFontStyle("small")
    local paceTxt = pace.hasLiveDelta and string.format("%+.2fs (%s)", pace.deltaSec, pace.refTag)
      or string.format("%s // %s", mLbl.modeBadge, pace.refTag)
    local paceCol = pace.hasLiveDelta and (pace.isAhead and t.gainText or t.gapText) or alpAmb
    local pW = ui.measureText(paceTxt).x
    if pW < leftW - 14 then
      ui.setCursor(vec2(x0 + math.floor((leftW - pW) * 0.5), y0 + stripH - smallH - 14))
      ui.textColored(paceTxt, paceCol)
    end
    ENGINE.popFontStyle()

    -- Sleek Low-Profile Alpine DSP EQ Bars along bottom of HUD Timer Pod (never overlaps timer digits)
    local eqCols = 16
    local eqStep = math.floor((leftW - 20) / eqCols)
    local nowEq = (STATE.timer or 0) * (musicOn and 5.2 or 1.8)
    for c = 1, eqCols do
      local ex = x0 + 10 + (c - 1) * eqStep
      local norm = (c - 1) / math.max(1, eqCols - 1)
      local wave = musicOn
        and math.max(0.12, math.min(1.0, math.pow(math.abs(math.sin(nowEq * 1.15 + c * 0.25)), 2.0) * (1.0 - norm * 0.6) * 0.65 + math.abs(math.sin(nowEq * 1.85 + c * 0.68)) * 0.45))
        or  (0.12 + 0.06 * math.abs(math.sin(nowEq + c * 0.5)))
      local bh = 2 + math.floor(wave * 6)
      local eCol = (wave > 0.74) and alpAmb or t.accent
      ui.drawRectFilled(vec2(ex, y0 + stripH - 6 - bh), vec2(ex + math.max(2, eqStep - 2), y0 + stripH - 6), eCol, 0.5)
      if musicOn and bh > 3 then
        ui.drawRectFilled(vec2(ex, y0 + stripH - 8 - bh), vec2(ex + math.max(2, eqStep - 2), y0 + stripH - 7 - bh), alpAmb, 0)
      end
    end



    local strat = STATE.resolveSplitStrategy()
    if strat.count > 0 then
      ui.drawLine(vec2(x0 + leftW + 2, y0 + stripH - 5), vec2(x0 + leftW + 8, y0 + 5), alpAmb, 1.8)
      local rx0 = x0 + leftW + 12
      local rW = contentW - leftW - 16
      ENGINE.pushFontStyle("small")
      if strat.count <= 9 then
        -- Alpine-exclusive 3-column infotainment split rows (used up to 9 splits/checkpoints; >9 uses multi-row grid)
        local gridRows = math.max(1, math.ceil(strat.count / 3))
        local dynRowH = math.floor((stripH - 8 - (gridRows - 1) * 2) / gridRows)
        local cellW = math.floor((rW - 8) / 3)
        local eval = STATE.getSplitDeltaEval(strat)
        local lblPrefix = strat.prefix or "S"
        for s = 1, strat.count do
          local cData = eval.cells[s]
          local colIdx = (s - 1) % 3
          local rowIdx = math.floor((s - 1) / 3)
          local bx = rx0 + colIdx * (cellW + 4)
          local by = y0 + 4 + rowIdx * (dynRowH + 2)
          local hit, splitVal, delta, isF = cData.hit, cData.segVal, cData.segDelta, cData.isFaster
          ui.drawRectFilled(vec2(bx, by), vec2(bx + cellW, by + dynRowH), not hit and t.secIdleBg or (isF and t.secFastBg or t.secSlowBg), 2)
          ui.drawRectFilled(vec2(bx, by), vec2(bx + 2.5, by + dynRowH), not hit and t.btnBorder or (isF and t.accent or alpAmb), 0)
          ui.setCursor(vec2(bx + 6, by + math.max(1, math.floor((dynRowH - smallH) * 0.5))))
          ui.textColored(lblPrefix .. s, t.textMain)
          local vTxt = not hit and "--" or (delta and string.format("%+.2f", delta) or string.format("%.2f", splitVal))
          ui.setCursor(vec2(bx + cellW - ui.measureText(vTxt).x - 5, by + math.max(1, math.floor((dynRowH - smallH) * 0.5))))
          ui.textColored(vTxt, not hit and t.secIdleTx or (isF and t.secFastTx or t.secSlowTx))
        end
      else
        UI.drawSectorGridCells(rx0, y0 + 4, rW, stripH - 8, smallH, t, { prefix = "S", showBorder = false, leftAccent = alpAmb })
      end
      ENGINE.popFontStyle()
    end
    return stripH
  end,
  telCard = function(pX, y, cW, h, title, lX, t)
    local alpAmb = rgbm(1.00, 0.62, 0.14, 1.0)
    ui.drawRectFilled(vec2(pX, y), vec2(pX + cW, y + h), t.cardBg, 3)
    ui.drawRect(vec2(pX, y), vec2(pX + cW, y + h), t.btnBorder, 3, 1.0)
    ui.drawRectFilled(vec2(pX, y + 3), vec2(pX + 3, y + math.floor(h * 0.5)), t.accent, 0)
    ui.drawRectFilled(vec2(pX, y + math.floor(h * 0.5)), vec2(pX + 3, y + h - 3), alpAmb, 0)
    ui.setCursor(vec2(lX, y + 4))
    ENGINE.pushFontStyle("small")
    ui.textColored(title, t.cardTitle)
    ENGINE.popFontStyle()
  end,
  socialBg = function(pos, sz, t)
    local alpAmb = rgbm(1.00, 0.62, 0.14, 0.35)
    local x0, y1 = pos.x + 8, pos.y + sz.y - 6
    local cols = 20
    local step = math.max(6, math.floor((sz.x - 16) / cols))
    for c = 1, cols do
      local w = math.abs(math.sin((STATE.timer or 0) * 2.4 + c * 0.55))
      local bh = 2 + math.floor(w * 9)
      ui.drawRectFilled(vec2(x0 + (c - 1) * step, y1 - bh), vec2(x0 + (c - 1) * step + step - 3, y1), (w > 0.75) and alpAmb or rgbm(t.accent.r, t.accent.g, t.accent.b, 0.25), 0)
    end
  end,
  optionsBounds = function(wPos, wSz, vTop, vBot, vH, t)
    local x0, y0, w = wPos.x + 12, vTop + 2, wSz.x - 24
    local alpAmb = rgbm(1.00, 0.62, 0.14, 1.0)
    local sideW = math.floor(w * 0.28)
    ui.drawRectFilled(vec2(x0, y0), vec2(x0 + sideW, y0 + vH - 4), rgbm(0.02, 0.05, 0.11, 0.92), 3)
    ui.drawRect(vec2(x0, y0), vec2(x0 + sideW, y0 + vH - 4), t.winBorder, 3, 1.0)
    ui.drawRectFilled(vec2(x0, y0), vec2(x0 + sideW, y0 + 3), alpAmb, 0)

    ENGINE.pushFontStyle("title")
    ui.setCursor(vec2(x0 + 10, y0 + 8)); ui.textColored("DSP", alpAmb)
    ui.setCursor(vec2(x0 + 10, y0 + 28)); ui.textColored("SETUP", t.titleText)
    ENGINE.popFontStyle()
    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(x0 + 10, y0 + 54)); ui.textColored("CVA-1014R", t.accent)
    ui.setCursor(vec2(x0 + 10, y0 + 68)); ui.textColored("ILLUM & EQ", t.textMuted)
    ENGINE.popFontStyle()

    local eqBase = y0 + vH - 28
    local cols = 8
    local step = math.max(5, math.floor((sideW - 18) / cols))
    for c = 1, cols do
      local ex = x0 + 9 + (c - 1) * step
      local wv = 0.22 + 0.72 * math.abs(math.sin((STATE.timer or 0) * 3.2 + c * 0.65))
      local bh = 4 + math.floor(wv * 32)
      ui.drawRectFilled(vec2(ex, eqBase - bh), vec2(ex + math.max(2, step - 3), eqBase), (wv > 0.75) and alpAmb or t.accent, 0)
    end
    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(x0 + 8, y0 + vH - 22))
    ui.textColored("Powered by [RACE] Engine", t.accent)
    ENGINE.popFontStyle()
    return { x = x0 + sideW + 6, y = y0, w = w - sideW - 6 }
  end,
  optionsCard = function(cx, cy, cw, ch, t)
    local alpAmb = rgbm(1.00, 0.62, 0.14, 1.0)
    ui.drawRectFilled(vec2(cx, cy), vec2(cx + cw, cy + ch), t.cardBg, 3)
    ui.drawRect(vec2(cx, cy), vec2(cx + cw, cy + ch), t.btnBorder, 3, 1.0)
    ui.drawRectFilled(vec2(cx, cy + 2), vec2(cx + 3, cy + math.floor(ch * 0.5)), t.accent, 0)
    ui.drawRectFilled(vec2(cx, cy + math.floor(ch * 0.5)), vec2(cx + 3, cy + ch - 2), alpAmb, 0)
  end,
  
  menuPage = function(pos, sz, sections, onSelect, t)
    local x0, y0, w, h = pos.x, pos.y, sz.x, sz.y
    local alpAmb = rgbm(1.00, 0.62, 0.14, 1.0)
    local okM, media = pcall(function() return ac.currentlyPlaying and ac.currentlyPlaying() end)
    local musicOn = (okM and media and media.isPlaying) and true or false
    local cC = STATE.getCar()

    -- TOP HALF: Dual Multimedia Widgets (Left = 16-Band Peak-Hold EQ Console | Right = Live GPS Compass Widget)
    local topH = math.max(82, math.floor(h * 0.44))
    local leftW = math.floor(w * 0.62) - 4
    local rightW = w - leftW - 6

    -- Widget A: Alpine AI-NET Media & 16-Band Peak-Hold DSP Visualizer
    ui.drawRectFilled(vec2(x0, y0 + 2), vec2(x0 + leftW, y0 + topH), rgbm(0.02, 0.05, 0.11, 0.94), 3)
    ui.drawRect(vec2(x0, y0 + 2), vec2(x0 + leftW, y0 + topH), t.winBorder, 3, 1.1)
    ui.drawRectFilled(vec2(x0, y0 + 2), vec2(x0 + leftW, y0 + 4), alpAmb, 0)

    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(x0 + 8, y0 + 7))
    ui.textColored(musicOn and "CD-TEXT // NOW PLAYING" or "BASS ENGINE // DSP AUDIO", alpAmb)

    -- Tactile Alpine 2-DIN Vector Media Transport Keys (tucked neatly inside right edge above EQ)
    local mbW, mbH, mbGap = 20, 14, 3
    local mbY = y0 + 6
    local mbX0 = x0 + leftW - (mbW * 3) - (mbGap * 2) - 8
    for mIdx = 1, 3 do
      local bx = mbX0 + (mIdx - 1) * (mbW + mbGap)
      local hov = UI.isHovered(bx, mbY, mbW, mbH)
      local isPlayBtn = (mIdx == 2)
      local lit = hov or (isPlayBtn and musicOn)
      ui.drawRectFilled(vec2(bx, mbY), vec2(bx + mbW, mbY + mbH), lit and t.btnHover or t.btnBg, 2)
      ui.drawRect(vec2(bx, mbY), vec2(bx + mbW, mbY + mbH), hov and alpAmb or ((isPlayBtn and musicOn) and t.accent or t.btnBorder), 2, 1.0)
      local cx, cy = bx + math.floor(mbW * 0.5), mbY + math.floor(mbH * 0.5)
      local icCol = hov and alpAmb or ((isPlayBtn and musicOn) and t.accent or t.titleText)
      if mIdx == 1 then
        ui.drawRectFilled(vec2(cx - 4, cy - 3), vec2(cx - 2.5, cy + 3), icCol, 0)
        ui.pathClear()
        ui.pathLineTo(vec2(cx + 4, cy - 3.5)); ui.pathLineTo(vec2(cx + 4, cy + 3.5)); ui.pathLineTo(vec2(cx - 1.5, cy))
        ui.pathFillConvex(icCol)
      elseif mIdx == 2 then
        if musicOn then
          ui.drawRectFilled(vec2(cx - 3.5, cy - 3), vec2(cx - 1, cy + 3), icCol, 0)
          ui.drawRectFilled(vec2(cx + 1, cy - 3), vec2(cx + 3.5, cy + 3), icCol, 0)
        else
          ui.pathClear()
          ui.pathLineTo(vec2(cx - 2.5, cy - 3.5)); ui.pathLineTo(vec2(cx - 2.5, cy + 3.5)); ui.pathLineTo(vec2(cx + 4, cy))
          ui.pathFillConvex(icCol)
        end
      else
        ui.pathClear()
        ui.pathLineTo(vec2(cx - 4, cy - 3.5)); ui.pathLineTo(vec2(cx - 4, cy + 3.5)); ui.pathLineTo(vec2(cx + 1.5, cy))
        ui.pathFillConvex(icCol)
        ui.drawRectFilled(vec2(cx + 2.5, cy - 3), vec2(cx + 4, cy + 3), icCol, 0)
      end
      if hov and ui.mouseClicked(ui.MouseButton.Left) then
        pcall(function()
          if mIdx == 1 and ac.mediaPreviousTrack then ac.mediaPreviousTrack()
          elseif mIdx == 2 and ac.mediaPlayPause then ac.mediaPlayPause()
          elseif mIdx == 3 and ac.mediaNextTrack then ac.mediaNextTrack() end
        end)
      end
    end

    local song = (musicOn and (media.title or "") ~= "")
      and (((media.artist and media.artist ~= "") and (media.artist .. " - ") or "") .. media.title)
      or "FM1 98.5 MHz  •  BASS +4  TREB +2  LOUD"
    while #song > 6 and ui.measureText(song).x > (leftW - 16) do
      song = string.sub(song, 1, #song - 4) .. ".."
    end
    ui.setCursor(vec2(x0 + 8, y0 + 22))
    ui.textColored(song, t.titleText)
    ENGINE.popFontStyle()

    -- Full-Width 2001 Alpine OEL 3D Speed-Tunnel + Dual-Waveform + Peak-Hold EQ Screen
    local vizX0, vizY0 = x0 + 6, y0 + 38
    local vizW = leftW - 12
    local vizH = math.max(24, topH - 42)
    UI.drawAlpineOelVisualizer(vizX0, vizY0, vizW, vizH, musicOn, t, alpAmb, false)

    -- Widget B: Live GPS Navigator Mini-Compass & Speed Readout
    local rx = x0 + leftW + 6
    ui.drawRectFilled(vec2(rx, y0 + 2), vec2(rx + rightW, y0 + topH), rgbm(0.02, 0.05, 0.11, 0.94), 3)
    ui.drawRect(vec2(rx, y0 + 2), vec2(rx + rightW, y0 + topH), t.winBorder, 3, 1.1)
    ui.drawRectFilled(vec2(rx, y0 + 2), vec2(rx + rightW, y0 + 4), t.accent, 0)

    local compC = vec2(rx + math.floor(rightW * 0.5), y0 + math.floor(topH * 0.54))
    local compR = math.max(14, math.min(math.floor(rightW * 0.28), math.floor(topH * 0.30)))
    ui.drawCircle(compC, compR, t.btnBorder, 20, 1.2)
    local hdg = (cC and cC.compass) or ((STATE.timer or 0) * 0.4)
    local nx, ny = math.sin(hdg) * (compR - 3), -math.cos(hdg) * (compR - 3)
    ui.drawLine(compC, compC + vec2(nx, ny), alpAmb, 2.0)
    ui.drawLine(compC, compC - vec2(nx * 0.6, ny * 0.6), t.accent, 1.5)
    ui.drawCircleFilled(compC, 2.2, t.titleText, 8)

    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(rx + 8, y0 + 7))
    ui.textColored("GPS // " .. ENGINE.getModeLabels().modeBadge, t.accent)
    local spdStr = string.format("%d km/h", math.floor(((cC and cC.speedKmh) or 0) + 0.5))
    ui.setCursor(vec2(rx + rightW - ui.measureText(spdStr).x - 8, y0 + topH - 18))
    ui.textColored(spdStr, t.titleText)
    ENGINE.popFontStyle()

    -- BOTTOM HALF: 3x2 Illuminated 2-DIN Touch-Screen Source Keypad
    local padY = y0 + topH + 6
    local padH = h - topH - 32
    local keyW = math.floor((w - 12) / 3)
    local keyH = math.max(26, math.floor((padH - 6) / 2))
    for idx, sec in ipairs(sections) do
      local cIdx = (idx - 1) % 3
      local rIdx = math.floor((idx - 1) / 3)
      local kx = x0 + cIdx * (keyW + 6)
      local ky = padY + rIdx * (keyH + 6)
      local hov = UI.isHovered(kx, ky, keyW, keyH)
      ui.drawRectFilled(vec2(kx, ky), vec2(kx + keyW, ky + keyH), hov and t.btnHover or t.btnBg, 3)
      ui.drawRect(vec2(kx, ky), vec2(kx + keyW, ky + keyH), hov and t.accent or (sec.primary and alpAmb or t.btnBorder), 3, hov and 1.3 or 1.0)
      -- Glowing Alpine tactile button LED bar at top of key
      ui.drawRectFilled(vec2(kx + 6, ky + 3), vec2(kx + keyW - 6, ky + 5.5), (hov or sec.primary) and alpAmb or t.accent, 1)

      ENGINE.pushFontStyle("small")
      local lbl = sec.title
      ui.setCursor(vec2(kx + math.max(4, math.floor((keyW - ui.measureText(lbl).x) * 0.5)), ky + math.max(8, math.floor((keyH - 10) * 0.5))))
      ui.textColored(lbl, (hov or sec.primary) and t.titleText or t.textPrimary)
      ENGINE.popFontStyle()
      if hov and ui.mouseClicked(ui.MouseButton.Left) then onSelect(sec.target) end
    end

    local dkY = y0 + h - 22
    local qW = math.floor((w - 12) / 3)
    if UI.drawBtn(vec2(x0, dkY), vec2(qW, 20), "Reset to Pits", false, "small") then
      pcall(function() if ac.tryToTeleportToPits then ac.tryToTeleportToPits() end end)
      UI.navigateToPage("hud")
    end
    if UI.drawBtn(vec2(x0 + qW + 6, dkY), vec2(qW, 20), "Open Mobile", false, "small") then
      if ac.broadcastSharedEvent then ac.broadcastSharedEvent("race.mobile.toggle", {}) end
    end
    if UI.drawBtn(vec2(x0 + (qW + 6) * 2, dkY), vec2(w - (qW + 6) * 2, 20), "Hide HUD (Alt+L)", false, "small") then
      STATE.hudVisible = false
    end
  end,
  appLoaderPage = function(pos, sz, registry, t)
    local x0, y0, w, h = pos.x, pos.y, sz.x, sz.y
    local alpAmb = rgbm(1.00, 0.62, 0.14, 1.0)

    local total = #registry
    local selIdx = APPS.appLoaderState.alpineIdx or 1
    if selIdx < 1 or selIdx > total then selIdx = 1 end
    APPS.appLoaderState.alpineIdx = selIdx
    local curAnim = APPS.appLoaderState.alpineAnim or selIdx
    local dt = (ac.getDeltaT and ac.getDeltaT()) or 0.016
    -- Subtle 2001 head-unit DSP micro-hesitation on initial sweep, then smooth glide
    local diff = selIdx - curAnim
    if math.abs(diff) > 0.005 then
      local spd = (math.abs(diff) > 0.65) and 4.2 or 9.5
      curAnim = curAnim + diff * math.min(1, dt * spd)
    else
      curAnim = selIdx
    end
    APPS.appLoaderState.alpineAnim = curAnim
    -- Quantize slightly for authentic 30fps head-unit LCD cadence
    local dispPos = math.floor(curAnim * 24 + 0.5) / 24

    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(x0 + 4, y0 + 4))
    ui.textColored("ALPINE AI-NET // REVOLVING MEDIA DECK", alpAmb)
    local idxTxt = string.format("DISC %02d / %02d", selIdx, total)
    ui.setCursor(vec2(x0 + w - ui.measureText(idxTxt).x - 4, y0 + 4))
    ui.textColored(idxTxt, t.accent)
    ENGINE.popFontStyle()

    -- Revolving Coverflow Stage
    local stageY = y0 + 24
    local stageH = h - 86
    local cxMid = x0 + math.floor(w * 0.5)
    local cyMid = stageY + math.floor(stageH * 0.48)

    local function drawAppVectorIcon(icCx, icCy, r, idx, col, hiCol)
      if idx == 1 then
        for l = -2, 2 do
          ui.drawCircleFilled(vec2(icCx + l * (r * 0.44), icCy), r * 0.16, (l == 2) and hiCol or col, 10)
        end
      elseif idx == 2 then
        ui.drawRect(vec2(icCx - r * 0.65, icCy - r * 0.48), vec2(icCx + r * 0.65, icCy + r * 0.35), col, 2, 1.5)
        ui.drawLine(vec2(icCx - r * 0.3, icCy + r * 0.52), vec2(icCx + r * 0.3, icCy + r * 0.52), hiCol, 2.0)
      elseif idx == 3 then
        ui.drawCircle(vec2(icCx, icCy), r * 0.58, col, 16, 1.3)
        ui.drawCircleFilled(vec2(icCx + r * 0.22, icCy - r * 0.15), r * 0.20, hiCol, 10)
      elseif idx == 4 then
        ui.drawLine(vec2(icCx - r * 0.6, icCy + r * 0.3), vec2(icCx - r * 0.1, icCy - r * 0.35), col, 1.8)
        ui.drawLine(vec2(icCx - r * 0.1, icCy - r * 0.35), vec2(icCx + r * 0.6, icCy + r * 0.1), hiCol, 1.8)
      else
        ui.drawRect(vec2(icCx - r * 0.6, icCy - r * 0.35), vec2(icCx + r * 0.6, icCy + r * 0.35), col, 3, 1.4)
        ui.drawCircleFilled(vec2(icCx + r * 0.28, icCy), r * 0.14, hiCol, 8)
      end
    end

    -- Clip carousel stage strictly inside window bounds & tighten horizontal spacing
    ui.pushClipRect(vec2(x0, stageY - 2), vec2(x0 + w, stageY + stageH + 2), true)
    local order = {}
    for i = 1, total do table.insert(order, i) end
    table.sort(order, function(a, b) return math.abs(a - dispPos) > math.abs(b - dispPos) end)

    for _, idx in ipairs(order) do
      local off = idx - dispPos
      if math.abs(off) <= 2.2 then
        local absO = math.abs(off)
        local sc = math.max(0.55, 1.0 - absO * 0.28)
        local cW = math.floor(math.min(w * 0.48, 220) * sc)
        local cH = math.floor(stageH * 0.86 * sc)
        local cardCx = cxMid + off * (w * 0.23)
        local p0 = vec2(cardCx - cW * 0.5, cyMid - cH * 0.5)
        local p1 = vec2(cardCx + cW * 0.5, cyMid + cH * 0.5)
        local isCenter = absO < 0.35
        local fade = math.max(0.30, 1.0 - absO * 0.38)

        ui.drawRectFilled(p0, p1, rgbm(0.02, 0.05, 0.12, 0.94 * fade), 4)
        ui.drawRect(p0, p1, isCenter and alpAmb or rgbm(t.accent.r, t.accent.g, t.accent.b, 0.70 * fade), 4, isCenter and 1.5 or 1.0)
        ui.drawRectFilled(vec2(p0.x + 2, p0.y + 1), vec2(p1.x - 2, p0.y + 3.5), isCenter and alpAmb or t.accent, 1)

        local app = registry[idx]
        drawAppVectorIcon(cardCx, p0.y + cH * 0.36, math.min(cW, cH) * 0.28, idx,
          rgbm(t.accent.r, t.accent.g, t.accent.b, fade), rgbm(alpAmb.r, alpAmb.g, alpAmb.b, fade))

        ENGINE.pushFontStyle(isCenter and "main" or "small")
        local tLbl = app.title
        while #tLbl > 6 and ui.measureText(tLbl).x > (cW - 12) do
          tLbl = string.sub(tLbl, 1, #tLbl - 4) .. ".."
        end
        ui.setCursor(vec2(cardCx - math.floor(ui.measureText(tLbl).x * 0.5), p0.y + cH * 0.62))
        ui.textColored(tLbl, isCenter and t.titleText or rgbm(t.textMuted.r, t.textMuted.g, t.textMuted.b, fade))
        ENGINE.popFontStyle()

        if isCenter then
          ENGINE.pushFontStyle("small")
          local dLbl = app.desc
          while #dLbl > 8 and ui.measureText(dLbl).x > (cW - 14) do
            dLbl = string.sub(dLbl, 1, #dLbl - 4) .. ".."
          end
          ui.setCursor(vec2(cardCx - math.floor(ui.measureText(dLbl).x * 0.5), p0.y + cH * 0.79))
          ui.textColored(dLbl, t.accent)
          ENGINE.popFontStyle()
        elseif UI.isHovered(p0.x, p0.y, cW, cH) and ui.mouseClicked(ui.MouseButton.Left) then
          APPS.appLoaderState.alpineIdx = idx
        end
      end
    end
    ui.popClipRect()

    -- Bottom Rotary Transport Bar: [< PREV] [LAUNCH DISC] [NEXT >] + [< SOURCE]
    local navY = y0 + h - 54
    local sideW = 72
    local midW = w - (sideW * 2) - 12
    if UI.drawBtn(vec2(x0, navY), vec2(sideW, 24), "<< PREV", false, "small") then
      APPS.appLoaderState.alpineIdx = ((selIdx - 2) % total) + 1
    end
    if UI.drawBtn(vec2(x0 + sideW + 6, navY), vec2(midW, 24), "LOAD: " .. registry[selIdx].title, true, "small") then
      APPS.openAppPopout(registry[selIdx])
    end
    if UI.drawBtn(vec2(x0 + w - sideW, navY), vec2(sideW, 24), "NEXT >>", false, "small") then
      APPS.appLoaderState.alpineIdx = (selIdx % total) + 1
    end
    return (navY + 26 - y0)
  end,
  helpBanner = function(sx, sy, sw, hInfo, t)
    local h, alpAmb = 122, rgbm(1.00, 0.62, 0.14, 1.0)
    ui.drawRectFilled(vec2(sx, sy), vec2(sx + sw, sy + h), rgbm(0.02, 0.05, 0.11, 0.95), 3)
    ui.drawRect(vec2(sx, sy), vec2(sx + sw, sy + h), t.winBorder, 3, 1.2)
    ui.drawRectFilled(vec2(sx, sy), vec2(sx + sw, sy + 3), alpAmb, 0)

    -- Slanted Alpine Chevrons + Title
    for ch = 0, 3 do
      local cx = sx + 12 + ch * 6
      ui.pathClear()
      ui.pathLineTo(vec2(cx + 3, sy + 10)); ui.pathLineTo(vec2(cx + 7, sy + 10))
      ui.pathLineTo(vec2(cx + 4, sy + 24)); ui.pathLineTo(vec2(cx, sy + 24))
      ui.pathFillConvex((ch == 0) and alpAmb or t.accent)
    end
    ENGINE.pushFontStyle("title")
    ui.setCursor(vec2(sx + 42, sy + 8)); ui.textColored("ALPINE CVA-1014R // MOBILE MEDIA STATION", t.titleText)
    ENGINE.popFontStyle()

    -- Right Live Mini OEL Visualizer Screen
    local vW = 124
    local vx0 = sx + sw - vW - 10
    ui.drawRectFilled(vec2(vx0, sy + 32), vec2(vx0 + vW, sy + h - 10), rgbm(0.01, 0.03, 0.07, 0.96), 2)
    ui.drawRect(vec2(vx0, sy + 32), vec2(vx0 + vW, sy + h - 10), t.accent, 2, 1.0)
    UI.drawAlpineOelVisualizer(vx0 + 2, sy + 34, vW - 4, h - 46, true, t, alpAmb, true)

    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(sx + 12, sy + 32)); ui.textColored("SYSTEM ROM: v1.01-CVA  •  Powered by [RACE] Engine", alpAmb)
    ui.setCursor(vec2(sx + 12, sy + 49)); ui.textColored("ABOUT UNIT: Motorized 1-DIN cockpit stereo & track navigator.", t.textPrimary)
    ui.setCursor(vec2(sx + 12, sy + 66)); ui.textColored("AUDIO/NAV:  Live music controls, OEL visualizer & GPS compass.", t.accent)
    ui.setCursor(vec2(sx + 12, sy + 83)); ui.textColored("DISC MENU:  Revolving disc selector for auxiliary modules.", t.textPrimary)
    ui.setCursor(vec2(sx + 12, sy + 100)); ui.textColored("MODE: " .. tostring(STATE.mode or "STAGE") .. "  |  TRACK: " .. hInfo.trackName, t.textMuted)
    ENGINE.popFontStyle()
    return h
  end,
  quoteStrip = function(pos, sz, quote, t)
    local x0, y0, w, h = pos.x, pos.y, sz.x, sz.y
    local alpAmb = rgbm(1.00, 0.62, 0.14, 1.0)
    ui.drawRectFilled(pos, pos + sz, t.cardBg, 3)
    ui.drawRect(pos, pos + sz, t.btnBorder, 3, 1.0)
    ui.pathClear()
    ui.pathLineTo(vec2(x0 + 3, y0 + 2)); ui.pathLineTo(vec2(x0 + 10, y0 + 2))
    ui.pathLineTo(vec2(x0 + 7, y0 + h - 2)); ui.pathLineTo(vec2(x0, y0 + h - 2))
    ui.pathFillConvex(alpAmb)
    ENGINE.pushFontStyle("small")
    local tag = "RDS-TXT:"
    local tagW = ui.measureText(tag).x
    local ty = y0 + math.max(2, math.floor((h - ui.measureText("Ag").y) * 0.5))
    ui.setCursor(vec2(x0 + 14, ty))
    ui.textColored(tag, alpAmb)
    local vx0 = x0 + 18 + tagW
    local vw = w - (vx0 - x0) - 8
    local msg = "\"" .. quote .. "\""
    local mw = ui.measureText(msg).x
    ui.pushClipRect(vec2(vx0, y0 + 1), vec2(vx0 + vw, y0 + h - 1), true)
    if mw <= vw then
      ui.setCursor(vec2(vx0, ty))
      ui.textColored(msg, t.titleText)
    else
      local loopTxt = msg .. "    *    " .. msg
      local span = ui.measureText(msg .. "    *    ").x
      local off = ((STATE.timer or 0) * 28) % math.max(1, span)
      ui.setCursor(vec2(vx0 - off, ty))
      ui.textColored(loopTxt, t.titleText)
    end
    ui.popClipRect()
    ENGINE.popFontStyle()
  end
}

-- MoTeC ADL (motec) 80s/90s Reflective Supertwist LCD + Live Engineer Telemetry Suite (Pass 2)
THEME_RENDERERS.motec = {
  meta = {
    ver = "v3.42-ADL",
    unitCode = "ADL-CAN",
    tagline = "Powered by [RACE] Engine",
    desc = "Green racing logger with 10-LED shift bar, tire temp/fuel readouts & live pace delta."
  },
  hoverRate = 28,
  cascadeRate = 7.5,
  dataLink = function(x, y, h, txOn, rxOn, t)
    local cx = x + 11
    local cy = y + math.floor(h * 0.5)
    local r = math.max(4.0, math.min(4.8, (h - 9) * 0.5))
    local stepIdx = math.floor((STATE.timer or 0) * 12.0) % 8
    local lcdDim = rgbm(0.16, 0.26, 0.08, 0.55)
    local activeCol = (txOn and not rxOn) and rgbm(1.00, 0.74, 0.14, 1.0) or t.accent
    for i = 0, 7 do
      local dist = (stepIdx - i) % 8
      local a0 = (i / 8) * (math.pi * 2) - math.pi * 0.5
      local a1 = ((i + 0.72) / 8) * (math.pi * 2) - math.pi * 0.5
      local col = (dist == 0) and activeCol
        or ((dist == 1) and rgbm(activeCol.r, activeCol.g, activeCol.b, 0.62)
        or ((dist == 2) and rgbm(activeCol.r, activeCol.g, activeCol.b, 0.30) or lcdDim))
      ui.drawLine(vec2(cx + math.cos(a0) * r, cy + math.sin(a0) * r), vec2(cx + math.cos(a1) * r, cy + math.sin(a1) * r), col, 1.6)
    end
    return 22
  end,
  frame = function(pos, sz, t)
    local x0, y0, x1, y1 = pos.x, pos.y, pos.x + sz.x, pos.y + sz.y
    local lcdDim = rgbm(0.16, 0.26, 0.08, 0.85)
    ui.drawRectFilled(pos, pos + sz, t.winBg, 2)
    ui.drawRect(pos, pos + sz, t.winBorder, 2, 1.5)
    ui.drawRect(vec2(x0 + 3, y0 + 3), vec2(x1 - 3, y1 - 3), lcdDim, 1, 1.0)
    local fkY, fkW = y1 - 11, math.floor((sz.x - 44) / 4)
    if fkW >= 36 then
      for k = 1, 4 do
        local fx = x0 + 14 + (k - 1) * (fkW + 5)
        ui.drawRectFilled(vec2(fx, fkY), vec2(fx + fkW, y1 - 2), (k == 1) and t.accent or lcdDim, 1)
      end
    end
  end,
  header = function(winPos, winSize, hdrH, verEndX, rightLimitX, t)
    local gx = verEndX + 10
    if gx + 94 < rightLimitX then
      local gy = winPos.y + math.floor((hdrH - 8) * 0.5)
      local cC = STATE.getCar()
      local rpm = (cC and cC.rpm) or 0
      local lim = (cC and cC.rpmLimiter and cC.rpmLimiter > 0) and cC.rpmLimiter or 8000
      local pct = math.max(0, math.min(1.05, rpm / lim))
      local flash = (pct >= 0.96) and ((math.floor((STATE.timer or 0) * 20) % 2) == 0)
      local lit = (pct > 0.45) and math.floor(((pct - 0.45) / 0.52) * 10 + 0.5) or 0
      for l = 1, 10 do
        local lx = gx + (l - 1) * 9
        local on = flash or (l <= lit)
        local c = (l >= 8) and rgbm(1.0, 0.24, 0.18, 1.0) or ((l >= 5) and rgbm(1.0, 0.74, 0.14, 1.0) or t.accent)
        ui.drawRectFilled(vec2(lx, gy), vec2(lx + 7, gy + 8), on and c or rgbm(0.15, 0.24, 0.07, 0.75), 1)
      end
    end
  end,
  launchBar = function(barPos, barSize, smallLineH, t)
    local x0, y0, x1, y1 = barPos.x, barPos.y, barPos.x + barSize.x, barPos.y + barSize.y
    local textY = y0 + math.max(2, math.floor((barSize.y - smallLineH) * 0.5))
    local lcdDim = rgbm(0.16, 0.26, 0.08, 0.85)
    local cC = STATE.getCar()

    local lb = STATE.getLaunchBarState()
    ui.drawRectFilled(barPos, barPos + barSize, t.cardBg, 1)
    ENGINE.pushFontStyle("small")
    if lb.isAlert then
      ui.drawRectFilled(barPos, barPos + barSize, t.desyncBg, 1)
      ui.setCursor(vec2(x0 + 8, textY))
      ui.textColored(lb.text, rgbm(1, 0.95, 0.95, 1))
    elseif lb.isArmed then
      ui.drawRectFilled(barPos, barPos + barSize, lb.confirmed and t.armedBg or t.syncingBg, 1)
      ui.setCursor(vec2(x0 + 8, textY))
      ui.textColored(lb.confirmed and "LAUNCH CTRL: ARMED [OK]" or "LAUNCH CTRL: CAN SYNC...", rgbm(0.95, 1, 0.96, 1))
    elseif lb.isArming then
      ui.drawRectFilled(barPos, vec2(x0 + barSize.x * lb.progress, y1), t.syncingBg, 1)
      ui.setCursor(vec2(x0 + 8, textY))
      ui.textColored(string.format("ZEROING LAUNCH... %d%%", math.floor(lb.progress * 100)), rgbm(1, 0.96, 0.88, 1))
    elseif telRec.active then
      local tSum = 0
      if cC and cC.wheels then
        for w = 0, 3 do tSum = tSum + ((cC.wheels[w] and cC.wheels[w].tyreCoreTemperature) or 0) end
      end
      local avgT = math.floor((tSum / 4) + 0.5)
      local fuelL = TEL.getCarFuelLiters(cC)
      local tCol = (avgT > 105) and rgbm(1.0, 0.30, 0.22, 1.0) or ((avgT < 50 and avgT > 0) and rgbm(0.38, 0.84, 1.0, 1.0) or t.textPrimary)
      ui.setCursor(vec2(x0 + 8, textY))
      ui.textColored(string.format("TYRE:%dC | FUEL:%.1fL", avgT, fuelL), tCol)
    else
      ui.setCursor(vec2(x0 + 8, textY))
      ui.textColored(lb.text, lb.isReady and t.accent or t.textPrimary)
    end
    ENGINE.popFontStyle()

    ui.drawRect(barPos, barPos + barSize, lcdDim, 1, 1.0)
    local linkPad = NET.isDataLinkActive() and 24 or 0
    local gas, brk = (cC and cC.gas) or 0, (cC and cC.brake) or 0
    local bx0 = x1 - 76 - linkPad
    ui.drawRectFilled(vec2(bx0, y0 + 4), vec2(bx0 + 34, y1 - 4), t.btnBg, 0)
    ui.drawRect(vec2(bx0, y0 + 4), vec2(bx0 + 34, y1 - 4), lcdDim, 0, 1)
    ui.drawRectFilled(vec2(bx0 + 1, y0 + 5), vec2(bx0 + 1 + math.floor(32 * gas), y1 - 5), t.accent, 0)
    ui.drawRectFilled(vec2(bx0 + 38, y0 + 4), vec2(bx0 + 72, y1 - 4), t.btnBg, 0)
    ui.drawRect(vec2(bx0 + 38, y0 + 4), vec2(bx0 + 72, y1 - 4), lcdDim, 0, 1)
    ui.drawRectFilled(vec2(bx0 + 39, y0 + 5), vec2(bx0 + 39 + math.floor(32 * brk), y1 - 5), rgbm(1.0, 0.26, 0.20, 1.0), 0)
  end,
  
  timerStrip = function(stPos, contentW, tSizeMode, t)
    local mLbl = ENGINE.getModeLabels()
    local liveMs = telRec.active and (telRec.runElapsed * 1000) or STATE.lastRunTimeMs
    local timeStr = STATE.formatLiveTimer(liveMs)
    local dispTimer = (tSizeMode == "small") and (mLbl.timerTitle .. " // " .. timeStr) or timeStr
    local lcdDim = rgbm(0.16, 0.26, 0.08, 0.85)

    local timerRole = (tSizeMode == "large") and "huge" or ((tSizeMode == "medium") and "title" or "small")
    ENGINE.pushFontStyle(timerRole)
    local timerM = ui.measureText(dispTimer)
    ENGINE.popFontStyle()
    ENGINE.pushFontStyle("small")
    local smallH = ui.measureText("Ag").y
    ENGINE.popFontStyle()

    local strat = STATE.resolveSplitStrategy()
    local _, _, botH = STATE.getSplitGridLayout(strat.count, math.max(26, math.ceil(smallH * 2) + 8))
    local topH = math.max(math.ceil(timerM.y) + 8, math.ceil(smallH * 2) + 8)
    local stripH = topH + ((botH > 0) and (botH + 8) or 4)
    local x0, y0 = stPos.x, stPos.y

    ui.drawRectFilled(stPos, stPos + vec2(contentW, stripH), t.cardBg, 1)
    ui.drawRect(stPos, stPos + vec2(contentW, stripH), t.winBorder, 1, 1.2)

    local cC = STATE.getCar()
    local estStr = "--:--.-"
    if telRec.active and cC and telRec.runElapsed > 2.0 then
      local s0, s1 = STATE.targetStartSp or 0, (STATE.learnedFinishSp > 0.05) and STATE.learnedFinishSp or 1.0
      local span = (s1 > s0) and (s1 - s0) or ((1.0 - s0) + s1)
      local cov = STATE.signedSplineDelta(cC.splinePosition, s0)
      if cov < 0 then cov = cov + 1.0 end
      local pct = cov / math.max(0.05, span)
      if pct > 0.03 then estStr = STATE.formatLiveTimer((telRec.runElapsed / pct) * 1000) end
    elseif telRec.finishedRun then
      estStr = timeStr
    end
    local spdStr = string.format("%03d km/h", math.floor((telRec.topSpeed or (cC and cC.speedKmh or 0)) + 0.5))

    local pace = STATE.computeLivePaceDelta()
    local midLbl = (pace.hasLiveDelta or pace.targetMs > 0) and pace.refTag or "EST FINISH"
    local midVal = pace.hasLiveDelta and string.format("%+.2fs", pace.deltaSec)
      or ((pace.targetMs > 0) and STATE.formatLiveTimer(pace.targetMs) or estStr)
    local midCol = pace.hasLiveDelta and (pace.isAhead and t.accent or t.gapText) or t.textPrimary

    local leftW = math.max(math.ceil(timerM.x) + 18, math.floor(contentW * 0.44))
    ui.drawRect(vec2(x0 + 4, y0 + 3), vec2(x0 + leftW, y0 + topH), lcdDim, 0, 1)
    ui.setCursor(vec2(x0 + 10, y0 + math.max(4, math.floor((topH - timerM.y) * 0.5) + 1)))
    ENGINE.pushFontStyle(timerRole)
    ui.textColored(dispTimer, telRec.active and t.accent or t.textPrimary)
    ENGINE.popFontStyle()

    local remW = contentW - leftW - 8
    local subW = math.floor((remW - 2) / 2)
    local subCells = {
      { lbl = midLbl,     val = midVal, col = midCol },
      { lbl = "PEAK SPD", val = spdStr, col = t.accent }
    }
    ENGINE.pushFontStyle("small")
    for i, sc in ipairs(subCells) do
      local cx = x0 + leftW + 2 + (i - 1) * (subW + 2)
      ui.drawRect(vec2(cx, y0 + 3), vec2(cx + subW, y0 + topH), lcdDim, 0, 1)
      local textTop = y0 + math.max(4, math.floor((topH - smallH * 2) * 0.5))
      ui.setCursor(vec2(cx + 6, textTop))
      ui.textColored(sc.lbl, t.textMuted)
      ui.setCursor(vec2(cx + 6, textTop + smallH))
      ui.textColored(sc.val, sc.col)
    end

    UI.drawSectorGridCells(x0 + 4, y0 + topH + 4, contentW - 8, botH, smallH, t, { prefix = "S", fastTx = t.accent })
    ENGINE.popFontStyle()
    return stripH
  end,
  telCard = function(pX, y, cW, h, title, lX, t)
    ui.drawRectFilled(vec2(pX, y), vec2(pX + cW, y + h), t.cardBg, 1)
    ui.drawRect(vec2(pX, y), vec2(pX + cW, y + h), t.winBorder, 1, 1.0)
    ui.drawRectFilled(vec2(pX, y), vec2(pX + cW, y + 16), t.accent, 0)
    ui.setCursor(vec2(lX, y + 2))
    ENGINE.pushFontStyle("small")
    ui.textColored(title, rgbm(0.04, 0.07, 0.02, 1.0))
    ENGINE.popFontStyle()
  end,
  socialBg = function(pos, sz, t)
    local dim = rgbm(0.16, 0.26, 0.08, 0.35)
    ui.drawRect(vec2(pos.x, pos.y + 2), vec2(pos.x + sz.x, pos.y + sz.y - 4), dim, 1, 1.0)
    ui.drawLine(vec2(pos.x, pos.y + 24), vec2(pos.x + sz.x, pos.y + 24), dim, 1.0)
  end,
  optionsBounds = function(wPos, wSz, vTop, vBot, vH, t)
    local x0, y0, w = wPos.x + 12, vTop + 2, wSz.x - 24
    local darkInk = rgbm(0.04, 0.07, 0.02, 1.0)
    -- Top-Docked MoTeC ECU Calibration Header (full width below!)
    ui.drawRectFilled(vec2(x0, y0), vec2(x0 + w, y0 + 28), t.cardBg, 1)
    ui.drawRect(vec2(x0, y0), vec2(x0 + w, y0 + 28), t.winBorder, 1, 1.0)
    ui.drawRectFilled(vec2(x0, y0), vec2(x0 + 96, y0 + 28), t.accent, 0)
    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(x0 + 8, y0 + 7)); ui.textColored("ADL // SETUP", darkInk)
    ui.setCursor(vec2(x0 + 106, y0 + 7)); ui.textColored("Powered by [RACE] Engine   |   CAN: 1MBPS [OK]", t.accent)
    ENGINE.popFontStyle()
    return { x = x0, y = y0 + 34, w = w }
  end,
  optionsCard = function(cx, cy, cw, ch, t)
    ui.drawRectFilled(vec2(cx, cy), vec2(cx + cw, cy + ch), t.cardBg, 1)
    ui.drawRect(vec2(cx, cy), vec2(cx + cw, cy + ch), t.winBorder, 1, 1.0)
    ui.drawRectFilled(vec2(cx, cy), vec2(cx + cw, cy + 3), t.accent, 0)
  end,
  menuPage = function(pos, sz, sections, onSelect, t)
    local x0, y0, w, h = pos.x, pos.y, sz.x, sz.y
    local lcdDim = rgbm(0.16, 0.26, 0.08, 0.85)
    local darkInk = rgbm(0.04, 0.07, 0.02, 1.0)
    local focIdx = APPS.appLoaderState.motecFocus or 1

    -- Top Horizontal 6-Page ECU Register Tab Bar (P1 .. P6)
    local tabW = math.floor((w - 20) / 6)
    for idx, sec in ipairs(sections) do
      local tx = x0 + (idx - 1) * (tabW + 4)
      local hov = UI.isHovered(tx, y0 + 2, tabW, 26)
      if hov then focIdx = idx; APPS.appLoaderState.motecFocus = idx end
      local active = (idx == focIdx)
      ui.drawRectFilled(vec2(tx, y0 + 2), vec2(tx + tabW, y0 + 28), active and t.accent or t.cardBg, 1)
      ui.drawRect(vec2(tx, y0 + 2), vec2(tx + tabW, y0 + 28), active and t.accent or lcdDim, 1, 1.0)
      ENGINE.pushFontStyle("small")
      local lbl = "P" .. idx .. ":" .. string.sub(sec.title, 1, 4)
      ui.setCursor(vec2(tx + math.max(3, math.floor((tabW - ui.measureText(lbl).x) * 0.5)), y0 + 8))
      ui.textColored(lbl, active and darkInk or t.accent)
      ENGINE.popFontStyle()
      if hov and ui.mouseClicked(ui.MouseButton.Left) then onSelect(sec.target) end
    end

    -- Center Reflective LCD ECU Viewport (Focused Page Preview + Live Sensor Readouts)
    local vpY, vpH = y0 + 34, h - 64
    local foc = sections[focIdx] or sections[1]
    ui.drawRectFilled(vec2(x0, vpY), vec2(x0 + w, vpY + vpH), t.cardBg, 1)
    ui.drawRect(vec2(x0, vpY), vec2(x0 + w, vpY + vpH), t.winBorder, 1, 1.1)
    ui.drawRectFilled(vec2(x0, vpY), vec2(x0 + w, vpY + 20), t.accent, 0)
    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(x0 + 8, vpY + 3))
    ui.textColored("ACTIVE REGISTER // P" .. focIdx .. " - " .. foc.title, darkInk)
    ui.setCursor(vec2(x0 + 10, vpY + 28))
    ui.textColored(">> " .. foc.desc, t.titleText)

    local cC = STATE.getCar()
    local rpm = math.floor((cC and cC.rpm or 0) + 0.5)
    local spd = math.floor((cC and cC.speedKmh or 0) + 0.5)
    local fuel = TEL.getCarFuelLiters(cC)
    ui.setCursor(vec2(x0 + 10, vpY + 48))
    ui.textColored(string.format("ECU BUS:  RPM %04d  |  SPD %03d km/h  |  FUEL %.1f L  |  MODE %s", rpm, spd, fuel, ENGINE.getModeLabels().modeBadge), t.accent)
    if UI.drawBtn(vec2(x0 + 10, vpY + vpH - 30), vec2(w - 20, 22), "EXECUTE REGISTER P" .. focIdx .. " (" .. foc.title .. ")", true, "small") then
      onSelect(foc.target)
    end
    ENGINE.popFontStyle()

    local fkY, fkW = y0 + h - 22, math.floor((w - 18) / 4)
    if UI.drawBtn(vec2(x0, fkY), vec2(fkW, 20), "F1:PITS", false, "small") then
      pcall(function() if ac.tryToTeleportToPits then ac.tryToTeleportToPits() end end)
      UI.navigateToPage("hud")
    end
    if UI.drawBtn(vec2(x0 + fkW + 6, fkY), vec2(fkW, 20), "F2:MOBILE", false, "small") then
      if ac.broadcastSharedEvent then ac.broadcastSharedEvent("race.mobile.toggle", {}) end
    end
    if UI.drawBtn(vec2(x0 + (fkW + 6) * 2, fkY), vec2(fkW, 20), "F3:HIDE", false, "small") then
      STATE.hudVisible = false
    end
    if UI.drawBtn(vec2(x0 + (fkW + 6) * 3, fkY), vec2(w - (fkW + 6) * 3, 20), "F4:LIVE", true, "small") then UI.navigateToPage("hud") end
  end,
  appLoaderPage = function(pos, sz, registry, t)
    local x0, y0, w, h = pos.x, pos.y, sz.x, sz.y
    local lcdDim = rgbm(0.16, 0.26, 0.08, 0.85)
    local darkInk = rgbm(0.04, 0.07, 0.02, 1.0)
    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(x0 + 4, y0 + 4))
    ui.textColored("MoTeC ADL // CALIBRATION & DIAGNOSTIC CHANNELS", t.accent)
    ENGINE.popFontStyle()

    local curY = y0 + 22
    for idx, app in ipairs(registry) do
      local itemH = 44
      local hov = UI.isHovered(x0, curY, w, itemH)
      ui.drawRectFilled(vec2(x0, curY), vec2(x0 + w, curY + itemH), t.cardBg, 1)
      ui.drawRect(vec2(x0, curY), vec2(x0 + w, curY + itemH), hov and t.accent or lcdDim, 1, 1.0)
      ui.drawRectFilled(vec2(x0, curY), vec2(x0 + 56, curY + itemH), hov and t.accent or lcdDim, 0)

      ENGINE.pushFontStyle("small")
      ui.setCursor(vec2(x0 + 8, curY + 14))
      ui.textColored("CH-0" .. idx, hov and darkInk or t.accent)
      ui.setCursor(vec2(x0 + 64, curY + 5))
      ui.textColored(app.title, t.titleText)
      ui.setCursor(vec2(x0 + 64, curY + 23))
      ui.textColored(app.desc, t.textMuted)
      local isBuiltin = (app.kind == "builtin")
      local isOpen = APPS.appLoaderState.winOpen and ((isBuiltin and APPS.appLoaderState.activeBuiltin == app.id) or (not isBuiltin and STATE.activeAppletId == app.module))
      if UI.drawBtn(vec2(x0 + w - 74, curY + 10), vec2(66, 24), isOpen and "ACTIVE" or "EXEC", isOpen, "small") then
        APPS.openAppPopout(app)
      end
      ENGINE.popFontStyle()
      curY = curY + itemH + 6
    end

    return (curY - y0)
  end,
  helpBanner = function(sx, sy, sw, hInfo, t)
    local h, darkInk, lcdDim = 122, rgbm(0.04, 0.07, 0.02, 1.0), rgbm(0.16, 0.26, 0.08, 0.85)
    ui.drawRectFilled(vec2(sx, sy), vec2(sx + sw, sy + h), t.cardBg, 1)
    ui.drawRect(vec2(sx, sy), vec2(sx + sw, sy + h), t.winBorder, 1, 1.2)
    ui.drawRectFilled(vec2(sx, sy), vec2(sx + sw, sy + 20), t.accent, 0)

    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(sx + 8, sy + 3)); ui.textColored("MoTeC ADL // ADVANCED DASH LOGGER INFO", darkInk)
    local okTag = "SRAM: 0x7FFF [OK]"
    ui.setCursor(vec2(sx + sw - ui.measureText(okTag).x - 8, sy + 3)); ui.textColored(okTag, darkInk)

    -- Right Live 4-Channel LCD Hardware Bus Meter Box
    local mW = 128
    local mx0 = sx + sw - mW - 10
    ui.drawRect(vec2(mx0, sy + 26), vec2(mx0 + mW, sy + h - 8), lcdDim, 0, 1.0)
    local mRows = { { k = "CAN", p = 0.95 }, { k = "LOG", p = 0.82 }, { k = "GPS", p = 0.74 }, { k = "SYS", p = 0.88 } }
    for i, mr in ipairs(mRows) do
      local ry = sy + 32 + (i - 1) * 20
      ui.setCursor(vec2(mx0 + 6, ry)); ui.textColored(mr.k, t.textMuted)
      local bx0, bx1 = mx0 + 36, mx0 + mW - 8
      ui.drawRect(vec2(bx0, ry + 2), vec2(bx1, ry + 11), lcdDim, 0, 1)
      local animP = mr.p * (0.85 + 0.15 * math.sin((STATE.timer or 0) * 2.5 + i))
      ui.drawRectFilled(vec2(bx0 + 1, ry + 3), vec2(bx0 + 1 + math.floor((bx1 - bx0 - 2) * animP), ry + 10), t.accent, 0)
    end

    ui.setCursor(vec2(sx + 10, sy + 28)); ui.textColored("FIRMWARE: v3.42-ADL  •  Powered by [RACE] Engine", t.accent)
    ui.setCursor(vec2(sx + 10, sy + 45)); ui.textColored("ABOUT UNIT: Motorsport data logger for live race engineering.", t.titleText)
    ui.setCursor(vec2(sx + 10, sy + 62)); ui.textColored("CHANNELS: 10-LED shift bar, tire temp, fuel & pedal meters.", t.textPrimary)
    ui.setCursor(vec2(sx + 10, sy + 79)); ui.textColored("PACE DELTA: Live target benchmark & peak speed cells.", t.textPrimary)
    ui.setCursor(vec2(sx + 10, sy + 96)); ui.textColored("MODE: " .. tostring(STATE.mode or "STAGE") .. "  |  TRACK: " .. hInfo.trackName, t.textMuted)
    ENGINE.popFontStyle()
    return h
  end,
  quoteStrip = function(pos, sz, quote, t)
    local x0, y0, w, h = pos.x, pos.y, sz.x, sz.y
    local darkInk = rgbm(0.04, 0.07, 0.02, 1.0)
    ui.drawRectFilled(pos, pos + sz, t.cardBg, 1)
    ui.drawRect(pos, pos + sz, t.winBorder, 1, 1.0)
    ui.drawRectFilled(pos, vec2(x0 + 54, y0 + h), t.accent, 0)
    ENGINE.pushFontStyle("small")
    local ty = y0 + math.max(2, math.floor((h - ui.measureText("Ag").y) * 0.5))
    ui.setCursor(vec2(x0 + 6, ty))
    ui.textColored("PAGER", darkInk)
    local padded = quote .. "     "
    local totalChars = #padded
    local tickIdx = math.floor((STATE.timer or 0) * 5.5) % math.max(1, totalChars)
    local viewStr = string.sub(padded, tickIdx + 1) .. string.sub(padded, 1, tickIdx)
    while #viewStr > 1 and ui.measureText(viewStr .. "_").x > (w - 68) do
      viewStr = string.sub(viewStr, 1, #viewStr - 1)
    end
    local blink = ((math.floor((STATE.timer or 0) * 3) % 2) == 0) and "_" or " "
    ui.setCursor(vec2(x0 + 62, ty))
    ui.textColored(viewStr .. blink, t.accent)
    ENGINE.popFontStyle()
  end
}

-- HKS CAMP (hks) 1998 JDM Composite Video OSD + Live EVC-IV Turbo Boost & Peak-Hold Suite (Pass 2)
THEME_RENDERERS.hks = {
  meta = {
    ver = "v1.98-OSD",
    unitCode = "CAMP-OSD",
    tagline = "Powered by [RACE] Engine",
    desc = "Purple & cyan TV display with analog boost/RPM dial, live pace delta & TV channel menu."
  },
  hoverRate = 20,
  cascadeRate = 5.5,
  dataLink = function(x, y, h, txOn, rxOn, t)
    local hksMag = rgbm(0.92, 0.18, 0.52, 1.0)
    local hksCyn = rgbm(0.16, 0.90, 0.96, 1.0)
    local hksLime = rgbm(0.74, 0.96, 0.20, 1.0)
    local dimCol = rgbm(0.24, 0.14, 0.38, 0.55)
    local maxH = math.max(8, math.min(11, h - 8))
    local baseY = y + math.floor((h + maxH) * 0.5)
    local sweep = math.floor((STATE.timer or 0) * 7.5) % 5
    for b = 1, 4 do
      local bx = x + 3 + (b - 1) * 4
      local bh = math.max(3, math.floor(maxH * (b / 4)))
      local lit = (b <= sweep)
      local litCol = (b == 4) and hksLime or (txOn and hksMag or hksCyn)
      ui.drawRectFilled(vec2(bx, baseY - bh), vec2(bx + 2.5, baseY), lit and litCol or dimCol, 0.5)
    end
    return 22
  end,
  frame = function(pos, sz, t)
    local x0, y0, x1, y1 = pos.x, pos.y, pos.x + sz.x, pos.y + sz.y
    local hksMag, hksCyn, hksLime = rgbm(0.92, 0.18, 0.52, 0.95), rgbm(0.16, 0.90, 0.96, 0.95), rgbm(0.74, 0.96, 0.20, 0.95)
    ui.drawRectFilled(pos, pos + sz, t.winBg, 2)
    ui.drawRect(pos, pos + sz, t.winBorder, 2, 1.3)
    local segW = math.floor((sz.x - 2) / 4)
    local cols = { t.accent, hksMag, hksCyn, hksLime }
    for s = 1, 4 do
      local sx0 = x0 + 1 + (s - 1) * segW
      ui.drawRectFilled(vec2(sx0, y0 + 1), vec2((s == 4) and (x1 - 1) or (sx0 + segW), y0 + 4), cols[s], 0)
    end
    ui.drawLine(vec2(x0 + 3, y1 - 3), vec2(x0 + 15, y1 - 3), hksCyn, 1.6)
    ui.drawLine(vec2(x0 + 3, y1 - 3), vec2(x0 + 3, y1 - 13), hksCyn, 1.6)
    ui.drawLine(vec2(x1 - 3, y1 - 3), vec2(x1 - 15, y1 - 3), hksMag, 1.6)
    ui.drawLine(vec2(x1 - 3, y1 - 3), vec2(x1 - 3, y1 - 13), hksMag, 1.6)
  end,
  header = function(winPos, winSize, hdrH, verEndX, rightLimitX, t)
    local gx = verEndX + 10
    if gx + 88 < rightLimitX then
      local gy = winPos.y + math.floor((hdrH - 8) * 0.5)
      local pulse = 0.45 + 0.55 * math.abs(math.sin((STATE.timer or 0) * 4.5))
      ui.drawCircleFilled(vec2(gx + 4, gy + 4), 3.5, rgbm(0.92, 0.18, 0.52, pulse), 10)
      ui.setCursor(vec2(gx + 13, winPos.y + math.max(7, math.floor((hdrH - ui.measureText("Ag").y) * 0.5))))
      ui.textColored("CAMP OSD", rgbm(0.16, 0.90, 0.96, 1.0))
    end
  end,
    launchBar = function(barPos, barSize, smallLineH, t)
    local x0, y0, x1, y1 = barPos.x, barPos.y, barPos.x + barSize.x, barPos.y + barSize.y
    local textY = y0 + math.max(2, math.floor((barSize.y - smallLineH) * 0.5))
    local hksMag, hksCyn, hksLime = rgbm(0.92, 0.18, 0.52, 1.0), rgbm(0.16, 0.90, 0.96, 1.0), rgbm(0.74, 0.96, 0.20, 1.0)
    local cC = STATE.getCar()
    local boost = (cC and cC.turboBoost) or 0

    local lb = STATE.getLaunchBarState()
    ui.drawRectFilled(barPos, barPos + barSize, t.cardBg, 2)
    ENGINE.pushFontStyle("small")
    if lb.isAlert then
      ui.drawRectFilled(barPos, barPos + barSize, t.desyncBg, 2)
      ui.setCursor(vec2(x0 + 10, textY))
      ui.textColored(lb.text, rgbm(1, 0.95, 0.95, 1))
    elseif lb.isArmed then
      ui.drawRectFilled(barPos, barPos + barSize, lb.confirmed and t.armedBg or t.syncingBg, 2)
      ui.setCursor(vec2(x0 + 10, textY))
      ui.textColored(lb.confirmed and "F-CON LAUNCH: ARMED - GO!" or "F-CON LINK // SYNCING...", rgbm(0.95, 1, 0.96, 1))
    elseif lb.isArming then
      ui.drawRectFilled(barPos, vec2(x0 + barSize.x * lb.progress, y1), t.syncingBg, 2)
      ui.setCursor(vec2(x0 + 10, textY))
      ui.textColored(string.format("EVC LAUNCH HOLD... %d%%", math.floor(lb.progress * 100)), rgbm(1, 0.96, 0.88, 1))
    elseif telRec.active then
      ui.setCursor(vec2(x0 + 10, textY))
      ui.textColored(string.format("EVC BOOST: %.2f bar  |  TPS: %d%%", boost, math.floor(((cC and cC.gas) or 0) * 100)), hksLime)
    else
      ui.setCursor(vec2(x0 + 10, textY))
      ui.textColored(lb.text, lb.isReady and hksLime or hksCyn)
    end
    ENGINE.popFontStyle()

    ui.drawRectFilled(vec2(x0, y0), vec2(x0 + 3, y1), hksMag, 0)
    local linkPad = NET.isDataLinkActive() and 24 or 0
    local bPct = math.max(0, math.min(1, (boost > 0.01) and (boost / 2.2) or ((cC and cC.gas) or 0)))
    local latG = (cC and cC.acceleration) and math.min(1, math.abs(cC.acceleration.x or 0) / 1.8) or 0
    local bx0 = x1 - 76 - linkPad
    ui.drawRectFilled(vec2(bx0, y0 + 5), vec2(bx0 + 34, y1 - 5), t.btnBg, 1)
    ui.drawRectFilled(vec2(bx0, y0 + 5), vec2(bx0 + math.floor(34 * bPct), y1 - 5), hksCyn, 1)
    ui.drawRectFilled(vec2(bx0 + 38, y0 + 5), vec2(bx0 + 72, y1 - 5), t.btnBg, 1)
    ui.drawRectFilled(vec2(bx0 + 38, y0 + 5), vec2(bx0 + 38 + math.floor(34 * latG), y1 - 5), hksLime, 1)
  end,
    timerStrip = function(stPos, contentW, tSizeMode, t)
    local liveMs = telRec.active and (telRec.runElapsed * 1000) or STATE.lastRunTimeMs
    local stateLbl = telRec.active and "REC" or (telRec.finishedRun and "FIN" or "OSD")
    local hksMag, hksCyn, hksLime = rgbm(0.92, 0.18, 0.52, 1.0), rgbm(0.16, 0.90, 0.96, 1.0), rgbm(0.74, 0.96, 0.20, 1.0)
    local stateCol = telRec.active and hksLime or (telRec.finishedRun and hksMag or hksCyn)
    local timeStr = STATE.formatLiveTimer(liveMs)

    local timerRole = (tSizeMode == "large") and "huge" or ((tSizeMode == "medium") and "title" or "small")
    ENGINE.pushFontStyle(timerRole)
    local timerM = ui.measureText(timeStr)
    ENGINE.popFontStyle()
    ENGINE.pushFontStyle("small")
    local smallH = ui.measureText("Ag").y
    local badgeW = ui.measureText("[" .. stateLbl .. "]").x
    ENGINE.popFontStyle()

    local strat = STATE.resolveSplitStrategy()
    local _, _, botH = STATE.getSplitGridLayout(strat.count, math.max(24, math.ceil(smallH * 2) + 6))
    local topH = math.max(math.ceil(timerM.y) + 8, math.ceil(smallH) + 8)
    local stripH = topH + ((botH > 0) and (botH + 8) or 4)
    local x0, y0 = stPos.x, stPos.y

    ui.drawRectFilled(stPos, stPos + vec2(contentW, stripH), t.cardBg, 2)
    ui.drawRect(stPos, stPos + vec2(contentW, stripH), t.winBorder, 2, 1.0)

    -- Left Circular Analog Boost/RPM OSD Pod (auto-scaled to stripH)
    local podW = math.max(76, stripH + 14)
    local podR = math.floor((stripH - 12) * 0.5)
    local podC = vec2(x0 + math.floor(podW * 0.5), y0 + math.floor(stripH * 0.5))
    local cC = STATE.getCar()
    local boost = (cC and cC.turboBoost) or 0
    local rpm = (cC and cC.rpm) or 0
    local lim = (cC and cC.rpmLimiter and cC.rpmLimiter > 0) and cC.rpmLimiter or 8000
    local dialFrac = math.max(0, math.min(1, (boost > 0.05) and (boost / 2.2) or (rpm / lim)))
    local a0, aSpan = math.rad(135), math.rad(270)
    for tk = 0, 10 do
      local frac = tk / 10
      local ang = a0 + aSpan * frac
      local p1 = podC + vec2(math.cos(ang) * (podR - 5), math.sin(ang) * (podR - 5))
      local p2 = podC + vec2(math.cos(ang) * podR, math.sin(ang) * podR)
      ui.drawLine(p1, p2, (frac <= dialFrac) and ((tk >= 8) and hksMag or hksCyn) or t.btnBorder, 1.8)
    end
    local nAng = a0 + aSpan * dialFrac
    ui.drawLine(podC, podC + vec2(math.cos(nAng) * (podR - 6), math.sin(nAng) * (podR - 6)), hksMag, 2.0)
    local podTxt = (boost > 0.05) and string.format("%.2fb", boost) or string.format("%d", math.floor((cC and cC.speedKmh or 0) + 0.5))
    ui.pushFont(ui.Font.Small)
    ui.setCursor(vec2(podC.x - math.floor(ui.measureText(podTxt).x * 0.5), podC.y + 2))
    ui.textColored(podTxt, hksLime)
    ui.popFont()

    local mLbl = ENGINE.getModeLabels()
    local rx0 = x0 + podW + 4
    local rW = contentW - podW - 10
    local hksTimerTxt = (tSizeMode == "small") and (mLbl.timerTitle .. " // " .. timeStr) or timeStr
    ui.setCursor(vec2(rx0, y0 + 3))
    ENGINE.pushFontStyle(timerRole)
    local hksTimerW = ui.measureText(hksTimerTxt).x
    ui.textColored(hksTimerTxt, stateCol)
    ENGINE.popFontStyle()
    local hksMidY = y0 + 4 + math.max(0, math.floor((timerM.y - smallH) * 0.5))
    local penW = telRec.drawLiveCutPenalty(rx0 + 6 + hksTimerW, hksMidY, rx0 + rW - badgeW - 6)

    local pace = STATE.computeLivePaceDelta()
    ENGINE.pushFontStyle("small")
    local paceTxt = pace.hasLiveDelta and string.format("%+.2fs (%s)", pace.deltaSec, pace.refTag)
      or ((pace.targetMs > 0) and string.format("%s %s", pace.refTag, STATE.formatLiveTimer(pace.targetMs)) or pace.refTag)
    local paceCol = pace.hasLiveDelta and (pace.isAhead and hksLime or hksMag) or ((pace.targetMs > 0) and hksCyn or t.textMuted)
    local paceX = rx0 + 8 + hksTimerW + penW
    if paceX + ui.measureText(paceTxt).x + 6 < rx0 + rW - badgeW then
      ui.setCursor(vec2(paceX, hksMidY))
      ui.textColored(paceTxt, paceCol)
    end

    ui.setCursor(vec2(rx0 + rW - badgeW, hksMidY))
    ui.textColored("[" .. stateLbl .. "]", stateCol)

    UI.drawSectorGridCells(rx0, y0 + topH + 2, rW, botH, smallH, t, {
      prefix = "S", showBorder = false, lblHitCol = hksCyn, lblIdleCol = hksCyn, fastTx = hksLime, slowTx = hksMag
    })
    ENGINE.popFontStyle()
    return stripH
  end,
  telCard = function(pX, y, cW, h, title, lX, t)
    local hksMag, hksCyn = rgbm(0.92, 0.18, 0.52, 1.0), rgbm(0.16, 0.90, 0.96, 1.0)
    ui.drawRectFilled(vec2(pX, y), vec2(pX + cW, y + h), t.cardBg, 2)
    local w3 = math.floor(cW / 3)
    ui.drawRectFilled(vec2(pX, y), vec2(pX + w3, y + 2.5), t.accent, 0)
    ui.drawRectFilled(vec2(pX + w3, y), vec2(pX + w3 * 2, y + 2.5), hksMag, 0)
    ui.drawRectFilled(vec2(pX + w3 * 2, y), vec2(pX + cW, y + 2.5), hksCyn, 0)
    ui.setCursor(vec2(lX, y + 4))
    ENGINE.pushFontStyle("small")
    ui.textColored(title, hksCyn)
    ENGINE.popFontStyle()
  end,
  socialBg = function(pos, sz, t)
    local hksMag, hksCyn = rgbm(0.92, 0.18, 0.52, 0.45), rgbm(0.16, 0.90, 0.96, 0.45)
    ui.drawLine(vec2(pos.x + 2, pos.y + 2), vec2(pos.x + 18, pos.y + 2), hksCyn, 1.5)
    ui.drawLine(vec2(pos.x + 2, pos.y + 2), vec2(pos.x + 2, pos.y + 18), hksCyn, 1.5)
    ui.drawLine(vec2(pos.x + sz.x - 18, pos.y + sz.y - 4), vec2(pos.x + sz.x - 2, pos.y + sz.y - 4), hksMag, 1.5)
    ui.drawLine(vec2(pos.x + sz.x - 2, pos.y + sz.y - 18), vec2(pos.x + sz.x - 2, pos.y + sz.y - 4), hksMag, 1.5)
  end,
  optionsBounds = function(wPos, wSz, vTop, vBot, vH, t)
    local x0, y0, w = wPos.x + 12, vTop + 2, wSz.x - 24
    local hksMag, hksCyn, hksLime = rgbm(0.92, 0.18, 0.52, 1.0), rgbm(0.16, 0.90, 0.96, 1.0), rgbm(0.74, 0.96, 0.20, 1.0)
    -- Bottom-Docked NTSC Video OSD Strip (controls sit full-width above!)
    local stripH = 26
    local sy = y0 + vH - stripH - 4
    ui.drawRectFilled(vec2(x0, sy), vec2(x0 + w, sy + stripH), t.cardBg, 2)
    ui.drawRect(vec2(x0, sy), vec2(x0 + w, sy + stripH), t.winBorder, 2, 1.0)
    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(x0 + 8, sy + 6)); ui.textColored("CAMP OSD // Powered by [RACE] Engine", hksCyn)
    ui.setCursor(vec2(x0 + w - 165, sy + 6)); ui.textColored("F-CON V PRO  |  EVC-IV", hksLime)
    ENGINE.popFontStyle()
    return { x = x0, y = y0, w = w }
  end,
  optionsCard = function(cx, cy, cw, ch, t)
    local hksMag, hksCyn = rgbm(0.92, 0.18, 0.52, 1.0), rgbm(0.16, 0.90, 0.96, 1.0)
    ui.drawRectFilled(vec2(cx, cy), vec2(cx + cw, cy + ch), t.cardBg, 2)
    local w3 = math.floor(cw / 3)
    ui.drawRectFilled(vec2(cx, cy), vec2(cx + w3, cy + 2.5), t.accent, 0)
    ui.drawRectFilled(vec2(cx + w3, cy), vec2(cx + w3 * 2, cy + 2.5), hksMag, 0)
    ui.drawRectFilled(vec2(cx + w3 * 2, cy), vec2(cx + cw, cy + 2.5), hksCyn, 0)
  end,
  menuPage = function(pos, sz, sections, onSelect, t)
    local x0, y0, w, h = pos.x, pos.y, sz.x, sz.y
    local hksMag, hksCyn, hksLime = rgbm(0.92, 0.18, 0.52, 1.0), rgbm(0.16, 0.90, 0.96, 1.0), rgbm(0.74, 0.96, 0.20, 1.0)
    local pulse = 0.45 + 0.55 * math.abs(math.sin((STATE.timer or 0) * 4.5))

    -- Left Analog Boost/Speed OSD Pod + Right 3x2 TV Channel Matrix
    local podW = math.floor(w * 0.28)
    local podH = h - 32
    ui.drawRectFilled(vec2(x0, y0 + 2), vec2(x0 + podW, y0 + 2 + podH), t.cardBg, 2)
    ui.drawRect(vec2(x0, y0 + 2), vec2(x0 + podW, y0 + 2 + podH), t.winBorder, 2, 1.0)
    ui.drawCircleFilled(vec2(x0 + 12, y0 + 14), 3.5, rgbm(0.92, 0.18, 0.52, pulse), 10)
    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(x0 + 20, y0 + 8)); ui.textColored("NTSC OSD", hksCyn)
    local podC = vec2(x0 + math.floor(podW * 0.5), y0 + math.floor(podH * 0.56))
    local podR = math.min(math.floor(podW * 0.36), math.floor(podH * 0.30))
    local sweep = 0.45 + 0.35 * math.sin((STATE.timer or 0) * 1.8)
    for tk = 0, 10 do
      local ang = math.rad(135) + math.rad(270) * (tk / 10)
      ui.drawLine(podC + vec2(math.cos(ang) * (podR - 5), math.sin(ang) * (podR - 5)), podC + vec2(math.cos(ang) * podR, math.sin(ang) * podR), ((tk / 10) <= sweep) and ((tk >= 8) and hksMag or hksCyn) or t.btnBorder, 1.8)
    end
    local nAng = math.rad(135) + math.rad(270) * sweep
    ui.drawLine(podC, podC + vec2(math.cos(nAng) * (podR - 6), math.sin(nAng) * (podR - 6)), hksMag, 2.0)
    local mBadge = ENGINE.getModeLabels().modeBadge
    ui.setCursor(vec2(podC.x - math.floor(ui.measureText(mBadge).x * 0.5), podC.y + 4))
    ui.textColored(mBadge, hksLime)
    ENGINE.popFontStyle()

    -- Right 3-Row x 2-Column Channel Grid
    local gx0 = x0 + podW + 6
    local gw = w - podW - 6
    local colW = math.floor((gw - 6) / 2)
    local rowH = math.max(36, math.floor((podH - 12) / 3))
    for idx, sec in ipairs(sections) do
      local cx = gx0 + ((idx - 1) % 2) * (colW + 6)
      local cy = y0 + 2 + math.floor((idx - 1) / 2) * (rowH + 6)
      local hov = UI.isHovered(cx, cy, colW, rowH)
      ui.drawRectFilled(vec2(cx, cy), vec2(cx + colW, cy + rowH), hov and t.btnHover or t.cardBg, 2)
      ui.drawRect(vec2(cx, cy), vec2(cx + colW, cy + rowH), hov and hksMag or t.btnBorder, 2, hov and 1.3 or 0.9)
      ui.drawRectFilled(vec2(cx, cy), vec2(cx + 3, cy + rowH), (hov or sec.primary) and hksMag or hksCyn, 0)
      ENGINE.pushFontStyle("small")
      ui.setCursor(vec2(cx + 8, cy + 5)); ui.textColored("CH-0" .. idx, hksCyn)
      ui.setCursor(vec2(cx + 8, cy + 20)); ui.textColored(sec.title, hov and hksLime or t.titleText)
      ENGINE.popFontStyle()
      if hov and ui.mouseClicked(ui.MouseButton.Left) then onSelect(sec.target) end
    end

    local bY = y0 + h - 24
    local qW = math.floor((w - 12) / 3)
    if UI.drawBtn(vec2(x0, bY), vec2(qW, 22), "Reset to Pits", false, "small") then
      pcall(function() if ac.tryToTeleportToPits then ac.tryToTeleportToPits() end end)
      UI.navigateToPage("hud")
    end
    if UI.drawBtn(vec2(x0 + qW + 6, bY), vec2(qW, 22), "Open Mobile", false, "small") then
      if ac.broadcastSharedEvent then ac.broadcastSharedEvent("race.mobile.toggle", {}) end
    end
    if UI.drawBtn(vec2(x0 + (qW + 6) * 2, bY), vec2(w - (qW + 6) * 2, 22), "Hide HUD (Alt+L)", false, "small") then
      STATE.hudVisible = false
    end
  end,
  appLoaderPage = function(pos, sz, registry, t)
    local x0, y0, w, h = pos.x, pos.y, sz.x, sz.y
    local hksMag, hksCyn, hksLime = rgbm(0.92, 0.18, 0.52, 1.0), rgbm(0.16, 0.90, 0.96, 1.0), rgbm(0.74, 0.96, 0.20, 1.0)
    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(x0 + 4, y0 + 4))
    ui.textColored("HKS CAMP // AUXILIARY VIDEO INPUTS (AV-1..AV-5)", hksCyn)
    ENGINE.popFontStyle()

    local curY = y0 + 22
    for idx, app in ipairs(registry) do
      local itemH = 44
      local hov = UI.isHovered(x0, curY, w, itemH)
      ui.drawRectFilled(vec2(x0, curY), vec2(x0 + w, curY + itemH), hov and t.btnHover or t.cardBg, 2)
      ui.drawRect(vec2(x0, curY), vec2(x0 + w, curY + itemH), hov and hksMag or t.btnBorder, 2, 1.0)
      ui.drawRectFilled(vec2(x0, curY), vec2(x0 + 4, curY + itemH), (app.kind == "builtin") and hksLime or hksCyn, 0)

      ENGINE.pushFontStyle("small")
      ui.setCursor(vec2(x0 + 12, curY + 5))
      ui.textColored("AV-" .. idx .. "  //  " .. app.title, t.titleText)
      ui.setCursor(vec2(x0 + 12, curY + 23))
      ui.textColored(app.desc, hksCyn)
      local isBuiltin = (app.kind == "builtin")
      local isOpen = APPS.appLoaderState.winOpen and ((isBuiltin and APPS.appLoaderState.activeBuiltin == app.id) or (not isBuiltin and STATE.activeAppletId == app.module))
      if UI.drawBtn(vec2(x0 + w - 74, curY + 10), vec2(66, 24), isOpen and "ON AIR" or "SELECT", isOpen, "small") then
        APPS.openAppPopout(app)
      end
      ENGINE.popFontStyle()
      curY = curY + itemH + 6
    end

    return (curY - y0)
  end,
  helpBanner = function(sx, sy, sw, hInfo, t)
    local h, hksMag, hksCyn, hksLime = 122, rgbm(0.92, 0.18, 0.52, 1.0), rgbm(0.16, 0.90, 0.96, 1.0), rgbm(0.74, 0.96, 0.20, 1.0)
    ui.drawRectFilled(vec2(sx, sy), vec2(sx + sw, sy + h), t.cardBg, 2)
    ui.drawRect(vec2(sx, sy), vec2(sx + sw, sy + h), t.winBorder, 2, 1.2)
    local w3 = math.floor(sw / 3)
    ui.drawRectFilled(vec2(sx, sy), vec2(sx + w3, sy + 3.5), t.accent, 0)
    ui.drawRectFilled(vec2(sx + w3, sy), vec2(sx + w3 * 2, sy + 3.5), hksMag, 0)
    ui.drawRectFilled(vec2(sx + w3 * 2, sy), vec2(sx + sw, sy + 3.5), hksCyn, 0)

    local pulse = 0.45 + 0.55 * math.abs(math.sin((STATE.timer or 0) * 4.5))
    ui.drawCircleFilled(vec2(sx + 14, sy + 17), 4.0, rgbm(0.92, 0.18, 0.52, pulse), 10)
    ENGINE.pushFontStyle("title")
    ui.setCursor(vec2(sx + 24, sy + 8)); ui.textColored("HKS CAMP // COMPUTERIZED AUTOMOBILE MULTI-PLAYER", hksCyn)
    ENGINE.popFontStyle()

    -- Right Analog Boost/Telemetry Dial Gauge
    local podC = vec2(sx + sw - 54, sy + 68)
    local podR = 36
    local sweep = 0.52 + 0.28 * math.sin((STATE.timer or 0) * 1.9)
    for tk = 0, 10 do
      local ang = math.rad(135) + math.rad(270) * (tk / 10)
      ui.drawLine(podC + vec2(math.cos(ang) * (podR - 5), math.sin(ang) * (podR - 5)), podC + vec2(math.cos(ang) * podR, math.sin(ang) * podR), ((tk / 10) <= sweep) and ((tk >= 8) and hksMag or hksCyn) or t.btnBorder, 1.8)
    end
    local nAng = math.rad(135) + math.rad(270) * sweep
    ui.drawLine(podC, podC + vec2(math.cos(nAng) * (podR - 7), math.sin(nAng) * (podR - 7)), hksMag, 2.0)

    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(podC.x - math.floor(ui.measureText("OSD").x * 0.5), podC.y + 6)); ui.textColored("OSD", hksLime)
    ui.setCursor(vec2(sx + 12, sy + 32)); ui.textColored("UNIT ROM:   v1.98-OSD  •  Powered by [RACE] Engine", hksLime)
    ui.setCursor(vec2(sx + 12, sy + 49)); ui.textColored("ABOUT UNIT: 1998 in-dash TV tuner & F-CON engine video overlay.", t.textPrimary)
    ui.setCursor(vec2(sx + 12, sy + 66)); ui.textColored("OSD GAUGES: Analog boost/RPM dial, live pace delta & lateral-G.", hksCyn)
    ui.setCursor(vec2(sx + 12, sy + 83)); ui.textColored("AV INPUTS:  Switch between modules via CH-01..CH-06 rack.", t.textPrimary)
    ui.setCursor(vec2(sx + 12, sy + 100)); ui.textColored("MODE: " .. tostring(STATE.mode or "STAGE") .. "  |  TRACK: " .. hInfo.trackName, hksMag)
    ENGINE.popFontStyle()
    return h
  end,
  quoteStrip = function(pos, sz, quote, t)
    local x0, y0, w, h = pos.x, pos.y, sz.x, sz.y
    local hksMag, hksCyn, hksLime = rgbm(0.92, 0.18, 0.52, 1.0), rgbm(0.16, 0.90, 0.96, 1.0), rgbm(0.74, 0.96, 0.20, 1.0)
    ui.drawRectFilled(pos, pos + sz, t.cardBg, 2)
    ui.drawRect(pos, pos + sz, t.btnBorder, 2, 1.0)
    local w3 = math.floor(w / 3)
    ui.drawRectFilled(vec2(x0, y0), vec2(x0 + w3, y0 + 2), t.accent, 0)
    ui.drawRectFilled(vec2(x0 + w3, y0), vec2(x0 + w3 * 2, y0 + 2), hksMag, 0)
    ui.drawRectFilled(vec2(x0 + w3 * 2, y0), vec2(x0 + w, y0 + 2), hksCyn, 0)
    local pulse = 0.45 + 0.55 * math.abs(math.sin((STATE.timer or 0) * 4.5))
    ui.drawCircleFilled(vec2(x0 + 10, y0 + math.floor(h * 0.5)), 3.0, rgbm(0.92, 0.18, 0.52, pulse), 10)
    ENGINE.pushFontStyle("small")
    local rawQ = quote
    local disp = "OSD // \"" .. rawQ .. "\""
    while #rawQ > 1 and ui.measureText(disp).x > (w - 26) do
      rawQ = string.sub(rawQ, 1, #rawQ - 1)
      disp = "OSD // \"" .. rawQ .. "...\""
    end
    ui.setCursor(vec2(x0 + 18, y0 + math.max(2, math.floor((h - ui.measureText("Ag").y) * 0.5))))
    ui.textColored(disp, hksLime)
    ENGINE.popFontStyle()
  end
}


-- Defi-Link (defi) 90s Stealth Obsidian Dot-Matrix Instrument Display Suite (Pass 3)
THEME_RENDERERS.defi = {
  meta = {
    ver = "v2.10-BUS",
    unitCode = "DEFI-II",
    tagline = "Powered by [RACE] Engine",
    desc = "Black & orange gauge unit with RPM warning light, live pace delta & daisy-chain node menu."
  },
  hoverRate = 26,
  cascadeRate = 7.0,
  frame = function(pos, sz, t)
    local x0, y0, x1, y1 = pos.x, pos.y, pos.x + sz.x, pos.y + sz.y
    ui.drawRectFilled(pos, pos + sz, t.winBg, 1)
    ui.drawRect(pos, pos + sz, t.winBorder, 1, 1.3)
    ui.drawRectFilled(vec2(x0 + 1, y0 + 1), vec2(x1 - 1, y0 + 3), t.accent, 0)
    ui.drawRectFilled(vec2(x0 + 3, y1 - 6), vec2(x0 + 7, y1 - 3), t.accent, 0)
    ui.drawRectFilled(vec2(x1 - 7, y1 - 6), vec2(x1 - 3, y1 - 3), t.accent, 0)
  end,
  header = function(winPos, winSize, hdrH, verEndX, rightLimitX, t)
    local gx = verEndX + 10
    if gx + 88 < rightLimitX then
      local gy = winPos.y + math.floor((hdrH - 8) * 0.5)
      local cC = STATE.getCar()
      local rpm = (cC and cC.rpm) or 0
      local lim = (cC and cC.rpmLimiter and cC.rpmLimiter > 0) and cC.rpmLimiter or 8000
      local warnOn = (rpm / lim) >= 0.94 or STATE.armDesynced
      local ledCol = warnOn and rgbm(1.0, 0.22, 0.14, 1.0) or rgbm(0.28, 0.10, 0.08, 0.85)
      ui.drawCircleFilled(vec2(gx + 4, gy + 4), 3.5, ledCol, 10)
      ui.setCursor(vec2(gx + 12, winPos.y + math.max(7, math.floor((hdrH - ui.measureText("Ag").y) * 0.5))))
      ui.textColored(warnOn and "WARN PEAK" or "DEFI-LINK", warnOn and t.accent or t.textMuted)
    end
  end,
  launchBar = function(barPos, barSize, smallLineH, t)
    local x0, y0, x1, y1 = barPos.x, barPos.y, barPos.x + barSize.x, barPos.y + barSize.y
    local textY = y0 + math.max(2, math.floor((barSize.y - smallLineH) * 0.5))
    local cC = STATE.getCar()

    local lb = STATE.getLaunchBarState()
    ui.drawRectFilled(barPos, barPos + barSize, t.cardBg, 1)
    ENGINE.pushFontStyle("small")
    local leftTxt, leftCol = lb.text, lb.isReady and t.accent or t.textMuted
    if lb.isAlert then
      ui.drawRectFilled(barPos, barPos + barSize, t.desyncBg, 1)
      leftCol = rgbm(1, 0.95, 0.95, 1)
    elseif lb.isArmed then
      ui.drawRectFilled(barPos, barPos + barSize, lb.confirmed and t.armedBg or t.syncingBg, 1)
      leftTxt = lb.confirmed and "DEFI-BUS: LAUNCH ARMED [OK]" or "DEFI-BUS: SYNCING NODE..."
      leftCol = rgbm(0.95, 1, 0.96, 1)
    elseif lb.isArming then
      ui.drawRectFilled(barPos, vec2(x0 + barSize.x * lb.progress, y1), t.syncingBg, 1)
      leftTxt = string.format("LOCKING NODE 01... %d%%", math.floor(lb.progress * 100))
      leftCol = rgbm(1, 0.96, 0.88, 1)
    end
    ui.setCursor(vec2(x0 + 9, textY))
    ui.textColored(leftTxt, leftCol)

    ui.drawRect(barPos, barPos + barSize, t.btnBorder, 1, 1.0)
    ui.drawRectFilled(vec2(x0, y0), vec2(x0 + 3, y1), t.accent, 0)
    local linkPad = NET.isDataLinkActive() and 24 or 0
    local g = (cC and cC.gear) or 1
    local gStr = (g == 0) and "R" or ((g == 1) and "N" or tostring(g - 1))
    local spd = math.floor((cC and cC.speedKmh or 0) + 0.5)
    local rpm = math.floor((cC and cC.rpm or 0) + 0.5)
    local rTxt = string.format("G:%s | %03d km/h | %d rpm", gStr, spd, rpm)
    local rW = ui.measureText(rTxt).x
    if (x0 + 18 + ui.measureText(leftTxt).x + rW + linkPad) < x1 then
      ui.setCursor(vec2(x1 - rW - 8 - linkPad, textY))
      ui.textColored(rTxt, t.titleText)
    end
    ENGINE.popFontStyle()
  end,
  timerStrip = function(stPos, contentW, tSizeMode, t)
    local mLbl = ENGINE.getModeLabels()
    local liveMs = telRec.active and (telRec.runElapsed * 1000) or STATE.lastRunTimeMs
    local stateLbl = telRec.active and "RUN" or (telRec.finishedRun and "END" or "STBY")
    local stateCol = telRec.active and t.titleText or (telRec.finishedRun and t.accent or t.textMuted)
    local timeStr = STATE.formatLiveTimer(liveMs)

    local timerRole = (tSizeMode == "large") and "huge" or ((tSizeMode == "medium") and "title" or "small")
    local dispTimer = (tSizeMode == "small") and (mLbl.timerTitle .. " // " .. timeStr) or timeStr
    ENGINE.pushFontStyle(timerRole)
    local timerM = ui.measureText(dispTimer)
    ENGINE.popFontStyle()
    ENGINE.pushFontStyle("small")
    local smallH = ui.measureText("Ag").y
    local bW = ui.measureText("[" .. stateLbl .. "]").x
    ENGINE.popFontStyle()

    local strat = STATE.resolveSplitStrategy()
    local _, _, botH = STATE.getSplitGridLayout(strat.count, math.max(24, math.ceil(smallH * 2) + 6))
    local topH = math.max(math.ceil(timerM.y) + 10, math.ceil(smallH) + 10)
    local stripH = topH + ((botH > 0) and (botH + 8) or 4)
    local x0, y0 = stPos.x, stPos.y

    ui.drawRectFilled(stPos, stPos + vec2(contentW, stripH), t.cardBg, 1)
    ui.drawRect(stPos, stPos + vec2(contentW, stripH), t.winBorder, 1, 1.0)

    ui.setCursor(vec2(x0 + 8, y0 + 3))
    ENGINE.pushFontStyle(timerRole)
    local defiTimerW = ui.measureText(dispTimer).x
    ui.textColored(dispTimer, stateCol)
    ENGINE.popFontStyle()

    local defiMidY = y0 + 4 + math.max(0, math.floor((timerM.y - smallH) * 0.5))
    local penW = telRec.drawLiveCutPenalty(x0 + 14 + defiTimerW, defiMidY, x0 + contentW - bW - 12)

    local pace = STATE.computeLivePaceDelta()
    ENGINE.pushFontStyle("small")
    local paceTxt = pace.hasLiveDelta and string.format("%+.2fs (%s)", pace.deltaSec, pace.refTag)
      or ((pace.targetMs > 0) and string.format("%s %s", pace.refTag, STATE.formatLiveTimer(pace.targetMs)) or pace.refTag)
    local paceCol = pace.hasLiveDelta and (pace.isAhead and t.gainText or t.gapText) or ((pace.targetMs > 0) and t.accent or t.textMuted)
    local paceX = x0 + 14 + defiTimerW + penW
    if paceX + ui.measureText(paceTxt).x + 8 < x0 + contentW - bW - 8 then
      ui.setCursor(vec2(paceX, defiMidY))
      ui.textColored(paceTxt, paceCol)
    end

    ui.setCursor(vec2(x0 + contentW - bW - 8, defiMidY))
    ui.textColored("[" .. stateLbl .. "]", telRec.active and t.accent or stateCol)

    local cC = STATE.getCar()
    local rpm = (cC and cC.rpm) or 0
    local lim = (cC and cC.rpmLimiter and cC.rpmLimiter > 0) and cC.rpmLimiter or 8000
    local rpmFrac = math.max(0, math.min(1, rpm / lim))
    local lineY = y0 + topH - 2
    local lineW = contentW - 12
    ui.drawRectFilled(vec2(x0 + 6, lineY), vec2(x0 + 6 + lineW, lineY + 2), t.btnBg, 0)
    ui.drawRectFilled(vec2(x0 + 6, lineY), vec2(x0 + 6 + math.floor(lineW * rpmFrac), lineY + 2), (rpmFrac > 0.90) and t.accent or t.titleText, 0)

    UI.drawSectorGridCells(x0 + 6, y0 + topH + 3, contentW - 12, botH, smallH, t)
    ENGINE.popFontStyle()
    return stripH
  end,
  telCard = function(pX, y, cW, h, title, lX, t)
    ui.drawRectFilled(vec2(pX, y), vec2(pX + cW, y + h), t.cardBg, 1)
    ui.drawRect(vec2(pX, y), vec2(pX + cW, y + h), t.btnBorder, 1, 1.0)
    ui.drawRectFilled(vec2(pX + 3, y + 4), vec2(pX + 7, y + 13), t.accent, 0)
    ui.setCursor(vec2(lX + 4, y + 3))
    ENGINE.pushFontStyle("small")
    ui.textColored(title, t.titleText)
    ENGINE.popFontStyle()
  end,
  socialBg = function(pos, sz, t)
    ui.drawCircleFilled(vec2(pos.x + 8, pos.y + 8), 3.0, t.accent, 10)
    ui.drawCircleFilled(vec2(pos.x + sz.x - 8, pos.y + sz.y - 8), 3.0, t.accent, 10)
  end,
  optionsBounds = function(wPos, wSz, vTop, vBot, vH, t)
    local x0, y0, w = wPos.x + 12, vTop + 2, wSz.x - 24
    local sideW = math.floor(w * 0.27)
    ui.drawRectFilled(vec2(x0, y0), vec2(x0 + sideW, y0 + vH - 4), t.cardBg, 1)
    ui.drawRect(vec2(x0, y0), vec2(x0 + sideW, y0 + vH - 4), t.btnBorder, 1, 1.0)
    ui.drawRectFilled(vec2(x0, y0), vec2(x0 + sideW, y0 + 2.5), t.accent, 0)

    ui.drawCircleFilled(vec2(x0 + 12, y0 + 14), 3.5, t.accent, 10)
    ENGINE.pushFontStyle("title")
    ui.setCursor(vec2(x0 + 10, y0 + 24)); ui.textColored("DEFI", t.titleText)
    ui.setCursor(vec2(x0 + 10, y0 + 44)); ui.textColored("LINK", t.accent)
    ENGINE.popFontStyle()
    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(x0 + 10, y0 + 70)); ui.textColored("UNIT II BUS", t.textMuted)

    local nTop = y0 + vH - 96
    for n = 1, 6 do
      local ry = nTop + (n - 1) * 12
      ui.drawCircleFilled(vec2(x0 + 12, ry + 5), 2.5, (n <= 4) and t.accent or t.titleText, 8)
      ui.setCursor(vec2(x0 + 20, ry - 1))
      ui.textColored("0" .. n .. ":LINK", t.textMuted)
    end
    ui.setCursor(vec2(x0 + 8, y0 + vH - 22))
    ui.textColored("Powered by [RACE] Engine", t.accent)
    ENGINE.popFontStyle()
    return { x = x0 + sideW + 6, y = y0, w = w - sideW - 6 }
  end,
  optionsCard = function(cx, cy, cw, ch, t)
    ui.drawRectFilled(vec2(cx, cy), vec2(cx + cw, cy + ch), t.cardBg, 1)
    ui.drawRect(vec2(cx, cy), vec2(cx + cw, cy + ch), t.btnBorder, 1, 1.0)
    ui.drawRectFilled(vec2(cx + 3, cy + 4), vec2(cx + 7, cy + 12), t.accent, 0)
  end,
  menuPage = function(pos, sz, sections, onSelect, t)
    local x0, y0, w, h = pos.x, pos.y, sz.x, sz.y
    -- Single-Column Stacked Daisy-Chain Control Unit Rack (connected by vertical orange bus line)
    local busX = x0 + 14
    local topY = y0 + 4
    local listH = h - 32
    local rowStep = math.max(24, math.floor(listH / #sections))
    ui.drawLine(vec2(busX, topY + 10), vec2(busX, topY + (#sections - 1) * rowStep + 10), t.accent, 1.5)

    for idx, sec in ipairs(sections) do
      local ry = topY + (idx - 1) * rowStep
      local rH = rowStep - 4
      local rx = x0 + 28
      local rw = w - 28
      local hov = UI.isHovered(rx, ry, rw, rH)
      ui.drawCircleFilled(vec2(busX, ry + math.floor(rH * 0.5)), 4.0, (hov or sec.primary) and t.accent or t.btnBorder, 10)
      ui.drawLine(vec2(busX + 4, ry + math.floor(rH * 0.5)), vec2(rx, ry + math.floor(rH * 0.5)), t.accent, 1.2)

      ui.drawRectFilled(vec2(rx, ry), vec2(rx + rw, ry + rH), hov and t.btnHover or t.cardBg, 1)
      ui.drawRect(vec2(rx, ry), vec2(rx + rw, ry + rH), hov and t.accent or t.btnBorder, 1, 1.0)
      ENGINE.pushFontStyle("small")
      ui.setCursor(vec2(rx + 8, ry + math.max(2, math.floor((rH - 12) * 0.5))))
      ui.textColored("NODE 0" .. idx .. "  |  " .. sec.title, hov and t.accent or t.titleText)
      local dTxt = sec.desc
      if #dTxt > 34 then dTxt = string.sub(dTxt, 1, 32) .. ".." end
      ui.setCursor(vec2(rx + rw - ui.measureText(dTxt).x - 8, ry + math.max(2, math.floor((rH - 12) * 0.5))))
      ui.textColored(dTxt, t.textMuted)
      ENGINE.popFontStyle()
      if hov and ui.mouseClicked(ui.MouseButton.Left) then onSelect(sec.target) end
    end

    local bY = y0 + h - 22
    local qW = math.floor((w - 12) / 3)
    if UI.drawBtn(vec2(x0, bY), vec2(qW, 20), "Reset to Pits", false, "small") then
      pcall(function() if ac.tryToTeleportToPits then ac.tryToTeleportToPits() end end)
      UI.navigateToPage("hud")
    end
    if UI.drawBtn(vec2(x0 + qW + 6, bY), vec2(qW, 20), "Open Mobile", false, "small") then
      if ac.broadcastSharedEvent then ac.broadcastSharedEvent("race.mobile.toggle", {}) end
    end
    if UI.drawBtn(vec2(x0 + (qW + 6) * 2, bY), vec2(w - (qW + 6) * 2, 20), "Hide HUD (Alt+L)", false, "small") then
      STATE.hudVisible = false
    end
  end,
  appLoaderPage = function(pos, sz, registry, t)
    local x0, y0, w, h = pos.x, pos.y, sz.x, sz.y
    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(x0 + 4, y0 + 4))
    ui.textColored("DEFI-LINK // AUXILIARY SENSOR & TRAINER UNITS", t.accent)
    ENGINE.popFontStyle()

    local curY = y0 + 22
    for idx, app in ipairs(registry) do
      local itemH = 44
      local hov = UI.isHovered(x0, curY, w, itemH)
      ui.drawRectFilled(vec2(x0, curY), vec2(x0 + w, curY + itemH), hov and t.btnHover or t.cardBg, 1)
      ui.drawRect(vec2(x0, curY), vec2(x0 + w, curY + itemH), hov and t.accent or t.btnBorder, 1, 1.0)
      ui.drawCircleFilled(vec2(x0 + 11, curY + 13), 3.2, hov and t.accent or t.btnBorder, 10)

      ENGINE.pushFontStyle("small")
      ui.setCursor(vec2(x0 + 20, curY + 5))
      ui.textColored("UNIT 0" .. idx .. " // " .. app.title, t.titleText)
      ui.setCursor(vec2(x0 + 10, curY + 23))
      ui.textColored(app.desc, t.textMuted)
      local isBuiltin = (app.kind == "builtin")
      local isOpen = APPS.appLoaderState.winOpen and ((isBuiltin and APPS.appLoaderState.activeBuiltin == app.id) or (not isBuiltin and STATE.activeAppletId == app.module))
      if UI.drawBtn(vec2(x0 + w - 74, curY + 10), vec2(66, 24), isOpen and "LINKED" or "OPEN", isOpen, "small") then
        APPS.openAppPopout(app)
      end
      ENGINE.popFontStyle()
      curY = curY + itemH + 6
    end

    return (curY - y0)
  end,
  helpBanner = function(sx, sy, sw, hInfo, t)
    local h = 122
    ui.drawRectFilled(vec2(sx, sy), vec2(sx + sw, sy + h), t.cardBg, 1)
    ui.drawRect(vec2(sx, sy), vec2(sx + sw, sy + h), t.btnBorder, 1, 1.2)
    ui.drawRectFilled(vec2(sx, sy), vec2(sx + sw, sy + 3), t.accent, 0)
    ui.drawCircleFilled(vec2(sx + 14, sy + 16), 4.0, t.accent, 10)
    ENGINE.pushFontStyle("title")
    ui.setCursor(vec2(sx + 24, sy + 7)); ui.textColored("DEFI-LINK DISPLAY // CONTROL UNIT II", t.titleText)
    ENGINE.popFontStyle()

    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(sx + 12, sy + 31)); ui.textColored("UNIT ROM:   v2.10-BUS  •  Powered by [RACE] Engine  [" .. tostring(STATE.mode or "STAGE") .. "]", t.accent)
    ui.setCursor(vec2(sx + 12, sy + 48)); ui.textColored("ABOUT UNIT: High-contrast Nippon Seiki daisy-chain gauge controller.", t.textPrimary)
    ui.setCursor(vec2(sx + 12, sy + 65)); ui.textColored("BUS METERS: Redline warning lamp, live pace delta & node menu.", t.textMuted)

    -- Bottom Horizontal 6-Node Daisy-Chain LED Bus Schematic
    local busY = sy + h - 22
    local step = math.floor((sw - 40) / 5)
    ui.drawLine(vec2(sx + 20, busY), vec2(sx + 20 + step * 5, busY), t.accent, 1.4)
    local labels = { "01:BST", "02:OIL", "03:WTR", "04:FUL", "05:EGT", "06:SPD" }
    for n = 1, 6 do
      local nx = sx + 20 + (n - 1) * step
      ui.drawCircleFilled(vec2(nx, busY), 3.8, (n <= 4) and t.accent or t.titleText, 10)
      ui.setCursor(vec2(nx - 14, busY + 6)); ui.textColored(labels[n], t.textMuted)
    end
    ENGINE.popFontStyle()
    return h
  end,
  quoteStrip = function(pos, sz, quote, t)
    local x0, y0, w, h = pos.x, pos.y, sz.x, sz.y
    ui.drawRectFilled(pos, pos + sz, t.cardBg, 1)
    ui.drawRect(pos, pos + sz, t.btnBorder, 1, 1.0)
    ui.drawCircleFilled(vec2(x0 + 10, y0 + math.floor(h * 0.5)), 3.0, t.accent, 10)
    ENGINE.pushFontStyle("small")
    local rawQ = quote
    local disp = "00:MSG  \"" .. rawQ .. "\""
    while #rawQ > 1 and ui.measureText(disp).x > (w - 24) do
      rawQ = string.sub(rawQ, 1, #rawQ - 1)
      disp = "00:MSG  \"" .. rawQ .. "...\""
    end
    ui.setCursor(vec2(x0 + 18, y0 + math.max(2, math.floor((h - ui.measureText("Ag").y) * 0.5))))
    ui.textColored(disp, t.titleText)
    ENGINE.popFontStyle()
  end
}


-- APEXi RSM (apexi) Aggressive Crimson & Gunmetal 2D G-Sensor / Stepped-Tach Suite
THEME_RENDERERS.apexi = {
  meta = {
    ver = "v1.75-RSM",
    unitCode = "RSM-GP",
    tagline = "Powered by [RACE] Engine",
    desc = "Red & black performance meter with live G-force target, live pace delta & 0-100 sprint timer."
  },
  hoverRate = 24,
  cascadeRate = 6.5,
  frame = function(pos, sz, t)
    local x0, y0, x1, y1 = pos.x, pos.y, pos.x + sz.x, pos.y + sz.y
    ui.drawRectFilled(pos, pos + sz, t.winBg, 3)
    ui.drawRect(pos, pos + sz, t.winBorder, 3, 1.5)
    ui.drawRectFilled(vec2(x0 + 1, y0 + 1), vec2(x1 - 1, y0 + 4), t.accent, 1)
    ui.drawRectFilled(vec2(x0 + 14, y1 - 3.5), vec2(x1 - 14, y1 - 1), t.accent, 0)
  end,
  header = function(winPos, winSize, hdrH, verEndX, rightLimitX, t)
    local gx = verEndX + 10
    if gx + 96 < rightLimitX then
      local gy = winPos.y + math.floor((hdrH - 12) * 0.5)
      -- Vector A'PEXi delta-A wing + crimson speed-slash
      ui.drawLine(vec2(gx, gy + 11), vec2(gx + 6, gy + 1), t.titleText, 1.8)
      ui.drawLine(vec2(gx + 6, gy + 1), vec2(gx + 10, gy + 11), t.titleText, 1.8)
      ui.drawLine(vec2(gx - 2, gy + 8), vec2(gx + 13, gy + 5), t.accent, 1.8)
      local pkSpd = math.floor((telRec.topSpeed or 0) + 0.5)
      ui.setCursor(vec2(gx + 18, winPos.y + math.max(7, math.floor((hdrH - ui.measureText("Ag").y) * 0.5))))
      ui.textColored(pkSpd > 0 and string.format("PK:%dkm/h", pkSpd) or "RSM-GP", t.accent)
    end
  end,
  launchBar = function(barPos, barSize, smallLineH, t)
    local x0, y0, x1, y1 = barPos.x, barPos.y, barPos.x + barSize.x, barPos.y + barSize.y
    local textY = y0 + math.max(2, math.floor((barSize.y - smallLineH) * 0.5))
    local cC = STATE.getCar()

    local lb = STATE.getLaunchBarState()
    ui.drawRectFilled(barPos, barPos + barSize, t.cardBg, 2)
    ENGINE.pushFontStyle("small")
    if lb.isAlert then
      ui.drawRectFilled(barPos, barPos + barSize, t.desyncBg, 2)
      ui.setCursor(vec2(x0 + 14, textY))
      ui.textColored(lb.text, rgbm(1, 0.95, 0.95, 1))
    elseif lb.isArmed then
      ui.drawRectFilled(barPos, barPos + barSize, lb.confirmed and t.armedBg or t.syncingBg, 2)
      ui.setCursor(vec2(x0 + 14, textY))
      ui.textColored(lb.confirmed and "0-100 SPRINT: ARMED - GO!" or "RSM SYNC // ARMING...", rgbm(0.95, 1, 0.96, 1))
    elseif lb.isArming then
      ui.drawRectFilled(barPos, vec2(x0 + barSize.x * lb.progress, y1), t.syncingBg, 2)
      ui.setCursor(vec2(x0 + 14, textY))
      ui.textColored(string.format("ARMING SPRINT GATE... %d%%", math.floor(lb.progress * 100)), rgbm(1, 0.96, 0.88, 1))
    elseif telRec.zeroTo100 then
      ui.setCursor(vec2(x0 + 14, textY))
      ui.textColored(string.format("0-100 SPRINT: %.2fs", telRec.zeroTo100), t.accent)
    else
      ui.setCursor(vec2(x0 + 14, textY))
      ui.textColored(lb.text, lb.isReady and t.accent or t.textMuted)
    end

    ui.drawRect(barPos, barPos + barSize, t.btnBorder, 2, 1.0)
    ui.pathClear()
    ui.pathLineTo(vec2(x0, y0)); ui.pathLineTo(vec2(x0 + 10, y0))
    ui.pathLineTo(vec2(x0 + 5, y1)); ui.pathLineTo(vec2(x0, y1))
    ui.pathFillConvex(t.accent)
    local linkPad = NET.isDataLinkActive() and 24 or 0
    local gVal = (cC and cC.acceleration) and math.min(2.5, math.sqrt((cC.acceleration.x or 0)^2 + (cC.acceleration.z or 0)^2)) or 0
    local gStr = string.format("%.2fG", gVal)
    ui.setCursor(vec2(x1 - ui.measureText(gStr).x - 8 - linkPad, textY))
    ui.textColored(gStr, (gVal > 0.9) and t.accent or t.titleText)
    ENGINE.popFontStyle()
  end,

  timerStrip = function(stPos, contentW, tSizeMode, t)
    local liveMs = telRec.active and (telRec.runElapsed * 1000) or STATE.lastRunTimeMs
    local stateLbl = telRec.active and "LIVE" or (telRec.finishedRun and "PEAK" or "STBY")
    local stateCol = telRec.active and t.accent or (telRec.finishedRun and t.titleText or t.textMuted)
    local timeStr = STATE.formatLiveTimer(liveMs)

    local timerRole = (tSizeMode == "large") and "huge" or ((tSizeMode == "medium") and "title" or "small")
    local dispTimer = (tSizeMode == "small") and ("RSM // " .. timeStr) or timeStr
    ENGINE.pushFontStyle(timerRole)
    local timerM = ui.measureText(dispTimer)
    ENGINE.popFontStyle()
    ENGINE.pushFontStyle("small")
    local smallH = ui.measureText("Ag").y
    local bW = ui.measureText("[" .. stateLbl .. "]").x
    ENGINE.popFontStyle()

    local strat = STATE.resolveSplitStrategy()
    local _, _, botH = STATE.getSplitGridLayout(strat.count, math.max(24, math.ceil(smallH * 2) + 6))
    local topH = math.max(math.ceil(timerM.y) + 6, math.ceil(smallH) + 8)
    local stripH = topH + ((botH > 0) and (botH + 14) or 10)
    local x0, y0 = stPos.x, stPos.y

    ui.drawRectFilled(stPos, stPos + vec2(contentW, stripH), t.cardBg, 2)
    ui.drawRect(stPos, stPos + vec2(contentW, stripH), t.winBorder, 2, 1.2)

    -- Left Live 2D G-Sensor Ballistic Target with Peak-G Envelope Ring
    local podW = math.max(76, stripH + 8)
    local gR = math.floor((stripH - 12) * 0.5)
    local gC = vec2(x0 + math.floor(podW * 0.5), y0 + math.floor(stripH * 0.5))
    ui.drawCircle(gC, gR, t.btnBorder, 20, 1.1)
    ui.drawCircle(gC, math.floor(gR * 0.5), t.btnBorder, 16, 1.0)
    local pkG = math.min(1.6, math.max(telRec.maxLatG or 0, telRec.maxBrakeG or 0))
    if pkG > 0.15 then
      ui.drawCircle(gC, math.max(4, math.floor((pkG / 1.6) * (gR - 2))), rgbm(0.94, 0.18, 0.24, 0.45), 18, 1.0)
    end
    ui.drawLine(vec2(gC.x - gR - 2, gC.y), vec2(gC.x + gR + 2, gC.y), t.btnBorder, 1.0)
    ui.drawLine(vec2(gC.x, gC.y - gR - 2), vec2(gC.x, gC.y + gR + 2), t.btnBorder, 1.0)
    local cC = STATE.getCar()
    local ax = (cC and cC.acceleration and cC.acceleration.x) or 0
    local az = (cC and cC.acceleration and cC.acceleration.z) or 0
    local gx = math.max(-1, math.min(1, ax / 1.6)) * (gR - 3)
    local gy = math.max(-1, math.min(1, az / 1.6)) * (gR - 3)
    ui.drawLine(gC, gC + vec2(gx, gy), t.accent, 1.5)
    ui.drawCircleFilled(gC + vec2(gx, gy), 3.5, t.titleText, 10)

    local mLbl = ENGINE.getModeLabels()
    local rx0 = x0 + podW + 4
    local rW = contentW - podW - 10
    local apxTimerTxt = (tSizeMode == "small") and (mLbl.timerTitle .. " // " .. timeStr) or timeStr
    ui.setCursor(vec2(rx0, y0 + 3))
    ENGINE.pushFontStyle(timerRole)
    local apxTimerW = ui.measureText(apxTimerTxt).x
    ui.textColored(apxTimerTxt, stateCol)
    ENGINE.popFontStyle()
    local topMidY = y0 + 4 + math.max(0, math.floor((timerM.y - smallH) * 0.5))
    local penW = telRec.drawLiveCutPenalty(rx0 + 6 + apxTimerW, topMidY, rx0 + rW - bW - 6)
    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(rx0 + rW - bW, topMidY))
    ui.textColored("[" .. stateLbl .. "]", stateCol)

    local rightUsed = bW + 8
    if telRec.launchStartActive and (telRec.zeroTo100 or (telRec.launchTimer or 0) > 0) then
      local zStr = telRec.zeroTo100 and string.format("0-100: %.2fs", telRec.zeroTo100) or string.format("0-100: %.1fs", telRec.launchTimer)
      local zW = ui.measureText(zStr).x
      if rx0 + apxTimerW + penW + zW + 16 < rx0 + rW - rightUsed then
        ui.setCursor(vec2(rx0 + rW - rightUsed - zW, topMidY))
        ui.textColored(zStr, telRec.zeroTo100 and t.accent or t.titleText)
        rightUsed = rightUsed + zW + 8
      end
    end
    local pace = STATE.computeLivePaceDelta()
    local paceTxt = pace.hasLiveDelta and string.format("%+.2fs (%s)", pace.deltaSec, pace.refTag)
      or ((pace.targetMs > 0) and string.format("%s %s", pace.refTag, STATE.formatLiveTimer(pace.targetMs)) or pace.refTag)
    local paceCol = pace.hasLiveDelta and (pace.isAhead and t.gainText or t.gapText) or ((pace.targetMs > 0) and t.accent or t.textMuted)
    local paceX = rx0 + 8 + apxTimerW + penW
    if paceX + ui.measureText(paceTxt).x + 6 < rx0 + rW - rightUsed then
      ui.setCursor(vec2(paceX, topMidY))
      ui.textColored(paceTxt, paceCol)
    end

    local rpm = (cC and cC.rpm) or 0
    local lim = (cC and cC.rpmLimiter and cC.rpmLimiter > 0) and cC.rpmLimiter or 8000
    local litBars = math.floor(math.max(0, math.min(1, rpm / lim)) * 16 + 0.5)
    local barY, barStep = y0 + topH + 5, math.floor((rW - 30) / 16)
    for b = 1, 16 do
      local bx = rx0 + (b - 1) * (barStep + 2)
      local bh = 3 + math.floor(math.pow(b / 16, 1.5) * 7)
      ui.drawRectFilled(vec2(bx, barY - bh), vec2(bx + math.max(2, barStep), barY), (b <= litBars) and ((b >= 14) and t.titleText or t.accent) or t.btnBg, 0)
    end

    UI.drawSectorGridCells(rx0, barY + 3, rW, botH, smallH, t, { prefix = "S", showBorder = false })
    ENGINE.popFontStyle()
    return stripH
  end,
  telCard = function(pX, y, cW, h, title, lX, t)
    ui.drawRectFilled(vec2(pX, y), vec2(pX + cW, y + h), t.cardBg, 2)
    ui.drawRect(vec2(pX, y), vec2(pX + cW, y + h), t.btnBorder, 2, 1.0)
    ui.pathClear()
    ui.pathLineTo(vec2(pX, y))
    ui.pathLineTo(vec2(pX + 12, y))
    ui.pathLineTo(vec2(pX + 4, y + 16))
    ui.pathLineTo(vec2(pX, y + 16))
    ui.pathFillConvex(t.accent)
    ui.setCursor(vec2(lX + 6, y + 3))
    ENGINE.pushFontStyle("small")
    ui.textColored(title, t.accent)
    ENGINE.popFontStyle()
  end,
  socialBg = function(pos, sz, t)
    ui.drawLine(vec2(pos.x + 2, pos.y + 14), vec2(pos.x + 18, pos.y + 2), t.accent, 1.8)
    ui.drawLine(vec2(pos.x + sz.x - 18, pos.y + sz.y - 2), vec2(pos.x + sz.x - 2, pos.y + sz.y - 14), t.accent, 1.8)
  end,
  optionsBounds = function(wPos, wSz, vTop, vBot, vH, t)
    local x0, y0, w = wPos.x + 12, vTop + 2, wSz.x - 24
    local sideW = math.floor(w * 0.28)
    local sx = x0 + w - sideW
    -- Right-Aligned RSM-GP G-Sensor Panel (controls sit on the LEFT!)
    ui.drawRectFilled(vec2(sx, y0), vec2(sx + sideW, y0 + vH - 4), t.cardBg, 2)
    ui.drawRect(vec2(sx, y0), vec2(sx + sideW, y0 + vH - 4), t.btnBorder, 2, 1.0)
    ui.drawRectFilled(vec2(sx, y0), vec2(sx + sideW, y0 + 3), t.accent, 0)
    ENGINE.pushFontStyle("title")
    ui.setCursor(vec2(sx + 10, y0 + 10)); ui.textColored("RSM-GP", t.titleText)
    ui.setCursor(vec2(sx + 10, y0 + 30)); ui.textColored("CONFIG", t.accent)
    ENGINE.popFontStyle()
    local gC = vec2(sx + math.floor(sideW * 0.5), y0 + vH - 58)
    local gR = math.min(26, math.floor(sideW * 0.32))
    ui.drawCircle(gC, gR, t.btnBorder, 18, 1.0)
    ui.drawCircle(gC, math.floor(gR * 0.5), t.accent, 14, 1.0)
    ui.drawCircleFilled(gC + vec2(math.sin((STATE.timer or 0) * 2.2) * 6, math.cos((STATE.timer or 0) * 1.7) * 5), 3.0, t.accent, 8)
    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(sx + 8, y0 + vH - 22))
    ui.textColored("Powered by [RACE] Engine", t.accent)
    ENGINE.popFontStyle()
    return { x = x0, y = y0, w = w - sideW - 6 }
  end,
  optionsCard = function(cx, cy, cw, ch, t)
    ui.drawRectFilled(vec2(cx, cy), vec2(cx + cw, cy + ch), t.cardBg, 2)
    ui.drawRect(vec2(cx, cy), vec2(cx + cw, cy + ch), t.btnBorder, 2, 1.0)
    ui.pathClear()
    ui.pathLineTo(vec2(cx, cy)); ui.pathLineTo(vec2(cx + 12, cy))
    ui.pathLineTo(vec2(cx + 4, cy + 16)); ui.pathLineTo(vec2(cx, cy + 16))
    ui.pathFillConvex(t.accent)
  end,
  menuPage = function(pos, sz, sections, onSelect, t)
    local x0, y0, w, h = pos.x, pos.y, sz.x, sz.y
    local pkSpd = math.floor((telRec.topSpeed or 0) + 0.5)

    -- Asymmetric JDM Layout: Tall Left Hero Card (01 GAMEPLAY) + Right Stacked Speed-Wedge Keys (02..06)
    local heroW = math.floor(w * 0.36)
    local stackW = w - heroW - 8
    local bodyH = h - 30
    local hHov = UI.isHovered(x0, y0 + 2, heroW, bodyH)
    ui.drawRectFilled(vec2(x0, y0 + 2), vec2(x0 + heroW, y0 + 2 + bodyH), hHov and t.btnHover or t.cardBg, 2)
    ui.drawRect(vec2(x0, y0 + 2), vec2(x0 + heroW, y0 + 2 + bodyH), t.accent, 2, 1.4)
    ui.drawRectFilled(vec2(x0, y0 + 2), vec2(x0 + heroW, y0 + 6), t.accent, 0)
    ENGINE.pushFontStyle("title")
    ui.setCursor(vec2(x0 + 10, y0 + 14)); ui.textColored("RSM-GP", t.accent)
    ui.setCursor(vec2(x0 + 10, y0 + 34)); ui.textColored(ENGINE.getModeLabels().modeBadge, t.titleText)
    ui.setCursor(vec2(x0 + 10, y0 + 52)); ui.textColored("TIMING", t.titleText)
    ENGINE.popFontStyle()
    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(x0 + 10, y0 + 82)); ui.textColored(string.format("PK: %d km/h", pkSpd), t.accent)
    ui.setCursor(vec2(x0 + 10, y0 + bodyH - 22)); ui.textColored("[CLICK TO RACE]", t.titleText)
    ENGINE.popFontStyle()
    if hHov and ui.mouseClicked(ui.MouseButton.Left) then onSelect("hud") end

    -- Right Stack: Sections 2..6
    local sx = x0 + heroW + 8
    local stepH = math.floor((bodyH - 16) / 5)
    for idx = 2, #sections do
      local sec = sections[idx]
      local ry = y0 + 2 + (idx - 2) * (stepH + 4)
      local hov = UI.isHovered(sx, ry, stackW, stepH)
      ui.drawRectFilled(vec2(sx, ry), vec2(sx + stackW, ry + stepH), hov and t.btnHover or t.cardBg, 2)
      ui.drawRect(vec2(sx, ry), vec2(sx + stackW, ry + stepH), hov and t.accent or t.btnBorder, 2, 1.0)
      ui.pathClear()
      ui.pathLineTo(vec2(sx, ry)); ui.pathLineTo(vec2(sx + 10, ry))
      ui.pathLineTo(vec2(sx + 4, ry + stepH)); ui.pathLineTo(vec2(sx, ry + stepH))
      ui.pathFillConvex(t.accent)
      ENGINE.pushFontStyle("small")
      ui.setCursor(vec2(sx + 14, ry + math.max(2, math.floor((stepH - 12) * 0.5))))
      ui.textColored("M-0" .. idx .. " // " .. sec.title, hov and t.accent or t.titleText)
      ENGINE.popFontStyle()
      if hov and ui.mouseClicked(ui.MouseButton.Left) then onSelect(sec.target) end
    end

    local bY = y0 + h - 22
    local qW = math.floor((w - 12) / 3)
    if UI.drawBtn(vec2(x0, bY), vec2(qW, 20), "Reset to Pits", false, "small") then
      pcall(function() if ac.tryToTeleportToPits then ac.tryToTeleportToPits() end end)
      UI.navigateToPage("hud")
    end
    if UI.drawBtn(vec2(x0 + qW + 6, bY), vec2(qW, 20), "Open Mobile", false, "small") then
      if ac.broadcastSharedEvent then ac.broadcastSharedEvent("race.mobile.toggle", {}) end
    end
    if UI.drawBtn(vec2(x0 + (qW + 6) * 2, bY), vec2(w - (qW + 6) * 2, 20), "Hide HUD (Alt+L)", false, "small") then
      STATE.hudVisible = false
    end
  end,
  appLoaderPage = function(pos, sz, registry, t)
    local x0, y0, w, h = pos.x, pos.y, sz.x, sz.y
    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(x0 + 4, y0 + 4))
    ui.textColored("APEXi RSM-GP // BALLISTIC & SPRINT MODULES", t.accent)
    ENGINE.popFontStyle()

    -- 2-Column Aggressive Tactical Card Matrix
    local colW = math.floor((w - 8) / 2)
    local cardH = 62
    local startY = y0 + 22
    for idx, app in ipairs(registry) do
      local cx = x0 + ((idx - 1) % 2) * (colW + 8)
      local cy = startY + math.floor((idx - 1) / 2) * (cardH + 6)
      local hov = UI.isHovered(cx, cy, colW, cardH)
      ui.drawRectFilled(vec2(cx, cy), vec2(cx + colW, cy + cardH), hov and t.btnHover or t.cardBg, 2)
      ui.drawRect(vec2(cx, cy), vec2(cx + colW, cy + cardH), hov and t.accent or t.btnBorder, 2, 1.1)
      ui.pathClear()
      ui.pathLineTo(vec2(cx, cy)); ui.pathLineTo(vec2(cx + 11, cy))
      ui.pathLineTo(vec2(cx + 5, cy + cardH)); ui.pathLineTo(vec2(cx, cy + cardH))
      ui.pathFillConvex(t.accent)

      ENGINE.pushFontStyle("small")
      ui.setCursor(vec2(cx + 15, cy + 5))
      ui.textColored("GP-0" .. idx .. " // " .. app.title, t.titleText)
      local dTxt = app.desc
      while #dTxt > 8 and ui.measureText(dTxt).x > (colW - 22) do
        dTxt = string.sub(dTxt, 1, #dTxt - 4) .. ".."
      end
      ui.setCursor(vec2(cx + 15, cy + 21))
      ui.textColored(dTxt, t.textMuted)
      local isBuiltin = (app.kind == "builtin")
      local isOpen = APPS.appLoaderState.winOpen and ((isBuiltin and APPS.appLoaderState.activeBuiltin == app.id) or (not isBuiltin and STATE.activeAppletId == app.module))
      if UI.drawBtn(vec2(cx + 15, cy + 38), vec2(colW - 22, 20), isOpen and "ACTIVE" or "ENGAGE", isOpen, "small") then
        APPS.openAppPopout(app)
      end
      ENGINE.popFontStyle()
    end

    local endY = startY + math.ceil(#registry / 2) * (cardH + 6)
    return (endY - y0)
  end,
  helpBanner = function(sx, sy, sw, hInfo, t)
    local h = 122
    ui.drawRectFilled(vec2(sx, sy), vec2(sx + sw, sy + h), t.cardBg, 2)
    ui.drawRect(vec2(sx, sy), vec2(sx + sw, sy + h), t.winBorder, 2, 1.2)
    ui.pathClear()
    ui.pathLineTo(vec2(sx, sy)); ui.pathLineTo(vec2(sx + 15, sy))
    ui.pathLineTo(vec2(sx + 6, sy + h)); ui.pathLineTo(vec2(sx, sy + h))
    ui.pathFillConvex(t.accent)

    -- A'PEXi Delta-A Wing Emblem + Title
    local lx, ly = sx + 20, sy + 9
    ui.drawLine(vec2(lx, ly + 14), vec2(lx + 8, ly + 1), t.titleText, 2.0)
    ui.drawLine(vec2(lx + 8, ly + 1), vec2(lx + 13, ly + 14), t.titleText, 2.0)
    ui.drawLine(vec2(lx - 2, ly + 10), vec2(lx + 16, ly + 7), t.accent, 1.8)
    ENGINE.pushFontStyle("title")
    ui.setCursor(vec2(sx + 40, sy + 7)); ui.textColored("APEXi RSM-GP // REV / SPEED METER", t.titleText)
    ENGINE.popFontStyle()

    -- Right Live 2D Ballistic G-Sensor Target Reticle
    local gC = vec2(sx + sw - 52, sy + 64)
    local gR = 34
    ui.drawCircle(gC, gR, t.btnBorder, 20, 1.1)
    ui.drawCircle(gC, math.floor(gR * 0.5), t.accent, 16, 1.0)
    ui.drawLine(vec2(gC.x - gR - 3, gC.y), vec2(gC.x + gR + 3, gC.y), t.btnBorder, 1.0)
    ui.drawLine(vec2(gC.x, gC.y - gR - 3), vec2(gC.x, gC.y + gR + 3), t.btnBorder, 1.0)
    ui.drawCircleFilled(gC + vec2(math.sin((STATE.timer or 0) * 2.1) * 9, math.cos((STATE.timer or 0) * 1.6) * 8), 3.5, t.accent, 10)

    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(sx + 20, sy + 32)); ui.textColored("UNIT ROM:   v1.75-RSM  •  Powered by [RACE] Engine", t.accent)
    ui.setCursor(vec2(sx + 20, sy + 49)); ui.textColored("ABOUT UNIT: JDM street & circuit acceleration performance computer.", t.textPrimary)
    ui.setCursor(vec2(sx + 20, sy + 66)); ui.textColored("G-SENSOR:   Live 2D G-force target, live pace delta & 0-100 sprint.", t.textPrimary)
    ui.setCursor(vec2(sx + 20, sy + 83)); ui.textColored("TACH BAR:   Rising exponential RPM curve with peak-hold memory.", t.textMuted)
    ui.setCursor(vec2(sx + 20, sy + 100)); ui.textColored("MODE: " .. tostring(STATE.mode or "STAGE") .. "  |  TRACK: " .. hInfo.trackName, t.textMuted)
    ENGINE.popFontStyle()
    return h
  end,
  quoteStrip = function(pos, sz, quote, t)
    local x0, y0, w, h = pos.x, pos.y, sz.x, sz.y
    ui.drawRectFilled(pos, pos + sz, t.cardBg, 2)
    ui.drawRect(pos, pos + sz, t.btnBorder, 2, 1.0)
    ui.pathClear()
    ui.pathLineTo(vec2(x0, y0)); ui.pathLineTo(vec2(x0 + 11, y0))
    ui.pathLineTo(vec2(x0 + 5, y0 + h)); ui.pathLineTo(vec2(x0, y0 + h))
    ui.pathFillConvex(t.accent)
    ENGINE.pushFontStyle("small")
    local rawQ = quote
    local disp = "RSM // \"" .. rawQ .. "\""
    while #rawQ > 1 and ui.measureText(disp).x > (w - 22) do
      rawQ = string.sub(rawQ, 1, #rawQ - 1)
      disp = "RSM // \"" .. rawQ .. "...\""
    end
    ui.setCursor(vec2(x0 + 15, y0 + math.max(2, math.floor((h - ui.measureText("Ag").y) * 0.5))))
    ui.textColored(disp, t.titleText)
    ENGINE.popFontStyle()
  end
}



-- STACK ST8100 (trip) 90s WRC Co-Driver & Rally Stage Computer Suite (Pass 2)
THEME_RENDERERS.trip = {
  meta = {
    ver = "v4.12-ST8",
    unitCode = "ST8100",
    tagline = "Powered by [RACE] Engine",
    desc = "Bright orange co-driver computer with shift lights, live trip distance & pace delta."
  },
  hoverRate = 24,
  cascadeRate = 6.5,
  frame = function(pos, sz, t)
    local x0, y0, x1, y1 = pos.x, pos.y, pos.x + sz.x, pos.y + sz.y
    ui.drawRectFilled(pos, pos + sz, t.winBg, 3)
    ui.drawRect(pos, pos + sz, t.winBorder, 3, 1.5)
    ui.drawRectFilled(vec2(x0 + 2, y0 + 1), vec2(x1 - 2, y0 + 3.5), t.accent, 1)
    local dim = rgbm(0.42, 0.18, 0.02, 0.85)
    ui.drawCircleFilled(vec2(x0 + 6, y1 - 6), 2, dim, 8)
    ui.drawCircleFilled(vec2(x1 - 6, y1 - 6), 2, dim, 8)
  end,
  header = function(winPos, winSize, hdrH, verEndX, rightLimitX, t)
    local gx = verEndX + 10
    if gx + 102 < rightLimitX then
      local gy = winPos.y + math.floor(hdrH * 0.5)
      local cC = STATE.getCar()
      local rpm = (cC and cC.rpm) or 0
      local lim = (cC and cC.rpmLimiter and cC.rpmLimiter > 0) and cC.rpmLimiter or 8000
      local pct = math.max(0, math.min(1, rpm / lim))
      local lit = (pct > 0.55) and math.floor(((pct - 0.55) / 0.42) * 4 + 0.5) or 0
      local cols = { rgbm(0.32, 0.96, 0.44, 1.0), t.accent, t.accent, rgbm(1.0, 0.22, 0.16, 1.0) }
      for l = 1, 4 do
        ui.drawCircleFilled(vec2(gx + (l - 1) * 11 + 4, gy), 3.8, (l <= lit) and cols[l] or rgbm(0.28, 0.12, 0.02, 0.8), 10)
      end
      ui.setCursor(vec2(gx + 48, winPos.y + math.max(7, math.floor((hdrH - ui.measureText("Ag").y) * 0.5))))
      ui.textColored("ST8100 RALLY", t.accent)
    end
  end,
  launchBar = function(barPos, barSize, smallLineH, t)
    local x0, y0, x1, y1 = barPos.x, barPos.y, barPos.x + barSize.x, barPos.y + barSize.y
    local textY = y0 + math.max(2, math.floor((barSize.y - smallLineH) * 0.5))
    local stGlow = rgbm(1.00, 0.78, 0.30, 1.0)
    local cC = STATE.getCar()
    local g = (cC and cC.gear) or 1
    local gStr = (g == 0) and "R" or ((g == 1) and "N" or tostring(g - 1))
    local spd = math.floor((cC and cC.speedKmh or 0) + 0.5)
    local rTxt = string.format("G:%s | %03d km/h", gStr, spd)

    local lb = STATE.getLaunchBarState()
    ui.drawRectFilled(barPos, barPos + barSize, t.cardBg, 2)
    ENGINE.pushFontStyle("small")
    local rW = ui.measureText(rTxt).x
    if lb.isAlert then
      ui.drawRectFilled(barPos, barPos + barSize, t.desyncBg, 2)
      ui.setCursor(vec2(x0 + 9, textY))
      ui.textColored(lb.text, rgbm(1, 0.95, 0.95, 1))
    elseif lb.isArmed then
      ui.drawRectFilled(barPos, barPos + barSize, lb.confirmed and t.armedBg or t.syncingBg, 2)
      ui.setCursor(vec2(x0 + 9, textY))
      ui.textColored(lb.confirmed and "LAUNCH START: ARMED - GO!" or "ST8100 // SYNCING GATE...", rgbm(0.95, 1, 0.96, 1))
    elseif lb.isArming then
      ui.drawRectFilled(barPos, vec2(x0 + barSize.x * lb.progress, y1), t.syncingBg, 2)
      ui.setCursor(vec2(x0 + 9, textY))
      ui.textColored(string.format("CALIBRATING START... %d%%", math.floor(lb.progress * 100)), rgbm(1, 0.96, 0.88, 1))
    elseif telRec.active then
      local kmCov = (telRec.distMeters or 0) / 1000.0
      local avgKmh = (telRec.runElapsed > 0.5) and (((telRec.distMeters or 0) / telRec.runElapsed) * 3.6) or spd
      ui.setCursor(vec2(x0 + 9, textY))
      ui.textColored(string.format("DIST: %.2f km  |  AVG: %d km/h", kmCov, math.floor(avgKmh + 0.5)), stGlow)
    else
      ui.setCursor(vec2(x0 + 9, textY))
      ui.textColored(lb.text, lb.isReady and t.accent or t.textMuted)
    end

    ui.drawRect(barPos, barPos + barSize, t.btnBorder, 2, 1.0)
    ui.drawRectFilled(vec2(x0, y0), vec2(x0 + 3, y1), t.accent, 0)
    local linkPad = NET.isDataLinkActive() and 24 or 0
    ui.setCursor(vec2(x1 - rW - 8 - linkPad, textY))
    ui.textColored(rTxt, t.titleText)
    ENGINE.popFontStyle()
  end,

  timerStrip = function(stPos, contentW, tSizeMode, t)
    local mLbl = ENGINE.getModeLabels()
    local liveMs = telRec.active and (telRec.runElapsed * 1000) or STATE.lastRunTimeMs
    local stGlow = rgbm(1.00, 0.78, 0.30, 1.0)
    local timeStr = STATE.formatLiveTimer(liveMs)
    local dispTimer = (tSizeMode == "small") and (mLbl.timerTitle .. " // " .. timeStr) or timeStr

    local timerRole = (tSizeMode == "large") and "huge" or ((tSizeMode == "medium") and "title" or "small")
    ENGINE.pushFontStyle(timerRole)
    local timerTextH = ui.measureText(dispTimer).y
    local timerTextW = ui.measureText(dispTimer).x
    ENGINE.popFontStyle()
    ENGINE.pushFontStyle("small")
    local smallH = ui.measureText("Ag").y
    ENGINE.popFontStyle()

    local strat = STATE.resolveSplitStrategy()
    local progRowH = 10
    local secTopOff = math.ceil(timerTextH) + progRowH + 10
    local _, _, bH = STATE.getSplitGridLayout(strat.count, math.max(24, math.ceil(smallH * 2) + 6))
    local stripH = secTopOff + ((bH > 0) and (bH + 6) or 0)
    local x0, y0 = stPos.x, stPos.y

    ui.drawRectFilled(stPos, stPos + vec2(contentW, stripH), rgbm(0.14, 0.055, 0.01, 0.90), 2)
    ui.drawRect(stPos, stPos + vec2(contentW, stripH), t.accent, 2, 1.2)

    -- Compute stage completion %, next gate index, and cumulative delta vs PB
    local cC = STATE.getCar()
    local s0, s1 = STATE.targetStartSp or 0, (STATE.learnedFinishSp > 0.05) and STATE.learnedFinishSp or 1.0
    local span = (s1 > s0) and (s1 - s0) or ((1.0 - s0) + s1)
    if span < 0.05 then span = 1.0 end
    local progPct = telRec.finishedRun and 1.0 or 0
    if telRec.active and cC then
      local cov = STATE.signedSplineDelta(cC.splinePosition, s0)
      if cov < 0 then cov = cov + 1.0 end
      progPct = math.max(0, math.min(1, cov / span))
    end

    local nextSec = 10
    for s = 1, 9 do
      if (telRec.sectors[s] or 0) == 0 then nextSec = s break end
    end
    local pace = STATE.computeLivePaceDelta()

    local stateCol = telRec.active and stGlow or (telRec.finishedRun and t.accent or t.textMuted)
    ui.setCursor(vec2(x0 + 10, y0 + 3))
    ENGINE.pushFontStyle(timerRole)
    ui.textColored(dispTimer, stateCol)
    ENGINE.popFontStyle()

    local topMidY = y0 + 4 + math.max(0, math.floor((timerTextH - smallH) * 0.5))
    local rightBadge = pace.hasLiveDelta and string.format("%+.2fs (%s)", pace.deltaSec, pace.refTag)
      or (telRec.active and string.format("%d%% %s", math.floor(progPct * 100), mLbl.modeBadge)
      or ((pace.targetMs > 0) and string.format("%s %s", pace.refTag, STATE.formatLiveTimer(pace.targetMs)) or "[STBY]"))
    local rbCol = pace.hasLiveDelta and (pace.isAhead and t.secFastTx or t.secSlowTx) or stateCol
    ENGINE.pushFontStyle("small")
    local rbW = ui.measureText(rightBadge).x
    ENGINE.popFontStyle()
    local stPenW = telRec.drawLiveCutPenalty(x0 + 16 + timerTextW, topMidY, x0 + contentW - rbW - 14)

    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(x0 + contentW - rbW - 10, topMidY))
    ui.textColored(rightBadge, rbCol)

    local gateInfo = (nextSec <= 9) and string.format("GATE S%d (%d%%)", nextSec, nextSec * 10) or "FINAL FINISH"
    local giW = ui.measureText(gateInfo).x
    if (x0 + 16 + timerTextW + stPenW + giW + 16) < (x0 + contentW - rbW - 10) then
      ui.setCursor(vec2(x0 + 18 + timerTextW + stPenW, topMidY))
      ui.textColored(gateInfo, t.accent)
    end

    -- Middle Row: 9-Gate Rally Stage Progress Bar with live car position marker
    local barY = y0 + math.ceil(timerTextH) + 6
    local barW = contentW - 16
    ui.drawRectFilled(vec2(x0 + 8, barY), vec2(x0 + 8 + barW, barY + 4), rgbm(0.28, 0.12, 0.02, 0.85), 1)
    ui.drawRectFilled(vec2(x0 + 8, barY), vec2(x0 + 8 + math.floor(barW * progPct), barY + 4), t.accent, 1)
    for g = 1, 9 do
      local gx = x0 + 8 + math.floor(barW * (g / 10))
      ui.drawLine(vec2(gx, barY - 1), vec2(gx, barY + 5), stGlow, 1.0)
    end

    UI.drawSectorGridCells(x0 + 8, y0 + secTopOff, contentW - 16, bH, smallH, t, { prefix = "S", showBorder = false })
    ENGINE.popFontStyle()
    return stripH
  end,
  telCard = function(pX, y, cW, h, title, lX, t)
    ui.drawRectFilled(vec2(pX, y), vec2(pX + cW, y + h), t.cardBg, 2)
    ui.drawRect(vec2(pX, y), vec2(pX + cW, y + h), t.btnBorder, 2, 1.0)
    ui.drawRectFilled(vec2(pX + 2, y + 1), vec2(pX + cW - 2, y + 3.5), t.accent, 0)
    ui.setCursor(vec2(lX, y + 5))
    ENGINE.pushFontStyle("small")
    ui.textColored(title, rgbm(1.00, 0.78, 0.30, 1.0))
    ENGINE.popFontStyle()
  end,
  socialBg = function(pos, sz, t)
    local dim = rgbm(0.42, 0.18, 0.02, 0.45)
    ui.drawCircleFilled(vec2(pos.x + 8, pos.y + 8), 2.5, t.accent, 8)
    ui.drawCircleFilled(vec2(pos.x + sz.x - 8, pos.y + sz.y - 8), 2.5, dim, 8)
  end,
  optionsBounds = function(wPos, wSz, vTop, vBot, vH, t)
    local x0, y0, w = wPos.x + 12, vTop + 2, wSz.x - 24
    local stGlow = rgbm(1.00, 0.78, 0.30, 1.0)
    local sideW = math.floor(w * 0.28)
    ui.drawRectFilled(vec2(x0, y0), vec2(x0 + sideW, y0 + vH - 4), t.cardBg, 2)
    ui.drawRect(vec2(x0, y0), vec2(x0 + sideW, y0 + vH - 4), t.btnBorder, 2, 1.0)
    ui.drawRectFilled(vec2(x0, y0), vec2(x0 + sideW, y0 + 3), t.accent, 0)

    -- 4 Stack Shift-Lamp Bulbs at top of left panel
    local lamps = { rgbm(0.32, 0.96, 0.44, 1.0), t.accent, t.accent, rgbm(1.0, 0.22, 0.16, 1.0) }
    for l = 1, 4 do
      ui.drawCircleFilled(vec2(x0 + 12 + (l - 1) * 14, y0 + 13), 3.6, lamps[l], 10)
    end
    ENGINE.pushFontStyle("title")
    ui.setCursor(vec2(x0 + 10, y0 + 24)); ui.textColored("STACK", stGlow)
    ui.setCursor(vec2(x0 + 10, y0 + 44)); ui.textColored("ST8100", t.accent)
    ENGINE.popFontStyle()
    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(x0 + 10, y0 + 68)); ui.textColored("CO-DRIVER", t.textMuted)
    ui.setCursor(vec2(x0 + 10, y0 + 82)); ui.textColored("TELEM UNIT", t.textMuted)
    ui.setCursor(vec2(x0 + 10, y0 + vH - 50)); ui.textColored(string.format("DST %.2fkm", (telRec.distMeters or 0) / 1000.0), stGlow)
    ui.setCursor(vec2(x0 + 10, y0 + vH - 36)); ui.textColored("14.2V [OK]", rgbm(0.32, 0.96, 0.44, 1.0))
    ui.setCursor(vec2(x0 + 8, y0 + vH - 22)); ui.textColored("Powered by [RACE] Engine", t.accent)
    ENGINE.popFontStyle()
    return { x = x0 + sideW + 6, y = y0, w = w - sideW - 6 }
  end,
  optionsCard = function(cx, cy, cw, ch, t)
    ui.drawRectFilled(vec2(cx, cy), vec2(cx + cw, cy + ch), t.cardBg, 2)
    ui.drawRect(vec2(cx, cy), vec2(cx + cw, cy + ch), t.btnBorder, 2, 1.0)
    ui.drawRectFilled(vec2(cx + 2, cy + 1), vec2(cx + cw - 2, cy + 3.5), t.accent, 0)
  end,
  menuPage = function(pos, sz, sections, onSelect, t)
    local x0, y0, w, h = pos.x, pos.y, sz.x, sz.y
    local stGlow = rgbm(1.00, 0.78, 0.30, 1.0)
    local cC = STATE.getCar()
    local kmCov = (telRec.distMeters or 0) / 1000.0
    local avgKmh = (telRec.runElapsed > 0.5) and (((telRec.distMeters or 0) / telRec.runElapsed) * 3.6) or ((cC and cC.speedKmh) or 0)

    -- Top Co-Driver Tripmeter & Stage Progress Strip
    ui.drawRectFilled(vec2(x0, y0 + 2), vec2(x0 + w, y0 + 30), rgbm(0.14, 0.055, 0.01, 0.92), 2)
    ui.drawRect(vec2(x0, y0 + 2), vec2(x0 + w, y0 + 30), t.accent, 2, 1.1)
    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(x0 + 8, y0 + 6))
    ui.textColored(string.format("ST8100 TRIP // DIST: %.2f km  |  AVG: %d km/h", kmCov, math.floor(avgKmh + 0.5)), stGlow)
    local modeTxt = "[" .. ENGINE.getModeLabels().modeBadge .. "]"
    ui.setCursor(vec2(x0 + w - ui.measureText(modeTxt).x - 8, y0 + 6))
    ui.textColored(modeTxt, t.accent)
    ENGINE.popFontStyle()

    -- 9-Gate Mini Progress Bar inside Trip Strip
    local barY, barW = y0 + 22, w - 16
    ui.drawRectFilled(vec2(x0 + 8, barY), vec2(x0 + 8 + barW, barY + 4), rgbm(0.28, 0.12, 0.02, 0.85), 1)
    for g = 1, 9 do
      local gx = x0 + 8 + math.floor(barW * (g / 10))
      ui.drawLine(vec2(gx, barY - 1), vec2(gx, barY + 5), stGlow, 1.0)
    end

    -- Rearranged Co-Driver Cheat-Sheet Layout:
    -- Row 1 (Full Width Hero): 01 GAMEPLAY (Immediate Stage Return)
    local heroY = y0 + 36
    local heroH = 34
    local hHov = UI.isHovered(x0, heroY, w, heroH)
    ui.drawRectFilled(vec2(x0, heroY), vec2(x0 + w, heroY + heroH), hHov and t.btnHover or t.cardBg, 2)
    ui.drawRect(vec2(x0, heroY), vec2(x0 + w, heroY + heroH), t.accent, 2, 1.3)
    ui.drawRectFilled(vec2(x0, heroY), vec2(x0 + w, heroY + 2.5), stGlow, 0)
    ENGINE.pushFontStyle("main")
    ui.setCursor(vec2(x0 + 10, heroY + 7))
    ui.textColored("FN-01 // GAMEPLAY — LIVE TIMING & LEADERBOARDS", hHov and stGlow or t.titleText)
    ENGINE.popFontStyle()
    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(x0 + w - ui.measureText("[ACTIVE]").x - 10, heroY + 10))
    ui.textColored("[ACTIVE]", stGlow)
    ENGINE.popFontStyle()
    if hHov and ui.mouseClicked(ui.MouseButton.Left) then onSelect("hud") end

    -- Rows 2 & 3 (2-Column Co-Driver Roadbook Priority Order: Track Info, Social, App Loader, Options)
    local subCards = {
      { code = "FN-04", title = "TRACK INFO",  note = "ROADBOOK & WX", target = "track" },
      { code = "FN-02", title = "SOCIAL",      note = "CREW & LICENSE", target = "social" },
      { code = "FN-03", title = "APP LOADER",  note = "AUX TRAINERS",   target = "apps" },
      { code = "FN-05", title = "OPTIONS",     note = "UNIT CONFIG",    target = "options" }
    }
    local gTop = heroY + heroH + 6
    local colW = math.floor((w - 8) / 2)
    local cellH = math.max(36, math.floor((h - (gTop - y0) - 58) / 2))
    for i, sc in ipairs(subCards) do
      local cx = x0 + ((i - 1) % 2) * (colW + 8)
      local cy = gTop + math.floor((i - 1) / 2) * (cellH + 6)
      local hov = UI.isHovered(cx, cy, colW, cellH)
      ui.drawRectFilled(vec2(cx, cy), vec2(cx + colW, cy + cellH), hov and t.btnHover or t.cardBg, 2)
      ui.drawRect(vec2(cx, cy), vec2(cx + colW, cy + cellH), hov and stGlow or t.btnBorder, 2, hov and 1.2 or 1.0)
      ui.drawRectFilled(vec2(cx + 2, cy + 1), vec2(cx + colW - 2, cy + 3), hov and stGlow or t.accent, 0)
      ENGINE.pushFontStyle("main")
      ui.setCursor(vec2(cx + 8, cy + 6))
      ui.textColored(sc.code .. " // " .. sc.title, hov and stGlow or t.titleText)
      ENGINE.popFontStyle()
      ENGINE.pushFontStyle("small")
      ui.setCursor(vec2(cx + 8, cy + 23))
      ui.textColored(sc.note, t.accent)
      ENGINE.popFontStyle()
      if hov and ui.mouseClicked(ui.MouseButton.Left) then onSelect(sc.target) end
    end

    -- Row 4 (Full-Width Co-Driver Manual Strip): FN-06 HELP
    local helpY = gTop + (cellH + 6) * 2
    local helpHov = UI.isHovered(x0, helpY, w, 24)
    ui.drawRectFilled(vec2(x0, helpY), vec2(x0 + w, helpY + 24), helpHov and t.btnHover or t.cardBg, 2)
    ui.drawRect(vec2(x0, helpY), vec2(x0 + w, helpY + 24), helpHov and stGlow or t.btnBorder, 2, 1.0)
    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(x0 + 8, helpY + 5))
    ui.textColored("FN-06 // CO-DRIVER PACE-NOTE & TIMING CHEAT SHEET (HELP)", helpHov and stGlow or t.textPrimary)
    ENGINE.popFontStyle()
    if helpHov and ui.mouseClicked(ui.MouseButton.Left) then onSelect("help") end

    local bY = y0 + h - 22
    local qW = math.floor((w - 12) / 3)
    if UI.drawBtn(vec2(x0, bY), vec2(qW, 20), "Reset to Pits", false, "small") then
      pcall(function() if ac.tryToTeleportToPits then ac.tryToTeleportToPits() end end)
      UI.navigateToPage("hud")
    end
    if UI.drawBtn(vec2(x0 + qW + 6, bY), vec2(qW, 20), "Open Mobile", false, "small") then
      if ac.broadcastSharedEvent then ac.broadcastSharedEvent("race.mobile.toggle", {}) end
    end
    if UI.drawBtn(vec2(x0 + (qW + 6) * 2, bY), vec2(w - (qW + 6) * 2, 20), "Hide HUD (Alt+L)", false, "small") then
      STATE.hudVisible = false
    end
  end,
  appLoaderPage = function(pos, sz, registry, t)
    local x0, y0, w, h = pos.x, pos.y, sz.x, sz.y
    local stGlow = rgbm(1.00, 0.78, 0.30, 1.0)
    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(x0 + 4, y0 + 4))
    ui.textColored("STACK ST8100 // AUXILIARY RALLY FUNCTIONS", stGlow)
    ENGINE.popFontStyle()

    local curY = y0 + 22
    for idx, app in ipairs(registry) do
      local itemH = 44
      local hov = UI.isHovered(x0, curY, w, itemH)
      ui.drawRectFilled(vec2(x0, curY), vec2(x0 + w, curY + itemH), hov and t.btnHover or t.cardBg, 2)
      ui.drawRect(vec2(x0, curY), vec2(x0 + w, curY + itemH), hov and stGlow or t.btnBorder, 2, 1.0)
      ui.drawRectFilled(vec2(x0 + 2, curY + 1), vec2(x0 + w - 2, curY + 3.5), hov and stGlow or t.accent, 0)

      ENGINE.pushFontStyle("small")
      ui.setCursor(vec2(x0 + 10, curY + 6))
      ui.textColored("AUX-0" .. idx .. " // " .. app.title, t.titleText)
      ui.setCursor(vec2(x0 + 10, curY + 23))
      ui.textColored(app.desc, t.textMuted)
      local isBuiltin = (app.kind == "builtin")
      local isOpen = APPS.appLoaderState.winOpen and ((isBuiltin and APPS.appLoaderState.activeBuiltin == app.id) or (not isBuiltin and STATE.activeAppletId == app.module))
      if UI.drawBtn(vec2(x0 + w - 74, curY + 10), vec2(66, 24), isOpen and "ACTIVE" or "ENGAGE", isOpen, "small") then
        APPS.openAppPopout(app)
      end
      ENGINE.popFontStyle()
      curY = curY + itemH + 6
    end

    return (curY - y0)
  end,
  helpBanner = function(sx, sy, sw, hInfo, t)
    local h, stGlow = 122, rgbm(1.00, 0.78, 0.30, 1.0)
    ui.drawRectFilled(vec2(sx, sy), vec2(sx + sw, sy + h), t.cardBg, 2)
    ui.drawRect(vec2(sx, sy), vec2(sx + sw, sy + h), t.winBorder, 2, 1.2)
    ui.drawRectFilled(vec2(sx, sy), vec2(sx + sw, sy + 3), t.accent, 0)

    -- 4 Sequential Shift-Lamp Bulbs in Header
    local lamps = { rgbm(0.32, 0.96, 0.44, 1.0), t.accent, t.accent, rgbm(1.0, 0.22, 0.16, 1.0) }
    for l = 1, 4 do
      ui.drawCircleFilled(vec2(sx + sw - 64 + (l - 1) * 14, sy + 16), 4.0, lamps[l], 10)
    end
    ENGINE.pushFontStyle("title")
    ui.setCursor(vec2(sx + 12, sy + 7)); ui.textColored("STACK ST8100 // WRC RALLY TRIP & DASH SYSTEM", stGlow)
    ENGINE.popFontStyle()

    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(sx + 12, sy + 32)); ui.textColored("UNIT ROM:   v4.12-ST8  •  Powered by [RACE] Engine  [" .. tostring(STATE.mode or "STAGE") .. "]", t.accent)
    ui.setCursor(vec2(sx + 12, sy + 49)); ui.textColored("ABOUT UNIT: British motorsport trip computer for driver & navigator.", t.textPrimary)
    ui.setCursor(vec2(sx + 12, sy + 66)); ui.textColored("TRIP SUITE: 4 shift lamps, live pace delta, avg speed & 9-gate bar.", t.textMuted)

    -- Bottom 9-Gate Rally Stage Spline Calibration Strip
    local barY, barW = sy + h - 22, sw - 24
    ui.drawRectFilled(vec2(sx + 12, barY), vec2(sx + 12 + barW, barY + 6), rgbm(0.28, 0.12, 0.02, 0.85), 1)
    ui.drawRectFilled(vec2(sx + 12, barY), vec2(sx + 12 + math.floor(barW * 0.65), barY + 6), t.accent, 1)
    for g = 1, 9 do
      local gx = sx + 12 + math.floor(barW * (g / 10))
      ui.drawLine(vec2(gx, barY - 2), vec2(gx, barY + 8), stGlow, 1.2)
    end
    ui.setCursor(vec2(sx + 12, barY + 8)); ui.textColored("START GATE", stGlow)
    local finLbl = "FLYING FINISH"
    ui.setCursor(vec2(sx + sw - 12 - ui.measureText(finLbl).x, barY + 8)); ui.textColored(finLbl, t.accent)
    ENGINE.popFontStyle()
    return h
  end,
  quoteStrip = function(pos, sz, quote, t)
    local x0, y0, w, h = pos.x, pos.y, sz.x, sz.y
    local stGlow = rgbm(1.00, 0.78, 0.30, 1.0)
    ui.drawRectFilled(pos, pos + sz, t.cardBg, 2)
    ui.drawRect(pos, pos + sz, t.btnBorder, 2, 1.0)
    ui.drawRectFilled(vec2(x0 + 2, y0 + 1), vec2(x0 + w - 2, y0 + 3), t.accent, 0)
    ENGINE.pushFontStyle("small")
    local rawQ = quote
    local disp = "NOTE // \"" .. rawQ .. "\""
    while #rawQ > 1 and ui.measureText(disp).x > (w - 18) do
      rawQ = string.sub(rawQ, 1, #rawQ - 1)
      disp = "NOTE // \"" .. rawQ .. "...\""
    end
    ui.setCursor(vec2(x0 + 9, y0 + math.max(3, math.floor((h - ui.measureText("Ag").y) * 0.5))))
    ui.textColored(disp, stGlow)
    ENGINE.popFontStyle()
  end
}



-- Helper: Famous PS2 BIOS 7-Orb Dancing Luminous Light Ring with Fading Trails
function UI.drawPs2BiosOrbs(cx, cy, rx, ry, nowT, alphaScale)
  local aScale = alphaScale or 1.0
  local orbCount = 7
  local trailSteps = 14
  for o = 1, orbCount do
    local phase0 = (o - 1) * ((math.pi * 2) / orbCount)
    for tr = trailSteps, 0, -1 do
      local tBack = nowT - tr * 0.042
      local ang = tBack * 1.45 + phase0
      local wobbleX = math.sin(tBack * 2.1 + phase0 * 2.0) * (rx * 0.22)
      local wobbleY = math.cos(tBack * 1.7 - phase0) * (ry * 0.26)
      local ox = cx + math.cos(ang) * rx + wobbleX
      local oy = cy + math.sin(ang * 1.15) * ry + wobbleY
      local frac = 1.0 - (tr / (trailSteps + 1))
      local rad = (tr == 0) and 4.2 or (1.2 + frac * 2.4)
      local glowA = ((tr == 0) and 0.95 or (frac * frac * 0.48)) * aScale
      ui.drawCircleFilled(vec2(ox, oy), rad + 2.5, rgbm(0.16, 0.52, 1.00, glowA * 0.35), 12)
      ui.drawCircleFilled(vec2(ox, oy), rad, (tr == 0) and rgbm(0.84, 0.96, 1.00, glowA) or rgbm(0.28, 0.72, 1.00, glowA), 12)
    end
  end
end

-- Sony PS2 BIOS (sony) Deep Abyssal Midnight + Emotion Engine (EE) Futuristic Suite
function UI.drawPs2CrystalPod(x0, y0, stripH, podW, cC)
  local hitDepth = (cC and cC.collisionDepth) and ((cC.collisionDepth + 0) > 0.002) or false
  local hardImpact = (cC and cC.acceleration) and (((cC.acceleration.z or 0) + 0) < -2.4) or false
  if hitDepth or hardImpact then animState.sonyCrashUntil = (STATE.timer or 0) + 0.65 end

  local shockFrac = math.min(1.0, math.max(0, (animState.sonyCrashUntil or 0) - (STATE.timer or 0)) / 0.65)
  local shakeX = (shockFrac > 0) and (math.sin((STATE.timer or 0) * 78.0) * 4.5 * shockFrac) or 0
  local shakeY = (shockFrac > 0) and (math.cos((STATE.timer or 0) * 63.0) * 3.5 * shockFrac) or 0
  local redFlash = (shockFrac > 0.45) and ((shockFrac - 0.45) / 0.55) or 0

  local podPos, podEnd = vec2(x0 + 5, y0 + 5), vec2(x0 + podW, y0 + stripH - 5)
  local podBorder = (redFlash > 0) and rgbm(0.98, 0.18, 0.26, 0.85) or rgbm(0.26, 0.68, 1.00, 0.62)
  ui.drawRectFilled(podPos, podEnd, (redFlash > 0) and rgbm(0.12 * redFlash, 0.01, 0.03, 0.96) or rgbm(0.006, 0.012, 0.042, 0.96), 2)
  ui.drawRect(podPos, podEnd, podBorder, 2, 1.0)
  ui.drawLine(vec2(podEnd.x - 10, podPos.y), vec2(podEnd.x, podPos.y + 10), podBorder, 1.0)

  local spinT, breath = (STATE.timer or 0) * 0.85, 0.5 + 0.5 * math.sin((STATE.timer or 0) * 1.05)
  local isLive, lightsOn = (telRec.active and true or false), ((cC and cC.headlightsActive) and true or false)
  local ax, ay, az = 0.38 + math.sin(spinT * 0.45) * 0.18 + shakeY * 0.08, spinT * 1.15 + shakeX * 0.08, 0.22 + shakeX * 0.05
  local cx3, sx3, cy3, sy3, cz3, sz3 = math.cos(ax), math.sin(ax), math.cos(ay), math.sin(ay), math.cos(az), math.sin(az)

  local pCx = podPos.x + (podEnd.x - podPos.x) * 0.5 + shakeX
  local pCy = podPos.y + (podEnd.y - podPos.y) * 0.5 + shakeY - ((redFlash > 0) and 4 or 0)
  local scaleR = math.min(podEnd.x - podPos.x, podEnd.y - podPos.y) * ((redFlash > 0) and 0.29 or 0.34)

  local haloAlpha = (0.10 + breath * 0.07) + (isLive and 0.08 or 0) + (lightsOn and 0.14 or 0)
  ui.drawCircleFilled(vec2(pCx, pCy), scaleR * (lightsOn and 1.38 or 1.18),
    (redFlash > 0) and rgbm(0.95, 0.18, 0.24, 0.28 * redFlash) or (lightsOn and rgbm(0.42, 0.84, 1.00, haloAlpha) or rgbm(0.12, 0.42, 0.96, haloAlpha)), 18)
  if lightsOn and redFlash <= 0 then
    ui.drawCircleFilled(vec2(pCx, pCy), scaleR * 0.72, rgbm(0.78, 0.95, 1.00, 0.16 + breath * 0.06), 14)
  end

  for orb = 1, 3 do
    local oAng = spinT * 1.4 + (orb - 1) * ((math.pi * 2) / 3)
    if math.sin(oAng) < 0 then
      ui.drawCircleFilled(vec2(pCx + math.cos(oAng) * (scaleR * 1.32), pCy + math.sin(oAng) * (scaleR * 0.42)), 2.2, rgbm(0.28, 0.72, 1.00, 0.45), 10)
    end
  end

  local proj = {}
  for idx, v in ipairs({ { 0, -1.25, 0 }, { 0, 1.25, 0 }, { 0.95, 0, 0 }, { 0, 0, 0.95 }, { -0.95, 0, 0 }, { 0, 0, -0.95 } }) do
    local y1, z1 = v[2] * cx3 - v[3] * sx3, v[2] * sx3 + v[3] * cx3
    local x2, z2 = v[1] * cy3 + z1 * sy3, -v[1] * sy3 + z1 * cy3
    local x3, y3 = x2 * cz3 - y1 * sz3, x2 * sz3 + y1 * cz3
    local persp = 3.0 / (3.0 - z2)
    proj[idx] = { x = pCx + x3 * scaleR * persp, y = pCy + y3 * scaleR * persp, vx = x3, vy = y3, vz = z2 }
  end

  local lightBoost = lightsOn and 0.14 or 0.0
  for _, f in ipairs({ { 1, 4, 3 }, { 1, 3, 6 }, { 1, 6, 5 }, { 1, 5, 4 }, { 2, 3, 4 }, { 2, 6, 3 }, { 2, 5, 6 }, { 2, 4, 5 } }) do
    local p1, p2, p3 = proj[f[1]], proj[f[2]], proj[f[3]]
    if ((p2.x - p1.x) * (p3.y - p1.y) - (p2.y - p1.y) * (p3.x - p1.x)) > 0 then
      local shade = math.max(0.20, math.min(1.0, (-((p1.vx + p2.vx + p3.vx) / 3) * 0.45 - ((p1.vy + p2.vy + p3.vy) / 3) * 0.65 + ((p1.vz + p2.vz + p3.vz) / 3) * 0.60) * 0.55 + 0.52))
      local fCol = (redFlash > 0) and rgbm(0.65 + shade * 0.35, 0.10 + shade * 0.18, 0.18 + shade * 0.22, 0.90)
        or (isLive and rgbm(0.22 + shade * 0.60 + lightBoost, 0.54 + shade * 0.44 + lightBoost, 0.94 + shade * 0.06, 0.92)
        or rgbm(0.06 + shade * 0.32 + lightBoost, 0.24 + shade * 0.46 + lightBoost, 0.68 + shade * 0.28, 0.84))
      ui.pathClear(); ui.pathLineTo(vec2(p1.x, p1.y)); ui.pathLineTo(vec2(p2.x, p2.y)); ui.pathLineTo(vec2(p3.x, p3.y)); ui.pathFillConvex(fCol)
      local edgeCol = (redFlash > 0) and rgbm(1.00, 0.48, 0.52, 0.85) or rgbm(math.min(1, 0.55 + shade * 0.45 + lightBoost), math.min(1, 0.85 + shade * 0.15 + lightBoost), 1.00, lightsOn and 0.92 or 0.72)
      ui.drawLine(vec2(p1.x, p1.y), vec2(p2.x, p2.y), edgeCol, 1.0); ui.drawLine(vec2(p2.x, p2.y), vec2(p3.x, p3.y), edgeCol, 1.0); ui.drawLine(vec2(p3.x, p3.y), vec2(p1.x, p1.y), edgeCol, 1.0)
    end
  end

  for orb = 1, 3 do
    local oAng = spinT * 1.4 + (orb - 1) * ((math.pi * 2) / 3)
    if math.sin(oAng) >= 0 then
      local ox, oy = math.cos(oAng) * (scaleR * 1.32), math.sin(oAng) * (scaleR * 0.42)
      ui.drawCircleFilled(vec2(pCx + ox, pCy + oy), 4.0, rgbm(0.24, 0.68, 1.00, 0.32), 10)
      ui.drawCircleFilled(vec2(pCx + ox, pCy + oy), 2.3, rgbm(0.88, 0.97, 1.00, 0.95), 10)
    end
  end

  if redFlash > 0.15 then
    ui.pushFont(ui.Font.Small)
    local errTxt = "DISC READ ERR"
    ui.setCursor(vec2(podPos.x + math.max(3, math.floor(((podEnd.x - podPos.x) - ui.measureText(errTxt).x) * 0.5)), podEnd.y - ui.measureText(errTxt).y - 2))
    ui.textColored(errTxt, rgbm(1.00, 0.34, 0.38, math.min(1.0, redFlash * 1.2)))
    ui.popFont()
  end
end

THEME_RENDERERS.sony = {
  meta = {
    ver = "v2.00-EE",
    unitCode = "EE-128",
    tagline = "Powered by [RACE] Engine",
    desc = "Deep blue console menu with 3D spinning crystal (reacts to crashes!), floating orbs & live pace delta."
  },
  hoverRate = 12,
  cascadeRate = 4.0,
  dataLink = function(x, y, h, txOn, rxOn, t)
    local cx = x + 11
    local cy = y + math.floor(h * 0.5)
    local r = math.max(4.4, math.min(5.5, (h - 8) * 0.5))
    local spin = ((STATE.timer or 0) * 4.4) % (math.pi * 2)
    for o = 1, 7 do
      local ang = spin + (o - 1) * ((math.pi * 2) / 7)
      local ox = cx + math.cos(ang) * r
      local oy = cy + math.sin(ang) * r
      local isLead = (o == 1 or o == 4)
      local orbCol = (isLead and txOn and not rxOn) and rgbm(0.62, 0.88, 1.00, 0.95) or rgbm(0.32, 0.78, 1.00, isLead and 0.96 or 0.55)
      ui.drawCircleFilled(vec2(ox, oy), isLead and 2.3 or 1.4, rgbm(0.16, 0.52, 1.00, 0.35), 8)
      ui.drawCircleFilled(vec2(ox, oy), isLead and 1.4 or 0.9, orbCol, 8)
    end
    return 22
  end,
  frame = function(pos, sz, t)
    local x0, y0, x1, y1 = pos.x, pos.y, pos.x + sz.x, pos.y + sz.y
    ui.drawRectFilled(pos, pos + sz, t.winBg, 3)
    -- Subtle PS2 perspective horizon grid lines along bottom edge (no circle artifact)
    local gridTop = y1 - 26
    if gridTop > y0 + 60 then
      ui.drawLine(vec2(x0 + 4, gridTop), vec2(x1 - 4, gridTop), rgbm(0.22, 0.62, 1.00, 0.10), 1.0)
      ui.drawLine(vec2(x0 + 4, y1 - 13), vec2(x1 - 4, y1 - 13), rgbm(0.22, 0.62, 1.00, 0.14), 1.0)
      local cols = 8
      for c = 1, cols - 1 do
        local frac = c / cols
        local tx = x0 + 16 + (sz.x - 32) * frac
        local bx = x0 + 4 + (sz.x - 8) * frac
        ui.drawLine(vec2(tx, gridTop), vec2(bx, y1 - 3), rgbm(0.22, 0.62, 1.00, 0.12), 1.0)
      end
    end
    -- Double-beveled crystal border + glowing top Emotion Engine light bar
    ui.drawRect(pos, pos + sz, t.winBorder, 3, 1.3)
    ui.drawRect(pos + vec2(2, 2), pos + sz - vec2(2, 2), rgbm(0.22, 0.62, 1.00, 0.18), 2, 1.0)
    ui.drawRectFilled(vec2(x0 + 3, y0 + 1), vec2(x1 - 3, y0 + 3), t.accent, 1)
  end,
  header = function(winPos, winSize, hdrH, verEndX, rightLimitX, t)
    local gx = verEndX + 10
    if gx + 108 < rightLimitX then
      local cy = winPos.y + math.floor(hdrH * 0.5)
      local cols = {
        rgbm(0.24, 0.88, 0.64, 1.0), rgbm(0.98, 0.34, 0.36, 1.0),
        rgbm(0.36, 0.64, 1.00, 1.0), rgbm(0.94, 0.46, 0.76, 1.0)
      }
      ui.drawLine(vec2(gx + 4, cy - 4), vec2(gx + 8, cy + 4), cols[1], 1.4)
      ui.drawLine(vec2(gx + 8, cy + 4), vec2(gx, cy + 4), cols[1], 1.4)
      ui.drawLine(vec2(gx, cy + 4), vec2(gx + 4, cy - 4), cols[1], 1.4)
      ui.drawCircle(vec2(gx + 15, cy), 3.8, cols[2], 14, 1.4)
      ui.drawLine(vec2(gx + 22, cy - 3.5), vec2(gx + 29, cy + 3.5), cols[3], 1.5)
      ui.drawLine(vec2(gx + 29, cy - 3.5), vec2(gx + 22, cy + 3.5), cols[3], 1.5)
      ui.drawRect(vec2(gx + 33, cy - 3.5), vec2(gx + 40, cy + 3.5), cols[4], 0.5, 1.4)
      ui.setCursor(vec2(gx + 46, winPos.y + math.max(7, math.floor((hdrH - ui.measureText("Ag").y) * 0.5))))
      ui.textColored("EE-128", t.accent)
    end
  end,
  menuPage = function(pos, sz, sections, onSelect, t)
    local x0, y0, w, h = pos.x, pos.y, sz.x, sz.y
    UI.drawPs2BiosOrbs(x0 + w * 0.24, y0 + h * 0.46, math.min(w * 0.19, 86), math.min(h * 0.30, 56), STATE.timer or 0, 0.95)

    ENGINE.pushFontStyle("small")
    local sH = ui.measureText("Ag").y
    ui.setCursor(vec2(x0 + 10, y0 + 8))
    ui.textColored("BROWSER // " .. ENGINE.getModeLabels().modeBadge, t.accent)
    local secTick = math.floor(STATE.timer or 0)
    if animState.lastClockSec ~= secTick then
      animState.lastClockSec = secTick
      animState.cachedClockStr = os.date and os.date("%H:%M:%S") or "00:00:00"
    end
    local clk = animState.cachedClockStr or "00:00:00"

    ui.setCursor(vec2(x0 + 10, y0 + h - sH - 28))
    ui.textColored("SYSTEM CLOCK  " .. clk, t.textMuted)
    ENGINE.popFontStyle()

    local listX = x0 + math.floor(w * 0.44)
    local listW = w - math.floor(w * 0.44) - 8
    local rowStep = math.max(26, math.floor((h - 46) / #sections))
    for idx, sec in ipairs(sections) do
      local ry = y0 + 10 + (idx - 1) * rowStep
      local rH = rowStep - 4
      local hov = UI.isHovered(listX, ry, listW, rH)
      if hov or sec.primary then
        ui.drawRectFilled(vec2(listX, ry), vec2(listX + listW, ry + rH), hov and rgbm(0.16, 0.46, 0.96, 0.52) or rgbm(0.08, 0.24, 0.58, 0.30), 3)
        ui.drawRect(vec2(listX, ry), vec2(listX + listW, ry + rH), hov and t.accent or t.btnBorder, 3, hov and 1.2 or 0.8)
      end
      if hov then
        ui.pathClear()
        ui.pathLineTo(vec2(listX + 8, ry + rH * 0.5 - 4))
        ui.pathLineTo(vec2(listX + 15, ry + rH * 0.5))
        ui.pathLineTo(vec2(listX + 8, ry + rH * 0.5 + 4))
        ui.pathFillConvex(t.accent)
      end
      ENGINE.pushFontStyle("main")
      local mH = ui.measureText("Ag").y
      ui.setCursor(vec2(listX + 22, ry + math.max(2, math.floor((rH - mH) * 0.5))))
      ui.textColored(sec.title, hov and t.titleText or t.textPrimary)
      ENGINE.popFontStyle()
      if hov and ui.mouseClicked(ui.MouseButton.Left) then
        onSelect(sec.target)
      end
    end

    local botY = y0 + h - 22
    local qW = math.floor((w - 12) / 3)
    if UI.drawBtn(vec2(x0, botY - 2), vec2(qW, 20), "Reset to Pits", false, "small") then
      pcall(function() if ac.tryToTeleportToPits then ac.tryToTeleportToPits() end end)
      UI.navigateToPage("hud")
    end
    if UI.drawBtn(vec2(x0 + qW + 6, botY - 2), vec2(qW, 20), "Open Mobile", false, "small") then
      if ac.broadcastSharedEvent then ac.broadcastSharedEvent("race.mobile.toggle", {}) end
    end
    if UI.drawBtn(vec2(x0 + (qW + 6) * 2, botY - 2), vec2(w - (qW + 6) * 2, 20), "Hide HUD (Alt+L)", false, "small") then
      STATE.hudVisible = false
    end
  end,
  helpBanner = function(sx, sy, sw, hInfo, t)
    local h = 128
    ui.drawRectFilled(vec2(sx, sy), vec2(sx + sw, sy + h), t.cardBg, 3)
    ui.drawRect(vec2(sx, sy), vec2(sx + sw, sy + h), t.winBorder, 3, 1.2)
    ui.drawRectFilled(vec2(sx + 2, sy + 1), vec2(sx + sw - 2, sy + 3.5), t.accent, 1)

    UI.drawPs2BiosOrbs(sx + sw - 68, sy + 66, 48, 32, STATE.timer or 0, 0.95)

    ENGINE.pushFontStyle("title")
    ui.setCursor(vec2(sx + 14, sy + 8)); ui.textColored("PlayStation 2  //  System Information", t.titleText)
    ENGINE.popFontStyle()

    ENGINE.pushFontStyle("small")
    local rows = {
      { k = "Console",        v = "Emotion Engine 128-Bit  (v2.00-EE)" },
      { k = "Engine",         v = "Powered by [RACE] Engine  [" .. tostring(STATE.mode or "STAGE") .. "]" },
      { k = "About System",   v = "2000 console dashboard with live pace delta & paddock grid." },
      { k = "3D Crystal Core",v = "Glows with headlights & flashes red on hard crashes!" },
      { k = "Track / Event",  v = hInfo.trackName .. "  (" .. hInfo.serverName .. ")" }
    }
    for i, r in ipairs(rows) do
      local ry = sy + 32 + (i - 1) * 18
      ui.setCursor(vec2(sx + 16, ry)); ui.textColored(r.k, t.textMuted)
      ui.setCursor(vec2(sx + 132, ry)); ui.textColored(r.v, (i == 1) and t.accent or t.titleText)
    end
    ENGINE.popFontStyle()
    return h
  end,

  launchBar = function(barPos, barSize, smallLineH, t)
    local x0, y0, x1, y1 = barPos.x, barPos.y, barPos.x + barSize.x, barPos.y + barSize.y
    local textY = y0 + math.max(2, math.floor((barSize.y - smallLineH) * 0.5))
    local cC = STATE.getCar()

    local lb = STATE.getLaunchBarState()
    ui.drawRectFilled(barPos, barPos + barSize, t.cardBg, 2)
    ENGINE.pushFontStyle("small")
    if lb.isAlert then
      ui.drawRectFilled(barPos, barPos + barSize, t.desyncBg, 2)
      ui.drawRect(barPos, barPos + barSize, rgbm(1, 0.55, 0.55, 0.85), 2, 1.0)
      ui.setCursor(vec2(x0 + 10, textY))
      ui.textColored(lb.text, rgbm(1, 0.95, 0.95, 1))
    elseif lb.isArmed then
      ui.drawRectFilled(barPos, barPos + barSize, lb.confirmed and t.armedBg or t.syncingBg, 2)
      ui.drawRect(barPos, barPos + barSize, lb.confirmed and t.gainText or t.accent, 2, 1.0)
      ui.setCursor(vec2(x0 + 10, textY))
      ui.textColored(lb.confirmed and "EE LAUNCH GATE: ARMED - GO!" or "MEMCARD SYNC // ARMING...", rgbm(0.95, 1, 0.96, 1))
    elseif lb.isArming then
      ui.drawRectFilled(barPos, vec2(x0 + barSize.x * lb.progress, y1), t.syncingBg, 2)
      ui.drawRect(barPos, barPos + barSize, t.accent, 2, 1.0)
      ui.setCursor(vec2(x0 + 10, textY))
      ui.textColored(string.format("LOCKING OPTICAL GATE... %d%%", math.floor(lb.progress * 100)), rgbm(1, 0.96, 0.88, 1))
    else
      ui.drawRect(barPos, barPos + barSize, t.btnBorder, 2, 1.0)
      ui.setCursor(vec2(x0 + 10, textY))
      ui.textColored(lb.text, lb.isReady and t.accent or t.textMuted)
    end
    ENGINE.popFontStyle()

    ui.drawRectFilled(vec2(x0, y0), vec2(x0 + 3, y1), t.accent, 0)
    local discC = vec2(x1 - 14, y0 + math.floor(barSize.y * 0.5))
    local discR = math.max(6, math.floor(barSize.y * 0.36))
    ui.drawCircle(discC, discR, t.accent, 16, 1.1)
    ui.drawCircle(discC, 2.2, t.titleText, 10, 1.0)
    local spinAng = (STATE.timer or 0) * (telRec.active and 12.0 or 3.5)
    ui.drawLine(discC + vec2(math.cos(spinAng) * 2.5, math.sin(spinAng) * 2.5), discC + vec2(math.cos(spinAng) * (discR - 1), math.sin(spinAng) * (discR - 1)), t.titleText, 1.3)

    local linkPad = NET.isDataLinkActive() and 24 or 0
    local gas, brk = (cC and cC.gas) or 0, (cC and cC.brake) or 0
    local midX = x1 - 66 - linkPad
    ui.drawRectFilled(vec2(midX - 32, y0 + 5), vec2(midX + 32, y1 - 5), t.btnBg, 1)
    ui.drawRectFilled(vec2(midX - math.floor(31 * brk), y0 + 5), vec2(midX, y1 - 5), rgbm(0.98, 0.30, 0.38, 1.0), 0)
    ui.drawRectFilled(vec2(midX + 1, y0 + 5), vec2(midX + 1 + math.floor(31 * gas), y1 - 5), t.accent, 0)
    ui.drawLine(vec2(midX, y0 + 4), vec2(midX, y1 - 4), t.titleText, 1.1)
  end,

  timerStrip = function(stPos, contentW, tSizeMode, t)
    local liveMs = telRec.active and (telRec.runElapsed * 1000) or STATE.lastRunTimeMs
    local stateLbl = telRec.active and "EE-LIVE" or (telRec.finishedRun and "MEM-SAVED" or "STANDBY")
    local stateCol = telRec.active and t.titleText or (telRec.finishedRun and t.accent or t.textMuted)
    local timeStr = STATE.formatLiveTimer(liveMs)

    local timerRole = (tSizeMode == "large") and "huge" or ((tSizeMode == "medium") and "title" or "small")
    ENGINE.pushFontStyle(timerRole)
    local timerTextH = ui.measureText(timeStr).y
    ENGINE.popFontStyle()
    ENGINE.pushFontStyle("small")
    local smallH = ui.measureText("Ag").y
    local badgeW = ui.measureText("[" .. stateLbl .. "]").x
    ENGINE.popFontStyle()

    local strat = STATE.resolveSplitStrategy()
    local topH = math.max(math.ceil(timerTextH) + 10, math.ceil(smallH) + 10)
    local _, _, bH = STATE.getSplitGridLayout(strat.count, math.max(24, math.ceil(smallH * 2) + 6))
    local stripH = topH + ((bH > 0) and (bH + 10) or 4)
    local x0, y0 = stPos.x, stPos.y

    ui.drawRectFilled(stPos, stPos + vec2(contentW, stripH), t.cardBg, 3)
    ui.drawRect(stPos, stPos + vec2(contentW, stripH), t.winBorder, 3, 1.2)
    ui.drawRectFilled(vec2(x0 + 2, y0 + 1), vec2(x0 + contentW - 2, y0 + 3), t.accent, 1)

    local cC = STATE.getCar()
    local podW = math.max(82, stripH + 10)
    UI.drawPs2CrystalPod(x0, y0, stripH, podW, cC)

    local mLbl = ENGINE.getModeLabels()
    local rx0 = x0 + podW + 8
    local rW = contentW - podW - 14
    local sonyTimerTxt = (tSizeMode == "small") and (mLbl.timerTitle .. " // " .. timeStr) or timeStr
    ui.setCursor(vec2(rx0, y0 + 4))
    ENGINE.pushFontStyle(timerRole)
    local sonyTimerW = ui.measureText(sonyTimerTxt).x
    ui.textColored(sonyTimerTxt, stateCol)
    ENGINE.popFontStyle()

    local topMidY = y0 + 5 + math.max(0, math.floor((timerTextH - smallH) * 0.5))
    local penW = telRec.drawLiveCutPenalty(rx0 + 6 + sonyTimerW, topMidY, rx0 + rW - badgeW - 6)
    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(rx0 + rW - badgeW, topMidY))
    ui.textColored("[" .. stateLbl .. "]", telRec.active and t.accent or stateCol)

    local pace = STATE.computeLivePaceDelta()
    local latG = (cC and cC.acceleration) and math.min(1.8, math.abs(cC.acceleration.x or 0)) or 0
    local rpmPct = math.max(0, math.min(100, math.floor((((cC and cC.rpm) or 0) / math.max(1000, (cC and cC.rpmLimiter) or 8000)) * 100 + 0.5)))
    local subTxt = pace.hasLiveDelta and string.format("%+.2fs (%s)", pace.deltaSec, pace.refTag)
      or ((pace.targetMs > 0) and string.format("%s %s", pace.refTag, STATE.formatLiveTimer(pace.targetMs))
      or string.format("EE %d%%  |  %.2fG", rpmPct, latG))
    local subCol = pace.hasLiveDelta and (pace.isAhead and t.gainText or t.gapText) or ((pace.targetMs > 0) and t.accent or t.textMuted)
    local subW = ui.measureText(subTxt).x
    if rx0 + sonyTimerW + penW + subW + 16 < rx0 + rW - badgeW - 8 then
      ui.setCursor(vec2(rx0 + rW - badgeW - subW - 10, topMidY))
      ui.textColored(subTxt, subCol)
    end

    UI.drawSectorGridCells(rx0, y0 + topH + 3, rW, bH, smallH, t, {
      prefix = "S", radius = 2, showBorder = false, lblHitCol = t.titleText
    })
    ENGINE.popFontStyle()
    return stripH
  end,
  telCard = function(pX, y, cW, h, title, lX, t)
    ui.drawRectFilled(vec2(pX, y), vec2(pX + cW, y + h), t.cardBg, 2)
    ui.drawRect(vec2(pX, y), vec2(pX + cW, y + h), t.btnBorder, 2, 1.0)
    ui.drawRectFilled(vec2(pX, y + 2), vec2(pX + 3, y + h - 2), t.accent, 1)
    local cols = { rgbm(0.24, 0.88, 0.64, 1.0), rgbm(0.98, 0.34, 0.36, 1.0), rgbm(0.36, 0.64, 1.00, 1.0), rgbm(0.94, 0.46, 0.76, 1.0) }
    for k = 1, 4 do
      ui.drawCircleFilled(vec2(pX + cW - 44 + (k - 1) * 9, y + 9), 2.5, cols[k], 8)
    end
       ui.setCursor(vec2(lX, y + 4))
    ENGINE.pushFontStyle("small")
    ui.textColored(title, t.titleText)
    ENGINE.popFontStyle()
  end,
  socialBg = function(pos, sz, t)
    UI.drawPs2BiosOrbs(pos.x + sz.x * 0.84, pos.y + sz.y * 0.24, 58, 36, STATE.timer or 0, 0.42)
  end,
  appLoaderPage = function(pos, sz, registry, t)
    local x0, y0, w, h = pos.x, pos.y, sz.x, sz.y
    UI.drawPs2BiosOrbs(x0 + w * 0.24, y0 + h * 0.46, math.min(w * 0.19, 86), math.min(h * 0.30, 56), STATE.timer or 0, 0.95)
    ENGINE.pushFontStyle("small")
    local sH = ui.measureText("Ag").y
    ui.setCursor(vec2(x0 + 10, y0 + 8))
    ui.textColored("BROWSER // UTILITY DISC", t.accent)
    ui.setCursor(vec2(x0 + 10, y0 + h - sH - 28))
    ui.textColored(tostring(#registry) .. " MODULES REGISTERED", t.textMuted)
    ENGINE.popFontStyle()

    local listX = x0 + math.floor(w * 0.42)
    local listW = w - math.floor(w * 0.42) - 8
    local rowStep = math.max(28, math.floor((h - 46) / #registry))
    for idx, app in ipairs(registry) do
      local ry = y0 + 10 + (idx - 1) * rowStep
      local rH = rowStep - 4
      local hov = UI.isHovered(listX, ry, listW, rH)
      if hov then
        ui.drawRectFilled(vec2(listX, ry), vec2(listX + listW, ry + rH), rgbm(0.16, 0.46, 0.96, 0.52), 3)
        ui.drawRect(vec2(listX, ry), vec2(listX + listW, ry + rH), t.accent, 3, 1.2)
        ui.pathClear()
        ui.pathLineTo(vec2(listX + 8, ry + rH * 0.5 - 4))
        ui.pathLineTo(vec2(listX + 15, ry + rH * 0.5))
        ui.pathLineTo(vec2(listX + 8, ry + rH * 0.5 + 4))
        ui.pathFillConvex(t.accent)
      end
      ENGINE.pushFontStyle("main")
      local mH = ui.measureText("Ag").y
      ui.setCursor(vec2(listX + 22, ry + math.max(2, math.floor((rH - mH) * 0.5))))
      ui.textColored(app.title, hov and t.titleText or t.textPrimary)
      ENGINE.popFontStyle()
      if hov and ui.mouseClicked(ui.MouseButton.Left) then
        APPS.openAppPopout(app)
      end
    end

    local listEnd = y0 + 10 + (#registry * rowStep)
    return math.max(listEnd - y0, h - 38)
  end,
  optionsBounds = function(wPos, wSz, vTop, vBot, vH, t)
    local x0, y0, w = wPos.x + 12, vTop + 2, wSz.x - 24
    local sideW = math.floor(w * 0.30)
    UI.drawPs2BiosOrbs(x0 + sideW * 0.48, y0 + vH * 0.52, math.min(sideW * 0.42, 54), math.min(vH * 0.26, 44), STATE.timer or 0, 0.85)
    ENGINE.pushFontStyle("title")
    ui.setCursor(vec2(x0 + 4, y0 + 6))
    ui.textColored("System", t.titleText)
    ui.setCursor(vec2(x0 + 4, y0 + 26))
    ui.textColored("Config", t.accent)
    ENGINE.popFontStyle()
    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(x0 + 4, y0 + vH - 22))
    ui.textColored("Powered by [RACE] Engine", t.accent)
    ENGINE.popFontStyle()
    return { x = x0 + sideW + 6, y = y0, w = w - sideW - 6 }
  end,
  optionsCard = function(cx, cy, cw, ch, t)
    ui.drawRectFilled(vec2(cx, cy), vec2(cx + cw, cy + ch), t.cardBg, 3)
    ui.drawRect(vec2(cx, cy), vec2(cx + cw, cy + ch), t.winBorder, 3, 1.0)
    ui.drawRectFilled(vec2(cx + 2, cy + 1), vec2(cx + cw - 2, cy + 3), t.accent, 1)
  end,
  quoteStrip = function(pos, sz, quote, t)
    local x0, y0, w, h = pos.x, pos.y, sz.x, sz.y
    local bubH = h - 4
    local tailX = x0 + 26
    ui.drawRectFilled(vec2(x0, y0), vec2(x0 + w, y0 + bubH), rgbm(0.05, 0.16, 0.42, 0.92), 4)
    ui.drawRect(vec2(x0, y0), vec2(x0 + w, y0 + bubH), t.accent, 4, 1.1)
    ui.pathClear()
    ui.pathLineTo(vec2(tailX - 5, y0 + bubH - 0.5))
    ui.pathLineTo(vec2(tailX + 5, y0 + bubH - 0.5))
    ui.pathLineTo(vec2(tailX, y0 + h + 1))
    ui.pathFillConvex(rgbm(0.05, 0.16, 0.42, 0.95))
    ui.drawLine(vec2(tailX - 5, y0 + bubH), vec2(tailX, y0 + h + 1), t.accent, 1.1)
    ui.drawLine(vec2(tailX + 5, y0 + bubH), vec2(tailX, y0 + h + 1), t.accent, 1.1)
    ENGINE.pushFontStyle("small")
    local rawQ = quote
    local disp = "\"" .. rawQ .. "\""
    while #rawQ > 1 and ui.measureText(disp).x > (w - 18) do
      rawQ = string.sub(rawQ, 1, #rawQ - 1)
      disp = "\"" .. rawQ .. "...\""
    end
    ui.setCursor(vec2(x0 + 10, y0 + math.max(1, math.floor((bubH - ui.measureText("Ag").y) * 0.5))))
    ui.textColored(disp, t.titleText)
    ENGINE.popFontStyle()
  end
}

function ENGINE.drawCornerSignature(winPos, winSize, t)
  ui.pushFont(ui.Font.Small)
  local sigTxt = "DBWorks"
  local sigM = ui.measureText(sigTxt)
  local sx = winPos.x + winSize.x - sigM.x - 18
  local sy = winPos.y + winSize.y - sigM.y - 2
  ui.setCursor(vec2(sx, sy))
  ui.textColored(sigTxt, rgbm(t.textMuted.r, t.textMuted.g, t.textMuted.b, 0.28))

  local hov = UI.isHovered(sx - 2, sy - 1, sigM.x + 4, sigM.y + 2)
  local dt = (ac.getDeltaT and ac.getDeltaT()) or 0.016
  local sp = animState.sigShine or 0
  if hov then
    sp = math.min(1.0, sp + dt * 2.2)
  else
    sp = math.max(0.0, sp - dt * 3.0)
  end
  animState.sigShine = sp

  if sp > 0.01 and sp < 0.99 then
    local shineW = 14
    local beamX = (sx - shineW) + (sigM.x + shineW * 2) * sp
    local fade = math.sin(sp * math.pi)
    ui.pushClipRect(vec2(math.max(sx, beamX), sy), vec2(math.min(sx + sigM.x, beamX + shineW), sy + sigM.y), true)
    ui.setCursor(vec2(sx, sy))
    ui.textColored(sigTxt, rgbm(
      math.min(1.0, t.titleText.r * 0.75 + t.accent.r * 0.25),
      math.min(1.0, t.titleText.g * 0.75 + t.accent.g * 0.25),
      math.min(1.0, t.titleText.b * 0.75 + t.accent.b * 0.25),
      0.92 * fade
    ))
    ui.popClipRect()
  end
  ui.popFont()
end

ENGINE.BOOT_RENDERERS = {}

function ENGINE.BOOT_RENDERERS.alpine(winPos, winSize, t, p, alpha, ix, iy, iw, ih, cxMid, cyMid, bootBrand)

    local alpBlue = rgbm(0.16, 0.76, 1.00, alpha)
    local alpDeep = rgbm(0.05, 0.24, 0.46, alpha * 0.70)
    local alpWht  = rgbm(0.95, 0.98, 1.00, alpha)
    local alpAmb  = rgbm(1.00, 0.62, 0.14, alpha)
    ui.drawRectFilled(vec2(ix, iy), vec2(ix + iw, iy + ih), rgbm(0.01, 0.03, 0.07, 0.95 * alpha), 4)
    ui.drawRect(vec2(ix, iy), vec2(ix + iw, iy + ih), alpDeep, 4, 1.2)
    local deploy = math.min(1, p / 0.40)
    local easeDep = 1.0 - math.pow(1.0 - deploy, 3)
    local slotH = 14
    local scrTop = (iy + ih - slotH) - math.floor((ih - slotH - 6) * easeDep)
    local scrBot = iy + ih - slotH - 2
    if scrBot > scrTop + 8 then
      ui.drawRectFilled(vec2(ix + 6, scrTop), vec2(ix + iw - 6, scrBot), rgbm(0.03, 0.08, 0.16, 0.96 * alpha), 3)
      ui.drawRect(vec2(ix + 6, scrTop), vec2(ix + iw - 6, scrBot), alpBlue, 3, 1.4)
      if p > 0.28 then
        local uiP = math.min(1, (p - 0.28) / 0.36)
        local uiEase = 1.0 - math.pow(1.0 - uiP, 3)
        local uAlpha = alpha * uiEase
        local scrH = scrBot - scrTop
        local useHuge = (scrH >= 96 and iw >= 340)
        ui.pushFont(useHuge and ui.Font.Huge or ui.Font.Title)
        local txtM = ui.measureText("ALPINE")
        local logoH = math.max(18, math.floor(txtM.y * 0.78))
        local stStep = math.max(7, math.floor(logoH * 0.34))
        local stW = math.max(4, math.floor(stStep * 0.62))
        local slant = math.max(5, math.floor(logoH * 0.30))
        local chevSpan = (4 * stStep) + stW + slant + math.max(8, math.floor(logoH * 0.35))
        local bx = cxMid - math.floor((chevSpan + txtM.x) * 0.5)
        local txtY = scrTop + math.max(8, math.floor(scrH * 0.20))
        local barTop = txtY + math.floor((txtM.y - logoH) * 0.5)
        for ch = 0, 4 do
          local sx = bx + ch * stStep
          local c = (ch == 0) and alpAmb or alpBlue
          ui.pathClear()
          ui.pathLineTo(vec2(sx + slant, barTop))
          ui.pathLineTo(vec2(sx + slant + stW, barTop))
          ui.pathLineTo(vec2(sx + stW, barTop + logoH))
          ui.pathLineTo(vec2(sx, barTop + logoH))
          ui.pathFillConvex(rgbm(c.r, c.g, c.b, uAlpha))
        end
        ui.setCursor(vec2(bx + chevSpan, txtY))
        ui.textColored("ALPINE", rgbm(alpWht.r, alpWht.g, alpWht.b, uAlpha))
        ui.popFont()
        ui.pushFont(ui.Font.Monospace)
        local sub = bootBrand .. "  //  CVA-1014R MOBILE MEDIA"
        local subY = txtY + txtM.y + 4
        ui.setCursor(vec2(cxMid - math.floor(ui.measureText(sub).x * 0.5), subY))
        ui.textColored(sub, rgbm(alpBlue.r, alpBlue.g, alpBlue.b, uAlpha))
        ui.popFont()
        local eqTopMax = subY + 18
        local eqAvail = (scrBot - 6) - eqTopMax
        if eqAvail > 8 then
          local eqCols = 24
          local eqW = math.max(3, math.floor((iw - 28 - (eqCols - 1) * 3) / eqCols))
          local eqBase = scrBot - 5
          local maxH = math.min(26, eqAvail)
          for c = 1, eqCols do
            local ex = ix + 14 + (c - 1) * (eqW + 3)
            local b1 = math.abs(math.sin((p * 11.5) + c * 0.48))
            local b2 = math.abs(math.cos((p * 17.0) - c * 0.85))
            local level = math.min(1, (b1 * 0.65 + b2 * 0.45)) * uiEase
            local bh = math.max(2, math.floor(level * maxH))
            local eCol = (level > 0.76) and alpAmb or alpBlue
            ui.drawRectFilled(vec2(ex, eqBase - bh), vec2(ex + eqW, eqBase), rgbm(eCol.r, eCol.g, eCol.b, 0.72 * uAlpha), 0.5)
            if bh > 5 then
              ui.drawRectFilled(vec2(ex, eqBase - bh - 2), vec2(ex + eqW, eqBase - bh - 1), rgbm(alpAmb.r, alpAmb.g, alpAmb.b, 0.85 * uAlpha), 0)
            end
          end
        end
      end
    end
    local dinY = iy + ih - slotH
    ui.drawRectFilled(vec2(ix + 4, dinY), vec2(ix + iw - 4, iy + ih - 3), rgbm(0.02, 0.05, 0.11, alpha), 2)
    local keys = 6
    local kW = math.min(36, math.floor((iw - 24 - (keys - 1) * 6) / keys))
    for k = 1, keys do
      local kx = ix + 12 + (k - 1) * (kW + 6)
      ui.drawRectFilled(vec2(kx, dinY + 3), vec2(kx + kW, dinY + 9), (k == 1) and alpAmb or alpBlue, 1)
    end
end

function ENGINE.BOOT_RENDERERS.motec(winPos, winSize, t, p, alpha, ix, iy, iw, ih, cxMid, cyMid, bootBrand)

    local lcdBg, lcdFg = rgbm(0.05, 0.08, 0.03, 0.96 * alpha), rgbm(0.68, 0.94, 0.24, alpha)
    local lcdMid, lcdDim = rgbm(0.38, 0.58, 0.14, alpha * 0.85), rgbm(0.15, 0.24, 0.07, alpha * 0.65)
    local slmAmb, slmRed = rgbm(1.00, 0.72, 0.14, alpha), rgbm(1.00, 0.24, 0.18, alpha)
    ui.drawRectFilled(vec2(ix, iy), vec2(ix + iw, iy + ih), lcdBg, 2)
    ui.drawRect(vec2(ix, iy), vec2(ix + iw, iy + ih), lcdFg, 2, 1.5)
    local leds, ledW = 10, math.floor((iw - 28 - 45) / 10)
    local litCount = (p < 0.40) and math.floor((p / 0.40) * leds + 0.5) or ((p < 0.68) and (((math.floor((p - 0.40) * 18) % 2) == 0) and leds or 0) or math.max(0, math.floor((1.0 - (p - 0.68) / 0.22) * leds + 0.5)))
    for l = 1, leds do
      local lx = ix + 14 + (l - 1) * (ledW + 5)
      ui.drawRectFilled(vec2(lx, iy + 8), vec2(lx + ledW, iy + 15), (l <= litCount) and ((l >= 8) and slmRed or ((l >= 5) and slmAmb or lcdFg)) or lcdDim, 1.5)
    end
    ui.drawLine(vec2(ix + 10, iy + 20), vec2(ix + iw - 10, iy + 20), lcdMid, 1)
    ui.pushFont(ui.Font.Monospace)
    ui.setCursor(vec2(ix + 14, iy + 24))
    ui.textColored(bootBrand .. "  [MoTeC ADL]", lcdFg)
    local pgTxt = (p < 0.72) and "CAL: ZEROING" or "PAGE 1: STAGE"
    ui.setCursor(vec2(ix + iw - ui.measureText(pgTxt).x - 14, iy + 24))
    ui.textColored(pgTxt, (p < 0.72) and slmAmb or lcdFg)
    ui.setCursor(vec2(ix + 14, iy + 40))
    ui.textColored(string.format("SRAM 0x%04X  |  CAN 1MBPS: %s", math.min(0x7FFF, math.floor(p * 1.4 * 0x7FFF)), (p > 0.35) and "LOCKED" or "SYNC.."), lcdMid)
    local calSweep = (p < 0.58) and math.sin((p / 0.58) * math.pi) or 0
    local chs = {
      { lbl = "RPM", val = string.format("%4d", math.floor(calSweep * 8500)), pct = calSweep },
      { lbl = "TPS", val = string.format("%3d%%", math.floor(calSweep * 100)), pct = calSweep * 0.92 },
      { lbl = "MAP", val = string.format("%.2fb", calSweep * 2.40), pct = calSweep * 0.85 },
      { lbl = "SPD", val = string.format("%3d", math.floor(calSweep * 220)), pct = calSweep * 0.78 }
    }
    local rowStep = math.floor(math.max(24, (iy + ih - 32) - (iy + 58)) / #chs)
    local barH = math.max(6, math.min(14, rowStep - 4))
    for i, ch in ipairs(chs) do
      local ry = iy + 58 + (i - 1) * rowStep
      if ry + barH <= iy + ih - 30 then
        ui.setCursor(vec2(ix + 14, ry))
        ui.textColored(ch.lbl, lcdMid)
        local bx0, bx1 = ix + 48, ix + iw - 56
        ui.drawRect(vec2(bx0, ry + 1), vec2(bx1, ry + barH), lcdDim, 1, 1)
        ui.drawRectFilled(vec2(bx0 + 2, ry + 3), vec2(bx0 + 2 + math.floor(math.max(30, bx1 - bx0 - 4) * ch.pct), ry + barH - 2), lcdFg, 0.5)
        ui.setCursor(vec2(bx1 + 6, ry))
        ui.textColored(ch.val, lcdFg)
      end
    end
    local fKeys = { "F1:STAGE", "F2:SPLIT", "F3:DIAG", "F4:LOG" }
    local fkY, fkW = iy + ih - 24, math.floor((iw - 28 - 18) / 4)
    for k = 1, 4 do
      local fx = ix + 14 + (k - 1) * (fkW + 6)
      local activeK = (k == 1 and p >= 0.72)
      ui.drawRectFilled(vec2(fx, fkY), vec2(fx + fkW, fkY + 14), activeK and lcdFg or lcdDim, 1)
      ui.setCursor(vec2(fx + math.max(3, math.floor((fkW - ui.measureText(fKeys[k]).x) * 0.5)), fkY + 1))
      ui.textColored(fKeys[k], activeK and lcdBg or lcdFg)
    end
    ui.popFont()
end

function ENGINE.BOOT_RENDERERS.hks(winPos, winSize, t, p, alpha, ix, iy, iw, ih, cxMid, cyMid, bootBrand)

    local hksPurp, hksMag = rgbm(0.62, 0.28, 0.98, alpha), rgbm(0.92, 0.18, 0.52, alpha)
    local hksCyn, hksLime, hksDim = rgbm(0.16, 0.90, 0.96, alpha), rgbm(0.74, 0.96, 0.20, alpha), rgbm(0.22, 0.11, 0.38, alpha * 0.65)
    ui.drawRectFilled(vec2(ix, iy), vec2(ix + iw, iy + ih), rgbm(0.04, 0.02, 0.09, 0.95 * alpha), 2)
    ui.drawRect(vec2(ix, iy), vec2(ix + iw, iy + ih), hksPurp, 2, 1.4)
    local segW, livCols = math.floor((iw - 2) / 4), { hksPurp, hksMag, hksCyn, hksLime }
    for s = 1, 4 do
      ui.drawRectFilled(vec2(ix + 1 + (s - 1) * segW, iy + 1), vec2((s == 4) and (ix + iw - 1) or (ix + 1 + s * segW), iy + 5), livCols[s], 0)
    end
    ui.pushFont(ui.Font.Title)
    ui.setCursor(vec2(ix + 14, iy + 10))
    ui.textColored("HKS CAMP", hksPurp)
    ui.popFont()
    ui.pushFont(ui.Font.Monospace)
    ui.setCursor(vec2(ix + 114, iy + 13))
    ui.textColored(bootBrand, rgbm(0.96, 0.96, 1.00, alpha))
    local syncTxt = (p < 0.36) and "NTSC SYNC..." or "VIDEO OSD: ON"
    ui.setCursor(vec2(ix + iw - ui.measureText(syncTxt).x - 14, iy + 13))
    ui.textColored(syncTxt, (p < 0.36) and hksMag or hksCyn)
    local sweep = (p < 0.60) and math.sin((p / 0.60) * math.pi) or 0
    local midH = math.max(36, (iy + ih - 26) - (iy + 36))
    local podR = math.max(24, math.min(math.floor(midH * 0.44), math.floor(iw * 0.16)))
    local podC = vec2(ix + podR + 24, iy + 36 + math.floor(midH * 0.5))
    local a0, aSpan = math.rad(135), math.rad(270)
    for tk = 0, 12 do
      local ang = a0 + aSpan * (tk / 12)
      ui.drawLine(podC + vec2(math.cos(ang) * (podR - 7), math.sin(ang) * (podR - 7)), podC + vec2(math.cos(ang) * podR, math.sin(ang) * podR), ((tk / 12) <= sweep) and ((tk >= 9) and hksMag or hksCyn) or hksDim, 2.0)
    end
    local nAng = a0 + aSpan * sweep
    ui.drawLine(podC, podC + vec2(math.cos(nAng) * (podR - 9), math.sin(nAng) * (podR - 9)), hksMag, 2.2)
    local bVal = string.format("%.2f", sweep * 1.65)
    ui.setCursor(vec2(podC.x - math.floor(ui.measureText(bVal).x * 0.5), podC.y + 4))
    ui.textColored(bVal, hksCyn)
    ui.setCursor(vec2(podC.x - math.floor(ui.measureText("BOOST").x * 0.5), podC.y + 16))
    ui.textColored("BOOST", hksPurp)
    local rx0, rx1 = podC.x + podR + 24, ix + iw - 14
    if rx1 > rx0 + 60 then
      local rBars = { { lbl = "RPM ", pct = sweep, col = hksPurp }, { lbl = "WTR ", pct = sweep * 0.72, col = hksCyn }, { lbl = "OIL ", pct = sweep * 0.80, col = hksLime }, { lbl = "EGT ", pct = sweep * 0.90, col = hksMag } }
      local stepY = math.floor(midH / 4)
      local bH = math.max(5, math.min(12, stepY - 4))
      for i, rb in ipairs(rBars) do
        local by = iy + 36 + (i - 1) * stepY + 2
        ui.setCursor(vec2(rx0, by))
        ui.textColored(rb.lbl, hksCyn)
        local bx, bw = rx0 + 36, math.max(20, rx1 - (rx0 + 36))
        ui.drawRectFilled(vec2(bx, by + 1), vec2(bx + bw, by + bH), hksDim, 1)
        ui.drawRectFilled(vec2(bx, by + 1), vec2(bx + math.floor(bw * rb.pct), by + bH), rb.col, 1)
      end
    end
    ui.setCursor(vec2(ix + 14, iy + ih - 20))
    ui.textColored("F-CON V PRO  |  EVC-IV  |  KNOCK AMP: ONLINE", hksPurp)
    ui.popFont()
end

function ENGINE.BOOT_RENDERERS.defi(winPos, winSize, t, p, alpha, ix, iy, iw, ih, cxMid, cyMid, bootBrand)

    local dWht, dAmb, dDim = rgbm(0.94, 0.95, 0.98, alpha), rgbm(1.00, 0.36, 0.14, alpha), rgbm(0.24, 0.26, 0.30, alpha * 0.75)
    ui.drawRectFilled(vec2(ix, iy), vec2(ix + iw, iy + ih), rgbm(0.015, 0.015, 0.02, 0.96 * alpha), 2)
    ui.drawRect(vec2(ix, iy), vec2(ix + iw, iy + ih), dDim, 2, 1.4)
    ui.pushFont(ui.Font.Monospace)
    ui.setCursor(vec2(ix + 14, iy + 10))
    ui.textColored("DEFI-LINK DISPLAY // " .. bootBrand, dWht)
    local verTag = "ROM v1.98" .. ((math.floor(p * 12) % 2 == 0) and "_" or " ")
    ui.setCursor(vec2(ix + iw - ui.measureText(verTag).x - 14, iy + 10))
    ui.textColored(verTag, dAmb)
    local blocks = math.max(12, math.floor((iw - 28) / 10))
    local bW, scanHead = math.floor((iw - 28 - (blocks - 1) * 2) / blocks), math.floor(math.min(1, p * 1.35) * blocks)
    for b = 1, blocks do
      local bx, active = ix + 14 + (b - 1) * (bW + 2), b <= scanHead
      ui.drawRectFilled(vec2(bx, iy + 30), vec2(bx + bW, iy + 40), (active and b > math.floor(blocks * 0.78)) and dAmb or (active and dWht or dDim), 0)
    end
    local nodes = { { id = "01:BOOST", unit = "kPa", t = 0.12 }, { id = "02:OIL.P", unit = "kPa", t = 0.24 }, { id = "03:OIL.T", unit = "deg", t = 0.36 }, { id = "04:WTR.T", unit = "deg", t = 0.48 }, { id = "05:FUEL ", unit = "kPa", t = 0.60 }, { id = "06:EXH.T", unit = "deg", t = 0.72 } }
    local rowH, halfW = math.max(14, math.floor(math.max(36, (iy + ih - 28) - (iy + 50)) / 3)), math.floor((iw - 36) / 2)
    for idx, nd in ipairs(nodes) do
      local nx, ny = ix + 14 + ((idx - 1) % 2) * (halfW + 8), iy + 50 + math.floor((idx - 1) / 2) * rowH
      if ny + 12 <= iy + ih - 26 then
        local linked = p >= nd.t
        ui.drawRect(vec2(nx, ny), vec2(nx + halfW, ny + math.min(18, rowH - 3)), linked and dDim or rgbm(0.12, 0.13, 0.15, alpha), 1, 1)
        ui.setCursor(vec2(nx + 6, ny + 2))
        ui.textColored(nd.id .. " [" .. nd.unit .. "]", linked and dWht or dDim)
        local st = linked and "LINK" or "----"
        ui.setCursor(vec2(nx + halfW - ui.measureText(st).x - 6, ny + 2))
        ui.textColored(st, linked and dAmb or dDim)
      end
    end
    ui.setCursor(vec2(ix + 14, iy + ih - 20))
    ui.textColored((p > 0.76 and p < 0.90) and ">> LINK BUS: ALL 6 SENSORS ONLINE <<" or "DEFI-LINK BUS // DAISY-CHAIN SELF-TEST", (p > 0.76 and p < 0.90) and dAmb or dDim)
    ui.popFont()
end

function ENGINE.BOOT_RENDERERS.apexi(winPos, winSize, t, p, alpha, ix, iy, iw, ih, cxMid, cyMid, bootBrand)

    local apxRed, apxGlow, apxBright, apxDim = rgbm(0.94, 0.18, 0.24, alpha), rgbm(1.00, 0.36, 0.40, alpha), rgbm(0.96, 0.96, 0.98, alpha), rgbm(0.32, 0.22, 0.25, alpha * 0.75)
    ui.drawRectFilled(vec2(ix, iy), vec2(ix + iw, iy + ih), rgbm(0.04, 0.03, 0.04, 0.95 * alpha), 3)
    ui.drawRect(vec2(ix, iy), vec2(ix + iw, iy + ih), apxRed, 3, 1.4)
    local lx, ly = ix + 14, iy + 9
    ui.drawLine(vec2(lx, ly + 16), vec2(lx + 9, ly + 1), apxBright, 2.2)
    ui.drawLine(vec2(lx + 9, ly + 1), vec2(lx + 15, ly + 16), apxBright, 2.2)
    ui.drawLine(vec2(lx - 2, ly + 11), vec2(lx + 19, ly + 8), apxRed, 2.0)
    ui.drawLine(vec2(lx + 18, ly + 1), vec2(lx + 16, ly + 5), apxRed, 2.0)
    ui.pushFont(ui.Font.Title)
    ui.setCursor(vec2(lx + 21, iy + 7))
    ui.textColored("PEXi", apxBright)
    ui.popFont()
    ui.pushFont(ui.Font.Monospace)
    ui.setCursor(vec2(ix + 96, iy + 11))
    ui.textColored(bootBrand .. " // RSM-GP", apxGlow)
    local gMode = (p < 0.65) and "G-SENSOR CAL" or "0-100m READY"
    ui.setCursor(vec2(ix + iw - ui.measureText(gMode).x - 14, iy + 11))
    ui.textColored(gMode, (p < 0.65) and apxRed or apxBright)
    local midH = math.max(40, (iy + ih - 32) - (iy + 34))
    local gR = math.max(24, math.min(math.floor(midH * 0.46), math.floor(iw * 0.17)))
    local gC = vec2(ix + gR + 24, iy + 34 + math.floor(midH * 0.5))
    ui.drawCircle(gC, gR, apxDim, 24, 1.2)
    ui.drawCircle(gC, math.floor(gR * 0.5), apxDim, 20, 1.0)
    ui.drawLine(vec2(gC.x - gR - 4, gC.y), vec2(gC.x + gR + 4, gC.y), apxDim, 1.0)
    ui.drawLine(vec2(gC.x, gC.y - gR - 4), vec2(gC.x, gC.y + gR + 4), apxDim, 1.0)
    local damp = math.max(0, 1.0 - math.pow(math.min(1, p * 1.25), 2))
    local gx, gy = math.sin(p * 11.0) * (gR * 0.72) * damp, math.sin(p * 22.0) * (gR * 0.42) * damp
    ui.drawLine(gC, gC + vec2(gx, gy), apxGlow, 1.5)
    ui.drawCircleFilled(gC + vec2(gx, gy), 4, (damp > 0.25) and apxRed or apxBright, 10)
    local rx0, rx1, sweep = gC.x + gR + 24, ix + iw - 14, (p < 0.62) and math.sin((p / 0.62) * math.pi) or 0
    if rx1 > rx0 + 80 then
      local rows = { { k = "SPD", v = string.format("%03d km/h", math.floor(sweep * 280)) }, { k = "REV", v = string.format("%04d rpm", math.floor(sweep * 8800)) }, { k = "LAT", v = string.format("%.2f G", math.abs(gx / math.max(1, gR)) * 1.5) }, { k = "CUT", v = (p > 0.45) and "LIMITER OFF" or "CHECKING..." } }
      for i, r in ipairs(rows) do
        local ry = iy + 34 + (i - 1) * math.floor(midH / 4) + 2
        ui.setCursor(vec2(rx0, ry))
        ui.textColored(r.k, apxDim)
        ui.setCursor(vec2(rx1 - ui.measureText(r.v).x, ry))
        ui.textColored(r.v, (i == 4 and p > 0.45) and apxGlow or apxBright)
      end
    end
    ui.popFont()
    local bW, litBars = math.max(4, math.floor((iw - 28 - 57) / 20)), math.floor(math.min(1, p * 1.35) * 20)
    for b = 1, 20 do
      local sx, bh = ix + 14 + (b - 1) * (bW + 3), math.max(4, math.floor(math.pow(b / 20, 1.5) * 18))
      ui.drawRectFilled(vec2(sx, iy + ih - 8 - bh), vec2(sx + bW, iy + ih - 8), (b <= litBars) and ((b >= 17) and apxBright or apxRed) or apxDim, 1)
    end
end

function ENGINE.BOOT_RENDERERS.trip(winPos, winSize, t, p, alpha, ix, iy, iw, ih, cxMid, cyMid, bootBrand)

    local stOrg, stGlow, stDim, stRed, stGrn = rgbm(1.00, 0.46, 0.05, alpha), rgbm(1.00, 0.76, 0.28, alpha), rgbm(0.42, 0.18, 0.02, alpha * 0.55), rgbm(1.00, 0.22, 0.16, alpha), rgbm(0.32, 0.96, 0.44, alpha)
    ui.drawRectFilled(vec2(ix, iy), vec2(ix + iw, iy + ih), rgbm(0.05, 0.025, 0.008, 0.95 * alpha), 3)
    ui.drawRect(vec2(ix, iy), vec2(ix + iw, iy + ih), stOrg, 3, 1.4)
    ui.pushFont(ui.Font.Title)
    ui.setCursor(vec2(ix + 14, iy + 8))
    ui.textColored("STACK", stGlow)
    ui.popFont()
    ui.pushFont(ui.Font.Monospace)
    ui.setCursor(vec2(ix + 78, iy + 11))
    ui.textColored(bootBrand .. " // ST8100", stOrg)
    local lamps, litLamps = { stGrn, stOrg, stOrg, stRed }, math.floor(math.min(1, p * 1.4) * 4)
    for l = 1, 4 do
      ui.drawCircleFilled(vec2(ix + iw - 14 - (5 - l) * 16 + 6, iy + 17), 4.5, (l <= litLamps) and lamps[l] or stDim, 12)
    end
    local lcdTop, lcdBot = iy + 34, iy + ih - 12
    local lcdH = math.max(38, lcdBot - lcdTop)
    ui.drawRectFilled(vec2(ix + 12, lcdTop), vec2(ix + iw - 12, lcdBot), rgbm(0.16, 0.065, 0.01, 0.82 * alpha), 2)
    ui.drawRect(vec2(ix + 12, lcdTop), vec2(ix + iw - 12, lcdBot), stOrg, 2, 1.2)
    local cols, rows = math.max(16, math.floor((iw - 32) / 9)), math.max(5, math.floor((lcdH - 8) / 7))
    local cellW, cellH, waveFront = math.floor((iw - 32) / cols), math.floor((lcdH - 8) / rows), p * (cols + 8)
    for r = 1, rows do
      for c = 1, cols do
        local isPulse = (math.abs((c + r * 0.6) - waveFront) < 2.8) and (p < 0.65)
        ui.drawRectFilled(vec2(ix + 16 + (c - 1) * cellW, lcdTop + 4 + (r - 1) * cellH), vec2(ix + 16 + (c - 1) * cellW + math.max(2, cellW - 3), lcdTop + 4 + (r - 1) * cellH + math.max(2, cellH - 3)), isPulse and stGlow or stDim, 0)
      end
    end
    if p > 0.25 then
      local rAlpha = math.min(1, (p - 0.25) / 0.25) * alpha
      local midY = lcdTop + math.floor(lcdH * 0.5)
      local sRow = (p < 0.60) and "OIL 4.8b  |  WTR 86C  |  FUEL OK" or "OIL 4.8b  |  WTR 86C  |  14.2V [OK]"
      ui.setCursor(vec2(cxMid - math.floor(ui.measureText(sRow).x * 0.5), midY - 14))
      ui.textColored(sRow, rgbm(1.00, 0.56, 0.14, rAlpha))
      local mRow = (p < 0.65) and "DOT-MATRIX TEST: PASS" or "STAGE MODE: 00:00.0  [READY]"
      ui.setCursor(vec2(cxMid - math.floor(ui.measureText(mRow).x * 0.5), midY + 4))
      ui.textColored(mRow, rgbm(1.00, 0.88, 0.62, rAlpha))
    end
    ui.popFont()
end

function ENGINE.BOOT_RENDERERS.sony(winPos, winSize, t, p, alpha, ix, iy, iw, ih, cxMid, cyMid, bootBrand)

    ui.pushClipRect(vec2(ix, iy), vec2(ix + iw, iy + ih), true)
    if p < 0.62 then
      -- STAGE 1: Slow Top-Down Hover Over Prominent Crystal Towers With Gentle Camera Twist -> Zoom Fade to Black
      local sp = p / 0.62
      local entryFade = (sp < 0.12) and (sp / 0.12) or 1.0
      -- Late zoom-out/dive acceleration and fade to pure black at sp = 0.78 .. 1.0
      local diveT = math.max(0, (sp - 0.76) / 0.24)
      local diveEase = diveT * diveT * diveT
      local stageFade = entryFade * (1.0 - diveEase)

      ui.drawRectFilled(vec2(ix, iy), vec2(ix + iw, iy + ih), rgbm(0.006, 0.012, 0.042, 0.98 * entryFade), 4)
      ui.drawCircleFilled(vec2(cxMid, cyMid), math.min(iw, ih) * 0.48, rgbm(0.05, 0.22, 0.62, 0.34 * stageFade), 28)

      -- Gentle camera roll/twist angle + slow drift that accelerates into a dive at the end
      local twistAng = -0.22 + sp * 0.42 + diveEase * 0.35
      local cosT, sinT = math.cos(twistAng), math.sin(twistAng)
      local zoomProg = sp * 0.45 + diveEase * 1.45

      for st = 1, 16 do
        local ang = st * 2.39996 + twistAng * 0.6
        local dist = ((st * 17 + zoomProg * 75) % math.max(30, math.floor(math.min(iw, ih) * 0.48)))
        local sx = cxMid + math.cos(ang) * dist
        local sy = cyMid + math.sin(ang) * dist * 0.68
        ui.drawCircleFilled(vec2(sx, sy), 1.4, rgbm(0.55, 0.84, 1.00, 0.48 * stageFade), 6)
      end

      -- Prominent top-down crystal towers arranged in a grid that slowly rotates & zooms in
      local towers = {
        { ox = -0.30, oy = -0.22, sz = 1.45, z0 = 0.32 }, { ox =  0.28, oy = -0.20, sz = 1.38, z0 = 0.38 },
        { ox = -0.32, oy =  0.22, sz = 1.42, z0 = 0.44 }, { ox =  0.30, oy =  0.24, sz = 1.50, z0 = 0.35 },
        { ox = -0.14, oy = -0.26, sz = 1.25, z0 = 0.54 }, { ox =  0.16, oy =  0.25, sz = 1.28, z0 = 0.50 },
        { ox = -0.20, oy =  0.03, sz = 1.22, z0 = 0.62 }, { ox =  0.19, oy = -0.04, sz = 1.24, z0 = 0.58 },
        { ox = -0.07, oy = -0.11, sz = 1.05, z0 = 0.72 }, { ox =  0.08, oy =  0.10, sz = 1.08, z0 = 0.68 },
        { ox = -0.09, oy =  0.13, sz = 1.02, z0 = 0.78 }, { ox =  0.09, oy = -0.12, sz = 1.04, z0 = 0.75 }
      }
      for _, tw in ipairs(towers) do
        local z = (tw.z0 + zoomProg * 0.55) % 1.25
        local persp = 0.32 + math.pow(z, 1.45) * 1.65
        -- Apply camera twist rotation to tower coordinates
        local rx = tw.ox * cosT - tw.oy * sinT
        local ry = tw.ox * sinT + tw.oy * cosT
        local px = cxMid + rx * iw * persp
        local py = cyMid + ry * ih * persp
        local bw = math.max(10, math.floor(32 * tw.sz * persp))
        local bh = math.max(8, math.floor(26 * tw.sz * persp))
        local distAlpha = math.sin(math.min(1, z / 1.22) * math.pi) * stageFade
        if distAlpha > 0.03 then
          local vx = (px - cxMid) * 0.28
          local vy = (py - cyMid) * 0.28
          ui.drawRectFilled(vec2(px - bw * 0.5 - vx, py - bh * 0.5 - vy), vec2(px + bw * 0.5, py + bh * 0.5), rgbm(0.06, 0.24, 0.68, 0.44 * distAlpha), 1)
          ui.drawRectFilled(vec2(px - bw * 0.5, py - bh * 0.5), vec2(px + bw * 0.5, py + bh * 0.5), rgbm(0.24, 0.66, 1.00, 0.62 * distAlpha), 1)
          ui.drawRect(vec2(px - bw * 0.5, py - bh * 0.5), vec2(px + bw * 0.5, py + bh * 0.5), rgbm(0.74, 0.94, 1.00, 0.85 * distAlpha), 1, 1.2)
        end
      end

      ui.pushFont(ui.Font.Small)
      local scTag = "Sony Computer Entertainment"
      ui.setCursor(vec2(cxMid - math.floor(ui.measureText(scTag).x * 0.5), iy + ih - 24))
      ui.textColored(scTag, rgbm(0.66, 0.88, 1.00, 0.88 * stageFade))
      ui.popFont()
    elseif p < 0.71 then
      -- STAGE 2: Pure Black Suspense Hang Between Tower Dive & PS2 Logo Reveal
      ui.drawRectFilled(vec2(ix, iy), vec2(ix + iw, iy + ih), rgbm(0.0, 0.0, 0.0, 1.0), 4)
    else
      -- STAGE 3: Fade-In-From-Distorted-Blur PlayStation 2 Logo on Pure Black -> Smooth Dissolve to HUD
      local bp = (p - 0.71) / 0.29
      local outFade = (bp > 0.78) and (1.0 - ((bp - 0.78) / 0.22)) or 1.0
      local inFade = math.min(1.0, bp / 0.25)
      local bAlpha = inFade * outFade
      local blurAmt = math.pow(math.max(0, 1.0 - math.min(1, bp * 1.75)), 2.2)
      ui.drawRectFilled(vec2(ix, iy), vec2(ix + iw, iy + ih), rgbm(0.0, 0.0, 0.0, 0.98 * outFade), 4)

      local logoTxt = "PlayStation 2"
      local subTxt = bootBrand .. "  //  EMOTION ENGINE"
      ui.pushFont((iw >= 360) and ui.Font.Huge or ui.Font.Title)
      local lM = ui.measureText(logoTxt)
      local lx = cxMid - math.floor(lM.x * 0.5)
      local ly = cyMid - math.floor(lM.y * 0.5) - 6

      local taps = 6
      for k = taps, 1, -1 do
        local spread = blurAmt * (k * 10.5)
        local waveY = math.sin(bp * 28.0 + k * 1.7) * (blurAmt * 4.5)
        local ghostA = (0.14 + (1.0 - blurAmt) * 0.06) * bAlpha
        ui.setCursor(vec2(lx - spread, ly + waveY))
        ui.textColored(logoTxt, rgbm(0.18, 0.62, 1.00, ghostA))
        ui.setCursor(vec2(lx + spread, ly - waveY))
        ui.textColored(logoTxt, rgbm(0.42, 0.86, 1.00, ghostA))
      end

      local sharpA = math.max(0.15, 1.0 - blurAmt * 0.75) * bAlpha
      ui.setCursor(vec2(lx, ly))
      ui.textColored(logoTxt, rgbm(0.95, 0.98, 1.00, sharpA))
      ui.popFont()

      ui.pushFont(ui.Font.Monospace)
      ui.setCursor(vec2(cxMid - math.floor(ui.measureText(subTxt).x * 0.5), ly + lM.y + 8))
      ui.textColored(subTxt, rgbm(0.32, 0.76, 1.00, sharpA * 0.92))
      ui.popFont()
    end
    ui.popClipRect()
end

function ENGINE.BOOT_RENDERERS.modern(winPos, winSize, t, p, alpha, ix, iy, iw, ih, cxMid, cyMid, bootBrand)
    local ease = 1.0 - math.pow(1.0 - math.min(1, p * 1.4), 3)
    local acc, wht, mute = rgbm(t.accent.r, t.accent.g, t.accent.b, alpha), rgbm(t.titleText.r, t.titleText.g, t.titleText.b, alpha), rgbm(t.textMuted.r, t.textMuted.g, t.textMuted.b, alpha)
    ui.drawRectFilled(vec2(ix, iy), vec2(ix + iw, iy + ih), rgbm(0.04, 0.05, 0.07, 0.94 * alpha), 4)
    ui.drawRect(vec2(ix, iy), vec2(ix + iw, iy + ih), rgbm(t.accent.r, t.accent.g, t.accent.b, 0.45 * alpha), 4, 1.2)
    ENGINE.pushFontStyle("title")
    local wL, wR, wBr, wS, lineH = ui.measureText("[").x, ui.measureText("RACE").x, ui.measureText("]").x, ui.measureText(" HUD 2.0").x, ui.measureText("RACE").y
    local startX, titleY, fly = cxMid - math.floor((wL + wR + wBr + wS) * 0.5), cyMid - math.floor(lineH * 0.5) - 10, math.floor((1.0 - ease) * 38)
    ui.setCursor(vec2(startX - fly, titleY))
    ui.textColored("[", acc)
    ui.setCursor(vec2(startX + wL, titleY))
    ui.textColored("RACE", wht)
    ui.setCursor(vec2(startX + wL + wR + fly, titleY))
    ui.textColored("]", acc)
    ui.setCursor(vec2(startX + wL + wR + wBr, titleY))
    ui.textColored(" HUD 2.0", rgbm(wht.r, wht.g, wht.b, alpha * ease))
    ENGINE.popFontStyle()
    local barY, halfW = titleY + lineH + 10, math.floor((iw - 56) * 0.5)
    ui.drawRectFilled(vec2(cxMid - halfW, barY), vec2(cxMid + halfW, barY + 2), rgbm(0.16, 0.19, 0.25, alpha), 1)
    ui.drawRectFilled(vec2(cxMid - math.floor(halfW * ease), barY), vec2(cxMid + math.floor(halfW * ease), barY + 2), acc, 1)
    local litTicks = math.floor(math.min(1, math.max(0, (p - 0.18) * 1.45)) * 9)
    for k = 1, 9 do
      local tx = (cxMid - halfW) + math.floor(((halfW * 2) / 10) * k)
      ui.drawRectFilled(vec2(tx - 2, barY + 6), vec2(tx + 2, barY + 10), (k <= litTicks) and acc or rgbm(0.20, 0.24, 0.30, alpha * 0.7), 1)
    end
    ENGINE.pushFontStyle("small")
    local sub = HUD_VERSION .. "  •  TELEMETRY & TIMING SUITE"
    ui.setCursor(vec2(cxMid - math.floor(ui.measureText(sub).x * 0.5), barY + 16))
    ui.textColored(sub, mute)
    ENGINE.popFontStyle()
end

function ENGINE.drawBootScreen(winPos, winSize, t, bootDur)
  local p = animState.bootTimer / bootDur
  local alpha = (p < 0.16) and (p / 0.16) or ((p > 0.84) and ((1.0 - p) / 0.16) or 1.0)
  alpha = math.max(0, math.min(1, alpha))
  local activeTid = uiStore.themeId or "flagship"
  local linkedStyle = (activeTid == "flagship") and "modern" or activeTid
  local bStyle = animState.previewBootStyle or (ENGINE.isBootLinkedToTheme() and linkedStyle or (uiStore.bootStyle or "modern"))
  local pad = 12
  local ix, iy = winPos.x + pad, winPos.y + pad
  local iw, ih = math.max(120, winSize.x - pad * 2), math.max(90, winSize.y - pad * 2)
  local cxMid = winPos.x + math.floor(winSize.x * 0.5)
  local cyMid = winPos.y + math.floor(winSize.y * 0.5)
  local bootBrand = "[RACE] HUD 2.0"
  local renderer = ENGINE.BOOT_RENDERERS[bStyle] or ENGINE.BOOT_RENDERERS.modern
  renderer(winPos, winSize, t, p, alpha, ix, iy, iw, ih, cxMid, cyMid, bootBrand)




  ui.pushFont(ui.Font.Small)
  local sigTxt = "DBWorks"
  local sigW = ui.measureText(sigTxt).x
  ui.setCursor(vec2(winPos.x + winSize.x - sigW - 18, winPos.y + winSize.y - 20))
  ui.textColored(sigTxt, rgbm(t.textMuted.r, t.textMuted.g, t.textMuted.b, alpha * 0.75))
  ui.popFont()
end

-- === 08B. [RACE] MENU PORTAL, EXTERNAL APPLET LOADER & STANDALONE PAGES =====
UI.MENU_SECTIONS = {
  { id = "gameplay", code = "01", title = "GAMEPLAY",   desc = "Return to [RACE] HUD timing & leaderboards", target = "hud",     primary = true },
  { id = "social",   code = "02", title = "SOCIAL",     desc = "Driver License profile & live paddock feed", target = "social" },
  { id = "apps",     code = "03", title = "APP LOADER", desc = "Infotainment toys, trainers & external Lua", target = "apps" },
  { id = "track",    code = "04", title = "TRACK INFO", desc = "Surface grip, temps, spline & forecast",     target = "track" },
  { id = "options",  code = "05", title = "OPTIONS",    desc = "8 brand themes, scale, fonts & boot FX",     target = "options" },
  { id = "help",     code = "06", title = "HELP",       desc = "About [RACE] HUD, controls & shortcuts",     target = "help" }
}

UI.PAGE_TITLES = {
  hud      = "[RACE] HUD",
  menu     = "[RACE] MENU",
  social   = "[RACE] SOCIAL",
  apps     = "[RACE] APP LOADER",
  track    = "[RACE] TRACK INFO",
  options  = "[RACE] OPTIONS",
  firmware = "[RACE] FIRMWARE",
  help     = "[RACE] HELP"
}

ENGINE.FIRMWARE_META = {
  flagship = { ver = "v2.0.0-RACE", desc = "Flagship multi-discipline [RACE] 2.0 display with live pace delta, 12-bar RPM & 9-sector splits." },
  alpine   = { ver = "v1.01-CVA", desc = "Blue & amber car stereo with music controls, live visualizer, compass & disc carousel." },
  motec    = { ver = "v3.42-ADL", desc = "Green racing logger with 10-LED shift bar, tire temp/fuel readouts & estimated finish time." },
  hks      = { ver = "v1.98-OSD", desc = "Purple & cyan TV display with analog boost/RPM dial, throttle/G bars & TV channel menu." },
  defi     = { ver = "v2.10-BUS", desc = "Black & orange gauge unit with RPM warning light, live gear/speed readout & node menu." },
  apexi    = { ver = "v1.75-RSM", desc = "Red & black performance meter with live G-force target, 0-100 sprint timer & RPM curve." },
  trip     = { ver = "v4.12-ST8", desc = "Bright orange co-driver computer with shift lights, live trip distance & stage progress bar." },
  sony     = { ver = "v2.00-EE",  desc = "Deep blue console menu with 3D spinning crystal (reacts to crashes!), floating orbs & live pace delta." }
}

function UI.closeAllMenus()
  STATE.carDropdownOpen = false
  STATE.groupDropdownOpen = false
  STATE.themeDropdownOpen = false
  STATE.fontDropdownOpen = false
  STATE.bootDropdownOpen = false
  if UI.splitRefMenu then UI.splitRefMenu.open = false end
end

function UI.navigateToPage(pageId)
  STATE.activePage = pageId or "hud"
  STATE.scrollY = 0
  UI.closeAllMenus()
  if STATE.activePage == "social" then
    pfpState.socialLoadTimer = 0
    pfpState.socialStampChecked = false
  end
end

function APPS.loadExternalApplet(moduleName)
  if not moduleName or moduleName == "" then return nil end
  if not APPS.loadedApplets[moduleName] then
    local ok, res = pcall(require, moduleName)
    if ok and type(res) == "table" and type(res.drawUI) == "function" then
      APPS.loadedApplets[moduleName] = { ok = true, mod = res }
    else
      APPS.loadedApplets[moduleName] = { ok = false, err = tostring(res or "Module not found") }
    end
  end
  return APPS.loadedApplets[moduleName]
end

function UI.drawPageChrome(winSize, t)
  ENGINE.drawCornerSignature(STATE.winPos, winSize, t)
  local br = STATE.winPos + winSize
  ui.drawLine(br - vec2(12, 3), br - vec2(3, 12), t.textMuted, 1.5)
  ui.drawLine(br - vec2(7, 3), br - vec2(3, 7), t.textMuted, 1.5)
end

function animState.drawScrollbar(id, sbX, trackTop, trackBot, curScroll, maxScroll, totalH, t)
  if (maxScroll or 0) <= 0 then return curScroll end
  local trackH = math.max(1, trackBot - trackTop)
  local thumbH = math.max(18, trackH * (trackH / math.max(trackH + 1, totalH)))
  local travel = math.max(1, trackH - thumbH)
  local thumbY = trackTop + (curScroll / maxScroll) * travel
  local mp = ui.mousePos()
  local hitX, hitW = sbX - 3, 10
  local onThumb = mp.x >= hitX and mp.x <= (hitX + hitW) and mp.y >= thumbY and mp.y <= (thumbY + thumbH)
  local onTrack = mp.x >= hitX and mp.x <= (hitX + hitW) and mp.y >= trackTop and mp.y <= trackBot

  if ui.mouseClicked(ui.MouseButton.Left) then
    if onThumb then
      animState.sbDragId = id
      animState.sbGrabOffset = mp.y - thumbY
    elseif onTrack then
      animState.sbDragId = id
      animState.sbGrabOffset = thumbH * 0.5
    end
  end

  if animState.sbDragId == id then
    if ui.mouseDown(ui.MouseButton.Left) then
      local nextThumbY = math.max(trackTop, math.min(trackBot - thumbH, mp.y - (animState.sbGrabOffset or 0)))
      curScroll = ((nextThumbY - trackTop) / travel) * maxScroll
      thumbY = nextThumbY
    else
      animState.sbDragId = nil
    end
  end

  local active = (animState.sbDragId == id) or onThumb or onTrack
  ui.drawRectFilled(vec2(sbX, trackTop), vec2(sbX + 4, trackBot), t.cardBg, 2)
  ui.drawRectFilled(vec2(sbX, thumbY), vec2(sbX + 4, thumbY + thumbH), active and t.titleText or t.accent, 2)
  return math.max(0, math.min(maxScroll, curScroll))
end
function UI.drawMenuPage(winSize, viewTop, viewBot, viewH, btnH, smallBtnH, smallLineH, gap, t, tr)
  if ENGINE.isThemeFxEnabled() and tr and tr.menuPage then
    tr.menuPage(vec2(STATE.winPos.x + 12, viewTop), vec2(STATE.winWidth - 24, viewH), UI.MENU_SECTIONS, UI.navigateToPage, t)
    UI.drawPageChrome(winSize, t)
    return
  end

  local inView = UI.isHovered(STATE.winPos.x, viewTop, winSize.x, viewH)
  if inView and STATE.maxScrollY > 0 and ui.mouseWheel then
    local mw = ui.mouseWheel()
    local wy = (type(mw) == "number") and mw or (mw and mw.y or 0)
    if wy ~= 0 then
      STATE.scrollY = math.max(0, math.min(STATE.maxScrollY, STATE.scrollY - wy * 28))
    end
  end
  STATE.scrollY = math.max(0, math.min(STATE.maxScrollY, STATE.scrollY))

  local sbPad = (STATE.maxScrollY > 0) and 8 or 0
  local sx, sy, sw = STATE.winPos.x + 12, viewTop + 2 - STATE.scrollY, STATE.winWidth - 24 - sbPad
  local cols = (sw >= 450) and 2 or 1
  local cardW = (cols == 2) and math.floor((sw - gap) / 2) or sw
  local cardH = math.max(54, smallBtnH + math.ceil(smallLineH) + 18)

  ui.pushClipRect(vec2(STATE.winPos.x + 2, viewTop), vec2(STATE.winPos.x + winSize.x - 2, viewBot), true)

  local curY = sy
  for idx, sec in ipairs(UI.MENU_SECTIONS) do
    local colIdx = (cols == 2) and ((idx - 1) % 2) or 0
    local rowIdx = (cols == 2) and math.floor((idx - 1) / 2) or (idx - 1)
    local cx = sx + colIdx * (cardW + gap)
    local cy = sy + rowIdx * (cardH + gap)

    UI.drawAccentCard(cx, cy, cardW, cardH, t)
    local tx = cx + 10
    local tw = cardW - 18

    if UI.drawBtn(vec2(tx, cy + 6), vec2(tw, smallBtnH), sec.code .. "  |  " .. sec.title, sec.primary == true, "small") then
      UI.navigateToPage(sec.target)
    end

    ui.setCursor(vec2(tx + 2, cy + 6 + smallBtnH + 4))
    ENGINE.pushFontStyle("small")
    ui.textColored(sec.desc, t.textMuted)
    ENGINE.popFontStyle()

    curY = math.max(curY, cy + cardH)
  end

  curY = curY + gap + 2
  local qW = math.floor((sw - gap * 2) / 3)
  if UI.drawBtn(vec2(sx, curY), vec2(qW, smallBtnH), "Refresh (!lb)", false, "small") then
    NET.sendCmd("LB")
    UI.navigateToPage("hud")
  end
  if UI.drawBtn(vec2(sx + qW + gap, curY), vec2(qW, smallBtnH), "Sync Start", false, "small") then
    NET.sendCmd("SYNCARM")
    UI.navigateToPage("hud")
  end
  if UI.drawBtn(vec2(sx + (qW + gap) * 2, curY), vec2(sw - (qW + gap) * 2, smallBtnH), "Replay Boot", false, "small") then
    animState.bootTimer = 0
    animState.bootDur = ENGINE.nextBootDuration()
    UI.navigateToPage("hud")
  end

  local totalH = (curY + smallBtnH + 8 + STATE.scrollY) - viewTop
  STATE.maxScrollY = math.max(0, totalH - viewH)
  ui.popClipRect()
  STATE.scrollY = animState.drawScrollbar("main", STATE.winPos.x + winSize.x - 7, viewTop, viewBot, STATE.scrollY, STATE.maxScrollY, totalH, t)
  UI.drawPageChrome(winSize, t)
end
function UI.drawSkeletonStubPage(winSize, viewTop, viewBot, viewH, btnH, smallLineH, gap, titleTxt, bodyLines, t)
  local sx, sy, sw = STATE.winPos.x + 12, viewTop + 4, STATE.winWidth - 24
  local lineStep = math.ceil(smallLineH) + 5
  local cardH = math.ceil(smallLineH) + (#bodyLines * lineStep) + 18
  UI.drawAccentCard(sx, sy, sw, cardH, t)

  ui.setCursor(vec2(sx + 10, sy + 6))
  ENGINE.pushFontStyle("small")
  ui.textColored(titleTxt, t.cardTitle)
  for i, ln in ipairs(bodyLines) do
    ui.setCursor(vec2(sx + 10, sy + 6 + math.ceil(smallLineH) + 6 + (i - 1) * lineStep))
    ui.textColored(ln, t.textPrimary)
  end
  ENGINE.popFontStyle()

  STATE.maxScrollY = 0
  UI.drawPageChrome(winSize, t)
end

function SOCIAL.classifyDrivingStyle(p)
  p = p or {}
  if p.sigLabel and p.sigLabel ~= "" then
    return p.sigLabel, (p.sigDesc and p.sigDesc ~= "" and p.sigDesc or "Balanced motorsport pace.")
  end
  return "UNRANKED", "Syncing career profile..."
end

function pfpState.getLicenseRank(p, t)
  p = p or {}
  if p.rankLabel and p.rankLabel ~= "" then
    return p.rankLabel, SOCIAL.parseHexRgb(p.rankColor, t.titleText)
  end
  return "ROOKIE", t.textMuted
end

function SOCIAL.buildFallbackProfile(driverName, carId)
  local targetLow = string.lower(driverName or "")
  local bestStr, bestRank, runs, podiums = "No PB yet", "--", 0, 0
  local carCounts, bestCarName = {}, nil
  for idx, row in ipairs(STATE.lists.overall or {}) do
    if string.lower(row.driver or "") == targetLow then
      runs = runs + 1
      if idx <= 3 then podiums = podiums + 1 end
      if row.car and row.car ~= "" then
        carCounts[row.car] = (carCounts[row.car] or 0) + 1
        if not bestCarName then bestCarName = row.car end
      end
      if bestRank == "--" then
        bestStr = row.time or "No PB yet"
        bestRank = "#" .. tostring(idx)
      end
    end
  end
  for _, cid in ipairs(STATE.carOrder) do
    local bPref = STATE.getCarBucketPrefix(cid)
    for idx, row in ipairs(STATE.lists[bPref] or STATE.lists["car_" .. cid] or {}) do
      if string.lower(row.driver or "") == targetLow then
        local cLbl = row.car or STATE.getCarLabel(cid)
        carCounts[cLbl] = (carCounts[cLbl] or 0) + 1
        if idx <= 3 and bestRank == "--" then podiums = podiums + 1 end
      end
    end
  end
  local favCar, topCnt = bestCarName or STATE.getCarLabel(carId), 0
  for cName, cnt in pairs(carCounts) do
    if cnt > topCnt then favCar, topCnt = cName, cnt end
  end

  local isMe = (string.lower(ac.getDriverName(0) or "") == targetLow)
  local srvInfo = SOCIAL.allServerDrivers[targetLow]
  local drvPid = isMe and pfpState.getMyPid() or (srvInfo and srvInfo.pid or "")
  local diskCached = (drvPid ~= "" and pfpState.cacheByPid) and pfpState.cacheByPid[drvPid] or nil

  local cached = SOCIAL.profByDriver[targetLow]
  if cached then
    cached.bestTime = cached.srvBestTime or ((bestStr ~= "No PB yet") and bestStr or (cached.bestTime or "No PB yet"))
    cached.bestRank = cached.srvBestRank or ((bestRank ~= "--") and bestRank or (cached.bestRank or "--"))
    cached.favCar = cached.favCar or favCar
    cached.runs = math.max(cached.runs or 0, runs)
    cached.podiums = math.max(cached.podiums or 0, podiums)
    if isMe then
      cached.pfpUrl = SOCIAL.getActiveMyAvatarUrl() or cached.pfpUrl
      local sq = SOCIAL.getSavedCustomQuote()
      if sq ~= "" then cached.quote = sq end
    end
    if diskCached then
      if not cached.pfpUrl and (diskCached.pfpUrl or "") ~= "" then cached.pfpUrl = SOCIAL.sanitizePfpUrl(diskCached.pfpUrl) end
      if (not cached.quote or cached.quote == "") and (diskCached.quote or "") ~= "" then cached.quote = diskCached.quote end
      if (not cached.rankLabel or cached.rankLabel == "") and (diskCached.rankLabel or "") ~= "" then
        cached.rankLabel, cached.rankColor = diskCached.rankLabel, (diskCached.rankColor ~= "" and diskCached.rankColor or "#EDF2FA")
        cached.sigLabel = (diskCached.sigLabel ~= "" and diskCached.sigLabel or "CLEAN DRIVER")
        cached.sigDesc = (diskCached.sigDesc ~= "" and diskCached.sigDesc or "Balanced throttle, tidy apexes & low wear.")
      end
    end
    return cached
  end

  local totT = math.max(1, telRec.runElapsed or 0)
  local hasCachedTitle = diskCached and (diskCached.rankLabel or "") ~= ""
  return {
    isServerSynced = false, pid = drvPid, rev = isMe and pfpState.getMyRev() or (diskCached and diskCached.rev or 0),
    driver = driverName or "Driver", carId = carId or "", favCar = favCar,
    bestTime = bestStr, bestRank = bestRank, stages = (runs > 0) and 1 or 0, runs = runs, podiums = podiums,
    rankLabel = hasCachedTitle and diskCached.rankLabel or nil,
    rankColor = hasCachedTitle and (diskCached.rankColor ~= "" and diskCached.rankColor or "#EDF2FA") or nil,
    sigLabel = hasCachedTitle and (diskCached.sigLabel ~= "" and diskCached.sigLabel or "CLEAN DRIVER") or nil,
    sigDesc = hasCachedTitle and (diskCached.sigDesc ~= "" and diskCached.sigDesc or "Balanced throttle, tidy apexes & low wear.") or nil,
    pfpUrl = isMe and SOCIAL.getActiveMyAvatarUrl() or (diskCached and SOCIAL.sanitizePfpUrl(diskCached.pfpUrl) or nil),
    quote = isMe and SOCIAL.getSavedCustomQuote() or (diskCached and diskCached.quote or ""),
    wot = isMe and math.floor(((telRec.wotTime or 0) / totT) * 100 + 0.5) or 62,
    brk = isMe and math.floor(((telRec.brakeTime or 0) / totT) * 100 + 0.5) or 18,
    slide = isMe and tonumber(string.format("%.1f", telRec.slideTime or 0)) or 3.2,
    air = isMe and tonumber(string.format("%.1f", telRec.airTime or 0)) or 0.8,
    latG = isMe and tonumber(string.format("%.2f", telRec.maxLatG or 0)) or 1.05,
    dmg = 0
  }
end

function SOCIAL.buildComparisonSummary(me, rival)
  local meStyle = SOCIAL.classifyDrivingStyle(me)
  local rvStyle = SOCIAL.classifyDrivingStyle(rival)
  local wotDiff = (me.wot or 0) - (rival.wot or 0)
  local sldDiff = (me.slide or 0) - (rival.slide or 0)
  local gDiff = (me.latG or 0) - (rival.latG or 0)
  local parts = {}
  if math.abs(wotDiff) >= 6 then
    table.insert(parts, string.format("%s pushes %+d%% WOT", wotDiff > 0 and "You" or rival.driver, math.abs(wotDiff)))
  end
  if math.abs(sldDiff) >= 1.5 then
    table.insert(parts, string.format("%s holds %.1fs more slide angle", sldDiff > 0 and "you" or rival.driver, math.abs(sldDiff)))
  elseif math.abs(gDiff) >= 0.12 then
    table.insert(parts, string.format("%s pulls +%.2fG harder cornering", gDiff > 0 and "you" or rival.driver, math.abs(gDiff)))
  end
  if #parts == 0 then
    return string.format("Closely matched pace: %s (%s) vs %s (%s).", me.driver, meStyle, rival.driver, rvStyle)
  end
  return string.format("%s vs %s: %s.", meStyle, rvStyle, table.concat(parts, ", while "))
end

function NET.requestSocialDeltaSync(forceAll)
  if pfpState.socSyncInFlight and ((STATE.timer or 0) - (pfpState.socSyncSentAt or 0)) <= 4.5 then return end
  local pairsOut, seenPid = {}, {}
  local function considerPid(pid, dLow, knownRev)
    if #pairsOut >= 18 or not pid or #pid ~= 4 or pid == "0000" or seenPid[pid] then return end
    seenPid[pid] = true
    local cProf = (dLow and dLow ~= "") and SOCIAL.profByDriver[dLow] or nil
    local dCache = pfpState.cacheByPid and pfpState.cacheByPid[pid] or nil
    local hasTitle = (cProf and (cProf.rankLabel or "") ~= "") or (dCache and (dCache.rankLabel or "") ~= "")
    local cachedRev = (cProf and cProf.rev) or (dCache and dCache.rev) or 0
    local isSynced = (cProf and cProf.isServerSynced == true) and hasTitle
    if not forceAll and isSynced and (knownRev == nil or cachedRev == knownRev) then return end
    local reqRev = (forceAll or not hasTitle) and -1 or cachedRev
    table.insert(pairsOut, pid .. ":" .. tostring(reqRev))
  end

  local myPid = pfpState.getMyPid()
  if #myPid == 4 and myPid ~= "0000" then
    considerPid(myPid, string.lower(ac.getDriverName(0) or ""), pfpState.getMyRev())
  end
  for _, fPid in ipairs(SOCIAL.getMyFriendsList()) do
    local dName = SOCIAL.driverByPid and SOCIAL.driverByPid[fPid] or nil
    considerPid(fPid, dName and string.lower(dName) or nil, nil)
  end
  local sim = ac.getSim()
  for i = 1, ((sim and sim.carsCount) or 1) - 1 do
    local dLow = string.lower(string.gsub((ac.getDriverName and ac.getDriverName(i)) or "", "^%s*(.-)%s*$", "%1"))
    local info = dLow ~= "" and SOCIAL.allServerDrivers[dLow] or nil
    if info and info.pid then considerPid(info.pid, dLow, nil) end
  end
  for _, srcMap in ipairs({ SOCIAL.allServerDrivers, SOCIAL.searchResults }) do
    for _, info in pairs(srcMap or {}) do
      if info and info.pid then considerPid(info.pid, info.name and string.lower(info.name) or nil, nil) end
    end
  end

  if #pairsOut > 0 then
    pfpState.socSyncInFlight = true
    pfpState.socSyncSentAt = STATE.timer or 0
    pfpState.socSyncTotal = #pairsOut
    pfpState.socSyncDone = 0
    pfpState.queueCmd("!socsync|" .. table.concat(pairsOut, ","), false)
  else
    pfpState.socSyncTotal = 0
    pfpState.socSyncDone = 0
  end
end

function NET.requestDriverProfile(driverName, forceRefresh)
  if not driverName or driverName == "" then return end
  local lowKey = string.lower(driverName)
  local cached = SOCIAL.profByDriver[lowKey]
  local nowT = STATE.timer or 0
  if not forceRefresh and cached and cached.isServerSynced and (cached.rankLabel or "") ~= "" then return end
  local info = SOCIAL.allServerDrivers[lowKey]
  local pid = (lowKey == string.lower(ac.getDriverName(0) or "")) and pfpState.getMyPid() or (info and info.pid or "")
  if #pid == 4 and pid ~= "0000" then
    local hasTitle = (cached and (cached.rankLabel or "") ~= "")
    local rev = (forceRefresh or not (cached and cached.isServerSynced) or not hasTitle) and -1 or (cached.rev or 0)
    pfpState.pendingSingleSyncLow = lowKey
    pfpState.queueCmd("!socsync|" .. pid .. ":" .. tostring(rev), true)
    return
  end
  pfpState.lastReqAt = pfpState.lastReqAt or {}
  if not forceRefresh and (nowT - (pfpState.lastReqAt[lowKey] or -10)) < 4.0 then return end
  pfpState.lastReqAt[lowKey] = nowT
  pfpState.queueCmd("!prof|" .. driverName, false)
end

function SOCIAL.drawAvatarBox(pos, sz, avUrl, isZoomed, hoverAlphaKey, inBounds, t)
  local barRad = math.max(0, t.radius - 2)
  local pEnd = pos + vec2(sz, sz)
  ui.drawRectFilled(pos, pEnd, t.btnBg, barRad)
  ui.drawRect(pos, pEnd, t.accent, barRad, 1.2)

  local imgShown = false
  local safeUrl = SOCIAL.sanitizePfpUrl(avUrl)
  if safeUrl and STATE.timer > 1.2 and ui.drawImage and ui.isImageReady then
    local isRdy = false
    pcall(function() isRdy = ui.isImageReady(safeUrl) end)
    if isRdy then
      if not pfpState.firstReadyAt[safeUrl] then
        pfpState.firstReadyAt[safeUrl] = STATE.timer
      elseif (STATE.timer - pfpState.firstReadyAt[safeUrl]) >= 0.4 then
        pcall(function()
          ui.drawImage(safeUrl, pos + vec2(2, 2), pEnd - vec2(2, 2))
          imgShown = true
        end)
      end
    end
  end

  if not imgShown then
    local hc = vec2(pos.x + math.floor(sz * 0.5), pos.y + math.floor(sz * 0.40))
    local r = math.max(9, math.floor(sz * 0.20))
    ui.drawCircle(hc, r, t.titleText, 18, 1.5)
    ui.drawRectFilled(vec2(hc.x - r + 2, hc.y - 3), vec2(hc.x + r - 1, hc.y + 2), t.accent, 1)
    ui.drawRectFilled(vec2(hc.x - r - 2, hc.y + r + 1), vec2(hc.x + r + 2, pEnd.y - 5), t.textMuted, 2)
    return false, false
  end

  local hov = inBounds and UI.isHovered(pos.x, pos.y, sz, sz)
  local targetA = hov and 1.0 or 0.0
  local dt = (ac.getDeltaT and ac.getDeltaT()) or 0.016
  local curA = pfpState[hoverAlphaKey] or 0
  curA = curA + (targetA - curA) * math.min(1, dt * 12)
  pfpState[hoverAlphaKey] = curA

  if curA > 0.03 then
    ui.drawRectFilled(pos + vec2(2, 2), pEnd - vec2(2, 2), rgbm(0, 0, 0, 0.42 * curA), barRad)
    local mc = pos + vec2(math.floor(sz * 0.46), math.floor(sz * 0.46))
    local mr = 6.5
    local mCol = rgbm(t.titleText.r, t.titleText.g, t.titleText.b, curA)
    ui.drawCircle(mc, mr, mCol, 16, 1.6)
    ui.drawLine(mc + vec2(4.5, 4.5), mc + vec2(10, 10), mCol, 2.0)
    ui.drawLine(vec2(mc.x - 3, mc.y), vec2(mc.x + 3, mc.y), mCol, 1.3)
    ui.drawLine(vec2(mc.x, mc.y - 3), vec2(mc.x, mc.y + 3), mCol, 1.3)
  end
  if hov and ui.mouseClicked(ui.MouseButton.Left) then
    if pfpState.zoomModalUrl == safeUrl then
      pfpState.zoomModalUrl = nil
      pfpState.zoomModalPos = nil
      pfpState.zoomDragging = false
    else
      local mp = ui.mousePos()
      local vSz = ui.windowSize and ui.windowSize() or vec2(1920, 1080)
      local boxSz = 168
      local mSz = vec2(boxSz + 20, boxSz + 42)
      local spawnX = math.max(8, math.min(vSz.x - mSz.x - 8, mp.x + 12))
      local spawnY = math.max(8, math.min(vSz.y - mSz.y - 8, mp.y + 12))
      pfpState.zoomModalUrl = safeUrl
      pfpState.zoomModalPos = vec2(math.floor(spawnX), math.floor(spawnY))
      pfpState.zoomDragging = false
      pfpState.zoomOpenedAt = STATE.timer or 0
    end
  end
  return true, false
end

function SOCIAL.drawPfpZoomModal()
  local safeUrl = SOCIAL.sanitizePfpUrl(pfpState.zoomModalUrl)
  if not safeUrl then
    pfpState.zoomModalUrl = nil
    pfpState.zoomModalPos = nil
    pfpState.zoomDragging = false
    return
  end
  local t = ENGINE.getTheme()
  local boxSz = 168
  local mSz = vec2(boxSz + 20, boxSz + 42)
  local vSz = ui.windowSize and ui.windowSize() or vec2(1920, 1080)
  if not pfpState.zoomModalPos then
    pfpState.zoomModalPos = vec2(math.floor(STATE.winPos.x + (STATE.winWidth - mSz.x) * 0.5), math.floor(STATE.winPos.y + 44))
  end

  local mp = ui.mousePos()
  local mPos = pfpState.zoomModalPos
  local inModal = UI.isHovered(mPos.x, mPos.y, mSz.x, mSz.y)
  local inClose = UI.isHovered(mPos.x + mSz.x - 30, mPos.y + 4, 22, 18)

  if inModal and not inClose and ui.mouseClicked(ui.MouseButton.Left) then
    pfpState.zoomDragging = true
    pfpState.zoomDragOffset = mp - mPos
  end
  if pfpState.zoomDragging then
    if ui.mouseDown(ui.MouseButton.Left) then
      local nx = math.max(4, math.min(vSz.x - mSz.x - 4, mp.x - pfpState.zoomDragOffset.x))
      local ny = math.max(4, math.min(vSz.y - mSz.y - 4, mp.y - pfpState.zoomDragOffset.y))
      pfpState.zoomModalPos = vec2(math.floor(nx), math.floor(ny))
      mPos = pfpState.zoomModalPos
    else
      pfpState.zoomDragging = false
    end
  end

  ENGINE.drawWinFrame(mPos, mSz)
  ENGINE.pushFontStyle("small")
  ui.setCursor(mPos + vec2(10, 6))
  ui.textColored("DRIVER AVATAR PREVIEW", t.accent)
  ENGINE.popFontStyle()
  if UI.drawBtn(mPos + vec2(mSz.x - 30, 4), vec2(22, 18), "X", false, "small") then
    pfpState.zoomModalUrl = nil
    pfpState.zoomModalPos = nil
    pfpState.zoomDragging = false
    return
  end
  local imgP0 = vec2(mPos.x + 10, mPos.y + 28)
  local imgP1 = vec2(imgP0.x + boxSz, imgP0.y + boxSz)
  ui.drawRect(imgP0 - vec2(1, 1), imgP1 + vec2(1, 1), t.accent, 2, 1.2)
  local isRdy = false
  pcall(function() isRdy = ui.isImageReady and ui.isImageReady(safeUrl) end)
  if isRdy and STATE.timer > 1.2 and pfpState.firstReadyAt[safeUrl] and (STATE.timer - pfpState.firstReadyAt[safeUrl]) >= 0.4 then
    pcall(function() ui.drawImage(safeUrl, imgP0, imgP1) end)
  end
  if not pfpState.zoomDragging and ((STATE.timer or 0) - (pfpState.zoomOpenedAt or 0)) > 0.15 and ui.mouseClicked(ui.MouseButton.Left) and not inModal then
    pfpState.zoomModalUrl = nil
    pfpState.zoomModalPos = nil
  end
end

function SOCIAL.openLicenseViewer(driverName, carId, explicitPid)
  if explicitPid and #explicitPid == 4 and driverName and driverName ~= "" then
    SOCIAL.driverByPid = SOCIAL.driverByPid or {}
    SOCIAL.driverByPid[string.upper(explicitPid)] = driverName
    SOCIAL.allServerDrivers[string.lower(driverName)] = SOCIAL.allServerDrivers[string.lower(driverName)] or { pid = string.upper(explicitPid), name = driverName, carId = carId or "" }
  end
  local prof = SOCIAL.buildFallbackProfile(driverName, carId)
  if explicitPid and #explicitPid == 4 then prof.pid = string.upper(explicitPid) end
  SOCIAL.selectedLicenseProf = prof
  SOCIAL.licCompareMode = false
  SOCIAL.licScrollY = 0
  pfpState.rivalZoomed = false
  pfpState.licLoadTimer = 0
  NET.requestDriverProfile(driverName, false)
  if not SOCIAL.licWinOpen then
    SOCIAL.licWinPos = vec2(STATE.winPos.x + STATE.winWidth + 12, STATE.winPos.y)
    SOCIAL.licWinOpen = true
  end
end

function SOCIAL.drawLicenseCompare(ctx)
  local t, p, pX, cW, hW, lX, rX = ctx.t, ctx.p, ctx.pX, ctx.cW, ctx.hW, ctx.lX, ctx.rX
  local me = SOCIAL.buildFallbackProfile(ctx.myName, STATE.selectedCarId)
  local meStyle = SOCIAL.classifyDrivingStyle(me)
  TEL.drawCardBox(pX, ctx.curY, cW, 114, "HEAD-TO-HEAD COMPARISON (YOU VS " .. string.upper(p.driver) .. ")", lX)
  UI.drawPair(lX, ctx.curY + 20, hW, "Your Style:", meStyle, t.accent)
  UI.drawPair(rX, ctx.curY + 20, hW, "Rival Style:", ctx.styleTag, t.titleText)
  UI.drawPair(lX, ctx.curY + 36, hW, "Clean Runs:", tostring(me.runs) .. " vs " .. tostring(p.runs))
  UI.drawPair(rX, ctx.curY + 36, hW, "Podiums:", tostring(me.podiums) .. " vs " .. tostring(p.podiums), t.gold)
  UI.drawPair(lX, ctx.curY + 52, hW, "Full Throttle:", tostring(me.wot) .. "% vs " .. tostring(p.wot) .. "%")
  UI.drawPair(rX, ctx.curY + 52, hW, "Braking:", tostring(me.brk) .. "% vs " .. tostring(p.brk) .. "%")
  UI.drawPair(lX, ctx.curY + 68, hW, "Slide Time:", tostring(me.slide) .. "s vs " .. tostring(p.slide) .. "s")
  UI.drawPair(rX, ctx.curY + 68, hW, "4-Wheel Air:", tostring(me.air) .. "s vs " .. tostring(p.air) .. "s")
  UI.drawPair(lX, ctx.curY + 84, hW, "Max Lat G:", tostring(me.latG) .. "G vs " .. tostring(p.latG) .. "G")
  UI.drawPair(rX, ctx.curY + 84, hW, "Avg Damage:", tostring(me.dmg) .. "% vs " .. tostring(p.dmg) .. "%")

  ctx.curY = ctx.curY + 120
  TEL.drawCardBox(pX, ctx.curY, cW, 72, "DYNAMIC STYLE & PACE VERDICT", lX)
  ui.setCursor(vec2(lX, ctx.curY + 22))
  ENGINE.pushFontStyle("small")
  ui.textWrapped(SOCIAL.buildComparisonSummary(me, p), lX + cW - 16)
  ENGINE.popFontStyle()
  ctx.curY = ctx.curY + 78
end

function SOCIAL.drawDisciplineVaultCards(x, y, w, p, barRad, t)
local effStageRuns = (p.stageRuns ~= nil) and p.stageRuns or math.max(0, (p.runs or 0) - (p.circuitLaps or 0) - (p.dragWins or 0))
  local cards = {
    { num = tostring(effStageRuns),       lbl = "STAGE RUNS",   col = t.accent,    unlocked = true },
    { num = tostring(p.circuitLaps or 0), lbl = "CIRCUIT LAPS", col = t.gainText,  unlocked = (p.circuitLaps or 0) > 0 },
    { num = tostring(p.dragWins or 0),              lbl = "DRAG WINS",    col = t.gold,      unlocked = (p.dragWins or 0) > 0 },
    { num = tostring(p.driftPts or 0),              lbl = "DRIFT PTS",    col = t.titleText, unlocked = (p.driftPts or 0) > 0 }
  }
  local cW = math.floor((w - 18) / 4)
  local cH = 44
  for idx, c in ipairs(cards) do
    local cx = x + (idx - 1) * (cW + 6)
    ui.drawRectFilled(vec2(cx, y), vec2(cx + cW, y + cH), c.unlocked and t.btnBg or t.cardBg, barRad)
    ui.drawRectFilled(vec2(cx, y), vec2(cx + cW, y + 2), c.unlocked and c.col or t.btnBorder, 0)
    ENGINE.pushFontStyle("main")
    local vTxt = c.unlocked and c.num or "--"
    ui.setCursor(vec2(cx + math.max(2, math.floor((cW - ui.measureText(vTxt).x) * 0.5)), y + 5))
    ui.textColored(vTxt, c.unlocked and c.col or t.textMuted)
    ENGINE.popFontStyle()
    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(cx + math.max(2, math.floor((cW - ui.measureText(c.lbl).x) * 0.5)), y + 25))
    ui.textColored(c.lbl, t.textMuted)
    ENGINE.popFontStyle()
  end
  local usedH = cH
  if (p.driftPts or 0) > 0 or (p.driftLast5 and p.driftLast5 ~= "") then
    local dY = y + cH + 5
    local dH = 22
    ui.drawRectFilled(vec2(x, dY), vec2(x + w, dY + dH), t.btnBg, barRad)
    ENGINE.pushFontStyle("small")
    local hist = (p.driftLast5 and p.driftLast5 ~= "") and p.driftLast5 or tostring(p.driftPts or 0)
    ui.setCursor(vec2(x + 8, dY + 4))
    ui.textColored("DRIFT TOP 5: " .. hist, t.textPrimary)
    local beatTxt = "PBS BEATEN: " .. tostring(p.driftPbsBeaten or 0)
    ui.setCursor(vec2(x + w - ui.measureText(beatTxt).x - 8, dY + 4))
    ui.textColored(beatTxt, t.gold)
    ENGINE.popFontStyle()
    usedH = usedH + 5 + dH
  end
  return usedH
end

function SOCIAL.drawLicenseProfile(ctx)
  local t, p, pX, cW, inView, barRad = ctx.t, ctx.p, ctx.pX, ctx.cW, ctx.inView, ctx.barRad
  if p.quote and p.quote ~= "" then
    local qStripH = 26
    local tr = ENGINE.getActiveThemeRenderer()
    if ENGINE.isThemeFxEnabled() and tr and tr.quoteStrip then
      tr.quoteStrip(vec2(pX, ctx.curY), vec2(cW, qStripH), p.quote, t)
    else
      ui.drawRectFilled(vec2(pX, ctx.curY), vec2(pX + cW, ctx.curY + qStripH), t.cardBg, barRad)
      ui.drawRectFilled(vec2(pX, ctx.curY + 4), vec2(pX + 2.5, ctx.curY + qStripH - 4), t.accent, 1)
      ENGINE.pushFontStyle("small")
      local rawRq = p.quote
      local rqDisp = "\"" .. rawRq .. "\""
      while #rawRq > 1 and ui.measureText(rqDisp).x > (cW - 18) do
        rawRq = string.sub(rawRq, 1, #rawRq - 1); rqDisp = "\"" .. rawRq .. "...\""
      end
      ui.setCursor(vec2(pX + 9, ctx.curY + math.max(2, math.floor((qStripH - ui.measureText("Ag").y) * 0.5))))
      ui.textColored(rqDisp, t.textPrimary)
      ENGINE.popFontStyle()
    end
    ctx.curY = ctx.curY + qStripH + 6
  end

  local rAvSz = 52
  local hasRImg, nextRZoom = SOCIAL.drawAvatarBox(vec2(pX, ctx.curY), rAvSz, p.pfpUrl, pfpState.rivalZoomed, "rivalHoverAlpha", inView, t)
  pfpState.rivalZoomed = hasRImg and nextRZoom or false

  local rnX = pX + rAvSz + 10
  local rGrade, rGradeCol = pfpState.getLicenseRank(p, t)
  ENGINE.pushFontStyle("huge")
  local rNameM = ui.measureText(p.driver)
  local rNameY = ctx.curY + math.max(0, math.floor((rAvSz - rNameM.y) * 0.5))
  ui.setCursor(vec2(rnX, rNameY)); ui.textColored(p.driver, t.titleText)
  ENGINE.popFontStyle()

  ENGINE.pushFontStyle("title")
  local rRkTxt = "[" .. rGrade .. "]"
  local rRkM = ui.measureText(rRkTxt)
  if rnX + rNameM.x + 8 + rRkM.x <= pX + cW then
    ui.setCursor(vec2(rnX + rNameM.x + 8, rNameY + math.max(0, math.floor((rNameM.y - rRkM.y) * 0.5))))
    ui.textColored(rRkTxt, rGradeCol)
  end
  ENGINE.popFontStyle()
  ctx.curY = ctx.curY + rAvSz + 6

  local kpiW, kpiH = math.floor((cW - 12) / 3), 50
  for idx, k in ipairs({
    { num = tostring(p.stages or 0),  lbl = "TRACKS",     col = t.titleText },
    { num = tostring(p.runs or 0),    lbl = "TOTAL RUNS", col = t.accent },
    { num = tostring(p.podiums or 0), lbl = "PODIUMS",    col = t.gold }
  }) do
    local kx = pX + (idx - 1) * (kpiW + 6)
    ui.drawRectFilled(vec2(kx, ctx.curY), vec2(kx + kpiW, ctx.curY + kpiH), t.cardBg, barRad)
    ui.drawRectFilled(vec2(kx, ctx.curY), vec2(kx + kpiW, ctx.curY + 2.5), k.col, 0)
    ENGINE.pushFontStyle("title")
    ui.setCursor(vec2(kx + math.floor((kpiW - ui.measureText(k.num).x) * 0.5), ctx.curY + 5)); ui.textColored(k.num, k.col)
    ENGINE.popFontStyle()
    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(kx + math.floor((kpiW - ui.measureText(k.lbl).x) * 0.5), ctx.curY + 30)); ui.textColored(k.lbl, t.textMuted)
    ENGINE.popFontStyle()
  end
  ctx.curY = ctx.curY + kpiH + 6

  local vaultH = SOCIAL.drawDisciplineVaultCards(pX, ctx.curY, cW, p, barRad, t)
  ctx.curY = ctx.curY + vaultH + 6

  ui.drawRectFilled(vec2(pX, ctx.curY), vec2(pX + cW, ctx.curY + 24), t.cardBg, barRad)
  ENGINE.pushFontStyle("small")
  local dispFav = (p.favCar and p.favCar ~= "" and p.favCar ~= "Unknown") and STATE.getCarLabel(p.favCar) or "Unknown"
  ui.setCursor(vec2(pX + 8, ctx.curY + 5)); ui.textColored("FAV: " .. dispFav, t.titleText)
  local pbBadge = "STAGE PB: " .. (p.bestRank or "--") .. " (" .. (p.bestTime or "--") .. ")"
  ui.setCursor(vec2(pX + cW - ui.measureText(pbBadge).x - 8, ctx.curY + 5)); ui.textColored(pbBadge, t.accent)
  ENGINE.popFontStyle()
  ctx.curY = ctx.curY + 30

  UI.drawAccentCard(pX, ctx.curY, cW, 86, t)
  ENGINE.pushFontStyle("small"); ui.setCursor(vec2(pX + 10, ctx.curY + 4)); ui.textColored("DRIVING SIGNATURE", t.textMuted); ENGINE.popFontStyle()
  ENGINE.pushFontStyle("title"); ui.setCursor(vec2(pX + 10, ctx.curY + 18)); ui.textColored(ctx.styleTag, t.accent); ENGINE.popFontStyle()
  ENGINE.pushFontStyle("small")
  ui.setCursor(vec2(pX + 10, ctx.curY + 41)); ui.textColored(ctx.styleDesc, t.textPrimary)
  local wotPct, brkPct = math.max(0, math.min(100, p.wot or 0)), math.max(0, math.min(100, p.brk or 0))
  local barX, barY, barW = pX + 10, ctx.curY + 60, cW - 20
  ui.drawRectFilled(vec2(barX, barY), vec2(barX + barW, barY + 7), t.btnBg, 2)
  if wotPct > 0 then ui.drawRectFilled(vec2(barX, barY), vec2(barX + math.floor(barW * (wotPct / 100)), barY + 7), t.gainText, 2) end
  if brkPct > 0 then ui.drawRectFilled(vec2(barX + barW - math.floor(barW * (brkPct / 100)), barY), vec2(barX + barW, barY + 7), t.gapText, 2) end
  ui.setCursor(vec2(barX, barY + 9)); ui.textColored(string.format("WOT: %d%%", wotPct), t.gainText)
  local brkLbl = string.format("BRAKE: %d%%", brkPct)
  ui.setCursor(vec2(barX + barW - ui.measureText(brkLbl).x, barY + 9)); ui.textColored(brkLbl, t.gapText)
  ENGINE.popFontStyle()
  ctx.curY = ctx.curY + 92

  local detW = math.floor((cW - 18) / 4)
  ENGINE.pushFontStyle("small")
  for idx, d in ipairs({
    { lbl = "AVG SLIDE",  val = tostring(p.slide or 0) .. " s" },
    { lbl = "4W AIRTIME", val = tostring(p.air or 0) .. " s" },
    { lbl = "PEAK LAT G", val = tostring(p.latG or 0) .. " G" },
    { lbl = "AVG DAMAGE", val = tostring(p.dmg or 0) .. "%" }
  }) do
    local dx = pX + (idx - 1) * (detW + 6)
    ui.drawRectFilled(vec2(dx, ctx.curY), vec2(dx + detW, ctx.curY + 42), t.cardBg, barRad)
    ui.setCursor(vec2(dx + math.max(3, math.floor((detW - ui.measureText(d.lbl).x) * 0.5)), ctx.curY + 5)); ui.textColored(d.lbl, t.textMuted)
    ui.setCursor(vec2(dx + math.max(3, math.floor((detW - ui.measureText(d.val).x) * 0.5)), ctx.curY + 21)); ui.textColored(d.val, t.textPrimary)
  end
  ctx.curY = ctx.curY + 48

  local targetPid = (p.pid and #p.pid == 4) and string.upper(p.pid) or SOCIAL.getDriverPid(p.driver)
  local theirFriends = (targetPid ~= "" and SOCIAL.friendsByPid[targetPid]) or {}
  local fCardH = (#theirFriends > 0) and 54 or 26
  ui.drawRectFilled(vec2(pX, ctx.curY), vec2(pX + cW, ctx.curY + fCardH), t.cardBg, barRad)
  ui.drawRectFilled(vec2(pX, ctx.curY + 3), vec2(pX + 2.5, ctx.curY + fCardH - 3), t.accent, 1)
  ui.setCursor(vec2(pX + 9, ctx.curY + 5))
  ui.textColored(string.format("%s'S FRIENDS (%d)", string.upper(p.driver or "DRIVER"), #theirFriends), t.cardTitle)
  if #theirFriends > 0 then
    local maxShow = math.min(4, #theirFriends)
    local pillW = math.floor((cW - 18 - (maxShow - 1) * 5) / maxShow)
    for idx = 1, maxShow do
      local fPid = theirFriends[idx]
      local fName = (SOCIAL.driverByPid and SOCIAL.driverByPid[fPid]) or ("#" .. fPid)
      local dispN = (#fName > 11) and (string.sub(fName, 1, 9) .. "..") or fName
      if UI.drawBtn(vec2(pX + 9 + (idx - 1) * (pillW + 5), ctx.curY + 24), vec2(pillW, 22), dispN, false, "small") then
        if SOCIAL.driverByPid and SOCIAL.driverByPid[fPid] then
          SOCIAL.openLicenseViewer(SOCIAL.driverByPid[fPid], "", fPid)
        end
      end
    end
  end
  ENGINE.popFontStyle()
  ctx.curY = ctx.curY + fCardH + 6
end

function SOCIAL.drawLicenseViewerWindow()
  if not SOCIAL.licWinOpen or not SOCIAL.selectedLicenseProf then return end
  local t = ENGINE.getTheme()
  local p = SOCIAL.profByDriver[string.lower(SOCIAL.selectedLicenseProf.driver or "")] or SOCIAL.selectedLicenseProf
  SOCIAL.selectedLicenseProf = p
  pfpState.licLoadTimer = (pfpState.licLoadTimer or 99) + ((ac.getDeltaT and ac.getDeltaT()) or 0.016)
  local licProg = p.isServerSynced and math.min(1.0, pfpState.licLoadTimer / 0.28) or math.min(0.84, 0.25 + pfpState.licLoadTimer * 0.45)
  local isLicLoading = licProg < 0.99
  local myName = ac.getDriverName(0) or "Driver"
  local isSelf = (string.lower(p.driver or "") == string.lower(myName))
  local wSz, mp = vec2(456, 376), ui.mousePos()

  if mp.x >= SOCIAL.licWinPos.x and mp.x <= (SOCIAL.licWinPos.x + wSz.x - 32) and mp.y >= SOCIAL.licWinPos.y and mp.y <= (SOCIAL.licWinPos.y + 28) and ui.mouseClicked(ui.MouseButton.Left) then
    SOCIAL.licDragging, SOCIAL.licDragOffset = true, mp - SOCIAL.licWinPos
  end
  if SOCIAL.licDragging then
    if ui.mouseDown(ui.MouseButton.Left) then SOCIAL.licWinPos = mp - SOCIAL.licDragOffset else SOCIAL.licDragging = false end
  end

  ENGINE.drawWinFrame(SOCIAL.licWinPos, wSz)
  local styleTag, styleDesc = SOCIAL.classifyDrivingStyle(p)
  ui.setCursor(SOCIAL.licWinPos + vec2(12, 6))
  ENGINE.pushFontStyle("title"); ui.textColored("[DRIVER LICENSE] " .. p.driver, t.accent); ENGINE.popFontStyle()

  local subTxt = isLicLoading and string.format("Loading dbworks.net/%s (%d%%)...", string.lower(p.pid or "drv"), math.floor(licProg * 100 + 0.5))
    or "ALL-STAGE CAREER PROFILE"
  ui.setCursor(SOCIAL.licWinPos + vec2(12, 26))
  ENGINE.pushFontStyle("small"); ui.textColored(subTxt, isLicLoading and t.accent or t.textMuted); ENGINE.popFontStyle()

  if UI.drawBtn(SOCIAL.licWinPos + vec2(wSz.x - 32, 6), vec2(24, 20), "X", false, "small") then
    SOCIAL.licWinOpen = false; return
  end

  local ctx = SOCIAL._ctx
  ctx.t, ctx.p, ctx.wSz, ctx.myName, ctx.styleTag, ctx.styleDesc = t, p, wSz, myName, styleTag, styleDesc
  ctx.barRad = math.max(0, t.radius - 2)

  local vTop, vBot = SOCIAL.licWinPos.y + 44, SOCIAL.licWinPos.y + wSz.y - 8
  local vH = vBot - vTop
  local inView = UI.isHovered(SOCIAL.licWinPos.x, vTop, wSz.x, vH)
  local pX, cW = SOCIAL.licWinPos.x + 12, wSz.x - 24
  local hW = math.floor((cW - 16) / 2)
  ctx.inView, ctx.pX, ctx.cW, ctx.hW, ctx.lX, ctx.rX, ctx.curY = inView, pX, cW, hW, pX + 8, pX + hW + 14, vTop + 2 - SOCIAL.licScrollY

  local steppedLic = (licProg >= 0.99) and 1.0 or (math.floor(licProg * 12) / 12)
  local licClipBot = (steppedLic >= 1.0) and vBot or (vTop + math.max(20, math.floor(vH * steppedLic)))
  ui.pushClipRect(vec2(SOCIAL.licWinPos.x + 2, vTop), vec2(SOCIAL.licWinPos.x + wSz.x - 2, licClipBot), true)
  if not isSelf then
    if UI.drawBtn(vec2(pX, ctx.curY), vec2(math.floor(cW * 0.52), 22), SOCIAL.licCompareMode and "[x] Comparing vs You" or "Compare vs You", SOCIAL.licCompareMode, "small") then
      SOCIAL.licCompareMode = not SOCIAL.licCompareMode; SOCIAL.licScrollY = 0
      if SOCIAL.licCompareMode and not SOCIAL.myCachedProf then NET.requestDriverProfile(myName) end
    end
    local frNow = SOCIAL.isServerFriend(p.pid or p.driver)
    local isMut = SOCIAL.isMutualFriend(p.pid or p.driver)
    local frLbl = frNow and (isMut and "* Mutual Friend" or "* Friend (Remove)") or "+ Add Friend"
    if UI.drawBtn(vec2(pX + math.floor(cW * 0.54), ctx.curY), vec2(cW - math.floor(cW * 0.54), 22), frLbl, frNow, "small") then
      SOCIAL.toggleServerFriend(p.driver, p.pid)
    end
    ctx.curY = ctx.curY + 28
  end

  if SOCIAL.licCompareMode and not isSelf then SOCIAL.drawLicenseCompare(ctx) else SOCIAL.drawLicenseProfile(ctx) end

  local totalLicH = (ctx.curY + SOCIAL.licScrollY) - vTop
  local maxLicScroll = math.max(0, totalLicH - vH)
  if inView and maxLicScroll > 0 and ui.mouseWheel then
    local mw = ui.mouseWheel()
    local wy = (type(mw) == "number") and mw or (mw and mw.y or 0)
    if wy ~= 0 then SOCIAL.licScrollY = math.max(0, math.min(maxLicScroll, SOCIAL.licScrollY - wy * 26)) end
  end
  SOCIAL.licScrollY = math.max(0, math.min(maxLicScroll, SOCIAL.licScrollY))
  ui.popClipRect()

  if maxLicScroll > 0 then
    local sbX, thumbH = SOCIAL.licWinPos.x + wSz.x - 6, math.max(18, vH * (vH / totalLicH))
    local thumbY = vTop + (SOCIAL.licScrollY / maxLicScroll) * (vH - thumbH)
    ui.drawRectFilled(vec2(sbX, vTop), vec2(sbX + 3, vBot), t.cardBg, 2)
    ui.drawRectFilled(vec2(sbX, thumbY), vec2(sbX + 3, thumbY + thumbH), t.accent, 2)
  end
end

SOCIAL._ctx = {}

function SOCIAL.computeRealRevealProgress()
  local dtSoc = (ac.getDeltaT and ac.getDeltaT()) or 0.016
  pfpState.socialLoadTimer = (pfpState.socialLoadTimer or 99) + dtSoc
  local fastDur = 0.34
  if not pfpState.socSyncInFlight then
    return math.min(1.0, pfpState.socialLoadTimer / fastDur)
  end
  local elapsed = (STATE.timer or 0) - (pfpState.socSyncSentAt or (STATE.timer or 0))
  local tot = math.max(1, pfpState.socSyncTotal or 1)
  local done = math.min(tot, pfpState.socSyncDone or 0)
  local netFrac = 0.25 + (done / tot) * 0.68
  local timeFrac = math.min(0.92, 0.22 + (elapsed / 2.8) * 0.70)
  return math.max(netFrac, timeFrac)
end

function SOCIAL.drawRealIeStatusBar(viewBot, t, prog)
  if prog >= 1.0 then return end
  local bx, bw, barH = STATE.winPos.x + 12, STATE.winWidth - 24, 22
  local by = viewBot - barH - 2
  ui.drawRectFilled(vec2(bx, by), vec2(bx + bw, by + barH), t.cardBg, 2)
  ui.drawRect(vec2(bx, by), vec2(bx + bw, by + barH), t.winBorder, 2, 1.0)
  ENGINE.pushFontStyle("small")
  local pctInt = math.floor(prog * 100 + 0.5)
  local rem = math.max(0, (pfpState.socSyncTotal or 0) - (pfpState.socSyncDone or 0))
  local statusTxt = pfpState.socSyncInFlight
    and string.format("http://dbworks.net  —  Syncing %d profile(s)... (%d%%)", math.max(1, rem), pctInt)
    or string.format("http://dbworks.net  —  Rendering cached page... (%d%%)", pctInt)
  ui.setCursor(vec2(bx + 8, by + 4))
  ui.textColored(statusTxt, t.accent)

  local mW, mx0 = 108, bx + bw - 116
  ui.drawRect(vec2(mx0, by + 5), vec2(mx0 + mW, by + 16), t.btnBorder, 1, 1.0)
  local fillW = math.floor((mW - 4) * prog)
  for seg = 0, fillW - 1, 6 do
    ui.drawRectFilled(vec2(mx0 + 2 + seg, by + 7), vec2(mx0 + 2 + math.min(fillW, seg + 4), by + 14), t.accent, 0)
  end
  ENGINE.popFontStyle()
end

function SOCIAL.drawMyCard(ctx)
  local sx, sy, sw, gap, smallLineH, inView, t = ctx.sx, ctx.sy, ctx.sw, ctx.gap, ctx.smallLineH, ctx.inView, ctx.t
  local barRad, trSoc = ctx.barRad, ctx.trSoc
  local myName, myProf = ctx.myName, ctx.myProf
  local styleTag, styleDesc = SOCIAL.classifyDrivingStyle(myProf)
  local licGrade, licGradeCol = pfpState.getLicenseRank(myProf, t)

  local avUrl = SOCIAL.getActiveMyAvatarUrl() or (myProf and myProf.pfpUrl) or nil
  local activeQuote = SOCIAL.getSavedCustomQuote()
  if activeQuote == "" and myProf and myProf.quote and myProf.quote ~= "" then activeQuote = myProf.quote end
  local hasMyQuote = (activeQuote ~= "")
  local qStripH = hasMyQuote and 26 or 0
  local qExtraH = hasMyQuote and (qStripH + gap) or 0
  local photoSz, plateH = 56, 56
  local editDrawerH = pfpState.editOpen and 28 or 0
  local hasDriftVault = ((myProf.driftPts or 0) > 0 or (myProf.driftLast5 and myProf.driftLast5 ~= ""))
  local vaultBoxH = hasDriftVault and 71 or 44
  local kpiH, barH, sigH, detH = 48, 24, 84, 42
  local licCardH = qExtraH + plateH + editDrawerH + kpiH + vaultBoxH + barH + sigH + detH + (gap * 6) + 14
  UI.drawAccentCard(sx, sy, sw, licCardH, t)

  local ix, iw, curY = sx + 10, sw - 20, sy + 7
  if hasMyQuote then
    if ENGINE.isThemeFxEnabled() and trSoc and trSoc.quoteStrip then
      trSoc.quoteStrip(vec2(ix, curY), vec2(iw, qStripH), activeQuote, t)
    else
      ui.drawRectFilled(vec2(ix, curY), vec2(ix + iw, curY + qStripH), t.btnBg, barRad)
      ui.drawRectFilled(vec2(ix, curY + 4), vec2(ix + 2.5, curY + qStripH - 4), t.accent, 1)
      ENGINE.pushFontStyle("small")
      local rawMq = activeQuote
      local qDisp = "\"" .. rawMq .. "\""
      while #rawMq > 1 and ui.measureText(qDisp).x > (iw - 18) do
        rawMq = string.sub(rawMq, 1, #rawMq - 1)
        qDisp = "\"" .. rawMq .. "...\""
      end
      ui.setCursor(vec2(ix + 9, curY + math.max(2, math.floor((qStripH - smallLineH) * 0.5))))
      ui.textColored(qDisp, t.textPrimary)
      ENGINE.popFontStyle()
    end
    curY = curY + qStripH + gap
  end

  local hasImg, nextZoom = SOCIAL.drawAvatarBox(vec2(ix, curY), photoSz, avUrl, pfpState.myZoomed, "myHoverAlpha", inView, t)
  pfpState.myZoomed = hasImg and nextZoom or false

  local npX = ix + photoSz + 12
  ENGINE.pushFontStyle("small")
  local editLbl = pfpState.editOpen and "Close" or "Edit Quote"
  local editW = math.max(64, math.ceil(ui.measureText(editLbl).x) + 14)
  if UI.drawBtn(vec2(ix + iw - editW, curY), vec2(editW, math.ceil(smallLineH) + 6), editLbl, pfpState.editOpen, "small") then
    pfpState.editOpen = not pfpState.editOpen
    if pfpState.editOpen then
      pfpState.quoteDraft = SOCIAL.getSavedCustomQuote()
    end
  end
  ENGINE.popFontStyle()

  ENGINE.pushFontStyle("title")
  local hugeM = ui.measureText(myName)
  local nameRowY = curY + math.max(0, math.floor((plateH - hugeM.y) * 0.5))
  ui.setCursor(vec2(npX, nameRowY))
  ui.textColored(myName, t.titleText)
  local rankBadge = "[" .. licGrade .. "]"
  local rkM = ui.measureText(rankBadge)
  local rkX = npX + hugeM.x + 10
  if rkX + rkM.x <= (ix + iw - editW - 8) then
    ui.setCursor(vec2(rkX, nameRowY + math.max(0, math.floor((hugeM.y - rkM.y) * 0.5))))
    ui.textColored(rankBadge, licGradeCol)
  end
  ENGINE.popFontStyle()
  local myFrCnt = #SOCIAL.getMyFriendsList()
  ENGINE.pushFontStyle("small")
  local frBadge = string.format("Friends: %d", myFrCnt)
  local frM = ui.measureText(frBadge)
  if rkX + rkM.x + frM.x + 18 <= (ix + iw - editW - 8) then
    ui.setCursor(vec2(rkX + rkM.x + 10, nameRowY + math.max(0, math.floor((hugeM.y - frM.y) * 0.5))))
    ui.textColored(frBadge, t.accent)
  end
  ENGINE.popFontStyle()
  curY = curY + plateH + gap

  if pfpState.editOpen then
    ENGINE.pushFontStyle("small")
    local inpW = math.max(120, iw - 114)
    local p2 = vec2(ix, curY)
    ui.setCursor(p2)
    local u2 = ui.inputText("##pfpQuote", pfpState.quoteDraft or "", ui.InputTextFlags.None, vec2(inpW, 22))
    if u2 ~= nil then pfpState.quoteDraft = string.sub(string.gsub(u2, "[%c;|]", ""), 1, 42) end
    if (pfpState.quoteDraft or "") == "" then
      ui.setCursor(p2 + vec2(6, 4)); ui.textColored("Driver quote (optional, max 42 chars)", t.textMuted)
    end
    local bx = ix + inpW + 4
    if UI.drawBtn(vec2(bx, curY), vec2(50, 22), "Save", true, "small") then
      SOCIAL.setSavedCustomQuote(pfpState.quoteDraft); pfpState.editOpen = false
    end
    if UI.drawBtn(vec2(bx + 54, curY), vec2(56, 22), "Clear", false, "small") then
      pfpState.quoteDraft = ""; SOCIAL.setSavedCustomQuote(""); pfpState.editOpen = false
    end
    ENGINE.popFontStyle()
    curY = curY + editDrawerH
  end

  local kpiW = math.floor((iw - 12) / 3)
  for idx, k in ipairs({
    { num = tostring(myProf.stages or 0),  lbl = "TRACKS",     col = t.titleText },
    { num = tostring(myProf.runs or 0),    lbl = "TOTAL RUNS", col = t.accent },
    { num = tostring(myProf.podiums or 0), lbl = "PODIUMS",    col = t.gold }
  }) do
    local kx = ix + (idx - 1) * (kpiW + 6)
    ui.drawRectFilled(vec2(kx, curY), vec2(kx + kpiW, curY + kpiH), t.btnBg, barRad)
    ui.drawRectFilled(vec2(kx, curY), vec2(kx + kpiW, curY + 2.5), k.col, 0)
    ENGINE.pushFontStyle("title")
    ui.setCursor(vec2(kx + math.floor((kpiW - ui.measureText(k.num).x) * 0.5), curY + 5)); ui.textColored(k.num, k.col)
    ENGINE.popFontStyle()
    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(kx + math.floor((kpiW - ui.measureText(k.lbl).x) * 0.5), curY + 30)); ui.textColored(k.lbl, t.textMuted)
    ENGINE.popFontStyle()
  end
  curY = curY + kpiH + gap
  local myVaultH = SOCIAL.drawDisciplineVaultCards(ix, curY, iw, myProf, barRad, t)
  curY = curY + myVaultH + gap

  ui.drawRectFilled(vec2(ix, curY), vec2(ix + iw, curY + barH), t.btnBg, barRad)
  ENGINE.pushFontStyle("small")
  local myDispFav = (myProf.favCar and myProf.favCar ~= "" and myProf.favCar ~= "Unknown") and STATE.getCarLabel(myProf.favCar) or "Unknown"
  ui.setCursor(vec2(ix + 8, curY + 5)); ui.textColored("FAV: " .. myDispFav, t.titleText)
  local pbTxt = "STAGE PB: " .. (myProf.bestRank or "--") .. " (" .. (myProf.bestTime or "--") .. ")"
  ui.setCursor(vec2(ix + iw - ui.measureText(pbTxt).x - 8, curY + 5)); ui.textColored(pbTxt, t.accent)
  ENGINE.popFontStyle()
  curY = curY + barH + gap

  ui.drawRectFilled(vec2(ix, curY), vec2(ix + iw, curY + sigH), t.btnBg, barRad)
  ENGINE.pushFontStyle("small")
  ui.setCursor(vec2(ix + 8, curY + 4)); ui.textColored("DRIVING SIGNATURE", t.textMuted)
  ENGINE.popFontStyle()
  ENGINE.pushFontStyle("title")
  ui.setCursor(vec2(ix + 8, curY + 18)); ui.textColored(styleTag, t.accent)
  ENGINE.popFontStyle()
  ENGINE.pushFontStyle("small")
  ui.setCursor(vec2(ix + 8, curY + 41)); ui.textColored(styleDesc, t.textPrimary)
  local wotPct, brkPct = math.max(0, math.min(100, myProf.wot or 0)), math.max(0, math.min(100, myProf.brk or 0))
  local bX, bY, bW = ix + 8, curY + 61, iw - 16
  ui.drawRectFilled(vec2(bX, bY), vec2(bX + bW, bY + 7), t.cardBg, 2)
  if wotPct > 0 then ui.drawRectFilled(vec2(bX, bY), vec2(bX + math.floor(bW * (wotPct / 100)), bY + 7), t.gainText, 2) end
  if brkPct > 0 then ui.drawRectFilled(vec2(bX + bW - math.floor(bW * (brkPct / 100)), bY), vec2(bX + bW, bY + 7), t.gapText, 2) end
  ui.setCursor(vec2(bX, bY + 9)); ui.textColored(string.format("WOT: %d%%", wotPct), t.gainText)
  local brkLbl = string.format("BRAKE: %d%%", brkPct)
  ui.setCursor(vec2(bX + bW - ui.measureText(brkLbl).x, bY + 9)); ui.textColored(brkLbl, t.gapText)
  ENGINE.popFontStyle()
  curY = curY + sigH + gap

  local detW = math.floor((iw - 18) / 4)
  ENGINE.pushFontStyle("small")
  for idx, d in ipairs({
    { lbl = "AVG SLIDE",  val = tostring(myProf.slide or 0) .. " s" },
    { lbl = "4W AIRTIME", val = tostring(myProf.air or 0) .. " s" },
    { lbl = "PEAK LAT G", val = tostring(myProf.latG or 0) .. " G" },
    { lbl = "AVG DAMAGE", val = tostring(myProf.dmg or 0) .. "%" }
  }) do
    local dx = ix + (idx - 1) * (detW + 6)
    ui.drawRectFilled(vec2(dx, curY), vec2(dx + detW, curY + detH), t.btnBg, barRad)
    ui.setCursor(vec2(dx + math.max(3, math.floor((detW - ui.measureText(d.lbl).x) * 0.5)), curY + 5)); ui.textColored(d.lbl, t.textMuted)
    ui.setCursor(vec2(dx + math.max(3, math.floor((detW - ui.measureText(d.val).x) * 0.5)), curY + 21)); ui.textColored(d.val, t.textPrimary)
  end
  ENGINE.popFontStyle()
  ctx.curY = sy + licCardH + gap
end

SOCIAL.activeTab = SOCIAL.activeTab or "live"
SOCIAL.pageIdx = SOCIAL.pageIdx or 1

function SOCIAL.drawDriverMiniCard(cx, cy, cardW, cardH, drv, slotTag, inView, barRad, t)
  local cPos, cSz = vec2(cx, cy), vec2(cardW, cardH)
  local canInteract = inView and (pfpState.zoomModalUrl == nil)
  local hov = canInteract and UI.isHovered(cx, cy, cardW, cardH)
  local isFr = SOCIAL.isServerFriend(drv.pid or drv.name)
  local isMut = SOCIAL.isMutualFriend(drv.pid or drv.name)

  ui.drawRectFilled(cPos, cPos + cSz, isFr and t.accentSoft or t.btnBg, barRad)
  ui.drawRect(cPos, cPos + cSz, hov and t.accent or (isMut and t.gold or (isFr and t.accent or t.btnBorder)), barRad, (hov or isFr) and 1.2 or 1.0)

  ui.drawCircleFilled(vec2(cx + 10, cy + 12), 4.0, drv.isOnline and drv.statusCol or t.btnBorder, 10)
  local starPos = vec2(cx + cardW - 26, cy + 3)
  local starHov = canInteract and UI.isHovered(starPos.x, starPos.y, 22, 18)
  ui.setCursor(vec2(starPos.x + 3, starPos.y + 1))
  ui.textColored(isMut and "[M]" or (isFr and "[*]" or "[+]"), (isMut or isFr or starHov) and t.gold or t.textMuted)
  if starHov and ui.mouseClicked(ui.MouseButton.Left) then
    SOCIAL.toggleServerFriend(drv.name, drv.pid)
  elseif hov and not starHov and ui.mouseClicked(ui.MouseButton.Left) then
    SOCIAL.openLicenseViewer(drv.name, drv.carId, drv.pid)
  end

  local cProf = SOCIAL.profByDriver[string.lower(drv.name)]
  local dCache = (drv.pid and drv.pid ~= "" and pfpState.cacheByPid) and pfpState.cacheByPid[string.upper(drv.pid)] or nil
  local miniUrl = (cProf and cProf.pfpUrl) or (dCache and dCache.pfpUrl) or nil
  SOCIAL.drawAvatarBox(vec2(cx + math.floor((cardW - 50) * 0.5), cy + 16), 50, miniUrl, false, "gridHover_" .. slotTag, false, t)

  local dispName = (#drv.name > 14) and (string.sub(drv.name, 1, 12) .. "..") or drv.name
  ui.setCursor(vec2(cx + math.max(4, math.floor((cardW - ui.measureText(dispName).x) * 0.5)), cy + 70))
  ui.textColored(dispName, (hov or drv.isOnline) and t.titleText or t.textPrimary)

  local stTxt = drv.isOnline and drv.status or (isMut and "MUTUAL" or "OFFLINE")
  ui.setCursor(vec2(cx + math.max(4, math.floor((cardW - ui.measureText(stTxt).x) * 0.5)), cy + 85))
  ui.textColored(stTxt, drv.isOnline and drv.statusCol or (isMut and t.gold or t.textMuted))
end

function SOCIAL.drawPaddockGrid(ctx)
  local sx, sw, gap, smallLineH, t, barRad, inView, myName = ctx.sx, ctx.sw, ctx.gap, ctx.smallLineH, ctx.t, ctx.barRad, ctx.inView, ctx.myName
  local curY = ctx.curY

  if not animState.cachedSocialDrivers or ((STATE.timer or 0) - (animState.lastSocialSync or -10)) >= 0.5 then
    animState.lastSocialSync = STATE.timer or 0
    local sim = ac.getSim()
    local totalCars = (sim and sim.carsCount) or 1
    local myLow = string.lower(myName)
    local rosterMap, onlineList = {}, {}

    for kLow, info in pairs(SOCIAL.allServerDrivers) do
      if kLow ~= myLow then
        rosterMap[kLow] = { pid = info.pid or "", name = info.name, carId = info.carId, carName = STATE.getCarLabel(info.carId), isOnline = false, status = "OFFLINE", statusCol = t.textMuted }
      end
    end
    for i = 1, totalCars - 1 do
      local c = ac.getCar(i)
      local rawName = (ac.getDriverName and ac.getDriverName(i)) or ""
      local dName = string.gsub(rawName, "^%s*(.-)%s*$", "%1")
      local dLow = string.lower(dName)
      local slotConnected = c and (c.isConnected == true)
      if slotConnected and dName ~= "" and dLow ~= myLow then
        local cid = (ac.getCarID and ac.getCarID(i)) or ""
        local inPit = (c.isInPit or c.isInPitlane) and true or false
        local spd = c.speedKmh or 0
        local prevInfo = rosterMap[dLow] or SOCIAL.allServerDrivers[dLow]
        local entry = {
          pid = prevInfo and prevInfo.pid or "", name = dName, carId = cid, carName = STATE.getCarLabel(cid),
          isOnline = true, status = inPit and "IN PITS" or ((spd > 12) and "ON STAGE" or "STAGED"),
          statusCol = inPit and t.textMuted or ((spd > 12) and t.gainText or t.accent)
        }
        rosterMap[dLow] = entry
        table.insert(onlineList, entry)
      end
    end
    table.sort(onlineList, function(a, b) return string.lower(a.name) < string.lower(b.name) end)
    local recentList = {}
    for _, entry in pairs(rosterMap) do table.insert(recentList, entry) end
    table.sort(recentList, function(a, b)
      if a.isOnline ~= b.isOnline then return a.isOnline end
      return string.lower(a.name) < string.lower(b.name)
    end)
    local friendEntries = {}
    for _, fPid in ipairs(SOCIAL.getMyFriendsList()) do
      local dName = (SOCIAL.driverByPid and SOCIAL.driverByPid[fPid]) or ("Driver #" .. fPid)
      local live = rosterMap[string.lower(dName)]
      table.insert(friendEntries, live or { pid = fPid, name = dName, carId = "", carName = "Rally Car", isOnline = false, status = "OFFLINE", statusCol = t.textMuted })
    end
    animState.cachedSocialDrivers = rosterMap
    animState.cachedOnlineList = onlineList
    animState.cachedRecentList = recentList
    animState.cachedFriendEntries = friendEntries
  end
  local onlineList = animState.cachedOnlineList or {}
  local recentList = animState.cachedRecentList or {}
  local friendEntries = animState.cachedFriendEntries or {}

  local cols = (sw >= 560) and 4 or 2
  local cardW = math.floor((sw - 16 - (cols - 1) * gap) / cols)
  local cardH = 102
  local hdrH = math.ceil(smallLineH) + 10

  local top8Count = math.min(8, #friendEntries)
  local top8Rows = math.max(1, math.ceil(math.max(1, top8Count) / cols))
  local top8BoxH = hdrH + ((top8Count > 0) and (top8Rows * (cardH + gap) + 4) or 28)
  UI.drawAccentCard(sx, curY, sw, top8BoxH, t)

  ENGINE.pushFontStyle("small")
  ui.setCursor(vec2(sx + 10, curY + 5))
  ui.textColored(string.format("%s'S TOP 8 FRIENDS (%d TOTAL)", string.upper(myName), #friendEntries), t.cardTitle)
  local cdLeft = math.max(0, math.ceil(15.0 - ((STATE.timer or 0) - (pfpState.lastManualRefresh or -20))))
  local refLbl = pfpState.socSyncInFlight and "Syncing..." or ((cdLeft > 0) and string.format("Refresh (%ds)", cdLeft) or "Refresh")
  local refW = math.max(76, math.ceil(ui.measureText(refLbl).x) + 14)
  if UI.drawBtn(vec2(sx + sw - refW - 8, curY + 2), vec2(refW, math.ceil(smallLineH) + 5), refLbl, (cdLeft == 0 and not pfpState.socSyncInFlight), "small") then
    if cdLeft == 0 and not pfpState.socSyncInFlight then
      pfpState.lastManualRefresh = STATE.timer or 0
      NET.requestSocialDeltaSync(false)
    end
  end

  if top8Count == 0 then
    ui.setCursor(vec2(sx + 10, curY + hdrH + 4))
    ui.textColored("No friends added yet — click [+] on any driver in Live Paddock or Search below!", t.textMuted)
  else
    for idx = 1, top8Count do
      local cIdx, rIdx = (idx - 1) % cols, math.floor((idx - 1) / cols)
      SOCIAL.drawDriverMiniCard(sx + 8 + cIdx * (cardW + gap), curY + hdrH + rIdx * (cardH + gap), cardW, cardH, friendEntries[idx], "top8_" .. idx, inView, barRad, t)
    end
  end
  curY = curY + top8BoxH + gap

  local tabH = math.ceil(smallLineH) + 8
  local searchBarH = (SOCIAL.activeTab == "search") and 28 or 0
  local activeList = (SOCIAL.activeTab == "live") and onlineList
    or ((SOCIAL.activeTab == "recent") and recentList
    or ((SOCIAL.activeTab == "friends") and friendEntries or SOCIAL.searchResults))
  local perPage = cols * 2
  local totalPages = math.max(1, math.ceil(#activeList / perPage))
  if SOCIAL.pageIdx > totalPages then SOCIAL.pageIdx = totalPages end
  if SOCIAL.pageIdx < 1 then SOCIAL.pageIdx = 1 end

  local startIdx = (SOCIAL.pageIdx - 1) * perPage + 1
  local endIdx = math.min(#activeList, startIdx + perPage - 1)
  local pageCount = math.max(0, endIdx - startIdx + 1)
  local pageRows = math.max(1, math.ceil(math.max(1, pageCount) / cols))
  local pagerH = (totalPages > 1) and (tabH + 4) or 0
  local browserH = tabH + 10 + searchBarH + ((pageCount > 0) and (pageRows * (cardH + gap) + 4) or 28) + pagerH
  UI.drawAccentCard(sx, curY, sw, browserH, t)

  local tabW = math.floor((sw - 28) / 4)
  local tabs = {
    { id = "live",    lbl = string.format("Live (%d)", #onlineList) },
    { id = "recent",  lbl = string.format("Recent (%d)", #recentList) },
    { id = "friends", lbl = string.format("Friends (%d)", #friendEntries) },
    { id = "search",  lbl = "Search" }
  }
  for i, tb in ipairs(tabs) do
    if UI.drawBtn(vec2(sx + 8 + (i - 1) * (tabW + 4), curY + 5), vec2(tabW, tabH), tb.lbl, SOCIAL.activeTab == tb.id, "small") then
      SOCIAL.activeTab = tb.id; SOCIAL.pageIdx = 1
    end
  end

  local bodyY = curY + tabH + 10
  if SOCIAL.activeTab == "search" then
    local inpW = sw - 96
    ui.setCursor(vec2(sx + 8, bodyY))
    local qIn = ui.inputText("##socSearch", SOCIAL.searchDraft or "", ui.InputTextFlags.None, vec2(inpW, 22))
    if qIn ~= nil then SOCIAL.searchDraft = string.sub(string.gsub(qIn, "[|;\r\n%c]", ""), 1, 24) end
    if (SOCIAL.searchDraft or "") == "" then
      ui.setCursor(vec2(sx + 14, bodyY + 4)); ui.textColored("Search driver name or 4-char PID (min 2 chars)...", t.textMuted)
    end
    if UI.drawBtn(vec2(sx + 12 + inpW, bodyY), vec2(76, 22), SOCIAL.searchInFlight and "..." or "Search", not SOCIAL.searchInFlight, "small") then
      if not SOCIAL.searchInFlight then SOCIAL.pageIdx = 1; NET.requestProfileSearch(SOCIAL.searchDraft) end
    end
    bodyY = bodyY + searchBarH
  end

  if pageCount == 0 then
    ui.setCursor(vec2(sx + 10, bodyY + 4))
    local emptyMsg = (SOCIAL.activeTab == "live") and "No other drivers currently connected to the server."
      or ((SOCIAL.activeTab == "friends") and "Your friend list is empty."
      or (SOCIAL.searchInFlight and "Searching server directory..." or "Enter at least 2 characters and click Search."))
    ui.textColored(emptyMsg, t.textMuted)
  else
    for i = startIdx, endIdx do
      local rel = i - startIdx + 1
      local cIdx, rIdx = (rel - 1) % cols, math.floor((rel - 1) / cols)
      SOCIAL.drawDriverMiniCard(sx + 8 + cIdx * (cardW + gap), bodyY + rIdx * (cardH + gap), cardW, cardH, activeList[i], "tab_" .. rel, inView, barRad, t)
    end
  end

  if totalPages > 1 then
    local pgY = curY + browserH - pagerH
    if UI.drawBtn(vec2(sx + 8, pgY), vec2(74, tabH), "< Prev", SOCIAL.pageIdx > 1, "small") and SOCIAL.pageIdx > 1 then
      SOCIAL.pageIdx = SOCIAL.pageIdx - 1
    end
    local pgTxt = string.format("Page %d / %d", SOCIAL.pageIdx, totalPages)
    ui.setCursor(vec2(sx + math.floor((sw - ui.measureText(pgTxt).x) * 0.5), pgY + 4))
    ui.textColored(pgTxt, t.textMuted)
    if UI.drawBtn(vec2(sx + sw - 82, pgY), vec2(74, tabH), "Next >", SOCIAL.pageIdx < totalPages, "small") and SOCIAL.pageIdx < totalPages then
      SOCIAL.pageIdx = SOCIAL.pageIdx + 1
    end
  end

  ENGINE.popFontStyle()
  ctx.curY = curY + browserH + gap
end

function SOCIAL.drawSocialPage(winSize, viewTop, viewBot, viewH, btnH, smallLineH, gap, t)
  local tr = ENGINE.getActiveThemeRenderer()
  if ENGINE.isThemeFxEnabled() and tr and tr.socialPage then
    tr.socialPage(winSize, viewTop, viewBot, viewH, btnH, smallLineH, gap, t)
    return
  end
  local inView = UI.isHovered(STATE.winPos.x, viewTop, winSize.x, viewH)
  if inView and STATE.maxScrollY > 0 and ui.mouseWheel then
    local mw = ui.mouseWheel()
    local wy = (type(mw) == "number") and mw or (mw and mw.y or 0)
    if wy ~= 0 then STATE.scrollY = math.max(0, math.min(STATE.maxScrollY, STATE.scrollY - wy * 28)) end
  end
  STATE.scrollY = math.max(0, math.min(STATE.maxScrollY, STATE.scrollY))

  local sbPad = (STATE.maxScrollY > 0) and 8 or 0
  local sx, sy, sw = STATE.winPos.x + 12, viewTop + 2 - STATE.scrollY, STATE.winWidth - 24 - sbPad
  local myName = ac.getDriverName(0) or "Driver"
  local myCarId = (ac.getCarID and ac.getCarID(0)) or STATE.selectedCarId or ""

  if not pfpState.socialStampChecked then
    pfpState.socialStampChecked = true
    NET.requestSocialDeltaSync(false)
  end

  local ctx = SOCIAL._ctx
  ctx.winSize, ctx.viewTop, ctx.viewBot, ctx.viewH = winSize, viewTop, viewBot, viewH
  ctx.btnH, ctx.smallLineH, ctx.gap, ctx.t, ctx.trSoc = btnH, smallLineH, gap, t, tr
  ctx.inView, ctx.sx, ctx.sy, ctx.sw = inView, sx, sy, sw
  ctx.barRad = math.max(0, t.radius - 2)
  ctx.myName, ctx.myProf = myName, SOCIAL.buildFallbackProfile(myName, myCarId)

  local revealProg = SOCIAL.computeRealRevealProgress()
  local steppedReveal = (revealProg >= 0.99) and 1.0 or (math.floor(revealProg * 14) / 14)
  local clipBot = (steppedReveal >= 1.0) and viewBot or (viewTop + math.max(24, math.floor(viewH * steppedReveal)))

  ui.pushClipRect(vec2(STATE.winPos.x + 2, viewTop), vec2(STATE.winPos.x + winSize.x - 2, clipBot), true)
  if ENGINE.isThemeFxEnabled() and tr and tr.socialBg then
    tr.socialBg(vec2(STATE.winPos.x + 12, viewTop), vec2(STATE.winWidth - 24, viewH), t)
  end

  SOCIAL.drawMyCard(ctx)
  SOCIAL.drawPaddockGrid(ctx)

  local totalH = (ctx.curY + btnH + 8 + STATE.scrollY) - viewTop
  STATE.maxScrollY = math.max(0, totalH - viewH)
  ui.popClipRect()
  SOCIAL.drawRealIeStatusBar(viewBot, t, revealProg)
  STATE.scrollY = animState.drawScrollbar("main", STATE.winPos.x + winSize.x - 7, viewTop, viewBot, STATE.scrollY, STATE.maxScrollY, totalH, t)
  UI.drawPageChrome(winSize, t)
end

APPS.REGISTRY = {
  { id = "boot_bench",      code = "01", title = "BOOT SCREEN BENCH",    desc = "Preview all 8 brand startup sequences on demand",                     kind = "builtin" },
  { id = "race_pager",      code = "02", title = "PAGER",                desc = "DBWorks DW-2001 collapsible pager & Discord pocket PDA",              kind = "external", module = "race_pager", frameless = true },
  { id = "race_toy_rhythm", code = "03", title = "PEDAL MODULATION LAB", desc = "Smooth throttle & trail-braking trainer (race_toy_rhythm.lua)",       kind = "external", module = "race_toy_rhythm" },
  { id = "race_minigame",   code = "04", title = "PADDOCK ARCADE",       desc = "Keyboard mini-game for start-line downtime (race_minigame.lua)",      kind = "external", module = "race_minigame" }
}

function APPS.drawBuiltinBootBench(sx, sy, sw, smallBtnH, gap, t)
  local bStyles = {
    { id = "modern", name = "[RACE] 2.0" }, { id = "alpine", name = "ALPINE CVA" },
    { id = "motec",  name = "MoTeC ADL" },  { id = "hks",    name = "HKS CAMP" },
    { id = "defi",   name = "Defi-Link" },  { id = "apexi",  name = "APEXi RSM" },
    { id = "trip",   name = "STACK ST8100" },{ id = "sony",   name = "Sony GT / ES" }
  }
  local rows = 4
  local cardH = 30 + rows * (smallBtnH + gap) + 4
  UI.drawAccentCard(sx, sy, sw, cardH, t)
  local ix, iw = sx + 10, sw - 20

  ENGINE.pushFontStyle("small")
  ui.setCursor(vec2(ix, sy + 6))
  ui.textColored("TOY // 8-BRAND BOOT ANIMATION BENCH", t.cardTitle)
  local colW = math.floor((iw - gap) / 2)
  for idx, b in ipairs(bStyles) do
    local cIdx = (idx - 1) % 2
    local rIdx = math.floor((idx - 1) / 2)
    local bx = ix + cIdx * (colW + gap)
    local by = sy + 28 + rIdx * (smallBtnH + gap)
    if UI.drawBtn(vec2(bx, by), vec2(colW, smallBtnH), "Play: " .. b.name, false, "small") then
      animState.previewBootStyle = b.id
      animState.bootReturnPage = "apps"
      animState.bootTimer = 0
      animState.bootDur = ENGINE.nextBootDuration()
    end
  end
  ENGINE.popFontStyle()
  return cardH + gap
end

APPS.openAppPopout = function(app)
  if not app then return end
  if app.frameless then
    if ac.broadcastSharedEvent then
      ac.broadcastSharedEvent("race.mobile.toggle", {})
    end
    return
  end
  if not APPS.appLoaderState.winOpen then
    APPS.appLoaderState.winPos = vec2(STATE.winPos.x + STATE.winWidth + 12, STATE.winPos.y)
  end
  APPS.appLoaderState.winOpen = true
  if app.kind == "builtin" then
    APPS.appLoaderState.activeBuiltin = app.id
    APPS.appLoaderState.treePhase = "idle"
    STATE.activeAppletId = nil
  else
    APPS.appLoaderState.activeBuiltin = nil
    APPS.loadExternalApplet(app.module)
    STATE.activeAppletId = app.module
    STATE.activeAppletTitle = app.title
  end
end

function APPS.drawAppPopoutWindow(frameDt)
  if not APPS.appLoaderState.winOpen then return end
  if not APPS.appLoaderState.activeBuiltin and not STATE.activeAppletId then
    APPS.appLoaderState.winOpen = false
    return
  end
  local t = ENGINE.getTheme()
  local isBoot = (APPS.appLoaderState.activeBuiltin == "boot_bench")
  local wSz = vec2(420, isBoot and 196 or 260)
  local mp = ui.mousePos()

  local inH = mp.x >= APPS.appLoaderState.winPos.x and mp.x <= (APPS.appLoaderState.winPos.x + wSz.x - 32)
          and mp.y >= APPS.appLoaderState.winPos.y and mp.y <= (APPS.appLoaderState.winPos.y + 28)
  if inH and ui.mouseClicked(ui.MouseButton.Left) then
    APPS.appLoaderState.dragging = true
    APPS.appLoaderState.dragOffset = mp - APPS.appLoaderState.winPos
  end
  if APPS.appLoaderState.dragging then
    if ui.mouseDown(ui.MouseButton.Left) then
      APPS.appLoaderState.winPos = mp - APPS.appLoaderState.dragOffset
    else
      APPS.appLoaderState.dragging = false
    end
  end

  ENGINE.drawWinFrame(APPS.appLoaderState.winPos, wSz)
  local titleStr = isBoot and "[APP] BOOT SCREEN BENCH"
    or ("[APP] " .. string.upper(STATE.activeAppletTitle ~= "" and STATE.activeAppletTitle or "MODULE"))
  ui.setCursor(APPS.appLoaderState.winPos + vec2(12, 6))
  ENGINE.pushFontStyle("title")
  ui.textColored(titleStr, t.accent)
  ENGINE.popFontStyle()

  if UI.drawBtn(APPS.appLoaderState.winPos + vec2(wSz.x - 32, 6), vec2(24, 20), "X", false, "small") then
    APPS.appLoaderState.winOpen = false
    APPS.appLoaderState.activeBuiltin = nil
    STATE.activeAppletId = nil
    return
  end

  local bx, by, bw = APPS.appLoaderState.winPos.x + 12, APPS.appLoaderState.winPos.y + 36, wSz.x - 24
  if isBoot then
    APPS.drawBuiltinBootBench(bx, by, bw, 22, 6, t)
  else
    local entry = STATE.activeAppletId and APPS.loadedApplets[STATE.activeAppletId] or nil
    if entry and entry.ok and entry.mod and entry.mod.drawUI then
      local ctx = {
        theme = t, car = STATE.getCar(), sim = ac.getSim(), sendCmd = NET.sendCmd,
        pushFont = ENGINE.pushFontStyle, popFont = ENGINE.popFontStyle, drawBtn = UI.drawBtn, drawCard = UI.drawAccentCard,
        back = function() APPS.appLoaderState.winOpen = false; STATE.activeAppletId = nil end
      }
      pcall(entry.mod.drawUI, vec2(bx, by), vec2(bw, wSz.y - 46), frameDt or 0.016, ctx)
    else
      local rawErr = tostring((entry and entry.err) or "")
      local isMissing = (rawErr == "" or string.find(string.lower(rawErr), "not found", 1, true) ~= nil)
      UI.drawAccentCard(bx, by, bw, 74, t)
      ENGINE.pushFontStyle("small")
      ui.setCursor(vec2(bx + 10, by + 10))
      ui.textColored(isMissing and "APP NOT FOUND (COMING SOON)" or "APPLET LOAD ERROR", t.cardTitle)
      ui.setCursor(vec2(bx + 10, by + 30))
      ui.textColored(isMissing and "This module is currently under development." or rawErr, t.textPrimary)
      if UI.drawBtn(vec2(bx + 10, by + 48), vec2(bw - 20, 20), "Close", false, "small") then
        APPS.appLoaderState.winOpen = false
        STATE.activeAppletId = nil
      end
      ENGINE.popFontStyle()
    end
  end
end

function APPS.drawAppLoaderPage(winSize, viewTop, viewBot, viewH, btnH, smallLineH, gap, t)
  local inView = UI.isHovered(STATE.winPos.x, viewTop, winSize.x, viewH)
  if inView and STATE.maxScrollY > 0 and ui.mouseWheel then
    local mw = ui.mouseWheel()
    local wy = (type(mw) == "number") and mw or (mw and mw.y or 0)
    if wy ~= 0 then
      STATE.scrollY = math.max(0, math.min(STATE.maxScrollY, STATE.scrollY - wy * 28))
    end
  end
  STATE.scrollY = math.max(0, math.min(STATE.maxScrollY, STATE.scrollY))

  local tr = ENGINE.getActiveThemeRenderer()
  if ENGINE.isThemeFxEnabled() and tr and tr.appLoaderPage then
    local sbPad = (STATE.maxScrollY > 0) and 8 or 0
    local sx, sy, sw = STATE.winPos.x + 12, viewTop - STATE.scrollY, STATE.winWidth - 24 - sbPad
    ui.pushClipRect(vec2(STATE.winPos.x + 2, viewTop), vec2(STATE.winPos.x + winSize.x - 2, viewBot), true)
    local usedH = tr.appLoaderPage(vec2(sx, sy), vec2(sw, viewH), APPS.REGISTRY, t)
    if usedH then
      local totalH = (sy + usedH + 8 + STATE.scrollY) - viewTop
      STATE.maxScrollY = math.max(0, totalH - viewH)
    end
    ui.popClipRect()
    STATE.scrollY = animState.drawScrollbar("main", STATE.winPos.x + winSize.x - 7, viewTop, viewBot, STATE.scrollY, STATE.maxScrollY, viewH + STATE.maxScrollY, t)
    UI.drawPageChrome(winSize, t)
    return
  end

  local sbPad = (STATE.maxScrollY > 0) and 8 or 0
  local sx, sy, sw = STATE.winPos.x + 12, viewTop + 2 - STATE.scrollY, STATE.winWidth - 24 - sbPad
  local smallBtnH = math.max(22, math.ceil(smallLineH) + 8)
  local barRad = math.max(0, t.radius - 2)

  ui.pushClipRect(vec2(STATE.winPos.x + 2, viewTop), vec2(STATE.winPos.x + winSize.x - 2, viewBot), true)

  local curY = sy
  local itemH = math.max(48, smallBtnH + math.ceil(smallLineH) + 14)
  for _, app in ipairs(APPS.REGISTRY) do
    UI.drawAccentCard(sx, curY, sw, itemH, t)
    local ix, iw = sx + 10, sw - 20
    local isBuiltin = (app.kind == "builtin")
    local modCached = (not isBuiltin) and APPS.loadedApplets[app.module] or nil
    local statusLbl = isBuiltin and "BUILT-IN" or ((modCached and modCached.ok) and "LOADED" or "LUA MODULE")
    local statusCol = isBuiltin and t.gainText or ((modCached and modCached.ok) and t.accent or t.textMuted)

    ENGINE.pushFontStyle("small")
    local badgeW = math.max(76, math.ceil(ui.measureText(statusLbl).x) + 14)
    local launchW = 74
    local titleMaxW = iw - badgeW - launchW - 12

    ui.setCursor(vec2(ix, curY + 7))
    ui.textColored(app.code .. "  |  " .. app.title, t.titleText)

    local bPos = vec2(ix + iw - launchW - badgeW - 6, curY + 5)
    ui.drawRectFilled(bPos, bPos + vec2(badgeW, smallBtnH - 2), t.btnBg, barRad)
    ui.setCursor(vec2(bPos.x + math.max(4, math.floor((badgeW - ui.measureText(statusLbl).x) * 0.5)), bPos.y + 3))
    ui.textColored(statusLbl, statusCol)

    local isOpen = APPS.appLoaderState.winOpen and ((isBuiltin and APPS.appLoaderState.activeBuiltin == app.id) or (not isBuiltin and STATE.activeAppletId == app.module))
    if UI.drawBtn(vec2(ix + iw - launchW, curY + 4), vec2(launchW, smallBtnH), isOpen and "Open" or "Launch", isOpen, "small") then
      APPS.openAppPopout(app)
    end

    ui.setCursor(vec2(ix + 2, curY + 6 + smallBtnH + 2))
    ui.textColored(app.desc, t.textMuted)
    ENGINE.popFontStyle()

    curY = curY + itemH + gap
  end

  local totalH = (curY + btnH + 8 + STATE.scrollY) - viewTop
  STATE.maxScrollY = math.max(0, totalH - viewH)
  ui.popClipRect()
  STATE.scrollY = animState.drawScrollbar("main", STATE.winPos.x + winSize.x - 7, viewTop, viewBot, STATE.scrollY, STATE.maxScrollY, totalH, t)
  UI.drawPageChrome(winSize, t)
end


APPS.MARKOV_TRANSITIONS = {
  -- 15: Clear
  [15] = { gate = "HOME BASE // BREEZY SUN", risk = "LOW", edges = { { 15, 3.8 }, { 31, 3.2 }, { 16, 2.2 }, { 17, 1.5 }, { 21, 0.6 }, { 19, 0.6 } } },
  -- 31: Windy
  [31] = { gate = "HOME BASE // NORTHERN BREEZE", risk = "LOW", edges = { { 15, 3.2 }, { 16, 2.5 }, { 31, 2.3 }, { 17, 1.5 }, { 19, 0.5 } } },
  -- 21: Mist
  [21] = { gate = "MORNING MIST // BURN-OFF", risk = "LOW", edges = { { 15, 3.0 }, { 16, 3.0 }, { 20, 1.5 } } },
  -- 20: Fog
  [20] = { gate = "DENSE FOG // LOW VISIBILITY", risk = "MED", edges = { { 16, 4.0 }, { 21, 2.0 }, { 9, 0.03 }, { 12, 0.03 } } },
  -- 17: ScatteredClouds (Gate 1: 80% Rain / 20% Passing Clouds)
  [17] = { gate = "GATE 1 // RAIN FRONT (80% WET)", risk = "HIGH", edges = { { 6, 5.0 }, { 8, 3.0 }, { 16, 2.0 } } },
  -- 6: LightRain
  [6]  = { gate = "WET STAGE // LIGHT RAIN", risk = "HIGH", edges = { { 16, 7.5 }, { 8, 2.5 } } },
  -- 8: HeavyRain
  [8]  = { gate = "WET STAGE // HEAVY DOWNPOUR", risk = "HIGH", edges = { { 16, 6.5 }, { 0, 2.0 }, { 6, 1.5 } } },
  -- 19: OvercastClouds (Gate 2: ~84% Thunderstorm / ~15% Passing)
  [19] = { gate = "GATE 2 // STORM FRONT (84% THUNDER)", risk = "HIGH", edges = { { 0, 5.5 }, { 2, 3.0 }, { 16, 1.5 }, { 9, 0.04 }, { 12, 0.04 } } },
  -- 0: LightThunderstorm
  [0]  = { gate = "STORM CELL // LIGHT THUNDER", risk = "HIGH", edges = { { 16, 7.5 }, { 2, 2.5 } } },
  -- 2: HeavyThunderstorm
  [2]  = { gate = "SEVERE STORM // HEAVY THUNDER", risk = "HIGH", edges = { { 16, 8.0 }, { 0, 2.0 } } },
  -- 16: FewClouds (Gate 3: Sole Exit Back to Sunny/Windy - 75%)
  [16] = { gate = "GATE 3 // CLEARING EXIT (75% SUN)", risk = "LOW", edges = { { 15, 4.0 }, { 31, 3.5 }, { 16, 1.6 }, { 17, 0.7 }, { 0, 0.2 } } },
  -- 9 / 12: Rare Snow / Sleet Fluke
  [9]  = { gate = "COLD FLUKE // LIGHT SNOW", risk = "HIGH", edges = { { 16, 1.0 } } },
  [12] = { gate = "COLD FLUKE // LIGHT SLEET", risk = "HIGH", edges = { { 16, 1.0 } } }
}

function APPS.degToCompass(deg)
  local dirs = { "N", "NE", "E", "SE", "S", "SW", "W", "NW" }
  local idx = (math.floor(((deg % 360) + 22.5) / 45) % 8) + 1
  return dirs[idx] or "N"
end

function APPS.rollMarkovForecast(curW, forceReroll)
  local node = APPS.MARKOV_TRANSITIONS[curW] or APPS.MARKOV_TRANSITIONS[15]
  local totalW = 0
  for _, e in ipairs(node.edges) do totalW = totalW + e[2] end
  if totalW <= 0 then return node end

  local fc = APPS.weatherForecastState
  local weatherChanged = (fc.lastWeatherId ~= curW)
  if forceReroll or weatherChanged then
    fc.lastWeatherId = curW
    local r = math.random() * totalW
    local acc, picked = 0, node.edges[1]
    for _, e in ipairs(node.edges) do
      acc = acc + e[2]
      if r <= acc then picked = e break end
    end
    local second = (picked == node.edges[1] and node.edges[2]) or node.edges[1]
    fc.predictedId = picked[1]
    fc.predictedProb = math.max(1, math.floor((picked[2] / totalW) * 100 + 0.5))
    fc.runnerUpId = second and second[1] or picked[1]
    fc.runnerUpProb = second and math.max(1, math.floor((second[2] / totalW) * 100 + 0.5)) or 0
    -- Anchor outlook deadline to real wall-clock timer so Re-Scan preserves the 1:1 countdown
    if weatherChanged or not fc.targetRealTimer then
      fc.etaMins = math.random(12, 35)
      fc.targetRealTimer = (STATE.timer or 0) + (fc.etaMins * 60)
    end
  end
  return node
end

APPS.envScanner = {
  viewMode = "wx",         -- "wx" | "pov"
  headingUp = true,
  lastSampleT = -10,
  lastTickT = -10,
  lastGrip = nil,
  lastWet = nil,
  lastRain = nil,
  lastTrans = nil,
  transActive = false,
  transStartAt = nil,
  transRateEma = nil,
  lastKnownDurSec = 120.0,
  gripTrend = 0,
  rainTrend = 0,
  wetRatePerMin = 0,
  etaSec = nil,
  outrunDist = 0,
  outrunCurve = 0,
  outrunHill = 0,
  outrunLatOffset = 0,
  outrunSlices = nil,      -- [1..24] = { lat = m, dy = m } when spline available
  timeMinutes = 720,
  lastOutrunT = -10,
  carSheltered = false,
  wheelHydro = { 0, 0, 0, 0 },
  hydroLevel = "LOW",
  avgWheelMu = 1.0
}

function APPS.updateEnvScanner(car, sim)
  local sc = APPS.envScanner
  local nowT = STATE.timer or 0
  local dtFrame = (sc.lastTickT > 0) and math.max(0.001, math.min(0.25, nowT - sc.lastTickT)) or 0.016
  sc.lastTickT = nowT
  local dtSample = nowT - (sc.lastSampleT or -10)

  local curGrip, curWet, curRain, curWat, curTr = 1.0, 0.0, 0.0, 0.0, 0.0
  if sim then
    pcall(function()
      curGrip = sim.roadGrip or 1.0
      curWet  = sim.rainWetness or 0.0
      curRain = sim.rainIntensity or 0.0
      curWat  = sim.rainWater or 0.0
    end)
    pcall(function() curTr = sim.weatherTransition or 0.0 end)
  end

  -- Cache last known non-Dynamic weather ID so transitions never display "Dynamic"
  local rawWId = 15
  if sim then
    pcall(function() rawWId = sim.weatherType or 15 end)
  end
  if rawWId ~= 255 and APPS.wLabels[rawWId] then
    sc.lastSteadyWeatherId = rawWId
  end

  -- Detect WeatherFX transition start edge & maintain smooth live countdown timer
  local inBlend = (curTr > 0.005 and curTr < 0.995)
  if inBlend then
    if not sc.transActive then
      sc.transActive = true
      sc.transStartAt = nowT
      sc.transRateEma = (1.0 - curTr) / math.max(15.0, sc.lastKnownDurSec or 120.0)
      sc.etaSec = math.max(1, (1.0 - curTr) / sc.transRateEma)
      sc.etaJitterSec = math.random(-260, 280)
    elseif sc.etaSec ~= nil then
      sc.etaSec = math.max(1.0, sc.etaSec - dtFrame)
    end
  else
    if sc.transActive and sc.transStartAt and curTr >= 0.995 then
      local totalDur = nowT - sc.transStartAt
      if totalDur >= 8.0 and totalDur <= 1800.0 then
        sc.lastKnownDurSec = totalDur
      end
    end
    sc.transActive = false
    sc.transStartAt = nil
    sc.transRateEma = nil
    sc.etaSec = nil
  end

  if dtSample >= 0.5 then
    if sc.lastGrip ~= nil then
      local dg = curGrip - sc.lastGrip
      sc.gripTrend = (dg > 0.0005) and 1 or ((dg < -0.0005) and -1 or 0)
    end
    if sc.lastRain ~= nil then
      local dr = curRain - sc.lastRain
      sc.rainTrend = (dr > 0.001) and 1 or ((dr < -0.001) and -1 or 0)
    end
    if sc.lastWet ~= nil then
      sc.wetRatePerMin = ((curWet - sc.lastWet) * 100.0) * (60.0 / dtSample)
    end
    if inBlend and sc.lastTrans ~= nil then
      local dTr = (curTr - sc.lastTrans) / dtSample
      if dTr > 0.00015 then
        sc.transRateEma = sc.transRateEma and (sc.transRateEma * 0.72 + dTr * 0.28) or dTr
        local estRem = math.min(3599.0, math.max(1.0, (1.0 - curTr) / sc.transRateEma))
        sc.etaSec = sc.etaSec and (sc.etaSec * 0.65 + estRem * 0.35) or estRem
      end
    end
    sc.lastGrip, sc.lastWet, sc.lastRain, sc.lastTrans, sc.lastSampleT = curGrip, curWet, curRain, curTr, nowT
  end

  local spd = (car and car.speedKmh) or 0
  local spdFactor = math.max(0, math.min(1.35, (spd - 45.0) / 135.0))
  local watFactor = math.max(0, math.min(1.5, curWat * 2.2 + curWet * 0.35))
  local maxW = 0
  pcall(function()
    if car and car.wheels then
      for w = 0, 3 do
        local wh = car.wheels[w]
        if wh then
          local slip = math.abs(wh.ndSlip or 0)
          local load = wh.load or 2500
          local unloadBoost = (spd > 60 and load < 900) and 0.25 or 0
          local hRisk = math.max(0, math.min(1.0, (watFactor * spdFactor * 0.78) + (slip * 0.35) + unloadBoost))
          sc.wheelHydro[w + 1] = hRisk
          if hRisk > maxW then maxW = hRisk end
        end
      end
    end
  end)
  sc.avgWheelMu = curGrip
  sc.hydroLevel = (maxW >= 0.68) and "HIGH" or ((maxW >= 0.34) and "MED" or "LOW")
  sc.carSheltered = (STATE.inNoColZone == true)

  pcall(function()
    if sim then
      local okH, th = pcall(function() return sim.timeHours end)
      local okM, tm = pcall(function() return sim.timeMinutes end)
      if okH and okM and type(th) == "number" and type(tm) == "number" then
        sc.timeMinutes = ((math.floor(th) % 24) * 60) + (math.floor(tm) % 60)
      elseif sim.time then
        sc.timeMinutes = (sim.time / 60.0) % 1440.0
      end
      if sim.sunAngle then sc.sunAngle = sim.sunAngle end
    end
  end)

  -- OutRun Pseudo-3D Scanline Road State (smooth damped spline slices on splined tracks, classic curve on open-world)
  if sc.viewMode == "pov" and car then
    local dt = math.max(0.001, math.min(0.1, (ac.getDeltaT and ac.getDeltaT()) or 0.016))
    sc.outrunDist = (sc.outrunDist or 0) + (spd / 3.6) * dt

    if (nowT - (sc.lastOutrunT or -10)) >= 0.08 then
      sc.lastOutrunT = nowT
      local targetCurve, targetHill, targetLat = 0, 0, 0
      if ac.trackProgressToWorldCoordinate and STATE.hasValidTrackSpline() and car.position and car.look then
        local sp0 = car.splinePosition or 0
        local p0 = ac.trackProgressToWorldCoordinate(sp0)
        local trackLen = (sim and sim.trackLengthM and sim.trackLengthM > 100) and sim.trackLengthM or 3600.0
        local stepSp = 165.0 / (24.0 * trackLen)
        if p0 then
          local lx, lz = car.look.x or 0, car.look.z or -1
          local lLen = math.sqrt(lx * lx + lz * lz)
          local fwdX = (lLen > 0.001) and (lx / lLen) or 0
          local fwdZ = (lLen > 0.001) and (lz / lLen) or -1
          local rgtX, rgtZ = -fwdZ, fwdX
          local baseY = car.position.y or p0.y or 0
          sc.outrunSlices = sc.outrunSlices or {}
          for k = 1, 24 do
            local pk = ac.trackProgressToWorldCoordinate((sp0 + k * stepSp) % 1.0)
            if pk then
              local rawLat = math.max(-42.0, math.min(42.0, (pk.x - p0.x) * rgtX + (pk.z - p0.z) * rgtZ))
              local rawDy  = math.max(-18.0, math.min(18.0, pk.y - baseY))
              local prevS = sc.outrunSlices[k]
              if prevS then
                prevS.lat = prevS.lat + (rawLat - prevS.lat) * 0.25
                prevS.dy  = prevS.dy + (rawDy - prevS.dy) * 0.25
              else
                sc.outrunSlices[k] = { lat = rawLat, dy = rawDy }
              end
            end
          end
          local farS = sc.outrunSlices[24]
          if farS then
            targetCurve = math.max(-1.15, math.min(1.15, farS.lat / 42.0))
            targetHill = math.max(-0.75, math.min(0.75, farS.dy / 18.0))
          end
          local latCar = (car.position.x - p0.x) * rgtX + (car.position.z - p0.z) * rgtZ
          targetLat = math.max(-1.1, math.min(1.1, latCar / 8.0))
        else
          sc.outrunSlices = nil
        end
      else
        sc.outrunSlices = nil
        local latG = (car.acceleration and car.acceleration.x) or 0
        targetCurve = math.max(-1.15, math.min(1.15, -latG * 0.85))
        targetHill = (car.look and car.look.y) and math.max(-0.65, math.min(0.65, car.look.y * 2.2)) or 0
      end
      sc.outrunCurve = (sc.outrunCurve or 0) + (targetCurve - (sc.outrunCurve or 0)) * 0.22
      sc.outrunHill = (sc.outrunHill or 0) + (targetHill - (sc.outrunHill or 0)) * 0.22
      sc.outrunLatOffset = (sc.outrunLatOffset or 0) + (targetLat - (sc.outrunLatOffset or 0)) * 0.30
    end
  end
end
function APPS.getTrackBriefingData()
  local sim = ac.getSim()
  local car = STATE.getCar()
  APPS.updateEnvScanner(car, sim)

  local trkName = "Unknown Stage"
  pcall(function()
    if ac.getTrackName then trkName = ac.getTrackName() or STATE.getTrackKeySafe() end
  end)
  local wType, nextWType, wTrans = 15, 15, 0
  local gripPct, ambT, roadT, windSpd, windDeg = 100, 16, 20, 0, 0
  local rainInt, rainWet, rainWat = 0, 0, 0
  local clockStr = "12:00"
  if sim then
    pcall(function()
      wType = sim.weatherType or 15
      if wType == 255 or not APPS.wLabels[wType] then
        local prevW = nil
        pcall(function() prevW = sim.prevWeatherType end)
        wType = (prevW and APPS.wLabels[prevW]) and prevW or (APPS.envScanner.lastSteadyWeatherId or 15)
      end
      gripPct = math.floor(((sim.roadGrip or 1.0) * 100) + 0.5)
      ambT = math.floor((sim.ambientTemperature or 16) + 0.5)
      roadT = math.floor((sim.roadTemperature or 20) + 0.5)
      windSpd = math.floor((sim.windSpeedKmh or 0) + 0.5)
      windDeg = math.floor((sim.windDirectionDeg or 0) + 0.5)
      rainInt = sim.rainIntensity or 0
      rainWet = sim.rainWetness or 0
      rainWat = sim.rainWater or 0
      local okH, th = pcall(function() return sim.timeHours end)
      local okM, tm = pcall(function() return sim.timeMinutes end)
      if okH and okM and type(th) == "number" and type(tm) == "number" then
        clockStr = string.format("%02d:%02d", math.floor(th) % 24, math.floor(tm) % 60)
      elseif sim.time then
        local mins = math.floor((sim.time / 60) % 1440)
        clockStr = string.format("%02d:%02d", math.floor(mins / 60), mins % 60)
      end
    end)
    pcall(function()
      nextWType = sim.nextWeatherType or wType
      wTrans = sim.weatherTransition or 0
    end)
  end
  local node = APPS.rollMarkovForecast(wType, false)
  return {
    trackName = trkName,
    trackId = STATE.getTrackKeySafe(),
    clock = clockStr,
    grip = gripPct,
    ambTemp = ambT,
    roadTemp = roadT,
    windSpeed = windSpd,
    windDir = APPS.degToCompass(windDeg),
    windDeg = windDeg,
    rainIntensity = rainInt,
    rainMmH = rainInt * 12.0,
    wetPct = math.floor(rainWet * 100 + 0.5),
    waterMm = rainWat * 3.0,
    curWeather = wType,
    nextWeather = nextWType,
    transition = wTrans,
    node = node,
    forecast = APPS.weatherForecastState,
    scanner = APPS.envScanner
  }
end

function UI.drawVectorTrendTri(cx, cy, dir, col)
  if dir == 0 then return end
  ui.pathClear()
  if dir > 0 then
    ui.pathLineTo(vec2(cx, cy - 3.5))
    ui.pathLineTo(vec2(cx + 4, cy + 3.5))
    ui.pathLineTo(vec2(cx - 4, cy + 3.5))
  else
    ui.pathLineTo(vec2(cx - 4, cy - 3.5))
    ui.pathLineTo(vec2(cx + 4, cy - 3.5))
    ui.pathLineTo(vec2(cx, cy + 3.5))
  end
  ui.pathFillConvex(col)
end

function UI.drawPovSonarCanvas(x0, y0, w, h, info, t)
  local sc = info.scanner
  local car = STATE.getCar()
  local cx = x0 + math.floor(w * 0.5)
  local hillShift = math.floor((sc.outrunHill or 0) * (h * 0.14))
  local horY = math.max(y0 + 34, math.min(y0 + h - 54, y0 + math.floor(h * 0.44) - hillShift))
  local botY = y0 + h - 1

  -- 1. Time-of-Day & Weather Reactive Sky Palette (uses both sim.sunAngle & sim.time)
  local mins = sc.timeMinutes or 720
  local sunAng = sc.sunAngle
  local isNight = (sunAng and sunAng >= 89.0) or (mins >= 1230 or mins < 330)
  local isTwilight = (not isNight) and ((sunAng and sunAng >= 77.0) or (mins >= 330 and mins < 450) or (mins >= 1050 and mins < 1230))
  local isWet = (info.rainIntensity > 0.05 or info.wetPct >= 35)

  local skyCol, skyLow, hillCol
  if isNight then
    skyCol = rgbm(0.02, 0.03, 0.10, 0.99)
    skyLow = rgbm(0.06, 0.10, 0.24, 0.99)
    hillCol = rgbm(0.03, 0.08, 0.12, 1.0)
  elseif isTwilight then
    skyCol = rgbm(0.18, 0.08, 0.34, 0.99)
    skyLow = rgbm(0.94, 0.42, 0.18, 0.99)
    hillCol = rgbm(0.14, 0.08, 0.20, 1.0)
  elseif isWet then
    skyCol = rgbm(0.10, 0.22, 0.36, 0.98)
    skyLow = rgbm(0.22, 0.34, 0.46, 0.98)
    hillCol = rgbm(0.14, 0.34, 0.28, 1.0)
  else
    skyCol = rgbm(0.05, 0.46, 0.92, 0.98)
    skyLow = rgbm(0.32, 0.72, 1.00, 0.98)
    hillCol = rgbm(0.14, 0.66, 0.34, 1.0)
  end

  ui.drawRectFilled(vec2(x0 + 1, y0 + 1), vec2(x0 + w - 1, horY), skyCol, 0)
  ui.drawRectFilled(vec2(x0 + 1, horY - 14), vec2(x0 + w - 1, horY), skyLow, 0)

  local cloudOff = -((sc.outrunCurve or 0) * 28.0)
  if isNight then
    -- Twinkling Night Stars + Crescent Moon
    local starCol = rgbm(0.92, 0.96, 1.00, 0.85)
    for st = 1, 10 do
      local sx = x0 + ((st * 53 + math.floor(cloudOff * 0.5)) % math.max(20, w - 12)) + 6
      local sy = y0 + 22 + ((st * 19) % math.max(12, horY - y0 - 26))
      ui.drawRectFilled(vec2(sx, sy), vec2(sx + 2, sy + 2), starCol, 0)
    end
    ui.drawCircleFilled(vec2(x0 + w - 34 + cloudOff * 0.4, y0 + 30), 6, rgbm(0.96, 0.94, 0.78, 0.92), 14)
  elseif isTwilight then
    -- Low Retro OutRun Setting Sun Disc
    local sunX = cx + cloudOff * 0.6
    ui.drawCircleFilled(vec2(sunX, horY - 10), 14, rgbm(1.00, 0.78, 0.22, 0.90), 20)
    ui.drawRectFilled(vec2(sunX - 15, horY - 7), vec2(sunX + 15, horY - 5), skyLow, 0)
  else
    local cloudCol = isWet and rgbm(0.45, 0.52, 0.60, 0.85) or rgbm(0.96, 0.98, 1.00, 0.92)
    ui.drawRectFilled(vec2(x0 + 18 + cloudOff, y0 + 26), vec2(x0 + 74 + cloudOff, y0 + 36), cloudCol, 3)
    ui.drawRectFilled(vec2(x0 + 32 + cloudOff, y0 + 21), vec2(x0 + 62 + cloudOff, y0 + 28), cloudCol, 3)
    ui.drawRectFilled(vec2(x0 + w - 88 + cloudOff, y0 + 28), vec2(x0 + w - 28 + cloudOff, y0 + 37), cloudCol, 3)
  end

  ui.drawRectFilled(vec2(x0 + 14 + cloudOff * 1.3, horY - 6), vec2(x0 + 68 + cloudOff * 1.3, horY), hillCol, 2)
  ui.drawRectFilled(vec2(x0 + w - 76 + cloudOff * 1.3, horY - 5), vec2(x0 + w - 22 + cloudOff * 1.3, horY), hillCol, 2)

  -- 2. Scanline Road Renderer (Spline-Accurate Slices on Splined Maps, Classic Curve on Open-World)
  local grassA = isNight and rgbm(0.03, 0.10, 0.08, 1.0) or (isWet and rgbm(0.12, 0.36, 0.24, 1.0) or rgbm(0.92, 0.84, 0.62, 1.0))
  local grassB = isNight and rgbm(0.02, 0.07, 0.06, 1.0) or (isWet and rgbm(0.09, 0.28, 0.19, 1.0) or rgbm(0.84, 0.74, 0.52, 1.0))
  local roadA  = isNight and rgbm(0.08, 0.10, 0.14, 1.0) or (isWet and rgbm(0.16, 0.22, 0.30, 1.0) or rgbm(0.36, 0.38, 0.42, 1.0))
  local roadB  = isNight and rgbm(0.06, 0.08, 0.11, 1.0) or (isWet and rgbm(0.13, 0.18, 0.25, 1.0) or rgbm(0.31, 0.33, 0.37, 1.0))
  local curbA  = rgbm(0.94, 0.22, 0.22, 1.0)
  local curbB  = rgbm(0.96, 0.96, 0.98, 1.0)
  local dashCol = rgbm(0.96, 0.96, 0.98, isNight and 0.75 or 0.92)

  local roadH = math.max(12, botY - horY)
  local sliceH = 3
  local numSlices = math.ceil(roadH / sliceH)
  local curve = sc.outrunCurve or 0
  local latShift = (sc.outrunLatOffset or 0) * (w * 0.24)
  local basePhase = (sc.outrunDist or 0) * 0.42
  local spSlices = sc.outrunSlices

  local function evalRoadAtP(p)
    local farPow = (1.0 - p) * (1.0 - p)
    local roadCx = cx + (curve * w * 0.30 * farPow) - (latShift * p)
    local yOff = 0
    if spSlices and #spSlices >= 4 then
      local sIdx = math.max(1, math.min(#spSlices, math.floor((1.0 - p) * (#spSlices - 1) + 1.5)))
      local sl = spSlices[sIdx]
      if sl then
        roadCx = cx + (sl.lat / 58.0) * (w * 0.36) * (0.18 + 0.82 * farPow) - (latShift * p)
        yOff = math.max(-8, math.min(8, -(sl.dy / 22.0) * (roadH * 0.22) * (1.0 - p * 0.7)))
      end
    end
    local halfRoadW = math.max(6, (w * 0.03) + (w * 0.44) * p)
    return roadCx, halfRoadW, yOff
  end

  local prevBottomY = horY
  for i = 0, numSlices - 1 do
    local p = (i + 0.5) / numSlices
    local roadCx, halfRoadW, yOff = evalRoadAtP(p)
    local sy0 = prevBottomY
    local rawBottom = horY + (i + 1) * sliceH + yOff
    local sy1 = (i == numSlices - 1) and botY or math.max(sy0 + 1, math.min(botY, rawBottom))
    prevBottomY = sy1
    if sy1 > sy0 then
      local zDepth = 1.0 / math.max(0.06, p)
      local segIdx = math.floor(zDepth * 1.35 + basePhase)
      local alt = (segIdx % 2 == 0)
      local curbW = math.max(2, halfRoadW * 0.11)

      ui.drawRectFilled(vec2(x0 + 1, sy0), vec2(x0 + w - 1, sy1), alt and grassA or grassB, 0)
      ui.drawRectFilled(vec2(roadCx - halfRoadW - curbW, sy0), vec2(roadCx + halfRoadW + curbW, sy1), alt and curbA or curbB, 0)
      ui.drawRectFilled(vec2(roadCx - halfRoadW, sy0), vec2(roadCx + halfRoadW, sy1), alt and roadA or roadB, 0)

      if alt and halfRoadW > 14 then
        local laneOff = halfRoadW * 0.34
        local dashW = math.max(1.5, halfRoadW * 0.035)
        ui.drawRectFilled(vec2(roadCx - laneOff - dashW, sy0), vec2(roadCx - laneOff + dashW, sy1), dashCol, 0)
        ui.drawRectFilled(vec2(roadCx + laneOff - dashW, sy0), vec2(roadCx + laneOff + dashW, sy1), dashCol, 0)
      end
    end
  end

  -- 3. Animated Rain Streaks when Wet
  if info.rainIntensity > 0.03 then
    local rCol = rgbm(0.76, 0.90, 1.00, 0.45)
    local tR = (STATE.timer or 0) * 190
    for k = 1, 12 do
      local rx = x0 + ((k * 47 + math.floor(tR * 0.3)) % math.max(20, w - 8)) + 4
      local ry = y0 + ((k * 31 + math.floor(tR)) % math.max(20, horY - y0))
      ui.drawLine(vec2(rx, ry), vec2(rx - 3, ry + 7), rCol, 1.0)
    end
  end
  -- 4. Super-Scaler Roadside & Overhead Sprites (Gates, Checkpoints, Tunnels & Rival Cars)
  local minNearDist = 999
  if car and car.position and car.look then
    local lx, lz = car.look.x or 0, car.look.z or -1
    local lLen = math.sqrt(lx * lx + lz * lz)
    local fwdX = (lLen > 0.001) and (lx / lLen) or 0
    local fwdZ = (lLen > 0.001) and (lz / lLen) or -1
    local rgtX, rgtZ = -fwdZ, fwdX
    local maxObjDist = 175.0
    local sprites = {}

    local activeRt = STATE.gates.routes and STATE.gates.routes[STATE.routeId or "default"] or nil
    if activeRt then
      if activeRt.startGate then
        table.insert(sprites, { kind = "banner", x = activeRt.startGate.posX, z = activeRt.startGate.posZ, lbl = "START", col = rgbm(0.20, 0.92, 0.46, 1.0) })
      end
      for idx, cp in ipairs(activeRt.checkpoints or {}) do
        table.insert(sprites, { kind = "cp", x = cp.posX, z = cp.posZ, lbl = "CP " .. idx, col = rgbm(0.24, 0.78, 1.00, 1.0) })
      end
      if activeRt.finishGate and not activeRt.isLoop then
        table.insert(sprites, { kind = "banner", x = activeRt.finishGate.posX, z = activeRt.finishGate.posZ, lbl = "GOAL", col = rgbm(0.96, 0.24, 0.28, 1.0) })
      end
    end

    for _, nc in pairs(STATE.gates.noCol3D or {}) do
      if nc.kind == "ribbon" and nc.points then
        for i = 1, #nc.points, 2 do
          table.insert(sprites, { kind = "tunnel", x = nc.points[i].x, z = nc.points[i].z })
        end
      elseif nc.posX then
        table.insert(sprites, { kind = "tunnel", x = nc.posX, z = nc.posZ })
      end
    end

    local sim = ac.getSim()
    if sim and sim.carsCount and sim.carsCount > 1 then
      for i = 1, sim.carsCount - 1 do
        local oc = ac.getCar(i)
        if oc and oc.isConnected and oc.position then
          table.insert(sprites, { kind = "car", x = oc.position.x, z = oc.position.z })
        end
      end
    end

    -- Project & depth-sort far-to-near (painter's algorithm)
    local visible = {}
    for _, sp in ipairs(sprites) do
      local ox, oz = sp.x - car.position.x, sp.z - car.position.z
      local zFwd = ox * fwdX + oz * fwdZ
      local xLat = ox * rgtX + oz * rgtZ
      if zFwd > 4.0 and zFwd < maxObjDist and math.abs(xLat) < (zFwd * 0.95 + 22.0) then
        if zFwd < minNearDist then minNearDist = zFwd end
        sp.zFwd = zFwd
        sp.xLat = xLat
        table.insert(visible, sp)
      end
    end
    table.sort(visible, function(a, b) return a.zFwd > b.zFwd end)

    ENGINE.pushFontStyle("small")
    for _, sp in ipairs(visible) do
      local lin = math.max(0.05, math.min(0.96, 1.0 - (sp.zFwd / maxObjDist)))
      local p = lin * lin
      local roadCx, halfRoadW, yOff = evalRoadAtP(p)
      local sy = math.min(botY - 2, horY + math.floor(roadH * p) + yOff)

      if sp.kind == "tunnel" then
        local archH = math.max(12, math.floor(halfRoadW * 0.92))
        local wallT = math.max(3, math.floor(halfRoadW * 0.14))
        local tunCol = rgbm(0.14, 0.16, 0.22, 0.94)
        local ribCol = rgbm(0.96, 0.68, 0.16, 0.85)
        ui.drawRectFilled(vec2(roadCx - halfRoadW - wallT, sy - archH), vec2(roadCx - halfRoadW, sy), tunCol, 0)
        ui.drawRectFilled(vec2(roadCx + halfRoadW, sy - archH), vec2(roadCx + halfRoadW + wallT, sy), tunCol, 0)
        ui.drawRectFilled(vec2(roadCx - halfRoadW - wallT, sy - archH - wallT), vec2(roadCx + halfRoadW + wallT, sy - archH), tunCol, 0)
        ui.drawLine(vec2(roadCx - halfRoadW, sy), vec2(roadCx - halfRoadW, sy - archH), ribCol, 1.2)
        ui.drawLine(vec2(roadCx + halfRoadW, sy), vec2(roadCx + halfRoadW, sy - archH), ribCol, 1.2)
      elseif sp.kind == "banner" or sp.kind == "cp" then
        local postH = math.max(10, math.floor(halfRoadW * 0.78))
        local postW = math.max(2, math.floor(halfRoadW * 0.08))
        local banH = math.max(5, math.floor(postH * 0.34))
        ui.drawRectFilled(vec2(roadCx - halfRoadW - postW, sy - postH), vec2(roadCx - halfRoadW, sy), curbB, 0)
        ui.drawRectFilled(vec2(roadCx + halfRoadW, sy - postH), vec2(roadCx + halfRoadW + postW, sy), curbB, 0)
        ui.drawRectFilled(vec2(roadCx - halfRoadW - postW, sy - postH), vec2(roadCx + halfRoadW + postW, sy - postH + banH), sp.col, 1)
        if halfRoadW > 24 then
          local lw = ui.measureText(sp.lbl).x
          if lw < (halfRoadW * 1.8) then
            ui.setCursor(vec2(roadCx - math.floor(lw * 0.5), sy - postH - 1))
            ui.textColored(sp.lbl, rgbm(1, 1, 1, 1))
          end
        end
      elseif sp.kind == "car" then
        local relLat = sp.xLat + ((sc.outrunLatOffset or 0) * 8.0)
        local sx = roadCx + (relLat / 8.0) * (halfRoadW * 0.85)
        local cw = math.max(10, math.floor(34 * p))
        local ch = math.max(6, math.floor(15 * p))
        ui.drawRectFilled(vec2(sx - cw * 0.5, sy - ch), vec2(sx + cw * 0.5, sy), rgbm(0.96, 0.72, 0.14, 0.95), 2)
        ui.drawRectFilled(vec2(sx - cw * 0.34, sy - ch * 0.85), vec2(sx + cw * 0.34, sy - ch * 0.45), rgbm(0.12, 0.16, 0.24, 0.95), 1)
        if isNight then
          ui.drawRectFilled(vec2(sx - cw * 0.44, sy - ch * 0.4), vec2(sx - cw * 0.24, sy - ch * 0.2), rgbm(1.0, 0.18, 0.18, 1.0), 0)
          ui.drawRectFilled(vec2(sx + cw * 0.24, sy - ch * 0.4), vec2(sx + cw * 0.44, sy - ch * 0.2), rgbm(1.0, 0.18, 0.18, 1.0), 0)
        end
      end
    end
    ENGINE.popFontStyle()
  end

  -- 5. Iconic Red Testarossa Rear Silhouette at Bottom-Center (with glowing night taillights)
  local latG = (car and car.acceleration and car.acceleration.x) or 0
  local tilt = math.max(-5, math.min(5, latG * 4.0))
  local carW = 44
  local carX = cx + math.floor(latG * 10)
  local carY = botY - 22
  ui.drawRectFilled(vec2(carX - carW * 0.5, carY - 7 + tilt * 0.3), vec2(carX + carW * 0.5, carY + 3 + tilt * 0.3), rgbm(0.92, 0.14, 0.16, 1.0), 3)
  ui.drawRectFilled(vec2(carX - carW * 0.34, carY - 13 + tilt * 0.2), vec2(carX + carW * 0.34, carY - 6 + tilt * 0.2), rgbm(0.96, 0.22, 0.24, 1.0), 2)
  ui.drawRectFilled(vec2(carX - carW * 0.28, carY - 11 + tilt * 0.2), vec2(carX + carW * 0.28, carY - 7 + tilt * 0.2), rgbm(0.14, 0.22, 0.34, 0.95), 1)
  if isNight or ((car and car.brake or 0) > 0.1) then
    ui.drawRectFilled(vec2(carX - carW * 0.46, carY - 4 + tilt * 0.3), vec2(carX - carW * 0.22, carY - 1 + tilt * 0.3), rgbm(1.0, 0.15, 0.15, 1.0), 0)
    ui.drawRectFilled(vec2(carX + carW * 0.22, carY - 4 + tilt * 0.3), vec2(carX + carW * 0.46, carY - 1 + tilt * 0.3), rgbm(1.0, 0.15, 0.15, 1.0), 0)
  end
  ui.drawRectFilled(vec2(carX - carW * 0.46, carY + 2), vec2(carX - carW * 0.24, carY + 6), rgbm(0.08, 0.08, 0.10, 1.0), 1)
  ui.drawRectFilled(vec2(carX + carW * 0.24, carY + 2), vec2(carX + carW * 0.46, carY + 6), rgbm(0.08, 0.08, 0.10, 1.0), 1)

  -- 6. HUD Speed & Proximity Overlay
  ENGINE.pushFontStyle("small")
  ui.drawRectFilled(vec2(x0 + 5, y0 + 5), vec2(x0 + 114, y0 + 23), rgbm(0.02, 0.04, 0.08, 0.72), 2)
  ui.setCursor(vec2(x0 + 9, y0 + 6))
  ui.textColored(string.format("OUTRUN // %d KM/H", math.floor(((car and car.speedKmh) or 0) + 0.5)), t.gold)
  local stStr = (minNearDist < 900) and string.format("PROX %dm", math.floor(minNearDist + 0.5))
    or (sc.carSheltered and "TUNNEL" or (isNight and "NIGHT RUN" or (isWet and "WET STAGE" or "CLEAR SKY")))
  local stW = ui.measureText(stStr).x + 8
  ui.drawRectFilled(vec2(x0 + 5, y0 + h - 20), vec2(x0 + 5 + stW, y0 + h - 4), rgbm(0.02, 0.04, 0.06, 0.82), 2)
  ui.setCursor(vec2(x0 + 9, y0 + h - 19))
  ui.textColored(stStr, t.titleText)
  ENGINE.popFontStyle()
end

function UI.drawTacticalRadarCanvas(x0, y0, w, h, info, t)
  local sc = info.scanner
  local car = STATE.getCar()
  local rad = math.max(2, t.cardRadius or 3)
  ui.drawRectFilled(vec2(x0, y0), vec2(x0 + w, y0 + h), rgbm(0.02, 0.025, 0.032, 0.97), rad)
  ui.drawRect(vec2(x0, y0), vec2(x0 + w, y0 + h), t.btnBorder, rad, 1.0)

  ui.pushClipRect(vec2(x0 + 1, y0 + 1), vec2(x0 + w - 1, y0 + h - 1), true)

  if sc.viewMode == "pov" then
    UI.drawPovSonarCanvas(x0, y0, w, h, info, t)
  else
    if not sc._nexradRays then
      local nRays = 56
      local stepA = (math.pi * 2) / nRays
      local rays = {}
      for i = 1, nRays do
        local a0, a1 = (i - 1) * stepA, i * stepA
        local aMid = (a0 + a1) * 0.5
        rays[i] = { c0 = math.cos(a0), s0 = math.sin(a0), c1 = math.cos(a1), s1 = math.sin(a1), cm = math.cos(aMid), sm = math.sin(aMid), aMid = aMid }
      end
      sc._nexradRays = rays
    end

    local maxRangeM = math.max(300.0, math.min(600.0, sc.radarRangeM or 300.0))
    local cx = x0 + math.floor(w * 0.50)
    local cy = y0 + math.floor(h * 0.53)
    local pxPerM = math.min(w - 44, h - 14) / (maxRangeM * 2.16)
    local outerR = maxRangeM * pxPerM

    local fwdX, fwdZ = 0, -1
    if sc.headingUp and car and car.look then
      local lx, lz = car.look.x or 0, car.look.z or -1
      local len = math.sqrt(lx * lx + lz * lz)
      if len > 0.001 then fwdX, fwdZ = lx / len, lz / len end
    end
    local rgtX, rgtZ = -fwdZ, fwdX
    local hdgRad = math.atan2(fwdX, -fwdZ)
    local carX = (car and car.position and car.position.x) or 0
    local carZ = (car and car.position and car.position.z) or 0

    local function worldToRadar(wx, wz)
      local ox = wx - carX
      local oz = wz - carZ
      local lx = ox * rgtX + oz * rgtZ
      local lz = ox * fwdX + oz * fwdZ
      return vec2(cx + lx * pxPerM, cy - lz * pxPerM)
    end

    -- 1. World-Anchored NEXRAD WSR-88D Polar Reflectivity (N0Q — Zero Center Warp)
    local wCur = info.curWeather or 15
    local wNext = info.nextWeather or wCur
    local isBlending = (info.transition > 0.02 and wNext ~= wCur)
    local isPrecip = (info.rainIntensity > 0.015) or (wCur >= 0 and wCur <= 14) or (wCur == 26)
    local isFog = (wCur == 20 or wCur == 21 or wCur == 22)
    local nextPrecip = isBlending and ((wNext >= 0 and wNext <= 14) or wNext == 26)
    local wFromRad = math.rad(info.windDeg or 0) - hdgRad
    local wxDir, wyDir = -math.sin(wFromRad), math.cos(wFromRad)
    local wWorldRad = math.rad(info.windDeg or 0)
    local cloudMps = math.max(1.5, (info.windSpeed or 0) * 0.14)
    local wDriftX = -math.sin(wWorldRad) * cloudMps
    local wDriftZ = math.cos(wWorldRad) * cloudMps
    local nowT = STATE.timer or 0
    local tFlow = nowT * math.max(12.0, (info.windSpeed or 0) * 1.35)
    local sweepAng = (nowT * 1.65) % (math.pi * 2)
    local peakDbz = 0

    if isPrecip or nextPrecip or info.wetPct >= 15 then
      local isHeavy = (info.rainIntensity >= 0.45) or (wCur == 1 or wCur == 2 or wCur == 8 or wCur == 11 or wCur == 14)
        or (nextPrecip and (wNext == 1 or wNext == 2 or wNext == 8 or wNext == 11 or wNext == 14))
      local baseInt = isPrecip and math.max(0.28, math.min(1.0, math.max(info.rainIntensity, info.wetPct / 115.0)))
        or (nextPrecip and (0.24 + math.min(0.75, info.transition) * 0.65) or math.min(0.42, info.wetPct / 160.0))
      if isHeavy then baseInt = math.max(baseInt, 0.74) end
      peakDbz = math.floor(15 + baseInt * 48 + (isHeavy and 6 or 0))

      local frontReach = nextPrecip and math.max(0.06, math.min(1.0, info.transition)) or 1.0
      local frontCutoff = 1.0 - (frontReach * 2.15)
      local nBins = 9
      local rMin = outerR * 0.08
      local rStep = (outerR - rMin) / nBins
      local invPxPerM = 1.0 / math.max(0.01, pxPerM)
      local uvScale = 1.0 / 58.0
      local driftOffX = wDriftX * nowT
      local driftOffZ = wDriftZ * nowT

      for _, ray in ipairs(sc._nexradRays) do
        local angDiff = (sweepAng - ray.aMid) % (math.pi * 2)
        local pingBoost = (angDiff < 0.65) and ((1.0 - angDiff / 0.65) * 0.14) or 0.0
        for b = 1, nBins do
          local r0 = rMin + (b - 1) * rStep
          local r1 = r0 + rStep
          local rMid = (r0 + r1) * 0.5
          local ox, oy = ray.cm * rMid, ray.sm * rMid
          local alongNorm = (ox * wxDir + oy * wyDir) / math.max(1.0, outerR)
          local crossNorm = (-ox * wyDir + oy * wxDir) / math.max(1.0, outerR)
          local squallWave = math.sin(crossNorm * 4.8 + nowT * 0.35) * 0.12 + math.cos(crossNorm * 9.5 - nowT * 0.22) * 0.05
          if (not nextPrecip) or isPrecip or (alongNorm <= (frontCutoff + squallWave)) then
            -- Map radar gate offset to true world XZ coordinates for seamless, non-warping cloud UV
            local lxM = ox * invPxPerM
            local lzM = -oy * invPxPerM
            local u = (carX + lxM * rgtX + lzM * fwdX - driftOffX) * uvScale
            local v = (carZ + lxM * rgtZ + lzM * fwdZ - driftOffZ) * uvScale
            local warp = math.sin(v * 0.72 + u * 0.38) * 1.35
            local w1 = math.sin(u * 0.85 + warp)
            local w2 = math.cos(v * 0.92 - u * 0.54 + math.sin(u * 0.60))
            local field = (w1 * 0.56 + w2 * 0.44 + 1.0) * 0.5
            local dbzNorm = (field * 0.65 + 0.35) * baseInt + (isHeavy and 0.14 or 0.0)
            if dbzNorm >= 0.16 then
              local alpha = math.min(0.56, 0.16 + dbzNorm * 0.28 + pingBoost)
              local gCol = (dbzNorm >= 0.76) and rgbm(0.84, 0.16, 0.72, alpha)
                or ((dbzNorm >= 0.64) and rgbm(0.92, 0.14, 0.14, alpha)
                or ((dbzNorm >= 0.50) and rgbm(0.96, 0.52, 0.08, alpha)
                or ((dbzNorm >= 0.38) and rgbm(0.94, 0.86, 0.12, alpha)
                or ((dbzNorm >= 0.24) and rgbm(0.08, 0.68, 0.22, alpha)
                or rgbm(0.14, 0.52, 0.62, alpha * 0.85)))))
              ui.pathClear()
              ui.pathLineTo(vec2(cx + ray.c0 * r0, cy + ray.s0 * r0))
              ui.pathLineTo(vec2(cx + ray.c0 * r1, cy + ray.s0 * r1))
              ui.pathLineTo(vec2(cx + ray.c1 * r1, cy + ray.s1 * r1))
              ui.pathLineTo(vec2(cx + ray.c1 * r0, cy + ray.s1 * r0))
              ui.pathFillConvex(gCol)
            end
          end
        end
      end
    elseif isFog then
      peakDbz = 12
      ui.drawCircleFilled(vec2(cx, cy), outerR * 0.86, rgbm(0.16, 0.48, 0.58, 0.16), 32)
    end

    -- 2. WSR-88D Phosphor Trailing Sweep Sector + Beam
    ui.pathClear()
    ui.pathLineTo(vec2(cx, cy))
    for s = 0, 5 do
      local a = sweepAng - 0.42 * (1.0 - s / 5)
      ui.pathLineTo(vec2(cx + math.cos(a) * outerR, cy + math.sin(a) * outerR))
    end
    ui.pathFillConvex(rgbm(0.18, 0.85, 0.52, 0.07))
    ui.drawLine(vec2(cx, cy), vec2(cx + math.cos(sweepAng) * outerR, cy + math.sin(sweepAng) * outerR), rgbm(0.24, 0.92, 0.58, 0.36), 1.2)

    -- 3. Hybrid Spline Track Path Ribbon (-120m behind to +maxRangeM ahead)
    local sim = ac.getSim()
    if ac.trackProgressToWorldCoordinate and STATE.hasValidTrackSpline() and car then
      local trackLen = (sim and sim.trackLengthM and sim.trackLengthM > 100) and sim.trackLengthM or 3600.0
      local sp0 = car.splinePosition or 0
      local prevPt = nil
      local maxAheadM = math.floor(maxRangeM + 20)
      for dM = -120, maxAheadM, 20 do
        local wp = ac.trackProgressToWorldCoordinate((sp0 + (dM / trackLen)) % 1.0)
        if wp then
          local rp = worldToRadar(wp.x, wp.z)
          if prevPt then
            local roadCol = (dM >= 0) and rgbm(0.95, 0.97, 1.00, 0.46)
              or rgbm(t.textMuted.r, t.textMuted.g, t.textMuted.b, 0.24)
            ui.drawLine(prevPt, rp, roadCol, 2.3)
          end
          prevPt = rp
        end
      end
    end

    -- 4. NEXRAD Azimuth Compass Ring, 30-Deg Ticks & Dynamic Range Rings
    local ringCol = rgbm(0.42, 0.50, 0.58, 0.24)
    ui.drawLine(vec2(cx - outerR, cy), vec2(cx + outerR, cy), ringCol, 1.0)
    ui.drawLine(vec2(cx, cy - outerR), vec2(cx, cy + outerR), ringCol, 1.0)
    for deg = 0, 330, 30 do
      local radA = math.rad(deg) - hdgRad
      local tickIn = (deg % 90 == 0) and (outerR - 6) or (outerR - 3.5)
      ui.drawLine(
        vec2(cx + math.sin(radA) * tickIn, cy - math.cos(radA) * tickIn),
        vec2(cx + math.sin(radA) * outerR, cy - math.cos(radA) * outerR),
        rgbm(0.55, 0.66, 0.76, (deg % 90 == 0) and 0.48 or 0.26), 1.0
      )
    end
    ENGINE.pushFontStyle("small")
    local ringList = (maxRangeM >= 475) and { 200, 400, math.floor(maxRangeM) }
      or ((maxRangeM >= 375) and { 150, 300, math.floor(maxRangeM) } or { 100, 200, math.floor(maxRangeM) })
    for _, distM in ipairs(ringList) do
      local rPx = distM * pxPerM
      ui.drawCircle(vec2(cx, cy), rPx, ringCol, 36, 1.0)
      if cx - rPx > x0 + 24 then
        ui.setCursor(vec2(cx - rPx + 2, cy - 12))
        ui.textColored(tostring(distM) .. "m", rgbm(0.58, 0.68, 0.78, 0.55))
      end
    end

    -- North Marker on Outer Range Ring
    local nPt = vec2(cx - math.sin(hdgRad) * outerR, cy - math.cos(hdgRad) * outerR)
    if nPt.x > x0 + 22 and nPt.x < x0 + w - 22 and nPt.y > y0 + 22 and nPt.y < y0 + h - 22 then
      ui.setCursor(vec2(nPt.x - 3, nPt.y - 6))
      ui.textColored("N", t.accent)
    end

    -- 5. Subtle Wind / Storm Motion Streamlines
    local stCol = isPrecip and rgbm(0.45, 0.88, 1.00, 0.42) or rgbm(t.accent.r, t.accent.g, t.accent.b, 0.24)
    local lineCount = isPrecip and 10 or 6
    for s = 1, lineCount do
      local seedX = ((s * 67) % math.max(40, w - 44)) - (w - 44) * 0.5
      local seedY = ((s * 43) % math.max(40, h)) - h * 0.5
      local travel = (tFlow + s * 29) % math.max(60, math.min(w, h))
      local px = cx + seedX + wxDir * (travel - 40)
      local py = cy + seedY + wyDir * (travel - 40)
      ui.drawLine(vec2(px, py), vec2(px + wxDir * 12, py + wyDir * 12), stCol, 1.2)
    end

    -- 6. Live Nearby Connected Cars in Shard
    if sim and sim.carsCount and sim.carsCount > 1 then
      for i = 1, sim.carsCount - 1 do
        local oc = ac.getCar(i)
        if oc and oc.isConnected and oc.position then
          local bp = worldToRadar(oc.position.x, oc.position.z)
          if bp.x >= x0 + 24 and bp.x <= x0 + w - 24 and bp.y >= y0 + 24 and bp.y <= y0 + h - 22 then
            ui.drawCircleFilled(bp, 3.0, t.accent, 10)
          end
        end
      end
    end

    -- 7. Center Car Heading Arrow (Easter-Egg Trigger)
    local carAng = sc.headingUp and 0 or ((car and car.look) and math.atan2(car.look.x or 0, car.look.z or -1) or 0)
    local cCos, cSin = math.cos(carAng), math.sin(carAng)
    local function rotCar(dx, dy) return vec2(cx + dx * cCos - dy * cSin, cy + dx * cSin + dy * cCos) end
    ui.pathClear()
    ui.pathLineTo(rotCar(0, -9)); ui.pathLineTo(rotCar(6, 7)); ui.pathLineTo(rotCar(0, 4)); ui.pathLineTo(rotCar(-6, 7))
    ui.pathFillConvex(t.titleText)
    ui.drawLine(rotCar(0, -9), rotCar(6, 7), t.accent, 1.2)
    ui.drawLine(rotCar(0, -9), rotCar(-6, 7), t.accent, 1.2)
    if UI.isClicked(cx - 10, cy - 10, 20, 20) then sc.viewMode = "pov" end

    -- 8. Left Vertical NWS dBZ Reflectivity Color Ramp Legend (10 .. 60 dBZ)
    local barX, barY, barW, barH = x0 + 6, y0 + 30, 6, math.max(54, h - 56)
    local rampCols = {
      rgbm(0.84, 0.16, 0.72, 0.90), rgbm(0.92, 0.14, 0.14, 0.90), rgbm(0.96, 0.52, 0.08, 0.90),
      rgbm(0.94, 0.86, 0.12, 0.90), rgbm(0.08, 0.68, 0.22, 0.90), rgbm(0.14, 0.52, 0.62, 0.85)
    }
    local segH = barH / #rampCols
    for idx, rCol in ipairs(rampCols) do
      ui.drawRectFilled(vec2(barX, barY + (idx - 1) * segH), vec2(barX + barW, barY + idx * segH), rCol, 0)
    end
    ui.drawRect(vec2(barX, barY), vec2(barX + barW, barY + barH), rgbm(0.45, 0.52, 0.60, 0.60), 0, 1.0)
    ui.setCursor(vec2(barX + barW + 3, barY - 2));        ui.textColored("60", rgbm(0.65, 0.72, 0.80, 0.75))
    ui.setCursor(vec2(barX + barW + 3, barY + barH - 10)); ui.textColored("10", rgbm(0.65, 0.72, 0.80, 0.75))

    -- 9. Right Vertical Range Zoom Fidget Slider (300m bottom .. 600m top)
    local zBarX = x0 + w - 10
    local zMidX = zBarX + 2
    local zTopY, zBotY = barY, barY + barH
    local zNorm = (maxRangeM - 300.0) / 300.0
    local thumbY = zBotY - zNorm * barH
    local zHov = UI.isHovered(zBarX - 8, zTopY - 6, 18, barH + 12)
    if zHov and ui.mouseClicked(ui.MouseButton.Left) then sc.zoomDragging = true end
    if sc.zoomDragging then
      if ui.mouseDown(ui.MouseButton.Left) then
        local my = ui.mousePos().y
        local rawNorm = math.max(0.0, math.min(1.0, (zBotY - my) / math.max(1.0, barH)))
        local stepped = math.floor((300.0 + rawNorm * 300.0) / 25.0 + 0.5) * 25.0
        sc.radarRangeM = math.max(300.0, math.min(600.0, stepped))
        maxRangeM = sc.radarRangeM
        zNorm = (maxRangeM - 300.0) / 300.0
        thumbY = zBotY - zNorm * barH
      else
        sc.zoomDragging = false
      end
    end
    ui.drawLine(vec2(zMidX, zTopY), vec2(zMidX, zBotY), rgbm(0.45, 0.52, 0.60, 0.55), 1.4)
    for _, tkFrac in ipairs({ 0.0, 0.5, 1.0 }) do
      local ty = zBotY - tkFrac * barH
      ui.drawLine(vec2(zMidX - 2.5, ty), vec2(zMidX + 2.5, ty), rgbm(0.55, 0.64, 0.74, 0.65), 1.0)
    end
    local thumbCol = (zHov or sc.zoomDragging) and t.accent or t.titleText
    ui.drawRectFilled(vec2(zMidX - 4, thumbY - 2.5), vec2(zMidX + 4, thumbY + 2.5), thumbCol, 1)
    local rngStr = string.format("%dm", math.floor(maxRangeM + 0.5))
    local rngW = ui.measureText(rngStr).x
    ui.setCursor(vec2(zBarX - rngW - 4, math.max(zTopY - 2, math.min(zBotY - 10, thumbY - 5))))
    ui.textColored(rngStr, (zHov or sc.zoomDragging) and t.accent or rgbm(0.65, 0.72, 0.80, 0.75))

    if sc.carSheltered then
      ui.setCursor(vec2(x0 + 24, y0 + h - 19)); ui.textColored("SHELTERED", t.gainText)
    end

    local prodTag = "NEXRAD WSR-88D"
    local prodW = ui.measureText(prodTag).x
    ui.setCursor(vec2(x0 + 7, y0 + 7)); ui.textColored(prodTag, rgbm(0.55, 0.66, 0.76, 0.85))

    local wxBadge = (peakDbz > 0) and string.format("%s %ddBZ", string.upper(APPS.weatherLabel(wCur)), peakDbz) or string.upper(APPS.weatherLabel(wCur))
    local wxCol = isPrecip and rgbm(0.28, 0.88, 0.54, 1.0) or (isFog and rgbm(0.36, 0.80, 0.92, 1.0) or t.textPrimary)
    local wxW = ui.measureText(wxBadge).x + 8
    if x0 + prodW + 16 + wxW < x0 + w - 4 then
      ui.drawRectFilled(vec2(x0 + w - wxW - 6, y0 + 6), vec2(x0 + w - 6, y0 + 22), rgbm(0.02, 0.03, 0.04, 0.88), 2)
      ui.setCursor(vec2(x0 + w - wxW - 2, y0 + 7)); ui.textColored(wxBadge, wxCol)
    end
    ENGINE.popFontStyle()
  end

  ENGINE.pushFontStyle("small")
  if sc.viewMode == "pov" then
    local exitLbl = "WX RADAR"
    local vW = ui.measureText(exitLbl).x + 10
    if UI.drawBtn(vec2(x0 + w - vW - 6, y0 + 6), vec2(vW, 18), exitLbl, false, "small") then sc.viewMode = "wx" end
  end

  local windStr = string.format("WIND: %d km/h %s", info.windSpeed, info.windDir)
  local wW = ui.measureText(windStr).x + 8
  ui.drawRectFilled(vec2(x0 + w - wW - 6, y0 + h - 20), vec2(x0 + w - 6, y0 + h - 4), rgbm(0.02, 0.03, 0.04, 0.88), 2)
  ui.setCursor(vec2(x0 + w - wW - 2, y0 + h - 19)); ui.textColored(windStr, t.textPrimary)
  ENGINE.popFontStyle()
  ui.popClipRect()
end
function UI.drawTrackInfoPage(winSize, viewTop, viewBot, viewH, btnH, smallLineH, gap, t)
  local okDraw, errDraw = xpcall(function()
  local info = APPS.getTrackBriefingData()
  local tr = ENGINE.getActiveThemeRenderer()
  local fxActive = ENGINE.isThemeFxEnabled() and (tr ~= nil)

  local inView = UI.isHovered(STATE.winPos.x, viewTop, winSize.x, viewH)
  if inView and STATE.maxScrollY > 0 and ui.mouseWheel then
    local mw = ui.mouseWheel()
    local wy = (type(mw) == "number") and mw or (mw and mw.y or 0)
    if wy ~= 0 then
      STATE.scrollY = math.max(0, math.min(STATE.maxScrollY, STATE.scrollY - wy * 28))
    end
  end
  STATE.scrollY = math.max(0, math.min(STATE.maxScrollY, STATE.scrollY))

  local sbPad = (STATE.maxScrollY > 0) and 8 or 0
  local sx, sy, sw = STATE.winPos.x + 12, viewTop + 2 - STATE.scrollY, STATE.winWidth - 24 - sbPad
  local barRad = math.max(0, t.radius - 2)
  local sc = info.scanner

  local function drawSectionCard(cx, cy, cw, ch)
    if fxActive and tr.optionsCard then
      tr.optionsCard(cx, cy, cw, ch, t)
    else
      UI.drawAccentCard(cx, cy, cw, ch, t)
    end
  end

  ui.pushClipRect(vec2(STATE.winPos.x + 2, viewTop), vec2(STATE.winPos.x + winSize.x - 2, viewBot), true)

  local botCardH = 116
  local topCardH = math.max(196, viewH - botCardH - gap - 4)
  drawSectionCard(sx, sy, sw, topCardH)
  local ix, iw = sx + 10, sw - 20

  ENGINE.pushFontStyle("small")
  local hdrTitle = "TACTICAL MICRO-CLIMATE RADAR"
  local hdrTitleW = ui.measureText(hdrTitle).x
  ui.setCursor(vec2(ix, sy + 5))
  ui.textColored(hdrTitle, t.cardTitle)
  local trkMeta = string.format("%s  |  %s  |  %s", string.upper(info.trackName), STATE.mode or "STAGE", info.clock)
  local tmW = ui.measureText(trkMeta).x
  if ix + hdrTitleW + 12 + tmW <= ix + iw then
    ui.setCursor(vec2(ix + iw - tmW, sy + 5))
    ui.textColored(trkMeta, t.textMuted)
  end
  ENGINE.popFontStyle()

  local bodyY = sy + 24
  local bodyH = topCardH - 32
  local radarW = math.floor(iw * 0.48)
  UI.drawTacticalRadarCanvas(ix, bodyY, radarW, bodyH, info, t)

  local gridX = ix + radarW + 8
  local gridW = iw - radarW - 8
  local tileW = math.floor((gridW - 6) / 2)
  local tileH = math.floor((bodyH - 6) / 2)

  local gripCol = (info.grip >= 96) and t.gainText or ((info.grip >= 90) and t.accent or t.gapText)
  local wetCol = (info.waterMm >= 0.8 or info.wetPct >= 55) and rgbm(0.28, 0.82, 1.0, 1.0) or ((info.wetPct >= 15) and t.accent or t.textPrimary)
  local wetSub = (info.waterMm >= 0.6) and "STANDING WATER" or ((info.wetPct >= 15) and "DAMP ASPHALT" or "DRY SURFACE")
  local dTemp = info.roadTemp - info.ambTemp
  local tempSub = (dTemp >= 5) and string.format("+%dC SOLAR HEAT", dTemp) or ((dTemp <= 0) and string.format("%dC COOLING", dTemp) or string.format("+%dC OVERCAST", dTemp))
  local hydroCol = (sc.hydroLevel == "HIGH") and t.gapText or ((sc.hydroLevel == "MED") and t.accent or t.gainText)

  local tiles = {
    { lbl = "GRIP",        val = tostring(info.grip) .. "%", sub = string.format("%.2f mu", sc.avgWheelMu), col = gripCol, trend = sc.gripTrend },
    { lbl = "WET / WATER", val = string.format("%d%% / %.1fmm", info.wetPct, info.waterMm), sub = wetSub, col = wetCol },
    { lbl = "ROAD / AIR",  val = string.format("%dC / %dC", info.roadTemp, info.ambTemp), sub = tempSub, col = t.titleText },
    { lbl = "HYDROPLANE",  val = sc.hydroLevel, isHydro = true, col = hydroCol }
  }

  for idx, tl in ipairs(tiles) do
    local cIdx = (idx - 1) % 2
    local rIdx = math.floor((idx - 1) / 2)
    local tx = gridX + cIdx * (tileW + 6)
    local ty = bodyY + rIdx * (tileH + 6)

    ui.drawRectFilled(vec2(tx, ty), vec2(tx + tileW, ty + tileH), t.btnBg, barRad)
    ui.drawRectFilled(vec2(tx, ty), vec2(tx + tileW, ty + 2.5), tl.col, 0)

    local lblY = ty + math.max(5, math.floor(tileH * 0.08))
    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(tx + math.max(3, math.floor((tileW - ui.measureText(tl.lbl).x) * 0.5)), lblY))
    ui.textColored(tl.lbl, t.textMuted)
    ENGINE.popFontStyle()

    local valRole = (#tl.val > 9) and "main" or "title"
    ENGINE.pushFontStyle(valRole)
    local vM = ui.measureText(tl.val)
    local valY = ty + math.max(lblY - ty + 14, math.floor((tileH - vM.y) * 0.48))
    ui.setCursor(vec2(tx + math.max(3, math.floor((tileW - vM.x) * 0.5)), valY))
    ui.textColored(tl.val, tl.isHydro and tl.col or t.titleText)
    ENGINE.popFontStyle()

    if tl.isHydro then
      local wLabels = { "FL", "FR", "RL", "RR" }
      local bGap = 4
      local bW = math.max(14, math.floor((tileW - 16 - bGap * 3) / 4))
      local barY = ty + tileH - math.max(20, math.floor(tileH * 0.24))
      ENGINE.pushFontStyle("small")
      for wIdx = 1, 4 do
        local bx = tx + 8 + (wIdx - 1) * (bW + bGap)
        local rsk = sc.wheelHydro[wIdx] or 0
        local wCol = (rsk >= 0.68) and t.gapText or ((rsk >= 0.34) and t.accent or t.btnBorder)
        ui.drawRectFilled(vec2(bx, barY), vec2(bx + bW, barY + 4), wCol, 1)
        ui.setCursor(vec2(bx + math.max(0, math.floor((bW - ui.measureText(wLabels[wIdx]).x) * 0.5)), barY + 5))
        ui.textColored(wLabels[wIdx], t.textMuted)
      end
      ENGINE.popFontStyle()
    else
      ENGINE.pushFontStyle("small")
      local sW = ui.measureText(tl.sub).x
      local triPad = (tl.trend and tl.trend ~= 0) and 10 or 0
      local sxSub = tx + math.max(3, math.floor((tileW - (sW + triPad)) * 0.5))
      local subY = ty + tileH - math.max(17, math.floor(tileH * 0.21))
      if triPad > 0 then
        UI.drawVectorTrendTri(sxSub + 3, subY + 6, tl.trend, (tl.trend > 0) and t.gainText or t.gapText)
      end
      ui.setCursor(vec2(sxSub + triPad, subY))
      ui.textColored(tl.sub, tl.col)
      ENGINE.popFontStyle()
    end
  end

  local curY = sy + topCardH + gap
  drawSectionCard(sx, curY, sw, botCardH)

  local isBlending = (info.transition > 0.02 and info.nextWeather ~= info.curWeather)
  local nextId = isBlending and info.nextWeather or info.forecast.predictedId
  local riskCol = (info.node.risk == "HIGH") and t.gapText or ((info.node.risk == "MED") and t.accent or t.gainText)

  ENGINE.pushFontStyle("small")
  ui.setCursor(vec2(ix, curY + 5))
  ui.textColored(isBlending and "CURRENT WEATHER" or ("WEATHER // " .. info.node.gate), t.cardTitle)
  local scanCd = math.max(0, math.ceil(30.0 - ((STATE.timer or 0) - (sc.lastManualWxScan or -40))))
  local scanLbl = (scanCd > 0) and string.format("Scan (%ds)", scanCd) or "Re-Scan"
  local scanW = math.max(74, ui.measureText(scanLbl).x + 12)
  if UI.drawBtn(vec2(ix + iw - scanW, curY + 3), vec2(scanW, 18), scanLbl, scanCd == 0, "small") and scanCd == 0 then
    sc.lastManualWxScan = STATE.timer or 0
    sc.etaJitterSec = math.random(-260, 280)
    APPS.rollMarkovForecast(info.curWeather, true)
  end
  ENGINE.popFontStyle()

  local rowY = curY + 26
  local pillH = 44
  local arrowGap = isBlending and 22 or gap
  local halfW = math.floor((iw - arrowGap) / 2)
  local rPillX = ix + halfW + arrowGap

  ui.drawRectFilled(vec2(ix, rowY), vec2(ix + halfW, rowY + pillH), t.btnBg, barRad)
  ui.drawRectFilled(vec2(ix, rowY), vec2(ix + 3, rowY + pillH), t.accent, 0)
  ui.drawRectFilled(vec2(rPillX, rowY), vec2(ix + iw, rowY + pillH), t.btnBg, barRad)
  ui.drawRectFilled(vec2(rPillX, rowY), vec2(rPillX + 3, rowY + pillH), riskCol, 0)
  if isBlending then
    ui.drawRect(vec2(rPillX, rowY), vec2(ix + iw, rowY + pillH), riskCol, barRad, 1.0)
    -- Animated >> transition chevrons between outgoing and incoming weather cards
    local midX = ix + halfW + math.floor(arrowGap * 0.5)
    local midY = rowY + math.floor(pillH * 0.5)
    local pulse = 0.45 + 0.55 * math.abs(math.sin((STATE.timer or 0) * 4.5))
    local chevCol = rgbm(t.accent.r, t.accent.g, t.accent.b, pulse)
    for cOff = -3, 3, 6 do
      ui.drawLine(vec2(midX + cOff - 3, midY - 5), vec2(midX + cOff + 2, midY), chevCol, 1.6)
      ui.drawLine(vec2(midX + cOff + 2, midY), vec2(midX + cOff - 3, midY + 5), chevCol, 1.6)
    end
  end

  -- 1.45x Scaled Vector Weather Icons on Right Side of Each Pill
  UI.drawMiniWeatherIcon(ix + halfW - 22, rowY + 22, info.curWeather, t.accent, 1.45)
  UI.drawMiniWeatherIcon(ix + iw - 22, rowY + 22, nextId, riskCol, 1.45)

  ENGINE.pushFontStyle("small")
  local leftTag = isBlending
    and string.format("TRANSITIONING FROM (%.1f mm/h)", info.rainMmH)
    or string.format("CURRENT WEATHER: (%.1f mm/h)", info.rainMmH)
  ui.setCursor(vec2(ix + 10, rowY + 4))
  ui.textColored(leftTag, isBlending and t.accent or t.textMuted)
  if sc.rainTrend ~= 0 then
    local ltW = ui.measureText(leftTag).x
    if 10 + ltW + 14 < halfW - 38 then
      UI.drawVectorTrendTri(ix + 15 + ltW, rowY + 10, sc.rainTrend, (sc.rainTrend > 0) and t.gapText or t.gainText)
    end
  end

  local rightTag = isBlending
    and string.format("INCOMING FRONT (%d%%)", math.floor(info.transition * 100 + 0.5))
    or string.format("NEXT UP (%d%% PROB)", info.forecast.predictedProb)
  ui.setCursor(vec2(rPillX + 10, rowY + 4))
  ui.textColored(rightTag, riskCol)
  ENGINE.popFontStyle()

  ENGINE.pushFontStyle("title")
  ui.setCursor(vec2(ix + 10, rowY + 20))
  ui.textColored(APPS.weatherLabel(info.curWeather), t.titleText)
  ui.setCursor(vec2(rPillX + 10, rowY + 20))
  ui.textColored(APPS.weatherLabel(nextId), riskCol)
  ENGINE.popFontStyle()

  ENGINE.pushFontStyle("small")
  local pBarY = rowY + pillH + 7
  local barPct = isBlending and math.max(0, math.min(1, info.transition)) or (info.forecast.predictedProb / 100.0)
  ui.drawRectFilled(vec2(ix, pBarY), vec2(ix + iw, pBarY + 8), t.btnBg, 2)
  ui.drawRectFilled(vec2(ix, pBarY), vec2(ix + math.floor(iw * barPct), pBarY + 8), isBlending and t.accent or riskCol, 2)

  -- Display-only +-5m meteorological jitter (never alters underlying transition math)
  local fc = info.forecast
  local jitter = sc.etaJitterSec or 0
  local etaStr
  if isBlending then
    if sc.etaSec then
      local dispRem = math.max(15, sc.etaSec + jitter)
      etaStr = string.format("~%02dm %02ds", math.floor(dispRem / 60), math.floor(dispRem % 60))
    else
      etaStr = "ACTIVE"
    end
  else
    local nowReal = STATE.timer or 0
    if not fc.targetRealTimer or nowReal >= fc.targetRealTimer then
      fc.targetRealTimer = nowReal + (math.random(12, 28) * 60)
    end
    local remTotal = math.max(30, (fc.targetRealTimer - nowReal) + jitter)
    etaStr = string.format("~%02dm %02ds", math.floor(remTotal / 60), math.floor(remTotal % 60))
  end

  local rateVal = sc.wetRatePerMin or 0
  local rateStr = (math.abs(rateVal) < 0.05) and "STEADY (0.0%/min)"
    or ((rateVal < 0) and string.format("DRYING: %.1f%%/min", rateVal) or string.format("WETTING: +%.1f%%/min", rateVal))
  local footTxt = isBlending
    and string.format("TRANSITION: %d%% COMPLETE   |   ARRIVAL ETA: %s   |   %s", math.floor(info.transition * 100), etaStr, rateStr)
    or string.format("NEXT WEATHER: %s   |   %s", etaStr, rateStr)
  ui.setCursor(vec2(ix, pBarY + 12))
  ui.textColored(footTxt, t.textMuted)
  ENGINE.popFontStyle()

  local totalH = (curY + botCardH + 4 + STATE.scrollY) - viewTop
  STATE.maxScrollY = math.max(0, totalH - viewH)
  ui.popClipRect()
  STATE.scrollY = animState.drawScrollbar("main", STATE.winPos.x + winSize.x - 7, viewTop, viewBot, STATE.scrollY, STATE.maxScrollY, totalH, t)
  UI.drawPageChrome(winSize, t)
  end, debug.traceback)
  if not okDraw then
    ui.popClipRect()
    UI.drawSkeletonStubPage(winSize, viewTop, viewBot, viewH, btnH, smallLineH, gap,
      "TRACK INFO DIAGNOSTIC", { tostring(errDraw) }, t)
  end
end

UI.helpTab = UI.helpTab or "start"
UI.helpStep = UI.helpStep or 1
UI.helpModeInspect = UI.helpModeInspect or nil

ENGINE.HELP_MODE_DEMOS = {
  STAGE = {
    step1 = "Drive through the Start Gate for a rolling run, or hold Handbrake 1.5s in the Start Box until ARMED.",
    barText = "ARMED — Go!  (1.5s Handbrake Launch Locked)",
    barCol = "armed",
    rule1 = "Start: Rolling or 1.5s HB",
    rule2 = "Cuts: +0.35s/m Penalty",
    rule3 = "AFK: 12s Idle Pit-Return",
    note = "Point-to-point timed stage. Missing checkpoints or cutting corners adds penalty seconds (+XX.XXs)."
  },
  CIRCUIT = {
    step1 = "Cross Start/Finish at speed for flying laps, or hold Handbrake 1.5s in Start Box for a standing lap.",
    barText = "START BOX: Ready (Hold Handbrake 1.5s for Standing)",
    barCol = "ready",
    rule1 = "Start: Flying or Standing",
    rule2 = "Limits: Checkpoint Order",
    rule3 = "Lobby: Pit Zone Quick-Race",
    note = "Closed-circuit hotlaps with seamless flying lap wraps, plus 8-player pit lobby races."
  },
  DRAG = {
    step1 = "Hold Handbrake 1.5s in the Start Box to stage the tree, or flash headlights 2x within 25m of a rival.",
    barText = "DRAG TREE: Hold Brake — Green Light Launches Clock",
    barCol = "armed",
    rule1 = "Start: Staged Tree / 2x Flash",
    rule2 = "Foul: Rolling Early = DQ",
    rule3 = "Metrics: RT, 0-100 & 400m ET",
    note = "Official 400m strip staging or impromptu 2x headlight-flash street duels anywhere on track."
  },
  DRIFT = {
    step1 = "Slide above 12 deg slip angle over 25 km/h to chain points up to 5x, then straighten 2.5s to bank.",
    barText = "DRIFT ACTIVE: >12 deg Slip  •  Hit Clipping Zones (+500)",
    barCol = "ready",
    rule1 = "Entry: Auto (>12 deg / 25km/h)",
    rule2 = "Combo: Up to 5x + Clip Bonus",
    rule3 = "Risk: Spin/Wall Drops Chain",
    note = "Chain smooth angles and clip apex gates to build multipliers; straighten out for 2.5s to bank points."
  },
  FREEROAM = {
    step1 = "Cruise freely with zero AFK timers, or drive into any glowing 3D Start Box to launch a timed route.",
    barText = "FREEROAM: Drive into any 3D Route Start Box to Begin",
    barCol = "ready",
    rule1 = "Routes: 3D Start Box Trigger",
    rule2 = "Duels: Flash Headlights 2x",
    rule3 = "Cruising: No AFK Pit-Return",
    note = "Open-world cruising with on-demand 3D point-to-point routes and 2x headlight street challenges."
  }
}

function UI.drawHelpReplicaHud(x0, y0, w, modeId, focusStep, t, smallLineH, barRad)
  local m = string.upper(tostring(modeId or STATE.mode or "STAGE"))
  local info = ENGINE.HELP_MODE_DEMOS[m] or ENGINE.HELP_MODE_DEMOS.STAGE
  local ix, iw = x0 + 8, w - 16
  local rowH = math.max(20, math.ceil(smallLineH) + 5)
  local secH = math.max(24, math.ceil(smallLineH * 2) + 5)
  local stripH = (m == "DRAG" or m == "DRIFT") and 46 or (30 + secH)
  local lbRowH = math.max(24, math.ceil(smallLineH * 2) + 4)
  local totalH = 16 + rowH + 5 + stripH + 5 + (lbRowH * 2) + 3

  ui.drawRectFilled(vec2(x0, y0), vec2(x0 + w, y0 + totalH), t.winBg, t.radius)
  ui.drawRect(vec2(x0, y0), vec2(x0 + w, y0 + totalH), t.winBorder, t.radius, 1.1)

  local z1Y = y0 + 8
  ui.drawRectFilled(vec2(ix, z1Y), vec2(ix + iw, z1Y + rowH), (info.barCol == "armed") and t.armedBg or t.cardBg, barRad)
  ui.drawRectFilled(vec2(ix, z1Y), vec2(ix + 3, z1Y + rowH), t.accent, 0)
  ENGINE.pushFontStyle("small")
  ui.setCursor(vec2(ix + 9, z1Y + math.max(2, math.floor((rowH - smallLineH) * 0.5))))
  ui.textColored(info.barText, (info.barCol == "armed") and rgbm(0.95, 1, 0.96, 1) or t.accent)
  ENGINE.popFontStyle()

  local z2Y = z1Y + rowH + 5
  ui.drawRectFilled(vec2(ix, z2Y), vec2(ix + iw, z2Y + stripH), t.cardBg, barRad)
  ui.drawRect(vec2(ix, z2Y), vec2(ix + iw, z2Y + stripH), t.btnBorder, barRad, 1.0)

  if m == "DRAG" then
    for i, c in ipairs({ rgbm(0.96, 0.20, 0.20, 1.0), rgbm(1.00, 0.68, 0.12, 1.0), rgbm(0.20, 0.94, 0.42, 1.0) }) do
      ui.drawCircleFilled(vec2(ix + 18 + (i - 1) * 22, z2Y + 15), 6.5, c, 14)
    end
    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(ix + 12, z2Y + 27)); ui.textColored("GREEN — GO!", t.gainText)
    ui.setCursor(vec2(ix + 104, z2Y + 7)); ui.textColored("RT: 142ms   |   0-100: 3.48s   |   400m: 11.24s @ 198 km/h", t.titleText)
    ui.setCursor(vec2(ix + 104, z2Y + 25)); ui.textColored("VS RIVAL: -0.184s AHEAD", t.gainText)
    ENGINE.popFontStyle()
  elseif m == "DRIFT" then
    ENGINE.pushFontStyle("title")
    ui.setCursor(vec2(ix + 10, z2Y + 4)); ui.textColored("18,450 PTS", t.gold)
    ENGINE.popFontStyle()
    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(ix + 122, z2Y + 8)); ui.textColored("+4,200  (4x CHAIN)   •   CLIPPING ZONE +500!", t.accent)
    ui.setCursor(vec2(ix + 10, z2Y + 26)); ui.textColored("ANGLE: 34 deg   |   SPEED: 88 km/h   |   BANK IN: 2.5s", t.textPrimary)
    ENGINE.popFontStyle()
  else
    ENGINE.pushFontStyle("title")
    ui.setCursor(vec2(ix + 8, z2Y + 3)); ui.textColored("01:18.4", t.gainText)
    local tW = ui.measureText("01:18.4").x
    ENGINE.popFontStyle()
    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(ix + tW + 16, z2Y + 7)); ui.textColored("-0.34s (VS MY PB)", t.gainText)
    ui.setCursor(vec2(ix + iw - ui.measureText("[LIVE]").x - 8, z2Y + 7)); ui.textColored("[LIVE]", t.accent)

    local sY = z2Y + 27
    local cellW = math.floor((iw - 28) / 5)
    for idx, sp in ipairs({
      { lbl = "CP1", val = "-0.15", hit = true,  fast = true },
      { lbl = "CP2", val = "-0.26", hit = true,  fast = true },
      { lbl = "CP3", val = "+0.07", hit = true,  fast = false },
      { lbl = "CP4", val = "--",    hit = false, fast = true },
      { lbl = "CP5", val = "--",    hit = false, fast = true }
    }) do
      local cx = ix + 6 + (idx - 1) * (cellW + 4)
      ui.drawRectFilled(vec2(cx, sY), vec2(cx + cellW, sY + secH), not sp.hit and t.secIdleBg or (sp.fast and t.secFastBg or t.secSlowBg), barRad)
      ui.drawRect(vec2(cx, sY), vec2(cx + cellW, sY + secH), sp.hit and t.accent or t.btnBorder, barRad, 1.0)
      ui.setCursor(vec2(cx + 4, sY + 1)); ui.textColored(sp.lbl, sp.hit and t.accent or t.textMuted)
      ui.setCursor(vec2(cx + 4, sY + 1 + smallLineH)); ui.textColored(sp.val, not sp.hit and t.secIdleTx or (sp.fast and t.secFastTx or t.secSlowTx))
    end
    ENGINE.popFontStyle()
  end

  local z4Y = z2Y + stripH + 5
  ENGINE.pushFontStyle("small")
  for idx, r in ipairs({
    { rk = "01", drv = "YOU (PERSONAL BEST)", pen = "CLEAN",  penCol = t.textMuted, tm = "01:18.412", tmCol = t.gold,   bg = t.accentSoft },
    { rk = "02", drv = "RIVAL DRIVER",        pen = "+1.50s", penCol = t.gapText,   tm = "01:20.190", tmCol = t.silver, bg = t.cardBg }
  }) do
    local ry = z4Y + (idx - 1) * (lbRowH + 3)
    ui.drawRectFilled(vec2(ix, ry), vec2(ix + iw, ry + lbRowH), r.bg, barRad)
    ui.drawRectFilled(vec2(ix, ry + 2), vec2(ix + 3, ry + lbRowH - 2), (idx == 1) and t.accent or t.silver, 0)
    local ty = ry + math.max(2, math.floor((lbRowH - smallLineH) * 0.5))
    ui.setCursor(vec2(ix + 10, ty)); ui.textColored(r.rk .. "   " .. r.drv, t.titleText)
    local tmW = ui.measureText(r.tm).x
    ui.setCursor(vec2(ix + iw - tmW - 8, ty)); ui.textColored(r.tm, r.tmCol)
    local penW = ui.measureText(r.pen).x
    ui.setCursor(vec2(ix + iw - tmW - penW - 22, ty)); ui.textColored(r.pen, r.penCol)
  end
  ENGINE.popFontStyle()

  if focusStep and focusStep >= 1 and focusStep <= 4 then
    local fz = ({
      { y = z1Y,      h = rowH },
      { y = z2Y,      h = 24 },
      { y = z2Y + 26, h = stripH - 26 },
      { y = z4Y,      h = (lbRowH * 2) + 3 }
    })[focusStep]
    if fz.y > y0 + 2 then
      ui.drawRectFilled(vec2(x0 + 2, y0 + 2), vec2(x0 + w - 2, fz.y - 2), rgbm(0.01, 0.015, 0.025, 0.56), 0)
    end
    if fz.y + fz.h < y0 + totalH - 2 then
      ui.drawRectFilled(vec2(x0 + 2, fz.y + fz.h + 2), vec2(x0 + w - 2, y0 + totalH - 2), rgbm(0.01, 0.015, 0.025, 0.56), 0)
    end
    ui.drawRect(vec2(ix - 3, fz.y - 2), vec2(ix + iw + 3, fz.y + fz.h + 2), t.accent, barRad, 1.8)
  end

  return totalH
end

function UI.drawHelpQuickStartTab(ctx)
  local sx, sw, gap, t, barRad = ctx.sx, ctx.sw, ctx.gap, ctx.t, ctx.barRad
  local activeMode = string.upper(tostring(STATE.mode or "STAGE"))
  local info = ENGINE.HELP_MODE_DEMOS[activeMode] or ENGINE.HELP_MODE_DEMOS.STAGE

  local steps = {
    { title = "HOW TO START YOUR RUN",               desc = info.step1 },
    { title = "LIVE TIMER & PACE BENCHMARK",         desc = "The top bar shows your live clock and real-time gap (green = faster, red = slower) against your target." },
    { title = "CHECKPOINT & SECTOR SPLITS",          desc = "Each block tracks a split segment. Right-click the timer strip anytime to switch Personal Best, Car WR, or Overall #1." },
    { title = "LEADERBOARDS, PENALTIES & TELEMETRY", desc = "PEN shows CLEAN or corner-cut penalty seconds (+1.50s). Click any driver row to open full 26-metric telemetry." }
  }
  local curStep = math.max(1, math.min(#steps, UI.helpStep or 1))
  UI.helpStep = curStep
  local st = steps[curStep]

  local topY = ctx.curY + 2
  ENGINE.pushFontStyle("title")
  local titleH = ui.measureText(st.title).y
  ui.setCursor(vec2(sx + 2, topY)); ui.textColored(st.title, t.accent)
  ENGINE.popFontStyle()
  ENGINE.pushFontStyle("main")
  local modeTag = "ACTIVE MODE: " .. activeMode
  local modeTagY = topY + math.max(0, math.floor((titleH - ui.measureText("Ag").y) * 0.5))
  ui.setCursor(vec2(sx + sw - ui.measureText(modeTag).x - 2, modeTagY)); ui.textColored(modeTag, t.gainText)

  local descY = topY + math.ceil(titleH) + 4
  local fixedDescH = math.ceil(ui.measureText("Ag").y * 2) + 4
  ui.setCursor(vec2(sx + 2, descY)); ui.textWrapped(st.desc, sx + sw - 2)
  ENGINE.popFontStyle()

  local repY = descY + fixedDescH + 6
  local actualRepH = UI.drawHelpReplicaHud(sx, repY, sw, activeMode, curStep, t, ctx.smallLineH, barRad)
  if UI.isHovered(sx, repY, sw, actualRepH) and ui.mouseClicked(ui.MouseButton.Left) then
    UI.helpStep = (curStep % #steps) + 1
  end

  local barH = math.max(20, math.ceil(ctx.smallLineH) + 6)
  local navY = repY + actualRepH + 8
  local nextW = 74
  local trackW = sw - nextW - 8
  local segW = math.floor((trackW - (#steps - 1) * 4) / #steps)
  ENGINE.pushFontStyle("small")
  for i = 1, #steps do
    local px = sx + (i - 1) * (segW + 4)
    local isCur = (i == curStep)
    local isPast = (i < curStep)
    local hov = UI.isHovered(px, navY, segW, barH)
    local segBg = isCur and t.accentSoft or (isPast and t.fastBg or (hov and t.btnHover or t.cardBg))
    local segBd = isCur and t.accent or (isPast and t.gainText or (hov and t.btnHoverBorder or t.btnBorder))
    ui.drawRectFilled(vec2(px, navY), vec2(px + segW, navY + barH), segBg, 2)
    ui.drawRect(vec2(px, navY), vec2(px + segW, navY + barH), segBd, 2, isCur and 1.2 or 1.0)
    local numTxt = tostring(i)
    ui.setCursor(vec2(px + math.floor((segW - ui.measureText(numTxt).x) * 0.5), navY + math.max(2, math.floor((barH - ctx.smallLineH) * 0.5))))
    ui.textColored(numTxt, isCur and t.accent or (isPast and t.gainText or t.textMuted))
    if hov and ui.mouseClicked(ui.MouseButton.Left) then
      UI.helpStep = i
    end
  end
  ENGINE.popFontStyle()
  if UI.drawBtn(vec2(sx + sw - nextW, navY), vec2(nextW, barH), (curStep < #steps) and "Next >" or "Restart", false, "small") then
    UI.helpStep = (curStep < #steps) and (curStep + 1) or 1
  end
  ctx.curY = navY + barH + gap
end

function UI.drawHelpModesTab(ctx)
  local sx, sw, gap, t, barRad = ctx.sx, ctx.sw, ctx.gap, ctx.t, ctx.barRad
  local activeMode = string.upper(tostring(STATE.mode or "STAGE"))
  local selMode = UI.helpModeInspect or activeMode
  if not ENGINE.HELP_MODE_DEMOS[selMode] then selMode = "STAGE" end

  local modeList = { "STAGE", "CIRCUIT", "DRAG", "DRIFT", "FREEROAM" }
  local pW = math.floor((sw - gap * (#modeList - 1)) / #modeList)
  local py = ctx.curY + 2
  local pillH = math.max(22, math.min(28, ctx.rowH))
  for idx, mId in ipairs(modeList) do
    local px = sx + (idx - 1) * (pW + gap)
    local lbl = (mId == activeMode) and (mId .. " *") or mId
    if UI.drawBtn(vec2(px, py), vec2(pW, pillH), lbl, selMode == mId, "small") then
      UI.helpModeInspect = mId
      selMode = mId
    end
  end

  local info = ENGINE.HELP_MODE_DEMOS[selMode]
  local topY = py + pillH + 8
  ENGINE.pushFontStyle("title")
  local titleStr = selMode .. " DISCIPLINE"
  local titleH = ui.measureText(titleStr).y
  ui.setCursor(vec2(sx + 2, topY)); ui.textColored(titleStr, t.accent)
  ENGINE.popFontStyle()

  ENGINE.pushFontStyle("main")
  if selMode == activeMode then
    local liveTag = "ACTIVE ON SERVER"
    local tagY = topY + math.max(0, math.floor((titleH - ui.measureText("Ag").y) * 0.5))
    ui.setCursor(vec2(sx + sw - ui.measureText(liveTag).x - 2, tagY)); ui.textColored(liveTag, t.gainText)
  end
  local descY = topY + math.ceil(titleH) + 4
  local fixedNoteH = math.ceil(ui.measureText("Ag").y * 2) + 4
  ui.setCursor(vec2(sx + 2, descY)); ui.textWrapped(info.note, sx + sw - 2)
  ENGINE.popFontStyle()

  local repY = descY + fixedNoteH + 6
  local actualRepH = UI.drawHelpReplicaHud(sx, repY, sw, selMode, nil, t, ctx.smallLineH, barRad)

  local ruleRowH = math.max(24, ctx.smallLineH + 10)
  local rY = repY + actualRepH + 8
  local rColW = math.floor((sw - gap * 2) / 3)
  ENGINE.pushFontStyle("small")
  for idx, rTxt in ipairs({ info.rule1, info.rule2, info.rule3 }) do
    local rx = sx + (idx - 1) * (rColW + gap)
    ui.drawRectFilled(vec2(rx, rY), vec2(rx + rColW, rY + ruleRowH), t.cardBg, barRad)
    ui.drawRect(vec2(rx, rY), vec2(rx + rColW, rY + ruleRowH), t.btnBorder, barRad, 1.0)
    ui.setCursor(vec2(rx + 8, rY + math.max(2, math.floor((ruleRowH - ctx.smallLineH) * 0.5))))
    ui.textColored(rTxt, t.textPrimary)
  end
  ENGINE.popFontStyle()
  ctx.curY = rY + ruleRowH + gap
end

UI.helpSocialStep = UI.helpSocialStep or 1

function UI.drawHelpSocialReplica(x0, y0, w, focusStep, t, smallLineH, barRad)
  local ix, iw = x0 + 8, w - 16
  local z1H = math.max(24, math.ceil(smallLineH) + 8)
  local z2H = math.max(30, math.ceil(smallLineH * 2) + 8)
  local z3H = math.max(28, math.ceil(smallLineH * 2) + 6)
  local z4H = math.max(26, math.ceil(smallLineH) + 10)
  local totalH = 16 + z1H + 5 + z2H + 5 + z3H + 5 + z4H

  ui.drawRectFilled(vec2(x0, y0), vec2(x0 + w, y0 + totalH), t.winBg, t.radius)
  ui.drawRect(vec2(x0, y0), vec2(x0 + w, y0 + totalH), t.winBorder, t.radius, 1.1)

  -- Zone 1: Driver License Header & Custom Quote
  local z1Y = y0 + 8
  ui.drawRectFilled(vec2(ix, z1Y), vec2(ix + iw, z1Y + z1H), t.cardBg, barRad)
  ui.drawRectFilled(vec2(ix, z1Y), vec2(ix + 3, z1Y + z1H), t.accent, 0)
  ENGINE.pushFontStyle("small")
  local ty1 = z1Y + math.max(2, math.floor((z1H - smallLineH) * 0.5))
  local myN = ac.getDriverName(0) or "DRIVER"
  local myPid = pfpState.getMyPid()
  ui.setCursor(vec2(ix + 9, ty1)); ui.textColored(string.upper(myN) .. "  [A  PRO]", t.titleText)
  local pidTag = (myPid ~= "") and ("ID #" .. myPid .. "  •  \"Flat out through crest\"") or "ID #A7F2  •  \"Flat out through crest\""
  ui.setCursor(vec2(ix + iw - ui.measureText(pidTag).x - 8, ty1)); ui.textColored(pidTag, t.accent)

  -- Zone 2: Multi-Discipline Career Vault Tiles
  local z2Y = z1Y + z1H + 5
  local tileW = math.floor((iw - 15) / 4)
  for idx, k in ipairs({
    { lbl = "STAGE",   val = "42 RUNS",  col = t.accent },
    { lbl = "CIRCUIT", val = "18 LAPS",  col = t.gainText },
    { lbl = "DRAG",    val = "07 WINS",  col = t.gold },
    { lbl = "DRIFT",   val = "24.5K PT", col = t.titleText }
  }) do
    local tx = ix + (idx - 1) * (tileW + 5)
    ui.drawRectFilled(vec2(tx, z2Y), vec2(tx + tileW, z2Y + z2H), t.cardBg, barRad)
    ui.drawRectFilled(vec2(tx, z2Y), vec2(tx + tileW, z2Y + 2), k.col, 0)
    ui.setCursor(vec2(tx + 6, z2Y + 4)); ui.textColored(k.lbl, t.textMuted)
    ui.setCursor(vec2(tx + 6, z2Y + 4 + smallLineH)); ui.textColored(k.val, k.col)
  end

  -- Zone 3: Driving Signature & WOT/Brake Telemetry Bar
  local z3Y = z2Y + z2H + 5
  ui.drawRectFilled(vec2(ix, z3Y), vec2(ix + iw, z3Y + z3H), t.cardBg, barRad)
  ui.setCursor(vec2(ix + 8, z3Y + 3)); ui.textColored("SIGNATURE: APEX HUNTER", t.accent)
  local wotTxt = "WOT 74%  |  BRAKE 16%"
  ui.setCursor(vec2(ix + iw - ui.measureText(wotTxt).x - 8, z3Y + 3)); ui.textColored(wotTxt, t.gainText)
  local barY = z3Y + z3H - 8
  ui.drawRectFilled(vec2(ix + 8, barY), vec2(ix + iw - 8, barY + 4), t.btnBg, 1)
  ui.drawRectFilled(vec2(ix + 8, barY), vec2(ix + 8 + math.floor((iw - 16) * 0.74), barY + 4), t.gainText, 1)
  ui.drawRectFilled(vec2(ix + iw - 8 - math.floor((iw - 16) * 0.16), barY), vec2(ix + iw - 8, barY + 4), t.gapText, 1)

  -- Zone 4: Live Paddock Friends & Rival Compare Strip
  local z4Y = z3Y + z3H + 5
  local pW = math.floor((iw - 10) / 3)
  for idx, drv in ipairs({
    { n = "RIVAL_01", st = "ON STAGE", col = t.gainText, badge = "[M]" },
    { n = "RIVAL_02", st = "IN PITS",  col = t.accent,   badge = "[*]" },
    { n = "NEW_JOIN", st = "CLICK +",  col = t.textMuted,badge = "[+]" }
  }) do
    local px = ix + (idx - 1) * (pW + 5)
    ui.drawRectFilled(vec2(px, z4Y), vec2(px + pW, z4Y + z4H), t.cardBg, barRad)
    ui.drawRect(vec2(px, z4Y), vec2(px + pW, z4Y + z4H), t.btnBorder, barRad, 1.0)
    local ty4 = z4Y + math.max(2, math.floor((z4H - smallLineH) * 0.5))
    ui.setCursor(vec2(px + 6, ty4)); ui.textColored(drv.badge .. " " .. drv.n, t.titleText)
    ui.setCursor(vec2(px + pW - ui.measureText(drv.st).x - 6, ty4)); ui.textColored(drv.st, drv.col)
  end
  ENGINE.popFontStyle()

  if focusStep and focusStep >= 1 and focusStep <= 4 then
    local fz = ({
      { y = z1Y, h = z1H },
      { y = z2Y, h = z2H },
      { y = z3Y, h = z3H },
      { y = z4Y, h = z4H }
    })[focusStep]
    if fz.y > y0 + 2 then
      ui.drawRectFilled(vec2(x0 + 2, y0 + 2), vec2(x0 + w - 2, fz.y - 2), rgbm(0.01, 0.015, 0.025, 0.56), 0)
    end
    if fz.y + fz.h < y0 + totalH - 2 then
      ui.drawRectFilled(vec2(x0 + 2, fz.y + fz.h + 2), vec2(x0 + w - 2, y0 + totalH - 2), rgbm(0.01, 0.015, 0.025, 0.56), 0)
    end
    ui.drawRect(vec2(ix - 3, fz.y - 2), vec2(ix + iw + 3, fz.y + fz.h + 2), t.accent, barRad, 1.8)
  end

  return totalH
end

function UI.drawHelpSocialTab(ctx)
  local sx, sw, gap, t, barRad = ctx.sx, ctx.sw, ctx.gap, ctx.t, ctx.barRad
  local steps = {
    { title = "YOUR CROSS-SERVER DRIVER LICENSE",   desc = "Your Steam avatar, 4-character Driver ID, rank grade, and custom quote sync automatically across every [RACE] server." },
    { title = "MULTI-DISCIPLINE CAREER VAULT",     desc = "Every stage run, circuit lap, drag win, and drift score feeds into one unified career profile across all servers." },
    { title = "DRIVING SIGNATURE & TELEMETRY",     desc = "Your throttle, braking, slide, and G-force habits automatically unlock a Driving Signature badge on your License." },
    { title = "FRIENDS, RIVAL COMPARE & MOBILE",   desc = "Click any driver in 02 Social to add Friends, compare stats head-to-head, or text them via [RACE] MOBILE (7074-XXXXXX)." }
  }
  local curStep = math.max(1, math.min(#steps, UI.helpSocialStep or 1))
  UI.helpSocialStep = curStep
  local st = steps[curStep]

  local topY = ctx.curY + 2
  ENGINE.pushFontStyle("title")
  local titleH = ui.measureText(st.title).y
  ui.setCursor(vec2(sx + 2, topY)); ui.textColored(st.title, t.accent)
  ENGINE.popFontStyle()

  ENGINE.pushFontStyle("main")
  local myPid = pfpState.getMyPid()
  local idTag = (myPid ~= "") and ("DRIVER ID: #" .. myPid) or "CROSS-SERVER SYNC"
  local tagY = topY + math.max(0, math.floor((titleH - ui.measureText("Ag").y) * 0.5))
  ui.setCursor(vec2(sx + sw - ui.measureText(idTag).x - 2, tagY)); ui.textColored(idTag, t.gainText)

  local descY = topY + math.ceil(titleH) + 4
  local fixedDescH = math.ceil(ui.measureText("Ag").y * 2) + 4
  ui.setCursor(vec2(sx + 2, descY)); ui.textWrapped(st.desc, sx + sw - 2)
  ENGINE.popFontStyle()

  local repY = descY + fixedDescH + 6
  local actualRepH = UI.drawHelpSocialReplica(sx, repY, sw, curStep, t, ctx.smallLineH, barRad)
  if UI.isHovered(sx, repY, sw, actualRepH) and ui.mouseClicked(ui.MouseButton.Left) then
    UI.helpSocialStep = (curStep % #steps) + 1
  end

  local barH = math.max(20, math.ceil(ctx.smallLineH) + 6)
  local navY = repY + actualRepH + 8
  local nextW = 74
  local trackW = sw - nextW - 8
  local segW = math.floor((trackW - (#steps - 1) * 4) / #steps)
  ENGINE.pushFontStyle("small")
  for i = 1, #steps do
    local px = sx + (i - 1) * (segW + 4)
    local isCur = (i == curStep)
    local isPast = (i < curStep)
    local hov = UI.isHovered(px, navY, segW, barH)
    local segBg = isCur and t.accentSoft or (isPast and t.fastBg or (hov and t.btnHover or t.cardBg))
    local segBd = isCur and t.accent or (isPast and t.gainText or (hov and t.btnHoverBorder or t.btnBorder))
    ui.drawRectFilled(vec2(px, navY), vec2(px + segW, navY + barH), segBg, 2)
    ui.drawRect(vec2(px, navY), vec2(px + segW, navY + barH), segBd, 2, isCur and 1.2 or 1.0)
    local numTxt = tostring(i)
    ui.setCursor(vec2(px + math.floor((segW - ui.measureText(numTxt).x) * 0.5), navY + math.max(2, math.floor((barH - ctx.smallLineH) * 0.5))))
    ui.textColored(numTxt, isCur and t.accent or (isPast and t.gainText or t.textMuted))
    if hov and ui.mouseClicked(ui.MouseButton.Left) then UI.helpSocialStep = i end
  end
  ENGINE.popFontStyle()
  if UI.drawBtn(vec2(sx + sw - nextW, navY), vec2(nextW, barH), (curStep < #steps) and "Next >" or "Restart", false, "small") then
    UI.helpSocialStep = (curStep < #steps) and (curStep + 1) or 1
  end

  ctx.curY = navY + barH + gap
end

UI.reportState = UI.reportState or {
  kind = "BUG",
  tagIdx = 1,
  targetIdx = 1,
  note = "",
  lastSentAt = -60,
  receiptId = nil,
  statusMsg = nil,
  statusOk = true
}

function UI.drawHelpReportTab(ctx)
  local sx, sw, gap, t, barRad = ctx.sx, ctx.sw, ctx.gap, ctx.t, ctx.barRad
  local rs = UI.reportState
  local cardX, cardY, cardW = sx, ctx.curY + 2, sw
  local pad = 10
  local ix, iw = cardX + pad, cardW - pad * 2
  local pillH = math.max(22, math.min(28, ctx.rowH))
  local inpH = math.max(24, pillH)
  local metaH = math.max(20, math.ceil(ctx.smallLineH) + 6)

  ENGINE.pushFontStyle("title")
  local titleStr = "SUBMIT A REPORT"
  local titleH = ui.measureText(titleStr).y
  ENGINE.popFontStyle()

  ENGINE.pushFontStyle("main")
  local descTxt = "Report a track or UI issue, or flag unfair driving. Session details (track, route, mode, and car) are included automatically for review."
  local fixedDescH = math.ceil(ui.measureText("Ag").y * 2) + 4
  ENGINE.popFontStyle()

  local targetRowH = (rs.kind == "PLY") and (pillH + gap) or 0
  local receiptH = rs.receiptId and (metaH + gap) or 0
  local cardH = pad + math.ceil(titleH) + 4 + fixedDescH + 8 + pillH + gap + pillH + gap + targetRowH + metaH + gap + inpH + receiptH + pad

  ui.drawRectFilled(vec2(cardX, cardY), vec2(cardX + cardW, cardY + cardH), t.cardBg, barRad)
  ui.drawRect(vec2(cardX, cardY), vec2(cardX + cardW, cardY + cardH), t.btnBorder, barRad, 1.0)

  local curY = cardY + pad
  ENGINE.pushFontStyle("title")
  ui.setCursor(vec2(ix, curY)); ui.textColored(titleStr, t.titleText)
  ENGINE.popFontStyle()

  ENGINE.pushFontStyle("small")
  local pillTxt = "REVIEWED BY STAFF"
  local pillW = ui.measureText(pillTxt).x + 12
  local pillHTop = math.ceil(ctx.smallLineH) + 4
  local pillY = curY + math.max(0, math.floor((titleH - pillHTop) * 0.5))
  ui.drawRectFilled(vec2(ix + iw - pillW, pillY), vec2(ix + iw, pillY + pillHTop), t.fastBg, 2)
  ui.setCursor(vec2(ix + iw - pillW + 6, pillY + 2)); ui.textColored(pillTxt, t.gainText)
  ENGINE.popFontStyle()

  curY = curY + math.ceil(titleH) + 4
  ENGINE.pushFontStyle("main")
  ui.setCursor(vec2(ix, curY)); ui.textWrapped(descTxt, ix + iw)
  ENGINE.popFontStyle()

  curY = curY + fixedDescH + 8
  local halfW = math.floor((iw - gap) / 2)
  if UI.drawBtn(vec2(ix, curY), vec2(halfW, pillH), "Bug / Track Issue", rs.kind == "BUG", "small") then
    rs.kind = "BUG"; rs.tagIdx = 1
  end
  if UI.drawBtn(vec2(ix + halfW + gap, curY), vec2(iw - halfW - gap, pillH), "Player Report", rs.kind == "PLY", "small") then
    rs.kind = "PLY"; rs.tagIdx = 1
  end
  curY = curY + pillH + gap

  local tagOpts = (rs.kind == "BUG")
    and { { code = "GATE", lbl = "Gate / Split Bug" }, { code = "SYNC", lbl = "Leaderboard Sync" }, { code = "HUD", lbl = "UI / Theme Glitch" }, { code = "OTHER", lbl = "Other Issue" } }
    or  { { code = "WRECK", lbl = "Intentional Wreck" }, { code = "BLOCK", lbl = "Track Blocking" }, { code = "CUT", lbl = "Cut / Glitch Abuse" }, { code = "CHAT", lbl = "Chat Abuse" } }
  if rs.tagIdx < 1 or rs.tagIdx > #tagOpts then rs.tagIdx = 1 end
  local tW = math.floor((iw - gap * (#tagOpts - 1)) / #tagOpts)
  for idx, opt in ipairs(tagOpts) do
    local tx = ix + (idx - 1) * (tW + gap)
    if UI.drawBtn(vec2(tx, curY), vec2(tW, pillH), opt.lbl, rs.tagIdx == idx, "small") then
      rs.tagIdx = idx
    end
  end
  curY = curY + pillH + gap

  local targetToken = tostring(STATE.routeId or "default")
  if rs.kind == "PLY" then
    local sim = ac.getSim()
    local drivers = {}
    for i = 1, ((sim and sim.carsCount) or 1) - 1 do
      local c = ac.getCar(i)
      local dn = string.gsub((ac.getDriverName and ac.getDriverName(i)) or "", "^%s*(.-)%s*$", "%1")
      if c and c.isConnected and dn ~= "" then
        local pid = SOCIAL.getDriverPid(dn)
        table.insert(drivers, { name = dn, tok = (pid ~= "" and pid ~= "0000") and (dn .. "#" .. pid) or dn })
      end
    end
    local targetLabel
    if #drivers == 0 then
      targetToken = "NONE"
      targetLabel = "Driver: No other drivers currently connected"
    else
      if rs.targetIdx < 1 or rs.targetIdx > #drivers then rs.targetIdx = 1 end
      local picked = drivers[rs.targetIdx]
      targetToken = string.gsub(picked.tok, "[|;\r\n%c]", "")
      targetLabel = string.format("Driver (%d/%d): %s", rs.targetIdx, #drivers, picked.tok)
      if #drivers > 1 then
        local cycW = 104
        if UI.drawBtn(vec2(ix + iw - cycW, curY), vec2(cycW, pillH), "Next Driver >", false, "small") then
          rs.targetIdx = (rs.targetIdx % #drivers) + 1
        end
      end
    end
    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(ix + 2, curY + math.max(2, math.floor((pillH - ctx.smallLineH) * 0.5))))
    ui.textColored(targetLabel, (targetToken == "NONE") and t.gapText or t.textPrimary)
    ENGINE.popFontStyle()
    curY = curY + pillH + gap
  end

  local trkName = STATE.getTrackKeySafe()
  local carLbl = STATE.getCarLabel(STATE.getCarId())
  local metaTxt = string.format("Session: %s  •  %s  •  %s  •  %s", trkName, tostring(STATE.mode or "STAGE"), tostring(STATE.routeId or "default"), carLbl)
  ui.drawRectFilled(vec2(ix, curY), vec2(ix + iw, curY + metaH), t.btnBg, 2)
  ENGINE.pushFontStyle("small")
  while #metaTxt > 16 and ui.measureText(metaTxt).x > (iw - 14) do
    metaTxt = string.sub(metaTxt, 1, #metaTxt - 4) .. "..."
  end
  ui.setCursor(vec2(ix + 7, curY + math.max(2, math.floor((metaH - ctx.smallLineH) * 0.5))))
  ui.textColored(metaTxt, t.textMuted)
  ENGINE.popFontStyle()
  curY = curY + metaH + gap

  local sendW = 132
  local inpW = iw - sendW - gap
  ENGINE.pushFontStyle("small")
  ui.setCursor(vec2(ix, curY))
  local typed = ui.inputText("##helpReportNote", rs.note or "", ui.InputTextFlags.None, vec2(inpW, inpH))
  if typed ~= nil then
    rs.note = string.sub(string.gsub(typed, "[|;\r\n%c]", ""), 1, 96)
  end
  if (rs.note or "") == "" then
    ui.setCursor(vec2(ix + 8, curY + math.max(2, math.floor((inpH - ctx.smallLineH) * 0.5))))
    ui.textColored(rs.kind == "BUG" and "Describe what happened (e.g. CP3 missed at apex)..." or "Describe incident (e.g. T1 divebomb / blocking)...", t.textMuted)
  end

  local nowT = STATE.timer or 0
  local cdLeft = math.max(0, math.ceil(20.0 - (nowT - (rs.lastSentAt or -60))))
  local canSend = (cdLeft == 0) and (#string.gsub(rs.note or "", "%s+", "") >= 4) and (rs.kind ~= "PLY" or targetToken ~= "NONE")
  local sendLbl = (cdLeft > 0) and string.format("Wait %ds", cdLeft) or "Send Report"
  if UI.drawBtn(vec2(ix + inpW + gap, curY), vec2(sendW, inpH), sendLbl, canSend, "small") and canSend then
    local cleanNote = string.gsub(string.gsub(rs.note or "", "^%s*(.-)%s*$", "%1"), "[|;\r\n%c]", "")
    local cleanTgt = string.sub(string.gsub(targetToken, "[|;\r\n%c]", ""), 1, 28)
    local pkt = string.format("!report|%s|%s|%s|%s", rs.kind, tagOpts[rs.tagIdx].code, cleanTgt, cleanNote)
    if #pkt > 188 then pkt = string.sub(pkt, 1, 188) end
    pfpState.queueCmd(pkt, true)
    rs.lastSentAt = nowT
    rs.note = ""
    rs.receiptId = pfpState.djb2Hash4(pkt .. tostring(nowT))
    rs.statusMsg = string.format("Report #%s logged and forwarded to staff for review.", rs.receiptId)
    rs.statusOk = true
  end
  ENGINE.popFontStyle()
  curY = curY + inpH + gap
  if rs.receiptId and rs.statusMsg then
    ui.drawRectFilled(vec2(ix, curY), vec2(ix + iw, curY + metaH), t.fastBg, 2)
    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(ix + 8, curY + math.max(2, math.floor((metaH - ctx.smallLineH) * 0.5))))
    ui.textColored(rs.statusMsg, t.gainText)
    ENGINE.popFontStyle()
  end
  ctx.curY = cardY + cardH + gap
end

function UI.drawSegmentedTabBar(sx, sy, sw, tabH, tabs, activeId, barRad, t)
  local picked = nil
  ui.drawRectFilled(vec2(sx, sy), vec2(sx + sw, sy + tabH), t.cardBg, barRad)
  ui.drawRect(vec2(sx, sy), vec2(sx + sw, sy + tabH), t.btnBorder, barRad, 1.0)
  local tabW = math.floor(sw / #tabs)
  ENGINE.pushFontStyle("main")
  local tabLineH = ui.measureText("Ag").y
  for idx, tb in ipairs(tabs) do
    local tx = sx + (idx - 1) * tabW
    local tw = (idx == #tabs) and (sw - (idx - 1) * tabW) or tabW
    local isSel = (activeId == tb.id)
    local hov = UI.isHovered(tx, sy, tw, tabH)
    if isSel then
      ui.drawRectFilled(vec2(tx + 1, sy + 1), vec2(tx + tw - 1, sy + tabH - 1), t.accentSoft, math.max(0, barRad - 1))
      ui.drawRectFilled(vec2(tx + 4, sy + tabH - 3), vec2(tx + tw - 4, sy + tabH - 1), t.accent, 0)
    elseif hov then
      ui.drawRectFilled(vec2(tx + 1, sy + 1), vec2(tx + tw - 1, sy + tabH - 1), t.btnHover, math.max(0, barRad - 1))
    end
    if idx > 1 then
      ui.drawLine(vec2(tx, sy + 5), vec2(tx, sy + tabH - 5), t.btnBorder, 1.0)
    end
    local lblW = ui.measureText(tb.lbl).x
    ui.setCursor(vec2(tx + math.floor((tw - lblW) * 0.5), sy + math.max(2, math.floor((tabH - tabLineH) * 0.5))))
    ui.textColored(tb.lbl, isSel and t.accent or (hov and t.titleText or t.textMuted))
    if hov and ui.mouseClicked(ui.MouseButton.Left) then
      picked = tb.id
    end
  end
  ENGINE.popFontStyle()
  return picked
end

function UI.drawHelpPage(winSize, viewTop, viewBot, viewH, btnH, smallLineH, gap, t)
  local tr = ENGINE.getActiveThemeRenderer()
  local fxActive = ENGINE.isThemeFxEnabled() and (tr ~= nil)
  local sx, sy, sw = STATE.winPos.x + 12, viewTop + 2, STATE.winWidth - 24
  local barRad = math.max(0, t.radius - 2)
  local tabH = math.max(26, math.min(34, math.floor(viewH * 0.078)))
  local footH = math.max(24, math.ceil(smallLineH) + 9)
  local nextHelpTab = UI.drawSegmentedTabBar(sx, sy, sw, tabH, {
    { id = "start",  lbl = "QUICK START" },
    { id = "modes",  lbl = "MODES" },
    { id = "social", lbl = "SOCIAL" },
    { id = "report", lbl = "REPORT" }
  }, UI.helpTab, barRad, t)
  if nextHelpTab then
    UI.helpTab = nextHelpTab
    STATE.scrollY = 0
  end

  local bodyTop = sy + tabH + 5
  local bodyBot = viewBot - footH - 4
  local bodyH = math.max(60, bodyBot - bodyTop)
  local minRowH = math.max(20, math.ceil(smallLineH) + 5)
  local rowH = math.max(minRowH, math.min(34, math.floor(bodyH * 0.068)))
  local effGap = math.max(4, math.min(10, math.floor(bodyH * 0.018)))

  local inHelpView = UI.isHovered(STATE.winPos.x, bodyTop, winSize.x, bodyH)
  if inHelpView and STATE.maxScrollY > 0 and ui.mouseWheel then
    local mw = ui.mouseWheel()
    local wy = (type(mw) == "number") and mw or (mw and mw.y or 0)
    if wy ~= 0 then
      STATE.scrollY = math.max(0, math.min(STATE.maxScrollY, STATE.scrollY - wy * 28))
    end
  end
  STATE.scrollY = math.max(0, math.min(STATE.maxScrollY, STATE.scrollY))
  local sbPad = (STATE.maxScrollY > 0) and 8 or 0

  ui.pushClipRect(vec2(STATE.winPos.x + 2, bodyTop), vec2(STATE.winPos.x + winSize.x - 2, bodyBot), true)
  local ctx = UI._ctx
  ctx.sx, ctx.sw, ctx.curY, ctx.mp = sx, sw - sbPad, bodyTop - STATE.scrollY, ui.mousePos()
  ctx.bodyBot = bodyBot
  ctx.rowH, ctx.smallLineH, ctx.gap = rowH, smallLineH, effGap
  ctx.t, ctx.barRad, ctx.hoverHint = t, barRad, nil
  ctx.cardHdrH = math.ceil(smallLineH) + 6
  ctx.drawOptCard = function(cx, cy, cw, ch)
    if fxActive and tr.optionsCard then
      tr.optionsCard(cx, cy, cw, ch, t)
    else
      UI.drawAccentCard(cx, cy, cw, ch, t)
    end
  end

  if UI.helpTab == "modes" then
    UI.drawHelpModesTab(ctx)
  elseif UI.helpTab == "social" then
    UI.drawHelpSocialTab(ctx)
  elseif UI.helpTab == "report" then
    UI.drawHelpReportTab(ctx)
  else
    UI.drawHelpQuickStartTab(ctx)
  end

  local totalHelpH = (ctx.curY + STATE.scrollY) - bodyTop
  STATE.maxScrollY = math.max(0, totalHelpH - bodyH)
  ui.popClipRect()

  local footY = viewBot - footH
  ui.drawRectFilled(vec2(sx, footY), vec2(sx + sw, footY + footH), t.cardBg, barRad)
  ui.drawRectFilled(vec2(sx, footY + 3), vec2(sx + 3, footY + footH - 3), t.accent, 0)
  ENGINE.pushFontStyle("main")
  local footLineH = ui.measureText("Ag").y
  ui.setCursor(vec2(sx + 10, footY + math.max(2, math.floor((footH - footLineH) * 0.5))))
  ui.textColored(ctx.hoverHint or ("Powered by [RACE] Engine " .. HUD_VERSION .. "  •  Click Next > or tap the HUD preview to step through."), ctx.hoverHint and t.titleText or t.textMuted)
  ENGINE.popFontStyle()

  STATE.scrollY = animState.drawScrollbar("main", STATE.winPos.x + winSize.x - 7, bodyTop, bodyBot, STATE.scrollY, STATE.maxScrollY, totalHelpH, t)
  UI.drawPageChrome(winSize, t)
end

function APPS.drawExternalAppletPage(winSize, viewTop, viewBot, viewH, btnH, smallLineH, gap, frameDt, t)
  local entry = STATE.activeAppletId and APPS.loadedApplets[STATE.activeAppletId] or nil
  if entry and entry.ok and entry.mod and entry.mod.drawUI then
    local ctx = {
      theme = t,
      car = STATE.getCar(),
      sim = ac.getSim(),
      sendCmd = NET.sendCmd,
      pushFont = ENGINE.pushFontStyle,
      popFont = ENGINE.popFontStyle,
      drawBtn = UI.drawBtn,
      drawCard = UI.drawAccentCard,
      back = function() UI.navigateToPage("apps") end
    }
    local okRun, errRun = pcall(entry.mod.drawUI, vec2(STATE.winPos.x + 12, viewTop + 2), vec2(STATE.winWidth - 24, viewH - 4), frameDt, ctx)
    if not okRun then
      UI.drawSkeletonStubPage(winSize, viewTop, viewBot, viewH, btnH, smallLineH, gap,
        "APPLET RUNTIME ERROR", { tostring(errRun) }, t)
    else
      UI.drawPageChrome(winSize, t)
    end
  else
    UI.drawSkeletonStubPage(winSize, viewTop, viewBot, viewH, btnH, smallLineH, gap,
      "APPLET NOT LOADED", { (entry and entry.err) or "No external applet selected." }, t)
  end
end
function ENGINE.evalJerkyProgress(rawNorm, stallPoint)
  local x = math.max(0, math.min(1, rawNorm))
  if x >= 0.98 then return 100 end
  if x >= 0.87 then return 99 end
  -- Authentic 2001 serial-flasher bursty advance with a noticeable mid-bar stall + 99% hold
  local s = stallPoint or 0.42
  local stallSpan = 0.22
  local warped = x
  if x < s then
    warped = (x / s) * (s * 1.12)
  elseif x < s + stallSpan then
    warped = s * 1.12 + ((x - s) / stallSpan) * 0.02
  else
    local rem = (x - (s + stallSpan)) / math.max(0.05, 0.87 - (s + stallSpan))
    warped = (s * 1.12 + 0.02) + rem * (0.99 - (s * 1.12 + 0.02))
  end
  return math.max(0, math.min(99, math.floor(warped * 100 + 0.5)))
end

function ENGINE.startFirmwareFlash(tid)
  if not tid or not ENGINE.THEMES[tid] then return end
  local needDl = not ENGINE.isFirmwareDownloaded(tid)
  local doRetry = needDl and (math.random() < 0.38)
  local targetTh = ENGINE.THEMES[tid]
  local fMeta = ENGINE.FIRMWARE_META[tid] or { ver = "v1.0.0", desc = "" }
  local cBlue  = rgbm(0.55, 0.82, 1.0, 1.0)
  local cWhite = rgbm(0.90, 0.95, 1.0, 1.0)
  local cAmb   = rgbm(1.00, 0.82, 0.28, 1.0)
  local cRed   = rgbm(1.00, 0.34, 0.36, 1.0)
  local cGreen = rgbm(0.45, 0.96, 0.65, 1.0)
  local crcHex = string.format("0x%04X%04X", math.random(0x1000, 0xFFFF), math.random(0x1000, 0xFFFF))
  local seedHex = string.format("0x%04X", math.random(0x1000, 0xFFFF))

  ENGINE.fwFlashState.active = true
  ENGINE.fwFlashState.targetId = tid
  ENGINE.fwFlashState.isDownload = needDl
  ENGINE.fwFlashState.timer = 0
  ENGINE.fwFlashState.dur = doRetry and (5.60 + math.random() * 1.40) or (needDl and (3.80 + math.random() * 1.60) or (2.00 + math.random() * 1.00))
  ENGINE.fwFlashState.dlStall = 0.30 + math.random() * 0.32
  ENGINE.fwFlashState.flStall = 0.32 + math.random() * 0.30

  -- Build irregular, randomized-timing terminal steps (with 38% 1-time retry on first download)
  local steps = {}
  local curT = 0.0
  local function addStep(dtFrac, col, txt, kind)
    table.insert(steps, { at = curT, col = col, txt = txt, kind = kind })
    curT = curT + dtFrac
  end

  if needDl then
    addStep(0.05 + math.random() * 0.05, cBlue,  "[NET ] Resolving cdn.dbworks.net (TLS 1.3)...")
    addStep(0.04 + math.random() * 0.05, cWhite, "[HTTP] 200 OK — Content-Length: 524288 bytes")
    addStep(0.05 + math.random() * 0.06, cWhite, string.format("[GET ] /rom/%s_%s.bin (8 sectors)", tid, fMeta.ver))
    if doRetry then
      addStep(0.20 + math.random() * 0.10, cAmb,   "DL_BAR", "dl_fail")
      addStep(0.08 + math.random() * 0.06, cRed,   "[ERR ] TCP stream stalled @ sector 5 (CRC_ERR) — Retrying [1/1]...")
      addStep(0.06 + math.random() * 0.05, cBlue,  "[NET ] Switching to backup mirror2.dbworks.net...")
    end
    addStep(0.28 + math.random() * 0.14, cGreen, "DL_BAR", "dl")
    addStep(0.04 + math.random() * 0.05, cBlue,  "[SHA ] Verifying SHA-256 package digest... MATCH")
    addStep(0.05 + math.random() * 0.06, cWhite, "[NVRAM] Caching ROM image to Bank-B...")
    addStep(0.18 + math.random() * 0.08, cAmb,   "[EXEC] Launching DBWorks ECU-ROM Flasher...")
  else
    addStep(0.02,                        cAmb,   "[EXEC] Launching DBWorks ECU-ROM Flasher...")
  end

  local mythBanner = {
    { cBlue,  [[ .--ECU-ROM FLASHER // POWERED BY [RACE]----------------. ]] },
    { cWhite, [[ |  ___   ___   _     _   __   ___   _  __  ___         | ]] },
    { cWhite, [[ | |   \ | _ ) | |   | | /  \ | _ \ | |/ / / __| [1999] | ]] },
    { cWhite, [[ | | |) || _ \ | | _ | || () ||   / | ' <  \__ \ [v2.0] | ]] },
    { cWhite, [[ | |___/ |___/  \_/ \_/  \__/ |_|_\ |_|\_\ |___/ [CRC!] | ]] },
    { cBlue,  [[ '---------------------------------[ Proudly Presents ]-' ]] }
  }
  for idx, row in ipairs(mythBanner) do
    local isLast = (idx == #mythBanner)
    local holdDt = isLast and (needDl and (0.14 + math.random() * 0.04) or 0.03) or 0.008
    addStep(holdDt, row[1], row[2])
  end

  addStep(0.03 + math.random() * 0.04, cBlue,  "[BUS ] Probing CAN-H / CAN-L @ 1000 kbps... OK")
  addStep(0.03 + math.random() * 0.04, cBlue,  "[SYNC] Negotiating 115200 bps serial link... LOCKED")
  addStep(0.05 + math.random() * 0.06, cAmb,   "[SEC ] Bootloader seed-key (" .. seedHex .. ") -> UNLOCKED")
  addStep(0.06 + math.random() * 0.07, cAmb,   "[ERASE] Wiping EEPROM sectors 0x0000..0x7FFF...")
  addStep(0.03 + math.random() * 0.04, cWhite, "[PAGE] Switching NVRAM bank 0x01 -> 0x02...")
  addStep(0.28 + math.random() * 0.14, cWhite, "FL_BAR", "fl")
  addStep(0.04 + math.random() * 0.05, cWhite, "[VRFY] Read-back sector compare... 0 errors")
  addStep(0.05 + math.random() * 0.06, cBlue,  "[CRC ] IEEE-802.3 CRC32: " .. crcHex .. " [VERIFIED]")
  addStep(0.03 + math.random() * 0.04, cGreen, "[GPIO] Toggling display DTR reset pin...")
  addStep(0.04,                        cGreen, "[OK  ] Flash complete! Cold-booting " .. targetTh.name .. "...")

  local scale = (curT > 0) and (0.95 / curT) or 1.0
  for _, st in ipairs(steps) do st.at = st.at * scale end
  ENGINE.fwFlashState.steps = steps
  STATE.scrollY = 0
end

function UI.drawFirmwarePage(winSize, viewTop, viewBot, viewH, btnH, smallBtnH, smallLineH, gap, t)
  local sx, sy, sw = STATE.winPos.x + 12, viewTop + 2, STATE.winWidth - 24
  local dt = (ac.getDeltaT and ac.getDeltaT()) or 0.016

  -- Active CMD / PowerShell Terminal Screen during Download / Flash
  if ENGINE.fwFlashState.active and ENGINE.fwFlashState.targetId then
    ENGINE.fwFlashState.timer = ENGINE.fwFlashState.timer + dt
    local p = math.min(1.0, ENGINE.fwFlashState.timer / ENGINE.fwFlashState.dur)
    local targetTh = ENGINE.THEMES[ENGINE.fwFlashState.targetId] or t
    local fMeta = ENGINE.FIRMWARE_META[ENGINE.fwFlashState.targetId] or { ver = "v1.0.0", desc = "" }

    local termBot = viewBot - btnH - 8
    ui.drawRectFilled(vec2(sx, sy), vec2(sx + sw, termBot), rgbm(0.01, 0.04, 0.09, 0.97), 3)
    ui.drawRect(vec2(sx, sy), vec2(sx + sw, termBot), rgbm(0.24, 0.56, 0.92, 0.90), 3, 1.2)
    ui.drawRectFilled(vec2(sx, sy), vec2(sx + sw, sy + 20), rgbm(0.06, 0.14, 0.28, 0.98), 2)

    ui.pushFont(ui.Font.Monospace)
    ui.setCursor(vec2(sx + 8, sy + 3))
    ui.textColored("PS C:\\RACE-ECU> flash-util.exe --rom " .. ENGINE.fwFlashState.targetId .. ".bin", rgbm(0.88, 0.95, 1.0, 1.0))

    -- Collect visible lines and auto-scroll if they exceed terminal height
    local visibleLines = {}
    local steps = ENGINE.fwFlashState.steps or {}
    for idx, st in ipairs(steps) do
      if p >= st.at then
        local nextAt = (steps[idx + 1] and steps[idx + 1].at) or 0.98
        local segNorm = (nextAt > st.at) and ((p - st.at) / (nextAt - st.at)) or 1.0
        local txt = st.txt
        if st.kind == "dl" or st.kind == "dl_fail" then
          local maxCap = (st.kind == "dl_fail") and 64 or 100
          local pct = math.min(maxCap, ENGINE.evalJerkyProgress(segNorm, ENGINE.fwFlashState.dlStall))
          local blocks = math.floor(pct / 12.5)
          txt = string.format("[DL  ] Receiving blocks [%s%s] %3d%%", string.rep("#", blocks), string.rep(".", 8 - blocks), pct)
        elseif st.kind == "fl" then
          local pct = ENGINE.evalJerkyProgress(segNorm, ENGINE.fwFlashState.flStall)
          local addr = math.floor((pct / 100) * 0x7FFF)
          txt = string.format("[WRT ] Writing %s @ 0x%04X... %3d%%", fMeta.ver, addr, pct)
        end
        table.insert(visibleLines, { col = st.col, txt = txt })
      end
    end

    local lineStep = 16
    local maxLines = math.max(3, math.floor(((termBot - 24) - (sy + 26)) / lineStep))
    local startIdx = math.max(1, #visibleLines - maxLines + 1)
    local ly = sy + 26
    for i = startIdx, #visibleLines do
      ui.setCursor(vec2(sx + 10, ly))
      ui.textColored(visibleLines[i].txt, visibleLines[i].col)
      ly = ly + lineStep
    end

    -- Choppy Progress Bar synced to the active terminal step's discrete bursts
    local barP = (#steps > 0) and (math.min(#visibleLines, #steps) / #steps) or p
    local activeIdx = #visibleLines
    local curSt = steps[activeIdx]
    if curSt and (curSt.kind == "dl" or curSt.kind == "dl_fail" or curSt.kind == "fl") then
      local nextAt = (steps[activeIdx + 1] and steps[activeIdx + 1].at) or 0.98
      local segNorm = (nextAt > curSt.at) and ((p - curSt.at) / (nextAt - curSt.at)) or 1.0
      local stall = (curSt.kind == "fl") and ENGINE.fwFlashState.flStall or ENGINE.fwFlashState.dlStall
      local cap = (curSt.kind == "dl_fail") and 64 or 100
      local stepPct = math.min(cap, ENGINE.evalJerkyProgress(segNorm, stall)) / 100.0
      barP = ((activeIdx - 1) + stepPct) / #steps
    end
    barP = (p >= 0.98) and 1.0 or (math.floor(math.min(0.99, barP) * 28) / 28)

    local barY = termBot - 18
    ui.drawRectFilled(vec2(sx + 10, barY), vec2(sx + sw - 10, barY + 10), rgbm(0.05, 0.10, 0.20, 1.0), 2)
    ui.drawRectFilled(vec2(sx + 10, barY), vec2(sx + 10 + math.floor((sw - 20) * barP), barY + 10), targetTh.accent, 2)
    ui.popFont()

    if UI.drawBtn(vec2(sx, viewBot - btnH), vec2(sw, btnH), "Abort Flash", false, "main") then
      ENGINE.fwFlashState.active = false
      ENGINE.fwFlashState.targetId = nil
    end

    if p >= 1.0 then
      local finishedTid = ENGINE.fwFlashState.targetId
      ENGINE.markFirmwareDownloaded(finishedTid)
      uiStore.themeId = finishedTid
      ENGINE.fwFlashState.active = false
      ENGINE.fwFlashState.targetId = nil
      animState.previewBootStyle = nil
      animState.bootReturnPage = "hud"
      animState.bootTimer = 0
      animState.bootDur = ENGINE.nextBootDuration()
      UI.navigateToPage("hud")
    end
    UI.drawPageChrome(winSize, t)
    return
  end

  -- Firmware Selector Browser (Theme-Preview Cards)
  local inView = UI.isHovered(STATE.winPos.x, viewTop, winSize.x, viewH)
  if inView and STATE.maxScrollY > 0 and ui.mouseWheel then
    local mw = ui.mouseWheel()
    local wy = (type(mw) == "number") and mw or (mw and mw.y or 0)
    if wy ~= 0 then
      STATE.scrollY = math.max(0, math.min(STATE.maxScrollY, STATE.scrollY - wy * 28))
    end
  end
  STATE.scrollY = math.max(0, math.min(STATE.maxScrollY, STATE.scrollY))

  local sbPad = (STATE.maxScrollY > 0) and 8 or 0
  local cw = sw - sbPad
  local curThemeId = uiStore.themeId or "flagship"

  ui.pushClipRect(vec2(STATE.winPos.x + 2, viewTop), vec2(STATE.winPos.x + winSize.x - 2, viewBot), true)
  local curY = sy - STATE.scrollY
  local hasCachedRoms = (string.match(uiStore.finishSpMap or "", "_fwDl=([^;]*)") or "") ~= ""
  ENGINE.pushFontStyle("small")
  local purgeLbl = hasCachedRoms and "Purge Cached ROMs" or "ROM Cache Clean"
  local purgeW = math.max(114, math.ceil(ui.measureText(purgeLbl).x) + 16)
  ui.setCursor(vec2(sx + 2, curY + 3))
  ui.textColored("FIRMWARE REPOSITORY — SELECT ROM TO DOWNLOAD OR FLASH", t.accent)
  if UI.drawBtn(vec2(sx + cw - purgeW, curY), vec2(purgeW, math.ceil(smallLineH) + 6), purgeLbl, false, "small") and hasCachedRoms then
    ENGINE.clearDownloadedFirmwares()
  end
  ENGINE.popFontStyle()
  curY = curY + math.ceil(smallLineH) + 10

  local cardH = 54
  for _, tid in ipairs(ENGINE.THEME_ORDER) do
    local fTh = ENGINE.THEMES[tid]
    local fMeta = ENGINE.FIRMWARE_META[tid] or { ver = "v1.0", desc = "" }
    local isCur = (tid == curThemeId)
    local isDl = ENGINE.isFirmwareDownloaded(tid)
    local cRad = math.max(1, fTh.cardRadius or 3)

    -- Paint each card using that firmware's OWN authentic color scheme!
    ui.drawRectFilled(vec2(sx, curY), vec2(sx + cw, curY + cardH), rgbm(fTh.cardBg.r, fTh.cardBg.g, fTh.cardBg.b, 0.96), cRad)
    ui.drawRect(vec2(sx, curY), vec2(sx + cw, curY + cardH), isCur and fTh.accent or fTh.winBorder, cRad, isCur and 1.5 or 1.0)
    ui.drawRectFilled(vec2(sx, curY + 2), vec2(sx + 4, curY + cardH - 2), fTh.accent, 0)

    local actBtnW = 128
    local txtMaxW = cw - actBtnW - 22

    ENGINE.pushFontStyle("main")
    ui.setCursor(vec2(sx + 12, curY + 5))
    ui.textColored(fTh.name, fTh.titleText)
    local nameW = ui.measureText(fTh.name).x
    ENGINE.popFontStyle()

    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(sx + 18 + nameW, curY + 8))
    ui.textColored(fMeta.ver, fTh.accent)

    local descTxt = fMeta.desc
    while #descTxt > 8 and ui.measureText(descTxt).x > txtMaxW do
      descTxt = string.sub(descTxt, 1, #descTxt - 4) .. ".."
    end
    ui.setCursor(vec2(sx + 12, curY + 28))
    ui.textColored(descTxt, fTh.textPrimary)

    local bPos = vec2(sx + cw - actBtnW - 8, curY + math.floor((cardH - 24) * 0.5))
    if isCur then
      ui.drawRectFilled(bPos, bPos + vec2(actBtnW, 24), fTh.accentSoft, cRad)
      ui.drawRect(bPos, bPos + vec2(actBtnW, 24), fTh.accent, cRad, 1.0)
      local instM = ui.measureText("[INSTALLED]")
      ui.setCursor(vec2(bPos.x + math.floor((actBtnW - instM.x) * 0.5), bPos.y + math.floor((24 - instM.y) * 0.5)))
      ui.textColored("[INSTALLED]", fTh.accent)
    else
      local btnLbl = isDl and "Flash Firmware" or "Download Firmware"
      local btnTxtW = ui.measureText(btnLbl).x
      local padSpaces = math.max(0, math.floor(((actBtnW - 16 - btnTxtW) * 0.5) / math.max(1, ui.measureText(" ").x)))
      if UI.drawBtn(bPos, vec2(actBtnW, 24), string.rep(" ", padSpaces) .. btnLbl, not isDl, "small") then
        ENGINE.startFirmwareFlash(tid)
      end
    end
    ENGINE.popFontStyle()

    curY = curY + cardH + gap
  end

  local totalH = (curY + btnH + 10 + STATE.scrollY) - viewTop
  STATE.maxScrollY = math.max(0, totalH - viewH)
  ui.popClipRect()
  STATE.scrollY = animState.drawScrollbar("main", STATE.winPos.x + winSize.x - 7, viewTop, viewBot, STATE.scrollY, STATE.maxScrollY, totalH, t)
  UI.drawPageChrome(winSize, t)
end

UI.optionsTab = UI.optionsTab or "display"
UI.confirmClearCache = false

function ENGINE.clearAllClientCacheAndReload()
  uiStore.finishSpMap = ""
  pfpState.inboundBuf = {}
  pfpState.masterQueue = {}
  pfpState.cacheByPid = {}
  STATE.listsByRoute = {}
  STATE.bucketRevsByRoute = {}
  STATE.serverBucketRevsByRoute = {}
  STATE.myRankByRoute = {}
  STATE.refSectorsByRoute = {}
  STATE.activeCarOrder = {}
  STATE.carByCid = {}
  STATE.cidByModel = {}
  SOCIAL.profByDriver = {}
  animState.cachedGrpOrder = nil
  UI.confirmClearCache = false
  if ac.broadcastSharedEvent then
    pcall(function() ac.broadcastSharedEvent("race.hud.reloadNow", {}) end)
  end
  pcall(function() ac.sendChatMessage("!reload") end)
end

UI.optNav = { focusIdx = 1, rowCount = 0, stepX = 0, activate = false, cd = 0 }

function UI.stepConsoleNav(dt)
  local nav = UI.optNav
  nav.stepX, nav.activate = 0, false
  if (nav.cd or 0) > 0 then nav.cd = math.max(0, nav.cd - dt); return end
  local up, dn, lt, rt, ok, lb, rb = false, false, false, false, false, false, false
  pcall(function()
    if ac.isKeyDown then
      up = ac.isKeyDown(ac.KeyIndex.Up)
      dn = ac.isKeyDown(ac.KeyIndex.Down)
      lt = ac.isKeyDown(ac.KeyIndex.Left)
      rt = ac.isKeyDown(ac.KeyIndex.Right)
      ok = ac.isKeyDown(ac.KeyIndex.Return)
      lb = ac.isKeyDown(ac.KeyIndex.Q)
      rb = ac.isKeyDown(ac.KeyIndex.E)
    end
    if ac.isGamepadButtonDown and ac.GamepadButton then
      up = up or ac.isGamepadButtonDown(0, ac.GamepadButton.DPadUp)
      dn = dn or ac.isGamepadButtonDown(0, ac.GamepadButton.DPadDown)
      lt = lt or ac.isGamepadButtonDown(0, ac.GamepadButton.DPadLeft)
      rt = rt or ac.isGamepadButtonDown(0, ac.GamepadButton.DPadRight)
      ok = ok or ac.isGamepadButtonDown(0, ac.GamepadButton.A)
      lb = lb or ac.isGamepadButtonDown(0, ac.GamepadButton.LeftShoulder)
      rb = rb or ac.isGamepadButtonDown(0, ac.GamepadButton.RightShoulder)
    end
  end)
  if lb or rb then
    local order = { "appearance", "motion", "system" }
    local cur = (UI.optionsTab == "motion") and 2 or ((UI.optionsTab == "system") and 3 or 1)
    local nxt = rb and ((cur % 3) + 1) or (((cur - 2) % 3) + 1)
    UI.optionsTab, nav.focusIdx, UI.confirmClearCache, STATE.scrollY = order[nxt], 1, false, 0
    nav.cd = 0.20
  elseif up or dn then
    local maxR = math.max(1, nav.rowCount or 1)
    nav.focusIdx = dn and ((nav.focusIdx % maxR) + 1) or (((nav.focusIdx - 2) % maxR) + 1)
    nav.cd = 0.16
  elseif lt or rt then
    nav.stepX = rt and 1 or -1
    nav.cd = 0.16
  elseif ok then
    nav.activate = true
    nav.cd = 0.20
  end
end

function UI.beginConsoleRow(x, y, w, h, hintText, ctx)
  local nav, t = UI.optNav, ctx.t
  nav.rowCount = (nav.rowCount or 0) + 1
  local idx = nav.rowCount
  local hov = UI.isHovered(x, y, w, h)
  if hov then nav.focusIdx = idx end
  local focused = (nav.focusIdx == idx)
  if focused then ctx.hoverHint = hintText end
  ui.drawRectFilled(vec2(x, y), vec2(x + w, y + h), focused and t.accentSoft or rgbm(1, 1, 1, 0.015), ctx.barRad)
  if focused then
    ui.drawRectFilled(vec2(x, y + 3), vec2(x + 3, y + h - 3), t.accent, 0)
  end
  ui.drawLine(vec2(x + 4, y + h), vec2(x + w - 4, y + h), rgbm(1, 1, 1, 0.05), 1.0)
  return focused, hov, (focused and nav.stepX or 0), (focused and nav.activate or false)
end

function UI.drawConsoleSegRow(x, y, w, h, label, items, activeVal, onSelect, hintText, ctx)
  local t = ctx.t
  local focused, _, stepX = UI.beginConsoleRow(x, y, w, h, hintText, ctx)
  local curIdx = 1
  for idx, it in ipairs(items) do
    local match = (type(activeVal) == "number" and type(it.val) == "number")
      and (math.abs(activeVal - it.val) < 0.03) or (activeVal == it.val)
    if match then curIdx = idx break end
  end
  if stepX ~= 0 then
    local nxt = ((curIdx - 1 + stepX) % #items) + 1
    onSelect(items[nxt].val)
    curIdx = nxt
  end
  ENGINE.pushFontStyle("main")
  local mH = ui.measureText("Ag").y
  ui.setCursor(vec2(x + 10, y + math.max(2, math.floor((h - mH) * 0.5))))
  ui.textColored(label, focused and t.titleText or t.textPrimary)
  ENGINE.popFontStyle()

  local trackW = math.min(math.floor(w * 0.56), math.max(156, #items * 64))
  local tx0, ty0, th = x + w - trackW - 6, y + 3, h - 6
  ui.drawRectFilled(vec2(tx0, ty0), vec2(tx0 + trackW, ty0 + th), t.btnBg, ctx.barRad)
  local segW = math.floor((trackW - 4) / #items)
  ENGINE.pushFontStyle("small")
  for idx, it in ipairs(items) do
    local sx0 = tx0 + 2 + (idx - 1) * segW
    local sw = (idx == #items) and (trackW - 4 - (idx - 1) * segW) or segW
    local isSel = (idx == curIdx)
    local sHov = UI.isHovered(sx0, ty0, sw, th)
    if isSel then
      ui.drawRectFilled(vec2(sx0, ty0 + 1), vec2(sx0 + sw, ty0 + th - 1), t.accent, math.max(1, ctx.barRad - 1))
    elseif sHov then
      ui.drawRectFilled(vec2(sx0, ty0 + 1), vec2(sx0 + sw, ty0 + th - 1), t.btnHover, math.max(1, ctx.barRad - 1))
    end
    local lw = ui.measureText(it.lbl).x
    ui.setCursor(vec2(sx0 + math.floor((sw - lw) * 0.5), ty0 + math.max(1, math.floor((th - ctx.smallLineH) * 0.5))))
    ui.textColored(it.lbl, isSel and rgbm(0.05, 0.06, 0.08, 1.0) or (sHov and t.titleText or t.textMuted))
    if sHov and ui.mouseClicked(ui.MouseButton.Left) then onSelect(it.val) end
  end
  ENGINE.popFontStyle()
end

function UI.drawConsoleToggleRow(x, y, w, h, label, isOn, onToggle, hintText, ctx)
  local t = ctx.t
  local focused, hov, stepX, act = UI.beginConsoleRow(x, y, w, h, hintText, ctx)
  if stepX ~= 0 or act or (hov and ui.mouseClicked(ui.MouseButton.Left)) then onToggle() end
  ENGINE.pushFontStyle("main")
  local mH = ui.measureText("Ag").y
  ui.setCursor(vec2(x + 10, y + math.max(2, math.floor((h - mH) * 0.5))))
  ui.textColored(label, focused and t.titleText or t.textPrimary)
  ENGINE.popFontStyle()

  local swW, th = 84, h - 6
  local sx0, sy0 = x + w - swW - 6, y + 3
  ui.drawRectFilled(vec2(sx0, sy0), vec2(sx0 + swW, sy0 + th), t.btnBg, ctx.barRad)
  local half = math.floor((swW - 4) / 2)
  local pillX = isOn and (sx0 + 2 + half) or (sx0 + 2)
  ui.drawRectFilled(vec2(pillX, sy0 + 1), vec2(pillX + half, sy0 + th - 1), isOn and t.gainText or t.btnHover, math.max(1, ctx.barRad - 1))
  ENGINE.pushFontStyle("small")
  local ty = sy0 + math.max(1, math.floor((th - ctx.smallLineH) * 0.5))
  ui.setCursor(vec2(sx0 + 2 + math.floor((half - ui.measureText("OFF").x) * 0.5), ty))
  ui.textColored("OFF", (not isOn) and t.titleText or t.textMuted)
  ui.setCursor(vec2(sx0 + 2 + half + math.floor((half - ui.measureText("ON").x) * 0.5), ty))
  ui.textColored("ON", isOn and rgbm(0.04, 0.08, 0.05, 1.0) or t.textMuted)
  ENGINE.popFontStyle()
end

function UI.drawConsoleActionRow(x, y, w, h, label, valueTag, onClick, hintText, ctx)
  local t = ctx.t
  local focused, hov, _, act = UI.beginConsoleRow(x, y, w, h, hintText, ctx)
  if act or (hov and ui.mouseClicked(ui.MouseButton.Left)) then onClick() end
  ENGINE.pushFontStyle("main")
  local mH = ui.measureText("Ag").y
  ui.setCursor(vec2(x + 10, y + math.max(2, math.floor((h - mH) * 0.5))))
  ui.textColored(label, focused and t.titleText or t.textPrimary)
  local tag = tostring(valueTag or "") .. "  >"
  ui.setCursor(vec2(x + w - ui.measureText(tag).x - 10, y + math.max(2, math.floor((h - mH) * 0.5))))
  ui.textColored(tag, t.accent)
  ENGINE.popFontStyle()
end

function UI.drawConsoleAppearancePreview(sx, curY, sw, ctx)
  local t, barRad = ctx.t, ctx.barRad
  local effTm = (uiStore.timerSize == "medium" or uiStore.timerSize == "compact" or uiStore.timerSize == "small") and "medium" or "large"
  local tRole = (effTm == "large") and "huge" or "title"
  ENGINE.pushFontStyle(tRole)
  local tM = ui.measureText("01:24.8")
  ENGINE.popFontStyle()

  local secH = math.max(22, math.ceil(ctx.smallLineH * 2) + 4)
  local lbH = math.max(22, math.ceil(ctx.smallLineH) + 6)
  local pvH = math.ceil(tM.y) + secH + lbH + 18
  local ix, iw = sx + 8, sw - 16

  ui.drawRectFilled(vec2(sx, curY), vec2(sx + sw, curY + pvH), t.cardBg, barRad)
  ui.drawRect(vec2(sx, curY), vec2(sx + sw, curY + pvH), t.winBorder, barRad, 1.0)

  local tY = curY + 4
  ENGINE.pushFontStyle(tRole)
  ui.setCursor(vec2(ix, tY)); ui.textColored("01:24.8", t.gainText)
  ENGINE.popFontStyle()

  local refMap = { pb = "VS MY PB", car = "VS CAR WR", overall = "VS OV #1" }
  local refTag = refMap[STATE.getSplitRefMode()] or "VS MY PB"
  ENGINE.pushFontStyle("small")
  local midY = tY + math.max(0, math.floor((tM.y - ctx.smallLineH) * 0.5))
  ui.setCursor(vec2(ix + tM.x + 14, midY)); ui.textColored("-0.42s (" .. refTag .. ")", t.gainText)
  local stTxt = uiStore.showLiveStrip and "[LIVE PREVIEW]" or "[STRIP HIDDEN]"
  ui.setCursor(vec2(ix + iw - ui.measureText(stTxt).x, midY))
  ui.textColored(stTxt, uiStore.showLiveStrip and t.accent or t.textMuted)

  local sY = tY + math.ceil(tM.y) + 3
  local cellW = math.floor((iw - 32) / 9)
  local deltas = { "-0.12", "-0.18", "+0.05", "-0.11", "-0.06", "--", "--", "--", "--" }
  for s = 1, 9 do
    local cx = ix + (s - 1) * (cellW + 4)
    local hit, fast = (s <= 5), (s ~= 3)
    ui.drawRectFilled(vec2(cx, sY), vec2(cx + cellW, sY + secH), not hit and t.secIdleBg or (fast and t.secFastBg or t.secSlowBg), barRad)
    ui.setCursor(vec2(cx + 3, sY + 1)); ui.textColored("0" .. s, hit and t.accent or t.textMuted)
    ui.setCursor(vec2(cx + 3, sY + 1 + ctx.smallLineH)); ui.textColored(deltas[s], not hit and t.secIdleTx or (fast and t.secFastTx or t.secSlowTx))
  end
  ENGINE.popFontStyle()

  local rY = sY + secH + 4
  ui.drawRectFilled(vec2(ix, rY), vec2(ix + iw, rY + lbH), t.accentSoft, barRad)
  ui.drawRectFilled(vec2(ix, rY + 2), vec2(ix + 3, rY + lbH - 2), t.gold, 0)
  ENGINE.pushFontStyle("main")
  local mOff = math.max(1, math.floor((lbH - ui.measureText("Ag").y) * 0.5))
  local thName = (ENGINE.THEMES[uiStore.themeId or "flagship"] and ENGINE.THEMES[uiStore.themeId or "flagship"].name) or "[RACE] 2.0"
  ui.setCursor(vec2(ix + 9, rY + mOff)); ui.textColored("01  LEADER  //  " .. thName, t.titleText)
  local tmW = ui.measureText("01:23.551").x
  ui.setCursor(vec2(ix + iw - tmW - 8, rY + mOff)); ui.textColored("01:23.551", t.gold)
  ENGINE.popFontStyle()
  ctx.curY = curY + pvH + ctx.gap
end

function UI.drawOptionsAppearanceCard1(ctx)
  local sx, sw, rowH, gap, t, barRad = ctx.sx, ctx.sw, ctx.rowH, ctx.gap, ctx.t, ctx.barRad
  local hdrH = ctx.cardHdrH
  local y1 = ctx.curY
  local c1H = hdrH + (rowH * 4) + (gap * 3) + 8
  ctx.drawOptCard(sx, y1, sw, c1H)
  ENGINE.pushFontStyle("small")
  ui.setCursor(vec2(sx + 10, y1 + 4)); ui.textColored("FIRMWARE & VISUAL STYLE", t.cardTitle)
  ENGINE.popFontStyle()

  local ix, iw, ry = sx + 10, sw - 20, y1 + hdrH
  local curThemeId = uiStore.themeId or "flagship"
  local thName = (ENGINE.THEMES[curThemeId] and ENGINE.THEMES[curThemeId].name) or "[RACE] 2.0"
  local skinsW = 148
  local fwW = iw - skinsW - 6
  if UI.isHovered(ix, ry, fwW, rowH) then ctx.hoverHint = "Browse & flash all 8 authentic motorsport hardware firmwares." end
  if UI.drawBtn(vec2(ix, ry), vec2(fwW, rowH), "Firmware Repository... [" .. thName .. "]", true, "small") then
    UI.navigateToPage("firmware")
  end
  local fxOn = ENGINE.isThemeFxEnabled()
  if UI.isHovered(ix + fwW + 6, ry, skinsW, rowH) then ctx.hoverHint = "Enable custom hardware bezels & widgets per firmware." end
  if UI.drawBtn(vec2(ix + fwW + 6, ry), vec2(skinsW, rowH), fxOn and "Brand Skins: ON" or "Brand Skins: OFF", fxOn, "small") then
    ENGINE.setThemeFxEnabled(not fxOn)
  end

  ry = ry + rowH + gap
  local fontItems = {}
  for _, fid in ipairs(ENGINE.FONT_ORDER) do
    local shortN = string.gsub((ENGINE.FONTS[fid] and ENGINE.FONTS[fid].name) or fid, "^%S+%s+", "")
    table.insert(fontItems, { lbl = shortN, val = fid })
  end
  UI.drawOptionPillRow(ix, ry, iw, rowH, "Typography", fontItems, uiStore.fontId or "sans", function(v)
    uiStore.fontId = v
  end, "Switch global HUD typeface between Sans, Monospace, Bold, Compact, or Italic.", ctx)

  ry = ry + rowH + gap
  local accIdx = uiStore.accentIdx or 0
  local accName = (ENGINE.ACCENT_SWATCHES[accIdx + 1] and ENGINE.ACCENT_SWATCHES[accIdx + 1].name) or "Theme Default"
  if UI.isHovered(ix, ry, iw, rowH) then ctx.hoverHint = "Click a color swatch to override the active theme's primary highlight." end
  ENGINE.pushFontStyle("small")
  ui.setCursor(vec2(ix, ry + math.max(2, math.floor((rowH - ctx.smallLineH) * 0.5))))
  ui.textColored("Accent (" .. accName .. ")", t.textPrimary)
  local swAreaX = ix + math.max(140, math.floor(iw * 0.36))
  local swCount = #ENGINE.ACCENT_SWATCHES
  local swGap = 5
  local swW = math.floor((iw - (swAreaX - ix) - swGap * (swCount - 1)) / swCount)
  for idx, sw in ipairs(ENGINE.ACCENT_SWATCHES) do
    local bx = swAreaX + (idx - 1) * (swW + swGap)
    local isSel = (accIdx == idx - 1)
    local swatchCol = sw.col or (ENGINE.THEMES[curThemeId] and ENGINE.THEMES[curThemeId].accent) or t.accent
    ui.drawRectFilled(vec2(bx, ry + 2), vec2(bx + swW, ry + rowH - 2), swatchCol, barRad)
    ui.drawRect(vec2(bx, ry + 2), vec2(bx + swW, ry + rowH - 2), isSel and t.titleText or t.btnBorder, barRad, isSel and 1.8 or 1.0)
    if UI.isClicked(bx, ry, swW, rowH) then uiStore.accentIdx = idx - 1 end
  end
  ENGINE.popFontStyle()

  ry = ry + rowH + gap
  local halfW = math.floor((iw - 8) / 2)
  if UI.isHovered(ix, ry, halfW, rowH) then ctx.hoverHint = "Override window and card corner rounding." end
  local cItems = { { lbl = "Auto", val = -1 }, { lbl = "0px", val = 0 }, { lbl = "4px", val = 4 }, { lbl = "8px", val = 8 } }
  ENGINE.pushFontStyle("small")
  ui.setCursor(vec2(ix, ry + math.max(2, math.floor((rowH - ctx.smallLineH) * 0.5))))
  ui.textColored("Corners", t.textPrimary)
  local cX0 = ix + 56
  local cPillW = math.floor((halfW - 56 - 9) / 4)
  for idx, ci in ipairs(cItems) do
    local px = cX0 + (idx - 1) * (cPillW + 3)
    if UI.drawBtn(vec2(px, ry), vec2(cPillW, rowH), ci.lbl, (uiStore.cornerRadius or -1) == ci.val, "small") then
      uiStore.cornerRadius = ci.val
    end
  end

  local opX = ix + halfW + 8
  local opW = iw - halfW - 8
  if UI.isHovered(opX, ry, opW, rowH) then ctx.hoverHint = "Drag to adjust background glass opacity (10% to 100%)." end
  local opVal = math.max(0.10, math.min(1.0, uiStore.bgAlpha ~= nil and uiStore.bgAlpha or 0.88))
  local opNorm = (opVal - 0.10) / 0.90
  ui.setCursor(vec2(opX, ry + math.max(2, math.floor((rowH - ctx.smallLineH) * 0.5))))
  ui.textColored(string.format("Opacity %d%%", math.floor(opVal * 100 + 0.5)), t.textPrimary)
  local slX, slW = opX + 76, opW - 76
  local slHov = UI.isHovered(slX, ry, slW, rowH)
  ui.drawRectFilled(vec2(slX, ry + 3), vec2(slX + slW, ry + rowH - 3), t.btnBg, barRad)
  ui.drawRectFilled(vec2(slX + 1, ry + 4), vec2(slX + 1 + (slW - 2) * opNorm, ry + rowH - 4), t.accentSoft, barRad)
  ui.drawRectFilled(vec2(slX + (slW - 5) * opNorm, ry + 2), vec2(slX + (slW - 5) * opNorm + 4, ry + rowH - 2), t.accent, 1)
  ui.drawRect(vec2(slX, ry + 3), vec2(slX + slW, ry + rowH - 3), slHov and t.btnHoverBorder or t.btnBorder, barRad, 1)
  if slHov and ui.mouseDown(ui.MouseButton.Left) then
    uiStore.bgAlpha = 0.10 + math.max(0, math.min(1, (ctx.mp.x - slX) / slW)) * 0.90
  end
  ENGINE.popFontStyle()
  ctx.curY = y1 + c1H + gap
end
function UI.drawOptionsAppearanceTab(ctx)
  UI.drawOptionsAppearanceCard1(ctx)
  local sx, sw, rowH, gap, t, barRad = ctx.sx, ctx.sw, ctx.rowH, ctx.gap, ctx.t, ctx.barRad
  local hdrH = ctx.cardHdrH
  local y2 = ctx.curY
  local c2H = hdrH + (rowH * 4) + (gap * 3) + 8
  ctx.drawOptCard(sx, y2, sw, c2H)
  ENGINE.pushFontStyle("small")
  ui.setCursor(vec2(sx + 10, y2 + 4)); ui.textColored("HUD LAYOUT & TIMING", t.cardTitle)
  ENGINE.popFontStyle()

  local ix, iw, r2 = sx + 10, sw - 20, y2 + hdrH
  UI.drawOptionPillRow(ix, r2, iw, rowH, "UI Scale", {
    { lbl = "Default", val = 1.0 }, { lbl = "Large", val = 1.15 }
  }, ENGINE.getUiScale(), function(v) uiStore.uiScale = v end, "Switch HUD scale between Default (100%) and Large (115%).", ctx)

  r2 = r2 + rowH + gap
  local effTm = (uiStore.timerSize == "medium" or uiStore.timerSize == "compact" or uiStore.timerSize == "small") and "medium" or "large"
  UI.drawOptionPillRow(ix, r2, iw, rowH, "Timer Digits", {
    { lbl = "Default", val = "large" }, { lbl = "Compact", val = "medium" }
  }, effTm, function(v) uiStore.timerSize = v end, "Choose Default or Compact live timer digit size.", ctx)

  r2 = r2 + rowH + gap
  UI.drawOptionPillRow(ix, r2, iw, rowH, "Split Benchmark", {
    { lbl = "Personal Best", val = "pb" }, { lbl = "Car Record", val = "car" }, { lbl = "Overall #1", val = "overall" }
  }, STATE.getSplitRefMode(), function(v) STATE.setSplitRefMode(v, false) end, "Default target benchmark for live split deltas (also right-clickable on timer).", ctx)

  r2 = r2 + rowH + gap
  local halfW = math.floor((iw - 8) / 2)
  local opX, opW = ix + halfW + 8, iw - halfW - 8
  if UI.isHovered(ix, r2, halfW, rowH) then ctx.hoverHint = "Toggle the live stage/lap timer and sector delta strip on the main HUD." end
  if UI.drawBtn(vec2(ix, r2), vec2(halfW, rowH), uiStore.showLiveStrip and "Live Timer Strip: ON" or "Live Timer Strip: OFF", uiStore.showLiveStrip == true, "small") then
    uiStore.showLiveStrip = not uiStore.showLiveStrip
  end
  if UI.isHovered(opX, r2, opW, rowH) then ctx.hoverHint = "Automatically morph into [RACE] SPECTATOR broadcast overlay when spectating." end
  if UI.drawBtn(vec2(opX, r2), vec2(opW, rowH), (uiStore.autoSpectator ~= false) and "Auto Spectator: ON" or "Auto Spectator: OFF", uiStore.autoSpectator ~= false, "small") then
    uiStore.autoSpectator = (uiStore.autoSpectator == false)
  end

  local curY = y2 + c2H + gap
  local tRole = (effTm == "large") and "huge" or "title"
  local tStr = "01:24.8"
  ENGINE.pushFontStyle(tRole)
  local tM = ui.measureText(tStr)
  ENGINE.popFontStyle()

  local secCellH = math.max(24, math.ceil(ctx.smallLineH * 2) + 6)
  local lbSampleH = math.max(24, math.ceil(ctx.smallLineH) + 8)
  local stripBoxH = math.ceil(tM.y) + secCellH + 12
  local pvH = hdrH + stripBoxH + 6 + lbSampleH + 8
  ctx.drawOptCard(sx, curY, sw, pvH)
  if UI.isHovered(sx, curY, sw, pvH) then ctx.hoverHint = "Unified live preview of your active firmware, typography, scale, opacity & timer layout." end

  local curThemeId = uiStore.themeId or "flagship"
  local thName = (ENGINE.THEMES[curThemeId] and ENGINE.THEMES[curThemeId].name) or "[RACE] 2.0"
  local curFontObj = ENGINE.FONTS[uiStore.fontId or "sans"] or ENGINE.FONTS.sans
  local accIdx = uiStore.accentIdx or 0
  local accName = (ENGINE.ACCENT_SWATCHES[accIdx + 1] and ENGINE.ACCENT_SWATCHES[accIdx + 1].name) or "Theme Default"
  local refMap = { pb = "VS MY PB", car = "VS CAR WR", overall = "VS OV #1" }
  local refTag = refMap[STATE.getSplitRefMode()] or "VS MY PB"

  ENGINE.pushFontStyle("small")
  ui.setCursor(vec2(ix, curY + 4)); ui.textColored("LIVE PREVIEW  //  " .. string.upper(thName) .. "  •  " .. string.upper(curFontObj.name), t.cardTitle)
  local stBadge = uiStore.showLiveStrip and "[STRIP ACTIVE]" or "[STRIP HIDDEN]"
  ui.setCursor(vec2(ix + iw - ui.measureText(stBadge).x, curY + 4))
  ui.textColored(stBadge, uiStore.showLiveStrip and t.gainText or t.textMuted)
  ENGINE.popFontStyle()

  local boxY = curY + hdrH + 2
  ui.drawRectFilled(vec2(ix, boxY), vec2(ix + iw, boxY + stripBoxH), t.winBg, barRad)
  ui.drawRect(vec2(ix, boxY), vec2(ix + iw, boxY + stripBoxH), t.winBorder, barRad, 1.0)
  local tY = boxY + 4
  ENGINE.pushFontStyle(tRole)
  ui.setCursor(vec2(ix + 8, tY)); ui.textColored(tStr, t.gainText)
  ENGINE.popFontStyle()

  ENGINE.pushFontStyle("small")
  local midY = tY + math.max(0, math.floor((tM.y - ctx.smallLineH) * 0.5))
  ui.setCursor(vec2(ix + tM.x + 18, midY)); ui.textColored("-0.42s (" .. refTag .. ")", t.gainText)
  local liveTag = "[LIVE]"
  ui.setCursor(vec2(ix + iw - ui.measureText(liveTag).x - 8, midY)); ui.textColored(liveTag, t.accent)

  local sY = boxY + stripBoxH - secCellH - 5
  local cellGap = 4
  local cellW = math.floor((iw - 16 - cellGap * 8) / 9)
  local sampleDeltas = { "-0.12", "-0.18", "+0.05", "-0.11", "-0.06", "--", "--", "--", "--" }
  for s = 1, 9 do
    local cx = ix + 8 + (s - 1) * (cellW + cellGap)
    local hit = (s <= 5)
    local fast = (s ~= 3)
    ui.drawRectFilled(vec2(cx, sY), vec2(cx + cellW, sY + secCellH), not hit and t.secIdleBg or (fast and t.secFastBg or t.secSlowBg), barRad)
    ui.drawRect(vec2(cx, sY), vec2(cx + cellW, sY + secCellH), hit and t.accent or t.btnBorder, barRad, 1.0)
    ui.setCursor(vec2(cx + 3, sY + 1)); ui.textColored("0" .. s, hit and t.accent or t.textMuted)
    ui.setCursor(vec2(cx + 3, sY + 1 + ctx.smallLineH)); ui.textColored(sampleDeltas[s], not hit and t.secIdleTx or (fast and t.secFastTx or t.secSlowTx))
  end
  ENGINE.popFontStyle()

  local r1Y = boxY + stripBoxH + 6
  ui.drawRectFilled(vec2(ix, r1Y), vec2(ix + iw, r1Y + lbSampleH), t.accentSoft, barRad)
  ui.drawRect(vec2(ix, r1Y), vec2(ix + iw, r1Y + lbSampleH), t.accent, barRad, 1.0)
  ui.drawRectFilled(vec2(ix, r1Y + 2), vec2(ix + 3, r1Y + lbSampleH - 2), t.gold, 0)
  ENGINE.pushFontStyle("main")
  local mOff = math.max(2, math.floor((lbSampleH - ui.measureText("Ag").y) * 0.5))
  ui.setCursor(vec2(ix + 10, r1Y + mOff)); ui.textColored("01  LEADER  //  " .. accName, t.titleText)
  local t1Txt = "01:23.551"
  ui.setCursor(vec2(ix + iw - ui.measureText(t1Txt).x - 10, r1Y + mOff)); ui.textColored(t1Txt, t.gold)
  ENGINE.popFontStyle()

  ctx.curY = curY + pvH + gap
end

function UI.drawOptionsMotionTab(ctx)
  local sx, sw, rowH, gap, t, barRad = ctx.sx, ctx.sw, ctx.rowH, ctx.gap, ctx.t, ctx.barRad
  local hdrH = ctx.cardHdrH
  local y1 = ctx.curY
  local c1H = hdrH + (rowH * 3) + (gap * 2) + 8
  ctx.drawOptCard(sx, y1, sw, c1H)
  ENGINE.pushFontStyle("small")
  ui.setCursor(vec2(sx + 10, y1 + 4)); ui.textColored("INTERFACE MOTION", t.cardTitle)
  ENGINE.popFontStyle()

  local ix, iw, ry = sx + 10, sw - 20, y1 + hdrH
  UI.drawOptionToggleRow(ix, ry, iw, rowH, "Button Hover Highlights", "Smooth accent sweep on interactive controls", uiStore.animButtons == true, function()
    uiStore.animButtons = not uiStore.animButtons
  end, "Animate button hover sweeps and menu icon transitions.", ctx)

  ry = ry + rowH + gap
  UI.drawOptionToggleRow(ix, ry, iw, rowH, "Leaderboard Cascade", "Staggered row reveal on filter/tab change", uiStore.animLb == true, function()
    uiStore.animLb = not uiStore.animLb
    if uiStore.animLb then animState.lbReveal = 0 end
  end, "Stagger leaderboard row entrance animations when switching buckets.", ctx)

  ry = ry + rowH + gap
  UI.drawOptionToggleRow(ix, ry, iw, rowH, "Telemetry Drawer Glide", "Smooth expand/collapse for technical details", uiStore.animTel == true, function()
    uiStore.animTel = not uiStore.animTel
  end, "Animate [RUN TELEMETRY] window height expansion.", ctx)

  local y2 = y1 + c1H + gap
  local c2H = hdrH + (rowH * 2) + gap + 8
  ctx.drawOptCard(sx, y2, sw, c2H)
  ENGINE.pushFontStyle("small")
  ui.setCursor(vec2(sx + 10, y2 + 4)); ui.textColored("STARTUP BOOT SEQUENCE", t.cardTitle)
  ENGINE.popFontStyle()

  local r2 = y2 + hdrH
  local testW = 94
  UI.drawOptionToggleRow(ix, r2, iw - testW - 6, rowH, "Firmware Boot Sequence", "Play OEM splash on load", uiStore.animBoot == true, function()
    uiStore.animBoot = not uiStore.animBoot
  end, "Play the active firmware's startup animation when initializing the HUD.", ctx)
  if UI.isHovered(ix + iw - testW, r2, testW, rowH) then ctx.hoverHint = "Preview the active firmware's startup animation immediately." end
  if UI.drawBtn(vec2(ix + iw - testW, r2), vec2(testW, rowH), "Preview Boot", false, "small") then
    animState.previewBootStyle, animState.bootReturnPage, animState.bootTimer, animState.bootDur = nil, "options", 0, ENGINE.nextBootDuration()
  end

  r2 = r2 + rowH + gap
  UI.drawOptionToggleRow(ix, r2, iw, rowH, "Replay Boot on Re-Open", "Trigger startup sequence on Alt+L / !hud", uiStore.bootOnReopen == true, function()
    uiStore.bootOnReopen = not uiStore.bootOnReopen
  end, "Replay the firmware boot animation whenever toggling the HUD back on.", ctx)

  local curY = y2 + c2H + gap

  local barH = math.max(20, math.min(26, ctx.rowH - 2))
  local pvH = hdrH + (barH * 3) + 18
  ctx.drawOptCard(sx, curY, sw, pvH)
  if UI.isHovered(sx, curY, sw, pvH) then ctx.hoverHint = "Test leaderboard row cascade & button hover sweep animations live." end
  ENGINE.pushFontStyle("small")
  ui.setCursor(vec2(ix, curY + 4)); ui.textColored("CASCADE & HOVER RESPONSE", t.cardTitle)
  if UI.drawBtn(vec2(ix + iw - 108, curY + 3), vec2(108, 18), "Replay Cascade", false, "small") then
    animState.optCascadeT = 0
  end
  local dt = (ac.getDeltaT and ac.getDeltaT()) or 0.016
  animState.optCascadeT = math.min(1.0, (animState.optCascadeT or 1.0) + dt * 2.4)
  local barAreaY = curY + hdrH + 4
  local demoRows = {
    { pos = "01", drv = "CASCADE ROW 1", tm = "01:21.402" },
    { pos = "02", drv = "CASCADE ROW 2", tm = "+0.314s" },
    { pos = "03", drv = "CASCADE ROW 3", tm = "+0.892s" }
  }
  for b = 1, 3 do
    local p = uiStore.animLb and math.max(0, math.min(1, (animState.optCascadeT * 1.45) - (b - 1) * 0.16)) or 1.0
    local slide = math.floor((1.0 - p) * 34)
    local by = barAreaY + (b - 1) * (barH + 4)
    local rowW = iw - slide
    ui.drawRectFilled(vec2(ix + slide, by), vec2(ix + iw, by + barH), (b == 1) and t.accentSoft or t.btnBg, barRad)
    ui.drawRectFilled(vec2(ix + slide, by), vec2(ix + slide + 3, by + barH), (b == 1) and t.accent or t.btnBorder, 0)
    local ty = by + math.max(2, math.floor((barH - ctx.smallLineH) * 0.5))
    ui.setCursor(vec2(ix + slide + 10, ty)); ui.textColored(demoRows[b].pos .. "  " .. demoRows[b].drv, (b == 1) and t.titleText or t.textPrimary)
    local tw = ui.measureText(demoRows[b].tm).x
    if rowW > tw + 130 then
      ui.setCursor(vec2(ix + iw - tw - 10, ty)); ui.textColored(demoRows[b].tm, (b == 1) and t.gold or t.textMuted)
    end
  end
  ENGINE.popFontStyle()
  ctx.curY = curY + pvH + gap
end

function UI.drawOptionsSystemTab(ctx)
  local sx, sw, rowH, gap, t = ctx.sx, ctx.sw, ctx.rowH, ctx.gap, ctx.t
  local hdrH = ctx.cardHdrH
  local y1 = ctx.curY
  local c1H = hdrH + rowH + 8
  ctx.drawOptCard(sx, y1, sw, c1H)
  ENGINE.pushFontStyle("small")
  ui.setCursor(vec2(sx + 10, y1 + 4)); ui.textColored("DIAGNOSTICS & DEBUG", t.cardTitle)
  ENGINE.popFontStyle()

  local ix, iw = sx + 10, sw - 20
  UI.drawOptionToggleRow(ix, y1 + hdrH, iw, rowH, "3D Gate & Zone Markers", "Render start/finish boxes & checkpoints (!gates)", STATE.gates.debugDraw == true, function()
    STATE.gates.debugDraw = not STATE.gates.debugDraw
  end, "Developer 3D overlay showing start boxes, checkpoints, cut-exempt & no-collision zones.", ctx)

  local y2 = y1 + c1H + gap
  local confirmExtra = UI.confirmClearCache and (ctx.smallLineH + rowH + gap + 6) or 0
  local c2H = hdrH + (rowH * 2) + gap + confirmExtra + 8
  ctx.drawOptCard(sx, y2, sw, c2H)
  ENGINE.pushFontStyle("small")
  ui.setCursor(vec2(sx + 10, y2 + 4)); ui.textColored("WINDOW, DATA & CACHE", t.cardTitle)
  ENGINE.popFontStyle()

  local ry = y2 + hdrH
  local halfW = math.floor((iw - 6) / 2)
  if UI.isHovered(ix, ry, halfW, rowH) then ctx.hoverHint = "Snap HUD and Telemetry windows back to default coordinates and size." end
  if UI.drawBtn(vec2(ix, ry), vec2(halfW, rowH), "Reset Window Positions", false, "small") then
    STATE.winPos, STATE.winWidth, STATE.customWinH, TEL.winPos = vec2(30, 180), 520, 0, vec2(564, 180)
    uiStore.winX, uiStore.winY, uiStore.winW, uiStore.winH, uiStore.extraH = 30, 180, 520, 0, 0
    uiStore.telX, uiStore.telY = 564, 180
  end

  if UI.isHovered(ix + halfW + 6, ry, iw - halfW - 6, rowH) then ctx.hoverHint = "Request fresh leaderboard rankings and active route data from the server." end
  if UI.drawBtn(vec2(ix + halfW + 6, ry), vec2(iw - halfW - 6, rowH), "Resync Server Data (!lb)", false, "small") then
    NET.sendCmd("LB")
  end

  ry = ry + rowH + gap
  local clrW = 148
  local defW = iw - clrW - 6
  if UI.isHovered(ix, ry, defW, rowH) then ctx.hoverHint = "Restore default [RACE] 2.0 theme, 100% scale, fonts, and animation toggles." end
  if UI.drawBtn(vec2(ix, ry), vec2(defW, rowH), "Restore Default Visual Settings", false, "small") then
    uiStore.themeId, uiStore.fontId, uiStore.accentIdx = "flagship", "sans", 0
    uiStore.bgAlpha, uiStore.cornerRadius = 0.88, -1
    uiStore.uiScale, uiStore.timerSize = 1.0, "medium"
    uiStore.showLiveStrip, uiStore.autoSpectator = true, true
    uiStore.animBoot, uiStore.bootOnReopen = true, true
    uiStore.animButtons, uiStore.animLb, uiStore.animTel = true, true, true
    ENGINE.setThemeFxEnabled(true)
  end

  if UI.isHovered(ix + defW + 6, ry, clrW, rowH) then ctx.hoverHint = "Purge all local profile, car, leaderboard & spline caches and reload HUD." end
  if UI.drawBtn(vec2(ix + defW + 6, ry), vec2(clrW, rowH), "Clear All Cache...", UI.confirmClearCache, "small") then
    UI.confirmClearCache = not UI.confirmClearCache
  end

  if UI.confirmClearCache then
    ry = ry + rowH + gap
    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(ix, ry))
    ui.textColored("Are you sure? Wipes cached profiles, cars, leaderboards & calibration, then reloads HUD.", t.gapText)
    ENGINE.popFontStyle()
    ry = ry + ctx.smallLineH + 4
    local okW = math.floor((iw - 6) * 0.62)
    if UI.drawBtn(vec2(ix, ry), vec2(okW, rowH), "Confirm Wipe & Reload (!reload)", true, "small") then
      ENGINE.clearAllClientCacheAndReload()
    end
    if UI.drawBtn(vec2(ix + okW + 6, ry), vec2(iw - okW - 6, rowH), "Cancel", false, "small") then
      UI.confirmClearCache = false
    end
  end

  local curY = y2 + c2H + gap

  local c3H = hdrH + (ctx.smallLineH * 2) + 14
  ctx.drawOptCard(sx, curY, sw, c3H)
  ENGINE.pushFontStyle("small")
  ui.setCursor(vec2(sx + 10, curY + 4)); ui.textColored("SYSTEM STATUS & SHORTCUTS", t.cardTitle)
  ui.setCursor(vec2(sx + 10, curY + hdrH + 2))
  ui.textColored(string.format("Build: %s   |   Discipline: %s   |   Route: %s", HUD_VERSION, tostring(STATE.mode or "STAGE"), tostring(STATE.routeId or "default")), t.textPrimary)
  ui.setCursor(vec2(sx + 10, curY + hdrH + ctx.smallLineH + 6))
  ui.textColored("Toggle HUD: Alt + L  or  !hud   |   Switch Split Benchmark: Right-Click Timer Strip", t.textMuted)
  ENGINE.popFontStyle()
  ctx.curY = curY + c3H + gap
end

function UI.drawOptionsPage(winSize, viewTop, viewBot, viewH, btnH, smallBtnH, smallLineH, gap, t)
  local sx, sy, sw = STATE.winPos.x + 12, viewTop + 2, STATE.winWidth - 24
  local barRad = math.max(0, t.radius - 2)
  local tabH = math.max(26, math.min(34, math.floor(viewH * 0.078)))
  local footH = math.max(24, math.ceil(smallLineH) + 9)

  if UI.optionsTab ~= "motion" and UI.optionsTab ~= "system" then
    UI.optionsTab = "appearance"
  end
  local nextOptTab = UI.drawSegmentedTabBar(sx, sy, sw, tabH, {
    { id = "appearance", lbl = "APPEARANCE" },
    { id = "motion",     lbl = "MOTION" },
    { id = "system",     lbl = "SYSTEM" }
  }, UI.optionsTab, barRad, t)
  if nextOptTab then
    UI.optionsTab = nextOptTab
    UI.confirmClearCache = false
    STATE.scrollY = 0
  end

  local bodyTop = sy + tabH + 5
  local bodyBot = viewBot - footH - 4
  local bodyH = math.max(60, bodyBot - bodyTop)
  local minRowH = math.max(20, math.ceil(smallLineH) + 5)
  local rowH = math.max(minRowH, math.min(34, math.floor(bodyH * 0.068)))
  local effGap = math.max(4, math.min(10, math.floor(bodyH * 0.018)))

  local inOptView = UI.isHovered(STATE.winPos.x, bodyTop, winSize.x, bodyH)
  if inOptView and STATE.maxScrollY > 0 and ui.mouseWheel then
    local mw = ui.mouseWheel()
    local wy = (type(mw) == "number") and mw or (mw and mw.y or 0)
    if wy ~= 0 then
      STATE.scrollY = math.max(0, math.min(STATE.maxScrollY, STATE.scrollY - wy * 28))
    end
  end

  STATE.scrollY = math.max(0, math.min(STATE.maxScrollY, STATE.scrollY))
  local sbPad = (STATE.maxScrollY > 0) and 8 or 0
  ui.pushClipRect(vec2(STATE.winPos.x + 2, bodyTop), vec2(STATE.winPos.x + winSize.x - 2, bodyBot), true)

  local ctx = UI._ctx
  ctx.sx, ctx.sw, ctx.curY, ctx.mp = sx, sw - sbPad, bodyTop - STATE.scrollY, ui.mousePos()
  ctx.bodyBot = bodyBot
  ctx.rowH, ctx.smallBtnH, ctx.smallLineH, ctx.gap = rowH, smallBtnH, smallLineH, effGap
  ctx.t, ctx.barRad, ctx.hoverHint = t, barRad, nil
  ctx.cardHdrH = math.ceil(smallLineH) + 6
  ctx.drawOptCard = function(cx, cy, cw, ch)
    ui.drawRectFilled(vec2(cx, cy), vec2(cx + cw, cy + ch), t.cardBg, barRad)
    ui.drawRect(vec2(cx, cy), vec2(cx + cw, cy + ch), t.btnBorder, barRad, 1.0)
  end

  if UI.optionsTab == "motion" then
    UI.drawOptionsMotionTab(ctx)
  elseif UI.optionsTab == "system" then
    UI.drawOptionsSystemTab(ctx)
  else
    UI.drawOptionsAppearanceTab(ctx)
  end

  local totalOptH = (ctx.curY + STATE.scrollY) - bodyTop
  STATE.maxScrollY = math.max(0, totalOptH - bodyH)
  ui.popClipRect()

  local footY = viewBot - footH
  ui.drawRectFilled(vec2(sx, footY), vec2(sx + sw, footY + footH), t.cardBg, barRad)
  ui.drawRectFilled(vec2(sx, footY + 3), vec2(sx + 3, footY + footH - 3), t.accent, 0)

  ENGINE.pushFontStyle("main")
  local footLineH = ui.measureText("Ag").y
  ui.setCursor(vec2(sx + 10, footY + math.max(2, math.floor((footH - footLineH) * 0.5))))
  ui.textColored(ctx.hoverHint or "Hover any setting above for parameter details.", ctx.hoverHint and t.titleText or t.textMuted)
  ENGINE.popFontStyle()

  STATE.scrollY = animState.drawScrollbar("main", STATE.winPos.x + winSize.x - 7, bodyTop, bodyBot, STATE.scrollY, STATE.maxScrollY, totalOptH, t)
  UI.drawPageChrome(winSize, t)
end



UI._ctx = {}

function UI.drawHudHeader(ctx)
  local t, winSize, hdrH, smallLineH, frameDt = ctx.t, ctx.winSize, ctx.hdrH, ctx.smallLineH, ctx.frameDt
  local activeTitleTxt = (STATE.activePage == "applet")
    and ("[RACE] " .. string.upper(STATE.activeAppletTitle ~= "" and STATE.activeAppletTitle or "APP"))
    or (UI.PAGE_TITLES[STATE.activePage] or "[RACE] HUD")
  if ENGINE.pendingReload then
    activeTitleTxt = activeTitleTxt .. " [UPDATE QUEUED]"
  end
  ENGINE.pushFontStyle("title")
  local activeTitleM = ui.measureText(activeTitleTxt)
  ui.setCursor(vec2(STATE.winPos.x + 12, STATE.winPos.y + math.max(5, math.floor((hdrH - activeTitleM.y) * 0.5))))
  ui.textColored(activeTitleTxt, t.accent)
  ENGINE.popFontStyle()

  local verY = STATE.winPos.y + math.max(7, math.floor((hdrH - smallLineH) * 0.5))
  ui.setCursor(vec2(STATE.winPos.x + 20 + activeTitleM.x, verY))
  ENGINE.pushFontStyle("small")
  ui.textColored(HUD_VERSION, t.textMuted)
  if pfpState.isServerAdmin then
    local admX = STATE.winPos.x + 26 + activeTitleM.x + ui.measureText(HUD_VERSION).x
    local admW = ui.measureText("[ADM]").x
    local admHov = UI.isHovered(admX - 2, verY - 1, admW + 4, smallLineH + 2)
    ui.setCursor(vec2(admX, verY))
    ui.textColored("[ADM]", admHov and t.titleText or rgbm(t.accent.r, t.accent.g, t.accent.b, 0.85))
    if admHov and ui.mouseClicked(ui.MouseButton.Left) then
      if pfpState.toggleAdmin then pfpState.toggleAdmin() else ac.sendChatMessage("!debug") end
    end
    if STATE.gates.debugDraw then
      ui.setCursor(vec2(admX + admW + 6, verY))
      ui.textColored("[3D]", t.gainText)
    end
  end
  ENGINE.popFontStyle()

  local topBtnY = STATE.winPos.y + math.max(4, math.floor((hdrH - 20) * 0.5))
  local xClicked, xW = UI.drawBtn(vec2(STATE.winPos.x + winSize.x - 32, topBtnY), vec2(24, 20), "X", false, "small")
  if xClicked then STATE.hudVisible = false return true end
  local menuBtnPos, menuBtnSz = vec2(STATE.winPos.x + winSize.x - xW - 36, topBtnY), vec2(26, 20)

  local rightControlX = menuBtnPos.x
  if STATE.activePage ~= "hud" then
    local backLbl = (STATE.activePage == "menu") and "< HUD"
      or ((STATE.activePage == "applet") and "< APPS"
      or ((STATE.activePage == "firmware") and "< OPTIONS" or "< MENU"))
    ENGINE.pushFontStyle("small")
    local estBackW = math.max(48, math.ceil(ui.measureText(backLbl).x) + 16)
    ENGINE.popFontStyle()
    local backPos = vec2(menuBtnPos.x - estBackW - 4, topBtnY)
    local bClicked = UI.drawBtn(backPos, vec2(estBackW, 20), backLbl, false, "small")
    rightControlX = backPos.x
    if bClicked then
      if STATE.activePage == "menu" then UI.navigateToPage("hud")
      elseif STATE.activePage == "applet" then UI.navigateToPage("apps")
      elseif STATE.activePage == "firmware" then UI.navigateToPage("options")
      else UI.navigateToPage("menu") end
    end
  end

  ENGINE.pushFontStyle("small")
  local verEndX = STATE.winPos.x + 24 + activeTitleM.x + ui.measureText(HUD_VERSION).x + (pfpState.isServerAdmin and (ui.measureText("[ADM]").x + 6) or 0)
  local hintTxt = "(Open/Close HUD shortcut: Alt+L)"
  local hintX = rightControlX - ui.measureText(hintTxt).x - 8
  local headerLeftEnd = verEndX
  if ctx.tr and ctx.tr.header then
    ctx.tr.header(STATE.winPos, winSize, hdrH, verEndX, (hintX > verEndX + 90) and hintX or rightControlX, t)
    headerLeftEnd = verEndX + 84
  end
  if STATE.activePage == "hud" and hintX > headerLeftEnd + 8 then
    ui.setCursor(vec2(hintX, STATE.winPos.y + math.max(7, math.floor((hdrH - smallLineH) * 0.5))))
    ui.textColored(hintTxt, t.textMuted)
  end
  ENGINE.popFontStyle()

  local inMenuTree = (STATE.activePage ~= "hud")
  local optClicked = UI.drawBtn(menuBtnPos, menuBtnSz, "", inMenuTree, "small")
  local menuHov = UI.isHovered(menuBtnPos.x, menuBtnPos.y, menuBtnSz.x, menuBtnSz.y)
  local targetAnim = (menuHov or inMenuTree) and 1.0 or 0.0
  STATE.menuHoverAnim = uiStore.animButtons and (STATE.menuHoverAnim + (targetAnim - STATE.menuHoverAnim) * math.min(1, frameDt * 14)) or targetAnim

  local iconCol = (menuHov or inMenuTree) and t.titleText or t.textPrimary
  local lx1, fullW = menuBtnPos.x + 7, menuBtnSz.x - 14
  local lineScales = { 0.50 + 0.50 * STATE.menuHoverAnim, 0.75 + 0.25 * STATE.menuHoverAnim, 1.00 }
  for lineIdx = 1, 3 do
    local ly = menuBtnPos.y + 6 + (lineIdx - 1) * 4
    ui.drawLine(vec2(lx1, ly), vec2(lx1 + fullW * lineScales[lineIdx], ly), iconCol, 1.5)
  end
  if optClicked then UI.navigateToPage((STATE.activePage == "hud") and "menu" or "hud") end
  return false
end

function UI.drawFilterTabs(ctx)
  local tabX = ctx.padX
  local ovClicked, ovW, ovH = UI.drawBtn(vec2(tabX, ctx.curY), vec2(74, ctx.btnH), "Overall", STATE.activeTab == "overall")
  if ovClicked then STATE.activeTab = "overall"; STATE.carDropdownOpen = false; animState.lbReveal = 0 end
  tabX = tabX + ovW + ctx.gap

  local carClicked, carW = UI.drawBtn(vec2(tabX, ctx.curY), vec2(74, ctx.btnH), "By Car", STATE.activeTab == "car")
  if carClicked then STATE.activeTab = "car"; STATE.groupDropdownOpen = false; animState.lbReveal = 0 end
  tabX = tabX + carW + ctx.gap

  if UI.drawBtn(vec2(tabX, ctx.curY), vec2(150, ctx.btnH), STATE.standingFilter and "[x] Launch Start Only" or "[ ] Launch Start Only", STATE.standingFilter) then
    STATE.standingFilter = not STATE.standingFilter
    animState.lbReveal = 0
  end
  ctx.curY = ctx.curY + ovH + ctx.gap
end

function UI.drawStatusBar(ctx)
  local t, padX, contentW, btnH, gap = ctx.t, ctx.padX, ctx.contentW, ctx.btnH, ctx.gap
  local ddPos, ddSize = vec2(padX, ctx.curY), vec2(contentW, btnH)
  local selGrp = STATE.getCarGroupLabel(STATE.selectedCarId)
  ctx.ddPos, ctx.ddSize, ctx.selGrp = ddPos, ddSize, selGrp

  if not ctx.isByCar then
    local grpOrder = STATE.getGroupedCars()
    if #grpOrder > 1 then
      local dispGrp = (STATE.selectedGroup ~= "") and STATE.selectedGroup or "All Cars"
      local gClicked, _, gH = UI.drawBtn(ddPos, ddSize, "Group: " .. dispGrp .. (STATE.groupDropdownOpen and " [v]" or " [>]"), STATE.groupDropdownOpen)
      if gClicked then STATE.groupDropdownOpen = not STATE.groupDropdownOpen end
      ctx.curY = ctx.curY + gH + gap
    else
      STATE.groupDropdownOpen = false
    end
  else
    local cClicked, _, cH = UI.drawBtn(ddPos, ddSize, "Car: " .. selGrp .. "  >  " .. STATE.getCarLabel(STATE.selectedCarId) .. (STATE.carDropdownOpen and " [v]" or " [>]"), STATE.carDropdownOpen)
    if cClicked then
      STATE.carDropdownOpen = not STATE.carDropdownOpen
      if STATE.carDropdownOpen then STATE.hoveredGroup = selGrp end
    end
    ctx.curY = ctx.curY + cH + gap
  end

  local barH = math.max(20, math.ceil(ctx.smallLineH) + 6)
  local barTextY = ctx.curY + math.max(2, math.floor((barH - ctx.smallLineH) * 0.5))
  local barPos, barSize = vec2(padX, ctx.curY), vec2(contentW, barH)

  local function finishStatusBar()
    if NET.isDataLinkActive() then
      local rightOff = (ctx.tr == THEME_RENDERERS.sony) and 48 or 26
      UI.drawDataLinkIcon(barPos.x + barSize.x - rightOff, barPos.y, barSize.y, t)
    end
    ctx.curY = ctx.curY + barH + gap
  end

  if STATE.isSpectating() then
    local specDrv = STATE.getDriverName()
    local specTag = (specDrv ~= "") and (" (" .. specDrv .. ")") or ""
    ui.drawRectFilled(barPos, barPos + barSize, t.accentSoft, ctx.barRad)
    ui.drawRect(barPos, barPos + barSize, t.accent, ctx.barRad, 1.0)
    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(barPos.x + 8, barTextY))
    ui.textColored("SPECTATOR MODE" .. specTag .. " — VBOX BROADCAST ACTIVE (TIMING LOCKED)", t.accent)
    ENGINE.popFontStyle()
    finishStatusBar()
    return
  end

  if STATE.inNoColZone and not STATE.stageArmed and (STATE.holdTimer or 0) <= 0 and not telRec.desyncInvalid then
    ui.drawRectFilled(barPos, barPos + barSize, t.accentSoft, ctx.barRad)
    ui.drawRect(barPos, barPos + barSize, t.accent, ctx.barRad, 1.0)
    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(barPos.x + 8, barTextY))
    ui.textColored("[NO-COLLISION ZONE] CAR GHOSTED — SAFE TO PARK", t.accent)
    ENGINE.popFontStyle()
    finishStatusBar()
    return
  end

  local nowT = STATE.timer or 0
  local freezeLeft = math.max(0, (TEL.rules.pitFreezeUntil or 0) - nowT)
  local afkLeft = ((TEL.rules.afkTimer or 0) >= 4.0) and math.max(1, math.ceil(12.0 - TEL.rules.afkTimer)) or 0
  local hasRuleAlert = freezeLeft > 0 or afkLeft > 0 or ((TEL.rules.warnUntil or 0) > nowT and TEL.rules.warnBanner)
  if hasRuleAlert then
    local pulse = 0.72 + 0.28 * math.abs(math.sin(nowT * 7.0))
    ui.drawRectFilled(barPos, barPos + barSize, rgbm(t.desyncBg.r, t.desyncBg.g, t.desyncBg.b, pulse), ctx.barRad)
    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(barPos.x + 8, barTextY))
    local alertTxt = (freezeLeft > 0) and string.format("[LOCKED] PIT FREEZE: %.1fs REMAINING", freezeLeft)
      or ((afkLeft > 0) and string.format("[!] MOVE WITHIN %ds OR BE DISQUALIFIED TO PITS!", afkLeft)
      or tostring(TEL.rules.warnBanner))
    ui.textColored(alertTxt, rgbm(1, 0.96, 0.96, 1))
    ENGINE.popFontStyle()
    finishStatusBar()
    return
  end

  if ctx.tr and ctx.tr.launchBar then
    ctx.tr.launchBar(barPos, barSize, ctx.smallLineH, t)
    finishStatusBar()
    return
  end

  local lb = STATE.getLaunchBarState()
  ui.drawRectFilled(barPos, barPos + barSize, t.cardBg, ctx.barRad)
  ENGINE.pushFontStyle("small")
  if lb.isAlert then
    ui.drawRectFilled(barPos, barPos + barSize, t.desyncBg, ctx.barRad)
    ui.setCursor(vec2(barPos.x + 8, barTextY))
    ui.textColored(lb.text, rgbm(1, 0.95, 0.95, 1))
  elseif lb.isArmed then
    ui.drawRectFilled(barPos, barPos + barSize, lb.confirmed and t.armedBg or t.syncingBg, ctx.barRad)
    ui.setCursor(vec2(barPos.x + 8, barTextY))
    ui.textColored(lb.text, rgbm(0.95, 1, 0.96, 1))
  elseif lb.isArming then
    ui.drawRectFilled(barPos, barPos + vec2(barSize.x * lb.progress, barSize.y), t.syncingBg, ctx.barRad)
    ui.setCursor(vec2(barPos.x + 8, barTextY))
    ui.textColored(lb.text, rgbm(1, 0.96, 0.88, 1))
  else
    ui.setCursor(vec2(barPos.x + 8, barTextY))
    ui.textColored(lb.text, lb.isReady and t.accent or t.textMuted)
  end
  ENGINE.popFontStyle()
  finishStatusBar()
end

function UI.drawTimerStrip(ctx)
  local curRt = STATE.gates.routes and STATE.gates.routes[STATE.routeId or "default"] or nil
  local rtMode = curRt and curRt.routeMode or "DEFAULT"
  local isDragActive = (STATE.mode == "DRAG") or (rtMode == "DRAG") or (string.find(string.lower(STATE.routeId or ""), "drag", 1, true) ~= nil) or (APPS.drag.phase ~= "idle")
  local isDriftActive = (STATE.mode == "DRIFT") or (rtMode == "DRIFT") or (string.find(string.lower(STATE.routeId or ""), "drift", 1, true) ~= nil)
  if not uiStore.showLiveStrip or (STATE.mode == "FREEROAM" and not isDragActive and not isDriftActive) then return end
  local t, padX, contentW, tSizeMode, gap = ctx.t, ctx.padX, ctx.contentW, ctx.tSizeMode, ctx.gap
  if isDragActive then
    local gH = APPS.drag.drawGantryStrip(padX, ctx.curY, contentW, t)
    ctx.curY = ctx.curY + gH + gap
    return
  end
  if isDriftActive then
    local dH = TEL.drift.drawDriftStrip(padX, ctx.curY, contentW, t)
    ctx.curY = ctx.curY + dH + gap
    return
  end
  local strat = STATE.resolveSplitStrategy()
  local _, refTag = STATE.getLiveBenchmark(nil, nil)

  local function handleTimerStripClickAndHint(x0, y0, w, h)
    if UI.isHovered(x0, y0, w, h) then
      if ui.setTooltip and not UI.splitRefMenu.open then
        ui.setTooltip(refTag .. " — Right-click to switch")
      end
      if ui.mouseClicked(ui.MouseButton.Right) then
        UI.openSplitRefMenu("hud")
      end
    end
  end

  local isSpec = STATE.isSpectating()
  local specCoverMsg = isSpec and "SPECTATOR MODE - TIMING LOCKED (VBOX ACTIVE)" or nil

  if ctx.tr and ctx.tr.timerStrip then
    local sH = ctx.tr.timerStrip(vec2(padX, ctx.curY), contentW, tSizeMode, t)
    handleTimerStripClickAndHint(padX, ctx.curY, contentW, sH)
    if strat.count > 0 and (isSpec or not strat.isCalibrated) then
      local calH = math.max(22, math.ceil(ctx.smallLineH) + 8)
      telRec.drawCalibrationStrip(padX + 4, ctx.curY + sH - calH - 3, contentW - 8, calH, t, specCoverMsg)
    end
    ctx.curY = ctx.curY + sH + gap
    return
  end

  local mLbl = ENGINE.getModeLabels()
  local liveMs = telRec.desyncInvalid and 0 or (telRec.active and (telRec.runElapsed * 1000) or STATE.lastRunTimeMs)
  local stateLbl = telRec.desyncInvalid and "INVALID" or (telRec.active and "LIVE" or (telRec.finishedRun and "FINISHED" or "READY"))
  local stateCol = telRec.desyncInvalid and rgbm(1.0, 0.24, 0.24, 1.0) or (telRec.active and t.gainText or (telRec.finishedRun and t.gold or t.textMuted))
  local timeStr = STATE.formatLiveTimer(liveMs)

  local timerRole = (tSizeMode == "large") and "huge" or ((tSizeMode == "medium") and "title" or "small")
  ENGINE.pushFontStyle(timerRole)
  local timerTextH = ui.measureText(timeStr).y
  local defTimerW = ui.measureText(tSizeMode == "small" and (mLbl.timerTitle .. ": " .. timeStr) or timeStr).x
  ENGINE.popFontStyle()

  ENGINE.pushFontStyle("small")
  local lblSize = ui.measureText(mLbl.timerTitle)
  local badgeW = ui.measureText("[" .. stateLbl .. "]").x
  local splitLineH = lblSize.y
  ENGINE.popFontStyle()

  local secTopOff = math.ceil(timerTextH) + 8
  local _, _, bH = STATE.getSplitGridLayout(strat.count, math.max(24, math.ceil(splitLineH * 2) + 6))
  local stripH = secTopOff + ((bH > 0) and (bH + 6) or 0)
  local stPos, stSize = vec2(padX, ctx.curY), vec2(contentW, stripH)
  ui.drawRectFilled(stPos, stPos + stSize, t.cardBg, ctx.barRad)

  if tSizeMode == "large" then
    ui.setCursor(stPos + vec2(8, 3))
    ENGINE.pushFontStyle("huge"); ui.textColored(timeStr, stateCol); ENGINE.popFontStyle()
  elseif tSizeMode == "medium" then
    ui.setCursor(vec2(stPos.x + 8, stPos.y + 4 + math.max(0, math.floor((timerTextH - splitLineH) * 0.5))))
    ENGINE.pushFontStyle("small"); ui.textColored(mLbl.timerTitle, t.textMuted); ENGINE.popFontStyle()
    ui.setCursor(vec2(stPos.x + 14 + lblSize.x, stPos.y + 4))
    ENGINE.pushFontStyle("title"); ui.textColored(timeStr, stateCol); ENGINE.popFontStyle()
  else
    ui.setCursor(stPos + vec2(8, 4))
    ENGINE.pushFontStyle("small"); ui.textColored(mLbl.timerTitle .. ": " .. timeStr, stateCol); ENGINE.popFontStyle()
  end

  local badgeY = stPos.y + 4 + math.max(0, math.floor((timerTextH - splitLineH) * 0.5))
  local defStartX = (tSizeMode == "medium") and (stPos.x + 20 + lblSize.x + defTimerW) or (stPos.x + 14 + defTimerW)
  telRec.drawLiveCutPenalty(defStartX, badgeY, stPos.x + stSize.x - badgeW - 14)
  ui.setCursor(vec2(stPos.x + stSize.x - badgeW - 10, badgeY))
  ENGINE.pushFontStyle("small"); ui.textColored("[" .. stateLbl .. "]", stateCol); ENGINE.popFontStyle()

  if strat.count > 0 then
    local bY = stPos.y + secTopOff
    if isSpec or not strat.isCalibrated then
      telRec.drawCalibrationStrip(stPos.x + 8, bY, stSize.x - 16, bH, t, specCoverMsg)
    else
      ENGINE.pushFontStyle("small")
      UI.drawSectorGridCells(stPos.x + 8, bY, stSize.x - 16, bH, splitLineH, t, {
        prefix = "S", radius = math.max(0, t.radius - 3), showBorder = false, lblHitCol = t.textMain
      })
      ENGINE.popFontStyle()
    end
  end
  handleTimerStripClickAndHint(stPos.x, stPos.y, stSize.x, stripH)
  ctx.curY = ctx.curY + stripH + gap
end


function UI.drawLeaderboardCardRow(rX, rY, rW, cardH, row, idx, firstMs, maxGapMs, key, inListView, anyDropdownOpen, myNameLow, barRad, t)
  local isMe = (string.lower(row.driver or "") == myNameLow)
  local hov = (not anyDropdownOpen) and inListView and UI.isHovered(rX, rY, rW, cardH)
  local rkCol = (idx == 1) and t.gold or ((idx == 2) and t.silver or ((idx == 3) and t.bronze or t.rankRest))
  local bgCol = hov and t.rowHover or (isMe and t.accentSoft or ((idx % 2 == 0) and t.cardBg or t.rowAlt))

  ui.drawRectFilled(vec2(rX, rY), vec2(rX + rW, rY + cardH), bgCol, barRad)
  if isMe or hov or idx <= 3 then
    ui.drawRect(vec2(rX, rY), vec2(rX + rW, rY + cardH), hov and t.accent or (isMe and t.accent or rgbm(rkCol.r, rkCol.g, rkCol.b, 0.42)), barRad, 1.0)
  end
  ui.drawRectFilled(vec2(rX, rY + 2), vec2(rX + 3, rY + cardH - 2), isMe and t.accent or rkCol, 0)

  local trueRank = row.rankNum or idx
  if hov and ui.mouseClicked(ui.MouseButton.Left) then
    local reqKey = key .. "|" .. tostring(trueRank)
    if not TEL.winOpen then
      TEL.winPos = vec2(STATE.winPos.x + STATE.winWidth + 12, STATE.winPos.y)
      TEL.winOpen = true
    end
    if reqKey ~= NET.lastStatKey then
      TEL.detailsOpen = false
      TEL.pendingDebriefHead, TEL.pendingDebriefSub = nil, nil
      TEL.selectedRunStat = NET.makePlaceholderStat(row, trueRank, firstMs, "Loading telemetry...")
      NET.lastStatKey = reqKey
      NET.pendingInspectMeta = { row = row, rank = trueRank, firstMs = firstMs, standing = STATE.standingFilter }
      NET.queuedStatReq = nil
      pfpState.queueCmd("!stat|" .. reqKey .. "|" .. (STATE.routeId or "default"), true)
    end
  end

  local posW, penW, timeW = 30, 68, 86
  local posX = rX + 6
  local timeX = rX + rW - timeW - 6
  local penX = timeX - penW - 6
  local drvX = posX + posW + 6
  local drvMaxW = math.max(60, penX - drvX - 6)

  -- POS Badge
  local dispRk = row.rankNum or idx
  local dispRkCol = (dispRk == 1) and t.gold or ((dispRk == 2) and t.silver or ((dispRk == 3) and t.bronze or t.rankRest))
  ui.drawRectFilled(vec2(posX, rY + 4), vec2(posX + posW, rY + cardH - 4), t.btnBg, math.max(1, barRad - 1))
  ENGINE.pushFontStyle("main")
  local rkTxt = (dispRk >= 100) and tostring(dispRk) or string.format("%02d", dispRk)
  ui.setCursor(vec2(posX + math.max(2, math.floor((posW - ui.measureText(rkTxt).x) * 0.5)), rY + math.max(2, math.floor((cardH - ui.measureText("Ag").y) * 0.5))))
  ui.textColored(rkTxt, dispRkCol)

  -- DRIVER (Top) + CAR (Bottom)
  local dDisp = row.driver or "Driver"
  while #dDisp > 4 and ui.measureText(dDisp).x > drvMaxW do dDisp = string.sub(dDisp, 1, #dDisp - 3) .. ".." end
  ui.setCursor(vec2(drvX, rY + 3))
  ui.textColored(dDisp, isMe and t.accent or ((idx <= 3) and t.titleText or t.textPrimary))
  ENGINE.popFontStyle()

  ENGINE.pushFontStyle("small")
  local cDisp = row.car or ""
  while #cDisp > 4 and ui.measureText(cDisp).x > drvMaxW do cDisp = string.sub(cDisp, 1, #cDisp - 3) .. ".." end
  ui.setCursor(vec2(drvX, rY + math.floor(cardH * 0.54)))
  ui.textColored(cDisp, t.textMuted)

  -- Permanent PEN Column
  local penMs = math.floor(row.penMs or 0)
  local penY = rY + math.max(3, math.floor((cardH - 16) * 0.5))
  if penMs > 0 then
    local pTxt = string.format("+%.2fs", penMs / 1000.0)
    ui.drawRectFilled(vec2(penX, penY), vec2(penX + penW, penY + 16), rgbm(0.45, 0.12, 0.14, 0.90), 2)
    ui.setCursor(vec2(penX + math.max(2, math.floor((penW - ui.measureText(pTxt).x) * 0.5)), penY + 1))
    ui.textColored(pTxt, rgbm(1.0, 0.42, 0.42, 1.0))
  else
    local cleanTxt = "CLEAN"
    ui.setCursor(vec2(penX + math.max(2, math.floor((penW - ui.measureText(cleanTxt).x) * 0.5)), penY + 1))
    ui.textColored(cleanTxt, rgbm(t.textMuted.r, t.textMuted.g, t.textMuted.b, 0.55))
  end
  ENGINE.popFontStyle()

  -- TIME / DRIFT PTS (Top) + GAP & Proportional Pace Bar (Bottom)
  local isDriftBoard = (STATE.scoring == "POINTS_DESC") or (STATE.mode == "DRIFT")
  local rawNum = tonumber(row.time)
  ENGINE.pushFontStyle("main")
  local tTxt = (isDriftBoard and rawNum) and (tostring(math.floor(rawNum + 0.5)) .. " PTS") or (row.time or "--:--.---")
  ui.setCursor(vec2(timeX + math.max(0, timeW - ui.measureText(tTxt).x), rY + 3))
  ui.textColored(tTxt, rkCol)
  ENGINE.popFontStyle()

  ENGINE.pushFontStyle("small")
  local rMs = isDriftBoard and rawNum or STATE.parseLapTimeMs(row.time)
  local gapMs = (idx > 1 and firstMs and rMs) and (isDriftBoard and math.max(0, firstMs - rMs) or math.max(0, rMs - firstMs)) or 0
  local gTxt = (idx == 1) and "LEADER" or (isDriftBoard and string.format("-%d PTS", math.floor(gapMs + 0.5)) or STATE.formatGapMs(gapMs))
  local gY = rY + math.floor(cardH * 0.54)
  if idx > 1 and maxGapMs > 0 and gapMs > 0 then
    local frac = math.max(0.06, math.min(1.0, gapMs / maxGapMs))
    local bW = math.floor(timeW * frac)
    ui.drawRectFilled(vec2(timeX + timeW - bW, gY + 1), vec2(timeX + timeW, gY + 12), rgbm(t.gapText.r, t.gapText.g, t.gapText.b, 0.18), 1)
  end
  ui.setCursor(vec2(timeX + math.max(0, timeW - ui.measureText(gTxt).x), gY))
  ui.textColored(gTxt, (idx == 1) and t.gainText or t.gapText)
  ENGINE.popFontStyle()
end
function UI.drawLeaderboardRows(ctx)
  local t, winSize, viewTop, viewBot, viewH = ctx.t, ctx.winSize, ctx.viewTop, ctx.viewBot, ctx.viewH
  local padX, contentW, currentList, key = ctx.padX, ctx.contentW, ctx.currentList, ctx.key
  local hudMaxScroll, anyDropdownOpen, outerSbPad = ctx.hudMaxScroll, ctx.anyDropdownOpen, ctx.outerSbPad

  local cardH = math.max(32, ctx.rowH + 10)
  local rowStep = cardH + 3
  local divH = (#currentList > 3) and 14 or 0
  local hdrStripH = 18
  local myRankInfo = STATE.myRankByBucket[key]
  local hasPinnedFooter = (myRankInfo and myRankInfo.myRank and myRankInfo.myRank > #currentList and myRankInfo.rows and #myRankInfo.rows > 0) and true or false
  local footerH = hasPinnedFooter and (cardH + 22) or 0

  local myNameLow = string.lower(ac.getDriverName(0) or "")
  local myTopIdx = nil
  for i, r in ipairs(currentList) do
    if string.lower(r.driver or "") == myNameLow then myTopIdx = i break end
  end
  local myActualRank = myTopIdx or (myRankInfo and myRankInfo.myRank) or nil
  local hasMyOutsideTop = (not myTopIdx) and (myRankInfo ~= nil and (myRankInfo.myRank or 0) > #currentList and myRankInfo.rows and #myRankInfo.rows > 0)

  -- Compact Search + [Jump to My Time] Navigation Bar
  local navH = 22
  local nX, nY, nW = padX, ctx.curY, contentW
  local jumpW = myActualRank and 86 or 0
  local findBtnW = 54
  local clrBtnW = ((STATE.lbSearch.draft or "") ~= "" or (STATE.lbSearch.activeQuery or "") ~= "" or STATE.lbSearch.showMyContext) and 22 or 0
  local inpW = math.max(110, nW - jumpW - findBtnW - clrBtnW - ((jumpW > 0) and 8 or 4) - ((clrBtnW > 0) and 4 or 0))

  ENGINE.pushFontStyle("small")
  ui.setCursor(vec2(nX, nY))
  local qTyped = ui.inputText("##lbSearchInp", STATE.lbSearch.draft or "", ui.InputTextFlags.None, vec2(inpW, navH))
  if qTyped ~= nil then
    STATE.lbSearch.draft = string.sub(string.gsub(qTyped, "[|;\r\n%c]", ""), 1, 20)
    if STATE.lbSearch.draft == "" then
      STATE.lbSearch.activeQuery = ""
      STATE.lbSearch.rows = {}
    end
  end
  if (STATE.lbSearch.draft or "") == "" then
    ui.setCursor(vec2(nX + 6, nY + 4))
    ui.textColored("Find driver or PID...", t.textMuted)
  end

  local bx = nX + inpW + 4
  if UI.drawBtn(vec2(bx, nY), vec2(findBtnW, navH), STATE.lbSearch.inFlight and "..." or "Find", (STATE.lbSearch.activeQuery or "") ~= "", "small") then
    local qClean = string.gsub(STATE.lbSearch.draft or "", "^%s*(.-)%s*$", "%1")
    if #qClean >= 2 and not STATE.lbSearch.inFlight then
      NET.requestLeaderboardSearch(key, qClean)
    end
  end
  bx = bx + findBtnW + 4

  if clrBtnW > 0 then
    if UI.drawBtn(vec2(bx, nY), vec2(clrBtnW, navH), "X", false, "small") then
      STATE.lbSearch.draft = ""
      STATE.lbSearch.activeQuery = ""
      STATE.lbSearch.rows = {}
      STATE.lbSearch.showMyContext = false
    end
    bx = bx + clrBtnW + 4
  end

  if myActualRank then
    local jLbl = STATE.lbSearch.showMyContext and "Top 10" or string.format("My #%d", myActualRank)
    if UI.drawBtn(vec2(nX + nW - jumpW, nY), vec2(jumpW, navH), jLbl, STATE.lbSearch.showMyContext, "small") then
      STATE.lbSearch.draft = ""
      STATE.lbSearch.activeQuery = ""
      STATE.lbSearch.rows = {}
      if myTopIdx then
        local targetScroll = math.max(0, (myTopIdx - 1) * rowStep + ((myTopIdx > 3) and divH or 0) - rowStep)
        STATE.scrollY = math.min(STATE.maxScrollY, targetScroll)
      elseif hasMyOutsideTop then
        STATE.lbSearch.showMyContext = not STATE.lbSearch.showMyContext
        STATE.scrollY = 0
      end
    end
  end
  ENGINE.popFontStyle()

  -- Resolve Active Display Rows (Search Results vs My Neighborhood vs Top N)
  local displayList = currentList
  local isFilteredView = false
  local draftLow = string.lower(string.gsub(STATE.lbSearch.draft or "", "^%s*(.-)%s*$", "%1"))
  if STATE.lbSearch.showMyContext and hasMyOutsideTop then
    displayList = myRankInfo.rows
    isFilteredView = true
    footerH = 0
  elseif (STATE.lbSearch.activeQuery or "") ~= "" and STATE.lbSearch.bucket == key then
    displayList = STATE.lbSearch.rows or {}
    isFilteredView = true
    footerH = 0
  elseif #draftLow >= 2 then
    local localMatches = {}
    for i, r in ipairs(currentList) do
      if string.find(string.lower(r.driver or ""), draftLow, 1, true) or string.lower(r.pid or "") == draftLow then
        local copy = {}
        for k, v in pairs(r) do copy[k] = v end
        copy.rankNum = r.rankNum or i
        table.insert(localMatches, copy)
      end
    end
    if myRankInfo and myRankInfo.rows then
      for _, r in ipairs(myRankInfo.rows) do
        if string.find(string.lower(r.driver or ""), draftLow, 1, true) or string.lower(r.pid or "") == draftLow then
          table.insert(localMatches, r)
        end
      end
    end
    displayList = localMatches
    isFilteredView = true
    footerH = 0
  end
  if isFilteredView then divH = 0 end

  -- Sticky Broadcast Column Header Strip
  local hX, hY, hW = padX, nY + navH + 4, contentW
  ui.drawRectFilled(vec2(hX, hY), vec2(hX + hW, hY + hdrStripH), t.cardBg, ctx.barRad)
  ui.drawLine(vec2(hX, hY + hdrStripH), vec2(hX + hW, hY + hdrStripH), t.winBorder, 1.0)
  ENGINE.pushFontStyle("small")
  local posW, penW, timeW = 30, 68, 86
  local timeX = hX + hW - timeW - 10
  local penX = timeX - penW - 6
  local drvX = hX + 6 + posW + 6
  ui.setCursor(vec2(hX + 8, hY + 2)); ui.textColored("POS", t.textMuted)
  ui.setCursor(vec2(drvX, hY + 2)); ui.textColored(isFilteredView and string.format("MATCHES (%d)", #displayList) or "DRIVER / CAR", t.textMuted)
  ui.setCursor(vec2(penX + math.floor((penW - ui.measureText("PEN").x) * 0.5), hY + 2)); ui.textColored("PEN", t.textMuted)
  ui.setCursor(vec2(timeX + timeW - ui.measureText("TIME / GAP").x, hY + 2)); ui.textColored("TIME / GAP", t.textMuted)
  ENGINE.popFontStyle()

  local listTop = hY + hdrStripH + 4
  local minListH = math.max(rowStep * 2, 70)
  local listViewH = math.max(minListH, viewBot - listTop - footerH)
  local totalRowsH = math.max(1, #displayList) * rowStep + divH
  STATE.maxScrollY = math.max(0, totalRowsH - listViewH)
  local inListView = UI.isHovered(STATE.winPos.x, math.max(viewTop, listTop), winSize.x, math.max(1, math.min(viewBot - footerH, listTop + listViewH) - math.max(viewTop, listTop)))

  if not anyDropdownOpen and ctx.inHudBody and ui.mouseWheel then
    local mw = ui.mouseWheel()
    local wy = (type(mw) == "number") and mw or (mw and mw.y or 0)
    if wy ~= 0 then
      local canInnerScroll = inListView and STATE.maxScrollY > 0 and ((wy < 0 and STATE.scrollY < STATE.maxScrollY) or (wy > 0 and STATE.scrollY > 0))
      if canInnerScroll and (hudMaxScroll <= 0 or animState.hudScrollY >= hudMaxScroll - 1) then
        STATE.scrollY = math.max(0, math.min(STATE.maxScrollY, STATE.scrollY - wy * 34))
      elseif hudMaxScroll > 0 then
        animState.hudScrollY = math.max(0, math.min(hudMaxScroll, animState.hudScrollY - wy * 34))
      elseif inListView and STATE.maxScrollY > 0 then
        STATE.scrollY = math.max(0, math.min(STATE.maxScrollY, STATE.scrollY - wy * 34))
      end
    end
  end
  STATE.scrollY = math.max(0, math.min(STATE.maxScrollY, STATE.scrollY))

  local listW = contentW - ((STATE.maxScrollY > 0) and 8 or 0)
  local innerClipTop = math.max(viewTop, listTop)
  local innerClipBot = math.max(innerClipTop + 1, viewBot - footerH)
  ui.pushClipRect(vec2(STATE.winPos.x + 2, innerClipTop), vec2(STATE.winPos.x + winSize.x - 2 - outerSbPad, innerClipBot), true)

  if #displayList == 0 then
    ui.setCursor(vec2(padX, listTop + 4))
    ENGINE.pushFontStyle("main")
    if STATE.lbSearch.inFlight then
      ui.textColored("Searching server leaderboard" .. string.rep(".", (math.floor(STATE.timer * 3) % 3) + 1), t.accent)
    elseif isFilteredView then
      ui.textColored("No matching drivers found — click [Find] to query full server ranks.", t.textMuted)
    elseif not STATE.lbReceived then
      ui.textColored("Syncing leaderboards from server" .. string.rep(".", (math.floor(STATE.timer * 3) % 3) + 1), t.accent)
    else
      ui.textColored("No clean times recorded yet for this filter.", t.textMuted)
    end
    ENGINE.popFontStyle()
  else
    local firstMs = (#currentList > 0) and STATE.parseLapTimeMs(currentList[1].time) or STATE.parseLapTimeMs(displayList[1].time)
    local lastMs = STATE.parseLapTimeMs(displayList[#displayList].time)
    local maxGapMs = (firstMs and lastMs and lastMs > firstMs) and (lastMs - firstMs) or 1000
    for i, row in ipairs(displayList) do
      local extraDiv = (i > 3 and divH > 0) and divH or 0
      local y = listTop - STATE.scrollY + (i - 1) * rowStep + extraDiv
      if i == 4 and divH > 0 then
        local dy = y - divH + 6
        ui.drawLine(vec2(padX, dy), vec2(padX + listW, dy), t.winBorder, 1.0)
        ENGINE.pushFontStyle("small")
        local fLbl = "FIELD"
        local fW = ui.measureText(fLbl).x + 10
        local fMid = padX + math.floor((listW - fW) * 0.5)
        ui.drawRectFilled(vec2(fMid, dy - 6), vec2(fMid + fW, dy + 6), t.winBg, 2)
        ui.setCursor(vec2(fMid + 5, dy - 6)); ui.textColored(fLbl, t.textMuted)
        ENGINE.popFontStyle()
      end
      local rowP = (not isFilteredView and uiStore.animLb) and math.max(0, math.min(1, (animState.lbReveal * 1.4) - (i - 1) * 0.06)) or 1.0
      local slideX = math.floor((1.0 - rowP) * 14)
      UI.drawLeaderboardCardRow(padX + slideX, y, listW, cardH, row, row.rankNum or i, firstMs, maxGapMs, key, inListView, anyDropdownOpen, myNameLow, ctx.barRad, t)
    end
  end
  ui.popClipRect()

  if hasPinnedFooter then
    local fY = viewBot - footerH + 3
    ui.drawLine(vec2(padX, fY), vec2(padX + contentW, fY), t.accent, 1.2)
    ENGINE.pushFontStyle("small")
    ui.setCursor(vec2(padX, fY + 2))
    ui.textColored(string.format("YOUR POSITION: #%d OF %d", myRankInfo.myRank, myRankInfo.totalDrivers), t.accent)
    ENGINE.popFontStyle()
    local myRowObj = myRankInfo.rows[1]
    for _, r in ipairs(myRankInfo.rows) do if r.rankNum == myRankInfo.myRank then myRowObj = r break end end
    local firstMs = (#currentList > 0) and STATE.parseLapTimeMs(currentList[1].time) or nil
    UI.drawLeaderboardCardRow(padX, fY + 17, contentW, cardH, myRowObj, myRankInfo.myRank, firstMs, 5000, key, true, anyDropdownOpen, myNameLow, ctx.barRad, t)
  end

  local unshiftedListTop = listTop + (animState.hudScrollY or 0)
  STATE.lastAutoBodyH = (unshiftedListTop - STATE.winPos.y) + totalRowsH + footerH + 12
  local totalHudContentH = (unshiftedListTop + minListH + footerH + 8) - viewTop
  animState.hudMaxScroll = math.max(0, totalHudContentH - viewH)

  if STATE.maxScrollY > 0 and innerClipBot > innerClipTop + 12 then
    STATE.scrollY = animState.drawScrollbar("main", STATE.winPos.x + winSize.x - 7 - outerSbPad, innerClipTop, innerClipBot, STATE.scrollY, STATE.maxScrollY, totalRowsH, t)
  end
  ctx.totalHudContentH = totalHudContentH
end


function UI.drawDropdownMenus(ctx)
  local t, btnH, barRad = ctx.t, ctx.btnH, ctx.barRad
  local ddPos, ddSize, isByCar, selGrp = ctx.ddPos, ctx.ddSize, ctx.isByCar, ctx.selGrp

  if not isByCar and STATE.groupDropdownOpen and #STATE.carOrder > 0 then
    local grpOrder = STATE.getGroupedCars()
    local mPos, mSize = vec2(ddPos.x, ddPos.y + ddSize.y + 2), vec2(ddSize.x, #grpOrder * btnH + 4)
    ui.drawRectFilled(mPos, mPos + mSize, t.dropBg, barRad)
    ui.drawRect(mPos, mPos + mSize, t.dropBorder, barRad, 1.2)
    for idx, grp in ipairs(grpOrder) do
      if UI.drawBtn(vec2(mPos.x + 2, mPos.y + 2 + (idx - 1) * btnH), vec2(mSize.x - 4, btnH - 2), grp, STATE.selectedGroup == grp) then
        STATE.selectedGroup = grp; STATE.groupDropdownOpen = false; STATE.scrollY = 0
      end
    end
  end

  if isByCar and STATE.carDropdownOpen and #STATE.carOrder > 0 then
    local grpOrder, byGrp = STATE.getGroupedCars()
    if STATE.hoveredGroup == "" or not byGrp[STATE.hoveredGroup] then
      STATE.hoveredGroup = byGrp[selGrp] and selGrp or (grpOrder[1] or "")
    end
    local gW = math.max(150, math.floor(ddSize.x * 0.38))
    local gPos, gSize = vec2(ddPos.x, ddPos.y + ddSize.y + 2), vec2(gW, #grpOrder * btnH + 4)
    ui.drawRectFilled(gPos, gPos + gSize, t.dropBg, barRad)
    ui.drawRect(gPos, gPos + gSize, t.dropBorder, barRad, 1.2)
    for idx, grp in ipairs(grpOrder) do
      local bPos, bSz = vec2(gPos.x + 2, gPos.y + 2 + (idx - 1) * btnH), vec2(gSize.x - 4, btnH - 2)
      if UI.isHovered(bPos.x, bPos.y, bSz.x, bSz.y) then STATE.hoveredGroup = grp end
      if UI.drawBtn(bPos, bSz, grp .. "  >", STATE.hoveredGroup == grp) then STATE.hoveredGroup = grp end
    end

    local subCars = byGrp[STATE.hoveredGroup] or {}
    if #subCars > 0 then
      local cPos, cSize = vec2(gPos.x + gW + 4, gPos.y), vec2(ddSize.x - gW - 4, #subCars * btnH + 4)
      ui.drawRectFilled(cPos, cPos + cSize, t.dropBg, barRad)
      ui.drawRect(cPos, cPos + cSize, t.dropBorder, barRad, 1.2)
      for idx, cid in ipairs(subCars) do
        if UI.drawBtn(vec2(cPos.x + 2, cPos.y + 2 + (idx - 1) * btnH), vec2(cSize.x - 4, btnH - 2), STATE.getCarLabel(cid), STATE.selectedCarId == cid) then
          STATE.selectedCarId = cid; STATE.carDropdownOpen = false; STATE.scrollY = 0
        end
      end
    end
  end

  if ctx.anyDropdownOpen and ui.mouseClicked(ui.MouseButton.Left) and not UI.isHovered(ddPos.x, ddPos.y, ddSize.x, ddSize.y) then
    local inMenu = false
    if not isByCar and STATE.groupDropdownOpen then
      inMenu = UI.isHovered(ddPos.x, ddPos.y + ddSize.y + 2, ddSize.x, #STATE.getGroupedCars() * btnH + 4)
    elseif isByCar and STATE.carDropdownOpen then
      local grpOrder, byGrp = STATE.getGroupedCars()
      local gW = math.max(150, math.floor(ddSize.x * 0.38))
      local subCars = byGrp[STATE.hoveredGroup] or {}
      inMenu = UI.isHovered(ddPos.x, ddPos.y + ddSize.y + 2, gW, #grpOrder * btnH + 4)
        or (#subCars > 0 and UI.isHovered(ddPos.x + gW + 4, ddPos.y + ddSize.y + 2, ddSize.x - gW - 4, #subCars * btnH + 4))
    end
    if not inMenu then STATE.groupDropdownOpen = false; STATE.carDropdownOpen = false end
  end
end

function UI.drawHudUI()
  if not STATE.hudVisible then return end
  local t, gap = ENGINE.getTheme(), 6

  ENGINE.pushFontStyle("title"); local titleM = ui.measureText("[RACE] HUD"); ENGINE.popFontStyle()
  ENGINE.pushFontStyle("main");  local mainLineH = ui.measureText("Ag").y;     ENGINE.popFontStyle()
  ENGINE.pushFontStyle("small"); local smallLineH = ui.measureText("Ag").y;    ENGINE.popFontStyle()

  local btnH, smallBtnH = math.max(22, math.ceil(mainLineH) + 8), math.max(22, math.ceil(smallLineH) + 8)
  local rowH, hdrH = math.max(20, math.ceil(mainLineH) + 6), math.max(32, math.ceil(titleM.y) + 14)

  local isByCar = (STATE.activeTab == "car")
  local grpList = STATE.getGroupedCars()
  local activeGrp = (#grpList > 1) and STATE.selectedGroup or ""
  if #grpList == 1 and #(STATE.lists["overall"] or {}) == 0 and #(STATE.lists["grp_" .. grpList[1]] or {}) > 0 then
    activeGrp = grpList[1]
  end
  local baseKey = isByCar and STATE.getCarBucketPrefix(STATE.selectedCarId) or ((activeGrp ~= "") and ("grp_" .. activeGrp) or "overall")
  local key = baseKey .. (STATE.standingFilter and "_ss" or "")
  if STATE.activePage == "hud" and STATE.initialSynced and key ~= "car_" and key ~= "car__ss" then
    local srvR = STATE.serverBucketRevs[key]
    if srvR and srvR ~= (STATE.bucketRevs[key] or 0) then
      NET.requestLeaderboardBucketSync(key, false)
    end
  end

  local minSafeW = (STATE.activePage == "social") and 620 or ((STATE.activePage == "options" or STATE.activePage == "firmware") and 600 or ((STATE.activePage ~= "hud") and 520 or 460))
  local minSafeH = (STATE.activePage == "social" or STATE.activePage == "options" or STATE.activePage == "firmware") and math.max(360, hdrH + 64) or ((STATE.activePage ~= "hud") and math.max(340, hdrH + 64) or (hdrH + 64))
  if STATE.winWidth < minSafeW then STATE.winWidth = minSafeW; uiStore.winW = STATE.winWidth end
  if STATE.customWinH and STATE.customWinH > 0 and STATE.customWinH < minSafeH then STATE.customWinH = minSafeH; uiStore.winH = STATE.customWinH end
  local winSize = vec2(STATE.winWidth, (STATE.customWinH and STATE.customWinH >= minSafeH) and STATE.customWinH or math.max(190, math.max(minSafeH, STATE.lastAutoBodyH)))
  local mp = ui.mousePos()

  if mp.x >= (STATE.winPos.x + winSize.x - 18) and mp.x <= (STATE.winPos.x + winSize.x) and mp.y >= (STATE.winPos.y + winSize.y - 18) and mp.y <= (STATE.winPos.y + winSize.y) and ui.mouseClicked(ui.MouseButton.Left) then
    STATE.resizing, STATE.resizeStartMouse, STATE.resizeStartSize = true, mp, vec2(STATE.winWidth, winSize.y)
  end
  if STATE.resizing then
    if ui.mouseDown(ui.MouseButton.Left) then
      local d = mp - STATE.resizeStartMouse
      STATE.winWidth, STATE.customWinH = math.max(minSafeW, STATE.resizeStartSize.x + d.x), math.max(minSafeH, STATE.resizeStartSize.y + d.y)
      winSize = vec2(STATE.winWidth, STATE.customWinH)
      uiStore.winW, uiStore.winH = STATE.winWidth, STATE.customWinH
    else STATE.resizing = false end
  end

  if not STATE.resizing and mp.x >= STATE.winPos.x and mp.x <= (STATE.winPos.x + winSize.x - 84) and mp.y >= STATE.winPos.y and mp.y <= (STATE.winPos.y + hdrH) and ui.mouseClicked(ui.MouseButton.Left) then
    STATE.dragging, STATE.dragOffset = true, mp - STATE.winPos
  end
  if STATE.dragging then
    if ui.mouseDown(ui.MouseButton.Left) then STATE.winPos = mp - STATE.dragOffset; uiStore.winX, uiStore.winY = STATE.winPos.x, STATE.winPos.y else STATE.dragging = false end
  end

  local frameDt = (ac.getDeltaT and ac.getDeltaT()) or 0.016
  local bootDur = animState.bootDur or 1.65
  if animState.bootTimer < bootDur and (uiStore.animBoot or animState.previewBootStyle ~= nil) then
    animState.bootTimer = animState.bootTimer + frameDt
    if animState.bootTimer >= bootDur then
      animState.previewBootStyle = nil
      if animState.bootReturnPage then STATE.activePage = animState.bootReturnPage; animState.bootReturnPage = nil end
    end
  end
  animState.lbReveal = uiStore.animLb and math.min(1.0, animState.lbReveal + frameDt * 4.5) or 1.0

  ENGINE.drawWinFrame(STATE.winPos, winSize)
  if uiStore.animBoot and animState.bootTimer < bootDur then ENGINE.drawBootScreen(STATE.winPos, winSize, t, bootDur) return end

  local tr = ENGINE.getActiveThemeRenderer()
  local viewTop, viewBot = STATE.winPos.y + hdrH, math.max(STATE.winPos.y + hdrH + 40, STATE.winPos.y + winSize.y - 15)
  local viewH, hudMaxScroll = viewBot - viewTop, animState.hudMaxScroll or 0
  animState.hudScrollY = math.max(0, math.min(hudMaxScroll, animState.hudScrollY or 0))
  local outerSbPad = (hudMaxScroll > 0) and 7 or 0

  local ctx = UI._ctx
  ctx.t, ctx.tr, ctx.gap, ctx.btnH, ctx.smallBtnH, ctx.rowH, ctx.hdrH, ctx.smallLineH = t, tr, gap, btnH, smallBtnH, rowH, hdrH, smallLineH
  local effTimerSize = (uiStore.timerSize == "medium" or uiStore.timerSize == "compact" or uiStore.timerSize == "small") and "medium" or "large"
  ctx.isByCar, ctx.key, ctx.currentList, ctx.tSizeMode = isByCar, key, STATE.lists[key] or {}, effTimerSize
  ctx.winSize, ctx.frameDt, ctx.viewTop, ctx.viewBot, ctx.viewH = winSize, frameDt, viewTop, viewBot, viewH
  ctx.padX, ctx.barRad, ctx.hudMaxScroll, ctx.anyDropdownOpen, ctx.outerSbPad = STATE.winPos.x + 12, math.max(0, t.radius - 2), hudMaxScroll, STATE.groupDropdownOpen or STATE.carDropdownOpen, outerSbPad
  ctx.inHudBody, ctx.contentW, ctx.curY = UI.isHovered(STATE.winPos.x, viewTop, winSize.x, viewH), STATE.winWidth - 24 - outerSbPad, viewTop + 2 - animState.hudScrollY

  if UI.drawHudHeader(ctx) then return end

  if STATE.activePage ~= "hud" then
    if STATE.activePage == "menu" then UI.drawMenuPage(winSize, viewTop, viewBot, viewH, btnH, smallBtnH, smallLineH, gap, t, tr)
    elseif STATE.activePage == "options" then UI.drawOptionsPage(winSize, viewTop, viewBot, viewH, btnH, smallBtnH, smallLineH, gap, t)
    elseif STATE.activePage == "firmware" then UI.drawFirmwarePage(winSize, viewTop, viewBot, viewH, btnH, smallBtnH, smallLineH, gap, t)
    elseif STATE.activePage == "social" then SOCIAL.drawSocialPage(winSize, viewTop, viewBot, viewH, btnH, smallLineH, gap, t)
    elseif STATE.activePage == "apps" then APPS.drawAppLoaderPage(winSize, viewTop, viewBot, viewH, btnH, smallLineH, gap, t)
    elseif STATE.activePage == "track" then UI.drawTrackInfoPage(winSize, viewTop, viewBot, viewH, btnH, smallLineH, gap, t)
    elseif STATE.activePage == "help" then UI.drawHelpPage(winSize, viewTop, viewBot, viewH, btnH, smallLineH, gap, t)
    elseif STATE.activePage == "applet" then APPS.drawExternalAppletPage(winSize, viewTop, viewBot, viewH, btnH, smallLineH, gap, frameDt, t) end
    TEL.drawTelemetryWindow(); SOCIAL.drawLicenseViewerWindow(); APPS.drawAppPopoutWindow(frameDt); SOCIAL.drawPfpZoomModal()
    return
  end

  ui.pushClipRect(vec2(STATE.winPos.x + 2, viewTop), vec2(STATE.winPos.x + winSize.x - 2, viewBot), true)
  UI.drawFilterTabs(ctx); UI.drawStatusBar(ctx); UI.drawTimerStrip(ctx); UI.drawLeaderboardRows(ctx)
  ui.popClipRect()

  if animState.hudMaxScroll > 0 then
    animState.hudScrollY = animState.drawScrollbar("hud_outer", STATE.winPos.x + winSize.x - 6, viewTop, viewBot, animState.hudScrollY or 0, animState.hudMaxScroll, ctx.totalHudContentH, t)
  end

  UI.drawDropdownMenus(ctx); UI.drawPageChrome(winSize, t)
  TEL.drawTelemetryWindow(); SOCIAL.drawLicenseViewerWindow(); APPS.drawAppPopoutWindow(frameDt); SOCIAL.drawPfpZoomModal(); APPS.drag.drawOverlay(); UI.drawSplitRefContextMenu()
end

function STATE.emitQuad3D(p1, p2, p3, p4, col)
  render.glSetColor(col)
  render.glVertex(p1); render.glVertex(p2); render.glVertex(p3); render.glVertex(p4)
end

function STATE.drawVolumeBox3D(cx, cy, cz, dx, dz, hw, hl, h, fillCol, edgeCol)
  local rx, rz, fx, fz = -dz * hw, dx * hw, dx * hl, dz * hl
  local y0, y1 = cy - 0.25, cy + h
  local b1, b2 = vec3(cx - rx - fx, y0, cz - rz - fz), vec3(cx + rx - fx, y0, cz + rz - fz)
  local b3, b4 = vec3(cx + rx + fx, y0, cz + rz + fz), vec3(cx - rx + fx, y0, cz - rz + fz)
  local t1, t2 = vec3(b1.x, y1, b1.z), vec3(b2.x, y1, b2.z)
  local t3, t4 = vec3(b3.x, y1, b3.z), vec3(b4.x, y1, b4.z)

  render.glBegin(render.GLPrimitiveType.Quads)
  STATE.emitQuad3D(b1, b2, t2, t1, fillCol)
  STATE.emitQuad3D(b2, b3, t3, t2, fillCol)
  STATE.emitQuad3D(b3, b4, t4, t3, fillCol)
  STATE.emitQuad3D(b4, b1, t1, t4, fillCol)
  STATE.emitQuad3D(t1, t2, t3, t4, fillCol)
  render.glEnd()

  render.glBegin(render.GLPrimitiveType.Lines)
  render.glSetColor(edgeCol)
  render.glVertex(b1); render.glVertex(b2); render.glVertex(b2); render.glVertex(b3)
  render.glVertex(b3); render.glVertex(b4); render.glVertex(b4); render.glVertex(b1)
  render.glVertex(t1); render.glVertex(t2); render.glVertex(t2); render.glVertex(t3)
  render.glVertex(t3); render.glVertex(t4); render.glVertex(t4); render.glVertex(t1)
  render.glVertex(b1); render.glVertex(t1); render.glVertex(b2); render.glVertex(t2)
  render.glVertex(b3); render.glVertex(t3); render.glVertex(b4); render.glVertex(t4)
  local arrowY = cy + 0.35
  local tipX, tipZ = cx + dx * (hl + 3.5), cz + dz * (hl + 3.5)
  local wingBackX, wingBackZ = cx + dx * (hl + 2.1), cz + dz * (hl + 2.1)
  local sideX, sideZ = -dz * 1.1, dx * 1.1
  render.glVertex(vec3(cx, arrowY, cz)); render.glVertex(vec3(tipX, arrowY, tipZ))
  render.glVertex(vec3(tipX, arrowY, tipZ)); render.glVertex(vec3(wingBackX + sideX, arrowY, wingBackZ + sideZ))
  render.glVertex(vec3(tipX, arrowY, tipZ)); render.glVertex(vec3(wingBackX - sideX, arrowY, wingBackZ - sideZ))
  render.glSetColor(rgbm(1.0, 1.0, 1.0, 0.95))
  render.glVertex(vec3(b3.x, cy + 0.08, b3.z)); render.glVertex(vec3(b4.x, cy + 0.08, b4.z))
  render.glEnd()
end

function STATE.drawGates3D()
  if not STATE.gates.debugDraw or not (render and render.glBegin) then return end
  local rt = STATE.gates.routes and STATE.gates.routes[STATE.routeId or "default"] or nil
  if not rt then return end

  render.setBlendMode(render.BlendMode.AlphaBlend)
  render.setCullMode(render.CullMode.None)
  render.setDepthMode(render.DepthMode.ReadOnly)

  if rt.startBox then
    local b = rt.startBox
    STATE.drawVolumeBox3D(b.posX, b.posY, b.posZ, b.dirX, b.dirZ, b.halfWidth or 12, b.halfLength or 4, 2.0,
      rgbm(1.0, 0.85, 0.15, 0.22), rgbm(1.0, 0.90, 0.20, 0.95))
  end
  if rt.isLoop and rt.startGate then
    local g = rt.startGate
    STATE.drawVolumeBox3D(g.posX, g.posY, g.posZ, g.dirX, g.dirZ, g.halfWidth or 12, 0.35, 3.0,
      rgbm(0.18, 0.88, 0.95, 0.28), rgbm(0.25, 0.96, 1.0, 0.95))
  else
    if rt.startGate then
      local g = rt.startGate
      STATE.drawVolumeBox3D(g.posX, g.posY, g.posZ, g.dirX, g.dirZ, g.halfWidth or 12, 0.35, 3.0,
        rgbm(0.18, 0.95, 0.40, 0.26), rgbm(0.25, 1.0, 0.45, 0.95))
    end
    if rt.finishGate then
      local g = rt.finishGate
      STATE.drawVolumeBox3D(g.posX, g.posY, g.posZ, g.dirX, g.dirZ, g.halfWidth or 12, 0.35, 3.0,
        rgbm(1.0, 0.22, 0.28, 0.26), rgbm(1.0, 0.30, 0.35, 0.95))
    end
  end
  if rt.checkpoints then
    for idx, cp in ipairs(rt.checkpoints) do
      local isNext = telRec.active and ((telRec.nextCpIdx or 1) == idx)
      STATE.drawVolumeBox3D(cp.posX, cp.posY, cp.posZ, cp.dirX, cp.dirZ, cp.halfWidth or 12, 0.35, 2.8,
        rgbm(1.0, 0.62, 0.12, isNext and 0.36 or 0.18), isNext and rgbm(1, 1, 1, 1) or rgbm(1.0, 0.72, 0.20, 0.92))
    end
  end
  if STATE.gates.cutExp3D then
    for _, cb in pairs(STATE.gates.cutExp3D) do
      if cb.kind == "ribbon" and cb.points and #cb.points >= 2 then
        local hw = (cb.width or 8.0) * 0.5
        for i = 1, #cb.points - 1 do
          local a, b = cb.points[i], cb.points[i + 1]
          local dx, dz = b.x - a.x, b.z - a.z
          local segLen = math.sqrt(dx * dx + dz * dz)
          if segLen > 0.1 then
            STATE.drawVolumeBox3D((a.x + b.x) * 0.5, (a.y + b.y) * 0.5, (a.z + b.z) * 0.5, dx / segLen, dz / segLen, hw, segLen * 0.5, 1.6,
              rgbm(0.15, 0.85, 1.0, 0.18), rgbm(0.20, 0.92, 1.0, 0.90))
          end
        end
      else
        STATE.drawVolumeBox3D(cb.posX, cb.posY, cb.posZ, cb.dirX, cb.dirZ, cb.halfWidth or 10, cb.halfLength or 10, (cb.halfHeight or 4) * 2.0,
          rgbm(0.15, 0.85, 1.0, 0.20), rgbm(0.20, 0.92, 1.0, 0.90))
      end
    end
  end
  if STATE.gates.noCol3D then
      for _, nc in pairs(STATE.gates.noCol3D) do
        if nc.kind == "ribbon" and nc.points and #nc.points >= 2 then
          local hw = (nc.width or 8.0) * 0.5
          for i = 1, #nc.points - 1 do
            local a, b = nc.points[i], nc.points[i + 1]
            local dx, dz = b.x - a.x, b.z - a.z
            local segLen = math.sqrt(dx * dx + dz * dz)
            if segLen > 0.1 then
              STATE.drawVolumeBox3D((a.x + b.x) * 0.5, (a.y + b.y) * 0.5, (a.z + b.z) * 0.5, dx / segLen, dz / segLen, hw, segLen * 0.5, 1.8,
                rgbm(0.75, 0.28, 1.0, 0.18), rgbm(0.84, 0.42, 1.0, 0.92))
            end
          end
        else
          STATE.drawVolumeBox3D(nc.posX, nc.posY, nc.posZ, nc.dirX, nc.dirZ, nc.halfWidth or 10, nc.halfLength or 10, (nc.halfHeight or 4) * 2.0,
            rgbm(0.75, 0.28, 1.0, 0.20), rgbm(0.84, 0.42, 1.0, 0.92))
        end
      end
    end
  end

return {
  update = STATE.updateHud,
  drawUI = UI.drawHudUI,
  draw3D = STATE.drawGates3D,
  onChat = NET.onChatHud,
  setAdminToggle = function(fn)
    pfpState.toggleAdmin = fn
  end,
  toggleHud = function()
    STATE.hudVisible = not STATE.hudVisible
    if STATE.hudVisible and uiStore.bootOnReopen then
      animState.bootTimer = 0
      animState.bootDur = ENGINE.nextBootDuration()
    end
  end,
  getDebug = function()
    return {
      armed = STATE.stageArmed,
      isAdmin = pfpState.isServerAdmin or false,
      confirmed = STATE.serverConfirmedArm,
      desync = STATE.armDesynced,
      hold = STATE.holdTimer,
      startSp = STATE.targetStartSp,
      cars = #STATE.carOrder,
      rows = #(STATE.lists.overall or {}),
      rowsSs = #(STATE.lists.overall_ss or {}),
      armedZeroTo100 = STATE.armedZeroTo100,
      armedLaunchTimer = STATE.armedLaunchTimer,
      rec = telRec
    }
  end,
  isBusyForReload = function()
    return (telRec.active == true) or (STATE.stageArmed == true) or (pfpState.masterQueue ~= nil and #pfpState.masterQueue > 0)
  end,
  queueDeferredReload = function()
    ENGINE.pendingReload = true
    ENGINE.reloadClearTimer = 0
  end,
  getCarDialMax = STATE.getCarDialMax,
  resolveCarModel = STATE.resolveCarModel
}
