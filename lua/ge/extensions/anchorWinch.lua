-- djrtykow's better anchor mod: game-engine side
-- * finds anchor candidates around the player's vehicle: trees, solid objects
--   the camera aims at (poles, rocks, walls - not roads or ground), and the
--   front / rear hook points of other vehicles
-- * select-then-confirm flow: first press shows markers, second press attaches
-- * owns the cable state (length, reel in / reel out, brake slip)
-- * relays the position of each cable end to the vehicle(s) every frame
-- * draws the cable, markers and a built-in winch window (toggle with a hotkey)
-- * also feeds the optional HTML UI app (ui/modules/apps/AnchorWinch)

local M = {}
M.dependencies = {"ui_imgui"}

local max, min, abs, sqrt = math.max, math.min, math.abs, math.sqrt
local logTag = "anchorWinch"

---------------------------------------------------------------------------
-- settings (GUESSES - tune in game, most are adjustable in the window)
---------------------------------------------------------------------------
local settings = {
  maxForce    = 40000,   -- N   winch pull limit (about a 4 t rated winch)
  reelSpeed   = 0.5,     -- m/s line speed with no load
  maxLength   = 40,      -- m   cable on the drum
  attachRange = 30,      -- m   how far away an anchor may be when attaching
  stiffness   = 150000,  -- N/m cable spring
  damping     = 8000,    -- N*s/m cable damping (only while taut)
  holdFactor  = 1.5,     -- drum brake holds maxForce * this before slipping
  winchPoint  = "front", -- where the cable leaves YOUR vehicle: front, rear, tow_hitch, ...
  treeHookHeight = 0.8,  -- m   strap height above the tree base
  towSpeedLimit = 30,     -- mph; lead vehicle top speed while towing another vehicle (0 = off). GUESS
  towAssist   = true,    -- winched vehicles go to neutral, brakes off, steer toward the winch
  selectTimeout = 30,    -- s   selection mode closes after this long without input
}

---------------------------------------------------------------------------
-- state
---------------------------------------------------------------------------
local cables = {}          -- [ownerId] = cable
local hookPoints = {}      -- [vehId] = {front=vec3, rear=vec3, t=time}
local moduleLoadedAt = {}  -- [vehId] = time we last asked the vehicle to load its module
local candidates = {}
local selectedKey = nil
local manualPick = false
local selecting = false
local selectInputT = -100
local scanTimer = 0
local uiTimer = 0
local panelHeartbeat = -100   -- HTML app open
local windowOpen = false      -- built-in window open
local time = 0
local inputReel = {key = 0, ui = 0, win = 0}
local winLatched = false
local overlayT = -100      -- last heartbeat from the HTML overlay panel
local lastPlayerId = nil

local vehModuleCmd = 'extensions.load("anchorWinchVeh")'

---------------------------------------------------------------------------
-- helpers
---------------------------------------------------------------------------
local function getVeh(id)
  if not id then return nil end
  return getObjectByID(id)
end

-- the on-foot "walking" player (stock BeamNG and RLS Career Overhaul) is a
-- vehicle called unicycle: it is never a winch owner or an anchor
local function isWalker(veh)
  if not veh then return false end
  local ok, jb = pcall(function() return veh:getJBeamFilename() end)
  return ok and jb == "unicycle"
end

local function getPlayerVeh()
  local veh = getPlayerVehicle(0)
  if isWalker(veh) then return nil end
  return veh
end

local function vehName(veh)
  if not veh then return "Vehicle" end
  local jb = veh:getJBeamFilename()
  local ok, model = pcall(core_vehicles.getModel, jb)
  if ok and model and model.model then
    local brand = model.model.Brand or ""
    local name = model.model.Name or jb
    return (brand ~= "" and (brand .. " ") or "") .. name
  end
  return jb or "Vehicle"
end

local function queueVeh(id, cmd)
  local veh = getVeh(id)
  if veh then veh:queueLuaCommand(cmd) end
end

local function ensureModule(id)
  local last = moduleLoadedAt[id]
  local hp = hookPoints[id]
  -- (re)load when never loaded, or when the vehicle stopped reporting
  -- (e.g. after Ctrl+R reloaded the vehicle's Lua)
  if (not last) or ((time - last) > 3 and ((not hp) or (time - hp.t) > 3)) then
    queueVeh(id, vehModuleCmd)
    moduleLoadedAt[id] = time
    log("I", logTag, "loading vehicle module into vehicle " .. tostring(id))
  end
end

local function cap() return settings.maxForce * settings.holdFactor end
local function cableIdFor(ownerId) return "c" .. tostring(ownerId) end

local function message(txt)
  if ui_message then ui_message(txt, 4, "anchorWinch") end
  log("I", logTag, txt)
end

local function pointOf(vid, id)
  local hp = hookPoints[vid]
  if not hp or not hp.points then return nil end
  local first
  for _, p in ipairs(hp.points) do
    first = first or p
    if p.id == id then return p end
  end
  return first
end

local function winchPosOf(vid)
  local p = pointOf(vid, settings.winchPoint)
  return p and p.pos
end

local function playerReel()
  if inputReel.key ~= 0 then return inputReel.key end
  if inputReel.win ~= 0 then return inputReel.win end
  if inputReel.ui ~= 0 then return inputReel.ui end
  return winLatched and 1 or 0
end

---------------------------------------------------------------------------
-- candidate scan
---------------------------------------------------------------------------
local notAnchorClasses = {TerrainBlock = true, DecalRoad = true, MeshRoad = true, GroundPlane = true, WaterPlane = true, WaterBlock = true}

local function losToTree(from, to)
  -- Ray must hit something solid close to the tree (its trunk).
  -- No hit at all = probably a bush/grass with no collision -> rejected.
  local delta = to - from
  local d = delta:length()
  if d < 0.5 then return true end
  local dir = delta / d
  local ok, hitDist = pcall(castRayStatic, from, dir, d + 0.6)
  if not ok or not hitDist then return false end
  return hitDist >= d - 1.0 and hitDist < d + 0.6
end

local function scanCandidates(owner, winchPos)
  local list = {}
  local range = settings.attachRange
  local ownerId = owner:getId()

  local camPos, camFwd = core_camera.getPosition(), core_camera.getForward()
  if camPos and camFwd then
    camPos, camFwd = vec3(camPos), vec3(camFwd):normalized()
  else
    camPos, camFwd = nil, nil
  end

  -- 1) solid object under the camera's aim (poles, rocks, walls, buildings)
  if camPos then
    local startT = max(0, (winchPos - camPos):dot(camFwd) - 2)
    local start = camPos + camFwd * startT
    local ok, hit = pcall(Engine.castRay, start, start + camFwd * (range + 5), false, false)
    if ok and hit and hit.pt then
      local p = vec3(hit.pt)
      local d = (p - winchPos):length()
      local cls
      if hit.obj and hit.obj.getClassName then
        local okc, c = pcall(function() return hit.obj:getClassName() end)
        if okc then cls = c end
      end
      local isVehicle = cls == "BeamNGVehicle"
      -- surfaces facing up are ground / road / floor: not an anchor
      local steep = true
      if hit.norm then
        local n = vec3(hit.norm)
        if n:length() > 0 and abs(n:normalized().z) > 0.6 then steep = false end
      end
      if d <= range and d > 1.5 and not isVehicle and steep and not (cls and notAnchorClasses[cls]) then
        table.insert(list, {key = "aim", kind = "static", sub = "object", name = "Aimed object" .. (cls and (" (" .. cls .. ")") or ""), pos = p, dist = d})
      end
    end
  end

  -- 2) trees (forest items) in range with a clear line to the trunk
  local forest = core_forest and core_forest.getForestObject and core_forest.getForestObject()
  if forest then
    local ok, items = pcall(function() return forest:getData():getItemsCircle(winchPos, range) end)
    if ok and items then
      local trees = {}
      for _, item in ipairs(items) do
        local okp, ip = pcall(function() return vec3(item:getPosition()) end)
        if okp and ip then
          local anchor = ip + vec3(0, 0, settings.treeHookHeight)
          local d = (anchor - winchPos):length()
          if d <= range then
            local okk, key = pcall(function() return item:getKey() end)
            table.insert(trees, {key = "t" .. tostring(okk and key or string.format("%.1f_%.1f", ip.x, ip.y)),
              kind = "static", sub = "tree", name = "Tree", pos = anchor, dist = d})
          end
        end
      end
      table.sort(trees, function(a, b) return a.dist < b.dist end)
      local n = 0
      for _, t in ipairs(trees) do
        if losToTree(winchPos + vec3(0, 0, 0.3), t.pos) then
          table.insert(list, t)
          n = n + 1
          if n >= 8 then break end
        end
      end
    elseif not ok then
      log("W", logTag, "forest lookup failed: " .. tostring(items))
    end
  end

  -- 3) other vehicles: their front and rear hook points
  for i = 0, be:getObjectCount() - 1 do
    local veh = be:getObject(i)
    if veh and veh:getId() ~= ownerId and not isWalker(veh) then
      local vid = veh:getId()
      local center = vec3(veh:getPosition())
      if (center - winchPos):length() <= range + 10 then
        ensureModule(vid) -- so it reports its hook points
        local hp = hookPoints[vid]
        local name = vehName(veh)
        if hp and hp.points then
          for _, pt in ipairs(hp.points) do
            local d = (pt.pos - winchPos):length()
            if d <= range then
              table.insert(list, {key = "v" .. vid .. pt.id, kind = "vehicle", targetId = vid,
                name = name .. " - " .. pt.label, pos = pt.pos, dist = d})
            end
          end
        end
      end
    end
  end

  table.sort(list, function(a, b) return a.dist < b.dist end)
  candidates = list

  -- keep the user's pick while it exists; otherwise pick what the camera looks at
  local keep = false
  if selectedKey then
    for _, c in ipairs(list) do if c.key == selectedKey then keep = true end end
  end
  if not (keep and manualPick) then
    manualPick = false
    local best, bestCos = nil, -2
    for _, c in ipairs(list) do
      local cosA = camPos and (c.pos - camPos):normalized():dot(camFwd) or -c.dist
      if cosA > bestCos then best, bestCos = c, cosA end
    end
    selectedKey = best and best.key or nil
  end
end

local function getSelected()
  for i, c in ipairs(candidates) do
    if c.key == selectedKey then return c, i end
  end
  return nil
end

---------------------------------------------------------------------------
-- attach / detach
---------------------------------------------------------------------------
local applySpeedLimit
-- lead vehicle top speed while towing a vehicle (the game's own limiter)
applySpeedLimit = function(c)
  local mps = (c and c.targetId and settings.towSpeedLimit > 0) and settings.towSpeedLimit * 0.44704 or 0
  queueVeh(c.ownerId, string.format("if extensions.anchorWinchVeh and extensions.anchorWinchVeh.setSpeedLimit then extensions.anchorWinchVeh.setSpeedLimit(%.3f) end", mps))
end

local function detachCable(ownerId, silent)
  local c = cables[ownerId]
  if not c then return end
  queueVeh(c.ownerId, string.format('if extensions.anchorWinchVeh then extensions.anchorWinchVeh.removeEnd(%q) end', c.id))
  if c.targetId then
    queueVeh(c.targetId, string.format('if extensions.anchorWinchVeh then extensions.anchorWinchVeh.removeEnd(%q) end', c.id))
  end
  cables[ownerId] = nil
  inputReel.win, inputReel.ui, winLatched = 0, 0, false
  if not silent then message("Winch detached") end
end

local function attachSelected()
  local owner = getPlayerVeh()
  if not owner then return end
  local ownerId = owner:getId()
  if cables[ownerId] then return end
  local wp = winchPosOf(ownerId)
  if not wp then message("Winch not ready yet (vehicle has not reported its winch point)") return end
  local cand = getSelected()
  if not cand then message("No anchor selected / in range") return end

  local id = cableIdFor(ownerId)
  local d = (cand.pos - wp):length()
  if d > settings.attachRange + 0.5 then message("Anchor out of range") return end

  local c = {
    id = id, ownerId = ownerId, kind = cand.kind, sub = cand.sub, name = cand.name,
    anchorPos = vec3(cand.pos), anchorVel = vec3(),
    ownerPos = vec3(wp), ownerVel = vec3(), ownerT = time,
    targetId = cand.targetId, targetPos = nil, targetVel = vec3(), targetT = nil,
    length = nil, tension = 0, attachedAt = time,
  }
  if c.kind == "static" then
    c.length = min(d + 0.1, settings.maxLength)
  end
  cables[ownerId] = c
  selecting = false

  local k, damp = settings.stiffness, settings.damping
  queueVeh(ownerId, vehModuleCmd)
  queueVeh(ownerId, string.format("extensions.anchorWinchVeh.addEnd(%q,'winch',%q,0,0,0,%f,%f,%f,%f)",
    id, settings.winchPoint, c.length or d, k, damp, cap()))
  if c.targetId then
    queueVeh(c.targetId, vehModuleCmd)
    -- target hooks onto its nodes around the chosen hook point
    queueVeh(c.targetId, string.format("extensions.anchorWinchVeh.addEnd(%q,'target',false,%f,%f,%f,%f,%f,%f,%f,%s)",
      id, cand.pos.x, cand.pos.y, cand.pos.z, settings.maxLength + 50, k, damp, cap(), tostring(settings.towAssist)))
  end
  if c.targetId then applySpeedLimit(c) end
  log("I", logTag, string.format("attach: owner=%s from=%s kind=%s target=%s dist=%.1f", tostring(ownerId), settings.winchPoint, c.kind, tostring(c.targetId), d))
  message("Winch attached to " .. (c.name or "anchor"))
end

local function startSelecting()
  selecting = true
  selectInputT = time
  manualPick = false
  scanTimer = 1 -- scan right away

end

local function cancelSelecting()
  if selecting then
    selecting = false
    message("Winch selection cancelled")
  end
end

local function toggleAttach()
  local owner = getPlayerVeh()
  if not owner then return end
  if cables[owner:getId()] then
    detachCable(owner:getId())
  elseif not selecting then
    startSelecting()
  else
    selectInputT = time
    attachSelected()
  end
end

---------------------------------------------------------------------------
-- reports from vehicles
---------------------------------------------------------------------------
local function onPointsReport(vid, pts)
  local list = {}
  for _, p in ipairs(pts or {}) do
    table.insert(list, {id = p.id, label = p.label, pos = vec3(p.x, p.y, p.z)})
  end
  hookPoints[vid] = {points = list, t = time}
end

local function onEndReport(vid, cableId, px, py, pz, vx, vy, vz, tension, rawStretch)
  for _, c in pairs(cables) do
    if c.id == cableId then
      if vid == c.ownerId then
        c.ownerPos:set(px, py, pz)
        c.ownerVel:set(vx, vy, vz)
        c.ownerT = time
        c.tension = tension
        c.ownerStretch = rawStretch
      elseif vid == c.targetId then
        c.targetPos = c.targetPos or vec3()
        c.targetPos:set(px, py, pz)
        c.targetVel:set(vx, vy, vz)
        c.targetT = time
        c.targetStretch = rawStretch
        if not c.length then
          c.length = min((c.targetPos - c.ownerPos):length() + 0.1, settings.maxLength)
          log("I", logTag, string.format("target reported, cable length %.1f m", c.length))
        end
      end
      return
    end
  end
end

-- vehicle-side log relay (shows up in beamng.log as anchorWinch)
local function vehLog(vid, txt)
  log("I", logTag, "veh " .. tostring(vid) .. ": " .. tostring(txt))
end

---------------------------------------------------------------------------
-- drawing (called from onPreRender)
---------------------------------------------------------------------------
local steel     = {0.62, 0.64, 0.67}
local amber     = {1.00, 0.65, 0.10}
local red       = {0.95, 0.20, 0.15}
local strapCol  = ColorF(0.95, 0.45, 0.05, 1)      -- orange tree strap
local shackleCol = ColorF(0.85, 0.15, 0.10, 1)     -- red shackle
local fairleadCol = ColorF(0.15, 0.15, 0.17, 1)
local candColor = ColorF(0.70, 0.08, 0.08, 0.85)
local selColor  = ColorF(1.0, 0.22, 0.22, 0.95)
local previewColor = ColorF(1.0, 0.22, 0.22, 0.45)
local textBg = ColorI(8, 4, 4, 210)
local white = ColorF(1, 1, 1, 1)
local ropeRadius = 0.018
local zUp = vec3(0, 0, 1)

local function lerp3(a, b, t) return {a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t} end

-- cable colour shows the load: steel when relaxed, amber near the limit, red when stalled
local function cableColor(tensionRatio)
  local t = max(0, min(1, tensionRatio or 0))
  local c
  if t < 0.6 then c = steel
  elseif t < 0.9 then c = lerp3(steel, amber, (t - 0.6) / 0.3)
  else c = lerp3(amber, red, (t - 0.9) / 0.1) end
  return ColorF(c[1], c[2], c[3], 1)
end

-- ring of short cylinders around `center`, lying in the plane with normal `n`
local function drawRing(center, n, radius, thickness, col, segs)
  segs = segs or 14
  n = n:normalized()
  local u = n:cross(abs(n.z) < 0.9 and zUp or vec3(1, 0, 0)):normalized()
  local w = n:cross(u):normalized()
  local prev = center + u * radius
  for i = 1, segs do
    local a = (i / segs) * 2 * math.pi
    local p = center + u * (math.cos(a) * radius) + w * (math.sin(a) * radius)
    debugDrawer:drawCylinder(prev, p, thickness, col)
    prev = p
  end
end

local function horizDir(from, to)
  local d = to - from
  d.z = 0
  if d:length() < 1e-3 then return vec3(1, 0, 0) end
  return d:normalized()
end

-- galvanized wire rope + forged slip hook look (see reference photos)
local coreCol     = {0.80, 0.82, 0.84}
local strandCol   = ColorF(0.50, 0.52, 0.55, 1)
local ferruleCol  = ColorF(0.90, 0.91, 0.93, 1)
local thimbleCol  = ColorF(0.74, 0.76, 0.79, 1)
local zincCol     = ColorF(0.86, 0.73, 0.36, 1)   -- yellow-zinc forged hook
local zincDark    = ColorF(0.62, 0.52, 0.25, 1)
local latchCol    = ColorF(0.85, 0.86, 0.88, 1)
local fairleadCol2 = ColorF(0.18, 0.18, 0.20, 1)
local strandDetailDist = 12   -- m from camera: draw twisted strands closer than this
local strandPitch = 0.09      -- m per twist
local maxStrandSteps = 420    -- per frame budget for strand detail

local function perpBasis(t)
  local s = t:cross(abs(t.z) < 0.95 and zUp or vec3(1, 0, 0)):normalized()
  local w = t:cross(s):normalized()
  return s, w
end

local function ropeCoreColor(tensionRatio)
  local t = max(0, min(1, ((tensionRatio or 0) - 0.8) / 0.2)) -- tint only near the limit
  local c = lerp3(coreCol, amber, t * 0.8)
  return ColorF(c[1], c[2], c[3], 1)
end

-- forged slip hook whose bowl wraps around `bowl`, eye pointing toward `toward`
-- returns the eye position (where the cable's thimble sits) and the eye axis
local function drawHook(bowl, toward)
  local t = toward - bowl
  if t:length() < 1e-3 then t = vec3(0, 0, 1) end
  t:normalize()
  local s = t:cross(abs(t.z) < 0.95 and zUp or vec3(1, 0, 0)):normalized()
  local r, th = 0.045, 0.011
  local shankBottom = bowl + s * r
  local shankTop = bowl + s * r + t * (r + 0.10)
  debugDrawer:drawCylinder(shankBottom, shankTop, th, zincCol)
  -- bowl + tip (J shape)
  local prev = shankBottom
  local tip
  for i = 1, 12 do
    local a = math.rad(210 * i / 12)
    local p = bowl + s * (r * math.cos(a)) - t * (r * math.sin(a))
    debugDrawer:drawCylinder(prev, p, th * (1 - 0.35 * i / 12), i > 9 and zincDark or zincCol)
    prev = p
    tip = p
  end
  -- spring latch from the shank to the tip
  debugDrawer:drawCylinder(shankBottom + t * (r + 0.04), tip, 0.003, latchCol)
  -- eye
  local eye = shankTop + t * 0.022
  drawRing(eye, s, 0.022, 0.007, zincCol, 10)
  return eye + t * 0.022, t
end

-- thimble (teardrop eye) and crimped ferrule where the rope loops onto the hook
local function drawRopeEye(eyeTop, axis)
  local s = perpBasis(axis)
  drawRing(eyeTop + axis * 0.03, s, 0.026, 0.006, thimbleCol, 10)
  debugDrawer:drawCylinder(eyeTop + axis * 0.07, eyeTop + axis * 0.14, ropeRadius + 0.006, ferruleCol)
  return eyeTop + axis * 0.06
end

local function ropePath(a, b, length)
  local d = (b - a):length()
  local sag = 0
  if length and length > d then sag = min(sqrt(length * length - d * d) * 0.5, 3) end
  local segs = sag < 0.02 and max(1, min(8, math.floor(d / 2))) or 16
  local pts = {a}
  for i = 1, segs do
    local t = i / segs
    local p = a + (b - a) * t
    p.z = p.z - sag * 4 * t * (1 - t)
    pts[#pts + 1] = p
  end
  return pts
end

local function drawWireRope(pts, coreColor, camPos, budget)
  for i = 1, #pts - 1 do
    local p0, p1 = pts[i], pts[i + 1]
    debugDrawer:drawCylinder(p0, p1, ropeRadius, coreColor)
    -- twisted strands, only near the camera
    if camPos and budget > 0 then
      local mid = (p0 + p1) * 0.5
      if (mid - camPos):length() < strandDetailDist then
        local seg = p1 - p0
        local L = seg:length()
        if L > 1e-3 then
          local t = seg / L
          local s, w = perpBasis(t)
          local steps = min(budget, math.ceil(L / (strandPitch / 6)))
          budget = budget - steps
          for k = 0, 1 do -- two visible strands, half a turn apart
            local phase = k * math.pi
            local prev
            for j = 0, steps do
              local u = j / steps
              local ang = phase + (u * L / strandPitch) * 2 * math.pi
              local p = p0 + seg * u + s * (math.cos(ang) * ropeRadius * 0.9) + w * (math.sin(ang) * ropeRadius * 0.9)
              if prev then debugDrawer:drawCylinder(prev, p, ropeRadius * 0.35, strandCol) end
              prev = p
            end
          end
        end
      end
    end
  end
  return budget
end

local function drawFairlead(a, toward)
  local t = toward - a
  if t:length() < 1e-3 then return end
  t:normalize()
  local s, w = perpBasis(t)
  local h = 0.07
  -- four rollers forming a square opening the cable passes through
  debugDrawer:drawCylinder(a + w * h - s * h, a + w * h + s * h, 0.016, fairleadCol2)
  debugDrawer:drawCylinder(a - w * h - s * h, a - w * h + s * h, 0.016, fairleadCol2)
  debugDrawer:drawCylinder(a + s * h - w * h, a + s * h + w * h, 0.016, fairleadCol2)
  debugDrawer:drawCylinder(a - s * h - w * h, a - s * h + w * h, 0.016, fairleadCol2)
end

local function drawRope(c)
  local a, b, length = c.drawFrom, c.drawTo, c.length
  local col = ropeCoreColor((c.tension or 0) / settings.maxForce)
  local camPos = core_camera and core_camera.getPosition and vec3(core_camera.getPosition()) or nil
  local budget = maxStrandSteps

  -- anchor rigging: the hook's bowl sits on the anchor (or on a choker loop)
  local bowl = b
  if c.sub == "tree" or c.kind == "static" then
    local r = (c.sub == "tree") and 0.22 or 0.12 -- GUESS: trunk / object radius
    -- choker loop of wire rope around the trunk / object
    local loop = {}
    for i = 0, 18 do
      local ang = (i / 18) * 2 * math.pi
      loop[#loop + 1] = b + vec3(math.cos(ang) * r, math.sin(ang) * r, 0)
    end
    budget = drawWireRope(loop, col, camPos, budget)
    bowl = b + horizDir(b, a) * r
  end
  local eyeTop, axis = drawHook(bowl, a)
  local ropeEnd = drawRopeEye(eyeTop, axis)

  drawFairlead(a, ropeEnd)
  drawWireRope(ropePath(a, ropeEnd, length and (length - (ropeEnd - b):length()) or nil), col, camPos, budget)
end

local function drawCandidates(winchPos, fromLabel)
  local pulse = 0.5 + 0.5 * math.sin(time * 5)
  -- our own winch point
  drawRing(winchPos, zUp, 0.12, 0.02, selColor, 14)
  if fromLabel then
    debugDrawer:drawTextAdvanced(winchPos + vec3(0, 0, 0.35), String("Winch from: " .. fromLabel), white, true, false, textBg)
  end
  for i, c in ipairs(candidates) do
    local isSel = c.key == selectedKey
    local col = isSel and selColor or candColor
    local r = isSel and (0.32 + 0.06 * pulse) or 0.22
    -- standing ring facing the winch, plus a dot in the middle
    drawRing(c.pos, horizDir(c.pos, winchPos), r, isSel and 0.025 or 0.015, col, 18)
    debugDrawer:drawSphere(c.pos, isSel and 0.07 or 0.05, col)
    if isSel then
      debugDrawer:drawCylinder(winchPos, c.pos, 0.01, previewColor)
      debugDrawer:drawTextAdvanced(c.pos + vec3(0, 0, r + 0.35),
        String(string.format("%d. %s  -  %.0f m  [click ATTACH]", i, c.name, c.dist)), white, true, false, textBg)
    else
      debugDrawer:drawTextAdvanced(c.pos + vec3(0, 0, r + 0.2), String(tostring(i)), white, true, false, textBg)
    end
  end
end

---------------------------------------------------------------------------
-- HTML app state (optional app)
---------------------------------------------------------------------------
local function cableStatus(c)
  local endPos = (c.kind == "vehicle") and c.targetPos or c.anchorPos
  local length = c.length or 0
  local distance = endPos and (endPos - c.ownerPos):length() or 0
  return length, distance, (c.tension or 0) / 1000, length > distance + 0.05
end

local function sendUIState()
  local owner = getPlayerVeh()
  local state = {
    open = windowOpen, latched = winLatched,
    hasVehicle = owner ~= nil, visible = true, attached = false,
    maxForce = settings.maxForce / 1000, reelSpeed = settings.reelSpeed,
    maxLength = settings.maxLength, range = settings.attachRange,
    rear = settings.winchPoint == "rear", towAssist = settings.towAssist, towSpeedLimit = settings.towSpeedLimit,
    reel = playerReel(), candidates = {}, selected = 0,
  }
  if owner then
    local hp = hookPoints[owner:getId()]
    local cur = pointOf(owner:getId(), settings.winchPoint)
    state.winchFrom = {}
    for _, pt in ipairs(hp and hp.points or {}) do
      table.insert(state.winchFrom, {id = pt.id, label = pt.label, active = cur ~= nil and cur.id == pt.id})
    end
    local c = cables[owner:getId()]
    if c then
      state.attached = true
      state.kind = c.kind
      state.targetName = c.name
      state.length, state.distance, state.tension, state.slack = cableStatus(c)
      state.stalled = c.stalled or false
      state.loadRatio = (c.tension or 0) / settings.maxForce
    else
      for i, cand in ipairs(candidates) do
        table.insert(state.candidates, {name = cand.name, dist = cand.dist, kind = cand.kind, sub = cand.sub, selected = cand.key == selectedKey})
        if cand.key == selectedKey then state.selected = i end
      end
    end
  end
  guihooks.trigger("AnchorWinchState", state)
end

---------------------------------------------------------------------------
-- built-in window (ImGui) - opened with the hotkey, mouse + keyboard
---------------------------------------------------------------------------
local im
local ptrs
local colGreen, colAmber, colRed, colGrey
-- red / black theme for the fallback window
local themeColors = {
  {"Col_WindowBg",          0.05, 0.04, 0.04, 0.96},
  {"Col_ChildBg",           0.07, 0.05, 0.05, 1.00},
  {"Col_Border",            0.70, 0.10, 0.10, 0.70},
  {"Col_TitleBg",           0.30, 0.04, 0.04, 1.00},
  {"Col_TitleBgActive",     0.62, 0.07, 0.07, 1.00},
  {"Col_TitleBgCollapsed",  0.20, 0.03, 0.03, 1.00},
  {"Col_FrameBg",           0.14, 0.08, 0.08, 1.00},
  {"Col_FrameBgHovered",    0.26, 0.09, 0.09, 1.00},
  {"Col_FrameBgActive",     0.38, 0.10, 0.10, 1.00},
  {"Col_Header",            0.40, 0.07, 0.07, 0.80},
  {"Col_HeaderHovered",     0.60, 0.10, 0.10, 0.90},
  {"Col_HeaderActive",      0.75, 0.12, 0.12, 1.00},
  {"Col_CheckMark",         1.00, 0.25, 0.25, 1.00},
  {"Col_SliderGrab",        0.85, 0.14, 0.14, 1.00},
  {"Col_SliderGrabActive",  1.00, 0.25, 0.25, 1.00},
  {"Col_Separator",         0.50, 0.08, 0.08, 0.80},
  {"Col_ScrollbarGrab",     0.40, 0.08, 0.08, 1.00},
  {"Col_ScrollbarGrabHovered", 0.60, 0.10, 0.10, 1.00},
  {"Col_ScrollbarGrabActive",  0.80, 0.14, 0.14, 1.00},
}
local function styledButton(label, size, r, g, b)
  im.PushStyleColor2(im.Col_Button, im.ImVec4(r, g, b, 0.85))
  im.PushStyleColor2(im.Col_ButtonHovered, im.ImVec4(min(1, r + 0.1), min(1, g + 0.1), min(1, b + 0.1), 0.95))
  im.PushStyleColor2(im.Col_ButtonActive, im.ImVec4(min(1, r + 0.2), min(1, g + 0.2), min(1, b + 0.2), 1))
  local pressed = im.Button(label, size)
  local held = im.IsItemActive()
  im.PopStyleColor(3)
  return pressed, held
end

local function bar(fraction, overlay, r, g, b)
  im.PushStyleColor2(im.Col_PlotHistogram, im.ImVec4(r, g, b, 0.9))
  im.ProgressBar(max(0, min(1, fraction)), im.ImVec2(-1, 20), overlay)
  im.PopStyleColor(1)
end

local function drawWindow()
  im = im or ui_imgui
  if not im then return end
  ptrs = ptrs or {
    open = im.BoolPtr(true), force = im.FloatPtr(40), speed = im.FloatPtr(0.5),
    rear = im.BoolPtr(false), assist = im.BoolPtr(true), limit = im.FloatPtr(30),
  }
  colGreen = colGreen or im.ImVec4(1.0, 1.0, 1.0, 1)      -- "good" state: white
  colAmber = colAmber or im.ImVec4(1.0, 0.45, 0.45, 1)    -- attention: light red
  colRed   = colRed   or im.ImVec4(1.0, 0.18, 0.18, 1)
  colGrey  = colGrey  or im.ImVec4(0.62, 0.58, 0.58, 1)
  ptrs.open[0] = true
  ptrs.force[0] = settings.maxForce / 1000
  ptrs.speed[0] = settings.reelSpeed
  ptrs.assist[0] = settings.towAssist
  ptrs.limit[0] = settings.towSpeedLimit

  im.SetNextWindowSize(im.ImVec2(330, 0), im.Cond_FirstUseEver)
  local pushed = 0
  for _, sc in ipairs(themeColors) do
    local idx = im[sc[1]]
    if idx then im.PushStyleColor2(idx, im.ImVec4(sc[2], sc[3], sc[4], sc[5])); pushed = pushed + 1 end
  end
  if im.Begin("djrtykow's better anchor mod##anchorWinchWindow", ptrs.open, im.WindowFlags_NoCollapse) then
    local owner = getPlayerVeh()
    local c = owner and cables[owner:getId()]
    local winHeld = 0
    local fullW = im.GetContentRegionAvailWidth()
    local halfW = (fullW - 8) / 2

    if not owner then
      im.TextColored(colGrey, "No vehicle")
    elseif not c then
      -- ---------------- choose an anchor ----------------
      -- where the cable leaves our own vehicle
      local hp = hookPoints[owner:getId()]
      im.TextColored(colGrey, "WINCH FROM")
      if hp and hp.points then
        local current = pointOf(owner:getId(), settings.winchPoint)
        for i, pt in ipairs(hp.points) do
          if i > 1 then im.SameLine() end
          local active = current and current.id == pt.id
          if active then
            styledButton(pt.label .. "##awWP" .. i, im.ImVec2(0, 26), 0.70, 0.12, 0.12)
          elseif im.Button(pt.label .. "##awWP" .. i, im.ImVec2(0, 26)) then
            M.setWinchPoint(pt.id)
            scanTimer = 1
          end
        end
      else
        im.TextColored(colGrey, "(waiting for vehicle...)")
      end
      im.Spacing()
      im.TextColored(colAmber, "CHOOSE AN ANCHOR")
      im.SameLine()
      im.TextColored(colGrey, string.format("  range %d m", settings.attachRange))
      if im.BeginChild1("##awList", im.ImVec2(0, 140), true) then
        if #candidates == 0 then
          im.TextWrapped("Nothing in range. Aim the camera at a pole, rock or wall, or move closer to a tree or vehicle.")
        end
        for i, cand in ipairs(candidates) do
          local label = string.format("%d.  %s##aw%d", i, cand.name, i)
          if im.Selectable1(label, cand.key == selectedKey) then
            selectedKey = cand.key
            manualPick = true
            selecting = true
            selectInputT = time
          end
          im.SameLine(fullW - 50)
          im.TextColored(colGrey, string.format("%3.0f m", cand.dist))
        end
      end
      im.EndChild()
      if im.Button("<##awPrev", im.ImVec2(40, 30)) then M.cycle(-1) end
      im.SameLine()
      if im.Button(">##awNext", im.ImVec2(40, 30)) then M.cycle(1) end
      im.SameLine()
      local hasSel = getSelected() ~= nil
      if styledButton(hasSel and "ATTACH" or "ATTACH (none selected)", im.ImVec2(fullW - 96, 30), 0.70, 0.12, 0.12) then attachSelected() end

    else
      -- ---------------- attached ----------------
      local length, distance, tension, slack = cableStatus(c)
      local limit = settings.maxForce / 1000
      local ratio = tension / limit
      local status, scol = "TAUT", colGreen
      if c.stalled then status, scol = "STALLED - at pull limit", colRed
      elseif slack then status, scol = "SLACK", colGrey
      elseif ratio > 0.8 then status, scol = "HEAVY LOAD", colAmber end
      im.TextColored(scol, status)
      im.TextColored(colGrey, "Hooked to " .. tostring(c.name))
      im.Spacing()
      bar(length / settings.maxLength, string.format("Cable out %.1f m  (gap %.1f m)", length, distance), 0.45, 0.42, 0.42)
      local tr, tg, tb = 0.45, 0.06, 0.06
      if ratio > 0.9 then tr, tg, tb = 1.0, 0.22, 0.22 elseif ratio > 0.6 then tr, tg, tb = 0.78, 0.12, 0.12 end
      bar(ratio, string.format("Tension %.1f / %.0f kN", tension, limit), tr, tg, tb)
      im.Spacing()
      local _, inHeld = styledButton("REEL IN##awIn", im.ImVec2(halfW, 38), 0.70, 0.12, 0.12)
      if inHeld then winHeld = 1 end
      im.SameLine()
      local _, outHeld = styledButton("REEL OUT##awOut", im.ImVec2(halfW, 38), 0.22, 0.10, 0.10)
      if outHeld then winHeld = -1 end
      if im.Button(winLatched and "Stop reeling##awLatch" or "Keep reeling in##awLatch", im.ImVec2(halfW, 26)) then winLatched = not winLatched end
      im.SameLine()
      if styledButton("DETACH##awDetach", im.ImVec2(halfW, 26), 0.10, 0.08, 0.08) then detachCable(c.ownerId) end
    end
    if winHeld ~= 0 then winLatched = false end
    inputReel.win = winHeld

    im.Spacing()
    if im.CollapsingHeader1("Settings##awSettings") then
      im.PushItemWidth(fullW - 110)
      if im.SliderFloat("Pull force##awF", ptrs.force, 5, 150, "%.0f kN") then M.setMaxForce(ptrs.force[0]) end
      if im.SliderFloat("Line speed##awS", ptrs.speed, 0.1, 1.5, "%.2f m/s") then M.setReelSpeed(ptrs.speed[0]) end
      if im.SliderFloat("Tow speed limit##awL", ptrs.limit, 0, 70, ptrs.limit[0] < 5 and "off" or "%.0f mph") then M.setTowSpeedLimit(ptrs.limit[0]) end
      im.PopItemWidth()
      if im.Checkbox("Towed vehicle assist (neutral, steer, brake)##awA", ptrs.assist) then M.setTowAssist(ptrs.assist[0]) end
    end
    if im.CollapsingHeader1("Keys##awKeys") then
      im.TextWrapped("Alt+Shift+W: open / close this window\nAlt+Shift+Up: reel in (hold)\nAlt+Shift+Down: reel out (hold)\nClick an anchor (or look at it), then ATTACH.\nRebind under Options > Controls > Gameplay.")
    end
  end
  im.End()
  if pushed > 0 then im.PopStyleColor(pushed) end
  if not ptrs.open[0] then
    windowOpen = false
    selecting = false
    inputReel.win, winLatched = 0, false
  end
end

---------------------------------------------------------------------------
-- main update
---------------------------------------------------------------------------
local function updateCable(c, dtSim)
  local owner = getVeh(c.ownerId)
  local target = c.targetId and getVeh(c.targetId)
  if not owner or (c.targetId and not target) then
    detachCable(c.ownerId, true)
    message("Winch detached (vehicle removed)")
    return
  end
  if time - c.attachedAt > 3 then
    if time - c.ownerT > 3 or (c.targetId and (not c.targetT or time - c.targetT > 3)) then
      detachCable(c.ownerId, true)
      message("Winch detached (lost contact with vehicle)")
      return
    end
  end

  local anchorPos, anchorVel
  if c.kind == "vehicle" then
    if not c.targetPos or not c.length then
      -- target has not reported yet: give it our position with a slack cable
      queueVeh(c.targetId, string.format("if extensions.anchorWinchVeh then extensions.anchorWinchVeh.setOther(%q,%.4f,%.4f,%.4f,0,0,0,%.4f,%.1f) end",
        c.id, c.ownerPos.x, c.ownerPos.y, c.ownerPos.z, settings.maxLength + 50, cap()))
      c.drawFrom, c.drawTo = c.ownerPos, c.anchorPos
      return
    end
    anchorPos, anchorVel = c.targetPos, c.targetVel
  else
    anchorPos, anchorVel = c.anchorPos, c.anchorVel
  end

  local d = (anchorPos - c.ownerPos):length()
  local reel = (lastPlayerId == c.ownerId) and playerReel() or 0

  c.stalled = false
  if reel > 0 and dtSim > 0 then
    local tension = c.tension or 0
    local speed = settings.reelSpeed
    if c.length > d + 0.3 then
      speed = speed * 2 -- take up slack quickly
    else
      local f = (settings.maxForce - tension) / (0.5 * settings.maxForce)
      f = max(0, min(1, f))
      speed = speed * f
      if f <= 0 then c.stalled = true end
    end
    c.length = max(1.0, c.length - speed * dtSim)
  elseif reel < 0 and dtSim > 0 then
    c.length = min(settings.maxLength, c.length + settings.reelSpeed * dtSim)
  end

  -- drum brake slip: never let the cable hold more than cap() (cable never breaks)
  local slipLen = d - cap() / settings.stiffness
  if slipLen > c.length then
    c.length = min(slipLen, settings.maxLength)
  end

  queueVeh(c.ownerId, string.format("if extensions.anchorWinchVeh then extensions.anchorWinchVeh.setOther(%q,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.1f,%s) end",
    c.id, anchorPos.x, anchorPos.y, anchorPos.z, anchorVel.x, anchorVel.y, anchorVel.z, c.length, cap(),
    (c.targetId and c.targetStretch) and string.format("%.5f", c.targetStretch) or "nil"))
  if c.targetId then
    queueVeh(c.targetId, string.format("if extensions.anchorWinchVeh then extensions.anchorWinchVeh.setOther(%q,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.1f,%s) end",
      c.id, c.ownerPos.x, c.ownerPos.y, c.ownerPos.z, c.ownerVel.x, c.ownerVel.y, c.ownerVel.z, c.length, cap(),
      c.ownerStretch and string.format("%.5f", c.ownerStretch) or "nil"))
  end

  c.drawFrom, c.drawTo = c.ownerPos, anchorPos

  c.logT = (c.logT or 0) + (dtSim or 0)
  if c.logT >= 2 then
    c.logT = 0
    log("I", logTag, string.format("cable %s: length %.1f m, gap %.1f m, tension %.1f kN, reel %d, stretch lead %.3f tow %.3f, speed %.1f m/s", c.id, c.length, d, (c.tension or 0) / 1000, reel, c.ownerStretch or 0, c.targetStretch or 0, c.ownerVel:length()))
  end
end

local function markersWanted()
  return selecting or windowOpen or (time - panelHeartbeat) < 1.5
end

local function onUpdate(dtReal, dtSim, dtRaw)
  time = time + (dtReal or 0)
  local owner = getPlayerVeh()
  local ownerId = owner and owner:getId()
  lastPlayerId = ownerId

  if ownerId then ensureModule(ownerId) end

  for _, c in pairs(cables) do
    updateCable(c, dtSim or 0)
  end

  if selecting and not windowOpen and (time - selectInputT) > settings.selectTimeout then
    selecting = false
    message("Winch selection timed out")
  end

  local wp = ownerId and winchPosOf(ownerId)
  if owner and wp and not cables[ownerId] and markersWanted() then
    scanTimer = scanTimer + (dtReal or 0)
    if scanTimer >= 0.25 then
      scanTimer = 0
      scanCandidates(owner, wp)
    end
  elseif not (owner and wp and not cables[ownerId]) then
    candidates = {}
  end

  uiTimer = uiTimer + (dtReal or 0)
  if uiTimer >= (windowOpen and 0.05 or 0.25) then
    uiTimer = 0
    sendUIState()
  end
end

local function onPreRender(dtReal, dtSim, dtRaw)
  for _, c in pairs(cables) do
    if c.drawFrom and c.drawTo then drawRope(c) end
  end
  local owner = getPlayerVeh()
  local ownerId = owner and owner:getId()
  local wp = ownerId and winchPosOf(ownerId)
  if wp and not cables[ownerId] and markersWanted() then
    local fp = pointOf(ownerId, settings.winchPoint)
    drawCandidates(wp, fp and fp.label)
  end
  if windowOpen and (time - overlayT) > 2 then -- HTML overlay not running: use the built-in window
    local ok, err = pcall(drawWindow)
    if not ok then
      log("E", logTag, "window error: " .. tostring(err))
      windowOpen = false
    end
  end
end

---------------------------------------------------------------------------
-- input / panel API
---------------------------------------------------------------------------
local function reelIn(down)
  inputReel.key = (down and down ~= 0) and 1 or (inputReel.key == 1 and 0 or inputReel.key)
end

local function payOut(down)
  inputReel.key = (down and down ~= 0) and -1 or (inputReel.key == -1 and 0 or inputReel.key)
end

local function uiReel(dir) inputReel.ui = dir or 0 end

local function cycle(dir)
  local owner = getPlayerVeh()
  if owner and cables[owner:getId()] then return end
  if not selecting then startSelecting() return end
  selectInputT = time
  if #candidates == 0 then return end
  local _, idx = getSelected()
  idx = idx or 0
  idx = ((idx - 1 + (dir or 1)) % #candidates) + 1
  selectedKey = candidates[idx].key
  manualPick = true
end

local function selectCandidate(i)
  local c = candidates[i]
  if c then
    selectedKey = c.key
    manualPick = true
    selecting = true
    selectInputT = time
  end
end

local function setMaxForce(kN) settings.maxForce = max(1, tonumber(kN) or 40) * 1000 end
local function setReelSpeed(v) settings.reelSpeed = max(0.05, tonumber(v) or 0.5) end
local function setWinchPoint(id) settings.winchPoint = tostring(id or "front") end
local function setRear(rear) setWinchPoint(rear and "rear" or "front") end

local function setTowSpeedLimit(mph)
  mph = tonumber(mph) or 0
  if mph < 5 then mph = 0 end
  settings.towSpeedLimit = mph
  for _, c in pairs(cables) do if c.targetId then applySpeedLimit(c) end end
end

local function setTowAssist(on)
  settings.towAssist = on and true or false
  for _, c in pairs(cables) do
    if c.targetId then
      queueVeh(c.targetId, string.format("if extensions.anchorWinchVeh then extensions.anchorWinchVeh.setTowAssist(%s) end", tostring(settings.towAssist)))
    end
  end
end

local function heartbeat() panelHeartbeat = time end
local function overlayAlive() overlayT = time end
local function setLatch(on)
  winLatched = on and true or false
end

-- the one winch key: opens the window (and the anchor markers), or closes it
local function togglePanel()
  windowOpen = not windowOpen
  if windowOpen then
    local owner = getPlayerVeh()
    if owner and not cables[owner:getId()] then
      selecting = true
      selectInputT = time
      manualPick = false
      scanTimer = 1
    end
  else
    selecting = false
    inputReel.win, winLatched = 0, false
  end
end

---------------------------------------------------------------------------
-- game hooks
---------------------------------------------------------------------------
local function onVehicleResetted(vid)
  for ownerId, c in pairs(cables) do
    if (c.ownerId == vid or c.targetId == vid) and time - c.attachedAt > 0.5 then
      detachCable(ownerId, true)
      message("Winch detached (vehicle reset)")
    end
  end
end

local function onVehicleDestroyed(vid)
  for ownerId, c in pairs(cables) do
    if c.ownerId == vid or c.targetId == vid then detachCable(ownerId, true) end
  end
  hookPoints[vid] = nil
  moduleLoadedAt[vid] = nil
end

local function onClientEndMission()
  cables, hookPoints, moduleLoadedAt, candidates = {}, {}, {}, {}
  selecting = false
end

local function onExtensionLoaded()
  log("I", logTag, "djrtykow's better anchor mod v0.7 loaded")
end

M.onExtensionLoaded = onExtensionLoaded
M.onUpdate = onUpdate
M.onPreRender = onPreRender
M.onVehicleResetted = onVehicleResetted
M.onVehicleDestroyed = onVehicleDestroyed
M.onClientEndMission = onClientEndMission

M.onPointsReport = onPointsReport
M.onEndReport = onEndReport
M.vehLog = vehLog

M.toggleAttach = toggleAttach
M.cancel = cancelSelecting
M.attach = attachSelected
M.detach = function() local o = getPlayerVeh() if o then detachCable(o:getId()) end end
M.reelIn = reelIn
M.payOut = payOut
M.uiReel = uiReel
M.cycle = cycle
M.selectCandidate = selectCandidate
M.setMaxForce = setMaxForce
M.setReelSpeed = setReelSpeed
M.setRear = setRear
M.setWinchPoint = setWinchPoint
M.heartbeat = heartbeat
M.overlayAlive = overlayAlive
M.setLatch = setLatch
M.togglePanel = togglePanel
M.setTowAssist = setTowAssist
M.setTowSpeedLimit = setTowSpeedLimit
M.requestState = sendUIState

return M
