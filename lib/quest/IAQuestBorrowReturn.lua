--
-- FS25 - InteractiveNeighbours - Quest Borrow Return (R18)
--
-- One place that answers the three questions every borrow quest asks:
--   * which fleet unit does this step really hand over / take back?
--   * where is that unit's ORIGINAL standing place (borrowReturnParkingPlaceId)?
--   * is it already there again?
--
-- The fieldwork borrow missions already return every borrowed unit to its own homebase slot and
-- draw a square (debug-box) marker on that slot (IAMissionBorrow.addBorrowReturnDebugMarker +
-- IABorrowAccess.ensureBorrowYardMapHotspotForIA). Quest borrows used a generic
-- `character_homebase` place selector instead, which IAQuestPositionResolver.resolvePlaceType picks
-- RANDOMLY among the giver's free slots — so a quest could point at an empty parking spot (R18
-- playtest: interval_silo_supply's "get the tractor" marker) and park the machine on somebody
-- else's slot. This module reuses the same machinery for quest steps, without touching the
-- fieldwork code path.
--
-- Pure helpers: no lifecycle state, no savegame data. The quest manager owns when they run.

IAQuestBorrowReturn = {}

-- Same radius the fieldwork return uses (IAMissionBorrow.RETURN_RADIUS_M): a unit counts as "back
-- at its own slot" within 15 m of it.
IAQuestBorrowReturn.RETURN_RADIUS_M = 15
-- Two poses closer than this are considered the same standing spot (collect-pose regression check).
IAQuestBorrowReturn.COLLECT_POSE_TOLERANCE_M = 2.0
-- Draw range of the square return markers (matches IAMissionBorrow / IANeighbours debug points).
IAQuestBorrowReturn.MARKER_DRAW_RANGE_M = 50

local function lower(value)
	if IAHelper_lowerString ~= nil then
		return IAHelper_lowerString(value)
	end
	return string.lower(tostring(value or ""))
end

local function isNonEmpty(value)
	return value ~= nil and tostring(value) ~= ""
end

--- Fleet type match, identical to IAQuestPositionResolver's whole-word rule
--- ("tractor" matches "tractor large", "car" does not match "carrier").
local function typeMatches(actual, wanted)
	if not isNonEmpty(wanted) then
		return true
	end
	local a, w = lower(actual or ""), lower(wanted)
	if a == w then
		return true
	end
	if #a > #w and string.sub(a, 1, #w + 1) == w .. " " then
		return true
	end
	if #w > #a and string.sub(w, 1, #a + 1) == a .. " " then
		return true
	end
	return false
end

-- ---------------------------------------------------------------------------
-- Step classification
-- ---------------------------------------------------------------------------

--- True when a spawn_vehicle step borrows a neighbour fleet unit (`vehicleSource=character`).
function IAQuestBorrowReturn.isBorrowProvisionStep(step)
	return step ~= nil and step.type == "spawn_vehicle"
		and lower(tostring(step.vehicleSource or "")) == "character"
end

--- True when a step hitches a neighbour's implement/attachment (always a borrow).
function IAQuestBorrowReturn.isBorrowAttachStep(step)
	return step ~= nil and step.type == "attach_vehicle"
end

--- A step that hands a fleet unit over to the player ("get the tractor/trailer/header").
function IAQuestBorrowReturn.isBorrowCollectStep(step)
	return IAQuestBorrowReturn.isBorrowProvisionStep(step) or IAQuestBorrowReturn.isBorrowAttachStep(step)
end

--- Homebase-scoped place selector (`character_homebase`), i.e. "the giver's own yard".
function IAQuestBorrowReturn.isHomebasePosition(position)
	if position == nil then
		return false
	end
	local placeType = position.placeType or position.type
	if isNonEmpty(placeType) and lower(tostring(placeType)) == "character_homebase" then
		return true
	end
	local types = position.placeTypes or position.sizeTypes
	if type(types) == "table" then
		for _, entry in ipairs(types) do
			if lower(tostring(entry)) == "character_homebase" then
				return true
			end
		end
	end
	return false
end

--- A step that brings a borrowed unit back to its own yard. `park_vehicle` always does (it parks
--- on the giver's homebase unless it declares a workshop/dealer slot for a hand-over), a
--- `detach_vehicle` only when it detaches at home (a detach at the workshop is the hand-over).
function IAQuestBorrowReturn.isReturnStep(step)
	if step == nil then
		return false
	end
	if step.type == "park_vehicle" then
		return step.position == nil or step.position.selector == nil
			or IAQuestBorrowReturn.isHomebasePosition(step.position)
	end
	if step.type == "detach_vehicle" then
		return step.position == nil or step.position.selector == nil
			or IAQuestBorrowReturn.isHomebasePosition(step.position)
	end
	return false
end

--- True when the definition contains at least one return step (a quest that has to bring the
--- borrowed unit home). Delivery/hand-over borrow quests (workshop/dealer drop-off) have none.
function IAQuestBorrowReturn.questHasReturnLeg(def)
	if def == nil or type(def.steps) ~= "table" then
		return false
	end
	for _, step in ipairs(def.steps) do
		if IAQuestBorrowReturn.isReturnStep(step) then
			return true
		end
	end
	return false
end

--- The next non-background step after `index` (nil at the end of the definition).
function IAQuestBorrowReturn.nextBlockingStep(def, index)
	if def == nil or type(def.steps) ~= "table" or index == nil then
		return nil
	end
	local i = index + 1
	while i <= #def.steps do
		local step = def.steps[i]
		if step ~= nil and step.background ~= true then
			return step, i
		end
		i = i + 1
	end
	return nil
end

--- The closest non-background step before `index` (nil when none).
function IAQuestBorrowReturn.previousBlockingStep(def, index)
	if def == nil or type(def.steps) ~= "table" or index == nil then
		return nil
	end
	local i = index - 1
	while i >= 1 do
		local step = def.steps[i]
		if step ~= nil and step.background ~= true then
			return step, i
		end
		i = i - 1
	end
	return nil
end

--- Index of a step in the definition (1-based), or nil.
function IAQuestBorrowReturn.stepIndex(def, step)
	if def == nil or type(def.steps) ~= "table" or step == nil then
		return nil
	end
	for index, candidate in ipairs(def.steps) do
		if candidate == step then
			return index
		end
		if step.id ~= nil and candidate ~= nil and tostring(candidate.id) == tostring(step.id) then
			return index
		end
	end
	return nil
end

-- ---------------------------------------------------------------------------
-- Selectors / units
-- ---------------------------------------------------------------------------

--- Character/type/category a borrow step asks for (step fields win over position fields).
-- @return character|nil, vehicleType|nil, attachmentCategory|nil
function IAQuestBorrowReturn.stepSelector(step)
	if step == nil then
		return nil, nil, nil
	end
	local position = step.position
	local character = step.character or step.characterNumber or step.neighbourId
	if not isNonEmpty(character) and position ~= nil then
		character = position.character or position.characterNumber or position.neighbourId
	end
	local vehicleType = step.vehicleType
	if not isNonEmpty(vehicleType) and position ~= nil then
		vehicleType = position.vehicleType
	end
	local category = step.attachmentCategory or step.category
	if not isNonEmpty(category) and position ~= nil then
		category = position.attachmentCategory or position.category
	end
	return character, vehicleType, category
end

function IAQuestBorrowReturn.unitMatchesCharacter(ia, character)
	if not isNonEmpty(character) then
		return true
	end
	local neighbour = ia ~= nil and ia.neighbour or nil
	local id = neighbour ~= nil and neighbour.id or ia ~= nil and ia.characterId or nil
	return id ~= nil and tostring(id) == tostring(character)
end

function IAQuestBorrowReturn.matchesSelector(ia, vehicleType, attachmentCategory)
	if ia == nil then
		return false
	end
	if not isNonEmpty(vehicleType) and not isNonEmpty(attachmentCategory) then
		return true
	end
	if not typeMatches(ia.type, vehicleType) then
		return false
	end
	if isNonEmpty(attachmentCategory) and lower(tostring(ia.category or "")) ~= lower(attachmentCategory) then
		return false
	end
	return true
end

--- Every fleet unit a run currently holds: reserved, borrowed and provisioned (including the
--- implements hitched to them). Deduplicated, stable order.
-- @return table list of IANeighbourVehicle
function IAQuestBorrowReturn.collectUnits(runtime)
	local units, seen = {}, {}
	local function add(ia)
		if ia ~= nil and not seen[ia] then
			seen[ia] = true
			table.insert(units, ia)
		end
	end
	if runtime == nil then
		return units
	end
	for _, ia in ipairs(runtime.questReservedVehicles or {}) do
		add(ia)
	end
	add(runtime.questBorrowedVehicle)
	for _, ia in ipairs(runtime.questBorrowedVehicles or {}) do
		add(ia)
	end
	if runtime.questProvisionedVehicles ~= nil then
		-- deterministic: definition order, not pairs()
		local ordered = {}
		local steps = runtime.definition ~= nil and runtime.definition.steps or nil
		if type(steps) == "table" then
			for _, step in ipairs(steps) do
				local record = step ~= nil and step.id ~= nil and runtime.questProvisionedVehicles[step.id] or nil
				if record ~= nil and (record.iaVehicle ~= nil or record.vehicle ~= nil) then
					table.insert(ordered, record)
				end
			end
		end
		if #ordered == 0 then
			for _, record in pairs(runtime.questProvisionedVehicles) do
				if record ~= nil then
					table.insert(ordered, record)
				end
			end
		end
		for _, record in ipairs(ordered) do
			add(record.iaVehicle)
		end
	end
	-- Implements hitched to a borrowed machine are borrowed with it (a trailer on the truck, a
	-- header on the combine) and must return to their own slot too.
	if IABorrowAccess ~= nil and type(IABorrowAccess.forEachAttachedFleetIA) == "function" then
		local parents = {}
		for _, ia in ipairs(units) do
			table.insert(parents, ia)
		end
		for _, ia in ipairs(parents) do
			IAsafeCall("IAQuestBorrowReturn.forEachAttachedFleetIA",
				IABorrowAccess.forEachAttachedFleetIA, ia, function(childIa)
				add(childIa)
			end)
		end
	end
	return units
end

--- Register a fleet unit as borrowed by this run: reference-counted borrow access (R17) plus the
--- runtime lists (`questBorrowedVehicles` / `questBorrowedVehicle`). This is the bookkeeping the
--- character provisioner and attach handler share so early borrows and later attachment steps use
--- the same cleanup path. Idempotent, nil-safe.
function IAQuestBorrowReturn.registerBorrowedUnit(runtime, ia)
	if runtime == nil or ia == nil then
		return false, "quest runtime or fleet unit is nil"
	end
	local holderKey = "quest"
	if IAQuestManager ~= nil and type(IAQuestManager._questBorrowHolderKey) == "function" then
		holderKey = IAQuestManager:_questBorrowHolderKey(runtime)
	end
	if ia.vehicle == nil then
		return false, "fleet unit has no linked game vehicle"
	end
	if IABorrowAccess == nil then
		return false, "borrow access system unavailable"
	end
	if type(IABorrowAccess.isBorrowSystemActive) == "function"
		and not IABorrowAccess.isBorrowSystemActive() then
		return false, "borrow access is inactive"
	end
	local holderKeyText = tostring(holderKey or "anonymous")
	local holdersBefore = type(IABorrowAccess.getBorrowHolders) == "function"
		and IABorrowAccess.getBorrowHolders(ia.vehicle) or {}
	local hadHolder = holdersBefore[holderKeyText] == true
	local hadOtherHolder = false
	for key, held in pairs(holdersBefore) do
		if held == true and tostring(key) ~= holderKeyText then
			hadOtherHolder = true
			break
		end
	end
	local wasBorrowed = ia.isBorrowedByPlayer == true
	local acquiredWithHolderApi = false
	if type(IABorrowAccess.acquireBorrow) == "function" then
		local acquired, reason = IABorrowAccess.acquireBorrow(ia.vehicle, holderKey)
		if acquired ~= true then
			return false, reason or "fleet borrow could not be acquired"
		end
		acquiredWithHolderApi = true
	elseif type(IABorrowAccess.setBorrowedForGameVehicle) == "function" then
		local borrowed, reason = IABorrowAccess.setBorrowedForGameVehicle(ia.vehicle, true)
		if borrowed ~= true then
			return false, reason or "fleet borrow could not be applied"
		end
	else
		return false, "no fleet borrow method available"
	end
	local hasAccess = true
	if type(IABorrowAccess.hasPlayerBorrowAccess) == "function" then
		local ok, result = IAsafeCall("IAQuestBorrowReturn.hasPlayerBorrowAccess",
			IABorrowAccess.hasPlayerBorrowAccess, ia.vehicle)
		hasAccess = ok and result == true
	end
	if not hasAccess then
		if acquiredWithHolderApi and not hadHolder
			and type(IABorrowAccess.releaseBorrow) == "function" then
			IAsafeCall("IAQuestBorrowReturn.releaseBorrow",
				IABorrowAccess.releaseBorrow, ia.vehicle, holderKey)
			-- A legacy borrowed bit may predate holder tracking. Releasing this new holder
			-- would otherwise revoke that pre-existing grant when it was the only one.
			if wasBorrowed and not hadOtherHolder
				and type(IABorrowAccess.setBorrowedForGameVehicle) == "function"
				and ia.isBorrowedByPlayer ~= true then
				IAsafeCall("IAQuestBorrowReturn.setBorrowedForGameVehicle",
					IABorrowAccess.setBorrowedForGameVehicle, ia.vehicle, true)
			end
		elseif not acquiredWithHolderApi and not wasBorrowed
			and type(IABorrowAccess.setBorrowedForGameVehicle) == "function" then
			IAsafeCall("IAQuestBorrowReturn.setBorrowedForGameVehicle",
				IABorrowAccess.setBorrowedForGameVehicle, ia.vehicle, false)
		end
		return false, "fleet borrow was recorded but game vehicle has no player access"
	end
	runtime.questBorrowedVehicles = runtime.questBorrowedVehicles or {}
	local already = false
	for _, borrowed in ipairs(runtime.questBorrowedVehicles) do
		if borrowed == ia then
			already = true
			break
		end
	end
	if not already then
		table.insert(runtime.questBorrowedVehicles, ia)
	end
	runtime.questBorrowedVehicle = ia
	return true
end

--- Live world XZ of a fleet unit (engine root node first, wrapper position as fallback).
function IAQuestBorrowReturn.getUnitWorldPose(ia)
	if ia == nil then
		return nil
	end
	local gv = ia.vehicle
	if gv ~= nil and gv.rootNode ~= nil and getWorldTranslation ~= nil then
		local ok, x, y, z = IAsafeCall("IAQuestBorrowReturn.getVehiclePosition",
			getWorldTranslation, gv.rootNode)
		if ok and x ~= nil then
			-- Forward-vector heading: the Euler Y of getWorldRotation is mirrored beyond +/-90 deg.
			local ry = getNodeYawFromForward(gv.rootNode, ia.rotation or 0)
			return { x = x, y = y, z = z, rotationY = ry }
		end
	end
	if ia.positionX ~= nil and ia.positionZ ~= nil then
		return { x = ia.positionX, y = ia.positionY or 0, z = ia.positionZ, rotationY = ia.rotation or 0 }
	end
	return nil
end

function IAQuestBorrowReturn.distanceXZ(a, b)
	if a == nil or b == nil or a.x == nil or a.z == nil or b.x == nil or b.z == nil then
		return nil
	end
	local dx = a.x - b.x
	local dz = a.z - b.z
	return math.sqrt(dx * dx + dz * dz)
end

--- True while the player still has the unit under them: sitting in the borrowed vehicle, or towing
--- the borrowed implement/attachment. A returned unit only counts as handed back once the player
--- has left it (vehicle) or detached it (implement) — the same UX the park step completion now
--- enforces. Nil-safe in headless/test contexts (no local player).
function IAQuestBorrowReturn.isPlayerInUnit(runtime, ia)
	local gv = ia ~= nil and ia.vehicle or nil
	if gv == nil or g_localPlayer == nil or type(g_localPlayer.getCurrentVehicle) ~= "function" then
		return false
	end
	local okPlayer, playerVehicle = IAsafeCall("IAQuestBorrowReturn.getPlayerVehicle",
		g_localPlayer.getCurrentVehicle, g_localPlayer)
	if not okPlayer or playerVehicle == nil then
		return false
	end
	if playerVehicle == gv then
		return true
	end
	-- The player may be in the towing vehicle while the borrowed unit is still hitched behind it.
	if type(playerVehicle.getAttachedImplements) == "function" then
		local okList, list = IAsafeCall("IAQuestBorrowReturn.getAttachedImplements",
			playerVehicle.getAttachedImplements, playerVehicle)
		if okList and type(list) == "table" then
			for _, entry in pairs(list) do
				local obj = entry
				if type(entry) == "table" and entry.object ~= nil then
					obj = entry.object
				end
				if obj ~= nil and obj == gv then
					return true
				end
			end
		end
	end
	-- Root-vehicle comparison covers combinations where getCurrentVehicle returns a child node.
	if type(playerVehicle.getRootVehicle) == "function" then
		local okRoot, root = IAsafeCall("IAQuestBorrowReturn.getRootVehicle",
			playerVehicle.getRootVehicle, playerVehicle)
		if okRoot and root ~= nil and root == gv then
			return true
		end
	end
	return false
end

--- Return-marker heading correction for categories whose quest return box was reported as
--- half-turned. Display-only: the vehicle's real homebase parking yaw is not changed.
IAQuestBorrowReturn.RETURN_MARKER_HALF_TURN_CATEGORIES = {
	["slurry tank"] = true,
	["disc harrow"] = true,
	["cultivator"] = true,
}

--- The unit's ORIGINAL standing place as a pose: its `borrowReturnParkingPlaceId` slot (the same
--- pose the fieldwork borrow-return marker/teleport uses), else the pose recorded when the borrow
--- started. Returns nil for a unit that has neither (nothing to return to).
-- @return table|nil { x, y, z, rotationY, place, iaVehicle, borrowReturn = true }
function IAQuestBorrowReturn.getReturnPose(ia)
	if ia == nil then
		return nil
	end
	local place = nil
	local placeId = nil
	if IAEquipmentPresence ~= nil and IAEquipmentPresence.State ~= nil
		and type(IAEquipmentPresence.State.getReservedParkingPlaceId) == "function" then
		placeId = IAEquipmentPresence.State.getReservedParkingPlaceId(ia)
	end
	if placeId == nil then
		placeId = ia.borrowReturnParkingPlaceId
	end
	if placeId ~= nil and IANeighbours ~= nil and IANeighbours.places ~= nil then
		for _, candidate in ipairs(IANeighbours.places) do
			if candidate ~= nil and candidate.id ~= nil and tostring(candidate.id) == tostring(placeId) then
				place = candidate
				break
			end
		end
	end
	local pose = nil
	if IABorrowAccess ~= nil and type(IABorrowAccess.getReturnWorldPose) == "function" then
		local ok, x, z, builtPose = IAsafeCall("IAQuestBorrowReturn.getReturnWorldPose",
			IABorrowAccess.getReturnWorldPose, ia)
		if ok and x ~= nil and z ~= nil then
			pose = {
				x = x,
				y = (builtPose ~= nil and builtPose.y) or (place ~= nil and place.y) or 0,
				z = z,
				rotationY = (builtPose ~= nil and builtPose.rotation)
					or (builtPose ~= nil and builtPose.rotationY)
					or (place ~= nil and (place.rotation or place.rotationY))
					or 0,
			}
		end
	end
	if pose == nil then
		return nil
	end
	local category = string.lower(tostring(ia.category or ""))
	if IAQuestBorrowReturn.RETURN_MARKER_HALF_TURN_CATEGORIES[category] == true then
		local yaw = (tonumber(pose.rotationY) or 0) + math.pi
		while yaw > math.pi do yaw = yaw - 2 * math.pi end
		while yaw < -math.pi do yaw = yaw + 2 * math.pi end
		pose.rotationY = yaw
	end
	pose.place = place
	pose.iaVehicle = ia
	pose.borrowReturn = true
	return pose
end

--- Every held unit that has an original place to go back to.
function IAQuestBorrowReturn.collectReturnUnits(runtime)
	local result = {}
	for _, ia in ipairs(IAQuestBorrowReturn.collectUnits(runtime)) do
		local pose = IAQuestBorrowReturn.getReturnPose(ia)
		if pose ~= nil then
			table.insert(result, ia)
		end
	end
	return result
end

--- The step that hands a unit to the player: its `spawn_vehicle` provision record, else the
--- `attach_vehicle` step whose selector matches the unit. nil when the unit has no owning step
--- (e.g. a `vehicles_near_place` borrow).
function IAQuestBorrowReturn.unitHandoverStep(runtime, ia)
	local def = runtime ~= nil and runtime.definition or nil
	if def == nil or type(def.steps) ~= "table" or ia == nil then
		return nil
	end
	if runtime.questProvisionedVehicles ~= nil then
		for _, step in ipairs(def.steps) do
			local record = step ~= nil and step.id ~= nil and runtime.questProvisionedVehicles[step.id] or nil
			if record ~= nil and record.iaVehicle == ia then
				return step
			end
		end
	end
	for _, step in ipairs(def.steps) do
		if IAQuestBorrowReturn.isBorrowAttachStep(step) then
			local _, vehicleType, category = IAQuestBorrowReturn.stepSelector(step)
			if IAQuestBorrowReturn.matchesSelector(ia, vehicleType, category) then
				return step
			end
		end
	end
	return nil
end

--- True once the player has actually taken the unit over (its hand-over step completed). A unit
--- that the run merely reserved/provisioned up front is not "out" yet — e.g. the second tractor of
--- marcus_repair_marathon must not block parking the first one.
function IAQuestBorrowReturn.isUnitHandedOver(runtime, ia)
	local step = IAQuestBorrowReturn.unitHandoverStep(runtime, ia)
	if step == nil then
		return true
	end
	local states = runtime ~= nil and runtime.stepStates or nil
	return states ~= nil and step.id ~= nil and states[step.id] == "completed"
end

--- Held units that are still away from their own slot (the quest must not finish before each of
--- them is back). Units without a known return place cannot be required to return, and — unless
--- `includeNotHandedOver` is set — a unit the player has not taken over yet is ignored.
--- With `includeOccupied` a unit already inside the radius still counts as pending while the
--- player is sitting in it / still has it hitched: the park marker stays visible and the park
--- step cannot complete before the player leaves the vehicle (or detaches the implement).
-- @return table pending units, table detail entries { ia, pose, live, dist, handedOver }
function IAQuestBorrowReturn.collectPending(runtime, radiusM, includeNotHandedOver, includeOccupied)
	local radius = tonumber(radiusM) or IAQuestBorrowReturn.RETURN_RADIUS_M
	local pending, details = {}, {}
	for _, ia in ipairs(IAQuestBorrowReturn.collectReturnUnits(runtime)) do
		local pose = IAQuestBorrowReturn.getReturnPose(ia)
		local live = IAQuestBorrowReturn.getUnitWorldPose(ia)
		local dist = IAQuestBorrowReturn.distanceXZ(live, pose)
		local handedOver = IAQuestBorrowReturn.isUnitHandedOver(runtime, ia)
		table.insert(details, { ia = ia, pose = pose, live = live, dist = dist, handedOver = handedOver })
		local away = dist ~= nil and dist > radius
		local occupied = includeOccupied == true and IAQuestBorrowReturn.isPlayerInUnit(runtime, ia)
		if (includeNotHandedOver or handedOver) and (away or occupied) then
			table.insert(pending, ia)
		end
	end
	return pending, details
end

--- Resolve the unit a collect step (or the "go get it" goto before it) must point at.
function IAQuestBorrowReturn.collectTarget(runtime, step)
	if step == nil then
		return nil
	end
	local character, vehicleType, category = IAQuestBorrowReturn.stepSelector(step)
	if runtime ~= nil and runtime.questProvisionedVehicles ~= nil and step.id ~= nil then
		local record = runtime.questProvisionedVehicles[step.id]
		if record ~= nil and record.iaVehicle ~= nil then
			return record.iaVehicle
		end
	end
	-- A header convoy targets the header's paired trailer before considering other fleet units.
	-- Once a paired header is in the run, never silently substitute a same-category trailer.
	if lower(tostring(category or "")) == "cuttertrailers" then
		local headers = {}
		for _, questStep in ipairs(runtime ~= nil and runtime.definition ~= nil
			and runtime.definition.steps or {}) do
			local stepCategory = lower(tostring(questStep ~= nil
				and (questStep.attachmentCategory or questStep.category) or ""))
			if IAQuestBorrowReturn.isBorrowProvisionStep(questStep)
				and stepCategory == "header / cutter" then
				local record = runtime.questProvisionedVehicles ~= nil
					and runtime.questProvisionedVehicles[questStep.id] or nil
				if record ~= nil and record.iaVehicle ~= nil then
					table.insert(headers, record.iaVehicle)
				end
			end
		end
		if #headers == 0 then
			headers = IAQuestBorrowReturn.collectUnits(runtime)
		end
		for _, header in ipairs(headers) do
			local neighbour = header ~= nil and header.neighbour or nil
			local trailerExternalId = header ~= nil and header.headerTrailerExternalId or nil
			if IAQuestBorrowReturn.unitMatchesCharacter(header, character)
				and lower(tostring(header.category or "")) == "header / cutter"
				and trailerExternalId ~= nil and tostring(trailerExternalId) ~= "" then
				local paired, matches = nil, 0
				for _, candidate in pairs(neighbour ~= nil and neighbour.vehicles or {}) do
					if candidate ~= nil and tostring(candidate.externalId or "") == tostring(trailerExternalId)
						and IAQuestBorrowReturn.matchesSelector(candidate, vehicleType, category) then
						paired = candidate
						matches = matches + 1
					end
				end
				return matches == 1 and paired or nil
			end
		end
	end
	for _, ia in ipairs(IAQuestBorrowReturn.collectUnits(runtime)) do
		if IAQuestBorrowReturn.unitMatchesCharacter(ia, character)
			and IAQuestBorrowReturn.matchesSelector(ia, vehicleType, category) then
			return ia
		end
	end
	if IAQuestPositionResolver ~= nil and type(IAQuestPositionResolver.findNeighbourVehicle) == "function" then
		local _, free = IAQuestPositionResolver.findNeighbourVehicle(character, vehicleType, category, true)
		if free ~= nil then
			return free
		end
		local _, any = IAQuestPositionResolver.findNeighbourVehicle(character, vehicleType, category, false)
		return any
	end
	return nil
end

--- Keep the exact header/trailer pair used by an active header-workshop quest together.
--- The header wrapper's headerTrailerExternalId is the authoritative pairing key; categories and
--- neighbour scope are checked as well so a different header or trailer can never be substituted.
--- @return boolean attempted, string status, string|nil error
function IAQuestBorrowReturn.recoverPairedHeaderAttachment(runtime)
	if runtime == nil or runtime.status ~= "active" then
		return false, "not_applicable", nil
	end
	local steps = runtime.definition ~= nil and runtime.definition.steps or nil
	if type(steps) ~= "table" then
		return false, "not_applicable", nil
	end
	local headerStep = nil
	local hasTrailerStep = false
	for _, step in ipairs(steps) do
		local category = lower(tostring(step ~= nil and (step.attachmentCategory or step.category) or ""))
		if IAQuestBorrowReturn.isBorrowProvisionStep(step)
			and category == "header / cutter" then
			headerStep = step
		elseif IAQuestBorrowReturn.isBorrowAttachStep(step)
			and category == "cuttertrailers" then
			hasTrailerStep = true
		end
	end
	if headerStep == nil or not hasTrailerStep then
		return false, "not_applicable", nil
	end
	local record = runtime.questProvisionedVehicles ~= nil and runtime.questProvisionedVehicles[headerStep.id] or nil
	local headerIA = record ~= nil and record.iaVehicle or nil
	local header = headerIA ~= nil and (record.vehicle or headerIA.vehicle) or nil
	local neighbour = headerIA ~= nil and headerIA.neighbour or nil
	local expectedCharacter = headerStep.character
		or (runtime.definition ~= nil and runtime.definition.character or nil)
	if record == nil or headerIA == nil or header == nil or header.rootNode == nil or neighbour == nil then
		return false, "not_ready", nil
	end
	if lower(tostring(headerIA.category or "")) ~= "header / cutter" then
		return false, "failed", "provisioned unit is not the selected header/cutter"
	end
	if expectedCharacter ~= nil and tostring(neighbour.id) ~= tostring(expectedCharacter) then
		return false, "failed", "provisioned header belongs to a different neighbour"
	end
	local trailerExternalId = headerIA.headerTrailerExternalId
	if trailerExternalId == nil or tostring(trailerExternalId) == "" then
		local headerExternalId = headerIA.externalId
		if headerExternalId == nil or tostring(headerExternalId) == "" then
			return false, "failed", "header external id is unavailable to resolve its paired trailer"
		end
		for _, candidate in pairs(neighbour.vehicles or {}) do
			if candidate ~= nil and tostring(candidate.externalId or "") == tostring(headerExternalId) then
				trailerExternalId = candidate.headerTrailerExternalId
				break
			end
		end
	end
	if trailerExternalId == nil or tostring(trailerExternalId) == "" then
		return false, "failed", "paired trailer external id is unavailable"
	end
	local trailerIA, matches = nil, 0
	for _, candidate in pairs(neighbour.vehicles or {}) do
		if candidate ~= nil and candidate ~= headerIA
			and tostring(candidate.externalId or "") == tostring(trailerExternalId)
			and IAQuestBorrowReturn.matchesSelector(candidate, nil, "cutterTrailers") then
			trailerIA = candidate
			matches = matches + 1
		end
	end
	local trailer = trailerIA ~= nil and trailerIA.vehicle or nil
	if matches == 0 then
		return false, "not_ready", nil
	elseif matches ~= 1 then
		return false, "failed", "paired trailer external id is ambiguous"
	end
	if trailer == nil or trailer.rootNode == nil or trailerIA.isDeleted == true then
		return false, "not_ready", nil
	end

	local currentParent = nil
	if type(header.getAttacherVehicle) == "function" then
		local ok, parent = IAsafeCall("IAQuestBorrowReturn.getAttacherVehicle",
			header.getAttacherVehicle, header)
		if not ok then
			return false, "failed", "could not read header attachment state: " .. tostring(parent)
		end
		currentParent = parent
	else
		return false, "failed", "header attachment-state API is unavailable"
	end
	local attachedToTrailer = currentParent == trailer
	if not attachedToTrailer and type(trailer.getAttachedImplements) == "function" then
		local ok, attached = IAsafeCall("IAQuestBorrowReturn.getAttachedImplements",
			trailer.getAttachedImplements, trailer)
		if ok and type(attached) == "table" then
			for _, entry in pairs(attached) do
				local implement = type(entry) == "table" and entry.object or entry
				if implement == header then
					attachedToTrailer = true
					break
				end
			end
		end
	end
	if attachedToTrailer then
		return false, "already_attached", nil
	end

	local attachMethod = nil
	local jointErrors = {}
	if type(identifyAttachmentJointFront) == "function" then
		local ok, joint, index = IAsafeCall("IAQuestBorrowReturn.identifyFrontAttachmentJoint",
			identifyAttachmentJointFront, header, trailer)
		if ok and joint ~= nil and index ~= nil then
			attachMethod = "mech_attachFront"
		elseif not ok then
			jointErrors[#jointErrors + 1] = "front joint lookup failed: " .. tostring(joint)
		end
	end
	if attachMethod == nil and type(identifyAttachmentJoint) == "function" then
		local ok, joint, index = IAsafeCall("IAQuestBorrowReturn.identifyAttachmentJoint",
			identifyAttachmentJoint, header, trailer)
		if ok and joint ~= nil and index ~= nil then
			attachMethod = "mech_attachBack"
		elseif not ok then
			jointErrors[#jointErrors + 1] = "back joint lookup failed: " .. tostring(joint)
		end
	end
	if attachMethod == nil then
		local detail = #jointErrors > 0 and table.concat(jointErrors, "; ")
			or "no compatible attachment joint was found"
		return false, "failed", detail
	end
	if type(headerIA[attachMethod]) ~= "function" then
		return false, "failed", "selected header attachment method is unavailable"
	end
	local okAttach, attachResult, attachError = IAsafeCall("IAQuestBorrowReturn.attachBorrowedFleet",
		headerIA[attachMethod], headerIA, trailerIA)
	if not okAttach then
		return true, "failed", "header attachment method threw: " .. tostring(attachResult)
	end
	local verifyOk, verifiedParent = IAsafeCall("IAQuestBorrowReturn.verifyAttacherVehicle",
		header.getAttacherVehicle, header)
	if verifyOk and verifiedParent == trailer then
		return true, "attached", nil
	end
	if type(trailer.getAttachedImplements) == "function" then
		local listOk, attached = IAsafeCall("IAQuestBorrowReturn.getAttachedImplements",
			trailer.getAttachedImplements, trailer)
		if listOk and type(attached) == "table" then
			for _, entry in pairs(attached) do
				local implement = type(entry) == "table" and entry.object or entry
				if implement == header then
					return true, "attached", nil
				end
			end
		elseif not listOk then
			return true, "failed", "could not verify trailer attachments: " .. tostring(attached)
		end
	end
	if not verifyOk then
		return true, "failed", "could not verify header attachment after recovery: " .. tostring(verifiedParent)
	end
	if attachResult == false then
		return true, "failed", "header attachment method failed: " .. tostring(attachError)
	end
	return true, "failed", "attachment call completed but the paired header is still detached"
end

--- The unit a return step (park/detach) has to put back:
---   1. the unit this run provisioned for the closest preceding spawn_vehicle step (truck/tractor),
---   2. else a held unit matching the step's selector (the trailer/plough being detached),
---   3. else the held unit that is farthest away from its own slot (the one still to bring home).
function IAQuestBorrowReturn.returnStepTarget(runtime, step)
	local units = IAQuestBorrowReturn.collectReturnUnits(runtime)
	if #units == 0 then
		return nil
	end
	local def = runtime ~= nil and runtime.definition or nil
	local index = IAQuestBorrowReturn.stepIndex(def, step)
	if index ~= nil and type(def.steps) == "table" then
		for i = index - 1, 1, -1 do
			local previous = def.steps[i]
			if previous ~= nil and IAQuestBorrowReturn.isBorrowProvisionStep(previous)
				and runtime.questProvisionedVehicles ~= nil and previous.id ~= nil then
				local record = runtime.questProvisionedVehicles[previous.id]
				local unit = record ~= nil and record.iaVehicle or nil
				if unit ~= nil then
					for _, ia in ipairs(units) do
						if ia == unit then
							return ia
						end
					end
				end
			end
		end
	end
	local _, vehicleType, category = IAQuestBorrowReturn.stepSelector(step)
	if isNonEmpty(vehicleType) or isNonEmpty(category) then
		for _, ia in ipairs(units) do
			if IAQuestBorrowReturn.matchesSelector(ia, vehicleType, category) then
				return ia
			end
		end
	end
	local best, bestDist = nil, -1
	for _, ia in ipairs(units) do
		local dist = IAQuestBorrowReturn.distanceXZ(
			IAQuestBorrowReturn.getUnitWorldPose(ia), IAQuestBorrowReturn.getReturnPose(ia))
		if dist ~= nil and dist > bestDist then
			best, bestDist = ia, dist
		end
	end
	if best ~= nil and bestDist > IAQuestBorrowReturn.COLLECT_POSE_TOLERANCE_M then
		return best
	end
	return units[1]
end

--- The unit a "bring everything back" goto (the step right before a return step) should point at:
--- the provisioned machine first (that is what the player drives), else the return step's target.
function IAQuestBorrowReturn.returnGotoTarget(runtime, step)
	local def = runtime ~= nil and runtime.definition or nil
	local index = IAQuestBorrowReturn.stepIndex(def, step)
	if index ~= nil then
		local nextStep = IAQuestBorrowReturn.nextBlockingStep(def, index)
		local target = IAQuestBorrowReturn.returnStepTarget(runtime, nextStep or step)
		if target ~= nil then
			-- Prefer the machine the run provisioned if it is still away from its slot: that is the
			-- unit the marker should guide the player to.
			local pending = IAQuestBorrowReturn.collectPending(runtime)
			local pendingSet = {}
			for _, ia in ipairs(pending) do
				pendingSet[ia] = true
			end
			for _, ia in ipairs(IAQuestBorrowReturn.collectReturnUnits(runtime)) do
				if pendingSet[ia] and IAQuestBorrowReturn.isProvisionedUnit(runtime, ia) then
					return ia
				end
			end
			return target
		end
	end
	local pending = IAQuestBorrowReturn.collectPending(runtime)
	return pending[1]
end

function IAQuestBorrowReturn.isProvisionedUnit(runtime, ia)
	if runtime == nil or ia == nil or runtime.questProvisionedVehicles == nil then
		return false
	end
	local def = runtime.definition
	local steps = def ~= nil and def.steps or nil
	if type(steps) == "table" then
		for _, step in ipairs(steps) do
			local record = step ~= nil and step.id ~= nil and runtime.questProvisionedVehicles[step.id] or nil
			if record ~= nil and record.iaVehicle == ia then
				return true
			end
		end
	end
	return false
end

--- The unit a condition step (wash/repair/refuel/dirty/park checking) belongs to: the machine that
--- the nearest preceding borrow hand-over step gave to the player. Without this a two-machine quest
--- always operated on the first provisioned record (marcus_repair_marathon repaired machine #1
--- twice and never touched the second tractor).
-- @return table|nil the unit record { vehicle = engineVehicle, iaVehicle = IANeighbourVehicle|nil }
function IAQuestBorrowReturn.getStepVehicle(runtime, step)
	if runtime == nil or runtime.definition == nil or step == nil then
		return nil
	end
	local def = runtime.definition
	local index = IAQuestBorrowReturn.stepIndex(def, step)
	if index == nil then
		return nil
	end
	for i = index, 1, -1 do
		local candidate = def.steps[i]
		if candidate ~= nil and IAQuestBorrowReturn.isBorrowCollectStep(candidate) then
			local record = candidate.id ~= nil and runtime.questProvisionedVehicles ~= nil
				and runtime.questProvisionedVehicles[candidate.id] or nil
			if record ~= nil and record.iaVehicle ~= nil then
				return { vehicle = record.iaVehicle.vehicle, iaVehicle = record.iaVehicle, stepId = candidate.id }
			end
			if record ~= nil and record.vehicle ~= nil then
				return { vehicle = record.vehicle, iaVehicle = nil, stepId = candidate.id }
			end
			local _, vehicleType, category = IAQuestBorrowReturn.stepSelector(candidate)
			if isNonEmpty(vehicleType) or isNonEmpty(category) then
				local unit = IAQuestBorrowReturn.collectTarget(runtime, candidate)
				if unit ~= nil then
					return { vehicle = unit.vehicle, iaVehicle = unit, stepId = candidate.id }
				end
			end
		end
		-- A `vehicles_near_place` hand-over is the borrow for combine+header convoys.
		if candidate ~= nil and candidate.type == "vehicles_near_place" and candidate.vehicles ~= nil then
			for _, selector in ipairs(candidate.vehicles) do
				local unit = IAQuestBorrowReturn.collectTarget(runtime, {
					character = selector.character or candidate.character,
					vehicleType = selector.vehicleType or selector.type,
					attachmentCategory = selector.attachmentCategory or selector.category,
				})
				if unit ~= nil then
					return { vehicle = unit.vehicle, iaVehicle = unit, stepId = candidate.id }
				end
			end
		end
	end
	return nil
end

--- True once the run is in its return phase (the current step is a return step or a goto directly
--- before one). The square markers and the per-item map markers appear from then on.
function IAQuestBorrowReturn.isReturnPhase(runtime)
	local def = runtime ~= nil and runtime.definition or nil
	local current = runtime ~= nil and type(runtime.getCurrentStep) == "function" and runtime:getCurrentStep() or nil
	if def == nil or current == nil then
		return false
	end
	if IAQuestBorrowReturn.isReturnStep(current) then
		return true
	end
	if current.type == "goto" then
		local nextStep = IAQuestBorrowReturn.nextBlockingStep(def, IAQuestBorrowReturn.stepIndex(def, current))
		return nextStep ~= nil and IAQuestBorrowReturn.isReturnStep(nextStep)
	end
	return false
end

-- ---------------------------------------------------------------------------
-- Collect-pose regression check (acceptance 2)
-- ---------------------------------------------------------------------------

--- A collect step's marker must sit on the borrowed unit, never on an empty parking slot.
--- `position.selector == "neighbourVehicle"` guarantees that by construction (same resolver the
--- provisioning uses); any other selector for a collect leg is a content defect that the audit
--- (`borrow_collect_marker_not_unit_pose`) blocks. This runtime check records the deviation on the
--- run (and logs it once) so a regression is observable in a playtest log even if the XML slips
--- through.
-- @return number|nil distance in metres between the step's authored pose and the unit's pose
function IAQuestBorrowReturn.verifyCollectPose(runtime, step, context)
	if runtime == nil or step == nil or step.position == nil then
		return nil
	end
	if tostring(step.position.selector or "") == "neighbourVehicle" then
		return 0
	end
	local unit = IAQuestBorrowReturn.collectTarget(runtime, step)
	if unit == nil or IAQuestPositionResolver == nil or type(IAQuestPositionResolver.new) ~= "function" then
		return nil
	end
	local resolver = IAQuestPositionResolver.new()
	local ok, pose = IAsafeCall("IAQuestBorrowReturn.resolvePosition",
		resolver.resolve, resolver, step.position, context)
	if not ok or pose == nil then
		return nil
	end
	local dist = IAQuestBorrowReturn.distanceXZ(pose, IAQuestBorrowReturn.getUnitWorldPose(unit))
	if dist == nil then
		return nil
	end
	if dist > IAQuestBorrowReturn.COLLECT_POSE_TOLERANCE_M then
		runtime.iaBorrowCollectPoseMismatch = runtime.iaBorrowCollectPoseMismatch or {}
		local key = tostring(step.id or "?")
		if runtime.iaBorrowCollectPoseMismatch[key] == nil then
			runtime.iaBorrowCollectPoseMismatch[key] = dist
			IAprintDebug("IAQuestBorrowReturn.verifyCollectPose", string.format(
				"IAQuestBorrowReturn: collect pose of quest '%s' step '%s' is %.1f m away from the borrowed unit — use <position selector=\"neighbourVehicle\">",
				tostring(runtime.id or "?"), key, dist))
		end
	end
	return dist
end

-- ---------------------------------------------------------------------------
-- Trailer / implement emptying (acceptance 3)
-- ---------------------------------------------------------------------------

--- Compact read-only fill snapshot (evidence + pre-borrow state in the log).
function IAQuestBorrowReturn.snapshotFillState(vehicle)
	if vehicle == nil or type(vehicle.getFillUnits) ~= "function" then
		return nil
	end
	local ok, units = IAsafeCall("IAQuestBorrowReturn.getFillUnits", vehicle.getFillUnits, vehicle)
	if not ok or type(units) ~= "table" then
		return nil
	end
	local snapshot = {}
	for index = 1, #units do
		local level, fillType = nil, nil
		if type(vehicle.getFillUnitFillLevel) == "function" then
			local okLevel, value = IAsafeCall("IAQuestBorrowReturn.getFillUnitFillLevel", function()
				return vehicle:getFillUnitFillLevel(index)
			end)
			if okLevel then
				level = tonumber(value)
			end
		end
		if type(vehicle.getFillUnitFillType) == "function" then
			local okType, value = IAsafeCall("IAQuestBorrowReturn.getFillUnitFillType", function()
				return vehicle:getFillUnitFillType(index)
			end)
			if okType then
				fillType = value
			end
		end
		table.insert(snapshot, { index = index, level = level, fillType = fillType })
	end
	return snapshot
end

-- Propulsion/consumable fill types that must survive the borrow-empty. `emptyAllFillUnits()` also
-- clears these, and `IANeighbourVehicle:emptyFillUnits()` only refills diesel — so a returned
-- electric car used to end up with 0 charge and a diesel car with a full tank instead of the level
-- it had when the player handed it back.
local PROPULSION_FILL_TYPE_TOKENS = { "diesel", "electric", "methan", "def", "adblue" }

local function fillTypeName(fillTypeIndex)
	if fillTypeIndex == nil or g_fillTypeManager == nil or g_fillTypeManager.indexToFillType == nil then
		return nil
	end
	local desc = g_fillTypeManager.indexToFillType[fillTypeIndex]
	if desc ~= nil and desc.name ~= nil then
		return tostring(desc.name)
	end
	return nil
end

local function isPropulsionFillTypeIndex(fillTypeIndex)
	local name = fillTypeName(fillTypeIndex)
	if name == nil then
		return false
	end
	local lowered = string.lower(name)
	for _, token in ipairs(PROPULSION_FILL_TYPE_TOKENS) do
		if string.find(lowered, token, 1, true) ~= nil then
			return true
		end
	end
	return false
end

--- Restore one fill-unit level through the verified FillUnit delta API (no setFillUnitFillLevel in
--- FS25). Handles the fill-type change `emptyAllFillUnits` can cause (a unit emptied to UNKNOWN).
local function restoreFillUnitLevel(gv, snapshot)
	if gv == nil or snapshot == nil or snapshot.index == nil or snapshot.level == nil then
		return false
	end
	if type(gv.getFillUnitFillLevel) ~= "function" or type(gv.addFillUnitFillLevel) ~= "function" then
		return false
	end
	local okCurrent, current = IAsafeCall("IAQuestBorrowReturn.getFillUnitFillLevel",
		gv.getFillUnitFillLevel, gv, snapshot.index)
	if not okCurrent or current == nil then
		return false
	end
	local delta = tonumber(snapshot.level) - tonumber(current)
	if math.abs(delta) < 0.001 then
		return true
	end
	local fillTypeIndex = snapshot.fillType
	if fillTypeIndex == nil and type(gv.getFillUnitFillType) == "function" then
		local okFt, value = IAsafeCall("IAQuestBorrowReturn.getFillUnitFillType",
			gv.getFillUnitFillType, gv, snapshot.index)
		if okFt then
			fillTypeIndex = value
		end
	end
	if fillTypeIndex == nil and type(gv.getFillUnitLastValidFillType) == "function" then
		local okLast, value = IAsafeCall("IAQuestBorrowReturn.getLastValidFillType",
			gv.getFillUnitLastValidFillType, gv, snapshot.index)
		if okLast then
			fillTypeIndex = value
		end
	end
	if fillTypeIndex == nil then
		return false
	end
	local farmId = nil
	if type(gv.getOwnerFarmId) == "function" then
		local okFarm, value = IAsafeCall("IAQuestBorrowReturn.getVehicleOwnerFarmId",
			gv.getOwnerFarmId, gv)
		if okFarm then
			farmId = value
		end
	end
	if farmId == nil then
		farmId = 1
	end
	local toolType = (ToolType ~= nil and ToolType.UNDEFINED) or 0
	local ok = IAsafeCall("IAQuestBorrowReturn.addFillUnitFillLevel",
		gv.addFillUnitFillLevel, gv, farmId, snapshot.index, delta, fillTypeIndex, toolType, nil)
	return ok
end

--- Empty one borrowed unit's fill units (delegates to IANeighbourVehicle:emptyFillUnits, which
--- clears every fill unit and refills diesel so the machine stays drivable). R23 M5: propulsion
--- fill units are snapshotted before the empty and restored afterwards, so a returned character
--- vehicle keeps the fuel/charge state it had when it was handed back.
function IAQuestBorrowReturn.emptyUnit(ia)
	if ia == nil then
		return false
	end
	local gv = ia.vehicle
	local fuelSnapshot = {}
	if gv ~= nil and type(gv.getFillUnits) == "function" and type(gv.getFillUnitFillLevel) == "function" then
		local okUnits, units = IAsafeCall("IAQuestBorrowReturn.getFillUnits", gv.getFillUnits, gv)
		if okUnits and type(units) == "table" then
			for index, unit in ipairs(units) do
				if unit ~= nil then
					local fillType = unit.fillType
					if fillType == nil and type(gv.getFillUnitFillType) == "function" then
						local okFt, value = IAsafeCall("IAQuestBorrowReturn.getFillUnitFillType",
							gv.getFillUnitFillType, gv, index)
						if okFt then
							fillType = value
						end
					end
					if isPropulsionFillTypeIndex(fillType) then
						local okLevel, level = IAsafeCall("IAQuestBorrowReturn.getFillUnitFillLevel",
							gv.getFillUnitFillLevel, gv, index)
						if okLevel and level ~= nil then
							table.insert(fuelSnapshot, {
								index = index,
								fillType = fillType,
								level = tonumber(level),
							})
						end
					end
				end
			end
		end
	end

	local ok = false
	if type(ia.emptyFillUnits) == "function" then
		ok = IAsafeCall("IAQuestBorrowReturn.emptyFillUnits", ia.emptyFillUnits, ia)
	elseif gv ~= nil and type(gv.emptyAllFillUnits) == "function" then
		ok = IAsafeCall("IAQuestBorrowReturn.emptyAllFillUnits", function()
			gv:emptyAllFillUnits()
		end)
	end

	if gv ~= nil then
		for _, snapshot in ipairs(fuelSnapshot) do
			restoreFillUnitLevel(gv, snapshot)
		end
	end
	return ok
end

--- Empty the fill units of every unit a run borrowed. Called when the run ends (completed,
--- cancelled, failed or reset) — never while the quest's own load step is still ahead of the
--- player, so a quest that asks the player to load a trailer still starts from an empty trailer.
-- @return table { units = n, emptied = n, details = {...} }
function IAQuestBorrowReturn.emptyBorrowedFillUnits(runtime, reason)
	local result = { units = 0, emptied = 0, details = {} }
	if runtime == nil then
		return result
	end
	for _, ia in ipairs(IAQuestBorrowReturn.collectUnits(runtime)) do
		result.units = result.units + 1
		if ia.vehicle ~= nil then
			local before = IAQuestBorrowReturn.snapshotFillState(ia.vehicle)
			if IAQuestBorrowReturn.emptyUnit(ia) then
				result.emptied = result.emptied + 1
			end
			local after = IAQuestBorrowReturn.snapshotFillState(ia.vehicle)
			table.insert(result.details, {
				uniqueId = ia.uniqueId,
				before = before,
				after = after,
			})
			IAprintDebug("IAQuestBorrowReturn.emptyBorrowedFillUnits()", string.format(
				"quest '%s' (%s): emptied uid=%s", tostring(runtime.id or "?"), tostring(reason or "end"),
				tostring(ia.uniqueId)), ia.neighbour, ia, nil)
		end
	end
	return result
end

-- ---------------------------------------------------------------------------
-- Square return markers + per-item map markers (acceptance 4)
-- ---------------------------------------------------------------------------

--- World position used for the debug marker (terrain height when the place has no Y).
local function markerY(pose)
	if pose == nil then
		return 0
	end
	local y = tonumber(pose.y)
	if (y == nil or y == 0) and pose.x ~= nil and pose.z ~= nil
		and g_terrainNode ~= nil and getTerrainHeightAtWorldPos ~= nil then
		local ok, terrainY = IAsafeCall("IAQuestBorrowReturn.getTerrainHeight",
			getTerrainHeightAtWorldPos, g_terrainNode, pose.x, 0, pose.z)
		if ok and terrainY ~= nil then
			y = terrainY
		end
	end
	return (y or 0) + 0.25
end

local function unitLabel(ia)
	if IAMissionBorrow ~= nil and type(IAMissionBorrow.resolveBorrowedVehicleDisplayName) == "function" then
		local ok, name = IAsafeCall("IAQuestBorrowReturn.resolveBorrowedVehicleDisplayName",
			IAMissionBorrow.resolveBorrowedVehicleDisplayName, ia)
		if ok and name ~= nil and tostring(name) ~= "" then
			return tostring(name)
		end
	end
	if ia ~= nil then
		return tostring(ia.vehicleName or ia.name or ia.xmlFilename or "borrowed vehicle")
	end
	return "borrowed vehicle"
end

--- Build one square (4-corner box) per pending unit's original slot — the same geometry the
--- fieldwork borrow-return draws (IAHelper_computePlaceDebugBoxCorners).
-- @return table boxes { label, centerX, centerY, centerZ, corners }
function IAQuestBorrowReturn.buildReturnMarkers(runtime)
	local boxes = {}
	if runtime == nil or IAHelper_computePlaceDebugBoxCorners == nil then
		return boxes
	end
	-- R23 M5: keep the square visible while the player is still sitting in the handed-over unit
	-- (or still has the implement hitched), even when the unit already stands inside the radius.
	local pending = IAQuestBorrowReturn.collectPending(runtime, nil, false, true)
	local seen = {}
	for _, ia in ipairs(pending) do
		local pose = IAQuestBorrowReturn.getReturnPose(ia)
		if pose ~= nil and pose.x ~= nil and pose.z ~= nil then
			local place = pose.place
			local key = place ~= nil and place.id ~= nil and ("place_" .. tostring(place.id))
				or string.format("pos_%.1f_%.1f", pose.x, pose.z)
			if seen[key] ~= true then
				seen[key] = true
				local y = markerY(pose)
				local corners = IAHelper_computePlaceDebugBoxCorners(
					pose.x, y, pose.z, pose.rotationY or 0,
					place == nil or place.withVehicle == true,
					place ~= nil and place.withAttachment == true,
					place ~= nil and place.sizeType or nil, 0.25)
				if corners ~= nil then
					table.insert(boxes, {
						label = unitLabel(ia),
						centerX = pose.x,
						centerY = y,
						centerZ = pose.z,
						corners = corners,
					})
				end
			end
		end
	end
	return boxes
end

--- Draw the square markers as neutral-grey line segments (+ one label per item), within the same
--- 50 m range the fieldwork boxes use.
function IAQuestBorrowReturn.drawReturnMarkers(runtime)
	if runtime == nil or drawDebugLine == nil then
		return 0
	end
	local boxes = IAQuestBorrowReturn.buildReturnMarkers(runtime)
	if #boxes == 0 then
		return 0
	end
	local refX, refY, refZ = nil, nil, nil
	if g_localPlayer ~= nil then
		local vehicle = type(g_localPlayer.getCurrentVehicle) == "function" and g_localPlayer:getCurrentVehicle() or nil
		if vehicle ~= nil and vehicle.rootNode ~= nil and entityExists ~= nil and entityExists(vehicle.rootNode) then
			refX, refY, refZ = getWorldTranslation(vehicle.rootNode)
		end
		if refX == nil and type(g_localPlayer.getPosition) == "function" then
			refX, refY, refZ = g_localPlayer:getPosition()
		end
	end
	local rangeSq = IAQuestBorrowReturn.MARKER_DRAW_RANGE_M * IAQuestBorrowReturn.MARKER_DRAW_RANGE_M
	local drawn = 0
	for _, box in ipairs(boxes) do
		local inRange = true
		if refX ~= nil and box.centerX ~= nil and box.centerZ ~= nil then
			local dx = box.centerX - refX
			local dy = (box.centerY or 0) - (refY or 0)
			local dz = box.centerZ - refZ
			inRange = (dx * dx + dy * dy + dz * dz) <= rangeSq
		end
		if inRange then
			drawn = drawn + 1
			local n = #box.corners
			for i = 1, n do
				local a = box.corners[i]
				local b = box.corners[(i % n) + 1]
				if a ~= nil and b ~= nil then
					drawDebugLine(a.x, a.y, a.z, 50, 50, 50, b.x, b.y, b.z, 50, 50, 50)
				end
			end
			if box.label ~= nil and box.label ~= "" and Utils ~= nil
				and type(Utils.renderTextAtWorldPosition) == "function" and getCorrectTextSize ~= nil then
				Utils.renderTextAtWorldPosition(box.centerX, (box.centerY or 0) + 0.25, box.centerZ, box.label,
					getCorrectTextSize(0.012), 0)
			end
		end
	end
	return drawn
end

--- Per-item map marker on the original slot while the return is outstanding. Reuses the
--- fieldwork borrow-yard hotspot (one icon per place, reference-counted per unit).
function IAQuestBorrowReturn.syncMapMarkers(runtime, show)
	if IABorrowAccess == nil then
		return
	end
	for _, ia in ipairs(IAQuestBorrowReturn.collectReturnUnits(runtime)) do
		local neighbour = ia.neighbour
		local name = neighbour ~= nil and neighbour.name or nil
		if show and type(IABorrowAccess.ensureBorrowYardMapHotspotForIA) == "function" then
			IAsafeCall("IAQuestBorrowReturn.ensureBorrowYardMapHotspot",
				IABorrowAccess.ensureBorrowYardMapHotspotForIA, ia, name)
		elseif type(IABorrowAccess.releaseBorrowYardMapHotspotForIA) == "function" then
			IAsafeCall("IAQuestBorrowReturn.releaseBorrowYardMapHotspot",
				IABorrowAccess.releaseBorrowYardMapHotspotForIA, ia)
		end
	end
end

return IAQuestBorrowReturn
