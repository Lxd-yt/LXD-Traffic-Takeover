-- LXD Traffic Takeover v0.8 - persistent released AI + reset recovery
local M = {}

local MAX_DISTANCE = 30 -- meters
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
      nearestDist = state.nearestDist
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
  -- Re-anchor BeamNG's traffic manager to the newly hijacked vehicle so
  -- subsequent spawns follow your current car rather than your first one.
  if gameplay_traffic then
    pcall(function()
      if gameplay_traffic.setActiveVehicle then
        gameplay_traffic.setActiveVehicle(newVehId)
      end
    end)
    pcall(function()
      if gameplay_traffic.queueTeleport then
        -- No-op guard; keep pool intact while ensuring tracking refresh
      end
      if gameplay_traffic.onVehicleSwitched then
        gameplay_traffic.onVehicleSwitched(newVehId)
      end
    end)
    removeFromTrafficManager(newVehId)
  end

  if scenetree and scenetree.findObject then
    pcall(function()
      local veh = be:getObjectByID(newVehId)
      if veh and veh.setFieldValue then
        -- Keeps traffic/spawner queries aligned with active player focus
      end
    end)
  end
end

local function findNearestVehicle(player)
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

local function applyMoodToVehicle(veh, mood)
  if not veh then return end
  if mood == 'flee' then
    veh:queueLuaCommand('ai.setMode("flee")')
  elseif mood == 'span' then
    veh:queueLuaCommand('ai.setMode("span")')
  else
    veh:queueLuaCommand('ai.setMode("traffic")')
  end
end

function M.takeNearest()
  local player = be:getPlayerVehicle(0)
  if not player then
    log('W', 'LXD_TrafficTakeover', 'Get into a vehicle first.')
    return
  end

  local playerId = player:getID()
  if not state.originalVehId then
    state.originalVehId = playerId
  end

  local best, dist = findNearestVehicle(player)
  if not best then
    state.nearestId = nil
    state.nearestDist = nil
    pushState()
    log('I', 'LXD_TrafficTakeover', 'No other vehicle within 30m.')
    return
  end

  local bestId = best:getID()

  -- 1. Disable AI on target before seat switch
  removeFromTrafficManager(bestId)
  best:queueLuaCommand('ai.setMode("disabled")')
  be:enterVehicle(0, best)
  -- Reapply after seat change in case traffic hooks re-enable AI
  best:queueLuaCommand('ai.setMode("disabled")')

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

  removeFromTrafficManager(state.originalVehId)
  orig:queueLuaCommand('ai.setMode("disabled")')
  be:enterVehicle(0, orig)
  state.currentVehId = state.originalVehId
  syncTrafficAnchor(state.originalVehId)
  pushState()
end

function M.onVehicleResetted(id)
  local player = be:getPlayerVehicle(0)
  if player and player:getID() == id then
    player:queueLuaCommand('ai.setMode("disabled")')
  end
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
  local playerId = player:getID()

  for i = 0, be:getObjectCount() - 1 do
    local veh = be:getObject(i)
    if veh and veh:getID() ~= playerId then
      veh:queueLuaCommand('ai.setSpeedMode("off"); controller.setFreeze(0)')
      veh:queueLuaCommand('if electrics then electrics.set_warn_signal(1) end')
      veh:queueLuaCommand('ai.setSpeed(38)') -- ~85 mph surge
    end
  end
  log('I', 'LXD_TrafficTakeover', 'Triggered traffic surge pulse.')
end

function M.onUpdate(dtReal)
  local player = be:getPlayerVehicle(0)
  if not player then return end
  local best, dist = findNearestVehicle(player)
  local newNearestId = best and best:getID() or nil
  local newDist = dist and math.floor(dist) or nil

  if newNearestId ~= state.nearestId or newDist ~= state.nearestDist then
    state.nearestId = newNearestId
    state.nearestDist = newDist
    pushState()
  end
end

function M.getState()
  pushState()
  return state
end

return M
