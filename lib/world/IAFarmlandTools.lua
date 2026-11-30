--
-- IAFarmlandTools.lua — farmland reclassification, assignment updates and crop normalization.
--
-- Extracted verbatim from IANeighbours.lua (entry-point split); every symbol stays an
-- IANeighbours member so all existing IANeighbours:foo(...) call sites keep working.
--
--- Set place.type to player_farm when on player-owned farmland, else restore basePlaceType (semantic type).
function IANeighbours:reclassifyPlacesByPlayerFarmland()
	-- DISABLED for now — the override causes misleading "waiting at your farm"
    -- notifications for places that aren't semantically farms (e.g. public_place,
    -- workshop, shop) but happen to sit on player-owned farmland.
    
	--return

	--if self.places == nil or g_farmlandManager == nil or g_farmlandManager.getFarmlandAtWorldPosition == nil then
	--	return
	--end
	--for _, place in ipairs(self.places) do
	--	if place == nil or place.id == nil then
	--		-- Skip ephemeral places (e.g. fieldwork with nil id)
	--	elseif place.hasWorldPosition == nil or not place:hasWorldPosition() then
	--		-- No world position yet
	--	elseif place.isPlaceableRelative and place:isPlaceableRelative() and place.x == 0 and place.z == 0 then
	--		-- Unresolved placeable-relative
	--	else
	--		if place.basePlaceType == nil then
	--			place.basePlaceType = place.type
	--		end
	--		local farmland = g_farmlandManager:getFarmlandAtWorldPosition(place.x, place.z)
	--		local playerOwned = farmland ~= nil and farmland.isOwned == true and farmland.farmId ~= 99
	--		if playerOwned then
	--			place.type = "player_farm"
	--		else
	--			place.type = place.basePlaceType
	--		end
	--	end
	--end
end

function IANeighbours:updateFarmlands()
	self:reclassifyPlacesByPlayerFarmland()
	if IANeighbours.debug then
		--IAprintDebug("IANeighbours:updateFarmlands", "Starting farmland update")
	end

	-- Only strip vanilla missions in realistic mode; classic mode leaves them intact.
	if IASettings == nil or type(IASettings.isMissionOfferModeClassic) ~= "function" or not IASettings.isMissionOfferModeClassic() then
		-- Whole map: vanilla contract / mission generation skips fields when isMissionAllowed is false (see e.g. missionTypeContractGenerator).
		if g_fieldManager ~= nil then
			local fieldsList = nil
			if type(g_fieldManager.getFields) == "function" then
				local ok, list = IAsafeCall("IAFarmlandTools.getFields", function()
					return g_fieldManager:getFields()
				end)
				if ok and list ~= nil then
					fieldsList = list
				end
			end
			if fieldsList == nil and type(g_fieldManager.fields) == "table" then
				fieldsList = g_fieldManager.fields
			end
			if fieldsList ~= nil then
				local stripNow = not IANeighbours.didStripVanillaFieldMissionsOnLoad
				if stripNow then
					IANeighbours.didStripVanillaFieldMissionsOnLoad = true
				end
				for _, field in pairs(fieldsList) do
					if field ~= nil then
						field.isMissionAllowed = false
						if stripNow and field.currentMission ~= nil then
							local m = field.currentMission
							local skip = m.iaFieldsOfStoriesMission == true
							if not skip and IAFieldOutcomeMission ~= nil and type(m.getMissionTypeName) == "function" then
								local okT, typeName = IAsafeCall("IAFarmlandTools.isFieldsOfStoriesMission",
									m.getMissionTypeName, m)
								if okT and typeName == IAFieldOutcomeMission.NAME then
									skip = true
								end
							end
							if not skip and m.ownerFarmId == 0 and type(m.delete) == "function" then
								if IANeighbours.debug then
									IAprintDebug("IANeighbours:updateFarmlands", "First-load strip vanilla field mission id=" .. tostring(m.id))
								end
								m:delete()
							end
						end
					end
				end
			end
		end
	else
		-- Classic mode: restore isMissionAllowed so vanilla contracts can exist and aren't removed by the engine.
		if g_fieldManager ~= nil then
			local fieldsList = nil
			if type(g_fieldManager.getFields) == "function" then
				local ok, list = IAsafeCall("IAFarmlandTools.getFields", function()
					return g_fieldManager:getFields()
				end)
				if ok and list ~= nil then
					fieldsList = list
				end
			end
			if fieldsList == nil and type(g_fieldManager.fields) == "table" then
				fieldsList = g_fieldManager.fields
			end
			if fieldsList ~= nil then
				for _, field in pairs(fieldsList) do
					if field ~= nil then
						field.isMissionAllowed = true
					end
				end
			end
		end
	end
	
	local farmlands = g_farmlandManager:getFarmlands()

	local totalFarmlands = 0
	local ownedFarmlands = 0
	local unownedFarmlandsCount = 0
	for _, farmland in pairs(farmlands) do
		if farmland ~= nil then
			totalFarmlands = totalFarmlands + 1
			if farmland.isOwned == true and farmland.farmId ~= 99 then
				ownedFarmlands = ownedFarmlands + 1
			else
				unownedFarmlandsCount = unownedFarmlandsCount + 1
				if farmland.farmId == 0 then
					--farmland:setOwnerFarmId(99)
					--farmland.npcIndex = 0
				end
				--farmland.showOnFarmlandsScreen = false
			end
		end
	end
	if IANeighbours.debug then
		--IAprintDebug("IANeighbours:updateFarmlands", "Total farmlands: "..tostring(totalFarmlands)..", Owned: "..tostring(ownedFarmlands)..", Unowned: "..tostring(unownedFarmlandsCount))
	end
	
	-- First, remove farmlands from assignedFarmlands if they are now owned by player
	local removedCount = 0
	for _, neighbour in pairs(IANeighbours.neighbours) do
		if neighbour ~= nil and neighbour.assignedFarmlands ~= nil then
			local toRemove = {}
			for i, farmlandId in ipairs(neighbour.assignedFarmlands) do
				-- Find farmland by ID
				local farmland = nil
				for _, f in pairs(farmlands) do
					if f ~= nil and f.id == farmlandId then
						farmland = f
						break
					end
				end
				if farmland ~= nil and farmland.isOwned == true and farmland.farmId ~= 99 then
					table.insert(toRemove, i)
					if IANeighbours.debug then
						IAprintDebug("IANeighbours:updateFarmlands", "Removing farmland "..tostring(farmlandId).." from "..neighbour.name.." (now owned by player)")
					end
				end
			end
			-- Remove in reverse order to maintain indices; clear lastCrop for unassigned farmlands
			for i = #toRemove, 1, -1 do
				local farmlandId = neighbour.assignedFarmlands[toRemove[i]]
				table.remove(neighbour.assignedFarmlands, toRemove[i])
				if farmlandId ~= nil then
					if neighbour.assignedFarmlandLastCrop ~= nil then
						neighbour.assignedFarmlandLastCrop[farmlandId] = nil
					end
					if neighbour.assignedFarmlandNextCrop ~= nil then
						neighbour.assignedFarmlandNextCrop[farmlandId] = nil
					end
				end
				removedCount = removedCount + 1
			end
		end
	end
	if IANeighbours.debug and removedCount > 0 then
		--IAprintDebug("IANeighbours:updateFarmlands", "Removed "..tostring(removedCount).." farmlands from neighbours (now owned)")
	end
	
	-- Get all farmer neighbours (job=Farmer and role=Neighbour)
	local farmerNeighbours = {}
	for _, neighbour in pairs(IANeighbours.neighbours) do
		if neighbour ~= nil then
			if IANeighbours.debug then
				--IAprintDebug("IANeighbours:updateFarmlands", "Checking neighbour: "..neighbour.name..", job: "..tostring(neighbour.job)..", role: "..tostring(neighbour.role))
			end
			if neighbour.job == "Farmer" and neighbour.role == "Neighbour" then
				table.insert(farmerNeighbours, neighbour)
				if IANeighbours.debug then
					--IAprintDebug("IANeighbours:updateFarmlands", "Added farmer neighbour: "..neighbour.name)
				end
			end
		end
	end
	
	if IANeighbours.debug then
		--IAprintDebug("IANeighbours:updateFarmlands", "Found "..tostring(#farmerNeighbours).." farmer neighbours")
	end
	
	-- If no farmer neighbours exist, return early
	if #farmerNeighbours == 0 then
		if IANeighbours.debug then
			--IAprintDebug("IANeighbours:updateFarmlands", "No farmer neighbours found, returning early")
		end
		return
	end
	
	-- Track which farmlands are already assigned
	local assignedFarmlandIds = {}
	for _, neighbour in pairs(farmerNeighbours) do
		if neighbour.assignedFarmlands ~= nil then
			if IANeighbours.debug then
				--IAprintDebug("IANeighbours:updateFarmlands", neighbour.name.." has "..tostring(#neighbour.assignedFarmlands).." assigned farmlands")
			end
			for _, farmlandId in ipairs(neighbour.assignedFarmlands) do
				assignedFarmlandIds[farmlandId] = true
			end
		end
	end
	
	-- Assign unowned farmlands to farmer neighbours (only farmlands that actually have fields)
	local unownedFarmlands = {}
	for _, farmland in pairs(farmlands) do
		if farmland ~= nil and farmland.field ~= nil and (farmland.isOwned == false or farmland.farmId == 99) and not assignedFarmlandIds[farmland.id] then
			table.insert(unownedFarmlands, farmland.id)
		end
	end
	
	if IANeighbours.debug then
		--IAprintDebug("IANeighbours:updateFarmlands", "Found "..tostring(#unownedFarmlands).." unowned farmlands to assign")
	end
	
	-- Distribute unowned farmlands evenly among farmer neighbours
	if #unownedFarmlands > 0 then
		local currentNeighbourIndex = 1
		local assignedCount = 0
		for _, farmlandId in ipairs(unownedFarmlands) do
			local neighbour = farmerNeighbours[currentNeighbourIndex]
			if neighbour ~= nil then
				if neighbour.assignedFarmlands == nil then
					neighbour.assignedFarmlands = {}
				end
				table.insert(neighbour.assignedFarmlands, farmlandId)
				assignedCount = assignedCount + 1
				if IANeighbours.debug then
					IAprintDebug("IANeighbours:updateFarmlands", "Assigned farmland "..tostring(farmlandId).." to "..neighbour.name)
				end
				currentNeighbourIndex = currentNeighbourIndex + 1
				if currentNeighbourIndex > #farmerNeighbours then
					currentNeighbourIndex = 1
				end
			end
		end
		if IANeighbours.debug then
			--IAprintDebug("IANeighbours:updateFarmlands", "Assigned "..tostring(assignedCount).." farmlands to farmer neighbours")
		end
	end
	
	-- Sync last crop from field state only when the field has a valid fruit type (e.g. growing or harvested).
	-- When the field has no fruitTypeIndex (plowed/cultivated) we do not overwrite – keep the last known value.
	for _, neighbour in pairs(farmerNeighbours) do
		if neighbour ~= nil and neighbour.assignedFarmlands ~= nil then
			if neighbour.assignedFarmlandLastCrop == nil then
				neighbour.assignedFarmlandLastCrop = {}
			end
			for _, farmlandId in ipairs(neighbour.assignedFarmlands) do
				local farmland = nil
				for _, f in pairs(farmlands) do
					if f ~= nil and f.id == farmlandId then
						farmland = f
						break
					end
				end
				local fieldState = (farmland and farmland.field and farmland.field.fieldState) and farmland.field.fieldState or nil
				local idx = (fieldState and fieldState.fruitTypeIndex ~= nil) and fieldState.fruitTypeIndex or nil
				-- Only update when field has a valid crop index; do not overwrite with nil/0/UNKNOWN (keeps last known value)
				if idx ~= nil and (FruitType.UNKNOWN == nil or idx ~= FruitType.UNKNOWN) and idx ~= 0 then
					local prevLast = neighbour.assignedFarmlandLastCrop ~= nil and neighbour.assignedFarmlandLastCrop[farmlandId] or nil
					neighbour.assignedFarmlandLastCrop[farmlandId] = idx
					-- Update stored next crop only when lastCrop changed or we have none (avoid re-rolling every frame)
					if neighbour.assignedFarmlandNextCrop == nil then
						neighbour.assignedFarmlandNextCrop = {}
					end
					if prevLast ~= idx or neighbour.assignedFarmlandNextCrop[farmlandId] == nil then
						if IANeighbours.gameLoopHelper ~= nil then
							local nextCrop = IANeighbours.gameLoopHelper:getNextCropForField(neighbour, farmlandId)
							neighbour.assignedFarmlandNextCrop[farmlandId] = nextCrop
						end
					end
					if IANeighbours.debug then
						local ft = (g_fruitTypeManager and g_fruitTypeManager.getFruitTypeByIndex) and g_fruitTypeManager:getFruitTypeByIndex(idx)
						local nameStr = (ft and ft.name) or tostring(idx)
						--IAprintDebug("IANeighbours:updateFarmlands", "Sync lastCrop "..tostring(neighbour.name).." farmland "..tostring(farmlandId).." -> "..tostring(nameStr).." ("..tostring(idx)..")")
					end
				elseif idx == nil or idx == 0 or (FruitType.UNKNOWN ~= nil and idx == FruitType.UNKNOWN) then
					-- Bare / fallow: no fruitTypeIndex sync, but still assign planned next crop once (SEED / schedule / outbound XML).
					if neighbour.assignedFarmlandNextCrop == nil then
						neighbour.assignedFarmlandNextCrop = {}
					end
					if neighbour.assignedFarmlandNextCrop[farmlandId] == nil and IANeighbours.gameLoopHelper ~= nil then
						neighbour.assignedFarmlandNextCrop[farmlandId] = IANeighbours.gameLoopHelper:getNextCropForField(neighbour, farmlandId)
					end
				end


				-- Set NPC index for this farmland to the neighbour's registered NPC
				if neighbour.registeredNpc ~= nil then
					farmland.npcIndex = neighbour.registeredNpc.index
				end
			end
		end
	end

	-- First-time only (brand-new save): normalize foreign crops on character-assigned fields to wheat (harvest-ready).
	self:normalizeAssignedFieldCropsOnFirstLoad(farmlands, farmerNeighbours)
	
	if IANeighbours.debug then
		for _, neighbour in pairs(farmerNeighbours) do
			local count = neighbour.assignedFarmlands ~= nil and #neighbour.assignedFarmlands or 0
			--IAprintDebug("IANeighbours:updateFarmlands", tostring(neighbour.name).." has "..tostring(count).." assigned farmlands")
		end
		--IAprintDebug("IANeighbours:updateFarmlands", "Finished farmland update")
	end
end

--- First-time-only pass (runs once on a brand-new save, savegameDirectory == nil): for every farmland just
--- assigned to a Farmer neighbour, read the field's current crop. If a crop is seeded that is NOT in the
--- character's allowed harvest list (IAFieldwork.CHARACTER_HARVEST_FRUIT_NAMES), switch that field to wheat
--- in a harvest-ready state. Empty/fallow fields are left untouched.
-- @param table farmlands g_farmlandManager:getFarmlands() result (kept in sync with caller)
-- @param table farmerNeighbours list of Farmer/Neighbour entries with assignedFarmlands
function IANeighbours:normalizeAssignedFieldCropsOnFirstLoad(farmlands, farmerNeighbours)
	if IANeighbours.didNormalizeAssignedFieldCropsOnFirstLoad == true then
		return
	end
	-- Only on a fresh game start (no persisted savegame yet).
	if g_currentMission == nil or g_currentMission.missionInfo == nil or g_currentMission.missionInfo.savegameDirectory ~= nil then
		return
	end
	if IAFieldwork == nil or type(IAFieldwork.isFruitTypeInCharacterHarvestList) ~= "function" then
		return
	end
	if farmerNeighbours == nil or #farmerNeighbours == 0 then
		return
	end

	-- Wait until assignment actually produced farmlands (field density maps are loaded by the time the mission runs).
	local anyAssigned = false
	for _, neighbour in pairs(farmerNeighbours) do
		if neighbour ~= nil and neighbour.assignedFarmlands ~= nil and #neighbour.assignedFarmlands > 0 then
			anyAssigned = true
			break
		end
	end
	if not anyAssigned then
		return
	end

	local function findFarmland(farmlandId)
		for _, f in pairs(farmlands) do
			if f ~= nil and f.id == farmlandId then
				return f
			end
		end
		return nil
	end

	local convertedCount = 0
	local processedFarmlands = {}

	for _, neighbour in pairs(farmerNeighbours) do
		if neighbour ~= nil and neighbour.assignedFarmlands ~= nil then
			for _, farmlandId in ipairs(neighbour.assignedFarmlands) do
				if not processedFarmlands[farmlandId] then
					processedFarmlands[farmlandId] = true
					local farmland = findFarmland(farmlandId)
					local field = (farmland ~= nil) and farmland.field or nil
					local fieldState = (field ~= nil) and field.fieldState or nil
					local fruitIndex = (fieldState ~= nil) and fieldState.fruitTypeIndex or nil
					-- Only act on fields that actually have a (valid, non-empty) crop seeded.
					local hasCrop = fruitIndex ~= nil and fruitIndex ~= 0
						and (FruitType.UNKNOWN == nil or fruitIndex ~= FruitType.UNKNOWN)
					if hasCrop and not IAFieldwork.isFruitTypeInCharacterHarvestList(fruitIndex) then
						-- Pick a random allowed crop for this field instead of always wheat.
						local newCrop = IAFieldwork.getRandomCharacterHarvestFruitIndex(fruitIndex)
						if newCrop ~= nil and IAFieldwork.enqueueSetFieldToCropHarvestReady(field, newCrop) then
							convertedCount = convertedCount + 1
							-- Keep the neighbour's crop bookkeeping consistent with the new crop.
							if neighbour.assignedFarmlandLastCrop == nil then
								neighbour.assignedFarmlandLastCrop = {}
							end
							neighbour.assignedFarmlandLastCrop[farmlandId] = newCrop
							if IANeighbours.debug then
								local fromFt = (g_fruitTypeManager and g_fruitTypeManager.getFruitTypeByIndex) and g_fruitTypeManager:getFruitTypeByIndex(fruitIndex)
								local fromName = (fromFt and fromFt.name) or tostring(fruitIndex)
								local toFt = (g_fruitTypeManager and g_fruitTypeManager.getFruitTypeByIndex) and g_fruitTypeManager:getFruitTypeByIndex(newCrop)
								local toName = (toFt and toFt.name) or tostring(newCrop)
								IAprintDebug("IANeighbours:normalizeAssignedFieldCropsOnFirstLoad", tostring(neighbour.name) .. " farmland " ..
									tostring(farmlandId) .. ": foreign crop " ..
									tostring(fromName) .. " -> " .. tostring(toName) ..
									" (harvest-ready)")
							end
						end
					end
				end
			end
		end
	end

	IANeighbours.didNormalizeAssignedFieldCropsOnFirstLoad = true
	if IANeighbours.debug then
		IAprintDebug("IANeighbours:normalizeAssignedFieldCropsOnFirstLoad", "Converted "..tostring(convertedCount).." foreign-crop field(s) to wheat (harvest-ready)")
	end
end

-- Reset farmlands to default when there is no active situation on the farmland
-- Rules:
-- - If isOwned=true and farmId is 1, do nothing (player's farmland)
-- - If isOwned=true and farmId is 99, reset it to farmId 0
function IANeighbours:resetFarmlandsToDefault()
	if IANeighbours.debug then
		--IAprintDebug("IANeighbours:resetFarmlandsToDefault", "Starting farmland reset check")
	end
	
	-- Get all active situations
	local activeSituations = self:getAllActiveSituations()
	
	-- Create a set of farmland IDs that have active situations
	local farmlandsWithActiveSituations = {}
	for _, situation in ipairs(activeSituations) do
		if situation ~= nil and situation.farmlandId ~= nil then
			farmlandsWithActiveSituations[situation.farmlandId] = true
		end
	end
	
	-- Get all farmlands
	local farmlands = g_farmlandManager:getFarmlands()
	local resetCount = 0
	
	for _, farmland in pairs(farmlands) do
		if farmland ~= nil then
			-- Check if this farmland has an active situation
			local hasActiveSituation = farmlandsWithActiveSituations[farmland.id] == true
			
			-- Only process if there's no active situation on this farmland
			if not hasActiveSituation then
				-- If isOwned=true and farmId is 1, do nothing (player's farmland)
				if farmland.isOwned == true and farmland.farmId == 1 then
					-- Do nothing, this is the player's farmland
					if IANeighbours.debug then
						--IAprintDebug("IANeighbours:resetFarmlandsToDefault", "Skipping player farmland: "..tostring(farmland.id))
					end
				-- If isOwned=true and farmId is 99, reset it to farmId 0
				elseif farmland.isOwned == true and (farmland.farmId == 99 or farmland.farmId == 2) then
					if IANeighbours.debug then
						IAprintDebug("IANeighbours:resetFarmlandsToDefault", "Resetting farmland "..tostring(farmland.id).." from farmId 99 to 0")
					end
					
					-- Reset farmland to default (farmId 0)
					g_farmlandManager:setLandOwnership(farmland.id, 0)
					farmland:setOwnerFarmId(0)
					-- NPC index is managed by IANeighbours:updateFarmlands() on the 5-second cycle.
					farmland.showOnFarmlandsScreen = true
					if farmland.field ~= nil and farmland.field.fieldState ~= nil then
						farmland.field.fieldState.ownerFarmId = 0
					end
					
					resetCount = resetCount + 1
				end
			end
		end
	end
	
	if IANeighbours.debug then
		--IAprintDebug("IANeighbours:resetFarmlandsToDefault", "Reset "..tostring(resetCount).." farmlands to default")
	end
	
	return resetCount
end
