--
-- FS25 - InteractiveNeighbours - Quest Vehicle Condition Probes
--
-- @Interface: 1.0.0.0
-- @Author: AirFoxTwo
-- @Date: 16.10.2026
-- @Version: 1.0.0.0
-- Nil-safe probe helpers for the Phase-B game-API topics (dirt, wear/repair, fuel, weather, snow)
-- and the Phase-C quest condition/step wiring. Every engine call is pcall-guarded and every
-- accessor falls back through the known spec layouts, so a missing spec or a future engine change
-- degrades to a readable nil instead of a Lua error.
--
-- Pure module: no IANeighbours instance required.

IAQuestVehicleCondition = {}

-- ============================================================================
-- Vehicle resolution
-- ============================================================================

--- Player's current vehicle, else the nearest live vehicle (within the optional radius).
-- @param table|nil context quest context (may carry vehicle / targetVehicle)
-- @param number|nil radiusM nearest-vehicle search radius (nil = 60 m)
--- @return table|nil
function IAQuestVehicleCondition.resolveVehicle(context, radiusM)
	if context ~= nil then
		if context.vehicle ~= nil then
			return context.vehicle
		end
		if context.targetVehicle ~= nil then
			return context.targetVehicle
		end
		if context.currentVehicle ~= nil then
			return context.currentVehicle
		end
		if context.spawnedVehicle ~= nil then
			return context.spawnedVehicle
		end
	end
	if g_localPlayer ~= nil and type(g_localPlayer.getCurrentVehicle) == "function" then
		local ok, vehicle = IAsafeCall("IAQuestVehicleCondition", g_localPlayer.getCurrentVehicle, g_localPlayer)
		if ok and vehicle ~= nil then
			return vehicle
		end
	end
	-- Nearest live vehicle fallback (for console probes without a quest context).
	local vehicles = g_currentMission ~= nil and g_currentMission.vehicleSystem ~= nil
		and g_currentMission.vehicleSystem.vehicles or nil
	if vehicles == nil then
		return nil
	end
	local radius = radiusM or 60
	local px, pz = nil, nil
	if g_localPlayer ~= nil and type(g_localPlayer.getPosition) == "function" then
		local ok, x, _, z = IAsafeCall("IAQuestVehicleCondition", g_localPlayer.getPosition, g_localPlayer)
		if ok then
			px, pz = x, z
		end
	end
	local best, bestDistSq = nil, nil
	for _, vehicle in ipairs(vehicles) do
		if vehicle ~= nil and vehicle.rootNode ~= nil and not vehicle.isDeleted then
			if px == nil then
				return vehicle
			end
			local ok, x, _, z = IAsafeCall("IAQuestVehicleCondition", getWorldTranslation, vehicle.rootNode)
			if ok and x ~= nil then
				local dx = x - px
				local dz = z - pz
				local distSq = dx * dx + dz * dz
				if bestDistSq == nil or distSq < bestDistSq then
					best, bestDistSq = vehicle, distSq
				end
			end
		end
	end
	if best ~= nil and (radius <= 0 or bestDistSq == nil or bestDistSq <= radius * radius) then
		return best
	end
	return nil
end

-- ============================================================================
-- Dirt (Washable)
-- ============================================================================

--- Dirt amount 0..1 of a vehicle (nil when the vehicle has no Washable spec).
function IAQuestVehicleCondition.getDirtAmount(vehicle)
	if vehicle == nil then
		return nil
	end
	if vehicle.getDirtAmount ~= nil then
		local ok, amount = IAsafeCall("IAQuestVehicleCondition", vehicle.getDirtAmount, vehicle)
		if ok and amount ~= nil then
			return tonumber(amount)
		end
	end
	if vehicle.spec_washable ~= nil and vehicle.spec_washable.getDirtAmount ~= nil then
		local ok, amount = IAsafeCall("IAQuestVehicleCondition", vehicle.spec_washable.getDirtAmount, vehicle.spec_washable)
		if ok and amount ~= nil then
			return tonumber(amount)
		end
	end
	if vehicle.spec_washable ~= nil and vehicle.spec_washable.dirtAmount ~= nil then
		return tonumber(vehicle.spec_washable.dirtAmount)
	end
	return nil
end

function IAQuestVehicleCondition.setDirtAmount(vehicle, amount)
	if vehicle == nil or amount == nil then
		return false
	end
	local value = math.max(0, math.min(1, tonumber(amount)))
	if vehicle.setDirtAmount ~= nil then
		local ok = IAsafeCall("IAQuestVehicleCondition", vehicle.setDirtAmount, vehicle, value)
		if ok then
			return true
		end
	end
	if vehicle.spec_washable ~= nil and vehicle.spec_washable.setDirtAmount ~= nil then
		local ok = IAsafeCall("IAQuestVehicleCondition", vehicle.spec_washable.setDirtAmount, vehicle.spec_washable, value)
		if ok then
			return true
		end
	end
	-- Specs that expose only the data field (no setter): write it, mirroring the read path.
	if vehicle.spec_washable ~= nil and vehicle.spec_washable.dirtAmount ~= nil then
		vehicle.spec_washable.dirtAmount = value
		return true
	end
	return false
end

function IAQuestVehicleCondition.addDirtAmount(vehicle, amount)
	if vehicle == nil or amount == nil then
		return false
	end
	local value = tonumber(amount)
	if vehicle.addDirtAmount ~= nil then
		local ok = IAsafeCall("IAQuestVehicleCondition", vehicle.addDirtAmount, vehicle, value)
		if ok then
			return true
		end
	end
	if vehicle.spec_washable ~= nil and vehicle.spec_washable.addDirtAmount ~= nil then
		local ok = IAsafeCall("IAQuestVehicleCondition", vehicle.spec_washable.addDirtAmount, vehicle.spec_washable, value)
		if ok then
			return true
		end
	end
	-- Field-only fallback: accumulate on the current value and clamp like the setter path.
	if vehicle.spec_washable ~= nil and vehicle.spec_washable.dirtAmount ~= nil then
		local current = IAQuestVehicleCondition.getDirtAmount(vehicle) or 0
		vehicle.spec_washable.dirtAmount = math.max(0, math.min(1, current + value))
		return true
	end
	return false
end

-- ============================================================================
-- Wear / Repair (Wearable)
-- ============================================================================

--- Damage amount 0..1 of a vehicle (nil when the vehicle has no Wearable spec).
function IAQuestVehicleCondition.getDamageAmount(vehicle)
	if vehicle == nil then
		return nil
	end
	if vehicle.getDamageAmount ~= nil then
		local ok, amount = IAsafeCall("IAQuestVehicleCondition", vehicle.getDamageAmount, vehicle)
		if ok and amount ~= nil then
			return tonumber(amount)
		end
	end
	if vehicle.spec_wearable ~= nil and vehicle.spec_wearable.getDamageAmount ~= nil then
		local ok, amount = IAsafeCall("IAQuestVehicleCondition", vehicle.spec_wearable.getDamageAmount, vehicle.spec_wearable)
		if ok and amount ~= nil then
			return tonumber(amount)
		end
	end
	if vehicle.spec_wearable ~= nil and vehicle.spec_wearable.damageAmount ~= nil then
		return tonumber(vehicle.spec_wearable.damageAmount)
	end
	if vehicle.damageAmount ~= nil then
		return tonumber(vehicle.damageAmount)
	end
	return nil
end

function IAQuestVehicleCondition.setDamageAmount(vehicle, amount)
	if vehicle == nil or amount == nil then
		return false
	end
	local value = math.max(0, math.min(1, tonumber(amount)))
	if vehicle.setDamageAmount ~= nil then
		local ok = IAsafeCall("IAQuestVehicleCondition", vehicle.setDamageAmount, vehicle, value)
		if ok then
			return true
		end
	end
	if vehicle.spec_wearable ~= nil and vehicle.spec_wearable.setDamageAmount ~= nil then
		local ok = IAsafeCall("IAQuestVehicleCondition", vehicle.spec_wearable.setDamageAmount, vehicle.spec_wearable, value)
		if ok then
			return true
		end
	end
	-- Field-only fallback, mirroring the read path (spec field, then vehicle field).
	if vehicle.spec_wearable ~= nil and vehicle.spec_wearable.damageAmount ~= nil then
		vehicle.spec_wearable.damageAmount = value
		return true
	end
	if vehicle.damageAmount ~= nil then
		vehicle.damageAmount = value
		return true
	end
	return false
end

function IAQuestVehicleCondition.addDamageAmount(vehicle, amount)
	if vehicle == nil or amount == nil then
		return false
	end
	local value = tonumber(amount)
	if vehicle.addDamageAmount ~= nil then
		local ok = IAsafeCall("IAQuestVehicleCondition", vehicle.addDamageAmount, vehicle, value)
		if ok then
			return true
		end
	end
	if vehicle.spec_wearable ~= nil and vehicle.spec_wearable.addDamageAmount ~= nil then
		local ok = IAsafeCall("IAQuestVehicleCondition", vehicle.spec_wearable.addDamageAmount, vehicle.spec_wearable, value)
		if ok then
			return true
		end
	end
	if vehicle.spec_wearable ~= nil and vehicle.spec_wearable.damageAmount ~= nil then
		local current = IAQuestVehicleCondition.getDamageAmount(vehicle) or 0
		vehicle.spec_wearable.damageAmount = math.max(0, math.min(1, current + value))
		return true
	end
	if vehicle.damageAmount ~= nil then
		local current = IAQuestVehicleCondition.getDamageAmount(vehicle) or 0
		vehicle.damageAmount = math.max(0, math.min(1, current + value))
		return true
	end
	return false
end

--- Full repair of a vehicle. Uses the player's wallet-safe engine path; returns false when the
--- vehicle has no wearable spec or the repair call failed.
function IAQuestVehicleCondition.repairVehicle(vehicle)
	if vehicle == nil then
		return false
	end
	if vehicle.repairVehicle ~= nil then
		local ok = IAsafeCall("IAQuestVehicleCondition", vehicle.repairVehicle, vehicle)
		if ok then
			return true
		end
	end
	if vehicle.spec_wearable ~= nil and vehicle.spec_wearable.repairVehicle ~= nil then
		local ok = IAsafeCall("IAQuestVehicleCondition", vehicle.spec_wearable.repairVehicle, vehicle.spec_wearable)
		if ok then
			return true
		end
	end
	return false
end

-- ============================================================================
-- Repair cost reimbursement (requireWorkshop repair steps)
-- ============================================================================

--- Absolute cap for a single repair reimbursement. The engine repair price is bounded by 9 % of
--- the vehicle price (Wearable.calculateRepairPrice), which is far below this for every quest
--- vehicle; the cap only guards against an engine misreport producing an absurd refund.
IAQuestVehicleCondition.REPAIR_REIMBURSEMENT_MAX_MONEY = 100000

--- Local player farm id (nil when unavailable).
function IAQuestVehicleCondition.getPlayerFarmId()
	if IABorrowAccess ~= nil and type(IABorrowAccess.getPlayerFarmId) == "function" then
		local ok, value = IAsafeCall("IAQuestVehicleCondition", IABorrowAccess.getPlayerFarmId)
		if ok then
			return tonumber(value)
		end
	end
	if g_localPlayer ~= nil then
		return tonumber(g_localPlayer.farmId)
	end
	return nil
end

--- The engine price to repair a vehicle at its current damage (nil when unavailable). Prefers the
--- Wearable path used by the workshop UI (`vehicle:getRepairPrice()`).
function IAQuestVehicleCondition.getRepairPrice(vehicle)
	if vehicle == nil then
		return nil
	end
	if type(vehicle.getRepairPrice) == "function" then
		local ok, price = IAsafeCall("IAQuestVehicleCondition", vehicle.getRepairPrice, vehicle)
		if ok and price ~= nil then
			return tonumber(price)
		end
	end
	if Wearable ~= nil and type(Wearable.calculateRepairPrice) == "function" and type(vehicle.getPrice) == "function" then
		local okPrice, price = IAsafeCall("IAQuestVehicleCondition", vehicle.getPrice, vehicle)
		local damage = IAQuestVehicleCondition.getDamageAmount(vehicle)
		if okPrice and price ~= nil and damage ~= nil then
			local ok, value = IAsafeCall("IAQuestVehicleCondition", Wearable.calculateRepairPrice, price, damage)
			if ok and value ~= nil then
				return tonumber(value)
			end
		end
	end
	return nil
end

--- Add money to a farm through the engine wallet path used by the workshop UI (MoneyType.VEHICLE_REPAIR).
function IAQuestVehicleCondition.addMoneyToFarm(amount, farmId)
	if amount == nil or farmId == nil or g_currentMission == nil or type(g_currentMission.addMoney) ~= "function" then
		return false
	end
	local moneyType = (MoneyType ~= nil and MoneyType.VEHICLE_REPAIR) or nil
	local ok = IAsafeCall("IAQuestVehicleCondition", g_currentMission.addMoney, g_currentMission, tonumber(amount), tonumber(farmId), moneyType, true, true)
	return ok
end

--- Record the pre-repair price of the step vehicle once (idempotent per step id). The snapshot is
--- taken when the requireWorkshop repair step becomes current, i.e. before the workshop UI can be
--- opened, and is persisted by IAQuestSavegame so a save/reload can never refund twice or lose the
--- refund.
-- @return number|nil snapshot amount
function IAQuestVehicleCondition.snapshotRepairPrice(runtime, stepId, vehicle)
	if runtime == nil or stepId == nil or vehicle == nil then
		return nil
	end
	runtime.questRepairPriceByStep = runtime.questRepairPriceByStep or {}
	local entry = runtime.questRepairPriceByStep[stepId]
	if entry ~= nil then
		return tonumber(entry.amount)
	end
	local amount = IAQuestVehicleCondition.getRepairPrice(vehicle)
	if amount == nil then
		amount = 0
	end
	runtime.questRepairPriceByStep[stepId] = {
		stepId = tostring(stepId),
		uniqueId = vehicle.uniqueId ~= nil and tostring(vehicle.uniqueId) or nil,
		amount = tonumber(amount) or 0,
		refunded = false,
	}
	return tonumber(amount)
end

--- Refund the repair cost the player paid for the step vehicle, exactly once and only for the
--- vehicle that was snapshotted. Returns the refunded amount (0 when there was nothing to refund).
function IAQuestVehicleCondition.refundRepairCost(runtime, stepId, vehicle)
	if runtime == nil or stepId == nil then
		return 0
	end
	local entry = runtime.questRepairPriceByStep ~= nil and runtime.questRepairPriceByStep[stepId] or nil
	if entry == nil or entry.refunded == true then
		return 0
	end
	local amount = tonumber(entry.amount) or 0
	if amount <= 0 then
		entry.refunded = true
		return 0
	end
	-- Clamp to the step vehicle: never refund a repair paid for a different machine.
	local currentUid = vehicle ~= nil and tostring(vehicle.uniqueId) or nil
	if entry.uniqueId ~= nil and currentUid ~= nil and tostring(entry.uniqueId) ~= currentUid then
		return 0
	end
	local playerFarmId = IAQuestVehicleCondition.getPlayerFarmId()
	if playerFarmId == nil then
		return 0
	end
	local refund = math.min(amount, IAQuestVehicleCondition.REPAIR_REIMBURSEMENT_MAX_MONEY)
	if refund <= 0 then
		entry.refunded = true
		return 0
	end
	if IAQuestVehicleCondition.addMoneyToFarm(refund, playerFarmId) then
		entry.refunded = true
		IAprintDebug("IAQuestVehicleCondition.refundRepairCost",
			string.format("reimbursed %.0f to farm %s for step=%s vehicle=%s", refund, tostring(playerFarmId), tostring(stepId), tostring(entry.uniqueId)),
			nil, vehicle, nil)
		return refund
	end
	return 0
end

--- Rebuild the repair-price snapshots after a savegame reload (idempotent). Amounts and the
--- already-refunded flags are restored from the persisted entries; the live vehicle is only used to
--- re-link the uniqueId for the step-vehicle clamp.
--- Returns the entries whose vehicle is not loaded yet (retried on a later update).
function IAQuestVehicleCondition.restoreSavedRepairPriceSnapshots(runtime, savedEntries)
	local remaining = {}
	if runtime == nil or savedEntries == nil then
		return remaining
	end
	runtime.questRepairPriceByStep = runtime.questRepairPriceByStep or {}
	local byId = g_currentMission ~= nil and g_currentMission.vehicleSystem ~= nil
		and g_currentMission.vehicleSystem.vehicleByUniqueId or nil
	for _, entry in ipairs(savedEntries) do
		local stepId = entry ~= nil and entry.stepId or nil
		if stepId == nil then
			-- invalid entry: drop
		else
			local uid = entry.uniqueId ~= nil and tostring(entry.uniqueId) or nil
			local live = uid ~= nil and byId ~= nil and (byId[uid] or byId[tostring(uid)]) or nil
			if uid ~= nil and live == nil then
				table.insert(remaining, entry)
			elseif runtime.questRepairPriceByStep[stepId] == nil then
				runtime.questRepairPriceByStep[stepId] = {
					stepId = tostring(stepId),
					uniqueId = uid,
					amount = tonumber(entry.amount) or 0,
					refunded = entry.refunded == true,
				}
			end
		end
	end
	return remaining
end

-- ============================================================================
-- Fuel (Motorized / FillUnit)
-- ============================================================================

--- Engine fill-type name for a FillType index ("DIESEL", "ELECTRICCHARGE", …), or nil.
function IAQuestVehicleCondition.getFillTypeName(fillTypeIndex)
	if fillTypeIndex == nil or g_fillTypeManager == nil then
		return nil
	end
	local byIndex = g_fillTypeManager.indexToFillType
	local desc = byIndex ~= nil and byIndex[fillTypeIndex] or nil
	if desc ~= nil and desc.name ~= nil then
		return tostring(desc.name)
	end
	return nil
end

local FUEL_FILL_TYPE_NAMES = { "DIESEL", "ELECTRICCHARGE", "METHANE" }

local function isFuelFillTypeName(name)
	if name == nil then
		return false
	end
	local lowered = string.lower(tostring(name))
	return string.find(lowered, "diesel", 1, true) ~= nil
		or string.find(lowered, "electric", 1, true) ~= nil
		or string.find(lowered, "methan", 1, true) ~= nil
end

--- Normalised fill-type name (lowercase, punctuation stripped) so the production audit can compare
--- live station fill types against mirrored vehicle XML values ("DIESEL" == "diesel", etc.).
local function normalizeFillTypeName(name)
	if name == nil then
		return nil
	end
	local normalized = string.lower(tostring(name)):gsub("[^a-z0-9]", "")
	if normalized == "" then
		return nil
	end
	return normalized
end

--- Fill unit index that holds the vehicle's fuel/propellant (diesel, electric charge, methane).
--- Motorized keeps consumersByFillTypeName; the fill-unit scan is the spec-layout fallback.
-- @return number|nil
function IAQuestVehicleCondition.getFuelFillUnitIndex(vehicle)
	if vehicle == nil then
		return nil
	end
	local motorized = vehicle.spec_motorized
	if motorized ~= nil and type(motorized.consumersByFillTypeName) == "table" then
		for _, name in ipairs(FUEL_FILL_TYPE_NAMES) do
			local consumer = motorized.consumersByFillTypeName[name]
			if consumer ~= nil and consumer.fillUnitIndex ~= nil then
				return tonumber(consumer.fillUnitIndex)
			end
		end
	end
	if type(vehicle.getFillUnits) == "function" then
		local ok, units = IAsafeCall("IAQuestVehicleCondition", vehicle.getFillUnits, vehicle)
		if ok and units ~= nil then
			for index, unit in ipairs(units) do
				if unit ~= nil then
					local fillTypeIndex = unit.fillType
					if fillTypeIndex == nil and unit.supportedFillTypes ~= nil then
						fillTypeIndex = next(unit.supportedFillTypes)
					end
					if isFuelFillTypeName(IAQuestVehicleCondition.getFillTypeName(fillTypeIndex)) then
						return index
					end
					local rawName = string.lower(tostring(unit.fillTypeName or unit.name or ""))
					if string.find(rawName, "diesel", 1, true) ~= nil
						or string.find(rawName, "electric", 1, true) ~= nil
						or string.find(rawName, "methan", 1, true) ~= nil
						or string.find(rawName, "fuel", 1, true) ~= nil then
						return index
					end
				end
			end
		end
	end
	return nil
end

--- Fuel litres of a motorized vehicle (nil when no fuel fill unit is resolvable). Supports the
--- common fill-unit layouts across drive types (diesel/electro/methane).
function IAQuestVehicleCondition.getFuelAmount(vehicle)
	if vehicle == nil then
		return nil
	end
	-- Direct engine getter first (some vehicles expose it as a convenience accessor).
	if type(vehicle.getFuelFillLevel) == "function" then
		local ok, amount = IAsafeCall("IAQuestVehicleCondition", vehicle.getFuelFillLevel, vehicle)
		if ok and amount ~= nil then
			return tonumber(amount)
		end
	end
	if type(vehicle.getFillUnitFillLevel) == "function" then
		local fuelUnitIndex = IAQuestVehicleCondition.getFuelFillUnitIndex(vehicle)
		if fuelUnitIndex ~= nil then
			local ok, amount = IAsafeCall("IAQuestVehicleCondition", vehicle.getFillUnitFillLevel, vehicle, fuelUnitIndex)
			if ok and amount ~= nil then
				return tonumber(amount)
			end
		end
		-- Legacy layout: the fuel unit is the first fill unit.
		local ok, amount = IAsafeCall("IAQuestVehicleCondition", vehicle.getFillUnitFillLevel, vehicle, 1)
		if ok and amount ~= nil then
			return tonumber(amount)
		end
	end
	-- Spec fallback: scan raw fill units for a fuel-like unit when the getter is unavailable.
	if type(vehicle.getFillUnits) == "function" then
		local ok, units = IAsafeCall("IAQuestVehicleCondition", vehicle.getFillUnits, vehicle)
		if ok and units ~= nil then
			for _, unit in ipairs(units) do
				if unit ~= nil and unit.fillLevel ~= nil then
					if isFuelFillTypeName(IAQuestVehicleCondition.getFillTypeName(unit.fillType))
						or isFuelFillTypeName(unit.fillTypeName or unit.name) then
						return tonumber(unit.fillLevel)
					end
				end
			end
		end
	end
	return nil
end

--- Fuel fill-unit capacity in litres (nil when unknown).
function IAQuestVehicleCondition.getFuelCapacity(vehicle)
	if vehicle == nil then
		return nil
	end
	local index = IAQuestVehicleCondition.getFuelFillUnitIndex(vehicle)
	if index ~= nil and type(vehicle.getFillUnitCapacity) == "function" then
		local ok, capacity = IAsafeCall("IAQuestVehicleCondition", vehicle.getFillUnitCapacity, vehicle, index)
		if ok and capacity ~= nil then
			return tonumber(capacity)
		end
	end
	return nil
end

--- Best-effort fuel setter (litres). Uses the verified FillUnit API
--- `addFillUnitFillLevel(farmId, fillUnitIndex, delta, fillTypeIndex, toolType)`; the non-existent
--- `setFillUnitFillLevel` path used before silently did nothing, which is why refuel quests still
--- started with a full tank. Returns true only when the fill level actually changed.
function IAQuestVehicleCondition.setFuelAmount(vehicle, amount)
	if vehicle == nil or amount == nil then
		return false
	end
	if type(vehicle.getFillUnitFillLevel) ~= "function" or type(vehicle.addFillUnitFillLevel) ~= "function" then
		return false
	end
	local index = IAQuestVehicleCondition.getFuelFillUnitIndex(vehicle)
	if index == nil and vehicle.fillUnitIndex ~= nil then
		index = tonumber(vehicle.fillUnitIndex)
	end
	if index == nil then
		index = 1
	end
	local okLevel, current = IAsafeCall("IAQuestVehicleCondition", vehicle.getFillUnitFillLevel, vehicle, index)
	if not okLevel or current == nil then
		return false
	end
	local capacity = tonumber(current)
	if type(vehicle.getFillUnitCapacity) == "function" then
		local okCapacity, value = IAsafeCall("IAQuestVehicleCondition", vehicle.getFillUnitCapacity, vehicle, index)
		if okCapacity and value ~= nil then
			capacity = tonumber(value) or capacity
		end
	end
	local target = math.max(0, math.min(tonumber(amount) or 0, capacity))
	local delta = target - tonumber(current)
	if math.abs(delta) < 0.001 then
		return true
	end
	local fillTypeIndex = nil
	if type(vehicle.getFillUnitFillType) == "function" then
		local ok, value = IAsafeCall("IAQuestVehicleCondition", vehicle.getFillUnitFillType, vehicle, index)
		if ok then
			fillTypeIndex = value
		end
	end
	if fillTypeIndex == nil and type(vehicle.getFillUnitLastValidFillType) == "function" then
		local ok, value = IAsafeCall("IAQuestVehicleCondition", vehicle.getFillUnitLastValidFillType, vehicle, index)
		if ok then
			fillTypeIndex = value
		end
	end
	if fillTypeIndex == nil and type(vehicle.getFillUnits) == "function" then
		local ok, units = IAsafeCall("IAQuestVehicleCondition", vehicle.getFillUnits, vehicle)
		local unit = ok and units ~= nil and units[index] or nil
		if unit ~= nil and type(unit.supportedFillTypes) == "table" then
			fillTypeIndex = next(unit.supportedFillTypes)
		end
	end
	if fillTypeIndex == nil and FillType ~= nil then
		fillTypeIndex = FillType.DIESEL
	end
	if fillTypeIndex == nil then
		return false
	end
	local farmId = nil
	if type(vehicle.getOwnerFarmId) == "function" then
		local ok, value = IAsafeCall("IAQuestVehicleCondition", vehicle.getOwnerFarmId, vehicle)
		if ok then
			farmId = value
		end
	end
	if farmId == nil and g_localPlayer ~= nil then
		farmId = g_localPlayer.farmId
	end
	if farmId == nil then
		farmId = 1
	end
	local toolType = (ToolType ~= nil and ToolType.UNDEFINED) or 0
	local ok = IAsafeCall("IAQuestVehicleCondition", vehicle.addFillUnitFillLevel, vehicle, farmId, index, delta, fillTypeIndex, toolType, nil)
	if not ok then
		return false
	end
	local okAfter, after = IAsafeCall("IAQuestVehicleCondition", vehicle.getFillUnitFillLevel, vehicle, index)
	return okAfter and after ~= nil and math.abs((tonumber(after) or 0) - target) <= 1
end

-- ============================================================================
-- Bulk fill (FillUnit): load_bulk / deliver_bulk step support
-- ============================================================================

--- Resolve a fill type name to an engine fill type index, case-insensitively and ignoring
--- punctuation, so "wheat", "WHEAT", "GRASS_WINDROW" and "grass windrow" all resolve.
--- @return number|nil fillTypeIndex
function IAQuestVehicleCondition.resolveFillTypeIndex(name)
	if name == nil or name == "" or g_fillTypeManager == nil then
		return nil
	end
	local raw = tostring(name)
	if type(g_fillTypeManager.getFillTypeIndexByName) == "function" then
		local ok, idx = IAsafeCall("IAQuestVehicleCondition", g_fillTypeManager.getFillTypeIndexByName, g_fillTypeManager, raw)
		if ok and idx ~= nil then
			return tonumber(idx)
		end
	end
	local normalized = normalizeFillTypeName(raw)
	if normalized == nil then
		return nil
	end
	if type(g_fillTypeManager.getFillTypes) == "function" then
		local ok, list = IAsafeCall("IAQuestVehicleCondition", g_fillTypeManager.getFillTypes, g_fillTypeManager)
		if ok and type(list) == "table" then
			for _, desc in ipairs(list) do
				if desc ~= nil and normalizeFillTypeName(desc.name) == normalized then
					return tonumber(desc.index)
				end
			end
		end
	end
	return nil
end

--- Fill unit index on the vehicle that supports the given fill type (best candidate), or nil.
function IAQuestVehicleCondition.getFillUnitIndexForFillType(vehicle, fillTypeIndex)
	if vehicle == nil or fillTypeIndex == nil then
		return nil
	end
	local units = nil
	if type(vehicle.getFillUnits) == "function" then
		local ok, value = IAsafeCall("IAQuestVehicleCondition", vehicle.getFillUnits, vehicle)
		if ok and type(value) == "table" then
			units = value
		end
	end
	local count = units ~= nil and #units or 0
	local fallback = nil
	for index = 1, count do
		local supports = nil
		if type(vehicle.getFillUnitSupportsFillType) == "function" then
			local ok, value = IAsafeCall("IAQuestVehicleCondition", vehicle.getFillUnitSupportsFillType, vehicle, index, fillTypeIndex)
			if ok then
				supports = value == true
			end
		end
		if supports == nil and units ~= nil and units[index] ~= nil
			and type(units[index].supportedFillTypes) == "table" then
			supports = units[index].supportedFillTypes[fillTypeIndex] == true
		end
		if supports then
			return index
		end
		if fallback == nil then
			local ft = nil
			if type(vehicle.getFillUnitFillType) == "function" then
				local ok, value = IAsafeCall("IAQuestVehicleCondition", vehicle.getFillUnitFillType, vehicle, index)
				if ok then
					ft = value
				end
			end
			if ft == nil and units ~= nil and units[index] ~= nil then
				ft = units[index].fillType
			end
			if ft == fillTypeIndex then
				fallback = index
			end
		end
	end
	return fallback
end

--- Fill level (litres) currently held of the given fill type across the vehicle's fill units.
--- Nil when no fill unit currently holds that type.
function IAQuestVehicleCondition.getFillUnitFillLevelForFillType(vehicle, fillTypeIndex)
	if vehicle == nil or fillTypeIndex == nil then
		return nil
	end
	local total = 0
	local found = false
	if type(vehicle.getFillUnits) == "function" then
		local ok, units = IAsafeCall("IAQuestVehicleCondition", vehicle.getFillUnits, vehicle)
		if ok and type(units) == "table" then
			for index, unit in ipairs(units) do
				if unit ~= nil then
					local ft = unit.fillType
					if ft == nil and type(vehicle.getFillUnitFillType) == "function" then
						local okFt, value = IAsafeCall("IAQuestVehicleCondition", vehicle.getFillUnitFillType, vehicle, index)
						if okFt then
							ft = value
						end
					end
					if ft == fillTypeIndex then
						found = true
						if unit.fillLevel ~= nil then
							total = total + tonumber(unit.fillLevel)
						elseif type(vehicle.getFillUnitFillLevel) == "function" then
							local okLvl, lvl = IAsafeCall("IAQuestVehicleCondition", vehicle.getFillUnitFillLevel, vehicle, index)
							if okLvl and lvl ~= nil then
								total = total + tonumber(lvl)
							end
						end
					end
				end
			end
		end
	end
	if not found and type(vehicle.getFillUnitFillLevel) == "function" then
		-- Single-unit fallback: only counts when the unit currently holds the requested type.
		local index = IAQuestVehicleCondition.getFillUnitIndexForFillType(vehicle, fillTypeIndex) or 1
		local ft = nil
		if type(vehicle.getFillUnitFillType) == "function" then
			local ok, value = IAsafeCall("IAQuestVehicleCondition", vehicle.getFillUnitFillType, vehicle, index)
			if ok then
				ft = value
			end
		end
		if ft == fillTypeIndex then
			local ok, lvl = IAsafeCall("IAQuestVehicleCondition", vehicle.getFillUnitFillLevel, vehicle, index)
			if ok and lvl ~= nil then
				return tonumber(lvl)
			end
		end
	end
	if not found then
		return nil
	end
	return total
end

--- Fill-unit capacity (litres) available for the given fill type, or nil when unknown.
function IAQuestVehicleCondition.getFillUnitCapacityForFillType(vehicle, fillTypeIndex)
	if vehicle == nil or fillTypeIndex == nil then
		return nil
	end
	local index = IAQuestVehicleCondition.getFillUnitIndexForFillType(vehicle, fillTypeIndex)
	if index ~= nil and type(vehicle.getFillUnitCapacity) == "function" then
		local ok, capacity = IAsafeCall("IAQuestVehicleCondition", vehicle.getFillUnitCapacity, vehicle, index)
		if ok and capacity ~= nil then
			return tonumber(capacity)
		end
	end
	if type(vehicle.getFillUnits) ~= "function" then
		return nil
	end
	local ok, units = IAsafeCall("IAQuestVehicleCondition", vehicle.getFillUnits, vehicle)
	if not ok or type(units) ~= "table" then
		return nil
	end
	local total = 0
	local found = false
	for _, unit in ipairs(units) do
		if unit ~= nil and unit.capacity ~= nil then
			local supports = unit.supportedFillTypes ~= nil and unit.supportedFillTypes[fillTypeIndex] == true
			if supports or unit.fillType == fillTypeIndex then
				found = true
				total = total + tonumber(unit.capacity)
			end
		end
	end
	if found then
		return total
	end
	return nil
end

--- Best-effort bulk setter: sets the vehicle's fill level of the given fill type to `amount`
--- litres. Uses the verified FillUnit API `addFillUnitFillLevel(farmId, fillUnitIndex, delta,
--- fillTypeIndex, toolType, nil)`. Returns true only when the fill level actually changed.
function IAQuestVehicleCondition.setFillUnitFillLevelForFillType(vehicle, fillTypeIndex, amount)
	if vehicle == nil or fillTypeIndex == nil or amount == nil then
		return false
	end
	if type(vehicle.getFillUnitFillLevel) ~= "function" or type(vehicle.addFillUnitFillLevel) ~= "function" then
		return false
	end
	local index = IAQuestVehicleCondition.getFillUnitIndexForFillType(vehicle, fillTypeIndex)
	if index == nil then
		index = tonumber(vehicle.fillUnitIndex) or 1
	end
	local okLevel, current = IAsafeCall("IAQuestVehicleCondition", vehicle.getFillUnitFillLevel, vehicle, index)
	if not okLevel or current == nil then
		return false
	end
	local ft = nil
	if type(vehicle.getFillUnitFillType) == "function" then
		local ok, value = IAsafeCall("IAQuestVehicleCondition", vehicle.getFillUnitFillType, vehicle, index)
		if ok then
			ft = value
		end
	end
	local target = tonumber(amount)
	if type(vehicle.getFillUnitCapacity) == "function" then
		local okCap, capacity = IAsafeCall("IAQuestVehicleCondition", vehicle.getFillUnitCapacity, vehicle, index)
		if okCap and capacity ~= nil then
			target = math.min(target, tonumber(capacity))
		end
	end
	local farmId = nil
	if type(vehicle.getOwnerFarmId) == "function" then
		local ok, value = IAsafeCall("IAQuestVehicleCondition", vehicle.getOwnerFarmId, vehicle)
		if ok then
			farmId = value
		end
	end
	if farmId == nil and g_localPlayer ~= nil then
		farmId = g_localPlayer.farmId
	end
	if farmId == nil then
		farmId = 1
	end
	local toolType = (ToolType ~= nil and ToolType.UNDEFINED) or 0
	-- When the unit currently holds a different type, empty it first so the engine allows the
	-- fill-type change (mirrors the base-game FillUnit fill-type change path), then re-read the
	-- (now zero) level so the delta is computed against the emptied unit.
	if ft ~= nil and ft ~= fillTypeIndex and tonumber(current) > 0 then
		IAsafeCall("IAQuestVehicleCondition", vehicle.addFillUnitFillLevel, vehicle, farmId, index, -math.huge, ft, toolType, nil)
		local okAfterEmpty, afterEmpty = IAsafeCall("IAQuestVehicleCondition", vehicle.getFillUnitFillLevel, vehicle, index)
		if okAfterEmpty and afterEmpty ~= nil then
			current = afterEmpty
		end
	end
	local delta = target - tonumber(current)
	if math.abs(delta) < 0.001 then
		return true
	end
	local ok = IAsafeCall("IAQuestVehicleCondition", vehicle.addFillUnitFillLevel, vehicle, farmId, index, delta, fillTypeIndex, toolType, nil)
	if not ok then
		return false
	end
	local okAfter, after = IAsafeCall("IAQuestVehicleCondition", vehicle.getFillUnitFillLevel, vehicle, index)
	return okAfter and after ~= nil and math.abs((tonumber(after) or 0) - target) <= 1
end

--- Total litres of PRODUCT (everything except the drivable fuels diesel/def/adblue, which
--- IANeighbourVehicle:emptyFillUnits deliberately refills) currently held by a vehicle. Used by the
--- R18 "borrowed fill-unit equipment is empty after the quest" assertions/test evidence.
-- @return number|nil litres, nil when the vehicle exposes no fill units
function IAQuestVehicleCondition.getProductFillLevel(vehicle)
	if vehicle == nil or type(vehicle.getFillUnits) ~= "function" then
		return nil
	end
	local ok, units = IAsafeCall("IAQuestVehicleCondition", vehicle.getFillUnits, vehicle)
	if not ok or type(units) ~= "table" then
		return nil
	end
	local total = 0
	for index = 1, #units do
		local level = nil
		if type(vehicle.getFillUnitFillLevel) == "function" then
			local okLevel, value = IAsafeCall("IAQuestVehicleCondition", vehicle.getFillUnitFillLevel, vehicle, index)
			if okLevel then
				level = tonumber(value)
			end
		end
		if level ~= nil and level > 0 then
			local fillType = nil
			if type(vehicle.getFillUnitFillType) == "function" then
				local okType, value = IAsafeCall("IAQuestVehicleCondition", vehicle.getFillUnitFillType, vehicle, index)
				if okType then
					fillType = value
				end
			end
			local name = IAQuestVehicleCondition.getFillTypeName(fillType)
			local lowerName = name ~= nil and string.lower(tostring(name)) or ""
			local isFuel = isFuelFillTypeName(name)
				or lowerName == "def" or lowerName == "adblue"
				or string.find(lowerName, "adblue", 1, true) ~= nil
			if not isFuel then
				total = total + level
			end
		end
	end
	return total
end

--- True when the vehicle holds no product (only fuel). Nil when the fill units are unreadable.
function IAQuestVehicleCondition.isProductEmpty(vehicle)
	local level = IAQuestVehicleCondition.getProductFillLevel(vehicle)
	if level == nil then
		return nil
	end
	return level <= 0.5
end

--- First vehicle among a list that has a fill unit supporting the given fill type, or nil.
function IAQuestVehicleCondition.findVehicleSupportingFillType(list, fillTypeIndex)
	if type(list) ~= "table" or fillTypeIndex == nil then
		return nil
	end
	for _, vehicle in ipairs(list) do
		if vehicle ~= nil and IAQuestVehicleCondition.getFillUnitIndexForFillType(vehicle, fillTypeIndex) ~= nil then
			return vehicle
		end
	end
	return nil
end

--- Total fill level (litres) of the given fill type in a silo placeable. Sums the raw storages
--- first (the authoritative level), then falls back to the unloadingStation's farm-scoped level.
function IAQuestVehicleCondition.getSiloFillLevelForFillType(silo, fillTypeIndex)
	if silo == nil or fillTypeIndex == nil then
		return nil
	end
	local spec = silo.spec_silo
	if spec ~= nil and type(spec.storages) == "table" then
		local total = 0
		local found = false
		for _, storage in ipairs(spec.storages) do
			if storage ~= nil then
				local level = nil
				if type(storage.getFillLevel) == "function" then
					local ok, value = IAsafeCall("IAQuestVehicleCondition", storage.getFillLevel, storage, fillTypeIndex)
					if ok and type(value) == "number" then
						level = value
					end
				elseif type(storage.fillLevels) == "table" then
					level = storage.fillLevels[fillTypeIndex] or 0
				end
				if level ~= nil then
					found = true
					total = total + tonumber(level)
				end
			end
		end
		if found then
			return total
		end
	end
	if spec ~= nil and spec.unloadingStation ~= nil and type(spec.unloadingStation.getFillLevel) == "function" then
		local ok, level = IAsafeCall("IAQuestVehicleCondition", spec.unloadingStation.getFillLevel, spec.unloadingStation, fillTypeIndex, 1)
		if ok and type(level) == "number" then
			return level
		end
	end
	return nil
end

--- Best-effort silo fill setter: adds `delta` litres of the given fill type to the silo's
--- storages. Mirrors IAFieldOutcomeMission:iaRefillSiloConsumable — the fillTypes/fillLevels
--- entries are initialised first, because Storage:setFillLevel ignores fill types it has never
--- held before. Returns true only when at least one storage accepted the change.
function IAQuestVehicleCondition.addSiloFillLevelForFillType(silo, fillTypeIndex, delta)
	if silo == nil or silo.spec_silo == nil or fillTypeIndex == nil or delta == nil then
		return false
	end
	local spec = silo.spec_silo
	if type(spec.storages) ~= "table" then
		return false
	end
	local changed = false
	for _, storage in ipairs(spec.storages) do
		if storage ~= nil then
			if type(storage.fillLevels) == "table" and storage.fillLevels[fillTypeIndex] == nil then
				storage.fillLevels[fillTypeIndex] = 0
			end
			if type(storage.fillTypes) == "table" and next(storage.fillTypes) ~= nil then
				storage.fillTypes[fillTypeIndex] = true
			end
			local current = nil
			if type(storage.getFillLevel) == "function" then
				local ok, value = IAsafeCall("IAQuestVehicleCondition", storage.getFillLevel, storage, fillTypeIndex)
				if ok and type(value) == "number" then
					current = value
				end
			elseif type(storage.fillLevels) == "table" then
				current = storage.fillLevels[fillTypeIndex] or 0
			end
			if current ~= nil then
				if type(storage.setFillLevel) == "function" then
					IAsafeCall("IAQuestVehicleCondition", storage.setFillLevel, storage, math.max(0, current + delta), fillTypeIndex)
				else
					storage.fillLevels[fillTypeIndex] = math.max(0, current + delta)
				end
				changed = true
			end
		end
	end
	return changed
end

-- ============================================================================
-- Real map triggers: fuel stations and workshop repair points
-- ============================================================================

local function getWorldXZ(node)
	if node == nil or type(getWorldTranslation) ~= "function" then
		return nil, nil
	end
	local ok, x, _, z = IAsafeCall("IAQuestVehicleCondition", getWorldTranslation, node)
	if ok and x ~= nil then
		return x, z
	end
	return nil, nil
end

local function getVehicleRoot(vehicle)
	if vehicle == nil then
		return nil
	end
	return vehicle.rootVehicle or vehicle
end

local function distanceXZ(ax, az, bx, bz)
	if ax == nil or az == nil or bx == nil or bz == nil then
		return nil
	end
	local dx, dz = ax - bx, az - bz
	return math.sqrt(dx * dx + dz * dz)
end

--- Propellant fill types a live load trigger dispenses, as normalised names keyed by fill-type
--- index. Reads the same three sources as the station audit (trigger source → station →
--- trigger.fillTypes), so the `<requireFuelStation>` gate and the production audit can never
--- disagree about what a station sells.
-- @return table map fillTypeIndex -> normalisedName (empty when nothing can be classified)
local function collectTriggerPropellantFillTypes(trigger, station)
	local names = {}
	if trigger == nil then
		return names
	end
	local supported = nil
	local source = trigger.source
	if source ~= nil and type(source.getSupportedFillTypes) == "function" then
		local ok, value = IAsafeCall("IAQuestVehicleCondition", source.getSupportedFillTypes, source)
		if ok and type(value) == "table" and next(value) ~= nil then
			supported = value
		end
	end
	if supported == nil and station ~= nil and type(station.getSupportedFillTypes) == "function" then
		local ok, value = IAsafeCall("IAQuestVehicleCondition", station.getSupportedFillTypes, station)
		if ok and type(value) == "table" and next(value) ~= nil then
			supported = value
		end
	end
	if supported == nil and type(trigger.fillTypes) == "table" then
		local copy = {}
		for fillTypeIndex, state in pairs(trigger.fillTypes) do
			if state then
				copy[fillTypeIndex] = true
			end
		end
		if next(copy) ~= nil then
			supported = copy
		end
	end
	if supported ~= nil then
		for fillTypeIndex, state in pairs(supported) do
			if state then
				local fillTypeName = IAQuestVehicleCondition.getFillTypeName(fillTypeIndex)
				if isFuelFillTypeName(fillTypeName) then
					local normalized = normalizeFillTypeName(fillTypeName)
					if normalized ~= nil then
						names[fillTypeIndex] = normalized
					end
				end
			end
		end
	end
	return names
end

--- Every load trigger of a live `buyingStation` placeable — the trigger that actually pumps fuel /
--- charge into a vehicle, i.e. the same object the game and `<requireFuelStation>` read.
--- `propellantsOnly` keeps just the triggers that dispense a propellant (diesel / electric charge /
--- methane); when no trigger can be classified (fill-type names not mirrored in the running game)
--- the unfiltered list is returned instead of pretending the map has no station.
--- The order is deterministic — placeable uniqueId, then trigger node — so a quest marker never
--- jumps between two equal stations (same convention as the silo selectors).
-- @param boolean|nil propellantsOnly
-- @return table list of { placeable=, trigger=, triggerNode=, propellants= }
function IAQuestVehicleCondition.getBuyingStationLoadTriggers(propellantsOnly)
	local result = {}
	local ps = g_currentMission ~= nil and g_currentMission.placeableSystem or nil
	if ps == nil or ps.placeables == nil then
		return result
	end
	for _, placeable in ipairs(ps.placeables) do
		local spec = placeable ~= nil and placeable.spec_buyingStation or nil
		local station = spec ~= nil and spec.buyingStation or nil
		local triggers = station ~= nil and station.loadTriggers or nil
		if type(triggers) == "table" then
			for _, trigger in ipairs(triggers) do
				if trigger ~= nil then
					table.insert(result, {
						placeable = placeable,
						trigger = trigger,
						triggerNode = trigger.triggerNode or trigger.rootNode,
						propellants = collectTriggerPropellantFillTypes(trigger, station),
					})
				end
			end
		end
	end
	table.sort(result, function(a, b)
		local aKey = tostring(a.placeable ~= nil and (a.placeable.uniqueId or a.placeable.rootNodeName) or "")
		local bKey = tostring(b.placeable ~= nil and (b.placeable.uniqueId or b.placeable.rootNodeName) or "")
		if aKey ~= bKey then
			return aKey < bKey
		end
		return (tonumber(a.triggerNode) or 0) < (tonumber(b.triggerNode) or 0)
	end)
	if propellantsOnly == true then
		local propellantTriggers = {}
		for _, entry in ipairs(result) do
			if next(entry.propellants) ~= nil then
				table.insert(propellantTriggers, entry)
			end
		end
		if #propellantTriggers > 0 then
			return propellantTriggers
		end
	end
	return result
end

--- True when a BuyingStation load trigger is actively filling this vehicle. Base-game gas/charging
--- stations are PlaceableBuyingStation (`spec_buyingStation.buyingStation.loadTriggers`); the
--- trigger's `fillableObjects`/`isLoading` are the same fields the station itself uses.
-- @param table vehicle game vehicle
-- @return boolean atStation, string reason
function IAQuestVehicleCondition.isVehicleRefuellingAtStation(vehicle)
	if vehicle == nil then
		return false, "no vehicle"
	end
	local ps = g_currentMission ~= nil and g_currentMission.placeableSystem or nil
	if ps == nil or ps.placeables == nil then
		return false, "no placeable system"
	end
	local stations = IAQuestVehicleCondition.getBuyingStationLoadTriggers(false)
	if #stations == 0 then
		return false, "no fuel/charging station on the map"
	end
	local root = getVehicleRoot(vehicle)
	for _, entry in ipairs(stations) do
		local trigger = entry.trigger
		if trigger.isLoading == true and type(trigger.fillableObjects) == "table" then
			for _, fillable in pairs(trigger.fillableObjects) do
				local object = fillable
				if type(fillable) == "table" and fillable.object ~= nil then
					object = fillable.object
				end
				if object ~= nil and (object == root or getVehicleRoot(object) == root) then
					return true, "refuelling at a station"
				end
			end
		end
	end
	return false, "not refuelling at a station"
end

--- Normalised propellant fill-type names sold by any live map buying station load trigger
--- (gas/charging/methane). Read-only diagnostic used by the production audit to prove a refuel
--- step's provisioned vehicle can actually be fuelled somewhere on the map. Returns nil when the
--- placeable system is unavailable (non-game environments), so callers fail soft instead of
--- guessing.
-- @return table|nil map normalisedName -> true
function IAQuestVehicleCondition.getMapStationFuelFillTypeNames()
	local stations = IAQuestVehicleCondition.getBuyingStationLoadTriggers(false)
	if #stations == 0 then
		return nil
	end
	local names = {}
	for _, entry in ipairs(stations) do
		for _, normalized in pairs(entry.propellants) do
			names[normalized] = true
		end
	end
	if next(names) == nil then
		return nil
	end
	return names
end

--- Every live PlaceableWorkshop selling point (the real map repair trigger). The repair UI is
--- opened from the player trigger and lists the vehicles inside the sell trigger; a vehicle is
--- repairable there only when its owner farm matches the player farm (see below).
-- @return table list of { placeable, sellingPoint, triggerNode, playerTrigger }
function IAQuestVehicleCondition.getWorkshopSellingPoints()
	local result = {}
	local ps = g_currentMission ~= nil and g_currentMission.placeableSystem or nil
	if ps == nil or ps.placeables == nil then
		return result
	end
	for _, placeable in ipairs(ps.placeables) do
		local spec = placeable ~= nil and placeable.spec_workshop or nil
		local sellingPoint = spec ~= nil and spec.sellingPoint or nil
		if sellingPoint ~= nil then
			local triggerNode = sellingPoint.sellTriggerNode
			if triggerNode ~= nil and type(entityExists) == "function" then
				local ok, exists = IAsafeCall("IAQuestVehicleCondition", entityExists, triggerNode)
				if not ok or not exists then
					triggerNode = nil
				end
			end
			if triggerNode ~= nil then
				table.insert(result, {
					placeable = placeable,
					sellingPoint = sellingPoint,
					triggerNode = triggerNode,
					playerTrigger = sellingPoint.playerTrigger,
				})
			end
		end
	end
	return result
end

--- True when the vehicle is inside a workshop's sell trigger area (or within `radiusM` of it).
function IAQuestVehicleCondition.isVehicleInWorkshopArea(workshop, vehicle, radiusM)
	if workshop == nil or vehicle == nil then
		return false, nil
	end
	local root = getVehicleRoot(vehicle)
	local sellingPoint = workshop.sellingPoint
	if sellingPoint ~= nil and type(sellingPoint.vehicleShapesInRange) == "table"
		and g_currentMission ~= nil and g_currentMission.nodeToObject ~= nil then
		for shapeId in pairs(sellingPoint.vehicleShapesInRange) do
			local object = g_currentMission.nodeToObject[shapeId]
			if object ~= nil and (object == root or getVehicleRoot(object) == root) then
				return true, 0
			end
		end
	end
	local vx, vz = getWorldXZ(root ~= nil and root.rootNode or nil)
	local tx, tz = getWorldXZ(workshop.triggerNode)
	local distance = distanceXZ(vx, vz, tx, tz)
	local radius = tonumber(radiusM) or 15
	return distance ~= nil and distance <= radius, distance
end

--- True when the local player stands at the workshop activation trigger (on foot), which is the
--- condition the game requires to open the workshop screen.
function IAQuestVehicleCondition.isPlayerAtWorkshop(workshop, radiusM)
	if workshop == nil or g_localPlayer == nil then
		return false, nil
	end
	if type(g_localPlayer.getIsInVehicle) == "function" then
		local ok, inVehicle = IAsafeCall("IAQuestVehicleCondition", g_localPlayer.getIsInVehicle, g_localPlayer)
		if ok and inVehicle == true then
			return false, 0
		end
	end
	local px, pz = nil, nil
	if type(g_localPlayer.getPosition) == "function" then
		local ok, x, _, z = IAsafeCall("IAQuestVehicleCondition", g_localPlayer.getPosition, g_localPlayer)
		if ok and x ~= nil then
			px, pz = x, z
		end
	end
	local tx, tz = getWorldXZ(workshop.playerTrigger or workshop.triggerNode)
	local distance = distanceXZ(px, pz, tx, tz)
	local radius = tonumber(radiusM) or 8
	return distance ~= nil and distance <= radius, distance
end

--- Find a real workshop the player can repair this vehicle at: the vehicle must be in the sell
--- trigger area and the player must stand at the activation trigger.
-- @return table|nil workshop, number|nil distance, number workshopCount
function IAQuestVehicleCondition.findWorkshopForRepair(vehicle)
	local workshops = IAQuestVehicleCondition.getWorkshopSellingPoints()
	for _, workshop in ipairs(workshops) do
		local inArea = IAQuestVehicleCondition.isVehicleInWorkshopArea(workshop, vehicle)
		local playerAt = IAQuestVehicleCondition.isPlayerAtWorkshop(workshop)
		if inArea and playerAt then
			return workshop, 0, #workshops
		end
	end
	return nil, nil, #workshops
end

--- Temporary ownership transfer so the workshop's vehicle list (owned by the player farm) accepts
--- a borrowed quest vehicle. The original owner farm is remembered on the runtime and restored by
--- releaseWorkshopRepairAccess (step completion, quest end or cleanup).
-- @return boolean granted/kept
function IAQuestVehicleCondition.grantWorkshopRepairAccess(runtime, vehicle)
	if runtime == nil or vehicle == nil then
		return false
	end
	local playerFarmId = IAQuestVehicleCondition.getPlayerFarmId()
	if playerFarmId == nil then
		return false
	end
	local ownerFarmId = nil
	if type(vehicle.getOwnerFarmId) == "function" then
		local ok, value = IAsafeCall("IAQuestVehicleCondition", vehicle.getOwnerFarmId, vehicle)
		if ok then
			ownerFarmId = tonumber(value)
		end
	end
	if ownerFarmId == nil then
		ownerFarmId = tonumber(vehicle.ownerFarmId)
	end
	if ownerFarmId == playerFarmId then
		return true
	end
	local key = tostring(vehicle.uniqueId or vehicle.rootNode or "vehicle")
	runtime.questWorkshopOwnerRestores = runtime.questWorkshopOwnerRestores or {}
	local entry = runtime.questWorkshopOwnerRestores[key]
	if entry == nil then
		-- Persisted per vehicle uniqueId by IAQuestSavegame; the live vehicle reference is
		-- re-linked after a savegame reload by restoreSavedWorkshopOwners.
		entry = { vehicle = vehicle, ownerFarmId = ownerFarmId, uniqueId = vehicle.uniqueId }
		runtime.questWorkshopOwnerRestores[key] = entry
	end
	if type(vehicle.setOwnerFarmId) ~= "function" then
		return false
	end
	local ok = IAsafeCall("IAQuestVehicleCondition", vehicle.setOwnerFarmId, vehicle, playerFarmId, true)
	if ok then
		IAprintDebug("IAQuestVehicleCondition.grantWorkshopRepairAccess",
			string.format("temporary owner transfer uid=%s farm %s -> %s", tostring(vehicle.uniqueId), tostring(ownerFarmId), tostring(playerFarmId)),
			nil, vehicle, nil)
	end
	return ok
end

--- Restore every temporary workshop ownership transfer recorded for the run (idempotent).
function IAQuestVehicleCondition.releaseWorkshopRepairAccess(runtime)
	if runtime == nil or runtime.questWorkshopOwnerRestores == nil then
		return
	end
	for _, entry in pairs(runtime.questWorkshopOwnerRestores) do
		if entry ~= nil and entry.vehicle ~= nil and entry.ownerFarmId ~= nil and entry.vehicle.isDeleted ~= true
			and type(entry.vehicle.setOwnerFarmId) == "function" then
			local ok = IAsafeCall("IAQuestVehicleCondition", entry.vehicle.setOwnerFarmId,
				entry.vehicle, entry.ownerFarmId, true)
			if ok then
				IAprintDebug("IAQuestVehicleCondition.releaseWorkshopRepairAccess",
					string.format("restored owner uid=%s farm=%s", tostring(entry.vehicle.uniqueId), tostring(entry.ownerFarmId)),
					nil, entry.vehicle, nil)
			end
		end
	end
	runtime.questWorkshopOwnerRestores = nil
end

--- Re-link workshop-ownership restore entries after a savegame reload. The live vehicle reference
--- is not persisted, only its uniqueId and pre-grant owner farm; the entries are rebuilt once the
--- map vehicles exist so releaseWorkshopRepairAccess can restore them (step completion or cleanup).
--- Returns the entries whose vehicle is not loaded yet (retried on a later update).
function IAQuestVehicleCondition.restoreSavedWorkshopOwners(runtime, savedEntries)
	local remaining = {}
	if runtime == nil or savedEntries == nil then
		return remaining
	end
	local byId = g_currentMission ~= nil and g_currentMission.vehicleSystem ~= nil
		and g_currentMission.vehicleSystem.vehicleByUniqueId or nil
	runtime.questWorkshopOwnerRestores = runtime.questWorkshopOwnerRestores or {}
	for _, entry in ipairs(savedEntries) do
		local uid = entry ~= nil and tostring(entry.uniqueId) or nil
		local ownerFarmId = entry ~= nil and tonumber(entry.ownerFarmId) or nil
		if uid == nil or ownerFarmId == nil then
			-- invalid entry: drop
		else
			local gv = byId ~= nil and (byId[uid] or byId[tostring(uid)]) or nil
			if gv == nil then
				table.insert(remaining, entry)
			elseif runtime.questWorkshopOwnerRestores[uid] == nil then
				runtime.questWorkshopOwnerRestores[uid] = {
					vehicle = gv,
					ownerFarmId = ownerFarmId,
					uniqueId = uid,
				}
			end
		end
	end
	return remaining
end

-- ============================================================================
-- Weather
-- ============================================================================

--- Normalize a weather state to a lowercase bucket name.
function IAQuestVehicleCondition._weatherBucket(raw)
	if raw == nil then
		return nil
	end
	if type(raw) == "table" then
		-- The engine may expose weather as a state object; bucket its text field, never the table.
		local text = raw.name or raw.text or raw.state or raw.weatherType or raw.weather
		if type(text) ~= "string" then
			return nil
		end
		raw = text
	end
	local value = string.lower(tostring(raw))
	for bucket, names in pairs({
		sunny = { "sunny", "clear", "sun" },
		cloudy = { "cloudy", "overcast", "clouds", "cloud" },
		rain = { "rain", "rainy", "shower", "drizzle", "hail", "storm", "thunder" },
		snow = { "snow", "snowy", "sleet", "blizzard" },
	}) do
		for _, name in ipairs(names) do
			if value == name or string.find(value, name, 1, true) ~= nil then
				return bucket
			end
		end
	end
	return value
end

--- Current weather bucket ("sunny"/"cloudy"/"rain"/"snow"/unknown). Nil-safe.
function IAQuestVehicleCondition.getWeatherState()
	local env = g_currentMission ~= nil and g_currentMission.environment or nil
	if env == nil then
		return nil
	end
	if env.weather ~= nil then
		local bucket = IAQuestVehicleCondition._weatherBucket(env.weather)
		if bucket ~= nil then
			return bucket
		end
	end
	if env.weatherState ~= nil then
		local bucket = IAQuestVehicleCondition._weatherBucket(env.weatherState)
		if bucket ~= nil then
			return bucket
		end
	end
	if env.weatherType ~= nil then
		local bucket = IAQuestVehicleCondition._weatherBucket(env.weatherType)
		if bucket ~= nil then
			return bucket
		end
	end
	-- Sky / cloud coverage heuristics.
	if env.cloudAmount ~= nil then
		local clouds = tonumber(env.cloudAmount)
		if clouds ~= nil then
			if clouds < 0.25 then
				return "sunny"
			end
			if clouds > 0.75 then
				return "cloudy"
			end
			return "cloudy"
		end
	end
	return nil
end

-- ============================================================================
-- Snow
-- ============================================================================

--- Snow depth in metres (nil when the snow system is unavailable). Reads the known snow-system
--- entry points without erroring. Returns 0 when the system exists but reports no snow.
function IAQuestVehicleCondition.getSnowDepth()
	if g_currentMission == nil then
		return nil
	end
	if g_currentMission.snowSystem ~= nil then
		local snow = g_currentMission.snowSystem
		if type(snow.getSnowHeight) == "function" then
			local ok, depth = IAsafeCall("IAQuestVehicleCondition", snow.getSnowHeight, snow)
			if ok and depth ~= nil then
				return tonumber(depth)
			end
		end
		if type(snow.getSnowDepth) == "function" then
			local ok, depth = IAsafeCall("IAQuestVehicleCondition", snow.getSnowDepth, snow)
			if ok and depth ~= nil then
				return tonumber(depth)
			end
		end
		if snow.snowHeight ~= nil then
			return tonumber(snow.snowHeight)
		end
		if snow.snowDepth ~= nil then
			return tonumber(snow.snowDepth)
		end
		if snow.currentSnowHeight ~= nil then
			return tonumber(snow.currentSnowHeight)
		end
	end
	if g_snowSystem ~= nil then
		local snow = g_snowSystem
		if type(snow.getSnowHeight) == "function" then
			local ok, depth = IAsafeCall("IAQuestVehicleCondition", snow.getSnowHeight, snow)
			if ok and depth ~= nil then
				return tonumber(depth)
			end
		end
		if snow.snowHeight ~= nil then
			return tonumber(snow.snowHeight)
		end
	end
	-- Environment weather bucket is not a depth; do not treat it as snow depth.
	return nil
end

--- Snow state bucket: "snow" (depth > 0), "none" (system known, no snow) or nil (unknown).
function IAQuestVehicleCondition.getSnowState()
	local depth = IAQuestVehicleCondition.getSnowDepth()
	if depth == nil then
		return nil
	end
	if depth > 0 then
		return "snow"
	end
	return "none"
end

--- Best-effort snow clearing at the player/vehicle position: set the local snow height to 0 when
--- the snow system exposes a setter. Returns false when no setter is available.
function IAQuestVehicleCondition.clearSnowAtPosition(x, z)
	if x == nil or z == nil then
		return false
	end
	local snow = (g_currentMission ~= nil and g_currentMission.snowSystem) or g_snowSystem
	if snow == nil then
		return false
	end
	if type(snow.setSnowHeight) == "function" then
		local ok = IAsafeCall("IAQuestVehicleCondition", snow.setSnowHeight, snow, x, z, 0)
		return ok
	end
	if type(snow.clearSnow) == "function" then
		local ok = IAsafeCall("IAQuestVehicleCondition", snow.clearSnow, snow, x, z)
		return ok
	end
	return false
end

return IAQuestVehicleCondition
