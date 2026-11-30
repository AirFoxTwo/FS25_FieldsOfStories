--
-- FS25 - InteractiveNeighbours - Quest Savegame
--
-- @Interface: 1.0.0.0
-- @Author: AirFoxTwo
-- @Date: 02.10.2026
-- @Version: 1.0.0.0
-- Save and restore runtime quest state without replaying quest logic.
-- This module stores only the runtime state and step states, not the quest
-- definition or any world-side step execution.

IAQuestSavegame = {}
IAQuestSavegame._mt = Class(IAQuestSavegame)

-- Save file name follows the sibling save files IANeighbours_outbound.xml / IANeighbours_inbound.xml.
IAQuestSavegame.DEFAULT_FILE_NAME = "IANeighbours_quests.xml"

local function asArray(value)
	return IAHelper_toArray(value)
end

function IAQuestSavegame.writeFinishedCooldownMonths(xmlFile, basePath, months)
	if xmlFile == nil or basePath == nil or months == nil then
		return
	end
	setXMLString(xmlFile, basePath .. ".finishedCooldownMonths", tostring(months))
end

function IAQuestSavegame.readFinishedCooldownMonths(xmlFile, basePath)
	if xmlFile == nil or basePath == nil then
		return nil
	end
	return getXMLInt(xmlFile, basePath .. ".finishedCooldownMonths", nil)
end

local function getQuestList(owner, quests)
	if quests ~= nil then
		return asArray(quests)
	end

	if owner == nil then
		return nil
	end
	if type(owner.getQuestRuntimes) == "function" then
		local list = owner:getQuestRuntimes()
		if list ~= nil then
			return asArray(list)
		end
	end
	if owner.questRuntimeManager ~= nil then
		if type(owner.questRuntimeManager.getQuests) == "function" then
			local list = owner.questRuntimeManager:getQuests()
			if list ~= nil then
				return asArray(list)
			end
		end
		if owner.questRuntimeManager.quests ~= nil then
			return asArray(owner.questRuntimeManager.quests)
		end
		if owner.questRuntimeManager.runtimeList ~= nil then
			return asArray(owner.questRuntimeManager.runtimeList)
		end
	end
	if owner.questManager ~= nil then
		if type(owner.questManager.getQuests) == "function" then
			local list = owner.questManager:getQuests()
			if list ~= nil then
				return asArray(list)
			end
		end
		if owner.questManager.quests ~= nil then
			return asArray(owner.questManager.quests)
		end
	end
	if owner.questRuntimes ~= nil then
		return asArray(owner.questRuntimes)
	end
	if owner.quests ~= nil then
		return asArray(owner.quests)
	end
	return nil
end

function IAQuestSavegame.new(owner)
	local self = setmetatable({}, IAQuestSavegame._mt)
	self.owner = owner
	return self
end

function IAQuestSavegame:getSaveDirectory()
	if g_currentMission ~= nil and g_currentMission.missionInfo ~= nil and g_currentMission.missionInfo.savegameDirectory ~= nil then
		return g_currentMission.missionInfo.savegameDirectory
	end
	if g_modSettingsDirectory ~= nil then
		return g_modSettingsDirectory .. "FS25_FIELDS_OF_STORIES"
	end
	return nil
end

function IAQuestSavegame:getFilePath()
	local dir = self:getSaveDirectory()
	if dir == nil then
		return nil
	end
	if string.sub(dir, -1) ~= "/" and string.sub(dir, -1) ~= "\\" then
		dir = dir .. "/"
	end
	return dir .. IAQuestSavegame.DEFAULT_FILE_NAME
end

function IAQuestSavegame:save(quests)
	local questList = getQuestList(self.owner, quests)
	if questList == nil then
		return false
	end

	local dir = self:getSaveDirectory()
	if dir ~= nil then
		createFolder(dir)
	end
	local filePath = self:getFilePath()
	if filePath == nil then
		return false
	end

	local xmlFile = createXMLFile("IAQuestSavegameState", filePath, "IAQuestSavegame")
	if xmlFile == nil then
		return false
	end

	setXMLInt(xmlFile, "IAQuestSavegame.questCount", #questList)
	-- Daily quest budget (IAQuestManager.questDailyActivity). Persisted so a save/reload cannot
	-- reset the per-character / per-day caps. Only written when a day key exists (the block is
	-- empty until the first quest of the day is counted).
	local manager = self.owner ~= nil and self.owner.questManager or nil
	local dailyActivity = manager ~= nil and manager.questDailyActivity or nil
	if dailyActivity ~= nil and dailyActivity.dayKey ~= nil then
		setXMLString(xmlFile, "IAQuestSavegame.dailyQuestDayKey", tostring(dailyActivity.dayKey))
		setXMLInt(xmlFile, "IAQuestSavegame.dailyQuestTotal", tonumber(dailyActivity.total) or 0)
		local dailyCharIndex = 0
		for charId, count in pairs(dailyActivity.byCharacter or {}) do
			local charPath = "IAQuestSavegame.dailyQuestByCharacter.item(" .. tostring(dailyCharIndex) .. ")"
			setXMLString(xmlFile, charPath .. "#characterId", tostring(charId))
			setXMLInt(xmlFile, charPath .. "#count", tonumber(count) or 0)
			dailyCharIndex = dailyCharIndex + 1
		end
		local dailyQuestIndex = 0
		for questId in pairs(dailyActivity.quests or {}) do
			setXMLString(xmlFile, "IAQuestSavegame.dailyQuestQuests.item(" .. tostring(dailyQuestIndex) .. ")", tostring(questId))
			dailyQuestIndex = dailyQuestIndex + 1
		end
	end
	for index, quest in ipairs(questList) do
		if quest ~= nil then
			local questId = quest.id or (quest.definition ~= nil and quest.definition.id) or tostring(index)
			local basePath = "IAQuestSavegame.quest(" .. tostring(index - 1) .. ")"
			setXMLString(xmlFile, basePath .. ".id", tostring(questId))
			setXMLString(xmlFile, basePath .. ".status", tostring(quest.status or "not_started"))
			setXMLInt(xmlFile, basePath .. ".currentStepIndex", tonumber(quest.currentStepIndex) or 0)
			setXMLString(xmlFile, basePath .. ".currentStepId", tostring(quest.currentStepId or ""))
			setXMLBool(xmlFile, basePath .. ".completed", quest.status == "completed")
			setXMLBool(xmlFile, basePath .. ".failed", quest.status == "failed")
			if quest.completionConversationDone == true then
				setXMLBool(xmlFile, basePath .. ".completionConversationDone", true)
			end
			if quest.startedAt ~= nil then
				setXMLString(xmlFile, basePath .. ".startedAt", tostring(quest.startedAt))
			end
			if quest.completedAt ~= nil then
				setXMLString(xmlFile, basePath .. ".completedAt", tostring(quest.completedAt))
			end
			if quest.failedAt ~= nil then
				setXMLString(xmlFile, basePath .. ".failedAt", tostring(quest.failedAt))
			end
			if quest.startedAtGameHours ~= nil then
				setXMLString(xmlFile, basePath .. ".startedAtGameHours", tostring(quest.startedAtGameHours))
			end
			if quest.finishedAtGameHours ~= nil then
				setXMLString(xmlFile, basePath .. ".finishedAtGameHours", tostring(quest.finishedAtGameHours))
			end
			if quest.finishedCooldownMonths ~= nil then
				IAQuestSavegame.writeFinishedCooldownMonths(xmlFile, basePath, quest.finishedCooldownMonths)
			end
			-- R17: per-run random-vehicle seed (keeps the demo-machine pick stable across a reload).
			if quest.questVehiclePickSeed ~= nil then
				setXMLString(xmlFile, basePath .. ".vehiclePickSeed", tostring(quest.questVehiclePickSeed))
			end
			local shopSpawnPose = quest.questShopSpawnBasePose
			if shopSpawnPose ~= nil then
				setXMLString(xmlFile, basePath .. ".shopSpawnPose#x", tostring(shopSpawnPose.x or ""))
				setXMLString(xmlFile, basePath .. ".shopSpawnPose#y", tostring(shopSpawnPose.y or ""))
				setXMLString(xmlFile, basePath .. ".shopSpawnPose#z", tostring(shopSpawnPose.z or ""))
				setXMLString(xmlFile, basePath .. ".shopSpawnPose#rotationY", tostring(shopSpawnPose.rotationY or ""))
				setXMLString(xmlFile, basePath .. ".shopSpawnPose#dirX", tostring(shopSpawnPose.dirX or ""))
				setXMLString(xmlFile, basePath .. ".shopSpawnPose#dirZ", tostring(shopSpawnPose.dirZ or ""))
			end
			local surveyIndex = 0
			for surveyStepId, survey in pairs(quest.questFieldSurvey or {}) do
				if survey ~= nil and type(survey.fields) == "table" then
					local surveyPath = basePath .. ".fieldSurveys.survey(" .. tostring(surveyIndex) .. ")"
					setXMLString(xmlFile, surveyPath .. "#stepId", tostring(surveyStepId))
					setXMLInt(xmlFile, surveyPath .. "#character", tonumber(survey.character) or 0)
					setXMLString(xmlFile, surveyPath .. "#growthState", tostring(survey.growthState or ""))
					setXMLInt(xmlFile, surveyPath .. "#fieldIndex", tonumber(survey.fieldIndex) or 1)
					setXMLInt(xmlFile, surveyPath .. "#pointIndex", tonumber(survey.pointIndex) or 1)
					setXMLBool(xmlFile, surveyPath .. "#completed", survey.completed == true)
					for fieldIndex, surveyField in ipairs(survey.fields) do
						local fieldPath = surveyPath .. ".fields.field(" .. tostring(fieldIndex - 1) .. ")"
						setXMLInt(xmlFile, fieldPath .. "#farmlandId", tonumber(surveyField.farmlandId) or 0)
						for pointIndex, point in ipairs(surveyField.points or {}) do
							local pointPath = fieldPath .. ".point(" .. tostring(pointIndex - 1) .. ")"
							setXMLString(xmlFile, pointPath .. "#x", tostring(point.x or ""))
							setXMLString(xmlFile, pointPath .. "#z", tostring(point.z or ""))
							setXMLBool(xmlFile, pointPath .. "#checked", point.checked == true)
							local observation = point.observation
							if observation ~= nil then
								for key, value in pairs(observation) do
									if type(value) == "number" or type(value) == "string" then
										setXMLString(xmlFile, pointPath .. ".observation#" .. tostring(key), tostring(value))
									end
								end
							end
						end
					end
					surveyIndex = surveyIndex + 1
				end
			end
			local stepStates = quest.stepStates or {}
			local stepIndex = 0
			for stepId, stepStatus in pairs(stepStates) do
				local stepPath = basePath .. ".stepStates.step(" .. tostring(stepIndex) .. ")"
				setXMLString(xmlFile, stepPath .. "#id", tostring(stepId))
				setXMLString(xmlFile, stepPath .. "#status", tostring(stepStatus))
				stepIndex = stepIndex + 1
			end
			-- R40 E: item steps. The provisioned objects are engine-side only (a pallet is a real
			-- vehicle) — `questProvisionedItems` is runtime Lua state and does not survive a reload, so
			-- without the uniqueIds the deliver step could never re-link the pallet the player actually
			-- carries and instead tracked a freshly re-spawned duplicate (emma_grain_supply's "deliver
			-- the cereal pallet" stayed open while standing in the marker). Re-linked on load by
			-- IAQuestItemProvisioning:_relinkSavedItems; the spawn pose is kept so "already picked up"
			-- can still be derived.
			local provisionedItems = quest.questProvisionedItems
			if type(provisionedItems) == "table" then
				local itemStepIndex = 0
				for stepId, record in pairs(provisionedItems) do
					if record ~= nil and record.items ~= nil and #record.items > 0 then
						local recordPath = basePath .. ".provisionedItems.step(" .. tostring(itemStepIndex) .. ")"
						local itemIndex = 0
						for index, item in ipairs(record.items) do
							local uniqueId = nil
							if item ~= nil and type(item) ~= "number" then
								local okItem, value = IAsafeCall("IAQuestSavegame.saveQuest.itemUniqueId",
									function() return item.uniqueId end)
								uniqueId = okItem and value or nil
							end
							if uniqueId ~= nil then
								local itemPath = recordPath .. ".item(" .. tostring(itemIndex) .. ")"
								setXMLString(xmlFile, itemPath .. "#uniqueId", tostring(uniqueId))
								-- The config file makes the object identifiable even when its uniqueId no
								-- longer resolves after the reload (re-link fallback by file + spawn pose).
								local okFile, configFileName = IAsafeCall("IAQuestSavegame.saveQuest.itemConfigFileName",
									function() return item.configFileName end)
								if okFile and configFileName ~= nil then
									setXMLString(xmlFile, itemPath .. "#file", tostring(configFileName))
								end
								local spawnPose = record.spawnPoses ~= nil and record.spawnPoses[index] or nil
								if spawnPose ~= nil then
									setXMLString(xmlFile, itemPath .. "#spawnX", tostring(spawnPose.x or ""))
									setXMLString(xmlFile, itemPath .. "#spawnY", tostring(spawnPose.y or ""))
									setXMLString(xmlFile, itemPath .. "#spawnZ", tostring(spawnPose.z or ""))
								end
								itemIndex = itemIndex + 1
							end
						end
						if itemIndex > 0 then
							setXMLString(xmlFile, recordPath .. "#stepId", tostring(stepId))
							itemStepIndex = itemStepIndex + 1
						end
					end
				end
			end
			-- Places the quest holds (i.e. has chosen a target at): restored after load so the
			-- same slot is kept occupied and the same target is reused (see IAQuestPositionResolver.restoreQuestPlaces).
			local reservedPlaces = quest.questReservedPlaces
			if reservedPlaces ~= nil then
				local placeIndex = 0
				for key, place in pairs(reservedPlaces) do
					if place ~= nil and place.id ~= nil then
						local placePath = basePath .. ".reservedPlaces.place(" .. tostring(placeIndex) .. ")"
						setXMLString(xmlFile, placePath .. "#key", tostring(key))
						setXMLString(xmlFile, placePath .. "#id", tostring(place.id))
						placeIndex = placeIndex + 1
					end
				end
			end
			-- Fleet units this run reserved/borrowed (uniqueIds). Restored after load so borrow
			-- cleanup can still return them: the rebuilt runtime starts without a vehicle list and
			-- _reserveQuestVehicles only ever picks free (non-borrowed) units.
			local reservedVehicleIds = {}
			local function addReservedVehicleId(ia)
				if ia ~= nil and ia.uniqueId ~= nil then
					local uid = tostring(ia.uniqueId)
					for _, existing in ipairs(reservedVehicleIds) do
						if existing == uid then
							return
						end
					end
					table.insert(reservedVehicleIds, uid)
				end
			end
			for _, ia in ipairs(quest.questReservedVehicles or {}) do
				addReservedVehicleId(ia)
			end
			addReservedVehicleId(quest.questBorrowedVehicle)
			-- R18: multi-item borrows (Susan's truck + semi-trailer, Marcus's two tractors, a
			-- header on its trailer) keep the extra units in `questBorrowedVehicles`. They must be
			-- saved too, otherwise after a reload only the last one is re-linked and the unified
			-- return gate / borrow cleanup cannot see the others.
			for _, ia in ipairs(quest.questBorrowedVehicles or {}) do
				addReservedVehicleId(ia)
			end
			for i, uid in ipairs(reservedVehicleIds) do
				setXMLString(xmlFile, basePath .. ".reservedVehicleUniqueIds.item(" .. tostring(i - 1) .. ")", uid)
			end
			-- Quest-loan vehicles (uniqueIds). Restored after load so an active run keeps its
			-- dealer loan and a finished run removes it (see IAQuestVehicleProvisioning.restoreLoans).
			local loanVehicleIds = quest.questLoanVehicleIds or {}
			for i, uid in ipairs(loanVehicleIds) do
				setXMLString(xmlFile, basePath .. ".loanVehicleUniqueIds.item(" .. tostring(i - 1) .. ")", tostring(uid))
			end
			-- R15 B1: temporary silo access marks held by a bulk run (re-marked on load for active runs).
			local siloAccessUids = {}
			for uid in pairs(quest.questSiloAccessUniqueIds or {}) do
				table.insert(siloAccessUids, tostring(uid))
			end
			for i, uid in ipairs(siloAccessUids) do
				setXMLString(xmlFile, basePath .. ".siloAccessUniqueIds.item(" .. tostring(i - 1) .. ")", uid)
			end
			-- R17: per-run source-silo seed records (see IAQuestManager:_seedQuestBulkSourceStock).
			-- Persisted so a save/reload never tops the silo up a second time.
			if type(quest.questBulkSeedDone) == "table" then
				local seedIndex = 0
				for stepId, record in pairs(quest.questBulkSeedDone) do
					if record ~= nil then
						local seedPath = basePath .. ".bulkSiloSeeds.item(" .. tostring(seedIndex) .. ")"
						setXMLString(xmlFile, seedPath .. "#stepId", tostring(stepId))
						setXMLString(xmlFile, seedPath .. "#uniqueId", tostring(record.uniqueId or ""))
						setXMLString(xmlFile, seedPath .. "#fillType", tostring(record.fillType or ""))
						setXMLFloat(xmlFile, seedPath .. "#amount", tonumber(record.amount) or 0)
						setXMLFloat(xmlFile, seedPath .. "#added", tonumber(record.added) or 0)
						seedIndex = seedIndex + 1
					end
				end
			end
			-- R15 A2: pending giver-vehicle restore (cooldown deadline + hidden entries). The deadline
			-- is stored together with the wall-clock at save time so the remaining cooldown survives a
			-- game restart instead of restarting at the full configured cooldown (180 s by default).
			local pendingRestore = quest.questPendingVehicleRestore
			if pendingRestore ~= nil then
				setXMLString(xmlFile, basePath .. ".pendingVehicleRestore.restoreAtWallClockSec", tostring(pendingRestore.restoreAtWallClockSec or ""))
				setXMLString(xmlFile, basePath .. ".pendingVehicleRestore.savedAtWallClockSec", tostring(quest.questPendingVehicleRestoreSavedAt or IANeighbours ~= nil and IANeighbours._wallClockSec or ""))
				local restoreIndex = 0
				for _, entry in ipairs(pendingRestore.entries or {}) do
					if entry ~= nil and entry.uniqueId ~= nil then
						local rp = basePath .. ".pendingVehicleRestore.entry(" .. tostring(restoreIndex) .. ")"
						setXMLString(xmlFile, rp .. "#uniqueId", tostring(entry.uniqueId))
						if entry.parkingPlaceId ~= nil then
							setXMLString(xmlFile, rp .. "#parkingPlaceId", tostring(entry.parkingPlaceId))
						end
						if entry.reservationOwner ~= nil then
							setXMLString(xmlFile, rp .. "#reservationOwner", tostring(entry.reservationOwner))
						end
						local epose = entry.pose or {}
						setXMLString(xmlFile, rp .. "#poseX", tostring(epose.x or ""))
						setXMLString(xmlFile, rp .. "#poseY", tostring(epose.y or ""))
						setXMLString(xmlFile, rp .. "#poseZ", tostring(epose.z or ""))
						setXMLString(xmlFile, rp .. "#poseRotation", tostring(epose.rotation or ""))
						restoreIndex = restoreIndex + 1
					end
				end
			end
			-- Original owner farms of temporarily re-homed units (character borrow). Persisted per
			-- vehicle uniqueId so a save/reload can restore the fleet sentinel (see
			-- IAQuestVehicleProvisioning.restoreSavedOriginalOwners).
			local vehicleOriginalOwners = quest.questVehicleOriginalOwners or {}
			local originalIndex = 0
			for uid, ownerFarmId in pairs(vehicleOriginalOwners) do
				if uid ~= nil and ownerFarmId ~= nil then
					local originalPath = basePath .. ".vehicleOriginalOwners.item(" .. tostring(originalIndex) .. ")"
					setXMLString(xmlFile, originalPath .. "#uniqueId", tostring(uid))
					setXMLInt(xmlFile, originalPath .. "#ownerFarmId", tonumber(ownerFarmId) or 0)
					originalIndex = originalIndex + 1
				end
			end
			-- Temporary workshop ownership transfers (repair_vehicle requireWorkshop). Persisted per
			-- vehicle uniqueId so the pre-grant owner survives a save/reload (see
			-- IAQuestVehicleCondition.restoreSavedWorkshopOwners).
			local workshopOwnerRestores = quest.questWorkshopOwnerRestores or {}
			local workshopIndex = 0
			for key, entry in pairs(workshopOwnerRestores) do
				if entry ~= nil and entry.uniqueId ~= nil and entry.ownerFarmId ~= nil then
					local workshopPath = basePath .. ".workshopOwnerRestores.item(" .. tostring(workshopIndex) .. ")"
					setXMLString(xmlFile, workshopPath .. "#uniqueId", tostring(entry.uniqueId))
					setXMLInt(xmlFile, workshopPath .. "#ownerFarmId", tonumber(entry.ownerFarmId) or 0)
					workshopIndex = workshopIndex + 1
				end
			end
			-- Repair-cost reimbursement snapshots (requireWorkshop repair steps). Persisted per step so
			-- a save/reload keeps the pre-repair price and the already-refunded flag
			-- (IAQuestVehicleCondition.restoreSavedRepairPriceSnapshots).
			local repairPriceSnapshots = quest.questRepairPriceByStep or {}
			local repairIndex = 0
			for stepId, entry in pairs(repairPriceSnapshots) do
				if entry ~= nil then
					local repairPath = basePath .. ".repairPriceSnapshots.item(" .. tostring(repairIndex) .. ")"
					setXMLString(xmlFile, repairPath .. "#stepId", tostring(stepId))
					if entry.uniqueId ~= nil then
						setXMLString(xmlFile, repairPath .. "#uniqueId", tostring(entry.uniqueId))
					end
					setXMLFloat(xmlFile, repairPath .. "#amount", tonumber(entry.amount) or 0)
					setXMLBool(xmlFile, repairPath .. "#refunded", entry.refunded == true)
					repairIndex = repairIndex + 1
				end
			end
			-- Dismantled/removed world object (dismantle & rebuild / dismantle & trash quests).
			-- The static map node and the spawned prop are runtime-only, so their identity + pose are
			-- persisted here and restored on load by IAWorldObjectTransport.restorePendingDismantle.
			-- R16: a multi-object run is already "active" when only some of its 1-4 objects are
			-- dismantled, so the partial list must be persisted too.
			local woList = quest.iaWorldObjectsDismantled
			local woHasPartialList = type(woList) == "table" and #woList > 0
			local woActive = (quest.iaWorldObjectDismantled == true and quest.iaWorldObject ~= nil) or woHasPartialList
			local woRemoved = quest.iaWorldObjectRemoved
			local woRecord = (woActive and (quest.iaWorldObject or (woHasPartialList and woList[#woList] or nil))) or woRemoved
			local woTarget = quest.iaWorldObjectTarget
			if woActive then
				setXMLBool(xmlFile, basePath .. ".worldObjectDismantled", true)
				setXMLString(xmlFile, basePath .. ".worldObjectSpawnProp", "true")
			elseif woRemoved ~= nil then
				setXMLBool(xmlFile, basePath .. ".worldObjectDismantled", true)
				setXMLString(xmlFile, basePath .. ".worldObjectSpawnProp", "false")
			end
			if woRecord ~= nil then
				setXMLString(xmlFile, basePath .. ".worldObjectSpawnStepId", tostring(woRecord.spawnStepId or ""))
				local woPose = woRecord.pose or {}
				setXMLString(xmlFile, basePath .. ".worldObjectPoseX", tostring(woPose.x or ""))
				setXMLString(xmlFile, basePath .. ".worldObjectPoseY", tostring(woPose.y or ""))
				setXMLString(xmlFile, basePath .. ".worldObjectPoseZ", tostring(woPose.z or ""))
				setXMLString(xmlFile, basePath .. ".worldObjectPoseRotationY", tostring(woPose.rotationY or ""))
				local woName = (woTarget ~= nil and woTarget.name) or (woRecord.name) or ""
				local woRef = (woTarget ~= nil and woTarget.referenceFilename) or (woRecord.referenceFilename) or ""
				setXMLString(xmlFile, basePath .. ".worldObjectTargetName", tostring(woName))
				setXMLString(xmlFile, basePath .. ".worldObjectTargetReferenceFilename", tostring(woRef))
			end
			-- R16: a dismantle run removes 1-4 objects. Persist the whole list (identity + pose per
			-- object) so a reload keeps exactly those map nodes hidden and re-spawns their props.
			local woObjects = nil
			if woActive and quest.iaWorldObjectsDismantled ~= nil then
				woObjects = quest.iaWorldObjectsDismantled
			elseif woRemoved ~= nil then
				woObjects = woRemoved.objects
			end
			if type(woObjects) == "table" and #woObjects > 0 then
				setXMLInt(xmlFile, basePath .. ".worldObjectCount", #woObjects)
				for woIndex, woEntry in ipairs(woObjects) do
					if woEntry ~= nil then
						local woPath = basePath .. ".worldObjects.item(" .. tostring(woIndex - 1) .. ")"
						setXMLString(xmlFile, woPath .. "#spawnStepId", tostring(woEntry.spawnStepId or ""))
						local entryPose = woEntry.pose or {}
						setXMLString(xmlFile, woPath .. "#x", tostring(entryPose.x or ""))
						setXMLString(xmlFile, woPath .. "#y", tostring(entryPose.y or ""))
						setXMLString(xmlFile, woPath .. "#z", tostring(entryPose.z or ""))
						setXMLString(xmlFile, woPath .. "#rotationY", tostring(entryPose.rotationY or ""))
						setXMLString(xmlFile, woPath .. "#name", tostring(woEntry.name or ""))
						setXMLString(xmlFile, woPath .. "#referenceFilename", tostring(woEntry.referenceFilename or ""))
					end
				end
			end
		end
	end
	saveXMLFile(xmlFile)
	delete(xmlFile)
	return true
end

function IAQuestSavegame:load(quests)
	local questList = getQuestList(self.owner, quests)
	if questList == nil then
		return false
	end

	local filePath = self:getFilePath()
	if filePath == nil or fileExists == nil or not fileExists(filePath) then
		return false
	end

	local xmlFile = loadXMLFile("IAQuestSavegameStateLoad", filePath)
	if xmlFile == nil or xmlFile == 0 then
		return false
	end

	local saveCount = getXMLInt(xmlFile, "IAQuestSavegame.questCount", 0) or 0
	local byId = {}
	-- Daily quest budget block (may be absent in older savegames).
	local dailyQuestDayKey = getXMLString(xmlFile, "IAQuestSavegame.dailyQuestDayKey", nil)
	local dailyQuestTotal = getXMLInt(xmlFile, "IAQuestSavegame.dailyQuestTotal", nil)
	local dailyQuestByCharacter = {}
	local dailyCharIndex = 0
	while true do
		local charPath = "IAQuestSavegame.dailyQuestByCharacter.item(" .. tostring(dailyCharIndex) .. ")"
		local charId = getXMLString(xmlFile, charPath .. "#characterId", nil)
		local charCount = getXMLInt(xmlFile, charPath .. "#count", nil)
		if charId == nil and charCount == nil then
			break
		end
		if charId ~= nil then
			dailyQuestByCharacter[tostring(charId)] = tonumber(charCount) or 0
		end
		dailyCharIndex = dailyCharIndex + 1
	end
	local dailyQuestQuests = {}
	local dailyQuestIndex = 0
	while true do
		local questId = getXMLString(xmlFile, "IAQuestSavegame.dailyQuestQuests.item(" .. tostring(dailyQuestIndex) .. ")", nil)
		if questId == nil or questId == "" then
			break
		end
		dailyQuestQuests[tostring(questId)] = true
		dailyQuestIndex = dailyQuestIndex + 1
	end
	for index = 0, math.max(0, saveCount - 1) do
		local basePath = "IAQuestSavegame.quest(" .. tostring(index) .. ")"
		local questId = getXMLString(xmlFile, basePath .. ".id", nil)
		if questId ~= nil then
			local state = {
				status = getXMLString(xmlFile, basePath .. ".status", nil),
				currentStepIndex = getXMLInt(xmlFile, basePath .. ".currentStepIndex", nil),
				currentStepId = getXMLString(xmlFile, basePath .. ".currentStepId", nil),
				startedAt = getXMLString(xmlFile, basePath .. ".startedAt", nil),
				completedAt = getXMLString(xmlFile, basePath .. ".completedAt", nil),
				failedAt = getXMLString(xmlFile, basePath .. ".failedAt", nil),
				startedAtGameHours = getXMLString(xmlFile, basePath .. ".startedAtGameHours", nil),
				finishedAtGameHours = getXMLString(xmlFile, basePath .. ".finishedAtGameHours", nil),
				finishedCooldownMonths = IAQuestSavegame.readFinishedCooldownMonths(xmlFile, basePath),
				vehiclePickSeed = getXMLString(xmlFile, basePath .. ".vehiclePickSeed", nil),
				shopSpawnPose = {
					x = tonumber(getXMLString(xmlFile, basePath .. ".shopSpawnPose#x", nil)),
					y = tonumber(getXMLString(xmlFile, basePath .. ".shopSpawnPose#y", nil)),
					z = tonumber(getXMLString(xmlFile, basePath .. ".shopSpawnPose#z", nil)),
					rotationY = tonumber(getXMLString(xmlFile, basePath .. ".shopSpawnPose#rotationY", nil)),
					dirX = tonumber(getXMLString(xmlFile, basePath .. ".shopSpawnPose#dirX", nil)),
					dirZ = tonumber(getXMLString(xmlFile, basePath .. ".shopSpawnPose#dirZ", nil)),
				},
				fieldSurveys = {},
				completionConversationDone = getXMLBool(xmlFile, basePath .. ".completionConversationDone", false),
				stepStates = {},
				provisionedItems = {},
				reservedPlaces = {},
				reservedVehicleUniqueIds = {},
				loanVehicleUniqueIds = {},
				siloAccessUniqueIds = {},
				bulkSiloSeeds = {},
				pendingVehicleRestore = nil,
				vehicleOriginalOwners = {},
				workshopOwnerRestores = {},
				repairPriceSnapshots = {},
				worldObjectDismantled = getXMLString(xmlFile, basePath .. ".worldObjectDismantled", nil),
				worldObjectSpawnProp = getXMLString(xmlFile, basePath .. ".worldObjectSpawnProp", nil),
				worldObjectSpawnStepId = getXMLString(xmlFile, basePath .. ".worldObjectSpawnStepId", nil),
				worldObjectPoseX = getXMLString(xmlFile, basePath .. ".worldObjectPoseX", nil),
				worldObjectPoseY = getXMLString(xmlFile, basePath .. ".worldObjectPoseY", nil),
				worldObjectPoseZ = getXMLString(xmlFile, basePath .. ".worldObjectPoseZ", nil),
				worldObjectPoseRotationY = getXMLString(xmlFile, basePath .. ".worldObjectPoseRotationY", nil),
				worldObjectTargetName = getXMLString(xmlFile, basePath .. ".worldObjectTargetName", nil),
				worldObjectTargetReferenceFilename = getXMLString(xmlFile, basePath .. ".worldObjectTargetReferenceFilename", nil),
				worldObjects = {},
			}
			-- R16: list of the 1-4 objects a dismantle run removed (empty for older saves).
			local worldObjectIndex = 0
			while true do
				local woPath = basePath .. ".worldObjects.item(" .. tostring(worldObjectIndex) .. ")"
				local woStepId = getXMLString(xmlFile, woPath .. "#spawnStepId", nil)
				local woX = getXMLString(xmlFile, woPath .. "#x", nil)
				if woStepId == nil and woX == nil then
					break
				end
				table.insert(state.worldObjects, {
					spawnStepId = woStepId,
					pose = {
						x = tonumber(woX),
						y = tonumber(getXMLString(xmlFile, woPath .. "#y", nil)) or 0,
						z = tonumber(getXMLString(xmlFile, woPath .. "#z", nil)),
						rotationY = tonumber(getXMLString(xmlFile, woPath .. "#rotationY", nil)) or 0,
					},
					name = getXMLString(xmlFile, woPath .. "#name", nil),
					referenceFilename = getXMLString(xmlFile, woPath .. "#referenceFilename", nil),
				})
				worldObjectIndex = worldObjectIndex + 1
			end
			local stepIndex = 0
			while true do
				local stepPath = basePath .. ".stepStates.step(" .. tostring(stepIndex) .. ")"
				local stepId = getXMLString(xmlFile, stepPath .. "#id", nil)
				local stepStatus = getXMLString(xmlFile, stepPath .. "#status", nil)
				if stepId == nil and stepStatus == nil then
					break
				end
				if stepId ~= nil then
					state.stepStates[stepId] = stepStatus or "pending"
				end
				stepIndex = stepIndex + 1
			end
			-- R40 E: uniqueIds of the items this run spawned (re-linked to the live objects after the
			-- map vehicles exist — see IAQuestItemProvisioning:_relinkSavedItems).
			local itemStepIndex = 0
			while true do
				local recordPath = basePath .. ".provisionedItems.step(" .. tostring(itemStepIndex) .. ")"
				local recordStepId = getXMLString(xmlFile, recordPath .. "#stepId", nil)
				if recordStepId == nil then
					break
				end
				local entries = {}
				local itemIndex = 0
				while true do
					local itemPath = recordPath .. ".item(" .. tostring(itemIndex) .. ")"
					local uniqueId = getXMLString(xmlFile, itemPath .. "#uniqueId", nil)
					if uniqueId == nil or uniqueId == "" then
						break
					end
					local spawnX = tonumber(getXMLString(xmlFile, itemPath .. "#spawnX", nil))
					local spawnZ = tonumber(getXMLString(xmlFile, itemPath .. "#spawnZ", nil))
					local spawnPose = nil
					if spawnX ~= nil and spawnZ ~= nil then
						spawnPose = {
							x = spawnX,
							y = tonumber(getXMLString(xmlFile, itemPath .. "#spawnY", nil)) or 0,
							z = spawnZ,
						}
					end
					table.insert(entries, {
						uniqueId = uniqueId,
						spawnPose = spawnPose,
						file = getXMLString(xmlFile, itemPath .. "#file", nil),
					})
					itemIndex = itemIndex + 1
				end
				if #entries > 0 then
					state.provisionedItems[tostring(recordStepId)] = entries
				end
				itemStepIndex = itemStepIndex + 1
			end
			local surveyIndex = 0
			while true do
				local surveyPath = basePath .. ".fieldSurveys.survey(" .. tostring(surveyIndex) .. ")"
				local surveyStepId = getXMLString(xmlFile, surveyPath .. "#stepId", nil)
				if surveyStepId == nil then
					break
				end
				local survey = {
					character = getXMLInt(xmlFile, surveyPath .. "#character", nil),
					growthState = getXMLString(xmlFile, surveyPath .. "#growthState", nil),
					fieldIndex = getXMLInt(xmlFile, surveyPath .. "#fieldIndex", 1),
					pointIndex = getXMLInt(xmlFile, surveyPath .. "#pointIndex", 1),
					completed = getXMLBool(xmlFile, surveyPath .. "#completed", false),
					fields = {},
				}
				local fieldIndex = 0
				while true do
					local fieldPath = surveyPath .. ".fields.field(" .. tostring(fieldIndex) .. ")"
					local farmlandId = getXMLInt(xmlFile, fieldPath .. "#farmlandId", nil)
					if farmlandId == nil then
						break
					end
					local surveyField = { farmlandId = farmlandId, points = {} }
					local pointIndex = 0
					while true do
						local pointPath = fieldPath .. ".point(" .. tostring(pointIndex) .. ")"
						local x = tonumber(getXMLString(xmlFile, pointPath .. "#x", nil))
						local z = tonumber(getXMLString(xmlFile, pointPath .. "#z", nil))
						if x == nil or z == nil then
							break
						end
						local point = {
							x = x,
							z = z,
							checked = getXMLBool(xmlFile, pointPath .. "#checked", false),
						}
						local observation = {}
						for _, key in ipairs({
							"farmlandId", "x", "z", "sampledAt", "fruitTypeIndex", "growthState", "growth",
							"weedState", "weedFactor", "stoneLevel", "groundType", "sprayLevel", "sprayType",
							"limeLevel", "rollerLevel", "plowLevel", "stubbleShredLevel", "waterLevel",
							"cropName", "growthStateName",
						}) do
							local value = getXMLString(xmlFile, pointPath .. ".observation#" .. key, nil)
							if value ~= nil then
								observation[key] = tonumber(value) or value
							end
						end
						if next(observation) ~= nil then
							point.observation = observation
						end
						table.insert(surveyField.points, point)
						pointIndex = pointIndex + 1
					end
					table.insert(survey.fields, surveyField)
					fieldIndex = fieldIndex + 1
				end
				state.fieldSurveys[surveyStepId] = survey
				surveyIndex = surveyIndex + 1
			end
			local placeIndex = 0
			while true do
				local placePath = basePath .. ".reservedPlaces.place(" .. tostring(placeIndex) .. ")"
				local placeKey = getXMLString(xmlFile, placePath .. "#key", nil)
				local placeId = getXMLString(xmlFile, placePath .. "#id", nil)
				if placeKey == nil and placeId == nil then
					break
				end
				if placeKey ~= nil and placeId ~= nil then
					table.insert(state.reservedPlaces, { key = placeKey, id = placeId })
				end
				placeIndex = placeIndex + 1
			end
			local vehicleIndex = 0
			while true do
				local uid = getXMLString(xmlFile, basePath .. ".reservedVehicleUniqueIds.item(" .. tostring(vehicleIndex) .. ")", nil)
				if uid == nil or uid == "" then
					break
				end
				table.insert(state.reservedVehicleUniqueIds, uid)
				vehicleIndex = vehicleIndex + 1
			end
			local loanIndex = 0
			while true do
				local uid = getXMLString(xmlFile, basePath .. ".loanVehicleUniqueIds.item(" .. tostring(loanIndex) .. ")", nil)
				if uid == nil or uid == "" then
					break
				end
				table.insert(state.loanVehicleUniqueIds, uid)
				loanIndex = loanIndex + 1
			end
			local siloIndex = 0
			while true do
				local uid = getXMLString(xmlFile, basePath .. ".siloAccessUniqueIds.item(" .. tostring(siloIndex) .. ")", nil)
				if uid == nil or uid == "" then
					break
				end
				table.insert(state.siloAccessUniqueIds, uid)
				siloIndex = siloIndex + 1
			end
			-- R17: per-run source-silo seed records (never seed twice after a reload).
			local seedIndex = 0
			while true do
				local seedPath = basePath .. ".bulkSiloSeeds.item(" .. tostring(seedIndex) .. ")"
				local stepId = getXMLString(xmlFile, seedPath .. "#stepId", nil)
				if stepId == nil or stepId == "" then
					break
				end
				state.bulkSiloSeeds[tostring(stepId)] = {
					uniqueId = getXMLString(xmlFile, seedPath .. "#uniqueId", nil),
					fillType = getXMLString(xmlFile, seedPath .. "#fillType", nil),
					amount = getXMLFloat(xmlFile, seedPath .. "#amount", 0),
					added = getXMLFloat(xmlFile, seedPath .. "#added", 0),
				}
				seedIndex = seedIndex + 1
			end
			local restoreAt = getXMLString(xmlFile, basePath .. ".pendingVehicleRestore.restoreAtWallClockSec", nil)
			if restoreAt ~= nil and restoreAt ~= "" then
				local entries = {}
				local restoreIndex = 0
				while true do
					local rp = basePath .. ".pendingVehicleRestore.entry(" .. tostring(restoreIndex) .. ")"
					local ruid = getXMLString(xmlFile, rp .. "#uniqueId", nil)
					if ruid == nil then
						break
					end
					table.insert(entries, {
						uniqueId = ruid,
						parkingPlaceId = getXMLString(xmlFile, rp .. "#parkingPlaceId", nil),
						reservationOwner = getXMLString(xmlFile, rp .. "#reservationOwner", nil),
						pose = {
							x = tonumber(getXMLString(xmlFile, rp .. "#poseX", nil)),
							y = tonumber(getXMLString(xmlFile, rp .. "#poseY", nil)) or 0,
							z = tonumber(getXMLString(xmlFile, rp .. "#poseZ", nil)),
							rotation = tonumber(getXMLString(xmlFile, rp .. "#poseRotation", nil)) or 0,
						},
					})
					restoreIndex = restoreIndex + 1
				end
				state.pendingVehicleRestore = {
					restoreAtWallClockSec = tonumber(restoreAt),
					savedAtWallClockSec = tonumber(getXMLString(xmlFile, basePath .. ".pendingVehicleRestore.savedAtWallClockSec", nil)),
					entries = entries,
				}
			end
			local originalIndex = 0
			while true do
				local uid = getXMLString(xmlFile, basePath .. ".vehicleOriginalOwners.item(" .. tostring(originalIndex) .. ")#uniqueId", nil)
				local ownerFarmId = getXMLInt(xmlFile, basePath .. ".vehicleOriginalOwners.item(" .. tostring(originalIndex) .. ")#ownerFarmId", nil)
				if uid == nil and ownerFarmId == nil then
					break
				end
				if uid ~= nil then
					table.insert(state.vehicleOriginalOwners, { uniqueId = uid, ownerFarmId = ownerFarmId })
				end
				originalIndex = originalIndex + 1
			end
			local workshopIndex = 0
			while true do
				local uid = getXMLString(xmlFile, basePath .. ".workshopOwnerRestores.item(" .. tostring(workshopIndex) .. ")#uniqueId", nil)
				local ownerFarmId = getXMLInt(xmlFile, basePath .. ".workshopOwnerRestores.item(" .. tostring(workshopIndex) .. ")#ownerFarmId", nil)
				if uid == nil and ownerFarmId == nil then
					break
				end
				if uid ~= nil then
					table.insert(state.workshopOwnerRestores, { uniqueId = uid, ownerFarmId = ownerFarmId })
				end
				workshopIndex = workshopIndex + 1
			end
			local repairIndex = 0
			while true do
				local repairPath = basePath .. ".repairPriceSnapshots.item(" .. tostring(repairIndex) .. ")"
				local repairStepId = getXMLString(xmlFile, repairPath .. "#stepId", nil)
				if repairStepId == nil then
					break
				end
				table.insert(state.repairPriceSnapshots, {
					stepId = repairStepId,
					uniqueId = getXMLString(xmlFile, repairPath .. "#uniqueId", nil),
					amount = getXMLFloat(xmlFile, repairPath .. "#amount", 0),
					refunded = getXMLBool(xmlFile, repairPath .. "#refunded", false),
				})
				repairIndex = repairIndex + 1
			end
			byId[tostring(questId)] = state
		end
	end

	for _, quest in ipairs(questList) do
		if quest ~= nil then
			local questId = quest.id or (quest.definition ~= nil and quest.definition.id)
			if questId ~= nil then
				local state = byId[tostring(questId)]
				if state ~= nil then
					if state.status ~= nil then
						quest.status = state.status
					end
					if state.currentStepIndex ~= nil then
						quest.currentStepIndex = tonumber(state.currentStepIndex) or quest.currentStepIndex or 0
					end
					if state.currentStepId ~= nil then
						quest.currentStepId = state.currentStepId
					end
					if state.startedAt ~= nil then
						quest.startedAt = state.startedAt
					end
					if state.completedAt ~= nil then
						quest.completedAt = state.completedAt
					end
					if state.failedAt ~= nil then
						quest.failedAt = state.failedAt
					end
					if state.startedAtGameHours ~= nil then
						quest.startedAtGameHours = tonumber(state.startedAtGameHours)
					end
					if state.finishedAtGameHours ~= nil then
						quest.finishedAtGameHours = tonumber(state.finishedAtGameHours)
					end
					if state.finishedCooldownMonths ~= nil then
						quest.finishedCooldownMonths = tonumber(state.finishedCooldownMonths)
					end
					-- R17: per-run random-vehicle seed (see IAQuestVehicleProvisioning.runVehicleSeed).
					if state.vehiclePickSeed ~= nil and state.vehiclePickSeed ~= "" then
						quest.questVehiclePickSeed = tonumber(state.vehiclePickSeed) or state.vehiclePickSeed
					end
					if state.shopSpawnPose ~= nil and state.shopSpawnPose.x ~= nil
						and state.shopSpawnPose.z ~= nil then
						quest.questShopSpawnBasePose = state.shopSpawnPose
					end
					if type(state.fieldSurveys) == "table" and next(state.fieldSurveys) ~= nil then
						quest.questFieldSurvey = state.fieldSurveys
					end
					if state.completionConversationDone ~= nil then
						quest.completionConversationDone = state.completionConversationDone == true
					end
					if type(state.stepStates) == "table" then
						quest.stepStates = quest.stepStates or {}
						for stepId, stepStatus in pairs(state.stepStates) do
							quest.stepStates[stepId] = stepStatus
						end
					end
					-- R40 E: item uniqueIds of the provisioned objects. Linked to the live vehicles by
					-- IAQuestItemProvisioning once they exist (they may still be loading here), so the
					-- deliver step recognises the pallet the player actually carries after a reload.
					if type(state.provisionedItems) == "table" and next(state.provisionedItems) ~= nil then
						quest.questSavedProvisionedItems = state.provisionedItems
					else
						quest.questSavedProvisionedItems = nil
					end
					if type(state.reservedPlaces) == "table" and #state.reservedPlaces > 0 then
						quest.questSavedPlaceIds = state.reservedPlaces
					else
						quest.questSavedPlaceIds = nil
					end
					-- Linked to live fleet units by IAQuestManager:_relinkSavedQuestVehicles once the
					-- vehicles exist (they may still be loading at this point).
					if type(state.reservedVehicleUniqueIds) == "table" and #state.reservedVehicleUniqueIds > 0 then
						quest.questSavedVehicleIds = state.reservedVehicleUniqueIds
					else
						quest.questSavedVehicleIds = nil
					end
					-- Loan vehicles are re-adopted/removed once the map vehicles exist
					-- (IAQuestVehicleProvisioning.restoreLoans via IAQuestManager:_tryRestoreQuestVehicles).
					if type(state.loanVehicleUniqueIds) == "table" and #state.loanVehicleUniqueIds > 0 then
						quest.questSavedLoanVehicleIds = state.loanVehicleUniqueIds
					else
						quest.questSavedLoanVehicleIds = nil
					end
					-- R15 B1: temporary silo access marks re-applied for active runs once the map
					-- placeables exist (IAQuestManager:_restoreQuestSiloAccess).
					if type(state.siloAccessUniqueIds) == "table" and #state.siloAccessUniqueIds > 0 then
						quest.questSavedSiloAccessUniqueIds = state.siloAccessUniqueIds
					else
						quest.questSavedSiloAccessUniqueIds = nil
					end
					-- R17: restore the per-run source-silo seed records so a reload never re-seeds.
					if type(state.bulkSiloSeeds) == "table" and next(state.bulkSiloSeeds) ~= nil then
						quest.questBulkSeedDone = state.bulkSiloSeeds
					end
					-- R15 A2: pending giver-vehicle restore re-armed from the REMAINING cooldown (the
					-- wall-clock deadline alone would restart the full configured cooldown after a restart).
					if state.pendingVehicleRestore ~= nil then
						local pending = state.pendingVehicleRestore
						local remaining = 0
						if pending.restoreAtWallClockSec ~= nil and pending.savedAtWallClockSec ~= nil then
							remaining = math.max(0, (pending.restoreAtWallClockSec or 0) - (pending.savedAtWallClockSec or 0))
						end
						local now = IANeighbours ~= nil and IANeighbours._wallClockSec or 0
						quest.questPendingVehicleRestore = {
							restoreAtWallClockSec = now + remaining,
							entries = pending.entries or {},
						}
					else
						quest.questPendingVehicleRestore = nil
					end
					-- Original owner farms of re-homed units: re-applied once the map vehicles exist
					-- (IAQuestVehicleProvisioning.restoreSavedOriginalOwners via _tryRestoreQuestVehicles).
					if type(state.vehicleOriginalOwners) == "table" and #state.vehicleOriginalOwners > 0 then
						quest.questSavedOriginalOwners = state.vehicleOriginalOwners
					else
						quest.questSavedOriginalOwners = nil
					end
					-- Workshop ownership transfers: re-linked once the map vehicles exist
					-- (IAQuestVehicleCondition.restoreSavedWorkshopOwners via _tryRestoreQuestVehicles).
					if type(state.workshopOwnerRestores) == "table" and #state.workshopOwnerRestores > 0 then
						quest.questSavedWorkshopOwnerRestores = state.workshopOwnerRestores
					else
						quest.questSavedWorkshopOwnerRestores = nil
					end
					-- Repair-cost reimbursement snapshots: re-linked once the map vehicles exist
					-- (IAQuestVehicleCondition.restoreSavedRepairPriceSnapshots via _tryRestoreQuestVehicles).
					if type(state.repairPriceSnapshots) == "table" and #state.repairPriceSnapshots > 0 then
						quest.questSavedRepairPriceSnapshots = state.repairPriceSnapshots
					else
						quest.questSavedRepairPriceSnapshots = nil
					end
					-- Dismantled/removed world object: re-resolve + re-hide the static node (and re-spawn
					-- the prop for a still-active run) via IAWorldObjectTransport.restorePendingDismantle.
					local worldObjectSpawnStepId = state.worldObjectSpawnStepId
					if worldObjectSpawnStepId == nil and type(state.worldObjects) == "table"
						and state.worldObjects[1] ~= nil then
						worldObjectSpawnStepId = state.worldObjects[1].spawnStepId
					end
					if state.worldObjectDismantled == "true" and worldObjectSpawnStepId ~= nil then
						quest.iaWorldObjectRestore = {
							spawnStepId = worldObjectSpawnStepId,
							spawnProp = state.worldObjectSpawnProp ~= "false",
							pose = {
								x = tonumber(state.worldObjectPoseX),
								y = tonumber(state.worldObjectPoseY) or 0,
								z = tonumber(state.worldObjectPoseZ),
								rotationY = tonumber(state.worldObjectPoseRotationY) or 0,
							},
							name = state.worldObjectTargetName,
							referenceFilename = state.worldObjectTargetReferenceFilename,
							-- R16 multi-object list; restorePendingDismantle falls back to the single
							-- pose above for older saves (empty list).
							objects = state.worldObjects,
						}
					else
						quest.iaWorldObjectRestore = nil
					end
				end
			end
		end
	end

	local manager = self.owner ~= nil and self.owner.questManager or nil
	if manager ~= nil and type(manager.restoreDailyQuestActivity) == "function" then
		manager:restoreDailyQuestActivity({
			dayKey = dailyQuestDayKey,
			total = dailyQuestTotal,
			byCharacter = dailyQuestByCharacter,
			quests = dailyQuestQuests,
		})
	end

	delete(xmlFile)
	return true
end

function IAQuestSavegame:saveCurrent(owner, quests)
	if self ~= nil and self.owner == nil and owner ~= nil then
		self.owner = owner
	end
	return self:save(quests)
end

function IAQuestSavegame:loadCurrent(owner, quests)
	if self ~= nil and self.owner == nil and owner ~= nil then
		self.owner = owner
	end
	return self:load(quests)
end

return IAQuestSavegame
