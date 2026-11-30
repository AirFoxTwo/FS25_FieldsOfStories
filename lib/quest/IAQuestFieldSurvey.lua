IAQuestFieldSurvey = {}

function IAQuestFieldSurvey.normalizeStateName(value)
	if value == nil then
		return nil
	end
	local name = string.lower(tostring(value))
	name = string.gsub(name, "[%s_%-]", "")
	name = string.gsub(name, "%d+$", "")
	name = string.gsub(name, "second$", "")
	if name == "readytoharvest" then
		return "harvestready"
	end
	return name
end

local function normalizeStateName(value)
	return IAQuestFieldSurvey.normalizeStateName(value)
end

local function normalizeStageLabel(value)
	if value == nil then
		return nil
	end
	local name = string.lower(tostring(value))
	name = string.gsub(name, "[%s_%-]", "")
	name = string.gsub(name, "weed$", "")
	return name
end

local function getFruitTypeByIndex(fruitTypeIndex)
	local manager = g_fruitTypeManager
	if manager == nil then
		return nil
	end
	if type(manager.getFruitTypeByIndex) == "function" then
		local ok, fruitType = IAsafeCall("IAQuestFieldSurvey.getFruitTypeByIndex",
			manager.getFruitTypeByIndex, manager, tonumber(fruitTypeIndex))
		if ok and fruitType ~= nil then
			return fruitType
		end
	end
	if type(manager.getFruitTypes) == "function" then
		local ok, fruitTypes = IAsafeCall("IAQuestFieldSurvey.getFruitTypes", manager.getFruitTypes, manager)
		if ok then
			for _, fruitType in ipairs(fruitTypes or {}) do
				if fruitType ~= nil and tonumber(fruitType.index) == tonumber(fruitTypeIndex) then
					return fruitType
				end
			end
		end
	end
	return nil
end

local function getMiddleGreenStage(fruitType)
	local stages, seen = {}, {}
	for index, rawName in ipairs(fruitType ~= nil and fruitType.growthStateToName or {}) do
		local label = normalizeStageLabel(rawName)
		if label ~= nil and string.sub(label, 1, 5) == "green" and not seen[label] then
			seen[label] = true
			table.insert(stages, { index = index, name = tostring(rawName), label = label })
		end
	end
	if #stages < 2 then
		local cropName = tostring(fruitType ~= nil and fruitType.name or "unknown crop")
		return nil, string.format("%s has no distinct middle green stage (%d green stage%s)",
			cropName, #stages, #stages == 1 and "" or "s")
	end
	return stages[math.ceil(#stages / 2)], nil
end

local function getCropStageMatch(fruitTypeIndex, growthState, requestedState)
	local wanted = normalizeStateName(requestedState)
	local actual = normalizeStateName(growthState)
	if actual == wanted then
		return true, nil
	end
	if wanted ~= "greenmiddle" then
		return false, nil
	end
	local fruitType = getFruitTypeByIndex(fruitTypeIndex)
	local middleStage, reason = getMiddleGreenStage(fruitType)
	if middleStage == nil then
		return false, reason
	end
	return normalizeStageLabel(growthState) == middleStage.label, nil
end

function IAQuestFieldSurvey.isSampleStep(step)
	return step ~= nil and (step.type == "field_sample" or step.type == "field_survey")
end

function IAQuestFieldSurvey.getStepConfig(step)
	if step == nil then
		return nil
	end
	if type(step.fieldSamplePlan) == "table" then
		return step.fieldSamplePlan
	end
	-- Read old definitions during upgrades; current quest XML uses one compact fieldSamplePlan node.
	if step.fieldSurveyState ~= nil or step.fieldSurveyFieldCount ~= nil
		or step.fieldSurveyPointsPerField ~= nil then
		return {
			growthState = step.fieldSurveyState,
			fieldCount = step.fieldSurveyFieldCount,
			pointsPerField = step.fieldSurveyPointsPerField,
		}
	end
	return nil
end

--- Audit the actual runtime fruit-type registry through the same engine helper and stage policy.
function IAQuestFieldSurvey.auditGrowthStateSupport(growthState)
	local result = { total = 0, supported = {}, skipped = {}, unsupported = {} }
	local fruitManager = g_fruitTypeManager
	if fruitManager == nil or type(fruitManager.getFruitTypes) ~= "function" then
		return nil, "fruit type manager is unavailable"
	end
	local ok, fruitTypes = IAsafeCall("IAQuestFieldSurvey.getFruitTypes",
		fruitManager.getFruitTypes, fruitManager)
	if not ok or type(fruitTypes) ~= "table" then
		return nil, "fruit type registry could not be enumerated"
	end
	local wanted = normalizeStateName(growthState)
	local unknownIndex = FruitType ~= nil and tonumber(FruitType.UNKNOWN) or nil
	for _, fruitType in ipairs(fruitTypes) do
		if fruitType ~= nil and tonumber(fruitType.index) ~= nil
			and (unknownIndex == nil or tonumber(fruitType.index) ~= unknownIndex) then
			result.total = result.total + 1
			local foundIndex, mappedName = nil, nil
			local names = {}
			for index, rawName in ipairs(fruitType.growthStateToName or {}) do
				table.insert(names, tostring(rawName))
				local getterName = nil
				if type(getFruitTypeGrowthStateName) == "function" then
					local getterOk, value = IAsafeCall("IAQuestFieldSurvey.getGrowthStateName",
						getFruitTypeGrowthStateName,
						tonumber(fruitType.index), index)
					if getterOk then
						getterName = value
					end
				end
				if normalizeStateName(rawName) == wanted
					and normalizeStateName(getterName) == wanted then
					foundIndex = index
					break
				end
			end
			local record = { index = tonumber(fruitType.index), name = tostring(fruitType.name or "?"),
				growthState = foundIndex }
			if foundIndex == nil and wanted == "greenmiddle" then
				local middleStage, reason = getMiddleGreenStage(fruitType)
				if middleStage == nil then
					record.reason = reason
					record.skip = true
				elseif type(getFruitTypeGrowthStateName) == "function" then
					local getterOk, getterName = IAsafeCall("IAQuestFieldSurvey.getGrowthStateName",
						getFruitTypeGrowthStateName,
						tonumber(fruitType.index), middleStage.index)
					if getterOk and normalizeStageLabel(getterName) == middleStage.label then
						foundIndex = middleStage.index
						mappedName = middleStage.name
						record.growthState = foundIndex
						record.mappedFrom = mappedName
						record.mapping = "middle green growth stage"
					else
						record.reason = "getFruitTypeGrowthStateName disagrees with growthStateToName"
					end
				else
					record.reason = "getFruitTypeGrowthStateName is unavailable for cross-crop mapping"
				end
			end
			if foundIndex ~= nil then
				table.insert(result.supported, record)
			elseif record.skip == true then
				table.insert(result.skipped, record)
			else
				record.reason = record.reason or "canonical or mapped growth state unavailable"
				record.availableStates = names
				table.insert(result.unsupported, record)
			end
		end
	end
	return result
end

local function getFieldId(farmland, field)
	if farmland ~= nil then
		local id = tonumber(farmland.id or farmland.farmlandId)
		if id ~= nil then
			return id
		end
	end
	return field ~= nil and tonumber(field.farmlandId) or nil
end

local function assignedIdSet(assignedIds)
	local result = {}
	for key, value in pairs(assignedIds or {}) do
		local id = type(key) == "number" and value or (value == true and key or value)
		id = tonumber(id)
		if id ~= nil then
			result[id] = true
		end
	end
	return result
end

local function farmlandOwnerId(farmland, field)
	local owner = farmland ~= nil and tonumber(farmland.farmId or farmland.ownerFarmId) or nil
	if owner == nil and farmland ~= nil and type(farmland.getOwnerFarmId) == "function" then
		local ok, value = IAsafeCall("IAQuestFieldSurvey.getOwnerFarmId",
			farmland.getOwnerFarmId, farmland)
		if ok then
			owner = tonumber(value)
		end
	end
	if owner == nil and field ~= nil and field.fieldState ~= nil then
		owner = tonumber(field.fieldState.ownerFarmId)
	end
	return owner
end

local function fieldStateForSelection(field, options)
	if options ~= nil and type(options.getFieldState) == "function" then
		return options.getFieldState(field)
	end
	if type(IAHelper_getFieldStateFresh) == "function" then
		local ok, state = IAsafeCall("IAQuestFieldSurvey.getFreshFieldState",
			IAHelper_getFieldStateFresh, field)
		if ok and state ~= nil then
			return state
		end
	end
	return field ~= nil and (field.fieldState or field) or nil
end

local function growthStateName(fieldState, options)
	if options ~= nil and type(options.getGrowthStateName) == "function" then
		return options.getGrowthStateName(fieldState)
	end
	local fruitTypeIndex = fieldState ~= nil and tonumber(fieldState.fruitTypeIndex) or nil
	local growthState = fieldState ~= nil and tonumber(fieldState.growthState or fieldState.growth) or nil
	if fruitTypeIndex == nil or growthState == nil or type(getFruitTypeGrowthStateName) ~= "function" then
		return nil
	end
	local ok, name = IAsafeCall("IAQuestFieldSurvey.getGrowthStateName",
		getFruitTypeGrowthStateName, fruitTypeIndex, growthState)
	return ok and name or nil
end

local function fieldHasCrop(fieldState)
	if fieldState == nil then
		return false
	end
	local fruit = tonumber(fieldState.fruitTypeIndex)
	local growth = tonumber(fieldState.growthState or fieldState.growth)
	local unknown = FruitType ~= nil and tonumber(FruitType.UNKNOWN) or 0
	return fruit ~= nil and fruit ~= 0 and fruit ~= unknown and growth ~= nil and growth > 0
end

local function fieldIsOwnedByScope(farmland, field, ownerSpec, assignedIds)
	local fieldId = getFieldId(farmland, field)
	if fieldId == nil then
		return false
	end
	if next(assignedIds) ~= nil then
		return assignedIds[fieldId] == true
	end
	local farmId = tonumber(ownerSpec ~= nil and ownerSpec.farmId or nil)
	local sentinel = IABorrowAccess ~= nil and tonumber(IABorrowAccess.NPC_FARM_ID) or 99
	if farmId == nil or farmId == sentinel then
		return false
	end
	return farmlandOwnerId(farmland, field) == farmId
end

--- Return unique, owner-scoped fields matching a named growth state, ordered by farmland id.
function IAQuestFieldSurvey.collectMatchingFields(farmlands, ownerSpec, growthState, options)
	local assignedIds = assignedIdSet(ownerSpec ~= nil and ownerSpec.assignedFarmlands or nil)
	local wanted = normalizeStateName(growthState)
	local fields, seen, skippedTypes = {}, {}, {}
	for _, farmland in pairs(farmlands or {}) do
		local field = farmland ~= nil and (farmland.field or farmland) or nil
		local fieldId = getFieldId(farmland, field)
		if field ~= nil and fieldId ~= nil and not seen[fieldId]
			and fieldIsOwnedByScope(farmland, field, ownerSpec, assignedIds) then
			local state = fieldStateForSelection(field, options)
			local currentName = growthStateName(state, options)
			if wanted ~= nil and fieldHasCrop(state) then
				local matchesState, unsupportedReason = getCropStageMatch(
					state.fruitTypeIndex, currentName, growthState)
				if matchesState then
					seen[fieldId] = true
					table.insert(fields, { id = fieldId, field = field, farmland = farmland })
				elseif unsupportedReason ~= nil then
					local fruitType = getFruitTypeByIndex(state.fruitTypeIndex)
					local cropName = tostring(fruitType ~= nil and fruitType.name or
						("fruitType " .. tostring(state.fruitTypeIndex or "?")))
					skippedTypes[cropName] = unsupportedReason
				end
			end
		end
	end
	table.sort(fields, function(a, b) return a.id < b.id end)
	return fields, skippedTypes
end

local function shuffle(items, randomIndex)
	for index = #items, 2, -1 do
		local pick = randomIndex ~= nil and randomIndex(index) or math.random(index)
		pick = math.max(1, math.min(index, math.floor(tonumber(pick) or index)))
		items[index], items[pick] = items[pick], items[index]
	end
end

local function pointsAreDistinct(points)
	for i = 1, #points do
		local a = points[i]
		if tonumber(a.x) == nil or tonumber(a.z) == nil then
			return false
		end
		for j = 1, i - 1 do
			local b = points[j]
			local dx, dz = a.x - b.x, a.z - b.z
			if dx * dx + dz * dz < 0.25 then
				return false
			end
		end
	end
	return true
end

--- Build one immutable per-run survey plan. Random point generation is delegated to the existing
--- deterministic field-polygon helper; incomplete or unverified polygons are rejected.
function IAQuestFieldSurvey.createPlan(farmlands, ownerSpec, growthState, fieldCount, pointsPerField, options)
	options = options or {}
	fieldCount = math.max(1, math.floor(tonumber(fieldCount) or 3))
	pointsPerField = math.max(1, math.floor(tonumber(pointsPerField) or 3))
	local candidates, skippedTypes = IAQuestFieldSurvey.collectMatchingFields(
		farmlands, ownerSpec, growthState, options)
	local skippedSuffix = ""
	if next(skippedTypes or {}) ~= nil then
		local skipped = {}
		for cropName, reason in pairs(skippedTypes) do
			table.insert(skipped, tostring(cropName) .. ": " .. tostring(reason))
		end
		table.sort(skipped)
		skippedSuffix = "; skipped unsupported crop stages: " .. table.concat(skipped, ", ")
	end
	if #candidates < fieldCount then
		return nil, string.format("need %d distinct owner fields in state %s; found %d",
			fieldCount, tostring(growthState), #candidates) .. skippedSuffix
	end
	shuffle(candidates, options.randomIndex)
	local plan = {
		character = tonumber(ownerSpec ~= nil and ownerSpec.character or nil),
		farmId = tonumber(ownerSpec ~= nil and ownerSpec.farmId or nil),
		growthState = tostring(growthState),
		fieldIndex = 1,
		pointIndex = 1,
		fields = {},
	}
	local pointGenerator = options.randomPoints or IAHelper_getRandomPointsInField
	local pointInside = options.isInside or IAHelper_isPositionInsideField
	if type(pointGenerator) ~= "function" or type(pointInside) ~= "function" then
		return nil, "field polygon sampling helpers unavailable"
	end
	local lastSamplingReason = nil
	for _, candidate in ipairs(candidates) do
		local points = pointGenerator(candidate.field, pointsPerField, nil)
		local samplingReason = nil
		if type(points) ~= "table" or #points ~= pointsPerField or not pointsAreDistinct(points) then
			samplingReason = string.format("field %s cannot provide %d distinct in-field points",
				tostring(candidate.id), pointsPerField)
		else
			local storedPoints = {}
			for _, point in ipairs(points) do
				if pointInside(candidate.field, point.x, point.z) ~= true then
					samplingReason = string.format("field %s generated a point outside its polygon", tostring(candidate.id))
					break
				end
				table.insert(storedPoints, { x = tonumber(point.x), z = tonumber(point.z) })
			end
			if samplingReason == nil then
				table.insert(plan.fields, { farmlandId = candidate.id, points = storedPoints })
			end
		end
		if samplingReason ~= nil then
			lastSamplingReason = samplingReason
		end
		if #plan.fields >= fieldCount then
			break
		end
	end
	if #plan.fields < fieldCount then
		return nil, string.format("need %d distinct owner fields with %d points each; found %d sampleable fields%s",
			fieldCount, pointsPerField, #plan.fields,
			lastSamplingReason ~= nil and (": " .. lastSamplingReason) or "")
	end
	return plan
end

local function findNeighbour(characterId)
	for _, neighbour in pairs(IANeighbours ~= nil and IANeighbours.neighbours or {}) do
		if neighbour ~= nil and tonumber(neighbour.id) == tonumber(characterId) then
			return neighbour
		end
	end
	return nil
end

local function resolveOwnerSpec(characterId)
	local neighbour = findNeighbour(characterId)
	if neighbour == nil then
		return nil
	end
	return {
		character = tonumber(characterId),
		farmId = tonumber(neighbour.farmId),
		assignedFarmlands = neighbour.assignedFarmlands,
	}
end

local function getFarmlands(farmlands)
	if farmlands ~= nil then
		return farmlands
	end
	if g_farmlandManager ~= nil and type(g_farmlandManager.getFarmlands) == "function" then
		local ok, list = IAsafeCall("IAQuestFieldSurvey.getFarmlands",
			g_farmlandManager.getFarmlands, g_farmlandManager)
		if ok then
			return list
		end
	end
	return nil
end

--- Build a survey plan for validation or a new run without attaching it to a runtime.
--- Availability checks use the plan's deterministic polygon sampler and a stable field ordering;
--- they therefore do not consume global randomness or mutate survey run state.
function IAQuestFieldSurvey.createPlanForStep(step, farmlands)
	if step == nil then
		return nil, "field-sample step missing"
	end
	local config = IAQuestFieldSurvey.getStepConfig(step)
	if config == nil or config.growthState == nil then
		return nil, "fieldSamplePlan growthState is missing"
	end
	local characterId = tonumber(step.character)
	local ownerSpec = resolveOwnerSpec(characterId)
	if ownerSpec == nil then
		return nil, "survey character ownership is unavailable"
	end
	farmlands = getFarmlands(farmlands)
	if farmlands == nil then
		return nil, "farmland list is unavailable"
	end
	local options = {
		randomIndex = function() return 1 end,
	}
	return IAQuestFieldSurvey.createPlan(farmlands, ownerSpec, config.growthState,
		config.fieldCount, config.pointsPerField, options)
end

function IAQuestFieldSurvey.checkStepAvailability(step, farmlands)
	local ok, plan, reason = IAsafeCall("IAQuestFieldSurvey.createPlanForStep",
		IAQuestFieldSurvey.createPlanForStep, step, farmlands)
	if not ok then
		return false, "survey availability check failed: " .. tostring(plan)
	end
	return plan ~= nil, reason
end

local function currentWallClock(context)
	if IANeighbours ~= nil and tonumber(IANeighbours._wallClockSec) ~= nil then
		return tonumber(IANeighbours._wallClockSec)
	end
	if g_time ~= nil then
		return tonumber(g_time) / 1000
	end
	return context ~= nil and tonumber(context.time) ~= nil and tonumber(context.time) / 1000 or nil
end

function IAQuestFieldSurvey.ensurePlan(runtime, step, context)
	if runtime == nil or step == nil or step.id == nil then
		return nil, "survey runtime or step missing"
	end
	runtime.questFieldSurvey = runtime.questFieldSurvey or {}
	local existing = runtime.questFieldSurvey[step.id]
	if existing ~= nil then
		return existing
	end
	local now = currentWallClock(context)
	runtime.questFieldSurveyAttemptAt = runtime.questFieldSurveyAttemptAt or {}
	local nextAttemptAt = runtime.questFieldSurveyAttemptAt[step.id]
	if now ~= nil and nextAttemptAt ~= nil and now < nextAttemptAt then
		return nil, runtime.questFieldSurveyLastError and runtime.questFieldSurveyLastError[step.id]
			or "survey field selection retry throttled"
	end
	local characterId = tonumber(step.character)
	local plan, reason = IAQuestFieldSurvey.createPlanForStep(step,
		context ~= nil and context.farmlands or nil)
	if plan == nil then
		runtime.questFieldSurveyLastError = runtime.questFieldSurveyLastError or {}
		runtime.questFieldSurveyLastError[step.id] = reason
		if now ~= nil then
			runtime.questFieldSurveyAttemptAt[step.id] = now + 5
		end
		return nil, reason
	end
	plan.character = characterId
	runtime.questFieldSurvey[step.id] = plan
	return plan
end

function IAQuestFieldSurvey.getCurrentPoint(plan)
	local field = plan ~= nil and plan.fields ~= nil and plan.fields[plan.fieldIndex] or nil
	local point = field ~= nil and field.points ~= nil and field.points[plan.pointIndex] or nil
	return field, point
end

function IAQuestFieldSurvey.getCompletedCount(plan)
	local count = 0
	for _, field in ipairs(plan ~= nil and plan.fields or {}) do
		for _, point in ipairs(field.points or {}) do
			if point.checked == true and point.observation ~= nil then
				count = count + 1
			end
		end
	end
	return count
end

function IAQuestFieldSurvey.getRequiredCount(plan)
	local count = 0
	for _, field in ipairs(plan ~= nil and plan.fields or {}) do
		count = count + #(field.points or {})
	end
	return count
end

local OBSERVATION_FIELDS = {
	"fruitTypeIndex", "growthState", "growth", "weedState", "weedFactor", "stoneLevel",
	"groundType", "sprayLevel", "sprayType", "limeLevel", "rollerLevel", "plowLevel",
	"stubbleShredLevel", "waterLevel",
}

function IAQuestFieldSurvey.recordObservation(plan, fieldIndex, pointIndex, fieldState, sampledAt)
	local field = plan ~= nil and plan.fields ~= nil and plan.fields[fieldIndex] or nil
	local point = field ~= nil and field.points ~= nil and field.points[pointIndex] or nil
	if point == nil or point.checked == true or type(fieldState) ~= "table" then
		return false
	end
	local observation = {
		farmlandId = field.farmlandId,
		x = point.x,
		z = point.z,
		sampledAt = tonumber(sampledAt),
	}
	for _, name in ipairs(OBSERVATION_FIELDS) do
		local value = fieldState[name]
		if type(value) == "number" or type(value) == "string" then
			observation[name] = value
		end
	end
	local fruitIndex = tonumber(observation.fruitTypeIndex)
	if fruitIndex ~= nil and g_fruitTypeManager ~= nil
		and type(g_fruitTypeManager.getFruitTypeByIndex) == "function" then
		local ok, fruit = IAsafeCall("IAQuestFieldSurvey.getFruitTypeByIndex",
			g_fruitTypeManager.getFruitTypeByIndex, g_fruitTypeManager, fruitIndex)
		if ok and fruit ~= nil then
			observation.cropName = fruit.name
		end
	end
	local growthName = growthStateName(fieldState)
	if growthName ~= nil then
		observation.growthStateName = tostring(growthName)
	end
	point.checked = true
	point.observation = observation
	if pointIndex < #field.points then
		plan.pointIndex = pointIndex + 1
	elseif fieldIndex < #plan.fields then
		plan.fieldIndex = fieldIndex + 1
		plan.pointIndex = 1
	else
		plan.completed = true
	end
	return true, observation
end

function IAQuestFieldSurvey.getObservationFields()
	local fields = {}
	for _, name in ipairs(OBSERVATION_FIELDS) do
		table.insert(fields, name)
	end
	return fields
end
