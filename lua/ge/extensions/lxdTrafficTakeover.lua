-- LXD Traffic Takeover v0.16 - full traffic orbit and persistent player control
local M = {}

local MAX_DISTANCE = 30 -- meters
local SHOCKWAVE_RADIUS = 100
local STREAK_WINDOW = 25 -- seconds to keep a hijack chain alive

local state = {
  originalVehId = nil,
  currentVehId = nil,
  hijackCount = 0,
  streak = 0,
  lastHijackTime = 0,
  mood = 'traffic', -- 'traffic' | 'span' | 'flee'
  nearestId = nil,
  nearestDist = nil
}

local effectRadius = 30

local forceField = {
  enabled = false,
  mode = 'repel',
  strength = 1
}

local trafficFrozen = false
local carTornado = {
  enabled = false,
  elapsed = 0,
  remaining = 0
}
local chaosRoulette = {
  enabled = false,
  elapsed = 0,
  interval = 10
}
local frozenVehicles = {}
local resetGuard = {}
local chaosMeter = 0
local droppedVehicles = {}

local CHAOS_RADIUS = 40
local telemetryElapsed = 0
local freezeRefresh = 0
local forceFieldLoadAttempted = false

local findNearestVehicle
local applyMoodToVehicle

local function nowSec()
  if os and os.clock then
    return os.clock()
  end
  return 0
end

local function pushState()
  if guihooks and guihooks.trigger then
    guihooks.trigger('LXDTakeoverState', {
      originalVehId = state.originalVehId,
      currentVehId = state.currentVehId,
      hijackCount = state.hijackCount,
      streak = state.streak,
      mood = state.mood,
      nearestId = state.nearestId,
      nearestDist = state.nearestDist,
      effectRadius = effectRadius,
      droppedVehicleCount = (function()
        local count = 0
        for _ in pairs(droppedVehicles) do count = count + 1 end
        return count
      end)(),
      forceFieldEnabled = forceField.enabled,
      forceFieldMode = forceField.mode,
      forceFieldStrength = forceField.strength,
      trafficFrozen = trafficFrozen,
      carTornado = carTornado.enabled,
      chaosRoulette = chaosRoulette.enabled,
      chaosMeter = chaosMeter,
      activeEffects = M.getActiveEffects and M.getActiveEffects() or {}
    })
  end
end

local function removeFromTrafficManager(vehId)
  if gameplay_traffic and gameplay_traffic.removeTraffic then
    gameplay_traffic.removeTraffic(vehId)
  elseif gameplay_traffic and gameplay_traffic.trafficData then
    gameplay_traffic.trafficData[vehId] = nil
  end
end

local function syncTrafficAnchor(newVehId)
  if gameplay_traffic and gameplay_traffic.setFocus then
    gameplay_traffic.setFocus('vehicle', {vehId = newVehId})
  end
end

local function updateForceFieldMultiplier()
  if not gameplay_forceField and not forceFieldLoadAttempted and extensions and extensions.load then
    forceFieldLoadAttempted = true
    extensions.load('gameplay_forceField')
  end
  if gameplay_forceField and gameplay_forceField.setForceMultiplier then
    local direction = forceField.mode == 'attract' and -1 or 1
    gameplay_forceField.setForceMultiplier(direction * forceField.strength)
  end
end

local function getVehiclesInRadius(center, radius, excludeId)
  local vehicles = {}
  local radius2 = radius * radius
  for i = 0, be:getObjectCount() - 1 do
    local veh = be:getObject(i)
    if veh and veh:getID() ~= excludeId then
      local pos = veh:getPosition()
      if pos then
        local dx, dy, dz = pos.x - center.x, pos.y - center.y, pos.z - center.z
        local dist2 = dx * dx + dy * dy + dz * dz
        if dist2 <= radius2 then
          vehicles[#vehicles + 1] = {vehicle = veh, x = dx, y = dy, z = dz, dist2 = dist2}
        end
      end
    end
  end
  return vehicles
end

local function getAllVehicles(excludeId)
  local vehicles = {}
  for i = 0, be:getObjectCount() - 1 do
    local veh = be:getObject(i)
    if veh and veh:getID() ~= excludeId then
      vehicles[#vehicles + 1] = veh
    end
  end
  return vehicles
end

local function sendBodyImpulse(veh, x, y, z, duration)
  if not veh then return end
  veh:queueLuaCommand(string.format(
    'if thrusters and thrusters.applyAccel then thrusters.applyAccel(vec3(%.2f,%.2f,%.2f),%.3f) end',
    x, y, z, duration or 0.12))
end

local function sendWorldImpulse(veh, x, y, z, duration)
  local forward = veh:getDirectionVector()
  local rightX, rightY = forward.y, -forward.x
  local localX = x * rightX + y * rightY
  local localY = x * forward.x + y * forward.y
  sendBodyImpulse(veh, localX, localY, z, duration)
end

local function updateChaosMeter()
  local effects = 0
  if forceField.enabled then effects = effects + 1 end
  if trafficFrozen then effects = effects + 1 end
  if carTornado.enabled then effects = effects + 1 end
  if chaosRoulette.enabled then effects = effects + 1 end
  local player = be:getPlayerVehicle(0)
  local nearbyCount = player and #getVehiclesInRadius(player:getPosition(), CHAOS_RADIUS, player:getID()) or 0
  chaosMeter = math.min(100, effects * 15 + math.min(nearbyCount, 10) * 5)
end

function M.getActiveEffects()
  local effects = {}
  if trafficFrozen then effects[#effects + 1] = 'Traffic Freeze' end
  if carTornado.enabled then effects[#effects + 1] = 'Car Tornado' end
  if chaosRoulette.enabled then effects[#effects + 1] = 'Chaos Roulette' end
  if forceField.enabled then effects[#effects + 1] = 'Force Field: ' .. forceField.mode end
  return effects
end

local function setTrafficFrozen(enabled)
  trafficFrozen = enabled == true
  local player = be:getPlayerVehicle(0)
  local playerId = player and player:getID() or -1

  if trafficFrozen then
    frozenVehicles = {}
    for i = 0, be:getObjectCount() - 1 do
      local veh = be:getObject(i)
      if veh and veh:getID() ~= playerId then
        frozenVehicles[veh:getID()] = true
        veh:queueLuaCommand('controller.setFreeze(1); ai.setMode("disabled")')
      end
    end
  else
    for id in pairs(frozenVehicles) do
      local veh = be:getObjectByID(id)
      if veh then
        veh:queueLuaCommand('controller.setFreeze(0)')
        if not player or id ~= playerId then
          applyMoodToVehicle(veh, state.mood)
        end
      end
    end
    frozenVehicles = {}
    freezeRefresh = 0
  end
end

local function refreshFrozenTraffic(player)
  if not trafficFrozen then return end
  local playerId = player and player:getID() or -1
  for i = 0, be:getObjectCount() - 1 do
    local veh = be:getObject(i)
    if veh and veh:getID() ~= playerId then
      local id = veh:getID()
      if not frozenVehicles[id] then frozenVehicles[id] = true end
      veh:queueLuaCommand('controller.setFreeze(1); ai.setMode("disabled")')
    end
  end
end

local function yeetVehicle(veh)
  sendBodyImpulse(veh, 0, 0, 65, 0.45)
end

local function yeetVehiclesInRadius(player)
  local targets = getVehiclesInRadius(player:getPosition(), effectRadius, player:getID())
  for _, target in ipairs(targets) do
    yeetVehicle(target.vehicle)
  end
  return #targets
end

local function triggerShockwave()
  local player = be:getPlayerVehicle(0)
  if not player then return end
  for _, item in ipairs(getVehiclesInRadius(player:getPosition(), SHOCKWAVE_RADIUS, player:getID())) do
    local dist = math.sqrt(item.dist2)
    if dist > 0.1 then
      local strength = 10 + 28 * (1 - math.min(1, dist / SHOCKWAVE_RADIUS))
      sendWorldImpulse(item.vehicle, item.x / dist * strength, item.y / dist * strength, 3, 0.35)
    end
  end
end

local function triggerTrafficPanic()
  local player = be:getPlayerVehicle(0)
  if not player then return end
  for _, item in ipairs(getVehiclesInRadius(player:getPosition(), CHAOS_RADIUS, player:getID())) do
    item.vehicle:queueLuaCommand('ai.setMode("flee"); ai.setAggression(1); ai.setSpeedMode("off"); ai.driveInLane("off"); ai.reset()')
  end
end

local function triggerRandomChaosEffect()
  local effects = {'yeet', 'panic', 'shockwave', 'freeze', 'tornado'}
  local choice = effects[math.random(1, #effects)]
  if choice == 'yeet' then
    local player = be:getPlayerVehicle(0)
    if player then yeetVehiclesInRadius(player) end
  elseif choice == 'panic' then
    triggerTrafficPanic()
  elseif choice == 'shockwave' then
    triggerShockwave()
  elseif choice == 'freeze' then
    setTrafficFrozen(not trafficFrozen)
  else
    carTornado.enabled = true
    carTornado.remaining = 5
    carTornado.elapsed = 0
  end
  log('I', 'LXD_TrafficTakeover', 'Chaos Roulette triggered: ' .. choice)
end

local function updateCarTornado(dt, player)
  if not carTornado.enabled then return end
  carTornado.remaining = carTornado.remaining - dt
  carTornado.elapsed = carTornado.elapsed + dt
  if carTornado.remaining <= 0 then
    carTornado.enabled = false
    updateChaosMeter()
    pushState()
    return
  end
  if carTornado.elapsed < 0.15 or not player then return end
  carTornado.elapsed = 0
  local center = player:getPosition()
  for _, vehicle in ipairs(getAllVehicles(player:getID())) do
    local pos = vehicle:getPosition()
    if pos then
      local dx, dy, dz = pos.x - center.x, pos.y - center.y, pos.z - center.z
      local radius = math.sqrt(dx * dx + dy * dy)
      if radius > 1 then
        local targetRadius = 22
        local radialAccel = math.max(-35, math.min(35, (targetRadius - radius) * 1.8))
        local tangentialAccel = math.min(38, 22 * 22 / math.max(radius, 8))
        local ax = dx / radius * radialAccel - dy / radius * tangentialAccel
        local ay = dy / radius * radialAccel + dx / radius * tangentialAccel
        local az = math.max(-15, math.min(32, 9.8 + (22 - dz) * 1.2))
        sendWorldImpulse(vehicle, ax, ay, az, 0.22)
      end
    end
  end
end

local function callFunstuff(action)
  if not core_funstuff and extensions and extensions.load then
    extensions.load('core_funstuff')
  end

  local fn = core_funstuff and core_funstuff[action]
  if type(fn) ~= 'function' then
    log('W', 'LXD_TrafficTakeover', 'BeamNG fun action unavailable: ' .. action)
    return false
  end

  fn()
  return true
end

findNearestVehicle = function(player)
  local pos = player:getPosition()
  if not pos then return nil, nil end

  local best = nil
  local bestDist2 = MAX_DISTANCE * MAX_DISTANCE

  for i = 0, be:getObjectCount() - 1 do
    local vehicle = be:getObject(i)
    if vehicle and vehicle:getID() ~= player:getID() then
      local p = vehicle:getPosition()
      if p then
        local dx, dy, dz = p.x - pos.x, p.y - pos.y, p.z - pos.z
        local dist2 = dx * dx + dy * dy + dz * dz
        if dist2 < bestDist2 then
          best = vehicle
          bestDist2 = dist2
        end
      end
    end
  end

  if best then
    return best, math.sqrt(bestDist2)
  end
  return nil, nil
end

applyMoodToVehicle = function(veh, mood)
  if not veh then return end
  if mood == 'flee' then
    veh:queueLuaCommand('ai.setMode("flee"); ai.reset()')
  elseif mood == 'span' then
    veh:queueLuaCommand('ai.setMode("span"); ai.reset()')
  else
    veh:queueLuaCommand('ai.setMode("traffic"); ai.reset()')
  end
end

local function takeVehicle(best, player)
  local playerId = player:getID()
  if not state.originalVehId then
    state.originalVehId = playerId
  end

  if not best then
    state.nearestId = nil
    state.nearestDist = nil
    pushState()
    return false
  end

  local bestId = best:getID()

  be:enterVehicle(0, best)
  best:queueLuaCommand('ai.setMode("disabled")')
  removeFromTrafficManager(bestId)

  -- 2. Return previous car to AI traffic using current mood
  removeFromTrafficManager(playerId)
  applyMoodToVehicle(player, state.mood)

  -- 3. Re-anchor traffic spawning to the new car
  syncTrafficAnchor(bestId)

  -- 4. Update telemetry & streak
  local t = nowSec()
  if state.hijackCount > 0 and (t - state.lastHijackTime) <= STREAK_WINDOW then
    state.streak = state.streak + 1
  else
    state.streak = 1
  end
  state.lastHijackTime = t
  state.hijackCount = state.hijackCount + 1
  state.currentVehId = bestId
  state.nearestId = nil
  state.nearestDist = nil

  pushState()
  log('I', 'LXD_TrafficTakeover', string.format('Took over #%d (streak %d).', bestId, state.streak))
  return true
end

function M.takeNearest()
  local player = be:getPlayerVehicle(0)
  if not player then
    log('W', 'LXD_TrafficTakeover', 'Get into a vehicle first.')
    return
  end

  local best = findNearestVehicle(player)
  if not best then
    state.nearestId = nil
    state.nearestDist = nil
    pushState()
    log('I', 'LXD_TrafficTakeover', 'No other vehicle within 30m.')
    return
  end
  takeVehicle(best, player)
end

function M.takeRandom()
  local player = be:getPlayerVehicle(0)
  if not player then
    log('W', 'LXD_TrafficTakeover', 'Get into a vehicle first.')
    return
  end
  local nearby = getVehiclesInRadius(player:getPosition(), MAX_DISTANCE, player:getID())
  if #nearby == 0 then
    log('I', 'LXD_TrafficTakeover', 'No vehicles within 30m to take over.')
    return
  end
  takeVehicle(nearby[math.random(1, #nearby)].vehicle, player)
end

function M.returnToOriginal()
  if not state.originalVehId then
    log('I', 'LXD_TrafficTakeover', 'No original vehicle saved.')
    return
  end

  local orig = be:getObjectByID(state.originalVehId)
  if not orig then
    log('W', 'LXD_TrafficTakeover', 'Original vehicle no longer exists.')
    return
  end

  local current = be:getPlayerVehicle(0)
  if current and current:getID() ~= state.originalVehId then
    removeFromTrafficManager(current:getID())
    applyMoodToVehicle(current, state.mood)
  end

  be:enterVehicle(0, orig)
  orig:queueLuaCommand('ai.setMode("disabled")')
  removeFromTrafficManager(state.originalVehId)
  state.currentVehId = state.originalVehId
  syncTrafficAnchor(state.originalVehId)
  pushState()
end

function M.setForceField(mode, enabled, strength)
  if mode == 'attract' or mode == 'repel' then
    forceField.mode = mode
  end
  if strength ~= nil then
    forceField.strength = math.max(0.1, math.min(5, tonumber(strength) or forceField.strength))
  end
  if enabled ~= nil then
    forceField.enabled = enabled == true
  end

  updateForceFieldMultiplier()
  if gameplay_forceField then
    if forceField.enabled then
      gameplay_forceField.activate()
    else
      gameplay_forceField.deactivate()
    end
  end
  updateChaosMeter()
  pushState()
end

function M.setTrafficFrozen(enabled)
  setTrafficFrozen(enabled)
  updateChaosMeter()
  pushState()
end

function M.toggleTrafficFrozen()
  M.setTrafficFrozen(not trafficFrozen)
end

function M.yeetNearest()
  local player = be:getPlayerVehicle(0)
  if not player then
    log('W', 'LXD_TrafficTakeover', 'Get into a vehicle before yeeting nearby vehicles.')
    return
  end
  local yeeted = yeetVehiclesInRadius(player)
  if yeeted == 0 then
    log('I', 'LXD_TrafficTakeover', 'No vehicles within ' .. effectRadius .. 'm to yeet.')
    return
  end
  log('I', 'LXD_TrafficTakeover', 'Yeeted ' .. yeeted .. ' nearby vehicle(s).')
end

function M.setEffectRadius(radius)
  local value = tonumber(radius)
  if not value then
    log('W', 'LXD_TrafficTakeover', 'Effect radius must be a number.')
    return
  end
  effectRadius = math.max(5, math.min(100, value))
  pushState()
end

function M.dropVehiclesOnPlayer(count)
  local player = be:getPlayerVehicle(0)
  if not player then
    log('W', 'LXD_TrafficTakeover', 'Get into a vehicle before dropping cars.')
    return
  end

  local requested = math.max(1, math.min(65, math.floor(tonumber(count) or 15)))
  local playerPos = player:getPosition()
  if not playerPos then
    log('W', 'LXD_TrafficTakeover', 'Could not read the player vehicle position.')
    return
  end
  local targets = {}
  for _, vehicle in ipairs(getAllVehicles(player:getID())) do
    local pos = vehicle:getPosition()
    if pos and vehicle.setPositionRotation and not droppedVehicles[vehicle:getID()] then
      local dx, dy, dz = pos.x - playerPos.x, pos.y - playerPos.y, pos.z - playerPos.z
      targets[#targets + 1] = {
        vehicle = vehicle,
        distance2 = dx * dx + dy * dy + dz * dz
      }
    end
  end

  table.sort(targets, function(a, b)
    return a.distance2 < b.distance2
  end)

  local dropCount = math.min(requested, #targets)
  if dropCount == 0 then
    log('I', 'LXD_TrafficTakeover', 'No spawned vehicles are available to drop.')
    return
  end

  for i = 1, dropCount do
    local target = targets[i]
    local vehicle = target.vehicle
    local gridIndex = i - 1
    local column = gridIndex % 5
    local row = math.floor(gridIndex / 5) % 5
    local layer = math.floor(gridIndex / 25)
    local x = playerPos.x + (column - 2) * 3.5
    local y = playerPos.y + (row - 2) * 3.5
    local z = playerPos.z + 18 + layer * 6

    droppedVehicles[vehicle:getID()] = true
    vehicle:queueLuaCommand('ai.setMode("disabled")')
    removeFromTrafficManager(vehicle:getID())
    vehicle:setPositionRotation(x, y, z, 0, 0, 0, 1)
  end

  log('I', 'LXD_TrafficTakeover', 'Dropped ' .. dropCount .. ' spawned vehicle(s) above you.')
  pushState()
end

function M.respawnDroppedVehicles()
  local restored = 0
  local missing = 0
  local failed = 0
  local player = be:getPlayerVehicle(0)
  local trafficApi = gameplay_traffic
  if not trafficApi and extensions and extensions.load then
    extensions.load('gameplay_traffic')
    trafficApi = gameplay_traffic
  end

  local roadMap = map and map.getMap and map.getMap()
  local roadMapAvailable = roadMap and roadMap.nodes and next(roadMap.nodes) ~= nil
  if not player or not trafficApi or not trafficApi.insertTraffic or not trafficApi.forceTeleport or not roadMapAvailable then
    log('E', 'LXD_TrafficTakeover', 'Cannot respawn dropped cars onto roads: traffic or road map APIs are unavailable.')
    return
  end

  if trafficApi.setFocus then
    trafficApi.setFocus('vehicle', {vehId = player:getID()})
  end

  for id in pairs(droppedVehicles) do
    local vehicle = be:getObjectByID(id)
    if vehicle then
      local trafficData = trafficApi.getTrafficData and trafficApi.getTrafficData() or {}
      local inserted, insertErr = true, nil
      if not trafficData[id] then
        inserted, insertErr = pcall(trafficApi.insertTraffic, id, false, true)
      end

      local placed, placeErr = false, nil
      if inserted then
        placed, placeErr = pcall(trafficApi.forceTeleport, id, nil, nil, 30, 250, 80)
      end
      if inserted and placed then
        applyMoodToVehicle(vehicle, 'traffic')
        droppedVehicles[id] = nil
        restored = restored + 1
      else
        if trafficApi.removeTraffic then trafficApi.removeTraffic(id) end
        failed = failed + 1
        local err = insertErr or placeErr
        log('E', 'LXD_TrafficTakeover', 'Could not restore dropped vehicle #' .. id .. ': ' .. tostring(err))
      end
    else
      missing = missing + 1
    end
  end

  if restored == 0 then
    log('I', 'LXD_TrafficTakeover', 'No dropped vehicles are available to respawn.')
  else
    log('I', 'LXD_TrafficTakeover', 'Respawned ' .. restored .. ' dropped vehicle(s).')
  end
  if missing > 0 then
    log('W', 'LXD_TrafficTakeover', missing .. ' dropped vehicle(s) no longer exist and could not be respawned.')
  end
  if failed > 0 then
    log('W', 'LXD_TrafficTakeover', failed .. ' dropped vehicle(s) could not be placed safely; they remain available to retry.')
  end
  pushState()
end

function M.toggleCarTornado(enabled)
  carTornado.enabled = enabled == true
  carTornado.remaining = carTornado.enabled and 15 or 0
  carTornado.elapsed = 0
  updateChaosMeter()
  pushState()
end

function M.shockwave()
  triggerShockwave()
end

function M.trafficPanic()
  triggerTrafficPanic()
end

function M.setChaosRoulette(enabled)
  chaosRoulette.enabled = enabled == true
  chaosRoulette.elapsed = 0
  updateChaosMeter()
  pushState()
end

function M.emergencyStop()
  M.setChaosRoulette(false)
  M.toggleCarTornado(false)
  M.setTrafficFrozen(false)
  if forceField.enabled then
    M.setForceField(forceField.mode, false, forceField.strength)
  end
  local player = be:getPlayerVehicle(0)
  local playerId = player and player:getID() or -1
  for i = 0, be:getObjectCount() - 1 do
    local veh = be:getObject(i)
    if veh and veh:getID() ~= playerId then
      applyMoodToVehicle(veh, state.mood)
    end
  end
  resetGuard = {}
  updateChaosMeter()
  pushState()
end

function M.boostPlayer()
  callFunstuff('boost')
end

function M.launchPlayer()
  callFunstuff('flingUpward')
end

function M.fireVehicleGun()
  local player = be:getPlayerVehicle(0)
  if not player then
    log('W', 'LXD_TrafficTakeover', 'Get into a vehicle before firing.')
    return
  end

  local playerPos = player:getPosition()
  local exploded = 0
  for i = 0, be:getObjectCount() - 1 do
    local target = be:getObject(i)
    if target and target:getID() ~= player:getID() then
      local pos = target:getPosition()
      if pos then
        local dx, dy, dz = pos.x - playerPos.x, pos.y - playerPos.y, pos.z - playerPos.z
        if dx * dx + dy * dy + dz * dz <= effectRadius * effectRadius then
          target:queueLuaCommand('fire.explodeVehicle()')
          exploded = exploded + 1
        end
      end
    end
  end
  if exploded == 0 then
    log('I', 'LXD_TrafficTakeover', 'No vehicles within ' .. effectRadius .. 'm to explode.')
    return
  end

  log('I', 'LXD_TrafficTakeover', 'Exploded ' .. exploded .. ' nearby vehicle(s).')
end

function M.onVehicleResetted(id)
  local player = be:getPlayerVehicle(0)
  if player and player:getID() == id then
    player:queueLuaCommand('ai.setMode("disabled")')
    removeFromTrafficManager(id)
    resetGuard = {vehicleId = id, remaining = 0.8, elapsed = 0, retried = false}
  end
end

function M.onPursuitModeUpdate(targetId, data)
  local player = be:getPlayerVehicle(0)
  if not player or player:getID() ~= targetId or not data or (tonumber(data.mode) or 0) < 1 then
    return
  end

  player:queueLuaCommand('ai.setMode("disabled")')
  removeFromTrafficManager(targetId)
end

function M.onPursuitAction(targetId, action)
  if action == 'start' then
    M.onPursuitModeUpdate(targetId, {mode = 1})
  end
end

function M.onVehicleSwitched()
  local player = be:getPlayerVehicle(0)
  if player then
    state.currentVehId = player:getID()
    player:queueLuaCommand('ai.setMode("disabled")')
    removeFromTrafficManager(player:getID())
  end
  if forceField.enabled then
    updateForceFieldMultiplier()
    if gameplay_forceField and gameplay_forceField.activate then
      gameplay_forceField.activate()
    end
  end
  pushState()
end

function M.cycleTrafficMood()
  if state.mood == 'traffic' then
    state.mood = 'span'
  elseif state.mood == 'span' then
    state.mood = 'flee'
  else
    state.mood = 'traffic'
  end

  local player = be:getPlayerVehicle(0)
  local playerId = player and player:getID() or -1

  for i = 0, be:getObjectCount() - 1 do
    local veh = be:getObject(i)
    if veh and veh:getID() ~= playerId and veh:getID() ~= state.originalVehId then
      applyMoodToVehicle(veh, state.mood)
    end
  end

  pushState()
  log('I', 'LXD_TrafficTakeover', 'Traffic mood set to ' .. state.mood)
end

function M.pulseTraffic()
  local player = be:getPlayerVehicle(0)
  if not player then return end
  if trafficFrozen then
    log('W', 'LXD_TrafficTakeover', 'Resume traffic before triggering a traffic surge.')
    return
  end
  local playerId = player:getID()

  for i = 0, be:getObjectCount() - 1 do
    local veh = be:getObject(i)
    if veh and veh:getID() ~= playerId then
      veh:queueLuaCommand('ai.setSpeedMode("off"); ai.reset()')
      veh:queueLuaCommand('if electrics then electrics.set_warn_signal(1) end')
      veh:queueLuaCommand('ai.setSpeed(38)') -- ~85 mph surge
    end
  end
  log('I', 'LXD_TrafficTakeover', 'Triggered traffic surge pulse.')
end

function M.onUpdate(dtReal, dtSim)
  local dt = math.max(0, math.min(tonumber(dtSim) or tonumber(dtReal) or 0, 0.1))
  local player = be:getPlayerVehicle(0)
  updateCarTornado(dt, player)

  freezeRefresh = freezeRefresh + dt
  if trafficFrozen and freezeRefresh >= 0.5 then
    freezeRefresh = 0
    refreshFrozenTraffic(player)
  end

  if chaosRoulette.enabled then
    chaosRoulette.elapsed = chaosRoulette.elapsed + dt
    if chaosRoulette.elapsed >= chaosRoulette.interval then
      chaosRoulette.elapsed = chaosRoulette.elapsed - chaosRoulette.interval
      triggerRandomChaosEffect()
    end
  end

  if resetGuard.vehicleId then
    resetGuard.elapsed = resetGuard.elapsed + dt
    resetGuard.remaining = resetGuard.remaining - dt
    if resetGuard.elapsed >= 0.35 and not resetGuard.retried then
      resetGuard.elapsed = 0
      local resetVehicle = be:getPlayerVehicle(0)
      if resetVehicle and resetVehicle:getID() == resetGuard.vehicleId then
        resetVehicle:queueLuaCommand('ai.setMode("disabled")')
        removeFromTrafficManager(resetGuard.vehicleId)
      end
      resetGuard.retried = true
    end
    if resetGuard.remaining <= 0 then resetGuard = {} end
  end

  if not player then return end
  local best, dist = findNearestVehicle(player)
  local newNearestId = best and best:getID() or nil
  local newDist = dist and math.floor(dist) or nil

  telemetryElapsed = telemetryElapsed + dt
  if newNearestId ~= state.nearestId or newDist ~= state.nearestDist or telemetryElapsed >= 0.5 then
    state.nearestId = newNearestId
    state.nearestDist = newDist
    telemetryElapsed = 0
    updateChaosMeter()
    pushState()
  end
end

function M.getState()
  pushState()
  return state
end

function M.onClientEndMission()
  if forceField.enabled and gameplay_forceField then
    gameplay_forceField.deactivate()
  end
  forceField.enabled = false
  trafficFrozen = false
  carTornado.enabled = false
  chaosRoulette.enabled = false
  frozenVehicles = {}
  resetGuard = {}
end

return M
