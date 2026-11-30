--
-- IADebugDraw.lua — debug marker / overlay drawing for Fields of Stories.
--
-- Extracted verbatim from IANeighbours.lua (entry-point split); every symbol stays an
-- IANeighbours member so all existing IANeighbours:foo(...) call sites keep working.
--
--- Build a short label for map-wide vehicle presence debug markers.
function IANeighbours:buildVehiclePresenceDebugLabel(neighbour, ia)
	local parts = {}
	if neighbour ~= nil and neighbour.name ~= nil then
		table.insert(parts, tostring(neighbour.name))
	end
	if ia.type ~= nil and ia.type ~= "" then
		table.insert(parts, tostring(ia.type))
	end
	if ia.category ~= nil and ia.category ~= "" then
		table.insert(parts, "(" .. tostring(ia.category) .. ")")
	end
	if ia.uniqueId ~= nil then
		table.insert(parts, "uid=" .. tostring(ia.uniqueId))
	end
	local ps = ia.presenceState
	if ps ~= nil then
		table.insert(parts, tostring(ps.owner or "?") .. "/" .. tostring(ps.mode or "?"))
	end
	if ia.vehicleIsVisible ~= true then
		table.insert(parts, "engineHidden")
	end
	if ia.isBorrowedByPlayer == true then
		table.insert(parts, "borrowed")
	end
	if #parts == 0 then
		return "vehicle"
	end
	return table.concat(parts, " ")
end

--- Pick drawDebugPoint RGBA from desired presence / visibility (engineHidden = red).
function IANeighbours:vehiclePresenceDebugMarkerColor(ia)
	if ia == nil or ia.vehicleIsVisible ~= true then
		return 255, 40, 40, 200
	end
	local ps = ia.presenceState
	local owner = ps ~= nil and ps.owner or "none"
	if owner == "situation" then
		return 40, 255, 80, 200
	end
	if owner == "homebase" then
		return 80, 180, 255, 200
	end
	if owner == "borrowed" then
		return 220, 120, 255, 200
	end
	return 255, 220, 60, 200
end

--- Every frame: draw markers at actual game vehicle world positions (no range limit; ignores hide state).
function IANeighbours:drawVehiclePresenceDebugMarkers()
	if g_currentMission == nil then
		return
	end
	local neighbours = IANeighbours.neighbours
	if neighbours == nil then
		return
	end
	for _, neighbour in pairs(neighbours) do
		if neighbour ~= nil and not neighbour.isDeleted and neighbour.vehicles ~= nil then
			for _, ia in pairs(neighbour.vehicles) do
				if ia ~= nil then
					local x, y, z = nil, nil, nil
					local gv = ia.vehicle
					if gv ~= nil and gv.rootNode ~= nil and entityExists(gv.rootNode) then
						x, y, z = getWorldTranslation(gv.rootNode)
						ia.realPositionX = x
						ia.realPositionY = y
						ia.realPositionZ = z
					elseif ia.realPositionX ~= nil and ia.realPositionZ ~= nil then
						x, y, z = ia.realPositionX, ia.realPositionY, ia.realPositionZ
					end
					if x ~= nil and y ~= nil and z ~= nil then
						local r, g, b, a = IANeighbours:vehiclePresenceDebugMarkerColor(ia)
						drawDebugPoint(x, y, z, r, g, b, a, false)
						if Utils.renderTextAtWorldPosition and getCorrectTextSize then
							local label = IANeighbours:buildVehiclePresenceDebugLabel(neighbour, ia)
							Utils.renderTextAtWorldPosition(x, y + 0.5, z, label, getCorrectTextSize(0.011), 0)
						end
					end
				end
			end
		end
	end
end

--- Draw one fieldwork border debug point: tier = pillar height (1–4 dots); labels use text size not color.
function IANeighbours:drawFieldworkBorderDebugPoint(x, z, label, tier, sitTag)
	if x == nil or z == nil then
		return
	end
	local y = 0
	if g_terrainNode ~= nil and getTerrainHeightAtWorldPos ~= nil then
		y = getTerrainHeightAtWorldPos(g_terrainNode, x, 0, z) + 0.25
	end
	local t = math.max(1, math.min(4, math.floor(tonumber(tier) or 1)))
	local step = 0.4
	for i = 0, t - 1 do
		drawDebugPoint(x, y + i * step, z, 50, 50, 50, 100, false)
	end
	if Utils.renderTextAtWorldPosition and getCorrectTextSize and label ~= nil and label ~= "" then
		local textSize = 0.008
		if t >= 4 then
			textSize = 0.016
		elseif t >= 3 then
			textSize = 0.013
		elseif t >= 2 then
			textSize = 0.011
		end
		local prefix = sitTag ~= nil and (tostring(sitTag) .. " ") or ""
		Utils.renderTextAtWorldPosition(x, y + t * step + 0.15, z, prefix .. tostring(label), getCorrectTextSize(textSize), 0)
	end
end

--- Draw a debug line between two XZ points (same neutral color as points).
function IANeighbours:drawFieldworkBorderDebugSegment(x1, z1, x2, z2, yBase)
	if drawDebugLine == nil or x1 == nil or z1 == nil or x2 == nil or z2 == nil then
		return
	end
	local y1, y2 = yBase or 0, yBase or 0
	if g_terrainNode ~= nil and getTerrainHeightAtWorldPos ~= nil then
		y1 = getTerrainHeightAtWorldPos(g_terrainNode, x1, 0, z1) + 0.35
		y2 = getTerrainHeightAtWorldPos(g_terrainNode, x2, 0, z2) + 0.35
	end
	drawDebugLine(x1, y1, z1, 50, 50, 50, x2, y2, z2, 50, 50, 50)
end

--- Every frame: field polygon + longest-edge spawn geometry for all active fieldwork situations (no draw range limit).
function IANeighbours:drawFieldworkBorderDebugMarkers()
	if g_currentMission == nil or type(IAHelper_collectFieldBorderSpawnDebugPoints) ~= "function" then
		return
	end
	local situations = self:getAllActiveSituations()
	for _, situation in ipairs(situations) do
		if situation ~= nil and situation.jobType ~= nil and situation.farmland ~= nil and situation.farmland.field ~= nil then
			local field = situation.farmland.field
			local combined = 0
			if type(situation.iaResolveCombinedFieldworkWidth) == "function" then
				combined = situation:iaResolveCombinedFieldworkWidth()
			end
			local sitTag = tostring(situation.id or situation.farmlandId or "?")
			local points = IAHelper_collectFieldBorderSpawnDebugPoints(field, combined, nil)
			for _, p in ipairs(points) do
				if p.segment == true then
					IANeighbours:drawFieldworkBorderDebugSegment(p.x1, p.z1, p.x2, p.z2, nil)
				elseif p.x ~= nil and p.z ~= nil then
					IANeighbours:drawFieldworkBorderDebugPoint(p.x, p.z, p.label, p.tier, sitTag)
				end
			end
			if situation.positionX ~= nil and situation.positionZ ~= nil then
				IANeighbours:drawFieldworkBorderDebugPoint(situation.positionX, situation.positionZ, "[SIT] stored pose", 3, sitTag)
				if situation.rotation ~= nil and MathUtil ~= nil and type(MathUtil.getDirectionFromYRotation) == "function" then
					local fwdX, fwdZ = MathUtil.getDirectionFromYRotation(situation.rotation)
					local tx, tz = situation.positionX + fwdX * 4, situation.positionZ + fwdZ * 4
					IANeighbours:drawFieldworkBorderDebugPoint(tx, tz, "[SIT-YAW] heading", 2, sitTag)
					IANeighbours:drawFieldworkBorderDebugSegment(situation.positionX, situation.positionZ, tx, tz, nil)
				end
			end
		end
	end
end

function IANeighbours:addDebugPoint(node)
	table.insert(IANeighbours.debugPoints, node)
end

--- Add a debug point at world position (x, y, z). Drawn every frame in update. Optional label and rotation (yaw radians).
-- @param number x world X
-- @param number y world Y
-- @param number z world Z
-- @param string|nil text optional label (e.g. place type) to render at position
-- @param number|nil rotationY optional yaw in radians (so the "2 units behind" tick uses correct direction)
function IANeighbours:addDebugPointAtPosition(x, y, z, text, rotationY, constructionSuppressed)
	if x == nil or y == nil or z == nil then
		return
	end
	if g_currentMission == nil or g_currentMission.terrainRootNode == nil then
		return
	end
	local node = createTransformGroup("IAMapInitPlaceDebug")
	if node == nil or node == 0 then
		return
	end
	setTranslation(node, x, y, z)
	if rotationY ~= nil then
		setRotation(node, 0, rotationY, 0)
	end
	link(g_currentMission.terrainRootNode, node)
	table.insert(IANeighbours.debugPoints, { node = node, text = text, constructionSuppressed = constructionSuppressed == true })
	return node
end

--- Remove one debug point created by addDebugPointAtPosition (or raw node entry). Does not clear map-init parents or probe spheres.
function IANeighbours:removeDebugPointNode(node)
	if node == nil or node == 0 or IANeighbours.debugPoints == nil then
		return
	end
	for i = #IANeighbours.debugPoints, 1, -1 do
		local debugPoint = IANeighbours.debugPoints[i]
		local n = type(debugPoint) == "table" and debugPoint.node or debugPoint
		if n == node then
			if entityExists(node) then
				unlink(node)
				delete(node)
			end
			table.remove(IANeighbours.debugPoints, i)
			return
		end
	end
end

--- Overlap callback used by isPositionBlockedByCollision: collects transform IDs of overlapping collision shapes.
function IANeighbours:overlapCollectorCallback(transformId)
	if transformId ~= nil then
		-- Use instance storage so helpers don't depend on the global singleton name.
		table.insert(self._overlapCollectorIds or {}, transformId)
	end
	return true
end

--- Raw world-position overlap (overlapSphere + filters). For map places, use IAMapPlace:isBlockedByCollision(options).
-- Uses physics overlapSphere; terrain is excluded so only buildings, vehicles, placeables, etc. count as blocking.
-- For map places, callers (IAMapPlace:isBlockedByCollision) pass y = surfaceY + radius so the probe does not extend below ground.
-- @param number x world X
-- @param number y world Y
-- @param number z world Z
-- @param number radiusM optional radius in meters (default PLACE_COLLISION_CHECK_RADIUS)
-- @param number|table excludeNodeId optional: single node id, or table of node ids to exclude (node and all nested children not counted as blocking)
-- @return boolean blocked, table blockingInfos (array of "name (id=N)" strings), table blockingNodeIds (array of node ids for debug points)
-- [deprecated] isPositionBlockedByCollision moved to getPositionBlockedByCollision(neighbours, ...) in IAHelper.lua

--- Draw a wireframe “sphere” as three great circles at (px,py,pz) with radius radiusM. Uses DebugUtil.drawDebugCircle (XZ) + drawDebugLine (XY and YZ). RGB 0–255 converted to 0–1 for DebugUtil.
function IANeighbours.drawCollisionProbeSphereWireframe(px, py, pz, radiusM, r255, g255, b255)
	if radiusM == nil or radiusM <= 0 or px == nil or pz == nil then
		return
	end
	local pyv = py or 0
	local r = math.max(0, math.min(1, (r255 or 80) / 255))
	local g = math.max(0, math.min(1, (g255 or 200) / 255))
	local bcol = math.max(0, math.min(1, (b255 or 255) / 255))
	local col = { r, g, bcol }
	local steps = math.max(18, math.min(40, math.floor(radiusM * 12 + 18)))
	if DebugUtil ~= nil and DebugUtil.drawDebugCircle ~= nil then
		DebugUtil.drawDebugCircle(px, pyv, pz, radiusM, steps, col, false, false, false)
	end
	if drawDebugLine == nil then
		return
	end
	local function seg(x1, y1, z1, x2, y2, z2)
		drawDebugLine(x1, y1, z1, r, g, bcol, x2, y2, z2, r, g, bcol)
	end
	for i = 1, steps do
		local a1 = ((i - 1) / steps) * 2 * math.pi
		local a2 = (i / steps) * 2 * math.pi
		-- XY plane at world Z = pz
		local xa1, ya1 = px + math.cos(a1) * radiusM, pyv + math.sin(a1) * radiusM
		local xa2, ya2 = px + math.cos(a2) * radiusM, pyv + math.sin(a2) * radiusM
		seg(xa1, ya1, pz, xa2, ya2, pz)
		-- YZ plane at world X = px
		local yb1, zb1 = pyv + math.cos(a1) * radiusM, pz + math.sin(a1) * radiusM
		local yb2, zb2 = pyv + math.cos(a2) * radiusM, pz + math.sin(a2) * radiusM
		seg(px, yb1, zb1, px, yb2, zb2)
	end
end

--- Get debug box length in meters for a place. Single source of truth for all place debug display.
-- @param boolean withVehicle legacy size flag
-- @param boolean withAttachment legacy size flag
-- @param string sizeType optional (character/vehicle/vehicle_attachment/oversize_vehicle/large_area)
function IANeighbours.getPlaceDebugBoxLength(withVehicle, withAttachment, sizeType)
	local st = sizeType ~= nil and string.lower(tostring(sizeType)) or nil
	if st == "large_area" then
		return IANeighbours.PLACE_DEBUG_BOX_LENGTH_LARGE_AREA
	end
	if st == "silo" then
		return IANeighbours.PLACE_DEBUG_BOX_LENGTH_SILO
	end
	if st == "oversize_vehicle" then
		return IANeighbours.PLACE_DEBUG_BOX_LENGTH_OVERSIZE
	end
	if withAttachment == true then
		return IANeighbours.PLACE_DEBUG_BOX_LENGTH_ATTACH
	end
	if withVehicle == true then
		return IANeighbours.PLACE_DEBUG_BOX_LENGTH_VEHICLE
	end
	return nil
end

--- Get debug box half-width (side extent) in meters for a place. Default PLACE_DEBUG_SIDE_M; "large_area" widens it.
-- @param boolean withVehicle legacy size flag (currently unused; kept for symmetry with getPlaceDebugBoxLength)
-- @param boolean withAttachment legacy size flag (currently unused; kept for symmetry)
-- @param string sizeType optional (character/vehicle/vehicle_attachment/oversize_vehicle/large_area)
function IANeighbours.getPlaceDebugBoxSide(withVehicle, withAttachment, sizeType)
	local st = sizeType ~= nil and string.lower(tostring(sizeType)) or nil
	if st == "large_area" then
		return IANeighbours.PLACE_DEBUG_SIDE_LARGE_AREA
	end
	if st == "silo" then
		return IANeighbours.PLACE_DEBUG_SIDE_SILO
	end
	return IANeighbours.PLACE_DEBUG_SIDE_M
end

--- For long attach debug box: world positions of rear collision probes (excluding center). Empty if not withAttachment or no back span.
-- Uses getWorldPositionFromYawLocalOffset — same frame as IAHelper_computePlaceDebugBoxCorners (local offset (off[1], 0, off[2]); back at local Z = −back).
function IANeighbours.getAttachBackProbeWorldPositions(centerX, centerY, centerZ, rotationY, withVehicle, withAttachment, sizeType)
	if withAttachment ~= true or centerX == nil or centerZ == nil then
		return {}
	end
	local boxLen = IANeighbours.getPlaceDebugBoxLength(withVehicle, withAttachment, sizeType)
	if boxLen == nil or boxLen <= 0 then
		return {}
	end
	local front = IANeighbours.PLACE_DEBUG_FRONT_M or 3
	local back = math.max(0, boxLen - front)
	if back <= 0 then
		return {}
	end
	local fracs = IANeighbours.PLACE_ATTACH_BACK_PROBE_FRACTIONS
	if fracs == nil or #fracs == 0 then
		fracs = { 1 / 3, 2 / 3 }
	end
	local ry = rotationY or 0
	local cy = centerY or 0
	local out = {}
	for _, frac in ipairs(fracs) do
		if frac ~= nil and frac > 0 then
			local localZ = -back * frac
			local wx, _, wz = getWorldPositionFromYawLocalOffset(centerX, cy, centerZ, ry, 0, 0, localZ)
			if wx ~= nil and wz ~= nil then
				table.insert(out, { wx, wz })
			end
		end
	end
	return out
end

--- Merge two isPositionBlockedByCollision results; dedupes blockingNodeIds while keeping parallel blockingInfos.
function IANeighbours.mergeBlockingCollisionResults(blocked1, infos1, ids1, blocked2, infos2, ids2)
	if blocked2 ~= true then
		return blocked1, infos1, ids1
	end
	if blocked1 ~= true then
		return blocked2, infos2, ids2
	end
	infos1, ids1 = infos1 or {}, ids1 or {}
	infos2, ids2 = infos2 or {}, ids2 or {}
	local infos, ids = {}, {}
	local seen = {}
	for i, nid in ipairs(ids1) do
		if nid ~= nil and not seen[nid] then
			seen[nid] = true
			table.insert(ids, nid)
			table.insert(infos, infos1[i] or ("id=" .. tostring(nid)))
		end
	end
	for i, nid in ipairs(ids2) do
		if nid ~= nil and not seen[nid] then
			seen[nid] = true
			table.insert(ids, nid)
			table.insert(infos, infos2[i] or ("id=" .. tostring(nid)))
		end
	end
	return true, infos, ids
end

--- Add center debug point and optional corner box for one place. Use this from rebuildMapInitDebugPoints and Map Init dialog to avoid duplicating logic.
--When IANeighbours.debug is true: appends collision status " [blocked: ...]" / " [OK]" / " [ignoreCollision]" and may add points at blocking nodes; draws a 2.5 m wireframe
-- sphere (visual only).
-- When debug is false: no collision queries (fast path when many place markers are rebuilt at once).
-- @param number excludeNodeId optional extra exclude root (merged in IAMapPlace:isBlockedByCollision when placeRef set)
-- @param boolean ignoreCollision optional when true: do not run overlap check; label shows collision check off (debug only)
-- @param table placeRef optional IAMapPlace — when set, collision matches situation selection / isPlaceBlockedByCollision (Y from terrain, full collision excludes)
function IANeighbours:addPlaceDebugPointsAt(x, y, z, rotation, label, withVehicle, withAttachment, excludeNodeId, ignoreCollision, placeRef, sizeType)
	if x == nil or z == nil or label == nil then
		return
	end
	local rot = rotation or 0
	local yVal = (y ~= nil) and y or 0
	local blocked, blockingInfos, blockingNodeIds = false, {}, {}
	local statusSuffix = ""
	if IANeighbours.debug == true then
		if ignoreCollision == true then
			statusSuffix = " [ignoreCollision]"
		else
			if placeRef ~= nil and placeRef.isBlockedByCollision ~= nil then
				blocked, blockingInfos, blockingNodeIds = placeRef:isBlockedByCollision({ excludeNodeIds = excludeNodeId })
			else
				local physR = IANeighbours.PLACE_COLLISION_CHECK_RADIUS or 0.5
				if withVehicle ~= true and withAttachment ~= true then
					physR = IANeighbours.PLACE_COLLISION_CHECK_RADIUS_CHARACTER_ONLY or 0.25
				end
				blocked, blockingInfos, blockingNodeIds = getPositionBlockedByCollision(self, x, yVal + physR, z, nil, excludeNodeId)
				if withAttachment == true then
					local probes = IANeighbours.getAttachBackProbeWorldPositions(x, yVal, z, rot, withVehicle, withAttachment, sizeType)
					for _, p in ipairs(probes) do
						local wx, wz = p[1], p[2]
						if wx ~= nil and wz ~= nil then
							local surf = yVal
							if g_terrainNode ~= nil and getTerrainHeightAtWorldPos ~= nil then
								local ty = getTerrainHeightAtWorldPos(g_terrainNode, wx, 0, wz)
								if ty ~= nil then
									surf = ty
								end
							end
							local b2, inf2, id2 = getPositionBlockedByCollision(self, wx, surf + physR, wz, nil, excludeNodeId)
							blocked, blockingInfos, blockingNodeIds = IANeighbours.mergeBlockingCollisionResults(blocked, blockingInfos, blockingNodeIds, b2, inf2, id2)
						end
					end
				end
			end
			if blocked and blockingInfos and #blockingInfos > 0 then
				statusSuffix = " [blocked: " .. table.concat(blockingInfos, ", ") .. "]"
			else
				statusSuffix = blocked and " [blocked]" or " [OK]"
			end
		end
	end
	if IANeighbours.debug == true and ignoreCollision ~= true then
		local rSphere = IANeighbours.PLACE_COLLISION_DEBUG_SPHERE_RADIUS_M or 2.5
		if withVehicle ~= true and withAttachment ~= true then
			rSphere = IANeighbours.PLACE_COLLISION_DEBUG_SPHERE_RADIUS_CHARACTER_ONLY_M or 0.25
		end
		if IANeighbours.collisionProbeSpheres == nil then
			IANeighbours.collisionProbeSpheres = {}
		end
		local function pushProbeSphere(sx, sz, syCenter, cr, cg, cb)
			table.insert(IANeighbours.collisionProbeSpheres, { x = sx, y = syCenter, z = sz, radius = rSphere, r = cr, g = cg, b = cb })
		end
		local sphereY = (placeRef ~= nil and placeRef.getCollisionDebugSphereCenterWorldY ~= nil)
			and placeRef:getCollisionDebugSphereCenterWorldY()
			or (yVal + rSphere)
		pushProbeSphere(x, z, sphereY, 80, 200, 255)
		if withAttachment == true then
			local probes = IANeighbours.getAttachBackProbeWorldPositions(x, yVal, z, rot, withVehicle, withAttachment, sizeType)
			for _, p in ipairs(probes) do
				local wx, wz = p[1], p[2]
				if wx ~= nil and wz ~= nil then
					local rearY = yVal + rSphere
					if placeRef ~= nil and placeRef.getCollisionDebugSphereCenterWorldYAt ~= nil then
						rearY = placeRef:getCollisionDebugSphereCenterWorldYAt(wx, wz)
					elseif g_terrainNode ~= nil and getTerrainHeightAtWorldPos ~= nil then
						local ty = getTerrainHeightAtWorldPos(g_terrainNode, wx, 0, wz)
						if ty ~= nil then
							rearY = ty + rSphere
						end
					end
					pushProbeSphere(wx, wz, rearY, 220, 160, 80)
				end
			end
		end
	end
	IANeighbours:addDebugPointAtPosition(x, yVal, z, label .. statusSuffix, rot, true)
	if blocked and blockingNodeIds and #blockingNodeIds > 0 then
		for i, nodeId in ipairs(blockingNodeIds) do
			if nodeId ~= nil and entityExists(nodeId) then
				local bx, by, bz = getWorldTranslation(nodeId)
				if bx ~= nil and bz ~= nil then
					local nodeLabel = (blockingInfos and blockingInfos[i]) or ("id=" .. tostring(nodeId))
					self:addDebugPointAtPosition(bx, by or 0, bz, "block: " .. nodeLabel, nil, true)
				end
			end
		end
	end
	IAHelper_addPlaceDebugBox(IANeighbours, x, yVal, z, rot, withVehicle, withAttachment, sizeType)
end

--- Clear all debug points (unlink and delete nodes). Also deletes place corner parents.
function IANeighbours:clearAllDebugPoints()
	if IANeighbours.debugPoints ~= nil then
		for _, debugPoint in pairs(IANeighbours.debugPoints) do
			if debugPoint ~= nil then
				local node = type(debugPoint) == "table" and debugPoint.node or debugPoint
				if node ~= nil and entityExists(node) then
					unlink(node)
					delete(node)
				end
			end
		end
		IANeighbours.debugPoints = {}
	end
	IANeighbours.collisionProbeSpheres = {}
	IANeighbours.mapInitPlaceDebugBoxes = {}
	if IANeighbours.mapInitPlaceDebugParents ~= nil then
		for _, parent in ipairs(IANeighbours.mapInitPlaceDebugParents) do
			if parent ~= nil and entityExists(parent) then
				unlink(parent)
				delete(parent)
			end
		end
		IANeighbours.mapInitPlaceDebugParents = {}
	end
end

--- Map-init debug: mark vehicle shop spawn rectangle from `g_currentMission.storeSpawnPlaces` (same L/W and max caps as IAPlacesLoader workshop grid).
-- Start = spawn origin (s=0,t=0); end = world corner at (s=L,t=W), opposite the origin along both axes.
function IANeighbours:addStoreSpawnAreaDebugPoints()
	local m = g_currentMission
	local list = m and m.storeSpawnPlaces
	if list == nil or type(list) ~= "table" then
		return
	end
	local terrainYOffset = 0.15
	for si, spawn in ipairs(list) do
		if spawn ~= nil and type(spawn) == "table" then
			local sx = tonumber(spawn.startX)
			local sy = tonumber(spawn.startY)
			local sz = tonumber(spawn.startZ)
			local L = tonumber(spawn.width)
			local W = tonumber(spawn.length)
			if sx ~= nil and sz ~= nil and L ~= nil and W ~= nil and L > 0 and W > 0 then
				local maxL = tonumber(spawn.maxWidth)
				local maxW = tonumber(spawn.maxLength)
				if maxL ~= nil and maxL > 0 and maxL < math.huge and maxL < L then
					L = maxL
				end
				if maxW ~= nil and maxW > 0 and maxW < math.huge and maxW < W then
					W = maxW
				end
				local ux, uy, uz = normalizeVec3(spawn.dirX, spawn.dirY, spawn.dirZ)
				local vx, vy, vz = normalizeVec3(spawn.dirPerpX, spawn.dirPerpY, spawn.dirPerpZ)
				if ux ~= nil and vx ~= nil then
					local yOff = tonumber(spawn.yOffset) or 0
					local function worldYAt(wx, wz)
						local yy = (sy or 0) + yOff
						if g_terrainNode ~= nil and getTerrainHeightAtWorldPos ~= nil then
							local th = getTerrainHeightAtWorldPos(g_terrainNode, wx, 0, wz)
							if th ~= nil and th == th then
								yy = th + terrainYOffset
							end
						end
						return yy
					end
					local xEnd = sx + ux * L + vx * W
					local zEnd = sz + uz * L + vz * W
					self:addDebugPointAtPosition(sx, worldYAt(sx, sz), sz, string.format("Vehicle shop area start (#%d)", si), nil, true)
					self:addDebugPointAtPosition(xEnd, worldYAt(xEnd, zEnd), zEnd, string.format("Vehicle shop area end (#%d)", si), nil, true)
				end
			end
		end
	end
end

--- Place kind suffix for debug labels: "Character", "Vehicle", or "Vehicle+Attach".
-- @param boolean|nil withVehicle
-- @param boolean|nil withAttachment
-- @return string
function IANeighbours.getPlaceKindDebugSuffix(withVehicle, withAttachment)
	if withAttachment == true then
		return "Vehicle+Attach"
	end
	if withVehicle == true then
		return "Vehicle"
	end
	return "Character"
end

--- Place kind suffix when sizeType is available (falls back to the withVehicle/withAttachment flags).
-- @param string|nil sizeType
-- @param boolean|nil withVehicle
-- @param boolean|nil withAttachment
-- @return string
function IANeighbours.getPlaceKindDebugSuffixBySizeType(sizeType, withVehicle, withAttachment)
	local st = sizeType ~= nil and string.lower(tostring(sizeType)) or nil
	if st == "large_area" then
		return "LargeArea"
	end
	if st == "silo" then
		return "Silo"
	end
	if st == "oversize_vehicle" then
		return "Oversize"
	end
	if st == "vehicle_attachment" then
		return "Vehicle+Attach"
	end
	if st == "vehicle" then
		return "Vehicle"
	end
	if st == "character" then
		return "Character"
	end
	return IANeighbours.getPlaceKindDebugSuffix(withVehicle, withAttachment)
end

--- Debug marker label of one place entry (type, character, place kind, id).
-- @param IAMapPlace|nil entry
-- @return string|nil
function IANeighbours.getLabelForMapInitPlaceEntry(entry)
	if entry == nil or entry.type == nil then
		return nil
	end
	local label = tostring(entry.type)
	if entry.characterNumber ~= nil then
		label = label .. " (" .. tostring(entry.characterNumber) .. ")"
		local charName = IANeighbours.getCharacterNameByNumber(entry.characterNumber)
		if charName ~= nil and charName ~= "" then
			label = label .. " - " .. charName
		end
	else
		local assignedNames = IANeighbours.getAssignedCharacterNamesForHomebasePlace(entry)
		if assignedNames ~= nil and assignedNames ~= "" then
			label = label .. " - " .. assignedNames
		end
	end
	label = label .. " - " .. IANeighbours.getPlaceKindDebugSuffixBySizeType(entry.sizeType, entry.withVehicle, entry.withAttachment)
	if entry.id ~= nil then
		label = label .. " [id=" .. tostring(entry.id) .. "]"
	end
	return label
end

--- True for place types not shown as debug markers (too many defaults, e.g. tree rows).
-- @param IAMapPlace|nil place
-- @return boolean
function IANeighbours.shouldExcludePlaceFromMapInitDebug(place)
	if place == nil then
		return true
	end
	local st = string.lower(tostring((place.getSemanticType ~= nil and place:getSemanticType()) or place.type or ""))
	return st == "roadside_trees"
end

--- Rebuild debug points from IANeighbours.places (all places with absolute coords). When both withVehicle and withAttachment are false: one center point only. sizeType may
--- override legacy vehicle/attachment box dimensions.
function IANeighbours:rebuildMapInitDebugPoints()
	IANeighbours:clearAllDebugPoints()
	local places = self.places
	if places ~= nil then
		for _, place in ipairs(places) do
			if place and place.x ~= nil and place.z ~= nil
				and not IANeighbours.shouldExcludePlaceFromMapInitDebug(place) then
				local label = IANeighbours.getLabelForMapInitPlaceEntry(place) or place.type
				local excl = (IANeighbours.debug == true) and self:getPrimaryPlaceDebugCollisionExcludeNodeId(place) or nil
				self:addPlaceDebugPointsAt(place.x, place.y or 0, place.z, place.rotation or 0, label, place.withVehicle, place.withAttachment, excl, place.ignoreCollision == true, place, place.sizeType)
			end
		end
	end
	self:addStoreSpawnAreaDebugPoints()
end
