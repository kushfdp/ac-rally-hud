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
  draftPts = {},
  undoStack = {},
  redoStack = {},
  dragHandle = nil,        -- { axis = "front"|"back"|"left"|"right"|"top"|"yaw"|"wp", startMouse = vec2, orig = table }
  lastMouse = nil,
  panelPos = nil,
  panelW = 310
}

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

function ED.pushUndo(st)
  if not (st and st.gates) then return end
  table.insert(ED.undoStack, {
    routes = ED.deepCopy(st.gates.routes or {}),
    cutExp3D = ED.deepCopy(st.gates.cutExp3D or {})
  })
  if #ED.undoStack > 25 then table.remove(ED.undoStack, 1) end
  ED.redoStack = {}
  ED.dirty = true
end

function ED.applyUndoRedo(st, fromStack, toStack)
  if not (st and st.gates and #fromStack > 0) then return end
  table.insert(toStack, {
    routes = ED.deepCopy(st.gates.routes or {}),
    cutExp3D = ED.deepCopy(st.gates.cutExp3D or {})
  })
  local snap = table.remove(fromStack)
  st.gates.routes = snap.routes
  st.gates.cutExp3D = snap.cutExp3D
  ED.dirty = true
  ED.statusMsg = "History restored"
end

function ED.snapPosToRoad(x, y, z)
  if not ED.snapY or not (physics and physics.raycastTrack) then return y end
  local ok, hitDist = pcall(physics.raycastTrack, vec3(x, y + 12.0, z), vec3(0, -1, 0), 35.0)
  if ok and type(hitDist) == "number" and hitDist > 0 and hitDist < 35.0 then
    return (y + 12.0) - hitDist
  end
  return y
end

function ED.getSelectedTarget(st)
  if not (st and st.gates) then return nil, nil end
  if ED.selKind == "cutBox" or ED.selKind == "cutRibbon" then
    local item = st.gates.cutExp3D and ED.selCutId and st.gates.cutExp3D[ED.selCutId] or nil
    return item, nil
  end
  local rt = st.gates.routes and st.gates.routes[ED.selRouteId] or nil
  if not rt then return nil, nil end
  return rt[ED.selKind], rt
end
function CAM.focusOnTarget(st)
  local tgt = ED.getSelectedTarget(st)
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

function ED.raycastCursorToRoad()
  if not (ac.getCameraPosition and ac.getCameraDirection) then return nil end
  local camPos = ac.getCameraPosition()
  local camDir = ac.getCameraDirection()
  if not (camPos and camDir) then return nil end

  local vSz = ui.windowSize and ui.windowSize() or vec2(1920, 1080)
  local mp = ui.mousePos()
  local nx = ((mp.x / math.max(1, vSz.x)) - 0.5) * 2.0
  local ny = (0.5 - (mp.y / math.max(1, vSz.y))) * 2.0
  local fovDeg = 56.0
  pcall(function() if ac.getCameraFOV then fovDeg = ac.getCameraFOV() or 56.0 end end)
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
  local rayDir = (fwd + rgt * (nx * tanHalf * aspect) + up * (ny * tanHalf)):normalize()

  if physics and physics.raycastTrack then
    local ok, hitDist = pcall(physics.raycastTrack, camPos, rayDir, 450.0)
    if ok and type(hitDist) == "number" and hitDist > 0 and hitDist < 450.0 then
      return camPos + rayDir * hitDist, fwd
    end
  end

  -- Horizontal ground-plane fallback at current target/car elevation
  local tgt = ED.getSelectedTarget and nil or nil
  local groundY = (CAM.pivot and CAM.pivot.y) or (camPos.y - 2.0)
  if math.abs(rayDir.y) > 0.001 then
    local t = (groundY - camPos.y) / rayDir.y
    if t > 0 and t < 450.0 then
      local hx, hz = camPos.x + rayDir.x * t, camPos.z + rayDir.z * t
      return vec3(hx, ED.snapPosToRoad(hx, groundY, hz), hz), fwd
    end
  end
  return nil, fwd
end

function ED.saveAllToServer(bridge)
  if not (bridge and bridge.state and bridge.queueCmd) then return end
  local st = bridge.state
  local rt = st.gates and st.gates.routes and st.gates.routes[ED.selRouteId] or nil
  if rt and rt.startGate and rt.finishGate then
    local sg, fg = rt.startGate, rt.finishGate
    local sCsv = string.format("%.2f,%.2f,%.2f,%.3f,%.3f,%.1f", sg.posX, sg.posY, sg.posZ, sg.dirX, sg.dirZ, sg.halfWidth or 12)
    local fCsv = string.format("%.2f,%.2f,%.2f,%.3f,%.3f,%.1f", fg.posX, fg.posY, fg.posZ, fg.dirX, fg.dirZ, fg.halfWidth or 12)
    local loopFlag = rt.isLoop and "1" or "0"
    bridge.queueCmd(string.format("!routeedit|%s|%s|%s|%s", ED.selRouteId, loopFlag, sCsv, fCsv), false)
    if rt.startBox then
      local sb = rt.startBox
      local bCsv = string.format("%.2f,%.2f,%.2f,%.3f,%.3f,%.1f,%.1f", sb.posX, sb.posY, sb.posZ, sb.dirX, sb.dirZ, sb.halfWidth or 12, sb.halfLength or 4)
      bridge.queueCmd(string.format("!routebox|%s|%s", ED.selRouteId, bCsv), false)
    end
  end

  bridge.queueCmd("!cutexp3d|begin", false)
  local items = (st.gates and st.gates.cutExp3D) or {}
  for id, item in pairs(items) do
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
        bridge.queueCmd(string.format("!cutexp3d|rib|%d|%.1f|%d/%d|%s", id, item.width or 8.0, cIdx, #chunks, body), false)
      end
    else
      local csv = string.format("%.2f,%.2f,%.2f,%.2f,%.2f,%.1f,%.1f,%.1f",
        item.posX, item.posY, item.posZ, item.dirX, item.dirZ, item.halfWidth or 10, item.halfLength or 10, item.halfHeight or 4)
      bridge.queueCmd(string.format("!cutexp3d|box|%d|%s", id, csv), false)
    end
  end
  bridge.queueCmd("!cutexp3d|commit", false)
  ED.dirty = false
  ED.statusMsg = "Queued & synced to server"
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

function ED.applyHandleDrag(st, tgt, hitPos)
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

function ED.handleViewportClick(st, hitPos, fwd)
  if not (st and st.gates and hitPos) then return end
  if ED.toolMode == "place_gate" then
    ED.pushUndo(st)
    local py = ED.snapPosToRoad(hitPos.x, hitPos.y, hitPos.z)
    local len = math.sqrt((fwd.x or 0)^2 + (fwd.z or 1)^2)
    local dx, dz = (len > 0.001) and (fwd.x / len) or 0, (len > 0.001) and (fwd.z / len) or 1
    if ED.selKind == "cutBox" then
      st.gates.cutExp3D = st.gates.cutExp3D or {}
      local nextId = 1
      while st.gates.cutExp3D[nextId] do nextId = nextId + 1 end
      st.gates.cutExp3D[nextId] = {
        id = nextId, kind = "box", posX = hitPos.x, posY = py, posZ = hitPos.z,
        dirX = dx, dirZ = dz, halfWidth = 8.0, halfLength = 8.0, halfHeight = 4.0
      }
      ED.selCutId = nextId
      ED.statusMsg = "Placed CutBox #" .. nextId
    else
      local tgt = ED.getSelectedTarget(st)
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

function ED.draw3D(hudMod)
  if not (ED.visible and hudMod and hudMod.getEditorBridge) then return end
  local bridge = hudMod.getEditorBridge()
  local st = bridge and bridge.state or nil
  local drawBox = bridge and bridge.drawVolumeBox3D or nil
  if not (st and st.gates and drawBox and render and render.glBegin) then return end

  render.setBlendMode(render.BlendMode.AlphaBlend)
  render.setCullMode(render.CullMode.None)
  render.setDepthMode(render.DepthMode.ReadOnly)

  for rId, rt in pairs(st.gates.routes or {}) do
    local isSelRt = (rId == ED.selRouteId)
    if rt.startBox then
      local b = rt.startBox
      local sel = isSelRt and ED.selKind == "startBox"
      drawBox(b.posX, b.posY, b.posZ, b.dirX, b.dirZ, b.halfWidth or 12, b.halfLength or 4, 2.0,
        rgbm(1.0, 0.85, 0.15, sel and 0.34 or 0.16), sel and rgbm(1, 1, 1, 1) or rgbm(1.0, 0.85, 0.15, 0.85))
    end
    if rt.startGate then
      local g = rt.startGate
      local sel = isSelRt and ED.selKind == "startGate"
      drawBox(g.posX, g.posY, g.posZ, g.dirX, g.dirZ, g.halfWidth or 12, 0.35, 3.0,
        rgbm(0.18, 0.95, 0.40, sel and 0.38 or 0.18), sel and rgbm(1, 1, 1, 1) or rgbm(0.20, 0.95, 0.40, 0.85))
    end
    if rt.finishGate then
      local g = rt.finishGate
      local sel = isSelRt and ED.selKind == "finishGate"
      drawBox(g.posX, g.posY, g.posZ, g.dirX, g.dirZ, g.halfWidth or 12, 0.35, 3.0,
        rgbm(1.0, 0.22, 0.28, sel and 0.38 or 0.18), sel and rgbm(1, 1, 1, 1) or rgbm(1.0, 0.25, 0.30, 0.85))
    end
  end

  for id, cb in pairs(st.gates.cutExp3D or {}) do
    local sel = (ED.selCutId == id)
    if cb.kind == "ribbon" and cb.points and #cb.points >= 2 then
      local hw = (cb.width or 8.0) * 0.5
      for i = 1, #cb.points - 1 do
        local a, b = cb.points[i], cb.points[i + 1]
        local dx, dz = b.x - a.x, b.z - a.z
        local segLen = math.sqrt(dx * dx + dz * dz)
        if segLen > 0.1 then
          drawBox((a.x + b.x) * 0.5, (a.y + b.y) * 0.5, (a.z + b.z) * 0.5, dx / segLen, dz / segLen, hw, segLen * 0.5, 1.6,
            rgbm(0.15, 0.85, 1.0, sel and 0.34 or 0.16), sel and rgbm(1, 1, 1, 1) or rgbm(0.20, 0.92, 1.0, 0.85))
        end
      end
    elseif cb.posX then
      drawBox(cb.posX, cb.posY, cb.posZ, cb.dirX, cb.dirZ, cb.halfWidth or 10, cb.halfLength or 10, (cb.halfHeight or 4) * 2.0,
        rgbm(0.15, 0.85, 1.0, sel and 0.34 or 0.16), sel and rgbm(1, 1, 1, 1) or rgbm(0.20, 0.92, 1.0, 0.85))
    end
  end

  if #ED.draftPts >= 1 then
    for i = 1, #ED.draftPts - 1 do
      local a, b = ED.draftPts[i], ED.draftPts[i + 1]
      local dx, dz = b.x - a.x, b.z - a.z
      local segLen = math.sqrt(dx * dx + dz * dz)
      if segLen > 0.1 then
        drawBox((a.x + b.x) * 0.5, (a.y + b.y) * 0.5, (a.z + b.z) * 0.5, dx / segLen, dz / segLen, 4.0, segLen * 0.5, 1.4,
          rgbm(0.96, 0.65, 0.14, 0.30), rgbm(1.0, 0.80, 0.25, 0.95))
      end
    end
  end

  local hitPos = ED.raycastCursorToRoad()
  if hitPos then
    drawBox(hitPos.x, hitPos.y, hitPos.z, 0, 1, 0.6, 0.6, 1.2, rgbm(0.22, 0.60, 1.0, 0.35), rgbm(0.45, 0.80, 1.0, 1.0))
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

function UI_ED.drawHandleOverlay(st, vSz)
  if not ac.worldCoordinateToScreen then return end
  local tgt = ED.getSelectedTarget(st)
  local handles = ED.getVolumeHandles(tgt)
  local mp = ui.mousePos()

  if ED.dragHandle then
    if ui.mouseDown(ui.MouseButton.Left) then
      local hitPos = ED.raycastCursorToRoad()
      if hitPos then ED.applyHandleDrag(st, tgt, hitPos) end
    else
      ED.dragHandle = nil
    end
  end

  for _, h in ipairs(handles) do
    local sp = ac.worldCoordinateToScreen(h.pos)
    if sp and sp.z > 0 and sp.z < 350 then
      local p2 = vec2(sp.x, sp.y)
      local dist = math.sqrt((mp.x - p2.x)^2 + (mp.y - p2.y)^2)
      local hov = dist <= 11
      ui.drawCircleFilled(p2, hov and 7.5 or 5.5, hov and rgbm(1, 1, 1, 1) or h.col, 14)
      ui.drawCircle(p2, hov and 8.5 or 6.5, rgbm(0, 0, 0, 0.85), 14, 1.3)
      if hov and not ED.dragHandle and ui.mouseClicked(ui.MouseButton.Left) then
        ED.pushUndo(st)
        ED.dragHandle = {
          axis = h.axis, wpIdx = h.wpIdx,
          orig = ED.deepCopy(tgt)
        }
      end
    end
  end
end

function UI_ED.drawTopToolbar(bridge, st, vSz)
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
      CAM.focusOnTarget(st)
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

  if UI_ED.btn(vec2(x, 5), vec2(56, 24), "Undo", #ED.undoStack > 0 and nil or nil) then
    ED.applyUndoRedo(st, ED.undoStack, ED.redoStack)
  end
  x = x + 60

  if UI_ED.btn(vec2(x, 5), vec2(56, 24), "Redo", nil) then
    ED.applyUndoRedo(st, ED.redoStack, ED.undoStack)
  end
  x = x + 64

  if UI_ED.btn(vec2(x, 5), vec2(114, 24), ED.dirty and "SAVE & SYNC *" or "Save & Sync", ED.dirty and "amber" or "active") then
    ED.saveAllToServer(bridge)
  end

  if UI_ED.btn(vec2(vSz.x - 74, 5), vec2(64, 24), "Exit [X]", "danger") then
    ED.visible = false
    CAM.release()
  end
end

function UI_ED.drawInspectorPanel(bridge, st, vSz)
  local px, py, pw, ph = vSz.x - ED.panelW - 10, 44, ED.panelW, vSz.y - 54
  ED.panelPos = vec2(px, py)
  ui.drawRectFilled(vec2(px, py), vec2(px + pw, py + ph), UI_ED.bg, 4)
  ui.drawRect(vec2(px, py), vec2(px + pw, py + ph), UI_ED.border, 4, 1.2)

  local ix, iw, y = px + 10, pw - 20, py + 10
  ui.pushFont(ui.Font.Small)
  ui.setCursor(vec2(ix, y)); ui.textColored("1. ROUTE & TRIGGER OUTLINER", UI_ED.accent)
  y = y + 18

  -- Route selector pills
  local rx = ix
  for rId, _ in pairs((st.gates and st.gates.routes) or {}) do
    local bw = math.min(110, math.max(58, ui.measureText(rId).x + 14))
    if UI_ED.btn(vec2(rx, y), vec2(bw, 20), rId, (ED.selRouteId == rId) and "active" or nil) then
      ED.selRouteId = rId; ED.selKind = "startBox"; CAM.focusOnTarget(st)
    end
    rx = rx + bw + 4
    if rx + 60 > ix + iw then break end
  end
  y = y + 26

  -- Create new route row
  ui.setCursor(vec2(ix, y))
  local nIn = ui.inputText("##newRouteId", ED.newRouteDraft, ui.InputTextFlags.None, vec2(iw - 84, 20))
  if nIn ~= nil then ED.newRouteDraft = string.gsub(nIn, "[^%w_%-]", "_") end
  if UI_ED.btn(vec2(ix + iw - 80, y), vec2(80, 20), "+ New Route", "active") and ED.newRouteDraft ~= "" then
    ED.pushUndo(st)
    st.gates.routes = st.gates.routes or {}
    local car = ac.getCar(0)
    local p = (car and car.position) or CAM.pivot
    st.gates.routes[ED.newRouteDraft] = {
      routeId = ED.newRouteDraft, isLoop = false,
      startBox = { posX = p.x, posY = p.y, posZ = p.z, dirX = 0, dirZ = 1, halfWidth = 12, halfLength = 4 },
      startGate = { posX = p.x, posY = p.y, posZ = p.z + 5, dirX = 0, dirZ = 1, halfWidth = 12 },
      finishGate = { posX = p.x, posY = p.y, posZ = p.z + 50, dirX = 0, dirZ = 1, halfWidth = 12 }
    }
    ED.selRouteId = ED.newRouteDraft; ED.selKind = "startBox"; CAM.focusOnTarget(st)
  end
  y = y + 26

  -- Route trigger volume buttons
  local tW = math.floor((iw - 8) / 3)
  if UI_ED.btn(vec2(ix, y), vec2(tW, 22), "StartBox", (ED.selKind == "startBox") and "amber" or nil) then ED.selKind = "startBox"; CAM.focusOnTarget(st) end
  if UI_ED.btn(vec2(ix + tW + 4, y), vec2(tW, 22), "StartGate", (ED.selKind == "startGate") and "active" or nil) then ED.selKind = "startGate"; CAM.focusOnTarget(st) end
  if UI_ED.btn(vec2(ix + (tW + 4) * 2, y), vec2(iw - (tW + 4) * 2, 22), "FinishGate", (ED.selKind == "finishGate") and "danger" or nil) then ED.selKind = "finishGate"; CAM.focusOnTarget(st) end
  y = y + 28

  -- Cut exception list & tools
  ui.setCursor(vec2(ix, y)); ui.textColored("2. 3D CUT-EXCEPTION ZONES (BOX & RIBBON)", UI_ED.accent)
  y = y + 18
  local hW = math.floor((iw - 4) / 2)
  if UI_ED.btn(vec2(ix, y), vec2(hW, 21), "+ Add CutBox", "active") then
    ED.selKind = "cutBox"; ED.toolMode = "place_gate"; ED.statusMsg = "Click on road to place CutBox"
  end
  if #ED.draftPts >= 2 then
    if UI_ED.btn(vec2(ix + hW + 4, y), vec2(iw - hW - 4, 21), "Finish Ribbon (" .. #ED.draftPts .. ")", "amber") then
      ED.pushUndo(st)
      st.gates.cutExp3D = st.gates.cutExp3D or {}
      local nextId = 1
      while st.gates.cutExp3D[nextId] do nextId = nextId + 1 end
      st.gates.cutExp3D[nextId] = { id = nextId, kind = "ribbon", width = 8.0, points = ED.deepCopy(ED.draftPts) }
      ED.selKind = "cutRibbon"; ED.selCutId = nextId; ED.draftPts = {}; ED.toolMode = "select"
      ED.statusMsg = "Created CutRibbon #" .. nextId
    end
  else
    if UI_ED.btn(vec2(ix + hW + 4, y), vec2(iw - hW - 4, 21), "+ Paint Ribbon", "amber") then
      ED.selKind = "cutRibbon"; ED.toolMode = "paint_ribbon"; ED.draftPts = {}
    end
  end
  y = y + 25

  local cx = ix
  for id, cb in pairs((st.gates and st.gates.cutExp3D) or {}) do
    local tag = (cb.kind == "ribbon" and "Rib#" or "Box#") .. tostring(id)
    local bw = 58
    if UI_ED.btn(vec2(cx, y), vec2(bw, 20), tag, (ED.selCutId == id) and "active" or nil) then
      ED.selCutId = id; ED.selKind = (cb.kind == "ribbon") and "cutRibbon" or "cutBox"; CAM.focusOnTarget(st)
    end
    cx = cx + bw + 4
    if cx + bw > ix + iw then cx = ix; y = y + 23 end
  end
  y = y + 26

  UI_ED.drawSelectedProperties(st, ix, y, iw, py + ph - 26)
  ui.setCursor(vec2(ix, py + ph - 20))
  ui.textColored(ED.statusMsg, UI_ED.muted)
  ui.popFont()
end

function UI_ED.drawNudgeRow(st, ix, y, iw, label, valStr, onMinus, onPlus)
  ui.setCursor(vec2(ix, y + 3))
  ui.textColored(label, UI_ED.muted)
  ui.setCursor(vec2(ix + 88, y + 3))
  ui.textColored(valStr, UI_ED.text)
  local bW = 24
  if UI_ED.btn(vec2(ix + iw - (bW * 2) - 4, y), vec2(bW, 20), "-", nil) then
    ED.pushUndo(st); onMinus()
  end
  if UI_ED.btn(vec2(ix + iw - bW, y), vec2(bW, 20), "+", nil) then
    ED.pushUndo(st); onPlus()
  end
end

function UI_ED.drawSelectedProperties(st, ix, y, iw, maxBotY)
  local tgt, rt = ED.getSelectedTarget(st)
  ui.setCursor(vec2(ix, y)); ui.textColored("3. INSPECTOR (" .. string.upper(ED.selKind) .. ")", UI_ED.accent)
  y = y + 18

  if not tgt then
    ui.setCursor(vec2(ix, y)); ui.textColored("No trigger selected.", UI_ED.muted)
    return
  end

  local hW = math.floor((iw - 4) / 2)
  if UI_ED.btn(vec2(ix, y), vec2(hW, 21), "Snap to Car", "active") then
    local car = ac.getCar(0)
    if car and car.position and car.look and tgt.posX then
      ED.pushUndo(st)
      local p, lk = car.position, car.look
      local len = math.sqrt((lk.x or 0)^2 + (lk.z or 1)^2)
      tgt.posX, tgt.posY, tgt.posZ = p.x, ED.snapPosToRoad(p.x, p.y, p.z), p.z
      if len > 0.001 then tgt.dirX, tgt.dirZ = (lk.x or 0) / len, (lk.z or 1) / len end
      CAM.focusOnTarget(st)
    end
  end
  if UI_ED.btn(vec2(ix + hW + 4, y), vec2(iw - hW - 4, 21), "Focus Camera", nil) then
    CAM.focusOnTarget(st)
  end
  y = y + 25

  -- Step size selector
  local sW = math.floor((iw - 8) / 3)
  for i, sVal in ipairs({ 0.1, 1.0, 5.0 }) do
    if UI_ED.btn(vec2(ix + (i - 1) * (sW + 4), y), vec2(sW, 19), string.format("Step %.1fm", sVal), (ED.nudgeStep == sVal) and "amber" or nil) then
      ED.nudgeStep = sVal
    end
  end
  y = y + 24

  if tgt.kind == "ribbon" then
    UI_ED.drawNudgeRow(st, ix, y, iw, "Width:", string.format("%.1f m", tgt.width or 8.0),
      function() tgt.width = math.max(2.0, (tgt.width or 8.0) - ED.nudgeStep) end,
      function() tgt.width = math.min(50.0, (tgt.width or 8.0) + ED.nudgeStep) end)
    y = y + 24
    ui.setCursor(vec2(ix, y)); ui.textColored(string.format("Waypoints: %d (drag blue nodes in 3D)", #(tgt.points or {})), UI_ED.muted)
    y = y + 22
    if UI_ED.btn(vec2(ix, y), vec2(iw, 21), "Delete CutRibbon #" .. tostring(ED.selCutId), "danger") then
      ED.pushUndo(st); st.gates.cutExp3D[ED.selCutId] = nil; ED.selCutId = nil
    end
    return
  end

  local stp = ED.nudgeStep
  if y + 130 <= maxBotY then
    UI_ED.drawNudgeRow(st, ix, y, iw, "Pos X:", string.format("%.2f", tgt.posX),
      function() tgt.posX = tgt.posX - stp; tgt.posY = ED.snapPosToRoad(tgt.posX, tgt.posY, tgt.posZ) end,
      function() tgt.posX = tgt.posX + stp; tgt.posY = ED.snapPosToRoad(tgt.posX, tgt.posY, tgt.posZ) end)
    y = y + 22
    UI_ED.drawNudgeRow(st, ix, y, iw, "Pos Y:", string.format("%.2f", tgt.posY),
      function() tgt.posY = tgt.posY - stp end,
      function() tgt.posY = tgt.posY + stp end)
    y = y + 22
    UI_ED.drawNudgeRow(st, ix, y, iw, "Pos Z:", string.format("%.2f", tgt.posZ),
      function() tgt.posZ = tgt.posZ - stp; tgt.posY = ED.snapPosToRoad(tgt.posX, tgt.posY, tgt.posZ) end,
      function() tgt.posZ = tgt.posZ + stp; tgt.posY = ED.snapPosToRoad(tgt.posX, tgt.posY, tgt.posZ) end)
    y = y + 22

    local yawDeg = math.deg(math.atan(tgt.dirX or 0, tgt.dirZ or 1))
    UI_ED.drawNudgeRow(st, ix, y, iw, "Yaw:", string.format("%.1f deg", yawDeg),
      function() local r = math.rad(yawDeg - (ED.snapYaw and 15 or 2)); tgt.dirX, tgt.dirZ = math.sin(r), math.cos(r) end,
      function() local r = math.rad(yawDeg + (ED.snapYaw and 15 or 2)); tgt.dirX, tgt.dirZ = math.sin(r), math.cos(r) end)
    y = y + 22

    UI_ED.drawNudgeRow(st, ix, y, iw, "HalfWidth:", string.format("%.1f m", tgt.halfWidth or 12),
      function() tgt.halfWidth = math.max(1.5, (tgt.halfWidth or 12) - stp) end,
      function() tgt.halfWidth = math.min(80.0, (tgt.halfWidth or 12) + stp) end)
    y = y + 22
  end

  if (ED.selKind == "startBox" or ED.selKind == "cutBox") and y + 24 <= maxBotY then
    UI_ED.drawNudgeRow(st, ix, y, iw, "HalfLength:", string.format("%.1f m", tgt.halfLength or 4),
      function() tgt.halfLength = math.max(1.0, (tgt.halfLength or 4) - stp) end,
      function() tgt.halfLength = math.min(120.0, (tgt.halfLength or 4) + stp) end)
    y = y + 24
  end

  if ED.selKind == "cutBox" and y + 24 <= maxBotY then
    if UI_ED.btn(vec2(ix, y), vec2(iw, 21), "Delete CutBox #" .. tostring(ED.selCutId), "danger") then
      ED.pushUndo(st); st.gates.cutExp3D[ED.selCutId] = nil; ED.selCutId = nil
    end
  elseif rt and y + 24 <= maxBotY then
    if UI_ED.btn(vec2(ix, y), vec2(iw, 21), rt.isLoop and "Route Type: Loop (Circuit)" or "Route Type: Point-to-Point", "active") then
      ED.pushUndo(st); rt.isLoop = not rt.isLoop
    end
  end
end

function ED.update(dt, hudMod)
  CAM.update(dt)
  if not (ED.visible and hudMod and hudMod.getEditorBridge) then return end
  local bridge = hudMod.getEditorBridge()
  local st = bridge and bridge.state or nil
  if not st then return end

  local mp = ui.mousePos()
  local inPanel = ED.panelPos and mp.x >= ED.panelPos.x and mp.x <= (ED.panelPos.x + ED.panelW)
  local inViewport = (not inPanel) and mp.y > 38
  if inViewport and not ED.dragHandle and ui.mouseClicked(ui.MouseButton.Left) then
    local hitPos, fwd = ED.raycastCursorToRoad()
    if hitPos then ED.handleViewportClick(st, hitPos, fwd) end
  end
end

function ED.setVisible(state, hudMod)
  ED.visible = state and true or false
  if ED.visible then
    local bridge = (hudMod and hudMod.getEditorBridge) and hudMod.getEditorBridge() or nil
    if bridge and bridge.state then CAM.focusOnTarget(bridge.state) end
  else
    CAM.release()
  end
end

function ED.drawUI(hudMod)
  if not (ED.visible and hudMod and hudMod.getEditorBridge) then return end
  local bridge = hudMod.getEditorBridge()
  local st = bridge and bridge.state or nil
  if not st then return end
  local vSz = ui.windowSize and ui.windowSize() or vec2(1920, 1080)
  UI_ED.drawHandleOverlay(st, vSz)
  UI_ED.drawTopToolbar(bridge, st, vSz)
  UI_ED.drawInspectorPanel(bridge, st, vSz)
end

function ED.onChat(msg, sender)
  local clean = string.lower(string.gsub(msg or "", "^%s*(.-)%s*$", "%1"))
  if clean == "!editor" then
    ED.setVisible(not ED.visible, nil)
    return true
  end
  return false
end

return {
  update = ED.update,
  drawUI = ED.drawUI,
  draw3D = ED.draw3D,
  onChat = ED.onChat,
  toggleEditor = function(hudMod)
    ED.setVisible(not ED.visible, hudMod)
  end
}
