--
-- IANeighbourRoster.lua — character roster, portrait texture registration and place-type minima.
--
-- Extracted verbatim from IANeighbours.lua (entry-point split); every symbol stays an
-- IANeighbours member so all existing IANeighbours:foo(...) call sites keep working.
--
--- Register overlay atlases: `iaFosNpc.npc` (map) and `iaFosNpcSm.npc` (small map list).
function IANeighbours.registerNpcMapHotspotTexture()
	if g_overlayManager == nil or g_overlayManager.addTextureConfigFile == nil then
		return
	end
	if not IANeighbours._iaNpcMapHotspotMainRegistered then
		local path = IANeighbours.dir .. "textures/iaNpcMapHotspot.xml"
		if fileExists(path) then
			g_overlayManager:addTextureConfigFile(path, "iaFosNpc")
		end
		IANeighbours._iaNpcMapHotspotMainRegistered = true
	end
	if not IANeighbours._iaNpcMapHotspotSmallRegistered then
		local pathSm = IANeighbours.dir .. "textures/iaNpcMapHotspotSmall.xml"
		if fileExists(pathSm) then
			g_overlayManager:addTextureConfigFile(pathSm, "iaFosNpcSm")
		end
		IANeighbours._iaNpcMapHotspotSmallRegistered = true
	end
end

--- Highest character portrait id (images/<id>.dds) to look for when registering slices.
IANeighbours.CHARACTER_PORTRAIT_MAX_ID = 21

--- Overlay-manager prefix for a character portrait texture config (slice id is `<prefix>.portrait`).
function IANeighbours.getCharacterPortraitSlicePrefix(id)
	return "iaFosChar" .. tostring(id)
end

--- Full slice id (e.g. `iaFosChar3.portrait`) used by GUI bitmaps via setImageSlice.
function IANeighbours.getCharacterPortraitSliceId(id)
	return IANeighbours.getCharacterPortraitSlicePrefix(id) .. ".portrait"
end

--- Register one overlay atlas per character portrait (images/<id>.dds) so GUI bitmaps can use slices.
function IANeighbours.registerCharacterPortraitTextures()
	if g_overlayManager == nil or g_overlayManager.addTextureConfigFile == nil then
		return
	end
	if IANeighbours._characterPortraitTexturesRegistered == nil then
		IANeighbours._characterPortraitTexturesRegistered = {}
	end
	for id = 1, IANeighbours.CHARACTER_PORTRAIT_MAX_ID do
		if not IANeighbours._characterPortraitTexturesRegistered[id] then
			local cfgPath = IANeighbours.dir .. "textures/characters/char_" .. tostring(id) .. ".xml"
			if fileExists(cfgPath) then
				g_overlayManager:addTextureConfigFile(cfgPath, IANeighbours.getCharacterPortraitSlicePrefix(id))
				IANeighbours._characterPortraitTexturesRegistered[id] = true
			end
		end
	end
end

--- Load once per career session (PlayerStyle XML configs for HumanModel neighbours).
function IANeighbours.initPlayerStyleTemplates()
	if IANeighbours.maleStyleTemplate ~= nil then
		return
	end
	local m = PlayerStyle.new()
	m:loadConfigurationXML("dataS/character/playerM/playerM.xml")
	IANeighbours.maleStyleTemplate = m
	local f = PlayerStyle.new()
	f:loadConfigurationXML("dataS/character/playerF/playerF.xml")
	IANeighbours.femaleStyleTemplate = f
end

--- Read the scenario XML and create real NPC engine objects for every farmer neighbour,
--- registering them in g_npcManager BEFORE the engine loads savegame npc.xml.
--- The NPCs are stored in self._preRegisteredNpcs[id] so registerFarmerNPCs() can
--- reassign them to the neighbour objects once those are loaded.
function IANeighbours:preRegisterFarmerNpcNames()
	if g_npcManager == nil or g_npcManager.nameToNPC == nil then
		return
	end
	if self._preRegisteredNpcs ~= nil then
		return  -- already done
	end
	local scenarioPath = Utils.getFilename("default_scenarios/fields_of_stories_scenario.xml", self.dir)
	if scenarioPath == nil or scenarioPath == "" or not fileExists(scenarioPath) then
		if IANeighbours.debug then
			IAprintDebug("IANeighbours:preRegisterFarmerNpcNames", "scenario file not found: " .. tostring(scenarioPath))
		end
		return
	end
	local xmlFile = loadXMLFile("IANeighboursScenarioPreReg", scenarioPath)
	if xmlFile == nil then
		return
	end

	-- Find next NPC index (same logic as registerFarmerNPCs)
	local nextIndex = 0
	if g_npcManager.npcs ~= nil then
		for i = 1, #g_npcManager.npcs do
			if g_npcManager.npcs[i] ~= nil then
				nextIndex = i
			end
		end
		nextIndex = nextIndex + 1
	else
		nextIndex = 1
	end

	self._preRegisteredNpcs = {}
	local rootKey = "scenario.neighbours"
	local i = 0
	local count = 0
	while true do
		local neighbourKey = rootKey .. ".neighbour(" .. i .. ")"
		local nid = getXMLInt(xmlFile, neighbourKey .. "#id", nil)
		if nid == nil then
			break
		end
		local job = getXMLString(xmlFile, neighbourKey .. "#job", nil)
		local role = getXMLString(xmlFile, neighbourKey .. "#role", nil)
		if job == "Farmer" and role == "Neighbour" then
			local npcKey = "FARMER_NPC_" .. tostring(nid)
			local npcName = getXMLString(xmlFile, neighbourKey .. "#name", nil) or ("Farmer " .. tostring(nid))
			local npcIndex = nextIndex + count
			local imagePath = Utils.getFilename("images/" .. tostring(nid) .. ".dds", self.dir)

			local ok, npc = IAsafeCall("IANeighbourRoster.createNPC", function()
				local npcObj = NPC.new()
				npcObj:load("dataS2/npc/farmer/farmer.xml", npcKey, npcName)
				npcObj.index = npcIndex
				npcObj.name = npcKey
				npcObj.title = npcName
				npcObj.imageFilename = imagePath
				return npcObj
			end)
			if ok and npc ~= nil then
				IAHelper_registerNpcInManager(npc, npcIndex)
				g_npcManager.nameToNPC[npcKey] = npc
				self._preRegisteredNpcs[nid] = npc
				count = count + 1
			end
		end
		i = i + 1
	end
	delete(xmlFile)
	if IANeighbours.debug then
		IAprintDebug("IANeighbours:preRegisterFarmerNpcNames", "pre-registered " .. count .. " farmer NPCs")
	end
end

function IANeighbours:registerFarmerNPCs()
	-- Find existing max NPC index in g_npcManager
	local nextIndex = 0
	if g_npcManager ~= nil and g_npcManager.npcs ~= nil then
		for i = 1, #g_npcManager.npcs do
			if g_npcManager.npcs[i] ~= nil then
				nextIndex = i
			end
		end
		nextIndex = nextIndex + 1
	else
		nextIndex = 1
	end
	
	-- Dynamically find all farmer neighbours
	local farmerNeighbours = {}
	for _, neighbour in ipairs(self.neighbours or {}) do
		if neighbour ~= nil and neighbour.job == "Farmer" and neighbour.role == "Neighbour" then
			table.insert(farmerNeighbours, neighbour)
		end
	end
	
	IAprintDebug("IANeighbours:registerFarmerNPCs()", "- registerFarmerNPCs: Gestartet. nextIndex=" .. nextIndex .. ", anzahlFarmer=" .. #farmerNeighbours, nil, nil, nil)
	
	-- Sort by id for deterministic index assignment
	table.sort(farmerNeighbours, function(a, b) return a.id < b.id end)
	
	-- Create REAL NPC engine objects for each farmer neighbour
	for i, neighbour in ipairs(farmerNeighbours) do
		local npcIndex = nextIndex + i - 1
		local npcKey = "FARMER_NPC_" .. tostring(neighbour.id)
		local npcName = neighbour.name or "Farmer"
		local npcImage = neighbour:_characterPortraitImagePathForMap()
		
		IAprintDebug("IANeighbours:registerFarmerNPCs()", "- registerFarmerNPCs: npcIndex=" .. npcIndex .. " npcKey=" .. npcKey .. " npcName=" .. npcName, nil, nil, nil)

		-- Reuse NPC already created by preRegisterFarmerNpcNames() during loadMap()
		local preNpc = self._preRegisteredNpcs ~= nil and self._preRegisteredNpcs[neighbour.id] or nil
		if preNpc ~= nil then
			neighbour.registeredNpc = preNpc
			IAprintDebug("IANeighbours:registerFarmerNPCs()", "- registerFarmerNPCs: reused pre-registered NPC for " .. neighbour.name, nil, nil, nil)
		else
			-- Ensure existing registered NPC also has its index set (from a previous registration, e.g. save reload)
			if neighbour.registeredNpc ~= nil then
				neighbour.registeredNpc.index = npcIndex
				IAprintDebug("IANeighbours:registerFarmerNPCs()", "- registerFarmerNPCs: NPC fuer " .. neighbour.name .. " existiert bereits, update Index auf " .. npcIndex, nil, nil, nil)
				IAHelper_registerNpcInManager(neighbour.registeredNpc, npcIndex)
			end

			IAprintDebug("IANeighbours:registerFarmerNPCs()", "- registerFarmerNPCs: Erstelle NPC " .. npcIndex .. " fuer " .. neighbour.name .. " (key=" .. npcKey .. ")", nil, nil, nil)

			-- Create and load a REAL engine NPC object
			local success, npc = IAsafeCall("IANeighbourRoster.createAndLoadNPC", function()
				local npcObj = NPC.new()
				npcObj:load("dataS2/npc/farmer/farmer.xml", npcKey, npcName)
				npcObj.index = npcIndex  -- Important for farmland.npcIndex assignment in updateFarmlands()
				npcObj.name = npcKey     -- Override XML template default ("Unknown NPC"); must match nameToNPC key so save/reload resolves
				npcObj.title = npcName
				npcObj.imageFilename = npcImage
				return npcObj
			end)

			if success and npc ~= nil then
				IAprintDebug("IANeighbours:registerFarmerNPCs()", "- registerFarmerNPCs: NPC geladen fuer " .. neighbour.name .. " mit Index " .. npcIndex, nil, nil, nil)
				IAHelper_registerNpcInManager(npc, npcIndex)
				if g_npcManager ~= nil and g_npcManager.nameToNPC ~= nil then
					g_npcManager.nameToNPC[npcKey] = npc
				end
				neighbour.registeredNpc = npc
			else
				local errMsg = tostring(npc)
				IAprintDebug("IANeighbours:registerFarmerNPCs()", "- registerFarmerNPCs: FEHLGESCHLAGEN fuer " .. npcName .. ": " .. errMsg, nil, nil, nil)
			end
		end
	end
	
	IAprintDebug("IANeighbours:registerFarmerNPCs()", "- registerFarmerNPCs: Fertig", nil, nil, nil)
end

function IANeighbours:getCharacterPortraitPath(characterId, gender)
	if characterId == nil then
		return nil
	end
	
	local basePath = Utils.getFilename("dataS2/character/npc/portraits/", self.dir)
	
	-- Try specific character portrait
	local filename = string.format("%snpc_%d.dds", basePath, characterId)
	if fileExists(filename) then
		return filename
	end
	
	-- Try PNG fallback
	filename = string.format("%snpc_%d.png", basePath, characterId)
	if fileExists(filename) then
		return filename
	end
	
	return nil
end

function IANeighbours:getDefaultCharacterPortraitPath(gender)
	local basePath = Utils.getFilename("dataS2/character/npc/portraits/", self.dir)
	if gender ~= nil and string.lower(gender) == "female" then
		return string.format("%snpc_default_female.dds", basePath)
	end
	return string.format("%snpc_default_male.dds", basePath)
end

function IANeighbours.clearPlayerStyleTemplates()
	IANeighbours.maleStyleTemplate = nil
	IANeighbours.femaleStyleTemplate = nil
end

--- Minimum required count per place type (character_homebase is dynamic, see getCharacterHomebaseMin).
IANeighbours.PLACE_TYPE_MIN = {
	shop = 5,
	gas_station = 3,
	roadside = 10,
	dirt_road = 10,
	public_place = 10,
	player_farm = 2,
	public_relax_place = 5,
	private_relax_place = 5,
	sell_point = 5,
	church = 1,
	public_infrastructure = 2,
	roadside_trees = 0,
	industry = 2,
	workshop = 2,
	shed = 2,
}

--- Minimum character_homebase count = number of characters (neighbours) in the scenario.
-- @return number
function IANeighbours.getCharacterHomebaseMin()
	if IANeighbours.neighbours == nil then
		return 0
	end
	local n = 0
	for _ in pairs(IANeighbours.neighbours) do
		n = n + 1
	end
	return n
end

--- Minimum required count for one place type.
-- @param string ptype
-- @return number
function IANeighbours.getPlaceTypeMin(ptype)
	if ptype == "character_homebase" then
		return IANeighbours.getCharacterHomebaseMin()
	end
	return IANeighbours.PLACE_TYPE_MIN[ptype] or 0
end

--- Compare place/neighbour ids that may be number or string in XML/runtime.
-- @param number|string|nil a
-- @param number|string|nil b
-- @return boolean
function IANeighbours.idsEqual(a, b)
	if a == nil or b == nil then
		return false
	end
	if a == b then
		return true
	end
	local na, nb = tonumber(tostring(a)), tonumber(tostring(b))
	return na ~= nil and nb ~= nil and na == nb
end

--- Neighbours in stable order (sorted by id).
-- @return table array of IANeighbour
function IANeighbours.getNeighboursInCharacterOrder()
	if IANeighbours.neighbours == nil then
		return {}
	end
	local list = {}
	for _, n in pairs(IANeighbours.neighbours) do
		if n and not n.isDeleted then
			table.insert(list, n)
		end
	end
	table.sort(list, function(a, b)
		local idA = a.id and tonumber(tostring(a.id)) or 0
		local idB = b.id and tonumber(tostring(b.id)) or 0
		return idA < idB
	end)
	return list
end

--- Name of a character by neighbour id (nil when unknown or unnamed).
-- @param number|string|nil characterNumber
-- @return string|nil
function IANeighbours.getCharacterNameByNumber(characterNumber)
	if characterNumber == nil then
		return nil
	end
	for _, n in ipairs(IANeighbours.getNeighboursInCharacterOrder()) do
		if n and IANeighbours.idsEqual(n.id, characterNumber) then
			local name = n.name ~= nil and tostring(n.name):gsub("^%s+", ""):gsub("%s+$", "") or nil
			return (name ~= nil and name ~= "") and name or nil
		end
	end
	return nil
end

--- Display names of the characters owning a character_homebase/shed place (assignedHomebasePlaceIds).
-- @param IAMapPlace|nil place
-- @return string|nil e.g. "Mary Carter / John Carter"
function IANeighbours.getAssignedCharacterNamesForHomebasePlace(place)
	if place == nil or place.id == nil or IANeighbours.neighbours == nil then
		return nil
	end
	local st = string.lower(tostring((place.getSemanticType ~= nil and place:getSemanticType()) or place.type or ""))
	if st ~= "character_homebase" and st ~= "shed" then
		return nil
	end
	local seen = {}
	local out = {}
	for _, n in pairs(IANeighbours.neighbours) do
		if n and not n.isDeleted and n.assignedHomebasePlaceIds ~= nil then
			for _, pid in ipairs(n.assignedHomebasePlaceIds) do
				if IANeighbours.idsEqual(pid, place.id) then
					local key = n.id ~= nil and tostring(n.id) or nil
					if key ~= nil and not seen[key] then
						seen[key] = true
						local nm = (n.name and tostring(n.name):gsub("^%s+", ""):gsub("%s+$", "")) or nil
						out[#out + 1] = (nm ~= nil and nm ~= "") and nm or ("#" .. tostring(n.id))
					end
					break
				end
			end
		end
	end
	if #out == 0 then
		return nil
	end
	return table.concat(out, " / ")
end
