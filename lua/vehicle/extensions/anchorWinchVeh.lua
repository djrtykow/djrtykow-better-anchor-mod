-- djrtykow's better anchor mod: vehicle-side module
-- Runs inside each vehicle that has a winch cable end attached (the winching
-- vehicle, and a target vehicle when winching to another vehicle).
-- The game engine side (lua/ge/extensions/anchorWinch.lua) tells this module
-- where the other end of the cable is and how long the cable is; this module
-- applies the cable tension to the vehicle's nodes on every physics step.

local M = {}

local max, min, sqrt = math.max, math.min, math.sqrt

local ends = {}            -- [cableId] = cable end state
local endCount = 0
local reportTimer = 0
local winchPointRear = false
local winchPointCache = {} -- [true/false] = {hook=cid, nodes={...}, weights={...}}

-- scratch vectors (avoid garbage in the physics step)
local tmpVel = vec3()
local tmpForce = vec3()

---------------------------------------------------------------------------
-- node selection helpers
---------------------------------------------------------------------------
local function isUsableNode(n)
  if not n or n.cid == nil or n.pos == nil then return false end
  if n.wheelID ~= nil then return false end -- skip tyre / rim nodes
  return true
end

local function makeWeights(cids)
  local total = 0
  local masses = {}
  for i, cid in ipairs(cids) do
    local m = obj:getNodeMass(cid) or 1
    masses[i] = m
    total = total + m
  end
  local w = {}
  for i = 1, #cids do
    w[i] = total > 0 and masses[i] / total or 1 / #cids
  end
  return w
end

-- Picks the winch "hook" node and the group of nodes the pulling force is
-- spread over. GUESS: the front (or rear) 25% of the vehicle's length.
-- Spreading the load avoids ripping a single bumper node off.
local function pickWinchNodes(rear)
  local cached = winchPointCache[rear]
  if cached then return cached end

  local ref = v.data.refNodes and v.data.refNodes[0]
  if not ref or not v.data.nodes then return nil end
  if not (v.data.nodes[ref.ref] and v.data.nodes[ref.back] and v.data.nodes[ref.up]) then return nil end
  local refPos = vec3(v.data.nodes[ref.ref].pos)
  local fwd = refPos - vec3(v.data.nodes[ref.back].pos)
  if fwd:length() < 1e-6 then return nil end
  fwd:normalize()
  if rear then fwd = -fwd end
  local up = vec3(v.data.nodes[ref.up].pos) - refPos
  up:normalize()
  local side = fwd:cross(up)
  if side:length() > 1e-6 then side:normalize() end

  local minP, maxP = math.huge, -math.huge
  local minH, maxH = math.huge, -math.huge
  local minS, maxS = math.huge, -math.huge
  for _, n in pairs(v.data.nodes) do
    if isUsableNode(n) then
      local rel = vec3(n.pos) - refPos
      local p = rel:dot(fwd)
      local h = rel:dot(up)
      local sd = rel:dot(side)
      minP, maxP = min(minP, p), max(maxP, p)
      minH, maxH = min(minH, h), max(maxH, h)
      minS, maxS = min(minS, sd), max(maxS, sd)
    end
  end
  local midS = (minS + maxS) * 0.5
  if maxP <= minP then return nil end

  local length = maxP - minP
  local regionStart = maxP - length * 0.25
  local midH = (minH + maxH) * 0.5

  local cids = {}
  local hook, hookScore = nil, -math.huge
  for _, n in pairs(v.data.nodes) do
    if isUsableNode(n) then
      local rel = vec3(n.pos) - refPos
      local p = rel:dot(fwd)
      if p >= regionStart then
        table.insert(cids, n.cid)
        -- hook node: far forward, and preferably in the lower half (bumper height)
        local h = rel:dot(up)
        -- stay on the vehicle's centreline: the rearmost (or frontmost) node is
        -- often a light or bumper corner off to one side
        local off = math.abs(rel:dot(side) - midS)
        local score = p - max(0, h - midH) * 0.5 - off * 1.5
        if score > hookScore then hook, hookScore = n.cid, score end
      end
    end
  end
  if not hook or #cids == 0 then return nil end

  local res = {hook = hook, nodes = cids, weights = makeWeights(cids)}
  winchPointCache[rear] = res
  return res
end

-- For a target vehicle: the node closest to worldPos becomes the hook, the
-- force is spread over nodes within 0.7 m of it (at least 6 nodes).
local function pickNodesNear(worldPos)
  local objPos = obj:getPosition()
  local list = {}
  for _, n in pairs(v.data.nodes) do
    if isUsableNode(n) then
      local p = objPos + obj:getNodePosition(n.cid)
      table.insert(list, {cid = n.cid, pos = p, d = (p - worldPos):length()})
    end
  end
  if #list == 0 then return nil end
  table.sort(list, function(a, b) return a.d < b.d end)
  local hook = list[1]
  local cids = {}
  for i, e in ipairs(list) do
    if i <= 6 or (e.pos - hook.pos):length() <= 0.7 then
      table.insert(cids, e.cid)
    end
    if i > 40 then break end
  end
  return {hook = hook.cid, nodes = cids, weights = makeWeights(cids)}
end

local function geLog(txt)
  log("I", "anchorWinch", txt)
  obj:queueGameEngineLua(string.format("if extensions.anchorWinch then extensions.anchorWinch.vehLog(%d,%q) end", obj:getId(), txt))
end

local function hookWorldPos(cid)
  return obj:getPosition() + obj:getNodePosition(cid)
end

-- force is applied around a chosen hook node: the hook plus its neighbours
-- within 0.8 m (at least 10 nodes), weighted by mass. The pull then really
-- comes from that point, while not loading a single node.
local function pickNodesAround(hookCid)
  local sel = pickNodesNear(hookWorldPos(hookCid))
  if not sel then return nil end
  local objPos = obj:getPosition()
  local hookPos = hookWorldPos(hookCid)
  local list = {}
  for _, n in pairs(v.data.nodes) do
    if isUsableNode(n) then
      local p = objPos + obj:getNodePosition(n.cid)
      table.insert(list, {cid = n.cid, d = (p - hookPos):length()})
    end
  end
  table.sort(list, function(a, b) return a.d < b.d end)
  local cids = {}
  for i, e in ipairs(list) do
    if i <= 10 or e.d <= 0.8 then table.insert(cids, e.cid) else break end
  end
  return {hook = hookCid, nodes = cids, weights = makeWeights(cids)}
end

---------------------------------------------------------------------------
-- attach points offered on this vehicle: front, rear, and any coupler
-- (tow hitch, pintle, gooseneck, fifth wheel, trailer tongue)
---------------------------------------------------------------------------
local couplerLabels = {
  tow_hitch = "Tow hitch", pintle = "Pintle hitch", gooseneck_hitch = "Gooseneck hitch",
  fifthwheel = "Fifth wheel", fifthwheel_v2 = "Fifth wheel",
}
local attachPoints = nil -- list of {id=, label=, cid=}

local function getAttachPoints()
  if attachPoints then return attachPoints end
  local list = {}
  local f, r = pickWinchNodes(false), pickWinchNodes(true)
  if f then table.insert(list, {id = "front", label = "Front", cid = f.hook}) end
  if r then table.insert(list, {id = "rear", label = "Rear", cid = r.hook}) end
  local seen = {}
  for _, n in pairs(v.data.nodes or {}) do
    local tag = n.couplerTag or n.tag
    if n.cid and tag and couplerLabels[tag] then
      local key = tag .. (n.couplerTag and "" or "_tongue")
      if not seen[key] then
        seen[key] = true
        local label = couplerLabels[tag] .. (n.couplerTag and "" or " (tongue)")
        table.insert(list, {id = key, label = label, cid = n.cid})
      end
    end
  end
  attachPoints = list
  return list
end

local function findAttachPoint(id)
  for _, p in ipairs(getAttachPoints()) do
    if p.id == id then return p end
  end
  return nil
end

---------------------------------------------------------------------------
-- physics
---------------------------------------------------------------------------
local function onPhysicsStep(dt)
  if endCount == 0 then return end
  for _, e in pairs(ends) do
    if e.ready then
      -- stretch rate = relative velocity of the two ends along the cable
      tmpVel:set(obj:getNodeVelocityVector(e.hook))
      tmpVel:setSub(e.otherVel)
      local rate = tmpVel:dot(e.dir)
      e.stretch = e.stretch + rate * dt

      local tension = 0
      if e.stretch > 0 then
        tension = e.k * e.stretch + e.c * rate
        if tension < 0 then tension = 0 end
        if tension > e.cap then tension = e.cap end
      end
      e.tension = tension

      if tension > 0 then
        -- force pulls this end toward the other end (opposite of dir)
        for i, cid in ipairs(e.nodes) do
          tmpForce:setScaled2(e.dir, -tension * e.weights[i])
          obj:applyForceVector(cid, tmpForce)
        end
      end
    end
  end
end

---------------------------------------------------------------------------
-- tow assist: when this vehicle is the one being winched, put it in neutral,
-- release its brakes and steer it toward the winch. Restored on detach.
---------------------------------------------------------------------------
local assist = nil -- {cableId=..., saved={...}}

local function sendDriveInputs(steering, brake, parkingbrake)
  input.event("steering", steering, "FILTER_AI", nil, nil, nil, "ai")
  input.event("throttle", 0, "FILTER_AI", nil, nil, nil, "ai")
  input.event("brake", brake, "FILTER_AI", nil, nil, nil, "ai")
  input.event("parkingbrake", parkingbrake, "FILTER_AI", nil, nil, nil, "ai")
end

local function playerIsDriving()
  return playerInfo and playerInfo.anyPlayerSeated
end

local function startAssist(cableId)
  if assist then assist.cableId = cableId return end
  local saved = {}
  saved.gearIndex = electrics.values.gearIndex
  saved.aiMode = ai and ai.mode
  local mc = controller and controller.mainController
  saved.gearboxBehavior = mc and mc.gearboxBehavior
  -- stop any AI (traffic etc.) from driving it while it is being pulled
  if ai and ai.setMode and saved.aiMode and saved.aiMode ~= "disabled" then pcall(ai.setMode, "disabled") end
  -- "realistic" so an arcade automatic does not hold the brakes at standstill
  if mc and mc.setGearboxMode then pcall(mc.setGearboxMode, "realistic") end
  if mc and mc.shiftToGearIndex then pcall(mc.shiftToGearIndex, 0) end -- neutral
  assist = {cableId = cableId, saved = saved, minGap = 2.0} -- GUESS: never closer than 2 m between hooks
  geLog(string.format("tow assist on: gear was %s now %s, ai was %s, shifter was %s",
    tostring(saved.gearIndex), tostring(electrics.values.gearIndex), tostring(saved.aiMode), tostring(saved.gearboxBehavior)))
end

local function stopAssist()
  if not assist then return end
  local saved = assist.saved
  assist = nil
  sendDriveInputs(0, 0, 1) -- centre the wheel and set the parking brake so it stays put
  local mc = controller and controller.mainController
  if mc and mc.shiftToGearIndex and saved.gearIndex then pcall(mc.shiftToGearIndex, saved.gearIndex) end
  if mc and mc.setGearboxMode and saved.gearboxBehavior then pcall(mc.setGearboxMode, saved.gearboxBehavior) end
  if ai and ai.setMode and saved.aiMode and saved.aiMode ~= "disabled" then pcall(ai.setMode, saved.aiMode) end
end

local function updateAssist(dt)
  if not assist then return end
  local e = ends[assist.cableId]
  if not e then stopAssist() return end
  if playerIsDriving() then return end -- a player took over this vehicle: hands off
  if not e.ready then
    sendDriveInputs(0, 0, 0)
    return
  end

  local fwd = obj:getDirectionVector()
  local up = obj:getDirectionVectorUp()
  local toWinch = -e.dir -- e.dir points from the other end to us
  -- flatten onto the vehicle's ground plane
  toWinch = toWinch - up * toWinch:dot(up)
  local f = fwd - up * fwd:dot(up)
  if toWinch:length() < 1e-3 or f:length() < 1e-3 then return end
  toWinch:normalize(); f:normalize()

  local backwards = f:dot(toWinch) < 0
  if backwards then f = -f end -- being pulled backwards: point the rear at the winch
  local sinA = f:cross(toWinch):dot(up)              -- + when the winch is to the left
  local angle = math.atan2(sinA, f:dot(toWinch))
  -- at speed, the same steering angle turns the vehicle much harder, so the gain
  -- and the maximum lock fall off with speed (full lock at 20 m/s spun it out)
  local speed = obj:getVelocity():length()
  local gain = 1.5 / (1 + (speed / 10) ^ 2)
  local maxSteer = max(0.12, 1 / (1 + (speed / 9) ^ 2))
  local steer = -angle * gain                         -- steering input: + is right
  if backwards then steer = -steer end
  -- yaw damping: counter-steer against fast heading changes to stop fishtailing
  local yawRate = 0
  if assist.prevFwd and dt > 0 then
    yawRate = assist.prevFwd:cross(fwd):dot(up) / dt  -- + when turning left
  end
  assist.prevFwd = vec3(fwd)
  if not backwards then steer = steer + yawRate * 0.12 * min(1, speed / 8) end
  steer = max(-maxSteer, min(maxSteer, steer))
  -- ease the wheel to the target so it does not snap
  assist.steer = (assist.steer or 0) + (steer - (assist.steer or 0)) * min(1, dt * 6)

  -- braking: the towed vehicle should never run into the lead vehicle.
  -- Brakes stay off while the cable is taut (the lead is pulling); as soon as
  -- the cable goes slack, or we are closing in on the lead, we brake.
  local myVel = obj:getVelocity()
  local mySpeed = myVel:length()
  local leadSpeed = e.otherVel:length()
  local rate = (myVel - e.otherVel):dot(e.dir)   -- + = moving apart, - = closing in
  local gap = e.length + e.stretch                 -- current distance between the hooks
  -- Only brake when the cable is clearly SLACK. Any load on the cable means
  -- the lead is pulling, so the brakes must be fully off. (v0.5 bug: the brakes
  -- held until ~7 kN of pull, and a short cable triggered the min-gap brake.)
  local slack = e.stretch < -0.05 and (e.tension or 0) < 200
  local brake = 0
  if slack then
    -- closing in on the lead: brake in proportion to the closing speed
    if rate < -0.1 then brake = max(brake, min(1, (-rate - 0.1) * 0.8)) end
    -- lead (nearly) stopped and we are still rolling: stop
    if leadSpeed < 0.5 and mySpeed > 0.15 then brake = max(brake, 0.8) end
    -- both stopped: hold still on slopes
    if leadSpeed < 0.3 and mySpeed <= 0.15 then brake = max(brake, 0.4) end
    -- cable well slack: we are too close, brake firmly
    if e.stretch < -1.0 then brake = max(brake, 0.6) end
    -- last-resort safety: very close and closing fast -> full brake
    if gap < assist.minGap and rate < -0.3 then brake = 1 end
  end
  if brake == 0 then
    assist.brake = 0 -- release instantly when the lead pulls
  else
    -- apply smoothly so it does not chatter
    assist.brake = (assist.brake or 0) + (brake - (assist.brake or 0)) * min(1, dt * 10)
  end
  sendDriveInputs(assist.steer, assist.brake, 0)

  assist.logT = (assist.logT or 0) + dt
  if assist.logT >= 2 then
    assist.logT = 0
    geLog(string.format("tow assist: brake %.2f steer %.2f slack %s gear %s parkbrake %s speed %.1f",
      assist.brake, assist.steer, tostring(slack), tostring(electrics.values.gearIndex),
      tostring(electrics.values.parkingbrake), mySpeed))
  end
end

---------------------------------------------------------------------------
-- graphics-rate update: resync stretch from real positions, report to GE
---------------------------------------------------------------------------
local function updateGFX(dt)
  local vid = obj:getId()
  updateAssist(dt)

  for id, e in pairs(ends) do
    if e.hasOther then
      local myPos = hookWorldPos(e.hook)
      -- extrapolate the other end by one frame (it is reported with a frame of latency)
      local otherPos = e.otherPos + e.otherVel * dt
      local delta = myPos - otherPos
      local d = delta:length()
      if d > 1e-4 then
        e.dir:set(delta / d)
      end
      -- Both vehicles see each other a couple of frames late. When moving, the lead
      -- then sees the cable longer than it is and the towed one sees it shorter,
      -- which made a fake drag on the lead that grew with speed. Share each side's
      -- view through GE and use the average, so both ends pull equally.
      local raw = d - e.length
      e.rawStretch = raw
      if e.otherStretch then
        local o = max(-0.5, min(0.5, (raw - e.otherStretch) * 0.5))
        e.off = e.off + (o - e.off) * min(1, dt * 8)
      else
        e.off = 0
      end
      e.stretch = raw - e.off
      e.ready = true

      local vel = obj:getNodeVelocityVector(e.hook)
      obj:queueGameEngineLua(string.format(
        "if extensions.anchorWinch then extensions.anchorWinch.onEndReport(%d,%q,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.1f,%.5f) end",
        vid, id, myPos.x, myPos.y, myPos.z, vel.x, vel.y, vel.z, e.tension or 0, e.rawStretch or 0))
    end
  end

  -- winch point preview for the panel / candidate scan (10 Hz)
  reportTimer = reportTimer + dt
  if reportTimer >= 0.1 then
    reportTimer = 0
    local pts = getAttachPoints()
    if #pts > 0 then
      local parts = {}
      for _, p in ipairs(pts) do
        local w = hookWorldPos(p.cid)
        table.insert(parts, string.format("{id=%q,label=%q,x=%.4f,y=%.4f,z=%.4f}", p.id, p.label, w.x, w.y, w.z))
      end
      obj:queueGameEngineLua(string.format(
        "if extensions.anchorWinch then extensions.anchorWinch.onPointsReport(%d,{%s}) end",
        vid, table.concat(parts, ",")))
    end
  end
end

---------------------------------------------------------------------------
-- API called from the game engine
---------------------------------------------------------------------------

-- mode: "winch" (this vehicle owns the winch) or "target" (this vehicle is
-- being pulled; the hook is chosen near hx,hy,hz)
local function addEnd(cableId, mode, rear, hx, hy, hz, length, k, c, cap, towAssist)
  local sel
  if mode == "winch" then
    -- `rear` carries the attach point id ("front", "rear", "tow_hitch", ...)
    local pid = type(rear) == "string" and rear or (rear and "rear" or "front")
    local ap = findAttachPoint(pid) or findAttachPoint("front")
    sel = ap and pickNodesAround(ap.cid)
  else
    sel = pickNodesNear(vec3(hx, hy, hz))
  end
  if not sel then
    log("E", "anchorWinch", "could not pick nodes for cable end " .. tostring(cableId))
    return
  end
  if not ends[cableId] then endCount = endCount + 1 end
  ends[cableId] = {
    hook = sel.hook, nodes = sel.nodes, weights = sel.weights,
    length = length, k = k, c = c, cap = cap,
    otherPos = vec3(), otherVel = vec3(), dir = vec3(0, 0, 1),
    stretch = 0, tension = 0, hasOther = false, ready = false, rawStretch = 0, off = 0,
  }
  ends[cableId].isTarget = (mode == "target")
  geLog(string.format("cable end %s added as %s: hook node %d, force spread over %d nodes", cableId, mode, sel.hook, #sel.nodes))
  if mode == "target" and towAssist then startAssist(cableId) end
end

-- tow speed limit for the lead vehicle, using the game's own temporary
-- top-speed limiter in the vehicle controller. mps <= 0 turns it off.
local limiterOn = false
local function setSpeedLimit(mps)
  local mc = controller and controller.mainController
  if not (mc and mc.setTopSpeedLimitTemporary and mc.setTopSpeedLimitTemporaryActive) then return end
  mps = tonumber(mps) or 0
  if mps > 0 then
    pcall(mc.setTopSpeedLimitTemporary, mps)
    pcall(mc.setTopSpeedLimitTemporaryActive, true)
    if not limiterOn then geLog(string.format("tow speed limit on: %.1f m/s", mps)) end
    limiterOn = true
  elseif limiterOn then
    pcall(mc.setTopSpeedLimitTemporaryActive, false)
    limiterOn = false
    geLog("tow speed limit off")
  end
end

local function removeEnd(cableId)
  if ends[cableId] then
    ends[cableId] = nil
    endCount = endCount - 1
  end
  if endCount <= 0 then setSpeedLimit(0) end
  if assist and assist.cableId == cableId then stopAssist() end
end

local function removeAll()
  setSpeedLimit(0)
  stopAssist()
  ends = {}
  endCount = 0
end

-- called every frame by the GE with the other end's state and cable length
local function setOther(cableId, px, py, pz, vx, vy, vz, length, cap, otherStretch)
  local e = ends[cableId]
  if not e then return end
  e.otherStretch = otherStretch -- the other vehicle's own view of the stretch (nil for static anchors)
  e.otherPos:set(px, py, pz)
  e.otherVel:set(vx, vy, vz)
  e.length = length
  if cap then e.cap = cap end
  e.hasOther = true
end

local function setWinchPointRear(rear)
  winchPointRear = rear and true or false
  reportTimer = 1 -- report immediately
end

local function onReset()
  -- GE detaches cables when a vehicle is reset; clear our side too
  assist = nil -- reset already restored the vehicle's controls
  removeAll()
  winchPointCache = {}
  attachPoints = nil
end

local function onExtensionLoaded()
  -- turn on the per-physics-step hook (onPhysicsStep) for extensions
  if enablePhysicsStepHook then enablePhysicsStepHook() end
  return true
end

M.onExtensionLoaded = onExtensionLoaded
M.onPhysicsStep = onPhysicsStep
M.updateGFX = updateGFX
M.onReset = onReset

M.addEnd = addEnd
M.removeEnd = removeEnd
M.removeAll = removeAll
M.setSpeedLimit = setSpeedLimit
M.setOther = setOther
M.setWinchPointRear = setWinchPointRear
M.setTowAssist = function(on)
  if not on then stopAssist() return end
  for id, e in pairs(ends) do if e.isTarget then startAssist(id) end end
end

return M
