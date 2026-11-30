--
-- FS25 - InteractiveNeighbours - Quest Step Handlers
--
-- @Interface: 1.0.0.0
-- @Author: AirFoxTwo
-- @Date: 02.10.2026
-- @Version: 1.0.0.0
-- Pure step behavior checkers. They validate a step's semantic goal and report
-- whether the step has been processed / fulfilled without touching quest state
-- machines, UI, rewards, or savegame logic.

IAQuestStepHandlers = {}

--- Distance (m) within which a vehicle counts as parked at its resolved parking pose.
IAQuestStepHandlers.PARK_DISTANCE_M = 8
--- Default real seconds a `check` step must hold still at the target before it completes.
IAQuestStepHandlers.CHECK_DEFAULT_DURATION_SEC = 4
--- R24: default distance (m) a `run_distance` step requires when the step names no distance.
IAQuestStepHandlers.RUN_DISTANCE_DEFAULT_M = 2000
--- R24: a single-update position delta above this is a teleport / test jump, not a walked step.
IAQuestStepHandlers.RUN_DISTANCE_MAX_STEP_M = 40
--- R24: distance (m) between two debug progress lines of a `run_distance` step.
IAQuestStepHandlers.RUN_DISTANCE_LOG_STEP_M = 250

local function _asLower(value)
	return IAHelper_lowerString(value)
end

local function _distanceToPose(positionA, positionB)
	if positionA == nil or positionB == nil then
		return nil
	end
	local dx = (positionA.x or 0) - (positionB.x or 0)
	local dz = (positionA.z or 0) - (positionB.z or 0)
	return math.sqrt(dx * dx + dz * dz)
end

local function _resolveStepPose(step, context)
	if step == nil then
		return nil, "step is nil"
	end
	if IAQuestPositionResolver ~= nil and type(IAQuestPositionResolver.new) == "function" then
		local resolver = IAQuestPositionResolver.new()
		if step.position ~= nil then
			local pose, err = resolver:resolve(step.position, context)
			if pose ~= nil then
				return pose, nil
			end
			if err ~= nil then
				return nil, err
			end
		end
	end
	if context ~= nil then
		if context.targetPosition ~= nil then
			return context.targetPosition, nil
		end
		if context.stepPosition ~= nil then
			return context.stepPosition, nil
		end
		if context.goalPosition ~= nil then
			return context.goalPosition, nil
		end
	end
	return nil, "position could not be resolved"
end

--- Resolve a step position with the quest runtime attached, so owner-scoped selectors work even
--- when the caller's context is minimal (e.g. direct handler tests).
local function _resolvePositionWithRuntime(position, runtime, context)
	if position == nil or IAQuestPositionResolver == nil or type(IAQuestPositionResolver.new) ~= "function" then
		return nil
	end
	local resolveContext = context
	if resolveContext == nil or resolveContext.questRuntime == nil then
		resolveContext = {}
		if context ~= nil then
			for key, value in pairs(context) do
				resolveContext[key] = value
			end
		end
		resolveContext.questRuntime = runtime
	end
	local resolver = IAQuestPositionResolver.new()
	return resolver:resolve(position, resolveContext)
end

--- Parking pose of the quest giver's own homebase (a `park_vehicle` step without a <position>).
--- The resolver scopes `character_homebase` to the run's owning character, so this never resolves
--- to another neighbour's yard.
local function _resolveOwningHomebasePose(runtime, context)
	return _resolvePositionWithRuntime({
		selector = "placeType",
		placeType = "character_homebase",
		minPlaceSize = "vehicle",
	}, runtime, context)
end

--- World pose of the previous non-background travel step (goto / deliver_vehicle / …), i.e. the
--- place the vehicle was just brought to. A `park_vehicle` step without its own <position> parks
--- there — at the giver's homebase for return quests, at the dealer/workshop for delivery quests.
local function _resolvePreviousTravelPose(runtime, context)
	local definition = runtime ~= nil and runtime.definition or nil
	local index = runtime ~= nil and runtime.currentStepIndex or nil
	if definition == nil or type(definition.steps) ~= "table" or index == nil or index <= 1 then
		return nil
	end
	for i = index - 1, 1, -1 do
		local previous = definition.steps[i]
		if previous ~= nil and not previous.background then
			if previous.type == "goto" or previous.type == "deliver_vehicle"
				or previous.type == "vehicles_near_place" or previous.type == "detach_vehicle" then
				return _resolvePositionWithRuntime(previous.position, runtime, context)
			end
			return nil
		end
	end
	return nil
end

--- World XZ pose of an engine vehicle (uses rootNode when there is no plain .position field).
local function _getVehicleWorldPose(vehicle)
	if vehicle == nil then
		return nil
	end
	if vehicle.position ~= nil then
		return vehicle.position
	end
	if vehicle.rootNode ~= nil and getWorldTranslation ~= nil then
		local ok, x, y, z = IAsafeCall("IAQuestStepHandlers.getVehiclePosition",
			getWorldTranslation, vehicle.rootNode)
		if ok and x ~= nil then
			return { x = x, y = y or 0, z = z }
		end
	end
	return nil
end

--- True while the vehicle still exists in the world (engine vehicles report `isDeleted`).
local function _isVehicleAlive(vehicle)
	if vehicle == nil then
		return false
	end
	if vehicle.isDeleted == true then
		return false
	end
	return true
end

--- Machine a `deliver_vehicle` step has to bring to its pose. Order: the run's own target vehicle
--- (`IAQuestManager` publishes it from the provisioned / borrowed unit), the player's current
--- vehicle, then the run's provisioned vehicle records in authored step order (the
--- `spawn_vehicle` convention used elsewhere in this file) and finally any borrowed/reserved unit.
--- The FIRST candidate that really exists in the world wins: a delivery is about THE machine, not
--- about whichever quest vehicle happens to stand near the pose (a loan package spawns several
--- units at the dealer, and only the delivered one may count).
local function _resolveDeliverVehicle(step, runtime, context)
	local candidates, seen = {}, {}
	local function add(vehicle)
		if vehicle ~= nil and not seen[vehicle] then
			seen[vehicle] = true
			table.insert(candidates, vehicle)
		end
	end
	if context ~= nil then
		add(context.questTargetVehicle)
		add(context.vehicle)
		add(context.currentVehicle)
		add(context.targetVehicle)
		add(context.deliveredVehicle)
	end
	if runtime ~= nil and type(runtime.questProvisionedVehicles) == "table" then
		local refs, seenRefs = {}, {}
		local function addRef(ref)
			if ref ~= nil and not seenRefs[ref] and runtime.questProvisionedVehicles[ref] ~= nil then
				seenRefs[ref] = true
				table.insert(refs, ref)
			end
		end
		addRef(step ~= nil and step.vehicleRef or nil)
		addRef(step ~= nil and step.id or nil)
		-- Deterministic order (authored step order) instead of pairs() hash order.
		if runtime.definition ~= nil and type(runtime.definition.steps) == "table" then
			for _, defStep in ipairs(runtime.definition.steps) do
				addRef(defStep ~= nil and defStep.id or nil)
			end
		end
		for _, ref in ipairs(refs) do
			local record = runtime.questProvisionedVehicles[ref]
			if record ~= nil then
				add(record.vehicle)
				if record.iaVehicle ~= nil then
					add(record.iaVehicle.vehicle)
				end
				if type(record.vehicles) == "table" then
					for _, vehicle in ipairs(record.vehicles) do
						add(vehicle)
					end
				end
			end
		end
	end
	if runtime ~= nil then
		add(runtime.questBorrowedVehicle ~= nil and runtime.questBorrowedVehicle.vehicle or nil)
		if type(runtime.questReservedVehicles) == "table" then
			for _, ia in ipairs(runtime.questReservedVehicles) do
				add(ia ~= nil and ia.vehicle or nil)
			end
		end
	end
	for _, vehicle in ipairs(candidates) do
		if _isVehicleAlive(vehicle) and _getVehicleWorldPose(vehicle) ~= nil then
			return vehicle
		end
	end
	return candidates[1]
end

--- World XZ pose of a provisioned quest item. Items are engine vehicles (rootNode), physics
--- objects / props (nodeId) or loose raw node ids (numbers, e.g. logs).
local function _getQuestItemPose(item)
	if item == nil then
		return nil
	end
	if type(item) == "number" then
		if entityExists ~= nil and not entityExists(item) then
			return nil
		end
		if getWorldTranslation ~= nil then
			local ok, x, y, z = IAsafeCall("IAQuestStepHandlers.getItemPosition",
				getWorldTranslation, item)
			if ok and x ~= nil then
				return { x = x, y = y or 0, z = z }
			end
		end
		return nil
	end
	if item.isDeleted == true then
		return nil
	end
	if item.position ~= nil and item.position.x ~= nil and item.position.z ~= nil then
		return item.position
	end
	local node = item.rootNode or item.nodeId
	if node == nil then
		return nil
	end
	if entityExists ~= nil and not entityExists(node) then
		return nil
	end
	if getWorldTranslation ~= nil then
		local ok, x, y, z = IAsafeCall("IAQuestStepHandlers.getNodePosition",
			getWorldTranslation, node)
		if ok and x ~= nil then
			return { x = x, y = y or 0, z = z }
		end
	end
	return nil
end

local function _resolveCurrentPosition(context)
	if context == nil then
		return nil
	end
	if context.currentPosition ~= nil then
		return context.currentPosition
	end
	if context.playerPosition ~= nil then
		return context.playerPosition
	end
	if context.vehicle ~= nil and type(context.vehicle.getPosition) == "function" then
		return context.vehicle:getPosition()
	end
	if context.vehicle ~= nil and context.vehicle.position ~= nil then
		return context.vehicle.position
	end
	if context.actorPosition ~= nil then
		return context.actorPosition
	end
	if context.position ~= nil then
		return context.position
	end
	return nil
end

--- R24: true while the local player is on foot (a `run_distance` step must not count a car ride).
--- Nil-safe: an unknown vehicle state counts as "on foot", so unit tests without a player work.
local function _isPlayerOnFoot(context)
	if context ~= nil and (context.currentVehicle ~= nil or context.vehicle ~= nil) then
		return false
	end
	if g_localPlayer ~= nil and type(g_localPlayer.getCurrentVehicle) == "function" then
		local ok, vehicle = IAsafeCall("IAQuestStepHandlers.getPlayerVehicle",
			g_localPlayer.getCurrentVehicle, g_localPlayer)
		if ok and vehicle ~= nil then
			return false
		end
	end
	return true
end

--- Monotonic in-game hours (same clock as IAQuestManager:_currentGameHours), or nil.
local function _getGameHoursNow(context)
	if context ~= nil and context.currentGameHours ~= nil then
		return tonumber(context.currentGameHours)
	end
	if getCurrentGameHours ~= nil then
		local ok, hours = IAsafeCall("IAQuestStepHandlers.getCurrentGameHours", getCurrentGameHours)
		if ok and hours ~= nil then
			return hours
		end
	end
	return nil
end

--- Real-world seconds since mission start (g_time is unscaled), or nil.
local function _getRealSecondsNow(context)
	if g_time ~= nil then
		return tonumber(g_time)
	end
	if context ~= nil and context.time ~= nil then
		return tonumber(context.time) / 1000
	end
	return nil
end

--- Current calendar month 1-12 (IAHelper.getEnvironmentMonth1to12), or nil.
local function _getMonth1to12(context)
	if getEnvironmentMonth1to12 ~= nil then
		local ok, month = IAsafeCall("IAQuestStepHandlers.getCurrentMonth", getEnvironmentMonth1to12)
		if ok and month ~= nil then
			return tonumber(month)
		end
	end
	if context ~= nil and context.currentMonth ~= nil then
		return tonumber(context.currentMonth)
	end
	return nil
end

IAQuestStepHandlers["goto"] = function(step, runtime, context)
	if step == nil then
		return { handled = false, fulfilled = false, reason = "step is nil" }
	end
	-- R24: merge with feature/charakter_animation later (follow path + facing next waypoint, no animation)
	-- Continues a follow session a `run_distance` step opened (Kyle walks home behind the player).
	-- No-op without a session, so every other goto step is unaffected.
	if IAQuestFollow ~= nil and type(IAQuestFollow.tick) == "function" then
		IAQuestFollow.tick(step, runtime, context, false)
	end
	local pose, poseErr = nil, nil
	-- R18: the "bring it back" goto of a borrow quest leads to the borrowed unit's own original
	-- slot, exactly like the park/detach step that follows it (the XML keeps a readable
	-- character_homebase selector; the runtime knows the real slot).
	if runtime ~= nil and IAQuestBorrowReturn ~= nil and runtime.definition ~= nil then
		local index = IAQuestBorrowReturn.stepIndex(runtime.definition, step)
		local nextStep = IAQuestBorrowReturn.nextBlockingStep(runtime.definition, index)
		if nextStep ~= nil and IAQuestBorrowReturn.isReturnStep(nextStep) then
			local unit = IAQuestBorrowReturn.returnGotoTarget(runtime, step)
			pose = unit ~= nil and IAQuestBorrowReturn.getReturnPose(unit) or nil
		end
	end
	if pose == nil then
		pose, poseErr = _resolveStepPose(step, context)
	end
	if pose == nil then
		return { handled = true, fulfilled = false, reason = poseErr or "goto target unresolved", resolved = false }
	end
	local currentPosition = _resolveCurrentPosition(context)
	local threshold = tonumber((context and context.goalDistanceThreshold) or (step and step.goalDistanceThreshold) or 5) or 5
	local reached = false
	local dist = nil
	if currentPosition ~= nil and pose ~= nil then
		dist = _distanceToPose(currentPosition, pose)
		reached = dist ~= nil and dist <= threshold
	end
	return {
		handled = true,
		fulfilled = reached,
		resolved = true,
		reached = reached,
		distance = dist,
		position = pose,
		reason = reached and "target reached" or string.format("target not reached (dist=%.1f m, threshold=%.1f m)", dist or -1, threshold)
	}
end

-- R24 `run_distance`: the player has to cover a real distance ON FOOT while the step is current.
-- Smallest correct mechanism for "run 2 km": accumulate the player's own travelled XZ distance per
-- update (no new engine API, no AI job, no waypoint list), require on-foot movement, ignore
-- teleports/test jumps and keep the accumulator on the runtime so a savegame reload simply
-- continues from the new position instead of replaying a bogus jump.
--   <distanceMeters> (default 2000, parsed by IAXMLHelper.parseStep next to <name>) is the goal;
--   <amount> stays as a legacy fallback for older step definitions.
-- While the step (and the return `goto` that follows it) is current the quest giver walks the
-- recorded player path ~5 m behind (IAQuestFollow) — best effort, never blocking the step.
IAQuestStepHandlers["run_distance"] = function(step, runtime, context)
	if step == nil then
		return { handled = false, fulfilled = false, reason = "step is nil" }
	end
	local targetMeters = tonumber(step.distanceMeters) or tonumber(step.amount)
		or IAQuestStepHandlers.RUN_DISTANCE_DEFAULT_M
	local position = _resolveCurrentPosition(context)
	if position == nil or position.x == nil or position.z == nil then
		return { handled = true, fulfilled = false, resolved = false, target = targetMeters,
			reason = "player position unknown" }
	end
	-- R24: merge with feature/charakter_animation later (follow path + facing next waypoint, no animation)
	if IAQuestFollow ~= nil and type(IAQuestFollow.tick) == "function" then
		IAQuestFollow.tick(step, runtime, context, true)
	end
	local key = tostring(step.id or "run_distance")
	local state = nil
	if runtime ~= nil then
		if runtime.runDistanceStates == nil then
			runtime.runDistanceStates = {}
		end
		state = runtime.runDistanceStates[key]
		if state == nil then
			state = { distance = 0 }
			runtime.runDistanceStates[key] = state
		end
	else
		-- Direct handler unit tests without a runtime: module-local accumulator.
		IAQuestStepHandlers._runDistanceFallback = IAQuestStepHandlers._runDistanceFallback or {}
		state = IAQuestStepHandlers._runDistanceFallback[key]
		if state == nil then
			state = { distance = 0 }
			IAQuestStepHandlers._runDistanceFallback[key] = state
		end
	end
	if state.lastX ~= nil and state.lastZ ~= nil then
		local delta = _distanceToPose(position, { x = state.lastX, z = state.lastZ })
		if delta ~= nil and delta > 0 then
			if delta <= IAQuestStepHandlers.RUN_DISTANCE_MAX_STEP_M then
				-- A car ride is not a run: the anchor still advances so the first step after
				-- leaving the vehicle is measured from there.
				if _isPlayerOnFoot(context) then
					state.distance = (state.distance or 0) + delta
				end
			else
				-- Teleport / test jump: never counted, the anchor just moves with the player.
				IAprintDebug("IAQuestStepHandlers.run_distance",
					string.format("step '%s': ignored a %.1f m position jump (teleport)", key, delta))
			end
		end
	end
	state.lastX, state.lastZ = position.x, position.z
	local travelled = state.distance or 0
	if travelled >= (state.loggedAt or 0) + IAQuestStepHandlers.RUN_DISTANCE_LOG_STEP_M
		or (travelled >= targetMeters and (state.loggedAt or 0) < targetMeters) then
		state.loggedAt = travelled
		IAprintDebug("IAQuestStepHandlers.run_distance", string.format(
			"step '%s': travelled %.0f m / %.0f m (on foot=%s)", key, travelled, targetMeters,
			tostring(_isPlayerOnFoot(context))))
	end
	local fulfilled = travelled >= targetMeters
	return {
		handled = true,
		fulfilled = fulfilled,
		resolved = true,
		distance = travelled,
		target = targetMeters,
		progress = targetMeters > 0 and math.min(1, travelled / targetMeters) or 1,
		reason = fulfilled
			and string.format("ran the required %.0f m", targetMeters)
			or string.format("run further (%.0f m / %.0f m)", travelled, targetMeters),
	}
end

IAQuestStepHandlers["spawn_vehicle"] = function(step, runtime, context)
	local vehicle = context ~= nil and context.spawnedVehicle or nil
	-- NOTE: deliberately NOT context.vehicle/targetVehicle — the player's current vehicle is not the
	-- quest's provisioned unit, and using it made the collect step complete instantly (R17).
	-- Provisioning (own / character / loan) is resolved by IAQuestVehicleProvisioning and
	-- cached on the runtime; the loan spawn is async, so it appears a few frames later.
	if vehicle == nil and runtime ~= nil and step ~= nil and runtime.questProvisionedVehicles ~= nil then
		local record = runtime.questProvisionedVehicles[step.id]
		if record ~= nil then
			vehicle = record.vehicle or (record.iaVehicle ~= nil and record.iaVehicle.vehicle or nil)
		end
	end
	local resolved = vehicle ~= nil
	if not resolved then
		return {
			handled = true,
			fulfilled = false,
			resolved = false,
			vehicle = nil,
			reason = "vehicle not resolved",
		}
	end
	-- R17: the "get the loan car / get the tractor" step must only fulfil once the player really
	-- reached the provisioned unit. Before, it completed on provisioning alone (25 % progress
	-- without touching the car). Quests can opt out with <requireReach>false</requireReach>.
	local requireReach = step == nil or step.requireReach ~= false
	local distance = nil
	if requireReach and vehicle.rootNode ~= nil then
		local playerPos = context ~= nil and context.currentPosition or nil
		local px, pz = nil, nil
		if playerPos ~= nil then
			px, pz = playerPos.x, playerPos.z
		elseif g_localPlayer ~= nil and type(g_localPlayer.getPosition) == "function" then
			local okPos, x, _, z = IAsafeCall("IAQuestStepHandlers.getPlayerPosition",
				g_localPlayer.getPosition, g_localPlayer)
			if okPos and x ~= nil then
				px, pz = x, z
			end
		end
		local ok, vx, _, vz = IAsafeCall("IAQuestStepHandlers.getVehiclePosition",
			getWorldTranslation, vehicle.rootNode)
		if ok and vx ~= nil and px ~= nil then
			local dx, dz = px - vx, pz - vz
			distance = math.sqrt(dx * dx + dz * dz)
		end
		local threshold = tonumber(step.goalDistanceThreshold) or 25
		if distance ~= nil and distance > threshold then
			return {
				handled = true,
				fulfilled = false,
				resolved = true,
				reached = false,
				distance = distance,
				vehicle = vehicle,
				reason = string.format("player not at the vehicle yet (dist=%.1f m, threshold=%.1f m)", distance, threshold),
			}
		end
	end
	return {
		handled = true,
		fulfilled = true,
		resolved = true,
		reached = true,
		distance = distance,
		vehicle = vehicle,
		reason = "vehicle resolved and reached"
	}
end

IAQuestStepHandlers["fieldwork"] = function(step, runtime, context)
	if step == nil then
		return { handled = false, fulfilled = false, reason = "step is nil" }
	end
	local fieldworkType = step.fieldworkType or (context and context.fieldworkType)
	local statusValue = nil
	if context ~= nil then
		statusValue = context.fieldworkStatus or context.jobStatus or context.fieldworkState or context.status
	end
	local rawFieldwork = context and context.fieldwork
	local fulfilled = false
	if rawFieldwork ~= nil then
		if rawFieldwork.completed == true or rawFieldwork.done == true or rawFieldwork.finished == true then
			fulfilled = true
		end
		if fieldworkType ~= nil and rawFieldwork.type ~= nil and _asLower(rawFieldwork.type) == _asLower(fieldworkType) and (rawFieldwork.completed or rawFieldwork.done or rawFieldwork.finished) then
			fulfilled = true
		end
	end
	if statusValue ~= nil then
		local statusString = _asLower(statusValue)
		if statusString == "completed" or statusString == "done" or statusString == "complete" or statusString == "finished" then
			fulfilled = true
		end
	end
	if context ~= nil and context.fieldworkComplete == true then
		fulfilled = true
	end
	if context ~= nil and context.fieldworkReady == true then
		fulfilled = true
	end
	if fieldworkType ~= nil and context ~= nil and context.fieldworkType ~= nil and _asLower(context.fieldworkType) ~= _asLower(fieldworkType) then
		fulfilled = false
	end
	return {
		handled = true,
		fulfilled = fulfilled,
		fieldworkType = fieldworkType,
		status = statusValue,
		reason = fulfilled and "fieldwork complete" or "fieldwork not complete"
	}
end

-- `deliver_vehicle`: bring the quest's machine to the step's pose. It used to fulfil only from
-- context.vehicleDelivered / delivered / deliveryComplete or context.targetPosition, and
-- IAQuestManager publishes NEITHER — so a step with only a <position> selector (all 12 harvest
-- "return_harvester" steps) could never complete. It now resolves its own step pose exactly like
-- park_vehicle: <position> first, then the previous travel pose, then the owning homebase, and
-- fulfils once the quest vehicle really stands there (world XZ distance <= <goalDistanceThreshold>,
-- default PARK_DISTANCE_M). The external signals stay honoured for callers/tests that set them.
-- R23-M5's "must leave the vehicle" rule deliberately does NOT apply here: a delivery may
-- legitimately complete while the player is still seated.
IAQuestStepHandlers["deliver_vehicle"] = function(step, runtime, context)
	local vehicle = _resolveDeliverVehicle(step, runtime, context)
	-- External, caller-provided signals stay authoritative (harness helpers, situation scripts and
	-- direct unit tests set them).
	local delivered = false
	if context ~= nil then
		delivered = context.vehicleDelivered == true or context.delivered == true or context.deliveryComplete == true
	end
	-- Pose: the step's own <position> wins; only without one fall back to the previous travel target
	-- and then to the giver's own homebase (same order as park_vehicle).
	local hasOwnPosition = step ~= nil and step.position ~= nil and step.position.selector ~= nil
	local pose = _resolveStepPose(step, context)
	if pose == nil and not hasOwnPosition then
		pose = _resolvePreviousTravelPose(runtime, context)
	end
	if pose == nil and not hasOwnPosition then
		pose = _resolveOwningHomebasePose(runtime, context)
	end
	local threshold = tonumber((context and context.goalDistanceThreshold)
		or (step and step.goalDistanceThreshold)
		or (context and context.deliveryDistanceThreshold)
		or IAQuestStepHandlers.PARK_DISTANCE_M) or IAQuestStepHandlers.PARK_DISTANCE_M
	local vehicleAlive = _isVehicleAlive(vehicle)
	local distance, atPose = nil, false
	if pose ~= nil and vehicleAlive then
		distance = _distanceToPose(_getVehicleWorldPose(vehicle), pose)
		atPose = distance ~= nil and distance <= threshold
	end
	local fulfilled = delivered or atPose
	local reason = nil
	if delivered then
		reason = "delivery reported by context"
	elseif atPose then
		reason = "vehicle delivered to target"
	elseif vehicle == nil then
		reason = "no quest vehicle resolved"
	elseif not vehicleAlive then
		reason = "quest vehicle no longer exists"
	elseif pose == nil then
		reason = "delivery pose unresolved"
	elseif distance == nil then
		reason = "vehicle position unknown"
	else
		reason = string.format("vehicle not at delivery pose (dist=%.1f m, threshold=%.1f m)", distance, threshold)
	end
	return {
		handled = true,
		fulfilled = fulfilled,
		resolved = vehicleAlive and pose ~= nil,
		position = pose,
		vehicle = vehicle,
		delivered = fulfilled,
		distance = distance,
		threshold = threshold,
		reason = reason,
	}
end

IAQuestStepHandlers["park_vehicle"] = function(step, runtime, context)
	-- R18 unified borrow return (acceptance 4): a park step that ends a borrow quest fulfils only
	-- when EVERY borrowed item stands on its own original slot (borrowReturnParkingPlaceId) — the
	-- same UX as the fieldwork borrow-return, which shows a square on each item's spot until it is
	-- back. The manager draws those squares + per-item map markers.
	if runtime ~= nil and IAQuestBorrowReturn ~= nil and IAQuestBorrowReturn.isReturnStep(step) then
		local units = IAQuestBorrowReturn.collectReturnUnits(runtime)
		local handedOver = 0
		for _, ia in ipairs(units) do
			if IAQuestBorrowReturn.isUnitHandedOver(runtime, ia) then
				handedOver = handedOver + 1
			end
		end
		if handedOver > 0 then
			-- R23 M5: `includeOccupied` keeps a unit pending while the player is still sitting in
			-- it (or still has the implement hitched). The step therefore completes only after the
			-- player leaves the vehicle / detaches the implement, and the marker stays visible until
			-- that moment. `awayPending` is the classic "still farther than the return radius" list
			-- and keeps the original reason text for units that are actually still out.
			local pending = IAQuestBorrowReturn.collectPending(runtime, nil, false, true)
			local awayPending = IAQuestBorrowReturn.collectPending(runtime)
			-- The pose the step reports is the slot of the item still to be parked (multi-machine
			-- quests: `units[1]` may already be back on its slot while machine #2 is the one the
			-- player has to bring home), falling back to the first return unit.
			local targetPose = IAQuestBorrowReturn.getReturnPose(awayPending[1] or pending[1] or units[1])
			if #pending > 0 then
				local names = {}
				for _, ia in ipairs(pending) do
					table.insert(names, tostring(ia.vehicleName or ia.name or ia.uniqueId or "?"))
				end
				if #awayPending > 0 then
					return {
						handled = true,
						fulfilled = false,
						resolved = true,
						parked = false,
						position = targetPose,
						vehicle = pending[1] ~= nil and pending[1].vehicle or nil,
						pendingBorrowReturn = names,
						reason = string.format("%d borrowed item(s) still away from their original slot: %s",
							#pending, table.concat(names, ", ")),
					}
				end
				return {
					handled = true,
					fulfilled = false,
					resolved = true,
					parked = false,
					position = targetPose,
					vehicle = pending[1] ~= nil and pending[1].vehicle or nil,
					pendingBorrowReturn = names,
					leaveVehicleRequired = true,
					reason = "leave the vehicle (or detach the implement) to finish parking",
				}
			end
			return {
				handled = true,
				fulfilled = true,
				resolved = true,
				parked = true,
				position = targetPose,
				bodilyReturned = #units,
				reason = "every borrowed item is back on its original slot and the player has left it",
			}
		end
	end
	-- The quest's own vehicle wins over whatever the player is currently sitting in: after leaving
	-- the borrowed car the player is on foot, so context.vehicle is nil but questTargetVehicle
	-- still points at the unit that has to end up on the owner's parking slot.
	local vehicle = nil
	if context ~= nil then
		vehicle = context.questTargetVehicle or context.vehicle or context.targetVehicle or context.parkingVehicle
	end
	-- A park step either carries its own <position> (e.g. mary_wash_car -> Mary's homebase) or is
	-- parked at the quest giver's homebase. Both resolve owner-scoped, so completing at another
	-- neighbour's yard is impossible.
	local hasOwnPosition = step ~= nil and step.position ~= nil and step.position.selector ~= nil
	local pose = _resolveStepPose(step, context)
	if pose == nil and not hasOwnPosition then
		pose = _resolvePreviousTravelPose(runtime, context)
	end
	if pose == nil and not hasOwnPosition then
		pose = _resolveOwningHomebasePose(runtime, context)
	end

	local parked = false
	if pose ~= nil and vehicle ~= nil then
		local current = _getVehicleWorldPose(vehicle)
		local dist = _distanceToPose(current, pose)
		if dist ~= nil then
			local threshold = tonumber((context and context.goalDistanceThreshold)
				or (step and step.goalDistanceThreshold) or IAQuestStepHandlers.PARK_DISTANCE_M)
				or IAQuestStepHandlers.PARK_DISTANCE_M
			parked = dist <= threshold
		end
	elseif pose == nil and not hasOwnPosition then
		-- No parking slot is defined for this step: fall back to the engine's parked state.
		if context ~= nil then
			parked = context.vehicleParked == true or context.parked == true or context.isParked == true
		end
		if not parked and vehicle ~= nil then
			if type(vehicle.isParked) == "function" then
				parked = vehicle:isParked() == true
			elseif vehicle.isParked ~= nil then
				parked = vehicle.isParked == true
			end
		end
	end
	return {
		handled = true,
		fulfilled = parked,
		vehicle = vehicle,
		position = pose,
		parked = parked,
		reason = parked and "vehicle parked at target" or "vehicle not parked at target"
	}
end

IAQuestStepHandlers["attach_vehicle"] = function(step, runtime, context)
	if step == nil then
		return { handled = false, fulfilled = false, reason = "step is nil" }
	end
	local character = step.character or (context and context.character)
	local vehicleType = step.vehicleType
	local attachmentCategory = step.attachmentCategory or step.category
	local neighbour, targetIa = nil, nil
	-- R18: the unit this run already holds for the selector is the one to hitch (it is the machine
	-- whose collect marker the player followed); only then the deterministic free/in-use lookup.
	if runtime ~= nil and IAQuestBorrowReturn ~= nil then
		targetIa = IAQuestBorrowReturn.collectTarget(runtime, step)
		if targetIa ~= nil then
			neighbour = targetIa.neighbour
		end
	end
	if targetIa == nil and IAQuestPositionResolver ~= nil and type(IAQuestPositionResolver.findNeighbourVehicle) == "function" then
		-- R17: prefer the free/usable unit (the one the collect marker points at); only fall back to
		-- an in-use unit when nothing is free (provisioning/a situation may still release it).
		neighbour, targetIa = IAQuestPositionResolver.findNeighbourVehicle(character, vehicleType, attachmentCategory, true)
		if targetIa == nil then
			neighbour, targetIa = IAQuestPositionResolver.findNeighbourVehicle(character, vehicleType, attachmentCategory, false)
		end
	end
	if targetIa == nil then
		return { handled = true, fulfilled = false, reason = "target vehicle not found", resolved = false }
	end

	-- Grant borrow access so the player is allowed to attach the neighbour's implement (cross-farm attach).
	-- R17: reference-counted and recorded on the run, so cancel/fail/reset can un-borrow it again.
	-- R18: shared with IAQuestBorrowReturn so the harness's forced attach steps use the same path.
	if IAQuestBorrowReturn ~= nil and type(IAQuestBorrowReturn.registerBorrowedUnit) == "function" then
		local borrowed, reason = IAQuestBorrowReturn.registerBorrowedUnit(runtime, targetIa)
		if borrowed ~= true then
			return { handled = true, fulfilled = false, reason = "cannot borrow attachment: " .. tostring(reason) }
		end
	elseif targetIa.isBorrowedByPlayer ~= true and IABorrowAccess ~= nil and targetIa.vehicle ~= nil then
		local holderKey = runtime ~= nil and IAQuestManager ~= nil and type(IAQuestManager._questBorrowHolderKey) == "function"
			and IAQuestManager:_questBorrowHolderKey(runtime) or "quest"
		if type(IABorrowAccess.acquireBorrow) == "function" then
			local acquired, reason = IABorrowAccess.acquireBorrow(targetIa.vehicle, holderKey)
			if acquired ~= true then
				return { handled = true, fulfilled = false, reason = "cannot borrow attachment: " .. tostring(reason) }
			end
		elseif type(IABorrowAccess.setBorrowedForGameVehicle) == "function" then
			local borrowed, reason = IABorrowAccess.setBorrowedForGameVehicle(targetIa.vehicle, true)
			if borrowed ~= true then
				return { handled = true, fulfilled = false, reason = "cannot borrow attachment: " .. tostring(reason) }
			end
		else
			return { handled = true, fulfilled = false, reason = "borrow access method unavailable" }
		end
		if runtime ~= nil and targetIa.vehicle ~= nil then
			runtime.questBorrowedVehicles = runtime.questBorrowedVehicles or {}
			table.insert(runtime.questBorrowedVehicles, targetIa)
			runtime.questBorrowedVehicle = targetIa
		end
	end

	local targetEngine = targetIa.vehicle
	local attached = false
	local playerVehicle = context and context.vehicle or nil
	if playerVehicle ~= nil then
		if targetEngine ~= nil and playerVehicle == targetEngine then
			attached = true
		end
		if not attached and type(playerVehicle.getAttachedImplements) == "function" then
			local ok, list = IAsafeCall("IAQuestStepHandlers.getAttachedImplements",
				playerVehicle.getAttachedImplements, playerVehicle)
			if ok and list ~= nil then
				for _, entry in pairs(list) do
					local obj = entry
					if type(entry) == "table" and entry.object ~= nil then
						obj = entry.object
					end
					if targetEngine ~= nil and obj == targetEngine then
						attached = true
						break
					end
				end
			end
		end
	end
	if attached and (step.fillFraction ~= nil or step.fillLevel ~= nil) then
		local appliedTargets = runtime ~= nil and runtime.questVehicleFillTargetsApplied or nil
		local wasApplied = appliedTargets ~= nil and appliedTargets[step.id] == true
		if not wasApplied then
			local fillTypeIndex = IAQuestVehicleCondition ~= nil
				and type(IAQuestVehicleCondition.resolveFillTypeIndex) == "function"
				and IAQuestVehicleCondition.resolveFillTypeIndex(step.fillType) or nil
			if fillTypeIndex == nil then
				return {
					handled = true,
					fulfilled = false,
					attached = true,
					vehicle = targetEngine,
					iaVehicle = targetIa,
					reason = "fill target has an unresolved fill type: " .. tostring(step.fillType)
				}
			end
			local targetLevel = tonumber(step.fillLevel)
			if targetLevel == nil then
				local capacity = type(IAQuestVehicleCondition.getFillUnitCapacityForFillType) == "function"
					and IAQuestVehicleCondition.getFillUnitCapacityForFillType(targetEngine, fillTypeIndex) or nil
				local fraction = tonumber(step.fillFraction)
				if capacity == nil or capacity <= 0 or fraction == nil then
					return {
						handled = true,
						fulfilled = false,
						attached = true,
						vehicle = targetEngine,
						iaVehicle = targetIa,
						reason = "fill target capacity or fraction is unavailable"
					}
				end
				targetLevel = capacity * math.max(0, math.min(1, fraction))
			end
			if type(IAQuestVehicleCondition.setFillUnitFillLevelForFillType) ~= "function"
				or not IAQuestVehicleCondition.setFillUnitFillLevelForFillType(targetEngine, fillTypeIndex, targetLevel) then
				return {
					handled = true,
					fulfilled = false,
					attached = true,
					vehicle = targetEngine,
					iaVehicle = targetIa,
					reason = "failed to initialize the borrowed vehicle fill level"
				}
			end
			if runtime ~= nil and step.id ~= nil then
				runtime.questVehicleFillTargetsApplied = runtime.questVehicleFillTargetsApplied or {}
				runtime.questVehicleFillTargetsApplied[step.id] = true
			end
		end
	end
	return {
		handled = true,
		fulfilled = attached,
		attached = attached,
		borrowed = targetIa.isBorrowedByPlayer == true,
		vehicle = targetEngine,
		iaVehicle = targetIa,
		reason = attached and "vehicle attached" or "vehicle not attached"
	}
end

IAQuestStepHandlers["empty_vehicle"] = function(step, runtime, context)
	if step == nil then
		return { handled = false, fulfilled = false, reason = "step is nil" }
	end
	local character = step.character or (context and context.character)
	local attachmentCategory = step.attachmentCategory or step.category
	local targetIa = IAQuestBorrowReturn ~= nil
		and IAQuestBorrowReturn.collectTarget(runtime, step) or nil
	if targetIa == nil and IAQuestPositionResolver ~= nil
		and type(IAQuestPositionResolver.findNeighbourVehicle) == "function" then
		local _, resolved = IAQuestPositionResolver.findNeighbourVehicle(
			character, step.vehicleType, attachmentCategory, true)
		if resolved == nil then
			_, resolved = IAQuestPositionResolver.findNeighbourVehicle(
				character, step.vehicleType, attachmentCategory, false)
		end
		targetIa = resolved
	end
	local vehicle = targetIa ~= nil and targetIa.vehicle or nil
	if vehicle == nil then
		return { handled = true, fulfilled = false, reason = "target vehicle not found" }
	end
	local fillTypeIndex = IAQuestVehicleCondition ~= nil
		and type(IAQuestVehicleCondition.resolveFillTypeIndex) == "function"
		and IAQuestVehicleCondition.resolveFillTypeIndex(step.fillType) or nil
	if fillTypeIndex == nil then
		return { handled = true, fulfilled = false, reason = "unresolved fill type: " .. tostring(step.fillType) }
	end
	if IAQuestVehicleCondition == nil or type(IAQuestVehicleCondition.getFillUnitIndexForFillType) ~= "function" then
		return { handled = true, fulfilled = false, reason = "vehicle fill support is unavailable" }
	end
	local fillUnitIndex = IAQuestVehicleCondition.getFillUnitIndexForFillType(vehicle, fillTypeIndex)
	if fillUnitIndex == nil then
		return { handled = true, fulfilled = false, reason = "vehicle has no fill unit for " .. tostring(step.fillType) }
	end
	local level = nil
	if type(vehicle.getFillUnitFillLevel) == "function" then
		local ok, value = IAsafeCall("IAQuestStepHandlers.getFillUnitFillLevel",
			vehicle.getFillUnitFillLevel, vehicle, fillUnitIndex)
		if ok then
			level = tonumber(value)
		end
	end
	if level == nil and type(vehicle.getFillUnits) == "function" then
		local ok, units = IAsafeCall("IAQuestStepHandlers.getFillUnits",
			vehicle.getFillUnits, vehicle)
		if ok and type(units) == "table" and units[fillUnitIndex] ~= nil then
			level = tonumber(units[fillUnitIndex].fillLevel)
		end
	end
	if level == nil then
		return { handled = true, fulfilled = false, reason = "vehicle fill level is unavailable" }
	end
	local threshold = math.max(0, tonumber(step.maxAmount) or 0)
	local empty = level <= threshold
	return {
		handled = true,
		fulfilled = empty,
		fillLevel = level,
		maxAmount = threshold,
		vehicle = vehicle,
		iaVehicle = targetIa,
		reason = empty and "vehicle fill unit is empty" or "vehicle fill unit still contains product"
	}
end

IAQuestStepHandlers["detach_vehicle"] = function(step, runtime, context)
	if step == nil then
		return { handled = false, fulfilled = false, reason = "step is nil" }
	end
	local character = step.character or (context and context.character)
	local vehicleType = step.vehicleType
	local attachmentCategory = step.attachmentCategory or step.category
	local neighbour, targetIa = nil, nil
	-- R18: detach the unit this run actually borrowed (not just the first fleet unit of the
	-- category), then fall back to the deterministic fleet lookup.
	if runtime ~= nil and IAQuestBorrowReturn ~= nil then
		targetIa = IAQuestBorrowReturn.collectTarget(runtime, step)
		if targetIa ~= nil then
			neighbour = targetIa.neighbour
		end
	end
	if targetIa == nil and IAQuestPositionResolver ~= nil and type(IAQuestPositionResolver.findNeighbourVehicle) == "function" then
		neighbour, targetIa = IAQuestPositionResolver.findNeighbourVehicle(character, vehicleType, attachmentCategory)
	end
	if targetIa == nil then
		return { handled = true, fulfilled = false, reason = "target vehicle not found" }
	end
	local targetEngine = targetIa.vehicle

	-- Still attached to the player's vehicle?
	local playerVehicle = context and context.vehicle or nil
	local attached = false
	if playerVehicle ~= nil then
		if targetEngine ~= nil and playerVehicle == targetEngine then
			attached = true
		end
		if not attached and type(playerVehicle.getAttachedImplements) == "function" then
			local ok, list = IAsafeCall("IAQuestStepHandlers.getAttachedImplements",
				playerVehicle.getAttachedImplements, playerVehicle)
			if ok and list ~= nil then
				for _, entry in pairs(list) do
					local obj = entry
					if type(entry) == "table" and entry.object ~= nil then
						obj = entry.object
					end
					if targetEngine ~= nil and obj == targetEngine then
						attached = true
						break
					end
				end
			end
		end
	end
	if attached then
		return { handled = true, fulfilled = false, attached = true, reason = "vehicle still attached" }
	end
	-- R17: the player may already have stepped out of the tractor while the implement is still
	-- hitched to it. Ask the unit itself so the detach step cannot complete with the hitch closed.
	if targetEngine ~= nil and type(targetEngine.getAttacherVehicle) == "function" then
		local okAtt, attacher = IAsafeCall("IAQuestStepHandlers.getAttacherVehicle",
			targetEngine.getAttacherVehicle, targetEngine)
		if okAtt and attacher ~= nil then
			return { handled = true, fulfilled = false, attached = true, reason = "vehicle still attached to a carrier" }
		end
	end

	-- Detached: check the vehicle is near the drop-off position (if a position selector is given).
	-- R18: a detach that brings the item home is judged against the ITEM'S OWN original slot, not
	-- against a randomly picked free slot of the yard.
	local nearTarget = true
	local pose = nil
	local borrowReturnDistance = nil
	if runtime ~= nil and IAQuestBorrowReturn ~= nil and IAQuestBorrowReturn.isReturnStep(step) then
		pose = IAQuestBorrowReturn.getReturnPose(targetIa)
		if pose ~= nil then
			borrowReturnDistance = IAQuestBorrowReturn.RETURN_RADIUS_M
		end
	end
	if pose == nil then
		pose = _resolveStepPose(step, context)
	end
	if pose ~= nil and pose.x ~= nil and pose.z ~= nil then
		local vx, vz = nil, nil
		if targetEngine ~= nil and targetEngine.rootNode ~= nil then
			local ok, wx, _, wz = IAsafeCall("IAQuestStepHandlers.getVehiclePosition",
				getWorldTranslation, targetEngine.rootNode)
			if ok and wx ~= nil then
				vx, vz = wx, wz
			end
		end
		if vx == nil then
			vx, vz = targetIa.positionX, targetIa.positionZ
		end
		if vx ~= nil and vz ~= nil then
			local dx = vx - pose.x
			local dz = vz - pose.z
			local dist = math.sqrt(dx * dx + dz * dz)
			local threshold = tonumber((context and context.goalDistanceThreshold)
				or (step and step.goalDistanceThreshold) or borrowReturnDistance or 5) or 5
			nearTarget = dist <= threshold
		end
	end
	return {
		handled = true,
		fulfilled = nearTarget,
		attached = false,
		nearTarget = nearTarget,
		vehicle = targetEngine,
		iaVehicle = targetIa,
		reason = nearTarget and "vehicle detached at target" or "vehicle detached but not at target"
	}
end

IAQuestStepHandlers["vehicles_near_place"] = function(step, runtime, context)
	if step == nil then
		return { handled = false, fulfilled = false, reason = "step is nil" }
	end
	local pose = _resolveStepPose(step, context)
	if pose == nil or pose.x == nil or pose.z == nil then
		return { handled = true, fulfilled = false, reason = "target unresolved" }
	end
	local threshold = tonumber((context and context.goalDistanceThreshold) or (step and step.goalDistanceThreshold) or 30) or 30
	local vehicleList = step.vehicles or {}
	local missing = {}
	local allNear = true
	for _, vsel in ipairs(vehicleList) do
		local character = (vsel.character ~= nil and vsel.character) or step.character
		local vehicleType = vsel.vehicleType or vsel.type
		local attachmentCategory = vsel.attachmentCategory or vsel.category
		local neighbour, ia = nil, nil
		-- R18: the unit this run borrowed for that selector first, so the step checks the real
		-- convoy instead of whichever same-category unit the map happens to list first.
		if runtime ~= nil and IAQuestBorrowReturn ~= nil then
			ia = IAQuestBorrowReturn.collectTarget(runtime, {
				character = character,
				vehicleType = vehicleType,
				attachmentCategory = attachmentCategory,
				position = nil,
			})
			if ia ~= nil then
				neighbour = ia.neighbour
			end
		end
		if ia == nil and IAQuestPositionResolver ~= nil and type(IAQuestPositionResolver.findNeighbourVehicle) == "function" then
			neighbour, ia = IAQuestPositionResolver.findNeighbourVehicle(character, vehicleType, attachmentCategory)
		end
		local label = tostring(attachmentCategory or vehicleType or "?")
		if ia == nil then
			allNear = false
			table.insert(missing, label)
		else
			-- Grant borrow so the player can drive/attach this unit (idempotent, R17 reference-counted).
			if IAQuestBorrowReturn ~= nil and type(IAQuestBorrowReturn.registerBorrowedUnit) == "function" then
				IAQuestBorrowReturn.registerBorrowedUnit(runtime, ia)
			elseif ia.vehicle ~= nil then
				local holderKey = runtime ~= nil and IAQuestManager ~= nil
					and type(IAQuestManager._questBorrowHolderKey) == "function"
					and IAQuestManager:_questBorrowHolderKey(runtime) or "quest"
				if type(IABorrowAccess.acquireBorrow) == "function" then
					IABorrowAccess.acquireBorrow(ia.vehicle, holderKey)
				elseif IABorrowAccess ~= nil and type(IABorrowAccess.setBorrowedForGameVehicle) == "function" and ia.isBorrowedByPlayer ~= true then
					IABorrowAccess.setBorrowedForGameVehicle(ia.vehicle, true)
				end
			end
			local vx, vz = nil, nil
			local gv = ia.vehicle
			if gv ~= nil and gv.rootNode ~= nil then
				local ok, wx, _, wz = IAsafeCall("IAQuestStepHandlers.getVehiclePosition",
					getWorldTranslation, gv.rootNode)
				if ok and wx ~= nil then
					vx, vz = wx, wz
				end
			end
			if vx == nil then
				vx, vz = ia.positionX, ia.positionZ
			end
			if vx == nil or vz == nil then
				allNear = false
			else
				local dx = vx - pose.x
				local dz = vz - pose.z
				if math.sqrt(dx * dx + dz * dz) > threshold then
					allNear = false
					table.insert(missing, label)
				end
			end
		end
	end
	local playerExited, playerAtTarget = nil, nil
	local fulfilled = allNear
	if step.requirePlayerExit == true then
		local playerVehicle = context ~= nil and (context.vehicle or context.currentVehicle) or nil
		playerExited = playerVehicle == nil
		playerAtTarget = false
		local playerPosition = context ~= nil and (context.currentPosition or context.playerPosition) or nil
		if playerExited and playerPosition ~= nil and playerPosition.x ~= nil and playerPosition.z ~= nil then
			local dx = playerPosition.x - pose.x
			local dz = playerPosition.z - pose.z
			playerAtTarget = math.sqrt(dx * dx + dz * dz) <= threshold
		end
		fulfilled = allNear and playerExited and playerAtTarget
	end
	local reason = "vehicles not at target: " .. table.concat(missing, ", ")
	if allNear and step.requirePlayerExit ~= true then
		reason = "all vehicles at target"
	elseif allNear and playerExited then
		reason = playerAtTarget and "all vehicles at target and player exited at target"
			or "player must exit at the destination"
	elseif allNear then
		reason = "player must exit the vehicle"
	end
	return {
		handled = true,
		fulfilled = fulfilled,
		allNear = allNear,
		playerExited = playerExited,
		playerAtTarget = playerAtTarget,
		missing = missing,
		reason = reason
	}
end

IAQuestStepHandlers["spawn_placeable"] = function(step, runtime, context)
	local placeable = nil
	if context ~= nil then
		placeable = context.placeable or context.spawnedPlaceable or context.targetPlaceable
	end
	local resolved = placeable ~= nil
	return {
		handled = true,
		fulfilled = resolved,
		resolved = resolved,
		placeable = placeable,
		reason = resolved and "placeable resolved" or "placeable not resolved"
	}
end

-- meet_character: a quest NPC must be present at the meeting place before the
-- quest conversation can start. Character arrival is produced by a preceding
-- "goto" navigation step (navigateBeforehand); this handler only VERIFIES
-- presence — it never moves the NPC itself.
IAQuestStepHandlers["meet_character"] = function(step, runtime, context)
	if step == nil then
		return { handled = false, fulfilled = false, reason = "step is nil" }
	end

	-- Explicit runtime signal (navigation finished / conversation opened) short-circuits.
	if context ~= nil and (context.meetingReady == true or context.conversationReady == true or context.characterArrived == true) then
		return { handled = true, fulfilled = true, resolved = true, reached = true, reason = "character present for meeting" }
	end
	if context ~= nil and context.meetingComplete == true then
		return { handled = true, fulfilled = true, resolved = true, reached = true, reason = "meeting complete" }
	end

	local pose, poseErr = _resolveStepPose(step, context)
	if pose == nil or pose.x == nil or pose.z == nil then
		return { handled = true, fulfilled = false, resolved = false, reason = poseErr or "meeting place unresolved" }
	end

	-- The character position is supplied by the navigation phase; when it is
	-- unknown the character is still travelling.
	local charPos = nil
	if context ~= nil then
		charPos = context.characterPosition or context.npcPosition or context.meetingCharacterPosition
	end
	if charPos == nil then
		return { handled = true, fulfilled = false, resolved = true, reason = "character position unknown (navigation pending)" }
	end

	local threshold = tonumber((context and context.goalDistanceThreshold) or (step and step.goalDistanceThreshold) or 10) or 10
	local dist = _distanceToPose(charPos, pose)
	local reached = dist ~= nil and dist <= threshold
	return {
		handled = true,
		fulfilled = reached,
		resolved = true,
		reached = reached,
		distance = dist,
		position = pose,
		reason = reached and "character arrived at meeting place" or string.format("character not at meeting place (dist=%.1f m, threshold=%.1f m)", dist or -1, threshold)
	}
end

-- phone_call: a standalone quest phone conversation (no IASituation involved).
-- Fulfilled once the quest conversation's own tree has ENDED. A4/R37 changed the call flow so a
-- finished quest tree returns to the in-call menu and the call legitimately stays open ("phone/
-- call_quest_menu_return … call stays open"), so hanging up is not a requirement any more: the
-- content is done when the tree is done.
-- @return boolean
local function _phoneConversationEnded(phone)
	if phone == nil then
		return false
	end
	if phone.conversationDone == true then
		return true
	end
	if phone.answered ~= true then
		return false
	end
	local conversation = phone.conversation
	local phase = conversation ~= nil and conversation.phoneCallPhase or nil
	-- "menu" is the phase IAConversation enters when the tree ended; "goodbye" is the hang-up path.
	return phase == "menu" or phase == "goodbye"
end

IAQuestStepHandlers["phone_call"] = function(step, runtime, context)
	if step == nil then
		return { handled = false, fulfilled = false, reason = "step is nil" }
	end
	if context ~= nil and context.phoneCallCompleted == true then
		return { handled = true, fulfilled = true, completed = true, reason = "phone call completed" }
	end
	local phone = runtime ~= nil and runtime.questPhone or nil
	if phone ~= nil and step.id ~= nil and phone.stepId ~= nil and tostring(phone.stepId) ~= tostring(step.id) then
		-- Bookkeeping of an earlier phone step of this run.
		phone = nil
	end
	if _phoneConversationEnded(phone) then
		-- Sticky: the manager keeps seeing the finished conversation until the step advances.
		phone.conversationDone = true
		return {
			handled = true,
			fulfilled = true,
			completed = true,
			reason = "phone conversation finished (the call may stay open)"
		}
	end
	if context ~= nil and (context.phoneCallActive == true or context.phoneAnswered == true) then
		return { handled = true, fulfilled = false, active = true, reason = "phone call in progress" }
	end
	return { handled = true, fulfilled = false, active = false, reason = "phone call not started" }
end

-- spawn_item: an item (hand-carriable / pallet / bale) was spawned at a position.
IAQuestStepHandlers["spawn_item"] = function(step, runtime, context)
	local item = nil
	if context ~= nil then
		item = context.spawnedItem or context.item or context.targetItem
	end
	if item == nil and context ~= nil and context.itemSpawned ~= nil and context.itemSpawned ~= false then
		item = context.itemSpawned
	end
	local resolved = item ~= nil and item ~= false
	return {
		handled = true,
		fulfilled = resolved,
		resolved = resolved,
		item = item,
		reason = resolved and "item spawned" or "item not spawned"
	}
end

-- pickup_item: the player picked up the spawned item(s). Fulfilled when the
-- item is in the player's possession or an explicit pickup signal is set.
IAQuestStepHandlers["pickup_item"] = function(step, runtime, context)
	if step == nil then
		return { handled = false, fulfilled = false, reason = "step is nil" }
	end
	if context ~= nil and (context.itemPickedUp == true or context.pickupComplete == true) then
		return { handled = true, fulfilled = true, pickedUp = true, reason = "item picked up" }
	end
	local itemName = step.itemName or step.fillType or (context and context.itemName)
	if itemName ~= nil and context ~= nil then
		if context.playerHasItem ~= nil and _asLower(tostring(context.playerHasItem)) == _asLower(tostring(itemName)) then
			return { handled = true, fulfilled = true, pickedUp = true, reason = "item in possession" }
		end
		local items = context.playerItems or context.inventory or context.items
		if type(items) == "table" then
			for _, item in ipairs(items) do
				if item ~= nil and _asLower(tostring(item)) == _asLower(tostring(itemName)) then
					return { handled = true, fulfilled = true, pickedUp = true, reason = "item in possession" }
				end
			end
		end
	end
	return { handled = true, fulfilled = false, pickedUp = false, reason = "item not picked up" }
end

-- deliver_item: the picked-up item(s) were delivered to the delivery point.
IAQuestStepHandlers["deliver_item"] = function(step, runtime, context)
	if step == nil then
		return { handled = false, fulfilled = false, reason = "step is nil" }
	end
	if context ~= nil and (context.itemDelivered == true or context.deliveryComplete == true or context.delivered == true) then
		return { handled = true, fulfilled = true, delivered = true, reason = "item delivered" }
	end
	return { handled = true, fulfilled = false, delivered = false, reason = "item not delivered" }
end

-- deliver_to_trash: the dismantled/movable object must be carried to the temporarily spawned
-- trash container and dropped there. The container is the placeable provisioned by the step named
-- in <placeableStepRef>; the carried item is the provisioned item of <itemStepRef> (the
-- dismantle_world_object step that spawned the prop). Position based, like deliver_item.
IAQuestStepHandlers["deliver_to_trash"] = function(step, runtime, context)
	if step == nil then
		return { handled = false, fulfilled = false, reason = "step is nil" }
	end
	if context ~= nil and (context.trashDelivered == true or context.trashDisposed == true) then
		return { handled = true, fulfilled = true, delivered = true, reason = "object disposed at the trash container" }
	end
	local containerStepId = step.placeableStepRef or step.placeableRef or step.containerStepRef
	local container = nil
	if runtime ~= nil and runtime.questProvisionedPlaceables ~= nil then
		if containerStepId ~= nil then
			local record = runtime.questProvisionedPlaceables[containerStepId]
			container = record ~= nil and record.placeable or nil
		end
		if container == nil then
			-- Safety net: without an explicit ref, use the run's only provisioned placeable.
			for _, candidate in pairs(runtime.questProvisionedPlaceables) do
				if candidate ~= nil and candidate.placeable ~= nil then
					container = candidate.placeable
					break
				end
			end
		end
	end
	if container == nil then
		return { handled = true, fulfilled = false, reason = "trash container not spawned" }
	end
	local containerPose = nil
	if container.rootNode ~= nil and getWorldTranslation ~= nil then
		local ok, x, y, z = IAsafeCall("IAQuestStepHandlers.getContainerPosition",
			getWorldTranslation, container.rootNode)
		if ok and x ~= nil then
			containerPose = { x = x, y = y or 0, z = z }
		end
	end
	if containerPose == nil and container.position ~= nil then
		containerPose = container.position
	end
	if containerPose == nil then
		return { handled = true, fulfilled = false, reason = "trash container pose unknown" }
	end

	local record = nil
	local itemStepId = step.itemStepRef
	if runtime ~= nil and runtime.questProvisionedItems ~= nil then
		if itemStepId ~= nil then
			record = runtime.questProvisionedItems[itemStepId]
		end
		if record == nil then
			for _, candidate in pairs(runtime.questProvisionedItems) do
				if candidate ~= nil and candidate.items ~= nil and #candidate.items > 0 then
					record = candidate
					break
				end
			end
		end
	end
	if record == nil or record.items == nil or #record.items == 0 then
		return { handled = true, fulfilled = false, reason = "no dismantled object to dispose" }
	end

	local threshold = tonumber((context and context.goalDistanceThreshold)
		or (step and step.goalDistanceThreshold) or 3) or 3
	for _, item in ipairs(record.items) do
		local pose = _getQuestItemPose(item)
		if pose ~= nil then
			local dist = _distanceToPose(pose, containerPose)
			if dist == nil or dist > threshold then
				return {
					handled = true, fulfilled = false, container = container,
					reason = string.format("carry the object to the trash container (dist=%.1f m)", dist or -1)
				}
			end
		end
	end
	return { handled = true, fulfilled = true, delivered = true, container = container, reason = "object disposed at the trash container" }
end

-- spawn_attachment: a new attachment (header/weight/etc.) was spawned at a position.
IAQuestStepHandlers["spawn_attachment"] = function(step, runtime, context)
	if step == nil then
		return { handled = false, fulfilled = false, reason = "step is nil" }
	end
	local attachment = nil
	if context ~= nil then
		attachment = context.spawnedAttachment or context.attachment or context.targetAttachment
	end
	local resolved = attachment ~= nil and attachment ~= false
	return {
		handled = true,
		fulfilled = resolved,
		resolved = resolved,
		attachment = attachment,
		reason = resolved and "attachment spawned" or "attachment not spawned"
	}
end

-- park_attachment: a previously spawned/attached unit was returned to its parking place.
IAQuestStepHandlers["park_attachment"] = function(step, runtime, context)
	if step == nil then
		return { handled = false, fulfilled = false, reason = "step is nil" }
	end
	if context ~= nil and (context.attachmentParked == true or context.parkComplete == true) then
		return { handled = true, fulfilled = true, parked = true, reason = "attachment parked" }
	end
	local pose = _resolveStepPose(step, context)
	if pose == nil or pose.x == nil or pose.z == nil then
		return { handled = true, fulfilled = false, reason = "parking place unresolved" }
	end
	local attachPos = nil
	if context ~= nil then
		attachPos = context.attachmentPosition or context.vehiclePosition
	end
	if attachPos == nil then
		return { handled = true, fulfilled = false, reason = "attachment position unknown" }
	end
	local threshold = tonumber((context and context.goalDistanceThreshold) or (step and step.goalDistanceThreshold) or 5) or 5
	local dist = _distanceToPose(attachPos, pose)
	local nearTarget = dist ~= nil and dist <= threshold
	return {
		handled = true,
		fulfilled = nearTarget,
		parked = nearTarget,
		reason = nearTarget and "attachment parked at target" or "attachment not at target"
	}
end

-- spawn_effect: a visual effect (dust/smoke/particle) was spawned at a position.
IAQuestStepHandlers["spawn_effect"] = function(step, runtime, context)
	if step == nil then
		return { handled = false, fulfilled = false, reason = "step is nil" }
	end
	local effect = nil
	if context ~= nil then
		effect = context.effect or context.spawnedEffect or context.targetEffect
	end
	if effect == nil and context ~= nil and context.effectSpawned ~= nil and context.effectSpawned ~= false then
		effect = context.effectSpawned
	end
	local resolved = effect ~= nil and effect ~= false
	return {
		handled = true,
		fulfilled = resolved,
		resolved = resolved,
		effect = effect,
		reason = resolved and "effect spawned" or "effect not spawned"
	}
end

-- wait: fulfilled when every configured mode has elapsed:
--   <gameHours>N</gameHours>     N in-game hours (scaled by time scale)
--   <realMinutes>N</realMinutes> N real-world minutes (time scale irrelevant)
--   <untilTime>H</untilTime>     next occurrence of hour-of-day H (wraps past midnight)
--   <fromTime>H</fromTime>       hour-of-day reached on the SAME day (>= H, no next-day wrap)
--   <untilMonth>M</untilMonth>   month M (1-12); immediate if already in M
--   <untilTime> + <untilMonth>   both must hold (AND).
-- A <position> selector on the step additionally requires the player to be at that place
-- (presence), so a "wait until the evening at Mary's" step cannot complete by time alone.
-- context.waitComplete / waitFinished force-completes (external signal).
-- The start timestamp is recorded on runtime.questWaitStart[step.id] the first frame the step
-- runs, so the wait measures from when the step became current, not from quest start.
IAQuestStepHandlers["wait"] = function(step, runtime, context)
	if step == nil then
		return { handled = false, fulfilled = false, reason = "step is nil" }
	end
	if context ~= nil and (context.waitComplete == true or context.waitFinished == true) then
		return { handled = true, fulfilled = true, waited = true, reason = "wait finished" }
	end

	local gameHours = tonumber(step.gameHours) or tonumber(step.duration)
	local realMinutes = tonumber(step.realMinutes)
	local untilTime = tonumber(step.untilTime)
	local fromTime = tonumber(step.fromTime)
	local untilMonth = tonumber(step.untilMonth)
	local hasPosition = step.position ~= nil and step.position.selector ~= nil
	if gameHours == nil and realMinutes == nil and untilTime == nil and fromTime == nil and untilMonth == nil then
		return { handled = true, fulfilled = false, waited = false, reason = "waiting (no wait mode configured)" }
	end

	-- Record the wait start exactly once per step (in-memory; cleared on completion and on activate).
	if runtime ~= nil then
		if runtime.questWaitStart == nil then
			runtime.questWaitStart = {}
		end
		if runtime.questWaitStart[step.id] == nil then
			runtime.questWaitStart[step.id] = {
				gameHours = _getGameHoursNow(context),
				realSeconds = _getRealSecondsNow(context),
				month = _getMonth1to12(context),
			}
		end
	end
	local start = runtime ~= nil and runtime.questWaitStart[step.id] or nil

	local okDuration = true
	if gameHours ~= nil then
		local elapsed = context ~= nil and (tonumber(context.elapsedTime) or tonumber(context.elapsed)) or nil
		if elapsed ~= nil then
			-- Test/legacy path: the caller provided the elapsed time directly.
			okDuration = elapsed >= gameHours
		else
			local t0 = start ~= nil and start.gameHours or nil
			local now = _getGameHoursNow(context)
			okDuration = t0 ~= nil and now ~= nil and (now - t0) >= gameHours
		end
	end

	local okReal = true
	if realMinutes ~= nil then
		local t0 = start ~= nil and start.realSeconds or nil
		local now = _getRealSecondsNow(context)
		okReal = t0 ~= nil and now ~= nil and (now - t0) >= (realMinutes * 60)
	end

	local okTime = true
	if untilTime ~= nil then
		local t0 = start ~= nil and start.gameHours or nil
		local now = _getGameHoursNow(context)
		if t0 ~= nil and now ~= nil then
			-- Next occurrence of hour-of-day `untilTime` at/after the start day.
			local startDay = math.floor(t0 / 24)
			local targetDay = ((t0 % 24) < untilTime) and startDay or (startDay + 1)
			okTime = now >= (targetDay * 24 + untilTime)
		else
			okTime = false
		end
	end

	local okFromTime = true
	if fromTime ~= nil then
		local now = _getGameHoursNow(context)
		if now ~= nil then
			okFromTime = (now % 24) >= fromTime
		else
			okFromTime = false
		end
	end

	-- Optional presence gate: the player must stand at the resolved <position> (e.g. Mary's
	-- homebase) for the wait to finish, so a dinner date cannot be "waited out" anywhere else.
	local okPresence = true
	local presenceDistance = nil
	if hasPosition then
		local pose, poseErr = _resolveStepPose(step, context)
		local currentPosition = _resolveCurrentPosition(context)
		if pose ~= nil and currentPosition ~= nil then
			presenceDistance = _distanceToPose(currentPosition, pose)
			local threshold = tonumber((context and context.goalDistanceThreshold)
				or step.goalDistanceThreshold or 10) or 10
			okPresence = presenceDistance ~= nil and presenceDistance <= threshold
		else
			okPresence = false
		end
	end

	local okMonth = true
	if untilMonth ~= nil then
		local month = _getMonth1to12(context)
		local st = start
		if month ~= nil and st ~= nil then
			if st.monthIndex == nil then
				-- First evaluation: anchor the 0-based start month and a wrap counter.
				st.monthIndex = month - 1
				st.lastMonth = month
				st.monthWrap = 0
			elseif month ~= st.lastMonth then
				if month < st.lastMonth then
					st.monthWrap = st.monthWrap + 1
				end
				st.lastMonth = month
			end
			local currentIndex = st.monthWrap * 12 + (month - 1)
			local want = untilMonth - 1
			local delta = (want - st.monthIndex) % 12
			okMonth = currentIndex >= (st.monthIndex + delta)
		else
			okMonth = false
		end
	end

	local fulfilled = okDuration and okReal and okTime and okFromTime and okMonth and okPresence
	if fulfilled and runtime ~= nil and runtime.questWaitStart ~= nil then
		runtime.questWaitStart[step.id] = nil
	end
	local reason = "waiting"
	if fulfilled then
		reason = "wait elapsed"
	elseif not okPresence then
		reason = string.format("waiting for player presence at target (dist=%.1f m)", presenceDistance or -1)
	elseif not okFromTime then
		reason = "waiting for the time window"
	end
	return { handled = true, fulfilled = fulfilled, waited = fulfilled,
		present = okPresence, presenceDistance = presenceDistance,
		reason = reason }
end

-- field_sample: one sequential step owns a persisted field/point plan. Every point requires
-- on-foot presence and either its configured hold or cinematic to finish before a fresh FieldState
-- probe at that exact XZ is recorded and the next marker is advanced.
local function handleFieldSample(step, runtime, context)
	if step == nil or runtime == nil or IAQuestFieldSurvey == nil then
		return { handled = false, fulfilled = false, reason = "field-sample step or runtime is unavailable" }
	end
	local function cancelCinematic(reason)
		if runtime.questCinematic ~= nil then
			runtime.questCinematic[step.id] = nil
		end
		if IATimeSkipCinematic ~= nil and type(IATimeSkipCinematic.isActiveFor) == "function"
			and type(IATimeSkipCinematic.stop) == "function"
			and IATimeSkipCinematic.isActiveFor(runtime.id, step.id) then
			IATimeSkipCinematic.stop(reason)
		end
	end
	local plan, planError = IAQuestFieldSurvey.ensurePlan(runtime, step, context)
	if plan == nil then
		return { handled = true, fulfilled = false, resolved = false, reason = planError or "survey plan unavailable" }
	end
	local field, point = IAQuestFieldSurvey.getCurrentPoint(plan)
	if field == nil or point == nil then
		cancelCinematic("survey_complete")
		local complete = plan.completed == true
			and IAQuestFieldSurvey.getCompletedCount(plan) == IAQuestFieldSurvey.getRequiredCount(plan)
		return { handled = true, fulfilled = complete, completed = complete,
			reason = complete and "all field samples recorded" or "survey plan has an incomplete point" }
	end
	if not _isPlayerOnFoot(context) then
		plan.checkStartedAt = nil
		cancelCinematic("vehicle_entered")
		return { handled = true, fulfilled = false, present = false,
			completedSamples = IAQuestFieldSurvey.getCompletedCount(plan),
			requiredSamples = IAQuestFieldSurvey.getRequiredCount(plan),
			reason = "leave the vehicle and inspect the sample point on foot" }
	end
	local pose, poseError = _resolveStepPose(step, context)
	if pose == nil then
		cancelCinematic("target_unresolved")
		return { handled = true, fulfilled = false, resolved = false, reason = poseError or "sample point unresolved" }
	end
	local currentPosition = _resolveCurrentPosition(context)
	local threshold = tonumber(step.goalDistanceThreshold) or 8
	local distance = currentPosition ~= nil and _distanceToPose(currentPosition, pose) or nil
	if distance == nil or distance > threshold then
		plan.checkStartedAt = nil
		cancelCinematic("player_left")
		return { handled = true, fulfilled = false, present = false, distance = distance, position = pose,
			completedSamples = IAQuestFieldSurvey.getCompletedCount(plan),
			requiredSamples = IAQuestFieldSurvey.getRequiredCount(plan),
			reason = "visit the current field sample point" }
	end
	if step.cinematic == true then
		if IATimeSkipCinematic == nil or type(IATimeSkipCinematic.start) ~= "function"
			or type(IATimeSkipCinematic.isActiveFor) ~= "function" then
			return { handled = true, fulfilled = false, present = true, distance = distance, position = pose,
				reason = "inspection time-skip cinematic is unavailable; no sample was recorded" }
		end
		runtime.questCinematic = runtime.questCinematic or {}
		local cinematicState = runtime.questCinematic[step.id]
		if cinematicState ~= nil and (cinematicState.fieldIndex ~= plan.fieldIndex
			or cinematicState.pointIndex ~= plan.pointIndex) then
			cancelCinematic("survey_point_changed")
			cinematicState = nil
		end
		local cinematicSeconds = tonumber(step.cinematicSeconds) or 10
		if cinematicSeconds <= 0 then cinematicSeconds = 10 end
		if cinematicState == nil then
			local started = IATimeSkipCinematic.start({
				questId = runtime.id,
				stepId = step.id,
				seconds = cinematicSeconds,
				targetTimeScale = step.cinematicTargetTimeScale,
				lines = step.cinematicLines,
			})
			if not started then
				return { handled = true, fulfilled = false, present = true, distance = distance, position = pose,
					reason = "inspection cinematic could not start; stay on foot at the sample point and retry" }
			end
			cinematicState = {
				fieldIndex = plan.fieldIndex,
				pointIndex = plan.pointIndex,
				seconds = cinematicSeconds,
			}
			runtime.questCinematic[step.id] = cinematicState
		end
		if IATimeSkipCinematic.isActiveFor(runtime.id, step.id) then
			return { handled = true, fulfilled = false, present = true, distance = distance, position = pose,
				cinematic = true, cinematicActive = true,
				progress = type(IATimeSkipCinematic.getProgress) == "function"
					and IATimeSkipCinematic.getProgress() or 0,
				checkDurationSeconds = cinematicSeconds,
				reason = "inspecting sample point (time skip)" }
		end
		runtime.questCinematic[step.id] = nil
	end
	local now = _getRealSecondsNow(context)
	local duration = step.cinematic == true and 0
		or math.max(0, tonumber(step.checkDurationSeconds) or 3)
	if plan.checkStartedAt == nil then
		plan.checkStartedAt = now
	end
	local elapsed = (now ~= nil and plan.checkStartedAt ~= nil) and (now - plan.checkStartedAt) or 0
	local externallyConfirmed = context ~= nil and context.fieldSurveyCheckComplete == true
	if not externallyConfirmed and elapsed < duration then
		return { handled = true, fulfilled = false, present = true, distance = distance, position = pose,
			progress = duration > 0 and math.max(0, math.min(1, elapsed / duration)) or 0,
			completedSamples = IAQuestFieldSurvey.getCompletedCount(plan),
			requiredSamples = IAQuestFieldSurvey.getRequiredCount(plan),
			reason = string.format("inspect sample point (%.1fs remaining)", math.max(0, duration - elapsed)) }
	end
	local fieldState = type(IAHelper_getFieldStateAtWorldPosition) == "function"
		and IAHelper_getFieldStateAtWorldPosition(point.x, point.z) or nil
	if type(fieldState) ~= "table" then
		return { handled = true, fulfilled = false, present = true, distance = distance, position = pose,
			reason = "fresh FieldState probe unavailable at sample point" }
	end
	local fieldIndex, pointIndex = plan.fieldIndex, plan.pointIndex
	local recorded, observation = IAQuestFieldSurvey.recordObservation(plan, fieldIndex, pointIndex,
		fieldState, now)
	if not recorded then
		return { handled = true, fulfilled = false, reason = "sample point observation could not be recorded" }
	end
	plan.checkStartedAt = nil
	local completedSamples = IAQuestFieldSurvey.getCompletedCount(plan)
	local requiredSamples = IAQuestFieldSurvey.getRequiredCount(plan)
	local fulfilled = plan.completed == true and completedSamples == requiredSamples
	return {
		handled = true,
		fulfilled = fulfilled,
		checked = true,
		sampled = true,
		fieldId = observation.farmlandId,
		pointIndex = completedSamples,
		observation = observation,
		completedSamples = completedSamples,
		requiredSamples = requiredSamples,
		position = pose,
		reason = fulfilled and "all field sample observations recorded" or "sample observation recorded",
	}
end
IAQuestStepHandlers["field_sample"] = handleFieldSample
IAQuestStepHandlers["field_survey"] = handleFieldSample

-- check (inspect): the player must stand at the target AND hold still for
-- <checkDurationSeconds> (default 4) real seconds of "checking". It never completes on arrival:
-- stepping away resets the timer, so the step only finishes after a real, uninterrupted wait at
-- the spot. context.checkComplete / context.checked force-completes (external signal, tests).
--
-- R17: `<cinematic>true</cinematic>` runs the step as a time-skip cinematic instead of a silent
-- hold: IATimeSkipCinematic takes over the camera (~50 m above the player) and the game time scale
-- (~360x) for `<cinematicSeconds>` real seconds while the rotating overlay lines show the
-- checking text. Without a camera/time-scale (headless, no player) the handler transparently falls
-- back to the plain timed hold, so the step never depends on the cinematic being available.
IAQuestStepHandlers["check"] = function(step, runtime, context)
	if step == nil then
		return { handled = false, fulfilled = false, reason = "step is nil" }
	end
	if context ~= nil and (context.checkComplete == true or context.checked == true) then
		return { handled = true, fulfilled = true, checked = true, reason = "check finished (external signal)" }
	end
	local duration = tonumber(step.checkDurationSeconds) or IAQuestStepHandlers.CHECK_DEFAULT_DURATION_SEC
	local pose, poseErr = _resolveStepPose(step, context)
	if pose == nil then
		return { handled = true, fulfilled = false, resolved = false, reason = poseErr or "check target unresolved" }
	end
	local currentPosition = _resolveCurrentPosition(context)
	local threshold = tonumber((context and context.goalDistanceThreshold)
		or (step and step.goalDistanceThreshold) or 5) or 5
	local dist = nil
	local present = false
	if currentPosition ~= nil then
		dist = _distanceToPose(currentPosition, pose)
		present = dist ~= nil and dist <= threshold
	end
	if not present then
		-- Leaving the target resets the hold so a brief arrival can never complete the step.
		if runtime ~= nil and runtime.questCheckStart ~= nil then
			runtime.questCheckStart[step.id] = nil
		end
		-- ... and aborts a running time-skip cinematic for this step (the player walked away
		-- mid-check): time scale + camera are restored, returning to the spot restarts the skip.
		if step.cinematic == true and IATimeSkipCinematic ~= nil
			and type(IATimeSkipCinematic.isActiveFor) == "function"
			and IATimeSkipCinematic.isActiveFor(runtime ~= nil and runtime.id or nil, step.id) then
			IATimeSkipCinematic.stop("player_left")
			if runtime ~= nil and runtime.questCinematic ~= nil then
				runtime.questCinematic[step.id] = nil
			end
		end
		return {
			handled = true, fulfilled = false, present = false, distance = dist, position = pose,
			checkDurationSeconds = duration,
			reason = "stand at the target to check it"
		}
	end

	-- R17 time-skip cinematic: start it once the player is in place, fulfil when it ends.
	if step.cinematic == true and IATimeSkipCinematic ~= nil and type(IATimeSkipCinematic.start) == "function" then
		local cinematicSeconds = tonumber(step.cinematicSeconds) or duration
		if cinematicSeconds <= 0 then
			cinematicSeconds = duration
		end
		if runtime ~= nil then
			runtime.questCinematic = runtime.questCinematic or {}
		end
		local cinematicState = runtime ~= nil and runtime.questCinematic[step.id] or nil
		if cinematicState == nil then
			local started = IATimeSkipCinematic.start({
				questId = runtime ~= nil and runtime.id or nil,
				stepId = step.id,
				seconds = cinematicSeconds,
				targetTimeScale = step.cinematicTargetTimeScale,
				lines = step.cinematicLines,
			})
			if started then
				cinematicState = { seconds = cinematicSeconds }
				if runtime ~= nil then
					runtime.questCinematic[step.id] = cinematicState
				end
			end
			-- started == false (no camera / no mission): fall through to the plain timed hold below.
		end
		if cinematicState ~= nil then
			if IATimeSkipCinematic.isActiveFor(runtime ~= nil and runtime.id or nil, step.id) then
				return {
					handled = true, fulfilled = false, present = true, distance = dist, position = pose,
					cinematic = true, cinematicActive = true,
					progress = IATimeSkipCinematic.getProgress(),
					checkDurationSeconds = cinematicSeconds,
					reason = "checking… (time skip)"
				}
			end
			-- The skip finished: the camera/time scale are restored, the step is done.
			if runtime ~= nil then
				runtime.questCinematic[step.id] = nil
			end
			return {
				handled = true, fulfilled = true, checked = true, present = true, distance = dist,
				position = pose, cinematic = true, cinematicCompleted = true,
				progress = 1, checkDurationSeconds = cinematicSeconds,
				reason = "check finished (time skip)"
			}
		end
	end

	local now = _getRealSecondsNow(context)

	if runtime ~= nil then
		runtime.questCheckStart = runtime.questCheckStart or {}
		if runtime.questCheckStart[step.id] == nil then
			runtime.questCheckStart[step.id] = now
		end
	end
	local start = runtime ~= nil and runtime.questCheckStart[step.id] or now
	local elapsed = (now ~= nil and start ~= nil) and (now - start) or 0
	local progress = 0
	if duration > 0 then
		progress = math.max(0, math.min(1, elapsed / duration))
	end
	local fulfilled = elapsed >= duration
	if fulfilled and runtime ~= nil and runtime.questCheckStart ~= nil then
		runtime.questCheckStart[step.id] = nil
	end
	return {
		handled = true, fulfilled = fulfilled, present = true, distance = dist, position = pose,
		progress = progress, checkDurationSeconds = duration,
		reason = fulfilled and "check finished"
			or string.format("checking… %.1fs remaining", math.max(0, duration - elapsed))
	}
end

-- dismantle_world_object: a static map object (bench, street lamp, ...) was dismantled in the world.
-- The keybind handler (IAWorldObjectTransport) hides the static node and spawns the movable prop in
-- its place, then records the result on runtime.iaWorldObjectDismantled.
IAQuestStepHandlers["dismantle_world_object"] = function(step, runtime, context)
	if step == nil then
		return { handled = false, fulfilled = false, reason = "step is nil" }
	end
	local dismantled = (runtime ~= nil and runtime.iaWorldObjectDismantled == true)
		or (context ~= nil and context.worldObjectDismantled == true)
	local count = runtime ~= nil and runtime.iaWorldObjectsDismantled ~= nil
		and #runtime.iaWorldObjectsDismantled or 0
	local required = runtime ~= nil and tonumber(runtime.iaWorldObjectsDismantleRequired)
		or (tonumber(step.amountMax) or tonumber(step.amount) or 1)
	return {
		handled = true,
		fulfilled = dismantled,
		dismantled = dismantled,
		count = count,
		required = required,
		reason = dismantled and "world object(s) dismantled"
			or string.format("dismantle the objects (SHIFT+B nearby, %d/%d)", count, required)
	}
end

-- install_world_object: the transported prop was re-installed as a static object at the target.
-- The keybind handler removes the prop and re-shows the static node, then records the result on
-- runtime.iaWorldObjectInstalled.
IAQuestStepHandlers["install_world_object"] = function(step, runtime, context)
	if step == nil then
		return { handled = false, fulfilled = false, reason = "step is nil" }
	end
	local installed = (runtime ~= nil and runtime.iaWorldObjectInstalled == true)
		or (context ~= nil and context.worldObjectInstalled == true)
	return {
		handled = true,
		fulfilled = installed,
		installed = installed,
		reason = installed and "world object installed" or "install the object (SHIFT+B near the target)"
	}
end

-- ============================================================================
-- Phase C step handlers (vehicle condition + snow). All probes are nil-safe; a
-- missing spec leaves the amount nil and the step unfulfilled instead of erroring.
-- ============================================================================

--- True for a step that explicitly targets whatever the player drives right now (opt-in; no quest
--- definition uses it, it exists so the old fallback is never silently reinstated).
local function _stepWantsPlayerVehicle(step)
	if step == nil then
		return false
	end
	return step.usePlayerVehicle == true or tostring(step.vehicle or "") == "player"
end

--- Engine vehicle of a fuel/dirt/wear probe. The player's current vehicle is used only for a step
--- that asks for it: as a silent fallback every active refuel quest read the tank of the car the
--- player sat in and completed together while its own car was still empty (R37). The quest machine
--- is resolved by IAQuestManager:_resolveQuestConditionVehicle.
local function _resolveConditionVehicle(step, context)
	if context ~= nil then
		if context.questTargetVehicle ~= nil then
			return context.questTargetVehicle
		end
		if context.spawnedVehicle ~= nil then
			return context.spawnedVehicle
		end
		if _stepWantsPlayerVehicle(step) then
			if context.vehicle ~= nil then
				return context.vehicle
			end
			if context.currentVehicle ~= nil then
				return context.currentVehicle
			end
		end
	end
	return nil
end

--- Shared result for a condition step whose quest machine could not be resolved: never fulfilled on
--- the player's own vehicle, and phrased so a playtest log names the real cause.
local function _unresolvedVehicleResult(step)
	return {
		handled = true,
		fulfilled = false,
		vehicleUnresolved = true,
		reason = string.format("quest target vehicle unresolved (step %s is never fulfilled on the player's vehicle)",
			tostring(step ~= nil and step.id or "?"))
	}
end

-- dirty_vehicle: the quest vehicle must be at least <minAmount> dirty (default 0.2).
-- Fulfilled while the vehicle is dirtier than the threshold; the quest hands this
-- state to the player (the player may also dirt it naturally while driving).
IAQuestStepHandlers["dirty_vehicle"] = function(step, runtime, context)
	if step == nil then
		return { handled = false, fulfilled = false, reason = "step is nil" }
	end
	if context ~= nil and context.vehicleDirtReady == true then
		return { handled = true, fulfilled = true, reason = "vehicle dirtied (external signal)" }
	end
	local minAmount = tonumber(step.minAmount) or tonumber(step.amount) or 0.2
	local vehicle = _resolveConditionVehicle(step, context)
	if vehicle == nil then
		return _unresolvedVehicleResult(step)
	end
	local amount = nil
	if IAQuestVehicleCondition ~= nil then
		amount = IAQuestVehicleCondition.getDirtAmount(vehicle)
	end
	if amount == nil and context ~= nil then
		amount = tonumber(context.vehicleDirt)
	end
	local fulfilled = amount ~= nil and amount >= minAmount
	return {
		handled = true,
		fulfilled = fulfilled,
		dirt = amount,
		reason = fulfilled and "vehicle dirtied" or string.format("vehicle not dirty enough (dirt=%s, min=%.2f)", tostring(amount), minAmount)
	}
end

-- wash_vehicle: the quest vehicle must be cleaned to <= <maxAmount> dirt (default 0.05).
IAQuestStepHandlers["wash_vehicle"] = function(step, runtime, context)
	if step == nil then
		return { handled = false, fulfilled = false, reason = "step is nil" }
	end
	if context ~= nil and context.vehicleWashed == true then
		return { handled = true, fulfilled = true, reason = "vehicle washed (external signal)" }
	end
	local maxAmount = tonumber(step.maxAmount) or tonumber(step.amount) or 0.05
	local vehicle = _resolveConditionVehicle(step, context)
	if vehicle == nil then
		return _unresolvedVehicleResult(step)
	end
	local amount = nil
	if IAQuestVehicleCondition ~= nil then
		amount = IAQuestVehicleCondition.getDirtAmount(vehicle)
	end
	if amount == nil and context ~= nil then
		amount = tonumber(context.vehicleDirt)
	end
	local fulfilled = amount ~= nil and amount <= maxAmount
	return {
		handled = true,
		fulfilled = fulfilled,
		dirt = amount,
		reason = fulfilled and "vehicle washed" or string.format("vehicle still dirty (dirt=%s, max=%.2f)", tostring(amount), maxAmount)
	}
end

-- refuel_vehicle: the quest vehicle's fuel must be at least <minAmount> litres (default 1).
-- <requireFullTank>true</requireFullTank> raises the threshold to the vehicle's own tank capacity,
-- i.e. "fill it up" (no station is implied — any fill source counts).
-- Steps with <requireFuelStation>true</requireFuelStation> additionally require the fuel to be
-- put in at a real fuel/charging station (PlaceableBuyingStation load trigger currently filling
-- the vehicle), so a pre-seeded or console-filled tank cannot complete the step on approach.
-- A map without any buying station degrades to the fuel-amount check (documented degraded mode,
-- same policy as repair_vehicle without a workshop trigger).
local REFUEL_FULL_TANK_TOLERANCE_L = 1

IAQuestStepHandlers["refuel_vehicle"] = function(step, runtime, context)
	if step == nil then
		return { handled = false, fulfilled = false, reason = "step is nil" }
	end
	if context ~= nil and context.vehicleRefueled == true then
		return { handled = true, fulfilled = true, reason = "vehicle refuelled (external signal)" }
	end
	local minAmount = tonumber(step.minAmount) or tonumber(step.amount) or 1
	local vehicle = _resolveConditionVehicle(step, context)
	if vehicle == nil then
		return _unresolvedVehicleResult(step)
	end
	local amount = nil
	if IAQuestVehicleCondition ~= nil then
		amount = IAQuestVehicleCondition.getFuelAmount(vehicle)
	end
	if amount == nil and context ~= nil then
		amount = tonumber(context.vehicleFuel)
	end
	-- <requireFullTank>true</requireFullTank>: "fill it up" — the threshold becomes the vehicle's
	-- own tank capacity minus REFUEL_FULL_TANK_TOLERANCE_L (the load trigger stops exactly at
	-- capacity, and a fuel unit may report fractions below it).
	local threshold = minAmount
	if step.requireFullTank == true and IAQuestVehicleCondition ~= nil then
		local capacity = IAQuestVehicleCondition.getFuelCapacity(vehicle)
		if capacity ~= nil and capacity > 0 then
			threshold = math.max(minAmount, capacity - REFUEL_FULL_TANK_TOLERANCE_L)
		end
	end
	local fulfilled = amount ~= nil and amount >= threshold
	local reason = fulfilled and "vehicle refuelled" or string.format("vehicle not refuelled (fuel=%s, min=%s)", tostring(amount), tostring(threshold))
	if fulfilled and step.requireFuelStation == true and IAQuestVehicleCondition ~= nil then
		local atStation, stationReason = IAQuestVehicleCondition.isVehicleRefuellingAtStation(vehicle)
		if not atStation then
			if stationReason == "no fuel/charging station on the map"
				or stationReason == "no placeable system" then
				-- Degraded mode, same policy as repair_vehicle's "no workshop on this map": a map
				-- without any buying station can never satisfy the gate, so the fuel amount alone
				-- completes the step instead of soft-locking the quest.
				reason = "vehicle refuelled (no fuel station on this map)"
			else
				fulfilled = false
				reason = "vehicle not refuelled at a fuel station (" .. tostring(stationReason) .. ")"
			end
		end
	end
	return {
		handled = true,
		fulfilled = fulfilled,
		fuel = amount,
		reason = reason
	}
end

-- repair_vehicle: the quest vehicle's damage must be repaired to <= <maxAmount> (default 0.05).
-- Steps with <requireWorkshop>true</requireWorkshop> only complete at a REAL map workshop repair
-- trigger: the vehicle must sit inside the PlaceableWorkshop sellTriggerNode area and the player
-- must stand at its player trigger (the same condition the game requires to open the workshop UI).
-- The temporary ownership transfer is granted for the WHOLE step (as soon as the step is current
-- and its vehicle exists), so the workshop list keeps showing the borrowed unit while the player
-- drives into the area; the positional workshop check below is for COMPLETION only. The original
-- owner is restored on step completion and on quest cleanup
-- (IAQuestVehicleCondition.releaseWorkshopRepairAccess). The pre-repair price is snapshotted when
-- the step becomes current and reimbursed exactly once when it fulfils, because the workshop bills
-- the (temporarily) owning player farm while the reward is a static XML amount.
IAQuestStepHandlers["repair_vehicle"] = function(step, runtime, context)
	if step == nil then
		return { handled = false, fulfilled = false, reason = "step is nil" }
	end
	if context ~= nil and context.vehicleRepaired == true then
		return { handled = true, fulfilled = true, reason = "vehicle repaired (external signal)" }
	end
	local maxAmount = tonumber(step.maxAmount) or tonumber(step.amount) or 0.05
	local vehicle = _resolveConditionVehicle(step, context)
	if vehicle == nil then
		return _unresolvedVehicleResult(step)
	end
	local amount = nil
	if IAQuestVehicleCondition ~= nil then
		amount = IAQuestVehicleCondition.getDamageAmount(vehicle)
	end
	if amount == nil and context ~= nil then
		amount = tonumber(context.vehicleWear)
	end
	local fulfilled = amount ~= nil and amount <= maxAmount
	local reason = fulfilled and "vehicle repaired" or string.format("vehicle still damaged (wear=%s, max=%.2f)", tostring(amount), maxAmount)

	if step.requireWorkshop == true and IAQuestVehicleCondition ~= nil then
		-- Whole-step temporary ownership: grant it up front (idempotent) and remember the
		-- pre-repair price once, so the reimbursement reflects the real workshop bill.
		if vehicle ~= nil then
			IAQuestVehicleCondition.grantWorkshopRepairAccess(runtime, vehicle)
			IAQuestVehicleCondition.snapshotRepairPrice(runtime, step.id, vehicle)
		end
		local workshops = IAQuestVehicleCondition.getWorkshopSellingPoints()
		-- Positional completion check only: the repair still has to happen at a real workshop.
		local workshop = IAQuestVehicleCondition.findWorkshopForRepair(vehicle)
		if fulfilled and workshop == nil then
			if #workshops == 0 then
				-- No PlaceableWorkshop on this map: degrade to the damage check instead of
				-- soft-locking the quest (documented degraded mode).
				reason = "vehicle repaired (no workshop on this map)"
			else
				fulfilled = false
				reason = "repair only counts at a real workshop trigger (park inside the workshop area and step out)"
			end
		elseif fulfilled then
			reason = "vehicle repaired at workshop"
		end
	end

	if fulfilled and step.requireWorkshop == true and IAQuestVehicleCondition ~= nil then
		-- Reimburse the actual workshop bill first (idempotent), then restore the owner.
		IAQuestVehicleCondition.refundRepairCost(runtime, step.id, vehicle)
		IAQuestVehicleCondition.releaseWorkshopRepairAccess(runtime)
	end

	return {
		handled = true,
		fulfilled = fulfilled,
		wear = amount,
		reason = reason
	}
end

-- clear_snow: snow must be cleared at the step position (snow depth 0 / "none"), or an explicit
-- snow-cleared signal must be present. Uses the nil-safe IAQuestSnowHelper probe.
IAQuestStepHandlers["clear_snow"] = function(step, runtime, context)
	if step == nil then
		return { handled = false, fulfilled = false, reason = "step is nil" }
	end
	if context ~= nil and context.snowCleared == true then
		return { handled = true, fulfilled = true, reason = "snow cleared (external signal)" }
	end
	local state, depth = nil, nil
	if IAQuestSnowHelper ~= nil then
		state = IAQuestSnowHelper.getSnowState()
		depth = IAQuestSnowHelper.getSnowDepth()
	end
	if context ~= nil and state == nil then
		state = context.snowState
		depth = context.snowDepth
	end
	local fulfilled = state == "none" or (depth ~= nil and depth <= 0)
	return {
		handled = true,
		fulfilled = fulfilled,
		snowState = state,
		snowDepth = depth,
		reason = fulfilled and "snow cleared" or "snow still present"
	}
end

-- ============================================================================
-- Bulk hauling step handlers (load_bulk / deliver_bulk). Completion is decided by
-- REAL fill-unit / silo fill levels — proximity to a silo alone never completes them.
-- ============================================================================

--- Resolve the quest vehicle that can actually carry the requested fill type: the step's
--- <vehicleRef> provisioned package first, then any provisioned vehicle, then the context vehicle.
local function _resolveBulkVehicle(step, runtime, context, fillTypeIndex)
	local candidates = {}
	local seen = {}
	local function add(vehicle)
		if vehicle ~= nil and not seen[vehicle] then
			seen[vehicle] = true
			table.insert(candidates, vehicle)
		end
	end
	if context ~= nil then
		add(context.questTargetVehicle)
		add(context.spawnedVehicle)
		add(context.vehicle)
		add(context.currentVehicle)
	end
	if runtime ~= nil and runtime.questProvisionedVehicles ~= nil then
		local ref = step ~= nil and step.vehicleRef or nil
		if ref ~= nil then
			local record = runtime.questProvisionedVehicles[ref]
			if record ~= nil then
				add(record.vehicle)
				if type(record.vehicles) == "table" then
					for _, vehicle in ipairs(record.vehicles) do
						add(vehicle)
					end
				end
			end
		else
			for _, record in pairs(runtime.questProvisionedVehicles) do
				if record ~= nil then
					add(record.vehicle)
					if type(record.vehicles) == "table" then
						for _, vehicle in ipairs(record.vehicles) do
							add(vehicle)
						end
					end
				end
			end
		end
	end
	-- R15 B2: a character-borrowed convoy (tractor/truck + attached trailer) reserves the trailer
	-- through attach_vehicle/detach_vehicle selectors rather than a second spawn_vehicle step. The
	-- trailer is the unit that actually carries the bulk, so include every reserved/borrowed fleet
	-- unit in the carrier search.
	if runtime ~= nil then
		if runtime.questBorrowedVehicle ~= nil and runtime.questBorrowedVehicle.vehicle ~= nil then
			add(runtime.questBorrowedVehicle.vehicle)
		end
		if type(runtime.questReservedVehicles) == "table" then
			for _, ia in ipairs(runtime.questReservedVehicles) do
				if ia ~= nil and ia.vehicle ~= nil then
					add(ia.vehicle)
				end
			end
		end
	end
	if IAQuestVehicleCondition ~= nil then
		return IAQuestVehicleCondition.findVehicleSupportingFillType(candidates, fillTypeIndex)
	end
	return candidates[1]
end

--- Resolve the target/source silo placeable of a bulk step from its <position> (siloSource/siloTarget).
local function _resolveBulkSilo(step, runtime, context)
	if step == nil or step.position == nil then
		return nil
	end
	local pose, _ = _resolvePositionWithRuntime(step.position, runtime, context)
	if pose ~= nil and pose.silo ~= nil then
		return pose.silo
	end
	if pose ~= nil and pose.place ~= nil and pose.place.spec_silo ~= nil then
		return pose.place
	end
	return nil
end

-- load_bulk: the quest vehicle/trailer must contain at least <amount> (or <minAmount>) litres of
-- <fillType>. Proximity to the source silo never fulfils it — only the real fill-unit level does.
IAQuestStepHandlers["load_bulk"] = function(step, runtime, context)
	if step == nil then
		return { handled = false, fulfilled = false, reason = "step is nil" }
	end
	if context ~= nil and context.bulkLoaded == true then
		return { handled = true, fulfilled = true, reason = "bulk loaded (external signal)" }
	end
	local amount = tonumber(step.amount) or tonumber(step.minAmount)
	if amount == nil or amount <= 0 then
		return { handled = true, fulfilled = false, reason = "load_bulk amount missing or invalid" }
	end
	local fillTypeIndex = nil
	if IAQuestVehicleCondition ~= nil then
		fillTypeIndex = IAQuestVehicleCondition.resolveFillTypeIndex(step.fillType)
	end
	if fillTypeIndex == nil then
		return { handled = true, fulfilled = false, reason = "fill type unresolved: " .. tostring(step.fillType) }
	end
	local vehicle = _resolveBulkVehicle(step, runtime, context, fillTypeIndex)
	if vehicle == nil then
		return { handled = true, fulfilled = false, reason = "no provisioned vehicle can carry " .. tostring(step.fillType) }
	end
	local current = 0
	if IAQuestVehicleCondition ~= nil then
		local level = IAQuestVehicleCondition.getFillUnitFillLevelForFillType(vehicle, fillTypeIndex)
		if level ~= nil then
			current = level
		end
	end
	local fulfilled = current >= amount
	return {
		handled = true,
		fulfilled = fulfilled,
		fillTypeIndex = fillTypeIndex,
		fillLevel = current,
		vehicle = vehicle,
		reason = fulfilled and "bulk loaded"
			or string.format("bulk not loaded (fill=%s L, need=%s L)", tostring(current), tostring(amount))
	}
end

-- deliver_bulk: the loaded bulk must actually leave the trailer (fill-unit level dropped by
-- >= <amount>) and/or enter the target silo (storage level rose by >= <amount>). The baseline is
-- captured when the step first runs, so approaching the silo with a still-full trailer never
-- fulfils it.
IAQuestStepHandlers["deliver_bulk"] = function(step, runtime, context)
	if step == nil then
		return { handled = false, fulfilled = false, reason = "step is nil" }
	end
	if context ~= nil and context.bulkDelivered == true then
		return { handled = true, fulfilled = true, reason = "bulk delivered (external signal)" }
	end
	local amount = tonumber(step.amount) or tonumber(step.minAmount)
	if amount == nil or amount <= 0 then
		return { handled = true, fulfilled = false, reason = "deliver_bulk amount missing or invalid" }
	end
	local fillTypeIndex = nil
	if IAQuestVehicleCondition ~= nil then
		fillTypeIndex = IAQuestVehicleCondition.resolveFillTypeIndex(step.fillType)
	end
	if fillTypeIndex == nil then
		return { handled = true, fulfilled = false, reason = "fill type unresolved: " .. tostring(step.fillType) }
	end
	local vehicle = _resolveBulkVehicle(step, runtime, context, fillTypeIndex)
	local silo = _resolveBulkSilo(step, runtime, context)
	if silo == nil then
		return { handled = true, fulfilled = false, reason = "target silo unresolved" }
	end
	local state = runtime ~= nil and runtime.questBulkState or nil
	if state == nil then
		state = {}
		if runtime ~= nil then
			runtime.questBulkState = state
		end
	end
	local record = state[step.id]
	if record == nil or record.fillTypeIndex ~= fillTypeIndex or record.siloUniqueId ~= silo.uniqueId then
		local vehicleBaseline = nil
		local siloBaseline = nil
		if IAQuestVehicleCondition ~= nil then
			if vehicle ~= nil then
				vehicleBaseline = IAQuestVehicleCondition.getFillUnitFillLevelForFillType(vehicle, fillTypeIndex)
			end
			siloBaseline = IAQuestVehicleCondition.getSiloFillLevelForFillType(silo, fillTypeIndex)
		end
		record = {
			fillTypeIndex = fillTypeIndex,
			siloUniqueId = silo.uniqueId,
			vehicleBaseline = vehicleBaseline,
			siloBaseline = siloBaseline,
		}
		state[step.id] = record
	end
	local currentVehicle = 0
	local currentSilo = 0
	if IAQuestVehicleCondition ~= nil then
		if vehicle ~= nil then
			currentVehicle = IAQuestVehicleCondition.getFillUnitFillLevelForFillType(vehicle, fillTypeIndex) or 0
		end
		currentSilo = IAQuestVehicleCondition.getSiloFillLevelForFillType(silo, fillTypeIndex) or 0
	end
	local vehicleBaseline = record.vehicleBaseline or 0
	local siloBaseline = record.siloBaseline or 0
	local unloaded = vehicleBaseline - currentVehicle
	local stored = currentSilo - siloBaseline
	local fulfilled = (record.vehicleBaseline ~= nil and unloaded >= amount) or (record.siloBaseline ~= nil and stored >= amount)
	return {
		handled = true,
		fulfilled = fulfilled,
		fillTypeIndex = fillTypeIndex,
		vehicle = vehicle,
		silo = silo,
		unloaded = unloaded,
		stored = stored,
		reason = fulfilled and "bulk delivered"
			or string.format("bulk not delivered (unloaded=%s L, stored=%s L, need=%s L)",
				tostring(unloaded), tostring(stored), tostring(amount))
	}
end
