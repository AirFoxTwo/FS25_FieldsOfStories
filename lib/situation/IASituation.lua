IASituation = {}
IASituation._mt = Class(IASituation)
IASituation.id = nil
IASituation.neighbour = nil
IASituation.initialized = false
IASituation.loaded = false
-- When true, pre-AI physical setup (incl. attach) finished at least once; savegames may skip redundant attach on restore.
IASituation.initCommitted = false
IASituation.vehicle = nil
IASituation.attachmentBack = nil
IASituation.attachmentFront = nil
IASituation.positionX = nil
IASituation.positionY = nil
IASituation.positionZ = nil
IASituation.rotation = nil
IASituation.loadStep = 0
IASituation.activeDialog = nil
IASituation.dialogController = nil
IASituation.dialogMessages = {}
IASituation.dialogMessageId = 0
IASituation.farmlandId = nil
IASituation.jobType = nil
IASituation.fertilizeSprayTypeIndex = nil
IASituation.isRestored = nil
-- After XML restore, one shot: if AI still won't start, rerun managePositioning from step 1 (position + attach) before giving up.
IASituation.restoredFieldworkFullSetupTried = false
-- After XML restore, one shot: retry starting the saved AI job before doing the full step-1 setup retry.
IASituation.restoredFieldworkStartRetried = false
-- When true, expiration is not delayed by player proximity (situation can end even if player is nearby)
IASituation.ignorePlayerDistance = nil
IASituation.conversation = nil
IASituation.conversationCurrentId = nil
IASituation.conversationNextOptions = nil
--- True after field-border spawn pose applied in managePositioning (worker-only offset from polygon).
IASituation.iaBorderSpawnPoseApplied = false

-- Drive state enum (integrated from IADriveSituation)
IASituation.DRIVE_STATE_SPAWNING = "spawning"
IASituation.DRIVE_STATE_DRIVING  = "driving"
IASituation.DRIVE_STATE_ARRIVING = "arriving"
IASituation.DRIVE_STATE_COMPLETED = "completed"
IASituation.DRIVE_STATE_STUCK    = "stuck"
-- Drive loadStep constants (parallel range 10-19, separate from fieldwork 1-6)
IASituation.DRIVE_LOADSTEP_SPAWN  = 10
IASituation.DRIVE_LOADSTEP_DRIVE  = 11
IASituation.DRIVE_LOADSTEP_ARRIVE = 12
IASituation.DRIVE_LOADSTEP_DONE   = 19
IASituation.DRIVE_LOADSTEP_SPAWN_ATTACH = 13  -- phase 2: attach implements (one tick after tractor enters physics)
-- A drive whose destination was taken while en route waits this long (wall clock, ms) before re-checking …
IASituation.DRIVE_ARRIVAL_RETRY_BACKOFF_MS = 10000
-- … and aborts (never parks on top of the other unit) after this many blocked arrival checks.
IASituation.DRIVE_ARRIVAL_MAX_BLOCKED_ATTEMPTS = 3
-- A drive is re-targeted to a free place at most this many times (bounds ping-pong between two slots).
IASituation.DRIVE_MAX_RETARGETS = 3

--- Registry that owns the place occupancy API: the neighbour's own IANeighbours instance first,
--- the global instance as fallback (drive methods may run before the neighbour is fully wired).
local function iaNeighboursRegistryFor(situation)
	if situation ~= nil and situation.neighbour ~= nil and situation.neighbour.ianeighbours ~= nil then
		return situation.neighbour.ianeighbours
	end
	return IANeighbours
end

function IASituation.new(config,neighbour,place,vehicle,farmlandId,attachmentBack,attachmentFront,jobType,isRestored,seedFruitTypeIndexOverride)
	local self = setmetatable({}, IASituation._mt)
	
	if place ~= nil then
		self.place = place
		self.positionX = place.x
		self.positionY = place.y
		self.positionZ = place.z
		self.rotation = place.rotation
	end

	self.config = config
	self.id = config.id
    self.neighbour = neighbour
	self.isRestored = isRestored

	local effectiveJobType = jobType
	if IAFieldwork ~= nil and type(IAFieldwork.resolveFieldworkJobTypeForSituation) == "function" then
		local r = IAFieldwork.resolveFieldworkJobTypeForSituation(config, jobType)
		if r ~= nil then
			effectiveJobType = r
		end
	end
	
	-- Use characterVisibility from config, with fallback to "yes"
	-- Handle "random" case by randomly selecting between "yes", "no", and "in_car"
	local configVisibility = config.characterVisibility or "yes"
	if configVisibility == "random" then
		local randomOptions = {"yes", "no", "in_car"}
		local randomIndex = math.random(1, #randomOptions)
		self.characterVisibility = randomOptions[randomIndex]
	else
		self.characterVisibility = configVisibility
	end
	if effectiveJobType ~= nil then
		self.characterVisibility = "no"
	end
	
	self.vehicle = vehicle
	self.attachmentBack = attachmentBack
	self.attachmentFront = attachmentFront
	self.farmlandId = farmlandId
	self.farmland = nil
	local farmlands = g_farmlandManager:getFarmlands()
	for _, farmland in pairs(farmlands) do
		if farmland ~= nil and farmland.id == self.farmlandId then
			self.farmland = farmland
			self.positionX = farmland.field.posX
			self.positionZ = farmland.field.posZ
			self.positionY = MathUtil.round(getTerrainHeightAtWorldPos(g_terrainNode, self.positionX, 0, self.positionZ), 1)
			self.rotation = 0
		end
	end

	-- Roadside on-foot: move spawn 4 m further to the road shoulder (same lateral as spline sample: (-dz,dx), opposite of up×forward).
	if self.vehicle == nil and self.farmland == nil and self.place ~= nil then
		local sem = (self.place.getSemanticType ~= nil and self.place:getSemanticType()) or self.place.type
		local ptype = sem ~= nil and string.lower(tostring(sem)) or ""
		if ptype == "roadside" then
			local rot = self.place.rotation or 0
			local fwdX, fwdZ = MathUtil.getDirectionFromYRotation(rot)
			local rightX, _, rightZ = MathUtil.crossProduct(0, 1, 0, fwdX, 0, fwdZ)
			local d = -2
			self.positionX = (self.positionX or 0) + rightX * d
			self.positionZ = (self.positionZ or 0) + rightZ * d
			if g_terrainNode ~= nil and self.positionX ~= nil and self.positionZ ~= nil then
				self.positionY = MathUtil.round(getTerrainHeightAtWorldPos(g_terrainNode, self.positionX, 0, self.positionZ), 1)
			end
		end
	end
	
	self.jobType = effectiveJobType
	self.initialized = false
	self.loadStep = 0
	self.initCommitted = false
	self.dialogMessageId = 0
	self.dialogMessages = {}
	self.iaBorderSpawnPoseApplied = false
	self.createdAt = nil  -- Track when situation was created (for expiration)
	self.startedAt = nil  -- Track when situation was started (in game hours)
	-- Per-situation random expiry jitter (0..59 minutes) added on top of config.maxDuration so that
	-- situations do not all expire (and trigger regeneration) on the same full game hour. This spreads
	-- the heavy selectRandomPlaceForSituation/generateNewSituation work across many frames instead of one.
	self.expireRandomOffsetMinutes = math.random(0, 59)
	self._forceExpired = false  -- set to true to bypass time-based expiration (e.g. drive completed)
	self.currentAiJob = nil
	--- Consecutive loadStep-5 managePositioning ticks (~5s real time each) while AI reports active, speed below FIELDWORK_NO_MOVE_SPEED_KPH, and job not paused.
	self._fieldworkNoMoveTick = 0
	--- Incremented once per managePositioning() visit while loadStep == 5 (same cadence as game5Seconds).
	self._fieldworkManagePositioningTick = 0
	--- When set: do not treat "AI inactive" as finished until _fieldworkManagePositioningTick reaches this value (after proximity/conv resume).
	self._fieldworkInactiveCompleteAllowTick = nil
	--- After grace, AI still inactive: how many times we reran loadStep 1..4 (border reposition) instead of completeFieldwork.
	self._fieldworkInactiveRepositionAttempts = 0
	--- Accumulated real-time ms during which the AI job was active in loadStep 5 (used to decide whether "AI inactive" should respawn from step 1 or simply complete fieldwork).
	self.aiJobActiveElapsedMs = 0
	self.restoredFieldworkFullSetupTried = false
	self.restoredFieldworkStartRetried = false
	-- Player proximity hold: pause AI when player within PAUSE_ENTER_DISTANCE, resume when beyond PAUSE_LEAVE_DISTANCE (called once per enter/leave).
	self.playerHoldActive = false
	--After closing situation conversation while still beside the vehicle: AI is resumed immediately; while true, proximity pause is skipped until player leaves PAUSE_ENTER_DISTANCE
	-- or enters a vehicle.
	self.fieldworkPauseSuppressedAfterConversation = false
	-- When AI is paused and vehicle at 0 kph for 5s, NPC is shown; cleared when player leaves.
	self.npcVisibleWhilePaused = false
	self.pausedAtZeroSpeedTimer = 0
	-- Seconds accumulated with getLastSpeed() >= 0.5 while player in encounter (for on-foot NPC hide hysteresis)
	self.encounterSpeedAboveHalfTimer = 0
	-- After on-foot show: call npc:updatePosition() only this many frames (cab snap) — not every frame (fights look-at / wobble)
	self.npcPostShowPoseSyncFrames = 0
	-- One-shot: custom style applied to vehicle in-cab character (AI driver) from neighbour's style.
	self.vehicleCharacterStyleApplied = false

	-- Drive situation fields (integrated from IADriveSituation; initialized when config.type == "ia_drive")
	if config.type == "ia_drive" then
		self.driveState = IASituation.DRIVE_STATE_SPAWNING
		self.driveStartTime = nil
		self.driveStuckTimer = 0
		self.driveLastKnownX = nil
		self.driveLastKnownZ = nil
		self.driveTargetWaypointId = nil
		self.driveSourceWaypointId = nil
		self.driveTargetMarkerIndex = nil
		self.driveNeedsHomebaseSwap = false
		self.driveHomebasePlace = nil
		self.driveTargetPlace = nil
		self.sourcePlace = nil
		self._driveAdWasStarted = nil
		self._driveAdStartAttempts = nil
		self._driveAdStartedThisTick = nil
		self._driveSpawnPhase = nil   -- 1=position tractor, 2=attach implements, nil=done
		self._driveDriverStyleApplied = nil
		-- Destination taken on arrival: retry/abort bookkeeping and the places this drive claimed.
		self.driveArrivalBlockedCount = 0
		self.driveArrivalRetryAtMs = nil
		self.driveReservedPlaces = nil
		self.driveRetargetCount = 0
		self._driveArrivalAbortLogged = nil
	else
		self.driveState = nil
		self.driveTargetPlace = nil
		self.sourcePlace = nil
	end

	-- Conversation: load from mod conversations/<neighbour id>/<situation id>/<variant 1..x>/ (XML + sounds); variant chosen at random — not conversation_generation/
	-- Drive situations have no conversations; skip loading.
	if config.type ~= "ia_drive" then
		self.conversation = IAConversation.new()
		local convDir = IAConversation.MOD_CONVERSATIONS_ROOT .. "/" .. tostring(self.neighbour.id) .. "/" .. tostring(self.id)
		self.conversation:loadFromDirectory(convDir, true)
		self:buildConversationMainMenuOptions()
	else
		self.conversation = nil
	end
	self.conversationCurrentId = 0
	self.conversationNextOptions = nil

	-- Resolve seed fruit type for SEED jobs: override (next crop) first, then config, then BARLEY fallback
	if self.jobType == IAFieldwork.JobType.SEED then
		if seedFruitTypeIndexOverride ~= nil and type(seedFruitTypeIndexOverride) == "number" then
			self.seedFruitTypeIndex = seedFruitTypeIndexOverride
		else
			self.seedFruitTypeIndex = self:getSeedFruitTypeIndexFromConfig()
			if self.seedFruitTypeIndex == nil then
				self.seedFruitTypeIndex = FruitType.BARLEY  -- fallback
			end
		end
	else
		self.seedFruitTypeIndex = nil
	end

	if IAFieldwork ~= nil and IAFieldwork.isFertilizeJobType(self.jobType) and type(IAFieldwork.getFertilizeSprayTypeIndexForJobType) == "function" then
		self.fertilizeSprayTypeIndex = IAFieldwork.getFertilizeSprayTypeIndexForJobType(self.jobType)
	else
		self.fertilizeSprayTypeIndex = nil
	end

    return self
end

-- Resolve config.seedFruitTypeIndex to a fruit type index. config.seedFruitTypeIndex is a single value (string or number), NOT an array.
-- @return number|nil - Fruit type index for use with setSeedFruitType / FieldUpdateTask:setFruit
function IASituation:getSeedFruitTypeIndexFromConfig()
	if self.config == nil or self.config.seedFruitTypeIndex == nil or self.config.seedFruitTypeIndex == "" then
		return nil
	end
	local value = self.config.seedFruitTypeIndex
	local asNumber = tonumber(value)
	if asNumber ~= nil then
		return asNumber
	end
	if g_fruitTypeManager == nil then
		return nil
	end
	local fruitTypes = g_fruitTypeManager:getFruitTypes()
	if fruitTypes == nil then
		return nil
	end
	local nameLower = string.lower(tostring(value))
	for _, fruitType in ipairs(fruitTypes) do
		if fruitType ~= nil and fruitType.name ~= nil and string.lower(fruitType.name) == nameLower then
			if IANeighbours.debug then
				IAprintDebug("IASituation:getSeedFruitTypeIndexFromConfig", "Fruit Type: "..tostring(fruitType.name)..", Index: "..tostring(fruitType.index))
			end
			return fruitType.index
		end
	end
	return nil
end

function IASituation:initialize()
	if self.initialized then
		return
	end

    if self.neighbour == nil then
        return false
    end

	-- Track creation time for expiration checking
	-- Note: gameSeconds should be passed when calling initialize, but for now we'll set it when available
	-- This will be set properly when isExpired is called with gameSeconds
	
	-- Set startedAt using getCurrentGameHours when scenario is initialized
	if self.startedAt == nil then
		self.startedAt = getCurrentGameHours()
	end

	-- Minimum real-time guard: situations must exist for at least 2 real minutes
	-- before game-time expiration can apply. This prevents mass-expiration when the
	-- player exits fast-forward (timeScale > 500).
	if self.createdWallClockSec == nil then
		self.createdWallClockSec = IANeighbours._wallClockSec or 0
	end
	
	self.initialized = true
	-- The place this situation occupies is protected by the situation itself from here on (the caller
	-- assigns activeSituation before initialize()), so the pending selection claim has done its job.
	-- A drive's `place` is only the slot it leaves, so it keeps the claim for its target scenario.
	if self.place ~= nil and (self.config == nil or self.config.type ~= "ia_drive") then
		local innSelection = iaNeighboursRegistryFor(self)
		if innSelection ~= nil and type(innSelection.releasePlaceSelectionForNeighbour) == "function" then
			innSelection:releasePlaceSelectionForNeighbour(self.neighbour, self.place)
		end
	end
	self:setSituationAttributeOnIANeighbourVehicles()
	local preserve = self:shouldPreserveSavedFieldworkPresence()
	local isDriveRestore = (self.config ~= nil and self.config.type == "ia_drive" and self.isRestored == true)
	if preserve then
		self:applyPreservedFieldworkPresenceDesiredOnly()
	elseif isDriveRestore then
		-- Restored drive: set desired presence only, no reconcile (mirrors fieldwork preserve).
		-- _driveStepSpawning handles show + position when the drive state machine runs.
		if self.vehicle ~= nil and IAEquipmentPresence ~= nil then
			IAEquipmentPresence.State.setDesiredSituationMain(self.vehicle,
				IAEquipmentPresence.State.buildPoseFromIA(self.vehicle))
		end
		-- Show NPC in-car for restored drives
		if self.neighbour ~= nil and self.neighbour.updateNPCName ~= nil then
			self:safePcall("initialize drive restore updateNPCName", function()
				self.neighbour:updateNPCName(true)
			end)
		end
	else
		self:applyInitialConvoyHiddenPresence()
	end
	--self:clearFieldMissionForFieldwork() -- not necessary anymore, fieldwork missions are autom. removed when the farmid changes
	self:notifyPlayerFarmArrivalIfApplicable()
    return true
end

--- New situations (not restored from savegame) at a player_farm place: show an in-game notification with the neighbour's name.
--- Skipped for neighbours that belong to the player's farm (scenario.xml belongsToFarm="true"), since they live there.
function IASituation:notifyPlayerFarmArrivalIfApplicable()
	if self.isRestored == true then
		return
	end
	if self.place == nil or self.place.type ~= "player_farm" then
		return
	end
	if self.neighbour ~= nil and self.neighbour.belongsToFarm == true then
		return
	end
	if g_currentMission == nil or g_currentMission.addIngameNotification == nil or FSBaseMission == nil or g_i18n == nil or g_i18n.getText == nil then
		return
	end
	local tpl = g_i18n:getText("ingame_situation_at_player_farm")
	if tpl == nil or tpl == "" then
		return
	end
	local neighbourName = (self.neighbour ~= nil and self.neighbour.name) or ""
	local text = string.format(tpl, tostring(neighbourName))
	IAsafeCall("IASituation.showNotification", function()
		g_currentMission:addIngameNotification(FSBaseMission.INGAME_NOTIFICATION_OK, text)
	end)
end

-- When this is a fieldwork situation, remove or make unavailable the field's current mission so our situation owns the field work.
function IASituation:clearFieldMissionForFieldwork()
	if self.jobType == nil then
		return
	end
	if self.farmland == nil or self.farmland.field == nil then
		return
	end
	local field = self.farmland.field
	local mission = field.currentMission
	if mission ~= nil and g_currentMission ~= nil and g_currentMission.aiSystem ~= nil then
		g_currentMission.aiSystem:removeJob(mission)
	end
	field.currentMission = nil
end

-- Set activeSituationId and situation reference on IANeighbourVehicle instances (main vehicle and attachments).
-- Tells presence reconcile that a vehicle belongs to an active situation; situation ref used e.g. for roadside offset in findRelativePositionNpc.
function IASituation:setSituationAttributeOnIANeighbourVehicles()
	if self.id == nil then
		return
	end
	local function markSituationVehicle(ia)
		if ia == nil then
			return
		end
		ia.activeSituationId = self.id
		ia.situation = self
		if ia.clearOffSituationParking ~= nil then
			ia:clearOffSituationParking()
		end
		if IAEquipmentPresence ~= nil then
			IAEquipmentPresence.State.stripHomebaseDesiredForSituationMember(ia)
		end
	end
	markSituationVehicle(self.vehicle)
	markSituationVehicle(self.attachmentBack)
	markSituationVehicle(self.attachmentFront)

	-- When the front attachment is a header with a paired trailer, hide the trailer too.
	-- The header is in the situation convoy but the trailer stays behind; without this the
	-- trailer remains visible in the empty homebase slot while its header is in the field.
	if self.attachmentFront ~= nil
		and self.attachmentFront.headerTrailerExternalId ~= nil
		and self.neighbour ~= nil
		and self.neighbour.vehicles ~= nil
		and IAEquipmentPresence ~= nil
		and IAEquipmentPresence.State ~= nil
		and IAEquipmentPresence.Reconcile ~= nil then
		local trailerExtId = tostring(self.attachmentFront.headerTrailerExternalId)
		for _, ia in pairs(self.neighbour.vehicles) do
			if ia ~= nil and tostring(ia.externalId) == trailerExtId then
				IAprintDebug("IASituation:setSituationAttributeOnIANeighbourVehicles()", "Hiding header trailer: " .. tostring(ia.externalId or ia.uniqueId or "?"), self.neighbour, ia, self)
				IAEquipmentPresence.State.stripHomebaseDesiredForSituationMember(ia)
				IAEquipmentPresence.State.setDesiredHidden(ia)
				-- Clear ia-level parking fields too, otherwise tryTrustSavedHomebaseSlot
				-- reclaims the old slot and re-spawns the trailer in the same tick.
				ia.parkingPlaceId = nil
				ia.parkingPlaceSemantic = nil
				if IAEquipmentPresence.Reconcile.reconcileVehicle ~= nil then
					IAEquipmentPresence.Reconcile.reconcileVehicle(ia)
				end
				break
			end
		end
	end
end

---New situation: hide all convoy wrappers immediately (main + attachments). Drive situations leave the main vehicle visible so _doSpawning resolves the source waypoint from its
--- current position.
function IASituation:applyInitialConvoyHiddenPresence()
	if IAEquipmentPresence == nil or IAEquipmentPresence.State == nil then
		return
	end
	local isDrive = (self.config ~= nil and self.config.type == "ia_drive")
	if self.vehicle ~= nil and not isDrive then
		IAprintDebug("IASituation:applyInitialConvoyHiddenPresence()", "Setting desired hidden for: "..tostring(self.vehicle.vehicleName or self.vehicle.name or
			self.vehicle.xmlFilename), self.neighbour, self.vehicle, nil)
		IAEquipmentPresence.State.setDesiredHidden(self.vehicle)
	end
	-- Attachments: spawnConvoy() handles showing + attaching them at the correct position.
	-- For drives, the vehicle stays visible and attachments are set up in _driveStepSpawning.
	-- For non-drives, hide attachments so managePositioning can show them at the correct pose.
	if not isDrive then
		if self.attachmentBack ~= nil then
			IAprintDebug("IASituation:applyInitialConvoyHiddenPresence()", "Setting desired hidden for: "..tostring(self.attachmentBack.vehicleName or self.attachmentBack.name or
				self.attachmentBack.xmlFilename), self.neighbour, self.attachmentBack, nil)
			IAEquipmentPresence.State.setDesiredHidden(self.attachmentBack)
		end
		if self.attachmentFront ~= nil then
			IAprintDebug("IASituation:applyInitialConvoyHiddenPresence()", "Setting desired hidden for: "..tostring(self.attachmentFront.vehicleName or self.attachmentFront.name or
				self.attachmentFront.xmlFilename), self.neighbour, self.attachmentFront, nil)
			IAEquipmentPresence.State.setDesiredHidden(self.attachmentFront)
		end
		self:reconcileSituationPresence()
	end
	-- Drives: no reconcile here — spawnConvoy() in _driveStepSpawning handles everything
	-- after the vehicle is positioned at the source WP. Reconciling now would attach
	-- implements at the pre-teleport position.
end

--- Ordered convoy list for presence reconcile: main vehicle first, then attachments / other fleet members in this situation.
-- Includes self.attachmentBack/Front, optional extra refs, and any neighbour vehicle with matching activeSituationId.
-- @param ... IANeighbourVehicle optional extra wrappers to include (e.g. captured before a step clears a field)
-- @return table array of IANeighbourVehicle
function IASituation:collectSituationConvoyForPresence(...)
	local seen = {}
	local main = self.vehicle
	local attachments = {}

	local function isMain(ia)
		return main ~= nil and ia == main
	end

	local function addConvoyMember(ia)
		if ia == nil or seen[ia] then
			return
		end
		seen[ia] = true
		if isMain(ia) then
			return
		end
		table.insert(attachments, ia)
	end

	for i = 1, select("#", ...) do
		addConvoyMember(select(i, ...))
	end
	addConvoyMember(self.attachmentBack)
	addConvoyMember(self.attachmentFront)

	if self.neighbour ~= nil and self.neighbour.vehicles ~= nil and self.id ~= nil then
		local sid = tostring(self.id)
		for _, ia in pairs(self.neighbour.vehicles) do
			if ia ~= nil and ia.activeSituationId ~= nil and tostring(ia.activeSituationId) == sid then
				addConvoyMember(ia)
			end
		end
	end

	local convoy = {}
	if main ~= nil then
		seen[main] = true
		table.insert(convoy, main)
	end
	for _, ia in ipairs(attachments) do
		table.insert(convoy, ia)
	end
	return convoy
end

--- Reconcile presence for this situation's main vehicle and all convoy attachments.
-- @param ... IANeighbourVehicle|nil optional extra vehicles to reconcile (in addition to collectSituationConvoyForPresence)
function IASituation:reconcileSituationPresence(...)
	if IAEquipmentPresence == nil or IAEquipmentPresence.Reconcile == nil then
		return
	end
	local convoy = self:collectSituationConvoyForPresence(...)
	if #convoy == 0 then
		IAprintDebug("IASituation:reconcileSituationPresence()", "No convoy vehicles to reconcile", self.neighbour, nil, self)
		return
	end
	for _, ia in ipairs(convoy) do
		if ia ~= nil then
			self:safePcall("reconcileSituationPresence vehicle", function()
				IAprintDebug("IASituation:reconcileSituationPresence()", "Reconciling vehicle: "..tostring(ia.vehicleName or ia.name or ia.xmlFilename), self.neighbour, ia, self)
				IAEquipmentPresence.Reconcile.reconcileVehicle(ia)
			end)
		end
	end
end

function IASituation:buildSituationMainPose()
	if self.positionX == nil or self.positionZ == nil then
		return nil
	end
	local y = self.positionY
	if g_terrainNode ~= nil then
		y = getTerrainHeightAtWorldPos(g_terrainNode, self.positionX, 0, self.positionZ) + 0.2
	end
	return {
		x = self.positionX,
		y = y,
		z = self.positionZ,
		rotation = self.rotation or 0
	}
end

-- Clear activeSituationId and situation reference from IANeighbourVehicle instances (main vehicle and attachments).
function IASituation:clearSituationAttributeFromIANeighbourVehicles()
	local cleared = {}
	local function clear(ia)
		if ia == nil or cleared[ia] then
			return
		end
		cleared[ia] = true
		ia.activeSituationId = nil
		ia.situation = nil
	end
	clear(self.vehicle)
	clear(self.attachmentBack)
	clear(self.attachmentFront)

	-- Clear any additional fleet wrapper tagged by this situation as well. This
	-- keeps departure/expiry cleanup symmetric with collectSituationConvoyForPresence
	-- and avoids stale in-situation ownership preventing homebase reconciliation.
	if self.neighbour ~= nil and self.neighbour.vehicles ~= nil then
		local situationId = self.id ~= nil and tostring(self.id) or nil
		for _, ia in pairs(self.neighbour.vehicles) do
			if ia ~= nil and ((situationId ~= nil and ia.activeSituationId ~= nil
				and tostring(ia.activeSituationId) == situationId) or ia.situation == self) then
				clear(ia)
			end
		end
	end
end

-- Check if the situation has expired.
-- When ignorePlayerDistance is false, an otherwise-expired situation is not considered expired while the player is nearby.
-- @return boolean - true if expired, false otherwise
function IASituation:isExpired()
	-- Situations can be force-expired (e.g. drive completed, not time-based)
	if self._forceExpired then
		return true
	end
	-- If startedAt is not set, cannot check expiration
	if self.startedAt == nil then
		return false
	end

	local realSeconds = nil
	if self.createdWallClockSec ~= nil and IANeighbours._wallClockSec ~= nil then
		realSeconds = IANeighbours._wallClockSec - self.createdWallClockSec
	end

	local timeExpired = false
	if self.jobType ~= nil then
		-- Fieldwork: expires as soon as the AI job completes (loaded == true).
		-- Do NOT gate this behind a realtime minimum — the AI genuinely finished,
		-- and delaying expiration would strand the farmer at the field across
		-- fast-forwarded day/month boundaries.
		timeExpired = (self.loaded == true)
	else
		-- Drive situations: only _forceExpired (arrived/stuck) expires them; game-time expiry is disabled
		-- so fast time speed does not kill them mid-drive.
		if self.config ~= nil and self.config.type == "ia_drive" then
			return false
		end
		-- If config or maxDuration is not set, situation doesn't expire
		if self.config == nil or self.config.maxDuration == nil then
			return false
		end

		-- Minimum real-time guard: situations must exist for at least 2 real minutes
		-- before game-time maxDuration expiration can apply. This prevents mass-expiration
		-- when the player exits fast-forward (timeScale > 500) where weeks of game-time
		-- elapsed in seconds of real time.
		if realSeconds ~= nil and realSeconds < 120 then
			return false
		end

		local currentGameHours = getCurrentGameHours()
		local elapsedHours = currentGameHours - self.startedAt
		-- Add the per-situation random jitter (0..59 min) so expirations (and regenerations) are staggered.
		local maxDurationHours = self.config.maxDuration + ((self.expireRandomOffsetMinutes or 0) / 60)
		timeExpired = (elapsedHours >= maxDurationHours)

		-- Realtime max expiration: situation also expires when real time exceeds
		-- (maxDuration * 12) minutes, regardless of game-time progress.
		if not timeExpired and realSeconds ~= nil and self.config.maxDuration ~= nil then
			local realMaxSeconds = self.config.maxDuration * 12 * 60
			if realSeconds >= realMaxSeconds then
				timeExpired = true
			end
		end
	end

	if not timeExpired then
		return false
	end
	-- Time-expired: do not consider expired while player is nearby unless ignorePlayerDistance is set,
	-- or unless this is a completed fieldwork situation (loaded == true) — the farmer genuinely
	-- finished and an empty vehicle sitting on the field looks broken.
	if not self.ignorePlayerDistance
		and self:isPlayerNearbyAtPosition()
		and not (self.jobType ~= nil and self.loaded == true) then
		return false
	end
	return true
end

-- Called by IANeighbour when the situation has expired, before delete(). Records completion state to the neighbour (e.g. SEED last/next crop).
function IASituation:onExpired()
	if self.jobType ~= IAFieldwork.JobType.SEED or self.farmlandId == nil or self.seedFruitTypeIndex == nil or self.neighbour == nil then
		return
	end
	local neighbour = self.neighbour
	if neighbour.assignedFarmlandLastCrop == nil then
		neighbour.assignedFarmlandLastCrop = {}
	end
	neighbour.assignedFarmlandLastCrop[self.farmlandId] = self.seedFruitTypeIndex
	if neighbour.assignedFarmlandNextCrop == nil then
		neighbour.assignedFarmlandNextCrop = {}
	end
	if IANeighbours.gameLoopHelper ~= nil then
		local nextCrop = IANeighbours.gameLoopHelper:getNextCropForField(neighbour, self.farmlandId)
		neighbour.assignedFarmlandNextCrop[self.farmlandId] = nextCrop
	end
	if IANeighbours.debug then
		local idx = self.seedFruitTypeIndex
		local ft = (g_fruitTypeManager and g_fruitTypeManager.getFruitTypeByIndex) and g_fruitTypeManager:getFruitTypeByIndex(idx)
		local nameStr = (ft and ft.name) or tostring(idx)
		IAprintDebug("IASituation:onExpired", "SEED done: "..tostring(neighbour.name).." farmland "..tostring(self.farmlandId).." lastCrop -> "..tostring(nameStr).." ("..tostring(idx)..")")
	end
end

function IASituation:delete(opts)
	if not self.initialized then
		return
	end
	opts = opts or {}

	-- Cleanup drive resources before teardown
	if self.config ~= nil and self.config.type == "ia_drive" then
		IAprintDebug("IASituation:delete", "Drive situation cleanup", self.neighbour, self.vehicle, self)
		self:safePcall("delete drive cleanup", function()
			self:_driveCleanup()
		end)
	end
	-- Never leave a drive destination claim behind (covers forced/aborted teardown; idempotent).
	self:safePcall("delete releaseDrivePlaceReservations", function()
		self:_releaseDrivePlaceReservations()
	end)

	-- [FOS_TEST] instrumentation: situation is ending
	if IATestRunner ~= nil and type(IATestRunner.onSituationComplete) == "function" then
		IATestRunner.onSituationComplete(self, "delete")
	end

	-- Stop AI / remove job first so field ownership and FieldUpdateTask run in a stable state
	if self.vehicle ~= nil and self.farmlandId ~= nil and self.vehicle.resumeAIJob ~= nil then
		self:safePcall("delete resumeAIJob", function()
			self.vehicle:resumeAIJob(self.farmlandId)
		end)
	end
	local function stopIaVehicle(iaVeh)
		if iaVeh ~= nil and iaVeh.stopAIJob ~= nil then
			self:safePcall("delete stopAIJob", function()
				iaVeh:stopAIJob()
			end)
		end
	end
	stopIaVehicle(self.vehicle)
	stopIaVehicle(self.attachmentBack)
	stopIaVehicle(self.attachmentFront)
	if self.currentAiJob ~= nil and g_currentMission ~= nil and g_currentMission.aiSystem ~= nil then
		self:safePcall("delete aiSystem.removeJob(currentAiJob)", function()
			g_currentMission.aiSystem:removeJob(self.currentAiJob)
		end)
		self.currentAiJob = nil
	end

	if self.jobType ~= nil then
		self:safePcall("delete clearFieldMissionForFieldwork", function()
			self:clearFieldMissionForFieldwork()
		end)
	end

	-- Fieldwork still in managePositioning before step 6: step 5 already ran completeFieldwork+unblock; step 6+ must not run them again
	local needsFieldworkFinish = self.jobType ~= nil and (self.loadStep == nil or self.loadStep < 6)
	if needsFieldworkFinish then
		self:safePcall("delete completeFieldwork", function()
			self:completeFieldwork()
		end)
		self:safePcall("delete unblockFarmland (incomplete fieldwork)", function()
			self:unblockFarmland()
		end)
	end

	-- Same order as IANeighbour:handleActiveSituation() before this refactor
	if self.neighbour ~= nil and self.neighbour.addSituationToHistory ~= nil then
		self:safePcall("delete addSituationToHistory", function()
			self.neighbour:addSituationToHistory(self)
		end)
	end
	self:safePcall("delete onExpired", function()
		self:onExpired()
	end)

	-- Clear situation attribute on IANeighbourVehicle instances so presence reconcile may hide them on next pass.
	self:clearSituationAttributeFromIANeighbourVehicles()

	-- Always unblock farmland if this situation blocked it (fieldwork situations; idempotent if already unblocked)
	-- This is important for teardown paths (e.g. "Remove Mod") where we need the field to become available again.
	if self.farmlandId ~= nil and self.farmland ~= nil and self.unblockFarmland ~= nil then
		self:safePcall("unblockFarmland", function()
			self:unblockFarmland()
		end)
	end

	if self.neighbour ~= nil then
		local okRm, errRm = IAsafeCall("IASituation.removeNPCSpot",
			function() self.neighbour:removeNPCSpot() end)
		if not okRm and IANeighbours.debug then
			IAprintDebug("IASituation:delete", "removeNPCSpot situation=" .. tostring(self.id) .. ": " .. tostring(errRm))
		end
	end

	-- Skip hiding the main vehicle when a drive injection will pick it up from its current position.
	-- Attachments are still hidden (detached + moved to 0,0) so the drive situation starts clean
	-- unless skipHideAttachments is set (drive injection needs the old implement still attached).
	local skipHideMain = opts.skipHideMain == true
	local skipHideAttachments = opts.skipHideAttachments == true
	if not skipHideMain then
		if (self.loaded or self.loadStep > 1) and self.vehicle ~= nil and IAEquipmentPresence ~= nil then
			IAEquipmentPresence.State.setDesiredHidden(self.vehicle)
		end
	end
	if self.neighbour ~= nil then
		local okNpc, errNpc = IAsafeCall("IASituation.hideNPC",
			function() self.neighbour:hideNPC() end)
		if not okNpc and IANeighbours.debug then
			IAprintDebug("IASituation:delete", "hideNPC situation=" .. tostring(self.id) .. ": " .. tostring(errNpc))
		end
	end
	if not skipHideAttachments then
		if (self.loaded or self.loadStep > 3) and self.attachmentBack ~= nil and IAEquipmentPresence ~= nil then
			IAEquipmentPresence.State.setDesiredHidden(self.attachmentBack)
		end
		if (self.loaded or self.loadStep > 3) and self.attachmentFront ~= nil and IAEquipmentPresence ~= nil then
			IAEquipmentPresence.State.setDesiredHidden(self.attachmentFront)
		end
	end

	if self.neighbour ~= nil and self.neighbour.activeSituation == self then
		self.neighbour.activeSituation = nil
		self.neighbour.activeSituationId = nil
	end

	if self.neighbour ~= nil and IAEquipmentPresence ~= nil and IAEquipmentPresence.Reconcile ~= nil then
		self:reconcileSituationPresence()
		-- Skip homebase teleport when: (a) a drive situation arrived at destination
		-- (except homebase-swap drives, where old attachments must be parked),
		-- or (b) caller knows a drive injection will need the vehicle where it is.
		local skipHomebase = (self.config ~= nil and self.config.type == "ia_drive" and self._forceExpired == true and self.driveNeedsHomebaseSwap ~= true)
			or opts.skipHomebaseReconcile == true
		IAEquipmentPresence.Reconcile.reconcileNeighbourFleet(self.neighbour, {
			scenario = nil,
			computeHomebaseDesired = not skipHomebase,
			departureSituationId = self.id,
		})
	end

	self.initialized = false
    return true
end

--- Run fn through the centralized protected-call logger and preserve the boolean result.
function IASituation:safePcall(label, fn)
	local callLabel = "IASituation.safePcall " .. tostring(label) .. " situation=" .. tostring(self.id)
	local ok = IAsafeCall(callLabel, fn)
	return ok
end

--- Force-stop and remove this situation.
-- Used for teardown (e.g. "Remove Mod"). All teardown is implemented in delete().
function IASituation:forceExpireAndDelete()
	self:safePcall("forceExpireAndDelete delete", function()
		self:delete()
	end)
	if self.neighbour ~= nil and self.neighbour.activeSituation == self then
		self.neighbour.activeSituation = nil
		self.neighbour.activeSituationId = nil
	end
end

--- Restored fieldwork may skip re-attaching only if init was committed before save (avoids trusting half-finished init).
function IASituation:shouldTrustSavedAttachmentLayout()
	return self.isRestored == true and self.jobType ~= nil and self.initCommitted == true
end

--- Reloaded save with fieldwork in progress: set desired presence only — never hide/detach/teleport convoy (breaks AI).
function IASituation:shouldPreserveSavedFieldworkPresence()
	if self.jobType == nil then
		return false
	end
	if self:shouldTrustSavedAttachmentLayout() then
		return true
	end
	if self.isRestored ~= true then
		return false
	end
	local main = self.vehicle
	if main ~= nil and main.vehicle ~= nil and type(main.vehicle.getIsAIActive) == "function" then
		local ok, aiActive = IAsafeCall("IASituation.getIsAIActive", function()
			return main.vehicle:getIsAIActive()
		end)
		if ok and aiActive == true then
			return true
		end
	end
	return false
end

--- Layer 1 only: desired presence for situation convoy (no reconcile).
-- @param table|nil opts { setMain = boolean|nil default true, setAttachments = boolean|nil default true }
function IASituation:setDesiredConvoyPresencePolicy(opts)
	if IAEquipmentPresence == nil or IAEquipmentPresence.State == nil then
		return
	end
	opts = opts or {}
	local setMain = opts.setMain ~= false
	local setAttachments = opts.setAttachments ~= false
	if setMain and self.vehicle ~= nil then
		IAEquipmentPresence.State.setDesiredSituationMain(self.vehicle, IAEquipmentPresence.State.buildPoseFromIA(self.vehicle))
	end
	if not setAttachments then
		return
	end
	local parentId = self.vehicle ~= nil and self.vehicle.uniqueId ~= nil and tostring(self.vehicle.uniqueId) or nil
	if parentId == nil then
		return
	end
	if self.attachmentBack ~= nil then
		IAEquipmentPresence.State.setDesiredSituationAttachment(self.attachmentBack, "back", parentId)
	end
	if self.attachmentFront ~= nil then
		IAEquipmentPresence.State.setDesiredSituationAttachment(self.attachmentFront, "front", parentId)
	end
end

--- Policy-only convoy state for restored fieldwork (matches save layout; reconcile skipped).
function IASituation:applyPreservedFieldworkPresenceDesiredOnly()
	IAprintDebug("IASituation:applyPreservedFieldworkPresenceDesiredOnly()", "Restored fieldwork: desired presence only (no reconcile)", self.neighbour, nil, self)
	self:setDesiredConvoyPresencePolicy()
end

-- Fills attachmentBack when applicable (sprayer → herbicide, manure spreader → manure). Fieldwork only; delegates to IANeighbourVehicle:fillSprayerOrSpreaderIfNeeded().
function IASituation:fillAttachmentBackIfNeeded()
	if self.jobType == nil then
		return
	end
	if self.attachmentBack ~= nil and self.attachmentBack.fillSprayerOrSpreaderIfNeeded ~= nil then
		self:safePcall("fillSprayerOrSpreaderIfNeeded", function()
			self.attachmentBack:fillSprayerOrSpreaderIfNeeded()
		end)
	end
end

--- Max work-area width (m) across main tractor and attachments (`getWorkAreaWidth` per work area; no unfold).
-- @return number width meters (may be 0 if work areas and size unavailable)
function IASituation:iaResolveCombinedFieldworkWidth()
	local maxW = 0
	local function considerWrapper(iv)
		if iv == nil then
			return
		end
		local w = 0
		if type(iv.resolveFieldworkWorkWidthMeters) == "function" then
			w = iv:resolveFieldworkWorkWidthMeters()
		elseif iv.vehicle ~= nil and iv.vehicle.size ~= nil and type(iv.vehicle.size.width) == "number" then
			w = iv.vehicle.size.width
		end
		if type(w) == "number" and w > maxW then
			maxW = w
		end
	end
	considerWrapper(self.vehicle)
	considerWrapper(self.attachmentFront)
	considerWrapper(self.attachmentBack)
	return maxW
end

--- One-shot: replace situation spawn position/rotation with longest-edge border pose (see IAHelper_computeFieldBorderSpawnPose).
function IASituation:iaApplyBorderSpawnPoseOnce()
	if self.iaBorderSpawnPoseApplied == true then
		return
	end
	if self.jobType == nil then
		return
	end
	if self.isRestored == true then
		return
	end
	if self.farmland == nil or self.farmland.field == nil then
		return
	end
	local field = self.farmland.field
	if field.polygonPoints == nil or type(field.polygonPoints) ~= "table" or #field.polygonPoints < 3 then
		return
	end
	if IAHelper_computeFieldBorderSpawnPose == nil or type(IAHelper_computeFieldBorderSpawnPose) ~= "function" then
		return
	end
	local combined = self:iaResolveCombinedFieldworkWidth()
	IAprintDebug("IASituation:iaApplyBorderSpawnPoseOnce()", "iaResolveCombinedFieldworkWidth: "..tostring(combined), self.neighbour, nil, self)
	local x, z, yaw = IAHelper_computeFieldBorderSpawnPose(field, combined, nil)
	if x == nil or z == nil or yaw == nil then
		return
	end
	self.positionX = x
	self.positionZ = z
	self.rotation = yaw
	if g_terrainNode ~= nil and self.positionX ~= nil and self.positionZ ~= nil then
		self.positionY = MathUtil.round(getTerrainHeightAtWorldPos(g_terrainNode, self.positionX, 0, self.positionZ), 1)
	end
	self.iaBorderSpawnPoseApplied = true
	if IANeighbours ~= nil and IANeighbours.debug then
		IAprintDebug("IASituation:iaApplyBorderSpawnPoseOnce", string.format(
			"%s combinedWidth=%.2f -> x=%.2f z=%.2f yaw=%.3f",
			tostring(self.id),
			combined,
			x,
			z,
			yaw
		))
	end
end

--- Position the main vehicle and/or physically attach implements. Split across two ticks to match V1
--- timing: tractor enters physics in step 1, attachments attach in step 3 after physics settle.
--- @param pose table|nil {x,y,z,rotation} — nil means use vehicle's current world position
--- @param opts table|nil { skipMain=bool, skipAttachments=bool }
function IASituation:spawnConvoy(pose, opts)
	if self.vehicle == nil or IAEquipmentPresence == nil then return end
	opts = opts or {}
	local skipMain = opts.skipMain == true
	local skipAttachments = opts.skipAttachments == true

	-- 1. Position main vehicle (skip if only attaching implements in step 3)
	if not skipMain then
		if pose ~= nil then
			IAEquipmentPresence.State.setDesiredSituationMain(self.vehicle, pose)
		else
			-- Sync desired pose with current actual position so reconcile doesn't undo
			-- an upstream teleport (e.g. AD spawnVehicleAtWaypoint in _driveStepSpawning).
			local desiredPose = IAEquipmentPresence.State.buildPoseFromIA(self.vehicle)
			if IANeighbours ~= nil and IANeighbours.debug then
				local gv = self.vehicle.vehicle
				local ax, ay, az = nil, nil, nil
				if gv ~= nil and gv.rootNode ~= nil then
					ax, ay, az = getWorldTranslation(gv.rootNode)
				end
				IAprintDebug("IASituation:spawnConvoy", string.format(
					"nil-pose desired(wrapper)=%.1f,%.1f,%.1f actual(gv)=%s,%s,%s",
					desiredPose and desiredPose.x or 0, desiredPose and desiredPose.y or 0, desiredPose and desiredPose.z or 0,
					tostring(ax), tostring(ay), tostring(az)
				))
			end
			IAEquipmentPresence.State.setDesiredSituationMain(self.vehicle, desiredPose)
		end
		-- When skipping attachments (phase 1), hide them so the tractor-only reconcile
		-- detaches leftover implements from a previous situation (drive injection).
		if skipAttachments then
			if self.attachmentBack ~= nil then
				IAEquipmentPresence.State.setDesiredHidden(self.attachmentBack)
			end
			if self.attachmentFront ~= nil then
				IAEquipmentPresence.State.setDesiredHidden(self.attachmentFront)
			end
		end
		self:reconcileSituationPresence()
		if self.vehicle.setFarmId ~= nil then
			self.vehicle:setFarmId((IANeighbours.debugAIWorkers and IANeighbours.DebugAiFarmId) or self.vehicle.farmId)
		end
	end

	-- 2. Attachments (skip if only positioning tractor in step 1)
	if skipAttachments then return end

	-- Drop front attachment if vehicle lacks front attacher joint
	if self.attachmentFront ~= nil and self.vehicle.vehicle ~= nil
		and not vehicleHasFrontAttacherJoint(self.vehicle.vehicle) then
		if IANeighbours ~= nil and IANeighbours.debug then
			IAprintDebug("IASituation:spawnConvoy", tostring(self.id).." - Dropping attachmentFront (no front attacher joint)")
		end
		local af = self.attachmentFront
		af.activeSituationId = nil
		af.situation = nil
		IAEquipmentPresence.State.setDesiredHidden(af)
		IAEquipmentPresence.Reconcile.reconcileVehicle(af)
		self.attachmentFront = nil
	end

	-- Set desired attachment state (without overwriting main vehicle pose already set)
	self:setDesiredConvoyPresencePolicy({ setMain = false })

	-- Fold for transport BEFORE the attachments are shown/attached. Fieldwork keeps
	-- implements unfolded for work; drives and other non-fieldwork situations must
	-- fold them (and any combine auger pipe) before travelling on the road.
	-- Timing matters: Foldable.setAnimTime places the folding components directly,
	-- which must happen while the implement is still hidden / out of physics —
	-- folding after addToPhysics leaves the physics components unfolded.
	if self.jobType == nil then
		IAprintDebug("IASituation:spawnConvoy()", "fold-before-show: jobType=" .. tostring(self.jobType) .. " back=" .. tostring(self.attachmentBack ~= nil) .. " front=" ..
			tostring(self.attachmentFront ~= nil), self.neighbour, self.vehicle, self)
		if self.vehicle ~= nil and self.vehicle.tryFold ~= nil then
			self:safePcall("spawnConvoy tryFold main", function() self.vehicle:tryFold("spawnConvoy") end)
		end
		if self.attachmentBack ~= nil and self.attachmentBack.tryFold ~= nil then
			self:safePcall("spawnConvoy tryFold back", function() self.attachmentBack:tryFold("spawnConvoy") end)
		end
		if self.attachmentFront ~= nil and self.attachmentFront.tryFold ~= nil then
			self:safePcall("spawnConvoy tryFold front", function() self.attachmentFront:tryFold("spawnConvoy") end)
		end
	end

	-- Atomic reconcile: attach implements at correct relative offset to the already-positioned tractor
	self:reconcileSituationPresence(self.attachmentBack, self.attachmentFront)

	-- Lift implements AFTER attach (attachImplement resets joint state, so lift must come after).
	if self.attachmentBack ~= nil then
		self:safePcall("spawnConvoy tryLift back", function() self.attachmentBack:tryLift("spawnConvoy_phase2") end)
	end
	if self.attachmentFront ~= nil then
		self:safePcall("spawnConvoy tryLift front", function() self.attachmentFront:tryLift("spawnConvoy_phase2") end)
	end

	-- Set farm IDs for attachments
	if self.attachmentBack ~= nil and self.attachmentBack.setFarmId ~= nil then
		self.attachmentBack:setFarmId((IANeighbours.debugAIWorkers and IANeighbours.DebugAiFarmId) or self.attachmentBack.farmId)
	end
	if self.attachmentFront ~= nil and self.attachmentFront.setFarmId ~= nil then
		self.attachmentFront:setFarmId((IANeighbours.debugAIWorkers and IANeighbours.DebugAiFarmId) or self.attachmentFront.farmId)
	end
end

function IASituation:managePositioning()
	-- Drive situations: integrated loadStep state machine (steps 10-19)
	if self.config ~= nil and self.config.type == "ia_drive" then
		self:_manageDrivePositioning()
		return
	end

	if self.loadStep == 0 then
		self.loadStep = 1
	end
	if self.loadStep == 1 then
		-- Debug step mode (iaSpawnStepMode): hold before placing the main vehicle until iaSpawnStep ... tractor.
		if IANeighbours.debugSpawnStepMode == true and self._debugReleaseStep1 ~= true and self.vehicle ~= nil then
			return true
		end
		if IANeighbours.debug then
			IAprintDebug("IASituation:managePositioning", self.id.." - Vehicle: "..tostring(self.vehicle))
		end
		if self.vehicle ~= nil and self.vehicle.fullLoaded == true and self.neighbour.isStandingCharacterReady ~= nil and self.neighbour:isStandingCharacterReady() then
			if IANeighbours.debug then
				IAprintDebug("IASituation:update", self.id.." - Handling Vehicle Position")
				IAprintDebug("IASituation:update", self.id.." - Vehicle Position: "..tostring(self.positionX)..", "..tostring(self.positionY)..", "..tostring(self.positionZ)..", "..tostring(self.rotation))
				IAprintDebug("IASituation:update", self.id.." - isRestored: "..tostring(self.isRestored))
			end
			if self.isRestored == true and self.jobType ~= nil then
				if IANeighbours.debug then
					IAprintDebug("IASituation:managePositioning", self.id.." - Restored fieldwork: skipping vehicle teleport (save pose)")
				end
				-- Desired state already set in initialize() via applyPreservedFieldworkPresenceDesiredOnly().
				if not self:shouldPreserveSavedFieldworkPresence() and self.vehicle ~= nil then
					self:setDesiredConvoyPresencePolicy()
				end
			else
				self:iaApplyBorderSpawnPoseOnce()
				local pose = self:buildSituationMainPose()
				if pose ~= nil then
					local okRec, errRec = IAsafeCall("IASituation.spawnConvoy", function()
						self:spawnConvoy(pose, { skipAttachments = true })
					end)
					if not okRec then
						IAprintDebug("IASituation:managePositioning", tostring(self.id).." - spawnConvoy error: "..tostring(errRec))
						if IAEquipmentPresence ~= nil then
							IAEquipmentPresence.State.setDesiredHidden(self.vehicle)
						end
						IAsafeCall("IASituation.hideVehicle", function() self.vehicle:mech_hide() end)
						self.vehicle = nil
					end
				end
			end
			

			
			if IANeighbours.debug then
				IAprintDebug("IASituation:update", self.id.." - Situation loaded")
			end
			self.loadStep = 2
			return true
		end
		if self.vehicle == nil then
			self.loadStep = 2
			return true
		end
	end
	if self.loadStep == 2 then
		-- Mark situation attribute on IANeighbourVehicle instances so presence reconcile keeps them visible.
		self:safePcall("loadStep2 setSituationAttributeOnIANeighbourVehicles", function()
			self:setSituationAttributeOnIANeighbourVehicles()
		end)

		-- Update neighbour position with situation coordinates
		if self.neighbour ~= nil then
			self.neighbour.positionX = self.positionX
			self.neighbour.positionY = self.positionY
			self.neighbour.positionZ = self.positionZ
			self.neighbour.rotation = self.rotation
		end
		
		-- Only show NPC if character visibility is "yes" or "in_car"
		if IANeighbours ~= nil and IANeighbours.debug then
			IAprintDebug("IASituation:update", self.id.." - Character Visibility: "..tostring(self.characterVisibility))
		end
		if self.vehicle ~= nil then
			self:safePcall("loadStep2 updateNPCPosition (vehicle)", function()
				self.neighbour:updateNPCPosition(self.vehicle.npcPositionX, self.vehicle.npcPositionY, self.vehicle.npcPositionZ, self.vehicle.npcRotation)
			end)
		else
			self:safePcall("loadStep2 updateNPCPosition (place)", function()
				self.neighbour:updateNPCPosition(self.positionX, self.positionY, self.positionZ, self.rotation)
			end)
		end

		if self.characterVisibility == "yes" and self.jobType == nil then
			self:safePcall("loadStep2 showNPC", function() self.neighbour:showNPC() end)
			self:safePcall("loadStep2 updateNPCName false", function() self.neighbour:updateNPCName(false) end)
			self:safePcall("loadStep2 updateNPCSpot", function() self.neighbour:updateNPCSpot() end)
		else
			if self.jobType ~= nil then
				self:safePcall("loadStep2 updateNPCName false-2", function() self.neighbour:updateNPCName(false) end)		
			else
				self:safePcall("loadStep2 updateNPCName true", function() self.neighbour:updateNPCName(true) end)		
			end
		end
		--self.neighbour:updateNPCSpot()
		

		if self.attachmentBack ~= nil or self.attachmentFront ~= nil then
			self.loadStep = 3
		else
			-- No attachments: start engine now (vehicle is positioned and visible)
			if self.vehicle ~= nil and self.vehicle.startEngineIfPossible ~= nil then
				--self.vehicle:startEngineIfPossible()--disabled
			end
			self.loadStep = 99
			self.loaded = true
			self.initCommitted = true
		end
		return true
	end
	if self.loadStep == 3 then
		-- Set situation attribute on attachment IANeighbourVehicle instances (already set in loadStep 2, ensure consistency)
		self:safePcall("loadStep3 setSituationAttributeOnIANeighbourVehicles", function()
			self:setSituationAttributeOnIANeighbourVehicles()
		end)
		-- Debug step mode (iaSpawnStepMode): hold before attaching so iaSpawnStep can run each sub-step by hand.
		if IANeighbours.debugSpawnStepMode == true and self._debugManualStepRelease ~= true
			and (self.attachmentBack ~= nil or self.attachmentFront ~= nil) then
			if self._debugManualStepAnnounced ~= true then
				self._debugManualStepAnnounced = true
				IAprintDebug("IASituation:managePositioning()", "[iaSpawnStep] paused before attach - use iaSpawnStep", self.neighbour, self.vehicle, self)
			end
			return true
		end

		if IANeighbours ~= nil and IANeighbours.debug then
			IAprintDebug("IASituation:update", self.id.." - Loading attachments (back / front)")
			IAprintDebug("IASituation:update", self.id.." - Attachment Back: "..tostring(self.attachmentBack)..", Front: "..tostring(self.attachmentFront))
			IAprintDebug("IASituation:update", self.id.." - Vehicle: "..tostring(self.vehicle))
		end

		-- Attach implements one tick after tractor entered physics (V1 two-step timing).

		if self.farmlandId ~= nil and self.farmland ~= nil then
			self:safePcall("loadStep3 blockFarmland", function() self:blockFarmland() end)
		end
		if self.vehicle == nil then
			-- Main vehicle was cleared after detach/position error; skip attachments and finish situation without vehicle
			if IANeighbours ~= nil and IANeighbours.debug then
				IAprintDebug("IASituation:update", self.id.." - No main vehicle, skipping attachment align and attach")
			end
		elseif self:shouldTrustSavedAttachmentLayout() then
			if IANeighbours ~= nil and IANeighbours.debug then
				IAprintDebug("IASituation:managePositioning", self.id.." - Restored fieldwork: skipping attachment align/attach (initCommitted)")
			end
		else
			-- Spawn attachments (tractor already positioned + in physics from step 1)
			if self.attachmentBack ~= nil or self.attachmentFront ~= nil then
				self:safePcall("loadStep3 spawnConvoy attachments", function()
					self:spawnConvoy(nil, { skipMain = true })
				end)
			end
			if IANeighbours ~= nil and IANeighbours.debug then
				IAprintDebug("IASituation:managePositioning", self.id.." - Post-spawn attachment setup")
			end
			if self.attachmentBack ~= nil then
				self:fillAttachmentBackIfNeeded()
				if self.jobType == IAFieldwork.JobType.SEED and self.attachmentBack.vehicle ~= nil and self.seedFruitTypeIndex ~= nil then
					if IANeighbours ~= nil and IANeighbours.debug then
						IAprintDebug("IASituation:update", self.id.." - Setting seed fruit type from seedFruitTypeIndex: "..tostring(self.seedFruitTypeIndex))
					end
					self:safePcall("loadStep3 setSeedFruitType", function()
						self.attachmentBack.vehicle:setSeedFruitType(self.seedFruitTypeIndex, true)
					end)
				end
			end
		end

		-- Fold main vehicle and attachments only when NOT used in an AI job / fieldwork situation (attachments stay unfolded for work)
		if self.jobType == nil then
			if self.vehicle ~= nil and self.vehicle.tryFold ~= nil then
				self:safePcall("loadStep3 tryFold main", function() self.vehicle:tryFold("situation") end)
			end
			if self.attachmentBack ~= nil and self.attachmentBack.tryFold ~= nil then
				self:safePcall("loadStep3 tryFold back", function() self.attachmentBack:tryFold("back") end)
			end
			if self.attachmentFront ~= nil and self.attachmentFront.tryFold ~= nil then
				if IANeighbours ~= nil and IANeighbours.debug then
					IAprintDebug("IASituation:managePositioning", self.id.." - Trying to fold front attachment")
				end
				self:safePcall("loadStep3 tryFold front", function() self.attachmentFront:tryFold("front") end)
			end
		end
		-- Do not mark committed for fieldwork with no main vehicle (setup failed); otherwise restore would trust missing attach.
		if self.jobType == nil or self.vehicle ~= nil then
			self.initCommitted = true
		end
		if self.jobType ~= nil then
			self.loadStep = 4
		else
			self.loadStep = 99
			self.loaded = true
		end
		return true
	end
	if self.loadStep == 4 then
		-- Savegames do not restore running AI on NPC vehicles; restored fieldwork must start the job like a fresh situation.
		-- IANeighbourVehicle:startAIJob() no-ops if AI is already active.
		if self.isRestored == true and self.jobType ~= nil then
			if IANeighbours ~= nil and IANeighbours.debug then
				IAprintDebug("IASituation:managePositioning", self.id.." - Restored fieldwork: apply driver style, then start AI if inactive")
			end
			self:applyVehicleCharacterStyle()
		end
		if self.vehicle ~= nil then
			if IANeighbours ~= nil and IANeighbours.debug then
				if self.vehicle.vehicle ~= nil then
					IAprintDebug("IASituation:managePositioning", self.id.." - Vehicle Owner Farm ID: "..tostring(self.vehicle.vehicle.ownerFarmId))
				end
				local attachVehicle = self.attachmentBack or self.attachmentFront
				if attachVehicle ~= nil and attachVehicle.vehicle ~= nil then
					IAprintDebug("IASituation:managePositioning", self.id.." - Attach Owner Farm ID: "..tostring(attachVehicle.vehicle.ownerFarmId))
				end
				IAprintDebug("IASituation:managePositioning", self.id ..
					" - Starting AI Job for vehicle: " .. tostring(self.vehicle.name) ..
					", jobType: " .. tostring(self.jobType) ..
					", farmlandId: " .. tostring(self.farmlandId))
			end
			-- Diagnose whether the convoy attachments are really hitched before the AI job starts:
			-- a deferred attach (physics guard) still reaches this point, so the tractor works alone.
			if (self.attachmentBack ~= nil or self.attachmentFront ~= nil) and IANeighbours ~= nil and IANeighbours.debug then
				local function attacherState(attachment)
					if attachment == nil then
						return "none"
					end
					if attachment.vehicle == nil then
						return "not-loaded"
					end
					if type(attachment.vehicle.getAttacherVehicle) ~= "function" then
						return "unknown"
					end
					local ok, attacher = IAsafeCall("IASituation.attachmentState", function()
						return attachment.vehicle:getAttacherVehicle()
					end)
					if not ok then
						return "error"
					end
					return attacher ~= nil and "hitched" or "NOT-HITCHED"
				end
				IAprintDebug("IASituation:managePositioning", self.id ..
					" - Attach verification before AI job: back=" .. attacherState(self.attachmentBack) ..
					", front=" .. attacherState(self.attachmentFront))
			end
			if (self.jobType == IAFieldwork.JobType.CULTIVATE or self.jobType == IAFieldwork.JobType.HARROW or self.jobType == IAFieldwork.JobType.SEED or self.jobType ==
				IAFieldwork.JobType.HARVEST or IAFieldwork.isFertilizeJobType(self.jobType) or self.jobType == IAFieldwork.JobType.SPRAY or self.jobType == IAFieldwork.JobType.PLOW) and
				self.farmlandId ~= nil and self.farmland ~= nil then
				if IANeighbours ~= nil and IANeighbours.debug then
					IAprintDebug("IASituation:managePositioning", self.id.." - Fieldwork AI: "..tostring(self.jobType)..", farmlandId: "..tostring(self.farmlandId)..", field: "..tostring(self.farmland.id))
				end
				self:safePcall("loadStep4 startAIJob", function()
					self.currentAiJob = self.vehicle:startAIJob(self.jobType, self.farmland.field.posX, self.farmland.field.posZ, self.farmlandId)
				end)
			end
		end

		self.loadStep = 5
		-- [FOS_TEST] instrumentation: AI-active state reached
		if IATestRunner ~= nil and type(IATestRunner.onSituationLoadStepChanged) == "function" then
			IATestRunner.onSituationLoadStepChanged(self, 5)
		end
		return true
	end
	if self.loadStep == 5 then
		self:_fieldworkAdvanceManagePositioningTick()

		-- If harvest job, empty combine grain tank when over 80% full (simulate unloading)
		if self.jobType == IAFieldwork.JobType.HARVEST and self.vehicle ~= nil and self.vehicle.vehicle ~= nil then
			self:safePcall("loadStep5 harvest drain fill", function()
				local vehicle = self.vehicle.vehicle
				if vehicle.spec_combine ~= nil and vehicle.spec_combine.fillUnitIndex ~= nil then
					local fillUnitIndex = vehicle.spec_combine.fillUnitIndex
					local capacity = vehicle:getFillUnitCapacity(fillUnitIndex)
					if capacity and capacity > 0 then
						local fillLevel = vehicle:getFillUnitFillLevel(fillUnitIndex)
						local fillPct = fillLevel / capacity
						if fillPct > 0.8 then
							local fillTypeIndex = vehicle:getFillUnitFillType(fillUnitIndex)
							vehicle:addFillUnitFillLevel(self.vehicle.farmId, fillUnitIndex, -fillLevel, fillTypeIndex, ToolType.UNDEFINED, nil)
						end
					end
				end
			end)
		end

		-- AI active (running or blocked): normal logic. Else: complete situation.
		local aiActiveNow = self.vehicle ~= nil and self.vehicle.vehicle ~= nil and self.vehicle.vehicle.getIsAIActive ~= nil and self.vehicle.vehicle:getIsAIActive()
		if aiActiveNow then
			-- Do not clear post-restart inactive grace here: getIsAIActive() often flickers true once after
			-- startAIJob before another inactive window; clearing would drop protection and trigger false completeFieldwork.
			-- Grace is cleared only in _fieldworkCompleteFieldworkAndGoToStep6.
			-- Same reason for _fieldworkInactiveRepositionAttempts: a one-tick flicker would otherwise reset the
			-- retry counter and cause an infinite reposition loop when the AI never truly starts (e.g. spawn on
			-- already-harvested field). Counter is cleared only in _fieldworkCompleteFieldworkAndGoToStep6.
			-- Restore recovery (retry start / full setup) only applies until AI has actually run once; after that, inactive AI means finished/stopped → complete situation.
			if self.isRestored == true and self.jobType ~= nil then
				self.isRestored = false
			end
			--IAprintDebug("IASituation:update", self.id.." - Vehicle AI is active")
			-- NPC position cache is updated once per frame in IANeighbourVehicle:update(); skip while on-foot NPC is shown
			if not self.npcVisibleWhilePaused and self.vehicle.npcPositionX ~= nil and self.vehicle.npcPositionY ~= nil and self.vehicle.npcPositionZ ~= nil then
				self:safePcall("loadStep5 updateNPCPosition (AI active)", function()
					self.neighbour:updateNPCPosition(self.vehicle.npcPositionX, self.vehicle.npcPositionY, self.vehicle.npcPositionZ, self.vehicle.npcRotation or 0)
				end)
			end
			--self.neighbour:updateNPCSpot()

			-- Pause/resume by player distance is handled every frame in update()

			-- If it is later than 23:30, end the working day: complete job and fieldwork
			local env = g_currentMission and g_currentMission.environment
			if env then
				local hour = env.currentHour or 0
				local minute = env.currentMinute or 0
				if hour == 23 and minute >= 30 then
					if IANeighbours ~= nil and IANeighbours.debug then
						IAprintDebug("IASituation:update", self.id.." - Working day ended, completing situation")
					end
					self:safePcall("loadStep5 end day resumeAIJob", function()
						if self.vehicle and self.vehicle.vehicle:getIsAIActive() then
							self.vehicle:resumeAIJob(self.farmlandId)
							self.vehicle:stopAIJob()
						end
					end)
					self:_fieldworkCompleteFieldworkAndGoToStep6("loadStep5 end day ")
					return true
				end
			end
			
			if g_currentMission.missionInfo.timeScale >= 500 then
				if IANeighbours ~= nil and IANeighbours.debug then
					IAprintDebug("IASituation:update", self.id.." - TimeScale is >= 500, remove AI Job and complete fieldwork")
				end
				self:safePcall("loadStep5 timeScale resume stop", function()
					self.vehicle:resumeAIJob(self.farmlandId)
					self.vehicle:stopAIJob()
				end)
				self:_fieldworkCompleteFieldworkAndGoToStep6("loadStep5 timeScale ")
				return true
			end
			
			local speedHolder = { kph = 999 }
			self:safePcall("loadStep5 getLastSpeed", function()
				speedHolder.kph = self.vehicle.vehicle:getLastSpeed()
			end)
			if self:_fieldworkTickNoMovementWhileAiRunning(speedHolder.kph, self.vehicle.aiJobPaused) then
				if IANeighbours ~= nil and IANeighbours.debug then
					IAprintDebug("IASituation:managePositioning", self.id.." - FIELDWORK no-move limit: stop AI and complete situation")
				end
				self:_fieldworkStopAiBeforeSituationComplete()
				self:_fieldworkCompleteFieldworkAndGoToStep6("loadStep5 stuck ")
			end
		else
			-- AI no longer active: complete situation and go to loadStep 6, unless we use stop and are waiting for player to leave (then restart)
			if IANeighbours ~= nil and IANeighbours.debug then
				local stopOrBlock = self:checkAIStopOrBlock()
				IAprintDebug("IASituation:managePositioning", string.format(
					"loadStep5 AI inactive | id=%s job=%s farmland=%s hold=%s stopOrBlock=%s restored=%s npcOnFoot=%s pauseAfterConv=%s",
					tostring(self.id),
					tostring(self.jobType),
					tostring(self.farmlandId),
					tostring(self.playerHoldActive),
					tostring(stopOrBlock),
					tostring(self.isRestored),
					tostring(self.npcVisibleWhilePaused),
					tostring(self.fieldworkPauseSuppressedAfterConversation)
				))
			end
			if self:checkAIStopOrBlock() and self.playerHoldActive then
				if IANeighbours ~= nil and IANeighbours.debug then
					IAprintDebug("IASituation:managePositioning", "loadStep5 AI inactive -> wait (stop/block + hold)")
				end
				return true
			end
			if self.playerHoldActive and self.vehicle ~= nil then
				if IANeighbours ~= nil and IANeighbours.debug then
					IAprintDebug("IASituation:managePositioning", "loadStep5 AI inactive -> resumeAIJob (hold was true)")
				end
				self:safePcall("loadStep5 resumeAIJob (AI inactive branch)", function()
					self.vehicle:resumeAIJob(self.farmlandId)
				end)
			end
			-- Restored save: AI often was never started; try again once before ending the situation.
			-- startAIJob can report active for one tick and then go inactive again, so mark the retry spent before checking active.
			local isFieldworkJob = self.jobType == IAFieldwork.JobType.CULTIVATE or self.jobType == IAFieldwork.JobType.HARROW or self.jobType == IAFieldwork.JobType.SEED or self.jobType ==
				IAFieldwork.JobType.HARVEST or IAFieldwork.isFertilizeJobType(self.jobType) or self.jobType == IAFieldwork.JobType.SPRAY or self.jobType == IAFieldwork.JobType.PLOW
			if self.isRestored == true and isFieldworkJob and self.vehicle ~= nil and self.farmland ~= nil then
				if self.restoredFieldworkStartRetried ~= true then
					self.restoredFieldworkStartRetried = true
					self:safePcall("loadStep5 restored retry startAIJob", function()
						self.currentAiJob = self.vehicle:startAIJob(self.jobType, self.farmland.field.posX, self.farmland.field.posZ, self.farmlandId)
					end)
					if self.vehicle.vehicle ~= nil and self.vehicle.vehicle.getIsAIActive ~= nil and self.vehicle.vehicle:getIsAIActive() then
						self.playerHoldActive = false
						return true
					end
				end
				if self.restoredFieldworkFullSetupTried ~= true then
					self.restoredFieldworkFullSetupTried = true
					self.isRestored = false
					if IANeighbours ~= nil and IANeighbours.debug then
						IAprintDebug("IASituation:managePositioning", self.id.." - Restored fieldwork AI still inactive; rerunning positioning from step 1")
					end
					self:_fieldworkRestartFieldworkSetupFromStepOne("restored_inactive_after_start_retry")
					return true
				end
			end
			if not self:_fieldworkMayCompleteWhileAiInactive() then
				return true
			end
			-- AI job ran long enough to be considered a real fieldwork pass: do not respawn from step 1, just complete.
			-- The respawn path is meant for "AI failed to start / immediately gave up" (< AI_JOB_RESPAWN_MAX_DURATION_MS active time).
			local aiActiveElapsedMs = self.aiJobActiveElapsedMs or 0
			if aiActiveElapsedMs >= IASituation.AI_JOB_RESPAWN_MAX_DURATION_MS then
				if IANeighbours ~= nil and IANeighbours.debug then
					IAprintDebug("IASituation:managePositioning", string.format(
						"loadStep5 AI inactive -> COMPLETE FIELDWORK (skip respawn, aiActiveElapsedMs=%d >= %d)",
						aiActiveElapsedMs,
						IASituation.AI_JOB_RESPAWN_MAX_DURATION_MS
					))
				end
				self:_fieldworkCompleteFieldworkAndGoToStep6("loadStep5 AI inactive (ran long) ")
				return true
			end
			local aiStillInactive = self.vehicle == nil or self.vehicle.vehicle == nil
				or self.vehicle.vehicle.getIsAIActive == nil or not self.vehicle.vehicle:getIsAIActive()
			if aiStillInactive
				and (self._fieldworkInactiveRepositionAttempts or 0) < IASituation.FIELDWORK_INACTIVE_REPOSITION_MAX_ATTEMPTS then
				self:_fieldworkRestartFieldworkSetupFromStepOne("inactive_after_grace")
				return true
			end
			if IANeighbours ~= nil and IANeighbours.debug then
				local aiAfter = self.vehicle ~= nil and self.vehicle.vehicle ~= nil and self.vehicle.vehicle.getIsAIActive ~= nil and self.vehicle.vehicle:getIsAIActive()
				IAprintDebug("IASituation:managePositioning", string.format(
					"loadStep5 AI inactive -> COMPLETE FIELDWORK (aiActive after resume try=%s)",
					tostring(aiAfter)
				))
			end
			self:_fieldworkCompleteFieldworkAndGoToStep6("loadStep5 AI inactive ")
		end

		return true
	end
	if self.loadStep == 6 then
		self:safePcall("loadStep6 field state completion", function()
			local fieldgroundtype = self.farmland.field.fieldState.groundType
			if self.jobType == IAFieldwork.JobType.CULTIVATE and fieldgroundtype == FieldGroundType.CULTIVATED then
				if IANeighbours ~= nil and IANeighbours.debug then
					IAprintDebug("IASituation:update", self.id.." - Field ground type is cultivated, completing situation")
				end
				self.loadStep = 99
				self.loaded = true
			elseif self.jobType == IAFieldwork.JobType.SEED and fieldgroundtype == FieldGroundType.SEEDED then
				if IANeighbours ~= nil and IANeighbours.debug then
					IAprintDebug("IASituation:update", self.id.." - Field ground type is seeded, completing situation")
				end
				self.loadStep = 99
				self.loaded = true
			elseif self.jobType == IAFieldwork.JobType.HARVEST then
				if IANeighbours ~= nil and IANeighbours.debug then
					IAprintDebug("IASituation:update", self.id.." - Field is harvested, completing situation")
				end
				self.loadStep = 99
				self.loaded = true
			elseif self.jobType == IAFieldwork.JobType.HARROW and fieldgroundtype == FieldGroundType.STUBBLE_TILLAGE then
				if IANeighbours ~= nil and IANeighbours.debug then
					IAprintDebug("IASituation:update", self.id.." - Field ground type is stubble tillage, completing situation")
				end
				self.loadStep = 99
				self.loaded = true
			elseif self.jobType == IAFieldwork.JobType.PLOW and fieldgroundtype == FieldGroundType.PLOWED then
				if IANeighbours ~= nil and IANeighbours.debug then
					IAprintDebug("IASituation:update", self.id.." - Field ground type is plowed, completing situation")
				end
				self.loadStep = 99
				self.loaded = true
			elseif self.jobType == IAFieldwork.JobType.SPRAY then
				local weedState = (self.farmland.field.fieldState and self.farmland.field.fieldState.weedState) or nil
				if IAFieldwork ~= nil and type(IAFieldwork.isPostHerbicideWeedState) == "function" and IAFieldwork.isPostHerbicideWeedState(weedState) then
					if IANeighbours ~= nil and IANeighbours.debug then
						IAprintDebug("IASituation:update", self.id.." - Field weed state is sprayed ("..tostring(weedState).."), completing situation")
					end
					self.loadStep = 99
					self.loaded = true
				end
			end
			-- Fallback: complete situation (e.g. FERTILIZE, or when no specific completion state yet)
			if self.loadStep ~= 99 then
				if IANeighbours ~= nil and IANeighbours.debug then
					IAprintDebug("IASituation:update", self.id.." - Field ground type is not cultivated, starting new AI Job")
				end
				self.loadStep = 99
				self.loaded = true
			end
		end)
		return true
	end
	if self.loadStep == 99 then
		return true
	end
end

-- ---------------------------------------------------------------------------
-- Integrated Drive Positioning (replaces IADriveSituation mixin)
-- Drive loadStep range: 10=spawn, 11=drive, 12=arrive, 19=completed
-- ---------------------------------------------------------------------------

--- Main drive tick: called from managePositioning() when config.type == "ia_drive".
--- Initializes drive state on first call, then dispatches to loadStep handlers.
function IASituation:_manageDrivePositioning()
	-- First-call initialization (fallback if IASituation.new() didn't set drive fields)
	if self.driveState == nil or self.loadStep == 0 then
		self.driveState = IASituation.DRIVE_STATE_SPAWNING
		self.driveStuckTimer = 0
		self.driveLastKnownX = nil
		self.driveLastKnownZ = nil
		self.driveTargetWaypointId = nil
		self.driveSourceWaypointId = nil
		self.driveTargetMarkerIndex = nil
		self._driveAdWasStarted = nil
		self._driveAdStartAttempts = nil
		self._driveAdStartedThisTick = nil
		self._driveSpawnPhase = nil
		self.loadStep = IASituation.DRIVE_LOADSTEP_SPAWN
		self.driveArrivalBlockedCount = self.driveArrivalBlockedCount or 0
		IAprintDebug("IASituation:_manageDrivePositioning", "Initialized drive state", self.neighbour, self.vehicle, self)
	end

	IAprintDebug("IASituation:_manageDrivePositioning", "Tick loadStep=" .. tostring(self.loadStep) .. " driveState=" .. tostring(self.driveState), self.neighbour, self.vehicle, self)

	if self.loadStep == IASituation.DRIVE_LOADSTEP_SPAWN then
		self:_driveStepSpawning()
	elseif self.loadStep == IASituation.DRIVE_LOADSTEP_DRIVE then
		self:_driveStepDriving()
	elseif self.loadStep == IASituation.DRIVE_LOADSTEP_ARRIVE then
		self:_driveStepArriving()
	elseif self.loadStep == IASituation.DRIVE_LOADSTEP_DONE then
		-- Done; IANeighbour.handleActiveSituation transitions to next situation
	end
end

--- DRIVE_LOADSTEP_SPAWN (10): Phase 1 — resolve waypoints, position tractor only (skip attachments).
--- Phase 2 (next tick, DRIVE_LOADSTEP_SPAWN_ATTACH): attach implements, create marker, transition to DRIVING.
function IASituation:_driveStepSpawning()
	-- Re-check AutoDrive availability at spawn time
	-- (conditions may have changed since the drive was injected)
	if IAAutoDriveHelper == nil or not IAAutoDriveHelper.isAutoDriveReady() or IAAutoDriveHelper.getWaypointCount() < 100 then
		self._forceExpired = true
		return
	end

	local mainVehicle = self.vehicle
	if mainVehicle == nil or mainVehicle.vehicle == nil then
		IAprintDebug("IASituation:_driveStepSpawning", "No vehicle, skipping drive", self.neighbour, nil, self)
		self.driveState = IASituation.DRIVE_STATE_COMPLETED
		self.loadStep = IASituation.DRIVE_LOADSTEP_DONE
		self._forceExpired = true
		return
	end

	local gv = mainVehicle.vehicle

	-- Resolve source waypoint from sourcePlace when available. Fieldwork can have no
	-- map place, so use the current vehicle position as the actual drive origin.
	local sourcePlace = self.sourcePlace or self.place
	if self.driveSourceWaypointId == nil and IAAutoDriveHelper ~= nil and sourcePlace ~= nil then
		self.driveSourceWaypointId = IAAutoDriveHelper.getWaypointAtPlace(sourcePlace)
	end
	if self.driveSourceWaypointId == nil and self.isRestored ~= true and IAAutoDriveHelper ~= nil
		and gv.rootNode ~= nil then
		local sourceX, _, sourceZ = getWorldTranslation(gv.rootNode)
		local sourceWaypointId = IAAutoDriveHelper.findNearestWaypoint(sourceX, sourceZ)
		if sourceWaypointId ~= nil and sourceWaypointId >= 0 then
			self.driveSourceWaypointId = sourceWaypointId
			IAprintDebug("IASituation:_driveStepSpawning",
				"Resolved missing source place from vehicle position (" .. tostring(sourceX) .. ", "
					.. tostring(sourceZ) .. ") -> waypoint " .. tostring(sourceWaypointId),
				self.neighbour, self.vehicle, self)
		end
	end

	-- Resolve target waypoint
	if self.driveTargetWaypointId == nil and self.driveTargetPlace ~= nil and IAAutoDriveHelper ~= nil then
		local wpId, _, _ = IAAutoDriveHelper.getWaypointAtPlace(self.driveTargetPlace)
		self.driveTargetWaypointId = wpId
	end

	-- A fresh drive must not move the vehicle to its source if the destination has no
	-- AutoDrive waypoint; the phase-2 guard below would otherwise cancel after teleporting.
	if self.isRestored ~= true and self._driveSpawnPhase == nil and self.driveTargetWaypointId == nil then
		IAprintDebug("IASituation:_driveStepSpawning",
			"Skipping drive before positioning: target waypoint unresolved (target="
				.. tostring(self.driveTargetPlace ~= nil and self.driveTargetPlace.name or "nil") .. ")",
			self.neighbour, self.vehicle, self)
		self.driveState = IASituation.DRIVE_STATE_COMPLETED
		self.loadStep = IASituation.DRIVE_LOADSTEP_DONE
		self._forceExpired = true
		return
	end

	-- Phase 1: position tractor only, skip attachments.
	if self._driveSpawnPhase == nil then
		self._driveSpawnPhase = 1

		if self.isRestored == true then
			if gv ~= nil and gv.ad ~= nil and gv.ad.stateModule ~= nil and gv.ad.stateModule:isActive() then
				-- AD survived the savegame reload (rare): jump straight to driving
				IAprintDebug("IASituation:_driveStepSpawning", "Restored drive with AD already active -> DRIVING", self.neighbour, self.vehicle, self)
				self.driveState = IASituation.DRIVE_STATE_DRIVING
				self.loadStep = IASituation.DRIVE_LOADSTEP_DRIVE
				self._driveAdWasStarted = true
				self._driveSpawnPhase = nil
				local vx, _, vz = getWorldTranslation(gv.rootNode)
				self.driveLastKnownX, self.driveLastKnownZ = vx, vz
				return
			end
			-- AD is not active: show vehicle at savegame position, skip teleport.
			if gv ~= nil then
				IAsafeCall("IASituation.setVehicleVisibility", function()
					if gv.setVisibility ~= nil then gv:setVisibility(true) end
				end)
			end
			self:safePcall("_driveStepSpawning spawnConvoy restored phase1", function()
				self:spawnConvoy(nil, { skipAttachments = true })
			end)
			if self.driveSourceWaypointId == nil and IAAutoDriveHelper ~= nil and gv ~= nil and gv.rootNode ~= nil then
				local vx, _, vz = getWorldTranslation(gv.rootNode)
				self.driveSourceWaypointId = IAAutoDriveHelper.findNearestWaypoint(vx, vz)
			end
		else
			-- Detach any leftover implements (e.g. a combine header) before the
			-- teleport so the main root moves bare and the two bodies can't
			-- collide at the source waypoint. This must be a direct mechanical
			-- detach: the presence pipeline's "hidden" op only calls mech_hide()
			-- (removeFromPhysics), which corrupts a still-mounted DynamicMountAttacher
			-- header (Mountable:getIsActive stack overflow). The drive's own
			-- implements are re-attached in phase 2 as usual.
			if mainVehicle ~= nil and type(mainVehicle.mech_detachAllMountedImplements) == "function" then
				local detachSucceeded = false
				local detachCallSucceeded = self:safePcall("_driveStepSpawning detach mounted implements", function()
					detachSucceeded = mainVehicle:mech_detachAllMountedImplements() == true
				end)
				if detachCallSucceeded and detachSucceeded
					and self.neighbour ~= nil and IAEquipmentPresence ~= nil and IAEquipmentPresence.Reconcile ~= nil then
					self:safePcall("_driveStepSpawning reconcile detached fleet at homebase", function()
						IAEquipmentPresence.Reconcile.reconcileNeighbourFleet(self.neighbour, {
							scenario = self,
							computeHomebaseDesired = true,
						})
					end)
				else
					IAprintDebug("IASituation:_driveStepSpawning",
						"Deferring homebase reconcile because mounted implements were not safely detached",
						self.neighbour, self.vehicle, self)
				end
			else
				IAprintDebug("IASituation:_driveStepSpawning",
					"Deferring homebase reconcile because mounted-implement detach is unavailable",
					self.neighbour, self.vehicle, self)
			end

			-- Check if vehicle already at source WP (fresh drive, non-restored)
			if self.driveSourceWaypointId ~= nil and gv ~= nil and IAAutoDriveHelper ~= nil then
				if IAAutoDriveHelper.isVehicleAtWaypoint(gv, self.driveSourceWaypointId, 5.0, 30) then
					IAprintDebug("IASituation:_driveStepSpawning", "Vehicle already at source WP, tractor-only spawn", self.neighbour, self.vehicle, self)
					self:safePcall("_driveStepSpawning spawnConvoy at-wp phase1", function()
						local wx, wy, wz = getWorldTranslation(gv.rootNode)
						-- Euler Y from getWorldRotation is mirrored for headings beyond +/-90 deg.
						local rotY = getNodeYawFromForward(gv.rootNode, 0)
						self:spawnConvoy({ x = wx, y = wy, z = wz, rotation = rotY }, { skipAttachments = true })
					end)
				else
					IAprintDebug("IASituation:_driveStepSpawning", "Teleporting vehicle to source WP " .. tostring(self.driveSourceWaypointId), self.neighbour, self.vehicle, self)
					IAAutoDriveHelper.spawnVehicleAtWaypoint(gv, self.driveSourceWaypointId)
					self:safePcall("_driveStepSpawning spawnConvoy teleport phase1", function()
						local wx, wy, wz = getWorldTranslation(gv.rootNode)
						-- Euler Y from getWorldRotation is mirrored for headings beyond +/-90 deg.
						local rotY = getNodeYawFromForward(gv.rootNode, 0)
						self:spawnConvoy({ x = wx, y = wy, z = wz, rotation = rotY }, { skipAttachments = true })
					end)
				end
			end
		end
		return  -- wait for next tick → phase 2
	end

	-- Phase 2: attach implements (tractor already settled in physics from phase 1).
	if self._driveSpawnPhase == 1 then
		-- Guard: both waypoints must be resolved
		if self.driveSourceWaypointId == nil or self.driveTargetWaypointId == nil then
			IAprintDebug("IASituation:_driveStepSpawning",
				"Missing waypoint -> COMPLETED (sourceWP=" .. tostring(self.driveSourceWaypointId)
					.. " targetWP=" .. tostring(self.driveTargetWaypointId) .. ")",
				self.neighbour, self.vehicle, self)
			self.driveState = IASituation.DRIVE_STATE_COMPLETED
			self.loadStep = IASituation.DRIVE_LOADSTEP_DONE
			self._forceExpired = true
			return
		end

		self:safePcall("_driveStepSpawning spawnConvoy attach phase2", function()
			self:spawnConvoy(nil, { skipMain = true })
		end)

		-- Wait for lift animation to complete before driving (phase 2.5).
		-- setLoweredAll(false) was called in spawnConvoy phase2; the joint
		-- animation needs ticks to finish. We poll isAttacherLiftComplete().
		self._driveSpawnPhase = 2
		self._driveLiftWaitStartMs = g_currentMission ~= nil and g_currentMission.time or 0
		return
	end

	-- Phase 2.5: wait for lift to complete (joint animation).
	if self._driveSpawnPhase == 2 then
		-- Check attachments (not the main vehicle) — they know their attacher (the tractor)
		-- which has the actual joint state with isMoving/allowsLowering.
		local liftDone = true
		local function checkLift(iaVeh)
			if iaVeh ~= nil and type(iaVeh.isAttacherLiftComplete) == "function" then
				if not iaVeh:isAttacherLiftComplete() then liftDone = false end
			end
		end
		checkLift(self.attachmentBack)
		checkLift(self.attachmentFront)
		-- Timeout after 5 seconds real-time in case joints never settle
		local waitedMs = (g_currentMission ~= nil and g_currentMission.time or 0) - (self._driveLiftWaitStartMs or 0)
		if not liftDone and waitedMs < 5000 then
			return  -- keep waiting
		end
		if IANeighbours and IANeighbours.debug then
			IAprintDebug("IASituation:_driveStepSpawning", "Lift wait complete (liftDone=" .. tostring(liftDone) .. " waitedMs=" .. tostring(waitedMs) .. ")", self.neighbour, self.vehicle, self)
		end

		self._driveSpawnPhase = nil

		-- Create temp marker at target (by stable waypoint ID; the stored index
		-- is only a cache and gets re-resolved in _driveStepDriving).
		if self.driveTargetWaypointId ~= nil and self.driveTargetMarkerIndex == nil and IAAutoDriveHelper ~= nil then
			local marker = IAAutoDriveHelper.resolveTempMarker(self.driveTargetWaypointId,
				IAAutoDriveHelper.buildTempMarkerName(self.neighbour, self))
			if marker ~= nil then
				self.driveTargetMarkerIndex = marker.markerIndex
			end
		end

		-- Transition to driving
		self.driveState = IASituation.DRIVE_STATE_DRIVING
		self.loadStep = IASituation.DRIVE_LOADSTEP_DRIVE
		self.driveStartTime = g_currentMission ~= nil and g_currentMission.time or 0
		IAprintDebug("IASituation:_driveStepSpawning", "Spawning complete (two-phase) -> DRIVING", self.neighbour, self.vehicle, self)
	end
end

--- DRIVE_LOADSTEP_DRIVE (11): Start AutoDrive, monitor progress, detect stuck.
function IASituation:_driveStepDriving()
	local gv = self.vehicle ~= nil and self.vehicle.vehicle or nil
	if gv == nil then
		self.driveState = IASituation.DRIVE_STATE_COMPLETED
		self.loadStep = IASituation.DRIVE_LOADSTEP_DONE
		self._forceExpired = true
		return
	end

	-- Blocked arrival retry: the destination was taken en route. Wait for the backoff, then let the
	-- "AD stopped after running" branch below re-enter _driveStepArriving and re-check.
	if self.driveArrivalRetryAtMs ~= nil then
		local nowMs = (g_currentMission ~= nil and g_currentMission.time) or 0
		if nowMs < self.driveArrivalRetryAtMs then
			return
		end
		self.driveArrivalRetryAtMs = nil
	end

	local adReady = (gv.ad ~= nil and gv.ad.stateModule ~= nil)
	local adActive = adReady and gv.ad.stateModule:isActive()

	-- Start AD if not yet active
	if adReady and not adActive then
		if self._driveAdWasStarted then
			IAprintDebug("IASituation:_driveStepDriving", "AD stopped after running -> ARRIVING", self.neighbour, self.vehicle, self)
			self.driveState = IASituation.DRIVE_STATE_ARRIVING
			self.loadStep = IASituation.DRIVE_LOADSTEP_ARRIVE
			self.driveStuckTimer = 0
			return
		end

		self._driveAdStartAttempts = (self._driveAdStartAttempts or 0) + 1
		if self._driveAdStartAttempts > 3 then
			IAprintDebug("IASituation:_driveStepDriving", "AD failed to start after " .. tostring(self._driveAdStartAttempts) .. " attempts -> COMPLETED", self.neighbour, self.vehicle, self)
			self.driveState = IASituation.DRIVE_STATE_COMPLETED
			self.loadStep = IASituation.DRIVE_LOADSTEP_DONE
			self._forceExpired = true
			return
		end

		if IAAutoDriveHelper ~= nil then
			local AD = IAAutoDriveHelper.getAD()
			-- Always resolve the marker by stable waypoint ID. The stored
			-- driveTargetMarkerIndex is an AD array index that can point at a
			-- different character's marker after a savegame reload or after a
			-- parallel drive removed its own marker (AutoDrive re-indexes the
			-- array with table.remove on any marker removal).
			local targetWpId = self.driveTargetWaypointId
			if targetWpId == nil and self.driveTargetPlace ~= nil then
				local wpId, _, _ = IAAutoDriveHelper.getWaypointAtPlace(self.driveTargetPlace)
				targetWpId = wpId
				self.driveTargetWaypointId = wpId
			end
			local marker = IAAutoDriveHelper.resolveTempMarker(targetWpId,
				IAAutoDriveHelper.buildTempMarkerName(self.neighbour, self))
			local markerIndex = marker ~= nil and marker.markerIndex or nil
			if AD ~= nil and markerIndex ~= nil then
				self.driveTargetMarkerIndex = markerIndex
				IAprintDebug("IASituation:_driveStepDriving", "Starting DriveToMode (attempt " .. tostring(self._driveAdStartAttempts) .. ") targetWP=" .. tostring(targetWpId),
					self.neighbour, self.vehicle, self)
				-- Ensure engine running
				if gv.getIsMotorStarted ~= nil and not gv:getIsMotorStarted() then
					if gv.startMotor ~= nil then gv:startMotor() end
				end
				-- Cap speed from config
				local speedLimit = (self.config ~= nil and self.config.driveSpeedLimitKph) or 60
				local okCap, errCap = IAsafeCall("IASituation.setAutoDriveSpeedLimit", function()
					if gv.ad ~= nil and gv.ad.stateModule ~= nil then
						local AD2 = IAAutoDriveHelper.getAD()
						local maxKph = speedLimit
						if AD2 ~= nil and AD2.getVehicleMaxSpeed ~= nil then
							maxKph = math.min(maxKph, AD2.getVehicleMaxSpeed(gv))
						end
						gv.ad.stateModule.speedLimit = maxKph
					end
				end)
				if not okCap and IANeighbours ~= nil and IANeighbours.debug then
					IAprintDebug("IASituation:_driveStepDriving", "[IAAutoDriveHelper] speedLimit cap error: " .. tostring(errCap))
				end
				-- Prefer the stable waypoint-id setter; fall back to the freshly
				-- resolved index for older AD versions.
				if gv.ad.stateModule.setFirstMarkerByWayPointId ~= nil then
					gv.ad.stateModule:setFirstMarkerByWayPointId(targetWpId)
				else
					gv.ad.stateModule:setFirstMarker(markerIndex)
				end
				gv.ad.stateModule:setMode(AD.MODE_DRIVETO)
				local driveMode = gv.ad.modes[AD.MODE_DRIVETO]
				if driveMode ~= nil then
					driveMode:start()
					self._driveAdStartedThisTick = true
				end
			end
		end
	end

	-- On the tick we just started AD, mark "was started" and return early
	if self._driveAdStartedThisTick then
		self._driveAdStartedThisTick = nil
		self._driveAdWasStarted = true
		-- AutoDrive may replace the cab helper as it starts/restarts. Re-arm
		-- the neighbour-style application so the next active tick styles the
		-- current driver, without touching ordinary fieldwork AI situations.
		self._driveDriverStyleApplied = false
		local vx, _, vz = getWorldTranslation(gv.rootNode)
		self.driveLastKnownX, self.driveLastKnownZ = vx, vz
		return
	end

	-- AutoDrive assigns a random base-game helper as the in-cab driver in
	-- AutoDrive:onStartAutoDrive(). Replace that helper's look with the neighbour's
	-- resolved style — the same appearance change the fieldwork AI job applies via
	-- IANeighbourVehicle:applyVehicleCharacterStyle(). Unlike fieldwork (where the NPC
	-- is shown on foot and the cab driver is hidden), drive situations have
	-- characterVisibility="no" and no on-foot model, so we keep the driver visible.
	if adActive and not self._driveDriverStyleApplied then
		local applied = false
		local ok = self:safePcall("_driveStepDriving applyVehicleCharacterStyle", function()
			applied = self.vehicle ~= nil and self.vehicle.applyVehicleCharacterStyle ~= nil
				and self.vehicle:applyVehicleCharacterStyle(true) == true
		end)
		-- A player still in the cab or a temporarily missing style is a safe
		-- no-op, not a completed attempt. Retry on later active ticks and after
		-- AutoDrive replaces its helper on a restart.
		if ok and applied then
			self._driveDriverStyleApplied = true
		end
	end

	-- Stuck detection (configurable timeout from config)
	local stuckTimeout = (self.config ~= nil and self.config.driveStuckTimeoutS) or 120
	local vx, _, vz = getWorldTranslation(gv.rootNode)
	if self.driveLastKnownX ~= nil then
		local moved = MathUtil.vector2Length(vx - self.driveLastKnownX, vz - self.driveLastKnownZ)
		if moved < 0.5 then
			self.driveStuckTimer = (self.driveStuckTimer or 0) + 5
			if self.driveStuckTimer >= stuckTimeout then
				gv:stopAutoDrive()
				-- A unit can stall *because* its destination is taken (blocked access, foreign unit on the
				-- slot). Stop AD first, then let the arrival gate decide: it re-targets (stay DRIVING),
				-- defers with the backoff, or aborts with the destination released. A stuck drive must never
				-- complete on top of a foreign unit/claim.
				if self:_handleDriveArrivalConflict() then
					return
				end
				IAprintDebug("IASituation:_driveStepDriving", "Vehicle STUCK after " .. tostring(self.driveStuckTimer) .. "s -> COMPLETED", self.neighbour, self.vehicle, self)
				self.driveState = IASituation.DRIVE_STATE_COMPLETED
				self.loadStep = IASituation.DRIVE_LOADSTEP_DONE
				self._forceExpired = true
				return
			end
		else
			self.driveStuckTimer = 0
		end
	end
	self.driveLastKnownX, self.driveLastKnownZ = vx, vz
end

--- Fleet unit ids that belong to this drive (main vehicle, attachments, convoy members). Used by
--- occupancy checks that must ignore the moving unit itself.
-- @return table array of string ids
function IASituation:_collectDriveUnitUniqueIds()
	local ids = {}
	local seen = {}
	local convoy = (type(self.collectSituationConvoyForPresence) == "function")
		and self:collectSituationConvoyForPresence() or {}
	for _, ia in ipairs(convoy) do
		if ia ~= nil and ia.uniqueId ~= nil and not seen[tostring(ia.uniqueId)] then
			seen[tostring(ia.uniqueId)] = true
			ids[#ids + 1] = tostring(ia.uniqueId)
		end
	end
	return ids
end

--- Reserve the drive destination for this drive's unit.
-- A drive situation's own `place` is the slot the unit is leaving, so the destination has to be claimed
-- explicitly; otherwise a second neighbour books the same slot while this unit is still en route.
-- @param IANeighbourVehicle|nil vehicle main drive vehicle
-- @return boolean true when the claim is held
function IASituation:reserveDriveTargetPlace(vehicle)
	local place = self.driveTargetPlace
	local uniqueId = vehicle ~= nil and vehicle.uniqueId or nil
	if place == nil or uniqueId == nil then
		return false
	end
	local inn = iaNeighboursRegistryFor(self)
	if inn == nil or type(inn.reserveDrivePlaceForUnit) ~= "function" then
		return false
	end
	local atGameHours = 0
	if getCurrentGameHours ~= nil then
		local ok, hours = IAsafeCall("IASituation.reserveDriveTargetPlace", getCurrentGameHours)
		if ok and hours ~= nil then
			atGameHours = hours
		end
	end
	if not inn:reserveDrivePlaceForUnit(place, self.neighbour, uniqueId, atGameHours) then
		return false
	end
	self.driveReservedPlaces = self.driveReservedPlaces or {}
	for i = #self.driveReservedPlaces, 1, -1 do
		if self.driveReservedPlaces[i] == place then
			table.remove(self.driveReservedPlaces, i)
		end
	end
	self.driveReservedPlaces[#self.driveReservedPlaces + 1] = place
	return true
end

--- Drop every drive reservation this situation holds (every end path goes through here).
-- @return boolean true when at least one claim was released by id
function IASituation:_releaseDrivePlaceReservations()
	local inn = iaNeighboursRegistryFor(self)
	local uniqueId = self.vehicle ~= nil and self.vehicle.uniqueId or nil
	local released = false
	if inn ~= nil and type(inn.releaseDrivePlaceReservation) == "function" and uniqueId ~= nil then
		local claimed = self.driveReservedPlaces or {}
		for _, place in ipairs(claimed) do
			if place ~= nil and inn:releaseDrivePlaceReservation(place, uniqueId) then
				released = true
			end
		end
		if self.driveTargetPlace ~= nil and inn:releaseDrivePlaceReservation(self.driveTargetPlace, uniqueId) then
			released = true
		end
	end
	self.driveReservedPlaces = nil
	-- Safety net: a claim that survived (vehicle wrapper replaced, id lost) must not outlive the drive.
	if self.config ~= nil and self.config.type == "ia_drive" and self.neighbour ~= nil and inn ~= nil
		and type(inn.releaseAllDriveReservationsFor) == "function" then
		inn:releaseAllDriveReservationsFor(self.neighbour)
	end
	return released
end

--- True when this drive's destination is taken by a foreign live unit or claimed by another neighbour.
-- @return boolean taken, string|nil blockerName, string|nil blockerUnitId
function IASituation:_isDriveDestinationTaken()
	local place = self.driveTargetPlace
	if place == nil then
		return false
	end
	local inn = iaNeighboursRegistryFor(self)
	if inn == nil then
		return false
	end
	local options = {
		excludeNeighbour = self.neighbour,
		excludeUniqueIds = self:_collectDriveUnitUniqueIds(),
		requesterToken = "driveArrival",
	}
	local occupant = type(inn.findLivePlaceOccupant) == "function" and inn:findLivePlaceOccupant(place, options) or nil
	if occupant ~= nil then
		return true, occupant.neighbourName or occupant.neighbourId, occupant.uniqueId
	end
	local claim = type(inn.getBlockingDrivePlaceReservation) == "function" and inn:getBlockingDrivePlaceReservation(place, options) or nil
	if claim ~= nil then
		return true, claim.neighbourId, claim.uniqueId
	end
	return false
end

--- First free place of the same type/size class that this drive could be re-targeted to.
-- @param IAMapPlace blockedPlace
-- @return IAMapPlace|nil
function IASituation:_findAlternativeDrivePlace(blockedPlace)
	local inn = iaNeighboursRegistryFor(self)
	local gameLoopHelper = inn ~= nil and inn.gameLoopHelper or nil
	if gameLoopHelper == nil or type(gameLoopHelper.findAlternativeFreePlace) ~= "function" then
		return nil
	end
	local alternative = gameLoopHelper:findAlternativeFreePlace(blockedPlace, self.neighbour, self:_collectDriveUnitUniqueIds())
	if alternative == nil then
		return nil
	end
	-- Without an AutoDrive waypoint the unit could not actually drive there.
	if IAAutoDriveHelper ~= nil and IAAutoDriveHelper.getWaypointAtPlace ~= nil then
		local wpId = select(1, IAAutoDriveHelper.getWaypointAtPlace(alternative))
		if wpId == nil then
			return nil
		end
	end
	return alternative
end

--- Move this drive's destination (and its claim + AutoDrive marker) to another place and stay driving.
-- @param IAMapPlace place
-- @return boolean true when the drive was re-targeted
function IASituation:_retargetDriveToPlace(place)
	if place == nil then
		return false
	end
	local previous = self.driveTargetPlace
	if previous == place then
		return false
	end
	if self.driveTargetWaypointId ~= nil and IAAutoDriveHelper ~= nil then
		IAAutoDriveHelper.removeTempMarkerByWaypointId(self.driveTargetWaypointId)
	end
	self.driveTargetWaypointId = nil
	self.driveTargetMarkerIndex = nil

	local inn = iaNeighboursRegistryFor(self)
	local uniqueId = self.vehicle ~= nil and self.vehicle.uniqueId or nil
	if inn ~= nil and type(inn.releaseDrivePlaceReservation) == "function" and previous ~= nil and uniqueId ~= nil then
		inn:releaseDrivePlaceReservation(previous, uniqueId)
	end

	self.driveTargetPlace = place
	self:reserveDriveTargetPlace(self.vehicle)

	if IAAutoDriveHelper ~= nil and IAAutoDriveHelper.getWaypointAtPlace ~= nil then
		local wpId = select(1, IAAutoDriveHelper.getWaypointAtPlace(place))
		if wpId ~= nil then
			self.driveTargetWaypointId = wpId
			local marker = IAAutoDriveHelper.resolveTempMarker(wpId, IAAutoDriveHelper.buildTempMarkerName(self.neighbour, self))
			if marker ~= nil then
				self.driveTargetMarkerIndex = marker.markerIndex
			end
		end
	end

	-- Clear the AD latches so _driveStepDriving issues a fresh DriveTo order to the new marker
	-- instead of reading the stopped AD as "arrived".
	self._driveAdWasStarted = nil
	self._driveAdStartAttempts = nil
	self._driveAdStartedThisTick = nil
	self.driveArrivalBlockedCount = 0
	self.driveArrivalRetryAtMs = nil
	self.driveStuckTimer = 0
	-- Bound the re-target churn: each re-target restarts the stuck timer, so an uncounted loop could
	-- keep a drive alive indefinitely. Short of the cap the gate defers, then aborts cleanly.
	self.driveRetargetCount = (self.driveRetargetCount or 0) + 1
	self.driveState = IASituation.DRIVE_STATE_DRIVING
	self.loadStep = IASituation.DRIVE_LOADSTEP_DRIVE
	IAprintDebug("IASituation:_retargetDriveToPlace", string.format("drive re-targeted from place id=%s to place id=%s",
		tostring(previous ~= nil and previous.id or "nil"), tostring(place.id)), self.neighbour, self.vehicle, self)
	return true
end

--- Arrival gate: the destination may have been booked or physically taken by another unit while this
--- one was en route. Re-target to a free place of the same class, or wait and then abort cleanly —
--- never complete on top of the other unit.
-- @return boolean true when the drive must not complete on this tick
function IASituation:_handleDriveArrivalConflict()
	local place = self.driveTargetPlace
	if place == nil then
		return false
	end
	local taken, blockerName, blockerUnitId = self:_isDriveDestinationTaken()
	if not taken then
		self.driveArrivalBlockedCount = 0
		return false
	end

	local alternative = nil
	if (self.driveRetargetCount or 0) < IASituation.DRIVE_MAX_RETARGETS then
		alternative = self:_findAlternativeDrivePlace(place)
	end
	if alternative ~= nil then
		self:_retargetDriveToPlace(alternative)
		IAprintDebug("IASituation:_handleDriveArrivalConflict", string.format(
			"destination place id=%s was taken by %s (unit %s) - re-targeted to place id=%s",
			tostring(place.id), tostring(blockerName), tostring(blockerUnitId), tostring(alternative.id)),
			self.neighbour, self.vehicle, self)
		return true
	end

	self.driveArrivalBlockedCount = (self.driveArrivalBlockedCount or 0) + 1
	if self.driveArrivalBlockedCount < IASituation.DRIVE_ARRIVAL_MAX_BLOCKED_ATTEMPTS then
		local nowMs = (g_currentMission ~= nil and g_currentMission.time) or 0
		self.driveArrivalRetryAtMs = nowMs + IASituation.DRIVE_ARRIVAL_RETRY_BACKOFF_MS
		self.driveState = IASituation.DRIVE_STATE_DRIVING
		self.loadStep = IASituation.DRIVE_LOADSTEP_DRIVE
		IAprintDebug("IASituation:_handleDriveArrivalConflict", string.format(
			"destination place id=%s still taken by %s (unit %s) - waiting %ds (attempt %d/%d)",
			tostring(place.id), tostring(blockerName), tostring(blockerUnitId),
			math.floor(IASituation.DRIVE_ARRIVAL_RETRY_BACKOFF_MS / 1000),
			self.driveArrivalBlockedCount, IASituation.DRIVE_ARRIVAL_MAX_BLOCKED_ATTEMPTS),
			self.neighbour, self.vehicle, self)
		return true
	end

	self._forceExpired = true
	self.driveState = IASituation.DRIVE_STATE_COMPLETED
	self.loadStep = IASituation.DRIVE_LOADSTEP_DONE
	-- Drop the queued target as well: starting it would place this unit on the occupied slot.
	if self.neighbour ~= nil then
		self.neighbour._pendingTargetScenario = nil
	end
	self:_releaseDrivePlaceReservations()
	if self._driveArrivalAbortLogged ~= true then
		self._driveArrivalAbortLogged = true
		IAprintConsole("IASituation:_handleDriveArrivalConflict", string.format(
			"drive to place id=%s aborted: slot taken by %s (unit %s)", tostring(place.id), tostring(blockerName), tostring(blockerUnitId)))
	end
	return true
end

--- DRIVE_LOADSTEP_ARRIVE (12): verify the slot is still free, stop AD, cleanup marker, force-expire.
function IASituation:_driveStepArriving()
	local gv = self.vehicle ~= nil and self.vehicle.vehicle or nil
	if gv ~= nil and gv.ad ~= nil and gv.ad.stateModule ~= nil and gv.ad.stateModule:isActive() then
		gv:stopAutoDrive()
	end

	-- Re-check the slot before declaring arrival: another unit may have taken it en route.
	if self:_handleDriveArrivalConflict() then
		return
	end

	if self.driveTargetWaypointId ~= nil and IAAutoDriveHelper ~= nil then
		IAAutoDriveHelper.removeTempMarkerByWaypointId(self.driveTargetWaypointId)
		self.driveTargetMarkerIndex = nil
	end

	self.driveState = IASituation.DRIVE_STATE_COMPLETED
	self.loadStep = IASituation.DRIVE_LOADSTEP_DONE
	self._forceExpired = true
	IAprintDebug("IASituation:_driveStepArriving", "Drive completed successfully", self.neighbour, self.vehicle, self)
end

--- Cleanup drive resources (called from delete()).
function IASituation:_driveCleanup()
	IAprintDebug("IASituation:_driveCleanup", "Cleaning up drive resources", self.neighbour, self.vehicle, self)
	self._driveSpawnPhase = nil
	self.driveArrivalRetryAtMs = nil
	if self.driveTargetWaypointId ~= nil and IAAutoDriveHelper ~= nil then
		IAAutoDriveHelper.removeTempMarkerByWaypointId(self.driveTargetWaypointId)
		self.driveTargetMarkerIndex = nil
	end
	local gv = self.vehicle ~= nil and self.vehicle.vehicle or nil
	if gv ~= nil and gv.ad ~= nil and gv.ad.stateModule ~= nil and gv.ad.stateModule:isActive() then
		gv:stopAutoDrive()
	end
	self:_releaseDrivePlaceReservations()
end

function IASituation:update(dt,gameSeconds,game5Seconds)
	if not self.initialized then
		return
	end

	-- Track how long the AI job has actually been active while in loadStep 5: used in the AI-inactive branch
	-- to distinguish a legitimate fieldwork completion (long run) from an immediate failure to start (short run).
	if self.loadStep == 5 and self.vehicle ~= nil and self.vehicle.vehicle ~= nil
		and self.vehicle.vehicle.getIsAIActive ~= nil and self.vehicle.vehicle:getIsAIActive() then
		self.aiJobActiveElapsedMs = (self.aiJobActiveElapsedMs or 0) + (dt or 0)
	end

	if self.conversation ~= nil then
		self.conversation:update(dt)
	end

	-- Reset motor timer (or restart if OFF) before encounter logic so stopAIJob / engine kill does not leave us with a full frame of OFF + rising timer.
	if self.vehicle ~= nil and self.vehicle.keepSituationMotorRunning ~= nil then
		if self:shouldKeepSituationMotorRunning() then
			self.vehicle:keepSituationMotorRunning()
		end
	end

	self:manageVehicleEncounter(dt)

	self:updateHotspots()

	if game5Seconds then
		self:managePositioning()
	end

	-- Same again after encounter: setEngineAndLightsOnForPlayerNearby runs inside manageVehicleEncounter; this frame keeps timer at 0 / catches OFF after stop.
	if self.vehicle ~= nil and self.vehicle.keepSituationMotorRunning ~= nil then
		if self:shouldKeepSituationMotorRunning() then
			self.vehicle:keepSituationMotorRunning()
		end
	end

	return true
end

-- When true, situation update will run keepSituationMotorRunning() twice per frame (before/after encounter). Only for fieldwork situations (jobType set); non-fieldwork never
-- uses per-frame motor keep-alive.
function IASituation:shouldKeepSituationMotorRunning()
	if self.vehicle == nil or self.jobType == nil then
		return false
	end
	if not (self.loaded or (self.loadStep ~= nil and self.loadStep >= 1)) then
		return false
	end
	-- Active fieldwork on the field: need game vehicle reference.
	if self.loadStep == 5 then
		return self.vehicle.vehicle ~= nil
	end
	return true
end

-- When vehicle AI is active (fieldwork loadStep 5 or AutoDrive DRIVE step): update neighbour map
-- hotspot position and remove all vehicle/AI map hotspots (base-game AI job + AutoDrive's own).
function IASituation:updateHotspots()
	if self.vehicle == nil or self.vehicle.vehicle == nil then
		return
	end

	local isFieldworkActive = self.loadStep == 5
	local isDriveActive = self.config ~= nil and self.config.type == "ia_drive"
		and self.loadStep == IASituation.DRIVE_LOADSTEP_DRIVE
	if not (isFieldworkActive or isDriveActive) then
		return
	end
	if not (self.vehicle.vehicle.getIsAIActive and self.vehicle.vehicle:getIsAIActive()) then
		return
	end

	self:safePcall("updateHotspots", function()
		--if self.vehicle.npcPositionX ~= nil and self.vehicle.npcPositionY ~= nil and self.vehicle.npcPositionZ ~= nil then
		--	drawDebugPoint(self.vehicle.npcPositionX, self.vehicle.npcPositionY, self.vehicle.npcPositionZ, 0, 255, 0, 150, false)
		--end
		-- Spot is only created when world coords are finite (IANeighbour:updateNPCSpot); use game vehicle position while AI is active.
		-- Skip while on-foot NPC is visible (spot set once in showNPC); still strip vehicle/AI map hotspots below.
		if not self.npcVisibleWhilePaused then
			if isDriveActive then
				-- Drive situations have no loadStep-5 managePositioning to keep the neighbour map
				-- icon + spot following the moving vehicle; refresh from the per-frame position cache.
				if self.neighbour ~= nil and self.vehicle.npcPositionX ~= nil
					and self.vehicle.npcPositionY ~= nil and self.vehicle.npcPositionZ ~= nil then
					self.neighbour:updateNPCPosition(
						self.vehicle.npcPositionX,
						self.vehicle.npcPositionY,
						self.vehicle.npcPositionZ,
						self.vehicle.npcRotation or 0
					)
				end
			else
				self.neighbour:updateNPCSpot(self.vehicle.vehicle)
			end
		end
		local function removeVehicleHotspots(gameVehicle)
			if gameVehicle == nil then return end
			--IAprintDebug("IASituation.updateHotspots.removeVehicleHotspots()", string.format(
			--	"[HOTSPOT] AI-active strip mapHotspotPresent=%s mapAIHotspotPresent=%s",
			--	tostring(gameVehicle.mapHotspot ~= nil),
			--	tostring(gameVehicle.spec_aiJobVehicle ~= nil and gameVehicle.spec_aiJobVehicle.mapAIHotspot ~= nil)
			--), nil, gameVehicle, nil)
			gameVehicle:deleteMapHotspot()
			local spec = gameVehicle.spec_aiJobVehicle
			if spec ~= nil and spec.mapAIHotspot ~= nil then
				if g_currentMission ~= nil and g_currentMission.removeMapHotspot then
					g_currentMission:removeMapHotspot(spec.mapAIHotspot)
				end
				if spec.mapAIHotspot.delete then
					spec.mapAIHotspot:delete()
				end
				-- Intentionally NOT setting spec.mapAIHotspot = nil: leave the field as-is so engine-side
				-- ownership/lifecycle remains the single source of truth. delete() above already detaches it.
				--IAprintDebug("IASituation.updateHotspots.removeVehicleHotspots()", "[HOTSPOT] mapAIHotspot REMOVED", nil, gameVehicle, nil)
			end
			-- AutoDrive drives with its own AI worker hotspot (AutoDriveHud:createMapHotspot in
			-- onStartAutoDrive → vehicle.ad.mapHotspot, an AIHotspot labelled "AD: <name>"). Strip it
			-- the same way as the base-game AI job hotspot so the neighbour marker replaces it.
			if gameVehicle.ad ~= nil and gameVehicle.ad.mapHotspot ~= nil then
				local adHotspot = gameVehicle.ad.mapHotspot
				if g_currentMission ~= nil and g_currentMission.removeMapHotspot then
					g_currentMission:removeMapHotspot(adHotspot)
				end
				if adHotspot.delete then
					adHotspot:delete()
				end
				-- Clear the reference so AutoDrive's own deleteMapHotspot() (stop/delete) does not
				-- try to remove it a second time; the hotspot object is already detached/deleted.
				gameVehicle.ad.mapHotspot = nil
			end
			--IAprintDebug("IASituation.updateHotspots.removeVehicleHotspots()", string.format(
			--	"[HOTSPOT] post-strip mapHotspotPresent=%s",
			--	tostring(gameVehicle.mapHotspot ~= nil)
			--), nil, gameVehicle, nil)
		end
		removeVehicleHotspots(self.vehicle.vehicle)
		if self.attachmentBack ~= nil then
			removeVehicleHotspots(self.attachmentBack.vehicle)
		end
		if self.attachmentFront ~= nil then
			removeVehicleHotspots(self.attachmentFront.vehicle)
		end
	end)
end

-- Apply the neighbour's appearance style to the AI vehicle's in-cab character (driver model).
-- Delegates to IANeighbourVehicle:applyVehicleCharacterStyle(); one-shot guard for situation-level callers (e.g. isRestored path).
function IASituation:applyVehicleCharacterStyle()
	if self.vehicleCharacterStyleApplied then
		return
	end
	if self.vehicle ~= nil and self.vehicle.applyVehicleCharacterStyle then
		self:safePcall("applyVehicleCharacterStyle", function()
			self.vehicle:applyVehicleCharacterStyle()
		end)
	end
	self.vehicleCharacterStyleApplied = true
end

-- True if encounter should use stop/resume (restart job when player leaves); false to use block/pause (aiBlock, aiContinue).
-- Use stop when the vehicle has a front attachment (Weight / Header / Cutter): blocking (aiBlock) does not
-- reliably hold a combination with a front implement, so we fully stop the AI and restart the job on resume.
-- Also stop for jobTypes CULTIVATE, HARROW, HARVEST, or PLOW (heavy rear implements); otherwise use block.
function IASituation:checkAIStopOrBlock()
	if self.attachmentFront ~= nil then
		return true
	end
	if self.jobType == IAFieldwork.JobType.CULTIVATE or self.jobType == IAFieldwork.JobType.HARVEST or self.jobType == IAFieldwork.JobType.PLOW or self.jobType == IAFieldwork.JobType.HARROW then
		return true
	end
	return false
end

--- Once per managePositioning() when loadStep == 5 (same ~5s cadence as IANeighbours.game5Seconds).
function IASituation:_fieldworkAdvanceManagePositioningTick()
	self._fieldworkManagePositioningTick = (self._fieldworkManagePositioningTick or 0) + 1
end

--- After encounter resume: block "AI inactive → complete" until enough positioning ticks have passed.
function IASituation:_fieldworkScheduleInactiveCompleteGraceAfterResume()
	local t = self._fieldworkManagePositioningTick or 0
	local want = t + IASituation.FIELDWORK_POST_RESTART_INACTIVE_GRACE_TICKS
	if self._fieldworkInactiveCompleteAllowTick == nil or want > self._fieldworkInactiveCompleteAllowTick then
		self._fieldworkInactiveCompleteAllowTick = want
	end
	if IANeighbours ~= nil and IANeighbours.debug then
		IAprintDebug("IASituation:_fieldworkScheduleInactiveCompleteGraceAfterResume", string.format(
			"id=%s allowCompleteAtTick>=%s (manageTick=%s)",
			tostring(self.id),
			tostring(self._fieldworkInactiveCompleteAllowTick),
			tostring(t)
		))
	end
end

function IASituation:_fieldworkClearInactiveCompleteGrace()
	-- Only call when tearing down fieldwork (step 6) — never because AI briefly reported active.
	self._fieldworkInactiveCompleteAllowTick = nil
end

--- @return boolean true if "AI inactive" may run completeFieldwork (grace elapsed or no recent restart).
function IASituation:_fieldworkMayCompleteWhileAiInactive()
	if self._fieldworkInactiveCompleteAllowTick == nil then
		return true
	end
	local t = self._fieldworkManagePositioningTick or 0
	if t >= self._fieldworkInactiveCompleteAllowTick then
		return true
	end
	if IANeighbours ~= nil and IANeighbours.debug then
		IAprintDebug("IASituation:_fieldworkMayCompleteWhileAiInactive", string.format(
			"id=%s DEFER inactive complete tick=%s need>=%s",
			tostring(self.id),
			tostring(t),
			tostring(self._fieldworkInactiveCompleteAllowTick)
		))
	end
	return false
end

--- While AI is active: count consecutive slow managePositioning ticks; @return true if we should force-complete (long no-move).
function IASituation:_fieldworkTickNoMovementWhileAiRunning(speedKph, aiJobPaused)
	if speedKph < IASituation.FIELDWORK_NO_MOVE_SPEED_KPH and not aiJobPaused then
		self._fieldworkNoMoveTick = (self._fieldworkNoMoveTick or 0) + 1
		if self._fieldworkNoMoveTick > IASituation.FIELDWORK_NO_MOVE_TICKS_MAX then
			return true
		end
	else
		self._fieldworkNoMoveTick = 0
	end
	return false
end

function IASituation:_fieldworkStopAiBeforeSituationComplete()
	self:safePcall("fieldwork stop AI before situation complete", function()
		if self.vehicle ~= nil and self.farmlandId ~= nil and self.vehicle.vehicle ~= nil
			and self.vehicle.vehicle.getIsAIActive ~= nil and self.vehicle.vehicle:getIsAIActive() then
			self.vehicle:resumeAIJob(self.farmlandId)
			self.vehicle:stopAIJob()
		end
	end)
end

function IASituation:_fieldworkCompleteFieldworkAndGoToStep6(safeTagPrefix)
	self.playerHoldActive = false
	self._fieldworkNoMoveTick = 0
	self._fieldworkInactiveRepositionAttempts = 0
	self:_fieldworkClearInactiveCompleteGrace()
	self:safePcall(safeTagPrefix .. " completeFieldwork", function() self:completeFieldwork() end)
	self:safePcall(safeTagPrefix .. " unblockFarmland", function() self:unblockFarmland() end)
	self.loadStep = 6
end

--- AI never stayed active after resume / grace (e.g. field job fails on border): stop stray AI, reset encounter flags, allow border pose again, rerun steps 1–4.
function IASituation:_fieldworkRestartFieldworkSetupFromStepOne(reason)
	self._fieldworkInactiveRepositionAttempts = (self._fieldworkInactiveRepositionAttempts or 0) + 1
	self:_fieldworkStopAiBeforeSituationComplete()
	self:_fieldworkClearInactiveCompleteGrace()
	self._fieldworkNoMoveTick = 0
	-- New attempt: previous active time no longer counts toward the respawn-skip threshold.
	self.aiJobActiveElapsedMs = 0
	self.playerHoldActive = false
	self.npcVisibleWhilePaused = false
	self.pausedAtZeroSpeedTimer = 0
	self.encounterSpeedAboveHalfTimer = 0
	self.npcPostShowPoseSyncFrames = 0
	self.currentAiJob = nil
	self.iaBorderSpawnPoseApplied = false
	self.vehicleCharacterStyleApplied = false
	self.initCommitted = false
	self.loadStep = 1
	if IANeighbours ~= nil and IANeighbours.debug then
		IAprintDebug("IASituation:_fieldworkRestartFieldworkSetupFromStepOne", string.format(
			"id=%s attempt=%s/%s reason=%s",
			tostring(self.id),
			tostring(self._fieldworkInactiveRepositionAttempts),
			tostring(IASituation.FIELDWORK_INACTIVE_REPOSITION_MAX_ATTEMPTS),
			tostring(reason)
		))
	end
end

-- When player is within PAUSE_ENTER_DISTANCE: block AI (aiBlock), show NPC after 3s at 0 kph.
-- When player leaves PAUSE_LEAVE_DISTANCE: resumeAIJob() unblocks (aiContinue). Missing parts to be investigated later.
function IASituation:manageVehicleEncounter(dt)
	if self.loadStep ~= 5 or self.vehicle == nil or self.vehicle.vehicle == nil then
		return
	end
	-- Run when AI is active (so we can block) or when we're holding (playerHoldActive) so we can resume on leave
	if not (self.vehicle.vehicle.getIsAIActive and self.vehicle.vehicle:getIsAIActive()) and not self.playerHoldActive then
		return
	end
	-- Only stop/block when the player is on foot (not in a vehicle)
	local playerVehicle = g_localPlayer and g_localPlayer.getCurrentVehicle and g_localPlayer:getCurrentVehicle()
	if self.fieldworkPauseSuppressedAfterConversation then
		if playerVehicle ~= nil or not self:isPlayerNearbyAtPosition(IASituation.PAUSE_ENTER_DISTANCE) then
			self.fieldworkPauseSuppressedAfterConversation = false
		end
	end
	if self:isPlayerNearbyAtPosition(IASituation.PAUSE_ENTER_DISTANCE) and playerVehicle == nil
		and not self.fieldworkPauseSuppressedAfterConversation then
		--IAprintDebug("IASituation:manageVehicleEncounter", self.id.." - Player is nearby at position")
		if self:checkAIStopOrBlock() then
			local aiActive = false
			self:safePcall("manageVehicleEncounter getIsAIActive (stop path)", function()
				aiActive = self.vehicle.vehicle:getIsAIActive()
			end)
			if aiActive then
				self:safePcall("manageVehicleEncounter stopAIJob", function() self.vehicle:stopAIJob() end)
				if self.vehicle.setEngineAndLightsOnForPlayerNearby then
					self:safePcall("manageVehicleEncounter setEngineAndLightsOnForPlayerNearby", function()
						self.vehicle:setEngineAndLightsOnForPlayerNearby()
					end)
				end
			end
			self.playerHoldActive = true
		else
			self:safePcall("manageVehicleEncounter pauseAIJob", function() self.vehicle:pauseAIJob(dt) end)
			self.playerHoldActive = true
		end
		local speedHolder = { kph = 999 }
		self:safePcall("manageVehicleEncounter getLastSpeed", function()
			if self.vehicle.vehicle.getLastSpeed then
				speedHolder.kph = self.vehicle.vehicle:getLastSpeed()
			end
		end)
		local speedKph = speedHolder.kph
		-- Speed noise while "stopped" often exceeds 0.5 kph briefly; that used to hide the on-foot NPC and reset the 3s timer every time.
		if speedKph >= 0.5 then
			self.encounterSpeedAboveHalfTimer = (self.encounterSpeedAboveHalfTimer or 0) + dt
		else
			self.encounterSpeedAboveHalfTimer = 0
		end
		if speedKph >= 0.5 then
			local hideForApproach = not self.npcVisibleWhilePaused
			local hideOnFoot = self.npcVisibleWhilePaused
				and (speedKph >= IASituation.NPC_ONFOOT_HIDE_SPEED_KPH
					or (self.encounterSpeedAboveHalfTimer or 0) >= IASituation.NPC_ONFOOT_HIDE_SUSTAINED_SEC)
			if hideForApproach or hideOnFoot then
				if self.neighbour and self.neighbour.hideNPC then
					self:safePcall("manageVehicleEncounter hideNPC (moving)", function() self.neighbour:hideNPC() end)
				end
				self.npcVisibleWhilePaused = false
				self.pausedAtZeroSpeedTimer = 0
				self.encounterSpeedAboveHalfTimer = 0
				self.npcPostShowPoseSyncFrames = 0
			end
		else
			-- Vehicle stopped: beside-vehicle coords cached in IANeighbourVehicle:update(); one-shot apply at show only (see below).
			-- After 3s at 0 kph while blocked/stopped, show NPC (driver visible)
			self.pausedAtZeroSpeedTimer = self.pausedAtZeroSpeedTimer + dt
			if self.pausedAtZeroSpeedTimer >= 3000 and not self.npcVisibleWhilePaused then
				self.npcVisibleWhilePaused = true
				if self.neighbour and self.neighbour.showNPC then
					-- neighbour:update runs situation before vehicle:update; refresh beside-vehicle sample now so spawn uses current root transform
					self:safePcall("manageVehicleEncounter findRelativePositionNpc before show", function()
						if self.vehicle ~= nil and self.vehicle.findRelativePositionNpc ~= nil
							and self.vehicle.vehicle ~= nil and self.vehicle.vehicle.rootNode ~= nil then
							self.vehicle:findRelativePositionNpc()
						end
					end)
					if self.vehicle.npcPositionX ~= nil and self.vehicle.npcPositionY ~= nil and self.vehicle.npcPositionZ ~= nil and self.vehicle.npcRotation ~= nil then
						self:safePcall("manageVehicleEncounter updateNPCPosition before show", function()
							self.neighbour:updateNPCPosition(self.vehicle.npcPositionX, self.vehicle.npcPositionY, self.vehicle.npcPositionZ, self.vehicle.npcRotation)
						end)
					end
					self:safePcall("manageVehicleEncounter showNPC (paused)", function() self.neighbour:showNPC() end)
					self.npcPostShowPoseSyncFrames = IASituation.NPC_POST_SHOW_POSE_SYNC_FRAMES
				end
			end
		end
		-- While on-foot NPC is visible: do not re-sync position each frame (avoids jitter / spot thrash); hide in-cab driver still.
		if self.npcVisibleWhilePaused and self.neighbour then
			self:safePcall("manageVehicleEncounter setCharacterVisibility", function()
				local vehicleCharacter = self.vehicle.vehicle:getVehicleCharacter()
				if vehicleCharacter then
					vehicleCharacter:setCharacterVisibility(false)
				end
			end)
		end
	elseif not self:isPlayerNearbyAtPosition(IASituation.PAUSE_LEAVE_DISTANCE) then
		if self.playerHoldActive then
			self:resumeFieldworkAfterProximityHold()
		end
	end
end

---Hide on-foot NPC, restart or unblock fieldwork AI, clear encounter timers. Used when player leaves PAUSE_LEAVE_DISTANCE while hold is active (same logic as that branch in
--- manageVehicleEncounter).
function IASituation:resumeFieldworkAfterProximityHold()
	if self.vehicle == nil or self.vehicle.vehicle == nil then
		return
	end
	if IANeighbours ~= nil and IANeighbours.debug then
		IAprintDebug("IASituation:resumeFieldworkAfterProximityHold", string.format(
			"id=%s job=%s holdBefore=%s aiBefore=%s",
			tostring(self.id),
			tostring(self.jobType),
			tostring(self.playerHoldActive),
			tostring(self.vehicle.vehicle.getIsAIActive ~= nil and self.vehicle.vehicle:getIsAIActive())
		))
	end
	-- Hide NPC directly when vehicle is about to move again
	if self.neighbour and self.neighbour.hideNPC then
		self:safePcall("manageVehicleEncounter hideNPC (resume)", function() self.neighbour:hideNPC() end)
	end
	if self:checkAIStopOrBlock() and self.farmland ~= nil and self.farmland.field ~= nil then
		self:safePcall("manageVehicleEncounter startAIJob (resume)", function()
			self.currentAiJob = self.vehicle:startAIJob(self.jobType, self.farmland.field.posX, self.farmland.field.posZ, self.farmlandId)
		end)
		if IANeighbours ~= nil and IANeighbours.debug then
			IAprintDebug("IASituation:resumeFieldworkAfterProximityHold", "used startAIJob (stop/block path)")
		end
	else
		self:safePcall("manageVehicleEncounter resumeAIJob", function()
			self.vehicle:resumeAIJob(self.farmlandId)
		end)
		if IANeighbours ~= nil and IANeighbours.debug then
			IAprintDebug("IASituation:resumeFieldworkAfterProximityHold", "used resumeAIJob (pause path)")
		end
	end
	if IANeighbours ~= nil and IANeighbours.debug then
		IAprintDebug("IASituation:resumeFieldworkAfterProximityHold", string.format(
			"done aiAfter=%s holdAfter=false",
			tostring(self.vehicle.vehicle.getIsAIActive ~= nil and self.vehicle.vehicle:getIsAIActive())
		))
	end
	self:_fieldworkScheduleInactiveCompleteGraceAfterResume()
	self.playerHoldActive = false
	self.npcVisibleWhilePaused = false
	self.pausedAtZeroSpeedTimer = 0
	self.encounterSpeedAboveHalfTimer = 0
	self.npcPostShowPoseSyncFrames = 0
end

--- After Goodbye: same resume as leaving PAUSE_LEAVE_DISTANCE, plus suppress proximity re-pause while player stays inside PAUSE_ENTER_DISTANCE.
function IASituation:resumeFieldworkAfterConversation()
	if self.loadStep ~= 5 or self.vehicle == nil or self.vehicle.vehicle == nil then
		if IANeighbours ~= nil and IANeighbours.debug then
			IAprintDebug("IASituation:resumeFieldworkAfterConversation", string.format(
				"SKIP id=%s loadStep=%s",
				tostring(self.id),
				tostring(self.loadStep)
			))
		end
		return
	end
	if IANeighbours ~= nil and IANeighbours.debug then
		IAprintDebug("IASituation:resumeFieldworkAfterConversation", string.format(
			"id=%s hold=%s willResume=%s",
			tostring(self.id),
			tostring(self.playerHoldActive),
			tostring(self.playerHoldActive == true)
		))
	end
	self.fieldworkPauseSuppressedAfterConversation = true
	if self.playerHoldActive then
		self:resumeFieldworkAfterProximityHold()
	end
end

function IASituation:startConversation()
	if IANeighbours.debug then
		IAprintDebug("IASituation:startConversation", self.id)
	end
	self.fieldworkPauseSuppressedAfterConversation = false
	if self.conversation ~= nil then
		self.conversation:start(0, self.neighbour.name or "Neighbour", self)
	end
end
function IASituation:hideConversation()
	if IANeighbours.debug then
		IAprintDebug("IASituation:hideConversation", self.id)
	end

	if self.conversation ~= nil then
		self.conversation:stop()
	end
	self.conversationCurrentId = 0
	self.conversationNextOptions = nil
	if self.activeDialog ~= nil then
		g_gui:closeDialog(self.activeDialog)
		self.activeDialog = nil
	end
end

--- Build main menu options (smalltalks by character ID + Goodbye) and store on conversation. Called at init after loading main conversation.
function IASituation:buildConversationMainMenuOptions()
	if self.conversation == nil then
		return
	end
	self.conversation.mainMenuOptions = IAConversation.buildSmalltalkOptionsForCharacter(tostring(self.neighbour.id))
end

--- Call when player selects an option at a choice point. Forwards to conversation (handles advance + dialog).
-- @param entryId string|number id of the chosen entry (from situation.conversation.nextOptions[i].id)
function IASituation:selectConversationOption(entryId)
	if self.conversation ~= nil then
		self.conversation:selectOption(entryId)
	end
end

function IASituation:sendDialogAnswer(text)

	--IAprintDebug("IASituation:sendDialogAnswer", self.id.." - "..text)

	self.dialogMessageId = self.dialogMessageId + 1
	table.insert(self.dialogMessages, {id = self.dialogMessageId, text = text, sender = "You"})
	--IAprintDebug("IASituation:sendDialogAnswer", self.id.." - Dialog Message ID: "..tostring(self.dialogMessageId))
end
function IASituation:mergeMessagesFromXML(messages)
	if messages == nil or #messages == 0 then
		return 0
	end
	
	-- Filter messages with IDs higher than current dialogMessageId
	local newMessages = {}
	local highestId = self.dialogMessageId
	
	for _, message in ipairs(messages) do
		if message.id ~= nil and message.id > self.dialogMessageId then
			-- Check for duplicates
			local isDuplicate = false
			for _, existingMessage in ipairs(self.dialogMessages) do
				if existingMessage.id == message.id then
					isDuplicate = true
					break
				end
			end
			
			if not isDuplicate then
				table.insert(newMessages, message)
				if message.id > highestId then
					highestId = message.id
				end
			end
		end
	end
	
	-- Sort new messages by ID to maintain order
	table.sort(newMessages, function(a, b)
		return (a.id or 0) < (b.id or 0)
	end)
	
	-- Add new messages to dialogMessages
	for _, message in ipairs(newMessages) do
		table.insert(self.dialogMessages, message)
	end
	
	-- Update dialogMessageId to the highest ID found
	if highestId > self.dialogMessageId then
		self.dialogMessageId = highestId
	end
	
	-- Update dialog GUI if it's open
	if #newMessages > 0 then
		self:updateDialogWithNewMessages(newMessages)
	end
	
	if IANeighbours.debug then
		IAprintDebug("IASituation:mergeMessagesFromXML", self.id.." - Added "..tostring(#newMessages).." new messages, dialogMessageId now: "..tostring(self.dialogMessageId))
	end
	
	return #newMessages
end
function IASituation:updateDialogWithNewMessages(newMessages)
	if self.activeDialog == nil or self.dialogController == nil then
		return
	end
	
	-- Add each new message to the dialog GUI
	for _, message in ipairs(newMessages) do
		if message.text ~= nil and message.sender ~= nil then
			self.dialogController:addMessage(message.sender, message.text)
		end
	end
end
function IASituation:completeFieldwork()
	if IANeighbours ~= nil and IANeighbours.debug then
		IAprintDebug("IASituation:completeFieldwork", self.id)
	end

	local function foldIfFoldable(gameVehicle)
		if gameVehicle == nil then return end
		local spec = gameVehicle.spec_foldable
		if spec == nil or #spec.foldingParts == 0 then return end
		gameVehicle:setFoldState(spec.turnOnFoldDirection, true)
	end
	foldIfFoldable(self.vehicle and self.vehicle.vehicle or nil)
	if self.attachmentBack ~= nil then foldIfFoldable(self.attachmentBack.vehicle) end
	if self.attachmentFront ~= nil then foldIfFoldable(self.attachmentFront.vehicle) end

	if self.vehicle ~= nil and self.vehicle.emptyFillUnits ~= nil then
		self.vehicle:emptyFillUnits()
	end
	if self.attachmentBack ~= nil and self.attachmentBack.emptyFillUnits ~= nil then
		self.attachmentBack:emptyFillUnits()
	end
	if self.attachmentFront ~= nil and self.attachmentFront.emptyFillUnits ~= nil then
		self.attachmentFront:emptyFillUnits()
	end

	--for _, field in ipairs (g_fieldManager:getFields()) do

	if self.farmlandId ~= nil and self.farmland ~= nil and self.farmland.field ~= nil and IAFieldwork ~= nil and IAFieldwork.enqueueCompleteFieldworkFieldUpdate ~= nil then
		IAFieldwork.enqueueCompleteFieldworkFieldUpdate(self.farmland.field, self.jobType, self.seedFruitTypeIndex, self.fertilizeSprayTypeIndex)
	end
end
function IASituation:blockFarmland()
	if IANeighbours.debug then
		IAprintDebug("IASituation:blockFarmland", self.id)
	end

	if self.farmlandId ~= nil and self.farmland ~= nil and self.vehicle ~= nil then
		-- Save the original owner so we can restore it in unblockFarmland.
		-- This prevents player-owned fields from becoming unowned after NPC fieldwork completes.
		self._preBlockFarmlandOwnerFarmId = self.farmland.farmId
		self._preBlockFarmlandFieldStateOwnerFarmId = self.farmland.field.fieldState.ownerFarmId
		g_farmlandManager:setLandOwnership(self.farmland.id, self.vehicle.farmId)
		self.farmland:setOwnerFarmId( self.vehicle.farmId)
		-- NPC index is managed by IANeighbours:updateFarmlands() on the 5-second cycle.
		--self.farmland.showOnFarmlandsScreen = false
		self.farmland.field.fieldState.ownerFarmId = self.vehicle.farmId
	end
end
function IASituation:unblockFarmland()
	if IANeighbours.debug then
		IAprintDebug("IASituation:unblockFarmland", self.id)
	end

	if self.farmlandId ~= nil and self.farmland ~= nil and self.vehicle ~= nil then
		-- Restore the original owner that was saved in blockFarmland.
		-- If the field was player-owned before the NPC started, it stays player-owned.
		local restoreFarmId = self._preBlockFarmlandOwnerFarmId or 0
		local restoreFieldStateFarmId = self._preBlockFarmlandFieldStateOwnerFarmId or 0
		g_farmlandManager:setLandOwnership(self.farmland.id, restoreFarmId)
		self.farmland:setOwnerFarmId(restoreFarmId)
		-- NPC index is managed by IANeighbours:updateFarmlands() on the 5-second cycle.
		--self.farmland.showOnFarmlandsScreen = true
		self.farmland.field.fieldState.ownerFarmId = restoreFieldStateFarmId
		-- Clear saved state to avoid stale values on next use
		self._preBlockFarmlandOwnerFarmId = nil
		self._preBlockFarmlandFieldStateOwnerFarmId = nil
	end
end

-- Default distance (meters) within which the player is considered "nearby" for blocking situation changes
IASituation.PLAYER_NEARBY_DISTANCE = IANeighbours.debug and 10 or 80
-- Pause vehicle AI when player enters this distance (meters); resume when player leaves PAUSE_LEAVE_DISTANCE.
IASituation.PAUSE_ENTER_DISTANCE = 20
IASituation.PAUSE_LEAVE_DISTANCE = 35
-- While on-foot NPC is visible: brief speed noise (>= 0.5 kph) must not hide and restart the 3s timer.
IASituation.NPC_ONFOOT_HIDE_SPEED_KPH = 3.0
IASituation.NPC_ONFOOT_HIDE_SUSTAINED_SEC = 0.85
IASituation.NPC_POST_SHOW_POSE_SYNC_FRAMES = 10

--- Fieldwork progress / stuck handling (managePositioning runs on IANeighbours ~5s real-time tick).
IASituation.FIELDWORK_NO_MOVE_SPEED_KPH = 2
--- Number of consecutive slow ticks before we stop AI and run completeFieldwork (~5s per tick).
IASituation.FIELDWORK_NO_MOVE_TICKS_MAX = 10
--- After startAIJob/resumeAIJob from encounter resume: minimum managePositioning ticks before "AI inactive" may end the situation (avoids false complete while AI spawns).
IASituation.FIELDWORK_POST_RESTART_INACTIVE_GRACE_TICKS = 6
--- After grace, if AI is still inactive: rerun managePositioning from step 1 (border spawn + attach + start) this many times before completeFieldwork (large maps / border field detection).
--- Kept at 1 (one full retry): if the AI fails to start even after a fresh border spawn + attach, the field is
--- likely unworkable for this vehicle (e.g. already harvested) and further retries would loop forever.
IASituation.FIELDWORK_INACTIVE_REPOSITION_MAX_ATTEMPTS = 1
--- If the AI job was active for at least this many real ms before going inactive, treat it as a normal completion
--- (loadStep 5 -> 6) instead of trying to respawn the convoy from step 1. The step-1 respawn is meant only for
--- "AI failed to ever start / immediately gave up" cases; once the job has been running long enough, an inactive
--- AI just means the fieldwork is finished.
IASituation.AI_JOB_RESPAWN_MAX_DURATION_MS = 10000

-- Returns true if the player is within maxDistance of the situation's real position.
-- Position is taken automatically inside: vehicle world position if loaded, else neighbour real position, else situation place position.
function IASituation:isPlayerNearbyAtPosition(maxDistance)
	if g_localPlayer == nil then
		return false
	end
	local x, y, z
	if self.vehicle ~= nil and self.vehicle.vehicle ~= nil and self.vehicle.vehicle.rootNode ~= nil then
		x, y, z = getWorldTranslation(self.vehicle.vehicle.rootNode)
	elseif self.neighbour ~= nil and self.neighbour.realPositionX ~= nil and self.neighbour.realPositionZ ~= nil then
		x = self.neighbour.realPositionX
		y = self.neighbour.realPositionY or 0
		z = self.neighbour.realPositionZ
	else
		x = self.positionX
		y = self.positionY or 0
		z = self.positionZ
	end
	if x == nil or z == nil then
		return false
	end
	local dist = maxDistance or IASituation.PLAYER_NEARBY_DISTANCE
	local d = distanceToPlayer(x, y or 0, z)
	if d == nil then
		return false
	end
	return d <= dist
end