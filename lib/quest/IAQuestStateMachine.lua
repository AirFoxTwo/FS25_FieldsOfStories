--
-- FS25 - InteractiveNeighbours - Quest State Machine
--
-- @Interface: 1.0.0.0
-- @Author: AirFoxTwo
-- @Date: 02.10.2026
-- @Version: 1.0.0.0
-- Defines a generic runtime state machine for quest lifecycle transitions.
-- This phase manages state progression only; it does not execute gameplay,
-- UI, rewards, persistence or integration logic.

IAQuestStateMachine = {}
IAQuestStateMachine._mt = Class(IAQuestStateMachine)

local function IAQuestStateMachine_getMissionTime()
	if g_currentMission ~= nil and g_currentMission.time ~= nil then
		return g_currentMission.time
	end
	return nil
end

function IAQuestStateMachine.new()
	local self = setmetatable({}, IAQuestStateMachine._mt)
	return self
end

function IAQuestStateMachine:_hasTableValues(value)
	if type(value) == "table" then
		for _ in pairs(value) do
			return true
		end
	end
	return false
end

function IAQuestStateMachine:_getNestedValue(source, keyPath)
	if source == nil or keyPath == nil then
		return nil
	end
	if type(keyPath) ~= "string" then
		return source[keyPath]
	end
	local parts = {}
	for part in string.gmatch(keyPath, "[^.]+") do
		table.insert(parts, part)
	end
	local current = source
	for _, part in ipairs(parts) do
		if type(current) ~= "table" then
			return nil
		end
		current = current[part]
		if current == nil then
			return nil
		end
	end
	return current
end

function IAQuestStateMachine:_normalizeConditionList(conditions)
	if conditions == nil then
		return {}
	end
	if type(conditions) ~= "table" then
		return { conditions }
	end
	if conditions.type ~= nil or conditions.operator ~= nil or conditions.value ~= nil or conditions.expected ~= nil then
		return { conditions }
	end
	local list = {}
	for _, value in ipairs(conditions) do
		table.insert(list, value)
	end
	if #list == 0 then
		return { conditions }
	end
	return list
end

function IAQuestStateMachine:_compareValues(actual, expected, operator)
	if actual == nil and expected == nil then
		return true
	end
	if actual == nil then
		return false
	end
	if operator == nil or operator == "" or operator == "==" or operator == "eq" then
		return actual == expected
	end
	if operator == "!=" or operator == "neq" then
		return actual ~= expected
	end
	if operator == ">" then
		return actual > expected
	end
	if operator == ">=" then
		return actual >= expected
	end
	if operator == "<" then
		return actual < expected
	end
	if operator == "<=" then
		return actual <= expected
	end
	if operator == "contains" then
		if type(actual) == "string" and type(expected) == "string" then
			return string.find(string.lower(actual), string.lower(expected), 1, true) ~= nil
		end
		if type(actual) == "table" then
			for _, value in ipairs(actual) do
				if value == expected then
					return true
				end
			end
		end
		return false
	end
	if operator == "in" then
		if type(expected) == "table" then
			for _, value in ipairs(expected) do
				if actual == value then
					return true
				end
			end
		end
		return actual == expected
	end
	if operator == "exists" then
		return actual ~= nil and actual ~= ""
	end
	if operator == "not_exists" then
		return actual == nil or actual == ""
	end
	if operator == "not" then
		return not self:_compareValues(actual, expected, "==")
	end
	return actual == expected
end

function IAQuestStateMachine:_resolveConditionValue(condition, context)
	if condition == nil then
		return nil
	end

	if condition.value ~= nil then
		return condition.value
	end
	if condition.expected ~= nil then
		return condition.expected
	end
	if condition.match ~= nil then
		return condition.match
	end
	if condition.field ~= nil then
		return self:_getNestedValue(context, condition.field)
	end
	if condition.key ~= nil then
		return self:_getNestedValue(context, condition.key)
	end
	if condition.path ~= nil then
		return self:_getNestedValue(context, condition.path)
	end
	if condition.target ~= nil then
		return self:_getNestedValue(context, condition.target)
	end
	if condition.name ~= nil then
		return self:_getNestedValue(context, condition.name)
	end

	if condition.type == "level" then
		return self:_getNestedValue(context, "player.level") or self:_getNestedValue(context, "level") or self:_getNestedValue(context, "playerLevel")
	end
	if condition.type == "gameState" or condition.type == "state" then
		return self:_getNestedValue(context, "gameState") or self:_getNestedValue(context, "state") or self:_getNestedValue(context, "missionState")
	end
	if condition.type == "world" then
		return self:_getNestedValue(context, "world") or self:_getNestedValue(context, "worldState")
	end
	if condition.type == "field" then
		return self:_getNestedValue(context, "field") or self:_getNestedValue(context, "fieldState") or self:_getNestedValue(context, "fieldStatus")
	end
	if condition.type == "vehicle" then
		return self:_getNestedValue(context, "vehicle") or self:_getNestedValue(context, "vehicleState")
	end
	if condition.type == "place" then
		return self:_getNestedValue(context, "place") or self:_getNestedValue(context, "placeState")
	end
	if condition.type == "type" then
		return self:_getNestedValue(context, condition.value or condition.expected or "type")
	end

	if condition.type ~= nil and condition[condition.type] ~= nil then
		return condition[condition.type]
	end

	return nil
end

function IAQuestStateMachine:_resolveExpectedValue(condition, context)
	if condition == nil then
		return nil
	end
	if condition.expected ~= nil then
		return condition.expected
	end
	if condition.value ~= nil then
		return condition.value
	end
	if condition.equals ~= nil then
		return condition.equals
	end
	if condition.match ~= nil then
		return condition.match
	end
	if condition.type == "level" then
		return condition.level or condition.value
	end
	if condition.type == "gameState" or condition.type == "state" then
		return condition.state or condition.value
	end
	if condition.type == "world" then
		return condition.world or condition.value
	end
	if condition.type == "field" then
		return condition.fieldState or condition.value
	end
	if condition.type == "vehicle" then
		return condition.vehicle or condition.value
	end
	if condition.type == "place" then
		return condition.place or condition.value
	end
	return nil
end

function IAQuestStateMachine:_checkCondition(condition, context)
	if condition == nil then
		return true
	end

	if IAQuestConditionEvaluator ~= nil and type(IAQuestConditionEvaluator.evaluateCondition) == "function" then
		return IAQuestConditionEvaluator.evaluateCondition(condition, context)
	end

	if condition.type == "all" then
		local list = self:_normalizeConditionList(condition.conditions or condition.children or condition.items)
		for _, child in ipairs(list) do
			if not self:_checkCondition(child, context) then
				return false
			end
		end
		return true
	end

	if condition.type == "any" then
		local list = self:_normalizeConditionList(condition.conditions or condition.children or condition.items)
		for _, child in ipairs(list) do
			if self:_checkCondition(child, context) then
				return true
			end
		end
		return false
	end

	if condition.type == "not" then
		local list = self:_normalizeConditionList(condition.conditions or condition.children or condition.items)
		if #list > 0 then
			return not self:_checkCondition(list[1], context)
		end
		return true
	end

	local actual = self:_resolveConditionValue(condition, context)
	local expected = self:_resolveExpectedValue(condition, context)
	local operator = condition.operator or condition.op or condition.compare or condition.comparison
	if actual == nil and expected == nil then
		return true
	end
	if expected == nil and operator == nil then
		return actual ~= nil
	end
	return self:_compareValues(actual, expected, operator)
end

function IAQuestStateMachine:_checkConditionSet(conditions, context)
	local list = self:_normalizeConditionList(conditions)
	if #list == 0 then
		return true
	end

	for _, condition in ipairs(list) do
		if not self:_checkCondition(condition, context) then
			return false
		end
	end
	return true
end

function IAQuestStateMachine:checkStartConditions(runtime, context)
	if runtime == nil or runtime.definition == nil then
		return false
	end
	if runtime.definition.conditions == nil or not self:_hasTableValues(runtime.definition.conditions) then
		return true
	end
	return self:_checkConditionSet(runtime.definition.conditions, context or {})
end

function IAQuestStateMachine:checkStepCompletion(runtime, step, context)
	if runtime == nil or step == nil then
		return false
	end
	if runtime.status ~= "active" then
		return false
	end
	if step.conditions == nil or not self:_hasTableValues(step.conditions) then
		return true
	end
	return self:_checkConditionSet(step.conditions, context or {})
end

function IAQuestStateMachine:startQuest(runtime, context)
	if runtime == nil then
		return false
	end
	if runtime.status == "completed" or runtime.status == "failed" then
		return false
	end
	if runtime.status == "active" then
		return true
	end
	if runtime.status == "not_started" then
		runtime.status = "available"
	end
	if runtime.status == "available" and self:checkStartConditions(runtime, context) then
		if type(runtime.activate) == "function" then
			return runtime:activate()
		end
		runtime.status = "active"
		return true
	end
	return false
end

function IAQuestStateMachine:updateQuest(runtime, context)
	if runtime == nil then
		return false
	end

	if runtime.status == "completed" or runtime.status == "failed" then
		return runtime.status
	end

	if runtime.status == "not_started" then
		if self:checkStartConditions(runtime, context) then
			return self:startQuest(runtime, context)
		end
		runtime.status = "available"
		return false
	end

	if runtime.status == "available" then
		if self:checkStartConditions(runtime, context) then
			return self:startQuest(runtime, context)
		end
		return false
	end

	if runtime.status == "active" then
		local step = runtime:getCurrentStep()
		if step == nil then
			return self:completeQuest(runtime)
		end
		if self:checkStepCompletion(runtime, step, context) then
			if type(runtime.advanceStep) == "function" then
				local advanced = runtime:advanceStep()
				if runtime:isCompleted() then
					return self:completeQuest(runtime)
				end
				return advanced
			end
			return true
		end
	end

	return false
end

function IAQuestStateMachine:completeQuest(runtime)
	if runtime == nil then
		return false
	end
	if runtime.status == "completed" then
		return true
	end
	runtime.status = "completed"
	if runtime.completedAt == nil then
		runtime.completedAt = IAQuestStateMachine_getMissionTime()
	end
	if runtime.currentStepId ~= nil and runtime.stepStates ~= nil then
		runtime.stepStates[runtime.currentStepId] = "completed"
	end
	IAprintDebug("IAQuestStateMachine.completeQuest()", "quest " .. tostring(runtime.id or "?") .. " completed")
	return true
end

function IAQuestStateMachine:failQuest(runtime, reason)
	if runtime == nil then
		return false
	end
	if runtime.status == "completed" or runtime.status == "failed" then
		return runtime.status == "failed"
	end
	runtime.status = "failed"
	runtime.lastFailureReason = reason
	if runtime.failedAt == nil then
		runtime.failedAt = IAQuestStateMachine_getMissionTime()
	end
	if runtime.currentStepId ~= nil and runtime.stepStates ~= nil then
		runtime.stepStates[runtime.currentStepId] = "failed"
	end
	IAprintDebug("IAQuestStateMachine.failQuest()", "quest " .. tostring(runtime.id or "?") .. " failed: " .. tostring(reason))
	return true
end
