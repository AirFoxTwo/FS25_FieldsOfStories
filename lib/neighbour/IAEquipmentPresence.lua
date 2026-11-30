--
-- FS25 Fields of Stories - equipment presence (3 layers)
-- Layer 1 State: desired presence only (no game calls)
-- Layer 2 Reconcile: diff desired vs actual, sole high-level authority
-- Layer 3 Mechanics: delegated to IANeighbourVehicle:mech_* (no policy)
--

IAEquipmentPresence = {}

-- ---------------------------------------------------------------------------
-- Layer 1 — Presence state model
-- ---------------------------------------------------------------------------

IAEquipmentPresence.State = {}

function IAEquipmentPresence.State.newDefault()
	return {
		owner = "none",
		mode = "hidden",
		pose = nil,
		attachment = nil,
		parkingPlaceId = nil
	}
end

function IAEquipmentPresence.State.ensure(ia)
	if ia.presenceState == nil then
		ia.presenceState = IAEquipmentPresence.State.newDefault()
	end
	return ia.presenceState
end

--- Single integration point for vehicle map hotspot lifecycle (borrowed = visible, otherwise removed).
-- Acts only on transitions and on the first apply after the game vehicle has been attached.
-- Safe to call when ia.vehicle is nil (no-op until vehicle is loaded; flag is left unset so a later call applies).
function IAEquipmentPresence.State.applyVehicleHotspotForPresence(ia)
	if ia == nil or ia.vehicle == nil then
		IAprintDebug("IAEquipmentPresence.State.applyVehicleHotspotForPresence()", string.format(
			"[BORROW-CANCEL] early-return ia=%s vehicle=%s",
			ia ~= nil and "present" or "nil",
			ia ~= nil and (ia.vehicle ~= nil and "present" or "NIL") or "n/a"
		), ia ~= nil and ia.neighbour or nil, ia, nil)
		return
	end

	-- TODO: temorary disabled until the borrow-equipment missions are fixed (hotspot is not removed correctly after mission)
	local desired = false--ia.presenceState ~= nil and ia.presenceState.owner == "borrowed"
	IAprintDebug("IAEquipmentPresence.State.applyVehicleHotspotForPresence()", string.format(
		"[BORROW-CANCEL] entry desired=%s vehicleHotspotApplied=%s presence.owner=%s mapHotspot=%s",
		tostring(desired), tostring(ia.vehicleHotspotApplied),
		tostring(ia.presenceState ~= nil and ia.presenceState.owner),
		tostring(ia.vehicle.mapHotspot)
	), ia.neighbour, ia, nil)
	if ia.vehicleHotspotApplied == desired then
		IAprintDebug("IAEquipmentPresence.State.applyVehicleHotspotForPresence()", string.format(
			"[BORROW-CANCEL] no-op (vehicleHotspotApplied==desired==%s) -> engine map hotspot UNCHANGED",
			tostring(desired)
		), ia.neighbour, ia, nil)
		return
	end
	if IABorrowAccess == nil then
		IAprintDebug("IAEquipmentPresence.State.applyVehicleHotspotForPresence()", "[BORROW-CANCEL] IABorrowAccess=nil -> cannot toggle hotspot", ia.neighbour, ia, nil)
		return
	end
	if desired then
		if IABorrowAccess.ensureVehicleMapHotspot ~= nil then
			IABorrowAccess.ensureVehicleMapHotspot(ia.vehicle)
		end
	else
		if IABorrowAccess.removeVehicleMapHotspot ~= nil then
			IABorrowAccess.removeVehicleMapHotspot(ia.vehicle)
		end
	end
	ia.vehicleHotspotApplied = desired
	IAprintDebug("IAEquipmentPresence.State.applyVehicleHotspotForPresence()", string.format(
		"[BORROW-CANCEL] applied desired=%s mapHotspot(now)=%s",
		tostring(desired), tostring(ia.vehicle.mapHotspot)
	), ia.neighbour, ia, nil)
end

--- Re-apply once after mechanics that may have recreated an engine vehicle hotspot.
function IAEquipmentPresence.State.reapplyVehicleHotspotForPresence(ia)
	if ia == nil then
		return
	end
	ia.vehicleHotspotApplied = nil
	IAEquipmentPresence.State.applyVehicleHotspotForPresence(ia)
end

function IAEquipmentPresence.State.reportStateChange(ia,s,source)
	if s == nil then
		return
	end
	if source == nil then
		source = "unknown"
	end
	local str = "State changed: from "..tostring(source)..": "..tostring(s.owner).." "..tostring(s.mode)
	if s.attachment ~= nil then
		str = str .. " Attachment: " .. tostring(s.attachment.role) .. " " .. tostring(s.attachment.parentUniqueId)
	end
	if s.parkingPlaceId ~= nil then
		str = str .. " Parking Place: " .. tostring(s.parkingPlaceId)
	end
	IAprintDebug("IAEquipmentPresence.State.reportStateChange()", str, ia.neighbour, ia, nil)
end
function IAEquipmentPresence.State.setDesiredHidden(ia)
	local s = IAEquipmentPresence.State.ensure(ia)
	s.owner = "none"
	s.mode = "hidden"
	s.pose = nil
	s.attachment = nil
	s.parkingPlaceId = nil
	IAEquipmentPresence.State.reportStateChange(ia, s, "setDesiredHidden")
	IAEquipmentPresence.State.applyVehicleHotspotForPresence(ia)
end

function IAEquipmentPresence.State.setDesiredHomebase(ia, pose, parkingPlaceId)
	local s = IAEquipmentPresence.State.ensure(ia)
	s.owner = "homebase"
	s.mode = "visible"
	s.pose = pose
	s.attachment = nil
	s.parkingPlaceId = parkingPlaceId
	if pose ~= nil then
		ia.positionX = pose.x
		ia.positionY = pose.y
		ia.positionZ = pose.z
		ia.rotation = pose.rotation or 0
	end
	if parkingPlaceId ~= nil then
		ia.parkingPlaceId = parkingPlaceId
		ia.parkingPlaceSemantic = "homebase"
	end
	IAEquipmentPresence.State.reportStateChange(ia, s, "setDesiredHomebase")
	IAEquipmentPresence.State.applyVehicleHotspotForPresence(ia)
	return true
end

function IAEquipmentPresence.State.setDesiredSituationMain(ia, pose)
	local s = IAEquipmentPresence.State.ensure(ia)
	s.owner = "situation"
	s.mode = "visible"
	s.pose = pose
	s.attachment = nil
	s.parkingPlaceId = nil
	if pose ~= nil then
		ia.positionX = pose.x
		ia.positionY = pose.y
		ia.positionZ = pose.z
		ia.rotation = pose.rotation or 0
	end
	IAEquipmentPresence.State.reportStateChange(ia, s, "setDesiredSituationMain")
	IAEquipmentPresence.State.applyVehicleHotspotForPresence(ia)
end

function IAEquipmentPresence.State.setDesiredSituationAttachment(ia, role, parentUniqueId)
	local s = IAEquipmentPresence.State.ensure(ia)
	s.owner = "situation"
	s.mode = "visible"
	s.attachment = { role = role, parentUniqueId = parentUniqueId }
	s.parkingPlaceId = nil
	IAEquipmentPresence.State.reportStateChange(ia, s, "setDesiredSituationAttachment")
	IAEquipmentPresence.State.applyVehicleHotspotForPresence(ia)
end

local function findPlaceById(placeId)
	if placeId == nil or IANeighbours == nil or IANeighbours.places == nil then
		return nil
	end
	for _, place in ipairs(IANeighbours.places) do
		if place ~= nil and place.id ~= nil and tostring(place.id) == tostring(placeId) then
			return place
		end
	end
	return nil
end

--- Remember homebase return slot and pickup world pose when borrow starts (outbound XML persists these).
function IAEquipmentPresence.State.snapshotBorrowPlaces(ia)
	if ia == nil then
		return
	end
	if ia.borrowReturnParkingPlaceId == nil then
		if ia.parkingPlaceId ~= nil and (ia.parkingPlaceSemantic == nil or ia.parkingPlaceSemantic == "homebase") then
			ia.borrowReturnParkingPlaceId = ia.parkingPlaceId
			ia.borrowReturnParkingPlaceSemantic = ia.parkingPlaceSemantic or "homebase"
		elseif ia.presenceState ~= nil and ia.presenceState.owner == "homebase" and ia.presenceState.parkingPlaceId ~= nil then
			ia.borrowReturnParkingPlaceId = ia.presenceState.parkingPlaceId
			ia.borrowReturnParkingPlaceSemantic = "homebase"
		end
	end
	if ia.borrowPickupPositionX == nil and ia.vehicle ~= nil and ia.vehicle.rootNode ~= nil then
		local wx, wy, wz = getWorldTranslation(ia.vehicle.rootNode)
		ia.borrowPickupPositionX = wx
		ia.borrowPickupPositionY = wy
		ia.borrowPickupPositionZ = wz
		ia.borrowPickupRotation = getNodeYawFromForward(ia.vehicle.rootNode, ia.rotation)
	elseif ia.borrowPickupPositionX == nil and ia.positionX ~= nil and ia.positionZ ~= nil then
		ia.borrowPickupPositionX = ia.positionX
		ia.borrowPickupPositionY = ia.positionY
		ia.borrowPickupPositionZ = ia.positionZ
		ia.borrowPickupRotation = ia.rotation
	end
end

--- Restore the reserved homebase slot after borrow ends.
-- When the vehicle is already within the return radius of the parking slot (i.e. the
-- player just detached it in range, which is how borrow-equipment missions complete),
-- we keep the parking-place reservation but skip the physical teleport. Respawning on
-- the slot in that situation can drop the unit on top of the player. Far returns (e.g.
-- via console command) still teleport so the slot is actually re-populated.
function IAEquipmentPresence.State.restoreBorrowReturnHomebase(ia)
	if ia == nil or ia.borrowReturnParkingPlaceId == nil then
		return false
	end
	local place = findPlaceById(ia.borrowReturnParkingPlaceId)
	if place == nil then
		return false
	end
	local pose = nil
	if IANeighbours ~= nil and IANeighbours.gameLoopHelper ~= nil and IANeighbours.gameLoopHelper.homebaseParking ~= nil then
		local hb = IANeighbours.gameLoopHelper.homebaseParking
		if hb.buildPoseForVehicleAtPlace ~= nil then
			IAsafeCall("IAEquipmentPresence.buildVehiclePose", function()
				pose = hb:buildPoseForVehicleAtPlace(place, ia)
			end)
		end
	end
	if pose == nil then
		local y = place.y
		if y == nil and g_terrainNode ~= nil and place.x ~= nil and place.z ~= nil then
			y = getTerrainHeightAtWorldPos(g_terrainNode, place.x, 0, place.z) + 0.2
		end
		pose = { x = place.x, y = y or 0, z = place.z, rotation = place.rotation or 0 }
	end

	local poseForDesired = pose
	if ia.vehicle ~= nil and ia.vehicle.rootNode ~= nil and pose.x ~= nil and pose.z ~= nil then
		local wx, wy, wz = getWorldTranslation(ia.vehicle.rootNode)
		local dx = wx - pose.x
		local dz = wz - pose.z
		local thresholdM = (IAMissionBorrow ~= nil and IAMissionBorrow.RETURN_RADIUS_M) or 15
		if (dx * dx + dz * dz) <= (thresholdM * thresholdM) then
			poseForDesired = nil
			ia.positionX = wx
			ia.positionY = wy
			ia.positionZ = wz
			ia.rotation = getNodeYawFromForward(ia.vehicle.rootNode, ia.rotation)
		end
	end

	IAEquipmentPresence.State.setDesiredHomebase(ia, poseForDesired, place.id)
	ia.borrowReturnParkingPlaceSemantic = ia.borrowReturnParkingPlaceSemantic or "homebase"
	return true
end

--- Logical homebase/shed slot this fleet unit reserves (presence, borrow return, or ia parking fields).
function IAEquipmentPresence.State.getReservedParkingPlaceId(ia)
	if ia == nil then
		return nil
	end
	local s = ia.presenceState
	if s ~= nil and s.parkingPlaceId ~= nil then
		return s.parkingPlaceId
	end
	if ia.borrowReturnParkingPlaceId ~= nil then
		return ia.borrowReturnParkingPlaceId
	end
	if ia.parkingPlaceSemantic == "homebase" and ia.parkingPlaceId ~= nil then
		return ia.parkingPlaceId
	end
	return nil
end

function IAEquipmentPresence.State.setDesiredBorrowed(ia)
	IAEquipmentPresence.State.snapshotBorrowPlaces(ia)
	local s = IAEquipmentPresence.State.ensure(ia)
	s.owner = "borrowed"
	s.mode = "visible"
	s.pose = nil
	s.attachment = nil
	if ia.borrowReturnParkingPlaceId ~= nil then
		s.parkingPlaceId = ia.borrowReturnParkingPlaceId
		ia.parkingPlaceId = ia.borrowReturnParkingPlaceId
		ia.parkingPlaceSemantic = ia.borrowReturnParkingPlaceSemantic or "homebase"
	else
		s.parkingPlaceId = nil
	end
	ia.isBorrowedByPlayer = true
	IAEquipmentPresence.State.reportStateChange(ia, s, "setDesiredBorrowed")
	IAEquipmentPresence.State.applyVehicleHotspotForPresence(ia)
end

--- Borrow ended: restore homebase slot when reserved, else clear borrow desired state for fleet reconcile.
function IAEquipmentPresence.State.endBorrowed(ia)
	if ia == nil then
		IAprintDebug("IAEquipmentPresence.State.endBorrowed()", "[BORROW-CANCEL] ia=nil -> abort", nil, nil, nil)
		return
	end
	IAprintDebug("IAEquipmentPresence.State.endBorrowed()", string.format(
		"[BORROW-CANCEL] entry uid=%s isBorrowedByPlayer=%s presence.owner=%s borrowReturnPlaceId=%s",
		tostring(ia.uniqueId), tostring(ia.isBorrowedByPlayer),
		tostring(ia.presenceState ~= nil and ia.presenceState.owner),
		tostring(ia.borrowReturnParkingPlaceId)
	), ia.neighbour, ia, nil)
	ia.isBorrowedByPlayer = false
	ia._cachedReturnPose = nil
	if IAEquipmentPresence.State.restoreBorrowReturnHomebase(ia) then
		IAprintDebug("IAEquipmentPresence.State.endBorrowed()", string.format(
			"[BORROW-CANCEL] restoreBorrowReturnHomebase=true -> presence.owner=%s (setDesiredHomebase already triggered applyVehicleHotspotForPresence)",
			tostring(ia.presenceState ~= nil and ia.presenceState.owner)
		), ia.neighbour, ia, nil)
		return
	end
	local s = IAEquipmentPresence.State.ensure(ia)
	IAprintDebug("IAEquipmentPresence.State.endBorrowed()", string.format(
		"[BORROW-CANCEL] restoreBorrowReturnHomebase=false fallback path s.owner=%s",
		tostring(s.owner)
	), ia.neighbour, ia, nil)
	if s.owner == "borrowed" then
		s.owner = "none"
		s.mode = "visible"
		s.pose = nil
		s.attachment = nil
		s.parkingPlaceId = nil
		IAEquipmentPresence.State.reportStateChange(ia, s, "endBorrowed")
		IAEquipmentPresence.State.applyVehicleHotspotForPresence(ia)
	else
		IAprintDebug("IAEquipmentPresence.State.endBorrowed()", string.format(
			"[BORROW-CANCEL] s.owner=%s != 'borrowed' -> SKIPPED applyVehicleHotspotForPresence (engine map hotspot may persist if it was created)",
			tostring(s.owner)
		), ia.neighbour, ia, nil)
	end
end

--- Drop homebase desired state for a vehicle in the active situation convoy (header, combine, etc.).
-- Prevents spawnNonSituationVehiclesToHomebase reconcile from teleporting to shed before loadStep attach/field pose.
function IAEquipmentPresence.State.stripHomebaseDesiredForSituationMember(ia)
	if ia == nil then
		return
	end
	local s = ia.presenceState
	if s == nil or s.owner ~= "homebase" then
		return
	end
	s.owner = "none"
	s.mode = "visible"
	s.pose = nil
	s.attachment = nil
	s.parkingPlaceId = nil
	IAEquipmentPresence.State.applyVehicleHotspotForPresence(ia)
end

--- True if this fleet vehicle's desired presence reserves a logical place id (homebase slot, etc.).
-- @param IANeighbourVehicle ia
-- @param string|number placeId
-- @param string|nil excludeUniqueId vehicle being assigned (do not count as blocker)
function IAEquipmentPresence.State.vehiclePresenceBlocksPlaceId(ia, placeId, excludeUniqueId)
	if ia == nil or placeId == nil then
		return false
	end
	if excludeUniqueId ~= nil and ia.uniqueId ~= nil and tostring(ia.uniqueId) == tostring(excludeUniqueId) then
		return false
	end
	local reservedId = IAEquipmentPresence.State.getReservedParkingPlaceId(ia)
	if reservedId == nil or tostring(reservedId) ~= tostring(placeId) then
		return false
	end
	if ia.isBorrowedByPlayer == true then
		return true
	end
	local s = ia.presenceState
	if s ~= nil and s.mode == "visible" then
		return true
	end
	if ia.parkingPlaceSemantic == "homebase" then
		if s == nil or s.mode ~= "hidden" then
			return true
		end
	end
	return false
end

--- Any mod fleet vehicle has visible desired presence bound to placeId (used by IANeighbours:isPlaceBlocked).
-- @param string|number placeId
-- @param string|nil excludeUniqueId
-- @return boolean blocked
function IAEquipmentPresence.State.isPlaceBlockedByFleetPresenceState(placeId, excludeUniqueId)
	if placeId == nil or IANeighbours == nil or IANeighbours.neighbours == nil then
		return false
	end
	for _, neighbour in pairs(IANeighbours.neighbours) do
		if neighbour ~= nil and neighbour.vehicles ~= nil then
			for _, ia in pairs(neighbour.vehicles) do
				if IAEquipmentPresence.State.vehiclePresenceBlocksPlaceId(ia, placeId, excludeUniqueId) then
					return true
				end
			end
		end
	end
	return false
end

function IAEquipmentPresence.State.syncBorrowedFlag(ia)
	if ia.isBorrowedByPlayer == true then
		IAEquipmentPresence.State.setDesiredBorrowed(ia)
	end
end

--- @param IASituation|nil sit
-- @return string|nil
function IAEquipmentPresence.State.resolveSituationId(sit)
	if sit == nil then
		return nil
	end
	local sid = sit.id
	if sid == nil and sit.config ~= nil then
		sid = sit.config.id
	end
	return sid ~= nil and tostring(sid) or nil
end

function IAEquipmentPresence.State.isSkippedByReconcile(ia)
	if ia == nil then
		return true
	end
	-- Debug: unit under manual iaSpawnStep control.
	if ia._debugManualStep == true then
		return true
	end
	if ia.isBorrowedByPlayer == true then
		return true
	end
	local s = ia.presenceState
	if s ~= nil and s.owner == "borrowed" then
		return true
	end
	-- Restored / in-progress fieldwork convoy: policy set in IASituation init; no fleet reconcile until preserve ends.
	local sit = ia.neighbour ~= nil and ia.neighbour.activeSituation or nil
	if ia.activeSituationId ~= nil and sit ~= nil then
		local sid = IAEquipmentPresence.State.resolveSituationId(sit)
		if sid ~= nil and tostring(ia.activeSituationId) == sid then
			if type(sit.shouldPreserveSavedFieldworkPresence) == "function" and sit:shouldPreserveSavedFieldworkPresence() then
				return true
			end
			-- Restored drive situations: skip fleet reconcile (mirrors fieldwork preserve).
			-- Drive vehicles are already at their savegame position; the fleet reconcile
			-- must not hide or teleport them before _driveStepSpawning takes over.
			if sit.isRestored == true and sit.config ~= nil and sit.config.type == "ia_drive" then
				return true
			end
		end
	end
	return false
end

function IAEquipmentPresence.State.buildPoseFromIA(ia)
	if ia == nil or ia.positionX == nil or ia.positionZ == nil then
		return nil
	end
	if ia.positionX == 0 and ia.positionZ == 0 then
		return nil
	end
	local y = ia.positionY
	if y == nil and g_terrainNode ~= nil then
		y = getTerrainHeightAtWorldPos(g_terrainNode, ia.positionX, 0, ia.positionZ) + 0.2
	end
	return {
		x = ia.positionX,
		y = y or 0,
		z = ia.positionZ,
		rotation = ia.rotation or 0
	}
end

-- ---------------------------------------------------------------------------
-- Layer 2 — Reconciliation
-- ---------------------------------------------------------------------------

IAEquipmentPresence.Reconcile = {}

local function roundXZ(v)
	if v == nil then
		return nil
	end
	return MathUtil.round(v, 0)
end

local function vehicleHasAttachedImplements(gv)
	if gv == nil or type(gv.getAttachedImplements) ~= "function" then
		return false
	end
	local ok, attached = IAsafeCall("IAEquipmentPresence.getAttachedImplements", function()
		return gv:getAttachedImplements()
	end)
	if not ok or attached == nil then
		return false
	end
	for _ in pairs(attached) do
		return true
	end
	return false
end

function IAEquipmentPresence.Reconcile.readActual(ia)
	local actual = {
		visible = ia.vehicleIsVisible == true,
		poseXZMatch = true,
		poseYMatch = true,
		attachedToParentUniqueId = nil,
		hasParentAttacher = false,
		attachmentRole = nil,
		aiActive = false,
		hasAttachedImplements = false
	}
	local gv = ia.vehicle
	if gv == nil then
		actual.missing = true
		return actual
	end
	actual.missing = false
	actual.hasAttachedImplements = vehicleHasAttachedImplements(gv)
	if type(gv.getIsAIActive) == "function" then
		actual.aiActive = gv:getIsAIActive()
	end
	if gv.rootNode ~= nil then
		local wx, wy, wz = getWorldTranslation(gv.rootNode)
		ia.realPositionX = wx
		ia.realPositionY = wy
		ia.realPositionZ = wz
	end
	local desired = ia.presenceState
	if desired ~= nil and desired.mode == "visible" and desired.pose ~= nil then
		local tx = roundXZ(desired.pose.x)
		local tz = roundXZ(desired.pose.z)
		local rx = roundXZ(ia.realPositionX)
		local rz = roundXZ(ia.realPositionZ)
		actual.poseXZMatch = (tx == rx and tz == rz)
		local desiredY = tonumber(desired.pose.y)
		actual.poseYMatch = desiredY ~= nil and ia.realPositionY ~= nil
			and math.abs(desiredY - ia.realPositionY) <= 1
	end
	if type(gv.getAttacherVehicle) == "function" then
		local ok, att = IAsafeCall("IAEquipmentPresence.getAttacherVehicle", function()
			return gv:getAttacherVehicle()
		end)
		-- Regular attacher joint parent (e.g. header/trailer hitched to a combine), independent of
		-- whether the parent belongs to this neighbour. A DynamicMountAttacher-mounted implement
		-- (parked header on its trailer) has no attacher vehicle, so this stays false for it.
		actual.hasParentAttacher = (ok and att ~= nil)
		if ok and att ~= nil and att.uniqueId ~= nil and ia.neighbour ~= nil and ia.neighbour.vehicles ~= nil then
			for _, other in pairs(ia.neighbour.vehicles) do
				if other ~= nil and other.vehicle == att then
					actual.attachedToParentUniqueId = other.uniqueId ~= nil and tostring(other.uniqueId) or nil
					break
				end
			end
		end
	end
	return actual
end

--- True when this vehicle is part of a designated header-trailer pair that the
-- engine's DynamicMountAttacher will mount. Any physics manipulation (detach,
-- teleport, hide) on either side causes a race with onUpdateTick on save reload.
local function isHeaderTrailerPairMember(ia)
	if ia == nil or ia.neighbour == nil or ia.neighbour.vehicles == nil then
		return false
	end
	if ia.headerTrailerExternalId ~= nil and tostring(ia.headerTrailerExternalId) ~= "" then
		return true
	end
	if ia.externalId ~= nil then
		local thisExtId = tostring(ia.externalId)
		for _, v in pairs(ia.neighbour.vehicles) do
			if v ~= nil and v.headerTrailerExternalId ~= nil and tostring(v.headerTrailerExternalId) ~= ""
				and tostring(v.headerTrailerExternalId) == thisExtId then
				return true
			end
		end
	end
	return false
end

function IAEquipmentPresence.State.isDynamicMountPairMember(ia)
	return isHeaderTrailerPairMember(ia)
end

--- Game time (ms) a never-parked header/trailer pair stays in physics after vehicle load.
--- DynamicMountAttacher rebuilds the saved joint in its first update ticks; removing either
--- actor from physics earlier makes JointConstructor.setActors fail (FD250/HDHT52).
IAEquipmentPresence.LOAD_HIDE_DELAY_MS = 10000

--- Grace (ms) granted when a hide had to be postponed because a live dynamic-mount link could not
--- be released. The retry releases the link again before removing the vehicle from physics.
IAEquipmentPresence.DYNAMIC_MOUNT_HIDE_DEFER_MS = 2000

--- Upper bound of that deferral; afterwards the hide runs anyway so no vehicle can stay visible.
IAEquipmentPresence.DYNAMIC_MOUNT_HIDE_MAX_DEFERS = 3

function IAEquipmentPresence.State.isNeverParkedDynamicMountPairMember(ia)
	return isHeaderTrailerPairMember(ia)
		and IAHomebaseParking ~= nil
		and type(IAHomebaseParking.isNeverParkedAtHomebaseVehicle) == "function"
		and IAHomebaseParking.isNeverParkedAtHomebaseVehicle(ia) == true
end

--- Postpone a hide whose dynamic-mount link survived IAHelper_releaseDynamicMountLinks. Bounded:
--- after DYNAMIC_MOUNT_HIDE_MAX_DEFERS the hide proceeds so a vehicle can never stay visible.
--- @param table ia IANeighbourVehicle
--- @return boolean true when the hide was postponed and must be retried
function IAEquipmentPresence.State.deferHideForDynamicMountLink(ia)
	if ia == nil then
		return false
	end
	local defers = (ia._dynamicMountHideDefers or 0) + 1
	if defers > IAEquipmentPresence.DYNAMIC_MOUNT_HIDE_MAX_DEFERS then
		ia._dynamicMountHideDefers = nil
		IAprintConsole("IAEquipmentPresence.State.deferHideForDynamicMountLink()",
			"dynamic mount link still active after " .. tostring(IAEquipmentPresence.DYNAMIC_MOUNT_HIDE_MAX_DEFERS)
				.. " deferral(s); hiding " .. tostring(ia.vehicleName or ia.name or ia.xmlFilename) .. " anyway")
		return false
	end
	ia._dynamicMountHideDefers = defers
	ia._deferredLoadHideMs = IAEquipmentPresence.DYNAMIC_MOUNT_HIDE_DEFER_MS
	if ia.neighbour ~= nil then
		ia.neighbour._deferredLoadHidePending = true
	end
	IAprintDebug("IAEquipmentPresence.State.deferHideForDynamicMountLink()",
		"Hide deferred (attempt " .. tostring(defers) .. ") until the dynamic mount link is released",
		ia.neighbour, ia, nil)
	return true
end

--- Mark a never-parked pair member hidden, but keep it in physics for the load grace.
function IAEquipmentPresence.State.deferLoadHide(ia)
	if ia == nil then
		return
	end
	IAEquipmentPresence.State.setDesiredHidden(ia)
	ia._deferredLoadHideMs = IAEquipmentPresence.LOAD_HIDE_DELAY_MS
	if ia.neighbour ~= nil then
		ia.neighbour._deferredLoadHidePending = true
	end
end

local function findDynamicMountPartner(ia)
	local vehicles = ia ~= nil and ia.neighbour ~= nil and ia.neighbour.vehicles or nil
	if vehicles == nil then
		return nil
	end
	local trailerExtId = ia.headerTrailerExternalId ~= nil and tostring(ia.headerTrailerExternalId) or ""
	local ownExtId = ia.externalId ~= nil and tostring(ia.externalId) or ""
	for _, v in pairs(vehicles) do
		if v ~= nil and v ~= ia then
			if trailerExtId ~= "" and v.externalId ~= nil and tostring(v.externalId) == trailerExtId then
				return v
			end
			if ownExtId ~= "" and v.headerTrailerExternalId ~= nil
				and tostring(v.headerTrailerExternalId) == ownExtId then
				return v
			end
		end
	end
	return nil
end

--- Only the parked (stacked) pair at homebase is protected from hide/detach. While a header is in
--- a situation, hitched to a regular attacher, or explicitly released by a quest return, normal
--- presence operations apply.
local function isProtectedParkedHeaderTrailerPair(ia, actual)
	if ia == nil or (ia.activeSituationId ~= nil and tostring(ia.activeSituationId) ~= "") then
		return false
	end
	if ia._questReturnPhysicsSafe == true then
		return false
	end
	local ps = ia.presenceState
	if ps == nil or ps.owner ~= "homebase" then
		return false
	end
	return isHeaderTrailerPairMember(ia) and actual ~= nil and actual.hasParentAttacher ~= true
end

function IAEquipmentPresence.Reconcile.compareDesiredVsActual(ia)
	local ops = {}
	local desired = ia.presenceState or IAEquipmentPresence.State.newDefault()
	local actual = IAEquipmentPresence.Reconcile.readActual(ia)
	-- Never hide, detach, teleport, or re-attach while the engine AI worker is active (save reload / mid-fieldwork).
	if actual.aiActive then
		IAprintDebug("IAEquipmentPresence.Reconcile.compareDesiredVsActual()", "Skipping ops (AI active)", ia.neighbour, ia, nil)
		return ops
	end
	IAprintDebug("IAEquipmentPresence.Reconcile.compareDesiredVsActual()", "Desired mode: "..tostring(desired.mode), ia.neighbour, ia, nil)
	IAprintDebug("IAEquipmentPresence.Reconcile.compareDesiredVsActual()", "Desired owner: "..tostring(desired.owner), ia.neighbour, ia, nil)
	IAprintDebug("IAEquipmentPresence.Reconcile.compareDesiredVsActual()", "Desired parkingPlaceId: "..tostring(desired.parkingPlaceId), ia.neighbour, ia, nil)
	IAprintDebug("IAEquipmentPresence.Reconcile.compareDesiredVsActual()", "Reserved parkingPlaceId: "..tostring(IAEquipmentPresence.State.getReservedParkingPlaceId(ia)), ia.neighbour, ia, nil)
	if ia.isBorrowedByPlayer == true then
		IAprintDebug("IAEquipmentPresence.Reconcile.compareDesiredVsActual()", "Borrowed (return placeId: "..tostring(ia.borrowReturnParkingPlaceId)..")", ia.neighbour, ia, nil)
	end
	IAprintDebug("IAEquipmentPresence.Reconcile.compareDesiredVsActual()", "Actual visible: "..tostring(actual.visible), ia.neighbour, ia, nil)
	IAprintDebug("IAEquipmentPresence.Reconcile.compareDesiredVsActual()", "Actual attached to parent unique id: "..tostring(actual.attachedToParentUniqueId), ia.neighbour, ia, nil)
	IAprintDebug("IAEquipmentPresence.Reconcile.compareDesiredVsActual()", "Actual ai active: "..tostring(actual.aiActive), ia.neighbour, ia, nil)
	IAprintDebug("IAEquipmentPresence.Reconcile.compareDesiredVsActual()", "Actual has attached implements: "..tostring(actual.hasAttachedImplements), ia.neighbour, ia, nil)
	IAprintDebug("IAEquipmentPresence.Reconcile.compareDesiredVsActual()", "Attachment not nil: "..tostring(desired.attachment ~= nil), ia.neighbour, ia, nil)

	-- A parked header/trailer pair is not hidden or detached: that would race with the
	-- engine's DynamicMountAttacher:onUpdateTick on save reload.
	local skipPhysicsOps = isProtectedParkedHeaderTrailerPair(ia, actual)

	if desired.mode == "hidden" then
		if skipPhysicsOps or ia._deferredLoadHideMs ~= nil then
			-- Don't hide; leave the pair in physics (parked pair, or load grace still running)
			return ops
		end
		if actual.visible then
			table.insert(ops, "hide")
		end
		if actual.attachedToParentUniqueId ~= nil then
			table.insert(ops, "detachFromAttacher")
		end
		return ops
	end

	if desired.mode ~= "visible" then
		return ops
	end

	if desired.owner == "homebase" and desired.mode == "visible" then
		local vtype = (ia.type ~= nil) and string.lower(tostring(ia.type)) or ""
		if vtype == "car" and actual.hasAttachedImplements then
			table.insert(ops, "detachAllImplements")
		end
	end

	if desired.attachment ~= nil then
		IAprintDebug("IAEquipmentPresence.Reconcile.compareDesiredVsActual()",
			"Desired attachment: "..tostring(desired.attachment.role).." "..tostring(desired.attachment.parentUniqueId), ia.neighbour, ia, nil)
		IAprintDebug("IAEquipmentPresence.Reconcile.compareDesiredVsActual()", "Actual attached to parent unique id: "..tostring(actual.attachedToParentUniqueId), ia.neighbour, ia, nil)
		local parentId = tostring(desired.attachment.parentUniqueId)
		local role = desired.attachment.role
		local actualParentId = actual.attachedToParentUniqueId ~= nil and tostring(actual.attachedToParentUniqueId) or nil
		local needsAttach = (actualParentId ~= parentId)
		if not actual.visible then
			table.insert(ops, "show")
		end
		if needsAttach then
			if actualParentId ~= nil then
				IAprintDebug("IAEquipmentPresence.Reconcile.compareDesiredVsActual()", "Detaching from attacher: "..tostring(actualParentId), ia.neighbour, ia, nil)
				table.insert(ops, "detachFromAttacher")
			end
			IAprintDebug("IAEquipmentPresence.Reconcile.compareDesiredVsActual()", "Attaching to parent: "..tostring(role).." "..tostring(parentId), ia.neighbour, ia, nil)
			table.insert(ops, "attach:" .. tostring(role) .. ":" .. tostring(parentId))
		end
		return ops
	end

	if actual.attachedToParentUniqueId ~= nil and not skipPhysicsOps then
		table.insert(ops, "detachFromAttacher")
	end

	if desired.pose ~= nil then
		local poseMismatch = not actual.poseXZMatch
		-- Dynamic-mount members returned by a quest may share the same XZ parking
		-- coordinate while still being physically stacked at the wrong height.
		-- Verify Y for this explicit safe-return path so a logical pair operation
		-- cannot stand in for restoring the actual member pose.
		if ia._questReturnPhysicsSafe == true and isHeaderTrailerPairMember(ia) then
			poseMismatch = poseMismatch or not actual.poseYMatch
		end
		if poseMismatch or not actual.visible then
			table.insert(ops, "prepareForTeleport")
			table.insert(ops, "teleport")
			table.insert(ops, "show")
		elseif not actual.visible then
			table.insert(ops, "show")
		end
	else
		if not actual.visible and not skipPhysicsOps then
			table.insert(ops, "show")
		end
	end

	return ops
end

function IAEquipmentPresence.Reconcile.getParentIA(neighbour, parentUniqueId)
	if neighbour == nil or parentUniqueId == nil or neighbour.vehicles == nil then
		return nil
	end
	for _, ia in pairs(neighbour.vehicles) do
		if ia ~= nil and ia.uniqueId ~= nil and tostring(ia.uniqueId) == tostring(parentUniqueId) then
			return ia
		end
	end
	return nil
end

--- Consecutive failed mechanical passes after which a hard failure reaches the release log once.
local MECHANICAL_FAILURE_ESCALATE_COUNT = 3
--- Seconds a mechanical failure must persist before it reaches the release log once (the path for a
--- unit that is not in physics yet: its retry is still pending, so only time proves it stuck).
local MECHANICAL_FAILURE_ESCALATE_SEC = 60

local function reconcileWallClockSec()
	if IANeighbours ~= nil then
		return tonumber(IANeighbours._wallClockSec) or 0
	end
	return 0
end

--- Attachment side ("front"/"back", else "generic") a failed pass belongs to, so the one console line
--- of a stuck attach is scoped to the vehicle AND the slot that keeps failing (R38 C6).
local function mechanicalFailureSide(failures)
	for _, failure in ipairs(failures or {}) do
		local role = tostring(failure):match("attach:(%a+):")
		if role ~= nil then
			return role
		end
	end
	return "generic"
end

--- Actionable reason for a failed pass: a unit the engine has not put into physics yet is retried by
--- the next pass, which must read differently from a genuinely failing mechanical operation.
--- @return string reason, boolean retryPending
local function mechanicalFailureReason(ia, detail)
	local vehicle = ia ~= nil and ia.vehicle or nil
	if vehicle == nil then
		return "unit is not loaded yet (retry pending): " .. tostring(detail), true
	end
	if type(IAHelper_isVehicleInPhysics) == "function" then
		local ok, inPhysics = IAsafeCall("IAEquipmentPresence.mechanicalFailureReason",
			IAHelper_isVehicleInPhysics, vehicle)
		if ok and inPhysics ~= true then
			return "unit is not in physics yet (retry pending): " .. tostring(detail), true
		end
	end
	return tostring(detail), false
end

--- Clear the failure latches once the desired presence was applied.
local function clearMechanicalFailure(ia)
	if ia ~= nil and ia._mechanicalFailures ~= nil then
		ia._mechanicalFailures = nil
	end
end

--- Report a failed mechanical pass. A bounded retry is routine and stays in the debug log; the
--- console line is written at most ONCE per vehicle+side until the operation succeeds, either after
--- the consecutive-failure budget or once the failure has persisted for the escalate window (R38 C6).
local function reportMechanicalFailure(ia, detail, failures)
	local side = mechanicalFailureSide(failures)
	local reason, retryPending = mechanicalFailureReason(ia, detail)
	IAprintDebug("IAEquipmentPresence.Reconcile.executeDiff()",
		"Mechanical reconcile failed (" .. side .. "): " .. reason,
		ia ~= nil and ia.neighbour or nil, ia, nil)
	if ia == nil then
		return
	end
	local nowSec = reconcileWallClockSec()
	local states = ia._mechanicalFailures
	if states == nil then
		states = {}
		ia._mechanicalFailures = states
	end
	local state = states[side]
	if state == nil then
		state = { count = 0, sinceSec = nowSec, escalateLogged = false }
		states[side] = state
	end
	state.count = state.count + 1
	state.detail = detail
	if state.escalateLogged == true then
		return
	end
	local elapsedSec = nowSec - (state.sinceSec or nowSec)
	if elapsedSec < MECHANICAL_FAILURE_ESCALATE_SEC
		and (retryPending == true or state.count < MECHANICAL_FAILURE_ESCALATE_COUNT) then
		return
	end
	state.escalateLogged = true
	IAprintConsole("IAEquipmentPresence.Reconcile.executeDiff",
		string.format("Mechanical reconcile for vehicle %s (%s) keeps failing after %d passes over %ds: %s",
			tostring(ia.uniqueId or ia.vehicleName or ia.xmlFilename or "?"),
			tostring(side), state.count, math.floor(elapsedSec), reason))
end

function IAEquipmentPresence.Reconcile.executeDiff(ia, ops)
	if ops == nil or #ops == 0 then
		clearMechanicalFailure(ia)
		return true, nil
	end
	local neighbour = ia.neighbour
	local opSet = {}
	local failures = {}
	for _, op in ipairs(ops) do
		opSet[op] = true
	end
	IAprintDebug("IAEquipmentPresence.Reconcile.executeDiff()", "Planned operations: "..table.concat(ops, ","), neighbour, ia, nil)
	local function invoke(op, fn)
		local ok, result, detail = IAsafeCall("IAEquipmentPresence.reconcileOperation", fn)
		if not ok then
			failures[#failures + 1] = tostring(op) .. " threw: " .. tostring(result)
		elseif result == false then
			failures[#failures + 1] = tostring(op) .. " failed: " .. tostring(detail or "mechanical operation returned false")
		end
	end
	local function runOp(op, ignoreEarlierFailures)
		if not opSet[op] then
			return
		end
		if #failures > 0 and ignoreEarlierFailures ~= true then
			IAprintDebug("IAEquipmentPresence.Reconcile.executeDiff()",
				"Skipping operation "..tostring(op).." because an earlier operation failed", neighbour, ia, nil)
			return
		end
		if op ~= nil and ia ~= nil and ia.vehicle ~= nil and neighbour ~= nil then
			IAprintDebug("IAEquipmentPresence.Reconcile.executeDiff()", "Executing operation: "..tostring(op), neighbour, ia, nil)
		end
		if op == "detachAllImplements" then
			invoke(op, function() return ia:mech_detachAllImplements() end)
		elseif op == "detachFromAttacher" then
			invoke(op, function() return ia:mech_detachFromAttacher() end)
		elseif op == "hide" then
			invoke(op, function() return ia:mech_hide() end)
		elseif op == "prepareForTeleport" then
			invoke(op, function() return ia:mech_prepareForTeleport() end)
		elseif op == "teleport" then
			local pose = ia.presenceState ~= nil and ia.presenceState.pose or nil
			if pose ~= nil then
				invoke(op, function() return ia:mech_teleportToPose(pose) end)
			else
				failures[#failures + 1] = "teleport failed: desired pose is unavailable"
			end
		elseif op == "show" then
			invoke(op, function() return ia:mech_show() end)
		end
	end
	runOp("detachAllImplements")
	runOp("detachFromAttacher")
	runOp("hide")
	runOp("prepareForTeleport")
	runOp("teleport")
	-- Visibility is independent of the attach: show BEFORE attaching so a hidden attachment is back
	-- in the world (and in physics) when alignAndAttach runs, and never drop the show because an
	-- attach failed - that left implements invisible at the hide spot while the situation started.
	runOp("show", true)
	for op, _ in pairs(opSet) do
		if #failures > 0 then
			break
		end
		if type(op) == "string" and op:sub(1, 7) == "attach:" then
			local role, parentId = op:match("^attach:(%w+):(.+)$")
			local parentIa = IAEquipmentPresence.Reconcile.getParentIA(neighbour, parentId)
			if parentIa ~= nil then
				if role == "front" then
					invoke(op, function() return ia:mech_attachFront(parentIa) end)
				else
					invoke(op, function() return ia:mech_attachBack(parentIa) end)
				end
			else
				failures[#failures + 1] = tostring(op) .. " failed: parent vehicle was not found"
			end
		end
	end
	if #failures > 0 then
		local detail = table.concat(failures, "; ")
		reportMechanicalFailure(ia, detail, failures)
		return false, detail
	end
	clearMechanicalFailure(ia)
	return true, nil
end

function IAEquipmentPresence.Reconcile.driftSweep(ia)
	if IAEquipmentPresence.State.isSkippedByReconcile(ia) then
		return
	end
	local gv = ia.vehicle
	if gv == nil then
		return
	end
	if type(gv.getIsAIActive) == "function" and gv:getIsAIActive() then
		return
	end
	local desired = ia.presenceState or IAEquipmentPresence.State.newDefault()
	if desired.mode == "hidden" and ia.vehicleIsVisible == true then
		IAsafeCall("IAEquipmentPresence.hideVehicle", function() ia:mech_hide() end)
	end
end

function IAEquipmentPresence.Reconcile.reconcileVehicle(ia)
	IAprintDebug("IAEquipmentPresence.Reconcile.reconcileVehicle()", "Reconciling vehicle: "..tostring(ia.vehicleName or ia.name or ia.xmlFilename), ia.neighbour, ia, nil)
	if IAEquipmentPresence.State.isSkippedByReconcile(ia) then
		IAprintDebug("IAEquipmentPresence.Reconcile.reconcileVehicle()", "Skipping vehicle: "..tostring(ia.vehicleName or ia.name or ia.xmlFilename), ia.neighbour, ia, nil)
		return true, "skipped by reconcile policy"
	end
	local actualPre = IAEquipmentPresence.Reconcile.readActual(ia)
	if actualPre.aiActive then
		IAprintDebug("IAEquipmentPresence.Reconcile.reconcileVehicle()", "Skipping vehicle (AI active): "..tostring(ia.vehicleName or ia.name or ia.xmlFilename), ia.neighbour, ia, nil)
		return true, "skipped because AI is active"
	end
	if ia.vehicle == nil and ia.fullLoaded == true then
		IAprintDebug("IAEquipmentPresence.Reconcile.reconcileVehicle()", "Vehicle not loaded: "..tostring(ia.vehicleName or ia.name or ia.xmlFilename), ia.neighbour, ia, nil)
		return true, "vehicle is not loaded"
	end
	IAprintDebug("IAEquipmentPresence.Reconcile.reconcileVehicle()", "Comparing desired vs actual: "..tostring(ia.vehicleName or ia.name or ia.xmlFilename), ia.neighbour, ia, nil)
	local ops = IAEquipmentPresence.Reconcile.compareDesiredVsActual(ia)
	local okDiff, diffError = IAEquipmentPresence.Reconcile.executeDiff(ia, ops)
	if not okDiff then
		return false, diffError
	end
	IAEquipmentPresence.Reconcile.driftSweep(ia)
	return true, nil
end

----- Drift cleanup threshold (meters): actual root vs. desired pose XZ distance above
---- which the periodic sweep considers a homebase-desired vehicle drifted and triggers
---- a fleet reconcile.
--IAEquipmentPresence.Reconcile.DRIFT_CLEANUP_THRESHOLD_M = 15.0
--
----- Homebase desired pose vs. assigned place threshold (meters): above this,
---- the desired "homebase" pose likely came from a saved fieldwork world pose.
--IAEquipmentPresence.Reconcile.HOMEBASE_PLACE_POSE_THRESHOLD_M = 30.0
--
----- True when this vehicle is currently "in use" and must be left alone by the
---- periodic homebase drift cleanup (borrowed, member of the neighbour's active
---- situation, AI driving, or player driving).
---- @param IANeighbourVehicle ia
---- @param string|number|nil activeSituationId neighbour's current active situation id
--function IAEquipmentPresence.Reconcile.isInActiveUseForCleanup(ia, activeSituationId)
--	if ia == nil then
--		return true
--	end
--	if ia.isBorrowedByPlayer == true then
--		return true
--	end
--	if ia.activeSituationId ~= nil and activeSituationId ~= nil
--		and tostring(ia.activeSituationId) == tostring(activeSituationId) then
--		return true
--	end
--	local gv = ia.vehicle
--	if gv == nil then
--		-- No game vehicle yet (not fully loaded) — nothing to clean, leave alone.
--		return true
--	end
--	if type(gv.getIsAIActive) == "function" then
--		local ok, ai = protectedCall(function() return gv:getIsAIActive() end)
--		if ok and ai then
--			return true
--		end
--	end
--	if g_localPlayer ~= nil and g_localPlayer.getCurrentVehicle ~= nil then
--		local ok, cv = protectedCall(function() return g_localPlayer:getCurrentVehicle() end)
--		if ok and cv ~= nil and cv == gv then
--			return true
--		end
--	end
--	return false
--end
--
----- Squared XZ distance between actual root translation and desired presence pose.
---- Returns nil when there is no game vehicle, no desired pose, or pose is incomplete.
--local function actualVsDesiredPoseXZDistSq(ia)
--	if ia == nil or ia.vehicle == nil or ia.vehicle.rootNode == nil then
--		return nil
--	end
--	local ps = ia.presenceState
--	if ps == nil or ps.pose == nil or ps.pose.x == nil or ps.pose.z == nil then
--		return nil
--	end
--	local okPos, wx, _, wz = protectedCall(function()
--		return getWorldTranslation(ia.vehicle.rootNode)
--	end)
--	if not okPos or wx == nil or wz == nil then
--		return nil
--	end
--	local dx = wx - ps.pose.x
--	local dz = wz - ps.pose.z
--	return dx * dx + dz * dz
--end
--
----- True when a desired homebase pose is internally inconsistent before checking
---- the actual vehicle location (e.g. save reload restored a field pose as homebase).
--local function homebaseDesiredPoseLooksInvalid(ia)
--	local ps = ia ~= nil and ia.presenceState or nil
--	if ps == nil or ps.owner ~= "homebase" or ps.mode ~= "visible" or ps.pose == nil then
--		return false, nil
--	end
--	if ps.parkingPlaceId == nil then
--		return true, "missing homebase parkingPlaceId"
--	end
--	local place = findPlaceById(ps.parkingPlaceId)
--	if place == nil or place.x == nil or place.z == nil then
--		return true, "unknown homebase parkingPlaceId"
--	end
--	if ps.pose.x == nil or ps.pose.z == nil then
--		return true, "incomplete homebase pose"
--	end
--	local dx = ps.pose.x - place.x
--	local dz = ps.pose.z - place.z
--	local d2 = dx * dx + dz * dz
--	local threshold = IAEquipmentPresence.Reconcile.HOMEBASE_PLACE_POSE_THRESHOLD_M
--	if d2 > threshold * threshold then
--		return true, string.format("homebase pose %.1fm from place", math.sqrt(d2))
--	end
--	return false, nil
--end
--
----- Clear an activeSituationId left over from a torn-down situation so the next
---- homebase assign treats this vehicle as off-duty.
--local function clearStaleActiveSituationIdOnIA(neighbour, ia)
--	if ia == nil or ia.activeSituationId == nil then
--		return false
--	end
--	local activeId = neighbour ~= nil and neighbour.activeSituationId or nil
--	if activeId ~= nil and tostring(ia.activeSituationId) == tostring(activeId) then
--		return false
--	end
--	ia.activeSituationId = nil
--	ia.situation = nil
--	return true
--end
--
----- Build a minimal "scenario" table for spawnNonSituationVehiclesToHomebase from
---- the neighbour's current active situation (so its convoy is excluded from the
---- homebase assign). Returns an empty table when there is no active situation.
--local function buildSituationScenarioForCleanup(neighbour)
--	local sit = neighbour ~= nil and neighbour.activeSituation or nil
--	if sit == nil then
--		return {}
--	end
--	return {
--		id = sit.id,
--		vehicle = sit.vehicle,
--		attachmentBack = sit.attachmentBack,
--		attachmentFront = sit.attachmentFront,
--		place = sit.place,
--		config = sit.config
--	}
--end
--
----- Periodic repair sweep: ensure off-duty fleet vehicles are physically at their
---- desired homebase pose. Repairs the case where a reconcile pass was pre-empted
---- (e.g. large-timeScale day-skip completes fieldwork while
---- IANeighbour:handleActiveSituation is suspended, so isExpired/delete + reconcile
---- never fire; the next spawn-to-homebase sets desired = homebase/visible but the
---- mechanics teleport silently fails or the chain is mid-teardown). Symptom: vehicle
---- presence debug shows "homebase/visible" while an attachment sits on a field with
---- collision.
----
---- Triggers a full neighbour fleet re-assign + reconcile when any off-duty unit:
----   1) is missing a valid homebase desired pose (orphan/stale save pose), or
----   2) has homebase desired pose with actual XZ drift > DRIFT_CLEANUP_THRESHOLD_M.
----
---- Excludes in-use vehicles (borrow, active-situation convoy, AI driving, player
---- driving) so we never disturb anything the player or AI is relying on.
--function IAEquipmentPresence.Reconcile.cleanupDriftedNeighbourFleet(neighbour)
--	if neighbour == nil or neighbour.vehicles == nil then
--		return false
--	end
--	local activeSituationId = neighbour.activeSituationId
--	local needsReconcile = false
--	local thresholdSq = IAEquipmentPresence.Reconcile.DRIFT_CLEANUP_THRESHOLD_M
--		* IAEquipmentPresence.Reconcile.DRIFT_CLEANUP_THRESHOLD_M
--	for _, ia in pairs(neighbour.vehicles) do
--		if ia ~= nil and not IAEquipmentPresence.Reconcile.isInActiveUseForCleanup(ia, activeSituationId) then
--			-- Drop stale activeSituationId so this vehicle counts as off-duty for the
--			-- subsequent homebase assign (otherwise assign keeps treating it as in-situation).
--			clearStaleActiveSituationIdOnIA(neighbour, ia)
--
--			local ps = ia.presenceState
--			local hasHomebaseDesired = (ps ~= nil and ps.owner == "homebase"
--				and ps.mode == "visible" and ps.pose ~= nil and ps.parkingPlaceId ~= nil)
--			if not hasHomebaseDesired then
--				needsReconcile = true
--			else
--				local invalidDesired, invalidReason = homebaseDesiredPoseLooksInvalid(ia)
--				if invalidDesired then
--					needsReconcile = true
--					if IANeighbours ~= nil and IANeighbours.debug then
--						IAprintDebug("IAEquipmentPresence.Reconcile.reconcileVehicle", string.format(
--							"--- IAEquipmentPresence.Reconcile.cleanupDriftedNeighbourFleet() - invalid homebase desired"
--							.. " neighbour=%s uid=%s name=%s reason=%s",
--							tostring(neighbour.name or neighbour.id),
--							tostring(ia.uniqueId),
--							tostring(ia.vehicleName or ia.name or ia.xmlFilename),
--							tostring(invalidReason)
--						))
--					end
--				else
--					local d2 = actualVsDesiredPoseXZDistSq(ia)
--					if d2 ~= nil and d2 > thresholdSq then
--						needsReconcile = true
--						if IANeighbours ~= nil and IANeighbours.debug then
--							IAprintDebug("IAEquipmentPresence.Reconcile.reconcileVehicle", string.format(
--								"--- IAEquipmentPresence.Reconcile.cleanupDriftedNeighbourFleet() - drift detected"
--								.. " neighbour=%s uid=%s name=%s drift=%.1fm desiredPos=(%s,%s)",
--								tostring(neighbour.name or neighbour.id),
--								tostring(ia.uniqueId),
--								tostring(ia.vehicleName or ia.name or ia.xmlFilename),
--								math.sqrt(d2),
--								tostring(ps.pose.x),
--								tostring(ps.pose.z)
--							))
--						end
--					end
--				end
--			end
--		end
--	end
--	if not needsReconcile then
--		return false
--	end
--	local hb = IANeighbours ~= nil and IANeighbours.gameLoopHelper or nil
--	if hb == nil or type(hb.spawnNonSituationVehiclesToHomebase) ~= "function" then
--		return false
--	end
--	local scenario = buildSituationScenarioForCleanup(neighbour)
--	if IANeighbours ~= nil and IANeighbours.debug then
--		IAprintDebug("IAEquipmentPresence.Reconcile.reconcileVehicle", string.format(
--			"--- IAEquipmentPresence.Reconcile.cleanupDriftedNeighbourFleet() - repairing fleet for neighbour=%s (activeSituationId=%s)",
--			tostring(neighbour.name or neighbour.id),
--			tostring(activeSituationId)
--		))
--	end
--	protectedCall(function()
--		hb:spawnNonSituationVehiclesToHomebase(neighbour, scenario)
--	end)
--	return true
--end

--- Per-neighbour tick for never-parked header/trailer pairs in their load grace. When a member's
--- grace ends, the pair is released together: DynamicMountAttacher unmounts it first, then normal
--- reconciliation hides both members. O(1) when nothing is pending.
function IAEquipmentPresence.Reconcile.updateDeferredLoadHides(neighbour, dt)
	if neighbour == nil or neighbour._deferredLoadHidePending ~= true or neighbour.vehicles == nil then
		return
	end
	local release = nil
	for _, ia in pairs(neighbour.vehicles) do
		if ia ~= nil and ia._deferredLoadHideMs ~= nil then
			ia._deferredLoadHideMs = ia._deferredLoadHideMs - (dt or 0)
			if ia._deferredLoadHideMs <= 0 then
				release = release or {}
				release[ia] = true
				local partner = findDynamicMountPartner(ia)
				if partner ~= nil and partner._deferredLoadHideMs ~= nil then
					release[partner] = true
				end
			end
		end
	end
	if release == nil then
		return
	end
	for ia, _ in pairs(release) do
		ia._deferredLoadHideMs = nil
		ia._dynamicMountHideDefers = nil
		local gameVehicle = ia.vehicle
		if gameVehicle ~= nil and type(gameVehicle.forceUnmountDynamicMountedObjects) == "function" then
			local ok, err = IAsafeCall("IAEquipmentPresence.forceUnmountMountedObjects",
				gameVehicle.forceUnmountDynamicMountedObjects, gameVehicle)
			if not ok then
				IAprintDebug("IAEquipmentPresence.Reconcile.updateDeferredLoadHides()",
					"forceUnmountDynamicMountedObjects failed: " .. tostring(err), neighbour, ia, nil)
			end
		end
		if gameVehicle ~= nil and type(IAHelper_releaseDynamicMountLinks) == "function" then
			-- Also drops mounts this vehicle is the mountable side of and any still-pending mount,
			-- so the engine cannot rebuild a joint with an actor that is about to leave the
			-- physics world (DynamicMountAttacher:onUpdateTick -> JointConstructor.setActors).
			local released = IAHelper_releaseDynamicMountLinks(gameVehicle, "load-grace-ended")
			if released ~= true then
				IAprintDebug("IAEquipmentPresence.Reconcile.updateDeferredLoadHides()",
					"dynamic mount link survived the load grace", neighbour, ia, nil)
			end
		end
	end
	for ia, _ in pairs(release) do
		local offSituation = ia.activeSituationId == nil or tostring(ia.activeSituationId) == ""
		if offSituation and ia.isBorrowedByPlayer ~= true
			and ia.presenceState ~= nil and ia.presenceState.mode == "hidden" then
			local ok, err = IAsafeCall("IAEquipmentPresence.reconcileDeferredLoadVehicle",
				IAEquipmentPresence.Reconcile.reconcileVehicle, ia)
			IAprintDebug("IAEquipmentPresence.Reconcile.updateDeferredLoadHides()",
				ok and "Load grace ended; hid never-parked dynamic-mount pair member"
					or ("Hide after load grace failed: " .. tostring(err)), neighbour, ia, nil)
		end
	end
	local stillPending = false
	for _, ia in pairs(neighbour.vehicles) do
		if ia ~= nil and ia._deferredLoadHideMs ~= nil then
			stillPending = true
			break
		end
	end
	neighbour._deferredLoadHidePending = stillPending
end

--- Sole high-level entry: apply desired presence for entire neighbour fleet.
-- @param IANeighbour neighbour
-- @param table|nil context { scenario, computeHomebaseDesired } — when computeHomebaseDesired, run homebase slot policy first
function IAEquipmentPresence.Reconcile.reconcileNeighbourFleet(neighbour, context)
	if neighbour == nil or neighbour.vehicles == nil then
		return true, nil
	end
	context = context or {}
	if context.computeHomebaseDesired ~= false then
		-- Derive the live situation when the caller passed none, so a full homebase pass never
		-- re-parks (or stopAIJob's) the neighbour's active situation convoy. An explicit
		-- context.scenario keeps precedence; IASituation:delete() clears activeSituation/
		-- activeSituationId before calling, so its derived scenario stays nil and its full
		-- off-situation re-park is unchanged.
		local scenario = context.scenario
		if scenario == nil then
			local situation = neighbour.activeSituation
			if situation ~= nil then
				scenario = {
					id = situation.id,
					vehicle = situation.vehicle,
					attachmentBack = situation.attachmentBack,
					attachmentFront = situation.attachmentFront,
					place = situation.place,
					config = situation.config,
				}
			elseif neighbour.activeSituationId ~= nil then
				scenario = { id = neighbour.activeSituationId }
			end
		end
		if IAHomebaseParking ~= nil and IANeighbours ~= nil and IANeighbours.gameLoopHelper ~= nil then
			local hb = IANeighbours.gameLoopHelper.homebaseParking
			if hb ~= nil and hb.assignDesiredHomebaseForNeighbour ~= nil then
				hb:assignDesiredHomebaseForNeighbour(neighbour, scenario)
			end
		end
	end
	local failures = {}
	for _, ia in pairs(neighbour.vehicles) do
		if ia ~= nil then
			-- Situation convoy vehicles are managed by the situation's own
			-- reconcileSituationPresence; fleet must not touch them.
			if ia.activeSituationId ~= nil and tostring(ia.activeSituationId) ~= "" then
				-- skipped: situation owns this vehicle
			else
				IAEquipmentPresence.State.syncBorrowedFlag(ia)
				local okVehicle, vehicleError = IAEquipmentPresence.Reconcile.reconcileVehicle(ia)
				if not okVehicle then
					failures[#failures + 1] = tostring(ia.uniqueId or ia.vehicleName or ia.xmlFilename)
						.. ": " .. tostring(vehicleError)
				end
			end
		end
	end
	if #failures > 0 then
		local detail = table.concat(failures, "; ")
		IAprintDebug("IAEquipmentPresence.Reconcile.reconcileNeighbourFleet()",
			"Fleet reconcile failed: " .. detail, neighbour, nil, nil)
		return false, detail
	end
	return true, nil
end
