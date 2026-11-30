-- IAAutoDriveHelper.lua
-- PoC implementation for Fields of Stories ↔ AutoDrive compatibility
-- (c) 2026 Fields of Stories
--
-- Provides console commands to test AutoDrive integration step by step.
-- All commands affect the NEAREST VEHICLE to the local player.
--
-- CONSOLE COMMANDS (try-ready):
--   iaAdNearestVehicle        – Print info about the nearest AD-capable vehicle
--   iaAdListDestinations      – List all AutoDrive map markers (destinations)
--   iaAdNearestWp             – Find the nearest AD waypoint to the vehicle
--   iaAdNearestWpPos X Z      – Find the nearest AD waypoint to world pos X,Z
--   iaAdSpawnAtWp WPID        – Teleport nearest vehicle + attachments to waypoint WPID
--   iaAdSpawnAtPos X Z        – Teleport nearest vehicle + attachments to world pos X,Z
--   iaAdPathToDest DESTID     – Compute & print path from vehicle pos to destination DESTID
--   iaAdPathPosToDest X Z DID – Compute path from world pos X,Z to destination DID
--   iaAdStartDriveTo DESTID   – Start AutoDrive driving to destination DESTID (DRIVETO mode)
--   iaAdStopDrive             – Stop AutoDrive on the nearest vehicle
--   iaAdCheck                 – Check if AutoDrive mod is loaded and ready
--
-- Dependencies: AutoDrive mod must be loaded before this mod.

IAAutoDriveHelper = IAAutoDriveHelper or {}

local function printf(fmt, ...)
	local msg = string.format("[IAAutoDriveHelper] " .. (fmt or ""), ...)
	IAprintConsole("IAAutoDriveHelper", msg)
end


-- ---------------------------------------------------------------------------
-- Utilities
-- ---------------------------------------------------------------------------

--- Get the local player (client-side).
local function getLocalPlayer()
	if g_currentMission == nil or g_currentMission.playerSystem == nil then
		return nil
	end
	return g_currentMission.playerSystem:getLocalPlayer()
end

--- Get the nearest vehicle to the local player that has AutoDrive specialization.
--- If the player is in a vehicle, that vehicle is returned.
--- @return vehicle|nil game vehicle instance with .ad table
function IAAutoDriveHelper.getNearestAdVehicle()
	local player = getLocalPlayer()
	if player == nil then
		IAprintDebug("IAAutoDriveHelper.getNearestAdVehicle", "No local player found", nil, nil, nil)
		return nil
	end

	-- If player is inside a vehicle, return that one
	if player.vehicle ~= nil and player.vehicle.ad ~= nil then
		return player.vehicle
	end

	local px, py, pz
	if player.rootNode ~= nil then
		px, py, pz = getWorldTranslation(player.rootNode)
	else
		IAprintDebug("IAAutoDriveHelper.getNearestAdVehicle", "Player has no rootNode", nil, nil, nil)
		return nil
	end

	local bestVehicle = nil
	local bestDistance = math.huge

	-- Try multiple paths to access the vehicle list (FS25 API: vehicleSystem.vehicles is canonical)
	local vehicles = nil
	if g_currentMission.vehicleSystem ~= nil and g_currentMission.vehicleSystem.vehicles ~= nil then
		vehicles = g_currentMission.vehicleSystem.vehicles
	elseif g_currentMission.vehicles ~= nil then
		vehicles = g_currentMission.vehicles
	end
	if vehicles == nil or (type(vehicles) == "table" and next(vehicles) == nil) then
		IAprintDebug("IAAutoDriveHelper.getNearestAdVehicle", "No vehicles in mission (checked vehicleSystem.vehicles + g_currentMission.vehicles)", nil, nil, nil)
		return nil
	end

	for _, vehicle in pairs(vehicles) do
		if vehicle ~= nil and vehicle.ad ~= nil and vehicle.rootNode ~= nil then
			local vx, _, vz = getWorldTranslation(vehicle.rootNode)
			local dist = MathUtil.vector2Length(vx - px, vz - pz)
			if dist < bestDistance then
				bestDistance = dist
				bestVehicle = vehicle
			end
		end
	end

	if bestVehicle == nil then
		IAprintDebug("IAAutoDriveHelper.getNearestAdVehicle", "No AD-capable vehicle found near player", nil, nil, nil)
	end
	return bestVehicle
end

--- Safely get vehicle position.
local function getVehiclePos(vehicle)
	if vehicle == nil or vehicle.rootNode == nil then
		return nil, nil, nil
	end
	local x, y, z = getWorldTranslation(vehicle.rootNode)
	return x, y, z
end

--- Safely get vehicle world Y rotation.
local function getVehicleYRot(vehicle)
	if vehicle == nil or vehicle.rootNode == nil then
		return 0
	end
	-- Heading from the forward vector: the Euler Y of getWorldRotation is mirrored
	-- for headings beyond +/-90 deg.
	return getNodeYawFromForward(vehicle.rootNode, 0)
end

--- Find the nearest waypoint ID to a world position, optionally with a minimum distance.
--- Returns waypointId, distance, wayPointTable
function IAAutoDriveHelper.findNearestWaypoint(x, z, minDistance)
	minDistance = minDistance or 0
	local ADGM = IAAutoDriveHelper.getADGM()
	if ADGM == nil then
		IAprintDebug("IAAutoDriveHelper.findNearestWaypoint", "ADGraphManager not available", nil, nil, nil)
		return -1, math.huge, nil
	end

	local wayPoints = ADGM:getWayPoints()
	if wayPoints == nil or #wayPoints == 0 then
		IAprintDebug("IAAutoDriveHelper.findNearestWaypoint", "No waypoints in AD network", nil, nil, nil)
		return -1, math.huge, nil
	end

	local closestId = -1
	local closestDist = math.huge
	local closestWp = nil

	-- Debug: collect top-N nearest for inspection (avoids printing every waypoint)
	local debugTopN = (IANeighbours ~= nil and IANeighbours.debug == true) and {} or nil
	local debugMaxN = 5

	for wpId, wp in pairs(wayPoints) do
		if wp ~= nil then
			local dist = MathUtil.vector2Length(wp.x - x, wp.z - z)
			if dist >= minDistance and dist < closestDist then
				closestDist = dist
				closestId = wpId
				closestWp = wp
			end
			if debugTopN ~= nil then
				-- Keep sorted list of top-N nearest (insertion sort, small N)
				local entry = { id = wpId, x = wp.x, z = wp.z, dist = dist }
				local pos = #debugTopN + 1
				for i = #debugTopN, 1, -1 do
					if dist < debugTopN[i].dist then
						debugTopN[i + 1] = debugTopN[i]
						pos = i
					else
						break
					end
				end
				debugTopN[pos] = entry
				if #debugTopN > debugMaxN then
					debugTopN[#debugTopN] = nil
				end
			end
		end
	end

	if debugTopN ~= nil and #debugTopN > 0 then
		IAprintDebug("IAAutoDriveHelper.findNearestWaypoint", string.format("findNearestWaypoint search=(%.1f, %.1f) minDist=%d  top-%d:", x, z, minDistance, debugMaxN), nil, nil, nil)
		for i, e in ipairs(debugTopN) do
			local marker = (e.id == closestId) and " <-- CHOSEN" or ""
			IAprintDebug("IAAutoDriveHelper.findNearestWaypoint", string.format("  #%d: WP %d dist=%.2fm pos=(%.1f, %.1f)%s", i, e.id, e.dist, e.x, e.z, marker), nil, nil, nil)
		end
	elseif closestId >= 0 then
		IAprintDebug("IAAutoDriveHelper.findNearestWaypoint",
			string.format("findNearestWaypoint (%.1f, %.1f) -> WP %d dist=%.2fm pos=(%.1f, %.1f, %.1f)",
				x, z, closestId, closestDist, closestWp.x, closestWp.y or 0, closestWp.z),
			nil, nil, nil)
	end

	return closestId, closestDist, closestWp
end

--- Get waypoint rotation based on the first outgoing connection.
--- Returns yRot in radians, or 0 if no outgoing connections.
function IAAutoDriveHelper.getWaypointYRotation(wp)
	if wp == nil then
		return 0
	end
	local ADGM = IAAutoDriveHelper.getADGM()
	if ADGM == nil then return 0 end
	if wp.out == nil or #wp.out == 0 then
		-- Try incoming reversed
		if wp.incoming ~= nil and #wp.incoming > 0 then
			local incomingWp = ADGM:getWayPointById(wp.incoming[1])
			if incomingWp ~= nil then
				local dx = wp.x - incomingWp.x
				local dz = wp.z - incomingWp.z
				return MathUtil.getYRotationFromDirection(dx, dz)
			end
		end
		return 0
	end

	-- Use first outgoing connection direction
	local outWp = ADGM:getWayPointById(wp.out[1])
	if outWp ~= nil then
		local dx = outWp.x - wp.x
		local dz = outWp.z - wp.z
		return MathUtil.getYRotationFromDirection(dx, dz)
	end
	return 0
end

-- ===========================================================================
-- Place <-> Waypoint mapping (for drive situations)
-- ===========================================================================

--- Find the nearest AD waypoint to a place (IAMapPlace) and return waypoint ID + waypoint table.
--- @param place table with .x, .z, .rotation (IAMapPlace)
--- @return number|nil waypointId, table|nil waypoint, number distance
function IAAutoDriveHelper.getWaypointAtPlace(place)
	if place == nil or place.x == nil or place.z == nil then
		return nil, nil, math.huge
	end
	local id, dist, wp = IAAutoDriveHelper.findNearestWaypoint(place.x, place.z)
	if id >= 0 then return id, wp, dist end
	return nil, nil, math.huge
end

--- Create a temporary AD map marker at a waypoint (for drive-to targets).
--- Returns the marker table (with markerIndex) or nil.
--- @param waypointId number
--- @param name string label for the temporary marker
--- @return table|nil marker
function IAAutoDriveHelper.createTempMarker(waypointId, name)
	local ADGM = IAAutoDriveHelper.getADGM()
	if ADGM == nil then IAprintDebug("IAAutoDriveHelper.createTempMarker", "ADGM nil, cannot create marker", nil, nil, nil) return nil end
	if ADGM:getWayPointById(waypointId) == nil then IAprintDebug("IAAutoDriveHelper.createTempMarker", string.format("WP %d not found", waypointId), nil, nil, nil) return nil end

	-- Check if a marker already exists at this waypoint
	local existing = ADGM:getMapMarkerByWayPointId(waypointId)
	if existing ~= nil then
		IAprintDebug("IAAutoDriveHelper.createTempMarker", string.format("Marker '%s' already exists at WP %d, reusing", existing.name, waypointId), nil, nil, nil)
		return existing
	end

	-- Create via ADGraphManager (sendEvent=false for local-only temp marker)
	ADGM:createMapMarker(waypointId, name, false)
	-- Find the newly created marker (it's the last one)
	local markers = ADGM:getMapMarkers()
	local lastMarker = nil
	for _, m in pairs(markers) do
		if m ~= nil and m.id == waypointId then lastMarker = m end
	end
	if lastMarker ~= nil then
		IAprintDebug("IAAutoDriveHelper.createTempMarker", string.format("Temp marker '%s' created at WP %d (index=%d)", name, waypointId, lastMarker.markerIndex), nil, nil, nil)
	end
	return lastMarker
end

--- Remove a temporary AD map marker by its markerIndex.
--- @param markerIndex number
function IAAutoDriveHelper.removeTempMarker(markerIndex)
	local ADGM = IAAutoDriveHelper.getADGM()
	if ADGM == nil then return end
	if ADGM:getMapMarkerById(markerIndex) ~= nil then
		ADGM:removeMapMarker(markerIndex, false)
		IAprintDebug("IAAutoDriveHelper.removeTempMarker", string.format("Temp marker %d removed", markerIndex), nil, nil, nil)
	end
end

--- Remove a temporary AD map marker by its waypoint ID.
--- Waypoint IDs are stable across save/load, while markerIndex is an array
--- index that AutoDrive re-indexes whenever ANY marker is removed. Removing
--- by index therefore risks deleting another character's marker after a reload
--- or after a parallel drive finishes.
--- Only removes markers created by this mod (name starts with the FoS temp
--- prefix) so a player's own permanent marker at the same waypoint survives.
--- @param waypointId number
function IAAutoDriveHelper.removeTempMarkerByWaypointId(waypointId)
	local ADGM = IAAutoDriveHelper.getADGM()
	if ADGM == nil then return end
	if waypointId == nil then return end
	if ADGM:getWayPointById(waypointId) == nil then
		IAprintDebug("IAAutoDriveHelper.removeTempMarkerByWaypointId", string.format("removeTempMarkerByWaypointId: WP %d not found, nothing removed", waypointId), nil, nil, nil)
		return
	end
	local marker = ADGM:getMapMarkerByWayPointId(waypointId)
	if marker == nil then
		return
	end
	local name = marker.name or ""
	if not string.find(name, "^fields_of_stories_temp_") then
		IAprintDebug("IAAutoDriveHelper.removeTempMarkerByWaypointId",
			string.format("removeTempMarkerByWaypointId: marker '%s' at WP %d is not an FoS temp marker, keeping",
				name, waypointId),
			nil, nil, nil)
		return
	end
	if ADGM.removeMapMarkerByWayPoint ~= nil then
		ADGM:removeMapMarkerByWayPoint(waypointId, false)
		IAprintDebug("IAAutoDriveHelper.removeTempMarkerByWaypointId", string.format("Temp marker at WP %d removed", waypointId), nil, nil, nil)
	else
		-- Fallback for older AD versions: scan markers by id
		local markers = ADGM:getMapMarkers()
		for markerIndex, m in pairs(markers) do
			if m ~= nil and m.id == waypointId then
				IAAutoDriveHelper.removeTempMarker(markerIndex)
				break
			end
		end
	end
end

--- Resolve the current AD marker for a drive target, creating the temp marker
--- if it does not exist yet. Always resolves by stable waypoint ID because the
--- marker's array index (markerIndex) can shift when other markers are removed
--- or after a savegame reload.
--- @param waypointId number
--- @param name string fallback label when a marker has to be created
--- @return table|nil marker (with current markerIndex)
function IAAutoDriveHelper.resolveTempMarker(waypointId, name)
	local ADGM = IAAutoDriveHelper.getADGM()
	if ADGM == nil then IAprintDebug("IAAutoDriveHelper.resolveTempMarker", "ADGM nil, cannot resolve marker", nil, nil, nil) return nil end
	if waypointId == nil then IAprintDebug("IAAutoDriveHelper.resolveTempMarker", "resolveTempMarker: waypointId nil", nil, nil, nil) return nil end
	if ADGM:getWayPointById(waypointId) == nil then
		IAprintDebug("IAAutoDriveHelper.resolveTempMarker",
			string.format("resolveTempMarker: WP %d not found", waypointId), nil, nil, nil)
		return nil
	end

	local marker = ADGM:getMapMarkerByWayPointId(waypointId)
	if marker == nil then
		marker = IAAutoDriveHelper.createTempMarker(waypointId, name)
	end
	if marker ~= nil then
		IAprintDebug("IAAutoDriveHelper.resolveTempMarker", string.format("Resolved temp marker '%s' at WP %d (index=%d)", marker.name, waypointId, marker.markerIndex), nil, nil, nil)
	end
	return marker
end

--- Build the canonical temporary marker name for a drive situation.
--- @param neighbour table|nil
--- @param situation table|nil
--- @return string
function IAAutoDriveHelper.buildTempMarkerName(neighbour, situation)
	return "fields_of_stories_temp_"
		.. tostring(neighbour ~= nil and neighbour.id or "?")
		.. "_" .. tostring(situation ~= nil and situation.id or "?")
end

--- Check if a vehicle is already on/near a waypoint (within distance threshold, similar direction).
--- @return boolean
function IAAutoDriveHelper.isVehicleAtWaypoint(vehicle, waypointId, maxDist, maxAngleDeg)
    maxDist = maxDist or 2.0
    maxAngleDeg = maxAngleDeg or 30
    local ADGM = IAAutoDriveHelper.getADGM()
    if ADGM == nil or vehicle == nil or vehicle.rootNode == nil then
        IAprintDebug("IAAutoDriveHelper.isVehicleAtWaypoint",
            string.format("isVehicleAtWaypoint: ADGM=%s vehicle=%s rootNode=%s -> false",
                tostring(ADGM ~= nil), tostring(vehicle ~= nil),
                tostring(vehicle ~= nil and vehicle.rootNode ~= nil)),
            nil, nil, nil)
        return false
    end
    local wp = ADGM:getWayPointById(waypointId)
    if wp == nil then
        IAprintDebug("IAAutoDriveHelper.isVehicleAtWaypoint", string.format("isVehicleAtWaypoint: WP %d not found -> false", waypointId), nil, nil, nil)
        return false
    end

    local vx, _, vz = getWorldTranslation(vehicle.rootNode)
    local dist = MathUtil.vector2Length(vx - wp.x, vz - wp.z)
    local distOk = dist <= maxDist

    -- Check direction match
    local wpYRot = IAAutoDriveHelper.getWaypointYRotation(wp)
    local vy = getNodeYawFromForward(vehicle.rootNode, 0)
    local angleDiff = math.abs(math.deg(math.atan2(math.sin(vy - wpYRot), math.cos(vy - wpYRot))))
    local angleOk = angleDiff <= maxAngleDeg

    local result = distOk and angleOk
    IAprintDebug("IAAutoDriveHelper.isVehicleAtWaypoint", string.format(
        "isVehicleAtWaypoint WP=%d maxDist=%.1f maxAngle=%.0f° | veh=(%.1f,%.1f) yaw=%.1f° " ..
        "wp=(%.1f,%.1f) yaw=%.1f° | dist=%.2fm %s angle=%.1f° %s -> %s",
        waypointId, maxDist, maxAngleDeg,
        vx, vz, math.deg(vy), wp.x, wp.z, math.deg(wpYRot),
        dist, distOk and "OK" or "FAIL",
        angleDiff, angleOk and "OK" or "FAIL",
        result and "SKIP TELEPORT" or "TELEPORT"), nil, nil, nil)
    return result
end

-- ---------------------------------------------------------------------------
-- Vehicle Spawning (similar to IASituation procedure)
-- ---------------------------------------------------------------------------

--- Teleport a vehicle to a world position with rotation.
--- Also moves all attached implements.
--- Callers that need a bare root (e.g. drive spawn) must detach implements
--- beforehand via IANeighbourVehicle:mech_detachAllMountedImplements().
--- @param vehicle game vehicle instance
--- @param x number world X
--- @param y number world Y (terrain height if nil)
--- @param z number world Z
--- @param yRot number Y rotation in radians
--- @return boolean success
function IAAutoDriveHelper.teleportVehicle(vehicle, x, z, yRot, y)
	if vehicle == nil or vehicle.rootNode == nil then
		IAprintDebug("IAAutoDriveHelper.teleportVehicle", "Cannot teleport: vehicle or rootNode nil", nil, nil, nil) return false
	end

	-- Don't teleport while AI is running (IAEquipmentPresence pattern)
	if type(vehicle.getIsAIActive) == "function" and vehicle:getIsAIActive() then
		IAprintDebug("IAAutoDriveHelper.teleportVehicle", "Cannot teleport: AI is active", nil, nil, nil) return false
	end

	if y == nil and g_terrainNode ~= nil then
		y = getTerrainHeightAtWorldPos(g_terrainNode, x, 0, z) + 0.2
	end
	y, yRot = y or 0, yRot or 0

	IAprintDebug("IAAutoDriveHelper.teleportVehicle", string.format(
		"Teleporting %s to (%.1f, %.1f, %.1f) rot %.1f deg",
		tostring(vehicle:getName() or vehicle.configFileName or "?"),
		x, y, z, math.deg(yRot)), nil, nil, nil)

	-- Stop any base-game AI job
	if type(vehicle.stopAIJob) == "function" then vehicle:stopAIJob() end

	-- Step 1: remove from physics BEFORE moving (IAEquipmentPresence pattern)
	if type(vehicle.removeFromPhysics) == "function" then
		vehicle:removeFromPhysics()
	end

	-- Step 2: move the vehicle while physics is off
	if type(vehicle.setRelativePosition) == "function" then
		vehicle:setRelativePosition(x, 0.5, z, yRot, true)
	else
		setWorldTranslation(vehicle.rootNode, x, y, z)
		setWorldRotation(vehicle.rootNode, 0, yRot, 0)
	end

	-- Step 3: add back to physics AFTER moving
	if type(vehicle.setVisibility) == "function" then
		vehicle:setVisibility(true)
	end
	if type(vehicle.addToPhysics) == "function" then
		vehicle:addToPhysics()
	end

	-- Update vehicle component positions
	if type(vehicle.setDirtyFlag) == "function" then
		vehicle:setDirtyFlag(vehicle:getNextDirtyFlag())
	end

	IAprintDebug("IAAutoDriveHelper.teleportVehicle", "  Teleport complete", nil, nil, nil) return true
end

--- Spawn vehicle at a waypoint with the waypoint's direction orientation.
function IAAutoDriveHelper.spawnVehicleAtWaypoint(vehicle, waypointId)
	local ADGM = IAAutoDriveHelper.getADGM()
	if ADGM == nil then
		IAprintDebug("IAAutoDriveHelper.spawnVehicleAtWaypoint", "ADGraphManager not available", nil, nil, nil)
		return false
	end
	local wp = ADGM:getWayPointById(waypointId)
	if wp == nil then
		IAprintDebug("IAAutoDriveHelper.spawnVehicleAtWaypoint", string.format("Waypoint %d not found", waypointId), nil, nil, nil)
		return false
	end

	local yRot = IAAutoDriveHelper.getWaypointYRotation(wp)
	IAprintDebug("IAAutoDriveHelper.spawnVehicleAtWaypoint", string.format("Waypoint %d: (%.2f, %.2f, %.2f) computed rotation=%.4f rad", wp.id, wp.x, wp.y, wp.z, yRot), nil, nil, nil)

	return IAAutoDriveHelper.teleportVehicle(vehicle, wp.x, wp.z, yRot, wp.y)
end

-- ---------------------------------------------------------------------------
-- Vehicle listing by index (for console commands)
-- ---------------------------------------------------------------------------

function IAAutoDriveHelper.getAllAdVehiclesInRange()
	local result = {}
	local player = getLocalPlayer()
	if player == nil then return result end

	local px, _, pz
	if player.rootNode ~= nil then px, _, pz = getWorldTranslation(player.rootNode)
	elseif player.vehicle ~= nil and player.vehicle.rootNode ~= nil then px, _, pz = getWorldTranslation(player.vehicle.rootNode)
	else return result end

	-- Player vehicle = index 0
	if player.vehicle ~= nil and player.vehicle.ad ~= nil and player.vehicle.rootNode ~= nil then
		local vx, _, vz = getWorldTranslation(player.vehicle.rootNode)
		local dist = MathUtil.vector2Length(vx - px, vz - pz)
		if dist <= 50 then
			table.insert(result, { vehicle = player.vehicle, index = 0,
				name = tostring(player.vehicle:getName() or player.vehicle.configFileName or "?"), dist = dist })
		end
	end

	local vehicles = nil
	if g_currentMission ~= nil and g_currentMission.vehicleSystem ~= nil then
		vehicles = g_currentMission.vehicleSystem.vehicles
	elseif g_currentMission ~= nil then vehicles = g_currentMission.vehicles end
	if vehicles == nil then return result end

	local idx = 0
	for _, v in pairs(vehicles) do
		if v ~= nil and v.ad ~= nil and v.rootNode ~= nil and v ~= player.vehicle then
			idx = idx + 1
			local vx, _, vz = getWorldTranslation(v.rootNode)
			local dist = MathUtil.vector2Length(vx - px, vz - pz)
			if dist <= 50 then
				table.insert(result, { vehicle = v, index = idx,
					name = tostring(v:getName() or v.configFileName or "?"), dist = dist })
			end
		end
	end
	return result
end

function IAAutoDriveHelper.getVehicleByIndex(index)
	for _, entry in ipairs(IAAutoDriveHelper.getAllAdVehiclesInRange()) do
		if entry.index == index then return entry.vehicle, entry.name end
	end
	return nil, nil
end

-- ---------------------------------------------------------------------------
-- AutoDrive namespace resolver
-- In FS25, mod globals may be under their mod folder name (e.g. FS25_AutoDrive.AutoDrive)
-- instead of raw global AutoDrive. This function tries all known patterns and caches.
-- ---------------------------------------------------------------------------
IAAutoDriveHelper._adResolved = nil

local function getAutoDriveCandidate(name)
	if name == "AutoDrive" then
		return AutoDrive
	elseif name == "ADGraphManager" then
		return ADGraphManager
	elseif name == "FS25_AutoDrive" then
		return FS25_AutoDrive
	end

	local namespace = FS25_AutoDrive
	if type(namespace) ~= "table" then
		return nil
	end

	if name == "FS25_AutoDrive.AutoDrive" then
		return namespace.AutoDrive
	elseif name == "FS25_AutoDrive.ADGraphManager" then
		return namespace.ADGraphManager
	elseif name == "FS25_AutoDrive.AutoDrive.ADGraphManager" then
		local autoDrive = namespace.AutoDrive
		if type(autoDrive) == "table" then
			return autoDrive.ADGraphManager
		end
	end

	return nil
end

--- Resolve the AutoDrive and ADGraphManager globals, trying multiple namespace patterns.
--- Returns: AutoDriveTable, ADGraphManagerTable (both or nil)
function IAAutoDriveHelper.resolveAD()
	if IAAutoDriveHelper._adResolved ~= nil then
		return IAAutoDriveHelper._adResolved.AD, IAAutoDriveHelper._adResolved.ADGM
	end

	local AD = getAutoDriveCandidate("AutoDrive")
	if type(AD) ~= "table" then
		AD = getAutoDriveCandidate("FS25_AutoDrive.AutoDrive")
	end

	local ADGM = getAutoDriveCandidate("ADGraphManager")
	if type(ADGM) ~= "table" then
		ADGM = getAutoDriveCandidate("FS25_AutoDrive.ADGraphManager")
	end
	if type(ADGM) ~= "table" then
		ADGM = getAutoDriveCandidate("FS25_AutoDrive.AutoDrive.ADGraphManager")
	end

	if type(AD) == "table" and type(ADGM) == "table" then
		IAAutoDriveHelper._adResolved = { AD = AD, ADGM = ADGM }
	end
	return AD, ADGM
end

--- Check if AutoDrive mod is loaded and ready (using resolver).
function IAAutoDriveHelper.isAutoDriveReady()
	local AD, ADGM = IAAutoDriveHelper.resolveAD()
	if AD == nil then
		return false, "AutoDrive global table not found"
	end
	if ADGM == nil then
		return false, "ADGraphManager not found"
	end
	if ADGM.getWayPoints == nil then
		return false, "ADGraphManager.getWayPoints is nil"
	end
	if ADGM.getMapMarkers == nil then
		return false, "ADGraphManager.getMapMarkers is nil"
	end
	return true, "AutoDrive is ready"
end

--- Get the resolved AutoDrive table (cached).
function IAAutoDriveHelper.getAD()
	local AD, _ = IAAutoDriveHelper.resolveAD()
	return AD
end

--- Get the resolved ADGraphManager (cached).
function IAAutoDriveHelper.getADGM()
	local _, ADGM = IAAutoDriveHelper.resolveAD()
	return ADGM
end

--- Get the total number of AutoDrive waypoints on the current map.
--- Uses pcall for safety against missing or incompatible AD versions.
--- @return integer waypoint count (0 if AD not loaded or no waypoints)
function IAAutoDriveHelper.getWaypointCount()
	local _, ADGM = IAAutoDriveHelper.resolveAD()
	if ADGM == nil then
		return 0
	end

	if type(ADGM.getWayPointsCount) == "function" then
		local success, count = IAsafeCall("IAAutoDriveHelper.getWaypointCount:getWayPointsCount",
			ADGM.getWayPointsCount, ADGM)
		if success and type(count) == "number" then
			return count
		end
		return 0
	end

	if type(ADGM.getWayPoints) ~= "function" then
		return 0
	end
	local success, wayPoints = IAsafeCall("IAAutoDriveHelper.getWaypointCount:getWayPoints",
		ADGM.getWayPoints, ADGM)
	if success and type(wayPoints) == "table" then
		local count = 0
		for _ in pairs(wayPoints) do
			count = count + 1
		end
		return count
	end
	return 0
end

-- ---------------------------------------------------------------------------
-- Console Commands
-- All commands are methods on IAAutoDriveHelper so addConsoleCommand
-- can find them via the target table (3rd arg = method name, 4th arg = table).
-- ---------------------------------------------------------------------------

--- iaAdCheck – Verify AutoDrive mod presence and readiness.
--- Uses 3 independent detection strategies.
function IAAutoDriveHelper:cmd_iaAdCheck()
	printf("=== iaAdCheck ===")

	-- Strategy 1: Probe all likely namespace patterns
	printf("--- Globals ---")
	local candidates = {
		"AutoDrive",
		"ADGraphManager",
		"FS25_AutoDrive",
		"FS25_AutoDrive.AutoDrive",
		"FS25_AutoDrive.ADGraphManager",
		"FS25_AutoDrive.AutoDrive.ADGraphManager",
	}
	for _, name in ipairs(candidates) do
		local val = getAutoDriveCandidate(name)
		if val ~= nil then
			printf("  %-35s FOUND (type: %s)", name, type(val))
			if type(val) == "table" then
				-- Show some keys for nested tables
				local keys = {}
				for k, _ in pairs(val) do
					if type(k) == "string" and #keys < 6 then
						table.insert(keys, k)
					end
				end
				if #keys > 0 then
					printf("    keys: %s", table.concat(keys, ", "))
				end
			end
		else
			printf("  %-35s nil", name)
		end
	end

	-- Use resolver
	local AD, ADGM = IAAutoDriveHelper.resolveAD()
	printf("Resolved AD:    %s", AD ~= nil and "FOUND" or "nil")
	printf("Resolved ADGM:  %s", ADGM ~= nil and "FOUND" or "nil")

	if AD ~= nil and ADGM ~= nil then
		local ready, reason = IAAutoDriveHelper.isAutoDriveReady()
		if ready then
			local wpCount, markerCount = "unavailable", "unavailable"
			if type(ADGM.getWayPointsCount) == "function" then
				local ok, count = IAsafeCall("IAAutoDriveHelper.cmd_iaAdCheck:getWayPointsCount",
					ADGM.getWayPointsCount, ADGM)
				if ok and type(count) == "number" then wpCount = count end
			end
			if type(ADGM.getMapMarkers) == "function" then
				local ok, markers = IAsafeCall("IAAutoDriveHelper.cmd_iaAdCheck:getMapMarkers",
					ADGM.getMapMarkers, ADGM)
				if ok and type(markers) == "table" then
					markerCount = 0
					for _ in pairs(markers) do markerCount = markerCount + 1 end
				end
			end
			printf("OK: AutoDrive ready — %s waypoints, %s markers", tostring(wpCount), tostring(markerCount))
			return
		end
		printf("Resolved tables are present but API is not ready: %s", reason)
	end

	-- Strategy 2: Scan all vehicles for .ad property (specialization-based)
	printf("--- Vehicle scan ---")
	local vehicles = nil
	if g_currentMission ~= nil then
		if g_currentMission.vehicleSystem ~= nil and g_currentMission.vehicleSystem.vehicles ~= nil then
			vehicles = g_currentMission.vehicleSystem.vehicles
		elseif g_currentMission.vehicles ~= nil then
			vehicles = g_currentMission.vehicles
		end
	end
	local totalVehicles = 0
	local adVehicles = {}
	if vehicles ~= nil then
		for _, v in pairs(vehicles) do
			if v ~= nil then
				totalVehicles = totalVehicles + 1
				if v.ad ~= nil then
					table.insert(adVehicles, v)
				end
			end
		end
	end
	printf("Total vehicles: %d, with .ad: %d", totalVehicles, #adVehicles)
	for _, v in ipairs(adVehicles) do
		local name = v:getName() or v.configFileName or "?"
		local active = (v.ad.stateModule and v.ad.stateModule:isActive()) and "ACTIVE" or "idle"
		printf("  %s (%s)", name, active)
	end

	-- Strategy 3: Check AutoDrive specialization via specialization manager
	printf("--- Specialization ---")
	if g_specializationManager ~= nil then
		local spec = g_specializationManager:getSpecializationObjectByName("AutoDrive")
		printf("Specialization 'AutoDrive': %s", spec ~= nil and "FOUND" or "not found")
	else
		printf("g_specializationManager: not available (client-only?)")
	end

	-- Summary
	if #adVehicles > 0 then
		printf("SUMMARY: AutoDrive IS loaded (vehicles have .ad specialization)")
		printf("  But global tables resolved to nil — possible scope/load-order issue")
		printf("  Check the Globals section above for the correct namespace pattern")
	else
		printf("SUMMARY: AutoDrive not detected via any method")
		printf("  Verify AutoDrive is in: Documents\\My Games\\FarmingSimulator2025\\mods\\")
		printf("  Verify it's enabled in the mod selection screen before loading the save")
	end
end
addConsoleCommand('iaAdCheck', 'Verify AutoDrive mod presence', 'cmd_iaAdCheck', IAAutoDriveHelper, '')

--- iaAdListVehicles – List ALL vehicles within 50m of player, with indices for other commands.
function IAAutoDriveHelper:cmd_iaAdListVehicles()
	printf("=== iaAdListVehicles (within 50m) ===")
	local list = IAAutoDriveHelper.getAllAdVehiclesInRange()
	if #list == 0 then
		printf("No AD-capable vehicles within 50m of player")
		return
	end
	for _, entry in ipairs(list) do
		local x, y, z = getVehiclePos(entry.vehicle)
		local status = ""
		if entry.vehicle.ad.stateModule ~= nil and entry.vehicle.ad.stateModule:isActive() then
			status = " [AD ACTIVE]"
		end
		local engine = ""
		if entry.vehicle.getIsMotorStarted ~= nil and entry.vehicle:getIsMotorStarted() then
			engine = " eng=ON"
		end
		local helper = ""
		if entry.vehicle.ad.currentHelper ~= nil then
			helper = " hlpr=YES"
		end
		printf("  [%d] %5.1fm | %s%s%s%s (%.1f,%.1f,%.1f)",
			entry.index, entry.dist, entry.name, status, engine, helper, x or 0, y or 0, z or 0)
	end
	printf("Use the [index] in other commands (e.g. iaAdSpawnAtWp 0 7)")
end
addConsoleCommand('iaAdListVehicles', 'List all AD vehicles within 50m (shows indices)', 'cmd_iaAdListVehicles', IAAutoDriveHelper, '')

--- iaAdListDestinations – List all AutoDrive map markers.
function IAAutoDriveHelper:cmd_iaAdListDestinations()
	printf("=== iaAdListDestinations ===")
	local ready, msg = IAAutoDriveHelper.isAutoDriveReady()
	if not ready then
		printf("FAIL: %s", msg)
		return
	end
	local ADGM = IAAutoDriveHelper.getADGM()
	local markers = ADGM:getMapMarkers()
	if markers == nil then
		printf("No markers")
		return
	end
	local count = 0
	for _, marker in pairs(markers) do
		if marker ~= nil then
			count = count + 1
			local wp = ADGM:getWayPointById(marker.id)
			local posStr = ""
			if wp ~= nil then
				posStr = string.format(" pos=(%.1f, %.1f, %.1f)", wp.x, wp.y, wp.z)
			end
			printf("  Marker[%d] \"%s\" (wpId=%d)%s group=%s",
				marker.markerIndex, marker.name, marker.id, posStr, marker.group or "?")
		end
	end
	printf("Total: %d markers", count)
end
addConsoleCommand('iaAdListDestinations', 'List all AutoDrive map markers', 'cmd_iaAdListDestinations', IAAutoDriveHelper, '')

--- iaAdNearestWp [INDEX] – Find nearest AD waypoint to vehicle INDEX (default: player = 0).
function IAAutoDriveHelper:cmd_iaAdNearestWp(argStr)
	printf("=== iaAdNearestWp ===")
	local ready, msg = IAAutoDriveHelper.isAutoDriveReady()
	if not ready then printf("FAIL: %s", msg) return end

	local index = tonumber(argStr)
	local vehicle, vname
	if index ~= nil then
		vehicle, vname = IAAutoDriveHelper.getVehicleByIndex(index)
	else
		vehicle, vname = IAAutoDriveHelper.getVehicleByIndex(0) -- default player vehicle
	end
	if vehicle == nil then
		printf("No AD vehicle at index %d. Use iaAdListVehicles.", index or 0) return
	end

	local x, _, z = getVehiclePos(vehicle)
	printf("Vehicle [%d] %s at (%.1f, %.1f)", index or 0, vname, x, z)

	-- Method 1: Direct waypoint search (not direction-aware)
	local closestId, closestDist, closestWp = IAAutoDriveHelper.findNearestWaypoint(x, z)
	if closestId >= 0 and closestWp ~= nil then
		local yRot = IAAutoDriveHelper.getWaypointYRotation(closestWp)
		printf("Nearest waypoint (by distance): id=%d dist=%.2fm pos=(%.2f, %.2f, %.2f) yRot=%.4f rad (%.1f deg)",
			closestId, closestDist, closestWp.x, closestWp.y, closestWp.z, yRot, math.deg(yRot))
		printf("  Outgoing connections: %d, Incoming: %d",
			(closestWp.out ~= nil and #closestWp.out or 0),
			(closestWp.incoming ~= nil and #closestWp.incoming or 0))
	else
		printf("No waypoint found")
	end

	-- Method 2: Static ADGraphManager.getWayPointsInRange
	local ADGM2 = IAAutoDriveHelper.getADGM()
	local startPoint = {x = x, z = z}
	local rangeIds = ADGM2:getWayPointsInRange(startPoint, 0, 50)
	if rangeIds ~= nil and #rangeIds > 0 then
		printf("Waypoints within 50m range: %d", #rangeIds)
		local sorted = {}
		for _, id in ipairs(rangeIds) do
			local wp = ADGM2:getWayPointById(id)
			if wp ~= nil then
				local dist = MathUtil.vector2Length(wp.x - x, wp.z - z)
				table.insert(sorted, {id = id, dist = dist, wp = wp})
			end
		end
		table.sort(sorted, function(a, b) return a.dist < b.dist end)
		for i = 1, math.min(5, #sorted) do
			local s = sorted[i]
			printf("  #%d: id=%d dist=%.2fm pos=(%.1f, %.1f, %.1f)",
				i, s.id, s.dist, s.wp.x, s.wp.y, s.wp.z)
		end
	else
		printf("No waypoints within 50m range (via ADGraphManager)")
	end
end
addConsoleCommand('iaAdNearestWp', 'Find nearest AD waypoint to vehicle [INDEX]', 'cmd_iaAdNearestWp', IAAutoDriveHelper, '[INDEX]')

--- iaAdSpawnAtWp INDEX WPID – Teleport vehicle INDEX to waypoint WPID.
function IAAutoDriveHelper:cmd_iaAdSpawnAtWp(indexStr, wpIdStr)
	printf("=== iaAdSpawnAtWp ===")
	local index, wpId = tonumber(indexStr), tonumber(wpIdStr)
	if index == nil or wpId == nil then
		printf("Usage: iaAdSpawnAtWp INDEX WPID  (use iaAdListVehicles for indices)") return
	end
	local vehicle, vname = IAAutoDriveHelper.getVehicleByIndex(index)
	if vehicle == nil then printf("No AD vehicle at index %d", index) return end
	printf("Vehicle [%d] %s -> WP %d", index, vname, wpId)
	IAAutoDriveHelper.spawnVehicleAtWaypoint(vehicle, wpId)
end
addConsoleCommand('iaAdSpawnAtWp', 'Teleport vehicle INDEX to waypoint WPID', 'cmd_iaAdSpawnAtWp', IAAutoDriveHelper, 'INDEX WPID')

--- iaAdSpawnAtPos INDEX X Z – Teleport vehicle INDEX to world position X,Z.
function IAAutoDriveHelper:cmd_iaAdSpawnAtPos(indexStr, xStr, zStr)
	printf("=== iaAdSpawnAtPos ===")
	local index, x, z = tonumber(indexStr), tonumber(xStr), tonumber(zStr)
	if index == nil or x == nil or z == nil then
		printf("Usage: iaAdSpawnAtPos INDEX X Z  (use iaAdListVehicles for indices)") return
	end
	local vehicle, vname = IAAutoDriveHelper.getVehicleByIndex(index)
	if vehicle == nil then printf("No AD vehicle at index %d", index) return end
	local _, _, cwp = IAAutoDriveHelper.findNearestWaypoint(x, z)
	local yr = cwp ~= nil and IAAutoDriveHelper.getWaypointYRotation(cwp) or 0
	printf("Vehicle [%d] %s -> (%.1f, %.1f) rot %.1f deg", index, vname, x, z, math.deg(yr))
	IAAutoDriveHelper.teleportVehicle(vehicle, x, z, yr)
end
addConsoleCommand('iaAdSpawnAtPos', 'Teleport vehicle INDEX to world X Z', 'cmd_iaAdSpawnAtPos', IAAutoDriveHelper, 'INDEX X Z')

--- iaAdPathToDest INDEX DESTID – Compute path from vehicle INDEX to destination.
function IAAutoDriveHelper:cmd_iaAdPathToDest(indexStr, destIdStr)
	printf("=== iaAdPathToDest ===")
	local index, destId = tonumber(indexStr), tonumber(destIdStr)
	if index == nil or destId == nil then
		printf("Usage: iaAdPathToDest INDEX DESTID  (use iaAdListVehicles for indices)") return
	end
	local vehicle, vname = IAAutoDriveHelper.getVehicleByIndex(index)
	if vehicle == nil then printf("No AD vehicle at index %d", index) return end
	local AD = IAAutoDriveHelper.getAD()
	if AD == nil then printf("AutoDrive not available") return end
	local x, _, z = getVehiclePos(vehicle)
	local yr = getVehicleYRot(vehicle)
	printf("Vehicle [%d] %s at (%.1f, %.1f) -> dest %d", index, vname, x, z, destId)
	local path = AD:GetPath(x, z, yr, destId)
	if path == nil or #path == 0 then
		printf("No path found to dest %d", destId) return
	end
	printf("Path: %d waypoints", #path)
	for i = 1, math.min(5, #path) do
		local wp = path[i]
		printf("  [%d/%d] wpId=%d (%.1f, %.1f, %.1f)", i, #path, wp.id, wp.x, wp.y, wp.z)
	end
	if #path > 5 then printf("  ... +%d more", #path - 5) end
end
addConsoleCommand('iaAdPathToDest', 'Compute AD path from vehicle INDEX to DESTID', 'cmd_iaAdPathToDest', IAAutoDriveHelper, 'INDEX DESTID')

--- iaAdPathPosToDest X Z DESTID – Compute path from world pos to destination.
function IAAutoDriveHelper:cmd_iaAdPathPosToDest(xStr, zStr, destIdStr)
	printf("=== iaAdPathPosToDest ===")
	local x, z, destId = tonumber(xStr), tonumber(zStr), tonumber(destIdStr)
	if x == nil or z == nil or destId == nil then
		printf("Usage: iaAdPathPosToDest X Z DESTID")
		return
	end

	-- Find nearest waypoint to get orientation
	local _, _, closestWp = IAAutoDriveHelper.findNearestWaypoint(x, z)
	local yRot = 0
	if closestWp ~= nil then
		yRot = IAAutoDriveHelper.getWaypointYRotation(closestWp)
	end

	printf("Position: (%.2f, %.2f) estimated rotation: %.4f rad", x, z, yRot)

	local AD = IAAutoDriveHelper.getAD()
	if AD == nil then
		printf("AutoDrive not available")
		return
	end
	local path = AD:GetPath(x, z, yRot, destId)
	if path == nil or #path == 0 then
		printf("No path found to destination %d", destId)
		return
	end

	printf("Path found: %d waypoints", #path)
	for i, wp in ipairs(path) do
		if i <= 5 or i > #path - 3 then
			printf("  [%d/%d] wpId=%d pos=(%.1f, %.1f, %.1f)",
				i, #path, wp.id, wp.x, wp.y, wp.z)
		elseif i == 6 then
			printf("  ... (%d waypoints omitted) ...", #path - 8)
		end
	end
end
addConsoleCommand('iaAdPathPosToDest', 'Compute AD path from X Z to DESTID', 'cmd_iaAdPathPosToDest', IAAutoDriveHelper, 'X Z DESTID')

--- iaAdStartDriveTo INDEX DESTID – Start AutoDrive driving vehicle INDEX to destination.
function IAAutoDriveHelper:cmd_iaAdStartDriveTo(indexStr, destIdStr)
	printf("=== iaAdStartDriveTo ===")
	local index, destId = tonumber(indexStr), tonumber(destIdStr)
	if index == nil or destId == nil then
		printf("Usage: iaAdStartDriveTo INDEX DESTID  (use iaAdListVehicles for indices)") return
	end
	local vehicle, vname = IAAutoDriveHelper.getVehicleByIndex(index)
	if vehicle == nil then printf("No AD vehicle at index %d", index) return end
	local ADGM = IAAutoDriveHelper.getADGM()
	local AD = IAAutoDriveHelper.getAD()
	if ADGM == nil or AD == nil then printf("AutoDrive not available") return end
	local marker = ADGM:getMapMarkerById(destId)
	if marker == nil then printf("Dest %d not found", destId) return end
	printf("Vehicle [%d] %s -> %s (wpId=%d)", index, vname, marker.name, marker.id)

	-- Ensure vehicle is in a drivable state before starting AD
	if vehicle.getIsMotorStarted ~= nil and not vehicle:getIsMotorStarted() then
		printf("  Starting engine...")
		if vehicle.startMotor ~= nil then vehicle:startMotor() end
		if vehicle.setMotorStarted ~= nil then vehicle:setMotorStarted(true) end
	end
	-- Ensure a helper is assigned (AD loops through helpers, needs one)
	if vehicle.ad.currentHelper == nil then
		printf("  Assigning helper...")
		-- AD helpers are indexed; try helper 1
		local helperIndex = 1
		if type(vehicle.ad.checkAddHelper) == "function" then
			vehicle.ad.checkAddHelper(vehicle, helperIndex)
		elseif g_currentMission ~= nil and g_currentMission.helperManager ~= nil then
			-- Fallback: let AD handle helper via its internal logic
		end
		vehicle.ad.currentHelper = { index = helperIndex }
	end

	vehicle.ad.stateModule:setFirstMarker(destId)
	vehicle.ad.stateModule:setMode(AD.MODE_DRIVETO)

	-- Use DriveToMode:start() directly
	local driveMode = vehicle.ad.modes[AD.MODE_DRIVETO]
	if driveMode ~= nil then
		driveMode:start()
		printf("  DriveToMode:start() called.")
	else
		printf("  ERROR: DriveToMode not found!")
	end
	printf("Check iaAdListVehicles for AD state. Engine=%s Helper=%s",
		tostring(vehicle.getIsMotorStarted and vehicle:getIsMotorStarted()),
		tostring(vehicle.ad.currentHelper ~= nil))
end
addConsoleCommand('iaAdStartDriveTo', 'Start AD driving vehicle INDEX to DESTID', 'cmd_iaAdStartDriveTo', IAAutoDriveHelper, 'INDEX DESTID')

--- iaAdStopDrive [INDEX] – Stop AutoDrive on vehicle INDEX (default: player = 0).
function IAAutoDriveHelper:cmd_iaAdStopDrive(argStr)
	printf("=== iaAdStopDrive ===")
	local index = tonumber(argStr)
	if index == nil then index = 0 end
	local vehicle, vname = IAAutoDriveHelper.getVehicleByIndex(index)
	if vehicle == nil then printf("No AD vehicle at index %d", index) return end
	if vehicle.ad.stateModule ~= nil and vehicle.ad.stateModule:isActive() then
		vehicle:stopAutoDrive()
		printf("AutoDrive stopped on [%d] %s", index, vname)
	else
		printf("AutoDrive not active on [%d] %s", index, vname)
	end
end
addConsoleCommand('iaAdStopDrive', 'Stop AD on vehicle INDEX', 'cmd_iaAdStopDrive', IAAutoDriveHelper, '[INDEX]')

--- iaAdDebugNeighbour INDEX - Dump AD drive state for a specific neighbour.
function IAAutoDriveHelper:cmd_iaAdDebugNeighbour(argStr)
	printf("=== iaAdDebugNeighbour ===")
	local index = tonumber(argStr)
	if index == nil then
		printf("Usage: iaAdDebugNeighbour INDEX")
		return
	end
	if IANeighbours == nil or IANeighbours.neighbours == nil then
		printf("IANeighbours not ready") return
	end
	local nb = IANeighbours.neighbours[index]
	if nb == nil then
		printf("Neighbour %d not found. Available: 1-%d", index, #(IANeighbours.neighbours or {}))
		return
	end
	printf("Neighbour [%d]: %s (role=%s job=%s)", index, tostring(nb.name), tostring(nb.role), tostring(nb.job))
	printf("  Active situation: %s", tostring(nb.activeSituationId))
	if nb.activeSituation ~= nil then
		local sit = nb.activeSituation
		printf("  Situation type: %s  loadStep: %d  loaded: %s  expired: %s",
			tostring(sit.config ~= nil and sit.config.type),
			tostring(sit.loadStep),
			tostring(sit.loaded),
			tostring(sit:isExpired()))
		if sit.config ~= nil and sit.config.type == "ia_drive" then
			printf("  DRIVE STATE: %s", tostring(sit.driveState or "?"))
			printf("  Source WP: %s  Target WP: %s  Marker: %s",
				tostring(sit.driveSourceWaypointId),
				tostring(sit.driveTargetWaypointId),
				tostring(sit.driveTargetMarkerIndex))
			printf("  Stuck timer: %.1fs  Needs swap: %s",
				tostring(sit.driveStuckTimer or 0),
				tostring(sit.driveNeedsHomebaseSwap))
			if sit.vehicle ~= nil then
				local gv = sit.vehicle.vehicle
				if gv ~= nil then
					local x, _, z = getWorldTranslation(gv.rootNode)
					printf("  Vehicle pos: (%.1f, %.1f) AD active: %s",
						x, z, tostring(gv.ad ~= nil and gv.ad.stateModule ~= nil and gv.ad.stateModule:isActive()))
				end
			end
		end
	end
	if nb._pendingTargetScenario ~= nil then
		printf("  Pending target: config=%s", tostring(nb._pendingTargetScenario.config ~= nil and nb._pendingTargetScenario.config.id))
	end
	-- Cab driver appearance state per vehicle: shows whether the owner's style is the one installed
	-- and whether a deferred re-assert is still running after an AI/AutoDrive restart.
	for _, iaVeh in pairs(nb.vehicles or {}) do
		if iaVeh ~= nil then
			local style = iaVeh.neighbour ~= nil and iaVeh.neighbour.getResolvedPlayerStyle ~= nil
				and iaVeh.neighbour:getResolvedPlayerStyle() or nil
			printf("  Vehicle %s: cabWanted=%s cabVisible=%s stylePending=%s ownerStyle=%s guard=%s",
				tostring(iaVeh.externalId or iaVeh.uniqueId),
				tostring(type(iaVeh.isCabDriverWanted) == "function" and iaVeh:isCabDriverWanted()),
				tostring(iaVeh.cabDriverVisible),
				tostring(iaVeh.cabStyleReapplyPending),
				tostring(style ~= nil),
				tostring(iaVeh.cabGuardedVehicle ~= nil and iaVeh.cabGuardedVehicle == iaVeh.vehicle))
		end
	end
end
addConsoleCommand('iaAdDebugNeighbour', 'Debug AD state for neighbour INDEX', 'cmd_iaAdDebugNeighbour', IAAutoDriveHelper, 'INDEX')

printf("IAAutoDriveHelper loaded. Commands: iaAdCheck, iaAdListVehicles, " ..
	"iaAdListDestinations, iaAdNearestWp, iaAdSpawnAtWp, iaAdSpawnAtPos, " ..
	"iaAdPathToDest, iaAdStartDriveTo, iaAdStopDrive, iaAdDebugNeighbour")
