--
-- FS25 - InteractiveNeighbours - Quest Step Execution
--
-- @Interface: 1.0.0.0
-- @Author: AirFoxTwo
-- @Date: 02.10.2026
-- @Version: 1.0.0.0
-- Executes semantic step handlers for quest runtime objects. This layer resolves
-- and verifies step completion without controlling global quest managers,
-- rewards, savegames, or UI.

IAQuestStepExecution = {}
IAQuestStepExecution._mt = Class(IAQuestStepExecution)

function IAQuestStepExecution.new()
	local self = setmetatable({}, IAQuestStepExecution._mt)
	self.handlers = IAQuestStepHandlers or {}
	return self
end

function IAQuestStepExecution:getHandler(stepType)
	if stepType == nil then
		return nil
	end
	if self.handlers ~= nil and self.handlers[stepType] ~= nil then
		return self.handlers[stepType]
	end
	if IAQuestStepHandlers ~= nil and IAQuestStepHandlers[stepType] ~= nil then
		return IAQuestStepHandlers[stepType]
	end
	return nil
end

function IAQuestStepExecution:_getMissionTime()
	if g_currentMission ~= nil and g_currentMission.time ~= nil then
		return g_currentMission.time
	end
	return nil
end

function IAQuestStepExecution:_ensureRuntimeStepState(runtime, step)
	if runtime == nil or step == nil then
		return
	end
	if runtime.stepStates == nil then
		runtime.stepStates = {}
	end
	if step.id ~= nil and runtime.stepStates[step.id] == nil then
		runtime.stepStates[step.id] = "pending"
	end
end

function IAQuestStepExecution:onStepStarted(step, runtime, context)
	if step == nil then
		return false
	end
	self:_ensureRuntimeStepState(runtime, step)
	if runtime ~= nil and runtime.currentStepId == nil then
		runtime.currentStepId = step.id
	end
	if runtime ~= nil and runtime.currentStepIndex ~= nil and runtime.currentStepIndex == 0 then
		runtime.currentStepIndex = 1
	end
	if runtime ~= nil and runtime.stepStates ~= nil and step.id ~= nil then
		runtime.stepStates[step.id] = "active"
	end
	step.status = "active"
	step.startedAt = self:_getMissionTime()
	return true
end

function IAQuestStepExecution:onStepUpdated(step, runtime, context)
	if step == nil then
		return { handled = false, fulfilled = false, reason = "step is nil" }
	end
	self:_ensureRuntimeStepState(runtime, step)
	local handler = self:getHandler(step.type)
	if handler == nil then
		return { handled = false, fulfilled = false, reason = "no handler for step type: " .. tostring(step.type) }
	end
	local result = handler(step, runtime, context)
	if result == nil then
		result = { handled = false, fulfilled = false, reason = "handler returned nil" }
	end
	result.handled = result.handled ~= false
	if runtime ~= nil and runtime.stepStates ~= nil and step.id ~= nil and result.fulfilled then
		runtime.stepStates[step.id] = "completed"
	end
	if result.fulfilled ~= step._lastQuestFulfilled or result.handled == false then
		IAprintDebug("IAQuestStepExecution.onStepUpdated()", string.format("step '%s' type=%s handled=%s fulfilled=%s reason=%s",
			tostring(step.id), tostring(step.type), tostring(result.handled), tostring(result.fulfilled), tostring(result.reason)))
		step._lastQuestFulfilled = result.fulfilled
	end
	return result
end

function IAQuestStepExecution:onStepCompleted(step, runtime, context)
	if step == nil then
		return false
	end
	self:_ensureRuntimeStepState(runtime, step)
	if runtime ~= nil and runtime.stepStates ~= nil and step.id ~= nil then
		runtime.stepStates[step.id] = "completed"
	end
	step.status = "completed"
	step.completedAt = self:_getMissionTime()
	return true
end

function IAQuestStepExecution:executeStep(runtime, step, context)
	if runtime == nil or step == nil then
		return false
	end
	if runtime.status ~= "active" then
		return false
	end
	self:onStepStarted(step, runtime, context)
	local result = self:onStepUpdated(step, runtime, context)
	if result ~= nil and result.fulfilled then
		self:onStepCompleted(step, runtime, context)
		return true
	end
	return false
end
