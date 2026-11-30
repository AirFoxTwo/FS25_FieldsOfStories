--
-- FS25 - InteractiveNeighbours - Quest Rewards
--
-- @Interface: 1.0.0.0
-- @Author: AirFoxTwo
-- @Date: 02.10.2026
-- @Version: 1.0.0.0
-- Applies rewards once a quest runtime completes, without altering the runtime logic.

IAQuestRewards = {}
IAQuestRewards._mt = Class(IAQuestRewards)

--- Relationship points deducted from the quest giver when an active quest fails — its completion
--- time limit elapsed or its standard contract was cancelled in the contracts menu.
IAQuestRewards.TIME_LIMIT_RELATIONSHIP_PENALTY = -100

local function asArray(value)
	return IAHelper_toArray(value)
end

local function rewardData(runtime)
	if runtime == nil or runtime.definition == nil then
		return {}
	end
	if runtime.definition.reward ~= nil then
		return runtime.definition.reward
	end
	if runtime.definition.rewards ~= nil then
		return runtime.definition.rewards
	end
	return {}
end

local function getFarmId()
	if g_currentMission ~= nil and g_currentMission.player ~= nil and g_currentMission.player.farmId ~= nil then
		return g_currentMission.player.farmId
	end
	if g_currentMission ~= nil and g_currentMission.playerSystem ~= nil and g_currentMission.playerSystem.farmId ~= nil then
		return g_currentMission.playerSystem.farmId
	end
	return 1
end

local function localizedText(key, fallback)
	if g_i18n ~= nil and g_i18n.getText ~= nil then
		local text = g_i18n:getText(key)
		if text ~= nil and text ~= "" then
			return text
		end
	end
	return fallback
end

local function callPossible(target, methodName, ...) 
	if target == nil then
		return false
	end
	if type(target[methodName]) ~= "function" then
		return false
	end
	local ok, result = IAsafeCall("IAQuestRewards.invokeTargetMethod", target[methodName], target, ...)
	return ok and result ~= false
end

local function callPossibleWithObject(object, methodName, ...)
	if object == nil then
		return false
	end
	if type(object[methodName]) ~= "function" then
		return false
	end
	local ok, result = IAsafeCall("IAQuestRewards.invokeObjectMethod", object[methodName], object, ...)
	return ok and result ~= false
end

function IAQuestRewards.new(owner)
	local self = setmetatable({}, IAQuestRewards._mt)
	self.owner = owner
	self.granted = {}
	-- Quests already penalized for a time-limit failure (once per run, re-armed on reset).
	self.penalized = {}
	return self
end

function IAQuestRewards:_markGranted(runtime)
	if runtime == nil then
		return
	end
	local key = tostring(runtime.id or runtime.definition and runtime.definition.id or "quest")
	self.granted[key] = true
	runtime.rewardApplied = true
end

--- Re-arm the reward and the failure penalty so they apply again on the next run (repeatable quest / reset).
--- @param string|number|nil id quest id
function IAQuestRewards:resetQuest(id)
	if id == nil then
		return
	end
	local key = tostring(id)
	if self.granted ~= nil then
		self.granted[key] = nil
	end
	if self.penalized ~= nil then
		self.penalized[key] = nil
	end
end

function IAQuestRewards:_grantItems(items)
	if items == nil then
		return false
	end
	local granted = false
	for _, itemDef in ipairs(asArray(items)) do
		local itemName = nil
		local itemCount = 1
		if type(itemDef) == "table" then
			itemName = itemDef.name or itemDef.item or itemDef.type
			itemCount = tonumber(itemDef.count or itemDef.amount or 1) or 1
		else
			itemName = itemDef
		end
		if itemName ~= nil and itemName ~= "" then
			local handled = false
			for _, candidate in ipairs({
				function() return callPossible(g_currentMission, "addItemToInventory", itemName, itemCount, getFarmId()) end,
				function() return callPossible(g_currentMission, "addItem", itemName, itemCount) end,
				function()
					if g_currentMission ~= nil and g_currentMission.playerSystem ~= nil then
						return callPossible(g_currentMission.playerSystem, "addItem", itemName, itemCount, getFarmId())
					end
					return false
				end,
			}) do
				if candidate() then
					handled = true
					granted = true
					break
				end
			end
			if not handled and g_currentMission ~= nil and g_currentMission.addIngameNotification ~= nil and FSBaseMission ~= nil then
				IAsafeCall("IAQuestRewards.showItemRewardNotification",
					g_currentMission.addIngameNotification, g_currentMission,
					FSBaseMission.INGAME_NOTIFICATION_OK,
					string.format(localizedText("ia_quest_reward", "Quest reward: %s"), tostring(itemName)))
			end
		end
	end
	return granted
end

function IAQuestRewards:_grantVehicle(vehicleDef)
	if vehicleDef == nil then
		return false
	end
	if type(vehicleDef) == "string" then
		vehicleDef = { xmlFilename = vehicleDef }
	end
	local candidates = {
		function()
			if g_currentMission ~= nil and g_currentMission.vehicleSystem ~= nil then
				local xmlFilename = vehicleDef.xmlFilename or vehicleDef.filename or vehicleDef.type
				if xmlFilename ~= nil then
					return callPossibleWithObject(g_currentMission.vehicleSystem, "addVehicle", xmlFilename, getFarmId())
				end
			end
			return false
		end,
		function()
			if g_currentMission ~= nil then
				return callPossible(g_currentMission, "addVehicleOnMap", vehicleDef.xmlFilename or vehicleDef.filename or vehicleDef.type, getFarmId())
			end
			return false
		end,
	}
	for _, candidate in ipairs(candidates) do
		if candidate() then
			return true
		end
	end
	return false
end

function IAQuestRewards:_grantPlaceable(placeableDef)
	if placeableDef == nil then
		return false
	end
	if type(placeableDef) == "string" then
		placeableDef = { xmlFilename = placeableDef }
	end
	local candidates = {
		function()
			if g_currentMission ~= nil and g_currentMission.placeableSystem ~= nil then
				local xmlFilename = placeableDef.xmlFilename or placeableDef.filename or placeableDef.type
				if xmlFilename ~= nil then
					return callPossibleWithObject(g_currentMission.placeableSystem, "addPlaceable", xmlFilename, getFarmId())
				end
			end
			return false
		end,
		function()
			if g_currentMission ~= nil then
				return callPossible(g_currentMission, "placePlaceable", placeableDef.xmlFilename or placeableDef.filename or placeableDef.type, getFarmId())
			end
			return false
		end,
	}
	for _, candidate in ipairs(candidates) do
		if candidate() then
			return true
		end
	end
	return false
end

function IAQuestRewards:_grantRelationship(runtime, points)
	local pointsValue = tonumber(points)
	if pointsValue == nil or pointsValue == 0 then
		return false
	end
	local nid = runtime ~= nil and runtime.definition ~= nil and runtime.definition.character or nil
	if nid == nil or IANeighbours == nil or IANeighbours.neighbours == nil then
		return false
	end
	-- IANeighbours.neighbours is an ARRAY filled via table.insert, NOT an id-keyed map:
	-- neighbours[<character id>] returns the neighbour registered at that list position, which is a
	-- different person (e.g. neighbours[1] is the first registered neighbour, not character 1).
	-- Resolve exclusively by character id so rewards/penalties hit the actual quest giver.
	local neighbour = nil
	for _, n in pairs(IANeighbours.neighbours) do
		if n ~= nil and n.id ~= nil and tonumber(n.id) == tonumber(nid) then
			neighbour = n
			break
		end
	end
	if neighbour == nil or type(neighbour.addScore) ~= "function" then
		return false
	end
	neighbour:addScore(pointsValue)
	return true
end

--- Deduct the failure penalty from the quest giver's relationship score (once per run).
--- Called whenever an active run fails: its `timeLimitHours` elapsed, or its standard contract was
--- cancelled in the contracts menu (`IAQuestManager:failQuestFromContract`); re-armed by resetQuest
--- on a fresh run.
-- @param IAQuestRuntime runtime
-- @return boolean true when the penalty was applied
function IAQuestRewards:applyTimeLimitPenalty(runtime)
	if runtime == nil or runtime.status ~= "failed" then
		return false
	end
	local key = tostring(runtime.id or runtime.definition and runtime.definition.id or "quest")
	if self.penalized ~= nil and self.penalized[key] then
		return false
	end
	if not self:_grantRelationship(runtime, IAQuestRewards.TIME_LIMIT_RELATIONSHIP_PENALTY) then
		return false
	end
	if self.penalized ~= nil then
		self.penalized[key] = true
	end
	return true
end

function IAQuestRewards:apply(runtime)
	if runtime == nil or runtime.status ~= "completed" then
		return false
	end
	if self.granted[tostring(runtime.id or runtime.definition and runtime.definition.id or "quest")] then
		return false
	end
	local reward = rewardData(runtime)
	if reward == nil then
		reward = {}
	end
	local applied = false
	if reward.money ~= nil or reward.amount ~= nil or reward.cash ~= nil then
		-- Financial quest rewards are paid through the standard mission system by IAQuestMission
		-- (contract payout on dismiss), not here — this avoids paying the same reward twice.
		applied = true
	end
	if reward.relationship ~= nil then
		if self:_grantRelationship(runtime, reward.relationship) then
			applied = true
		end
	end
	if reward.items ~= nil then
		if self:_grantItems(reward.items) then
			applied = true
		end
	end
	if reward.item ~= nil then
		if self:_grantItems(reward.item) then
			applied = true
		end
	end
	if reward.vehicles ~= nil then
		for _, vehicleDef in ipairs(asArray(reward.vehicles)) do
			if self:_grantVehicle(vehicleDef) then
				applied = true
			end
		end
	end
	if reward.vehicle ~= nil then
		if self:_grantVehicle(reward.vehicle) then
			applied = true
		end
	end
	if reward.placeables ~= nil then
		for _, placeableDef in ipairs(asArray(reward.placeables)) do
			if self:_grantPlaceable(placeableDef) then
				applied = true
			end
		end
	end
	if reward.placeable ~= nil then
		if self:_grantPlaceable(reward.placeable) then
			applied = true
		end
	end
	if applied then
		self:_markGranted(runtime)
	end
	return applied
end

return IAQuestRewards
