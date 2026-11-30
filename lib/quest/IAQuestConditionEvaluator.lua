--
-- FS25 - InteractiveNeighbours - Quest Condition Evaluator
--
-- @Interface: 1.0.0.0
-- @Author: AirFoxTwo
-- @Date: 02.10.2026
-- @Version: 1.0.0.0
-- Pure condition evaluation layer. It does not modify quest runtime state or
-- execute gameplay logic; it only answers true/false for a condition or list.

IAQuestConditionEvaluator = {}
IAQuestConditionEvaluator._mt = Class(IAQuestConditionEvaluator)

local function _lower(value)
	return IAHelper_lowerString(value)
end

local function _asArray(value)
	return IAHelper_toArray(value)
end

local function _containsAny(actual, expectedValues)
	local values = _asArray(expectedValues)
	for _, expected in ipairs(values) do
		if _lower(actual) == _lower(expected) then
			return true
		end
	end
	return false
end

local function _getContextValue(context, keys)
	if context == nil then
		return nil
	end
	for _, key in ipairs(keys) do
		if context[key] ~= nil then
			return context[key]
	end
	end
	return nil
end

local function _coerceFieldState(fieldState)
	if fieldState == nil then
		return nil
	end
	if type(fieldState) == "table" then
		if fieldState.state ~= nil then
			return fieldState.state
		end
		if fieldState.status ~= nil then
			return fieldState.status
		end
		if fieldState.fieldState ~= nil then
			return fieldState.fieldState
		end
		if fieldState.value ~= nil then
			return fieldState.value
		end
		if fieldState.name ~= nil then
			return fieldState.name
		end
		if fieldState.type ~= nil then
			return fieldState.type
		end
		return nil
	end
	return fieldState
end

-- Quest field-state vocabulary -> FS25 growth-state names (same aliases as
-- IAQuestPositionResolver). "READY_TO_HARVEST" is the authored token; the engine names that state
-- "harvestReady".
local FIELD_STATE_NAME_ALIASES = {
	readytoharvest = "harvestready",
}

--- Normalize a field-state/growth-state name: lowercase, drop separators, drop a trailing variant
--- digit and a "second" suffix, then apply the quest-vocabulary alias table.
local function _normalizeFieldStateName(name)
	if name == nil then
		return nil
	end
	local n = string.lower(tostring(name))
	n = string.gsub(n, "[%s_%-]", "")
	n = string.gsub(n, "%d+$", "")
	n = string.gsub(n, "second$", "")
	local alias = FIELD_STATE_NAME_ALIASES[n]
	return alias or n
end

function IAQuestConditionEvaluator.new()
	local self = setmetatable({}, IAQuestConditionEvaluator._mt)
	return self
end

function IAQuestConditionEvaluator.matchesFieldState(fieldState, expectedState)
	if fieldState == nil and expectedState == nil then
		return true
	end
	if fieldState == nil then
		return false
	end

	local actual = _coerceFieldState(fieldState)
	if expectedState == nil then
		return actual ~= nil
	end

	local actualNormalized = _normalizeFieldStateName(actual)
	local expectedValues = _asArray(expectedState)
	for _, expected in ipairs(expectedValues) do
		local expectedNormalized = _normalizeFieldStateName(expected)
		if actualNormalized ~= nil and expectedNormalized ~= nil and actualNormalized == expectedNormalized then
			return true
		end
	end
	return false
end

function IAQuestConditionEvaluator.matchesTime(currentTime, expectedTime)
	if expectedTime == nil then
		return true
	end
	local actual = currentTime
	if actual == nil then
		actual = _getContextValue(currentTime, { "currentTime", "time", "timeOfDay", "daytime" })
	end
	if actual == nil and type(expectedTime) == "table" then
		actual = expectedTime.currentTime
	end
	if type(actual) == "table" then
		if actual.daytime ~= nil then
			actual = actual.daytime
		elseif actual.timeOfDay ~= nil then
			actual = actual.timeOfDay
		elseif actual.hour ~= nil then
			actual = actual.hour
		else
			actual = actual.value
		end
	end
	if type(actual) == "number" then
		local hour = tonumber(actual) or 0
		local expected = _lower(expectedTime)
		if expected == "day" then
			return hour >= 6 and hour < 20
		end
		if expected == "night" then
			return hour < 6 or hour >= 20
		end
		if expected == "morning" then
			return hour >= 5 and hour < 12
		end
		if expected == "evening" then
			return hour >= 17 and hour < 22
		end
		return false
	end

	local expected = _lower(expectedTime)
	if expected == "" then
		return true
	end
	local actualLower = _lower(actual)
	if actualLower == expected then
		return true
	end
	if expected == "day" then
		return actualLower == "morning" or actualLower == "afternoon" or actualLower == "day"
	end
	if expected == "night" then
		return actualLower == "night" or actualLower == "late" or actualLower == "evening"
	end
	return false
end

function IAQuestConditionEvaluator.matchesVehicle(vehicle, expected)
	if expected == nil then
		return vehicle ~= nil
	end
	if vehicle == nil then
		return false
	end
	if type(vehicle) == "table" then
		if vehicle.uniqueId ~= nil and type(expected) == "string" and _lower(vehicle.uniqueId) == _lower(expected) then
			return true
		end
		if vehicle.id ~= nil and type(expected) == "string" and _lower(vehicle.id) == _lower(expected) then
			return true
		end
		if vehicle.type ~= nil and type(expected) == "string" and _lower(vehicle.type) == _lower(expected) then
			return true
		end
		if vehicle.vehicleType ~= nil and type(expected) == "string" and _lower(vehicle.vehicleType) == _lower(expected) then
			return true
		end
		if type(expected) == "table" then
			for _, v in ipairs(_asArray(expected)) do
				if vehicle.id ~= nil and _lower(vehicle.id) == _lower(v) then
					return true
				end
				if vehicle.type ~= nil and _lower(vehicle.type) == _lower(v) then
					return true
				end
			end
		end
	end
	if type(expected) == "string" then
		return _lower(vehicle) == _lower(expected)
	end
	return false
end

local function _evaluateLogical(condition, context)
	if condition.type == "all" then
		local list = condition.conditions or condition.children or condition.items or {}
		for _, child in ipairs(_asArray(list)) do
			if not IAQuestConditionEvaluator.evaluateCondition(child, context) then
				return false
			end
		end
		return true
	end
	if condition.type == "any" then
		local list = condition.conditions or condition.children or condition.items or {}
		for _, child in ipairs(_asArray(list)) do
			if IAQuestConditionEvaluator.evaluateCondition(child, context) then
				return true
			end
		end
		return false
	end
	if condition.type == "not" then
		local list = condition.conditions or condition.children or condition.items or {}
		local child = nil
		if type(list) == "table" and #_asArray(list) > 0 then
			child = _asArray(list)[1]
		end
		if child == nil then
			return true
		end
		return not IAQuestConditionEvaluator.evaluateCondition(child, context)
	end
	return nil
end

function IAQuestConditionEvaluator.evaluateCondition(condition, context)
	if condition == nil then
		return true
	end
	if type(condition) ~= "table" then
		return condition ~= nil and condition ~= false
	end

	local logical = _evaluateLogical(condition, context)
	if logical ~= nil then
		return logical
	end

	local conditionType = condition.type or condition.name
	if conditionType == "season" then
		local expectedMonths = condition.months or condition.value or condition.expected or condition.items
		local currentMonth = nil
		if context ~= nil then
			currentMonth = context.currentMonth or context.month or context.gameMonth or context.currentSeasonMonth
		end
		if currentMonth == nil and context ~= nil and context.season ~= nil then
			currentMonth = context.season
		end
		if currentMonth == nil then
			return true
		end
		if type(currentMonth) == "string" then
			currentMonth = _lower(currentMonth)
			local seasonMap = {
				spring = { "3", "4", "5" },
				summer = { "6", "7", "8" },
				autumn = { "9", "10", "11" },
				winter = { "12", "1", "2" },
			}
			local mapped = seasonMap[currentMonth]
			if mapped ~= nil then
				local values = _asArray(expectedMonths)
				if #values == 0 then
					return true
				end
				for _, item in ipairs(values) do
					for _, monthValue in ipairs(mapped) do
						if _lower(monthValue) == _lower(item) then
							return true
						end
					end
				end
				return false
			end
		end
		if expectedMonths == nil then
			return true
		end
		for _, month in ipairs(_asArray(expectedMonths)) do
			if _lower(tostring(currentMonth)) == _lower(tostring(month)) then
				return true
			end
		end
		return false
	end

	if conditionType == "fieldState" then
		local fieldState = nil
		if context ~= nil then
			fieldState = context.fieldState or context.fieldStatus or context.field or context.currentFieldState
		end
		if fieldState == nil and context ~= nil and context.field ~= nil and type(context.field) == "table" then
			fieldState = context.field.fieldState or context.field.status or context.field.state
		end
		local expected = condition.fieldStates or condition.fieldState or condition.value or condition.expected
		return IAQuestConditionEvaluator.matchesFieldState(fieldState, expected)
	end

	if conditionType == "time" then
		local timeValue = nil
		if context ~= nil then
			timeValue = context.currentTime or context.time or context.daytime or context.timeOfDay or context.gameTime
		end
		local expected = condition.daytime or condition.time or condition.value or condition.expected
		return IAQuestConditionEvaluator.matchesTime(timeValue, expected)
	end

	if conditionType == "relationship" then
		local requiredLevel = tonumber(condition.level) or tonumber(condition.value) or tonumber(condition.expected) or 1
		local currentLevel = nil
		if context ~= nil then
			currentLevel = context.relationshipLevel
			if currentLevel == nil then
				currentLevel = context.characterRelationshipLevel
			end
			if currentLevel == nil and context.character ~= nil then
				currentLevel = context.character.relationshipLevel
			end
		end
		if currentLevel == nil then
			-- Unknown relationship fails open only when no threshold is configured; otherwise it
			-- cannot be proven, so the quest stays gated.
			return requiredLevel <= 1
		end
		return tonumber(currentLevel) >= requiredLevel
	end

	if conditionType == "weather" then
		local expectedValues = _asArray(condition.weathers)
		if #expectedValues == 0 then
			expectedValues = _asArray(condition.weather or condition.value or condition.expected)
		end
		if #expectedValues == 0 then
			return true
		end
		local actual = nil
		if context ~= nil then
			actual = context.weather or context.currentWeather or context.weatherState
		end
		if actual == nil then
			return false
		end
		for _, item in ipairs(expectedValues) do
			if _lower(tostring(actual)) == _lower(tostring(item)) then
				return true
			end
		end
		return false
	end

	if conditionType == "vehicleDirt" then
		local amount = nil
		if context ~= nil then
			amount = context.vehicleDirt or context.dirtAmount or context.dirt
		end
		if amount == nil then
			return false
		end
		local maxAmount = tonumber(condition.maxAmount) or tonumber(condition.value) or tonumber(condition.expected)
		local minAmount = tonumber(condition.minAmount)
		local value = tonumber(amount)
		if maxAmount ~= nil and value > maxAmount then
			return false
		end
		if minAmount ~= nil and value < minAmount then
			return false
		end
		return true
	end

	if conditionType == "vehicleWear" then
		local amount = nil
		if context ~= nil then
			amount = context.vehicleWear or context.damageAmount or context.wear
		end
		if amount == nil then
			return false
		end
		local maxAmount = tonumber(condition.maxAmount) or tonumber(condition.value) or tonumber(condition.expected)
		local minAmount = tonumber(condition.minAmount)
		local value = tonumber(amount)
		if maxAmount ~= nil and value > maxAmount then
			return false
		end
		if minAmount ~= nil and value < minAmount then
			return false
		end
		return true
	end

	if conditionType == "vehicleFuel" then
		local amount = nil
		if context ~= nil then
			amount = context.vehicleFuel or context.fuelAmount or context.fuel
		end
		if amount == nil then
			return false
		end
		local minAmount = tonumber(condition.minAmount) or tonumber(condition.value) or tonumber(condition.expected) or 0
		return tonumber(amount) >= minAmount
	end

	if conditionType == "snow" then
		local expected = condition.snow or condition.value or condition.expected
		local depth = nil
		if context ~= nil then
			depth = context.snowDepth or context.snow
		end
		local minDepth = tonumber(condition.minDepth)
		if expected ~= nil then
			if minDepth == nil then
				minDepth = tonumber(expected)
			end
			if minDepth ~= nil then
				return depth ~= nil and tonumber(depth) >= minDepth
			end
			return depth ~= nil and _lower(tostring(depth)) == _lower(tostring(expected))
		end
		if minDepth ~= nil then
			return depth ~= nil and tonumber(depth) >= minDepth
		end
		return depth ~= nil and depth ~= 0 and _lower(tostring(depth)) ~= "none"
	end

	if conditionType == "vehicleAttached" then
		local vehicle = nil
		if context ~= nil then
			vehicle = context.vehicle or context.attachedVehicle or context.targetVehicle or context.currentVehicle
		end
		local expectedRef = condition.vehicleRef or condition.ref or condition.value or condition.expected
		if expectedRef ~= nil and type(expectedRef) == "string" then
			if context ~= nil and context.vehicleRef ~= nil and _lower(context.vehicleRef) == _lower(expectedRef) then
				return true
			end
			return IAQuestConditionEvaluator.matchesVehicle(vehicle, expectedRef)
		end
		return vehicle ~= nil
	end

	if conditionType == "fieldworkReady" then
		local ready = false
		if context ~= nil then
			ready = context.fieldworkReady == true or context.fieldworkState == "ready" or context.fieldworkStatus == "ready"
		end
		if ready then
			return true
		end
		local fieldworkType = condition.fieldworkType or condition.value or condition.expected
		if context ~= nil and context.fieldwork ~= nil then
			local fieldwork = context.fieldwork
			if fieldworkType ~= nil and fieldwork.type ~= nil and _lower(fieldwork.type) == _lower(fieldworkType) then
				return true
			end
			if fieldwork.ready == true or fieldwork.readyToStart == true then
				return true
			end
		end
		return false
	end

	if conditionType == "fieldworkComplete" then
		if context ~= nil then
			if context.fieldworkComplete == true then
				return true
			end
			if context.fieldworkStatus ~= nil and (_lower(context.fieldworkStatus) == "completed" or _lower(context.fieldworkStatus) == "complete" or _lower(context.fieldworkStatus) == "done") then
				return true
			end
			if context.fieldwork ~= nil then
				local fieldwork = context.fieldwork
				if fieldwork.completed == true or fieldwork.complete == true or fieldwork.done == true or fieldwork.finished == true then
					return true
				end
			end
		end
		return false
	end

	if conditionType == "playerHasItem" then
		local itemName = condition.item or condition.value or condition.expected
		local items = nil
		if context ~= nil then
			items = context.playerItems or context.inventory or context.items
		end
		if items == nil then
			return false
		end
		for _, item in ipairs(_asArray(items)) do
			if _lower(tostring(item)) == _lower(tostring(itemName)) then
				return true
			end
		end
		return false
	end

	if conditionType == "dialogChoice" then
		local expected = condition.choice or condition.value or condition.expected
		local actual = context and (context.dialogChoice or context.choice)
		return actual ~= nil and expected ~= nil and _lower(tostring(actual)) == _lower(tostring(expected))
	end

	if conditionType == "placeVisited" then
		local expected = condition.place or condition.value or condition.expected
		local visited = context and (context.visitedPlaces or context.placesVisited)
		if visited == nil then
			return false
		end
		for _, place in ipairs(_asArray(visited)) do
			if _lower(tostring(place)) == _lower(tostring(expected)) then
				return true
			end
		end
		return false
	end

	if conditionType == "questReachedStep" or conditionType == "questStepComplete" then
		local stepRef = condition.stepRef or condition.step or condition.value or condition.expected
		if stepRef == nil then
			return true
		end
		local state = nil
		if context ~= nil then
			local completedSteps = context.completedSteps or context.finishedSteps
			if completedSteps ~= nil then
				for _, sid in ipairs(_asArray(completedSteps)) do
					if _lower(tostring(sid)) == _lower(tostring(stepRef)) then
						state = "completed"
						break
					end
				end
			end
			if state == nil and context.questStepStates ~= nil then
				state = context.questStepStates[stepRef]
			end
			if state == nil and context.stepStates ~= nil then
				state = context.stepStates[stepRef]
			end
		end
		if state ~= nil then
			local normalized = _lower(tostring(state))
			-- "reached" means active OR completed (mirrors IAQuestRuntime:isStepReached);
			-- "complete" means only completed.
			if conditionType == "questReachedStep" then
				return normalized == "completed" or normalized == "done" or normalized == "active" or normalized == "in_progress"
			end
			return normalized == "completed" or normalized == "done"
		end
		return false
	end

	if conditionType == "questStepActive" then
		local stepRef = condition.stepRef or condition.step or condition.value or condition.expected
		if stepRef == nil then
			return true
		end
		local state = nil
		if context ~= nil then
			if context.questStepStates ~= nil then
				state = context.questStepStates[stepRef]
			end
			if state == nil and context.stepStates ~= nil then
				state = context.stepStates[stepRef]
			end
			if state == nil and context.currentStepId ~= nil and _lower(tostring(context.currentStepId)) == _lower(tostring(stepRef)) then
				state = "active"
			end
		end
		return state ~= nil and (_lower(tostring(state)) == "active" or _lower(tostring(state)) == "in_progress")
	end

	if condition.operator ~= nil or condition.value ~= nil or condition.expected ~= nil then
		local actual = nil
		if condition.field ~= nil and context ~= nil then
			actual = context[condition.field]
		elseif condition.key ~= nil and context ~= nil then
			actual = context[condition.key]
		else
			actual = condition.value or condition.expected
		end
		local expectedValue = condition.expected or condition.value
		if condition.operator == "==" or condition.operator == "eq" or condition.operator == nil then
			return actual == expectedValue
		end
		if condition.operator == "!=" or condition.operator == "neq" then
			return actual ~= expectedValue
		end
		if condition.operator == "contains" then
			return _containsAny(actual, expectedValue)
		end
		if condition.operator == ">" then
			return tonumber(actual) ~= nil and tonumber(expectedValue) ~= nil and tonumber(actual) > tonumber(expectedValue)
		end
		if condition.operator == ">=" then
			return tonumber(actual) ~= nil and tonumber(expectedValue) ~= nil and tonumber(actual) >= tonumber(expectedValue)
		end
		if condition.operator == "<" then
			return tonumber(actual) ~= nil and tonumber(expectedValue) ~= nil and tonumber(actual) < tonumber(expectedValue)
		end
		if condition.operator == "<=" then
			return tonumber(actual) ~= nil and tonumber(expectedValue) ~= nil and tonumber(actual) <= tonumber(expectedValue)
		end
	end

	return true
end

function IAQuestConditionEvaluator.evaluateConditions(conditions, context)
	if conditions == nil then
		return true
	end
	if type(conditions) ~= "table" then
		return conditions ~= nil and conditions ~= false
	end
	if conditions.type ~= nil or conditions.operator ~= nil or conditions.value ~= nil or conditions.expected ~= nil then
		return IAQuestConditionEvaluator.evaluateCondition(conditions, context)
	end
	local list = _asArray(conditions)
	for _, condition in ipairs(list) do
		if not IAQuestConditionEvaluator.evaluateCondition(condition, context) then
			return false
		end
	end
	return true
end
