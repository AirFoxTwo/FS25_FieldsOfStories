--
-- FS25 - InteractiveNeighbours - Quest Mission (contract bridge)
--
-- @Interface: 1.0.0.0
-- @Author: AirFoxTwo
-- @Date: 04.10.2026
-- @Version: 1.0.0.0
-- Represents an accepted quest as a field-independent entry in the vanilla
-- mission/contract system (MissionManager). The engine never generates this type
-- (tryGenerateMission returns nil) and the contracts menu never accepts it
-- (installContractsAcceptGuard) — a mission instance is registered and started only
-- when IAQuestManager reports the quest runtime as active, i.e. after the smalltalk
-- conversation entry (startQuest) or the iaStartQuest console command accepted it.
-- The vanilla top-right contract progress bar is suppressed in update() so the quest's
-- own "Quest" side notification bar (IAQuestManager._syncQuestHud) is the only one.
-- The bridge works in both directions: finish() forwards an engine-side abort (contract
-- cancelled from the contracts menu) to IAQuestManager:failQuestFromContract so a quest
-- never outlives its contract.

IAQuestMission = {}
IAQuestMission.NAME = "iaQuestMission"
IAQuestMission.MAX_NUM_INSTANCES = 32

--- Contracts overview preview: a moved target is only re-positioned beyond this distance (metres),
--- so the per-frame sync stays a pure comparison while the marker still follows the player.
IAQuestMission.PREVIEW_MOVE_EPSILON = 0.5
--- World radius of the preview ring (same scale as the HUD quest marker).
IAQuestMission.PREVIEW_HOTSPOT_RADIUS = 45

local IAQuestMission_mt = Class(IAQuestMission, AbstractMission)
InitObjectClass(IAQuestMission, "IAQuestMission")

--- Field-independent contracts report the neutral farmland id the contracts GUI expects (0).
local function iaQuestMissionNoOwnerFarmId()
	if FarmlandManager ~= nil and FarmlandManager.NO_OWNER_FARM_ID ~= nil then
		return FarmlandManager.NO_OWNER_FARM_ID
	end
	return 0
end

--- i18n lookup tolerant of a missing g_i18n (unit tests / early load).
local function iaQuestMissionText(key, fallback)
	if g_i18n ~= nil and type(g_i18n.getText) == "function" then
		local ok, text = IAsafeCall("IAQuestMission.getLocalizedText", g_i18n.getText, g_i18n, key)
		if ok and text ~= nil and text ~= "" then
			return text
		end
	end
	return fallback
end

--- Live IAQuestManager instance (held by IANeighbours), or nil before the map is loaded.
local function iaQuestMissionManager()
	if IANeighbours ~= nil and IANeighbours.questManager ~= nil then
		return IANeighbours.questManager
	end
	return nil
end

--- Quest giver neighbour (definition character id), or nil.
function IAQuestMission.getNeighbour(runtime)
	local definition = runtime ~= nil and runtime.definition or nil
	local characterId = definition ~= nil and definition.character or nil
	if characterId == nil or IANeighbours == nil or IANeighbours.neighbours == nil then
		return nil
	end
	for _, neighbour in pairs(IANeighbours.neighbours) do
		if neighbour ~= nil and not neighbour.isDeleted
			and tostring(neighbour.id) == tostring(characterId) then
			return neighbour
		end
	end
	return nil
end

--- Display name of the quest giver (definition character id), falling back to a label.
function IAQuestMission.getCharacterName(runtime)
	local neighbour = IAQuestMission.getNeighbour(runtime)
	if neighbour ~= nil and neighbour.name ~= nil and neighbour.name ~= "" then
		return tostring(neighbour.name)
	end
	local definition = runtime ~= nil and runtime.definition or nil
	local characterId = definition ~= nil and definition.character or nil
	if characterId ~= nil and tostring(characterId) ~= "" then
		local template = iaQuestMissionText("ia_quest_character_fallback", "Charakter %s")
		local ok, formatted = IAsafeCall("IAQuestMission.formatCharacterFallback",
			string.format, template, tostring(characterId))
		if ok and formatted ~= nil then
			return formatted
		end
		return "Charakter " .. tostring(characterId)
	end
	return iaQuestMissionText("ia_quest_unknown_giver", "Unbekannt")
end

--- Contract title: "Quest für <character>" (see ia_quest_mission_title).
function IAQuestMission.formatTitle(characterName)
	local template = iaQuestMissionText("ia_quest_mission_title", "Quest für %s")
	local ok, title = IAsafeCall("IAQuestMission.formatMissionTitle",
		string.format, template, characterName)
	if ok and title ~= nil then
		return title
	end
	return tostring(characterName)
end

function IAQuestMission.buildTitle(runtime)
	return IAQuestMission.formatTitle(IAQuestMission.getCharacterName(runtime))
end

function IAQuestMission.getStepDisplayName(runtime, step)
	if step == nil then
		return nil
	end
	if step.name ~= nil and step.name ~= "" then
		local name = tostring(step.name)
		local hasBorrowedUnit = runtime ~= nil and (runtime.questBorrowedVehicle ~= nil
			or (type(runtime.questBorrowedVehicles) == "table" and #runtime.questBorrowedVehicles > 0))
		local requiresExit = step.requirePlayerExit == true or step.leaveVehicleRequired == true
		local borrowedReturn = step.type == "park_vehicle" and IAQuestBorrowReturn ~= nil
			and type(IAQuestBorrowReturn.isReturnStep) == "function"
			and IAQuestBorrowReturn.isReturnStep(step) and hasBorrowedUnit
		if step.type == "park_vehicle" and (requiresExit or borrowedReturn) then
			local exitLabel = iaQuestMissionText("ia_quest_exit_vehicle", "exit")
			if exitLabel == "ia_quest_exit_vehicle" then
				exitLabel = "exit"
			end
			return name .. " (" .. tostring(exitLabel) .. ")"
		end
		return name
	end
	return step.id ~= nil and tostring(step.id) or nil
end

--- Current objective text (step name), or nil when the quest has no visible step.
function IAQuestMission.computeObjective(runtime)
	local step = nil
	if runtime ~= nil and type(runtime.getCurrentStep) == "function" then
		step = runtime:getCurrentStep()
	end
	local stepName = IAQuestMission.getStepDisplayName(runtime, step)
	if stepName ~= nil then
		return stepName
	end
	local definition = runtime ~= nil and runtime.definition or nil
	if definition ~= nil and definition.description ~= nil and definition.description ~= "" then
		return tostring(definition.description)
	end
	return nil
end

--- Fraction of completed steps (1 when every step is done or the quest has no steps).
function IAQuestMission.computeCompletion(runtime)
	if runtime == nil or runtime.definition == nil or runtime.definition.steps == nil then
		return 0
	end
	local total = #runtime.definition.steps
	if total == 0 then
		return 1
	end
	local done = 0
	for _, state in pairs(runtime.stepStates or {}) do
		if state == "completed" then
			done = done + 1
		end
	end
	if done >= total then
		return 1
	end
	return done / total
end

--- Numeric financial reward from the quest definition (0 when none). Paid via the mission
--- system on payout (see releaseForRuntime), so it is not granted manually by IAQuestRewards.
function IAQuestMission.getMoneyReward(runtime)
	local definition = runtime ~= nil and runtime.definition or nil
	local reward = definition ~= nil and (definition.reward or definition.rewards) or nil
	if type(reward) ~= "table" then
		return 0
	end
	local amount = reward.money
	if amount == nil then amount = reward.amount end
	if amount == nil then amount = reward.cash end
	return tonumber(amount) or 0
end

--- Relationship points granted on completion (nil when the definition has none).
function IAQuestMission.getRelationshipReward(runtime)
	local definition = runtime ~= nil and runtime.definition or nil
	local reward = definition ~= nil and (definition.reward or definition.rewards) or nil
	if type(reward) ~= "table" then
		return nil
	end
	local points = tonumber(reward.relationship)
	if points == nil or points == 0 then
		return nil
	end
	return points
end

--- Current/total step numbers (1-based) for the mission view, or nil when the quest has no steps.
--- @return number|nil current, number|nil total
function IAQuestMission.getStepProgress(runtime)
	if runtime == nil or runtime.definition == nil or runtime.definition.steps == nil then
		return nil, nil
	end
	local total = #runtime.definition.steps
	if total <= 0 then
		return nil, nil
	end
	-- Count COMPLETED steps, not the current step index: after finishing step 1 of 2 the index
	-- is already 2, which would read "2 / 2" although only one step is done.
	local done = 0
	for _, state in pairs(runtime.stepStates or {}) do
		if state == "completed" then
			done = done + 1
		end
	end
	if runtime.status == "completed" then
		done = total
	end
	if done < 0 then
		done = 0
	end
	if done > total then
		done = total
	end
	return done, total
end

--- "1 / 5" step progress text for the mission view, or nil.
function IAQuestMission.getStepProgressText(runtime)
	local current, total = IAQuestMission.getStepProgress(runtime)
	if current == nil or total == nil then
		return nil
	end
	return string.format("%d / %d", current, total)
end

--- "+200" / "-100" relationship text for the mission view, or nil.
function IAQuestMission.getRelationshipText(runtime)
	local points = IAQuestMission.getRelationshipReward(runtime)
	if points == nil then
		return nil
	end
	if points > 0 then
		return string.format("+%d", points)
	end
	return string.format("%d", points)
end

--- Vanilla finish state matching a quest runtime status (used when the contract is released).
function IAQuestMission.getFinishStateForStatus(status)
	if MissionFinishState == nil then
		return nil
	end
	if status == "completed" then
		return MissionFinishState.SUCCESS
	end
	if status == "failed" then
		return MissionFinishState.FAILED
	end
	return MissionFinishState.CANCELED
end

--- @param table|nil runtime IAQuestRuntime backing this contract (nil on savegame load).
function IAQuestMission.new(isServer, isClient, runtime)
	local title = IAQuestMission.buildTitle(runtime)
	local description = IAQuestMission.computeObjective(runtime) or title
	local self = AbstractMission.new(isServer, isClient, title, description, IAQuestMission_mt)

	self.iaQuestMission = true
	self.iaQuestRuntime = runtime
	self.iaQuestRuntimeId = runtime ~= nil and tostring(runtime.id or "") or nil
	self.iaQuestCharacterName = IAQuestMission.getCharacterName(runtime)
	-- Field-independent: the contracts GUI reads getFarmlandId() without a nil check.
	self.farmlandId = iaQuestMissionNoOwnerFarmId()
	self.mapHotspots = {}
	-- Contracts overview preview marker (see syncContractsMapPreview).
	self.iaPreviewHotspot = nil
	self.iaPreviewX = nil
	self.iaPreviewZ = nil
	self.iaPreviewLabel = nil
	self.completion = IAQuestMission.computeCompletion(runtime)
	-- Reward shown on the contract; paid by the mission system on payout.
	self.reward = IAQuestMission.getMoneyReward(runtime)

	return self
end

function IAQuestMission:getMissionTypeName()
	return IAQuestMission.NAME
end

--- Quest contracts are created by IAQuestManager from an accepted runtime, never by generation.
function IAQuestMission.tryGenerateMission()
	return nil
end

function IAQuestMission:getFarmlandId()
	return self.farmlandId or iaQuestMissionNoOwnerFarmId()
end

function IAQuestMission:getMapHotspots()
	return self.mapHotspots
end

--- Position of the current quest step — the point the contracts overview centres its map preview
--- on. Mirrors AbstractFieldMission:getWorldPosition (field indicator position); falls back to the
--- vanilla default (0, 0) while no step target is resolved.
function IAQuestMission:getWorldPosition()
	if self.iaPreviewX ~= nil and self.iaPreviewZ ~= nil then
		return self.iaPreviewX, self.iaPreviewZ
	end
	return IAQuestMission:superClass().getWorldPosition(self)
end

--- Remove the contracts overview preview marker (quest no longer active, or the current step has
--- no resolvable position).
function IAQuestMission:clearContractsMapPreview()
	local hotspot = self.iaPreviewHotspot
	self.iaPreviewHotspot = nil
	self.iaPreviewX = nil
	self.iaPreviewZ = nil
	self.iaPreviewLabel = nil
	self.mapHotspots = {}
	if hotspot ~= nil and type(hotspot.delete) == "function" then
		IAsafeCall("IAQuestMission.deleteContractsPreviewHotspot", hotspot.delete, hotspot)
	end
end

--- Feed the current quest step target into the contracts overview map preview.
---
--- Vanilla InGameMenuContractsFrame draws `mission:getMapHotspots()` on its map element, which is
--- how a fieldwork contract highlights its field (AbstractFieldMission:createMapHotspot creates an
--- AbstractFieldMissionHotspot bound to the field). A quest contract has no field, so without this
--- the preview stays empty. IAQuestManager._syncQuestMapHotspot calls this once per frame with the
--- pose it already resolved for the HUD marker, so no extra position resolution happens here.
--- The hotspot is only for the preview: it is deliberately NOT added to the HUD map, which has its
--- own current-step marker (IAQuestManager.mapHotspots).
--- @param table|nil pose {x=, z=, mapLabel=}
function IAQuestMission:syncContractsMapPreview(pose)
	if self.iaQuestDeleted or pose == nil or pose.x == nil or pose.z == nil then
		if self.iaPreviewHotspot ~= nil then
			self:clearContractsMapPreview()
		end
		return
	end
	local x, z = pose.x, pose.z
	local label = pose.mapLabel
	local hotspot = self.iaPreviewHotspot
	if hotspot ~= nil then
		if type(hotspot.setWorldPosition) == "function"
			and (math.abs((self.iaPreviewX or 0) - x) >= IAQuestMission.PREVIEW_MOVE_EPSILON
				or math.abs((self.iaPreviewZ or 0) - z) >= IAQuestMission.PREVIEW_MOVE_EPSILON) then
			IAsafeCall("IAQuestMission.moveContractsPreviewHotspot", hotspot.setWorldPosition, hotspot, x, z)
			self.iaPreviewX, self.iaPreviewZ = x, z
		end
		-- Same spot, but the label may still change (e.g. the player entered the loan car).
		if self.iaPreviewLabel ~= label and type(hotspot.setLabel) == "function" then
			self.iaPreviewLabel = label
			IAsafeCall("IAQuestMission.setContractsPreviewLabel", hotspot.setLabel, hotspot, label)
		end
		return
	end
	if IATargetMapHotspot == nil or type(IATargetMapHotspot.new) ~= "function" then
		return
	end
	local manager = iaQuestMissionManager()
	local radius = manager ~= nil and manager.QUEST_HOTSPOT_RADIUS or IAQuestMission.PREVIEW_HOTSPOT_RADIUS
	local color = manager ~= nil and manager.QUEST_HOTSPOT_COLOR or nil
	local created = IATargetMapHotspot.new(x, z, radius, IATargetMapHotspot.DEFAULT_OVERLAY_ID, color, label)
	if created == nil then
		return
	end
	self.iaPreviewHotspot = created
	self.iaPreviewX, self.iaPreviewZ = x, z
	self.iaPreviewLabel = label
	self.mapHotspots = {created}
end

--- Contract portrait, same mechanism as field missions (farmland NPC): return the quest giver's
--- registered engine NPC — it carries title + imageFilename (the character portrait), so the
--- contracts overview shows the character image instead of a black box.
function IAQuestMission:getNPC()
	local neighbour = IAQuestMission.getNeighbour(self.iaQuestRuntime)
	if neighbour ~= nil and neighbour.registeredNpc ~= nil then
		return neighbour.registeredNpc
	end
	return nil
end

function IAQuestMission:getCompletion()
	return self.completion or 0
end

--- Financial reward from the quest definition. The mission system shows and pays this on payout
--- (finish SUCCESS -> dismiss); IAQuestRewards must not grant it manually (see IAQuestRewards:apply).
function IAQuestMission:getReward()
	return IAQuestMission.getMoneyReward(self.iaQuestRuntime)
end

function IAQuestMission:validate()
	return true
end

--- Contract detail rows like field missions (field/size): quest step progress, the objective of
--- the current step and the completion relationship gain — the latter matters because the reward
--- line may read 0€.
function IAQuestMission:getDetails()
	local details = IAQuestMission:superClass().getDetails(self)
	local runtime = self.iaQuestRuntime
	local steps = IAQuestMission.getStepProgressText(runtime)
	if steps ~= nil then
		table.insert(details, { title = iaQuestMissionText("ia_quest_details_steps", "Fortschritt"), value = steps })
	end
	local task = IAQuestMission.computeObjective(runtime)
	if task ~= nil then
		table.insert(details, { title = iaQuestMissionText("ia_quest_details_task", "Aktuelle Aufgabe"), value = task })
	end
	local relationship = IAQuestMission.getRelationshipText(runtime)
	if relationship ~= nil then
		table.insert(details, { title = iaQuestMissionText("ia_quest_details_relationship", "Beziehung"), value = relationship })
	end
	return details
end

function IAQuestMission:getFinishedDetails()
	local details = IAQuestMission:superClass().getFinishedDetails(self)
	local relationship = IAQuestMission.getRelationshipText(self.iaQuestRuntime)
	if relationship ~= nil then
		table.insert(details, { title = iaQuestMissionText("ia_quest_details_relationship", "Beziehung"), value = relationship })
	end
	return details
end

--- Step progress shown alongside the mission progress text.
function IAQuestMission:getExtraProgressText()
	return IAQuestMission.getStepProgressText(self.iaQuestRuntime) or ""
end

--- Lifecycle is driven by the quest runtime (IAQuestManager), not by the contract tick.
function IAQuestMission:updateTick(dt)
end

--- Refresh title/description/progress from the quest runtime. Cheap when unchanged.
--- Rebuilds the title when the giver's resolved name changes (e.g. neighbours not yet loaded).
function IAQuestMission:applyRuntime(runtime)
	self.iaQuestRuntime = runtime
	self.iaQuestRuntimeId = runtime ~= nil and tostring(runtime.id or "") or nil
	self.reward = IAQuestMission.getMoneyReward(runtime)
	local characterName = IAQuestMission.getCharacterName(runtime)
	if self.iaQuestCharacterName ~= characterName or self.title == nil then
		self.iaQuestCharacterName = characterName
		local title = IAQuestMission.formatTitle(characterName)
		self.title = title
		self.progressTitle = title
		self.description = IAQuestMission.computeObjective(runtime) or title
	end
	local objective = IAQuestMission.computeObjective(runtime) or self.title
	if self.description ~= objective then
		self.description = objective
	end
	local completion = IAQuestMission.computeCompletion(runtime)
	if self.completion ~= completion then
		self.completion = completion
	end
end

--- Drop the vanilla contract progress bar that AbstractMission:update attaches.
function IAQuestMission:iaRemoveVanillaProgressBar()
	if self.progressBar == nil then
		return
	end
	local mission = g_currentMission
	local hud = mission ~= nil and mission.hud or nil
	if hud ~= nil and type(hud.removeSideNotificationProgressBar) == "function" then
		IAsafeCall("IAQuestMission.removeProgressBar",
			hud.removeSideNotificationProgressBar, hud, self.progressBar)
	end
	self.progressBar = nil
end

--- Deliberately does not call AbstractMission:update: that method attaches the vanilla top-right
--- contract progress bar whenever the accepted farm matches the local player. The quest already
--- owns a side notification bar (IAQuestManager._syncQuestHud), so the contract bar must never
--- appear — this override keeps only the lifecycle bits this vehicle-less mission needs.
function IAQuestMission:update(dt)
	if self.isServer and MissionStatus ~= nil and self.status == MissionStatus.PREPARING and self:getIsPrepared() then
		self:finishedPreparing()
	end
	if MissionStatus ~= nil and self.status == MissionStatus.RUNNING then
		self:raiseActive()
	end
end

function IAQuestMission:delete()
	if self.iaQuestDeleted then
		return
	end
	self.iaQuestDeleted = true
	self:iaRemoveVanillaProgressBar()
	self:clearContractsMapPreview()
	IAQuestMission:superClass().delete(self)
end

--- lastFailureReason recorded on the runtime when the engine aborts the contract without success.
function IAQuestMission.getAbortReason(finishState)
	if MissionFinishState == nil then
		return "contract aborted"
	end
	if finishState == MissionFinishState.TIMED_OUT then
		return "contract timed out"
	end
	if finishState == MissionFinishState.FAILED then
		return "contract failed"
	end
	return "contract cancelled"
end

--- True when the engine finished the contract without success (cancel/fail/timeout).
function IAQuestMission.isAbortedContract(mission)
	if mission == nil or MissionFinishState == nil then
		return false
	end
	local state = mission.finishState
	return state == MissionFinishState.CANCELED
		or state == MissionFinishState.FAILED
		or state == MissionFinishState.TIMED_OUT
end

--- Abort the quest run backing a contract the engine finished without success.
--- @return boolean true when this call aborted an active run
function IAQuestMission.abortQuestForContract(mission, finishState)
	local runtime = mission ~= nil and mission.iaQuestRuntime or nil
	if runtime == nil or runtime.status ~= "active" then
		return false
	end
	local manager = iaQuestMissionManager()
	if manager == nil or type(manager.failQuestFromContract) ~= "function" then
		return false
	end
	local ok, aborted = IAsafeCall("IAQuestMission.failQuestFromContract",
		manager.failQuestFromContract, manager, runtime.id,
		IAQuestMission.getAbortReason(finishState))
	return ok and aborted == true
end

--- Reverse bridge: the engine finishing the contract (cancelled from the contracts menu, failed
--- validation, timeout) aborts the quest run — the engine only reports the abort, the consequence
--- stays in the quest system. Success is owned by the quest system: IAQuestManager completes the
--- run itself and IAQuestMission.releaseForRuntime then finishes the contract.
function IAQuestMission:finish(finishState)
	IAQuestMission:superClass().finish(self, finishState)
	if self.iaReleasing or (MissionFinishState ~= nil and finishState == MissionFinishState.SUCCESS) then
		return
	end
	IAQuestMission.abortQuestForContract(self, finishState)
end

--- Quest runs are persisted by IAQuestSavegame (IANeighbours_quests.xml). Do not store a
--- duplicate contract slot in missions.xml — it is re-created from the active runtime on load.
function IAQuestMission:saveToXMLFile(xmlFile, key)
	if xmlFile ~= nil and key ~= nil and type(xmlFile.removeProperty) == "function" then
		IAsafeCall("IAQuestMission.removeXMLProperty", xmlFile.removeProperty, xmlFile, key)
	end
end

--- No slot should exist (saveToXMLFile strips it); treat any legacy slot as stale so it is deleted.
function IAQuestMission:loadFromXMLFile(xmlFile, key)
	return false
end

--- Player farm id used to accept the contract so the entry shows under the local player.
function IAQuestMission.getLocalFarmId()
	if g_currentMission == nil or type(g_currentMission.getFarmId) ~= "function" then
		return nil
	end
	local ok, farmId = IAsafeCall("IAQuestMission.getCurrentFarmId",
		g_currentMission.getFarmId, g_currentMission)
	if ok and farmId ~= nil then
		return farmId
	end
	return nil
end

--- Register the mission type once (idempotent). Safe to call on every loadMap.
function IAQuestMission.registerWithMissionManager()
	if g_missionManager == nil or type(g_missionManager.registerMissionType) ~= "function" then
		return false
	end
	if IAQuestMission._registered then
		return true
	end
	g_missionManager:registerMissionType(IAQuestMission, IAQuestMission.NAME, IAQuestMission.MAX_NUM_INSTANCES)
	IAQuestMission._registered = true
	return true
end

--- Accept a quest contract through the standard mission path (farmId owner). Retries are safe.
function IAQuestMission.tryStart(mission, farmId)
	if g_missionManager == nil or mission == nil or farmId == nil then
		return false
	end
	if MissionStatus ~= nil and mission.status ~= MissionStatus.CREATED then
		return true
	end
	local ok, result = IAsafeCall("IAQuestMission.startMission",
		g_missionManager.startMission, g_missionManager, mission, farmId, false)
	if not ok then
		return false
	end
	if MissionStartState ~= nil and MissionStartState.OK ~= nil and result == MissionStartState.OK
		and MissionStatus ~= nil and mission.status == MissionStatus.PREPARING then
		-- Vehicle-less missions never finish their async spawn, so they would stay PREPARING
		-- and block every later startMission call. Promote them immediately.
		mission.status = MissionStatus.RUNNING
	end
	return MissionStatus == nil or mission.status ~= MissionStatus.CREATED
end

--- Create, register and start a contract for an active quest runtime.
function IAQuestMission.createForRuntime(runtime)
	if g_missionManager == nil or runtime == nil or type(g_missionManager.registerMission) ~= "function" then
		return nil
	end
	local missionType = g_missionManager:getMissionType(IAQuestMission.NAME)
	if missionType == nil then
		return nil
	end
	local mission = IAQuestMission.new(true, g_client ~= nil, runtime)
	g_missionManager:registerMission(mission, missionType)
	local farmId = IAQuestMission.getLocalFarmId()
	if farmId ~= nil then
		IAQuestMission.tryStart(mission, farmId)
	end
	return mission
end

--- Keep an existing contract in sync and retry the start while the engine still refuses it.
function IAQuestMission.syncForRuntime(mission, runtime)
	if mission == nil then
		return
	end
	mission:applyRuntime(runtime)
	if MissionStatus ~= nil and mission.status == MissionStatus.CREATED then
		local farmId = IAQuestMission.getLocalFarmId()
		if farmId ~= nil then
			IAQuestMission.tryStart(mission, farmId)
		end
	end
end

--- Finish and remove the contract of a quest that left the active state.
--- A SUCCESS finish marks the financial reward as earned and the following dismiss transfers it
--- through the standard mission system (`g_currentMission:addMoney(..., MoneyType.MISSIONS)`).
function IAQuestMission.releaseForRuntime(mission, finishState)
	if mission == nil then
		return
	end
	mission:iaRemoveVanillaProgressBar()
	if finishState ~= nil and MissionStatus ~= nil
		and mission.status ~= MissionStatus.FINISHED and mission.status ~= MissionStatus.DISMISSED then
		-- The contract may still be CREATED when the engine refused an earlier start; make sure a
		-- farm is set so the standard finish/payout path has a receiver.
		if mission.farmId == nil then
			mission.farmId = IAQuestMission.getLocalFarmId()
		end
		-- Our own finish must not be mirrored back into the quest system (the run already ended).
		mission.iaReleasing = true
		IAsafeCall("IAQuestMission.finishMission", mission.finish, mission, finishState)
		mission.iaReleasing = nil
	end
	local manager = g_missionManager
	if manager ~= nil and type(manager.dismissMission) == "function" then
		local ok = IAsafeCall("IAQuestMission.dismissMission", manager.dismissMission, manager, mission)
		if ok then
			return
		end
	end
	IAsafeCall("IAQuestMission.deleteMission", mission.delete, mission)
end

--- True while the contract is still tracking the quest (CREATED/PREPARING/RUNNING).
function IAQuestMission.isLiveMission(mission)
	if mission == nil or MissionStatus == nil then
		return false
	end
	return mission.status == MissionStatus.CREATED
		or mission.status == MissionStatus.PREPARING
		or mission.status == MissionStatus.RUNNING
end

function IAQuestMission.isQuestMission(mission)
	if type(mission) ~= "table" then
		return false
	end
	if mission.iaQuestMission == true then
		return true
	end
	if type(mission.getMissionTypeName) == "function" then
		local ok, name = IAsafeCall("IAQuestMission.getMissionTypeName", mission.getMissionTypeName, mission)
		if ok and name == IAQuestMission.NAME then
			return true
		end
	end
	return false
end

--- Standard contracts menu handler: refuse quest contracts (accepted only via smalltalk/console).
function IAQuestMission.onContractsStartContract(frame, superFunc, ...)
	local mission = nil
	if frame ~= nil and type(frame.getSelectedContract) == "function" then
		local ok, contract = IAsafeCall("IAQuestMission.getSelectedContract", frame.getSelectedContract, frame)
		if ok and type(contract) == "table" then
			mission = contract.mission or contract
		end
	end
	if IAQuestMission.isQuestMission(mission) then
		if g_currentMission ~= nil and type(g_currentMission.addIngameNotification) == "function"
			and FSBaseMission ~= nil and FSBaseMission.INGAME_NOTIFICATION_CRITICAL ~= nil then
			IAsafeCall("IAQuestMission.showCriticalNotification",
				g_currentMission.addIngameNotification, g_currentMission, FSBaseMission.INGAME_NOTIFICATION_CRITICAL,
				iaQuestMissionText("ia_quest_mission_not_acceptable",
					"Dieser Auftrag kann nur im Gespräch angenommen werden."))
		end
		return
	end
	return superFunc(frame, ...)
end

--- Block accepting quest contracts from the standard contracts overview (idempotent).
function IAQuestMission.installContractsAcceptGuard()
	if IAQuestMission._acceptGuardInstalled then
		return true
	end
	if InGameMenuContractsFrame == nil or type(InGameMenuContractsFrame.startContract) ~= "function" then
		return false
	end
	if Utils == nil or type(Utils.overwrittenFunction) ~= "function" then
		return false
	end
	IAQuestMission._acceptGuardInstalled = true
	InGameMenuContractsFrame.startContract = Utils.overwrittenFunction(
		InGameMenuContractsFrame.startContract,
		IAQuestMission.onContractsStartContract)
	return true
end

return IAQuestMission
