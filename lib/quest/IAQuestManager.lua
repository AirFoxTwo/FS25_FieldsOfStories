--
-- FS25 - InteractiveNeighbours - Quest Manager
--
-- @Interface: 1.0.0.0
-- @Author: AirFoxTwo
-- @Date: 02.10.2026
-- @Version: 1.0.0.0
-- Central orchestration layer for quest definitions and runtime instances.
-- This manager loads definitions, instantiates runtimes, updates their state,
-- triggers step execution, and delegates save/load to the dedicated savegame module.
-- It does not execute UI, rewards, or persistence logic directly beyond callbacks.

IAQuestManager = {}
IAQuestManager._mt = Class(IAQuestManager)

IAQuestManager.QUEST_HOTSPOT_COLOR = {0.55, 0.1, 0.9, 1}
IAQuestManager.QUEST_HOTSPOT_RADIUS = 45
IAQuestManager.QUEST_WORLD_MARKER_MAX_DISTANCE = 30
-- Ring radius for delivery/pickup steps (the exact drop/pickup spot matters) …
IAQuestManager.QUEST_WORLD_MARKER_RADIUS = 6
-- … and the smaller radius used for every other step.
IAQuestManager.QUEST_WORLD_MARKER_RADIUS_SMALL = 3
-- Quest world rings are drawn every frame; the marker table is pruned only every N frames.
IAQuestManager.QUEST_WORLD_MARKER_PRUNE_INTERVAL_FRAMES = 30
-- R15 D2: a provisioned quest vehicle (loan car / borrowed machine) keeps its own map marker
-- until the player has actually approached it to within this distance; then the marker is gone.
IAQuestManager.QUEST_VEHICLE_MARKER_ARRIVE_DISTANCE_M = 30
-- 3D ring mesh lifecycle (load/reparent/tint/position/release) lives in IAQuestWorldMarker.lua.
IAQuestManager.QUEST_BORROW_CLEANUP_DELAY_SEC = 15
IAQuestManager.QUEST_BORROW_CLEANUP_DISTANCE_M = 40
-- R24 M9 — demo-machine despawn linger. A quest-provided loan machine (quest-level
-- <randomVehicle category="..."/> inherited by a vehicleSource="loan" spawn_vehicle step as
-- step.questRandomVehicleCategory, see IAXMLHelper._parseQuestStep) is the dealer's machine: the
-- player parks it at a farmer's yard and reports it by phone. The run must NOT make it vanish the
-- moment the last step completes (playtest: "tractor should remain for some minutes until it
-- despawns"), so its deferred cleanup uses this many REAL seconds instead of
-- QUEST_BORROW_CLEANUP_DELAY_SEC and ignores the "player drove away" shortcut, so the machine is
-- still standing at the yard when the player turns around. The current two-minute window is long
-- enough to see it, short
-- enough to not litter the map. Only quest loans of such a run linger — a machine borrowed from a
-- character (vehicleSource="character") always returns through the borrow path immediately, and a
-- cancelled/failed run still cleans up at once (see _releaseAllQuestBorrows).
IAQuestManager.QUEST_DEMO_VEHICLE_LINGER_SEC = 120
-- Minimum player distance (metres) before the place-occupancy guard of the current step lets the
-- target place move away from an occupied one. Inside this radius the target never jumps while the
-- player is driving up to it.
IAQuestManager.QUEST_PLACE_OCCUPANCY_GUARD_MIN_PLAYER_DISTANCE_M = 60
-- Wall-clock throttle (seconds) of the occupancy re-check per runtime/step and the number of
-- re-resolves allowed before the guard gives up (fail-soft: a target is never left unresolved).
IAQuestManager.QUEST_PLACE_OCCUPANCY_RECHECK_SEC = 2
IAQuestManager.QUEST_PLACE_OCCUPANCY_MAX_RETRIES = 3
-- Retry delay (wall-clock seconds) between completion-call attempts while the player is busy.
IAQuestManager.QUEST_COMPLETION_CALL_RETRY_DELAY_SEC = 5
-- Delay (wall-clock seconds) after the quest completion before the player "picks up the phone"
-- and calls the giver. The dialling state itself is handled by
-- IANeighbours.startOutgoingQuestCompletionCall / OUTGOING_CALL_CONNECT_DELAY_SEC.
IAQuestManager.QUEST_COMPLETION_CALL_START_DELAY_SEC = 2
-- Default wall-clock settle (seconds) for the completion call when the quest has no
-- <completionCallDelayHours> override (R15: a player-initiated call must not wait one in-game hour).
IAQuestManager.QUEST_COMPLETION_CALL_DEFAULT_DELAY_SEC = 5
-- R15 A2 / R16: real-time cooldown between removing the quest-provided loaner and restoring the
-- giver's hidden own vehicle, so the two never occupy the same parking pose. R16 raised the
-- default to 3 minutes (180 s); a quest may override it with <giverVehicleRestoreCooldownSeconds>.
IAQuestManager.QUEST_GIVER_VEHICLE_RESTORE_COOLDOWN_SEC = 180
-- Minimum XZ clearance to any live vehicle for a giver-vehicle restore pose.
IAQuestManager.QUEST_GIVER_VEHICLE_RESTORE_CLEARANCE_M = 6
-- Daily quest budget: at most one started/completed quest per character and at most four quests
-- in total per in-game day. Deliberately constants, not an IASettings UI option: the settings
-- page exposes the independent inbound fieldwork-call and quest-call caps, and this
-- quest-specific cap should not add UI/translation surface. See IAQuestManager:getQuestDayKey /
-- recordDailyQuestActivity for the counting rules.
IAQuestManager.QUEST_DAILY_PER_CHARACTER = 1
IAQuestManager.QUEST_DAILY_TOTAL = 4
--- Fallback litres a refuel run without an authored <startFuel> is seeded with (playtest: 0.5 l
--- read as a bone-dry tank); it stays below half of the step threshold, so goals keep work to do.
IAQuestManager.QUEST_SEED_FUEL_L = 5

local function asArray(value)
	return IAHelper_toArray(value)
end

local function copyTable(source)
	if source == nil then
		return {}
	end
	local result = {}
	for key, value in pairs(source) do
		result[key] = value
	end
	return result
end

local function getMissionTime()
	if g_currentMission ~= nil and g_currentMission.time ~= nil then
		return g_currentMission.time
	end
	return nil
end

local function getCurrentHour()
	if g_currentMission ~= nil and g_currentMission.environment ~= nil then
		return g_currentMission.environment.currentHour
	end
	return nil
end

local function getWallClockSec()
	if IANeighbours ~= nil then
		return IANeighbours._wallClockSec or 0
	end
	return 0
end

local function resolveQuestDefinitionFiles(owner)
	-- Single source of truth: IAXMLHelper.questDefinitionFiles already lists every bundled quest
	-- XML under data/quests/ (including character20_quests.xml). The caller resolves
	-- relative paths against owner.dir, so no per-branch prefixing is needed here.
	if IAXMLHelper ~= nil and IAXMLHelper.questDefinitionFiles ~= nil then
		return asArray(IAXMLHelper.questDefinitionFiles)
	end
	return { "data/quests/character18_quests.xml" }
end

function IAQuestManager.new(owner)
	local self = setmetatable({}, IAQuestManager._mt)
	self.owner = owner
	if owner ~= nil then
		owner.questManager = self
	end
	self.runtimes = {}
	self.runtimesById = {}
	self.definitions = {}
	self.stateMachine = IAQuestStateMachine and IAQuestStateMachine.new() or nil
	self.stepExecution = IAQuestStepExecution and IAQuestStepExecution.new() or nil
	self.positionResolver = IAQuestPositionResolver and IAQuestPositionResolver.new() or nil
	self.vehicleProvisioning = IAQuestVehicleProvisioning and IAQuestVehicleProvisioning.new() or nil
	self.itemProvisioning = IAQuestItemProvisioning and IAQuestItemProvisioning.new() or nil
	self.worldObjectTransport = IAWorldObjectTransport and IAWorldObjectTransport.new(self) or nil
	self.fieldwork = IAQuestFieldwork and IAQuestFieldwork.new() or nil
	self.meeting = IAQuestMeeting and IAQuestMeeting.new() or nil
	self.ui = (owner ~= nil and owner.questUI) or (IAQuestUI and IAQuestUI.new(owner) or nil)
	self.rewards = (owner ~= nil and owner.questRewards) or (IAQuestRewards and IAQuestRewards.new(owner) or nil)
	self.autoStart = false
	self.hudBars = {}
	self.mapHotspots = {}
	-- R15 D2: independent map hotspots for provisioned quest vehicles (loan/borrowed), keyed per
	-- runtime + provision step so they survive step changes and are torn down on end/abort/reset.
	self.vehicleMapHotspots = {}
	self.worldMarkerPruneCounter = 0
	-- Active quests mirrored as field-independent contracts in the standard mission system (keyed by runtime id).
	self.questMissions = {}
	self.initialized = false
	self._lastContext = {}
	-- Daily quest budget: { dayKey = <key>, total = <n>, byCharacter = { [charId] = n }, quests = { [questId] = true } }.
	-- Starts and completions are counted here (once per quest and day) and restored from IAQuestSavegame.
	self.questDailyActivity = { dayKey = nil, total = 0, byCharacter = {}, quests = {} }
	return self
end

function IAQuestManager:_syncOwnerRuntimes()
	if self.owner ~= nil then
		self.owner.questRuntimes = self.runtimes
		self.owner.questManager = self
		self.owner.questUI = self.owner.questUI or self.ui
		self.owner.questRewards = self.owner.questRewards or self.rewards
	end
	return self.runtimes
end

function IAQuestManager:_getQuestObjective(runtime)
	-- R17: a dismantle quest discovers its map object incrementally (see IAWorldObjectTransport's
	-- async scan). While that runs, the HUD shows a loading objective instead of a stale step name.
	if runtime ~= nil and runtime.status == "active" and self.worldObjectTransport ~= nil
		and type(self.worldObjectTransport.isInitializing) == "function"
		and self.worldObjectTransport:isInitializing(runtime) then
		local step = type(runtime.getCurrentStep) == "function" and runtime:getCurrentStep() or nil
		local stepText = nil
		if step ~= nil and step.name ~= nil and step.name ~= "" then
			stepText = tostring(step.name)
		end
		local loadingText = nil
		if g_i18n ~= nil and type(g_i18n.getText) == "function" then
			loadingText = g_i18n:getText("ia_quest_loading_world_objects")
		end
		loadingText = (loadingText ~= nil and loadingText ~= "") and loadingText or "Loading …"
		return stepText ~= nil and (stepText .. " (" .. loadingText .. ")") or loadingText
	end
	if IAQuestMission ~= nil and type(IAQuestMission.computeObjective) == "function" then
		-- R24 M9: the side notification bar is a ONE-LINE field titled "Quest"
		-- (ia_quest_title). IAQuestMission.computeObjective falls back to the full quest
		-- DESCRIPTION when the run has no current step, and a multi-sentence description renders as
		-- the clipped "Quest: …" the playtest reported on andy_demo_tour's step after the
		-- "wait until the next morning" wait (getCurrentStep() is briefly nil while the state machine
		-- advances the wait step). Keep the last real STEP text instead, and only fall back to the
		-- description when the run never had a step.
		local currentStep = (runtime ~= nil and type(runtime.getCurrentStep) == "function")
			and runtime:getCurrentStep() or nil
		if currentStep ~= nil then
			local objective = IAQuestMission.computeObjective(runtime)
			if objective ~= nil then
				runtime.questLastStepObjective = objective
				return objective
			end
		elseif runtime ~= nil and runtime.questLastStepObjective ~= nil
			and runtime.questLastStepObjective ~= "" then
			return runtime.questLastStepObjective
		end
		local objective = IAQuestMission.computeObjective(runtime)
		if objective ~= nil then
			return objective
		end
		return "Quest active"
	end
	local step = nil
	if runtime ~= nil and type(runtime.getCurrentStep) == "function" then
		step = runtime:getCurrentStep()
	end
	if step ~= nil and step.name ~= nil and step.name ~= "" then
		return tostring(step.name)
	end
	if step ~= nil and step.id ~= nil then
		return tostring(step.id)
	end
	return "Quest active"
end

function IAQuestManager:_getQuestCompletion(runtime)
	if IAQuestMission ~= nil and type(IAQuestMission.computeCompletion) == "function" then
		return IAQuestMission.computeCompletion(runtime)
	end
	if runtime == nil or runtime.definition == nil or runtime.definition.steps == nil then
		return 0
	end
	local total = #runtime.definition.steps
	if total == 0 then
		return 1
	end
	local done = 0
	for _, s in pairs(runtime.stepStates or {}) do
		if s == "completed" then
			done = done + 1
		end
	end
	if done >= total then
		return 1
	end
	return done / total
end

function IAQuestManager:_syncQuestHud(runtime)
	if runtime == nil or g_currentMission == nil or g_currentMission.hud == nil then
		return
	end
	local key = tostring(runtime.id or "quest")
	local bar = self.hudBars[key]
	if runtime.status == "active" then
		local objective = self:_getQuestObjective(runtime)
		if bar ~= nil and bar._questObjective ~= objective then
			if type(g_currentMission.hud.removeSideNotificationProgressBar) == "function" then
				IAsafeCall("IAQuestManager.removeQuestProgressBar",
					g_currentMission.hud.removeSideNotificationProgressBar, g_currentMission.hud, bar)
			end
			self.hudBars[key] = nil
			bar = nil
		end
		if bar == nil and type(g_currentMission.hud.addSideNotificationProgressBar) == "function" then
			local title = (g_i18n ~= nil and g_i18n.getText ~= nil) and g_i18n:getText("ia_quest_title") or "Quest"
			local ok, newBar = IAsafeCall("IAQuestManager.addQuestProgressBar",
				g_currentMission.hud.addSideNotificationProgressBar, g_currentMission.hud, title, objective, 0)
			if ok and newBar ~= nil then
				bar = newBar
				bar._questObjective = objective
				self.hudBars[key] = bar
			end
		end
		if bar ~= nil then
			bar.progress = self:_getQuestCompletion(runtime)
			if type(g_currentMission.hud.markSideNotificationProgressBarForDrawing) == "function" then
				IAsafeCall("IAQuestManager.markQuestProgressBarForDrawing",
					g_currentMission.hud.markSideNotificationProgressBarForDrawing, g_currentMission.hud, bar)
			end
		end
	elseif bar ~= nil then
		self.hudBars[key] = nil
		if type(g_currentMission.hud.removeSideNotificationProgressBar) == "function" then
			IAsafeCall("IAQuestManager.removeQuestProgressBar",
				g_currentMission.hud.removeSideNotificationProgressBar, g_currentMission.hud, bar)
		end
	end
end

--- Mirror each active quest as a field-independent contract in the standard mission system.
--- The contract is registered and accepted the moment the quest becomes active (smalltalk entry or
--- iaStartQuest) and removed once the quest leaves "active". The contract's own top-right progress
--- bar is suppressed by IAQuestMission so the quest side notification bar remains the only one.
function IAQuestManager:_syncQuestMission(runtime)
	if runtime == nil or IAQuestMission == nil then
		return
	end
	local key = tostring(runtime.id or "quest")
	local mission = self.questMissions[key]
	-- A contract the engine finished without success (cancelled from the contracts menu) aborts the
	-- run: the quest must never outlive its contract. IAQuestMission:finish already forwards this
	-- synchronously — this is the safety net for a contract that lost its runtime reference.
	if runtime.status == "active" and mission ~= nil
		and type(IAQuestMission.isLiveMission) == "function" and not IAQuestMission.isLiveMission(mission)
		and type(IAQuestMission.isAbortedContract) == "function" and IAQuestMission.isAbortedContract(mission) then
		self:failQuestFromContract(runtime.id, IAQuestMission.getAbortReason(mission.finishState))
		return
	end
	if runtime.status == "active" then
		-- A contract the engine dropped without finishing (e.g. deleted on load) is re-registered so
		-- an active quest always keeps exactly one live contract entry. Contract aborts are handled
		-- by IAQuestMission:finish, which fails the run instead of landing here.
		if mission ~= nil and type(IAQuestMission.isLiveMission) == "function" and not IAQuestMission.isLiveMission(mission) then
			self.questMissions[key] = nil
			if type(IAQuestMission.releaseForRuntime) == "function" then
				IAsafeCall("IAQuestManager.releaseQuestMission", IAQuestMission.releaseForRuntime, mission)
			end
			mission = nil
		end
		if mission == nil and type(IAQuestMission.createForRuntime) == "function" then
			local ok, created = IAsafeCall("IAQuestManager.createQuestMission",
				IAQuestMission.createForRuntime, runtime)
			if ok and created ~= nil then
				self.questMissions[key] = created
				mission = created
			end
		end
		if mission ~= nil and type(IAQuestMission.syncForRuntime) == "function" then
			IAsafeCall("IAQuestManager.syncQuestMission", IAQuestMission.syncForRuntime, mission, runtime)
		end
	elseif mission ~= nil then
		self.questMissions[key] = nil
		if type(IAQuestMission.releaseForRuntime) == "function" then
			local finishState = type(IAQuestMission.getFinishStateForStatus) == "function"
				and IAQuestMission.getFinishStateForStatus(runtime.status) or nil
			IAsafeCall("IAQuestManager.releaseQuestMission",
				IAQuestMission.releaseForRuntime, mission, finishState)
		end
	end
end

function IAQuestManager:_getQuestUnits(runtime)
	local units = {}
	if runtime == nil then
		return units
	end
	local seen = {}
	local function add(ia)
		if ia ~= nil and not seen[ia] then
			seen[ia] = true
			table.insert(units, ia)
		end
	end
	if runtime.questReservedVehicles ~= nil then
		for _, ia in ipairs(runtime.questReservedVehicles) do
			add(ia)
		end
	end
	add(runtime.questBorrowedVehicle)
	-- R17: every attachment borrowed by an attach_vehicle/detach_vehicle step (multi-item borrows,
	-- e.g. susan_silo_grain_haul truck+trailer, marcus_repair_marathon 2 machines).
	if runtime.questBorrowedVehicles ~= nil then
		for _, ia in ipairs(runtime.questBorrowedVehicles) do
			add(ia)
		end
	end
	return units
end

--- Stable borrow holder key for one quest run. All borrowed units of a run are held under this key,
--- so cancel/fail/reset can release exactly the run's borrows (reference-counted, idempotent).
function IAQuestManager:_questBorrowHolderKey(runtime)
	local id = runtime ~= nil and (runtime.id or (runtime.definition ~= nil and runtime.definition.id)) or nil
	return "quest:" .. tostring(id or "?")
end

function IAQuestManager:_clearQuestReservation(runtime)
	if runtime == nil then
		return
	end
	for _, ia in ipairs(self:_getQuestUnits(runtime)) do
		if ia ~= nil then
			ia.iaQuestReserved = false
		end
	end
end

local function readQuestBorrowAIState(ia)
	local gv = ia ~= nil and ia.vehicle or nil
	if gv == nil then
		return true, false
	end
	if type(gv.getIsAIActive) ~= "function" then
		return false, nil, "getIsAIActive is unavailable"
	end
	local ok, active = IAsafeCall("IAQuestManager.getIsAIActive", gv.getIsAIActive, gv)
	if not ok then
		return false, nil, tostring(active)
	end
	return true, active == true
end

local function logQuestBorrowCleanupFailure(runtime, ia, detail)
	local message = string.format("quest %s cleanup/recovery blocked: %s",
		tostring(runtime ~= nil and runtime.id or "?"), tostring(detail))
	local shouldLog = true
	if runtime ~= nil then
		local now = IANeighbours ~= nil and IANeighbours._wallClockSec or 0
		runtime._questBorrowCleanupRetryAt = now + 1
		runtime.questBorrowCleanupAt = now + 1
		shouldLog = runtime._questBorrowCleanupLastError ~= message
			or now >= (tonumber(runtime._questBorrowCleanupLastErrorAt) or 0) + 30
		if shouldLog then
			runtime._questBorrowCleanupLastError = message
			runtime._questBorrowCleanupLastErrorAt = now
		end
	end
	if shouldLog then
		IAprintDebug("IAQuestManager:_performQuestBorrowCleanup",
			message,
			ia ~= nil and ia.neighbour or nil, ia, nil)
	end
end

function IAQuestManager:_performQuestBorrowCleanup(runtime)
	if runtime == nil then
		return true
	end
	local units = self:_getQuestUnits(runtime)
	local retryReconcile = runtime._questBorrowCleanupNeedsReconcile == true
	-- Do not relinquish bookkeeping or attempt a return while an owned vehicle is still AI-active.
	-- A failed status read is also unsafe: absence of evidence is not proof teleportation is safe.
	for _, ia in ipairs(units) do
		if ia ~= nil and (ia.isBorrowedByPlayer == true or retryReconcile) then
			local okAI, aiActive, aiError = readQuestBorrowAIState(ia)
			if not okAI or aiActive then
				local detail = not okAI and ("cannot verify AI inactive: " .. tostring(aiError))
					or "vehicle remains AI-active"
				logQuestBorrowCleanupFailure(runtime, ia, detail)
				local now = IANeighbours ~= nil and IANeighbours._wallClockSec or 0
				runtime.questBorrowCleanupAt = now + 1
				return false, detail
			end
		end
	end
	-- Release quest-provided engine units (loan spawns) alongside the fleet borrows.
	self:_releaseQuestProvisioning(runtime)
	-- Idempotent: covers the deferred cleanup path for a run that already ended.
	self:_releaseQuestFieldwork(runtime)
	-- R18: borrowed fill-unit equipment (trailer, sprayer, spreader, slurry tank …) must not keep
	-- the quest's load. Emptied here — i.e. at the END of the run — so a quest that asks the player
	-- to load the trailer still starts with whatever the giver left in it, and the player's load
	-- step is long done by the time this runs. Idempotent (an already empty unit is a no-op).
	if IAQuestBorrowReturn ~= nil then
		runtime.questBorrowFillEmptyResult = IAQuestBorrowReturn.emptyBorrowedFillUnits(runtime, "borrow-cleanup")
	end
	local unborrowed = false
	local holderKey = self:_questBorrowHolderKey(runtime)
	for _, ia in ipairs(units) do
		if ia ~= nil then
			ia.iaQuestReserved = false
			if ia.isBorrowedByPlayer == true and ia.vehicle ~= nil then
				-- R17 reference-counted release: the last holder performs the real return (homebase
				-- pose, markers, engine hotspot) through the normal borrow path. Idempotent.
				if IABorrowAccess ~= nil and type(IABorrowAccess.releaseBorrow) == "function" then
					local okRelease, releaseError = IAsafeCall("IAQuestManager.releaseBorrow",
						IABorrowAccess.releaseBorrow,
						ia.vehicle, holderKey)
					if not okRelease then
						logQuestBorrowCleanupFailure(runtime, ia,
							"releaseBorrow failed: " .. tostring(releaseError))
						local now = IANeighbours ~= nil and IANeighbours._wallClockSec or 0
						runtime.questBorrowCleanupAt = now + 1
						return false, tostring(releaseError)
					end
					local okBorrowed, stillBorrowed = IAsafeCall("IAQuestManager.isBorrowedForGameVehicle",
						IABorrowAccess.isBorrowedForGameVehicle, ia.vehicle)
					if not okBorrowed then
						logQuestBorrowCleanupFailure(runtime, ia,
							"cannot verify borrow release: " .. tostring(stillBorrowed))
						local now = IANeighbours ~= nil and IANeighbours._wallClockSec or 0
						runtime.questBorrowCleanupAt = now + 1
						return false, tostring(stillBorrowed)
					elseif stillBorrowed ~= true then
						unborrowed = true
						runtime._questBorrowCleanupNeedsReconcile = true
					end
				elseif IABorrowAccess ~= nil and type(IABorrowAccess.setBorrowedForGameVehicle) == "function" then
					local okRelease, releaseError = IAsafeCall("IAQuestManager.setBorrowedForGameVehicle",
						IABorrowAccess.setBorrowedForGameVehicle, ia.vehicle, false)
					if not okRelease then
						logQuestBorrowCleanupFailure(runtime, ia,
							"setBorrowedForGameVehicle(false) failed: " .. tostring(releaseError))
						local now = IANeighbours ~= nil and IANeighbours._wallClockSec or 0
						runtime.questBorrowCleanupAt = now + 1
						return false, tostring(releaseError)
					end
					unborrowed = true
					runtime._questBorrowCleanupNeedsReconcile = true
				else
					local detail = "borrow release API is unavailable"
					logQuestBorrowCleanupFailure(runtime, ia, detail)
					local now = IANeighbours ~= nil and IANeighbours._wallClockSec or 0
					runtime.questBorrowCleanupAt = now + 1
					return false, detail
				end
			end
		end
	end
	-- Safety net: release anything the run still holds under its holder key even when the unit is
	-- not in the runtime unit list anymore (e.g. a unit that lost its engine wrapper).
	if IABorrowAccess ~= nil and type(IABorrowAccess.releaseBorrowHolder) == "function" then
		local okRelease, releaseError = IAsafeCall("IAQuestManager.releaseBorrowHolder",
			IABorrowAccess.releaseBorrowHolder, holderKey)
		if not okRelease then
			logQuestBorrowCleanupFailure(runtime, nil,
				"releaseBorrowHolder failed: " .. tostring(releaseError))
			local now = IANeighbours ~= nil and IANeighbours._wallClockSec or 0
			runtime.questBorrowCleanupAt = now + 1
			return false, tostring(releaseError)
		end
	end
	-- Returning a borrowed header and its header trailer snaps each to the flat homebase slot
	-- pose, so both end up interpenetrating. Re-run the homebase pass per affected neighbour
	-- (after the whole loop, so no pair member is still borrowed) so IAHomebaseParking's
	-- header-on-trailer pairing pre-pass re-stacks them. The pass derives any live situation
	-- itself and leaves that convoy alone.
	local needsReconcile = unborrowed or retryReconcile
	if needsReconcile then
		runtime._questBorrowCleanupNeedsReconcile = true
	end
	if needsReconcile then
		for _, ia in ipairs(units) do
			if ia ~= nil and ia.activeSituationId ~= nil
				and tostring(ia.activeSituationId) ~= "" then
				local detail = "situation " .. tostring(ia.activeSituationId)
					.. " still owns the vehicle; homebase reconcile deferred"
				logQuestBorrowCleanupFailure(runtime, ia, detail)
				local now = IANeighbours ~= nil and IANeighbours._wallClockSec or 0
				runtime.questBorrowCleanupAt = now + 1
				return false, detail
			end
			local okAI, aiActive, aiError = readQuestBorrowAIState(ia)
			if not okAI or aiActive then
				local detail = not okAI
					and ("cannot verify AI inactive before fleet reconcile: " .. tostring(aiError))
					or "vehicle became AI-active before fleet reconcile"
				logQuestBorrowCleanupFailure(runtime, ia, detail)
				local now = IANeighbours ~= nil and IANeighbours._wallClockSec or 0
				runtime.questBorrowCleanupAt = now + 1
				return false, detail
			end
		end
	end
	-- Borrow returns detach their physical attachments before changing desired
	-- presence. For an explicitly returned header/trailer pair, permit one normal
	-- reconcile pass to restore the pair's homebase poses; all ordinary save-load
	-- reconciliation continues to defer to DynamicMountAttacher.
	local safePairRestore = {}
	local pairFailure = nil
	if needsReconcile and IAEquipmentPresence ~= nil and IAEquipmentPresence.State ~= nil
		and type(IAEquipmentPresence.State.isDynamicMountPairMember) == "function" then
		for _, ia in ipairs(units) do
			local gv = ia ~= nil and ia.vehicle or nil
			local okAI, aiActive, aiError = readQuestBorrowAIState(ia)
			if not okAI or aiActive then
				local detail = not okAI
					and ("cannot verify AI inactive before pair reconcile: " .. tostring(aiError))
					or "vehicle became AI-active before pair reconcile"
				logQuestBorrowCleanupFailure(runtime, ia, detail)
				pairFailure = detail
				break
			end
			local parent = nil
			local isPairMember = IAEquipmentPresence.State.isDynamicMountPairMember(ia)
			local expectsHomebasePose = ia ~= nil and ia.isBorrowedByPlayer ~= true
				and ia.presenceState ~= nil and ia.presenceState.owner == "homebase"
				and ia.presenceState.mode == "visible" and ia.presenceState.pose ~= nil
			if isPairMember and expectsHomebasePose
				and (gv == nil or gv.rootNode == nil or type(gv.getAttacherVehicle) ~= "function") then
				local detail = "cannot verify detached dynamic-mount pair member before homebase reconcile"
				logQuestBorrowCleanupFailure(runtime, ia, detail)
				pairFailure = detail
				break
			end
			if gv ~= nil and type(gv.getAttacherVehicle) == "function" then
				local okParent, value = IAsafeCall("IAQuestManager.getAttacherVehicle",
					gv.getAttacherVehicle, gv)
				if not okParent then
					local detail = "cannot verify detached pair state: " .. tostring(value)
					logQuestBorrowCleanupFailure(runtime, ia, detail)
					pairFailure = detail
					break
				end
				parent = value
			end
			if isPairMember and expectsHomebasePose and parent ~= nil then
				local detail = "dynamic-mount pair member is still attached; safe homebase restore deferred"
				logQuestBorrowCleanupFailure(runtime, ia, detail)
				pairFailure = detail
				break
			end
			if isPairMember and expectsHomebasePose and not aiActive and parent == nil then
				ia._questReturnPhysicsSafe = true
				table.insert(safePairRestore, ia)
			end
		end
		if pairFailure ~= nil then
			for _, ia in ipairs(safePairRestore) do
				ia._questReturnPhysicsSafe = nil
			end
			local now = IANeighbours ~= nil and IANeighbours._wallClockSec or 0
			runtime.questBorrowCleanupAt = now + 1
			return false, pairFailure
		end
	end
	local reconciled = {}
	local reconcileFailed = false
	if needsReconcile then
		for _, ia in ipairs(units) do
			local neighbour = ia ~= nil and ia.neighbour or nil
			if neighbour ~= nil and reconciled[neighbour] == nil then
				reconciled[neighbour] = true
				if IAEquipmentPresence == nil or IAEquipmentPresence.Reconcile == nil
					or type(IAEquipmentPresence.Reconcile.reconcileNeighbourFleet) ~= "function" then
					reconcileFailed = true
					logQuestBorrowCleanupFailure(runtime, ia, "fleet presence reconciler is unavailable")
				else
					local okReconcile, reconcileResult, reconcileError = IAsafeCall(
						"IAQuestManager.reconcileNeighbourFleet",
						IAEquipmentPresence.Reconcile.reconcileNeighbourFleet, neighbour, {})
					if not okReconcile or reconcileResult == false then
						reconcileFailed = true
						logQuestBorrowCleanupFailure(runtime, ia,
							"fleet pair/homebase reconcile failed: "
								.. tostring(okReconcile and reconcileError or reconcileResult))
					end
				end
			end
		end
	end
	for _, ia in ipairs(safePairRestore) do
		ia._questReturnPhysicsSafe = nil
	end
	if reconcileFailed then
		local now = IANeighbours ~= nil and IANeighbours._wallClockSec or 0
		runtime.questBorrowCleanupAt = now + 1
		return false, "fleet pair/homebase reconcile failed"
	end
	for _, ia in ipairs(safePairRestore) do
		local gv = ia ~= nil and ia.vehicle or nil
		local pose = ia ~= nil and ia.presenceState ~= nil and ia.presenceState.pose or nil
		if gv == nil or gv.rootNode == nil or pose == nil then
			local detail = "dynamic-mount pair restore has no live vehicle or desired pose"
			logQuestBorrowCleanupFailure(runtime, ia, detail)
			local now = IANeighbours ~= nil and IANeighbours._wallClockSec or 0
			runtime.questBorrowCleanupAt = now + 1
			return false, detail
		end
		local okPosition, x, y, z = IAsafeCall("IAQuestManager.getBorrowedVehiclePosition",
			getWorldTranslation, gv.rootNode)
		if not okPosition or x == nil or y == nil or z == nil then
			local detail = "could not verify dynamic-mount pair position after reconcile: " .. tostring(x)
			logQuestBorrowCleanupFailure(runtime, ia, detail)
			local now = IANeighbours ~= nil and IANeighbours._wallClockSec or 0
			runtime.questBorrowCleanupAt = now + 1
			return false, detail
		end
		if math.abs(x - (tonumber(pose.x) or x)) > 1
			or math.abs(y - (tonumber(pose.y) or y)) > 1
			or math.abs(z - (tonumber(pose.z) or z)) > 1 then
			local detail = string.format(
				"dynamic-mount pair remains away from desired homebase pose (actual %.1f, %.1f, %.1f; desired %.1f, %.1f, %.1f)",
				x, y, z, tonumber(pose.x) or 0, tonumber(pose.y) or 0, tonumber(pose.z) or 0)
			logQuestBorrowCleanupFailure(runtime, ia, detail)
			local now = IANeighbours ~= nil and IANeighbours._wallClockSec or 0
			runtime.questBorrowCleanupAt = now + 1
			return false, detail
		end
		IAprintDebug("IAQuestManager:_performQuestBorrowCleanup()",
			string.format("quest %s dynamic-mount pair homebase pose verified for %s (actual %.1f, %.1f, %.1f)",
				tostring(runtime.id), tostring(ia.uniqueId), x, y, z),
			ia.neighbour, ia, nil)
	end
	runtime._questBorrowCleanupNeedsReconcile = nil
	runtime._questBorrowCleanupRetryAt = nil
	runtime._questBorrowCleanupLastError = nil
	runtime._questBorrowCleanupLastErrorAt = nil
	runtime.questReservedVehicles = nil
	runtime.questBorrowedVehicle = nil
	runtime.questBorrowedVehicles = nil
	runtime.questBorrowCleanupAt = nil
	-- R24 M9: the demo-machine linger deadline belongs to the deferred cleanup it armed.
	runtime.questDemoVehicleLingerUntil = nil
	runtime.questSavedVehicleIds = nil
	runtime.questBorrowRestored = nil
	return true
end

--- R18: empty every borrowed unit's fill units once per run (idempotent). Records the pre/post
--- fill snapshot on the runtime so a playthrough log (and the test harness) can show that Brian's
--- trailer really left the quest empty instead of carrying the previous load around.
-- @return table result { units, emptied, details }
function IAQuestManager:_emptyQuestBorrowedFillUnits(runtime, reason)
	if runtime == nil or IAQuestBorrowReturn == nil then
		return nil
	end
	if runtime.questBorrowFillEmptyAt ~= nil then
		return runtime.questBorrowFillEmptyResult
	end
	local result = IAQuestBorrowReturn.emptyBorrowedFillUnits(runtime, reason)
	runtime.questBorrowFillEmptyResult = result
	runtime.questBorrowFillEmptyAt = getWallClockSec()
	return result
end

function IAQuestManager:_hasBorrowedUnit(runtime)
	for _, ia in ipairs(self:_getQuestUnits(runtime)) do
		if ia ~= nil and ia.isBorrowedByPlayer == true then
			return true
		end
	end
	return false
end

function IAQuestManager:_firstBorrowedUnit(runtime)
	for _, ia in ipairs(self:_getQuestUnits(runtime)) do
		if ia ~= nil and ia.isBorrowedByPlayer == true then
			return ia
		end
	end
	return nil
end

--- R24 M9: true when this run hands a quest-provided RANDOM demo machine back to the dealer, i.e.
--- the definition carries a quest-level `<randomVehicle category="..."/>` that a
--- `vehicleSource="loan"` spawn_vehicle step picks from (IAXMLHelper inherits the category into
--- `step.questRandomVehicleCategory`). Such a machine belongs to the quest/dealer, never to a
--- character, so it is the only family that may linger after the run (see
--- QUEST_DEMO_VEHICLE_LINGER_SEC). Fail-soft: any missing/odd data simply means "no linger".
--- @param IAQuestRuntime runtime
--- @return boolean
function IAQuestManager:isDemoVehicleLingerRun(runtime)
	local definition = runtime ~= nil and runtime.definition or nil
	if definition == nil or type(definition.steps) ~= "table" then
		return false
	end
	for _, step in ipairs(definition.steps) do
		if step ~= nil and step.type == "spawn_vehicle" and step.vehicleSource ~= nil
			and string.lower(tostring(step.vehicleSource)) == "loan"
			and step.questRandomVehicleCategory ~= nil
			and tostring(step.questRandomVehicleCategory) ~= "" then
			return true
		end
	end
	return false
end

function IAQuestManager:_scheduleQuestBorrowCleanup(runtime)
	if runtime == nil then
		return
	end
	if not self:_hasBorrowedUnit(runtime) and not self:_hasLoanVehicle(runtime) then
		return
	end
	if runtime.questBorrowCleanupAt == nil then
		local now = IANeighbours ~= nil and IANeighbours._wallClockSec or 0
		local delay = IAQuestManager.QUEST_BORROW_CLEANUP_DELAY_SEC
		-- R24 M9: a demo-machine run keeps its quest loan standing at the farmer's yard for a few
		-- minutes instead of the 15 s default. Borrowed character machines are unaffected: they are
		-- returned by the same path but only the loan part of the runtime lingers in the world.
		if self:_hasLoanVehicle(runtime) and self:isDemoVehicleLingerRun(runtime) then
			local linger = tonumber(IAQuestManager.QUEST_DEMO_VEHICLE_LINGER_SEC)
				or IAQuestManager.QUEST_BORROW_CLEANUP_DELAY_SEC
			delay = math.max(delay, linger)
			runtime.questDemoVehicleLingerUntil = now + delay
			IAprintDebug("IAQuestManager:_scheduleQuestBorrowCleanup",
				string.format("quest %s keeps its demo machine for %.0f s before the despawn",
					tostring(runtime.id), delay), nil, nil, nil)
		end
		runtime.questBorrowCleanupAt = now + delay
	end
end

--- True when the runtime still holds a quest-loan vehicle that must be removed on cleanup.
function IAQuestManager:_hasLoanVehicle(runtime)
	return runtime ~= nil and runtime.questLoanVehicleIds ~= nil and #runtime.questLoanVehicleIds > 0
end

--- R17: release every borrowed/reserved unit of a run NOW (cancel / fail / reset).
--- The normal completion path keeps the deferred cleanup (the player may still be sitting in the
--- machine). On cancel/fail/reset the run is over immediately, so the player is ejected from a
--- borrowed cab first and then the SAME cleanup path (_performQuestBorrowCleanup) returns every
--- unit — reference-counted and idempotent, so a repeated call is harmless.
--- @param IAQuestRuntime runtime
--- @param string|nil reason recorded for logs/tests
--- @return number releasedCount, boolean cleanupSucceeded
function IAQuestManager:_releaseAllQuestBorrows(runtime, reason)
	if runtime == nil then
		return 0, true
	end
	local units = self:_getQuestUnits(runtime)
	local released = 0
	local failures = {}
	for _, ia in ipairs(units) do
		local gv = ia ~= nil and ia.vehicle or nil
		if ia ~= nil and ia.isBorrowedByPlayer == true and gv == nil then
			failures[#failures + 1] = "cannot verify or return borrowed vehicle "
				.. tostring(ia.uniqueId) .. ": game vehicle is unavailable"
		end
		if gv ~= nil and ia.isBorrowedByPlayer == true
			and IABorrowAccess ~= nil and type(IABorrowAccess.ejectPlayerFromVehicleTree) == "function" then
			local okEject, ejectError = IAsafeCall("IAQuestManager.ejectPlayerFromVehicle",
				IABorrowAccess.ejectPlayerFromVehicleTree, gv)
			if not okEject then
				failures[#failures + 1] = "player ejection failed for " .. tostring(ia.uniqueId)
					.. ": " .. tostring(ejectError)
			end
		end
		-- An AI-active returned tractor cannot be teleported by the presence
		-- reconciler. Stop only quest-borrowed units (not merely reserved fleet
		-- vehicles), then let the standard homebase return/reconcile path restore
		-- their intended poses. This does not alter the neighbour's availability.
		if gv ~= nil and ia ~= nil and ia.isBorrowedByPlayer == true
			and type(ia.stopAIJob) == "function" then
			local okStop, stopError = IAsafeCall("IAQuestManager.stopBorrowedVehicleAI",
				ia.stopAIJob, ia)
			if not okStop then
				failures[#failures + 1] = "stopAIJob failed for " .. tostring(ia.uniqueId)
					.. ": " .. tostring(stopError)
			end
		end
		if gv ~= nil and ia ~= nil and ia.isBorrowedByPlayer == true then
			local okAI, aiActive, aiError = readQuestBorrowAIState(ia)
			if not okAI then
				failures[#failures + 1] = "cannot verify AI state for " .. tostring(ia.uniqueId)
					.. ": " .. tostring(aiError)
			elseif aiActive then
				failures[#failures + 1] = "AI remains active for " .. tostring(ia.uniqueId)
			end
		end
	end
	if #failures > 0 then
		local detail = table.concat(failures, "; ")
		logQuestBorrowCleanupFailure(runtime, nil, "immediate return aborted: " .. detail)
		return 0, false
	end
	local cleanupSucceeded, cleanupError = self:_performQuestBorrowCleanup(runtime)
	if cleanupSucceeded ~= true then
		IAprintDebug("IAQuestManager:_releaseAllQuestBorrows()",
			string.format("quest %s cleanup/recovery did not complete: %s",
				tostring(runtime.id), tostring(cleanupError or "guarded cleanup failed")), nil, nil, nil)
		return 0, false
	end
	local verifySucceeded = true
	for _, ia in ipairs(units) do
		local gv = ia ~= nil and ia.vehicle or nil
		if gv ~= nil and IABorrowAccess ~= nil and type(IABorrowAccess.isBorrowedForGameVehicle) == "function"
			then
			local okBorrowed, stillBorrowed = IAsafeCall("IAQuestManager.isBorrowedForGameVehicle",
				IABorrowAccess.isBorrowedForGameVehicle, gv)
			if not okBorrowed then
				verifySucceeded = false
				logQuestBorrowCleanupFailure(runtime, ia,
					"could not verify final borrow state for " .. tostring(ia.uniqueId)
						.. ": " .. tostring(stillBorrowed))
			elseif stillBorrowed ~= true then
				released = released + 1
			end
		end
	end
	if not verifySucceeded then
		return 0, false
	end
	IAprintDebug("IAQuestManager:_releaseAllQuestBorrows",
		string.format("quest %s released %d borrowed unit(s) (%s)", tostring(runtime.id), released,
			tostring(reason or "end")), nil, nil, nil)
	return released, true
end

--- R17 orphan-borrow reconciliation. `isBorrowedByPlayer` is persisted in the outbound XML, so a run
--- that was cancelled/failed by an older build (or an aborted game session) leaves its units flagged
--- borrowed forever. Such a stale flag is invisible to the current run's cleanup (the runtime no
--- longer knows the unit) and permanently blocks every later quest that needs the same machine —
--- exactly the "no free fleet vehicle for character 18" defect of marcus_return_machine /
--- marcus_repair_marathon (Marcus's two tractors were persisted as borrowedByPlayer="true").
--- The sweep runs once per session after the savegame restored fleet + quest state and releases only
--- units NOBODY claims: not held by an active quest run, not part of a live contract-borrow session,
--- not a quest loan. Returns the released uniqueIds (for logs/tests).
--- @param string|nil reason
--- @return table released uniqueIds
function IAQuestManager:releaseOrphanBorrows(reason)
	if IABorrowAccess == nil or IANeighbours == nil or IANeighbours.neighbours == nil then
		return {}
	end
	local claimed = {}
	local function claim(ia)
		if ia ~= nil then
			claimed[ia] = true
		end
	end
	-- Active quest runs own their units (reserved, borrowed and provisioned).
	if type(self.getQuestRuntimes) == "function" then
		self:getQuestRuntimes()
	end
	for _, runtime in ipairs(self.runtimes or {}) do
		if runtime ~= nil and runtime.status == "active" then
			for _, ia in ipairs(self:_getQuestUnits(runtime)) do
				claim(ia)
			end
		end
	end
	-- Saved vehicle ids of active runs are still owned by that run even while the fleet wrappers
	-- are being re-linked: never release a unit whose uniqueId a restored run is about to claim.
	local savedClaimedUids = {}
	for _, runtime in ipairs(self.runtimes or {}) do
		if runtime ~= nil and runtime.status == "active" and runtime.questSavedVehicleIds ~= nil then
			for _, uid in ipairs(runtime.questSavedVehicleIds) do
				savedClaimedUids[tostring(uid)] = true
			end
		end
	end
	-- Live contract-borrow sessions own theirs (the contract mission needs the unit back).
	local sessionNeighbours = {}
	if IAMissionBorrow ~= nil and type(IAMissionBorrow.sessions) == "table" then
		for _, session in pairs(IAMissionBorrow.sessions) do
			if session ~= nil then
				for _, ia in pairs(session.borrowedUnits or {}) do
					claim(ia)
				end
				local neighbour = session.neighbour
				if neighbour ~= nil and neighbour.id ~= nil then
					sessionNeighbours[tostring(neighbour.id)] = true
				end
			end
		end
	end
	local released = {}
	for _, neighbour in pairs(IANeighbours.neighbours) do
		if neighbour ~= nil and neighbour.vehicles ~= nil then
			local hasSession = neighbour.id ~= nil and sessionNeighbours[tostring(neighbour.id)] == true
			for _, ia in pairs(neighbour.vehicles) do
				if ia ~= nil and ia.isBorrowedByPlayer == true and claimed[ia] ~= true
					and savedClaimedUids[tostring(ia.uniqueId or "")] ~= true and not hasSession then
					-- Clear the borrow state directly instead of running the full engine return: this
					-- sweep runs during/right after the savegame load, where the production return
					-- (homebase teleport, presence/hotspot re-apply) touches engine objects that are
					-- still initialising. Clearing the wrapper flag + the persisted borrow bookkeeping
					-- and rebuilding the O(1) borrow set frees the unit for quest provisioning, which is
					-- all an orphan needs (the machine is already standing at its own parking place).
					ia.isBorrowedByPlayer = false
					ia.borrowReturnParkingPlaceId = nil
					ia.borrowReturnParkingPlaceSemantic = nil
					ia.borrowPickupPositionX = nil
					ia.borrowPickupPositionY = nil
					ia.borrowPickupPositionZ = nil
					ia.borrowPickupRotation = nil
					ia._cachedReturnPose = nil
					table.insert(released, tostring(ia.uniqueId or "?"))
				end
			end
		end
	end
	if type(IABorrowAccess.rebuildBorrowedIdSet) == "function" then
		IAsafeCall("IAQuestManager.rebuildBorrowedIdSet", IABorrowAccess.rebuildBorrowedIdSet)
	end
	if #released > 0 then
		IAprintDebug("IAQuestManager:releaseOrphanBorrows", string.format("IAQuestManager: released %d orphaned borrow(s) (%s): %s",
			#released, tostring(reason or "load"), table.concat(released, ", ")))
	end
	return released
end

--- Delegate the engine-side provisioning/cleanup to IAQuestVehicleProvisioning (own/character/loan).
function IAQuestManager:_releaseQuestProvisioning(runtime)
	if runtime == nil then
		return
	end
	-- Undo any temporary workshop ownership transfer used to let the repair trigger accept a
	-- borrowed vehicle (granted by the repair_vehicle handler while the vehicle is in the area).
	if IAQuestVehicleCondition ~= nil and type(IAQuestVehicleCondition.releaseWorkshopRepairAccess) == "function" then
		IAQuestVehicleCondition.releaseWorkshopRepairAccess(runtime)
	end
	if self.vehicleProvisioning == nil then
		return
	end
	self.vehicleProvisioning:release(runtime)
end

--- Bind the quest's fieldwork contract (field access + outcome detection) while the run is active.
function IAQuestManager:_syncQuestFieldwork(runtime, context)
	if runtime == nil or self.fieldwork == nil then
		return
	end
	self.fieldwork:sync(runtime, context)
end

--- End the quest's fieldwork contract when the run ends, so the field is free again.
function IAQuestManager:_releaseQuestFieldwork(runtime, finishState)
	if runtime == nil or self.fieldwork == nil then
		return
	end
	self.fieldwork:release(runtime, finishState)
end

--- Bind the quest's meeting/phone runtime (NPC positioning, quest conversation, phone call).
function IAQuestManager:_syncQuestMeeting(runtime, context)
	if runtime == nil or self.meeting == nil then
		return
	end
	self.meeting:sync(runtime, context)
end

--- End the quest's meeting/phone runtime when the run ends, so the NPC returns to normal life.
function IAQuestManager:_releaseQuestMeeting(runtime, finishState)
	if runtime == nil or self.meeting == nil then
		return
	end
	self.meeting:release(runtime, finishState)
end

--- Seed the quest's target vehicle condition once per run so maintenance steps make sense:
--- wash quests start with a dirty vehicle, repair quests with a damaged one and refuel quests with
--- a nearly empty tank. The fuel setter uses the real FillUnit API; the previous
--- `setFillUnitFillLevel` path does not exist in FS25, so refuel quests silently kept a full tank.
--- Idempotent per run (and across save/reload through the persisted questVehicleConditionSeeded
--- flag) and nil-safe: a loan vehicle that is still loading keeps the seeding open for a retry.
function IAQuestManager:_seedQuestVehicleCondition(runtime)
	if runtime == nil or runtime.questVehicleConditionSeeded == true or IAQuestVehicleCondition == nil then
		return
	end
	local def = runtime.definition
	if def == nil or def.steps == nil then
		runtime.questVehicleConditionSeeded = true
		return
	end
	local needDirt, needWear, needFuel = false, false, false
	-- <startFuel> (quest level, litres) is authored independently of the steps: it only states what
	-- the machine comes with, never what the player has to achieve.
	local authoredStartFuel = tonumber(def.startFuel)
	if authoredStartFuel ~= nil then
		needFuel = true
	end
	-- O1: dirtTarget has no separate, never-used default any more. It is read only under
	-- `needDirt`, and `needDirt` is set in exactly one place — the wash_vehicle branch below — which
	-- is also the only place that chooses the target. The former "0.6 default" therefore looked like
	-- a second policy (a run without a wash step is never dirtied at all: `needDirt` stays false and
	-- the seeding loop skips the dirt write entirely), so the only value a wash run ever uses is the
	-- one initialised here (R23 M4: wash missions start at 100 % dirt so the vehicle really needs
	-- washing).
	local dirtTarget, wearThreshold, fuelThreshold = 1.0, 0.05, 1
	-- A <requireFullTank> refuel step has no litre threshold (its goal is the tank itself), so the
	-- seeded level is measured against the capacity instead of the 1 l default.
	local needFullTank = false
	for _, step in ipairs(def.steps) do
		if step ~= nil then
			if step.type == "wash_vehicle" then
				needDirt = true
			elseif step.type == "repair_vehicle" then
				needWear = true
				wearThreshold = math.max(wearThreshold, tonumber(step.maxAmount) or 0.05)
			elseif step.type == "refuel_vehicle" then
				needFuel = true
				if step.requireFullTank == true then
					needFullTank = true
				end
				fuelThreshold = math.max(fuelThreshold, tonumber(step.minAmount) or 1)
			end
		end
	end
	if not (needDirt or needWear or needFuel) then
		runtime.questVehicleConditionSeeded = true
		return
	end

	-- Collect every provisioned unit (single record.vehicle or a loan package's vehicle list).
	local records = {}
	local pending = false
	if runtime.questProvisionedVehicles ~= nil then
		for stepId, record in pairs(runtime.questProvisionedVehicles) do
			if record ~= nil then
				if type(record.vehicles) == "table" and #record.vehicles > 0 then
					for _, vehicle in ipairs(record.vehicles) do
						if vehicle ~= nil then
							table.insert(records, { stepId = stepId, vehicle = vehicle })
						else
							pending = true
						end
					end
				elseif record.vehicle ~= nil then
					table.insert(records, { stepId = stepId, vehicle = record.vehicle })
				else
					pending = true
				end
			end
		end
	end
	-- A provision step that has not produced its record yet (async loan load) must not be skipped:
	-- keep the seeding open so the freshly spawned unit is seeded on a later frame.
	if IAQuestVehicleProvisioning ~= nil and type(IAQuestVehicleProvisioning.isProvisionStep) == "function" then
		for _, step in ipairs(def.steps) do
			if IAQuestVehicleProvisioning.isProvisionStep(step)
				and (runtime.questProvisionedVehicles == nil or runtime.questProvisionedVehicles[step.id] == nil) then
				pending = true
				break
			end
		end
	end
	-- Character-borrowed attachments (attach_vehicle / detach_vehicle / vehicles_near_place) are
	-- reserved separately from spawn_vehicle records. Seed those too, so wash/repair/refuel steps
	-- on implements, sprayers, trailers and headers never complete instantly on a clean machine.
	local function addIaVehicle(ia, stepId)
		if ia ~= nil and ia.vehicle ~= nil then
			table.insert(records, { stepId = stepId or "reserved", vehicle = ia.vehicle })
		elseif ia ~= nil then
			pending = true
		end
	end
	if runtime.questReservedVehicles ~= nil then
		for _, ia in ipairs(runtime.questReservedVehicles) do
			addIaVehicle(ia, "reserved")
		end
	end
	addIaVehicle(runtime.questBorrowedVehicle, "borrowed")
	if #records == 0 then
		return
	end

	local wearTarget = math.min(0.95, math.max(0.4, wearThreshold + 0.25))
	runtime.questSeededVehicleIds = runtime.questSeededVehicleIds or {}
	local seededAny = false
	for _, entry in ipairs(records) do
		local vehicle = entry.vehicle
		local key = tostring(vehicle.uniqueId or vehicle.rootNode or tostring(entry.stepId))
		if runtime.questSeededVehicleIds[key] ~= true then
			local beforeDirt = needDirt and IAQuestVehicleCondition.getDirtAmount(vehicle) or nil
			if needDirt and beforeDirt ~= nil and beforeDirt < dirtTarget then
				IAQuestVehicleCondition.setDirtAmount(vehicle, dirtTarget)
			end
			local beforeWear = needWear and IAQuestVehicleCondition.getDamageAmount(vehicle) or nil
			if needWear and beforeWear ~= nil and beforeWear < wearTarget then
				IAQuestVehicleCondition.setDamageAmount(vehicle, wearTarget)
			end
			local beforeFuel = needFuel and IAQuestVehicleCondition.getFuelAmount(vehicle) or nil
			if needFuel and beforeFuel ~= nil then
				local capacity = IAQuestVehicleCondition.getFuelCapacity(vehicle) or 0
				local target = nil
				if authoredStartFuel ~= nil then
					-- Authored <startFuel>: that level is the truth, even when the machine came with
					-- more fuel (setFuelAmount clamps to the tank capacity).
					target = math.max(0, authoredStartFuel)
				else
					-- Fallback for refuel runs without an authored level: 5 l, but never at or above
					-- half of the step threshold (a "fill it up" step counts against the capacity),
					-- so a step with a small <minAmount> still leaves work to do.
					local stepThreshold = fuelThreshold
					if needFullTank and capacity > 0 then
						stepThreshold = capacity
					end
					target = math.max(0, math.min(IAQuestManager.QUEST_SEED_FUEL_L, stepThreshold * 0.5))
				end
				if authoredStartFuel ~= nil or beforeFuel > target then
					IAQuestVehicleCondition.setFuelAmount(vehicle, target)
				end
			end
			runtime.questSeededVehicleIds[key] = true
			seededAny = true
			IAprintDebug("IAQuestManager:_seedQuestVehicleCondition",
				string.format("seeded step=%s vehicle=%s dirt %s->%s damage %s->%s fuel %s->%s",
					tostring(entry.stepId), tostring(vehicle.uniqueId),
					tostring(beforeDirt), tostring(needDirt and IAQuestVehicleCondition.getDirtAmount(vehicle) or nil),
					tostring(beforeWear), tostring(needWear and IAQuestVehicleCondition.getDamageAmount(vehicle) or nil),
					tostring(beforeFuel), tostring(needFuel and IAQuestVehicleCondition.getFuelAmount(vehicle) or nil)),
				nil, vehicle, nil)
		end
	end
	-- Keep retrying while a provisioned unit is still loading; otherwise the run is seeded.
	if not pending then
		runtime.questVehicleConditionSeeded = true
	end
end

--- Hide the giver's own fleet vehicles of the types listed in <hideCharacterVehicles> for the run
--- (idempotent, called before fresh-activation provisioning and active runtime processing).
--- Homebase-only declarations require a visible vehicle-sized slot assigned to the giver.
--- Uses IANeighbourVehicle:hideVehicle(),
--- which removes the unit from physics and clears its fleet-presence claim. Its separate
--- hiddenVehicle reservation remains an occupancy blocker, including for this quest, so placement
--- selectors cannot reuse the hidden car's slot. Skips borrowed units and units in an active
--- situation (those are legitimately in use). Hidden units are remembered on the runtime so they
--- can be shown again on completion/failure/reset.
function IAQuestManager:_syncQuestVehicleHiding(runtime)
	local def = runtime ~= nil and runtime.definition or nil
	local types = def ~= nil and def.hideCharacterVehicles or nil
	if types == nil or #types == 0 or IANeighbours == nil or IANeighbours.neighbours == nil then
		return
	end
	local function isAtAssignedVehicleHomebase(neighbour, ia)
		if ia == nil or ia.vehicle == nil then
			return false
		end
		local presence = ia.presenceState
		local isVisibleHomebase = presence ~= nil and presence.owner == "homebase" and presence.mode == "visible"
		local isQuestHiddenHomebase = presence ~= nil and presence.mode == "hidden"
			and ia.parkingPlaceSemantic == "homebase"
		if not isVisibleHomebase and not isQuestHiddenHomebase then
			return false
		end
		-- Presence state is authoritative. Some restored fleet wrappers have the slot only on
		-- presenceState; the legacy parkingPlace* mirrors are not guaranteed to be populated.
		local parkingPlaceId = presence.parkingPlaceId or ia.parkingPlaceId
		if parkingPlaceId == nil then
			return false
		end
		local assigned = false
		for _, placeId in ipairs(neighbour.assignedHomebasePlaceIds or {}) do
			if tostring(placeId) == tostring(parkingPlaceId) then
				assigned = true
				break
			end
		end
		if not assigned then
			return false
		end
		for _, place in ipairs(IANeighbours.places or {}) do
			if place ~= nil and tostring(place.id) == tostring(parkingPlaceId) then
				local placeType = place.getSemanticType ~= nil and place:getSemanticType() or place.type
				return IAHelper_lowerString(tostring(placeType or "")) == "character_homebase"
					and IAHelper_lowerString(tostring(place.sizeType or "")) == "vehicle"
					and place.withVehicle == true and place.withAttachment ~= true, parkingPlaceId
			end
		end
		return false, nil
	end
	local characterId = def.character
	runtime.questHiddenCharacterVehicles = runtime.questHiddenCharacterVehicles or {}
	local hidden = runtime.questHiddenCharacterVehicles
	for _, neighbour in pairs(IANeighbours.neighbours) do
		if neighbour ~= nil and not neighbour.isDeleted and characterId ~= nil
			and tostring(neighbour.id) == tostring(characterId) then
			for _, ia in pairs(neighbour.vehicles or {}) do
				if ia ~= nil and ia.vehicle ~= nil and ia.isBorrowedByPlayer ~= true and ia.activeSituationId == nil then
					local presence = ia.presenceState
					local vType = ia.type ~= nil and IAHelper_lowerString(ia.type) or ""
					local wanted = false
					local homebaseParkingPlaceId = nil
					for _, wantedType in ipairs(types) do
						if wantedType ~= nil and IAHelper_lowerString(tostring(wantedType)) == vType then
							wanted = true
							break
						end
					end
					if wanted then
						if def.hideCharacterVehiclesAtHomebaseOnly == true then
							wanted, homebaseParkingPlaceId = isAtAssignedVehicleHomebase(neighbour, ia)
						end
					end
					if wanted then
						local key = tostring(ia.uniqueId or (ia.vehicle.uniqueId ~= nil and ia.vehicle.uniqueId) or vType)
						local reservationOwner = homebaseParkingPlaceId ~= nil
							and ("hiddenVehicle:" .. tostring(runtime.id) .. ":"
								.. tostring(ia.uniqueId or key)) or nil
						if hidden[key] == nil then
							local pose = nil
							if ia.realPositionX ~= nil and ia.realPositionZ ~= nil then
								pose = { x = ia.realPositionX, y = ia.realPositionY or 0, z = ia.realPositionZ, rotation = ia.realRotation or ia.rotation or 0 }
							elseif ia.positionX ~= nil and ia.positionZ ~= nil then
								pose = { x = ia.positionX, y = ia.positionY or 0, z = ia.positionZ, rotation = ia.rotation or 0 }
							end
							hidden[key] = {
								ia = ia,
								uniqueId = ia.uniqueId,
								parkingPlaceId = homebaseParkingPlaceId or ia.parkingPlaceId,
								parkingPlaceSemantic = homebaseParkingPlaceId ~= nil
									and "homebase" or ia.parkingPlaceSemantic,
								reservationOwner = reservationOwner,
								pose = pose,
							}
							if presence == nil or presence.mode ~= "hidden" then
								if type(ia.hideVehicle) == "function" then
									IAsafeCall("IAQuestManager.hideQuestVehicle", ia.hideVehicle, ia)
								end
							end
							IAprintDebug("IAQuestManager:_syncQuestVehicleHiding",
								string.format("quest %s hides giver vehicle type=%s uid=%s", tostring(runtime.id), tostring(vType), tostring(ia.uniqueId)),
								neighbour, ia, nil)
						elseif hidden[key].reservationOwner == nil then
							hidden[key].reservationOwner = reservationOwner
						end
						local entry = hidden[key]
						if homebaseParkingPlaceId ~= nil and entry ~= nil and entry.reservationOwner ~= nil
							and IANeighbours ~= nil and type(IANeighbours.reservePlaceForQuest) == "function" then
							for _, place in ipairs(IANeighbours.places or {}) do
								if place ~= nil and tostring(place.id) == tostring(homebaseParkingPlaceId) then
									IANeighbours:reservePlaceForQuest(place, entry.reservationOwner)
									break
								end
							end
						end
					end
				end
			end
		end
	end
end

--- Find an active quest runtime that currently holds or caches `placeId` as a target.
--- @return string|number|nil active runtime id
function IAQuestManager:_findActiveQuestPlaceClaim(placeId)
	if placeId == nil then
		return nil
	end
	local wantedId = tostring(placeId)
	local runtimes = type(self.getQuestRuntimes) == "function" and self:getQuestRuntimes() or {}
	for _, activeRuntime in pairs(runtimes or {}) do
		if activeRuntime ~= nil and activeRuntime.status == "active" and activeRuntime.id ~= nil then
			local function claimsPlace(places)
				for _, place in pairs(places or {}) do
					if place ~= nil and place.id ~= nil and tostring(place.id) == wantedId then
						return true
					end
				end
				return false
			end
			if claimsPlace(activeRuntime.questReservedPlaces)
				or claimsPlace(activeRuntime.questPlaceCache) then
				return activeRuntime.id
			end
			for _, place in ipairs(IANeighbours ~= nil and IANeighbours.places or {}) do
				if place ~= nil and place.id ~= nil and tostring(place.id) == wantedId then
					local owners = place.iaQuestReservationOwners
					if owners ~= nil and owners[tostring(activeRuntime.id)] == true then
						return activeRuntime.id
					elseif tostring(place.iaQuestReservedBy or "") == tostring(activeRuntime.id) then
						return activeRuntime.id
					end
					break
				end
			end
		end
	end
	return nil
end

local function isVisibleHomebasePresenceEstablished(ia, parkingPlaceId)
	local presence = ia ~= nil and ia.presenceState or nil
	return ia ~= nil and ia.vehicleIsVisible == true
		and presence ~= nil and presence.owner == "homebase" and presence.mode == "visible"
		and (parkingPlaceId == nil or tostring(presence.parkingPlaceId) == tostring(parkingPlaceId))
end

--- Restore every vehicle the run hid (quest end/abort/reset). Wait for active quest target claims,
--- then establish visible homebase presence before releasing the independent hidden-vehicle hold.
function IAQuestManager:_restoreQuestVehicleHiding(runtime)
	if runtime == nil or runtime.questHiddenCharacterVehicles == nil then
		return true
	end
	local remaining = {}
	for key, entry in pairs(runtime.questHiddenCharacterVehicles) do
		local ia = entry ~= nil and entry.ia or nil
		local reservationOwner = entry ~= nil and (entry.reservationOwner
			or (entry.parkingPlaceId ~= nil and ("hiddenVehicle:" .. tostring(runtime.id)
				.. ":" .. tostring(entry.uniqueId or key)) or nil)) or nil
		if entry ~= nil and reservationOwner ~= nil and entry.parkingPlaceId ~= nil
			and IANeighbours ~= nil and type(IANeighbours.reservePlaceForQuest) == "function" then
			entry.reservationOwner = reservationOwner
			for _, place in ipairs(IANeighbours.places or {}) do
				if place ~= nil and tostring(place.id) == tostring(entry.parkingPlaceId) then
					IANeighbours:reservePlaceForQuest(place, reservationOwner)
					break
				end
			end
		end
		local activeClaim = entry ~= nil
			and IAQuestManager._findActiveQuestPlaceClaim(self, entry.parkingPlaceId) or nil
		local restored = false
		local okShow, showResult, showError = false, false, "showVehicle is unavailable"
		local okPresence, presenceResult, presenceError = false, false, "homebase presence setter is unavailable"
		if ia ~= nil and activeClaim == nil then
			if type(ia.showVehicle) == "function" then
				okShow, showResult, showError = IAsafeCall("IAQuestManager.showQuestVehicle",
					ia.showVehicle, ia)
			end
			if okShow and showResult ~= false and IAEquipmentPresence ~= nil and IAEquipmentPresence.State ~= nil
				and type(IAEquipmentPresence.State.setDesiredHomebase) == "function" then
				okPresence, presenceResult, presenceError = IAsafeCall(
					"IAQuestManager.setDesiredHomebasePresence",
					IAEquipmentPresence.State.setDesiredHomebase, ia, entry.pose, entry.parkingPlaceId)
			end
			restored = okShow and showResult ~= false and okPresence and presenceResult ~= false
				and isVisibleHomebasePresenceEstablished(ia, entry.parkingPlaceId)
			if restored and reservationOwner ~= nil and entry.parkingPlaceId ~= nil
				and IANeighbours ~= nil and type(IANeighbours.releasePlaceForQuest) == "function" then
				for _, place in ipairs(IANeighbours.places or {}) do
					if place ~= nil and tostring(place.id) == tostring(entry.parkingPlaceId) then
						IANeighbours:releasePlaceForQuest(place, reservationOwner)
						break
					end
				end
			end
		end
		if not restored then
			remaining[key] = entry
			if activeClaim ~= nil then
				IAprintDebug("IAQuestManager:_restoreQuestVehicleHiding()",
					"waiting to restore hidden vehicle; active quest " .. tostring(activeClaim)
						.. " claims parking place " .. tostring(entry.parkingPlaceId),
					nil, ia, nil)
			elseif ia ~= nil then
				local detail = not okShow and showError or (not okPresence and presenceError)
					or "visible homebase presence was not established"
				IAprintDebug("IAQuestManager:_restoreQuestVehicleHiding()",
					"hidden vehicle restore deferred: " .. tostring(detail), nil, ia, nil)
			end
		end
	end
	runtime.questHiddenCharacterVehicles = next(remaining) ~= nil and remaining or nil
	return runtime.questHiddenCharacterVehicles == nil
end

--- R15 A2: distance (XZ) from a pose to the nearest live game vehicle, or nil when unknowable.
function IAQuestManager:_distanceToNearestLiveVehicleXZ(x, z)
	if x == nil or z == nil or g_currentMission == nil or g_currentMission.vehicleSystem == nil
		or g_currentMission.vehicleSystem.vehicles == nil then
		return nil
	end
	local nearest = nil
	for _, vehicle in pairs(g_currentMission.vehicleSystem.vehicles) do
		if vehicle ~= nil and vehicle.isDeleted ~= true and vehicle.rootNode ~= nil then
			local ok, vx, _, vz = IAsafeCall("IAQuestManager.getVehiclePosition",
				getWorldTranslation, vehicle.rootNode)
			if ok and vx ~= nil and vz ~= nil then
				local dx, dz = vx - x, vz - z
				local dist = math.sqrt(dx * dx + dz * dz)
				if nearest == nil or dist < nearest then
					nearest = dist
				end
			end
		end
	end
	return nearest
end

--- R15 A2: pick a free, non-overlapping restore pose near the original parking pose. The original
--- pose is preferred; when another vehicle stands within the clearance radius, ring offsets are
--- tried until a free spot is found (never onto the loaner or any other live vehicle).
function IAQuestManager:_findFreeGiverRestorePose(basePose)
	if basePose == nil or basePose.x == nil or basePose.z == nil then
		return basePose
	end
	local clearance = IAQuestManager.QUEST_GIVER_VEHICLE_RESTORE_CLEARANCE_M or 6
	local dist = self:_distanceToNearestLiveVehicleXZ(basePose.x, basePose.z)
	if dist == nil or dist >= clearance then
		return basePose
	end
	local rings = { 8, 12, 16, 20 }
	for _, radius in ipairs(rings) do
		for i = 0, 7 do
			local angle = i * (math.pi * 0.25)
			local candidate = {
				x = basePose.x + math.cos(angle) * radius,
				y = basePose.y or 0,
				z = basePose.z + math.sin(angle) * radius,
				rotation = basePose.rotation or 0,
			}
			local d = self:_distanceToNearestLiveVehicleXZ(candidate.x, candidate.z)
			if d == nil or d >= clearance then
				return candidate
			end
		end
	end
	return basePose
end

--- R15 A2 / R16: schedule the restore of the giver's hidden own vehicles on quest end/abort/reset.
--- The quest-provided loaner is removed first; after the cooldown (default 180 s / 3 minutes,
--- per-quest <giverVehicleRestoreCooldownSeconds>), the original cars return at a free pose unless
--- an active quest still claims their homebase target. The hidden-vehicle reservation remains until
--- visible homebase presence is established. Pending entries survive save/reload (uniqueId + pose
--- are persisted, the ia wrapper is re-linked on load).
function IAQuestManager:_beginQuestVehicleRestore(runtime)
	if runtime == nil then
		return
	end
	-- The loaner is removed by the EXISTING deferred borrow cleanup (_scheduleQuestBorrowCleanup,
	-- 15 s wall-clock / distance-based), which normally fires before the 180 s giver-vehicle cooldown.
	-- Its physical footprint is gone before restoration, while the independent hidden-vehicle
	-- reservation continues to block selectors until visible homebase presence is established.

	local hidden = runtime.questHiddenCharacterVehicles
	if hidden == nil then
		-- A completion may have already scheduled the restore (completion → reset); keep it.
		return
	end
	local entries = {}
	for _, entry in pairs(hidden) do
		local ia = entry ~= nil and entry.ia or nil
		local uid = entry ~= nil and entry.uniqueId or nil
		if uid == nil and ia ~= nil then
			uid = ia.uniqueId
			if uid == nil and ia.vehicle ~= nil then
				uid = ia.vehicle.uniqueId
			end
		end
		table.insert(entries, {
			ia = ia,
			uniqueId = uid,
			parkingPlaceId = entry.parkingPlaceId,
			parkingPlaceSemantic = entry.parkingPlaceSemantic,
			reservationOwner = entry.reservationOwner
				or (entry.parkingPlaceId ~= nil and ("hiddenVehicle:" .. tostring(runtime.id)
					.. ":" .. tostring(uid or "?")) or nil),
			pose = entry.pose,
		})
	end
	runtime.questHiddenCharacterVehicles = nil
	local cooldown = IAQuestManager.QUEST_GIVER_VEHICLE_RESTORE_COOLDOWN_SEC
	if runtime.definition ~= nil and tonumber(runtime.definition.giverVehicleRestoreCooldownSeconds) ~= nil then
		cooldown = tonumber(runtime.definition.giverVehicleRestoreCooldownSeconds)
	end
	runtime.questPendingVehicleRestore = {
		restoreAtWallClockSec = getWallClockSec() + cooldown,
		entries = entries,
	}
	IAprintDebug("IAQuestManager:_beginQuestVehicleRestore",
		string.format("quest %s schedules %d giver vehicle restore(s) in %d s", tostring(runtime.id),
			#entries, cooldown), nil, nil, nil)
end

--- R15 A2: re-link saved pending-restore entries to live fleet wrappers after a savegame reload.
function IAQuestManager:_relinkQuestPendingVehicleRestore(runtime)
	if runtime == nil or runtime.questPendingVehicleRestore == nil then
		return
	end
	local remaining = {}
	for _, entry in ipairs(runtime.questPendingVehicleRestore.entries or {}) do
		if entry ~= nil and entry.ia == nil and entry.uniqueId ~= nil
			and IANeighbours ~= nil and type(IANeighbours.getIANeighbourVehicleByUniqueId) == "function" then
			entry.ia = IANeighbours:getIANeighbourVehicleByUniqueId(entry.uniqueId)
		end
		if entry ~= nil and entry.ia == nil then
			table.insert(remaining, entry)
		end
	end
end

--- R15 A2: per-update restore driver for a run that already ended (or was reset). Restores the
--- giver's hidden vehicles after cooldown when the wrapper is available and no active quest owns
--- the parking target; the reservation remains until visible homebase presence is established.
function IAQuestManager:_syncQuestVehicleRestore(runtime)
	if runtime == nil or runtime.questPendingVehicleRestore == nil then
		return
	end
	if runtime.status == "active" then
		-- The run should never be active with a pending restore; if it is (e.g. a reload edge), the
		-- hidden vehicles stay hidden until the run actually ends.
		return
	end
	self:_relinkQuestPendingVehicleRestore(runtime)
	local pending = runtime.questPendingVehicleRestore
	for _, entry in ipairs(pending.entries or {}) do
		local reservationOwner = entry ~= nil and entry.reservationOwner
			or (entry ~= nil and entry.parkingPlaceId ~= nil and ("hiddenVehicle:" .. tostring(runtime.id)
				.. ":" .. tostring(entry.uniqueId or "?")) or nil)
		if entry ~= nil and entry.parkingPlaceId ~= nil and reservationOwner ~= nil
			and IANeighbours ~= nil and type(IANeighbours.reservePlaceForQuest) == "function" then
			for _, place in ipairs(IANeighbours.places or {}) do
				if place ~= nil and tostring(place.id) == tostring(entry.parkingPlaceId) then
					IANeighbours:reservePlaceForQuest(place, reservationOwner)
					break
				end
			end
		end
	end
	local now = getWallClockSec()
	if now < (pending.restoreAtWallClockSec or 0) then
		return
	end
	local remainingEntries = {}
	for _, entry in ipairs(pending.entries or {}) do
		local ia = entry ~= nil and entry.ia or nil
		local reservationOwner = entry ~= nil and entry.reservationOwner
			or (entry ~= nil and entry.parkingPlaceId ~= nil and ("hiddenVehicle:" .. tostring(runtime.id)
				.. ":" .. tostring(entry.uniqueId or "?")) or nil)
		local activeClaim = entry ~= nil
			and IAQuestManager._findActiveQuestPlaceClaim(self, entry.parkingPlaceId) or nil
		if activeClaim ~= nil then
			-- Keep the hidden-vehicle reservation in place until the active quest
			-- releases its target claim; do not respawn the giver car onto that target.
			table.insert(remainingEntries, entry)
			IAprintDebug("IAQuestManager:_syncQuestVehicleRestore()",
				"waiting to restore hidden vehicle; active quest " .. tostring(activeClaim)
					.. " claims parking place " .. tostring(entry.parkingPlaceId),
				nil, ia, nil)
		elseif ia ~= nil then
			local pose = self:_findFreeGiverRestorePose(entry.pose)
			local restored = false
			if pose ~= nil and pose.x ~= nil and pose.z ~= nil and type(ia.showVehicle) == "function" then
				local okShow, showResult = IAsafeCall("IAQuestManager.showQuestVehicle", ia.showVehicle, ia)
				local okPresence, presenceResult = false, false
				if okShow and showResult ~= false and IAEquipmentPresence ~= nil
					and IAEquipmentPresence.State ~= nil
					and type(IAEquipmentPresence.State.setDesiredHomebase) == "function" then
					okPresence, presenceResult = IAsafeCall("IAQuestManager.setDesiredHomebasePresence",
						IAEquipmentPresence.State.setDesiredHomebase, ia, pose, entry.parkingPlaceId)
				end
				restored = okShow and showResult ~= false and okPresence and presenceResult ~= false
					and isVisibleHomebasePresenceEstablished(ia, entry.parkingPlaceId)
			end
			if restored and reservationOwner ~= nil and IANeighbours ~= nil
				and type(IANeighbours.releasePlaceForQuest) == "function" then
				for _, place in ipairs(IANeighbours.places or {}) do
					if place ~= nil and tostring(place.id) == tostring(entry.parkingPlaceId) then
						IANeighbours:releasePlaceForQuest(place, reservationOwner)
						break
					end
				end
			end
			if restored then
				IAprintDebug("IAQuestManager:_syncQuestVehicleRestore",
					string.format("quest %s restored giver vehicle uid=%s after cooldown", tostring(runtime.id),
						tostring(entry.uniqueId)), nil, ia, nil)
			else
				table.insert(remainingEntries, entry)
				IAprintDebug("IAQuestManager:_syncQuestVehicleRestore()",
					"giver vehicle restore deferred; visible homebase presence not established",
					nil, ia, nil)
			end
		elseif reservationOwner ~= nil then
			-- Keep the logical slot held until a savegame-restored fleet wrapper is
			-- available and its visible homebase presence can take over the block.
			table.insert(remainingEntries, entry)
		else
			-- No wrapper and no reservation owner: preserve the entry rather than
			-- silently dropping an incomplete restore.
			table.insert(remainingEntries, entry)
		end
	end
	if #remainingEntries > 0 then
		pending.entries = remainingEntries
		pending.restoreAtWallClockSec = now + 1
	else
		runtime.questPendingVehicleRestore = nil
	end
end

--- R15 B1: collect the silo placeables a bulk quest operates on (source + target). Uses the same
--- production resolver as the step handlers, so a <character> scope and <fillType> filter are
--- honoured exactly like the goto/load/deliver markers.
function IAQuestManager:_collectQuestBulkSilos(runtime, context)
	local out = {}
	if runtime == nil or runtime.definition == nil or type(runtime.definition.steps) ~= "table" then
		return out
	end
	if self.positionResolver == nil then
		return out
	end
	for _, step in ipairs(runtime.definition.steps) do
		if step ~= nil and (step.type == "load_bulk" or step.type == "deliver_bulk")
			and step.position ~= nil and step.position.selector ~= nil then
			local ok, pose = IAsafeCall("IAQuestManager.resolvePosition",
				self.positionResolver.resolve, self.positionResolver, step.position, context)
			if ok and pose ~= nil and pose.silo ~= nil and pose.silo.uniqueId ~= nil then
				out[#out + 1] = pose.silo
			end
		end
	end
	return out
end

--- R16: collect the reward-only unloading stations of a bulk quest (officialUnloading targets).
function IAQuestManager:_collectQuestNoPayoutStations(runtime, context)
	local out = {}
	if runtime == nil or runtime.definition == nil or type(runtime.definition.steps) ~= "table" then
		return out
	end
	if self.positionResolver == nil then
		return out
	end
	for _, step in ipairs(runtime.definition.steps) do
		if step ~= nil and step.type == "deliver_bulk"
			and step.position ~= nil and step.position.selector == "officialUnloading" then
			local ok, pose = IAsafeCall("IAQuestManager.resolvePosition",
				self.positionResolver.resolve, self.positionResolver, step.position, context)
			if ok and pose ~= nil and pose.noPayoutKey ~= nil then
				out[#out + 1] = pose.noPayoutKey
			end
		end
	end
	return out
end

--- R15 B1: grant the player temporary access to the source and target silo of every bulk step for
--- the duration of the quest. R16: also mark official unloading targets reward-only so the player
--- is not paid for tipping there. Idempotent per runtime: each silo/station is marked once and
--- remembered on the runtime so it can be unmarked again on quest end/abort/reset.
function IAQuestManager:_syncQuestSiloAccess(runtime, context)
	if runtime == nil or IABorrowAccess == nil or type(IABorrowAccess.markMissionSilo) ~= "function" then
		return
	end
	runtime.questSiloAccessUniqueIds = runtime.questSiloAccessUniqueIds or {}
	local marked = runtime.questSiloAccessUniqueIds
	for _, silo in ipairs(self:_collectQuestBulkSilos(runtime, context)) do
		local uid = tostring(silo.uniqueId)
		if marked[uid] == nil then
			IABorrowAccess.markMissionSilo(silo.uniqueId)
			marked[uid] = true
			IAprintDebug("IAQuestManager:_syncQuestSiloAccess",
				string.format("quest %s grants temporary silo access uid=%s", tostring(runtime.id), uid),
				nil, nil, nil)
		end
	end
	-- R16 no-payout stations (reward-only official unloading).
	if IABorrowAccess ~= nil and type(IABorrowAccess.markNoPayoutStation) == "function" then
		runtime.questNoPayoutStationKeys = runtime.questNoPayoutStationKeys or {}
		local noPayout = runtime.questNoPayoutStationKeys
		for _, key in ipairs(self:_collectQuestNoPayoutStations(runtime, context)) do
			local k = tostring(key)
			if noPayout[k] == nil then
				IABorrowAccess.markNoPayoutStation(k)
				noPayout[k] = true
				IAprintDebug("IAQuestManager:_syncQuestSiloAccess",
					string.format("quest %s marks official unloading station reward-only key=%s", tostring(runtime.id), k),
					nil, nil, nil)
			end
		end
	end
end

--- R15 B1: revoke every temporary silo access the run held (quest end/abort/reset).
function IAQuestManager:_releaseQuestSiloAccess(runtime)
	if runtime ~= nil and runtime.questSiloAccessUniqueIds ~= nil then
		if IABorrowAccess ~= nil and type(IABorrowAccess.unmarkMissionSilo) == "function" then
			for uid in pairs(runtime.questSiloAccessUniqueIds) do
				IABorrowAccess.unmarkMissionSilo(uid)
			end
		end
		runtime.questSiloAccessUniqueIds = nil
	end
	if runtime ~= nil and runtime.questNoPayoutStationKeys ~= nil then
		if IABorrowAccess ~= nil and type(IABorrowAccess.unmarkNoPayoutStation) == "function" then
			for key in pairs(runtime.questNoPayoutStationKeys) do
				IABorrowAccess.unmarkNoPayoutStation(key)
			end
		end
		runtime.questNoPayoutStationKeys = nil
	end
end

--- R15 B1: re-mark silo access saved with the runtimes after a savegame reload. The in-memory
--- mark table does not survive a reload, so an active bulk run re-marks its silos once the map
--- placeables exist; a finished run has nothing to re-mark (the runtime already released them).
function IAQuestManager:_restoreQuestSiloAccess()
	if IABorrowAccess == nil or type(IABorrowAccess.markMissionSilo) ~= "function" then
		return
	end
	for _, runtime in ipairs(self:getQuestRuntimes()) do
		if runtime ~= nil and runtime.status == "active" and runtime.questSavedSiloAccessUniqueIds ~= nil then
			runtime.questSiloAccessUniqueIds = runtime.questSiloAccessUniqueIds or {}
			for _, uid in ipairs(runtime.questSavedSiloAccessUniqueIds) do
				local key = tostring(uid)
				if runtime.questSiloAccessUniqueIds[key] == nil then
					IABorrowAccess.markMissionSilo(uid)
					runtime.questSiloAccessUniqueIds[key] = true
				end
			end
		end
		runtime.questSavedSiloAccessUniqueIds = nil
	end
end

--- Build the quest-completion conversation (embedded <completion> entries first, then an optional
--- <completionConversation ref="..."/> directory file). Returns an IAConversation or nil.
function IAQuestManager:_getQuestCompletionConversation(runtime)
	if runtime == nil or runtime.definition == nil or IAConversation == nil or type(IAConversation.new) ~= "function" then
		return nil
	end
	local def = runtime.definition
	local conv = IAConversation.new()
	-- Primary source: smalltalk-style per-quest folder
	-- conversations/<charId>/quest/<questId>/complete/conversation.xml.
	-- The completion call is PLAYER-initiated, so the tree normally opens with a PLAYER line
	-- ("task is finished"); nothing here forces/prepends an NPC line - the file plays as-is.
	if def.character ~= nil and def.id ~= nil and type(conv.loadFromDirectory) == "function" then
		local folder = string.format("conversations/%s/quest/%s/complete", tostring(def.character), tostring(def.id))
		local xmlPath = (IANeighbours ~= nil and IANeighbours.dir or "") .. folder .. "/conversation.xml"
		if fileExists == nil or fileExists(xmlPath) then
			if conv:loadFromDirectory(folder, false, nil) then
				return conv
			end
		end
	end
	if type(conv.loadFromEntries) == "function" and def.completionEntries ~= nil and #def.completionEntries > 0 then
		if conv:loadFromEntries(def.completionEntries) then
			return conv
		end
	end
	if def.completionConversationRef ~= nil and type(conv.loadFromDirectory) == "function" then
		local xmlPath = (IANeighbours ~= nil and IANeighbours.dir or "") .. def.completionConversationRef
		if fileExists == nil or fileExists(xmlPath) then
			if conv:loadFromDirectory(def.completionConversationRef, false, nil) then
				return conv
			end
		end
	end
	return nil
end

--- Post-completion OUTGOING phone call with the giver: the PLAYER calls the character to report the
--- finished task (waiting tone while dialling, then the normal phone conversation). Once the quest is
--- completed the run no longer blocks anything, so this is best-effort: the call starts after a short
--- delay, retries while the player is busy, and finishes once the answered conversation closed.
--- Quests without a completion conversation are a no-op.
function IAQuestManager:_syncQuestCompletionConversation(runtime, context)
	if runtime == nil or runtime.status ~= "completed" or runtime.completionConversationDone == true then
		return
	end
	-- R18: the run ended with its in-person debrief (<skipCompletionCall>true</skipCompletionCall>),
	-- so there is no follow-up call. Mark it done so nothing retries.
	if runtime.definition ~= nil and runtime.definition.skipCompletionCall == true then
		runtime.completionConversationDone = true
		return
	end
	local giver = nil
	if IAQuestMission ~= nil and type(IAQuestMission.getNeighbour) == "function" then
		giver = IAQuestMission.getNeighbour(runtime)
	end
	if giver == nil and self.owner ~= nil and self.owner.neighbours ~= nil then
		local characterId = runtime.definition ~= nil and runtime.definition.character or nil
		for _, neighbour in pairs(self.owner.neighbours) do
			if neighbour ~= nil and not neighbour.isDeleted and characterId ~= nil
				and tostring(neighbour.id) == tostring(characterId) then
				giver = neighbour
				break
			end
		end
	end
	if giver == nil then
		runtime.completionConversationDone = true
		return
	end

	local conv = runtime.completionConversation
	if conv == nil then
		conv = self:_getQuestCompletionConversation(runtime)
		if conv == nil then
			runtime.completionConversationDone = true
			return
		end
		runtime.completionConversation = conv
		-- R15 A3: two settle clocks. A quest with an explicit <completionCallDelayHours> override
		-- (quests that end with a world event) keeps the in-game-hour deadline derived from the
		-- persisted finishedAtGameHours; every other quest uses the short wall-clock default (5 s)
		-- so a player-initiated completion call rings almost immediately. The wall-clock deadline is
		-- re-armed from the 2 s minimum when the run is re-synced after a savegame reload (the call
		-- rings once, is never lost and never doubled because completionConversationDone persists).
		local delayHours = runtime.definition ~= nil and tonumber(runtime.definition.completionCallDelayHours) or nil
		if delayHours ~= nil then
			if runtime.completionCallNotBeforeGameHours == nil then
				local finished = runtime.finishedAtGameHours
				if finished == nil then
					finished = self:_currentGameHours()
				end
				runtime.completionCallNotBeforeGameHours = (tonumber(finished) or 0) + tonumber(delayHours)
			end
			runtime.completionCallAtWallClockSec = getWallClockSec() + (IAQuestManager.QUEST_COMPLETION_CALL_START_DELAY_SEC or 2)
		else
			runtime.completionCallNotBeforeGameHours = nil
			local delaySeconds = runtime.definition ~= nil
				and tonumber(runtime.definition.completionCallDelaySeconds)
				or IAQuestManager.QUEST_COMPLETION_CALL_DEFAULT_DELAY_SEC
			if delaySeconds == nil or delaySeconds < (IAQuestManager.QUEST_COMPLETION_CALL_START_DELAY_SEC or 2) then
				delaySeconds = IAQuestManager.QUEST_COMPLETION_CALL_START_DELAY_SEC or 2
			end
			runtime.completionCallAtWallClockSec = getWallClockSec() + delaySeconds
		end
	end

	-- Dialling (waiting tone, not yet answered) for THIS conversation.
	local dialling = IANeighbours ~= nil
		and type(IANeighbours.isOutgoingCallPendingForConversation) == "function"
		and IANeighbours.isOutgoingCallPendingForConversation(conv) or false
	local active = IANeighbours ~= nil and IANeighbours.activeStandalonePhoneConversation == conv or false
	if active then
		runtime.completionConversationAnswered = true
	end
	if runtime.completionConversationAnswered == true and not active and not dialling then
		runtime.completionConversationDone = true
		runtime.completionConversation = nil
		return
	end

	if not dialling and not active
		and IANeighbours ~= nil
		and type(IANeighbours.startOutgoingQuestCompletionCall) == "function" then
		local now = getWallClockSec()
		local gameDelayElapsed = true
		if runtime.completionCallNotBeforeGameHours ~= nil then
			local nowGameHours = self:_currentGameHours()
			gameDelayElapsed = nowGameHours == nil or nowGameHours >= runtime.completionCallNotBeforeGameHours
		end
		if gameDelayElapsed
			and now >= (runtime.completionCallAtWallClockSec or 0)
			and now >= (runtime.completionLastCallAttemptAtWallClockSec or 0) + IAQuestManager.QUEST_COMPLETION_CALL_RETRY_DELAY_SEC then
			runtime.completionLastCallAttemptAtWallClockSec = now
			local ok = IANeighbours.startOutgoingQuestCompletionCall(giver, conv)
			if ok then
				IAprintDebug("IAQuestManager", string.format("quest completion outgoing call started: player -> %s (%s)", tostring(giver.name), tostring(runtime.id)), giver, nil, nil)
			end
		end
	end
end

--- Spawn the current spawn_item step's items (idempotent per step; async).
function IAQuestManager:_provisionCurrentQuestItems(runtime, context)
	if runtime == nil or self.itemProvisioning == nil or IAQuestItemProvisioning == nil then
		return
	end
	if type(IAQuestItemProvisioning.isItemSpawnStep) ~= "function" then
		return
	end
	local step = runtime:getCurrentStep()
	if step == nil or (not IAQuestItemProvisioning.isItemSpawnStep(step)
		and not IAQuestItemProvisioning.isPlaceableSpawnStep(step)) then
		return
	end
	local provisionContext = copyTable(context)
	provisionContext.questRuntime = runtime
	provisionContext.questStepId = step.id
	self.itemProvisioning:provision(runtime, step, provisionContext)
end

--- Provision every spawn_item/spawn_placeable step of the run up front (quest start), so the
--- goods are already lying at their pickup spot before the player arrives — the same behaviour
--- the vehicle provisioning already has. Idempotent per step; async spawns resolve on their own.
function IAQuestManager:_provisionAllQuestItems(runtime, context)
	if runtime == nil or self.itemProvisioning == nil or IAQuestItemProvisioning == nil then
		return
	end
	if type(IAQuestItemProvisioning.isItemSpawnStep) ~= "function"
		or runtime.definition == nil or type(runtime.definition.steps) ~= "table" then
		return
	end
	local provisionContext = copyTable(context)
	provisionContext.questRuntime = runtime
	for _, step in ipairs(runtime.definition.steps) do
		if IAQuestItemProvisioning.isItemSpawnStep(step) or IAQuestItemProvisioning.isPlaceableSpawnStep(step) then
			provisionContext.questStepId = step.id
			self.itemProvisioning:provision(runtime, step, provisionContext)
		end
	end
end

--- Delete the items this run spawned (delivered/sold on completion, cleaned up otherwise).
function IAQuestManager:_releaseQuestItems(runtime, finishState)
	if runtime == nil then
		return
	end
	if self.itemProvisioning ~= nil then
		self.itemProvisioning:release(runtime, finishState)
	end
	if self.worldObjectTransport ~= nil then
		self.worldObjectTransport:release(runtime, finishState)
	end
end

--- True when the quest's fieldwork step is fulfilled (this run or restored from the savegame).
-- @return boolean
function IAQuestManager:_isQuestFieldworkComplete(runtime)
	if runtime == nil or IAQuestFieldwork == nil or type(IAQuestFieldwork.isSatisfied) ~= "function" then
		return runtime ~= nil and runtime.questFieldworkDone == true
	end
	return IAQuestFieldwork.isSatisfied(runtime)
end

--- Provision every provisionable vehicle step of the run up front (quest start), so a loan
--- package is already in the shop spawn area before the player reaches the step. Idempotent.
function IAQuestManager:_provisionAllQuestVehicles(runtime, context)
	if runtime == nil or self.vehicleProvisioning == nil or IAQuestVehicleProvisioning == nil then
		return
	end
	if type(IAQuestVehicleProvisioning.isProvisionStep) ~= "function"
		or runtime.definition == nil or type(runtime.definition.steps) ~= "table" then
		return
	end
	local provisionContext = copyTable(context)
	provisionContext.questRuntime = runtime
	for _, step in ipairs(runtime.definition.steps) do
		if IAQuestVehicleProvisioning.isProvisionStep(step) then
			provisionContext.questStepId = step.id
			self.vehicleProvisioning:provision(runtime, step, provisionContext)
			-- R18: seed the condition (dirt/damage/fuel) in the SAME frame the unit appears. The
			-- per-frame seeding below then only retries for units that were still loading, so a
			-- refuel/repair step can never be observed (or reached by a fast player) with a
			-- pristine, full tank in the frame the provision record is created.
			self:_seedQuestVehicleCondition(runtime)
		end
	end
end

--- Collect vehicle selectors from all steps that need a neighbour fleet unit.
function IAQuestManager:_collectQuestVehicleSelectors(runtime)
	local selectors = {}
	if runtime == nil or runtime.definition == nil or runtime.definition.steps == nil then
		return selectors
	end
	for _, step in ipairs(runtime.definition.steps) do
		if step ~= nil then
			local character = step.character
			local vehicleType = step.vehicleType
			local attachmentCategory = step.attachmentCategory or step.category
			local isVehicleStep = step.type == "attach_vehicle" or step.type == "detach_vehicle"
			if isVehicleStep and (character ~= nil or vehicleType ~= nil or attachmentCategory ~= nil) then
				table.insert(selectors, { character = character, vehicleType = vehicleType, attachmentCategory = attachmentCategory })
			end
			-- A spawn_vehicle step with the "character" source borrows a fleet unit, so its
			-- availability must gate the quest like the other fleet selectors.
			if step.type == "spawn_vehicle" and step.vehicleSource ~= nil
				and string.lower(tostring(step.vehicleSource)) == "character"
				and (character ~= nil or vehicleType ~= nil or attachmentCategory ~= nil) then
				table.insert(selectors, { character = character, vehicleType = vehicleType, attachmentCategory = attachmentCategory })
			end
			if step.position ~= nil and step.position.selector == "neighbourVehicle" then
				table.insert(selectors, {
					character = step.position.character or character,
					vehicleType = step.position.vehicleType or vehicleType,
					attachmentCategory = step.position.attachmentCategory or attachmentCategory,
				})
			end
			if step.type == "vehicles_near_place" and step.vehicles ~= nil then
				for _, vsel in ipairs(step.vehicles) do
					table.insert(selectors, {
						character = (vsel.character ~= nil and vsel.character) or character,
						vehicleType = vsel.vehicleType or vsel.type,
						attachmentCategory = vsel.attachmentCategory or vsel.category,
					})
				end
			end
		end
	end
	return selectors
end

--- Reserve the quest's fleet vehicles at quest start (flag only, no borrow yet) so the
--- situation/fieldwork system skips them. The actual borrow happens at the attach step.
--- True when a fleet unit is currently part of a live IAMissionBorrow session (leave it to the mission).
local function isUnitBorrowedByMission(ia)
	if ia == nil or IAMissionBorrow == nil or IAMissionBorrow.sessions == nil then
		return false
	end
	for _, session in pairs(IAMissionBorrow.sessions) do
		if session ~= nil and session.borrowedUnits ~= nil then
			for _, unit in ipairs(session.borrowedUnits) do
				if unit == ia then
					return true
				end
			end
		end
	end
	return false
end

--- Resolve a fleet unit for one quest selector. Prefers a free unit; after a savegame reload the
-- quest's own units are already borrowed (and skipped by the free lookup), so fall back to
-- re-adopting a borrowed unit that no other quest and no live mission borrow holds. A unit that is
-- still owned by an active situation is never re-adopted (it is the neighbour's, not ours).
local function findQuestSelectorVehicle(sel)
	local _, ia = IAQuestPositionResolver.findNeighbourVehicle(sel.character, sel.vehicleType, sel.attachmentCategory, true)
	if ia ~= nil then
		return ia
	end
	local _, borrowed = IAQuestPositionResolver.findNeighbourVehicle(sel.character, sel.vehicleType, sel.attachmentCategory, false)
	if borrowed ~= nil and borrowed.isBorrowedByPlayer == true
		and borrowed.iaQuestReserved ~= true
		and borrowed.activeSituationId == nil
		and not isUnitBorrowedByMission(borrowed) then
		return borrowed
	end
	return nil
end

--- True when the runtime already holds a unit matching the selector. Used to keep a restored run on
-- exactly the units it held at save time instead of reserving a second, free unit of the same
-- giver/type.
local function findHeldSelectorVehicle(runtime, reserved, sel)
	if reserved == nil then
		return nil
	end
	local hasFilter = sel.character ~= nil or sel.vehicleType ~= nil or sel.attachmentCategory ~= nil
	if not hasFilter then
		return nil
	end
	local function matches(ia)
		if ia == nil then
			return false
		end
		if IAQuestBorrowReturn ~= nil and type(IAQuestBorrowReturn.unitMatchesCharacter) == "function" then
			if not IAQuestBorrowReturn.unitMatchesCharacter(ia, sel.character) then
				return false
			end
		end
		if IAQuestBorrowReturn ~= nil and type(IAQuestBorrowReturn.matchesSelector) == "function" then
			if not IAQuestBorrowReturn.matchesSelector(ia, sel.vehicleType, sel.attachmentCategory) then
				return false
			end
		end
		return true
	end
	for _, ia in ipairs(reserved) do
		if matches(ia) then
			return ia
		end
	end
	if runtime ~= nil and runtime.questProvisionedVehicles ~= nil then
		for _, record in pairs(runtime.questProvisionedVehicles) do
			if record ~= nil and matches(record.iaVehicle) then
				return record.iaVehicle
			end
		end
	end
	return nil
end

function IAQuestManager:_reserveQuestVehicles(runtime)
	if runtime == nil or IAQuestPositionResolver == nil or type(IAQuestPositionResolver.findNeighbourVehicle) ~= "function" then
		return
	end
	-- A restored run owns exactly the units listed in its saved vehicle ids. Wait until
	-- _relinkSavedQuestVehicles has re-linked all of them before reserving anything, otherwise the
	-- first free same-type unit gets reserved alongside the saved one and provisioning borrows a
	-- second machine after a reload.
	if runtime.questSavedVehicleIds ~= nil then
		return
	end
	local reserved = runtime.questReservedVehicles or {}
	runtime.questReservedVehicles = reserved
	for _, sel in ipairs(self:_collectQuestVehicleSelectors(runtime)) do
		local ia = findHeldSelectorVehicle(runtime, reserved, sel)
		if ia == nil then
			ia = findQuestSelectorVehicle(sel)
		end
		if ia ~= nil then
			local already = false
			for _, r in ipairs(reserved) do
				if r == ia then
					already = true
					break
				end
			end
			if not already then
				ia.iaQuestReserved = true
				table.insert(reserved, ia)
			end
		end
	end
end

function IAQuestManager:_getVehicleWorldXZ(ia)
	if ia == nil then
		return nil, nil
	end
	local gv = ia.vehicle
	if gv ~= nil and gv.rootNode ~= nil then
		local ok, x, _, z = IAsafeCall("IAQuestManager.getVehiclePosition", getWorldTranslation, gv.rootNode)
		if ok and x ~= nil then
			return x, z
		end
	end
	if ia.positionX ~= nil then
		return ia.positionX, ia.positionZ
	end
	return nil, nil
end

function IAQuestManager:_isPlayerFarFromVehicle(ia, distanceM)
	local vx, vz = self:_getVehicleWorldXZ(ia)
	if vx == nil then
		return true
	end
	local px, pz = nil, nil
	if g_localPlayer ~= nil and type(g_localPlayer.getPosition) == "function" then
		local ok, x, _, z = IAsafeCall("IAQuestManager.getPlayerPosition", g_localPlayer.getPosition, g_localPlayer)
		if ok and x ~= nil then
			px, pz = x, z
		end
	end
	if px == nil then
		return true
	end
	local dx = px - vx
	local dz = pz - vz
	return math.sqrt(dx * dx + dz * dz) >= distanceM
end

--- True while any conversation/dialog is on screen (standalone phone call, incoming ring
--- dialog, quest meeting / situation subtitle dialog). Deferred borrow cleanup must wait,
--- because deleting a borrowed/loan machine mid-dialog can eject the seated player and remove
--- the mouse cursor from the open dialog.
local function isConversationOrDialogOpen()
	if IANeighbours ~= nil then
		if IANeighbours.activeStandalonePhoneConversation ~= nil then
			return true
		end
		if IANeighbours.incomingPhoneRingDialogOpen == true then
			return true
		end
		-- Quest meeting / situation conversations keep the player busy as well. The shared
		-- accessor reports phone ring/phone talk plus any neighbour situation conversation
		-- whose subtitle dialog is open; guard against it being unavailable in older saves.
		if type(IANeighbours.isPlayerInAnyConversation) == "function" then
			local ok, engaged = IAsafeCall("IAQuestManager.isPlayerInConversation",
				IANeighbours.isPlayerInAnyConversation, IANeighbours)
			if ok and engaged == true then
				return true
			end
		end
	end
	return false
end

function IAQuestManager:_updateDeferredBorrowCleanup(runtime)
	if runtime == nil or runtime.questBorrowCleanupAt == nil then
		return
	end
	local now = IANeighbours ~= nil and IANeighbours._wallClockSec or 0
	local retryAt = tonumber(runtime._questBorrowCleanupRetryAt)
	if retryAt ~= nil and now < retryAt then
		return
	end
	runtime._questBorrowCleanupRetryAt = nil
	local checkIa = self:_firstBorrowedUnit(runtime)
	if checkIa == nil and IAQuestVehicleProvisioning ~= nil and type(IAQuestVehicleProvisioning.getFirstLoanVehicle) == "function" then
		local loanVehicle = IAQuestVehicleProvisioning.getFirstLoanVehicle(runtime)
		if loanVehicle ~= nil then
			checkIa = { vehicle = loanVehicle }
		end
	end
	if checkIa == nil then
		self:_performQuestBorrowCleanup(runtime)
		return
	end
	if isConversationOrDialogOpen() then
		return
	end
	-- R24 M9: a lingering demo machine must not be removed just because the player drove off — the
	-- whole point is that it is still standing at the farmer's yard when the run is over. The
	-- deadline alone ends the linger.
	local lingerUntil = tonumber(runtime.questDemoVehicleLingerUntil)
	local far = false
	if lingerUntil == nil then
		far = self:_isPlayerFarFromVehicle(checkIa, IAQuestManager.QUEST_BORROW_CLEANUP_DISTANCE_M)
	end
	if now >= runtime.questBorrowCleanupAt or far then
		self:_performQuestBorrowCleanup(runtime)
	end
end

--- R15 A1 / R17: the separate "Leihwagen"/"Loan car" map label was playtested as unnecessary
--- noise. The current-step marker already names the machine, so the extra marker now uses the
--- default quest look (no distinctive label). The label hook is kept so quests/older saves still
--- resolve, but it returns nil on purpose.
function IAQuestManager:_loanVehicleMapLabel(runtime, step)
	return nil
end

function IAQuestManager:getQuestStepTargetPose(runtime, step, context)
	if step == nil then
		return nil
	end
	if context ~= nil then
		context.questRuntime = runtime
		context.questStepId = step.id
	end
	if runtime ~= nil and step.type == "wait" and step.id ~= nil
		and IAQuestPositionResolver ~= nil
		and type(IAQuestPositionResolver.hasMatchingMeetingAfterWait) == "function"
		and IAQuestPositionResolver.hasMatchingMeetingAfterWait(runtime, step)
		and runtime.questStepPositions ~= nil
		and runtime.questStepPositions[tostring(step.id)] ~= nil then
		return runtime.questStepPositions[tostring(step.id)]
	end
	if runtime ~= nil and step.type == "meet_character"
		and IAQuestPositionResolver ~= nil
		and type(IAQuestPositionResolver.getPreviousMatchingWaitStep) == "function" then
		local waitStep = IAQuestPositionResolver.getPreviousMatchingWaitStep(runtime, step)
		if waitStep ~= nil then
			runtime.questStepPositions = runtime.questStepPositions or {}
			local waitKey = tostring(waitStep.id)
			local waitPose = runtime.questStepPositions[waitKey]
			if waitPose == nil and waitStep.position ~= nil
				and self.positionResolver ~= nil and type(self.positionResolver.resolve) == "function" then
				local waitContext = copyTable(context)
				waitContext.questRuntime = runtime
				waitContext.questStepId = waitStep.id
				local ok, resolved = IAsafeCall("IAQuestManager.resolvePosition",
					self.positionResolver.resolve, self.positionResolver, waitStep.position, waitContext)
				if ok and resolved ~= nil then
					waitPose = resolved
					runtime.questStepPositions[waitKey] = resolved
				end
			end
			if waitPose ~= nil then
				return waitPose
			end
		end
	end
	-- R18 unified borrow return. Both rules must run BEFORE the generic selector resolution,
	-- because a `character_homebase` placeType is resolved by picking a RANDOM free slot of the
	-- giver's yard (IAQuestPositionResolver.resolvePlaceType) — that is exactly how
	-- interval_silo_supply's "get the tractor" marker ended up on an empty parking spot while
	-- Brian's tractor stood somewhere else.
	if IAQuestBorrowReturn ~= nil and runtime ~= nil then
		if IAQuestBorrowReturn.isReturnStep(step) then
			-- park_vehicle / detach_vehicle at the yard: the unit's OWN original slot
			-- (borrowReturnParkingPlaceId), so the quest can only complete with every borrowed
			-- item back where it stood before the borrow.
			local unit = IAQuestBorrowReturn.returnStepTarget(runtime, step)
			local pose = unit ~= nil and IAQuestBorrowReturn.getReturnPose(unit) or nil
			if pose ~= nil then
				pose.mapLabel = IAQuestManager:_loanVehicleMapLabel(runtime, step)
				return pose
			end
		end
		if step.type == "goto" and runtime.definition ~= nil then
			local index = IAQuestBorrowReturn.stepIndex(runtime.definition, step)
			local nextStep = IAQuestBorrowReturn.nextBlockingStep(runtime.definition, index)
			if nextStep ~= nil and IAQuestBorrowReturn.isReturnStep(nextStep) then
				-- "bring it all back": guide the player to the machine they still have to park.
				local unit = IAQuestBorrowReturn.returnGotoTarget(runtime, step)
				local pose = unit ~= nil and IAQuestBorrowReturn.getReturnPose(unit) or nil
				if pose ~= nil then
					pose.mapLabel = IAQuestManager:_loanVehicleMapLabel(runtime, step)
					return pose
				end
			end
			-- "go get it": a goto directly before a borrow step points at the unit that is really
			-- handed over, never at a free/empty place of the yard.
			if nextStep ~= nil and IAQuestBorrowReturn.isBorrowCollectStep(nextStep) then
				local authoredSelector = step.position ~= nil and step.position.selector or nil
				if authoredSelector ~= "neighbourVehicle" then
					IAQuestBorrowReturn.verifyCollectPose(runtime, step, context)
				end
				local pose = nil
				-- Resolve exactly like the collect step itself (handles placement=field and the
				-- provisioned record), fall back to the unit's live pose.
				if nextStep.position ~= nil and nextStep.position.selector == "neighbourVehicle"
					and self.positionResolver ~= nil then
					local collectContext = copyTable(context)
					collectContext.questRuntime = runtime
					collectContext.questStepId = nextStep.id
					local ok, resolved = IAsafeCall("IAQuestManager.resolvePosition",
						self.positionResolver.resolve, self.positionResolver, nextStep.position, collectContext)
					if ok and resolved ~= nil then
						pose = resolved
					end
				end
				if pose == nil then
					local unit = IAQuestBorrowReturn.collectTarget(runtime, nextStep)
					pose = unit ~= nil and IAQuestBorrowReturn.getUnitWorldPose(unit) or nil
				end
				if pose ~= nil then
					pose.mapLabel = nil
					return pose
				end
			end
		end
	end
	-- R15 A1: a spawn_vehicle step targets the provisioned unit's LIVE position (the loan car
	-- follows the marker as the player moves it). Falls back to the unit this run already reserved
	-- for the step (R17: marker == the machine that will really be handed over) and only then to
	-- the step's <position> while the unit is still loading.
	if step.type == "spawn_vehicle" and runtime ~= nil then
		local record = runtime.questProvisionedVehicles ~= nil and runtime.questProvisionedVehicles[step.id] or nil
		local vehicle = record ~= nil and record.vehicle or nil
		if vehicle == nil and record ~= nil and record.iaVehicle ~= nil then
			vehicle = record.iaVehicle.vehicle
		end
		if vehicle == nil and runtime.questReservedVehicles ~= nil then
			for _, reserved in ipairs(runtime.questReservedVehicles) do
				if reserved ~= nil and reserved.vehicle ~= nil then
					local wantType = step.vehicleType
					local reservedType = reserved.type
					if wantType == nil or (reservedType ~= nil
						and string.find(string.lower(tostring(reservedType)), string.lower(tostring(wantType)), 1, true) == 1) then
						vehicle = reserved.vehicle
						break
					end
				end
			end
		end
		if vehicle ~= nil and vehicle.rootNode ~= nil then
			local ok, vx, vy, vz = IAsafeCall("IAQuestManager.getVehiclePosition",
				getWorldTranslation, vehicle.rootNode)
			if ok and vx ~= nil and vz ~= nil then
				return {
					x = vx,
					y = vy or 0,
					z = vz,
					rotationY = 0,
					mapLabel = IAQuestManager:_loanVehicleMapLabel(runtime, step),
				}
			end
		end
	end
	-- R17: an attach_vehicle / detach_vehicle step points at the REAL fleet unit of its selector
	-- (the actual trailer/sprayer/implant), not at a generic place. The playtest reported the
	-- "get the trailer" target being elsewhere; this makes the marker follow the live machine.
	if (step.type == "attach_vehicle" or step.type == "detach_vehicle") and self.positionResolver ~= nil
		and (step.position == nil or step.position.selector == nil)
		and IAQuestPositionResolver ~= nil and type(IAQuestPositionResolver.findNeighbourVehicle) == "function" then
		local character = step.character or (runtime ~= nil and runtime.definition ~= nil and runtime.definition.character) or nil
		local category = step.attachmentCategory or step.category
		if character ~= nil and (step.vehicleType ~= nil or category ~= nil) then
			-- R18: the run's own borrowed unit wins (it is the trailer/sprayer/plough this quest
			-- handles), then the deterministic free/any fleet lookup.
			local ia = IAQuestBorrowReturn ~= nil and IAQuestBorrowReturn.collectTarget(runtime, step) or nil
			if ia == nil then
				local _, free = IAQuestPositionResolver.findNeighbourVehicle(character, step.vehicleType, category, true)
				ia = free
			end
			if ia == nil then
				local _, any = IAQuestPositionResolver.findNeighbourVehicle(character, step.vehicleType, category, false)
				ia = any
			end
			if ia ~= nil and ia.vehicle ~= nil and ia.vehicle.rootNode ~= nil then
				local ok, vx, vy, vz = IAsafeCall("IAQuestManager.getVehiclePosition",
					getWorldTranslation, ia.vehicle.rootNode)
				if ok and vx ~= nil and vz ~= nil then
					return { x = vx, y = vy or 0, z = vz, rotationY = 0 }
				end
			end
		end
	end
	-- dismantle_world_object targets the static map object itself (pinned by the quest), not a
	-- <position> or a spawned item: point the map hotspot / 3D marker at the resolved object.
	if step.type == "dismantle_world_object" and self.worldObjectTransport ~= nil then
		local object = self.worldObjectTransport:findObjectNode(runtime, step)
		if object ~= nil and object.x ~= nil and object.z ~= nil then
			return { x = object.x, y = object.y or 0, z = object.z, rotationY = object.rotationY or 0 }
		end
	end
	-- The XML parser always builds a position table, even for steps without a <position> element
	-- (selector stays nil). pickup_item / deliver_item are such steps: they target the spawned items
	-- or the <deliveryPoint>, so ask the item runtime where the player has to go.
	local hasOwnPosition = step.position ~= nil and step.position.selector ~= nil
	if not hasOwnPosition then
		if self.itemProvisioning ~= nil and type(self.itemProvisioning.getStepTargetPose) == "function" then
			local itemPose = self.itemProvisioning:getStepTargetPose(runtime, step, context)
			if itemPose ~= nil then
				return itemPose
			end
		end
		return nil
	end
	if self.positionResolver == nil then
		return nil
	end
	local ok, pose = IAsafeCall("IAQuestManager.resolvePosition",
		self.positionResolver.resolve, self.positionResolver, step.position, context)
	if ok and pose ~= nil then
		local targetPose = self:_guardQuestPlaceOccupancy(runtime, step, context, pose) or pose
		if step.type == "wait" and runtime ~= nil and step.id ~= nil
			and IAQuestPositionResolver ~= nil
			and type(IAQuestPositionResolver.hasMatchingMeetingAfterWait) == "function"
			and IAQuestPositionResolver.hasMatchingMeetingAfterWait(runtime, step) then
			runtime.questStepPositions = runtime.questStepPositions or {}
			local waitKey = tostring(step.id)
			if runtime.questStepPositions[waitKey] == nil then
				runtime.questStepPositions[waitKey] = targetPose
			end
		end
		return targetPose
	end
	return nil
end

--- R24 M9 — "the target place must not be occupied" guard.
--- IAQuestPositionResolver already drops occupied candidates while it CHOOSES a place, but the
--- choice is cached per run (`runtime.questPlaceCache`) and reused without a re-check, so a slot a
--- character situation or a homebase-parked fleet vehicle claimed afterwards stayed the quest
--- target (playtest note on andy_demo_combine: "the target place is not allowed to be occupied by a
--- character with situation or a homebase-parked vehicle"). This guard re-checks the resolved place,
--- drops the stale cache entry and resolves once more — but only while the player is still far away
--- from it, so a target the player is already driving up to never jumps. Bounded and fail-soft: it
--- gives up after QUEST_PLACE_OCCUPANCY_MAX_RETRIES and then keeps the current place, so a step can
--- never end up without a target.
--- @param IAQuestRuntime|nil runtime
--- @param table step current step
--- @param table context resolve context
--- @param table pose pose returned by the resolver
--- @return table|nil replacement pose, nil when the current pose stays
function IAQuestManager:_guardQuestPlaceOccupancy(runtime, step, context, pose)
	if runtime == nil or step == nil or pose == nil then
		return nil
	end
	-- These targets are the actual item/NPC location; occupancy by that spawned entity must not
	-- reroute the marker away from it.
	if step.type == "spawn_item" or step.type == "spawn_placeable" or step.type == "meet_character" then
		return nil
	end
	if step.type == "goto" and runtime.definition ~= nil and type(runtime.definition.steps) == "table" then
		for index, candidate in ipairs(runtime.definition.steps) do
			local nextStep = runtime.definition.steps[index + 1]
			if candidate ~= nil and candidate.id == step.id and nextStep ~= nil
				and nextStep.type == "meet_character" then
				local approach = step.position
				local meeting = nextStep.position
				local samePlaceType = approach ~= nil and meeting ~= nil
					and string.lower(tostring(approach.selector or "")) == "placetype"
					and string.lower(tostring(meeting.selector or "")) == "placetype"
					and tostring(approach.placeType or approach.type or approach.value)
						== tostring(meeting.placeType or meeting.type or meeting.value)
				local sameCharacter = tostring(approach ~= nil and (approach.character or approach.characterNumber or approach.neighbourId) or "")
					== tostring(meeting ~= nil and (meeting.character or meeting.characterNumber or meeting.neighbourId) or "")
				local sameSizes = table.concat(approach ~= nil and (approach.placeSizes or approach.sizeTypes) or {}, ",")
					== table.concat(meeting ~= nil and (meeting.placeSizes or meeting.sizeTypes) or {}, ",")
				local sameMinimum = tostring(approach ~= nil and (approach.minPlaceSize or approach.minSizeType) or "")
					== tostring(meeting ~= nil and (meeting.minPlaceSize or meeting.minSizeType) or "")
				if samePlaceType and sameCharacter and sameSizes and sameMinimum then
					return nil
				end
			end
		end
	end
	if runtime.status ~= "active" then
		return nil
	end
	local position = step.position
	if position == nil or position.selector == nil
		or string.lower(tostring(position.selector)) ~= "placetype" then
		return nil
	end
	local place = pose.place
	if place == nil or place.id == nil then
		return nil
	end
	if IANeighbours == nil or type(IANeighbours.isPlaceBlockedByOccupancy) ~= "function" then
		return nil
	end
	local now = IANeighbours ~= nil and IANeighbours._wallClockSec or 0
	local guardKey = "_questPlaceOccGuard"
	local state = runtime[guardKey]
	local stepId = tostring(step.id or "?")
	state = state or {}
	runtime[guardKey] = state
	local entry = state[stepId] or { count = 0, checkedAt = nil }
	state[stepId] = entry
	if entry.checkedAt ~= nil
		and (now - entry.checkedAt) < (IAQuestManager.QUEST_PLACE_OCCUPANCY_RECHECK_SEC or 2) then
		return nil
	end
	entry.checkedAt = now
	-- Never move a target the player is already approaching (parking must stay stable).
	if not self:_isPlayerFarFromPose(pose, IAQuestManager.QUEST_PLACE_OCCUPANCY_GUARD_MIN_PLAYER_DISTANCE_M or 60) then
		return nil
	end
	-- A place the quest's OWN machine already stands on is "occupied" by design (that is exactly
	-- what a park/detach/return step just produced) — never move such a target.
	if self:_isQuestUnitNearPose(runtime, pose, IAQuestManager.QUEST_PLACE_OCCUPANCY_GUARD_MIN_PLAYER_DISTANCE_M or 60) then
		return nil
	end
	local okBlocked, blocked = IAsafeCall("IAQuestManager.isPlaceBlockedByOccupancy",
		IANeighbours.isPlaceBlockedByOccupancy, IANeighbours, place,
		{ excludeQuestId = runtime.id })
	if not okBlocked or blocked ~= true then
		entry.count = 0
		return nil
	end
	if (entry.count or 0) >= (IAQuestManager.QUEST_PLACE_OCCUPANCY_MAX_RETRIES or 3) then
		if entry.gaveUpLogged ~= true then
			entry.gaveUpLogged = true
			IAprintDebug("IAQuestManager:_guardQuestPlaceOccupancy",
				string.format("quest %s step %s: place %s stays occupied, keeping it (no free alternative)",
					tostring(runtime.id), stepId, tostring(place.id)), nil, nil, nil)
		end
		return nil
	end
	entry.count = (entry.count or 0) + 1
	-- Drop the stale choice. The resolver's cache key format is private, so the whole run cache is
	-- dropped: every later resolution re-runs the same occupancy filter and simply keeps its place
	-- when it is still free.
	runtime.questPlaceCache = nil
	IAprintDebug("IAQuestManager:_guardQuestPlaceOccupancy",
		string.format("quest %s step %s: place %s is occupied (situation / parked fleet vehicle), resolving again",
			tostring(runtime.id), stepId, tostring(place.id)), nil, nil, nil)
	if self.positionResolver == nil or type(self.positionResolver.resolve) ~= "function" then
		return nil
	end
	local okResolve, resolved = IAsafeCall("IAQuestManager.resolvePosition",
		self.positionResolver.resolve, self.positionResolver, position, context)
	if okResolve and resolved ~= nil and resolved.place ~= nil and resolved.place ~= place then
		return resolved
	end
	return nil
end

--- True while the local player is farther than `distanceM` from a pose (and true when the distance
--- cannot be measured, e.g. headless tests — the guard then stays conservative and does not move a
--- target).
function IAQuestManager:_isPlayerFarFromPose(pose, distanceM)
	if pose == nil or pose.x == nil or pose.z == nil then
		return false
	end
	local limit = tonumber(distanceM) or 0
	if limit <= 0 then
		return false
	end
	if g_localPlayer == nil or type(g_localPlayer.getPosition) ~= "function" then
		return false
	end
	local ok, x, _, z = IAsafeCall("IAQuestManager.getPlayerPosition", g_localPlayer.getPosition, g_localPlayer)
	if not ok or x == nil then
		return false
	end
	local dx = x - pose.x
	local dz = z - pose.z
	return math.sqrt(dx * dx + dz * dz) > limit
end

--- True while any unit of this quest run (borrowed fleet machine or quest loan) stands within
--- `radiusM` of a pose. Used by the place-occupancy guard so a yard slot the quest itself just
--- filled is never treated as "somebody else occupies it".
function IAQuestManager:_isQuestUnitNearPose(runtime, pose, radiusM)
	if runtime == nil or pose == nil or pose.x == nil or pose.z == nil then
		return false
	end
	local radius = tonumber(radiusM) or 0
	if radius <= 0 then
		return false
	end
	local function near(vehicle)
		if vehicle == nil or vehicle.rootNode == nil or vehicle.isDeleted == true then
			return false
		end
		local ok, x, _, z = IAsafeCall("IAQuestManager.getVehiclePosition", getWorldTranslation, vehicle.rootNode)
		if not ok or x == nil then
			return false
		end
		local dx = x - pose.x
		local dz = z - pose.z
		return math.sqrt(dx * dx + dz * dz) <= radius
	end
	for _, ia in ipairs(self:_getQuestUnits(runtime)) do
		if ia ~= nil and near(ia.vehicle) then
			return true
		end
	end
	if runtime.questLoanVehicleIds ~= nil and type(getVehicleByUniqueId) == "function" then
		for _, uniqueId in ipairs(runtime.questLoanVehicleIds) do
			if near(getVehicleByUniqueId(uniqueId)) then
				return true
			end
		end
	end
	return false
end

--- R24 M9 — detach step on a quest-provided LOAN attachment.
--- IAQuestStepHandlers["detach_vehicle"] resolves its target through the neighbour FLEET
--- (IAQuestBorrowReturn.collectTarget / IAQuestPositionResolver.findNeighbourVehicle), and a
--- `vehicleSource="loan"` unit deliberately has no fleet wrapper (IABorrowAccess.grantLoanVehicle
--- works "without fleet wrapper"), so the step answered "target vehicle not found" and stalled
--- forever ("a detach step is missing before call at the end" — now added to andy_demo_sprayer).
--- This evaluates the same contract for the run's own loan unit: unhitched AND standing at the
--- step's target pose. The proper hook is one line in the handler (see the R24 report); this shim
--- only runs while the handler reports "not fulfilled", so both stay compatible.
--- @return boolean fulfilled, string|nil reason
function IAQuestManager:_evaluateQuestLoanDetachStep(runtime, step, context)
	if runtime == nil or step == nil or step.type ~= "detach_vehicle" then
		return false, nil
	end
	if IAQuestVehicleProvisioning == nil
		or type(IAQuestVehicleProvisioning.findLoanUnitForStep) ~= "function" then
		return false, nil
	end
	local okUnit, unit = IAsafeCall("IAQuestManager.findLoanUnitForStep",
		IAQuestVehicleProvisioning.findLoanUnitForStep,
		IAQuestVehicleProvisioning, runtime, step)
	if not okUnit or unit == nil or unit.vehicle == nil then
		return false, nil
	end
	local gv = unit.vehicle
	-- Still hitched to anything (the player's tractor, or the player sitting in it)?
	local playerVehicle = context ~= nil and context.vehicle or nil
	if playerVehicle ~= nil and playerVehicle == gv then
		return false, "loan attachment still in use"
	end
	if playerVehicle ~= nil and type(playerVehicle.getAttachedImplements) == "function" then
		local okList, list = IAsafeCall("IAQuestManager.getAttachedImplements",
			playerVehicle.getAttachedImplements, playerVehicle)
		if okList and type(list) == "table" then
			for _, entry in pairs(list) do
				local object = type(entry) == "table" and entry.object or entry
				if object == gv then
					return false, "loan attachment still hitched"
				end
			end
		end
	end
	if type(gv.getAttacherVehicle) == "function" then
		local okAttacher, attacher = IAsafeCall("IAQuestManager.getAttacherVehicle",
			gv.getAttacherVehicle, gv)
		if okAttacher and attacher ~= nil then
			return false, "loan attachment still hitched"
		end
	end
	local pose = self:getQuestStepTargetPose(runtime, step, context)
	if pose == nil or pose.x == nil or pose.z == nil then
		return false, "loan detach target unresolved"
	end
	local vx, vz = nil, nil
	if gv.rootNode ~= nil then
		local okWorld, x, _, z = IAsafeCall("IAQuestManager.getVehiclePosition",
			getWorldTranslation, gv.rootNode)
		if okWorld and x ~= nil then
			vx, vz = x, z
		end
	end
	if vx == nil then
		return false, "loan attachment has no world position"
	end
	local threshold = tonumber(step.goalDistanceThreshold) or 25
	local dx = vx - pose.x
	local dz = vz - pose.z
	local near = math.sqrt(dx * dx + dz * dz) <= threshold
	if not near then
		return false, "loan attachment detached but not at the target"
	end
	return true, "loan attachment detached at the target"
end

--- Current-step convenience wrapper (the marker sync drives the RUN's current step).
function IAQuestManager:_getQuestTargetPose(runtime, context)
	local step = nil
	if runtime ~= nil and type(runtime.getCurrentStep) == "function" then
		step = runtime:getCurrentStep()
	end
	return self:getQuestStepTargetPose(runtime, step, context)
end

--- Hand the contracts overview preview the current-step pose the HUD marker already resolved.
--- The contracts frame (InGameMenuContractsFrame) renders `mission:getMapHotspots()` and centres on
--- `mission:getWorldPosition()`; a quest contract only shows a marker there once its mission entry
--- is fed (see IAQuestMission:syncContractsMapPreview). Nil-safe: the mission may not exist yet
--- while the contract is being re-created.
--- @param table runtime IAQuestRuntime
--- @param table|nil pose {x=, z=, mapLabel=} (nil clears the preview marker)
function IAQuestManager:_syncQuestMissionMapPreview(runtime, pose)
	local key = tostring(runtime.id or "quest")
	local mission = self.questMissions ~= nil and self.questMissions[key] or nil
	if mission == nil or type(mission.syncContractsMapPreview) ~= "function" then
		return
	end
	IAsafeCall("IAQuestManager.syncContractsMapPreview", mission.syncContractsMapPreview, mission, pose)
end

function IAQuestManager:_removeQuestHotspot(key, hotspot)
	self.mapHotspots[key] = nil
	if hotspot ~= nil then
		if iaRemoveMapHotspotFromMission ~= nil then
			iaRemoveMapHotspotFromMission(hotspot)
		elseif g_currentMission ~= nil and g_currentMission.removeMapHotspot ~= nil then
			g_currentMission:removeMapHotspot(hotspot)
		end
		if type(hotspot.delete) == "function" then
			IAsafeCall("IAQuestManager.deleteQuestHotspot", hotspot.delete, hotspot)
		end
	end
end

--- R15 D2: key prefix of every provisioned-vehicle marker owned by one quest run.
function IAQuestManager:_questVehicleMarkerPrefix(runtimeId)
	return tostring(runtimeId or "quest") .. ":vehicle:"
end

--- R15 D2: map-hotspot key of one provisioned vehicle marker.
function IAQuestManager:_questVehicleMarkerKey(runtimeId, stepId)
	return IAQuestManager:_questVehicleMarkerPrefix(runtimeId) .. tostring(stepId)
end

--- R15 D2: live hotspot of a provisioned quest vehicle (nil when hidden/absent). Exposed for the
--- test harness so it observes the same production state the player sees.
function IAQuestManager:getQuestVehicleMarkerHotspot(runtimeId, stepId)
	if self.vehicleMapHotspots == nil then
		return nil
	end
	return self.vehicleMapHotspots[self:_questVehicleMarkerKey(runtimeId, stepId)]
end

function IAQuestManager:_removeQuestVehicleHotspot(key, hotspot)
	self.vehicleMapHotspots[key] = nil
	if hotspot ~= nil then
		if iaRemoveMapHotspotFromMission ~= nil then
			iaRemoveMapHotspotFromMission(hotspot)
		elseif g_currentMission ~= nil and g_currentMission.removeMapHotspot ~= nil then
			g_currentMission:removeMapHotspot(hotspot)
		end
		if type(hotspot.delete) == "function" then
			IAsafeCall("IAQuestManager.deleteQuestHotspot", hotspot.delete, hotspot)
		end
	end
end

function IAQuestManager:_removeAllQuestVehicleHotspots(runtimeId)
	if self.vehicleMapHotspots == nil then
		return
	end
	local prefix = self:_questVehicleMarkerPrefix(runtimeId)
	for key, hotspot in pairs(self.vehicleMapHotspots) do
		if string.sub(tostring(key), 1, #prefix) == prefix then
			self:_removeQuestVehicleHotspot(key, hotspot)
		end
	end
end

--- R15 D2: independent map-marker lifecycle for provisioned quest vehicles (loan or borrowed).
--- Unlike the current-step marker this does NOT follow the step: as soon as a spawn_vehicle unit
--- exists, its hotspot is shown at the vehicle's LIVE position (with the loan label) and stays up
--- until the player has come near the vehicle or the vehicle is no longer part of the run. It is
--- re-created every frame from the runtime (so it survives save/reload) and removed on end/abort.
function IAQuestManager:_syncQuestVehicleMarkers(runtime, context)
	if runtime == nil then
		return
	end
	if runtime.status ~= "active" then
		self:_removeAllQuestVehicleHotspots(runtime.id)
		return
	end
	if self.vehicleMapHotspots == nil then
		self.vehicleMapHotspots = {}
	end
	local records = runtime.questProvisionedVehicles
	if records == nil then
		self:_removeAllQuestVehicleHotspots(runtime.id)
		return
	end
	local playerX, playerZ = nil, nil
	if context ~= nil and context.currentPosition ~= nil then
		playerX, playerZ = context.currentPosition.x, context.currentPosition.z
	end
	runtime.questVehicleMarkerArrived = runtime.questVehicleMarkerArrived or {}
	local arrived = runtime.questVehicleMarkerArrived
	local prefix = self:_questVehicleMarkerPrefix(runtime.id)
	local seen = {}
	for stepId, record in pairs(records) do
		if record ~= nil and record.vehicle ~= nil then
			-- R15 D2: only loan and borrowed units get the marker; an `own` machine is already
			-- where the player left it and needs no quest marker.
			local sourceKey = record.source ~= nil and string.lower(tostring(record.source)) or ""
			if sourceKey == "loan" or sourceKey == "character" then
				local key = self:_questVehicleMarkerKey(runtime.id, stepId)
				seen[key] = true
				local existing = self.vehicleMapHotspots[key]
				local vehicle = record.vehicle
				local vx, vz = nil, nil
				if vehicle ~= nil and vehicle.rootNode ~= nil then
					local ok, wx, _, wz = IAsafeCall("IAQuestManager.getVehiclePosition",
						getWorldTranslation, vehicle.rootNode)
					if ok and wx ~= nil then
						vx, vz = wx, wz
					end
				end
				local hide = arrived[stepId] == true
				-- R17: while the provision step itself is current, the current-step marker already
				-- points at this exact unit — do not draw a second (noise) marker on top of it.
				if runtime.currentStepId ~= nil and tostring(runtime.currentStepId) == tostring(stepId) then
					hide = true
				end
				if not hide and vx ~= nil and playerX ~= nil then
					local dx = playerX - vx
					local dz = playerZ - vz
					if math.sqrt(dx * dx + dz * dz) <= IAQuestManager.QUEST_VEHICLE_MARKER_ARRIVE_DISTANCE_M then
						arrived[stepId] = true
						hide = true
					end
				end
				if hide or vx == nil then
					if existing ~= nil then
						self:_removeQuestVehicleHotspot(key, existing)
					end
				else
					local step = nil
					if runtime.definition ~= nil and type(runtime.definition.steps) == "table" then
						for _, candidate in ipairs(runtime.definition.steps) do
							if candidate ~= nil and tostring(candidate.id) == tostring(stepId) then
								step = candidate
								break
							end
						end
					end
					local label = self:_loanVehicleMapLabel(runtime, step)
					if existing ~= nil and math.abs((existing._questTargetX or 0) - vx) < 0.5
						and math.abs((existing._questTargetZ or 0) - vz) < 0.5 then
						if tostring(existing._questLabel or "") ~= tostring(label or "") then
							existing._questLabel = label
							IAsafeCall("IAQuestManager.setHotspotLabel", existing.setLabel, existing, label)
						end
					else
						if existing ~= nil then
							self:_removeQuestVehicleHotspot(key, existing)
						end
						local hotspot = nil
						if IATargetMapHotspot ~= nil and type(IATargetMapHotspot.new) == "function" then
							hotspot = IATargetMapHotspot.new(vx, vz, IAQuestManager.QUEST_HOTSPOT_RADIUS,
								IATargetMapHotspot.DEFAULT_OVERLAY_ID, IAQuestManager.QUEST_HOTSPOT_COLOR, label)
						end
						if hotspot ~= nil then
							hotspot._questTargetX = vx
							hotspot._questTargetZ = vz
							hotspot._questLabel = label
							if iaAddMapHotspotToMission ~= nil then
								iaAddMapHotspotToMission(hotspot)
							elseif g_currentMission ~= nil and g_currentMission.addMapHotspot ~= nil then
								g_currentMission:addMapHotspot(hotspot)
							end
							self.vehicleMapHotspots[key] = hotspot
						end
					end
				end
			end
		end
	end
	-- Drop markers whose provisioned record no longer exists while the run is still active (the
	-- vehicle stopped being quest-relevant without the whole run having ended).
	for key, hotspot in pairs(self.vehicleMapHotspots) do
		if string.sub(tostring(key), 1, #prefix) == prefix and seen[key] == nil then
			self:_removeQuestVehicleHotspot(key, hotspot)
		end
	end
end

function IAQuestManager:_syncQuestMapHotspot(runtime, context)
	if runtime == nil then
		return
	end
	local key = tostring(runtime.id or "quest")
	local existing = self.mapHotspots[key]
	if runtime.status ~= "active" then
		if existing ~= nil then
			self:_removeQuestHotspot(key, existing)
		end
		self:_syncQuestMissionMapPreview(runtime, nil)
		return
	end
	local pose = self:_getQuestTargetPose(runtime, context)
	if pose == nil or pose.x == nil or pose.z == nil then
		if existing ~= nil then
			self:_removeQuestHotspot(key, existing)
		end
		self:_syncQuestMissionMapPreview(runtime, nil)
		return
	end
	-- The contracts overview preview follows the very same pose; reusing it here keeps the extra
	-- cost to a coordinate comparison instead of a second position resolution.
	self:_syncQuestMissionMapPreview(runtime, pose)
	local label = pose.mapLabel
	if existing ~= nil and math.abs((existing._questTargetX or 0) - pose.x) < 0.5 and math.abs((existing._questTargetZ or 0) - pose.z) < 0.5 then
		-- Same spot, but the label may still change (e.g. the player entered the loan car): update it.
		if existing.setLabel ~= nil and tostring(existing._questLabel or "") ~= tostring(label or "") then
			existing._questLabel = label
			IAsafeCall("IAQuestManager.setHotspotLabel", existing.setLabel, existing, label)
		end
		return
	end
	if existing ~= nil then
		self:_removeQuestHotspot(key, existing)
	end
	local hotspot = nil
	if IATargetMapHotspot ~= nil and type(IATargetMapHotspot.new) == "function" then
		hotspot = IATargetMapHotspot.new(pose.x, pose.z, IAQuestManager.QUEST_HOTSPOT_RADIUS, IATargetMapHotspot.DEFAULT_OVERLAY_ID, IAQuestManager.QUEST_HOTSPOT_COLOR, label)
	end
	if hotspot ~= nil then
		hotspot._questTargetX = pose.x
		hotspot._questTargetZ = pose.z
		hotspot._questLabel = label
		if iaAddMapHotspotToMission ~= nil then
			iaAddMapHotspotToMission(hotspot)
		elseif g_currentMission ~= nil and g_currentMission.addMapHotspot ~= nil then
			g_currentMission:addMapHotspot(hotspot)
		end
		self.mapHotspots[key] = hotspot
	end
end

--- Cache the two marker-behaviour flags for a runtime's current step (computed once per step id,
--- so the per-frame sync avoids re-running string.lower/string.find every frame).
local function getStepMarkerFlags(runtime, step)
	if step == nil then
		return false, false
	end
	local cache = runtime.iaWorldMarkerFlags
	if cache == nil or cache.stepId ~= step.id then
		if cache == nil then
			cache = {}
			runtime.iaWorldMarkerFlags = cache
		end
		local haystack = string.lower(tostring(step.type or "") .. " " .. tostring(step.id or ""))
		cache.stepId = step.id
		-- deliver_item / deliver_vehicle / detach_vehicle / dismantle / install steps keep the exact
		-- spot visible while the player stands inside it (tip triggers, vehicle returns, implement
		-- drops, world-object keybind, …).
		cache.keeps = string.find(haystack, "deliver_item", 1, true) ~= nil
			or string.find(haystack, "deliver_vehicle", 1, true) ~= nil
			or string.find(haystack, "detach_vehicle", 1, true) ~= nil
			or string.find(haystack, "dismantle_world_object", 1, true) ~= nil
			or string.find(haystack, "install_world_object", 1, true) ~= nil
		-- pickup/delivery/dismantle/install steps keep the large ring: the exact spot matters there.
		cache.fullSize = string.find(haystack, "pickup_item", 1, true) ~= nil
			or string.find(haystack, "deliver_item", 1, true) ~= nil
			or string.find(haystack, "deliver_vehicle", 1, true) ~= nil
			or string.find(haystack, "dismantle_world_object", 1, true) ~= nil
			or string.find(haystack, "install_world_object", 1, true) ~= nil
	end
	return cache.keeps, cache.fullSize
end

--- Drop rings whose quest is no longer active (e.g. the runtime list was replaced on load).
--- Throttled + reuses a persistent active-key set, so the per-frame path allocates nothing.
function IAQuestManager:_pruneQuestWorldMarkers()
	self.worldMarkerPruneCounter = (self.worldMarkerPruneCounter or 0) + 1
	if self.worldMarkerPruneCounter < IAQuestManager.QUEST_WORLD_MARKER_PRUNE_INTERVAL_FRAMES then
		return
	end
	self.worldMarkerPruneCounter = 0

	local marker = IAQuestWorldMarker.ensure()
	marker:beginPrune()
	for _, runtime in ipairs(self.runtimes) do
		if runtime ~= nil and runtime.status == "active" then
			local key = runtime.iaWorldMarkerKey or tostring(runtime.id or "quest")
			runtime.iaWorldMarkerKey = key
			marker:markActive(key)
		end
	end
	marker:finishPrune()
end

--- Position/show the light-green 3D ring at the current quest target. Decision logic (radius,
--- visibility, distance) lives here; the mesh itself is managed by IAQuestWorldMarker.
function IAQuestManager:_syncQuestWorldMarker(runtime, context)
	if runtime == nil then
		return
	end
	local key = runtime.iaWorldMarkerKey
	if key == nil then
		key = tostring(runtime.id or "quest")
		runtime.iaWorldMarkerKey = key
	end
	local marker = IAQuestWorldMarker.ensure()
	if runtime.status ~= "active" then
		marker:release(key)
		return
	end
	local pose = self:_getQuestTargetPose(runtime, context)
	if pose == nil or pose.x == nil or pose.z == nil then
		marker:hide(key)
		return
	end

	local playerPos = context ~= nil and context.currentPosition or nil
	local distance = nil
	if playerPos ~= nil and playerPos.x ~= nil and playerPos.z ~= nil then
		local pdx = pose.x - playerPos.x
		local pdz = pose.z - playerPos.z
		distance = math.sqrt(pdx * pdx + pdz * pdz)
	end
	-- Delivery/pickup steps use the large ring; every other step uses the small one.
	local step = runtime ~= nil and runtime.getCurrentStep ~= nil and runtime:getCurrentStep() or nil
	local keeps, fullSize = getStepMarkerFlags(runtime, step)
	local radius = fullSize and IAQuestManager.QUEST_WORLD_MARKER_RADIUS or IAQuestManager.QUEST_WORLD_MARKER_RADIUS_SMALL
	local markerStyle = step ~= nil and step.worldMarkerStyle or "groundRing"
	-- Hide once the player stands inside the marker — except for exact-spot steps and active
	-- field-sample arrows, which remain visible until the sample advances.
	local fieldSampleArrow = IAQuestFieldSurvey ~= nil
		and IAQuestFieldSurvey.isSampleStep(step)
		and markerStyle == "downwardArrow"
	local shouldShow = keeps or fieldSampleArrow or distance == nil or distance > radius
	-- Far-away quest targets (e.g. a randomly chosen street lamp) must stay visible in the 3D world,
	-- not just on the map: skip the max-distance hide for steps that keep the spot visible.
	if distance ~= nil and distance > IAQuestManager.QUEST_WORLD_MARKER_MAX_DISTANCE and not keeps then
		shouldShow = false
	end

	marker:sync(key, pose, radius, shouldShow, markerStyle)
end

--- R18: unified borrow-return markers. While the run is in its return phase and at least one
--- borrowed item is still away from its own slot, each of those slots gets the fieldwork-style
--- square (debug-box) plus its per-item map marker — shown until that item is parked there.
--- Hand-over quests (workshop/dealer drop-off, no return leg) show nothing extra: the unit is
--- teleported back to its slot by the existing borrow cleanup.
function IAQuestManager:_syncQuestBorrowReturn(runtime, context)
	if runtime == nil or IAQuestBorrowReturn == nil or self:_hasBorrowedUnit(runtime) ~= true then
		return
	end
	-- R23 M5: include occupied units so the parking square stays visible while the player is still
	-- in the vehicle (the park step completes only once the player has left it / detached it).
	local pending = IAQuestBorrowReturn.collectPending(runtime, nil, false, true)
	local show = #pending > 0
	if show and runtime.status == "active" then
		show = IAQuestBorrowReturn.isReturnPhase(runtime)
	end
	runtime.iaBorrowReturnMarkerCount = show and #pending or 0
	if show then
		IAQuestBorrowReturn.syncMapMarkers(runtime, true)
		IAQuestBorrowReturn.drawReturnMarkers(runtime)
	else
		IAQuestBorrowReturn.syncMapMarkers(runtime, false)
	end
end

--- R18: every borrowed unit must be back on its own original slot before a return-leg quest may
--- complete. The park/detach step handler already enforces this; this guard is the safety net for
--- a run that reaches the end of its step list through any other path.
-- @return table pending units (empty when the run may complete)
function IAQuestManager:_getCompletionBlockingBorrowUnits(runtime)
	if runtime == nil or IAQuestBorrowReturn == nil then
		return {}
	end
	if not IAQuestBorrowReturn.questHasReturnLeg(runtime.definition) then
		return {}
	end
	-- R23 M5: a unit the player is still sitting in (or towing) is not returned yet, even when it
	-- already stands inside the slot radius.
	local pending = IAQuestBorrowReturn.collectPending(runtime, nil, false, true)
	if #pending > 0 and runtime.iaBorrowReturnBlockLogged ~= true then
		runtime.iaBorrowReturnBlockLogged = true
		local names = {}
		for _, ia in ipairs(pending) do
			table.insert(names, tostring(ia.vehicleName or ia.name or ia.uniqueId or "?"))
		end
		IAprintDebug("IAQuestManager:_getCompletionBlockingBorrowUnits", string.format(
			"quest %s waits for %d borrowed item(s) to return to their original slot: %s",
			tostring(runtime.id), #pending, table.concat(names, ", ")), nil, nil, nil)
	end
	return pending
end

function IAQuestManager:_notifyRuntimeStateChange(runtime, previousStatus)
	if runtime == nil then
		return
	end
	if self.ui ~= nil and type(self.ui.syncRuntime) == "function" then
		self.ui:syncRuntime(runtime, previousStatus)
	end
	if self.owner ~= nil and self.owner.questUI ~= nil and self.owner.questUI ~= self.ui and type(self.owner.questUI.syncRuntime) == "function" then
		self.owner.questUI:syncRuntime(runtime, previousStatus)
	end
	if runtime.status == "active" and previousStatus ~= "active" then
		-- R15 D2: a fresh activation re-arms the provisioned-vehicle marker (it was hidden when the
		-- player arrived during the previous run).
		runtime.questVehicleMarkerArrived = nil
		self:_prepareFreshQuestActivation(runtime, self._lastContext)
	end
	if runtime.status == "completed" and self.rewards ~= nil and type(self.rewards.apply) == "function" then
		self.rewards:apply(runtime)
	end
	if runtime.status == "completed" then
		-- A quest accepted yesterday and finished today counts against today's budget here, so the
		-- giver cannot call again immediately after the completion call (see recordDailyQuestActivity).
		self:recordDailyQuestActivity(runtime, "completed")
	end
	if runtime.status == "completed" or runtime.status == "failed" then
		-- Record when the run finished (basis for the repeatable cooldown).
		if runtime.finishedAtGameHours == nil then
			runtime.finishedAtGameHours = self:_currentGameHours()
		end
		self:_ensureFinishedRepeatableCooldown(runtime)
		self:_clearQuestReservation(runtime)
		self:_releaseQuestPlaces(runtime)
		-- The fieldwork contract is quest-owned: end it with the run so the field is free again.
		self:_releaseQuestFieldwork(runtime)
		self:_releaseQuestMeeting(runtime, nil)
		self:_releaseQuestItems(runtime, runtime.status)
		-- R15 B1: revoke the temporary silo access the bulk run held.
		self:_releaseQuestSiloAccess(runtime)
		-- R15 A2: remove/hide the quest-provided loaner first and restore the giver's hidden own
		-- vehicle only after the default 180 s / 3-minute real-time cooldown at a free pose.
		self:_beginQuestVehicleRestore(runtime)
		-- R18: empty the borrowed fill-unit equipment right now. Completion uses the deferred
		-- borrow cleanup (so the player can step out of the machine first); a cancellation/failure
		-- releases everything immediately, and that path empties inside
		-- _performQuestBorrowCleanup. Doing it here too keeps "quest finished → trailer empty"
		-- true without waiting for the cleanup timer.
		self:_emptyQuestBorrowedFillUnits(runtime, runtime.status)
		-- R17: a cancelled/failed run must return EVERY borrowed/reserved unit immediately (the
		-- player may still sit in the machine). A normal completion keeps the deferred cleanup so the
		-- player can drive it back first.
		if runtime.status == "failed" then
			self:_releaseAllQuestBorrows(runtime, "failed")
		else
			self:_scheduleQuestBorrowCleanup(runtime)
		end
	end
	self:_syncQuestHud(runtime)
	self:_syncQuestMission(runtime)
	self:_syncQuestMapHotspot(runtime)
	-- R15 D2: the provisioned-vehicle marker is removed as soon as the run is no longer active.
	self:_syncQuestVehicleMarkers(runtime, self._lastContext)
end

--- Prepare a newly activated run before its first target-resolving provisions.
--- Vehicle hiding is idempotent and remains paired with the existing finish/reset restore lifecycle.
function IAQuestManager:_prepareFreshQuestActivation(runtime, context)
	if runtime == nil then
		return
	end
	self:_reserveQuestVehicles(runtime)
	self:_syncQuestVehicleHiding(runtime)
	-- Provision quest vehicles and items up front so they are available before the player arrives.
	self:_provisionAllQuestVehicles(runtime, context)
	self:_provisionAllQuestItems(runtime, context)
end

--- Release every place the quest held (workshop, spawn spot, …) on completion/failure/reset
--- so character situations and other quests can use it again.
function IAQuestManager:_releaseQuestPlaces(runtime)
	if runtime == nil or IAQuestPositionResolver == nil or type(IAQuestPositionResolver.releaseQuestPlaces) ~= "function" then
		return
	end
	IAQuestPositionResolver.releaseQuestPlaces(runtime)
end

--- Re-apply place holds saved with the runtimes so an active quest keeps the same target (and keeps it
--- occupied) after loading a savegame. Stale saved ids on non-active quests are dropped.
function IAQuestManager:_restoreQuestPlaces()
	if IAQuestPositionResolver == nil or type(IAQuestPositionResolver.restoreQuestPlaces) ~= "function" then
		return
	end
	for _, runtime in ipairs(self:getQuestRuntimes()) do
		if runtime ~= nil then
			if runtime.status == "active" then
				IAQuestPositionResolver.restoreQuestPlaces(runtime)
			else
				runtime.questSavedPlaceIds = nil
			end
		end
	end
end

--- Deferred place-hold restore: map places are loaded after syncFromSavegame in loadMap, so retry on
--- each update until the live place list exists, then re-apply the saved holds exactly once.
function IAQuestManager:_tryRestoreQuestPlaces()
	if self._placeRestorePending ~= true then
		return
	end
	if IANeighbours == nil or IANeighbours.places == nil or #IANeighbours.places == 0 then
		return
	end
	self._placeRestorePending = false
	self:_restoreQuestPlaces()
end

--- Re-attach the fleet units a restored quest had reserved/borrowed before the save.
-- The runtime is rebuilt from definitions on load, and _reserveQuestVehicles only ever picks
-- free (non-borrowed) units, so borrowed ones would otherwise be lost and never returned.
-- Vehicle wrappers may not exist yet during load, so unresolved ids stay queued for a retry.
function IAQuestManager:_relinkSavedQuestVehicles(runtime)
	if runtime == nil or runtime.questSavedVehicleIds == nil then
		return
	end
	local remaining = {}
	for _, uid in ipairs(runtime.questSavedVehicleIds) do
		local ia = nil
		if IANeighbours ~= nil and type(IANeighbours.getIANeighbourVehicleByUniqueId) == "function" then
			ia = IANeighbours:getIANeighbourVehicleByUniqueId(uid)
		end
		if ia == nil then
			table.insert(remaining, uid)
		else
			local reserved = runtime.questReservedVehicles
			if reserved == nil then
				reserved = {}
				runtime.questReservedVehicles = reserved
			end
			local already = false
			for _, entry in ipairs(reserved) do
				if entry == ia then
					already = true
					break
				end
			end
			if not already then
				table.insert(reserved, ia)
			end
			ia.iaQuestReserved = true
		end
	end
	runtime.questSavedVehicleIds = (#remaining > 0) and remaining or nil
end

--- Rebuild the borrow bookkeeping that the savegame rebuild loses: re-link every restored borrowed
--- unit into questBorrowedVehicles/questBorrowedVehicle and re-create the provision record for each
--- character-source spawn step from the restored units. Without the provision record the
--- spawn_vehicle handler cannot resolve the saved machine and provisioning would borrow a second
--- unit of the same giver/type after a reload.
function IAQuestManager:_restoreQuestBorrowBookkeeping(runtime)
	if runtime == nil or runtime.questBorrowRestored == true or runtime.status ~= "active" then
		return
	end
	if IAQuestBorrowReturn == nil or IAQuestVehicleProvisioning == nil then
		runtime.questBorrowRestored = true
		return
	end
	local units = self:_getQuestUnits(runtime)
	local restoredBorrows = 0
	for _, ia in ipairs(units) do
		if ia ~= nil and ia.isBorrowedByPlayer == true then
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
			restoredBorrows = restoredBorrows + 1
		end
	end
	if type(IAQuestVehicleProvisioning.isProvisionStep) == "function"
		and runtime.definition ~= nil and type(runtime.definition.steps) == "table" then
		runtime.questProvisionedVehicles = runtime.questProvisionedVehicles or {}
		for _, step in ipairs(runtime.definition.steps) do
			local source = string.lower(tostring(step.vehicleSource or ""))
			if IAQuestVehicleProvisioning.isProvisionStep(step)
				and source == (IAQuestVehicleProvisioning.SOURCE_CHARACTER or "character")
				and runtime.questProvisionedVehicles[step.id] == nil then
				local character, vehicleType, category = IAQuestBorrowReturn.stepSelector(step)
				local match = nil
				for _, ia in ipairs(units) do
					if ia ~= nil and IAQuestBorrowReturn.unitMatchesCharacter(ia, character)
						and IAQuestBorrowReturn.matchesSelector(ia, vehicleType, category) then
						if ia.isBorrowedByPlayer == true then
							match = ia
							break
						elseif match == nil then
							match = ia
						end
					end
				end
				if match ~= nil and match.vehicle ~= nil then
					runtime.questProvisionedVehicles[step.id] = {
						source = IAQuestVehicleProvisioning.SOURCE_CHARACTER,
						vehicle = match.vehicle,
						iaVehicle = match,
						neighbour = match.neighbour,
					}
					IAprintDebug("IAQuestManager:_restoreQuestBorrowBookkeeping", "quest " .. tostring(runtime.id)
						.. " restored provision record step=" .. tostring(step.id)
						.. " vehicleUid=" .. tostring(match.uniqueId or "?"))
				end
			end
		end
	end
	runtime.questBorrowRestored = true
	if restoredBorrows > 0 then
		IAprintDebug("IAQuestManager:_restoreQuestBorrowBookkeeping", "quest " .. tostring(runtime.id)
			.. " restored " .. tostring(restoredBorrows) .. " borrowed unit(s) from savegame")
	end
end

--- Deferred vehicle-hold restore: retried every update until the fleet is loaded. A finished run
-- that still holds borrowed units re-arms the deferred cleanup so they are actually returned.
function IAQuestManager:_tryRestoreQuestVehicles()
	for _, runtime in ipairs(self:getQuestRuntimes()) do
		if runtime ~= nil and runtime.questSavedVehicleIds ~= nil then
			self:_relinkSavedQuestVehicles(runtime)
			if runtime.status == "completed" or runtime.status == "failed" then
				if self:_hasBorrowedUnit(runtime) then
					self:_scheduleQuestBorrowCleanup(runtime)
				else
					-- Nothing left to return; drop the hold so the units are usable again.
					self:_clearQuestReservation(runtime)
					runtime.questReservedVehicles = nil
					runtime.questSavedVehicleIds = nil
				end
			end
		end
		if runtime ~= nil and runtime.status == "active" and runtime.questSavedVehicleIds == nil
			and runtime.questReservedVehicles ~= nil and #runtime.questReservedVehicles > 0 then
			self:_restoreQuestBorrowBookkeeping(runtime)
		end
		-- Re-adopt/clean up loan vehicles restored from the savegame once the map vehicles exist.
		if runtime ~= nil and runtime.questSavedLoanVehicleIds ~= nil
			and IAQuestVehicleProvisioning ~= nil and type(IAQuestVehicleProvisioning.restoreLoans) == "function" then
			local remaining = IAQuestVehicleProvisioning.restoreLoans(runtime, runtime.questSavedLoanVehicleIds)
			runtime.questSavedLoanVehicleIds = (#remaining > 0) and remaining or nil
		end
		-- Original owner farms of temporarily re-homed units: re-applied before provisioning runs
		-- again, so a still-active run re-homes from the persisted original and a finished run gets
		-- its fleet sentinel back immediately.
		if runtime ~= nil and runtime.questSavedOriginalOwners ~= nil
			and IAQuestVehicleProvisioning ~= nil and type(IAQuestVehicleProvisioning.restoreSavedOriginalOwners) == "function" then
			local remainingOwners = IAQuestVehicleProvisioning.restoreSavedOriginalOwners(runtime, runtime.questSavedOriginalOwners)
			runtime.questSavedOriginalOwners = (#remainingOwners > 0) and remainingOwners or nil
		end
		-- Workshop ownership transfers: re-link the restore entries once the map vehicles exist so
		-- releaseWorkshopRepairAccess can undo them at step completion and on quest cleanup.
		if runtime ~= nil and runtime.questSavedWorkshopOwnerRestores ~= nil
			and IAQuestVehicleCondition ~= nil and type(IAQuestVehicleCondition.restoreSavedWorkshopOwners) == "function" then
			local remainingWorkshop = IAQuestVehicleCondition.restoreSavedWorkshopOwners(runtime, runtime.questSavedWorkshopOwnerRestores)
			runtime.questSavedWorkshopOwnerRestores = (#remainingWorkshop > 0) and remainingWorkshop or nil
		end
		-- Repair-cost snapshots: restored once the map vehicles exist so a save/reload cannot lose
		-- the reimbursement (still refunded when the step fulfils) or pay it twice (refunded flag).
		if runtime ~= nil and runtime.questSavedRepairPriceSnapshots ~= nil
			and IAQuestVehicleCondition ~= nil and type(IAQuestVehicleCondition.restoreSavedRepairPriceSnapshots) == "function" then
			local remainingRepair = IAQuestVehicleCondition.restoreSavedRepairPriceSnapshots(runtime, runtime.questSavedRepairPriceSnapshots)
			runtime.questSavedRepairPriceSnapshots = (#remainingRepair > 0) and remainingRepair or nil
		end
	end
end

function IAQuestManager:getQuestRuntimes()
	if self.owner ~= nil and self.owner.questRuntimes ~= nil then
		self.runtimes = asArray(self.owner.questRuntimes)
	end
	return self.runtimes
end

function IAQuestManager:getDefinitions()
	if self.owner ~= nil and self.owner.questDefinitions ~= nil then
		self.definitions = asArray(self.owner.questDefinitions)
	end
	return self.definitions
end

--- True when the quest definition carries the production-readiness <disabled> flag.
--- Disabled quests stay in getDefinitions() (the catalog is never silently shrunk) but are
--- excluded from offers and from every start path.
--- @param string|number|nil id quest id (runtime or definition id)
--- @return boolean
function IAQuestManager:isQuestDisabled(id)
	local runtime = self:getRuntimeById(id)
	local def = runtime ~= nil and runtime.definition or nil
	if def == nil and id ~= nil then
		for _, definition in ipairs(self:getDefinitions()) do
			if definition ~= nil and tostring(definition.id) == tostring(id) then
				def = definition
				break
			end
		end
	end
	return def ~= nil and def.disabled == true
end

--- Documented backlog of disabled quests (id, giver, reason). Never empty-drops disabled quests:
--- the catalog completeness assertion can compare getDefinitions() against this list.
--- @return table list of { id, character, reason }
function IAQuestManager:getDisabledQuests()
	local disabled = {}
	for _, definition in ipairs(self:getDefinitions()) do
		if definition ~= nil and definition.disabled == true then
			table.insert(disabled, {
				id = definition.id,
				character = definition.character,
				reason = definition.disabledReason or "(no <disabledReason> set)",
			})
		end
	end
	table.sort(disabled, function(a, b)
		return tostring(a.id) < tostring(b.id)
	end)
	return disabled
end

--- Enabled quest definitions only (offer pipeline / catalog completeness over the offered set).
--- @return table list of IAQuestDefinition
function IAQuestManager:getEnabledQuestDefinitions()
	local enabled = {}
	for _, definition in ipairs(self:getDefinitions()) do
		if definition ~= nil and definition.disabled ~= true then
			table.insert(enabled, definition)
		end
	end
	return enabled
end

function IAQuestManager:loadDefinitions()
	local definitions = {}
	if self.owner ~= nil and self.owner.questDefinitions ~= nil then
		definitions = asArray(self.owner.questDefinitions)
	end

	if #definitions == 0 and self.owner ~= nil and self.owner.xmlHelper ~= nil and type(self.owner.xmlHelper.loadQuestDefinitions) == "function" then
		self.owner.xmlHelper:loadQuestDefinitions()
		definitions = asArray(self.owner.questDefinitions)
	end

	if #definitions == 0 and IAXMLHelper ~= nil and type(IAXMLHelper.loadQuestsFromXML) == "function" then
		for _, filePath in ipairs(resolveQuestDefinitionFiles(self.owner)) do
			local absolutePath = filePath
			if absolutePath ~= nil and string.sub(absolutePath, 1, 1) ~= "/" and not string.match(absolutePath, "^%a:[/\\]") then
				if self.owner ~= nil and self.owner.dir ~= nil then
					absolutePath = self.owner.dir .. absolutePath
				end
			end
			if absolutePath ~= nil and fileExists ~= nil and fileExists(absolutePath) then
				local loadedDefinitions = IAXMLHelper.loadQuestsFromXML(absolutePath)
				for _, def in ipairs(asArray(loadedDefinitions)) do
					table.insert(definitions, def)
				end
			end
		end
	end

	self.definitions = definitions
	if self.owner ~= nil then
		self.owner.questDefinitions = definitions
	end
	self:ensureRuntimeRegistry()
	self.initialized = true
	IAprintDebug("IAQuestManager.loadDefinitions()", "loaded " .. tostring(#definitions) .. " quest definitions")
	return self.definitions
end

function IAQuestManager:ensureRuntimeRegistry()
	self:getQuestRuntimes()
	self.runtimesById = {}
	for _, runtime in ipairs(self.runtimes) do
		if runtime ~= nil and runtime.id ~= nil then
			self.runtimesById[tostring(runtime.id)] = runtime
		end
	end

	for _, definition in ipairs(self.definitions) do
		if definition ~= nil then
			local runtimeId = definition.id
			if runtimeId ~= nil and self.runtimesById[tostring(runtimeId)] == nil then
				local runtime = IAQuestRuntime.new(definition)
				runtime.id = runtimeId
				table.insert(self.runtimes, runtime)
				self.runtimesById[tostring(runtimeId)] = runtime
			end
		end
	end

	if self.owner ~= nil then
		self.owner.questRuntimes = self.runtimes
	end
	return self.runtimes
end

function IAQuestManager:getRuntimeById(id)
	if id == nil then
		return nil
	end
	self:getQuestRuntimes()
	for _, runtime in ipairs(self.runtimes) do
		if runtime ~= nil and tostring(runtime.id) == tostring(id) then
			return runtime
		end
	end
	return nil
end

function IAQuestManager:createRuntime(definition)
	if definition == nil then
		return nil
	end
	local runtime = IAQuestRuntime.new(definition)
	self:registerRuntime(runtime)
	return runtime
end

function IAQuestManager:registerRuntime(runtime)
	if runtime == nil then
		return nil
	end
	if self.runtimes == nil then
		self.runtimes = {}
	end
	if self.runtimesById == nil then
		self.runtimesById = {}
	end
	local key = runtime.id ~= nil and tostring(runtime.id) or tostring(#self.runtimes + 1)
	local existing = self.runtimesById[key]
	if existing ~= nil then
		return existing
	end
	table.insert(self.runtimes, runtime)
	self.runtimesById[key] = runtime
	self:_syncOwnerRuntimes()
	return runtime
end

function IAQuestManager:buildContext(context)
	local result = {}
	if type(context) == "table" then
		for key, value in pairs(context) do
			result[key] = value
		end
	end
	if g_currentMission ~= nil then
		local hour = getCurrentHour()
		if hour ~= nil then
			result.currentTime = result.currentTime or hour
			result.currentHour = result.currentHour or hour
		end
		local missionTime = getMissionTime()
		if missionTime ~= nil then
			result.time = result.time or missionTime
		end
	end
	if result.currentDaytime == nil and getCurrentDaytime ~= nil then
		local ok, daytime = IAsafeCall("IAQuestManager.getCurrentDaytime", getCurrentDaytime)
		if ok and daytime ~= nil then
			result.currentDaytime = daytime
			result.daytime = result.daytime or daytime
		end
	end
	if getEnvironmentMonth1to12 ~= nil then
		local ok, month = IAsafeCall("IAQuestManager.getCurrentMonth", getEnvironmentMonth1to12)
		if ok and month ~= nil then
			result.currentMonth = result.currentMonth or month
			result.month = result.month or month
		end
	end
	if result.currentGameHours == nil then
		local hours = self:_currentGameHours()
		if hours ~= nil then
			result.currentGameHours = hours
		end
	end
	if IAQuestVehicleCondition ~= nil then
		result.weather = result.weather or IAQuestVehicleCondition.getWeatherState()
	end
	if result.snowDepth == nil and IAQuestSnowHelper ~= nil then
		result.snowDepth = IAQuestSnowHelper.getSnowDepth()
	end
	if g_farmlandManager ~= nil and type(g_farmlandManager.getFarmlands) == "function" then
		local ok, farmlands = IAsafeCall("IAQuestManager.getFarmlands",
			g_farmlandManager.getFarmlands, g_farmlandManager)
		if ok and farmlands ~= nil then
			result.farmlands = result.farmlands or farmlands
		end
	end
	if IANeighbours ~= nil and IANeighbours.places ~= nil then
		result.places = result.places or IANeighbours.places
	end
	if g_localPlayer ~= nil then
		result.player = result.player or g_localPlayer
		if type(g_localPlayer.getCurrentVehicle) == "function" then
			local ok, vehicle = IAsafeCall("IAQuestManager.getPlayerVehicle",
				g_localPlayer.getCurrentVehicle, g_localPlayer)
			if ok and vehicle ~= nil then
				result.vehicle = result.vehicle or vehicle
				result.currentVehicle = result.currentVehicle or vehicle
			end
		end
	end
	if result.currentPosition == nil and g_localPlayer ~= nil and type(g_localPlayer.getPosition) == "function" then
		local okPos, px, _, pz = IAsafeCall("IAQuestManager.getPlayerPosition",
			g_localPlayer.getPosition, g_localPlayer)
		if okPos and px ~= nil then
			result.currentPosition = { x = px, y = 0, z = pz }
		end
	end
	if self.owner ~= nil then
		result.owner = result.owner or self.owner
		result.questManager = result.questManager or self
	end
	self._lastContext = result
	return result
end

function IAQuestManager:prepareRuntimeContext(context)
	return self:buildContext(context)
end

local function _vehicleUniqueId(vehicle)
	if vehicle == nil then
		return "none"
	end
	return tostring(vehicle.uniqueId or "?")
end

local function _recordVehicle(record)
	if record == nil then
		return nil
	end
	if record.vehicle ~= nil then
		return record.vehicle
	end
	if type(record.vehicles) == "table" then
		return record.vehicles[1]
	end
	return nil
end

local function _isVehicleConditionType(conditionType)
	local name = tostring(conditionType or "")
	return name == "vehicleDirt" or name == "vehicleWear" or name == "vehicleFuel"
end

--- Wall-clock seconds a relevant run's vehicle-condition target may stay unresolved before the
--- release log is told once. A machine that is still loading resolves within seconds; only a run
--- that never gets its machine is abnormal (R38 C6).
local QUEST_VEHICLE_UNRESOLVED_GRACE_SEC = 60

--- Unresolved-target reports of the current update pass. They are written as ONE aggregated console
--- line by IAQuestManager:_flushQuestVehicleUnresolvedReports, never as one line per quest.
local questVehicleUnresolvedReports = nil

--- @param table runtime quest runtime
--- @param string|nil stepId current step id
--- @param string detail diagnostic text for this run
local function queueQuestVehicleUnresolvedReport(runtime, stepId, detail)
	if questVehicleUnresolvedReports == nil then
		questVehicleUnresolvedReports = {}
	end
	questVehicleUnresolvedReports[#questVehicleUnresolvedReports + 1] = {
		id = tostring(runtime ~= nil and runtime.id or "?"),
		stepId = stepId,
		detail = detail,
	}
end

--- True when the run has a step or condition that reads the quest vehicle's dirt/wear/fuel. A run
--- without such a step (e.g. martin_survey's phone calls) is never probed and never logs a target
--- vehicle, so the probe can never be mistaken for - or take part in - a start/activation failure.
function IAQuestManager:_questNeedsVehicleConditionProbe(runtime)
	if runtime == nil then
		return false
	end
	if runtime.questVehicleProbeNeeded ~= nil then
		return runtime.questVehicleProbeNeeded
	end
	local needed = false
	local def = runtime.definition
	local steps = def ~= nil and def.steps or nil
	if type(steps) == "table" then
		for _, step in ipairs(steps) do
			if step ~= nil then
				local stepType = tostring(step.type or "")
				if stepType == "dirty_vehicle" or stepType == "wash_vehicle"
					or stepType == "refuel_vehicle" or stepType == "repair_vehicle" then
					needed = true
					break
				end
				if type(step.conditions) == "table" then
					for _, condition in ipairs(step.conditions) do
						if condition ~= nil and _isVehicleConditionType(condition.type) then
							needed = true
							break
						end
					end
				end
				if needed then
					break
				end
			end
		end
	end
	if not needed and def ~= nil and type(def.conditions) == "table" then
		for _, condition in ipairs(def.conditions) do
			if condition ~= nil and _isVehicleConditionType(condition.type) then
				needed = true
				break
			end
		end
	end
	runtime.questVehicleProbeNeeded = needed
	return needed
end

--- True only when a vehicle-condition resolution is worth a diagnostic line: an ACTIVE run whose
--- CURRENT step is a dirt/wash/refuel/repair step (or that carries a vehicleDirt/vehicleWear/
--- vehicleFuel condition). It reuses _questNeedsVehicleConditionProbe, so a run that never probes a
--- vehicle can never report one and the not-yet-active runs of a savegame load stay silent (R38 C6).
--- @param table runtime quest runtime
--- @param table|nil step current step
--- @return boolean
function IAQuestManager:_questNeedsVehicleConditionReport(runtime, step)
	if runtime == nil or runtime.status ~= "active" then
		return false
	end
	if self:_questNeedsVehicleConditionProbe(runtime) ~= true then
		return false
	end
	if step ~= nil then
		local stepType = tostring(step.type or "")
		if stepType == "dirty_vehicle" or stepType == "wash_vehicle"
			or stepType == "refuel_vehicle" or stepType == "repair_vehicle" then
			return true
		end
		if type(step.conditions) == "table" then
			for _, condition in ipairs(step.conditions) do
				if condition ~= nil and _isVehicleConditionType(condition.type) then
					return true
				end
			end
		end
	end
	local def = runtime.definition
	if def ~= nil and type(def.conditions) == "table" then
		for _, condition in ipairs(def.conditions) do
			if condition ~= nil and _isVehicleConditionType(condition.type) then
				return true
			end
		end
	end
	return false
end

--- Engine vehicle a vehicle-condition probe (fuel/dirt/wear) belongs to. It is the QUEST's own
--- machine, never the car the player happens to sit in: two simultaneously active refuel quests
--- probed the player's vehicle and both completed while their own cars were still empty (R37).
--- Order: unit of the nearest preceding borrow hand-over, the run's provisioned record for the
--- nearest preceding provision step, any provisioned/borrowed/reserved unit of the run, and only
--- for a step that explicitly asks for it the player's current vehicle.
--- @param boolean reportProbe true only for a run that actually probes dirt/wear/fuel; the console
---   diagnostic is skipped for every other run so it can never look like a start failure.
--- @return table|nil engine vehicle
function IAQuestManager:_resolveQuestConditionVehicle(runtime, step, context, reportProbe)
	if runtime == nil then
		return nil
	end
	local resolved = nil
	-- R18: a wash/repair/refuel/dirty step belongs to the machine handed over by the nearest
	-- preceding borrow step (a two-machine quest must operate on the second tractor in its cycle).
	if IAQuestBorrowReturn ~= nil and type(IAQuestBorrowReturn.getStepVehicle) == "function" then
		local stepVehicle = IAQuestBorrowReturn.getStepVehicle(runtime, step)
		if stepVehicle ~= nil then
			resolved = _recordVehicle(stepVehicle)
		end
	end
	-- Loan provisions are not borrow steps, so resolve the nearest preceding provision record
	-- directly (its step id keys runtime.questProvisionedVehicles). A nearest record that has no unit
	-- yet (async loan load) must not fall through to an older machine of the same quest.
	local records = runtime.questProvisionedVehicles
	local def = runtime.definition
	local nearestRecordFound = false
	if resolved == nil and records ~= nil and def ~= nil and type(def.steps) == "table"
		and IAQuestBorrowReturn ~= nil and type(IAQuestBorrowReturn.stepIndex) == "function" then
		local index = IAQuestBorrowReturn.stepIndex(def, step)
		if index ~= nil then
			for i = index, 1, -1 do
				local candidate = def.steps[i]
				if candidate ~= nil and candidate.id ~= nil and records[candidate.id] ~= nil then
					resolved = _recordVehicle(records[candidate.id])
					nearestRecordFound = true
					break
				end
			end
		end
	end
	-- Single-unit run whose record is keyed by a step that is no longer in the definition (e.g. a
	-- run restored from a savegame).
	if resolved == nil and not nearestRecordFound and records ~= nil then
		for _, record in pairs(records) do
			resolved = _recordVehicle(record)
			if resolved ~= nil then
				break
			end
		end
	end
	-- Character-borrowed attachments live outside the provisioned-vehicle records (R16).
	if resolved == nil and not nearestRecordFound and runtime.questBorrowedVehicle ~= nil then
		resolved = runtime.questBorrowedVehicle.vehicle
	end
	if resolved == nil and not nearestRecordFound and runtime.questReservedVehicles ~= nil then
		for _, ia in ipairs(runtime.questReservedVehicles) do
			if ia ~= nil and ia.vehicle ~= nil then
				resolved = ia.vehicle
				break
			end
		end
	end
	-- Opt-in only: no quest definition uses this today, and the player's vehicle must never be a
	-- silent fallback for an unresolved quest machine.
	if resolved == nil and not nearestRecordFound and step ~= nil
		and (step.usePlayerVehicle == true or tostring(step.vehicle or "") == "player") then
		if context ~= nil then
			resolved = context.vehicle or context.currentVehicle
		end
	end
	-- One debug line per step transition (not per frame): names the quest, the step and the unit the
	-- probe really used, so a report like "two refuel quests completed together" is diagnosable from
	-- the game log. Only runs that really probe dirt/wear/fuel report anything.
	if reportProbe == true then
		local stepId = step ~= nil and step.id or nil
		local resolvedId = resolved ~= nil and tostring(resolved.uniqueId or "?") or nil
		local signature = tostring(stepId) .. ":" .. tostring(resolvedId)
		if runtime.questConditionVehicleSignature ~= signature then
			runtime.questConditionVehicleSignature = signature
			local message = nil
			if resolved == nil then
				local playerVehicle = context ~= nil and (context.vehicle or context.currentVehicle) or nil
				message = string.format("quest=%s step=%s target vehicle UNRESOLVED (player vehicle %s is NOT used)",
					tostring(runtime.id), tostring(stepId), _vehicleUniqueId(playerVehicle))
			else
				message = string.format("quest=%s step=%s target vehicle=%s",
					tostring(runtime.id), tostring(stepId), tostring(resolvedId))
			end
			-- Logging is diagnostic only: it must never abort the frame (or a start that shares it).
			if type(IAprintDebug) == "function" then
				IAsafeCall("IAQuestManager._resolveQuestConditionVehicle", IAprintDebug,
					"IAQuestManager._resolveQuestConditionVehicle", message)
			end
		end
		-- R38 C6: a target that is unresolved for one step transition is routine (the machine is
		-- still loading). Only the same run staying unresolved past the grace window is abnormal, and
		-- then it is queued once per run+step for the single aggregated console line of this pass.
		if resolved == nil then
			local wallClockSec = getWallClockSec()
			if runtime._questVehicleUnresolvedStepId ~= stepId
				or runtime._questVehicleUnresolvedSinceSec == nil then
				runtime._questVehicleUnresolvedStepId = stepId
				runtime._questVehicleUnresolvedSinceSec = wallClockSec
				runtime._questVehicleUnresolvedReported = false
			elseif runtime._questVehicleUnresolvedReported ~= true
				and wallClockSec - runtime._questVehicleUnresolvedSinceSec >= QUEST_VEHICLE_UNRESOLVED_GRACE_SEC then
				runtime._questVehicleUnresolvedReported = true
				local playerVehicle = context ~= nil and (context.vehicle or context.currentVehicle) or nil
				queueQuestVehicleUnresolvedReport(runtime, stepId,
					string.format("quest=%s step=%s target vehicle UNRESOLVED after %ds (player vehicle %s is NOT used)",
						tostring(runtime.id), tostring(stepId),
						math.floor(wallClockSec - runtime._questVehicleUnresolvedSinceSec),
						_vehicleUniqueId(playerVehicle)))
			end
		else
			runtime._questVehicleUnresolvedStepId = nil
			runtime._questVehicleUnresolvedSinceSec = nil
			runtime._questVehicleUnresolvedReported = nil
		end
	end
	return resolved
end

--- Write the queued unresolved-target reports of the current update pass as ONE console line (count
--- plus up to three quest ids). A clean pass — the normal case, including a savegame load — writes
--- nothing, so a fleet of runs can never flood the release log (R38 C6).
function IAQuestManager:_flushQuestVehicleUnresolvedReports()
	local reports = questVehicleUnresolvedReports
	if reports == nil or #reports == 0 then
		return
	end
	questVehicleUnresolvedReports = nil
	local message = nil
	if #reports == 1 then
		message = tostring(reports[1].detail)
	else
		local ids = {}
		for i = 1, math.min(#reports, 3) do
			ids[#ids + 1] = tostring(reports[i].id)
		end
		if #reports > 3 then
			ids[#ids + 1] = "+" .. tostring(#reports - 3) .. " more"
		end
		message = string.format("%d quest runs report an unresolved vehicle-condition target (%s)",
			#reports, table.concat(ids, ", "))
	end
	-- Logging is diagnostic only: it must never abort the frame.
	if type(IAprintConsole) == "function" then
		IAsafeCall("IAQuestManager._flushQuestVehicleUnresolvedReports", IAprintConsole,
			"IAQuestManager._resolveQuestConditionVehicle", message)
	end
end

--- Run every unfinished background step through the step executor. Background steps advance in
--- parallel with the main sequence (they are never the current step) but must complete before the
--- quest can finish. Uses onStepUpdated (not executeStep) so the current step/index stay untouched.
function IAQuestManager:_processBackgroundSteps(runtime, context)
	if runtime == nil or runtime.definition == nil or type(runtime.definition.steps) ~= "table"
		or self.stepExecution == nil or type(self.stepExecution.onStepUpdated) ~= "function" then
		return
	end
	for _, step in ipairs(runtime.definition.steps) do
		if step ~= nil and step.background == true and step.id ~= nil then
			local armed = type(runtime.isBackgroundStepArmed) ~= "function" or runtime:isBackgroundStepArmed(step)
			if armed and (runtime.stepStates == nil or runtime.stepStates[step.id] ~= "completed") then
				self.stepExecution:onStepUpdated(step, runtime, context)
			end
		end
	end
end

function IAQuestManager:processRuntime(runtime, context)
	if runtime == nil then
		return false
	end
	local previousStatus = runtime.status
	local runtimeContext = self:prepareRuntimeContext(context)
	runtimeContext.questRuntime = runtime
	-- A quest-level <condition type="fieldState"> needs the resolved field's growth-state name.
	self:_publishQuestFieldState(runtime, runtimeContext)
	-- Publish the quest giver's relationship level so the "relationship" condition type can gate
	-- quest-level and step-level conditions in the same way minRelationshipLevel gates offers.
	if runtime.definition ~= nil then
		runtimeContext.relationshipLevel = self:_getCharacterRelationshipLevel(runtime.definition.character)
	end
	local currentStep = runtime:getCurrentStep()
	runtimeContext.questStepId = currentStep ~= nil and currentStep.id or nil
	-- Step conditions that reference quest progression (questReachedStep / questStepComplete /
	-- questStepActive) read the run's step states and current step from the context; publish them so
	-- prerequisites such as meet_character's questReachedStep can actually be evaluated.
	runtimeContext.questStepStates = runtime.stepStates
	runtimeContext.currentStepId = runtimeContext.questStepId
	-- Fieldwork steps complete through the quest's field-outcome contract, so the step handler and
	-- the step conditions (e.g. a return step requiring <condition type="fieldworkComplete"/>) read
	-- the same flag. Published for every step of a run that has fieldwork, because the conditions of
	-- the following steps have to see it as well.
	if IAQuestFieldwork ~= nil and type(IAQuestFieldwork.getFieldworkStep) == "function"
		and IAQuestFieldwork.getFieldworkStep(runtime) ~= nil then
		runtimeContext.fieldworkComplete = self:_isQuestFieldworkComplete(runtime)
	end
	-- Expose a provisioned vehicle (own/character/loan) to the current step's handler.
	if currentStep ~= nil and IAQuestVehicleProvisioning ~= nil and IAQuestVehicleProvisioning.isProvisionStep(currentStep) then
		local record = IAQuestVehicleProvisioning.getProvisioned(runtime, currentStep.id)
		if record ~= nil and record.vehicle ~= nil then
			runtimeContext.spawnedVehicle = runtimeContext.spawnedVehicle or record.vehicle
		end
	end
	-- Meeting/phone steps complete through the runtime module (IAQuestMeeting), so the step
	-- handlers read the same flags the runtime produces (characterArrived / meetingReady /
	-- conversationReady / phoneCallActive / phoneCallCompleted).
	if self.meeting ~= nil then
		self.meeting:populateContext(runtime, runtimeContext)
	end
	-- Item steps (spawn_item / pickup_item / deliver_item) complete through the item runtime,
	-- so the handlers read the flags this module produced (spawnedItem / itemPickedUp / itemDelivered).
	if self.itemProvisioning ~= nil then
		self.itemProvisioning:populateContext(runtime, runtimeContext)
	end
	-- Phase C conditions (weather/vehicleDirt/vehicleWear/vehicleFuel/snow) read probe values
	-- computed from the quest's OWN target vehicle and the environment. All probes are nil-safe, so
	-- an unresolved machine simply leaves the fields nil instead of reading the player's vehicle.
	-- Runs without a dirt/wear/fuel step are not probed at all (nothing consumes the values), so the
	-- probe stays outside every start/activate decision.
	if IAQuestVehicleCondition ~= nil then
		local probesNeeded = self:_questNeedsVehicleConditionProbe(runtime)
		-- R38 C6: the probes still run for every run that consumes them, but only an active run on a
		-- vehicle-condition step reports a resolution (routine, debug-gated) or its absence.
		local reportProbe = probesNeeded and self:_questNeedsVehicleConditionReport(runtime, currentStep) or false
		local conditionVehicle = self:_resolveQuestConditionVehicle(runtime, currentStep, runtimeContext, reportProbe)
			or runtimeContext.spawnedVehicle
		runtimeContext.questTargetVehicle = conditionVehicle
		if probesNeeded then
			runtimeContext.vehicleDirt = IAQuestVehicleCondition.getDirtAmount(conditionVehicle)
			runtimeContext.vehicleWear = IAQuestVehicleCondition.getDamageAmount(conditionVehicle)
			runtimeContext.vehicleFuel = IAQuestVehicleCondition.getFuelAmount(conditionVehicle)
		end
		runtimeContext.weather = IAQuestVehicleCondition.getWeatherState()
	end
	if IAQuestSnowHelper ~= nil then
		runtimeContext.snowDepth = IAQuestSnowHelper.getSnowDepth()
	end
	local result = false
	if runtime.status == "not_started" or runtime.status == "available" then
		if self.autoStart == true and self.stateMachine ~= nil and type(self.stateMachine.startQuest) == "function" then
			result = self.stateMachine:startQuest(runtime, runtimeContext)
		end
	elseif runtime.status == "active" then
		if self:_isTimeLimitExceeded(runtime, runtimeContext) then
			-- Completion deadline passed: fail the run (triggers cleanup + cooldown via _notifyRuntimeStateChange).
			if self.stateMachine ~= nil and type(self.stateMachine.failQuest) == "function" then
				result = self.stateMachine:failQuest(runtime, "time limit exceeded")
			end
			-- Time-limit failure costs relationship points with the quest giver.
			if self.rewards ~= nil and type(self.rewards.applyTimeLimitPenalty) == "function" then
				self.rewards:applyTimeLimitPenalty(runtime)
			end
		else
			-- Background steps progress in parallel with the current step (they never block it).
			self:_processBackgroundSteps(runtime, runtimeContext)
			local step = runtime:getCurrentStep()
			if step == nil then
				-- The main sequence is done. Wait for any still-open background step (e.g. a pending
				-- call) before completing the quest.
				if type(runtime.hasPendingBackgroundSteps) == "function" and runtime:hasPendingBackgroundSteps() then
					result = false
				elseif #self:_getCompletionBlockingBorrowUnits(runtime) > 0 then
					-- R18: never complete a return-leg quest while a borrowed item is not back on its
					-- own original slot (the last park/detach step enforces this as well).
					result = false
				elseif self.stateMachine ~= nil and type(self.stateMachine.completeQuest) == "function" then
					result = self.stateMachine:completeQuest(runtime)
				end
			elseif self.stepExecution ~= nil and type(self.stepExecution.executeStep) == "function" then
				local executed = self.stepExecution:executeStep(runtime, step, runtimeContext)
				if executed ~= true and step.type == "detach_vehicle"
					and type(self.stepExecution.onStepCompleted) == "function" then
					-- R24 M9: the quest's own loan attachment has no fleet wrapper, so the stock
					-- detach handler cannot resolve it (see _evaluateQuestLoanDetachStep).
					local okDetach, detached = IAsafeCall("IAQuestManager.evaluateQuestLoanDetachStep",
						self._evaluateQuestLoanDetachStep, self,
						runtime, step, runtimeContext)
					if okDetach and detached == true then
						self.stepExecution:onStepCompleted(step, runtime, runtimeContext)
						executed = true
					end
				end
				if executed == true then
					if self.stateMachine ~= nil and type(self.stateMachine.updateQuest) == "function" then
						result = self.stateMachine:updateQuest(runtime, runtimeContext)
					else
						result = true
					end
				end
			end
		end
	end
	if previousStatus ~= runtime.status then
		IAprintDebug("IAQuestManager.processRuntime()", "quest " .. tostring(runtime.id or "?") .. " " .. tostring(previousStatus) .. " -> " .. tostring(runtime.status))
		self:_notifyRuntimeStateChange(runtime, previousStatus)
	end
	return result
end

local function logPairedHeaderRecoveryFailure(runtime, detail)
	if runtime == nil then
		return
	end
	local message = string.format("quest %s paired header recovery failed: %s",
		tostring(runtime.id or "?"), tostring(detail or "unknown error"))
	local now = IANeighbours ~= nil and IANeighbours._wallClockSec or 0
	if runtime._pairedHeaderRecoveryLastLoggedError == message
		and now < (tonumber(runtime._pairedHeaderRecoveryLastLoggedAt) or 0) + 30 then
		return
	end
	runtime._pairedHeaderRecoveryLastLoggedError = message
	runtime._pairedHeaderRecoveryLastLoggedAt = now
	IAprintDebug("IAQuestManager:update", message)
	IAprintDebug("IAQuestManager:update()", message, nil, nil, nil)
end

function IAQuestManager:update(dt, context)
	if self.runtimes == nil then
		self.runtimes = {}
	end
	if #self.runtimes == 0 then
		self:loadDefinitions()
	end
	self:_tryRestoreQuestPlaces()
	self:_tryRestoreQuestVehicles()
	self:_restoreQuestSiloAccess()
	if self.itemProvisioning ~= nil and type(self.itemProvisioning.releaseExpiredPlaceables) == "function" then
		self.itemProvisioning:releaseExpiredPlaceables()
	end
	-- R16: meeting NPCs of already-closed quests stay for a grace period and are released here.
	if self.meeting ~= nil and type(self.meeting.tickGrace) == "function" then
		self.meeting:tickGrace()
	end
	local runtimeContext = self:prepareRuntimeContext(context)
	if runtimeContext.dt == nil and dt ~= nil then
		runtimeContext.dt = dt
	end
	local changed = false
	for _, runtime in ipairs(self.runtimes) do
		if runtime ~= nil then
			-- A savegame reload re-shows dismantled static nodes and drops runtime-spawned props;
			-- restore both once the map reference data is ready.
			if runtime.iaWorldObjectRestore ~= nil and self.worldObjectTransport ~= nil
				and type(self.worldObjectTransport.restorePendingDismantle) == "function" then
				self.worldObjectTransport:restorePendingDismantle(runtime)
			end
			-- Hide eligible giver cars before processRuntime; their logical homebase holds stay
			-- blocking, so target/spawn resolution chooses another eligible place or its fallback.
			if runtime.status == "active" then
				self:_syncQuestVehicleHiding(runtime)
			end
			local result = self:processRuntime(runtime, runtimeContext)
			if result == true or result == "completed" or result == "failed" then
				changed = true
			end
			if runtime.status == "active" then
				self:_reserveQuestVehicles(runtime)
				-- Idempotent: provisions every provisionable step (a loan package spawns as soon as
				-- the quest is active, regardless of how it was started).
				self:_provisionAllQuestVehicles(runtime, runtimeContext)
				-- Keep the exact header/trailer pair together without requiring a harvester hitch.
				if IAQuestBorrowReturn ~= nil
					and type(IAQuestBorrowReturn.recoverPairedHeaderAttachment) == "function" then
					local okRecovery, attempted, status, recoveryError = IAsafeCall(
						"IAQuestManager.recoverPairedHeaderAttachment",
						IAQuestBorrowReturn.recoverPairedHeaderAttachment, runtime)
					if not okRecovery then
						local thrown = attempted
						attempted = true
						status = "failed"
						recoveryError = "recovery function threw: " .. tostring(thrown)
					end
					runtime._pairedHeaderRecoveryAttempted = attempted == true
					runtime._pairedHeaderRecoveryStatus = status
					runtime._pairedHeaderRecoveryError = recoveryError
					if status == "failed" then
						logPairedHeaderRecoveryFailure(runtime, recoveryError)
					elseif status == "attached" or status == "already_attached" then
						runtime._pairedHeaderRecoveryLastLoggedError = nil
						runtime._pairedHeaderRecoveryLastLoggedAt = nil
					end
				end
				-- Seed dirt/damage/fuel once the quest vehicle exists so wash/repair/refuel steps
				-- are meaningful instead of completing instantly on a clean/full machine.
				self:_seedQuestVehicleCondition(runtime)
				-- Idempotent: spawns every spawn_item step's items up front, and the current step's
				-- items are additionally refreshed here for savegame-restored runs.
				self:_provisionAllQuestItems(runtime, runtimeContext)
				self:_provisionCurrentQuestItems(runtime, runtimeContext)
				-- Idempotent: binds the field-outcome contract that grants the work rights on the
				-- quest field (one step before the fieldwork step, so harvesting is allowed on arrival).
				self:_syncQuestFieldwork(runtime, runtimeContext)
				self:_syncQuestMeeting(runtime, runtimeContext)
				-- R15 B1: keep the source/target silos of bulk steps player-accessible while active.
				self:_syncQuestSiloAccess(runtime, runtimeContext)
			end
			-- R15 A2: restore the giver's hidden vehicles once the cooldown elapsed (quest end).
			self:_syncQuestVehicleRestore(runtime)
			self:_syncQuestHud(runtime)
			self:_syncQuestMission(runtime)
			if runtime.status == "completed" then
				self:_syncQuestCompletionConversation(runtime, runtimeContext)
			end
			self:_syncQuestMapHotspot(runtime, runtimeContext)
			-- R15 D2: provisioned quest vehicles keep their own marker, independent of the current step.
			self:_syncQuestVehicleMarkers(runtime, runtimeContext)
			self:_syncQuestWorldMarker(runtime, runtimeContext)
			-- R18: square + per-item markers on every borrowed item's original slot until it is back.
			self:_syncQuestBorrowReturn(runtime, runtimeContext)
			self:_updateDeferredBorrowCleanup(runtime)
		end
	end
	self:_pruneQuestWorldMarkers()
	self:_flushQuestVehicleUnresolvedReports()
	self:_syncOwnerRuntimes()
	-- R17: abort a time-skip cinematic whose quest/step is no longer active (cancel, fail, reset,
	-- reload or an externally advanced step) so time scale + camera are always restored.
	if IATimeSkipCinematic ~= nil and type(IATimeSkipCinematic.validateActive) == "function" then
		IAsafeCall("IAQuestManager.validateActiveCinematic",
			IATimeSkipCinematic.validateActive, self.runtimes)
	end
	-- Quest offers are scheduled by the shared inbound call scheduler
	-- (IAGameLoopHelper:evaluatePlayerCallTrigger, driven per neighbour from IANeighbour:update);
	-- this pass only releases finished quest-offer calls (answered or missed).
	if IAQuestOfferTrigger ~= nil and self.owner ~= nil and type(IAQuestOfferTrigger.tick) == "function" then
		local okOffer = IAsafeCall("IAQuestManager.tickQuestOffers", IAQuestOfferTrigger.tick, self.owner)
		if not okOffer then
			IAprintDebug("IAQuestManager.update()", "quest offer pending resolution failed")
		end
	end
	return changed
end

--- Monotonic in-game hours (IAHelper.getCurrentGameHours) for cooldowns/time limits; nil when unavailable.
function IAQuestManager:_currentGameHours()
	if getCurrentGameHours ~= nil then
		local ok, hours = IAsafeCall("IAQuestManager.getCurrentGameHours", getCurrentGameHours)
		if ok then
			return hours
		end
	end
	return nil
end

--- In-game hours per month for the cooldown conversion (days-per-month setting × 24).
function IAQuestManager:_hoursPerMonth()
	local env = g_currentMission ~= nil and g_currentMission.environment or nil
	local days = env ~= nil and tonumber(env.plannedDaysPerPeriod) or nil
	if days == nil or days <= 0 then
		days = 1
	end
	return 24 * days
end

--- True when the quest definition is marked repeatable.
function IAQuestManager:_isRepeatable(runtime)
	return runtime ~= nil and runtime.definition ~= nil and runtime.definition.repeatable == true
end

function IAQuestManager:_ensureFinishedRepeatableCooldown(runtime)
	local def = runtime ~= nil and runtime.definition or nil
	if runtime == nil or def == nil then
		return nil
	end
	local minMonths = tonumber(def.repeatableCooldownMonthsMin)
	local maxMonths = tonumber(def.repeatableCooldownMonthsMax)
	if minMonths == nil or maxMonths == nil then
		return nil
	end
	if runtime.finishedCooldownMonths ~= nil then
		return runtime.finishedCooldownMonths
	end
	minMonths = math.max(0, math.floor(minMonths))
	maxMonths = math.max(minMonths, math.floor(maxMonths))
	local chosen = minMonths
	if maxMonths > minMonths then
		chosen = math.random(minMonths, maxMonths)
	end
	runtime.finishedCooldownMonths = chosen
	return chosen
end

--- True when a finished repeatable quest's cooldown has elapsed (unknown time basis fails open).
-- The definition may carry a month cooldown (repeatableCooldownMonths), a day cooldown
-- (repeatableCooldownDays), or an inclusive month range; when both fixed months and days are
-- present they are combined. A range is sampled once per finished run and persisted on its runtime.
-- @param number|nil nowHours optional current-hours override (tests)
--- @return boolean
function IAQuestManager:_isRepeatableCooldownElapsed(runtime, nowHours)
	local def = runtime ~= nil and runtime.definition or nil
	local months = def ~= nil and (tonumber(def.repeatableCooldownMonths) or 0) or 0
	local rangeMonths = self:_ensureFinishedRepeatableCooldown(runtime)
	if rangeMonths ~= nil then
		months = rangeMonths
	end
	local days = def ~= nil and (tonumber(def.repeatableCooldownDays) or 0) or 0
	if months <= 0 and days <= 0 then
		return true
	end
	local finished = runtime.finishedAtGameHours
	if finished == nil then
		return true
	end
	local now = nowHours
	if now == nil then
		now = self:_currentGameHours()
	end
	if now == nil then
		return true
	end
	local requiredHours = (months * self:_hoursPerMonth()) + (days * 24)
	if requiredHours <= 0 then
		return true
	end
	return (now - finished) >= requiredHours
end

--- Maximum in-game hours allowed for one run (0 = unlimited).
function IAQuestManager:_getQuestTimeLimitHours(runtime)
	local def = runtime ~= nil and runtime.definition or nil
	if def == nil then
		return 0
	end
	return tonumber(def.timeLimitHours) or 0
end

--- True when an active quest has exceeded its completion time limit.
function IAQuestManager:_isTimeLimitExceeded(runtime, context)
	local limit = self:_getQuestTimeLimitHours(runtime)
	if limit <= 0 then
		return false
	end
	local started = runtime ~= nil and runtime.startedAtGameHours or nil
	if started == nil then
		return false
	end
	local now = context ~= nil and context.currentGameHours or nil
	if now == nil then
		now = self:_currentGameHours()
	end
	if now == nil then
		return false
	end
	return (now - started) > limit
end

--- True when a finished repeatable quest may be offered/started again (repeatable + cooldown elapsed).
function IAQuestManager:_canRestartFinishedQuest(runtime)
	return self:_isRepeatable(runtime) and self:_isRepeatableCooldownElapsed(runtime)
end

function IAQuestManager:startQuestById(id, context)
	local runtime = self:getRuntimeById(id)
	if runtime == nil then
		return false
	end
	if runtime.definition ~= nil and runtime.definition.disabled == true then
		IAprintDebug("IAQuestManager.startQuestById",
			"refused start of disabled quest " .. tostring(id) .. ": " .. tostring(runtime.definition.disabledReason or "no reason documented"))
		return false
	end
	if runtime.status == "completed" or runtime.status == "failed" then
		-- Repeatable quests may be offered again once the definition's cooldown has elapsed.
		if not self:_canRestartFinishedQuest(runtime) then
			return false
		end
		self:resetQuestById(id)
		runtime = self:getRuntimeById(id) or runtime
	end
	local fieldsAvailable, fieldReason, surveyPlans = self:_isQuestFieldTargetAvailable(runtime, true)
	if not fieldsAvailable then
		runtime.lastAvailabilityReason = fieldReason or "required field target is unavailable"
		IAprintDebug("IAQuestManager.startQuestById",
			"quest " .. tostring(id) .. " not started: " .. tostring(runtime.lastAvailabilityReason))
		return false
	end
	if self.stateMachine ~= nil and type(self.stateMachine.startQuest) == "function" then
		-- R17: seed the bulk source silo before the run starts (idempotent, no payout).
		self:_seedQuestBulkSourceStock(runtime)
		local startContext = self:prepareRuntimeContext(context)
		startContext.questRuntime = runtime
		self:_publishQuestFieldState(runtime, startContext, true)
		local ok, started = IAsafeCall("IAQuestManager.startQuest",
			self.stateMachine.startQuest, self.stateMachine, runtime, startContext)
		if ok and started == true then
			if surveyPlans ~= nil and next(surveyPlans) ~= nil then
				runtime.questFieldSurvey = runtime.questFieldSurvey or {}
				for stepId, plan in pairs(surveyPlans) do
					runtime.questFieldSurvey[stepId] = plan
				end
			end
			runtime.lastAvailabilityReason = nil
			self:recordDailyQuestActivity(runtime, "start")
			return true
		end
		-- R16: refuse-and-record when a previously offered quest can no longer start (e.g. a
		-- fieldState/time condition turned false between the offer call and the accept).
		if ok then
			runtime.lastAvailabilityReason = "start conditions not met"
		else
			runtime.lastAvailabilityReason = "start condition check failed: " .. tostring(started)
		end
		IAprintDebug("IAQuestManager.startQuestById",
			"quest " .. tostring(id) .. " not started: " .. tostring(runtime.lastAvailabilityReason))
		return false
	end
	return false
end

--- Cached giver-fleet type map from the bundled scenario XML (the audit's resolution, reused so a
--- quest that requests a type the giver's fleet does not contain is never offered/started).
--- { [characterId] = { ["tractor"] = true, ["car"] = true, ... } } or nil when unavailable.
function IAQuestManager:_getCharacterVehicleTypes()
	if self._characterVehicleTypes ~= nil then
		return self._characterVehicleTypes
	end
	if IAQuestLint == nil or type(IAQuestLint.loadCharacterVehicleTypes) ~= "function" then
		return nil
	end
	local modDir = IANeighbours ~= nil and IANeighbours.dir or nil
	if modDir == nil then
		return nil
	end
	local ok, fleet = IAsafeCall("IAQuestManager.loadCharacterVehicleTypes",
		IAQuestLint.loadCharacterVehicleTypes, modDir)
	if ok and fleet ~= nil then
		self._characterVehicleTypes = fleet
		return fleet
	end
	return nil
end

--- Pre-flight availability check for a quest: every required fleet unit must be free, and every
--- `vehicleSource=character` spawn must actually exist in the giver's scenario fleet (a live-unit
--- lookup alone can pass on a map where a matching unit happens to exist elsewhere).
--- @return boolean ok, string|nil reason
function IAQuestManager:checkQuestAvailability(runtime)
	if runtime == nil then
		return false, "quest not found"
	end
	local fleets = self:_getCharacterVehicleTypes()
	if IAQuestPositionResolver ~= nil and type(IAQuestPositionResolver.findNeighbourVehicle) == "function" then
		for _, sel in ipairs(self:_collectQuestVehicleSelectors(runtime)) do
			-- 1) a free, materialized unit.
			local neighbour, ia = IAQuestPositionResolver.findNeighbourVehicle(sel.character, sel.vehicleType, sel.attachmentCategory, true)
			-- 2) R16: a unit the quest layer may release (the giver has it "in use" right now).
			--    The situation/attachment is ended at provisioning, so this must not suppress the
			--    offer — the old free-only gate refused exactly this case (marcus_repair_marathon).
			if ia == nil and type(IAQuestPositionResolver.findReleasableNeighbourVehicle) == "function" then
				local _, releasable = IAQuestPositionResolver.findReleasableNeighbourVehicle(sel.character, sel.vehicleType, sel.attachmentCategory)
				ia = releasable
			end
			-- 3) last resort: the scenario fleet contains the requested type but no live wrapper is
			--    materialized yet (load order / failed spawn). Provisioning re-spawns it. A unit that
			--    exists but is borrowed/reserved stays a refusal (the player really cannot get it).
			if ia == nil then
				-- A materialized unit that is borrowed by the player or reserved by another quest is
				-- a genuine refusal. A wrapper without an engine vehicle is not: provisioning
				-- re-spawns it (ensureSpawned), so the scenario fleet check below decides.
				local hasBlockingCandidate = false
				if type(IAQuestPositionResolver.findNeighbourVehicleCandidates) == "function" then
					for _, candidate in ipairs(IAQuestPositionResolver.findNeighbourVehicleCandidates(
						sel.character, sel.vehicleType, sel.attachmentCategory)) do
						local unit = candidate.ia
						if unit ~= nil and unit.vehicle ~= nil
							and (unit.isBorrowedByPlayer == true or unit.iaQuestReserved == true) then
							hasBlockingCandidate = true
							break
						end
					end
				end
				local fleet = fleets ~= nil and sel.character ~= nil and fleets[tostring(sel.character)] or nil
				local requestedType = sel.vehicleType ~= nil and string.lower(tostring(sel.vehicleType)) or nil
				if hasBlockingCandidate or fleet == nil or requestedType == nil or fleet[requestedType] ~= true then
					local label = sel.attachmentCategory or sel.vehicleType or tostring(sel.character or "?")
					return false, "required vehicle not available: " .. tostring(label)
				end
			end
		end
	end

	if fleets ~= nil and runtime.definition ~= nil and runtime.definition.steps ~= nil then
		for _, step in ipairs(runtime.definition.steps) do
			if step ~= nil and step.type == "spawn_vehicle" and step.vehicleSource ~= nil
				and string.lower(tostring(step.vehicleSource)) == "character" then
				local character = step.character
				if character == nil or character == "" then
					character = step.position ~= nil and step.position.character or nil
				end
				if character == nil or character == "" then
					character = runtime.definition.character
				end
				local requiredType = step.vehicleType
				if requiredType == nil or requiredType == "" then
					requiredType = step.position ~= nil and step.position.vehicleType or nil
				end
				if character ~= nil and character ~= "" and requiredType ~= nil and requiredType ~= "" then
					local fleet = fleets[tostring(character)]
					if fleet ~= nil and fleet[string.lower(tostring(requiredType))] ~= true then
						return false, "required vehicle not available: " .. tostring(requiredType)
							.. " (character " .. tostring(character) .. " has no such vehicle)"
					end
				end
			end
		end
	end
	return true, nil
end

--- Verify every authored field target against current field state without changing the resolver's
--- target/pose caches. Survey plans are only committed after an accepted start.
function IAQuestManager:_isQuestFieldTargetAvailable(runtime, prepareSurveyPlans)
	if runtime == nil or runtime.definition == nil then
		return true, nil, nil
	end
	local surveyPlans = nil
	for _, step in ipairs(runtime.definition.steps or {}) do
		if IAQuestFieldSurvey ~= nil and IAQuestFieldSurvey.isSampleStep(step) then
			if IAQuestFieldSurvey == nil or type(IAQuestFieldSurvey.checkStepAvailability) ~= "function" then
				return false, "field-sample availability validator is unavailable"
			end
			local ok, reason = IAQuestFieldSurvey.checkStepAvailability(step)
			if ok ~= true then
				return false, reason or ("field-sample step " .. tostring(step.id) .. " is unavailable")
			end
			if prepareSurveyPlans == true then
				local planOk, plan, planReason = IAsafeCall("IAQuestManager.createFieldSurveyPlan",
					IAQuestFieldSurvey.createPlanForStep, step, nil)
				if not planOk then
					return false, "field-sample step " .. tostring(step.id) .. " plan failed: " .. tostring(plan)
				end
				if plan == nil then
					return false, planReason or ("field-sample step " .. tostring(step.id) .. " could not be planned")
				end
				surveyPlans = surveyPlans or {}
				surveyPlans[step.id] = plan
			end
		elseif step ~= nil and step.position ~= nil and step.position.selector == "field" then
			if self.positionResolver == nil or type(self.positionResolver.resolve) ~= "function" then
				return false, "field position resolver is unavailable"
			end
			local ok, pose, reason = IAsafeCall("IAQuestManager.resolvePosition",
				self.positionResolver.resolve, self.positionResolver, step.position, {
				questRuntime = runtime,
				questStepId = step.id,
				fieldAvailabilityCheck = true,
			})
			if not ok or pose == nil then
				local detail = ok and reason or pose
				return false, "field step " .. tostring(step.id) .. " unavailable: " .. tostring(detail or "no matching field")
			end
		end
	end
	return true, nil, surveyPlans
end

--- Publish the quest's field state into a condition context. A quest-level <condition type="fieldState">
--- reads context.fieldState, but the condition has no field selector of its own; resolve the quest's
--- first `field` position step and publish the sampled growth-state NAME (e.g. "harvestReady") so the
--- evaluator's token normalization matches the authored "READY_TO_HARVEST". Nil-safe.
function IAQuestManager:_publishQuestFieldState(runtime, context, availabilityCheck)
	if runtime == nil or context == nil or context.fieldState ~= nil or self.positionResolver == nil then
		return context
	end
	for _, step in ipairs(runtime.definition ~= nil and runtime.definition.steps or {}) do
		if step ~= nil and step.position ~= nil and step.position.selector == "field" then
			local ok, pose = IAsafeCall("IAQuestManager.resolvePosition",
				self.positionResolver.resolve, self.positionResolver, step.position, {
				questRuntime = runtime,
				questStepId = step.id,
				fieldAvailabilityCheck = availabilityCheck == true,
			})
			if ok and pose ~= nil then
				local field = pose.field
				local fs = field ~= nil and (IAHelper_getFieldStateFresh and IAHelper_getFieldStateFresh(field) or (field.fieldState or field)) or nil
				local name = nil
				if fs ~= nil then
					if type(fs) == "string" then
						name = fs
					elseif type(getFruitTypeGrowthStateName) == "function" then
						local fruitIndex = tonumber(fs.fruitTypeIndex)
						local growthState = tonumber(fs.growthState) or tonumber(fs.growth)
						if fruitIndex ~= nil and growthState ~= nil then
							local okName, growthName = IAsafeCall("IAQuestManager.getGrowthStateName",
								getFruitTypeGrowthStateName, fruitIndex, growthState)
							if okName then
								name = growthName
							end
						end
					end
				end
				if name ~= nil then
					context.fieldState = name
					context.field = field
					return context
				end
			end
		end
	end
	return context
end

--- R17: the story says the goods are at the source silo, so the run SEEDS the source silo with the
--- requested fill type + amount when the quest is offered/started — a deterministic, idempotent
--- top-up into the silo's real `spec_silo` storages (the same helpers the load_bulk handler uses).
--- No money is paid for the seeded goods (the player is only rewarded through the quest reward).
--- The per-run seed record lives on the runtime (`questBulkSeedDone`, persisted by IAQuestSavegame),
--- so a save/reload never seeds twice. The stock gate runs AFTER this call.
--- @param IAQuestRuntime runtime
--- @return boolean ok, string|nil reason
function IAQuestManager:_seedQuestBulkSourceStock(runtime)
	if runtime == nil or runtime.definition == nil or self.positionResolver == nil then
		return true, nil
	end
	if IAQuestVehicleCondition == nil or type(IAQuestVehicleCondition.addSiloFillLevelForFillType) ~= "function" then
		return true, nil
	end
	runtime.questBulkSeedDone = runtime.questBulkSeedDone or {}
	-- Per-step diagnostics: why a source silo could not be seeded (surfaced by the R17 regression
	-- scenario quest_bulk_silo_seeding, so a silent seeding failure can never pass unnoticed).
	runtime.questBulkSeedDiag = runtime.questBulkSeedDiag or {}
	for _, step in ipairs(runtime.definition.steps or {}) do
		if step ~= nil and step.type == "load_bulk" and step.position ~= nil and step.position.selector ~= nil then
			local amount = tonumber(step.amount) or tonumber(step.minAmount)
			local record = runtime.questBulkSeedDone[step.id]
			if amount ~= nil and amount > 0 and record == nil then
				local okResolve, pose, resolveErr = IAsafeCall("IAQuestManager.resolvePosition",
					self.positionResolver.resolve, self.positionResolver, step.position, {
					questRuntime = runtime,
					questStepId = step.id,
				})
				local silo = okResolve and pose ~= nil and (pose.silo or pose.place) or nil
				local fillTypeIndex = IAQuestVehicleCondition.resolveFillTypeIndex(step.fillType)
				if silo ~= nil and silo.spec_silo ~= nil and fillTypeIndex ~= nil then
					local level = IAQuestVehicleCondition.getSiloFillLevelForFillType(silo, fillTypeIndex) or 0
					local added = 0
					if level < amount then
						added = amount - level
						IAQuestVehicleCondition.addSiloFillLevelForFillType(silo, fillTypeIndex, added)
					end
					local after = IAQuestVehicleCondition.getSiloFillLevelForFillType(silo, fillTypeIndex) or level
					runtime.questBulkSeedDone[step.id] = {
						uniqueId = silo.uniqueId,
						fillType = tostring(step.fillType or ""),
						amount = amount,
						added = added,
						levelAfter = after,
						displayName = pose ~= nil and pose.displayName or nil,
					}
					runtime.questBulkSeedDiag[step.id] = string.format("seeded %.0f/%.0f L (now %.0f L)",
						added, amount, after)
					if added > 0 then
						IAprintDebug("IAQuestManager:_seedQuestBulkSourceStock", string.format(
							"IAQuestManager: seeded source silo for quest '%s' step '%s' with %.0f L %s (now %.0f L)",
							tostring(runtime.id), tostring(step.id), added, tostring(step.fillType), after))
					end
				else
					local reason
					if not okResolve then
						reason = "resolve error: " .. tostring(pose)
					elseif pose == nil then
						reason = "unresolvable: " .. tostring(resolveErr)
					elseif silo == nil then
						reason = "no silo in resolved pose"
					elseif silo.spec_silo == nil then
						reason = "silo has no spec_silo (" .. tostring(silo.configFileName or silo.uniqueId) .. ")"
					else
						reason = "unknown fillType '" .. tostring(step.fillType) .. "'"
					end
					runtime.questBulkSeedDiag[step.id] = reason
					runtime.questBulkSeedReported = runtime.questBulkSeedReported or {}
					if runtime.questBulkSeedReported[step.id] ~= true then
						runtime.questBulkSeedReported[step.id] = true
						IAprintConsole("IAQuestManager:_seedQuestBulkSourceStock", string.format(
							"IAQuestManager: cannot seed source silo for quest '%s' step '%s': %s",
							tostring(runtime.id), tostring(step.id), tostring(reason)))
					end
				end
			elseif record == nil then
				runtime.questBulkSeedDiag[step.id] = "load_bulk step without a usable <amount>/<position>"
			end
		end
	end
	return true, nil
end

--- R16 source-stock gate: every `load_bulk` step must resolve a source silo that currently holds
--- at least <amount> (or <minAmount>) litres of <fillType>. An empty/insufficient source silo means
--- the player could never load the goods, so the quest is not offered (and the reason is recorded
--- on the runtime for logs/tests). Resolved with the production silo resolver, deterministically.
--- @return boolean ok, string|nil reason
function IAQuestManager:_isQuestBulkSourceStockAvailable(runtime)
	if runtime == nil or runtime.definition == nil or self.positionResolver == nil then
		return true, nil
	end
	for _, step in ipairs(runtime.definition.steps or {}) do
		if step ~= nil and step.type == "load_bulk" then
			local amount = tonumber(step.amount) or tonumber(step.minAmount)
			if amount == nil or amount <= 0 or step.position == nil or step.position.selector == nil then
				return true, nil -- authoring defects are the audit's job, not a runtime stock gate
			end
			local ok, pose = IAsafeCall("IAQuestManager.resolvePosition",
				self.positionResolver.resolve, self.positionResolver, step.position, {
				questRuntime = runtime,
				questStepId = step.id,
			})
			if not ok or pose == nil then
				return false, "source silo unresolvable for step " .. tostring(step.id)
			end
			local silo = pose.silo or pose.place
			local fillTypeIndex = IAQuestVehicleCondition ~= nil and IAQuestVehicleCondition.resolveFillTypeIndex(step.fillType) or nil
			if silo == nil or silo.spec_silo == nil or fillTypeIndex == nil then
				return true, nil -- cannot verify (e.g. official unloading source without spec_silo); do not block
			end
			local level = IAQuestVehicleCondition.getSiloFillLevelForFillType(silo, fillTypeIndex)
			if level == nil then
				return false, "source silo has no measurable stock for " .. tostring(step.fillType)
			end
			if level < amount then
				return false, "source silo stock insufficient (" .. tostring(level) .. " L < " .. tostring(amount) .. " L) for " .. tostring(step.fillType)
			end
		end
	end
	return true, nil
end

--- Relationship level of a character id (resolved through IANeighbours when available). The
--- character lookup is intentionally nil-safe: without a neighbour instance the level is unknown.
--- @param string|number characterId
--- @return number|nil relationshipLevel (nil = unknown)
function IAQuestManager:_getCharacterRelationshipLevel(characterId)
	if characterId == nil then
		return nil
	end
	local neighbours = nil
	if self.owner ~= nil then
		neighbours = self.owner.neighbours
	end
	if neighbours == nil and IANeighbours ~= nil then
		neighbours = IANeighbours.neighbours
	end
	if neighbours == nil then
		return nil
	end
	for _, neighbour in pairs(neighbours) do
		if neighbour ~= nil and tostring(neighbour.id) == tostring(characterId) then
			return tonumber(neighbour.relationshipLevel) or 1
		end
	end
	return nil
end

--- True when the quest's minimum relationship level is met by the given character (offer gate).
--- Without a neighbour instance the level cannot be proven, so only level-1 quests unlock.
--- @param runtime IAQuestRuntime
--- @param characterId string|number|nil (nil = the quest's own giver)
--- @return boolean
function IAQuestManager:isQuestUnlockedForCharacter(id, characterId)
	local runtime = self:getRuntimeById(id)
	if runtime == nil then
		return false
	end
	local def = runtime.definition
	local required = def ~= nil and (tonumber(def.minRelationshipLevel) or 1) or 1
	if required <= 1 then
		return true
	end
	local charId = characterId
	if charId == nil then
		charId = def ~= nil and def.character or nil
	end
	local current = self:_getCharacterRelationshipLevel(charId)
	if current == nil then
		return false
	end
	return current >= required
end

--- In-game day key for the daily quest budget ("year_month_dayInPeriod", same format as
--- IAGameLoopHelper:getCallScheduleDayKey). Prefers the game-loop helper and falls back to the
--- live environment calendar; nil when the environment is unavailable (headless/tests).
--- @return string|nil
function IAQuestManager:getQuestDayKey()
	local helper = self.gameLoopHelper
	if helper == nil and self.owner ~= nil then
		helper = self.owner.gameLoopHelper
	end
	if helper == nil and IANeighbours ~= nil then
		helper = IANeighbours.gameLoopHelper
	end
	if helper ~= nil and type(helper.getCallScheduleDayKey) == "function" then
		local ok, key = IAsafeCall("IAQuestManager.getCallScheduleDayKey",
			helper.getCallScheduleDayKey, helper)
		if ok and key ~= nil then
			return key
		end
	end
	-- Fallback: own calculation from g_currentMission.environment, same format as the helper.
	if getEnvironmentYearMonthDayInPeriod ~= nil then
		local ok, y, m, d = IAsafeCall("IAQuestManager.getEnvironmentYearMonthDayInPeriod",
			getEnvironmentYearMonthDayInPeriod)
		if ok and y ~= nil and m ~= nil and d ~= nil then
			return tostring(y) .. "_" .. tostring(m) .. "_" .. tostring(d)
		end
	end
	if g_currentMission ~= nil and g_currentMission.environment ~= nil then
		local env = g_currentMission.environment
		local y = env.currentYear
		local m = nil
		if getEnvironmentMonth1to12 ~= nil then
			local okMonth, month = IAsafeCall("IAQuestManager.getCurrentMonth", getEnvironmentMonth1to12)
			if okMonth then
				m = month
			end
		end
		local d = env.currentDayInPeriod
		if y ~= nil and m ~= nil and d ~= nil then
			return tostring(y) .. "_" .. tostring(m) .. "_" .. tostring(d)
		end
	end
	IAprintDebug("IAQuestManager.getQuestDayKey()", "no in-game day key available (environment missing)")
	return nil
end

--- Resets the daily activity block when the in-game day changed. A missing day key leaves the
--- current block untouched (fail-open gating, see isDailyQuestBudgetAvailable).
--- @return table questDailyActivity
function IAQuestManager:_ensureQuestDailyActivity()
	if self.questDailyActivity == nil then
		self.questDailyActivity = { dayKey = nil, total = 0, byCharacter = {}, quests = {} }
	end
	local activity = self.questDailyActivity
	if activity.byCharacter == nil then
		activity.byCharacter = {}
	end
	if activity.quests == nil then
		activity.quests = {}
	end
	local dayKey = self:getQuestDayKey()
	if dayKey == nil then
		return activity
	end
	if activity.dayKey ~= dayKey then
		activity.dayKey = dayKey
		activity.total = 0
		activity.byCharacter = {}
		activity.quests = {}
	end
	return activity
end

--- True while an internal force-start context is active (console/debug forceStartQuestById).
--- The force path must keep working regardless of the daily budget; it still records the activity.
--- @return boolean
function IAQuestManager:_isForceQuestStartContext()
	return self._forceQuestStartContext == true
end

--- Count a started or completed quest against the daily budget exactly once per quest and day.
--- Start and completion share the same per-quest set, so "started yesterday, completed today"
--- blocks the character today while a same-day start+completion does not count twice.
--- @param runtime IAQuestRuntime
--- @param string reason "start" | "force_start" | "completed"
--- @return boolean countedNow true when this call increased the budget
function IAQuestManager:recordDailyQuestActivity(runtime, reason)
	if runtime == nil then
		return false
	end
	local questId = runtime.id
	if questId == nil and runtime.definition ~= nil then
		questId = runtime.definition.id
	end
	if questId == nil then
		return false
	end
	local dayKey = self:getQuestDayKey()
	if dayKey == nil then
		IAprintDebug("IAQuestManager.recordDailyQuestActivity()",
			"no day key available, quest " .. tostring(questId) .. " not counted (fail-open)")
		return false
	end
	local activity = self:_ensureQuestDailyActivity()
	if activity.quests == nil then
		activity.quests = {}
	end
	if activity.quests[tostring(questId)] then
		return false
	end
	local characterId = runtime.definition ~= nil and runtime.definition.character or nil
	activity.quests[tostring(questId)] = true
	activity.total = (tonumber(activity.total) or 0) + 1
	if characterId ~= nil then
		if activity.byCharacter == nil then
			activity.byCharacter = {}
		end
		local charKey = tostring(characterId)
		activity.byCharacter[charKey] = (tonumber(activity.byCharacter[charKey]) or 0) + 1
	end
	IAprintDebug("IAQuestManager.recordDailyQuestActivity()", string.format(
		"quest %s counted for day %s (reason=%s, character=%s, characterTotal=%s, dayTotal=%s)",
		tostring(questId), tostring(activity.dayKey), tostring(reason or "?"), tostring(characterId or "?"),
		tostring(activity.byCharacter ~= nil and activity.byCharacter[tostring(characterId or "")] or 0),
		tostring(activity.total)))
	return true
end

--- True when the character may still start/receive a quest today. Fails open when the day key is
--- unavailable (headless/tests) and blocks when either cap is reached.
--- @param characterId string|number|nil
--- @return boolean
function IAQuestManager:isDailyQuestBudgetAvailable(characterId)
	local dayKey = self:getQuestDayKey()
	if dayKey == nil then
		IAprintDebug("IAQuestManager.isDailyQuestBudgetAvailable()",
			"no day key available, budget check fails open (character=" .. tostring(characterId or "?") .. ")")
		return true
	end
	local activity = self:_ensureQuestDailyActivity()
	local charKey = characterId ~= nil and tostring(characterId) or nil
	local charCount = charKey ~= nil and (tonumber(activity.byCharacter[charKey]) or 0) or 0
	local total = tonumber(activity.total) or 0
	if charCount >= IAQuestManager.QUEST_DAILY_PER_CHARACTER or total >= IAQuestManager.QUEST_DAILY_TOTAL then
		IAprintDebug("IAQuestManager.isDailyQuestBudgetAvailable()", string.format(
			"daily quest budget blocked (character=%s, day=%s, characterCount=%s/%s, dayTotal=%s/%s)",
			tostring(characterId or "?"), tostring(activity.dayKey), tostring(charCount),
			tostring(IAQuestManager.QUEST_DAILY_PER_CHARACTER), tostring(total),
			tostring(IAQuestManager.QUEST_DAILY_TOTAL)))
		return false
	end
	return true
end

--- Copy of the current daily budget state for logs/tests.
--- @return table { dayKey = string|nil, total = number, byCharacter = { [charId] = number } }
function IAQuestManager:getDailyQuestBudgetState()
	local activity = self:_ensureQuestDailyActivity()
	local byCharacter = {}
	for charId, count in pairs(activity.byCharacter or {}) do
		byCharacter[tostring(charId)] = tonumber(count) or 0
	end
	return {
		dayKey = activity.dayKey,
		total = tonumber(activity.total) or 0,
		byCharacter = byCharacter,
	}
end

--- Adopt a daily budget block restored from IAQuestSavegame. Only applied when the savegame
--- actually contains a day key; older savegames keep the manager's fresh block.
--- @param saved table { dayKey = string|nil, total = number|nil, byCharacter = table|nil, quests = table|nil }
--- @return boolean restored true when the saved block was adopted
function IAQuestManager:restoreDailyQuestActivity(saved)
	if saved == nil or saved.dayKey == nil then
		return false
	end
	local activity = self:_ensureQuestDailyActivity()
	activity.dayKey = saved.dayKey
	activity.total = tonumber(saved.total) or 0
	activity.byCharacter = {}
	for charId, count in pairs(saved.byCharacter or {}) do
		activity.byCharacter[tostring(charId)] = tonumber(count) or 0
	end
	activity.quests = {}
	for questId in pairs(saved.quests or {}) do
		activity.quests[tostring(questId)] = true
	end
	return true
end

--- Every quest whose giver matches the neighbour and whose relationship gate is open. Sorted
--- by minRelationshipLevel (ascending) so the natural offer order follows the level ladder.
--- @param neighbour table IANeighbour instance
--- @return table list of IAQuestRuntime
function IAQuestManager:getOfferableQuestsForNeighbour(neighbour)
	local result = {}
	if neighbour == nil then
		return result
	end
	local characterId = neighbour.id
	if not self:isDailyQuestBudgetAvailable(characterId) then
		return result
	end
	for _, runtime in ipairs(self:getQuestRuntimes()) do
		if runtime ~= nil and runtime.definition ~= nil
			and runtime.definition.disabled ~= true
			and tostring(runtime.definition.character) == tostring(characterId)
			and self:isQuestUnlockedForCharacter(runtime.id, characterId) then
			table.insert(result, runtime)
		end
	end
	table.sort(result, function(a, b)
		local la = a.definition ~= nil and (tonumber(a.definition.minRelationshipLevel) or 1) or 1
		local lb = b.definition ~= nil and (tonumber(b.definition.minRelationshipLevel) or 1) or 1
		if la == lb then
			return tostring(a.id) < tostring(b.id)
		end
		return la < lb
	end)
	return result
end

--- Public helper for triggers (e.g. smalltalk) to decide whether a quest can be offered.
--- Mirrors the actual start path (`startQuestById`): the quest must exist, must not be running, and if
--- finished it is only offerable again when repeatable and its cooldown has elapsed; its required
--- vehicles must be free, its relationship gate must be open and its quest-level start conditions
--- must be met right now.
--- @param string|number id quest id
--- @param string|number|nil characterId optional character context (defaults to the quest giver)
--- @return boolean
function IAQuestManager:isQuestStartable(id, characterId)
	local runtime = self:getRuntimeById(id)
	if runtime == nil then
		return false
	end
	if runtime.definition ~= nil and runtime.definition.disabled == true then
		return false
	end
	-- Daily budget gate. The force-start context (console/debug) bypasses it so the developer
	-- command keeps working; forceStartQuestById still records the activity.
	if not self:_isForceQuestStartContext() then
		local budgetCharacterId = runtime.definition ~= nil and runtime.definition.character or characterId
		if not self:isDailyQuestBudgetAvailable(budgetCharacterId) then
			return false
		end
	end
	if not self:isQuestUnlockedForCharacter(id, characterId) then
		return false
	end
	if runtime.status == "active" then
		return false
	end
	if runtime.status == "completed" or runtime.status == "failed" then
		if not self:_canRestartFinishedQuest(runtime) then
			return false
		end
	end
	local ok = self:checkQuestAvailability(runtime)
	if ok ~= true then
		return false
	end
	-- Fieldwork quests need a resolvable field right now (correct crop + growth state). Without it
	-- the player would be sent to a job that cannot be done, so the quest is not offerable.
	local fieldsAvailable, fieldReason = self:_isQuestFieldTargetAvailable(runtime)
	if not fieldsAvailable then
		runtime.lastAvailabilityReason = fieldReason or "required field target is unavailable"
		IAprintDebug("IAQuestManager.isQuestStartable",
			"quest " .. tostring(id) .. " not offered: " .. tostring(runtime.lastAvailabilityReason))
		return false
	end
	-- R17: the story places the goods at the source silo — seed it first (idempotent) so the stock
	-- gate below only catches a *genuinely* unplayable quest (e.g. no source silo on the map).
	self:_seedQuestBulkSourceStock(runtime)
	-- R16 source-stock gate: a bulk quest whose source silo is empty/insufficient cannot be played,
	-- so it is not offered. The reason is recorded for logs and tests.
	local stockOk, stockReason = self:_isQuestBulkSourceStockAvailable(runtime)
	if not stockOk then
		runtime.lastAvailabilityReason = stockReason
		IAprintDebug("IAQuestManager.isQuestStartable",
			"quest " .. tostring(id) .. " not offered: " .. tostring(stockReason))
		return false
	end
	if self.stateMachine ~= nil and type(self.stateMachine.checkStartConditions) == "function" then
		local startContext = self:prepareRuntimeContext({})
		startContext.questRuntime = runtime
		if runtime.definition ~= nil then
			startContext.relationshipLevel = self:_getCharacterRelationshipLevel(runtime.definition.character)
		end
		-- A quest-level <condition type="fieldState"> needs the resolved field's growth-state name.
		self:_publishQuestFieldState(runtime, startContext, true)
		local conditionsOk, result = IAsafeCall("IAQuestManager.checkStartConditions",
			self.stateMachine.checkStartConditions, self.stateMachine, runtime, startContext)
		if not conditionsOk or result ~= true then
			return false
		end
	end
	return true
end

--- Force-start a quest by id, bypassing start conditions (for console/testing).
--- @return boolean ok, string|nil error
function IAQuestManager:forceStartQuestById(id)
	local previousForce = self._forceQuestStartContext
	self._forceQuestStartContext = true
	local callOk, ok, err = IAsafeCall("IAQuestManager.forceStartQuestById",
		self._forceStartQuestByIdImpl, self, id)
	self._forceQuestStartContext = previousForce
	if not callOk then
		error(ok, 0)
	end
	return ok, err
end

function IAQuestManager:_forceStartQuestByIdImpl(id)
	local runtime = self:getRuntimeById(id)
	if runtime == nil then
		return false, "quest not found: " .. tostring(id)
	end
	if runtime.definition ~= nil and runtime.definition.disabled == true then
		local reason = runtime.definition.disabledReason or "no reason documented"
		IAprintDebug("IAQuestManager.forceStartQuestById",
			"refused force start of disabled quest " .. tostring(id) .. ": " .. tostring(reason))
		return false, "quest is disabled: " .. tostring(reason)
	end
	if runtime.status == "completed" or runtime.status == "failed" then
		-- Console/live-test override bypasses the cooldown but still requires repeatable.
		if not self:_isRepeatable(runtime) then
			return false, "quest already " .. runtime.status .. " (reset first)"
		end
		self:resetQuestById(id)
		runtime = self:getRuntimeById(id) or runtime
	end
	local okAvailability, reason = self:checkQuestAvailability(runtime)
	if not okAvailability then
		return false, reason
	end
	-- R17: seed the bulk source silo before the stock gate (idempotent, no payout).
	self:_seedQuestBulkSourceStock(runtime)
	local stockOk, stockReason = self:_isQuestBulkSourceStockAvailable(runtime)
	if not stockOk then
		runtime.lastAvailabilityReason = stockReason
		return false, stockReason
	end
	if runtime.status == "not_started" then
		runtime.status = "available"
	end
	local ok = false
	if type(runtime.activate) == "function" then
		ok = runtime:activate()
	else
		runtime.status = "active"
		ok = true
	end
	if ok then
		self:_prepareFreshQuestActivation(runtime, self._lastContext)
		-- Console/tests use this path; the forced start counts against the daily budget too.
		self:recordDailyQuestActivity(runtime, "force_start")
	end
	return ok, nil
end

--- Abort an active quest because its mirrored contract was cancelled (or failed) in the standard
--- contracts menu — the reverse of `_syncQuestMission`. The engine only reports the abort; the
--- consequence stays in the quest system: the run fails like a missed time limit (relationship
--- penalty, cleanup, no reward) and `_syncQuestMission` releases the finished contract.
--- @param string|number id quest runtime id
--- @param string|nil reason recorded as runtime.lastFailureReason
--- @return boolean true when this call aborted an active run
function IAQuestManager:failQuestFromContract(id, reason)
	local runtime = self:getRuntimeById(id)
	if runtime == nil or runtime.status ~= "active" then
		return false
	end
	local failReason = reason or "contract cancelled"
	if self.stateMachine ~= nil and type(self.stateMachine.failQuest) == "function" then
		self.stateMachine:failQuest(runtime, failReason)
	else
		runtime.status = "failed"
		runtime.lastFailureReason = failReason
		runtime.failedAt = getMissionTime()
	end
	if self.rewards ~= nil and type(self.rewards.applyTimeLimitPenalty) == "function" then
		self.rewards:applyTimeLimitPenalty(runtime)
	end
	IAprintDebug("IAQuestManager.failQuestFromContract()",
		"quest " .. tostring(runtime.id or "?") .. " active -> failed (" .. tostring(failReason) .. ") via contract")
	self:_notifyRuntimeStateChange(runtime, "active")
	return true
end

--- Fail an active run because its gameplay can no longer be provided (e.g. the quest's fieldwork
--- contract could not be created and retries were exhausted). Unlike failQuestFromContract this
--- does not apply the relationship penalty — the player did not cancel or miss a deadline.
--- @param IAQuestRuntime runtime
--- @param string|nil reason recorded as runtime.lastFailureReason
--- @return boolean true when this call failed an active run
function IAQuestManager:failQuestUnavailable(runtime, reason)
	if runtime == nil or runtime.status ~= "active" then
		return false
	end
	local failReason = reason or "quest unavailable"
	if self.stateMachine ~= nil and type(self.stateMachine.failQuest) == "function" then
		self.stateMachine:failQuest(runtime, failReason)
	else
		runtime.status = "failed"
		runtime.lastFailureReason = failReason
		runtime.failedAt = getMissionTime()
	end
	IAprintDebug("IAQuestManager.failQuestUnavailable()",
		"quest " .. tostring(runtime.id or "?") .. " active -> failed (" .. tostring(failReason) .. ")")
	self:_notifyRuntimeStateChange(runtime, "active")
	return true
end

--- Reset a quest runtime back to not_started (clears progress/timestamps).
--- @return boolean ok, string|nil error
function IAQuestManager:resetQuestById(id)
	local runtime = self:getRuntimeById(id)
	if runtime == nil then
		return false, "quest not found: " .. tostring(id)
	end
	runtime.status = "not_started"
	runtime.startedAt = nil
	runtime.completedAt = nil
	runtime.failedAt = nil
	runtime.lastFailureReason = nil
	runtime.currentStepIndex = 0
	runtime.currentStepId = nil
	runtime.rewardApplied = nil
	runtime.questPlaceCache = nil
	runtime.questShopSpawnBasePose = nil
	runtime.questFieldCache = nil
	runtime.questFieldPoseCache = nil
	runtime.questFieldworkDone = nil
	runtime.questFieldworkMission = nil
	runtime.questFieldworkAttempts = nil
	runtime.questFieldworkAbandoned = nil
	runtime.questFieldworkFarmlandId = nil
	runtime.startedAtGameHours = nil
	runtime.finishedAtGameHours = nil
	runtime.finishedCooldownMonths = nil
	runtime.questVehicleConditionSeeded = nil
	runtime.completionConversationDone = nil
	runtime.completionConversation = nil
	runtime.questBulkState = nil
	runtime.questCheckStart = nil
	runtime.questVehicleMarkerArrived = nil
	-- R23 M5: repair-cost reimbursement snapshots are per-run. Dropping them re-arms the next run
	-- with a fresh pre-repair snapshot (refunded=false), so the repair is reimbursed once per run
	-- instead of once per savegame.
	runtime.questRepairPriceByStep = nil
	runtime.questSavedRepairPriceSnapshots = nil
	-- R24 M9: the place-occupancy guard counters are per-run.
	runtime._questPlaceOccGuard = nil
	-- R24 M9: the last step objective shown in the side notification bar (see _getQuestObjective).
	runtime.questLastStepObjective = nil
	if type(runtime._syncDefinitionStepStates) == "function" then
		runtime:_syncDefinitionStepStates()
	else
		runtime.stepStates = {}
	end
	self:_clearQuestReservation(runtime)
	self:_releaseQuestPlaces(runtime)
	self:_releaseQuestMeeting(runtime, nil)
	self:_releaseQuestItems(runtime, "reset")
	self:_releaseQuestSiloAccess(runtime)
	self:_beginQuestVehicleRestore(runtime)
	-- R17: a reset releases every borrowed unit immediately (same path as cancel/fail).
	local _, borrowCleanupSucceeded = self:_releaseAllQuestBorrows(runtime, "reset")
	if borrowCleanupSucceeded then
		runtime.questBorrowCleanupAt = nil
	end
	-- R24 M9: a reset starts a fresh run; the demo-machine linger of the previous run is over.
	runtime.questDemoVehicleLingerUntil = nil
	-- A fresh run seeds its bulk source silos again (see IAQuestManager:_seedQuestBulkSourceStock).
	runtime.questBulkSeedDone = nil
	runtime.questBulkSeedDiag = nil
	runtime.questBulkSeedReported = nil
	-- ... and re-rolls its random demo-machine pick (per-run seed).
	runtime.questVehiclePickSeed = nil
	-- A reset starts a fresh run, so the reward may be granted again on the next completion.
	if self.rewards ~= nil and type(self.rewards.resetQuest) == "function" then
		self.rewards:resetQuest(runtime.id or (runtime.definition ~= nil and runtime.definition.id))
	end
	self:_syncOwnerRuntimes()
	self:_syncQuestHud(runtime)
	self:_syncQuestMission(runtime)
	self:_syncQuestMapHotspot(runtime)
	-- R15 D2: a reset run has no provisioned vehicles anymore; drop its vehicle marker.
	self:_syncQuestVehicleMarkers(runtime, self._lastContext)
	return true, nil
end

function IAQuestManager:syncFromSavegame()
	if self.owner ~= nil and self.owner.questSavegame ~= nil and type(self.owner.questSavegame.load) == "function" then
		self.owner.questSavegame:load(self:getQuestRuntimes())
	end
	self._placeRestorePending = true
	self:_tryRestoreQuestPlaces()
	self:_syncOwnerRuntimes()
	return self.runtimes
end

function IAQuestManager:onSave()
	if self.owner ~= nil and self.owner.questSavegame ~= nil and type(self.owner.questSavegame.save) == "function" then
		self.owner.questSavegame:save(self:getQuestRuntimes())
	end
	self:_syncOwnerRuntimes()
	return true
end

function IAQuestManager:onLoad()
	return self:syncFromSavegame()
end

return IAQuestManager
