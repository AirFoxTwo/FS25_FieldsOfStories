--
-- FS25 - InteractiveNeighbours - Quest Runtime
--
-- @Interface: 1.0.0.0
-- @Author: AirFoxTwo
-- @Date: 02.10.2026
-- @Version: 1.0.0.0
-- Runtime state for active quest instances. This object manages progression and
-- step state only; it does not execute gameplay logic or UI callbacks.

IAQuestRuntime = {}
IAQuestRuntime._mt = Class(IAQuestRuntime)

local function IAQuestRuntime_getMissionTimestamp()
	if g_currentMission ~= nil and g_currentMission.time ~= nil then
		return g_currentMission.time
	end
	return nil
end

--- Monotonic in-game hours (year/month/day/hour) for cooldowns and time limits; nil when unavailable.
local function IAQuestRuntime_getGameHours()
	if getCurrentGameHours ~= nil then
		local ok, hours = IAsafeCall("IAQuestRuntime.getCurrentGameHours", getCurrentGameHours)
		if ok then
			return hours
		end
	end
	return nil
end

-- Create a new IAQuestRuntime instance from a pure IAQuestDefinition.
-- @param table definition - IAQuestDefinition instance
-- @return IAQuestRuntime
function IAQuestRuntime.new(definition)
	local self = setmetatable({}, IAQuestRuntime._mt)

	self.id = nil
	self.definition = definition
	self.status = "not_started"
	self.currentStepIndex = 0
	self.currentStepId = nil
	self.stepStates = {}
	self.startedAt = nil
	self.completedAt = nil
	self.failedAt = nil
	-- In-game hours (IAHelper.getCurrentGameHours) used for the completion time limit and the repeatable cooldown.
	self.startedAtGameHours = nil
	self.finishedAtGameHours = nil
	self.finishedCooldownMonths = nil

	if definition ~= nil then
		self.id = definition.id
		self:_syncDefinitionStepStates()
	end

	return self
end

function IAQuestRuntime:_syncDefinitionStepStates()
	if self.definition == nil or self.definition.steps == nil then
		self.stepStates = {}
		return
	end

	self.stepStates = {}
	for index, step in ipairs(self.definition.steps) do
		local stepId = (step ~= nil and step.id ~= nil) and step.id or tostring(index)
		self.stepStates[stepId] = "pending"
	end
end

function IAQuestRuntime:_setStepState(stepId, stepStatus)
	if stepId == nil or self.stepStates == nil then
		return
	end
	self.stepStates[stepId] = stepStatus
end

--- Background steps (<background>true</background>) run in parallel with the main sequence and never
-- become the current step, but they still have to complete before the quest can finish.
local function IAQuestRuntime_isBackgroundStep(step)
	return step ~= nil and step.background == true
end

--- Index of the next non-background (blocking) step at or after `fromIndex`, or nil when there is none.
function IAQuestRuntime:_findBlockingStepIndex(fromIndex)
	local steps = self.definition ~= nil and self.definition.steps or nil
	if steps == nil then
		return nil
	end
	local index = fromIndex
	while index <= #steps do
		if not IAQuestRuntime_isBackgroundStep(steps[index]) then
			return index
		end
		index = index + 1
	end
	return nil
end

--- True while at least one background step is not yet completed (the quest must wait for these).
function IAQuestRuntime:hasPendingBackgroundSteps()
	local steps = self.definition ~= nil and self.definition.steps or nil
	if steps == nil then
		return false
	end
	for index, step in ipairs(steps) do
		if IAQuestRuntime_isBackgroundStep(step) then
			local stepId = (step.id ~= nil) and step.id or tostring(index)
			if self.stepStates == nil or self.stepStates[stepId] ~= "completed" then
				return true
			end
		end
	end
	return false
end

--- True once the step with `stepId` has been reached (active or completed).
function IAQuestRuntime:isStepReached(stepId)
	if stepId == nil or stepId == "" or self.stepStates == nil then
		return false
	end
	local state = self.stepStates[stepId]
	return state == "active" or state == "completed"
end

--- A background step is armed once its optional <startAfter> step has been reached; without a
-- <startAfter> it is armed as soon as the quest is active. Anchors the step's own delay
-- (<ringDelay> for phone_call) to that moment instead of quest start.
function IAQuestRuntime:isBackgroundStepArmed(step)
	if step == nil or step.background ~= true then
		return true
	end
	if step.startAfter == nil or step.startAfter == "" then
		return true
	end
	return self:isStepReached(step.startAfter)
end

function IAQuestRuntime:markAvailable()
	if self.status == "not_started" then
		self.status = "available"
	end
	return self.status
end

function IAQuestRuntime:activate()
	if self.status == "completed" or self.status == "failed" then
		return false
	end

	if self.startedAt == nil then
		self.startedAt = IAQuestRuntime_getMissionTimestamp()
	end
	-- A fresh run must re-resolve its target field/place and re-provision its vehicles.
	self.questPlaceCache = nil
	self.questStepPositions = nil
	self.questFieldCache = nil
	self.questFieldPoseCache = nil
	self.questFieldSurvey = nil
	self.questFieldSurveyAttemptAt = nil
	self.questFieldSurveyLastError = nil
	self.questProvisionedVehicles = nil
	self.questLoanPending = nil
	self.questWaitStart = nil
	-- R17 NOTE: questBulkSeedDone / questBulkSeedDiag are deliberately NOT cleared here. The
	-- production start path seeds the source silo right BEFORE stateMachine.startQuest (see
	-- IAQuestManager:startQuestById), so clearing the seed record on activate() would erase the
	-- just-written bookkeeping and re-seed on the next start. The record is cleared on
	-- resetQuestById (a genuinely new run) instead.
	self.questBulkSeedReported = nil
	-- R18: the condition seeding (dirt/damage/fuel) and the borrow-return bookkeeping are per-run
	-- state. A runtime that is re-activated (repeatable quest, or a runtime restored from the shared
	-- savegame and started again) must seed the freshly provided unit again — otherwise a refuel
	-- quest hands over a full tank and its step can never be completed.
	self.questVehicleConditionSeeded = nil
	self.questSeededVehicleIds = nil
	self.questBorrowFillEmptyAt = nil
	self.questBorrowFillEmptyResult = nil
	self.iaBorrowReturnBlockLogged = nil
	self.iaBorrowCollectPoseMismatch = nil
	-- The giver-vehicle hiding records and the borrow lists of a previous run point at units of that
	-- run (or at a state that no longer exists after a reload). Keeping them made a re-started run
	-- believe the giver's car was already hidden (so it never hid it) and that units it no longer
	-- borrows were still its own.
	self.questHiddenCharacterVehicles = nil
	self.questReservedVehicles = nil
	self.questBorrowedVehicle = nil
	self.questBorrowedVehicles = nil
	self.questBorrowCleanupAt = nil
	self.questVehicleMarkerArrived = nil
	-- ... and picks its random demo machine from a fresh per-run seed.
	self.questVehiclePickSeed = nil
	-- ... and re-bind its fieldwork contract (see IAQuestFieldwork).
	self.questFieldworkDone = nil
	self.questFieldworkMission = nil
	self.questFieldworkAttempts = nil
	self.questFieldworkAbandoned = nil
	self.questFieldworkFarmlandId = nil
	-- Start of this run: basis for the completion time limit (set fresh on every restart).
	self.startedAtGameHours = IAQuestRuntime_getGameHours()
	self.finishedAtGameHours = nil
	self.finishedCooldownMonths = nil
	self.status = "active"

	if self.definition == nil or self.definition.steps == nil or #self.definition.steps == 0 then
		self.status = "completed"
		self.completedAt = IAQuestRuntime_getMissionTimestamp()
		self.currentStepIndex = 0
		self.currentStepId = nil
		return true
	end

	local firstIndex = self:_findBlockingStepIndex(1)
	if firstIndex == nil then
		-- Only background steps: nothing blocks the sequence, the manager completes the quest once
		-- those background steps are done.
		self.currentStepIndex = #self.definition.steps + 1
		self.currentStepId = nil
		for index, step in ipairs(self.definition.steps) do
			local stepId = (step ~= nil and step.id ~= nil) and step.id or tostring(index)
			if self.stepStates[stepId] == nil then
				self.stepStates[stepId] = "pending"
			end
		end
		return true
	end

	self.currentStepIndex = firstIndex
	self.currentStepId = self.definition.steps[firstIndex].id
	self:_setStepState(self.currentStepId, "active")

	for index, step in ipairs(self.definition.steps) do
		local stepId = (step ~= nil and step.id ~= nil) and step.id or tostring(index)
		if index ~= self.currentStepIndex and self.stepStates[stepId] == nil then
			self.stepStates[stepId] = "pending"
		end
	end

	return true
end

function IAQuestRuntime:getCurrentStep()
	if self.definition == nil or self.definition.steps == nil then
		return nil
	end
	if self.currentStepIndex < 1 or self.currentStepIndex > #self.definition.steps then
		return nil
	end
	return self.definition.steps[self.currentStepIndex]
end

function IAQuestRuntime:advanceStep()
	if self.status == "completed" or self.status == "failed" then
		return false
	end

	local current = self:getCurrentStep()
	if current ~= nil and self.currentStepId ~= nil then
		self:_setStepState(self.currentStepId, "completed")
	end

	if self.definition == nil or self.definition.steps == nil or #self.definition.steps == 0 then
		self.status = "completed"
		self.completedAt = IAQuestRuntime_getMissionTimestamp()
		self.currentStepIndex = 0
		self.currentStepId = nil
		return true
	end

	local nextIndex = self:_findBlockingStepIndex(self.currentStepIndex + 1)
	if nextIndex ~= nil then
		self.currentStepIndex = nextIndex
		self.currentStepId = self.definition.steps[nextIndex].id
		self.status = "active"
		self:_setStepState(self.currentStepId, "active")
		return true
	end

	-- Main sequence exhausted. If a background step is still open (e.g. a pending call), stay active
	-- so the manager keeps driving it; the quest is completed once it finishes.
	if self:hasPendingBackgroundSteps() then
		self.currentStepIndex = #self.definition.steps + 1
		self.currentStepId = nil
		self.status = "active"
		return true
	end

	self.currentStepIndex = #self.definition.steps
	self.currentStepId = self.definition.steps[self.currentStepIndex].id
	self:_setStepState(self.currentStepId, "completed")
	self.status = "completed"
	self.completedAt = IAQuestRuntime_getMissionTimestamp()
	return true
end

function IAQuestRuntime:isCompleted()
	return self.status == "completed"
end

function IAQuestRuntime:fail()
	self.status = "failed"
	self.failedAt = IAQuestRuntime_getMissionTimestamp()
	if self.currentStepId ~= nil then
		self:_setStepState(self.currentStepId, "failed")
	end
	return true
end
