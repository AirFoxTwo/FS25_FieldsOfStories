--
-- IAPlaceBlocking.lua — place occupancy/collision blocking plus quest and roadside reservations.
--
-- Extracted verbatim from IANeighbours.lua (entry-point split); every symbol stays an
-- IANeighbours member so all existing IANeighbours:foo(...) call sites keep working.
--
--- Merge optional single/table exclude ids with runtime node ids from a place (each valid id and descendants ignored by overlap).
-- @param number|table|nil optionExclude - from options.excludeNodeIds
-- @param table|nil placeRuntimeList - array of engine node ids
-- @return number|table|nil - argument to isPositionBlockedByCollision
function IANeighbours:mergeCollisionExcludeNodeIds(optionExclude, placeRuntimeList)
	if placeRuntimeList == nil or #placeRuntimeList == 0 then
		return optionExclude
	end
	local merged = {}
	local seen = {}
	local function add(nid)
		if nid ~= nil and entityExists(nid) and not seen[nid] then
			seen[nid] = true
			merged[#merged + 1] = nid
		end
	end
	if type(optionExclude) == "number" then
		add(optionExclude)
	elseif type(optionExclude) == "table" then
		for _, n in ipairs(optionExclude) do
			add(n)
		end
	end
	for _, n in ipairs(placeRuntimeList) do
		add(n)
	end
	if #merged == 0 then
		return nil
	end
	if #merged == 1 then
		return merged[1]
	end
	return merged
end

--- Resolve place.collisionExcludeRefIds (or mapRefNodeId fallback) + resolvedMapNodeId to engine node ids. Caches scene walk and ref→runtime per session.
-- @param IAMapPlace place
function IANeighbours:ensurePlaceCollisionExcludeRuntimeNodes(place)
	if place == nil or place.ignoreCollision == true then
		return
	end
	local refKeys = {}
	if place.collisionExcludeRefIds ~= nil then
		for _, rid in ipairs(place.collisionExcludeRefIds) do
			if rid ~= nil and tostring(rid) ~= "" then
				refKeys[#refKeys + 1] = tostring(rid)
			end
		end
	end
	if #refKeys == 0 and place.mapRefNodeId ~= nil and tostring(place.mapRefNodeId) ~= "" then
		refKeys[1] = tostring(place.mapRefNodeId)
	end
	local out = {}
	local seen = {}
	local function add(id)
		if id ~= nil and entityExists(id) and not seen[id] then
			seen[id] = true
			out[#out + 1] = id
		end
	end
	add(place.resolvedMapNodeId)
	IAprintDebug("IANeighbours:ensurePlaceCollisionExcludeRuntimeNodes()","getMapReferenceData()",nil,nil,nil)
	local refData = IAMapInitJob and IAMapInitJob.getMapReferenceData and IAMapInitJob.getMapReferenceData()
	IAprintDebug("IANeighbours:ensurePlaceCollisionExcludeRuntimeNodes()","refData: " .. tostring(refData and #refData or 0),nil,nil,nil)
	if refData ~= nil and next(refData) ~= nil and #refKeys > 0 and IAMapInitJob.collectRuntimeMapNodes ~= nil then
		local mapRoot = IAMapInitJob.getMapRootNode and IAMapInitJob.getMapRootNode()
		if self._collisionRuntimeNodesList == nil or self._collisionRuntimeNodesRoot ~= mapRoot then
			self._collisionRuntimeNodesRoot = mapRoot
			self._collisionRuntimeNodesList = (mapRoot and IAMapInitJob.collectRuntimeMapNodes(mapRoot)) or {}
		end
		if self._collisionRefKeyToRuntime == nil then
			self._collisionRefKeyToRuntime = {}
		end
		local rlist = self._collisionRuntimeNodesList
		for _, key in ipairs(refKeys) do
			local nidNum = tonumber(key)
			if nidNum ~= nil then
				local rt = self._collisionRefKeyToRuntime[key]
				if rt ~= nil and entityExists(rt) then
					add(rt)
				else
					local ref = refData[nidNum]
					if ref ~= nil and IAMapInitJob.buildXmlEntryFromMapRef ~= nil then
						local xmlEntry = IAMapInitJob.buildXmlEntryFromMapRef(nidNum, ref)
						if xmlEntry ~= nil and IAMapInitJob.findRuntimeNodeForXmlEntry ~= nil then
							rt = IAMapInitJob.findRuntimeNodeForXmlEntry(xmlEntry, rlist, {})
							if rt ~= nil and entityExists(rt) then
								self._collisionRefKeyToRuntime[key] = rt
								add(rt)
							end
						end
					end
				end
			end
		end
	end
	place.collisionExcludeRuntimeNodeIds = out
end

--- First runtime exclude node for debug overlap display (single id API).
function IANeighbours:getPrimaryPlaceDebugCollisionExcludeNodeId(place)
	if place == nil then
		return nil
	end
	self:ensurePlaceCollisionExcludeRuntimeNodes(place)
	if place.collisionExcludeRuntimeNodeIds ~= nil and #place.collisionExcludeRuntimeNodeIds > 0 then
		return place.collisionExcludeRuntimeNodeIds[1]
	end
	return place.resolvedMapNodeId
end

local function isReservationOwnedByQuest(owner, questId)
	if owner == nil or questId == nil then
		return false
	end
	local ownerId = tostring(owner)
	if ownerId:sub(1, #"hiddenVehicle:") == "hiddenVehicle:" then
		return false
	end
	return ownerId == tostring(questId)
end

-- Tolerance (m) added to a place footprint when looking for a live vehicle standing in the slot.
local PLACE_LIVE_OCCUPANCY_MARGIN_M = 0.75

--- Current world XZ of a fleet unit, or nil when it is not present in the world at all.
-- Prefers the live engine node (authoritative, this frame) and falls back to the wrapper position.
-- Hidden units are removed from physics (mech_hide also parks the wrapper at the origin), so they can
-- neither occupy nor block a slot.
local function getFleetUnitLiveWorldXZ(ia)
	if ia == nil or ia.vehicleIsVisible == false then
		return nil
	end
	local gv = ia.vehicle
	if gv ~= nil and gv.rootNode ~= nil and entityExists ~= nil and entityExists(gv.rootNode)
		and getWorldTranslation ~= nil then
		local wx, _, wz = getWorldTranslation(gv.rootNode)
		if wx ~= nil and wz ~= nil then
			return wx, wz
		end
	end
	local x = ia.realPositionX or ia.positionX
	local z = ia.realPositionZ or ia.positionZ
	if x == nil or z == nil then
		return nil
	end
	if x == 0 and z == 0 then
		-- mech_hide() leaves the wrapper at (0,0); never let that match a place at the origin.
		return nil
	end
	return x, z
end

local function isFleetUnitExcludedFromOccupancy(ia, options)
	if ia == nil or ia.uniqueId == nil or options == nil then
		return false
	end
	local uid = tostring(ia.uniqueId)
	local skip = options.excludeUniqueId or options.excludePresenceUniqueId
	if skip ~= nil and tostring(skip) == uid then
		return true
	end
	local skipList = options.excludeUniqueIds
	if type(skipList) == "table" then
		for _, v in pairs(skipList) do
			if v ~= nil and tostring(v) == uid then
				return true
			end
		end
	elseif skipList ~= nil and tostring(skipList) == uid then
		return true
	end
	return false
end

--- Live occupant of a place: a fleet vehicle of another neighbour whose current world position lies inside
--- the place footprint. Independent of presenceState, which lags a frame behind and is stripped for
--- situation convoy members, so a slot that is physically taken can never read as free.
-- @param IAMapPlace|table place
-- @param table|nil options excludeNeighbour (IANeighbour whose own units may share the slot: header/trailer
--   pairing, convoy), excludeUniqueId / excludePresenceUniqueId / excludeUniqueIds (units to ignore),
--   requesterToken (string, for the deduped log line only)
-- @return table|nil occupant { neighbour, neighbourId, neighbourName, uniqueId, name }
function IANeighbours:findLivePlaceOccupant(place, options)
	if place == nil or place.x == nil or place.z == nil or IANeighbours.neighbours == nil then
		return nil
	end
	if place.isWorldPointInsideFootprint == nil then
		return nil
	end
	local excludeNeighbour = options ~= nil and options.excludeNeighbour or nil
	for _, neighbour in pairs(IANeighbours.neighbours) do
		if neighbour ~= nil and neighbour ~= excludeNeighbour and neighbour.vehicles ~= nil then
			for _, ia in pairs(neighbour.vehicles) do
				if ia ~= nil and not isFleetUnitExcludedFromOccupancy(ia, options) then
					local x, z = getFleetUnitLiveWorldXZ(ia)
					if x ~= nil and place:isWorldPointInsideFootprint(x, z, PLACE_LIVE_OCCUPANCY_MARGIN_M) then
						return {
							neighbour = neighbour,
							neighbourId = neighbour.id,
							neighbourName = neighbour.name,
							uniqueId = ia.uniqueId,
							name = (ia.typeName ~= nil and tostring(ia.typeName)) or tostring(ia.type or "vehicle"),
						}
					end
				end
			end
		end
	end
	return nil
end

--- Single deduped debug line for a live-occupied place (never repeated per place/occupant pair).
local function logLivePlaceOccupancyBlock(self, place, occupant, options)
	if IANeighbours.debug ~= true then
		return
	end
	self._livePlaceOccupancyLogKeys = self._livePlaceOccupancyLogKeys or {}
	local key = tostring(place.id) .. "|" .. tostring(occupant.uniqueId)
	if self._livePlaceOccupancyLogKeys[key] == true then
		return
	end
	self._livePlaceOccupancyLogKeys[key] = true
	local requester = options ~= nil and options.requesterToken or nil
	IAprintDebug("IANeighbours:isPlaceBlockedByOccupancy",
		string.format("place id=%s occupied by live unit %s (%s) - blocking %s",
			tostring(place.id), tostring(occupant.uniqueId), tostring(occupant.neighbourName or occupant.neighbourId),
			tostring(requester or "request")))
end

--- Single deduped debug line for a place claimed as the destination of another neighbour's drive.
local function logDrivePlaceClaimBlock(self, place, entry, options)
	if IANeighbours.debug ~= true then
		return
	end
	self._drivePlaceClaimLogKeys = self._drivePlaceClaimLogKeys or {}
	local key = tostring(place.id) .. "|" .. tostring(entry.uniqueId)
	if self._drivePlaceClaimLogKeys[key] == true then
		return
	end
	self._drivePlaceClaimLogKeys[key] = true
	local requester = options ~= nil and options.requesterToken or nil
	IAprintDebug("IANeighbours:isPlaceBlockedByOccupancy",
		string.format("place id=%s reserved by driving unit %s (neighbour %s) - blocking %s",
			tostring(place.id), tostring(entry.uniqueId), tostring(entry.neighbourId), tostring(requester or "request")))
end

--- Report (once per place/occupant/requester) that a unit could not be placed because another unit
--- physically occupies the slot it needed. Abnormal event: exactly one visible console line, never per frame.
-- @param IAMapPlace|number|string placeOrPlaceId
-- @param table|nil occupant descriptor from findLivePlaceOccupant
-- @param table|nil requestingNeighbour
-- @param table|nil requestingUnit fleet wrapper
function IANeighbours:reportPlaceOccupancyConflict(placeOrPlaceId, occupant, requestingNeighbour, requestingUnit)
	local placeId = placeOrPlaceId
	if type(placeOrPlaceId) == "table" then
		placeId = placeOrPlaceId.id
	end
	local requesterLabel = tostring(requestingNeighbour ~= nil and (requestingNeighbour.name or requestingNeighbour.id) or "?")
	if requestingUnit ~= nil then
		requesterLabel = requesterLabel .. "/" .. tostring(requestingUnit.uniqueId or requestingUnit.externalId or "?")
	end
	local occupantLabel = "unknown unit"
	if occupant ~= nil then
		occupantLabel = string.format("%s %s of %s", tostring(occupant.name or "unit"), tostring(occupant.uniqueId or "?"),
			tostring(occupant.neighbourName or occupant.neighbourId or "?"))
	end
	self._placeOccupancyConflictLogged = self._placeOccupancyConflictLogged or {}
	local key = tostring(placeId) .. "|" .. tostring(occupant ~= nil and occupant.uniqueId or "?") .. "|" .. requesterLabel
	if self._placeOccupancyConflictLogged[key] == true then
		return
	end
	self._placeOccupancyConflictLogged[key] = true
	IAprintConsole("IANeighbours:placeOccupancyConflict",
		string.format("place id=%s is physically occupied by %s - %s could not be placed on it", tostring(placeId), occupantLabel, requesterLabel))
end

--- Reserved public_place slot (on-foot parking), another neighbour's active situation, a fleet vehicle's
--- desired presence, a quest hold (place.iaQuestReservedBy), or a live vehicle of another neighbour that
--- physically stands inside the place footprint at this logical place. No physics query.
-- @param table options optional - same as isPlaceBlocked (forPublicPlaceParkingSelection, excludeQuestId,
--   excludePresenceUniqueId, excludeNeighbour, excludeUniqueIds, requesterToken)
-- @return boolean
function IANeighbours:isPlaceBlockedByOccupancy(place, options)
	if place == nil then
		if IANeighbours.debug then
			IAprintDebug("IANeighbours:isPlaceBlockedByOccupancy", "Place is nil")
		end
		return false
	end

	-- A quest may ignore its own target hold, but hidden-vehicle holds are independent
	-- owners and remain blocking even for the runtime that hid the vehicle.
	local excludeQuestId = options ~= nil and options.excludeQuestId or nil
	local reservationOwners = place.iaQuestReservationOwners
	local foreignReservationOwner = nil
	if reservationOwners ~= nil then
		for owner, isReserved in pairs(reservationOwners) do
			if isReserved == true
				and not isReservationOwnedByQuest(owner, excludeQuestId) then
				foreignReservationOwner = owner
				break
			end
		end
	elseif place.iaQuestReservedBy ~= nil
		and not isReservationOwnedByQuest(place.iaQuestReservedBy, excludeQuestId) then
		foreignReservationOwner = place.iaQuestReservedBy
	end
	if foreignReservationOwner ~= nil then
		if IANeighbours.debug then
			IAprintDebug("IANeighbours:isPlaceBlockedByOccupancy", "Place reserved by quest: " .. tostring(foreignReservationOwner))
		end
		return true
	end

	if IANeighbours.neighbours == nil then
		return false
	end

	-- A unit already driving to this slot has reserved it (place.iaDriveReservedBy). The reservation is
	-- independent of the drive situation's place, which describes where the unit is coming FROM.
	local driveClaim = self:getBlockingDrivePlaceReservation(place, options)
	if driveClaim ~= nil then
		logDrivePlaceClaimBlock(self, place, driveClaim, options)
		return true
	end

	local publicPlaceParkingSelect = options ~= nil and options.forPublicPlaceParkingSelection == true
	local sem = (place.getSemanticType ~= nil and place:getSemanticType()) or place.type
	local ptype = string.lower(tostring(sem or ""))
	local allowsVehicle = (place.withVehicle ~= false)
	local isPublicPlaceParkingCandidate = (ptype == "public_place") and allowsVehicle
	if publicPlaceParkingSelect and isPublicPlaceParkingCandidate and self:isRoadsideParkingSlotReserved(place) then
		return true
	end

	if place.id ~= nil and IAEquipmentPresence ~= nil and IAEquipmentPresence.State.isPlaceBlockedByFleetPresenceState ~= nil then
		local excludeUid = options ~= nil and options.excludePresenceUniqueId or nil
		if IAEquipmentPresence.State.isPlaceBlockedByFleetPresenceState(place.id, excludeUid) then
			if IANeighbours.debug then
				IAprintDebug("IANeighbours:isPlaceBlockedByOccupancy", "Place blocked by fleet presenceState placeId=" .. tostring(place.id))
			end
			return true
		end
	end

	for _, neighbour in pairs(IANeighbours.neighbours) do
		if neighbour ~= nil and neighbour.activeSituation ~= nil then
			local situation = neighbour.activeSituation
			-- A drive blocks the slot it is heading to (driveTargetPlace). The place it is leaving
			-- (situation.place) is vacated by that unit and must not block anyone else.
			local blockingPlace = situation.driveTargetPlace or situation.place
			if blockingPlace ~= nil and placesMatchForSituationBlocking(place, blockingPlace) then
				if IANeighbours.debug then
					IAprintDebug("IANeighbours:isPlaceBlockedByOccupancy", "Place is blocked by neighbour: "..tostring(neighbour.name))
				end
				return true
			end
		end
	end

	-- Authoritative last word: a unit of another neighbour standing inside the slot right now blocks it,
	-- even when no presence claim or situation describes the slot (pushed vehicles, convoy members whose
	-- homebase presence was stripped, a unit that stopped there this frame).
	local liveOccupant = self:findLivePlaceOccupant(place, options)
	if liveOccupant ~= nil then
		logLivePlaceOccupancyBlock(self, place, liveOccupant, options)
		return true
	end

	return false
end

--- Physics overlap at place position (collision excludes applied). Does not check active situations or parking reservation.
-- Delegates to IAMapPlace:isBlockedByCollision(options).
-- @param table options optional - excludeNodeIds, forPublicPlaceParkingSelection (wider radius for public_place), collisionRadiusM
-- @return boolean
function IANeighbours:isPlaceBlockedByCollision(place, options)
	if place == nil or place.ignoreCollision == true or place.x == nil or place.z == nil then
		return false
	end
	if place.isBlockedByCollision == nil then
		return false
	end
	return select(1, place:isBlockedByCollision(options))
end

-- Check if a specific place is blocked (has a situation from any neighbour, reserved parking slot, or physics at the position).
-- Physics branch: IAMapPlace:isBlockedByCollision(options).
-- Used for situation selection and homebase vehicle placement so occupied positions are respected.
-- @param IAMapPlace place - The place to check
-- @param table options optional - { excludeNodeIds = { nodeId, ... } } nodes to exclude from collision check (e.g. neighbour's vehicles when placing at homebase);
--   excludePresenceUniqueId = string — skip this vehicle when checking presenceState.parkingPlaceId occupancy;
--   excludeNeighbour = IANeighbour — that neighbour's own units may share the slot (header/trailer pairing, convoy);
--   excludeUniqueIds = table — additional fleet unit ids to ignore as live occupants;
--   excludeQuestId = string|number — ignore a quest hold set by this quest id (its own place);
-- forPublicPlaceParkingSelection = true — for type public_place with withVehicle ~= false: treat reserved slots (roadsideParkingReservedKeys) as blocked and use
-- ROADSIDE_PARKING_OCCUPANCY_RADIUS_M for collision instead of PLACE_COLLISION_CHECK_RADIUS.
-- @return boolean - true if the place is blocked, false if available
function IANeighbours:isPlaceBlocked(place, options)
	if place == nil then
		if IANeighbours.debug then
			IAprintDebug("IANeighbours:isPlaceBlocked", "Place is nil")
		end
		return false
	end

	if IANeighbours.neighbours == nil then
		return false
	end

	return self:isPlaceBlockedByOccupancy(place, options) or self:isPlaceBlockedByCollision(place, options)
end

--- Add an independent quest hold on a place; existing quest/hidden-vehicle owners are preserved.
--- Repeated reservation by the same owner is idempotent and never replaces another owner's hold.
-- @param IAMapPlace place
-- @param string|number questId
-- @return boolean true when the reservation was newly set
function IANeighbours:reservePlaceForQuest(place, questId)
	if place == nil or questId == nil then
		return false
	end
	local id = tostring(questId)
	local owners = place.iaQuestReservationOwners
	if owners == nil then
		owners = {}
		-- Adopt reservations created before owner sets were introduced.
		if place.iaQuestReservedBy ~= nil then
			owners[tostring(place.iaQuestReservedBy)] = true
		end
		place.iaQuestReservationOwners = owners
	end
	if owners[id] == true then
		return false
	end
	owners[id] = true
	-- Keep the legacy field as an occupancy-compatible primary owner. Multiple
	-- independent owners are retained without replacing one another. A hidden-vehicle
	-- owner remains an occupancy blocker; the owner set is not permission for a quest
	-- target to reuse that vehicle's slot.
	place.iaQuestReservedBy = place.iaQuestReservedBy or id
	if IANeighbours.debug then
		IAprintDebug("IANeighbours:reservePlaceForQuest", "place id=" .. tostring(place.id) .. " reserved by quest " .. id)
	end
	return true
end

--- Release a quest's hold on a place. Does nothing when another quest holds it.
-- @param IAMapPlace place
-- @param string|number|nil questId when nil, clears the reservation regardless of owner
function IANeighbours:releasePlaceForQuest(place, questId)
	if place == nil then
		return
	end
	local owners = place.iaQuestReservationOwners
	local releasedOwner = nil
	if questId == nil then
		releasedOwner = place.iaQuestReservedBy
		place.iaQuestReservationOwners = nil
		place.iaQuestReservedBy = nil
	elseif owners ~= nil then
		local id = tostring(questId)
		if owners[id] ~= true then
			return
		end
		owners[id] = nil
		releasedOwner = id
		if next(owners) == nil then
			place.iaQuestReservationOwners = nil
			place.iaQuestReservedBy = nil
		elseif tostring(place.iaQuestReservedBy) == id then
			place.iaQuestReservedBy = next(owners)
		end
	elseif place.iaQuestReservedBy ~= nil and tostring(place.iaQuestReservedBy) == tostring(questId) then
		-- Compatibility for a reservation created by an older runtime.
		releasedOwner = place.iaQuestReservedBy
		place.iaQuestReservedBy = nil
	end
	if releasedOwner ~= nil and IANeighbours.debug then
		IAprintDebug("IANeighbours:releasePlaceForQuest", "place id=" .. tostring(place.id) .. " released from quest " .. tostring(releasedOwner))
	end
end

-- Drive destination reservations (place.iaDriveReservedBy[uniqueId] = { neighbourId, uniqueId, atGameHours }).
-- A drive situation's own `place` is the slot the unit is leaving, so the destination has to be claimed
-- separately — otherwise a second neighbour books the same slot while the first is still en route.
-- These reservations are transient (not persisted); stale claims of a drive that no longer exists are
-- dropped on read after this many in-game hours or wall-clock seconds.
IANeighbours.DRIVE_PLACE_RESERVATION_MAX_HOURS = 6
IANeighbours.DRIVE_PLACE_RESERVATION_MAX_WALL_SEC = 1800

--- Claim `place` as the destination of one driving fleet unit.
-- Idempotent for the same unit; never replaces another neighbour's claim.
-- @param IAMapPlace|table place
-- @param IANeighbour|nil neighbour owning neighbour (same neighbour may share the slot)
-- @param string|number|nil uniqueId claiming fleet unit
-- @param number|nil atGameHours current in-game hours
-- @return boolean true when the claim is held by this unit afterwards
function IANeighbours:reserveDrivePlaceForUnit(place, neighbour, uniqueId, atGameHours)
	if place == nil or uniqueId == nil then
		return false
	end
	local uid = tostring(uniqueId)
	local claims = place.iaDriveReservedBy
	if claims == nil then
		claims = {}
		place.iaDriveReservedBy = claims
	end
	local existing = claims[uid]
	if existing ~= nil and existing.neighbourId ~= nil and neighbour ~= nil
		and tostring(existing.neighbourId) ~= tostring(neighbour.id) then
		return false
	end
	claims[uid] = {
		neighbourId = neighbour ~= nil and neighbour.id or nil,
		uniqueId = uid,
		atGameHours = atGameHours or 0,
		atWallClockSec = IANeighbours._wallClockSec,
	}
	if IANeighbours.debug then
		IAprintDebug("IANeighbours:reserveDrivePlaceForUnit", string.format("place id=%s claimed by unit %s (neighbour %s)",
			tostring(place.id), uid, tostring(neighbour ~= nil and neighbour.id or "?")))
	end
	return true
end

--- Release one unit's drive reservation on a place (no-op when it is not the holder).
-- @param IAMapPlace|table place
-- @param string|number|nil uniqueId
-- @return boolean true when a claim was removed
function IANeighbours:releaseDrivePlaceReservation(place, uniqueId)
	if place == nil or uniqueId == nil or place.iaDriveReservedBy == nil then
		return false
	end
	local uid = tostring(uniqueId)
	if place.iaDriveReservedBy[uid] == nil then
		return false
	end
	place.iaDriveReservedBy[uid] = nil
	if next(place.iaDriveReservedBy) == nil then
		place.iaDriveReservedBy = nil
	end
	if IANeighbours.debug then
		IAprintDebug("IANeighbours:releaseDrivePlaceReservation", "place id=" .. tostring(place.id) .. " released from unit " .. uid)
	end
	return true
end

--- Release every drive reservation held by a neighbour (teardown safety net).
-- @param IANeighbour|nil neighbour
-- @return number released claims
function IANeighbours:releaseAllDriveReservationsFor(neighbour)
	if neighbour == nil or self.places == nil or neighbour.id == nil then
		return 0
	end
	local nid = tostring(neighbour.id)
	local released = 0
	for _, place in ipairs(self.places) do
		local claims = place ~= nil and place.iaDriveReservedBy or nil
		if claims ~= nil then
			for uid, entry in pairs(claims) do
				if entry ~= nil and entry.neighbourId ~= nil and tostring(entry.neighbourId) == nid then
					claims[uid] = nil
					released = released + 1
				end
			end
			if next(claims) == nil then
				place.iaDriveReservedBy = nil
			end
		end
	end
	-- The pending selection claim lives in the same table; keep the neighbour's marker in sync.
	neighbour._pendingPlaceSelectionClaim = nil
	if released > 0 and IANeighbours.debug then
		IAprintDebug("IANeighbours:releaseAllDriveReservationsFor",
			"neighbour " .. tostring(neighbour.name) .. " released " .. tostring(released) .. " drive place claim(s)")
	end
	return released
end

-- Synthetic, neighbour-scoped unit id: the claim a neighbour holds on the place it just selected. Kept in
-- the same table as the drive claims so it inherits their expiry (see DRIVE_PLACE_RESERVATION_* above).
local function pendingSelectionClaimUnitId(neighbour)
	if neighbour == nil or neighbour.id == nil then
		return nil
	end
	return "select:" .. tostring(neighbour.id)
end

--- In-game hours for a fresh claim; 0 when the clock is unavailable (the claim then ages out by wall clock only).
local function currentDriveClaimGameHours()
	if getCurrentGameHours == nil then
		return 0
	end
	local ok, hours = IAsafeCall("IANeighbours.currentDriveClaimGameHours", getCurrentGameHours)
	if ok and type(hours) == "number" then
		return hours
	end
	return 0
end

--- Claim the place a neighbour just selected, before any drive situation exists.
-- Selection only READS occupancy and a drive claims its destination when it starts. For a scenario that is
-- pending until the current situation expires, the place stays unprotected for minutes, so a second
-- neighbour can select the same id in the meantime.
-- @param IANeighbour|nil neighbour
-- @param IAMapPlace|table|nil place
-- @return boolean true when the claim is held by this neighbour afterwards
function IANeighbours:reservePlaceSelectionForNeighbour(neighbour, place)
	local uid = pendingSelectionClaimUnitId(neighbour)
	if uid == nil or place == nil or place.id == nil then
		return false
	end
	-- One selection claim per slot: a unit claim from another neighbour already holds it.
	if self:getBlockingDrivePlaceReservation(place, { excludeNeighbour = neighbour }) ~= nil then
		return false
	end
	if not self:reserveDrivePlaceForUnit(place, neighbour, uid, currentDriveClaimGameHours()) then
		return false
	end
	local previous = neighbour._pendingPlaceSelectionClaim
	if previous ~= nil and tostring(previous.id) ~= tostring(place.id) then
		self:releaseDrivePlaceReservation(previous, uid)
	end
	neighbour._pendingPlaceSelectionClaim = place
	return true
end

--- Drop a neighbour's pending selection claim (scenario started, discarded, or neighbour deleted).
-- @param IANeighbour|nil neighbour
-- @param IAMapPlace|table|nil place release only when this is the claimed place (nil = whatever is pending)
-- @return boolean true when a claim was removed
function IANeighbours:releasePlaceSelectionForNeighbour(neighbour, place)
	local uid = pendingSelectionClaimUnitId(neighbour)
	if uid == nil then
		return false
	end
	local pending = neighbour._pendingPlaceSelectionClaim
	if pending == nil then
		return false
	end
	if place ~= nil then
		if pending.id == nil or place.id == nil or tostring(pending.id) ~= tostring(place.id) then
			return false
		end
	end
	neighbour._pendingPlaceSelectionClaim = nil
	return self:releaseDrivePlaceReservation(pending, uid)
end

--- First drive reservation on `place` that blocks the requesting context (another neighbour's unit).
-- Stale claims (older than DRIVE_PLACE_RESERVATION_MAX_HOURS) are dropped on read so a drive that ended
-- abnormally can never block a slot forever.
-- @param IAMapPlace|table place
-- @param table|nil options excludeNeighbour (that neighbour's own units may share), excludeUniqueId /
--   excludePresenceUniqueId / excludeUniqueIds (units to ignore), requesterToken (deduped log line only)
-- @return table|nil claim { neighbourId, uniqueId, atGameHours }
function IANeighbours:getBlockingDrivePlaceReservation(place, options)
	local claims = place ~= nil and place.iaDriveReservedBy or nil
	if claims == nil then
		return nil
	end
	local excludeNeighbour = options ~= nil and options.excludeNeighbour or nil
	local excludeNeighbourId = excludeNeighbour ~= nil and excludeNeighbour.id or nil
	local nowHours = nil
	if getCurrentGameHours ~= nil then
		local ok, hours = IAsafeCall("IANeighbours.getBlockingDrivePlaceReservation", getCurrentGameHours)
		if ok then
			nowHours = hours
		end
	end
	local maxHours = IANeighbours.DRIVE_PLACE_RESERVATION_MAX_HOURS or 6
	local nowWallSec = IANeighbours._wallClockSec
	local maxWallSec = IANeighbours.DRIVE_PLACE_RESERVATION_MAX_WALL_SEC or 1800
	local blocking = nil
	for uid, entry in pairs(claims) do
		if entry == nil then
			claims[uid] = nil
		elseif isFleetUnitExcludedFromOccupancy({ uniqueId = uid }, options) then
			-- the requesting unit's own claim (or an explicitly excluded unit)
		elseif excludeNeighbourId ~= nil and entry.neighbourId ~= nil
			and tostring(entry.neighbourId) == tostring(excludeNeighbourId) then
			-- same neighbour: tractor + trailer may both head for the same slot
		elseif nowHours ~= nil and type(entry.atGameHours) == "number"
			and nowHours >= entry.atGameHours and (nowHours - entry.atGameHours) > maxHours then
			claims[uid] = nil
		elseif nowWallSec ~= nil and type(entry.atWallClockSec) == "number"
			and nowWallSec >= entry.atWallClockSec and (nowWallSec - entry.atWallClockSec) > maxWallSec then
			claims[uid] = nil
		else
			blocking = entry
			break
		end
	end
	if next(claims) == nil then
		place.iaDriveReservedBy = nil
	end
	return blocking
end

--- Stable key for exclusive use of a public_place slot when parking on-foot vehicles (see IAGameLoopHelper).
function IANeighbours:roadsideParkingReservationKeyForPlace(place)	if place == nil then
		return nil
	end
	if place.id ~= nil then
		return "id:" .. tostring(place.id)
	end
	if place.x ~= nil and place.z ~= nil then
		-- 0.5 m grid groups duplicate spline samples at the same world spot
		local gx = math.floor((place.x or 0) * 2 + 0.5)
		local gz = math.floor((place.z or 0) * 2 + 0.5)
		return "xz:" .. tostring(gx) .. ":" .. tostring(gz)
	end
	return nil
end

function IANeighbours:isRoadsideParkingSlotReserved(place)
	local k = self:roadsideParkingReservationKeyForPlace(place)
	return k ~= nil and self.roadsideParkingReservedKeys[k] == true
end

function IANeighbours:reserveRoadsideParkingSlot(place)
	local k = self:roadsideParkingReservationKeyForPlace(place)
	if k ~= nil then
		self.roadsideParkingReservedKeys[k] = true
	end
end
