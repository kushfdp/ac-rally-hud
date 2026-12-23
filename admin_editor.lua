-- ============================================================================
-- [RACE] 3D WORLD SPATIAL EDITOR (admin_editor.lua) — v1.7.3-edit
-- Game-Engine Viewport Toolbox: Orbit RTS / Free-Fly Cam + Hammer Face Handles
-- ============================================================================
local ED = {
  visible = false,
  dirty = false,
  statusMsg = "Ready",
  toolMode = "select",     -- "select" | "place_gate" | "paint_ribbon"
  camMode = "orbit",       -- "orbit" | "fly"
  camGrabbed = false,
  snapY = true,
  snapYaw = true,
  nudgeStep = 1.0,
  selKind = "startBox",    -- "startBox" | "startGate" | "finishGate" | "checkpoint" | "cutBox" | "cutRibbon" | "noColBox" | "noColRibbon"
  selRouteId = "default",
  selCpIdx = 1,
  selCutId = nil,
  selNoColId = nil,
  selWpIdx = nil,
  newRouteDraft = "sprint_2",
  trackSplitMode = "AUTO",
  routes = {},
  cutExp3D = {},
  noCol3D = {},
  draftPts = {},
  spanPtA = nil,
  undoStack = {},
  redoStack = {},
  txCount = 0,
  dragHandle = nil,
  hoveredAxis = nil,
  hoveredWpIdx = nil,
  lastMouse = nil,
  panelPos = nil,
  panelW = 310,
  mouse = {
    pos = vec2(0, 0),
    winSize = vec2(1920, 1080),
    wheel = 0,
    lDown = false,
    lClicked = false,
    rDown = false,
    mDown = false
  }
}

function ED.queueCmd(pkt, priority)
  if not pkt or pkt == "" then return end
  ED.txCount = (ED.txCount or 0) + 1
  if ac.broadcastSharedEvent then
    ac.broadcastSharedEvent("race.engine.tx", { cmd = pkt, priority = priority == true })
  elseif #pkt <= 182 then
    ac.sendChatMessage(pkt)
  end
end

function ED.parseGateCsv(csv)
  local p = {}
  for tok in string.gmatch(csv or "", "([^,]+)") do table.insert(p, tonumber(tok)) end
  if #p < 6 then return nil end
  local len = math.sqrt(p[4] * p[4] + p[5] * p[5])
  if len < 0.001 then return nil end
  return { posX = p[1], posY = p[2], posZ = p[3], dirX = p[4] / len, dirZ = p[5] / len, halfWidth = p[6], halfLength = p[7] or 4.0, penaltySec = p[7] or 15.0 }
end

local CAM = {
  pivot = vec3(0, 0, 0),
  yaw = 0.6,
  pitch = 0.65,
  dist = 24.0,
  flyPos = vec3(0, 15, 0),
  flyYaw = 0.0,
  flyPitch = -0.35,
  flySpeed = 28.0
}

local UI_ED = {
  bg        = rgbm(0.095, 0.105, 0.125, 0.95),
  header    = rgbm(0.125, 0.138, 0.165, 0.98),
  card      = rgbm(0.115, 0.128, 0.152, 0.94),
  border    = rgbm(0.220, 0.245, 0.295, 0.90),
  accent    = rgbm(0.220, 0.596, 1.000, 1.00),
  accentDim = rgbm(0.220, 0.596, 1.000, 0.22),
  amber     = rgbm(0.960, 0.650, 0.140, 1.00),
  amberDim  = rgbm(0.960, 0.650, 0.140, 0.22),
  green     = rgbm(0.240, 0.850, 0.460, 1.00),
  red       = rgbm(0.920, 0.280, 0.360, 1.00),
  text      = rgbm(0.910, 0.930, 0.960, 1.00),
  muted     = rgbm(0.560, 0.600, 0.680, 0.95)
}

function ED.deepCopy(t)
  if type(t) ~= "table" then return t end
  local out = {}
  for k, v in pairs(t) do out[k] = ED.deepCopy(v) end
  return out
end

function ED.pushUndo()
  table.insert(ED.undoStack, { routes = ED.deepCopy(ED.routes), cutExp3D = ED.deepCopy(ED.cutExp3D), noCol3D = ED.deepCopy(ED.noCol3D) })
  if #ED.undoStack > 25 then table.remove(ED.undoStack, 1) end
  ED.redoStack = {}
  ED.dirty = true
end

function ED.applyUndoRedo(fromStack, toStack)
  if #fromStack == 0 then return end
  table.insert(toStack, { routes = ED.deepCopy(ED.routes), cutExp3D = ED.deepCopy(ED.cutExp3D), noCol3D = ED.deepCopy(ED.noCol3D) })
  local snap = table.remove(fromStack)
  ED.routes, ED.cutExp3D, ED.noCol3D = snap.routes, snap.cutExp3D, snap.noCol3D or {}
  ED.dirty = true
  ED.statusMsg = "History restored"
end

function ED.snapPosToRoad(x, y, z)
  if not ED.snapY then return y end
  local snappedY = y
  pcall(function()
    if ac.worldCoordinateToTrackProgress and ac.trackProgressToWorldCoordinate then
      local sp = ac.worldCoordinateToTrackProgress(vec3(x, y, z))
      if sp and sp >= 0 and sp <= 1 then
        local w = ac.trackProgressToWorldCoordinate(sp)
        if w then
          local latSq = (w.x - x) * (w.x - x) + (w.z - z) * (w.z - z)
          if latSq < (35.0 * 35.0) and math.abs(w.y - y) < 35.0 then
            snappedY = w.y
          end
        end
      end
    end
  end)
  return snappedY
end

function ED.getSelectedTarget()
  if ED.selKind == "cutBox" or ED.selKind == "cutRibbon" then
    return ED.selCutId and ED.cutExp3D[ED.selCutId] or nil, nil
  end
  if ED.selKind == "noColBox" or ED.selKind == "noColRibbon" then
    return ED.selNoColId and ED.noCol3D[ED.selNoColId] or nil, nil
  end
  local rt = ED.routes[ED.selRouteId]
  if not rt then return nil, nil end
  if ED.selKind == "checkpoint" then
    return (rt.checkpoints and rt.checkpoints[ED.selCpIdx]) or nil, rt
  end
  return rt[ED.selKind] or nil, rt
end

function CAM.focusOnTarget()
  local tgt = ED.getSelectedTarget()
  if tgt and tgt.posX then
    CAM.pivot = vec3(tgt.posX, tgt.posY, tgt.posZ)
  elseif tgt and tgt.points and tgt.points[1] then
    local p = tgt.points[1]
    CAM.pivot = vec3(p.x, p.y, p.z)
  else
    local car = ac.getCar(0)
    if car and car.position then
      CAM.pivot = vec3(car.position.x, car.position.y, car.position.z)
    end
  end
  CAM.flyPos = CAM.pivot + vec3(0, 14, -14)
end

function CAM.release()
  if CAM.grabbed then
    pcall(function()
      if ac.grabCamera then ac.grabCamera(false) end
      if ac.setCurrentCamera and ac.CameraMode and CAM.prevCamMode then
        ac.setCurrentCamera(CAM.prevCamMode)
      end
    end)
  end
  CAM.grabbed = false
  CAM.active = false
end

function CAM.update(dt)
  if not (ED.visible and CAM.active) then
    if CAM.grabbed then CAM.release() end
    return
  end
  if not CAM.grabbed then
    pcall(function()
      local sim = ac.getSim and ac.getSim() or nil
      if sim and sim.cameraMode then CAM.prevCamMode = sim.cameraMode end
      if ac.setCurrentCamera and ac.CameraMode and ac.CameraMode.Free then
        ac.setCurrentCamera(ac.CameraMode.Free)
      end
      if ac.grabCamera then ac.grabCamera(true) end
      CAM.grabbed = true
    end)
  end
  if not CAM.grabbed then return end

  local mp = ED.mouse.pos
  local dMouse = ED.lastMouse and (mp - ED.lastMouse) or vec2(0, 0)
  ED.lastMouse = vec2(mp.x, mp.y)

  local inPanel = ED.panelPos and mp.x >= ED.panelPos.x and mp.x <= (ED.panelPos.x + ED.panelW)
  local inViewport = (not inPanel) and mp.y > 38
  local wy = ED.mouse.wheel or 0

  if CAM.mode == "orbit" then
    if inViewport and ED.mouse.rDown then
      CAM.yaw = CAM.yaw - dMouse.x * 0.006
      CAM.pitch = math.max(0.18, math.min(1.45, CAM.pitch + dMouse.y * 0.006))
    end
    if inViewport and wy ~= 0 then
      CAM.dist = math.max(4.0, math.min(260.0, CAM.dist * (wy > 0 and 0.88 or 1.14)))
    end
    local panSpeed = math.max(8.0, CAM.dist * 0.85) * dt
    local fwdX, fwdZ = -math.sin(CAM.yaw), -math.cos(CAM.yaw)
    local rgtX, rgtZ = math.cos(CAM.yaw), -math.sin(CAM.yaw)
    if inViewport and ED.mouse.mDown then
      local mScale = CAM.dist * 0.0018
      CAM.pivot.x = CAM.pivot.x - (rgtX * dMouse.x - fwdX * dMouse.y) * mScale
      CAM.pivot.z = CAM.pivot.z - (rgtZ * dMouse.x - fwdZ * dMouse.y) * mScale
    end
    if ac.isKeyDown(ac.KeyIndex.W) then CAM.pivot.x = CAM.pivot.x + fwdX * panSpeed; CAM.pivot.z = CAM.pivot.z + fwdZ * panSpeed end
    if ac.isKeyDown(ac.KeyIndex.S) then CAM.pivot.x = CAM.pivot.x - fwdX * panSpeed; CAM.pivot.z = CAM.pivot.z - fwdZ * panSpeed end
    if ac.isKeyDown(ac.KeyIndex.D) then CAM.pivot.x = CAM.pivot.x + rgtX * panSpeed; CAM.pivot.z = CAM.pivot.z + rgtZ * panSpeed end
    if ac.isKeyDown(ac.KeyIndex.A) then CAM.pivot.x = CAM.pivot.x - rgtX * panSpeed; CAM.pivot.z = CAM.pivot.z - rgtZ * panSpeed end
    if inViewport and ac.isKeyDown(ac.KeyIndex.F) then CAM.focusOnTarget() end
    CAM.pivot.y = ED.snapPosToRoad(CAM.pivot.x, CAM.pivot.y, CAM.pivot.z)

    local horiz = math.cos(CAM.pitch) * CAM.dist
    local camPos = vec3(
      CAM.pivot.x + math.sin(CAM.yaw) * horiz,
      CAM.pivot.y + math.sin(CAM.pitch) * CAM.dist,
      CAM.pivot.z + math.cos(CAM.yaw) * horiz
    )
    local dir = (CAM.pivot - camPos):normalize()
    if ac.setCameraPosition then ac.setCameraPosition(camPos) end
    if ac.setCameraDirection then ac.setCameraDirection(dir) end
  else
    if inViewport and ED.mouse.rDown then
      CAM.flyYaw = CAM.flyYaw - dMouse.x * 0.005
      CAM.flyPitch = math.max(-1.45, math.min(1.45, CAM.flyPitch - dMouse.y * 0.005))
    end
    if inViewport and wy ~= 0 then
      CAM.flySpeed = math.max(4.0, math.min(160.0, CAM.flySpeed * (wy > 0 and 1.18 or 0.85)))
    end
    local cp = math.cos(CAM.flyPitch)
    local look = vec3(-math.sin(CAM.flyYaw) * cp, math.sin(CAM.flyPitch), -math.cos(CAM.flyYaw) * cp):normalize()
    local rgt = vec3(math.cos(CAM.flyYaw), 0, -math.sin(CAM.flyYaw))
    local spd = CAM.flySpeed * (ac.isKeyDown(ac.KeyIndex.Shift) and 2.5 or 1.0) * dt
    if ac.isKeyDown(ac.KeyIndex.W) then CAM.flyPos = CAM.flyPos + look * spd end
    if ac.isKeyDown(ac.KeyIndex.S) then CAM.flyPos = CAM.flyPos - look * spd end
    if ac.isKeyDown(ac.KeyIndex.D) then CAM.flyPos = CAM.flyPos + rgt * spd end
    if ac.isKeyDown(ac.KeyIndex.A) then CAM.flyPos = CAM.flyPos - rgt * spd end
    if ac.isKeyDown(ac.KeyIndex.E) then CAM.flyPos.y = CAM.flyPos.y + spd end
    if ac.isKeyDown(ac.KeyIndex.Q) then CAM.flyPos.y = CAM.flyPos.y - spd end
    if ac.setCameraPosition then ac.setCameraPosition(CAM.flyPos) end
    if ac.setCameraDirection then ac.setCameraDirection(look) end
  end
end

function ED.getMouseRay()
  local sim = ac.getSim and ac.getSim() or nil
  local camPos = (ac.getCameraPosition and ac.getCameraPosition()) or (sim and sim.cameraPosition) or nil
  local camDir = (ac.getCameraForward and ac.getCameraForward()) or (sim and sim.cameraLook) or nil
  if not (camPos and camDir) then return nil, nil end
  local vSz = ED.mouse.winSize
  local mp = ED.mouse.pos
  local nx = ((mp.x / math.max(1, vSz.x)) - 0.5) * 2.0
  local ny = (0.5 - (mp.y / math.max(1, vSz.y))) * 2.0
  local fovDeg = (ac.getCameraFOV and ac.getCameraFOV()) or (sim and sim.cameraFOV) or 56.0
  if not fovDeg or fovDeg <= 5 or fovDeg >= 175 then fovDeg = 56.0 end
  local tanHalf = math.tan(math.rad(fovDeg) * 0.5)
  local aspect = vSz.x / math.max(1, vSz.y)
  local fwd = camDir:normalize()
  local worldUp = (ac.getCameraUp and ac.getCameraUp()) or (sim and sim.cameraUp) or vec3(0, 1, 0)
  local rgt = vec3(
    fwd.y * worldUp.z - fwd.z * worldUp.y,
    fwd.z * worldUp.x - fwd.x * worldUp.z,
    fwd.x * worldUp.y - fwd.y * worldUp.x
  )
  if rgt:length() < 0.001 then rgt = vec3(1, 0, 0) else rgt = rgt:normalize() end
  local up = vec3(
    rgt.y * fwd.z - rgt.z * fwd.y,
    rgt.z * fwd.x - rgt.x * fwd.z,
    rgt.x * fwd.y - rgt.y * fwd.x
  ):normalize()
  return camPos, (fwd + rgt * (nx * tanHalf * aspect) + up * (ny * tanHalf)):normalize()
end

function ED.raycastCursorToGround(planeY)
  local rayPos, rayDir = ED.getMouseRay()
  if not (rayPos and rayDir) then return nil, nil end
  local flatFwd = vec3(rayDir.x, 0, rayDir.z)
  if flatFwd:length() > 0.001 then flatFwd = flatFwd:normalize() else flatFwd = vec3(0, 0, 1) end

  local tgt = ED.getSelectedTarget()
  local groundY = planeY or (tgt and tgt.posY) or (CAM.pivot and CAM.pivot.y) or (rayPos.y - 1.5)
  if math.abs(rayDir.y) > 0.001 then
    local t = (groundY - rayPos.y) / rayDir.y
    if t > 0 and t < 500.0 then
      local hx, hz = rayPos.x + rayDir.x * t, rayPos.z + rayDir.z * t
      if not planeY and ED.snapY then
        for _ = 1, 3 do
          local roadY = ED.snapPosToRoad(hx, groundY, hz)
          if math.abs(roadY - groundY) < 0.04 then break end
          groundY = roadY
          t = (groundY - rayPos.y) / rayDir.y
          if t > 0 and t < 500.0 then
            hx, hz = rayPos.x + rayDir.x * t, rayPos.z + rayDir.z * t
          end
        end
      end
      return vec3(hx, groundY, hz), flatFwd
    end
  end
  return nil, flatFwd
end

function ED.saveAllToServer()
  local rt = ED.routes[ED.selRouteId]
  if rt and rt.startGate then
    if rt.isLoop then
      rt.finishGate = ED.deepCopy(rt.startGate)
    end
  end
  if rt and rt.startGate and rt.finishGate then
    local sg, fg = rt.startGate, rt.finishGate
    local sCsv = string.format("%.2f,%.2f,%.2f,%.3f,%.3f,%.1f", sg.posX, sg.posY, sg.posZ, sg.dirX, sg.dirZ, sg.halfWidth or 12)
    local fCsv = string.format("%.2f,%.2f,%.2f,%.3f,%.3f,%.1f", fg.posX, fg.posY, fg.posZ, fg.dirX, fg.dirZ, fg.halfWidth or 12)
    local rMode = string.upper(rt.routeMode or "DEFAULT")
    local sMode = string.upper(rt.splitMode or "INHERIT")
    ED.queueCmd(string.format("!routeedit|%s|%s|%s|%s|%s|%s", ED.selRouteId, rt.isLoop and "1" or "0", sCsv, fCsv, rMode, sMode))
    if rt.startBox then
      local sb = rt.startBox
      local bCsv = string.format("%.2f,%.2f,%.2f,%.3f,%.3f,%.1f,%.1f", sb.posX, sb.posY, sb.posZ, sb.dirX, sb.dirZ, sb.halfWidth or 12, sb.halfLength or 4)
      ED.queueCmd(string.format("!routebox|%s|%s", ED.selRouteId, bCsv))
    end
    local cps = rt.checkpoints or {}
    if #cps == 0 then
      ED.queueCmd(string.format("!routecp|%s|clear", ED.selRouteId))
    else
      local chunks, cur, curLen = {}, {}, 20 + #ED.selRouteId
      for _, cp in ipairs(cps) do
        local tok = string.format("%.2f,%.2f,%.2f,%.3f,%.3f,%.1f,%.1f", cp.posX, cp.posY, cp.posZ, cp.dirX, cp.dirZ, cp.halfWidth or 12, cp.penaltySec or 15.0)
        if curLen + #tok + 1 > 172 and #cur > 0 then
          table.insert(chunks, table.concat(cur, ";"))
          cur, curLen = {}, 20 + #ED.selRouteId
        end
        table.insert(cur, tok)
        curLen = curLen + #tok + 1
      end
      if #cur > 0 then table.insert(chunks, table.concat(cur, ";")) end
      for cIdx, body in ipairs(chunks) do
        ED.queueCmd(string.format("!routecp|%s|%d/%d|%s", ED.selRouteId, cIdx, #chunks, body))
      end
    end
  end

  ED.txCount = 0
  ED.queueCmd("!cutexp3d|begin")
  for id, item in pairs(ED.cutExp3D) do
    if item.kind == "ribbon" and item.points and #item.points >= 2 then
      local chunks, cur, curLen = {}, {}, 28
      for _, p in ipairs(item.points) do
        local tok = string.format("%.1f,%.1f,%.1f", p.x, p.y, p.z)
        if curLen + #tok + 1 > 168 and #cur > 0 then
          table.insert(chunks, table.concat(cur, ";"))
          cur, curLen = {}, 28
        end
        table.insert(cur, tok)
        curLen = curLen + #tok + 1
      end
      if #cur > 0 then table.insert(chunks, table.concat(cur, ";")) end
      for cIdx, body in ipairs(chunks) do
        ED.queueCmd(string.format("!cutexp3d|rib|%d|%.1f|%d/%d|%s", id, item.width or 8.0, cIdx, #chunks, body))
      end
    else
      local csv = string.format("%.2f,%.2f,%.2f,%.2f,%.2f,%.1f,%.1f,%.1f",
        item.posX, item.posY, item.posZ, item.dirX, item.dirZ, item.halfWidth or 10, item.halfLength or 10, item.halfHeight or 4)
      ED.queueCmd(string.format("!cutexp3d|box|%d|%s", id, csv))
    end
  end
  ED.queueCmd("!cutexp3d|commit")

  ED.queueCmd("!nocol3d|begin")
  for id, item in pairs(ED.noCol3D) do
    if item.kind == "ribbon" and item.points and #item.points >= 2 then
      local chunks, cur, curLen = {}, {}, 28
      for _, p in ipairs(item.points) do
        local tok = string.format("%.1f,%.1f,%.1f", p.x, p.y, p.z)
        if curLen + #tok + 1 > 168 and #cur > 0 then
          table.insert(chunks, table.concat(cur, ";"))
          cur, curLen = {}, 28
        end
        table.insert(cur, tok)
        curLen = curLen + #tok + 1
      end
      if #cur > 0 then table.insert(chunks, table.concat(cur, ";")) end
      for cIdx, body in ipairs(chunks) do
        ED.queueCmd(string.format("!nocol3d|rib|%d|%.1f|%d/%d|%s", id, item.width or 8.0, cIdx, #chunks, body))
      end
    else
      local csv = string.format("%.2f,%.2f,%.2f,%.2f,%.2f,%.1f,%.1f,%.1f",
        item.posX, item.posY, item.posZ, item.dirX, item.dirZ, item.halfWidth or 10, item.halfLength or 10, item.halfHeight or 4)
      ED.queueCmd(string.format("!nocol3d|box|%d|%s", id, csv))
    end
  end
  ED.queueCmd("!nocol3d|commit")

  ED.dirty = false
  ED.statusMsg = "Queued (" .. tostring(ED.txCount) .. " cmds -> HUD)"
end

function ED.closestRayAxis(rayPos, rayDir, axisOrigin, axisDir)
  local w0 = rayPos - axisOrigin
  local a = rayDir.x * rayDir.x + rayDir.y * rayDir.y + rayDir.z * rayDir.z
  local b = rayDir.x * axisDir.x + rayDir.y * axisDir.y + rayDir.z * axisDir.z
  local c = axisDir.x * axisDir.x + axisDir.y * axisDir.y + axisDir.z * axisDir.z
  local d = rayDir.x * w0.x + rayDir.y * w0.y + rayDir.z * w0.z
  local e = axisDir.x * w0.x + axisDir.y * w0.y + axisDir.z * w0.z
  local denom = a * c - b * b
  if denom < 0.0001 then return 0, 999 end
  local sc = (b * e - c * d) / denom
  local tc = (a * e - b * d) / denom
  if sc < 0 then return tc, 999 end
  local pRay = rayPos + rayDir * sc
  local pAxis = axisOrigin + axisDir * tc
  local dist = (pRay - pAxis):length()
  return tc, dist
end

function ED.intersectRayPlaneY(rayPos, rayDir, planeY)
  if math.abs(rayDir.y) < 0.0005 then return nil end
  local t = (planeY - rayPos.y) / rayDir.y
  if t <= 0 or t > 600.0 then return nil end
  return rayPos + rayDir * t
end

function ED.intersectRayOBB(rayPos, rayDir, cx, cy, cz, dx, dz, hw, hl, h)
  local rx, rz = -dz, dx
  local ox, oy, oz = rayPos.x - cx, rayPos.y - (cy - 0.25), rayPos.z - cz
  local px, py, pz = ox * rx + oz * rz, oy, ox * dx + oz * dz
  local vx, vy, vz = rayDir.x * rx + rayDir.z * rz, rayDir.y, rayDir.x * dx + rayDir.z * dz
  local tMin, tMax = 0.0, 600.0
  local axes = {
    { p = px, v = vx, minB = -hw, maxB = hw },
    { p = py, v = vy, minB = 0.0, maxB = h + 0.25 },
    { p = pz, v = vz, minB = -hl, maxB = hl }
  }
  for _, ax in ipairs(axes) do
    if math.abs(ax.v) < 0.0001 then
      if ax.p < ax.minB or ax.p > ax.maxB then return nil end
    else
      local t1 = (ax.minB - ax.p) / ax.v
      local t2 = (ax.maxB - ax.p) / ax.v
      if t1 > t2 then t1, t2 = t2, t1 end
      if t1 > tMin then tMin = t1 end
      if t2 < tMax then tMax = t2 end
      if tMin > tMax then return nil end
    end
  end
  return tMin
end

function ED.pickGizmoPart(rayPos, rayDir, tgt)
  if not (rayPos and rayDir and tgt) then return nil end
  if tgt.kind == "ribbon" and tgt.points then
    local bestD, bestIdx = 1.6, nil
    for idx, p in ipairs(tgt.points) do
      local _, d = ED.closestRayAxis(rayPos, rayDir, vec3(p.x, p.y, p.z), vec3(0, 1, 0))
      local pt = vec3(p.x, p.y + 0.4, p.z)
      local v = pt - rayPos
      local proj = v.x * rayDir.x + v.y * rayDir.y + v.z * rayDir.z
      if proj > 0 then
        local perp = (v - rayDir * proj):length()
        if perp < bestD then bestD, bestIdx = perp, idx end
      end
    end
    return bestIdx and { axis = "wp", wpIdx = bestIdx } or nil
  end
  if not tgt.posX then return nil end

  local pivot = vec3(tgt.posX, tgt.posY + 0.15, tgt.posZ)
  local dx, dz = tgt.dirX or 0, tgt.dirZ or 1
  local rx, rz = -dz, dx
  local hw = tgt.halfWidth or 12.0
  local hl = (ED.selKind == "startGate" or ED.selKind == "finishGate") and 0.4 or (tgt.halfLength or 4.0)
  local fullH = (tgt.halfHeight and (tgt.halfHeight * 2.0)) or ((ED.selKind == "startBox") and 2.0 or 3.0)
  local armLen = ED.GIZMO.armLen

  -- 1. XZ Planar Move Quad (near pivot)
  local pHit = ED.intersectRayPlaneY(rayPos, rayDir, pivot.y)
  if pHit then
    local lx, lz = pHit.x - pivot.x, pHit.z - pivot.z
    if lx >= 0.25 and lx <= 1.05 and lz >= 0.25 and lz <= 1.05 then
      return { axis = "move_xz", grabOffset = vec3(lx, 0, lz) }
    end
    -- 2. Horizontal Yaw Rotation Ring
    local rDist = math.sqrt(lx * lx + lz * lz)
    if math.abs(rDist - ED.GIZMO.ringR) <= 0.35 then
      return { axis = "yaw", startAng = math.atan(lx, lz) }
    end
  end

  -- 3. XYZ Translation Triad Arrows (Red X, Green Y, Blue Z)
  local triad = {
    { axis = "move_x", dir = vec3(1, 0, 0) },
    { axis = "move_y", dir = vec3(0, 1, 0) },
    { axis = "move_z", dir = vec3(0, 0, 1) }
  }
  local bestTriad, bestTriadDist = nil, 0.55
  for _, tr in ipairs(triad) do
    local tc, dist = ED.closestRayAxis(rayPos, rayDir, pivot, tr.dir)
    if tc >= 0.25 and tc <= (armLen + 0.4) and dist < bestTriadDist then
      bestTriadDist = dist
      bestTriad = { axis = tr.axis, startT = tc }
    end
  end
  if bestTriad then return bestTriad end

  -- 4. Flush OBB Edge / Face Extrusion Grips (Left/Right Width, Front/Back Length, Top Height)
  local wallY = tgt.posY + math.min(1.1, fullH * 0.5)
  local grips = {
    { axis = "left",  a = vec3(tgt.posX - rx * hw - dx * math.min(hl, 1.5), wallY, tgt.posZ - rz * hw - dz * math.min(hl, 1.5)),
                      b = vec3(tgt.posX - rx * hw + dx * math.min(hl, 1.5), wallY, tgt.posZ - rz * hw + dz * math.min(hl, 1.5)) },
    { axis = "right", a = vec3(tgt.posX + rx * hw - dx * math.min(hl, 1.5), wallY, tgt.posZ + rz * hw - dz * math.min(hl, 1.5)),
                      b = vec3(tgt.posX + rx * hw + dx * math.min(hl, 1.5), wallY, tgt.posZ + rz * hw + dz * math.min(hl, 1.5)) }
  }
  if ED.selKind == "startBox" or ED.selKind == "cutBox" or ED.selKind == "noColBox" then
    table.insert(grips, { axis = "front", a = vec3(tgt.posX + dx * hl - rx * math.min(hw, 2.0), wallY, tgt.posZ + dz * hl - rz * math.min(hw, 2.0)),
                                          b = vec3(tgt.posX + dx * hl + rx * math.min(hw, 2.0), wallY, tgt.posZ + dz * hl + rz * math.min(hw, 2.0)) })
    table.insert(grips, { axis = "back",  a = vec3(tgt.posX - dx * hl - rx * math.min(hw, 2.0), wallY, tgt.posZ - dz * hl - rz * math.min(hw, 2.0)),
                                          b = vec3(tgt.posX - dx * hl + rx * math.min(hw, 2.0), wallY, tgt.posZ - dz * hl + rz * math.min(hw, 2.0)) })
  end
  if ED.selKind == "cutBox" or ED.selKind == "noColBox" then
    table.insert(grips, { axis = "top", a = vec3(tgt.posX - rx * math.min(hw, 1.8), tgt.posY + fullH, tgt.posZ - rz * math.min(hw, 1.8)),
                                        b = vec3(tgt.posX + rx * math.min(hw, 1.8), tgt.posY + fullH, tgt.posZ + rz * math.min(hw, 1.8)) })
  end

  local bestGrip, bestGripDist = nil, 0.65
  for _, g in ipairs(grips) do
    local seg = g.b - g.a
    local sLen = seg:length()
    if sLen > 0.01 then
      local sDir = seg / sLen
      local tc, dist = ED.closestRayAxis(rayPos, rayDir, g.a, sDir)
      if tc >= -0.3 and tc <= (sLen + 0.3) and dist < bestGripDist then
        bestGripDist = dist
        bestGrip = { axis = g.axis }
      end
    end
  end
  return bestGrip
end

function ED.applyHandleDrag(tgt, rayPos, rayDir, groundHit)
  local h = ED.dragHandle
  if not (h and tgt and rayPos and rayDir) then return end
  if h.axis == "wp" and tgt.points and tgt.points[h.wpIdx] and groundHit then
    local py = ED.snapPosToRoad(groundHit.x, groundHit.y, groundHit.z)
    tgt.points[h.wpIdx] = { x = groundHit.x, y = py, z = groundHit.z }
    ED.dirty = true
    return
  end
  local o = h.orig
  local pivot = vec3(o.posX, o.posY + 0.15, o.posZ)

  if h.axis == "move_x" then
    local tc = ED.closestRayAxis(rayPos, rayDir, pivot, vec3(1, 0, 0))
    tgt.posX = o.posX + (tc - (h.startT or 0))
    if ED.snapY then tgt.posY = ED.snapPosToRoad(tgt.posX, tgt.posY, tgt.posZ) end
  elseif h.axis == "move_z" then
    local tc = ED.closestRayAxis(rayPos, rayDir, pivot, vec3(0, 0, 1))
    tgt.posZ = o.posZ + (tc - (h.startT or 0))
    if ED.snapY then tgt.posY = ED.snapPosToRoad(tgt.posX, tgt.posY, tgt.posZ) end
  elseif h.axis == "move_y" then
    local tc = ED.closestRayAxis(rayPos, rayDir, pivot, vec3(0, 1, 0))
    tgt.posY = o.posY + (tc - (h.startT or 0))
  elseif h.axis == "move_xz" then
    local pHit = ED.intersectRayPlaneY(rayPos, rayDir, pivot.y)
    if pHit then
      local off = h.grabOffset or vec3(0, 0, 0)
      tgt.posX = pHit.x - off.x
      tgt.posZ = pHit.z - off.z
      if ED.snapY then tgt.posY = ED.snapPosToRoad(tgt.posX, tgt.posY, tgt.posZ) end
    end
  elseif h.axis == "yaw" then
    local pHit = ED.intersectRayPlaneY(rayPos, rayDir, pivot.y)
    if pHit then
      local ox, oz = pHit.x - o.posX, pHit.z - o.posZ
      if math.sqrt(ox * ox + oz * oz) > 0.25 then
        local origAng = math.atan(o.dirX or 0, o.dirZ or 1)
        local curAng = math.atan(ox, oz)
        local ang = origAng + (curAng - (h.startAng or curAng))
        if ED.snapYaw and not ac.isKeyDown(ac.KeyIndex.Shift) then
          local step = math.rad(15)
          ang = math.floor((ang / step) + 0.5) * step
        end
        tgt.dirX, tgt.dirZ = math.sin(ang), math.cos(ang)
      end
    end
  elseif h.axis == "left" or h.axis == "right" then
    local pHit = ED.intersectRayPlaneY(rayPos, rayDir, o.posY)
    if pHit then
      local dx, dz = o.dirX, o.dirZ
      local rx, rz = -dz, dx
      local sign = (h.axis == "right") and 1 or -1
      local edgeDist = math.max(1.5, ((pHit.x - o.posX) * rx + (pHit.z - o.posZ) * rz) * sign)
      local newHw = math.max(1.5, math.min(80.0, (o.halfWidth + edgeDist) * 0.5))
      local shift = (newHw - o.halfWidth) * sign
      tgt.halfWidth = newHw
      tgt.posX = o.posX + rx * shift
      tgt.posZ = o.posZ + rz * shift
      if ED.snapY then tgt.posY = ED.snapPosToRoad(tgt.posX, tgt.posY, tgt.posZ) end
    end
  elseif h.axis == "front" or h.axis == "back" then
    local pHit = ED.intersectRayPlaneY(rayPos, rayDir, o.posY)
    if pHit then
      local dx, dz = o.dirX, o.dirZ
      local sign = (h.axis == "front") and 1 or -1
      local edgeDist = math.max(1.0, ((pHit.x - o.posX) * dx + (pHit.z - o.posZ) * dz) * sign)
      local newHl = math.max(1.0, math.min(120.0, (o.halfLength + edgeDist) * 0.5))
      local shift = (newHl - o.halfLength) * sign
      tgt.halfLength = newHl
      tgt.posX = o.posX + dx * shift
      tgt.posZ = o.posZ + dz * shift
      if ED.snapY then tgt.posY = ED.snapPosToRoad(tgt.posX, tgt.posY, tgt.posZ) end
    end
  elseif h.axis == "top" then
    local tc = ED.closestRayAxis(rayPos, rayDir, vec3(o.posX, o.posY, o.posZ), vec3(0, 1, 0))
    tgt.halfHeight = math.max(1.0, math.min(20.0, tc * 0.5))
  end
  ED.dirty = true
end

ED.TOOLS = {}

function ED.TOOLS.alignToRoadTangent(tgt)
  if not (tgt and tgt.posX) then return false end
  local ok, dx, dz = pcall(function()
    if not (ac.worldCoordinateToTrackProgress and ac.trackProgressToWorldCoordinate) then return nil end
    local sp = ac.worldCoordinateToTrackProgress(vec3(tgt.posX, tgt.posY, tgt.posZ))
    if not sp or sp < 0 or sp > 1 then return nil end
    local c = ac.trackProgressToWorldCoordinate(sp)
    if not c or ((c.x - tgt.posX)^2 + (c.z - tgt.posZ)^2) > (35.0 * 35.0) then return nil end
    local p0 = ac.trackProgressToWorldCoordinate((sp - 0.0005) % 1.0)
    local p1 = ac.trackProgressToWorldCoordinate((sp + 0.0005) % 1.0)
    if not (p0 and p1) then return nil end
    local vx, vz = p1.x - p0.x, p1.z - p0.z
    local len = math.sqrt(vx * vx + vz * vz)
    if len < 0.001 then return nil end
    return vx / len, vz / len
  end)
  if ok and dx and dz then
    tgt.dirX, tgt.dirZ = dx, dz
    return true
  end
  return false
end

function ED.TOOLS.syncStartBoxBehindGate(rt)
  if not (rt and rt.startGate) then return false end
  local sg = rt.startGate
  local offset = 5.5
  local bx = sg.posX - sg.dirX * offset
  local bz = sg.posZ - sg.dirZ * offset
  local by = ED.snapPosToRoad(bx, sg.posY, bz)
  rt.startBox = {
    posX = bx, posY = by, posZ = bz,
    dirX = sg.dirX, dirZ = sg.dirZ,
    halfWidth = sg.halfWidth or 12.0,
    halfLength = 4.0
  }
  return true
end

function ED.TOOLS.getRouteDiagnostics(rt)
  if not rt then return nil, false end
  local sg, fg, sb = rt.startGate, rt.finishGate, rt.startBox
  if not (sg and fg) then return "Incomplete route gates", true end
  local spanM = math.sqrt((fg.posX - sg.posX)^2 + (fg.posZ - sg.posZ)^2)
  local spanStr = (spanM >= 1000) and string.format("%.2f km", spanM / 1000.0) or string.format("%d m", math.floor(spanM + 0.5))
  if sb then
    local relFwd = (sb.posX - sg.posX) * sg.dirX + (sb.posZ - sg.posZ) * sg.dirZ
    if relFwd > -0.5 then
      return "WARN: StartBox is ahead of StartGate!", true
    end
    if math.abs(relFwd) < ((sb.halfLength or 4.0) + 0.5) then
      return "WARN: StartBox overlaps StartGate!", true
    end
  end
  return string.format("Direct Span: %s  |  %s", spanStr, rt.isLoop and "Loop" or "P2P"), false
end

function ED.TOOLS.drawGhostPreviews(hitPos)
  if not hitPos then return end
  if ED.toolMode == "span_gate" and ED.spanPtA then
    local a, b = ED.spanPtA, hitPos
    local rx, rz = b.x - a.x, b.z - a.z
    local span = math.sqrt(rx * rx + rz * rz)
    if span > 0.2 then
      local nx, nz = rx / span, rz / span
      local dx, dz = nz, -nx
      local hl = (ED.selKind == "startBox" or ED.selKind == "cutBox") and 4.0 or 0.35
      ED.drawVolumeBox3D((a.x + b.x) * 0.5, (a.y + b.y) * 0.5, (a.z + b.z) * 0.5, dx, dz, span * 0.5, hl, 2.4,
        rgbm(0.22, 0.85, 0.55, 0.28), rgbm(1, 1, 1, 0.95))
    end
  elseif ED.toolMode == "paint_ribbon" and #ED.draftPts >= 1 then
    local a, b = ED.draftPts[#ED.draftPts], hitPos
    local dx, dz = b.x - a.x, b.z - a.z
    local segLen = math.sqrt(dx * dx + dz * dz)
    if segLen > 0.2 then
      ED.drawVolumeBox3D((a.x + b.x) * 0.5, (a.y + b.y) * 0.5, (a.z + b.z) * 0.5, dx / segLen, dz / segLen, 4.0, segLen * 0.5, 1.4,
        rgbm(0.96, 0.65, 0.14, 0.22), rgbm(1.0, 0.85, 0.35, 0.85), true)
    end
  end
end

function ED.handleViewportClick(hitPos, fwd)
  if not hitPos then return end
  if ED.toolMode == "span_gate" then
    local py = ED.snapPosToRoad(hitPos.x, hitPos.y, hitPos.z)
    if not ED.spanPtA then
      ED.spanPtA = { x = hitPos.x, y = py, z = hitPos.z }
      ED.statusMsg = "Span Pt 1 set — click opposite road edge"
      return
    end
    local a = ED.spanPtA
    local rx, rz = hitPos.x - a.x, hitPos.z - a.z
    local span = math.sqrt(rx * rx + rz * rz)
    if span < 1.5 then
      ED.statusMsg = "Span too narrow (< 1.5m) — click wider"
      return
    end
    ED.pushUndo()
    local nx, nz = rx / span, rz / span
    local dx, dz = nz, -nx
    if (dx * (fwd.x or 0) + dz * (fwd.z or 1)) < 0 then dx, dz = -dx, -dz end
    local mx, mz = (a.x + hitPos.x) * 0.5, (a.z + hitPos.z) * 0.5
    local my = ED.snapPosToRoad(mx, (a.y + py) * 0.5, mz)
    local hw = math.max(1.5, math.min(80.0, span * 0.5))
    if ED.selKind == "cutBox" then
      local nextId = 1
      while ED.cutExp3D[nextId] do nextId = nextId + 1 end
      ED.cutExp3D[nextId] = {
        id = nextId, kind = "box", posX = mx, posY = my, posZ = mz,
        dirX = dx, dirZ = dz, halfWidth = hw, halfLength = 6.0, halfHeight = 4.0
      }
      ED.selCutId = nextId
    elseif ED.selKind == "noColBox" then
      local nextId = 1
      while ED.noCol3D[nextId] do nextId = nextId + 1 end
      ED.noCol3D[nextId] = {
        id = nextId, kind = "box", posX = mx, posY = my, posZ = mz,
        dirX = dx, dirZ = dz, halfWidth = hw, halfLength = 6.0, halfHeight = 4.0
      }
      ED.selNoColId = nextId
    else
      local tgt = ED.getSelectedTarget()
      if tgt and tgt.posX then
        tgt.posX, tgt.posY, tgt.posZ, tgt.dirX, tgt.dirZ, tgt.halfWidth = mx, my, mz, dx, dz, hw
      end
    end
    ED.spanPtA = nil
    ED.toolMode = "select"
    ED.statusMsg = string.format("Spanned %s (%.1fm wide)", ED.selKind, hw * 2.0)
  elseif ED.toolMode == "place_gate" then
    ED.pushUndo()
    local py = ED.snapPosToRoad(hitPos.x, hitPos.y, hitPos.z)
    local len = math.sqrt((fwd.x or 0)^2 + (fwd.z or 1)^2)
    local dx, dz = (len > 0.001) and (fwd.x / len) or 0, (len > 0.001) and (fwd.z / len) or 1
    if ED.selKind == "cutBox" then
      local nextId = 1
      while ED.cutExp3D[nextId] do nextId = nextId + 1 end
      ED.cutExp3D[nextId] = {
        id = nextId, kind = "box", posX = hitPos.x, posY = py, posZ = hitPos.z,
        dirX = dx, dirZ = dz, halfWidth = 8.0, halfLength = 8.0, halfHeight = 4.0
      }
      ED.selCutId = nextId
      ED.statusMsg = "Placed CutBox #" .. nextId
    elseif ED.selKind == "noColBox" then
      local nextId = 1
      while ED.noCol3D[nextId] do nextId = nextId + 1 end
      ED.noCol3D[nextId] = {
        id = nextId, kind = "box", posX = hitPos.x, posY = py, posZ = hitPos.z,
        dirX = dx, dirZ = dz, halfWidth = 8.0, halfLength = 8.0, halfHeight = 4.0
      }
      ED.selNoColId = nextId
      ED.statusMsg = "Placed NoColBox #" .. nextId
    else
      local tgt = ED.getSelectedTarget()
      if tgt and tgt.posX then
        tgt.posX, tgt.posY, tgt.posZ, tgt.dirX, tgt.dirZ = hitPos.x, py, hitPos.z, dx, dz
        ED.statusMsg = "Moved " .. ED.selKind
      end
    end
    ED.toolMode = "select"
  elseif ED.toolMode == "paint_ribbon" then
    local py = ED.snapPosToRoad(hitPos.x, hitPos.y, hitPos.z)
    table.insert(ED.draftPts, { x = hitPos.x, y = py, z = hitPos.z })
    ED.statusMsg = string.format("Ribbon point #%d added (click Finish Ribbon)", #ED.draftPts)
  end
end

function ED.emitQuad3D(p1, p2, p3, p4, col)
  render.glSetColor(col)
  render.glVertex(p1); render.glVertex(p2); render.glVertex(p3); render.glVertex(p4)
end

function ED.drawVolumeBox3D(cx, cy, cz, dx, dz, hw, hl, h, fillCol, edgeCol, noArrow)
  local rx, rz, fx, fz = -dz * hw, dx * hw, dx * hl, dz * hl
  local y0, y1 = noArrow and cy or (cy - 0.25), cy + h
  local b1, b2 = vec3(cx - rx - fx, y0, cz - rz - fz), vec3(cx + rx - fx, y0, cz + rz - fz)
  local b3, b4 = vec3(cx + rx + fx, y0, cz + rz + fz), vec3(cx - rx + fx, y0, cz - rz + fz)
  local t1, t2 = vec3(b1.x, y1, b1.z), vec3(b2.x, y1, b2.z)
  local t3, t4 = vec3(b3.x, y1, b3.z), vec3(b4.x, y1, b4.z)
  render.glBegin(render.GLPrimitiveType.Quads)
  ED.emitQuad3D(b1, b2, t2, t1, fillCol); ED.emitQuad3D(b2, b3, t3, t2, fillCol)
  ED.emitQuad3D(b3, b4, t4, t3, fillCol); ED.emitQuad3D(b4, b1, t1, t4, fillCol); ED.emitQuad3D(t1, t2, t3, t4, fillCol)
  render.glEnd()
  render.glBegin(render.GLPrimitiveType.Lines)
  render.glSetColor(edgeCol)
  render.glVertex(b1); render.glVertex(b2); render.glVertex(b2); render.glVertex(b3)
  render.glVertex(b3); render.glVertex(b4); render.glVertex(b4); render.glVertex(b1)
  render.glVertex(t1); render.glVertex(t2); render.glVertex(t2); render.glVertex(t3)
  render.glVertex(t3); render.glVertex(t4); render.glVertex(t4); render.glVertex(t1)
  render.glVertex(b1); render.glVertex(t1); render.glVertex(b2); render.glVertex(t2)
  render.glVertex(b3); render.glVertex(t3); render.glVertex(b4); render.glVertex(t4)
  if not noArrow then
    local arrowY = cy + 0.35
    local tipX, tipZ = cx + dx * (hl + 3.5), cz + dz * (hl + 3.5)
    local wingBackX, wingBackZ = cx + dx * (hl + 2.1), cz + dz * (hl + 2.1)
    local sideX, sideZ = -dz * 1.1, dx * 1.1
    render.glVertex(vec3(cx, arrowY, cz)); render.glVertex(vec3(tipX, arrowY, tipZ))
    render.glVertex(vec3(tipX, arrowY, tipZ)); render.glVertex(vec3(wingBackX + sideX, arrowY, wingBackZ + sideZ))
    render.glVertex(vec3(tipX, arrowY, tipZ)); render.glVertex(vec3(wingBackX - sideX, arrowY, wingBackZ - sideZ))
    render.glSetColor(rgbm(1.0, 1.0, 1.0, 0.98))
    render.glVertex(vec3(b3.x, cy + 0.08, b3.z)); render.glVertex(vec3(b4.x, cy + 0.08, b4.z))
  end
  render.glEnd()
end

function ED.draw3D()
  if not ED.visible or not (render and render.glBegin) then return end

  render.setBlendMode(render.BlendMode.AlphaBlend)
  render.setCullMode(render.CullMode.None)
  render.setDepthMode(render.DepthMode.ReadOnly)

  for rId, rt in pairs(ED.routes) do
    local isSelRt = (rId == ED.selRouteId)
    if rt.startBox then
      local b, sel = rt.startBox, (isSelRt and ED.selKind == "startBox")
      ED.drawVolumeBox3D(b.posX, b.posY, b.posZ, b.dirX, b.dirZ, b.halfWidth or 12, b.halfLength or 4, 2.0,
        rgbm(1.0, 0.85, 0.15, sel and 0.34 or 0.16), sel and rgbm(1, 1, 1, 1) or rgbm(1.0, 0.85, 0.15, 0.85))
    end
    if rt.isLoop and rt.startGate then
      local g, sel = rt.startGate, (isSelRt and ED.selKind == "startGate")
      ED.drawVolumeBox3D(g.posX, g.posY, g.posZ, g.dirX, g.dirZ, g.halfWidth or 12, 0.35, 3.0,
        rgbm(0.18, 0.88, 0.95, sel and 0.40 or 0.20), sel and rgbm(1, 1, 1, 1) or rgbm(0.25, 0.96, 1.0, 0.90))
    else
      if rt.startGate then
        local g, sel = rt.startGate, (isSelRt and ED.selKind == "startGate")
        ED.drawVolumeBox3D(g.posX, g.posY, g.posZ, g.dirX, g.dirZ, g.halfWidth or 12, 0.35, 3.0,
          rgbm(0.18, 0.95, 0.40, sel and 0.38 or 0.18), sel and rgbm(1, 1, 1, 1) or rgbm(0.20, 0.95, 0.40, 0.85))
      end
      if rt.finishGate then
        local g, sel = rt.finishGate, (isSelRt and ED.selKind == "finishGate")
        ED.drawVolumeBox3D(g.posX, g.posY, g.posZ, g.dirX, g.dirZ, g.halfWidth or 12, 0.35, 3.0,
          rgbm(1.0, 0.22, 0.28, sel and 0.38 or 0.18), sel and rgbm(1, 1, 1, 1) or rgbm(1.0, 0.25, 0.30, 0.85))
      end
    end
    local rMode = string.upper(rt.routeMode or "DEFAULT")
    if rMode == "DRAG" and rt.startGate then
      local sg = rt.startGate
      for _, trap in ipairs({ { dist = 200.0, col = rgbm(1.0, 0.72, 0.15, 0.92), fill = rgbm(1.0, 0.72, 0.15, 0.18) },
                              { dist = 400.0, col = rgbm(0.20, 0.95, 0.45, 0.95), fill = rgbm(0.20, 0.95, 0.45, 0.20) } }) do
        local tx, tz = sg.posX + sg.dirX * trap.dist, sg.posZ + sg.dirZ * trap.dist
        local ty = ED.snapPosToRoad(tx, sg.posY, tz)
        ED.drawVolumeBox3D(tx, ty, tz, sg.dirX, sg.dirZ, sg.halfWidth or 12, 0.25, 2.2, trap.fill, trap.col, true)
      end
    end
    if rt.checkpoints then
      local isDriftRt = (rMode == "DRIFT")
      for idx, cp in ipairs(rt.checkpoints) do
        local sel = (isSelRt and ED.selKind == "checkpoint" and ED.selCpIdx == idx)
        local fillCol = isDriftRt and rgbm(0.15, 0.90, 0.85, sel and 0.42 or 0.22) or rgbm(1.0, 0.62, 0.12, sel and 0.40 or 0.20)
        local edgeCol = sel and rgbm(1, 1, 1, 1) or (isDriftRt and rgbm(0.25, 1.0, 0.92, 0.95) or rgbm(1.0, 0.72, 0.20, 0.90))
        ED.drawVolumeBox3D(cp.posX, cp.posY, cp.posZ, cp.dirX, cp.dirZ, cp.halfWidth or 12, isDriftRt and 1.2 or 0.35, isDriftRt and 1.8 or 2.8, fillCol, edgeCol, isDriftRt)
      end
    end
  end

  for id, cb in pairs(ED.cutExp3D) do
    local sel = (ED.selCutId == id)
    if cb.kind == "ribbon" and cb.points and #cb.points >= 2 then
      local hw = (cb.width or 8.0) * 0.5
      for i = 1, #cb.points - 1 do
        local a, b = cb.points[i], cb.points[i + 1]
        local dx, dz = b.x - a.x, b.z - a.z
        local segLen = math.sqrt(dx * dx + dz * dz)
        if segLen > 0.1 then
          ED.drawVolumeBox3D((a.x + b.x) * 0.5, (a.y + b.y) * 0.5, (a.z + b.z) * 0.5, dx / segLen, dz / segLen, hw, segLen * 0.5, 1.6,
            rgbm(0.15, 0.85, 1.0, sel and 0.34 or 0.16), sel and rgbm(1, 1, 1, 1) or rgbm(0.20, 0.92, 1.0, 0.85))
        end
      end
    elseif cb.posX then
      ED.drawVolumeBox3D(cb.posX, cb.posY, cb.posZ, cb.dirX, cb.dirZ, cb.halfWidth or 10, cb.halfLength or 10, (cb.halfHeight or 4) * 2.0,
        rgbm(0.15, 0.85, 1.0, sel and 0.34 or 0.16), sel and rgbm(1, 1, 1, 1) or rgbm(0.20, 0.92, 1.0, 0.85))
    end
  end

  for id, nc in pairs(ED.noCol3D) do
    local sel = (ED.selNoColId == id and (ED.selKind == "noColBox" or ED.selKind == "noColRibbon"))
    if nc.kind == "ribbon" and nc.points and #nc.points >= 2 then
      local hw = (nc.width or 8.0) * 0.5
      for i = 1, #nc.points - 1 do
        local a, b = nc.points[i], nc.points[i + 1]
        local dx, dz = b.x - a.x, b.z - a.z
        local segLen = math.sqrt(dx * dx + dz * dz)
        if segLen > 0.1 then
          ED.drawVolumeBox3D((a.x + b.x) * 0.5, (a.y + b.y) * 0.5, (a.z + b.z) * 0.5, dx / segLen, dz / segLen, hw, segLen * 0.5, 1.8,
            rgbm(0.75, 0.28, 1.0, sel and 0.34 or 0.16), sel and rgbm(1, 1, 1, 1) or rgbm(0.84, 0.42, 1.0, 0.88))
        end
      end
    elseif nc.posX then
      ED.drawVolumeBox3D(nc.posX, nc.posY, nc.posZ, nc.dirX, nc.dirZ, nc.halfWidth or 10, nc.halfLength or 10, (nc.halfHeight or 4) * 2.0,
        rgbm(0.75, 0.28, 1.0, sel and 0.34 or 0.16), sel and rgbm(1, 1, 1, 1) or rgbm(0.84, 0.42, 1.0, 0.88))
    end
  end

  if #ED.draftPts >= 1 then
    for i = 1, #ED.draftPts - 1 do
      local a, b = ED.draftPts[i], ED.draftPts[i + 1]
      local dx, dz = b.x - a.x, b.z - a.z
      local segLen = math.sqrt(dx * dx + dz * dz)
      if segLen > 0.1 then
        ED.drawVolumeBox3D((a.x + b.x) * 0.5, (a.y + b.y) * 0.5, (a.z + b.z) * 0.5, dx / segLen, dz / segLen, 4.0, segLen * 0.5, 1.4,
          rgbm(0.96, 0.65, 0.14, 0.30), rgbm(1.0, 0.80, 0.25, 0.95))
      end
    end
  end

  local hitPos = ED.raycastCursorToGround()
  ED.TOOLS.drawGhostPreviews(hitPos)
  ED.GIZMO.draw(ED.getSelectedTarget())
  ED.GIZMO.drawCursorCrosshair(hitPos)
end

ED.GIZMO = {
  armLen = 2.2,
  ringR = 1.9,
  wht = rgbm(1, 1, 1, 1),
  colX = rgbm(0.95, 0.22, 0.28, 0.95),
  colY = rgbm(0.22, 0.92, 0.42, 0.95),
  colZ = rgbm(0.22, 0.62, 1.00, 0.95),
  colYaw = rgbm(0.96, 0.65, 0.14, 0.90),
  colCursor = rgbm(0.35, 0.85, 1.0, 0.95),
  _ctx = {}
}

function ED.GIZMO.drawCursorCrosshair(hitPos)
  if not hitPos then return end
  local c = ED.GIZMO.colCursor
  ED.drawVolumeBox3D(hitPos.x, hitPos.y + 0.03, hitPos.z, 1, 0, 0.015, 0.36, 0.02, c, c, true)
  ED.drawVolumeBox3D(hitPos.x, hitPos.y + 0.03, hitPos.z, 0, 1, 0.015, 0.36, 0.02, c, c, true)
end

function ED.GIZMO.drawTriad(ctx)
  local g, px, py, pz, hot = ED.GIZMO, ctx.px, ctx.py, ctx.pz, ctx.hotAx
  local arm, wht = g.armLen, g.wht
  ED.drawVolumeBox3D(px + 0.65, py, pz + 0.65, 0, 1, 0.38, 0.38, 0.03,
    (hot == "move_xz") and rgbm(1, 1, 1, 0.65) or rgbm(0.96, 0.78, 0.18, 0.42), wht, true)
  local cX = (hot == "move_x") and wht or g.colX
  local cY = (hot == "move_y") and wht or g.colY
  local cZ = (hot == "move_z") and wht or g.colZ
  ED.drawVolumeBox3D(px + arm * 0.5, py, pz, 1, 0, 0.03, arm * 0.5, 0.05, cX, cX, true)
  ED.drawVolumeBox3D(px + arm, py - 0.04, pz, 1, 0, 0.11, 0.15, 0.13, cX, wht, true)
  ED.drawVolumeBox3D(px, py, pz, 0, 1, 0.03, 0.03, arm, cY, cY, true)
  ED.drawVolumeBox3D(px, py + arm, pz, 0, 1, 0.11, 0.11, 0.22, cY, wht, true)
  ED.drawVolumeBox3D(px, py, pz + arm * 0.5, 0, 1, 0.03, arm * 0.5, 0.05, cZ, cZ, true)
  ED.drawVolumeBox3D(px, py - 0.04, pz + arm, 0, 1, 0.11, 0.15, 0.13, cZ, wht, true)
end

function ED.GIZMO.drawYawRing(ctx)
  local g = ED.GIZMO
  local col = (ctx.hotAx == "yaw") and g.wht or g.colYaw
  for s = 0, 23 do
    local a1, a2 = (s / 24) * math.pi * 2, ((s + 1) / 24) * math.pi * 2
    local x1, z1 = ctx.px + math.sin(a1) * g.ringR, ctx.pz + math.cos(a1) * g.ringR
    local x2, z2 = ctx.px + math.sin(a2) * g.ringR, ctx.pz + math.cos(a2) * g.ringR
    local sl = math.sqrt((x2 - x1)^2 + (z2 - z1)^2)
    if sl > 0.01 then
      ED.drawVolumeBox3D((x1 + x2) * 0.5, ctx.py, (z1 + z2) * 0.5, (x2 - x1) / sl, (z2 - z1) / sl, 0.025, sl * 0.5, 0.04, col, col, true)
    end
  end
end

function ED.GIZMO.drawWallGrips(ctx)
  local tgt, hot, wht = ctx.tgt, ctx.hotAx, ED.GIZMO.wht
  local dx, dz = tgt.dirX or 0, tgt.dirZ or 1
  local rx, rz = -dz, dx
  local hw = tgt.halfWidth or 12.0
  local hl = (ED.selKind == "startGate" or ED.selKind == "finishGate") and 0.4 or (tgt.halfLength or 4.0)
  local fullH = (tgt.halfHeight and (tgt.halfHeight * 2.0)) or ((ED.selKind == "startBox") and 2.0 or 3.0)
  local wy = tgt.posY + math.min(0.9, fullH * 0.45)
  ED.drawVolumeBox3D(tgt.posX - rx * hw, wy, tgt.posZ - rz * hw, dx, dz, 0.04, math.min(hl, 1.2), 0.12, (hot == "left") and wht or rgbm(1, 0.35, 0.4, 0.95), wht, true)
  ED.drawVolumeBox3D(tgt.posX + rx * hw, wy, tgt.posZ + rz * hw, dx, dz, 0.04, math.min(hl, 1.2), 0.12, (hot == "right") and wht or rgbm(1, 0.35, 0.4, 0.95), wht, true)
  if ED.selKind == "startBox" or ED.selKind == "cutBox" or ED.selKind == "noColBox" then
    ED.drawVolumeBox3D(tgt.posX + dx * hl, wy, tgt.posZ + dz * hl, rx, rz, 0.04, math.min(hw, 1.5), 0.12, (hot == "front") and wht or rgbm(0.35, 0.72, 1, 0.95), wht, true)
    ED.drawVolumeBox3D(tgt.posX - dx * hl, wy, tgt.posZ - dz * hl, rx, rz, 0.04, math.min(hw, 1.5), 0.12, (hot == "back") and wht or rgbm(0.35, 0.72, 1, 0.95), wht, true)
  end
  if ED.selKind == "cutBox" or ED.selKind == "noColBox" then
    ED.drawVolumeBox3D(tgt.posX, tgt.posY + fullH, tgt.posZ, rx, rz, 0.04, math.min(hw, 1.5), 0.10, (hot == "top") and wht or rgbm(0.35, 0.96, 0.62, 0.95), wht, true)
  end
end

function ED.GIZMO.draw(tgt)
  if not tgt then return end
  if tgt.kind == "ribbon" and tgt.points then
    for idx, p in ipairs(tgt.points) do
      local hot = (ED.hoveredAxis == "wp" and ED.hoveredWpIdx == idx)
        or (ED.dragHandle and ED.dragHandle.axis == "wp" and ED.dragHandle.wpIdx == idx)
      ED.drawVolumeBox3D(p.x, p.y, p.z, 0, 1, hot and 0.45 or 0.30, hot and 0.45 or 0.30, 0.9,
        hot and rgbm(1, 1, 1, 0.85) or UI_ED.accent, ED.GIZMO.wht)
    end
    return
  end
  if not tgt.posX then return end
  local ctx = ED.GIZMO._ctx
  ctx.tgt, ctx.px, ctx.py, ctx.pz = tgt, tgt.posX, tgt.posY + 0.25, tgt.posZ
  ctx.hotAx = (ED.dragHandle and ED.dragHandle.axis) or ED.hoveredAxis
  ED.GIZMO.drawTriad(ctx)
  ED.GIZMO.drawYawRing(ctx)
  ED.GIZMO.drawWallGrips(ctx)
end
function UI_ED.isHov(x, y, w, h)
  local mp = ui.mousePos()
  return mp.x >= x and mp.x <= (x + w) and mp.y >= y and mp.y <= (y + h)
end

function UI_ED.btn(pos, sz, lbl, tone)
  local hov = UI_ED.isHov(pos.x, pos.y, sz.x, sz.y)
  local bg, bd, tx = UI_ED.card, UI_ED.border, UI_ED.text
  if tone == "active" then bg, bd, tx = UI_ED.accentDim, UI_ED.accent, UI_ED.accent
  elseif tone == "amber" then bg, bd, tx = UI_ED.amberDim, UI_ED.amber, UI_ED.amber
  elseif tone == "danger" then bg, bd, tx = rgbm(0.92, 0.28, 0.36, 0.22), UI_ED.red, UI_ED.red
  elseif hov then bd, tx = UI_ED.accent, UI_ED.accent end
  ui.drawRectFilled(pos, pos + sz, bg, 3)
  ui.drawRect(pos, pos + sz, bd, 3, (tone == "active" or hov) and 1.2 or 1.0)
  ui.pushFont(ui.Font.Small)
  local m = ui.measureText(lbl)
  ui.setCursor(pos + vec2(math.max(4, math.floor((sz.x - m.x) * 0.5)), math.max(2, math.floor((sz.y - m.y) * 0.5))))
  ui.textColored(lbl, tx)
  ui.popFont()
  return hov and ui.mouseClicked(ui.MouseButton.Left)
end

function ED.trySelectVolumeInViewport(rayPos, rayDir)
  if not (rayPos and rayDir) then return false end
  local bestT, bestSel = 600.0, nil
  for rId, rt in pairs(ED.routes) do
    if rt.startBox then
      local b = rt.startBox
      local t = ED.intersectRayOBB(rayPos, rayDir, b.posX, b.posY, b.posZ, b.dirX, b.dirZ, b.halfWidth or 12, b.halfLength or 4, 2.0)
      if t and t < bestT then bestT, bestSel = t, { routeId = rId, kind = "startBox" } end
    end
    if rt.startGate then
      local g = rt.startGate
      local t = ED.intersectRayOBB(rayPos, rayDir, g.posX, g.posY, g.posZ, g.dirX, g.dirZ, g.halfWidth or 12, 0.8, 3.0)
      if t and t < bestT then bestT, bestSel = t, { routeId = rId, kind = "startGate" } end
    end
    if (not rt.isLoop) and rt.finishGate then
      local g = rt.finishGate
      local t = ED.intersectRayOBB(rayPos, rayDir, g.posX, g.posY, g.posZ, g.dirX, g.dirZ, g.halfWidth or 12, 0.8, 3.0)
      if t and t < bestT then bestT, bestSel = t, { routeId = rId, kind = "finishGate" } end
    end
    if rt.checkpoints then
      for idx, cp in ipairs(rt.checkpoints) do
        local t = ED.intersectRayOBB(rayPos, rayDir, cp.posX, cp.posY, cp.posZ, cp.dirX, cp.dirZ, cp.halfWidth or 12, 0.8, 2.8)
        if t and t < bestT then bestT, bestSel = t, { routeId = rId, kind = "checkpoint", cpIdx = idx } end
      end
    end
  end
  for id, cb in pairs(ED.cutExp3D) do
    if cb.kind == "box" and cb.posX then
      local t = ED.intersectRayOBB(rayPos, rayDir, cb.posX, cb.posY, cb.posZ, cb.dirX, cb.dirZ, cb.halfWidth or 10, cb.halfLength or 10, (cb.halfHeight or 4) * 2.0)
      if t and t < bestT then bestT, bestSel = t, { cutId = id, kind = "cutBox" } end
    end
  end
  for id, nc in pairs(ED.noCol3D) do
    if nc.kind == "box" and nc.posX then
      local t = ED.intersectRayOBB(rayPos, rayDir, nc.posX, nc.posY, nc.posZ, nc.dirX, nc.dirZ, nc.halfWidth or 10, nc.halfLength or 10, (nc.halfHeight or 4) * 2.0)
      if t and t < bestT then bestT, bestSel = t, { noColId = id, kind = "noColBox" } end
    end
  end
  if bestSel then
    if bestSel.cutId then
      ED.selCutId = bestSel.cutId
      ED.selKind = bestSel.kind
      ED.statusMsg = "Selected CutBox #" .. tostring(bestSel.cutId)
    elseif bestSel.noColId then
      ED.selNoColId = bestSel.noColId
      ED.selKind = bestSel.kind
      ED.statusMsg = "Selected NoColBox #" .. tostring(bestSel.noColId)
    else
      ED.selRouteId = bestSel.routeId
      ED.selKind = bestSel.kind
      if bestSel.cpIdx then ED.selCpIdx = bestSel.cpIdx end
      ED.statusMsg = "Selected " .. bestSel.routeId .. " / " .. bestSel.kind .. (bestSel.cpIdx and (" #" .. bestSel.cpIdx) or "")
    end
    return true
  end
  return false
end

function ED.updateHandles(hitPos)
  local tgt = ED.getSelectedTarget()
  local rayPos, rayDir = ED.getMouseRay()
  if ED.dragHandle then
    if ED.mouse.lDown then
      ED.applyHandleDrag(tgt, rayPos, rayDir, hitPos)
    else
      ED.dragHandle = nil
    end
    return true
  end

  ED.hoveredAxis, ED.hoveredWpIdx = nil, nil
  local picked = ED.pickGizmoPart(rayPos, rayDir, tgt)
  if picked then
    ED.hoveredAxis, ED.hoveredWpIdx = picked.axis, picked.wpIdx
    if ED.mouse.lClicked then
      ED.pushUndo()
      picked.orig = ED.deepCopy(tgt)
      ED.dragHandle = picked
      return true
    end
  elseif ED.toolMode == "select" and ED.mouse.lClicked then
    if ED.trySelectVolumeInViewport(rayPos, rayDir) then
      return true
    end
  end
  return false
end

function UI_ED.drawTopToolbar(vSz)
  local barH = 34
  ui.drawRectFilled(vec2(0, 0), vec2(vSz.x, barH), UI_ED.header, 0)
  ui.drawLine(vec2(0, barH), vec2(vSz.x, barH), UI_ED.border, 1.2)

  ui.pushFont(ui.Font.Main)
  ui.setCursor(vec2(12, 7))
  ui.textColored("[RACE] 3D SPATIAL EDITOR", UI_ED.accent)
  ui.popFont()

  local x = 212
  local camLbl = not CAM.active and "Cam: Off" or (CAM.mode == "orbit" and "Cam: RTS" or "Cam: Fly")
  if UI_ED.btn(vec2(x, 5), vec2(84, 24), camLbl, CAM.active and "active" or nil) then
    if not CAM.active then
      CAM.focusOnTarget()
      CAM.mode = "orbit"
      CAM.active = true
    elseif CAM.mode == "orbit" then
      CAM.mode = "fly"
      CAM.flyPos = CAM.pivot + vec3(0, 12, -12)
    else
      CAM.release()
    end
  end
  x = x + 90

  if UI_ED.btn(vec2(x, 5), vec2(68, 24), "Select", ED.toolMode == "select" and "active" or nil) then
    ED.toolMode = "select"; ED.draftPts = {}; ED.spanPtA = nil
  end
  x = x + 72

  if UI_ED.btn(vec2(x, 5), vec2(80, 24), "2-Pt Span", ED.toolMode == "span_gate" and "amber" or nil) then
    ED.toolMode = "span_gate"; ED.spanPtA = nil; ED.draftPts = {}
    ED.statusMsg = "Click left curb, then right curb to span " .. ED.selKind
  end
  x = x + 84

  if UI_ED.btn(vec2(x, 5), vec2(82, 24), "Place Obj", ED.toolMode == "place_gate" and "active" or nil) then
    ED.toolMode = "place_gate"; ED.spanPtA = nil
  end
  x = x + 86

  if UI_ED.btn(vec2(x, 5), vec2(96, 24), "Paint Ribbon", ED.toolMode == "paint_ribbon" and "amber" or nil) then
    ED.toolMode = "paint_ribbon"; ED.draftPts = {}
    ED.statusMsg = "Left-click road points for CutRibbon"
  end
  x = x + 102

  if UI_ED.btn(vec2(x, 5), vec2(74, 24), ED.snapY and "[x] Snap Y" or "[ ] Snap Y", ED.snapY and "active" or nil) then
    ED.snapY = not ED.snapY
  end
  x = x + 78

  if UI_ED.btn(vec2(x, 5), vec2(72, 24), ED.snapYaw and "[x] 15 deg" or "[ ] 15 deg", ED.snapYaw and "active" or nil) then
    ED.snapYaw = not ED.snapYaw
  end
  x = x + 78

  if UI_ED.btn(vec2(x, 5), vec2(56, 24), "Undo", nil) then
    ED.applyUndoRedo(ED.undoStack, ED.redoStack)
  end
  x = x + 60

  if UI_ED.btn(vec2(x, 5), vec2(56, 24), "Redo", nil) then
    ED.applyUndoRedo(ED.redoStack, ED.undoStack)
  end
  x = x + 64

  if UI_ED.btn(vec2(x, 5), vec2(114, 24), ED.dirty and "SAVE & SYNC *" or "Save & Sync", ED.dirty and "amber" or "active") then
    ED.saveAllToServer()
  end

  if UI_ED.btn(vec2(vSz.x - 74, 5), vec2(64, 24), "Exit [X]", "danger") then
    ED.visible = false
    CAM.release()
  end
end

function UI_ED.drawInspectorPanel(vSz)
  local px, py, pw, ph = vSz.x - ED.panelW - 10, 44, ED.panelW, vSz.y - 54
  ED.panelPos = vec2(px, py)
  ui.drawRectFilled(vec2(px, py), vec2(px + pw, py + ph), UI_ED.bg, 4)
  ui.drawRect(vec2(px, py), vec2(px + pw, py + ph), UI_ED.border, 4, 1.2)

  local ix, iw, y = px + 10, pw - 20, py + 10
  ui.pushFont(ui.Font.Small)
  local trkSplitLabels = { AUTO = "Auto", CP = "3D CPs", SPLINE = "9 Spline" }
  local trkSplitNext = { AUTO = "CP", CP = "SPLINE", SPLINE = "AUTO" }
  local curTrkSp = string.upper(ED.trackSplitMode or "AUTO")
  if UI_ED.btn(vec2(ix, y), vec2(iw, 20), "Track Splits: " .. (trkSplitLabels[curTrkSp] or "Auto"), (curTrkSp ~= "AUTO") and "amber" or nil) then
    local nxtTrkSp = trkSplitNext[curTrkSp] or "AUTO"
    ED.trackSplitMode = nxtTrkSp
    ac.sendChatMessage("/setmode splits " .. nxtTrkSp)
    ED.statusMsg = "Track splits -> " .. (trkSplitLabels[nxtTrkSp] or nxtTrkSp)
  end
  y = y + 24

  ui.setCursor(vec2(ix, y)); ui.textColored("1. ROUTE & TRIGGER OUTLINER", UI_ED.accent)
  y = y + 18

  local rx = ix
  for rId, _ in pairs(ED.routes) do
    local bw = math.min(110, math.max(58, ui.measureText(rId).x + 14))
    if UI_ED.btn(vec2(rx, y), vec2(bw, 20), rId, (ED.selRouteId == rId) and "active" or nil) then
      ED.selRouteId = rId; ED.selKind = "startBox"; CAM.focusOnTarget()
    end
    rx = rx + bw + 4
    if rx + 60 > ix + iw then break end
  end
  y = y + 26

  ui.setCursor(vec2(ix, y))
  local nIn = ui.inputText("##newRouteId", ED.newRouteDraft, ui.InputTextFlags.None, vec2(iw - 84, 20))
  if nIn ~= nil then ED.newRouteDraft = string.gsub(nIn, "[^%w_%-]", "_") end
  if UI_ED.btn(vec2(ix + iw - 80, y), vec2(80, 20), "+ New Route", "active") and ED.newRouteDraft ~= "" then
    ED.pushUndo()
    local car = ac.getCar(0)
    local p = (car and car.position) or CAM.pivot
    ED.routes[ED.newRouteDraft] = {
      routeId = ED.newRouteDraft, routeMode = "DEFAULT", splitMode = "INHERIT", isLoop = false,
      startBox = { posX = p.x, posY = p.y, posZ = p.z, dirX = 0, dirZ = 1, halfWidth = 12, halfLength = 4 },
      startGate = { posX = p.x, posY = p.y, posZ = p.z + 5, dirX = 0, dirZ = 1, halfWidth = 12 },
      finishGate = { posX = p.x, posY = p.y, posZ = p.z + 50, dirX = 0, dirZ = 1, halfWidth = 12 }
    }
    ED.selRouteId = ED.newRouteDraft; ED.selKind = "startBox"; CAM.focusOnTarget()
  end
  y = y + 25

  local curRt = ED.selRouteId and ED.routes[ED.selRouteId] or nil
  if curRt and curRt.isLoop and ED.selKind == "finishGate" then
    ED.selKind = "startGate"
  end

  -- Route trigger volume buttons
  if curRt and curRt.isLoop then
    local bW = math.floor((iw - 4) / 2)
    if UI_ED.btn(vec2(ix, y), vec2(bW, 22), "StartBox (Grid)", (ED.selKind == "startBox") and "amber" or nil) then ED.selKind = "startBox"; CAM.focusOnTarget() end
    if UI_ED.btn(vec2(ix + bW + 4, y), vec2(iw - bW - 4, 22), "Start/Finish Gate", (ED.selKind == "startGate") and "active" or nil) then ED.selKind = "startGate"; CAM.focusOnTarget() end
  else
    local tW = math.floor((iw - 8) / 3)
    if UI_ED.btn(vec2(ix, y), vec2(tW, 22), "StartBox", (ED.selKind == "startBox") and "amber" or nil) then ED.selKind = "startBox"; CAM.focusOnTarget() end
    if UI_ED.btn(vec2(ix + tW + 4, y), vec2(tW, 22), "StartGate", (ED.selKind == "startGate") and "active" or nil) then ED.selKind = "startGate"; CAM.focusOnTarget() end
    if UI_ED.btn(vec2(ix + (tW + 4) * 2, y), vec2(iw - (tW + 4) * 2, 22), "FinishGate", (ED.selKind == "finishGate") and "danger" or nil) then ED.selKind = "finishGate"; CAM.focusOnTarget() end
  end
  y = y + 25
  if curRt then
    curRt.checkpoints = curRt.checkpoints or {}
    local isDriftRt = (string.upper(curRt.routeMode or "DEFAULT") == "DRIFT")
    local addLbl = isDriftRt and ("+ Clip Zone (#" .. (#curRt.checkpoints + 1) .. ")") or ("+ Add CP (#" .. (#curRt.checkpoints + 1) .. ")")
    local delLbl = isDriftRt and "Del Clip" or "Del CP"
    local pillPrefix = isDriftRt and "CL#" or "CP#"
    local halfW = math.floor((iw - 4) / 2)
    if UI_ED.btn(vec2(ix, y), vec2(halfW, 20), addLbl, isDriftRt and "active" or "amber") then
      ED.pushUndo()
      local hitPos, fwd = ED.raycastCursorToGround()
      local p = hitPos or CAM.pivot
      local dx, dz = (fwd and fwd.x) or 0, (fwd and fwd.z) or 1
      table.insert(curRt.checkpoints, { posX = p.x, posY = p.y, posZ = p.z, dirX = dx, dirZ = dz, halfWidth = isDriftRt and 8.0 or 12.0 })
      ED.selKind = "checkpoint"
      ED.selCpIdx = #curRt.checkpoints
      ED.statusMsg = (isDriftRt and "Added Clipping Zone #" or "Added Checkpoint #") .. ED.selCpIdx
    end
    if UI_ED.btn(vec2(ix + halfW + 4, y), vec2(iw - halfW - 4, 20), delLbl, (#curRt.checkpoints > 0 and ED.selKind == "checkpoint") and "danger" or nil) then
      if #curRt.checkpoints > 0 and ED.selKind == "checkpoint" and curRt.checkpoints[ED.selCpIdx] then
        ED.pushUndo()
        table.remove(curRt.checkpoints, ED.selCpIdx)
        ED.selCpIdx = math.max(1, math.min(#curRt.checkpoints, ED.selCpIdx))
        if #curRt.checkpoints == 0 then ED.selKind = "startBox" end
        ED.statusMsg = isDriftRt and "Deleted clipping zone" or "Deleted checkpoint"
      end
    end
    y = y + 23
    if #curRt.checkpoints > 0 then
      local cpx = ix
      for idx = 1, #curRt.checkpoints do
        if UI_ED.btn(vec2(cpx, y), vec2(46, 19), pillPrefix .. idx, (ED.selKind == "checkpoint" and ED.selCpIdx == idx) and "amber" or nil) then
          ED.selKind = "checkpoint"; ED.selCpIdx = idx; CAM.focusOnTarget()
        end
        cpx = cpx + 50
        if cpx + 46 > ix + iw then cpx = ix; y = y + 22 end
      end
      y = y + 23
    end
    if UI_ED.btn(vec2(ix, y), vec2(iw, 20), "Delete Route [" .. ED.selRouteId .. "]", "danger") then
      local delId = ED.selRouteId
      ED.pushUndo()
      ED.routes[delId] = nil
      ED.queueCmd("!routedel|" .. delId)
      local nextRt = next(ED.routes)
      ED.selRouteId = nextRt or "default"
      ED.selKind = "startBox"
      ED.statusMsg = "Deleted route: " .. delId
    end
    y = y + 24
  end

  ui.setCursor(vec2(ix, y)); ui.textColored("2. 3D CUT-EXCEPTION ZONES (BOX & RIBBON)", UI_ED.accent)
  y = y + 18
  local hW = math.floor((iw - 4) / 2)
  if UI_ED.btn(vec2(ix, y), vec2(hW, 21), "+ Add CutBox", "active") then ED.selKind = "cutBox"; ED.toolMode = "place_gate"; ED.statusMsg = "Click on road to place CutBox" end
  if #ED.draftPts >= 1 then
    local finW = math.floor((iw - hW - 8) * 0.68)
    local undoW = (iw - hW - 8) - finW
    if #ED.draftPts >= 2 then
      if UI_ED.btn(vec2(ix + hW + 4, y), vec2(finW, 21), "Finish (" .. #ED.draftPts .. ")", "amber") then
        ED.pushUndo()
        if ED.selKind == "noColRibbon" then
          local nextId = 1
          while ED.noCol3D[nextId] do nextId = nextId + 1 end
          ED.noCol3D[nextId] = { id = nextId, kind = "ribbon", width = 8.0, points = ED.deepCopy(ED.draftPts) }
          ED.selNoColId = nextId; ED.statusMsg = "Created NoColRibbon #" .. nextId
        else
          local nextId = 1
          while ED.cutExp3D[nextId] do nextId = nextId + 1 end
          ED.cutExp3D[nextId] = { id = nextId, kind = "ribbon", width = 8.0, points = ED.deepCopy(ED.draftPts) }
          ED.selKind = "cutRibbon"; ED.selCutId = nextId; ED.statusMsg = "Created CutRibbon #" .. nextId
        end
        ED.draftPts = {}; ED.toolMode = "select"
      end
    else
      UI_ED.btn(vec2(ix + hW + 4, y), vec2(finW, 21), "1 pt set...", nil)
    end
    if UI_ED.btn(vec2(ix + hW + 8 + finW, y), vec2(undoW, 21), "Undo Pt", nil) then
      table.remove(ED.draftPts)
      ED.statusMsg = "Ribbon points: " .. #ED.draftPts
    end
  else
    if UI_ED.btn(vec2(ix + hW + 4, y), vec2(iw - hW - 4, 21), "+ Paint Ribbon", "amber") then ED.selKind = "cutRibbon"; ED.toolMode = "paint_ribbon"; ED.draftPts = {} end
  end
  y = y + 24

  if UI_ED.btn(vec2(ix, y), vec2(hW, 20), "+ NoCol Box", "active") then ED.selKind = "noColBox"; ED.toolMode = "place_gate"; ED.statusMsg = "Click on pit/grid to place NoColBox" end
  if UI_ED.btn(vec2(ix + hW + 4, y), vec2(iw - hW - 4, 20), "+ NoCol Ribbon", "amber") then ED.selKind = "noColRibbon"; ED.toolMode = "paint_ribbon"; ED.draftPts = {}; ED.statusMsg = "Paint pit/grid NoColRibbon points" end
  y = y + 24

  local cx = ix
  for id, cb in pairs(ED.cutExp3D) do
    local tag = (cb.kind == "ribbon" and "Rib#" or "Box#") .. tostring(id)
    if UI_ED.btn(vec2(cx, y), vec2(58, 20), tag, (ED.selCutId == id and (ED.selKind == "cutBox" or ED.selKind == "cutRibbon")) and "active" or nil) then
      ED.selCutId = id; ED.selKind = (cb.kind == "ribbon") and "cutRibbon" or "cutBox"; CAM.focusOnTarget()
    end
    cx = cx + 62
    if cx + 58 > ix + iw then cx = ix; y = y + 23 end
  end
  for id, nc in pairs(ED.noCol3D) do
    local tag = (nc.kind == "ribbon" and "NcR#" or "NcB#") .. tostring(id)
    if UI_ED.btn(vec2(cx, y), vec2(58, 20), tag, (ED.selNoColId == id and (ED.selKind == "noColBox" or ED.selKind == "noColRibbon")) and "amber" or nil) then
      ED.selNoColId = id; ED.selKind = (nc.kind == "ribbon") and "noColRibbon" or "noColBox"; CAM.focusOnTarget()
    end
    cx = cx + 62
    if cx + 58 > ix + iw then cx = ix; y = y + 23 end
  end
  y = y + 25

  UI_ED.drawSelectedProperties(ix, y, iw, py + ph - 26)
  ui.setCursor(vec2(ix, py + ph - 20))
  ui.textColored(ED.statusMsg, UI_ED.muted)
  ui.popFont()
end

function UI_ED.drawNudgeRow(ix, y, iw, label, valStr, onMinus, onPlus)
  ui.setCursor(vec2(ix, y + 3)); ui.textColored(label, UI_ED.muted)
  ui.setCursor(vec2(ix + 88, y + 3)); ui.textColored(valStr, UI_ED.text)
  local bW = 24
  if UI_ED.btn(vec2(ix + iw - (bW * 2) - 4, y), vec2(bW, 20), "-", nil) then ED.pushUndo(); onMinus() end
  if UI_ED.btn(vec2(ix + iw - bW, y), vec2(bW, 20), "+", nil) then ED.pushUndo(); onPlus() end
end

function UI_ED.drawSelectedProperties(ix, y, iw, maxBotY)
  local tgt, rt = ED.getSelectedTarget()
  ui.setCursor(vec2(ix, y)); ui.textColored("3. INSPECTOR (" .. string.upper(ED.selKind) .. ")", UI_ED.accent)
  y = y + 18
  if not tgt then ui.setCursor(vec2(ix, y)); ui.textColored("No trigger selected.", UI_ED.muted); return end

  local hW = math.floor((iw - 4) / 2)
  if UI_ED.btn(vec2(ix, y), vec2(hW, 21), "Snap to Car", "active") then
    local car = ac.getCar(0)
    if car and car.position and car.look and tgt.posX then
      ED.pushUndo()
      local p, lk = car.position, car.look
      local len = math.sqrt((lk.x or 0)^2 + (lk.z or 1)^2)
      tgt.posX, tgt.posY, tgt.posZ = p.x, ED.snapPosToRoad(p.x, p.y, p.z), p.z
      if len > 0.001 then tgt.dirX, tgt.dirZ = (lk.x or 0) / len, (lk.z or 1) / len end
      CAM.focusOnTarget()
    end
  end
  if UI_ED.btn(vec2(ix + hW + 4, y), vec2(iw - hW - 4, 21), "Focus Camera", nil) then CAM.focusOnTarget() end
  y = y + 24

  if tgt.posX then
    if UI_ED.btn(vec2(ix, y), vec2(hW, 20), "Flip 180 deg", nil) then
      ED.pushUndo()
      tgt.dirX, tgt.dirZ = -(tgt.dirX or 0), -(tgt.dirZ or 1)
      ED.statusMsg = "Flipped direction 180 deg"
    end
    if UI_ED.btn(vec2(ix + hW + 4, y), vec2(iw - hW - 4, 20), "Align to Road", nil) then
      ED.pushUndo()
      if ED.TOOLS.alignToRoadTangent(tgt) then
        ED.statusMsg = "Aligned perpendicular to road"
      else
        ED.statusMsg = "Road spline out of range (>35m)"
      end
    end
    y = y + 23
  end

  if rt then
    if UI_ED.btn(vec2(ix, y), vec2(hW, 20), "Sync StartBox", "amber") then
      ED.pushUndo()
      if ED.TOOLS.syncStartBoxBehindGate(rt) then ED.statusMsg = "StartBox placed 5.5m behind StartGate" end
    end
    local isDragRt = (string.upper(rt.routeMode or "DEFAULT") == "DRAG")
    if UI_ED.btn(vec2(ix + hW + 4, y), vec2(iw - hW - 4, 20), isDragRt and "Snap 400m Strip" or "Finish = Start", isDragRt and "active" or nil) and rt.startGate and rt.finishGate then
      ED.pushUndo()
      local sg = rt.startGate
      if isDragRt then
        local fx, fz = sg.posX + sg.dirX * 400.0, sg.posZ + sg.dirZ * 400.0
        local fy = ED.snapPosToRoad(fx, sg.posY, fz)
        rt.finishGate = { posX = fx, posY = fy, posZ = fz, dirX = sg.dirX, dirZ = sg.dirZ, halfWidth = sg.halfWidth }
        rt.isLoop = false
        ED.statusMsg = "Snapped FinishGate 400m down-strip"
      else
        rt.finishGate = { posX = sg.posX, posY = sg.posY, posZ = sg.posZ, dirX = sg.dirX, dirZ = sg.dirZ, halfWidth = sg.halfWidth }
        rt.isLoop = true
        ED.statusMsg = "Closed circuit loop (Finish = Start)"
      end
    end
    y = y + 23
    local diagTxt, isWarn = ED.TOOLS.getRouteDiagnostics(rt)
    if diagTxt then
      ui.setCursor(vec2(ix, y)); ui.textColored(diagTxt, isWarn and UI_ED.amber or UI_ED.green)
      y = y + 17
    end
  end

  local sW = math.floor((iw - 8) / 3)
  for i, sVal in ipairs({ 0.1, 1.0, 5.0 }) do
    if UI_ED.btn(vec2(ix + (i - 1) * (sW + 4), y), vec2(sW, 19), string.format("Step %.1fm", sVal), (ED.nudgeStep == sVal) and "amber" or nil) then ED.nudgeStep = sVal end
  end
  y = y + 24

  if tgt.kind == "ribbon" then
    UI_ED.drawNudgeRow(ix, y, iw, "Width:", string.format("%.1f m", tgt.width or 8.0),
      function() tgt.width = math.max(2.0, (tgt.width or 8.0) - ED.nudgeStep) end,
      function() tgt.width = math.min(50.0, (tgt.width or 8.0) + ED.nudgeStep) end)
    y = y + 24
    if ED.selKind == "noColRibbon" then
      if UI_ED.btn(vec2(ix, y), vec2(iw, 21), "Delete NoColRibbon #" .. tostring(ED.selNoColId), "danger") then ED.pushUndo(); ED.noCol3D[ED.selNoColId] = nil; ED.selNoColId = nil end
    else
      if UI_ED.btn(vec2(ix, y), vec2(iw, 21), "Delete CutRibbon #" .. tostring(ED.selCutId), "danger") then ED.pushUndo(); ED.cutExp3D[ED.selCutId] = nil; ED.selCutId = nil end
    end
    return
  end

  local stp = ED.nudgeStep
  if y + 130 <= maxBotY then
    UI_ED.drawNudgeRow(ix, y, iw, "Pos X:", string.format("%.2f", tgt.posX),
      function() tgt.posX = tgt.posX - stp; tgt.posY = ED.snapPosToRoad(tgt.posX, tgt.posY, tgt.posZ) end,
      function() tgt.posX = tgt.posX + stp; tgt.posY = ED.snapPosToRoad(tgt.posX, tgt.posY, tgt.posZ) end)
    y = y + 22
    UI_ED.drawNudgeRow(ix, y, iw, "Pos Y:", string.format("%.2f", tgt.posY), function() tgt.posY = tgt.posY - stp end, function() tgt.posY = tgt.posY + stp end)
    y = y + 22
    UI_ED.drawNudgeRow(ix, y, iw, "Pos Z:", string.format("%.2f", tgt.posZ),
      function() tgt.posZ = tgt.posZ - stp; tgt.posY = ED.snapPosToRoad(tgt.posX, tgt.posY, tgt.posZ) end,
      function() tgt.posZ = tgt.posZ + stp; tgt.posY = ED.snapPosToRoad(tgt.posX, tgt.posY, tgt.posZ) end)
    y = y + 22
    local yawDeg = math.deg(math.atan(tgt.dirX or 0, tgt.dirZ or 1))
    UI_ED.drawNudgeRow(ix, y, iw, "Yaw:", string.format("%.1f deg", yawDeg),
      function() local r = math.rad(yawDeg - (ED.snapYaw and 15 or 2)); tgt.dirX, tgt.dirZ = math.sin(r), math.cos(r) end,
      function() local r = math.rad(yawDeg + (ED.snapYaw and 15 or 2)); tgt.dirX, tgt.dirZ = math.sin(r), math.cos(r) end)
    y = y + 22
    UI_ED.drawNudgeRow(ix, y, iw, "HalfWidth:", string.format("%.1f m", tgt.halfWidth or 12),
      function() tgt.halfWidth = math.max(1.5, (tgt.halfWidth or 12) - stp) end,
      function() tgt.halfWidth = math.min(80.0, (tgt.halfWidth or 12) + stp) end)
    y = y + 22
  end

  if ED.selKind == "checkpoint" and y + 24 <= maxBotY then
    UI_ED.drawNudgeRow(ix, y, iw, "Miss Penalty:", string.format("+%.1f s", tgt.penaltySec or 15.0),
      function() tgt.penaltySec = math.max(0.0, (tgt.penaltySec or 15.0) - stp) end,
      function() tgt.penaltySec = math.min(300.0, (tgt.penaltySec or 15.0) + stp) end)
    y = y + 24
  end

  if (ED.selKind == "startBox" or ED.selKind == "cutBox" or ED.selKind == "noColBox") and y + 24 <= maxBotY then
    UI_ED.drawNudgeRow(ix, y, iw, "HalfLength:", string.format("%.1f m", tgt.halfLength or 4),
      function() tgt.halfLength = math.max(1.0, (tgt.halfLength or 4) - stp) end,
      function() tgt.halfLength = math.min(120.0, (tgt.halfLength or 4) + stp) end)
    y = y + 24
  end

  if ED.selKind == "cutBox" and y + 24 <= maxBotY then
    if UI_ED.btn(vec2(ix, y), vec2(iw, 21), "Delete CutBox #" .. tostring(ED.selCutId), "danger") then ED.pushUndo(); ED.cutExp3D[ED.selCutId] = nil; ED.selCutId = nil end
  elseif ED.selKind == "noColBox" and y + 24 <= maxBotY then
    if UI_ED.btn(vec2(ix, y), vec2(iw, 21), "Delete NoColBox #" .. tostring(ED.selNoColId), "danger") then ED.pushUndo(); ED.noCol3D[ED.selNoColId] = nil; ED.selNoColId = nil end
  elseif rt and y + 46 <= maxBotY then
    local modeNext = { DEFAULT = "STAGE", STAGE = "CIRCUIT", CIRCUIT = "DRAG", DRAG = "DRIFT", DRIFT = "DEFAULT" }
    local curM = string.upper(rt.routeMode or "DEFAULT")
    local hW2 = math.floor((iw - 4) / 2)
    if UI_ED.btn(vec2(ix, y), vec2(hW2, 20), "Mode: " .. curM, (curM ~= "DEFAULT") and "amber" or "active") then
      ED.pushUndo()
      local nxt = modeNext[curM] or "DEFAULT"
      rt.routeMode = nxt
      if nxt == "CIRCUIT" then
        rt.isLoop = true
        if rt.startGate then rt.finishGate = ED.deepCopy(rt.startGate) end
        if ED.selKind == "finishGate" then ED.selKind = "startGate" end
      elseif nxt == "DRAG" then
        rt.isLoop = false
      end
      ED.statusMsg = "Route discipline: " .. nxt
    end
    if UI_ED.btn(vec2(ix + hW2 + 4, y), vec2(iw - hW2 - 4, 20), rt.isLoop and "Single-Gate Loop" or "Point-to-Point", "active") then
      ED.pushUndo()
      rt.isLoop = not rt.isLoop
      if rt.isLoop and rt.startGate then
        rt.finishGate = ED.deepCopy(rt.startGate)
        if ED.selKind == "finishGate" then ED.selKind = "startGate" end
        ED.statusMsg = "Collapsed into Single-Gate Circuit Loop"
      end
    end
    y = y + 23
    local rtSplitLabels = { INHERIT = "Inherit", CP = "3D CPs", SPLINE = "9 Spline" }
    local rtSplitNext = { INHERIT = "CP", CP = "SPLINE", SPLINE = "INHERIT" }
    local curRtSp = string.upper(rt.splitMode or "INHERIT")
    if UI_ED.btn(vec2(ix, y), vec2(iw, 20), "Route Splits: " .. (rtSplitLabels[curRtSp] or "Inherit"), (curRtSp ~= "INHERIT") and "amber" or nil) then
      ED.pushUndo()
      rt.splitMode = rtSplitNext[curRtSp] or "INHERIT"
      ED.statusMsg = "Route splits -> " .. (rtSplitLabels[rt.splitMode] or rt.splitMode)
    end
  end
end

function ED.update(dt)
  CAM.update(dt)
  if not ED.visible then return end
  local mp = ED.mouse.pos
  local inPanel = ED.panelPos and mp.x >= ED.panelPos.x and mp.x <= (ED.panelPos.x + ED.panelW)
  if (not inPanel) and mp.y > 38 then
    local hitPos, fwd = ED.raycastCursorToGround()
    local consumed = ED.updateHandles(hitPos)
    if (not consumed) and hitPos and ED.mouse.lClicked then
      ED.handleViewportClick(hitPos, fwd)
    end
  elseif ED.dragHandle and not ED.mouse.lDown then
    ED.dragHandle = nil
  end
  ED.mouse.lClicked = false
  ED.mouse.wheel = 0
end

function ED.drawUI()
  if not ED.visible then return end
  local vSz = ui.windowSize and ui.windowSize() or vec2(1920, 1080)
  ED.mouse.pos = ui.mousePos()
  ED.mouse.winSize = vSz
  local mw = ui.mouseWheel and ui.mouseWheel() or 0
  ED.mouse.wheel = (type(mw) == "number") and mw or (mw and mw.y or 0)
  ED.mouse.lDown = ui.mouseDown(ui.MouseButton.Left)
  if ui.mouseClicked(ui.MouseButton.Left) then ED.mouse.lClicked = true end
  ED.mouse.rDown = ui.mouseDown(ui.MouseButton.Right)
  ED.mouse.mDown = ui.mouseDown(ui.MouseButton.Middle)
  UI_ED.drawTopToolbar(vSz)
  UI_ED.drawInspectorPanel(vSz)
end

function ED.onChat(msg, sender)
  local trimmed = string.gsub(msg or "", "^%s*(.-)%s*$", "%1")
  if string.lower(trimmed) == "!editor" then
    ED.visible = not ED.visible
    if ED.visible then CAM.focusOnTarget(); ED.queueCmd("!lb") else CAM.release() end
    return true
  end
  if string.sub(trimmed, 1, 5) == "[HUD]" then
    local p = string.sub(trimmed, 6)
    if p == "ROUTES|NONE" then ED.routes = {}
    elseif string.sub(p, 1, 5) == "MODE|" then
      local _, _, _, _, spMode = string.match(p, "^MODE|([^|]+)|([^|]+)|([^|]+)|([^|]+)|?(.*)$")
      ED.trackSplitMode = (spMode == "CP" or spMode == "SPLINE") and spMode or "AUTO"
    elseif string.sub(p, 1, 6) == "ROUTE|" then
      local rId, lf, sCsv, fCsv, rMode, spMode = string.match(p, "^ROUTE|([^|]+)|([01])|([^|]+)|([^|]+)|?([^|]*)|?(.*)$")
      local sg, fg = ED.parseGateCsv(sCsv), ED.parseGateCsv(fCsv)
      if rId and sg and fg then
        local prev = ED.routes[rId]
        local cleanMode = (rMode and rMode ~= "") and string.upper(rMode) or "DEFAULT"
        local cleanSplit = (spMode == "CP" or spMode == "SPLINE") and spMode or "INHERIT"
        ED.routes[rId] = { routeId = rId, routeMode = cleanMode, splitMode = cleanSplit, isLoop = (lf == "1"), startBox = prev and prev.startBox or nil, startGate = sg, finishGate = fg, checkpoints = {} }
      end
    elseif string.sub(p, 1, 9) == "ROUTEBOX|" then
      local rId, bCsv = string.match(p, "^ROUTEBOX|([^|]+)|([^|]+)$")
      local sb = ED.parseGateCsv(bCsv)
      if rId and sb then
        local prev = ED.routes[rId] or { routeId = rId, isLoop = false, checkpoints = {} }
        prev.startBox = sb; ED.routes[rId] = prev
      end
    elseif string.sub(p, 1, 8) == "ROUTECP|" then
      local rId, partSpec, listCsv = string.match(p, "^ROUTECP|([^|]+)|([^|]+)|([^|]+)$")
      if rId and listCsv and ED.routes[rId] then
        local rt = ED.routes[rId]
        if string.sub(partSpec, 1, 2) == "1/" or not rt.checkpoints then rt.checkpoints = {} end
        for cpCsv in string.gmatch(listCsv, "([^;]+)") do
          local g = ED.parseGateCsv(cpCsv)
          if g then table.insert(rt.checkpoints, g) end
        end
      end
    elseif p == "CUTEXP3D|NONE" or p == "CUTEXP3D|CLEAR" then ED.cutExp3D = {}
    elseif string.sub(p, 1, 13) == "CUTEXP3D|BOX|" then
      local bId, bCsv = string.match(p, "^CUTEXP3D|BOX|(%d+)|([^|]+)$")
      local g = ED.parseGateCsv(bCsv)
      if bId and g then
        local toks = {}; for tk in string.gmatch(bCsv, "([^,]+)") do table.insert(toks, tonumber(tk)) end
        ED.cutExp3D[tonumber(bId)] = { id = tonumber(bId), kind = "box", posX = g.posX, posY = g.posY, posZ = g.posZ, dirX = g.dirX, dirZ = g.dirZ, halfWidth = g.halfWidth, halfLength = g.halfLength, halfHeight = toks[8] or 4.0 }
      end
    elseif string.sub(p, 1, 13) == "CUTEXP3D|RIB|" then
      local rId, rW, partSpec, ptsCsv = string.match(p, "^CUTEXP3D|RIB|(%d+)|([%d%.]+)|([^|]+)|([^|]+)$")
      if rId and ptsCsv then
        local idNum = tonumber(rId)
        local item = ED.cutExp3D[idNum]
        if not item or item.kind ~= "ribbon" or string.sub(partSpec, 1, 2) == "1/" then
          item = { id = idNum, kind = "ribbon", width = tonumber(rW) or 8.0, points = {} }; ED.cutExp3D[idNum] = item
        end
        for ptTok in string.gmatch(ptsCsv, "([^;]+)") do
          local px, py, pz = string.match(ptTok, "^([%-%.%d]+),([%-%.%d]+),([%-%.%d]+)$")
          if px and py and pz then table.insert(item.points, { x = tonumber(px), y = tonumber(py), z = tonumber(pz) }) end
        end
      end
    elseif p == "NOCOL3D|NONE" or p == "NOCOL3D|CLEAR" then ED.noCol3D = {}
    elseif string.sub(p, 1, 12) == "NOCOL3D|BOX|" then
      local bId, bCsv = string.match(p, "^NOCOL3D|BOX|(%d+)|([^|]+)$")
      local g = ED.parseGateCsv(bCsv)
      if bId and g then
        local toks = {}; for tk in string.gmatch(bCsv, "([^,]+)") do table.insert(toks, tonumber(tk)) end
        ED.noCol3D[tonumber(bId)] = { id = tonumber(bId), kind = "box", posX = g.posX, posY = g.posY, posZ = g.posZ, dirX = g.dirX, dirZ = g.dirZ, halfWidth = g.halfWidth, halfLength = g.halfLength, halfHeight = toks[8] or 4.0 }
      end
    elseif string.sub(p, 1, 12) == "NOCOL3D|RIB|" then
      local rId, rW, partSpec, ptsCsv = string.match(p, "^NOCOL3D|RIB|(%d+)|([%d%.]+)|([^|]+)|([^|]+)$")
      if rId and ptsCsv then
        local idNum = tonumber(rId)
        local item = ED.noCol3D[idNum]
        if not item or item.kind ~= "ribbon" or string.sub(partSpec, 1, 2) == "1/" then
          item = { id = idNum, kind = "ribbon", width = tonumber(rW) or 8.0, points = {} }; ED.noCol3D[idNum] = item
        end
        for ptTok in string.gmatch(ptsCsv, "([^;]+)") do
          local px, py, pz = string.match(ptTok, "^([%-%.%d]+),([%-%.%d]+),([%-%.%d]+)$")
          if px and py and pz then table.insert(item.points, { x = tonumber(px), y = tonumber(py), z = tonumber(pz) }) end
        end
      end
    end
  end
  return false
end

return {
  update = ED.update,
  drawUI = ED.drawUI,
  draw3D = ED.draw3D,
  onChat = ED.onChat,
  toggleEditor = function()
    ED.visible = not ED.visible
    if ED.visible then CAM.focusOnTarget(); ED.queueCmd("!lb") else CAM.release() end
  end
}
