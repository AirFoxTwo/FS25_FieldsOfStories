--
-- IAPlaceTools.lua — traffic/map-node lookup, place add/remove tools and map bootstrap helpers.
--
-- Extracted verbatim from IANeighbours.lua (entry-point split); every symbol stays an
-- IANeighbours member so all existing IANeighbours:foo(...) call sites keep working.
--
--- Re-run auto-assignment for homebase and workplace now that IANeighbours.places exists (map XML / bootstrap finished after initialize()).
function IANeighbours.refreshHomebaseAssignmentsAfterPlacesBootstrap()
	for _, neighbour in pairs(IANeighbours.neighbours or {}) do
		if neighbour ~= nil and type(neighbour.tryAutoAssignHomebasePlacesIfNeeded) == "function" then
			neighbour:tryAutoAssignHomebasePlacesIfNeeded()
		end
		if neighbour ~= nil and type(neighbour.tryAutoAssignWorkplacePlacesIfNeeded) == "function" then
			neighbour:tryAutoAssignWorkplacePlacesIfNeeded()
		end
	end
	local mapId = g_currentMission and g_currentMission.missionInfo and g_currentMission.missionInfo.mapId
	if mapId ~= nil and IANeighbours.xmlHelper and IANeighbours.xmlHelper.saveMapConfigToFile then
		if IANeighbours.debug then
			IAprintDebug("IANeighbours.refreshHomebaseAssignmentsAfterPlacesBootstrap", "saveMapConfigToFile caller: IANeighbours.refreshHomebaseAssignmentsAfterPlacesBootstrap mapId=" .. tostring(mapId))
		end
		IANeighbours.xmlHelper:saveMapConfigToFile(mapId)
	end
end

--- Run after user confirms IAMapPlacesGenDialogGUI: heavy bootstrap + roadside splines, then map-init mode.
function IANeighbours.onMapPlacesBootstrapConfirmed()
	if IANeighbours.xmlHelper then
		IANeighbours.xmlHelper:bootstrapFirstRunMapPlaces()
	end
	if g_currentMission and g_currentMission.missionInfo and g_currentMission.missionInfo.mapId then
		IAMapInitJob.saveAutoPlaces(IANeighbours)
	end
	IANeighbours.refreshHomebaseAssignmentsAfterPlacesBootstrap()
	IANeighbours:reclassifyPlacesByPlayerFarmland()
	IANeighbours.mapInitJobRun = true
	IANeighbours.pendingMapPlacesBootstrap = false
	IANeighbours.mapPlacesBootstrapDialogShown = false
	if IANeighbours.debug then
		IAprintDebug("IANeighbours.onMapPlacesBootstrapConfirmed", "First-run map places generation finished")
	end
end

--- Get traffic system root node or "splineNodes" if mission has direct spline list. Used by getTrafficSplineShapeIds / addPlacesFromTrafficSplines.
-- @return number|string|nil - trafficRoot node id, "splineNodes", or nil
function IANeighbours:getTrafficSystemRoot()
	if g_currentMission == nil or g_currentMission.terrainRootNode == nil then
		return nil
	end
	local trafficRoot = nil
	if g_currentMission.trafficSystem ~= nil then
		if g_currentMission.trafficSystem.node ~= nil and entityExists(g_currentMission.trafficSystem.node) then
			trafficRoot = g_currentMission.trafficSystem.node
		elseif g_currentMission.trafficSystem.rootNode ~= nil and entityExists(g_currentMission.trafficSystem.rootNode) then
			trafficRoot = g_currentMission.trafficSystem.rootNode
		elseif g_currentMission.trafficSystem.rootNodeId ~= nil and entityExists(g_currentMission.trafficSystem.rootNodeId) then
			trafficRoot = g_currentMission.trafficSystem.rootNodeId
		elseif g_currentMission.trafficSystem.splineNodes ~= nil and #g_currentMission.trafficSystem.splineNodes > 0 then
			trafficRoot = "splineNodes"
		end
	end
	if trafficRoot == nil then
		trafficRoot = findNodeByUserAttribute(g_currentMission.terrainRootNode, "onCreate", "TrafficSystem.onCreate")
	end
	return trafficRoot
end

--- Collect valid traffic spline shape IDs (node IDs that respond to getSplineLength >= 0.01). Used for debug points and for adding places from splines.
-- @return table - array of shapeId (number)
function IANeighbours:getTrafficSplineShapeIds()
	local out = {}
	local trafficRoot = self:getTrafficSystemRoot()
	if trafficRoot == nil then
		return out
	end
	local splineNodes = {}
	if trafficRoot == "splineNodes" then
		for _, sn in ipairs(g_currentMission.trafficSystem.splineNodes) do
			if sn ~= nil and ((type(sn) == "number" and entityExists(sn)) or (type(sn) == "table" and sn.node and entityExists(sn.node))) then
				table.insert(splineNodes, type(sn) == "table" and sn.node or sn)
			end
		end
	else
		local n = getNumOfChildren(trafficRoot)
		for i = 0, n - 1 do
			local child = getChildAt(trafficRoot, i)
			if child ~= nil and entityExists(child) then
				table.insert(splineNodes, child)
			end
		end
	end
	for _, candidate in ipairs(splineNodes) do
		if candidate ~= nil and entityExists(candidate) then
			local shapeId = findSplineShapeInSubtree(candidate, MAX_TRAFFIC_SPLINE_SEARCH_DEPTH)
			if shapeId ~= nil then
				table.insert(out, shapeId)
			end
		end
	end
	return out
end

--- Find the place nearest to a given world position (x,z), within maxDist meters, without removing it.
-- Used by the "remove" tool to inspect the place type before deletion.
-- @param x number World X of reference point
-- @param z number World Z of reference point
-- @param maxDist number Maximum distance in meters (default 5)
-- @return IAMapPlace|nil the nearest place within range, or nil
function IANeighbours:findNearestPlaceAt(x, z, maxDist)
	local places = self.places
	if x == nil or z == nil or places == nil or #places == 0 then
		return nil
	end
	local maxDistSq = (maxDist or 5) * (maxDist or 5)
	local bestPlace = nil
	local bestDistSq = math.huge
	for _, place in ipairs(places) do
		if place and place.x ~= nil and place.z ~= nil then
			local dx = (place.x or 0) - x
			local dz = (place.z or 0) - z
			local distSq = dx * dx + dz * dz
			if distSq < bestDistSq then
				bestDistSq = distSq
				bestPlace = place
			end
		end
	end
	if bestDistSq > maxDistSq then
		return nil
	end
	return bestPlace
end

--- Remove the place nearest to a given world position (x,z), within maxDist meters.
-- Used by the "remove" tool placeable via IAPlaceablePlacementDetector.
-- @param x number World X of reference point
-- @param z number World Z of reference point
-- @param maxDist number Maximum distance in meters (default 5)
-- @return IAMapPlace|nil the removed place, or nil if none found
function IANeighbours:removeNearestPlaceAt(x, z, maxDist)
	local places = self.places
	if x == nil or z == nil or places == nil or #places == 0 then
		return nil
	end
	local maxDistSq = (maxDist or 5) * (maxDist or 5)
	local bestIdx = nil
	local bestDistSq = math.huge
	for i, place in ipairs(places) do
		if place and place.x ~= nil and place.z ~= nil then
			local dx = (place.x or 0) - x
			local dz = (place.z or 0) - z
			local distSq = dx * dx + dz * dz
			if distSq < bestDistSq then
				bestDistSq = distSq
				bestIdx = i
			end
		end
	end
	if bestIdx == nil or bestDistSq > maxDistSq then
		return nil
	end
	local removedPlace = places[bestIdx]
	table.remove(places, bestIdx)

	-- Clean up the removed place ID from all neighbours' assignedHomebasePlaceIds / assignedWorkplacePlaceIds
	if removedPlace and removedPlace.id ~= nil and self.neighbours ~= nil then
		local removedId = removedPlace.id
		for _, n in pairs(self.neighbours) do
			if n and not n.isDeleted then
				if n.assignedHomebasePlaceIds ~= nil then
					for i = #n.assignedHomebasePlaceIds, 1, -1 do
						local aid = n.assignedHomebasePlaceIds[i]
						if aid == removedId or (tonumber(tostring(aid)) == tonumber(tostring(removedId))) then
							table.remove(n.assignedHomebasePlaceIds, i)
						end
					end
				end
				if n.assignedWorkplacePlaceIds ~= nil then
					for i = #n.assignedWorkplacePlaceIds, 1, -1 do
						local wid = n.assignedWorkplacePlaceIds[i]
						if wid == removedId or (tonumber(tostring(wid)) == tonumber(tostring(removedId))) then
							table.remove(n.assignedWorkplacePlaceIds, i)
						end
					end
				end
			end
		end
	end

	if IANeighbours.xmlHelper and g_currentMission and g_currentMission.missionInfo and g_currentMission.missionInfo.mapId then
		if IANeighbours.debug then
			IAprintDebug("IANeighbours:removeNearestPlaceAt", "saveMapConfigToFile caller: IANeighbours:removeNearestPlaceAt mapId=" .. tostring(g_currentMission.missionInfo.mapId))
		end
		IANeighbours.xmlHelper:saveMapConfigToFile(g_currentMission.missionInfo.mapId)
	end
	if IANeighbours.mapInitPlaceMarkersVisible == true then
		IANeighbours:rebuildMapInitDebugPoints()
	end
	return removedPlace
end

--- Remove ALL places matching a given type (and optionally sizeType + characterId).
-- For public places (shop, gas_station, etc.), all places of that type are removed.
-- For character_homebase, only places assigned to the given characterId are removed.
-- @param ptype string Place type (e.g. "public_place", "character_homebase")
-- @param sizeType string|nil Optional size type filter (e.g. "vehicle")
-- @param characterId number|nil Optional character ID to scope removal to (for homebases)
-- @return number Count of places removed
function IANeighbours:removePlacesByType(ptype, sizeType, characterId)
	local places = self.places
	if ptype == nil or places == nil or #places == 0 then
		return 0
	end

	-- If characterId is given, collect the set of place IDs assigned to that character
	local assignedPlaceIds = nil
	if characterId ~= nil and self.neighbours ~= nil then
		for _, n in pairs(self.neighbours) do
			if n ~= nil and not n.isDeleted and n.id == characterId and n.assignedHomebasePlaceIds ~= nil then
				assignedPlaceIds = {}
				for _, pid in ipairs(n.assignedHomebasePlaceIds) do
					assignedPlaceIds[tostring(pid)] = true
				end
				break
			end
		end
	end

	-- Collect indices to remove (iterate backwards for stable removal)
	local toRemove = {}
	for i = #places, 1, -1 do
		local place = places[i]
		if place ~= nil then
			local st = (place.getSemanticType ~= nil and place:getSemanticType()) or place.type
			if st == ptype then
				local sizeMatch = (sizeType == nil or place.sizeType == sizeType)
				local charMatch = true
				if characterId ~= nil then
					if assignedPlaceIds ~= nil and place.id ~= nil then
						charMatch = assignedPlaceIds[tostring(place.id)] == true
					else
						charMatch = false
					end
				end
				if sizeMatch and charMatch then
					toRemove[#toRemove + 1] = i
				end
			end
		end
	end

	if #toRemove == 0 then
		return 0
	end

	-- Remove places (already in descending index order from the backwards loop)
	for _, idx in ipairs(toRemove) do
		local removedPlace = places[idx]
		table.remove(places, idx)

		-- Clean up the removed place ID from all neighbours' assignedHomebasePlaceIds / assignedWorkplacePlaceIds
		if removedPlace and removedPlace.id ~= nil and self.neighbours ~= nil then
			local removedId = removedPlace.id
			for _, n in pairs(self.neighbours) do
				if n and not n.isDeleted then
					if n.assignedHomebasePlaceIds ~= nil then
						for j = #n.assignedHomebasePlaceIds, 1, -1 do
							local aid = n.assignedHomebasePlaceIds[j]
							if aid == removedId or (tonumber(tostring(aid)) == tonumber(tostring(removedId))) then
								table.remove(n.assignedHomebasePlaceIds, j)
							end
						end
					end
					if n.assignedWorkplacePlaceIds ~= nil then
						for j = #n.assignedWorkplacePlaceIds, 1, -1 do
							local wid = n.assignedWorkplacePlaceIds[j]
							if wid == removedId or (tonumber(tostring(wid)) == tonumber(tostring(removedId))) then
								table.remove(n.assignedWorkplacePlaceIds, j)
							end
						end
					end
				end
			end
		end
	end

	local count = #toRemove

	-- Save and rebuild
	if IANeighbours.xmlHelper and g_currentMission and g_currentMission.missionInfo and g_currentMission.missionInfo.mapId then
		if IANeighbours.debug then
			IAprintDebug("IANeighbours:removePlacesByType", string.format("saveMapConfigToFile caller: IANeighbours:removePlacesByType ptype=%s count=%d mapId=%s",
				tostring(ptype), count, tostring(g_currentMission.missionInfo.mapId)))
		end
		IANeighbours.xmlHelper:saveMapConfigToFile(g_currentMission.missionInfo.mapId)
	end
	if IANeighbours.mapInitPlaceMarkersVisible == true then
		IANeighbours:rebuildMapInitDebugPoints()
	end

	return count
end

--- Cycle the placeable tool size index (1-5) used by IAPlaceablePlacementDetector.
-- Called by the "Fields of Stories: Place Size Selection" keybind and /iaCyclePlaceSize console command.
function IANeighbours:cyclePlaceableToolSize()
	local idx = (self.placeableToolSizeIndex or 1) + 1
	if idx > (self.PLACEABLE_TOOL_MAX_SIZE or 5) then
		idx = 1
	end
	self.placeableToolSizeIndex = idx
	if self.debug then
		local sizeNames = { "character", "vehicle", "vehicle+attachment", "oversize", "large area", "silo" }
		IAprintDebug("IANeighbours", "placeableToolSizeIndex = " .. tostring(idx) .. " (" .. (sizeNames[idx] or "?") .. ")")
	end
end

--- Console command handler: cycle placeable tool size.
function IANeighbours:consoleCommandIaCyclePlaceSize()
	self:cyclePlaceableToolSize()
end

-- Tolerance (metres) when re-locating a saved hidden object by name + world position on load.
IANeighbours.HIDDEN_OBJECT_MATCH_EPS = 0.5
-- Max distance (metres, 2D) from the player to consider a "gate" object for removal.
IANeighbours.HIDE_GATE_MAX_DISTANCE = 20

--- Collect map nodes whose (lowercased) name contains `substr`, with world position and an index-path
--- hint. Reuses the same map-node traversal used elsewhere (IAMapInitJob.getMapRootNode +
--- collectRuntimeMapNodes), so it walks g_currentMission.maps[1] like the rest of map init.
-- @param string substr - case-insensitive substring to match against node names (e.g. "gate")
-- @return table[] - array of { nodeId, name, x, y, z, index }
function IANeighbours.collectMapNodesByNameSubstring(substr)
	local out = {}
	if substr == nil or substr == "" then
		return out
	end
	local needle = string.lower(tostring(substr))
	local root = IAMapInitJob and IAMapInitJob.getMapRootNode and IAMapInitJob.getMapRootNode()
	if root == nil then
		return out
	end
	local nodes = IAMapInitJob.collectRuntimeMapNodes(root)
	for _, n in ipairs(nodes) do
		if n ~= nil and n.nodeId ~= nil and entityExists(n.nodeId) and n.name ~= nil and n.name ~= "" then
			if string.find(string.lower(n.name), needle, 1, true) then
				local x, y, z = getWorldTranslation(n.nodeId)
				if x ~= nil and z ~= nil then
					out[#out + 1] = {
						nodeId = n.nodeId,
						name = n.name,
						x = x,
						y = y or 0,
						z = z,
						index = (n.hierarchyPath ~= nil) and table.concat(n.hierarchyPath, "|") or ""
					}
				end
			end
		end
	end
	return out
end

--- Find the map object nearest to the player/vehicle whose node name contains "gate", remove it from
--- the scene entirely (delete, not just setVisibility) and persist it in the map config so it stays
--- gone after a reload.
-- @return boolean removed
-- @return string|nil removedName
function IANeighbours:hideNearestGateObject()
	local px, _, pz
	if g_localPlayer then
		local v = g_localPlayer.getCurrentVehicle and g_localPlayer:getCurrentVehicle()
		if v and v.rootNode and entityExists(v.rootNode) then
			px, _, pz = getWorldTranslation(v.rootNode)
		else
			px, _, pz = g_localPlayer:getPosition()
		end
	end
	if px == nil or pz == nil then
		return false, nil
	end

	local candidates = IANeighbours.collectMapNodesByNameSubstring("gate")
	local maxDist = IANeighbours.HIDE_GATE_MAX_DISTANCE or 20
	local maxDistSq = maxDist * maxDist
	local best = nil
	local bestDistSq = math.huge
	for _, c in ipairs(candidates) do
		local dx = c.x - px
		local dz = c.z - pz
		local distSq = dx * dx + dz * dz
		if distSq < bestDistSq and distSq <= maxDistSq then
			bestDistSq = distSq
			best = c
		end
	end
	if best == nil then
		return false, nil
	end

	-- Persist before deletion: world position + index path must reflect the live scene.
	if self.hiddenMapObjects == nil then
		self.hiddenMapObjects = {}
	end
	table.insert(self.hiddenMapObjects, {
		name = best.name,
		index = best.index,
		x = best.x,
		y = best.y,
		z = best.z
	})

	-- Remove the whole node subtree (visual + collision) so the gate is gone, not just hidden.
	-- unlink + delete is the same removal pattern used elsewhere in the mod for map-linked nodes.
	if entityExists(best.nodeId) then
		IAsafeCall("IAPlaceTools.removePlaceNode", function()
			unlink(best.nodeId)
			delete(best.nodeId)
		end)
	end

	if IANeighbours.xmlHelper and g_currentMission and g_currentMission.missionInfo and g_currentMission.missionInfo.mapId then
		if IANeighbours.debug then
			IAprintDebug("IANeighbours:hideNearestGateObject", "saveMapConfigToFile caller: IANeighbours:hideNearestGateObject mapId=" .. tostring(g_currentMission.missionInfo.mapId))
		end
		IANeighbours.xmlHelper:saveMapConfigToFile(g_currentMission.missionInfo.mapId)
	end
	return true, best.name
end

--- Re-locate and delete all persisted hidden map objects (called once after the map config loads).
--- Each entry is matched by node name + saved world position (within HIDDEN_OBJECT_MATCH_EPS), which is
--- robust to scene child-index shifts caused by earlier deletions. All targets are resolved first and
--- only then deleted, so multiple hidden siblings still resolve to the correct nodes.
-- @return number - count of objects removed
function IANeighbours:applyHiddenMapObjects()
	local list = self.hiddenMapObjects
	if list == nil or #list == 0 then
		return 0
	end
	local root = IAMapInitJob and IAMapInitJob.getMapRootNode and IAMapInitJob.getMapRootNode()
	if root == nil then
		return 0
	end
	local nodes = IAMapInitJob.collectRuntimeMapNodes(root)
	local eps = IANeighbours.HIDDEN_OBJECT_MATCH_EPS or 0.5
	local eps2 = eps * eps
	local used = {}
	local toDelete = {}
	for _, h in ipairs(list) do
		if h ~= nil and h.name ~= nil and h.x ~= nil and h.z ~= nil then
			local best = nil
			local bestDistSq = math.huge
			for _, n in ipairs(nodes) do
				if n ~= nil and n.nodeId ~= nil and not used[n.nodeId] and entityExists(n.nodeId) and n.name == h.name then
					local x, y, z = getWorldTranslation(n.nodeId)
					if x ~= nil and z ~= nil then
						local dx = x - h.x
						local dy = (y or 0) - (h.y or 0)
						local dz = z - h.z
						local distSq = dx * dx + dy * dy + dz * dz
						if distSq < bestDistSq then
							bestDistSq = distSq
							best = n.nodeId
						end
					end
				end
			end
			if best ~= nil and bestDistSq <= eps2 then
				used[best] = true
				toDelete[#toDelete + 1] = best
			end
		end
	end
	local removed = 0
	for _, nodeId in ipairs(toDelete) do
		if entityExists(nodeId) then
			local ok = IAsafeCall("IAPlaceTools.removePlaceNodes", function()
				unlink(nodeId)
				delete(nodeId)
			end)
			if ok then
				removed = removed + 1
			end
		end
	end
	return removed
end

--- Static placeable definitions per farmer neighbour (keyed by externalId).
-- Each entry maps an externalId string to an array of placeable definitions.
-- A placeable definition contains:
--   xmlFilename (string) — Store item XML path relative to mod directory
-- The position is resolved from the neighbour's homebase / large_area farm place.
-- Silo placeables are now spawned via dedicated silo IAMapPlaces (sizeType="silo").
-- Add non-silo farmer placeables here (e.g. sheds) by farmer externalId.
IANeighbours.FARMER_PLACEABLES = {
}

--- Get placeable uniqueId by externalId (mirrors vehicleIdMapping pattern).
-- @param string externalId
-- @return string|nil uniqueId
function IANeighbours:getPlaceableUniqueIdByExternalId(externalId)
	if externalId == nil or IANeighbours.placeableIdMapping == nil then
		return nil
	end
	return IANeighbours.placeableIdMapping[externalId]
end

--- Set placeable ID mapping (externalId -> uniqueId).
-- @param string externalId
-- @param string uniqueId
function IANeighbours:setPlaceableIdMapping(externalId, uniqueId)
	if externalId == nil or uniqueId == nil then
		return
	end
	if IANeighbours.placeableIdMapping == nil then
		IANeighbours.placeableIdMapping = {}
	end
	IANeighbours.placeableIdMapping[externalId] = uniqueId
end

--- Add a single map-init entry to IANeighbours.places (via IAPlacesLoader so it is available for situation spawning).
-- @param table entry - Map-init entry with type, x, y, z, rotation, optional id, optional characterNumber, optional withVehicle, optional withAttachment
function IANeighbours:addPlaceFromMapInitEntry(entry)
	if self.placesLoader == nil or self.placesLoader.addPlaceFromMapInitEntry == nil then
		return
	end
	self.placesLoader:addPlaceFromMapInitEntry(entry)
end

--- Roadside places from traffic splines (see IAPlacesLoader:addPlacesFromTrafficSplines).
function IANeighbours:addPlacesFromTrafficSplines(options)
	if self.placesLoader == nil or self.placesLoader.addPlacesFromTrafficSplines == nil then
		return 0
	end
	return self.placesLoader:addPlacesFromTrafficSplines(options)
end

--- Add places from g_currentMission.economyManager.sellingStations unload trigger aiNodes (see IAPlacesLoader:addPlacesFromSellingStations).
function IANeighbours:addPlacesFromSellingStations(options)
	if self.placesLoader == nil or self.placesLoader.addPlacesFromSellingStations == nil then
		return 0
	end
	return self.placesLoader:addPlacesFromSellingStations(options)
end
