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
  selKind = "startBox",    -- "startBox" | "startGate" | "finishGate" | "cutBox" | "cutRibbon"
  selRouteId = "default",
  selCutId = nil,
  selWpIdx = nil,
  newRouteDraft = "sprint_2",
  routes = {},
  cutExp3D = {},
  draftPts = {},
  undoStack = {},
  redoStack = {},
  txQueue = {},
  txCooldown = 0,
  dragHandle = nil,
  hoveredAxis = nil,
  hoveredWpIdx = nil,
  lastMouse = nil,
  panelPos = nil,
  panelW = 310
}

function ED.queueCmd(pkt)
  if pkt and pkt ~= "" and #pkt <= 190 then table.insert(ED.txQueue, pkt) end
end

function ED.parseGateCsv(csv)
  local p = {}
  for tok in string.gmatch(csv or "", "([^,]+)") do table.insert(p, tonumber(tok)) end
  if #p < 6 then return nil end
  local len = math.sqrt(p[4] * p[4] + p[5] * p[5])
  if len < 0.001 then return nil end
  return { posX = p[1], posY = p[2], posZ = p[3], dirX = p[4] / len, dirZ = p[5] / len, halfWidth = p[6], halfLength = p[7] or 4.0 }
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
  table.insert(ED.undoStack, { routes = ED.deepCopy(ED.routes), cutExp3D = ED.deepCopy(ED.cutExp3D) })
  if #ED.undoStack > 25 then table.remove(ED.undoStack, 1) end
  ED.redoStack = {}
  ED.dirty = true
end

function ED.applyUndoRedo(fromStack, toStack)
  if #fromStack == 0 then return end
  table.insert(toStack, { routes = ED.deepCopy(ED.routes), cutExp3D = ED.deepCopy(ED.cutExp3D) })
  local snap = table.remove(fromStack)
  ED.routes, ED.cutExp3D = snap.routes, snap.cutExp3D
  ED.dirty = true
  ED.statusMsg = "History restored"
end

function ED.getMouseRay()
  local mp = ui.mousePos()
  if render and render.createMouseRay then
    local ok, ray = pcall(render.createMouseRay, mp)
    if ok and ray and ray.pos and ray.dir then
      return ray.pos, ray.dir:normalize()
    end
  end
  local sim = ac.getSim and ac.getSim() or nil
  local camPos = sim and sim.cameraPosition or nil
  local camDir = sim and sim.cameraLook or nil
  if not (camPos and camDir) then return nil, nil end
  local vSz = ui.windowSize and ui.windowSize() or vec2(1920, 1080)
  local nx = ((mp.x / math.max(1, vSz.x)) - 0.5) * 2.0
  local ny = (0.5 - (mp.y / math.max(1, vSz.y))) * 2.0
  local fovDeg = (sim and sim.cameraFOV and sim.cameraFOV > 10) and sim.cameraFOV or 56.0
  local tanHalf = math.tan(math.rad(fovDeg) * 0.5)
  local aspect = vSz.x / math.max(1, vSz.y)
  local fwd = camDir:normalize()
  local rgt = vec3(fwd.z, 0, -fwd.x)
  if rgt:length() < 0.001 then rgt = vec3(1, 0, 0) else rgt = rgt:normalize() end
  local up = vec3(
    rgt.y * fwd.z - rgt.z * fwd.y,
    rgt.z * fwd.x - rgt.x * fwd.z,
    rgt.x * fwd.y - rgt.y * fwd.x
  ):normalize()
  return camPos, (fwd + rgt * (nx * tanHalf * aspect) + up * (ny * tanHalf)):normalize()
end

function ED.snapPosToRoad(x, y, z)
  if not ED.snapY then return y end
  local snappedY = y
  pcall(function()
    if physics and physics.raycastTrack then
      local dist = physics.raycastTrack(vec3(x, y + 18.0, z), vec3(0, -1, 0), 45.0)
      if dist and dist > 0 and dist < 45.0 then
        snappedY = (y + 18.0) - dist
        return
      end
    end
    if ac.worldCoordinateToTrackProgress and ac.trackProgressToWorldCoordinate then
      local sp = ac.worldCoordinateToTrackProgress(vec3(x, y, z))
      if sp and sp >= 0 and sp <= 1 then
        local w = ac.trackProgressToWorldCoordinate(sp)
        if w and math.abs(w.y - y) < 25.0 then snappedY = w.y end
      end
    end
  end)
  return snappedY
end

function ED.getSelectedTarget()
  if ED.selKind == "cutBox" or ED.selKind == "cutRibbon" then
    return ED.selCutId and ED.cutExp3D[ED.selCutId] or nil, nil
  end
  local rt = ED.routes[ED.selRouteId]
  return rt and rt[ED.selKind] or nil, rt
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

  local mp = ui.mousePos()
  local dMouse = ED.lastMouse and (mp - ED.lastMouse) or vec2(0, 0)
  ED.lastMouse = mp

  local vSz = ui.windowSize and ui.windowSize() or vec2(1920, 1080)
  local inPanel = ED.panelPos and mp.x >= ED.panelPos.x and mp.x <= (ED.panelPos.x + ED.panelW)
  local inViewport = (not inPanel) and mp.y > 38

  local mw = ui.mouseWheel and ui.mouseWheel() or 0
  local wy = (type(mw) == "number") and mw or (mw and mw.y or 0)

  if CAM.mode == "orbit" then
    if inViewport and ui.mouseDown(ui.MouseButton.Right) then
      CAM.yaw = CAM.yaw - dMouse.x * 0.006
      CAM.pitch = math.max(0.18, math.min(1.45, CAM.pitch + dMouse.y * 0.006))
    end
    if inViewport and wy ~= 0 then
      CAM.dist = math.max(4.0, math.min(260.0, CAM.dist * (wy > 0 and 0.88 or 1.14)))
    end
    local panSpeed = math.max(8.0, CAM.dist * 0.85) * dt
    local fwdX, fwdZ = -math.sin(CAM.yaw), -math.cos(CAM.yaw)
    local rgtX, rgtZ = math.cos(CAM.yaw), -math.sin(CAM.yaw)
    if inViewport and ui.mouseDown(ui.MouseButton.Middle) then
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
    if inViewport and ui.mouseDown(ui.MouseButton.Right) then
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

function ED.raycastCursorToGround(planeY)
  local rayPos, rayDir = ED.getMouseRay()
  if not (rayPos and rayDir) then return nil, nil end
  local flatFwd = vec3(rayDir.x, 0, rayDir.z)
  if flatFwd:length() > 0.001 then flatFwd = flatFwd:normalize() else flatFwd = vec3(0, 0, 1) end

  if not planeY and physics and physics.raycastTrack then
    local ok, dist = pcall(physics.raycastTrack, rayPos, rayDir, 500.0)
    if ok and dist and dist > 0 and dist < 500.0 then
      return rayPos + rayDir * dist, flatFwd
    end
  end

  local tgt = ED.getSelectedTarget()
  local groundY = planeY or (tgt and tgt.posY) or (CAM.pivot and CAM.pivot.y) or (rayPos.y - 1.5)
  if math.abs(rayDir.y) > 0.001 then
    local t = (groundY - rayPos.y) / rayDir.y
    if t > 0 and t < 500.0 then
      local hx, hz = rayPos.x + rayDir.x * t, rayPos.z + rayDir.z * t
      local hy = planeY or ED.snapPosToRoad(hx, groundY, hz)
      return vec3(hx, hy, hz), flatFwd
    end
  end
  return nil, flatFwd
end

function ED.saveAllToServer()
  local rt = ED.routes[ED.selRouteId]
  if rt and rt.startGate and rt.finishGate then
    local sg, fg = rt.startGate, rt.finishGate
    local sCsv = string.format("%.2f,%.2f,%.2f,%.3f,%.3f,%.1f", sg.posX, sg.posY, sg.posZ, sg.dirX, sg.dirZ, sg.halfWidth or 12)
    local fCsv = string.format("%.2f,%.2f,%.2f,%.3f,%.3f,%.1f", fg.posX, fg.posY, fg.posZ, fg.dirX, fg.dirZ, fg.halfWidth or 12)
    ED.queueCmd(string.format("!routeedit|%s|%s|%s|%s", ED.selRouteId, rt.isLoop and "1" or "0", sCsv, fCsv))
    if rt.startBox then
      local sb = rt.startBox
      local bCsv = string.format("%.2f,%.2f,%.2f,%.3f,%.3f,%.1f,%.1f", sb.posX, sb.posY, sb.posZ, sb.dirX, sb.dirZ, sb.halfWidth or 12, sb.halfLength or 4)
      ED.queueCmd(string.format("!routebox|%s|%s", ED.selRouteId, bCsv))
    end
  end

  ED.queueCmd("!cutexp3d|begin")
  for id, item in pairs(ED.cutExp3D) do
    if item.kind == "ribbon" and item.points and #item.points >= 2 then
      local chunks, cur, curLen = {}, {}, 28
      for _, p in ipairs(item.points) do
        local tok = string.format("%.1f,%.1f,%.1f", p.x, p.y, p.z)
        if curLen + #tok + 1 > 175 and #cur > 0 then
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
  ED.dirty = false
  ED.statusMsg = "Queued (" .. #ED.txQueue .. " pkts)"
end

function ED.getVolumeHandles(tgt)
  if not tgt then return {} end
  if tgt.kind == "ribbon" and tgt.points then
    local out = {}
    for idx, p in ipairs(tgt.points) do
      table.insert(out, { axis = "wp", wpIdx = idx, pos = vec3(p.x, p.y + 0.6, p.z), col = UI_ED.accent })
    end
    return out
  end
  if not tgt.posX then return {} end
  local cx, cy, cz = tgt.posX, tgt.posY, tgt.posZ
  local dx, dz = tgt.dirX or 0, tgt.dirZ or 1
  local rx, rz = -dz, dx
  local hw = tgt.halfWidth or 12.0
  local hl = (ED.selKind == "startGate" or ED.selKind == "finishGate") and 0.4 or (tgt.halfLength or 4.0)
  local hh = (tgt.halfHeight and (tgt.halfHeight * 2.0)) or 2.2
  local handles = {
    { axis = "left",  pos = vec3(cx - rx * hw, cy + 0.8, cz - rz * hw), col = rgbm(0.92, 0.28, 0.36, 1) },
    { axis = "right", pos = vec3(cx + rx * hw, cy + 0.8, cz + rz * hw), col = rgbm(0.92, 0.28, 0.36, 1) },
    { axis = "top",   pos = vec3(cx, cy + hh, cz),                       col = rgbm(0.24, 0.85, 0.46, 1) },
    { axis = "yaw",   pos = vec3(cx + dx * (hl + 2.4), cy + 0.8, cz + dz * (hl + 2.4)), col = UI_ED.amber }
  }
  if ED.selKind == "startBox" or ED.selKind == "cutBox" then
    table.insert(handles, { axis = "front", pos = vec3(cx + dx * hl, cy + 0.8, cz + dz * hl), col = rgbm(0.22, 0.60, 1.0, 1) })
    table.insert(handles, { axis = "back",  pos = vec3(cx - dx * hl, cy + 0.8, cz - dz * hl), col = rgbm(0.22, 0.60, 1.0, 1) })
  end
  return handles
end

function ED.applyHandleDrag(tgt, hitPos)
  local h = ED.dragHandle
  if not (h and tgt and hitPos) then return end
  if h.axis == "wp" and tgt.points and tgt.points[h.wpIdx] then
    local py = ED.snapPosToRoad(hitPos.x, hitPos.y, hitPos.z)
    tgt.points[h.wpIdx] = { x = hitPos.x, y = py, z = hitPos.z }
    ED.dirty = true
    return
  end
  local o = h.orig
  local dx, dz = o.dirX, o.dirZ
  local rx, rz = -dz, dx
  local ox, oz = hitPos.x - o.posX, hitPos.z - o.posZ
  if h.axis == "left" or h.axis == "right" then
    local sign = (h.axis == "right") and 1 or -1
    local edgeDist = math.max(1.5, (ox * rx + oz * rz) * sign)
    local newHw = (o.halfWidth + edgeDist) * 0.5
    local shift = (newHw - o.halfWidth) * sign
    tgt.halfWidth = math.max(1.5, math.min(80.0, newHw))
    tgt.posX = o.posX + rx * shift
    tgt.posZ = o.posZ + rz * shift
    tgt.posY = ED.snapPosToRoad(tgt.posX, tgt.posY, tgt.posZ)
  elseif h.axis == "front" or h.axis == "back" then
    local sign = (h.axis == "front") and 1 or -1
    local edgeDist = math.max(1.0, (ox * dx + oz * dz) * sign)
    local newHl = (o.halfLength + edgeDist) * 0.5
    local shift = (newHl - o.halfLength) * sign
    tgt.halfLength = math.max(1.0, math.min(120.0, newHl))
    tgt.posX = o.posX + dx * shift
    tgt.posZ = o.posZ + dz * shift
    tgt.posY = ED.snapPosToRoad(tgt.posX, tgt.posY, tgt.posZ)
  elseif h.axis == "top" then
    local newH = math.max(1.0, math.min(20.0, (hitPos.y - o.posY) * 0.5))
    tgt.halfHeight = newH
  elseif h.axis == "yaw" then
    local len = math.sqrt(ox * ox + oz * oz)
    if len > 0.2 then
      local ang = math.atan(ox, oz)
      if ED.snapYaw then
        local step = math.rad(15)
        ang = math.floor((ang / step) + 0.5) * step
      end
      tgt.dirX, tgt.dirZ = math.sin(ang), math.cos(ang)
    end
  end
  ED.dirty = true
end

function ED.handleViewportClick(hitPos, fwd)
  if not hitPos then return end
  if ED.toolMode == "place_gate" then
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

function ED.drawVolumeBox3D(cx, cy, cz, dx, dz, hw, hl, h, fillCol, edgeCol)
  local rx, rz, fx, fz = -dz * hw, dx * hw, dx * hl, dz * hl
  local y0, y1 = cy - 0.25, cy + h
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
  render.glVertex(vec3(cx, cy + 0.6, cz)); render.glVertex(vec3(cx + dx * (hl + 3.0), cy + 0.6, cz + dz * (hl + 3.0)))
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

  local tgt = ED.getSelectedTarget()
  for _, h in ipairs(ED.getVolumeHandles(tgt)) do
    local isHot = (ED.hoveredAxis == h.axis and ED.hoveredWpIdx == h.wpIdx)
      or (ED.dragHandle and ED.dragHandle.axis == h.axis and ED.dragHandle.wpIdx == h.wpIdx)
    local sz = isHot and 0.55 or 0.38
    ED.drawVolumeBox3D(h.pos.x, h.pos.y - sz * 0.5, h.pos.z, 0, 1, sz, sz, sz * 1.4,
      h.col, isHot and rgbm(1, 1, 1, 1) or rgbm(0.1, 0.1, 0.1, 0.95))
  end

  local hitPos = ED.raycastCursorToGround()
  if hitPos then
    ED.drawVolumeBox3D(hitPos.x, hitPos.y, hitPos.z, 0, 1, 0.5, 0.5, 1.0, rgbm(0.22, 0.60, 1.0, 0.35), rgbm(0.45, 0.80, 1.0, 1.0))
  end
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

function ED.updateHandles(hitPos)
  local tgt = ED.getSelectedTarget()
  if ED.dragHandle then
    if ui.mouseDown(ui.MouseButton.Left) then
      if hitPos then ED.applyHandleDrag(tgt, hitPos) end
    else
      ED.dragHandle = nil
    end
    return true
  end

  ED.hoveredAxis, ED.hoveredWpIdx = nil, nil
  if not (tgt and hitPos) then return false end
  local bestDist, bestH = 2.2, nil
  for _, h in ipairs(ED.getVolumeHandles(tgt)) do
    local d = math.sqrt((hitPos.x - h.pos.x)^2 + (hitPos.z - h.pos.z)^2)
    if d < bestDist then bestDist, bestH = d, h end
  end
  if bestH then
    ED.hoveredAxis, ED.hoveredWpIdx = bestH.axis, bestH.wpIdx
    if ui.mouseClicked(ui.MouseButton.Left) then
      ED.pushUndo()
      ED.dragHandle = { axis = bestH.axis, wpIdx = bestH.wpIdx, orig = ED.deepCopy(tgt) }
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

  if UI_ED.btn(vec2(x, 5), vec2(78, 24), "Select", ED.toolMode == "select" and "active" or nil) then
    ED.toolMode = "select"; ED.draftPts = {}
  end
  x = x + 82

  if UI_ED.btn(vec2(x, 5), vec2(86, 24), "Place Obj", ED.toolMode == "place_gate" and "active" or nil) then
    ED.toolMode = "place_gate"
  end
  x = x + 90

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
      routeId = ED.newRouteDraft, isLoop = false,
      startBox = { posX = p.x, posY = p.y, posZ = p.z, dirX = 0, dirZ = 1, halfWidth = 12, halfLength = 4 },
      startGate = { posX = p.x, posY = p.y, posZ = p.z + 5, dirX = 0, dirZ = 1, halfWidth = 12 },
      finishGate = { posX = p.x, posY = p.y, posZ = p.z + 50, dirX = 0, dirZ = 1, halfWidth = 12 }
    }
    ED.selRouteId = ED.newRouteDraft; ED.selKind = "startBox"; CAM.focusOnTarget()
  end
  y = y + 25

  -- Route trigger volume buttons
  local tW = math.floor((iw - 8) / 3)
  if UI_ED.btn(vec2(ix, y), vec2(tW, 22), "StartBox", (ED.selKind == "startBox") and "amber" or nil) then ED.selKind = "startBox"; CAM.focusOnTarget() end
  if UI_ED.btn(vec2(ix + tW + 4, y), vec2(tW, 22), "StartGate", (ED.selKind == "startGate") and "active" or nil) then ED.selKind = "startGate"; CAM.focusOnTarget() end
  if UI_ED.btn(vec2(ix + (tW + 4) * 2, y), vec2(iw - (tW + 4) * 2, 22), "FinishGate", (ED.selKind == "finishGate") and "danger" or nil) then ED.selKind = "finishGate"; CAM.focusOnTarget() end
  y = y + 28

  ui.setCursor(vec2(ix, y)); ui.textColored("2. 3D CUT-EXCEPTION ZONES (BOX & RIBBON)", UI_ED.accent)
  y = y + 18
  local hW = math.floor((iw - 4) / 2)
  if UI_ED.btn(vec2(ix, y), vec2(hW, 21), "+ Add CutBox", "active") then ED.selKind = "cutBox"; ED.toolMode = "place_gate"; ED.statusMsg = "Click on road to place CutBox" end
  if #ED.draftPts >= 2 then
    if UI_ED.btn(vec2(ix + hW + 4, y), vec2(iw - hW - 4, 21), "Finish Ribbon (" .. #ED.draftPts .. ")", "amber") then
      ED.pushUndo()
      local nextId = 1
      while ED.cutExp3D[nextId] do nextId = nextId + 1 end
      ED.cutExp3D[nextId] = { id = nextId, kind = "ribbon", width = 8.0, points = ED.deepCopy(ED.draftPts) }
      ED.selKind = "cutRibbon"; ED.selCutId = nextId; ED.draftPts = {}; ED.toolMode = "select"; ED.statusMsg = "Created CutRibbon #" .. nextId
    end
  else
    if UI_ED.btn(vec2(ix + hW + 4, y), vec2(iw - hW - 4, 21), "+ Paint Ribbon", "amber") then ED.selKind = "cutRibbon"; ED.toolMode = "paint_ribbon"; ED.draftPts = {} end
  end
  y = y + 25

  local cx = ix
  for id, cb in pairs(ED.cutExp3D) do
    local tag = (cb.kind == "ribbon" and "Rib#" or "Box#") .. tostring(id)
    if UI_ED.btn(vec2(cx, y), vec2(58, 20), tag, (ED.selCutId == id) and "active" or nil) then
      ED.selCutId = id; ED.selKind = (cb.kind == "ribbon") and "cutRibbon" or "cutBox"; CAM.focusOnTarget()
    end
    cx = cx + 62
    if cx + 58 > ix + iw then cx = ix; y = y + 23 end
  end
  y = y + 26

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
  y = y + 25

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
    if UI_ED.btn(vec2(ix, y), vec2(iw, 21), "Delete CutRibbon #" .. tostring(ED.selCutId), "danger") then ED.pushUndo(); ED.cutExp3D[ED.selCutId] = nil; ED.selCutId = nil end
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

  if (ED.selKind == "startBox" or ED.selKind == "cutBox") and y + 24 <= maxBotY then
    UI_ED.drawNudgeRow(ix, y, iw, "HalfLength:", string.format("%.1f m", tgt.halfLength or 4),
      function() tgt.halfLength = math.max(1.0, (tgt.halfLength or 4) - stp) end,
      function() tgt.halfLength = math.min(120.0, (tgt.halfLength or 4) + stp) end)
    y = y + 24
  end

  if ED.selKind == "cutBox" and y + 24 <= maxBotY then
    if UI_ED.btn(vec2(ix, y), vec2(iw, 21), "Delete CutBox #" .. tostring(ED.selCutId), "danger") then ED.pushUndo(); ED.cutExp3D[ED.selCutId] = nil; ED.selCutId = nil end
  elseif rt and y + 24 <= maxBotY then
    if UI_ED.btn(vec2(ix, y), vec2(iw, 21), rt.isLoop and "Route Type: Loop (Circuit)" or "Route Type: Point-to-Point", "active") then ED.pushUndo(); rt.isLoop = not rt.isLoop end
  end
end

function ED.update(dt)
  if ED.txCooldown > 0 then
    ED.txCooldown = ED.txCooldown - dt
  elseif #ED.txQueue > 0 then
    local pkt = table.remove(ED.txQueue, 1)
    if pkt and #pkt <= 190 then ED.txCooldown = 1.65; ac.sendChatMessage(pkt) end
  end
  CAM.update(dt)
  if not ED.visible then return end
  local mp = ui.mousePos()
  local inPanel = ED.panelPos and mp.x >= ED.panelPos.x and mp.x <= (ED.panelPos.x + ED.panelW)
  if (not inPanel) and mp.y > 38 then
    local hitPos, fwd = ED.raycastCursorToGround()
    local consumed = ED.updateHandles(hitPos)
    if (not consumed) and hitPos and ui.mouseClicked(ui.MouseButton.Left) then
      ED.handleViewportClick(hitPos, fwd)
    end
  elseif ED.dragHandle and not ui.mouseDown(ui.MouseButton.Left) then
    ED.dragHandle = nil
  end
end

function ED.drawUI()
  if not ED.visible then return end
  local vSz = ui.windowSize and ui.windowSize() or vec2(1920, 1080)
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
    elseif string.sub(p, 1, 6) == "ROUTE|" then
      local rId, lf, sCsv, fCsv = string.match(p, "^ROUTE|([^|]+)|([01])|([^|]+)|([^|]+)$")
      local sg, fg = ED.parseGateCsv(sCsv), ED.parseGateCsv(fCsv)
      if rId and sg and fg then
        local prev = ED.routes[rId]
        ED.routes[rId] = { routeId = rId, isLoop = (lf == "1"), startBox = prev and prev.startBox or nil, startGate = sg, finishGate = fg }
      end
    elseif string.sub(p, 1, 9) == "ROUTEBOX|" then
      local rId, bCsv = string.match(p, "^ROUTEBOX|([^|]+)|([^|]+)$")
      local sb = ED.parseGateCsv(bCsv)
      if rId and sb then
        local prev = ED.routes[rId] or { routeId = rId, isLoop = false }
        prev.startBox = sb; ED.routes[rId] = prev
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
