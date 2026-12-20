-- Speed Limit Display
-- Shows the speed limit of the road the player is driving on, with your live speed beside it (Google Maps style).
-- It reads the same value that BeamNG's road tracker (gameplay/traffic/roadTracking) uses, which is what
-- the police AI (vanilla and RLS Career Overhaul) compare your speed against.
-- * hotkey (default Alt+Shift+L, rebindable in Options > Controls) toggles an on-screen sign drawn here
-- * also feeds the optional HTML UI app (ui/modules/apps/SpeedLimitDisplay)

local M = {}
M.dependencies = {"ui_imgui"}

local UPDATE_INTERVAL = 0.2   -- seconds between road lookups
local RESEND_INTERVAL = 1.0   -- resend the state at least this often, so a freshly opened app fills in
local LIMIT_FLOOR = 4.167     -- roadTracking's minimum checked limit (15 km/h)

-- display tuning
local CHANGE_CONFIRM_TIME = 0.6  -- a new limit must hold this long before the sign changes (stops flicker at junctions)
local FLASH_DURATION = 2.0       -- gentle glow after the limit changes: two soft pulses over this many seconds
local FLASH_MAX_ALPHA = 0.45
local COLOR_FADE_SPEED = 3       -- how fast the sign colour changes (levels per second; white=0, yellow=1, red=2)
local RED_HYSTERESIS = 1.0       -- m/s below the threshold before the red turns off again

-- "excessive speeding": the same speeds at which RLS police log a speeding offense
-- (ownedServices/trafficVehicle.lua checkOffenses): over all of limit + 10 mph, limit x 1.2, and 16.7 m/s (~37 mph)
local SPEEDING_MARGIN = 4.4704
local SPEEDING_FACTOR = 1.2
local SPEEDING_MIN = 16.7

local MS_TO_MPH = 2.236936
local MS_TO_KMH = 3.6

local updateTimer = 0
local resendTimer = 0
local lastSent = nil

local tmpDir = vec3()

local pendingState, pendingTime = nil, 0
local flashTimer = 0
local colorLevel, isSpeeding = 0, false
local frameDt = 0

local SETTINGS_FILE = 'settings/speedLimitDisplay.json'
local overlayOn = true
local currentState = nil
local im = nil

local function isImperial()
  return settings.getValue('uiUnitLength') == 'imperial'
end

-- Preferred source: the traffic system's own tracking object for the player vehicle (the exact object the
-- police offense check reads). Returns limit in m/s or nil.
local function limitFromTraffic(vehId)
  if not gameplay_traffic or not gameplay_traffic.getTrafficData then return nil end
  local ok, data = pcall(gameplay_traffic.getTrafficData)
  if not ok or type(data) ~= 'table' then return nil end
  local veh = data[vehId]
  local tracking = veh and veh.tracking
  if not tracking or not tracking.isNearRoad then return nil end
  if not tracking.linkData or not tracking.linkData.speedLimit then return nil end
  return tracking.speedLimit
end

-- Fallback: the same lookup roadTracking:updateCurrentRoad() does.
local function limitFromMap(veh)
  if not map or not map.findBestRoad then return nil end
  local mapData = map.getMap()
  if not mapData or not mapData.nodes then return nil end

  local pos = vec3(veh:getPosition())
  tmpDir = vec3(veh:getDirectionVector())
  local vel = veh:getVelocity()
  if vel and vel:dot(tmpDir) < -1 then tmpDir:setScaled(-1) end -- reversing

  local n1, n2 = map.findBestRoad(pos, tmpDir)
  if not n1 or not n2 then return nil end
  local node1, node2 = mapData.nodes[n1], mapData.nodes[n2]
  local link = (node1 and node1.links[n2]) or (node2 and node2.links[n1])
  if not link or not link.speedLimit then return nil end
  return math.max(LIMIT_FLOOR, link.speedLimit)
end

local function buildState()
  local veh = be:getPlayerVehicle(0)
  local imperial = isImperial()
  local state = { imperial = imperial, unit = imperial and 'mph' or 'km/h', hasLimit = false }
  if not veh then return state end

  local limit = limitFromTraffic(veh:getID()) or limitFromMap(veh)
  if limit and limit < math.huge then
    state.hasLimit = true
    -- round to the nearest 5 (e.g. 31 -> 30, 37 -> 35, 38 -> 40) so auto-generated limits read like real signs
    local raw = limit * (imperial and MS_TO_MPH or MS_TO_KMH)
    state.limit = math.max(5, math.floor(raw / 5 + 0.5) * 5)
    state.limitMs = limit
  end
  return state
end

local function sameState(a, b)
  return a and b and a.hasLimit == b.hasLimit and a.limit == b.limit and a.unit == b.unit
end

local function send(state)
  lastSent = state
  resendTimer = 0
  guihooks.trigger('SpeedLimitDisplayUpdate', state)
end


---------------------------------------------------------------------------
-- on-screen sign (imgui), toggled with the hotkey
---------------------------------------------------------------------------
local function loadSettings()
  if not FS:fileExists(SETTINGS_FILE) then return end
  local data = jsonReadFile(SETTINGS_FILE)
  if type(data) == 'table' and data.overlayOn ~= nil then overlayOn = data.overlayOn and true or false end
end

local function saveSettings()
  jsonWriteFile(SETTINGS_FILE, { overlayOn = overlayOn }, true)
end

local function col(r, g, b, a) return im.GetColorU322(im.ImVec4(r, g, b, a or 1)) end

-- bold sign font: pushed for the whole sign so text measuring uses it too.
-- Falls back to the default imgui font if the game doesn't have it.
local signFontMissing = false
local function pushSignFont()
  if signFontMissing then return false end
  local ok = pcall(im.PushFont3, "cairo_bold")
  if not ok then signFontMissing = true end
  return ok
end

-- Text is drawn with ImDrawList_AddText1 at the window's current font size, so each piece of text sets the
-- window font scale first. baseFontSize is the font size at scale 1.
local baseFontSize = 16

local function setTextSize(size)
  im.SetWindowFontScale(math.max(0.1, size / math.max(1, baseFontSize)))
end

-- width of text at a given size
local function textWidthAt(text, size)
  setTextSize(size)
  return im.CalcTextSize(text).x
end

-- centered, slightly thickened text (drawn a few times with a small offset to look like sign lettering)
local function signText(dl, size, cx, y, color, text)
  local x = cx - textWidthAt(text, size) * 0.5
  local t = math.max(0.4, size * 0.012)
  for _, o in ipairs({{0, 0}, {t, 0}}) do
    im.ImDrawList_AddText1(dl, im.ImVec2(x + o[1], y + o[2]), color, text, nil)
  end
end

-- largest size that fits `text` into `maxWidth`, capped at `maxSize`
local function fitSize(text, maxWidth, maxSize)
  local w = textWidthAt(text, 100)
  if w <= 0 then return maxSize end
  return math.min(maxSize, maxWidth * 100 / w)
end

-- colour level for the speed bubble: 0 = white (at or under the limit), 1 = yellow (approaching the police
-- ticket speed), 2 = red (over it). Fades smoothly between levels.
local function updateColorLevel(st, speed)
  local target = 0
  if st.hasLimit and st.limitMs then
    local threshold = math.max(st.limitMs + SPEEDING_MARGIN, st.limitMs * SPEEDING_FACTOR, SPEEDING_MIN)
    if speed >= threshold then isSpeeding = true
    elseif speed < threshold - RED_HYSTERESIS then isSpeeding = false end
    if isSpeeding then
      target = 2
    else
      local span = math.max(0.1, threshold - st.limitMs)
      target = math.max(0, math.min(1, (speed - st.limitMs) / span))
    end
  else
    isSpeeding = false
  end
  local step = COLOR_FADE_SPEED * frameDt
  colorLevel = colorLevel < target and math.min(target, colorLevel + step) or math.max(target, colorLevel - step)
end

-- text sizes only depend on the text and the space it must fit, so they are cached instead of being
-- measured again every frame
local fitCache, fitCacheCount = {}, 0
local function fitSizeCached(text, maxWidth, maxSize)
  local key = text .. '|' .. math.floor(maxWidth) .. '|' .. math.floor(maxSize)
  local v = fitCache[key]
  if not v then
    if fitCacheCount > 200 then fitCache, fitCacheCount = {}, 0 end
    v = fitSize(text, maxWidth, maxSize)
    fitCache[key] = v
    fitCacheCount = fitCacheCount + 1
  end
  return v
end

-- gentle glow after a limit change: two soft amber pulses around the whole panel
local function drawFlash(dl, x0, y0, w, h, corner)
  if flashTimer <= 0 then return end
  flashTimer = math.max(0, flashTimer - frameDt)
  local t = 1 - flashTimer / FLASH_DURATION
  local pulse = math.sin(t * math.pi * 2) ^ 2 * FLASH_MAX_ALPHA
  for i = 1, 3 do
    local grow = i * 1.6
    local glow = col(1, 0.78, 0.2, pulse * (1 - (i - 1) * 0.3))
    im.ImDrawList_AddRect(dl, im.ImVec2(x0 - grow, y0 - grow), im.ImVec2(x0 + w + grow, y0 + h + grow), glow, corner + grow, 0, 2)
  end
end

-- small US-style limit sign (as in Google Maps): white rounded square, black inner border, number and MPH
local function drawUsSign(dl, x0, y0, w, h, numText, alpha)
  local black, white = col(0, 0, 0, alpha), col(1, 1, 1, alpha)
  local m = math.min(w, h)
  local r = m * 0.14
  im.ImDrawList_AddRectFilled(dl, im.ImVec2(x0, y0), im.ImVec2(x0 + w, y0 + h), white, r)
  local inset = m * 0.07
  im.ImDrawList_AddRect(dl, im.ImVec2(x0 + inset, y0 + inset), im.ImVec2(x0 + w - inset, y0 + h - inset),
    black, r * 0.7, 0, math.max(1.2, m * 0.045))
  local cx = x0 + w * 0.5
  local innerW = w - m * 0.3
  local numSize = fitSizeCached(numText, innerW, h * 0.56)
  local unitSize = fitSizeCached('MPH', innerW * 0.8, h * 0.2)
  local top = y0 + (h - (numSize * 0.98 + unitSize)) * 0.5
  signText(dl, numSize, cx, top, black, numText)
  signText(dl, unitSize, cx, top + numSize * 0.98, black, 'MPH')
end

-- European (Vienna Convention) style: thin white rim, wide red ring, white face, black number
local function drawEuSign(dl, cx, cy, radius, numText, alpha)
  local seg = 64
  im.ImDrawList_AddCircleFilled(dl, im.ImVec2(cx, cy), radius, col(1, 1, 1, alpha), seg)                -- white rim
  im.ImDrawList_AddCircleFilled(dl, im.ImVec2(cx, cy), radius * 0.94, col(0.80, 0.06, 0.09, alpha), seg) -- red ring
  local face = radius * 0.72
  im.ImDrawList_AddCircleFilled(dl, im.ImVec2(cx, cy), face, col(1, 1, 1, alpha), seg)                  -- white face
  local numSize = fitSizeCached(numText, face * (#numText >= 3 and 1.6 or 1.45), face * 1.15)
  signText(dl, numSize, cx, cy - numSize * 0.56, col(0, 0, 0, alpha), numText)
end

-- live speed in the black panel: number with the unit underneath; white, fading to yellow, then red
local function drawSpeed(dl, cx, cy, w, h, speedText, unit)
  local r, g, b
  if colorLevel <= 1 then
    local k = colorLevel
    r, g, b = 1, 1 + (0.82 - 1) * k, 1 + (0.15 - 1) * k
  else
    local k = colorLevel - 1
    r, g, b = 1, 0.82 + (0.25 - 0.82) * k, 0.15 + (0.22 - 0.15) * k
  end
  local c = col(r, g, b, 1)
  local numSize = fitSizeCached(speedText, w * 0.9, h * 0.52)
  local unitSize = fitSizeCached(unit, w * 0.8, h * 0.2)
  local top = cy - (numSize * 0.98 + unitSize) * 0.5
  signText(dl, numSize, cx, top, c, speedText)
  signText(dl, unitSize, cx, top + numSize * 0.98, c, unit)
end

local function drawSign()
  local dl = im.GetWindowDrawList()
  im.SetWindowFontScale(1)
  local fs = im.GetFontSize()
  if fs ~= baseFontSize then baseFontSize, fitCache, fitCacheCount = fs, {}, 0 end
  local wp, ws = im.GetWindowPos(), im.GetWindowSize()
  local pad = 7
  local ax, ay = wp.x + pad, wp.y + pad
  local aw, ah = math.max(30, ws.x - pad * 2), math.max(20, ws.y - pad * 2)
  local st = currentState
  local alpha = st.hasLimit and 1 or 0.55
  local numText = st.hasLimit and tostring(st.limit) or '--'

  local veh = be:getPlayerVehicle(0)
  local speed = veh and veh:getVelocity():length() or 0
  updateColorLevel(st, speed)
  local speedValue = math.floor(speed * (st.imperial and MS_TO_MPH or MS_TO_KMH) + 0.5)

  -- one black panel, about twice as wide as tall: limit sign on the left, live speed on the right
  local h = math.min(ah, aw / 2.05)
  local w = h * 2.05
  local x0, y0 = ax + (aw - w) * 0.5, ay + (ah - h) * 0.5
  local corner = st.imperial and h * 0.2 or h * 0.5 -- mph: rounded rectangle, km/h: capsule with round ends
  local m = h * 0.08 -- margin inside the panel

  drawFlash(dl, x0, y0, w, h, corner)
  im.ImDrawList_AddRectFilled(dl, im.ImVec2(x0 + h * 0.02, y0 + h * 0.04), im.ImVec2(x0 + w + h * 0.02, y0 + h + h * 0.04),
    col(0, 0, 0, 0.3), corner)
  im.ImDrawList_AddRectFilled(dl, im.ImVec2(x0, y0), im.ImVec2(x0 + w, y0 + h), col(0.05, 0.05, 0.05, 0.94), corner)

  local signSize = h - 2 * m
  if st.imperial then
    drawUsSign(dl, x0 + m, y0 + m, signSize * 0.92, signSize, numText, alpha)
  else
    drawEuSign(dl, x0 + m + signSize * 0.5, y0 + h * 0.5, signSize * 0.5, numText, alpha)
  end
  local leftW = (st.imperial and signSize * 0.92 or signSize) + m * (st.imperial and 1 or 1.6)
  local speedX = x0 + leftW
  local speedW = w - leftW - (st.imperial and m or h * 0.22)
  drawSpeed(dl, speedX + speedW * 0.5, y0 + h * 0.5, speedW, h, tostring(speedValue), st.imperial and 'MPH' or 'km/h')
end

-- After this many failed frames the sign turns itself off for the session, so a problem can never
-- spam errors or disturb other mods' windows.
local MAX_DRAW_ERRORS = 3
local drawErrors = 0

local function drawOverlay()
  im = im or ui_imgui
  if not im or not currentState then return end
  if not be:getPlayerVehicle(0) then return end

  local flags = im.WindowFlags_NoTitleBar + im.WindowFlags_NoScrollbar + im.WindowFlags_NoBackground
    + im.WindowFlags_NoCollapse + im.WindowFlags_NoFocusOnAppearing + im.WindowFlags_NoNav
  im.SetNextWindowSize(im.ImVec2(190, 100), im.Cond_FirstUseEver)
  im.SetNextWindowPos(im.ImVec2(40, 300), im.Cond_FirstUseEver)
  im.PushStyleVar1(im.StyleVar_WindowBorderSize, 0)
  im.PushStyleVar2(im.StyleVar_WindowPadding, im.ImVec2(7, 7))
  if im.Begin("Speed Limit##speedLimitDisplayPill", nil, flags) then
    local fontPushed = pushSignFont()
    local ok, err = pcall(drawSign)
    pcall(im.SetWindowFontScale, 1)
    if fontPushed then im.PopFont() end
    if not ok then
      drawErrors = drawErrors + 1
      log('E', 'speedLimitDisplay', 'sign drawing failed: ' .. tostring(err))
    end
  end
  im.End()
  im.PopStyleVar(2)
end

local function safeDrawOverlay()
  if drawErrors >= MAX_DRAW_ERRORS then return end
  local ok, err = pcall(drawOverlay)
  if not ok then
    drawErrors = MAX_DRAW_ERRORS
    log('E', 'speedLimitDisplay', 'sign disabled after an error: ' .. tostring(err))
  end
  if drawErrors >= MAX_DRAW_ERRORS then
    log('W', 'speedLimitDisplay', 'on-screen sign turned off for this session after repeated errors')
  end
end

local function toggleOverlay()
  overlayOn = not overlayOn
  saveSettings()
  if overlayOn then drawErrors = 0 end
end

local function setOverlay(on)
  overlayOn = on and true or false
  saveSettings()
end

local function onExtensionLoaded()
  loadSettings()
end

-- decides what the sign shows: accepts a new limit only after it holds for CHANGE_CONFIRM_TIME,
-- and starts the gentle flash when the shown limit changes from one number to another
local function applyState(state)
  local shown = currentState
  if not shown or shown.unit ~= state.unit or (not shown.hasLimit and state.hasLimit) then
    currentState, pendingState, pendingTime = state, nil, 0
    return state
  end
  if sameState(state, shown) then
    shown.limitMs = state.limitMs -- keep the exact limit fresh for the speeding check
    pendingState, pendingTime = nil, 0
    return shown
  end
  if pendingState and sameState(state, pendingState) then
    pendingTime = pendingTime + UPDATE_INTERVAL
  else
    pendingState, pendingTime = state, UPDATE_INTERVAL
  end
  if pendingTime >= CHANGE_CONFIRM_TIME then
    if shown.hasLimit and state.hasLimit then flashTimer = FLASH_DURATION end
    currentState, pendingState, pendingTime = state, nil, 0
    return state
  end
  return shown
end

local function onUpdate(dtReal, dtSim, dtRaw)
  frameDt = dtReal or 0
  updateTimer = updateTimer + dtReal
  resendTimer = resendTimer + dtReal
  if updateTimer >= UPDATE_INTERVAL then
    updateTimer = 0
    local okState, state = pcall(buildState)
    if not okState then
      log('E', 'speedLimitDisplay', 'road lookup failed: ' .. tostring(state))
      state = { imperial = isImperial(), unit = isImperial() and 'mph' or 'km/h', hasLimit = false }
    end
    state = applyState(state)
    if not sameState(state, lastSent) or resendTimer >= RESEND_INTERVAL then
      send(state)
    end
  end
  if overlayOn then safeDrawOverlay() end
end

local function requestState()
  send(currentState or buildState())
end

local function onClientEndMission()
  lastSent, currentState, pendingState, pendingTime = nil, nil, nil, 0
  flashTimer, colorLevel, isSpeeding = 0, 0, false
  guihooks.trigger('SpeedLimitDisplayUpdate', { hasLimit = false, imperial = isImperial(), unit = isImperial() and 'mph' or 'km/h' })
end

M.onUpdate = onUpdate
M.onExtensionLoaded = onExtensionLoaded
M.toggleOverlay = toggleOverlay
M.setOverlay = setOverlay
M.onClientEndMission = onClientEndMission
M.requestState = requestState

return M
