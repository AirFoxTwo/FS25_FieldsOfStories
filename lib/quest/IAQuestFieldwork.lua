--
-- FS25 - InteractiveNeighbours - Quest Fieldwork
--
-- @Interface: 1.0.0.0
-- @Author: AirFoxTwo
-- @Date: 04.10.2026
-- @Version: 1.0.0.0
-- Binds a quest <step type="fieldwork"> to the game's fieldwork contract machinery
-- (IAFieldOutcomeMission, "quest mode"): the mission takes the quest field, which is what grants
-- the player the work rights the engine otherwise denies on somebody else's field
-- (field.currentMission), and completion is reported by the standard field probe evaluation.
-- The contract runs like the fieldwork contracts we already have: the harvest has to be delivered
-- to the giver's farm, and the per-hectare reward stays as declared by the job type. It is only
-- kept off the neighbour's daily schedule, reports its end state back to the run, and is tagged
-- with the quest id (persisted with the contract) so a savegame load keeps the contract — including
-- its delivery progress — and the quest re-binds to it.
-- A giver without a placeable has nothing to deliver to, so the contract falls back to the
-- field-outcome job (same expected field state, no delivery leg) instead of never finishing.
-- R22: before the contract is created, the quest field is compared against the job's pruned
-- expected field state. A grass-mowing, cultivate or spray quest whose field already matches
-- (freshly cut, already cultivated, already sprayed) is failed as "field needs no work" instead
-- of spawning a contract the probe evaluator would complete without any player work.
-- This module owns the engine-facing mission lifecycle; the step handler only reports whether
-- the fieldwork is done, and IAQuestManager decides when to call into this layer.

IAQuestFieldwork = {}
IAQuestFieldwork._mt = Class(IAQuestFieldwork)

-- Prefix of the synthetic situation id a quest field mission carries (never placed on a neighbour
-- schedule, so it only has to be unique within a run).
IAQuestFieldwork.CONFIG_ID_PREFIX = "ia_quest_fieldwork_"

-- Fieldwork job used when a step does not declare <fieldworkType>.
IAQuestFieldwork.DEFAULT_JOB_TYPE = "harvest"

-- Give up after this many failed mission attempts (e.g. the target field is occupied by another
-- contract) so a broken setup cannot retry — and log — every frame.
IAQuestFieldwork.MAX_ATTEMPTS = 5

local function getQuestManager()
	if IANeighbours ~= nil and IANeighbours.questManager ~= nil then
		return IANeighbours.questManager
	end
	return nil
end

local function getGameLoopHelper()
	if IANeighbours ~= nil and IANeighbours.gameLoopHelper ~= nil then
		return IANeighbours.gameLoopHelper
	end
	return nil
end

--- Fail the run once the fieldwork contract can no longer be provided (creation gave up or the
--- contract was aborted too often). Failing instead of leaving the step open prevents a soft-lock.
local function failQuestRun(runtime, reason)
	if runtime == nil or runtime.status ~= "active" then
		return
	end
	local manager = getQuestManager()
	if manager ~= nil and type(manager.failQuestUnavailable) == "function" then
		IAsafeCall("IAQuestFieldwork.failQuestUnavailable",
			manager.failQuestUnavailable, manager, runtime, reason)
	end
end

local function getPlayerFarmId()
	if g_currentMission ~= nil and type(g_currentMission.getFarmId) == "function" then
		local ok, farmId = IAsafeCall("IAQuestFieldwork.getCurrentFarmId",
			g_currentMission.getFarmId, g_currentMission)
		if ok and farmId ~= nil then
			return tonumber(farmId)
		end
	end
	if g_localPlayer ~= nil and g_localPlayer.farmId ~= nil then
		return tonumber(g_localPlayer.farmId)
	end
	return nil
end

--- The quest giver (definition character) as neighbour table, or nil before the map is loaded.
local function getQuestGiver(runtime)
	if runtime == nil then
		return nil
	end
	if IAQuestMission ~= nil and type(IAQuestMission.getNeighbour) == "function" then
		local ok, neighbour = IAsafeCall("IAQuestFieldwork.getNeighbour",
			IAQuestMission.getNeighbour, runtime)
		if ok and neighbour ~= nil then
			return neighbour
		end
	end
	local characterId = runtime.definition ~= nil and runtime.definition.character or nil
	if characterId == nil or IANeighbours == nil or IANeighbours.neighbours == nil then
		return nil
	end
	for _, neighbour in pairs(IANeighbours.neighbours) do
		if neighbour ~= nil and not neighbour.isDeleted and tostring(neighbour.id) == tostring(characterId) then
			return neighbour
		end
	end
	return nil
end

local function getFieldFarmlandId(field)
	if field == nil then
		return nil
	end
	if field.farmland ~= nil and type(field.farmland.getId) == "function" then
		local ok, farmlandId = IAsafeCall("IAQuestFieldwork.getFarmlandId",
			field.farmland.getId, field.farmland)
		if ok and tonumber(farmlandId) ~= nil then
			return tonumber(farmlandId)
		end
	end
	if type(field.getFarmlandId) == "function" then
		local ok, farmlandId = IAsafeCall("IAQuestFieldwork.getFarmlandId", field.getFarmlandId, field)
		if ok and tonumber(farmlandId) ~= nil then
			return tonumber(farmlandId)
		end
	end
	return nil
end

local function debug(message)
	IAprintDebug("IAQuestFieldwork", message, nil, nil, nil)
end

function IAQuestFieldwork.new()
	local self = setmetatable({}, IAQuestFieldwork._mt)
	self.resolver = IAQuestPositionResolver and type(IAQuestPositionResolver.new) == "function"
		and IAQuestPositionResolver.new() or nil
	return self
end

--- True for a step that needs a live fieldwork contract on a dynamic field.
function IAQuestFieldwork.isFieldworkStep(step)
	return step ~= nil and step.type == "fieldwork"
end

--- 1-based index and step of the quest's first fieldwork step (nil when the quest has none).
-- @return number|nil index
-- @return table|nil step
function IAQuestFieldwork.getFieldworkStep(runtime)
	if runtime == nil or runtime.definition == nil or type(runtime.definition.steps) ~= "table" then
		return nil, nil
	end
	for index, step in ipairs(runtime.definition.steps) do
		if IAQuestFieldwork.isFieldworkStep(step) then
			return index, step
		end
	end
	return nil, nil
end

--- Step id used for the runtime bookkeeping (falls back to the step index).
local function getStepKey(step, index)
	if step ~= nil and step.id ~= nil then
		return tostring(step.id)
	end
	return tostring(index or "")
end

--- True once the quest's fieldwork is behind us — this run (questFieldworkDone, set when the
-- mission finishes) or a restored savegame (the run already advanced past the fieldwork step).
function IAQuestFieldwork.isSatisfied(runtime)
	if runtime == nil then
		return false
	end
	if runtime.questFieldworkDone == true then
		return true
	end
	local index = IAQuestFieldwork.getFieldworkStep(runtime)
	if index == nil then
		return false
	end
	return (tonumber(runtime.currentStepIndex) or 0) > index
end

--- Fieldwork preparations start one step before the fieldwork step: the player has to drive to the
--- field first (goto step), and harvesting must already be permitted when they arrive there.
function IAQuestFieldwork.isPhaseActive(runtime)
	if runtime == nil or runtime.status ~= "active" then
		return false
	end
	local index = IAQuestFieldwork.getFieldworkStep(runtime)
	if index == nil then
		return false
	end
	return (tonumber(runtime.currentStepIndex) or 0) >= (index - 1)
end

--- Job type declared by the step (<fieldworkType>), e.g. "harvest".
function IAQuestFieldwork.getStepJobType(step)
	local raw = step ~= nil and (step.fieldworkType or step.job) or nil
	if raw == nil or tostring(raw) == "" then
		return IAQuestFieldwork.DEFAULT_JOB_TYPE
	end
	return tostring(raw)
end

--- Field the step's position selector resolves to (the quest field), or nil when it cannot be
--- resolved yet. Shares IAQuestPositionResolver's per-runtime field cache, so the approach step
--- and the fieldwork step always target the same field.
function IAQuestFieldwork:_resolveStepField(step, context)
	local position = step ~= nil and step.position or nil
	if position == nil then
		return nil
	end
	local resolver = self.resolver
	if resolver == nil and IAQuestPositionResolver ~= nil and type(IAQuestPositionResolver.new) == "function" then
		resolver = IAQuestPositionResolver.new()
		self.resolver = resolver
	end
	if resolver == nil then
		return nil
	end
	local ok, pose = IAsafeCall("IAQuestFieldwork.resolvePosition", resolver.resolve, resolver, position, context)
	if not ok or pose == nil then
		return nil
	end
	return pose.field
end

--- True when the giver can receive a grain delivery (has a placeable — the mission's delivery silo).
-- @param table|nil giver neighbour
-- @return boolean
function IAQuestFieldwork.giverCanReceiveDelivery(giver)
	if giver == nil or type(giver.getFirstPlaceable) ~= "function" then
		return false
	end
	local ok, placeable = IAsafeCall("IAQuestFieldwork.getFirstPlaceable", giver.getFirstPlaceable, giver)
	return ok and placeable ~= nil
end

--- The field-outcome contract of this quest run, wherever it currently lives: bound on the runtime
--- (this session) or restored from IANeighbours_outbound.xml by the mission registry (savegame load).
-- @return table|nil mission
function IAQuestFieldwork._findBoundMission(runtime)
	if runtime == nil or runtime.id == nil then
		return nil
	end
	local missions = g_missionManager ~= nil and g_missionManager.missions or nil
	if type(missions) ~= "table" then
		return nil
	end
	local target = tostring(runtime.id)
	for _, mission in ipairs(missions) do
		if mission ~= nil and mission.iaQuestId ~= nil and tostring(mission.iaQuestId) == target
			and mission.isDeleted ~= true
			and (MissionStatus == nil or mission.status ~= MissionStatus.FINISHED) then
			return mission
		end
	end
	return nil
end

--- Create the field-outcome contract for the quest field (idempotent per frame, bounded retries).
function IAQuestFieldwork:_start(runtime, context)
	local index, step = IAQuestFieldwork.getFieldworkStep(runtime)
	if step == nil then
		return
	end
	local requestContext = context or {}
	requestContext.questRuntime = runtime
	local field = self:_resolveStepField(step, requestContext)
	if field == nil then
		return
	end
	local farmlandId = getFieldFarmlandId(field)
	local farmId = getPlayerFarmId()
	if farmlandId == nil or farmId == nil then
		return
	end

	local helper = getGameLoopHelper()
	if helper == nil or type(helper.createAndRegisterFieldMissionForOpenFieldwork) ~= "function" then
		return
	end

	local giver = getQuestGiver(runtime)
	local jobType = IAQuestFieldwork.getStepJobType(step)

	-- R22 precheck: do not create a contract for a field that already satisfies the job's outcome.
	-- The decision is made once per run/step (questFieldworkNoWork), so a failed run never re-logs.
	-- The flag is deliberately not persisted: on a savegame load it is nil and the live field state
	-- is re-evaluated. If a restored run is active with the flag still set, keep it failed instead
	-- of soft-locking the fieldwork step.
	if runtime.questFieldworkNoWork ~= nil then
		if runtime.questFieldworkNoWork == true and runtime.status == "active" then
			failQuestRun(runtime, runtime.questFieldworkNoWorkReason or "field needs no work")
		end
		return
	end
	local alreadyDone, noWorkReason = IAQuestFieldwork.fieldAlreadySatisfiesOutcome(step, field, jobType)
	if alreadyDone then
		runtime.questFieldworkNoWork = true
		runtime.questFieldworkNoWorkReason = noWorkReason
		debug(string.format("fieldwork not needed: field already satisfies outcome (quest=%s job=%s): %s",
			tostring(runtime.id), tostring(jobType), tostring(noWorkReason or "expected field state already present")))
		failQuestRun(runtime, "field needs no work (" .. tostring(jobType) .. ")")
		return
	end

	local config = {
		id = IAQuestFieldwork.CONFIG_ID_PREFIX .. tostring(runtime.id) .. "_" .. getStepKey(step, index),
		fieldwork = jobType,
	}
	if not IAQuestFieldwork._applyDeliveryFallbackIfNeeded(config, jobType, giver, field, runtime) then
		return
	end
	local row = {
		farmlandId = farmlandId,
		questId = runtime.id,
		neighbourId = giver ~= nil and tonumber(giver.id) or nil,
		neighbourFirstName = giver ~= nil and tostring(giver.name) or nil,
		config = config,
	}
	-- No spawned vehicles (the quest provisions them) and no IAMissionBorrow session: the loaned
	-- machine is the quest's business, the contract only grants field access and tracks the outcome.
	local mission = helper:createAndRegisterFieldMissionForOpenFieldwork(row, farmId, false, true, false)
	if mission ~= nil then
		runtime.questFieldworkMission = mission
		runtime.questFieldworkFarmlandId = farmlandId
		debug(string.format("started fieldwork contract quest=%s farmlandId=%s job=%s reward=%s",
			tostring(runtime.id), tostring(farmlandId), tostring(config.fieldwork), tostring(mission.reward)))
		return
	end

	runtime.questFieldworkAttempts = (tonumber(runtime.questFieldworkAttempts) or 0) + 1
	if runtime.questFieldworkAttempts >= IAQuestFieldwork.MAX_ATTEMPTS then
		runtime.questFieldworkAbandoned = true
		debug(string.format("giving up on farmlandId=%s after %d attempts (quest=%s)",
			tostring(farmlandId), runtime.questFieldworkAttempts, tostring(runtime.id)))
		failQuestRun(runtime, "fieldwork contract unavailable")
	end
end

--- Standard harvest contracts deliver the grain to the giver's farm. Without a placeable there is
--- nothing to deliver to, so swap the job for the field-outcome one (same expected field state,
--- no delivery leg) instead of creating a contract that could never finish.
-- @return boolean true when the config is usable as-is (or was converted), false to retry later
function IAQuestFieldwork._applyDeliveryFallbackIfNeeded(config, jobType, giver, field, runtime)
	if IAFieldwork == nil or type(IAFieldwork.normalizeFieldworkJobType) ~= "function" then
		return true
	end
	local jobEnum = IAFieldwork.normalizeFieldworkJobType(tostring(jobType))
	local needsDelivery = jobEnum ~= nil and type(IAFieldwork.isDeliveryRequiredJobType) == "function"
		and IAFieldwork.isDeliveryRequiredJobType(jobEnum) == true
	if not needsDelivery or IAQuestFieldwork.giverCanReceiveDelivery(giver) then
		return true
	end
	local expected = type(IAFieldwork.getExpectedFieldStateAfterJob) == "function"
		and IAFieldwork.getExpectedFieldStateAfterJob(jobEnum, field) or nil
	if expected == nil or expected.fruitTypeIndex == nil or expected.growthState == nil then
		-- Field state not readable yet (field not loaded / no crop): retry on the next update.
		return false
	end
	config.fieldwork = IAFieldwork.JobType ~= nil and IAFieldwork.JobType.IA_FIELD_OUTCOME or "ia_field_outcome"
	config.fieldStateOutcome = {
		fruitTypeIndex = expected.fruitTypeIndex,
		growthState = expected.growthState,
	}
	debug(string.format("giver has no placeable to deliver to — using a field-only outcome (quest=%s giver=%s)",
		tostring(runtime ~= nil and runtime.id), tostring(giver ~= nil and giver.id)))
	return true
end

--- Numeric equality for a pruned FieldState key. All keys the precheck compares are numeric
--- (fruitTypeIndex, growthState, groundType, weedState), so a plain tonumber comparison is enough
--- when the probe evaluator is unavailable.
local function numericFieldKeyMatches(expected, actual)
	local e = tonumber(expected)
	local a = tonumber(actual)
	return e ~= nil and a ~= nil and e == a
end

--- R22 precheck: true when the quest field already matches the job's pruned expected outcome, so a
--- newly created contract would complete immediately without the player doing the job. Only the
--- three job types whose expected state can already be true on a freshly finished parcel are
--- checked (grass mowing, cultivate, spray). Everything else returns false: the expected state is
--- either derived from the current state (fertilize sprayLevel = current + 1, harvest/harrow use the
--- field's own fruit) or structural (seed/plow/lime/stone picking), and a generic key comparison
--- must never mistake those for "already done". Side-effect free: it only reads field state and
--- never logs.
-- @param table|nil step fieldwork step (reserved for future per-step guards)
-- @param table|nil field resolved quest field
-- @param string|nil jobType raw step fieldworkType, e.g. "grass_mowing"
-- @return boolean alreadyDone
-- @return string|nil reason matched keys, e.g. "fruitTypeIndex=3, growthState=1"
function IAQuestFieldwork.fieldAlreadySatisfiesOutcome(step, field, jobType)
	if step == nil or field == nil or IAFieldwork == nil
		or type(IAFieldwork.normalizeFieldworkJobType) ~= "function" then
		return false, nil
	end
	local jobEnum = IAFieldwork.normalizeFieldworkJobType(tostring(jobType))
	if jobEnum == nil or IAFieldwork.JobType == nil then
		return false, nil
	end
	local checkable = jobEnum == IAFieldwork.JobType.GRASS_MOWING
		or jobEnum == IAFieldwork.JobType.CULTIVATE
		or jobEnum == IAFieldwork.JobType.SPRAY
	if not checkable then
		return false, nil
	end
	if type(IAFieldwork.getExpectedFieldStateAfterJob) ~= "function"
		or type(IAFieldwork.pruneExpectedFieldStateForValidation) ~= "function" then
		return false, nil
	end
	local okExpected, expected = IAsafeCall("IAQuestFieldwork.getExpectedFieldStateAfterJob",
		IAFieldwork.getExpectedFieldStateAfterJob, jobEnum, field)
	if not okExpected or expected == nil or type(expected) ~= "table" then
		return false, nil
	end
	local hasAny = false
	for _ in pairs(expected) do
		hasAny = true
		break
	end
	if not hasAny then
		return false, nil
	end
	-- Copy before pruning: pruneExpectedFieldStateForValidation mutates its argument in place.
	local pruned = {}
	for k, v in pairs(expected) do
		pruned[k] = v
	end
	IAFieldwork.pruneExpectedFieldStateForValidation(pruned, jobEnum)
	hasAny = false
	for _ in pairs(pruned) do
		hasAny = true
		break
	end
	if not hasAny then
		return false, nil
	end
	local current = field.fieldState
	if current == nil and type(IAHelper_getFieldStateFresh) == "function" then
		local okFresh, fresh = IAsafeCall("IAQuestFieldwork.getFreshFieldState", IAHelper_getFieldStateFresh, field)
		if okFresh and fresh ~= nil then
			current = fresh
		end
	end
	if current == nil or type(current) ~= "table" then
		return false, nil
	end
	local satisfied = false
	if IAFieldOutcomeMissionProbeEvaluator ~= nil
		and type(IAFieldOutcomeMissionProbeEvaluator.probeSatisfiesExpected) == "function" then
		local okProbe, probeResult = IAsafeCall("IAQuestFieldwork.probeSatisfiesExpected",
			IAFieldOutcomeMissionProbeEvaluator.probeSatisfiesExpected,
			pruned, tostring(jobType), current)
		satisfied = okProbe and probeResult == true
	else
		satisfied = true
		for k, exp in pairs(pruned) do
			if not numericFieldKeyMatches(exp, current[k]) then
				satisfied = false
				break
			end
		end
	end
	if not satisfied then
		return false, nil
	end
	local keys = {}
	for k in pairs(pruned) do
		table.insert(keys, tostring(k))
	end
	table.sort(keys)
	local parts = {}
	for _, k in ipairs(keys) do
		table.insert(parts, string.format("%s=%s", k, tostring(current[k])))
	end
	return true, table.concat(parts, ", ")
end

--- Idempotent per-frame hook: binds (and keeps bound to) the quest's fieldwork contract.
function IAQuestFieldwork:sync(runtime, context)
	if runtime == nil or runtime.status ~= "active" then
		return
	end
	if IAQuestFieldwork.isSatisfied(runtime) or runtime.questFieldworkAbandoned == true then
		return
	end
	local mission = runtime.questFieldworkMission
	if mission == nil then
		-- A savegame load restores the contract through the mission registry, so the run only has to
		-- pick it up again (creating a second one would be refused: the field is already taken).
		mission = IAQuestFieldwork._findBoundMission(runtime)
		if mission ~= nil then
			runtime.questFieldworkMission = mission
			runtime.questFieldworkAttempts = nil
		end
	end
	if mission ~= nil and (mission.isDeleted == true
		or (MissionStatus ~= nil and mission.status == MissionStatus.FINISHED)) then
		-- Gone without our finish hook (engine cleanup): drop the stale handle.
		runtime.questFieldworkMission = nil
		mission = nil
	end
	if mission ~= nil or not IAQuestFieldwork.isPhaseActive(runtime) then
		return
	end
	self:_start(runtime, context)
end

--- Finish the bound fieldwork contract when the quest ends (completed, failed, reset).
function IAQuestFieldwork:release(runtime, finishState)
	if runtime == nil then
		return
	end
	local mission = runtime.questFieldworkMission or IAQuestFieldwork._findBoundMission(runtime)
	runtime.questFieldworkMission = nil
	runtime.questFieldworkAttempts = nil
	runtime.questFieldworkAbandoned = nil
	runtime.questFieldworkFarmlandId = nil
	runtime.questFieldworkNoWork = nil
	runtime.questFieldworkNoWorkReason = nil
	if mission == nil or mission.isDeleted == true or MissionFinishState == nil then
		return
	end
	if MissionStatus ~= nil and mission.status == MissionStatus.FINISHED then
		return
	end
	if type(mission.finish) ~= "function" then
		return
	end
	debug(string.format("releasing fieldwork contract quest=%s state=%s",
		tostring(runtime.id), tostring(finishState or MissionFinishState.CANCELED)))
	IAsafeCall("IAQuestFieldwork.finishMission",
		mission.finish, mission, finishState or MissionFinishState.CANCELED)
end

--- IAFieldOutcomeMission:finish() hook. A successful contract means the quest's fieldwork is done;
--- any other end state (engine cancel, timeout) leaves the step open so the run can retry.
function IAQuestFieldwork.onMissionFinished(mission, finishState)
	local questId = mission ~= nil and mission.iaQuestId or nil
	if questId == nil then
		return
	end
	local manager = getQuestManager()
	if manager == nil or type(manager.getRuntimeById) ~= "function" then
		return
	end
	local ok, runtime = IAsafeCall("IAQuestFieldwork.getRuntimeById", manager.getRuntimeById, manager, questId)
	if not ok or runtime == nil then
		return
	end
	if runtime.questFieldworkMission == mission then
		runtime.questFieldworkMission = nil
	end
	local success = MissionFinishState ~= nil and finishState == MissionFinishState.SUCCESS
	if success then
		runtime.questFieldworkDone = true
		runtime.questFieldworkAttempts = nil
	else
		-- Engine-side abort (contract menu cancel, timeout): keep the step workable, but bound
		-- how often the contract is re-created.
		local attempts = (tonumber(runtime.questFieldworkAttempts) or 0) + 1
		runtime.questFieldworkAttempts = attempts
		runtime.questFieldworkAbandoned = attempts >= IAQuestFieldwork.MAX_ATTEMPTS or nil
		if runtime.questFieldworkAbandoned then
			failQuestRun(runtime, "fieldwork contract aborted")
		end
	end
	debug(string.format("contract ended quest=%s success=%s state=%s attempts=%s",
		tostring(questId), tostring(success), tostring(finishState), tostring(runtime.questFieldworkAttempts)))
end

return IAQuestFieldwork
