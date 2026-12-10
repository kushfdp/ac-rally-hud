-- ============================================================================
-- [RACE] PAGER — DBWorks MODEL DW-2001 (v0.1.0-skeleton)
-- Architecture: Strict Table-Namespaced 90s Firmware + Layered Skin Hooks
-- ============================================================================

-- === 01. CONSTANTS & HARDWARE SPECS =========================================
local CFG = {
  -- [01A] Hardware Dimensions & Identity
  BRAND         = "DBWorks",
  MODEL         = "DW-2001",
  VERSION       = "v0.1.0-skel",
  COLLAPSED_W   = 260,
  COLLAPSED_H   = 128,
  EXPANDED_W    = 310,
  EXPANDED_H    = 370,

  -- [01B] 1-Bit Piezo Synthesis Specs (8kHz Mono 8-Bit PCM Square Wave)
  SAMPLE_RATE   = 8000,
  CARRIER_HZ    = 2400,
  BEEP_SEC      = 0.08,
  GAP_SEC       = 0.06,
  B64_CHARS     = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/",
  FALLBACK_WAV  = "https://githubusercontent.com",

  -- [01C] Default 1999 Olive-Green Electroluminescent LCD Palette
  LCD_BG_IDLE   = rgbm(0.11, 0.16, 0.07, 0.96),
  LCD_BG_FLASH  = rgbm(0.24, 0.34, 0.13, 0.98),
  LCD_BORDER    = rgbm(0.34, 0.50, 0.19, 0.90),
  LCD_INK       = rgbm(0.76, 0.96, 0.36, 1.00),
  LCD_INK_DIM   = rgbm(0.46, 0.64, 0.22, 0.85),
  LED_IDLE      = rgbm(0.16, 0.52, 0.26, 0.90)
}

-- === 02. PERSISTENCE & RUNTIME STATE ========================================
local STORE = ac.storage({
  posX     = 564,
  posY     = 180,
  skinId   = "dw2001_stock",
  alertMode = "clip"
})

local STATE = {
  -- [02A] Window & Mechanical Shell State
  open       = true,
  expanded   = false,
  pos        = vec2(STORE.posX, STORE.posY),
  dragging   = false,
  dragOffset = vec2(0, 0),

  -- [02B] Timers & Visual Alert Pulse
  clock      = 0,
  flashTimer = 0,
  beepCount  = 0,

  -- [02C] Audio Sandbox Probe State
  audioReady = false,
  audioMode  = "UNINIT",
  statusLine = "READY // PRESS BEEP TO TEST",
  player     = nil,
  wavUri     = nil
}

-- === 03. 1-BIT PIEZO AUDIO & SANDBOX UTILS ==================================
local UTIL = {}

UTIL.FMOD_CANDIDATES = {
  "cars/:own/horn",
  "common/horn",
  "gui/click",
  "ui/click",
  "common/limiter"
}

-- [03A] Little-Endian Integer Packers
function UTIL.u32le(n)
  return string.char(
    n % 256,
    math.floor(n / 256) % 256,
    math.floor(n / 65536) % 256,
    math.floor(n / 16777216) % 256
  )
end

function UTIL.u16le(n)
  return string.char(n % 256, math.floor(n / 256) % 256)
end

-- [03B] Bit-Bang 1-Bit Piezo Square Wave RIFF/WAV Bytes in Pure Lua
function UTIL.buildPiezoWavBytes()
  local sr         = CFG.SAMPLE_RATE
  local halfPeriod = math.max(1, math.floor(sr / (CFG.CARRIER_HZ * 2)))
  local beepSmp    = math.floor(sr * CFG.BEEP_SEC)
  local gapSmp     = math.floor(sr * CFG.GAP_SEC)
  local buf        = {}

  local function pushSquare(samples, active)
    for i = 0, samples - 1 do
      if active then
        local hi = (math.floor(i / halfPeriod) % 2) == 0
        buf[#buf + 1] = hi and "\245" or "\10"
      else
        buf[#buf + 1] = "\128"
      end
    end
  end

  pushSquare(beepSmp, true)
  pushSquare(gapSmp,  false)
  pushSquare(beepSmp, true)

  local pcm = table.concat(buf)
  local hdr = "RIFF" .. UTIL.u32le(36 + #pcm) .. "WAVE"
    .. "fmt " .. UTIL.u32le(16) .. UTIL.u16le(1) .. UTIL.u16le(1)
    .. UTIL.u32le(sr) .. UTIL.u32le(sr) .. UTIL.u16le(1) .. UTIL.u16le(8)
    .. "data" .. UTIL.u32le(#pcm)
  return hdr .. pcm
end

-- [03C] Probe 1: Synthesize 1-Bit WAV via io.open() & Play via MediaPlayer()
function UTIL.testMediaPlayerHttps()
  STATE.beepCount = STATE.beepCount + 1
  STATE.flashTimer = 0.35
  local ok, err = pcall(function()
    if not STATE.wavPath then
      local dir = "."
      pcall(function()
        if ac.getFolder and ac.FolderID then
          dir = ac.getFolder(ac.FolderID.ExtCache) or ac.getFolder(ac.FolderID.AppData) or "."
        end
      end)
      local path = dir .. "\\dw2001_piezo.wav"
      local f, fErr = io.open(path, "wb")
      if not f then
        path = "dw2001_piezo.wav"
        f, fErr = io.open(path, "wb")
      end
      if not f then error("io.open failed: " .. tostring(fErr)) end
      f:write(UTIL.buildPiezoWavBytes())
      f:close()
      STATE.wavPath = path
    end
    if not STATE.player then
      STATE.player = ui.MediaPlayer()
    end
    STATE.player:setSource(STATE.wavPath)
    STATE.player:setVolume(1.0)
    STATE.player:setCurrentTime(0)
    STATE.player:play()
  end)
  STATE.statusLine = ok
    and string.format("#%d WAV FILE OK: %s", STATE.beepCount, tostring(STATE.wavPath))
    or ("WAV ERR: " .. tostring(err))
end

-- [03D] Probe 2: Built-In FMOD ac.AudioEvent (Fixed .volume property)
function UTIL.testFmodEvent()
  STATE.beepCount = STATE.beepCount + 1
  STATE.flashTimer = 0.35
  local fired = {}
  local ok, err = pcall(function()
    if not ac.AudioEvent then error("no ac.AudioEvent") end
    for _, evName in ipairs(UTIL.FMOD_CANDIDATES) do
      local ev = ac.AudioEvent(evName)
      if ev and ev.isValid and ev:isValid() then
        ev.volume = 1.0
        ev:start()
        fired[#fired + 1] = evName
      end
    end
  end)
  if not ok then
    STATE.statusLine = "FMOD ERR: " .. tostring(err)
  elseif #fired > 0 then
    STATE.statusLine = "FIRED: " .. table.concat(fired, ",")
  else
    STATE.statusLine = "FMOD OK, 0 VALID EVENTS"
  end
end

-- [03E] Probe 3: Dump Available Audio/IO Globals in Online Sandbox
function UTIL.scanSandboxAudio()
  STATE.flashTimer = 0.35
  local found = {}
  if ui.MediaPlayer then found[#found + 1] = "MediaPlayer" end
  if ac.AudioEvent then found[#found + 1] = "AudioEvent" end
  if ac.setClipboardText then found[#found + 1] = "Clip" end
  if io and io.open then found[#found + 1] = "IO" end
  if os and os.execute then found[#found + 1] = "OS" end
  if web and web.request then found[#found + 1] = "WebReq" end
  STATE.statusLine = "API: " .. (#found > 0 and table.concat(found, "+") or "NONE")
end

-- [03F] Safe ASCII Text Truncator
function UTIL.fitText(str, maxW)
  local s = str or ""
  while #s > 4 and ui.measureText(s).x > maxW do
    s = string.sub(s, 1, #s - 4) .. ".."
  end
  return s
end

-- === 04. LEGACY SKELETON BACKBONE (FALLBACK UI) ==============================
local SKELETON = {}

-- [04A] Drag & Bounds Handler
function SKELETON.handleDrag(x0, y0, w, hdrH)
  local mp = ui.mousePos()
  local inHdr = mp.x >= x0 and mp.x <= (x0 + w - 28) and mp.y >= y0 and mp.y <= (y0 + hdrH)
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

-- [04B] Baseline Chassis & Header Chrome
function SKELETON.drawChassis(x0, y0, w, h, t, ctx)
  ui.drawRectFilled(vec2(x0, y0), vec2(x0 + w, y0 + h), t.winBg, 4)
  ui.drawRect(vec2(x0, y0), vec2(x0 + w, y0 + h), t.winBorder, 4, 1.4)
  ui.drawRectFilled(vec2(x0 + 2, y0 + 1), vec2(x0 + w - 2, y0 + 3.5), t.accent, 1)

  -- Hardware Status LED
  local ledCol = (STATE.flashTimer > 0) and t.accent or CFG.LED_IDLE
  ui.drawCircleFilled(vec2(x0 + 12, y0 + 13), 4.0, ledCol, 12)

  ctx.pushFont("small")
  ui.setCursor(vec2(x0 + 22, y0 + 6))
  ui.textColored(CFG.BRAND .. " " .. CFG.MODEL .. " // PAGER", t.titleText)
  ctx.popFont()

  if ctx.drawBtn(vec2(x0 + w - 28, y0 + 4), vec2(22, 18), "X", false, "small") then
    STATE.open = false
    return false
  end
  return true
end

-- [04C] Baseline Monochrome LCD Display Module
function SKELETON.drawLcd(x0, y0, w, ctx)
  local lcdX, lcdY, lcdW, lcdH = x0 + 10, y0 + 28, w - 20, 44
  local bgCol = (STATE.flashTimer > 0) and CFG.LCD_BG_FLASH or CFG.LCD_BG_IDLE
  ui.drawRectFilled(vec2(lcdX, lcdY), vec2(lcdX + lcdW, lcdY + lcdH), bgCol, 2)
  ui.drawRect(vec2(lcdX, lcdY), vec2(lcdX + lcdW, lcdY + lcdH), CFG.LCD_BORDER, 2, 1.0)

  -- [TEMP DEBUG] Click LCD screen to copy full untruncated status/error string to clipboard
  local mp = ui.mousePos()
  local lcdHov = mp.x >= lcdX and mp.x <= (lcdX + lcdW) and mp.y >= lcdY and mp.y <= (lcdY + lcdH)
  if lcdHov and ui.mouseClicked(ui.MouseButton.Left) and ac.setClipboardText then
    ac.setClipboardText(tostring(STATE.statusLine or ""))
    STATE.flashTimer = 0.25
    STATE.copiedFlash = 1.0
  end
  if (STATE.copiedFlash or 0) > 0 then
    STATE.copiedFlash = math.max(0, STATE.copiedFlash - ((ac.getDeltaT and ac.getDeltaT()) or 0.016))
  end

  ctx.pushFont("small")
  ui.setCursor(vec2(lcdX + 8, lcdY + 6))
  local hdrTxt = ((STATE.copiedFlash or 0) > 0) and "[COPIED FULL TEXT TO CLIPBOARD!]"
    or (lcdHov and "[CLICK LCD TO COPY FULL TEXT]" or ("1-BIT PIEZO SYNTH LAB (" .. CFG.VERSION .. ")"))
  ui.textColored(hdrTxt, CFG.LCD_INK)

  ui.setCursor(vec2(lcdX + 8, lcdY + 23))
  ui.textColored(UTIL.fitText(STATE.statusLine, lcdW - 16), CFG.LCD_INK_DIM)
  ctx.popFont()
end

-- [04D] Baseline Hardware Controls (3-Vector Audio Bruteforce)
function SKELETON.drawControls(x0, y0, w, ctx)
  local btnW = math.floor((w - 28) / 3)
  local by = y0 + 80
  if ctx.drawBtn(vec2(x0 + 10, by), vec2(btnW, 36), "1:HTTPS", false, "small") then
    UTIL.testMediaPlayerHttps(false)
  end
  if ctx.drawBtn(vec2(x0 + 14 + btnW, by), vec2(btnW, 36), "2:FMOD", false, "small") then
    UTIL.testFmodEvent()
  end
  if ctx.drawBtn(vec2(x0 + 18 + btnW * 2, by), vec2(w - 28 - btnW * 2, 36), "3:SCAN", false, "small") then
    UTIL.scanSandboxAudio()
  end
end

-- [04E] Master Skeleton Frame Orchestrator
function SKELETON.render(ctx, skin)
  local t = ctx.theme
  local w, h = CFG.COLLAPSED_W, CFG.COLLAPSED_H
  local x0, y0 = SKELETON.handleDrag(STATE.pos.x, STATE.pos.y, w, 24)

  if skin and skin.drawChassis then
    if not skin.drawChassis(x0, y0, w, h, t, ctx) then return end
  else
    if not SKELETON.drawChassis(x0, y0, w, h, t, ctx) then return end
  end

  if skin and skin.drawLcd then
    skin.drawLcd(x0, y0, w, ctx)
  else
    SKELETON.drawLcd(x0, y0, w, ctx)
  end

  if skin and skin.drawControls then
    skin.drawControls(x0, y0, w, ctx)
  else
    SKELETON.drawControls(x0, y0, w, ctx)
  end
end

-- === 05. HARDWARE SKIN RENDERERS (THEME HOOKS) ==============================
local SKINS = {}

-- [05A] Stock 1999 DBWorks DW-2001 Skin (Inherits Skeleton Defaults; Override Hooks Ready)
SKINS.dw2001_stock = {
  name = "DBWorks DW-2001 OEM",
  drawChassis = nil,
  drawLcd = nil,
  drawControls = nil
}

-- === 06. LIFECYCLE & MODULE EXPORTS =========================================
local API = {}

-- [06A] Background Update Loop (Runs Even When Stowed)
function API.update(dt)
  local d = dt or 0.016
  STATE.clock = STATE.clock + d
  if STATE.flashTimer > 0 then
    STATE.flashTimer = math.max(0, STATE.flashTimer - d)
  end
end

-- [06B] Toggle Visibility
function API.toggle()
  STATE.open = not STATE.open
end

-- [06C] Incoming [HUD] Packet Router (Ready for [HUD]PAGE & [HUD]CALL)
function API.onPacket(payload)
  -- Reserved for v0.2+ wire protocol handling
end

-- [06D] Frameless Overlay Entry Point (Called by rally_hud.lua)
function API.drawOverlay(dt, ctx)
  if not STATE.open or not ctx then return end
  local activeSkin = SKINS[STORE.skinId] or SKINS.dw2001_stock
  SKELETON.render(ctx, activeSkin)
end

-- [06E] Fallback Standard Applet Entry Point
function API.drawUI(pos, size, dt, ctx)
  API.drawOverlay(dt, ctx)
end

return API
